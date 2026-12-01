"""Lee un snapshot del target PSRAM por el puerto serie GB Link."""

import argparse
import json
import os
import select
import struct
import termios
import time
import tty


PACKET = struct.Struct("<BBHHIIHHHHIHHBH")
HEADER = struct.Struct("<BBH")
FAILURE = struct.Struct("<BIII")
TRACE = struct.Struct("<192H")


def read_packet(fd, size, deadline):
    data = bytearray()
    while len(data) < size:
        remaining = deadline - time.monotonic()
        if remaining <= 0 or not select.select([fd], [], [], remaining)[0]:
            raise TimeoutError(f"Snapshot incompleto: {len(data)}/{size} bytes")
        chunk = os.read(fd, size - len(data))
        if not chunk:
            raise EOFError("UART cerrada durante el snapshot")
        data.extend(chunk)
    return data


def snapshot(fd, timeout):
    os.write(fd, b"s")
    data = read_packet(fd, PACKET.size, time.monotonic() + timeout)
    (magic, status, w_max, w_row, lines, over_budget, byte_max, byte_wrap,
     byte_errors, payload_errors, frames, cs_max, cs_min, cs_fault,
     injected) = PACKET.unpack(data)
    if magic != ord("S"):
        raise ValueError("Cabecera UART incorrecta")
    return {
        "verified": bool(status & 1), "fb_valid": bool(status & 2),
        "fault": (status >> 2) & 3, "reset_armed": bool(status & 16),
        "recovery_base_write": bool(status & 32), "recovery_base_read": bool(status & 64),
        "mem_ready": bool(status & 128),
        "W_max_sys_cycles": w_max, "W_max_row": w_row, "lines": lines,
        "lines_over_1429": over_budget, "byte_max_cycles": byte_max,
        "active_to_short_cycles": byte_wrap, "byte_errors": byte_errors,
        "payload_errors": payload_errors, "frames": frames,
        "cs_max_low_sys2x_cycles": cs_max, "cs_min_high_sys2x_cycles": cs_min,
        "cs_fault": bool(cs_fault), "injected_resets": injected,
    }


def read_failure(fd, timeout):
    os.write(fd, b"v")
    deadline = time.monotonic() + timeout
    magic, version, size = HEADER.unpack(read_packet(fd, HEADER.size, deadline))
    if (magic, version, size) != (ord("V"), 1, FAILURE.size):
        raise ValueError("Cabecera UART de fallo incorrecta o incompatible")
    valid, address, expected, received = FAILURE.unpack(read_packet(fd, size, deadline))
    if not valid:
        return None
    return {
        "address_word": f"0x{address:08x}",
        "address_byte": f"0x{address * 4:08x}",
        "expected": f"0x{expected:08x}",
        "received": f"0x{received:08x}",
    }


def read_trace(fd, timeout):
    os.write(fd, b"t")
    deadline = time.monotonic() + timeout
    magic, version, size = HEADER.unpack(read_packet(fd, HEADER.size, deadline))
    if (magic, version) != (ord("T"), 1) or size not in (0, TRACE.size):
        raise ValueError("Cabecera UART de traza incorrecta o incompatible")
    if not size:
        return None
    samples = TRACE.unpack(read_packet(fd, size, deadline))
    return {"write": samples[:96], "read": samples[96:]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", help="Adaptador serie independiente de JTAG")
    parser.add_argument("--arm-reset", action="store_true",
                        help="Enviar r para armar el reset pendiente o liberar un fallo")
    parser.add_argument("--timeout", type=float, default=2.0)
    parser.add_argument("--failure", action="store_true",
                        help="Consultar la primera discrepancia con el comando v")
    parser.add_argument("--trace", action="store_true",
                        help="Consultar la primera escritura y relectura con el comando t")
    args = parser.parse_args()
    with open(args.port, "r+b", buffering=0) as port:
        fd = port.fileno()
        saved = termios.tcgetattr(fd)
        try:
            tty.setraw(fd)
            settings = termios.tcgetattr(fd)
            settings[2] &= ~(termios.CSTOPB | termios.CRTSCTS)
            settings[4] = settings[5] = termios.B115200
            termios.tcsetattr(fd, termios.TCSAFLUSH, settings)
            if args.arm_reset:
                os.write(fd, b"r")
            result = snapshot(fd, args.timeout)
            if args.failure:
                result["first_mismatch"] = read_failure(fd, args.timeout)
            if args.trace:
                result["pad_trace"] = read_trace(fd, args.timeout)
            print(json.dumps(result, indent=2))
        finally:
            termios.tcsetattr(fd, termios.TCSADRAIN, saved)


if __name__ == "__main__":
    main()

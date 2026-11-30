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


def snapshot(fd, timeout):
    os.write(fd, b"s")
    deadline = time.monotonic() + timeout
    data = bytearray()
    while len(data) < PACKET.size:
        remaining = deadline - time.monotonic()
        if remaining <= 0 or not select.select([fd], [], [], remaining)[0]:
            raise TimeoutError(f"Snapshot incompleto: {len(data)}/{PACKET.size} bytes")
        data.extend(os.read(fd, PACKET.size - len(data)))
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", help="Adaptador serie independiente de JTAG")
    parser.add_argument("--arm-reset", action="store_true",
                        help="Enviar r para armar el reset pendiente o liberar un fallo")
    parser.add_argument("--timeout", type=float, default=2.0)
    args = parser.parse_args()
    with open(args.port, "r+b", buffering=0) as port:
        fd = port.fileno()
        saved = termios.tcgetattr(fd)
        try:
            tty.setraw(fd)
            settings = termios.tcgetattr(fd)
            settings[4] = settings[5] = termios.B115200
            termios.tcsetattr(fd, termios.TCSAFLUSH, settings)
            if args.arm_reset:
                os.write(fd, b"r")
            print(json.dumps(snapshot(fd, args.timeout), indent=2))
        finally:
            termios.tcsetattr(fd, termios.TCSADRAIN, saved)


if __name__ == "__main__":
    main()

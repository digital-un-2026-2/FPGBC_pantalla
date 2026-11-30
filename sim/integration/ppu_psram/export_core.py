"""Exporta el mismo controlador y frontera de pads que el target."""

import sys
from types import SimpleNamespace

from migen import ClockDomain, Module, Signal
from migen.fhdl import verilog

from gateware.psram import PSRAM, SIP_SIGNALS


top = Module()
top.clock_domains.cd_sys = ClockDomain("sys")
top.clock_domains.cd_sys2x = ClockDomain("sys2x")
pads = SimpleNamespace(**{field: Signal(size, name=name)
                         for field, (name, size) in SIP_SIGNALS.items()})
reset = Signal(name="reset_request")
top.submodules.ram = ram = PSRAM(pads, reset, int(sys.argv[2]))
ports = {top.cd_sys.clk, top.cd_sys2x.clk, reset, *vars(pads).values()}
for name in ("adr", "dat_w", "dat_r", "sel", "cyc", "stb", "ack", "we", "cti", "bte"):
    signal = getattr(ram.raw_bus, name)
    signal.name_override = f"wb_{name}"
    ports.add(signal)
for name in ("ready", "idle", "cs_fault", "cs_max", "cs_min_high", "cut", "rst_sys",
             "accept_read", "core_idle", "core_read_active", "rx_last", "high_ok_sys"):
    signal = getattr(ram, name)
    signal.name_override = name
    ports.add(signal)
with open(sys.argv[1], "w", encoding="utf-8") as output:
    output.write(str(verilog.convert(top, ios=ports, name="psram_under_test")))

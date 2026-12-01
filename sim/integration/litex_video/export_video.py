"""Exporta VTG + fuente LiteX + VideoMIPIDSILink para litex_video_TB.

Modos:
  framebuffer: VideoFrameBuffer RGB565 360×360 por Wishbone (escala 2×).
  colorbars:   ColorBarsPattern 720×720 (escala 1×).

Las mismas clases que usa gateware/targets/fpgbc_soc.py; sin CSR bank, los
registros de control quedan en su valor de reset salvo ``dma_enable``.
Para iverilog, pasar la salida por ``yosys proc; opt; write_verilog`` (como
el flujo PSRAM): Migen lee en sus ``always @(*)`` señales que el mismo bloque
asigna y el simulador entraría en un bucle de eventos en tiempo cero.
"""

import sys

from migen import ClockDomain, ClockDomainsRenamer, Module, Signal
from migen.fhdl import verilog

from litex.soc.cores.video import ColorBarsPattern, VideoFrameBuffer, VideoTimingGenerator
from litex.soc.interconnect import wishbone

from gateware.cores.video_mipi import VideoMIPIDSILink, mipi_dsi_video_timings


FB_BASE = 0x403C0000


def build(mode):
    top = Module()
    top.clock_domains.cd_sys = ClockDomain("sys")
    top.clock_domains.cd_mipi_byte = ClockDomain("mipi_byte")
    ports = {top.cd_sys.clk, top.cd_sys.rst, top.cd_mipi_byte.clk, top.cd_mipi_byte.rst}

    timings = mipi_dsi_video_timings["360x360@63Hz" if mode == "framebuffer" else "720x720@63Hz"]
    hres = timings["h_active"]
    top.submodules.vtg = vtg = ClockDomainsRenamer("mipi_byte")(
        VideoTimingGenerator(default_video_timings=timings))
    top.submodules.link = link = VideoMIPIDSILink(hres=hres, scale=720 // hres)

    init_done = Signal(name="init_done")
    top.comb += [link.init_done.eq(init_done), link.phy_ready.eq(1), link.phy_lock.eq(1)]
    ports.add(init_done)

    if mode == "framebuffer":
        port = wishbone.Interface(data_width=32, adr_width=30, mode="r")
        top.submodules.vfb = vfb = VideoFrameBuffer(
            port, hres=hres, vres=timings["v_active"], base=FB_BASE, fifo_depth=2048,
            clock_domain="mipi_byte", clock_faster_than_sys=True, format="rgb565")
        dma_enable = Signal(name="dma_enable")
        top.comb += [
            vfb.dma._enable.storage.eq(dma_enable),
            vtg.source.connect(vfb.vtg_sink),
            vfb.source.connect(link.sink),
        ]
        ports.add(dma_enable)
        for name in ("adr", "dat_r", "sel", "cyc", "stb", "ack", "we", "err"):
            signal = getattr(port, name)
            signal.name_override = f"wb_{name}"
            ports.add(signal)
        vfb.underflow.name_override = "underflow"
        ports.add(vfb.underflow)
    else:
        top.submodules.bars = bars = ClockDomainsRenamer("mipi_byte")(ColorBarsPattern())
        top.comb += [vtg.source.connect(bars.vtg_sink), bars.source.connect(link.sink)]

    for name in ("vid_req", "vid_line_rdy", "vid_rd", "vid_word", "hs_byte0", "hs_byte1",
                 "burst_start"):
        signal = getattr(link, name)
        signal.name_override = name
        ports.add(signal)
    for name in ("valid", "ready", "de", "vsync"):
        signal = getattr(link.sink, name)
        signal.name_override = f"sink_{name}"
        ports.add(signal)
    return verilog.convert(top, ios=ports, name="litex_video_under_test")


if __name__ == "__main__":
    output, mode = sys.argv[1], sys.argv[2]
    with open(output, "w", encoding="utf-8") as stream:
        stream.write(str(build(mode)))

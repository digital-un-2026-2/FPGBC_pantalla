"""SoC LiteX de FPGBC: framebuffer en PSRAM SiP y PHY MIPI DSI.

Sustituye el cableado manual de ``fpgbc_psram_scanout`` por la integración
estándar de LiteX:

- CRG con dos ``GW2APLL``: ``sys``/``sys2x`` (PSRAM) y ``mipi_hs``/``mipi_byte``.
- PSRAM SiP (``GowinHyperRAM`` + ``HyperRAMBurstLimiter``) como ``main_ram``.
- ``add_video_framebuffer`` (VTG + DMA Wishbone + CDC) o ``add_video_colorbars``
  hacia ``VideoGowinMIPIDSIPHY``.
- UARTBone en el puerto serie de placa para cargar imágenes y leer CSR.

Sin CPU: el host habilita el DMA por CSR (``tools/host/framebuffer.py``).
Con ``--cpu-type`` se obtiene el mismo SoC con firmware.
"""

import argparse
import re
from pathlib import Path

from migen import ClockDomain, Constant, If, Signal
from migen.genlib.resetsync import AsyncResetSynchronizer

from litex.gen import LiteXModule
from litex.soc.cores.clock.gowin_gw2a import GW2APLL
from litex.soc.integration.builder import Builder
from litex.soc.integration.soc import SoCRegion
from litex.soc.integration.soc_core import SoCMini

from gateware.cores.hyperram import SiPPSRAM, add_sip_psram_extension, request_sip_psram
from gateware.cores.video_mipi import VideoGowinMIPIDSIPHY, mipi_dsi_timings
from gateware.cores.video_scene import VideoSceneMIPIDSIPHY
from gateware.platforms.fpgbc import Platform


MAIN_RAM_SIZE = 4 * 1024 * 1024  # Canal 0 del SiP.
FB_OFFSET = 0x003C0000            # Misma reserva que el diagnóstico validado.


class _PinnedGW2APLL(GW2APLL):
    """GW2APLL con su sitio fijado: DSI conserva X55Y45, la otra va a X0Y45."""
    def __init__(self, *args, bel, **kwargs):
        super().__init__(*args, **kwargs)
        self.bel = bel

    def do_finalize(self):
        super().do_finalize()
        for special in self._fragment.specials:
            if getattr(special, "of", None) == self.primitive:
                special.attr.add(("BEL", self.bel))


class _CRG(LiteXModule):
    def __init__(self, platform, sys_clk_freq):
        self.rst = Signal()
        self.cd_ref = ClockDomain(reset_less=True)
        self.cd_sys = ClockDomain()
        self.cd_sys2x = ClockDomain()
        self.cd_mipi_byte = ClockDomain()
        self.cd_mipi_hs = ClockDomain(reset_less=True)

        # # #

        clk40 = platform.request("clk40")
        rst_n = platform.request("global_rst_n")
        self.comb += self.cd_ref.clk.eq(clk40)
        platform.add_period_constraint(clk40, 1e9/40e6)

        # Power-on reset en la referencia y pulsador activo bajo.
        por_count = Signal(16, reset=2**16 - 1)
        por_done = Signal()
        self.comb += por_done.eq(por_count == 0)
        self.sync.ref += If(~por_done, por_count.eq(por_count - 1))
        reset = Signal()
        self.comb += reset.eq(~por_done | ~rst_n | self.rst)

        # PLL de sistema: PSRAM 2:1 (sys2x) y bus (sys).
        self.sys_pll = sys_pll = _PinnedGW2APLL(
            devicename=platform.devicename, device=platform.device, name="sys_pll", bel="X0Y45/PLL")
        self.comb += sys_pll.reset.eq(reset)
        sys_pll.register_clkin(clk40, 40e6)
        sys_pll.create_clkout(self.cd_sys, sys_clk_freq)
        sys_pll.create_clkout(self.cd_sys2x, 2*sys_clk_freq)

        # PLL de vídeo: CLKOUT 220 MHz serie y CLKOUTD ÷4 = 55 MHz de byte, en
        # fase, como clock_gen.v. El reset de byte sigue al lock: el PHY necesita
        # ver RST_BYTE tras cada recuperación del lock (phy_ctrl_guard).
        self.video_pll = video_pll = _PinnedGW2APLL(
            devicename=platform.devicename, device=platform.device, name="video_pll",
            bel="X55Y45/PLL")
        self.comb += video_pll.reset.eq(reset)
        video_pll.register_clkin(clk40, 40e6)
        video_pll.create_clkout(self.cd_mipi_hs, 220e6, with_reset=False)
        video_pll.create_clkout(self.cd_mipi_byte, 55e6, with_reset=False)
        self.specials += AsyncResetSynchronizer(self.cd_mipi_byte, ~video_pll.locked | reset)


class BaseSoC(SoCMini):
    def __init__(self, platform, output_dir, sys_clk_freq=40e6, video="framebuffer",
                 video_timings="360x360@63Hz", fb_autostart=False, **kwargs):
        # Las barras no leen memoria: sin PSRAM el bitstream no depende de la SiP.
        with_psram = video == "framebuffer"
        if with_psram:
            add_sip_psram_extension(platform)
        self.crg = _CRG(platform, sys_clk_freq)
        SoCMini.__init__(self, platform, sys_clk_freq, ident="FPGBC MIPI DSI SoC", **kwargs)

        # Host bridge ---------------------------------------------------------------------------
        self.add_uartbone(uart_name="serial", baudrate=115200)

        # PSRAM SiP como main_ram ----------------------------------------------------------------
        if with_psram:
            self.psram = SiPPSRAM(request_sip_psram(platform), sys_clk_freq)
            self.bus.add_slave("main_ram", slave=self.psram.bus, region=SoCRegion(
                origin=self.mem_map["main_ram"], size=MAIN_RAM_SIZE, mode="rw"))

        # MIPI DSI -------------------------------------------------------------------------------
        if video == "scene":
            self.video_scene = VideoSceneMIPIDSIPHY(
                platform, platform.request("mipi_dsi"),
                rom_dir    = Path(output_dir) / "gateware",
                lock       = self.crg.video_pll.locked,
                panel_ctrl = platform.request("panel_ctrl_out"),
                backlight  = platform.request("backlight"),
            )
            return

        name, timings = mipi_dsi_timings(video_timings)
        hres = timings["h_active"]
        self.video_phy = VideoGowinMIPIDSIPHY(
            platform, platform.request("mipi_dsi"),
            include_dir = Path(output_dir) / "gateware",
            lock        = self.crg.video_pll.locked,
            hres        = hres,
            scale       = 720 // hres,
            panel_ctrl  = platform.request("panel_ctrl_out"),
            backlight   = platform.request("backlight"),
        )
        self.video_phy.add_csr()
        if video == "framebuffer":
            self.add_video_framebuffer(
                phy          = self.video_phy,
                timings      = (name, timings),
                clock_domain = "mipi_byte",
                format       = "rgb565",
                fifo_depth   = 2048,
                region_name  = "main_ram",
                base         = self.mem_map["main_ram"] + FB_OFFSET,
            )
            if fb_autostart:
                # Sin host/firmware: arrancar el DMA con la base por defecto.
                self.video_framebuffer.dma._enable.storage.reset = Constant(1)
        elif video == "colorbars":
            self.add_video_colorbars(phy=self.video_phy, timings=(name, timings),
                                     clock_domain="mipi_byte")
        else:
            raise ValueError(f"Vídeo desconocido: {video}")


def split_lvds_pairs(cst):
    """Escribe cada pin HS como el target validado (P y N por separado).

    LiteX funde un par LVDS en ``IO_LOC "x_p" P,N`` y omite ``x_n``.
    """
    lines = []
    for line in cst.read_text().splitlines():
        loc = re.fullmatch(r'IO_LOC "(\w+)_p" (\d+),(\d+);', line)
        port = re.fullmatch(r'IO_PORT "(\w+)_p" (.*);', line)
        if loc:
            lines += [f'IO_LOC "{loc[1]}_p" {loc[2]};', f'IO_LOC "{loc[1]}_n" {loc[3]};']
        elif port and "LVDS" in port[2]:
            lines += [line, f'IO_PORT "{port[1]}_n" {port[2]};']
        else:
            lines.append(line)
    cst.write_text("\n".join(lines) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("output_dir", type=Path)
    parser.add_argument("--video", choices=("framebuffer", "colorbars", "scene"), default="framebuffer")
    parser.add_argument("--video-timings", default="360x360@63Hz",
                        choices=("360x360@63Hz", "720x720@63Hz"))
    parser.add_argument("--fb-autostart", action="store_true",
                        help="habilitar el DMA del framebuffer desde el reset")
    args = parser.parse_args()

    platform = Platform()
    # Igual que los targets de referencia: P&R y empaquetado por Makefile.
    platform.toolchain.packer_cmd = "false"
    soc = BaseSoC(platform, args.output_dir, video=args.video,
                  video_timings=args.video_timings, fb_autostart=args.fb_autostart)
    builder = Builder(soc, output_dir=str(args.output_dir), compile_software=False,
                      compile_gateware=False, csr_csv=str(args.output_dir / "csr.csv"),
                      csr_json=str(args.output_dir / "csr.json"))
    builder.build(build_name="fpgbc_soc", run=False)
    split_lvds_pairs(args.output_dir / "gateware" / "fpgbc_soc.cst")


if __name__ == "__main__":
    main()

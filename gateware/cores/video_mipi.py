"""PHY de vídeo MIPI DSI para LiteX, al estilo de ``litex.soc.cores.video``.

``VideoGowinMIPIDSIPHY`` recibe ``video_data_layout`` igual que los PHY VGA,
DVI o HDMI de LiteX y lo transmite por dos carriles DSI con el RTL de
``rtl/`` (``mipi_tx``, ``init_sequencer``, ``panel_startup`` y
``phy_core``). Se conecta con ``SoC.add_video_framebuffer`` o
``SoC.add_video_colorbars`` sin adaptadores.

Diferencia con VGA/HDMI: el panel no acepta píxeles a ritmo de reloj sino
ráfagas HS por línea con un periodo fijo (1166 ciclos de 55 MHz, 743 líneas,
≈63,49 Hz). El PHY guarda dos líneas y baja ``sink.ready`` mientras estén
llenas, de modo que ``VideoTimingGenerator`` y ``VideoFrameBuffer`` avanzan
al paso del enlace. Por eso las temporizaciones de este módulo describen la
geometría de origen con blanking mínimo, no el periodo del panel.
"""

from pathlib import Path

from migen import Cat, ClockSignal, Instance, ResetSignal, Signal
from migen.genlib.cdc import MultiReg

from litex.gen import LiteXModule
from litex.soc.cores.video import video_data_layout
from litex.soc.interconnect import stream
from litex.soc.interconnect.csr import CSRField, CSRStatus


RTL_DIR = Path(__file__).resolve().parents[2] / "rtl"
INIT_CAPTURE = RTL_DIR / "init_sequencer" / "init_mem.hex"

DSI_HRES = 720
DSI_VRES = 720
CLK_BYTE_HZ = 55_000_000
CLK_HS_HZ = 4 * CLK_BYTE_HZ
V_FRONT_PORCH = 15  # Líneas cortas tras las activas (cuadro de 743 en mipi_tx).


def _source_timings(hres, vres):
    return {
        "pix_clk"       : CLK_BYTE_HZ,  # Reloj del VTG (mipi_byte), no del panel.
        "h_active"      : hres,
        "h_blanking"    : 8,
        "h_sync_offset" : 2,
        "h_sync_width"  : 2,
        "v_active"      : vres,
        "v_blanking"    : 3,
        "v_sync_offset" : 1,
        "v_sync_width"  : 1,
    }


# Geometrías de origen para VideoTimingGenerator; formato de video_timings.
# "360x360" se amplía 2× (framebuffer de la PPU); "720x720" va 1:1.
mipi_dsi_video_timings = {
    "360x360@63Hz": _source_timings(360, 360),
    "720x720@63Hz": _source_timings(720, 720),
}


def mipi_dsi_timings(name):
    """Devuelve ``(nombre, temporización)`` para ``add_video_*`` de LiteX."""
    return name, mipi_dsi_video_timings[name]


def mipi_dsi_sources():
    """Fuentes RTL que instancia el PHY (sin ``phy.v`` ni su rPLL interna)."""
    patterns = (
        "mipi_tx/*.v", "mipi_tx/*/*.v", "init_sequencer/*.v",
        "board/panel_startup.v", "phy/phy_core.v", "phy/clock_ddr.v",
        "phy/dphy_pads.v", "phy/hs_serializer.v", "phy/phy_ctrl/*.v",
        "phy/phy_supervisor/phy_supervisor_reset_sync.v",
        "video_source/dsi_line_buffer.v",
    )
    return sorted({path for pattern in patterns for path in RTL_DIR.glob(pattern)})


#def write_init_table(include_dir, capture=INIT_CAPTURE):
#    """Genera ``init_mem_table.vh`` (ROM LPDT) a partir de la captura validada."""
#    from tools.rom.gen_init_mem_table import captured_words, rom_case
#
#    path = Path(include_dir) / "init_mem_table.vh"
#    path.parent.mkdir(parents=True, exist_ok=True)
#    path.write_text(rom_case(captured_words(Path(capture))), encoding="ascii", newline="\n")
#    return path


class VideoMIPIDSILink(LiteXModule):
    """Capa de enlace DSI: búfer de línea (``dsi_line_buffer``) y ``mipi_tx``.

    Convierte ``video_data_layout`` en palabras HS/LP por ráfaga sin tocar los
    pads; ``VideoGowinMIPIDSIPHY`` la completa con inicialización y PHY.
    """
    def __init__(self, clock_domain="mipi_byte", hres=360, scale=2):
        if scale not in (1, 2) or hres * scale != DSI_HRES:
            raise ValueError(f"hres*scale debe ser {DSI_HRES} con scale 1 o 2")
        self.sink = sink = stream.Endpoint(video_data_layout)

        # Control de inicialización (secuenciador LPDT) y estado del PHY.
        self.init_done    = Signal()   # Habilita las ráfagas de vídeo.
        self.init_req     = Signal()
        self.init_byte    = Signal(8)
        self.init_last    = Signal()
        self.init_ready   = Signal()
        self.init_next    = Signal()
        self.init_done_tx = Signal()
        self.phy_ready    = Signal()
        self.phy_lock     = Signal()

        # Hacia el PHY.
        self.hs_req      = Signal()
        self.clk_req     = Signal()
        self.lp_p        = Signal(2)
        self.lp_n        = Signal(2)
        self.hs_byte0    = Signal(8)
        self.hs_byte1    = Signal(8)
        self.burst_start = Signal()

        # Contrato VID_* entre búfer y transmisor (observación).
        self.vid_req      = Signal()
        self.vid_line_rdy = Signal()
        self.vid_rd       = Signal()
        self.vid_word     = Signal(16)

        # # #

        byte_domain = dict(i_CLK_BYTE=ClockSignal(clock_domain), i_RST_BYTE=ResetSignal(clock_domain))
        self.specials += [
            Instance("dsi_line_buffer", name="dsi_buffer",
                p_SRC_WIDTH    = hres,
                p_SCALE        = scale,
                p_V_FRONT_PORCH = V_FRONT_PORCH,
                **byte_domain,
                i_INIT_DONE    = self.init_done,
                i_S_VALID      = sink.valid,
                o_S_READY      = sink.ready,
                i_S_DE         = sink.de,
                i_S_VSYNC      = sink.vsync,
                i_S_R          = sink.r,
                i_S_G          = sink.g,
                i_S_B          = sink.b,
                i_VID_RD       = self.vid_rd,
                i_BURST_START  = self.burst_start,
                o_VID_REQ      = self.vid_req,
                o_VID_LINE_RDY = self.vid_line_rdy,
                o_VID_WORD     = self.vid_word,
            ),
            Instance("mipi_tx", name="dsi_tx",
                p_V_FRONT_PORCH = V_FRONT_PORCH,
                **byte_domain,
                i_INIT_REQ     = self.init_req,
                o_INIT_READY   = self.init_ready,
                o_INIT_DONE_TX = self.init_done_tx,
                i_INIT_BYTE    = self.init_byte,
                i_INIT_LAST    = self.init_last,
                o_INIT_NEXT    = self.init_next,
                i_VID_REQ      = self.vid_req,
                i_VID_LINE_RDY = self.vid_line_rdy,
                i_VID_WORD     = self.vid_word,
                o_VID_RD       = self.vid_rd,
                i_READY        = self.phy_ready,
                i_LOCK         = self.phy_lock,
                o_HS_REQ       = self.hs_req,
                o_CLK_REQ      = self.clk_req,
                o_LP_P         = self.lp_p,
                o_LP_N         = self.lp_n,
                o_HS_BYTE0     = self.hs_byte0,
                o_HS_BYTE1     = self.hs_byte1,
                o_BURST_START  = self.burst_start,
            ),
        ]


class VideoGowinMIPIDSIPHY(LiteXModule):
    """PHY de vídeo MIPI DSI (2 carriles) para Gowin GW2A.

    Parámetros
    ----------
    platform : plataforma LiteX o ``None``
        Si se indica, añade las fuentes RTL y genera la ROM en ``include_dir``.
    pads : registro con ``lp_{d0,d1,clk}_{p,n}`` y ``hs_{d0,d1,clk}_{p,n}``.
    clock_domain : dominio de bytes (55 MHz, CLKOUTD÷4 de la PLL de vídeo).
    hs_clock_domain : dominio serie (220 MHz, CLKOUT de la misma PLL).
    sys_clock_domain : 40 MHz de placa para el pulso de ``panel_startup``.
    lock : lock asíncrono de la PLL de vídeo; aísla los pads al perderse.
    hres, scale : píxeles de origen por línea y réplica (``hres*scale == 720``).
    panel_ctrl : pad del pulso de arranque del LCD (pin 26), opcional.
    backlight : registro con ``en`` y ``pwm`` (activo bajo), opcional.
    """
    def __init__(self, platform, pads, include_dir=None, clock_domain="mipi_byte",
                 hs_clock_domain="mipi_hs", sys_clock_domain="sys", lock=None,
                 hres=360, scale=2, panel_ctrl=None, backlight=None):
        self.link = link = VideoMIPIDSILink(clock_domain=clock_domain, hres=hres, scale=scale)
        self.sink = link.sink
        self.hres = hres
        self.vres = DSI_VRES // scale
        self.scale = scale

        self.init_done   = Signal()
        self.ready       = Signal()
        self.lock        = Signal()
        self.iso         = Signal()
        self.burst_start = link.burst_start

        # # #

        if platform is not None:
            if include_dir is None:
                raise ValueError("include_dir es obligatorio para generar la ROM LPDT")
            #write_init_table(include_dir)
            platform.add_verilog_include_path(str(Path(include_dir).resolve()))
            for source in mipi_dsi_sources():
                platform.add_source(str(source))

        clk_byte = ClockSignal(clock_domain)
        rst_byte = ResetSignal(clock_domain)
        if lock is None:
            lock = ~rst_byte

        seq_req       = Signal()
        init_enable   = Signal()
        prepare_clk   = Signal()
        lp_driven     = Signal()
        pre_lp_active = Signal()
        pre_lp_pn     = Signal(6)
        panel_pulse   = Signal()
        cut           = Signal()
        self.comb += [
            # panel_startup concede el LPDT tras el prearranque, como en fpgbc.py.
            cut.eq(rst_byte | self.iso),
            link.init_req.eq(seq_req & init_enable),
            link.init_done.eq(self.init_done),
            link.phy_ready.eq(self.ready),
            link.phy_lock.eq(self.lock),
        ]
        init_ready = Signal()
        self.comb += init_ready.eq(link.init_ready & init_enable)

        byte_domain = dict(i_CLK_BYTE=clk_byte, i_RST_BYTE=rst_byte)
        self.specials += [
            Instance("init_sequencer", name="dsi_seq",
                p_CLK_BYTE_HZ  = CLK_BYTE_HZ,
                **byte_domain,
                o_INIT_REQ     = seq_req,
                i_INIT_READY   = init_ready,
                i_INIT_NEXT    = link.init_next,
                o_INIT_LAST    = link.init_last,
                o_INIT_BYTE    = link.init_byte,
                i_INIT_DONE_TX = link.init_done_tx,
                o_INIT_DONE    = self.init_done,
                o_PREPARE_CLK  = prepare_clk,
            ),
            Instance("panel_startup", name="dsi_startup",
                i_CLK_REF       = ClockSignal(sys_clock_domain),
                i_CLK_BYTE      = clk_byte,
                i_CUT           = cut,
                i_LP_DRIVEN     = lp_driven,
                i_READY         = self.ready,
                i_LOCK          = self.lock,
                o_PRE_LP_ACTIVE = pre_lp_active,
                o_PRE_LP_PN     = pre_lp_pn,
                o_INIT_ENABLE   = init_enable,
                o_PANEL_CTRL    = panel_pulse,
            ),
            Instance("phy_core", name="dsi_phy",
                i_CLK_BYTE      = clk_byte,
                i_CLK_HS        = ClockSignal(hs_clock_domain),
                i_LOCK_RAW      = lock,
                i_RST_BYTE      = rst_byte,
                i_HS_REQ        = link.hs_req,
                i_CLK_REQ       = link.clk_req,
                i_PREPARE_CLK   = prepare_clk,
                i_LP_P          = link.lp_p,
                i_LP_N          = link.lp_n,
                i_HS_BYTE0      = link.hs_byte0,
                i_HS_BYTE1      = link.hs_byte1,
                o_LOCK          = self.lock,
                o_READY         = self.ready,
                o_ISO           = self.iso,
                i_PRE_LP_ACTIVE = pre_lp_active,
                i_PRE_LP_PN     = pre_lp_pn,
                o_LP_DRIVEN     = lp_driven,
                **{f"o_{mode}_{lane}_{side}": getattr(pads, f"{mode}_{lane}_{side}".lower())
                   for mode in ("LP", "HS") for lane in ("D0", "D1", "CLK") for side in "PN"},
            ),
        ]

        if panel_ctrl is not None:
            self.comb += panel_ctrl.eq(panel_pulse)

        # Backlight: como board_control, encender tras INIT_DONE y apagar de
        # forma combinacional con reset o aislamiento aunque pare el reloj.
        if backlight is not None:
            init_seen = Signal()
            sync_byte = getattr(self.sync, clock_domain)
            sync_byte += init_seen.eq(self.init_done)
            backlight_on = Signal()
            self.comb += [
                backlight_on.eq(init_seen & ~rst_byte & ~self.iso),
                backlight.en.eq(backlight_on),
                backlight.pwm.eq(~backlight_on),  # PWM activo bajo: brillo máximo.
            ]

    def add_csr(self):
        """Estado del enlace en el dominio ``sys`` (lectura por CSR)."""
        self._status = CSRStatus(fields=[
            CSRField("init_done", size=1, description="Secuencia LPDT de inicialización completa."),
            CSRField("ready",     size=1, description="PHY en LP11 y listo para otra ráfaga."),
            CSRField("lock",      size=1, description="Lock de la PLL de vídeo visto en mipi_byte."),
            CSRField("iso",       size=1, description="Pads DSI aislados."),
        ])
        self.specials += MultiReg(Cat(self.init_done, self.ready, self.lock, self.iso),
                                  self._status.status)

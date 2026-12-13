"""Core LiteX para el motor de escena ``video_source`` sobre MIPI DSI.

Conecta ``video_source.v`` directamente a ``mipi_tx`` (sin ``dsi_line_buffer``
ni PSRAM) y expone CSRs en el dominio ``sys`` cruzados de forma segura hacia
``mipi_byte`` mediante ``scene_cmd_cdc.v``.
"""

import shutil
from pathlib import Path

from migen import Cat, ClockSignal, Instance, ResetSignal, Signal
from migen.genlib.cdc import MultiReg

from litex.gen import LiteXModule
from litex.soc.interconnect.csr import CSRField, CSRStatus, CSRStorage

from .video_mipi import CLK_BYTE_HZ, RTL_DIR, V_FRONT_PORCH

VIDEO_SOURCE_DIR = RTL_DIR / "video_source"
SCENE_ROM_FILES = (
    "hud_font.hex",
    "sprite_pattern.hex",
    "sprite_fixed_pattern.hex",
    "sprite_cannon.hex",
)


def scene_dsi_sources():
    """Fuentes RTL para el motor de escena + transmisor MIPI DSI + PHY."""
    patterns = (
        "mipi_tx/*.v",
        "mipi_tx/*/*.v",
        "init_sequencer/*.v",
        "board/panel_startup.v",
        "phy/phy_core.v",
        "phy/clock_ddr.v",
        "phy/dphy_pads.v",
        "phy/hs_serializer.v",
        "phy/phy_ctrl/*.v",
        "phy/phy_supervisor/phy_supervisor_reset_sync.v",
        "video_source/video_source.v",
        "video_source/video_timing.v",
        "video_source/v_count.v",
        "video_source/background_rom.v",
        "video_source/scene_commit.v",
        "video_source/sprite_table.v",
        "video_source/sprite_layer.v",
        "video_source/hud_layer.v",
        "video_source/rgb_word_packer.v",
        "video_source/scene_cmd_cdc.v",
    )
    return sorted({path for pattern in patterns for path in RTL_DIR.glob(pattern)})


def stage_scene_roms(output_dir):
    """Copia las ROMs de sprites/HUD y genera ``background_rgb.hex`` en ``output_dir``."""
    dst = Path(output_dir)
    dst.mkdir(parents=True, exist_ok=True)
    for name in SCENE_ROM_FILES:
        shutil.copyfile(VIDEO_SOURCE_DIR / name, dst / name)

    # Genera background_rgb.hex desde video_image.hex (3 palabras de 16 bits por píxel).
    src_image = VIDEO_SOURCE_DIR / "video_image.hex"
    tokens = src_image.read_text(encoding="ascii").split()
    pixels = 24 * 24
    if len(tokens) != 3 * pixels:
        raise ValueError(f"{src_image}: se esperaban {3 * pixels} palabras, hay {len(tokens)}")
    out_lines = []
    for pixel in range(pixels):
        gr, rb, bg = (int(word, 16) for word in tokens[3 * pixel : 3 * pixel + 3])
        r, g, b = gr & 0xFF, gr >> 8, rb & 0xFF
        if rb >> 8 != r or bg != (b << 8 | g):
            raise ValueError(f"{src_image}: píxel {pixel}: canales repetidos no coinciden")
        out_lines.append(f"{r:02x}{g:02x}{b:02x}")
    (dst / "background_rgb.hex").write_text("\n".join(out_lines) + "\n", encoding="ascii")
    return dst


class VideoSceneMIPIDSIPHY(LiteXModule):
    """Motor de escena ``video_source`` (fondo + 3 sprites + HUD) sobre MIPI DSI.

    Expone CSRs en ``sys_clock_domain`` para que la CPU actualice sprites, HUD
    y envíe ``COMMIT`` sincronizado al inicio de cuadro (``FRAME_ADVANCE``).
    """

    def __init__(self, platform, pads, rom_dir=None, clock_domain="mipi_byte",
                 hs_clock_domain="mipi_hs", sys_clock_domain="sys", lock=None,
                 panel_ctrl=None, backlight=None):
        self.init_done   = Signal()
        self.ready       = Signal()
        self.lock        = Signal()
        self.iso         = Signal()
        self.burst_start = Signal()

        # CSRs en dominio sys.
        self._sprite_cfg = CSRStorage(fields=[
            CSRField("id",      size=2, description="Índice de sprite (0..2)."),
            CSRField("pattern", size=2, description="Patrón del sprite (0..2)."),
            CSRField("enable",  size=1, description="Habilita el sprite."),
            CSRField("x",       size=8, description="Coordenada X con signo (-128..127)."),
            CSRField("y",       size=8, description="Coordenada Y con signo (-128..127)."),
        ])
        self._sprite_color = CSRStorage(24, description="Color RGB888 del sprite.")
        self._hud_cfg = CSRStorage(fields=[
            CSRField("col",  size=4, description="Columna HUD (0..14)."),
            CSRField("char", size=8, description="Código ASCII de 7 bits."),
            CSRField("row",  size=4, description="Fila HUD (0..14)."),
        ])
        self._mem_addr = CSRStorage(10, description="Dirección destino: patrón (0..23), fondo (0..575) o fuente (0..1023).")
        self._mem_data = CSRStorage(24, description="Dato: [7:0] patrón/fuente, [23:0] RGB888 fondo.")
        self._cmd = CSRStorage(fields=[
            CSRField("op", size=3, description="1=COMMIT, 2=WRITE_HUD, 3=SET_SPRITE, 4=WRITE_PAT, 5=WRITE_BG, 6=WRITE_FONT."),
        ])
        self._status = CSRStatus(fields=[
            CSRField("init_done",      size=1, description="Secuencia LPDT completa."),
            CSRField("ready",          size=1, description="PHY en LP11 listo para ráfaga."),
            CSRField("lock",           size=1, description="Lock de la PLL de vídeo."),
            CSRField("iso",            size=1, description="Pads DSI aislados."),
            CSRField("cmd_ready",      size=1, description="Puente CDC listo para nuevo comando."),
            CSRField("commit_pending", size=1, description="COMMIT pendiente de aplicarse en VSync."),
        ])

        # # #

        if platform is not None:
            for source in scene_dsi_sources():
                platform.add_source(str(source))
        if rom_dir is not None:
            stage_scene_roms(rom_dir)

        clk_sys  = ClockSignal(sys_clock_domain)
        rst_sys  = ResetSignal(sys_clock_domain)
        clk_byte = ClockSignal(clock_domain)
        rst_byte = ResetSignal(clock_domain)
        if lock is None:
            lock = ~rst_byte

        # Señales CDC <-> video_source.
        sys_cmd_ready      = Signal()
        sys_commit_pending = Signal()
        byte_cmd_valid     = Signal()
        byte_set_sprite    = Signal()
        byte_write_hud     = Signal()
        byte_commit        = Signal()
        byte_hud_row       = Signal(4)
        byte_hud_col       = Signal(4)
        byte_hud_char      = Signal(8)
        byte_spr_id        = Signal(2)
        byte_spr_x         = Signal(8)
        byte_spr_y         = Signal(8)
        byte_spr_color     = Signal(24)
        byte_spr_pattern   = Signal(2)
        byte_spr_enable    = Signal()
        byte_write_pat     = Signal()
        byte_write_bg      = Signal()
        byte_write_font    = Signal()
        byte_mem_addr      = Signal(10)
        byte_mem_data      = Signal(24)
        byte_cmd_ready     = Signal()
        byte_commit_applied = Signal()

        # Señales video_source <-> mipi_tx <-> PHY.
        vid_req       = Signal()
        vid_line_rdy  = Signal()
        vid_word      = Signal(16)
        vid_rd        = Signal()
        seq_req       = Signal()
        init_req      = Signal()
        init_enable   = Signal()
        init_ready    = Signal()
        init_ready_tx = Signal()
        init_next     = Signal()
        init_last     = Signal()
        init_byte     = Signal(8)
        init_done_tx  = Signal()
        prepare_clk   = Signal()
        hs_req        = Signal()
        clk_req       = Signal()
        lp_p          = Signal(2)
        lp_n          = Signal(2)
        hs_byte0      = Signal(8)
        hs_byte1      = Signal(8)
        lp_driven     = Signal()
        pre_lp_active = Signal()
        pre_lp_pn     = Signal(6)
        panel_pulse   = Signal()
        cut           = Signal()

        self.comb += [
            cut.eq(rst_byte | self.iso),
            init_req.eq(seq_req & init_enable),
            init_ready.eq(init_ready_tx & init_enable),
        ]

        byte_domain = dict(i_CLK_BYTE=clk_byte, i_RST_BYTE=rst_byte)
        self.specials += [
            Instance("scene_cmd_cdc", name="dsi_scene_cdc",
                i_CLK_SYS            = clk_sys,
                i_RST_SYS            = rst_sys,
                i_SYS_CMD_VALID      = self._cmd.re & (self._cmd.fields.op != 0),
                i_SYS_SET_SPRITE     = (self._cmd.fields.op == 3),
                i_SYS_WRITE_HUD      = (self._cmd.fields.op == 2),
                i_SYS_COMMIT         = (self._cmd.fields.op == 1),
                i_SYS_HUD_ROW        = self._hud_cfg.fields.row,
                i_SYS_HUD_COL        = self._hud_cfg.fields.col,
                i_SYS_HUD_CHAR       = self._hud_cfg.fields.char,
                i_SYS_SPR_ID         = self._sprite_cfg.fields.id,
                i_SYS_SPR_X          = self._sprite_cfg.fields.x,
                i_SYS_SPR_Y          = self._sprite_cfg.fields.y,
                i_SYS_SPR_COLOR      = self._sprite_color.storage,
                i_SYS_SPR_PATTERN    = self._sprite_cfg.fields.pattern,
                i_SYS_SPR_ENABLE     = self._sprite_cfg.fields.enable,
                i_SYS_WRITE_PAT      = (self._cmd.fields.op == 4),
                i_SYS_WRITE_BG       = (self._cmd.fields.op == 5),
                i_SYS_WRITE_FONT     = (self._cmd.fields.op == 6),
                i_SYS_MEM_ADDR       = self._mem_addr.storage,
                i_SYS_MEM_DATA       = self._mem_data.storage,
                o_SYS_CMD_READY      = sys_cmd_ready,
                o_SYS_COMMIT_PENDING = sys_commit_pending,
                **byte_domain,
                i_BYTE_CMD_READY     = byte_cmd_ready,
                i_BYTE_COMMIT_APPLIED = byte_commit_applied,
                o_BYTE_CMD_VALID     = byte_cmd_valid,
                o_BYTE_SET_SPRITE    = byte_set_sprite,
                o_BYTE_WRITE_HUD     = byte_write_hud,
                o_BYTE_COMMIT        = byte_commit,
                o_BYTE_HUD_ROW       = byte_hud_row,
                o_BYTE_HUD_COL       = byte_hud_col,
                o_BYTE_HUD_CHAR      = byte_hud_char,
                o_BYTE_SPR_ID        = byte_spr_id,
                o_BYTE_SPR_X         = byte_spr_x,
                o_BYTE_SPR_Y         = byte_spr_y,
                o_BYTE_SPR_COLOR     = byte_spr_color,
                o_BYTE_SPR_PATTERN   = byte_spr_pattern,
                o_BYTE_SPR_ENABLE    = byte_spr_enable,
                o_BYTE_WRITE_PAT     = byte_write_pat,
                o_BYTE_WRITE_BG      = byte_write_bg,
                o_BYTE_WRITE_FONT    = byte_write_font,
                o_BYTE_MEM_ADDR      = byte_mem_addr,
                o_BYTE_MEM_DATA      = byte_mem_data,
            ),
            Instance("video_source", name="dsi_video_source",
                **byte_domain,
                i_INIT_DONE      = self.init_done,
                i_VID_RD         = vid_rd,
                i_CMD_VALID      = byte_cmd_valid,
                i_SET_SPRITE     = byte_set_sprite,
                i_WRITE_HUD      = byte_write_hud,
                i_COMMIT         = byte_commit,
                i_HUD_ROW        = byte_hud_row,
                i_HUD_COL        = byte_hud_col,
                i_HUD_CHAR       = byte_hud_char,
                i_SPR_ID         = byte_spr_id,
                i_SPR_X          = byte_spr_x,
                i_SPR_Y          = byte_spr_y,
                i_SPR_COLOR      = byte_spr_color,
                i_SPR_PATTERN    = byte_spr_pattern,
                i_SPR_ENABLE     = byte_spr_enable,
                i_WRITE_PAT      = byte_write_pat,
                i_WRITE_BG       = byte_write_bg,
                i_WRITE_FONT     = byte_write_font,
                i_MEM_ADDR       = byte_mem_addr,
                i_MEM_DATA       = byte_mem_data,
                o_VID_REQ        = vid_req,
                o_VID_LINE_RDY   = vid_line_rdy,
                o_VID_WORD       = vid_word,
                o_CMD_READY      = byte_cmd_ready,
                o_COMMIT_APPLIED = byte_commit_applied,
            ),
            Instance("mipi_tx", name="dsi_tx",
                p_V_FRONT_PORCH = V_FRONT_PORCH,
                **byte_domain,
                i_INIT_REQ     = init_req,
                o_INIT_READY   = init_ready_tx,
                o_INIT_DONE_TX = init_done_tx,
                i_INIT_BYTE    = init_byte,
                i_INIT_LAST    = init_last,
                o_INIT_NEXT    = init_next,
                i_VID_REQ      = vid_req,
                i_VID_LINE_RDY = vid_line_rdy,
                i_VID_WORD     = vid_word,
                o_VID_RD       = vid_rd,
                i_READY        = self.ready,
                i_LOCK         = self.lock,
                o_HS_REQ       = hs_req,
                o_CLK_REQ      = clk_req,
                o_LP_P         = lp_p,
                o_LP_N         = lp_n,
                o_HS_BYTE0     = hs_byte0,
                o_HS_BYTE1     = hs_byte1,
                o_BURST_START  = self.burst_start,
            ),
            Instance("init_sequencer", name="dsi_seq",
                p_CLK_BYTE_HZ  = CLK_BYTE_HZ,
                **byte_domain,
                o_INIT_REQ     = seq_req,
                i_INIT_READY   = init_ready,
                i_INIT_NEXT    = init_next,
                o_INIT_LAST    = init_last,
                o_INIT_BYTE    = init_byte,
                i_INIT_DONE_TX = init_done_tx,
                o_INIT_DONE    = self.init_done,
                o_PREPARE_CLK  = prepare_clk,
            ),
            Instance("panel_startup", name="dsi_startup",
                i_CLK_REF       = clk_sys,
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
                i_HS_REQ        = hs_req,
                i_CLK_REQ       = clk_req,
                i_PREPARE_CLK   = prepare_clk,
                i_LP_P          = lp_p,
                i_LP_N          = lp_n,
                i_HS_BYTE0      = hs_byte0,
                i_HS_BYTE1      = hs_byte1,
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

        if backlight is not None:
            init_seen = Signal()
            sync_byte = getattr(self.sync, clock_domain)
            sync_byte += init_seen.eq(self.init_done)
            backlight_on = Signal()
            self.comb += [
                backlight_on.eq(init_seen & ~rst_byte & ~self.iso),
                backlight.en.eq(backlight_on),
                backlight.pwm.eq(~backlight_on),
            ]

        link_status = Signal(4)
        self.specials += MultiReg(Cat(self.init_done, self.ready, self.lock, self.iso), link_status)
        self.comb += [
            self._status.fields.init_done.eq(link_status[0]),
            self._status.fields.ready.eq(link_status[1]),
            self._status.fields.lock.eq(link_status[2]),
            self._status.fields.iso.eq(link_status[3]),
            self._status.fields.cmd_ready.eq(sys_cmd_ready),
            self._status.fields.commit_pending.eq(sys_commit_pending),
        ]

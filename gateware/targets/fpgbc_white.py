"""Exporta el TOP LP/HS de FPGBC para verificación offline."""

import argparse
from pathlib import Path

from migen import ClockDomain, Constant, Instance, Module, Signal

from gateware.platforms.fpgbc import Platform


ROOT = Path(__file__).resolve().parents[2]
RTL = ROOT / "rtl"
REG_0 = RTL / "mipi_tx/reg_0.v"


class FPGBCWhiteTarget(Module):
    def __init__(self, platform, *, white=False, delay=False, data_only=False,
                 data_timing=False, panel_video=False, keep_video_clk=False,
                 panel_line_2120=False, early_video_clk=False, panel_frame_743=False,
                 clock_taps=32, warm_video=False, stock_clk_oser8=False, panel_startup=None,
                 panel_ctrl_pad=False, bl_full_active_low=False):
        if panel_ctrl_pad and panel_startup != "video":
            raise ValueError("El pin 26 requiere PANEL_STARTUP con vídeo")
        if panel_startup and (data_only or warm_video):
            raise ValueError("PANEL_STARTUP requiere el enlace completo y la ROM capturada")
        if data_timing and (not data_only or delay):
            raise ValueError("DATA_TIMING requiere DATA_ONLY y no admite --delay")
        if data_only and delay:
            raise ValueError("DATA_ONLY no admite retardo de un CLK externo inexistente")
        if data_only and (panel_video or keep_video_clk):
            raise ValueError("El modo del panel y el reloj sostenido requieren el reloj diferencial")
        if panel_line_2120 and not (panel_video and keep_video_clk):
            raise ValueError("Las líneas de 21,20 µs requieren vídeo de panel y reloj sostenido")
        if early_video_clk and not panel_line_2120:
            raise ValueError("El ensayo de CLK adelantado parte del modo de 21,20 µs")
        if panel_frame_743 and not early_video_clk:
            raise ValueError("El ensayo de 743 líneas parte del modo con CLK adelantado")
        if warm_video and not panel_frame_743:
            raise ValueError("La toma de vídeo en caliente parte del modo de 743 líneas")
        if stock_clk_oser8 and (not panel_frame_743 or delay):
            raise ValueError("El CLK del original requiere el modo de 743 líneas sin IODELAY")
        if not 0 <= clock_taps <= 127 or (clock_taps != 32 and not delay):
            raise ValueError("El retardo de CLK requiere --delay y entre 0 y 127 taps")
        self.clock_domains.cd_ref = ClockDomain("ref", reset_less=True)
        ref = self.cd_ref.clk
        reset_n = Signal(name="button_rst_n")
        clk_pad = platform.request("clk40")
        self.specials += [
            Instance("IBUF", name="clk40_buf", i_I=clk_pad, o_O=ref),
            Instance("IBUF", name="reset_buf", i_I=platform.request("global_rst_n"), o_O=reset_n),
        ]
        platform.add_period_constraint(clk_pad, platform.default_clk_period)
        byte = Signal(name="clk_byte")
        lock_raw = Signal(name="lock_raw")
        reset_pll = Signal(name="reset_pll")
        rst_sup = Signal(name="rst_sup")
        rst_byte = Signal(name="rst_byte")
        iso = Signal(name="iso")
        init_done = Signal(name="init_done")
        prepare_clk = Signal(name="prepare_clk")
        bl_en = Signal(name="bl_en")
        bl_pwm = Signal(name="bl_pwm")

        init_req, init_ready, init_next, init_last, init_done_tx = (
            Signal(name=name) for name in
            ("init_req", "init_ready", "init_next", "init_last", "init_done_tx")
        )
        init_byte = Signal(8, name="init_byte")
        vid_req, vid_line_rdy, vid_rd = (
            Signal(name=name) for name in ("vid_req", "vid_line_rdy", "vid_rd")
        )
        vid_word = Signal(16, name="vid_word")
        ready, lock, hs_req, clk_req = (
            Signal(name=name) for name in ("ready", "lock", "hs_req", "clk_req")
        )
        lp_p, lp_n = Signal(3, name="lp_p"), Signal(3, name="lp_n")
        hs_byte0, hs_byte1 = Signal(8, name="hs_byte0"), Signal(8, name="hs_byte1")
        byte_domain = dict(i_CLK_BYTE=byte, i_RST_BYTE=rst_byte)
        pads = {
            f"{'io' if data_only and mode == 'HS' and lane == 'CLK' else 'o'}_{mode}_{lane}_{side}":
                platform.request(f"{mode}_{lane}_{side}")
            for mode in ("LP", "HS") for lane in ("D0", "D1", "CLK") for side in "PN"
        }

        seq_req, tx_ready = init_req, init_ready
        pre_lp_active, pre_lp_pn = 0, Constant(0x3F, 6)
        phy_startup = {}
        lp_only = panel_startup == "lp"
        if panel_startup:
            lp_driven = Signal(name="lp_driven")
            pre_lp_active = Signal(name="pre_lp_active")
            pre_lp_pn = Signal(6, name="pre_lp_pn")
            init_enable = Signal(name="init_enable")
            panel_ctrl = Signal(name="panel_ctrl")
            seq_req = Signal(name="seq_req")
            tx_ready = Signal(name="tx_ready")
            cut = Signal(name="startup_cut")
            self.comb += [
                cut.eq(rst_byte | iso),
                init_req.eq(seq_req & init_enable),
                init_ready.eq(tx_ready & init_enable),
            ]
            self.specials += Instance(
                "panel_startup", name="startup", i_CLK_REF=ref, i_CLK_BYTE=byte,
                i_CUT=cut, i_LP_DRIVEN=lp_driven, i_READY=ready, i_LOCK=lock,
                o_PRE_LP_ACTIVE=pre_lp_active, o_PRE_LP_PN=pre_lp_pn,
                o_INIT_ENABLE=init_enable, o_PANEL_CTRL=panel_ctrl,
            )
            phy_startup["o_LP_DRIVEN"] = lp_driven
            if panel_ctrl_pad:
                platform.add_panel_ctrl()
                self.specials += Instance(
                    "OBUF", name="panel_ctrl_buf", i_I=panel_ctrl,
                    o_O=platform.request("panel_ctrl_out"),
                )

        self.specials += [
            Instance("fpgbc_white_control", name="control", i_CLK_REF=ref, i_CLK_BYTE=byte,
                     p_BL_FULL_ACTIVE_LOW=Constant(bl_full_active_low, 1),
                     i_GLOBAL_RST_N=reset_n, i_RST_BYTE=rst_byte, i_ISO=iso,
                     i_INIT_DONE=0 if lp_only else init_done,
                     o_RST_SUP=rst_sup, o_BL_EN=bl_en, o_BL_PWM=bl_pwm),
            Instance("OBUF", name="en_buf", i_I=bl_en, o_O=platform.request("backlight_en")),
            Instance("OBUF", name="pwm_buf", i_I=bl_pwm, o_O=platform.request("backlight_pwm")),
            Instance("phy_supervisor", name="supervisor", i_CLK_REF=ref,
                     i_CLK_BYTE=byte, i_LOCK_RAW=lock_raw, i_RST_SUP=rst_sup, i_RST_LINK=0,
                     o_RESET=reset_pll, o_RST_BYTE=rst_byte),
             Instance("init_sequencer", name="seq", p_CLK_BYTE_HZ=55_000_000,
                      p_WARM_VIDEO=Instance.PreformattedParam("1'b1" if warm_video else "1'b0"), **byte_domain,
                      o_INIT_REQ=seq_req, i_INIT_READY=init_ready, i_INIT_NEXT=init_next,
                     o_INIT_LAST=init_last, o_INIT_BYTE=init_byte, i_INIT_DONE_TX=init_done_tx,
                      o_INIT_DONE=init_done, o_PREPARE_CLK=prepare_clk),
            Instance("video_source", name="video", p_WHITE=Instance.PreformattedParam("1'b1" if white else "1'b0"),
                     **byte_domain, i_INIT_DONE=0 if lp_only else init_done, i_VID_RD=vid_rd,
                     o_VID_REQ=vid_req, o_VID_LINE_RDY=vid_line_rdy, o_VID_WORD=vid_word),
            Instance("mipi_tx", name="tx", p_LP_DIV=6,
                       p_T_CLK_START=0 if data_timing else 27, p_T_LPX=5 if data_timing else 4,
                       p_T_PREP=3, p_T_ZERO=7, p_T_TRAIL=4,
                        p_C_LINE=1166 if (panel_line_2120 or data_timing) else (1222 if panel_video else 1168),
                        p_DATA_TIMING=Instance.PreformattedParam("1'b1" if data_timing else "1'b0"),
                        p_START_CLK_ONCE=Instance.PreformattedParam("1'b1" if panel_line_2120 else "1'b0"),
                        p_V_FRONT_PORCH=15 if panel_frame_743 else 22,
                       p_FRAME_MODE=2 if panel_video else 1, **byte_domain,
                      i_INIT_REQ=init_req, o_INIT_READY=tx_ready, o_INIT_DONE_TX=init_done_tx,
                     i_INIT_BYTE=init_byte, i_INIT_LAST=init_last, o_INIT_NEXT=init_next,
                     i_VID_REQ=vid_req, i_VID_LINE_RDY=vid_line_rdy, i_VID_WORD=vid_word, o_VID_RD=vid_rd,
                     i_READY=ready, i_LOCK=lock, o_HS_REQ=hs_req, o_CLK_REQ=clk_req,
                     o_LP_P=lp_p, o_LP_N=lp_n, o_HS_BYTE0=hs_byte0, o_HS_BYTE1=hs_byte1),
             Instance("phy", name="link", p_USE_IODELAY=Instance.PreformattedParam("1'b1" if delay else "1'b0"),
                        p_DATA_ONLY=Instance.PreformattedParam("1'b1" if data_only else "1'b0"),
                        p_DATA_TIMING=Instance.PreformattedParam("1'b1" if data_timing else "1'b0"),
                        p_KEEP_VIDEO_CLK=Instance.PreformattedParam("1'b1" if keep_video_clk else "1'b0"),
                        p_STOCK_CLK_OSER8=Instance.PreformattedParam("1'b1" if stock_clk_oser8 else "1'b0"),
                        p_START_CLK_ONCE=Instance.PreformattedParam("1'b1" if panel_line_2120 else "1'b0"),
                      p_STATIC_DELAY_TAPS=clock_taps, i_CLK_REF=ref, i_RST_BYTE=rst_byte, i_RESET=reset_pll,
                       i_HS_REQ=hs_req, i_CLK_REQ=clk_req,
                       i_PREPARE_CLK=prepare_clk if early_video_clk and not lp_only else 0,
                       i_PRE_LP_ACTIVE=pre_lp_active, i_PRE_LP_PN=pre_lp_pn,
                      i_LP_P=lp_p, i_LP_N=lp_n,
                     i_HS_BYTE0=hs_byte0, i_HS_BYTE1=hs_byte1, o_CLK_BYTE=byte, o_LOCK_RAW=lock_raw,
                      o_LOCK=lock, o_READY=ready, o_ISO=iso, **phy_startup, **pads),
        ]


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     epilog="Usa make para seleccionar el perfil funcional.")
    parser.add_argument("--output-dir", type=Path, required=True)
    parser.add_argument("--rom-include", type=Path, default=ROOT / "build/init_sequencer")
    parser.add_argument("--panel-video", action="store_true", help="Modo LT031MDZ4000 de 60 Hz")
    parser.add_argument("--keep-video-clk", action="store_true", help="Sostener CLK entre ráfagas de vídeo")
    parser.add_argument("--panel-line-2120", action="store_true", help="Líneas de 21,20 µs con CLK sostenido")
    parser.add_argument("--early-video-clk", action="store_true", help="Activar CLK en el último ms de espera LP")
    parser.add_argument("--panel-frame-743", action="store_true", help="743 líneas por cuadro con CLK adelantado")
    parser.add_argument("--warm-video", action="store_true", help="Omitir LPDT para un panel ya configurado")
    parser.add_argument("--stock-clk-oser8", action="store_true", help="CLK reenviado con OSER8 y CLKOUTP")
    parser.add_argument("--panel-startup", choices=("lp", "video"),
                        help="Añadir prearranque con la ROM capturada")
    parser.add_argument("--panel-ctrl-pad", action="store_true",
                        help="Conectar el pulso de arranque al pin 26")
    parser.add_argument("--bl-full-active-low", action="store_true",
                        help="Ensayar brillo máximo con PWM activo bajo")
    pattern = parser.add_mutually_exclusive_group(required=True)
    pattern.add_argument("--bars", action="store_true", help="Barras fijas")
    pattern.add_argument("--white", action="store_true", help="Blanco fijo, mismo encuadre")
    parser.add_argument("--delay", action="store_true", help="Ensayar el IODELAY de 32 taps")
    parser.add_argument("--clock-taps", type=int, default=32, help="Taps de IODELAY con --delay (32 por defecto)")
    parser.add_argument("--data-only", action="store_true",
                         help="Experimental: HS_CLK aislado, LP_CLK=11 en init y 00 en video")
    parser.add_argument("--data-timing", action="store_true",
                        help="Perfil temporal experimental de 1166 ciclos, requiere --data-only")
    args = parser.parse_args()
    if args.panel_startup and (args.data_only or args.warm_video):
        parser.error("--panel-startup requiere el enlace completo y la ROM capturada")
    if args.data_only and args.delay:
        parser.error("--data-only y --delay son incompatibles")
    if args.data_timing and not args.data_only:
        parser.error("--data-timing requiere --data-only")
    if args.data_only and (args.panel_video or args.keep_video_clk):
        parser.error("--panel-video y --keep-video-clk requieren el reloj diferencial")
    if args.panel_line_2120 and not (args.panel_video and args.keep_video_clk):
        parser.error("--panel-line-2120 requiere --panel-video y --keep-video-clk")
    if args.early_video_clk and not args.panel_line_2120:
        parser.error("--early-video-clk requiere --panel-line-2120")
    if args.panel_frame_743 and not args.early_video_clk:
        parser.error("--panel-frame-743 requiere --early-video-clk")
    if args.warm_video and not args.panel_frame_743:
        parser.error("--warm-video requiere --panel-frame-743")
    if args.stock_clk_oser8 and (not args.panel_frame_743 or args.delay):
        parser.error("--stock-clk-oser8 requiere --panel-frame-743 y no admite --delay")
    if not 0 <= args.clock_taps <= 127 or (args.clock_taps != 32 and not args.delay):
        parser.error("--clock-taps requiere --delay y un valor entre 0 y 127")

    platform = Platform(mixed_phy=True, data_only=args.data_only)
    # LiteX exports a build script too. Disable its packaging step for this target.
    platform.toolchain.packer_cmd = "false"
    platform.toolchain._synth_opts += " -nobram"
    platform.add_verilog_include_path(str(args.rom_include.resolve()))
    # Conservar el orden de lectura usado antes de aplanar phy/*/src.
    for pattern in ("phy/phy.v", "phy/clock_ddr.v", "phy/clock_gen.v", "phy/dphy_pads.v",
                    "phy/hs_serializer.v", "phy/*/*.v", "mipi_tx/*.v", "mipi_tx/*/*.v",
                    "init_sequencer/*.v", "video_source/*.v"):
        for source in sorted(RTL.glob(pattern)):
            if source != REG_0:
                platform.add_source(source)
    # Conservar la posición de reg_0 en el orden de síntesis.
    platform.add_source(REG_0)
    platform.add_source(RTL / "board/fpgbc_white_control.v")
    if args.panel_startup:
        platform.add_source(RTL / "board/panel_startup.v")
    platform.build(FPGBCWhiteTarget(platform, white=args.white, delay=args.delay,
                                    data_only=args.data_only, data_timing=args.data_timing,
                                    panel_video=args.panel_video, keep_video_clk=args.keep_video_clk,
                                    panel_line_2120=args.panel_line_2120, early_video_clk=args.early_video_clk,
                                    panel_frame_743=args.panel_frame_743, clock_taps=args.clock_taps,
                                      warm_video=args.warm_video, stock_clk_oser8=args.stock_clk_oser8,
                                      panel_startup=args.panel_startup,
                                      panel_ctrl_pad=args.panel_ctrl_pad,
                                      bl_full_active_low=args.bl_full_active_low),
                   build_dir=str(args.output_dir), build_name="fpgbc_white",
                   run=False, timingstrict=True)


if __name__ == "__main__":
    main()

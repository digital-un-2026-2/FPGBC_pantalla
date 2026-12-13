"""Exporta el TOP LP/HS de FPGBC para verificación offline."""

import argparse
from pathlib import Path

from migen import ClockDomain, Constant, Instance, Module, Signal

from gateware.platforms.fpgbc import Platform


class FPGBCTarget(Module):
    def __init__(self, platform, *, ppu=False):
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
        lp_p, lp_n = Signal(2, name="lp_p"), Signal(2, name="lp_n")
        hs_byte0, hs_byte1 = Signal(8, name="hs_byte0"), Signal(8, name="hs_byte1")
        byte_domain = dict(i_CLK_BYTE=byte, i_RST_BYTE=rst_byte)
        video_ports = dict(
            **byte_domain, i_INIT_DONE=init_done, i_VID_RD=vid_rd,
            o_VID_REQ=vid_req, o_VID_LINE_RDY=vid_line_rdy, o_VID_WORD=vid_word,
        )
        if ppu:
            pix_valid, pix_ready = (Signal(name=name) for name in ("pix_valid", "pix_ready"))
            pix_rgb565 = Signal(16, name="pix_rgb565")
            supervisor_rst, producer, supervisor_ports, burst_ports = self.connect_producer(
                platform, ref, rst_sup, byte, rst_byte, pix_ready, pix_valid, pix_rgb565, vid_rd
            )
            video = [
                *producer,
                Instance("ppu_video_source", name="video", **video_ports,
                         i_PIX_VALID=pix_valid, i_PIX_RGB565=pix_rgb565, o_PIX_READY=pix_ready),
            ]
        else:
            supervisor_rst, supervisor_ports, burst_ports = rst_byte, {}, {}
            video = self.scene_video(byte_domain, video_ports)
        pads = {
            f"o_{mode}_{lane}_{side}": platform.request(f"{mode}_{lane}_{side}")
            for mode in ("LP", "HS") for lane in ("D0", "D1", "CLK") for side in "PN"
        }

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
        self.specials += [
            Instance(
                "panel_startup", name="startup", i_CLK_REF=ref, i_CLK_BYTE=byte,
                i_CUT=cut, i_LP_DRIVEN=lp_driven, i_READY=ready, i_LOCK=lock,
                o_PRE_LP_ACTIVE=pre_lp_active, o_PRE_LP_PN=pre_lp_pn,
                o_INIT_ENABLE=init_enable, o_PANEL_CTRL=panel_ctrl,
            ),
            Instance("OBUF", name="panel_ctrl_buf", i_I=panel_ctrl,
                     o_O=platform.request("panel_ctrl_out")),
            Instance("board_control", name="control", i_CLK_REF=ref, i_CLK_BYTE=byte,
                     i_GLOBAL_RST_N=reset_n, i_RST_BYTE=rst_byte, i_ISO=iso, i_INIT_DONE=init_done,
                     o_RST_SUP=rst_sup, o_BL_EN=bl_en, o_BL_PWM=bl_pwm),
            Instance("OBUF", name="en_buf", i_I=bl_en, o_O=platform.request("backlight_en")),
            Instance("OBUF", name="pwm_buf", i_I=bl_pwm, o_O=platform.request("backlight_pwm")),
            Instance("phy_supervisor", name="supervisor", i_CLK_REF=ref,
                     i_CLK_BYTE=byte, i_LOCK_RAW=lock_raw, i_RST_SUP=rst_sup, i_RST_LINK=0,
                     o_RESET=reset_pll, o_RST_BYTE=supervisor_rst, **supervisor_ports),
            Instance("init_sequencer", name="seq", p_CLK_BYTE_HZ=55_000_000, **byte_domain,
                     o_INIT_REQ=seq_req, i_INIT_READY=init_ready, i_INIT_NEXT=init_next,
                     o_INIT_LAST=init_last, o_INIT_BYTE=init_byte, i_INIT_DONE_TX=init_done_tx,
                     o_INIT_DONE=init_done, o_PREPARE_CLK=prepare_clk),
            *video,
            Instance("mipi_tx", name="tx", **byte_domain,
                     i_INIT_REQ=init_req, o_INIT_READY=tx_ready, o_INIT_DONE_TX=init_done_tx,
                     i_INIT_BYTE=init_byte, i_INIT_LAST=init_last, o_INIT_NEXT=init_next,
                     i_VID_REQ=vid_req, i_VID_LINE_RDY=vid_line_rdy, i_VID_WORD=vid_word, o_VID_RD=vid_rd,
                     i_READY=ready, i_LOCK=lock, o_HS_REQ=hs_req, o_CLK_REQ=clk_req,
                     o_LP_P=lp_p, o_LP_N=lp_n, o_HS_BYTE0=hs_byte0, o_HS_BYTE1=hs_byte1, **burst_ports),
            Instance("phy", name="link", i_CLK_REF=ref, i_RST_BYTE=rst_byte, i_RESET=reset_pll,
                     i_HS_REQ=hs_req, i_CLK_REQ=clk_req, i_PREPARE_CLK=prepare_clk,
                     i_PRE_LP_ACTIVE=pre_lp_active, i_PRE_LP_PN=pre_lp_pn, o_LP_DRIVEN=lp_driven,
                     i_LP_P=lp_p, i_LP_N=lp_n,
                     i_HS_BYTE0=hs_byte0, i_HS_BYTE1=hs_byte1, o_CLK_BYTE=byte, o_LOCK_RAW=lock_raw,
                     o_LOCK=lock, o_READY=ready, o_ISO=iso, **pads),
        ]

    @staticmethod
    def scene_video(byte_domain, video_ports):
        cmd_ready = Signal(name="cmd_ready")
        frame_advance = Signal(name="frame_advance")
        scene_cmd = {
            name: Signal(width, name=name.lower())
            for name, width in (
                ("CMD_VALID", 1), ("SET_SPRITE", 1), ("COMMIT", 1),
                ("SPR_ID", 2), ("SPR_X", 8), ("SPR_Y", 8),
                ("SPR_COLOR", 24), ("SPR_PATTERN", 2), ("SPR_ENABLE", 1),
            )
        }
        return [
            Instance("sprite_demo_motion", name="motion", **byte_domain, i_CMD_READY=cmd_ready,
                     i_FRAME_ADVANCE=frame_advance,
                     **{f"o_{name}": signal for name, signal in scene_cmd.items()}),
            Instance("video_source", name="video", **video_ports, o_CMD_READY=cmd_ready,
                     o_FRAME_ADVANCE=frame_advance,
                     i_WRITE_HUD=0, i_HUD_ROW=Constant(0, 4), i_HUD_COL=Constant(0, 4), i_HUD_CHAR=Constant(0, 8),
                     i_WRITE_PAT=0, i_WRITE_BG=0, i_WRITE_FONT=0,
                     i_MEM_ADDR=Constant(0, 10), i_MEM_DATA=Constant(0, 24),
                     **{f"i_{name}": signal for name, signal in scene_cmd.items()}),
        ]

    def connect_producer(self, platform, ref, rst_sup, byte, rst_byte,
                         pix_ready, pix_valid, pix_rgb565, vid_rd):
        producer = Instance(
            "ppu_test_producer", name="producer", i_CLK_BYTE=byte, i_RST_BYTE=rst_byte,
            i_PIX_READY=pix_ready, o_PIX_VALID=pix_valid, o_PIX_RGB565=pix_rgb565,
        )
        return rst_byte, [producer], {}, {}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output_dir", type=Path)
    parser.add_argument("sources", type=Path, nargs="+")
    args = parser.parse_args()
    platform = Platform()
    # LiteX exports a build script too. Disable its packaging step for this target.
    platform.toolchain.packer_cmd = "false"
    platform.toolchain._synth_opts += " -nobram"
    platform.add_verilog_include_path(str(args.output_dir.resolve()))
    for source in args.sources:
        platform.add_source(source.resolve())
    target = FPGBCTarget(platform)
    platform.build(target,
                   build_dir=str(args.output_dir), build_name="fpgbc",
                   run=False, timingstrict=True)


if __name__ == "__main__":
    main()

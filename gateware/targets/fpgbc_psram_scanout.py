"""Diagnóstico PSRAM/DSI en placa; scanout segmentado sólo offline."""

import argparse
from pathlib import Path
from types import SimpleNamespace

from migen import Array, Cat, ClockDomain, ClockDomainsRenamer, Constant, If, Instance, Memory, Mux, Signal
from migen.genlib.cdc import BusSynchronizer, MultiReg
from litex.build.generic_platform import IOStandard, Pins
from litex.soc.cores.clock.gowin_gw2a import GW2APLL
from litex.soc.cores.uart import RS232PHY
from litex.soc.interconnect import wishbone

from gateware.platforms.fpgbc import Platform
from gateware.psram import PSRAM, SIP_SIGNALS
from gateware.targets.fpgbc import FPGBCTarget


FB_BASE = 0x003C0000
FB_WORD = FB_BASE // 4
FB_END_WORD = FB_WORD + 360 * 180
TRACE_SAMPLES = 96


class ScanoutTarget(FPGBCTarget):
    def __init__(self, platform, scanout_enable=False, cs_low_limit=272):
        self.scanout_enable = scanout_enable
        self.cs_low_limit = cs_low_limit
        super().__init__(platform, ppu=True)

    def connect_producer(self, platform, ref, rst_sup, byte, rst_byte,
                         pix_ready, pix_valid, pix_rgb565, vid_rd):
        self.clock_domains.cd_sys = ClockDomain("sys")
        self.clock_domains.cd_sys2x = ClockDomain("sys2x")
        self.clock_domains.cd_diag = ClockDomain("diag", reset_less=True)
        self.clock_domains.cd_byte_mon = ClockDomain("byte_mon", reset_less=True)
        self.comb += [self.cd_diag.clk.eq(self.cd_sys.clk), self.cd_byte_mon.clk.eq(byte)]
        self.submodules.mem_pll = pll = GW2APLL(
            devicename=platform.devicename, device=platform.device, name="mem_pll"
        )
        pll.register_clkin(ref, 40e6)
        pll.create_clkout(self.cd_sys, 40e6, with_reset=False)
        pll.create_clkout(self.cd_sys2x, 80e6, with_reset=False)
        self.comb += pll.reset.eq(rst_sup)
        platform.add_period_constraint(self.cd_sys.clk, 25)
        platform.add_period_constraint(self.cd_sys2x.clk, 12.5)

        supervisor_rst = Signal(name="supervisor_rst")
        supervisor_cut = Signal(name="supervisor_cut")
        wd_clk, wd_rst = Signal(), Signal()
        sys_ok, sys2x_ok = Signal(), Signal()
        mem_lock = Signal()
        self.specials += [
            MultiReg(pll.locked, mem_lock, "ref"),
            Instance("phy_supervisor_reset_sync", i_CLK=wd_clk, i_RESET_IN=rst_sup, o_RESET_OUT=wd_rst),
            Instance("phy_supervisor_watch", i_CLK_WD=wd_clk, i_RST_WD=wd_rst, i_RST_SUP=rst_sup,
                     i_CLK_WATCH=self.cd_sys.clk, o_OK=sys_ok),
            Instance("phy_supervisor_watch", i_CLK_WD=wd_clk, i_RST_WD=wd_rst, i_RST_SUP=rst_sup,
                     i_CLK_WATCH=self.cd_sys2x.clk, o_OK=sys2x_ok),
        ]

        pads = SimpleNamespace(**{field: platform.request(name)
                                 for field, (name, _) in SIP_SIGNALS.items()})
        reset_request = Signal()
        self.submodules.ram = ram = PSRAM(pads, reset_request, self.cs_low_limit)
        bus = ram.raw_bus
        scanout = wishbone.Interface(data_width=32, address_width=32, bursting=True)
        load_adr = Signal(20)
        load_data = Signal(32)
        load_cyc, load_we, load_ack, load_err = (Signal() for _ in range(4))
        verified, load_fault, fb_valid = (Signal() for _ in range(3))
        scanout_rst = Signal()
        self.specials += [
            Instance(
                "ppu_psram_loader", i_CLK_SYS=self.cd_sys.clk, i_RST_SYS=ram.rst_sys,
                i_MEM_READY=ram.ready, i_MEM_IDLE=ram.idle, i_SCANOUT_ENABLE=int(self.scanout_enable),
                o_WB_CYC=load_cyc, o_WB_WE=load_we, o_WB_ADR=load_adr, o_WB_DAT_W=load_data,
                i_WB_ACK=load_ack, i_WB_ERR=load_err, i_WB_DAT_R=bus.dat_r,
                o_VERIFIED=verified, o_FAULT=load_fault, o_FB_VALID=fb_valid,
            ),
            Instance(
                "ppu_framebuffer_reset", i_CLK_SYS=self.cd_sys.clk, i_CLK_BYTE=byte,
                i_RST_SYS_REQ=~fb_valid | ram.cut, i_RST_BYTE_REQ=supervisor_rst,
                o_RST_SYS=scanout_rst, o_RST_BYTE=rst_byte,
            ),
            Instance(
                "ppu_framebuffer_reader", p_FB_BASE=FB_BASE,
                i_CLK_SYS=self.cd_sys.clk, i_RST_SYS=scanout_rst, i_CLK_BYTE=byte, i_RST_BYTE=rst_byte,
                o_WB_CYC=scanout.cyc, o_WB_STB=scanout.stb, o_WB_WE=scanout.we,
                o_WB_ADR=scanout.adr, o_WB_SEL=scanout.sel, o_WB_DAT_W=scanout.dat_w,
                o_WB_CTI=scanout.cti, o_WB_BTE=scanout.bte, i_WB_ACK=scanout.ack,
                i_WB_ERR=scanout.err, i_WB_DAT_R=scanout.dat_r,
                i_PIX_READY=pix_ready, o_PIX_VALID=pix_valid, o_PIX_RGB565=pix_rgb565,
            ),
        ]
        load_active = Signal()
        load_legal = Signal()
        load_error = Signal()
        segment_cyc = Signal()
        segment_last = Signal()
        segment_fault = Signal(2)
        elapsed = Signal(12)
        fault = Signal(2)
        reader_owner = Signal()
        was_active = Signal()
        beat = Signal(8)
        service_max = Signal(12)
        lines = Signal(32)
        over_budget = Signal(32)
        max_row = Signal(9)
        row = Signal(9)
        if self.scanout_enable:
            self.specials += Instance(
                "ppu_psram_segmenter", i_CLK_SYS=self.cd_sys.clk, i_RST_SYS=scanout_rst,
                i_ENABLE=reader_owner & ram.ready & ~ram.cut,
                i_WB_CYC=scanout.cyc, i_WB_STB=scanout.stb,
                i_WB_LEGAL=(scanout.adr >= FB_WORD) & (scanout.adr < FB_END_WORD) & ~scanout.we,
                o_WB_ACK=scanout.ack, o_WB_ERR=scanout.err,
                o_RAW_CYC=segment_cyc, o_RAW_LAST=segment_last,
                i_RAW_ACK=bus.ack, i_ACCEPT_READ=ram.accept_read,
                i_CORE_IDLE=ram.core_idle, i_CORE_READ_ACTIVE=ram.core_read_active,
                i_MEM_IDLE=ram.idle, i_HIGH_OK_SYS=ram.high_ok_sys, i_RX_LAST=ram.rx_last,
                o_FAULT=segment_fault,
            )
        self.comb += [
            reader_owner.eq(fb_valid & ~scanout_rst),
            load_active.eq(ram.ready & ~ram.cut & ~fb_valid & load_cyc),
            load_legal.eq((load_adr >= FB_WORD) & (load_adr < FB_END_WORD)),
            load_error.eq(load_active & (~load_legal | (elapsed == 2047))),
            bus.cyc.eq(Mux(fb_valid, segment_cyc, load_active & load_legal)),
            bus.stb.eq(bus.cyc),
            bus.we.eq(Mux(reader_owner, scanout.we, load_we)),
            bus.adr.eq(Mux(reader_owner, scanout.adr, load_adr)),
            bus.dat_w.eq(Mux(reader_owner, scanout.dat_w, load_data)),
            bus.sel.eq(Mux(reader_owner, scanout.sel, 15)),
            bus.cti.eq(Mux(reader_owner, Mux(segment_last, 0b111, scanout.cti), 0)),
            bus.bte.eq(Mux(reader_owner, scanout.bte, 0)),
            scanout.dat_r.eq(bus.dat_r),
            load_ack.eq(load_active & bus.cyc & bus.ack & ~load_error),
            load_err.eq(load_error),
        ]
        # elapsed vale 0 en el primer ↑ que ve CYC alto: el lanzamiento
        # registrado ocurrió en el ↑ anterior.
        self.sync += [
            If(~Mux(reader_owner, scanout.cyc, load_active), elapsed.eq(0))
            .Elif(elapsed != 2047, elapsed.eq(elapsed + 1)),
            was_active.eq(scanout.cyc),
            If(~scanout.cyc, beat.eq(0)),
            If(scanout.ack,
               If(beat == 179,
                  lines.eq(lines + 1), row.eq(Mux(row == 359, 0, row + 1)),
                  If(elapsed + 1 > service_max, service_max.eq(elapsed + 1), max_row.eq(row)),
                  If(elapsed + 1 > 1429, over_budget.eq(over_budget + 1)))
               .Else(beat.eq(Mux(was_active, beat + 1, 1)))),
        ]

        # La UART y el registro de fallo están en diag: mismos 40 MHz,
        # fuera del reset de transacciones.
        serial = platform.request("serial")
        self.submodules.serial = uart = ClockDomainsRenamer("diag")(RS232PHY(serial, 40e6))
        force_reset = Signal(4)
        armed = Signal()
        injected = Signal(16)
        recovery = Signal()
        base_ack = Signal(2)
        mismatch = Signal()
        mismatch_adr = Signal(20)
        mismatch_expected = Signal(32)
        mismatch_received = Signal(32)
        rst_diag = Signal()
        self.specials += Instance("phy_supervisor_reset_sync", i_CLK=self.cd_sys.clk,
                                  i_RESET_IN=rst_sup, o_RESET_OUT=rst_diag)
        command = uart.source.valid
        self.comb += [
            uart.source.ready.eq(1),
            reset_request.eq(rst_sup | supervisor_cut | ~pll.locked | ~mem_lock
                             | ~sys_ok | ~sys2x_ok | (force_reset != 0) | (fault != 0)),
        ]
        self.sync.diag += [
            If(rst_diag,
               fault.eq(0), armed.eq(0), force_reset.eq(0), injected.eq(0),
               base_ack.eq(0), recovery.eq(0), mismatch.eq(0)
             ).Else(
                 If(~mismatch & load_ack & ~load_we & (bus.dat_r != load_data),
                    mismatch.eq(1), mismatch_adr.eq(load_adr),
                    mismatch_expected.eq(load_data), mismatch_received.eq(bus.dat_r)),
                If(segment_fault != 0, fault.eq(segment_fault))
                .Elif(load_error, fault.eq(Mux(load_legal, 1, 2)))
                .Elif(load_fault, fault.eq(3)),
                If(force_reset != 0, force_reset.eq(force_reset - 1)),
                If(command & (uart.source.data == ord("r")),
                   If((fault != 0) | ram.cs_fault,
                       fault.eq(0), force_reset.eq(15), mismatch.eq(0)
                   ).Else(
                       armed.eq(1),
                       If(verified & ~fb_valid, force_reset.eq(15)),
                   )),
                If(armed & ram.accept_read & ~ram.response & (bus.adr == FB_WORD + 180)
                   & (reader_owner | (not self.scanout_enable)),
                   force_reset.eq(15), armed.eq(0), injected.eq(injected + 1),
                   base_ack.eq(0), recovery.eq(1)),
                If(recovery & (bus.adr == FB_WORD),
                   If(load_ack & load_we, base_ack[0].eq(1)),
                   If(scanout.ack | (load_ack & ~load_we), base_ack[1].eq(1))),
            ),
        ]

        burst_start = Signal()
        byte_max, byte_wrap, byte_errors, payload_errors = (Signal(16) for _ in range(4))
        frames = Signal(32)
        self.specials += Instance(
            "ppu_psram_metrics", i_CLK_BYTE=byte, i_RST_BYTE=rst_byte,
            i_BURST_START=burst_start, i_VID_RD=vid_rd, o_BYTE_MAX=byte_max, o_BYTE_WRAP=byte_wrap,
            o_BYTE_ERRORS=byte_errors, o_PAYLOAD_ERRORS=payload_errors, o_FRAMES=frames,
        )
        self.submodules.byte_stats = byte_stats = BusSynchronizer(96, "byte_mon", "diag")
        self.submodules.cs_stats = cs_stats = BusSynchronizer(33, "sys2x", "diag")
        self.comb += [
            byte_stats.i.eq(Cat(byte_max, byte_wrap, byte_errors, payload_errors, frames)),
            cs_stats.i.eq(Cat(ram.cs_max, ram.cs_min_high, ram.cs_fault)),
        ]
        # Dos ventanas de la primera escritura y relectura tras configurar
        # SRAM. Retenerlas incluso si la comparación provoca MEM_CUT.
        trace_ready = Signal()
        trace_sample = Signal(16)
        if not self.scanout_enable:
            self.clock_domains.cd_trace = ClockDomain("trace", reset_less=True)
            self.comb += self.cd_trace.clk.eq(self.cd_sys2x.clk)
            verifying = Signal()
            verify_trace = Signal()
            self.sync += If(load_active & ~load_we, verifying.eq(1))
            self.specials += MultiReg(verifying, verify_trace, "trace")
            capture = Signal()
            read_window = Signal()
            complete = Signal()
            sample_index = Signal(max=2 * TRACE_SAMPLES)
            start_window = Signal()
            trace_mem = Memory(16, 2 * TRACE_SAMPLES, name="psram_trace")
            trace_write = trace_mem.get_port(write_capable=True, clock_domain="trace")
            trace_read = trace_mem.get_port(clock_domain="diag")
            self.specials += trace_mem, trace_write, trace_read
            self.comb += [
                start_window.eq(~capture & ~complete & ~ram.trace_sample[10] &
                                (verify_trace == read_window)),
                trace_write.adr.eq(sample_index),
                trace_write.dat_w.eq(ram.trace_sample),
                trace_write.we.eq(capture | start_window),
                trace_sample.eq(trace_read.dat_r),
            ]
            self.sync.trace += If(
                capture | start_window,
                capture.eq(1), sample_index.eq(sample_index + 1),
                If(sample_index == TRACE_SAMPLES - 1,
                   capture.eq(0), read_window.eq(1)
                ).Elif(sample_index == 2 * TRACE_SAMPLES - 1,
                       capture.eq(0), complete.eq(1)),
            )
            self.specials += MultiReg(complete, trace_ready, "diag")

        snapshot = Signal(264)
        offset = Signal(max=4 + 4 * TRACE_SAMPLES)
        last_offset = Signal.like(offset)
        sending = Signal()
        sending_trace = Signal()
        trace_offset = Signal.like(offset)
        if not self.scanout_enable:
            self.comb += trace_read.adr.eq(trace_offset[1:])
        self.comb += [
            uart.sink.valid.eq(sending),
            trace_offset.eq(offset - 4),
            uart.sink.data.eq(Mux(
                sending_trace & (offset >= 4),
                Mux(trace_offset[0], trace_sample[8:], trace_sample[:8]),
                Array(snapshot[i:i + 8] for i in range(0, 264, 8))[offset],
            )),
        ]
        self.sync.diag += If(
            ~sending & command & (uart.source.data == ord("s")),
            snapshot.eq(Cat(
                Constant(0x53, 8), verified, fb_valid, fault, armed,
                base_ack, ram.ready,
                service_max, Constant(0, 4), max_row, Constant(0, 7),
                lines, over_budget, byte_stats.o, cs_stats.o, Constant(0, 7), injected,
            )),
            sending.eq(1), sending_trace.eq(0), offset.eq(0), last_offset.eq(32),
        ).Elif(~sending & command & (uart.source.data == ord("v")),
               snapshot.eq(Cat(
                   Constant(0x56, 8), Constant(1, 8), Constant(13, 16),
                   mismatch, Constant(0, 7), mismatch_adr, Constant(0, 12),
                   mismatch_expected, mismatch_received,
               )),
               sending.eq(1), sending_trace.eq(0), offset.eq(0), last_offset.eq(16),
        ).Elif(~sending & command & (uart.source.data == ord("t")),
               snapshot.eq(Cat(Constant(0x54, 8), Constant(1, 8),
                               Mux(trace_ready, Constant(4 * TRACE_SAMPLES, 16), 0))),
               sending.eq(1), sending_trace.eq(1), offset.eq(0),
               last_offset.eq(Mux(trace_ready, 3 + 4 * TRACE_SAMPLES, 3)),
        ).Elif(sending & uart.sink.ready,
               If(offset == last_offset, sending.eq(0)).Else(offset.eq(offset + 1)))
        return (supervisor_rst, [], {"o_CLK_WD": wd_clk, "o_CUT_REQ": supervisor_cut},
                {"o_BURST_START": burst_start})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output_dir", type=Path)
    parser.add_argument("sources", type=Path, nargs="+")
    parser.add_argument("--scanout-enable", action="store_true",
                        help="perfil offline segmentado, sin bitstream para placa")
    parser.add_argument("--cs-limit-cycles", type=int, default=272)
    args = parser.parse_args()
    if not 0 < args.cs_limit_cycles <= 65535:
        parser.error("el límite CS# debe expresarse en 1..65535 ciclos sys2x")
    if args.scanout_enable and args.cs_limit_cycles != 272:
        parser.error("el perfil offline segmentado fija la guarda en 272 ciclos sys2x")

    platform = Platform()
    platform.add_extension([
        (name, 0, Pins(*(["X"] * size)), *([IOStandard("LVCMOS18")] if size > 1 else []))
        for name, size in SIP_SIGNALS.values()
    ])
    # Los cinco puertos escalares se renombran a [0] tras síntesis;
    # así coinciden con sip_cst sin crear salidas en el canal 1.
    for name, size in SIP_SIGNALS.values():
        if size == 1:
            platform.add_platform_command(f'IO_PORT "{name}[0]" IO_TYPE=LVCMOS18;')
    platform.toolchain.packer_cmd = "false"
    # Igual al target de placa: evitar que la ROM de init se convierta
    # en una BSRAM con CLK_BYTE invertido en una LUT. Los búferes PPU
    # conservan sus atributos explícitos ram_style="block".
    platform.toolchain._synth_opts += " -nobram"
    platform.add_verilog_include_path(str(args.output_dir.resolve()))
    for source in args.sources:
        platform.add_source(source.resolve())
    target = ScanoutTarget(platform, args.scanout_enable, args.cs_limit_cycles)
    platform.build(target, build_dir=str(args.output_dir), build_name="fpgbc_psram_scanout",
                   run=False, timingstrict=True)


if __name__ == "__main__":
    main()

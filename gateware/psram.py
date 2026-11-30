"""Enlace privado de la PPU con el PHY SiP del LiteX fijado."""

from types import SimpleNamespace

from migen import ClockSignal, If, Instance, Module, ResetSignal, Signal
from migen.fhdl.specials import Tristate
from migen.genlib.cdc import MultiReg
from litex.soc.cores.ram.gowin_hyperram import GowinHyperRAM


SIP_SIGNALS = {
    "ck": ("O_psram_ck", 1),
    "ck_n": ("O_psram_ck_n", 1),
    "cs_n": ("O_psram_cs_n", 1),
    "rst_n": ("O_psram_reset_n", 1),
    "dq": ("IO_psram_dq", 8),
    "rwds": ("IO_psram_rwds", 1),
}


class PSRAM(Module):
    def __init__(self, pads, reset_request, cs_low_limit=272):
        self.ready = Signal()
        self.idle = Signal()
        self.cs_fault = Signal()
        self.cs_max = Signal(16)
        self.cs_min_high = Signal(16)
        self.rst_sys = Signal()
        self.cut = Signal()
        reset_n = Signal()
        raw = SimpleNamespace(
            clk=Signal(2), clk_n=Signal(2), dq=pads.dq, rwds=pads.rwds,
            cs_n=Signal(2), rst_n=Signal(2),
        )
        controller = GowinHyperRAM(raw, sys_clk_freq=40e6, chip=0, data_width=8,
                                  clk_ratio="2:1", latency=7, latency_mode="fixed",
                                  cs_high_cycles=9, with_csr=False)
        ram = controller.hyperram
        core, phy = ram.core, ram.phy
        phy_fsm_idle = phy.fsm.ongoing("IDLE")
        core_fsm_idle = core.fsm.state == core.fsm.encoding["IDLE"]
        # Aislar el OEN en la frontera; los MultiReg internos retienen el
        # valor anterior si se para sys2x. Las dos Tristate son DQ y RWDS.
        fragment = controller.get_fragment()
        tristates = [item for item in fragment.specials if isinstance(item, Tristate)]
        if len(tristates) != 2:
            raise ValueError("Cambió la frontera de pads de GowinHyperRAM")
        for tristate in tristates:
            tristate.oe = tristate.oe & ~self.cut
        self._fragment += fragment
        self.raw_bus = core.bus
        self.accept_read = core.port.req_valid & core.port.req_ready & ~core.port.req_write
        self.response = core.port.rsp_valid

        rst_phy = Signal()
        phy_idle = Signal()
        phy_idle_sys = Signal()
        self.comb += [
            ResetSignal("sys").eq(self.rst_sys),
            ResetSignal("sys2x").eq(rst_phy),
            pads.ck.eq(raw.clk[0]),
            pads.ck_n.eq(raw.clk_n[0]),
            pads.cs_n.eq(raw.cs_n[0] | self.cut),
            pads.rst_n.eq(reset_n),
            phy_idle.eq(phy_fsm_idle & ~ram.tx_fifo.source.valid
                        & ~ram.rx_fifo.source.valid & ~ram.tx_cdc.source.valid
                        & raw.cs_n[0] & ~pads.ck[0]),
        ]
        self.specials += [
            MultiReg(phy_idle, phy_idle_sys),
            Instance(
                "ppu_psram_guard", p_CS_LOW_LIMIT=cs_low_limit,
                i_CLK_SYS=ClockSignal("sys"), i_CLK_SYS2X=ClockSignal("sys2x"),
                i_RESET_REQ=reset_request, i_CS_N_RAW=raw.cs_n[0], i_PHY_IDLE=phy_idle,
                o_MEM_CUT=self.cut, o_RESET_N=reset_n,
                o_RST_MEM_SYS=self.rst_sys, o_RST_MEM_SYS2X=rst_phy, o_MEM_READY=self.ready,
                o_CS_FAULT=self.cs_fault, o_CS_MAX_LOW=self.cs_max, o_CS_MIN_HIGH=self.cs_min_high,
            ),
        ]
        # Incluye la propagación del último marcador RX en el CDC. Reinicia
        # la confirmación al aceptar una solicitud, aun con CS# todavía alto.
        quiet = Signal(5)
        self.sync += If(
            self.raw_bus.cyc | ~phy_idle_sys | ~core_fsm_idle
            | ram.rx_cdc.source.valid | core.dat_rx_conv.source.valid,
            quiet.eq(0),
        ).Elif(quiet != 16, quiet.eq(quiet + 1))
        self.comb += self.idle.eq(self.ready & (quiet == 16))

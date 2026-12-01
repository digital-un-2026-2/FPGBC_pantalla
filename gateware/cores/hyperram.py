"""PSRAM SiP del GW2AR-18 como memoria Wishbone estándar de LiteX.

``GowinHyperRAM`` de LiteX mantiene CS# bajo mientras el maestro presente la
siguiente lectura adyacente cuando llega cada dato. Un DMA de vídeo encadena
lecturas sin fin y superaría el ``tCSM`` del dispositivo (4 µs de referencia,
ver ``docs/ppu_psram_burst_segmentation.md``). ``HyperRAMBurstLimiter`` se
coloca del lado esclavo y acota los ACK por selección: tras ``max_beats``
retiene la petición siguiente hasta ver CS# alto, el core cierra el comando
(``END``) y la petición abre otro. Sólo usa el bus y el pad CS#; no depende
de estados internos del core.
"""

from migen import If, Signal
from migen.genlib.cdc import MultiReg

from litex.gen import LiteXModule
from litex.soc.cores.ram.gowin_hyperram import GowinHyperRAM
from litex.soc.interconnect import wishbone

class HyperRAMBurstLimiter(LiteXModule):
    """Acota a ``max_beats`` los ACK Wishbone dentro de una misma selección CS#.

    ``bus`` es el lado maestro (conectar al SoC) y ``slave`` el bus del core.
    ``cs_n`` es el CS# que sale hacia el dispositivo.
    """
    def __init__(self, slave, cs_n, max_beats=20):
        if max_beats < 1:
            raise ValueError("max_beats debe ser al menos 1")
        self.bus = bus = wishbone.Interface(
            data_width = slave.data_width,
            adr_width  = slave.adr_width,
            addressing = slave.addressing,
            bursting   = slave.bursting,
        )
        self.hold = hold = Signal()

        # # #

        beats = Signal(max=max_beats)
        deselected = Signal()
        self.specials += MultiReg(cs_n, deselected)
        self.comb += [
            bus.connect(slave, omit={"cyc", "stb", "ack"}),
            slave.cyc.eq(bus.cyc & ~hold),
            slave.stb.eq(bus.stb & ~hold),
            bus.ack.eq(slave.ack & ~hold),
        ]
        # Un ACK tardío tras subir CS# pertenece a la selección cerrada.
        self.sync += If(deselected,
            beats.eq(0),
            hold.eq(0),
        ).Elif(slave.cyc & slave.stb & slave.ack,
            If(beats == max_beats - 1,
                beats.eq(0),
                hold.eq(1),
            ).Else(
                beats.eq(beats + 1),
            )
        )


class SiPPSRAM(LiteXModule):
    """Canal 0 de la PSRAM SiP con ráfagas acotadas, listo para ``add_slave``.

    Valores por defecto del diagnóstico validado en placa: PHY 2:1 sobre
    ``sys2x``, latencia fija 6 (traza de arranque 2×6 CK) y 9 ciclos de CS# alto.
    """
    def __init__(self, pads, sys_clk_freq, data_width = 8,clk_ratio="2:1", max_beats=20, latency=6, cs_high_cycles=9):
        self.ram = GowinHyperRAM(pads, sys_clk_freq=sys_clk_freq, chip=0, data_width=data_width,
                                 clk_ratio=clk_ratio, latency=latency, latency_mode="fixed",
                                 cs_high_cycles=cs_high_cycles, with_csr=False)
        self.limiter = HyperRAMBurstLimiter(self.ram.bus, pads.cs_n[0], max_beats=max_beats)
        self.bus = self.limiter.bus

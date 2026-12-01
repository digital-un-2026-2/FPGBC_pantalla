from litex.build.generic_platform import Pins, IOStandard, Misc, Subsignal
from litex.build.gowin.platform import GowinPlatform


_dsi_hs_pins = {"p": "117 115 113", "n": "116 114 112"}
_dsi_lp_pins = {"p": "122 124 126", "n": "123 125 128"}

_io = [
    ("clk40", 0, Pins("11"), IOStandard("LVCMOS33")),
    ("global_rst_n", 0, Pins("120"), IOStandard("LVCMOS25"), Misc("PULL_MODE=UP")),
    # IOL29B (BANK6): perfil de salida recuperado de original-a.bin.
    ("panel_ctrl_out", 0, Pins("26"), IOStandard("LVCMOS33"),
     Misc("DRIVE=8"), Misc("SLEW_RATE=SLOW"), Misc("PULL_MODE=UP")),
    # BANK5: LVCMOS33 candidato; el CSV identifica los pines, no mide VCCIO5.
    ("backlight_en", 0, Pins("46"), IOStandard("LVCMOS33"), Misc("PULL_MODE=NONE")),
    ("backlight_pwm", 0, Pins("47"), IOStandard("LVCMOS33"), Misc("PULL_MODE=NONE")),
    (
        "serial",
        0,
        Subsignal("rx", Pins("28")),
        Subsignal("tx", Pins("27")),
        IOStandard("LVCMOS33"),
    ),
]


def _dsi_pins():
    # Cada rama LP llega al conductor por 100 ohmios; HS llega directamente.
    # PULL_MODE=NONE solo rige tras configuración. Ver docs/hardware.md.
    for mode, pins, standard, extras in (
        ("LP", _dsi_lp_pins, "LVCMOS12", (Misc("DRIVE=8"), Misc("SLEW_RATE=FAST"))),
        ("HS", _dsi_hs_pins, "LVDS25", ()),
    ):
        for side, numbers in pins.items():
            for lane, pin in zip(("D0", "D1", "CLK"), numbers.split()):
                yield (f"{mode}_{lane}_{side.upper()}", pin,
                       (IOStandard(standard), Misc("PULL_MODE=NONE"), *extras))


def _dsi_resources():
    # Un recurso por pin para el target de referencia (nombres de puerto fijos)
    # y el mismo conjunto agrupado para el PHY LiteX (VideoGowinMIPIDSIPHY).
    pins = list(_dsi_pins())
    for name, pin, constraints in pins:
        yield (name, 0, Pins(pin), *constraints)
    yield ("mipi_dsi", 0, *[Subsignal(name.lower(), Pins(pin), *constraints)
                            for name, pin, constraints in pins])
    yield ("backlight", 0, Subsignal("en", Pins("46")), Subsignal("pwm", Pins("47")),
           IOStandard("LVCMOS33"), Misc("PULL_MODE=NONE"))


class Platform(GowinPlatform):
    default_clk_name = "clk40"
    default_clk_period = 1e9 / 40e6  # Periodo de 25ns / 40MHz

    def __init__(self):
        GowinPlatform.__init__(
            self,
            "GW2AR-LV18EQ144PC8/I7",
            [*_io, *_dsi_resources()],
            toolchain="apicula",
            devicename="GW2AR-18C",
        )
        # synth_gowin usa gw1n por defecto; necesitamos las celdas GW2A.
        self.toolchain._synth_opts += " -family gw2a"

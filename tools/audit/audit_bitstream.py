"""Audita la implementación del TOP LP/HS y sus fusibles DSI en memoria."""

import argparse
import json
from pathlib import Path
import re

from tools.audit.review_io import BACKLIGHT_PINS, DEVICE, expected_bel, io_attribute, load_reference
from tools.probes.dphy_pads.verify_route import audit_fuses, require, route_pips, verify_route


def verify_board_pins(top, db):
    package, device, _ = db.packages[DEVICE]
    pins = db.pinout[device][package]
    expected = (
        ("clk40", 11, "clk40_buf", "IBUF", "I", "LVCMOS33", None),
        ("global_rst_n", 120, "reset_buf", "IBUF", "I", "LVCMOS25", "UP"),
        ("backlight_en", BACKLIGHT_PINS["backlight_en"][0], "en_buf", "OBUF", "O", "LVCMOS33", "NONE"),
        ("backlight_pwm", BACKLIGHT_PINS["backlight_pwm"][0], "pwm_buf", "OBUF", "O", "LVCMOS33", "NONE"),
        ("panel_ctrl_out", 26, "panel_ctrl_buf", "OBUF", "O", "LVCMOS33", "UP"),
    )
    require("panel_ctrl_out" in top["ports"], "Falta la salida del pin 26")
    ctrl = top["cells"]["panel_ctrl_buf"]
    require(io_attribute(ctrl, "DRIVE") == "8" and io_attribute(ctrl, "SLEW_RATE") == "SLOW",
            "Pin 26: DRIVE o slew distintos del perfil original")
    require(any(top["netnames"].get(name, {}).get("bits") == ctrl["connections"]["I"]
                for name in ("panel_ctrl", "startup.PANEL_CTRL")),
            "El pin 26 no está conectado a PANEL_STARTUP.PANEL_CTRL")
    board_pads = {}
    for port, number, name, primitive, terminal, standard, pull in expected:
        cell = top["cells"][name]
        bel, *_ = expected_bel(db, pins[str(number)][0])
        require(cell["type"] == primitive and cell["attributes"]["NEXTPNR_BEL"] == bel
                and cell["connections"][terminal] == top["ports"][port]["bits"]
                and io_attribute(cell, "IO_TYPE") == standard
                and io_attribute(cell, "PULL_MODE") == pull,
                 f"{port}: pin, buffer o atributos incorrectos")
        if port.startswith("backlight_") or port == "panel_ctrl_out":
            pin_name = pins[str(number)][0]
            _, row, col, polarity = expected_bel(db, pin_name)
            bank = 6 if port == "panel_ctrl_out" else 5
            require(db.pin_bank[pin_name] == bank, f"{port}: no pertenece a BANK{bank}")
            board_pads[row, col, f"IOB{polarity}"] = (port, number, bank)
    return board_pads


def verify_board_clocks(top):
    cells, nets = top["cells"], top["netnames"]
    pll = cells["link.clocks.pll"]["connections"]
    require(pll["CLKIN"] == cells["clk40_buf"]["connections"]["O"] == nets["ref_clk"]["bits"],
            "La referencia de la PLL no viene del pin de 40 MHz")
    # nextpnr puede conservar otro alias para rst_byte. Identificar además
    # su fuente real, sin depender de qué nombre sobrevivió al aplanado.
    rearm = cells["supervisor.rearm.RST_BYTE_DFFP_Q"]
    require(rearm["type"] == "DFFP" and rearm["connections"]["CLK"] == nets["clk_byte"]["bits"],
            "RST_BYTE no sale del registro de rearme en CLK_BYTE")
    byte_reset = rearm["connections"]["Q"]
    if "rst_byte" in nets:
        require(nets["rst_byte"]["bits"] == byte_reset, "RST_BYTE tiene otra fuente")
    require(pll["RESET"] == nets["reset_pll"]["bits"] and pll["RESET"] != byte_reset,
            "Se mezclaron el reset de PLL y el reset de byte")
    require(pll["LOCK"] == nets["lock_raw"]["bits"], "LOCK_RAW no sale de la PLL")

    watchdog = cells["supervisor.watchdog_clock"]
    oscillator = cells["supervisor.oscillator"]
    wd_net = nets["supervisor.CLK_WD"]
    site = watchdog["attributes"]["NEXTPNR_BEL"].split("/")[0]
    require(oscillator["type"] == "OSC" and watchdog["type"] == "BUFG"
            and oscillator["connections"]["OSCOUT"] == wd_net["bits"]
            and watchdog["connections"]["I"] == nets["supervisor.OSC_CLK"]["bits"]
            and any(pip.startswith(f"{site}/CLK") for pip in route_pips(wd_net))
            and any(re.search(r"/SPINE\d+/BLBDCLK\d+$", pip) for pip in route_pips(wd_net)),
            "CLK_WD no entra en la red global por OSC y BUFG")

    clocks = ("ref_clk", "clk_byte", "supervisor.CLK_WD", "link.CLK_HS", "link.forwarded.PCLK_110")
    for clock in clocks:
        net = nets[clock]
        global_sites = {
            pip.split("/")[0] for pip in route_pips(net)
            if re.search(r"/CLK[0-2]/GB[0-7]0$", pip)
        }
        sinks = [
            (name, cell) for name, cell in cells.items()
            if cell["type"].startswith("DFF") and cell["connections"].get("CLK") == net["bits"]
        ]
        require(sinks, f"{clock}: sin registros asociados")
        for name, cell in sinks:
            require(cell["attributes"]["NEXTPNR_BEL"].split("/")[0] in global_sites,
                    f"{clock}: {name} sin conexión de reloj global")


def verify_video_memory(top, *, ppu):
    cells = top["cells"]
    ram_name = "video.lines.PIXELS.0.0"
    if ppu:
        ram = cells[ram_name]
        byte_clock = top["netnames"]["clk_byte"]["bits"]
        require(ram["type"] in {"DP", "SDP"}
                and ram["connections"]["CLKA"] == ram["connections"]["CLKB"] == byte_clock,
                "El búfer de PPU debe usar una BSRAM en el reloj de byte")
    else:
        require(ram_name not in cells, "La escena no debe contener el búfer de PPU")
    # Yosys materializa ceros para la RAM sin init del RTL. Sólo el búfer
    # de PPU puede traer esos parámetros; las ROM de la escena van en LUT.
    for name, cell in cells.items():
        init = [bits for key, bits in cell["parameters"].items() if key.startswith("INIT_RAM_")]
        require(not init or (ppu and name == ram_name and all(set(bits) == {"0"} for bits in init)),
                 f"{name}: BSRAM con datos iniciales fuera del búfer de PPU")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("build", type=Path)
    parser.add_argument("--output", type=Path, help="Escribir .fs nuevo tras auditar y verificar lectura")
    parser.add_argument("--ppu", action="store_true", help="Auditar el TOP de referencia con PPU")
    args = parser.parse_args()
    routed = args.build / "fpgbc_routed.json"
    top = json.loads(routed.read_text())["modules"]["top"]
    db, _, provenance = load_reference()
    board_pads = verify_board_pins(top, db)
    verify_board_clocks(top)
    verify_video_memory(top, ppu=args.ppu)

    # nextpnr conserva un solo nombre para cada red. Presentar las señales
    # de frontera del TOP con los nombres que usa la auditoría DPHY_PADS.
    phy_view = {
        **top,
        **{key: {name.removeprefix("link."): entry for name, entry in top[key].items()}
           for key in ("cells", "netnames")},
    }
    for expected, actual in (("CLK_BYTE", "clk_byte"), ("ISO", "iso")):
        phy_view["netnames"][expected] = top["netnames"][actual]
    pads = verify_route(phy_view, db, clock_taps=32)
    provenance["clock_delay_taps"] = 32
    print("PASS TOP: pines, relojes dedicados, serializadores locales y OEN dominados por ISO")

    report = audit_fuses(routed, pads, provenance, board_pads=board_pads, output=args.output,
                         omit_line_ram_init=args.ppu)
    output = args.build / "fuse_review.json"
    output.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    require(not report["errors"], "\n".join(report["errors"]))
    print(f"PASS fusibles DSI en memoria: {output}")


if __name__ == "__main__":
    try:
        main()
    except (KeyError, ValueError) as error:
        raise SystemExit(f"Fallo en la auditoría del TOP: {error}") from error

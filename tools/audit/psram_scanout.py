"""Comprueba la asignación SiP activa en el JSON enrutado y en la relectura."""

import argparse
import json
import re
from pathlib import Path


def audit_dsi(top):
    # El nextpnr SiP conserva otros alias y LUT de relleno sin salida.
    # Adoptar los nombres de frontera del verificador DSI existente.
    from tools.probes.dphy_pads.verify_route import load_reference, verify_route

    view = {
        **top,
        "cells": {name.removeprefix("link."): cell for name, cell in top["cells"].items()
                  if not cell["type"].startswith("LUT") or cell["connections"].get("F")},
        "netnames": {name.removeprefix("link."): net for name, net in top["netnames"].items()},
    }
    nets = view["netnames"]
    nets["CLK_BYTE"] = top["netnames"]["byte_mon_clk"]
    nets["ISO"] = top["netnames"]["link.ISO"]
    for branch in ("lp", "hs"):
        for group, pair in (("dat", "D0"), ("clk", "CLK")):
            bits = top["ports"][f"{branch.upper()}_{pair}_P"]["bits"]
            (pad,) = (cell for cell in view["cells"].values()
                      if cell["type"] in ("OBUF", "TBUF") and cell["connections"].get("O") == bits)
            (net,) = (entry for entry in top["netnames"].values()
                      if entry["bits"] == pad["connections"]["OEN"])
            nets[f"pads.oen_{branch}_{group}"] = net
    db, _, _ = load_reference()
    pads = verify_route(view, db)
    print(f"PASS DSI: {len(pads)} pads, serializadores, clocks y OEN desde ISO")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("routed", type=Path)
    parser.add_argument("sip_map", type=Path)
    parser.add_argument("--readback-cst", type=Path)
    parser.add_argument("--dsi-route", action="store_true",
                        help="Auditar también el perfil de integración con Pixi de pantalla")
    args = parser.parse_args()
    top = json.loads(args.routed.read_text())["modules"]["top"]
    sip = json.loads(args.sip_map.read_text())
    pins = {name: (row, column, half) for name, row, column, half, _ in sip["pins"]
            if name.endswith("[0]") or (name.startswith("IO_psram_dq") and column == 55)}
    pad_cells = {}
    for cell in top["cells"].values():
        port = {"IOBUF": "IO", "OBUF": "O"}.get(cell["type"])
        site = cell["attributes"].get("NEXTPNR_BEL")
        if port and site:
            (bit,) = cell["connections"][port]
            pad_cells[bit] = cell

    psram_ports = {(name, index): bit for name, port in top["ports"].items()
                   if name.startswith(("O_psram_", "IO_psram_"))
                   for index, bit in enumerate(port["bits"])}
    if len(psram_ports) != len(pins) or len(pins) != 13:
        raise ValueError("Se esperaba sólo el canal SiP 0 (13 pines)")
    readback = args.readback_cst.read_text() if args.readback_cst else None
    for name, (row, column, half) in pins.items():
        base, index = name.rstrip("]").split("[")
        bit = psram_ports.get((name, 0), psram_ports.get((base, int(index))))
        cell = pad_cells[bit]
        attrs = cell["attributes"]
        expected = f"X{column}Y{row}/IOB{half}"
        if attrs["NEXTPNR_BEL"] != expected or "&IO_TYPE=LVCMOS18" not in attrs:
            raise ValueError(f"{name}: se esperaba {expected} / LVCMOS18")
        if readback is not None:
            # Se comprueba el tipo y la posición del IOB habilitado, no la
            # ventana analógica DQ/RWDS ni todos los atributos eléctricos.
            instance = f"R{row + 1}C{column + 1}_{cell['type']}_{half}"
            if not re.search(rf'^IO_LOC "{instance}" ', readback, re.MULTILINE):
                raise ValueError(f"{name}: falta {instance} en la relectura")
    expected_plls = {"mem_pll": "X0Y45/PLL", "link.clocks.pll": "X55Y45/PLL"}
    for name, bel in expected_plls.items():
        pll = top["cells"][name]
        if pll["type"] != "rPLL" or pll["attributes"].get("NEXTPNR_BEL") != bel:
            raise ValueError(f"PLL fuera del BEL esperado: {name}")
    print(f"PASS SiP: {len(pins)} pines, canal 0, LVCMOS18 en CST, dos rPLL"
          + (", IOB de PSRAM presentes en relectura" if readback is not None else ""))
    if args.dsi_route:
        audit_dsi(top)


if __name__ == "__main__":
    main()

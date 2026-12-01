"""Audita y empaqueta el SoC LiteX (fpgbc_soc) con el codificador mixto validado.

Presenta ``dsi_phy`` (phy_core) con los nombres de ``phy.v`` y reutiliza sin
cambios ``verify_route`` y ``audit_fuses``: Apicula 0.32 con el ``place()``
adaptado de ``apicula_mixed.py`` (BANK1 con tres TLVDS_TBUF/LVDS25 a 2,5 V).
Sin ese codificador el banco HS no queda configurado como en el flujo validado.
"""

import argparse
import json
from pathlib import Path

from tools.audit.review_io import load_reference
from tools.probes.dphy_pads.verify_route import audit_fuses, require, verify_route


PORTS = {f"{mode}_{lane}_{side}": f"mipi_dsi_{mode}_{lane}_{side}".lower()
         for mode in ("LP", "HS") for lane in ("D0", "D1", "CLK") for side in "PN"}


def phy_view(top):
    """Vista del top con los nombres que esperan las auditorías de phy.v."""
    cells = {name.removeprefix("dsi_phy."): cell for name, cell in top["cells"].items()}
    nets = {name.removeprefix("dsi_phy."): net for name, net in top["netnames"].items()}
    ports = {**top["ports"], **{legacy: top["ports"][name] for legacy, name in PORTS.items()}}

    # nextpnr conserva un solo nombre por red: localizar cada red por los bits
    # de la celda que la usa y publicarla con el alias de phy.v (con su ROUTING).
    def alias(name, bits):
        if name in nets:
            require(nets[name]["bits"] == bits, f"{name}: alias con otros bits")
            return
        found = [net for net in nets.values() if net["bits"] == bits]
        require(found, f"No se encontró la red {name}")
        nets[name] = max(found, key=lambda net: "ROUTING" in net.get("attributes", {}))

    def pad(port):
        bits = ports[port]["bits"]
        cell, = (c for c in cells.values() if c["type"] in {"TBUF", "IOBUF", "TLVDS_TBUF", "OBUF"}
                 and c["connections"].get("O") == bits)
        return cell

    hclk = cells["forwarded.divider"]["connections"]["HCLKIN"]
    pll = top["cells"].get("video_pll")
    if pll is None:
        plls = [c for c in top["cells"].values()
                if c["type"] == "rPLL" and c["connections"].get("CLKOUT") == hclk]
        require(len(plls) == 1, "No se identificó una única PLL de vídeo")
        pll = plls[0]
    require(pll["type"] == "rPLL", "Falta la PLL de vídeo")
    cells["clocks.pll"] = pll
    alias("CLK_HS", pll["connections"]["CLKOUT"])
    alias("CLK_BYTE", pll["connections"]["CLKOUTD"])
    alias("forwarded.PCLK_110", cells["forwarded.divider"]["connections"]["CLKOUT"])
    for name, port in (("pads.oen_lp_dat", "LP_D0_P"), ("pads.oen_lp_clk", "LP_CLK_P"),
                       ("pads.oen_hs_dat", "HS_D0_P"), ("pads.oen_hs_clk", "HS_CLK_P")):
        alias(name, pad(port)["connections"]["OEN"])
    require("ISO" in nets, "No se encontró la red ISO del PHY")
    return {**top, "cells": cells, "netnames": nets, "ports": ports}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("routed_json", type=Path)
    parser.add_argument("--output", type=Path, help="escribir el .fs tras auditar y releer")
    args = parser.parse_args()
    top = json.loads(args.routed_json.read_text())["modules"]["top"]
    db, _, provenance = load_reference()
    pads = verify_route(phy_view(top), db, clock_taps=32)
    provenance["clock_delay_taps"] = 32
    print("PASS PHY: pines, relojes dedicados, serializadores locales y OEN dominados por ISO")
    report = audit_fuses(args.routed_json, pads, provenance, output=args.output,
                         omit_line_ram_init=True)
    review = args.routed_json.with_name("fuse_review.json")
    review.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    require(not report["errors"], "\n".join(report["errors"]))
    print(f"PASS fusibles DSI (BANK0 1,2 V LP; BANK1 2,5 V LVDS): {review}")


if __name__ == "__main__":
    try:
        main()
    except (KeyError, ValueError) as error:
        raise SystemExit(f"Fallo en la auditoría del SoC: {error}") from error

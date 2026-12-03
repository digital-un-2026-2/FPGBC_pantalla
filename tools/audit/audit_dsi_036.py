"""Audita el PHY DSI de un .fs generado con Apycula 0.36+psram.dsi.

No ejecuta el empaquetador: 0.36 reorganizó ``gowin_pack`` y ya no tiene el
``place()`` que observan ``apicula_mixed.py`` y ``audit_fuses`` (solo 0.32).
En su lugar:

1. Comprueba que ``gowin_pack.py`` corresponde a ``0.36+psram.dsi`` y contiene,
   una sola vez, los dos parches de ``tools/apicula/make_dsi_wheel.py``.
2. Reutiliza ``verify_route`` sobre el JSON enrutado (pines, BEL, LVDS25,
   TLVDS_TBUF P/N, serializadores, OEN dinámico e ISO).
3. Comprueba en el .fs que están activos todos los fusibles que codifican los
   atributos DSI esperados en cada pad (IOB) y banco (BANK0/BANK1).
4. Con ``--reference``, compara bit a bit las mismas zonas (IOB e IOLOGIC de
   los pads, BANK de cada banco) con un .fs del flujo 0.32 auditado y reporta
   las diferencias exactas (equivalencias comprobadas y puntos abiertos).

No sustituye una medición eléctrica ni la prueba en placa.
"""

import argparse
from hashlib import sha256
import importlib.metadata
import json
from pathlib import Path

import apycula
from apycula import attrids, chipdb
from apycula import gowin_pack as pack
from apycula.bslib import read_bitstream
from apycula.chipdb import load_chipdb

from tools.apicula.make_dsi_wheel import PATCHES
from tools.audit.audit_soc import phy_view
from tools.audit.review_fuses import fuses_present
from tools.probes.dphy_pads.verify_route import require, verify_route


APYCULA_VERSION = "0.36+psram.dsi"
BANKS = {
    0: {"BANK_VCCIO": "1.2"},
    1: {"BANK_VCCIO": "2.5", "LVDS_OUT": "ON"},
}


def patched_packer():
    """Hash del empaquetador y presencia única de cada parche DSI."""
    source = Path(pack.__file__).read_text()
    require(importlib.metadata.version("apycula") == APYCULA_VERSION,
            f"Se esperaba apycula {APYCULA_VERSION}")
    for _, patched in PATCHES:
        require(source.count(patched) == 1, "gowin_pack.py no contiene los parches DSI")
    return sha256(source.encode()).hexdigest()


def encode_iob_attrs(db, attrs):
    av = set()
    for name, value in attrs.items():
        chipdb.add_attr_val(db, "IOB", av, attrids.iob_attrids[name], attrids.iob_attrvals[value])
    return av


def mask(table):
    return set().union(*table.values()) if table else set()


def ones(tile, bits):
    return {bit for bit in bits if tile[bit[0]][bit[1]] == 1}


def owners(info_table, table, bits):
    """Entradas de la tabla que usan alguno de los bits (para documentar diferencias)."""
    info = {}
    for key, fuses in table.items():
        if fuses & bits:
            names = []
            for code in key:
                if not code:
                    continue
                attr, val = info_table[abs(code)]
                name = next((n for n, i in attrids.iob_attrids.items() if i == attr), str(attr))
                names.append(("!" if code < 0 else "") + f"{name}={attrids.iob_num2val.get(val, val)}")
            info[" ".join(names)] = sorted(fuses & bits)
    return info


def pad_zones(db, key):
    """Tesela y tablas (IOB, IOLOGIC) de un pad, con el desplazamiento de IOBB."""
    row, col, bel = key
    idx = bel[-1]
    offset = db[row, col].bels[bel].fuse_cell_offset
    if idx == "B" and offset:
        row, col = row + offset[0], col + offset[1]
    ttyp = db.grid[row][col]
    return (row, col), idx, ttyp, db.longval[ttyp][f"IOB{idx}"], db.shortval[ttyp].get(f"IOLOGIC{idx}", {})


def bank_table(db, bank):
    pos = db.bank_tiles[bank]
    ttyp = db.grid[pos[0]][pos[1]]
    table = db.longval[ttyp]["BANK"]
    return pos, ttyp, {k[1:]: v for k, v in table.items() if k[0] == bank}


def tiles(db, path):
    bitmap, *_ = read_bitstream(str(path))
    return chipdb.tile_bitmap(db, bitmap, empty=True)


def expected_pad_attrs(port, bank):
    if bank == 1:
        # TLVDS_TBUF: ambos lados del par llevan OEN dinámico (TRIMUX_PADDT/TO/ODMUX).
        attrs = {"IO_TYPE": "LVDS25", "BANK_VCCIO": "2.5", "PULLMODE": "NONE",
                 "OPENDRAIN": "OFF", "DIFFRESISTOR": "OFF", "ODMUX": "TRIMUX",
                 "ODMUX_1": "UNKNOWN", "TRIMUX_PADDT": "SIG", "TO": "SIG"}
        if port.endswith("_P"):
            attrs["LVDS_OUT"] = "ON"
        return attrs
    return {"IO_TYPE": "LVCMOS12", "BANK_VCCIO": "1.2", "PULLMODE": "NONE",
            "OPENDRAIN": "OFF", "LVDS_OUT": "OFF", "DRIVE": "8", "SLEWRATE": "FAST",
            "ODMUX": "TRIMUX", "ODMUX_1": "UNKNOWN", "TRIMUX_PADDT": "SIG", "TO": "SIG"}


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("routed_json", type=Path)
    parser.add_argument("bitstream", type=Path)
    parser.add_argument("--reference", type=Path, help=".fs del flujo 0.32 auditado")
    parser.add_argument("--output", type=Path, help="informe JSON")
    args = parser.parse_args()

    database = Path(apycula.__file__).parent / "GW2A-18C.msgpack.xz"
    db = load_chipdb(str(database))
    info_table = db.rev_logicinfo("IOB")
    report = {
        "electrical_validation": "NOT_MEASURED",
        "hardware_accessed": False,
        "apycula": APYCULA_VERSION,
        "packer_sha256": patched_packer(),
        "chipdb_sha256": sha256(database.read_bytes()).hexdigest(),
        "routed_json_sha256": sha256(args.routed_json.read_bytes()).hexdigest(),
        "bitstream_sha256": sha256(args.bitstream.read_bytes()).hexdigest(),
        "pads": {},
        "banks": {},
        "errors": [],
        "open_differences_vs_reference": [],
    }

    top = json.loads(args.routed_json.read_text())["modules"]["top"]
    pads = verify_route(phy_view(top), db, clock_taps=32)
    print("PASS JSON: 12 pads, LVDS25/TLVDS_TBUF en BANK1, IOLOGIC locales, OEN dinámico e ISO")

    cand = tiles(db, args.bitstream)
    ref = tiles(db, args.reference) if args.reference else None
    if ref is not None:
        report["reference_sha256"] = sha256(args.reference.read_bytes()).hexdigest()

    for key, (port, number, bank) in sorted(pads.items(), key=lambda item: item[1][1]):
        pos, idx, ttyp, iob, iologic = pad_zones(db, key)
        expected = expected_pad_attrs(port, bank)
        av = encode_iob_attrs(db, expected)
        expected_bits = chipdb.get_longval_fuses(db, ttyp, av, f"IOB{idx}")
        present = bool(expected_bits) and fuses_present(cand[pos], expected_bits)
        entry = {
            "pin": number,
            "bank": bank,
            "tile": list(pos),
            "expected_attributes": expected,
            "expected_fuse_count": len(expected_bits),
            "expected_fuses_present": present,
        }
        if not present:
            missing = sorted(expected_bits - ones(cand[pos], expected_bits))
            entry["missing_fuses"] = missing
            report["errors"].append(f"{port}: faltan fusibles esperados {missing}")
        if ref is not None:
            for zone, table in (("IOB", iob), ("IOLOGIC", iologic)):
                zone_mask = mask(table)
                only_ref = ones(ref[pos], zone_mask) - ones(cand[pos], zone_mask)
                only_cand = ones(cand[pos], zone_mask) - ones(ref[pos], zone_mask)
                entry[f"{zone}_equal_to_reference"] = not (only_ref or only_cand)
                if only_ref or only_cand:
                    entry[f"{zone}_only_in_reference"] = sorted(only_ref)
                    entry[f"{zone}_only_in_candidate"] = sorted(only_cand)
                    if zone == "IOB":
                        entry["IOB_diff_owners"] = owners(info_table, table, only_ref | only_cand)
                        report["open_differences_vs_reference"].append(
                            f"{port} (IOB): solo_ref={sorted(only_ref)}, solo_cand={sorted(only_cand)}"
                        )
        report["pads"][port] = entry

    for bank, expected in BANKS.items():
        pos, ttyp, table = bank_table(db, bank)
        av = encode_iob_attrs(db, expected)
        expected_bits = chipdb.get_bank_fuses(db, ttyp, av, "BANK", bank)
        present = bool(expected_bits) and fuses_present(cand[pos], expected_bits)
        entry = {
            "tile": list(pos),
            "expected_attributes": expected,
            "expected_fuse_count": len(expected_bits),
            "expected_fuses_present": present,
        }
        if not present:
            missing = sorted(expected_bits - ones(cand[pos], expected_bits))
            entry["missing_fuses"] = missing
            report["errors"].append(f"BANK{bank}: faltan fusibles esperados {missing}")
        if ref is not None:
            bank_mask = mask(table)
            only_ref = ones(ref[pos], bank_mask) - ones(cand[pos], bank_mask)
            only_cand = ones(cand[pos], bank_mask) - ones(ref[pos], bank_mask)
            entry["equal_to_reference"] = not (only_ref or only_cand)
            entry["bits_only_in_reference"] = sorted(only_ref)
            entry["bits_only_in_candidate"] = sorted(only_cand)
            if only_ref or only_cand:
                entry["only_in_reference_owners"] = owners(info_table, table, only_ref)
                entry["only_in_candidate_owners"] = owners(info_table, table, only_cand)
                report["open_differences_vs_reference"].append(
                    f"BANK{bank}: solo_ref={sorted(only_ref)}, solo_cand={sorted(only_cand)}"
                )
        report["banks"][bank] = entry

    if args.output:
        args.output.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    for error in report["errors"]:
        print(f"FALLO {error}")
    for diff in report["open_differences_vs_reference"]:
        print(f"DIF_REF {diff}")
    print("PASS fusibles DSI 0.36" if not report["errors"] else "FAIL fusibles DSI 0.36")
    return 1 if report["errors"] else 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (KeyError, ValueError) as error:
        raise SystemExit(f"Fallo en la auditoría DSI 0.36: {error}") from error

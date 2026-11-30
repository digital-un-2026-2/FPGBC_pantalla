#!/usr/bin/env python3
"""Genera apycula-<ver>.dsi a partir del wheel 0.36+psram de FPGBC_digital_UN.

Parches en apycula/gowin_pack.py (equivalentes a tools/audit/apicula_mixed.py
para 0.32), necesarios para las salidas HS TLVDS_TBUF del PHY DSI:

1. GW2A-18C: los bancos con salidas LVDS usan BANK_VCCIO=2.5 en vez del 1.2
   forzado desde apicula PR #535 (ver issue #534: el IDE elige 2,5 V para
   LVDS25). Con 1.2 V el panel no mostró imagen en placa.
2. TLVDS_TBUF con OEN dinámico: aplicar set_iobuf_attrs() como en IOBUF
   (TRIMUX_PADDT/TO = SIG) en P y N. Sin ello el triestado ignora el OEN.

Pendiente: la tesela del banco no lleva 2 bits que sí pone el flujo validado
(regla 2 del issue #534, IO_TYPE de banco).

Uso: python make_dsi_wheel.py <apycula-0.36+psram-py3-none-any.whl> <outdir>
"""

import base64
import hashlib
import os
import re
import sys
import zipfile

PACK = "apycula/gowin_pack.py"

PATCHES = (
    ("""class GW2A_18C(GW2A):
    \"\"\" GW2A-18C chip. Tangnano20k board \"\"\"
    def __init__(self, cli_args: CliArgs, pnr: Netlist):
        super().__init__(cli_args, pnr)
""", """class GW2A_18C(GW2A):
    \"\"\" GW2A-18C chip. Tangnano20k board \"\"\"
    def __init__(self, cli_args: CliArgs, pnr: Netlist):
        super().__init__(cli_args, pnr)

    def get_lvds_bank_vccio(self) -> str:
        \"\"\" FPGBC: bancos LVDS25 a 2,5 V (IDE de Gowin; validado en placa) \"\"\"
        return "2.5"
"""),
    ("""        if bel.is_mipi_out():
            av = self.set_io_attrvals(bel, self.default_mipi_tlvds_tbuf_attrs, defaults_only = True)
        else:
            av = self.set_io_attrvals(bel, self.default_tlvds_tbuf_attrs, force_attrs = {'DRIVE': '0', 'BANK_VCCIO': self.get_lvds_bank_vccio()})
""", """        if bel.is_mipi_out():
            av = self.set_io_attrvals(bel, self.default_mipi_tlvds_tbuf_attrs, defaults_only = True)
        else:
            # FPGBC: OEN dinámico como en process_IOBUF (TRIMUX_PADDT/TO = SIG).
            # El lado N es otra celda sin OEN: usar el del lado P del par.
            p_bel = bel if bel.idx_str == 'A' else bank_desc.get_bel_by_xy(bel.x, bel.y, 'A')
            oen = p_bel.get_iob_pin_net('OEN') if p_bel else None
            dynamic_oen = bool(oen) and oen not in {IO_BEL_NET_GND, IO_BEL_NET_VCC}
            defaults = [(attr, val) for attr, val in self.default_tlvds_tbuf_attrs
                        if not (dynamic_oen and attr in {'TRIMUX_PADDT', 'TO', 'ODMUX_1'})]
            av = self.set_io_attrvals(bel, defaults, force_attrs = {'DRIVE': '0', 'BANK_VCCIO': self.get_lvds_bank_vccio()})
            if dynamic_oen:
                self.set_iobuf_attrs(p_bel, av)
"""),
)


def rec_hash(data):
    return "sha256=" + base64.urlsafe_b64encode(hashlib.sha256(data).digest()).rstrip(b"=").decode()


def main():
    src, outdir = sys.argv[1], sys.argv[2]
    base = re.match(r"apycula-([^-]+)-py3-none-any\.whl$", os.path.basename(src)).group(1)
    if not base.endswith("+psram"):
        sys.exit("Se espera el wheel 0.36+psram de FPGBC_digital_UN")
    new = f"{base}.dsi"
    old_info, new_info = f"apycula-{base}.dist-info", f"apycula-{new}.dist-info"
    with zipfile.ZipFile(src) as z:
        files = {n: z.read(n) for n in z.namelist() if not n.endswith("/")}

    source = files[PACK].decode()
    for old, patched in PATCHES:
        if source.count(old) != 1:
            sys.exit("Punto de parche no encontrado una sola vez: cambió gowin_pack.py")
        source = source.replace(old, patched)
    compile(source, PACK, "exec")
    files[PACK] = source.encode()

    files = {(new_info + n[len(old_info):] if n.startswith(old_info + "/") else n): d
             for n, d in files.items()}
    meta_key = f"{new_info}/METADATA"
    meta = files[meta_key].decode()
    files[meta_key] = meta.replace(f"\nVersion: {base}\n", f"\nVersion: {new}\n", 1).encode()
    record_key = f"{new_info}/RECORD"
    files.pop(record_key, None)
    lines = [f"{n},{rec_hash(d)},{len(d)}" for n, d in sorted(files.items())] + [f"{record_key},,"]
    files[record_key] = ("\n".join(lines) + "\n").encode()

    os.makedirs(outdir, exist_ok=True)
    out = os.path.join(outdir, f"apycula-{new}-py3-none-any.whl")
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for n in sorted(files, key=lambda a: (a.startswith(new_info), a)):
            z.writestr(zipfile.ZipInfo(n, date_time=(2026, 1, 1, 0, 0, 0)), files[n],
                       zipfile.ZIP_DEFLATED)
    print(out)
    print("sha256", hashlib.sha256(open(out, "rb").read()).hexdigest())


if __name__ == "__main__":
    main()

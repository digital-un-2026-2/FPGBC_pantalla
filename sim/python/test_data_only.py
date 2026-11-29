"""Inyecciones del modo experimental; ninguna prueba autoriza la carga."""
import unittest

from gateware.platforms.fpgbc import Platform, _mixed_dsi_resources
from gateware.targets.fpgbc_white import FPGBCWhiteTarget
from tools.probes.dphy_pads.verify_route import verify_isolated_clock_pad, verify_route


class DataOnlyAuditTest(unittest.TestCase):
    def setUp(self):
        self.pad = {"type": "IOBUF", "parameters": {"NET_OEN": "VCC"},
                    "connections": {"OEN": [1]}}

    def check(self):
        verify_isolated_clock_pad(self.pad, [1])

    def test_static_off_is_accepted(self):
        self.check()

    def test_driven_clock_is_rejected(self):
        self.pad["connections"]["OEN"] = [0]
        with self.assertRaisesRegex(ValueError, "OEN=1"):
            self.check()

    def test_dynamic_oen_is_rejected(self):
        self.pad["connections"]["OEN"] = [42]
        with self.assertRaises(ValueError):
            self.check()

    def test_missing_or_dynamic_metadata_is_rejected(self):
        for metadata in ({}, {"NET_OEN": "NET"}):
            self.pad["parameters"] = metadata
            with self.assertRaises(ValueError):
                self.check()

    def test_differential_clock_is_rejected(self):
        self.pad["parameters"]["DIFF_TYPE"] = "TLVDS_TBUF"
        with self.assertRaises(ValueError):
            self.check()

    def test_output_buffer_is_rejected(self):
        self.pad["type"] = "OBUF"
        with self.assertRaises(ValueError):
            self.check()

    def test_unknown_variant_is_rejected_before_audit(self):
        with self.assertRaisesRegex(ValueError, "desconocida"):
            verify_route({}, None, "unchecked")

    def test_delay_and_data_only_are_incompatible(self):
        with self.assertRaisesRegex(ValueError, "DATA_ONLY"):
            FPGBCWhiteTarget(None, delay=True, data_only=True)

    def test_data_only_requires_mixed_platform(self):
        with self.assertRaisesRegex(ValueError, "DATA_ONLY"):
            Platform(data_only=True)

    def test_data_timing_requires_data_only(self):
        with self.assertRaisesRegex(ValueError, "DATA_TIMING"):
            FPGBCWhiteTarget(None, data_timing=True)

    def test_data_timing_rejects_external_clock_delay(self):
        with self.assertRaisesRegex(ValueError, "DATA_TIMING"):
            FPGBCWhiteTarget(None, data_only=True, data_timing=True, delay=True)

    def test_only_clock_hs_standard_changes(self):
        original = {r[0]: r for r in _mixed_dsi_resources()}
        candidate = {r[0]: r for r in _mixed_dsi_resources(data_only=True)}
        self.assertEqual(original.keys(), candidate.keys())
        for name, resource in original.items():
            if name in {"HS_CLK_P", "HS_CLK_N"}:
                self.assertEqual(candidate[name][3].name, "LVCMOS25")
                self.assertEqual(resource[3].name, "LVDS25")
                self.assertEqual(str(resource[2]), str(candidate[name][2]))
            else:
                self.assertEqual(str(resource), str(candidate[name]))


if __name__ == "__main__":
    unittest.main()

"""HydroLAKES normalisation keeps estimate status, units and unknown values."""

import unittest

from tools.geodata.hydrolakes import COUNTRIES, feature

SQUARE = {"type": "Polygon", "coordinates": [[[24, 61], [24.01, 61], [24.01, 61.01], [24, 61]]]}


def record(**overrides):
    values = {
        "Hylak_id": 42,
        "Lake_name": "",
        "Country": "Finland",
        "Continent": "Europe",
        "Lake_type": 1,
        "Lake_area": 1.5,
        "Shore_len": 7.2,
        "Vol_total": 3.0,
        "Vol_src": 3,
        "Depth_avg": 2.0,
        "Elevation": 85,
        "Pour_long": 24.005,
        "Pour_lat": 61.0,
    }
    values.update(overrides)
    return values


class HydroLakesTest(unittest.TestCase):
    def test_units_and_modelled_status(self):
        p = feature(record(), SQUARE)["properties"]
        self.assertEqual(p["source_id"], "42")
        self.assertEqual(p["country_code"], "FI")
        self.assertAlmostEqual(p["area_m2"], 1.5e6)
        self.assertAlmostEqual(p["volume_m3"], 3.0e6)
        self.assertAlmostEqual(p["shore_length_m"], 7200)
        self.assertEqual(p["depth_avg_status"], "modelled")
        self.assertIsNone(p["name"])

    def test_reported_volume_keeps_reported_status(self):
        p = feature(record(Vol_src=2, Lake_type=2, Lake_name=" Kuivajärvi "), SQUARE)["properties"]
        self.assertEqual(p["kind"], "reservoir")
        self.assertEqual(p["depth_avg_status"], "reported")
        self.assertEqual(p["name"], "Kuivajärvi")

    def test_missing_values_stay_unknown(self):
        p = feature(record(Depth_avg=-9999, Vol_total=0, Shore_len=None), SQUARE)["properties"]
        self.assertIsNone(p["depth_avg_m"])
        self.assertIsNone(p["depth_avg_status"])
        self.assertIsNone(p["volume_m3"])
        self.assertIsNone(p["shore_length_m"])

    def test_country_without_iso_code_keeps_source_name(self):
        p = feature(record(Country="Northern Cyprus"), SQUARE)["properties"]
        self.assertIsNone(p["country_code"])
        self.assertEqual(p["country_name"], "Northern Cyprus")

    def test_unknown_codes_are_rejected(self):
        for bad in ({"Country": "Atlantis"}, {"Lake_type": 9}, {"Vol_src": 7}, {"Lake_area": 0}):
            with self.assertRaises(ValueError):
                feature(record(**bad), SQUARE)

    def test_country_codes_are_iso_or_none(self):
        for code in COUNTRIES.values():
            self.assertTrue(code is None or (len(code) == 2 and code.isupper()))


if __name__ == "__main__":
    unittest.main()

"""SYKE depth zones keep measured class ranges and never invent depth for islands."""

import unittest

from tools.geodata.syke_depths import DATASET, depth_range, feature

SQUARE = {"type": "Polygon", "coordinates": [[[0, 0], [10, 0], [10, 10], [0, 0]]]}


def record(**overrides):
    values = {
        "Syvyysvali": "1,5-3",
        "SyvMittaus": "14.932.1.001.000",
        "SyvMitta_1": "Kyyvesi",
        "JarviTunnu": "14.932.1.001",
    }
    values.update(overrides)
    return values


class SykeDepthsTest(unittest.TestCase):
    def test_parses_decimal_comma_ranges(self):
        self.assertEqual(depth_range("0-1,5"), (0.0, 1.5))
        self.assertEqual(depth_range("45-50"), (45.0, 50.0))

    def test_islands_and_missing_classes_have_no_depth(self):
        self.assertIsNone(depth_range("Saari"))
        self.assertIsNone(depth_range(None))
        self.assertIsNone(feature(1, record(Syvyysvali="Saari"), SQUARE))

    def test_rejects_unknown_or_inverted_classes(self):
        for label in ("deep", "3", "6-3", "-1-2"):
            with self.subTest(label=label), self.assertRaises(ValueError):
                depth_range(label)

    def test_feature_keeps_lake_and_survey_references(self):
        p = feature(7, record(), SQUARE)["properties"]
        self.assertEqual(p["source_id"], "7")
        self.assertEqual(p["lake_ref"], "14.932.1.001")
        self.assertEqual((p["depth_min_m"], p["depth_max_m"]), (1.5, 3.0))

    def test_missing_lake_reference_stays_null(self):
        self.assertIsNone(feature(1, record(JarviTunnu=None), SQUARE)["properties"]["lake_ref"])

    def test_dataset_is_measured_mode_a_with_attribution(self):
        self.assertEqual(DATASET["mode"], "A")
        self.assertEqual(DATASET["srid"], 3067)
        self.assertEqual(DATASET["attribution"], "Lähde: SYKE")


if __name__ == "__main__":
    unittest.main()

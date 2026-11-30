"""Provenance and spatial-role checks for public Japanese lake anchors."""

import copy
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.japan_waterbody_anchors import contains, validate

ROOT = Path(__file__).resolve().parents[3]


class JapanWaterbodyAnchorsTest(unittest.TestCase):
    def setUp(self):
        self.data = json.loads(
            (ROOT / "tools/bite_research/japan_waterbody_anchors.json").read_text()
        )

    def test_pinned_sources_and_four_lake_crosswalks(self):
        self.assertEqual(validate(ROOT, self.data)["matched_scoped_reports"], 14)
        self.assertEqual(len(self.data["anchors"]), 4)

    def test_private_position_cannot_be_claimed(self):
        data = copy.deepcopy(self.data)
        data["anchors"][0]["angler_position_known"] = True
        with self.assertRaises(ValueError):
            validate(ROOT, data)

    def test_coordinate_order_and_geometry_are_verified(self):
        data = copy.deepcopy(self.data)
        data["anchors"][0]["reference_lon_lat"].reverse()
        with self.assertRaises(ValueError):
            validate(ROOT, data)

    def test_duplicate_reports_do_not_expand_coverage(self):
        data = copy.deepcopy(self.data)
        anchor = data["anchors"][0]
        anchor["matched_reports"].append(anchor["matched_reports"][0])
        with self.assertRaises(ValueError):
            validate(ROOT, data)

    def test_point_shift_inside_same_polygon_fails_gsi_link(self):
        data = copy.deepcopy(self.data)
        data["anchors"][0]["reference_lon_lat"][0] += 0.00001
        with self.assertRaises(ValueError):
            validate(ROOT, data)

    def test_wrong_report_identity_with_same_asset_sha_fails(self):
        data = copy.deepcopy(self.data)
        data["anchors"][0]["matched_reports"][0]["report_id"] = "999999999"
        with self.assertRaises(ValueError):
            validate(ROOT, data)

    def test_locator_must_occur_in_specific_report_location_field(self):
        data = copy.deepcopy(self.data)
        anchor = data["anchors"][0]
        anchor["aliases"].append("nonexistent lake")
        anchor["matched_reports"][0]["source_name_locator"] = "nonexistent lake"
        with self.assertRaises(ValueError):
            validate(ROOT, data)

    def test_source_date_must_match(self):
        data = copy.deepcopy(self.data)
        data["anchors"][0]["matched_reports"][0]["local_date"] = "1900-01-01"
        with self.assertRaises(ValueError):
            validate(ROOT, data)

    def test_radius_cannot_be_arbitrarily_reduced(self):
        data = copy.deepcopy(self.data)
        data["anchors"][0]["within_waterbody_position_uncertainty_radius_m"] = 1
        with self.assertRaises(ValueError):
            validate(ROOT, data)

    def test_custom_data_directory_name(self):
        with tempfile.TemporaryDirectory() as directory:
            custom = Path(directory) / "custom-corpus"
            custom.mkdir()
            for name in ("japan-reports-20261130", "japan-waterbody-review-20261130"):
                (custom / name).symlink_to(ROOT / "research-data" / name, target_is_directory=True)
            self.assertEqual(
                validate(ROOT, self.data, data_root=custom)["matched_scoped_reports"], 14
            )

    def test_polygon_holes_are_excluded(self):
        geometry = {
            "type": "Polygon",
            "coordinates": [
                [[0, 0], [4, 0], [4, 4], [0, 4], [0, 0]],
                [[1, 1], [2, 1], [2, 2], [1, 2], [1, 1]],
            ],
        }
        self.assertTrue(contains([3, 3], geometry))
        self.assertFalse(contains([1.5, 1.5], geometry))
        self.assertFalse(contains([5, 5], geometry))


if __name__ == "__main__":
    unittest.main()

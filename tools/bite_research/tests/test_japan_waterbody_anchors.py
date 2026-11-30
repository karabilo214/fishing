"""Provenance and spatial-role checks for public Japanese lake anchors."""

import copy
import hashlib
import json
import shutil
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.japan_waterbody_anchors import contains, validate
from tools.bite_research.tests.test_japan_scope import document


class JapanWaterbodyAnchorsTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        data_root = self.root / "research-data"
        metadata = data_root / "japan-waterbody-review-20261130"
        reports = data_root / "japan-reports-20261130"
        metadata.mkdir(parents=True)
        reports.mkdir()
        url = "https://maps.gsi.go.jp/#15/35.4/138.8/"
        source = f'<table><tr><td><a href="{url}">Synthetic Lake</a></td></tr></table>'.encode()
        geometry = {
            "type": "Feature",
            "properties": {"source_id": "fixture-1"},
            "geometry": {
                "type": "Polygon",
                "coordinates": [
                    [
                        [138.79, 35.39],
                        [138.81, 35.39],
                        [138.81, 35.41],
                        [138.79, 35.41],
                        [138.79, 35.39],
                    ]
                ],
            },
        }
        encoded_geometry = json.dumps(geometry).encode()
        report = document().replace("山中湖 PRIVATE DETAIL", "Synthetic Lake").encode()
        (metadata / "source.html").write_bytes(source)
        (metadata / "geometry.geojson").write_bytes(encoded_geometry)
        (reports / "page.html").write_bytes(report)
        self.data = {
            "anchors": [
                {
                    "name": "Synthetic Lake",
                    "aliases": ["Synthetic Lake"],
                    "country_code": "JP",
                    "reference_lon_lat": [138.8, 35.4],
                    "reference_kind": "official_map_view_position",
                    "spatial_role": "public_waterbody_reference_not_angler_position",
                    "angler_position_known": False,
                    "depth_context": None,
                    "within_waterbody_position_uncertainty_radius_m": 1500,
                    "source": {
                        "asset_path": "research-data/japan-waterbody-review-20261130/source.html",
                        "sha256": hashlib.sha256(source).hexdigest(),
                        "official_map_url": url,
                    },
                    "geometry": {
                        "path": "research-data/japan-waterbody-review-20261130/geometry.geojson",
                        "sha256": hashlib.sha256(encoded_geometry).hexdigest(),
                        "source_id": "fixture-1",
                    },
                    "matched_reports": [
                        {
                            "report_id": "1",
                            "source_asset_path": "page.html",
                            "source_asset_sha256": hashlib.sha256(report).hexdigest(),
                            "source_name_locator": "Synthetic Lake",
                            "field_locator": "釣り場など",
                            "local_date": "2026-11-25",
                        }
                    ],
                }
            ]
        }

    def test_pinned_sources_and_lake_crosswalk(self):
        self.assertEqual(validate(self.root, self.data)["matched_scoped_reports"], 1)

    def test_source_geometry_and_report_hashes_detect_mutation(self):
        for relative in [
            "japan-waterbody-review-20261130/source.html",
            "japan-waterbody-review-20261130/geometry.geojson",
            "japan-reports-20261130/page.html",
        ]:
            with self.subTest(relative=relative):
                path = self.root / "research-data" / relative
                original = path.read_bytes()
                path.write_bytes(original + b" ")
                with self.assertRaises(ValueError):
                    validate(self.root, self.data)
                path.write_bytes(original)

    def test_private_position_cannot_be_claimed(self):
        data = copy.deepcopy(self.data)
        data["anchors"][0]["angler_position_known"] = True
        with self.assertRaises(ValueError):
            validate(self.root, data)

    def test_coordinate_order_and_geometry_are_verified(self):
        data = copy.deepcopy(self.data)
        data["anchors"][0]["reference_lon_lat"].reverse()
        with self.assertRaises(ValueError):
            validate(self.root, data)

    def test_duplicate_reports_do_not_expand_coverage(self):
        data = copy.deepcopy(self.data)
        anchor = data["anchors"][0]
        anchor["matched_reports"].append(anchor["matched_reports"][0])
        with self.assertRaises(ValueError):
            validate(self.root, data)

    def test_point_shift_inside_same_polygon_fails_gsi_link(self):
        data = copy.deepcopy(self.data)
        data["anchors"][0]["reference_lon_lat"][0] += 0.00001
        with self.assertRaises(ValueError):
            validate(self.root, data)

    def test_wrong_report_identity_with_same_asset_sha_fails(self):
        data = copy.deepcopy(self.data)
        data["anchors"][0]["matched_reports"][0]["report_id"] = "999999999"
        with self.assertRaises(ValueError):
            validate(self.root, data)

    def test_locator_must_occur_in_specific_report_location_field(self):
        data = copy.deepcopy(self.data)
        anchor = data["anchors"][0]
        anchor["aliases"].append("nonexistent lake")
        anchor["matched_reports"][0]["source_name_locator"] = "nonexistent lake"
        with self.assertRaises(ValueError):
            validate(self.root, data)

    def test_source_date_must_match(self):
        data = copy.deepcopy(self.data)
        data["anchors"][0]["matched_reports"][0]["local_date"] = "1900-01-01"
        with self.assertRaises(ValueError):
            validate(self.root, data)

    def test_radius_cannot_be_arbitrarily_reduced(self):
        data = copy.deepcopy(self.data)
        data["anchors"][0]["within_waterbody_position_uncertainty_radius_m"] = 1
        with self.assertRaises(ValueError):
            validate(self.root, data)

    def test_custom_data_directory_name(self):
        with tempfile.TemporaryDirectory() as directory:
            custom = Path(directory) / "custom-corpus"
            custom.mkdir()
            for name in ("japan-reports-20261130", "japan-waterbody-review-20261130"):
                shutil.copytree(self.root / "research-data" / name, custom / name)
            self.assertEqual(
                validate(self.root, self.data, data_root=custom)["matched_scoped_reports"], 1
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

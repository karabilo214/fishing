"""OSM names keep only named standing waters and never export geometry."""

import unittest

from shapely.geometry import Polygon
from tools.geodata.osm_names import approx_area_m2, is_standing_water, record

# About 1.1 km x 0.55 km at 60°N.
LAKE = Polygon([(24.0, 60.0), (24.02, 60.0), (24.02, 60.01), (24.0, 60.01), (24.0, 60.0)])


class OsmNamesTest(unittest.TestCase):
    def test_named_lakes_ponds_and_reservoirs_count(self):
        for tags in (
            {"natural": "water", "name": "Ülemiste"},
            {"natural": "water", "water": "lake", "name": "Võrtsjärv"},
            {"natural": "water", "water": "reservoir", "name": "Kakhovka"},
            {"landuse": "reservoir", "name": "Old reservoir"},
        ):
            with self.subTest(tags=tags):
                self.assertTrue(is_standing_water(tags))

    def test_rivers_lagoons_and_unnamed_waters_do_not(self):
        for tags in (
            {"natural": "water", "water": "river", "name": "Emajõgi"},
            {"natural": "water", "water": "canal", "name": "Canal"},
            {"natural": "water", "water": "lagoon", "name": "Sea lagoon"},
            {"natural": "water", "water": "lake"},
            {"natural": "wetland", "name": "Bog"},
        ):
            with self.subTest(tags=tags):
                self.assertFalse(is_standing_water(tags))

    def test_area_accounts_for_latitude(self):
        # 0.02° x 0.01° at 60°N: 2226 m x 1113 m x cos 60° -> ~1.24 km².
        self.assertAlmostEqual(approx_area_m2(LAKE) / 1e6, 1.239, delta=0.02)

    def test_record_has_point_area_and_names_but_no_geometry(self):
        item = record("r71184", {"name": " Võrtsjärv ", "name:en": "Lake Võrtsjärv"}, LAKE)
        self.assertEqual(item["osm_id"], "r71184")
        self.assertEqual(item["name"], "Võrtsjärv")
        self.assertEqual(item["name_en"], "Lake Võrtsjärv")
        self.assertTrue(
            LAKE.contains(__import__("shapely").Point(item["longitude"], item["latitude"]))
        )
        self.assertNotIn("geometry", item)

    def test_tiny_ponds_are_dropped(self):
        pond = Polygon([(24.0, 60.0), (24.0005, 60.0), (24.0005, 60.0005), (24.0, 60.0)])
        self.assertIsNone(record("w1", {"name": "Garden pond"}, pond))


if __name__ == "__main__":
    unittest.main()


class LocalizedNamesTest(unittest.TestCase):
    def test_four_source_languages_and_original_are_preserved(self):
        import json
        from pathlib import Path

        item = record(
            "r100",
            {
                "name": "Original OSM",
                "name:ru": "Тестовое озеро",
                "name:uk": "Тестове озеро",
                "name:en": "Test Lake",
                "name:de": "Testsee",
            },
            Polygon([(26, 58), (26.01, 58), (26.01, 58.01), (26, 58.01), (26, 58)]),
        )
        fixture = (
            Path(__file__).resolve().parents[3]
            / "backend/tests/Fixtures/waterbody-localized-names.json"
        )
        self.assertEqual(item, json.loads(fixture.read_text()))
        self.assertNotIn("names", record("r1", {"name": "Original"}, LAKE))

    def test_language_only_source_is_not_relabelled_as_original(self):
        tags = {"natural": "water", "name:ru": "Исходное имя"}
        self.assertTrue(is_standing_water(tags))
        item = record("r1", tags, LAKE)
        self.assertIsNone(item["name"])
        self.assertEqual(item["names"], {"ru": "Исходное имя"})

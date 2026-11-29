"""Exact source identities remain separate from geometry and population claims."""

import unittest

from tools.bite_research.nors_waterbodies import crosswalk, lake_id, reference_point


class WaterbodyTests(unittest.TestCase):
    def test_identity_is_not_name_or_coordinate(self):
        self.assertEqual(lake_id("621624-142209 Siesjö"), "621624-142209")
        self.assertIsNone(lake_id("Siesjö"))
        self.assertIsNone(lake_id("621624-1422090 Siesjö"))

    def test_swapped_axes_and_zero_are_blocked(self):
        for east, north in (("6213769", "472253"), ("0", "0")):
            point, status = reference_point([{"S99TM_E": east, "S99TM_N": north}], None)
            self.assertIsNone(point)
            self.assertEqual(status, "invalid_coordinates")

    def test_conflicts_are_not_averaged(self):
        rows = [{"S99TM_E": "472253", "S99TM_N": n} for n in ("6213769", "6213770")]
        self.assertEqual(reference_point(rows, None), (None, "conflicting_coordinates"))
        self.assertEqual(reference_point([], None), (None, "missing_coordinates"))

    def test_exact_identity_links_many_locations_without_name_merge(self):
        locations = [
            {"id": str(i), "waterbody_key": key}
            for i, key in enumerate(
                ("621624-142209 Same", "621624-142209 Renamed", "621625-142209 Same", "Unknown")
            )
        ]
        metadata = [{"Vatten": "621624-142209 Original", "S99TM_E": "472253", "S99TM_N": "6213769"}]
        sites = [{"Sjö": "621624-142209 Name", "EU_CD": c} for c in ("SE1", "SE2")]
        geo, links, unresolved = crosswalk(locations, metadata, sites, lambda e, n: (15, 56))
        self.assertEqual(len(geo["features"]), 2)
        self.assertEqual(len(links), 3)
        self.assertEqual(len(unresolved), 1)
        first = geo["features"][0]
        self.assertEqual(first["properties"]["external_eu_cd_candidates"], ["SE1", "SE2"])
        self.assertFalse(first["properties"]["eligible_for_product"])
        self.assertIsNone(first["properties"]["population_level"])
        again = crosswalk(list(reversed(locations)), metadata, sites, lambda e, n: (15, 56))[0]
        self.assertEqual(geo, again)

    def test_build_preserves_input_and_projects_real_coordinates(self):
        import json
        import sqlite3
        import tempfile
        from pathlib import Path

        from tools.bite_research.nors_waterbodies import build
        from tools.bite_research.population import digest

        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            database = root / "input.sqlite"
            with sqlite3.connect(database) as db:
                db.execute("CREATE TABLE locations(id, provider, waterbody_key)")
                db.execute(
                    "INSERT INTO locations VALUES('station', 'se-nors', '621624-142209 Lake')"
                )
            (root / "se-nors-metadata.csv").write_text(
                "Vatten;S99TM_E;S99TM_N\n621624-142209 Lake;472253;6213769\n"
            )
            (root / "se-nors-sites.csv").write_text("Sjö;EU_CD\n621624-142209 Lake;SE123\n")
            before = digest(database)
            output = root / "out"
            report = build(database, root, output)
            self.assertEqual(before, digest(database))
            self.assertEqual(report["geometry_status"], {"reference_point_only": 1})
            geo = json.loads((output / "waterbodies.geojson").read_text())
            lon, lat = geo["features"][0]["geometry"]["coordinates"]
            self.assertTrue(14 < lon < 15)
            self.assertTrue(56 < lat < 57)
            snapshot = (output / "crosswalk.json").read_bytes()
            build(database, root, output)
            self.assertEqual(snapshot, (output / "crosswalk.json").read_bytes())

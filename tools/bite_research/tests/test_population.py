"""Bulk population evidence preserves source scope and never invents stock levels."""

import csv
import gzip
import json
import sqlite3
import tempfile
import unittest
from collections import Counter
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.population import (
    SWEDISH,
    build,
    create_schema,
    csv_rows,
    digest,
    evidence,
    fetch,
    french_taxa,
    import_se,
    location,
    numeric,
    sample_date,
)


class PopulationTests(unittest.TestCase):
    def test_changed_locality_label_does_not_merge_or_drop_survey_history(self):
        with tempfile.TemporaryDirectory() as directory, sqlite3.connect(":memory:") as db:
            root = Path(directory)
            rows = [
                {
                    "art": "Gädda",
                    "stationsId": 1,
                    "vatten": "123 Lake",
                    "lokal": locality,
                    "datum": observed,
                    "npueBo": value,
                }
                for locality, observed, value in [
                    ("Old label", "20200101", 0),
                    ("New label", "20210101", 1),
                ]
            ]
            (root / "se-nors.json").write_text(json.dumps(rows))
            create_schema(db)
            db.execute("INSERT INTO sources VALUES('se-nors.json','{}')")
            report = Counter()
            import_se(root, db, {"Esox lucius": "uuid"}, report)
            self.assertEqual(db.execute("SELECT COUNT(*) FROM locations").fetchone()[0], 1)
            self.assertEqual(db.execute("SELECT COUNT(*) FROM evidence").fetchone()[0], 2)
            context = json.loads(db.execute("SELECT context FROM latest_evidence").fetchone()[0])
            self.assertEqual(context["locality_source_label"], "New label")

    def test_misaligned_or_missing_counts_never_shift_species_or_become_zero(self):
        row = {
            "ipr_codes_taxon": "1/2",
            "ipr_noms_latins_taxon": "A a/B b",
            "ipr_effectifs_taxon": "0/2",
        }
        self.assertEqual(french_taxa(row), [("1", "A a", 0), ("2", "B b", 2)])
        for value in ("1", "1/", "1/-1"):
            with self.subTest(value=value), self.assertRaises(ValueError):
                french_taxa({**row, "ipr_effectifs_taxon": value})

    def test_french_local_timestamp_keeps_source_calendar_date(self):
        self.assertEqual(sample_date("2003-09-04 14:30:00", "%Y-%m-%d"), "2003-09-04")
        self.assertEqual(sample_date("20200101", "%Y%m%d"), "2020-01-01")

    def test_missing_measurement_is_not_zero(self):
        self.assertIsNone(numeric(None))
        self.assertIsNone(numeric(""))
        self.assertEqual(numeric("0"), 0)
        with self.assertRaises(ValueError):
            numeric("nan")

    def test_double_bom_and_leading_zero_source_ids_are_preserved(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "report.csv"
            path.write_text("\ufeff\ufeffID;Value\n001;0\n")
            self.assertEqual(list(csv_rows(path)), [{"ID": "001", "Value": "0"}])

    def test_latest_view_keeps_tied_dates_and_does_not_assign_level(self):
        with sqlite3.connect(":memory:") as db:
            create_schema(db)
            db.execute("INSERT INTO sources VALUES('source','{}')")
            loc = location(db, "provider", "section", "river", "River", "section", {})
            for index, observed in enumerate(["2020-01-01", "2021-01-01", "2021-01-01"]):
                evidence(
                    db,
                    "source",
                    index,
                    loc,
                    "code",
                    "Esox lucius",
                    "uuid",
                    observed,
                    {"count": index},
                    {},
                )
            self.assertEqual(db.execute("SELECT COUNT(*) FROM latest_evidence").fetchone()[0], 2)
            self.assertEqual(
                db.execute(
                    "SELECT COUNT(*) FROM evidence WHERE population_level IS NOT NULL"
                ).fetchone()[0],
                0,
            )
            with self.assertRaises(sqlite3.IntegrityError):
                db.execute("UPDATE evidence SET population_level=6")

    def test_cache_avoids_downloads_and_refresh_explicitly_fetches_new_snapshots(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)

            def fake_download(url, path, limit):
                payload = (
                    {
                        "license": "lov2",
                        "resources": [
                            {"title": name, "url": "https://static.data.gouv.fr/" + name}
                            for name in ("stations", "operations", "indicateurs")
                        ],
                    }
                    if path.name == "fr-metadata.json"
                    else {}
                )
                path.write_text(json.dumps(payload))

            with patch("tools.bite_research.population.download", side_effect=fake_download) as get:
                fetch(root)
                self.assertEqual(get.call_count, 8)
                fetch(root)
                self.assertEqual(get.call_count, 8)
                fetch(root, refresh=True)
                self.assertEqual(get.call_count, 16)

    def test_two_country_build_is_repeatable_and_keeps_zero_as_evidence(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)

            def archive(name, rows):
                with gzip.open(root / name, "wt", encoding="utf-8", newline="") as stream:
                    writer = csv.DictWriter(stream, fieldnames=list(rows[0]), delimiter=";")
                    writer.writeheader()
                    writer.writerows(rows)

            archive(
                "stations.csv.gz",
                [
                    {
                        "code_point_prelevement_aspe": "001",
                        "code_station": "002",
                        "code_masse_eau": "FR-1",
                        "code_entite_hydrographique": "river-1",
                        "libelle_entite_hydrographique": "River",
                    }
                ],
            )
            archive(
                "indicateurs.csv.gz",
                [
                    {
                        "date_operation": "2020-01-01 12:00:00",
                        "code_point_prelevement_aspe": "001",
                        "code_operation": "op-1",
                        "ipr_codes_taxon": "1",
                        "ipr_noms_latins_taxon": "Esox lucius",
                        "ipr_effectifs_taxon": "0",
                    }
                ],
            )
            (root / "se-nors.json").write_text(
                json.dumps(
                    [
                        {
                            "art": "Gädda",
                            "stationsId": 1,
                            "vatten": "lake-1",
                            "lokal": "site",
                            "datum": "20200101",
                            "npueBo": 1,
                        }
                    ]
                )
            )
            names = ["stations.csv.gz", "indicateurs.csv.gz", "se-nors.json"]
            (root / "manifest.json").write_text(
                json.dumps({"assets": {name: {"sha256": digest(root / name)} for name in names}})
            )
            catalog = root / "catalog.sqlite"
            with sqlite3.connect(catalog) as db:
                db.execute("CREATE TABLE species(scientific_name TEXT,id TEXT,extinct INTEGER)")
                db.executemany(
                    "INSERT INTO species VALUES(?,?,NULL)",
                    [(name, str(i)) for i, name in enumerate(SWEDISH.values())],
                )
            output = root / "population.sqlite"
            first = build(root, output, catalog)
            second = build(root, output, catalog)
            self.assertEqual(first, second)
            self.assertEqual(second["evidence_rows"], 2)
            self.assertEqual(second["population_levels_assigned"], 0)
            with sqlite3.connect(output) as db:
                self.assertEqual(db.execute("PRAGMA foreign_key_check").fetchall(), [])
                self.assertEqual(db.execute("SELECT COUNT(*) FROM contexts").fetchone()[0], 2)

    def test_stale_source_does_not_overwrite_existing_database(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "source").write_text("changed")
            (root / "manifest.json").write_text(
                json.dumps({"assets": {"source": {"sha256": "0" * 64}}})
            )
            output = root / "existing.sqlite"
            output.write_bytes(b"previous output")
            with self.assertRaisesRegex(ValueError, "checksum"):
                build(root, output, root / "unused-catalog.sqlite")
            self.assertEqual(output.read_bytes(), b"previous output")

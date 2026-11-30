"""Adapters, the observation store and the suitability audit."""

import json
import sqlite3
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.discovery import adapters, datasets

POLICY = json.loads((Path(__file__).resolve().parents[1] / "discovery" / "policy.json").read_text())


def pike_prepared(lakes=6, rows_per_lake=2):
    records = []
    for lake in range(lakes):
        for i in range(rows_per_lake):
            records.append(
                {
                    "source_row": lake * 10 + i,
                    "scientific_name": "Esox lucius",
                    "region_country": "FI",
                    "municipality": "M",
                    "lake": f"L{lake}",
                    "transect_id": str(i),
                    "angler_cluster": "a1",
                    "local_date": "2018-06-25",
                    "timezone": None,
                    "daily_period": "morning",
                    "boat": True,
                    "effort_seconds": 3600.0,
                    "water_temperature_k": 290.15,
                    "catch_count": i,
                    "cast_count": 100,
                    "pike_density_per_m2": None,
                }
            )
    return {"records": records}


def byviken_prepared():
    return {
        "records": [
            {
                "year": 2020,
                "session": 1,
                "occasion": 2,
                "date": None,
                "catch_count": 0,
                "active_detector_cells": 10.0,
                "water_temperature_k": 280.0,
                "temperature_status": "unresolved",
                "team_source_code": 0,
                "protocol_person_effort_seconds": 57600,
            }
        ]
    }


def baltic_prepared():
    return {
        "scientific_name": "Esox lucius",
        "country": "DE",
        "angling_records": [
            {
                "area": "A",
                "site_source_code": "MPA",
                "local_date": "2020-12-03",
                "captures": 0,
                "attacks": 1,
                "recorded_anglers": 2,
                "source_effort_seconds": 3600.0,
                "sampling_stratum": "Random_Angling",
                "boat_cluster": "b1",
            }
        ],
        "net_records": [
            {
                "area": "A",
                "site_source_code": "MPA",
                "local_date": "2022-04-06",
                "captures": 3,
                "net_type": "Pike_Gillnets",
                "effort_m_seconds": 5.0e6,
            }
        ],
    }


class AdapterTest(unittest.TestCase):
    def test_missing_measurements_stay_missing(self):
        rows = adapters.from_pike_survey(pike_prepared(1, 1))
        self.assertNotIn("pike_density", rows[0].covariates)
        self.assertEqual(rows[0].covariates["water_temperature"].unit, "K")

    def test_protocol_effort_and_unknown_date_are_explicit(self):
        (row,) = adapters.from_byviken(byviken_prepared())
        self.assertEqual(row.effort_basis, "protocol_declared")
        self.assertIn("date_unknown", row.blockers)
        self.assertIn("water_temperature", row.covariates)
        self.assertEqual(row.covariates["water_temperature"].status, "unresolved_by_source")

    def test_baltic_separates_nets_from_angling(self):
        rows = adapters.from_baltic_pike(baltic_prepared())
        kinds = {r.evidence_kind: r for r in rows}
        self.assertEqual(kinds["angling_session"].effort_basis, "unresolved")
        self.assertIn("effort_denominator_unresolved", kinds["angling_session"].blockers)
        self.assertEqual(kinds["population_survey"].method, "gillnet")
        self.assertEqual(kinds["population_survey"].effort_unit, "net_metre_seconds")

    def test_population_measures_are_not_catches(self):
        con = sqlite3.connect(":memory:")
        con.executescript(
            "CREATE TABLE locations(id TEXT, provider TEXT);"
            "CREATE TABLE evidence(id TEXT, source_id TEXT, location_id TEXT,"
            " scientific_name TEXT, observed_date TEXT, metrics TEXT);"
            "INSERT INTO locations VALUES ('l1','se-nors');"
            "INSERT INTO evidence VALUES ('e1','s','l1','Perca fluviatilis','2020-08-01',"
            ' \'{"npueBo": 12.5, "note": "x"}\');'
        )
        (row,) = list(adapters.population_survey_rows(con))
        self.assertIsNone(row.catch_count)
        self.assertEqual(row.measures, {"npueBo": 12.5})
        self.assertEqual(row.evidence_kind, "population_survey")


CATALOGUE = (
    datasets.Dataset(
        "turunen2026-pike-cpue", "pike.json", "from_pike_survey", "CC BY 4.0", "c1", "g1"
    ),
    datasets.Dataset(
        "karlsson2025-byviken", "byviken.json", "from_byviken", "CC BY 4.0", "c2", "g2"
    ),
    datasets.Dataset("baltic-pike-osf-cfj7x", "baltic.json", "from_baltic_pike", None, "c3", "g3"),
    datasets.Dataset("absent", "absent.json", "from_pike_survey", None, "c4", "g4"),
)


class StoreAndAuditTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        (self.root / "pike.json").write_text(json.dumps(pike_prepared()))
        (self.root / "byviken.json").write_text(json.dumps(byviken_prepared()))
        (self.root / "baltic.json").write_text(json.dumps(baltic_prepared()))

    def tearDown(self):
        self.tmp.cleanup()

    def test_store_round_trip_is_deterministic_and_verified(self):
        store = self.root / "out" / "obs.sqlite"
        first = datasets.build_store(self.root, store, CATALOGUE)
        manifest, rows = datasets.read_store(store)
        self.assertEqual(manifest["content_sha256"], first["content_sha256"])
        self.assertEqual(first["missing_datasets"], ["absent"])
        self.assertEqual(len(datasets.observations_from_dicts(rows)), 15)
        second = datasets.build_store(self.root, store, CATALOGUE)
        self.assertEqual(first["content_sha256"], second["content_sha256"])
        con = sqlite3.connect(store)
        con.execute("UPDATE observations SET payload = replace(payload, '3600.0', '7200.0')")
        con.commit()
        con.close()
        with self.assertRaises(ValueError):
            datasets.read_store(store)

    def test_audit_classifies_suitability(self):
        report = datasets.audit(self.root, POLICY, CATALOGUE)
        d = report["datasets"]
        self.assertEqual(d["turunen2026-pike-cpue"]["suitability"], "cross_waterbody_ready")
        self.assertEqual(d["turunen2026-pike-cpue"]["zero_catch_sessions"], 6)
        self.assertEqual(d["karlsson2025-byviken"]["suitability"], "no_measured_effort")
        self.assertEqual(d["baltic-pike-osf-cfj7x"]["suitability"], "blocked")
        self.assertIn("licence_unresolved", d["baltic-pike-osf-cfj7x"]["release_blockers"])
        self.assertEqual(
            report["fit_ready_datasets_by_species"], {"Esox lucius": ["turunen2026-pike-cpue"]}
        )
        self.assertIn("Аудит", datasets.audit_markdown(report))

    def test_few_waterbodies_cannot_validate_transfer(self):
        (self.root / "pike.json").write_text(json.dumps(pike_prepared(lakes=2)))
        report = datasets.audit(self.root, POLICY, CATALOGUE)
        self.assertEqual(
            report["datasets"]["turunen2026-pike-cpue"]["suitability"], "within_waterbody_only"
        )


if __name__ == "__main__":
    unittest.main()

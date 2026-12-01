"""Analytical bridge keeps targets, zeros, response units and source boundaries."""

import copy
import json
import sqlite3
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.discovery import heldout_corpus as m


def row():
    return {
        "source_id": m.SOURCE,
        "unit_key": "synthetic",
        "waterbody_key": "US:escanaba",
        "rate_ready": True,
        "effort": 7200,
        "effort_unit": "person_seconds",
        "target_taxa": [m.SPECIES[0]],
        "local_date": "2010-06-01",
        "outcomes": {m.SPECIES[0]: {"count": 0}, m.SPECIES[1]: {"count": 2}},
        "context": {
            "escanaba_source_covariates_review": {
                "source_csv_sha256": m.SOURCE_SHA,
                "primary_methods_sha256": m.ARTICLE_SHA,
                "source_columns": {"bait": "synthetic-label", "party": "PRIVATE_UNUSED"},
            }
        },
    }


class BridgeTests(unittest.TestCase):
    def test_readonly_snapshot_and_active_journal_guard(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "corpus.sqlite"
            with sqlite3.connect(path) as db:
                db.execute("CREATE TABLE units (source_id TEXT, payload TEXT)")
                db.execute("INSERT INTO units VALUES (?,?)", (m.SOURCE, json.dumps(row())))
            before = path.read_bytes()
            rows, digest = m.load_corpus(path)
            self.assertEqual(len(rows), 1)
            self.assertEqual(path.read_bytes(), before)
            self.assertEqual(digest, m.sha256(path))
            Path(str(path) + "-wal").write_bytes(b"active")
            with self.assertRaisesRegex(ValueError, "Active corpus journal"):
                m.load_corpus(path)

    def test_empty_source_cannot_silently_run_an_old_pilot(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "corpus.sqlite"
            with sqlite3.connect(path) as db:
                db.execute("CREATE TABLE units (source_id TEXT, payload TEXT)")
            with self.assertRaisesRegex(ValueError, "source missing"):
                m.load_corpus(path)

    def test_target_zero_not_incidental_catch_and_no_private_columns(self):
        r = row()
        before = copy.deepcopy(r)
        result = m.convert([r])
        self.assertEqual(r, before)
        self.assertEqual(len(result), 1)
        self.assertEqual(result[0].catch_count, 0)
        self.assertEqual(result[0].effort, 7200)
        self.assertEqual(result[0].waterbody_key, "US:escanaba")
        self.assertNotIn("PRIVATE_UNUSED", str(result[0].to_dict()))
        self.assertIn("licence_unresolved", result[0].blockers)

    def test_dual_targets_have_distinct_analytical_ids_not_new_sessions(self):
        r = row()
        r["target_taxa"] = list(m.SPECIES)
        out = m.convert([r])
        self.assertEqual(len({o.observation_id for o in out}), 2)
        self.assertEqual({o.waterbody_key for o in out}, {"US:escanaba"})

    def test_missing_bait_is_unknown_and_corrupt_source_or_units_rejected(self):
        r = row()
        r["context"]["escanaba_source_covariates_review"]["source_columns"].pop("bait")
        self.assertEqual(m.convert([r])[0].covariates, {})
        for key, value in [("effort_unit", "boat_hours"), ("waterbody_key", "unresolved")]:
            r = row()
            r[key] = value
            with self.assertRaises(ValueError):
                m.convert([r])
        r = row()
        r["context"]["escanaba_source_covariates_review"]["source_csv_sha256"] = "changed"
        with self.assertRaises(ValueError):
            m.convert([r])
        with self.assertRaises(ValueError):
            m.convert([row(), row()])


if __name__ == "__main__":
    unittest.main()

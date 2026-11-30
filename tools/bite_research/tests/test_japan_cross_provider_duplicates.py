"""Synthetic coincidence tests, without real fishing locations or identity values."""

import copy
import json
import sqlite3
import tempfile
import unittest
from pathlib import Path

from tools.bite_research import japan_cross_provider_duplicates as m


def row(source="ayu_personal_annual_diary", key="1", quantity=24):
    c = {
        "source_waterbody_label": "試験川",
        "source_river_label": "試験川",
        "source_reported_quantity": quantity,
        "reported_catch_count": quantity,
        "reported_count": quantity,
        "reported_elapsed_seconds": 3600,
        "reported_duration_seconds": 3600,
        "declared_elapsed_seconds": 3600,
        "reported_clock_windows": [{"start": "08:00", "end": "09:00"}],
        "author_cluster_sha256": "not-an-identity-across-providers",
    }
    return {
        "source_id": source,
        "unit_key": key,
        "local_date": "2024-06-12",
        "context": c,
        "rate_ready": True,
    }


class CoincidenceTests(unittest.TestCase):
    def test_equal_metadata_candidate_not_proof_and_no_actor_comparison(self):
        a, b = row(), row("gunma_personal_ayu")
        b["context"]["author_cluster_sha256"] = "different-private-salt"
        public, private = m.audit_rows([a, b])
        self.assertEqual(public["cross_provider_date_place_quantity_pairs"], 1)
        self.assertEqual(public["pairs_also_equal_reported_elapsed"], 1)
        self.assertEqual(public["pairs_also_equal_reported_clocks"], 1)
        self.assertFalse(private["metadata_coincidences"][0]["duplicate_proven"])
        self.assertNotIn("different-private-salt", json.dumps(private))
        self.assertFalse(public["actor_hashes_compared"])

    def test_typographic_only_normalization(self):
        self.assertEqual(m.place(" 試験川　"), "試験川")
        self.assertNotEqual(m.place("試験県 試験川"), m.place("試験川"))
        self.assertNotEqual(m.place("試験川/別川"), m.place("試験川"))

    def test_no_same_provider_or_different_count_match(self):
        a, b = row(), row(key="2")
        self.assertEqual(m.audit_rows([a, b])[0]["cross_provider_date_place_quantity_pairs"], 0)
        b = row("gunma_personal_ayu", quantity=25)
        self.assertEqual(m.audit_rows([a, b])[0]["cross_provider_date_place_quantity_pairs"], 0)

    def test_missing_or_conflicting_exposure_is_not_exact_match(self):
        a, b = row(), row("gunma_personal_ayu")
        b["context"]["reported_duration_seconds"] = None
        b["context"]["reported_clock_windows"] = []
        p, private = m.audit_rows([a, b])
        self.assertEqual(p["cross_provider_date_place_quantity_pairs"], 1)
        self.assertFalse(private["metadata_coincidences"][0]["declared_elapsed_equal"])
        self.assertFalse(private["metadata_coincidences"][0]["reported_clocks_equal"])

    def test_approximate_quantity_not_exact_point(self):
        a, b = row(), row("katsuki_ayu_cached")
        b["context"]["approximate_reported_count"] = True
        self.assertEqual(m.audit_rows([a, b])[0]["cross_provider_date_place_quantity_pairs"], 0)

    def test_shared_body_source_copy_not_trip_proof(self):
        a, b = row(), row("gunma_personal_ayu", quantity=99)
        a["context"]["source_asset_sha256"] = "a" * 64
        b["context"]["source_sha256"] = "a" * 64
        p, private = m.audit_rows([a, b])
        self.assertEqual(p["cross_provider_date_place_quantity_pairs"], 0)
        self.assertEqual(p["cross_provider_shared_raw_body_groups"], 1)
        self.assertTrue(
            private["shared_raw_body_groups"][0]["shared_raw_body_does_not_prove_duplicate_outing"]
        )

    def test_only_explicit_qualified_casting_ayu_and_bound_quantity(self):
        r = row("casting_staff_reports")
        self.assertIsNone(m.metadata(r))
        c = r["context"]
        c.update(
            source_target_label="アユ",
            source_location_label="試験川",
            reported_fishing_outing_session=True,
            qualification_protocol="casting_ayu_source_reported_outing_quantity_per_declared_window_v1",
            casting_ayu_report_window={
                "source_quantity": 24,
                "reported_elapsed_seconds": 3600,
                "source_asset_sha256": "a" * 64,
            },
        )
        r["outcomes"] = {
            "reported_catches": {
                "entries": [{"source_taxon": "アユ", "reported_total": 24, "reported_range": None}]
            }
        }
        self.assertIsNotNone(m.metadata(r))
        c["source_target_label"] = "ワカサギ"
        self.assertIsNone(m.metadata(r))
        c["source_target_label"] = "アユ"
        r["outcomes"]["reported_catches"]["entries"][0]["reported_total"] = 25
        with self.assertRaises(ValueError):
            m.metadata(r)

    def test_snapshot_own_temporary_database(self):
        with tempfile.TemporaryDirectory() as folder:
            p = Path(folder) / "corpus.sqlite"
            db = sqlite3.connect(p)
            db.execute("create table units(source_id text,unit_key text,payload text)")
            r = row()
            db.execute(
                "insert into units values(?,?,?)", (r["source_id"], r["unit_key"], json.dumps(r))
            )
            db.commit()
            db.close()
            rows, binding = m.read_snapshot(p)
            self.assertEqual(rows, [r])
            self.assertTrue(binding["immutable_before_after_verified"])

    def test_duplicate_input_rejected(self):
        with self.assertRaises(ValueError):
            m.audit_rows([row(), copy.deepcopy(row())])

    def test_active_journal_rejected_without_retry(self):
        with tempfile.TemporaryDirectory() as folder:
            p = Path(folder) / "corpus.sqlite"
            db = sqlite3.connect(p)
            db.execute("create table units(source_id text,unit_key text,payload text)")
            db.commit()
            db.close()
            Path(str(p) + "-wal").write_bytes(b"synthetic-active-wal")
            with self.assertRaises(ValueError):
                m.read_snapshot(p)

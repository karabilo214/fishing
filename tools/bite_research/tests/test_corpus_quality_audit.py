"""Aggregate review must distinguish data limitations from manufactured zero sessions."""

import json
import sqlite3
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.corpus_quality_audit import audit_snapshot, inspect_rows


def unit(**changes):
    return {
        "source_id": "test",
        "kind": "angling_session",
        "rate_ready": True,
        "effort": 1,
        "flags": [],
        "context": {},
        "outcomes": {},
        **changes,
    }


class QualityTests(unittest.TestCase):
    def test_missing_counts_are_not_counted_as_zero(self):
        r = inspect_rows([unit()], [])
        self.assertNotIn("all_present_numeric_count_fields_zero", r["sources"]["test"])

    def test_partial_numeric_zero_not_claimed_verified(self):
        r = inspect_rows([unit(outcomes={"fish": {"count": 0}, "other": {"count": None}})], [])
        self.assertEqual(r["sources"]["test"]["all_present_numeric_count_fields_zero"], 1)
        self.assertNotIn("verified_zero_sessions", r)

    def test_two_members_one_party_cluster(self):
        rows = [unit(context={"party_cluster_hash": "PRIVATE"}) for _ in range(2)]
        r = inspect_rows(rows, [])
        self.assertEqual(r["ready_party_clusters"], {"test": 1})
        self.assertNotIn("PRIVATE", json.dumps(r))

    def test_assemblage_total_never_summed_with_components(self):
        r = inspect_rows(
            [unit(outcomes={"source-assemblage:all": {"count": 2}, "fish": {"count": 2}})],
            [],
        )
        self.assertEqual(r["sources"]["test"]["assemblage_total_and_component_outcomes_coexist"], 1)

    def test_same_hash_is_inventory_overlap_not_claimed_trip_duplicate(self):
        assets = [{"sha256": "abc", "source": "test", "path": "a.csv"}] * 2
        r = inspect_rows([unit(), unit()], assets)
        self.assertEqual(r["units"], 2)
        self.assertEqual(r["repeated_inventory_sha256"][0]["inventory_entries"], 2)

    def test_positive_effort_and_rights_checks_are_separate(self):
        r = inspect_rows([unit(effort=0, flags=["licence_unresolved"])], [])
        self.assertEqual(r["sources"]["test"]["rate_ready_without_positive_finite_effort"], 1)
        self.assertEqual(r["sources"]["test"]["rate_ready_with_rights_review_flag"], 1)

    def test_unknown_zero_mask_stays_distinct(self):
        r = inspect_rows(
            [
                unit(
                    rate_ready=False,
                    context={"research_masks": {"zero_candidate_unverified": True}},
                )
            ],
            [],
        )
        self.assertEqual(r["sources"]["test"]["unverified_zero_candidate"], 1)
        self.assertEqual(r["sources"]["test"]["unverified_zero_candidate_rate_ready"], 0)

    def test_snapshot_changes_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            c = sqlite3.connect(root / "corpus.sqlite")
            c.execute("CREATE TABLE metadata (key TEXT,payload TEXT)")
            c.execute("INSERT INTO metadata VALUES ('inventory','[]')")
            c.execute("CREATE TABLE units (payload TEXT)")
            c.execute("INSERT INTO units VALUES (?)", (json.dumps(unit()),))
            c.commit()
            c.close()
            (root / "audit.json").write_text(json.dumps({}))
            with patch(
                "tools.bite_research.corpus_quality_audit.sha256", side_effect=["a", "b", "c", "b"]
            ):
                with self.assertRaisesRegex(ValueError, "snapshot changed"):
                    audit_snapshot(root)


if __name__ == "__main__":
    unittest.main()

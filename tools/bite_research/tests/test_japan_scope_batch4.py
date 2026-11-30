"""Synthetic fourth-batch regressions preserve capture, score, clock and method distinctions."""

import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.japan_scope import TARGETS
from tools.bite_research.japan_scope_batch2 import id_set_sha256
from tools.bite_research.japan_scope_batch4 import PREVIOUS, REVIEW, review_batch
from tools.bite_research.tests.test_japan_scope import document, item


class JapanScopeBatch4Tests(unittest.TestCase):
    def run_fixture(self, *, changes=None, recovery=False, prior=None):
        narrative = (
            "昼までゼロ。14時で50匹（込み52匹）。"
            if recovery
            else "昼までゼロ。私の釣果は5匹。14時で終了。"
        )
        raw = document(
            target="アユ", count="合計 52 匹" if recovery else "合計 5 匹", narrative=narrative
        ).encode()
        sha = hashlib.sha256(raw).hexdigest()
        row = item()
        row.update(
            source_asset_sha256=sha,
            profile_id="ayu",
            group_candidate="herbivores",
            method_label="アユ",
            window_alignment="declared_window_no_specific_conflict",
            actor_resolution_basis="explicit_personal_numeric_sequence",
            narrative_locators=["昼までゼロ", "14時で50匹（込み52匹）"]
            if recovery
            else ["昼までゼロ", "14時で終了"],
            zero_stage_evidence=[
                {"locator": "昼までゼロ", "count": 0, "scope": "initial_stage_only_not_whole_trip"}
            ],
        )
        if recovery:
            row.update(
                table_target_count=52,
                individual_reported_count=50,
                reported_natural_capture_count=50,
                explicit_natural_recovery_locator="14時で50匹（込み52匹）",
                decoy_inclusive_personal_score=52,
            )
        row.update(copy.deepcopy(changes or {}))
        previous = {
            "reports": [{"report_id": key} for key in (["98", "99"] if prior is None else prior)]
        }
        batch = {
            "expected_report_count": 1,
            "reports": [row],
            "previous_review_id_set_sha256": id_set_sha256(
                r["report_id"] for r in previous["reports"]
            ),
        }
        asset = {"path": "page.html", "bytes": len(raw), "sha256": sha}
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "page.html").write_bytes(raw)
            return review_batch(
                root, batch, previous, {"assets": [asset]}, json.loads(TARGETS.read_text())
            )

    def test_explicit_natural_capture_and_inclusive_score_are_both_preserved(self):
        rows, audit = self.run_fixture(recovery=True)
        row = rows[0]
        self.assertEqual(row["individual_reported_count"], 50)
        self.assertEqual(row["table_target_count"], 52)
        self.assertTrue(row["individual_closed_reported_interval_review_supported"])
        self.assertEqual(row["reported_elapsed_individual_catch_per_hour"], 6.25)
        self.assertEqual(audit["explicit_natural_capture_vs_decoy_score_recoveries"], 1)
        self.assertEqual(audit["quota_added"], 0)
        self.assertNotIn("PRIVATE", json.dumps(rows))

    def test_recovery_requires_literal_natural_and_inclusive_counts(self):
        for change in [
            {"decoy_inclusive_personal_score": 54},
            {"explicit_natural_recovery_locator": "unverified subtraction"},
            {"individual_reported_count": 49, "reported_natural_capture_count": 49},
        ]:
            with self.subTest(change=change), self.assertRaises(ValueError):
                self.run_fixture(recovery=True, changes=change)

    def test_end_mismatch_preserves_quantity_but_blocks_rate(self):
        rows, _ = self.run_fixture(changes={"additional_window_blocker": "narrative_end_mismatch"})
        self.assertEqual(rows[0]["individual_reported_count"], 5)
        self.assertFalse(rows[0]["individual_quantity_window_review_supported"])
        self.assertIsNone(rows[0]["reported_elapsed_individual_catch_per_hour"])

    def test_partial_zero_is_not_a_whole_trip_zero(self):
        rows, audit = self.run_fixture()
        self.assertEqual(rows[0]["zero_stage_evidence"][0]["count"], 0)
        self.assertEqual(rows[0]["individual_reported_count"], 5)
        self.assertEqual(audit["whole_trip_zero_reports"], 0)
        with self.assertRaises(ValueError):
            self.run_fixture(
                changes={
                    "zero_stage_evidence": [
                        {"locator": "昼までゼロ", "count": 0, "scope": "whole_trip"}
                    ]
                }
            )

    def test_method_label_is_source_verified_and_generic_label_is_not_tomozuri(self):
        rows, _ = self.run_fixture()
        self.assertEqual(rows[0]["method_context"], "generic_ayu_label_method_not_resolved")
        with self.assertRaises(ValueError):
            self.run_fixture(changes={"method_label": "鮎友釣り"})

    def test_any_previous_review_id_is_excluded(self):
        with self.assertRaises(ValueError):
            self.run_fixture(prior=["1", "99"])

    def test_tracked_reviews_are_disjoint_including_supplemental_ids(self):
        prior = []
        for path in PREVIOUS:
            payload = json.loads(path.read_text())
            prior += payload["reports"] + payload.get("supplemental_unmapped_target_reports", [])
        data = json.loads(REVIEW.read_text())
        current_ids = [r["report_id"] for r in data["reports"]]
        self.assertEqual(len(current_ids), len(set(current_ids)))
        self.assertFalse(set(current_ids) & {r["report_id"] for r in prior})
        self.assertEqual(
            data["previous_review_id_set_sha256"], id_set_sha256(r["report_id"] for r in prior)
        )


if __name__ == "__main__":
    unittest.main()

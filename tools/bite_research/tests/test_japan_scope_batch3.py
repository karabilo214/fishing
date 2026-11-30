"""Third-batch disjointness, partial evidence and dependency checks use synthetic sources."""

import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.japan_scope import TARGETS
from tools.bite_research.japan_scope_batch2 import id_set_sha256
from tools.bite_research.japan_scope_batch3 import REVIEW, review_batch
from tools.bite_research.tests.test_japan_scope import document, item


class JapanScopeBatch3Tests(unittest.TestCase):
    def run_fixture(self, *, supplement_changes=None, previous_ids=None, dependency=False):
        previous_ids = ["98", "99"] if previous_ids is None else previous_ids
        text = document() + document(key="2", target="unmapped", narrative="午前中は０。")
        raw = text.encode()
        sha = hashlib.sha256(raw).hexdigest()
        reviewed = item()
        reviewed.update(
            source_asset_sha256=sha,
            window_alignment="declared_window_no_specific_conflict",
            actor_resolution_basis="explicit_personal_numeric_sequence",
        )
        supplement = {
            "report_id": "2",
            "source_asset_path": "page.html",
            "source_asset_sha256": sha,
            "source_target_label": "unmapped",
            "local_date": "2026-11-25",
            "narrative_locators": ["午前中は０"],
            "group_candidate": None,
            "quota_added": 0,
        }
        supplement.update(supplement_changes or {})
        review = {
            "reports": [reviewed],
            "expected_report_count": 1,
            "previous_review_id_set_sha256": id_set_sha256(previous_ids),
            "supplemental_unmapped_target_reports": [supplement],
        }
        if dependency:
            reviewed["same_declared_day_location_window_report_candidates"] = ["3"]
        asset = {"path": "page.html", "bytes": len(raw), "sha256": sha}
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "page.html").write_bytes(raw)
            return review_batch(
                root,
                review,
                {"reports": [{"report_id": key} for key in previous_ids]},
                {"assets": [asset]},
                json.loads(TARGETS.read_text()),
            )

    def test_partial_zero_unmapped_target_is_retained_without_assignment(self):
        rows, audit = self.run_fixture()
        self.assertEqual(audit["supplemental_unmapped_target_reports"], 1)
        self.assertEqual(audit["total_unique_manually_reviewed_reports"], 2)
        self.assertEqual(audit["quota_added"], 0)
        self.assertEqual(rows[0]["individual_reported_count"], 5)

    def test_supplemental_identity_date_and_locator_are_verified(self):
        for change in [
            {"report_id": "missing"},
            {"local_date": "1900-01-01"},
            {"narrative_locators": ["unreportedzero"]},
            {"source_asset_sha256": "changed"},
        ]:
            with self.subTest(change=change), self.assertRaises(ValueError):
                self.run_fixture(supplement_changes=change)

    def test_supplement_cannot_overlap_any_prior_batch(self):
        with self.assertRaises(ValueError):
            self.run_fixture(previous_ids=["2", "99"])
        with self.assertRaises(ValueError):
            self.run_fixture(supplement_changes={"report_id": "1"})

    def test_unmapped_target_cannot_silently_become_group_or_quota(self):
        for change in [{"group_candidate": "herbivores"}, {"quota_added": 1}]:
            with self.subTest(change=change), self.assertRaises(ValueError):
                self.run_fixture(supplement_changes=change)

    def test_dependency_requires_source_evidence(self):
        with self.assertRaises(ValueError):
            self.run_fixture(dependency=True)

    def test_curated_partial_counts_decoys_and_gaps_are_preserved(self):
        review = json.loads(REVIEW.read_text())
        rows = {row["report_id"]: row for row in review["reports"]}
        self.assertEqual(len(rows), 24)
        self.assertEqual(rows["2494260"]["individual_reported_count"], 95)
        self.assertEqual(rows["2489720"]["individual_reported_count"], 115)
        self.assertEqual(rows["2648651"]["individual_reported_count"], 8)
        self.assertEqual(rows["2645198"]["decoy_inclusive_personal_score"], 17)
        self.assertIsNone(rows["2645198"]["reported_natural_capture_count"])
        self.assertEqual(rows["2640935"]["zero_stage_evidence"][0]["count"], 0)
        self.assertEqual(rows["2640935"]["individual_reported_count"], 5)
        self.assertEqual(rows["2634715"]["approximate_reported_active_seconds"], 9000)
        self.assertEqual(rows["2634715"]["reported_window_seconds"], 18000)
        self.assertEqual(rows["2817383"]["window_alignment"], "participant_start_mismatch")
        self.assertEqual(
            rows["2817383"]["same_declared_day_location_window_report_candidates"], ["2817396"]
        )


if __name__ == "__main__":
    unittest.main()

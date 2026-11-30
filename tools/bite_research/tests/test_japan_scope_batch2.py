"""Second-batch evidence stays disjoint, source-verified and honest about clocks/actors."""

import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.japan_scope import TARGETS
from tools.bite_research.japan_scope_batch2 import id_set_sha256, review_batch
from tools.bite_research.tests.test_japan_scope import document, item


class JapanScopeBatch2Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.targets = json.loads(TARGETS.read_text())

    def run_fixture(
        self, *, text=None, reviewed=None, previous=None, batch_changes=None, corrupt=False
    ):
        raw = (document() if text is None else text).encode()
        asset = {
            "path": "page.html",
            "bytes": len(raw),
            "sha256": hashlib.sha256(raw).hexdigest(),
        }
        reviewed = item() if reviewed is None else copy.deepcopy(reviewed)
        reviewed["source_asset_sha256"] = asset["sha256"]
        reviewed.setdefault("window_alignment", "declared_window_no_specific_conflict")
        previous = (
            {"reports": [{"report_id": "999"}]} if previous is None else copy.deepcopy(previous)
        )
        for row in previous["reports"]:
            if "source_asset_path" in row:
                row["source_asset_sha256"] = asset["sha256"]
        batch = {
            "reports": [reviewed],
            "expected_report_count": 1,
            "previous_review_id_set_sha256": id_set_sha256(
                r["report_id"] for r in previous["reports"]
            ),
            **(batch_changes or {}),
        }
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "page.html").write_bytes(raw if not corrupt else b"changed")
            return review_batch(root, batch, previous, {"assets": [asset]}, self.targets)

    def test_disjoint_verified_source_preserves_research_mask_without_creating_quota(self):
        rows, audit = self.run_fixture()
        self.assertEqual(audit["overlap_with_previous_review"], 0)
        self.assertEqual(audit["previous_review_reports"], 1)
        self.assertTrue(rows[0]["individual_quantity_window_review_supported"])
        self.assertEqual(audit["quota_added"], 0)
        self.assertNotIn("PRIVATE", json.dumps(rows))

    def test_overlap_incomplete_batch_and_previous_id_set_change_fail(self):
        for kwargs in [
            {"previous": {"reports": [{"report_id": "1"}]}},
            {"batch_changes": {"expected_report_count": 2}},
            {"batch_changes": {"previous_review_id_set_sha256": "changed"}},
        ]:
            with self.subTest(kwargs=kwargs), self.assertRaises(ValueError):
                self.run_fixture(**kwargs)

    def test_source_hash_is_verified_for_second_batch(self):
        with self.assertRaises(ValueError):
            self.run_fixture(corrupt=True)

    def test_ambiguous_windows_preserve_count_but_block_rate(self):
        for alignment in [
            "participant_start_mismatch",
            "multiple_current_outings",
            "multiple_sites_unsplit",
        ]:
            reviewed = item()
            reviewed["window_alignment"] = alignment
            with self.subTest(alignment=alignment):
                rows, audit = self.run_fixture(reviewed=reviewed)
                self.assertEqual(rows[0]["individual_reported_count"], 5)
                self.assertEqual(rows[0]["reported_window_seconds"], 28800)
                self.assertTrue(rows[0]["individual_clock_scope_blocked"])
                self.assertFalse(rows[0]["individual_quantity_window_review_supported"])
                self.assertIsNone(rows[0]["reported_elapsed_individual_catch_per_hour"])
                self.assertEqual(
                    audit["groups"]["planktivores"]["individual_quantity_window_supported"], 0
                )
        reviewed["window_alignment"] = "misspelled_scope"
        with self.assertRaisesRegex(ValueError, "window alignment"):
            self.run_fixture(reviewed=reviewed)

    def test_author_bridge_is_checked_without_exporting_source_name(self):
        reviewed = item()
        reviewed.update(
            narrative_locators=["5匹で終了"], author_prefix_verification_locator="5匹で終了"
        )
        raw = document(narrative="山田5匹で終了。").replace("PRIVATE PERSON", "STAFF 山田")
        rows, audit = self.run_fixture(text=raw, reviewed=reviewed)
        self.assertTrue(rows[0]["source_author_count_link_verified"])
        self.assertEqual(audit["narrative_author_links_verified_without_exporting_names"], 1)
        self.assertNotIn("山田", json.dumps(rows, ensure_ascii=False))
        with self.assertRaisesRegex(ValueError, "actor"):
            self.run_fixture(text=raw.replace("STAFF 山田", "STAFF 田中"), reviewed=reviewed)

    def test_natural_capture_count_is_not_replaced_by_score_or_decoy_subtraction(self):
        reviewed = item()
        reviewed.update(
            reported_natural_capture_count=5, source_competition_score_including_decoys=7
        )
        rows, _ = self.run_fixture(reviewed=reviewed)
        self.assertEqual(rows[0]["individual_reported_count"], 5)
        self.assertEqual(rows[0]["source_competition_score_including_decoys"], 7)
        reviewed["reported_natural_capture_count"] = 3
        with self.assertRaisesRegex(ValueError, "Natural captures"):
            self.run_fixture(reviewed=reviewed)

    def test_shared_prior_outing_keeps_distinct_reports_and_checks_context(self):
        reviewed = item()
        reviewed["probable_shared_outing_with_prior_report_ids"] = ["2"]
        prior = item()
        prior.update(
            report_id="2", source_url="https://castingnet.jp/shop/choka_detail.php?s=1&no=2"
        )
        raw = document() + document(key="2")
        rows, audit = self.run_fixture(text=raw, reviewed=reviewed, previous={"reports": [prior]})
        self.assertEqual(len(rows), 1)
        self.assertEqual(
            rows[0]["environmental_outing_independence_status"],
            "probable_shared_outing_with_prior_report",
        )
        self.assertEqual(audit["probable_shared_outings_with_previous_review"], 1)
        changed_prior = document(key="2").replace("2026年11月25日", "2026年11月26日")
        with self.assertRaisesRegex(ValueError, "date or clock"):
            self.run_fixture(
                text=document() + changed_prior, reviewed=reviewed, previous={"reports": [prior]}
            )
        reviewed["probable_shared_outing_with_prior_report_ids"] = ["missing"]
        with self.assertRaisesRegex(ValueError, "prior outing ID"):
            self.run_fixture(reviewed=reviewed)

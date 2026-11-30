"""Temporary synthetic sources verify blind-selection and manual clock/measurement evidence."""

import copy
import hashlib
import json
import re
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.japan_scope import TARGETS
from tools.bite_research.japan_scope_batch2 import id_set_sha256
from tools.bite_research.japan_scope_batch5 import (
    PREVIOUS,
    REVIEW,
    SELECTION,
    review_batch,
    verify_selection,
)
from tools.bite_research.tests.test_japan_scope import document, item


class JapanScopeBatch5Tests(unittest.TestCase):
    def run_fixture(
        self,
        *,
        changes=None,
        time_label="6:00～14:00",
        narrative=None,
        table_count=5,
        selection_changes=None,
    ):
        narrative = "私の釣果は5匹。14時で終了。" if narrative is None else narrative
        text = document(count=f"合計 {table_count} 匹", narrative=narrative)
        if time_label is None:
            text = re.sub(r"<tr><th>時間</th>.*?</tr>", "", text)
        else:
            text = text.replace("6:00～14:00", time_label)
        raw = text.encode()
        sha = hashlib.sha256(raw).hexdigest()
        row = item()
        row.update(
            source_asset_sha256=sha,
            source_time_label=time_label,
            reported_window_seconds=28800 if time_label == "6:00～14:00" else None,
            table_target_count=table_count,
            selection_stratum="narrow_first_person",
            window_alignment="declared_window_no_specific_conflict",
            actor_resolution_basis="explicit_personal_numeric_sequence",
        )
        row.update(copy.deepcopy(changes or {}))
        selection = {
            "strong_report_ids": ["1"],
            "ending_report_ids": [],
            "seed": "synthetic",
            "selected_source_assets": [
                {"report_id": "1", "source_asset_path": "page.html", "source_asset_sha256": sha}
            ],
        }
        selection.update(copy.deepcopy(selection_changes or {}))
        previous = {"reports": [{"report_id": "99"}]}
        batch = {
            "reports": [row],
            "expected_report_count": 1,
            "previous_review_id_set_sha256": id_set_sha256(["99"]),
        }
        asset = {"path": "page.html", "bytes": len(raw), "sha256": sha}
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "page.html").write_bytes(raw)
            return review_batch(
                root,
                batch,
                previous,
                {"assets": [asset]},
                json.loads(TARGETS.read_text()),
                selection,
            )

    def test_precommitted_ids_source_instances_and_strata_are_verified(self):
        for change in [
            {"strong_report_ids": ["2"]},
            {"ending_report_ids": ["1"]},
            {"strong_report_ids": [], "ending_report_ids": ["1"]},
        ]:
            with self.subTest(change=change), self.assertRaises(ValueError):
                self.run_fixture(selection_changes=change)
        with self.assertRaises(ValueError):
            self.run_fixture(changes={"source_asset_sha256": "changed"})

    def test_narrative_clock_recovers_elapsed_not_active_effort_from_missing_table(self):
        locators = ["釣りスタートは8:30", "15:00までたっぷり楽しんで僕は5匹"]
        recovery = {
            "start_locator": locators[0],
            "end_locator": locators[1],
            "elapsed_seconds": 23400,
        }
        rows, audit = self.run_fixture(
            time_label=None,
            narrative="。".join(locators),
            changes={"narrative_locators": locators, "narrative_clock_recovery": recovery},
        )
        row = rows[0]
        self.assertIsNone(row["reported_window_seconds"])
        self.assertEqual(row["reviewed_elapsed_window_seconds"], 23400)
        self.assertTrue(row["closed_any_reviewed_window_supported"])
        self.assertIn("not_net_active", row["reviewed_exposure_basis"])
        self.assertEqual(audit["quota_added"], 0)

    def test_narrative_clock_cannot_silently_override_existing_table_window(self):
        locators = ["釣りスタートは8:30", "15:00まで僕は5匹"]
        with self.assertRaises(ValueError):
            self.run_fixture(
                narrative="。".join(locators),
                changes={
                    "narrative_locators": locators,
                    "narrative_clock_recovery": {
                        "start_locator": locators[0],
                        "end_locator": locators[1],
                        "elapsed_seconds": 23400,
                    },
                },
            )

    def test_narrative_clock_rejects_unverified_duration(self):
        locators = ["釣りスタートは8:30", "15:00まで僕は5匹"]
        with self.assertRaises(ValueError):
            self.run_fixture(
                time_label=None,
                narrative="。".join(locators),
                changes={
                    "narrative_locators": locators,
                    "narrative_clock_recovery": {
                        "start_locator": locators[0],
                        "end_locator": locators[1],
                        "elapsed_seconds": 999,
                    },
                },
            )

    def test_split_declared_windows_preserve_envelope_and_exclude_only_explicit_gap(self):
        split = {
            "intervals_local_minutes": [[600, 720], [840, 960]],
            "summed_interval_seconds": 14400,
            "envelope_seconds": 21600,
        }
        rows, _ = self.run_fixture(
            time_label="10：00～12：00 14：00～16：00",
            narrative="私の釣果は5匹。16時で終了。",
            changes={
                "narrative_locators": ["私の釣果は5匹", "16時で終了"],
                "split_clock_recovery": split,
            },
        )
        self.assertEqual(rows[0]["reviewed_elapsed_window_seconds"], 14400)
        self.assertIsNone(rows[0]["reported_window_seconds"])
        self.assertIn("excludes_explicit_gap", rows[0]["reviewed_exposure_basis"])

    def test_split_window_cannot_smuggle_arbitrary_total(self):
        with self.assertRaises(ValueError):
            self.run_fixture(
                time_label="10:00～12:00 14:00～16:00",
                changes={
                    "split_clock_recovery": {
                        "intervals_local_minutes": [[600, 720], [840, 960]],
                        "summed_interval_seconds": 21600,
                        "envelope_seconds": 21600,
                    }
                },
            )

    def test_approximate_count_cannot_be_exact(self):
        with self.assertRaises(ValueError):
            self.run_fixture(changes={"approximate_personal_count": 5})
        rows, _ = self.run_fixture(
            changes={"approximate_personal_count": 5, "individual_reported_count": None}
        )
        self.assertFalse(rows[0]["personal_quantity_with_any_reviewed_window_supported"])

    def test_capture_stages_keep_decoy_score_separate_and_must_match_source_numbers(self):
        narrative = "7匹（込み9匹）。練習をして3匹。14時で終了。"
        locators = ["7匹（込み9匹）", "練習をして3匹", "14時で終了"]
        stages = [
            {"count": 7, "inclusive_score": 9, "locator": locators[0]},
            {"count": 3, "inclusive_score": None, "locator": locators[1]},
        ]
        changes = {
            "individual_reported_count": 10,
            "narrative_locators": locators,
            "current_day_natural_capture_stages": stages,
        }
        rows, _ = self.run_fixture(table_count=10, narrative=narrative, changes=changes)
        self.assertEqual(rows[0]["individual_reported_count"], 10)
        changes["current_day_natural_capture_stages"][0]["inclusive_score"] = 99
        with self.assertRaises(ValueError):
            self.run_fixture(table_count=10, narrative=narrative, changes=changes)

    def test_dependency_without_pinned_support_is_rejected(self):
        with self.assertRaises(ValueError):
            self.run_fixture(changes={"same_declared_day_location_report_candidates": ["missing"]})

    def test_tracked_selection_preserves_all24_and_excludes_all_prior_and_supplemental_ids(self):
        review = json.loads(REVIEW.read_text())
        selection = json.loads(SELECTION.read_text())
        verify_selection(review, selection)
        self.assertEqual(
            (len(selection["strong_report_ids"]), len(selection["ending_report_ids"])), (14, 10)
        )
        prior = []
        for path in PREVIOUS:
            payload = json.loads(path.read_text())
            prior += payload["reports"] + payload.get("supplemental_unmapped_target_reports", [])
        self.assertFalse(
            {r["report_id"] for r in prior} & {r["report_id"] for r in review["reports"]}
        )
        self.assertEqual(
            review["previous_review_id_set_sha256"], id_set_sha256(r["report_id"] for r in prior)
        )


if __name__ == "__main__":
    unittest.main()

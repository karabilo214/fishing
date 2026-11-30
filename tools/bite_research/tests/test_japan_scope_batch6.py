"""Synthetic sixth-batch checks preserve elapsed units, negative outcomes and disposition uncertainty."""

import copy
import hashlib
import json
import tempfile
import unittest
from collections import Counter
from pathlib import Path

from tools.bite_research.japan_scope import TARGETS
from tools.bite_research.japan_scope_batch2 import id_set_sha256
from tools.bite_research.japan_scope_batch6 import (
    FEATURE_MASKS,
    PREVIOUS,
    REVIEW,
    SELECTION,
    review_batch,
    verify_queue_selection,
)
from tools.bite_research.tests.test_japan_scope import document, item


class JapanScopeBatch6Tests(unittest.TestCase):
    def fixture(
        self,
        *,
        changes=None,
        narrative=None,
        raw_count="合計 5 匹",
        target="ワカサギ",
        time_label="6:00～14:00",
        seconds=28800,
        selection_changes=None,
    ):
        raw = (
            document(
                count=raw_count, target=target, narrative=narrative or "私の釣果は5匹。14時で終了。"
            )
            .replace("6:00～14:00", time_label)
            .encode()
        )
        sha = hashlib.sha256(raw).hexdigest()
        row = item()
        row.update(
            source_asset_sha256=sha,
            source_time_label=time_label,
            reported_window_seconds=seconds,
            window_alignment="declared_window_no_specific_conflict",
            actor_resolution_basis="explicit_personal_numeric_sequence",
            outcome_measurement_kind="reported_target_catch_count",
            reported_environmental_claims=[],
            feature_masks={
                key: key
                in {
                    "target_taxon_declared",
                    "local_date_reported",
                    "reported_elapsed_window_present",
                }
                for key in FEATURE_MASKS
            },
            capture_disposition={
                "status": "not_reported",
                "locators": [],
                "retained_count": None,
                "released_count": None,
                "held_count": None,
            },
            bait_context={
                "source_label": None,
                "status": "not_reported",
                "locators": [],
                "initial_live_decoy_count": None,
            },
        )
        row.update(copy.deepcopy(changes or {}))
        previous = {"reports": [{"report_id": "99"}]}
        review = {
            "reports": [row],
            "expected_report_count": 1,
            "previous_review_id_set_sha256": id_set_sha256(["99"]),
        }
        selection = {
            "seed": "synthetic",
            "selected_source_assets": [
                {
                    "report_id": row["report_id"],
                    "source_asset_path": "page.html",
                    "source_asset_sha256": sha,
                    "group_candidate": row["group_candidate"],
                }
            ],
        }
        selection.update(copy.deepcopy(selection_changes or {}))
        asset = {"path": "page.html", "bytes": len(raw), "sha256": sha}
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "page.html").write_bytes(raw)
            return review_batch(
                root,
                review,
                previous,
                {"assets": [asset]},
                json.loads(TARGETS.read_text()),
                selection,
            )

    def test_unknown_depth_oxygen_and_disposition_do_not_block_elapsed_observation(self):
        rows, audit = self.fixture()
        self.assertTrue(rows[0]["individual_quantity_window_review_supported"])
        self.assertFalse(rows[0]["feature_masks"]["oxygen_quantified"])
        self.assertIsNone(rows[0]["capture_disposition"]["released_count"])
        self.assertIn("not_net_active", rows[0]["reported_elapsed_window_unit"])
        self.assertEqual(audit["quota_added"], 0)

    def test_personal_current_zero_survives_range_and_companion_results(self):
        changes = {
            "profile_id": "carp",
            "group_candidate": "mixed_feeders",
            "table_target_count": None,
            "table_target_ranges": [[0, 4]],
            "individual_reported_count": 0,
            "temporal_scope": "bounded_interval_result",
            "narrative_locators": ["今回も1時間勝負", "私はボウズでした"],
            "explicit_whole_personal_zero": True,
            "whole_zero_locator": "私はボウズでした",
        }
        rows, audit = self.fixture(
            target="コイ",
            raw_count="0 - 4 匹",
            time_label="11:30～12:30",
            seconds=3600,
            narrative="今回も1時間勝負、同行者4匹、私はボウズでした。",
            changes=changes,
        )
        self.assertEqual(rows[0]["individual_reported_count"], 0)
        self.assertTrue(rows[0]["individual_bounded_interval_result_review_supported"])
        self.assertEqual(audit["explicit_whole_personal_zero_records"], 1)

    def test_release_policy_cannot_create_actual_released_count(self):
        locator = "5匹リリースすると決めています"
        disposition = {
            "status": "policy_or_intention_only",
            "locators": [locator],
            "retained_count": None,
            "released_count": 5,
            "held_count": None,
        }
        with self.assertRaises(ValueError):
            self.fixture(
                narrative="私の釣果は5匹。14時で終了。" + locator,
                changes={
                    "narrative_locators": ["私の釣果は5匹", "14時で終了", locator],
                    "capture_disposition": disposition,
                },
            )
        disposition["released_count"] = None
        rows, _ = self.fixture(
            narrative="私の釣果は5匹。14時で終了。" + locator,
            changes={
                "narrative_locators": ["私の釣果は5匹", "14時で終了", locator],
                "capture_disposition": disposition,
            },
        )
        self.assertIsNone(rows[0]["capture_disposition"]["released_count"])

    def test_live_holding_is_not_harvest(self):
        locator = "船残りは5匹"
        disposition = {
            "status": "live_hold_final_fate_unknown",
            "locators": [locator],
            "retained_count": 5,
            "released_count": None,
            "held_count": 5,
        }
        with self.assertRaises(ValueError):
            self.fixture(
                narrative="私の釣果は5匹。14時で終了。" + locator,
                changes={
                    "narrative_locators": ["私の釣果は5匹", "14時で終了", locator],
                    "capture_disposition": disposition,
                },
            )

    def test_missing_bait_count_does_not_become_two(self):
        with self.assertRaises(ValueError):
            self.fixture(
                changes={
                    "bait_context": {
                        "source_label": None,
                        "status": "not_reported",
                        "locators": [],
                        "initial_live_decoy_count": 2,
                    }
                }
            )

    def test_weight_only_cannot_become_fish_count(self):
        locator = "私はコイ計21kgゲット"
        changes = {
            "profile_id": "carp",
            "group_candidate": "mixed_feeders",
            "table_target_count": 25,
            "individual_reported_count": 21,
            "catch_scope": "unresolved",
            "narrative_locators": [locator],
            "personal_reported_weight_kg": 21,
            "personal_weight_locator": locator,
            "outcome_measurement_kind": "personal_reported_weight_only",
        }
        with self.assertRaises(ValueError):
            self.fixture(target="コイ", raw_count="合計 25 匹", narrative=locator, changes=changes)
        changes["individual_reported_count"] = None
        rows, _ = self.fixture(
            target="コイ", raw_count="合計 25 匹", narrative=locator, changes=changes
        )
        self.assertIsNone(rows[0]["individual_reported_count"])
        self.assertEqual(rows[0]["personal_reported_weight_kg"], 21)

    def test_active_time_and_missing_masks_are_not_silently_invented(self):
        masks = {key: False for key in FEATURE_MASKS}
        masks["net_active_rod_time_measured"] = True
        with self.assertRaises(ValueError):
            self.fixture(changes={"feature_masks": masks})
        with self.assertRaises(ValueError):
            self.fixture(changes={"feature_masks": {}})

    def test_rig_depth_units_and_type_do_not_become_bottom_depth(self):
        masks = {
            key: key
            in {
                "target_taxon_declared",
                "local_date_reported",
                "reported_elapsed_window_present",
                "numeric_rig_depth_reported",
            }
            for key in FEATURE_MASKS
        }
        claim = {
            "kind": "initial_rig_depth",
            "value": 0.8,
            "unit": "m",
            "qualifier": "reported",
            "locator": "タナ80cm",
        }
        changes = {
            "feature_masks": masks,
            "reported_environmental_claims": [claim],
            "narrative_locators": ["私の釣果は5匹", "14時で終了", "タナ80cm"],
        }
        rows, _ = self.fixture(narrative="私の釣果は5匹。14時で終了。タナ80cm。", changes=changes)
        self.assertTrue(rows[0]["feature_masks"]["numeric_rig_depth_reported"])
        self.assertFalse(rows[0]["feature_masks"]["numeric_bottom_depth_reported"])
        claim["value"] = 80
        with self.assertRaises(ValueError):
            self.fixture(narrative="私の釣果は5匹。14時で終了。タナ80cm。", changes=changes)

    def test_preselection_source_group_and_ids_are_fixed(self):
        with self.assertRaises(ValueError):
            self.fixture(selection_changes={"selected_source_assets": []})
        with self.assertRaises(ValueError):
            self.fixture(changes={"source_asset_sha256": "changed"})

    def test_queue_hash_and_selected_order_are_verified_by_shared_helper(self):
        queue = [
            {
                "report_id": str(index),
                "group_candidate": group,
                "candidate_flags": [],
                "reported_window_seconds": 3600,
                "evidence": [],
            }
            for index, group in enumerate(("herbivores", "planktivores", "mixed_feeders"))
        ]
        raw = json.dumps(queue).encode()
        selection = {
            "queue_sha256": hashlib.sha256(raw).hexdigest(),
            "seed": "synthetic",
            "selected_source_assets": [{"report_id": str(index)} for index in range(3)],
        }
        self.assertEqual(verify_queue_selection(raw, selection), ["0", "1", "2"])
        with self.assertRaises(ValueError):
            verify_queue_selection(raw + b" ", selection)
        changed = copy.deepcopy(selection)
        changed["selected_source_assets"].reverse()
        with self.assertRaises(ValueError):
            verify_queue_selection(raw, changed)

    def test_tracked_review_excludes168_and_retains_group_strata(self):
        review = json.loads(REVIEW.read_text())
        selection = json.loads(SELECTION.read_text())
        self.assertEqual(
            Counter(r["group_candidate"] for r in review["reports"]),
            {"herbivores": 8, "planktivores": 8, "mixed_feeders": 8},
        )
        previous = []
        for path in PREVIOUS:
            payload = json.loads(path.read_text())
            previous += payload["reports"] + payload.get("supplemental_unmapped_target_reports", [])
        self.assertEqual(len(previous), 168)
        self.assertFalse(
            {r["report_id"] for r in previous} & {r["report_id"] for r in review["reports"]}
        )
        self.assertEqual(selection["excluded_gold_ids"], 168)
        self.assertEqual(
            review["previous_review_id_set_sha256"], id_set_sha256(r["report_id"] for r in previous)
        )


if __name__ == "__main__":
    unittest.main()

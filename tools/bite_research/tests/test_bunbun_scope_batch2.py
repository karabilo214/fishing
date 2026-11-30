"""Scope regressions use public fact annotations and synthetic HTML only."""

import copy
import json
import unittest
from collections import Counter
from pathlib import Path

from tools.bite_research.bunbun_scope_batch2 import (
    CATEGORIES,
    SOURCE_ID,
    apply_overlay,
    narrative,
    prepare_row,
    validate_review,
    verify_selection,
)
from tools.bite_research.bunbun_targets import fields
from tools.bite_research.kishinami_collector import sha

REVIEW = Path(__file__).parents[1] / "bunbun_scope_batch2.json"


def synthetic(body="ワカサギ狙い。5匹で終了。2時間。"):
    raw = (
        "<dl><dt>釣行日</dt><dd>2020.01.01</dd><dt>数</dt><dd>5匹</dd>"
        "<dt>魚種</dt><dd>ワカサギ</dd></dl>"
        f'<div class="p-post_fishing__comment__body">{body}</div>'
    ).encode()
    field_sha = sha(json.dumps(fields(raw), sort_keys=True, ensure_ascii=False).encode())
    row = {
        "source_asset_sha256": sha(raw),
        "source_asset_bytes": len(raw),
        "source_fields_sha256": field_sha,
        "candidate_fields_sha256": field_sha,
        "narrative_sha256": sha(narrative(raw).encode()),
        "date": "2020-01-01",
        "actor_scope": "individual_narrator",
        "personal_count": {"count": 5, "scope": "individual", "locator": "5匹"},
        "table_contextual_personal_count": None,
        "party_components": [],
        "stages": [],
        "whole_reported_duration": {
            "seconds": 7200,
            "precision": "unqualified_reported",
            "scope": "whole_outing",
            "locator": "2時間",
        },
        "other_time_evidence": [],
        "historical_references": [],
        "fate_components": [],
        "target_intention": {
            "status": "declared",
            "label": "ワカサギ",
            "locators": ["ワカサギ狙い"],
        },
        "locators": [],
    }
    return raw, row


class ScopeFactsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.reviews = {r["report_id"]: r for r in json.loads(REVIEW.read_text())["reports"]}

    def prepared(self, key):
        return prepare_row(self.reviews[key])

    def test_previous_day175_does_not_supply_today52_with7hours(self):
        row = self.prepared("215154")
        self.assertEqual(row["personal_count"]["count"], 52)
        self.assertEqual(row["historical_references"][0]["count"], 175)
        self.assertIsNone(row["whole_reported_duration"])
        self.assertFalse(row["use_masks"]["whole_personal_quantity_reported_duration"])

    def test_afternoon20_in3hours_not_table36_whole_session(self):
        row = self.prepared("213682")
        self.assertEqual(row["table_contextual_personal_count"]["count"], 36)
        self.assertIsNone(row["personal_count"])
        self.assertEqual(row["stages"][0]["landed_count"], 20)
        self.assertTrue(row["use_masks"]["stage_quantity_duration_relation"])
        self.assertFalse(row["use_masks"]["whole_personal_quantity_reported_duration"])

    def test_family_personal3_nested_in8_never_summed_or_divided(self):
        row = self.prepared("102901")
        self.assertEqual(row["personal_count"]["count"], 3)
        self.assertEqual(row["party_components"][0]["count"], 8)
        self.assertTrue(row["use_masks"]["partial_landed_zero_stage"])
        self.assertFalse(row["use_masks"]["whole_personal_landed_zero"])

    def test_party_four_species_not_individual17(self):
        row = self.prepared("99550")
        self.assertIsNone(row["personal_count"])
        self.assertEqual([f["count"] for f in row["party_components"]], [17, 5, 4, 1])
        self.assertTrue(row["use_masks"]["party_quantity_whole_clock_proxy"])
        self.assertFalse(row["use_masks"]["personal_quantity_explicit"])
        self.assertFalse(row["use_masks"]["individual_active_person_hour_cpue"])

    def test_confirmed_landed_zero_survives_hooked_lost_fish(self):
        row = self.prepared("5553")
        self.assertTrue(row["use_masks"]["whole_personal_landed_zero"])
        self.assertEqual(row["stages"][0]["lost_before_landing_count"], 1)
        self.assertIsNone(row["whole_reported_duration"])
        self.assertEqual(row["other_time_evidence"][0]["kind"], "recast_recurrence_not_duration")

    def test_release_subset_neither_added_nor_automatically_retained_remainder(self):
        row = self.prepared("215731")
        self.assertEqual(row["personal_count"]["count"], 27)
        self.assertEqual(row["fate_components"][0]["count"], 6)
        self.assertTrue(row["use_masks"]["released_count_or_minimum_event"])
        self.assertFalse(row["use_masks"]["retained_count_explicit"])

    def test_planned4hours_and_season700_not_current8_exposure(self):
        row = self.prepared("220473")
        self.assertEqual(row["personal_count"]["count"], 8)
        self.assertIsNone(row["whole_reported_duration"])
        self.assertFalse(row["use_masks"]["whole_personal_quantity_reported_duration"])
        self.assertEqual(row["historical_references"][1]["scope"], "season_cumulative_not_current")

    def test_caught_species_does_not_establish_target_and_bound_is_not_exact(self):
        row = self.prepared("9100")
        self.assertTrue(row["use_masks"]["target_unknown_despite_caught_species"])
        self.assertFalse(row["use_masks"]["target_declared"])
        self.assertTrue(row["use_masks"]["whole_bounded_reported_duration"])
        self.assertFalse(row["use_masks"]["whole_unqualified_reported_duration"])

    def test_bass_no_response_and_boat_duration_not_target_specific_cpue(self):
        row = self.prepared("116436")
        self.assertTrue(row["use_masks"]["whole_personal_quantity_boat_clock_proxy"])
        self.assertFalse(row["use_masks"]["whole_personal_quantity_reported_duration"])
        self.assertIsNone(row["stages"][0]["landed_count"])
        self.assertFalse(row["use_masks"]["partial_landed_zero_stage"])

    def test_corrected116_not_photo105_and_all_kept21_stays_counted_once(self):
        self.assertEqual(self.prepared("166055")["personal_count"]["count"], 116)
        row = self.prepared("216651")
        self.assertEqual(row["personal_count"]["count"], 21)
        self.assertEqual(row["fate_components"][0]["count"], 21)
        self.assertTrue(row["use_masks"]["retained_count_explicit"])
        self.assertFalse(row["use_masks"]["independent_session_quota"])

    def test_current3rods_not_usual2_and_zero_bites_not_whole_zero(self):
        row = self.prepared("8078")
        self.assertEqual(row["reported_rod_count"]["count"], 3)
        self.assertTrue(row["use_masks"]["partial_zero_bites_not_catch"])
        self.assertFalse(row["use_masks"]["whole_personal_landed_zero"])
        self.assertEqual(row["personal_count"]["count"], 2)

    def test_validator_grounding_and_numeric_tamper(self):
        raw, row = synthetic()
        self.assertEqual(validate_review(raw, row), row)
        row["personal_count"]["count"] = 6
        with self.assertRaisesRegex(ValueError, "not grounded"):
            validate_review(raw, row)

    def test_no_response_cannot_become_zero_catch(self):
        raw, row = synthetic("ワカサギ狙い。5匹で終了。2時間。反応なし。")
        row["stages"] = [
            {"landed_count": 0, "locator": "反応なし", "zero_basis": "explicit_no_fish_stage"}
        ]
        with self.assertRaisesRegex(ValueError, "not grounded"):
            validate_review(raw, row)

    def test_planned_duration_cannot_become_whole_exposure(self):
        raw, row = synthetic("ワカサギ狙い。5匹で終了。今回は4時間の予定。")
        row["whole_reported_duration"].update(seconds=14400, locator="4時間")
        row["other_time_evidence"] = [
            {"kind": "planned_not_actual_duration", "locator": "今回は4時間の予定"}
        ]
        with self.assertRaisesRegex(ValueError, "cannot become whole"):
            validate_review(raw, row)

    def test_approximate_or_bounded_duration_cannot_become_exact(self):
        for suffix in ("弱", "ほど"):
            with self.subTest(suffix=suffix):
                raw, row = synthetic("ワカサギ狙い。5匹で終了。2時間" + suffix + "。")
                row["whole_reported_duration"]["locator"] = "2時間" + suffix
                with self.assertRaisesRegex(ValueError, "cannot become exact"):
                    validate_review(raw, row)

    def test_join_is_original_identity_and_sha_without_session_promotion(self):
        review = self.prepared("215731")
        original = {
            "source_id": SOURCE_ID,
            "unit_key": "215731",
            "context": {"candidate_preparation": {"source_sha256": review["source_asset_sha256"]}},
            "outcomes": {"untouched": True},
            "rate_ready": False,
            "effort": None,
            "flags": [],
        }
        records = [copy.deepcopy(original)]
        self.assertEqual(apply_overlay(records, [review]), 1)
        self.assertEqual(len(records), 1)
        self.assertEqual(records[0]["outcomes"], original["outcomes"])
        self.assertFalse(records[0]["rate_ready"])
        self.assertIsNone(records[0]["effort"])
        self.assertEqual(
            records[0]["context"]["scope_review_batch2"]["personal_count"]["count"], 27
        )

    def test_join_batch_is_atomic_on_wrong_raw_sha(self):
        reviews = [self.prepared(key) for key in ("215731", "216139")]
        rows = [
            {
                "source_id": SOURCE_ID,
                "unit_key": r["report_id"],
                "context": {"source_asset_sha256": r["source_asset_sha256"]},
            }
            for r in reviews
        ]
        rows[1]["context"]["source_asset_sha256"] = "wrong"
        before = copy.deepcopy(rows)
        with self.assertRaisesRegex(ValueError, "raw SHA"):
            apply_overlay(rows, reviews)
        self.assertEqual(rows, before)

    def test_existing_review_cannot_be_overwritten_and_batch_stays_atomic(self):
        reviews = [self.prepared(key) for key in ("215731", "216139")]
        rows = [
            {
                "source_id": SOURCE_ID,
                "unit_key": r["report_id"],
                "context": {"source_asset_sha256": r["source_asset_sha256"]},
            }
            for r in reviews
        ]
        rows[1]["context"]["scope_review_batch2"] = {"previous": True}
        before = copy.deepcopy(rows)
        with self.assertRaisesRegex(ValueError, "cannot overwrite"):
            apply_overlay(rows, reviews)
        self.assertEqual(rows, before)

    def test_overlay_cannot_attach_same_id_to_other_source(self):
        review = self.prepared("215731")
        review["source_id"] = "other"
        with self.assertRaisesRegex(ValueError, "another source"):
            apply_overlay([], [review])


class SelectionTests(unittest.TestCase):
    def setUp(self):
        seed = "synthetic-frozen-seed"
        self.gold = {"gold" + str(i) for i in range(5)}
        self.candidates, selected = [], []
        for group in CATEGORIES:
            group_rows = []
            for i in range(6):
                key = group + str(i)
                candidate = {
                    "report_id": key,
                    "discovered_category": group,
                    "source_sha256": "a" * 64,
                    "structured_fields_sha256": "b" * 64,
                    "masks": {"quantity_and_time_expressions_cooccur": True},
                }
                self.candidates.append(candidate)
                group_rows.append(
                    {
                        "report_id": key,
                        "source_record_id": key,
                        "source_id": SOURCE_ID,
                        "source_asset_path": key + ".html",
                        "source_asset_sha256": "a" * 64,
                        "source_asset_bytes": 100,
                        "candidate_fields_sha256": "b" * 64,
                        "category": group,
                        "source_url": "https://example.test/" + key,
                        "selection_hash": sha(f"{seed}:{group}:{key}".encode()),
                    }
                )
            selected.extend(sorted(group_rows, key=lambda r: r["selection_hash"]))
        self.selection = {
            "selected_before_source_reading": True,
            "seed": seed,
            "selected_source_assets": selected,
            "excluded_pilot_gold_report_ids": sorted(self.gold),
            "eligible_pool_by_category": dict(
                Counter(c["discovered_category"] for c in self.candidates)
            ),
        }
        self.review = {"reports": copy.deepcopy(selected)}

    def test_reproducible_six_per_category_selection(self):
        verify_selection(self.review, self.selection, self.candidates, self.gold)

    def test_changed_order_cannot_replace_seeded_choice(self):
        self.selection["selected_source_assets"][:2] = self.selection["selected_source_assets"][
            1::-1
        ]
        with self.assertRaisesRegex(ValueError, "seeded category ranking"):
            verify_selection(self.review, self.selection, self.candidates, self.gold)

    def test_gold_exclusion_and_source_instance_are_binding(self):
        self.review["reports"][0]["source_asset_sha256"] = "changed"
        with self.assertRaisesRegex(ValueError, "fixed selection"):
            verify_selection(self.review, self.selection, self.candidates, self.gold)
        self.review = {"reports": copy.deepcopy(self.selection["selected_source_assets"])}
        self.selection["excluded_pilot_gold_report_ids"].pop()
        with self.assertRaisesRegex(ValueError, "gold exclusion"):
            verify_selection(self.review, self.selection, self.candidates, self.gold)


if __name__ == "__main__":
    unittest.main()

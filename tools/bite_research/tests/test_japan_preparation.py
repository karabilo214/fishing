"""Report review must preserve partial evidence without guessing intent or trip independence."""

import copy
import json
import unittest

from tools.bite_research.corpus_merge import unit
from tools.bite_research.japan_preparation import REVIEW, prepare, review_index, size_bounds_cm


def catch(label="ワカサギ", count=12, bounds=None, size="5 - 10 cm"):
    return {
        "source_taxon": label,
        "reported_total": count,
        "reported_range": bounds,
        "source_size": size,
    }


def report(key="42", target="ワカサギ", catches=None, seconds=3600, **changes):
    return unit(
        "casting_staff_reports",
        key,
        "angling_report",
        "Eurasia",
        "JP:source-label:lake",
        country="JP",
        local_date="2026-11-25",
        outcomes={"reported_catches": {"entries": [catch()] if catches is None else catches}},
        context={
            "source_target_label": target,
            "source_url": "https://castingnet.jp/shop/choka_detail.php?s=1&no=" + key,
            "reported_window_seconds": seconds,
            "author_hash": "private-author-hash",
            "source_location_label": "PRIVATE LOCATION",
            "possible_author_site_day_cluster": "private-author-day-location",
            "companions_reported": True,
            "source_fields": {"時間": "7:00~8:00", "エサ": "PRIVATE BAIT NOTE"},
            **changes,
        },
    )


class JapanPreparationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.review = json.loads(REVIEW.read_text())

    def test_explicit_intent_maps_typical_profile_without_activating_session_or_leaking_context(
        self,
    ):
        original = report()
        before = copy.deepcopy(original)
        rows, audit = prepare([original], self.review)
        row = rows[0]
        self.assertEqual(row["scientific_name_candidate"], "Hypomesus nipponensis")
        self.assertEqual(row["group_candidate"], "planktivores")
        self.assertTrue(row["research_masks"]["conditional_report_quantity_window_association"])
        self.assertFalse(row["research_masks"]["normalized_person_hour_cpue"])
        self.assertFalse(row["research_masks"]["independent_session_quota"])
        self.assertEqual(audit["quota_added"], 0)
        self.assertEqual(original, before)
        self.assertNotIn("PRIVATE", json.dumps(row))
        self.assertNotIn("private-author", json.dumps(row))

    def test_caught_species_and_generic_method_do_not_supply_target(self):
        for target in [None, "", "友釣り", "ドーム船", "キス", "シコイワシ"]:
            with self.subTest(target=target):
                rows, _ = prepare([report(target=target)], self.review)
                self.assertIsNone(rows[0]["group_candidate"])
                self.assertFalse(rows[0]["research_masks"]["source_target_profile_description"])

    def test_unknown_weather_or_clock_does_not_remove_known_target_quantity(self):
        rows, _ = prepare([report(seconds=None)], self.review)
        row = rows[0]
        self.assertEqual(row["reported_target_count"], 12)
        self.assertTrue(row["research_masks"]["reported_target_point_quantity"])
        self.assertFalse(row["research_masks"]["conditional_report_quantity_window_association"])

    def test_target_count_uses_matching_species_only_and_zero_is_not_missing(self):
        rows, _ = prepare(
            [report(catches=[catch(count=0), catch(label="コイ", count=99)])], self.review
        )
        self.assertEqual(rows[0]["reported_target_count"], 0)
        self.assertTrue(rows[0]["research_masks"]["conditional_report_quantity_window_association"])
        self.assertFalse(rows[0]["research_masks"]["binary_full_trip_success_calibration"])
        bycatch_only, _ = prepare([report(catches=[catch(label="コイ")])], self.review)
        self.assertIsNone(bycatch_only[0]["reported_target_count"])

    def test_range_and_repeated_taxon_rows_are_not_summed_or_expanded(self):
        ranged, _ = prepare([report(catches=[catch(count=None, bounds=[0, 12])])], self.review)
        self.assertEqual(len(ranged), 1)
        self.assertIsNone(ranged[0]["reported_target_count"])
        self.assertEqual(ranged[0]["matching_catches"][0]["reported_range"], [0, 12])
        repeated, _ = prepare([report(catches=[catch(), catch(count=5)])], self.review)
        self.assertIsNone(repeated[0]["reported_target_count"])
        self.assertIn("multiple_matching_catch_entries_not_summed", repeated[0]["flags"])

    def test_ayu_territorial_capture_and_managed_herabuna_stay_separate(self):
        rows, _ = prepare(
            [
                report("1", "鮎友釣り", [catch("アユ")]),
                report("2", "管理釣りヘラブナ", [catch("ヘラブナ", size="30 - 40 cm")]),
            ],
            self.review,
        )
        self.assertEqual(rows[0]["capture_mechanism"], "territorial_decoy_not_bait_ingestion")
        self.assertIn("ayu_live_decoy_exclusion_from_source_total_unverified", rows[0]["flags"])
        self.assertEqual(rows[1]["group_candidate"], "planktivores")
        self.assertIn("managed_setting_label_present", rows[1]["flags"])
        self.assertEqual(rows[1]["matching_catches"][0]["size_bounds_cm"], [30, 40])

    def test_deduplicates_views_but_clusters_reports_without_destroying_observations(self):
        one, two = report("1"), report("2")
        rows, audit = prepare([one, one, two], self.review)
        self.assertEqual(len(rows), 2)
        self.assertEqual(audit["duplicate_source_views_removed"], 1)
        self.assertEqual(
            audit["groups"]["planktivores"][
                "known_author_day_location_clusters_in_partial_candidates"
            ],
            1,
        )
        changed = copy.deepcopy(one)
        changed["local_date"] = "2026-11-26"
        with self.assertRaises(ValueError):
            prepare([one, changed], self.review)

    def test_missing_cluster_is_not_shared_by_all_unknown_authors(self):
        rows, audit = prepare([report(author_hash=None)], self.review)
        self.assertIsNone(rows[0]["author_day_location_cluster_hash"])
        self.assertEqual(
            audit["groups"]["planktivores"][
                "known_author_day_location_clusters_in_partial_candidates"
            ],
            0,
        )

    def test_review_conflicting_aliases_are_rejected_and_size_bounds_are_preserved(self):
        altered = copy.deepcopy(self.review)
        altered["profiles"][1]["target_aliases"].append("ワカサギ")
        with self.assertRaises(ValueError):
            review_index(altered)
        self.assertEqual(size_bounds_cm("１５ - ２５ ｃｍ"), [15, 25])
        self.assertEqual(size_bounds_cm("15 cm"), [15, 15])
        for value in ["25 - 15 cm", "0 cm", "15 cm以上", "15 - 20 mm", "不明"]:
            self.assertIsNone(size_bounds_cm(value))

    def test_empty_input_has_stable_zero_masks_for_all_five_groups(self):
        rows, audit = prepare([], self.review)
        self.assertEqual(rows, [])
        self.assertEqual(len(audit["groups"]), 5)
        for group in audit["groups"].values():
            self.assertEqual(group["explicit_target_candidate_reports"], 0)
            self.assertEqual(len(group["research_mask_counts"]), 7)
            self.assertTrue(all(value == 0 for value in group["research_mask_counts"].values()))

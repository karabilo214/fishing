"""Canonical UKCP outcomes preserve source grains and exact weights without quota activation."""

import copy
import hashlib
import unittest
from decimal import Decimal

from tools.bite_research.uk_carp_cohort import canonicalize, rule_scope

RULES = "<p>29. Only Leather, Common, Mirror and Ghost Carp over 5 lbs in weight will count in the competition. No Koi.</p><p>30. Another rule.</p>"
PROFILE = {
    "scientific_name": "Cyprinus carpio",
    "group": "mixed_feeders",
    "status": "reviewed_typical_profile",
    "scope": "Typical plants,detritus andbenthicorganisms; study-specific diet may differ.",
    "source": "https://example.invalid/reviewed-profile",
}


def h(value):
    return hashlib.sha256(value.encode()).hexdigest()


def row(label="one", *, kind="pair", pounds=10, ounces=8, full=True, direct=True):
    value = {
        "source_id": "uk_carp_promotions_pilot",
        "source_outcome_sha256": h(label),
        "source_event_id": label,
        "source_binding": {
            "source_url": "https://example.invalid/" + label,
            "source_asset_sha256": h("raw" + label),
            "locator": "published_results_rank=1",
        },
        "source_conflicts": [],
        "outcome": {
            "kind": "published_eligible_weight_score",
            "source_pounds": pounds,
            "source_ounces": ounces,
            "mass_kg": 9999.9,
        },
        "exposure_protocol": {
            "source_calendar_dates": ["2026-10-23", "2026-10-25"],
            "event_specific_format_declaration": direct,
            "actual_elapsed_seconds": None,
            "net_active_rod_seconds": None,
        },
    }
    if kind == "pair":
        value.update(
            reported_pair_cluster_id=h("pair" + label),
            usable_in_complete_published_roster_event_model=full,
        )
    else:
        value.update(
            reported_actor_cluster_id=h("single" + label),
            actor_scope="source_declared_single_angler"
            if kind == "single"
            else "ambiguous_pair_like_label_in_singles_event",
            published_roster_scope="published_rank_sequence_including_zero_scores"
            if full
            else "positive_only_leading_scores_roster_unresolved",
        )
    return value


class UKCarpCohortTests(unittest.TestCase):
    def test_three_actor_grains_and_E1_never_split_members_or_hours(self):
        rows, audit = canonicalize(
            [row(), row("two", kind="single"), row("three", kind="ambiguous", pounds=0, ounces=0)],
            rule_scope(RULES),
            PROFILE,
        )
        self.assertEqual(len(rows), 3)
        self.assertEqual(
            [r["actor_grain"] for r in rows],
            ["pair_event", "single_angler_event", "ambiguous_source_actor_event"],
        )
        self.assertTrue(all(r["exposure"]["E"] == 1 for r in rows))
        self.assertTrue(all(r["exposure"]["actual_elapsed_seconds"] is None for r in rows))
        self.assertFalse(rows[2]["research_masks"]["unambiguous_actor_event"])
        self.assertEqual(audit["quota_added"], 0)

    def test_exact_original_units_override_rounded_or_wrong_analysis_float(self):
        rows, _ = canonicalize([row()], rule_scope(RULES), PROFILE)
        response = rows[0]["response"]
        self.assertEqual(Decimal(response["mass_kg_exact_decimal"]), Decimal("4.762719885000"))
        self.assertEqual(response["source_ounces"], 8)
        self.assertIsNone(response["fish_count"])
        self.assertIsNone(response["retained_count"])

    def test_direct_format_and_nominal_format_are_separate(self):
        rows, a = canonicalize(
            [row(direct=False), row("two", kind="single")], rule_scope(RULES), PROFILE
        )
        self.assertEqual(a["direct_declared48h_unambiguous_rows"], 1)
        self.assertEqual(a["general_nominal48h_unambiguous_rows"], 1)
        self.assertFalse(rows[0]["research_masks"]["actual_hour_rate_supported"])

    def test_partial_roster_keeps_outcome_without_full_roster_mask_or_missing_zeros(self):
        rows, a = canonicalize([row(full=False)], rule_scope(RULES), PROFILE)
        self.assertEqual(len(rows), 1)
        self.assertTrue(rows[0]["research_masks"]["completed_reported_event_format_weight"])
        self.assertFalse(rows[0]["research_masks"]["complete_published_unambiguous_roster_view"])
        self.assertEqual(a["partial_leading_score_rows"], 1)

    def test_zero_score_and_1lb_threshold_conflict_stay_separate(self):
        rows, a = canonicalize(
            [row(pounds=0, ounces=0), row("two", pounds=1, ounces=0)], rule_scope(RULES), PROFILE
        )
        self.assertTrue(rows[0]["response"]["explicit_zero_eligible_score"])
        self.assertEqual(a["current_threshold_conflict_rows"], 1)
        self.assertEqual(rows[1]["response"]["source_pounds"], 1)
        self.assertEqual(
            rows[1]["target_scope"]["typical_feeding_group_candidate"], "mixed_feeders"
        )
        self.assertFalse(
            rows[1]["target_scope"]["individual_genetic_or_stomach_measurement_required"]
        )

    def test_UK_rules_are_not_BCAC_and_absent_names_are_not_fake_explicit_exclusions(self):
        scope = rule_scope(RULES)
        self.assertEqual(scope["explicit_source_exclusions"], ["Koi"])
        self.assertIn("F1 carp", scope["outside_closed_allowed_list_not_explicit_negative_phrases"])
        self.assertIn(
            "Grass carp", scope["outside_closed_allowed_list_not_explicit_negative_phrases"]
        )
        with self.assertRaises(ValueError):
            rule_scope(RULES.replace("Ghost Carp", "Ghost Carp, Grass Carp and F1"))

    def test_duplicate_original_outcome_or_same_event_actor_fails(self):
        original = row()
        with self.assertRaises(ValueError):
            canonicalize([original, copy.deepcopy(original)], rule_scope(RULES), PROFILE)
        duplicate = copy.deepcopy(original)
        duplicate["source_outcome_sha256"] = h("differentid")
        with self.assertRaises(ValueError):
            canonicalize([original, duplicate], rule_scope(RULES), PROFILE)

    def test_reused_URL_in_a_different_calendar_event_is_not_silently_collapsed(self):
        first = row()
        second = copy.deepcopy(first)
        second["source_outcome_sha256"] = h("secondyear")
        second["exposure_protocol"]["source_calendar_dates"] = ["2025-10-23", "2025-10-25"]
        _, audit = canonicalize([first, second], rule_scope(RULES), PROFILE)
        self.assertEqual(audit["event_clusters"], 2)

    def test_canonicalization_does_not_mutate_source_or_share_per_row_rule_dict(self):
        source = [row(), row("two")]
        before = copy.deepcopy(source)
        scope = rule_scope(RULES)
        rows, _ = canonicalize(source, scope, PROFILE)
        self.assertEqual(source, before)
        rows[0]["target_scope"]["competition_eligibility"]["allowed_source_labels"].append(
            "invented"
        )
        self.assertNotIn(
            "invented", rows[1]["target_scope"]["competition_eligibility"]["allowed_source_labels"]
        )
        self.assertNotIn("invented", scope["allowed_source_labels"])

    def test_unverified_measured_time_or_bad_original_units_fail(self):
        for changes in ({"actual_elapsed_seconds": 172800}, {"net_active_rod_seconds": 1}):
            record = row()
            record["exposure_protocol"].update(changes)
            with self.assertRaises(ValueError):
                canonicalize([record], rule_scope(RULES), PROFILE)
        record = row(ounces=16)
        with self.assertRaises(ValueError):
            canonicalize([record], rule_scope(RULES), PROFILE)


if __name__ == "__main__":
    unittest.main()

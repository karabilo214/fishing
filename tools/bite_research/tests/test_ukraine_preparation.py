"""Preparation keeps report evidence usable without manufacturing targets or trips."""

import copy
import json
import unittest

from tools.bite_research.ukraine_preparation import REVIEW, aliases, prepare


def report(label=None, taxon="плотва", count=2, review_id="synthetic"):
    binding = json.loads(REVIEW.read_text())["conditional_window_reviews"].get(review_id, {})
    return {
        "source_id": "test",
        "unit_key": review_id,
        "local_date": None,
        "waterbody_key": "UA:unresolved:test",
        "context": {
            "source_post_key": binding.get("source_post_sha256", review_id),
            "review_id": review_id,
            "source_primary_target_labels": [label] if label else [],
            "source_body_sha256": binding.get("source_body_sha256", "a" * 64),
            "source_url": "https://example.org/report",
            "ordinal": 1,
            "catch_scope": "author",
            "reported_window_seconds": 19800,
        },
        "outcomes": {
            "reported_catches": {
                "entries": [{"source_taxon": taxon, "reported_count": count}],
                "reported_total_count": None,
            }
        },
    }


class PreparationTests(unittest.TestCase):
    def test_catch_bait_stomach_not_target(self):
        source = report()
        source["context"].update(source_bait_labels=["плотва"], stomach_content_taxa=["щука"])
        before = copy.deepcopy(source)
        rows, audit = prepare([source])
        self.assertEqual(source, before)
        self.assertFalse(rows[0]["use_masks"]["explicit_target_taxonomy"])
        self.assertTrue(rows[0]["use_masks"]["reported_catch_taxonomy"])
        self.assertEqual(audit["groups"]["mixed_feeders"]["explicit_target_reports"], 0)

    def test_generic_targets_are_not_species(self):
        for label in ("хищник", "белая рыба", "карась", "сеня", "верховодка", "трофей"):
            with self.subTest(label=label):
                rows, _ = prepare([report(label)])
                self.assertEqual(rows[0]["explicit_targets"], [])
                self.assertTrue(rows[0]["unresolved_explicit_targets"])

    def test_missing_date_does_not_block_reviewed_partial_pair(self):
        rows, _ = prepare([report("плотва", review_id="batch2-october-155")])
        row = rows[0]
        self.assertTrue(row["use_masks"]["conditional_target_count_window_association"])
        self.assertFalse(row["use_masks"]["dated_fishing_description"])
        self.assertAlmostEqual(
            row["reported_target_count_per_clock_hour"][0]["count_per_reported_clock_hour"], 2 / 5.5
        )
        self.assertFalse(row["use_masks"]["normalized_person_hour_cpue"])

    def test_window_review_binding_rejects_party_or_changed_goal(self):
        source = report("щука", review_id="batch2-october-155")
        with self.assertRaises(ValueError):
            prepare([source])
        source = report("плотва", review_id="batch2-october-155")
        source["context"]["catch_scope"] = "party"
        with self.assertRaises(ValueError):
            prepare([source])

    def test_partial_zero_fate_and_whole_count_remain_separate(self):
        source = report("плотва")
        source["outcomes"].update(
            reported_partial_stage_count=0,
            reported_bite_count=0,
            retained_total_count=1,
            released_total_count=1,
        )
        source["outcomes"]["reported_catches"]["entries"][0].update(
            retained_count=1, released_count=1
        )
        rows, _ = prepare([source])
        masks = rows[0]["use_masks"]
        self.assertTrue(masks["partial_stage_zero_description"])
        self.assertTrue(masks["reported_bite_zero_description"])
        self.assertTrue(masks["reported_fate_description"])
        self.assertFalse(masks["whole_report_explicit_zero"])
        self.assertFalse(masks["whole_report_count_description"])

    def test_conditional_diets_and_duplicate_alias_reports(self):
        source = report("окунь", taxon="окунь")
        source["context"]["source_primary_target_labels"] *= 2
        rows, audit = prepare([source])
        self.assertEqual(len(rows[0]["explicit_targets"]), 1)
        self.assertEqual(rows[0]["explicit_targets"][0]["profile_status"], "conditional")
        self.assertEqual(audit["groups"]["piscivores"]["explicit_target_reports"], 1)
        self.assertEqual(audit["groups"]["piscivores"]["independent_quota_added"], 0)
        with self.assertRaises(ValueError):
            prepare([source, source])

    def test_review_validation(self):
        review = json.loads(REVIEW.read_text())
        review["profiles"]["Esox lucius"]["labels"].append("плотва")
        with self.assertRaises(ValueError):
            aliases(review)

    def test_multiday_mass_and_fate_scopes_preserved_without_trip_expansion(self):
        source = report("карп", taxon="карась", count=None)
        source["context"].update(
            reported_session_segments=[{"reported_count": 3}, {"reported_count": 4}],
            reported_mass_kg=1.2,
            mass_scope="retained_only",
            mass_precision="exact_reported",
        )
        rows, audit = prepare([source])
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["source_facts"]["context"]["mass_scope"], "retained_only")
        self.assertIsNone(rows[0]["classified_catch_observations"][0]["profile"])
        self.assertFalse(rows[0]["use_masks"]["reported_target_point_count"])
        self.assertEqual(audit["masks"]["independent_session_quota"], 0)

    def test_empty_inventory_view(self):
        rows, audit = prepare([])
        self.assertEqual(rows, [])
        self.assertEqual(audit["reports"], 0)
        self.assertEqual(audit["masks"], {})

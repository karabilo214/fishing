"""Synthetic readiness evidence tests; no private corpus fixtures required."""

import copy
import unittest

from tools.bite_research.japan_session_readiness import aggregate, evidence_masks


class ReadinessTest(unittest.TestCase):
    def row(self, **extra):
        return {
            "report_id": "a",
            "source_id": "fixture",
            "source_asset_sha256": "sha",
            "catch_scope": "individual",
            "group_candidate": "planktivores",
            "individual_reported_count": 0,
            "table_target_count": 0,
            "reported_window_seconds": 3600,
            "individual_quantity_window_review_supported": True,
            "individual_bounded_interval_result_review_supported": True,
            **extra,
        }

    def metadata(self, key="a", **extra):
        return {
            "report_id": key,
            "source_asset_sha256": "sha",
            "local_date": "2020-01-01",
            "author_hash": "anonymous",
            "source_location_label": "Synthetic lake",
            "source_time_label": "10:00-11:00",
            **extra,
        }

    def test_zero_and_missing_covariates_preserve_elapsed_rate_mask(self):
        masks = evidence_masks(self.row())
        self.assertTrue(masks["explicit_personal_zero"])
        self.assertTrue(masks["reported_count_rate_research_mask_endpoint_review_required"])
        self.assertNotIn("oxygen", masks)

    def test_missing_is_not_zero(self):
        masks = evidence_masks(self.row(individual_reported_count=None, table_target_count=None))
        self.assertFalse(masks["explicit_personal_zero"])
        self.assertFalse(masks["reported_count_rate_research_mask_endpoint_review_required"])

    def test_actor_window_mismatch_keeps_count_but_blocks_rate(self):
        masks = evidence_masks(self.row(window_alignment="participant_start_mismatch"))
        self.assertTrue(masks["reviewed_personal_quantity_present_including_conflicts"])
        self.assertFalse(masks["reported_count_rate_research_mask_endpoint_review_required"])

    def test_inventory_and_score_not_capture_rate(self):
        for extra in (
            {"outcome_measurement_kind": "ending_livewell_inventory_excluding_decoys"},
            {"decoy_inclusive_personal_score": 2},
        ):
            self.assertFalse(
                evidence_masks(self.row(**extra))[
                    "reported_count_rate_research_mask_endpoint_review_required"
                ]
            )
        self.assertTrue(
            evidence_masks(
                self.row(decoy_inclusive_personal_score=2, reported_natural_capture_count=0)
            )["reported_count_rate_research_mask_endpoint_review_required"]
        )

    def test_approximate_weight_party_and_stage_distinct(self):
        masks = evidence_masks(
            self.row(
                individual_reported_count=None,
                approximate_party_total=50,
                personal_reported_weight_kg=21,
                partial_zero_count=0,
            )
        )
        self.assertTrue(masks["reviewed_party_approximate_point"])
        self.assertTrue(masks["reviewed_personal_weight_kg"])
        self.assertTrue(masks["reviewed_stage_or_partial_outcome"])
        self.assertFalse(masks["reviewed_party_exact_quantity"])

    def test_source_dedup_and_peer_context_not_independence(self):
        source = self.metadata()
        peer = self.metadata("b")
        records, audit = aggregate([self.row()], {"a": source}, [source, peer])
        self.assertEqual(["b"], records[0]["same_author_location_day_clock_duplicate_candidates"])
        self.assertEqual(0, audit["automatic_quota_increase"])
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            aggregate([self.row(), copy.deepcopy(self.row())], {"a": source}, [source])

    def test_changed_sha_and_date_rejected(self):
        for changed in ({"source_asset_sha256": "changed"}, {"local_date": "2021-01-01"}):
            with self.assertRaises(ValueError):
                aggregate([self.row(**changed)], {"a": self.metadata()}, [])

    def test_unmapped_stays_unmapped_and_old_features_unknown(self):
        records, audit = aggregate([self.row(group_candidate=None)], {"a": self.metadata()}, [])
        self.assertTrue(records[0]["unknown_covariate_masks_not_normalized_in_older_reviews"])
        self.assertEqual(1, audit["groups"]["unmapped"]["explicit_personal_zero"])
        self.assertIsNone(records[0]["group_candidate"])


if __name__ == "__main__":
    unittest.main()

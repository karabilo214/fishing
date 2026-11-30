"""Synthetic evidence-mask regressions preserve valid partial observations."""

import copy
import unittest

from tools.bite_research.japan_partial_session_qualification import verdict


class QualificationTest(unittest.TestCase):
    def row(self):
        return {
            "source_key": "fixture:a",
            "report_id": "a",
            "source_asset_sha256": "sha",
            "local_date": "2020-01-01",
            "group_candidate": "planktivores",
            "exposure": {
                "reported_elapsed_seconds": 3600,
                "protocol": "reported_elapsed_not_net_active_rod_time",
                "actor_alignment_blocked": False,
                "net_active_rod_seconds": None,
            },
            "responses": [
                {
                    "response_kind": "source_reported_count",
                    "actor_scope": "individual",
                    "unit": "fish",
                    "precision": "exact_reported_point",
                    "count_basis": "source_reported_count",
                    "value": 0,
                    "phase": "explicit_ending",
                }
            ],
            "view_response_indices": {"personal_count_clock": [0]},
            "view_masks": {
                "personal_count_clock": True,
                "personal_closed_count_clock": True,
                "personal_bounded_count_clock": False,
                "personal_weight": False,
            },
            "nullable_feature_presence": {
                "oxygen_quantified": None,
                "vegetation_quantified": None,
                "numeric_bottom_depth_reported": None,
            },
            "primary_profile_applicability": None,
            "split_cluster_key": "fixture",
            "checked_peer_links": [],
        }

    def test_unknown_net_time_diet_oxygen_depth_do_not_block(self):
        rows, audit = verdict([self.row()])
        self.assertTrue(
            rows[0]["research_masks"]["personal_ended_or_bounded_capture_count_reported_elapsed"]
        )
        self.assertFalse(audit["core_quota_changed"])

    def test_personal_zero_and_bounded_interval_are_usable(self):
        row = self.row()
        row["view_masks"].update(
            personal_closed_count_clock=False, personal_bounded_count_clock=True
        )
        row["responses"][0]["phase"] = "bounded_interval_result"
        rows, _ = verdict([row])
        self.assertTrue(
            rows[0]["research_masks"]["personal_bounded_capture_count_reported_elapsed"]
        )

    def test_window_only_retained_without_trip_closure_claim(self):
        row = self.row()
        row["view_masks"]["personal_closed_count_clock"] = False
        rows, _ = verdict([row])
        self.assertTrue(
            rows[0]["research_masks"]["personal_quantity_reported_window_without_explicit_closure"]
        )
        self.assertFalse(
            rows[0]["research_masks"]["personal_ended_or_bounded_capture_count_reported_elapsed"]
        )

    def test_inventory_tally_score_and_weight_not_capture_counts(self):
        for kind in ["inventory", "tally", "decoy_inclusive", "weight"]:
            row = self.row()
            row["responses"][0]["response_kind"] = kind
            rows, _ = verdict([row])
            self.assertFalse(
                rows[0]["research_masks"][
                    "personal_ended_or_bounded_capture_count_reported_elapsed"
                ]
            )
        rows, _ = verdict([self.row()])
        self.assertEqual("source_reported_count", rows[0]["response_kind"])

    def test_bad_actor_or_conflicting_quantity_not_promoted(self):
        for field, value in [
            ("actor_scope", "party"),
            ("precision", "approximate_point"),
            ("count_basis", "conflicting_personal_claim"),
        ]:
            row = self.row()
            row["responses"][0][field] = value
            rows, _ = verdict([row])
            self.assertFalse(
                rows[0]["research_masks"][
                    "personal_ended_or_bounded_capture_count_reported_elapsed"
                ]
            )
        row = self.row()
        row["exposure"]["actor_alignment_blocked"] = True
        rows, _ = verdict([row])
        self.assertFalse(
            rows[0]["research_masks"]["personal_ended_or_bounded_capture_count_reported_elapsed"]
        )

    def test_multiple_capture_measurements_not_pooled_or_multiplied(self):
        row = self.row()
        row["responses"].append(copy.deepcopy(row["responses"][0]))
        row["view_response_indices"]["personal_count_clock"] = [0, 1]
        rows, audit = verdict([row])
        self.assertTrue(rows[0]["research_masks"]["multiple_capture_numerators_not_pooled"])
        self.assertEqual(1, audit["source_reports_reviewed"])
        with self.assertRaises(ValueError):
            verdict([self.row(), self.row()])

    def test_unknown_invalid_quantity_or_infinite_elapsed_not_qualified(self):
        for value in [None, -1, True]:
            row = self.row()
            row["responses"][0]["value"] = value
            rows, _ = verdict([row])
            self.assertFalse(
                rows[0]["research_masks"][
                    "personal_ended_or_bounded_capture_count_reported_elapsed"
                ]
            )
        row = self.row()
        row["exposure"]["reported_elapsed_seconds"] = float("inf")
        rows, _ = verdict([row])
        self.assertFalse(
            rows[0]["research_masks"]["personal_ended_or_bounded_capture_count_reported_elapsed"]
        )

    def test_stage_does_not_become_whole_just_from_stale_mask(self):
        row = self.row()
        row["responses"][0]["phase"] = "mid_session_number_only"
        rows, _ = verdict([row])
        self.assertFalse(
            rows[0]["research_masks"]["personal_ended_or_bounded_capture_count_reported_elapsed"]
        )
        self.assertFalse(
            rows[0]["research_masks"]["personal_quantity_reported_window_without_explicit_closure"]
        )
        row = self.row()
        row["responses"][0]["response_kind"] = "inventory"
        rows, _ = verdict([row])
        self.assertTrue(
            rows[0]["research_masks"]["closed_inventory_reported_elapsed_separate_endpoint"]
        )


if __name__ == "__main__":
    unittest.main()

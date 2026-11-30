"""Root-approved E1 weight-event readiness never implies actual-hour or natural-zero readiness."""

import copy
import unittest

from tools.bite_research.tests.test_uk_carp_bridge import canonical, factory
from tools.bite_research.tests.test_uk_carp_cohort import row
from tools.bite_research.uk_carp_bridge import bridge_rows
from tools.bite_research.uk_carp_weight_event_qualification import PROTOCOL, apply


def bridge(*source):
    return bridge_rows(canonical(*source), factory)[0]


def completions(rows):
    return {
        r["context"]["validation_group_event_hash"]: {
            "source_url": r["context"]["source_url"],
            "source_asset_sha256": r["context"]["source_asset_sha256"],
            "source_calendar_dates": r["context"]["source_calendar_dates"],
        }
        for r in rows
    }


def overlay(rows, **changes):
    return apply(
        rows,
        history_sha256="a" * 64,
        completed_event_bindings=changes.get("completed_event_bindings", completions(rows)),
    )


class UKCarpWeightQualificationTests(unittest.TestCase):
    def test_positive_individual_and_pair_are_ready_in_this_exact_protocol(self):
        original = bridge(row(), row("two", kind="single"))
        before = copy.deepcopy(original)
        result, audit = overlay(original)
        self.assertTrue(all(r["rate_ready"] for r in result))
        self.assertEqual([r["kind"] for r in result], ["competition_team", "angling_session"])
        self.assertTrue(result[0]["context"]["verified_party_event_session"])
        self.assertTrue(result[1]["context"]["verified_individual_event_session"])
        self.assertTrue(result[0]["context"]["party_session_cluster_hash"])
        self.assertTrue(result[1]["context"]["individual_event_session_cluster_hash"])
        self.assertTrue(all(r["context"]["qualification_protocol"] == PROTOCOL for r in result))
        self.assertEqual(original, before)
        self.assertFalse(any(r["rate_ready"] for r in original))
        self.assertEqual(audit["quota_added_by_this_sidecar"], 0)

    def test_zero_scores_stay_not_ready_and_do_not_become_natural_zero_sessions(self):
        original = bridge(row(pounds=0, ounces=0), row("two", kind="single", pounds=0, ounces=0))
        result, audit = overlay(original)
        self.assertFalse(any(r["rate_ready"] for r in result))
        self.assertTrue(
            all(r["context"]["verified_event_session_cluster_hash"] is None for r in result)
        )
        self.assertEqual(audit["zero_score_entries_attendance_unknown"], 2)
        self.assertEqual(audit["natural_zero_sessions_created"], 0)

    def test_ambiguous_positive_actor_is_retained_but_not_a_session(self):
        result, audit = overlay(bridge(row(kind="ambiguous")))
        self.assertEqual(len(result), 1)
        self.assertEqual(result[0]["kind"], "competition_entry")
        self.assertFalse(result[0]["rate_ready"])
        self.assertTrue(
            result[0]["context"]["weight_event_qualification"]["source_completed_event_supported"]
        )
        self.assertEqual(audit["ambiguous_actor_records_not_ready"], 1)

    def test_threshold_conflicting_positive_scores_keep_broad_and_separate_unconflicted_masks(self):
        result, audit = overlay(
            bridge(row(pounds=1, ounces=0), row("two", kind="single", pounds=1, ounces=0))
        )
        self.assertTrue(all(r["rate_ready"] for r in result))
        self.assertEqual(audit["ready_current_threshold_unconflicted_mask"], 0)
        self.assertEqual(audit["ready_threshold_conflicts_preserved"], 2)
        self.assertTrue(
            all(r["outcomes"]["eligible_competition_weight"]["source_pounds"] == 1 for r in result)
        )

    def test_positive_only_publication_does_not_veto_valid_positive_event(self):
        result, audit = overlay(bridge(row(full=False, direct=False)))
        self.assertTrue(result[0]["rate_ready"])
        self.assertTrue(
            result[0]["context"]["weight_event_qualification"][
                "positive_only_publication_selection_mask"
            ]
        )
        self.assertEqual(audit["positive_only_publication_ready_rows_retained"], 1)
        self.assertEqual(result[0]["effort"], 1)
        self.assertEqual(result[0]["effort_unit"], "source_reported_pair_event")
        self.assertIsNone(result[0]["context"]["nominal_time_context"]["actual_elapsed_seconds"])
        self.assertIsNone(result[0]["outcomes"]["eligible_competition_weight"]["count"])

    def test_source_binding_closure_target_and_kind_effort_alignment_are_required(self):
        source = bridge(row())
        result, _ = overlay(source, completed_event_bindings={})
        self.assertFalse(result[0]["rate_ready"])
        for change in ["binding", "kind", "effort", "target"]:
            rows = copy.deepcopy(source)
            if change == "binding":
                rows[0]["context"]["source_locator"] = ""
            elif change == "kind":
                rows[0]["kind"] = "angling_session"
            elif change == "effort":
                rows[0]["effort"] = 172800
            else:
                rows[0]["context"]["target_scope"]["profile_status"] = "unreviewed"
            with self.subTest(change=change):
                result, _ = overlay(rows)
                self.assertFalse(result[0]["rate_ready"])
                self.assertEqual(len(result), 1)

    def test_same_actor_different_events_get_distinct_session_clusters_and_shared_holdout_component(
        self,
    ):
        first = row()
        second = row("two")
        second["reported_pair_cluster_id"] = first["reported_pair_cluster_id"]
        second["exposure_protocol"]["source_calendar_dates"] = ["2025-08-15", "2025-08-17"]
        result, audit = overlay(bridge(first, second))
        self.assertNotEqual(
            result[0]["context"]["party_session_cluster_hash"],
            result[1]["context"]["party_session_cluster_hash"],
        )
        self.assertEqual(
            result[0]["context"]["validation_event_actor_component_hash"],
            result[1]["context"]["validation_event_actor_component_hash"],
        )
        self.assertEqual(audit["verified_event_actor_session_clusters"], 2)
        self.assertEqual(audit["event_actor_graph_components"], 1)
        self.assertFalse(result[0]["context"]["ecological_independence_established"])

    def test_duplicate_alias_or_corrupted_exact_mass_is_rejected(self):
        rows = bridge(row())
        with self.assertRaises(ValueError):
            overlay(rows + copy.deepcopy(rows))
        duplicate = copy.deepcopy(rows[0])
        duplicate["unit_key"] = "different_alias"
        with self.assertRaises(ValueError):
            overlay(rows + [duplicate])
        rows[0]["outcomes"]["eligible_competition_weight"]["mass_kg_exact_decimal"] = "999.0"
        with self.assertRaises(ValueError):
            overlay(rows)


if __name__ == "__main__":
    unittest.main()

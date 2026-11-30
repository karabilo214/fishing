"""Proposed party-session evidence is separate from quota activation and natural zeros."""

import copy
import unittest

from tools.bite_research.tests.test_uk_carp_cohort import PROFILE, RULES, row
from tools.bite_research.uk_carp_cohort import canonicalize, rule_scope
from tools.bite_research.uk_carp_pair_admissibility import evaluate, verify_primary_protocol


def canonical(*rows):
    return canonicalize(list(rows), rule_scope(RULES), PROFILE)[0]


class UKCarpPairAdmissibilityTests(unittest.TestCase):
    def test_positive_pair_event_is_fished_evidence_without_measured_rodhours(self):
        source = canonical(row())
        before = copy.deepcopy(source)
        decisions, audit = evaluate(source)
        self.assertTrue(decisions[0]["source_positive_weight_evidences_fished_party_event"])
        self.assertTrue(decisions[0]["proposed_sourceconditional_mixed_party_session_candidate"])
        self.assertFalse(decisions[0]["measured_rodhours_required_for_E1_party_event"])
        self.assertEqual(audit["quota_added"], 0)
        self.assertFalse(audit["factory_rate_ready_or_mainmerge_changed"])
        self.assertEqual(source, before)

    def test_positive_only_partial_roster_is_valid_selected_positive_stratum(self):
        decisions, audit = evaluate(canonical(row(full=False, direct=False)))
        self.assertTrue(decisions[0]["proposed_sourceconditional_mixed_party_session_candidate"])
        self.assertTrue(decisions[0]["positive_only_publication_selection"])
        self.assertFalse(decisions[0]["unconditional_trip_probability_from_positive_only_frame"])
        self.assertEqual(audit["positive_only_selected_party_candidates_retained"], 1)
        self.assertEqual(len(decisions), 1)

    def test_zero_score_unknown_attendance_not_natural_zero_or_fished_evidence(self):
        decisions, audit = evaluate(canonical(row(pounds=0, ounces=0)))
        self.assertTrue(decisions[0]["source_zero_eligible_score_valid"])
        self.assertFalse(decisions[0]["source_positive_weight_evidences_fished_party_event"])
        self.assertFalse(decisions[0]["natural_zero_catch_or_bites_supported"])
        self.assertEqual(audit["zero_score_entries_attendance_unknown_not_natural_zeros"], 1)
        self.assertEqual(audit["proposed_sourceconditional_mixed_party_session_candidates"], 0)

    def test_1lb_conflict_is_retained_in_broad_proposal_and_separate_stricter_mask(self):
        decisions, audit = evaluate(canonical(row(pounds=1, ounces=0)))
        self.assertTrue(decisions[0]["proposed_sourceconditional_mixed_party_session_candidate"])
        self.assertFalse(
            decisions[0]["proposed_current_threshold_unconflicted_positive_party_mask"]
        )
        self.assertEqual(audit["source_positive_threshold_conflicts_retained"], 1)
        self.assertEqual(audit["quota_added"], 0)

    def test_closed_event_and_source_binding_are_real_requirements_not_calendar_alone(self):
        rows = canonical(row())
        rows[0]["closure"]["source_completed_event_supported"] = False
        decisions, _ = evaluate(rows)
        self.assertFalse(decisions[0]["proposed_sourceconditional_mixed_party_session_candidate"])
        rows = canonical(row())
        rows[0]["source_binding"]["locator"] = ""
        decisions, _ = evaluate(rows)
        self.assertFalse(decisions[0]["proposed_sourceconditional_mixed_party_session_candidate"])

    def test_same_pair_on_two_events_is_two_party_outings_but_one_split_component(self):
        first = row()
        second = row("two")
        second["reported_pair_cluster_id"] = first["reported_pair_cluster_id"]
        second["exposure_protocol"]["source_calendar_dates"] = ["2025-08-15", "2025-08-17"]
        decisions, audit = evaluate(canonical(first, second, row("single", kind="single")))
        self.assertEqual(len(decisions), 2)
        self.assertEqual(audit["candidate_party_event_clusters"], 2)
        self.assertEqual(audit["reported_pair_actor_hashes_not_person_count"], 1)
        self.assertEqual(audit["event_actor_graph_components_for_conservative_splitting"], 1)
        self.assertEqual(audit["event_clusters_not_independent_sessions"], 2)

    def test_denominator_is_neither_members_nor_actual_seconds(self):
        for value in [2, 172800]:
            rows = canonical(row())
            rows[0]["exposure"]["E"] = value
            with self.assertRaises(ValueError):
                evaluate(rows)

    def test_corrected_protocol_locators_42_43_are_checked(self):
        protocol = (
            "<p>4. 48 hours nominal qualifier format.</p><p>5. Next.</p><p>27. The pair/angler total weight decides score.</p><p>28. Next.</p>"
            + RULES
            + "<p>42. Horn marks the end.</p><p>43. Final horn already-hooked landing grace10 minutes.</p><p>44. Next.</p>"
        )
        result = verify_primary_protocol(protocol)
        self.assertEqual(result["locators"]["finish_signal"], "rule42")
        self.assertEqual(
            result["locators"]["already_hooked_landing_grace_not_extra_exposure"], "rule43"
        )
        with self.assertRaises(ValueError):
            verify_primary_protocol(protocol.replace("42. Horn", "39. Horn"))


if __name__ == "__main__":
    unittest.main()

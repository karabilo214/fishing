"""Regressions for contradictory flags, positive-only catches and uncertain effort units."""

import json
import unittest

from tools.bite_research.cefas_preparation import prepare


def interview(**changes):
    return {
        "fldInterviewID": "PRIVATE-ID",
        "fldInterviewStatus": "Completed",
        "fldFishingMethod": "1",
        "fldHoursFished": "2",
        "fldHoursStillToFish": "3",
        "fldNumberOfAnglers": "1",
        "fldObservedCatch": "0",
        "fldUnObservedCatch": "0",
        "fldPostcode": "PRIVATE-POSTCODE",
        **changes,
    }


def catch(**changes):
    return {
        "fldInterviewID": "PRIVATE-ID",
        "fldOriginalCatchID": "C1",
        "fldNumberOfFish": "2",
        **changes,
    }


class PreparationTests(unittest.TestCase):
    def test_absent_rows_and_false_flags_are_candidate_not_verified_zero(self):
        rows, audit = prepare([interview()], [])
        self.assertTrue(rows[0]["masks"]["explicit_singleton_zero_candidate_unverified"])
        self.assertEqual(audit["verified_zero_sessions"], 0)
        self.assertEqual(audit["quota_added"], 0)

    def test_catch_claim_without_rows_is_not_zero_candidate(self):
        rows, _ = prepare([interview(fldObservedCatch="1")], [])
        self.assertTrue(rows[0]["masks"]["catch_flag_without_rows"])
        self.assertFalse(rows[0]["masks"]["zero_candidate_unverified"])

    def test_positive_rows_override_false_flags_without_becoming_ready(self):
        rows, audit = prepare([interview()], [catch()])
        self.assertTrue(rows[0]["masks"]["positive_rows_both_flags_false"])
        self.assertTrue(rows[0]["masks"]["positive_elapsed_catch_candidate"])
        self.assertEqual(audit["verified_individual_rate_sessions"], 0)

    def test_incomplete_trip_preserves_elapsed_positive_candidate(self):
        rows, _ = prepare([interview()], [catch()])
        self.assertTrue(rows[0]["masks"]["remaining_hours_positive_recorded"])
        self.assertTrue(rows[0]["masks"]["positive_elapsed_catch_candidate"])

    def test_expected_hours_never_repair_missing_elapsed_hours(self):
        rows, _ = prepare([interview(fldHoursFished="NULL")], [catch()])
        self.assertFalse(rows[0]["masks"]["positive_elapsed_catch_candidate"])

    def test_zero_number_of_anglers_never_means_singleton(self):
        rows, _ = prepare([interview(fldNumberOfAnglers="0")], [catch()])
        self.assertFalse(rows[0]["masks"]["source_number_of_anglers_equals_one"])

    def test_repeated_conflicting_key_excludes_positive_rate_candidate(self):
        rows, _ = prepare([interview()], [catch(), catch(fldNumberOfFish="3")])
        self.assertTrue(rows[0]["masks"]["repeated_catch_key"])
        self.assertFalse(rows[0]["masks"]["positive_elapsed_catch_candidate"])

    def test_refusal_is_not_zero_or_elapsed_candidate(self):
        rows, _ = prepare([interview(fldInterviewStatus="Refused")], [])
        self.assertFalse(rows[0]["masks"]["zero_candidate_unverified"])

    def test_no_source_identity_or_personal_fields_escape(self):
        rows, _ = prepare([interview()], [catch()])
        value = json.dumps(rows)
        self.assertNotIn("PRIVATE", value)
        self.assertEqual(set(rows[0]), {"unit_key", "masks"})

    def test_orphan_and_duplicate_interviews_rejected(self):
        with self.assertRaises(ValueError):
            prepare([interview(), interview()], [])
        with self.assertRaises(ValueError):
            prepare([], [catch()])


if __name__ == "__main__":
    unittest.main()

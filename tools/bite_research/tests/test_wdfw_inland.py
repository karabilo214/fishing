"""Party effort, provider-frame zeros, missing values and repeated interviews stay distinct."""

import unittest

from tools.bite_research.corpus_merge import unit
from tools.bite_research.wdfw_inland import units


def interview(**values):
    return {
        "interview_id": "i1",
        "creel_event_id": "event1",
        "event_date": "2024-04-15",
        "water_body": "Example Lake",
        "angler_count": "2",
        "trip_status": "Complete",
        "fishing_start_time": "08:00:00",
        "fishing_end_time": "10:00:00",
        "interview_time": "10:20:00",
        "target_species": "Trout",
        **values,
    }


def caught(**values):
    return {
        "catch_id": "c1",
        "interview_id": "i1",
        "event_date": "2024-04-15T00:00:00.000",
        "water_body": "Example Lake",
        "species": "Rainbow Trout",
        "fate": "Released",
        "fish_count": "3",
        **values,
    }


class WdfwTests(unittest.TestCase):
    def test_empty_complete_catch_frame_has_explicit_provider_zero(self):
        rows, audit = units([interview()], [], [], unit)
        row = rows[0]
        self.assertTrue(row["rate_ready"])
        self.assertEqual(row["effort"], 14400)
        self.assertEqual(row["outcomes"]["source-assemblage:all_reported_fish"]["count"], 0)
        self.assertEqual(audit["rate_ready_zero_catch_sessions"], 1)
        self.assertIn("zero_from_complete_catch_view_per_provider_workflow", row["flags"])
        self.assertEqual(row["target_taxa"], [])

    def test_kept_and_released_counts_not_trip_or_person_duplicates(self):
        rows, audit = units(
            [interview()], [caught(), caught(catch_id="c2", fate="Kept", fish_count="2")], [], unit
        )
        self.assertEqual(len(rows), 1)
        value = rows[0]["outcomes"]["source-label:Rainbow Trout"]
        self.assertEqual(value, {"kept": 2, "released": 3, "unknown_disposition": 0, "count": 5})
        self.assertEqual(audit["rate_ready_person_hours"], 4)

    def test_incomplete_and_previously_interviewed_are_retained_not_rate_ready(self):
        for values in ({"trip_status": "Incomplete"}, {"previously_interviewed": True}):
            rows, _ = units([interview(**values)], [caught()], [], unit)
            self.assertEqual(len(rows), 1)
            self.assertFalse(rows[0]["rate_ready"])

    def test_missing_end_time_is_not_replaced_with_interview_time(self):
        rows, _ = units([interview(fishing_end_time=None)], [], [], unit)
        self.assertIsNone(rows[0]["effort"])
        self.assertFalse(rows[0]["rate_ready"])

    def test_overnight_clock_does_not_invent_next_day(self):
        rows, _ = units(
            [interview(fishing_start_time="23:00:00", fishing_end_time="01:00:00")], [], [], unit
        )
        self.assertIsNone(rows[0]["effort"])

    def test_missing_count_is_not_zero_and_record_survives(self):
        rows, _ = units([interview()], [caught(fish_count="NA")], [], unit)
        self.assertIsNone(rows[0]["outcomes"]["source-assemblage:all_reported_fish"]["count"])
        self.assertFalse(rows[0]["rate_ready"])

    def test_context_conflict_is_visible_instead_of_reassignment(self):
        rows, _ = units([interview()], [caught(water_body="Other Lake")], [], unit)
        self.assertFalse(rows[0]["rate_ready"])
        self.assertIn("catch_interview_date_or_waterbody_conflict", rows[0]["flags"])

    def test_missing_life_stage_and_boat_status_not_imputed(self):
        rows, _ = units([interview()], [caught()], [], unit)
        self.assertIsNone(rows[0]["context"]["catch_records"][0]["life_stage"])
        self.assertIsNone(rows[0]["context"]["angler_type"])

    def test_duplicate_or_orphan_details_fail_closed(self):
        with self.assertRaisesRegex(ValueError, "Duplicate WDFW interview"):
            units([interview(), interview()], [], [], unit)
        with self.assertRaisesRegex(ValueError, "Duplicate WDFW detail"):
            units([interview()], [caught(), caught()], [], unit)
        with self.assertRaisesRegex(ValueError, "no cohort interview"):
            units([interview()], [caught(interview_id="absent")], [], unit)

    def test_unneeded_personal_fields_never_enter_normalized_records(self):
        rows, _ = units(
            [interview(zip_code="PRIVATE_ZIP", comment_txt="PRIVATE_NOTE")],
            [caught(comments="PRIVATE_CATCH")],
            [],
            unit,
        )
        self.assertNotIn("PRIVATE", str(rows))

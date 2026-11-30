import unittest

from tools.bite_research.ayu_diary_admissibility import audit_rows, classify


def sample(**updates):
    row = dict(
        unit_key="a",
        local_date="2024-05-12",
        source_ordinal=1,
        actor_scope="personal",
        source_reported_quantity=0,
        source_printed_zero=True,
        reported_clock_windows=[{"start": "09:00", "end": "12:00"}],
        context={},
    )
    row.update(updates)
    return row


class AdmissibilityTests(unittest.TestCase):
    def test_reported_zero_does_not_become_natural_zero(self):
        result = classify(sample())
        self.assertTrue(result["personal_reported_catch_elapsed"])
        self.assertFalse(result["whole_zero_confirmed"])
        self.assertIsNone(result["natural_catch_count"])

    def test_calendar_conflict_only_blocks_date_view(self):
        result = classify(sample(calendar_conflict=True))
        self.assertTrue(result["personal_reported_catch_elapsed"])
        self.assertFalse(result["day_sensitive_eligible"])

    def test_stage_and_competition_are_separate(self):
        for extra in (
            {"segments": [{}]},
            {"competition_context": True},
            {"reported_clock_windows": [{}, {}]},
        ):
            self.assertFalse(classify(sample(**extra))["personal_reported_catch_elapsed"])

    def test_nonfishing_requires_source_ordinal(self):
        self.assertFalse(
            classify(sample(local_date="2011-05-08", source_ordinal=0))["fishing_outing"]
        )
        self.assertTrue(
            classify(sample(local_date="2011-05-08", source_ordinal=1))["fishing_outing"]
        )

    def test_unknown_count_not_zero_and_explicit_duration_valid(self):
        self.assertFalse(
            classify(sample(source_reported_quantity=None))["personal_reported_catch_elapsed"]
        )
        self.assertTrue(
            classify(sample(reported_clock_windows=[], source_declared_duration_seconds=3600))[
                "personal_reported_catch_elapsed"
            ]
        )

    def test_duplicates_rejected(self):
        with self.assertRaises(ValueError):
            audit_rows([sample(), sample()])
        with self.assertRaises(ValueError):
            audit_rows([sample(), sample(unit_key="b")])

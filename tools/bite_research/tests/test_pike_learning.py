"""Effort audits retain zeros and never invent chronology or population size."""

import tempfile
import unittest
from pathlib import Path

from tools.bite_research.pike_learning import normalize_effort, read_rows, repeat_summary


def effort(date="29.04.2022", captures="0", false="0", attacks="0"):
    return {
        "Date": date,
        "Angling Block No.": "1",
        "Day": "1",
        "Angler": "1",
        "Number Casts": "50",
        "No. Captures": captures,
        "No. False Bites": false,
        "No. Bites": attacks,
        "Luretype": "spb natural",
        "Luresize": "s",
    }


class PikeLearningTests(unittest.TestCase):
    def test_exposure_only_uses_strictly_prior_dates_even_when_rows_are_unsorted(self):
        records = normalize_effort(
            [effort("02.05.2022"), effort(captures="1", attacks="1"), effort()]
        )
        self.assertEqual(records[0]["prior_dates_casts"], 100)
        self.assertEqual(records[0]["prior_dates_captures"], 1)
        self.assertEqual(records[1]["prior_dates_casts"], 0)
        self.assertEqual(records[2]["prior_dates_casts"], 0)
        self.assertEqual(records[2]["captures"], 0)
        self.assertIsNone(records[0]["effort_seconds"])

    def test_attacks_do_not_double_count_captures(self):
        record = normalize_effort([effort(captures="1", false="2", attacks="3")])[0]
        self.assertEqual(record["attacks"], 3)
        self.assertEqual(record["captures"], 1)
        with self.assertRaises(ValueError):
            normalize_effort([effort(captures="1", false="2", attacks="2")])

    def test_bad_counts_and_unknown_baits_are_rejected(self):
        for key, value in [
            ("Number Casts", "0"),
            ("No. Captures", "-1"),
            ("No. Bites", "1.5"),
            ("Luretype", "unknown"),
        ]:
            with self.subTest(key=key), self.assertRaises(ValueError):
                normalize_effort([{**effort(), key: value}])

    def test_same_day_recapture_is_not_a_unique_new_fish_or_exact_recovery_time(self):
        result = repeat_summary(
            [
                {"Pike ID": "1", "Date": "29.04.2022"},
                {"Pike ID": "1", "Date": "29.04.2022"},
                {"Pike ID": "2", "Date": "02.05.2022"},
            ]
        )
        self.assertEqual(result["unique_fish_ids_within_capture_file"], 2)
        self.assertEqual(result["recapture_events"], 1)
        self.assertEqual(result["successive_capture_calendar_day_gaps"], [0])
        self.assertNotIn("population_size", result)

    def test_changed_source_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "Angling Events.txt"
            path.write_text("changed")
            with self.assertRaisesRegex(ValueError, "Unreviewed source"):
                read_rows(path)

"""Pinned primary observations retain zeros and reject ambiguous input."""

import tempfile
import unittest
from pathlib import Path

from tools.bite_research.pike_survey import normalize, prepare


def observation():
    return {
        "A": "Municipality",
        "B": "Lake",
        "C": "1",
        "D": "3",
        "E": "1",
        "F": "43276",
        "G": "Evening",
        "H": "61",
        "I": "17",
        "J": "angler",
        "K": "0",
        "L": "3",
        "M": "0",
        "N": "0",
        "O": "100",
        "P": "5.3",
    }


class PikeSurveyTests(unittest.TestCase):
    def test_zero_catch_is_distinct_from_bites_and_missing_distance(self):
        result = normalize(observation(), 2)
        self.assertEqual(result["catch_count"], 0)
        self.assertEqual(result["reported_bite_count"], 3)
        self.assertEqual(result["effort_seconds"], 3660)
        self.assertAlmostEqual(result["water_temperature_k"], 290.15)
        self.assertEqual(result["daily_period"], "evening")
        self.assertIsNone(result["distance_m"])
        self.assertIsNone(result["index_delta"])
        self.assertNotIn("angler", result.values())

    def test_bad_effort_counts_and_codes_are_rejected(self):
        for field, value in [
            ("H", "0"),
            ("K", "-1"),
            ("K", "1.5"),
            ("I", "nan"),
            ("G", "Night"),
            ("E", "2"),
        ]:
            with self.subTest(field=field, value=value), self.assertRaises(ValueError):
                normalize({**observation(), field: value}, 2)

    def test_missing_count_is_not_zero(self):
        row = observation()
        del row["K"]
        with self.assertRaises(KeyError):
            normalize(row, 2)

    def test_unknown_workbook_is_rejected_before_parsing(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "changed.xlsx"
            path.write_bytes(b"changed source")
            with self.assertRaisesRegex(ValueError, "checksum"):
                prepare(path)

"""Paired lures share effort; missing year and lost fish never become invented trips."""

import unittest

from tools.bite_research.corpus_merge import unit
from tools.bite_research.lure_trials import perch_units, pike_units


def trial(key="1", **values):
    return {
        "Round.ID": key,
        "Starting.time": "10:00",
        "End.time": "10:30",
        "Date": "05-11",
        "Month": "May",
        "Waterbody": "A",
        "Angler": "a",
        "Lure_size": "small",
        "Position_fluo_lure": "Top",
        "Cloud_cover": "50",
        "Avg_light_intensity": "NA",
        "Depth": "2.3",
        "Turbidity": "clear",
        "Secci_depth": "NA",
        "Perc_in_shadow": "25",
        **values,
    }


def capture(**values):
    return {
        "Round.ID": "1",
        "Fish.ID": "Fish 1",
        "Species": "Perch",
        "Color": "fluo",
        "Date": "05-11",
        "Waterbody": "A",
        "Lure_size": "small",
        "Angler": "a",
        "Length_mm": "200",
        "Time": "10:10",
        "Lure_position": "Top",
        "Depth": "2",
        "Hooking_depth": "shallow",
        "Light_intensity": "NA",
        **values,
    }


class PerchTrialsTests(unittest.TestCase):
    def test_zero_round_retained_with_one_shared_person_effort(self):
        rows, audit = perch_units([trial()], [], unit)
        self.assertEqual(rows[0]["outcomes"]["Perca fluviatilis"]["count"], 0)
        self.assertEqual(rows[0]["effort"], 1800)
        self.assertEqual(rows[0]["context"]["simultaneous_lures"], 2)
        self.assertEqual(audit["total_person_hours"], 0.5)
        self.assertIsNone(rows[0]["local_date"])
        self.assertIsNone(rows[0]["context"]["mean_surface_illuminance_lux"])
        self.assertTrue(rows[0]["rate_ready"])

    def test_bycatch_and_paired_lure_counts_remain_in_same_round(self):
        rows, audit = perch_units(
            [trial()],
            [capture(), capture(**{"Fish.ID": "Fish 2", "Species": "Pike", "Color": "non_fluo"})],
            unit,
        )
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["outcomes"]["Esox lucius"]["count"], 1)
        self.assertEqual(rows[0]["context"]["perch_counts_by_lure"], {"fluo": 1, "non_fluo": 0})
        self.assertEqual(audit["captured_fish"], 2)

    def test_observed_angler_conflict_is_retained_and_rate_readiness_blocked(self):
        rows, audit = perch_units([trial()], [capture(Angler="g")], unit)
        self.assertFalse(rows[0]["rate_ready"])
        self.assertEqual(audit["angler_conflicting_fish"], 1)
        self.assertEqual(rows[0]["outcomes"]["Perca fluviatilis"]["count"], 1)
        self.assertEqual(rows[0]["context"]["angler_conflicts"][0]["fish_angler"], "g")

    def test_missing_round_and_duplicate_fish_are_rejected(self):
        with self.assertRaisesRegex(ValueError, "no fishing round"):
            perch_units([], [capture()], unit)
        with self.assertRaisesRegex(ValueError, "Duplicate captured fish"):
            perch_units([trial()], [capture(), capture()], unit)

    def test_duplicate_or_wrong_duration_round_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "Duplicate fishing round"):
            perch_units([trial(), trial()], [], unit)
        with self.assertRaisesRegex(ValueError, "30-minute"):
            perch_units([trial(**{"End.time": "11:00"})], [], unit)

    def test_conflicting_waterbody_cannot_silently_reassign_fish(self):
        with self.assertRaisesRegex(ValueError, "context conflict"):
            perch_units([trial()], [capture(Waterbody="B")], unit)


class PikeContactTests(unittest.TestCase):
    def row(self, **values):
        return {"B": "1", "C": "2", "D": "1", "E": "2015-3", "F": "2", "G": "0", **values}

    def test_unlanded_contact_is_not_zero_trip_and_season_is_not_temperature(self):
        row = pike_units([(20, self.row())], unit)[0]
        self.assertFalse(row["outcomes"]["Esox lucius"]["landed"])
        self.assertNotIn("count", row["outcomes"]["Esox lucius"])
        self.assertIsNone(row["effort"])
        self.assertIsNone(row["local_date"])
        self.assertIsNone(row["context"]["water_temperature_c"])
        self.assertEqual(row["context"]["season"], "winter_nov_apr")
        self.assertFalse(row["rate_ready"])

    def test_invalid_month_and_unknown_code_fail(self):
        with self.assertRaisesRegex(ValueError, "year/month"):
            pike_units([(20, self.row(E="2015-13"))], unit)
        with self.assertRaisesRegex(ValueError, "Unknown pike"):
            pike_units([(20, self.row(D="7"))], unit)

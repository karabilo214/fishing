"""Keep original intervals, zeros, date precision and conflicting source treatment labels."""

import unittest

from tools.bite_research.corpus_merge import unit
from tools.bite_research.pole_skill import excel_date, units


def session(**values):
    return {
        "Year": "2024",
        "Date": "45560",
        "Site": "Spree",
        "Location": "Wilhelmina",
        "Spot_ID": "spot",
        "Angler_ID": "26",
        "Session_ID": "3",
        "Hook_size": "Small",
        "Hook_size_quant": "14",
        "N_fish": "1",
        "Duration_min": "30",
        "CPUE": "1",
        "Fishing_category": "Experienced",
        "Fishing_experience_score": "18",
        "Fishing_experience_adjusted": "18",
        **values,
    }


def capture(**values):
    return {
        **session(),
        "Species": "Roach",
        "Length": "100",
        "Bait_type": "Maggot",
        "Hooking_depth": "Shallow",
        "Bleeding": "NO",
        **values,
    }


class PoleSkillTests(unittest.TestCase):
    def test_zero_session_is_retained_without_fabricating_captured_fish(self):
        rows, audit = units(
            [(2, capture(Species="NA"))], [(2, session(N_fish="0", CPUE="0"))], unit
        )
        self.assertEqual(rows[0]["outcomes"]["source-assemblage:small_bodied_fish"]["count"], 0)
        self.assertEqual(rows[0]["context"]["capture_details"], [])
        self.assertEqual(audit["source_zero_catch_rows"], 1)
        self.assertEqual(rows[0]["effort"], 1800)
        self.assertEqual(rows[0]["local_date"], "2024-09-25")

    def test_same_interval_split_by_hook_is_preserved_but_not_rate_ready(self):
        rows, audit = units(
            [(2, capture()), (3, capture(Hook_size="Large"))],
            [(2, session()), (3, session(Hook_size="Large"))],
            unit,
        )
        self.assertEqual(len(rows), 2)
        self.assertEqual(audit["distinct_interval_clusters"], 1)
        self.assertEqual(audit["rate_ready_intervals"], 0)
        self.assertEqual(audit["rate_ready_person_hours"], 0)
        self.assertEqual(
            rows[0]["context"]["same_interval_cluster"], rows[1]["context"]["same_interval_cluster"]
        )

    def test_date_year_conflict_and_excel_leap_bug_are_rejected(self):
        with self.assertRaisesRegex(ValueError, "year conflict"):
            excel_date("45560", "2020")
        with self.assertRaisesRegex(ValueError, "Excel date"):
            excel_date("60", "1900")

    def test_cpue_is_per_half_hour_not_per_hour(self):
        rows, _ = units([(2, capture())], [(2, session(Duration_min="60", CPUE="0.5"))], unit)
        self.assertEqual(rows[0]["effort"], 3600)
        self.assertEqual(rows[0]["context"]["source_cpue_fish_per_30min"], 0.5)

    def test_source_date_exclusion_does_not_discard_otherwise_usable_data(self):
        values = {"Year": "2020", "Date": "44076"}
        rows, audit = units([(2, capture(**values))], [(2, session(**values))], unit)
        self.assertEqual(len(rows), 1)
        self.assertEqual(audit["rows_excluded_by_published_hook_analysis_but_retained"], 1)

    def test_catch_mismatch_unmatched_fish_and_duplicate_sessions_fail(self):
        with self.assertRaisesRegex(ValueError, "counts disagree"):
            units([], [(2, session())], unit)
        with self.assertRaisesRegex(ValueError, "no matching session"):
            units([(2, capture())], [], unit)
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            units([(2, capture())], [(2, session()), (3, session())], unit)

    def test_explicit_spelling_alias_and_source_labels_do_not_guess_taxa(self):
        fish = capture(Site="Dollnsee", Location="Dollnsee", Species="Goby")
        row = session(Site="Dollensee", Location="Dollensee")
        result, _ = units([(2, fish)], [(2, row)], unit)
        self.assertIn("source-label:Goby", result[0]["outcomes"])
        self.assertIn("licence_unresolved", result[0]["flags"])
        self.assertEqual(result[0]["target_taxa"], [])

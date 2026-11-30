"""Stationary-net data must keep missing cells, method changes and nonfish distinct."""

import unittest

from tools.bite_research.corpus_merge import unit
from tools.bite_research.nies_fish import units


def rows(header, *, count="0", shrimp="2", method="Stationary net (normal)", day="38470"):
    return [
        (header - 1, {"E": "Osmeridae", "F": "Palaemonidae"}),
        (
            header,
            {
                "A": "Date",
                "B": "Station",
                "C": "Measurement remarks",
                "D": "Species",
                "E": "Hypomesus nipponensis",
                "F": "Palaemon paucidens",
            },
        ),
        (header + 1, {"A": day, "B": "Futto", "C": method, "E": count, "F": shrimp}),
    ]


class NiesFishTests(unittest.TestCase):
    def test_counts_and_mass_join_one_survey_not_three_traps_or_fish_trips(self):
        data, audit = units(rows(17), rows(18, count="1000"), unit, {"Futto": {"datum": "WGS84"}})
        self.assertEqual(len(data), 1)
        row = data[0]
        self.assertEqual(row["kind"], "population_survey")
        self.assertFalse(row["rate_ready"])
        self.assertEqual(row["effort"], 86400)
        self.assertEqual(row["local_date"], "2005-04-28")
        self.assertEqual(
            row["outcomes"]["source-taxon:Hypomesus nipponensis"],
            {"survey_count": 0, "survey_abundance_value": 0.0, "survey_mass_kg": 1},
        )
        self.assertEqual(
            row["context"]["source_taxon_details"]["Palaemon paucidens"]["taxon_scope"], "non_fish"
        )
        self.assertEqual(audit["quota_added"], 0)
        self.assertEqual(audit["count_mass_conflict_cells"], 1)

    def test_multiletter_excel_columns_are_not_lost(self):
        density, biomass = rows(17), rows(18)
        for table in (density, biomass):
            table[0][1].update({"AB": "Cyprinidae", "BC": "Palaemonidae"})
            table[1][1].update({"AB": "Tanakia lanceolata", "BC": "Macrobrachium nipponense"})
            table[2][1].update({"AB": "3", "BC": "4"})
        data, audit = units(density, biomass, unit, {"Futto": {}})
        self.assertEqual(audit["species_or_taxon_labels"], 4)
        self.assertEqual(data[0]["outcomes"]["source-taxon:Tanakia lanceolata"]["survey_count"], 3)
        self.assertEqual(
            data[0]["outcomes"]["source-taxon:Macrobrachium nipponense"]["survey_count"], 4
        )

    def test_fractional_source_values_are_retained_without_integer_rounding(self):
        data, audit = units(rows(17, count="784.5"), rows(18), unit, {"Futto": {}})
        result = data[0]["outcomes"]["source-taxon:Hypomesus nipponensis"]
        self.assertIsNone(result["survey_count"])
        self.assertEqual(result["survey_abundance_value"], 784.5)
        self.assertEqual(audit["fractional_source_abundance_cells"], 1)

    def test_missing_and_qualitative_counts_are_not_zero_and_do_not_erase_mass(self):
        for token in ("NA", "unknown", "many", "", "-1", "1.5"):
            data, audit = units(rows(17, count=token), rows(18, count="250"), unit, {"Futto": {}})
            result = data[0]["outcomes"]["source-taxon:Hypomesus nipponensis"]
            self.assertIsNone(result["survey_count"])
            self.assertEqual(result["survey_mass_kg"], 0.25)
            self.assertEqual(audit["count_missing_or_qualitative_cells"], 1)

    def test_modified_gear_is_flagged_without_discarding_the_survey(self):
        data, _ = units(
            rows(17, method="Modified"), rows(18, method="Modified"), unit, {"Futto": {}}
        )
        self.assertIn("modified_gear_exclude_from_unqualified_method_comparison", data[0]["flags"])

    def test_all_missing_measurements_are_not_completed_zero_survey(self):
        data, audit = units(
            rows(17, count="NA", shrimp="NA"),
            rows(18, count="NA", shrimp="NA"),
            unit,
            {"Futto": {}},
        )
        self.assertEqual(audit["events_without_numeric_measurements"], 1)
        self.assertEqual(audit["source_zero_count_cells"], 0)
        self.assertIn(
            "all_measurements_missing_not_zero_catch_or_completed_survey", data[0]["flags"]
        )

    def test_misaligned_dates_methods_and_duplicate_keys_fail(self):
        for biomass in (rows(18, day="38471"), rows(18, method="Modified")):
            with self.assertRaises(ValueError):
                units(rows(17), biomass, unit, {"Futto": {}})
        density = rows(17) + [(19, rows(17)[-1][1])]
        with self.assertRaises(ValueError):
            units(density, rows(18), unit, {"Futto": {}})

    def test_unreviewed_station_and_invalid_calendar_not_guessed(self):
        with self.assertRaises(ValueError):
            units(rows(17), rows(18), unit, {})
        for serial in ("not-a-date", "38470.5", "-1"):
            with self.assertRaises(ValueError):
                units(rows(17, day=serial), rows(18, day=serial), unit, {"Futto": {}})


if __name__ == "__main__":
    unittest.main()

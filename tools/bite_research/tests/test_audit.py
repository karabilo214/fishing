"""Documented conversions preserve meaning, applicability, and review boundaries."""

import json
import sqlite3
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

from tools.bite_research.audit import build_audit, country_index, normalize_fact
from tools.bite_research.collect import Store

COUNTRIES = {"276": {"iso_alpha2": "DE", "country_label": "Germany"}}


def fact(table, values, context=None):
    return {
        "species_id": "uuid",
        "source_table": table,
        "values": values,
        "context": context or {"C_Code": "276", "StockCode": 5},
        "references": {
            "poplw": {"PopLWRef": 123},
            "spawning": {"SpawningRefNo": 123},
            "ecology": {"CircadianRef": 123},
        }.get(table, {"DataRef": 123}),
    }


class AuditTests(unittest.TestCase):
    def test_length_weight_conversion_preserves_predictions_and_length_type(self):
        result, candidates = normalize_fact(
            fact(
                "poplw",
                {
                    "a": 0.01,
                    "b": 3,
                    "Type": "FL",
                    "LengthMin": 10,
                    "LengthMax": 50,
                    "Sex": "Female",
                },
            ),
            COUNTRIES,
        )
        model = result["normalized_values"]["mass_length_model"]
        self.assertAlmostEqual(model["a"] * 0.2 ** model["b"], 0.01 * 20**3 / 1000)
        self.assertEqual(model["length_type"], "FL")
        self.assertEqual(model["length_min_m"], 0.1)
        self.assertEqual(candidates[0]["scope"]["sex"], "female")
        self.assertEqual(candidates[0]["scope"]["country_iso_alpha2"], "DE")
        self.assertEqual(candidates[0]["status"], "requires_review")
        self.assertFalse(candidates[0]["eligible_for_index"])
        self.assertIsNone(candidates[0]["index_delta"])
        for exponent in (2.73, 3.34):
            result, _ = normalize_fact(
                fact(
                    "poplw",
                    {"a": 0.017, "b": exponent, "Type": "TL", "LengthMin": 10, "LengthMax": 50},
                ),
                COUNTRIES,
            )
            model = result["normalized_values"]["mass_length_model"]
            self.assertAlmostEqual(model["a"] * 0.2**exponent, 0.017 * 20**exponent / 1000)

    def test_bad_ranges_unknown_types_and_missing_bounds_are_not_repaired(self):
        result, candidates = normalize_fact(
            fact("poplw", {"a": 0.01, "b": 3, "Type": "OT", "LengthMin": 50, "LengthMax": 10}),
            COUNTRIES,
        )
        self.assertIn("inverted_length_range", result["issues"])
        self.assertIn("length_measurement_type_unresolved", candidates[0]["blocking_issues"])
        self.assertEqual(result["normalized_values"]["length_min_m"]["value"], 0.5)
        self.assertEqual(candidates[0]["status"], "blocked")
        _, candidates = normalize_fact(fact("poplw", {"a": 0.01, "b": 3, "Type": "TL"}), COUNTRIES)
        self.assertIn("length_applicability_bounds_incomplete", candidates[0]["blocking_issues"])

    def test_spawning_sentinel_is_not_a_percentage_and_unknown_sentinel_is_blocked(self):
        result, candidates = normalize_fact(
            fact(
                "spawning",
                {"Jan": 111, "Feb": 0, "Mar": 50, "Apr": 1111, "TempLow": -1.8, "TempHigh": -1.7},
            ),
            COUNTRIES,
        )
        months = result["normalized_values"]["spawning_months"]["value"]
        self.assertEqual(months[0]["fraction"], None)
        self.assertEqual(months[0]["presence"], True)
        self.assertEqual(months[1]["fraction"], 0)
        self.assertEqual(months[2]["fraction"], 0.5)
        self.assertEqual(len(months), 3)
        self.assertIn("invalid_percentage_or_unknown_sentinel", result["issues"])
        self.assertAlmostEqual(
            result["normalized_values"]["spawning_temperature_min_k"]["value"], 271.35
        )
        self.assertTrue(all(c["status"] == "blocked" for c in candidates))

    def test_spawning_bounds_are_not_optimal_feeding_or_bite_ranges(self):
        result, candidates = normalize_fact(
            fact("spawning", {"TempLow": 20, "TempHigh": 12}), COUNTRIES
        )
        self.assertIn("inverted_temperature_range", result["issues"])
        self.assertIn("spawning_does_not_establish_bite_effect", candidates[0]["blocking_issues"])
        self.assertNotIn("bite_activity", json.dumps(candidates))

    def test_oxygen_consumption_concentration_and_partial_pressure_are_separate(self):
        result, candidates = normalize_fact(
            fact(
                "oxygen",
                {"Temp": 20, "Weight": 200, "Oxygenmgl": 5, "OxygenCons": 3600, "Oxygen": 50},
            ),
            COUNTRIES,
        )
        values = result["normalized_values"]
        self.assertAlmostEqual(values["water_oxygen_concentration_kg_m3"]["value"], 0.005)
        self.assertAlmostEqual(values["oxygen_consumption_kg_per_kg_s"]["value"], 1e-6)
        self.assertAlmostEqual(values["experimental_fish_mass_kg"]["value"], 0.2)
        self.assertIn("Oxygen", result["unmapped_fields"])
        self.assertIn("source_assumptions_require_primary_check", result["issues"])
        self.assertEqual(candidates, [])

    def test_activity_pairs_do_not_turn_night_courtship_into_feeding(self):
        result, candidates = normalize_fact(
            fact(
                "ecology",
                {
                    "Circadian1": "nocturnal",
                    "BioAspect1": "courtship",
                    "Circadian2": "diurnal",
                    "BioAspect2": "feeding",
                },
            ),
            COUNTRIES,
        )
        self.assertEqual(len(candidates), 1)
        self.assertEqual(candidates[0]["data"]["phase"], "diurnal")
        self.assertIn("phase_not_clock_window", candidates[0]["blocking_issues"])
        self.assertEqual(result["normalized_values"]["activity_1"]["activity"], "courtship")

    def test_invalid_numbers_and_unconfirmed_units_do_not_become_usable_values(self):
        for value in (True, float("nan"), float("inf"), -274):
            result, _ = normalize_fact(fact("oxygen", {"Temp": value}), COUNTRIES)
            self.assertEqual(result["normalized_values"], {})
            self.assertIn("invalid_numeric_value", result["issues"])
        result, _ = normalize_fact(fact("popgrowth", {"K": 0.2}), COUNTRIES)
        self.assertEqual(result["normalized_values"], {})
        self.assertEqual(result["unmapped_fields"], ["K"])
        self.assertEqual(result["status"], "not_normalized")

    def test_unrelated_or_zero_reference_ids_do_not_ground_a_relationship(self):
        row = fact("poplw", {"a": 0.01, "b": 3, "Type": "TL", "LengthMin": 10, "LengthMax": 50})
        row["references"] = {"DataRef": 0, "CircadianRef": 123}
        _, candidates = normalize_fact(row, COUNTRIES)
        self.assertEqual(candidates[0]["references"], {})
        self.assertIn("relationship_specific_reference_missing", candidates[0]["blocking_issues"])
        row["references"] = {"DataRef": 0}
        result, _ = normalize_fact(row, COUNTRIES)
        self.assertIn("primary_reference_missing", result["issues"])

    def test_country_codes_are_resolved_only_through_reference_and_unknowns_stay_unknown(self):
        countries = country_index(
            [
                {"C_Code": "276", "ISO2Alpha": "DE", "Note": "Germany"},
                {"C_Code": None, "Note": "unknown"},
            ]
        )
        result, _ = normalize_fact(fact("spawning", {"TempLow": 12}, {"C_Code": "999"}), countries)
        self.assertIsNone(result["scope"]["country_iso_alpha2"])
        self.assertIn("country_unknown_or_unmapped", result["issues"])
        with self.assertRaises(ValueError):
            country_index(
                [{"C_Code": "276", "ISO2Alpha": "DE"}, {"C_Code": "276", "ISO2Alpha": "FR"}]
            )

    def test_atomic_audit_preserves_sources_and_reports_potential_disagreement_without_averaging(
        self,
    ):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            store = Store(root / "source.sqlite")
            args = SimpleNamespace(
                output=root / "audit.sqlite", report=root / "report.json", snapshot="26.06"
            )
            source = {
                "id": "fishbase_structured",
                "category": "scientific_publication",
                "url": "https://example.org",
                "rights": "permission",
                "version": "26.06",
            }
            try:
                rows = [
                    (
                        "biological_fact",
                        str(i),
                        fact(
                            "poplw",
                            {"a": a, "b": 3, "Type": "TL", "LengthMin": 10, "LengthMax": 50},
                        ),
                    )
                    for i, a in enumerate((0.01, 0.02))
                ]
                store.replace_asset(source, source["url"], b"rows", rows)
                report = build_audit(store, COUNTRIES, args, {"url": "https://example.org"})
                self.assertEqual(report["records"], 2)
                self.assertEqual(len(report["potential_disagreements"]), 1)
                self.assertEqual(report["activated_index_rules"], 0)
                with sqlite3.connect(args.output) as db:
                    payloads = [
                        json.loads(x[0])
                        for x in db.execute("SELECT payload FROM biological_candidates")
                    ]
                    self.assertEqual(sorted(p["data"]["a"] for p in payloads), [10, 20])
                original = args.output.read_bytes()
                args.snapshot = "99.99"
                with self.assertRaises(ValueError):
                    build_audit(store, COUNTRIES, args, {})
                self.assertEqual(args.output.read_bytes(), original)
                self.assertEqual(store.db.execute("SELECT COUNT(*) FROM records").fetchone()[0], 2)
            finally:
                store.close()

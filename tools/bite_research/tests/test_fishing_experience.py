"""Experience evidence integrity, unknown inputs, deduplication and event history."""

import copy
import json
import unittest
from datetime import UTC, datetime, timedelta
from pathlib import Path

from tools.bite_research.experience.collect import classify
from tools.bite_research.experience.compile import compile_package
from tools.bite_research.experience.engine import apply_index, evaluate
from tools.bite_research.experience.events import derive_events

ROOT = Path(__file__).resolve().parents[3]
CORPUS = ROOT / "tools/bite_research/experience/observations.json"


def sample_rule(key="rule", weight=10, group="rain_recovery"):
    return {
        "id": key,
        "families": ["Tincidae"],
        "species": [],
        "mechanism_group": group,
        "initial_weight": weight,
        "confidence": 0.5,
        "conditions": [{"field": "rain_duration_hours", "op": "gte", "value": 24}],
        "source_ids": ["owner"],
        "status": "experimental_expert_rule",
    }


def sample_package(*rules):
    return {
        "schema": "fishing-experience-rules/v1",
        "experimental": True,
        "version": "test",
        "policy": {"maximum_absolute_adjustment": 30, "family_transfer_membership": 0.5},
        "taxonomy": {},
        "rules": list(rules),
    }


class ExperienceTest(unittest.TestCase):
    def test_prey_activity_is_not_the_focal_species_activity(self):
        self.assertEqual(
            classify("Prey consist mostly of diurnal fishes whose eyes cannot function at night."),
            [],
        )
        self.assertEqual(
            classify("A nocturnal fish feeding on insects."),
            [("daily_activity", "feeding_activity", "nocturnal")],
        )

    def test_source_corpus_is_real_deduplicated_and_not_claimed_as_experiments(self):
        corpus = json.loads(CORPUS.read_text())
        rows = corpus["observations"]
        self.assertGreaterEqual(len(rows), 500)
        self.assertLessEqual(len(rows), 1000)
        self.assertEqual(len({r["id"] for r in rows}), len(rows))
        self.assertEqual(
            len(
                {
                    (r["source_record"], r["mechanism_group"], r["response_target"], r["condition"])
                    for r in rows
                }
            ),
            len(rows),
        )
        for row in rows:
            self.assertTrue(row["family"])
            self.assertTrue(row["species"])
            self.assertTrue(row["source_url"].startswith("https://www.fishbase.se/summary/"))
            self.assertFalse(row["eligible_for_index"])
            self.assertNotIn("quote", row)
            self.assertNotIn("text", row)
        package = compile_package(corpus)
        self.assertEqual(package, compile_package(corpus))
        self.assertEqual(
            package, json.loads((ROOT / "mobile/assets/models/fishing_experience.json").read_text())
        )
        self.assertLess(len(package["rules"]), len(rows))
        self.assertFalse(package["policy"]["source_rows_are_independent_votes"])

    def test_unknown_history_is_not_a_zero_duration_or_a_match(self):
        p = sample_package(sample_rule())
        result = evaluate(p, "Tincidae", "Tinca tinca", {})
        self.assertEqual(result["delta"], 0)
        self.assertEqual(result["missing"], ["rain_duration_hours"])
        self.assertIsNone(apply_index(None, result))

    def test_one_mechanism_is_one_contribution_and_conflicts_are_preserved(self):
        p = sample_package(sample_rule("a"), sample_rule("b", weight=5))
        result = evaluate(p, "Tincidae", "Tinca tinca", {"rain_duration_hours": 24})
        self.assertEqual(result["delta"], 5)
        self.assertEqual(len(result["applied"]), 1)
        p["rules"].append(sample_rule("negative", weight=-5))
        result = evaluate(p, "Tincidae", "Tinca tinca", {"rain_duration_hours": 24})
        self.assertEqual(result["delta"], 0)
        self.assertTrue(all(r["reason"] == "conflicting_directions" for r in result["skipped"]))

    def test_family_transfer_is_explicit_and_exceptions_win(self):
        rule = sample_rule()
        rule.update(observed_species=["Tinca tinca"], family_transfer_allowed=True)
        p = sample_package(rule)
        result = evaluate(p, "Tincidae", "Other species", {"rain_duration_hours": 30})
        self.assertEqual(result["delta"], 2.5)
        rule["excluded_species"] = ["Other species"]
        self.assertEqual(
            evaluate(p, "Tincidae", "Other species", {"rain_duration_hours": 30})["delta"], 0
        )
        self.assertEqual(
            evaluate(p, "Esocidae", "Esox lucius", {"rain_duration_hours": 30})["delta"], 0
        )

    def test_existing_factor_group_is_not_counted_twice(self):
        result = evaluate(
            sample_package(sample_rule()),
            "Tincidae",
            "Tinca tinca",
            {"rain_duration_hours": 30},
            ["rain_recovery"],
        )
        self.assertEqual(result["delta"], 0)
        self.assertEqual(result["skipped"][0]["reason"], "factor_already_used")

    def test_bait_and_garlic_hypotheses_do_not_become_activity_effects(self):
        p = compile_package(json.loads(CORPUS.read_text()))
        garlic = next(r for r in p["rules"] if r["id"] == "owner:garlic_harvest")
        self.assertEqual(garlic["status"], "hypothesis_not_operational")
        self.assertIsNone(garlic["initial_weight"])
        self.assertEqual(garlic["response_target"], "bait_effectiveness")

    def test_unknown_rain_start_does_not_prove_preceding_heat(self):
        now = datetime(2026, 7, 10, 12, tzinfo=UTC)
        rows = [
            {
                "end": (now - timedelta(hours=h)).isoformat(),
                "duration_seconds": 3600,
                "source_ids": ["weather"],
                "air_temperature_k": 304.15,
                "precipitation_m": 0.001 if h < 24 else 0,
            }
            for h in range(100)
        ]
        rows[24]["precipitation_m"] = None
        result = derive_events(rows, now)
        self.assertEqual(result["facts"]["rain_duration_hours"], 24)
        self.assertNotIn("preceding_hot_days", result["facts"])
        self.assertTrue(result["rain_duration_is_lower_bound"])

    def test_complete_ordered_history_is_required_for_rain_after_heat(self):
        now = datetime(2026, 7, 10, 12, tzinfo=UTC)
        rows = []
        for h in range(100):
            rows.append(
                {
                    "end": (now - timedelta(hours=h)).isoformat(),
                    "duration_seconds": 3600,
                    "source_ids": ["weather"],
                    "precipitation_m": 0.001 if h < 24 else 0,
                    "air_temperature_k": 304.15,
                    "water_temperature_k": 295.15,
                }
            )
        result = derive_events(rows, now)
        self.assertEqual(result["facts"]["rain_duration_hours"], 24)
        self.assertEqual(result["facts"]["preceding_hot_days"], 3)
        self.assertEqual(result["facts"]["water_temperature_trend"], "stable")
        truncated = derive_events(rows[:30], now)
        self.assertNotIn("preceding_hot_days", truncated["facts"])
        future = copy.deepcopy(rows)
        future.append(
            {
                "end": (now + timedelta(hours=1)).isoformat(),
                "duration_seconds": 3600,
                "source_ids": ["weather"],
                "precipitation_m": 0.1,
            }
        )
        self.assertEqual(derive_events(future, now), result)
        rows.append({**rows[1], "precipitation_m": 0})
        self.assertEqual(derive_events(rows, now)["conflicting_hours"], 1)
        self.assertEqual(derive_events(rows, now)["facts"]["rain_duration_hours"], 1)

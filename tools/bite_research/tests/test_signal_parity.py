"""Shared numerical examples define the PHP/Python research boundary."""

import json
import unittest
from pathlib import Path

from tools.bite_research.candidate_sandbox import evaluate


class SignalParityTests(unittest.TestCase):
    def test_shared_server_fixtures(self):
        path = (
            Path(__file__).resolve().parents[3]
            / "backend/tests/Fixtures/bite-research-signals.json"
        )
        for case in json.loads(path.read_text()):
            with self.subTest(case["name"]):
                result = evaluate(
                    {"id": "example", "conditions": case["conditions"], "signal": case["signal"]},
                    case["facts"],
                    case["gain"],
                    case["baseline"],
                )
                for key, expected in case["expected"].items():
                    if key.endswith("_interval") and expected is not None:
                        for actual, bound in zip(result[key], expected, strict=True):
                            self.assertAlmostEqual(actual, bound, places=10)
                    else:
                        self.assertEqual(result[key], expected)

    def test_finite_extreme_log_ratio_and_linear_overflow(self):
        rule = {
            "id": "example",
            "conditions": [{"field": "country", "operator": "eq", "value": "FI"}],
            "signal": {
                "mode": "log_ratio",
                "field": "density",
                "range": [1e-308, 1e308],
                "reference": 1e-308,
                "coefficient": 0.5,
                "coefficient_sensitivity_range": [0.4, 0.6],
            },
        }
        self.assertEqual(
            evaluate(rule, {"country": "FI", "density": 1e308}, 5)["delta_interval"], [5, 5]
        )
        rule["signal"].update(mode="linear", reference=-1e308, range=[-1e308, 1e308])
        with self.assertRaises(ValueError):
            evaluate(rule, {"country": "FI", "density": 1e308}, 5)

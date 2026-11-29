"""The same handwritten fixtures define PHP and research condition semantics."""

import json
import unittest
from pathlib import Path

from tools.bite_research.candidate_sandbox import match_conditions


class ConditionParityTests(unittest.TestCase):
    def test_shared_backend_fixtures(self):
        path = Path(__file__).resolve().parents[3] / "backend/tests/Fixtures/bite-conditions.json"
        for case in json.loads(path.read_text()):
            with self.subTest(case["name"]):
                self.assertEqual(
                    match_conditions(case["conditions"], case["facts"]), case["expected"]
                )

    def test_empty_and_non_finite_conditions_do_not_match(self):
        with self.assertRaises(ValueError):
            match_conditions([], {})
        for value in (float("nan"), float("inf"), True, "1.5"):
            with self.assertRaises(ValueError):
                match_conditions(
                    [{"field": "depth_m", "operator": "between", "value": [0, 2]}],
                    {"depth_m": value},
                )

    def test_invalid_rule_definitions_are_rejected(self):
        cases = [
            {"field": "country", "operator": "in", "value": []},
            {"field": "depth_m", "operator": "between", "value": [2, 1]},
            {"field": "invalid field", "operator": "eq", "value": "value"},
            {"field": "depth_m", "operator": "eq", "value": float("nan")},
        ]
        for condition in cases:
            with self.assertRaises(ValueError):
                match_conditions([condition], {})

"""Shared examples pin the Python reference evaluation to the Laravel discovery loader."""

import json
import unittest
from pathlib import Path

from tools.bite_research.discovery.package import evaluate_function

FIXTURE = Path(__file__).resolve().parents[3] / "backend/tests/Fixtures/discovery-functions.json"


class DiscoveryParityTest(unittest.TestCase):
    def test_shared_server_fixtures(self):
        for case in json.loads(FIXTURE.read_text()):
            with self.subTest(case["name"]):
                actual = evaluate_function(case["function"], case["facts"])
                expected = case["expected"]
                for key in ("status", "index", "missing_fields", "out_of_domain_fields"):
                    self.assertEqual(actual[key], expected[key])
                if expected["rate_multiplier"] is None:
                    self.assertIsNone(actual["rate_multiplier"])
                    continue
                self.assertAlmostEqual(actual["rate_multiplier"], expected["rate_multiplier"], 12)
                for a, b in zip(
                    actual["rate_multiplier_interval"],
                    expected["rate_multiplier_interval"],
                    strict=True,
                ):
                    self.assertAlmostEqual(a, b, 12)


if __name__ == "__main__":
    unittest.main()


ASSESSMENTS = (
    Path(__file__).resolve().parents[3] / "backend/tests/Fixtures/bite-index-assessments.json"
)


class ActivityAssessmentParityTest(unittest.TestCase):
    def test_shared_server_fixtures(self):
        from tools.bite_research.discovery.package import activity_assessment

        fixture = json.loads(ASSESSMENTS.read_text())
        for case in fixture["cases"]:
            with self.subTest(case["name"]):
                actual = activity_assessment(
                    fixture["functions"], case["scientific_name"], case["facts"]
                )
                expected = case["expected"]
                self.assertEqual(actual["status"], expected["status"])
                for key in ("index", "rate_ratio", "completeness"):
                    if expected[key] is None:
                        self.assertIsNone(actual[key])
                    else:
                        self.assertAlmostEqual(actual[key], expected[key], 12)
                self.assertEqual(
                    [c["status"] for c in actual["contributions"]],
                    [c["status"] for c in expected["contributions"]],
                )

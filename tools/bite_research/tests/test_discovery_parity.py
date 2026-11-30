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

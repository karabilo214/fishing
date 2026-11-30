"""Shared examples pin the Python activity index scale to the Laravel implementation."""

import json
import unittest
from pathlib import Path

from tools.bite_research.discovery.package import activity_index

FIXTURE = Path(__file__).resolve().parents[3] / "backend/tests/Fixtures/activity-index-scale.json"


class ActivityIndexParityTest(unittest.TestCase):
    def test_shared_server_fixtures(self):
        for case in json.loads(FIXTURE.read_text()):
            with self.subTest(case["name"]):
                if case["index"] is None:
                    with self.assertRaises(ValueError):
                        activity_index(case["ratio"])
                else:
                    self.assertAlmostEqual(activity_index(case["ratio"]), case["index"], 12)

    def test_typical_is_fifty_and_range_is_bounded(self):
        self.assertEqual(activity_index(1.0), 50.0)
        for ratio in (1e-12, 0.2, 5.0, 1e12):
            self.assertTrue(10.0 <= activity_index(ratio) <= 85.0)


if __name__ == "__main__":
    unittest.main()

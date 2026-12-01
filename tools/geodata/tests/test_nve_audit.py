"""Published depth anomalies are review flags, never corrected by guessing."""

import unittest

from tools.geodata.nve_audit import depth_issue


class NveDepthAuditTest(unittest.TestCase):
    def test_missing_invalid_and_negative_depths_are_flagged(self):
        for value, issue in [
            (None, "missing_depth"),
            (True, "invalid_depth"),
            ("20", "invalid_depth"),
            (float("nan"), "invalid_depth"),
            (float("inf"), "invalid_depth"),
            (-0.2, "negative_depth"),
        ]:
            with self.subTest(value=value):
                self.assertEqual(depth_issue(value, None), issue)

    def test_only_values_above_published_maximum_are_flagged(self):
        self.assertEqual(depth_issue(1110.9, 30), "above_catalogue_maximum")
        self.assertIsNone(depth_issue(30, 30))
        self.assertIsNone(depth_issue(0, 30))

    def test_missing_maximum_does_not_invent_a_threshold(self):
        self.assertIsNone(depth_issue(1110.9, None))

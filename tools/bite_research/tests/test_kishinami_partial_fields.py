import unittest

from tools.bite_research.kishinami_partial_fields import recover


def document(*blocks):
    return "".join(f'<div class="co_box_s">{block}</div>' for block in blocks).encode()


class PartialFieldsTests(unittest.TestCase):
    def test_repeated_catch_does_not_discard_independent_date(self):
        result = recover(document("釣行日 2026年5月1日 05:00～10:00", "釣果 5匹", "釣果 9匹"))
        self.assertEqual(result["unreviewed_fishing_date"], "2026-05-01")
        self.assertEqual(result["unreviewed_reported_clock"]["seconds"], 18000)
        self.assertNotIn("釣果", result["unique_source_fields"])
        self.assertEqual(result["repeated_labels"], ["釣果"])
        self.assertFalse(result["independent_session_quota"])

    def test_identical_repeated_date_is_not_silently_collapsed(self):
        result = recover(document("釣行日 2026年5月1日", "釣行日 2026年5月1日", "場所 湖"))
        self.assertIsNone(result["unreviewed_fishing_date"])
        self.assertEqual(result["unique_source_fields"], {"場所": "湖"})

    def test_bad_date_and_overnight_clock_stay_unknown(self):
        result = recover(document("釣行日 2026年2月30日 20:00～05:00", "釣果 0匹"))
        self.assertIsNone(result["unreviewed_fishing_date"])
        self.assertIsNone(result["unreviewed_reported_clock"])
        self.assertFalse(result["personal_scope_verified"])

    def test_unrelated_metadata_is_not_a_fishing_field(self):
        result = recover("<title>2026 5 fish</title><div>釣果 500匹</div>".encode())
        self.assertEqual(result["unique_source_fields"], {})

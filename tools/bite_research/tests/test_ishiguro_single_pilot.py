import unittest

from tools.bite_research.ishiguro_single_pilot import parse


def fixture(count="41", declared="5", title_count="41"):
    return (
        "<title>"
        + declared
        + "時間"
        + title_count
        + "匹</title><table><tr><td>釣行日</td><td>2024/08/15</td></tr><tr><td>釣行時間</td><td>08:00～14:00</td></tr><tr><td>釣り方</td><td>友釣り</td></tr><tr><td>釣果</td><td>アユ"
        + count
        + "匹</td></tr><tr><td>footer</td><td>ignored</td></tr></table><p>鮎釣りへ行ってきました トータル"
        + declared
        + "時間"
        + count
        + "匹</p><p>PRIVATE NAME</p>"
    ).encode()


class IshiguroTests(unittest.TestCase):
    def test_five_hours_not_six(self):
        r = parse(fixture())
        self.assertEqual(r["declared_fishing_seconds"], 18000)
        self.assertEqual(r["source_clock_intervals"][0]["elapsed_seconds"], 21600)
        self.assertTrue(r["source_conditional_quantity_elapsed_candidate"])
        self.assertNotIn("PRIVATE", str(r))
        self.assertFalse(r["quota_eligible"])

    def test_disagreeing_quantity_not_aligned(self):
        r = parse(fixture(title_count="42"))
        self.assertFalse(r["quantity_elapsed_alignment_verified"])
        self.assertIsNone(r["declared_fishing_seconds"])

    def test_footer_table_not_additional_outing(self):
        r = parse(
            fixture()
            + b"<table><tr><td>footer</td><td>x</td></tr><tr><td>2025</td><td>99</td></tr></table>"
        )
        self.assertEqual(r["reported_catch_count"], 41)
        self.assertEqual(r["local_date"], "2024-08-15")

    def test_missing_outcome_not_zero(self):
        r = parse(b"<title>report</title>")
        self.assertIsNone(r["reported_catch_count"])
        self.assertFalse(r["source_conditional_quantity_elapsed_candidate"])


if __name__ == "__main__":
    unittest.main()

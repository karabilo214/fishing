"""Source annual-row and numeric scope regression tests."""

import unittest

from tools.bite_research.ayu_personal_diary import parse


def table(
    catch="12匹", clock="08：30～12：00", note="--", ordinal="1", day="05月12日(日)", river="河川"
):
    cells = [ordinal, day, river, note, catch, clock, "", "", ""]
    return ("<table><tr>" + "".join("<td>" + c + "</td>" for c in cells) + "</tr></table>").encode(
        "cp932"
    )


class DiaryTests(unittest.TestCase):
    def test_personal_source_count_and_elapsed_not_active(self):
        row = parse(table())[0]
        self.assertEqual(row["actor_scope"], "personal")
        self.assertEqual(row["source_reported_quantity"], 12)
        self.assertEqual(row["reported_window_seconds_sum"], 12600)
        self.assertEqual(row["quantity_basis"], "source_reported")
        self.assertEqual(row["decoy_inclusion"], "unknown")
        self.assertIsNone(row["active_rod_seconds"])
        self.assertEqual(row["reported_weather"], "")
        self.assertIsNone(row["country"])

    def test_rounds_not_sum_or_multiple_sessions(self):
        rows = parse(
            table(catch="予選12匹<br>決勝6匹", clock="予選2時間半<br>決勝2時間", note="G杯予選")
        )
        self.assertEqual(len(rows), 1)
        self.assertIsNone(rows[0]["source_reported_quantity"])
        self.assertIsNone(rows[0]["reported_window_seconds_sum"])
        self.assertTrue(rows[0]["competition_context"])

    def test_nonfishing_comparison_excluded(self):
        self.assertEqual(
            parse(table(catch="--", clock="--", ordinal="--", note="クーラーボックス比較")), []
        )

    def test_printed_zero_not_blank_and_no_false_whole_zero(self):
        zero = parse(table(catch="0匹"))[0]
        blank = parse(table(catch="--"))[0]
        self.assertEqual(zero["source_reported_quantity"], 0)
        self.assertTrue(zero["source_printed_zero"])
        self.assertIsNone(blank["source_reported_quantity"])
        self.assertFalse(zero["whole_zero_confirmed"])

    def test_multi_window_gaps_and_multi_river_stay_one_day(self):
        rows = parse(table(clock="07：00～10：00<br>11：00～13：00", river="river A / river B"))
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["reported_window_seconds_sum"], 18000)
        self.assertIsNone(rows[0]["active_rod_seconds"])

    def test_duplicate_invalid_time_and_calendar_conflict(self):
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            parse(table() + table())
        with self.assertRaisesRegex(ValueError, "clock"):
            parse(table(clock="12：00～08：00"))
        self.assertTrue(parse(table(day="05月12日(月)"))[0]["calendar_conflict"])
        with self.assertRaisesRegex(ValueError, "year"):
            parse(table(), year=2023)

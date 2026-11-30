import unittest

from tools.bite_research.gunma_partial_diary import parse_partial


def parse(line):
    return parse_partial(("<h2>記録</h2><p>" + line + "</p>").encode())[0]


class PartialDiaryTests(unittest.TestCase):
    def test_month_period_not_invented_day(self):
        r = parse("1回目:2023年6月中旬:0匹:約4時間30分(10時~14時30分):水位0.2m")
        self.assertIsNone(r["local_date"])
        self.assertEqual(r["source_date_precision_label"], "中旬")
        self.assertEqual(r["reported_duration_seconds"], 16200)
        self.assertTrue(r["duration_approximate"])
        self.assertTrue(r["use_masks"]["explicit_reported_zero"])
        self.assertFalse(r["use_masks"]["exact_date_weather_link"])
        self.assertFalse(r["quota_eligible"])

    def test_historical_year_preserved(self):
        self.assertEqual(parse("0回目:2015年8月中旬:1匹:約3時間")["reported_year"], 2015)

    def test_species_components_not_summed(self):
        r = parse(
            "5回目:2023年6月下旬:2匹(鮎2匹、オイカワ1匹、カワムツ1匹):6時間(10時30分~16時30分)"
        )
        self.assertEqual(r["reported_catch_count"], 2)
        self.assertEqual(len(r["caught_components"]), 3)
        self.assertEqual(r["target_taxa"], [])

    def test_header_method_annotation_and_multiple_windows(self):
        r = parse("31回目アユイング:2023年9月上旬:1匹:5時間(11時~14時,17時~19時)")
        self.assertEqual(r["source_sequence"], 31)
        self.assertEqual(len(r["clock_intervals"]), 2)

    def test_missing_outcome_not_zero(self):
        r = parse("2回目:2023年6月中旬:記録なし")
        self.assertIsNone(r["reported_catch_count"])
        self.assertFalse(r["use_masks"]["explicit_reported_zero"])

    def test_exact_date_and_no_prose(self):
        r = parse("2回目:2023年6月12日:1匹:2時間(10時~12時):PRIVATE PERSON")
        self.assertEqual(r["local_date"], "2023-06-12")
        self.assertNotIn("PRIVATE", str(r))


if __name__ == "__main__":
    unittest.main()

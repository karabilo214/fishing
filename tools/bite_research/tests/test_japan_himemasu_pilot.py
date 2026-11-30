"""Bounded source discovery guards use synthetic metadata only."""

import unittest

from tools.bite_research.japan_himemasu_pilot import (
    check_discovery_assets,
    prepare_pilot,
    query_period_check,
    target_kind,
)


class HimemasuPilotTest(unittest.TestCase):
    def row(self, key="a", target="ヒメマス"):
        return {
            "report_id": key,
            "local_date": "2020-05-01",
            "source_target_label": target,
            "source_time_label": "08:00–10:00",
            "reported_window_seconds": 7200,
            "source_place": "西湖",
            "author_hash": "anonymous",
            "source_instances": [{"sha256": "sha", "path": "synthetic.html"}],
            "catches": [{"source_taxon": "ヒメマス", "reported_total": 0, "reported_range": None}],
        }

    def test_caught_species_and_filter_do_not_establish_target(self):
        for target in ["ワカサギ", "ネイティブトラウト", None, "ヒメマス以外"]:
            rows, _ = prepare_pilot([self.row(target=target)], set())
            self.assertFalse(rows[0]["masks"]["explicit_himemasu_target"])
            self.assertTrue(rows[0]["masks"]["reported_himemasu_count_or_range"])
        self.assertEqual("single_explicit_target", target_kind("チップ"))

    def test_sequential_and_mixed_clock_not_single_target(self):
        for target in ["ヒメマスからのワカサギ", "ヒメマス～ワカサギ", "ヒメマス、ホンマス"]:
            rows, _ = prepare_pilot([self.row(target=target)], set())
            self.assertTrue(rows[0]["masks"]["compound_target_with_reported_clock_unsplit"])
            self.assertFalse(rows[0]["masks"]["single_target_with_reported_clock"])

    def test_source_zero_preserved_missing_not_zero(self):
        row = self.row()
        rows, _ = prepare_pilot([row], set())
        self.assertEqual(0, rows[0]["himemasu_catches"][0]["reported_total"])
        row["catches"][0]["reported_total"] = None
        rows, _ = prepare_pilot([row], set())
        self.assertFalse(rows[0]["masks"]["reported_himemasu_count_or_range"])

    def test_response_year_guard_not_url_assumption(self):
        result = query_period_check(
            "https://castingnet.jp/choka/search.php?choko_ys=2019", [self.row()]
        )
        self.assertTrue(result["requested_year_conflicts_with_returned_dates"])

    def test_same_reports_deduplicated_and_conflict_fails(self):
        rows, audit = prepare_pilot([self.row(), self.row()], {"a"})
        self.assertEqual(1, len(rows))
        self.assertEqual(1, audit["previously_cached_reports"])
        other = self.row()
        other["local_date"] = "2020-05-02"
        with self.assertRaises(ValueError):
            prepare_pilot([self.row(), other], set())

    def test_caps_and_pilot_bound(self):
        asset = {"url": "https://castingnet.jp/choka/search.php?fish=x", "bytes": 100}
        with self.assertRaises(ValueError):
            check_discovery_assets([asset] * 7)
        with self.assertRaises(ValueError):
            check_discovery_assets([{**asset, "bytes": 1000001}])
        with self.assertRaises(ValueError):
            prepare_pilot([self.row()], set(), max_reports=21)
        rows, audit = prepare_pilot([self.row(str(i)) for i in range(25)], set())
        self.assertEqual(20, len(rows))
        self.assertEqual(25, audit["unique_source_reports_seen"])
        self.assertEqual(0, audit["quota_added"])


if __name__ == "__main__":
    unittest.main()

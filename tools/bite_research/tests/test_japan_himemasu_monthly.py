"""Paired-month and pagination regressions need no network or research fixtures."""

import unittest
from unittest.mock import patch
from urllib.parse import urlencode

from tools.bite_research.japan_himemasu_monthly import (
    check_job_budget,
    inspect_response,
    monthly_url,
)

FORM = '<select name="choko_ys"><option value="2025">2025</option></select><select name="choko_ms"><option value="06">6</option></select>'


class HimemasuMonthlyTest(unittest.TestCase):
    def test_published_pair_required(self):
        url = monthly_url(FORM, 2025, 6)
        self.assertIn("choko_ys=2025", url)
        self.assertIn("choko_ms=06", url)
        with self.assertRaises(ValueError):
            monthly_url(FORM, 2025, 7)
        with self.assertRaises(ValueError):
            monthly_url(FORM, 2024, 6)

    def test_year_without_month_is_rejected(self):
        with self.assertRaises(ValueError):
            inspect_response(
                "",
                "https://castingnet.jp/choka/search.php?"
                + urlencode({"fish": "ヒメマス", "choko_ys": "2025"}),
                2025,
                6,
            )

    def test_ignored_month_or_missing_date_fails(self):
        for day in ["2026-06-01", "2025-07-01", None]:
            with patch(
                "tools.bite_research.japan_himemasu_monthly.japan_reports.reports",
                return_value=iter([{"local_date": day}]),
            ):
                with self.assertRaisesRegex(ValueError, "ignored requested monthly filter"):
                    inspect_response("", monthly_url(FORM, 2025, 6), 2025, 6)

    def test_good_month_and_published_next_link(self):
        url = monthly_url(FORM, 2025, 6)
        document = '<a href="' + url + '&amp;page=2">次の10件を表示</a>'
        with patch(
            "tools.bite_research.japan_himemasu_monthly.japan_reports.reports",
            return_value=iter([{"local_date": "2025-06-12"}]),
        ):
            rows, audit = inspect_response(document, url, 2025, 6)
        self.assertEqual(1, len(rows))
        self.assertTrue(audit["pagination_preserves_month"])

    def test_changed_month_or_page_in_next_link_fails(self):
        url = monthly_url(FORM, 2025, 6)
        for bad in [url.replace("choko_ms=06", "choko_ms=07") + "&page=2", url + "&page=3"]:
            with patch(
                "tools.bite_research.japan_himemasu_monthly.japan_reports.reports",
                return_value=iter([{"local_date": "2025-06-12"}]),
            ):
                with self.assertRaises(ValueError):
                    inspect_response('<a href="' + bad + '">次の10件を表示</a>', url, 2025, 6)

    def test_confirmed_empty_is_not_verified_nonempty_filter(self):
        with patch(
            "tools.bite_research.japan_himemasu_monthly.japan_reports.reports",
            return_value=iter([]),
        ):
            _, audit = inspect_response(
                "current.page>=parseInt('0',10) この検索条件に該当する釣果はありません。",
                monthly_url(FORM, 2025, 6),
                2025,
                6,
            )
        self.assertTrue(audit["confirmed_empty"])
        self.assertFalse(audit["source_dates_match_month"])

    def test_terminal_marker_disables_rendered_next_link(self):
        url = monthly_url(FORM, 2025, 6)
        document = (
            "current.page>=parseInt('1',10)" + '<a href="' + url + '&amp;page=2">次の10件を表示</a>'
        )
        with patch(
            "tools.bite_research.japan_himemasu_monthly.japan_reports.reports",
            return_value=iter([{"local_date": "2025-06-12"}]),
        ):
            _, audit = inspect_response(document, url, 2025, 6)
        self.assertIsNone(audit["published_next_url"])

    def test_caps(self):
        with self.assertRaises(ValueError):
            check_job_budget([{"bytes": 1}] * 5)
        with self.assertRaises(ValueError):
            check_job_budget([{"bytes": 600001}])


if __name__ == "__main__":
    unittest.main()

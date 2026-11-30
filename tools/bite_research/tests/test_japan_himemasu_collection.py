"""Synthetic offline collection, halt, origin, pin, and resume regressions."""

import json
import re
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from urllib.parse import parse_qs, urlsplit

from tools.bite_research.japan_himemasu_collection import (
    collect,
    make_plan,
    sha,
    validate_plan,
    verify_offline,
)

FORM = (
    '<select name="choko_ys">'
    + "".join(f'<option value="{y}">' for y in range(2010, 2027))
    + '</select><select name="choko_ms">'
    + "".join(f'<option value="{m:02}">' for m in range(1, 13))
    + "</select>"
)
EMPTY = "current.page>=parseInt('0',10) この検索条件に該当する釣果はありません。".encode()


class CollectionTest(unittest.TestCase):
    def plan(self):
        return make_plan(
            FORM, [], {"url": "https://castingnet.jp/robots.txt", "expected_http_status": 404}
        )

    def fake(self, calls, status=404):
        def getter(url, cap):
            calls.append(url)
            return (status, b"", url) if url.endswith("/robots.txt") else (200, EMPTY, url)

        return getter

    def test_queue_and_wrong_policy_origin(self):
        plan = self.plan()
        self.assertEqual(203, len(plan["queue"]))
        self.assertEqual("2026-11", plan["queue"][-1]["month"])
        plan["policy_pin"]["url"] = "https://saigai.gsi.go.jp/robots.txt"
        with self.assertRaisesRegex(ValueError, "Policy origin"):
            validate_plan(plan)

    def test_terminal_empty_is_not_trip_zero_and_offline_no_network(self):
        with tempfile.TemporaryDirectory() as folder:
            calls = []
            root = Path(folder) / "job"
            with patch(
                "tools.bite_research.japan_himemasu_monthly.japan_reports.reports",
                return_value=iter([]),
            ):
                state = collect(
                    root, self.plan(), folder, getter=self.fake(calls), pause=lambda _: None
                )
                with patch(
                    "urllib.request.OpenerDirector.open",
                    side_effect=AssertionError("Network forbidden"),
                ):
                    audit = verify_offline(root, self.plan(), folder)
            self.assertEqual("queue_exhausted", state["status"])
            self.assertEqual(204, len(calls))
            self.assertEqual(0, audit["unique_source_report_ids"])
            self.assertEqual(203, audit["confirmed_empty_source_months_not_trip_zeros"])
            self.assertFalse(any("page=2" in url for url in calls))

    def test_successful_resume_never_requests_completed_url(self):
        with tempfile.TemporaryDirectory() as folder:
            calls = []
            root = Path(folder) / "job"
            pauses = []

            def interrupt(delay):
                pauses.append(delay)
                if len(pauses) == 3:
                    raise KeyboardInterrupt

            with patch(
                "tools.bite_research.japan_himemasu_monthly.japan_reports.reports",
                return_value=iter([]),
            ):
                with self.assertRaises(KeyboardInterrupt):
                    collect(root, self.plan(), folder, getter=self.fake(calls), pause=interrupt)
                first_month = calls[-1]
                state = collect(
                    root, self.plan(), folder, getter=self.fake(calls), pause=lambda _: None
                )
            self.assertEqual(1, calls.count(first_month))
            self.assertEqual(1, calls.count("https://castingnet.jp/robots.txt"))
            self.assertEqual("queue_exhausted", state["status"])

    def test_changed_policy_or_block_status_halts_without_retry(self):
        for status in [200, 401, 403, 429]:
            with self.subTest(status=status), tempfile.TemporaryDirectory() as folder:
                calls = []
                root = Path(folder) / "job"
                state = collect(
                    root, self.plan(), folder, getter=self.fake(calls, status), pause=lambda _: None
                )
                self.assertEqual("stopped_error_no_retry", state["status"])
                collect(
                    root,
                    self.plan(),
                    folder,
                    getter=lambda *_: self.fail("No retries"),
                    pause=lambda _: None,
                )
                self.assertEqual(1, len(calls))

    def test_pending_attempt_cannot_be_retried(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder) / "job"
            with self.assertRaises(KeyboardInterrupt):
                collect(
                    root,
                    self.plan(),
                    folder,
                    getter=lambda *_: (_ for _ in ()).throw(KeyboardInterrupt()),
                    pause=lambda _: None,
                )
            with self.assertRaisesRegex(ValueError, "Unresolved attempt"):
                collect(
                    root,
                    self.plan(),
                    folder,
                    getter=lambda *_: self.fail("No retry"),
                    pause=lambda _: None,
                )

    def test_changed_ancestor_pin_blocks_before_fetch(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "ancestor"
            path.write_bytes(b"changed")
            plan = self.plan()
            plan["ancestors"] = [{"path": "ancestor", "sha256": sha(b"original")}]
            with self.assertRaisesRegex(ValueError, "Ancestor"):
                collect(
                    Path(folder) / "job",
                    plan,
                    folder,
                    getter=lambda *_: self.fail("No fetch"),
                    pause=lambda _: None,
                )

    def test_ignored_month_halts_first_page(self):
        with tempfile.TemporaryDirectory() as folder:
            calls = []
            with patch(
                "tools.bite_research.japan_himemasu_monthly.japan_reports.reports",
                return_value=iter([{"local_date": "2026-01-01"}]),
            ):
                state = collect(
                    Path(folder) / "job",
                    self.plan(),
                    folder,
                    getter=self.fake(calls),
                    pause=lambda _: None,
                )
            self.assertEqual("stopped_error_no_retry", state["status"])
            self.assertEqual(2, len(calls))
            self.assertIn("ignored requested monthly", state["stop_reason"]["message"])

    def test_changed_frozen_queue_fails(self):
        plan = self.plan()
        plan["queue"].reverse()
        with self.assertRaises(ValueError):
            validate_plan(plan)

    def test_reuse_raw_sha_verified_without_new_html_fetch(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "reuse.html"
            path.write_bytes(EMPTY)
            plan = self.plan()
            calls = []
            first = plan["queue"][0]["url"]
            reuse = [
                {"url": first, "path": "reuse.html", "bytes": len(EMPTY), "sha256": sha(EMPTY)}
            ]
            with patch(
                "tools.bite_research.japan_himemasu_monthly.japan_reports.reports",
                return_value=iter([]),
            ):
                state = collect(
                    Path(folder) / "job",
                    plan,
                    folder,
                    reuse,
                    getter=self.fake(calls),
                    pause=lambda _: None,
                )
            self.assertNotIn(first, calls)
            self.assertEqual(202, state["new_html"])
            self.assertTrue(state["pages"][0]["reused"])
            statepath = Path(folder) / "job/state.json"
            data = json.loads(statepath.read_text())
            data["plan_sha256"] = "changed"
            statepath.write_text(json.dumps(data))
            with self.assertRaises(ValueError):
                collect(
                    Path(folder) / "job",
                    plan,
                    folder,
                    getter=self.fake(calls),
                    pause=lambda _: None,
                )

    def test_240page_cap_true_continuation_and_bycatch_not_target(self):
        with tempfile.TemporaryDirectory() as folder:
            plan = self.plan()
            calls = []

            def getter(url, cap):
                calls.append(url)
                if url.endswith("/robots.txt"):
                    return 404, b"", url
                page = int(parse_qs(urlsplit(url).query).get("page", ["1"])[0])
                base = plan["queue"][0]["url"]
                doc = (
                    f"data-seq={page} current.page>=parseInt('1000',10)"
                    + f'<a href="{base}&amp;page={page + 1}">次の10件を表示</a>'
                )
                return 200, doc.encode(), url

            def parse(doc):
                page = re.search(r"data-seq=(\d+)", doc)[1]
                return iter(
                    [
                        {
                            "source_id": "casting_staff_reports",
                            "report_id": page,
                            "local_date": "2010-01-01",
                            "author_hash": "anonymous",
                            "source_fields": {"釣種": "ワカサギ", "釣り場など": "Synthetic lake"},
                            "reported_window_seconds": None,
                            "catches": [{"source_taxon": "ヒメマス", "reported_total": 1}],
                        }
                    ]
                )

            with patch(
                "tools.bite_research.japan_himemasu_monthly.japan_reports.reports",
                side_effect=parse,
            ):
                state = collect(
                    Path(folder) / "job", plan, folder, getter=getter, pause=lambda _: None
                )
            self.assertEqual("capped_true_continuation_only", state["status"])
            self.assertEqual(240, state["new_html"])
            self.assertEqual(240, len(state["reports"]))
            self.assertTrue(state["next_url"].endswith("page=241"))
            self.assertTrue(
                all(
                    r["target_kind"] == "not_explicitly_reviewed_himemasu_target"
                    for r in state["reports"].values()
                )
            )
            collect(
                Path(folder) / "job",
                plan,
                folder,
                getter=lambda *_: self.fail("No cap extension"),
                pause=lambda _: None,
            )

    def test_source_http_block_and_redirect_stop_without_retry(self):
        for mode in ["block", "redirect"]:
            with self.subTest(mode=mode), tempfile.TemporaryDirectory() as folder:
                calls = []

                def getter(url, cap, calls=calls, mode=mode):
                    calls.append(url)
                    if url.endswith("/robots.txt"):
                        return 404, b"", url
                    return (
                        (429, b"", url)
                        if mode == "block"
                        else (200, EMPTY, "https://castingnet.jp/other")
                    )

                state = collect(
                    Path(folder) / "job", self.plan(), folder, getter=getter, pause=lambda _: None
                )
                self.assertEqual("stopped_error_no_retry", state["status"])
                self.assertEqual(2, len(calls))


if __name__ == "__main__":
    unittest.main()

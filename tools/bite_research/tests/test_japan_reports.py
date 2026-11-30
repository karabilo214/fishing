"""Japanese report extraction preserves uncertainty, provenance and collection limits."""

import hashlib
import json
import tempfile
import unittest
import urllib.error
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.japan_reports import (
    BASE,
    allowed,
    duration,
    harvest,
    load_batch,
    reports,
    snapshot_catalogue,
    target_readiness,
)


def sample(key="42", count="合計 12 匹", time="7:00～13:55", extra=""):
    return f'''<div class="result_detail">
    <a href="{BASE}/shop/choka_detail.php?s=47&amp;no={key}">report</a>
    <p class="day">2026年11月25日(水)</p>
    <table class="result_table"><tr><th>ワカサギ</th><td>4 - 8 cm</td><td>{count}</td></tr></table>
    <table class="location_table">
    <tr><th>釣行者</th><td>Staff Person</td></tr>
    <tr><th>同行者</th><td>Other Person</td></tr>
    <tr><th>釣り場など</th><td>Lake Test</td></tr>
    <tr><th>時間</th><td>{time}</td></tr>{extra}</table>
    <p class="text">Private Phone And Narrative</p></div>'''


class JapanReportsTests(unittest.TestCase):
    def test_readiness_keeps_partial_reports_and_does_not_guess_intent(self):
        from tools.bite_research.corpus_merge import unit

        def row(key, label, clock, count, companions=False, overlap=False):
            return unit(
                "casting_staff_reports",
                key,
                "angling_report",
                "Eurasia",
                "JP:test",
                outcomes={"reported_catches": {"entries": [{"reported_total": count}]}},
                context={
                    "source_target_label": label,
                    "reported_window_seconds": clock,
                    "companions_reported": companions,
                },
                flags=["possible_same_author_site_day_report_overlap"] if overlap else [],
            )

        rows = [
            row("1", "ワカサギ", 3600, 0, companions=True, overlap=True),
            row("2", "ワカサギ", None, 12),
            row("3", "ワカサギ", 7200, None),
            row("4", None, 3600, 10),
        ]
        audit = target_readiness(rows)
        self.assertEqual(audit["missing_source_target_label"], 1)
        self.assertEqual(
            audit["source_target_labels"]["ワカサギ"],
            {
                "reports": 3,
                "with_clock_window": 2,
                "with_any_exact_taxon_count": 2,
                "with_clock_and_any_exact_taxon_count": 1,
                "companions_reported": 1,
                "possible_overlap": 1,
            },
        )
        self.assertTrue(all(r["target_taxa"] == [] and not r["rate_ready"] for r in rows))

    def snapshot_fixture(self, root):
        folder = root / "wakasagi-2026-11"
        folder.mkdir()
        data = sample().encode()
        (folder / "page-0001.html").write_bytes(data)
        asset = {
            "path": "page-0001.html",
            "source": "casting_staff_reports",
            "url": BASE
            + "/choka/search.php?fish=%E3%83%AF%E3%82%AB%E3%82%B5%E3%82%AE&choko_ys=2026&choko_ms=11",
            "bytes": len(data),
            "sha256": hashlib.sha256(data).hexdigest(),
        }
        (folder / "harvest.json").write_text(
            json.dumps(
                {
                    "assets": [asset],
                    "fish_filter": "ワカサギ",
                    "year_filter": 2026,
                    "month_filter": 11,
                }
            )
        )
        catalogue = root / "catalogue.json"
        catalogue.write_text(
            json.dumps(
                {
                    "assets": [],
                    "download_budget_bytes": 1_000_000,
                    "rights_status": "unresolved",
                    "attribution": "Test source",
                }
            )
        )
        return folder, catalogue

    def test_snapshot_promotes_verified_pages_without_exporting_names(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _, catalogue = self.snapshot_fixture(root)
            invalid = root / "wakasagi-2020"
            invalid.mkdir()
            (invalid / "harvest.json").write_text("{}")
            audit = snapshot_catalogue(root, catalogue)
            self.assertEqual(audit["unique_source_reports"], 1)
            self.assertEqual(audit["excluded_checkpoint_names"], ["wakasagi-2020"])
            self.assertNotIn("Staff Person", catalogue.read_text())
            self.assertEqual(len(json.loads(catalogue.read_text())["assets"]), 1)
            self.assertEqual(snapshot_catalogue(root, catalogue)["unique_source_reports"], 1)

    def test_snapshot_failure_does_not_overwrite_catalogue(self):
        for failure in ("hash", "calendar", "url", "pinned_revision"):
            with self.subTest(failure=failure), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                folder, catalogue = self.snapshot_fixture(root)
                cp = folder / "harvest.json"
                data = json.loads(cp.read_text())
                if failure == "hash":
                    data["assets"][0]["sha256"] = "bad"
                elif failure == "calendar":
                    data["month_filter"] = 10
                elif failure == "url":
                    data["assets"][0]["url"] = "https://example.org/other"
                else:
                    prior = json.loads(catalogue.read_text())
                    prior["assets"] = [
                        {
                            **data["assets"][0],
                            "path": folder.name + "/page-0001.html",
                            "sha256": "old",
                        }
                    ]
                    catalogue.write_text(json.dumps(prior))
                cp.write_text(json.dumps(data))
                original = catalogue.read_bytes()
                with self.assertRaises(ValueError):
                    snapshot_catalogue(root, catalogue)
                self.assertEqual(catalogue.read_bytes(), original)

    def test_clock_not_imputed_from_ambiguous_or_overnight_text(self):
        self.assertEqual(duration("ＡＭ10：00～ＰＭ2：30"), 16200)
        self.assertEqual(duration("12:00～13:00"), 3600)
        self.assertEqual(duration("AM12:00～PM12:00"), 43200)
        self.assertEqual(duration("7時から12時"), 18000)
        self.assertEqual(duration("７時から１４時半"), 27000)
        self.assertEqual(duration("9時30分から11時"), 5400)
        self.assertEqual(duration("午後1時～午後3時30分"), 9000)
        for text in (
            "7～15",
            "7:60～15:00",
            "25:00～26:00",
            "PM13:00～PM14:00",
            "18:00～4:00",
            "7:00～7:00",
            "AM7:00～3:00",
            "1時間",
            "7時出船14時沖上がり",
            "紅サシ",
        ):
            self.assertIsNone(duration(text))

    def test_no_personal_names_prose_or_inferred_target(self):
        record = next(reports(sample()))
        payload = json.dumps(record)
        self.assertNotIn("Staff Person", payload)
        self.assertNotIn("Other Person", payload)
        self.assertNotIn("Private Phone", payload)
        self.assertTrue(record["companions_reported"])
        self.assertEqual(record["local_date"], "2026-11-25")
        self.assertEqual(record["reported_window_seconds"], 24900)
        self.assertEqual(record["catches"][0]["reported_total"], 12)
        self.assertNotIn("target_taxa", record)
        self.assertIn("not_quota_qualified", record["flags"])

    def test_explicit_solo_declaration_is_not_reported_as_a_companion(self):
        for declaration in ["なし", "ひとり", "単独", "１人"]:
            document = sample().replace("<td>Other Person</td>", f"<td>{declaration}</td>")
            record = next(reports(document))
            self.assertFalse(record["companions_reported"])
            self.assertEqual(record["companions_status"], "explicit_none")
        missing = sample().replace("<tr><th>同行者</th><td>Other Person</td></tr>", "")
        self.assertEqual(next(reports(missing))["companions_status"], "not_reported")

    def test_ranges_are_not_synthetic_individuals_or_point_counts(self):
        record = next(reports(sample(count="0 - 5 匹", time="")))
        self.assertIsNone(record["catches"][0]["reported_total"])
        self.assertEqual(record["catches"][0]["reported_range"], [0, 5])
        self.assertIsNone(record["reported_window_seconds"])
        self.assertEqual(len(list(reports(sample(count="0 - 5 匹")))), 1)
        self.assertEqual(
            next(reports(sample(count="合計 0 匹")))["catches"][0]["reported_total"], 0
        )

    def test_unrelated_repeated_fields_are_ignored_and_context_conflict_retained(self):
        extra = "<tr><th>その他</th><td>A</td></tr><tr><th>その他</th><td>B</td></tr>"
        self.assertEqual(len(list(reports(sample(extra=extra)))), 1)
        record = next(reports(sample(extra="<tr><th>時間</th><td>8:00～14:00</td></tr>")))
        self.assertIsNone(record["reported_window_seconds"])
        self.assertEqual(record["source_field_conflicts"]["時間"], ["7:00～13:55", "8:00～14:00"])
        self.assertEqual(record["catches"][0]["reported_total"], 12)

    def test_source_identity_required(self):
        with self.assertRaises(ValueError):
            list(reports('<div class="result_detail"><p>unexpected</p>'))

    def test_published_page_limit_prevents_following_hidden_next_link(self):
        calls = []

        def getter(url, cap):
            calls.append(url)
            if url.endswith("robots.txt"):
                return b"User-agent: *\nDisallow:"
            return (
                sample()
                + "<script>if(current.page >= parseInt('1',10)) hide();</script>"
                + '<a href="search.php?fish=アユ&amp;page=2">次の10件を表示</a>'
            ).encode()

        with tempfile.TemporaryDirectory() as directory:
            harvest(Path(directory), "ayu", getter=getter)
        self.assertEqual(len(calls), 2)

    def test_calendar_filter_is_validated_against_returned_dates(self):
        def getter(url, cap):
            return b"User-agent: *\nDisallow:" if url.endswith("robots.txt") else sample().encode()

        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaises(ValueError):
                harvest(Path(directory), "ayu", year=2020, month=1, getter=getter)
            self.assertFalse((Path(directory) / "page-0001.html").exists())
        self.assertTrue(
            allowed(BASE + "/choka/search.php?fish=アユ&choko_ys=2020&choko_ms=01", "アユ", 2020, 1)
        )

    def test_loader_deduplicates_source_ids_and_never_qualifies_count_ranges(self):
        from tools.bite_research.corpus_merge import unit

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            assets = []
            for index in (1, 2):
                data = sample(count="0 - 5 匹").encode()
                path = f"page-{index}.html"
                (root / path).write_bytes(data)
                assets.append(
                    {"path": path, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}
                )
            catalogue = root / "catalogue.json"
            catalogue.write_text(
                json.dumps(
                    {
                        "assets": assets,
                        "download_budget_bytes": 10000,
                        "attribution": "fixture",
                        "rights_status": "unresolved",
                    }
                )
            )
            with patch("tools.bite_research.japan_reports.CATALOGUE", catalogue):
                rows, audit, _ = load_batch(root, unit)
                self.assertEqual(len(rows), 1)
                self.assertEqual(audit["reports_with_count_range"], 1)
                self.assertEqual(audit["quota_added"], 0)
                self.assertFalse(rows[0]["rate_ready"])
                self.assertEqual(rows[0]["target_taxa"], [])
                (root / "page-1.html").write_text("changed")
                with self.assertRaises(ValueError):
                    load_batch(root, unit)

    def test_only_observed_filter_and_origin_followed(self):
        self.assertTrue(allowed(BASE + "/choka/search.php?fish=アユ&page=2", "アユ"))
        for url in (
            BASE + "/choka/search.php?fish=アユ&pref=13",
            BASE + "/choka/search.php?fish=アユ&extra=1",
            BASE + "/shop/choka.php?fish=アユ",
            "https://other.example/?fish=アユ",
            BASE + "/choka/search.php?fish=アユ&page=2&page=3",
        ):
            self.assertFalse(allowed(url, "アユ"))

    def test_harvest_verifies_cache_and_deduplicates_report_ids(self):
        calls = []

        def getter(url, cap):
            calls.append(url)
            if url.endswith("robots.txt"):
                return b"User-agent: *\nDisallow: /shop/"
            data = sample()
            if "page=2" not in url:
                data += '<a href="search.php?fish=ワカサギ&amp;page=2">次の10件を表示</a>'
            return data.encode()

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            result = harvest(root, "wakasagi", max_pages=2, getter=getter, pause=lambda _: None)
            self.assertEqual(result["reports"], 1)
            calls.clear()
            harvest(root, "wakasagi", max_pages=2, getter=getter, pause=lambda _: None)
            self.assertEqual(calls, [BASE + "/robots.txt"])
            (root / "page-0001.html").write_text("changed")
            with self.assertRaises(ValueError):
                harvest(root, "wakasagi", max_pages=2, getter=getter, pause=lambda _: None)

    def test_http_404_robots_is_recorded_but_other_failures_stop(self):
        for status in (404, 403, 429):

            def getter(url, cap, status=status):
                if url.endswith("robots.txt"):
                    raise urllib.error.HTTPError(url, status, "test", {}, None)
                return sample().encode()

            with tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                if status == 404:
                    harvest(root, "ayu", max_pages=1, getter=getter)
                    self.assertEqual(
                        json.loads((root / "harvest.json").read_text())["robots_http_status"], 404
                    )
                else:
                    with self.assertRaises(urllib.error.HTTPError):
                        harvest(root, "ayu", getter=getter)
                    self.assertFalse((root / "harvest.json").exists())

    def test_robots_denial_and_oversize_do_not_persist_pages(self):
        for denied in (True, False):

            def getter(url, cap, denied=denied):
                if url.endswith("robots.txt"):
                    return (
                        b"User-agent: *\nDisallow: /choka/"
                        if denied
                        else b"User-agent: *\nDisallow:"
                    )
                return sample().encode()

            with tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                with self.assertRaises(ValueError):
                    harvest(root, "ayu", max_bytes=10, getter=getter)
                self.assertFalse((root / "page-0001.html").exists())


if __name__ == "__main__":
    unittest.main()

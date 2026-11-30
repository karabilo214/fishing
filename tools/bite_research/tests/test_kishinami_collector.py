"""Collector bounds, cache integrity, privacy and non-session candidate semantics."""

import io
import json
import tempfile
import unittest
import urllib.error
import urllib.robotparser
from pathlib import Path

from tools.bite_research.kishinami_collector import (
    Collector,
    HaltCollection,
    allowed_url,
    describe_card,
    links,
    load_candidate_cache,
)


class Response(io.BytesIO):
    def __init__(self, data, url):
        super().__init__(data)
        self.url = url

    def geturl(self):
        return self.url


class CollectorTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.calls = []

    def opener(self, request, timeout):
        self.calls.append(request.full_url)
        return Response(b"<html>bounded</html>", request.full_url)

    def collector(self, **kwargs):
        collector = Collector(
            self.root, opener=kwargs.pop("opener", self.opener), sleeper=lambda _: None, **kwargs
        )
        robot = urllib.robotparser.RobotFileParser()
        robot.parse(["User-agent: *", "Disallow: /wp/wp-admin/"])
        collector.robots = robot
        return collector

    def test_routes_host_and_media_restricted(self):
        self.assertTrue(allowed_url("https://kishinami.jp/result/result-123/"))
        for url in (
            "http://kishinami.jp/result/result-123/",
            "https://evil.example/result/result-123/",
            "file:///private",
            "https://kishinami.jp/wp/wp-admin/",
            "https://kishinami.jp/image.jpg",
            "https://kishinami.jp/result/result-123/?contact=1",
        ):
            self.assertFalse(allowed_url(url))

    def test_resume_uses_verified_cache_without_new_request(self):
        url = "https://kishinami.jp/result/result-123/"
        collector = self.collector()
        expected = collector.get(url)
        self.assertEqual(self.collector().get(url), expected)
        self.assertEqual(self.calls, [url])
        state = json.loads((self.root / "collector-state.json").read_text())
        (self.root / state["assets"][url]["path"]).write_bytes(b"tampered")
        with self.assertRaises(ValueError):
            self.collector().get(url)

    def test_budget_caps_and_no_request_after_limit(self):
        collector = self.collector(max_html=1)
        collector.get("https://kishinami.jp/result/result-123/")
        with self.assertRaises(HaltCollection):
            collector.get("https://kishinami.jp/result/result-124/")
        self.assertEqual(len(self.calls), 1)
        for kwargs in ({"max_html": 151}, {"max_bytes": 30_000_001}, {"delay": 0}):
            with self.assertRaises(ValueError):
                self.collector(**kwargs)

    def test_robots_checked_before_network(self):
        collector = self.collector()
        collector.robots = urllib.robotparser.RobotFileParser()
        collector.robots.parse(["User-agent: *", "Disallow: /"])
        with self.assertRaises(HaltCollection):
            collector.get("https://kishinami.jp/result/result-123/")
        self.assertEqual(self.calls, [])

    def test_rate_or_access_restriction_not_retried(self):
        url = "https://kishinami.jp/result/result-123/"

        def forbidden(request, timeout):
            self.calls.append(request.full_url)
            raise urllib.error.HTTPError(url, 403, "Forbidden", {}, None)

        collector = self.collector(opener=forbidden)
        with self.assertRaises(HaltCollection):
            collector.get(url)
        self.assertIsNone(collector.get(url))
        self.assertEqual(self.calls, [url])
        with self.assertRaises(HaltCollection):
            self.collector().get("https://kishinami.jp/result/result-124/")
        self.assertEqual(self.calls, [url])

    def test_primary_links_only_no_media_or_other_hosts(self):
        document = b'<a href="/result/result-123/">r</a><a href="/photo.jpg">p</a><a href="https://else.example/">x</a>'
        self.assertEqual(
            links(document, "https://kishinami.jp/"), ["https://kishinami.jp/result/result-123/"]
        )

    def test_candidate_ranges_zeros_privacy_and_no_individual_promotion(self):
        document = """<div class="co_box_s">釣行日2026年2月22日(日)8:00～13:00</div>
<div class="co_box_s">釣り人PRIVATE_NAME</div><div class="co_box_s">場所PRIVATE_COORDINATES</div>
<div class="co_box_s">釣種ワカサギ</div><div class="co_box_s">釣果スタッフ0匹 お客様3名20〜40匹</div>""".encode()
        candidate = describe_card(document, "https://kishinami.jp/result/result-123/")
        self.assertTrue(candidate["possible_numeric_zero_component"])
        self.assertEqual(candidate["quantity_components"][1]["kind"], "range")
        self.assertEqual(candidate["quantity_components"][1]["min"], 20)
        self.assertFalse(candidate["masks"]["independent_session_quota"])
        self.assertTrue(candidate["masks"]["manual_personal_scope_review_required"])
        self.assertNotIn("PRIVATE_NAME", str(candidate))
        self.assertNotIn("PRIVATE_COORDINATES", str(candidate))

    def test_missing_count_and_time_not_zero_or_clock(self):
        document = '<div class="co_box_s">釣種アユ</div>'.encode()
        candidate = describe_card(document, "https://kishinami.jp/result/result-123/")
        self.assertEqual(candidate["quantity_components"], [])
        self.assertIsNone(candidate["reported_clock"])
        self.assertFalse(candidate["possible_numeric_zero_component"])

    def test_readonly_candidate_loader_rechecks_bytes_without_requests(self):
        url = "https://kishinami.jp/result/result-123/"
        collector = self.collector()
        collector.get(url)
        collector.state["cards"] = {url: {"discovered_group": "ayu"}}
        collector.save()
        cards, audit, assets = load_candidate_cache(self.root)
        self.assertEqual(len(cards), 1)
        self.assertEqual(audit["quota_added"], 0)
        self.assertEqual(len(assets), 1)
        self.assertEqual(self.calls, [url])

    def test_repeated_counter_range_and_calendar_conflict(self):
        document = """<div class="co_box_s">釣行日2026年9月29日(水)7:00~17:00</div>
<div class="co_box_s">釣種アユ</div><div class="co_box_s">釣果10匹〜20匹</div>""".encode()
        candidate = describe_card(document, "https://kishinami.jp/result/result-123/")
        self.assertEqual(len(candidate["quantity_components"]), 1)
        self.assertEqual(candidate["quantity_components"][0]["kind"], "range")
        self.assertTrue(candidate["source_calendar_weekday_conflict"])

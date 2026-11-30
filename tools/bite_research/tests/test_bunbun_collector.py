"""Public website-only bounded collection and candidate facts retain uncertainty."""

import io
import json
import tempfile
import unittest
import urllib.error
import urllib.robotparser
from pathlib import Path

from tools.bite_research.bunbun_collector import (
    Collector,
    HaltCollection,
    allowed,
    describe,
    load_candidate_cache,
    matching_index,
    sha,
    visible,
)


class Response(io.BytesIO):
    def __init__(self, data, url):
        super().__init__(data)
        self.url = url

    def geturl(self):
        return self.url


class BunbunCollectorTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.base = Path(self.directory.name)
        self.root, self.seed_root = self.base / "raw", self.base / "seed"
        self.seed_root.mkdir()
        assets = []
        for name, body in (
            ("robots.txt", b"User-agent: *\nDisallow: /wp/wp-admin/"),
            ("privacy/", b"<p>privacy unchanged</p>"),
            ("terms_of_use/", b"<p>app-only terms</p>"),
        ):
            path = name.replace("/", "") + ".html"
            (self.seed_root / path).write_bytes(body)
            assets.append(
                {
                    "url": "https://bunbun-fishing.com/" + name,
                    "path": path,
                    "bytes": len(body),
                    "sha256": sha(body),
                }
            )
        self.catalogue = self.base / "catalogue.json"
        self.catalogue.write_text(json.dumps({"bunbun_pilot": {"assets": assets}}))
        self.calls = []

    def opener(self, req, timeout):
        self.calls.append(req.full_url)
        return Response(b"<html>cache</html>", req.full_url)

    def collector(self, **kwargs):
        c = Collector(
            self.root,
            seed_root=self.seed_root,
            seed_catalogue=self.catalogue,
            opener=kwargs.pop("opener", self.opener),
            sleeper=lambda _: None,
            **kwargs,
        )
        c.robots = urllib.robotparser.RobotFileParser()
        c.robots.parse(["User-agent: *", "Disallow: /wp/wp-admin/"])
        return c

    def test_public_form_pagination_allowed_app_api_media_rejected(self):
        self.assertTrue(
            allowed("https://bunbun-fishing.com/fishing/page/34/?species_cat%5B0%5D=90")
        )
        self.assertTrue(
            matching_index(
                "https://bunbun-fishing.com/fishing/page/34/?species_cat%5B0%5D=90", "herabuna"
            )
        )
        for url in (
            "https://bunbun-fishing.com/wp-json/wp/v2/fishing",
            "https://bunbun-fishing.com/app/",
            "https://else.example/fishing/123/",
            "http://bunbun-fishing.com/fishing/123/",
            "https://bunbun-fishing.com/fishing/?species_cat%5B%5D=99999",
            "https://bunbun-fishing.com/fishing/?name=PRIVATE",
            "https://bunbun-fishing.com/image.jpg",
        ):
            self.assertFalse(allowed(url))

    def test_cache_resume_and_sha_verification(self):
        c = self.collector()
        url = "https://bunbun-fishing.com/fishing/123/"
        c.get(url)
        self.collector().get(url)
        self.assertEqual(self.calls, [url])
        asset = c.state["assets"][url]
        (self.root / asset["path"]).write_bytes(b"changed")
        with self.assertRaises(ValueError):
            self.collector().get(url)

    def test_budget_and_sequential_delay_enforced(self):
        c = self.collector(max_html=1)
        c.get("https://bunbun-fishing.com/fishing/123/")
        with self.assertRaises(HaltCollection):
            c.get("https://bunbun-fishing.com/fishing/124/")
        self.assertEqual(len(self.calls), 1)
        for kwargs in ({"delay": 0.5}, {"max_html": 101}, {"max_bytes": 10000001}):
            with self.assertRaises(ValueError):
                self.collector(**kwargs)

    def test_host_access_halt_persists_without_bypass(self):
        def deny(req, timeout):
            self.calls.append(req.full_url)
            raise urllib.error.HTTPError(req.full_url, 429, "limited", {}, None)

        c = self.collector(opener=deny)
        with self.assertRaises(HaltCollection):
            c.get("https://bunbun-fishing.com/fishing/123/")
        with self.assertRaises(HaltCollection):
            self.collector().get("https://bunbun-fishing.com/fishing/124/")
        self.assertEqual(len(self.calls), 1)

    def test_robots_checked_before_fetch(self):
        c = self.collector()
        c.robots = None
        with self.assertRaises(HaltCollection):
            c.get("https://bunbun-fishing.com/fishing/123/")
        self.assertEqual(self.calls, [])

    def test_visible_policy_not_dynamic_script_variation(self):
        self.assertEqual(
            visible(b"<head><script>nonceA</script></head><p>same terms</p>"),
            visible(b"<head><script>nonceB</script></head><p>same terms</p>"),
        )
        c = self.collector()
        c.policy()
        self.assertTrue(c.state["policy"]["/privacy/"]["same_reviewed_policy_text"])
        self.assertEqual(self.calls, [])

    def test_personal_scope_target_intention_and_pii_not_guessed(self):
        document = """<dl><dt>魚種</dt><dd>コイ／鯉 ブラックバス</dd><dt>数</dt><dd>2匹 3.5kg</dd>
<dt>釣行日</dt><dd>2026.11.16</dd><dt>スタッフ</dt><dd>PRIVATE_NAME</dd><dt>場所</dt><dd>PRIVATE_COORDINATES</dd></dl>
<div class="p-post_fishing__comment__body"><p>9時から13時まで4時間、一時間半ほど。</p></div>""".encode()
        card = describe(document, "https://bunbun-fishing.com/fishing/123/")
        self.assertEqual(card["fishing_date"], "2026-11-16")
        self.assertEqual(card["quantity_components"][0]["first"], 2)
        self.assertEqual(card["mass_components"][0]["first"], 3.5)
        self.assertEqual(card["time_expressions"][0]["start"], "09:00")
        self.assertEqual(card["duration_expressions"][1]["hours_as_written"], 1.5)
        self.assertEqual(
            card["target_intention_status"], "manual_review_required_species_field_not_goal"
        )
        self.assertNotIn("PRIVATE_NAME", str(card))
        self.assertNotIn("PRIVATE_COORDINATES", str(card))
        self.assertFalse(card["masks"]["independent_session_quota"])

    def test_missing_quantity_is_not_zero(self):
        card = describe(
            "<dl><dt>魚種</dt><dd>ワカサギ</dd></dl>".encode(),
            "https://bunbun-fishing.com/fishing/123/",
        )
        self.assertFalse(card["possible_zero_component"])
        self.assertEqual(card["quantity_components"], [])

    def test_approximate_and_bounded_counts_not_exact_points(self):
        for value, kind in (
            ("約20匹", "approximate"),
            ("30匹以上", "bound"),
            ("10枚〜20枚", "range"),
        ):
            card = describe(
                ("<dl><dt>数</dt><dd>" + value + "</dd></dl>").encode(),
                "https://bunbun-fishing.com/fishing/123/",
            )
            self.assertEqual(card["quantity_components"][0]["kind"], kind)

    def test_readonly_cache_rebuild_does_not_fetch(self):
        url = "https://bunbun-fishing.com/fishing/123/"
        c = self.collector()
        c.get(url)
        c.state["cards"] = {url: {"discovered_category": "herabuna"}}
        c.save()
        cards, audit, assets = load_candidate_cache(
            self.root, seed_root=self.seed_root, seed_catalogue=self.catalogue
        )
        self.assertEqual(len(cards), 1)
        self.assertEqual(len(assets), 1)
        self.assertEqual(audit["quota_added"], 0)
        self.assertEqual(self.calls, [url])

    def test_visible_terms_change_halts_host_before_report_request(self):
        c = self.collector()
        changed = b"<p>new restriction</p>"
        path = self.root / "changed-privacy.html"
        path.write_bytes(changed)
        url = "https://bunbun-fishing.com/privacy/"
        c.state["assets"][url] = {
            "path": path.name,
            "url": url,
            "bytes": len(changed),
            "sha256": sha(changed),
        }
        c.save()
        with self.assertRaises(HaltCollection):
            c.policy()
        self.assertEqual(c.state["host_halt"], "policy_text_changed")
        with self.assertRaises(HaltCollection):
            c.get("https://bunbun-fishing.com/fishing/123/")
        self.assertEqual(self.calls, [])

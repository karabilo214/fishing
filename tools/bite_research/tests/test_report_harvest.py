"""Bounded snapshot collection must respect source robots and preserve resume integrity."""

import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.report_harvest import BASE, harvest, listing_url, next_listing


class ReportHarvestTests(unittest.TestCase):
    def test_only_same_origin_observed_listing_paths_are_followed(self):
        self.assertTrue(listing_url(BASE + "/tidings/"))
        self.assertFalse(listing_url("https://other.example/tidings/"))
        self.assertFalse(listing_url(BASE + "/users/profile/1/"))
        self.assertFalse(listing_url(BASE + "/tidings/?sort=rating"))
        html = '<a href="/tidings/page2/">next</a><a href="https://other.example/">bad</a>'
        self.assertEqual(next_listing(html, 1), BASE + "/tidings/page2/")
        self.assertIsNone(next_listing(html, 2))

    def test_resume_uses_verified_cache_and_retains_checkpoint(self):
        calls = []

        def getter(url, cap):
            calls.append(url)
            if url.endswith("robots.txt"):
                return b"User-agent: *\nDisallow: /users/"
            return (
                b'<a href="/tidings/page2/">next</a>'
                if url.endswith("/tidings/")
                else b"<p>last</p>"
            )

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            result = harvest(root, max_pages=2, max_bytes=1000, getter=getter, pause=lambda n: None)
            self.assertEqual(result["pages"], 2)
            calls.clear()
            harvest(root, max_pages=1, max_bytes=1000, getter=getter, pause=lambda n: None)
            self.assertEqual(calls, [BASE + "/robots.txt"])
            self.assertEqual(len(json.loads((root / "harvest.json").read_text())["assets"]), 2)
            (root / "page-001.html").write_text("changed")
            with self.assertRaises(ValueError):
                harvest(root, max_pages=2, max_bytes=1000, getter=getter, pause=lambda n: None)

    def test_disallowed_source_is_not_downloaded(self):
        calls = []

        def getter(url, cap):
            calls.append(url)
            return b"User-agent: *\nDisallow: /tidings/"

        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaises(ValueError):
                harvest(Path(directory), max_pages=2, max_bytes=1000, getter=getter)
        self.assertEqual(calls, [BASE + "/robots.txt"])

    def test_budget_failure_does_not_save_oversized_page(self):
        def getter(url, cap):
            return b"User-agent: *\nDisallow:" if url.endswith("robots.txt") else b"x" * 11

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            with self.assertRaises(ValueError):
                harvest(root, max_pages=1, max_bytes=10, getter=getter)
            self.assertFalse((root / "page-001.html").exists())

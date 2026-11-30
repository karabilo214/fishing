"""Reviewed forum facts remain partial, identity-bound and free of names and prose."""

import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.corpus_merge import unit
from tools.bite_research.eurasia_new_sessions import load_batch, normalize, posts


def document(body="PRIVATE NARRATIVE", author="PRIVATE AUTHOR"):
    return (
        '<div class="post"><div class="posttop"><div class="username">'
        + author
        + '</div><div class="date">02.04.2017, 10:30</div></div>'
        + '<div class="posttext">'
        + body
        + "</div></div><hr />"
    )


def annotation(post, **changes):
    return {
        "asset_path": "april.html",
        "post_ordinal": 0,
        "source_body_sha256": post["source_body_sha256"],
        "review_id": "one-outing",
        "date_basis": "fishing_date_not_explicit",
        "catch_scope": "author",
        "reported_total_count": 0,
        **changes,
    }


class EurasiaNewSessionsTests(unittest.TestCase):
    def test_date_of_publication_does_not_become_date_of_fishing(self):
        source_posts = list(posts(document()))
        row = normalize(
            {"path": "april.html", "url": "https://example.org/archive"},
            source_posts,
            [annotation(source_posts[0])],
            unit,
        )[0]
        self.assertIsNone(row["local_date"])
        self.assertEqual(row["context"]["published_local_datetime"], "2017-04-02T10:30:00")
        self.assertEqual(row["outcomes"]["reported_catches"]["reported_total_count"], 0)
        self.assertIsNone(row["effort"])
        self.assertFalse(row["rate_ready"])
        self.assertNotIn("PRIVATE", json.dumps(row))

    def test_partial_party_report_is_not_split_into_synthetic_individuals(self):
        source_posts = list(posts(document()))
        rows = normalize(
            {"path": "april.html", "url": "https://example.org/archive"},
            source_posts,
            [
                annotation(
                    source_posts[0],
                    catch_scope="party",
                    reported_total_count=None,
                    reported_mass_kg=2,
                    mass_precision="approximate",
                    reported_window_seconds=3600,
                )
            ],
            unit,
        )
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["context"]["catch_scope"], "party")
        self.assertEqual(rows[0]["context"]["mass_precision"], "approximate")
        self.assertIsNone(rows[0]["outcomes"]["reported_catches"]["reported_total_count"])
        self.assertEqual(rows[0]["target_taxa"], [])

    def test_changed_post_cannot_reuse_old_fact_review(self):
        old = list(posts(document()))
        changed = list(posts(document(body="CHANGED SOURCE")))
        with self.assertRaises(ValueError):
            normalize({"path": "april.html"}, changed, [annotation(old[0])], unit)

    def test_zero_bites_does_not_create_an_explicit_zero_catch(self):
        source_posts = list(posts(document()))
        row = normalize(
            {"path": "april.html", "url": "https://example.org/archive"},
            source_posts,
            [annotation(source_posts[0], reported_total_count=None, reported_bite_count=0)],
            unit,
        )[0]
        self.assertEqual(row["outcomes"]["reported_bite_count"], 0)
        self.assertIsNone(row["outcomes"]["reported_catches"]["reported_total_count"])

    def test_conflicting_counts_bad_mass_and_unsupported_date_fail(self):
        source_posts = list(posts(document()))
        for changes in [
            {"catches": [{"source_taxon": "roach", "reported_count": 1}]},
            {"reported_total_count": -1},
            {"reported_window_seconds": 0},
            {"reported_mass_kg": float("nan"), "mass_precision": "approximate"},
            {"fishing_local_date": "2017-04-02"},
        ]:
            with self.subTest(changes=list(changes)):
                with self.assertRaises(ValueError):
                    normalize(
                        {"path": "april.html"},
                        source_posts,
                        [annotation(source_posts[0], **changes)],
                        unit,
                    )

    def test_all_source_bytes_and_annotation_paths_are_verified(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data = document().encode("cp1251")
            (root / "april.html").write_bytes(data)
            asset = {
                "path": "april.html",
                "url": "https://example.org/archive",
                "bytes": len(data),
                "sha256": hashlib.sha256(data).hexdigest(),
                "role": "forum_archive",
            }
            record = annotation(list(posts(document()))[0])
            catalogue = root / "catalogue.json"
            spec = {
                "assets": [asset],
                "reviewed_reports": [record],
                "download_budget_bytes": 10000,
                "attribution": "Test source",
            }
            catalogue.write_text(json.dumps(spec))
            with patch("tools.bite_research.eurasia_new_sessions.CATALOGUE", catalogue):
                rows, audit, _ = load_batch(root, unit)
                self.assertEqual(len(rows), 1)
                self.assertEqual(audit["quota_added"], 0)
                self.assertEqual(audit["archived_posts"], 1)
                spec["reviewed_reports"][0]["asset_path"] = "not-pinned.html"
                catalogue.write_text(json.dumps(spec))
                with self.assertRaises(ValueError):
                    load_batch(root, unit)
                spec["reviewed_reports"][0]["asset_path"] = "april.html"
                catalogue.write_text(json.dumps(spec))
                (root / "april.html").write_bytes(b"changed")
                with self.assertRaises(ValueError):
                    load_batch(root, unit)

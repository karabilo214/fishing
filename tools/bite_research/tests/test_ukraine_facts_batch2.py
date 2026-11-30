"""Partial stages, source calendars and party reports must not inflate whole-trip outcomes."""

import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.corpus_merge import unit
from tools.bite_research.eurasia_new_sessions import posts
from tools.bite_research.ukraine_facts_batch2 import catch_facts, load_batch, supplements


def fixture(root, **changes):
    document = (
        '<div class="post"><div class="posttop"><div class="username">PRIVATE AUTHOR</div>'
        '<div class="date">03.04.2017, 12:00</div></div>'
        '<div class="posttext">PRIVATE NARRATIVE</div></div><hr />'
    )
    data = document.encode("cp1251")
    (root / "april.html").write_bytes(data)
    asset = {
        "path": "april.html",
        "url": "https://example.org/archive",
        "bytes": len(data),
        "sha256": hashlib.sha256(data).hexdigest(),
        "role": "forum_archive",
    }
    post = next(posts(document))
    annotation = {
        "asset_path": "april.html",
        "post_ordinal": 0,
        "source_body_sha256": post["source_body_sha256"],
        "review_id": "new-observation",
        "date_basis": "fishing_date_not_explicit",
        "catch_scope": "author",
        "reported_total_count": None,
        **changes,
    }
    catalogue = root / "batch.json"
    base = root / "base.json"
    catalogue.write_text(json.dumps({"assets": [asset], "reviewed_reports": [annotation]}))
    base.write_text(json.dumps({"assets": [asset], "reviewed_reports": []}))
    return catalogue, base


def read_fixture(root, catalogue, base):
    with (
        patch("tools.bite_research.ukraine_facts_batch2.CATALOGUE", catalogue),
        patch("tools.bite_research.ukraine_facts_batch2.BASE_CATALOGUE", base),
    ):
        return load_batch(root, unit)


class UkraineFactsBatch2Tests(unittest.TestCase):
    def test_early_zero_is_separate_from_positive_whole_report(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            catalogue, base = fixture(
                root,
                reported_total_count=3,
                catches=[{"source_taxon": "perch", "reported_count": 3}],
                partial_stage_count=0,
                partial_stage_scope="before_method_change",
            )
            rows, audit, assets = read_fixture(root, catalogue, base)
            self.assertEqual(rows[0]["outcomes"]["reported_catches"]["reported_total_count"], 3)
            self.assertEqual(rows[0]["outcomes"]["reported_partial_stage_count"], 0)
            self.assertEqual(audit["explicit_whole_report_zero"], 0)
            self.assertEqual(audit["partial_stage_zero_separate"], 1)
            self.assertEqual(assets, [])
            self.assertFalse(rows[0]["rate_ready"])
            self.assertNotIn("PRIVATE", json.dumps(rows))

    def test_multiple_outing_segments_are_not_generated_individual_sessions(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            catalogue, base = fixture(
                root,
                catch_scope="party",
                reported_session_segments=[
                    {"fishing_local_date": "2017-04-01", "catches": []},
                    {"fishing_local_date": "2017-04-02", "catches": []},
                ],
            )
            rows, audit, assets = read_fixture(root, catalogue, base)
            self.assertEqual(len(rows), 1)
            self.assertEqual(len(rows[0]["context"]["reported_session_segments"]), 2)
            self.assertIsNone(rows[0]["effort"])
            self.assertIsNone(rows[0]["local_date"])
            self.assertEqual(audit["reused_source_assets"], 1)
            self.assertEqual(audit["new_source_download_bytes"], 0)
            self.assertEqual(assets, [])

    def test_explicit_yesterday_is_checked_and_post_date_is_not_a_default(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            catalogue, base = fixture(
                root, fishing_local_date="2017-04-02", date_basis="explicit_yesterday"
            )
            rows, _, _ = read_fixture(root, catalogue, base)
            self.assertEqual(rows[0]["local_date"], "2017-04-02")
            spec = json.loads(catalogue.read_text())
            spec["reviewed_reports"][0]["fishing_local_date"] = "2017-04-03"
            catalogue.write_text(json.dumps(spec))
            with self.assertRaises(ValueError):
                read_fixture(root, catalogue, base)

    def test_same_post_cannot_be_recounted_with_a_new_review_identifier(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            catalogue, base = fixture(root)
            original = json.loads(base.read_text())
            original["reviewed_reports"] = [{"asset_path": "april.html", "post_ordinal": 0}]
            base.write_text(json.dumps(original))
            with self.assertRaises(ValueError):
                read_fixture(root, catalogue, base)
            original["reviewed_reports"] = []
            base.write_text(json.dumps(original))
            spec = json.loads(catalogue.read_text())
            spec["reviewed_reports"].append({**spec["reviewed_reports"][0], "review_id": "another"})
            catalogue.write_text(json.dumps(spec))
            with self.assertRaises(ValueError):
                read_fixture(root, catalogue, base)

    def test_bait_and_stomach_species_are_context_not_caught_fish(self):
        context, outcomes = supplements(
            {
                "source_bait_labels": ["rudd"],
                "stomach_content_taxa": ["roach"],
                "single_fish_masses": [
                    {"source_taxon": "pike", "value_kg": 1.5, "precision": "exact_reported"}
                ],
            }
        )
        self.assertEqual(context["source_bait_labels"], ["rudd"])
        self.assertEqual(context["stomach_content_taxa"], ["roach"])
        self.assertEqual(outcomes, {})

    def test_fate_bounds_ranges_and_invalid_values_are_checked(self):
        with self.assertRaises(ValueError):
            catch_facts([{"source_taxon": "roach", "reported_count": 2, "retained_count": 3}])
        with self.assertRaises(ValueError):
            catch_facts([{"source_taxon": "roach", "reported_count": None, "count_range": [6, 5]}])
        with self.assertRaises(ValueError):
            supplements({"reported_release_fraction_approximate": 90})
        with self.assertRaises(ValueError):
            supplements({"reported_fishing_depth_m": float("nan")})
        with self.assertRaises(ValueError):
            supplements({"partial_stage_count": 0})

    def test_raw_source_hash_is_verified_again_before_reusing_assets(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            catalogue, base = fixture(root)
            (root / "april.html").write_bytes(b"source changed")
            with self.assertRaises(ValueError):
                read_fixture(root, catalogue, base)

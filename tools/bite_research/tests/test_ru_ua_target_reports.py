"""Private target reviews stay pinned and do not manufacture sessions or species."""

import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.ru_ua_target_reports import CATALOGUE, fragment, load_batch, validate_facts


def factory(source, key, kind, region, waterbody, **values):
    return {
        "source_id": source,
        "unit_key": key,
        "kind": kind,
        "region": region,
        "waterbody_key": waterbody,
        **values,
    }


class TargetReportTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.catalogue = copy.deepcopy(json.loads(CATALOGUE.read_text()))
        self.document = "Фотоотчёт №2 Анонимный служебный маркер".encode()
        self.asset = {
            "path": "source.html",
            "bytes": len(self.document),
            "sha256": hashlib.sha256(self.document).hexdigest(),
            "url": "https://example.org/contest",
            "role": "original_report_source",
        }
        self.review = {
            "review_id": "test",
            "asset_path": "source.html",
            "source_url": self.asset["url"],
            "source_asset_sha256": self.asset["sha256"],
            "locator": "photo_report:2",
            "source_reviewed_fragment_sha256": hashlib.sha256(
                fragment(self.document, "photo_report:2").encode()
            ).hexdigest(),
            "explicit_target_labels": ["толстолобик"],
            "catch_scope": "author",
            "rights_status": "quarantine",
            "facts": {
                "target_profile": "silver_bighead_complex",
                "target_landed_count": 2,
                "reported_window_seconds": 25200,
                "local_date": None,
                "segments": [{"reported_count": 0}, {"reported_count": 2}],
                "target_lost_count": 1,
            },
        }

    def write(self, reports=None):
        (self.root / "source.html").write_bytes(self.document)
        data = json.dumps(reports or [self.review]).encode()
        (self.root / "review.json").write_bytes(data)
        self.catalogue["assets"] = [self.asset]
        self.catalogue["reviewed_reports_asset"] = {
            "path": "review.json",
            "bytes": len(data),
            "sha256": hashlib.sha256(data).hexdigest(),
        }
        path = self.root / "catalogue.json"
        path.write_text(json.dumps(self.catalogue))
        return path

    def test_conditional_common_profile_without_exact_species(self):
        records, audit, assets = load_batch(self.root, factory, self.write())
        self.assertEqual(len(records), 1)
        self.assertEqual(records[0]["target_taxa"], [])
        self.assertEqual(
            len(records[0]["context"]["conditional_target_profile"]["candidate_taxa"]), 3
        )
        self.assertFalse(records[0]["rate_ready"])
        self.assertEqual(audit["explicit_target_exact_count_clock_window_reports"], 1)
        self.assertEqual(audit["independent_quota_added"], 0)
        self.assertEqual(len(assets), 1)

    def test_source_and_annotation_tampering_rejected(self):
        path = self.write()
        (self.root / "source.html").write_bytes(b"changed")
        with self.assertRaises(ValueError):
            load_batch(self.root, factory, path)
        path = self.write()
        (self.root / "review.json").write_bytes(b"[]")
        with self.assertRaises(ValueError):
            load_batch(self.root, factory, path)

    def test_catch_only_does_not_create_target(self):
        self.review["explicit_target_labels"] = []
        self.review["facts"]["caught_profile"] = self.review["facts"].pop("target_profile")
        rows, audit, _ = load_batch(self.root, factory, self.write())
        self.assertIsNone(rows[0]["context"]["conditional_target_profile"])
        self.assertEqual(audit["explicit_target_reports_by_group"], {})

    def test_unqualified_amur_not_species(self):
        self.review["explicit_target_labels"] = ["амур"]
        self.review["facts"]["target_profile"] = "grass_carp"
        with self.assertRaises(ValueError):
            load_batch(self.root, factory, self.write())

    def test_partial_zero_lost_fish_and_segments_not_whole_zero_or_new_trips(self):
        rows, _, _ = load_batch(self.root, factory, self.write())
        facts = rows[0]["outcomes"]["reviewed_report_facts"]
        self.assertEqual(len(rows), 1)
        self.assertEqual(facts["target_landed_count"], 2)
        self.assertEqual(facts["target_lost_count"], 1)
        self.assertEqual(facts["segments"][0]["reported_count"], 0)
        self.assertIsNone(rows[0]["local_date"])

    def test_duplicate_report_not_new_unit(self):
        with self.assertRaises(ValueError):
            load_batch(self.root, factory, self.write([self.review, self.review]))

    def test_date_requires_basis_and_counts_are_not_booleans(self):
        with self.assertRaises(ValueError):
            validate_facts({"local_date": "2025-07-01"})
        with self.assertRaises(ValueError):
            validate_facts({"target_landed_count": True})

"""Pilot keeps shared outings, partial zeros and hire-time scope explicit."""

import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.bunbun_targets import CATALOGUE, fields, load_batch


def factory(source, key, kind, region, waterbody, **values):
    return {
        "source_id": source,
        "unit_key": key,
        "kind": kind,
        "region": region,
        "waterbody_key": waterbody,
        **values,
    }


class BunbunTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.document = """<dl><div><dt>魚種</dt><dd><a>ワカサギ</a></dd></div>
<dt>数</dt><dd>93匹</dd><dt>釣行日</dt><dd>2025.11.16</dd>
<dt>スタッフ</dt><dd>PRIVATE_STAFF</dd><dt>場所</dt><dd>PRIVATE_POSITION</dd></dl>""".encode()
        self.catalogue = copy.deepcopy(json.loads(CATALOGUE.read_text()))
        self.review = {
            "report_id": "123",
            "asset_path": "report.html",
            "source_fields_sha256": hashlib.sha256(
                json.dumps(fields(self.document), sort_keys=True, ensure_ascii=False).encode()
            ).hexdigest(),
            "fishing_date": "2025-11-16",
            "personal_catch_count": 93,
            "explicit_target_label": "ワカサギ",
            "explicit_target_basis": "manual_directed_outing_review",
            "waterbody_key": "JP:public_coarse_lake",
            "shared_outing_cluster": "shared-one",
            "whole_reported_window_seconds": None,
            "boat_rental_duration_seconds": 12600,
            "reported_active_duration_bound": {"comparison": "greater_than", "seconds": 10800},
        }

    def write(self, reviews=None):
        (self.root / "report.html").write_bytes(self.document)
        payload = json.dumps(reviews or [self.review]).encode()
        (self.root / "review.json").write_bytes(payload)
        source = self.catalogue["bunbun_pilot"]
        source["assets"] = [
            {
                "path": "report.html",
                "bytes": len(self.document),
                "sha256": hashlib.sha256(self.document).hexdigest(),
                "url": "https://example.org/fishing/123",
            }
        ]
        source["annotations"] = {
            "path": "review.json",
            "bytes": len(payload),
            "sha256": hashlib.sha256(payload).hexdigest(),
        }
        path = self.root / "catalogue.json"
        path.write_text(json.dumps(self.catalogue))
        return path

    def test_rental_duration_does_not_become_active_effort_or_whole_window(self):
        rows, audit, _ = load_batch(self.root, factory, self.write())
        masks = rows[0]["context"]["use_masks"]
        self.assertTrue(masks["rental_duration_description"])
        self.assertFalse(masks["whole_reported_count_time_association"])
        self.assertFalse(masks["individual_active_person_hour_cpue"])
        self.assertEqual(audit["whole_count_time_reports"], 0)

    def test_goal_requires_manual_intention_review(self):
        self.review.pop("explicit_target_basis")
        with self.assertRaises(ValueError):
            load_batch(self.root, factory, self.write())
        self.review["explicit_target_label"] = None
        rows, _, _ = load_batch(self.root, factory, self.write())
        self.assertEqual(rows[0]["target_taxa"], [])
        self.assertEqual(rows[0]["outcomes"]["personal_catch_count"], 93)

    def test_partial_stage_zero_not_whole_zero(self):
        self.review["partial_stages"] = [
            {"landed_count": 0, "reported_duration_approximate_seconds": 5400}
        ]
        rows, audit, _ = load_batch(self.root, factory, self.write())
        self.assertEqual(audit["partial_stage_zero_reports"], 1)
        self.assertEqual(audit["whole_catch_zero_reports"], 0)
        self.assertEqual(rows[0]["outcomes"]["personal_catch_count"], 93)

    def test_shared_outing_keeps_personal_rows_correlated(self):
        other = copy.deepcopy(self.review)
        other["report_id"] = "124"
        rows, audit, _ = load_batch(self.root, factory, self.write([self.review, other]))
        self.assertEqual(len(rows), 2)
        self.assertEqual(audit["distinct_reported_outing_clusters"], 1)
        self.assertEqual(audit["quota_added"], 0)

    def test_source_private_fields_not_exported_and_date_not_post_time(self):
        rows, _, _ = load_batch(self.root, factory, self.write())
        self.assertNotIn("PRIVATE_STAFF", str(rows))
        self.assertNotIn("PRIVATE_POSITION", str(rows))
        self.assertEqual(rows[0]["local_date"], "2025-11-16")

    def test_source_or_count_tampering_rejected(self):
        path = self.write()
        (self.root / "report.html").write_bytes(b"changed")
        with self.assertRaises(ValueError):
            load_batch(self.root, factory, path)
        self.review["personal_catch_count"] = 3
        with self.assertRaises(ValueError):
            load_batch(self.root, factory, self.write())

    def test_duplicate_report_not_additional_session(self):
        with self.assertRaises(ValueError):
            load_batch(self.root, factory, self.write([self.review, self.review]))

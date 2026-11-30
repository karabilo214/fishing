"""Pinned staff reports preserve personal zeros, party ranges and clock scope."""

import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.kishinami_targets import CATALOGUE, fields, fishing_day, load_batch, window


def factory(source, key, kind, region, waterbody, **values):
    return {
        "source_id": source,
        "unit_key": key,
        "kind": kind,
        "region": region,
        "waterbody_key": waterbody,
        **values,
    }


class KishinamiTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.document = """<title>Publication date 2026-11-30</title>
<div class="co_box_s"><div><span>釣行日</span>2026年2月22日（日）<br>8:00～13:00</div></div>
<div class="co_box_s"><span>場所</span>桧原湖</div>
<div class="co_box_s"><span>釣り人</span>PRIVATE_PERSON</div>
<div class="co_box_s"><span>釣種</span>ワカサギ</div>
<div class="co_box_s"><span>釣果</span>【スタッフ】0匹 お客様3人 20〜40匹</div>
<div class="co_box_s"><span>タックル</span>one rod</div>""".encode()
        self.catalogue = copy.deepcopy(json.loads(CATALOGUE.read_text()))
        self.source = fields(self.document)
        self.review = {
            "report_id": "123",
            "asset_path": "report.html",
            "structured_fields_sha256": hashlib.sha256(
                json.dumps(self.source, sort_keys=True, ensure_ascii=False).encode()
            ).hexdigest(),
            "fishing_date": "2026-02-22",
            "reported_window": window(self.source["釣行日"]),
            "target_profile": "wakasagi",
            "personal_target_count": 0,
            "waterbody_key": "JP:Lake_Hibara",
            "method": "wakasagi_bait_rod",
            "other_outcomes": [{"scope": "other_party_three_people", "count_range": [20, 40]}],
        }

    def write(self, reviews=None):
        (self.root / "report.html").write_bytes(self.document)
        data = json.dumps(reviews or [self.review]).encode()
        (self.root / "facts.json").write_bytes(data)
        self.catalogue["assets"] = [
            {
                "path": "report.html",
                "bytes": len(self.document),
                "sha256": hashlib.sha256(self.document).hexdigest(),
                "url": "https://example.org/result/123",
            }
        ]
        self.catalogue["annotations"] = {
            "path": "facts.json",
            "bytes": len(data),
            "sha256": hashlib.sha256(data).hexdigest(),
        }
        path = self.root / "catalogue.json"
        path.write_text(json.dumps(self.catalogue))
        return path

    def test_personal_zero_not_boat_total_and_no_party_split(self):
        rows, audit, assets = load_batch(self.root, factory, self.write())
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["outcomes"]["personal_target_count"], 0)
        self.assertEqual(
            rows[0]["outcomes"]["additional_reported_outcomes"][0]["count_range"], [20, 40]
        )
        self.assertEqual(audit["groups"]["planktivores"]["personal_zero_reports"], 1)
        self.assertFalse(rows[0]["rate_ready"])
        self.assertEqual(len(assets), 1)
        self.assertNotIn("PRIVATE_PERSON", json.dumps(rows))

    def test_fishing_day_not_publication_day(self):
        rows, _, _ = load_batch(self.root, factory, self.write())
        self.assertEqual(rows[0]["local_date"], "2026-02-22")
        self.assertEqual(rows[0]["context"]["reported_window"]["seconds"], 18000)
        self.assertIsNone(rows[0]["context"]["active_effort_seconds"])

    def test_party_outcome_does_not_make_personal_count(self):
        self.review["personal_target_count"] = None
        rows, audit, _ = load_batch(self.root, factory, self.write())
        self.assertIsNone(rows[0]["outcomes"]["personal_target_count"])
        self.assertEqual(audit["groups"]["planktivores"]["personal_count_reports"], 0)

    def test_count_and_target_need_reviewed_source_support(self):
        self.review["personal_target_count"] = 99
        with self.assertRaises(ValueError):
            load_batch(self.root, factory, self.write())
        self.review["personal_target_count"] = 0
        self.review["target_profile"] = "ayu"
        with self.assertRaises(ValueError):
            load_batch(self.root, factory, self.write())

    def test_tampering_and_duplicate_report_rejected(self):
        path = self.write()
        (self.root / "report.html").write_bytes(b"changed")
        with self.assertRaises(ValueError):
            load_batch(self.root, factory, path)
        with self.assertRaises(ValueError):
            load_batch(self.root, factory, self.write([self.review, self.review]))

    def test_missing_and_invalid_clocks_not_imputed(self):
        self.assertIsNone(window("2026年11月2日（月）"))
        self.assertIsNone(fishing_day("2026.11.02"))
        self.assertEqual(window("2026年9月28日(月)13:00~16:00")["seconds"], 10800)
        with self.assertRaises(ValueError):
            window("23:00〜01:00")
        with self.assertRaises(ValueError):
            window("08:00〜25:00")

    def test_changed_field_review_not_silently_accepted(self):
        self.review["structured_fields_sha256"] = "0" * 64
        with self.assertRaises(ValueError):
            load_batch(self.root, factory, self.write())

import copy
import json
import unittest
from pathlib import Path

from tools.bite_research.katsuki_country_review import attach_review


class CountryReviewTests(unittest.TestCase):
    def setUp(self):
        self.review = json.loads(
            (Path(__file__).parents[1] / "katsuki_country_review_20261201.json").read_text()
        )
        self.row = {
            "source_id": "katsuki_ayu_cached",
            "unit_key": "test",
            "country": None,
            "region": "Unresolved",
            "outcomes": {"count": 12},
            "effort": 18000,
            "rate_ready": True,
            "context": {
                "source_river_label": "名張川",
                "source_sha256": self.review["canonical_source_assets"][0]["sha256"],
                "coordinates": None,
                "actor_hmac_private": "privatecluster",
                "clock_intervals": [1, 2],
            },
        }

    def test_only_country_reference_and_semantics_unchanged(self):
        original = copy.deepcopy(self.row)
        out = attach_review([self.row])[0]
        self.assertEqual(self.row, original)
        self.assertEqual(out["country"], "JP")
        self.assertEqual(out["region"], "Eurasia")
        for field in ("outcomes", "effort", "rate_ready"):
            self.assertEqual(out[field], original[field])
        self.assertIsNone(out["context"]["coordinates"])
        self.assertIsNone(out["context"]["katsuki_country_reference"]["official_waterbody_id"])
        self.assertEqual(
            out["context"]["katsuki_country_reference"]["spatial_role"],
            "river_name_reference_not_angler_position",
        )

    def test_nonjp_late_conflict_atomic(self):
        rows = [copy.deepcopy(self.row), {**copy.deepcopy(self.row), "country": "US"}]
        original = copy.deepcopy(rows)
        with self.assertRaises(ValueError):
            attach_review(rows)
        self.assertEqual(rows, original)

    def test_ambiguous_alias_unknown_and_other_source_unchanged(self):
        a = copy.deepcopy(self.row)
        a["context"]["source_river_label"] = "長瀬川"
        b = {**copy.deepcopy(self.row), "source_id": "other"}
        self.assertEqual(attach_review([a, b]), [a, b])

    def test_source_pin_required_and_duplicate_overlay_rejected(self):
        bad = copy.deepcopy(self.row)
        bad["context"]["source_sha256"] = "bad"
        with self.assertRaises(ValueError):
            attach_review([bad])
        with self.assertRaises(ValueError):
            attach_review(attach_review([self.row]))

    def test_private_fact_shape_supported(self):
        raw = {
            "source_id": "katsuki_ayu_cached",
            "source_sha256": self.row["context"]["source_sha256"],
            "source_river_label": "青蓮寺川",
            "reported_count": 2,
            "local_date": None,
        }
        out = attach_review([raw])[0]
        self.assertEqual(out["country"], "JP")
        self.assertIsNone(out["local_date"])
        self.assertEqual(out["reported_count"], 2)


if __name__ == "__main__":
    unittest.main()

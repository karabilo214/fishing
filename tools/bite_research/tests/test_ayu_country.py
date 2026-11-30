import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.ayu_country import attach


class CountryReviewTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        raw = b"primary reference"
        (self.root / "source.html").write_bytes(raw)
        self.review = self.root / "review.json"
        self.review.write_text(
            json.dumps(
                {
                    "source_id": "diary",
                    "raw_root": ".",
                    "country": "JP",
                    "region": "Eurasia",
                    "exact_single_river_labels": ["Nagara"],
                    "raw_asset": {
                        "path": "source.html",
                        "bytes": len(raw),
                        "sha256": hashlib.sha256(raw).hexdigest(),
                    },
                }
            )
        )

    def row(self, **updates):
        return dict(
            source_id="diary",
            kind="angling_session",
            country=None,
            region="Unresolved",
            rate_ready=True,
            context={"source_waterbody_label": "Nagara", "coordinates": None},
            **updates,
        )

    def test_country_only_idempotent_and_no_point_or_time_inference(self):
        rows = [self.row()]
        audit = attach(rows, self.root, self.review)
        self.assertEqual(audit["rate_ready_country_context_units"], 1)
        self.assertEqual(rows[0]["country"], "JP")
        self.assertEqual(rows[0]["region"], "Eurasia")
        self.assertIsNone(rows[0]["context"]["coordinates"])
        self.assertNotIn("timezone", rows[0]["context"])
        before = copy.deepcopy(rows)
        attach(rows, self.root, self.review)
        self.assertEqual(rows, before)

    def test_compound_unknown_and_other_provider_not_guessed(self):
        rows = [self.row() for _ in range(3)]
        rows[0]["context"]["source_waterbody_label"] = "Nagara / Other"
        rows[1]["source_id"] = "other"
        rows[2]["kind"] = "non_fishing_diary_entry"
        before = copy.deepcopy(rows)
        self.assertEqual(attach(rows, self.root, self.review)["country_context_units"], 0)
        self.assertEqual(rows, before)

    def test_pin_failure_and_geography_conflict_are_atomic(self):
        rows = [self.row(), self.row()]
        rows[1]["country"] = "US"
        before = copy.deepcopy(rows)
        with self.assertRaises(ValueError):
            attach(rows, self.root, self.review)
        self.assertEqual(rows, before)
        (self.root / "source.html").write_bytes(b"changed")
        with self.assertRaises(ValueError):
            attach(rows[:1], self.root, self.review)
        self.assertEqual(rows, before)

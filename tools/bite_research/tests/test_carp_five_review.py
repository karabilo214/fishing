import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.carp_five_review import load_review


class CarpReviewTests(unittest.TestCase):
    def test_external_root_verified_and_no_shared_mutation(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data = b"public report fixture"
            (root / "report.html").write_bytes(data)
            registry = root / "review.json"
            registry.write_text(
                json.dumps(
                    {
                        "assets": [
                            {
                                "path": "report.html",
                                "bytes": len(data),
                                "sha256": hashlib.sha256(data).hexdigest(),
                            }
                        ],
                        "facts": [{"count": None, "lower_bound": 2}],
                    }
                )
            )
            result = load_review(root, registry)
            result[0]["count"] = 2
            self.assertIsNone(load_review(root, registry)[0]["count"])
            (root / "report.html").write_bytes(b"changed")
            with self.assertRaises(ValueError):
                load_review(root, registry)

    def test_reviewed_source_contract(self):
        path = Path(__file__).parents[1] / "carp_five_review_20261130.json"
        d = json.loads(path.read_text())
        self.assertEqual(len(d["facts"]), 5)
        self.assertLessEqual(d["total_new_bytes"], 500000)
        self.assertTrue(d["selection"]["selection_before_fetch"])
        self.assertEqual(sum(x["reported_whole_clock_seconds"] is not None for x in d["facts"]), 1)
        for row in d["facts"]:
            self.assertIsNone(row["reported_catch_count"])
            self.assertFalse(row["quota_eligible"])
            self.assertTrue(row["lower_bound_not_whole_total"])
        self.assertEqual(d["facts"][0]["landed_carp_lower_bound"], 1)
        self.assertEqual(d["facts"][4]["landed_carp_lower_bound"], 9)


if __name__ == "__main__":
    unittest.main()

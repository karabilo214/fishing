"""Full participant tables must not become basket, round or winner-only sessions."""

import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.corpus_merge import unit
from tools.bite_research.marukyu_competitions import EVENT, load_batch, parse_summary, prepare


def table(round_number=1):
    values = "9.00 2.00 0.00 10.00" if round_number == 1 else "9.00 2.00 10.00"
    block = 1 if round_number == 1 else 16
    return "\n".join(f"{i} {2000 + i} PRIVATE NAME {block}-{i} {values}" for i in range(1, 42))


class CompetitionTests(unittest.TestCase):
    def test_pinned_loader_preserves_participant_grain_and_rights_guard(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            assets = []
            for name in ["marukyu-konan.html", "konan-round1.pdf", "konan-round2.pdf"]:
                data = name.encode()
                (root / name).write_bytes(data)
                assets.append(
                    {"path": name, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}
                )
            manifest = root / "catalogue.json"
            manifest.write_text(
                json.dumps(
                    {
                        "budget_bytes": 10000,
                        "candidates": [
                            {
                                "source_id": EVENT,
                                "source_url": "https://example.test",
                                "assets": assets,
                            }
                        ],
                    }
                )
            )
            with (
                patch("tools.bite_research.marukyu_competitions.CATALOGUE", manifest),
                patch(
                    "tools.bite_research.marukyu_competitions.pdf_text",
                    side_effect=[table(), table(2)],
                ) as extract,
            ):
                rows, audit, inventory = load_batch(root, unit)
                self.assertEqual(len(rows), 41)
                self.assertEqual(audit["round_outcomes"], 82)
                self.assertTrue(all(not r["rate_ready"] for r in rows))
                self.assertEqual(len(inventory), 3)
                self.assertIn("permission_required", rows[0]["context"]["rights_status"])
                extract.reset_mock()
                (root / "konan-round1.pdf").write_bytes(b"changed")
                with self.assertRaises(ValueError):
                    load_batch(root, unit)
                extract.assert_not_called()

    def test_two_rounds_one_participant_cluster(self):
        rows, audit = prepare(table(), table(2))
        self.assertEqual(len(rows), 41)
        self.assertEqual(audit["round_outcomes"], 82)
        self.assertEqual(audit["event_clusters"], 1)
        self.assertEqual(audit["quota_added"], 0)
        self.assertEqual(len(rows[0]["round_outcomes"]), 2)

    def test_names_registration_and_address_not_exported(self):
        rows, _ = prepare(table(), table(2))
        encoded = json.dumps(rows)
        self.assertNotIn("PRIVATE", encoded)
        self.assertNotIn('"2001"', encoded)
        self.assertEqual(rows[0]["target_taxa"], [])

    def test_published_score_retained_without_basket_sum_or_tare_guess(self):
        rows, _ = prepare(table(), table(2))
        score = rows[0]["round_outcomes"][0]["source_competition_score_mass_kg"]
        self.assertEqual(score, "10.00")

    def test_block_table_repeat_not_new_observation(self):
        repeated = "\n1 1-1 2001 PRIVATE NAME 10.00"
        result = parse_summary(table() + repeated, round_number=1)
        self.assertEqual(len(result), 41)

    def test_winner_only_table_rejected(self):
        with self.assertRaises(ValueError):
            parse_summary(table().splitlines()[0], round_number=1)

    def test_duplicate_registration_rejected(self):
        with self.assertRaises(ValueError):
            parse_summary(table() + "\n" + table().splitlines()[0], round_number=1)

    def test_different_round_participants_rejected(self):
        with self.assertRaises(ValueError):
            prepare(table(), table(2).replace("2001", "2099"))

    def test_unexpected_column_count_rejected(self):
        with self.assertRaises(ValueError):
            parse_summary(table().replace("0.00 10.00", "10.00"), round_number=1)

    def test_missing_rank_rejected(self):
        with self.assertRaises(ValueError):
            parse_summary(table().replace("41 2041", "40 2041"), round_number=1)


if __name__ == "__main__":
    unittest.main()

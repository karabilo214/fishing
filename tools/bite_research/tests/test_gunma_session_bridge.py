import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.gunma_session_bridge import load_batch


def factory(source, report_id, kind, region, waterbody, **kwargs):
    return dict(
        source=source, report_id=report_id, kind=kind, region=region, waterbody=waterbody, **kwargs
    )


class BridgeTests(unittest.TestCase):
    def test_external_verified_cohort_preserves_partial_dates_and_effort(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)

            def pin(name, body, kind):
                data = body.encode()
                (root / name).write_bytes(data)
                return {
                    "path": name,
                    "bytes": len(data),
                    "sha256": hashlib.sha256(data).hexdigest(),
                    "url": "https://example.test/" + name,
                    "kind": kind,
                }

            exact = pin(
                "exact",
                "<h2>鮎釣り記録まとめ</h2><p>1回目:2024年6月1日:0匹:2時間(10時~12時):神流川</p>",
                "exact",
            )
            partial = pin(
                "partial", "<h2>記録</h2><p>1回目:2023年6月中旬:2匹:約3時間:神流川</p>", "partial"
            )
            other = pin(
                "other",
                "<h2>鮎釣り記録まとめ</h2><p>1回目:2025年6月1日:1匹:1時間(10時~11時)</p>",
                "exact",
            )
            bio = pin("bio", "official biology", "biology")
            cp = root / "canonical.json"
            cp.write_text(
                json.dumps({"source_assets": [exact, other, partial], "biology_asset": bio})
            )
            bp = root / "bridge.json"
            bp.write_text(
                json.dumps(
                    {
                        "canonical_registry_sha256": hashlib.sha256(cp.read_bytes()).hexdigest(),
                        "expected_rows": 3,
                    }
                )
            )
            rows, audit, inventory = load_batch(
                root, factory, registry_path=bp, canonical_registry_path=cp
            )
            self.assertEqual(len(rows), 3)
            self.assertEqual(len(inventory), 3)
            self.assertEqual(audit["rate_ready_units"], 3)
            self.assertIsNone(rows[2]["local_date"])
            self.assertEqual(rows[2]["effort"], 10800)
            self.assertEqual(rows[2]["effort_unit"], "source_reported_elapsed_seconds")
            self.assertEqual(rows[2]["target_group_override"], "herbivores")
            self.assertIsNone(rows[1]["target_group_override"])
            self.assertEqual(rows[0]["outcomes"]["reported_catches"]["reported_total_count"], 0)
            self.assertIsNone(rows[0]["outcomes"]["reported_catches"]["landed_natural_count"])
            self.assertFalse(rows[0]["context"]["product_export_enabled"])
            (root / "bio").write_bytes(b"corrupt")
            with self.assertRaises(ValueError):
                load_batch(root, factory, registry_path=bp, canonical_registry_path=cp)


if __name__ == "__main__":
    unittest.main()

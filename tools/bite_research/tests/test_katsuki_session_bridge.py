import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.katsuki_ayu_pilot import HEADER
from tools.bite_research.katsuki_session_bridge import load_batch


def factory(source, key, kind, region, waterbody, **values):
    return dict(
        source_id=source, unit_key=key, kind=kind, region=region, waterbody=waterbody, **values
    )


class BridgeTests(unittest.TestCase):
    def test_external_root_nominal_effort_unknowns_privacy_and_pins(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            cache = root / "cache"
            cache.mkdir()
            rows = [
                HEADER,
                [
                    "7/1",
                    "名張川",
                    "PRIVATEPOINT",
                    "9時～12時",
                    "12匹",
                    "15～20",
                    "PRIVATEADDR",
                    "PRIVATEPERSON氏",
                    "PRIVATEPROSE",
                ],
                ["7/2", "名張川", "", "午前中", "4匹", "", "", "PRIVATEPERSON氏", ""],
            ]
            raw = (
                "<p>2006 あゆ情報</p><table>"
                + "".join("<tr>" + "".join("<td>" + c + "</td>" for c in r) + "</tr>" for r in rows)
                + "</table>"
            ).encode("cp932")
            (cache / "annual.html").write_bytes(raw)
            bio = b"official biology"
            (root / "bio").write_bytes(bio)
            pilot = root / "pilot.json"
            pilot.write_text(
                json.dumps(
                    {
                        "report_asset": {
                            "path": "annual.html",
                            "bytes": len(raw),
                            "sha256": hashlib.sha256(raw).hexdigest(),
                        }
                    }
                )
            )
            bridge = root / "bridge.json"
            bridge.write_text(
                json.dumps(
                    {
                        "pilot_registry_sha256": hashlib.sha256(pilot.read_bytes()).hexdigest(),
                        "pilot_directory": "cache",
                        "expected_rows": 2,
                        "expected_nominal_candidates": 1,
                        "biology_asset": {
                            "path": "bio",
                            "bytes": len(bio),
                            "sha256": hashlib.sha256(bio).hexdigest(),
                        },
                    }
                )
            )
            output, audit, inventory = load_batch(
                root,
                factory,
                actor_hmac_key=b"x" * 32,
                registry_path=bridge,
                pilot_registry_path=pilot,
            )
            self.assertEqual(len(output), 2)
            self.assertEqual(output[0]["effort"], 10800)
            self.assertEqual(output[0]["effort_unit"], "source_reported_elapsed_seconds")
            self.assertEqual(output[0]["target_group_override"], "herbivores")
            self.assertEqual(
                output[0]["context"]["actor_cluster"], output[1]["context"]["actor_cluster"]
            )
            self.assertIsNone(output[1]["effort"])
            self.assertFalse(output[1]["rate_ready"])
            self.assertNotIn("PRIVATE", str(output) + str(audit) + str(inventory))
            self.assertEqual(audit["quota_claimed"], 0)
            (root / "bio").write_bytes(b"tampered")
            with self.assertRaises(ValueError):
                load_batch(
                    root,
                    factory,
                    actor_hmac_key=b"x" * 32,
                    registry_path=bridge,
                    pilot_registry_path=pilot,
                )


if __name__ == "__main__":
    unittest.main()

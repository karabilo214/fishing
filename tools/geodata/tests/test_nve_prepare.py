"""An anomalous sounding quarantines its whole source lake, preserving every original value."""

import gzip
import json
import tempfile
import unittest
from pathlib import Path

from tools.geodata.hydrolakes import sha256_file
from tools.geodata.nve_prepare import prepare


class NvePrepareTest(unittest.TestCase):
    def test_quarantines_whole_lake_and_preserves_other_survey(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            layers = {
                "survey_catalogue": [
                    {"objectid": 1, "vatnlnr": 10, "maksdyp_m": 5},
                    {"objectid": 2, "vatnlnr": 20, "maksdyp_m": 20},
                ],
                "depth_points": [
                    {"objectid": 1, "vatnlnr": 10, "dybde_m": 10},
                    {"objectid": 2, "vatnlnr": 10, "dybde_m": 2},
                    {"objectid": 3, "vatnlnr": 20, "dybde_m": 5},
                ],
                "depth_contours": [],
            }
            manifest = {"layers": []}
            for name, rows in layers.items():
                path = root / f"{name}.ndjson"
                path.write_text(
                    "".join(json.dumps({"type": "Feature", "properties": r}) + "\n" for r in rows)
                )
                manifest["layers"].append({"file": path.name, "sha256": sha256_file(path)})
            (root / "manifest.json").write_text(json.dumps(manifest))
            output = root / "prepared.ndjson.gz"
            prepare(root, output)
            with gzip.open(output, "rt") as stream:
                prepared = [json.loads(line) for line in stream]
            points = [r["properties"] for r in prepared if r.get("kind") == "depth_points"]
            self.assertEqual(
                [p["review_status"] for p in points], ["quarantined", "quarantined", "published"]
            )
            self.assertEqual([p["dybde_m"] for p in points], [10, 2, 5])
            self.assertEqual(
                prepared[0]["dataset"]["input_sha256"], sha256_file(root / "manifest.json")
            )

"""Audit a completed NVE snapshot; preserve anomalies instead of guessing their meaning."""

from __future__ import annotations

import argparse
import json
import math
from pathlib import Path

from tools.geodata.hydrolakes import sha256_file


def depth_issue(value, reported_max):
    if value is None:
        return "missing_depth"
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
        return "invalid_depth"
    if value < 0:
        return "negative_depth"
    if reported_max is not None and value > reported_max:
        return "above_catalogue_maximum"
    return None


def records(path):
    with path.open() as stream:
        for line in stream:
            yield json.loads(line)["properties"]


def audit(directory):
    manifest = json.loads((directory / "manifest.json").read_text())
    for layer in manifest["layers"]:
        path = directory / layer["file"]
        if path.parent != directory or sha256_file(path) != layer["sha256"]:
            raise ValueError("Snapshot checksum mismatch")
    maxima = {}
    for properties in records(directory / "survey_catalogue.ndjson"):
        value = properties.get("maksdyp_m")
        if isinstance(value, (int, float)) and math.isfinite(value) and value > 0:
            maxima.setdefault(properties.get("vatnlnr"), []).append(value)
    report = {
        "format": "fishtactix.nve-depth-audit/v1",
        "source_snapshot": manifest,
        "product_imported": False,
        "interpretation": (
            "Flags require review, not automatic correction. Published maxima may differ by "
            "survey/date. Absence of a flag does not certify depth, datum or casting suitability."
        ),
        "layers": {},
    }
    for layer in ("depth_points", "depth_contours"):
        counts = {}
        flagged = []
        total = 0
        for properties in records(directory / f"{layer}.ndjson"):
            total += 1
            lake = properties.get("vatnlnr")
            # Use the largest available published maximum to avoid flagging against
            # an arbitrarily selected older/shallow survey of the same lake.
            maximum = max(maxima[lake]) if lake in maxima else None
            issue = depth_issue(properties.get("dybde_m"), maximum)
            if issue:
                counts[issue] = counts.get(issue, 0) + 1
                flagged.append(
                    {
                        "objectid": properties["objectid"],
                        "lake_ref": lake,
                        "lake_name": properties.get("innsjonavn"),
                        "published_value_m": properties.get("dybde_m"),
                        "catalogue_max_m": maximum,
                        "issue": issue,
                    }
                )
        report["layers"][layer] = {"features": total, "flags": counts, "review_records": flagged}
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.write_text(json.dumps(audit(args.directory), ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    main()

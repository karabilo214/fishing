"""Prepare NVE surveys and observations, keeping suspect lakes quarantined as a whole."""

from __future__ import annotations

import argparse
import gzip
import json
from pathlib import Path

from tools.geodata.hydrolakes import sha256_file
from tools.geodata.nve_audit import audit


def prepare(directory, output):
    report = audit(directory)
    suspect_lakes = {
        row["lake_ref"] for layer in report["layers"].values() for row in layer["review_records"]
    }
    snapshot = report["source_snapshot"]
    header = {
        "id": "nve-depth-observations",
        "input_sha256": sha256_file(directory / "manifest.json"),
        "snapshot": snapshot,
        "quarantined_lake_refs": sorted(suspect_lakes),
    }
    counts = {}
    with gzip.open(output, "wt", compresslevel=1) as target:
        target.write(json.dumps({"dataset": header}) + "\n")
        for kind in ("survey_catalogue", "depth_points", "depth_contours"):
            counts[kind] = 0
            with (directory / f"{kind}.ndjson").open() as source:
                for line in source:
                    feature = json.loads(line)
                    properties = feature["properties"]
                    properties["review_status"] = (
                        "quarantined" if properties.get("vatnlnr") in suspect_lakes else "published"
                    )
                    target.write(json.dumps({"kind": kind, **feature}, ensure_ascii=False) + "\n")
                    counts[kind] += 1
    manifest = {
        "source_snapshot": snapshot,
        "records": counts,
        "quarantined_lake_refs": sorted(suspect_lakes),
        "sha256": sha256_file(output),
        "bytes": output.stat().st_size,
    }
    output.with_suffix(".manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(json.dumps({k: v for k, v in manifest.items() if k != "source_snapshot"}))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    prepare(args.directory, args.output)


if __name__ == "__main__":
    main()

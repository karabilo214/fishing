"""Collect pinned feeding-group research sources without fabricating trip counts.

python -m tools.bite_research.group_corpus [--fetch] [--data research-data/group-collection]
"""

from __future__ import annotations

import argparse
import csv
import json
import math
import zipfile
from collections import Counter, defaultdict
from pathlib import Path
from xml.etree import ElementTree as ET

from .session_corpus import fetch_asset, verify

HERE = Path(__file__).resolve().parent
CATALOGUE = HERE / "group_sources.json"
NS = "{http://schemas.openxmlformats.org/spreadsheetml/2006/main}"


def capabilities(record):
    """Missing covariates affect their own analyses, never retention of the record."""
    effort = record.get("effort_seconds")
    measured_effort = (
        isinstance(effort, (int, float))
        and not isinstance(effort, bool)
        and math.isfinite(effort)
        and effort > 0
    )
    count = record.get("catch_count")
    valid_count = (
        isinstance(count, (int, float))
        and not isinstance(count, bool)
        and math.isfinite(count)
        and count >= 0
        and float(count).is_integer()
    )
    return {
        "retain": True,
        "rate_candidate": measured_effort
        and valid_count
        and record.get("protocol_reviewed") is True,
        "available_factors": sorted(
            key for key, value in record.get("factors", {}).items() if value is not None
        ),
    }


def group_coverage(records, groups, target=3000):
    """Count reviewed, directed trip frames once per group; catches alone cannot label zeros."""
    units = {group: set() for group in groups}
    for record in records:
        if not capabilities(record)["rate_candidate"] or not record.get("guild_reviewed"):
            continue
        for group in set(record.get("target_groups", [])):
            if group not in units:
                raise ValueError("Unknown feeding group")
            units[group].add((record["study_id"], record["session_id"]))
    return {
        group: {"reviewed_rate_sessions": len(ids), "remaining": max(0, target - len(ids))}
        for group, ids in units.items()
    }


def mosley_audit(samples, fish):
    by_id = {row["sampleID"]: row for row in samples}
    if len(by_id) != len(samples):
        raise ValueError("Duplicate sampling frame")
    counts = defaultdict(Counter)
    for row in fish:
        if row["sampleID"] not in by_id:
            raise ValueError("Capture without sampling frame")
        counts[row["sampleID"]][row["otu"]] += 1
    records = []
    flags = Counter()
    for sample in samples:
        if sample["gear"] != "AN":
            continue
        reasons = []
        if sample["useCPUE"].lower() != "yes":
            reasons.append("source_excludes_cpue")
        if sample["effortUnits"] != "angler_hours":
            reasons.append("effort_unit_conflict")
        try:
            effort = float(sample["effort"])
        except (ValueError, TypeError):
            effort = math.nan
        if not math.isfinite(effort) or effort <= 0:
            reasons.append("effort_unresolved")
        flags.update(reasons)
        records.append(
            {
                "study_id": "mosley2023",
                "session_id": sample["sampleID"],
                "region": "North America",
                "waterbody_id": sample["lakeID"],
                "date": sample["dateSample"],
                "catch_counts": dict(counts[sample["sampleID"]]),
                "catch_count": sum(counts[sample["sampleID"]].values()),
                "effort_seconds": effort * 3600 if not reasons else None,
                "protocol_reviewed": False,
                "guild_reviewed": False,
                "target_groups": [],
                "review_flags": reasons,
                "factors": {},
            }
        )
    return {
        "sampling_frames": len(samples),
        "capture_rows": len(fish),
        "angling_frames": len(records),
        "angling_capture_rows": sum(r["catch_count"] for r in records),
        "angling_frames_without_recorded_capture": sum(r["catch_count"] == 0 for r in records),
        "frames_with_consistent_effort_and_source_cpue_flag": sum(
            not r["review_flags"] for r in records
        ),
        "flags": dict(flags),
        "records": records,
        "release_status": "protocol_and_target_review_pending",
    }


def xlsx_nonempty_rows(path, sheet):
    """Stream actual cell values; styled empty Excel rows are not observations."""
    with zipfile.ZipFile(path) as archive:
        info = archive.getinfo(f"xl/worksheets/{sheet}.xml")
        if info.file_size > 180_000_000:
            raise ValueError("Worksheet size cap exceeded")
        with archive.open(info) as stream:
            # Only size-limited worksheets from SHA-256-pinned source archives are read.
            for _, element in ET.iterparse(stream, events=("end",)):  # noqa: S314
                if element.tag != NS + "row":
                    continue
                cells = {}
                for cell in element.findall(NS + "c"):
                    value = cell.find(NS + "v")
                    inline = cell.find(NS + "is")
                    text = value.text if value is not None else None
                    if inline is not None:
                        text = "".join(inline.itertext())
                    if text is not None and text.strip():
                        cells[cell.attrib["r"]] = text
                if cells:
                    yield cells
                element.clear()


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fetch", action="store_true")
    parser.add_argument(
        "--data", type=Path, default=HERE.parents[1] / "research-data/group-collection"
    )
    args = parser.parse_args(argv)
    catalogue = json.loads(CATALOGUE.read_text())
    if sum(asset["bytes"] for asset in catalogue["assets"]) > catalogue["download_budget_bytes"]:
        raise ValueError("Download budget exceeded")
    for asset in catalogue["assets"]:
        if args.fetch:
            fetch_asset(args.data, asset)
        verify((args.data / asset["path"]).read_bytes(), asset)
    with (args.data / "mosley2023/fishSamplesIS.csv").open() as stream:
        samples = list(csv.DictReader(stream))
    with (args.data / "mosley2023/fishInfoIS.csv").open() as stream:
        fish = list(csv.DictReader(stream))
    mosley = mosley_audit(samples, fish)
    records = mosley.pop("records")
    report = {
        "version": catalogue["version"],
        "scope": "new_collection_batch_only_not_total_existing_corpus",
        "downloaded_bytes": sum(a["bytes"] for a in catalogue["assets"]),
        "mosley2023": mosley,
        "salmon2015": {
            "dataset_1b_capture_rows": sum(
                1 for _ in xlsx_nonempty_rows(args.data / "salmon2015/data.xlsx", "sheet3")
            )
            - 1,
            "dataset_5_capture_rows": sum(
                1 for _ in xlsx_nonempty_rows(args.data / "salmon2015/data.xlsx", "sheet7")
            )
            - 1,
            "trip_quota_eligible": False,
            "reason": "overlapping_capture_tables_without_verified_effort_or_zero_trip_frame",
        },
        "covid2023": {
            "trip_quota_eligible": False,
            "reason": "municipality_day_pressure_aggregates_without_species_or_catches",
            "rights_review_pending": True,
        },
        "groups": group_coverage(records, catalogue["groups"], catalogue["target_per_group"]),
        "quotas_achieved": False,
    }
    for name, payload in (
        ("group-audit.json", report),
        ("mosley-angling-candidates.json", records),
    ):
        path = args.data / name
        pending = path.with_suffix(".tmp")
        pending.write_text(json.dumps(payload, indent=2) + "\n")
        pending.replace(path)
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()

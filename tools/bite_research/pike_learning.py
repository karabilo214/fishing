"""Audit pinned pike catch-and-release data; no fitted or activated bite weights."""

import argparse
import csv
import hashlib
import io
import json
from collections import Counter, defaultdict
from datetime import datetime
from itertools import pairwise
from pathlib import Path

FILES = {
    "Angling Events.txt": "ee8cc203feac119372fac1cd064c0883b11184c51bbdf7f0c2637fded2bbc38b",
    "Capture Events.txt": "d8fbddf358ad7d150bb3d30855f3e8b8fc43033cfdc13e8287200b3b7020da92",
    "Capture Method.txt": "c16667e8e57d1829fd1c6b45b3d4171c317aed756566dc9116adcb44ad998682",
}
BAITS = {"dead baitfish", "spb bright", "spb natural"}


def read_rows(path):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != FILES[path.name]:
        raise ValueError(f"Unreviewed source version: {path.name}")
    lines = data.decode("utf-8-sig").splitlines()
    start = next(i for i, line in enumerate(lines) if "\t" in line)
    return list(csv.DictReader(io.StringIO("\n".join(lines[start:])), delimiter="\t"))


def count(row, field):
    value = int(row[field])
    if value < 0 or str(value) != row[field]:
        raise ValueError(f"Invalid count: {field}")
    return value


def day(value):
    return datetime.strptime(value, "%d.%m.%Y").date().isoformat()


def normalize_effort(rows):
    records = []
    for index, row in enumerate(rows, 1):
        casts = count(row, "Number Casts")
        captured = count(row, "No. Captures")
        false = count(row, "No. False Bites")
        attacks = count(row, "No. Bites")
        if casts <= 0 or attacks != captured + false or attacks > casts:
            raise ValueError("Invalid effort/attack accounting")
        if row["Luretype"] not in BAITS or row["Luresize"] not in {"s", "l"}:
            raise ValueError("Unknown bait code")
        records.append(
            {
                "source_row": index + 3,
                "local_date": day(row["Date"]),
                "source_block": count(row, "Angling Block No."),
                "source_day": count(row, "Day"),
                "angler_cluster": hashlib.sha256(
                    f"pike-learning-v1:{row['Angler']}".encode()
                ).hexdigest()[:16],
                "bait": row["Luretype"],
                "bait_size_code": row["Luresize"],
                "casts": casts,
                "captures": captured,
                "unsuccessful_attacks": false,
                "attacks": attacks,
                "effort_seconds": None,
            }
        )
    by_date = defaultdict(Counter)
    for record in records:
        by_date[record["local_date"]].update(
            {key: record[key] for key in ("casts", "captures", "attacks")}
        )
    prior = Counter()
    snapshots = {}
    for date in sorted(by_date):
        snapshots[date] = dict(prior)
        prior.update(by_date[date])
    for record in records:
        previous = snapshots[record["local_date"]]
        for key in ("casts", "captures", "attacks"):
            record[f"prior_dates_{key}"] = previous.get(key, 0)
    return records


def repeat_summary(rows):
    histories = defaultdict(list)
    for row in rows:
        histories[row["Pike ID"]].append(day(row["Date"]))
    gaps = []
    for dates in histories.values():
        ordered = sorted(datetime.fromisoformat(value) for value in dates)
        gaps.extend((later - earlier).days for earlier, later in pairwise(ordered))
    return {
        "capture_events": len(rows),
        "unique_fish_ids_within_capture_file": len(histories),
        "fish_ids_captured_more_than_once": sum(len(v) > 1 for v in histories.values()),
        "recapture_events": sum(len(v) - 1 for v in histories.values()),
        "successive_capture_calendar_day_gaps": sorted(gaps),
        "interpretation": "Observed recaptures, not a recovery-time estimate or population census.",
    }


def audit(directory):
    effort = normalize_effort(read_rows(directory / "Angling Events.txt"))
    captures = read_rows(directory / "Capture Events.txt")
    methods = read_rows(directory / "Capture Method.txt")
    if sum(r["captures"] for r in effort) != len(captures):
        raise ValueError("Capture-event totals do not reconcile")
    summary = defaultdict(Counter)
    for record in effort:
        summary[record["bait"]].update(
            {key: record[key] for key in ("casts", "captures", "attacks")}
        )
    for bait, values in summary.items():
        if values["captures"] != sum(r["Luretype"] == bait for r in captures):
            raise ValueError("Bait-specific capture totals do not reconcile")
    # IDs are scoped to their source file, never joined across tables here.
    event_fingerprints = Counter(
        (r["Date"], r["Pike ID"], r["TL (cm)"], r["Weight (kg)"]) for r in captures
    )
    method_fingerprints = Counter(
        (
            datetime.strptime(r["Date"], "%Y-%m-%d").strftime("%d.%m.%Y"),
            r["Pike ID"],
            r["TL (cm)"],
            r["Weight (kg)"],
        )
        for r in methods
        if r["Capture Method"] == "A"
    )
    return {
        "study_doi": "10.1111/fme.70108",
        "dataset_doi": "10.6084/m9.figshare.33425521.v1",
        "license": "CC BY 4.0",
        "attribution": "Lucas et al., Capture Probability and Effects of Bait Type on Learning "
        "Behavior in an Unexploited Population of Northern Pike, Figshare v1",
        "source_sha256": FILES,
        "scientific_name": "Esox lucius",
        "country": "DE",
        "waterbody_scope": "single research lake; no cross-lake calibration",
        "summary": {
            "effort_rows": len(effort),
            "zero_capture_rows": sum(r["captures"] == 0 for r in effort),
            "source_blocks": len({r["source_block"] for r in effort}),
            "dates": len({r["local_date"] for r in effort}),
            "by_bait": dict(summary),
            "capture_history": repeat_summary(captures),
            "method_rows": len(methods),
            "cross_file_fingerprint_matches": sum(
                (event_fingerprints & method_fingerprints).values()
            ),
        },
        "calibration_ready": False,
        "review_findings": [
            {
                "field": "study_design",
                "paper_blocks": 6,
                "paper_days": 36,
                "deposit_blocks": len({r["source_block"] for r in effort}),
                "deposit_dates": len({r["local_date"] for r in effort}),
            },
            {
                "field": "natural_soft_bait_casts",
                "paper_table_3": 7326,
                "deposit": summary["spb natural"]["casts"],
            },
            {"field": "fish_identity", "status": "cross_file_reconciliation_required"},
        ],
        "blocked_operations": [
            "Join fish IDs across Capture Events and Capture Method without reconciliation.",
            "Treat cumulative same-day effort as known chronological exposure.",
            "Infer recovery duration, harvested numbers or exact population from catch counts.",
            "Use bait rotations as independent lake replicates or assign bite-index weights.",
        ],
        "catch_disposition": {
            "value": "released",
            "basis": "study methods section 2.3; not a per-event field in the deposit",
        },
        "index_delta": None,
        "eligible_for_index": False,
        "effort_records": effort,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    result = audit(args.directory)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps(result["summary"], ensure_ascii=False))

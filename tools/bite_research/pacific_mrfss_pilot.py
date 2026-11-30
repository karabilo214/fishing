"""Read-only bounded historical Pacific MRFSS audit; never allocates party catch."""

from __future__ import annotations

import csv
import hashlib
import io
import json
import math
from collections import Counter, defaultdict
from pathlib import Path
from zipfile import ZipFile

OPALEYE_CANDIDATE = "8835510201"


def number(value):
    """Return a finite nonnegative number; field-specific sentinels are separate."""
    try:
        value = float(value)
    except (TypeError, ValueError):
        return None
    return value if math.isfinite(value) and value >= 0 else None


def available_counts(rows):
    """FSHINSP repeats per measured fish; conflicting repetitions stay unknown."""
    grouped = defaultdict(set)
    for row in rows:
        grouped[row["SP_CODE"]].add(number(row.get("FSHINSP")))
    return {
        code: next(iter(values)) if len(values) == 1 and None not in values else None
        for code, values in grouped.items()
    }


def masks(trip, unavailable, available):
    """Expose partial evidence separately from unresolved complete-trip readiness."""
    own = trip.get("CATCH") != "3" and trip.get("NUM_TYP4") == "0"
    individual = own and trip.get("CNTRBTRS") == "1" and trip.get("F_BY_P") in {"1", "8"}
    counts = available_counts(available)
    unavailable_values = [number(row.get("NUM_FISH")) for row in unavailable]
    linked_complete = number(trip.get("NUM_TYP2")) == len(unavailable) and number(
        trip.get("NUM_TYP3")
    ) == len(available)
    positive = any(v is not None and v > 0 for v in [*counts.values(), *unavailable_values])
    # CATCH describes availability in this archive, not all released catch.
    zero_candidate = (
        individual
        and linked_complete
        and trip.get("CATCH") == "2"
        and not unavailable
        and not available
    )
    hours = number(trip.get("HRSF"))
    return {
        "hook_line_code_candidate": trip.get("GEAR") == "1",
        "elapsed_effort_valid": hours is not None and 0 < hours < 88,
        "individual_allocation_candidate": individual,
        "linked_rows_complete": linked_complete,
        "positive_catch_evidence": positive,
        "zero_candidate_pending_1995_protocol": zero_candidate,
        "partial_positive_effort_candidate": individual
        and linked_complete
        and positive
        and trip.get("GEAR") == "1"
        and hours is not None
        and 0 < hours < 88,
        "whole_zero_confirmed": False,
        "rate_ready": False,
        "completion_pending": True,
    }


def audit_archive(path, expected_sha256):
    path = Path(path)
    if path.stat().st_size > 1_200_000:
        raise ValueError("Compressed size cap")
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    if digest != expected_sha256:
        raise ValueError("Archive SHA mismatch")
    tables = defaultdict(list)
    schema = {}
    with ZipFile(path) as archive:
        if sum(x.file_size for x in archive.infolist()) > 30_000_000:
            raise ValueError("Uncompressed size cap")
        for item in archive.infolist():
            if not item.filename.endswith(".csv") or "/" in item.filename:
                raise ValueError("Unexpected member")
            reader = csv.DictReader(io.StringIO(archive.read(item).decode("utf-8-sig")))
            schema[item.filename] = reader.fieldnames
            tables[item.filename.split("_")[0]].extend(reader)
    interviews = {}
    duplicate_interviews = 0
    for row in tables["I1"]:
        previous = interviews.get(row["ID_CODE"])
        if previous is not None:
            if previous != row:
                raise ValueError("Conflicting duplicate interview")
            duplicate_interviews += 1
        interviews[row["ID_CODE"]] = row
    linked = {kind: defaultdict(list) for kind in ("I2", "I3", "I6")}
    orphan_rows = Counter()
    for kind in linked:
        for row in tables[kind]:
            if row["ID_CODE"] not in interviews:
                orphan_rows[kind] += 1
                continue
            linked[kind][row["ID_CODE"]].append(row)
    party = {}
    missing_leaders = 0
    for ident, rows in linked["I6"].items():
        leaders = {r["PRT_CODE"] for r in rows}
        if len(leaders) != 1:
            raise ValueError("Conflicting party links")
        leader = next(iter(leaders))
        missing_leaders += leader not in interviews
        party[ident] = leader
    targets = Counter(c for r in interviews.values() for c in set((r["PRIM1"], r["PRIM2"])) if c)
    selected = [r for r in interviews.values() if OPALEYE_CANDIDATE in (r["PRIM1"], r["PRIM2"])]

    def summarize(rows):
        counts = Counter()
        for row in rows:
            flags = masks(row, linked["I2"][row["ID_CODE"]], linked["I3"][row["ID_CODE"]])
            counts.update(k for k, value in flags.items() if value)
        return {
            "interviews": len(rows),
            "party_clusters": len({party.get(r["ID_CODE"], r["ID_CODE"]) for r in rows}),
            "masks": dict(counts),
            "gear_codes": dict(Counter(r["GEAR"] for r in rows)),
            "state_codes": dict(Counter(r["ST"] for r in rows)),
            "catch_codes": dict(Counter(r["CATCH"] for r in rows)),
            "additional_hours_codes": dict(Counter(r["ADD_HRS"] for r in rows)),
        }

    repeated = sum(len(rows) > len(available_counts(rows)) for rows in linked["I3"].values())
    return {
        "orphan_linked_rows_quarantined": dict(orphan_rows),
        "exact_duplicate_I1_rows_excluded": duplicate_interviews,
        "archive_sha256": digest,
        "compressed_bytes": path.stat().st_size,
        "schema": schema,
        "row_counts": {k: len(v) for k, v in tables.items()},
        "all_interviews": summarize(list(interviews.values())),
        "candidate_opaleye": {
            "source_target_code": OPALEYE_CANDIDATE,
            "label_status": "NODC mapping pending original survey crosswalk",
            **summarize(selected),
        },
        "party_link_rows": len(tables["I6"]),
        "party_links_missing_leader": missing_leaders,
        "declared_I4_without_archive_table": sum(r["NUM_TYP4"] != "0" for r in interviews.values()),
        "I3_interviews_with_repeated_species_measurements": repeated,
        "target_code_interview_counts": dict(sorted(targets.items())),
        "quota_added": 0,
    }


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--sha256", required=True)
    args = parser.parse_args()
    print(json.dumps(audit_archive(args.archive, args.sha256), indent=2))

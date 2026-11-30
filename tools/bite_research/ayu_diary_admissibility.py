"""Offline source-protocol tiers for the frozen annual personal diary assets."""

from __future__ import annotations

import hashlib
from collections import Counter
from pathlib import Path

NONFISHING = {
    "2011-07-23": "spectating_competition",
    "2011-05-08": "river_scouting",
    "2011-02-13": "DVD_review",
    "2011-02-05": "fishing_show",
    "2012-01-14": "season_preparation",
}


def classify(row):
    """Classify reported facts without upgrading them to net natural catch."""
    day = row.get("local_date")
    nonfishing = day in NONFISHING and row.get("source_ordinal") == 0
    scalar = type(row.get("source_reported_quantity")) is int
    windows = row.get("reported_clock_windows", [])
    whole_elapsed = len(windows) == 1 or row.get("source_declared_duration_seconds") is not None
    segments = bool(row.get("segments"))
    competition = bool(row.get("competition_context"))
    personal = row.get("actor_scope") == "personal"
    eligible = personal and scalar and whole_elapsed and not (nonfishing or competition or segments)
    return {
        "source_unit_sha256": row["unit_key"],
        "source_row_sha256": row["context"].get("source_row_sha256"),
        "local_date": day,
        "fishing_outing": not nonfishing,
        "exclusion_reason": NONFISHING.get(day) if nonfishing else None,
        "personal_reported_catch_elapsed": eligible,
        "printed_zero_in_tier": eligible and row.get("source_printed_zero", False),
        "competition_context": competition,
        "segmented_day": segments,
        "scalar_quantity": scalar,
        "single_declared_elapsed": whole_elapsed,
        "multiple_clock_windows": len(windows) > 1,
        "day_sensitive_eligible": eligible
        and bool(day)
        and not row.get("calendar_conflict", False),
        "calendar_conflict": bool(row.get("calendar_conflict", False)),
        "may_october": bool(day) and 5 <= int(day[5:7]) <= 10,
        "quantity_basis": "source_reported",
        "natural_catch_count": None,
        "active_rod_seconds": None,
        "whole_zero_confirmed": False,
        "quota_eligible": False,
    }


def audit_rows(rows):
    ids = [r["unit_key"] for r in rows]
    if len(ids) != len(set(ids)):
        raise ValueError("Duplicate source unit")
    dates = [r["local_date"] for r in rows if r.get("local_date")]
    if len(dates) != len(set(dates)):
        raise ValueError("Unconsolidated same-author day")
    evidence = [classify(r) for r in rows]
    counts = {
        k: sum(bool(r[k]) for r in evidence)
        for k in (
            "fishing_outing",
            "personal_reported_catch_elapsed",
            "printed_zero_in_tier",
            "competition_context",
            "segmented_day",
            "scalar_quantity",
            "single_declared_elapsed",
            "multiple_clock_windows",
            "day_sensitive_eligible",
            "calendar_conflict",
        )
    }
    counts["source_units"] = len(rows)
    counts["nonfishing_articles"] = len(rows) - counts["fishing_outing"]
    counts["fishing_missing_scalar_quantity"] = sum(
        r["fishing_outing"] and not r["scalar_quantity"] for r in evidence
    )
    counts["fishing_missing_single_declared_elapsed"] = sum(
        r["fishing_outing"] and not r["single_declared_elapsed"] for r in evidence
    )
    counts["fishing_printed_zeros_all_tiers"] = sum(
        r["fishing_outing"] and original.get("source_printed_zero", False)
        for r, original in zip(evidence, rows, strict=True)
    )
    return {
        "counts": counts,
        "fishing_outings_by_month": dict(
            sorted(
                Counter(
                    r["local_date"][5:7]
                    for r in evidence
                    if r["fishing_outing"] and r["local_date"]
                ).items()
            )
        ),
        "fishing_outings_by_year": dict(
            sorted(
                Counter(
                    r["local_date"][:4] for r in evidence if r["fishing_outing"] and r["local_date"]
                ).items()
            )
        ),
        "rows": evidence,
    }


def load(root):
    from .ayu_personal_annual import load_rollout
    from .ayu_personal_diary import load_pilot

    root = Path(root)
    annual = root / "research-data/ayu-personal-annual-rollout-20261130"
    pilot = root / "research-data/ayu-personal-diary-pilot-20261130"
    rows, _, _ = load_rollout(annual)
    pilot_rows, _ = load_pilot(pilot)
    rows += pilot_rows
    report = audit_rows(rows)
    report["input_pins"] = {
        str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest()
        for p in (
            annual / "ledger.json",
            root / "tools/bite_research/ayu_personal_annual.json",
            root / "tools/bite_research/ayu_personal_diary.json",
        )
    }
    return rows, report

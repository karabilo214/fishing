"""Retain source pole-fishing intervals, zeros and source conflicts without inventing trips."""

from __future__ import annotations

import hashlib
import json
from collections import Counter, defaultdict
from datetime import datetime, timedelta
from pathlib import Path

from .field_surveys import number
from .session_corpus import fetch_asset, verify

CATALOGUE = Path(__file__).with_name("pole_skill_sources.json")
ALIASES = {"Dollnsee": "Dollensee", "Plänterwald": "Plaenterwald"}
FIELDS = ("Year", "Date", "Site", "Location", "Spot_ID", "Angler_ID", "Session_ID")


def identity(row, *, hook=False):
    values = [ALIASES.get(row[k], row[k]) if k in ("Site", "Location") else row[k] for k in FIELDS]
    if hook:
        values.append(row["Hook_size"])
    return tuple(values)


def excel_date(value, year):
    serial = number(value)
    if serial is None or not serial.is_integer() or serial < 61 or serial > 100_000:
        raise ValueError("Invalid Windows Excel date")
    day = (datetime(1899, 12, 30) + timedelta(days=serial)).date()
    if str(day.year) != year:
        raise ValueError("Excel date/year conflict")
    return day.isoformat()


def table(reader, path, sheet):
    rows = iter(reader(path, sheet))
    _, headers = next(rows)
    for index, values in rows:
        yield index, {headers[k]: value for k, value in values.items()}


def units(captures, sessions, factory):
    details = defaultdict(list)
    for index, row in captures:
        details[identity(row, hook=True)].append((index, row))
    session_keys, base_keys = set(), Counter(identity(row) for _, row in sessions)
    output = []
    for index, row in sessions:
        key = identity(row, hook=True)
        if key in session_keys:
            raise ValueError("Duplicate full pole session key")
        session_keys.add(key)
        day = excel_date(row["Date"], row["Year"])
        count, duration, source_cpue = (number(row[k]) for k in ("N_fish", "Duration_min", "CPUE"))
        if count is None or count < 0 or not count.is_integer() or duration not in (30, 45, 60):
            raise ValueError("Invalid pole count or duration")
        if source_cpue is None or abs(source_cpue - count / duration * 30) > 1e-7:
            raise ValueError("Source CPUE does not match count/effort")
        fish = [(i, r) for i, r in details.pop(key, []) if r["Species"].strip() != "NA"]
        if len(fish) != int(count):
            raise ValueError("Session and individual-fish counts disagree")
        flags = [
            "experimental_interval_not_full_outing",
            "licence_unresolved",
            "feeding_group_target_unresolved",
        ]
        if base_keys[identity(row)] > 1:
            flags.append("same_interval_split_by_conflicting_hook_category")
        if day in ("2020-09-02", "2020-09-03"):
            flags.append("retained_days_excluded_from_published_hook_comparison")
        species_counts = Counter(r["Species"].strip() for _, r in fish)
        outcomes = {"source-assemblage:small_bodied_fish": {"count": int(count)}}
        outcomes.update(
            {"source-label:" + name: {"count": value} for name, value in species_counts.items()}
        )
        output.append(
            factory(
                "pole_skill2025",
                f"cpue:row:{index}",
                "angling_gear_trial",
                "Eurasia",
                "pole_skill2025:" + ALIASES.get(row["Site"], row["Site"]),
                country="DE",
                local_date=day,
                outcomes=outcomes,
                effort=duration * 60,
                effort_unit="person_seconds",
                rate_ready=base_keys[identity(row)] == 1,
                flags=flags,
                context={
                    "source_cpue_row": index,
                    "source_site": row["Site"],
                    "source_location": row["Location"],
                    "spot_id": row["Spot_ID"],
                    "source_session_id": row["Session_ID"],
                    "source_angler_id": row["Angler_ID"],
                    "angler_cluster": row["Year"] + ":" + row["Angler_ID"],
                    "same_interval_cluster": hashlib.sha256(
                        "|".join(identity(row)).encode()
                    ).hexdigest(),
                    "site_day_cluster": ALIASES.get(row["Site"], row["Site"]) + ":" + day,
                    "hook_size_category": row["Hook_size"],
                    "hook_size_code": row["Hook_size_quant"],
                    "skill_category": row["Fishing_category"],
                    "source_skill_score": number(row["Fishing_experience_score"]),
                    "source_adjusted_skill_score": number(row["Fishing_experience_adjusted"]),
                    "skill_scale_status": "source_year_specific_not_assumed_common_scale",
                    "source_cpue_fish_per_30min": source_cpue,
                    "clock_start": None,
                    "point_coordinates": None,
                    "capture_details": [
                        {
                            "source_row": i,
                            "species_label": r["Species"],
                            "length_source_units": number(r.get("Length")),
                            "hooking_depth_label": r.get("Hooking_depth"),
                            "bleeding_label": r.get("Bleeding"),
                            "bait_type": r.get("Bait_type"),
                            "bait_number": number(r.get("Bait_number")),
                        }
                        for i, r in fish
                    ],
                },
            )
        )
    if details:
        raise ValueError("Individual rows have no matching session")
    return output, {
        "source_session_rows": len(output),
        "distinct_interval_clusters": len(base_keys),
        "interval_conflict_rows": sum(base_keys[identity(r)] > 1 for _, r in sessions),
        "reported_caught_fish": sum(
            r["outcomes"]["source-assemblage:small_bodied_fish"]["count"] for r in output
        ),
        "source_zero_catch_rows": sum(
            r["outcomes"]["source-assemblage:small_bodied_fish"]["count"] == 0 for r in output
        ),
        "rate_ready_intervals": sum(r["rate_ready"] for r in output),
        "rate_ready_person_hours": sum(r["effort"] for r in output if r["rate_ready"]) / 3600,
        "rows_excluded_by_published_hook_analysis_but_retained": sum(
            "retained_days_excluded_from_published_hook_comparison" in r["flags"] for r in output
        ),
        "species_labels": dict(
            Counter(
                d["species_label"].strip() for r in output for d in r["context"]["capture_details"]
            )
        ),
        "calendar_dates": len({r["local_date"] for r in output}),
        "quota_added": 0,
        "rights_status": "public_author_deposit_without_explicit_data_licence_not_product_released",
    }


def load_batch(root, factory, reader, *, fetch=False):
    catalogue = json.loads(CATALOGUE.read_text())
    if sum(a["bytes"] for a in catalogue["assets"]) > catalogue["download_budget_bytes"]:
        raise ValueError("Pole-skill budget exceeded")
    for asset in catalogue["assets"]:
        if fetch:
            fetch_asset(root, asset)
        verify((root / asset["path"]).read_bytes(), asset)
    path = root / "AnglingExperienceDataset.xlsx"
    rows, audit = units(
        list(table(reader, path, "sheet1")), list(table(reader, path, "sheet2")), factory
    )
    inventory = [
        {**a, "license": None, "attribution": catalogue["attribution"]} for a in catalogue["assets"]
    ]
    return rows, audit, inventory

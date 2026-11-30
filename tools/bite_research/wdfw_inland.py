"""Join a complete, privacy-limited WDFW inland cohort without converting surveys to trips."""

from __future__ import annotations

import hashlib
import json
from collections import Counter, defaultdict
from datetime import date
from pathlib import Path

from .field_surveys import number
from .lure_trials import minutes
from .session_corpus import fetch_asset, verify

CATALOGUE = Path(__file__).with_name("wdfw_inland_sources.json")


def day(value):
    try:
        return date.fromisoformat(str(value)[:10]).isoformat()
    except ValueError:
        return None


def count(value):
    result = number(value)
    return int(result) if result is not None and result >= 0 and result.is_integer() else None


def clock_seconds(value):
    if not value or len(value) != 8:
        return None
    try:
        sec = int(value[6:])
        return minutes(value[:5]) * 60 + sec if value[5] == ":" and 0 <= sec <= 59 else None
    except ValueError:
        return None


def units(interviews, catches, gear, factory):
    index = {}
    for row in interviews:
        if row["interview_id"] in index:
            raise ValueError("Duplicate WDFW interview ID")
        index[row["interview_id"]] = row
    by_catch, by_gear = defaultdict(list), defaultdict(list)
    for rows, target, id_field in ((catches, by_catch, "catch_id"), (gear, by_gear, "gear_id")):
        seen = set()
        for row in rows:
            if row[id_field] in seen:
                raise ValueError("Duplicate WDFW detail ID")
            seen.add(row[id_field])
            if row["interview_id"] not in index:
                raise ValueError("WDFW detail has no cohort interview")
            target[row["interview_id"]].append(row)
    result = []
    for key, row in index.items():
        flags = [
            "party_interview_not_individual_angler",
            "licence_unresolved",
            "no_individual_angler_history",
        ]
        local_date = day(row.get("event_date"))
        if local_date is None:
            flags.append("source_date_invalid")
        start, end = (
            clock_seconds(row.get("fishing_start_time")),
            clock_seconds(row.get("fishing_end_time")),
        )
        elapsed = end - start if start is not None and end is not None and end > start else None
        anglers = count(row.get("angler_count"))
        effort = elapsed * anglers if elapsed is not None and anglers else None
        if effort is None:
            flags.append("effort_missing_or_nonpositive_clock_window")
        complete = row.get("trip_status") == "Complete"
        if not complete:
            flags.append("incomplete_or_unknown_trip")
        if row.get("previously_interviewed") is True:
            flags.append("previously_interviewed_same_day")
        elif row.get("previously_interviewed") is None:
            flags.append("repeat_interview_status_unreported")
        outcomes = defaultdict(lambda: {"kept": 0, "released": 0, "unknown_disposition": 0})
        unknown_count = False
        source_conflict = False
        for catch in by_catch[key]:
            if day(catch.get("event_date")) != local_date or catch.get("water_body") != row.get(
                "water_body"
            ):
                source_conflict = True
            n = count(catch.get("fish_count"))
            if n is None:
                unknown_count = True
                continue
            name = "source-label:" + (catch.get("species") or "Unspecified")
            fate = {"Kept": "kept", "Released": "released"}.get(
                catch.get("fate"), "unknown_disposition"
            )
            outcomes[name][fate] += n
        if unknown_count:
            flags.append("catch_count_invalid_not_zero_imputed")
        if source_conflict:
            flags.append("catch_interview_date_or_waterbody_conflict")
        total = (
            sum(sum(values.values()) for values in outcomes.values()) if not unknown_count else None
        )
        if not by_catch[key]:
            # The provider's public analysis left-joins the complete catch view and assigns no_catch=0.
            flags.append("zero_from_complete_catch_view_per_provider_workflow")
        for value in outcomes.values():
            value["count"] = sum(value.values())
        outcomes["source-assemblage:all_reported_fish"] = {"count": total}
        ready = (
            complete
            and effort is not None
            and total is not None
            and not source_conflict
            and row.get("previously_interviewed") is not True
        )
        waterbody = row.get("water_body")
        result.append(
            factory(
                "wdfw_inland",
                hashlib.sha256(key.encode()).hexdigest(),
                "angling_session",
                "North America",
                "wdfw_inland:" + (waterbody or "unresolved:" + key),
                country="US",
                local_date=local_date,
                effort=effort,
                effort_unit="person_seconds" if effort else None,
                rate_ready=ready,
                outcomes=dict(outcomes),
                flags=flags,
                context={
                    "source_interview_id": key,
                    "source_event_id": row.get("creel_event_id"),
                    "source_waterbody": waterbody,
                    "source_fishery": row.get("fishery_name"),
                    "source_location_id": row.get("location_id"),
                    "source_target_species": row.get("target_species"),
                    "target_taxonomy_status": "source_labels_retained_no_forced_species_or_feeding_group",
                    "source_angler_count": anglers,
                    "source_pole_count": count(row.get("pole_count")),
                    "trip_status": row.get("trip_status"),
                    "previously_interviewed": row.get("previously_interviewed"),
                    "angler_type": row.get("angler_type"),
                    "guided": row.get("trip_guided"),
                    "boat_used": row.get("boat_used"),
                    "source_start_clock": row.get("fishing_start_time"),
                    "source_end_clock": row.get("fishing_end_time"),
                    "source_interview_clock": row.get("interview_time"),
                    "timezone_status": "source_local_clock_offset_unverified",
                    "effort_scope": "respondent_party_elapsed_time_times_reported_angler_count",
                    "survey_cluster": row.get("creel_event_id"),
                    "catch_records": [
                        {
                            k: c.get(k)
                            for k in (
                                "catch_id",
                                "species",
                                "fate",
                                "life_stage",
                                "fish_count",
                                "gear_type",
                                "fork_length_cm",
                                "total_length_in",
                            )
                        }
                        for c in by_catch[key]
                    ],
                    "gear_records": [
                        {
                            k: g.get(k)
                            for k in (
                                "gear_id",
                                "angling_method",
                                "angling_gear",
                                "hook_count",
                                "barbed_hook_status",
                            )
                        }
                        for g in by_gear[key]
                    ],
                },
            )
        )
    return result, {
        "interviews": len(interviews),
        "catch_rows": len(catches),
        "gear_rows": len(gear),
        "complete_interviews": sum(r.get("trip_status") == "Complete" for r in interviews),
        "rate_ready_completed_party_sessions": sum(r["rate_ready"] for r in result),
        "incomplete_or_unknown_interviews_retained": sum(
            "incomplete_or_unknown_trip" in r["flags"] for r in result
        ),
        "zero_catch_rows": sum(
            r["outcomes"]["source-assemblage:all_reported_fish"]["count"] == 0 for r in result
        ),
        "rate_ready_zero_catch_sessions": sum(
            r["rate_ready"] and r["outcomes"]["source-assemblage:all_reported_fish"]["count"] == 0
            for r in result
        ),
        "rate_ready_person_hours": sum(r["effort"] for r in result if r["rate_ready"]) / 3600,
        "waterbody_names": len({r.get("water_body") for r in interviews if r.get("water_body")}),
        "interviews_without_waterbody": sum(not r.get("water_body") for r in interviews),
        "source_target_labels": dict(
            Counter(r.get("target_species", "Unspecified") for r in interviews)
        ),
        "flags": dict(Counter(f for r in result for f in r["flags"])),
        "quota_added": 0,
        "first_launch_region": "outside_Eurasia_stored_separately",
    }


def load_batch(root, factory, *, fetch=False):
    catalogue = json.loads(CATALOGUE.read_text())
    if sum(a["bytes"] for a in catalogue["assets"]) > catalogue["download_budget_bytes"]:
        raise ValueError("WDFW budget exceeded")
    for asset in catalogue["assets"]:
        if fetch:
            fetch_asset(root, asset)
        verify((root / asset["path"]).read_bytes(), asset)

    def read(name):
        return json.loads((root / name).read_text())

    records, audit = units(
        read("interviews.json"), read("catches.json"), read("gear.json"), factory
    )
    inventory = [
        {**a, "license": None, "attribution": catalogue["attribution"]} for a in catalogue["assets"]
    ]
    return records, audit, inventory

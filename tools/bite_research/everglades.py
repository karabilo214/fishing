"""Group NPS catch rows into documented survey identities, retaining source quality flags."""

from __future__ import annotations

import csv
import hashlib
import itertools
import json
from collections import Counter, defaultdict
from pathlib import Path

from .field_surveys import number
from .session_corpus import fetch_asset
from .wdfw_inland import count, day

CATALOGUE = Path(__file__).with_name("everglades_sources.json")
KEY = ("interviewLocation", "eventDate", "interviewNumber")
SENTINELS = {"No fish caught", "Did not fish"}
REVIEWED_FLAGS = {
    "Species preference valid?",
    "trip_hours should be >= 0",
    "Party composition should be 0; 1; 2; 3; or 4",
    "Check interview time",
    "Hours fishing should be <= trip hours",
    "Number of people fishing seems high (>8) for rec trip",
    "NumPeople should be >= 0",
    "hours_fishing should be >= 0",
    "Check for invalid or null fishing area",
    "Day_of_week should be 1-3",
    "Check for invalid interviewer code",
    "Species distribution outside Florida or likelihood of catch is rare",
    "Check for invalid fishing trip origin",
}
EFFORT_FLAGS = {"hours_fishing should be >= 0", "Hours fishing should be <= trip hours"}
TRIP_FIELDS = (
    "numPeople",
    "hoursFished",
    "areaFished",
    "interviewTime",
    "hoursTrip",
    "fishingPartyComposition",
)


def source_key(row):
    return tuple(row[k] for k in KEY)


def read_csv(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        yield from csv.DictReader(stream)


def source_flags(rows):
    out = defaultdict(set)
    for row in rows:
        out[source_key(row)].add(row["flagDescription"])
    return out


def units(rows, flags_by_key, factory, audit):
    seen = set()
    counters = Counter()
    for key, grouped in itertools.groupby(rows, source_key):
        if key in seen:
            raise ValueError("NPS source survey identity is not contiguous")
        seen.add(key)
        group = list(grouped)
        counters["source_catch_rows"] += len(group)
        context_sets = {field: {row[field] for row in group} for field in TRIP_FIELDS}
        conflicts = {
            field: sorted(values) for field, values in context_sets.items() if len(values) > 1
        }
        first = group[0]
        source_quality = flags_by_key.pop(key, set())
        unknown_flags = source_quality - REVIEWED_FLAGS
        hours = number(first["hoursFished"]) if "hoursFished" not in conflicts else None
        counts_valid = all(count(row["individualCount"]) is not None for row in group)
        did_not_fish = any(row["scientificName_catch"] == "Did not fish" for row in group)
        no_fish = any(row["scientificName_catch"] == "No fish caught" for row in group)
        actual = [r for r in group if r["scientificName_catch"] not in SENTINELS]
        flags = [
            "marine_estuarine_boat_survey",
            "rounded_boat_hours_not_person_hours",
            "fishing_gear_unreported",
            "area_not_fishing_point",
            "no_individual_angler_history",
        ]
        if conflicts:
            flags.append("source_survey_identity_has_conflicting_trip_fields")
            counters["conflicting_survey_groups"] += 1
        if unknown_flags:
            flags.append("unreviewed_source_quality_flag")
        if source_quality & EFFORT_FLAGS:
            flags.append("source_fishing_effort_flagged")
        if not counts_valid:
            flags.append("source_count_invalid_not_imputed")
        sentinel_conflict = any(
            row["scientificName_catch"] in SENTINELS and count(row["individualCount"]) != 0
            for row in group
        ) or bool(no_fish and actual)
        if sentinel_conflict:
            flags.append("no_fish_sentinel_conflicts_with_catches")
        local_date = day(first["eventDate"])
        if local_date is None:
            flags.append("source_date_invalid")
        outcomes = defaultdict(lambda: {"harvested": 0, "released": 0, "unknown_disposition": 0})
        for row in actual:
            n = count(row["individualCount"])
            if n is None:
                continue
            name = row["scientificName_catch"]
            fate = (
                row["disposition"]
                if row["disposition"] in ("harvested", "released")
                else "unknown_disposition"
            )
            outcomes[name][fate] += n
        for outcome in outcomes.values():
            outcome["count"] = sum(outcome.values())
        total = sum(count(r["individualCount"]) for r in group) if counts_valid else None
        outcomes["source-assemblage:all_reported_organisms"] = {"count": total}
        prefs = {r["scientificName_pref"] for r in group}
        # Preferences stay as source labels; catches are not used to infer a directed target.
        ready = bool(
            hours is not None
            and hours > 0
            and counts_valid
            and not conflicts
            and not did_not_fish
            and not unknown_flags
            and not (source_quality & EFFORT_FLAGS)
            and not sentinel_conflict
            and local_date is not None
        )
        if did_not_fish:
            flags.append("explicit_did_not_fish_not_zero_angling_trip")
        counters["source_survey_key_groups"] += 1
        counters["explicit_non_fishing_groups"] += did_not_fish
        counters["source_no_fish_sentinel_groups"] += no_fish
        counters["rate_ready_boat_surveys"] += ready
        counters["rate_ready_zero_boat_surveys"] += ready and total == 0
        counters["groups_with_source_flags"] += bool(source_quality)
        counters["source_flag_descriptions"] += len(source_quality)
        record = factory(
            "everglades2026",
            hashlib.sha256("|".join(key).encode()).hexdigest(),
            "non_fishing_survey" if did_not_fish else "angling_session",
            "North America",
            "US:EVER:marine_estuary",
            country="US",
            local_date=local_date,
            outcomes=dict(outcomes),
            effort=hours * 3600 if hours is not None and hours > 0 else None,
            effort_unit="boat_seconds" if hours is not None and hours > 0 else None,
            rate_ready=ready,
            flags=flags,
            context={
                "source_interview_location": key[0],
                "source_interview_number": key[2],
                "source_survey_identity_scope": "location_date_number_not_verified_individual_trip",
                "source_trip_context_conflicts": conflicts,
                "source_quality_flags": sorted(source_quality),
                "source_target_scientific_labels": sorted(prefs),
                "source_row_count": len(group),
                "source_num_people": number(first["numPeople"])
                if "numPeople" not in conflicts
                else None,
                "people_meaning": "source_ambiguous_anglers_or_all_onboard_not_used_as_person_effort",
                "source_boat_fishing_hours": hours,
                "effort_precision": "reported_hours_rounded_to_nearest_hour",
                "source_boat_trip_hours": number(first["hoursTrip"]),
                "source_interview_hour": number(first["interviewTime"]),
                "capture_time": None,
                "source_fishing_area": first["areaFished"]
                if "areaFished" not in conflicts
                else None,
                "source_party_composition_code": first["fishingPartyComposition"],
                "taxonomic_scope": "source_catches_include_invertebrates_not_all_fish",
                "sampling_cluster": key[0] + ":" + key[1],
                "first_launch_region": "outside_Eurasia",
                "weather_status": "not_enriched_from_interview_hour",
            },
        )
        yield record
    if flags_by_key:
        raise ValueError("NPS flags have no source survey key")
    audit.update(dict(counters))
    audit.update(
        {
            "quota_added": 0,
            "provider_description_survey_count": ">270000",
            "survey_count_discrepancy": "obtained_file_has_fewer_documented_unique_keys_than_catalogue_claim_no_invented_surveys",
            "effort_basis": "boat_hours_not_person_hours",
            "non_fish_catches_retained_separately_by_taxon": True,
        }
    )


def verify_file(path, asset):
    with path.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    if path.stat().st_size != asset["bytes"] or digest != asset["sha256"]:
        raise ValueError("NPS source snapshot changed")


def load_batch(root, factory, *, fetch=False):
    catalogue = json.loads(CATALOGUE.read_text())
    if sum(a["bytes"] for a in catalogue["assets"]) > catalogue["download_budget_bytes"]:
        raise ValueError("NPS source download budget exceeded")
    for asset in catalogue["assets"]:
        path = root / asset["path"]
        if fetch and not path.exists():
            fetch_asset(root, asset)
        verify_file(path, asset)
    flags = source_flags(read_csv(root / "EVER_creel_rec_catch_flags.csv"))
    audit = {}
    records = list(units(read_csv(root / "EVER_creel_rec_catch.csv"), flags, factory, audit))
    inventory = [
        {**a, "license": "CC0-1.0", "attribution": catalogue["attribution"]}
        for a in catalogue["assets"]
    ]
    return records, audit, inventory

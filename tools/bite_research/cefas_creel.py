"""Preserve public IFCA intercept interviews without inventing zero trips or party effort."""

from __future__ import annotations

import csv
import hashlib
import io
import json
import math
from collections import Counter, defaultdict
from datetime import datetime
from pathlib import Path

from .session_corpus import fetch_asset, verify

CATALOGUE = Path(__file__).with_name("cefas_creel_sources.json")
SOURCE = "cefas_ifca2012"


def text(value):
    value = (value or "").strip()
    return None if value.upper() in {"", "NULL"} else value


def number(value):
    value = text(value)
    if value is None:
        return None
    try:
        result = float(value)
    except ValueError:
        return None
    return result if math.isfinite(result) and result >= 0 else None


def identity(value):
    return hashlib.sha256((SOURCE + ":" + value).encode()).hexdigest()


def unique(rows, key):
    result = {}
    for row in rows:
        value = text(row[key])
        if value is None or value in result:
            raise ValueError("Missing or duplicate IFCA primary key")
        result[value] = row
    return result


def normalize(interviews, visits, catches, factory):
    interviews = unique(interviews, "fldInterviewID")
    visits = unique(visits, "fldVisitID")
    linked = defaultdict(list)
    catch_keys = Counter()
    for row in catches:
        key = text(row["fldInterviewID"])
        if key not in interviews:
            raise ValueError("Orphan IFCA catch record")
        linked[key].append(row)
        catch_keys[(key, text(row["fldOriginalCatchID"]))] += 1
    output = []
    for key, interview in interviews.items():
        visit = visits.get(text(interview["fldVisitID"]))
        if visit is None:
            raise ValueError("Orphan IFCA interview")
        flags = [
            "marine_intercept_survey",
            "interview_completed_does_not_mean_fishing_completed",
            "reported_hours_scope_requires_protocol_review",
            "source_target_taxonomy_unresolved",
            "sampling_design_required",
            "source_visit_context_not_angler_position",
            "not_quota_qualified",
        ]
        try:
            day = datetime.strptime(visit["fldDateArrived"], "%d/%m/%Y").date()
            if day.year != 2012:
                flags.append("source_visit_outside_nominal_2012_period")
            local_date = day.isoformat()
        except ValueError:
            local_date = None
            flags.append("source_visit_date_invalid")
        entries = []
        for row in linked[key]:
            count = number(row["fldNumberOfFish"])
            if count is None or not count.is_integer():
                count = None
                flags.append("catch_count_unresolved")
            if catch_keys[(key, text(row["fldOriginalCatchID"]))] > 1:
                flags.append("repeated_source_catch_key_requires_review")
            entries.append(
                {
                    "source_taxon": text(row["fldSpeciesName"]),
                    "reported_count": count,
                    "source_fate": text(row["fldFateOfFIsh"]),
                    "reported_length_cm": number(row["fldLengthCM"]),
                    "fish_present_code": text(row["fldFishPresent"]),
                }
            )
        if not entries:
            flags.append("catch_table_absent_not_verified_zero")
        remaining = number(interview["fldHoursStillToFish"])
        hours = number(interview["fldHoursFished"])
        if remaining is None:
            flags.append("fishing_completion_unknown")
        elif remaining > 0:
            flags.append("fishing_in_progress")
        if hours is None or hours <= 0:
            flags.append("positive_elapsed_effort_unavailable")
        if number(interview["fldNumberOfAnglers"]) == 0:
            flags.append("zero_angler_field_not_verified_party_size")
        sea_state = text(visit["fldSeaState"])
        if sea_state is not None and number(sea_state) is None:
            flags.append("sea_state_source_encoding_unresolved")
        completed = interview["fldInterviewStatus"] == "Completed"
        if not completed:
            flags.append("survey_nonresponse")
        if text(interview["fldFishingMethod"]) not in {"1", "2", "3"}:
            flags.append("exclusive_rod_angling_unconfirmed")
        output.append(
            factory(
                SOURCE,
                identity(key),
                "creel_interview" if completed else "survey_nonresponse",
                "Eurasia",
                "GB:IFCA:source-visit:" + identity(interview["fldVisitID"]),
                country="GB",
                local_date=local_date,
                outcomes={"reported_catches": {"entries": entries}},
                effort=hours,
                effort_unit="source_hours_at_intercept_scope_unverified",
                flags=sorted(set(flags)),
                context={
                    "local_date_meaning": "Survey site visit date; fishing start is not established.",
                    "source_primary_target_label": text(interview["fldPrimaryTargetSpecies"]),
                    "source_secondary_target_label": text(interview["fldSecondaryTargetSpecies"]),
                    "source_interview_status": text(interview["fldInterviewStatus"]),
                    "expected_additional_hours": remaining,
                    "source_number_of_anglers": number(interview["fldNumberOfAnglers"]),
                    "fishing_method_code": text(interview["fldFishingMethod"]),
                    "fishing_type_code": text(interview["fldTypeOfFishing"]),
                    "competition_code": text(interview["fldPartOfCompetition"]),
                    "observed_catch_code": text(interview["fldObservedCatch"]),
                    "unobserved_catch_code": text(interview["fldUnObservedCatch"]),
                    "ices_division": text(interview["fldICESDivision"]),
                    "visit_wind_direction": text(visit["fldWindDirection"]),
                    "visit_sea_state_source": text(visit["fldSeaState"]),
                    "visit_high_tide_source": text(visit["fldHighTide"]),
                },
            )
        )
    return output


def load_batch(root, factory, *, fetch=False):
    catalogue = json.loads(CATALOGUE.read_text())
    assets = catalogue["assets"]
    if sum(a["bytes"] for a in assets) > catalogue["download_budget_bytes"]:
        raise ValueError("IFCA source budget exceeded")
    tables = {}
    for asset in assets:
        if fetch:
            fetch_asset(root, asset)
        data = (root / asset["path"]).read_bytes()
        verify(data, asset)
        if asset["path"] in {"interviews.csv", "visits.csv", "catch.csv"}:
            tables[asset["path"]] = list(csv.DictReader(io.StringIO(data.decode("cp1252"))))
    rows = normalize(tables["interviews.csv"], tables["visits.csv"], tables["catch.csv"], factory)
    audit = {
        "interviews": len(rows),
        "completed_interviews": sum(r["kind"] == "creel_interview" for r in rows),
        "source_site_visits": len(tables["visits.csv"]),
        "source_catch_rows": len(tables["catch.csv"]),
        "interviews_without_catch_table_rows": sum(
            "catch_table_absent_not_verified_zero" in r["flags"] for r in rows
        ),
        "explicit_zero_trips_verified": 0,
        "quota_added": 0,
        "quality_flags": dict(Counter(f for r in rows for f in r["flags"])),
        "rights_status": catalogue["rights_status"],
    }
    return (
        rows,
        audit,
        [
            {**a, "license": catalogue["license"], "attribution": catalogue["attribution"]}
            for a in assets
        ],
    )

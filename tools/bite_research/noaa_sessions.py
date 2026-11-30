"""Prepare one MRIP public-use unit per interview with explicit catch/exposure scope."""

from __future__ import annotations

import argparse
import csv
import hashlib
import io
import json
import math
import re
import zipfile
from collections import Counter, defaultdict
from datetime import date
from pathlib import Path

from .session_corpus import fetch_asset, verify, write_json

CATALOGUE = Path(__file__).with_name("noaa_sources.json")
SOURCE = "noaa_mrip2024"
UNPACKED_LIMIT = 512 * 1024 * 1024
CONTINENTAL_FIPS = {
    1,
    2,
    4,
    5,
    6,
    8,
    9,
    10,
    11,
    12,
    13,
    16,
    17,
    18,
    19,
    20,
    21,
    22,
    23,
    24,
    25,
    26,
    27,
    28,
    29,
    30,
    31,
    32,
    33,
    34,
    35,
    36,
    37,
    38,
    39,
    40,
    41,
    42,
    44,
    45,
    46,
    47,
    48,
    49,
    50,
    51,
    53,
    54,
    55,
    56,
    72,
    78,
}


def text(value):
    value = str(value).strip() if value is not None else ""
    return None if value in {"", ".", "NA", "N/A"} else value


def number(value):
    try:
        result = float(value)
    except (TypeError, ValueError):
        return None
    return result if math.isfinite(result) and result >= 0 else None


def hashed(value):
    return hashlib.sha256(value.encode()).hexdigest() if value else None


def interview_link(value, year, wave):
    value = text(value)
    return (
        hashed(f"noaa_mrip|{year}|{wave}|{value}")
        if value and re.fullmatch(r"\d{16}", value)
        else None
    )


def region(state):
    value = number(state)
    if value is None or not value.is_integer():
        return "Unresolved"
    if int(value) in {15, 60, 66, 69}:
        return "Oceania"
    return "North America" if int(value) in CONTINENTAL_FIPS else "Unresolved"


def completed(trip):
    """CELLTYPE is an estimation-cell property, supplemented by shore ADD_HRS."""
    cell = text(trip.get("celltype"))
    additional = number(trip.get("add_hrs"))
    if additional is not None and additional > 0:
        return False, "incomplete_reported_additional_hours"
    if cell == "1":
        return True, "complete_only_source_cell"
    if cell == "3":
        return False, "incomplete_only_source_cell"
    if cell in {"2", None} and trip.get("mode_fx") in {"1", "2", "3"}:
        if additional == 0:
            return True, "shore_no_additional_hours_reported"
    if cell is None and trip.get("mode_fx") in {"5", "7"}:
        return True, "completed_boat_access_intercept_protocol"
    return False, "trip_completion_unknown"


def interview_day(identifier, year, month):
    if not re.fullmatch(r"\d{16}", identifier):
        return None
    try:
        day = date(int(identifier[5:9]), int(identifier[9:11]), int(identifier[11:13]))
    except ValueError:
        return None
    return day.isoformat() if day.year == year and day.month == month else None


def normalize(trips, catches, factory, *, year, wave):
    """Preserve adjusted totals separately; do not divide group fish by guessed people."""
    keyed = {}
    synthetic = 0
    for trip in trips:
        key = text(trip.get("id_code"))
        if key is None or key in keyed:
            raise ValueError("Missing or duplicate NOAA interview identity")
        keyed[key] = trip
        if trip.get("month") == "99":
            synthetic += 1
    linked = defaultdict(list)
    seen = set()
    for catch in catches:
        key = text(catch.get("id_code"))
        if key not in keyed:
            raise ValueError("NOAA catch lacks a matching interview")
        identity = (key, text(catch.get("sp_code")))
        if identity in seen:
            raise ValueError("Duplicate NOAA interview/species catch record")
        seen.add(identity)
        linked[key].append(catch)
    output = []
    for identifier, trip in keyed.items():
        if trip.get("month") == "99":
            continue
        month = number(trip.get("month"))
        if (
            month is None
            or not month.is_integer()
            or not 1 <= month <= 12
            or number(trip.get("year")) != year
            or number(trip.get("wave")) != wave
        ):
            raise ValueError("NOAA interview does not match its year/wave partition")
        month = int(month)
        flags = {
            "marine_survey",
            "survey_design_required",
            "no_environmental_covariates",
            "interview_day_not_verified_fishing_start",
            "respondent_hours_rounded_to_half_hour",
            "intercept_site_is_not_fishing_location",
            "source_target_taxonomy_unresolved",
        }
        day = interview_day(identifier, year, month)
        if day is None:
            flags.add("interview_date_unreadable_or_partition_mismatch")
        is_complete, completion_basis = completed(trip)
        if not is_complete:
            flags.add(completion_basis)
        if trip.get("celltype") == "1" and (number(trip.get("add_hrs")) or 0) > 0:
            flags.add("trip_completion_source_conflict")
        contributors = text(trip.get("cntrbtrs"))
        separable = text(trip.get("sep_fish"))
        available = text(trip.get("catch"))
        individual = (
            available in {"1", "2"} and separable in {"1", "8"} and contributors in {"1", "88"}
        )
        if available == "3":
            flags.add("available_catch_on_another_interview_form")
        if separable == "2":
            flags.add("group_catch_not_separable")
        if not individual:
            flags.add("individual_catch_allocation_unconfirmed")
        if trip.get("gear") != "1":
            flags.add("hook_and_line_not_confirmed")
        imputed = trip.get("imp_rec") == "1" or any(
            row.get("imp_rec") == "1" for row in linked[identifier]
        )
        if imputed:
            flags.add("imputed_interview")
        hours = number(trip.get("hrsf"))
        if hours is None or hours == 0:
            flags.add("positive_effort_unavailable")
        outcomes = {}
        counts = []
        explicit_blank_zero = False
        for catch in linked[identifier]:
            code = text(catch.get("sp_code"))
            source_taxon = "noaa_sp_code:" + code if code else "unspecified"
            adjusted = number(catch.get("tot_cat"))
            components = {
                name: number(catch.get(name))
                for name in ("claim_unadj", "harvest_unadj", "release_unadj")
            }
            unadjusted = (
                sum(components.values())
                if all(value is not None for value in components.values())
                else None
            )
            if unadjusted is not None and not unadjusted.is_integer():
                flags.add("unadjusted_fractional_fish_count_requires_review")
                unadjusted = None
            if adjusted is None:
                flags.add("adjusted_catch_total_missing_or_invalid")
            if unadjusted is None:
                flags.add("unadjusted_catch_total_missing_or_invalid")
            if adjusted is not None and unadjusted is not None and adjusted != unadjusted:
                flags.add("source_adjusted_catch_differs_from_unadjusted")
            if code is None:
                flags.add("catch_species_unspecified")
                explicit_blank_zero |= adjusted == 0 and unadjusted == 0
                if adjusted not in {None, 0} or unadjusted not in {None, 0}:
                    flags.add("positive_unspecified_species_catch")
            counts.append(unadjusted)
            outcomes[source_taxon] = {
                "source_species_label": text(catch.get("common")),
                "count": unadjusted if individual else None,
                "source_unadjusted_count": unadjusted,
                "source_adjusted_count": adjusted,
                "source_unadjusted_components": components,
                "catch_weight": number(catch.get("wp_catch")),
            }
        if not counts:
            flags.add("catch_record_missing_not_verified_zero")
        reported_total = sum(counts) if counts and all(c is not None for c in counts) else None
        confirmed_total = reported_total if individual else None
        observed_session = is_complete and individual and not imputed and trip.get("gear") == "1"
        ready = observed_session and hours is not None and hours > 0 and confirmed_total is not None
        targets = [
            ("noaa_sp_code:" + code, text(trip.get(field + "_common")))
            for field in ("prim1", "prim2")
            if (code := text(trip.get(field)))
        ]
        state = text(trip.get("st"))
        party_cluster = interview_link(trip.get("prt_code"), year, wave)
        if party_cluster is None:
            flags.add("party_cluster_missing_or_unreadable")
        output.append(
            factory(
                SOURCE,
                hashed(f"noaa_mrip|{year}|{wave}|{identifier}"),
                "angling_session" if observed_session else "creel_interview",
                region(state),
                "US:marine:unresolved:state_fips:" + (state or "unknown"),
                country="US",
                local_date=day,
                outcomes=outcomes,
                effort=hours,
                effort_unit="respondent_hours_at_intercept",
                rate_ready=ready,
                flags=sorted(flags),
                context={
                    "source_target_codes": [t[0] for t in targets],
                    "source_target_labels": [t[1] for t in targets],
                    "source_state_fips": state,
                    "source_month": f"{year}-{month:02}",
                    "local_date_meaning": "Interview day; fishing start and catch time are unknown.",
                    "source_completion_cell_code": text(trip.get("celltype")),
                    "completion_basis": completion_basis,
                    "source_available_catch_code": available,
                    "source_catch_separability_code": separable,
                    "source_available_catch_contributors_code": contributors,
                    "individual_catch_allocation_confirmed": individual,
                    "source_boat_party_size": number(trip.get("party")),
                    "party_cluster_hash": party_cluster,
                    "group_catch_leader_hash": interview_link(trip.get("leader"), year, wave),
                    "source_fishing_mode_code": text(trip.get("mode_fx")),
                    "source_fishing_area_code": text(trip.get("area_x")),
                    "source_gear_code": text(trip.get("gear")),
                    "expected_additional_hours": number(trip.get("add_hrs")),
                    "source_reported_unadjusted_total": reported_total,
                    "individual_unadjusted_total": confirmed_total,
                    "explicit_unspecified_zero_record": explicit_blank_zero,
                    "source_catch_rows": len(counts),
                    "intercept_site_hash": hashed(f"{state}:{trip.get('intsite')}")
                    if text(trip.get("intsite"))
                    else None,
                    "survey_design": {
                        "stratum_hash": hashed(text(trip.get("strat_id"))),
                        "variance_cell_hash": hashed(text(trip.get("var_id"))),
                        "psu_hash": hashed(text(trip.get("psu_id"))),
                        "interview_weight": number(trip.get("wp_int")),
                        "wave": wave,
                        "alternate_estimation_code": text(trip.get("alt_flag")),
                    },
                    "independence_scope": "One angler-trip interview; party/shared-catch links support clustering. Repeat anglers across trips are unknown.",
                },
            )
        )
    return output, synthetic


def csv_rows(archive, name, required):
    with archive.open(name) as stream:
        reader = csv.DictReader(io.TextIOWrapper(stream, encoding="utf-8-sig"))
        headers = [h.lower() for h in reader.fieldnames or []]
        if len(headers) != len(set(headers)) or not required <= set(headers):
            raise ValueError("NOAA CSV schema changed")
        for row in reader:
            if None in row or any(value is None for value in row.values()):
                raise ValueError("Malformed NOAA CSV row")
            yield {key.lower(): value.strip() for key, value in row.items()}


def prepare(data, factory, *, year):
    rows = []
    synthetic = 0
    observed_ids = set()
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        if (
            len(archive.infolist()) > 1000
            or sum(i.file_size for i in archive.infolist()) > UNPACKED_LIMIT
        ):
            raise ValueError("NOAA archive exceeds unpacked budget")
        members = {}
        for name in archive.namelist():
            match = re.fullmatch(r"(trip|catch)_(\d{4})([1-6])\.csv", Path(name).name, re.I)
            if match and int(match[2]) == year:
                key = (match[1].lower(), int(match[3]))
                if key in members:
                    raise ValueError("Duplicate NOAA archive member")
                members[key] = name
        waves = sorted({key[1] for key in members})
        if not waves:
            raise ValueError("NOAA requested year absent")
        for wave in waves:
            if not all((kind, wave) in members for kind in ("trip", "catch")):
                raise ValueError("NOAA wave requires trip and catch tables")
            trips = list(
                csv_rows(
                    archive,
                    members["trip", wave],
                    {"id_code", "year", "wave", "month", "st", "hrsf"},
                )
            )
            for trip in trips:
                if trip.get("month") != "99":
                    if trip["id_code"] in observed_ids:
                        raise ValueError("NOAA interview repeated across time partitions")
                    observed_ids.add(trip["id_code"])
            catches = csv_rows(archive, members["catch", wave], {"id_code", "sp_code", "tot_cat"})
            batch, excluded = normalize(trips, catches, factory, year=year, wave=wave)
            rows.extend(batch)
            synthetic += excluded
    if len(rows) != len({r["unit_key"] for r in rows}):
        raise ValueError("Duplicate prepared NOAA interview identity")
    return rows, synthetic


def audit_rows(rows, synthetic):
    targets = defaultdict(Counter)
    target_parties = defaultdict(set)
    for row in rows:
        context = row["context"]
        for code, label in set(
            zip(context["source_target_codes"], context["source_target_labels"], strict=True)
        ):
            target = targets[(code, label)]
            target["interviews"] += 1
            target["rate_ready_sessions"] += row["rate_ready"]
            target["ready_zero_sessions"] += (
                row["rate_ready"] and context["individual_unadjusted_total"] == 0
            )
            if row["rate_ready"] and context["party_cluster_hash"]:
                target_parties[(code, label)].add(context["party_cluster_hash"])
    return {
        "observed_interview_units": len(rows),
        "excluded_synthetic_effort_records": synthetic,
        "source_catch_rows": sum(r["context"]["source_catch_rows"] for r in rows),
        "rate_ready_individual_sessions": sum(r["rate_ready"] for r in rows),
        "rate_ready_individual_zero_sessions": sum(
            r["rate_ready"] and r["context"]["individual_unadjusted_total"] == 0 for r in rows
        ),
        "explicit_unspecified_zero_interviews": sum(
            r["context"]["explicit_unspecified_zero_record"] for r in rows
        ),
        "explicit_unspecified_zero_on_other_form": sum(
            r["context"]["explicit_unspecified_zero_record"]
            and r["context"]["source_available_catch_code"] == "3"
            for r in rows
        ),
        "explicit_unspecified_zero_allocation_unconfirmed": sum(
            r["context"]["explicit_unspecified_zero_record"]
            and not r["context"]["individual_catch_allocation_confirmed"]
            for r in rows
        ),
        "rate_ready_by_region": dict(Counter(r["region"] for r in rows if r["rate_ready"])),
        "identified_party_clusters": len(
            {r["context"]["party_cluster_hash"] for r in rows if r["context"]["party_cluster_hash"]}
        ),
        "rate_ready_identified_party_clusters": len(
            {
                r["context"]["party_cluster_hash"]
                for r in rows
                if r["rate_ready"] and r["context"]["party_cluster_hash"]
            }
        ),
        "units_by_kind": dict(Counter(r["kind"] for r in rows)),
        "units_by_region": dict(Counter(r["region"] for r in rows)),
        "completion_basis": dict(Counter(r["context"]["completion_basis"] for r in rows)),
        "quality_flags": dict(Counter(f for r in rows for f in r["flags"])),
        "targets": [
            {
                "source_code": code,
                "source_label": label,
                **dict(counts),
                "rate_ready_identified_party_clusters": len(target_parties[(code, label)]),
            }
            for (code, label), counts in sorted(
                targets.items(), key=lambda p: (p[0][0], p[0][1] or "")
            )
        ],
        "quota_added": 0,
        "cohort": "Existing NOAA 2024 import; regrouping species rows is not a new sample.",
        "readiness_scope": "Individual unadjusted catch on completed hook-and-line interviews per reported hours; survey design, repeat-angler clustering and taxonomy review remain necessary.",
    }


def load_batch(root, factory, *, fetch=False):
    catalogue = json.loads(CATALOGUE.read_text())
    assets = catalogue["assets"]
    if sum(a["bytes"] for a in assets) > catalogue["download_budget_bytes"]:
        raise ValueError("NOAA download budget exceeded")
    data = None
    inventory = []
    for asset in assets:
        if fetch:
            fetch_asset(root, asset)
        payload = (root / asset["path"]).read_bytes()
        verify(payload, asset)
        if asset["path"] == "ps_2024_csv.zip":
            if data is not None:
                raise ValueError("Duplicate NOAA archive asset")
            data = payload
        inventory.append(
            {
                **asset,
                "source": SOURCE,
                "license": "US-public-domain",
                "attribution": "NOAA Fisheries MRIP public-use survey data, 2024; variable definitions CAL2026.",
            }
        )
    if data is None:
        raise ValueError("Pinned NOAA 2024 archive missing")
    rows, synthetic = prepare(data, factory, year=catalogue["year"])
    audit = audit_rows(rows, synthetic)
    audit["archive_sha256"] = hashlib.sha256(data).hexdigest()
    return rows, audit, inventory


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path("research-data/noaa-20261130"))
    args = parser.parse_args()
    from .corpus_merge import unit

    _, audit, _ = load_batch(args.data, unit)
    write_json(args.data / "session-audit.json", audit)
    print(json.dumps({k: v for k, v in audit.items() if k != "targets"}))


if __name__ == "__main__":
    main()

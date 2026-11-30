"""Import pinned population observations and partial creel rows without inflating trips."""

from __future__ import annotations

import csv
import io
import json
import math
import re
import shutil
import subprocess
import zipfile
from collections import Counter, defaultdict
from datetime import date
from pathlib import Path

from .session_corpus import fetch_asset, verify

CATALOGUE = Path(__file__).with_name("field_survey_sources.json")


def number(value):
    try:
        result = float(value)
    except (ValueError, TypeError):
        return None
    return result if math.isfinite(result) else None


def exact_date(value):
    try:
        return date.fromisoformat(value).isoformat()
    except (ValueError, TypeError):
        return None


def tsv(archive, name):
    with archive.open(name) as stream:
        yield from csv.DictReader(io.TextIOWrapper(stream, encoding="utf-8"), delimiter="\t")


def german_units(path, factory):
    measurements = defaultdict(list)
    with zipfile.ZipFile(path) as archive:
        if sum(i.file_size for i in archive.infolist()) > 400_000_000:
            raise ValueError("Population archive exceeds expansion cap")
        for row in tsv(archive, "measurementorfacts.txt"):
            measurements[row["id"]].append(
                {k: row[k] for k in ("measurementType", "measurementValue", "measurementUnit")}
            )
        seen = set()
        for row in tsv(archive, "occurrence.txt"):
            key = row["id"]
            if key in seen:
                raise ValueError("Duplicate population occurrence ID")
            seen.add(key)
            count = number(row["individualCount"])
            if count is not None and (count < 0 or not count.is_integer()):
                raise ValueError("Invalid population count")
            latitude, longitude = number(row["decimalLatitude"]), number(row["decimalLongitude"])
            if (
                latitude is None
                or longitude is None
                or not (-90 <= latitude <= 90 and -180 <= longitude <= 180)
            ):
                latitude = longitude = None
            flags = ["monitoring_not_angling_session", "method_specific_population_context"]
            if count == 0:
                flags += [
                    "publisher_completed_zero_not_direct_absence",
                    "source_status_present_with_zero_count",
                ]
            yield factory(
                "germany_rlf",
                key,
                "population_species_observation",
                "Eurasia",
                "germany_rlf:" + row["locationID"],
                country="DE",
                local_date=exact_date(row["eventDate"]),
                outcomes={
                    row["scientificName"]: {
                        "survey_count": int(count) if count is not None else None
                    }
                },
                flags=flags,
                context={
                    "source_event_id": row["eventID"],
                    "event_id_scope": "occurrence_specific_not_independent_survey",
                    "site_date_cluster": row["locationID"] + ":" + row["eventDate"],
                    "source_event_date": row["eventDate"],
                    "source_status": row["occurrenceStatus"],
                    "habitat": row["habitat"],
                    "sampling_protocol": row["samplingProtocol"],
                    "locality": row["locality"],
                    "source_coordinates": {
                        "latitude": latitude,
                        "longitude": longitude,
                        "datum": row["geodeticDatum"],
                    },
                    "measurements": measurements.pop(key, []),
                    "effort_scope": "survey_protocol_not_angler_hours",
                },
            )
        if measurements:
            raise ValueError("Measurement extension has unmatched occurrence IDs")


REACHES = {
    2: "Upper Oldman River",
    3: "Middle Oldman River",
    4: "Lower Oldman River",
    5: "Livingstone River",
    6: "Dutch Creek",
    7: "Racehorse Creek",
}
ROW = re.compile(
    r"^\s*(\d+)\s+(2018-\d{2}-\d{2})\s+(\d+|SAA)\s+(\d+(?:\.\d+)?|NA)\s+(Y|N|NA)\s+(.+?)\s+(WSCT|CRTR|RNTR|BLTR|MNWH|NA)\s+(\d+|NA)\s*$"
)


def oldman_units(text, factory):
    """Keep species continuation rows separate until the SAA convention is verified."""
    current = None
    seen = {}
    for page_number, page in enumerate(text.split("\f"), 1):
        heading = re.search(r"Appendix ([2-7])\.", page)
        if heading:
            # Contents pages name several appendices but contain no data rows.
            if not re.search(r"^\s*\d+\s+2018-", page, re.M):
                continue
            current = int(heading[1])
        if current is None:
            continue
        for line in page.splitlines():
            if not re.match(r"^\s*\d+\s+2018-", line):
                continue
            match = ROW.fullmatch(line)
            if not match:
                raise ValueError(f"Unparsed creel row on PDF page {page_number}")
            index, day, anglers, hours, complete, _, taxon, count = match.groups()
            key = f"appendix:{current}:row:{index}"
            if key in seen:
                previous_values, previous_row = seen[key]
                if previous_values != match.groups():
                    raise ValueError("Conflicting duplicate appendix row")
                previous_row["context"]["pdf_pages"].append(page_number)
                continue
            if exact_date(day) is None:
                raise ValueError("Invalid creel date")
            flags = [
                "interview_row_not_independent_closed_trip",
                "target_species_unreported",
                "source_na_not_zero",
            ]
            if anglers == "SAA":
                flags.append("species_continuation_link_unresolved")
            if complete == "N":
                flags.append("incomplete_trip")
            record = factory(
                "oldman2018",
                key,
                "creel_interview_row",
                "North America",
                "CA:oldman2018:" + str(current),
                country="CA",
                local_date=day,
                outcomes={}
                if taxon == "NA"
                else {
                    "source-code:" + taxon: {
                        "recorded_count": int(count) if count != "NA" else None
                    }
                },
                flags=flags,
                context={
                    "river_reach": REACHES[current],
                    "pdf_pages": [page_number],
                    "source_row": int(index),
                    "source_angler_count": anglers,
                    "reported_trip_hours": number(hours),
                    "completed_trip": complete,
                    "source_species_code": taxon,
                    "source_fish_total": count,
                    "effort_status": "reported_time_at_interview_not_verified_closed_session",
                },
            )

            seen[key] = (match.groups(), record)
    yield from (record for _, record in seen.values())


def load_batch(root, factory, *, fetch=False):
    catalogue = json.loads(CATALOGUE.read_text())
    if sum(a["bytes"] for a in catalogue["assets"]) > catalogue["download_budget_bytes"]:
        raise ValueError("Field survey download budget exceeded")
    for asset in catalogue["assets"]:
        if fetch:
            fetch_asset(root, asset)
        verify((root / asset["path"]).read_bytes(), asset)
    records = list(german_units(root / "germany-v1.12.zip", factory))
    reader = shutil.which("pdftotext")
    status = "optional_pdftotext_missing"
    if reader:
        # Fixed converter and a SHA-256-verified local PDF; no shell is used.
        result = subprocess.run(  # noqa: S603
            [reader, "-layout", str(root / "Oldman_creel_survey_raw.pdf"), "-"],
            check=True,
            capture_output=True,
            text=True,
        )
        records += list(oldman_units(result.stdout, factory))
        status = "loaded_partial_interview_rows"
    counts = Counter(r["kind"] for r in records)
    german = [r for r in records if r["source_id"] == "germany_rlf"]
    oldman = [r for r in records if r["source_id"] == "oldman2018"]
    audit = {
        "units_by_kind": dict(counts),
        "oldman_status": status,
        "germany_sites": len({r["waterbody_key"] for r in german}),
        "germany_site_dates": len({r["context"]["site_date_cluster"] for r in german}),
        "germany_taxon_labels": len({next(iter(r["outcomes"])) for r in german}),
        "publisher_completed_zeros": sum(
            "publisher_completed_zero_not_direct_absence" in r["flags"] for r in german
        ),
        "oldman_numeric_angler_rows": sum(
            r["context"]["source_angler_count"] != "SAA" for r in oldman
        ),
        "oldman_reported_angler_hours": sum(
            (r["context"]["reported_trip_hours"] or 0)
            * (number(r["context"]["source_angler_count"]) or 0)
            for r in oldman
        ),
        "oldman_saa_rows": sum(r["context"]["source_angler_count"] == "SAA" for r in oldman),
        "oldman_completed_numeric_rows": sum(r["context"]["completed_trip"] == "Y" for r in oldman),
        "oldman_paper_totals": {"anglers": 958, "angler_hours": 2385.25},
        "oldman_reconciliation": "unresolved_appendix_totals_differ_from_table3",
        "oldman_duplicated_printed_rows": sum(len(r["context"]["pdf_pages"]) - 1 for r in oldman),
        "quota_added": 0,
        "mycatch_xlsx": "archived_daily_means_no_dates_taxa_or_sample_sizes_not_raw_sessions",
        "bow_pdf": "archived_survey_report_not_individual_interview_export",
    }
    source_meta = {s["id"]: s for s in catalogue["sources"]}
    inventory = [
        {
            **a,
            "license": source_meta[a["source"]]["license"],
            "attribution": source_meta[a["source"]]["attribution"],
        }
        for a in catalogue["assets"]
    ]
    return records, audit, inventory

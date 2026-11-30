"""Read original VLIZ sampling events and measurements without multiplying maritime zones."""

from __future__ import annotations

import csv
import io
import json
import uuid
import zipfile
from collections import Counter, defaultdict
from pathlib import Path

from .field_surveys import exact_date, number
from .session_corpus import fetch_asset, verify

CATALOGUE = Path(__file__).with_name("belgium_sources.json")
ANGLING = {"Boat angling", "Beach angling", "Pier-jetty angling"}
COUNTRIES = {
    "Belgium": "BE",
    "Nederland": "NL",
    "France": "FR",
    "Verenigd Koninkrijk": "GB",
    "Norway": "NO",
    "Greece": "GR",
    "Spain": "ES",
}
TYPES = {
    "catchCategory",
    "individualCount",
    "SamplingEffortInMinutes",
    "BaitType",
    "samplingProtocol",
    "NumberOfNets",
    "weight",
    "length",
    "SamplingNetType",
}
FATES = {
    "Retained": "harvested",
    "Released": "released",
    "Released – undersized": "released",
    "Released – good size": "released",
}


def read_archive(path):
    with zipfile.ZipFile(path) as archive:
        if sum(i.file_size for i in archive.infolist()) > 40_000_000:
            raise ValueError("Belgian archive expansion exceeds budget")
        tables = []
        for name in ("event.txt", "occurrence.txt", "extendedmeasurementorfact.txt"):
            with archive.open(name) as stream:
                tables.append(
                    list(
                        csv.DictReader(
                            io.TextIOWrapper(stream, encoding="utf-8-sig"), delimiter="\t"
                        )
                    )
                )
    return tables


def canonical(value):
    return json.dumps(value, sort_keys=True, ensure_ascii=False)


def numeric_measure(values, name, unit):
    measure = values.get(name)
    if not measure or measure[1] != unit:
        return None
    value = number(measure[0])
    return value if value is not None and value >= 0 else None


def taxon_outcomes(details):
    grouped = defaultdict(list)
    for item in details:
        grouped[item["source_taxon"]].append(item)
    outcomes = {}
    for name, items in grouped.items():
        result = {}
        for fate in (None, "harvested", "released", "unknown"):
            subset = items if fate is None else [i for i in items if i["fate"] == fate]
            result["count" if fate is None else fate + "_count"] = (
                sum(i["count"] for i in subset)
                if all(i["count"] is not None for i in subset)
                else None
            )
        known_mass = [i["mass_kg"] for i in items if i["mass_kg"] is not None]
        result["reported_mass_kg"] = sum(known_mass) if known_mass else None
        result["mass_complete"] = len(known_mass) == len(items)
        outcomes["source-taxon:" + name] = result
    return outcomes


def units(events, occurrences, measurements, factory):
    event_by_id = {e["id"]: e for e in events}
    if len(event_by_id) != len(events):
        raise ValueError("Duplicate Belgian source event ID")
    occurrence_by_id = {o["occurrenceID"]: o for o in occurrences}
    if len(occurrence_by_id) != len(occurrences):
        raise ValueError("Duplicate Belgian occurrence ID")
    measured = defaultdict(dict)
    unknown_types = set()
    for row in measurements:
        key = (row["id"], row["occurrenceID"])
        if key[0] not in event_by_id:
            raise ValueError("Measurement has no source event")
        if key[1] and (key[1] not in occurrence_by_id or occurrence_by_id[key[1]]["id"] != key[0]):
            raise ValueError("Measurement occurrence link is invalid")
        name = row["measurementType"]
        value = [row["measurementValue"], row["measurementUnit"]]
        if name in measured[key] and measured[key][name] != value:
            raise ValueError("Conflicting Belgian measurement")
        measured[key][name] = value
        if name not in TYPES:
            unknown_types.add(name)
    catches = defaultdict(list)
    for row in occurrences:
        event_id = row["id"]
        if event_id not in event_by_id or row["eventID"] != event_id:
            raise ValueError("Occurrence has no matching source event")
        measures = measured[(event_id, row["occurrenceID"])]
        count_measure = measures.get("individualCount")
        if count_measure and count_measure != [row["individualCount"], "dimensionless"]:
            raise ValueError("Core count and measured count disagree")
        count = number(row["individualCount"])
        if count is not None and (count < 0 or not count.is_integer()):
            count = None
        catch_category = measures.get("catchCategory", [None])[0]
        catches[event_id].append(
            {
                "source_taxon": row["scientificName"],
                "source_taxon_id": row["scientificNameID"],
                "source_count": row["individualCount"],
                "count": int(count) if count is not None else None,
                "source_occurrence_status": row["occurrenceStatus"],
                "fate": FATES.get(catch_category, "unknown"),
                "source_catch_category": catch_category,
                "mass_kg": numeric_measure(measures, "weight", "kilograms"),
                "length_m": (
                    value / 100
                    if (value := numeric_measure(measures, "length", "centimetres")) is not None
                    else None
                ),
                "source_measurements": measures,
            }
        )
    grouped = defaultdict(list)
    for event in events:
        if event["eventID"] != event["id"]:
            raise ValueError("Event core identity mismatch")
        key = event["eventID"].split("_")[0]
        uuid.UUID(key)
        grouped[key].append(event)
    output, stats = [], Counter()
    for key, group in grouped.items():
        first = group[0]
        vectors = {canonical(sorted(catches[e["id"]], key=canonical)) for e in group}
        event_measures = {canonical(measured[(e["id"], "")]) for e in group}
        conflict = (
            len(vectors) > 1
            or len(event_measures) > 1
            or any(
                len({e[field] for e in group}) > 1
                for field in ("eventDate", "country", "samplingProtocol")
            )
        )
        protocol = first["samplingProtocol"]
        measures = measured[(first["id"], "")]
        minutes = numeric_measure(measures, "SamplingEffortInMinutes", "minutes")
        date = exact_date(first["eventDate"].split("T")[0]) if first["eventDate"] else None
        flags = [
            "marine_recreational_diary",
            "published_occurrences_do_not_establish_zero_trip_frame",
            "target_species_not_reported_not_inferred_from_catch",
            "reported_trip_time_not_person_time",
            "source_midnight_timestamp_not_capture_clock",
            "coarse_maritime_zones_not_fishing_points",
            "generic_portal_terms_conflict_product_export_requires_review",
        ]
        if len(group) > 1:
            stats["multizone_report_clusters"] += 1
            flags.append("same_report_repeated_across_zones_effort_counted_once")
        if conflict:
            flags.append("multizone_report_conflict_requires_review")
            stats["conflicting_report_clusters"] += 1
        if unknown_types:
            flags.append("unreviewed_measurement_types")
        details = catches[first["id"]] if not conflict else []
        valid_counts = bool(details) and all(c["count"] is not None for c in details)
        total = sum(c["count"] for c in details) if valid_counts else None
        ready = bool(
            protocol in ANGLING
            and valid_counts
            and minutes
            and date
            and not conflict
            and not unknown_types
        )
        country = COUNTRIES.get(first["country"])
        outcomes = taxon_outcomes(details)
        outcomes["source-assemblage:all_counted_organisms"] = {"count": total}
        output.append(
            factory(
                "belgian_recreational_fisheries",
                key,
                "angling_session" if protocol in ANGLING else "non_angling_recreational_report",
                "Eurasia",
                (country or "unresolved") + ":marine:unresolved",
                country=country,
                local_date=date if not conflict else None,
                outcomes=outcomes,
                effort=minutes * 60 if minutes is not None and not conflict else None,
                effort_unit="reported_trip_seconds",
                rate_ready=ready,
                flags=flags,
                context={
                    "source_protocol": protocol,
                    "source_date_values": sorted({e["eventDate"] for e in group}),
                    "source_protocol_values": sorted({e["samplingProtocol"] for e in group}),
                    "source_country_labels": sorted({e["country"] for e in group}),
                    "source_zone_events": [
                        {
                            "source_event_id": e["id"],
                            "locality": e["locality"],
                            "latitude": number(e["decimalLatitude"]),
                            "longitude": number(e["decimalLongitude"]),
                            "coordinate_uncertainty_m": number(e["coordinateUncertaintyInMeters"]),
                        }
                        for e in group
                    ],
                    "source_event_measurements": measures,
                    "conflicting_event_measurement_versions": [
                        json.loads(v) for v in sorted(event_measures)
                    ]
                    if conflict
                    else [],
                    "source_catch_details": details,
                    "conflicting_zone_catch_versions": [json.loads(v) for v in sorted(vectors)]
                    if conflict
                    else [],
                    "unreviewed_measurement_types": sorted(unknown_types),
                },
            )
        )
    stats.update(
        {
            "source_zone_events": len(events),
            "source_occurrences": len(occurrences),
            "source_measurements": len(measurements),
            "report_uuid_clusters": len(output),
            "angling_reports": sum(r["kind"] == "angling_session" for r in output),
            "rate_ready_partial_reports": sum(r["rate_ready"] for r in output),
            "explicit_zero_count_reports": sum(
                r["outcomes"]["source-assemblage:all_counted_organisms"]["count"] == 0
                for r in output
            ),
            "quota_added": 0,
        }
    )
    return output, dict(stats)


def load_batch(root, factory, *, fetch=False):
    catalogue = json.loads(CATALOGUE.read_text())
    if sum(a["bytes"] for a in catalogue["assets"]) > catalogue["download_budget_bytes"]:
        raise ValueError("Belgian download budget exceeded")
    for asset in catalogue["assets"]:
        if fetch:
            fetch_asset(root, asset)
        verify((root / asset["path"]).read_bytes(), asset)
    output, audit = units(*read_archive(root / "dwca.zip"), factory)
    return (
        output,
        audit,
        [
            {**a, "license": "CC-BY-4.0", "attribution": catalogue["attribution"]}
            for a in catalogue["assets"]
        ],
    )

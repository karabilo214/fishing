"""Join NIES stationary-net counts and mass as population context, never angling trips."""

from __future__ import annotations

import json
from collections import Counter
from datetime import date, timedelta
from pathlib import Path

from .field_surveys import number
from .session_corpus import fetch_asset, verify

CATALOGUE = Path(__file__).with_name("nies_fish_sources.json")
NONFISH_FAMILIES = {"Palaemonidae", "Varunidae", "Ranidae"}


def table(rows, header_index):
    rows = dict(rows)
    header = rows[header_index]
    family = rows[header_index - 1]
    if [header.get(c) for c in "ABCD"] != ["Date", "Station", "Measurement remarks", "Species"]:
        raise ValueError("NIES source table schema changed")
    columns = {c: name.strip() for c, name in header.items() if c not in {"A", "B", "C", "D"}}
    if len(set(columns.values())) != len(columns):
        raise ValueError("Duplicate source taxon")
    data = {}
    for index, row in rows.items():
        if index <= header_index or not row.get("A"):
            continue
        serial = number(row["A"])
        if serial is None or not serial.is_integer() or not 35000 <= serial <= 50000:
            raise ValueError("Invalid NIES calendar serial")
        day = (date(1899, 12, 30) + timedelta(days=serial)).isoformat()
        key = (day, row.get("B"), row.get("C"))
        if key in data:
            raise ValueError("Duplicate source survey identity")
        data[key] = {
            name: {"raw": row.get(c), "family": family.get(c, "").strip()}
            for c, name in columns.items()
        }
    return data


def nonnegative(raw, *, integer=False):
    value = number(raw)
    if value is None or value < 0 or (integer and not value.is_integer()):
        return None
    return int(value) if integer else value


def units(density_rows, biomass_rows, factory, stations):
    counts, masses = table(density_rows, 17), table(biomass_rows, 18)
    if set(counts) != set(masses):
        raise ValueError("NIES count and mass surveys do not align")
    output = []
    for key, values in counts.items():
        day, station, method = key
        if station not in stations:
            raise ValueError("Unreviewed NIES station")
        if set(values) != set(masses[key]):
            raise ValueError("NIES count and mass taxa do not align")
        flags = [
            "monitoring_not_angling_session",
            "net_catch_not_absolute_lake_density",
            "stationary_net_system_not_three_independent_trips",
            "station_reference_not_angler_position",
            "possible_gbif_mirror_not_independent_source",
        ]
        if method != "Stationary net (normal)":
            flags.append("modified_gear_exclude_from_unqualified_method_comparison")
        outcomes, details = {}, {}
        for name, value in values.items():
            count = nonnegative(value["raw"], integer=True)
            abundance = nonnegative(value["raw"])
            mass = nonnegative(masses[key][name]["raw"])
            cell_flags = []
            if abundance is not None and not abundance.is_integer():
                cell_flags.append("fractional_source_abundance_not_rounded_to_fish_count")
            if (count == 0 and mass is not None and mass > 0) or (
                count is not None and count > 0 and mass == 0
            ):
                cell_flags.append("source_count_mass_consistency_requires_review")
            outcomes["source-taxon:" + name] = {
                "survey_count": count,
                "survey_abundance_value": abundance,
                "survey_mass_kg": mass / 1000 if mass is not None else None,
            }
            details[name] = {
                "family": value["family"],
                "source_count": value["raw"],
                "source_mass_g": masses[key][name]["raw"],
                "quality_flags": cell_flags,
                "taxon_scope": "non_fish"
                if value["family"] in NONFISH_FAMILIES
                else "fish_or_unresolved",
            }
        if all(
            v["survey_abundance_value"] is None and v["survey_mass_kg"] is None
            for v in outcomes.values()
        ):
            flags.append("all_measurements_missing_not_zero_catch_or_completed_survey")
        output.append(
            factory(
                "nies_kasumigaura_fish",
                ":".join(key),
                "population_survey",
                "Eurasia",
                "JP:kasumigaura",
                country="JP",
                local_date=day,
                outcomes=outcomes,
                effort=86400,
                effort_unit="stationary_net_system_seconds",
                flags=flags,
                context={
                    "source_station": station,
                    "source_monitoring_date": day,
                    "source_method": method,
                    "source_taxon_details": details,
                    "reference_location": stations[station],
                    "effort_basis": "One stationary net system with three traps, set for 24 hours; not swept area or rod effort.",
                    "source_date_meaning": "Monitoring date; no exact net setting or retrieval clock published.",
                },
            )
        )
    return output, {
        "survey_events": len(output),
        "events_without_numeric_measurements": sum(
            "all_measurements_missing_not_zero_catch_or_completed_survey" in r["flags"]
            for r in output
        ),
        "species_or_taxon_labels": len(next(iter(counts.values()), {})),
        "station_events": dict(Counter(r["context"]["source_station"] for r in output)),
        "method_events": dict(Counter(r["context"]["source_method"] for r in output)),
        "count_missing_or_qualitative_cells": sum(
            v["survey_count"] is None for r in output for v in r["outcomes"].values()
        ),
        "mass_missing_cells": sum(
            v["survey_mass_kg"] is None for r in output for v in r["outcomes"].values()
        ),
        "source_zero_count_cells": sum(
            v["survey_count"] == 0 for r in output for v in r["outcomes"].values()
        ),
        "fractional_source_abundance_cells": sum(
            "fractional_source_abundance_not_rounded_to_fish_count" in d["quality_flags"]
            for r in output
            for d in r["context"]["source_taxon_details"].values()
        ),
        "count_mass_conflict_cells": sum(
            "source_count_mass_consistency_requires_review" in d["quality_flags"]
            for r in output
            for d in r["context"]["source_taxon_details"].values()
        ),
        "first_date": min(counts)[0] if counts else None,
        "last_date": max(counts)[0] if counts else None,
        "quota_added": 0,
    }


def load_batch(root, factory, reader, *, fetch=False):
    catalogue = json.loads(CATALOGUE.read_text())
    if sum(a["bytes"] for a in catalogue["assets"]) > catalogue["download_budget_bytes"]:
        raise ValueError("NIES download budget exceeded")
    for asset in catalogue["assets"]:
        if fetch:
            fetch_asset(root, asset)
        verify((root / asset["path"]).read_bytes(), asset)
    output, audit = units(
        reader(root / "density.xlsx"), reader(root / "biomass.xlsx"), factory, catalogue["stations"]
    )
    return (
        output,
        audit,
        [{**a, "attribution": catalogue["attribution"]} for a in catalogue["assets"]],
    )

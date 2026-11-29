"""Prepare pinned Finnish ice-angling observations with explicit environmental provenance."""

import argparse
import hashlib
import json
import math
import os
import re
import urllib.request
import xml.etree.ElementTree as ET
import zipfile
from datetime import date
from pathlib import Path

SHA256 = "fb0332b6b9de4294308955aac1390f653c4b9039137f50776e080c863c7d701d"
URL = "https://ndownloader.figshare.com/files/35884832"
DOI = "10.6084/m9.figshare.20065646.v1"
NS = {"s": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
HEADERS = [
    "Date",
    "Time",
    "Lake",
    "Fisher",
    "Perch catch (n ind.)",
    "Perch catch (g )",
    "Roach g",
    "Snow thickness cm",
    "Ice thickness cm",
    "Nordic gillnet average(number of perch)",
    "Nordic gillnet average (perch biomass g)",
    "DO %",
    "Secchi (cm)",
]
PROXY_LAKES = {"Kangas-Piilo", "Pieni-Piilo"}


def fetch(path):
    if path.exists():
        if hashlib.sha256(path.read_bytes()).hexdigest() != SHA256:
            raise ValueError("Cached workbook differs")
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    pending = path.with_suffix(".download")
    try:
        with urllib.request.urlopen(URL, timeout=30) as response:  # noqa: S310
            data = response.read(1024 * 1024 + 1)
        if len(data) > 1024 * 1024 or hashlib.sha256(data).hexdigest() != SHA256:
            raise ValueError("Workbook checksum or size differs")
        pending.write_bytes(data)
        os.replace(pending, path)
    finally:
        pending.unlink(missing_ok=True)


def clock_interval(value):
    match = re.fullmatch(r"(\d{1,2})\.(\d{2})-(\d{1,2})\.(\d{2})", value.strip())
    if not match:
        raise ValueError("Unknown source time format")
    h1, m1, h2, m2 = map(int, match.groups())
    if max(h1, h2) > 23 or max(m1, m2) > 59:
        raise ValueError("Invalid clock time")
    start, end = h1 * 60 + m1, h2 * 60 + m2
    if end <= start:
        raise ValueError("Missing or ambiguous day boundary")
    return start, end


def number(row, key, *, integer=False, positive=False):
    value = float(row[key])
    if not math.isfinite(value) or value < 0 or (positive and value == 0):
        raise ValueError("Missing or invalid numeric observation")
    if integer and not value.is_integer():
        raise ValueError("Expected integer catch count")
    return int(value) if integer else value


def normalize(row, source_row):
    match = re.fullmatch(r"(\d{1,2})\.(\d{1,2})\.", row["A"].strip())
    if not match or not row["C"].strip() or not row["D"].strip():
        raise ValueError("Missing date, lake or angler identity")
    observed = date(2021, int(match[2]), int(match[1]))
    start, end = clock_interval(row["B"])
    catch = number(row, "E", integer=True)
    mass = number(row, "F")
    if (catch == 0) != (mass == 0):
        raise ValueError("Catch count and mass disagree on zero")
    proxy = row["C"] in PROXY_LAKES
    return {
        "source_row": source_row,
        "scientific_name": "Perca fluviatilis",
        "region_country": "FI",
        "source_lake_name": row["C"],
        "local_date": observed.isoformat(),
        "timezone": None,
        "angler_cluster": hashlib.sha256(f"{DOI}:{row['D']}".encode()).hexdigest()[:16],
        "local_start_minute": start,
        "local_end_minute": end,
        "effort_seconds": (end - start) * 60,
        "catch_count": catch,
        "catch_mass_kg": mass / 1000,
        "snow_thickness_m": number(row, "H") / 100,
        "ice_thickness_m": number(row, "I", positive=True) / 100,
        "oxygen_saturation_fraction": number(row, "L") / 100,
        "oxygen_status": "estimated_from_summer_regression" if proxy else "measured_winter_bottom",
        "secchi_depth_m": number(row, "M", positive=True) / 100,
        "secchi_status": "measured_summer_2020" if proxy else "source_ice_study_measurement",
        "gillnet_reference_npue": number(row, "J"),
        "gillnet_reference_biomass_kg_per_net": number(row, "K") / 1000,
        "population_level": None,
        "index_delta": None,
        "eligible_for_index": False,
    }


def prepare(path):
    if hashlib.sha256(path.read_bytes()).hexdigest() != SHA256:
        raise ValueError("Workbook differs from reviewed Figshare v1")
    with zipfile.ZipFile(path) as archive:
        strings = [
            "".join(item.itertext())
            for item in ET.fromstring(archive.read("xl/sharedStrings.xml"))  # noqa: S314
        ]
        root = ET.fromstring(archive.read("xl/worksheets/sheet1.xml"))  # noqa: S314
        rows = []
        for item in root.findall("s:sheetData/s:row", NS):
            cells = {}
            for cell in item.findall("s:c", NS):
                value = cell.find("s:v", NS)
                if value is not None:
                    key = "".join(c for c in cell.attrib["r"] if c.isalpha())
                    cells[key] = strings[int(value.text)] if cell.get("t") == "s" else value.text
            if cells:
                rows.append((int(item.attrib["r"]), cells))
    if [rows[0][1].get(chr(65 + i), "").strip() for i in range(13)] != HEADERS:
        raise ValueError("Ice observation headers changed")
    if not any(r.get("P") == "Date= when fishing happened in 2021" for _, r in rows):
        raise ValueError("Source year note missing")
    records = [normalize(row, index) for index, row in rows[1:] if row.get("C")]
    keys = [
        (
            r["source_lake_name"],
            r["local_date"],
            r["angler_cluster"],
            r["local_start_minute"],
            r["local_end_minute"],
        )
        for r in records
    ]
    if len(set(keys)) != len(keys):
        raise ValueError("Duplicate lake/date/angler/interval")
    return {
        "dataset_doi": DOI,
        "study_doi": "10.1111/fme.12603",
        "source_sha256": SHA256,
        "license": "CC BY 4.0",
        "attribution": "Turunen et al., Ice fishing data, Figshare v1",
        "summary": {
            "observations": len(records),
            "lakes": len({r["source_lake_name"] for r in records}),
            "catch_count": sum(r["catch_count"] for r in records),
            "zero_catch_observations": sum(r["catch_count"] == 0 for r in records),
            "effort_seconds": sum(r["effort_seconds"] for r in records),
            "estimated_oxygen_rows": sum(
                r["oxygen_status"] == "estimated_from_summer_regression" for r in records
            ),
        },
        "records": records,
        "eligible_for_index": False,
        "index_delta": None,
        "limitations": [
            "Ice angling in April 2021, Eastern Finland; no year-round inference.",
            "Repeated lake/date/angler observations are not independent replicates.",
            "Clock intervals are local wall time, not decimal hours or known UTC timestamps.",
            "DO is bottom oxygen saturation, not concentration in mg/L.",
            "Two lakes use estimated winter oxygen and summer Secchi; never treat as direct winter measurements.",
            "Gillnet CPUE is a separate method/period reference, not a population census.",
            "Size-distribution, summer-water and raw-net sheets are not joined by row position.",
            "No index weights or causal time-of-day/oxygen effects have been fitted.",
        ],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbook", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--fetch", action="store_true")
    args = parser.parse_args()
    if args.workbook.resolve() == args.output.resolve():
        raise ValueError("Output cannot overwrite source")
    if args.fetch:
        fetch(args.workbook)
    result = prepare(args.workbook)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2, allow_nan=False) + "\n")
    print(json.dumps(result["summary"]))


if __name__ == "__main__":
    main()

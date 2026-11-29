"""Prepare the pinned Figshare pike CPUE sheet without inferring missing effort."""

import argparse
import hashlib
import json
import math
import xml.etree.ElementTree as ET
import zipfile
from datetime import datetime, timedelta
from pathlib import Path

SHA256 = "9b0222fcf3e8a73ba5341d8f2f971d86c36f4a3c0f7d126e6fb11875147a1cc0"
DATA_DOI = "10.6084/m9.figshare.28430537.v1"
NS = {"s": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
HEADERS = [
    "Municipality",
    "Lake",
    "Transect id",
    "Fishability",
    "Use boat (1=yes)",
    "date",
    "period",
    "Time (minutes)",
    "Water temperature ©",
    "Fisher id",
    "Catch(individuals)",
    "Bite",
    "Visual observation",
    "Failed landing",
    "Casts",
    "Pike density ha",
]


def number(row, key, *, integer=False, positive=False):
    value = float(row[key])
    if not math.isfinite(value) or (positive and value <= 0):
        raise ValueError(f"Invalid {key}")
    if integer and (value < 0 or not value.is_integer()):
        raise ValueError(f"Invalid count: {key}")
    return int(value) if integer else value


def normalize(row, source_row):
    """Keep observations, effort and study clusters; do not estimate bite effects."""
    minutes = number(row, "H", positive=True)
    catch = number(row, "K", integer=True)
    boat = number(row, "E", integer=True)
    if boat not in (0, 1) or row["G"] not in ("Morning", "Evening"):
        raise ValueError("Unknown boat or daily-period code")
    serial = number(row, "F", positive=True)
    if not serial.is_integer():
        raise ValueError("Expected local calendar date, not timestamp")
    temp = number(row, "I")
    if not -2 <= temp <= 40:
        raise ValueError("Unexpected freshwater temperature")
    return {
        "source_row": source_row,
        "scientific_name": "Esox lucius",
        "region_country": "FI",
        "municipality": row["A"],
        "lake": row["B"],
        "transect_id": row["C"],
        "fishability_source_code": number(row, "D", integer=True),
        "angler_cluster": hashlib.sha256(f"{DATA_DOI}:{row['J']}".encode()).hexdigest()[:16],
        "local_date": (datetime(1899, 12, 30) + timedelta(days=serial)).date().isoformat(),
        "timezone": None,
        "daily_period": row["G"].lower(),
        "boat": bool(boat),
        "effort_seconds": minutes * 60,
        "water_temperature_k": temp + 273.15,
        "catch_count": catch,
        "reported_bite_count": number(row, "L", integer=True),
        "visual_observation_count": number(row, "M", integer=True),
        "failed_landing_count": number(row, "N", integer=True),
        "cast_count": number(row, "O", integer=True),
        "pike_density_per_m2": number(row, "P", positive=True) / 10000,
        "distance_m": None,
        "distance_status": "not_explicit_in_sheet",
        "index_delta": None,
        "eligible_for_index": False,
    }


def prepare(path):
    if hashlib.sha256(path.read_bytes()).hexdigest() != SHA256:
        raise ValueError("Workbook checksum differs from reviewed Figshare v1")
    with zipfile.ZipFile(path) as archive:
        strings = [
            "".join(item.itertext())
            for item in ET.fromstring(archive.read("xl/sharedStrings.xml"))  # noqa: S314
        ]
        sheet = ET.fromstring(archive.read("xl/worksheets/sheet4.xml"))  # noqa: S314
        rows = []
        for item in sheet.findall("s:sheetData/s:row", NS):
            cells = {}
            for cell in item.findall("s:c", NS):
                value = cell.find("s:v", NS)
                if value is not None:
                    key = "".join(c for c in cell.attrib["r"] if c.isalpha())
                    cells[key] = strings[int(value.text)] if cell.get("t") == "s" else value.text
            if cells:
                rows.append((int(item.attrib["r"]), cells))
    if list(rows[0][1].values()) != HEADERS:
        raise ValueError("CPUE sheet headers changed")
    records = [normalize(row, index) for index, row in rows[1:]]
    return {
        "study_doi": "10.1111/fme.70090",
        "dataset_doi": DATA_DOI,
        "license": "CC BY 4.0",
        "attribution": "Turunen et al., Pikestudydata_recreationalangling, Figshare v1",
        "source_sha256": SHA256,
        "source_sheet": "CPUEdata",
        "summary": {
            "observations": len(records),
            "zero_catch_observations": sum(r["catch_count"] == 0 for r in records),
            "catch_count": sum(r["catch_count"] for r in records),
            "effort_seconds": sum(r["effort_seconds"] for r in records),
            "lakes": len({r["lake"] for r in records}),
            "temperature_c_range": [
                min(r["water_temperature_k"] for r in records) - 273.15,
                max(r["water_temperature_k"] for r in records) - 273.15,
            ],
        },
        "limitations": [
            "Repeated anglers, transects and lakes are not independent replicates.",
            "CPUEdata is the density-model subset, not all 16 surveyed lakes.",
            "No row-level distance or lure type; do not reconstruct from boat code.",
            "Sheet says Morning/Evening; paper compares morning/afternoon. Mapping needs review.",
            "A non-significant study result is not proof of zero biological effect.",
        ],
        "records": records,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbook", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    result = prepare(args.workbook)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps(result["summary"]))

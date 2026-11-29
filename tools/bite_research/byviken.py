"""Audit a pinned open Swedish spring pike capture-history deposit without running R."""

import argparse
import hashlib
import io
import json
import math
import os
import shlex
import urllib.request
import warnings
import zipfile
from collections import Counter
from pathlib import Path

if __package__:
    from .population import digest
else:
    from population import digest

SHA256 = "8ac14a853f7bed3e8e378e352ac5884cdfef5f483978ee09909dd3d6e16ce192"
URL = "https://zenodo.org/api/records/15662958/files/Data%20and%20code%20for%20Estimating%20Northern%20Pike%20population%20dynamics.zip/content"
PREFIX = "Data and code for TAFS/"


def fetch_archive(path):
    if path.exists():
        if digest(path) != SHA256:
            raise ValueError("Cached archive checksum differs")
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    pending = path.with_suffix(".download")
    try:
        with urllib.request.urlopen(URL, timeout=30) as response:  # noqa: S310
            data = response.read(12 * 1024 * 1024 + 1)
        if len(data) > 12 * 1024 * 1024 or hashlib.sha256(data).hexdigest() != SHA256:
            raise ValueError("Archive checksum or size differs")
        pending.write_bytes(data)
        os.replace(pending, path)
    finally:
        pending.unlink(missing_ok=True)


def capture_rows(text):
    lines = [shlex.split(line) for line in text.splitlines() if line.strip()]
    expected = ["Session", "ID", "Occasion", "Detector", "Sex", "Length", "Weight", "Spawn", "Date"]
    if lines[0] != expected:
        raise ValueError("Capture headers changed")
    rows = []
    for number, values in enumerate(lines[1:], 1):
        if len(values) != 10 or values[0] != str(number):
            raise ValueError("Unexpected R row index or capture width")
        rows.append(dict(zip(expected, values[1:], strict=True)))
    return rows


def session_summary(session, histories, operation, covariates, captures):
    if not histories or not operation or not covariates:
        raise ValueError("Empty session")
    detectors, occasions = len(operation), len(covariates)
    if any(len(row) != occasions for row in operation):
        raise ValueError("Operation dimensions changed")
    if any(
        len(fish) != detectors or any(len(row) != occasions for row in fish) for fish in histories
    ):
        raise ValueError("Capture dimensions changed")
    actual = Counter()
    dates = {}
    for row in captures:
        if int(row["Session"]) != session:
            continue
        detector, occasion = int(row["Detector"]), int(row["Occasion"])
        if not (1 <= detector <= detectors and 1 <= occasion <= occasions):
            raise ValueError("Capture index outside frame")
        actual[(detector, occasion)] += 1
        if occasion in dates and dates[occasion] != row["Date"]:
            raise ValueError("Conflicting occasion dates")
        dates[occasion] = row["Date"]
    records = []
    for index, covs in enumerate(covariates):
        if len(covs) != detectors:
            raise ValueError("Covariate dimensions changed")
        values = set()
        caught, zeros = 0, 0
        for detector, cov in enumerate(covs):
            temp, team, seal = (float(cov[k]) for k in ("Temperature", "TEAM", "SEAL"))
            if (
                not math.isfinite(temp)
                or not -2 <= temp <= 40
                or team not in (0, 1)
                or seal not in (0, 1)
            ):
                raise ValueError("Invalid covariate")
            values.add((temp, team, seal))
            active = operation[detector][index]
            counts = [fish[detector][index] for fish in histories]
            if active not in (0, 1) or any(
                not math.isfinite(v) or v < 0 or int(v) != v for v in counts
            ):
                raise ValueError("Invalid operation/capture count")
            total = int(sum(counts))
            if not active and total:
                raise ValueError("Capture in inactive cell")
            if total != actual[(detector + 1, index + 1)]:
                raise ValueError("Capture history and event table disagree")
            caught += total
            zeros += bool(active and total == 0)
        if len(values) != 1:
            raise ValueError("Cannot silently average spatially varying occasion covariates")
        temp, team, seal = next(iter(values))
        records.append(
            {
                "year": 2016 + session,
                "session": session,
                "occasion": index + 1,
                "date": dates.get(index + 1),
                "catch_count": caught,
                "active_detector_cells": sum(row[index] for row in operation),
                "zero_catch_active_cells": zeros,
                "water_temperature_k": temp + 273.15,
                "temperature_status": "source_model_input_measurement_or_imputation_unresolved",
                "team_source_code": int(team),
                "seal_source_code": int(seal),
                "effort_seconds": None,
                "protocol_anglers": 2,
                "protocol_person_effort_seconds": (8 if session == 1 and index == 0 else 4)
                * 3600
                * 2,
                "protocol_effort_basis": "published_methods_not_row_measured_duration",
                "cast_count": None,
                "population_level": None,
                "eligible_for_index": False,
            }
        )
    return records


def audit(path):
    import rdata

    if digest(path) != SHA256:
        raise ValueError("Archive differs from reviewed Zenodo v1")
    with zipfile.ZipFile(path) as archive:

        def member(name):
            info = archive.getinfo(PREFIX + name)
            if info.file_size > 1024 * 1024:
                raise ValueError("Selected member exceeds size bound")
            return archive.read(info)

        captures = capture_rows(member("byviken_edf.txt").decode())
        with warnings.catch_warnings():
            warnings.filterwarnings("ignore", message='Missing constructor for R class "scrFrame"')
            frame = rdata.read_rda(io.BytesIO(member("pike_scrFrame.Rdata")))["pike_scrFrame"]
    if any(len(frame[key]) != 6 for key in ("caphist", "trapOperation", "trapCovs", "occasions")):
        raise ValueError("Expected six source sessions")
    records = []
    for i in range(6):
        if len(frame["trapCovs"][i]) != int(frame["occasions"][i]):
            raise ValueError("Occasion count differs")
        records.extend(
            session_summary(
                i + 1,
                frame["caphist"][i].tolist(),
                frame["trapOperation"][i].values.tolist(),
                [c.to_dict("records") for c in frame["trapCovs"][i]],
                captures,
            )
        )
    if sum(r["catch_count"] for r in records) != len(captures):
        raise ValueError("Total captures disagree")
    return {
        "dataset_doi": "10.5281/zenodo.15662958",
        "source_sha256": SHA256,
        "license": "CC BY 4.0",
        "attribution": "Karlsson, Andersson and Sundblad, Zenodo v1",
        "study_doi": "10.1093/tafafs/vnaf053",
        "correction_doi": "10.1093/tafafs/vnag028",
        "summary": {
            "occasions": len(records),
            "captures": len(captures),
            "source_individual_ids": len({r["ID"] for r in captures}),
            "zero_catch_occasions": sum(r["catch_count"] == 0 for r in records),
            "active_detector_cells": sum(r["active_detector_cells"] for r in records),
            "zero_catch_active_cells": sum(r["zero_catch_active_cells"] for r in records),
            "temperature_c_range": [
                min(r["water_temperature_k"] for r in records) - 273.15,
                max(r["water_temperature_k"] for r in records) - 273.15,
            ],
        },
        "records": records,
        "eligible_for_index": False,
        "index_delta": None,
        "limitations": [
            "One Baltic spawning bay; not six independent waterbodies or a year-round sample.",
            "Detector cells are a spatial SCR design, not independent angler-hours or anglers.",
            "Source temperature model inputs may include imputation; no raw-measurement claim.",
            "Zero-capture occasion has no event-table date; date remains unknown.",
            "Published positive recapture association is not a causal benefit from release.",
            "Spatial model and correction must be reviewed before coefficient transfer.",
            "R code and pre-fitted models are not executed; no SCR fitting is reproduced.",
        ],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--fetch", action="store_true")
    args = parser.parse_args()
    if args.archive.resolve() == args.output.resolve():
        raise ValueError("Output cannot overwrite source")
    if args.fetch:
        fetch_archive(args.archive)
    result = audit(args.archive)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2, allow_nan=False) + "\n")
    print(json.dumps(result["summary"]))


if __name__ == "__main__":
    main()

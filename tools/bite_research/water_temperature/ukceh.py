"""Frozen spatial validation against the seven UKCEH Lake District 2014-2018 series.

Uses public OGL surface TEMP observations; buoy and shore protocols stay separate.
No calibration, parameter selection, live provider registration or product import.
"""

import argparse
import csv
import hashlib
import io
import json
import zipfile
from collections import Counter
from datetime import UTC, date, datetime
from pathlib import Path
from urllib.parse import urlsplit
from urllib.request import Request, urlopen

from .collect import fetch
from .holdout import digest, score_frozen_rows
from .model import Parameters
from .operational import predict
from .sources import POWER, number, power_forcings

MAX_BYTES = 10_000_000
MONTHS = {
    name: index
    for index, name in enumerate(
        ("Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"), 1
    )
}
LIMITATIONS = [
    "Retrospective spatial transfer within one English region, not ponds or global validation",
    "Windermere basins are connected and not independent lakes",
    "UKCEH describes raw data as not yet quality controlled and calibrated",
    "Exact observation time, temperature sensor depth and measurement uncertainty unknown",
    "Catalogue bounding-box midpoint is an approximate weather reference, not sensor coordinates",
    "Historical POWER forcing with seven-day persistence is not an archived issued forecast",
    "Sequential observations and nearby weather cells are dependent",
]


def blob(cache: Path, url: str) -> bytes:
    parsed = urlsplit(url)
    if parsed.scheme != "https" or parsed.netloc != "data-package.ceh.ac.uk":
        raise ValueError("Unexpected UKCEH download origin")
    key = hashlib.sha256(url.encode()).hexdigest()
    target = cache / f"{key}.bin"
    metadata = cache / f"{key}.source.json"
    if target.exists():
        content = target.read_bytes()
        if hashlib.sha256(content).hexdigest() != json.loads(metadata.read_text())["sha256"]:
            raise ValueError("Corrupt UKCEH source cache")
        return content
    request = Request(  # noqa: S310 - fixed HTTPS host checked above
        url, headers={"User-Agent": "FishTactix-water-research/1"}
    )
    with urlopen(request, timeout=45) as response:  # noqa: S310 - fixed HTTPS host checked above
        redirected = urlsplit(response.url)
        if (redirected.scheme, redirected.netloc) != (parsed.scheme, parsed.netloc):
            raise ValueError("Unexpected UKCEH redirect")
        content = response.read(MAX_BYTES + 1)
    if len(content) > MAX_BYTES:
        raise ValueError("UKCEH download exceeds budget")
    target.write_bytes(content)
    metadata.write_text(
        json.dumps(
            {
                "url": url,
                "retrieved_at": datetime.now(UTC).isoformat(),
                "sha256": hashlib.sha256(content).hexdigest(),
            },
            indent=2,
        )
        + "\n"
    )
    return content


def csv_from_zip(content: bytes) -> tuple[str, str]:
    with zipfile.ZipFile(io.BytesIO(content)) as archive:
        tables = [
            item
            for item in archive.infolist()
            if item.filename.startswith("data/") and item.filename.endswith(".csv")
        ]
        if len(tables) != 1 or tables[0].file_size > MAX_BYTES:
            raise ValueError("Expected one bounded UKCEH data CSV")
        return tables[0].filename, archive.read(tables[0]).decode("utf-8-sig")


def observations(
    text: str, years: list[int], window: list[str], *, documented_buoy_only: bool = False
) -> tuple[dict, dict]:
    table = csv.DictReader(io.StringIO(text))
    required = {"sdate", "variable", "value", "sign (if <LOD)"}
    if not required.issubset(table.fieldnames or []):
        raise ValueError("Unexpected UKCEH surface schema")
    has_flag = "flag" in table.fieldnames
    if not has_flag and not documented_buoy_only:
        raise ValueError("Missing UKCEH sampling flag without reviewed buoy-only documentation")
    values = {"1": {}, "2": {}}
    conflicts = {"1": set(), "2": set()}
    if not has_flag:
        values["documented_buoy"] = {}
        conflicts["documented_buoy"] = set()
    audit = Counter()
    for row in table:
        if row["variable"] != "TEMP":
            continue
        audit["raw_temperature_rows"] += 1
        try:
            day, month, year = row["sdate"].split("-")
            if len(year) != 2:
                raise ValueError("Expected two-digit source year")
            parsed = date(2000 + int(year), MONTHS[month], int(day))
        except (KeyError, TypeError, ValueError) as error:
            raise ValueError("Invalid UKCEH observation date") from error
        if parsed.year not in years or not window[0] <= parsed.strftime("%m-%d") <= window[1]:
            audit["outside_fixed_window"] += 1
            continue
        flag = row["flag"].strip() if has_flag else "documented_buoy"
        if flag not in values:
            audit["unknown_flag"] += 1
            continue
        if row["sign (if <LOD)"].strip():
            audit["censored_temperature"] += 1
            continue
        try:
            value = number(row["value"])
        except ValueError:
            audit["invalid_temperature"] += 1
            continue
        if not 0 <= value <= 40:
            audit["outside_temperature_domain"] += 1
            continue
        key = parsed.isoformat()
        if key in values[flag]:
            if values[flag][key] != value + 273.15:
                conflicts[flag].add(key)
            else:
                audit["identical_duplicate"] += 1
        values[flag][key] = value + 273.15
    for flag in values:
        for day in conflicts[flag]:
            del values[flag][day]
        audit[f"flag_{flag}_conflicting_days"] = len(conflicts[flag])
        audit[f"flag_{flag}_eligible_days"] = len(values[flag])
    return values, dict(audit)


def collect(output: Path, plan: dict) -> dict:
    if (
        digest(Path(__file__).parents[3] / "backend/resources/data/water_temperature.json")
        != plan["profile_sha256"]
    ):
        raise ValueError("Working profile differs from frozen protocol")
    profile_path = Path(__file__).parents[3] / "backend/resources/data/water_temperature.json"
    if json.loads(profile_path.read_bytes()) != plan["profile"]:
        raise ValueError("Embedded profile differs from frozen working profile")
    output.mkdir(parents=True, exist_ok=True)
    protocol_path = output / "protocol.json"
    encoded = json.dumps(plan, indent=2) + "\n"
    if protocol_path.exists() and protocol_path.read_text() != encoded:
        raise ValueError("Existing UKCEH protocol differs")
    protocol_path.write_text(encoded)
    cache = output / "sources"
    cache.mkdir(parents=True, exist_ok=True)
    stations = []
    for index, dataset in enumerate(plan["datasets"]):
        identifier = dataset["id"]
        print(f"{index + 1}/{len(plan['datasets'])}: {dataset['name']}", flush=True)
        metadata = fetch(
            cache, f"https://catalogue.ceh.ac.uk/documents/{identifier}", {"format": "json"}
        )
        if metadata["id"] != identifier or not any(
            licence["uri"] == "https://eidc.ac.uk/licences/ogl/plain"
            for licence in metadata["licences"]
        ):
            raise ValueError("UKCEH identity or reviewed licence differs")
        (bounds,) = metadata["boundingBoxes"]
        lat = (float(bounds["southBoundLatitude"]) + float(bounds["northBoundLatitude"])) / 2
        lon = (float(bounds["westBoundLongitude"]) + float(bounds["eastBoundLongitude"])) / 2
        content = blob(cache, f"https://data-package.ceh.ac.uk/data/{identifier}.zip")
        filename, text = csv_from_zip(content)
        water, audit = observations(
            text,
            plan["years"],
            plan["window"],
            documented_buoy_only=dataset.get("documented_buoy_only", False),
        )
        weather = fetch(
            cache,
            POWER,
            {
                "parameters": "T2M,T2M_MIN,T2M_MAX,RH2M,WS10M,PS",
                "community": "RE",
                "latitude": round(lat, 4),
                "longitude": round(lon, 4),
                "start": f"{min(plan['years'])}0516",
                "end": f"{max(plan['years'])}0922",
                "format": "JSON",
                "time-standard": "UTC",
            },
        )
        stations.append(
            {
                **dataset,
                "lake": identifier,
                "development_role": "external",
                "lat": lat,
                "lon": lon,
                "water": water,
                "weather": weather,
                "audit": audit,
                "archive_sha256": hashlib.sha256(content).hexdigest(),
                "csv_member": filename,
                "citation": {
                    key: metadata["citation"][key]
                    for key in ("authors", "title", "year", "publisher", "doi")
                },
            }
        )
    result = {
        "schema": "ukceh-temperature-pilot/v1",
        "protocol_sha256": digest(output / "protocol.json"),
        "stations": stations,
    }
    (output / "pilot.json").write_text(
        json.dumps(result, ensure_ascii=False, indent=2, allow_nan=False) + "\n"
    )
    return result


def evaluate(pilot: dict, plan: dict) -> dict:
    if [
        {key: station[key] for key in dataset}
        for station, dataset in zip(pilot["stations"], plan["datasets"], strict=True)
    ] != plan["datasets"]:
        raise ValueError("UKCEH dataset selection differs from protocol")
    parameters = Parameters(**plan["profile"]["parameters"])
    reports = {}
    for flag, label in [("1", "buoy_primary"), ("2", "shore_secondary")]:
        results, failures = [], Counter()
        for station in pilot["stations"]:
            weather = power_forcings(station["weather"], estimate_radiation=True)
            targets = dict(station["water"][flag])
            if flag == "1":
                targets.update(station["water"].get("documented_buoy", {}))
            for day, observed in sorted(targets.items()):
                target = date.fromisoformat(day)
                if (
                    target.year not in plan["years"]
                    or not plan["window"][0] <= day[5:] <= plan["window"][1]
                ):
                    raise ValueError("Observation outside protocol")
                prediction = predict(weather, target, parameters)
                if prediction["temperature_k"] is None:
                    failures[prediction["reason"]] += 1
                    continue
                results.append(
                    {
                        "lake": station["lake"],
                        "day": day,
                        "observed_k": observed,
                        "raw_model_k": prediction["temperature_k"],
                        "air_state_k": prediction["air_state_k"],
                    }
                )
        reports[label] = score_frozen_rows(
            results,
            dict(failures),
            {
                "profile": plan["profile"],
                "profile_sha256": plan["profile_sha256"],
                "year": plan["years"],
                "scope": plan["scope"],
                "limitations": LIMITATIONS,
                "stations": [
                    {
                        key: station[key]
                        for key in ("lake", "name", "lake_group", "development_role")
                    }
                    for station in pilot["stations"]
                ],
            },
        )
        reports[label]["schema"] = "surface-temperature-spatial-report/v1"
        reports[label]["years"] = reports[label].pop("year")
        reports[label]["selected_lake_groups"] = len(
            {station["lake_group"] for station in pilot["stations"]}
        )
    return {
        "schema": "ukceh-temperature-report/v1",
        "profile_sha256": plan["profile_sha256"],
        "parameters_refitted": False,
        "years": plan["years"],
        "window": plan["window"],
        "scope": plan["scope"],
        "limitations": LIMITATIONS,
        "protocols": reports,
        "sources": [
            {
                key: station[key]
                for key in (
                    "id",
                    "name",
                    "lake_group",
                    "lat",
                    "lon",
                    "audit",
                    "archive_sha256",
                    "csv_member",
                    "citation",
                )
            }
            for station in pilot["stations"]
        ],
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument(
        "--protocol", type=Path, default=Path(__file__).with_name("ukceh_2014_2018_protocol.json")
    )
    args = parser.parse_args()
    plan = json.loads(args.protocol.read_bytes())
    pilot = collect(args.output, plan)
    report = evaluate(pilot, plan)
    report["protocol_sha256"] = digest(args.output / "protocol.json")
    report["input_sha256"] = digest(args.output / "pilot.json")
    (args.output / "report.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2, allow_nan=False) + "\n"
    )
    print(
        json.dumps(
            {label: result["metrics"] for label, result in report["protocols"].items()}, indent=2
        )
    )

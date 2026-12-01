"""Pinned ERA5 context at a public research lake, separate from catch measurements."""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import sqlite3
import urllib.parse
import urllib.request
from datetime import UTC, date, datetime, timedelta, timezone
from pathlib import Path

from ..environment import day_length_seconds

FIELDS = {
    "sea_level_pressure": ("pressure_msl", "hPa", 100.0),
    "wind_speed": ("wind_speed_10m", "m/s", 1.0),
    "relative_humidity": ("relative_humidity_2m", "%", 0.01),
    "precipitation": ("precipitation", "mm", 0.001),
}
SOURCE = "escanaba2021"
ANCHOR = (46.0641319, -89.5859715)
ANCHOR_SOURCE = "https://apps.dnr.wi.gov/lakes/lakepages/LakeDetail.aspx?page=facts&wbic=2339900"
CLOCK_SOURCE = "https://doi.org/10.1371/journal.pone.0257882"


def sha(path):
    with Path(path).open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def session_instant(day, clock):
    """Use the paper's explicit UTC-5; retain its CST/DST ambiguity as uncertainty."""
    start, end = clock.get("start"), clock.get("end")
    if not isinstance(start, str) or not isinstance(end, str):
        return None
    try:
        parts = [[int(v) for v in text.split(":")] for text in (start, end)]
        if any(len(p) != 2 or not 0 <= p[0] <= 23 or not 0 <= p[1] <= 59 for p in parts):
            return None
        a, b = (h * 60 + m for h, m in parts)
        if a >= b:
            return None
        return datetime.fromisoformat(day).replace(
            tzinfo=timezone(timedelta(hours=-5))
        ) + timedelta(minutes=(a + b) / 2)
    except (ValueError, TypeError):
        return None


def hourly_features(body, moment):
    """Instantaneous fields at midpoint; precipitation belongs to the following hour."""
    if body.get("timezone") not in {"GMT", "UTC"}:
        raise ValueError("UTC ERA5 timestamps required")
    hourly, units = body["hourly"], body["hourly_units"]
    stamps = hourly["time"]
    if len(stamps) != len(set(stamps)):
        raise ValueError("Duplicate weather timestamps")
    utc = moment.astimezone(UTC)
    stamp = utc.replace(minute=0, second=0, microsecond=0).strftime("%Y-%m-%dT%H:%M")
    if stamp not in stamps:
        return {}
    i, fraction = stamps.index(stamp), utc.minute / 60
    result = {}
    for name, (field, unit, factor) in FIELDS.items():
        values = hourly[field]
        if units.get(field) != unit or len(values) != len(stamps):
            raise ValueError("Unexpected weather units or alignment")
        indices = [i + 1] if name == "precipitation" else [i, i + 1]
        if any(
            j >= len(values) or type(values[j]) not in (int, float) or not math.isfinite(values[j])
            for j in indices
        ):
            continue
        value = (
            values[i + 1]
            if name == "precipitation"
            else values[i] * (1 - fraction) + values[i + 1] * fraction
        )
        value *= factor
        if (
            name in {"wind_speed", "precipitation"}
            and value < 0
            or name == "relative_humidity"
            and not 0 <= value <= 1
            or name == "sea_level_pressure"
            and value <= 0
        ):
            raise ValueError("Invalid physical weather value")
        result[name] = value
    return result


def collect(data, output):
    output.mkdir(parents=True, exist_ok=True)
    corpus = data / "pooled-corpus/corpus.sqlite"
    with sqlite3.connect(f"file:{corpus.resolve()}?mode=ro", uri=True) as db:
        rows = [
            json.loads(raw)
            for (raw,) in db.execute("SELECT payload FROM units WHERE source_id=?", [SOURCE])
        ]
    by_year = {}
    for row in rows:
        by_year.setdefault(row["local_date"][:4], []).append(row["local_date"])
    sources, bodies = {}, {}
    for year, dates in sorted(by_year.items()):
        path = output / f"era5-{year}.json"
        params = {
            "latitude": ANCHOR[0],
            "longitude": ANCHOR[1],
            "start_date": min(dates),
            "end_date": (datetime.fromisoformat(max(dates)) + timedelta(days=1)).date().isoformat(),
            "hourly": ",".join(v[0] for v in FIELDS.values()),
            "timezone": "UTC",
            "models": "era5",
            "wind_speed_unit": "ms",
        }
        url = "https://archive-api.open-meteo.com/v1/archive?" + urllib.parse.urlencode(params)
        if not path.exists():
            request = urllib.request.Request(url, headers={"User-Agent": "FishTactixResearch/1.0"})  # noqa: S310 - fixed HTTPS provider
            with urllib.request.urlopen(request, timeout=120) as response:  # noqa: S310 - fixed HTTPS provider
                body = response.read(2_000_001)
            if len(body) > 2_000_000:
                raise ValueError("Weather response exceeds bounded archive size")
            json.loads(body)
            path.write_bytes(body)
        bodies[year] = json.loads(path.read_text())
        sources[year] = {"path": path.name, "sha256": sha(path), "request_url": url}
        print("ERA5 year", year, "ready", flush=True)
    records = {}
    for row in rows:
        clock = row["context"]["escanaba_source_covariates_review"]["source_clock"]
        instant = session_instant(row["local_date"], clock)
        if instant is None:
            continue
        features = hourly_features(bodies[row["local_date"][:4]], instant)
        if features:
            records[SOURCE + ":" + row["unit_key"]] = {
                "features": features,
                "midpoint_utc": instant.astimezone(UTC).isoformat(),
                "clock_uncertainty_seconds": 3600,
                "scope": "ERA5_reconstructed_lake_grid_at_reported_midpoint_not_point_measurement",
            }
    # Latitude is only a municipality reference for day length, not a lake or angler position.
    pike = json.loads((data / "primary-studies/pike-survey.json").read_text())
    anchors = {}
    for city in sorted({r["municipality"] for r in pike["records"]}):
        anchor_path = output / ("municipality-" + city + ".json")
        if not anchor_path.exists():
            url = "https://geocoding-api.open-meteo.com/v1/search?" + urllib.parse.urlencode(
                {"name": city, "count": 10, "country_code": "FI", "language": "en"}
            )
            with urllib.request.urlopen(url, timeout=45) as response:  # noqa: S310 - fixed HTTPS provider
                anchor_path.write_bytes(response.read(100000))
        candidates = [
            r
            for r in json.loads(anchor_path.read_text()).get("results", [])
            if r.get("country_code") == "FI" and r.get("name") == city
        ]
        if len(candidates) != 1:
            continue
        anchors[city] = candidates[0]
        sources["municipality/" + city] = {
            "path": anchor_path.name,
            "sha256": sha(anchor_path),
            "role": "municipality_reference_for_day_length_only",
        }
    for row in pike["records"]:
        anchor = anchors.get(row["municipality"])
        if anchor is None:
            continue
        key = "turunen2026-pike-cpue:row:" + str(row["source_row"])
        records[key] = {
            "features": {
                "day_length": day_length_seconds(
                    date.fromisoformat(row["local_date"]), anchor["latitude"]
                )
            },
            "scope": "approximate_municipality_latitude_for_day_length_not_waterbody_or_angler_position",
            "source": "Open-Meteo Geocoding / GeoNames",
            "municipality": row["municipality"],
        }
    payload = {
        "format": "activity-weather-overlay/v1",
        "corpus_sha256": sha(corpus),
        "source": SOURCE,
        "anchor_source": ANCHOR_SOURCE,
        "clock_source": CLOCK_SOURCE,
        "clock_convention": "paper_explicit_UTC_minus5_CST_label_ambiguity_retained",
        "licence": "CC BY 4.0",
        "attribution": "Weather data by Open-Meteo, ERA5/Copernicus",
        "raw": sources,
        "records": records,
    }
    path = output / "overlay.json"
    path.write_text(json.dumps(payload, separators=(",", ":"), allow_nan=False) + "\n")
    print("Weather source units", len(records), "overlay", path, flush=True)
    return payload


def enrich(rows, path):
    payload = json.loads(Path(path).read_text())
    if payload.get("format") != "activity-weather-overlay/v1":
        raise ValueError("Unsupported weather overlay")
    for item in payload["raw"].values():
        if sha(Path(path).parent / item["path"]) != item["sha256"]:
            raise ValueError("Weather archive checksum differs")
    output = []
    for row in rows:
        record = payload["records"].get(row["id"].rsplit(":", 1)[0])
        if record is None:
            output.append(row)
        else:
            output.append(
                {
                    **row,
                    "features": {**row["features"], **record["features"]},
                    "weather_context": {k: v for k, v in record.items() if k != "features"},
                }
            )
    return output


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path("research-data"))
    parser.add_argument(
        "--output", type=Path, default=Path("research-data/discovery/weather-index-v2")
    )
    args = parser.parse_args()
    collect(args.data, args.output)

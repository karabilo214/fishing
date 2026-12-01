"""Bounded public river-temperature pilot: reviewed stream gauges, not lake outlets relabelled.

USGS daily mean and SYKE reporting-date observations remain separate protocols.
Only approved, unqualified USGS observations are calibration targets.
"""

import argparse
import json
from pathlib import Path
from urllib.parse import parse_qsl, urlsplit

from pyproj import Transformer

from .collect import fetch
from .sources import POWER, SYKE

USGS = "https://api.waterdata.usgs.gov/ogcapi/v1/collections/"
# Predetermined river/catchment groups; connected stations never straddle folds.
GAUGES = [
    ("01646500", "potomac"),
    ("01463500", "delaware"),
    ("01576000", "susquehanna"),
    ("01184000", "connecticut"),
    ("02089500", "neuse"),
    ("02198500", "savannah"),
    ("02236000", "st-johns"),
    ("08330000", "rio-grande"),
    ("09380000", "colorado"),
    ("11447650", "sacramento"),
    ("14372300", "rogue"),
    ("13342500", "columbia-system"),
    ("12304500", "columbia-system"),
    ("14103000", "columbia-system"),
    ("05420500", "mississippi-system"),
    ("05331000", "mississippi-system"),
]
FINNISH = [(1660, "vuoksi"), (1709, "tornionjoki"), (1717, "koutajoki")]


def paged(cache: Path, url: str, params: dict, collection: str) -> dict:
    payload = fetch(cache, url, params)
    rows = list(payload.get(collection, []))
    visited = set()
    for _ in range(20):
        link = payload.get("odata.nextLink")
        if collection == "features":
            link = next(
                (entry["href"] for entry in payload.get("links", []) if entry.get("rel") == "next"),
                None,
            )
        if not link:
            return {collection: rows}
        parsed = urlsplit(link)
        expected = urlsplit(url)
        if (parsed.scheme, parsed.netloc, parsed.path) != (
            expected.scheme,
            expected.netloc,
            expected.path,
        ) or link in visited:
            raise ValueError("Unexpected or repeated source pagination")
        visited.add(link)
        payload = fetch(cache, link.split("?")[0], dict(parse_qsl(parsed.query)))
        rows.extend(payload.get(collection, []))
    raise ValueError("Source pagination budget exceeded")


def collect(output: Path) -> dict:
    cache = output / "sources"
    cache.mkdir(parents=True, exist_ok=True)
    stations = []
    for identifier, group in GAUGES:
        station = "USGS-" + identifier
        metadata = fetch(cache, USGS + "monitoring-locations/items/" + station, {"f": "json"})
        properties = metadata["properties"]
        if properties["id"] != station or properties["site_type_code"] != "ST":
            raise ValueError("Reviewed gauge is not an unambiguous stream")
        lon, lat = metadata["geometry"]["coordinates"][:2]
        water = paged(
            cache,
            USGS + "daily/items",
            {
                "f": "json",
                "monitoring_location_id": station,
                "parameter_code": "00010",
                "statistic_id": "00003",
                "datetime": "2023-01-01/2025-12-31",
                "limit": "10000",
            },
            "features",
        )
        stations.append(
            {
                "station": station,
                "group": group,
                "source": "usgs",
                "country": "US",
                "name": properties["monitoring_location_name"],
                "lat": lat,
                "lon": lon,
                "protocol": "daily_mean_reporting_date",
                "water": water,
                "metadata": metadata,
            }
        )
        print(station, "raw days", len(water["features"]), flush=True)
    transform = Transformer.from_crs(3067, 4326, always_xy=True)
    for identifier, group in FINNISH:
        metadata = fetch(cache, SYKE + f"Paikka({identifier})", {})
        if metadata["Suure_Id"] != 11 or metadata["Jarvi_Id"] is not None:
            raise ValueError("Reviewed SYKE river station changed")
        lon, lat = transform.transform(metadata["KoordErTmIta"], metadata["KoordErTmPohj"])
        water = paged(
            cache,
            SYKE + "LampoPintavesi",
            {
                "$filter": f"Paikka_Id eq {identifier} and Aika ge datetime'2023-01-01T00:00:00' and Aika lt datetime'2026-01-01T00:00:00'",
                "$orderby": "Aika asc",
                "$top": "5000",
            },
            "value",
        )
        stations.append(
            {
                "station": identifier,
                "group": group,
                "source": "syke",
                "country": "FI",
                "name": metadata["Nimi"],
                "lat": lat,
                "lon": lon,
                "protocol": "surface_reporting_date_time_unknown",
                "water": water,
                "metadata": metadata,
            }
        )
        print("SYKE", identifier, "raw days", len(water["value"]), flush=True)
    for index, station in enumerate(stations):
        print("weather", index + 1, "/", len(stations), station["name"], flush=True)
        station["weather"] = fetch(
            cache,
            POWER,
            {
                "parameters": "T2M,T2M_MIN,T2M_MAX,RH2M,WS10M,PS",
                "community": "RE",
                "latitude": round(station["lat"], 1),
                "longitude": round(station["lon"], 1),
                "start": "20221201",
                "end": "20251231",
                "format": "JSON",
                "time-standard": "UTC",
            },
        )
    result = {
        "schema": "river-temperature-pilot/v1",
        "stations": stations,
        "limitations": [
            "Daily reporting labels are not exact sensor timestamps",
            "No discharge, upstream temperature, groundwater fraction or shade is imputed",
            "Connected gauges share a catchment group",
            "No marine validation or marine model",
        ],
    }
    (output / "pilot.json").write_text(
        json.dumps(result, ensure_ascii=False, indent=2, allow_nan=False) + "\n"
    )
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    collect(parser.parse_args().output)

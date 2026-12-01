"""Download a bounded, hash-pinned SYKE/POWER pilot (no credentials).

python -m tools.bite_research.water_temperature.collect --output research-data/water-temperature
"""

import argparse
import hashlib
import json
from datetime import UTC, datetime
from pathlib import Path
from urllib.parse import parse_qsl, urlencode, urlsplit
from urllib.request import Request, urlopen

from pyproj import Transformer

from .sources import POWER, POWER_PARAMETERS, SYKE


def fetch(root: Path, url: str, params: dict) -> dict:
    if urlsplit(url).scheme != "https":
        raise ValueError("Only HTTPS sources are supported")
    request_url = url + "?" + urlencode(params)
    key = hashlib.sha256(request_url.encode()).hexdigest()
    target = root / f"{key}.json"
    metadata = root / f"{key}.source.json"
    if target.exists():
        if (
            hashlib.sha256(target.read_bytes()).hexdigest()
            != json.loads(metadata.read_text())["sha256"]
        ):
            raise ValueError(f"Corrupt source cache: {target.name}")
        return json.loads(target.read_bytes())
    request = Request(  # noqa: S310 - HTTPS checked above; callers fix provider origins
        request_url,
        headers={"Accept": "application/json", "User-Agent": "FishTactix-water-research/1"},
    )
    with urlopen(request, timeout=60) as response:  # noqa: S310 - fixed HTTPS provider endpoints
        content = response.read()
    payload = json.loads(content)
    target.write_bytes(content)
    metadata.write_text(
        json.dumps(
            {
                "url": request_url,
                "retrieved_at": datetime.now(UTC).isoformat(),
                "sha256": hashlib.sha256(content).hexdigest(),
            },
            indent=2,
        )
        + "\n"
    )
    return payload


def collect(output: Path, count: int) -> dict:
    cache = output / "sources"
    cache.mkdir(parents=True, exist_ok=True)
    places = fetch(
        cache, SYKE + "Paikka", {"$filter": "Suure_Id eq 11 and Tila_Id eq 1", "$top": "1000"}
    )
    if places.get("odata.nextLink"):
        raise ValueError("Station catalogue was truncated")
    transform = Transformer.from_crs(3067, 4326, always_xy=True)
    lakes = {}
    for row in sorted(places["value"], key=lambda row: row["Paikka_Id"]):
        lake = row.get("Jarvi_Id")
        if not lake or not row.get("KoordErTmIta") or not row.get("KoordErTmPohj"):
            continue
        lon, lat = transform.transform(row["KoordErTmIta"], row["KoordErTmPohj"])
        lakes.setdefault(
            lake,
            {
                "station": row["Paikka_Id"],
                "lake": lake,
                "name": row["JarviNimi"],
                "lat": lat,
                "lon": lon,
            },
        )
    ordered = sorted(lakes.values(), key=lambda row: (row["lat"], row["lake"]))
    if len(ordered) < count:
        raise ValueError("Not enough distinct lakes")
    # Deterministic geographic spread; selection uses metadata, never future temperatures.
    selected = [ordered[round(i * (len(ordered) - 1) / (count - 1))] for i in range(count)]
    for index, lake in enumerate(selected):
        print(f"{index + 1}/{count}: SYKE {lake['station']} {lake['name']}", flush=True)
        station = lake["station"]
        water = fetch(
            cache,
            SYKE + "LampoPintavesi",
            {
                "$filter": f"Paikka_Id eq {station} and Aika ge datetime'2023-05-01T00:00:00' "
                "and Aika lt datetime'2025-10-01T00:00:00'",
                "$orderby": "Aika asc",
                "$top": "1000",
            },
        )
        for _ in range(20):
            link = water.pop("odata.nextLink", None)
            if not link:
                break
            parsed = urlsplit(link)
            if parsed.scheme != "https" or parsed.netloc != "rajapinnat.ymparisto.fi":
                raise ValueError("Unexpected SYKE pagination origin")
            if parsed.path != urlsplit(SYKE + "LampoPintavesi").path:
                raise ValueError("Unexpected SYKE pagination entity")
            page = fetch(cache, link.split("?")[0], dict(parse_qsl(parsed.query)))
            water["value"].extend(page["value"])
            if page.get("odata.nextLink"):
                water["odata.nextLink"] = page["odata.nextLink"]
        else:
            raise ValueError("Temperature pagination budget exceeded")
        weather = fetch(
            cache,
            POWER,
            {
                "parameters": POWER_PARAMETERS,
                "community": "RE",
                "latitude": round(lake["lat"], 4),
                "longitude": round(lake["lon"], 4),
                "start": "20230501",
                "end": "20250930",
                "format": "JSON",
                "time-standard": "UTC",
            },
        )
        lake["water"] = water
        lake["weather"] = weather
    manifest = {
        "schema": "water-temperature-pilot/v1",
        "sources": {"syke": "CC BY 4.0", "power": "NASA POWER (source attribution retained)"},
        "stations": selected,
        "limitations": [
            "Finnish lake surface reporting dates; observation time and depth unknown",
            "No ponds, rivers, marine water or winter validation",
            "POWER daily meteorology is historical forcing, not a forecast issued before the target",
        ],
    }
    (output / "pilot.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
    return manifest


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--stations", type=int, default=12, choices=range(4, 25))
    args = parser.parse_args()
    collect(args.output, args.stations)

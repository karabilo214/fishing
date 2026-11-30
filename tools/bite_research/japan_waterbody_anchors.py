"""Offline verification of public lake anchors; never infer angler positions."""

from __future__ import annotations

import argparse
import hashlib
import html
import json
import math
import re
from pathlib import Path

from .japan_reports import plain, reports


def contains_ring(point: list[float], ring: list[list[float]]) -> bool:
    """Ray casting for a point away from polygon boundaries."""
    x, y = point
    inside = False
    previous = ring[-1]
    for current in ring:
        x1, y1 = previous
        x2, y2 = current
        if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1:
            inside = not inside
        previous = current
    return inside


def contains(point: list[float], geometry: dict) -> bool:
    polygons = (
        [geometry["coordinates"]] if geometry["type"] == "Polygon" else geometry["coordinates"]
    )
    return any(
        contains_ring(point, polygon[0])
        and not any(contains_ring(point, hole) for hole in polygon[1:])
        for polygon in polygons
    )


def require(condition: bool) -> None:
    if not condition:
        raise ValueError("Invalid lake-anchor evidence")


def data_path(data_root: Path, recorded: str) -> Path:
    path = Path(recorded)
    require(not path.is_absolute() and ".." not in path.parts)
    require(path.parts[0] == "research-data")
    return data_root.joinpath(*path.parts[1:])


def radius(point: list[float], geometry: dict) -> int:
    polygons = (
        [geometry["coordinates"]] if geometry["type"] == "Polygon" else geometry["coordinates"]
    )
    distances = [
        111320
        * math.hypot(
            (vertex[0] - point[0]) * math.cos(math.radians(point[1])), vertex[1] - point[1]
        )
        for polygon in polygons
        for ring in polygon
        for vertex in ring
    ]
    return math.ceil(max(distances) / 500) * 500


def validate(root: Path, payload: dict, data_root: Path | None = None) -> dict:
    data_root = Path(data_root) if data_root is not None else root / "research-data"
    ids: set[str] = set()
    matched = 0
    for anchor in payload["anchors"]:
        require(anchor["spatial_role"] == "public_waterbody_reference_not_angler_position")
        require(anchor["reference_kind"] == "official_map_view_position")
        require(anchor["country_code"] == "JP")
        lon, lat = anchor["reference_lon_lat"]
        require(122 < lon < 154 and 20 < lat < 46)
        source_path = data_path(data_root, anchor["source"]["asset_path"])
        require(hashlib.sha256(source_path.read_bytes()).hexdigest() == anchor["source"]["sha256"])
        lake_rows = []
        for row in re.findall(r"<tr\b.*?</tr>", source_path.read_text(), re.S):
            links = re.findall(r'<a\b[^>]*href="([^"]+)"[^>]*>(.*?)</a>', row, re.S)
            for url, label in links:
                if plain(label) == anchor["name"]:
                    lake_rows.append(html.unescape(url))
        require(len(lake_rows) == 1)
        require(lake_rows[0] == anchor["source"]["official_map_url"])
        coordinates = re.search(r"#\d+/([0-9.]+)/([0-9.]+)/", lake_rows[0])
        require(coordinates is not None)
        require([float(coordinates[2]), float(coordinates[1])] == [lon, lat])
        geometry_path = data_path(data_root, anchor["geometry"]["path"])
        require(
            hashlib.sha256(geometry_path.read_bytes()).hexdigest() == anchor["geometry"]["sha256"]
        )
        feature = json.loads(geometry_path.read_text())
        require(feature["properties"]["source_id"] == anchor["geometry"]["source_id"])
        require(contains([lon, lat], feature["geometry"]))
        require(anchor["angler_position_known"] is False)
        require(anchor["depth_context"] is None)
        require(
            anchor["within_waterbody_position_uncertainty_radius_m"]
            == radius([lon, lat], feature["geometry"])
        )
        for evidence in anchor["matched_reports"]:
            require(evidence["report_id"] not in ids)
            ids.add(evidence["report_id"])
            require(evidence["source_name_locator"] in anchor["aliases"])
            raw = data_path(
                data_root, "research-data/japan-reports-20261130/" + evidence["source_asset_path"]
            )
            require(hashlib.sha256(raw.read_bytes()).hexdigest() == evidence["source_asset_sha256"])
            candidates = [
                r for r in reports(raw.read_text()) if r["report_id"] == evidence["report_id"]
            ]
            require(len(candidates) == 1)
            record = candidates[0]
            require(record["local_date"] == evidence["local_date"])
            require(evidence["field_locator"] == "釣り場など")
            require(
                evidence["source_name_locator"] in record["source_fields"].get("釣り場など", "")
            )
            matched += 1
    return {
        "anchors": len(payload["anchors"]),
        "matched_scoped_reports": matched,
        "weather_calls": 0,
        "angler_coordinates_exported": 0,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--data", type=Path)
    args = parser.parse_args()
    data = json.loads((args.root / "tools/bite_research/japan_waterbody_anchors.json").read_text())
    print(json.dumps(validate(args.root, data, data_root=args.data), indent=2))

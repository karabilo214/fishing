"""Build a review-only lake identity crosswalk and reference-point GeoJSON from NORS."""

import argparse
import json
import math
import re
import sqlite3
from collections import Counter, defaultdict
from pathlib import Path
from uuid import NAMESPACE_URL, uuid5

if __package__:
    from .population import csv_rows, digest, numeric
else:
    from population import csv_rows, digest, numeric


def lake_id(value):
    match = re.fullmatch(r"(\d{6}-\d{6})(?:\s+.+)?", value.strip())
    return match[1] if match else None


def reference_point(rows, transform):
    coordinates = set()
    for row in rows:
        try:
            north, east = numeric(row.get("S99TM_N")), numeric(row.get("S99TM_E"))
        except ValueError:
            return None, "invalid_coordinates"
        if north is None or east is None:
            continue
        if not (6000000 <= north <= 7800000 and 100000 <= east <= 1000000):
            return None, "invalid_coordinates"
        coordinates.add((east, north))
    if len(coordinates) != 1:
        return None, "conflicting_coordinates" if coordinates else "missing_coordinates"
    east, north = next(iter(coordinates))
    lon, lat = transform(east, north)
    if not all(map(math.isfinite, (lon, lat))) or not (10 <= lon <= 25 and 54 <= lat <= 70):
        return None, "invalid_transformation"
    return {"type": "Point", "coordinates": [lon, lat]}, "reference_point_only"


def crosswalk(locations, metadata, sites, transform):
    by_id = defaultdict(list)
    site_ids = defaultdict(set)
    for number, row in enumerate(metadata, 1):
        if identifier := lake_id(row["Vatten"]):
            by_id[identifier].append((number, row))
    for row in sites:
        if identifier := lake_id(row["Sjö"]):
            if code := row.get("EU_CD", "").strip():
                site_ids[identifier].add(code)
    groups = defaultdict(list)
    unresolved = []
    for location in locations:
        identifier = lake_id(location["waterbody_key"])
        if identifier is None:
            unresolved.append({"location_id": location["id"], "reason": "invalid_source_lake_id"})
        else:
            groups[identifier].append(dict(location))
    features, links = [], []
    for identifier, members in sorted(groups.items()):
        candidates = by_id[identifier]
        geometry, status = reference_point([r for _, r in candidates], transform)
        waterbody = str(uuid5(NAMESPACE_URL, "fishtactix:smhi-sjoid:" + identifier))
        properties = {
            "waterbody_id": waterbody,
            "source_lake_id": identifier,
            "source_names": sorted({m["waterbody_key"] for m in members}),
            "source_location_ids": sorted(m["id"] for m in members),
            "metadata_rows": [n for n, _ in candidates],
            "external_eu_cd_candidates": sorted(site_ids[identifier]),
            "geometry_status": status,
            "point_role": "lake_reference_not_survey_or_angler_position",
            "boundary": None,
            "population_level": None,
            "eligible_for_product": False,
            "source_crs": "EPSG:3006",
            "source_coordinates": sorted(
                {(r.get("S99TM_E", ""), r.get("S99TM_N", "")) for _, r in candidates}
            ),
        }
        features.append(
            {"type": "Feature", "id": waterbody, "geometry": geometry, "properties": properties}
        )
        links.extend(
            {
                "source_location_id": m["id"],
                "waterbody_id": waterbody,
                "match_basis": "exact_source_lake_id",
                "geometry_status": status,
            }
            for m in members
        )
    return {"type": "FeatureCollection", "features": features}, links, unresolved


def build(database, directory, output):
    from pyproj import Transformer

    inputs = [database, directory / "se-nors-metadata.csv", directory / "se-nors-sites.csv"]
    if output.resolve() in {p.resolve() for p in inputs}:
        raise ValueError("Output must not overwrite an input")
    hashes = {str(p): digest(p) for p in inputs}
    with sqlite3.connect(database.resolve().as_uri() + "?mode=ro", uri=True) as db:
        db.row_factory = sqlite3.Row
        locations = list(db.execute("SELECT * FROM locations WHERE provider='se-nors' ORDER BY id"))
    transformer = Transformer.from_crs(3006, 4326, always_xy=True)
    geojson, links, unresolved = crosswalk(
        locations, csv_rows(inputs[1]), csv_rows(inputs[2]), transformer.transform
    )
    if hashes != {str(p): digest(p) for p in inputs}:
        raise ValueError("Input changed during build")
    report = {
        "input_sha256": hashes,
        "source_locations": len(locations),
        "source_lakes": len(geojson["features"]),
        "linked_locations": len(links),
        "geometry_status": dict(
            Counter(f["properties"]["geometry_status"] for f in geojson["features"])
        ),
        "product_boundaries": 0,
        "eligible_for_product": False,
        "links": links,
        "unresolved_locations": unresolved,
    }
    output.mkdir(parents=True, exist_ok=True)
    for filename, content in (("waterbodies.geojson", geojson), ("crosswalk.json", report)):
        (output / filename).write_text(json.dumps(content, ensure_ascii=False, indent=2) + "\n")
    return {k: v for k, v in report.items() if k not in ("links", "unresolved_locations")}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--database", type=Path, required=True)
    parser.add_argument("--directory", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    print(
        json.dumps(build(args.database, args.directory, args.output), ensure_ascii=False, indent=2)
    )


if __name__ == "__main__":
    main()

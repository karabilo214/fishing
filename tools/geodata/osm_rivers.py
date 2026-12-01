"""Mapped OSM river surfaces -> pinned waterbody GeoJSON lines (ODbL 1.0).

River centre lines are deliberately not buffered into invented banks. Each OSM area
keeps its own identity: a mapped river section is not presented as the entire river.
Names, depth and volume remain unknown when not supplied by the source.
"""

from __future__ import annotations

import argparse
import gzip
import json
import re
from pathlib import Path

from tools.geodata.hydrolakes import sha256_file
from tools.geodata.osm_names import approx_area_m2

SOURCE = "osm-rivers"
ATTRIBUTION = "© OpenStreetMap contributors, ODbL 1.0"


def is_river_surface(tags):
    return tags.get("waterway") == "riverbank" or (
        tags.get("natural") == "water" and tags.get("water") == "river"
    )


def record(osm_id, tags, polygon, country_code):
    """Keep mapped polygon geometry; never turn a line into a river surface."""
    from shapely.geometry import mapping

    if not is_river_surface(tags) or polygon.is_empty:
        return None
    if polygon.geom_type not in {"Polygon", "MultiPolygon"} or not polygon.is_valid:
        return None
    area = approx_area_m2(polygon)
    if area <= 0:
        return None
    return {
        "type": "Feature",
        "geometry": mapping(polygon),
        "properties": {
            "source": SOURCE,
            "source_id": osm_id,
            "kind": "river",
            "name": tags.get("name", "").strip()[:255] or None,
            "country_code": country_code,
            "area_m2": round(area, 2),
            "depth_avg_m": None,
            "depth_avg_status": None,
            "volume_m3": None,
            "volume_status": None,
        },
    }


def export(pbf: Path, output: Path, country_code: str, expected_sha256: str):
    import osmium
    import shapely

    checksum = sha256_file(pbf)
    if checksum != expected_sha256:
        raise ValueError("OSM extract checksum mismatch")
    if re.fullmatch(r"[A-Z]{2}", country_code) is None:
        raise ValueError("ISO country code required")
    reader = osmium.io.Reader(str(pbf), osmium.osm.osm_entity_bits.NOTHING)
    try:
        data_date = reader.header().get("osmosis_replication_timestamp") or None
    finally:
        reader.close()
    water = osmium.filter.TagFilter(("water", "river"), ("waterway", "riverbank"))
    processor = (
        osmium.FileProcessor(str(pbf))
        .with_areas(water)
        .with_filter(osmium.filter.EntityFilter(osmium.osm.AREA))
        .with_filter(water)
    )
    factory = osmium.geom.WKBFactory()
    output.parent.mkdir(parents=True, exist_ok=True)
    temporary = output.with_suffix(output.suffix + ".tmp")
    counts = {"imported": 0, "named": 0, "invalid": 0}
    with gzip.open(temporary, "wt", encoding="utf-8") as stream:
        for obj in processor:
            tags = dict(obj.tags)
            if not is_river_surface(tags):
                continue
            try:
                polygon = shapely.from_wkb(factory.create_multipolygon(obj))
            except RuntimeError:
                counts["invalid"] += 1
                continue
            identifier = ("w" if obj.from_way() else "r") + str(obj.orig_id())
            item = record(identifier, tags, polygon, country_code)
            if item is None:
                counts["invalid"] += 1
                continue
            stream.write(json.dumps(item, ensure_ascii=False, separators=(",", ":")) + "\n")
            counts["imported"] += 1
            counts["named"] += item["properties"]["name"] is not None
    temporary.replace(output)
    manifest = {
        "source": SOURCE,
        "country_code": country_code,
        "data_date": data_date,
        "licence": "ODbL 1.0",
        "attribution": ATTRIBUTION,
        "source_url": "https://www.openstreetmap.org/copyright",
        "input": pbf.name,
        "input_sha256": checksum,
        "output_sha256": sha256_file(output),
        "scope": "mapped_river_surface_sections_not_complete_river_network",
        **counts,
    }
    output.with_suffix(".manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    return manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--country", required=True)
    parser.add_argument("--sha256", required=True)
    args = parser.parse_args()
    print(json.dumps(export(args.input, args.output, args.country, args.sha256)))


if __name__ == "__main__":
    main()

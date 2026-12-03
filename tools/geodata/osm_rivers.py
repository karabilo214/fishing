"""Mapped OSM river surfaces and axes -> pinned GeoJSON lines (ODbL 1.0).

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
from tools.geodata.osm_names import approx_area_m2, localized_names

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
            "names": localized_names(tags),
            "name_provenance": {"licence": "ODbL 1.0", "attribution": ATTRIBUTION},
            "country_code": country_code,
            "area_m2": round(area, 2),
            "depth_avg_m": None,
            "depth_avg_status": None,
            "volume_m3": None,
            "volume_status": None,
        },
    }


def centre_line_record(identifier, name, line, country, group=None, names=None):
    """Retain an original river axis without manufacturing a bank or width."""
    from shapely.geometry import mapping

    return {
        "type": "Feature",
        "geometry": mapping(line),
        "properties": {
            "source": SOURCE,
            "source_id": identifier,
            "kind": "river",
            "name": name,
            "names": names or {},
            "name_provenance": {"licence": "ODbL 1.0", "attribution": ATTRIBUTION},
            "country_code": country,
            "area_m2": None,
            "depth_avg_m": None,
            "depth_avg_status": None,
            "volume_m3": None,
            "volume_status": None,
            "river_group": group,
            "geometry_scope": "source_river_centre_line_not_water_surface",
        },
    }


def surface_name(polygon, centre_lines, tree):
    """Use a centre-line name only when all intersecting river names agree."""
    matches = {}
    for position in tree.query(polygon):
        line, identifier, name = centre_lines[int(position)]
        if name and polygon.intersection(line).length > 0:
            matches.setdefault(name.strip().casefold(), []).append((identifier, name.strip()))
    if len(matches) != 1:
        return None
    evidence = next(iter(matches.values()))
    return evidence[0][1], sorted(identifier for identifier, _ in evidence)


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
        .with_filter(
            osmium.filter.EntityFilter(osmium.osm.WAY | osmium.osm.AREA | osmium.osm.RELATION)
        )
        .with_filter(
            osmium.filter.TagFilter(
                ("water", "river"), ("waterway", "riverbank"), ("waterway", "river")
            )
        )
    )
    factory = osmium.geom.WKBFactory()
    centre_lines = []
    direct_names = {}
    relations = {}
    features = []
    counts = {
        "imported": 0,
        "named": 0,
        "invalid": 0,
        "surface_sections": 0,
        "centre_line_sections": 0,
        "names_from_centre_lines": 0,
    }
    for obj in processor:
        tags = dict(obj.tags)
        if obj.is_relation():
            if tags.get("type") == "waterway" and tags.get("waterway") == "river":
                for member in obj.members:
                    if member.type == "w":
                        relations.setdefault("w" + str(member.ref), []).append(
                            ("r" + str(obj.id), tags.get("name"))
                        )
            continue
        if obj.is_way():
            if tags.get("waterway") == "river":
                try:
                    line = shapely.from_wkb(factory.create_linestring(obj))
                    if line.is_valid and line.length > 0:
                        identifier = "w" + str(obj.id)
                        direct_names[identifier] = localized_names(tags)
                        centre_lines.append((line, identifier, tags.get("name")))
                    else:
                        counts["invalid"] += 1
                except RuntimeError:
                    counts["invalid"] += 1
            continue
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
        features.append((item, polygon))
    groups = {}
    resolved = []
    for line, identifier, name in centre_lines:
        parents = relations.get(identifier, [])
        if len(parents) == 1:
            groups[identifier] = parents[0][0]
            name = name or parents[0][1]
        resolved.append((line, identifier, name))
    centre_lines = resolved
    line_tree = shapely.STRtree([line for line, _, _ in centre_lines])
    surface_tree = shapely.STRtree([polygon for _, polygon in features])
    surface_ids = {item["properties"]["source_id"] for item, _ in features}
    output.parent.mkdir(parents=True, exist_ok=True)
    temporary = output.with_suffix(output.suffix + ".tmp")
    with gzip.open(temporary, "wt", encoding="utf-8") as stream:
        for item, polygon in features:
            if item["properties"]["name"] is None:
                match = surface_name(polygon, centre_lines, line_tree)
                if match is not None:
                    item["properties"]["name"], evidence = match
                    item["properties"]["name_source_osm_ids"] = evidence
                    counts["names_from_centre_lines"] += 1
            matching_groups = {
                groups[centre_lines[int(i)][1]]
                for i in line_tree.query(polygon)
                if centre_lines[int(i)][1] in groups
                and item["properties"]["name"]
                and (centre_lines[int(i)][2] or "").strip().casefold()
                == item["properties"]["name"].strip().casefold()
                and polygon.intersection(centre_lines[int(i)][0]).length > 0
            }
            if len(matching_groups) == 1:
                item["properties"]["river_group"] = next(iter(matching_groups))
            stream.write(json.dumps(item, ensure_ascii=False, separators=(",", ":")) + "\n")
            counts["surface_sections"] += 1
            counts["imported"] += 1
            counts["named"] += item["properties"]["name"] is not None
        for line, identifier, name in centre_lines:
            if identifier in surface_ids:
                continue
            covered = [features[int(i)][1] for i in surface_tree.query(line)]
            if covered and shapely.union_all(covered).covers(line):
                continue
            item = centre_line_record(
                identifier,
                name,
                line,
                country_code,
                groups.get(identifier),
                direct_names.get(identifier),
            )
            stream.write(json.dumps(item, ensure_ascii=False, separators=(",", ":")) + "\n")
            counts["centre_line_sections"] += 1
            counts["imported"] += 1
            counts["named"] += name is not None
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
        "scope": "mapped_river_surfaces_and_centre_line_sections_not_complete_network",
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

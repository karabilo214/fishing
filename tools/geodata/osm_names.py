"""Named standing waters from an OpenStreetMap extract (ODbL) -> NDJSON for the backend.

Only polygons that are lakes, ponds, reservoirs or oxbows and carry a `name` are kept; rivers,
canals, sea lagoons and technical basins are not waterbodies the app names. Each line keeps
the OSM id, the name (and `name:en` when present), a point inside the polygon and its
approximate area, which the backend uses to match the polygon to a waterbody (ADR-0017).
Geometry itself is not exported: the names are a separate dataset, not a merged map.

    python3 -m tools.geodata.osm_names europe/estonia-latest.osm.pbf OUT.ndjson.gz \\
        --region europe/estonia --sha256 PIN
"""

from __future__ import annotations

import argparse
import gzip
import json
import math
from pathlib import Path

from tools.geodata.hydrolakes import sha256_file

DATASET = {
    "provider": "OpenStreetMap contributors",
    "title": "Named standing waters",
    "kind": "waterbody_names",
    "licence": "ODbL 1.0",
    "attribution": "© OpenStreetMap contributors",
}

# water=* values that are standing waters the app may name; a missing value counts as one.
STANDING = {"lake", "pond", "reservoir", "oxbow", "lake;pond", "reflecting_pool"}
# Below the smallest HydroLAKES lake (10 ha) by an order of magnitude: never matched anyway.
MIN_AREA_M2 = 10_000.0
EARTH_M_PER_DEG = 111_320.0


def is_standing_water(tags):
    """True for named lakes, ponds and reservoirs; rivers, canals and lagoons are skipped."""
    if not tags.get("name") and not localized_names(tags):
        return False
    if tags.get("natural") == "water":
        water = tags.get("water")
        return water is None or water in STANDING
    return tags.get("landuse") == "reservoir"


def approx_area_m2(polygon):
    """Area of a lon/lat polygon in m², scaled by the cosine of its latitude (good to ~1%)."""
    lat = polygon.representative_point().y
    return polygon.area * EARTH_M_PER_DEG * EARTH_M_PER_DEG * math.cos(math.radians(lat))


def localized_names(tags):
    """Only explicit source language tags, never inferred translation/transliteration."""
    return {
        language: tags["name:" + language].strip()
        for language in ("en", "de", "ru", "uk")
        if tags.get("name:" + language, "").strip()
    }


def record(osm_id, tags, polygon):
    """One output line, or None when the polygon is too small to be a waterbody."""
    if polygon.is_empty:
        return None
    area = approx_area_m2(polygon)
    if area < MIN_AREA_M2:
        return None
    point = polygon.representative_point()
    item = {
        "osm_id": osm_id,
        "name": tags.get("name", "").strip()[:100] or None,
        "latitude": round(point.y, 6),
        "longitude": round(point.x, 6),
        "area_m2": round(area),
    }
    names = localized_names(tags)
    if names:
        item["names"] = names
    if "en" in names:
        item["name_en"] = names["en"]
    return item


def export(pbf: Path, output: Path, region: str, expected_sha256=None):
    import osmium
    import shapely

    input_sha256 = sha256_file(pbf)
    if expected_sha256 is not None and input_sha256 != expected_sha256:
        raise ValueError("OSM extract checksum mismatch")
    header = osmium.io.Reader(str(pbf), osmium.osm.osm_entity_bits.NOTHING).header()
    data_date = (header.get("osmosis_replication_timestamp") or "")[:10] or None
    wkb = osmium.geom.WKBFactory()
    written = 0
    tmp = output.with_suffix(output.suffix + ".tmp")
    output.parent.mkdir(parents=True, exist_ok=True)
    dataset_id = "osm-" + region.replace("/", "-")
    with gzip.open(tmp, "wt", encoding="utf-8") as out:
        dataset = {**DATASET, "id": dataset_id, "region": region, "data_date": data_date}
        out.write(json.dumps({"dataset": {**dataset, "input_sha256": input_sha256}}) + "\n")
        water = osmium.filter.TagFilter(("natural", "water"), ("landuse", "reservoir"))
        # Only assembled areas reach Python; nodes and other objects stay in C++.
        processor = (
            osmium.FileProcessor(str(pbf))
            .with_areas(water)
            .with_filter(osmium.filter.EntityFilter(osmium.osm.AREA))
            .with_filter(water)
        )
        for obj in processor:
            tags = dict(obj.tags)
            if not is_standing_water(tags):
                continue
            try:
                polygon = shapely.from_wkb(wkb.create_multipolygon(obj))
            except RuntimeError:
                continue  # broken multipolygon in the source
            if not polygon.is_valid:
                polygon = shapely.make_valid(polygon)
            osm_id = ("w" if obj.from_way() else "r") + str(obj.orig_id())
            item = record(osm_id, tags, polygon)
            if item is not None:
                out.write(json.dumps(item, ensure_ascii=False, separators=(",", ":")) + "\n")
                written += 1
    tmp.replace(output)
    return {
        "dataset": dataset_id,
        "region": region,
        "data_date": data_date,
        "input": pbf.name,
        "input_sha256": input_sha256,
        "names": written,
        "output_sha256": sha256_file(output),
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pbf", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--region", required=True, help="Geofabrik path, e.g. europe/estonia")
    parser.add_argument("--sha256", default=None, help="expected SHA-256 of the .osm.pbf file")
    args = parser.parse_args(argv)
    manifest = export(args.pbf, args.output, args.region, args.sha256)
    manifest_path = args.output.with_name(args.output.name.split(".")[0] + ".manifest.json")
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n")
    print(json.dumps({k: manifest[k] for k in ("names", "output_sha256")}))


if __name__ == "__main__":
    main()

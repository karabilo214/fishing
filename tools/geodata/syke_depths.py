"""SYKE measured lake depth zones (CC BY 4.0) -> newline-delimited GeoJSON for the backend.

The first line describes the dataset (provenance, licence, CRS, vertical reference); every
following line is one measured depth zone with its class range in metres. Islands ("Saari")
and polygons without a depth class are skipped: nothing is inferred for them. Coordinates
stay in the source CRS (EPSG:3067, metres); the backend transforms them with PostGIS.

    python3 -m tools.geodata.syke_depths Syvyysalue.shp OUTPUT.ndjson.gz --sha256 PIN
"""

from __future__ import annotations

import argparse
import gzip
import json
import math
import re
from pathlib import Path

from tools.geodata.hydrolakes import sha256_file

DATASET = {
    "id": "syke-depth-areas",
    "provider": "Finnish Environment Institute (SYKE)",
    "title": "Järvien ja jokien syvyysaineisto: syvyysalueet",
    "kind": "measured_depth_zones",
    "mode": "A",
    "licence": "CC BY 4.0",
    "attribution": "Lähde: SYKE",
    "srid": 3067,
    # Metadata of the shapefile (Syvyysalue.shp.xml): dataset date, map scale, method.
    "data_date": "2016-09-13",
    "scale": "1:10000",
    "quality": "echo_sounding",
    "vertical_reference": "depth below the lake's reference water level",
}
FIELDS = ["Syvyysvali", "SyvMittaus", "SyvMitta_1", "JarviTunnu"]
ISLAND = "Saari"


def depth_range(label):
    """'1,5-3' -> (1.5, 3.0). Returns None for islands and missing classes."""
    if label is None or label.strip() in ("", ISLAND):
        return None
    parts = label.replace(",", ".").split("-")
    if len(parts) != 2:
        raise ValueError(f"Unknown depth class: {label!r}")
    low, high = float(parts[0]), float(parts[1])
    if not (math.isfinite(low) and math.isfinite(high) and 0 <= low < high):
        raise ValueError(f"Invalid depth class: {label!r}")
    return low, high


# Survey suffixes that are not part of a lake's name: water level reference ("(N60+75.80)",
# ", N60+21.39"), basin of a split lake ("(p)" north, "(e)" south, "(i)" east, "(l)" west),
# survey notes ("(ump.kasv.)") and repeat counters ("x2").
_NAME_SUFFIX = re.compile(
    r"\s*(\((?:[^()]*N\d{2}[^()]*|[peilm]|ump\.kasv\.)\)|,?\s*N\d{2}[+ ]?[\d.]*)\s*(x\d+)?\s*$"
)


def lake_name(survey_name):
    """The lake's name from a survey title, or None when it is not a plain name.

    Titles that list several waters or a river section ("Kymijoki, Keltti-Koria"), carry
    coordinates instead of a name or start in lower case are not names: nothing is guessed.
    """
    if survey_name is None:
        return None
    name = " ".join(str(survey_name).split())
    previous = None
    while previous != name:
        previous = name
        name = _NAME_SUFFIX.sub("", name).strip()
    if not name or not name[0].isupper() or any(ch.isdigit() or ch in ",()/" for ch in name):
        return None
    return name[:100]


def _text(value, limit):
    if value is None:
        return None
    value = str(value).strip()
    return value[:limit] or None


def feature(fid, record, geometry):
    """One depth zone, or None when the polygon carries no depth (island, no class)."""
    depth = depth_range(record["Syvyysvali"])
    if depth is None:
        return None
    return {
        "type": "Feature",
        "geometry": geometry,
        "properties": {
            "source_id": str(fid),
            "lake_ref": _text(record["JarviTunnu"], 32),
            "survey_ref": _text(record["SyvMittaus"], 32),
            "survey_name": _text(record["SyvMitta_1"], 100),
            # Rivers have no lake reference; their survey titles name sections, not lakes.
            "lake_name": lake_name(record["SyvMitta_1"]) if record["JarviTunnu"] else None,
            "depth_min_m": depth[0],
            "depth_max_m": depth[1],
        },
    }


def export(shapefile: Path, output: Path, expected_sha256=None):
    import shapely
    from pyogrio.raw import read

    input_sha256 = sha256_file(shapefile)
    if expected_sha256 is not None and input_sha256 != expected_sha256:
        raise ValueError("SYKE shapefile checksum mismatch")
    meta, fids, geometries, fields = read(shapefile, columns=FIELDS, return_fids=True)
    # pyogrio returns fields in file order; map them by the names it reports.
    columns = dict(zip(meta["fields"], fields, strict=True))
    written = skipped = 0
    lakes = set()
    tmp = output.with_suffix(output.suffix + ".tmp")
    output.parent.mkdir(parents=True, exist_ok=True)
    header = {"dataset": {**DATASET, "input_sha256": input_sha256}}
    with gzip.open(tmp, "wt", encoding="utf-8") as out:
        out.write(json.dumps(header, ensure_ascii=False) + "\n")
        for i, wkb in enumerate(geometries):
            record = {name: columns[name][i] for name in FIELDS}
            if depth_range(record["Syvyysvali"]) is None:
                skipped += 1
                continue
            geom = shapely.from_wkb(wkb)
            if not geom.is_valid:
                geom = shapely.make_valid(geom)
            # Centimetre grid in metres: far below the 1:10 000 survey accuracy.
            geom = shapely.set_precision(geom, 0.01)
            if geom.is_empty:
                skipped += 1
                continue
            item = feature(int(fids[i]), record, json.loads(shapely.to_geojson(geom)))
            out.write(json.dumps(item, separators=(",", ":"), ensure_ascii=False) + "\n")
            written += 1
            if item["properties"]["lake_ref"]:
                lakes.add(item["properties"]["lake_ref"])
    tmp.replace(output)
    return {
        "dataset": DATASET["id"],
        "licence": DATASET["licence"],
        "attribution": DATASET["attribution"],
        "input": shapefile.name,
        "input_sha256": input_sha256,
        "zones": written,
        "skipped_without_depth": skipped,
        "lakes_with_reference": len(lakes),
        "output_sha256": sha256_file(output),
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("shapefile", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--sha256", default=None, help="expected SHA-256 of the .shp file")
    args = parser.parse_args(argv)
    manifest = export(args.shapefile, args.output, args.sha256)
    manifest_path = args.output.with_name(args.output.name.split(".")[0] + ".manifest.json")
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n")
    print(json.dumps({k: manifest[k] for k in ("zones", "output_sha256")}))


if __name__ == "__main__":
    main()

"""Prepare checksum-pinned species/basin context, never lake-presence assertions."""

import argparse
import gzip
import hashlib
import json
import sqlite3
import zipfile
from collections import Counter, defaultdict
from pathlib import Path
from xml.etree import ElementTree as ET  # noqa: S405 - pinned primary-source workbook

SOURCE = "freshwater-basins-202412"
URL = "https://doi.org/10.5281/zenodo.19511163"
NS = "{http://schemas.openxmlformats.org/spreadsheetml/2006/main}"


def digest(path):
    with path.open("rb") as handle:
        return hashlib.file_digest(handle, "sha256").hexdigest()


def worksheet(path):
    """Read source values without altering the original workbook or its taxonomy."""
    with zipfile.ZipFile(path) as archive:
        strings = []
        for _, element in ET.iterparse(archive.open("xl/sharedStrings.xml"), events=["end"]):  # noqa: S314
            if element.tag == NS + "si":
                strings.append("".join(t.text or "" for t in element.iter(NS + "t")))
                element.clear()
        header = None
        for _, row in ET.iterparse(archive.open("xl/worksheets/sheet1.xml"), events=["end"]):  # noqa: S314
            if row.tag != NS + "row":
                continue
            values = {}
            for cell in row:
                value = cell.find(NS + "v")
                value = value.text if value is not None else ""
                if cell.get("t") == "s":
                    value = strings[int(value)]
                column = "".join(c for c in cell.get("r", "") if c.isalpha())
                values[column] = value
            if header is None:
                header = values
                if set(header.values()) != {
                    "cas_info",
                    "year_description",
                    "references",
                    "authorship",
                    "valid_name",
                    "class",
                    "order",
                    "family",
                    "basin",
                }:
                    raise ValueError("Unexpected species workbook schema")
            elif values.get("E"):
                yield {header[k]: v for k, v in values.items() if k in header}
            row.clear()


def taxonomy(catalog, excluded):
    with sqlite3.connect(f"file:{catalog}?mode=ro", uri=True) as connection:
        names = {
            name: identity
            for identity, name in connection.execute(
                "SELECT id, scientific_name FROM species WHERE extinct IS NULL OR extinct = 0"
            )
        }
    with sqlite3.connect(f"file:{excluded}?mode=ro", uri=True) as connection:
        extinct = {
            name
            for (name,) in connection.execute(
                "SELECT json_extract(payload,'$.scientific_name') FROM records "
                "WHERE json_extract(payload,'$.extinct') = 1"
            )
        }
    return names, extinct


def prepare(directory, catalog, excluded, output):
    import pyogrio
    from shapely import from_wkb, get_parts, make_valid
    from shapely.geometry import MultiPolygon, mapping

    manifest = json.loads((directory / "zenodo-record.json").read_text())
    if manifest["id"] != 19511163 or manifest["metadata"]["license"]["id"] != "cc-by-4.0":
        raise ValueError("Pinned dataset identity and CC BY 4.0 required")
    pins = {}
    for item in manifest["files"]:
        if item["key"].endswith(".rds"):
            continue
        path = directory / item["key"]
        with path.open("rb") as handle:
            checksum = "md5:" + hashlib.file_digest(handle, "md5").hexdigest()  # noqa: S324 - upstream integrity pin
        if checksum != item["checksum"]:
            raise ValueError("Upstream checksum mismatch: " + item["key"])
        pins[item["key"]] = digest(path)
    names, extinct = taxonomy(catalog, excluded)
    meta, _, geometries, values = pyogrio.raw.read(directory / "Basin_202412_3364.shp")
    if meta["crs"] != "EPSG:4326":
        raise ValueError("WGS84 geometries required")
    basins = []
    identities = defaultdict(list)
    for i, geometry in enumerate(geometries):
        fields = {key: values[j][i] for j, key in enumerate(meta["fields"])}
        fixed = make_valid(from_wkb(geometry))
        polygons = [p for p in get_parts(fixed) if p.geom_type == "Polygon"]
        if not polygons:
            raise ValueError("Missing basin polygon")
        row = {
            "kind": "basin",
            "id": fields["basin_d"],
            "name": fields["basin"],
            "realm": fields["bggrph_"],
            "geometry": mapping(MultiPolygon(polygons)),
        }
        basins.append(row)
        identities[row["name"]].append(row["id"])
    if any(len(v) != 1 for v in identities.values()):
        raise ValueError("Basin names are not unique join keys")
    counts = Counter()
    species = []
    for row in worksheet(directory / "cas_freshwater_202412.xlsx"):
        counts["source_species"] += 1
        name = row["valid_name"].strip()
        if name in extinct:
            counts["excluded_extinct"] += 1
            continue
        basin_names = sorted({n.strip() for n in row["basin"].split(";") if n.strip()})
        if any(n not in identities for n in basin_names):
            raise ValueError("Unknown basin reference for " + name)
        identity = names.get(name)
        counts["catalog_matched" if identity else "catalog_unresolved"] += 1
        counts["basin_species_links"] += len(basin_names)
        species.append(
            {
                "kind": "species",
                "scientific_name": name,
                "biological_species_id": identity,
                "references": row["references"],
                "family": row["family"],
                "basins": [identities[n][0] for n in basin_names],
            }
        )
    dataset = {
        "id": SOURCE,
        "provider": SOURCE,
        "url": URL,
        "licence": "CC BY 4.0",
        "attribution": "Ding (2026), based on Tedesco et al. (2017), doi:10.5281/zenodo.19511163",
        "data_date": "2024-12-31",
        "source_sha256": pins,
        "catalog_sha256": digest(catalog),
        "extinction_source_sha256": digest(excluded),
        "scope": "drainage_basin_context_not_waterbody_presence",
        "audit": dict(counts),
    }
    with gzip.open(output, "wt", encoding="utf-8") as handle:
        for item in [{"dataset": dataset}, *basins, *species]:
            handle.write(
                json.dumps(item, ensure_ascii=False, separators=(",", ":"), allow_nan=False) + "\n"
            )
    return {**counts, "basins": len(basins), "sha256": digest(output), "output": str(output)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--catalog", type=Path, required=True)
    parser.add_argument("--extinction-source", type=Path, required=True)
    args = parser.parse_args()
    print(
        json.dumps(
            prepare(args.directory, args.catalog, args.extinction_source, args.output), indent=2
        )
    )


if __name__ == "__main__":
    main()

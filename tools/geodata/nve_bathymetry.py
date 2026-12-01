"""Archive NVE's numeric bathymetry without converting contours into depth zones.

Run: python3 -m tools.geodata.nve_bathymetry OUTPUT_DIRECTORY
The snapshot is research input, not the measured-zone backend import format.
"""

from __future__ import annotations

import argparse
import json
from datetime import UTC, datetime
from pathlib import Path
from urllib.parse import urlencode
from urllib.request import urlopen

from tools.geodata.hydrolakes import sha256_file

BASE = "https://kart.nve.no/enterprise/rest/services/Innsjodatabase2/MapServer"
LAYERS = {1: "depth_points", 2: "depth_contours", 3: "survey_boundaries", 4: "survey_catalogue"}


def request(url, parameters):
    with urlopen(url + "?" + urlencode(parameters), timeout=120) as response:  # noqa: S310
        data = json.load(response)
    if "error" in data:
        raise ValueError(f"NVE API error: {data['error']}")
    return data


def validate_batch(data, expected, oid):
    """Reject silent ArcGIS truncation, missing IDs, duplicates and missing geometries."""
    features = data.get("features", [])
    ids = [f["properties"][oid] for f in features]
    if data.get("exceededTransferLimit") or len(ids) != len(set(ids)) or set(ids) != set(expected):
        raise ValueError("Incomplete or duplicate NVE batch")
    if any(f.get("geometry") is None for f in features):
        raise ValueError("NVE feature without geometry")
    return features


def snapshot(output):
    output.mkdir(parents=True, exist_ok=True)
    (output / "manifest.json").unlink(missing_ok=True)
    manifest = {
        "format": "fishtactix.nve-bathymetry-snapshot/v1",
        "retrieved_at": datetime.now(UTC).isoformat(),
        "source": BASE,
        "attribution": "Norges vassdrags- og energidirektorat (NVE)",
        "licence": "NLOD 1.0",
        "licence_source": (
            "https://kartkatalog.geonorge.no/api/getdata/823b8639-9a49-41bf-8571-3608435eb149"
        ),
        "product_imported": False,
        "layers": [],
    }
    for layer, name in LAYERS.items():
        url = f"{BASE}/{layer}"
        metadata = request(url, {"f": "json"})
        (output / f"{name}.metadata.json").write_text(
            json.dumps(metadata, ensure_ascii=False, indent=2) + "\n"
        )
        listing = request(f"{url}/query", {"where": "1=1", "returnIdsOnly": "true", "f": "json"})
        ids = sorted(listing["objectIds"])
        if not ids or len(ids) != len(set(ids)):
            raise ValueError("Empty or duplicate NVE object IDs")
        oid = listing["objectIdFieldName"]
        target = output / f"{name}.ndjson"
        temporary = target.with_suffix(".partial")
        lakes = set()
        missing_depth = 0
        with temporary.open("w") as stream:
            for offset in range(0, len(ids), 100):
                batch = ids[offset : offset + 100]
                data = request(
                    f"{url}/query",
                    {
                        "objectIds": ",".join(map(str, batch)),
                        "outFields": "*",
                        "returnGeometry": "true",
                        "outSR": 4326,
                        "f": "geojson",
                    },
                )
                for feature in validate_batch(data, batch, oid):
                    properties = feature["properties"]
                    if properties.get("vatnlnr") is not None:
                        lakes.add(properties["vatnlnr"])
                    if layer in (1, 2) and properties.get("dybde_m") is None:
                        missing_depth += 1
                    stream.write(json.dumps(feature, ensure_ascii=False, allow_nan=False) + "\n")
        # Detect changed inventories during collection; never certify a partial snapshot.
        after = request(f"{url}/query", {"where": "1=1", "returnIdsOnly": "true", "f": "json"})
        if sorted(after["objectIds"]) != ids:
            raise ValueError("NVE layer changed during collection; retry snapshot")
        temporary.replace(target)
        digest = sha256_file(target)
        manifest["layers"].append(
            {
                "layer": layer,
                "name": name,
                "file": target.name,
                "features": len(ids),
                "lake_refs": len(lakes),
                "missing_depth": missing_depth if layer in (1, 2) else None,
                "sha256": digest,
                "bytes": target.stat().st_size,
                "crs": "EPSG:4326",
                "vertical_reference": "unconfirmed; preserve published dybde_m",
            }
        )
        print(f"{name}: {len(ids)} features / {len(lakes)} lake references", flush=True)
    target = output / "manifest.json"
    target.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
    return manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    snapshot(args.output)


if __name__ == "__main__":
    main()

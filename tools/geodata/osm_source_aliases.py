"""Explicit river language tags, matched only to existing osm-rivers source records."""

from __future__ import annotations

import argparse
import gzip
import json
from pathlib import Path

from tools.geodata.hydrolakes import sha256_file
from tools.geodata.osm_names import DATASET, localized_names
from tools.geodata.osm_rivers import is_river_surface


def record(identifier, tags):
    names = localized_names(tags)
    if not names or not (is_river_surface(tags) or tags.get("waterway") == "river"):
        return None
    return {"source": "osm-rivers", "osm_id": identifier, "names": names}


def export(pbf, output, region):
    import osmium

    source_sha = sha256_file(pbf)
    header = osmium.io.Reader(str(pbf), osmium.osm.osm_entity_bits.NOTHING).header()
    date = (header.get("osmosis_replication_timestamp") or "")[:10] or None
    dataset = {
        **DATASET,
        "kind": "waterbody_source_aliases",
        "title": "Explicit mapped river name aliases",
        "id": "osm-river-aliases-" + region.replace("/", "-"),
        "region": region,
        "data_date": date,
        "input_sha256": source_sha,
    }
    output.parent.mkdir(parents=True, exist_ok=True)
    counts = dict.fromkeys(("ru", "uk", "en", "de"), 0)
    count = 0
    tmp = output.with_suffix(output.suffix + ".tmp")
    with gzip.open(tmp, "wt", encoding="utf-8") as stream:
        stream.write(json.dumps({"dataset": dataset}, ensure_ascii=False) + "\n")

        class Handler(osmium.SimpleHandler):
            def write(self, obj, prefix):
                nonlocal count
                item = record(prefix + str(obj.id), dict(obj.tags))
                if item is not None:
                    stream.write(json.dumps(item, ensure_ascii=False, separators=(",", ":")) + "\n")
                    count += 1
                    for language in item["names"]:
                        counts[language] += 1

            def way(self, obj):
                self.write(obj, "w")

            def relation(self, obj):
                self.write(obj, "r")

        Handler().apply_file(str(pbf))
    tmp.replace(output)
    return {
        "dataset": dataset,
        "records": count,
        "aliases": counts,
        "output_sha256": sha256_file(output),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pbf", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--region", required=True)
    args = parser.parse_args()
    manifest = export(args.pbf, args.output, args.region)
    args.output.with_suffix(".manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n"
    )
    print(json.dumps(manifest, ensure_ascii=False))


if __name__ == "__main__":
    main()

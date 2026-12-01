"""Prepare original CC0 GLOBathy GeoTIFFs for model-only backend raster import.

Small source rasters remain unchanged. Large model grids are area-averaged, with the
operation and actual cell sizes recorded. HydroLAKES IDs provide the exact join.
"""

from __future__ import annotations

import argparse
import base64
import gzip
import hashlib
import json
import re
import shutil
import tempfile
import zipfile
from pathlib import Path

from tools.geodata.hydrolakes import sha256_file

ARCHIVE_MD5 = "d848696696b5187541a7b572a9871cbe"
ARCHIVE_BYTES = 16727583261
NAME = re.compile(r"(?:^|/)([0-9]+)_bathymetry\.tif$")
DATASET = {
    "id": "globathy-v1",
    "provider": "Khazaei et al. (2022)",
    "title": "GLOBathy Bathymetry Rasters v1",
    "kind": "modelled_bathymetry_raster",
    "mode": "C",
    "licence": "CC0 1.0",
    "attribution": "GLOBathy, Khazaei et al. (2022), doi:10.1038/s41597-022-01132-9",
    "source_url": "https://doi.org/10.6084/m9.figshare.13404635.v1",
    "licence_url": "https://creativecommons.org/publicdomain/zero/1.0/",
    "srid": 4326,
    "quality": "modelled_not_surveyed",
    "vertical_reference": "modelled depth below the HydroLAKES water surface; not a measured datum",
    "native_resolution_arc_seconds": 1,
    "large_grid_policy": "GeoTIFFs over 8 MiB: area-average to at most 2048 cells per axis",
}


def lake_ids(path):
    opener = gzip.open if path.suffix == ".gz" else open
    with opener(path, "rt") as stream:
        return {str(json.loads(line)["properties"]["source_id"]) for line in stream if line.strip()}


def raster_parts(source, entry):
    """Keep small originals; cap large model grids for broad-area analysis without upsampling."""
    if entry.file_size <= 8 * 1024 * 1024:
        yield 0, source.read(entry), {"resampling": "none"}
        return
    import rasterio

    with tempfile.TemporaryDirectory(prefix="fishtactix-globathy-") as temporary:
        path = Path(temporary) / "source.tif"
        with source.open(entry) as src, path.open("wb") as dst:
            shutil.copyfileobj(src, dst, length=1024 * 1024)
        original_sha = sha256_file(path)
        with rasterio.open(path) as raster:
            data, processing = bounded_model(raster)
            yield 0, data, {"original_sha256": original_sha, **processing}


def bounded_model(raster):
    """Area averaging honours nodata and never upsamples a model grid."""
    from affine import Affine
    from rasterio.enums import Resampling
    from rasterio.io import MemoryFile

    factor = max(1.0, raster.width / 2048, raster.height / 2048)
    width, height = max(1, int(raster.width / factor)), max(1, int(raster.height / factor))
    transform = raster.transform * Affine.scale(raster.width / width, raster.height / height)
    pixels = raster.read(1, out_shape=(height, width), masked=True, resampling=Resampling.average)
    profile = {
        "driver": "GTiff",
        "width": width,
        "height": height,
        "count": 1,
        "dtype": raster.dtypes[0],
        "crs": raster.crs,
        "transform": transform,
        "nodata": raster.nodata,
        "compress": "lzw",
    }
    with MemoryFile() as memory:
        with memory.open(**profile) as tile:
            tile.write(pixels.filled(raster.nodata), 1)
        return memory.read(), {
            "resampling": "area_average" if factor > 1 else "none",
            "original_width": raster.width,
            "original_height": raster.height,
            "original_cell_degrees": [raster.transform.a, raster.transform.e],
            "stored_width": width,
            "stored_height": height,
            "stored_cell_degrees": [transform.a, transform.e],
        }


def prepare(archive, outlines, output, exclude_outlines=None):
    if archive.stat().st_size != ARCHIVE_BYTES:
        raise ValueError("GLOBathy archive size mismatch")
    digest = hashlib.md5(usedforsecurity=False)
    with archive.open("rb") as stream:
        for block in iter(lambda: stream.read(8 * 1024 * 1024), b""):
            digest.update(block)
    if digest.hexdigest() != ARCHIVE_MD5:
        raise ValueError("GLOBathy archive checksum mismatch")
    selected = lake_ids(outlines)
    if exclude_outlines is not None:
        selected -= lake_ids(exclude_outlines)
    found = set()
    temporary = output.with_suffix(".partial")
    header = {
        **DATASET,
        "input_sha256": sha256_file(archive),
        "outlines_sha256": sha256_file(outlines),
    }
    if exclude_outlines is not None:
        header["excluded_outlines_sha256"] = sha256_file(exclude_outlines)
    temporary = output.with_suffix(".partial")
    mode = "wt"
    with zipfile.ZipFile(archive) as source, gzip.open(temporary, mode, compresslevel=1) as target:
        if mode == "wt":
            target.write(json.dumps({"dataset": header}) + "\n")
        for entry in source.infolist():
            match = NAME.search(entry.filename)
            if match is None or match[1] not in selected:
                continue
            identifier = match[1]
            if identifier in found:
                raise ValueError(f"Duplicate HydroLAKES raster: {identifier}")
            for part, raster, window in raster_parts(source, entry):
                target.write(
                    json.dumps(
                        {
                            "source_id": identifier,
                            "part": part,
                            "source_path": entry.filename,
                            "processing": window,
                            "sha256": hashlib.sha256(raster).hexdigest(),
                            "geotiff": base64.b64encode(raster).decode("ascii"),
                        }
                    )
                    + "\n"
                )
            found.add(identifier)
            if len(found) % 10000 == 0:
                print(f"GLOBathy: {len(found)} / {len(selected)} lakes", flush=True)
    temporary.replace(output)
    manifest = {
        "dataset": header,
        "selected_waterbodies": len(selected),
        "rasters": len(found),
        "missing_source_ids": sorted(selected - found, key=int),
        "bytes": output.stat().st_size,
        "sha256": sha256_file(output),
    }
    output.with_suffix(".manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(json.dumps({k: v for k, v in manifest.items() if k != "dataset"}), flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("outlines", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--exclude-outlines", type=Path)
    args = parser.parse_args()
    prepare(args.archive, args.outlines, args.output, args.exclude_outlines)


if __name__ == "__main__":
    main()

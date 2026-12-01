"""Model storage retains unknown cells and declares aggregation rather than inventing detail."""

import base64
import gzip
import hashlib
import json
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

import numpy as np
from rasterio.io import MemoryFile
from rasterio.transform import from_origin
from tools.geodata.globathy import bounded_model, prepare


class GlobathyGridTest(unittest.TestCase):
    def transform(self, pixels):
        with MemoryFile() as source:
            with source.open(
                driver="GTiff",
                width=pixels.shape[1],
                height=pixels.shape[0],
                count=1,
                dtype="float32",
                crs="EPSG:4326",
                nodata=-9999,
                transform=from_origin(24, 61, 1 / 3600, 1 / 3600),
            ) as raster:
                raster.write(pixels.astype(np.float32), 1)
                return bounded_model(raster)

    def test_small_grid_is_not_upsampled_and_preserves_nodata_and_zero(self):
        pixels = np.array([[0, 8], [-9999, 2.5]])
        data, metadata = self.transform(pixels)
        with MemoryFile(data) as file, file.open() as raster:
            np.testing.assert_array_equal(raster.read(1), pixels)
            self.assertEqual(raster.nodata, -9999)
        self.assertEqual(metadata["resampling"], "none")

    def test_large_grid_is_averaged_with_true_resolution_and_unknowns(self):
        pixels = np.zeros((2, 4096), dtype=np.float32)
        pixels[:, 1::2] = 4
        pixels[:, 0:2] = -9999
        data, metadata = self.transform(pixels)
        with MemoryFile(data) as file, file.open() as raster:
            values = raster.read(1, masked=True)
            self.assertEqual(raster.width, 2048)
            self.assertEqual(raster.height, 1)
            self.assertTrue(values.mask[0, 0])
            self.assertEqual(float(values[0, 1]), 2)
            self.assertAlmostEqual(raster.transform.a, 2 / 3600)
            self.assertAlmostEqual(raster.transform.e, -2 / 3600)
        self.assertEqual(metadata["resampling"], "area_average")
        self.assertEqual(metadata["original_width"], 4096)


class GlobathySelectionTest(unittest.TestCase):
    def test_regional_append_excludes_existing_lakes_and_preserves_original_bytes(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            archive = root / "models.zip"
            raster = b"original-small-source-member"
            with zipfile.ZipFile(archive, "w") as source:
                for identifier in (1, 2, 3):
                    source.writestr(f"rasters/{identifier}_bathymetry.tif", raster)
            world = root / "world.ndjson"
            existing = root / "eurasia.ndjson"
            world.write_text(
                "".join(json.dumps({"properties": {"source_id": str(i)}}) + "\n" for i in (1, 2, 3))
            )
            existing.write_text(json.dumps({"properties": {"source_id": "1"}}) + "\n")
            output = root / "rest.ndjson.gz"
            checksum = hashlib.md5(archive.read_bytes(), usedforsecurity=False).hexdigest()
            with (
                patch("tools.geodata.globathy.ARCHIVE_BYTES", archive.stat().st_size),
                patch("tools.geodata.globathy.ARCHIVE_MD5", checksum),
            ):
                prepare(archive, world, output, existing)
            with gzip.open(output, "rt") as stream:
                rows = [json.loads(line) for line in stream]
            self.assertEqual([r["source_id"] for r in rows[1:]], ["2", "3"])
            self.assertEqual(base64.b64decode(rows[1]["geotiff"]), raster)
            self.assertIn("excluded_outlines_sha256", rows[0]["dataset"])
            manifest = json.loads(output.with_suffix(".manifest.json").read_text())
            self.assertEqual(manifest["selected_waterbodies"], 2)
            self.assertEqual(manifest["missing_source_ids"], [])

"""Model storage retains unknown cells and declares aggregation rather than inventing detail."""

import unittest

import numpy as np
from rasterio.io import MemoryFile
from rasterio.transform import from_origin
from tools.geodata.globathy import bounded_model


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

import unittest
from unittest.mock import patch

import numpy as np
from rasterio.transform import from_origin
from tools.geodata.grid_relief import extract


class GridReliefTest(unittest.TestCase):
    def setUp(self):
        self.transform = from_origin(500_000, 6_780_000, 10, 10)
        self.crs = "EPSG:32635"

    def bands(self, depths, source=3, error=0.1):
        return np.stack(
            [depths - error, depths + error, np.full_like(depths, 80), np.full_like(depths, source)]
        )

    def test_slope_break_requires_closed_consistent_intervals(self):
        depths = np.tile(np.maximum(np.arange(9, dtype=float) - 4, 0) + 1, (6, 1))
        features = extract(self.bands(depths), self.transform, self.crs)
        self.assertTrue(features)
        self.assertEqual({f["properties"]["kind"] for f in features}, {"slope_break_candidate"})
        self.assertEqual(extract(self.bands(depths, error=1), self.transform, self.crs), [])
        self.assertEqual(
            extract(
                self.bands(depths, source=1),
                self.transform,
                self.crs,
                single_measured_dataset=False,
            ),
            [],
        )
        for source in (0, 5, 6):
            self.assertEqual(
                extract(self.bands(depths, source=source), self.transform, self.crs), []
            )
        gaps = self.bands(depths)
        gaps[1, :, 3] = np.nan
        self.assertEqual(extract(gaps, self.transform, self.crs), [])
        gaps = self.bands(depths)
        gaps[3, :, 3] = 1
        self.assertEqual(extract(gaps, self.transform, self.crs), [])

    def test_full_river_cross_sections_can_connect_but_never_across_missing_water_data(self):
        depths = np.tile([0, 1, 2, 3, 2, 1, 0], (12, 1)).astype(float)
        wet = depths > 0
        bands = self.bands(depths)
        full = extract(bands, self.transform, self.crs, wet=wet)
        self.assertEqual(sum(f["properties"]["kind"] == "channel_axis_candidate" for f in full), 11)
        self.assertTrue(
            all(
                f["geometry"]["type"] == "LineString"
                for f in full
                if f["properties"]["kind"] == "channel_axis_candidate"
            )
        )
        bands[0, 5, 4] = np.nan
        interrupted = extract(bands, self.transform, self.crs, wet=wet)
        self.assertEqual(
            sum(f["properties"]["kind"] == "channel_axis_candidate" for f in interrupted), 9
        )

    def test_cutoff_or_two_branches_do_not_define_a_channel(self):
        depths = np.tile([1, 2, 3, 2, 1, 0, 1], (12, 1)).astype(float)
        features = extract(self.bands(depths), self.transform, self.crs, wet=depths > 0)
        self.assertNotIn("channel_axis_candidate", {f["properties"]["kind"] for f in features})

    def test_block_boundaries_preserve_breaks_and_output_order(self):
        depths = np.tile(np.maximum(np.arange(24, dtype=float) - 9, 0) + 1, (17, 1))
        bands = self.bands(depths)
        expected = extract(bands, self.transform, self.crs)
        self.assertTrue(expected)
        with patch("tools.geodata.grid_relief.BLOCK_SIZE", 9):
            self.assertEqual(extract(bands, self.transform, self.crs), expected)

"""3D-LAKES: curves, occurrence-to-elevation and a map that never invents bed detail."""

import unittest

import numpy as np
from rasterio.transform import from_origin
from tools.geodata.three_d_lakes import (
    DEEPER_THAN,
    DEPTH,
    DEPTH_EXTRAPOLATED,
    DRY_AT_MEDIAN,
    LEVELS,
    NODATA,
    compare,
    depth_map,
    gsw_tile,
    occurrence_area,
    occurrence_elevation,
    parse_curve,
    pixel_area_m2,
)

CURVE = "Area (m2),Elevation (m),Flag\n300,102.0,1\n100,100.0,1\n200,101.0,0\n"


class CurveTest(unittest.TestCase):
    def test_parse_sorts_by_area_and_keeps_flag(self):
        curve = parse_curve(CURVE)
        self.assertEqual(curve["area_m2"].tolist(), [100, 200, 300])
        self.assertEqual(curve["elevation_m"].tolist(), [100.0, 101.0, 102.0])
        self.assertEqual(curve["flag"].tolist(), [1, 0, 1])

    def test_repeated_areas_are_merged(self):
        curve = parse_curve("Elevation (m),Area (m2),Flag\n5,10,0\n5,10,0\n7,20,1\n")
        self.assertEqual(curve["area_m2"].tolist(), [10, 20])
        self.assertEqual(curve["flag"].tolist(), [0, 1])

    def test_l1_without_flag(self):
        curve = parse_curve("Area (m2),Elevation (m)\n10,5\n20,6\n")
        self.assertIsNone(curve["flag"])

    def test_occurrence_area_counts_pixels_at_or_above_level(self):
        occ = np.array([[10, 50], [96, np.nan]])
        areas = occurrence_area(occ, 2.0, levels=[5, 50, 96])
        self.assertEqual(areas.tolist(), [6.0, 4.0, 2.0])

    def test_elevation_interpolates_and_flags_extrapolation(self):
        curve = parse_curve(CURVE)
        elev, extra = occurrence_elevation([150, 300, 400], curve)
        self.assertEqual(elev.round(3).tolist(), [100.5, 102.0, 103.0])
        self.assertEqual(extra.tolist(), [False, False, True])


class MapTest(unittest.TestCase):
    def test_depth_only_in_the_observed_band(self):
        # Elevation falls 0.01 m per occurrence percent: 50 % -> 0 m, 95 % -> 0.45 m depth.
        elevation = 100.0 - 0.01 * (LEVELS - 5)
        extrapolated = LEVELS > 90
        occ = np.array([[20, 50, 70], [95, 99, np.nan]])
        depth, flag, reference, deeper_than = depth_map(occ, elevation, extrapolated)
        self.assertAlmostEqual(reference, 99.55)
        self.assertAlmostEqual(deeper_than, 0.45)
        self.assertEqual(flag[0, 0], DRY_AT_MEDIAN)
        self.assertEqual(depth[0, 0], NODATA)
        self.assertAlmostEqual(float(depth[0, 1]), 0.0, places=5)
        self.assertAlmostEqual(float(depth[0, 2]), 0.2, places=5)
        self.assertEqual(flag[0, 2], DEPTH)
        self.assertEqual(flag[1, 0], DEPTH_EXTRAPOLATED)
        # Permanent water carries no bed information: flagged, never filled.
        self.assertEqual(flag[1, 1], DEEPER_THAN)
        self.assertEqual(depth[1, 1], NODATA)
        self.assertEqual(flag[1, 2], 0)

    def test_compare_points(self):
        depth = np.array([[0.3, NODATA]], dtype=np.float32)
        flag = np.array([[DEPTH, DEEPER_THAN]], dtype=np.uint8)
        transform = from_origin(8.0, 47.0, 0.001, 0.001)
        truth = [
            {"type": "point", "lon": 8.0005, "lat": 46.9995, "depth_m": 0.5},
            {"type": "point", "lon": 8.0015, "lat": 46.9995, "depth_m": 9.0},
            {"type": "point", "lon": 9.0, "lat": 46.0, "depth_m": 1.0},
        ]
        result = compare(depth, flag, transform, truth)
        self.assertEqual((result["with_depth"], result["deeper_than"]), (1, 1))
        self.assertEqual(result["dry_or_outside"], 1)
        self.assertAlmostEqual(result["bias_m"], -0.2)
        self.assertEqual(compare(depth, flag, transform, truth, max_truth_m=0.4)["n"], 0)


class HelpersTest(unittest.TestCase):
    def test_gsw_tile_names(self):
        self.assertTrue(gsw_tile(8.3, 47.2).endswith("occurrence_0E_50Nv1_4_2021.tif"))
        self.assertTrue(gsw_tile(14.5, 52.4).endswith("occurrence_10E_60Nv1_4_2021.tif"))
        self.assertTrue(gsw_tile(-9.6, 53.9).endswith("occurrence_10W_60Nv1_4_2021.tif"))

    def test_pixel_area(self):
        self.assertAlmostEqual(pixel_area_m2(0.0, 0.00025), 27.83 * 27.64, delta=1)


if __name__ == "__main__":
    unittest.main()

"""Nearshore depth fusion: radiometry, masks, sampling, model, metrics, fusion, pipeline."""

import dataclasses
import datetime
import json
import math
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

import numpy as np
from rasterio.transform import from_origin
from rasterio.warp import transform as warp_transform
from rasterio.warp import transform_geom
from shapely.geometry import Point, box, mapping
from tools.geodata import sdb

NAN = math.nan
UTM = "EPSG:32635"


def params(**overrides):
    return sdb.Params(**({"min_calibration_pixels": 10, "folds": 3} | overrides))


def clear_bands(n, **values):
    base = {"blue": 0.04, "green": 0.05, "red": 0.03, "nir": 0.005, "swir16": 0.004}
    return {k: np.full(n, values.get(k, v), dtype=np.float32) for k, v in base.items()}


def hinge_data(limit=4.0, n=600, noise=0.0, seed=1):
    rng = np.random.default_rng(seed)
    depth = rng.uniform(0.0, 10.0, n)
    psdb = 0.9 + 0.02 * np.minimum(depth, limit) + rng.normal(0, noise, n)
    return depth, psdb


class RadiometryTest(unittest.TestCase):
    def test_reflectance_applies_scale_offset_and_no_data(self):
        out = sdb.reflectance(np.array([0, 1000, 2000], dtype=np.uint16), 1e-4, -0.1)
        self.assertTrue(math.isnan(out[0]))
        np.testing.assert_allclose(out[1:], [0.0, 0.1], atol=1e-6)

    def test_asset_scaling_handles_the_boa_offset_once(self):
        fields = {"raster:bands": [{"scale": 0.0001, "offset": -0.1}]}
        applied = {"earthsearch:boa_offset_applied": True, "s2:processing_baseline": "05.10"}
        self.assertEqual(sdb.asset_scaling(fields, applied), (0.0001, 0.0))
        self.assertEqual(sdb.asset_scaling(fields, {}), (0.0001, -0.1))
        self.assertEqual(sdb.asset_scaling({}, {"s2:processing_baseline": "05.10"}), (1e-4, -0.1))
        self.assertEqual(sdb.asset_scaling(None, {"s2:processing_baseline": "03.01"}), (1e-4, 0.0))
        self.assertEqual(sdb.asset_scaling({}, None), (1e-4, 0.0))

    def test_stumpf_ratio_matches_the_formula_and_rejects_dark_pixels(self):
        a = np.array([0.04, 0.0005, 0.02])
        b = np.array([0.05, 0.05, 0.001])
        out = sdb.stumpf_ratio(a, b, 1000)
        self.assertAlmostEqual(out[0], math.log(40) / math.log(50), places=12)
        self.assertTrue(math.isnan(out[1]))  # ln(0.5) < 0
        self.assertTrue(math.isnan(out[2]))  # ln(1) = 0

    def test_water_mask_drops_clouds_land_and_glint(self):
        bands = clear_bands(5)
        bands["nir"][1] = 0.3  # vegetation: NDWI < 0
        bands["swir16"][2] = 0.06  # glint / mixed land
        bands["blue"][4] = NAN
        scl = np.array([6, 6, 6, 9, 6])  # index 3: high-probability cloud
        mask = sdb.water_mask(bands, scl, sdb.Params())
        self.assertEqual(mask.tolist(), [True, False, False, False, False])

    def test_scene_ratios_are_nan_outside_the_mask(self):
        bands = clear_bands(2)
        out = sdb.scene_ratios(bands, np.array([True, False]), 1000)
        self.assertEqual(set(out), set(sdb.RATIOS))
        self.assertTrue(np.isfinite(out["bg"][0]) and math.isnan(out["gr"][1]))

    def test_composite_takes_the_median_and_needs_enough_scenes(self):
        stack = np.array([[1.0, 1.0, NAN], [2.0, NAN, NAN], [9.0, NAN, 4.0]])
        median, count = sdb.composite(stack, min_scenes=2)
        self.assertEqual(count.tolist(), [3, 1, 1])
        self.assertEqual(median[0], 2.0)
        self.assertTrue(np.isnan(median[1:]).all())
        empty, zero = sdb.composite(np.zeros((0, 2)), 1)
        self.assertTrue(np.isnan(empty).all() and zero.tolist() == [0, 0])


class GridTest(unittest.TestCase):
    def test_grid_is_snapped_to_pixels_with_a_margin(self):
        transform, shape = sdb.grid_for_bounds((1003.0, 2004.0, 1096.0, 2091.0), 10, margin_px=2)
        self.assertEqual((transform.c, transform.f), (980.0, 2120.0))
        self.assertEqual(shape, (14, 14))

    def test_strip_is_the_band_near_every_shore_without_mixed_pixels(self):
        lake = box(0, 0, 1000, 1000).difference(Point(500, 500).buffer(60))  # with an island
        transform = from_origin(-50, 1050, 10, 10)
        lake_mask, usable, strip = sdb.strip_masks(lake, transform, (110, 110), 150, 10)

        def at(mask, x, y):
            return bool(mask[int((1050 - y) // 10), int((x + 50) // 10)])

        self.assertTrue(at(lake_mask, 5, 500) and not at(usable, 5, 500))  # mixed shore pixel
        self.assertTrue(at(strip, 25, 500) and at(strip, 145, 500))
        self.assertFalse(at(strip, 165, 500) or at(strip, 300, 300))
        self.assertTrue(at(strip, 500, 600))  # 40 m from the island
        self.assertFalse(at(lake_mask, 500, 500))
        self.assertFalse((strip & ~usable).any() or (usable & ~lake_mask).any())

    def test_points_are_averaged_per_pixel(self):
        transform = from_origin(0, 30, 10, 10)
        grid, counts = sdb.points_to_grid(
            [1, 9, 15, 100, 25], [29, 21, 15, 5, 5], [1.0, 3.0, 5.0, 7.0, NAN], transform, (3, 3)
        )
        self.assertEqual(grid[0, 0], 2.0)
        self.assertEqual(grid[1, 1], 5.0)
        self.assertEqual(int(counts.sum()), 3)  # one outside the grid, one without depth
        self.assertTrue(math.isnan(grid[2, 2]))

    def test_zones_give_ranges_and_keep_open_ended_classes(self):
        transform = from_origin(0, 20, 10, 10)
        zones = [(box(0, 10, 20, 20), 0.0, 1.0), (box(0, 0, 10, 10), 10.0, None)]
        lo, hi = sdb.zones_to_grid(zones, transform, (2, 2))
        self.assertEqual((lo[0, 0], hi[0, 0]), (0.0, 1.0))
        self.assertEqual((lo[1, 0], hi[1, 0]), (10.0, math.inf))
        self.assertTrue(math.isnan(lo[1, 1]))

    def test_calibration_target_prefers_points_and_skips_open_zones(self):
        target = sdb.calibration_target(
            np.array([2.5, NAN, NAN, NAN]),
            np.array([0.0, 1.0, 10.0, NAN]),
            np.array([1.0, 2.0, math.inf, NAN]),
        )
        self.assertEqual(target[:2].tolist(), [2.5, 1.5])
        self.assertTrue(np.isnan(target[2:]).all())

    def test_blocked_folds_keep_blocks_together_and_use_every_fold(self):
        rows, cols = np.divmod(np.arange(100 * 100), 100)
        folds, n_blocks = sdb.block_folds(rows, cols, 10, 200, 5, seed=3)
        self.assertEqual(n_blocks, 25)
        self.assertEqual(set(folds.tolist()), set(range(5)))
        block = (rows // 20) * 10 + cols // 20
        for b in np.unique(block):
            self.assertEqual(len(set(folds[block == b].tolist())), 1)


class ModelTest(unittest.TestCase):
    def test_extinction_depth_finds_the_plateau(self):
        depth, psdb = hinge_data(limit=4.0, noise=0.002)
        limit = sdb.extinction_depth(depth, psdb, step=0.25, min_pixels=30)
        self.assertTrue(limit.reached)
        self.assertLessEqual(abs(limit.depth_m - 4.0), 0.5)
        self.assertAlmostEqual(limit.b, 0.02, delta=0.002)
        self.assertAlmostEqual(limit.a, 0.9, delta=0.005)
        # Plateau residuals: robust sigma of N(0, 0.002) noise.
        self.assertAlmostEqual(limit.noise, 0.002, delta=0.0005)

    def test_robust_sigma_ignores_outliers(self):
        values = np.r_[np.random.default_rng(0).normal(0, 1.0, 2000), [1e6] * 20]
        self.assertAlmostEqual(sdb.robust_sigma(values), 1.0, delta=0.1)
        self.assertTrue(math.isnan(sdb.robust_sigma([])))

    def test_saturation_level_sits_below_a_plateau_and_above_an_unbroken_line(self):
        reached = sdb.Extinction(4.0, True, a=0.9, b=0.02, noise=0.002)
        self.assertAlmostEqual(sdb.saturation_level(reached, 1.5), 0.98 - 0.003)
        unbroken = sdb.Extinction(4.0, False, a=0.9, b=0.02, noise=0.002)
        self.assertAlmostEqual(sdb.saturation_level(unbroken, 1.5), 0.98 + 0.003)

    def test_extinction_depth_without_a_break_is_the_deepest_calibration(self):
        depth, psdb = hinge_data(limit=100.0, noise=0.002)
        limit = sdb.extinction_depth(depth, psdb, step=0.25, min_pixels=30)
        self.assertFalse(limit.reached)
        self.assertEqual(limit.depth_m, depth.max())

    def test_fit_recovers_the_linear_relation_below_the_limit(self):
        depth, psdb = hinge_data(limit=4.0, noise=0.0005)
        model, reason = sdb.fit_model(psdb, depth, params())
        self.assertIsNone(reason)
        self.assertAlmostEqual(model.m1, 50.0, delta=3.0)  # depth = (psdb - 0.9) / 0.02
        self.assertAlmostEqual(model.m0, 45.0, delta=3.0)
        self.assertGreater(model.r, 0.95)
        self.assertAlmostEqual(model.b, 0.02, delta=0.001)
        self.assertLess(model.saturation_psdb, model.a + model.b * model.limit_m)

    def test_inverse_fit_does_not_shrink_estimates_like_the_regression(self):
        # A weak signal: regression pulls estimates towards the mean depth, inversion not.
        depth, psdb = hinge_data(limit=100.0, n=3000, noise=0.03, seed=4)
        model, _ = sdb.fit_model(psdb, depth, params())
        shallow = depth < 1.0
        reg, _ = sdb.predict(model, psdb, "regression")
        inv, _ = sdb.predict(model, psdb, "inverse")
        self.assertGreater(np.nanmean(reg[shallow]), np.nanmean(inv[shallow]))
        with self.assertRaises(ValueError):
            sdb.predict(model, psdb, "other")

    def test_no_fit_without_enough_pixels_or_signal(self):
        depth, psdb = hinge_data(n=8)
        self.assertEqual(
            sdb.fit_model(psdb, depth, params()), (None, "insufficient_calibration_pixels")
        )
        rng = np.random.default_rng(0)
        noise = rng.normal(1.0, 0.01, 400)
        self.assertEqual(
            sdb.fit_model(noise, rng.uniform(0, 5, 400), params()), (None, "no_depth_signal")
        )
        # Inverse physics (ratio falling with depth) is not a usable signal either.
        depth, psdb = hinge_data(noise=0.0005)
        self.assertEqual(sdb.fit_model(-psdb, depth, params())[1], "no_depth_signal")

    def test_predict_flags_saturation_and_beyond_the_limit_for_both_fits(self):
        model = sdb.Model(
            m1=10.0, m0=10.0, a=1.0, b=0.1, limit_m=3.0, limit_reached=True,
            saturation_psdb=1.28, noise=0.01, r=0.9, n_pixels=50,
        )  # fmt: skip
        psdb = np.array([1.2, 1.29, 1.35, 0.5, NAN, 1.25])
        value, deeper = sdb.predict(model, psdb, "regression")
        self.assertAlmostEqual(value[0], 2.0)
        self.assertEqual(deeper.tolist(), [False, True, True, False, False, False])
        self.assertEqual(value[3], 0.0)  # clipped
        self.assertTrue(math.isnan(value[4]))
        self.assertAlmostEqual(value[5], 2.5)
        value, deeper = sdb.predict(model, psdb, "inverse")
        self.assertAlmostEqual(value[0], 2.0)
        self.assertAlmostEqual(value[5], 2.5)
        self.assertEqual(deeper.tolist(), [False, True, True, False, False, False])
        # The regression alone may exceed the limit before saturation: still flagged.
        steep = dataclasses.replace(model, m1=20.0, m0=21.0)
        value, deeper = sdb.predict(steep, np.array([1.25]), "regression")
        self.assertTrue(deeper[0] and math.isnan(value[0]))


class MetricsTest(unittest.TestCase):
    def test_point_metrics(self):
        out = sdb.point_metrics(np.array([1.0, 2.0, 3.0, NAN]), np.array([1.5, 2.0, 2.0, 1.0]))
        self.assertEqual(out["n"], 3)
        self.assertAlmostEqual(out["mae_m"], 0.5)
        self.assertAlmostEqual(out["bias_m"], -0.1667, places=4)
        self.assertAlmostEqual(out["rmse_m"], math.sqrt(1.25 / 3), places=4)
        self.assertAlmostEqual(out["r2"], 1 - 1.25 / 2, places=4)
        self.assertIsNone(sdb.point_metrics(np.array([NAN]), np.array([1.0]))["mae_m"])

    def test_range_metrics(self):
        lo = np.array([0.0, 1.0, 3.0, 10.0])
        hi = np.array([1.0, 2.0, 6.0, math.inf])
        out = sdb.range_metrics(lo, hi, np.array([0.5, 2.5, 2.0, 12.0]))
        self.assertEqual(out["inside_share"], 0.5)
        self.assertEqual(out["mean_distance_m"], 0.375)

    def test_deeper_flags_are_judged_against_the_truth(self):
        out = sdb.deeper_consistent(
            np.array([5.0, 2.0, NAN, NAN, NAN]),
            np.array([NAN, NAN, 1.0, 3.0, 6.0]),
            np.array([NAN, NAN, 2.0, 6.0, math.inf]),
            np.full(5, 4.0),
        )
        self.assertEqual(out.tolist(), [True, False, False, True, True])

    def test_evaluate_splits_points_zones_and_depth_classes(self):
        truth = {
            "point_depth": np.array([0.5, 4.0, 12.0, NAN, NAN]),
            "zone_lo": np.array([NAN, NAN, NAN, 1.0, 2.0]),
            "zone_hi": np.array([NAN, NAN, NAN, 2.0, 3.0]),
        }
        value = np.array([0.7, 3.0, NAN, 1.5, NAN])
        deeper = np.array([False, False, True, False, False])
        out = sdb.evaluate(truth, value, deeper, np.full(5, 6.0), np.ones(5, dtype=bool))
        self.assertEqual(out["truth_pixels"], 5)
        self.assertEqual(out["no_estimate"], 1)
        self.assertEqual(out["points"]["n"], 2)
        self.assertEqual(out["points"]["deeper_flags"], {"n": 1, "consistent_share": 1.0})
        self.assertEqual(set(out["points"]["by_class"]), {"0-1", "3-5", ">10"})
        self.assertEqual(out["zones"]["inside_share"], 1.0)
        self.assertEqual(set(out["zones"]["by_class"]), {"1-2", "2-3"})
        self.assertIn("limit_flag", out)
        self.assertEqual(set(out["drop_off"]), {"2m", "3m"})

    def test_limit_flag_precision_and_recall(self):
        truth = {
            "point_depth": np.array([5.0, 6.0, 2.0, 7.0, 1.0, NAN, NAN]),
            "zone_lo": np.array([NAN, NAN, NAN, NAN, NAN, 3.0, 6.0]),
            "zone_hi": np.array([NAN, NAN, NAN, NAN, NAN, 6.0, math.inf]),
        }
        deeper = np.array([True, True, True, False, False, True, True])
        has_output = np.ones(7, dtype=bool)
        out = sdb.limit_flag_metrics(truth, deeper, has_output, np.full(7, 4.0), has_output)
        self.assertEqual((out["tp"], out["fp"], out["fn"], out["tn"]), (3, 1, 1, 1))
        self.assertEqual(out["ambiguous"], 1)  # zone 3-6 straddles 4 m
        self.assertEqual(out["precision"], 0.75)
        self.assertEqual(out["base_rate"], 0.6667)
        self.assertEqual(out["recall"], 0.75)

    def test_drop_off_counts_hits_and_shallow_false_alarms(self):
        truth = {
            "point_depth": np.array([3.5, 4.0, 2.5, 0.5, 0.8, NAN, NAN, 5.0]),
            "zone_lo": np.array([NAN, NAN, NAN, NAN, NAN, 0.0, 3.0, NAN]),
            "zone_hi": np.array([NAN, NAN, NAN, NAN, NAN, 1.5, 6.0, NAN]),
        }
        value = np.array([3.2, NAN, 1.0, 0.4, 2.5, 0.3, 2.0, NAN])
        deeper = np.array([False, True, False, False, False, False, False, False])
        out = sdb.drop_off_metrics(truth, value, deeper, np.ones(8, dtype=bool))
        three = out["3m"]
        self.assertEqual(three["deep_n"], 3)  # 3.5, 4.0 and zone 3-6; 5.0 has no output
        self.assertAlmostEqual(three["hit_share"], 0.6667, places=4)
        self.assertEqual(three["hit_by_flag"], 1)
        self.assertEqual(three["shallow_n"], 3)  # 0.5, 0.8 and zone 0-1.5 (midpoint 0.75)
        self.assertEqual(three["false_alarm_share"], 0.0)
        two = out["2m"]
        self.assertEqual(two["deep_n"], 4)
        self.assertEqual(two["hit_share"], 0.75)
        self.assertAlmostEqual(two["false_alarm_share"], 0.3333, places=4)

    def test_coverage_shares_of_the_strip(self):
        strip = np.array([True, True, True, True, False])
        out = sdb.coverage(
            np.array([1.0, NAN, NAN, 2.0, 3.0]),
            np.array([False, True, False, False, False]),
            strip,
            np.array([3, 4, 0, 2, 9]),
        )
        self.assertEqual(out["estimate_share"], 0.5)
        self.assertEqual(out["deeper_share"], 0.25)
        self.assertEqual(out["no_estimate_share"], 0.25)
        self.assertEqual(out["scenes_per_pixel"], {"min": 2, "median": 3.0, "max": 4})

    def test_attribution_lists_the_years(self):
        self.assertEqual(
            sdb.attribution(["2024", "2023", "2024"]),
            "Contains modified Copernicus Sentinel data 2023, 2024",
        )
        self.assertIsNone(sdb.attribution([]))


def synthetic_samples(limit=4.0, size=60, seed=0):
    """A lake of size x size pixels whose depth grows to the east; pSDB follows to `limit`."""
    rng = np.random.default_rng(seed)
    rows, cols = np.divmod(np.arange(size * size), size)
    depth = cols / size * 8.0
    psdb = (0.9 + 0.02 * np.minimum(depth, limit) + rng.normal(0, 0.001, len(depth))).astype(
        np.float32
    )
    strip = (cols < 15) | (rows < 15) | (rows >= size - 15)
    return sdb.Samples(
        rows=rows,
        cols=cols,
        in_strip=strip,
        point_depth=depth.astype(np.float32),
        zone_lo=np.full(len(depth), NAN, dtype=np.float32),
        zone_hi=np.full(len(depth), NAN, dtype=np.float32),
        psdb={"all/bg": psdb},
        scenes={"all/bg": np.full(len(depth), 3, dtype=np.int16)},
    )


class EvaluationTest(unittest.TestCase):
    def test_blocked_cv_scores_held_out_blocks(self):
        out = sdb.blocked_cv(synthetic_samples(), "all/bg", params(folds=5))
        self.assertEqual(out["status"], "ok")
        self.assertEqual(out["folds_with_model"], 5)
        self.assertEqual(set(out["fits"]), set(sdb.FITS))
        for fit in sdb.FITS:
            shallow = out["fits"][fit]["strip"]["points"]["by_class"]["0-1"]
            self.assertLess(shallow["mae_m"], 0.3)
            lake = out["fits"][fit]["lake"]
            deep = lake["points"]["by_class"]["5-10"]
            self.assertGreater(deep["deeper_flags"]["n"], 0)
            self.assertEqual(deep["deeper_flags"]["consistent_share"], 1.0)
            self.assertGreater(lake["limit_flag"]["precision"], 0.95)
            self.assertGreater(lake["limit_flag"]["recall"], 0.8)  # ~84% for k = 1
            self.assertGreater(lake["drop_off"]["3m"]["hit_share"], 0.9)
            self.assertEqual(lake["drop_off"]["3m"]["false_alarm_share"], 0.0)

    def test_blocked_cv_needs_enough_blocks(self):
        out = sdb.blocked_cv(synthetic_samples(size=10), "all/bg", params(folds=5))
        self.assertEqual(out["status"], "insufficient_blocks")

    def test_leave_one_lake_out_calibrates_only_on_other_lakes(self):
        lakes = [("a", synthetic_samples(seed=1)), ("b", synthetic_samples(seed=2))]
        out = sdb.leave_one_lake_out(lakes, "all/bg", params())
        self.assertEqual(out["status"], "ok")
        self.assertEqual(set(out["lakes"]), {"a", "b"})
        for fit in sdb.FITS:
            pooled = out["pooled"][fit]["strip"]
            self.assertLess(pooled["points"]["by_class"]["0-1"]["mae_m"], 0.3)
            self.assertIsNotNone(pooled["limit_flag"]["recall"])
        self.assertEqual(set(out["lakes"]["a"]["coverage"]), set(sdb.FITS))
        self.assertEqual(
            sdb.leave_one_lake_out(lakes[:1], "all/bg", params())["status"], "needs_two_lakes"
        )

    def test_samples_round_trip(self):
        samples = synthetic_samples(size=12)
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "lake.npz"
            samples.save(path)
            back = sdb.Samples.load(path)
        np.testing.assert_array_equal(back.psdb["all/bg"], samples.psdb["all/bg"])
        np.testing.assert_array_equal(back.in_strip, samples.in_strip)
        self.assertEqual(set(back.scenes), {"all/bg"})
        self.assertTrue(np.isnan(back.ice_depth).all() and back.ice_count.sum() == 0)


def anchored_lake(offset=0.0, seed=0, size=60):
    """Synthetic lake with geometry for anchors: shore on the west, deep water to the east."""
    samples = synthetic_samples(seed=seed, size=size)
    samples.psdb["all/bg"] = (samples.psdb["all/bg"] + offset).astype(np.float32)
    samples.shore_dist_px = (samples.cols + 1).astype(np.float32)
    samples.deep_anchor = samples.cols >= 50  # > 6.6 m: beyond the 4 m optical limit
    return samples


class NoLocalDepthsTest(unittest.TestCase):
    def test_anchors_come_from_geometry_and_psdb_only(self):
        samples = anchored_lake()
        samples.point_depth[:] = NAN  # no depths at all: anchors still exist
        anchors = sdb.lake_anchors(samples, samples.psdb["all/bg"], params())
        self.assertAlmostEqual(anchors.shore, 0.9 + 0.02 * (1 / 60 * 8), delta=0.002)
        self.assertAlmostEqual(anchors.deep, 0.98, delta=0.002)
        self.assertTrue(anchors.usable(params()))
        self.assertAlmostEqual(sdb.normalized_psdb(np.array([anchors.deep]), anchors)[0], 1.0)
        flat = sdb.Anchors(1.0, 1.0001, 0.01, 100, 100)
        self.assertFalse(flat.usable(params()))  # no contrast beyond the deep pixels' noise
        few = sdb.Anchors(0.9, 1.0, 0.001, 5, 100)
        self.assertFalse(few.usable(params()))

    def test_anchored_model_moves_offset_and_limit_but_keeps_the_slopes(self):
        regional = sdb.Model(50.0, 45.0, 0.9, 0.02, 4.0, True, 0.978, 0.001, 0.9, 500)
        anchors = sdb.Anchors(shore=0.95, deep=1.03, deep_sigma=0.002, n_shore=50, n_deep=50)
        model = sdb.anchored_model(regional, anchors, 0.2, params())
        self.assertEqual((model.b, model.m1), (0.02, 50.0))
        inverse, _ = sdb.predict(model, np.array([0.95]), "inverse")
        regression, _ = sdb.predict(model, np.array([0.95]), "regression")
        self.assertAlmostEqual(inverse[0], 0.2)
        self.assertAlmostEqual(regression[0], 0.2)
        self.assertAlmostEqual(model.limit_m, 0.2 + 0.08 / 0.02)
        _, deeper = sdb.predict(model, np.array([1.029]), "inverse")
        self.assertTrue(deeper[0])  # within k sigma of the plateau

    def test_variants_correct_a_lake_whose_water_colour_is_offset(self):
        lakes = [
            ("a", anchored_lake(0.0, seed=1)),
            ("b", anchored_lake(0.05, seed=2)),  # same bottom, different water colour
        ]
        out = sdb.lolo_variants(lakes, "all/bg", params())
        self.assertEqual(set(out), {"raw", "normalized", "anchored"})

        def shallow_bias(variant):
            fit = out[variant]["lakes"]["b"]["fits"]["inverse"]["strip"]["within_limit"]
            return fit["points"]["by_class"]["0-1"]["bias_m"]

        self.assertGreater(shallow_bias("raw"), 2.0)  # 0.05 offset / 0.02 per m
        self.assertLess(abs(shallow_bias("normalized")), 0.3)
        self.assertLess(abs(shallow_bias("anchored")), 0.3)
        self.assertIn("anchors", out["anchored"]["lakes"]["b"])
        self.assertEqual(
            sdb.lolo_variants(lakes[:1], "all/bg", params())["status"], "needs_two_lakes"
        )

    def test_missed_deep_numbers_are_a_separate_error(self):
        truth = {
            "point_depth": np.array([1.0, 2.0, 10.0, 12.0]),
            "zone_lo": np.full(4, NAN),
            "zone_hi": np.full(4, NAN),
        }
        value = np.array([1.2, 2.4, 3.0, NAN])
        deeper = np.array([False, False, False, True])
        out = sdb.evaluate(truth, value, deeper, np.full(4, 4.0), np.ones(4, dtype=bool))
        self.assertEqual(out["beyond_limit_numeric"], {"n": 1, "share_of_beyond_limit": 0.5})
        within = out["within_limit"]["points"]
        self.assertEqual(within["n"], 2)
        self.assertAlmostEqual(within["mae_m"], 0.3)
        self.assertEqual(set(within["by_class"]), {"1-2", "2-3"})
        self.assertGreater(out["points"]["mae_m"], within["mae_m"])


class ReadSceneTest(unittest.TestCase):
    def test_tiles_fill_gaps_and_bands_are_scaled(self):
        import rasterio

        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            transform = from_origin(500_000, 6_876_000, 10, 10)

            def item(name, scl_value, dn, covered):
                assets = {}
                for key in (*sdb.BANDS, "scl"):
                    path = tmp / f"{name}-{key}.tif"
                    data = np.zeros((20, 20), dtype=np.uint16 if key != "scl" else np.uint8)
                    data[:, covered] = scl_value if key == "scl" else dn
                    profile = {
                        "driver": "GTiff", "width": 20, "height": 20, "count": 1,
                        "dtype": data.dtype.name, "crs": UTM, "transform": transform, "nodata": 0,
                    }  # fmt: skip
                    with rasterio.open(path, "w", **profile) as dst:
                        dst.write(data, 1)
                    fields = {"raster:bands": [{"scale": 0.0001, "offset": 0.0}]}
                    assets[key] = SimpleNamespace(href=str(path), extra_fields=fields)
                return SimpleNamespace(id=name, assets=assets, properties={})

            west = item("west", 6, 400, slice(0, 12))
            east = item("east", 4, 900, slice(8, 20))
            scene = sdb.Scene("2024-05-01", "spring", [west, east], 1.0)
            with rasterio.Env(**sdb.GDAL_ENV):
                bands, scl = sdb.read_scene(scene, UTM, transform, (20, 20))
        self.assertEqual(scl[0, 0], 6)
        self.assertEqual(scl[0, 10], 6)  # the first tile keeps the overlap
        self.assertEqual(scl[0, 19], 4)
        self.assertAlmostEqual(float(bands["blue"][0, 0]), 0.04, places=6)
        self.assertAlmostEqual(float(bands["green"][0, 19]), 0.09, places=6)


class ReadRetryTest(unittest.TestCase):
    def test_transient_read_errors_are_retried_then_raised(self):
        from unittest import mock

        from rasterio.errors import RasterioIOError

        calls = []

        def flaky(*args):
            calls.append(1)
            if len(calls) < 3:
                raise RasterioIOError("CURL error: Could not resolve host")
            return "data"

        with (
            mock.patch.object(sdb, "_read_warped_once", flaky),
            mock.patch.object(sdb.time, "sleep"),
        ):
            self.assertEqual(sdb._read_warped("u", UTM, None, (1, 1), None), "data")
            self.assertEqual(len(calls), 3)
            calls.clear()
            with self.assertRaises(RasterioIOError):
                sdb._read_warped("u", UTM, None, (1, 1), None, retries=(0.0,))
            self.assertEqual(len(calls), 2)


class InputTest(unittest.TestCase):
    def test_season_parsing(self):
        self.assertEqual(
            sdb.parse_season("spring:05-01:06-30").window(2024), "2024-05-01/2024-06-30"
        )
        for bad in ("spring:5-1:6-30", "all:05-01:06-30", "x:10-01:03-01"):
            with self.assertRaises(ValueError):
                sdb.parse_season(bad)

    def test_parameters_round_trip(self):
        p = sdb.Params(seasons=(sdb.Season("late", "08-01", "08-31"),))
        self.assertEqual(sdb.Params.from_dict(json.loads(json.dumps(p.to_dict()))), p)

    def test_ground_truth_parsing_and_validation(self):
        lines = [
            {"lake_id": "fi:1", "name": None, "country": "FI", "source": "s", "licence": "l",
             "survey_date": None, "vertical_reference": None,
             "geometry": mapping(box(25, 62, 25.01, 62.01))},
            {"type": "point", "lon": 25.005, "lat": 62.005, "depth_m": 2.5},
            {"type": "zone", "geometry": mapping(box(25, 62, 25.01, 62.01)),
             "depth_min_m": 10, "depth_max_m": None},
        ]  # fmt: skip
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "gt.ndjson"
            path.write_text("\n".join(json.dumps(x) for x in lines))
            gt = sdb.read_ground_truth(path)
            self.assertEqual(gt.depth.tolist(), [2.5])
            self.assertEqual(gt.zones[0][1:], (10.0, None))
            path.write_text(json.dumps(lines[0]) + "\n" + json.dumps(lines[1] | {"depth_m": -1}))
            with self.assertRaises(ValueError):
                sdb.read_ground_truth(path)

    def test_scene_selection_merges_tiles_and_keeps_latest_processing(self):
        cog = {
            k: SimpleNamespace(href=f"https://example.test/{k}.tif") for k in (*sdb.BANDS, "scl")
        }

        def item(id_, day, tile, baseline, cloud, assets=cog):
            return SimpleNamespace(
                id=id_,
                assets=assets,
                datetime=datetime.datetime(2024, 5, day, 10),
                properties={
                    "grid:code": tile,
                    "s2:processing_baseline": baseline,
                    "eo:cloud_cover": cloud,
                    "proj:code": "EPSG:32635",
                },
            )

        items = [
            item("a", 3, "T1", "05.00", 10),
            item("a2", 3, "T1", "05.10", 10),
            item("b", 3, "T2", "05.10", 20),
            item("c", 9, "T1", "05.10", 5),
            item("d", 12, "T1", "05.10", 25),
            item("jp2", 1, "T1", "05.10", 0, cog | {"scl": SimpleNamespace(href="s3://b/SCL.jp2")}),
        ]
        scenes = sdb.select_scenes(items, "spring", 2)
        self.assertEqual([s.date for s in scenes], ["2024-05-09", "2024-05-03"])
        self.assertEqual(sorted(scenes[1].ids), ["a2", "b"])
        self.assertEqual(scenes[1].epsg, 32635)


def src(code, value, deeper=None, limit=NAN, sigma=NAN, blendable=True):
    value = np.asarray(value, dtype=float)
    n = len(value)
    deeper = np.zeros(n, bool) if deeper is None else np.asarray(deeper, dtype=bool)
    return sdb.Source(
        code,
        value,
        deeper,
        np.full(n, limit, dtype=float),
        np.broadcast_to(np.asarray(sigma, dtype=float), (n,)).copy(),
        blendable,
    )


class RiverTest(unittest.TestCase):
    def test_width_of_straight_and_diagonal_channels(self):
        for width_px in (1, 2, 3, 5):
            water = np.zeros((40, 60), dtype=bool)
            water[10 : 10 + width_px, :] = True
            width = sdb.local_width_m(water, 10.0, 9)
            centre = np.nanmedian(width[water])
            self.assertLessEqual(abs(centre - width_px * 10), 5.0, width_px)
        rows, cols = np.indices((60, 60))
        diagonal = np.abs(rows - cols) <= 2  # about 3.5 pixels across
        width = sdb.local_width_m(diagonal, 10.0, 9)
        self.assertLess(abs(np.nanmedian(width[diagonal][100:-100]) - 35), 12)
        lake = np.zeros((60, 60), dtype=bool)
        lake[5:55, 5:55] = True
        self.assertGreaterEqual(np.nanmin(sdb.local_width_m(lake, 10.0, 9)[lake]), 150)
        self.assertTrue(np.isnan(sdb.local_width_m(lake, 10.0, 9)[0, 0]))

    def test_shore_distance_counts_from_the_edge(self):
        water = np.zeros((7, 7), dtype=bool)
        water[1:6, 1:6] = True
        distance = sdb.shore_distance_px(water, 5)
        self.assertEqual(distance[1, 3], 1.0)
        self.assertEqual(distance[3, 3], 3.0)
        self.assertEqual(distance[0, 0], 0.0)

    def test_coverage_by_width_class(self):
        out = sdb.coverage_by_width(
            np.array([1.0, NAN, 2.0, NAN]),
            np.array([False, False, False, True]),
            np.array([True, True, True, True]),
            np.array([15.0, 15.0, 45.0, 400.0]),
        )
        self.assertEqual(
            out["0-20m"], {"strip_pixels": 2, "estimate_share": 0.5, "deeper_share": 0.0}
        )
        self.assertEqual(out[">=150m"]["deeper_share"], 1.0)
        self.assertNotIn("20-30m", out)

    def test_tiles_cover_the_grid_once(self):
        tiles = sdb.grid_tiles((25, 12), 10)
        covered = np.zeros((25, 12), dtype=int)
        for r, c, h, w in tiles:
            covered[r : r + h, c : c + w] += 1
        self.assertTrue((covered == 1).all())
        self.assertEqual(len(tiles), 6)

    def test_shore_buffer_only_removes_sentinel2_from_mixed_pixels(self):
        samples = synthetic_samples(size=12)
        samples.shore_clear_px = np.where(samples.cols == 0, 0.0, np.inf).astype(np.float32)
        samples.ice_depth = np.full(len(samples.rows), 1.0, dtype=np.float32)
        out = samples.buffered(1.0)
        self.assertTrue(np.isnan(out.psdb["all/bg"][samples.cols == 0]).all())
        self.assertTrue(np.isfinite(out.psdb["all/bg"][samples.cols > 0]).all())
        self.assertTrue((out.ice_depth == 1.0).all())
        self.assertTrue(np.isfinite(samples.buffered(0.0).psdb["all/bg"]).all())


class FusionTest(unittest.TestCase):
    def test_points_are_gridded_robustly_with_spread_and_own_sigma(self):
        transform = from_origin(0, 20, 10, 10)
        median, spread, count, rms = sdb.points_robust_to_grid(
            [1, 2, 3, 4, 15],
            [19, 19, 19, 19, 5],
            [2.0, 2.2, 2.1, 9.0, 4.0],
            transform,
            (2, 2),
            [0.3, 0.4, NAN, NAN, NAN],
        )
        self.assertAlmostEqual(median[0, 0], 2.15)  # the 9 m outlier does not drag it
        self.assertEqual(count[0, 0], 4)
        self.assertTrue(math.isfinite(spread[0, 0]))
        self.assertAlmostEqual(rms[0, 0], math.sqrt((0.09 + 0.16) / 2))
        self.assertEqual((median[1, 1], count[1, 1]), (4.0, 1))
        self.assertTrue(math.isnan(spread[1, 1]) and math.isnan(rms[1, 1]))

    def test_cell_sigma_uses_spread_a_lake_floor_and_point_sigma(self):
        out = sdb.icesat2_cell_sigma(
            np.array([0.4, 0.0, NAN, NAN]),
            np.array([4, 4, 1, 1]),
            np.array([NAN, NAN, NAN, 1.0]),
        )
        self.assertAlmostEqual(out[0], 1.2533 * 0.4 / 2, places=4)
        self.assertAlmostEqual(out[1], 1.2533 * 0.2 / 2, places=4)  # floor: lake median spread
        self.assertAlmostEqual(out[2], 1.2533 * 0.2, places=4)  # single point
        self.assertAlmostEqual(out[3], 1.0, places=4)
        nothing = sdb.icesat2_cell_sigma(np.array([NAN]), np.array([1]), np.array([NAN]))
        self.assertTrue(math.isnan(nothing[0]))

    def test_sigma_by_class_of_the_prediction_with_overall_fallback(self):
        rng = np.random.default_rng(0)
        pred = np.r_[np.full(500, 0.5), np.full(500, 4.0), np.full(3, 7.0)]
        noise = np.r_[rng.normal(0, 0.1, 500), rng.normal(0, 1.0, 500), np.zeros(3)]
        out = sdb.sigma_by_class(pred, pred - noise)
        self.assertAlmostEqual(out[0], 0.1, delta=0.02)
        self.assertAlmostEqual(out[3], 1.0, delta=0.15)
        self.assertAlmostEqual(out[4], sdb.robust_sigma(noise), places=6)  # too few: overall
        self.assertTrue(np.isnan(sdb.sigma_by_class(pred[:5], pred[:5])).all())
        per_pixel = sdb.class_sigma(np.array([0.5, NAN, 4.2]), out)
        self.assertEqual(per_pixel[0], out[0])
        self.assertTrue(math.isnan(per_pixel[1]))

    def test_priority_fusion_fills_gaps_and_lets_the_laser_override_deeper_flags(self):
        ice = src("icesat2_direct", [2.0, 6.0, NAN, NAN, NAN, 1.0])
        s2 = src("s2_local", [2.4, NAN, 3.0, NAN, NAN, NAN], deeper=[0, 1, 0, 1, 0, 0], limit=4.0)
        prior = src("model_prior", [9.0, 9.0, 9.0, 9.0, 7.0, 9.0], blendable=False)
        value, deeper, limit, code = sdb.fuse([ice, s2, prior])
        code = sdb.split_icesat2_code(code, s2.value)
        self.assertEqual(
            [sdb.PROVENANCE[c] for c in code],
            ["icesat2_direct", "icesat2_only_no_s2", "s2_local", "s2_local", "model_prior",
             "icesat2_only_no_s2"],
        )  # fmt: skip
        np.testing.assert_allclose(value[[0, 1, 2, 4, 5]], [2.0, 6.0, 3.0, 7.0, 1.0])
        self.assertEqual(deeper.tolist(), [False, False, False, True, False, False])
        self.assertEqual(limit[3], 4.0)  # GLOBathy never replaces a "deeper than" flag
        none, _, _, codes = sdb.fuse([src("icesat2_direct", [NAN])])
        self.assertTrue(math.isnan(none[0]) and codes[0] == 0)
        with self.assertRaises(ValueError):
            sdb.fuse([ice], "average")

    def test_measured_map_is_never_overridden_and_globathy_never_blended(self):
        measured = src("measured", [1.0, NAN, NAN], deeper=[0, 1, 0], limit=10.0)
        ice = src("icesat2_direct", [3.0, 12.0, NAN], sigma=0.1)
        prior = src("model_prior", [5.0, 5.0, 5.0], sigma=0.01, blendable=False)
        for mode in sdb.FUSION_MODES:
            value, deeper, limit, code = sdb.fuse([measured, ice, prior], mode)
            self.assertEqual(value[0], 1.0)  # measured point without sigma: authoritative
            self.assertTrue(deeper[1] and limit[1] == 10.0)  # measured open deepest class
            self.assertEqual(value[2], 5.0)
            self.assertEqual(sdb.PROVENANCE[code[2]], "model_prior")

    def test_blend_is_inverse_variance_and_falls_back_without_sigma(self):
        ice = src("icesat2_direct", [2.0, 2.0, 2.0], sigma=[0.5, 0.1, NAN])
        s2 = src("s2_regional", [3.0, 3.0, 3.0], sigma=[0.5, 0.3, 0.5])
        value, _, _, code = sdb.fuse([ice, s2], "blend")
        self.assertAlmostEqual(value[0], 2.5)
        self.assertAlmostEqual(value[1], (2.0 / 0.01 + 3.0 / 0.09) / (1 / 0.01 + 1 / 0.09))
        self.assertEqual(value[2], 2.0)
        self.assertEqual([sdb.PROVENANCE[c] for c in code], ["blend", "blend", "icesat2_direct"])
        value, _, _, _ = sdb.fuse([ice, s2], "priority")
        self.assertEqual(value.tolist(), [2.0, 2.0, 2.0])

    def test_quality_gate_lets_a_measured_map_win_over_poor_satellite_values(self):
        measured = src("measured", [2.0, NAN], sigma=0.4)  # zone 1.5-3 m-like uncertainty
        good = src("s2_local", [2.6, 4.0], sigma=0.2)
        poor = src("s2_local", [4.0, 4.0], sigma=1.5)
        gated_good = sdb.gated(good, 0.5, 0.5, model_r=0.9)
        gated_poor = sdb.gated(poor, 0.5, 0.5, model_r=0.9)
        value, _, _, code = sdb.fuse([measured, gated_good], "blend")
        self.assertAlmostEqual(value[0], (2.0 / 0.16 + 2.6 / 0.04) / (1 / 0.16 + 1 / 0.04))
        self.assertEqual(sdb.PROVENANCE[code[0]], "blend")
        self.assertEqual(value[1], 4.0)  # satellites fill the cells the map does not cover
        value, _, _, code = sdb.fuse([measured, gated_poor], "blend")
        self.assertEqual(value[0], 2.0)
        self.assertEqual(sdb.PROVENANCE[code[0]], "measured")
        # A weak model fails the gate even with small residuals.
        weak = sdb.gated(good, 0.5, 0.5, model_r=0.3)
        self.assertEqual(sdb.fuse([measured, weak], "blend")[0][0], 2.0)
        # Ungated: the poor value pulls the map (what the gate exists to prevent).
        self.assertNotEqual(sdb.fuse([measured, poor], "blend")[0][0], 2.0)
        names = [g[0] for g in sdb.gate_variants(sdb.Params())]
        self.assertEqual(names, ["blend", "blend_gate_0.25m", "blend_gate_1m", "blend_ungated"])

    def test_measured_source_from_points_and_zones(self):
        out = sdb.measured_source(
            np.array([1.2, NAN, NAN, NAN]),
            np.array([NAN, 1.5, 10.0, NAN]),
            np.array([NAN, 3.0, math.inf, NAN]),
            np.array([0.05, NAN, NAN, NAN]),
        )
        self.assertEqual(out.value[:2].tolist(), [1.2, 2.25])
        self.assertAlmostEqual(out.sigma[1], 1.5 / math.sqrt(12))
        self.assertEqual(out.sigma[0], 0.05)
        self.assertTrue(out.deeper[2] and out.limit[2] == 10.0)
        self.assertEqual(out.has_output.tolist(), [True, True, True, False])

    def test_icesat2_files_are_routed_and_never_read_as_truth(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            truth, ice = tmp / "t.ndjson", tmp / "i.ndjson"
            write_lake(truth, "fi:a")
            write_icesat2(ice, "fi:a")
            self.assertEqual(sdb.split_inputs([truth, ice]), ([truth], {"fi:a": [ice]}, {}))
            self.assertEqual(
                sdb.split_inputs([truth], [ice], [truth]),
                ([truth], {"fi:a": [ice]}, {"fi:a": [truth]}),
            )
            with self.assertRaises(ValueError):
                sdb.split_inputs([truth], [truth])
            with self.assertRaises(ValueError):
                sdb.split_inputs([truth], [], [ice])
            with self.assertRaises(ValueError):
                sdb.read_icesat2([truth])
            merged = sdb.read_icesat2([ice, ice])
            self.assertEqual(len(merged["headers"]), 2)
            self.assertTrue(np.isnan(merged["sigma"]).all())
            self.assertIsNone(sdb.read_icesat2([]))
            lines = ice.read_text().splitlines()
            extra = json.loads(lines[1]) | {"sigma_m": 0.2}
            ice.write_text("\n".join([lines[0], json.dumps(extra)]))
            self.assertEqual(sdb.read_icesat2([ice])["sigma"].tolist(), [0.2])
            zone = {"type": "zone", "geometry": mapping(box(0, 0, 1, 1)), "depth_min_m": 0,
                    "depth_max_m": 1}  # fmt: skip
            ice.write_text("\n".join([lines[0], json.dumps(zone)]))
            with self.assertRaises(ValueError):
                sdb.read_icesat2([ice])

    def test_measured_map_with_the_ground_truth_source_is_not_independent(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            same, other = tmp / "same.ndjson", tmp / "other.ndjson"
            write_lake(same, "fi:a")
            write_lake(other, "fi:a", source="NVE (other survey)")
            data, skipped = sdb.read_measured([same, other], "test")
            self.assertEqual(skipped, ["same.ndjson"])
            self.assertEqual(data["files"], ["other.ndjson"])
            self.assertEqual(sdb.read_measured([same], "test"), (None, ["same.ndjson"]))

    def test_model_priors_are_parsed_by_name(self):
        self.assertEqual(
            sdb.parse_model_priors(["3dlakes=/a"], Path("/g")),
            {"3dlakes": Path("/a"), "globathy": Path("/g")},
        )
        for bad in (["nopath"], ["Bad=/a"], ["x=/a", "x=/b"]):
            with self.assertRaises(ValueError):
                sdb.parse_model_priors(bad)
        with self.assertRaises(ValueError):
            sdb.parse_model_priors(["globathy=/a"], Path("/g"))

    def test_priors_are_ranked_on_other_waterbodies_and_fill_last(self):
        good, bad = synthetic_samples(seed=1), synthetic_samples(seed=2)
        for s in (good, bad):
            s.priors = {
                "close": (s.point_depth + 0.2).astype(np.float32),
                "far": (s.point_depth + 3.0).astype(np.float32),
            }
        # On lake "b" itself "far" is made perfect: its own truth must not change the order.
        bad.priors["far"] = bad.point_depth.copy()
        lakes = [("a", good), ("b", bad)]
        self.assertEqual(sdb.rank_priors(lakes, ["far", "close"], exclude="b"), ["close", "far"])
        self.assertEqual(sdb.rank_priors([], ["far", "close"]), ["close", "far"])
        self.assertAlmostEqual(sdb.prior_error(lakes[:1], "close"), 0.2, places=5)
        self.assertIsNone(sdb.prior_error(lakes, "missing"))
        first = src("model_prior", [1.0, NAN, NAN], blendable=False)
        second = src("model_prior", [9.0, 2.0, NAN], blendable=False)
        s2 = src("s2_regional", [NAN, NAN, 3.0], sigma=0.1)
        value, _, _, code = sdb.fuse([s2, first, second], "blend")
        self.assertEqual(value.tolist(), [1.0, 2.0, 3.0])
        self.assertEqual(sdb.PROVENANCE[code[2]], "s2_regional")

    def test_globathy_raster_is_found_and_resampled_to_the_grid(self):
        import rasterio

        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            path = tmp / "42_bathymetry.tif"
            profile = {
                "driver": "GTiff", "width": 2, "height": 2, "count": 1, "dtype": "float32",
                "crs": UTM, "transform": from_origin(0, 200, 100, 100), "nodata": -9999.0,
            }  # fmt: skip
            with rasterio.open(path, "w", **profile) as dst:
                dst.write(np.array([[2.0, 2.0], [2.0, -9999.0]], dtype=np.float32), 1)
            header = {"lake_id": "fi:a", "hylak_id": 42}
            self.assertEqual(sdb.model_prior_file(tmp, header), path)
            self.assertEqual(sdb.model_prior_file(path, {"lake_id": "x"}), path)
            self.assertIsNone(sdb.model_prior_file(tmp, {"lake_id": "x"}))
            self.assertIsNone(sdb.model_prior_file(None, header))
            other = tmp / "fi_b.tif"
            other.write_bytes(path.read_bytes())
            self.assertEqual(sdb.model_prior_file(tmp, {"lake_id": "fi:b"}), other)
            prior = sdb.read_prior(path, UTM, from_origin(0, 200, 10, 10), (20, 20))
            self.assertAlmostEqual(prior[2, 2], 2.0, places=4)
            self.assertTrue(math.isnan(prior[18, 18]))

    def test_fusion_report_prefers_local_calibration_and_falls_back_to_regional(self):
        samples = synthetic_samples()
        regional = sdb.fit_model(samples.psdb["all/bg"], samples.target, params())[0]
        sigmas = {fit: np.full(len(sdb.DEPTH_CLASSES), 0.5) for fit in sdb.FITS}
        report, preds = sdb.fusion_report(samples, "all/bg", params(), (regional, None, sigmas))
        self.assertEqual(report["s2_source"], "s2_regional")
        self.assertIn("s2_regional/inverse", preds)
        cov = report["fits"]["inverse"]["coverage"]["priority"]
        self.assertEqual(cov["icesat2_alone"], 0.0)
        self.assertEqual(cov["fused"], cov["s2_regional_alone"])

        track = samples.cols == samples.rows  # a diagonal ICESat-2 track
        samples.ice_depth = np.where(track, samples.point_depth, NAN).astype(np.float32)
        samples.ice_sigma = np.where(track, 0.1, NAN).astype(np.float32)
        report, _ = sdb.fusion_report(samples, "all/bg", params(), (regional, None, sigmas))
        self.assertEqual(report["s2_source"], "s2_local")
        self.assertEqual(report["s2_local"]["calibrated_on"], ["icesat2"])
        strip = report["fits"]["regression"]["s2_local"]["strip"]
        self.assertLess(strip["points"]["by_class"]["0-1"]["mae_m"], 0.3)
        self.assertEqual(report["sources"]["icesat2"]["metrics"]["lake"]["points"]["mae_m"], 0.0)
        report, _ = sdb.fusion_report(samples, "all/bg", params(), (None, "needs_two_lakes", None))
        self.assertIsNone(report["fits"]["inverse"]["coverage"]["blend"]["s2_regional_alone"])

    def test_own_measured_map_never_scores_itself(self):
        # No satellites, no prior: under block hold-out nothing may be predicted for a truth
        # cell, because the only depth there is the map that is being scored.
        samples = synthetic_samples()
        samples.psdb["all/bg"] = np.full(len(samples.rows), NAN, dtype=np.float32)
        report, preds = sdb.fusion_report(samples, "all/bg", params(), (None, "x", None))
        measured = report["with_measured"]
        self.assertEqual(measured["holdout"], "spatial_block")
        fused = measured["fits"]["inverse"]["fused"]["priority"]["lake"]
        self.assertEqual(fused["no_estimate"], fused["truth_pixels"])
        self.assertNotIn("fused_measured_priority/inverse", preds)
        coverage = measured["fits"]["inverse"]["coverage"]["priority"]
        self.assertEqual(coverage["measured_alone"], 1.0)  # coverage itself is not held out
        self.assertEqual(coverage["added_beyond_measured"], 0.0)

    def test_partial_map_calibrates_the_whole_lake_and_satellites_fill_the_rest(self):
        # The measured map covers ~15 % of the strip (a corner of the lake); the rest has only
        # Sentinel-2. Fusion is per cell: the map's cells keep the map, all other cells get the
        # Sentinel-2 estimate calibrated on the partial map.
        samples = synthetic_samples(size=80)
        covered = (samples.cols < 30) & (samples.rows < 15)
        self.assertAlmostEqual(
            (covered & samples.in_strip).sum() / samples.in_strip.sum(), 0.15, delta=0.05
        )
        samples.point_depth = np.where(covered, samples.point_depth, NAN).astype(np.float32)
        report, preds = sdb.fusion_report(samples, "all/bg", params(block_m=50), (None, "x", None))
        self.assertEqual(report["s2_source"], "none")  # satellites alone: nothing local
        measured = report["with_measured"]
        self.assertEqual(measured["status"], "ok")
        self.assertEqual(measured["s2_per_fold"], {"s2_local": 3})
        self.assertEqual(measured["s2_local_full"]["calibrated_on"], ["icesat2", "measured"])
        coverage = measured["fits"]["inverse"]["coverage"]["blend"]
        self.assertAlmostEqual(coverage["measured_alone"], 0.15, delta=0.05)
        self.assertGreater(coverage["fused"], 0.95)
        self.assertGreater(coverage["added_beyond_measured"], 0.8)
        self.assertGreater(coverage["provenance"]["s2_local"], 0.8)
        # Held-out map blocks are predicted by Sentinel-2 calibrated on the other blocks.
        held = measured["fits"]["inverse"]["s2_local"]["lake"]["points"]
        self.assertGreater(held["n"], 100)
        self.assertLess(held["mae_m"], 0.3)


# --- Offline end-to-end run ------------------------------------------------------------------

LAKE_UTM = box(500_000, 6_875_000, 501_200, 6_876_200)


def depth_at(x):
    return np.clip((np.asarray(x) - LAKE_UTM.bounds[0]) / 1200 * 8.0, 0, 8.0)


def write_lake(path, lake_id, source="test"):
    lake_ll = transform_geom(UTM, "EPSG:4326", mapping(LAKE_UTM))
    header = {
        "lake_id": lake_id,
        "name": "Synthetic",
        "country": "FI",
        "source": source,
        "licence": "CC0",
        "survey_date": None,
        "vertical_reference": None,
        "geometry": lake_ll,
    }
    xs, ys = np.meshgrid(np.arange(500_005, 501_200, 20.0), np.arange(6_875_005, 6_876_200, 20.0))
    lon, lat = warp_transform(UTM, "EPSG:4326", xs.ravel().tolist(), ys.ravel().tolist())
    lines = [json.dumps(header)]
    for x, lo, la in zip(xs.ravel(), lon, lat, strict=True):
        lines.append(
            json.dumps({"type": "point", "lon": lo, "lat": la, "depth_m": float(depth_at(x))})
        )
    path.write_text("\n".join(lines) + "\n")


def write_icesat2(path, lake_id, noise=0.1, seed=7):
    """Two diagonal ICESat-2 tracks across the synthetic lake, a point every 3 m."""
    rng = np.random.default_rng(seed)
    x0, y0, x1, y1 = LAKE_UTM.bounds
    t = np.arange(0.0, 1.0, 3.0 / 1700)
    xs = np.r_[x0 + 50 + t * 1100, x0 + 50 + t * 1100]
    ys = np.r_[y0 + 50 + t * 1100, y1 - 50 - t * 1100]
    depth = depth_at(xs) + rng.normal(0, noise, len(xs))
    lon, lat = warp_transform(UTM, "EPSG:4326", xs.tolist(), ys.tolist())
    header = {
        "lake_id": lake_id,
        "name": None,
        "country": "FI",
        "source": "NASA ICESat-2 ATL24 (synthetic)",
        "licence": "NASA open data",
        "survey_date": None,
        "vertical_reference": None,
        "geometry": transform_geom(UTM, "EPSG:4326", mapping(LAKE_UTM)),
    }
    lines = [json.dumps(header)]
    for lo, la, d in zip(lon, lat, depth, strict=True):
        point = {"type": "point", "lon": lo, "lat": la, "depth_m": max(float(d), 0.0)}
        lines.append(json.dumps(point | {"confidence": 0.9}))
    path.write_text("\n".join(lines) + "\n")


def write_globathy(path, gradient=False):
    """A model prior mosaic over the synthetic lake: flat 4 m, or the true depth gradient."""
    import rasterio

    x0, y0, x1, y1 = LAKE_UTM.bounds
    profile = {
        "driver": "GTiff", "width": 12, "height": 12, "count": 1, "dtype": "float32",
        "crs": UTM, "transform": from_origin(x0, y1, 100, 100), "nodata": -9999.0,
    }  # fmt: skip
    data = np.full((12, 12), 4.0, dtype=np.float32)
    if gradient:
        data[:] = depth_at(x0 + 50 + 100 * np.arange(12))[None, :]
    with rasterio.open(path, "w", **profile) as dst:
        dst.write(data, 1)


def fake_search(bbox):
    item = SimpleNamespace(id="S2X_TEST", properties={"proj:code": UTM})
    return [
        sdb.Scene("2024-05-20", "spring", [item], 3.0),
        sdb.Scene("2024-09-10", "autumn", [item], 5.0),
        sdb.Scene("2025-05-22", "spring", [item], 1.0),
    ]


def fake_reader(crs, transform, shape):
    xs = transform.c + (np.arange(shape[1]) + 0.5) * transform.a
    depth = np.broadcast_to(depth_at(xs), shape)

    def read(scene):
        rng = np.random.default_rng(int(scene.date[-2:]))
        green = np.full(shape, 0.05, dtype=np.float32)
        ratio = 0.9 + 0.02 * np.minimum(depth, 4.0) + rng.normal(0, 0.001, shape)
        bands = {
            "blue": (np.exp(ratio * math.log(50)) / 1000).astype(np.float32),
            "green": green,
            "red": np.full(shape, 0.03, dtype=np.float32),
            "nir": np.full(shape, 0.005, dtype=np.float32),
            "swir16": np.full(shape, 0.004, dtype=np.float32),
        }
        return bands, np.full(shape, 6, dtype=np.uint8)

    return read


class PipelineTest(unittest.TestCase):
    def test_lakes_are_processed_resumed_and_summarised_offline(self):
        p = params(min_scenes=2)
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            paths = []
            for lake_id in ("fi:a", "fi:b"):
                path = tmp / f"{lake_id[-1]}.ndjson"
                write_lake(path, lake_id)
                paths.append(path)
            ice_path = tmp / "a.icesat2.ndjson"
            write_icesat2(ice_path, "fi:a")
            paths.append(ice_path)  # recognised by its header, not used as ground truth
            out = tmp / "out"
            globathy = tmp / "globathy.tif"
            write_globathy(globathy)
            lakes3d = tmp / "lakes3d.tif"
            write_globathy(lakes3d, gradient=True)

            def runner(path, lake_dir, params_, geotiff, inputs):
                return sdb.process_lake(
                    path, lake_dir, params_, fake_search, fake_reader, geotiff, **inputs
                )

            priors = {"3dlakes": lakes3d}
            self.assertEqual(
                sdb.run(paths, out, p, 2, True, runner, globathy=globathy, model_priors=priors),
                {"ok": 2},
            )
            self.assertEqual(sdb.run(paths, out, p, 2, True, runner), {})  # resumed: all done
            with self.assertRaises(SystemExit):
                sdb.run(paths, out, params(strip_m=50), 1, False, runner)

            result = json.loads((out / "lakes" / "fi_a.json").read_text())
            self.assertEqual(
                result["attribution"], "Contains modified Copernicus Sentinel data 2024, 2025"
            )
            self.assertEqual(result["scene_dates"], ["2024-05-20", "2024-09-10", "2025-05-22"])
            self.assertEqual(result["grid"]["crs"], UTM)
            model = result["results"]["all"]["ratios"]["bg"]["model"]
            self.assertTrue(model["limit_reached"])
            self.assertLessEqual(abs(model["limit_m"] - 4.0), 0.5)
            self.assertEqual(result["results"]["autumn"]["scenes"], 1)
            # One autumn scene is below min_scenes: no composite, no model, no guess.
            self.assertIsNone(result["results"]["autumn"]["ratios"]["bg"]["model"])
            cv = result["results"]["all"]["ratios"]["bg"]["cv"]
            for fit in sdb.FITS:
                strip = cv["fits"][fit]["strip"]
                self.assertLess(strip["points"]["by_class"]["0-1"]["mae_m"], 0.3)
            self.assertTrue((out / "lakes" / "fi_a.tif").exists())
            self.assertEqual(result["icesat2"]["files"], ["a.icesat2.ndjson"])
            self.assertGreater(result["icesat2"]["cells_in_strip"], 30)
            self.assertIsNone(json.loads((out / "lakes" / "fi_b.json").read_text())["icesat2"])
            # Ground truth stays the survey only: ICESat-2 never enters the truth arrays.
            samples_a = sdb.Samples.load(out / "lakes" / "fi_a.npz")
            self.assertEqual(
                int(np.isfinite(samples_a.ice_depth).sum()), result["icesat2"]["cells_usable"]
            )

            summary = sdb.summarize(out, p)
            self.assertEqual(summary["status"], {"ok": 2})
            self.assertEqual(summary["within_lake"]["all/bg"]["lakes_with_model"], 2)
            fits = summary["within_lake"]["all/bg"]["fits"]
            self.assertEqual(set(fits), set(sdb.FITS))
            self.assertIsNotNone(fits["inverse"]["median_cv_strip_drop_off_3m_hit_share"])
            lolo = summary["leave_one_lake_out"]["all/bg"]
            self.assertEqual(lolo["pooled_all"]["raw"]["status"], "ok")
            self.assertEqual(lolo["same_kind"]["lake"]["raw"]["status"], "ok")
            self.assertEqual(
                set(lolo["pooled_all"]),
                {
                    "raw",
                    "normalized",
                    "anchored",
                    "prior_calibrated:globathy",
                    "prior_calibrated:3dlakes",
                },
            )
            # A flat 4 m GLOBathy raster carries no depth gradient: no model, no guess.
            globathy_lake = lolo["pooled_all"]["prior_calibrated:globathy"]["lakes"]["fi:a"]
            self.assertEqual(globathy_lake["reason"], "no_depth_signal")
            self.assertEqual(summary["waterbody_kinds"], {"lake": 2})
            self.assertEqual(summary["fusion"]["lakes"]["fi:b"]["regional_group"], "same_kind:lake")
            self.assertEqual(set(result["shore_buffer"]), {"0px", "1px"})

            fusion = summary["fusion"]
            self.assertEqual(fusion["key"], "all/bg")
            lake_a, lake_b = fusion["lakes"]["fi:a"], fusion["lakes"]["fi:b"]
            self.assertEqual(lake_a["s2_source"], "s2_local")
            self.assertEqual(lake_b["s2_source"], "s2_regional")
            self.assertEqual(lake_b["s2_local"]["reason"], "no_local_depths")
            ice_metrics = lake_a["sources"]["icesat2"]["metrics"]["lake"]["points"]
            self.assertLess(ice_metrics["mae_m"], 0.3)
            self.assertEqual(lake_a["s2_local"]["sigma_source"], "blocked_cv")
            cov = lake_a["fits"]["inverse"]["coverage"]["blend"]
            self.assertGreater(cov["fused"], cov["icesat2_alone"])
            self.assertGreater(cov["provenance"]["blend"], 0)
            self.assertEqual(
                lake_a["fits"]["inverse"]["coverage"]["priority"]["provenance"]["blend"], 0.0
            )
            # Model priors only fill cells without other sources; the one closer to the
            # truth of the OTHER lake comes first.
            self.assertGreater(lake_a["sources"]["prior:globathy"]["strip_cells"], 0)
            self.assertEqual(result["model_priors"]["globathy"]["file"], "globathy.tif")
            self.assertEqual(result["model_priors"]["3dlakes"]["file"], "lakes3d.tif")
            self.assertEqual(lake_a["prior_order"], ["3dlakes", "globathy"])
            prior_points = lake_a["sources"]["prior:3dlakes"]["metrics"]["lake"]["points"]
            self.assertLess(prior_points["mae_m"], 0.5)
            calibrated = lolo["pooled_all"]["prior_calibrated:3dlakes"]["lakes"]["fi:a"]
            self.assertIsNotNone(calibrated["model"])
            measured = lake_a["with_measured"]
            self.assertEqual(measured["status"], "ok")
            self.assertIn("blend_ungated", measured["fits"]["inverse"]["fused"])
            # Survey points every 20 m: the map covers a quarter of the 10 m cells, the
            # fusion fills the rest.
            map_cov = measured["fits"]["inverse"]["coverage"]["blend"]
            self.assertEqual(map_cov["measured_alone"], 0.25)
            self.assertGreater(map_cov["added_beyond_measured"], 0.7)
            for name in (
                "icesat2",
                "s2_regional/inverse",
                "fused_priority/inverse",
                "fused_blend/regression",
                "prior:globathy",
                "prior:3dlakes",
                "fused_measured_blend_gate_1m/inverse",
                "s2_local_measured/regression",
            ):
                self.assertIn(name, fusion["pooled"])
            self.assertEqual(fusion["pooled"]["icesat2"]["lakes"], 1)
            self.assertEqual(fusion["pooled"]["fused_blend/inverse"]["lakes"], 2)


RIVER_UTM = box(500_000, 6_875_000, 504_000, 6_875_040)  # a 4 km reach, 40 m wide


def write_river(path, reach_id):
    header = {
        "lake_id": reach_id,
        "name": "Synthetic river",
        "country": "FI",
        "source": "test",
        "licence": "CC0",
        "survey_date": None,
        "vertical_reference": None,
        "waterbody_kind": "river",
        "geometry": transform_geom(UTM, "EPSG:4326", mapping(RIVER_UTM)),
    }
    xs, ys = np.meshgrid(np.arange(500_005, 504_000, 10.0), np.arange(6_875_005, 6_875_040, 10.0))
    lon, lat = warp_transform(UTM, "EPSG:4326", xs.ravel().tolist(), ys.ravel().tolist())
    lines = [json.dumps(header)]
    for x, lo, la in zip(xs.ravel(), lon, lat, strict=True):
        depth = float(np.clip((x - 500_000) / 4000 * 3.0, 0, 3.0))
        lines.append(json.dumps({"type": "point", "lon": lo, "lat": la, "depth_m": depth}))
    path.write_text("\n".join(lines) + "\n")


def river_reader(crs, transform, shape):
    xs = transform.c + (np.arange(shape[1]) + 0.5) * transform.a
    depth = np.broadcast_to(np.clip((xs - 500_000) / 4000 * 3.0, 0, 3.0), shape)

    def read(scene):
        rng = np.random.default_rng(int(scene.date[-2:]))
        ratio = 0.9 + 0.02 * depth + rng.normal(0, 0.001, shape)
        bands = {
            "blue": (np.exp(ratio * math.log(50)) / 1000).astype(np.float32),
            "green": np.full(shape, 0.05, dtype=np.float32),
            "red": np.full(shape, 0.03, dtype=np.float32),
            "nir": np.full(shape, 0.005, dtype=np.float32),
            "swir16": np.full(shape, 0.004, dtype=np.float32),
        }
        return bands, np.full(shape, 6, dtype=np.uint8)

    return read


class RiverPipelineTest(unittest.TestCase):
    def test_a_long_narrow_reach_is_tiled_and_reported_by_width(self):
        p = params(min_scenes=2, tile_km=1.0, max_bbox_km=5.0, block_m=100)
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            path = tmp / "river.ndjson"
            write_river(path, "fi:river")
            out = tmp / "lakes"
            out.mkdir()
            result = sdb.process_lake(path, out, p, fake_search, river_reader)
            self.assertEqual(result["status"], "ok")
            self.assertEqual(result["waterbody_kind"], "river")
            self.assertGreaterEqual(result["grid"]["tiles"], 4)
            samples = sdb.Samples.load(out / "fi_river.npz")
            cells = set(zip(samples.rows.tolist(), samples.cols.tolist(), strict=True))
            self.assertEqual(len(cells), len(samples.rows))  # global grid: no tile overlap
            widths = result["widths"]
            self.assertLess(abs(widths["mean_width_m_area_perimeter"] - 40), 2)
            self.assertLess(abs(widths["strip_width_m"]["median"] - 40), 10)
            self.assertEqual(result["samples"]["strip_pixels"], 4 * 400)  # whole channel
            buffers = result["shore_buffer"]
            no_buffer = buffers["0px"]["fits"]["inverse"]["coverage"]["estimate_share"]
            one_pixel = buffers["1px"]["fits"]["inverse"]["coverage"]["estimate_share"]
            self.assertGreater(no_buffer, one_pixel)  # a 4-pixel channel loses its banks
            self.assertAlmostEqual(one_pixel, 0.5, delta=0.1)
            self.assertIn("30-60m", buffers["0px"]["fits"]["inverse"]["coverage_by_width"])
            cv = result["results"]["all"]["ratios"]["bg"]["cv"]["fits"]["inverse"]["strip"]
            self.assertLess(cv["points"]["mae_m"], 0.3)


if __name__ == "__main__":
    unittest.main()

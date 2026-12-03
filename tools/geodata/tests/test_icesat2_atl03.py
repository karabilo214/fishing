"""ATL03 inland bathymetry: synthetic photon clouds, refraction and validation."""

import math
import unittest

import numpy as np
from tools.geodata.icesat2_atl03 import (
    ARTEFACT_OFFSETS_M,
    PARAMS,
    band_range,
    class_label,
    compact_log,
    continuity,
    detect_bed,
    level_offsets,
    nearest_within,
    poisson_threshold,
    process_crossing,
    refraction,
    spread,
    truth_band,
    validate,
    water_surface,
    zone_error,
)

SURFACE = 500.0


def cloud(length_m=2000, bed=None, seed=1, background=0.02, surface_per_m=4.0, extra=None):
    """Photons along a north-going track: surface, optional bed(along) apparent depth, noise.

    background: photons per metre of height per metre along track (uniform -40..+30 m).
    """
    rng = np.random.default_rng(seed)
    n_surface = int(length_m * surface_per_m)
    along = [rng.uniform(0, length_m, n_surface)]
    h = [SURFACE + rng.normal(0, 0.05, n_surface)]
    n_noise = rng.poisson(background * 70 * length_m)
    along.append(rng.uniform(0, length_m, n_noise))
    h.append(SURFACE + rng.uniform(-40, 30, n_noise))
    if bed is not None:
        n_bed = int(length_m * 1.0)
        a = rng.uniform(0, length_m, n_bed)
        along.append(a)
        h.append(SURFACE - bed(a) + rng.normal(0, 0.08, n_bed))
    if extra is not None:
        a, hh = extra(rng, length_m)
        along.append(a)
        h.append(hh)
    along, h = np.concatenate(along), np.concatenate(h)
    lat = 47.0 + along / 110_574
    n = along.size
    return {
        "lon": np.full(n, 8.0),
        "lat": lat,
        "h": h,
        "quality": np.zeros(n, dtype=int),
        "ref_elev": np.full(n, math.pi / 2),
        "ref_azimuth": np.zeros(n),
    }


class RefractionTest(unittest.TestCase):
    def test_nadir_scales_depth_by_index_ratio(self):
        depth, east, north = refraction(10.0, math.pi / 2)
        self.assertAlmostEqual(float(depth), 10.0 * 1.00029 / 1.3367, places=3)
        self.assertAlmostEqual(float(east), 0.0, places=6)
        self.assertAlmostEqual(float(north), 0.0, places=6)

    def test_off_nadir_shift_is_small_and_depth_close_to_nadir(self):
        depth, east, north = refraction(20.0, math.radians(89.6), math.radians(90))
        self.assertAlmostEqual(float(depth), 20 * 0.7483, delta=0.01)
        self.assertLess(abs(float(east)), 0.2)
        self.assertAlmostEqual(float(north), 0.0, places=6)


class SurfaceAndBedTest(unittest.TestCase):
    def test_surface_is_the_dense_mode(self):
        data = cloud()
        surface, sd, n = water_surface(data["h"])
        self.assertAlmostEqual(surface, SURFACE, delta=0.03)
        self.assertLess(sd, 0.1)
        self.assertIsNone(water_surface(np.array([1.0, 2.0])))

    def test_detects_a_bottom_above_background(self):
        rng = np.random.default_rng(3)
        offsets = np.concatenate([rng.normal(5.0, 0.08, 20), rng.uniform(0.3, 40, 10)])
        bed = detect_bed(offsets, surface_photons=80, background_per_m=0.4)
        self.assertAlmostEqual(bed["apparent"], 5.0, delta=0.1)

    def test_weak_cluster_at_afterpulse_offset_is_rejected(self):
        rng = np.random.default_rng(5)
        offsets = rng.normal(ARTEFACT_OFFSETS_M[1], 0.03, 6)
        bed = detect_bed(offsets, surface_photons=400, background_per_m=0.1)
        self.assertEqual(bed["rejected"], "artefact_offset")

    def test_strong_cluster_at_afterpulse_offset_survives(self):
        rng = np.random.default_rng(6)
        offsets = rng.normal(ARTEFACT_OFFSETS_M[1], 0.03, 60)
        bed = detect_bed(offsets, surface_photons=100, background_per_m=0.1)
        self.assertIn("apparent", bed)

    def test_noise_only_gives_nothing(self):
        rng = np.random.default_rng(7)
        bed = detect_bed(rng.uniform(0.3, 60, 30), 80, 0.5)
        self.assertNotIn("apparent", bed or {})

    def test_continuity_drops_isolated_outliers(self):
        along = np.arange(0, 200, 20.0)
        apparent = np.full(along.size, 4.0)
        apparent[5] = 12.0
        keep = continuity(along, apparent)
        self.assertFalse(keep[5])
        self.assertTrue(keep[[0, 4, 6, 9]].all())


class CrossingTest(unittest.TestCase):
    def test_sloping_bed_is_recovered_after_refraction(self):
        slope = lambda a: 1.0 + a / 200.0  # noqa: E731 - apparent depth 1..11 m
        points, stats = process_crossing(cloud(bed=slope))
        self.assertGreater(len(points), 40)
        for p in points:
            along = (p["lat"] - 47.0) * 110_574
            expected = slope(along) * 1.00029 / 1.3367
            self.assertAlmostEqual(p["depth_m"], expected, delta=0.35)
            self.assertGreater(p["uncertainty_m"], 0)

    def test_no_bed_means_no_points(self):
        points, stats = process_crossing(cloud(bed=None))
        self.assertEqual(points, [])

    def test_afterpulse_layer_under_strong_surface_is_not_a_bed(self):
        def afterpulse(rng, length_m):
            n = int(length_m * 4.0 * 0.02)  # 2% of a 4 photon/m surface
            return rng.uniform(0, length_m, n), SURFACE - 0.45 + rng.normal(0, 0.03, n)

        points, _ = process_crossing(cloud(bed=None, extra=afterpulse))
        self.assertEqual(points, [])

    def test_decaying_volume_scattering_is_not_a_bed(self):
        def volume(rng, length_m):
            n = int(length_m * 0.6)
            return rng.uniform(0, length_m, n), SURFACE - 0.3 - rng.exponential(1.0, n)

        points, _ = process_crossing(cloud(bed=None, extra=volume))
        self.assertEqual(points, [])

    def test_sparse_bed_is_found_by_density_clustering(self):
        def sparse(rng, length_m):
            n = int(length_m * 0.3)  # ~0.2 photon per shot
            a = rng.uniform(0, length_m, n)
            return a, SURFACE - 6.0 + rng.normal(0, 0.1, n)

        points, stats = process_crossing(cloud(bed=None, extra=sparse))
        self.assertGreater(len(points), 10)
        for p in points:
            self.assertAlmostEqual(p["depth_m"], 6.0 * 1.00029 / 1.3367, delta=0.3)

    def test_quality_flagged_photons_are_ignored(self):
        data = cloud(bed=lambda a: np.full_like(a, 6.0))
        deep = data["h"] < SURFACE - 3
        data["quality"] = np.where(deep, 1, 0)
        points, _ = process_crossing(data)
        self.assertEqual(points, [])


class HelpersTest(unittest.TestCase):
    def test_band_range_with_stride_and_offset(self):
        lat = np.linspace(48, 45, 301)  # descending track
        self.assertEqual(band_range(lat, 46.0, 46.5), (150, 201))
        self.assertEqual(band_range(lat[::50], 46.0, 46.5, stride=50, offset=10), (160, 211))
        self.assertIsNone(band_range(lat, 50, 51))

    def test_spread_keeps_ends_and_limit(self):
        self.assertEqual(spread(list(range(10)), 3), [0, 4, 9])
        self.assertEqual(spread([1, 2], 5), [1, 2])

    def test_classes_and_zone_error(self):
        self.assertEqual(class_label(1.9), "0-2")
        self.assertEqual(class_label(25), ">20")
        self.assertEqual(zone_error(3.5, 3, 4), 0.0)
        self.assertAlmostEqual(zone_error(2.5, 3, 4), -0.5)
        self.assertAlmostEqual(zone_error(12, 11, None), 0.0)

    def test_nearest_within_radius(self):
        index = nearest_within(
            np.array([0.0, 100.0]),
            np.array([0.0, 0.0]),
            np.array([3.0, 50.0]),
            np.array([4.0, 0.0]),
            10.0,
        )
        self.assertEqual(list(index), [0, -1])

    def test_validate_points_and_zones(self):
        derived = [{"lon": 8.0, "lat": 47.0, "depth_m": 3.0, "granule": "g"}]
        truth = [{"type": "point", "lon": 8.00001, "lat": 47.0, "depth_m": 2.5}]
        result = validate(derived, truth)
        self.assertEqual(result["matched"], 1)
        self.assertEqual(result["overall"]["bias_m"], 0.5)
        adjusted = validate(derived, truth, level_offsets={"g": 0.5})
        self.assertEqual(adjusted["overall"]["bias_m"], 0.0)
        square = {
            "type": "Polygon",
            "coordinates": [[[7.9, 46.9], [8.1, 46.9], [8.1, 47.1], [7.9, 47.1], [7.9, 46.9]]],
        }
        zones = [{"type": "zone", "geometry": square, "depth_min_m": 2, "depth_max_m": 3}]
        result = validate(derived, zones)
        self.assertEqual(result["within_zone_share"], 1.0)

    def test_level_offsets_from_own_surface(self):
        crossings = [
            {"granule": "a", "surface_h_m": 550.0, "geoid_m": 50.0},
            {"granule": "b", "surface_h_m": 550.4, "geoid_m": 50.0},
            {"granule": "c", "surface_h_m": 549.8, "geoid_m": 50.0},
        ]
        self.assertEqual(level_offsets(crossings), {"a": 0.0, "b": 0.4, "c": -0.2})
        self.assertIsNone(level_offsets(crossings[:2]))

    def test_truth_band_counts_photons_at_the_true_bed(self):
        data = cloud(length_m=200, bed=lambda a: np.full_like(a, 5.0 / (1.00029 / 1.3367)))
        truth = [
            {"type": "point", "lon": 8.0, "lat": 47.0 + a / 110_574, "depth_m": 5.0}
            for a in range(0, 200, 10)
        ]
        counts = truth_band(data, truth)
        self.assertGreater(counts["at_truth"], 10 * max(1, counts["control_deeper"]))
        self.assertIsNone(truth_band(data, []))

    def test_compact_log_drops_segment_arrays(self):
        log = {
            "lake": {
                "g": {
                    "scan_bytes": 10,
                    "photon_bytes": 90,
                    "beams": {
                        "gt1l": {
                            "strength": "strong",
                            "night_share": 1.0,
                            "segment_values": {"x": [1]},
                        }
                    },
                }
            }
        }
        out = compact_log(log)["lake"]
        self.assertEqual(out["bytes_read"], 100)
        self.assertEqual(
            out["granules"]["g"]["beams"]["gt1l"], {"strength": "strong", "night_share": 1.0}
        )

    def test_poisson_threshold(self):
        self.assertEqual(poisson_threshold(0.0, 1e-3), 1)
        self.assertGreater(poisson_threshold(5.0, 1e-3), 12)

    def test_params_are_documented_defaults(self):
        self.assertEqual(PARAMS["window_m"], 20.0)


if __name__ == "__main__":
    unittest.main()

import unittest

import numpy as np
from tools.geodata.relief_profiles import ProfileInterval, slope_breaks, thalweg_interval


class ReliefProfilesTest(unittest.TestCase):
    def test_a_break_is_located_on_a_measured_ramp(self):
        values = -np.maximum(np.arange(21, dtype=float) - 10, 0)
        breaks = slope_breaks(values, spacing_m=1, error_bound_m=0.1, half_window=2)
        self.assertEqual(len(breaks), 1)
        self.assertLessEqual(breaks[0].interval.first, 10)
        self.assertGreaterEqual(breaks[0].interval.last, 10)
        self.assertAlmostEqual(breaks[0].grade_change, -1)
        self.assertGreater(breaks[0].minimum_grade_change, 0)

    def test_constant_grade_and_changes_inside_measurement_error_are_ignored(self):
        linear = np.arange(21, dtype=float) * 0.5
        self.assertEqual(slope_breaks(linear, spacing_m=1, error_bound_m=0.1, half_window=2), [])
        small_break = -np.maximum(np.arange(21, dtype=float) - 10, 0) * 0.1
        self.assertEqual(
            slope_breaks(small_break, spacing_m=1, error_bound_m=0.25, half_window=2), []
        )

    def test_missing_cells_interrupt_support_even_if_stencil_endpoints_are_present(self):
        values = -np.maximum(np.arange(21, dtype=float) - 10, 0)
        values[9] = np.nan
        self.assertEqual(slope_breaks(values, spacing_m=1, error_bound_m=0.1, half_window=2), [])

    def test_thalweg_expresses_an_uncertain_band_instead_of_a_single_deepest_sample(self):
        self.assertEqual(
            thalweg_interval(np.array([4, 2, 0.1, 0, 0.15, 2, 3]), error_bound_m=0.1),
            ProfileInterval(2, 4),
        )

    def test_thalweg_rejects_incomplete_or_ambiguous_sections(self):
        for profile in ([np.nan, 2, 0, 2, 3], [0, 1, 2, 3], [3, 0, 2, 0, 3], [0, 0, 0]):
            with self.subTest(profile=profile):
                self.assertIsNone(thalweg_interval(np.array(profile), error_bound_m=0.1))

    def test_invalid_metadata_or_infinite_data_is_rejected(self):
        with self.assertRaises(ValueError):
            slope_breaks(np.zeros(5), spacing_m=0, error_bound_m=0.1, half_window=2)
        with self.assertRaises(ValueError):
            thalweg_interval(np.array([1, -np.inf, 1]), error_bound_m=0.1)
        with self.assertRaises(ValueError):
            thalweg_interval(np.array([1, 0, 1]), error_bound_m=0)

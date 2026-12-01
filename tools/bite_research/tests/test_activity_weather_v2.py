"""Physical units, timing, missingness and frozen training-domain safeguards."""

import unittest
from datetime import UTC, datetime

from tools.bite_research.discovery.hybrid.biology import correspondence
from tools.bite_research.discovery.hybrid.domain import adjusted_index, invalid, temperature_factor
from tools.bite_research.discovery.hybrid.models import Vectorizer
from tools.bite_research.discovery.hybrid.shared_mobile_package import outside_domain
from tools.bite_research.discovery.hybrid.weather_training import hourly_features, session_instant


class WeatherTests(unittest.TestCase):
    def test_instant_fields_and_following_hour_rain_are_not_shifted(self):
        body = {
            "timezone": "GMT",
            "hourly_units": {
                "pressure_msl": "hPa",
                "wind_speed_10m": "m/s",
                "relative_humidity_2m": "%",
                "precipitation": "mm",
            },
            "hourly": {
                "time": ["2020-06-01T12:00", "2020-06-01T13:00"],
                "pressure_msl": [1000, 1002],
                "wind_speed_10m": [2, 4],
                "relative_humidity_2m": [60, 80],
                "precipitation": [8, 0],
            },
        }
        result = hourly_features(body, datetime(2020, 6, 1, 12, 30, tzinfo=UTC))
        for field, value in {
            "sea_level_pressure": 100100,
            "wind_speed": 3,
            "relative_humidity": 0.7,
            "precipitation": 0,
        }.items():
            self.assertAlmostEqual(result[field], value)
        body["hourly"]["precipitation"][1] = None
        self.assertNotIn(
            "precipitation", hourly_features(body, datetime(2020, 6, 1, 12, tzinfo=UTC))
        )
        body["hourly_units"]["pressure_msl"] = "Pa"
        with self.assertRaises(ValueError):
            hourly_features(body, datetime(2020, 6, 1, 12, tzinfo=UTC))

    def test_unverified_or_invalid_clock_is_not_invented(self):
        self.assertIsNone(session_instant("2020-06-01", {}))
        self.assertIsNone(session_instant("2020-06-01", {"start": "25:00", "end": "26:00"}))
        self.assertEqual(
            session_instant("2020-06-01", {"start": "7:00", "end": "9:00"}).astimezone(UTC).hour,
            13,
        )

    def test_constant_depth_is_excluded_but_observed_variability_is_retained(self):
        rows = [{"species": "test", "features": {"depth": 3, "wind_speed": x}} for x in [1, 2, 3]]
        encoder = Vectorizer(rows, drop_constant=True)
        self.assertNotIn("depth", encoder.numeric)
        self.assertIn("wind_speed", encoder.numeric)

    def test_outside_guard_does_not_treat_missing_or_zero_as_extrapolation(self):
        data = {"numeric_ranges": {"wind_speed": [0, 10], "relative_humidity": [0.2, 1]}}
        self.assertEqual(outside_domain(data, {"wind_speed": 0}), [])
        self.assertEqual(outside_domain(data, {"wind_speed": 11}), ["wind_speed"])

    def test_valid_temperature_extrapolation_is_soft_on_both_sides(self):
        ranges = {"water_temperature": [280.15, 293.15]}
        low = {"water_temperature": 273.85}
        high = {"water_temperature": 300.15}
        self.assertEqual(invalid(low), [])
        self.assertLess(adjusted_index(60, ranges, low), 60)
        self.assertLess(adjusted_index(60, ranges, high), 60)
        self.assertGreater(adjusted_index(60, ranges, low), 10)
        self.assertEqual(temperature_factor(ranges, {"water_temperature": 280.15}), 1)
        self.assertIsNone(adjusted_index(60, ranges, {"water_temperature": 400.0}))

    def test_growth_and_fraction_are_bounded_and_keep_source_identity(self):
        d = {
            "kind": "growth",
            "field": "age",
            "growth_k_per_year": 0.2,
            "source": "https://example.org/fixture",
        }
        self.assertAlmostEqual(correspondence(d, {"age": 2})["value"], 0.670320046)
        d = {"kind": "fraction", "field": "vegetation", "source": "https://example.org/fixture"}
        self.assertEqual(correspondence(d, {"vegetation": 0.7})["value"], 0.7)
        self.assertIsNone(correspondence(d, {})["value"])

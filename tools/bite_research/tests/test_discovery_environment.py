"""Historical reconstruction: astronomy, cached weather and explicit gaps."""

import io
import json
import tempfile
import unittest
from datetime import UTC, date, datetime
from pathlib import Path

from tools.bite_research.discovery import environment
from tools.bite_research.discovery.schema import Covariate, Observation


def obs(**overrides):
    values = {
        "source_id": "s",
        "source_key": "1",
        "evidence_kind": "angling_session",
        "scientific_name": "Perca fluviatilis",
        "country": "FI",
        "waterbody_key": "s:l",
        "method": "ice_angling",
        "catch_count": 1,
        "effort": 60.0,
        "effort_unit": "seconds",
        "effort_basis": "row_measured",
        "local_date": "2021-04-12",
    }
    values.update(overrides)
    return Observation(**values)


class AstronomyTest(unittest.TestCase):
    def test_moon_phase_matches_known_new_and_full_moons(self):
        full = environment.moon_phase(datetime(2024, 1, 25, 17, 54, tzinfo=UTC))
        new = environment.moon_phase(datetime(2024, 1, 11, 11, 57, tzinfo=UTC))
        self.assertGreater(full["illuminated_fraction"], 0.99)
        self.assertLess(new["illuminated_fraction"], 0.01)

    def test_solar_elevation_reference_values(self):
        # Equinox local noon on the equator: sun close to the zenith.
        self.assertGreater(
            environment.solar_position(datetime(2024, 3, 20, 12, 7, tzinfo=UTC), 0.0, 0.0), 88
        )
        # Midnight in Helsinki in winter: well below the horizon.
        self.assertLess(
            environment.solar_position(datetime(2024, 1, 1, 22, 0, tzinfo=UTC), 60.17, 24.94),
            -40,
        )

    def test_day_length_bounds(self):
        self.assertAlmostEqual(
            environment.day_length_seconds(date(2024, 3, 20), 0.0) / 3600, 12.1, delta=0.2
        )
        self.assertEqual(environment.day_length_seconds(date(2024, 12, 21), 80.0), 0.0)
        self.assertEqual(environment.day_length_seconds(date(2024, 6, 21), 80.0), 86400.0)

    def test_gaps_are_reported_not_filled(self):
        covs, missing = environment.astronomy_covariates(obs(local_date=None))
        self.assertEqual((covs, missing), ({}, ["date_unknown"]))
        covs, missing = environment.astronomy_covariates(
            obs(local_start_minute=600, local_end_minute=700)
        )
        self.assertIn("moon_illuminated_fraction", covs)
        self.assertNotIn("day_length", covs)
        self.assertIn("location_unknown", missing)
        self.assertIn("timezone_unknown", missing)

    def test_full_location_and_time_give_solar_elevation(self):
        covs, missing = environment.astronomy_covariates(
            obs(
                latitude=62.6,
                longitude=29.7,
                location_status="source_coordinates",
                local_start_minute=600,
                local_end_minute=720,
                timezone="Europe/Helsinki",
            )
        )
        self.assertEqual(missing, [])
        self.assertGreater(covs["solar_elevation_midpoint"].value, 20)
        self.assertEqual(covs["day_length"].status, "reconstructed")


class FakeResponse(io.BytesIO):
    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class WeatherTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.calls = []

        def opener(url, timeout):
            self.calls.append(url)
            body = {
                "daily": {
                    "time": ["2021-04-11", "2021-04-12"],
                    "temperature_2m_mean": [1.0, 3.0],
                    "surface_pressure_mean": [1000.0, 1004.5],
                    "wind_speed_10m_mean": [2.0, None],
                    "cloud_cover_mean": [50, 100],
                    "precipitation_sum": [0.0, 2.0],
                }
            }
            return FakeResponse(json.dumps(body).encode())

        self.provider = environment.OpenMeteoArchive(Path(self.tmp.name), opener=opener)

    def tearDown(self):
        self.tmp.cleanup()

    def located(self):
        return obs(latitude=62.6, longitude=29.7, location_status="source_coordinates")

    def test_units_pressure_change_and_cache(self):
        covs, missing = environment.weather_covariates(self.located(), self.provider)
        self.assertEqual(missing, [])
        self.assertAlmostEqual(covs["air_temperature"].value, 276.15)
        self.assertAlmostEqual(covs["surface_pressure"].value, 100450.0)
        self.assertAlmostEqual(covs["pressure_change_24h"].value, 450.0)
        self.assertAlmostEqual(covs["cloud_cover"].value, 1.0)
        self.assertAlmostEqual(covs["precipitation"].value, 0.002)
        self.assertNotIn("wind_speed", covs)
        self.assertTrue(covs["air_temperature"].provenance.startswith("open-meteo-archive-era5:"))
        environment.weather_covariates(self.located(), self.provider)
        self.assertEqual(len(self.calls), 1)

    def test_no_location_means_no_request(self):
        covs, missing = environment.weather_covariates(obs(), self.provider)
        self.assertEqual((covs, missing), ({}, ["location_unknown"]))
        self.assertEqual(self.calls, [])

    def test_source_measurement_wins_over_reconstruction(self):
        measured = Covariate(0.5, "1", "measured", "study")
        o = obs(covariates={"moon_illuminated_fraction": measured})
        (enriched,), report = environment.reconstruct([o])
        self.assertEqual(enriched.covariates["moon_illuminated_fraction"], measured)
        self.assertIn("weather_provider_not_configured", report["missing_reasons"])
        self.assertIn("hydrology_provider_not_configured", report["missing_reasons"])


if __name__ == "__main__":
    unittest.main()

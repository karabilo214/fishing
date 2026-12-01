"""Physics, source contracts and no-look-ahead regressions for thermal research."""

import json
import math
import tempfile
import unittest
from dataclasses import replace
from datetime import date, timedelta
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.water_temperature.collect import fetch
from tools.bite_research.water_temperature.model import (
    WATER_HEAT_CAPACITY,
    Forcing,
    Parameters,
    advance,
    net_flux,
)
from tools.bite_research.water_temperature.operational import predict
from tools.bite_research.water_temperature.radiation import estimate_radiation
from tools.bite_research.water_temperature.sources import power_forcings, syke_observations
from tools.bite_research.water_temperature.validate import trajectory


def forcing(**values):
    return replace(Forcing(293.15, 0.7, 3, 101325, 200, 330), **values)


def power_payload():
    values = {
        "T2M": ("C", 20),
        "RH2M": ("%", 70),
        "WS10M": ("m/s", 3),
        "PS": ("kPa", 101.325),
        "ALLSKY_SFC_SW_DWN": ("kW-hr/m^2/day", 4.8),
        "ALLSKY_SFC_LW_DWN": ("kW-hr/m^2/day", 7.92),
    }
    return {
        "header": {"time_standard": "UTC", "fill_value": -999},
        "parameters": {key: {"units": unit} for key, (unit, _) in values.items()},
        "properties": {
            "parameter": {key: {"20240601": value} for key, (_, value) in values.items()}
        },
    }


class HeatBudgetTest(unittest.TestCase):
    def test_heat_conservation_and_depth_scaling(self):
        weather = forcing(wind_10m_m_s=0, shortwave_down_w_m2=100)
        for depth in [0.5, 2, 8]:
            with self.subTest(depth=depth):
                result = advance(293.15, weather, Parameters(depth, albedo=0, emissivity=0))
                self.assertAlmostEqual(result.energy_change_j_m2, 100 * 86400, delta=0.01)
                self.assertAlmostEqual(
                    result.temperature_k, 293.15 + 100 * 86400 / (WATER_HEAT_CAPACITY * depth)
                )

    def test_zero_flux_preserves_temperature(self):
        result = advance(293.15, forcing(wind_10m_m_s=0), Parameters(albedo=1, emissivity=0))
        self.assertEqual(result.temperature_k, 293.15)
        self.assertEqual(result.energy_change_j_m2, 0)

    def test_evaporation_depends_on_humidity(self):
        humid = net_flux(293.15, forcing(relative_humidity=1), Parameters())
        dry = net_flux(293.15, forcing(relative_humidity=0), Parameters())
        self.assertLess(dry, humid)

    def test_fractional_final_integration_step_is_not_lost(self):
        weather = forcing(wind_10m_m_s=0, shortwave_down_w_m2=100, duration_s=301)
        result = advance(293.15, weather, Parameters(albedo=0, emissivity=0))
        self.assertAlmostEqual(result.energy_change_j_m2, 30100, delta=0.00001)

    def test_freezing_returns_missing_instead_of_fake_zero_degrees(self):
        result = advance(
            273.15, forcing(air_temperature_k=260, shortwave_down_w_m2=0), Parameters()
        )
        self.assertIsNone(result.temperature_k)
        self.assertEqual(result.reason, "ice_model_required")

    def test_overheating_returns_missing(self):
        result = advance(313, forcing(wind_10m_m_s=0), Parameters(albedo=0, emissivity=0))
        self.assertIsNone(result.temperature_k)
        self.assertEqual(result.reason, "outside_open_water_domain")

    def test_invalid_input_is_rejected(self):
        for value in [math.nan, math.inf, -1, True]:
            with self.subTest(value=value), self.assertRaises(ValueError):
                forcing(relative_humidity=value)
        with self.assertRaises(ValueError):
            Parameters(mixed_depth_m=0)
        with self.assertRaises(ValueError):
            advance(260, forcing(), Parameters())


class ThermalSourcesTest(unittest.TestCase):
    def test_fao_solar_radiation_matches_published_lyon_example(self):
        sw, lw = estimate_radiation(date(2001, 7, 15), 45.72, 20.7, 14.8, 26.6, 0.55)
        self.assertAlmostEqual(sw * 86400 / 1e6, 22.3, delta=0.15)
        self.assertGreater(lw, 0)
        with self.assertRaises(ValueError):
            estimate_radiation(date(2026, 12, 1), 89, -15, -20, -10, 0.8)

    def test_estimated_radiation_does_not_require_missing_satellite_fluxes(self):
        payload = power_payload()
        payload["geometry"] = {"coordinates": [25, 61]}
        for key, value in [("T2M_MIN", 16), ("T2M_MAX", 24)]:
            payload["parameters"][key] = {"units": "C"}
            payload["properties"]["parameter"][key] = {"20240601": value}
        for key in ["ALLSKY_SFC_SW_DWN", "ALLSKY_SFC_LW_DWN"]:
            payload["properties"]["parameter"][key]["20240601"] = -999
        self.assertEqual(power_forcings(payload), {})
        self.assertIn("2024-06-01", power_forcings(payload, estimate_radiation=True))

    def test_power_base_units(self):
        weather = power_forcings(power_payload())["2024-06-01"]
        self.assertAlmostEqual(weather.air_temperature_k, 293.15)
        self.assertAlmostEqual(weather.shortwave_down_w_m2, 200)
        self.assertAlmostEqual(weather.longwave_down_w_m2, 330)
        self.assertAlmostEqual(weather.surface_pressure_pa, 101325)
        self.assertAlmostEqual(weather.relative_humidity, 0.7)

    def test_power_unknown_units_and_local_days_are_rejected(self):
        payload = power_payload()
        payload["parameters"]["ALLSKY_SFC_SW_DWN"]["units"] = "MJ/m2/day"
        with self.assertRaises(ValueError):
            power_forcings(payload)
        payload = power_payload()
        payload["header"]["time_standard"] = "LST"
        with self.assertRaises(ValueError):
            power_forcings(payload)

    def test_missing_forcing_is_not_zero(self):
        for value in [-999, None, "NaN"]:
            payload = power_payload()
            payload["properties"]["parameter"]["T2M"]["20240601"] = value
            self.assertEqual(power_forcings(payload), {})

    def test_syke_dates_and_conflicting_duplicates(self):
        rows = [
            {"Paikka_Id": 1, "Aika": "2024-06-01T00:00:00", "Arvo": "15.2"},
            {"Paikka_Id": 1, "Aika": "2024-06-02T00:00:00", "Arvo": "NaN"},
        ]
        self.assertAlmostEqual(syke_observations({"value": rows}, 1)["2024-06-01"], 288.35)
        rows.append({"Paikka_Id": 1, "Aika": "2024-06-01T00:00:00", "Arvo": "16.2"})
        self.assertEqual(syke_observations({"value": rows}, 1), {})

    def test_wrong_station_is_rejected(self):
        with self.assertRaises(ValueError):
            syke_observations({"value": [{"Paikka_Id": 2}]}, 1)

    def test_corrupted_cached_download_is_not_used(self):
        import hashlib

        url = "https://example.org/?a=1"
        key = hashlib.sha256(url.encode()).hexdigest()
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / f"{key}.json").write_text("{}")
            (root / f"{key}.source.json").write_text(json.dumps({"sha256": "wrong"}))
            with self.assertRaisesRegex(ValueError, "Corrupt source cache"):
                fetch(root, "https://example.org/", {"a": "1"})


class ForwardTrajectoryTest(unittest.TestCase):
    def lake(self):
        water = {"2024-05-15": 288.15, "2024-05-16": 289.15, "2024-05-17": 290.15}
        weather = {
            "2024-05-15": forcing(),
            "2024-05-16": forcing(),
            "2024-05-17": forcing(),
        }
        return {"lake": 1, "station": 1, "lat": 61, "water": water, "weather": weather}

    def run_trajectory(self, lake):
        with (
            patch(
                "tools.bite_research.water_temperature.validate.syke_observations",
                return_value=lake["water"],
            ),
            patch(
                "tools.bite_research.water_temperature.validate.power_forcings",
                return_value=lake["weather"],
            ),
        ):
            return trajectory(lake, 2024, Parameters())

    def test_future_water_measurements_never_change_model_predictions(self):
        lake = self.lake()
        original = self.run_trajectory(lake)
        lake["water"]["2024-05-16"] = 310.15
        lake["water"]["2024-05-17"] = 275.15
        changed = self.run_trajectory(lake)
        self.assertEqual([r["model_k"] for r in original], [r["model_k"] for r in changed])
        self.assertNotEqual([r["observed_k"] for r in original], [r["observed_k"] for r in changed])

    def test_gap_stops_trajectory_even_when_later_water_is_available(self):
        lake = self.lake()
        del lake["weather"]["2024-05-16"]
        rows = self.run_trajectory(lake)
        self.assertEqual([r["day"] for r in rows], ["2024-05-16"])

    def test_target_day_weather_is_not_used(self):
        lake = self.lake()
        original = self.run_trajectory(lake)
        lake["weather"]["2024-05-16"] = forcing(air_temperature_k=310)
        changed = self.run_trajectory(lake)
        self.assertEqual(original[0]["model_k"], changed[0]["model_k"])
        self.assertNotEqual(original[1]["model_k"], changed[1]["model_k"])

    def test_delayed_operational_mode_never_reads_future_weather_or_water(self):
        weather = {(date(2025, 6, 1) + timedelta(days=i)).isoformat(): forcing() for i in range(30)}
        first = predict(weather, date(2025, 7, 1), Parameters())
        for i in range(23, 30):
            weather[(date(2025, 6, 1) + timedelta(days=i)).isoformat()] = forcing(
                air_temperature_k=320
            )
        self.assertEqual(first, predict(weather, date(2025, 7, 1), Parameters()))
        del weather["2025-06-23"]
        self.assertEqual(
            predict(weather, date(2025, 7, 1), Parameters())["reason"], "missing_forcing"
        )

    def test_shared_backend_fixtures_and_exported_profile_match_python(self):
        import hashlib

        root = Path(__file__).resolve().parents[3]
        raw = (root / "backend/resources/data/water_temperature.json").read_bytes()
        profile = json.loads(raw)
        fixture = json.loads(
            (root / "backend/tests/Fixtures/water-temperature-model.json").read_bytes()
        )
        self.assertEqual(hashlib.sha256(raw).hexdigest(), fixture["profile_sha256"])
        parameters = Parameters(**profile["parameters"])
        for case in fixture["step_cases"]:
            actual = advance(
                case["initial_k"], Forcing(**case["forcing"]), parameters
            ).temperature_k
            if case["expected_k"] is None:
                self.assertIsNone(actual)
            else:
                self.assertAlmostEqual(actual, case["expected_k"], places=9)
        weather = {key: Forcing(**value) for key, value in fixture["rolling"]["weather"].items()}
        predicted = predict(weather, date.fromisoformat(fixture["rolling"]["target"]), parameters)
        alpha = profile["validation"]["energy_branch_weight"]
        self.assertAlmostEqual(
            alpha * predicted["temperature_k"]
            + (1 - alpha) * predicted["air_state_k"]
            + profile["bias_correction_k"],
            fixture["rolling"]["expected_k"],
            places=9,
        )


if __name__ == "__main__":
    unittest.main()

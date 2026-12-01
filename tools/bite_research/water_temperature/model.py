"""Open-water mixed-layer heat budget; not a temperature-at-fishing-depth model.

The bulk aerodynamic formulation follows the energy balance used by lake models.
This deliberately small research model is NOT an implementation of FLake. It has
no thermocline, inflows, snow or ice thermodynamics. Leaving its domain yields an
explicit missing result, rather than a clamped, apparently measured temperature.
"""

from dataclasses import dataclass
from math import exp, isfinite

VERSION = "mixed-layer-energy/v1"
WATER_HEAT_CAPACITY = 4_186_000.0  # J m-3 K-1
STEFAN_BOLTZMANN = 5.670374419e-8


def bounded(name: str, value: float, lower: float, upper: float) -> None:
    if isinstance(value, bool) or not isfinite(value) or not lower <= value <= upper:
        raise ValueError(f"Invalid {name}")


@dataclass(frozen=True)
class Forcing:
    """Interval means in SI units; pressure is at the surface, not sea level."""

    air_temperature_k: float
    relative_humidity: float
    wind_10m_m_s: float
    surface_pressure_pa: float
    shortwave_down_w_m2: float
    longwave_down_w_m2: float
    duration_s: float = 86400.0

    def __post_init__(self) -> None:
        for name, lo, hi in (
            ("air_temperature_k", 193.15, 333.15),
            ("relative_humidity", 0, 1),
            ("wind_10m_m_s", 0, 75),
            ("surface_pressure_pa", 30_000, 110_000),
            ("shortwave_down_w_m2", 0, 1400),
            ("longwave_down_w_m2", 0, 800),
            ("duration_s", 1, 86400),
        ):
            bounded(name, getattr(self, name), lo, hi)


@dataclass(frozen=True)
class Parameters:
    """Effective mixed depth is a parameter, never a measured lake mean depth."""

    mixed_depth_m: float = 2.0
    exchange_coefficient: float = 0.0013
    albedo: float = 0.07
    emissivity: float = 0.97

    def __post_init__(self) -> None:
        for name, lo, hi in (
            ("mixed_depth_m", 0.25, 30),
            ("exchange_coefficient", 0.0001, 0.01),
            ("albedo", 0, 1),
            ("emissivity", 0, 1),
        ):
            bounded(name, getattr(self, name), lo, hi)


@dataclass(frozen=True)
class Step:
    temperature_k: float | None
    reason: str | None
    energy_change_j_m2: float | None


def vapour_pressure(temperature_k: float) -> float:
    c = temperature_k - 273.15
    return 611.2 * exp(17.67 * c / (c + 243.5))


def net_flux(temperature_k: float, forcing: Forcing, parameters: Parameters) -> float:
    """Heat into water in W m-2 (radiative + sensible + latent)."""
    bounded("water_temperature_k", temperature_k, 273.15, 313.15)
    pressure = forcing.surface_pressure_pa
    vapour_air = forcing.relative_humidity * vapour_pressure(forcing.air_temperature_k)
    vapour_water = vapour_pressure(temperature_k)
    q_air = 0.622 * vapour_air / (pressure - 0.378 * vapour_air)
    q_water = 0.622 * vapour_water / (pressure - 0.378 * vapour_water)
    air_density = pressure / (287.05 * forcing.air_temperature_k)
    exchange = air_density * parameters.exchange_coefficient * forcing.wind_10m_m_s
    sensible = exchange * 1005 * (forcing.air_temperature_k - temperature_k)
    latent = exchange * 2_450_000 * (q_air - q_water)
    radiation = (1 - parameters.albedo) * forcing.shortwave_down_w_m2 + parameters.emissivity * (
        forcing.longwave_down_w_m2 - STEFAN_BOLTZMANN * temperature_k**4
    )
    return radiation + sensible + latent


def advance(temperature_k: float, forcing: Forcing, parameters: Parameters) -> Step:
    """Integrate in <=300 s steps, including the final fractional step.

    The external forcing is held constant over its declared averaging interval.
    At freezing the model stops: ice would require a different energy balance.
    """
    bounded("initial_temperature_k", temperature_k, 273.15, 313.15)
    initial = temperature_k
    remaining = forcing.duration_s
    capacity = WATER_HEAT_CAPACITY * parameters.mixed_depth_m
    while remaining > 0:
        duration = min(300.0, remaining)
        temperature_k += net_flux(temperature_k, forcing, parameters) * duration / capacity
        if temperature_k < 273.15:
            return Step(None, "ice_model_required", None)
        if temperature_k > 313.15:
            return Step(None, "outside_open_water_domain", None)
        remaining -= duration
    return Step(temperature_k, None, (temperature_k - initial) * capacity)

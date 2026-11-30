"""Feature engineering: weather, seasonal, temporal, biological and spatial factors.

Each feature declares its family, kind, unit and the covariate statuses it accepts. A missing
or disallowed value stays ``None``; the row is then excluded from comparisons involving that
feature (baseline and candidate always use the same rows).
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from datetime import date

import numpy as np

from .schema import FITTING_BLOCKERS, Observation, modelling_exposure

DIRECT = ("measured", "reconstructed", "derived")


@dataclass(frozen=True)
class Feature:
    name: str
    family: str  # one of GROUPS
    kind: str  # numeric | cyclic | categorical
    unit: str | None
    covariate: str | None = None
    period: float | None = None
    positive: bool = False
    allowed_statuses: tuple[str, ...] = DIRECT

    def value(self, o: Observation):
        if self.covariate is not None:
            c = o.covariates.get(self.covariate)
            if c is None or c.status not in self.allowed_statuses:
                return None
            if self.kind == "categorical":
                return str(c.value)
            if isinstance(c.value, bool) or not isinstance(c.value, (int, float)):
                return None
            return float(c.value)
        return DERIVED[self.name](o)


def _day_of_year(o):
    return (
        None
        if o.local_date is None
        else float(date.fromisoformat(o.local_date).timetuple().tm_yday)
    )


def _midpoint(o):
    if o.local_start_minute is None:
        return None
    return (o.local_start_minute + o.local_end_minute) / 2


def _latitude(o):
    return o.latitude


DERIVED = {
    "day_of_year": _day_of_year,
    "session_midpoint": _midpoint,
    "latitude": _latitude,
}

# Factor groups agreed with the customer (30.11.2026); each model term belongs to one group.
GROUPS = (
    "meteorology",
    "temperature",
    "seasonality",
    "time",
    "astronomy",
    "hydrology",
    "habitat",
    "population",
    "anthropogenic",
    "method",
)

_PRESSURE_WINDOWS = (3, 6, 12, 24, 48)

FEATURES = {
    f.name: f
    for f in (
        Feature("surface_pressure", "meteorology", "numeric", "Pa", "surface_pressure"),
        *(
            Feature(
                f"pressure_change_{h}h", "meteorology", "numeric", "Pa", f"pressure_change_{h}h"
            )
            for h in _PRESSURE_WINDOWS
        ),
        Feature("wind_speed", "meteorology", "numeric", "m/s", "wind_speed"),
        Feature("cloud_cover", "meteorology", "numeric", "1", "cloud_cover"),
        Feature("precipitation", "meteorology", "numeric", "m", "precipitation"),
        Feature("water_temperature", "temperature", "numeric", "K", "water_temperature"),
        Feature("air_temperature", "temperature", "numeric", "K", "air_temperature"),
        Feature(
            "air_temperature_change_24h",
            "temperature",
            "numeric",
            "K",
            "air_temperature_change_24h",
        ),
        Feature("day_length", "seasonality", "numeric", "s", "day_length", positive=True),
        Feature("day_of_year", "seasonality", "cyclic", "d", period=365.25),
        Feature("session_midpoint", "time", "cyclic", "min", period=1440.0),
        Feature("solar_elevation_midpoint", "time", "numeric", "deg", "solar_elevation_midpoint"),
        Feature("daily_period", "time", "categorical", None, "daily_period"),
        Feature(
            "moon_illuminated_fraction", "astronomy", "numeric", "1", "moon_illuminated_fraction"
        ),
        Feature("snow_thickness", "hydrology", "numeric", "m", "snow_thickness"),
        Feature("ice_thickness", "hydrology", "numeric", "m", "ice_thickness", positive=True),
        Feature("secchi_depth", "hydrology", "numeric", "m", "secchi_depth", positive=True),
        Feature(
            "bottom_oxygen_saturation", "hydrology", "numeric", "1", "bottom_oxygen_saturation"
        ),
        Feature("latitude", "habitat", "numeric", "deg"),
        Feature(
            "pike_density",
            "population",
            "numeric",
            "1/m2",
            "pike_density",
            positive=True,
            allowed_statuses=DIRECT + ("estimated_by_source",),
        ),
        Feature(
            "gillnet_reference_npue",
            "population",
            "numeric",
            "1/net",
            "gillnet_reference_npue",
            positive=True,
        ),
        Feature("prior_dates_captures", "anthropogenic", "numeric", "1", "prior_dates_captures"),
        Feature("boat", "method", "categorical", None, "boat"),
        Feature("bait", "method", "categorical", None, "bait"),
    )
}

# Every parameter the customer listed, mapped to an engine feature or to the source it needs.
# ``None`` means no source is connected yet; nothing is substituted for it.
FACTOR_CATALOGUE = {
    "meteorology": {
        "pressure": "surface_pressure",
        **{f"pressure_change_{h}h": f"pressure_change_{h}h" for h in _PRESSURE_WINDOWS},
        "wind": "wind_speed",
        "precipitation": "precipitation",
        "cloud_cover": "cloud_cover",
    },
    "temperature": {
        "water_temperature": "water_temperature",
        "air_temperature": "air_temperature",
        "temperature_dynamics": "air_temperature_change_24h",
        "thermal_stratification": None,
    },
    "seasonality": {
        "spawning": None,
        "post_spawning": None,
        "overwintering": None,
        "day_length": "day_length",
        "day_of_year": "day_of_year",
    },
    "time": {
        "solar_elevation": "solar_elevation_midpoint",
        "sunrise": None,
        "sunset": None,
        "time_of_day": "session_midpoint",
        "daily_period": "daily_period",
    },
    "astronomy": {
        "moon_phase": "moon_illuminated_fraction",
        "illumination": None,
        "moon_position": None,
    },
    "hydrology": {
        "current": None,
        "water_level": None,
        "oxygen": "bottom_oxygen_saturation",
        "transparency": "secchi_depth",
        "salinity": None,
        "ice_thickness": "ice_thickness",
        "snow_on_ice": "snow_thickness",
    },
    "habitat": {
        "depth": None,
        "bottom_relief": None,
        "vegetation": None,
        "waterbody_type": None,
        "latitude": "latitude",
    },
    "population": {
        "density": "pike_density",
        "survey_abundance": "gillnet_reference_npue",
        "age_structure": None,
        "forage_base": None,
    },
    "anthropogenic": {
        "fishing_pressure": None,
        "previous_captures": "prior_dates_captures",
        "pollution": None,
    },
    "method": {
        "tackle": "boat",
        "bait": "bait",
        "duration": "effort offset",
        "angler_experience": "angler random effect",
    },
}


@dataclass
class Frame:
    """Model-ready rows with identical membership for baseline and candidate."""

    y: np.ndarray
    offset: np.ndarray
    values: dict[str, np.ndarray]
    groups: dict[str, np.ndarray]
    order: np.ndarray  # sortable ISO date strings for forward-chaining time splits
    effort_unit: str
    observation_ids: list[str]

    def subset(self, index):
        index = np.asarray(index)
        return Frame(
            y=self.y[index],
            offset=self.offset[index],
            values={k: v[index] for k, v in self.values.items()},
            groups={k: v[index] for k, v in self.groups.items()},
            order=self.order[index],
            effort_unit=self.effort_unit,
            observation_ids=[self.observation_ids[i] for i in index],
        )

    def __len__(self):
        return len(self.y)


def build_frame(observations, feature_names, study_groups):
    """Complete-case frame over angling sessions with row-measured effort.

    Returns (frame, exclusions) where exclusions counts why rows were left out.
    """
    features = [FEATURES[n] for n in feature_names]
    rows, excluded = [], {}

    def skip(reason):
        excluded[reason] = excluded.get(reason, 0) + 1

    units = set()
    for o in observations:
        if o.evidence_kind != "angling_session":
            skip("not_angling_session")
            continue
        blocked = sorted(FITTING_BLOCKERS & set(o.blockers))
        if blocked:
            skip(f"blocked_{blocked[0]}")
            continue
        exposure = modelling_exposure(o)
        if exposure is None:
            skip(f"effort_{o.effort_basis}")
            continue
        values = {}
        for f in features:
            v = f.value(o)
            if v is None:
                break
            values[f.name] = v
        else:
            rows.append((o, exposure, values))
            units.add(o.effort_unit)
            continue
        skip("feature_missing_or_disallowed_status")
    if len(units) > 1:
        raise ValueError("Mixed effort units cannot share one exposure offset")
    if not rows:
        return None, excluded
    frame = Frame(
        y=np.array([float(o.catch_count) for o, _, _ in rows]),
        offset=np.log(np.array([e for _, e, _ in rows])),
        values={
            f.name: np.array(
                [v[f.name] for _, _, v in rows], dtype=object if f.kind == "categorical" else float
            )
            for f in features
        },
        groups={
            "waterbody": np.array([o.waterbody_key for o, _, _ in rows]),
            "region": np.array([o.country for o, _, _ in rows]),
            "source": np.array([study_groups[o.source_id] for o, _, _ in rows]),
            "date": np.array([o.local_date or "" for o, _, _ in rows]),
            "angler": np.array([o.clusters.get("angler", "") for o, _, _ in rows]),
            "species": np.array([o.scientific_name for o, _, _ in rows]),
            "year": np.array([(o.local_date or "")[:4] for o, _, _ in rows]),
        },
        order=np.array([o.local_date or "" for o, _, _ in rows]),
        effort_unit=units.pop(),
        observation_ids=[o.observation_id for o, _, _ in rows],
    )
    return frame, excluded


def describe_feature(name):
    f = FEATURES[name]
    return {
        "name": f.name,
        "group": f.family,
        "kind": f.kind,
        "unit": f.unit,
        "period": f.period,
        "allowed_statuses": list(f.allowed_statuses),
    }


def cyclic_columns(x, period):
    angle = 2 * math.pi * np.asarray(x, dtype=float) / period
    return np.column_stack([np.sin(angle), np.cos(angle)])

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
    family: str  # weather | seasonal | temporal | biological | spatial | limnology | gear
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

FEATURES = {
    f.name: f
    for f in (
        Feature("water_temperature", "weather", "numeric", "K", "water_temperature"),
        Feature("air_temperature", "weather", "numeric", "K", "air_temperature"),
        Feature("surface_pressure", "weather", "numeric", "Pa", "surface_pressure"),
        Feature("pressure_change_24h", "weather", "numeric", "Pa", "pressure_change_24h"),
        Feature("wind_speed", "weather", "numeric", "m/s", "wind_speed"),
        Feature("cloud_cover", "weather", "numeric", "1", "cloud_cover"),
        Feature("precipitation", "weather", "numeric", "m", "precipitation"),
        Feature(
            "moon_illuminated_fraction", "weather", "numeric", "1", "moon_illuminated_fraction"
        ),
        Feature("day_length", "seasonal", "numeric", "s", "day_length", positive=True),
        Feature("day_of_year", "seasonal", "cyclic", "d", period=365.25),
        Feature("session_midpoint", "temporal", "cyclic", "min", period=1440.0),
        Feature(
            "solar_elevation_midpoint", "temporal", "numeric", "deg", "solar_elevation_midpoint"
        ),
        Feature("daily_period", "temporal", "categorical", None, "daily_period"),
        Feature(
            "pike_density",
            "biological",
            "numeric",
            "1/m2",
            "pike_density",
            positive=True,
            allowed_statuses=DIRECT + ("estimated_by_source",),
        ),
        Feature(
            "gillnet_reference_npue",
            "biological",
            "numeric",
            "1/net",
            "gillnet_reference_npue",
            positive=True,
        ),
        Feature("prior_dates_captures", "biological", "numeric", "1", "prior_dates_captures"),
        Feature("snow_thickness", "limnology", "numeric", "m", "snow_thickness"),
        Feature("ice_thickness", "limnology", "numeric", "m", "ice_thickness", positive=True),
        Feature("secchi_depth", "limnology", "numeric", "m", "secchi_depth", positive=True),
        Feature(
            "bottom_oxygen_saturation", "limnology", "numeric", "1", "bottom_oxygen_saturation"
        ),
        Feature("latitude", "spatial", "numeric", "deg"),
        Feature("boat", "gear", "categorical", None, "boat"),
        Feature("bait", "gear", "categorical", None, "bait"),
    )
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
        "family": f.family,
        "kind": f.kind,
        "unit": f.unit,
        "period": f.period,
        "allowed_statuses": list(f.allowed_statuses),
    }


def cyclic_columns(x, period):
    angle = 2 * math.pi * np.asarray(x, dtype=float) / period
    return np.column_stack([np.sin(angle), np.cos(angle)])

"""Unified analytical observation schema shared by every discovery dataset adapter.

Three evidence kinds are never mixed in one model response:

* ``presence`` — the species was recorded at a place and time; no effort, no count.
* ``population_survey`` — standardised scientific sampling (nets, electrofishing) that
  describes relative abundance, not angling success.
* ``angling_session`` — rod-and-line fishing with a count outcome (zeros kept) and effort.

Values are stored in base units (seconds, kelvin, metres, square metres). Unknown values stay
``None``; adapters never substitute zero or a typical value for a missing measurement.
"""

from __future__ import annotations

import math
import re
import uuid
from dataclasses import dataclass, field

SCHEMA_VERSION = "fishtactix.discovery-observation/v1"
NAMESPACE = uuid.UUID("5b8f6f63-3c55-4c63-9a52-2bdf2f8a1d10")

EVIDENCE_KINDS = ("presence", "population_survey", "angling_session")
METHODS = (
    "rod_and_line",
    "ice_angling",
    "capture_recapture_angling",
    "gillnet",
    "electrofishing",
    "unspecified",
)
EFFORT_BASES = ("row_measured", "protocol_declared", "unresolved", "none")
EFFORT_UNITS = ("seconds", "casts", "net_metre_seconds")
LOCATION_STATUSES = ("unknown", "source_coordinates", "waterbody_reference_point")
COVARIATE_STATUSES = (
    "measured",
    "estimated_by_source",
    "unresolved_by_source",
    "reconstructed",
    "derived",
)

# Review findings that forbid fitting outcome models until a reviewer resolves them.
FITTING_BLOCKERS = frozenset({"effort_denominator_unresolved", "design_discrepancy_unresolved"})

_DATE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
_COUNTRY = re.compile(r"^[A-Z]{2}$")


@dataclass(frozen=True)
class Covariate:
    """One explanatory value with its unit and how it was obtained."""

    value: float | str | bool
    unit: str | None
    status: str
    provenance: str

    def __post_init__(self):
        if self.status not in COVARIATE_STATUSES:
            raise ValueError(f"Unknown covariate status: {self.status}")
        if not self.provenance:
            raise ValueError("Covariate provenance required")
        if isinstance(self.value, float) and not math.isfinite(self.value):
            raise ValueError("Covariate value must be finite")
        if isinstance(self.value, (int, float)) and not isinstance(self.value, bool):
            if self.unit is None:
                raise ValueError("Numeric covariate requires a unit ('1' for dimensionless)")

    def to_dict(self):
        return {
            "value": self.value,
            "unit": self.unit,
            "status": self.status,
            "provenance": self.provenance,
        }


@dataclass(frozen=True)
class Observation:
    """One row of the unified analytical schema."""

    source_id: str
    source_key: str
    evidence_kind: str
    scientific_name: str
    country: str
    waterbody_key: str
    method: str
    local_date: str | None = None
    local_start_minute: int | None = None
    local_end_minute: int | None = None
    timezone: str | None = None
    latitude: float | None = None
    longitude: float | None = None
    location_status: str = "unknown"
    site_key: str | None = None
    sampling_stratum: str | None = None
    catch_count: int | None = None
    effort: float | None = None
    effort_unit: str | None = None
    effort_basis: str = "none"
    clusters: dict[str, str] = field(default_factory=dict)
    covariates: dict[str, Covariate] = field(default_factory=dict)
    measures: dict[str, float] = field(default_factory=dict)
    blockers: tuple[str, ...] = ()

    def __post_init__(self):
        validate(self)

    @property
    def observation_id(self) -> str:
        return observation_id(self.source_id, self.source_key)

    @property
    def zero_catch(self) -> bool | None:
        return None if self.catch_count is None else self.catch_count == 0

    def to_dict(self):
        return {
            "schema": SCHEMA_VERSION,
            "observation_id": self.observation_id,
            "source_id": self.source_id,
            "source_key": self.source_key,
            "evidence_kind": self.evidence_kind,
            "scientific_name": self.scientific_name,
            "country": self.country,
            "waterbody_key": self.waterbody_key,
            "site_key": self.site_key,
            "method": self.method,
            "sampling_stratum": self.sampling_stratum,
            "local_date": self.local_date,
            "local_start_minute": self.local_start_minute,
            "local_end_minute": self.local_end_minute,
            "timezone": self.timezone,
            "latitude": self.latitude,
            "longitude": self.longitude,
            "location_status": self.location_status,
            "catch_count": self.catch_count,
            "zero_catch": self.zero_catch,
            "effort": self.effort,
            "effort_unit": self.effort_unit,
            "effort_basis": self.effort_basis,
            "clusters": dict(sorted(self.clusters.items())),
            "covariates": {k: v.to_dict() for k, v in sorted(self.covariates.items())},
            "measures": dict(sorted(self.measures.items())),
            "blockers": list(self.blockers),
        }


def observation_id(source_id: str, source_key: str) -> str:
    """Deterministic identifier: rebuilding the store never renames an observation."""
    return str(uuid.uuid5(NAMESPACE, f"{source_id}\x1f{source_key}"))


def _finite(value, name):
    if value is None:
        return
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
        raise ValueError(f"{name} must be a finite number")


def validate(o: Observation) -> None:
    for name in ("source_id", "source_key", "scientific_name", "waterbody_key"):
        if not getattr(o, name):
            raise ValueError(f"{name} required")
    if o.evidence_kind not in EVIDENCE_KINDS:
        raise ValueError(f"Unknown evidence kind: {o.evidence_kind}")
    if o.method not in METHODS:
        raise ValueError(f"Unknown method: {o.method}")
    if not _COUNTRY.match(o.country):
        raise ValueError("Country must be an ISO 3166-1 alpha-2 code")
    if o.local_date is not None and not _DATE.match(o.local_date):
        raise ValueError("local_date must be YYYY-MM-DD")
    for name in ("local_start_minute", "local_end_minute"):
        v = getattr(o, name)
        if v is not None and (isinstance(v, bool) or not isinstance(v, int) or not 0 <= v <= 1440):
            raise ValueError(f"{name} must be an integer minute of the day")
    if (o.local_start_minute is None) != (o.local_end_minute is None):
        raise ValueError("Start and end minute must be known together")
    if o.local_start_minute is not None and o.local_end_minute < o.local_start_minute:
        raise ValueError("Session cannot end before it starts")
    if o.location_status not in LOCATION_STATUSES:
        raise ValueError("Unknown location status")
    if (o.latitude is None) != (o.longitude is None):
        raise ValueError("Latitude and longitude must be known together")
    if o.latitude is None and o.location_status != "unknown":
        raise ValueError("Known location status requires coordinates")
    if o.latitude is not None:
        _finite(o.latitude, "latitude")
        _finite(o.longitude, "longitude")
        if not (-90 <= o.latitude <= 90 and -180 <= o.longitude <= 180):
            raise ValueError("Coordinates out of range")
        if o.location_status == "unknown":
            raise ValueError("Coordinates require a location status")
    if o.catch_count is not None and (
        isinstance(o.catch_count, bool) or not isinstance(o.catch_count, int) or o.catch_count < 0
    ):
        raise ValueError("catch_count must be a non-negative integer")
    _finite(o.effort, "effort")
    if o.effort is not None and o.effort <= 0:
        raise ValueError("Effort must be positive when known")
    if (o.effort is None) != (o.effort_unit is None):
        raise ValueError("Effort value and unit must be known together")
    if o.effort_unit is not None and o.effort_unit not in EFFORT_UNITS:
        raise ValueError("Unknown effort unit")
    if o.effort_basis not in EFFORT_BASES:
        raise ValueError("Unknown effort basis")
    if (o.effort is None) != (o.effort_basis == "none"):
        raise ValueError("Effort basis 'none' exactly when effort is unknown")
    if o.evidence_kind == "presence" and (o.catch_count is not None or o.effort is not None):
        raise ValueError("Presence evidence carries no count or effort")
    if o.evidence_kind == "angling_session":
        if o.catch_count is None:
            raise ValueError("Angling session requires a catch count (zero allowed)")
        if o.method not in ("rod_and_line", "ice_angling", "capture_recapture_angling"):
            raise ValueError("Angling session requires an angling method")
    if o.evidence_kind == "population_survey" and o.method in ("rod_and_line", "ice_angling"):
        raise ValueError("Population surveys use a survey method")
    for key, value in o.measures.items():
        _finite(value, f"measure {key}")
    for key, value in o.clusters.items():
        if not key or not isinstance(value, str) or not value:
            raise ValueError("Cluster keys and values must be non-empty strings")
    for blocker in o.blockers:
        if not blocker or not re.match(r"^[a-z0-9_]+$", blocker):
            raise ValueError("Blockers are snake_case codes")


def modelling_exposure(o: Observation) -> float | None:
    """Exposure usable as a model offset: only row-measured effort qualifies."""
    if o.evidence_kind != "angling_session" or o.effort_basis != "row_measured":
        return None
    if FITTING_BLOCKERS & set(o.blockers):
        return None
    return o.effort

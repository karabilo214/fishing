"""Common provenance-aware fact input for phone, provider APIs, depth maps and photos."""

from dataclasses import dataclass
from datetime import datetime

from ..validation_data import finite

FIELD_UNITS = {
    "water_temperature": "K",
    "fishing_depth_m": "m",
    "mapped_depth_min_m": "m",
    "mapped_depth_max_m": "m",
    "dissolved_oxygen": "kg/m3",
    "oxygen_supply_kg_s": "kg/s",
    "oxygen_demand_kg_s": "kg/s",
    "vegetation_fraction": "1",
}

PHOTO_FIELDS = {
    "vegetation_present",
    "vegetation_fraction",
    "shoreline_shade",
    "habitat_structure",
    "shore_type",
    "surface_state",
    "visible_substrate",
}


@dataclass(frozen=True)
class ConditionFact:
    field: str
    value: float | str | bool | None
    unit: str | None
    source_id: str
    source_kind: str
    observed_at: str
    valid_at: str
    reliability: float
    scope: str

    def __post_init__(self):
        if self.field.lower() in {"lat", "lon", "latitude", "longitude", "gps", "coordinates"}:
            raise ValueError("Private position must be resolved outside the model snapshot")
        if (
            not self.source_id
            or not self.scope
            or self.source_kind
            not in {"phone", "weather_api", "hydro_api", "depth_map", "biology", "photo", "manual"}
        ):
            raise ValueError("Known source, scope and type required")
        if not finite(self.reliability) or not 0 <= self.reliability <= 1:
            raise ValueError("Source reliability must be in [0,1]")
        for stamp in (self.observed_at, self.valid_at):
            if datetime.fromisoformat(stamp).tzinfo is None:
                raise ValueError("Timezone-aware source timestamps required")
        if self.source_kind == "photo" and self.field not in PHOTO_FIELDS:
            raise ValueError("Photo cannot supply an unobserved physical or biological measurement")
        if type(self.value) in (int, float) and (not finite(self.value) or self.unit is None):
            raise ValueError("Finite measured value and declared units required")
        if (
            self.value is not None
            and self.field in FIELD_UNITS
            and self.unit != FIELD_UNITS[self.field]
        ):
            raise ValueError("Provider values must be normalized to the declared base unit")
        if self.field == "fishing_depth_m" and self.scope != "measured_fishing_point":
            raise ValueError("Lake-average or mapped depth must retain its own scope")


def condition_snapshot(facts):
    """Retain alternatives and shared-source lineage; never count duplicate reports twice."""
    if len({datetime.fromisoformat(f.valid_at) for f in facts}) > 1:
        raise ValueError("A condition snapshot must have one target instant")
    seen, candidates = set(), {}
    for fact in facts:
        key = (fact.field, fact.source_id, fact.observed_at, fact.valid_at, fact.scope)
        if key in seen:
            raise ValueError("Duplicate same-source fact")
        seen.add(key)
        candidates.setdefault(fact.field, []).append(fact)
    selected, metadata = {}, {}
    for field, values in candidates.items():
        known = [value for value in values if value.value is not None]
        if not known:
            continue
        # Select one observation per field; retain lineage for audit and future calibration.
        winner = max(
            known,
            key=lambda value: (
                value.reliability,
                datetime.fromisoformat(value.observed_at),
                value.source_id,
            ),
        )
        selected[field] = winner.value
        metadata[field] = {
            "source_id": winner.source_id,
            "source_kind": winner.source_kind,
            "unit": winner.unit,
            "observed_at": winner.observed_at,
            "valid_at": winner.valid_at,
            "reliability": winner.reliability,
            "scope": winner.scope,
            "alternative_source_ids": sorted({v.source_id for v in known if v != winner}),
        }
    return {
        "features": selected,
        "provenance": metadata,
        "provided_facts": len(facts),
        "known_fields": len(selected),
    }

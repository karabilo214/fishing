"""Source-based biological correspondence functions with an explicit unknown state."""

import json
from pathlib import Path

from ..group_training import digest
from ..validation_data import finite

PROFILE_PATH = Path(__file__).with_name("biology_profiles.json")
COMPONENTS = (
    "temperature",
    "oxygen",
    "reproductive_phase",
    "growth_metabolism",
    "habitat_depth",
    "feeding_depth",
    "food_base",
    "daily_behavior",
    "current",
    "vegetation",
)


def correspondence(definition, facts):
    """Return [0,1] matching biological needs, not an activity weight or event likelihood."""
    if not definition or not definition.get("source"):
        return {"value": None, "missing": ["source_biological_parameters"], "inputs": []}
    kind = definition["kind"]
    fields = definition.get("fields", [definition.get("field")])
    if kind == "all":
        fields = [
            field
            for component in definition["components"]
            for field in component.get("fields", [component.get("field")])
        ]
    if any(field is None or field not in facts or facts[field] is None for field in fields):
        return {
            "value": None,
            "missing": [f for f in fields if f not in facts or facts.get(f) is None],
            "inputs": fields,
            "source": definition["source"],
        }
    values = [facts[field] for field in fields]
    if kind == "range":
        (value,) = values
        lo, hi = definition["preferred_range"]
        if not all(finite(v) for v in (value, lo, hi)) or lo >= hi:
            raise ValueError("Finite compatible-unit biological range required")
        score = float(lo <= value <= hi)
    elif kind == "smooth_range":
        import math

        (value,) = values
        lo, hi = definition["preferred_range"]
        width = definition["width"]
        if not all(finite(v) for v in (value, lo, hi, width)) or lo >= hi or width <= 0:
            raise ValueError("Source range and positive width required")
        distance = max(lo - value, value - hi, 0)
        score = math.exp(-0.5 * (distance / width) ** 2)
    elif kind == "growth":
        import math

        (age,) = values
        k = definition["growth_k_per_year"]
        if not finite(age) or age < 0 or not finite(k) or k <= 0:
            raise ValueError("Nonnegative age and source growth K required")
        score = math.exp(-k * age)
    elif kind == "fraction":
        (value,) = values
        if not finite(value) or not 0 <= value <= 1:
            raise ValueError("Observed fraction required")
        score = value if definition.get("preferred_present", True) else 1 - value
    elif kind == "optimum":
        (value,) = values
        optimum, width = definition["optimum"], definition["width"]
        if not all(finite(v) for v in (value, optimum, width)) or width <= 0:
            raise ValueError("Source optimum and positive source width required")
        import math

        score = math.exp(-0.5 * ((value - optimum) / width) ** 2)
    elif kind == "supply_demand":
        supply, demand = values
        if not finite(supply) or not finite(demand) or supply < 0 or demand <= 0:
            raise ValueError("Supply and demand require the same units and positive demand")
        if definition.get("supply_unit") != definition.get("demand_unit") or not definition.get(
            "supply_unit"
        ):
            raise ValueError(
                "Supply and demand units must match; oxygen consumption is not concentration"
            )
        score = min(1.0, supply / demand)
    elif kind == "category":
        (value,) = values
        score = float(value in definition["preferred"])
    elif kind == "food_overlap":
        (available,) = values
        if not isinstance(available, (list, tuple, set)):
            raise ValueError("Observed food categories required")
        preferred = set(definition["preferred"])
        if not preferred:
            raise ValueError("Source food categories required")
        score = len(preferred & set(available)) / len(preferred)
    elif kind == "all":
        parts = [correspondence(d, facts) for d in definition["components"]]
        if any(p["value"] is None for p in parts):
            return {
                "value": None,
                "missing": [v for p in parts for v in p.get("missing", [])],
                "inputs": fields,
                "source": definition["source"],
            }
        score = min(p["value"] for p in parts)
    else:
        raise ValueError("Unknown biological correspondence function")
    return {
        "value": float(score),
        "missing": [],
        "inputs": fields,
        "source": definition["source"],
        "scope": definition.get("scope", "source_specific_biological_correspondence"),
    }


class BiologicalEngine:
    def __init__(self, path=PROFILE_PATH, definitions=None):
        self.extra_definitions = definitions or {}
        payload = json.loads(Path(path).read_text())
        if payload["format"] != "source-biological-profiles/v1":
            raise ValueError("Unsupported biological profiles")
        self.profiles, self.sha256 = {}, digest(path)
        for profile in payload["profiles"]:
            lo, hi = profile["temperature_environment_range_k"]
            if (
                not finite(lo)
                or not finite(hi)
                or lo >= hi
                or not profile["source"].startswith("https://")
            ):
                raise ValueError("Source and valid temperature units/range required")
            if (
                profile["range_role"]
                != "reported_environment_range_not_feeding_optimum_or_hard_tolerance"
            ):
                raise ValueError("Environmental range cannot silently become feeding optimum")
            self.profiles[profile["species"]] = profile

    def definitions(self, species):
        profile = self.profiles.get(species)
        if profile is None:
            return dict(self.extra_definitions.get(species, {}))
        source = profile["source"]
        definitions = {**self.extra_definitions.get(species, {}), **profile.get("functions", {})}
        definitions.setdefault(
            "temperature",
            {
                "kind": "range",
                "field": "water_temperature",
                "preferred_range": profile["temperature_environment_range_k"],
                "unit": "K",
                "source": source,
                "scope": profile["range_role"],
            },
        )
        if profile.get("vegetated_habitat"):
            definitions.setdefault(
                "vegetation",
                {
                    "kind": "category",
                    "field": "vegetation_present",
                    "preferred": [True],
                    "source": source,
                },
            )
        if profile.get("quiet_water_habitat"):
            definitions.setdefault(
                "current",
                {
                    "kind": "category",
                    "field": "current_class",
                    "preferred": ["still", "slow"],
                    "source": source,
                },
            )
        if profile.get("feeding_phase"):
            definitions.setdefault(
                "daily_behavior",
                {
                    "kind": "category",
                    "field": "verified_solar_phase",
                    "preferred": ["dawn", "day", "dusk"],
                    "source": source,
                },
            )
        return definitions

    def assess(self, row):
        definitions = self.definitions(row["species"].split("/", 1)[-1])
        components = {}
        for name in COMPONENTS:
            try:
                components[name] = correspondence(definitions.get(name), row["features"])
            except ValueError as error:
                components[name] = {
                    "value": None,
                    "missing": ["invalid_component_input"],
                    "reason": str(error),
                    "inputs": [],
                }
        features = {
            name: value["value"] for name, value in components.items() if value["value"] is not None
        }
        return {
            "features": features,
            "components": components,
            "sources": sorted({v["source"] for v in components.values() if v["value"] is not None}),
            "missing": [name for name, value in components.items() if value["value"] is None],
            "coverage": len(features) / len(COMPONENTS),
            "profile_sha256": self.sha256,
        }

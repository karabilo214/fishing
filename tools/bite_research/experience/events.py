"""Event features require complete, past, explicitly sourced hourly intervals."""

import math
from datetime import UTC, datetime, timedelta

from .seeds import POLICY


def derive_events(rows, now, policy=None):
    policy = POLICY if policy is None else policy
    if now.tzinfo is None:
        raise ValueError("UTC-aware target required")
    target = now.astimezone(UTC).replace(minute=0, second=0, microsecond=0)
    hours, conflicts = {}, set()
    for row in rows:
        end = datetime.fromisoformat(row["end"].replace("Z", "+00:00"))
        if end.tzinfo is None or row.get("duration_seconds") != 3600 or not row.get("source_ids"):
            raise ValueError("Sourced, timezone-aware hourly intervals required")
        end = end.astimezone(UTC)
        if end > target or end.minute or end.second or end.microsecond:
            continue
        if end in hours and hours[end] != row:
            conflicts.add(end)
        hours[end] = row
    for end in conflicts:
        hours.pop(end)
    facts, missing = {}, []
    lower_bound = None

    def value(end, key, lower, upper):
        v = hours.get(end, {}).get(key)
        return (
            v
            if isinstance(v, (int, float))
            and not isinstance(v, bool)
            and math.isfinite(v)
            and lower <= v <= upper
            else None
        )

    rain = value(target, "precipitation_m", 0, 0.2)
    duration = 0
    if rain is not None and rain > 0:
        facts["rain_intensity"] = (
            "light"
            if rain < policy["light_rain_upper_m_per_hour"]
            else "moderate"
            if rain <= policy["moderate_rain_upper_m_per_hour"]
            else "heavy"
        )
        end = target
        while (
            value(end, "precipitation_m", 0, 0.2) is not None
            and 0
            < value(end, "precipitation_m", 0, 0.2)
            <= policy["moderate_rain_upper_m_per_hour"]
        ):
            duration += 1
            end -= timedelta(hours=1)
        # Confirmed duration is a lower bound; a missing earlier hour is not dry.
        facts["rain_duration_hours"] = duration
        lower_bound = value(end, "precipitation_m", 0, 0.2) is None
        hot_days = []
        # Three complete 24-hour blocks immediately preceding the rain event.
        for block in range(policy["preceding_hot_days"]):
            values = [
                value(end - timedelta(hours=block * 24 + h), "air_temperature_k", 193.15, 333.15)
                for h in range(24)
            ]
            if any(v is None for v in values):
                break
            hot_days.append(max(values) >= policy["hot_air_k"])
        if (
            len(hot_days) == policy["preceding_hot_days"]
            and value(end, "precipitation_m", 0, 0.2) == 0
        ):
            facts["preceding_hot_days"] = next(
                (i for i, hot in enumerate(hot_days) if not hot), policy["preceding_hot_days"]
            )
        else:
            missing.append("preceding_hot_days")
    else:
        missing.extend(["rain_duration_hours", "preceding_hot_days"])
    water = [
        value(target - timedelta(hours=h), "water_temperature_k", 273.15, 313.15) for h in range(25)
    ]
    if all(v is not None for v in water):
        change = water[0] - water[-1]
        facts["water_temperature_trend"] = (
            "stable"
            if abs(change) <= policy["stable_water_change_k_per_day"]
            else "warming"
            if change > 0
            else "cooling"
        )
        if change <= -policy["rapid_cooling_k_per_day"]:
            facts["water_temperature_change_24h"] = "rapid_cooling"
    else:
        missing.append("water_temperature_trend")
    return {
        "facts": facts,
        "history_target": target.isoformat(),
        "conflicting_hours": len(conflicts),
        "rain_duration_is_lower_bound": lower_bound,
        "missing": sorted(missing),
        "threshold_policy": "experience-event-engineering/v1",
        "thresholds_scientifically_established": False,
    }

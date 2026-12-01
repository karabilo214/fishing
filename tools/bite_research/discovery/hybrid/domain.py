"""Separate malformed measurements from soft extrapolation of valid cold/hot water."""

import math


def bounded(ranges, facts):
    output = dict(facts)
    for key, (lo, hi) in ranges.items():
        value = output.get(key)
        if type(value) in (int, float) and math.isfinite(value):
            output[key] = min(hi, max(lo, value))
    return output


def temperature_factor(ranges, facts):
    value, limits = facts.get("water_temperature"), ranges.get("water_temperature")
    if type(value) not in (int, float) or limits is None:
        return 1.0
    lo, hi = limits
    if hi <= lo:
        return 1.0
    distance = max(lo - value, value - hi, 0.0)
    return (hi - lo) / (hi - lo + distance)


def invalid(facts):
    output = [k for k, v in facts.items() if type(v) in (int, float) and not math.isfinite(v)]
    value = facts.get("water_temperature")
    if value is not None and (type(value) not in (int, float) or not 273.15 <= value <= 313.15):
        output.append("water_temperature")
    return sorted(set(output))


def adjusted_index(value, ranges, facts):
    if value is None or invalid(facts):
        return None
    return min(85.0, max(10.0, value * temperature_factor(ranges, facts)))

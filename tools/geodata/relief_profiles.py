"""Analyse uniformly spaced measurements of bed elevation along a profile."""

from dataclasses import dataclass
from math import isfinite

import numpy as np


@dataclass(frozen=True, slots=True)
class ProfileInterval:
    first: int
    last: int


@dataclass(frozen=True, slots=True)
class SlopeBreak:
    interval: ProfileInterval
    grade_change: float
    minimum_grade_change: float


def slope_breaks(
    elevations_m: np.ndarray, *, spacing_m: float, error_bound_m: float, half_window: int
) -> list[SlopeBreak]:
    """Find changes in grade resolved against elevation error at two scales.

    The outer windows span twice the distance of the inner ones. A reported
    interval consists of consecutive sample centres with a resolved change in
    the same direction at both scales. NaN denotes unsurveyed bed.
    """
    values = _profile(elevations_m, error_bound_m)
    if not isfinite(spacing_m) or spacing_m <= 0 or type(half_window) is not int or half_window < 1:
        raise ValueError("Positive sample spacing and profile window required")
    outer = 2 * half_window
    if values.size <= 2 * outer:
        return []

    centres = values[outer:-outer]
    inner_change = (
        values[outer + half_window : -half_window]
        - 2 * centres
        + values[half_window : -outer - half_window]
    ) / (half_window * spacing_m)
    outer_change = (values[2 * outer :] - 2 * centres + values[: -2 * outer]) / (outer * spacing_m)
    # Two samples have weight 1 and the centre has weight 2 in each contrast.
    inner_limit = 4 * error_bound_m / (half_window * spacing_m)
    outer_limit = 4 * error_bound_m / (outer * spacing_m)
    gaps = np.concatenate(([0], np.cumsum(~np.isfinite(values))))
    complete = (gaps[2 * outer + 1 :] - gaps[: -2 * outer - 1]) == 0
    resolved = (
        complete
        & (np.abs(inner_change) > inner_limit)
        & (np.abs(outer_change) > outer_limit)
        & (np.sign(inner_change) == np.sign(outer_change))
    )
    signs = np.where(resolved, np.sign(inner_change), 0)
    edges = np.flatnonzero(np.diff(signs, prepend=0, append=0))
    breaks = []
    for start, end in zip(edges[:-1], edges[1:], strict=True):
        if signs[start] == 0:
            continue
        strength = np.abs(inner_change[start:end]) - inner_limit
        peak = start + int(np.argmax(strength))
        breaks.append(
            SlopeBreak(
                ProfileInterval(int(start) + outer, int(end) - 1 + outer),
                float(inner_change[peak]),
                float(min(strength[peak - start], abs(outer_change[peak]) - outer_limit)),
            )
        )
    return breaks


def thalweg_interval(elevations_m: np.ndarray, *, error_bound_m: float) -> ProfileInterval | None:
    """Return the indistinguishable lowest band of a surveyed bank-to-bank profile.

    A gap can conceal a lower bed. A minimum at either end means the profile
    does not bracket the trough. Two disjoint troughs are ambiguous.
    """
    values = _profile(elevations_m, error_bound_m)
    if values.size < 3 or not np.all(np.isfinite(values)):
        return None
    lowest = np.flatnonzero(values <= values.min() + 2 * error_bound_m)
    first = int(lowest[0])
    last = int(lowest[-1])
    if first == 0 or last == values.size - 1 or last - first + 1 != lowest.size:
        return None
    return ProfileInterval(first, last)


def _profile(elevations_m: np.ndarray, error_bound_m: float) -> np.ndarray:
    values = np.asarray(elevations_m, dtype=float)
    if values.ndim != 1 or np.any(np.isinf(values)):
        raise ValueError("Expected a one-dimensional profile with NaN for missing samples")
    if not isfinite(error_bound_m) or error_bound_m <= 0:
        raise ValueError("Positive vertical error bound required")
    return values

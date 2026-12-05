"""Conservative relief candidates on the native grid of a depth build."""

import numpy as np
from rasterio.warp import transform as project

VERSION = 1
MAX_FEATURES = 200


def extract(bands, transform, crs, *, wet=None, single_measured_dataset=True):
    """Build GeoJSON without extending shapes beyond supported depth cells.

    Bare model priors and mixed-source blends are excluded. The remaining
    estimates use their full published depth intervals, not midpoint slopes.
    A wet mask is supplied only for a mapped river surface, not a centreline.
    """
    lo, hi, _, source = bands
    eligible_sources = (1, 2, 3, 4) if single_measured_dataset else (2, 3, 4)
    supported = np.isfinite(lo) & np.isfinite(hi) & (lo <= hi) & np.isin(source, eligible_sources)
    lo = np.where(supported, lo, np.nan)
    hi = np.where(supported, hi, np.nan)
    channels = _channels(lo, hi, source, wet)[:MAX_FEATURES] if wet is not None else []
    breaks = _breaks(lo, hi, np.where(supported, source, 0), MAX_FEATURES - len(channels))

    def coordinates(cells):
        xs, ys = zip(*(transform * (col + 0.5, row + 0.5) for row, col in cells), strict=True)
        lon, lat = project(crs, "EPSG:4326", xs, ys)
        return [(round(x, 7), round(y, 7)) for x, y in zip(lon, lat, strict=True)]

    features = []
    for a, b in channels:
        points = coordinates((a, b))
        if points[0] != points[1] and abs(points[0][0] - points[1][0]) < 180:
            features.append(_feature("channel_axis_candidate", "LineString", points))
    for row, col in breaks:
        features.append(_feature("slope_break_candidate", "Point", coordinates(((row, col),))[0]))
    return features


def _feature(kind, geometry, coordinates):
    return {
        "type": "Feature",
        "geometry": {"type": geometry, "coordinates": coordinates},
        "properties": {"kind": kind},
    }


def _breaks(lo, hi, source, limit):
    # Compare second differences at one and two grid steps, along both axes.
    # Their sign must survive interval uncertainty at both scales.
    strength = np.zeros(lo.shape, dtype=np.float32)
    for lower, upper, codes, out in (
        (lo, hi, source, strength),
        (lo.T, hi.T, source.T, strength.T),
    ):
        if lower.shape[1] < 5:
            continue
        middle = codes[:, 2:-2]
        same = (middle != 0) & (codes[:, :-4] == middle) & (codes[:, 1:-3] == middle)
        same &= (codes[:, 3:-1] == middle) & (codes[:, 4:] == middle)
        short_min = lower[:, 1:-3] + lower[:, 3:-1] - 2 * upper[:, 2:-2]
        long_min = (lower[:, :-4] + lower[:, 4:] - 2 * upper[:, 2:-2]) / 2
        short_max = upper[:, 1:-3] + upper[:, 3:-1] - 2 * lower[:, 2:-2]
        long_max = (upper[:, :-4] + upper[:, 4:] - 2 * lower[:, 2:-2]) / 2
        score = np.maximum(np.minimum(short_min, long_min), -np.maximum(short_max, long_max))
        rounding = np.maximum(np.spacing(upper[:, 2:-2]) * 8, 1e-6)
        np.maximum(out[:, 2:-2], np.where(same & (score > rounding), score, 0), out=out[:, 2:-2])
    rows, cols = np.nonzero(strength > 0)
    # Strongest evidence first. One result per 3×3 block caps dense stretches.
    order = np.argsort(-strength[rows, cols], kind="stable")
    occupied = set()
    found = []
    for i in order:
        if len(found) >= limit:
            break
        row, col = int(rows[i]), int(cols[i])
        key = (row // 3, col // 3)
        if key not in occupied:
            occupied.add(key)
            found.append((row, col))
    return found


def _channels(lo, hi, source, wet):
    rows, cols = np.nonzero(wet)
    if not rows.size:
        return []
    transposed = np.var(cols) > np.var(rows)
    if transposed:
        lo, hi, source, wet = lo.T, hi.T, source.T, wet.T
    previous = None
    axes = []
    for row, water in enumerate(wet):
        current = _thalweg(lo[row], hi[row], source[row], water)
        if previous is not None and current is not None:
            left, right = sorted((previous, current))
            region = np.s_[row - 1 : row + 1, left : right + 1]
            if (
                wet[region].all()
                and np.isfinite(lo[region]).all()
                and np.all(source[region] == source[row, current])
            ):
                pair = ((row - 1, previous), (row, current))
                axes.append(tuple((col, r) for r, col in pair) if transposed else pair)
        previous = current
    return axes


def _thalweg(lo, hi, source, wet):
    cells = np.flatnonzero(wet)
    if cells.size < 3 or cells[0] == 0 or cells[-1] == wet.size - 1:
        return None
    left, right = int(cells[0]), int(cells[-1])
    if right - left + 1 != cells.size:
        return None
    lower, upper, codes = lo[cells], hi[cells], source[cells]
    if not np.isfinite(lower).all() or not np.all(codes == codes[0]):
        return None
    band = cells[upper >= np.max(lower)]
    if band[0] == left or band[-1] == right or band[-1] - band[0] + 1 != band.size:
        return None
    return int((band[0] + band[-1]) // 2)

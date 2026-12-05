"""Conservative relief candidates on the native grid of a depth build."""

from heapq import nlargest

import numpy as np
from rasterio.warp import transform as project

VERSION = 1
MAX_FEATURES = 200
# Multiple of the 3-cell spacing used to group nearby candidates.
BLOCK_SIZE = 192


def extract(bands, transform, crs, *, wet=None, single_measured_dataset=True):
    """Build GeoJSON without extending shapes beyond supported depth cells.

    Bare model priors and mixed-source blends are excluded. The remaining
    estimates use their full published depth intervals, not midpoint slopes.
    A wet mask is supplied only for a mapped river surface, not a centreline.
    """
    lo, hi, _, source = bands
    eligible_sources = (1, 2, 3, 4) if single_measured_dataset else (2, 3, 4)
    channels = _channels(lo, hi, source, wet, eligible_sources) if wet is not None else []
    ranked = _ranked_breaks(lo, hi, source, eligible_sources)
    breaks = nlargest(MAX_FEATURES - len(channels), ranked)

    def coordinates(cells):
        xs, ys = zip(*(transform * (col + 0.5, row + 0.5) for row, col in cells), strict=True)
        lon, lat = project(crs, "EPSG:4326", xs, ys)
        return [(round(x, 7), round(y, 7)) for x, y in zip(lon, lat, strict=True)]

    features = []
    for a, b in channels:
        points = coordinates((a, b))
        if points[0] != points[1] and abs(points[0][0] - points[1][0]) < 180:
            features.append(_feature("channel_axis_candidate", "LineString", points))
    for _, neg_row, neg_col in breaks:
        row, col = -neg_row, -neg_col
        features.append(_feature("slope_break_candidate", "Point", coordinates(((row, col),))[0]))
    return features


def _feature(kind, geometry, coordinates):
    return {
        "type": "Feature",
        "geometry": {"type": geometry, "coordinates": coordinates},
        "properties": {"kind": kind},
    }


def _ranked_breaks(lo, hi, source, eligible_sources):
    height, width = lo.shape
    for row in range(0, height, BLOCK_SIZE):
        for col in range(0, width, BLOCK_SIZE):
            bottom, right = min(height, row + BLOCK_SIZE), min(width, col + BLOCK_SIZE)
            padded_row, padded_col = max(0, row - 2), max(0, col - 2)
            window = np.s_[padded_row : bottom + 2, padded_col : right + 2]
            lower, upper, codes = lo[window], hi[window], source[window]
            supported = np.isfinite(lower) & np.isfinite(upper) & (lower <= upper)
            supported &= np.isin(codes, eligible_sources)
            if not supported.any():
                continue
            strength = _break_strength(lower, upper, np.where(supported, codes, 0))
            scores = strength[
                row - padded_row : bottom - padded_row, col - padded_col : right - padded_col
            ]
            rows, cols = np.nonzero(scores > 0)
            order = np.argsort(-scores[rows, cols], kind="stable")
            occupied = set()
            for i in order:
                r, c = int(rows[i]), int(cols[i])
                cell_group = (r // 3, c // 3)
                if cell_group not in occupied:
                    occupied.add(cell_group)
                    yield float(scores[r, c]), -(row + r), -(col + c)


def _break_strength(lo, hi, source):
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
    return strength


def _channels(lo, hi, source, wet, eligible_sources):
    row_weights = np.count_nonzero(wet, axis=1)
    if not row_weights.any():
        return []
    col_weights = np.count_nonzero(wet, axis=0)
    transposed = _variance(col_weights) > _variance(row_weights)
    if transposed:
        lo, hi, source, wet = lo.T, hi.T, source.T, wet.T
    previous = None
    axes = []
    for row, water in enumerate(wet):
        current = _thalweg(lo[row], hi[row], source[row], water, eligible_sources)
        if previous is not None and current is not None:
            left, right = sorted((previous, current))
            region = np.s_[row - 1 : row + 1, left : right + 1]
            if (
                wet[region].all()
                and np.isfinite(lo[region]).all()
                and np.isfinite(hi[region]).all()
                and np.all(source[region] == source[row, current])
            ):
                pair = ((row - 1, previous), (row, current))
                axes.append(tuple((col, r) for r, col in pair) if transposed else pair)
                if len(axes) == MAX_FEATURES:
                    return axes
        previous = current
    return axes


def _variance(weights):
    axis = np.arange(weights.size)
    return np.average((axis - np.average(axis, weights=weights)) ** 2, weights=weights)


def _thalweg(lo, hi, source, wet, eligible_sources):
    cells = np.flatnonzero(wet)
    if cells.size < 3 or cells[0] == 0 or cells[-1] == wet.size - 1:
        return None
    left, right = int(cells[0]), int(cells[-1])
    if right - left + 1 != cells.size:
        return None
    lower, upper, codes = lo[cells], hi[cells], source[cells]
    if (
        codes[0] not in eligible_sources
        or not np.all(codes == codes[0])
        or not np.isfinite(lower).all()
        or not np.isfinite(upper).all()
        or not np.all(lower <= upper)
    ):
        return None
    band = cells[upper >= np.max(lower)]
    if band[0] == left or band[-1] == right or band[-1] - band[0] + 1 != band.size:
        return None
    return int((band[0] + band[-1]) // 2)

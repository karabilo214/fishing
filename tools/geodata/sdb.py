"""Nearshore depth fusion for inland waters (ADR-0062): Sentinel-2, ICESat-2 and depth maps.

The nearshore strip of a lake gets one 10 m depth grid combined from complementary sources:
Sentinel-2 L2A colour (satellite-derived bathymetry, SDB), ICESat-2 laser depths along its
tracks, measured depth maps (zones/points) and coarse model priors (GLOBathy, 3D-LAKES,
any per-lake depth GeoTIFF). The same run
measures the accuracy of every source alone and fused against measured depths (accuracy
evaluation). Per lake (one ground truth NDJSON file, see `read_ground_truth`):

1. Scenes of several seasons and years (spring/early summer and autumn by default: summer
   blooms reduce clarity) are found in Earth Search STAC (AWS open data, no account). Bands
   B02, B03, B04, B08 (10 m), B11 and SCL (20 m, resampled) are read only for the lake's
   bounding box, on a 10 m grid in the UTM zone of the scenes.
2. Per scene a pixel is used only if the scene classification is clear, NDWI and MNDWI
   say water, SWIR is low (no sun glint, no mixed land) and its centre lies inside the lake
   polygon shrunk by a shore buffer (mixed land/water pixels). The nearshore strip is the
   part of that area within `strip_m` of the shoreline (islands included).
3. Stumpf log ratios ln(n*Ra)/ln(n*Rb) (n = 1000) are computed for blue/green, blue/red and
   green/red; each pixel gets the median over the good scenes and the number of scenes used.
   Composites are built over all scenes and per season, to measure the season's effect.
4. Up to an optical depth limit (`extinction_depth`, broken-stick model pSDB = a + b * min(depth,
   D)) depth is estimated two ways, compared side by side in every run: "regression"
   (depth = m1 * pSDB - m0) and "inverse" (depth = (pSDB - a) / b). A pixel whose pSDB
   reaches the plateau (minus a noise margin, `saturation_level`) is reported as "deeper
   than D m", never as a number, by both fits.
5. Sentinel-2 is calibrated on the lake's own ICESat-2 and measured depths ("s2_local"),
   else on other lakes ("s2_regional"). `fuse` combines the sources cell by cell, by
   priority or by inverse-variance blending (both evaluated); every cell keeps an internal
   provenance code (`PROVENANCE`, never a user-facing field).
6. Accuracy: within-lake spatially blocked cross-validation and leave-one-lake-out for the
   Sentinel-2 calibration; for the fusion, each source alone and fused. A source is never
   evaluated against itself: a lake's measured map enters its fused grid only under
   spatial block hold-out (`fusion_report`). Metrics: points (MAE, bias, RMSE, R2), zones
   (share inside the class range, distance to it), per depth class, precision/recall of the
   "deeper than" flag, a drop-off check and strip coverage.

Lakes and river reaches are handled alike, each per waterbody (header "waterbody_kind":
"lake" by default or "river"; a river's geometry is its water-area polygon). The bank strip
is the water within `strip_m` of either bank, so for a narrow river it is the whole channel.
Large or long waterbodies are processed in tiles of `tile_km` on one global grid (tiles
without water are skipped), so a 30 km reach is not rejected; `max_bbox_km` only caps the
total extent. Narrow channels suffer from mixed land/water pixels at 10 m: nothing is
silently dropped; channel width is reported per pixel and coverage per width class, for
shore buffers of 0 and 1 pixel (`shore_buffer_report_px`).

Inputs are NDJSON files (header line, then point/zone lines). ICESat-2 files are recognised
by a header "source" starting with "NASA ICESat-2"; other measured maps for the fusion are
given with --measured; each model prior (--model-prior NAME=PATH, --globathy PATH is an
alias for NAME=globathy) is a GeoTIFF mosaic or a directory of per-lake rasters (depth in
metres, positive down).

    python -m tools.geodata.sdb run GT_DIR --icesat2 ICESAT2_DIR [--measured DIR] \
        [--model-prior globathy=DIR --model-prior 3dlakes=DIR] --out OUT_DIR --workers 4
    python -m tools.geodata.sdb summarize --out OUT_DIR

Lakes already written are skipped, so an interrupted run resumes; parameters are pinned in
`parameters.json` so results computed with different settings are never mixed.
"""

from __future__ import annotations

import argparse
import dataclasses
import gzip
import json
import math
import re
import sys
import time
import warnings
from collections import Counter
from collections.abc import Callable, Iterable, Sequence
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

STAC_URL = "https://earth-search.aws.element84.com/v1"
COLLECTION = "sentinel-2-l2a"
IMAGERY_LICENCE = "Copernicus Sentinel data licence"
IMAGERY_LICENCE_URL = (
    "https://sentinels.copernicus.eu/documents/247904/690755/Sentinel_Data_Legal_Notice"
)

BANDS = ("blue", "green", "red", "nir", "swir16")  # B02, B03, B04, B08, B11 (Earth Search keys)
# Scene classification: no data, saturated/defective, cloud shadow, medium/high cloud,
# thin cirrus, snow/ice.
BAD_SCL = (0, 1, 3, 8, 9, 10, 11)
RATIOS = {"bg": ("blue", "green"), "br": ("blue", "red"), "gr": ("green", "red")}
ALL = "all"  # composite key over every accepted scene
DEPTH_CLASSES = ((0.0, 1.0), (1.0, 2.0), (2.0, 3.0), (3.0, 5.0), (5.0, 10.0), (10.0, math.inf))
# Two ways to turn pSDB into depth, both computed in every run so they can be compared:
# "regression" fits depth on pSDB (classic Stumpf calibration, pulls estimates towards the
# mean), "inverse" inverts the broken-stick forward model pSDB = a + b * depth.
FITS = ("regression", "inverse")
# Reporting bins of the drop-off check (not product thresholds, ADR-0062): how often
# truth deeper than 2 m / 3 m is recognised as deep, and false alarms over truth under 1 m.
DROP_OFF_DEPTHS_M = (2.0, 3.0)
# Channel width reporting bins (m); with 10 m pixels: < 2, 2-3, 3-6, 6-15 and >= 15 pixels.
WIDTH_CLASSES_M = ((0.0, 20.0), (20.0, 30.0), (30.0, 60.0), (60.0, 150.0), (150.0, math.inf))
DEFAULT_KIND = "lake"
MAX_GEOTIFF_PIXELS = 25_000_000
SHALLOW_M = 1.0
MAD_TO_SIGMA = 1.4826  # robust standard deviation of normal noise from the MAD
ICESAT2_SOURCE_PREFIX = "NASA ICESat-2"
# Provenance of a fused cell (index = code). Internal only (quality checks, debugging, cast
# square selection), never a user-facing field (ADR-0062, item 3).
PROVENANCE = (
    "none",
    "measured",  # measured depth map (point, zone midpoint, or open deepest class)
    "icesat2_direct",  # ICESat-2 depth where Sentinel-2 also has a number
    "icesat2_only_no_s2",  # ICESat-2 where Sentinel-2 has none (cloud, no signal, deeper)
    "s2_local",  # Sentinel-2 calibrated on this lake's ICESat-2 / measured depths
    "s2_regional",  # Sentinel-2 calibrated on other lakes
    "model_prior",  # coarse model (GLOBathy, 3D-LAKES), only where nothing else exists
    "blend",  # inverse-variance blend of several sources
)
# Where several sources give a number: keep the most trusted one ("priority") or blend them
# by their uncertainties ("blend"); both are evaluated in every run.
FUSION_MODES = ("priority", "blend")
MIN_CLASS_RESIDUALS = 10  # residuals needed for a per-depth-class S2 uncertainty
MEDIAN_SE_FACTOR = 1.2533  # standard error of a median = 1.2533 * sigma / sqrt(n)
# Reflectance scaling of L2A when an asset carries no raster:bands metadata: processing
# baseline 04.00+ adds BOA_ADD_OFFSET = -1000 to the digital numbers.
DEFAULT_SCALE = 1e-4
BOA_OFFSET = -0.1
GDAL_ENV = {
    "GDAL_DISABLE_READDIR_ON_OPEN": "EMPTY_DIR",
    "AWS_NO_SIGN_REQUEST": "YES",
    "CPL_VSIL_CURL_ALLOWED_EXTENSIONS": ".tif",
    "GDAL_HTTP_MAX_RETRY": "4",
    "GDAL_HTTP_RETRY_DELAY": "2",
    # Fewer, larger range requests and a block cache shared by reads of the same COG.
    "GDAL_HTTP_MERGE_CONSECUTIVE_RANGES": "YES",
    "GDAL_HTTP_MULTIPLEX": "YES",
    "VSI_CACHE": "TRUE",
    "VSI_CACHE_SIZE": "67108864",
    "GDAL_INGESTED_BYTES_AT_OPEN": "65536",  # COG header in one request
}
BAND_READ_THREADS = 6  # parallel band reads of one scene (I/O bound)
SCENE_READ_THREADS = 3  # scenes read at the same time


@dataclass(frozen=True)
class Season:
    label: str
    start: str  # MM-DD
    end: str  # MM-DD

    def window(self, year):
        return f"{year}-{self.start}/{year}-{self.end}"


DEFAULT_SEASONS = (Season("spring", "05-01", "06-30"), Season("autumn", "09-01", "10-15"))


def parse_season(text):
    """'spring:05-01:06-30' -> Season."""
    match = re.fullmatch(r"([a-z][a-z0-9_]*):(\d\d-\d\d):(\d\d-\d\d)", text)
    if not match:
        raise ValueError(f"Season must look like label:MM-DD:MM-DD, got {text!r}")
    label, start, end = match.groups()
    if label == ALL:
        raise ValueError(f"Season label {ALL!r} is reserved")
    if start > end:
        raise ValueError(f"Season {label!r} must not cross the new year")
    return Season(label, start, end)


@dataclass(frozen=True)
class Params:
    """Settings. The defaults are starting points to be judged by the accuracy evaluation,
    not approved product thresholds (ADR-0062)."""

    years: tuple[int, ...] = (2023, 2024, 2025)
    seasons: tuple[Season, ...] = DEFAULT_SEASONS
    max_cloud: float = 30.0  # tile cloud cover, %
    max_scenes_per_window: int = 4  # clearest acquisition days per season and year
    pixel_m: float = 10.0
    strip_m: float = 150.0  # nearshore strip width from the shoreline
    shore_buffer_px: float = 1.0  # pixels whose centre is closer to shore are mixed land
    ndwi_min: float = 0.0
    mndwi_min: float = 0.0
    glint_swir_max: float = 0.03  # B11 reflectance above this: glint, haze or land
    min_scene_valid_share: float = 0.2  # of the lake's sampled pixels, else scene rejected
    min_scenes: int = 2  # per pixel in a composite
    stumpf_n: float = 1000.0
    primary_ratio: str = "bg"
    min_calibration_pixels: int = 30
    min_signal_r: float = 0.3  # Pearson r of pSDB and depth above the limit
    depth_step_m: float = 0.25  # grid of candidate optical depth limits
    block_m: float = 200.0
    folds: int = 5
    seed: int = 0
    max_truth_pixels: int = 200_000  # truth pixels outside the strip, randomly thinned
    max_bbox_km: float = 60.0  # total extent cap; larger extents are processed in tiles
    tile_km: float = 10.0
    # Read only grid tiles that contain nearshore strip pixels (the on-demand profile; the
    # evaluation reads whole waterbodies so interior truth can calibrate).
    strip_tiles_only: bool = False
    # Per-waterbody anchors for calibration without local depths (`lake_anchors`): pixels
    # farther than `anchor_deep_m` from any shore are taken as optically deep water (a
    # geometric rule, no depth data), pixels `shore_anchor_px` from the shore as the shallow
    # edge. Recorded settings, judged by the evaluation.
    anchor_deep_m: float = 300.0
    max_anchor_pixels: int = 5000
    shore_anchor_px: float = 2.0
    min_anchor_pixels: int = 30
    anchor_min_contrast_sigma: float = 2.0
    shore_buffer_report_px: tuple[float, ...] = (0.0, 1.0)
    lolo_max_pixels_per_lake: int = 20_000
    saturation_k: float = 1.0  # noise margin of the saturation flag, in robust sigmas
    min_local_pixels: int = 30  # ICESat-2/measured cells with pSDB for a local calibration
    # Satellite quality gate in cells covered by a measured map (zones/points, not model priors):
    # a satellite value may be blended with the map only where its 1-sigma uncertainty is at
    # most `gate_sigma_m` and (Sentinel-2) its model's r is at least `gate_min_r`; otherwise
    # the map wins outright. Recorded settings, not product values; `gate_report_sigmas_m`
    # are extra gates evaluated side by side (plus "ungated").
    gate_sigma_m: float = 0.5
    gate_min_r: float = 0.5
    gate_report_sigmas_m: tuple[float, ...] = (0.25, 1.0)

    def to_dict(self):
        data = dataclasses.asdict(self)
        data["years"] = list(self.years)
        data["seasons"] = [dataclasses.asdict(s) for s in self.seasons]
        data["gate_report_sigmas_m"] = list(self.gate_report_sigmas_m)
        data["shore_buffer_report_px"] = list(self.shore_buffer_report_px)
        return data

    @classmethod
    def from_dict(cls, data):
        data = dict(data)
        data["years"] = tuple(data["years"])
        data["seasons"] = tuple(Season(**s) for s in data["seasons"])
        data["gate_report_sigmas_m"] = tuple(data["gate_report_sigmas_m"])
        data["shore_buffer_report_px"] = tuple(data["shore_buffer_report_px"])
        return cls(**data)

    @property
    def shore_buffer_m(self):
        return self.shore_buffer_px * self.pixel_m


# --- Radiometry and masks -------------------------------------------------------------------


def reflectance(dn, scale=DEFAULT_SCALE, offset=0.0):
    """Digital numbers -> surface reflectance; 0 (no data) -> NaN."""
    dn = np.asarray(dn)
    out = dn.astype(np.float32) * np.float32(scale) + np.float32(offset)
    out[dn == 0] = np.nan
    return out


def asset_scaling(asset_fields, properties):
    """(scale, offset) turning a band's digital numbers into reflectance.

    Earth Search marks items whose pixel values already have BOA_ADD_OFFSET removed with
    `earthsearch:boa_offset_applied`; their raster:bands still advertise offset -0.1, which
    would push water reflectance below zero (checked on vegetation: red DN ~200), so the
    offset is dropped for them. Otherwise raster:bands is used, else the processing baseline
    (04.00+ carries the -1000 DN offset).
    """
    properties = properties or {}
    bands = (asset_fields or {}).get("raster:bands") or []
    scale = float(bands[0].get("scale", DEFAULT_SCALE)) if bands else DEFAULT_SCALE
    if properties.get("earthsearch:boa_offset_applied") is True:
        return scale, 0.0
    if bands and "offset" in bands[0]:
        return scale, float(bands[0]["offset"])
    try:
        baseline = float(properties.get("s2:processing_baseline"))
    except (TypeError, ValueError):
        baseline = 0.0
    return scale, BOA_OFFSET if baseline >= 4.0 else 0.0


def normalized_difference(a, b):
    with np.errstate(divide="ignore", invalid="ignore"):
        return (a - b) / (a + b)


def stumpf_ratio(a, b, n=1000.0):
    """ln(n*a) / ln(n*b) (Stumpf et al. 2003); NaN where a logarithm is not positive."""
    with np.errstate(divide="ignore", invalid="ignore"):
        la = np.log(n * a)
        lb = np.log(n * b)
        out = la / lb
    out[~((la > 0) & (lb > 0))] = np.nan
    return out


def water_mask(bands, scl, params):
    """Clear open-water pixels of one scene: SCL clear, NDWI/MNDWI water, no glint."""
    blue, green, red, nir, swir = (bands[k] for k in BANDS)
    finite = np.isfinite(blue) & np.isfinite(green) & np.isfinite(red)
    finite &= np.isfinite(nir) & np.isfinite(swir)
    ndwi = normalized_difference(green, nir)
    mndwi = normalized_difference(green, swir)
    with np.errstate(invalid="ignore"):
        mask = finite & ~np.isin(scl, BAD_SCL)
        mask &= (ndwi > params.ndwi_min) & (mndwi > params.mndwi_min)
        mask &= swir <= params.glint_swir_max
    return mask


def scene_ratios(bands, mask, n):
    """Stumpf ratios of one scene, NaN outside the mask."""
    out = {}
    for key, (a, b) in RATIOS.items():
        ratio = stumpf_ratio(bands[a], bands[b], n).astype(np.float32)
        ratio[~mask] = np.nan
        out[key] = ratio
    return out


def composite(stack, min_scenes):
    """Per-pixel median over scenes (axis 0) and the number of scenes with a value.

    Pixels seen in fewer than `min_scenes` scenes get NaN: one scene alone cannot tell a
    bottom signal from a passing bloom or haze.
    """
    stack = np.asarray(stack, dtype=np.float32)
    if stack.ndim != 2:
        raise ValueError("stack must be (scenes, pixels)")
    count = np.isfinite(stack).sum(axis=0)
    if stack.shape[0] == 0:
        return np.full(stack.shape[1], np.nan, dtype=np.float32), count
    with warnings.catch_warnings():
        warnings.simplefilter("ignore", RuntimeWarning)  # all-NaN columns
        median = np.nanmedian(stack, axis=0).astype(np.float32)
    median[count < max(min_scenes, 1)] = np.nan
    return median, count


# --- Grid, shore strip, ground truth sampling -------------------------------------------------


def grid_for_bounds(bounds, pixel_m, margin_px=2):
    """North-up transform and (rows, cols) snapped to the pixel size around projected bounds."""
    from rasterio.transform import from_origin

    minx, miny, maxx, maxy = bounds
    x0 = math.floor(minx / pixel_m) * pixel_m - margin_px * pixel_m
    y1 = math.ceil(maxy / pixel_m) * pixel_m + margin_px * pixel_m
    x1 = math.ceil(maxx / pixel_m) * pixel_m + margin_px * pixel_m
    y0 = math.floor(miny / pixel_m) * pixel_m - margin_px * pixel_m
    shape = (round((y1 - y0) / pixel_m), round((x1 - x0) / pixel_m))
    return from_origin(x0, y1, pixel_m, pixel_m), shape


def rasterize_geometry(geometry, transform, shape):
    """Pixels whose centre lies inside the geometry."""
    from rasterio.features import rasterize

    if geometry is None or geometry.is_empty:
        return np.zeros(shape, dtype=bool)
    return rasterize([(geometry, 1)], out_shape=shape, transform=transform, fill=0).astype(bool)


def strip_masks(lake, transform, shape, strip_m, shore_buffer_m):
    """(lake, usable, strip) masks from a projected lake polygon.

    usable: centre farther than `shore_buffer_m` from any shore (outer or island), i.e. not a
    mixed land/water pixel; strip: usable pixels within `strip_m` of the shoreline. Distances
    come from buffering the polygon, so islands count as shoreline too.
    """
    lake_mask = rasterize_geometry(lake, transform, shape)
    usable = rasterize_geometry(lake.buffer(-shore_buffer_m), transform, shape)
    core = rasterize_geometry(lake.buffer(-strip_m), transform, shape)
    return lake_mask, usable, usable & ~core


def _erode(mask, eight):
    padded = np.pad(mask, 1, constant_values=False)
    out = mask.copy()
    steps = [(-1, 0), (1, 0), (0, -1), (0, 1)]
    if eight:
        steps += [(-1, -1), (-1, 1), (1, -1), (1, 1)]
    h, w = mask.shape
    for dr, dc in steps:
        out &= padded[1 + dr : 1 + dr + h, 1 + dc : 1 + dc + w]
    return out


def shore_distance_px(water, max_px):
    """Distance of each water pixel to the nearest non-water pixel, in pixels (an edge pixel
    is 1), capped at `max_px`: the mean of city-block and chessboard erosion counts, an
    octagonal approximation of the Euclidean distance for any channel direction."""
    water = np.asarray(water, dtype=bool)
    total = np.zeros(water.shape)
    for eight in (False, True):
        current = water.copy()
        for _ in range(max_px):
            total[current] += 0.5
            current = _erode(current, eight)
            if not current.any():
                break
    return total


def _max_filter(values, radius):
    out = values.copy()
    h, w = values.shape
    for _ in range(radius):
        padded = np.pad(out, 1, constant_values=0.0)
        out = np.max(
            [
                padded[1 + dr : 1 + dr + h, 1 + dc : 1 + dc + w]
                for dr in (-1, 0, 1)
                for dc in (-1, 0, 1)
            ],
            axis=0,
        )
    return out


def local_width_m(water, pixel_m, max_px):
    """Approximate channel width at each water pixel (NaN elsewhere): twice the largest
    shore distance within `max_px` pixels (the channel's centre line), minus half a pixel
    (2 * ridge - 0.5 pixels, within +-0.5 pixel for straight channels). Widths beyond the
    cap read as about 2 * max_px pixels, i.e. "wide water" (lakes, broad rivers)."""
    distance = shore_distance_px(water, max_px)
    ridge = _max_filter(distance, max_px)
    return np.where(water, (2.0 * ridge - 0.5) * pixel_m, np.nan)


def width_class_label(low, high):
    return f">={low:g}m" if math.isinf(high) else f"{low:g}-{high:g}m"


def coverage_by_width(value, deeper, in_strip, width_m):
    """Strip coverage per channel width class: how much a narrow river loses to mixed
    pixels, instead of dropping those pixels silently."""
    out = {}
    width_m = np.asarray(width_m, dtype=float)
    for low, high in WIDTH_CLASSES_M:
        with np.errstate(invalid="ignore"):
            sel = in_strip & (width_m >= low) & (width_m < high)
        n = int(sel.sum())
        if not n:
            continue
        out[width_class_label(low, high)] = {
            "strip_pixels": n,
            "estimate_share": _round((sel & np.isfinite(value)).sum() / n),
            "deeper_share": _round((sel & deeper).sum() / n),
        }
    return out


def width_summary(width_m, in_strip, lake):
    """Channel width of the strip pixels (percentiles, pixels per class) and the waterbody's
    mean width 2 * area / perimeter (meaningful for river reaches)."""
    widths = np.asarray(width_m, dtype=float)[in_strip]
    widths = widths[np.isfinite(widths)]
    counts = {}
    for low, high in WIDTH_CLASSES_M:
        n = int(((widths >= low) & (widths < high)).sum())
        if n:
            counts[width_class_label(low, high)] = n
    return {
        "mean_width_m_area_perimeter": _round(2 * lake.area / lake.length, 1)
        if lake.length
        else None,
        "strip_width_m": {
            "p10": _round(np.percentile(widths, 10), 1),
            "median": _round(np.median(widths), 1),
            "p90": _round(np.percentile(widths, 90), 1),
        }
        if len(widths)
        else None,
        "strip_pixels_by_width_class": counts,
    }


def grid_tiles(shape, tile_px):
    """(row0, col0, rows, cols) windows of at most `tile_px` covering the grid."""
    tile_px = max(1, int(tile_px))
    return [
        (r, c, min(tile_px, shape[0] - r), min(tile_px, shape[1] - c))
        for r in range(0, shape[0], tile_px)
        for c in range(0, shape[1], tile_px)
    ]


def _pixel_index(xs, ys, transform, shape):
    if transform.b != 0 or transform.d != 0:
        raise ValueError("Only north-up grids are supported")
    cols = np.floor((np.asarray(xs, dtype=float) - transform.c) / transform.a).astype(np.int64)
    rows = np.floor((np.asarray(ys, dtype=float) - transform.f) / transform.e).astype(np.int64)
    inside = (rows >= 0) & (rows < shape[0]) & (cols >= 0) & (cols < shape[1])
    return rows, cols, inside


def points_to_grid(xs, ys, depths, transform, shape):
    """Mean depth of the points in each pixel (NaN where none) and the point count."""
    rows, cols, inside = _pixel_index(xs, ys, transform, shape)
    depths = np.asarray(depths, dtype=float)
    keep = inside & np.isfinite(depths)
    flat = rows[keep] * shape[1] + cols[keep]
    size = shape[0] * shape[1]
    sums = np.bincount(flat, weights=depths[keep], minlength=size)
    counts = np.bincount(flat, minlength=size)
    with np.errstate(invalid="ignore", divide="ignore"):
        mean = np.where(counts > 0, sums / np.maximum(counts, 1), np.nan)
    return mean.reshape(shape), counts.reshape(shape)


def points_robust_to_grid(xs, ys, depths, transform, shape, sigmas=None):
    """Per pixel: median depth of the points, their robust spread (1.4826 * MAD, NaN for a
    single point: one photon cluster says nothing about its own noise), the count and the
    RMS of the points' own uncertainties (NaN where none were given)."""
    rows, cols, inside = _pixel_index(xs, ys, transform, shape)
    depths = np.asarray(depths, dtype=float)
    sigmas = np.full(len(depths), np.nan) if sigmas is None else np.asarray(sigmas, float)
    keep = inside & np.isfinite(depths)
    flat = rows[keep] * shape[1] + cols[keep]
    values, point_sigma = depths[keep], sigmas[keep]
    order = np.argsort(flat, kind="stable")
    flat, values, point_sigma = flat[order], values[order], point_sigma[order]
    size = shape[0] * shape[1]
    median = np.full(size, np.nan)
    spread = np.full(size, np.nan)
    rms = np.full(size, np.nan)
    count = np.zeros(size, dtype=np.int64)
    cells, starts, counts = np.unique(flat, return_index=True, return_counts=True)
    for cell, start, n in zip(cells, starts, counts, strict=True):
        group = values[start : start + n]
        median[cell] = np.median(group)
        count[cell] = n
        if n >= 2:
            spread[cell] = robust_sigma(group)
        own = point_sigma[start : start + n]
        own = own[np.isfinite(own)]
        if len(own):
            rms[cell] = math.sqrt(float((own**2).mean()))
    return median.reshape(shape), spread.reshape(shape), count.reshape(shape), rms.reshape(shape)


def icesat2_cell_sigma(spread, count, point_rms):
    """1-sigma uncertainty of each cell's ICESat-2 median depth, from the data only.

    The largest of: the standard error of the median from the cell's own spread
    (1.2533 * spread / sqrt(n)), the same from the lake's median cell spread (a floor, so a
    cell whose few points agree by chance is not given near-infinite weight, and single
    points get an uncertainty) and the points' own reported uncertainty / sqrt(n). NaN when
    nothing is known (single points in a lake without multi-point cells or sigma_m): such
    cells are not blended.
    """
    spread = np.asarray(spread, dtype=float)
    count = np.asarray(count, dtype=float)
    point_rms = np.asarray(point_rms, dtype=float)
    known = spread[np.isfinite(spread)]
    lake_spread = float(np.median(known)) if len(known) else math.nan
    with np.errstate(invalid="ignore", divide="ignore"):
        root = np.sqrt(np.where(count > 0, count, np.nan))
        candidates = np.stack(
            [
                MEDIAN_SE_FACTOR * spread / root,
                MEDIAN_SE_FACTOR * lake_spread / root,
                point_rms / root,
            ]
        )
    with warnings.catch_warnings():
        warnings.simplefilter("ignore", RuntimeWarning)  # all-NaN cells
        out = np.nanmax(candidates, axis=0)
    out[~(out > 0)] = np.nan
    return out


def zones_to_grid(zones, transform, shape):
    """Depth range (lo, hi) of the zone containing each pixel centre; hi = inf for an
    open-ended deepest class, NaN outside every zone. `zones`: [(geometry, lo, hi|None)]."""
    from rasterio.features import rasterize

    lo = np.full(len(zones) + 1, np.nan)
    hi = np.full(len(zones) + 1, np.nan)
    shapes = []
    for i, (geometry, low, high) in enumerate(zones, start=1):
        lo[i] = low
        hi[i] = math.inf if high is None else high
        if geometry is not None and not geometry.is_empty:
            shapes.append((geometry, i))
    if not shapes:
        return np.full(shape, np.nan), np.full(shape, np.nan)
    ids = rasterize(shapes, out_shape=shape, transform=transform, fill=0, dtype="int32")
    return lo[ids], hi[ids]


def calibration_target(point_depth, zone_lo, zone_hi):
    """Depth used for fitting: measured point depth, else the midpoint of a closed zone range.

    Open-ended zones (hi = inf) are never fitted: their midpoint does not exist.
    """
    with np.errstate(invalid="ignore"):
        closed = np.isfinite(zone_lo) & np.isfinite(zone_hi)
        target = np.where(closed, (zone_lo + zone_hi) / 2.0, np.nan)
    return np.where(np.isfinite(point_depth), point_depth, target)


def has_truth(point_depth, zone_lo):
    return np.isfinite(point_depth) | np.isfinite(zone_lo)


def block_folds(rows, cols, pixel_m, block_m, folds, seed):
    """Fold of every pixel; whole square blocks of `block_m` go to one fold, so neighbouring
    pixels (spatially autocorrelated) never sit on both sides of a split."""
    per = max(1, round(block_m / pixel_m))
    blocks = np.stack([np.asarray(rows) // per, np.asarray(cols) // per], axis=1)
    if len(blocks) == 0:
        return np.zeros(0, dtype=np.int64), 0
    unique, inverse = np.unique(blocks, axis=0, return_inverse=True)
    order = np.random.default_rng(seed).permutation(len(unique))
    fold_of_block = np.empty(len(unique), dtype=np.int64)
    fold_of_block[order] = np.arange(len(unique)) % folds
    return fold_of_block[np.asarray(inverse).ravel()], len(unique)


# --- Model --------------------------------------------------------------------------------------


def _ols(x, y):
    """(slope, intercept, sse) of y = slope * x + intercept, or None for constant x."""
    xm, ym = x.mean(), y.mean()
    dx = x - xm
    sxx = float(dx @ dx)
    if sxx <= 0:
        return None
    slope = float(dx @ (y - ym)) / sxx
    intercept = float(ym - slope * xm)
    residual = y - (slope * x + intercept)
    return slope, intercept, float(residual @ residual)


@dataclass(frozen=True)
class Extinction:
    """Optical depth limit and the forward model pSDB = a + b * min(depth, depth_m).

    `noise` is the robust standard deviation (1.4826 * MAD) of the residuals of the plateau
    part (depth > depth_m) when the limit is reached, else of all residuals of the line.
    """

    depth_m: float
    reached: bool  # False: the signal held to the deepest calibration depth
    a: float = math.nan
    b: float = math.nan
    noise: float = math.nan


def robust_sigma(values):
    values = np.asarray(values, dtype=float)
    if len(values) == 0:
        return math.nan
    return float(MAD_TO_SIGMA * np.median(np.abs(values - np.median(values))))


def extinction_depth(depth, psdb, step=0.25, min_pixels=30):
    """Optical depth limit: the depth beyond which pSDB stops following depth.

    Method (broken-stick regression): the forward model pSDB = a + b * min(depth, D) with a
    plateau beyond D is fitted by least squares for every candidate D on a `step` grid that
    leaves at least `min_pixels` on each side, with b > 0 (the ratios grow with depth). It is
    compared with the plain line pSDB = a + b * depth by BIC (n ln(SSE/n) + k ln n, k = 3 for
    the broken stick, 2 for the line), so noise alone does not create a break. If a broken
    stick wins, its D is the limit (reached = True). Otherwise no break is seen within the
    calibration data and the limit is the deepest calibration depth (reached = False): the
    model is never extrapolated beyond what was checked.
    """
    depth = np.asarray(depth, dtype=float)
    psdb = np.asarray(psdb, dtype=float)
    ok = np.isfinite(depth) & np.isfinite(psdb)
    d, p = depth[ok], psdb[ok]
    if len(d) == 0:
        raise ValueError("no calibration pixels")
    deepest = float(d.max())
    n = len(d)
    floor = 1e-12 * n  # perfect synthetic fits must not give log(0)

    def bic(sse, k):
        return n * math.log(max(sse, floor) / n) + k * math.log(n)

    line = _ols(d, p)
    if line is None:
        return Extinction(deepest, False)
    best, best_bic = None, bic(line[2], 2)
    for candidate in np.arange(step, deepest, step):
        below = int((d <= candidate).sum())
        if below < min_pixels or n - below < min_pixels:
            continue
        fit = _ols(np.minimum(d, candidate), p)
        if fit is None or fit[0] <= 0:
            continue
        score = bic(fit[2], 3)
        if score < best_bic:
            best, best_bic = (float(candidate), fit), score
    if best is None:
        slope, intercept, _ = line
        noise = robust_sigma(p - (intercept + slope * d))
        return Extinction(deepest, False, intercept, slope, noise)
    limit, (slope, intercept, _) = best
    plateau = d > limit
    noise = robust_sigma(p[plateau] - (intercept + slope * limit))
    return Extinction(limit, True, intercept, slope, noise)


def saturation_level(limit, k):
    """pSDB at or above which a pixel is flagged "deeper than the limit".

    Reached limit: the plateau level a + b * D minus k robust sigmas of the plateau residuals,
    so pixels inside the plateau's noise band are not given a number. Limit not reached (no
    plateau seen): the level of the deepest calibration depth plus k sigmas of the line's
    residuals, i.e. only pixels confidently beyond the calibrated range are flagged.
    """
    level = limit.a + limit.b * limit.depth_m
    margin = k * limit.noise if math.isfinite(limit.noise) else 0.0
    return level - margin if limit.reached else level + margin


@dataclass(frozen=True)
class Model:
    """Two depth estimates valid up to `limit_m`: regression depth = m1 * pSDB - m0 and the
    inverted forward model depth = (pSDB - a) / b; both share the saturation flag."""

    m1: float
    m0: float
    a: float
    b: float
    limit_m: float
    limit_reached: bool
    saturation_psdb: float
    noise: float
    r: float
    n_pixels: int

    def to_dict(self):
        return {
            "limit_m": _round(self.limit_m),
            "limit_reached": self.limit_reached,
            "regression": {"m1": _round(self.m1, 6), "m0": _round(self.m0, 6)},
            "inverse": {"a": _round(self.a, 6), "b": _round(self.b, 6)},
            "saturation_psdb": _round(self.saturation_psdb, 6),
            "noise_psdb": _round(self.noise, 6),
            "r": _round(self.r),
            "n_pixels": self.n_pixels,
        }


def fit_model(psdb, target, params):
    """(Model, None) or (None, reason). The fit uses only depths up to the optical limit;
    too few pixels or a weak/negative correlation give no model rather than a guess."""
    psdb = np.asarray(psdb, dtype=float)
    target = np.asarray(target, dtype=float)
    ok = np.isfinite(psdb) & np.isfinite(target)
    if ok.sum() < params.min_calibration_pixels:
        return None, "insufficient_calibration_pixels"
    limit = extinction_depth(
        target[ok], psdb[ok], params.depth_step_m, params.min_calibration_pixels
    )
    below = ok & (target <= limit.depth_m)
    if below.sum() < params.min_calibration_pixels:
        return None, "insufficient_calibration_pixels"
    x, y = psdb[below], target[below]
    if x.std() == 0 or y.std() == 0:
        return None, "no_depth_signal"
    r = float(np.corrcoef(x, y)[0, 1])
    if not r >= params.min_signal_r or not limit.b > 0:
        return None, "no_depth_signal"
    slope, intercept, _ = _ols(x, y)
    model = Model(
        m1=slope,
        m0=-intercept,
        a=limit.a,
        b=limit.b,
        limit_m=limit.depth_m,
        limit_reached=limit.reached,
        saturation_psdb=saturation_level(limit, params.saturation_k),
        noise=limit.noise,
        r=r,
        n_pixels=int(below.sum()),
    )
    return model, None


def predict(model, psdb, fit="regression"):
    """(depth, deeper) for one fit: depth in metres (NaN where none) and the flag "deeper than
    the limit". The flag is the saturation rule (pSDB at or beyond `saturation_psdb`), plus
    any estimate beyond the limit, so no number deeper than the limit is ever given.

    Negative estimates are clipped to 0 m (the pixel is inside the lake, so very shallow).
    """
    if fit not in FITS:
        raise ValueError(f"unknown fit {fit!r}")
    psdb = np.asarray(psdb, dtype=float)
    finite = np.isfinite(psdb)
    with np.errstate(invalid="ignore"):
        if fit == "regression":
            depth = model.m1 * psdb - model.m0
        else:
            depth = (psdb - model.a) / model.b
        deeper = finite & ((psdb >= model.saturation_psdb) | (depth > model.limit_m))
    value = np.where(finite & ~deeper, np.maximum(depth, 0.0), np.nan)
    return value, deeper


def predict_all(model, psdb):
    return {fit: predict(model, psdb, fit) for fit in FITS}


# --- Metrics ------------------------------------------------------------------------------------


def _round(value, digits=4):
    if value is None:
        return None
    value = float(value)
    return round(value, digits) if math.isfinite(value) else None


def class_label(low, high):
    return f">{low:g}" if math.isinf(high) else f"{low:g}-{high:g}"


def depth_class_index(depth):
    """Index into DEPTH_CLASSES (-1 for NaN or negative)."""
    depth = np.asarray(depth, dtype=float)
    out = np.full(depth.shape, -1, dtype=np.int64)
    for i, (low, high) in enumerate(DEPTH_CLASSES):
        with np.errstate(invalid="ignore"):
            out[(depth >= low) & (depth < high)] = i
    return out


def point_metrics(truth, pred):
    """MAE, bias (pred - truth), RMSE and R2 over pixels with both values."""
    truth = np.asarray(truth, dtype=float)
    pred = np.asarray(pred, dtype=float)
    ok = np.isfinite(truth) & np.isfinite(pred)
    n = int(ok.sum())
    if n == 0:
        return {"n": 0, "mae_m": None, "bias_m": None, "rmse_m": None, "r2": None}
    err = pred[ok] - truth[ok]
    sst = float(((truth[ok] - truth[ok].mean()) ** 2).sum())
    r2 = 1.0 - float((err**2).sum()) / sst if n >= 2 and sst > 0 else None
    return {
        "n": n,
        "mae_m": _round(np.abs(err).mean()),
        "bias_m": _round(err.mean()),
        "rmse_m": _round(math.sqrt(float((err**2).mean()))),
        "r2": _round(r2),
    }


def range_distance(lo, hi, pred):
    """Distance in metres from an estimate to its zone range (0 inside)."""
    with np.errstate(invalid="ignore"):
        return np.maximum(np.maximum(lo - pred, pred - hi), 0.0)


def range_metrics(lo, hi, pred):
    """Share of estimates inside the zone range and the distance to it."""
    lo = np.asarray(lo, dtype=float)
    hi = np.asarray(hi, dtype=float)
    pred = np.asarray(pred, dtype=float)
    ok = np.isfinite(lo) & np.isfinite(pred)
    n = int(ok.sum())
    if n == 0:
        return {"n": 0, "inside_share": None, "mean_distance_m": None, "median_distance_m": None}
    dist = range_distance(lo[ok], hi[ok], pred[ok])
    return {
        "n": n,
        "inside_share": _round((dist == 0).mean()),
        "mean_distance_m": _round(dist.mean()),
        "median_distance_m": _round(np.median(dist)),
    }


def deeper_consistent(point_depth, zone_lo, zone_hi, limit):
    """Is "deeper than limit" consistent with the truth? Points: depth >= limit; zones: the
    range reaches beyond the limit (hi > limit, always true for an open-ended class)."""
    with np.errstate(invalid="ignore"):
        by_point = point_depth >= limit
        by_zone = zone_hi > limit
    return np.where(np.isfinite(point_depth), by_point, by_zone)


def _truth_beyond(point, lo, hi, depth):
    """(deeper, shallower) than `depth` per pixel; a zone straddling it is neither."""
    with np.errstate(invalid="ignore"):
        is_point = np.isfinite(point)
        deeper = np.where(is_point, point >= depth, lo >= depth)
        shallower = np.where(is_point, point < depth, hi <= depth)
    return deeper, shallower


def limit_flag_metrics(truth, deeper, has_output, limit, scope):
    """Precision and recall of "deeper than the limit" against truth deeper than the limit.

    Points count as deeper when depth >= limit; zones when their lower bound is >= limit and
    as shallower when their upper bound is <= limit; zones straddling the limit are ambiguous
    and left out. Pixels without any output are not scored here (see `no_estimate`).
    """
    truly, truly_not = _truth_beyond(
        truth["point_depth"], truth["zone_lo"], truth["zone_hi"], limit
    )
    base = scope & has_output
    tp = int((base & truly & deeper).sum())
    fp = int((base & truly_not & deeper).sum())
    fn = int((base & truly & ~deeper).sum())
    tn = int((base & truly_not & ~deeper).sum())
    return {
        "tp": tp,
        "fp": fp,
        "fn": fn,
        "tn": tn,
        "ambiguous": int((base & ~truly & ~truly_not).sum()),
        # Share of scored, unambiguous pixels truly deeper: the precision of flagging all.
        "base_rate": _round((tp + fn) / (tp + fp + fn + tn)) if tp + fp + fn + tn else None,
        "precision": _round(tp / (tp + fp)) if tp + fp else None,
        "recall": _round(tp / (tp + fn)) if tp + fn else None,
    }


def drop_off_metrics(truth, value, deeper, scope):
    """Is deep water near the shore recognised as deep? For each reporting depth t (2 and 3 m,
    reporting bins, not product thresholds): the share of truth pixels deeper than t (points
    >= t, zones with lower bound >= t) marked as >= t or "deeper than the limit", and the
    false alarm share over shallow truth (points under 1 m, zones whose midpoint is under
    1 m) marked the same way. Pixels without any output are not scored.

    `hit_by_flag` counts hits only through the flag, which may come from a limit shallower
    than t; it is shown separately so such hits can be discounted.
    """
    point, lo, hi = truth["point_depth"], truth["zone_lo"], truth["zone_hi"]
    has_output = np.isfinite(value) | deeper
    with np.errstate(invalid="ignore"):
        midpoint = np.where(np.isfinite(hi), (lo + hi) / 2.0, lo)
        shallow = np.where(np.isfinite(point), point < SHALLOW_M, midpoint < SHALLOW_M)
    shallow = scope & has_output & shallow
    out = {}
    for t in DROP_OFF_DEPTHS_M:
        deep, _ = _truth_beyond(point, lo, hi, t)
        deep = scope & has_output & deep
        with np.errstate(invalid="ignore"):
            by_value = value >= t
        marked = by_value | deeper
        n_deep, n_shallow = int(deep.sum()), int(shallow.sum())
        out[f"{t:g}m"] = {
            "deep_n": n_deep,
            "hit_share": _round((deep & marked).sum() / n_deep) if n_deep else None,
            "hit_by_flag": int((deep & deeper & ~by_value).sum()),
            "shallow_n": n_shallow,
            "false_alarm_share": _round((shallow & marked).sum() / n_shallow)
            if n_shallow
            else None,
        }
    return out


def evaluate(truth, value, deeper, limit, scope):
    """Accuracy of estimates (`value`, `deeper`, per-pixel `limit`) within the `scope` mask.

    `truth` is a dict of point_depth, zone_lo, zone_hi arrays. A pixel with a point depth is
    scored as a point, otherwise as a zone. Point classes use the measured depth; zone classes
    the midpoint of a closed range or the lower bound of an open one.
    """
    point = truth["point_depth"]
    lo, hi = truth["zone_lo"], truth["zone_hi"]
    is_point = scope & np.isfinite(point)
    is_zone = scope & ~np.isfinite(point) & np.isfinite(lo)
    consistent = deeper_consistent(point, lo, hi, limit)
    with np.errstate(invalid="ignore"):
        zone_key = np.where(np.isfinite(hi), (lo + hi) / 2.0, lo)

    def flags(mask):
        n = int((mask & deeper).sum())
        share = _round(consistent[mask & deeper].mean()) if n else None
        return {"n": n, "consistent_share": share}

    def by_class(mask, key, scorer):
        classes = depth_class_index(key)
        out = {}
        for i, (low, high) in enumerate(DEPTH_CLASSES):
            sel = mask & (classes == i)
            if sel.any():
                out[class_label(low, high)] = scorer(sel) | {"deeper_flags": flags(sel)}
        return out

    def point_scorer(sel):
        return point_metrics(point[sel], value[sel])

    def zone_scorer(sel):
        return range_metrics(lo[sel], hi[sel], value[sel])

    scored = is_point | is_zone
    has_output = np.isfinite(value) | deeper
    numeric = np.isfinite(value) & ~deeper
    with np.errstate(invalid="ignore"):
        bound = np.where(np.isfinite(limit), limit, np.inf)
    beyond, within = _truth_beyond(point, lo, hi, bound)
    missed = scored & beyond & numeric
    beyond_out = scored & beyond & has_output
    within_point, within_zone = is_point & within, is_zone & within
    return {
        "truth_pixels": int(scored.sum()),
        "no_estimate": int((scored & ~np.isfinite(value) & ~deeper).sum()),
        # Truth beyond the model's limit that still got a number: the "missed deep" error.
        "beyond_limit_numeric": {
            "n": int(missed.sum()),
            "share_of_beyond_limit": _round(missed.sum() / beyond_out.sum())
            if beyond_out.any()
            else None,
        },
        # Accuracy where the truth is within the model's limit (points shallower than it,
        # zones wholly above it), so missed deep pixels do not dominate the errors.
        "within_limit": {
            "points": point_scorer(within_point)
            | {"by_class": by_class(within_point, point, point_scorer)},
            "zones": zone_scorer(within_zone)
            | {"by_class": by_class(within_zone, zone_key, zone_scorer)},
        },
        "points": point_scorer(is_point)
        | {"deeper_flags": flags(is_point), "by_class": by_class(is_point, point, point_scorer)},
        "zones": zone_scorer(is_zone)
        | {"deeper_flags": flags(is_zone), "by_class": by_class(is_zone, zone_key, zone_scorer)},
        "limit_flag": limit_flag_metrics(truth, deeper, np.isfinite(value) | deeper, limit, scored),
        "drop_off": drop_off_metrics(truth, value, deeper, scored),
    }


# --- Samples: the pixels a lake contributes ---------------------------------------------------


@dataclass
class Samples:
    """Pixels of one lake: the nearshore strip, the ground truth and the fusion inputs.

    `psdb` maps "<composite>/<ratio>" to pSDB per pixel, `scenes` the same keys to the number
    of scenes with a value per pixel. The `EXTRA_FIELDS` hold the fusion inputs, kept apart
    from the ground truth fields (point_depth, zone_lo, zone_hi) that are used to evaluate.
    """

    rows: np.ndarray
    cols: np.ndarray
    in_strip: np.ndarray
    point_depth: np.ndarray
    zone_lo: np.ndarray
    zone_hi: np.ndarray
    psdb: dict[str, np.ndarray] = field(default_factory=dict)
    scenes: dict[str, np.ndarray] = field(default_factory=dict)
    ice_depth: np.ndarray | None = None
    ice_spread: np.ndarray | None = None
    ice_count: np.ndarray | None = None
    ice_sigma: np.ndarray | None = None
    meas_point: np.ndarray | None = None
    meas_lo: np.ndarray | None = None
    meas_hi: np.ndarray | None = None
    meas_sigma: np.ndarray | None = None
    shore_clear_px: np.ndarray | None = None  # largest tested shore buffer the pixel passes
    width_m: np.ndarray | None = None  # approximate channel width at the pixel
    shore_dist_px: np.ndarray | None = None  # distance to shore (pixels, capped)
    deep_anchor: np.ndarray | None = None  # farther than anchor_deep_m from any shore
    priors: dict[str, np.ndarray] = field(default_factory=dict)  # model prior depths by name

    def __post_init__(self):
        n = len(self.rows)
        for name in EXTRA_FIELDS:
            if getattr(self, name) is None:
                if name == "ice_count":
                    setattr(self, name, np.zeros(n, dtype=np.int32))
                elif name == "shore_clear_px":
                    setattr(self, name, np.full(n, np.inf, dtype=np.float32))
                elif name == "deep_anchor":
                    setattr(self, name, np.zeros(n, dtype=bool))
                else:
                    setattr(self, name, np.full(n, np.nan, dtype=np.float32))

    def buffered(self, shore_buffer_px):
        """The samples with Sentinel-2 pSDB only where the pixel centre is at least
        `shore_buffer_px` pixels inside the shore: mixed land/water pixels give no colour
        estimate. Other sources (laser points, maps, model) are not affected."""
        keep = self.shore_clear_px >= shore_buffer_px
        psdb = {k: np.where(keep, v, np.nan).astype(np.float32) for k, v in self.psdb.items()}
        return dataclasses.replace(self, psdb=psdb)

    @property
    def truth(self):
        return {"point_depth": self.point_depth, "zone_lo": self.zone_lo, "zone_hi": self.zone_hi}

    @property
    def target(self):
        return calibration_target(self.point_depth, self.zone_lo, self.zone_hi)

    @property
    def has_truth(self):
        return has_truth(self.point_depth, self.zone_lo)

    def save(self, path):
        arrays = {
            "rows": self.rows,
            "cols": self.cols,
            "in_strip": self.in_strip,
            "point_depth": self.point_depth,
            "zone_lo": self.zone_lo,
            "zone_hi": self.zone_hi,
        }
        arrays |= {name: getattr(self, name) for name in EXTRA_FIELDS}
        arrays |= {f"psdb:{k}": v for k, v in self.psdb.items()}
        arrays |= {f"scenes:{k}": v for k, v in self.scenes.items()}
        arrays |= {f"prior:{k}": v for k, v in self.priors.items()}
        tmp = path.with_name(path.name + ".tmp.npz")
        np.savez_compressed(tmp, **arrays)
        tmp.replace(path)

    @classmethod
    def load(cls, path):
        with np.load(path) as data:
            psdb = {k[5:]: data[k] for k in data.files if k.startswith("psdb:")}
            scenes = {k[7:]: data[k] for k in data.files if k.startswith("scenes:")}
            priors = {k[6:]: data[k] for k in data.files if k.startswith("prior:")}
            if "prior_depth" in data.files and np.isfinite(data["prior_depth"]).any():
                priors.setdefault("globathy", data["prior_depth"])  # files before priors
            return cls(
                data["rows"],
                data["cols"],
                data["in_strip"],
                data["point_depth"],
                data["zone_lo"],
                data["zone_hi"],
                psdb,
                scenes,
                **{k: data[k] for k in EXTRA_FIELDS if k in data.files},
                priors=priors,
            )


# Fusion inputs beside the ground truth: ICESat-2 (median depth, spread, count, sigma per
# cell), an independent measured map (point depth, zone range, sigma), geometry for
# anchors; model priors are kept in `Samples.priors`.
EXTRA_FIELDS = (
    "ice_depth",
    "ice_spread",
    "ice_count",
    "ice_sigma",
    "meas_point",
    "meas_lo",
    "meas_hi",
    "meas_sigma",
    "shore_clear_px",
    "width_m",
    "shore_dist_px",
    "deep_anchor",
)


def coverage(value, deeper, in_strip, scene_count=None):
    """How much of the nearshore strip gets an estimate, a "deeper than" flag or nothing."""
    n = int(in_strip.sum())
    if n == 0:
        return {"strip_pixels": 0}
    est = int((in_strip & np.isfinite(value)).sum())
    deep = int((in_strip & deeper).sum())
    out = {
        "strip_pixels": n,
        "estimate_share": _round(est / n),
        "deeper_share": _round(deep / n),
        "no_estimate_share": _round((n - est - deep) / n),
    }
    if scene_count is not None:
        seen = scene_count[in_strip]
        seen = seen[seen > 0]
        out["scenes_per_pixel"] = (
            {
                "min": int(seen.min()),
                "median": _round(np.median(seen), 1),
                "max": int(seen.max()),
            }
            if len(seen)
            else None
        )
    return out


def _score_fits(truth, preds, limit, truth_mask, in_strip):
    """{fit: {"lake": metrics, "strip": metrics}} from {fit: (value, deeper)}."""
    return {
        fit: {
            "lake": evaluate(truth, value, deeper, limit, truth_mask),
            "strip": evaluate(truth, value, deeper, limit, truth_mask & in_strip),
        }
        for fit, (value, deeper) in preds.items()
    }


def _empty_preds(n):
    return {fit: (np.full(n, np.nan), np.zeros(n, dtype=bool)) for fit in FITS}


def blocked_cv(samples, key, params):
    """Within-lake accuracy by spatially blocked k-fold cross-validation.

    Models are fitted on the truth pixels of the other folds (whole lake) and scored on the
    held-out fold, both over the whole lake and over the nearshore strip only, for every fit.
    """
    psdb = samples.psdb[key]
    target = samples.target
    truth_mask = samples.has_truth
    idx = np.flatnonzero(truth_mask)
    folds, n_blocks = block_folds(
        samples.rows[idx],
        samples.cols[idx],
        params.pixel_m,
        params.block_m,
        params.folds,
        params.seed,
    )
    if n_blocks < params.folds:
        return {"status": "insufficient_blocks", "blocks": n_blocks}
    fold = np.full(len(psdb), -1, dtype=np.int64)
    fold[idx] = folds
    preds = _empty_preds(len(psdb))
    limit = np.full(len(psdb), np.nan)
    fitted, reasons = 0, Counter()
    for k in range(params.folds):
        train = truth_mask & (fold != k)
        test = fold == k
        model, reason = fit_model(psdb[train], target[train], params)
        if model is None:
            reasons[reason] += 1
            continue
        fitted += 1
        for fit, (value, deeper) in predict_all(model, psdb[test]).items():
            preds[fit][0][test], preds[fit][1][test] = value, deeper
        limit[test] = model.limit_m
    return {
        "status": "ok" if fitted else "no_model",
        "blocks": n_blocks,
        "folds": params.folds,
        "folds_with_model": fitted,
        "fold_failures": dict(reasons),
        "fits": _score_fits(samples.truth, preds, limit, truth_mask, samples.in_strip),
    }


def evaluate_key(samples, key, params):
    """Model on all of a lake's truth, strip coverage per fit and the blocked cross-validation."""
    psdb = samples.psdb[key]
    model, reason = fit_model(psdb, samples.target, params)
    result = {"model": None if model is None else model.to_dict(), "reason": reason}
    preds = _empty_preds(len(psdb)) if model is None else predict_all(model, psdb)
    scenes = samples.scenes.get(key)
    result["coverage"] = {
        fit: coverage(value, deeper, samples.in_strip, scenes)
        for fit, (value, deeper) in preds.items()
    }
    result["cv"] = blocked_cv(samples, key, params)
    return result


def _thin(indices, limit, rng):
    if len(indices) <= limit:
        return indices
    return np.sort(rng.choice(indices, size=limit, replace=False))


def sigma_by_class(pred, target):
    """Robust 1-sigma of S2 residuals (pred - target) per depth class of the PREDICTION (the
    only depth known where the estimate is used); classes with fewer than
    MIN_CLASS_RESIDUALS residuals take the overall value. NaN everywhere if too few."""
    pred = np.asarray(pred, dtype=float)
    target = np.asarray(target, dtype=float)
    ok = np.isfinite(pred) & np.isfinite(target)
    out = np.full(len(DEPTH_CLASSES), np.nan)
    if ok.sum() < MIN_CLASS_RESIDUALS:
        return out
    residual = pred[ok] - target[ok]
    classes = depth_class_index(pred[ok])
    overall = robust_sigma(residual)
    for i in range(len(DEPTH_CLASSES)):
        sel = classes == i
        out[i] = robust_sigma(residual[sel]) if sel.sum() >= MIN_CLASS_RESIDUALS else overall
    out[~(out > 0)] = np.nan
    return out


def class_sigma(value, sigmas):
    """Per-pixel S2 uncertainty from per-class sigmas (NaN where no estimate)."""
    classes = depth_class_index(value)
    out = np.full(len(classes), np.nan)
    ok = classes >= 0
    out[ok] = sigmas[classes[ok]]
    return out


def _sigmas_to_dict(sigmas):
    return {
        class_label(lo, hi): _round(v) for (lo, hi), v in zip(DEPTH_CLASSES, sigmas, strict=True)
    }


def cv_sigmas(psdb, target, rows, cols, params):
    """S2 uncertainty per fit and depth class from blocked cross-validation residuals on the
    calibration cells ({fit: sigmas}, source); in-sample residuals if blocks are too few."""
    ok = np.flatnonzero(np.isfinite(psdb) & np.isfinite(target))
    folds, n_blocks = block_folds(
        rows[ok], cols[ok], params.pixel_m, params.block_m, params.folds, params.seed
    )
    held_out = {fit: np.full(len(ok), np.nan) for fit in FITS}
    if n_blocks >= params.folds:
        for k in range(params.folds):
            train, test = ok[folds != k], folds == k
            model, _ = fit_model(psdb[train], target[train], params)
            if model is None:
                continue
            for fit in FITS:
                held_out[fit][test] = predict(model, psdb[ok[test]], fit)[0]
        return {fit: sigma_by_class(held_out[fit], target[ok]) for fit in FITS}, "blocked_cv"
    model, _ = fit_model(psdb, target, params)
    if model is None:
        return {fit: np.full(len(DEPTH_CLASSES), np.nan) for fit in FITS}, "none"
    return {
        fit: sigma_by_class(predict(model, psdb[ok], fit)[0], target[ok]) for fit in FITS
    }, "in_sample"


def regional_models(lakes, key, params):
    """{lake_id: (Model | None, reason, {fit: sigmas})} calibrated on the ground truth of all
    OTHER lakes.

    This emulates a lake without local depths: its own truth never enters its model nor its
    uncertainty. Every training lake contributes at most `lolo_max_pixels_per_lake` truth
    pixels, so a large lake does not dominate the fit. The per-class uncertainty comes from
    the model's residuals over its training lakes (they include between-lake differences,
    but are in-sample, so somewhat optimistic).
    """
    lakes = [(lake_id, s) for lake_id, s in lakes if key in s.psdb]
    if len(lakes) < 2:
        return {lake_id: (None, "needs_two_lakes", None) for lake_id, _ in lakes}
    rng = np.random.default_rng(params.seed)
    training = []
    for _, s in lakes:
        target = s.target
        ok = np.flatnonzero(np.isfinite(target) & np.isfinite(s.psdb[key]))
        ok = _thin(ok, params.lolo_max_pixels_per_lake, rng)
        training.append((s.psdb[key][ok], target[ok]))
    models = {}
    for i, (lake_id, _) in enumerate(lakes):
        x = np.concatenate([t[0] for j, t in enumerate(training) if j != i])
        y = np.concatenate([t[1] for j, t in enumerate(training) if j != i])
        model, reason = fit_model(x, y, params)
        sigmas = None
        if model is not None:
            sigmas = {fit: sigma_by_class(predict(model, x, fit)[0], y) for fit in FITS}
        models[lake_id] = (model, reason, sigmas)
    return models


@dataclass(frozen=True)
class Anchors:
    """Per-waterbody pSDB anchors from geometry alone (no depths): the shallow edge and the
    optically deep plateau, with the robust spread of the deep pixels."""

    shore: float
    deep: float
    deep_sigma: float
    n_shore: int
    n_deep: int

    @property
    def contrast(self):
        return self.deep - self.shore

    def usable(self, params):
        return (
            self.n_shore >= params.min_anchor_pixels
            and self.n_deep >= params.min_anchor_pixels
            and math.isfinite(self.contrast)
            and self.contrast > params.anchor_min_contrast_sigma * max(self.deep_sigma, 0.0)
            and self.contrast > 0
        )

    def to_dict(self):
        return {
            "shore_psdb": _round(self.shore, 6),
            "deep_psdb": _round(self.deep, 6),
            "deep_sigma_psdb": _round(self.deep_sigma, 6),
            "n_shore": self.n_shore,
            "n_deep": self.n_deep,
        }


def lake_anchors(samples, psdb, params):
    """Anchors of one waterbody from its own pSDB and geometry, never from depths.

    Deep: median pSDB of pixels farther than `anchor_deep_m` from any shore (assumed
    optically deep; wrong for lakes shallow everywhere, which then get a too shallow limit).
    Shore: median pSDB of pixels `shore_anchor_px` (+-0.5) from the shore, i.e. the first
    pure-water ring next to the mixed edge pixels (shallow water near the bank).
    """
    psdb = np.asarray(psdb, dtype=float)
    finite = np.isfinite(psdb)
    with np.errstate(invalid="ignore"):
        ring = finite & (np.abs(samples.shore_dist_px - params.shore_anchor_px) <= 0.5)
    deep = finite & samples.deep_anchor
    return Anchors(
        shore=float(np.median(psdb[ring])) if ring.any() else math.nan,
        deep=float(np.median(psdb[deep])) if deep.any() else math.nan,
        deep_sigma=robust_sigma(psdb[deep]) if deep.any() else math.nan,
        n_shore=int(ring.sum()),
        n_deep=int(deep.sum()),
    )


def normalized_psdb(psdb, anchors):
    """pSDB rescaled so the shallow edge is 0 and the optically deep plateau is 1."""
    return (np.asarray(psdb, dtype=float) - anchors.shore) / anchors.contrast


def anchored_model(regional, anchors, shore_depth_m, params):
    """Transfer only the shape of a regional model to a waterbody with its own anchors.

    The slopes (b of the forward model, m1 of the regression) come from the regional model;
    the offset puts this waterbody's shore anchor at `shore_depth_m` (the typical true depth
    at the anchor ring in the training waterbodies); the limit is where this waterbody's own
    deep anchor sits on the transferred line, and the saturation flag starts k robust sigmas
    of its deep pixels below that plateau.
    """
    b = regional.b
    a = anchors.shore - b * shore_depth_m
    limit = max((anchors.deep - a) / b, 0.0)
    margin = params.saturation_k * anchors.deep_sigma if math.isfinite(anchors.deep_sigma) else 0.0
    return Model(
        m1=regional.m1,
        m0=regional.m1 * anchors.shore - shore_depth_m,
        a=a,
        b=b,
        limit_m=limit,
        limit_reached=True,
        saturation_psdb=anchors.deep - margin,
        noise=anchors.deep_sigma,
        r=regional.r,
        n_pixels=regional.n_pixels,
    )


def _lolo_engine(lakes, key, make):
    """Score every waterbody with a model made without its own truth.

    `make(lake_id, samples)` returns (Model | None, reason, pSDB in the model's space, extra
    info dict). Returns per-waterbody results and pooled scores, both fits.
    """
    per_lake, pooled = {}, []
    for lake_id, s in lakes:
        model, reason, psdb, info = make(lake_id, s)
        if model is None:
            per_lake[lake_id] = {"model": None, "reason": reason} | info
            continue
        preds = predict_all(model, psdb)
        limit = np.full(len(psdb), model.limit_m)
        per_lake[lake_id] = {
            "model": model.to_dict(),
            "reason": None,
            "coverage": {fit: coverage(v, d, s.in_strip) for fit, (v, d) in preds.items()},
            "fits": _score_fits(s.truth, preds, limit, s.has_truth, s.in_strip),
        } | info
        pooled.append((s, preds, limit))
    result = {"status": "ok" if pooled else "no_model", "lakes": per_lake}
    if pooled:
        truth = {
            k: np.concatenate([p[0].truth[k] for p in pooled])
            for k in ("point_depth", "zone_lo", "zone_hi")
        }
        preds = {
            fit: (
                np.concatenate([p[1][fit][0] for p in pooled]),
                np.concatenate([p[1][fit][1] for p in pooled]),
            )
            for fit in FITS
        }
        limit = np.concatenate([p[2] for p in pooled])
        truth_mask = has_truth(truth["point_depth"], truth["zone_lo"])
        strip = np.concatenate([p[0].in_strip for p in pooled])
        result["lakes_scored"] = len(pooled)
        result["pooled"] = _score_fits(truth, preds, limit, truth_mask, strip)
    return result


def leave_one_lake_out(lakes, key, params, models=None):
    """Accuracy for a lake without local truth: calibrate on all other lakes, score this one.

    `lakes` is [(lake_id, Samples)]; `models` may pass precomputed `regional_models`.
    """
    lakes = [(lake_id, s) for lake_id, s in lakes if key in s.psdb]
    if len(lakes) < 2:
        return {"status": "needs_two_lakes", "lakes": len(lakes)}
    models = regional_models(lakes, key, params) if models is None else models

    def make(lake_id, s):
        model, reason, _ = models[lake_id]
        return model, reason, s.psdb[key], {}

    return _lolo_engine(lakes, key, make)


def lolo_variants(lakes, key, params, models=None):
    """Calibrations for a waterbody without local depths, side by side (none uses the
    held-out waterbody's truth):

    - "raw": regional model on raw pSDB pooled from the other waterbodies;
    - "normalized": regional model on pSDB normalised per waterbody by its own anchors
      (`lake_anchors`: shallow edge -> 0, optically deep plateau -> 1);
    - "anchored": the raw regional model's slopes, with offset and limit from the held-out
      waterbody's own anchors (`anchored_model`);
    - "prior_calibrated:<name>": Sentinel-2 calibrated on the waterbody's own model prior
      depths (only where that prior has a raster; a coarse model, not a measurement).
    """
    lakes = [(lake_id, s) for lake_id, s in lakes if key in s.psdb]
    if len(lakes) < 2:
        return {"status": "needs_two_lakes", "lakes": len(lakes)}
    models = regional_models(lakes, key, params) if models is None else models
    anchors = {lake_id: lake_anchors(s, s.psdb[key], params) for lake_id, s in lakes}
    out = {"raw": leave_one_lake_out(lakes, key, params, models)}

    rng = np.random.default_rng(params.seed)
    norm_train, shore_depths = {}, {}
    for lake_id, s in lakes:
        target = s.target
        anchor = anchors[lake_id]
        ring = np.isfinite(target) & (np.abs(s.shore_dist_px - params.shore_anchor_px) <= 0.5)
        shore_depths[lake_id] = target[ring]
        if not anchor.usable(params):
            continue
        q = normalized_psdb(s.psdb[key], anchor)
        ok = np.flatnonzero(np.isfinite(target) & np.isfinite(q))
        ok = _thin(ok, params.lolo_max_pixels_per_lake, rng)
        norm_train[lake_id] = (q[ok], target[ok])

    def anchor_info(lake_id):
        return {"anchors": anchors[lake_id].to_dict()}

    def make_normalized(lake_id, s):
        if not anchors[lake_id].usable(params):
            return None, "no_usable_anchors", None, anchor_info(lake_id)
        others = [v for k, v in norm_train.items() if k != lake_id]
        if not others:
            return None, "no_training_waterbodies", None, anchor_info(lake_id)
        x = np.concatenate([o[0] for o in others])
        y = np.concatenate([o[1] for o in others])
        model, reason = fit_model(x, y, params)
        return model, reason, normalized_psdb(s.psdb[key], anchors[lake_id]), anchor_info(lake_id)

    def make_anchored(lake_id, s):
        regional, reason, _ = models[lake_id]
        if regional is None:
            return None, reason, None, anchor_info(lake_id)
        if not anchors[lake_id].usable(params):
            return None, "no_usable_anchors", None, anchor_info(lake_id)
        depths = np.concatenate([v for k, v in shore_depths.items() if k != lake_id])
        # The stated assumption (depth ~ 0 at the water edge) when no training depths exist.
        shore_depth = float(np.median(depths)) if len(depths) else 0.0
        model = anchored_model(regional, anchors[lake_id], shore_depth, params)
        info = anchor_info(lake_id) | {"shore_anchor_depth_m": _round(shore_depth)}
        return model, None, s.psdb[key], info

    def make_prior(name):
        def make(lake_id, s):
            if name not in s.priors or not np.isfinite(s.priors[name]).any():
                return None, "no_prior", None, {}
            local = local_calibration(s, s.psdb[key], s.priors[name].astype(float), params)
            return local["model"], local["reason"], s.psdb[key], {}

        return make

    out["normalized"] = _lolo_engine(lakes, key, make_normalized)
    out["anchored"] = _lolo_engine(lakes, key, make_anchored)
    for name in sorted({n for _, s in lakes for n in s.priors}):
        out[f"prior_calibrated:{name}"] = _lolo_engine(lakes, key, make_prior(name))
    return out


@dataclass
class Source:
    """One depth source on the sample pixels. `sigma` is the 1-sigma uncertainty of `value`
    (NaN = unknown: the value is not blended); `limit` is set where `deeper` is."""

    code: str  # PROVENANCE label
    value: np.ndarray
    deeper: np.ndarray
    limit: np.ndarray
    sigma: np.ndarray
    blendable: bool = True
    quality_ok: np.ndarray | None = None  # passes the satellite quality gate (None: all)

    @property
    def has_output(self):
        return np.isfinite(self.value) | self.deeper


def fuse(sources, mode="priority"):
    """Fused depth from sources ordered by trust: (value, deeper, limit, provenance code).

    The sources fill each other's gaps: each cell is claimed by the first source with a
    number or a "deeper than X" flag. With the order measured > ICESat-2 > Sentinel-2 >
    model priors, a laser depth overrides a Sentinel-2 flag (the laser may see deeper than
    the optical limit), measured maps are never overridden and the coarse model priors
    (GLOBathy, 3D-LAKES; their order from `rank_priors`) only fill cells with nothing else.

    "blend": where the claiming source gives a number with a known sigma, every blendable
    source with a number and a sigma in that cell is averaged with weights 1 / sigma^2.
    Model priors are never blended (lowest weight); a number with unknown sigma
    (e.g. a measured point without sigma_m) is kept as it is. In a cell claimed by a measured
    map, a satellite source joins the blend only where it passes the quality gate
    (`quality_ok`); below the gate the measured map wins outright, so a poor satellite value
    never pulls the map value.
    """
    return fuse_detail(sources, mode)[:4]


def fuse_detail(sources, mode="priority"):
    """`fuse` plus the 1-sigma uncertainty of each fused number (the claiming source's sigma,
    or 1 / sqrt(sum of weights) for a blend; NaN when unknown) and the index of the claiming
    source (-1: none). Returns (value, deeper, limit, code, sigma, winner)."""
    if mode not in FUSION_MODES:
        raise ValueError(f"unknown fusion mode {mode!r}")
    n = len(sources[0].value)
    winner = np.full(n, -1, dtype=np.int64)
    value = np.full(n, np.nan)
    deeper = np.zeros(n, dtype=bool)
    limit = np.full(n, np.nan)
    code = np.zeros(n, dtype=np.int8)
    winner_sigma = np.full(n, np.nan)
    claimed = np.zeros(n, dtype=bool)
    for index, source in enumerate(sources):
        take = ~claimed & source.has_output
        winner[take] = index
        value[take] = source.value[take]
        deeper[take] = source.deeper[take]
        limit[take] = np.where(source.deeper[take], source.limit[take], np.nan)
        code[take] = PROVENANCE.index(source.code)
        winner_sigma[take] = source.sigma[take]
        claimed |= take
    sigma = winner_sigma.copy()
    blendable = np.array([src.blendable for src in sources] + [False])
    winner_sigma[~blendable[winner]] = np.nan
    if mode == "blend":
        weight = np.zeros(n)
        weighted = np.zeros(n)
        count = np.zeros(n, dtype=np.int64)
        by_map = code == PROVENANCE.index("measured")
        for source in sources:
            if not source.blendable:
                continue
            with np.errstate(invalid="ignore", divide="ignore"):
                ok = np.isfinite(source.value) & np.isfinite(source.sigma) & (source.sigma > 0)
            if source.code != "measured" and source.quality_ok is not None:
                ok &= ~by_map | source.quality_ok
            w = np.where(ok, 1.0 / np.where(ok, source.sigma, 1.0) ** 2, 0.0)
            weight += w
            weighted += np.where(ok, w * np.where(ok, source.value, 0.0), 0.0)
            count += ok
        mix = np.isfinite(value) & ~deeper & np.isfinite(winner_sigma) & (count >= 2)
        value[mix] = weighted[mix] / weight[mix]
        sigma[mix] = 1.0 / np.sqrt(weight[mix])
        code[mix] = PROVENANCE.index("blend")
    return value, deeper, limit, code, sigma, winner


def quality_gate(sigma, gate_sigma_m, model_r=math.inf, gate_min_r=-math.inf):
    """Cells whose satellite value is good enough to be blended with a measured map: known
    1-sigma uncertainty <= `gate_sigma_m` and, for Sentinel-2, model r >= `gate_min_r`."""
    sigma = np.asarray(sigma, dtype=float)
    with np.errstate(invalid="ignore"):
        ok = np.isfinite(sigma) & (sigma <= gate_sigma_m)
    return ok & bool(model_r >= gate_min_r)


def gate_variants(params):
    """(name, gate sigma, gate r) of the blends evaluated with measured maps."""
    out = [("blend", params.gate_sigma_m, params.gate_min_r)]
    out += [(f"blend_gate_{g:g}m", g, params.gate_min_r) for g in params.gate_report_sigmas_m]
    return out + [("blend_ungated", math.inf, -math.inf)]


def gated(source, gate_sigma_m, gate_min_r, model_r=math.inf):
    return dataclasses.replace(
        source, quality_ok=quality_gate(source.sigma, gate_sigma_m, model_r, gate_min_r)
    )


def split_icesat2_code(code, s2_value):
    """ICESat-2 cells where Sentinel-2 gives no number (cloud, no signal, "deeper than")."""
    code = code.copy()
    lonely = (code == PROVENANCE.index("icesat2_direct")) & ~np.isfinite(s2_value)
    code[lonely] = PROVENANCE.index("icesat2_only_no_s2")
    return code


def measured_source(point, lo, hi, point_sigma=None):
    """A measured depth map as a source: point depths (sigma from sigma_m, else unknown, so
    authoritative and not blended), closed zones at their midpoint with the sigma of a
    uniform distribution over the class ((hi - lo) / sqrt(12)), the open-ended deepest
    class as "deeper than lo"."""
    point = np.asarray(point, dtype=float)
    lo = np.asarray(lo, dtype=float)
    hi = np.asarray(hi, dtype=float)
    n = len(point)
    point_sigma = np.full(n, np.nan) if point_sigma is None else np.asarray(point_sigma, float)
    is_point = np.isfinite(point)
    with np.errstate(invalid="ignore"):
        closed = np.isfinite(lo) & np.isfinite(hi)
        value = np.where(is_point, point, np.where(closed, (lo + hi) / 2.0, np.nan))
        sigma = np.where(is_point, point_sigma, np.where(closed, (hi - lo) / math.sqrt(12), np.nan))
        deeper = ~is_point & np.isfinite(lo) & np.isinf(hi)
    return Source("measured", value, deeper, np.where(deeper, lo, np.nan), sigma)


def icesat2_source(samples):
    n = len(samples.rows)
    return Source(
        "icesat2_direct",
        samples.ice_depth.astype(float),
        np.zeros(n, dtype=bool),
        np.full(n, np.nan),
        samples.ice_sigma.astype(float),
    )


def prior_source(samples, name):
    n = len(samples.rows)
    return Source(
        "model_prior",
        samples.priors[name].astype(float),
        np.zeros(n, dtype=bool),
        np.full(n, np.nan),
        np.full(n, np.nan),
        blendable=False,
    )


def prior_error(lakes, name):
    """Mean absolute error of a model prior against ground truth over the nearshore strips
    of `lakes` (points: |prior - depth|, zones: distance to the class range), or None."""
    errors = []
    for _, s in lakes:
        if name not in s.priors:
            continue
        value = s.priors[name].astype(float)
        scope = s.in_strip & np.isfinite(value)
        points = scope & np.isfinite(s.point_depth)
        zones = scope & ~np.isfinite(s.point_depth) & np.isfinite(s.zone_lo)
        errors.append(np.abs(value[points] - s.point_depth[points]))
        errors.append(range_distance(s.zone_lo[zones], s.zone_hi[zones], value[zones]))
    errors = np.concatenate(errors) if errors else np.zeros(0)
    return float(errors.mean()) if len(errors) else None


def rank_priors(lakes, names, exclude=None):
    """Trust order of model priors for one waterbody: lower error on the OTHER waterbodies
    first (its own truth is never used), priors that cannot be checked last, then by name."""
    others = [(lake_id, s) for lake_id, s in lakes if lake_id != exclude]
    scored = [(prior_error(others, name), name) for name in names]
    return [name for error, name in sorted(scored, key=lambda e: (e[0] is None, e[0] or 0, e[1]))]


def s2_source(model, sigmas, psdb, fit, code):
    value, deeper = predict(model, psdb, fit)
    sigma = class_sigma(value, sigmas[fit]) if sigmas else np.full(len(value), np.nan)
    return Source(code, value, deeper, np.full(len(value), model.limit_m), sigma)


def local_calibration(samples, psdb, target, params):
    """Sentinel-2 calibrated on this lake's own fusion depths (ICESat-2 and/or measured):
    {model, reason, sigmas, sigma_source}. Never given ground truth used for evaluation."""
    cells = np.isfinite(target) & np.isfinite(psdb)
    out = {"model": None, "sigmas": None, "sigma_source": None, "cells": int(cells.sum())}
    if not np.isfinite(target).any():
        return out | {"reason": "no_local_depths"}
    if cells.sum() < params.min_local_pixels:
        return out | {"reason": "insufficient_local_pixels"}
    local_params = dataclasses.replace(params, min_calibration_pixels=params.min_local_pixels)
    model, reason = fit_model(np.where(cells, psdb, np.nan), target, local_params)
    if model is None:
        return out | {"reason": reason}
    sigmas, source = cv_sigmas(
        np.where(cells, psdb, np.nan), target, samples.rows, samples.cols, local_params
    )
    return out | {"model": model, "reason": None, "sigmas": sigmas, "sigma_source": source}


def _first_finite(*arrays):
    out = np.full(len(arrays[0]), np.nan)
    for array in arrays:
        out = np.where(np.isfinite(out), out, array)
    return out


def _share(mask, strip):
    n = int(strip.sum())
    return _round((mask & strip).sum() / n) if n else None


def fusion_coverage(strip, alone, value, deeper, code):
    """Share of the strip with any depth (number or "deeper than") per source alone and
    fused, and the internal provenance shares. `alone` maps names to output masks (None:
    the source is unavailable for this lake). With a measured map, `added_beyond_measured`
    is the share of the strip that the fused grid covers and the map (often partial) does
    not."""
    fused = np.isfinite(value) | deeper
    out = {
        "strip_pixels": int(strip.sum()),
        **{
            f"{name}_alone": None if mask is None else _share(mask, strip)
            for name, mask in alone.items()
        },
        "fused": _share(fused, strip),
        "provenance": {label: _share(code == i, strip) for i, label in enumerate(PROVENANCE)},
    }
    if alone.get("measured") is not None:
        out["added_beyond_measured"] = _share(fused & ~alone["measured"], strip)
    return out


def _calibration_info(calibration, calibrated_on):
    model = calibration["model"]
    return {
        "model": None if model is None else model.to_dict(),
        "reason": calibration["reason"],
        "calibrated_on": calibrated_on,
        "cells": calibration["cells"],
        "sigma_source": calibration["sigma_source"],
        "sigma_by_class_m": None
        if calibration["sigmas"] is None
        else {fit: _sigmas_to_dict(v) for fit, v in calibration["sigmas"].items()},
    }


def fusion_report(samples, key, params, regional, prior_order=None):
    """Each depth source alone and fused for one lake, scored against ground truth.

    Satellites only (the lake's measured map is held out by lake): ICESat-2, Sentinel-2
    calibrated on the lake's ICESat-2 ("s2_local", else "s2_regional" from other lakes),
    each model prior ("prior:<name>", in `prior_order`), and their fusion. With measured maps ("with_measured"): the lake's own measured
    map (= its ground truth) is used only under spatial block hold-out: for each fold of
    `block_m` blocks the map minus that fold calibrates Sentinel-2 and enters the fused grid,
    and only the held-out fold is scored, so no cell is judged against its own input. An
    independent measured map (another source, --measured) is used in full. Fusion is per
    cell over the whole strip, so a partial map covers its own cells, satellites the rest,
    and the map still calibrates Sentinel-2 for the whole lake; the block hold-out emulates
    the uncovered part. Coverage with measured maps (map share and what the fusion adds
    beyond it) is reported without hold-out: it is not an accuracy figure.

    Returns (report, predictions by pooled name).
    """
    n = len(samples.rows)
    psdb = samples.psdb.get(key, np.full(n, np.nan, dtype=np.float32)).astype(float)
    truth, truth_mask, strip = samples.truth, samples.has_truth, samples.in_strip
    no_flag, no_limit = np.zeros(n, dtype=bool), np.full(n, np.nan)

    def scored(value, deeper, limit, scope=truth_mask):
        return {
            "lake": evaluate(truth, value, deeper, limit, scope),
            "strip": evaluate(truth, value, deeper, limit, scope & strip),
        }

    ice = icesat2_source(samples)
    order = [n for n in (prior_order or sorted(samples.priors)) if n in samples.priors]
    priors = [prior_source(samples, name) for name in order]
    independent = measured_source(
        samples.meas_point, samples.meas_lo, samples.meas_hi, samples.meas_sigma
    )
    regional_model, regional_reason, regional_sigmas = regional
    has_regional = regional_model is not None

    local = local_calibration(samples, psdb, ice.value, params)
    if local["model"] is not None:
        s2_model, s2_sigmas, s2_code = local["model"], local["sigmas"], "s2_local"
    elif has_regional:
        s2_model, s2_sigmas, s2_code = regional_model, regional_sigmas, "s2_regional"
    else:
        s2_model, s2_sigmas, s2_code = None, None, "none"
    report = {
        "s2_source": s2_code,
        "sources": {
            "icesat2": {
                "cells": int(np.isfinite(ice.value).sum()),
                "strip_cells": int((np.isfinite(ice.value) & strip).sum()),
                "median_spread_m": _round(np.nanmedian(samples.ice_spread))
                if np.isfinite(samples.ice_spread).any()
                else None,
                "median_sigma_m": _round(np.nanmedian(ice.sigma))
                if np.isfinite(ice.sigma).any()
                else None,
                "metrics": scored(ice.value, no_flag, no_limit),
            },
            **{
                f"prior:{name}": {
                    "cells": int(np.isfinite(prior.value).sum()),
                    "strip_cells": int((np.isfinite(prior.value) & strip).sum()),
                    "metrics": scored(prior.value, no_flag, no_limit),
                }
                for name, prior in zip(order, priors, strict=True)
            },
            "measured_independent": {
                "cells": int(independent.has_output.sum()),
                "strip_cells": int((independent.has_output & strip).sum()),
                "metrics": scored(independent.value, independent.deeper, independent.limit),
            },
        },
        "prior_order": order,
        "s2_local": _calibration_info(local, ["icesat2"]),
        "s2_regional": {
            "model": regional_model.to_dict() if has_regional else None,
            "reason": regional_reason,
            "sigma_by_class_m": None
            if regional_sigmas is None
            else {fit: _sigmas_to_dict(v) for fit, v in regional_sigmas.items()},
        },
        "fits": {},
    }
    preds = {
        "icesat2": (ice.value, no_flag, no_limit),
        **{
            f"prior:{name}": (prior.value, no_flag, no_limit)
            for name, prior in zip(order, priors, strict=True)
        },
        "measured_independent": (independent.value, independent.deeper, independent.limit),
    }
    for fit in FITS:
        entry = {"fused": {}, "coverage": {}}
        regional_s2 = None
        if local["model"] is not None:
            src = s2_source(local["model"], local["sigmas"], psdb, fit, "s2_local")
            entry["s2_local"] = scored(src.value, src.deeper, src.limit)
            preds[f"s2_local/{fit}"] = (src.value, src.deeper, src.limit)
        if has_regional:
            regional_s2 = s2_source(regional_model, regional_sigmas, psdb, fit, "s2_regional")
            entry["s2_regional"] = scored(regional_s2.value, regional_s2.deeper, regional_s2.limit)
            preds[f"s2_regional/{fit}"] = (regional_s2.value, regional_s2.deeper, regional_s2.limit)
        s2 = None if s2_model is None else s2_source(s2_model, s2_sigmas, psdb, fit, s2_code)
        sources = [ice] + ([s2] if s2 is not None else []) + priors
        alone = {
            "icesat2": np.isfinite(ice.value),
            "s2_regional": None if regional_s2 is None else regional_s2.has_output,
            **{
                f"prior:{name}": np.isfinite(prior.value)
                for name, prior in zip(order, priors, strict=True)
            },
        }
        for mode in FUSION_MODES:
            value, deeper, limit, code = fuse(sources, mode)
            code = split_icesat2_code(code, s2.value if s2 is not None else np.full(n, np.nan))
            entry["fused"][mode] = scored(value, deeper, limit)
            entry["coverage"][mode] = fusion_coverage(strip, alone, value, deeper, code)
            preds[f"fused_{mode}/{fit}"] = (value, deeper, limit)
        report["fits"][fit] = entry
    with_measured, measured_preds = _with_measured(
        samples, psdb, params, regional, ice, priors, independent, scored
    )
    report["with_measured"] = with_measured
    preds |= measured_preds
    return report, preds


def _with_measured(samples, psdb, params, regional, ice, priors, independent, scored):
    """The lake's measured map under spatial block hold-out (see `fusion_report`)."""
    n = len(samples.rows)
    truth_mask, strip = samples.has_truth, samples.in_strip
    regional_model, _, regional_sigmas = regional
    idx = np.flatnonzero(truth_mask)
    folds, n_blocks = block_folds(
        samples.rows[idx],
        samples.cols[idx],
        params.pixel_m,
        params.block_m,
        params.folds,
        params.seed,
    )
    info = {
        "holdout": "spatial_block",
        # The lake's own map is held out of the scored cells, so the quality gate can only
        # change scores where an independent measured map covers them.
        "gates": [
            {"name": name, "sigma_m": _round(g), "min_r": _round(r)}
            for name, g, r in gate_variants(params)
        ],
        "independent_measured": "independent_source" if independent.has_output.any() else None,
        "blocks": n_blocks,
        "folds": params.folds,
    }
    if n_blocks < params.folds:
        return info | {"status": "insufficient_blocks"}, {}
    fold = np.full(n, -1, dtype=np.int64)
    fold[idx] = folds
    variants = [("priority", None, None), *gate_variants(params)]
    held = {
        name: (np.full(n, np.nan), np.zeros(n, dtype=bool), np.full(n, np.nan))
        for fit in FITS
        for name in (
            f"s2_local_measured/{fit}",
            *(f"fused_measured_{v[0]}/{fit}" for v in variants),
        )
    }
    local_folds = Counter()
    for k in range(params.folds):
        train = truth_mask & (fold != k)
        test = fold == k
        own = measured_source(
            np.where(train, samples.point_depth, np.nan),
            np.where(train, samples.zone_lo, np.nan),
            np.where(train, samples.zone_hi, np.nan),
        )
        target = _first_finite(ice.value, independent.value, own.value)
        local = local_calibration(samples, psdb, target, params)
        if local["model"] is not None:
            local_folds["s2_local"] += 1
            model, sigmas, code = local["model"], local["sigmas"], "s2_local"
        elif regional_model is not None:
            local_folds["s2_regional"] += 1
            model, sigmas, code = regional_model, regional_sigmas, "s2_regional"
        else:
            local_folds["none"] += 1
            model = None
        for fit in FITS:
            s2 = None if model is None else s2_source(model, sigmas, psdb, fit, code)
            if s2 is not None and code == "s2_local":
                _assign(held[f"s2_local_measured/{fit}"], test, s2.value, s2.deeper, s2.limit)
            for name, gate_sigma, gate_r in variants:
                satellites = [ice] + ([s2] if s2 is not None else [])
                if gate_sigma is not None:
                    satellites = [
                        gated(src, gate_sigma, gate_r, model.r if src is s2 else math.inf)
                        for src in satellites
                    ]
                sources = [independent, own, *satellites, *priors]
                mode = "priority" if gate_sigma is None else "blend"
                value, deeper, limit, _ = fuse(sources, mode)
                _assign(held[f"fused_measured_{name}/{fit}"], test, value, deeper, limit)
    info |= {"status": "ok", "s2_per_fold": dict(local_folds), "fits": {}}
    full_own = measured_source(samples.point_depth, samples.zone_lo, samples.zone_hi)
    full_target = _first_finite(ice.value, independent.value, full_own.value)
    full_local = local_calibration(samples, psdb, full_target, params)
    info["s2_local_full"] = _calibration_info(full_local, ["icesat2", "measured"])
    for fit in FITS:
        entry = {
            "s2_local": scored(*held[f"s2_local_measured/{fit}"]),
            "fused": {v[0]: scored(*held[f"fused_measured_{v[0]}/{fit}"]) for v in variants},
            "coverage": {},
        }
        if full_local["model"] is not None:
            s2 = s2_source(full_local["model"], full_local["sigmas"], psdb, fit, "s2_local")
        elif regional_model is not None:
            s2 = s2_source(regional_model, regional_sigmas, psdb, fit, "s2_regional")
        else:
            s2 = None
        sources = [independent, full_own, ice] + ([s2] if s2 is not None else []) + priors
        alone = {"measured": full_own.has_output | independent.has_output}
        for mode in FUSION_MODES:
            value, deeper, _, code = fuse(sources, mode)
            code = split_icesat2_code(code, s2.value if s2 is not None else np.full(n, np.nan))
            entry["coverage"][mode] = fusion_coverage(strip, alone, value, deeper, code)
        info["fits"][fit] = entry
    preds = {
        name: arrays for name, arrays in held.items() if np.any(np.isfinite(arrays[0]) | arrays[1])
    }
    return info, preds


def _assign(target, mask, value, deeper, limit):
    target[0][mask] = value[mask]
    target[1][mask] = deeper[mask]
    target[2][mask] = limit[mask]


def pooled_scores(items):
    """Scores over several lakes at once: items are [(Samples, value, deeper, limit)]."""
    truth = {
        k: np.concatenate([it[0].truth[k] for it in items])
        for k in ("point_depth", "zone_lo", "zone_hi")
    }
    value = np.concatenate([it[1] for it in items])
    deeper = np.concatenate([it[2] for it in items])
    limit = np.concatenate([it[3] for it in items])
    strip = np.concatenate([it[0].in_strip for it in items])
    truth_mask = has_truth(truth["point_depth"], truth["zone_lo"])
    return {
        "lakes": len(items),
        "strip_coverage": _share(np.isfinite(value) | deeper, strip),
        "lake": evaluate(truth, value, deeper, limit, truth_mask),
        "strip": evaluate(truth, value, deeper, limit, truth_mask & strip),
    }


def fusion_summary(lakes, key, params, models):
    """Per-lake fusion reports and pooled scores per source and variant (names in
    `fusion_report`); each pooled entry covers the lakes where that source exists."""
    per_lake, pooled = {}, {}
    for lake_id, s in lakes:
        if key not in s.psdb:
            continue
        regional = models.get(lake_id, (None, "needs_two_lakes", None))
        order = rank_priors(lakes, sorted(s.priors), exclude=lake_id)
        report, preds = fusion_report(s, key, params, regional, order)
        per_lake[lake_id] = report
        for name, (value, deeper, limit) in preds.items():
            if not (np.isfinite(value).any() or deeper.any()):
                continue
            pooled.setdefault(name, []).append((s, value, deeper, limit))
    return {
        "key": key,
        "lakes": per_lake,
        "pooled": {name: pooled_scores(items) for name, items in sorted(pooled.items())},
    }


def attribution(years):
    years = sorted({str(y) for y in years})
    return f"Contains modified Copernicus Sentinel data {', '.join(years)}" if years else None


# --- Ground truth input -------------------------------------------------------------------------


@dataclass
class GroundTruth:
    header: dict
    lon: np.ndarray
    lat: np.ndarray
    depth: np.ndarray
    zones: list  # [(GeoJSON geometry, lo, hi|None)]
    sigma: np.ndarray | None = None  # optional per-point 1-sigma depth uncertainty ("sigma_m")


def _open_text(path):
    path = Path(path)
    if path.suffix == ".gz":
        return gzip.open(path, "rt", encoding="utf-8")
    return path.open(encoding="utf-8")


def read_ground_truth(path):
    """Read one lake's ground truth NDJSON (header line, then point and zone lines).

    Invalid depths raise: a broken input must not silently shrink the calibration set.
    """
    lon, lat, depth, zones, sigma = [], [], [], [], []
    header = None
    with _open_text(path) as lines:
        for number, line in enumerate(lines, start=1):
            if not line.strip():
                continue
            record = json.loads(line)
            if header is None:
                if "lake_id" not in record or "geometry" not in record:
                    raise ValueError(f"{path}: first line must be the lake header")
                header = record
                continue
            kind = record.get("type")
            if kind == "point":
                d = float(record["depth_m"])
                if not (math.isfinite(d) and d >= 0):
                    raise ValueError(f"{path}:{number}: invalid depth {d}")
                lon.append(float(record["lon"]))
                lat.append(float(record["lat"]))
                depth.append(d)
                sd = record.get("sigma_m")
                sd = math.nan if sd is None else float(sd)
                if not (math.isnan(sd) or (math.isfinite(sd) and sd > 0)):
                    raise ValueError(f"{path}:{number}: invalid sigma_m {sd}")
                sigma.append(sd)
            elif kind == "zone":
                low = float(record["depth_min_m"])
                high = record.get("depth_max_m")
                high = None if high is None else float(high)
                if not (math.isfinite(low) and low >= 0) or (
                    high is not None and not (math.isfinite(high) and high > low)
                ):
                    raise ValueError(f"{path}:{number}: invalid zone range {low}..{high}")
                zones.append((record["geometry"], low, high))
            else:
                raise ValueError(f"{path}:{number}: unknown record type {kind!r}")
    if header is None:
        raise ValueError(f"{path}: empty ground truth file")
    return GroundTruth(
        header, np.array(lon), np.array(lat), np.array(depth), zones, np.array(sigma)
    )


def is_icesat2(header):
    return str(header.get("source") or "").startswith(ICESAT2_SOURCE_PREFIX)


def read_icesat2(paths):
    """Merged ICESat-2 depth points of one lake from one or more NDJSON files.

    Only point records are accepted; an optional "sigma_m" (1-sigma depth uncertainty, m)
    is used for blending, other extra keys (e.g. confidence) are ignored. Files whose
    header is not an ICESat-2 source are refused, so ground truth can never be read here.
    """
    headers, lon, lat, depth, sigma = [], [], [], [], []
    for path in paths:
        data = read_ground_truth(path)
        if not is_icesat2(data.header):
            raise ValueError(f"{path}: not an ICESat-2 file (source {data.header.get('source')!r})")
        if data.zones:
            raise ValueError(f"{path}: ICESat-2 input must contain points only")
        headers.append({k: v for k, v in data.header.items() if k != "geometry"})
        lon.append(data.lon)
        lat.append(data.lat)
        depth.append(data.depth)
        sigma.append(data.sigma)
    if not headers:
        return None
    return {
        "headers": headers,
        "lon": np.concatenate(lon),
        "lat": np.concatenate(lat),
        "depth": np.concatenate(depth),
        "sigma": np.concatenate(sigma),
    }


def read_header(path):
    with _open_text(path) as lines:
        for line in lines:
            if line.strip():
                return json.loads(line)
    raise ValueError(f"{path}: empty file")


def split_inputs(paths, icesat2_paths=(), measured_paths=()):
    """(ground truth files, {lake_id: [ICESat-2 files]}, {lake_id: [measured files]}).

    ICESat-2 files given among the ground truth paths are recognised by their header and
    moved to the ICESat-2 side; --icesat2 files must be ICESat-2, --measured files must not.
    """
    truth, ice, measured = [], {}, {}
    for path in paths:
        header = read_header(path)
        if is_icesat2(header):
            ice.setdefault(str(header["lake_id"]), []).append(path)
        else:
            truth.append(path)
    for path in icesat2_paths:
        header = read_header(path)
        if not is_icesat2(header):
            raise ValueError(f"{path}: --icesat2 file without an ICESat-2 source")
        ice.setdefault(str(header["lake_id"]), []).append(path)
    for path in measured_paths:
        header = read_header(path)
        if is_icesat2(header):
            raise ValueError(f"{path}: ICESat-2 file given as --measured")
        measured.setdefault(str(header["lake_id"]), []).append(path)
    return truth, ice, measured


def read_measured(paths, truth_source):
    """Independent measured maps of one lake (points and zones), or None.

    A file with the same source as the lake's ground truth is not independent: it is skipped
    here (the ground truth map enters the fusion only under spatial block hold-out).
    Returns (data, skipped file names).
    """
    used, skipped = [], []
    for path in paths:
        data = read_ground_truth(path)
        if data.header.get("source") == truth_source:
            skipped.append(Path(path).name)
        else:
            used.append((path, data))
    if not used:
        return None, skipped
    return {
        "files": [Path(p).name for p, _ in used],
        "headers": [{k: v for k, v in d.header.items() if k != "geometry"} for _, d in used],
        "lon": np.concatenate([d.lon for _, d in used]),
        "lat": np.concatenate([d.lat for _, d in used]),
        "depth": np.concatenate([d.depth for _, d in used]),
        "sigma": np.concatenate([d.sigma for _, d in used]),
        "zones": [z for _, d in used for z in d.zones],
    }, skipped


def model_prior_file(location, header):
    """A model prior raster for a waterbody: a single mosaic file, or in a directory one of
    `<hylak_id>_bathymetry.tif` (GLOBathy naming), `<hylak_id>.tif` (header "hylak_id") or
    `<lake_id>.tif` (lake_id made file-safe). None if absent."""
    if location is None:
        return None
    location = Path(location)
    if location.is_file():
        return location
    candidates = []
    if header.get("hylak_id") is not None:
        candidates.append(location / f"{header['hylak_id']}_bathymetry.tif")
        candidates.append(location / f"{header['hylak_id']}.tif")
    candidates.append(location / f"{safe_name(header['lake_id'])}.tif")
    return next((c for c in candidates if c.is_file()), None)


def parse_model_priors(values, globathy=None):
    """{name: path} from NAME=PATH strings; --globathy PATH is NAME=globathy."""
    out = {}
    for value in values or []:
        name, sep, path = str(value).partition("=")
        if not sep or not re.fullmatch(r"[a-z0-9][a-z0-9_-]*", name) or not path:
            raise ValueError(f"model prior must look like name=PATH, got {value!r}")
        if name in out:
            raise ValueError(f"model prior {name!r} given twice")
        out[name] = Path(path)
    if globathy is not None:
        if "globathy" in out:
            raise ValueError("--globathy and --model-prior globathy=... both given")
        out["globathy"] = Path(globathy)
    return out


def read_prior(path, crs, transform, shape):
    """Model prior depth (m, positive down) on the lake grid, bilinear; NaN = no data."""
    import rasterio
    from rasterio.enums import Resampling
    from rasterio.vrt import WarpedVRT

    with (
        rasterio.open(path) as src,
        WarpedVRT(
            src,
            crs=crs,
            transform=transform,
            width=shape[1],
            height=shape[0],
            resampling=Resampling.bilinear,
            nodata=np.nan,
            dtype="float32",
        ) as vrt,
    ):
        data = vrt.read(1).astype(float)
    data[~(data >= 0)] = np.nan
    return data


def ground_truth_files(paths):
    out = []
    for path in map(Path, paths):
        if path.is_dir():
            out.extend(sorted(path.glob("*.ndjson")) + sorted(path.glob("*.ndjson.gz")))
        else:
            out.append(path)
    return out


def safe_name(lake_id):
    return re.sub(r"[^A-Za-z0-9_.-]", "_", str(lake_id))[:120]


# --- Scenes (network and raster IO, kept thin) --------------------------------------------------


@dataclass
class Scene:
    """One acquisition day over the lake: one STAC item per MGRS tile it touches."""

    date: str
    season: str
    items: list
    cloud: float

    @property
    def ids(self):
        return [item.id for item in self.items]

    @property
    def epsg(self):
        codes = [_item_epsg(item) for item in self.items]
        return next((c for c in codes if c), None)


def _item_epsg(item):
    code = item.properties.get("proj:code") or item.properties.get("proj:epsg")
    if code is None:
        return None
    return int(str(code).split(":")[-1])


def has_open_assets(item):
    """True when every band needed is a public HTTPS cloud-optimised GeoTIFF. Some catalogue
    items only point at the requester-pays JPEG 2000 bucket; those are skipped."""
    assets = getattr(item, "assets", {}) or {}
    for key in (*BANDS, "scl"):
        asset = assets.get(key)
        if (
            asset is None
            or not asset.href.startswith("https://")
            or not asset.href.endswith(".tif")
        ):
            return False
    return True


def select_scenes(items, season, max_days):
    """Group items into acquisition days (one item per tile, latest processing kept) and keep
    the `max_days` clearest days. Items without open COG assets are ignored."""
    days = {}
    for item in items:
        if not has_open_assets(item):
            continue
        date = item.datetime.date().isoformat()
        tile = item.properties.get("grid:code") or item.id
        rank = (
            str(item.properties.get("s2:processing_baseline", "")),
            str(item.properties.get("s2:sequence", "")),
        )
        tiles = days.setdefault(date, {})
        if tile not in tiles or rank > tiles[tile][0]:
            tiles[tile] = (rank, item)
    scenes = []
    for date, tiles in days.items():
        chosen = [entry[1] for entry in tiles.values()]
        cloud = float(np.mean([it.properties.get("eo:cloud_cover", 100.0) for it in chosen]))
        scenes.append(Scene(date, season, chosen, cloud))
    scenes.sort(key=lambda s: (s.cloud, s.date))
    return scenes[:max_days]


def search_scenes(client, bbox, params):
    scenes = []
    for year in params.years:
        for season in params.seasons:
            items = client.search(
                collections=[COLLECTION],
                bbox=bbox,
                datetime=season.window(year),
                query={"eo:cloud_cover": {"lt": params.max_cloud}},
                max_items=500,
            ).items()
            scenes.extend(select_scenes(list(items), season.label, params.max_scenes_per_window))
    scenes.sort(key=lambda s: s.date)
    return scenes


READ_RETRIES = (2.0, 8.0)  # seconds before each retry of a failed remote read


def _read_warped(href, crs, transform, shape, resampling, retries=READ_RETRIES):
    """One band window warped to the lake grid. Network failures that GDAL does not retry
    itself (DNS, dropped connections) are retried after short pauses."""
    from rasterio.errors import RasterioIOError

    for pause in (*retries, None):
        try:
            return _read_warped_once(href, crs, transform, shape, resampling)
        except RasterioIOError:
            if pause is None:
                raise
            time.sleep(pause)
    raise AssertionError("unreachable")


def _read_warped_once(href, crs, transform, shape, resampling):
    import rasterio
    from rasterio.vrt import WarpedVRT

    with (
        rasterio.open(href) as src,
        WarpedVRT(
            src,
            crs=crs,
            transform=transform,
            width=shape[1],
            height=shape[0],
            resampling=resampling,
            src_nodata=src.nodata if src.nodata is not None else 0,
            nodata=0,
        ) as vrt,
    ):
        return vrt.read(1)


def read_scene(scene, crs, transform, shape):
    """Reflectance bands and SCL of one day on the lake grid; tiles fill each other's gaps.
    Only the window of the grid is read from the cloud-optimised GeoTIFFs. Reads are
    latency bound, so they run in parallel: first the SCL of every tile, then all bands of
    the tiles that fill a gap."""
    import rasterio
    from rasterio.enums import Resampling

    def read(item, key):
        resampling = Resampling.bilinear if key == "swir16" else Resampling.nearest
        with rasterio.Env(**GDAL_ENV):  # GDAL options are per thread
            return _read_warped(item.assets[key].href, crs, transform, shape, resampling)

    bands = {k: np.full(shape, np.nan, dtype=np.float32) for k in BANDS}
    scl = np.zeros(shape, dtype=np.uint8)
    with ThreadPoolExecutor(BAND_READ_THREADS) as pool:
        tile_scls = list(pool.map(lambda it: read(it, "scl"), scene.items))
        gaps = []
        for item, tile_scl in zip(scene.items, tile_scls, strict=True):
            gap = (scl == 0) & (tile_scl != 0)
            scl[gap] = tile_scl[gap]
            if gap.any():
                gaps.append((item, gap))
        jobs = [(item, gap, key) for item, gap in gaps for key in BANDS]
        for (item, gap, key), dn in zip(
            jobs, pool.map(lambda job: read(job[0], job[2]), jobs), strict=True
        ):
            asset = item.assets[key]
            scale, offset = asset_scaling(asset.extra_fields, item.properties)
            bands[key][gap] = reflectance(dn, scale, offset)[gap]
    return bands, scl


def utm_epsg(lon, lat):
    zone = min(int((lon + 180) // 6) + 1, 60)
    return (32600 if lat >= 0 else 32700) + zone


# --- One lake -------------------------------------------------------------------------------


def _to_crs(geometry, crs):
    import shapely
    from rasterio.warp import transform_geom
    from shapely.geometry import shape

    return shapely.make_valid(shape(transform_geom("EPSG:4326", crs, geometry)))


def build_samples(lake, truth, transform, shape, params, icesat2=None, measured=None, priors=None):
    """Choose the sample pixels of one grid window: water pixels of the bank strip, all
    ICESat-2 pixels and truth pixels (thinned). Pixels near the shore are kept (with their
    shore clearance in `shore_clear_px`) so the effect of the shore buffer can be measured;
    `Samples.buffered` applies it to Sentinel-2."""
    from rasterio.transform import Affine
    from rasterio.warp import transform as warp_transform

    geometry = lake["geometry"]
    water = rasterize_geometry(geometry, transform, shape)
    core = rasterize_geometry(geometry.buffer(-params.strip_m), transform, shape)
    strip = water & ~core
    clear = np.where(water, 0.0, np.nan)
    buffers = sorted({float(b) for b in params.shore_buffer_report_px} | {params.shore_buffer_px})
    for b in buffers:
        if b > 0:
            inside = rasterize_geometry(geometry.buffer(-b * params.pixel_m), transform, shape)
            clear[inside] = b
    clear[water & (clear >= buffers[-1])] = np.inf  # passes every tested buffer
    max_px = math.ceil(WIDTH_CLASSES_M[-1][0] / (2 * params.pixel_m)) + 1
    padded = transform * Affine.translation(-max_px, -max_px)
    padded_water = rasterize_geometry(
        geometry, padded, (shape[0] + 2 * max_px, shape[1] + 2 * max_px)
    )
    width = local_width_m(padded_water, params.pixel_m, max_px)[max_px:-max_px, max_px:-max_px]
    shore_dist = shore_distance_px(padded_water, max_px)[max_px:-max_px, max_px:-max_px]
    deep = rasterize_geometry(geometry.buffer(-params.anchor_deep_m), transform, shape)
    crs = lake["crs"]
    if len(truth.depth):
        xs, ys = warp_transform("EPSG:4326", crs, truth.lon.tolist(), truth.lat.tolist())
        point_grid, _ = points_to_grid(xs, ys, truth.depth, transform, shape)
    else:
        point_grid = np.full(shape, np.nan)
    zones = [(_to_crs(g, crs), lo, hi) for g, lo, hi in truth.zones]
    zone_lo, zone_hi = zones_to_grid(zones, transform, shape)
    truth_grid = water & has_truth(point_grid, zone_lo)
    if icesat2 is not None and len(icesat2["depth"]):
        xs, ys = warp_transform("EPSG:4326", crs, icesat2["lon"].tolist(), icesat2["lat"].tolist())
        ice_depth, ice_spread, ice_count, ice_rms = points_robust_to_grid(
            xs, ys, icesat2["depth"], transform, shape, icesat2.get("sigma")
        )
        ice_depth[~water] = np.nan  # points outside the waterbody
        ice_spread[~water] = np.nan
        ice_sigma = icesat2_cell_sigma(ice_spread, ice_count, ice_rms)
    else:
        ice_depth = np.full(shape, np.nan)
        ice_spread = np.full(shape, np.nan)
        ice_count = np.zeros(shape, dtype=np.int64)
        ice_sigma = np.full(shape, np.nan)
    rng = np.random.default_rng(params.seed)
    strip_idx = np.flatnonzero(strip)
    extra = np.flatnonzero(truth_grid & ~strip)
    extra = _thin(extra, params.max_truth_pixels, rng)
    anchors = _thin(np.flatnonzero(deep), params.max_anchor_pixels, rng)
    flat = np.union1d(np.union1d(strip_idx, extra), np.flatnonzero(np.isfinite(ice_depth)))
    flat = np.union1d(flat, anchors)
    rows, cols = np.divmod(flat, shape[1])
    ice_ok = np.isfinite(ice_depth.ravel()[flat])
    meas_point = np.full(shape, np.nan)
    meas_sigma = np.full(shape, np.nan)
    meas_lo = meas_hi = np.full(shape, np.nan)
    if measured is not None:
        if len(measured["depth"]):
            xs, ys = warp_transform(
                "EPSG:4326", crs, measured["lon"].tolist(), measured["lat"].tolist()
            )
            meas_point, _, meas_count, meas_rms = points_robust_to_grid(
                xs, ys, measured["depth"], transform, shape, measured["sigma"]
            )
            with np.errstate(invalid="ignore", divide="ignore"):
                meas_sigma = meas_rms / np.sqrt(np.maximum(meas_count, 1))
        zones = [(_to_crs(g, crs), lo, hi) for g, lo, hi in measured["zones"]]
        meas_lo, meas_hi = zones_to_grid(zones, transform, shape)

    def pick(grid):
        return np.where(water.ravel()[flat], grid.ravel()[flat], np.nan).astype(np.float32)

    return (
        Samples(
            rows=rows.astype(np.int32),
            cols=cols.astype(np.int32),
            in_strip=strip.ravel()[flat],
            point_depth=point_grid.ravel()[flat].astype(np.float32),
            zone_lo=zone_lo.ravel()[flat].astype(np.float32),
            zone_hi=zone_hi.ravel()[flat].astype(np.float32),
            ice_depth=ice_depth.ravel()[flat].astype(np.float32),
            ice_spread=np.where(ice_ok, ice_spread.ravel()[flat], np.nan).astype(np.float32),
            ice_count=np.where(ice_ok, ice_count.ravel()[flat], 0).astype(np.int32),
            ice_sigma=np.where(ice_ok, ice_sigma.ravel()[flat], np.nan).astype(np.float32),
            meas_point=pick(meas_point),
            meas_lo=pick(meas_lo),
            meas_hi=pick(meas_hi),
            meas_sigma=pick(meas_sigma),
            shore_clear_px=pick(clear),
            width_m=pick(width),
            shore_dist_px=pick(np.where(water, shore_dist, np.nan)),
            deep_anchor=deep.ravel()[flat],
            priors={name: pick(grid) for name, grid in (priors or {}).items()},
        ),
        flat,
        int(truth_grid.sum()),
    )


def concat_samples(parts):
    """Samples of several windows of one global grid (rows/cols already global)."""
    if len(parts) == 1:
        return parts[0]
    fields = [
        f.name for f in dataclasses.fields(Samples) if f.name not in ("psdb", "scenes", "priors")
    ]
    out = Samples(**{name: np.concatenate([getattr(p, name) for p in parts]) for name in fields})
    for key in parts[0].psdb:
        out.psdb[key] = np.concatenate([p.psdb[key] for p in parts])
    for key in parts[0].scenes:
        out.scenes[key] = np.concatenate([p.scenes[key] for p in parts])
    for key in parts[0].priors:
        out.priors[key] = np.concatenate([p.priors[key] for p in parts])
    return out


def scene_stacks(scenes, reader, flat, params, core=None):
    """Read scenes for one grid window and mask them: (records, {ratio: [array per scene]}).

    Stacks stay aligned to `scenes`: a scene rejected here (valid share of the `core`
    pixels, i.e. those passing the shore buffer, below `min_scene_valid_share`) contributes
    an all-NaN array, so windows of one waterbody can be joined scene by scene.
    """
    records, stacks = [], {k: [] for k in RATIOS}
    with ThreadPoolExecutor(SCENE_READ_THREADS) as pool:
        loaded = pool.map(reader, scenes)  # in order; a few scenes in flight at a time
        for scene, (bands, scl) in zip(scenes, loaded, strict=True):
            records, stacks = _add_scene(scene, bands, scl, flat, params, core, records, stacks)
    return records, stacks


def _add_scene(scene, bands, scl, flat, params, core, records, stacks):
    """Mask one scene's samples and append its record and Stumpf ratios (NaN if rejected)."""
    sampled = {k: v.ravel()[flat] for k, v in bands.items()}
    mask = water_mask(sampled, scl.ravel()[flat], params)
    judged = mask if core is None or not core.any() else mask[core]
    share = float(judged.mean()) if len(judged) else 0.0
    used = share >= params.min_scene_valid_share
    records.append(
        {
            "date": scene.date,
            "season": scene.season,
            "ids": scene.ids,
            "tile_cloud_cover": _round(scene.cloud, 2),
            "valid_share": _round(share),
            "judged_pixels": int(len(judged)),
            "used": used,
        }
    )
    ratios = scene_ratios(sampled, mask if used else np.zeros_like(mask), params.stumpf_n)
    for key, ratio in ratios.items():
        stacks[key].append(ratio)
    return records, stacks


def merge_scene_records(per_window):
    """One record per scene from the windows: pixel-weighted valid share, used anywhere."""
    merged = []
    for records in zip(*per_window, strict=True):
        pixels = sum(r["judged_pixels"] for r in records)
        share = (
            sum(r["valid_share"] * r["judged_pixels"] for r in records) / pixels if pixels else 0.0
        )
        first = records[0]
        merged.append(
            {k: first[k] for k in ("date", "season", "ids", "tile_cloud_cover")}
            | {"valid_share": _round(share), "used": any(r["used"] for r in records)}
        )
    return merged


def waterbody_kind(header):
    return str(header.get("waterbody_kind") or DEFAULT_KIND)


def shore_buffer_report(samples, key, params):
    """Coverage (also per channel width class) and within-waterbody accuracy of Sentinel-2
    for each tested shore buffer: what mixed pixels cost and what dropping them gains."""
    out = {}
    for px in params.shore_buffer_report_px:
        buffered = samples.buffered(px)
        psdb = buffered.psdb[key]
        model, reason = fit_model(psdb, buffered.target, params)
        preds = _empty_preds(len(psdb)) if model is None else predict_all(model, psdb)
        cv = blocked_cv(buffered, key, params)
        entry = {"model": None if model is None else model.to_dict(), "reason": reason, "fits": {}}
        for fit, (value, deeper) in preds.items():
            strip = _dig(cv, "fits", fit, "strip") or {}
            entry["fits"][fit] = {
                "coverage": coverage(value, deeper, buffered.in_strip),
                "coverage_by_width": coverage_by_width(
                    value, deeper, buffered.in_strip, buffered.width_m
                ),
                "cv_strip_points": {
                    k: v for k, v in (strip.get("points") or {}).items() if k != "by_class"
                },
                "cv_strip_zones": {
                    k: v for k, v in (strip.get("zones") or {}).items() if k != "by_class"
                },
                "cv_strip_limit_flag": strip.get("limit_flag"),
            }
        out[f"{px:g}px"] = entry
    return out


def lake_result(header, params, status, **extra):
    meta = {k: v for k, v in header.items() if k != "geometry"}
    return {
        "lake_id": header["lake_id"],
        "status": status,
        "ground_truth": meta,
        "parameters": params.to_dict(),
        "imagery": {
            "source": "copernicus-sentinel-2-l2a",
            "catalogue": STAC_URL,
            "licence": IMAGERY_LICENCE,
            "licence_url": IMAGERY_LICENCE_URL,
        },
    } | extra


def write_json(path, data):
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    tmp.replace(path)


def write_geotiff(path, samples, flat, model, key, transform, shape, crs, tags):
    """Four bands on the lake grid, nearshore strip only: depth by regression and by the
    inverted forward model (m, NaN where none) and a class code for each (0 outside the
    strip, 1 estimate, 2 deeper than the limit, 3 no data)."""
    import rasterio

    size = shape[0] * shape[1]
    strip = samples.in_strip
    cells = flat[strip]
    bands = []
    preds = _empty_preds(len(strip)) if model is None else predict_all(model, samples.psdb[key])
    for fit in FITS:
        value, deeper = preds[fit]
        depth = np.full(size, np.nan, dtype=np.float32)
        code = np.zeros(size, dtype=np.float32)
        code[cells] = 3
        depth[cells] = value[strip]
        code[cells[np.isfinite(value[strip])]] = 1
        code[cells[deeper[strip]]] = 2
        bands.append((depth, f"{fit}: estimated depth (m)"))
        bands.append((code, f"{fit}: 0 outside strip, 1 estimate, 2 deeper than limit, 3 no data"))
    tmp = path.with_name(path.name + ".tmp.tif")
    profile = {
        "driver": "GTiff",
        "width": shape[1],
        "height": shape[0],
        "count": len(bands),
        "dtype": "float32",
        "crs": crs,
        "transform": transform,
        "nodata": np.nan,
        "compress": "deflate",
    }
    with rasterio.open(tmp, "w", **profile) as dst:
        for i, (data, description) in enumerate(bands, start=1):
            dst.write(data.reshape(shape), i)
            dst.set_band_description(i, description)
        dst.update_tags(**{k: str(v) for k, v in tags.items()})
    tmp.replace(path)


def prepare_waterbody(
    header,
    truth,
    params,
    scenes,
    icesat2,
    measured,
    model_priors,
    *,
    allow_no_scenes=False,
    scope=None,
):
    """Grid and sample pixels of one waterbody (tiles on one global grid in the scenes' UTM
    zone), with ground truth and fusion inputs sampled to it. Returns a dict with "status"
    ("ok", "no_scenes", "too_large", "no_water_pixels") and, when ok, the grid and Samples."""
    import shapely
    from rasterio.transform import Affine
    from shapely.geometry import box, mapping
    from shapely.geometry import shape as to_shape

    if not scenes and not allow_no_scenes:
        return {"status": "no_scenes"}
    lake_ll = shapely.make_valid(to_shape(header["geometry"]))
    epsg = Counter(s.epsg for s in scenes if s.epsg).most_common(1)
    center = lake_ll.centroid if scope is None else box(*scope).centroid
    crs = f"EPSG:{epsg[0][0] if epsg else utm_epsg(center.x, center.y)}"
    lake = _to_crs(header["geometry"], crs)
    # The public tile bounds processing; all shore masks use the original geometry.
    # Clipping the water polygon would turn the tile edges into false shore.
    scoped_area = None if scope is None else _to_crs(mapping(box(*scope)), crs)
    footprint = lake if scoped_area is None else lake.intersection(scoped_area)
    if footprint.is_empty:
        return {"status": "no_water_pixels", "crs": crs}
    minx, miny, maxx, maxy = footprint.bounds
    if max(maxx - minx, maxy - miny) > params.max_bbox_km * 1000:
        return {"status": "too_large", "crs": crs}
    transform, shape = grid_for_bounds(footprint.bounds, params.pixel_m)
    prior_paths = {
        name: found
        for name, location in sorted((model_priors or {}).items())
        if (found := model_prior_file(location, header)) is not None
    }
    tile_px = round(params.tile_km * 1000 / params.pixel_m)
    parts, windows, truth_pixels = [], [], 0
    for r0, c0, h, w in grid_tiles(shape, tile_px):
        window = transform * Affine.translation(c0, r0)
        priors = {name: read_prior(f, crs, window, (h, w)) for name, f in prior_paths.items()}
        part, flat, part_truth = build_samples(
            {"geometry": lake, "crs": crs}, truth, window, (h, w), params, icesat2, measured, priors
        )
        if not len(flat):
            continue  # no water in this tile
        if params.strip_tiles_only and not part.in_strip.any():
            continue  # interior water only: not needed for the nearshore grid
        part.rows = (part.rows + r0).astype(np.int32)
        part.cols = (part.cols + c0).astype(np.int32)
        parts.append(part)
        windows.append((window, (h, w), flat))
        truth_pixels += part_truth
    if not parts:
        return {"status": "no_water_pixels", "crs": crs}
    samples = concat_samples(parts)
    return {
        "status": "ok",
        "crs": crs,
        "lake": lake,
        "scoped_area": scoped_area,
        "transform": transform,
        "shape": shape,
        "parts": parts,
        "windows": windows,
        "tiles": len(parts),
        "samples": samples,
        "flat": samples.rows.astype(np.int64) * shape[1] + samples.cols,
        "truth_pixels": truth_pixels,
        "prior_paths": prior_paths,
    }


def waterbody_stacks(prep, scenes, reader_factory, params):
    """Masked Stumpf ratios of every scene for a prepared waterbody, window by window:
    (one record per scene, {ratio: [array over the samples per scene]})."""
    per_window, stacks = [], {k: [[] for _ in scenes] for k in RATIOS}
    for part, (window, window_shape, part_flat) in zip(prep["parts"], prep["windows"], strict=True):
        core = part.shore_clear_px >= params.shore_buffer_px
        records, part_stacks = scene_stacks(
            scenes, reader_factory(prep["crs"], window, window_shape), part_flat, params, core
        )
        per_window.append(records)
        for key in RATIOS:
            for i, array in enumerate(part_stacks[key]):
                stacks[key][i].append(array)
    stacks = {k: [np.concatenate(arrays) for arrays in v] for k, v in stacks.items()}
    return merge_scene_records(per_window), stacks


def process_lake(
    path,
    out_dir,
    params,
    search,
    reader_factory,
    geotiff=False,
    icesat2_paths=(),
    measured_paths=(),
    model_priors=None,
):
    """Process one lake; returns the lake's result (also written to out_dir).

    `icesat2_paths` and `measured_paths` are this lake's ICESat-2 and independent measured
    files, `model_priors` {name: mosaic or directory}: fusion inputs, never ground truth.

    `search(bbox_lonlat)` returns Scenes and `reader_factory(crs, transform, shape)` a
    function Scene -> (bands, scl); both are injected so the pipeline runs offline in tests.
    """
    import shapely
    from shapely.geometry import shape as to_shape

    truth = read_ground_truth(path)
    header = truth.header
    name = safe_name(header["lake_id"])
    lake_ll = shapely.make_valid(to_shape(header["geometry"]))
    scenes = search(list(lake_ll.bounds))
    icesat2 = read_icesat2(icesat2_paths)
    measured, measured_skipped = read_measured(measured_paths, header.get("source"))
    prep = prepare_waterbody(header, truth, params, scenes, icesat2, measured, model_priors)
    if prep["status"] != "ok":
        extra = {"crs": prep["crs"]} if prep.get("crs") else {}
        result = lake_result(header, params, prep["status"], **extra)
        write_json(out_dir / f"{name}.json", result)
        return result
    crs, lake, transform, shape = prep["crs"], prep["lake"], prep["transform"], prep["shape"]
    samples, flat, truth_pixels = prep["samples"], prep["flat"], prep["truth_pixels"]
    prior_paths = prep["prior_paths"]
    grid = {"crs": crs, "pixel_m": params.pixel_m, "shape": list(shape), "tiles": prep["tiles"]}
    sample_info = {
        "strip_pixels": int(samples.in_strip.sum()),
        "truth_pixels_usable": truth_pixels,
        "truth_pixels_sampled": int(samples.has_truth.sum()),
        "truth_points_in_strip": int((samples.in_strip & np.isfinite(samples.point_depth)).sum()),
        "truth_zone_pixels_in_strip": int((samples.in_strip & np.isfinite(samples.zone_lo)).sum()),
    }
    ice_cells = np.isfinite(samples.ice_depth)
    icesat2_info = (
        None
        if icesat2 is None
        else {
            "files": [Path(p).name for p in icesat2_paths],
            "sources": icesat2["headers"],
            "points": len(icesat2["depth"]),
            "cells_usable": int(ice_cells.sum()),
            "cells_in_strip": int((ice_cells & samples.in_strip).sum()),
        }
    )
    if truth_pixels == 0:
        result = lake_result(
            header, params, "no_ground_truth_in_lake", grid=grid, samples=sample_info
        )
        write_json(out_dir / f"{name}.json", result)
        return result
    records, stacks = waterbody_stacks(prep, scenes, reader_factory, params)
    used_idx = [i for i, r in enumerate(records) if r["used"]]
    used = [records[i] for i in used_idx]
    composites = {ALL: used_idx}
    for season in params.seasons:
        composites[season.label] = [i for i in used_idx if records[i]["season"] == season.label]
    evaluated = samples.buffered(params.shore_buffer_px)
    results = {}
    for comp, indices in composites.items():
        if not indices:
            results[comp] = {"scenes": 0}
            continue
        entry = {"scenes": len(indices), "ratios": {}}
        for ratio in RATIOS:
            median, count = composite(
                np.stack([stacks[ratio][i] for i in indices]), params.min_scenes
            )
            samples.psdb[f"{comp}/{ratio}"] = median
            samples.scenes[f"{comp}/{ratio}"] = count.astype(np.int16)
            evaluated = samples.buffered(params.shore_buffer_px)
            entry["ratios"][ratio] = evaluate_key(evaluated, f"{comp}/{ratio}", params)
        results[comp] = entry
    years = [r["date"][:4] for r in used]
    samples.save(out_dir / f"{name}.npz")
    primary = f"{ALL}/{params.primary_ratio}"
    shore_buffer = (
        shore_buffer_report(samples, primary, params) if primary in samples.psdb else None
    )
    if geotiff and primary in samples.psdb and shape[0] * shape[1] <= MAX_GEOTIFF_PIXELS:
        model, _ = fit_model(evaluated.psdb[primary], evaluated.target, params)
        tags = {
            "lake_id": header["lake_id"],
            "composite": ALL,
            "ratio": params.primary_ratio,
            "limit_m": None if model is None else _round(model.limit_m),
            "attribution": attribution(years),
            "ground_truth_source": header.get("source"),
        }
        write_geotiff(
            out_dir / f"{name}.tif", evaluated, flat, model, primary, transform, shape, crs, tags
        )
    result = lake_result(
        header,
        params,
        "ok" if used else "no_usable_scenes",
        attribution=attribution(years),
        grid=grid,
        samples=sample_info,
        scenes=records,
        scene_dates=[r["date"] for r in used],
        waterbody_kind=waterbody_kind(header),
        widths=width_summary(samples.width_m, samples.in_strip, lake),
        shore_buffer=shore_buffer,
        icesat2=icesat2_info,
        measured_independent=None
        if measured is None and not measured_skipped
        else {
            "files": [] if measured is None else measured["files"],
            "sources": [] if measured is None else measured["headers"],
            "skipped_same_source_as_ground_truth": measured_skipped,
        },
        model_priors={
            name: {
                "file": f.name,
                "strip_cells": int((np.isfinite(samples.priors[name]) & samples.in_strip).sum()),
            }
            for name, f in prior_paths.items()
        },
        results=results,
    )
    write_json(out_dir / f"{name}.json", result)
    return result


# --- Summary across lakes -----------------------------------------------------------------------


def _median(values):
    values = [v for v in values if v is not None]
    return _round(np.median(values)) if values else None


def _dig(data, *keys):
    for key in keys:
        if not isinstance(data, dict):
            return None
        data = data.get(key)
    return data


def summarize(out_dir, params):
    """Aggregate per-lake results and run leave-one-lake-out; writes summary.json."""
    lake_dir = out_dir / "lakes"
    results = [json.loads(p.read_text(encoding="utf-8")) for p in sorted(lake_dir.glob("*.json"))]
    ok = [r for r in results if r["status"] == "ok"]
    samples = []
    kinds = {r["lake_id"]: r.get("waterbody_kind") or DEFAULT_KIND for r in ok}
    for r in ok:
        npz = lake_dir / f"{safe_name(r['lake_id'])}.npz"
        if npz.exists():
            samples.append((r["lake_id"], Samples.load(npz).buffered(params.shore_buffer_px)))
    keys = [f"{c}/{ratio}" for c in [ALL] + [s.label for s in params.seasons] for ratio in RATIOS]
    within, lolo, fusion = {}, {}, None
    for key in keys:
        comp, ratio = key.split("/")
        entries = []
        for r in ok:
            entry = _dig(r, "results", comp, "ratios", ratio)
            if entry:
                entries.append((r["lake_id"], entry))
        fitted = [e for _, e in entries if e["model"]]
        within[key] = {
            "lakes": len(entries),
            "lakes_with_model": len(fitted),
            "median_limit_m": _median([e["model"]["limit_m"] for e in fitted]),
            "fits": {fit: _fit_summary(entries, fit) for fit in FITS},
            "by_kind": {
                kind: {
                    "lakes": len(sub_entries),
                    "fits": {
                        fit: {
                            k: v
                            for k, v in _fit_summary(sub_entries, fit).items()
                            if k != "per_lake"
                        }
                        for fit in FITS
                    },
                }
                for kind in sorted(set(kinds.values()))
                if (sub_entries := [e for e in entries if kinds[e[0]] == kind])
            },
        }
        pooled_models = regional_models(samples, key, params)
        kind_models = {}
        same_kind = {}
        for kind in sorted(set(kinds.values())):
            subset = [(lake_id, s) for lake_id, s in samples if kinds[lake_id] == kind]
            models = regional_models(subset, key, params)
            kind_models.update(models)
            same_kind[kind] = lolo_variants(subset, key, params, models)
        lolo[key] = {
            "pooled_all": lolo_variants(samples, key, params, pooled_models),
            "same_kind": same_kind,
        }
        if key == f"{ALL}/{params.primary_ratio}":
            chosen, groups = {}, {}
            for lake_id, pooled in pooled_models.items():
                own = kind_models.get(lake_id, (None, None, None))
                use_own = own[0] is not None
                chosen[lake_id] = own if use_own else pooled
                groups[lake_id] = f"same_kind:{kinds[lake_id]}" if use_own else "pooled_all"
            fusion = fusion_summary(samples, key, params, chosen)
            for lake_id, report in fusion["lakes"].items():
                report["waterbody_kind"] = kinds[lake_id]
                report["regional_group"] = groups.get(lake_id)
    years = {d[:4] for r in ok for d in r.get("scene_dates", [])}
    summary = {
        "parameters": params.to_dict(),
        "lakes": len(results),
        "status": dict(Counter(r["status"] for r in results)),
        "waterbody_kinds": dict(Counter(kinds.values())),
        "attribution": attribution(years),
        "ground_truth_sources": sorted(
            {
                f"{r['ground_truth'].get('source')} ({r['ground_truth'].get('licence')})"
                for r in results
            }
        ),
        "within_lake": within,
        "leave_one_lake_out": lolo,
        "fusion": fusion,
    }
    write_json(out_dir / "summary.json", summary)
    return summary


def _fit_summary(entries, fit):
    """Medians over lakes of one fit's strip coverage and cross-validated strip metrics."""
    rows = []
    for lake_id, entry in entries:
        strip = _dig(entry, "cv", "fits", fit, "strip") or {}
        rows.append(
            {
                "lake_id": lake_id,
                "reason": entry["reason"],
                "coverage": _dig(entry, "coverage", fit),
                "cv_strip_points": {
                    k: v for k, v in (strip.get("points") or {}).items() if k != "by_class"
                },
                "cv_strip_zones": {
                    k: v for k, v in (strip.get("zones") or {}).items() if k != "by_class"
                },
                "cv_strip_limit_flag": strip.get("limit_flag"),
                "cv_strip_drop_off": strip.get("drop_off"),
            }
        )
    out = {
        "median_estimate_share": _median([_dig(x, "coverage", "estimate_share") for x in rows]),
        "median_deeper_share": _median([_dig(x, "coverage", "deeper_share") for x in rows]),
        "median_cv_strip_mae_m": _median([_dig(x, "cv_strip_points", "mae_m") for x in rows]),
        "median_cv_strip_bias_m": _median([_dig(x, "cv_strip_points", "bias_m") for x in rows]),
        "median_cv_strip_inside_share": _median(
            [_dig(x, "cv_strip_zones", "inside_share") for x in rows]
        ),
        "median_cv_strip_flag_precision": _median(
            [_dig(x, "cv_strip_limit_flag", "precision") for x in rows]
        ),
        "median_cv_strip_flag_recall": _median(
            [_dig(x, "cv_strip_limit_flag", "recall") for x in rows]
        ),
    }
    for t in DROP_OFF_DEPTHS_M:
        label = f"{t:g}m"
        out[f"median_cv_strip_drop_off_{label}_hit_share"] = _median(
            [_dig(x, "cv_strip_drop_off", label, "hit_share") for x in rows]
        )
        out[f"median_cv_strip_drop_off_{label}_false_alarm_share"] = _median(
            [_dig(x, "cv_strip_drop_off", label, "false_alarm_share") for x in rows]
        )
    return out | {"per_lake": rows}


# --- CLI ------------------------------------------------------------------------------------


def _stac_search(params):
    from pystac_client import Client

    client = Client.open(STAC_URL)
    return lambda bbox: search_scenes(client, bbox, params)


def _stac_reader(crs, transform, shape):
    return lambda scene: read_scene(scene, crs, transform, shape)


def _run_one(path, lake_dir, params, geotiff, inputs):
    import rasterio

    with rasterio.Env(**GDAL_ENV):
        return process_lake(
            path, lake_dir, params, _stac_search(params), _stac_reader, geotiff, **inputs
        )


def pin_parameters(out_dir, params):
    """Store parameters on the first run; refuse to mix results of different settings."""
    path = out_dir / "parameters.json"
    if path.exists():
        stored = json.loads(path.read_text(encoding="utf-8"))
        if stored != params.to_dict():
            raise SystemExit(
                f"{path} differs from the requested parameters; use another --out directory"
            )
    else:
        write_json(path, params.to_dict())


def done_lakes(lake_dir):
    return {p.stem for p in lake_dir.glob("*.json")}


def run(
    paths: Sequence[Path],
    out_dir: Path,
    params: Params,
    workers: int,
    geotiff: bool,
    runner: Callable = _run_one,
    icesat2_paths: Sequence[Path] = (),
    measured_paths: Sequence[Path] = (),
    globathy: Path | None = None,
    model_priors: dict | None = None,
):
    """Process every ground truth lake not done yet; fusion inputs are matched by lake_id
    and passed to `runner(path, lake_dir, params, geotiff, inputs)`.

    A lake finished before a fusion input was added is not redone: use a new --out.
    """
    lake_dir = out_dir / "lakes"
    lake_dir.mkdir(parents=True, exist_ok=True)
    pin_parameters(out_dir, params)
    truth_paths, ice, measured = split_inputs(paths, icesat2_paths, measured_paths)
    priors = dict(model_priors or {})
    if globathy is not None:
        priors.setdefault("globathy", Path(globathy))
    done = done_lakes(lake_dir)
    todo = []
    for path in truth_paths:
        lake_id = str(read_header(path)["lake_id"])
        inputs = {
            "icesat2_paths": ice.pop(lake_id, []),
            "measured_paths": measured.pop(lake_id, []),
            "model_priors": priors,
        }
        if safe_name(lake_id) not in done:
            todo.append((path, inputs))
    counts = Counter()
    if ice:
        counts["icesat2_without_ground_truth"] = len(ice)
    if measured:
        counts["measured_without_ground_truth"] = len(measured)
    with ThreadPoolExecutor(max(workers, 1)) as pool:
        futures = {
            pool.submit(runner, p, lake_dir, params, geotiff, inputs): p for p, inputs in todo
        }
        for future in as_completed(futures):
            path = futures[future]
            try:
                result = future.result()
            except Exception as error:  # network or a broken tile: retried on the next run
                counts["failed"] += 1
                print(f"failed {path}: {type(error).__name__}: {error}", file=sys.stderr)
                continue
            counts[result["status"]] += 1
            print(f"{result['lake_id']}: {result['status']}", flush=True)
    return dict(counts)


def _params_from_args(args):
    seasons = tuple(parse_season(s) for s in args.season) if args.season else DEFAULT_SEASONS
    if args.ratio not in RATIOS:
        raise SystemExit(f"--ratio must be one of {', '.join(RATIOS)}")
    return Params(
        years=tuple(args.years),
        seasons=seasons,
        max_cloud=args.max_cloud,
        max_scenes_per_window=args.max_scenes_per_window,
        strip_m=args.strip_m,
        shore_buffer_px=args.shore_buffer_px,
        glint_swir_max=args.glint_swir_max,
        min_scenes=args.min_scenes,
        primary_ratio=args.ratio,
        min_calibration_pixels=args.min_calibration_pixels,
        saturation_k=args.saturation_k,
        block_m=args.block_m,
        folds=args.folds,
        max_bbox_km=args.max_bbox_km,
        tile_km=args.tile_km,
        strip_tiles_only=args.strip_tiles_only,
    )


def main(argv: Iterable[str] | None = None):
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    sub = parser.add_subparsers(dest="command", required=True)
    run_p = sub.add_parser("run", help="process lakes, then write the summary")
    run_p.add_argument("ground_truth", nargs="+", type=Path, help="NDJSON files or directories")
    run_p.add_argument(
        "--icesat2", nargs="*", type=Path, default=[], help="ICESat-2 NDJSON files or directories"
    )
    run_p.add_argument(
        "--measured",
        nargs="*",
        type=Path,
        default=[],
        help="independent measured depth maps (NDJSON files or directories) for the fusion",
    )
    run_p.add_argument(
        "--model-prior",
        action="append",
        default=[],
        help="NAME=PATH of a model depth prior (GeoTIFF mosaic or per-lake directory)",
    )
    run_p.add_argument("--globathy", type=Path, help="alias for --model-prior globathy=PATH")
    run_p.add_argument("--out", type=Path, required=True)
    run_p.add_argument("--workers", type=int, default=2)
    run_p.add_argument("--geotiff", action="store_true", help="write estimate GeoTIFFs")
    defaults = Params()
    run_p.add_argument("--years", type=int, nargs="+", default=list(defaults.years))
    run_p.add_argument("--season", action="append", help="label:MM-DD:MM-DD (repeatable)")
    run_p.add_argument("--max-cloud", type=float, default=defaults.max_cloud)
    run_p.add_argument("--max-scenes-per-window", type=int, default=defaults.max_scenes_per_window)
    run_p.add_argument("--strip-m", type=float, default=defaults.strip_m)
    run_p.add_argument("--shore-buffer-px", type=float, default=defaults.shore_buffer_px)
    run_p.add_argument("--glint-swir-max", type=float, default=defaults.glint_swir_max)
    run_p.add_argument("--min-scenes", type=int, default=defaults.min_scenes)
    run_p.add_argument("--ratio", default=defaults.primary_ratio, help="bg, br or gr")
    run_p.add_argument(
        "--min-calibration-pixels", type=int, default=defaults.min_calibration_pixels
    )
    run_p.add_argument("--saturation-k", type=float, default=defaults.saturation_k)
    run_p.add_argument("--block-m", type=float, default=defaults.block_m)
    run_p.add_argument("--folds", type=int, default=defaults.folds)
    run_p.add_argument("--max-bbox-km", type=float, default=defaults.max_bbox_km)
    run_p.add_argument("--tile-km", type=float, default=defaults.tile_km)
    run_p.add_argument(
        "--strip-tiles-only", action="store_true", help="read only tiles touching the strip"
    )
    sum_p = sub.add_parser("summarize", help="rebuild summary.json from finished lakes")
    sum_p.add_argument("--out", type=Path, required=True)
    args = parser.parse_args(argv)

    if args.command == "run":
        params = _params_from_args(args)
        counts = run(
            ground_truth_files(args.ground_truth),
            args.out,
            params,
            args.workers,
            args.geotiff,
            icesat2_paths=ground_truth_files(args.icesat2),
            measured_paths=ground_truth_files(args.measured),
            model_priors=parse_model_priors(args.model_prior, args.globathy),
        )
        print(json.dumps(counts))
    else:
        path = args.out / "parameters.json"
        params = Params.from_dict(json.loads(path.read_text(encoding="utf-8")))
    summary = summarize(args.out, params)
    print(json.dumps({"lakes": summary["lakes"], "status": summary["status"]}))


if __name__ == "__main__":
    main()

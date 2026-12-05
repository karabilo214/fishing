"""Product export of the fused nearshore depth grid (ADR-0062, docs/BATHYMETRY.md).

Two steps on top of `tools.geodata.sdb`:

`calibrate` trains the regional Sentinel-2 models used where a waterbody has no local depths,
from a finished `sdb run` directory (ground truth samples per waterbody): per waterbody
group ("lake": lakes, reservoirs, regulated lakes; "river"; "all") the raw and normalised
models, the anchored transfer settings, per-depth-class uncertainties and the variant/fit
chosen by leave-one-waterbody-out accuracy; plus the error of each model prior. The model
file is versioned JSON with the training provenance and parameters_sha256.

`export` builds the fused grid for waterbody geometries from the backend
(`waterbodies:export-geometries`, one {"id", "source", "source_id", "kind", "geometry"} per
line) and writes the exchange format fused-nearshore-v1: a dataset header line, then one
line per tile with a base64 GeoTIFF (EPSG:4326, at most 256 x 256 cells, four bands
depth_min_m, depth_max_m, quality, provenance). Per waterbody: Sentinel-2 composite, local
calibration on its measured maps / ICESat-2 (product mode: measured maps are fusion inputs,
no hold-out), else the selected no-local-depth variant from the model file, fusion by the
priority / quality-gate rules of `sdb.fuse`, depth ranges and quality per cell, and nearest
resampling to EPSG:4326 at about 10 m.

    python -m tools.geodata.depth_grid calibrate --run RUN_DIR --model MODEL.json
    python -m tools.geodata.depth_grid export GEOMETRIES.ndjson --model MODEL.json \\
        --out GRID.ndjson [--icesat2 DIR] [--measured DIR] [--model-prior NAME=PATH] \\
        [--workers 4]

Exports are resumable (finished waterbodies are kept in GRID.ndjson.parts/) and
deterministic: the output is assembled in (source, source_id) order and does not depend on
the number of workers; pass --built-at to make the header byte-identical between runs.
"""

from __future__ import annotations

import argparse
import base64
import dataclasses
import datetime
import hashlib
import json
import math
import sys
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from tools.geodata import grid_relief, sdb

ALGORITHM_VERSION = "fused-nearshore-1.1.0"
DATASET_ID = "fused-nearshore-v1"
MODEL_FORMAT = "fused-nearshore-model-v1"
TILE_PX = 256
# Contract provenance codes (docs/BATHYMETRY.md); 0 = no data.
CONTRACT_CODES = {
    "measured": 1,
    "icesat2_direct": 2,
    "icesat2_only_no_s2": 2,
    "s2_local": 3,
    "s2_regional": 4,
    "blend": 5,
    "model_prior": 6,
}
KIND_GROUPS = {"lake": "lake", "reservoir": "lake", "regulated_lake": "lake", "river": "river"}
BAND_NAMES = ("depth_min_m", "depth_max_m", "quality", "provenance")
VARIANTS = ("raw", "normalized", "anchored")
EARTH_M_PER_DEG = 111_320.0


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def sha256_file(path):
    digest = hashlib.sha256()
    with Path(path).open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def canonical_sha256(data):
    return sha256_bytes(json.dumps(data, sort_keys=True, separators=(",", ":")).encode())


def _finite_or_none(values):
    return [None if not math.isfinite(float(v)) else float(v) for v in values]


def _array_or_nan(values):
    return np.array([math.nan if v is None else float(v) for v in values])


def model_to_json(model):
    """A Model at full precision (Model.to_dict rounds for reports)."""
    return None if model is None else dataclasses.asdict(model)


def model_from_json(data):
    return None if data is None else sdb.Model(**data)


def sigmas_to_json(sigmas):
    return None if sigmas is None else {fit: _finite_or_none(v) for fit, v in sigmas.items()}


def sigmas_from_json(data):
    return None if data is None else {fit: _array_or_nan(v) for fit, v in data.items()}


# --- calibrate --------------------------------------------------------------------------------


def _pooled(lakes, key, params, transform=None):
    """Thinned (pSDB, target) of all waterbodies, optionally transformed per waterbody."""
    rng = np.random.default_rng(params.seed)
    xs, ys = [], []
    for lake_id, s in lakes:
        x = s.psdb[key].astype(float) if transform is None else transform(lake_id, s)
        if x is None:
            continue
        target = s.target
        ok = np.flatnonzero(np.isfinite(target) & np.isfinite(x))
        ok = sdb._thin(ok, params.lolo_max_pixels_per_lake, rng)
        xs.append(x[ok])
        ys.append(target[ok])
    if not xs:
        return np.zeros(0), np.zeros(0)
    return np.concatenate(xs), np.concatenate(ys)


def _fit_with_sigmas(x, y, params):
    model, reason = sdb.fit_model(x, y, params)
    if model is None:
        return {"model": None, "reason": reason, "sigmas": None}
    sigmas = {fit: sdb.sigma_by_class(sdb.predict(model, x, fit)[0], y) for fit in sdb.FITS}
    return {"model": model_to_json(model), "reason": None, "sigmas": sigmas_to_json(sigmas)}


def selection_score(pooled):
    """Error used to choose a variant: pooled strip point MAE, else zone distance to range
    (missed deep pixels included, so variants that hide depth behind numbers lose)."""
    points = pooled["strip"]["points"]
    if points.get("n"):
        return points["mae_m"]
    zones = pooled["strip"]["zones"]
    return zones["mean_distance_m"] if zones.get("n") else None


def calibrate_group(lakes, key, params):
    """Regional models of one waterbody group and the variant/fit chosen by LOLO."""
    anchors = {lake_id: sdb.lake_anchors(s, s.psdb[key], params) for lake_id, s in lakes}

    def normalized(lake_id, s):
        a = anchors[lake_id]
        return sdb.normalized_psdb(s.psdb[key], a) if a.usable(params) else None

    rings = []
    for _, s in lakes:
        target = s.target
        ring = np.isfinite(target) & (np.abs(s.shore_dist_px - params.shore_anchor_px) <= 0.5)
        rings.append(target[ring])
    rings = np.concatenate(rings) if rings else np.zeros(0)
    out = {
        "waterbodies": len(lakes),
        "raw": _fit_with_sigmas(*_pooled(lakes, key, params), params),
        "normalized": _fit_with_sigmas(*_pooled(lakes, key, params, normalized), params),
        # Stated assumption (depth ~ 0 at the water edge) when no training depths exist.
        "shore_anchor_depth_m": float(np.median(rings)) if len(rings) else 0.0,
    }
    scores = {}
    if len(lakes) >= 2:
        variants = sdb.lolo_variants(lakes, key, params)
        for variant in VARIANTS:
            result = variants.get(variant, {})
            for fit in sdb.FITS:
                pooled = sdb._dig(result, "pooled", fit)
                scores[f"{variant}/{fit}"] = None if pooled is None else selection_score(pooled)
    available = {
        k: v
        for k, v in scores.items()
        if v is not None
        and out["raw" if k.startswith(("raw", "anchored")) else "normalized"]["model"]
    }
    if available:
        best = min(sorted(available), key=lambda k: available[k])
        variant, fit = best.split("/")
        reason = "leave_one_waterbody_out"
    else:
        variant, fit, reason = "raw", "inverse", "default_without_lolo"
    out["selected"] = {"variant": variant, "fit": fit, "reason": reason}
    out["lolo_scores"] = scores
    return out


def calibrate(run_dir, model_path, built_at=None):
    """Train the regional models from an `sdb run` directory and write the model file."""
    run_dir = Path(run_dir)
    params = sdb.Params.from_dict(json.loads((run_dir / "parameters.json").read_text()))
    key = f"{sdb.ALL}/{params.primary_ratio}"
    lake_dir = run_dir / "lakes"
    results = [json.loads(p.read_text()) for p in sorted(lake_dir.glob("*.json"))]
    lakes, training, kinds = [], [], {}
    for r in results:
        npz = lake_dir / f"{sdb.safe_name(r['lake_id'])}.npz"
        if r["status"] != "ok" or not npz.exists():
            continue
        samples = sdb.Samples.load(npz).buffered(params.shore_buffer_px)
        if key not in samples.psdb:
            continue
        kind = KIND_GROUPS.get(r.get("waterbody_kind") or sdb.DEFAULT_KIND, "lake")
        kinds[r["lake_id"]] = kind
        lakes.append((r["lake_id"], samples))
        gt = r.get("ground_truth", {})
        training.append(
            {
                "lake_id": r["lake_id"],
                "group": kind,
                "source": gt.get("source"),
                "licence": gt.get("licence"),
                "npz_sha256": sha256_file(npz),
            }
        )
    if not lakes:
        raise SystemExit(f"{run_dir}: no finished waterbodies with {key}")
    groups = {"all": calibrate_group(lakes, key, params)}
    for group in sorted(set(kinds.values())):
        subset = [(lake_id, s) for lake_id, s in lakes if kinds[lake_id] == group]
        groups[group] = calibrate_group(subset, key, params)
    priors = {}
    for name in sorted({n for _, s in lakes for n in s.priors}):
        values, targets = [], []
        for _, s in lakes:
            if name in s.priors:
                values.append(s.priors[name][s.in_strip].astype(float))
                targets.append(s.target[s.in_strip])
        priors[name] = {
            "error_m": sdb.prior_error(lakes, name),
            "sigma_by_class_m": _finite_or_none(
                sdb.sigma_by_class(np.concatenate(values), np.concatenate(targets))
            ),
        }
    model = {
        "format": MODEL_FORMAT,
        "algorithm_version": ALGORITHM_VERSION,
        "built_at": built_at or _now(),
        "parameters": params.to_dict(),
        "parameters_sha256": canonical_sha256(params.to_dict()),
        "composite": sdb.ALL,
        "ratio": params.primary_ratio,
        "depth_classes_m": [[lo, None if math.isinf(hi) else hi] for lo, hi in sdb.DEPTH_CLASSES],
        "training": {"waterbodies": training},
        "groups": groups,
        "priors": priors,
    }
    tmp = Path(model_path).with_suffix(".tmp")
    tmp.write_text(json.dumps(model, sort_keys=True, indent=1, allow_nan=False) + "\n")
    tmp.replace(model_path)
    return model


def _now():
    return (
        datetime.datetime.now(datetime.UTC)
        .replace(microsecond=0)
        .isoformat()
        .replace("+00:00", "Z")
    )


# --- per-cell ranges and quality ------------------------------------------------------------------


@dataclass(frozen=True)
class ExportOptions:
    """Export thresholds (recorded in the header via parameters_sha256 and `options`).

    quality = 100 * exp(-sigma / quality_sigma_scale_m), at least 1 for any cell with data;
    a number with unknown uncertainty gets sigma = unknown_sigma_fraction * depth.
    """

    fusion_mode: str = "blend"
    fit: str | None = None  # None: the fit selected in the model file
    quality_sigma_scale_m: float = 1.0
    unknown_sigma_fraction: float = 0.5
    resolution_m: float = 10.0
    tile_px: int = TILE_PX

    def to_dict(self):
        return dataclasses.asdict(self)


def quality_from_sigma(sigma, scale):
    with np.errstate(invalid="ignore", over="ignore"):
        q = np.rint(100.0 * np.exp(-np.asarray(sigma, dtype=float) / scale))
    return np.clip(np.nan_to_num(q, nan=1.0), 1, 100)


def cell_ranges(value, deeper, limit, sigma, deeper_sigma, measured_mask, measured, options):
    """(depth_min, depth_max, quality) per cell from fused values.

    - no data: NaN, NaN, quality 0;
    - "deeper than": min = limit, max = NaN, quality from the uncertainty at the limit
      (measured open deepest class: quality 100);
    - measured map cells: point +- its sigma (no sigma: exact, quality 100), closed zone =
      its class range, quality from (hi - lo) / sqrt(12);
    - other numbers: value +- sigma (unknown: unknown_sigma_fraction * value), min clipped
      at 0, quality from sigma.
    """
    value = np.asarray(value, dtype=float)
    n = len(value)
    dmin = np.full(n, np.nan)
    dmax = np.full(n, np.nan)
    quality = np.zeros(n)
    numeric = np.isfinite(value) & ~deeper
    with np.errstate(invalid="ignore"):
        sd = np.where(np.isfinite(sigma), sigma, options.unknown_sigma_fraction * value)
    dmin[numeric] = np.maximum(value[numeric] - sd[numeric], 0.0)
    dmax[numeric] = value[numeric] + sd[numeric]
    quality[numeric] = quality_from_sigma(sd[numeric], options.quality_sigma_scale_m)
    dmin[deeper] = limit[deeper]
    quality[deeper] = quality_from_sigma(deeper_sigma[deeper], options.quality_sigma_scale_m)
    point, lo, hi, point_sigma = measured
    on_map = measured_mask & (numeric | deeper)
    is_point = on_map & np.isfinite(point)
    exact = is_point & ~np.isfinite(point_sigma)
    dmin[exact] = point[exact]
    dmax[exact] = point[exact]
    quality[exact] = 100
    with np.errstate(invalid="ignore"):
        zone = on_map & ~is_point & np.isfinite(lo) & np.isfinite(hi)
        open_zone = on_map & ~is_point & np.isfinite(lo) & np.isinf(hi)
    dmin[zone] = lo[zone]
    dmax[zone] = hi[zone]
    quality[zone] = quality_from_sigma(
        (hi[zone] - lo[zone]) / math.sqrt(12), options.quality_sigma_scale_m
    )
    quality[open_zone] = 100
    return dmin, dmax, quality


# --- rasters and tiles ----------------------------------------------------------------------------


def wgs84_grid(bounds_utm, crs, resolution_m):
    """EPSG:4326 transform and shape covering projected bounds at about `resolution_m`,
    snapped to multiples of the cell size (stable between runs and waterbodies)."""
    from rasterio.transform import from_origin
    from rasterio.warp import transform_bounds

    west, south, east, north = transform_bounds(crs, "EPSG:4326", *bounds_utm)
    dy = resolution_m / EARTH_M_PER_DEG
    dx = resolution_m / (EARTH_M_PER_DEG * math.cos(math.radians((south + north) / 2)))
    x0 = math.floor(west / dx) * dx
    y1 = math.ceil(north / dy) * dy
    width = max(1, math.ceil((east - x0) / dx))
    height = max(1, math.ceil((y1 - south) / dy))
    return from_origin(x0, y1, dx, dy), (height, width)


def to_wgs84(bands, transform, crs, resolution_m):
    """Reproject the four bands to EPSG:4326 by nearest neighbour.

    Nearest keeps every output cell equal to one source cell at about the same size: no
    averaging invents depths, ranges stay those of a real cell, codes and quality stay
    valid, and all four bands of a cell come from the same source cell.
    """
    from rasterio.enums import Resampling
    from rasterio.transform import Affine
    from rasterio.warp import reproject

    rows, cols = np.nonzero(bands[3] > 0)
    if not len(rows):
        return None
    r0, r1 = rows.min(), rows.max() + 1
    c0, c1 = cols.min(), cols.max() + 1
    window = np.ascontiguousarray(bands[:, r0:r1, c0:c1])
    src_transform = transform * Affine.translation(c0, r0)
    dst_transform, shape = wgs84_grid(
        _utm_bounds(src_transform, r1 - r0, c1 - c0), crs, resolution_m
    )
    out = np.empty((4, *shape), dtype=np.float32)
    out[:2] = np.nan
    out[2:] = 0
    for band in range(4):
        reproject(
            source=window[band],
            destination=out[band],
            src_transform=src_transform,
            src_crs=crs,
            dst_transform=dst_transform,
            dst_crs="EPSG:4326",
            resampling=Resampling.nearest,
            src_nodata=np.nan if band < 2 else 0,
            dst_nodata=np.nan if band < 2 else 0,
        )
    return out, dst_transform


def _utm_bounds(transform, height, width):
    west = transform.c
    north = transform.f
    return (west, north + transform.e * height, west + transform.a * width, north)


def geotiff_bytes(data, transform):
    """A tile as GeoTIFF bytes: EPSG:4326, four float32 bands, deflate, NaN nodata."""
    from rasterio.io import MemoryFile

    profile = {
        "driver": "GTiff",
        "width": data.shape[2],
        "height": data.shape[1],
        "count": 4,
        "dtype": "float32",
        "crs": "EPSG:4326",
        "transform": transform,
        "nodata": np.nan,
        "compress": "deflate",
    }
    with MemoryFile() as memory:
        with memory.open(**profile) as dst:
            dst.write(data)
            for i, name in enumerate(BAND_NAMES, start=1):
                dst.set_band_description(i, name)
        return memory.read()


def split_tiles(data, transform, tile_px):
    """(part, tile data, tile transform) for windows of at most tile_px with any data."""
    from rasterio.transform import Affine

    out = []
    for r, c, h, w in sdb.grid_tiles(data.shape[1:], tile_px):
        tile = data[:, r : r + h, c : c + w]
        if not (tile[3] > 0).any():
            continue
        out.append((len(out), tile, transform * Affine.translation(c, r)))
    return out


def source_shares(provenance):
    codes = provenance[provenance > 0]
    n = len(codes)
    if not n:
        return {}
    shares = {
        "s2": int(np.isin(codes, (3, 4)).sum()) / n,
        "icesat2": int((codes == 2).sum()) / n,
        "measured": int((codes == 1).sum()) / n,
        "model_prior": int((codes == 6).sum()) / n,
        "blend": int((codes == 5).sum()) / n,
    }
    return {k: round(v, 4) for k, v in shares.items() if v > 0}


# --- one waterbody --------------------------------------------------------------------------------


def waterbody_key(feature):
    return f"{feature['source']}:{feature['source_id']}"


def _empty_truth(header):
    empty = np.zeros(0)
    return sdb.GroundTruth(header, empty, empty, empty, [], empty)


def regional_choice(model_file, group, samples, psdb, params, fit_override):
    """(Model, pSDB in its space, sigmas, label, fit) from the model file for a waterbody
    without local depths; a variant needing anchors falls back to raw without them."""
    groups = model_file["groups"]
    entry = groups.get(group) or groups["all"]
    if entry["raw"]["model"] is None:
        entry = groups["all"]
    selected = entry["selected"]
    fit = fit_override or selected["fit"]
    raw = model_from_json(entry["raw"]["model"])
    if raw is None:
        return None, None, None, "none", fit
    variant = selected["variant"]
    anchors = sdb.lake_anchors(samples, psdb, params)
    if variant != "raw" and not anchors.usable(params):
        variant = "raw"
    if variant == "normalized" and entry["normalized"]["model"] is not None:
        model = model_from_json(entry["normalized"]["model"])
        return (
            model,
            sdb.normalized_psdb(psdb, anchors),
            sigmas_from_json(entry["normalized"]["sigmas"]),
            "s2_regional:normalized",
            fit,
        )
    if variant == "anchored":
        model = sdb.anchored_model(raw, anchors, entry["shore_anchor_depth_m"], params)
        return model, psdb, sigmas_from_json(entry["raw"]["sigmas"]), "s2_regional:anchored", fit
    return raw, psdb, sigmas_from_json(entry["raw"]["sigmas"]), "s2_regional:raw", fit


def export_waterbody(
    feature, model_file, params, options, inputs, search, reader_factory, *, scope=None
):
    """Lines (without the dataset header) and metadata for one waterbody."""
    group = KIND_GROUPS.get(feature.get("kind"), "lake")
    header = {
        "lake_id": waterbody_key(feature),
        "waterbody_kind": "river" if group == "river" else "lake",
        "geometry": feature["geometry"],
        "source": None,
    }
    if feature["source"] == "hydrolakes-v10":
        header["hylak_id"] = feature["source_id"]
    meta = {"key": header["lake_id"], "years": [], "credits": [], "lines": 0}
    import shapely
    from shapely.geometry import shape as to_shape

    lake_ll = shapely.make_valid(to_shape(feature["geometry"]))
    scenes = search(list(lake_ll.bounds if scope is None else scope))
    icesat2 = sdb.read_icesat2(inputs.get("icesat2", []))
    measured, _ = sdb.read_measured(inputs.get("measured", []), None)
    prep = sdb.prepare_waterbody(
        header,
        _empty_truth(header),
        params,
        scenes,
        icesat2,
        measured,
        inputs.get("priors"),
        allow_no_scenes=measured is not None or icesat2 is not None or bool(inputs.get("priors")),
        scope=scope,
    )
    if prep["status"] != "ok":
        return [], meta | {"status": prep["status"]}
    records, stacks = (
        sdb.waterbody_stacks(prep, scenes, reader_factory, params) if scenes else ([], {})
    )
    used = [i for i, r in enumerate(records) if r["used"]]
    samples = prep["samples"]
    key = f"{model_file['composite']}/{model_file['ratio']}"
    n = len(samples.rows)
    if used:
        median, count = sdb.composite(
            np.stack([stacks[model_file["ratio"]][i] for i in used]), params.min_scenes
        )
        samples.psdb[key] = median
        samples.scenes[key] = count.astype(np.int16)
    else:
        samples.psdb[key] = np.full(n, np.nan, dtype=np.float32)
    samples = samples.buffered(params.shore_buffer_px)
    psdb = samples.psdb[key].astype(float)

    measured_src = sdb.measured_source(
        samples.meas_point, samples.meas_lo, samples.meas_hi, samples.meas_sigma
    )
    ice = sdb.icesat2_source(samples)
    local = sdb.local_calibration(
        samples, psdb, sdb._first_finite(ice.value, measured_src.value), params
    )
    if local["model"] is not None:
        model, s2_psdb, sigmas, label = local["model"], psdb, local["sigmas"], "s2_local"
        fit = options.fit or model_file["groups"]["all"]["selected"]["fit"]
        code = "s2_local"
    else:
        model, s2_psdb, sigmas, label, fit = regional_choice(
            model_file, group, samples, psdb, params, options.fit
        )
        code = "s2_regional"
    sources, s2 = [measured_src], None
    if model is not None:
        s2 = sdb.s2_source(model, sigmas, s2_psdb, fit, code)
        s2 = sdb.gated(s2, params.gate_sigma_m, params.gate_min_r, model.r)
    sources.append(sdb.gated(ice, params.gate_sigma_m, params.gate_min_r))
    if s2 is not None:
        sources.append(s2)
    prior_errors = model_file.get("priors", {})
    order = sorted(
        samples.priors,
        key=lambda name: (prior_errors.get(name, {}).get("error_m") is None,
                          prior_errors.get(name, {}).get("error_m") or 0.0, name),
    )  # fmt: skip
    prior_sources = []
    for name in order:
        src = sdb.prior_source(samples, name)
        class_sigmas = prior_errors.get(name, {}).get("sigma_by_class_m")
        if class_sigmas is not None:
            src = dataclasses.replace(
                src, sigma=sdb.class_sigma(src.value, _array_or_nan(class_sigmas))
            )
        prior_sources.append(src)
    sources += prior_sources
    value, deeper, limit, codes, sigma, winner = sdb.fuse_detail(sources, options.fusion_mode)
    s2_value = s2.value if s2 is not None else np.full(n, np.nan)
    codes = sdb.split_icesat2_code(codes, s2_value)
    deeper_sigma = np.full(n, np.nan)
    if model is not None and sigmas is not None:
        deeper_sigma = sdb.class_sigma(np.where(deeper, limit, np.nan), sigmas[fit])
    measured_mask = winner == 0
    dmin, dmax, quality = cell_ranges(
        value,
        deeper,
        limit,
        sigma,
        deeper_sigma,
        measured_mask,
        (
            samples.meas_point.astype(float),
            samples.meas_lo.astype(float),
            samples.meas_hi.astype(float),
            samples.meas_sigma.astype(float),
        ),
        options,
    )
    provenance = np.array([CONTRACT_CODES.get(sdb.PROVENANCE[c], 0) for c in codes])
    has_data = (provenance > 0) & samples.in_strip
    shape = prep["shape"]
    if scope is not None:
        include = sdb.rasterize_geometry(prep["scoped_area"], prep["transform"], shape)
        has_data &= include[samples.rows, samples.cols]
    bands = np.empty((4, *shape), dtype=np.float32)
    bands[:2] = np.nan
    bands[2:] = 0
    rows, cols = samples.rows[has_data], samples.cols[has_data]
    bands[0, rows, cols] = dmin[has_data]
    bands[1, rows, cols] = dmax[has_data]
    bands[2, rows, cols] = quality[has_data]
    bands[3, rows, cols] = provenance[has_data]
    mapped_surface = feature["geometry"]["type"] in ("Polygon", "MultiPolygon")
    wet = None
    if group == "river" and mapped_surface:
        from rasterio.features import geometry_mask

        wet = geometry_mask(
            [prep["lake"]], out_shape=shape, transform=prep["transform"], invert=True
        )
    relief = (
        grid_relief.extract(
            bands,
            prep["transform"],
            prep["crs"],
            wet=wet,
            single_measured_dataset=measured is None or len(measured["headers"]) <= 1,
        )
        if mapped_surface
        else []
    )
    reprojected = to_wgs84(bands, prep["transform"], prep["crs"], options.resolution_m)
    if reprojected is None:
        return [], meta | {"status": "no_depth_cells"}
    data, transform = reprojected
    if scope is not None:
        from rasterio.transform import Affine
        from shapely.geometry import box

        include = sdb.rasterize_geometry(box(*scope), transform, data.shape[1:])
        data[:2, ~include] = np.nan
        data[2:, ~include] = 0
        rows, cols = np.nonzero(data[3])
        if not len(rows):
            return [], meta | {"status": "no_depth_cells"}
        # Cropping the empty border keeps the GeoTIFF footprint in its public tile.
        top, left = rows.min(), cols.min()
        data = np.ascontiguousarray(data[:, top : rows.max() + 1, left : cols.max() + 1])
        transform = transform * Affine.translation(left, top)
    dates = [records[i]["date"] for i in used]
    processing = {
        "calibration": label,
        "fit": fit,
        "limit_m": None if model is None else round(float(model.limit_m), 2),
    }
    lines = []
    for part, tile, tile_transform in split_tiles(data, transform, options.tile_px):
        tiff = geotiff_bytes(tile, tile_transform)
        tile_processing = (
            processing
            if lines
            else processing
            | {
                "relief_version": grid_relief.VERSION,
                "relief_features": relief,
            }
        )
        lines.append(
            {
                "waterbody": {"source": feature["source"], "source_id": str(feature["source_id"])},
                "part": part,
                "geotiff": base64.b64encode(tiff).decode("ascii"),
                "sha256": sha256_bytes(tiff),
                "image_dates": dates,
                "sources": source_shares(tile[3]),
                "processing": tile_processing,
            }
        )
    exported = provenance[has_data]
    credits = []
    if (exported == 2).any() and icesat2 is not None:
        credits.append("NASA ICESat-2")
    if (exported == 1).any() and measured is not None:
        credits += [
            h.get("attribution") or f"{h.get('source')} ({h.get('licence')})"
            for h in measured["headers"]
        ]
    if (exported == 6).any():
        credits += [f"model:{name}" for name in order]
    years = sorted({d[:4] for d in dates}) if np.isin(exported, (3, 4, 5)).any() else []
    return lines, meta | {"status": "ok", "years": years, "credits": credits, "lines": len(lines)}


# --- export run -------------------------------------------------------------------------------------


def copernicus_credit(years):
    years = sorted({int(y) for y in years})
    if not years:
        return None
    if years == list(range(years[0], years[-1] + 1)) and len(years) > 1:
        span = f"{years[0]}–{years[-1]}"
    else:
        span = ", ".join(str(y) for y in years)
    return f"Contains modified Copernicus Sentinel data {span}"


def dataset_header(
    parameters_sha256,
    input_sha256,
    metas,
    prior_credits,
    built_at,
    options,
    params,
    dataset_id=DATASET_ID,
):
    years = {y for m in metas for y in m.get("years", [])}
    credits = []
    copernicus = copernicus_credit(years)
    if copernicus:
        credits.append(copernicus)
    seen = set()
    for meta in metas:
        for credit in meta.get("credits", []):
            if credit.startswith("model:"):
                credit = prior_credits.get(credit[6:])
                if not credit:
                    continue
            if credit not in seen:
                seen.add(credit)
                credits.append(credit)
    return {
        "dataset": {
            "id": dataset_id,
            "kind": "fused_depth_grid",
            "srid": 4326,
            "algorithm_version": ALGORITHM_VERSION,
            "parameters_sha256": parameters_sha256,
            "input_sha256": input_sha256,
            "attribution": "; ".join(credits),
            "licence": "mixed, see sources",
            "built_at": built_at,
            "thresholds": {
                "strip_m": params.strip_m,
                "saturation_k": params.saturation_k,
                "gate_sigma_m": params.gate_sigma_m,
                "gate_min_r": params.gate_min_r,
                "min_local_pixels": params.min_local_pixels,
                "shore_buffer_px": params.shore_buffer_px,
                "years": list(params.years),
                "max_scenes_per_window": params.max_scenes_per_window,
                "strip_tiles_only": params.strip_tiles_only,
            }
            | options.to_dict(),
        }
    }


def read_features(path):
    features = []
    with sdb._open_text(path) as lines:
        for line in lines:
            if not line.strip():
                continue
            record = json.loads(line)
            if "dataset" in record:
                continue
            for field in ("id", "source", "source_id", "kind", "geometry"):
                if field not in record:
                    raise ValueError(f"{path}: waterbody line without {field!r}")
            features.append(record)
    return sorted(features, key=lambda f: (f["source"], str(f["source_id"])))


def match_inputs(paths):
    """{lake_id: [files]} of ICESat-2 / measured files; header lake_id must be the
    waterbody id (uuid) or "<source>:<source_id>"."""
    out = {}
    for path in sdb.ground_truth_files(paths):
        out.setdefault(str(sdb.read_header(path)["lake_id"]), []).append(path)
    return out


def export_parameters_sha256(params, options, model_sha256, model_priors):
    """Identity of the export settings: algorithm, parameters, options, model and priors."""
    return canonical_sha256(
        {
            "algorithm_version": ALGORITHM_VERSION,
            "params": params.to_dict(),
            "options": options.to_dict(),
            "model_sha256": model_sha256,
            "model_priors": sorted((model_priors or {}).keys()),
        }
    )


# Faster settings for computing one waterbody when a user opens it: the two latest years
# and at most 3 clearest days per season window; grid tiles without nearshore strip pixels
# are not read. Small tiles were tried and were slower: every tile re-opens each image, and
# the reads are latency bound, so tiles stay at 10 km.
ON_DEMAND_PROFILE = {
    "years": (2024, 2025),
    "max_scenes_per_window": 3,
    "strip_tiles_only": True,
}


def apply_profile(params, profile):
    if profile in (None, "full"):
        return params
    if profile != "on-demand":
        raise ValueError(f"unknown profile {profile!r}")
    return dataclasses.replace(params, **ON_DEMAND_PROFILE)


def build_waterbody_ndjson(
    feature,
    model_file,
    model_sha256,
    params,
    options,
    inputs,
    search,
    reader_factory,
    built_at,
    dataset_id,
    input_sha256,
    prior_credits=None,
    *,
    scope=None,
):
    """The complete fused-nearshore-v1 NDJSON text of one waterbody (on-demand build) and
    its metadata; text is None when no tile has data."""
    lines, meta = export_waterbody(
        feature, model_file, params, options, inputs, search, reader_factory, scope=scope
    )
    if not lines:
        return None, meta
    header = dataset_header(
        export_parameters_sha256(params, options, model_sha256, inputs.get("priors")),
        input_sha256,
        [meta],
        prior_credits or {},
        built_at,
        options,
        params,
        dataset_id,
    )
    text = json.dumps(header, sort_keys=True, ensure_ascii=False) + "\n"
    text += "".join(json.dumps(line, sort_keys=True) + "\n" for line in lines)
    return text, meta


def export(
    geometries,
    model_path,
    out_path,
    params,
    options,
    icesat2_paths=(),
    measured_paths=(),
    model_priors=None,
    prior_credits=None,
    workers=2,
    built_at=None,
    search_factory=None,
    reader_factory=None,
):
    """Export the fused grid; resumable via OUT.parts/, output assembled deterministically."""
    model_file = json.loads(Path(model_path).read_text())
    if model_file.get("format") != MODEL_FORMAT:
        raise SystemExit(f"{model_path}: not a {MODEL_FORMAT} file")
    features = read_features(geometries)
    input_sha256 = sha256_file(geometries)
    parameters_sha256 = export_parameters_sha256(
        params, options, sha256_file(model_path), model_priors
    )
    parts_dir = Path(str(out_path) + ".parts")
    parts_dir.mkdir(parents=True, exist_ok=True)
    manifest = {"parameters_sha256": parameters_sha256, "input_sha256": input_sha256}
    manifest_path = parts_dir / "manifest.json"
    if manifest_path.exists():
        if json.loads(manifest_path.read_text()) != manifest:
            raise SystemExit(f"{parts_dir} belongs to another export; use another --out")
    else:
        manifest_path.write_text(json.dumps(manifest) + "\n")
    ice = match_inputs(icesat2_paths)
    measured = match_inputs(measured_paths)
    search_factory = search_factory or sdb._stac_search
    reader_factory = reader_factory or sdb._stac_reader

    def run_one(feature):
        import rasterio

        inputs = {
            "icesat2": ice.get(feature["id"], []) + ice.get(waterbody_key(feature), []),
            "measured": measured.get(feature["id"], []) + measured.get(waterbody_key(feature), []),
            "priors": model_priors,
        }
        with rasterio.Env(**sdb.GDAL_ENV):
            lines, meta = export_waterbody(
                feature, model_file, params, options, inputs, search_factory(params), reader_factory
            )
        name = sdb.safe_name(waterbody_key(feature))
        tmp = parts_dir / f"{name}.ndjson.tmp"
        tmp.write_text("".join(json.dumps(line, sort_keys=True) + "\n" for line in lines))
        tmp.replace(parts_dir / f"{name}.ndjson")
        sdb.write_json(parts_dir / f"{name}.json", meta)
        return meta

    done = {p.stem for p in parts_dir.glob("*.json") if p.name != "manifest.json"}
    todo = [f for f in features if sdb.safe_name(waterbody_key(f)) not in done]
    failed = 0
    with ThreadPoolExecutor(max(workers, 1)) as pool:
        futures = {pool.submit(run_one, f): f for f in todo}
        for future in as_completed(futures):
            feature = futures[future]
            try:
                meta = future.result()
            except Exception as error:  # network or a broken tile: retried on the next run
                failed += 1
                print(
                    f"failed {waterbody_key(feature)}: {type(error).__name__}: {error}",
                    file=sys.stderr,
                )
                continue
            print(f"{meta['key']}: {meta['status']} ({meta['lines']} tiles)", flush=True)
    if failed:
        raise SystemExit(f"{failed} waterbodies failed; run again to retry them")
    metas = []
    for feature in features:
        name = sdb.safe_name(waterbody_key(feature))
        metas.append(json.loads((parts_dir / f"{name}.json").read_text()))
    header = dataset_header(
        parameters_sha256,
        input_sha256,
        metas,
        prior_credits or {},
        built_at or _now(),
        options,
        params,
    )
    tmp = Path(str(out_path) + ".tmp")
    with tmp.open("w") as out:
        out.write(json.dumps(header, sort_keys=True, ensure_ascii=False) + "\n")
        for feature in features:
            name = sdb.safe_name(waterbody_key(feature))
            out.write((parts_dir / f"{name}.ndjson").read_text())
    tmp.replace(out_path)
    statuses = {}
    for meta in metas:
        statuses[meta["status"]] = statuses.get(meta["status"], 0) + 1
    return {"waterbodies": len(features), "status": statuses, "sha256": sha256_file(out_path)}


# --- CLI -------------------------------------------------------------------------------------------


def _parse_credits(values):
    out = {}
    for value in values or []:
        name, sep, text = value.partition("=")
        if not sep or not text:
            raise SystemExit(f"--model-prior-credit must look like name=TEXT, got {value!r}")
        out[name] = text
    return out


def main(argv=None):
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    sub = parser.add_subparsers(dest="command", required=True)
    cal = sub.add_parser("calibrate", help="train regional models from an sdb run directory")
    cal.add_argument("--run", type=Path, required=True)
    cal.add_argument("--model", type=Path, required=True)
    cal.add_argument("--built-at")
    exp = sub.add_parser("export", help="write the fused-nearshore-v1 NDJSON")
    exp.add_argument("geometries", type=Path)
    exp.add_argument("--model", type=Path, required=True)
    exp.add_argument("--out", type=Path, required=True)
    exp.add_argument("--icesat2", nargs="*", type=Path, default=[])
    exp.add_argument("--measured", nargs="*", type=Path, default=[])
    exp.add_argument("--model-prior", action="append", default=[], help="NAME=PATH")
    exp.add_argument("--globathy", type=Path, help="alias for --model-prior globathy=PATH")
    exp.add_argument("--model-prior-credit", action="append", default=[], help="NAME=TEXT")
    exp.add_argument("--workers", type=int, default=2)
    exp.add_argument("--built-at", help="fixed header timestamp for byte-identical output")
    exp.add_argument("--years", type=int, nargs="+", help="imagery years (default: model's)")
    exp.add_argument("--strip-m", type=float)
    exp.add_argument("--saturation-k", type=float)
    exp.add_argument("--gate-sigma-m", type=float)
    exp.add_argument("--gate-min-r", type=float)
    exp.add_argument("--min-local-pixels", type=int)
    defaults = ExportOptions()
    exp.add_argument("--fusion-mode", choices=sdb.FUSION_MODES, default=defaults.fusion_mode)
    exp.add_argument("--fit", choices=sdb.FITS)
    exp.add_argument("--quality-sigma-scale-m", type=float, default=defaults.quality_sigma_scale_m)
    exp.add_argument(
        "--unknown-sigma-fraction", type=float, default=defaults.unknown_sigma_fraction
    )
    exp.add_argument("--resolution-m", type=float, default=defaults.resolution_m)
    exp.add_argument(
        "--profile", choices=("full", "on-demand"), default="full", help="imagery profile"
    )
    args = parser.parse_args(argv)

    if args.command == "calibrate":
        model = calibrate(args.run, args.model, args.built_at)
        print(json.dumps({g: v["selected"] for g, v in model["groups"].items()}))
        return
    model_file = json.loads(args.model.read_text())
    params = sdb.Params.from_dict(model_file["parameters"])
    overrides = {
        "years": tuple(args.years) if args.years else None,
        "strip_m": args.strip_m,
        "saturation_k": args.saturation_k,
        "gate_sigma_m": args.gate_sigma_m,
        "gate_min_r": args.gate_min_r,
        "min_local_pixels": args.min_local_pixels,
    }
    params = apply_profile(params, args.profile)
    params = dataclasses.replace(params, **{k: v for k, v in overrides.items() if v is not None})
    options = ExportOptions(
        fusion_mode=args.fusion_mode,
        fit=args.fit,
        quality_sigma_scale_m=args.quality_sigma_scale_m,
        unknown_sigma_fraction=args.unknown_sigma_fraction,
        resolution_m=args.resolution_m,
    )
    result = export(
        args.geometries,
        args.model,
        args.out,
        params,
        options,
        icesat2_paths=args.icesat2,
        measured_paths=args.measured,
        model_priors=sdb.parse_model_priors(args.model_prior, args.globathy),
        prior_credits=_parse_credits(args.model_prior_credit),
        workers=args.workers,
        built_at=args.built_at,
    )
    print(json.dumps(result))


if __name__ == "__main__":
    main()

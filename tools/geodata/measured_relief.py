"""Extract relief evidence from measured bed elevations on explicit transects."""

import argparse
import hashlib
import json
import math
from contextlib import ExitStack
from pathlib import Path
from tempfile import NamedTemporaryFile

import numpy as np
from tools.geodata.relief_profiles import ProfileInterval, slope_breaks, thalweg_interval


def extract(
    rasters,
    source_crs,
    transects,
    *,
    spacing_m,
    error_bound_m,
    half_window,
    river_water=None,
    max_section_gap_m=None,
):
    """Return WGS84 evidence; water is the verified polygon of a single river reach.

    Transects are straight two-point WGS84 LineStrings. River sections are
    ordered upstream to downstream (or vice versa) and cross both banks.
    Adjacent sections are not joined if the connector leaves the verified
    water polygon or crosses a missing raster cell.
    """
    from rasterio.crs import CRS
    from rasterio.warp import transform
    from shapely.geometry import LineString, Point, shape
    from shapely.ops import substring
    from shapely.ops import transform as transform_shape

    crs = CRS.from_user_input(source_crs)
    if not crs.is_projected or crs.linear_units_factor[1] != 1:
        raise ValueError("Survey CRS must be projected in metres")
    if not math.isfinite(spacing_m) or spacing_m <= 0:
        raise ValueError("Positive sample spacing required")
    if not rasters or any(
        raster.crs not in (crs, None)
        or not raster.transform.is_rectilinear
        or raster.transform.a <= 0
        or raster.transform.e >= 0
        for raster in rasters
    ):
        raise ValueError("Expected north-up tiles in the survey CRS")
    if spacing_m < max(max(raster.res) for raster in rasters):
        raise ValueError("Sample spacing must not be finer than the survey grid")

    def project(x, y):
        return transform("EPSG:4326", crs, x, y)

    wet = transform_shape(project, shape(river_water)) if river_water is not None else None
    if wet is not None and (
        wet.geom_type != "Polygon"
        or not wet.is_valid
        or wet.is_empty
        or max_section_gap_m is None
        or not math.isfinite(max_section_gap_m)
        or max_section_gap_m <= 0
    ):
        raise ValueError("A continuous river water polygon and positive section gap are required")

    def coordinates(points):
        xs, ys = np.asarray(points).T.tolist()
        lon, lat = transform(crs, "EPSG:4326", xs, ys)
        return list(zip(lon, lat, strict=True))

    features = []
    ids = set()
    previous = None
    for transect in transects:
        if not isinstance(transect["id"], str) or transect["id"] in ids:
            raise ValueError("Transect IDs must be unique strings")
        ids.add(transect["id"])
        line = shape(transect["geometry"])
        if (
            line.geom_type != "LineString"
            or line.has_z
            or len(line.coords) != 2
            or not line.is_valid
            or any(abs(lon) > 180 or abs(lat) >= 90 for lon, lat in line.coords)
        ):
            raise ValueError("Each transect must be a straight LineString")
        projected = transform_shape(project, line)
        if wet is not None:
            if any(wet.covers(Point(p)) for p in projected.coords):
                raise ValueError("A river transect must begin and end outside the water polygon")
            projected = projected.intersection(wet)
            if projected.geom_type != "LineString" or projected.length <= spacing_m:
                previous = None
                continue
            # A clipped endpoint sits on the boundary between raster cells.
            # Sample inside the wet footprint to avoid selecting a dry cell.
            projected = substring(projected, spacing_m / 2, projected.length - spacing_m / 2)
        points, spacing = _section_samples(projected, spacing_m)
        elevations = _sample(rasters, points)
        for brk in slope_breaks(
            elevations, spacing_m=spacing, error_bound_m=error_bound_m, half_window=half_window
        ):
            features.append(
                _feature(
                    "slope_break_candidate",
                    coordinates(points[brk.interval.first : brk.interval.last + 1]),
                    transect_ids=[transect["id"]],
                    grade_change=brk.grade_change,
                    minimum_grade_change=brk.minimum_grade_change,
                )
            )
        if wet is None:
            continue
        interval = thalweg_interval(elevations, error_bound_m=error_bound_m)
        if interval is None:
            previous = None
            continue
        start, end = points[[interval.first, interval.last]]
        centre = (start + end) / 2
        width = float(np.linalg.norm(end - start) + spacing)
        current = (transect["id"], centre, width, projected)
        if previous is not None and not np.array_equal(previous[1], centre):
            segment = LineString([previous[1], centre])
            if (
                segment.length <= max_section_gap_m
                and not previous[3].intersects(projected)
                and wet.covers(segment)
                and _surveyed_segment(rasters, segment)
            ):
                features.append(
                    _feature(
                        "channel_axis_candidate",
                        coordinates([previous[1], centre]),
                        transect_ids=[previous[0], current[0]],
                        profile_band_width_m=[previous[2], width],
                    )
                )
        features.append(_thalweg_feature(interval, points, coordinates, transect["id"], width))
        previous = current
    return {"type": "FeatureCollection", "features": features}


def _section_samples(line, spacing_m):
    start, end = np.asarray(line.coords)[[0, -1]]
    intervals = max(1, math.floor(line.length / spacing_m))
    if intervals > 25_000:
        raise ValueError("Transect exceeds the sample budget")
    return np.linspace(start, end, intervals + 1), line.length / intervals


def _sample(rasters, points):
    result = np.full(len(points), np.nan)
    for raster in rasters:
        left, bottom, right, top = raster.bounds
        x, y = points.T
        within = np.flatnonzero((x >= left) & (x < right) & (y > bottom) & (y <= top))
        for idx, row in zip(within, raster.sample(points[within], masked=True), strict=True):
            value = row[0]
            if np.ma.is_masked(value) or not np.isfinite(value):
                continue
            if np.isfinite(result[idx]) and result[idx] != value:
                raise ValueError("Conflicting overlapping survey cells")
            result[idx] = value
    return result


def _surveyed_segment(rasters, segment):
    from rasterio.features import geometry_mask
    from rasterio.windows import Window
    from shapely.geometry import box

    for raster in rasters:
        if not box(*raster.bounds).contains(segment):
            continue
        left, bottom, right, top = segment.bounds
        row0, col0 = raster.index(left, top)
        row1, col1 = raster.index(right, bottom)
        rows = (max(0, row0 - 1), min(raster.height, row1 + 2))
        cols = (max(0, col0 - 1), min(raster.width, col1 + 2))
        if (rows[1] - rows[0]) * (cols[1] - cols[0]) > 1_000_000:
            continue
        window = Window.from_slices(rows, cols)
        values = raster.read(1, window=window, masked=True).astype(float).filled(np.nan)
        touched = geometry_mask(
            [segment],
            out_shape=values.shape,
            transform=raster.window_transform(window),
            all_touched=True,
            invert=True,
        )
        if touched.any() and np.all(np.isfinite(values[touched])):
            return True
    return False


def _thalweg_feature(interval: ProfileInterval, points, coordinates, transect_id, width):
    return _feature(
        "channel_profile_candidate",
        coordinates(points[interval.first : interval.last + 1]),
        transect_ids=[transect_id],
        profile_band_width_m=width,
    )


def _feature(kind, coordinates, **properties):
    geometry = (
        {"type": "Point", "coordinates": coordinates[0]}
        if len(coordinates) == 1
        else {"type": "LineString", "coordinates": coordinates}
    )
    return {
        "type": "Feature",
        "geometry": geometry,
        "properties": {"kind": kind, **properties},
    }


def main():
    import rasterio

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    manifest = json.loads(args.manifest.read_text(encoding="utf-8"))
    with ExitStack() as stack:
        rasters = []
        inputs = []
        for source in manifest["inputs"]:
            path = args.manifest.parent / source["path"]
            with path.open("rb") as stream:
                digest = hashlib.file_digest(stream, "sha256").hexdigest()
            if digest != source["sha256"]:
                raise ValueError(f"Survey checksum mismatch: {path.name}")
            for member in source.get("members", [None]):
                uri = f"/vsizip/{path.resolve()}/{member}" if member else path
                rasters.append(stack.enter_context(rasterio.open(uri)))
            inputs.append(digest)
        if not rasters:
            raise ValueError("At least one measured raster is required")
        collection = extract(
            rasters,
            manifest["source_crs"],
            manifest["transects"],
            spacing_m=manifest["spacing_m"],
            error_bound_m=manifest["error_bound_m"],
            half_window=manifest["half_window"],
            river_water=manifest.get("river_water"),
            max_section_gap_m=manifest.get("max_section_gap_m"),
        )
    result = {
        "schema_version": "measured-profile-relief/v1",
        "source": manifest["source"],
        "source_sha256": inputs,
        "source_crs": manifest["source_crs"],
        "vertical_reference": manifest.get("vertical_reference"),
        "manifest_sha256": hashlib.sha256(
            json.dumps(manifest, sort_keys=True, allow_nan=False).encode()
        ).hexdigest(),
        "spacing_m": manifest["spacing_m"],
        "error_bound_m": manifest["error_bound_m"],
        "half_window": manifest["half_window"],
        "max_section_gap_m": manifest.get("max_section_gap_m"),
        "not_for_navigation": True,
        "feature_collection": collection,
    }
    content = json.dumps(result, allow_nan=False) + "\n"
    with NamedTemporaryFile(
        dir=args.output.parent, mode="w", encoding="utf-8", delete=False
    ) as temporary:
        temporary_path = Path(temporary.name)
        try:
            temporary.write(content)
            temporary.close()
            temporary_path.replace(args.output)
        finally:
            temporary_path.unlink(missing_ok=True)


if __name__ == "__main__":
    main()

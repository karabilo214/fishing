"""On-demand depth grid worker (docs/BATHYMETRY.md, "Расчёт по запросу"; ADR-0062).

A long-running process (container `depth-worker`) that computes the fused nearshore depth
grid of a public tile or a whole waterbody from the shared depth queues:

1. claim the next queued request (`FOR UPDATE SKIP LOCKED`, highest priority, oldest first;
   jobs running for over an hour without an active lease can be reclaimed);
2. read the waterbody's outline, measured depth zones and published (not quarantined)
   depth observations, and model rasters (GLOBathy) from the database;
3. build the grid in-process with `tools.geodata.depth_grid` (on-demand imagery profile),
   build id `fused-nearshore-v1-<waterbody id without dashes>`;
4. store the NDJSON in `result` with status `computed` (the Laravel scheduler imports it),
   `unavailable` when nothing usable came out, or `failed` with a short error and a retry
   time (1 hour; 7 days from the third attempt).

Environment: DB_HOST, DB_PORT, DB_DATABASE, DB_USERNAME, DB_PASSWORD (as in Laravel's .env),
DEPTH_WORKER_MODEL (calibration model JSON), DEPTH_WORKER_CONCURRENCY (1 or 2, default 1),
DEPTH_WORKER_PROFILE ("on-demand" by default, or "full"), DEPTH_WORKER_POLL_SECONDS (5),
DEPTH_DAILY_SERVER_LIMIT (500 starts per UTC day, including retry attempts).
EARTHDATA_TOKEN is optional: on-demand ICESat-2 retrieval is not enabled in this version
(it yields no depths over European lakes so far), so the grid is built without it.

Logs carry waterbody ids, statuses and timings only, never coordinates. SIGTERM stops
claiming and lets active jobs finish within the shutdown window while holding their leases.

    python -m tools.geodata.depth_grid_worker
"""

from __future__ import annotations

import hashlib
import json
import logging
import os
import re
import signal
import tempfile
import threading
import time
import uuid
from dataclasses import dataclass
from pathlib import Path

from tools.geodata import depth_grid as dg
from tools.geodata import sdb

LOG = logging.getLogger("depth-worker")
MAX_CONCURRENCY = 2
ERROR_LIMIT = 500
# Model raster datasets by the prior name used in calibration.
PRIOR_NAMES = {"globathy-v1": "globathy"}

SQL_RECLAIM = (
    "UPDATE depth_grid_requests SET status = 'queued', started_at = NULL "
    "WHERE status = 'running' AND started_at < now() - interval '1 hour'"
)
SQL_CLAIM = (
    "UPDATE depth_grid_requests SET status = 'running', started_at = now(), "
    "attempts = attempts + 1 "
    "WHERE waterbody_id = (SELECT waterbody_id FROM depth_grid_requests "
    "WHERE status = 'queued' AND (next_attempt_at IS NULL OR next_attempt_at <= now()) "
    "ORDER BY priority DESC, requested_at FOR UPDATE SKIP LOCKED LIMIT 1) "
    "RETURNING waterbody_id::text, attempts"
)
SQL_COMPUTED = (
    "UPDATE depth_grid_requests SET status = 'computed', result = %s, result_sha256 = %s, "
    "finished_at = now(), error = NULL, next_attempt_at = NULL "
    "WHERE waterbody_id = %s AND status = 'running'"
)
SQL_UNAVAILABLE = (
    "UPDATE depth_grid_requests SET status = 'unavailable', result = NULL, "
    "result_sha256 = NULL, finished_at = now(), error = %s, next_attempt_at = NULL "
    "WHERE waterbody_id = %s AND status = 'running'"
)
SQL_FAILED = (
    "UPDATE depth_grid_requests SET status = 'failed', result = NULL, result_sha256 = NULL, "
    "finished_at = now(), error = %s, next_attempt_at = now() + %s::interval "
    "WHERE waterbody_id = %s AND status = 'running'"
)
SQL_REQUEUE = (
    "UPDATE depth_grid_requests SET status = 'queued', started_at = NULL, "
    "attempts = GREATEST(attempts - 1, 0) WHERE waterbody_id = %s AND status = 'running'"
)
SQL_TILE_RECLAIM = SQL_RECLAIM.replace("depth_grid_requests", "depth_tile_requests")
SQL_TILE_CLAIM = """
    UPDATE depth_tile_requests AS requests
    SET status = 'running', started_at = now(), attempts = requests.attempts + 1
    FROM (
        SELECT waterbody_id, tile_key FROM depth_tile_requests
        WHERE status = 'queued' AND (next_attempt_at IS NULL OR next_attempt_at <= now())
        ORDER BY requested_at, waterbody_id, tile_key FOR UPDATE SKIP LOCKED LIMIT 1
    ) AS job
    WHERE requests.waterbody_id = job.waterbody_id AND requests.tile_key = job.tile_key
    RETURNING requests.waterbody_id::text, requests.attempts, requests.tile_key,
        ST_XMin(requests.bounds), ST_YMin(requests.bounds),
        ST_XMax(requests.bounds), ST_YMax(requests.bounds), requests.started_at
"""
_TILE_LEASE = "WHERE waterbody_id = %s AND tile_key = %s AND started_at = %s AND status = 'running'"


def _tile_write(sql):
    return sql.replace("depth_grid_requests", "depth_tile_requests").replace(
        "WHERE waterbody_id = %s AND status = 'running'", _TILE_LEASE
    )


SQL_TILE_COMPUTED = _tile_write(SQL_COMPUTED)
SQL_TILE_UNAVAILABLE = _tile_write(SQL_UNAVAILABLE)
SQL_TILE_FAILED = _tile_write(SQL_FAILED)
SQL_TILE_REQUEUE = _tile_write(SQL_REQUEUE)

# PostgreSQL session locks are shared across worker processes and are released on disconnect.
SQL_SLOT = "SELECT pg_try_advisory_lock(hashtext('fishtactix-depth-worker'), %s)"
SQL_UNLOCK = "SELECT pg_advisory_unlock(hashtext('fishtactix-depth-worker'), %s)"
SQL_START_LOCK = "SELECT pg_advisory_xact_lock(hashtext('fishtactix-depth-daily-starts'))"
SQL_START_COUNT = """
    SELECT started FROM depth_daily_starts WHERE day = (now() AT TIME ZONE 'UTC')::date
"""
SQL_START = """
    INSERT INTO depth_daily_starts (day, started) VALUES ((now() AT TIME ZONE 'UTC')::date, 1)
    ON CONFLICT (day) DO UPDATE SET started = depth_daily_starts.started + 1
"""
SQL_JOB_LOCK = "SELECT pg_advisory_lock(hashtextextended(%s, 917))"
SQL_JOB_UNLOCK = "SELECT pg_advisory_unlock(hashtextextended(%s, 917))"
# A healthy long-running job retains its lease even after the abandonment threshold.
SQL_GUARDED_RECLAIM = SQL_RECLAIM + (
    " AND pg_try_advisory_xact_lock(hashtextextended(waterbody_id::text || '/', 917))"
)
SQL_GUARDED_TILE_RECLAIM = SQL_TILE_RECLAIM + (
    " AND pg_try_advisory_xact_lock(hashtextextended(waterbody_id::text || '/' || tile_key, 917))"
)
SQL_CIRCUIT = """
    SELECT open_until > now() FROM depth_provider_circuit WHERE provider = 'sentinel'
        AND open_until IS NOT NULL
"""
SQL_CIRCUIT_FAIL = """
    INSERT INTO depth_provider_circuit AS s (provider, failures, first_failure_at)
    VALUES ('sentinel', 1, now())
    ON CONFLICT (provider) DO UPDATE SET
        failures = CASE
            WHEN s.open_until IS NOT NULL THEN 5
            WHEN s.first_failure_at < now() - interval '1 hour' THEN 1
            ELSE s.failures + 1 END,
        first_failure_at = CASE
            WHEN s.open_until IS NOT NULL OR s.first_failure_at < now() - interval '1 hour'
            THEN now() ELSE s.first_failure_at END,
        open_until = CASE WHEN s.open_until IS NOT NULL OR
            (s.first_failure_at >= now() - interval '1 hour' AND s.failures >= 4)
            THEN now() + interval '1 hour' END
"""
SQL_CIRCUIT_OK = """
    DELETE FROM depth_provider_circuit WHERE provider = 'sentinel'
        AND (open_until IS NULL OR open_until <= now())
"""


class SatelliteUnavailable(RuntimeError):
    """A failed satellite metadata or image request, safe to count across jobs."""


def satellite_call(call, *args):
    try:
        return call(*args)
    except Exception:
        raise SatelliteUnavailable("Sentinel provider unavailable") from None


SQL_WATERBODY = (
    "SELECT id::text, source, source_id, kind, ST_AsGeoJSON(geom, 7) FROM waterbodies WHERE id = %s"
)
SQL_ZONES = (
    "SELECT d.id, d.provider, d.licence, d.attribution, z.depth_min_m, z.depth_max_m, "
    "ST_AsGeoJSON(z.geom, 7) "
    "FROM waterbody_depth_zones z JOIN bathymetry_datasets d ON d.id = z.dataset_id "
    "WHERE z.waterbody_id = %s ORDER BY d.id, z.id"
)
# Published observations only (quarantined ones have no depth); lines are sampled every
# 10 m along their length so they act as depth points.
SQL_OBSERVATIONS = (
    "SELECT d.id, d.provider, d.licence, d.attribution, o.depth_m, ST_X(p.geom), ST_Y(p.geom) "
    "FROM bathymetry_observations o JOIN bathymetry_datasets d ON d.id = o.dataset_id "
    "CROSS JOIN LATERAL ST_DumpPoints(ST_Segmentize(o.geom::geography, 10)::geometry) p "
    "WHERE o.waterbody_id = %s AND o.review_status = 'published' AND o.depth_m IS NOT NULL "
    "ORDER BY d.id, o.source_id, p.path"
)
# Values and georeference, not ST_AsGDALRaster: PostGIS GDAL drivers are off by default and
# enabling them per session needs a superuser.
SQL_RASTERS = (
    "SELECT dataset_id, attribution, ST_UpperLeftX(u), ST_UpperLeftY(u), ST_ScaleX(u), "
    "ST_ScaleY(u), ST_SkewX(u), ST_SkewY(u), ST_SRID(u), ST_BandNoDataValue(u, 1), "
    "(ST_DumpValues(u, 1)) FROM ("
    "SELECT r.dataset_id, d.attribution, ST_Union(r.rast) AS u "
    "FROM waterbody_bathymetry_rasters r JOIN bathymetry_datasets d ON d.id = r.dataset_id "
    "WHERE r.waterbody_id = %s GROUP BY r.dataset_id, d.attribution) t ORDER BY dataset_id"
)


def build_id(waterbody_id, tile_key=None):
    """Build id of an on-demand grid: fused-nearshore-v1-<32 hex>."""
    if tile_key is not None:
        digest = hashlib.sha256(f"{waterbody_id}/{tile_key}".encode()).hexdigest()
        return f"{dg.DATASET_ID}-tile-{digest[:32]}"
    return f"{dg.DATASET_ID}-{uuid.UUID(str(waterbody_id)).hex}"


def retry_interval(attempts):
    """Retry delay of a failed request after `attempts` attempts (the claim counts one)."""
    return "7 days" if attempts >= 3 else "1 hour"


_NUMBER = re.compile(r"-?\d+\.\d+")
_PATH = re.compile(r"(/[\w.@-]+){2,}")


def short_error(error):
    """A short error text without coordinates or file paths (stored and logged)."""
    text = f"{type(error).__name__}: {error}"
    text = _PATH.sub("<path>", _NUMBER.sub("<n>", text))
    return " ".join(text.split())[:ERROR_LIMIT]


def prior_name(dataset_id):
    return PRIOR_NAMES.get(dataset_id) or re.sub(r"[^a-z0-9_-]", "_", dataset_id.lower())


# --- inputs from the database -----------------------------------------------------------------


@dataclass
class Inputs:
    feature: dict
    measured_paths: list
    model_priors: dict
    prior_credits: dict
    input_sha256: str


def load_inputs(conn, waterbody_id, work_dir, scope=None):
    """Waterbody feature and fusion inputs written as files under `work_dir` (the formats of
    `depth_grid.export`), or None when the waterbody no longer exists."""
    row = conn.execute(SQL_WATERBODY, (waterbody_id,)).fetchone()
    if row is None:
        return None
    wb_id, source, source_id, kind, geometry = row
    feature = {
        "id": wb_id,
        "source": source,
        "source_id": str(source_id),
        "kind": kind,
        "geometry": json.loads(geometry),
    }
    datasets = {}
    envelope = "ST_MakeEnvelope(%s, %s, %s, %s, 4326)"
    zone_sql, observation_sql, raster_sql = SQL_ZONES, SQL_OBSERVATIONS, SQL_RASTERS
    local_args = (waterbody_id,)
    raster_args = local_args
    if scope is not None:
        # Filter source records before dumping rasters or sampling survey lines.
        zone_sql = zone_sql.replace(
            "WHERE z.waterbody_id = %s",
            f"WHERE z.waterbody_id = %s AND ST_Intersects(z.geom, {envelope})",
        )
        observation_sql = observation_sql.replace(
            "ST_Segmentize(o.geom::geography, 10)",
            f"ST_Segmentize(ST_Intersection(o.geom, {envelope})::geography, 10)",
        ).replace(
            "WHERE o.waterbody_id = %s",
            f"WHERE o.waterbody_id = %s AND ST_Intersects(o.geom, {envelope})",
        )
        raster_sql = raster_sql.replace(
            "ST_Union(r.rast)", f"ST_Union(ST_Clip(r.rast, {envelope}, true))"
        ).replace(
            "WHERE r.waterbody_id = %s",
            f"WHERE r.waterbody_id = %s AND ST_Intersects(ST_ConvexHull(r.rast), {envelope})",
        )
        local_args = (waterbody_id, *scope)
        raster_args = (*scope, *local_args)

    def dataset_file(dataset_id, provider, licence, attribution):
        if dataset_id not in datasets:
            header = {
                "lake_id": wb_id,
                "name": None,
                "country": None,
                "source": provider,
                "licence": licence,
                "attribution": attribution,
                "survey_date": None,
                "vertical_reference": None,
                "geometry": feature["geometry"],
            }
            datasets[dataset_id] = [json.dumps(header, sort_keys=True)]
        return datasets[dataset_id]

    for dataset_id, provider, licence, attribution, low, high, zone in conn.execute(
        zone_sql, local_args
    ).fetchall():
        dataset_file(dataset_id, provider, licence, attribution).append(
            json.dumps(
                {
                    "type": "zone",
                    "geometry": json.loads(zone),
                    "depth_min_m": float(low),
                    "depth_max_m": float(high),
                },
                sort_keys=True,
            )
        )
    for dataset_id, provider, licence, attribution, depth, lon, lat in conn.execute(
        observation_sql, (*scope, *local_args) if scope is not None else local_args
    ).fetchall():
        dataset_file(dataset_id, provider, licence, attribution).append(
            json.dumps(
                {"type": "point", "lon": float(lon), "lat": float(lat), "depth_m": float(depth)},
                sort_keys=True,
            )
        )
    work_dir = Path(work_dir)
    digests = {"waterbody": dg.canonical_sha256(feature), "measured": {}, "priors": {}}
    measured_paths = []
    for dataset_id, lines in sorted(datasets.items()):
        path = work_dir / f"measured-{prior_name(dataset_id)}.ndjson"
        text = "\n".join(lines) + "\n"
        path.write_text(text)
        measured_paths.append(path)
        digests["measured"][dataset_id] = hashlib.sha256(text.encode()).hexdigest()
    model_priors, prior_credits = {}, {}
    for dataset_id, attribution, *georef, srid, nodata, values in conn.execute(
        raster_sql, raster_args
    ).fetchall():
        if not values:
            continue
        name = prior_name(dataset_id)
        path = work_dir / f"prior-{name}.tif"
        write_prior_raster(path, georef, srid, nodata, values)
        data = path.read_bytes()
        model_priors[name] = path
        prior_credits[name] = attribution
        digests["priors"][dataset_id] = hashlib.sha256(data).hexdigest()
    return Inputs(
        feature, measured_paths, model_priors, prior_credits, dg.canonical_sha256(digests)
    )


def write_prior_raster(path, georef, srid, nodata, values):
    """Writes a model raster read with ST_DumpValues as a float32 GeoTIFF (deterministic bytes)."""
    import numpy as np
    import rasterio
    from affine import Affine

    ulx, uly, scale_x, scale_y, skew_x, skew_y = (float(v) for v in georef)
    array = np.array(
        [[np.nan if v is None else float(v) for v in row] for row in values], dtype="float32"
    )
    if nodata is not None:
        array[array == np.float32(nodata)] = np.nan
    with (
        rasterio.Env(**sdb.GDAL_ENV),
        rasterio.open(
            path,
            "w",
            driver="GTiff",
            width=array.shape[1],
            height=array.shape[0],
            count=1,
            dtype="float32",
            crs=f"EPSG:{int(srid)}",
            transform=Affine(scale_x, skew_x, ulx, skew_y, scale_y, uly),
            nodata=np.nan,
        ) as out,
    ):
        out.write(array, 1)


# --- one job ------------------------------------------------------------------------------------------


@dataclass
class Settings:
    model_file: dict
    model_sha256: str
    params: sdb.Params
    options: dg.ExportOptions


def load_settings(model_path, profile="on-demand"):
    model_path = Path(model_path)
    model_file = json.loads(model_path.read_text())
    if model_file.get("format") != dg.MODEL_FORMAT:
        raise SystemExit(f"{model_path.name}: not a {dg.MODEL_FORMAT} file")
    params = dg.apply_profile(sdb.Params.from_dict(model_file["parameters"]), profile)
    return Settings(model_file, dg.sha256_file(model_path), params, dg.ExportOptions())


def compute(
    conn,
    waterbody_id,
    settings,
    search_factory=None,
    reader_factory=None,
    built_at=None,
    *,
    tile_key=None,
    scope=None,
):
    """("computed", NDJSON text, sha256) or ("unavailable", reason, None) for one waterbody."""
    search_factory = search_factory or sdb._stac_search
    reader_factory = reader_factory or sdb._stac_reader
    with tempfile.TemporaryDirectory(prefix="depth-worker-") as work_dir:
        inputs = load_inputs(conn, waterbody_id, work_dir, scope)
        if inputs is None:
            return "unavailable", "waterbody_not_found", None
        text, meta = dg.build_waterbody_ndjson(
            inputs.feature,
            settings.model_file,
            settings.model_sha256,
            settings.params,
            settings.options,
            {
                "icesat2": [],
                "measured": inputs.measured_paths,
                "priors": inputs.model_priors,
            },
            search_factory(settings.params),
            reader_factory,
            built_at or dg._now(),
            build_id(waterbody_id, tile_key),
            inputs.input_sha256,
            inputs.prior_credits,
            scope=scope,
        )
    if text is None:
        return "unavailable", meta.get("status") or "no_depth_cells", None
    return "computed", text, hashlib.sha256(text.encode()).hexdigest()


# --- worker loop --------------------------------------------------------------------------------------


class Worker:
    """Claims and processes requests on `concurrency` threads, one connection each."""

    def __init__(
        self,
        connect,
        job,
        concurrency=1,
        poll_seconds=5.0,
        reclaim_seconds=60.0,
        retry_seconds=30.0,
        scoped=False,
        daily_limit=500,
    ):
        self.connect = connect
        self.job = job  # (conn, waterbody_id) -> compute() result
        self.concurrency = max(1, min(int(concurrency), MAX_CONCURRENCY))
        self.poll_seconds = poll_seconds
        self.reclaim_seconds = reclaim_seconds
        self.retry_seconds = retry_seconds
        self.scoped = scoped
        self.daily_limit = max(0, int(daily_limit))
        self.stop = threading.Event()
        self._lock = threading.Lock()
        self._last_reclaim = 0.0

    def reclaim(self, conn):
        with self._lock:
            if time.monotonic() - self._last_reclaim < self.reclaim_seconds:
                return
            self._last_reclaim = time.monotonic()
        count = conn.execute(SQL_GUARDED_RECLAIM).rowcount
        if self.scoped:
            count += conn.execute(SQL_GUARDED_TILE_RECLAIM).rowcount
        if count:
            LOG.warning("returned %s abandoned requests to the queue", count)

    def claim(self, conn):
        if self.scoped:
            row = conn.execute(SQL_TILE_CLAIM).fetchone()
            if row is not None:
                return row[0], int(row[1]), row[2], tuple(row[3:7]), row[7]
        row = conn.execute(SQL_CLAIM).fetchone()
        return None if row is None else (row[0], int(row[1]))

    def process(self, conn, waterbody_id, attempts, tile_key=None, scope=None, lease=None):
        started = time.monotonic()
        identity = (waterbody_id,) if tile_key is None else (waterbody_id, tile_key, lease)
        try:
            if tile_key is None:
                status, payload, digest = self.job(conn, waterbody_id)
            else:
                status, payload, digest = self.job(conn, waterbody_id, tile_key, scope)
        except Exception as error:  # any failure becomes a retry with a short reason
            if self.stop.is_set():
                conn.execute(SQL_REQUEUE if tile_key is None else SQL_TILE_REQUEUE, identity)
                return
            if isinstance(error, SatelliteUnavailable):
                conn.execute(SQL_CIRCUIT_FAIL)
            message = short_error(error)
            conn.execute(
                SQL_FAILED if tile_key is None else SQL_TILE_FAILED,
                (message, retry_interval(attempts), *identity),
            )
            LOG.error("failed %s (attempt %s): %s", waterbody_id, attempts, message)
            return
        else:
            if status == "computed" or payload != "waterbody_not_found":
                conn.execute(SQL_CIRCUIT_OK)
            seconds = round(time.monotonic() - started, 1)
            if status == "computed":
                conn.execute(
                    SQL_COMPUTED if tile_key is None else SQL_TILE_COMPUTED,
                    (payload, digest, *identity),
                )
                LOG.info("computed %s in %ss", waterbody_id, seconds)
            else:
                conn.execute(
                    SQL_UNAVAILABLE if tile_key is None else SQL_TILE_UNAVAILABLE,
                    (str(payload)[:ERROR_LIMIT], *identity),
                )
                LOG.info("unavailable %s (%s) in %ss", waterbody_id, payload, seconds)

    def work_once(self, conn):
        for slot in range(1, MAX_CONCURRENCY + 1):
            if not conn.execute(SQL_SLOT, (slot,)).fetchone()[0]:
                continue
            try:
                circuit = conn.execute(SQL_CIRCUIT).fetchone()
                if circuit is None:
                    return self._claim_and_process(conn)
                if circuit[0] or not conn.execute(SQL_SLOT, (0,)).fetchone()[0]:
                    return False
                try:
                    current = conn.execute(SQL_CIRCUIT).fetchone()
                    return (
                        False
                        if current is not None and current[0]
                        else self._claim_and_process(conn)
                    )
                finally:
                    conn.execute(SQL_UNLOCK, (0,))
            finally:
                conn.execute(SQL_UNLOCK, (slot,))
        return False

    def _claim_and_process(self, conn):
        key = None
        try:
            with conn.transaction():
                conn.execute(SQL_START_LOCK)
                row = conn.execute(SQL_START_COUNT).fetchone()
                if (0 if row is None else row[0]) >= self.daily_limit:
                    return False
                job = self.claim(conn)
                if job is None:
                    return False
                key = f"{job[0]}/{job[2] if len(job) > 2 else ''}"
                conn.execute(SQL_JOB_LOCK, (key,))
                conn.execute(SQL_START)
            LOG.info("claimed %s (attempt %s)", job[0], job[1])
            self.process(conn, *job)
            return True
        finally:
            if key is not None:
                conn.execute(SQL_JOB_UNLOCK, (key,))

    def loop(self):
        """Claim and process until stopped; a lost database connection is re-opened after
        `retry_seconds` (the claimed request, if any, is reclaimed after an hour)."""
        while not self.stop.is_set():
            conn = None
            try:
                conn = self.connect()
                while not self.stop.is_set():
                    self.reclaim(conn)
                    if not self.work_once(conn):
                        self.stop.wait(self.poll_seconds)
            except Exception as error:  # database down or connection lost: retry later
                LOG.error("database error: %s; retrying", short_error(error))
                self.stop.wait(self.retry_seconds)
            finally:
                if conn is not None:
                    try:
                        conn.close()
                    except Exception:  # noqa: S110 - closing a broken connection
                        pass

    def request_stop(self, *_):
        """Stop claiming while live jobs retain their leases."""
        self.stop.set()

    def run(self):
        threads = [
            threading.Thread(target=self.loop, name=f"depth-worker-{i}", daemon=True)
            for i in range(self.concurrency)
        ]
        for thread in threads:
            thread.start()
        while not self.stop.is_set() and any(t.is_alive() for t in threads):
            self.stop.wait(1.0)
        deadline = time.monotonic() + 55
        for thread in threads:
            thread.join(timeout=max(0, deadline - time.monotonic()))


def connect_from_env(env=None):
    env = os.environ if env is None else env

    def connect():
        import psycopg

        return psycopg.connect(
            host=env.get("DB_HOST", "localhost"),
            port=int(env.get("DB_PORT", "5432")),
            dbname=env["DB_DATABASE"],
            user=env["DB_USERNAME"],
            password=env.get("DB_PASSWORD", ""),
            autocommit=True,
            application_name="depth-worker",
        )

    return connect


def main():
    logging.basicConfig(
        level=logging.INFO, format="%(asctime)s %(levelname)s %(threadName)s %(message)s"
    )
    # rasterio logs every remote file open at INFO ("boto3 not available ..."): noise only.
    logging.getLogger("rasterio").setLevel(logging.WARNING)
    settings = load_settings(
        os.environ["DEPTH_WORKER_MODEL"], os.environ.get("DEPTH_WORKER_PROFILE", "on-demand")
    )
    if os.environ.get("EARTHDATA_TOKEN"):
        LOG.info("EARTHDATA_TOKEN set; on-demand ICESat-2 retrieval is not enabled yet")
    import rasterio

    def search_factory(params):
        search = satellite_call(sdb._stac_search, params)
        return lambda bounds: satellite_call(search, bounds)

    def reader_factory(crs, transform, shape):
        reader = sdb._stac_reader(crs, transform, shape)
        return lambda scene: satellite_call(reader, scene)

    def job(conn, waterbody_id, tile_key=None, scope=None):
        with rasterio.Env(**sdb.GDAL_ENV):
            return compute(
                conn,
                waterbody_id,
                settings,
                search_factory,
                reader_factory,
                tile_key=tile_key,
                scope=scope,
            )

    worker = Worker(
        connect_from_env(),
        job,
        concurrency=int(os.environ.get("DEPTH_WORKER_CONCURRENCY", "1")),
        poll_seconds=float(os.environ.get("DEPTH_WORKER_POLL_SECONDS", "5")),
        scoped=True,
        daily_limit=int(os.environ.get("DEPTH_DAILY_SERVER_LIMIT", "500")),
    )
    signal.signal(signal.SIGTERM, worker.request_stop)
    signal.signal(signal.SIGINT, worker.request_stop)
    LOG.info(
        "depth worker started: concurrency %s, profile %s, model %s",
        worker.concurrency,
        os.environ.get("DEPTH_WORKER_PROFILE", "on-demand"),
        settings.model_sha256[:12],
    )
    worker.run()
    LOG.info("depth worker stopped")


if __name__ == "__main__":
    main()

"""On-demand depth grid worker: queue SQL, inputs from the database, results, shutdown."""

import json
import signal
import tempfile
import threading
import unittest
from contextlib import nullcontext
from pathlib import Path
from unittest import mock

import numpy as np
import rasterio
from rasterio.warp import transform_bounds, transform_geom
from shapely.geometry import box, mapping
from tools.geodata import depth_grid as dg
from tools.geodata import depth_grid_worker as worker
from tools.geodata import sdb
from tools.geodata.tests import test_depth_grid as grid_tests
from tools.geodata.tests import test_sdb as helpers

WATERBODY = "d6b005d1-283d-5860-8e7f-b7ac3c8d9dfa"


class FakeCursor:
    def __init__(self, rows=(), rowcount=0):
        self.rows = list(rows)
        self.rowcount = rowcount

    def fetchone(self):
        return self.rows[0] if self.rows else None

    def fetchall(self):
        return self.rows


class FakeConn:
    """Records statements; answers SELECTs from `answers` keyed by an SQL fragment."""

    def __init__(self, answers=None):
        self.answers = answers or {}
        self.calls = []
        self.closed = False

    def execute(self, sql, params=None):
        self.calls.append((sql, params))
        for fragment, rows in self.answers.items():
            if fragment in sql:
                rows = rows() if callable(rows) else rows
                return FakeCursor(rows, rowcount=len(rows))
        if sql == worker.SQL_SLOT:
            return FakeCursor([(True,)])
        return FakeCursor()

    def transaction(self):
        return nullcontext()

    def close(self):
        self.closed = True

    def statements(self, fragment):
        return [(sql, params) for sql, params in self.calls if fragment in sql]


class WorkloadGuardTest(unittest.TestCase):
    def test_daily_limit_does_not_claim_any_job(self):
        conn = FakeConn({worker.SQL_SLOT: [(True,)], worker.SQL_START_COUNT: [(500,)]})
        runner = worker.Worker(lambda: conn, mock.Mock())
        self.assertFalse(runner.work_once(conn))
        self.assertFalse(conn.statements(worker.SQL_CLAIM))
        self.assertFalse(conn.statements(worker.SQL_START))
        self.assertEqual(conn.statements(worker.SQL_UNLOCK), [(worker.SQL_UNLOCK, (1,))])

    def test_unavailable_slots_and_open_circuit_do_not_claim_any_job(self):
        for slot_available, circuit in [(False, []), (True, [(True,)])]:
            with self.subTest(slot_available=slot_available):
                conn = FakeConn({worker.SQL_SLOT: [(slot_available,)], worker.SQL_CIRCUIT: circuit})
                runner = worker.Worker(lambda conn=conn: conn, mock.Mock())
                self.assertFalse(runner.work_once(conn))
                self.assertFalse(conn.statements(worker.SQL_CLAIM))

    def test_half_open_probe_counts_one_start_and_records_provider_outage(self):
        conn = FakeConn(
            {
                worker.SQL_SLOT: [(True,)],
                worker.SQL_CIRCUIT: [(False,)],
                worker.SQL_CLAIM: [(WATERBODY, 1)],
            }
        )
        job = mock.Mock(side_effect=worker.SatelliteUnavailable("Sentinel provider unavailable"))
        runner = worker.Worker(lambda: conn, job)
        self.assertTrue(runner.work_once(conn))
        job.assert_called_once_with(conn, WATERBODY)
        self.assertEqual(len(conn.statements(worker.SQL_START)), 1)
        self.assertEqual(len(conn.statements(worker.SQL_CIRCUIT_FAIL)), 1)
        self.assertEqual(
            conn.statements(worker.SQL_UNLOCK),
            [
                (worker.SQL_UNLOCK, (0,)),
                (worker.SQL_UNLOCK, (1,)),
            ],
        )


class SqlTest(unittest.TestCase):
    def test_claim_takes_the_oldest_highest_priority_queued_request(self):
        sql = worker.SQL_CLAIM
        self.assertIn("FOR UPDATE SKIP LOCKED LIMIT 1", sql)
        self.assertIn("ORDER BY priority DESC, requested_at", sql)
        self.assertIn("next_attempt_at IS NULL OR next_attempt_at <= now()", sql)
        self.assertIn("attempts = attempts + 1", sql)
        self.assertIn("RETURNING waterbody_id::text, attempts", sql)
        self.assertIn(
            "status = 'running' AND started_at < now() - interval '1 hour'", worker.SQL_RECLAIM
        )
        for sql in (worker.SQL_COMPUTED, worker.SQL_UNAVAILABLE, worker.SQL_FAILED):
            self.assertTrue(sql.rstrip().endswith("AND status = 'running'"))

    def test_backoff_build_id_and_error_text(self):
        self.assertEqual(
            [worker.retry_interval(n) for n in (1, 2, 3, 7)],
            ["1 hour", "1 hour", "7 days", "7 days"],
        )
        self.assertEqual(
            worker.build_id(WATERBODY), "fused-nearshore-v1-d6b005d1283d58608e7fb7ac3c8d9dfa"
        )
        self.assertRegex(worker.build_id(WATERBODY), r"^fused-nearshore-v1(-[a-z0-9.-]{1,40})?$")
        message = worker.short_error(
            ValueError("bad pixel at 22.189892, 61.096718 in /tmp/a/b.tif")
        )
        self.assertEqual(message, "ValueError: bad pixel at <n>, <n> in <path>")
        self.assertLessEqual(len(worker.short_error(RuntimeError("x" * 2000))), 500)
        self.assertEqual(worker.prior_name("globathy-v1"), "globathy")
        self.assertEqual(worker.prior_name("3D-Lakes v1"), "3d-lakes_v1")


class LoopTest(unittest.TestCase):
    def make(self, job, answers=None, **kwargs):
        conns = []

        def connect():
            conn = FakeConn(answers if answers is not None else {})
            conns.append(conn)
            return conn

        return worker.Worker(connect, job, poll_seconds=0.01, **kwargs), conns

    def test_results_are_written_by_status(self):
        w, _ = self.make(None)
        conn = FakeConn()
        w.job = lambda c, wid: ("computed", '{"dataset": {}}\n', "ab" * 32)
        w.process(conn, WATERBODY, 1)
        w.job = lambda c, wid: ("unavailable", "no_scenes", None)
        w.process(conn, WATERBODY, 1)
        self.assertEqual(
            conn.statements(worker.SQL_COMPUTED),
            [(worker.SQL_COMPUTED, ('{"dataset": {}}\n', "ab" * 32, WATERBODY))],
        )
        self.assertEqual(
            conn.statements(worker.SQL_UNAVAILABLE),
            [(worker.SQL_UNAVAILABLE, ("no_scenes", WATERBODY))],
        )

    def test_scoped_claim_and_completion_use_the_same_public_cell_and_lease(self):
        key = "15100.9888"
        bounds = (23.993, 61.0, 24.014, 61.01)
        claimed = (WATERBODY, 2, key, *bounds, "lease")
        conn = FakeConn({"RETURNING requests.waterbody_id": [claimed]})
        job = mock.Mock(return_value=("computed", "data", "sha"))
        w, _ = self.make(job, scoped=True)
        picked = w.claim(conn)
        self.assertIsNotNone(picked)
        w.process(conn, *picked)
        job.assert_called_once_with(conn, WATERBODY, key, bounds)
        self.assertEqual(
            conn.calls[-1], (worker.SQL_TILE_COMPUTED, ("data", "sha", WATERBODY, key, "lease"))
        )
        self.assertIn("started_at = %s", worker.SQL_TILE_COMPUTED)

    def test_failures_back_off_and_hide_coordinates(self):
        def boom(conn, wid):
            raise RuntimeError("tile 22.1898 61.0967 failed")

        w, _ = self.make(boom)
        conn = FakeConn()
        w.process(conn, WATERBODY, 1)
        w.process(conn, WATERBODY, 3)
        self.assertEqual(
            conn.calls[0],
            (worker.SQL_FAILED, ("RuntimeError: tile <n> <n> failed", "1 hour", WATERBODY)),
        )
        self.assertEqual(conn.calls[1][1][1], "7 days")

    def test_loop_reclaims_claims_processes_and_stops(self):
        claimed = [[(WATERBODY, 1)], []]
        done = threading.Event()

        def job(conn, wid):
            done.set()
            return "unavailable", "no_scenes", None

        w, conns = self.make(
            job, answers={"RETURNING waterbody_id": lambda: claimed.pop(0) if claimed else []}
        )
        thread = threading.Thread(target=w.loop)
        thread.start()
        self.assertTrue(done.wait(5))
        w.request_stop()
        thread.join(5)
        self.assertFalse(thread.is_alive())
        conn = conns[0]
        self.assertTrue(conn.closed)
        self.assertEqual(conn.calls[0][0], worker.SQL_GUARDED_RECLAIM)
        self.assertTrue(conn.statements("SET status = 'unavailable'"))

    def test_sigterm_returns_jobs_in_progress_to_the_queue(self):
        started, release = threading.Event(), threading.Event()

        def slow(conn, wid):
            started.set()
            release.wait(5)
            raise RuntimeError("interrupted")

        w, conns = self.make(slow, answers={"RETURNING waterbody_id": [(WATERBODY, 2)]})
        thread = threading.Thread(target=w.loop)
        thread.start()
        self.assertTrue(started.wait(5))
        previous = signal.signal(signal.SIGTERM, w.request_stop)
        try:
            signal.raise_signal(signal.SIGTERM)
        finally:
            signal.signal(signal.SIGTERM, previous)
        release.set()
        thread.join(5)
        self.assertTrue(w.stop.is_set())
        requeue = [c for c in conns if c.statements("attempts = GREATEST(attempts - 1, 0)")]
        self.assertEqual(len(requeue), 1)
        self.assertEqual(
            requeue[0].statements(worker.SQL_REQUEUE), [(worker.SQL_REQUEUE, (WATERBODY,))]
        )
        self.assertFalse(conns[0].statements("SET status = 'failed'"))  # not counted as failure

    def test_database_outage_is_retried_not_fatal(self):
        attempts = []

        def connect():
            attempts.append(1)
            if len(attempts) < 3:
                raise OSError("connection refused")
            w.stop.set()
            return FakeConn()

        w = worker.Worker(connect, None, poll_seconds=0.01, retry_seconds=0.01)
        thread = threading.Thread(target=w.loop)
        thread.start()
        thread.join(5)
        self.assertFalse(thread.is_alive())
        self.assertEqual(len(attempts), 3)

    def test_concurrency_is_one_or_two(self):
        self.assertEqual(worker.Worker(None, None, concurrency=5).concurrency, 2)
        self.assertEqual(worker.Worker(None, None, concurrency=0).concurrency, 1)


def database_answers(include_lake=True):
    lake = transform_geom(helpers.UTM, "EPSG:4326", mapping(helpers.LAKE_UTM))
    zone = transform_geom(
        helpers.UTM, "EPSG:4326", mapping(box(500_000, 6_875_000, 500_150, 6_876_200))
    )
    return {
        "FROM waterbodies WHERE id": [
            (WATERBODY, "hydrolakes-v10", "123", "lake", json.dumps(lake))
        ]
        if include_lake
        else [],
        "FROM waterbody_depth_zones": [
            ("syke-depth-areas", "SYKE", "CC BY 4.0", "Lähde: SYKE", 0.0, 1.5, json.dumps(zone))
        ],
        "FROM bathymetry_observations": [
            ("nve-depth-observations", "NVE", "NLOD 2.0", "NVE", 2.5, 25.0005, 61.9995)
        ],
        "FROM waterbody_bathymetry_rasters": [],
    }


class InputsTest(unittest.TestCase):
    def test_database_rows_become_export_inputs(self):
        conn = FakeConn(database_answers())
        with tempfile.TemporaryDirectory() as tmp:
            inputs = worker.load_inputs(conn, WATERBODY, tmp)
            self.assertEqual(inputs.feature["source_id"], "123")
            self.assertEqual(len(inputs.measured_paths), 2)
            zones = sdb.read_ground_truth(inputs.measured_paths[1])
            self.assertEqual(zones.header["attribution"], "Lähde: SYKE")
            self.assertEqual(zones.zones[0][1:], (0.0, 1.5))
            points = sdb.read_ground_truth(inputs.measured_paths[0])
            self.assertEqual(points.depth.tolist(), [2.5])
            self.assertRegex(inputs.input_sha256, r"^[a-f0-9]{64}$")
        for _sql, params in conn.calls:
            self.assertEqual(params, (WATERBODY,))
        self.assertIn("review_status = 'published'", worker.SQL_OBSERVATIONS)
        self.assertIsNone(worker.load_inputs(FakeConn(database_answers(False)), WATERBODY, "."))

    def test_model_rasters_are_rebuilt_from_dumped_values_without_postgis_gdal(self):
        self.assertNotIn("ST_AsGDALRaster", worker.SQL_RASTERS)
        answers = database_answers()
        georef = (25.0, 62.0, 0.001, -0.001, 0.0, 0.0)
        answers["FROM waterbody_bathymetry_rasters"] = [
            ("globathy-v1", "GLOBathy", *georef, 4326, -9999.0, [[1.5, -9999.0], [None, 4.0]])
        ]
        with tempfile.TemporaryDirectory() as tmp:
            inputs = worker.load_inputs(FakeConn(answers), WATERBODY, tmp)
            path = inputs.model_priors["globathy"]
            with rasterio.open(path) as src:
                band = src.read(1)
                self.assertEqual(src.crs.to_epsg(), 4326)
                self.assertAlmostEqual(src.transform.c, 25.0)
                self.assertAlmostEqual(src.transform.e, -0.001)
            self.assertEqual(band[0, 0], 1.5)
            self.assertEqual(band[1, 1], 4.0)
            self.assertTrue(np.isnan(band[0, 1]) and np.isnan(band[1, 0]))
            self.assertEqual(inputs.prior_credits["globathy"], "GLOBathy")


class ComputeTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        grid_tests.ExportTest.setUpClass.__func__(cls)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def test_one_waterbody_is_computed_with_its_own_build_id(self):
        settings = worker.load_settings(self.model_path, profile="full")
        settings.params = self.params
        conn = FakeConn(database_answers())
        status, text, digest = worker.compute(
            conn,
            WATERBODY,
            settings,
            search_factory=lambda params: helpers.fake_search,
            reader_factory=helpers.fake_reader,
            built_at=grid_tests.BUILT_AT,
        )
        self.assertEqual(status, "computed")
        lines = [json.loads(line) for line in text.splitlines()]
        header = lines[0]["dataset"]
        self.assertEqual(header["id"], worker.build_id(WATERBODY))
        self.assertIn("Lähde: SYKE", header["attribution"])
        self.assertEqual(lines[1]["processing"]["relief_version"], 1)
        self.assertIsInstance(lines[1]["processing"]["relief_features"], list)
        for line in lines[1:]:
            grid_tests.check_tile(self, line)
        import hashlib

        self.assertEqual(digest, hashlib.sha256(text.encode()).hexdigest())
        again = worker.compute(
            FakeConn(database_answers()),
            WATERBODY,
            settings,
            search_factory=lambda params: helpers.fake_search,
            reader_factory=helpers.fake_reader,
            built_at=grid_tests.BUILT_AT,
        )
        self.assertEqual(again[2], digest)  # deterministic

    def test_public_tile_limits_scene_search_and_output_cells(self):
        settings = worker.load_settings(self.model_path, profile="full")
        settings.params = self.params
        scope = transform_bounds(helpers.UTM, "EPSG:4326", 500_030, 6_875_350, 500_110, 6_875_770)
        conn = FakeConn(database_answers())
        seen = []

        def search(bbox):
            seen.append(tuple(bbox))
            return []

        state, text, _ = worker.compute(
            conn,
            WATERBODY,
            settings,
            search_factory=lambda _: search,
            reader_factory=helpers.fake_reader,
            tile_key="15100.9888",
            scope=scope,
        )
        self.assertEqual(state, "computed")
        self.assertEqual(seen, [scope])
        lines = [json.loads(line) for line in text.splitlines()]
        self.assertEqual(lines[0]["dataset"]["id"], worker.build_id(WATERBODY, "15100.9888"))
        import base64

        for line in lines[1:]:
            with rasterio.MemoryFile(base64.b64decode(line["geotiff"])) as mem, mem.open() as tile:
                rows, cols = np.nonzero(tile.read(4))
                self.assertGreaterEqual(tile.bounds.left, scope[0] - tile.transform.a)
                self.assertLessEqual(tile.bounds.right, scope[2] + tile.transform.a)
                self.assertGreaterEqual(tile.bounds.bottom, scope[1] + tile.transform.e)
                self.assertLessEqual(tile.bounds.top, scope[3] - tile.transform.e)
                for row, col in zip(rows, cols, strict=True):
                    lon, lat = tile.xy(row, col)
                    self.assertTrue(scope[0] <= lon < scope[2] and scope[1] <= lat < scope[3])
        self.assertTrue(conn.statements("ST_Union(ST_Clip"))
        self.assertTrue(conn.statements("ST_Intersects(z.geom"))

    def test_measured_grid_is_computed_when_no_scenes_are_available(self):
        settings = worker.load_settings(self.model_path, profile="full")
        status, text, digest = worker.compute(
            FakeConn(database_answers()),
            WATERBODY,
            settings,
            search_factory=lambda params: lambda bbox: [],
            reader_factory=helpers.fake_reader,
        )
        self.assertEqual(status, "computed")
        self.assertIsNotNone(digest)
        lines = [json.loads(line) for line in text.splitlines()]
        self.assertIn("Lähde: SYKE", lines[0]["dataset"]["attribution"])
        self.assertEqual(lines[1]["processing"]["relief_version"], 1)

    def test_no_scenes_or_other_sources_means_unavailable(self):
        settings = worker.load_settings(self.model_path, profile="full")
        data = database_answers()
        data["FROM waterbody_depth_zones"] = []
        data["FROM bathymetry_observations"] = []
        status, reason, digest = worker.compute(
            FakeConn(data),
            WATERBODY,
            settings,
            search_factory=lambda params: lambda bbox: [],
            reader_factory=helpers.fake_reader,
        )
        self.assertEqual((status, reason, digest), ("unavailable", "no_scenes", None))

    def test_profile_and_settings(self):
        params = dg.apply_profile(sdb.Params(), "on-demand")
        self.assertEqual((params.years, params.max_scenes_per_window), ((2024, 2025), 3))
        self.assertTrue(params.strip_tiles_only)
        with self.assertRaises(ValueError):
            dg.apply_profile(sdb.Params(), "fast")
        bad = Path(self.tmp.name) / "bad.json"
        bad.write_text("{}")
        with self.assertRaises(SystemExit):
            worker.load_settings(bad)

    def test_connection_settings_come_from_the_laravel_env_names(self):
        secret = "not-a-real-secret"  # noqa: S105 - test value
        env = {
            "DB_HOST": "db",
            "DB_PORT": "5433",
            "DB_DATABASE": "fish",
            "DB_USERNAME": "u",
            "DB_PASSWORD": secret,
        }
        fake = mock.MagicMock()
        with mock.patch.dict("sys.modules", {"psycopg": fake}):
            worker.connect_from_env(env)()
        fake.connect.assert_called_once_with(
            host="db", port=5433, dbname="fish", user="u", password=secret, autocommit=True,
            application_name="depth-worker",
        )  # fmt: skip


if __name__ == "__main__":
    unittest.main()

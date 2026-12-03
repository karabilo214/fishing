"""Fused depth grid export: per-cell ranges, the fused-nearshore-v1 contract, determinism."""

import base64
import hashlib
import json
import math
import tempfile
import unittest
from datetime import datetime
from pathlib import Path

import numpy as np
from rasterio.io import MemoryFile
from rasterio.transform import from_origin
from rasterio.warp import transform_geom
from shapely.geometry import mapping
from tools.geodata import depth_grid as dg
from tools.geodata import sdb
from tools.geodata.tests import test_sdb as helpers

NAN = math.nan
BUILT_AT = "2026-12-03T00:00:00Z"


def check_tile(case, line):
    """The checks of the backend importer (DepthGridImporter) on one tile line."""
    case.assertEqual(
        set(line),
        {"waterbody", "part", "geotiff", "sha256", "image_dates", "sources", "processing"},
    )
    case.assertIn(line["waterbody"]["source"], ("hydrolakes-v10", "osm-rivers"))
    case.assertRegex(line["waterbody"]["source_id"], r"^[A-Za-z0-9:_.-]{1,64}$")
    case.assertIsInstance(line["part"], int)
    tiff = base64.b64decode(line["geotiff"], validate=True)
    case.assertEqual(hashlib.sha256(tiff).hexdigest(), line["sha256"])
    for date in line["image_dates"]:
        case.assertRegex(date, r"^\d{4}-\d{2}-\d{2}$")
    case.assertIsInstance(line["sources"], dict)
    case.assertIsInstance(line["processing"], dict)
    with MemoryFile(tiff) as memory, memory.open() as src:
        case.assertEqual(src.count, 4)
        case.assertEqual(set(src.dtypes), {"float32"})
        case.assertEqual(src.crs.to_epsg(), 4326)
        case.assertLessEqual(src.width, 256)
        case.assertLessEqual(src.height, 256)
        a, b, _, d, e, _ = tuple(src.transform)[:6]
        case.assertEqual((b, d), (0.0, 0.0))
        case.assertTrue(0 < a <= 0.01 and -0.01 <= e < 0)
        dmin, dmax, quality, provenance = src.read()
    empty = provenance == 0
    case.assertTrue((quality[empty] == 0).all())
    case.assertTrue(np.isnan(dmin[empty]).all() and np.isnan(dmax[empty]).all())
    data = ~empty
    case.assertTrue(data.any())
    case.assertTrue(np.isfinite(dmin[data]).all())
    case.assertTrue((dmin[data] >= 0).all())
    finite_max = data & np.isfinite(dmax)
    case.assertTrue((dmax[finite_max] >= dmin[finite_max]).all())
    case.assertTrue(np.array_equal(quality, np.rint(quality)))
    case.assertTrue(((quality[data] >= 1) & (quality[data] <= 100)).all())
    case.assertTrue(set(np.unique(provenance)) <= {0, 1, 2, 3, 4, 5, 6})
    return dmin, dmax, quality, provenance


class RangeTest(unittest.TestCase):
    def test_cell_ranges_follow_the_contract(self):
        options = dg.ExportOptions()
        value = np.array([NAN, NAN, 2.0, 0.2, 3.0, 1.5, NAN, 2.25])
        deeper = np.array([False, True, False, False, False, False, True, False])
        limit = np.array([NAN, 4.0, NAN, NAN, NAN, NAN, 10.0, NAN])
        sigma = np.array([NAN, NAN, 0.5, 0.5, NAN, NAN, NAN, 0.43])
        deeper_sigma = np.array([NAN, 0.8, NAN, NAN, NAN, NAN, NAN, NAN])
        on_map = np.array([False, False, False, False, False, True, True, True])
        measured = (
            np.array([NAN, NAN, NAN, NAN, NAN, 1.5, NAN, NAN]),
            np.array([NAN, NAN, NAN, NAN, NAN, NAN, 10.0, 1.5]),
            np.array([NAN, NAN, NAN, NAN, NAN, NAN, math.inf, 3.0]),
            np.full(8, NAN),
        )
        dmin, dmax, quality = dg.cell_ranges(
            value, deeper, limit, sigma, deeper_sigma, on_map, measured, options
        )
        self.assertTrue(math.isnan(dmin[0]) and math.isnan(dmax[0]) and quality[0] == 0)
        self.assertEqual(dmin[1], 4.0)  # deeper than the limit
        self.assertTrue(math.isnan(dmax[1]))
        self.assertEqual(quality[1], round(100 * math.exp(-0.8)))
        self.assertEqual((dmin[2], dmax[2]), (1.5, 2.5))
        self.assertEqual((dmin[3], dmax[3]), (0.0, 0.7))  # clipped at 0
        self.assertEqual((dmin[4], dmax[4]), (1.5, 4.5))  # unknown sigma: half the depth
        self.assertEqual((dmin[5], dmax[5], quality[5]), (1.5, 1.5, 100))  # measured point
        self.assertEqual((dmin[6], quality[6]), (10.0, 100))  # measured open deepest class
        self.assertTrue(math.isnan(dmax[6]))
        self.assertEqual((dmin[7], dmax[7]), (1.5, 3.0))  # measured zone: its class range

    def test_quality_and_credit(self):
        self.assertEqual(
            dg.quality_from_sigma(np.array([0.0, 1.0, 50.0, NAN]), 1.0).tolist(), [100, 37, 1, 1]
        )
        self.assertEqual(
            dg.copernicus_credit(["2023", "2024", "2025"]),
            "Contains modified Copernicus Sentinel data 2023–2025",
        )
        self.assertEqual(
            dg.copernicus_credit([2023, 2025]),
            "Contains modified Copernicus Sentinel data 2023, 2025",
        )
        self.assertIsNone(dg.copernicus_credit([]))


class RasterTest(unittest.TestCase):
    def test_reprojection_and_tiles_meet_the_contract(self):
        shape = (300, 700)
        transform = from_origin(500_000, 6_876_000, 10, 10)
        bands = np.empty((4, *shape), dtype=np.float32)
        bands[:2] = NAN
        bands[2:] = 0
        bands[0, 10:290, 5:695] = 1.0
        bands[1, 10:290, 5:695] = 2.0
        bands[2, 10:290, 5:695] = 80
        bands[3, 10:290, 5:695] = 3
        bands[1, 100:110, :] = NAN  # deeper than 1 m
        data, dst = dg.to_wgs84(bands, transform, helpers.UTM, 10.0)
        tiles = dg.split_tiles(data, dst, 256)
        self.assertGreater(len(tiles), 2)
        for part, tile, tile_transform in tiles:
            line = {
                "waterbody": {"source": "hydrolakes-v10", "source_id": "1"},
                "part": part,
                "geotiff": base64.b64encode(dg.geotiff_bytes(tile, tile_transform)).decode(),
                "image_dates": [],
                "sources": dg.source_shares(tile[3]),
                "processing": {},
            }
            line["sha256"] = hashlib.sha256(base64.b64decode(line["geotiff"])).hexdigest()
            check_tile(self, line)
        empty = np.empty((4, 5, 5), dtype=np.float32)
        empty[:2], empty[2:] = NAN, 0
        self.assertIsNone(dg.to_wgs84(empty, transform, helpers.UTM, 10.0))
        self.assertEqual(
            dg.source_shares(np.array([0, 3, 3, 1])), {"s2": 0.6667, "measured": 0.3333}
        )

    def test_geotiff_bytes_are_deterministic(self):
        tile = np.zeros((4, 3, 3), dtype=np.float32)
        tile[3, 1, 1] = 4
        transform = from_origin(25.0, 62.0, 0.0002, 0.0001)
        self.assertEqual(dg.geotiff_bytes(tile, transform), dg.geotiff_bytes(tile, transform))


def write_geometries(path):
    lake = transform_geom(helpers.UTM, "EPSG:4326", mapping(helpers.LAKE_UTM))
    river = transform_geom(helpers.UTM, "EPSG:4326", mapping(helpers.RIVER_UTM))
    lines = [
        {"id": "00000000-0000-0000-0000-000000000002", "source": "osm-rivers",
         "source_id": "w42", "kind": "river", "geometry": river},
        {"id": "00000000-0000-0000-0000-000000000001", "source": "hydrolakes-v10",
         "source_id": "123", "kind": "lake", "geometry": lake},
    ]  # fmt: skip
    path.write_text("".join(json.dumps(line) + "\n" for line in lines))


class ExportTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        tmp = Path(cls.tmp.name)
        cls.params = helpers.params(min_scenes=2, tile_km=1.0)
        paths = []
        for lake_id in ("fi:a", "fi:b"):
            path = tmp / f"{lake_id[-1]}.ndjson"
            helpers.write_lake(path, lake_id)
            paths.append(path)

        def runner(path, lake_dir, params_, geotiff, inputs):
            return sdb.process_lake(
                path, lake_dir, params_, helpers.fake_search, helpers.fake_reader, geotiff, **inputs
            )

        cls.run_dir = tmp / "run"
        sdb.run(paths, cls.run_dir, cls.params, 1, False, runner)
        cls.model_path = tmp / "model.json"
        cls.model = dg.calibrate(cls.run_dir, cls.model_path, BUILT_AT)
        cls.geometries = tmp / "geometries.ndjson"
        write_geometries(cls.geometries)
        cls.measured = tmp / "measured"
        cls.measured.mkdir()
        helpers.write_lake(cls.measured / "lake.ndjson", "hydrolakes-v10:123", source="SYKE")

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def export(self, out, workers=1, measured=True):
        return dg.export(
            self.geometries,
            self.model_path,
            out,
            self.params,
            dg.ExportOptions(),
            measured_paths=[self.measured] if measured else [],
            workers=workers,
            built_at=BUILT_AT,
            search_factory=lambda params: helpers.fake_search,
            reader_factory=helpers.fake_reader,
        )

    def test_model_file_is_versioned_with_provenance(self):
        model = json.loads(self.model_path.read_text())
        self.assertEqual(model["format"], dg.MODEL_FORMAT)
        self.assertEqual(model["parameters_sha256"], dg.canonical_sha256(model["parameters"]))
        self.assertEqual({w["lake_id"] for w in model["training"]["waterbodies"]}, {"fi:a", "fi:b"})
        self.assertEqual(set(model["groups"]), {"all", "lake"})
        selected = model["groups"]["all"]["selected"]
        self.assertIn(selected["variant"], dg.VARIANTS)
        self.assertEqual(selected["reason"], "leave_one_waterbody_out")
        self.assertIsNotNone(dg.model_from_json(model["groups"]["all"]["raw"]["model"]))

    def test_export_meets_the_contract_and_is_deterministic(self):
        tmp = Path(self.tmp.name)
        first = self.export(tmp / "one.ndjson", workers=1)
        second = self.export(tmp / "two.ndjson", workers=3)
        self.assertEqual(first["status"], {"ok": 2})
        self.assertEqual(first["sha256"], second["sha256"])
        again = self.export(tmp / "one.ndjson", workers=1)  # resumed from the parts
        self.assertEqual(again["sha256"], first["sha256"])
        lines = [json.loads(line) for line in (tmp / "one.ndjson").read_text().splitlines()]
        header = lines[0]["dataset"]
        self.assertRegex(header["id"], r"^fused-nearshore-v1(-[a-z0-9.-]{1,40})?$")
        self.assertEqual((header["kind"], header["srid"]), ("fused_depth_grid", 4326))
        for field in ("parameters_sha256", "input_sha256"):
            self.assertRegex(header[field], r"^[a-f0-9]{64}$")
        self.assertEqual(header["input_sha256"], dg.sha256_file(self.geometries))
        datetime.fromisoformat(header["built_at"].replace("Z", "+00:00"))
        self.assertTrue(header["algorithm_version"] and header["licence"])
        self.assertIn("Contains modified Copernicus Sentinel data 2024–2025", header["attribution"])
        self.assertIn("SYKE (CC0)", header["attribution"])
        self.assertEqual(header["thresholds"]["strip_m"], self.params.strip_m)
        tiles = lines[1:]
        keys = [(t["waterbody"]["source"], t["waterbody"]["source_id"], t["part"]) for t in tiles]
        self.assertEqual(keys, sorted(keys))
        self.assertEqual({k[:2] for k in keys}, {("hydrolakes-v10", "123"), ("osm-rivers", "w42")})
        codes = set()
        for line in tiles:
            _, _, _, provenance = check_tile(self, line)
            codes |= set(np.unique(provenance).astype(int).tolist())
        self.assertIn(1, codes)  # the measured map
        self.assertTrue(codes & {3, 4})  # Sentinel-2 elsewhere
        river = [t for t in tiles if t["waterbody"]["source"] == "osm-rivers"][0]
        self.assertTrue(river["processing"]["calibration"].startswith("s2_regional"))
        lake = [t for t in tiles if t["waterbody"]["source"] == "hydrolakes-v10"][0]
        self.assertEqual(lake["processing"]["calibration"], "s2_local")

    def test_other_parameters_refuse_to_resume_into_the_same_parts(self):
        tmp = Path(self.tmp.name)
        self.export(tmp / "three.ndjson", measured=False)
        with self.assertRaises(SystemExit):
            dg.export(
                self.geometries,
                self.model_path,
                tmp / "three.ndjson",
                self.params,
                dg.ExportOptions(fusion_mode="priority"),
                built_at=BUILT_AT,
                search_factory=lambda params: helpers.fake_search,
                reader_factory=helpers.fake_reader,
            )


if __name__ == "__main__":
    unittest.main()

"""Atomic source joins work with isolated data roots and never overwrite precise positions."""

import copy
import json
import tempfile
import unittest
from contextlib import ExitStack
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.cross_source_lake_matches import match_place, sha
from tools.bite_research.cross_source_lake_overlay import attach


class OverlayTests(unittest.TestCase):
    def fixture(self, tmp):
        root = Path(tmp) / "repo"
        data = Path(tmp) / "isolated-data"
        folder = root / "tools/bite_research"
        folder.mkdir(parents=True)
        terms = data / "japan-waterbody-review-20261130/gsi-terms.html"
        terms.parent.mkdir(parents=True)
        terms.write_bytes(b"GSI terms")
        anchor = dict(
            anchor_id="JP:lake:hibara",
            aliases=["桧原湖"],
            prefecture="Fukushima",
            reference_lon_lat=[140, 37],
            within_waterbody_position_uncertainty_radius_m=5000,
            source=dict(sha256="official", licence="PDL1", licence_asset_sha256=sha(b"GSI terms")),
            geometry=dict(sha256="geometry", licence="CC BY 4"),
        )
        anchors = dict(anchors=[anchor])
        anchor_bytes = json.dumps(anchors).encode()
        (folder / "japan_waterbody_anchors.json").write_bytes(anchor_bytes)
        body = "<dt>場所</dt><dd>福島県 桧原湖</dd><dt>釣行日</dt><dd>2025.02.02</dd>".encode()
        path = data / "bunbun-expansion-20261130/card.html"
        path.parent.mkdir(parents=True)
        path.write_bytes(body)
        evidence = dict(
            source_asset_path="research-data/bunbun-expansion-20261130/card.html",
            source_asset_sha256=sha(body),
            source_fishing_place_field="場所",
            source_field_sha256=sha("福島県 桧原湖".encode()),
            local_date="2025-02-02",
            source_date_sha256=sha(b"2025.02.02"),
            date_status="source_fishing_date_field",
        )
        match = dict(
            source_id="bunbun",
            report_id="123",
            **match_place("福島県 桧原湖", [anchor]),
            source_instances=[evidence],
        )
        snapshot = dict(
            anchors_sha256=sha(anchor_bytes),
            audit=dict(by_status=dict(matched_waterbody_reference=1)),
            reports=[match],
        )
        row = dict(
            source_id="bunbun_target_reports",
            unit_key="123",
            local_date="2025-02-02",
            country=None,
            waterbody_key="original",
            covariates={"measured": 1},
            rate_ready=False,
            context={
                "precise_position": {"latitude": 1, "longitude": 2},
                "timezone": "source-value",
            },
        )
        return root, data, path, snapshot, [row]

    def run_attach(self, root, data, snapshot, records):
        raw = json.dumps(snapshot).encode()
        (root / "tools/bite_research/cross_source_lake_matches.json").write_bytes(raw)
        e = snapshot["reports"][0]["source_instances"][0]
        with ExitStack() as stack:
            stack.enter_context(
                patch("tools.bite_research.cross_source_lake_overlay.SNAPSHOT_SHA256", sha(raw))
            )
            stack.enter_context(
                patch("tools.bite_research.cross_source_lake_overlay.validate_anchors")
            )
            stack.enter_context(
                patch(
                    "tools.bite_research.cross_source_lake_overlay.source_inventory",
                    return_value={
                        (
                            "bunbun",
                            e["source_asset_path"],
                            e["source_asset_sha256"],
                        ): "https://bunbun-fishing.com/fishing/123/"
                    },
                )
            )
            return attach(records, root, data_root=data)

    def test_custom_data_root_and_only_new_context(self):
        with tempfile.TemporaryDirectory() as tmp:
            root, data, _, snapshot, records = self.fixture(tmp)
            before = copy.deepcopy(records)
            result = self.run_attach(root, data, snapshot, records)
            self.assertEqual(result["attached_existing_reports"], 1)
            added = records[0]["context"].pop("reviewed_lake_reference")
            self.assertEqual(added["spatial_role"], "lake_reference_not_angler_position")
            self.assertIsNone(added["depth_context"])
            self.assertEqual(added["country_code"], "JP")
            self.assertEqual(records, before)

    def test_changed_source_missing_raw_and_bad_field_all_rollback(self):
        for kind in [
            "source",
            "missing",
            "field",
            "date",
            "destination_date",
            "duplicate",
            "already_attached",
            "missing_destination",
        ]:
            with self.subTest(kind=kind), tempfile.TemporaryDirectory() as tmp:
                root, data, path, snapshot, records = self.fixture(tmp)
                if kind == "source":
                    path.write_bytes(b"changed")
                elif kind == "missing":
                    path.unlink()
                elif kind == "field":
                    snapshot["reports"][0]["source_instances"][0]["source_field_sha256"] = "0" * 64
                elif kind == "date":
                    snapshot["reports"][0]["source_instances"][0]["date_status"] = (
                        "calendar_weekday_conflict"
                    )
                elif kind == "destination_date":
                    records[0]["local_date"] = "2025-02-03"
                elif kind == "duplicate":
                    records.append(copy.deepcopy(records[0]))
                elif kind == "already_attached":
                    records[0]["context"]["reviewed_lake_reference"] = {}
                elif kind == "missing_destination":
                    records[0]["unit_key"] = "other"
                before = copy.deepcopy(records)
                with self.assertRaises((ValueError, FileNotFoundError)):
                    self.run_attach(root, data, snapshot, records)
                self.assertEqual(records, before)

    def test_later_missing_raw_does_not_attach_first_valid_job(self):
        with tempfile.TemporaryDirectory() as tmp:
            root, data, _, snapshot, records = self.fixture(tmp)
            second = copy.deepcopy(snapshot["reports"][0])
            second["report_id"] = "124"
            second["source_instances"][0]["source_asset_path"] = (
                "research-data/bunbun-expansion-20261130/missing.html"
            )
            snapshot["reports"].append(second)
            snapshot["audit"]["by_status"]["matched_waterbody_reference"] = 2
            records.append({**copy.deepcopy(records[0]), "unit_key": "124"})
            before = copy.deepcopy(records)
            encoded = json.dumps(snapshot).encode()
            (root / "tools/bite_research/cross_source_lake_matches.json").write_bytes(encoded)
            inventory = {
                (
                    "bunbun",
                    e["source_asset_path"],
                    e["source_asset_sha256"],
                ): "https://bunbun-fishing.com/fishing/" + r["report_id"] + "/"
                for r in snapshot["reports"]
                for e in r["source_instances"]
            }
            with (
                patch(
                    "tools.bite_research.cross_source_lake_overlay.SNAPSHOT_SHA256", sha(encoded)
                ),
                patch("tools.bite_research.cross_source_lake_overlay.validate_anchors"),
                patch(
                    "tools.bite_research.cross_source_lake_overlay.source_inventory",
                    return_value=inventory,
                ),
            ):
                with self.assertRaises(FileNotFoundError):
                    attach(records, root, data_root=data)
            self.assertEqual(records, before)

    def test_wrong_retailer_identity_fails_before_mutation(self):
        with tempfile.TemporaryDirectory() as tmp:
            root, data, _, snapshot, records = self.fixture(tmp)
            snapshot["reports"][0]["report_id"] = "456"
            records[0]["unit_key"] = "456"
            before = copy.deepcopy(records)
            with self.assertRaises(ValueError):
                self.run_attach(root, data, snapshot, records)
            self.assertEqual(records, before)

    def test_public_snapshot_sha_guard(self):
        with tempfile.TemporaryDirectory() as tmp:
            root, _, _, _, records = self.fixture(tmp)
            before = copy.deepcopy(records)
            (root / "tools/bite_research/cross_source_lake_matches.json").write_text("{}")
            with self.assertRaises(ValueError):
                attach(records, root)
            self.assertEqual(records, before)


if __name__ == "__main__":
    unittest.main()

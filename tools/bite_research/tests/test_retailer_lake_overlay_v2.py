"""All jobs pass before mutation; only lake context escapes the source-field parser."""

import copy
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.retailer_lake_overlay_v2 import attach, checked, recompute, resolve, stage


def fixture():
    anchors = dict(
        anchors=[
            dict(
                anchor_id="lake",
                reference_lon_lat=[140, 37],
                within_waterbody_position_uncertainty_radius_m=5000,
                source=dict(sha256="gsi"),
                geometry=dict(sha256="geometry"),
            )
        ]
    )
    reviews = []
    records = []
    for n in range(124):
        reviews.append(
            dict(
                source_id="kishinami",
                report_id=str(n),
                use_masks=dict(reviewed_lake_reference=True, calendar_day_weather=n != 123),
                local_date="2025-02-02",
                spatial_match=dict(anchor_id="lake"),
                date_status="calendar_weekday_conflict"
                if n == 123
                else "source_fishing_date_field",
                source_asset_path="research-data/job/" + str(n) + ".html",
                source_asset_sha256="raw",
                source_place_sha256="place",
                source_date_sha256="date",
                source_field_locators=dict(place="場所", date="釣行日"),
                recovered_independent_place_and_date=n < 4,
                raw_actor_name="PRIVATE AUTHOR",
                raw_store_name="PRIVATE SHOP",
            )
        )
        records.append(
            dict(
                source_id="kishinami_target_reports",
                unit_key=str(n),
                local_date="2025-02-02",
                country=None,
                waterbody_key="unchanged",
                covariates={"observed": 1},
                rate_ready=False,
                context={
                    "precise_position": {"latitude": 1, "longitude": 2},
                    "timezone": "original",
                },
            )
        )
    return records, reviews, anchors


class OverlayV2Tests(unittest.TestCase):
    def test_context_only_country_timezone_and_calendar_mask(self):
        records, reviews, anchors = fixture()
        before = copy.deepcopy(records)
        with patch(
            "tools.bite_research.retailer_lake_overlay_v2.recompute",
            return_value=(reviews, anchors, 387),
        ):
            result = attach(records, "/repo", data_root="/isolated")
        self.assertEqual(result["attached_existing_reports"], 124)
        self.assertEqual(result["weather_eligible_reports"], 123)
        self.assertFalse(records[-1]["context"]["reviewed_lake_reference"]["weather_eligible"])
        self.assertNotIn("PRIVATE", str(records))
        for r in records:
            r["context"].pop("reviewed_lake_reference")
        self.assertEqual(records, before)

    def test_duplicate_missing_existing_and_date_mismatch_roll_back(self):
        for mode in ["duplicate", "missing", "existing", "date"]:
            records, reviews, anchors = fixture()
            if mode == "duplicate":
                records.append(copy.deepcopy(records[-1]))
            if mode == "missing":
                records.pop()
            if mode == "existing":
                records[-1]["context"]["reviewed_lake_reference"] = {}
            if mode == "date":
                records[-1]["local_date"] = "2025-02-03"
            before = copy.deepcopy(records)
            with patch(
                "tools.bite_research.retailer_lake_overlay_v2.recompute",
                return_value=(reviews, anchors, 387),
            ):
                with self.assertRaises(ValueError):
                    attach(records, "/repo")
            self.assertEqual(records, before)

    def test_late_source_failure_never_calls_mutation_stage(self):
        records, _, _ = fixture()
        before = copy.deepcopy(records)

        def failed(*args):
            # Represents a last-cache failure after earlier sources were checked.
            raise ValueError("last source SHA changed")

        with (
            patch("tools.bite_research.retailer_lake_overlay_v2.recompute", side_effect=failed),
            patch("tools.bite_research.retailer_lake_overlay_v2.stage") as staging,
        ):
            with self.assertRaises(ValueError):
                attach(records, "/repo")
            staging.assert_not_called()
        self.assertEqual(records, before)

    def test_unknown_geo_rows_do_not_rewrite_destination(self):
        records, reviews, anchors = fixture()
        reviews[-1]["use_masks"]["reviewed_lake_reference"] = False
        before = copy.deepcopy(records)
        staged = stage(records, reviews, anchors)
        self.assertEqual(len(staged), 123)
        self.assertEqual(records, before)

    def test_real_recompute_pipeline_checks_later_job_raw_in_custom_root(self):
        from tools.bite_research.bunbun_continuation import safe_card
        from tools.bite_research.cross_source_lake_matches import sha
        from tools.bite_research.retailer_lake_matches_v2 import describe

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "repo"
            data = Path(tmp) / "isolated"
            tools = root / "tools/bite_research"
            tools.mkdir(parents=True)
            terms = data / "japan-waterbody-review-20261130/gsi-terms.html"
            terms.parent.mkdir(parents=True)
            terms.write_bytes(b"terms")
            anchors = {
                "anchors": [
                    dict(
                        anchor_id="lake",
                        aliases=["桧原湖"],
                        prefecture="Fukushima",
                        reference_lon_lat=[140, 37],
                        within_waterbody_position_uncertainty_radius_m=5000,
                        source=dict(sha256="gsi", licence_asset_sha256=sha(b"terms")),
                        geometry=dict(sha256="geo"),
                    )
                ]
            }
            anchor_bytes = json.dumps(anchors).encode()
            (tools / "japan_waterbody_anchors.json").write_bytes(anchor_bytes)
            (tools / "cross_source_lake_matches.json").write_bytes(b"{}")
            (tools / "cross_source_lake_matches.py").write_bytes(b"frozen")
            pins = []
            selected = []
            reviews = []
            last = None
            for n in range(2):
                folder = "job" + str(n)
                base = data / folder
                base.mkdir()
                url = "https://bunbun-fishing.com/fishing/" + str(n) + "/"
                body = (
                    "<dt>場所</dt><dd>桧原湖</dd><dt>釣行日</dt><dd>2025.02.02</dd><dt>スタッフ</dt><dd>PRIVATE PERSON</dd>"
                ).encode()
                last = base / "raw.html"
                last.write_bytes(body)
                asset = dict(path="raw.html", url=url, bytes=len(body), sha256=sha(body))
                plan = dict(ancestor_pins=[], queue=[dict(url=url, discovered_category="herabuna")])
                plan_bytes = json.dumps(plan).encode()
                (base / "continuation-plan.json").write_bytes(plan_bytes)
                card = safe_card(body, url)
                card.update(
                    discovered_category="herabuna",
                    discovered_categories=["herabuna"],
                    reused_seed_snapshot=False,
                )
                state = dict(
                    continuation_plan_sha256=sha(plan_bytes),
                    assets={url: asset},
                    cards={url: card},
                    new_html=1,
                    new_bytes=len(body),
                )
                private = {}
                for name, value in [
                    ("collector-state.json", state),
                    ("candidate-cards.json", [card]),
                    ("candidate-audit.json", dict(new_html=1, new_bytes=len(body))),
                ]:
                    encoded = json.dumps(value).encode()
                    (base / name).write_bytes(encoded)
                    private[name] = dict(
                        path="research-data/" + folder + "/" + name, sha256=sha(encoded)
                    )
                manifest = dict(
                    source_id="bunbun_targets",
                    private_outputs=private,
                    lineage=dict(
                        continuation_plan="research-data/" + folder + "/continuation-plan.json",
                        continuation_plan_sha256=sha(plan_bytes),
                    ),
                    source_assets=[asset],
                )
                manifest_bytes = json.dumps(manifest).encode()
                name = folder + ".json"
                (tools / name).write_bytes(manifest_bytes)
                pins.append(
                    dict(
                        job=folder,
                        manifest_path="tools/bite_research/" + name,
                        manifest_sha256=sha(manifest_bytes),
                        candidate_export_sha256=private["candidate-cards.json"]["sha256"],
                    )
                )
                pick = dict(
                    source_id="bunbun",
                    report_id=str(n),
                    job=folder,
                    source_url=url,
                    source_asset_sha256=sha(body),
                )
                selected.append(pick)
                reviews.append(
                    dict(
                        **pick,
                        source_asset_path="research-data/" + folder + "/raw.html",
                        **describe("bunbun", body, anchors["anchors"]),
                    )
                )
            selection = dict(pins=pins, base_export_pins=[], selected=selected)
            selection_bytes = json.dumps(selection).encode()
            (tools / "retailer_lake_matches_v2_selection.json").write_bytes(selection_bytes)
            snapshot = dict(
                selection=selection,
                reports=reviews,
                v1_snapshot_sha256=sha(b"{}"),
                v1_matcher_sha256=sha(b"frozen"),
                anchors_sha256=sha(anchor_bytes),
            )
            encoded = json.dumps(snapshot).encode()
            (tools / "retailer_lake_matches_v2.json").write_bytes(encoded)
            with (
                patch("tools.bite_research.retailer_lake_overlay_v2.SNAPSHOT_SHA256", sha(encoded)),
                patch(
                    "tools.bite_research.retailer_lake_overlay_v2.SELECTION_SHA256",
                    sha(selection_bytes),
                ),
                patch("tools.bite_research.retailer_lake_overlay_v2.validate_anchors"),
            ):
                actual, _, count = recompute(root, data)
                self.assertEqual(count, 2)
                self.assertEqual(actual, reviews)
                self.assertNotIn("PRIVATE", str(actual))
                last.write_bytes(b"late corruption")
                with self.assertRaises(ValueError):
                    recompute(root, data)

    def test_all_research_data_pins_use_custom_data_root(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "repo"
            data = Path(tmp) / "separate"
            data.mkdir()
            (data / "raw.txt").write_text("changed")
            self.assertEqual(resolve(root, data, "research-data/raw.txt"), data / "raw.txt")
            with self.assertRaises(ValueError):
                checked(root, data, "research-data/raw.txt", "0" * 64)
            for path in ["/absolute/source", "research-data/../secret", "backend/.env"]:
                with self.assertRaises(ValueError):
                    resolve(root, data, path)


if __name__ == "__main__":
    unittest.main()

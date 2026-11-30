"""Full administrative labels are source-bound country evidence, never point geocoding."""

import copy
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.casting_prefecture_review import (
    NAMESPACE,
    REFERENCE_SHA256,
    SOURCE_ID,
    apply,
    classify,
    derive,
    index_sources,
    official_names,
)
from tools.bite_research.kishinami_collector import sha

SNAPSHOT = Path(__file__).parents[1] / "casting_prefecture_review.json"
NAMES = json.loads(SNAPSHOT.read_bytes())["official_full_prefecture_names"]


def source_fixture(root, place="神奈川県相模川"):
    raw = f"""<div class="result_detail">
    <a href="https://castingnet.jp/shop/choka_detail.php?s=47&amp;no=42">report</a>
    <p class="day">2026年11月25日(水)</p>
    <table class="result_table"><tr><th>ワカサギ</th><td>5cm</td><td>1匹</td></tr></table>
    <table class="location_table">
    <tr><th>釣行者</th><td>北海道さん</td></tr>
    <tr><th>店舗</th><td>東京都店</td></tr>
    <tr><th>釣り場など</th><td>{place}</td></tr>
    <tr><th>時間</th><td>7:00～8:00</td></tr></table></div>""".encode()
    folder = root / "research-data/japan-reports-20261130"
    folder.mkdir(parents=True)
    (folder / "page.html").write_bytes(raw)
    catalogue = root / "catalogue.json"
    catalogue.write_text(
        json.dumps(
            {
                "assets": [
                    {
                        "path": "page.html",
                        "bytes": len(raw),
                        "sha256": sha(raw),
                        "url": "https://castingnet.jp/choka/search.php",
                    }
                ]
            }
        )
    )
    return catalogue


def destination(key="42", country=None):
    fields = {"釣り場など": "神奈川県相模川", "時間": "7:00～8:00"}
    url = f"https://castingnet.jp/shop/choka_detail.php?s=47&no={key}"
    row = {
        "source_id": SOURCE_ID,
        "unit_key": key,
        "country": country,
        "region": "Unresolved",
        "waterbody_key": "original",
        "local_date": "2025-01-01",
        "effort": None,
        "rate_ready": False,
        "quota_eligible": False,
        "outcomes": {"count": 1},
        "context": {
            "source_fields": fields,
            "source_url": url,
            "calendar_weekday_conflict": True,
            "precise_position": {"lat": 1, "lon": 2},
            "retailer_geography_review": {"status": "archive_origin_only"},
        },
    }
    proof = {
        "source_id": SOURCE_ID,
        "report_id": key,
        "source_url": url,
        "source_field": "釣り場など",
        "source_place_sha256": sha(fields["釣り場など"].encode()),
        "source_fields_sha256": sha(
            json.dumps(fields, sort_keys=True, ensure_ascii=False).encode()
        ),
        "country_code": "JP",
        "official_reference_sha256": REFERENCE_SHA256,
        "full_official_prefecture_names": ["神奈川県"],
        "spatial_role": "source_prefecture_not_angler_position",
        "source_instances": [
            {
                "source_asset_path": "raw.html",
                "source_asset_sha256": "a" * 64,
                "source_asset_bytes": 100,
            }
        ],
    }
    return row, proof


class PrefectureTests(unittest.TestCase):
    def test_official_reference_extracts47_full_names_only(self):
        raw = (
            "<html>"
            + "".join(f'<a href="x">{n}</a>' for n in NAMES)
            + "<a>神奈川</a><a>東京都店</a></html>"
        ).encode()
        self.assertEqual(official_names(raw), NAMES)
        with self.assertRaisesRegex(ValueError, "47 full"):
            official_names(raw.replace("神奈川県".encode(), "神奈川".encode()))

    def test_complete_names_match_but_abbreviations_do_not(self):
        for text in ("神奈川県相模川", "北海道", "東京都多摩川", "京都府宇治川", "大阪府淀川"):
            self.assertEqual(classify(text, NAMES)["status"], "source_explicit_JP_prefecture")
        for text in ("神奈川 相模川", "東京湾", "大阪市", "桧原湖", None):
            self.assertNotEqual(classify(text, NAMES)["status"], "source_explicit_JP_prefecture")

    def test_near_and_route_ambiguity_stay_unknown_even_with_manual_hash(self):
        for text in (
            "山梨県山中湖周辺",
            "北海道近海",
            "東京都近く",
            "栃木県から台湾へ",
            "千葉県～ニュージーランド",
            "東京都→USA",
            "山梨県経由",
        ):
            with self.subTest(text=text):
                result = classify(text, NAMES, manual_fields={sha(text.encode())})
                self.assertTrue(result["status"].startswith("unknown_"))

    def test_multicountry_or_unreviewed_lists_are_not_generic_japan_proof(self):
        for text in ("東京都／台湾", "東京都、タイ", "海外・東京都", "東京都とカナダ"):
            self.assertTrue(classify(text, NAMES)["status"].startswith("unknown_"))

    def test_actor_alias_and_store_origin_do_not_match(self):
        for text in (
            "北海道さんの秘密",
            "「東京都」さん",
            "東京都店",
            "東京都在住",
            "東京都勤務先",
        ):
            self.assertTrue(classify(text, NAMES)["status"].startswith("unknown_"))
        self.assertEqual(
            classify("山梨県 山中湖 ボートさん", NAMES)["status"], "source_explicit_JP_prefecture"
        )

    def test_only_exact_reviewed_field_hash_can_resolve_lexical_context(self):
        text = "千葉県 WWF野田幸手園"
        self.assertEqual(classify(text, NAMES)["status"], "unknown_unreviewed_lexical_context")
        self.assertEqual(
            classify(text, NAMES, manual_fields={sha(text.encode())})["status"],
            "source_explicit_JP_prefecture",
        )
        self.assertTrue(
            classify(text + "別", NAMES, manual_fields={sha(text.encode())})["status"].startswith(
                "unknown_"
            )
        )

    def test_multiple_japanese_prefectures_do_not_create_a_point_or_unique_prefecture(self):
        text = "秋田県桧木内川、岩手県雫石川"
        result = classify(text, NAMES, manual_fields={sha(text.encode())})
        self.assertEqual(result["status"], "source_explicit_JP_prefecture")
        self.assertEqual(set(result["prefectures"]), {"秋田県", "岩手県"})
        self.assertNotIn("coordinates", result)

    def test_conflicting_source_field_never_promoted(self):
        self.assertEqual(
            classify("東京都多摩川", NAMES, field_conflict=True)["status"],
            "unknown_conflicting_place_field",
        )

    def test_source_raw_sha_is_reverified_and_author_shop_are_ignored(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            catalogue = source_fixture(root, "秘密の釣り場")
            index, assets, _ = index_sources(root, catalogue)
            proof, statuses = derive(index, NAMES, frozenset())
            self.assertEqual(assets, 1)
            self.assertFalse(proof)
            self.assertEqual(statuses, {"unknown_no_full_official_prefecture": 1})
            path = root / "research-data/japan-reports-20261130/page.html"
            path.write_bytes(path.read_bytes() + b"corrupt")
            with self.assertRaisesRegex(ValueError, "SHA mismatch"):
                index_sources(root, catalogue)

    def test_actual_place_field_is_bound_to_raw_instance_and_report(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            catalogue = source_fixture(root)
            index, _, _ = index_sources(root, catalogue)
            proof, _ = derive(index, NAMES, frozenset())
            self.assertEqual(len(proof), 1)
            self.assertEqual(proof[0]["report_id"], "42")
            self.assertEqual(proof[0]["source_field"], "釣り場など")
            self.assertEqual(proof[0]["full_official_prefecture_names"], ["神奈川県"])
            self.assertEqual(len(proof[0]["source_instances"][0]["source_asset_sha256"]), 64)

    def test_apply_country_only_preserves_archive_note_and_date_conflict(self):
        row, proof = destination()
        before = copy.deepcopy(row)
        audit = apply([row], [proof])
        self.assertEqual(row["country"], "JP")
        self.assertEqual(row["region"], "Eurasia")
        self.assertEqual(audit["country_fields_changed"], 1)
        for key, value in before.items():
            if key not in ("country", "region", "context"):
                self.assertEqual(row[key], value)
        for key, value in before["context"].items():
            self.assertEqual(row["context"][key], value)
        self.assertTrue(row["context"][NAMESPACE]["country_evidence_independent_of_calendar_date"])
        self.assertFalse(row["context"][NAMESPACE]["angler_position_inferred"])
        self.assertFalse(
            {"reference_lon_lat", "depth_context", "timezone", "weather_eligible"}
            & set(row["context"][NAMESPACE])
        )
        self.assertEqual(audit["quota_added"], 0)

    def test_apply_is_atomic_on_later_country_conflict(self):
        first, proof1 = destination("42")
        last, proof2 = destination("43", country="NZ")
        rows = [first, last]
        before = copy.deepcopy(rows)
        with self.assertRaisesRegex(ValueError, "non-JP"):
            apply(rows, [proof1, proof2])
        self.assertEqual(rows, before)

    def test_apply_is_atomic_on_later_field_mismatch(self):
        first, proof1 = destination("42")
        last, proof2 = destination("43")
        last["context"]["source_fields"]["釣り場など"] = "different"
        rows = [first, last]
        before = copy.deepcopy(rows)
        with self.assertRaisesRegex(ValueError, "original source place"):
            apply(rows, [proof1, proof2])
        self.assertEqual(rows, before)

    def test_reference_contract_and_raw_instance_pins_required(self):
        for key, value in [
            ("official_reference_sha256", "wrong"),
            ("country_code", "US"),
            ("source_instances", []),
            ("source_field", "店舗"),
        ]:
            with self.subTest(key=key):
                row, proof = destination()
                proof[key] = value
                before = copy.deepcopy(row)
                with self.assertRaises(ValueError):
                    apply([row], [proof])
                self.assertEqual(row, before)

    def test_other_sources_are_unchanged(self):
        row, proof = destination()
        other = copy.deepcopy(row)
        other["source_id"] = "kishinami_target_reports"
        before = copy.deepcopy(other)
        apply([row, other], [proof])
        self.assertEqual(other, before)

    def test_existing_context_guard_and_idempotence(self):
        row, proof = destination()
        apply([row], [proof])
        before = copy.deepcopy(row)
        self.assertEqual(apply([row], [proof])["records_changed"], 0)
        self.assertEqual(row, before)
        row["context"][NAMESPACE]["status"] = "other"
        before = copy.deepcopy(row)
        with self.assertRaisesRegex(ValueError, "cannot be overwritten"):
            apply([row], [proof])
        self.assertEqual(row, before)


if __name__ == "__main__":
    unittest.main()

"""Fishing-place evidence must never turn stores, near locations or conflicts into points."""

import unittest

from tools.bite_research.cross_source_lake_matches import date_status, match_place, parse_date


def anchor():
    return dict(
        aliases=["桧原湖"],
        prefecture="Fukushima",
        anchor_id="JP:lake:hibara",
        reference_lon_lat=[140, 37],
        within_waterbody_position_uncertainty_radius_m=5000,
        source=dict(sha256="official"),
        geometry=dict(sha256="geometry"),
    )


class LakeTests(unittest.TestCase):
    def test_exact_name_compatible_prefecture_matches_reference_only(self):
        result = match_place("福島県 桧原湖 早稲沢エリア", [anchor()])
        self.assertEqual(result["country_code"], "JP")
        self.assertEqual(result["spatial_role"], "public_waterbody_reference_not_angler_position")
        self.assertIsNone(result["depth_context"])
        self.assertEqual(result["uncertainty_radius_m"], 5000)

    def test_unique_reviewed_name_without_prefecture_is_not_host_inference(self):
        result = match_place("桧原湖", [anchor()])
        self.assertEqual(result["status"], "matched_waterbody_reference")
        self.assertFalse(result["prefecture_explicit"])

    def test_near_upstream_multiple_and_wrong_prefecture_stay_unknown(self):
        for text in [
            "桧原湖周辺",
            "桧原湖付近",
            "桧原湖上流",
            "桧原湖/他の湖",
            "長野県桧原湖",
            "桧原湖 小野川湖",
        ]:
            result = match_place(text, [anchor()])
            self.assertEqual(result["status"], "review_unknown")
            self.assertNotIn("reference_lon_lat", result)

    def test_missing_unapproved_alias_and_shop_dont_match(self):
        for text in ["", "檜原湖", "福島店", "日本の湖"]:
            self.assertEqual(match_place(text, [anchor()])["status"], "unknown")

    def test_weekday_conflict_retains_date_but_blocks_weather_plan(self):
        self.assertEqual(parse_date("2025年2月2日(月)"), "2025-02-02")
        self.assertEqual(date_status("2025年2月2日(月)"), "calendar_weekday_conflict")
        self.assertEqual(date_status("2025年2月2日(日)"), "source_fishing_date_field")

    def test_date_fields_not_clock_or_publication_guesses(self):
        self.assertEqual(parse_date("2025年2月2日(日) 9:30〜13:00"), "2025-02-02")
        self.assertEqual(parse_date("2025.02.02"), "2025-02-02")
        self.assertIsNone(parse_date("9:30-13:00"))
        self.assertIsNone(parse_date("2025.02.30"))


if __name__ == "__main__":
    unittest.main()

"""Unrelated repeated labels do not erase independent place/date evidence."""

import unittest

from tools.bite_research.retailer_lake_matches_v2 import describe, identifier


def anchors():
    return [
        dict(
            anchor_id="JP:lake:hibara",
            aliases=["桧原湖"],
            prefecture="Fukushima",
            reference_lon_lat=[140, 37],
            within_waterbody_position_uncertainty_radius_m=5000,
            source=dict(sha256="gsi"),
            geometry=dict(sha256="geometry"),
        )
    ]


def doc(source, rows):
    if source == "kishinami":
        return "".join('<div class="co_box_s">' + k + " " + v + "</div>" for k, v in rows).encode()
    return "".join("<dt>" + k + "</dt><dd>" + v + "</dd>" for k, v in rows).encode()


class GeoV2Tests(unittest.TestCase):
    def test_repeated_catch_preserves_unique_place_date_for_both_sources(self):
        for source in ["kishinami", "bunbun"]:
            result = describe(
                source,
                doc(
                    source,
                    [
                        ("場所", "福島県 桧原湖"),
                        ("釣行日", "2025年2月2日(日)"),
                        ("釣果" if source == "kishinami" else "数", "10匹"),
                        ("釣果" if source == "kishinami" else "数", "20匹"),
                    ],
                ),
                anchors(),
            )
            self.assertTrue(result["recovered_independent_place_and_date"])
            self.assertTrue(result["use_masks"]["calendar_day_weather"])
            self.assertFalse(result["use_masks"]["independent_session_quota"])
            self.assertNotIn("10匹", str(result))
            self.assertNotIn("20匹", str(result))

    def test_repeated_place_not_arbitrarily_first_or_identical(self):
        for second in ["桧原湖", "河口湖"]:
            result = describe(
                "kishinami",
                doc(
                    "kishinami",
                    [("場所", "桧原湖"), ("場所", second), ("釣行日", "2025年2月2日(日)")],
                ),
                anchors(),
            )
            self.assertEqual(result["spatial_match"]["reason"], "repeated_fishing_place_field")
            self.assertFalse(result["use_masks"]["reviewed_lake_reference"])
            self.assertIsNone(result["source_place_sha256"])

    def test_repeated_date_and_wrong_weekday_block_weather_not_known_lake(self):
        for rows, reason in [
            (
                [("釣行日", "2025年2月2日(日)"), ("釣行日", "2025年2月3日(月)")],
                "repeated_fishing_date_field",
            ),
            ([("釣行日", "2025年2月2日(月)")], "calendar_weekday_conflict"),
        ]:
            result = describe("bunbun", doc("bunbun", [("場所", "桧原湖")] + rows), anchors())
            self.assertEqual(result["date_status"], reason)
            self.assertTrue(result["use_masks"]["reviewed_lake_reference"])
            self.assertFalse(result["use_masks"]["calendar_day_weather"])

    def test_staff_and_shop_are_not_fishing_place(self):
        result = describe(
            "kishinami",
            doc("kishinami", [("釣り人", "PRIVATE 桧原湖店"), ("釣行日", "2025年2月2日(日)")]),
            anchors(),
        )
        self.assertFalse(result["use_masks"]["reviewed_lake_reference"])
        self.assertNotIn("PRIVATE", str(result))

    def test_identity_requires_exact_original_source_url(self):
        self.assertEqual(identifier("kishinami", "https://kishinami.jp/result/result-123/"), "123")
        with self.assertRaises(ValueError):
            identifier("kishinami", "https://example.org/result/result-123/")


if __name__ == "__main__":
    unittest.main()

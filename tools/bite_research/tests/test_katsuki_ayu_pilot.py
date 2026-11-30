import unittest

from tools.bite_research.katsuki_ayu_pilot import HEADER, parse_private


def fixture(rows):
    return (
        "<p>2006 周辺河川あゆ情報</p><table>"
        + "".join(
            "<tr>" + "".join("<td>" + c + "</td>" for c in row) + "</tr>" for row in [HEADER] + rows
        )
        + "</table>"
    ).encode("cp932")


class KatsukiTests(unittest.TestCase):
    def test_private_named_actor_scope_no_identifiers_exported(self):
        raw = fixture(
            [
                [
                    "7/1",
                    "名張川",
                    "PRIVATEPOINT",
                    "9時～12時",
                    "12匹",
                    "15～20",
                    "PRIVATEADDR",
                    "PRIVATEPERSON氏",
                    "PRIVATEPROSE",
                ]
            ]
        )
        rows, audit = parse_private(raw, b"x" * 32)
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["reported_count"], 12)
        self.assertEqual(rows[0]["declared_elapsed_seconds"], 10800)
        self.assertNotIn("PRIVATE", str(rows) + str(audit))
        self.assertFalse(rows[0]["quota_eligible"])
        self.assertNotEqual(
            parse_private(raw, b"y" * 32)[0][0]["actor_hmac_private"], rows[0]["actor_hmac_private"]
        )

    def test_stages_not_two_independent_outings_or_total(self):
        rows, audit = parse_private(
            fixture(
                [
                    [
                        "6/14",
                        "名張川",
                        "",
                        "10時～12時 13時～15時",
                        "20匹 8匹",
                        "",
                        "",
                        "PERSON氏",
                        "",
                    ]
                ]
            ),
            b"x" * 32,
        )
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["reported_count_components"], [20, 8])
        self.assertIsNone(rows[0]["reported_count"])
        self.assertIsNone(rows[0]["declared_elapsed_seconds"])
        self.assertTrue(rows[0]["multiwindow_component_alignment_candidate"])

    def test_condition_note_not_personal_outing(self):
        rows, audit = parse_private(
            fixture(
                [["8/5", "名張川", "", "場所ムラ注意", "追いマズマズ。", "", "", "店舗情報", ""]]
            ),
            b"x" * 32,
        )
        self.assertEqual(rows, [])
        self.assertEqual(audit["condition_rows_with_nine_cells"], 1)

    def test_missing_date_or_endpoint_not_invented(self):
        rows, _ = parse_private(
            fixture([["", "名張川", "", "午前中", "0匹", "", "", "PERSON氏", ""]]), b"x" * 32
        )
        self.assertIsNone(rows[0]["local_date"])
        self.assertIsNone(rows[0]["declared_elapsed_seconds"])
        self.assertEqual(rows[0]["reported_count"], 0)
        self.assertFalse(rows[0]["source_conditional_candidate"])

    def test_short_private_key_rejected(self):
        with self.assertRaises(ValueError):
            parse_private(fixture([]), b"x")


if __name__ == "__main__":
    unittest.main()

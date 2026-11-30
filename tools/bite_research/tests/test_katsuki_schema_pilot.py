import unittest

from tools.bite_research.katsuki_schema_pilot import parse_private


def fixture(header, rows, year=2005):
    return (
        "<h1>"
        + str(year)
        + "あゆ情報</h1><table>"
        + "".join(
            "<tr>" + "".join("<td>" + x + "</td>" for x in row) + "</tr>" for row in [header] + rows
        )
        + "</table>"
    ).encode("cp932")


class SchemaTests(unittest.TestCase):
    def test_actor_address_reversed_and_bare_count_unit(self):
        header = [
            "日時",
            "河川",
            "場所",
            "時間",
            "釣果匹数",
            "型 cm",
            "釣り人",
            "住所",
            "状況／仕掛け",
        ]
        row = [
            "7/1",
            "名張川",
            "PRIVATEPOINT",
            "10:00~15:00",
            "12",
            "15~20",
            "PRIVATEPERSON",
            "PRIVATEADDRESS",
            "PRIVATEPROSE",
        ]
        records, audit = parse_private(fixture(header, [row, row]), 2005, b"x" * 32)
        self.assertEqual(records[0]["reported_count"], 12)
        self.assertEqual(records[0]["declared_elapsed_seconds"], 18000)
        self.assertNotIn("PRIVATE", str(records) + str(audit))
        self.assertEqual(audit["unique_source_row_reports"], 1)
        self.assertIsNotNone(records[1]["exact_source_row_duplicate_of_ordinal"])

    def test_qualifier_date_unknown_hours_retained(self):
        header = [
            "日付",
            "河川",
            "場所",
            "時間",
            "釣果 匹数",
            "型 cm",
            "住所",
            "氏名",
            "状況／仕掛け",
        ]
        rows, audit = parse_private(
            fixture(header, [["6/13 解禁", "名張川", "", "", "23", "", "", "PERSON氏", ""]], 2010),
            2010,
            b"x" * 32,
        )
        self.assertEqual(rows[0]["local_date"], "2010-06-13")
        self.assertIsNone(rows[0]["declared_elapsed_seconds"])
        self.assertEqual(rows[0]["reported_count"], 23)
        self.assertFalse(rows[0]["source_conditional_candidate"])

    def test_approx_count_and_blank_not_exact_zero(self):
        header = [
            "日付",
            "河川",
            "場所",
            "時間",
            "釣果 匹数",
            "型 cm",
            "住所",
            "氏名",
            "状況／仕掛け",
        ]
        r, _ = parse_private(
            fixture(
                header,
                [
                    ["7/1", "名張川", "", "9時~12時", "約40匹", "", "", "PERSON", ""],
                    ["7/2", "名張川", "", "9時~12時", "", "", "", "PERSON", ""],
                ],
            ),
            2005,
            b"x" * 32,
        )
        self.assertEqual(r[0]["approximate_reported_count"], 40)
        self.assertIsNone(r[0]["reported_count"])
        self.assertIsNone(r[1]["reported_count"])
        self.assertFalse(r[0]["source_conditional_candidate"])

    def test_year_proof_required(self):
        with self.assertRaises(ValueError):
            parse_private(b"<html>none</html>", 2010, b"x" * 32)


if __name__ == "__main__":
    unittest.main()

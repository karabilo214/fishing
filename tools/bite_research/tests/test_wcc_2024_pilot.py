import unittest

from tools.bite_research.wcc_2024_pilot import HEADER, mass, parse


def html(rows):
    return (
        "<table>"
        + "".join(
            "<tr>" + "".join("<td>" + x + "</td>" for x in r) + "</tr>" for r in [HEADER] + rows
        )
        + "</table>"
    ).encode()


class WccPilotTests(unittest.TestCase):
    def test_zero_score_not_zero_catch_or_party_sessions(self):
        r = parse(
            html(
                [
                    [
                        "1",
                        "10",
                        "PRIVATE A & PRIVATE B & PRIVATE C",
                        "SPONSOR",
                        "France",
                        "",
                        "",
                        "",
                        "0",
                    ]
                ]
            )
        )[0]
        self.assertTrue(r["explicit_zero_score"])
        self.assertIsNone(r["explicit_no_catch"])
        self.assertIsNone(r["whole_catch_count"])
        self.assertEqual(r["roster_separator_person_count"], 3)
        self.assertIsNone(r["country"])
        self.assertNotIn("PRIVATE", str(r))

    def test_three_slots_not_full_catch_and_blank_not_zero(self):
        rows = parse(
            html(
                [
                    ["1", "1", "A & B", "", "", "10kgs", "9kgs", "8kgs", "27"],
                    ["2", "2", "A & B", "", "", "", "", "", ""],
                ]
            )
        )
        self.assertEqual(rows[0]["displayed_positive_weight_components"], 3)
        self.assertTrue(rows[0]["component_sum_matches_score"])
        self.assertIsNone(rows[0]["whole_catch_mass_kg"])
        self.assertTrue(rows[1]["empty_score"])
        self.assertFalse(rows[1]["explicit_zero_score"])

    def test_secondary_header_ends_primary_table(self):
        rows = [
            ["1", "1", "A & B", "", "", "10kgs", "", "", "10"],
            [
                "Peg",
                "WCC Ref",
                "Name",
                "Country",
                "Sponsor",
                "Total",
                "Fish 01",
                "Fish 02",
                "Fish 03",
            ],
            ["1", "2", "A & B", "", "", "10kgs", "", "", "10"],
        ]
        self.assertEqual(len(parse(html(rows))), 1)

    def test_duplicate_primary_identity_fails(self):
        with self.assertRaises(ValueError):
            parse(
                html(
                    [
                        ["1", "1", "", "", "", "", "", "", "0"],
                        ["2", "1", "", "", "", "", "", "", "0"],
                    ]
                )
            )

    def test_no_implicit_measurements(self):
        self.assertIsNone(mass(""))
        self.assertIsNone(mass("DNF"))
        self.assertIsNone(mass("-2"))
        self.assertEqual(mass("8.2kgs"), 8.2)


if __name__ == "__main__":
    unittest.main()

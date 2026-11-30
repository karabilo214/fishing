"""Competition totals, identities and observation grain must survive source variation."""

import json
import unittest

from tools.bite_research.corpus_merge import unit
from tools.bite_research.israfish import parse

EVENT = {
    "id": "1",
    "name": "Contest",
    "start": "2026-01-25",
    "end": "2026-01-30",
    "url": "https://israfish.co.il/API/public/results_table.php?competition_id=1&lang=ru",
}


def document(*, total="0", count="0", mass="0", participant="Команда"):
    return f"""<table id="results_table"><tr><th>Место ↕</th><th>{participant}</th>
<th>Участники</th><th>Вес ↕</th><th>Рыб ↕</th></tr>
<tr><td>—</td><td><a href="/API/public/team_daily_results.php?competition_id=1&amp;unit_id=7">Private team</a></td>
<td>Private person</td><td>{mass}</td><td>{count}</td></tr>
<tr class="totals-row"><td colspan="3">ИТОГО:</td><td>{total}</td><td>{count}</td></tr></table>"""


class IsrafishTest(unittest.TestCase):
    def test_zero_is_scored_result_not_person_hours_or_independent_members(self):
        rows, audit = parse(document(), EVENT, unit)
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["kind"], "competition_team")
        self.assertEqual(rows[0]["outcomes"]["source_scored_catch"], {"count": 0, "mass_kg": 0})
        self.assertEqual(audit["explicit_zero_scored_results"], 1)
        self.assertIsNone(rows[0]["effort"])
        self.assertIsNone(rows[0]["local_date"])
        self.assertFalse(rows[0]["rate_ready"])
        self.assertEqual(rows[0]["target_taxa"], [])
        self.assertNotIn("Private", json.dumps(rows))

    def test_participant_and_exact_single_day_preserved(self):
        event = {**EVENT, "end": EVENT["start"]}
        rows, _ = parse(document(participant="Участник"), event, unit)
        self.assertEqual(rows[0]["kind"], "competition_participant")
        self.assertEqual(rows[0]["local_date"], EVENT["start"])

    def test_grams_and_control_discrepancy(self):
        rows, audit = parse(document(mass="1 500", total="1000", count="2"), EVENT, unit)
        self.assertEqual(rows[0]["outcomes"]["source_scored_catch"]["mass_kg"], 1.5)
        self.assertEqual(audit["control_flags"], ["control_mismatch_mass_kg"])
        self.assertIn("control_mismatch_mass_kg", rows[0]["flags"])

    def test_missing_is_not_zero(self):
        rows, audit = parse(document(count="—", mass="—", total="—"), EVENT, unit)
        self.assertIsNone(rows[0]["outcomes"]["source_scored_catch"]["count"])
        self.assertEqual(audit["explicit_zero_scored_results"], 0)
        self.assertEqual(len(audit["control_flags"]), 2)

    def test_missing_table_is_kept_as_unparsed_event(self):
        self.assertEqual(parse("<p>Archive</p>", EVENT, unit)[1]["records"], 0)

    def test_schema_drift_and_fractional_counts_fail(self):
        for source in (
            document(count="1.5"),
            document().replace("Вес ↕", "Unknown"),
            document().replace("competition_id=1", "competition_id=2"),
        ):
            with self.assertRaises(ValueError):
                parse(source, EVENT, unit)

    def test_duplicate_participant_does_not_multiply_catch(self):
        source = document()
        source = source.replace(
            '<tr class="totals-row">',
            source[source.index("<tr><td>—") : source.index('<tr class="totals-row">')]
            + '<tr class="totals-row">',
        )
        with self.assertRaises(ValueError):
            parse(source, EVENT, unit)


if __name__ == "__main__":
    unittest.main()

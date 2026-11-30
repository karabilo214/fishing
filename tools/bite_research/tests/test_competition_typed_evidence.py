"""Competition score/exposure units stay usable without becoming individual trips."""

import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.competition_typed_evidence import audit, qualify, source_props


def fixture():
    return {
        "grain": "competition_event_aggregate",
        "response": {
            "status": "published_competition_weight_score",
            "mass_kg": 80.0,
            "recorded_fish_count": None,
        },
        "exposure": {
            "basis": "retrospective_source_reported_event_duration",
            "reported_elapsed_seconds": 14400,
            "actual_start": None,
            "actual_end": None,
        },
        "closure": {"completed_source_supported": True},
        "unknown_covariates": {"oxygen": None, "depth": None},
    }


class CompetitionTypedEvidenceTests(unittest.TestCase):
    def test_reported_event_duration_and_mass_are_usable_without_fish_count(self):
        row = qualify(fixture())
        self.assertTrue(row["usable_event_aggregate_weight_per_source_reported_duration"])
        self.assertEqual(row["published_score_mass_kg_per_reported_event_hour"], 20)
        self.assertFalse(row["usable_team_event_weight_per_source_reported_clock"])
        self.assertIsNone(row["exposure"]["actual_start"])
        self.assertFalse(row["reported_clock_is_net_active_effort"])
        self.assertEqual(row["quota_added"], 0)

    def test_team_source_confirmed_clock_not_divided_into_members(self):
        row = fixture()
        row["grain"] = "team_event"
        row["exposure"]["basis"] = "source_confirmed_completed_official_clock"
        row["allowed_team_size_range"] = [1, 4]
        result = qualify(row)
        self.assertTrue(result["usable_team_event_weight_per_source_reported_clock"])
        self.assertEqual(result["published_score_mass_kg_per_reported_event_hour"], 20)
        self.assertFalse(result["usable_participant_event_weight_per_source_reported_clock"])

    def test_finished_event_with_planned_schedule_does_not_prove_elapsed(self):
        row = fixture()
        row["grain"] = "team_event"
        row["exposure"] = {
            "basis": "planned_schedule_only",
            "reported_elapsed_seconds": None,
            "planned_seconds_not_actual_exposure": 100800,
        }
        result = qualify(row)
        self.assertTrue(result["outcome_usable_as_published_weight_score"])
        self.assertFalse(result["usable_team_event_weight_per_source_reported_clock"])
        self.assertIsNone(result["published_score_mass_kg_per_reported_event_hour"])
        row["exposure"]["reported_elapsed_seconds"] = 100800
        with self.assertRaises(ValueError):
            qualify(row)

    def test_dnw_unknown_is_retained_not_zero(self):
        row = fixture()
        row["response"] = {"status": "did_not_weigh_unknown_catch", "mass_kg": None}
        self.assertFalse(qualify(row)["outcome_usable_as_published_weight_score"])
        row["response"]["mass_kg"] = 0
        with self.assertRaises(ValueError):
            qualify(row)

    def test_explicit_scored_zero_is_zero_score_not_zero_bites(self):
        row = fixture()
        row["response"]["mass_kg"] = 0
        result = qualify(row)
        self.assertEqual(result["published_score_mass_kg_per_reported_event_hour"], 0)
        self.assertFalse(result["binary_bite_probability_supported"])
        self.assertFalse(result["fish_count_inferred_from_mass"])

    def test_missing_closure_does_not_erase_weight_but_blocks_closed_rate(self):
        row = fixture()
        row["closure"]["completed_source_supported"] = False
        result = qualify(row)
        self.assertTrue(result["outcome_usable_as_published_weight_score"])
        self.assertFalse(result["usable_event_aggregate_weight_per_source_reported_duration"])

    def test_public_properties_are_extracted_without_personnel_endpoints(self):
        props = {
            "initialTournament": {"status": "FINISHED"},
            "regulations": {"tournamentStartAt": "2026-11-14T08:00:00Z"},
            "slug": "synthetic",
        }
        line = "2e:" + json.dumps(["$", "$Ltest", None, props]) + "\n"
        html = "<script>self.__next_f.push(" + json.dumps([1, line]) + ")</script>"
        self.assertEqual(source_props(html), props)
        with self.assertRaises(ValueError):
            source_props(html + html)
        with self.assertRaises(ValueError):
            source_props("<html>no public props</html>")

    def test_source_byte_mutation_fails_before_any_cohort_load(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            data = root / "different_data_root"
            data.mkdir()
            (data / "fixture.html").write_bytes(b"changed")
            review = {
                "public_dependency_pins": [],
                "assets": [
                    {
                        "path": "research-data/fixture.html",
                        "bytes": 4,
                        "sha256": hashlib.sha256(b"good").hexdigest(),
                    }
                ],
            }
            with self.assertRaisesRegex(ValueError, "Pinned competition source changed"):
                audit(root, data, review)
            unsafe = copy.deepcopy(review)
            unsafe["assets"][0]["path"] = "research-data/../fixture.html"
            with self.assertRaisesRegex(ValueError, "Unsafe"):
                audit(root, data, unsafe)

    def test_invalid_numbers_do_not_create_denominators(self):
        for mass in [-1, float("nan"), True]:
            row = fixture()
            row["response"]["mass_kg"] = mass
            with self.assertRaises(ValueError):
                qualify(row)
        for duration in [-1, 0, float("nan"), True]:
            row = fixture()
            row["exposure"]["reported_elapsed_seconds"] = duration
            with self.assertRaises(ValueError):
                qualify(row)


if __name__ == "__main__":
    unittest.main()

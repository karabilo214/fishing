"""The unified schema keeps zeros, effort provenance and evidence kinds apart."""

import unittest

from tools.bite_research.discovery.schema import (
    Covariate,
    Observation,
    modelling_exposure,
    observation_id,
)


def session(**overrides):
    values = {
        "source_id": "s",
        "source_key": "1",
        "evidence_kind": "angling_session",
        "scientific_name": "Esox lucius",
        "country": "FI",
        "waterbody_key": "s:lake",
        "method": "rod_and_line",
        "catch_count": 0,
        "effort": 3600.0,
        "effort_unit": "seconds",
        "effort_basis": "row_measured",
    }
    values.update(overrides)
    return Observation(**values)


class SchemaTest(unittest.TestCase):
    def test_zero_catch_is_kept_and_flagged(self):
        o = session()
        self.assertEqual(o.catch_count, 0)
        self.assertTrue(o.zero_catch)
        self.assertEqual(o.to_dict()["catch_count"], 0)

    def test_angling_session_requires_count(self):
        with self.assertRaises(ValueError):
            session(catch_count=None)

    def test_presence_carries_no_count_or_effort(self):
        with self.assertRaises(ValueError):
            session(evidence_kind="presence", method="unspecified")
        presence = session(
            evidence_kind="presence",
            method="unspecified",
            catch_count=None,
            effort=None,
            effort_unit=None,
            effort_basis="none",
        )
        self.assertIsNone(presence.zero_catch)

    def test_population_survey_cannot_use_angling_method(self):
        with self.assertRaises(ValueError):
            session(evidence_kind="population_survey")

    def test_effort_basis_and_unit_are_consistent(self):
        with self.assertRaises(ValueError):
            session(effort=None)
        with self.assertRaises(ValueError):
            session(effort=0.0)
        with self.assertRaises(ValueError):
            session(effort_basis="none")

    def test_only_row_measured_unblocked_effort_is_an_offset(self):
        self.assertEqual(modelling_exposure(session()), 3600.0)
        self.assertIsNone(modelling_exposure(session(effort_basis="protocol_declared")))
        self.assertIsNone(modelling_exposure(session(effort_basis="unresolved")))
        self.assertIsNone(modelling_exposure(session(blockers=("effort_denominator_unresolved",))))

    def test_coordinates_need_status_and_range(self):
        with self.assertRaises(ValueError):
            session(latitude=61.0)
        with self.assertRaises(ValueError):
            session(latitude=61.0, longitude=25.0)
        with self.assertRaises(ValueError):
            session(latitude=95.0, longitude=25.0, location_status="source_coordinates")
        ok = session(latitude=61.0, longitude=25.0, location_status="source_coordinates")
        self.assertEqual(ok.latitude, 61.0)

    def test_clock_interval_validated(self):
        with self.assertRaises(ValueError):
            session(local_start_minute=600)
        with self.assertRaises(ValueError):
            session(local_start_minute=600, local_end_minute=500)

    def test_covariate_requires_unit_status_and_provenance(self):
        with self.assertRaises(ValueError):
            Covariate(1.0, None, "measured", "x")
        with self.assertRaises(ValueError):
            Covariate(1.0, "K", "guessed", "x")
        with self.assertRaises(ValueError):
            Covariate(float("nan"), "K", "measured", "x")
        with self.assertRaises(ValueError):
            Covariate(1.0, "K", "measured", "")

    def test_identifier_is_deterministic(self):
        self.assertEqual(session().observation_id, observation_id("s", "1"))
        self.assertNotEqual(session().observation_id, session(source_key="2").observation_id)

    def test_boolean_is_not_a_count(self):
        with self.assertRaises(ValueError):
            session(catch_count=True)


if __name__ == "__main__":
    unittest.main()

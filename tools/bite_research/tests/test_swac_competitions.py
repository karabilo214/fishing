"""Source score units and missing weigh-ins cannot become fish counts or whole zeros."""

import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.swac_competitions import load_batch, participant_hash, sha, weight


class ScoreTests(unittest.TestCase):
    def test_dot_separates_pounds_ounces_not_decimal_pounds(self):
        self.assertAlmostEqual(weight("6.10")["score_mass_kg"], (6 + 10 / 16) * 0.45359237)
        self.assertAlmostEqual(weight("6.2")["score_mass_kg"], (6 + 2 / 16) * 0.45359237)
        self.assertNotAlmostEqual(weight("6.10")["score_mass_kg"], 6.10 * 0.45359237)

    def test_dnw_and_blank_are_unknown_never_zero(self):
        for value in ["DNW", ""]:
            self.assertIsNone(weight(value)["score_mass_kg"])
            self.assertFalse(weight(value)["explicit_zero_score"])
        self.assertTrue(weight("0.00")["explicit_zero_score"])
        self.assertNotIn("fish_count", weight("0.00"))

    def test_invalid_ounce_or_ambiguous_unit_requires_review(self):
        for value in ["3.16", "3.20", "3", "1,20", "3.003", "-1.00"]:
            with self.assertRaises(ValueError):
                weight(value)

    def test_names_are_keyed_pseudonyms_not_public_plaintext_or_unsalted_hash(self):
        a = participant_hash("Example Person", b"a" * 32)
        self.assertEqual(a, participant_hash(" EXAMPLE  PERSON ", b"a" * 32))
        self.assertNotEqual(a, participant_hash("Example Person", b"b" * 32))
        self.assertNotIn("Example", a)


class PilotLoaderTests(unittest.TestCase):
    def fixture(self, root):
        salt = b"s" * 32
        (root / "participant-salt.bin").write_bytes(salt)
        private = dict(row_ordinal=1, reported_name="PRIVATE NAME", peg=2, source_weight="6.10")
        manual = dict(events=[dict(event_id="event", rows=[private])])
        raw = json.dumps(manual).encode()
        (root / "manual-transcription.json").write_bytes(raw)
        assets = []
        for name, kind, data in [
            ("sheet.jpg", "results_sheet", b"\xff\xd8synthetic"),
            ("event.html", "reused_primary_event", b"primary"),
        ]:
            (root / name).write_bytes(data)
            assets.append(dict(path=name, kind=kind, bytes=len(data), sha256=sha(data)))
        public = {k: v for k, v in private.items() if k != "reported_name"}
        public["reported_participant_sha256"] = participant_hash(private["reported_name"], salt)
        event = dict(
            event_id="event",
            local_date="2026-05-17",
            printed_source_date="17-5-26",
            rows=[public],
            declared_participants=1,
            excluded_rows=[],
            waterbody_source_label="Source lake",
            sheet_asset="sheet.jpg",
            event_asset="event.html",
            source_broad_scoring_rule=None,
        )
        return dict(
            assets=assets,
            manual_transcription_sha256=sha(raw),
            participant_salt_sha256=sha(salt),
            events=[event],
            protocol_review={"historical_applicability": False},
        )

    def test_private_name_not_exported_and_missing_effort_keeps_score(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            catalogue = self.fixture(root)
            rows, audit, _ = load_batch(root, catalogue=catalogue)
            self.assertEqual(len(rows), 1)
            self.assertEqual(rows[0]["kind"], "competition_participant_day")
            self.assertIsNone(rows[0]["effort"])
            self.assertIsNotNone(
                rows[0]["outcomes"]["reported_competition_weight"]["score_mass_kg"]
            )
            self.assertNotIn("PRIVATE", str(rows))
            self.assertEqual(audit["quota_added"], 0)
            self.assertEqual(rows[0]["target_taxa"], [])

    def test_reused_asset_resolves_against_explicit_data_root(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            raw = base / "pilot"
            raw.mkdir()
            catalogue = self.fixture(raw)
            other_data = base / "external-data"
            target = other_data / "shared/event.html"
            target.parent.mkdir(parents=True)
            (raw / "event.html").replace(target)
            reused = "research-data/shared/event.html"
            catalogue["assets"][1]["path"] = reused
            catalogue["events"][0]["event_asset"] = reused
            rows, _, _ = load_batch(
                raw, catalogue=catalogue, repo_root=base / "empty-repo", data_root=other_data
            )
            self.assertEqual(len(rows), 1)
            self.assertEqual(rows[0]["kind"], "competition_participant_day")

    def test_changed_image_transcription_or_salt_stops_import(self):
        for file in ["sheet.jpg", "manual-transcription.json", "participant-salt.bin"]:
            with self.subTest(file=file), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                catalogue = self.fixture(root)
                (root / file).write_bytes(b"changed")
                with self.assertRaises(ValueError):
                    load_batch(root, catalogue=catalogue)


if __name__ == "__main__":
    unittest.main()


class VenueCountryTests(unittest.TestCase):
    def fixture(self, root):
        folder = root / "data" / "venues"
        folder.mkdir(parents=True)
        (folder / "official.html").write_bytes(b"Official public venue")
        review = dict(
            raw_root="research-data/venues",
            assets=[dict(path="official.html", bytes=21, sha256=sha(b"Official public venue"))],
            matches=[
                dict(
                    event_id="event",
                    source_field="Named lake",
                    event_html_sha256="source-event",
                    country="GB",
                    region="Eurasia",
                    proof_asset="official.html",
                )
            ],
        )
        record = dict(
            source_id="swac_match_pilot",
            country=None,
            region="Unresolved",
            effort=None,
            outcomes={"score": None},
            context=dict(
                source_event_cluster="event",
                waterbody_source_label="Named lake",
                source_event_sha256="source-event",
            ),
        )
        return review, record

    def test_exact_official_venue_country_without_position_effort_or_zero(self):
        from tools.bite_research.swac_competitions import attach_venue_country

        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            review, record = self.fixture(root)
            result = attach_venue_country([record], root, data_root=root / "data", review=review)
            self.assertEqual(result["confirmed_existing_entries"], 1)
            self.assertEqual(record["country"], "GB")
            self.assertEqual(record["region"], "Eurasia")
            self.assertIsNone(record["effort"])
            self.assertEqual(record["outcomes"], {"score": None})
            self.assertNotIn("coordinates", record["context"])
            attach_venue_country([record], root, data_root=root / "data", review=review)

    def test_changed_raw_evidence_fails_before_mutation(self):
        import copy

        from tools.bite_research.swac_competitions import attach_venue_country

        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            review, record = self.fixture(root)
            before = copy.deepcopy(record)
            (root / "data/venues/official.html").write_bytes(b"changed")
            with self.assertRaises(ValueError):
                attach_venue_country([record], root, data_root=root / "data", review=review)
            self.assertEqual(record, before)

    def test_late_source_conflict_is_atomic_and_foreign_rows_untouched(self):
        import copy

        from tools.bite_research.swac_competitions import attach_venue_country

        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            review, record = self.fixture(root)
            conflict = copy.deepcopy(record)
            conflict["context"]["source_event_sha256"] = "other"
            records = [record, conflict]
            before = copy.deepcopy(records)
            with self.assertRaises(ValueError):
                attach_venue_country(records, root, data_root=root / "data", review=review)
            self.assertEqual(records, before)
            foreign = {"source_id": "other"}
            attach_venue_country([foreign], root, data_root=root / "data", review=review)
            self.assertEqual(foreign, {"source_id": "other"})

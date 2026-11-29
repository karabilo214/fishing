"""Evidence cards keep species, activities, groundings and unknown effects separate."""

import json
import sqlite3
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

from tools.bite_research.collect import Store
from tools.bite_research.pilot import (
    FACTORS,
    build_card,
    factor_card,
    gaps_for,
    generate_pilot,
    import_notes,
)


def taxon():
    return {
        "id": "uuid",
        "scientific_name": "Sander lucioperca",
        "extinct": None,
        "source_records": [{"provider": "fishbase", "taxon_id": "fishbase:360"}],
    }


def note(quote="Spawns at dawn and at night."):
    return {
        "factor": "spawning",
        "attribute": "spawning_dawn_night",
        "activity_kind": "spawning",
        "life_stage": "adult",
        "summary_ru": "Рассвет и ночь относятся к нересту.",
        "quote": quote,
        "references": [59043],
    }


class PilotTests(unittest.TestCase):
    def test_notes_are_grounded_idempotent_and_do_not_persist_supporting_text(self):
        text = "Spawns at dawn and at night. (Ref. 59043)."
        with tempfile.TemporaryDirectory() as directory:
            store = Store(Path(directory) / "data.sqlite")
            try:
                for _ in range(2):
                    import_notes(
                        store, taxon(), text, [note()], "https://example.org/archive", "a" * 64
                    )
                rows = store.db.execute(
                    "SELECT payload FROM records WHERE kind='pilot_note'"
                ).fetchall()
                self.assertEqual(len(rows), 1)
                payload = json.loads(rows[0][0])
                self.assertNotIn(text, rows[0][0])
                self.assertNotIn("Spawns at dawn", rows[0][0])
                self.assertEqual(payload["activity_kind"], "spawning")
                self.assertFalse(payload["eligible_for_index"])
                self.assertIsNone(payload["index_delta"])
                with self.assertRaises(ValueError):
                    import_notes(
                        store,
                        taxon(),
                        text,
                        [note("This is a quote from another species.")],
                        "https://example.org/archive",
                        "a" * 64,
                    )
                self.assertEqual(store.db.execute("SELECT COUNT(*) FROM records").fetchone()[0], 1)
            finally:
                store.close()

    def test_incidental_numbers_do_not_validate_a_reference(self):
        with tempfile.TemporaryDirectory() as directory:
            store = Store(Path(directory) / "data.sqlite")
            try:
                with self.assertRaises(ValueError):
                    import_notes(
                        store,
                        taxon(),
                        "Spawns at dawn and at night. Population 59043.",
                        [note()],
                        "https://example.org/archive",
                        "a" * 64,
                    )
            finally:
                store.close()

    def test_night_spawning_cannot_count_as_night_feeding_or_daily_activity_evidence(self):
        source = {**note(), "note_id": "note"}
        daily = factor_card("daily_activity", [], [], [source])
        spawning = factor_card("spawning", [], [], [source])
        self.assertEqual(daily["evidence_status"], "no_evidence_in_loaded_materials")
        self.assertEqual(spawning["evidence_status"], "biological_proxy_requires_review")
        self.assertFalse(spawning["direct_catch_effect_verified"])

    def test_oxygen_consumption_is_not_dissolved_oxygen_concentration_evidence(self):
        raw = {"source_table": "oxygen", "record_id": "row", "values": {"OxygenCons": 200}}
        self.assertEqual(
            factor_card("dissolved_oxygen", [], [raw], [])["evidence_status"],
            "no_evidence_in_loaded_materials",
        )
        raw["values"]["Oxygenmgl"] = 0
        self.assertEqual(factor_card("dissolved_oxygen", [], [raw], [])["fact_ids"], ["row"])

    def test_gaps_are_species_specific_and_missing_evidence_is_not_a_negative_effect(self):
        card = build_card(
            taxon(), {"scientific_name": "Sander lucioperca", "label_ru": "Судак"}, [], [], []
        )
        gaps = gaps_for([card])
        self.assertEqual(len(gaps), len(FACTORS))
        self.assertTrue(all('"Sander lucioperca"' in row["query"] for row in gaps))
        self.assertTrue(all(f["direction_for_index"] == "not_established" for f in card["factors"]))
        self.assertTrue(all(f["index_delta"] is None for f in card["factors"]))

    def test_generator_rejects_stale_audit_and_never_overwrites_prior_cards_on_failure(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            store = Store(root / "raw.sqlite")
            args = SimpleNamespace(
                catalog=root / "catalog.sqlite",
                audit=root / "audit.sqlite",
                output_dir=root / "cards",
                pilot_file=root / "pilot.json",
            )
            args.pilot_file.write_text(
                json.dumps([{"scientific_name": "Sander lucioperca", "label_ru": "Судак"}])
            )
            with sqlite3.connect(args.catalog) as db:
                db.execute("CREATE TABLE species (scientific_name TEXT,payload TEXT)")
                db.execute(
                    "INSERT INTO species VALUES (?,?)", ("Sander lucioperca", json.dumps(taxon()))
                )
            with sqlite3.connect(args.audit) as db:
                db.execute(
                    "CREATE TABLE normalized_facts (source_record_id TEXT,species_id TEXT,payload TEXT)"
                )
                db.execute(
                    "CREATE TABLE biological_candidates (id TEXT,species_id TEXT,payload TEXT)"
                )
            try:
                result = generate_pilot(store, args)
                self.assertEqual(result["species"], 1)
                queue = json.loads((args.output_dir / "pilot-evidence-gaps.json").read_text())
                self.assertEqual(queue["queries_executed"], 0)
                self.assertEqual(len(queue["shared_queries"]), len(FACTORS))
                output = args.output_dir / "pilot-fish-cards.json"
                original = output.read_bytes()
                with sqlite3.connect(args.audit) as db:
                    db.execute(
                        "INSERT INTO normalized_facts VALUES (?,?,?)",
                        ("stale", "uuid", json.dumps({"provenance": {"asset_sha256": "old"}})),
                    )
                with self.assertRaises(ValueError):
                    generate_pilot(store, args)
                self.assertEqual(output.read_bytes(), original)
            finally:
                store.close()

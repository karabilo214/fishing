"""Offline contracts for source-scoped species snapshots and isolated CLI extraction."""

import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from tools.bite_research.collect import Store
from tools.bite_research.extractor import CodexClient
from tools.bite_research.species import (
    collect_col_base,
    collect_species,
    fishbase_record,
    names_from_args,
    snapshot,
    species_catalog,
)

NAME = "Scardinius erythrophthalmus"


class SpeciesTests(unittest.TestCase):
    def test_names_are_deduplicated_and_reject_commands_and_common_names(self):
        self.assertEqual(
            names_from_args(SimpleNamespace(name=[NAME, NAME], names_file=None)), [NAME]
        )
        for name in ("краснопёрка", "Scardinius; rm", "Scardinius sp."):
            with self.assertRaises(ValueError):
                names_from_args(SimpleNamespace(name=[name], names_file=None))

    def test_fuzzy_or_higher_rank_gbif_matches_cannot_become_species(self):
        item = {"usageKey": 1, "canonicalName": NAME, "rank": "SPECIES", "matchType": "FUZZY"}
        self.assertIsNone(snapshot("gbif", NAME, item))
        item.update(matchType="EXACT", rank="GENUS")
        self.assertIsNone(snapshot("gbif", NAME, item))

    def test_synonym_preserves_provider_accepted_id_without_silent_merge(self):
        record = snapshot(
            "gbif",
            NAME,
            {
                "usageKey": 1,
                "canonicalName": NAME,
                "rank": "SPECIES",
                "matchType": "EXACT",
                "status": "SYNONYM",
                "acceptedUsageKey": 2,
                "acceptedScientificName": "Other name",
            },
        )
        self.assertEqual(record["taxon_id"], "gbif:1")
        self.assertEqual(record["accepted_provider_id"], "2")
        self.assertFalse(record["eligible_for_production"])
        self.assertIsNone(record["environment"])

    def test_fishbase_keeps_zero_unknown_reference_and_original_measurement_types(self):
        record = fishbase_record(
            {
                "SpecCode": 1,
                "Genus": "Scardinius",
                "Species": "erythrophthalmus",
                "Fresh": 1,
                "Saltwater": 0,
                "DepthRangeShallow": 0,
                "DepthRangeRef": 123,
                "Length": 50,
                "LTypeMaxM": "TL",
                "Comments": "Full text must not persist",
                "Expert": "Person must not persist",
            },
            "26.06",
        )
        self.assertEqual(
            record["environment"], {"freshwater": True, "marine": False, "brackish": None}
        )
        self.assertEqual(record["biological_traits"][0]["source_value"], 0)
        self.assertEqual(record["biological_traits"][0]["reference_id"], 123)
        self.assertIsNone(record["biological_traits"][0]["unit"])
        self.assertEqual(record["measurement_types"]["LTypeMaxM"], "TL")
        self.assertNotIn("must not persist", json.dumps(record))
        self.assertFalse(record["eligible_for_production"])
        self.assertIsNone(fishbase_record({"SpecCode": 1}, "26.06"))

    def test_source_revisions_replace_rows_and_catalog_reports_family_conflict(self):
        class Http:
            def get(self, url, *args):
                if "gbif" in url:
                    return json.dumps(
                        {
                            "usageKey": 1,
                            "canonicalName": NAME,
                            "rank": "SPECIES",
                            "matchType": "EXACT",
                            "status": "ACCEPTED",
                            "family": "Cyprinidae",
                        }
                    ).encode()
                return json.dumps(
                    [
                        {
                            "AphiaID": 2,
                            "scientificname": NAME,
                            "rank": "Species",
                            "status": "accepted",
                            "family": "Leuciscidae",
                        }
                    ]
                ).encode()

        with tempfile.TemporaryDirectory() as directory:
            store = Store(Path(directory) / "species.sqlite")
            try:
                for _ in range(2):
                    collect_species(store, Http(), [NAME], ["gbif", "worms"], refresh=True)
                catalog = species_catalog(store)
                self.assertEqual(len(catalog["species"]), 1)
                self.assertEqual(len(catalog["species"][0]["source_records"]), 2)
                self.assertEqual(catalog["species"][0]["conflicts"], ["family"])
            finally:
                store.close()

    def test_col_pins_resolved_dataset_and_omits_people(self):
        calls = []

        class Http:
            def get(self, url, *args):
                calls.append(url)
                if url.endswith("/3LR"):
                    return b'{"key":317005}'
                return json.dumps(
                    {
                        "total": 1,
                        "result": [
                            {
                                "usage": {
                                    "id": "abc",
                                    "name": {"scientificName": NAME, "rank": "species"},
                                    "status": "accepted",
                                    "createdBy": "private",
                                    "scrutinizer": "Person",
                                }
                            }
                        ],
                    }
                ).encode()

        with tempfile.TemporaryDirectory() as directory:
            store = Store(Path(directory) / "species.sqlite")
            try:
                collect_species(store, Http(), [NAME], ["col"])
                record = species_catalog(store)["species"][0]["source_records"][0]
                self.assertEqual(record["provider_version"], "317005")
                self.assertIn("/317005/", calls[1])
                self.assertNotIn("private", json.dumps(record))
            finally:
                store.close()

    def test_open_foundation_pages_without_fishbase_names_and_resumes_from_checkpoints(self):
        calls = []

        class Http:
            def get(self, url, *args):
                calls.append(url)
                if url.endswith("/3LR"):
                    return b'{"key":317005,"license":"cc by","title":"Catalogue of Life"}'
                if "q=Actinistia" in url:
                    return json.dumps(
                        {
                            "result": [
                                {
                                    "id": "root",
                                    "usage": {
                                        "status": "accepted",
                                        "name": {"scientificName": "Actinistia"},
                                    },
                                }
                            ]
                        }
                    ).encode()
                index = 1 if "offset=0" in url else 2
                return json.dumps(
                    {
                        "total": 2,
                        "last": index == 2,
                        "result": [
                            {
                                "id": str(index),
                                "classification": [
                                    {"id": "root", "rank": "class", "name": "Actinistia"}
                                ],
                                "usage": {
                                    "id": str(index),
                                    "status": "accepted",
                                    "name": {
                                        "scientificName": "Latimeria "
                                        + ("chalumnae" if index == 1 else "menadoensis"),
                                        "rank": "species",
                                    },
                                    "extinct": False,
                                },
                            }
                        ],
                    }
                ).encode()

        with tempfile.TemporaryDirectory() as directory:
            store = Store(Path(directory) / "open.sqlite")
            try:
                first = collect_col_base(store, Http(), "3LR", 2, 1, ["Actinistia"])
                self.assertTrue(first[0]["complete"])
                calls.clear()
                self.assertEqual(
                    collect_col_base(store, Http(), "3LR", 2, 1, ["Actinistia"]), first
                )
                self.assertEqual(
                    len(calls), 2
                )  # Release and root metadata; no species page requests.
                report = species_catalog(store)
                self.assertEqual(len(report["species"]), 2)
                record = report["species"][0]["source_records"][0]
                self.assertEqual(record["dataset_license"], "cc by")
                self.assertFalse(record["extinct"])
                self.assertIn("sha256", record["provenance"])
                self.assertNotIn("fishbase", json.dumps(report).lower())
            finally:
                store.close()

    def test_open_foundation_rejects_noncommercial_or_unknown_license(self):
        class Http:
            def get(self, url, *args):
                return b'{"key":317005,"license":"cc by nc"}'

        with tempfile.TemporaryDirectory() as directory:
            store = Store(Path(directory) / "open.sqlite")
            try:
                with self.assertRaises(ValueError):
                    collect_col_base(store, Http(), "3LR", 2, 1, ["Actinistia"])
                self.assertEqual(store.db.execute("SELECT COUNT(*) FROM records").fetchone()[0], 0)
            finally:
                store.close()


class CodexTests(unittest.TestCase):
    @patch("tools.bite_research.extractor.shutil.which", return_value="/usr/bin/codex")
    def test_cli_is_ephemeral_read_only_and_does_not_inherit_api_keys(self, _which):
        directories = []

        def run(command, **options):
            directories.append(options["cwd"])
            self.assertIn("--ephemeral", command)
            self.assertIn("--ignore-user-config", command)
            self.assertIn("read-only", command)
            self.assertEqual(command[-1], "-")
            self.assertNotIn("OPENAI_API_KEY", options["env"])
            self.assertNotIn("FISHTACTIX_RESEARCH_API_KEY", options["env"])
            self.assertNotIn("untrusted source", " ".join(command))
            self.assertIn("untrusted source", options["input"])
            path = Path(command[command.index("--output-last-message") + 1])
            path.write_text('{"claims":[]}')
            return SimpleNamespace(returncode=0)

        with patch.dict(
            os.environ, {"OPENAI_API_KEY": "test", "FISHTACTIX_RESEARCH_API_KEY": "test"}
        ):
            self.assertEqual(
                CodexClient(runner=run).complete("untrusted source", 8000), ({"claims": []}, {})
            )
        self.assertFalse(Path(directories[0]).exists())

    @patch("tools.bite_research.extractor.shutil.which", return_value="/usr/bin/codex")
    def test_cli_usage_comes_only_from_completed_turn_events(self, _which):
        def run(command, **options):
            self.assertIn("--json", command)
            options["stdout"].write(
                json.dumps(
                    {
                        "type": "item.completed",
                        "item": {"text": "text must not escape the temporary event file"},
                    }
                )
                + "\n"
            )
            options["stdout"].write(
                json.dumps(
                    {
                        "type": "turn.completed",
                        "usage": {
                            "input_tokens": 100,
                            "cached_input_tokens": 80,
                            "output_tokens": 10,
                        },
                    }
                )
                + "\n"
            )
            Path(command[command.index("--output-last-message") + 1]).write_text('{"claims":[]}')
            return SimpleNamespace(returncode=0)

        result, usage = CodexClient(runner=run).complete("source", 8000)
        self.assertEqual(result, {"claims": []})
        self.assertEqual(
            usage,
            {
                "input_tokens": 100,
                "cached_input_tokens": 80,
                "output_tokens": 10,
                "total_tokens": 110,
            },
        )

    @patch("tools.bite_research.extractor.shutil.which", return_value="/usr/bin/codex")
    def test_timeout_or_nonzero_exit_never_retries(self, _which):
        for failure in ("timeout", "nonzero"):
            calls = []

            def run(command, failure=failure, calls=calls, **options):
                calls.append(command)
                if failure == "timeout":
                    raise subprocess.TimeoutExpired(command, 1)
                return SimpleNamespace(returncode=1)

            with self.assertRaises(ValueError):
                CodexClient(runner=run).complete("source", 8000)
            self.assertEqual(len(calls), 1)

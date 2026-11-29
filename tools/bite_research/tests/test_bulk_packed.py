"""Regression contracts for low-cost collection, independent packs, and bounded execution."""

import json
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

from tools.bite_research.bulk import diet_parent_index, normalize_table
from tools.bite_research.collect import Store, validate_claim
from tools.bite_research.packed import execute_packs, make_plan, save_pack


def material(identifier, text="Feeds at night."):
    return {
        "fishbase_id": identifier,
        "scientific_name": "Fish " + identifier,
        "species_id": "species-" + identifier,
        "text": "Scientific name: Fish. Taxonomic identifier: fishbase:"
        + identifier
        + ". Biology: "
        + text,
    }


def claim(identifier, quote):
    return {
        "species_id": "fishbase:" + identifier,
        "species_label": "Fish",
        "region": "unknown",
        "water_type": "freshwater",
        "when": {"field": "habitat", "operator": "eq", "value": "lake"},
        "effects": [{"target": "habitat_suitability", "direction": "increase"}],
        "evidence_status": "reported_observation",
        "unresolved_terms": [],
        "quote": quote,
    }


class BulkTests(unittest.TestCase):
    def test_source_fields_keep_context_zero_and_references_but_exclude_people_and_text(self):
        row = {
            "autoctr": 7,
            "SpecCode": 1,
            "StockCode": 8,
            "C_Code": "276",
            "SpawningRefNo": 99,
            "Jan": 0,
            "Feb": None,
            "TempLow": 12,
            "TempHigh": 16,
            "Expert": "private",
            "AddInfos": "full text",
            "Entered": 42,
        }
        records, stats = normalize_table("spawning", [row, row], {"1": "uuid"})
        fact = records[0][2]
        self.assertEqual(stats["records"], 1)
        self.assertEqual(stats["exact_duplicate_rows"], 1)
        self.assertEqual(fact["values"]["Jan"], 0)
        self.assertNotIn("Feb", fact["values"])
        self.assertEqual(fact["context"]["StockCode"], 8)
        self.assertEqual(fact["references"]["SpawningRefNo"], 99)
        self.assertNotIn("private", json.dumps(fact))
        self.assertNotIn("full text", json.dumps(fact))
        self.assertFalse(fact["eligible_for_index"])
        self.assertIsNone(fact["index_delta"])

    def test_diet_items_use_parent_subject_and_never_prey_species(self):
        parents = {"5": {"DietCode": 5, "Speccode": 1, "C_Code": "276", "DietRefNo": 9}}
        rows = [{"autoctr": 2, "DietCode": 5, "DietSpeccode": 99, "DietPercent": 25}]
        records, stats = normalize_table(
            "diet_items", rows, {"1": "subject", "99": "prey"}, parents
        )
        self.assertEqual(records[0][2]["species_id"], "subject")
        self.assertEqual(records[0][2]["values"]["DietSpeccode"], 99)
        self.assertEqual(records[0][2]["references"]["DietRefNo"], 9)
        self.assertEqual(stats["missing_diet_parent"], 0)
        records, stats = normalize_table("diet_items", rows, {"1": "subject"})
        self.assertEqual(records, [])
        self.assertEqual(stats["missing_diet_parent"], 1)

    def test_ambiguous_diet_ids_are_blocked_and_invalid_fields_are_flagged(self):
        parents = diet_parent_index(
            [{"DietCode": 141, "Speccode": 31}, {"DietCode": 141, "Speccode": 258}]
        )
        records, stats = normalize_table(
            "diet_items",
            [{"DietCode": 141, "DietPercent": 50}],
            {"31": "one", "258": "two"},
            parents,
        )
        self.assertEqual(records, [])
        self.assertEqual(stats["ambiguous_diet_parent"], 1)
        records, stats = normalize_table(
            "oxygen", [{"SpecCode": 31, "Oxygen": float("nan"), "Temp": 12}], {"31": "one"}
        )
        self.assertEqual(records[0][2]["values"], {"Temp": 12})
        self.assertEqual(stats["rows_with_invalid_fields"], 1)
        self.assertEqual(records[0][2]["quality_flags"][0]["field"], "Oxygen")

    def test_separate_studies_are_not_averaged_or_collapsed_and_unmapped_species_are_excluded(self):
        rows = [
            {"autoctr": 1, "SpecCode": 1, "TempLow": 12},
            {"autoctr": 2, "SpecCode": 1, "TempLow": 12},
            {"autoctr": 3, "SpecCode": 99, "TempLow": 12},
        ]
        records, stats = normalize_table("spawning", rows, {"1": "uuid"})
        self.assertEqual(len(records), 2)
        self.assertEqual(stats["unmapped_species"], 1)


class PackedTests(unittest.TestCase):
    def test_plan_reuses_validated_empty_results_and_does_not_share_claims_across_species(self):
        with tempfile.TemporaryDirectory() as directory:
            store = Store(Path(directory) / "data.sqlite")
            source = {
                "id": "fishbase_biology",
                "category": "scientific_publication",
                "url": "https://www.fishbase.se/",
                "rights": "permission",
                "version": "26.06",
            }
            try:
                cached = material("1")
                store.replace_asset(
                    source,
                    "https://www.fishbase.se/summary/1#extraction=old",
                    cached["text"].encode(),
                    [],
                )
                packs, report = make_plan(
                    store,
                    [cached, material("2"), material("2"), material("3", "Identification only.")],
                    "26.06",
                    10,
                    12000,
                )
                self.assertEqual(report["reused"], 1)
                self.assertEqual(report["duplicate_materials"], 1)
                self.assertEqual(report["deferred_low_relevance"], 1)
                self.assertEqual([m["fishbase_id"] for m in packs[0]], ["2"])
                self.assertNotIn("Feeds at night", json.dumps(report))
            finally:
                store.close()

    def test_quotes_cannot_cross_materials_and_species_ids_cannot_be_transferred(self):
        with tempfile.TemporaryDirectory() as directory:
            store = Store(Path(directory) / "data.sqlite")
            try:
                pack = [
                    material("1", "Feeds at night in a freshwater lake."),
                    material("2", "Spawns in a shallow river in spring."),
                ]
                output = {
                    "materials": [
                        {
                            "material_id": "1",
                            "claims": [claim("1", "Feeds at night in a freshwater lake.")],
                        },
                        {
                            "material_id": "2",
                            "claims": [claim("2", "Feeds at night in a freshwater lake.")],
                        },
                    ]
                }
                results = save_pack(store, pack, output, "test", "26.06", "owner", validate_claim)
                self.assertEqual([r["status"] for r in results], ["completed", "validation_failed"])
                output["materials"][1]["claims"] = [
                    claim("1", "Spawns in a shallow river in spring.")
                ]
                self.assertEqual(
                    save_pack(store, pack, output, "test", "26.06", "owner", validate_claim)[1][
                        "status"
                    ],
                    "validation_failed",
                )
                output["materials"][1]["material_id"] = "1"
                with self.assertRaises(ValueError):
                    save_pack(store, pack, output, "test", "26.06", "owner", validate_claim)
            finally:
                store.close()

    def test_preview_never_constructs_a_client_and_call_limit_is_hard(self):
        calls = []

        class Client:
            last_usage = {"input_tokens": 10, "output_tokens": 2, "total_tokens": 12}

            def __init__(self, *args, **kwargs):
                calls.append(kwargs)

            def complete(self, text, limit):
                return {
                    "materials": [
                        {"material_id": m["material_id"], "claims": []}
                        for m in json.loads(text)["materials"]
                    ]
                }, self.last_usage

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            store = Store(root / "data.sqlite")
            args = SimpleNamespace(
                max_calls=1,
                max_total_tokens=100,
                report=root / "plan.json",
                execute=False,
                model="test",
                cli_timeout=180,
                snapshot="26.06",
                permission_reference="owner",
                stop_file=root / "stop",
            )
            try:
                packs = [[material("1")], [material("2")]]
                report = execute_packs(store, packs, {}, args, validate_claim, Client)
                self.assertEqual(calls, [])
                args.execute = True
                report = execute_packs(store, packs, {}, args, validate_claim, Client)
                self.assertEqual(len(calls), 1)
                self.assertEqual(report["status"], "call_limit_reached")
                self.assertEqual(report["token_usage"]["total_tokens"], 12)
            finally:
                store.close()

    def test_execution_stops_on_unknown_usage_or_failed_grounding_without_more_calls(self):
        for mode in ("unknown_usage", "bad_grounding"):
            calls = []

            class Client:
                def __init__(self, *args, calls=calls, mode=mode, **kwargs):
                    calls.append(mode)
                    self.mode = mode
                    self.last_usage = (
                        {"input_tokens": 10} if mode == "unknown_usage" else {"total_tokens": 12}
                    )

                def complete(self, text, limit):
                    item = json.loads(text)["materials"][0]
                    claims = (
                        []
                        if self.mode == "unknown_usage"
                        else [
                            claim(
                                item["material_id"], "A quotation which is absent from this source."
                            )
                        ]
                    )
                    return {
                        "materials": [{"material_id": item["material_id"], "claims": claims}]
                    }, self.last_usage

            with tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                store = Store(root / "data.sqlite")
                args = SimpleNamespace(
                    max_calls=10,
                    max_total_tokens=1000,
                    report=root / "report.json",
                    execute=True,
                    model="test",
                    cli_timeout=180,
                    snapshot="26.06",
                    permission_reference="owner",
                    stop_file=root / "stop",
                )
                try:
                    report = execute_packs(
                        store, [[material("1")], [material("2")]], {}, args, validate_claim, Client
                    )
                    self.assertEqual(len(calls), 1)
                    self.assertEqual(report["status"], "stopped_after_failure_or_unknown_usage")
                finally:
                    store.close()

import json
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

from tools.bite_research.collect import Http, Store, validate_claim
from tools.bite_research.extractor import ArticleText, extract_claims, grounded_records, sanitize
from tools.bite_research.knowledge import compile_reviewed, distill


def claim(direction="increase"):
    return {
        "claim_id": "test",
        "species_id": "itis:123",
        "region": "EU:DE",
        "water_type": "freshwater",
        "when": {"field": "depth_m", "operator": "lte", "value": 1.5},
        "effects": [{"target": "habitat_suitability", "direction": direction}],
        "evidence_origin": "source_report",
        "evidence_status": "reported_observation",
        "source_locator": "https://example.org/report",
        "unresolved_terms": [],
    }


class ExtractionTests(unittest.TestCase):
    def test_html_selection_handles_aspnet_forms_and_excludes_scripts(self):
        parser = ArticleText(content_ids=["ecology"])
        parser.feed(
            '<form><div id="other">ignore</div><span id="ecology">Fish prefer cover.<br>Habitat.'
            "<script>ignore</script></span></form>"
        )
        self.assertEqual(sanitize(" ".join(parser.parts)), "Fish prefer cover. Habitat.")

    def test_supporting_fragment_must_exist_and_is_not_persisted(self):
        text = "Fish prefer shallow water in the study area."
        item = {**claim(), "quote": text}
        item.pop("claim_id")
        rows = list(
            grounded_records(
                {"claims": [item]},
                text,
                "https://example.org/report",
                "angler_diary",
                "test-model",
                validate_claim,
            )
        )
        record = rows[0][2]
        self.assertNotIn(text, json.dumps(record))
        self.assertEqual(record["extraction"]["span_end"], len(text))
        self.assertFalse(record["eligible_for_index"])
        with self.assertRaisesRegex(ValueError, "not found"):
            list(
                grounded_records(
                    {"claims": [{**item, "quote": "This is not in the source text."}]},
                    text,
                    "https://example.org/report",
                    "angler_diary",
                    "test-model",
                    validate_claim,
                )
            )

    def test_repeat_extraction_uses_cache_without_a_second_paid_request(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            text = "Fish prefer shallow water in the study area."
            (path / "text.txt").write_text(text)
            source = {
                "id": "test_source",
                "category": "angler_diary",
                "url": "https://example.org/report",
                "rights": "permission",
            }
            (path / "source.json").write_text(json.dumps(source))
            args = SimpleNamespace(
                source=path / "source.json",
                url=None,
                input=path / "text.txt",
                encoding="utf-8",
                max_chars=20000,
                max_output_tokens=8000,
                model="test-model",
                api_base=None,
            )

            class Client:
                def __init__(self):
                    self.calls = 0

                def complete(self, content, limit):
                    self.calls += 1
                    return {"claims": [{**claim(), "quote": text}]}, {}

            client = Client()
            store = Store(path / "data.sqlite")
            try:
                self.assertFalse(
                    extract_claims(store, Http(), args, validate_claim, client)["cached"]
                )
                self.assertTrue(
                    extract_claims(store, Http(), args, validate_claim, client)["cached"]
                )
                self.assertEqual(client.calls, 1)
            finally:
                store.close()


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.store = Store(Path(self.directory.name) / "data.sqlite")
        self.source = {
            "id": "test_source",
            "category": "angler_diary",
            "url": "https://example.org/report",
            "rights": "permission",
        }

    def tearDown(self):
        self.store.close()
        self.directory.cleanup()

    def test_contradictory_relationships_block_release(self):
        positive = validate_claim(claim())
        negative = validate_claim({**claim("decrease"), "claim_id": "negative"})
        self.store.replace_asset(
            self.source, "https://example.org/file", b"1", [positive, negative]
        )
        report = distill(self.store)
        self.assertEqual(len(report["groups"]), 1)
        group = report["groups"][0]
        self.assertIn("conflicting_directions", group["blocking_issues"])
        with self.assertRaisesRegex(ValueError, "Blocked"):
            compile_reviewed(
                report,
                [
                    {
                        "group_id": group["group_id"],
                        "decision": "approved",
                        "index_delta": 5,
                        "basis": "reviewed",
                    }
                ],
                "0.1.0",
            )

    def test_impossible_equalities_in_one_conjunction_block_release(self):
        row = claim()
        row["when"] = {
            "all": [
                {"field": "habitat", "operator": "eq", "value": "lentic"},
                {"field": "habitat", "operator": "eq", "value": "littoral"},
            ]
        }
        self.store.replace_asset(
            self.source, "https://example.org/file", b"1", [validate_claim(row)]
        )
        group = distill(self.store)["groups"][0]
        self.assertIn("incompatible_equalities", group["blocking_issues"])

    def test_only_explicitly_reviewed_consistent_deltas_can_be_released(self):
        self.store.replace_asset(
            self.source, "https://example.org/file", b"1", [validate_claim(claim())]
        )
        report = distill(self.store)
        group = report["groups"][0]
        decision = {
            "group_id": group["group_id"],
            "decision": "approved",
            "index_delta": 5,
            "basis": "synthetic test fixture",
        }
        bundle = compile_reviewed(report, [decision], "0.1.0")
        self.assertEqual(bundle["rules"][0]["index_delta"], 5)
        with self.assertRaisesRegex(ValueError, "sign contradicts"):
            compile_reviewed(report, [{**decision, "index_delta": -5}], "0.1.0")
        with self.assertRaisesRegex(ValueError, "explicit finite"):
            compile_reviewed(report, [{**decision, "index_delta": None}], "0.1.0")

    def test_illustrative_examples_never_become_release_groups(self):
        row = {**claim(), "evidence_origin": "user_example", "evidence_status": "hypothesis"}
        self.store.replace_asset(
            self.source, "https://example.org/file", b"1", [validate_claim(row)]
        )
        report = distill(self.store)
        self.assertEqual(report["groups"], [])
        self.assertEqual(len(report["excluded_illustrative_claims"]), 1)


if __name__ == "__main__":
    unittest.main()

"""Bounded batch contracts: one source, one attempt per species and no text corpus."""

import json
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

from tools.bite_research.batch import run_materials, select_materials
from tools.bite_research.collect import Http, Store, validate_claim


def settings(root):
    return SimpleNamespace(
        progress=root / "progress.json",
        catalog=root / "catalog.sqlite",
        model="test-model",
        snapshot="26.06",
        offset=0,
        limit=3,
        downloaded_bytes=123,
        stop_file=root / "stop",
        cli_timeout=180,
        permission_reference="owner-confirmed",
    )


def materials():
    return [
        {
            "species_id": str(i),
            "fishbase_id": str(i),
            "scientific_name": f"Fish species{i}",
            "text": f"Scientific name: Fish species{i}. Inhabits shallow streams.",
        }
        for i in range(3)
    ]


class BatchTests(unittest.TestCase):
    def test_selection_is_bounded_excludes_extinct_and_rejects_snapshot_name_mismatch(self):
        import sqlite3

        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "catalog.sqlite"
            with sqlite3.connect(path) as db:
                db.execute("CREATE TABLE species (scientific_name TEXT,payload TEXT)")
                for identifier, name, extinct in (
                    (1, "Alpha beta", False),
                    (2, "Alpha gamma", True),
                    (3, "Alpha delta", None),
                ):
                    db.execute(
                        "INSERT INTO species VALUES (?,?)",
                        (
                            name,
                            json.dumps(
                                {
                                    "id": str(identifier),
                                    "scientific_name": name,
                                    "extinct": extinct,
                                    "source_records": [
                                        {
                                            "provider": "fishbase",
                                            "taxon_id": f"fishbase:{identifier}",
                                        }
                                    ],
                                }
                            ),
                        ),
                    )
            rows = [
                {
                    "SpecCode": i,
                    "Genus": "Alpha",
                    "Species": name,
                    "Comments": "Inhabits <b>shallow</b> streams.",
                }
                for i, name in ((1, "beta"), (2, "gamma"), (3, "delta"))
            ]
            chosen = select_materials(path, rows, 1, 0)
            self.assertEqual(len(chosen), 1)
            self.assertEqual(chosen[0]["fishbase_id"], "1")
            self.assertIn("Inhabits shallow streams", chosen[0]["text"])
            self.assertEqual(select_materials(path, rows, 1, 1)[0]["fishbase_id"], "3")
            rows[0]["Species"] = "wrong"
            with self.assertRaises(ValueError):
                select_materials(path, rows, 1, 0)

    def test_success_is_resumable_and_progress_never_contains_source_text(self):
        class Client:
            calls = 0
            last_usage = {}

            def complete(self, text, limit):
                self.calls += 1
                self.last_usage = {"input_tokens": 20, "output_tokens": 5, "total_tokens": 25}
                return {"claims": []}, self.last_usage

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            args = settings(root)
            store, client = Store(root / "batch.sqlite"), Client()
            try:
                report = run_materials(store, Http(), materials(), args, validate_claim, client)
                self.assertEqual(report["status"], "completed")
                self.assertEqual(client.calls, 3)
                report = run_materials(store, Http(), materials(), args, validate_claim, client)
                self.assertEqual(client.calls, 3)
                self.assertEqual(report["token_usage"]["total_tokens"], 75)
                content = args.progress.read_text()
                self.assertNotIn("Inhabits shallow streams", content)
                self.assertEqual(len(json.loads(content)["results"]), 3)
                assets = [row[0] for row in store.db.execute("SELECT url FROM assets")]
                self.assertEqual(len(set(assets)), 3)
                self.assertTrue(all("/summary/" in url for url in assets))
            finally:
                store.close()

    def test_three_failures_stop_without_retry_and_preserve_known_usage(self):
        class Client:
            calls = 0
            last_usage = {}

            def complete(self, text, limit):
                self.calls += 1
                self.last_usage = {"total_tokens": 12}
                raise ValueError("invalid output")

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            args = settings(root)
            store, client = Store(root / "batch.sqlite"), Client()
            try:
                result = run_materials(store, Http(), materials(), args, validate_claim, client)
                self.assertEqual(result["status"], "blocked_after_three_failures")
                self.assertEqual(client.calls, 3)
                self.assertEqual(result["token_usage"]["total_tokens"], 36)
            finally:
                store.close()

    def test_stop_file_prevents_model_calls(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            args = settings(root)
            args.stop_file.touch()
            store = Store(root / "batch.sqlite")
            try:
                result = run_materials(store, Http(), materials(), args, validate_claim, object())
                self.assertEqual(result["status"], "stopped")
            finally:
                store.close()

    def test_interrupted_attempt_is_not_automatically_retried(self):
        class Client:
            calls = 0

            def complete(self, text, limit):
                self.calls += 1
                raise KeyboardInterrupt

        class Success:
            calls = 0
            last_usage = {}

            def complete(self, text, limit):
                self.calls += 1
                return {"claims": []}, {}

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            args, store = settings(root), Store(root / "batch.sqlite")
            try:
                with self.assertRaises(KeyboardInterrupt):
                    run_materials(store, Http(), materials(), args, validate_claim, Client())
                client = Success()
                run_materials(store, Http(), materials(), args, validate_claim, client)
                self.assertEqual(client.calls, 2)
                self.assertEqual(
                    json.loads(args.progress.read_text())["results"][0]["status"],
                    "interrupted_not_retried",
                )
            finally:
                store.close()

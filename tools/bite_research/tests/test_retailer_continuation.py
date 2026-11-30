"""Synthetic continuation lineage, caps, host halt and offline resume checks."""

import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.kishinami_collector import HaltCollection, sha
from tools.bite_research.retailer_continuation import load_job_cache, run, safe_card, write_json


class Response(io.BytesIO):
    def __init__(self, url):
        super().__init__(b"<html><body>Unstructured report</body></html>")
        self.url = url

    def geturl(self):
        return self.url


class ContinuationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name)
        self.previous, self.pilot, self.root = [self.base / n for n in ("old", "pilot", "new")]
        self.previous.mkdir()
        self.pilot.mkdir()
        self.manifest, self.catalogue = [self.base / n for n in ("manifest.json", "seed.json")]
        assets = []
        for name, data in [
            ("robots.txt", b"User-agent: *\nAllow: /"),
            ("privacypolicy/", b"<html>Copyright reserved</html>"),
        ]:
            asset = {
                "url": "https://kishinami.jp/" + name,
                "path": str(len(assets)) + ".html",
                "bytes": len(data),
                "sha256": sha(data),
            }
            (self.pilot / asset["path"]).write_bytes(data)
            assets.append(asset)
        write_json(self.catalogue, {"assets": assets})
        self.candidate = self.previous / "candidate-cards.json"
        write_json(self.candidate, [])
        write_json(
            self.manifest,
            {
                "collection_audit": {"halted": "Explicit HTML/byte budget reached"},
                "private_outputs": {
                    "candidate_cards": str(self.candidate),
                    "candidate_cards_sha256": sha(self.candidate.read_bytes()),
                },
                "source_assets": [],
            },
        )
        self.state = {
            "assets": {},
            "failures": {},
            "new_html": 150,
            "new_bytes": 12345,
            "discovered_candidates": {
                "ayu": [f"https://kishinami.jp/result/result-{n}/" for n in (1, 2)]
            },
        }
        write_json(self.previous / "collector-state.json", self.state)

    def job(self, **kwargs):
        return run(
            self.root,
            previous=self.previous,
            manifest=self.manifest,
            pilot=self.pilot,
            catalogue=self.catalogue,
            max_html=1,
            sleeper=lambda _: None,
            **kwargs,
        )

    def test_resume_uses_no_new_network_and_preserves_parent(self):
        before = (self.previous / "collector-state.json").read_bytes()
        requested = []

        def opener(request, **kwargs):
            requested.append(request.full_url)
            return Response(request.full_url)

        first = self.job(opener=opener)
        self.assertEqual(len(requested), 1)
        self.assertEqual(first[1]["new_candidate_cards"], 1)
        self.assertEqual(first[1]["new_html"], 1)
        self.assertFalse(first[0][0]["masks"]["independent_session_quota"])

        def offline(*args, **kwargs):
            self.fail("Unexpected network on bounded resume")

        second = self.job(opener=offline)
        self.assertEqual(first, second)
        self.assertEqual(second, load_job_cache(self.root))
        self.assertEqual(before, (self.previous / "collector-state.json").read_bytes())

    def test_ancestor_host_halt_blocks(self):
        self.state["host_halted_for_policy_review"] = 429
        write_json(self.previous / "collector-state.json", self.state)
        with self.assertRaises(HaltCollection):
            self.job(opener=lambda *args, **kwargs: self.fail("Network"))

    def test_seed_corruption_blocks(self):
        (self.pilot / "0.html").write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "SHA mismatch"):
            self.job()

    def test_changed_lineage_refuses_resume(self):
        self.job(opener=lambda request, **kwargs: Response(request.full_url))
        self.manifest.write_text(json.dumps(json.loads(self.manifest.read_text()), indent=1))
        with self.assertRaisesRegex(ValueError, "lineage changed"):
            self.job()

    def test_cannot_reset_state(self):
        self.job(opener=lambda request, **kwargs: Response(request.full_url))
        (self.root / "collector-state.json").unlink()
        with self.assertRaisesRegex(ValueError, "reset counters"):
            self.job()

    def test_previous_failed_url_is_not_retried(self):
        url = self.state["discovered_candidates"]["ayu"][0]
        self.state["failures"][url] = {"status": 404}
        write_json(self.previous / "collector-state.json", self.state)
        requested = []

        def opener(request, **kwargs):
            requested.append(request.full_url)
            return Response(request.full_url)

        self.job(opener=opener)
        self.assertNotIn(url, requested)
        self.assertEqual(len(requested), 1)

    def test_own_cache_corruption_rejected_by_readonly_loader(self):
        _, _, assets = self.job(opener=lambda request, **kwargs: Response(request.full_url))
        (self.root / assets[0]["path"]).write_bytes(b"tampered")
        with self.assertRaisesRegex(ValueError, "SHA mismatch"):
            load_job_cache(self.root)

    def test_ancestor_forbidden_status_blocks(self):
        self.state["failures"]["https://kishinami.jp/result/result-99/"] = {"status": 403}
        write_json(self.previous / "collector-state.json", self.state)
        with self.assertRaises(HaltCollection):
            self.job(opener=lambda *args, **kwargs: self.fail("Network"))

    def test_reduced_counter_cannot_expand_authorized_budget(self):
        self.job(opener=lambda request, **kwargs: Response(request.full_url))
        path = self.root / "collector-state.json"
        state = json.loads(path.read_text())
        state["new_html"] = 0
        write_json(path, state)
        with self.assertRaisesRegex(ValueError, "counters cannot be reset"):
            self.job()

    def test_ambiguous_card_is_retained_without_guessed_facts(self):
        with patch(
            "tools.bite_research.retailer_continuation.describe_card",
            side_effect=ValueError("Repeated structured result label"),
        ):
            card = safe_card(b"ambiguous", "https://kishinami.jp/result/result-1/")
        self.assertEqual(card["parse_status"], "ambiguous_structured_fields_manual_review_required")
        self.assertEqual(card["source_sha256"], sha(b"ambiguous"))
        self.assertFalse(card["masks"]["target_quantity_clock_fields_cooccur"])
        self.assertNotIn("quantity_components", card)

    def chain_fixture(self):
        first = self.job(opener=lambda request, **kwargs: Response(request.full_url))
        old_root = self.root
        snapshot = self.base / "job1-snapshot.json"
        write_json(
            snapshot,
            {
                "source_assets": first[2],
                "private_outputs": {
                    name: {"sha256": sha((old_root / name).read_bytes())}
                    for name in (
                        "collector-state.json",
                        "candidate-cards.json",
                        "candidate-audit.json",
                    )
                },
            },
        )
        self.root = self.base / "job2"
        return old_root, snapshot, first

    def test_chain_excludes_job1_and_resumes_offline(self):
        old_root, snapshot, first = self.chain_fixture()
        old_state = (old_root / "collector-state.json").read_bytes()
        requested = []

        def opener(request, **kwargs):
            requested.append(request.full_url)
            return Response(request.full_url)

        second = self.job(extra_ancestors=[(old_root, snapshot)], opener=opener)
        self.assertEqual(len(requested), 1)
        self.assertNotEqual(first[0][0]["url"], second[0][0]["url"])
        self.assertEqual(second[1]["new_html"], 1)
        self.assertEqual(old_state, (old_root / "collector-state.json").read_bytes())
        self.assertEqual(load_job_cache(old_root), first)
        self.assertEqual(load_job_cache(self.root), second)
        self.assertEqual(
            self.job(
                extra_ancestors=[(old_root, snapshot)],
                opener=lambda *args, **kwargs: self.fail("Network"),
            ),
            second,
        )

    def test_chain_host_halt_blocks_new_job(self):
        old_root, snapshot, _ = self.chain_fixture()
        path = old_root / "collector-state.json"
        state = json.loads(path.read_text())
        state["host_halted_for_policy_review"] = 429
        write_json(path, state)
        with self.assertRaises(HaltCollection):
            self.job(
                extra_ancestors=[(old_root, snapshot)],
                opener=lambda *args, **kwargs: self.fail("Network"),
            )

    def test_chain_manifest_mismatch_blocks(self):
        old_root, snapshot, _ = self.chain_fixture()
        state = json.loads(snapshot.read_text())
        state["source_assets"] = []
        write_json(snapshot, state)
        with self.assertRaisesRegex(ValueError, "manifest/assets mismatch"):
            self.job(extra_ancestors=[(old_root, snapshot)])

    def test_old_root_is_forbidden(self):
        self.root = self.previous / "child"
        with self.assertRaisesRegex(ValueError, "separate cache root"):
            self.job()


if __name__ == "__main__":
    unittest.main()

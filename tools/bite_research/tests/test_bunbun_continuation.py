"""Synthetic isolated Bunbun continuation tests; never access live sites."""

import io
import tempfile
import unittest
import urllib.error
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.bunbun_continuation import load_job_cache, run, safe_card
from tools.bite_research.kishinami_collector import HaltCollection, sha
from tools.bite_research.retailer_continuation import read_json, write_json


class Response(io.BytesIO):
    def __init__(self, url):
        super().__init__(b"<html><body>No structured facts</body></html>")
        self.url = url

    def geturl(self):
        return self.url


class BunbunContinuationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        base = Path(self.temp.name)
        self.previous, self.pilot, self.root = [base / p for p in ("previous", "pilot", "new")]
        self.previous.mkdir()
        self.pilot.mkdir()
        self.catalogue, self.plan = base / "catalogue.json", base / "proposal.json"
        assets = []
        for route, data in [
            ("robots.txt", b"User-agent: *\nAllow: /"),
            ("privacy/", b"<html>Copyright reserved</html>"),
            ("terms_of_use/", b"<html>Application terms</html>"),
        ]:
            asset = {
                "url": "https://bunbun-fishing.com/" + route,
                "path": f"{len(assets)}.html",
                "bytes": len(data),
                "sha256": sha(data),
            }
            (self.pilot / asset["path"]).write_bytes(data)
            assets.append(asset)
        write_json(self.catalogue, {"bunbun_pilot": {"assets": assets}})
        write_json(
            self.previous / "collector-state.json",
            {
                "assets": {},
                "cards": {},
                "failures": {},
                "new_html": 100,
                "new_bytes": 123456,
                "policy": {
                    route: {"same_reviewed_policy_text": True}
                    for route in ("/robots.txt", "/privacy/", "/terms_of_use/")
                },
            },
        )
        write_json(
            self.plan,
            {
                "ancestor_pins": [],
                "queue": [
                    {
                        "url": f"https://bunbun-fishing.com/fishing/{i}/",
                        "discovered_category": "herabuna",
                    }
                    for i in (1, 2)
                ],
            },
        )
        self.repin()

    def repin(self):
        plan = read_json(self.plan)
        plan["ancestor_pins"] = [
            {"path": str(p), "sha256": sha(p.read_bytes())}
            for p in (self.catalogue, self.previous / "collector-state.json")
        ]
        write_json(self.plan, plan)

    def job(self, **kwargs):
        return run(
            self.root,
            previous=self.previous,
            pilot=self.pilot,
            catalogue=self.catalogue,
            plan=self.plan,
            max_html=1,
            sleeper=lambda _: None,
            **kwargs,
        )

    def test_bounded_offline_resume_parent_unchanged(self):
        parent = (self.previous / "collector-state.json").read_bytes()
        calls = []

        def opener(request, **kwargs):
            calls.append(request.full_url)
            return Response(request.full_url)

        before = self.job(opener=opener)
        self.assertEqual(len(calls), 1)
        self.assertEqual(before[1]["new_html"], 1)
        self.assertFalse(before[0][0]["masks"]["independent_session_quota"])
        after = self.job(opener=lambda *args, **kwargs: self.fail("Network"))
        self.assertEqual(before, after)
        self.assertEqual(after, load_job_cache(self.root))
        self.assertEqual(parent, (self.previous / "collector-state.json").read_bytes())

    def test_prior_host_halt_blocks(self):
        path = self.previous / "collector-state.json"
        state = read_json(path)
        state["host_halt"] = 429
        write_json(path, state)
        self.repin()
        with self.assertRaises(HaltCollection):
            self.job(opener=lambda *args, **kwargs: self.fail("Network"))

    def test_policy_review_failure_blocks(self):
        path = self.previous / "collector-state.json"
        state = read_json(path)
        state["policy"]["/privacy/"]["same_reviewed_policy_text"] = False
        write_json(path, state)
        self.repin()
        with self.assertRaises(HaltCollection):
            self.job()

    def test_ancestor_tamper_blocks(self):
        (self.pilot / "0.html").write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "SHA mismatch"):
            self.job()

    def test_robots_disallow_prevents_network(self):
        data = b"User-agent: *\nDisallow: /"
        (self.pilot / "0.html").write_bytes(data)
        catalogue = read_json(self.catalogue)
        catalogue["bunbun_pilot"]["assets"][0].update(bytes=len(data), sha256=sha(data))
        write_json(self.catalogue, catalogue)
        self.repin()
        result = self.job(opener=lambda *args, **kwargs: self.fail("Network"))
        self.assertEqual(result[1]["new_html"], 0)
        self.assertIsNotNone(result[1]["halted"])

    def test_access_status_persists_halt_without_retry(self):
        for status in (401, 403, 429):
            with self.subTest(status=status):
                self.root = self.root.parent / str(status)
                calls = []

                def opener(request, status=status, calls=calls, **kwargs):
                    calls.append(request.full_url)
                    raise urllib.error.HTTPError(request.full_url, status, "Access", {}, None)

                result = self.job(opener=opener)
                self.assertEqual(len(calls), 1)
                self.assertEqual(read_json(self.root / "collector-state.json")["host_halt"], status)
                self.assertIsNotNone(result[1]["halted"])
                self.job(opener=lambda *args, **kwargs: self.fail("Retry"))

    def test_prior_url_cannot_be_requested(self):
        path = self.previous / "collector-state.json"
        state = read_json(path)
        state["failures"]["https://bunbun-fishing.com/fishing/1/"] = {"status": 404}
        write_json(path, state)
        self.repin()
        with self.assertRaisesRegex(ValueError, "ancestor URL"):
            self.job()

    def test_missing_counter_state_not_reset(self):
        self.job(opener=lambda request, **kwargs: Response(request.full_url))
        (self.root / "collector-state.json").unlink()
        with self.assertRaisesRegex(ValueError, "reset missing state"):
            self.job()

    def test_deleted_halt_state_cannot_restart_even_without_html(self):
        def denied(request, **kwargs):
            raise urllib.error.HTTPError(request.full_url, 403, "Access", {}, None)

        self.job(opener=denied)
        self.assertFalse(list(self.root.glob("*.html")))
        (self.root / "collector-state.json").unlink()
        with self.assertRaisesRegex(ValueError, "reset missing state"):
            self.job(opener=lambda *args, **kwargs: self.fail("Bypass"))

    def test_own_raw_tamper_rejected(self):
        _, _, assets = self.job(opener=lambda request, **kwargs: Response(request.full_url))
        (self.root / assets[0]["path"]).write_bytes(b"tamper")
        with self.assertRaisesRegex(ValueError, "SHA mismatch"):
            load_job_cache(self.root)

    def test_changed_proposal_cannot_expand_resume_budget(self):
        self.job(opener=lambda request, **kwargs: Response(request.full_url))
        proposal = read_json(self.plan)
        proposal["queue"].pop()
        write_json(self.plan, proposal)
        with self.assertRaisesRegex(ValueError, "lineage/plan changed"):
            self.job()

    def test_ambiguous_fields_retained_without_guesses(self):
        with patch("tools.bite_research.bunbun_continuation.describe", side_effect=ValueError()):
            card = safe_card(b"ambiguous", "https://bunbun-fishing.com/fishing/1/")
        self.assertIn("parse_status", card)
        self.assertNotIn("quantity_components", card)
        self.assertFalse(card["masks"]["independent_session_quota"])


if __name__ == "__main__":
    unittest.main()

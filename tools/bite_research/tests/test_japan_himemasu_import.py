"""Autonomous miniature pinned corpora exercise read-only import and overlap guards."""

import copy
import json
import socket
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.japan_himemasu_collection import consume, make_plan, sha
from tools.bite_research.japan_himemasu_import import identity_factory, load_batch

FORM = (
    '<select name="choko_ys">'
    + "".join(f'<option value="{y}">' for y in range(2010, 2027))
    + '</select><select name="choko_ms">'
    + "".join(f'<option value="{m:02}">' for m in range(1, 13))
    + "</select>"
)
EMPTY = "current.page>=parseInt('0',10) この検索条件に該当する釣果はありません。"


def source(key, target="ヒメマス", count=2, day="2010-01-02"):
    return {
        "source_id": "casting_staff_reports",
        "report_id": key,
        "source_url": "https://castingnet.jp/shop/choka_detail.php?no=" + key,
        "local_date": day,
        "author_hash": "anonymous-" + key,
        "source_fields": {"釣種": target, "時間": "08:00–10:00", "釣り場など": "Synthetic lake"},
        "reported_window_seconds": 7200,
        "companions_reported": False,
        "companions_status": "explicit_none",
        "source_field_conflicts": {},
        "flags": ["licence_unresolved"],
        "catches": [
            {
                "source_taxon": "ヒメマス",
                "source_size": "20cm",
                "source_count": str(count),
                "reported_total": count,
                "reported_range": None,
            }
        ],
    }


def parse(document):
    if "BASELINE_CONFLICT" in document:
        return iter([source("old", count=9)])
    if "BASELINE" in document:
        return iter([source("old")])
    if "HAVE_REPORTS" in document:
        day = "2010-02-02" if "BAD_MONTH" in document else "2010-01-02"
        return iter(
            [source("old", day=day), source("new1", day=day), source("new2", "ワカサギ", day=day)]
        )
    return iter([])


class ImportTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.data = self.root / "custom-data-name"
        self.data.mkdir()
        self.patcher = patch("tools.bite_research.japan_reports.reports", side_effect=parse)
        self.patcher.start()
        self.addCleanup(self.patcher.stop)
        self.fixture()

    def save(self, name, value):
        p = self.root / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")
        return {"path": name, "sha256": sha(p.read_bytes())}

    def fixture(self):
        ancestor = self.save("ancestor.json", {"robots_http_status": 404})
        plan = make_plan(
            FORM,
            [ancestor],
            {
                "url": "https://castingnet.jp/robots.txt",
                "expected_http_status": 404,
                "ancestor_evidence": ancestor,
            },
        )
        planpin = self.save("plan.json", plan)
        state = {
            "month_index": 0,
            "page": 1,
            "next_url": None,
            "pages": [],
            "reports": {},
            "completed_months": [],
        }
        for index, item in enumerate(plan["queue"]):
            document = "current.page>=parseInt('1',10) HAVE_REPORTS" if index == 0 else EMPTY
            path = self.data / "raw" / f"{index}.html"
            path.parent.mkdir(exist_ok=True)
            path.write_text(document)
            asset = {
                "path": f"research-data/raw/{index}.html",
                "url": item["url"],
                "bytes": len(path.read_bytes()),
                "sha256": sha(path.read_bytes()),
                "reused": False,
            }
            consume(state, plan, asset, path.read_bytes())
        snap = {
            "plan_sha256": planpin["sha256"],
            "pages": state["pages"],
            "report_ids": sorted(state["reports"]),
            "status": "queue_exhausted",
            "quota_added": 0,
        }
        audit = {
            "status": "queue_exhausted",
            "unique_source_report_ids": 3,
            "completed_months": 203,
        }
        erratum = {
            "correct_casting_prior_evidence": {
                "url": "https://castingnet.jp/robots.txt",
                "ancestor": ancestor,
            },
            "incorrect_reference": {"actual_origin_url": "https://saigai.gsi.go.jp/robots.txt"},
            "fresh_check": {
                "status": "completed",
                "http_status": 404,
                "url": "https://castingnet.jp/robots.txt",
                "final_url": "https://castingnet.jp/robots.txt",
                "actual_response_bytes_read": 0,
                "response_bytes_read_sha256": sha(b""),
            },
        }
        baseline = self.data / "japan-reports-20261130/baseline.html"
        baseline.parent.mkdir()
        baseline.write_text("BASELINE")
        catalogue = {
            "assets": [
                {
                    "path": "baseline.html",
                    "url": "https://castingnet.jp/choka/search.php?fish=x",
                    "bytes": len(baseline.read_bytes()),
                    "sha256": sha(baseline.read_bytes()),
                }
            ],
            "download_budget_bytes": 1000,
            "rights_status": "unresolved",
            "attribution": "synthetic",
        }
        self.contract = {
            "inputs": {
                "plan": planpin,
                "snapshot": self.save("snapshot.json", snap),
                "audit": self.save("audit.json", audit),
                "erratum": self.save("erratum.json", erratum),
                "baseline_catalogue": self.save("baseline.json", catalogue),
            },
            "expected_source_counts": {
                "baseline_reports": 1,
                "extension_reports": 3,
                "existing_source_overlap_preserved": 1,
                "new_source_identities_relative_to_baseline": 2,
                "source_union_reports": 3,
            },
        }

    def load(self, **kwargs):
        return load_batch(
            self.root, identity_factory, data_root=self.data, contract=self.contract, **kwargs
        )

    def repin(self, role, data):
        self.contract["inputs"][role] = self.save(self.contract["inputs"][role]["path"], data)

    def test_readonly_union_preserves_existing_review_and_bycatch(self):
        from tools.bite_research import japan_reports

        base, _, _ = japan_reports.load_batch(
            self.data / "japan-reports-20261130",
            identity_factory,
            catalogue=json.loads((self.root / "baseline.json").read_text()),
        )
        base[0]["context"]["scope_review"] = {"manual": "approved-original"}
        base[0]["effort"] = 123
        original = copy.deepcopy(base)
        with (
            patch.object(Path, "write_text", side_effect=AssertionError("No writes")),
            patch.object(Path, "write_bytes", side_effect=AssertionError("No writes")),
            patch.object(socket.socket, "connect", side_effect=AssertionError("No network")),
            patch(
                "tools.bite_research.japan_himemasu_collection.verify_offline",
                side_effect=AssertionError("Write-producing verifier forbidden"),
            ),
        ):
            rows, audit, inventory = self.load(existing_records=base)
        self.assertEqual(original, base)
        self.assertEqual({"new1", "new2"}, {r["unit_key"] for r in rows})
        self.assertEqual(203, len(inventory))
        self.assertEqual(3, audit["source_union_reports"])
        self.assertTrue(
            all(
                r["effort"] is None
                and not r["rate_ready"]
                and r["country"] is None
                and r["target_group_override"] is None
                for r in rows
            )
        )
        self.assertEqual(
            "ワカサギ",
            next(r for r in rows if r["unit_key"] == "new2")["context"]["source_target_label"],
        )

    def test_missing_baseline_rejected_and_already_integrated_new_kept(self):
        with self.assertRaisesRegex(ValueError, "complete baseline"):
            self.load(existing_records=[])
        existing = [
            {
                "source_id": "casting_staff_reports",
                "unit_key": "old",
                "context": {"scope_review": "keep"},
            },
            {
                "source_id": "casting_staff_reports",
                "unit_key": "new1",
                "context": {"scope_review": "keep-new"},
            },
        ]
        before = copy.deepcopy(existing)
        rows, audit, _ = self.load(existing_records=existing)
        self.assertEqual(["new2"], [r["unit_key"] for r in rows])
        self.assertEqual(before, existing)
        self.assertEqual(1, audit["already_integrated_additions_skipped"])

    def test_raw_sha_and_snapshot_identity_tampering_fail(self):
        p = self.data / "raw/0.html"
        p.write_text(p.read_text() + "changed")
        with self.assertRaisesRegex(ValueError, "SHA"):
            self.load()

    def test_repinning_false_snapshot_ids_still_fails_replay(self):
        snap = json.loads((self.root / "snapshot.json").read_text())
        snap["report_ids"] = ["fake"]
        self.repin("snapshot", snap)
        with self.assertRaisesRegex(ValueError, "replay differs"):
            self.load()

    def test_gsi_policy_cannot_pass_even_with_valid_artifact_sha(self):
        erratum = json.loads((self.root / "erratum.json").read_text())
        erratum["fresh_check"]["url"] = "https://saigai.gsi.go.jp/robots.txt"
        self.repin("erratum", erratum)
        with self.assertRaisesRegex(ValueError, "Casting404"):
            self.load()

    def test_existing_source_quantity_conflict_never_overwrites_review(self):
        p = self.data / "japan-reports-20261130/baseline.html"
        p.write_text("BASELINE_CONFLICT")
        cat = json.loads((self.root / "baseline.json").read_text())
        cat["assets"][0].update(bytes=len(p.read_bytes()), sha256=sha(p.read_bytes()))
        self.repin("baseline_catalogue", cat)
        with self.assertRaisesRegex(ValueError, "source facts conflict"):
            self.load()

    def test_month_ignored_not_accepted_after_repinning_raw(self):
        p = self.data / "raw/0.html"
        p.write_text(p.read_text() + " BAD_MONTH")
        snap = json.loads((self.root / "snapshot.json").read_text())
        snap["pages"][0].update(bytes=len(p.read_bytes()), sha256=sha(p.read_bytes()))
        self.repin("snapshot", snap)
        with self.assertRaisesRegex(ValueError, "ignored requested monthly"):
            self.load()


if __name__ == "__main__":
    unittest.main()

import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.expansion_batch import parse_reports
from tools.bite_research.fishingsib_narrative_candidates import narratives, scan


def page(text, clock="07:30–11:00"):
    return f"""<section class="articleFS"><article class="articleFS__content">
    <a href="/tidings/view/123/">Report</a><div class="js-readmore">{text}</div>
    </article><div class="tidings-details"><div class="tidings-details__item tidings-details__item--time">
    <span class="tidings-details__description">{clock}</span></div></div></section>"""


class FishingSibNarrativeTests(unittest.TestCase):
    def assets(self, root, documents):
        assets = []
        for i, document in enumerate(documents):
            path = f"page-{i}.html"
            raw = document.encode()
            (root / path).write_bytes(raw)
            assets.append(
                {
                    "source": "fishingsib2026",
                    "path": path,
                    "bytes": len(raw),
                    "sha256": hashlib.sha256(raw).hexdigest(),
                }
            )
        return {"assets": assets, "download_budget_bytes": 100000}

    def test_existing_adapter_digest_and_structured_clock_preserved(self):
        document = page("Я поймал 5 карасей.")
        body = narratives(document)["123"]
        self.assertEqual(body["text_sha256"], parse_reports(document)[0]["text_sha256"])
        self.assertEqual(body["structured_reported_clock"]["window_seconds"], 12600)

    def test_structured_clock_complements_personal_narrative_without_prose_export(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            source = (
                "PRIVATEPERSON. Я поймал 5 карасей. Телефон +380991234567. Точка 55.1234 37.4567."
            )
            rows, audit = scan(root, self.assets(root, [page(source)]))
            self.assertEqual(audit["unique_reports"], 1)
            self.assertEqual(
                audit["feature_counts"]["personal_quantity_and_structured_clock_candidate"], 1
            )
            self.assertEqual(rows[0]["counts"][0]["minimum"], 5)
            exported = json.dumps(rows, ensure_ascii=False)
            for private in ("PRIVATEPERSON", "380991234567", "55.1234", "37.4567", source):
                self.assertNotIn(private, exported)
            self.assertEqual(audit["quota_added"], 0)

    def test_party_count_not_divided_or_promoted_by_clock(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            rows, _ = scan(root, self.assets(root, [page("Мы поймали 6 карасей на двоих.")]))
            self.assertEqual(rows[0]["counts"][0]["minimum"], 6)
            self.assertFalse(
                rows[0]["features"]["personal_quantity_and_structured_clock_candidate"]
            )

    def test_repeat_source_with_changed_narrative_retains_one_unresolved_report(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            rows, audit = scan(
                root, self.assets(root, [page("Я поймал 5 карасей."), page("Я поймал 7 карасей.")])
            )
            self.assertEqual(len(rows), 1)
            self.assertEqual(rows[0]["counts"][0]["minimum"], 5)
            self.assertTrue(rows[0]["snapshot_narrative_conflict_requires_review"])
            self.assertEqual(audit["narrative_version_conflicts"], 1)

    def test_source_tampering_and_path_escape_fail(self):
        for mode in ("tamper", "escape"):
            with self.subTest(mode=mode), tempfile.TemporaryDirectory() as folder:
                root = Path(folder)
                catalogue = self.assets(root, [page("Я поймал 5 карасей.")])
                if mode == "tamper":
                    (root / "page-0.html").write_text("changed")
                else:
                    catalogue["assets"][0]["path"] = "../outside.html"
                with self.assertRaises(ValueError):
                    scan(root, catalogue)

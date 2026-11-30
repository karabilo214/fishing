import csv
import io
import json
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

from tools.bite_research import noaa_2015_2019_sessions as adapter
from tools.bite_research.tests.test_noaa_unmapped_target_frequency import catch, trip

ROOT = Path(__file__).resolve().parents[3]
TARGETS = json.loads(adapter.REVIEW.read_text())["targets"]


def combined(*, identifier="1123420170114001", missing_catch=False):
    result = io.BytesIO()
    source_trip = trip(
        identifier, year="2017", prim1="8835430201", prim1_common="PINFISH", prim2=""
    )
    source_trip.pop("imp_rec")
    source_catch = catch(identifier)
    source_catch.pop("imp_rec")
    with zipfile.ZipFile(result, "w") as archive:
        for year in range(2015, 2020):
            for wave in range(1, 7):
                for kind, template in [("trip", source_trip), ("catch", source_catch)]:
                    out = io.StringIO()
                    writer = csv.DictWriter(out, fieldnames=list(template))
                    writer.writeheader()
                    if year == 2017 and wave == 1 and not (kind == "catch" and missing_catch):
                        writer.writerow(template)
                    archive.writestr(f"{kind}_{year}{wave}.csv", out.getvalue())
    return result.getvalue()


class PartitionTests(unittest.TestCase):
    def test_exact_member_bytes_deterministic_partition_and_no_fake_imp_column(self):
        with zipfile.ZipFile(io.BytesIO(combined())) as original:
            one, evidence = adapter.year_partition(original, 2017)
            two, _ = adapter.year_partition(original, 2017)
            self.assertEqual(one, two)
            self.assertEqual(len(evidence), 12)
            self.assertTrue(all("IMP_REC" not in e["original_header_fields"] for e in evidence))
            with zipfile.ZipFile(io.BytesIO(one)) as derived:
                for member in evidence:
                    self.assertEqual(original.read(member["name"]), derived.read(member["name"]))
            with patch.object(adapter, "YEAR_UNPACKED_CAP", 0):
                with self.assertRaises(ValueError):
                    adapter.year_partition(original, 2017)

    def test_2017_original_year_proof_without_imp_is_ready(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "source.zip"
            path.write_bytes(combined())
            rows, audit = adapter.prepare_archive(path, TARGETS, "originalsha")
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["source_id"], "noaa_mrip2017")
        self.assertTrue(rows[0]["rate_ready"])
        self.assertEqual(
            rows[0]["context"][adapter.mixed.CONTEXT_FIELD]["source_trip_imp_status"],
            "unknown_absent_column",
        )
        self.assertEqual(rows[0]["context"]["source_original_archive"]["sha256"], "originalsha")
        self.assertEqual(len(rows[0]["context"]["source_original_archive"]["input_members"]), 2)
        self.assertEqual(audit[2]["targeted_records"], 1)

    def test_bad_source_date_and_missing_catch_preserved_unknown_not_zero(self):
        for payload in [combined(identifier="1123420170230001"), combined(missing_catch=True)]:
            # InvalidFeb30identifier is deliberately paired with the source month1; no date invented.
            with tempfile.TemporaryDirectory() as tmp:
                path = Path(tmp) / "source.zip"
                path.write_bytes(payload)
                rows, _ = adapter.prepare_archive(path, TARGETS, "originalsha")
            self.assertEqual(len(rows), 1)
            self.assertFalse(rows[0]["rate_ready"])
            if rows[0]["local_date"] is None:
                self.assertIsNone(
                    rows[0]["context"]["source_original_archive"].get("fishing_start")
                )
            else:
                self.assertIsNone(rows[0]["context"]["individual_unadjusted_total"])

    @unittest.skipUnless(
        (ROOT / "research-data/noaa-2015-2019-pilot-20261130/ps_2015_2019_csv.zip").exists(),
        "Ignored source archive absent",
    )
    def test_changed_archive_before_factory_with_explicit_data_root(self):
        review = json.loads(adapter.REVIEW.read_text())
        with tempfile.TemporaryDirectory() as tmp:
            data = Path(tmp)
            # Pins are copied byte-for-byte; failure must precede parsing or caller factory.
            for pin in review["pins"]:
                relative = Path(pin["path"])
                if relative.parts[0] == "research-data":
                    target = data.joinpath(*relative.parts[1:])
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.write_bytes((ROOT / relative).read_bytes())
            target = data / adapter.JOB / "ps_2015_2019_csv.zip"
            target.write_bytes(b"changed")
            calls = []
            with self.assertRaises(ValueError):
                adapter.load_batch(ROOT, lambda *a, **k: calls.append(a), data_root=data)
            self.assertEqual(calls, [])

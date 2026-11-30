"""Offline guards for the bounded historical pilot and distinct target unions."""

import hashlib
import io
import json
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

from tools.bite_research import noaa_historical_pilot as p


def archive(name):
    output = io.BytesIO()
    with zipfile.ZipFile(output, "w") as z:
        z.writestr(name, "header\n")
    return output.getvalue()


def row(code, label, party, key, ready=True):
    return {
        "unit_key": key,
        "rate_ready": ready,
        "context": {
            "source_target_codes": [code],
            "source_target_labels": [label],
            "party_cluster_hash": party,
            "individual_unadjusted_total": 0,
        },
    }


class HistoricalTests(unittest.TestCase):
    def test_year_aware_party_identity(self):
        self.assertNotEqual(
            p.noaa_sessions.interview_link("1234567890123456", 2022, 1),
            p.noaa_sessions.interview_link("1234567890123456", 2023, 1),
        )

    def test_approved_years_only(self):
        with self.assertRaises(ValueError):
            p.checked_archive(archive("trip_20241.csv"), 2024)

    def test_archive_year_conflict(self):
        with self.assertRaises(ValueError):
            p.checked_archive(archive("trip_20221.csv"), 2023)

    def test_unpacked_cap(self):
        with patch.object(p, "UNPACKED_LIMIT", 1), self.assertRaises(ValueError):
            p.checked_archive(archive("trip_20231.csv"), 2023)

    def test_exact_label_conflict(self):
        with self.assertRaises(ValueError):
            p.summarize([row("noaa_sp_code:8777020105", "BLUE CATFISH", "p", "i")])

    def test_distinct_union_not_species_sum(self):
        rows = [
            row("noaa_sp_code:8777020105", "CHANNEL CATFISH", "same", "a"),
            row("noaa_sp_code:8776010101", "COMMON CARP", "same", "b"),
        ]
        a = p.summarize(rows)
        self.assertEqual(a["union_ready_interviews"], 2)
        self.assertEqual(a["union_ready_party_clusters"], 1)

    def test_filter_does_not_infer_target_from_outcomes(self):
        candidate = row("unknown", "CATFISH", "p", "key")
        candidate["outcomes"] = {"noaa_sp_code:8777020105": {"count": 3}}
        self.assertEqual(p.reviewed_candidates([candidate]), [])

    def test_partial_target_intent_remains_unknown(self):
        candidate = row("noaa_sp_code:8777020105", "CHANNEL CATFISH", "p", "key")
        candidate["context"]["source_target_codes"].append("unknown")
        candidate["context"]["source_target_labels"].append("CATFISH")
        result = p.reviewed_candidates([candidate])[0]
        self.assertEqual(result["target_taxa"], ["Ictalurus punctatus"])
        self.assertEqual(
            result["context"]["historical_exact_target_review"]["unreviewed_codes"], ["unknown"]
        )

    def test_exact_herb_targets_and_no_subspecies(self):
        rows = [
            row("noaa_sp_code:8849010108", "EYESTRIPED SURGEONFISH", "p", "a"),
            row("noaa_sp_code:8849010118", "CONVICT TANG", "q", "b"),
        ]
        result = p.reviewed_candidates(rows)
        self.assertEqual(result[0]["target_taxa"], ["Acanthurus dussumieri"])
        self.assertEqual(result[1]["target_taxa"], ["Acanthurus triostegus"])
        self.assertEqual(
            result[1]["context"]["historical_exact_target_review"]["life_stage"], "unknown"
        )

    def test_herb_code_wrong_label_rejected(self):
        with self.assertRaises(ValueError):
            p.reviewed_candidates([row("noaa_sp_code:8849010118", "SURGEONFISH GENUS", "p", "key")])

    def test_review_preserves_all_other_fields(self):
        import copy

        source = row("noaa_sp_code:8849010108", "EYESTRIPED SURGEONFISH", "p", "key")
        source.update(
            outcomes={"noaa_sp_code:other": {"count": 0}},
            country="US",
            region="Oceania",
            effort=2.5,
            flags=["marine_survey"],
        )
        old = copy.deepcopy(source)
        reviewed = p.reviewed_candidates([source])[0]
        for key in old:
            if key != "context":
                self.assertEqual(reviewed[key], old[key])
        for key in old["context"]:
            self.assertEqual(reviewed["context"][key], old["context"][key])

    def test_unknown_label_not_promoted(self):
        a = p.summarize([row("unidentified", "CATFISH", "p", "i")])
        self.assertEqual(a["union_ready_party_clusters"], 0)

    def test_ready_mask_preserved(self):
        a = p.summarize([row("noaa_sp_code:8777020105", "CHANNEL CATFISH", "p", "i", False)])
        self.assertEqual(a["targets"]["noaa_sp_code:8777020105"]["raw_interviews"], 1)
        self.assertEqual(a["union_ready_interviews"], 0)

    def test_resume_never_network_even_halted(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            manifest = {"status": "halted", "archives": [], "wire_body_bytes": 12}
            (path / "manifest.json").write_text(json.dumps(manifest))
            with patch("urllib.request.build_opener", side_effect=AssertionError("network")):
                self.assertEqual(p.collect(path), manifest)
            with self.assertRaises(ValueError):
                p.load_pilot(path, None)

    def test_historical_source_identity_not_2024(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            assets = []
            for year in (2022, 2023):
                data = archive(f"trip_{year}1.csv")
                path = f"{year}.zip"
                (root / path).write_bytes(data)
                assets.append(
                    {
                        "path": path,
                        "year": year,
                        "bytes": len(data),
                        "sha256": hashlib.sha256(data).hexdigest(),
                    }
                )
            (root / "manifest.json").write_text(
                json.dumps({"status": "complete", "archives": assets})
            )

            def prepare(_payload, factory, *, year):
                return [factory("noaa_mrip2024", year)], 0

            def factory(source, key):
                result = row("noaa_sp_code:8777020105", "CHANNEL CATFISH", "p", str(key))
                result["source_id"] = source
                return result

            with (
                patch.object(p.noaa_sessions, "prepare", side_effect=prepare),
                patch.object(p, "ARCHIVE_PINS", {a["year"]: a["sha256"] for a in assets}),
            ):
                rows, _, _ = p.load_pilot(root, factory)
            self.assertEqual({r["source_id"] for r in rows}, {"noaa_mrip2022", "noaa_mrip2023"})

    def test_nonempty_incomplete_no_reset(self):
        with tempfile.TemporaryDirectory() as directory:
            (Path(directory) / "partial").write_text("bytes")
            with self.assertRaises(ValueError):
                p.collect(directory)

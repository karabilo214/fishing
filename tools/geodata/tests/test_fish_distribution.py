"""Basin context preparation preserves scope, identities and source integrity."""

import gzip
import hashlib
import json
import sqlite3
import tempfile
import unittest
import zipfile
from pathlib import Path
from xml.sax.saxutils import escape

import numpy as np
import pyogrio
from shapely.geometry import Polygon
from tools.geodata.fish_distribution import NS, prepare, worksheet


class FishDistributionTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name)
        self.catalog = self.directory / "catalog.sqlite"
        self.extinct = self.directory / "extinct.sqlite"
        with sqlite3.connect(self.catalog) as c:
            c.execute("CREATE TABLE species(id TEXT, scientific_name TEXT, extinct INTEGER)")
            c.execute("INSERT INTO species VALUES ('known-id','Rutilus rutilus',0)")
        with sqlite3.connect(self.extinct) as c:
            c.execute("CREATE TABLE records(payload TEXT)")
            c.execute(
                "INSERT INTO records VALUES (?)",
                (json.dumps({"scientific_name": "Psephurus gladius", "extinct": True}),),
            )

    def source(self, bad_basin=False):
        path = self.directory / "Basin_202412_3364.shp"
        pyogrio.raw.write(
            path,
            [Polygon([(24, 60), (25, 60), (25, 62), (24, 62), (24, 60)]).wkb],
            [
                np.array(["B1"], dtype=object),
                np.array(["Oulu"], dtype=object),
                np.array(["Palearctic"], dtype=object),
            ],
            ["basin_d", "basin", "bggrph_"],
            crs="EPSG:4326",
            geometry_type="Polygon",
            driver="ESRI Shapefile",
        )
        headers = [
            "cas_info",
            "year_description",
            "references",
            "authorship",
            "valid_name",
            "class",
            "order",
            "family",
            "basin",
        ]
        rows = [headers] + [
            [
                "",
                "2024",
                "reference",
                "",
                name,
                "Actinopteri",
                "Cypriniformes",
                "Leuciscidae",
                "missing" if bad_basin else "Oulu",
            ]
            for name in ["Rutilus rutilus", "Newgenus newspecies", "Psephurus gladius"]
        ]
        strings = list(dict.fromkeys(value for row in rows for value in row))
        workbook = self.directory / "cas_freshwater_202412.xlsx"
        with zipfile.ZipFile(workbook, "w") as archive:
            archive.writestr(
                "xl/sharedStrings.xml",
                '<sst xmlns="'
                + NS[1:-1]
                + '">'
                + "".join("<si><t>" + escape(s) + "</t></si>" for s in strings)
                + "</sst>",
            )
            archive.writestr(
                "xl/worksheets/sheet1.xml",
                '<worksheet xmlns="'
                + NS[1:-1]
                + '"><sheetData>'
                + "".join(
                    "<row>"
                    + "".join(
                        f'<c r="{chr(65 + j)}{i + 1}" t="s"><v>{strings.index(value)}</v></c>'
                        for j, value in enumerate(row)
                    )
                    + "</row>"
                    for i, row in enumerate(rows)
                )
                + "</sheetData></worksheet>",
            )
        files = []
        for path in sorted(self.directory.glob("Basin_202412_3364.*")) + [workbook]:
            files.append(
                {
                    "key": path.name,
                    "checksum": "md5:"
                    + hashlib.md5(path.read_bytes(), usedforsecurity=False).hexdigest(),
                }
            )
        (self.directory / "zenodo-record.json").write_text(
            json.dumps(
                {"id": 19511163, "metadata": {"license": {"id": "cc-by-4.0"}}, "files": files}
            )
        )
        return workbook

    def test_exact_identity_unknown_taxa_and_extinction_are_distinct(self):
        workbook = self.source()
        self.assertEqual(len(list(worksheet(workbook))), 3)
        output = self.directory / "prepared.gz"
        audit = prepare(self.directory, self.catalog, self.extinct, output)
        self.assertEqual(audit["source_species"], 3)
        self.assertEqual(audit["catalog_matched"], 1)
        self.assertEqual(audit["catalog_unresolved"], 1)
        self.assertEqual(audit["excluded_extinct"], 1)
        with gzip.open(output, "rt") as handle:
            rows = [json.loads(line) for line in handle]
        self.assertEqual(
            rows[0]["dataset"]["scope"], "drainage_basin_context_not_waterbody_presence"
        )
        self.assertEqual(rows[2]["biological_species_id"], "known-id")
        self.assertIsNone(rows[3]["biological_species_id"])
        self.assertEqual(rows[2]["basins"], ["B1"])

    def test_unmapped_basin_never_silently_drops_a_link(self):
        self.source(bad_basin=True)
        with self.assertRaisesRegex(ValueError, "Unknown basin"):
            prepare(self.directory, self.catalog, self.extinct, self.directory / "out.gz")

    def test_changed_source_is_rejected_before_preparation(self):
        workbook = self.source()
        with workbook.open("ab") as handle:
            handle.write(b"modified")
        with self.assertRaisesRegex(ValueError, "checksum mismatch"):
            prepare(self.directory, self.catalog, self.extinct, self.directory / "out.gz")


if __name__ == "__main__":
    unittest.main()

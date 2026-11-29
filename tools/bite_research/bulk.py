"""Import source-scoped biological tables without AI or unjustified averages."""

import hashlib
import json
import math
import re
import sqlite3
from contextlib import closing
from pathlib import Path

TABLES = {
    "ecology": {
        "fields": "Neritic SupraLittoralZone Saltmarshes LittoralZone TidePools Intertidal "
        "SubLittoral Caves Oceanic Epipelagic Mesopelagic Bathypelagic Abyssopelagic Hadopelagic "
        "Estuaries Mangroves MarshesSwamps CaveAnchialine Stream Lakes Cave Cave2 Herbivory2 "
        "FeedingType DietTroph DietSeTroph FoodTroph FoodSeTroph Solitary Schooling "
        "SchoolingFrequency SchoolingLifestage Shoaling ShoalingFrequency ShoalingLifestage "
        "Benthic Sessile Mobile Demersal Pelagic SoftBottom Sand Coarse Fine Silt Mud Detritus "
        "HardBottom Rocky Rubble Gravel Macrophyte SeaGrassBeds CoralReefs ReefExclusive "
        "DropOffs ReefFlats Lagoons Burrows Tunnels Crevices Vegetation Leaves Stems Roots "
        "Driftwood RicePaddies Circadian1 Circadian2 Circadian3 BioAspect1 BioAspect2 BioAspect3",
        "refs": "EcologyRefNo HabitatsRef HerbivoryRef FeedingTypeRef DietRef FoodRef "
        "AssociationRef SchoolShoalRef SubstrateRef SpecialHabitatRef CircadianRef CircadianAlsoRef",
    },
    "spawning": {
        "fields": "SpawningGround Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec GSI "
        "PercentFemales TempLow TempHigh FecundityMin FecundityMax SpawningCycles "
        "GestationMin GestationMax LengthOffspringMin LengthOffspringMax RelFecundityMin "
        "RelFecundityMean RelFecundityMax LengthMin LengthMax LengthType Number",
        "refs": "SpawningRefNo SourceRef SexRmodRef FecundityRef SpCycleRef GestationMinRef "
        "GestationMaxRef LengthOffMinRef LengthOffMaxRef FecunMinRef FecunMeanRef FecunMaxRef",
    },
    "maturity": {
        "fields": "Sex AgeMatMin AgeMatMin2 tm Number r2 SE_tm SD_tm LCL_tm UCL_tm "
        "LengthMatMin LengthMatMin2 Type1 Lm LCL_Lm UCL_Lm LmaxLm LmaxLmType LmaxStudy "
        "LmaxStudyType SE_Lm SD_Lm",
        "refs": "MaturityRefNo AgeMatRef LengthMatRef LmaxLmRef",
    },
    "oxygen": {
        "fields": "TestCode Weight Number Sex Temp Salinity Oxygen Oxygenmgl OxygenCons "
        "MetabolicLevel AppliedStress SwimmingSpeed",
        "refs": "OxygenRefNo DataRef FamilyOxRef SpeciesOxRef",
    },
    "popgrowth": {
        "fields": "Sex Data Loo Number r2 SE_Loo SD_Loo LCL_Loo UCL_Loo TLinfinity K "
        "SE_K SD_K LCL_K UCL_K to SE_to SD_to LCL_to UCL_to Type MethodGrowth Winfinity "
        "SourceWinfinity b C tmax tm M MethodM Mquality Number_M Lm LmSex TypeLm LmMale "
        "LmFemale YearStart YearEnd GrowthEnviron Temperature DeltaT Rm",
        "refs": "PopGrowthRef DataSourceRef tmaxRef MRef unsexedRef TempRef",
    },
    "reproduc": {
        "fields": "ReproMode Fertilization MatingSystem MonogamyType MatingQuality "
        "SpawnAgg Spawning BatchSpawner RepGuild1 RepGuild2 ParentalCare ParentalCareQ RepAquarium",
        "refs": "ReproducRefNo MatingRefNo SpawnAggRef SpawnModRef ParentalCareRef RepAquaRef",
    },
    "diet": {
        "fields": "DietCode SampleStage SampleSize YearStart YearEnd January February March "
        "April May June July August September October November December Method MethodType "
        "PercentEmpty Troph seTroph SizeMin SizeMax SizeType FishLength",
        "refs": "DietRefNo",
    },
    "diet_items": {
        "fields": "DietCode FoodI FoodII FoodIII Stage DietPercent ItemName DietSpeccode "
        "DietSpeccodeSLB PreyTroph PreySeTroph",
        "refs": "DietRefNo",
    },
    "poplw": {
        "fields": "LengthMin LengthMax Type LmaxCompare Number Sex a aTL b CoeffDetermination "
        "SEa SEb SDa SDb LCLa UCLa LCLb UCLb Method SpecimenType",
        "refs": "PopLWRef DataRef",
    },
}
CONTEXT = "StockCode C_Code E_CODE E_Code Sex SampleStage YearStart YearEnd Type LengthType".split()


def encoded(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, allow_nan=False)


def catalog_mapping(path):
    path = Path(path).resolve()
    if not path.is_file():
        raise ValueError("Bulk catalog does not exist")
    mapping = {}
    with closing(sqlite3.connect(path.as_uri() + "?mode=ro", uri=True)) as db:
        for (payload,) in db.execute("SELECT payload FROM species"):
            row = json.loads(payload)
            if row.get("extinct") is True:
                continue
            for item in row.get("source_records", []):
                if item.get("provider") != "fishbase":
                    continue
                key = item["taxon_id"].split(":")[-1]
                if key in mapping and mapping[key] != row["id"]:
                    raise ValueError("Bulk catalog contains ambiguous FishBase identifiers")
                mapping[key] = row["id"]
    return mapping


def scalar(value):
    if value is None:
        return None
    if isinstance(value, float) and not math.isfinite(value):
        raise ValueError("Bulk source contains a nonfinite measurement")
    if not isinstance(value, str | int | float | bool):
        raise ValueError("Bulk source contains a nonscalar field")
    if isinstance(value, str) and (len(value) > 200 or "@" in value):
        raise ValueError("Bulk coded field contains unexpected free text")
    return value


def diet_parent_index(rows):
    parents = {}
    fields = set(
        TABLES["diet"]["fields"].split()
        + TABLES["diet"]["refs"].split()
        + CONTEXT
        + ["SpecCode", "Speccode"]
    )
    for row in rows:
        key = str(row["DietCode"])
        if key not in parents:
            parents[key] = row
        elif parents[key] is not None:
            if {f: row.get(f) for f in fields} != {f: parents[key].get(f) for f in fields}:
                parents[key] = None
    return parents


def source_fields(row, fields, flags):
    output = {}
    for field in fields:
        if row.get(field) is None:
            continue
        try:
            output[field] = scalar(row[field])
        except ValueError:
            flags.append({"field": field, "reason": "invalid_or_free_text_source_value"})
    return output


def normalize_table(name, rows, mapping, diet_parents=None):
    spec = TABLES[name]
    records, seen = [], set()
    stats = {
        "source_rows": len(rows),
        "records": 0,
        "unmapped_species": 0,
        "empty_rows": 0,
        "exact_duplicate_rows": 0,
        "missing_diet_parent": 0,
        "ambiguous_diet_parent": 0,
        "rows_with_invalid_fields": 0,
    }
    for row in rows:
        if name == "diet_items":
            parent = (diet_parents or {}).get(str(row.get("DietCode")))
            if parent is None:
                key = str(row.get("DietCode"))
                stats[
                    "ambiguous_diet_parent"
                    if key in (diet_parents or {})
                    else "missing_diet_parent"
                ] += 1
                continue
            # DietSpeccode identifies prey, never the fish whose diet is being measured.
            subject = parent.get("Speccode", parent.get("SpecCode"))
            context_row = {**parent, **row}
        else:
            subject = row.get("SpecCode", row.get("Speccode"))
            context_row = row
        provider_id = str(subject)
        if provider_id not in mapping:
            stats["unmapped_species"] += 1
            continue
        flags = []
        values = source_fields(row, spec["fields"].split(), flags)
        references = source_fields(context_row, spec["refs"].split(), flags)
        context = source_fields(context_row, CONTEXT, flags)
        if flags:
            stats["rows_with_invalid_fields"] += 1
        if not values:
            stats["empty_rows"] += 1
            continue
        source_id = row.get("AutoCtr", row.get("autoctr", row.get("DietCode")))
        payload = {
            "species_id": mapping[provider_id],
            "provider_taxon_id": "fishbase:" + provider_id,
            "source_table": name,
            "source_row_id": str(source_id) if source_id is not None else None,
            "values": values,
            "context": context,
            "references": references,
            "region": "unknown" if context.get("C_Code") is None else "source_country_code",
            "units_status": "source_units_require_validation",
            "eligible_for_index": False,
            "index_delta": None,
            "effect_strength": None,
            "outcome": "biological_measurement_or_attribute",
            "quality_flags": flags,
        }
        key = hashlib.sha256(encoded(payload).encode()).hexdigest()
        if key in seen:
            stats["exact_duplicate_rows"] += 1
            continue
        seen.add(key)
        records.append(("biological_fact", key, payload))
    stats["records"] = len(records)
    stats["covered_species"] = len({record[2]["species_id"] for record in records})
    return records, stats


def collect_bulk(store, http, args):
    if not re.fullmatch(r"\d{2}\.\d{2}", args.snapshot) or not args.permission_reference:
        raise ValueError("Bulk requires a pinned snapshot and confirmed permission")
    try:
        import pyarrow as pa
        import pyarrow.parquet as pq
    except ImportError:
        raise ValueError("Bulk requires requirements-species.txt") from None
    mapping = catalog_mapping(args.catalog)
    names = list(dict.fromkeys(args.table or TABLES))
    if "diet_items" in names and "diet" not in names:
        names.insert(0, "diet")
    # Resolve the parent table before dependent diet items, regardless of CLI ordering.
    names.sort(key=lambda name: name != "diet")
    report = {
        "schema": "fishtactix.bulk-biology/v1",
        "tables": [],
        "ai_calls": 0,
        "downloaded_body_bytes": 0,
        "mapped_catalog_species": len(mapping),
        "snapshot": args.snapshot,
    }
    parents = {}
    for name in names:
        url = (
            f"https://data.source.coop/cboettig/fishbase/fb/v{args.snapshot}/parquet/{name}.parquet"
        )
        raw = http.get(url, 100 * 1024 * 1024)
        report["downloaded_body_bytes"] += len(raw)
        table = pq.read_table(pa.BufferReader(raw))
        species_column = "SpecCode" if "SpecCode" in table.column_names else "Speccode"
        required = {"DietCode"} if name == "diet_items" else {species_column}
        if not required <= set(table.column_names):
            raise ValueError("Bulk FishBase table schema changed")
        rows = table.to_pylist()
        if name == "diet":
            parents = diet_parent_index(rows)
        records, stats = normalize_table(name, rows, mapping, parents)
        source = {
            "id": "fishbase_structured",
            "category": "scientific_publication",
            "url": "https://data.source.coop/cboettig/fishbase/",
            "rights": "permission",
            "version": args.snapshot,
            "permission_reference": args.permission_reference,
            "rights_url": "https://fishbaseapi.readme.io/reference/license",
        }
        store.replace_asset(source, url, raw, records)
        report["tables"].append({"table": name, "bytes": len(raw), **stats})
    report["records"] = sum(t["records"] for t in report["tables"])
    report["covered_species"] = store.db.execute(
        "SELECT COUNT(DISTINCT json_extract(payload,'$.species_id')) FROM records "
        "WHERE kind='biological_fact' AND json_extract(payload,'$.source_id')='fishbase_structured'"
    ).fetchone()[0]
    return report

"""Species-specific evidence cards and targeted gaps, without inventing bite effects."""

import json
import os
import re
import sqlite3
import tempfile
from collections import Counter, defaultdict
from contextlib import closing
from pathlib import Path

if __package__:
    from .extractor import normalized, sha
    from .knowledge import write_json
else:
    from extractor import normalized, sha
    from knowledge import write_json

FACTORS = {
    "water_temperature": ("Температура воды", "water temperature", "P0"),
    "daily_activity": ("Время суток", "diel feeding activity daylight angling", "P0"),
    "pressure": ("Давление", "barometric pressure angling catch rate", "P0"),
    "wind": ("Ветер", "wind direction speed angling catch rate", "P0"),
    "rain": ("Осадки", "rainfall angling catch per unit effort", "P1"),
    "season": ("Сезон", "seasonal feeding activity angling catch", "P0"),
    "spawning": ("Нерест", "spawning feeding angling catch rate", "P0"),
    "dissolved_oxygen": ("Растворённый кислород", "dissolved oxygen feeding angling catch", "P1"),
    "habitat": ("Глубина и укрытия", "habitat depth vegetation angling catch rate", "P0"),
    "water_level_flow": ("Уровень и течение", "water level discharge movement angling", "P1"),
    "moon": ("Луна", "lunar phase angling catch per unit effort", "P1"),
}
CANDIDATE_FACTORS = {
    "spawning_temperature": {"water_temperature", "spawning"},
    "spawning_season": {"season", "spawning"},
    "feeding_activity_phase": {"daily_activity"},
}
TABLE_FACTORS = {"oxygen": {"water_temperature", "dissolved_oxygen"}, "ecology": {"habitat"}}


def import_notes(store, taxon, text, notes, archive_url, archive_sha256):
    """Ground curated annotations; keep hashes and spans, never supporting quotations."""
    providers = [r for r in taxon["source_records"] if r["provider"] == "fishbase"]
    if len(providers) != 1:
        raise ValueError("Pilot notes require an unambiguous FishBase identity")
    fishbase_id = providers[0]["taxon_id"]
    if not re.fullmatch(r"[a-f0-9]{64}", archive_sha256):
        raise ValueError("Pilot archive checksum is invalid")
    text = normalized(text)
    reference_ids = {
        int(number)
        for group in re.findall(r"\bRef\.\s*([0-9,\s]+)", text)
        for number in re.findall(r"\d+", group)
    }
    url = "https://www.fishbase.se/summary/" + fishbase_id.split(":")[-1]
    records = []
    for item in notes:
        if set(item) != {
            "factor",
            "attribute",
            "activity_kind",
            "life_stage",
            "summary_ru",
            "quote",
            "references",
        }:
            raise ValueError("Pilot note fields are invalid")
        quote = normalized(item["quote"])
        start = text.find(quote)
        if len(quote) < 20 or start < 0:
            raise ValueError("Pilot supporting fragment is not present in its species material")
        if item["factor"] not in FACTORS or item["activity_kind"] not in {
            "feeding",
            "general_activity",
            "spawning",
            "habitat",
            "physiology",
            "movement",
        }:
            raise ValueError("Pilot note factor or activity kind is invalid")
        if any(
            not isinstance(ref, int)
            or isinstance(ref, bool)
            or ref <= 0
            or ref not in reference_ids
            for ref in item["references"]
        ):
            raise ValueError("Pilot reference identifier was not found in its source text")
        data = {key: value for key, value in item.items() if key != "quote"}
        data.update(
            species_id=taxon["id"],
            scientific_name=taxon["scientific_name"],
            provider_taxon_id=fishbase_id,
            source_locator=url,
            source_archive_url=archive_url,
            source_archive_sha256=archive_sha256,
            source_text_sha256=sha(text),
            quote_sha256=sha(quote),
            span_start=start,
            span_end=start + len(quote),
            region="unknown",
            evidence_type="biological_source_description",
            prepared_by="codex_assistant",
            review_status="requires_primary_source_review",
            direction_for_index="not_established",
            index_delta=None,
            eligible_for_index=False,
        )
        key = sha(json.dumps(data, sort_keys=True, ensure_ascii=False))
        records.append(("pilot_note", key, data))
    source = {
        "id": "fishbase_pilot_notes",
        "category": "scientific_publication",
        "url": "https://www.fishbase.se/",
        "rights": "permission",
        "version": "26.06",
        "permission_reference": "owner-confirmed:2026-11-29",
    }
    return store.replace_asset(source, url + "#pilot-notes=v1", text.encode(), records)


def factor_card(factor, candidates, facts, notes):
    relevant_candidates = [
        c for c in candidates if factor in CANDIDATE_FACTORS.get(c["kind"], set())
    ]
    relevant_facts = [f for f in facts if factor in TABLE_FACTORS.get(f["source_table"], set())]
    relevant_notes = [n for n in notes if n["factor"] == factor]
    # A temporal spawning description is never feeding activity evidence.
    if factor == "daily_activity":
        relevant_notes = [
            n for n in relevant_notes if n["activity_kind"] in {"feeding", "general_activity"}
        ]
    if factor == "dissolved_oxygen":
        relevant_facts = [f for f in relevant_facts if f["values"].get("Oxygenmgl") is not None]
    if factor == "water_temperature":
        relevant_facts = [f for f in relevant_facts if f["values"].get("Temp") is not None]
    available = bool(relevant_candidates or relevant_facts or relevant_notes)
    return {
        "factor": factor,
        "label_ru": FACTORS[factor][0],
        "evidence_status": "biological_proxy_requires_review"
        if available
        else "no_evidence_in_loaded_materials",
        "candidate_ids": [c["candidate_id"] for c in relevant_candidates],
        "fact_ids": [f["record_id"] for f in relevant_facts],
        "note_ids": [n["note_id"] for n in relevant_notes],
        "direction_for_index": "not_established",
        "index_delta": None,
        "direct_catch_effect_verified": False,
    }


def build_card(taxon, entry, facts, candidates, notes):
    factors = [factor_card(factor, candidates, facts, notes) for factor in FACTORS]
    return {
        "species_id": taxon["id"],
        "scientific_name": entry["scientific_name"],
        "label_ru": entry["label_ru"],
        "provider_ids": [r["taxon_id"] for r in taxon["source_records"]],
        "extinction_status": taxon.get("extinction_status", "unknown"),
        "source_locators": sorted(
            {f["asset_url"] for f in facts} | {n["source_locator"] for n in notes}
        ),
        "factors": factors,
        "notes": notes,
        "biological_candidates": candidates,
        "structured_coverage": dict(Counter(f["source_table"] for f in facts)),
        "reference_ids": sorted(
            {
                ref
                for c in candidates
                for ref in c.get("references", {}).values()
                if isinstance(ref, int)
            }
            | {ref for n in notes for ref in n["references"]}
        ),
        "eligible_for_index": False,
        "index_delta": None,
        "source_independence": "not_established; FishBase summaries may reuse the same reference",
    }


def gaps_for(cards):
    rows = []
    for card in cards:
        for factor in card["factors"]:
            identifier = factor["factor"]
            rows.append(
                {
                    "species_id": card["species_id"],
                    "scientific_name": card["scientific_name"],
                    "label_ru": card["label_ru"],
                    "factor": identifier,
                    "priority": FACTORS[identifier][2],
                    "available_evidence": factor["evidence_status"],
                    "missing": [
                        "primary_source_review",
                        "direct_catch_or_effort_outcome",
                        "region_and_waterbody_scope",
                        "effect_size_and_uncertainty",
                    ],
                    "query": f'"{card["scientific_name"]}" {FACTORS[identifier][1]}',
                    "required_fields": [
                        "species",
                        "region",
                        "date_and_local_time",
                        "factor_values",
                        "fishing_effort",
                        "catch_including_zero",
                        "method_and_bait",
                        "season_and_life_stage",
                        "reference_and_sampling_design",
                    ],
                    "status": "research_required_not_a_confirmed_negative_effect",
                }
            )
    return rows


def markdown_report(cards, gaps):
    lines = [
        "# Пилотные карточки закономерностей",
        "",
        f"Рабочая исследовательская выборка. Число видов: {len(cards)}. Это не ограничение будущего справочника или географии продукта.",
        "",
        f"Выделено видовых вопросов: {len(gaps)}. Это не число обязательных запросов к источникам или модели.",
        "",
        "Все сведения ниже — кандидаты. Знак и величина влияния на клёв не установлены. Нерест, общая активность и кормление различаются; бытовое имя не заменяет научный вид. Статус blocked означает ограничение применения к индексу или вопрос качества, а не опровержение описания.",
        "",
        "## Покрытие",
        "",
        "| Вид | Структурированных строк | Кандидатов | Описательных заметок | Проверенные +/− к клёву |",
        "|---|---:|---:|---:|---|",
    ]
    for card in cards:
        lines.append(
            f"| {card['label_ru']} | {sum(card['structured_coverage'].values())} | "
            f"{len(card['biological_candidates'])} | {len(card['notes'])} | Нет |"
        )
    lines.extend(
        [
            "",
            "## Пробелы по факторам",
            "",
            "| Фактор | Видов с биологическими сведениями | Требуется исследовать эффект клёва | Приоритет |",
            "|---|---:|---:|---|",
        ]
    )
    for factor, (label, _, priority) in FACTORS.items():
        available = sum(
            next(f for f in c["factors"] if f["factor"] == factor)["evidence_status"]
            != "no_evidence_in_loaded_materials"
            for c in cards
        )
        lines.append(
            f"| {label} | {available}/{len(cards)} | {len(cards)}/{len(cards)} | {priority} |"
        )
    lines.extend(
        [
            "",
            "Отсутствие сведений в загруженных материалах не означает отсутствие закономерности в природе. "
            "Приоритеты — порядок дальнейшего поиска, не веса индекса. Пробелы не равны числу запросов: сначала ищутся общие исследования по фактору с несколькими видами, затем закрываются оставшиеся видовые вопросы.",
            "",
        ]
    )
    for card in cards:
        lines.extend(
            [
                f"## {card['label_ru']} — {card['scientific_name']}",
                "",
                f"FishTactix ID: `{card['species_id']}`. Источники вида: "
                + ", ".join(card["provider_ids"])
                + ".",
                "",
                "### Из описания источника",
                "",
            ]
        )
        if not card["notes"]:
            lines.append("Описательные заметки не подготовлены.")
        for note in card["notes"]:
            refs = ", ".join(
                f"[FishBase ref. {ref}](https://www.fishbase.se/references/FBRefSummary.php?ID={ref})"
                for ref in note["references"]
            )
            lines.append(
                f"- {note['summary_ru']} Действие: `{note['activity_kind']}`, стадия: `{note['life_stage']}`. "
                f"[Сводка FishBase]({note['source_locator']}). Ссылки для проверки: {refs or 'не указаны'}."
            )
        lines.extend(["", "### Примеры региональных записей нереста", ""])
        examples = sorted(
            [
                c
                for c in card["biological_candidates"]
                if c["kind"] in {"spawning_season", "spawning_temperature"}
            ],
            key=lambda c: (
                c["scope"].get("country_iso_alpha2") or "ZZZ",
                c["kind"],
                c["candidate_id"],
            ),
        )[:6]
        for candidate in examples:
            country = candidate["scope"].get("country_iso_alpha2") or "регион неизвестен"
            if candidate["kind"] == "spawning_season":
                months = [str(m["month"]) for m in candidate["data"]["months"] if m["presence"]]
                detail = "месяцы с отмеченным нерестом: " + ", ".join(months)
            else:
                lower, upper = candidate["data"]["lower_k"], candidate["data"]["upper_k"]
                low = f"{lower - 273.15:.6g}" if lower is not None else "нет данных"
                high = f"{upper - 273.15:.6g}" if upper is not None else "нет данных"
                detail = f"исходный диапазон температуры нереста: {low}…{high} °C"
            refs = ", ".join(
                f"[FishBase ref. {ref}](https://www.fishbase.se/references/FBRefSummary.php?ID={ref})"
                for ref in candidate.get("references", {}).values()
            )
            issues = ", ".join(candidate.get("blocking_issues", [])) or "требует ревью"
            lines.append(
                f"- {country}: {detail}. Запись `{candidate['candidate_id']}`; "
                f"статус `{candidate['status']}`, вопросы: `{issues}`. "
                f"Ссылки: {refs or 'не указаны'}. Это не оптимум клёва."
            )
        if not examples:
            lines.append("Региональных записей в текущем наборе нет.")
        lines.extend(
            [
                "",
                "### Карта факторов",
                "",
                "| Фактор | Что найдено | Знак/поправка к индексу |",
                "|---|---|---|",
            ]
        )
        for factor in card["factors"]:
            availability = (
                "Есть биологические сведения; нужна проверка"
                if factor["evidence_status"] == "biological_proxy_requires_review"
                else "Нет сведений в текущей загрузке"
            )
            lines.append(f"| {factor['label_ru']} | {availability} | Не установлены |")
        lines.extend(
            [
                "",
                "### Следующее исследование",
                "",
                "Нужны первичные работы или обезличенные наблюдения с длительностью ловли, нулевыми уловами, "
                "условиями, методом и наживкой. Точные запросы по каждому пробелу — в `pilot-evidence-gaps.json`.",
                "",
            ]
        )
    lines.extend(
        [
            "## Ограничения",
            "",
            "Число строк и ссылок не устанавливает независимость исследований. Все заметки прошли сверку фрагментов с источником, "
            "но интерпретация и первичные работы ещё требуют проверки. Полные тексты и цитаты не сохраняются. "
            "Неизвестные часы, пороги, регион и знак эффекта не заполняются предположениями.",
            "",
        ]
    )
    return "\n".join(lines)


def generate_pilot(store, args):
    manifest = Path(args.pilot_file or Path(__file__).with_name("pilot_species.json")).resolve()
    entries = json.loads(manifest.read_text())
    names = [entry["scientific_name"] for entry in entries]
    if not 1 <= len(names) <= 20 or len(set(names)) != len(names):
        raise ValueError("Pilot requires 1..20 distinct scientific names")
    catalog_path, audit_path = Path(args.catalog).resolve(), Path(args.audit).resolve()
    if not catalog_path.is_file() or not audit_path.is_file():
        raise ValueError("Pilot requires existing catalog and biology audit")
    destination = Path(args.output_dir).resolve()
    if destination.exists() and not destination.is_dir():
        raise ValueError("Pilot output must be a directory")
    targets = [
        destination / name
        for name in ("pilot-fish-cards.json", "pilot-evidence-gaps.json", "pilot-fish-cards.md")
    ]
    if any(p in {store.path, catalog_path, audit_path, manifest} for p in targets):
        raise ValueError("Pilot output would overwrite an input")
    with closing(sqlite3.connect(catalog_path.as_uri() + "?mode=ro", uri=True)) as catalog:
        taxa = []
        for name in names:
            matches = catalog.execute(
                "SELECT payload FROM species WHERE scientific_name=?", (name,)
            ).fetchall()
            if len(matches) != 1:
                raise ValueError("Pilot scientific name is missing or ambiguous")
            taxon = json.loads(matches[0][0])
            if taxon.get("extinct") is True:
                raise ValueError("Extinct taxa cannot enter the pilot")
            taxa.append(taxon)
    ids = {r["id"] for r in taxa}
    facts, notes, candidates = defaultdict(list), defaultdict(list), defaultdict(list)
    for record_id, payload, url, checksum in store.db.execute(
        "SELECT r.id,r.payload,a.url,a.sha256 FROM records r JOIN assets a ON a.id=r.asset_id "
        "WHERE r.kind IN ('biological_fact','pilot_note') ORDER BY r.id"
    ):
        row = json.loads(payload)
        if row.get("species_id") not in ids:
            continue
        if "source_table" in row:
            row.update(record_id=record_id, asset_url=url, asset_sha256=checksum)
            facts[row["species_id"]].append(row)
        else:
            row["note_id"] = record_id
            notes[row["species_id"]].append(row)
    with closing(sqlite3.connect(audit_path.as_uri() + "?mode=ro", uri=True)) as audit:
        selected_ids = json.dumps(sorted(ids))
        normalized_ids = {
            row[0]: json.loads(row[1])["provenance"]["asset_sha256"]
            for row in audit.execute(
                "SELECT source_record_id,payload FROM normalized_facts "
                "WHERE species_id IN (SELECT value FROM json_each(?))",
                (selected_ids,),
            )
        }
        raw_ids = {f["record_id"]: f["asset_sha256"] for rows in facts.values() for f in rows}
        if raw_ids != normalized_ids:
            raise ValueError("Pilot audit is stale or incomplete for selected species")
        for key, payload in audit.execute(
            "SELECT id,payload FROM biological_candidates "
            "WHERE species_id IN (SELECT value FROM json_each(?)) ORDER BY id",
            (selected_ids,),
        ):
            row = json.loads(payload)
            row["candidate_id"] = key
            candidates[row["species_id"]].append(row)
    cards = [
        build_card(taxon, entry, facts[taxon["id"]], candidates[taxon["id"]], notes[taxon["id"]])
        for taxon, entry in zip(taxa, entries, strict=True)
    ]
    gaps = gaps_for(cards)
    report = {
        "format": "fishtactix.pilot-evidence/v1",
        "species_count": len(cards),
        "cards": cards,
        "new_external_model_calls": 0,
        "index_rules_activated": 0,
    }
    destination.mkdir(parents=True, exist_ok=True, mode=0o700)
    write_json(targets[0], report, store.path)
    shared_queries = [
        {
            "factor": factor,
            "query": "freshwater recreational angling " + definition[1],
            "strategy": "find multi-species studies first, then unresolved species gaps",
        }
        for factor, definition in FACTORS.items()
    ]
    write_json(
        targets[1],
        {
            "format": "fishtactix.evidence-gaps/v1",
            "gaps": gaps,
            "shared_queries": shared_queries,
            "queries_executed": 0,
        },
        store.path,
    )
    # Keep generated prose private and replace the previous artifact atomically.
    text = markdown_report(cards, gaps)

    with tempfile.NamedTemporaryFile(mode="w", dir=destination, delete=False) as stream:
        temporary = Path(stream.name)
        stream.write(text)
    os.replace(temporary, targets[2])
    return {
        "species": len(cards),
        "gaps": len(gaps),
        "source_notes": sum(len(c["notes"]) for c in cards),
        "biological_candidates": sum(len(c["biological_candidates"]) for c in cards),
        "new_external_model_calls": 0,
        "output_dir": str(destination),
    }

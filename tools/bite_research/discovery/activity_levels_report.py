"""Readable activity-only report for five-level held-out validation."""

from __future__ import annotations

import argparse
import html
import json
from pathlib import Path

from .validation_report import LABELS, table

LEVELS_RU = ("Очень низкая", "Низкая", "Средняя", "Высокая", "Очень высокая")
SOURCES = {
    "turunen2026-pike-cpue/seconds": "Щука, Финляндия",
    "turunen2022-perch-ice/seconds": "Окунь, Финляндия",
    "noaa_mrip/respondent_hours_at_intercept": "NOAA, морские интервью",
    "escanaba2021/person_seconds": "Escanaba",
    "monk2017/rod_seconds": "Monk",
    "ayu_personal_annual_diary/source_reported_elapsed_seconds": "Личный годовой дневник аю",
    "casting_staff_reports/source_reported_outing_window_seconds": "Casting, аю",
    "casting_personal_closed_interval/reported_window_hours": "Casting, проверенные личные интервалы",
    "gunma_personal_ayu/source_reported_elapsed_seconds": "Gunma, аю",
    "katsuki_ayu_cached/source_reported_elapsed_seconds": "Katsuki, аю",
}


def num(value):
    return "нет оценки" if value is None else f"{value:.2f}"


def percent(value):
    return f"{value * 100:.1f}%"


def render(report, folder):
    out = [
        "<h1>Проверка пяти уровней активности рыбы</h1>",
        "<p>Наблюдаемый улов задаёт активность в исходном протоколе. Проверяем, совпадает ли предсказанный уровень с наблюдаемым: <strong>очень низкая → низкая → средняя → высокая → очень высокая</strong>. Это отчёт об активности; пользовательский прогноз количества и вероятность поклёвки не рассчитываются.</p>",
        "<h2>Как определены уровни</h2>",
        "<p>Границы — эмпирические квантили 20/40/60/80% только обучающей части, отдельно для вида и сопоставимого источника/протокола. Известное усилие учитывается. Одинаковые итоги не разделяются искусственно, поэтому часть из пяти уровней может отсутствовать. При отсутствии изменчивости в обучении серия не получает выдуманных пяти уровней.</p>",
        "<p>Ошибка 1 означает промах на один уровень: например, наблюдаемая активность высокая, а модель показала среднюю. Числа в графе ошибки — расстояние между уровнями, а не количество рыб и не ошибка в баллах индекса.</p>",
        "<h2>Что сравнивается</h2>",
        "<p><strong>Типичный уровень</strong> — медианный уровень данного вида в обучающей части, постоянный для всех условий. Это прозрачная база для средней абсолютной ошибки. <strong>Новая модель</strong> обучена непосредственно на упорядоченных уровнях с обратным распространением ошибки. <strong>Текущие веса</strong> не переобучались: их относительная оценка монотонно переведена в уровни по обучающим наблюдениям.</p>",
        "<p>Сохранены исходные внешние разделения: целые водоёмы либо более поздние даты. Признаки, границы, калибровка и выбор эпох не используют внешний тест. Неподтверждённые метки места, включая штаты NOAA, не объявляются водоёмами. Числовая шкала продукта 10–85 не изменялась; исследовательский показатель класса 0–4 не выдаётся за новый числовой индекс.</p>",
    ]
    for scheme, title in (
        ("unseen_waterbody", "Новые водоёмы"),
        ("future_time", "Более поздние даты"),
    ):
        rows = []
        for run in report["runs"]:
            if run["scheme"] != scheme:
                continue
            for group in run["groups"]:
                base, model = group["median_level_baseline"], group["ordinal_activity_model"]
                ci = group["paired_level_error_vs_median"]["ci95_level_error_difference"]
                rows.append(
                    [
                        SOURCES.get(run["cohort"], run["cohort"]),
                        LABELS.get(group["group"], group["group"]),
                        "подтверждённые"
                        if group["spatial_scope"] == "verified_waterbody"
                        else "метки места, не подтверждённые водоёмы",
                        group["spatial_markers"],
                        group["test_rows"],
                        num(base["mean_absolute_level_error"]),
                        num(model["mean_absolute_level_error"]),
                        percent(base["exact_level_fraction"]),
                        percent(model["exact_level_fraction"]),
                        percent(model["within_one_level_fraction"]),
                        "нет пространственного интервала"
                        if ci is None
                        else f"{ci[0]:+.2f}…{ci[1]:+.2f}",
                    ]
                )
        out += [
            f"<h2>{title}</h2>",
            table(
                [
                    "Источник",
                    "Группа",
                    "Место",
                    "Мест",
                    "Наблюдений",
                    "Ошибка типичного уровня",
                    "Ошибка новой модели",
                    "Совпал типичный уровень",
                    "Совпал уровень модели",
                    "Модель в пределах ±1 уровня",
                    "95% интервал разницы ошибки (модель − типичный уровень)",
                ],
                rows,
            ),
        ]
    out += [
        "<p>Отрицательная разница означает меньшую ошибку модели. Интервалы повторяют целые пространственные единицы. Для одного места пространственного интервала нет. Интервалы непроверенных меток не доказывают перенос между водоёмами; малые выборки не являются основанием для выпуска.</p>",
        "<h2>Текущие веса и новая модель</h2>",
    ]
    rows = []
    for run in report["runs"]:
        for group in run["groups"]:
            frozen = group["frozen_model_on_covered_rows"]
            base = group["median_baseline_on_frozen_covered_rows"]
            rows.append(
                [
                    SOURCES.get(run["cohort"], run["cohort"]),
                    "новый водоём" if run["scheme"] == "unseen_waterbody" else "будущие даты",
                    LABELS.get(group["group"], group["group"]),
                    group["frozen_model_coverage_rows"],
                    "—" if base is None else num(base["mean_absolute_level_error"]),
                    "нет применимых факторов"
                    if frozen is None
                    else num(frozen["mean_absolute_level_error"]),
                ]
            )
    out.append(
        table(
            [
                "Источник",
                "Проверка",
                "Группа",
                "Охват текущих весов",
                "Ошибка типичного уровня на том же охвате",
                "Ошибка текущих весов",
            ],
            rows,
        )
    )
    out += ["<h2>Пять уровней без искусственного разделения одинаковых итогов</h2>"]
    for run in report["runs"]:
        for group in run["groups"]:
            model = group["ordinal_activity_model"]
            out += [
                f"<details><summary>{html.escape(SOURCES.get(run['cohort'], run['cohort']))} · {html.escape(run['scheme'])} · {html.escape(LABELS.get(group['group'], group['group']))}</summary>",
                table(
                    ["Уровень", "Наблюдалось в тесте", "Предсказано моделью"],
                    [
                        [
                            LEVELS_RU[i],
                            model["actual_level_counts"][i],
                            model["predicted_level_counts"][i],
                        ]
                        for i in range(5)
                    ],
                ),
                "<p>Матрица: строки — наблюдаемый уровень, столбцы — предсказанный.</p>",
                table(
                    ["Наблюдалось / предсказано", *LEVELS_RU],
                    [
                        [LEVELS_RU[i], *model["confusion_actual_rows_predicted_columns"][i]]
                        for i in range(5)
                    ],
                ),
                "</details>",
            ]
    out += [
        "<h2>Построчная проверка наблюдаемой активности</h2>",
        "<p>Для новых водоёмов показаны все строки; для временных тестов — первые десять по хешу, без выбора по ошибке. Полные сравнения — по ссылкам. Здесь нет прогноза количества: только наблюдаемый и предсказанный уровни.</p>",
    ]
    for run in report["runs"]:
        for fold in run["folds"]:
            filename = fold["fold_id"] + ".levels.json"
            records = json.loads((Path(folder) / filename).read_text())
            selected = (
                records
                if run["scheme"] == "unseen_waterbody"
                else sorted(records, key=lambda r: r["response_hash"])[:10]
            )
            rows = [
                [
                    r["response_hash"][:12],
                    LEVELS_RU[r["actual_activity_level"]],
                    LEVELS_RU[r["median_training_level"]],
                    LEVELS_RU[r["ordinal_model_level"]],
                    "нет оценки"
                    if r["frozen_model_level"] is None
                    else LEVELS_RU[r["frozen_model_level"]],
                ]
                for r in selected
            ]
            out += [
                f"<details><summary>{html.escape(SOURCES.get(run['cohort'], run['cohort']))} · {html.escape(fold['held_out'])} — {len(records)} наблюдений</summary>",
                f"<p><a href='{html.escape(filename, quote=True)}'>Полные уровни JSON</a></p>",
                table(
                    [
                        "Строка",
                        "Наблюдаемая активность",
                        "Типичный уровень",
                        "Новая модель",
                        "Текущие веса",
                    ],
                    rows,
                ),
                "<p>Число наблюдений в обучении: "
                + str(fold["training_rows"])
                + ". Исключено из оценки из-за отсутствия изменчивой обучающей серии / известного вида: "
                + str(sum(fold["test_target_exclusions"].values()))
                + ".</p>",
                "</details>",
            ]
    out += [
        "<h2>Вывод</h2>",
        "<p>Проверены именно уровни активности, включая новую модель с подходящей целью обучения. Устойчивого преимущества над типичным уровнем на независимых водоёмах пока не подтверждено. Для остальных четырёх групп не хватает проверенных многоводоёмных наблюдений. Результаты временных тестов остаются ретроспективными; подтверждённых правил для выпуска: 0.</p>",
    ]
    return (
        "<!doctype html><html lang='ru'><meta charset='utf-8'><meta name='viewport' content='width=device-width'><title>Уровни активности FishTactix</title><style>body{font:16px/1.5 system-ui,sans-serif;max-width:1400px;margin:32px auto;padding:0 20px;color:#17212b;background:#fff}h1,h2{line-height:1.25}h2{margin-top:32px}.scroll{overflow-x:auto}table{border-collapse:collapse;font-size:14px;width:100%;margin:16px 0}th,td{padding:9px 12px;text-align:left;border:1px solid #d8e0e5;vertical-align:top}th{background:#eef3f6}details{border:1px solid #d8e0e5;padding:12px;margin:10px 0}summary{cursor:pointer;font-weight:600}a{color:#185d8d}</style><body>"
        + "\n".join(out)
        + "</body></html>"
    )


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args(argv)
    args.output.write_text(render(json.loads(args.input.read_text()), args.input.parent))


if __name__ == "__main__":
    main()

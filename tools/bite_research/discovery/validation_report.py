"""Render a standalone, factual Russian validation report from immutable result JSON."""

from __future__ import annotations

import argparse
import html
import json
from pathlib import Path

LABELS = {
    "piscivores": "Рыбоядные",
    "benthic_invertebrate_feeders": "Донные",
    "planktivores": "Планктоноядные",
    "herbivores": "Растительноядные",
    "mixed_feeders": "Смешанное питание",
    "unassigned_diet": "Окунь: группа питания не определена",
}


def escape(value):
    return html.escape(str(value), quote=True)


def number(value, percent=False):
    if value is None:
        return "нет данных"
    return f"{value * 100:.1f}%" if percent else f"{value:.2f}"


def table(headers, rows):
    return (
        "<div class='scroll'><table><thead><tr>"
        + "".join(f"<th>{escape(h)}</th>" for h in headers)
        + "</tr></thead><tbody>"
        + "".join("<tr>" + "".join(f"<td>{escape(v)}</td>" for v in row) + "</tr>" for row in rows)
        + "</tbody></table></div>"
    )


def public_review(report):
    """Keep aggregate evidence; individual angler encoder labels remain local only."""
    result = json.loads(json.dumps(report))
    for run in result["runs"]:
        for fold in run["folds"]:
            model = fold["model"]
            model["categorical_level_counts"] = {
                k: len(v) for k, v in model.pop("categorical_levels").items()
            }
    return result


def render(report, folder):
    audit = report["audit"]
    sections = [
        "<h1>Проверка прогнозов улова</h1>",
        "<p>Эталон — фактическое количество из исходной записи. Средняя абсолютная ошибка (MAE) показывает среднее расстояние между прогнозом и фактом в рыбах. Чем меньше ошибка, тем лучше. Модель среднего улова — обученное отношение суммы уловов к сумме усилий для каждого вида, умноженное на усилие проверяемой записи.</p>",
        "<p><strong>Пригодность для приложения не подтверждена.</strong> Ошибки разных источников и протоколов не объединяются в одну мировую точность. Дробный прогноз — ожидаемое количество, а не обещание конкретного улова. Опубликованные количества аю не объявляются естественным индивидуальным уловом.</p>",
        "<h2>1. Аудит данных</h2>",
    ]
    assets = audit["source_assets"]
    sections += [
        table(
            ["Проверка", "Результат"],
            [
                ["Единиц в реестре", audit["scanned_units"]],
                ["Файлов проверено по размеру и SHA-256", assets["verified_inventory_entries"]],
                ["Несовпадений контрольных сумм", assets["checksum_mismatches"]],
                [
                    "Повторных записей одного содержимого в инвентаре",
                    assets["repeated_content_inventory_entries"],
                ],
                [
                    "Повторов идентификатора исходной записи / вида",
                    audit["duplicate_source_species_responses"],
                ],
                [
                    "Восстановлено исходных пар часов начала / окончания",
                    audit["original_source_clock_joins"],
                ],
                [
                    "Пригодных видовых откликов, включая отдельную диагностику окуня",
                    sum(audit["response_rows_by_group"].values()),
                ],
            ],
        ),
        "<p>Отсутствие повторов идентификаторов не доказывает независимость всех рыбалок. Связанные партии сохраняются вместе. Отсутствующий вид не превращается в нулевой улов; диапазоны количества не заменяются точками; неизвестные условия не заменяются нулями.</p>",
        "<h2>2. Проверка переноса</h2>",
        "<p>Новые водоёмы: один целый подтверждённый водоём исключён из обучения; процедура повторена для каждого водоёма. Неопределённые места исключены из обеих частей этой проверки. Будущие периоды: тестовые даты строго позже всех обучающих дат. Пересекающие границу связанные партии исключены из обучения.</p>",
    ]
    status = report.get("group_validation_status", {})
    sections += [
        table(
            [
                "Группа",
                "Выборок с проверкой новых водоёмов",
                "Тестовых видовых откликов",
                "Причина отсутствия",
            ],
            [
                [
                    LABELS.get(g, g),
                    value["lake_test_cohorts"],
                    value["new_lake_test_response_rows"],
                    "—"
                    if value["lake_test_cohorts"]
                    else "Недостаточно подтверждённых водоёмов с согласованными уловом и усилием",
                ]
                for g, value in status.items()
            ],
        ),
        "<p>Окунь с неопределённой по возрасту группой питания показан отдельной диагностикой; он не назначен рыбоядной группе ради численности. Штаты NOAA и хеши японских строк места водоёмами не считаются.</p>",
        "<h2>3. На каких факторах обучали</h2>",
        "<p>Общие факторы: циклический сезон и расчётная освещённость Луны на полдень UTC календарной даты. При наличии: измеренная температура воды, плотность щуки, лёд, снег, прозрачность, кислород, обследовательский показатель запаса окуня, подтверждённое локальное время, буквальная погодная метка источника, категории способа ловли и приманки, длина дня по проверенному ориентиру водоёма. Историческая средняя глубина озера сохраняет свой масштаб и не является глубиной лова.</p>",
        "<p>Кривые факторов различаются по группам, базовые уровни — по видам. Для подтверждённых водоёмов и рыболовов исследования есть регуляризованные эффекты; у незнакомого водоёма/рыболова эффект равен нулю. Пропущенный числовой фактор не вносит поправку и не получает выдуманное измерение. Статистики кодирования учатся без внешнего теста. Три зерна, Adam, ранняя остановка на внутренней выборке; затем обучение на всей внешней обучающей части до выбранной эпохи.</p>",
    ]
    coverage = []
    for cohort, value in audit["coverage"].items():
        coverage.append(
            [
                cohort,
                value["response_rows"],
                value["verified_waterbodies"],
                "; ".join(f"{name}: {n}" for name, n in sorted(value["factors"].items())),
            ]
        )
    sections.append(
        table(
            [
                "Источник / знаменатель",
                "Откликов",
                "Подтверждённых водоёмов",
                "Известные факторы: число откликов",
            ],
            coverage,
        )
    )
    sections += [
        "<p>Наличие фактора не означает, что его можно оценить: требуется минимум пять наблюдений и изменчивость во внутреннем обучении. Непроверенные единицы, интервалы погодных измерений и смысл столбцов Escanaba исключены. Часовые тенденции давления не восстановлены без подтверждённых места, времени и часового пояса.</p>",
        "<h2>4. Абсолютные ошибки</h2>",
    ]
    for scheme, title in (
        ("unseen_waterbody", "Новые водоёмы"),
        ("future_time", "Более поздние периоды"),
    ):
        rows = []
        for run in report["runs"]:
            if run["scheme"] != scheme:
                continue
            for group, value in run["groups"].items():
                base, model = value["mean_rate"], value["full_neural"]
                ci = value["paired_absolute_error"]["ci95_fish"]
                rows.append(
                    [
                        run["cohort"],
                        LABELS.get(group, group),
                        value["test_response_rows"],
                        value["test_verified_waterbodies"],
                        number(model["actual_mean_fish"]),
                        number(base["mae_fish"]),
                        number(model["mae_fish"]),
                        number(model["rmse_fish"]),
                        number(model["within_one_fish_fraction"], True),
                        number(model["observed_zero_fraction"], True),
                        number(model["actual_zero_mean_prediction_fish"]),
                        f"{ci[0]:+.2f}…{ci[1]:+.2f}",
                    ]
                )
        sections += [
            f"<h3>{title}</h3>",
            table(
                [
                    "Источник / знаменатель",
                    "Группа",
                    "Тестовых откликов",
                    "Подтверждённых водоёмов в тесте",
                    "Средний факт, рыб",
                    "Ошибка среднего улова, рыб",
                    "Ошибка полной модели, рыб",
                    "RMSE, рыб",
                    "В пределах ±1 рыбы",
                    "Фактических нулей",
                    "Прогноз на фактических нулях, рыб",
                    "95% интервал разницы MAE (полная − средняя), рыб",
                ],
                rows,
            ),
        ]
    sections += [
        "<p>Интервал разницы MAE ниже нуля означает меньшую ошибку полной модели. В проверке новых водоёмов бутстрэп повторяет целые водоёмы; во временной — целые связанные рыбалки. Это условная неопределённость данного теста без повторного обучения и без доказательства переноса между независимыми исследованиями. Высокая доля попаданий ±1 при большом числе нулей сама по себе не означает точный прогноз.</p>",
        "<h3>Ошибки по каждому исключённому водоёму</h3>",
    ]
    lake_rows = []
    for run in report["runs"]:
        if run["scheme"] != "unseen_waterbody":
            continue
        for fold in run["folds"]:
            for group, value in fold["groups"].items():
                lake_rows.append(
                    [
                        fold["held_out"],
                        LABELS.get(group, group),
                        fold["outer_training_rows"],
                        value["full_neural"]["response_rows"],
                        number(value["mean_rate"]["mae_fish"]),
                        number(value["full_neural"]["mae_fish"]),
                        "малая выборка" if fold["underpowered"] else "исследовательская проверка",
                    ]
                )
    sections.append(
        table(
            [
                "Исключённый водоём",
                "Группа",
                "Обучающих откликов",
                "Тестовых откликов",
                "Ошибка среднего улова",
                "Ошибка полной модели",
                "Ограничение",
            ],
            lake_rows,
        )
    )
    sections += [
        "<h3>Фактический улов и сохранённый прогноз</h3>",
        "<p>Ниже — все строки проверки новых водоёмов и первые десять по хешу строки каждого временного теста. Примеры не отобраны по величине ошибки. Полные сравнения доступны в JSON по ссылкам.</p>",
    ]
    for run in report["runs"]:
        for fold in run["folds"]:
            name = fold["fold_id"] + ".predictions.json"
            rows = json.loads((Path(folder) / name).read_text())
            shown = (
                rows
                if run["scheme"] == "unseen_waterbody"
                else sorted(rows, key=lambda r: r["response_hash"])[:10]
            )
            sections += [
                f"<details><summary>{escape(run['cohort'])} · {escape(fold['scheme'])} · {escape(fold['held_out'])} — {len(rows)} откликов</summary>",
                f"<p><a href='{escape(name)}'>Все факты и прогнозы этого теста (JSON)</a></p>",
                table(
                    [
                        "Анонимная строка",
                        "Вид",
                        "Факт, рыб",
                        "Прогноз среднего улова",
                        "Прогноз полной модели",
                        "Абсолютная ошибка полной модели",
                    ],
                    [
                        [
                            r["response_hash"][:12],
                            r["species"],
                            r["actual_count"],
                            number(r["mean_rate_prediction"]),
                            number(r["full_prediction"]),
                            number(abs(r["full_prediction"] - r["actual_count"])),
                        ]
                        for r in shown
                    ],
                ),
                "</details>",
            ]
    sections += [
        "<h2>Вывод и ограничения</h2>",
        "<p>Этот отчёт показывает фактические ошибки и границы проверки. Он не объявляет обученную модель пригодной для приложения. Подтверждённых правил: 0. Выпуск коэффициентов требует политики доказательств, проверки вклада компонентов и независимых исследований. Старые временные тесты уже рассматривались раньше; новая оценка на них остаётся ретроспективной исследовательской проверкой.</p>",
    ]
    return (
        "<!doctype html><html lang='ru'><meta charset='utf-8'><meta name='viewport' content='width=device-width'><title>Проверка прогнозов FishTactix</title><style>body{font:16px/1.5 system-ui,sans-serif;max-width:1400px;margin:32px auto;padding:0 20px;color:#17212b;background:#fff}h1,h2,h3{line-height:1.25}h2{margin-top:36px}.scroll{overflow-x:auto}table{border-collapse:collapse;font-size:14px;width:100%;margin:16px 0}th,td{padding:9px 12px;text-align:left;border:1px solid #d8e0e5;vertical-align:top}th{background:#eef3f6}tbody tr:nth-child(even){background:#f7f9fa}details{border:1px solid #d8e0e5;padding:12px;margin:10px 0}summary{cursor:pointer;font-weight:600}a{color:#185d8d}</style><body>"
        + "\n".join(sections)
        + "</body></html>"
    )


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--public-json", type=Path)
    args = parser.parse_args(argv)
    report = json.loads(args.input.read_text())
    args.output.write_text(render(report, args.input.parent))
    if args.public_json:
        args.public_json.write_text(
            json.dumps(public_review(report), indent=2, ensure_ascii=False, allow_nan=False) + "\n"
        )


if __name__ == "__main__":
    main()

# Схема базы данных

> **Статус:** каркас. Наполняется по мере реализации.  
> **ТЗ:** §26 в [PRODUCT_SPEC.md](PRODUCT_SPEC.md)  
> **Пункты плана:** 1.3, далее по фазам

Физическая схема PostgreSQL/PostGIS и правила миграций.

## Общие правила (UUID, UTC, версии, удаление)

_Не заполнено._

## Группы таблиц

Поставщики данных (модуль `Provider`, 2.1): `data_providers`, `provider_coverage`, `provider_requests` (журнал попыток без координат, 30 дней), `provider_usage` (суточные итоги). Подробности — `docs/ARCHITECTURE.md`, раздел «Адаптеры внешних поставщиков».

Погода (модуль `Weather`, 2.2.2): `weather_source_samples` — исходные значения каждого поставщика на 48 ч вперёд. Ключ: поставщик, ячейка 0,1°, час прогноза, час выпуска. Пользователь не хранится, срок хранения 30 дней. `weather_alerts` — действующие официальные предупреждения: поставщик и его идентификатор, серьёзность и уровень как выпущены, сроки, область (MultiPolygon, GiST), тексты по языкам, исходный документ. Подробности — `docs/WEATHER_PROVIDERS.md`.

Глубины (модуль `Waterbody`, 2.3.4): `bathymetry_datasets`, `waterbody_depth_zones`, `waterbody_depth_layers`, `waterbody_names`, `name_datasets` (имена OSM, ADR-0017); избранное — `favorite_waterbodies` (синхронизируемая, tombstone, 2.3.6) — `docs/BATHYMETRY.md`.

## Индексы и PostGIS

_Не заполнено._

## Миграции

_Не заполнено._

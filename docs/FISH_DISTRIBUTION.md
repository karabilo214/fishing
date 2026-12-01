# Географическая база рыб

Рабочий контракт — ADR-0023/0024. Биология отвечает за свойства вида, географический слой — за бассейновое распространение. Наблюдение в бассейне не подтверждает конкретное озеро.

## Источник и воспроизводимость

Ding (2026), *A global geospatial dataset of freshwater fish species at the drainage-basin scale (updated to December 2024)*: https://doi.org/10.5281/zenodo.19511163. Основа — Tedesco et al. (2017). Лицензия выпуска CC BY 4.0; библиографическая атрибуция сохраняется в API.

В игнорируемом `research-data/fish-distribution-202412/` находятся метаданные Zenodo, компоненты SHP и исходная таблица. `tools/geodata/fish_distribution.py` проверяет идентификатор выпуска, лицензию, исходные MD5, CRS, заголовки таблицы, уникальность бассейнов и все связи. Выход — NDJSON.gz с SHA-256, исходными SHA-256, хешами биологического и таксономического справочников. Описания Catalogue of Fishes не переносятся в продукт.

```bash
python -m tools.geodata.fish_distribution research-data/fish-distribution-202412 \
  research-data/fish-distribution-202412/prepared.ndjson.gz \
  --catalog research-data/fishtactix-species.sqlite \
  --extinction-source research-data/species-open.sqlite
```

Подготовка требует зависимостей `tools/geodata/requirements.txt`; таблица читается потоково без изменения оригинала. Проверки и суммы текущего среза — `tools/geodata/fish_distribution_audit_20261201.json`.

## Backend

Таблицы `fish_distribution_datasets`, `fish_distribution_basins`, `fish_distribution_species`, `fish_distribution_links`. Геометрия EPSG:4326 и GiST, составные внешние ключи, индексы обоих направлений связей. Биологический UUID относится к закреплённому исследовательскому справочнику; отсутствующий рабочий серверный справочник видов им не подменяется.

```bash
make artisan c='fish-distribution:import storage/app/imports/fish-distribution-202412.ndjson.gz --sha256=<SHA-256>'
```

Импорт заменяет только этот набор в транзакции. Поставщик `freshwater-basins-202412` управляется обычным реестром. `GET /waterbodies/{id}/fish` возвращает прямые `species` и отдельно `basin`, `basin_species`, `basin_reason`. Причины: `provider_disabled`, `not_imported`, `outside_coverage`, `ambiguous_basin`. Прямые свидетельства продолжают работать независимо от слоя бассейнов. Обновление набора не маскируется старым кешем GBIF.

## Mobile

Существующий публичный кеш Drift 9 хранит обе части ответа по UUID водоёма. Миграция схемы не требуется. Старые ответы без `basin_species` обновляются; временно отсутствующий серверный набор повторно проверяется через пять минут при новом запросе. Офлайн сохраняются источник и разграничение масштабов. В интерфейсе нет утверждения о наличии региональных рыб в изолированном пруду.

## Покрытие

Срез локальной проверки 01.12.2026: 3 364 бассейна, 18 820 видов, 99 431 связь. Из 350 125 текущих водоёмов однозначно покрыты 221 239; 152 неоднозначны, 128 734 не покрыты. Находить ближайший бассейн для заполнения пробелов запрещено: следующий этап — дополнительные проверенные географические наборы и местные обследования. Отсутствие сведений не является отсутствием рыбы.

## Staging

Заказчик отдельно разрешил загрузку подготовленного файла (~40 МБ) и импорт. Используется существующий каталог импорта FishTactix и одноразовый контейнер по инструкции `docs/DEPLOYMENT.md`, с пониженным приоритетом, сверкой SHA-256 и без изменения сервисов другого продукта. Команда в контейнере: `php artisan fish-distribution:import /import/fish-distribution-202412.ndjson.gz --sha256=<SHA-256>`.

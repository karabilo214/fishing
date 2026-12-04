# Развёртывание и эксплуатация

> **Статус:** каркас. Наполняется по мере реализации.  
> **ТЗ:** §25, §34 в [PRODUCT_SPEC.md](PRODUCT_SPEC.md)  
> **Пункты плана:** 1.2, 1.8, 10.7–10.8

Окружения, CI/CD, сервер, мониторинг, резервное копирование.

## Окружения

### Локальная разработка

Нужен только Docker. PHP, Composer и PostgreSQL на хост ставить не нужно.

```bash
make setup   # первый запуск: сборка образов, зависимости, ключ, миграции
make up      # запустить окружение
make check   # всё, что проверяет CI: стиль, статанализ, тесты
make help    # список команд
```

| Сервис | Назначение | Адрес на хосте |
|---|---|---|
| `nginx` + `app` | API (PHP-FPM 8.5) | http://localhost:8080 |
| `queue` | обработчик очередей (Redis) | — |
| `scheduler` | планировщик задач | — |
| `postgres` | PostgreSQL 18 + PostGIS 3.7; базы `fishing` и `fishing_testing` | localhost:5432 |
| `redis` | кеш, очереди, сессии | localhost:6379 |
| `mailpit` | перехват почты | http://localhost:8025 |
| `depth-worker` | расчёт сеток глубин по запросу (Python), запуск: `docker compose --profile depth up -d depth-worker` | — |
| `admin` | админ-панель (Vite, Node 24), `/admin-api` проксируется на backend | http://localhost:5173 |

Порты переопределяются переменными `APP_PORT`, `DB_PORT`, `REDIS_PORT`, `MAILPIT_UI_PORT`.

Конфигурация: `infrastructure/docker/`. Образ PostgreSQL собирается локально, потому что официальный `postgis/postgis` выпускается только под amd64. В CI используется `postgis/postgis` тех же версий.

Тесты всегда идут на настоящем PostgreSQL + PostGIS (база `fishing_testing`), SQLite не используется (§33).

## CI/CD

GitHub Actions (`.github/workflows/`):

- `backend.yml` — Pint (стиль), Larastan на уровне max (статанализ), Pest (архитектурные, unit и feature тесты) на PostgreSQL + PostGIS и Redis. Запускается при изменениях в `backend/`.
- `mobile.yml` — автоматически: формат, анализ, тесты, проверка сгенерированного кода и сборка debug APK. По решению заказчика от 02.12.2026 release AAB собирается только по его запросу: ручной запуск Mobile (`workflow_dispatch`) с `build_release=true`; по умолчанию выключен. Только такой запуск сохраняет unsigned staging AAB в артефактах на 14 дней.
- `admin.yml` — формат, линтеры (oxlint, ESLint), проверка типов (vue-tsc), тесты (Vitest), сборка.
- `public-site.yml` — исходник политики/HTML, локальные ресурсы, заголовки безопасности и настоящие nginx-маршруты публичных страниц; после успеха запускает Deploy staging.
- `security.yml` — поиск секретов в истории git (gitleaks) на каждый push и PR.
- `dependabot.yml` — еженедельные обновления зависимостей Composer, GitHub Actions и Docker-образов.

Git-хук `pre-commit` (ставится `make hooks`) проверяет формат изменённых PHP-, Dart- и TS/Vue-файлов до коммита.

### Android App Bundle

Только по запросу заказчика: `make mobile-aab` собирает release AAB с `mobile/config/staging.json`. Результат:
`mobile/build/app/outputs/bundle/release/app-release.aab`.
В GitHub Actions это артефакт `fishtactix-staging-unsigned-<SHA>`.

Без `mobile/android/key.properties` bundle **не подписан**: он проверяет сборку release, но не готов к загрузке в Google Play. Debug-ключ для release не используется.

01.12.2026 по поручению заказчика создан новый upload-key вне репозитория и локальный gitignored `mobile/android/key.properties`. Подписан `FishTactix-1.0.0-1-staging-play.aab` (versionCode 1, staging API), проверены bundletool, строгая JAR-подпись и 16-КиБ выравнивание 14 библиотек ARM64/x86_64. APK из этого же AAB установлен и запущен на отдельном эмуляторе. CI продолжает собирать unsigned AAB без приватного ключа. Загрузка в Play Console не выполнялась; Google-вход требует регистрации сертификата Play App Signing в OAuth. Ключ, пароль и готовые артефакты не коммитятся.

04.12.2026 по отдельному запросу заказчика собраны текущие локальные release
APK и AAB **1.0.0, versionCode 2**, конфигурация staging. Использован прежний
upload-key, без изменения исходного `pubspec.yaml`; код версии передан через
`--build-number=2`. Артефакты, SHA-256 и метаданные —
`mobile/build/releases/closed-test-1.0.0-2/` (gitignored). Проверены обе сборки,
bundletool, строгая подпись AAB по upload-keystore, подпись APK и совпадение
сертификата, пакет/версия/`debuggable=false`, 16-КиБ ZIP-выравнивание и 14
64-битных ELF-библиотек. Все команды завершились с кодом 0. В каталоге bundle
сохранялся старый именованный AAB версии 1: актуальный результат взят из
`app-release.aab`, версия 2 проверена по manifest, а не по строке Flutter о
названии файла. Старый артефакт не изменён. Приложение не устанавливалось и
не запускалось; загрузку в Play выполняет заказчик. Этот выпуск не включает
деплой последних локальных изменений backend. Production URL не настроен.

Заказчик сообщил, что versionCode 2 уже использован, и уточнил: нужен только
AAB. Пересобран и проверен подписанный **AAB 1.0.0, versionCode 3**, staging:
`mobile/build/releases/closed-test-1.0.0-3/FishTactix-1.0.0-3-staging.aab`.
Сборка/manifest/bundletool/строгая подпись/SHA-256 — код 0. В pubspec сохранён
`1.0.0+3`; APK версии 3 не создавался. Старые артефакты не удалены.

Для подписания скопировать `mobile/android/key.properties.example` в `mobile/android/key.properties` и заполнить четыре поля. `storeFile` — абсолютный путь к upload keystore либо путь относительно `mobile/android/`. Файл настроек и keystore исключены из Git; пустые обязательные поля останавливают сборку. Сам ключ создаётся и сохраняется отдельно при подготовке Google Play (10.8), в CI пока не передаётся.

Для production после настройки адреса API:
`cd mobile && ../flutter/bin/flutter build appbundle --release --dart-define-from-file=config/prod.json`.
Параметр `--dart-define=SENTRY_DSN=...` передаётся отдельно из секретов окружения.
Для Google Sign-In требуется Android OAuth-клиент с отпечатком сертификата подписи установленного приложения; при Play App Signing это сертификат Google Play, а не upload key.

## Staging

| Адрес | Что |
|---|---|
| `https://api-staging.fishtactix.com` | API мобильного приложения |
| `https://admin-staging.fishtactix.com` | админ-панель и её API (`/admin-api`) |
| `https://fishtactix.com/privacy` | публичная политика конфиденциальности |
| `https://fishtactix.com/terms` | публичные условия использования, аналитика без гарантии улова |
| `https://fishtactix.com/delete-account` | публичная инструкция запроса удаления аккаунта |

**Устройство.** Отдельный compose-проект `fishtactix-staging` (`infrastructure/staging/compose.yaml`):
- **backend** — `app` (php-fpm), `queue` и `scheduler` на одном образе;
- **web** — nginx: API по FastCGI и собранная админка;
- **данные** — свои PostgreSQL + PostGIS и Redis;
- **depth-worker** — расчёт сеток прибрежных глубин по запросу (ADR-0062, `docs/BATHYMETRY.md`): одна задача за раз, 1 CPU / 1,5 ГБ, пониженный приоритет CPU; получает только параметры базы данных, исходящие запросы — к открытым снимкам Sentinel-2 (AWS). Разрешение заказчика на работу на общем сервере — 03.12.2026.

У каждого контейнера есть лимиты памяти и CPU, логи ротируются (3 × 10 МБ). Наружу смотрит только `web`: через внешнюю сеть `fishtactix-edge` к нему обращается общий Caddy, который выпускает TLS-сертификаты. Чужие имена хостов nginx отбрасывает.

**Образы:**
- `infrastructure/docker/backend.Dockerfile` — PHP 8.5, зависимости без dev-пакетов, OPcache без проверки файлов, процесс от `www-data`. При старте кешируются конфигурация, маршруты и события.
- `infrastructure/docker/web.Dockerfile` — сборка админки (Node 24) и nginx.

Контекст сборки ограничен через `.dockerignore`.

**Секреты** лежат только на сервере: `/opt/fishtactix/staging/.env`, образец — `infrastructure/staging/.env.staging.example`.

**Автодеплой.** Workflow `.github/workflows/deploy-staging.yml` выкатывает `main` на staging, когда на этом коммите проходят проверки Backend, Admin или Public site. Его можно запустить и вручную (Run workflow).

Публичные legal-страницы — отдельный host nginx с локальной статикой `public-site/`, без API/входа/cookies/внешних шрифтов и JavaScript. Источники, аудит получателей данных и пересборка — `docs/PUBLIC_PRIVACY_PAGE.md`. HTTPS для `fishtactix.com` добавлен в общий Caddy коммитом репозитория BW; отдельный `infra/production/deploy.sh proxy-only <commit>` выполняет validate/reload без rollout приложения BW. Последующие правки текста выкатываются только FishTactix CI.

- **Доступ.** CI подключается отдельным ключом `fishtactix-staging-ci`. В `authorized_keys` он записан с `restrict` и forced command `/opt/fishtactix/staging/ci-deploy.sh`. Этот скрипт лежит вне рабочей копии, владелец — root, исходник в `infrastructure/staging/ci-deploy.sh`.
- **Что может ключ.** Только передать полный SHA коммита из `origin/main`. Коммит старше развёрнутого пропускается, параллельные деплои блокируются `flock`. Сборка идёт с пониженным приоритетом, потому что на хосте работает BW.
- **Секреты** хранятся в GitHub Environment `staging`: `STAGING_SSH_KEY`, `STAGING_SSH_HOST`, `STAGING_SSH_KNOWN_HOSTS`.
- **Обновить скрипт на сервере:** `install -m 700 infrastructure/staging/ci-deploy.sh /opt/fishtactix/staging/ci-deploy.sh` из рабочей копии.
- **Отозвать доступ:** удалить строку `fishtactix-staging-ci` из `/root/.ssh/authorized_keys`.

**Почта.** Письма уходят через почтовый сервер Business Watchdog на этом же хосте (решение заказчика от 28.11.2026: один почтовый сервер на оба домена).

- **Отправка.** FishTactix подключается к нему как обычный почтовый клиент: `mail.business-watchdog.com:587`, STARTTLS, авторизация ящиком `no-reply@fishtactix.com`. Docker-сети проектов не связаны.
- **Подпись.** rspamd подписывает письма DKIM для `fishtactix.com`: ключ и селектор `bw1` общие с BW, публичная часть опубликована в DNS обоих доменов.
- **Приём.** Входящая почта `fishtactix.com` идёт на тот же сервер (MX).
- **Ящики** создаются командой `docker compose exec mail mailbox add <адрес>@fishtactix.com` в проекте BW.
- **Настройка в BW:** `MAIL_EXTRA_DOMAINS` (PR karabilo214/BussinesWatchdog#6).

| Запись DNS `fishtactix.com` | Значение |
|---|---|
| `MX @` | `10 mail.business-watchdog.com` |
| `TXT @` (SPF) | `v=spf1 ip4:<IPv4 сервера> ip6:<IPv6 сервера> -all` |
| `TXT bw1._domainkey` (DKIM) | та же публичная часть, что у `bw1._domainkey.business-watchdog.com` |
| `TXT _dmarc` | `v=DMARC1; p=quarantine; adkim=r; aspf=r` |

**Геоданные.** Файлы импорта (NDJSON из `tools/geodata`) лежат в `/opt/fishtactix/staging/import`, вне рабочей копии. Импорт идёт в одноразовом контейнере `app`, каталог подключается только для чтения, приоритет понижен:

```bash
cd /opt/fishtactix/staging/repo
nice -n 10 ionice -c3 docker compose --env-file /opt/fishtactix/staging/.env -f infrastructure/staging/compose.yaml \
  run --rm --no-deps -T -v /opt/fishtactix/staging/import:/import:ro app \
  php artisan waterbodies:import /import/hydrolakes-eurasia.ndjson.gz --sha256=<sha256 файла>
# затем так же: bathymetry:import /import/syke-depth-areas.ndjson.gz --sha256=<sha256 файла>
# и названия OSM: waterbody-names:import /import/osm-<регион>.ndjson.gz --sha256=<sha256 файла>
# в цикле `while read` добавить `</dev/null` к `docker compose run`, иначе он съест stdin цикла
```

Загружено 30.11.2026 с разрешения заказчика: HydroLAKES Евразия (350 125 водоёмов, ~2 мин) и SYKE (42 062 зоны у 1 110 водоёмов, 1 059 имён). База staging выросла примерно на 1,6 ГБ. 01.12.2026, тоже с разрешения заказчика: названия OSM по Европе и России (48 файлов, 8,2 МБ, контрольные суммы в `osm.sha256` рядом с файлами).

Картинки водоёмов (ADR-0018), 01.12.2026, с разрешения заказчика: Финляндия — 7 890 спутниковых снимков и 482 фото, архив 223 МБ с проверкой SHA-256. Файлы лежат в `/opt/fishtactix/staging/import/images/{previews-fi,photos-fi}`, импорт — `waterbody-images:import /import/<каталог>/manifest.ndjson` с подключённым `/opt/fishtactix/staging/import/images:/import:ro`. Файлы копируются на медиатом `media`.

Медиатом был создан пустым с владельцем root, и приложение не могло писать в него. Владелец исправлен один раз (`chown` в одноразовом контейнере от root). Образ теперь сам создаёт `storage/app/media/{public,private}` с владельцем `www-data`, поэтому новый том получает правильные права.

**Ключ Google Maps Platform** (`GOOGLE_MAPS_SERVER_KEY`, Routes API) добавлен в `.env` staging 30.11.2026 с разрешения заказчика. Ключ ограничен IP сервера. После правки `.env` контейнеры пересоздаются штатным `deploy.sh` для развёрнутого коммита.

Реки (ADR-0027), 01.12.2026, с отдельного разрешения заказчика: два файла и манифесты в каталоге `import`, около 40 МБ. После проверки SHA-256 импортированы 22 312 участков Финляндии и 25 735 Украины; успешные ответы API проверены на Kajaaninjoki и Ингульце. Контрольные суммы — `docs/GEO_DATA.md`. Геометрия оси не выдаётся за измеренную ширину или глубину.

**Geoapify** (`GEOAPIFY_API_KEY`), 02.12.2026: по отдельному разрешению заказчика
ключ добавлен в закрытый `.env` staging, выполнен штатный deploy проверенного
`38b8dba`, запись `geoapify-geocoding-v1` включена с аудитом. Реальные поиск,
атрибуция и IANA выбранной точки проверены через публичный API; API/admin —
HTTP 200. Первоначальный guard попыток заменяется общим credit-ledger по ADR-0054:
3000 кредитов/24ч и 5/с, один маршрут может превысить остаток с последующей
блокировкой. Staging — authority, локальная среда — HTTPS proxy после деплоя
route endpoint; независимые расходы других приложений аккаунта неизвестны.
Платный тариф автоматически не включается. Сервисы BW не перезапускались: идентификаторы и время
запуска других compose-проектов до/после совпали. Ключи не попадают в git/вывод.

**Деплой:** `/opt/fishtactix/staging/repo/infrastructure/staging/deploy.sh [git-ref]`. Скрипт забирает коммит, собирает образы, применяет миграции и перезапускает сервисы с ожиданием health-check.

## Сервер Business Watchdog

Аудит проведён 28.11.2026 в режиме только чтения (пункт плана 1.8.4). Сетевые адреса, пути и детали защиты сервера намеренно не публикуются: репозиторий публичный.

### Ресурсы

| Ресурс | Всего | Свободно / занято на момент аудита |
|---|---|---|
| CPU | 8 vCPU, x86_64 (AMD EPYC) | load average ≈ 1.0 |
| RAM | 23 ГиБ | ≈ 19 ГиБ доступно |
| Swap | нет | — |
| Диск | 290 ГБ | 189 ГБ свободно (35 % занято) |
| ОС / Docker | Ubuntu 24.04 LTS, Docker 29, Compose v5 | — |

Вывод: для старта FishTactix ресурсов достаточно. Узкое место на будущее — диск под фото (ADR-0003); при росте нужен переход на объектное хранилище.

### Что уже работает на сервере

- Продакшен Business Watchdog (свой compose-проект: приложение, PostgreSQL, Redis, очереди, почта) и тестовые магазины.
- Публичные порты 80/443 занимает reverse proxy Caddy. Он входит в compose-проект Business Watchdog, его конфигурация хранится в репозитории Business Watchdog. Caddy автоматически выпускает TLS-сертификаты.
- У Business Watchdog есть собственное ежедневное резервное копирование с проверкой восстановления.

### Правила размещения FishTactix (§25)

1. Отдельный compose-проект и отдельные Docker-сети, свои PostgreSQL и Redis. Никаких общих БД и томов с Business Watchdog.
2. Лимиты памяти и CPU на каждый контейнер: на сервере нет swap, и нехватка памяти может задеть соседний проект.
3. Публикация API — через существующий Caddy: новый блок сайта для домена Fishing и подключение Caddy к сети Fishing. **Это изменение в проекте Business Watchdog: делается только по согласованию** (решение — до пункта 1.8.2).
4. Образы для сервера собираются в CI под `linux/amd64` (на машине разработчика arm64).
5. Собственное резервное копирование БД и каталога медиа на внешнее хранилище (пункт 10.7).
6. Каталог медиа (ADR-0003) — отдельный, вне веб-корня, с квотами на пользователя.

## Медиа: зависимости и восстановление (4.1, ADR-0057)

Сервер принимает только приватное обработанное фото и миниатюру; оригиналы
остаются на устройстве. Нужен PHP GD с поддержкой **JPEG и WebP**: расширение
добавлено в оба Dockerfile (`infrastructure/docker/php/Dockerfile` и
`infrastructure/docker/backend.Dockerfile`) и PHP setup workflow backend CI.
Изменение зависимости требует пересборки образа; наличие только `fileinfo`/EXIF
не заменяет полное декодирование. Поддержка HEIC этим не подтверждается.

Новая миграция Media:

`app/Modules/Media/Infrastructure/Database/Migrations/2026_12_03_000000_create_private_media.php`

Для согласованного локального применения используется **точный путь** этой
миграции через `make artisan c="migrate --path=app/Modules/Media/Infrastructure/Database/Migrations/2026_12_03_000000_create_private_media.php"`.
Общий локальный `migrate` в этой работе не запускать: есть отложенные миграции
температуры, их применение не входит в согласованную область. Штатный серверный
deploy остаётся отдельным процессом; эта инструкция не разрешает ручные
изменения общего сервера.

Значения `backend/config/media.php`: 104857600 байт (100 МиБ) на аккаунт и
5368709120 байт (5 ГиБ) суммарно для приватных processed+thumbnail. Считаются
фактические очищенные байты и pending-резервы; это не квота ИИ. Повторное
кодирование может увеличить файл относительно входного. Ошибка/неопределённый
исход записи не освобождает резерв по таймеру.

Планировщик каждую минуту вызывает `media:recover` с защитой от перекрытия.
Команда удаляет логически удалённые и бесхозные варианты; `user_id SET NULL`
сохраняет manifest после удаления аккаунта. Если удаление файла не удалось,
manifest и занятая квота остаются до успешной повторной очистки. После удаления
обоих файлов стираются ненужные метаданные/fingerprints, остаётся tombstone.
Команда возвращает 1 при ошибке очистки; приватные пути не печатаются.

`media:recover --abort-pending` — **только явное операторское восстановление
после drain активных upload-запросов**. Drain должен исключать продолжающиеся
HTTP-загрузки, а не только очередь worker. Это не обычная периодическая
задача, не TTL возврата места и не автоматический повтор неизвестной записи.
На общем сервере ручной запуск этой команды и любые действия для drain
допускаются только после отдельного разрешения заказчика на конкретное
действие; данная документация такого разрешения не предоставляет. Сервисы BW
не останавливаются и не меняются. Обычный scheduler/recovery доставляется
штатным согласованным CI/deploy.

Подробности API, измеренные ограничения GD и незавершённая приёмка —
`docs/MEDIA.md`. Итоговые native/mobile/CI проверки 4.1 ещё не объявлены
завершёнными; публичная галерея и ИИ-распознавание не включены.

## Мониторинг

### Ошибки и логи

**Sentry, регион ЕС.** Три проекта: Laravel (backend), Flutter (приложение) и Vue (админка, см. `docs/ADMIN_PANEL.md`). Отправляются только ошибки, трассировка выключена: её включает `SENTRY_TRACES_SAMPLE_RATE`.

- **Backend.** DSN задаётся в `SENTRY_LARAVEL_DSN` в `.env` сервера, локально пусто.
  - В Sentry уходят только неожиданные исключения. Ожидаемые ошибки клиента (4xx `ApiException`) не отправляются.
  - Релиз — развёрнутый коммит (`SENTRY_RELEASE` из `deploy.sh`).
  - Событие помечено `request_id`, тем же, что в `X-Request-Id` ответа и в строках лога.
- **Приватность** (Private by Default).
  - Отключены PII и тело запроса, параметры SQL и URL внешних поставщиков: в них могут быть координаты.
  - `SentryEventScrubber` оставляет от запроса только метод, URL без query string и короткий список безопасных заголовков. Пользователь не передаётся совсем, даже ID.
- **Приложение.** DSN передаётся при сборке через `--dart-define=SENTRY_DSN=...`. В публичный репозиторий он не попадает: в CI это секрет `SENTRY_DSN_FLUTTER`. Без DSN отправка выключена.
  - Подробности — в `docs/MOBILE_ARCHITECTURE.md`.
- **Приватные API-параметры (ADR-0074).** У nginx мобильного API выключены сырые access/error-строки, включая upstream-ошибки: они могут содержать координаты из query. Используются очищенные события приложения и Sentry. Это относится и к локальному nginx; публичный сайт и админка сохраняют прежнюю диагностику.

- **Логи.** Backend пишет на stderr по одному JSON-объекту на строку (`LOG_STDERR_FORMATTER`), `request_id` есть в каждой строке. Docker хранит логи с ротацией 10 МБ × 3 на контейнер.
  - Просмотр: `docker compose --env-file ../.env -f infrastructure/staging/compose.yaml logs -f app queue`.

## Резервное копирование, RPO/RTO

_Не заполнено._

## Выпуск в Google Play

_Не заполнено._

## Батиметрия: подготовленный перенос NVE и GLOBathy (01.12.2026)

Код импорта — ADR-0022. Миграции добавляют `postgis_raster`, таблицы моделей,
съёмок и наблюдений; штатный CI-деплой применяет их, но геоданные не переносит.
Для ручной загрузки на общий сервер требуется отдельное разрешение заказчика.
Подготовлены два файла, суммарно 3 174 452 832 байта:

| Файл | SHA-256 |
| --- | --- |
| `globathy-eurasia.ndjson.gz` | `5c8c12fe51654e5533cde27eabf9d9f4483af98d4a7fe6547c45784215e7ce09` |
| `nve-observations.ndjson.gz` | `a2ad42a757d482c5363057fbc424029c71babc1c0a476808cb03c244b8e5bcf8` |

Разрешение заказчика получено 01.12.2026; перенос завершён. Исходный порядок: загрузить только эти файлы в
`/opt/fishtactix/staging/import/bathymetry-20261201`, проверить SHA-256,
выполнить два импорта в одноразовых контейнерах FishTactix. Исходники и сервисы
BW не изменяются. Импорт растров атомарный и может занять десятки минут;
у моделей есть техническая агрегация крупнейших сеток, описанная в ADR-0022.

```bash
set -eu
cd /opt/fishtactix/staging/repo
run_bathymetry_import() {
  import_job="$1"
  import_command="$2"
  import_file="$3"
  import_pin="$4"
  import_container_id=$(nice -n 10 ionice -c3 docker compose \
    --env-file /opt/fishtactix/staging/.env -f infrastructure/staging/compose.yaml \
    run --detach --rm --no-deps --interactive=false -T --name "$import_job" \
    -v /opt/fishtactix/staging/import/bathymetry-20261201:/import:ro app \
    php artisan "$import_command" "/import/$import_file" "--sha256=$import_pin")
  import_exit=$(docker wait "$import_container_id")
  printf '%s\n' "$import_exit" > "/opt/fishtactix/staging/import/bathymetry-20261201/$import_job.exit"
  return "$import_exit"
}
run_bathymetry_import fishtactix-staging-nve-bathymetry-20261201 \
  bathymetry:import-nve nve-observations.ndjson.gz \
  a2ad42a757d482c5363057fbc424029c71babc1c0a476808cb03c244b8e5bcf8
run_bathymetry_import fishtactix-staging-model-bathymetry-batched-20261201 \
  bathymetry:import-rasters globathy-eurasia.ndjson.gz \
  5c8c12fe51654e5533cde27eabf9d9f4483af98d4a7fe6547c45784215e7ce09
```

Проверка: число водоёмов/тайлов в `waterbody_bathymetry_rasters`, отдельные
счётчики NVE и карантина, реальные запросы новых API. Наличие модели не
увеличивает измеренное покрытие режима A; новые мобильные слои ещё не подключены.

Для запуска через SSH использовать `ssh -n`. Контейнер запускается с
`--detach --interactive=false`, его реальный код выхода берётся через
`docker wait` и сохраняется в файле. Логи до завершения доступны через
`docker logs --tail 20 <имя задания>`; после `--rm` контейнер удаляется.
Закрытие SSH само по себе не считается подтверждением импорта.

### Расширение до всего мира (ADR-0025)

Заказчик расширил тот же импорт на полный GLOBathy. Дополнительные файлы:

| Файл | SHA-256 |
| --- | --- |
| `hydrolakes-world.ndjson.gz` | `945cd223c38c622af0f56068c723bb5073ba83865a04ddcbd237bab01a8b139c` |
| `globathy-rest-of-world.ndjson.gz` | `27edd371acedde8320ebfc3224cfdff859ed978029c10033a75c2e688de34de7` |

Сначала `waterbodies:import` мировых контуров (1 427 688). После штатного
CI-деплоя миграции журнала — `bathymetry:import-rasters` оставшегося файла
**с `--append`**, иначе обычный режим заменит Евразию. Перед каждым запуском
проверить SHA-256; использовать те же одноразовые контейнеры и запись кода
`docker wait`. Дозагрузка требует той же контрольной суммы исходного архива.
Проверить общий итог и обе записи журнала, затем API модели вне Евразии.

Итог 01.12.2026: NVE, Евразия, мировые контуры и мировая дозагрузка завершены
с кодом 0. Staging: 1 427 688 моделей / 1 536 286 тайлов; оба входных SHA-256
сохранены в журнале. Счётчики и реальные API Канады, Каспия и NVE проверены;
отчёт — `tools/geodata/import_verification_20261201.json`. Сервисы BW не изменялись.

02.12.2026, ADR-0054: `675adb5` развернут штатным автоматическим CI deploy.
Geoapify Routing наследовал разрешённую активацию геокодинга; реальный короткий
маршрут вернул геометрию/дорожную оценку (2 кредита). Локальный private env
переведён в proxy к staging; кеш того же маршрута не увеличил authority-ledger
(проверка Redis только чтением). Поиск/IANA через proxy подтверждены. Новых
секретов и ручных серверных изменений нет; платный тариф не включался.

02.12.2026, ADR-0057: с явного разрешения заказчика штатный GitHub Actions
Deploy staging run 46933615710 развернул `ecce716` (приватные фото).
Backend/Mobile/Security/Public site проверки зелёные. Read-only bootstrap:
GD, JPEG и WebP включены; миграция `create_private_media` применена; квоты
104857600/5368709120 байт. Health — 200, список/upload/вариант фото без сессии —
401. OpenAI/Anthropic выключены; BW не затрагивался. Ручной abort-pending не
запускался, секреты не менялись.

### Распознавание снасти: выключенный программный поток (ADR-0059)

Новые миграции: `2026_12_03_020000_create_tackle_recognition_inputs` и
`2026_12_03_030000_allow_unsent_ai_call_receipts`. Первая хранит зашифрованные
входные снимки с FK/cascade; вторая добавляет честное состояние `not_sent`
к неизменяемым AI receipts. Rollback второй не удаляет существующие receipts
и сохраняет расширенный CHECK/trigger, если такие строки уже есть; без них
восстанавливается прежний словарь. Историю расходов не переписываем.

Локально обе применены точными `--path`, повторный запуск — код 0 без новых
миграций; thermal forcing осталась Pending. `tackle.recognition_enabled`,
OpenAI и Anthropic выключены. Это не разрешение назначать модели, цены,
квоты или запускать реальные vision-запросы. Обычный staging pipeline применит
миграции при штатном deploy; ручные серверные изменения требуют отдельного
разрешения по AGENTS.md. Итог CI/deploy фиксируется в `docs/TACKLE.md`.

Проверка 02.12.2026: автоматический run `46973672454` развернул `722e665`.
Read-only bootstrap подтвердил обе миграции/таблицу снимков и 408 guard в
обоих adapters; health 200, recognition/operation без сессии 401. Recognition,
OpenAI и Anthropic выключены. Ручных серверных изменений и действий с BW не было.

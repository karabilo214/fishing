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

Порты переопределяются переменными `APP_PORT`, `DB_PORT`, `REDIS_PORT`, `MAILPIT_UI_PORT`.

Конфигурация: `infrastructure/docker/`. Образ PostgreSQL собирается локально, потому что официальный `postgis/postgis` выпускается только под amd64. В CI используется `postgis/postgis` тех же версий.

Тесты всегда идут на настоящем PostgreSQL + PostGIS (база `fishing_testing`), SQLite не используется (§33).

## CI/CD

GitHub Actions (`.github/workflows/`):

- `backend.yml` — Pint (стиль), Larastan на уровне max (статанализ), Pest (архитектурные, unit и feature тесты) на PostgreSQL + PostGIS и Redis. Запускается при изменениях в `backend/`.
- `security.yml` — поиск секретов в истории git (gitleaks) на каждый push и PR.
- `dependabot.yml` — еженедельные обновления зависимостей Composer, GitHub Actions и Docker-образов.

Git-хук `pre-commit` (ставится `make hooks`) проверяет стиль изменённых PHP-файлов до коммита.

## Сервер Business Watchdog

_Не заполнено._

## Мониторинг

_Не заполнено._

## Резервное копирование, RPO/RTO

_Не заполнено._

## Выпуск в Google Play

_Не заполнено._

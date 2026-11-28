# backend

API и серверная логика: Laravel 13, PHP 8.5, PostgreSQL 18 + PostGIS 3.7, Redis.

Запуск и команды — из корня репозитория через `make` (см. [docs/DEPLOYMENT.md](../docs/DEPLOYMENT.md)). Архитектура модулей описана в [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md).

| Команда | Что делает |
|---|---|
| `make check` | стиль, статанализ и тесты — то же, что проверяет CI |
| `make test` | только тесты |
| `make fix` | автоисправление стиля |
| `make artisan c="..."` | команда Artisan |
| `make composer c="..."` | команда Composer |

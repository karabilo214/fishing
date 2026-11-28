# Состояние проекта

_Обновлено: 28.11.2026_

## Текущая фаза

**Фаза 1 — Фундамент.** Готовы репозиторий, окружение разработки, каркас backend и CI для backend.

## Сделано

- План реализации с журналом решений: `docs/DEVELOPMENT_ROADMAP.md`. ТЗ в репозитории: `docs/PRODUCT_SPEC.md`.
- ADR-0001 (стартовые решения), ADR-0002 (min SDK 26), ADR-0003 (хранилище файлов).
- Docker-окружение: PHP 8.5, PostgreSQL 18 + PostGIS 3.7, Redis 8, nginx, очереди, планировщик, Mailpit. Команды через `make`.
- Backend: Laravel 13, API-only, модульный монолит (`app/Modules`, `app/Shared`), базовый `ModuleServiceProvider`, модуль User (пока модель из скелета), диски медиа.
- Качество: Pint, Larastan на уровне max, Pest с архитектурными тестами. Тесты идут на PostgreSQL + PostGIS.
- CI: GitHub Actions для backend, gitleaks, Dependabot. Pre-commit хук для PHP.

## Следующие шаги

1. 1.3.2–1.3.8: формат ошибок API, OpenAPI, идемпотентность, rate limiting, события и очереди, асинхронные операции, health и аудит, feature flags.
2. 1.4: Auth и User. Таблица `users` переводится на UUID, модель User получает профиль и настройки.
3. 1.5: синхронизация на сервере.

## Блокеры и ожидания

- Flutter SDK не установлен на машине разработки. Нужен до 1.6.1.
- До 1.8.2 нужно решение: домен для API и публикация через Caddy проекта Business Watchdog.
- Лицензия кода для публичного репозитория не выбрана.

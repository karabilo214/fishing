# Состояние проекта — FishTactix

_Обновлено: 28.11.2026_

## Текущая фаза

**Фаза 1 — Фундамент.** Готовы репозиторий, окружение разработки, каркас backend и CI для backend.

## Сделано

- План реализации с журналом решений: `docs/DEVELOPMENT_ROADMAP.md`. ТЗ в репозитории: `docs/PRODUCT_SPEC.md`.
- ADR-0001 (стартовые решения), ADR-0002 (min SDK 26), ADR-0003 (хранилище файлов).
- Docker-окружение: PHP 8.5, PostgreSQL 18 + PostGIS 3.7, Redis 8, nginx, очереди, планировщик, Mailpit. Команды через `make`.
- Backend: Laravel 13, API-only, модульный монолит (`app/Modules`, `app/Shared`), базовый `ModuleServiceProvider`, диски медиа.
- Качество: Pint, Larastan на уровне max, Pest с архитектурными тестами. Тесты идут на PostgreSQL + PostGIS.
- CI: GitHub Actions для backend, gitleaks, Dependabot. Pre-commit хук для PHP.
- Общее ядро API: ошибки RFC 9457, `X-Request-Id`, идемпотентность, rate limiting, доменные события с обработкой ровно один раз, журнал аудита, health-check, feature flags (Pennant), OpenAPI (Scramble).
- Модуль Auth: регистрация, вход, Google Sign-In, коды из письма (EN/DE/RU/UK), ротация токенов, устройства, сброс пароля (ADR-0004). 88 тестов.
- Модуль User: профиль с публичным ID, единицы измерения (по умолчанию метрика). `GET /bootstrap`. 118 тестов.
- Mobile: каркас Flutter (`com.fishtactix.app`, minSdk 26), окружения, локализация EN/DE/RU/UK, темы, строгий анализ, CI со сборкой APK.
- Аудит сервера Business Watchdog (только чтение), выводы в `docs/DEPLOYMENT.md`.

## Следующие шаги

1. 1.4.7: каркас удаления аккаунта.
2. 1.3.6: асинхронные операции.
3. 1.5: синхронизация на сервере.
4. 1.6.3, 1.6.6–1.6.10: API-клиент, локальная БД, синхронизация, запуск, вход и профиль в приложении.

## Блокеры и ожидания

- До 1.8.2 нужно решение: домен для API и публикация через Caddy проекта Business Watchdog.
- Android OAuth-клиент Google: package `com.fishtactix.app`, SHA-1 debug-ключа передан заказчику.
- Локальная сборка Android: в Android SDK нужны cmdline-tools и принятые лицензии.
- Лицензия кода для публичного репозитория не выбрана.

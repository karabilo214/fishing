# Fishing Assistant

Персональный ИИ-ассистент рыбака для Android: планирование поездки, выбор водоёма, анализ места, рекомендации по снастям, регистрация улова и накопление личного опыта. Приложение работает по принципу Offline First.

> «Fishing Assistant» — рабочее название.

## Структура репозитория

| Каталог | Содержимое | Стек |
|---|---|---|
| `backend/` | API и серверная логика | Laravel, PostgreSQL + PostGIS, Redis |
| `mobile/` | Android-приложение | Flutter, Riverpod, Drift |
| `admin/` | Административная панель | Vue 3, TypeScript, Tailwind CSS |
| `infrastructure/` | Docker, деплой, конфигурация окружений | Docker Compose |
| `tests/` | Сквозные и контрактные тесты | — |
| `docs/` | Документация проекта | — |

## Документация

- [ТЗ](docs/PRODUCT_SPEC.md)
- [План реализации и статусы](docs/DEVELOPMENT_ROADMAP.md)
- [Текущее состояние](PROJECT_STATE.md)
- [Архитектурные решения (ADR)](docs/adr/)
- [Правила разработки](CONTRIBUTING.md)

## Быстрый старт

Инструкции появятся вместе с окружением разработки (пункт плана 1.2).

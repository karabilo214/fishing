# FishTactix

Персональный ИИ-ассистент рыбака для Android: планирование поездки, выбор водоёма, анализ места, рекомендации по снастям, регистрация улова и накопление личного опыта. Приложение работает по принципу Offline First.

> Название продукта — **FishTactix** (решение от 28.11.2026), название в Google Play — «FishTactix: AI Fishing». В ТЗ использовалось рабочее название «Fishing Assistant».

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
- [Подготовка базы закономерностей клёва](docs/BITE_RESEARCH.md)
- [Правила разработки](CONTRIBUTING.md)

## Быстрый старт

Нужны Docker и `make`.

```bash
make setup   # первый запуск
make up      # запустить окружение (API: http://localhost:8080)
make check   # стиль, статанализ, тесты — то же, что CI
make help    # все команды
```

Подробнее — в [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md).

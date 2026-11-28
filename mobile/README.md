# mobile

Android-приложение: Flutter 3.50, Riverpod, go_router. Package name `com.fishingassistant.app`, минимальная версия Android — 8.0 (API 26, ADR-0002).

Архитектура — [docs/MOBILE_ARCHITECTURE.md](../docs/MOBILE_ARCHITECTURE.md).

| Команда (из корня репозитория) | Что делает |
|---|---|
| `make mobile-get` | зависимости и генерация локализаций |
| `make mobile-check` | формат, анализ, тесты — то же, что CI |
| `make mobile-run` | запуск dev-сборки на устройстве или эмуляторе |

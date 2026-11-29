# mobile

Android-приложение: Flutter 3.50, Riverpod, go_router. Package name `com.fishtactix.app`, минимальная версия Android — 8.0 (API 26, ADR-0002).

Архитектура — [docs/MOBILE_ARCHITECTURE.md](../docs/MOBILE_ARCHITECTURE.md).

| Команда (из корня репозитория) | Что делает |
|---|---|
| `make mobile-get` | зависимости и генерация локализаций |
| `make mobile-check` | формат, анализ, тесты — то же, что CI |
| `make mobile-aab` | release AAB для staging; подпись — по `android/key.properties` |
| `make mobile-run` | запуск dev-сборки на устройстве или эмуляторе |

Без ключа release AAB не подписан. Настройка подписи и путь к артефакту — в [документации сборки](../docs/DEPLOYMENT.md#android-app-bundle).

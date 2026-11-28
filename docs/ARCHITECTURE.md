# Архитектура системы

> **Статус:** каркас. Наполняется по мере реализации.  
> **ТЗ:** §2, §25, §32 в [PRODUCT_SPEC.md](PRODUCT_SPEC.md)  
> **Пункты плана:** 1.3, 2.1

Общая архитектура: модульный монолит, границы модулей, события, очереди, адаптеры поставщиков, AI Gateway.

## Компоненты системы

_Не заполнено._

## Модули backend и их границы

Backend — модульный монолит на Laravel. Каждый модуль из §25 ТЗ живёт в `backend/app/Modules/<Module>/`:

```
app/Modules/<Module>/
├── <Module>ServiceProvider.php   # регистрация модуля (наследник ModuleServiceProvider)
├── Contracts/                    # публичный API модуля: интерфейсы, DTO, события
├── Domain/                       # сущности, модели, правила предметной области
├── Application/                  # сценарии (use cases), сервисы приложения
├── Infrastructure/               # адаптеры, репозитории, миграции (Database/Migrations)
└── Http/                         # контроллеры, запросы, ресурсы, routes.php
```

Общий код лежит в `app/Shared/`: `Contracts`, `DTO`, `Exceptions`, `Security`, `Infrastructure`.

**Правила зависимостей** (проверяются тестами `tests/Architecture`):

| Слой | Не может зависеть от |
|---|---|
| `Domain` | `Application`, `Http`, `Infrastructure` своего модуля, `Illuminate\Http` |
| `Application` | `Http` своего модуля, `Illuminate\Http` |
| `Http` | прямых запросов к БД (`DB` facade): работа с данными только через Application |
| модуль A | внутренних слоёв модуля B: доступен только `B\Contracts` |
| `Shared` | любых модулей |

Кроме того, все классы обязаны объявлять `declare(strict_types=1)`, а на весь код применяются пресеты Pest `php` и `security`.

**Регистрация.** Провайдер модуля добавляется в `bootstrap/providers.php`. Базовый `ModuleServiceProvider` подключает по соглашению:
- `Http/routes.php` — под префиксом `/api/v1` с группой middleware `api`;
- `Infrastructure/Database/Migrations` — миграции модуля.

## Доменные события

_Не заполнено._

## Очереди и асинхронные операции

_Не заполнено._

## Адаптеры внешних поставщиков

_Не заполнено._

## Отказоустойчивость

_Не заполнено._

# Контракты REST API

> **Статус:** каркас. Наполняется по мере реализации.  
> **ТЗ:** §27 в [PRODUCT_SPEC.md](PRODUCT_SPEC.md)  
> **Пункты плана:** 1.3.2–1.3.6

Соглашения API и ссылка на OpenAPI-спецификацию.

## Соглашения (версия, формат, ошибки, пагинация)

- **Базовый путь:** `/api/v1`. Несовместимые изменения выходят только в новой версии (`/api/v2`).
- **Формат:** JSON, UTF-8. Поля в `snake_case`. Время передаётся в ISO 8601 с явным UTC (`2026-11-28T06:00:00Z`). Величины — в базовых единицах СИ, пересчёт в единицы пользователя делает клиент (§30). Идентификаторы синхронизируемых сущностей — UUID.
- **OpenAPI:** документ генерируется из кода (Scramble) и хранится в `backend/openapi.json`. Пересобрать: `make openapi`. CI падает, если документ не совпадает с кодом. В dev-окружении интерактивная документация открывается на http://localhost:8080/docs/api.

### Ошибки — RFC 9457 (Problem Details)

Любая ошибка API приходит с `Content-Type: application/problem+json`:

```json
{
  "type": "about:blank",
  "title": "Validation failed",
  "status": 422,
  "instance": "/api/v1/tackle",
  "code": "validation_failed",
  "request_id": "6f1c…",
  "errors": { "name": ["The name field is required."] }
}
```

- `code` — **стабильный машинный код**. По нему клиент выбирает локализованный текст. Значения кодов не меняются никогда.
- `title` — краткое описание на английском, для логов. Пользователю его не показываем.
- `errors` — только для `validation_failed`: поле → список сообщений.
- `request_id` — тот же, что в заголовке `X-Request-Id`. Пользователь может сообщить его в поддержку.
- Для 5xx детали наружу не отдаются. Если ресурс не найден или чужой, ответ одинаковый (`404 not_found`): это защита от перебора чужих объектов (§29).

| Код | HTTP | Когда |
|---|---|---|
| `bad_request` | 400 | Некорректный запрос |
| `unauthenticated` | 401 | Нет или истёк токен |
| `forbidden` | 403 | Нет прав на действие |
| `not_found` | 404 | Ресурс не найден или чужой |
| `method_not_allowed` | 405 | Метод не поддерживается |
| `conflict` | 409 | Конфликт состояния |
| `validation_failed` | 422 | Ошибка валидации полей |
| `too_many_requests` | 429 | Превышен лимит, см. `Retry-After` |
| `internal_error` | 500 | Внутренняя ошибка |
| `service_unavailable` | 503 | Сервис временно недоступен |
| `idempotency_key_required` | 400 | Endpoint требует `Idempotency-Key` |
| `idempotency_key_invalid` | 400 | Неверный формат ключа |
| `idempotency_key_reused` | 422 | Ключ уже использован с другим телом запроса |
| `idempotency_key_in_flight` | 409 | Запрос с этим ключом ещё выполняется |

**Auth** (`auth_*`):

| Код | HTTP | Когда |
|---|---|---|
| `auth_invalid_credentials` | 401 | Неверный email или пароль |
| `auth_account_blocked` | 403 | Аккаунт заблокирован |
| `auth_email_not_verified` | 403 | Email не подтверждён |
| `auth_email_already_verified` | 409 | Email уже подтверждён |
| `auth_invalid_code` | 422 | Код неверный или истёк |
| `auth_code_attempts_exceeded` | 429 | Исчерпаны попытки — запросить новый код |
| `auth_invalid_refresh_token` | 401 | Сессия завершена — войти заново |
| `auth_invalid_google_token` | 401 | Токен Google недействителен или email в Google не подтверждён |
| `auth_google_not_configured` | 503 | Вход через Google ещё не настроен |

Коды конкретных модулей объявляются в модуле с префиксом модуля (например, `quota_exhausted`) и добавляются в эту таблицу.

### Пагинация

Списки отдаются курсорной пагинацией: она устойчива к вставкам во время листания и подходит для синхронизации.

```json
{ "data": [ … ], "meta": { "per_page": 50, "next_cursor": "eyJ…", "prev_cursor": null } }
```

Следующая страница: `?cursor=<next_cursor>`. `next_cursor: null` означает, что страниц больше нет. Размер страницы задаётся параметром `per_page` (у каждого endpoint есть максимум). Соглашение реализуется вместе с первым списочным endpoint.

### Корреляция запросов

Заголовок `X-Request-Id` возвращается в каждом ответе. Клиент может прислать свой (8–128 символов `[A-Za-z0-9._:-]`), тогда логи приложения и сервера связываются по одному id. Идентификатор попадает во все строки логов и во все задачи очередей, запущенные этим запросом.

## Авторизация

Подробности и обоснование — в [ADR-0004](adr/0004-authentication.md).

| Метод и путь | Авторизация | Назначение |
|---|---|---|
| `POST /auth/register` | — | Регистрация по email и паролю, возвращает сессию и отправляет код |
| `POST /auth/login` | — | Вход по email и паролю |
| `POST /auth/google` | — | Вход или регистрация по Google ID token |
| `POST /auth/token/refresh` | — | Обмен refresh-токена на новую пару |
| `POST /auth/password/forgot` | — | Запрос кода сброса пароля (всегда `202`) |
| `POST /auth/password/reset` | — | Новый пароль по коду, выход на всех устройствах |
| `POST /auth/email/verify` | Bearer | Подтверждение email кодом |
| `POST /auth/email/resend` | Bearer | Новый код подтверждения |
| `POST /auth/logout` | Bearer | Выход с текущего устройства |
| `GET /auth/devices` | Bearer | Активные устройства (`current: true` — текущее) |
| `DELETE /auth/devices/{id}` | Bearer | Отзыв устройства |
| `POST /auth/account/deletion/code` | Bearer | Код для подтверждения удаления аккаунта |
| `POST /auth/account/deletion` | Bearer | Подтверждение удаления кодом, в ответе `scheduled_for` (ADR-0005) |

Каждый запрос на вход содержит устройство: `"device": {"name": "Pixel 9", "platform": "android", "app_version": "1.0.0"}`.

Ответ при входе:

```json
{ "data": {
  "token_type": "Bearer",
  "access_token": "17|…", "access_token_expires_at": "2026-11-28T08:00:00+00:00",
  "refresh_token": "…64 символа…", "refresh_token_expires_at": "2027-01-27T07:30:00+00:00",
  "device_id": "…uuid…",
  "user": { "id": "…uuid…", "email": "angler@example.com", "email_verified": false, "has_password": true, "locale": "ru" }
} }
```

**Правила для клиента:**
- Access token отправляется в заголовке `Authorization: Bearer <token>`. При `401 unauthenticated` клиент один раз обновляет пару через `/auth/token/refresh` и повторяет запрос.
- Refresh-токен одноразовый: новый сохраняется сразу (в Android Keystore). Обновление выполняется строго последовательно. Повторное использование старого токена отзывает сессию устройства.
- `401 auth_invalid_refresh_token` означает, что сессия завершена: показать экран входа.
- Пока `email_verified: false`, бизнес-endpoint отвечают `403 auth_email_not_verified`: показать экран ввода кода.
- После подтверждения удаления аккаунта все сессии завершаются. Если при следующем входе `account_deletion_cancelled: true`, показать сообщение «Удаление аккаунта отменено». Пока удаление назначено, `user.deletion_scheduled_for` содержит дату.

## Идемпотентность

Все запросы, создающие или меняющие данные (`POST`, `PUT`, `PATCH`, `DELETE`), клиент отправляет с заголовком `Idempotency-Key`: UUID v4, сгенерированный один раз на операцию и сохранённый в локальной очереди синхронизации. При повторе после обрыва сети ключ тот же (§24).

| Ситуация | Ответ сервера |
|---|---|
| Первый запрос | Выполняется, ответ сохраняется на 24 часа |
| Повтор с тем же ключом и телом | Сохранённый ответ + заголовок `Idempotent-Replayed: true`, действие **не** выполняется повторно |
| Тот же ключ, другое тело | `422 idempotency_key_reused` |
| Тот же ключ, первый запрос ещё выполняется | `409 idempotency_key_in_flight`, повторить позже |
| Ответ 5xx | Не сохраняется, можно повторить с тем же ключом |

Ключи изолированы по пользователю. Для денежных и квотных операций ключ обязателен (`idempotent:required`). Без него сервер вернёт `400 idempotency_key_required`.

## Профиль

`GET /profile`, `PATCH /profile` (Bearer, подтверждённый email). `PATCH` частичный: передаются только меняющиеся поля, `null` или пустая строка очищает необязательное поле.

```json
{ "data": {
  "public_id": "K7Q2MZ",
  "nickname": "Щука_42",
  "country_code": "DE",
  "experience": "amateur",
  "fishing_from": "boat",
  "fishing_methods": ["spinning", "ice"],
  "locale": "ru",
  "units": { "length": "m", "distance": "km", "weight": "kg", "temperature": "c", "speed": "m_s", "pressure": "hpa" }
} }
```

| Поле | Значения |
|---|---|
| `public_id` | 6 символов без похожих (`0/O`, `1/I/L`). Показывается как `#K7Q2MZ`, по нему добавляют в друзья. Не меняется |
| `nickname` | 2–32 символа: буквы любого алфавита, цифры, пробел, `.`, `_`, `-` |
| `country_code` | ISO 3166-1 alpha-2 |
| `experience` | `beginner`, `amateur`, `experienced`, `professional` |
| `fishing_from` | `shore`, `boat`, `both` |
| `fishing_methods` | Массив без повторов из `spinning`, `float`, `feeder`, `fly`, `carp`, `trolling`, `ice`, `sea` (временный список, утверждён 28.11.2026) |
| `locale` | `en`, `de`, `ru`, `uk`. Язык интерфейса и писем |
| `units.length` | `m`, `ft` (длина, глубина) |
| `units.distance` | `km`, `mi` |
| `units.weight` | `kg`, `lb` (граммы и унции клиент выбирает по величине) |
| `units.temperature` | `c`, `f` |
| `units.speed` | `m_s`, `km_h`, `mph`, `kn` |
| `units.pressure` | `hpa`, `mmhg`, `inhg` |

По умолчанию для всех — метрические единицы. Сервер всегда хранит и отдаёт величины в СИ, единицы влияют только на отображение (§30).

## Bootstrap

`GET /bootstrap` (Bearer, подтверждённый email) — всё, что нужно приложению после запуска, одним запросом (§5):

```json
{ "data": {
  "account": { "id": "…", "email": "…", "email_verified": true, "has_password": true, "locale": "ru" },
  "profile": { …как в GET /profile… },
  "features": { "ar-overlay": true },
  "server": { "time": "2026-11-28T07:30:00+00:00", "api_version": "v1" }
} }
```

`server.time` нужен, чтобы заметить неверные часы на устройстве. Модули добавляют свои секции через контракт `BootstrapSection`: в следующих фазах здесь появятся подписка, квота и рекомендации.

## Синхронизация

`POST /sync/push` и `GET /sync/pull` (Bearer, подтверждённый email). Протокол, форматы и политика конфликтов описаны в [OFFLINE_SYNC.md](OFFLINE_SYNC.md). Коды результатов: `sync_conflict`, `sync_unknown_entity`, `sync_delete_not_allowed`, `validation_failed`, `not_found`.

## Асинхронные операции

Долгие действия (запросы к ИИ, распознавание фото, генерация рекомендаций) выполняются асинхронно (§27).

1. Endpoint, запускающий действие, отвечает `202 Accepted`, возвращает операцию и заголовок `Location: /api/v1/operations/{id}`.
2. Клиент сохраняет `id` в локальной БД и опрашивает `GET /operations/{id}`. Позже результат будет приходить и push-уведомлением (событие `OperationFinished`, пункт 7.6).
3. Закрытие приложения не отменяет принятую операцию: после перезапуска клиент продолжает опрос по сохранённому `id`.

```json
{ "data": {
  "id": "…uuid…", "type": "ai.daily_recommendation",
  "status": "succeeded",
  "result": { … },
  "error": null,
  "created_at": "2026-11-28T08:00:00+00:00", "finished_at": "2026-11-28T08:00:07+00:00"
} }
```

| `status` | Значение |
|---|---|
| `pending` | Принята, ждёт в очереди |
| `running` | Выполняется (при сбое инфраструктуры сервер повторит её сам) |
| `succeeded` | Готово, результат в `result` |
| `failed` | Ошибка: `error.code` — код из таблицы ошибок (например, `internal_error`) |

Чужая операция отвечает `404 not_found`. Завершённые операции хранятся 30 дней. Запуск операции защищается `Idempotency-Key`, поэтому повтор запроса не создаёт вторую операцию.

## Rate limiting

Общий лимит — 120 запросов в минуту на пользователя (для анонимных запросов — на IP), настраивается через `API_RATE_LIMIT_PER_MINUTE`. Для чувствительных endpoint (вход, восстановление пароля, генерация ИИ, загрузка файлов) модули задают собственные, более строгие лимиты. При превышении сервер отвечает `429 too_many_requests` с заголовком `Retry-After` (в секундах).

## Перечень endpoint'ов

_Не заполнено._

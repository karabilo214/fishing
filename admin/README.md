# admin

Административная панель FishTactix: Vue 3, TypeScript, Tailwind CSS, Pinia, Vue Router, vue-i18n (RU, EN).

Доступ, роли и 2FA — [ADR-0006](../docs/adr/0006-admin-panel-auth.md), разделы и права — [docs/ADMIN_PANEL.md](../docs/ADMIN_PANEL.md).

Запуск — вместе со всем окружением (`make up`): панель открывается на http://localhost:5173, запросы `/admin-api` проксируются на backend (один адрес, как на сервере). Node.js на компьютер ставить не нужно, всё работает в контейнере.

| Команда (из корня репозитория) | Что делает |
|---|---|
| `make admin-check` | формат, линтеры, типы, тесты, сборка — то же, что CI |
| `make admin-npm c="run fix"` | автоисправление линтеров и формата |
| `make admin-npm c="install <пакет>"` | установка зависимости |
| `make artisan c="admin:create <email> <имя>"` | создать администратора (печатает одноразовый пароль) |

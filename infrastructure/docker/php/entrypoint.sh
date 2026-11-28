#!/bin/sh
# Caches configuration, routes and events for the environment the container runs in.
set -e

# API-only application: no Blade views to cache.
php artisan config:cache --ansi >/dev/null
php artisan route:cache --ansi >/dev/null
php artisan event:cache --ansi >/dev/null

exec "$@"

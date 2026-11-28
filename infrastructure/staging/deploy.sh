#!/usr/bin/env bash
# Deploys a commit to staging. Run on the server from anywhere:
#   /opt/fishtactix/staging/repo/infrastructure/staging/deploy.sh [git-ref]   (default: origin/main)
# Secrets live outside the repository in /opt/fishtactix/staging/.env (see .env.staging.example).
set -euo pipefail

ROOT=/opt/fishtactix/staging
export FISHTACTIX_ENV_FILE="$ROOT/.env"
REF="${1:-origin/main}"

cd "$ROOT/repo"
git fetch --quiet origin
git checkout --quiet --detach "$REF"
echo "Deploying $(git log --oneline -1)"
SENTRY_RELEASE="fishtactix-backend@$(git rev-parse --short=12 HEAD)"
ADMIN_SENTRY_RELEASE="fishtactix-admin@$(git rev-parse --short=12 HEAD)"
export SENTRY_RELEASE ADMIN_SENTRY_RELEASE

compose() {
    docker compose --env-file "$FISHTACTIX_ENV_FILE" -f infrastructure/staging/compose.yaml "$@"
}

compose build --pull
compose up -d --wait postgres redis
compose run --rm --no-deps app php artisan migrate --force
compose up -d --remove-orphans --wait

# End-to-end check through nginx to php-fpm (container health alone misses a stale upstream).
for _ in $(seq 1 12); do
    # shellcheck disable=SC2016 # $API_HOST expands inside the web container.
    if compose exec -T web sh -c 'wget -qO- --header "Host: $API_HOST" http://127.0.0.1/up' >/dev/null 2>&1; then
        compose ps
        exit 0
    fi
    sleep 5
done
echo "API is not answering through nginx after deploy." >&2
compose ps
exit 1

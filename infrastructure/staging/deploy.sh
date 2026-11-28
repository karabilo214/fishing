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

compose() {
    docker compose --env-file "$FISHTACTIX_ENV_FILE" -f infrastructure/staging/compose.yaml "$@"
}

compose build --pull
compose up -d --wait postgres redis
compose run --rm --no-deps app php artisan migrate --force
compose up -d --remove-orphans --wait
compose ps

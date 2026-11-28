#!/usr/bin/env bash
# Forced command of the CI deploy key (docs/DEPLOYMENT.md, "Автодеплой").
# Installed root-owned outside the repository: /opt/fishtactix/staging/ci-deploy.sh.
# authorized_keys: restrict,command="/opt/fishtactix/staging/ci-deploy.sh" ssh-ed25519 ... fishtactix-staging-ci
#
# The only input is SSH_ORIGINAL_COMMAND: a full commit SHA on origin/main. Anything else is refused.
# A commit older than the deployed one is skipped, so a late CI run never rolls staging back.
set -euo pipefail

ROOT=/opt/fishtactix/staging
SHA="${SSH_ORIGINAL_COMMAND:-}"

if [[ ! "$SHA" =~ ^[0-9a-f]{40}$ ]]; then
    echo "Expected a full commit SHA." >&2
    exit 2
fi

exec 9>"$ROOT/.deploy.lock"
flock --timeout 1800 9

cd "$ROOT/repo"
git fetch --quiet origin
if ! git merge-base --is-ancestor "$SHA" origin/main; then
    echo "Commit $SHA is not on origin/main." >&2
    exit 3
fi
if git merge-base --is-ancestor "$SHA" HEAD; then
    echo "Commit $SHA is already deployed (HEAD $(git rev-parse --short HEAD))."
    exit 0
fi

# Lower priority: the host also serves Business Watchdog.
nice -n 10 ionice -c3 "$ROOT/repo/infrastructure/staging/deploy.sh" "$SHA"

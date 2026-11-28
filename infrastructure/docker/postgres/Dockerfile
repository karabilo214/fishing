# PostgreSQL + PostGIS built on the official multi-arch image.
# The upstream postgis/postgis image is amd64-only; CI uses it with the same versions.
# The server package is upgraded together with PostGIS so both come from the same
# repository snapshot (otherwise the extension may fail with undefined symbols).
FROM postgres:18

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        "postgresql-${PG_MAJOR}" \
        "postgresql-${PG_MAJOR}-postgis-3" \
        "postgresql-${PG_MAJOR}-postgis-3-scripts" \
    && rm -rf /var/lib/apt/lists/*

COPY init/ /docker-entrypoint-initdb.d/

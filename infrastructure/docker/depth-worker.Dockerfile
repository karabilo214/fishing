# On-demand depth grid worker (docs/BATHYMETRY.md, "Расчёт по запросу"; ADR-0062).
# Build from the repository root:
#   docker build --platform linux/amd64 -f infrastructure/docker/depth-worker.Dockerfile -t fishtactix-depth-worker .
# Runtime environment: DB_HOST, DB_PORT, DB_DATABASE, DB_USERNAME, DB_PASSWORD,
# DEPTH_WORKER_CONCURRENCY (1-2), optional EARTHDATA_TOKEN; secrets come from the server .env.
FROM python:3.12-slim

# libexpat1: needed by the GDAL inside the rasterio wheels.
RUN apt-get update \
    && apt-get install -y --no-install-recommends libexpat1 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY tools/geodata/requirements.txt tools/geodata/requirements.txt
RUN pip install --no-cache-dir -r tools/geodata/requirements.txt

COPY tools/geodata tools/geodata
RUN find tools -name __pycache__ -prune -exec rm -rf {} + \
    && useradd --system --uid 10001 --no-create-home --shell /usr/sbin/nologin depth

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    DEPTH_WORKER_MODEL=/app/tools/geodata/models/fused-nearshore-model-v1.json \
    DEPTH_WORKER_PROFILE=full \
    DEPTH_WORKER_CONCURRENCY=1

USER depth
STOPSIGNAL SIGTERM
CMD ["python", "-m", "tools.geodata.depth_grid_worker"]

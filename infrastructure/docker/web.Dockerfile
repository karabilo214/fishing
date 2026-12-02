# syntax=docker/dockerfile:1
# Web server: API (FastCGI to the backend) and the built admin panel.
# Build context: repository root.

FROM node:24-alpine AS admin

WORKDIR /app
COPY admin/package.json admin/package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY admin/ ./
# Error reporting (admin/src/observability.ts); empty DSN disables it. Never committed.
ARG VITE_SENTRY_DSN=""
ARG VITE_SENTRY_ENVIRONMENT=""
ARG VITE_SENTRY_RELEASE=""
RUN VITE_SENTRY_DSN="$VITE_SENTRY_DSN" VITE_SENTRY_ENVIRONMENT="$VITE_SENTRY_ENVIRONMENT" \
    VITE_SENTRY_RELEASE="$VITE_SENTRY_RELEASE" npm run build-only

FROM nginx:stable-alpine

COPY infrastructure/docker/web/default.conf.template /etc/nginx/templates/default.conf.template
COPY --from=admin /app/dist /usr/share/nginx/admin
COPY public-site/ /usr/share/nginx/public-site/

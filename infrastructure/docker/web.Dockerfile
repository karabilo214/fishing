# syntax=docker/dockerfile:1
# Web server: API (FastCGI to the backend) and the built admin panel.
# Build context: repository root.

FROM node:24-alpine AS admin

WORKDIR /app
COPY admin/package.json admin/package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY admin/ ./
RUN npm run build-only

FROM nginx:stable-alpine

COPY infrastructure/docker/web/default.conf.template /etc/nginx/templates/default.conf.template
COPY --from=admin /app/dist /usr/share/nginx/admin

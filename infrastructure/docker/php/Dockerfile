# syntax=docker/dockerfile:1

# Base image shared by all PHP runtimes (fpm, queue worker, scheduler).
FROM php:8.5-fpm AS base

COPY --from=mlocati/php-extension-installer:2 /usr/bin/install-php-extensions /usr/local/bin/

RUN install-php-extensions \
        bcmath \
        exif \
        gd \
        intl \
        opcache \
        pcntl \
        pdo_pgsql \
        pdo_sqlite \
        redis \
        zip \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /var/www/html

# Development image: Composer, coverage driver, host-matching user for bind mounts.
FROM base AS dev

ARG UID=1000
ARG GID=1000

COPY --from=composer:2 /usr/bin/composer /usr/local/bin/composer

RUN install-php-extensions pcov \
    && apt-get update \
    && apt-get install -y --no-install-recommends git unzip \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --non-unique --gid "${GID}" app \
    && useradd --non-unique --uid "${UID}" --gid app --create-home --shell /bin/bash app \
    && sed -i 's/^user = www-data/user = app/; s/^group = www-data/group = app/' /usr/local/etc/php-fpm.d/www.conf

COPY php.dev.ini /usr/local/etc/php/conf.d/zz-app.ini

USER app

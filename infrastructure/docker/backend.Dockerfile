# syntax=docker/dockerfile:1
# Production backend image (php-fpm, queue worker and scheduler share it).
# Build context: repository root.

FROM php:8.5-fpm AS base

COPY --from=mlocati/php-extension-installer:2 /usr/bin/install-php-extensions /usr/local/bin/

RUN install-php-extensions bcmath exif gd intl opcache pcntl pdo_pgsql pdo_sqlite redis zip \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /var/www/html

# Dependencies without dev packages; extensions match the runtime because the same base is used.
FROM base AS vendor

COPY --from=composer:2 /usr/bin/composer /usr/local/bin/composer
COPY backend/composer.json backend/composer.lock ./
RUN composer install --no-dev --no-scripts --no-autoloader --prefer-dist --no-interaction --no-progress
COPY backend/ ./
RUN composer dump-autoload --no-dev --optimize --classmap-authoritative --no-interaction --no-scripts

FROM base AS runtime

COPY infrastructure/docker/php/php.prod.ini /usr/local/etc/php/conf.d/zz-app.ini
COPY infrastructure/docker/php/entrypoint.sh /usr/local/bin/app-entrypoint
COPY --from=vendor --chown=www-data:www-data /var/www/html /var/www/html

# The media volume is created from this directory: it must belong to the app user,
# or a fresh volume is root-owned and pictures cannot be written.
RUN chmod +x /usr/local/bin/app-entrypoint \
    && rm -rf tests .env .env.* phpunit.xml \
    && mkdir -p storage/app/media/public storage/app/media/private \
    && chown -R www-data:www-data storage/app/media \
    && php artisan package:discover --ansi

USER www-data

ENTRYPOINT ["app-entrypoint"]
CMD ["php-fpm"]

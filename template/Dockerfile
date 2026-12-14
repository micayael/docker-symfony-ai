# syntax=docker/dockerfile:1
#
# Dockerfile de la aplicación Symfony.
#   dev  -> imagen "-dev" (Xdebug, Symfony CLI); el código se monta como volumen
#   prod -> código + vendor dentro de la imagen, listo para desplegar
#
# La imagen base se elige con PHP_BASE_IMAGE (ver compose.yaml / .env.docker).

ARG PHP_BASE_IMAGE=docker-symfony-ai:8.4-apache-full

# -----------------------------------------------------------------------------
FROM ${PHP_BASE_IMAGE}-dev AS dev

# -----------------------------------------------------------------------------
FROM ${PHP_BASE_IMAGE} AS prod

# Primero solo las dependencias: esta capa se cachea mientras no cambie composer.lock
COPY --chown=www-data:www-data composer.json composer.lock symfony.lock* ./
RUN --mount=type=cache,target=/composer/cache \
    composer install --no-dev --no-scripts --no-autoloader --no-progress --no-interaction

COPY --chown=www-data:www-data . .

RUN set -eux; \
    mkdir -p var; \
    composer dump-autoload --classmap-authoritative --no-dev; \
    composer run-script --no-dev post-install-cmd; \
    chown -R www-data:www-data var

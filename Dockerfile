# syntax=docker/dockerfile:1
#
# Imágenes PHP para Symfony (PHP 7.1 → 8.4).
#
#   Build args:
#     PHP_VERSION       7.1 … 8.4
#     SERVER            cli | apache
#     FLAVOR            base | full
#     PHP_IMAGE         php (imagen oficial; o tu mirror)
#     COMPOSER_VERSION  2 (2.2 para PHP 7.1: Composer >= 2.3 requiere PHP >= 7.2.5)
#
#   Targets:
#     prod  imagen de producción (php.ini-production, OPcache sin revalidar)
#     dev   prod + Xdebug, Symfony CLI y php.ini-development
#
# No construyas esto a mano: usa `make build PHP=8.4` o `docker buildx bake`.

ARG PHP_VERSION=8.4
ARG SERVER=apache
# Repositorio de las imágenes oficiales (cámbialo si usas un mirror)
ARG PHP_IMAGE=php
ARG COMPOSER_VERSION=2

FROM composer:${COMPOSER_VERSION} AS composer

# -----------------------------------------------------------------------------
# Bases por servidor (permite COPY específicos sin condicionales)
# -----------------------------------------------------------------------------
FROM ${PHP_IMAGE}:${PHP_VERSION}-cli AS server-cli
WORKDIR /var/www/html
# Definir ENTRYPOINT resetea el CMD heredado: hay que repetirlo
ENTRYPOINT ["symfony-entrypoint"]
CMD ["php", "-a"]

FROM ${PHP_IMAGE}:${PHP_VERSION}-apache AS server-apache
ENV APACHE_DOCUMENT_ROOT=/var/www/html/public
COPY rootfs/etc/apache2/ /etc/apache2/
RUN set -eux; \
    a2enmod rewrite headers remoteip expires; \
    a2enconf symfony; \
    mkdir -p "$APACHE_DOCUMENT_ROOT"
EXPOSE 80
ENTRYPOINT ["symfony-entrypoint"]
CMD ["apache2-foreground"]

# -----------------------------------------------------------------------------
# Base común
# -----------------------------------------------------------------------------
FROM server-${SERVER} AS base

ARG PHP_VERSION
ARG SERVER
ARG FLAVOR=base

# Extensiones. "base" = requisitos de Symfony + Doctrine.
# "full" = lo habitual en una app web Symfony (GD, Redis, APCu, AMQP, …).
ARG PHP_EXTENSIONS_BASE="intl opcache zip pdo_mysql pdo_pgsql"
ARG PHP_EXTENSIONS_FULL="apcu bcmath exif gd pcntl redis sockets xsl amqp"

# Las PHP_* / OPCACHE_* se pueden cambiar en runtime: los .ini las leen con ${VAR}
ENV APP_DIR=/var/www/html \
    COMPOSER_ALLOW_SUPERUSER=1 \
    COMPOSER_HOME=/composer \
    COMPOSER_CACHE_DIR=/composer/cache \
    PATH="/var/www/html/bin:/var/www/html/vendor/bin:${PATH}" \
    PHP_MEMORY_LIMIT=256M \
    PHP_UPLOAD_MAX_FILESIZE=32M \
    PHP_POST_MAX_SIZE=32M \
    PHP_MAX_EXECUTION_TIME=60 \
    PHP_DATE_TIMEZONE=UTC \
    OPCACHE_VALIDATE_TIMESTAMPS=0 \
    OPCACHE_MEMORY_CONSUMPTION=256 \
    OPCACHE_MAX_ACCELERATED_FILES=20000

COPY --chmod=0755 rootfs/usr/local/bin/fix-debian-sources /usr/local/bin/

# Instalador de extensiones mantenido por la comunidad: resuelve dependencias
# del sistema y elige la versión PECL compatible con cada versión de PHP.
ADD --chmod=0755 https://github.com/mlocati/docker-php-extension-installer/releases/latest/download/install-php-extensions /usr/local/bin/

RUN set -eux; \
    # Debian buster (PHP 7.1/7.2) y bullseye (7.3/7.4/8.0) ya están en archive.debian.org
    fix-debian-sources; \
    apt-get update; \
    apt-get install -y --no-install-recommends git unzip acl; \
    exts="$PHP_EXTENSIONS_BASE"; \
    if [ "$FLAVOR" = "full" ]; then exts="$exts $PHP_EXTENSIONS_FULL"; fi; \
    IPE_GD_WITHOUTAVIF=1 install-php-extensions $exts; \
    apt-get clean; \
    rm -rf /var/lib/apt/lists/* /tmp/*; \
    mkdir -p "$COMPOSER_CACHE_DIR"; \
    chmod -R 1777 "$COMPOSER_HOME"; \
    chown www-data:www-data /var/www/html

COPY --from=composer /usr/bin/composer /usr/local/bin/composer
COPY --chmod=0755 rootfs/usr/local/bin/symfony-entrypoint /usr/local/bin/
COPY conf/php/symfony.ini $PHP_INI_DIR/conf.d/zz-symfony.ini

# -----------------------------------------------------------------------------
# Producción
# -----------------------------------------------------------------------------
FROM base AS prod
ENV APP_ENV=prod \
    APP_DEBUG=0
RUN set -eux; \
    cp "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini"; \
    if [ -f /etc/apache2/conf-available/security.conf ]; then \
      sed -ri 's/^ServerTokens .*/ServerTokens Prod/; s/^ServerSignature .*/ServerSignature Off/' /etc/apache2/conf-available/security.conf; \
    fi

# -----------------------------------------------------------------------------
# Desarrollo
# -----------------------------------------------------------------------------
FROM base AS dev
ENV APP_ENV=dev \
    OPCACHE_VALIDATE_TIMESTAMPS=1 \
    XDEBUG_MODE=off \
    XDEBUG_CLIENT_HOST=host.docker.internal \
    XDEBUG_CLIENT_PORT=9003 \
    XDEBUG_START_WITH_REQUEST=trigger \
    XDEBUG_IDEKEY=PHPSTORM
ARG TARGETARCH
RUN set -eux; \
    cp "$PHP_INI_DIR/php.ini-development" "$PHP_INI_DIR/php.ini"; \
    install-php-extensions xdebug; \
    # Xdebug 3 (PHP >= 7.2) vs Xdebug 2.9 (PHP 7.1): config distinta
    if php -r 'exit(version_compare(phpversion("xdebug"), "3.0", ">=") ? 0 : 1);'; then \
      printf '%s\n' \
        'xdebug.mode=${XDEBUG_MODE}' \
        'xdebug.client_host=${XDEBUG_CLIENT_HOST}' \
        'xdebug.client_port=${XDEBUG_CLIENT_PORT}' \
        'xdebug.start_with_request=${XDEBUG_START_WITH_REQUEST}' \
        'xdebug.idekey=${XDEBUG_IDEKEY}' \
        'xdebug.log_level=0' > "$PHP_INI_DIR/conf.d/zz-xdebug.ini"; \
    else \
      printf '%s\n' \
        'xdebug.remote_enable=1' \
        'xdebug.remote_autostart=0' \
        'xdebug.remote_host=${XDEBUG_CLIENT_HOST}' \
        'xdebug.remote_port=${XDEBUG_CLIENT_PORT}' \
        'xdebug.idekey=${XDEBUG_IDEKEY}' > "$PHP_INI_DIR/conf.d/zz-xdebug.ini"; \
      # Xdebug 2 no tiene "mode": se activa/desactiva cargándolo o no
      mv "$PHP_INI_DIR/conf.d/docker-php-ext-xdebug.ini" "$PHP_INI_DIR/conf.d/docker-php-ext-xdebug.ini.disabled"; \
    fi; \
    # Symfony CLI (binario estático, independiente de la versión de PHP)
    arch="${TARGETARCH:-$(dpkg --print-architecture)}"; \
    curl -fsSL "https://github.com/symfony-cli/symfony-cli/releases/latest/download/symfony-cli_linux_${arch}.tar.gz" \
      | tar -xz -C /usr/local/bin symfony; \
    symfony version --no-ansi; \
    rm -rf /tmp/*
COPY conf/php/dev.ini $PHP_INI_DIR/conf.d/zz-symfony-dev.ini

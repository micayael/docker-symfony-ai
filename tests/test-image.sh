#!/usr/bin/env bash
# Verifica una imagen: versión de PHP, extensiones, Composer, Apache, Xdebug, Symfony CLI.
#   tests/test-image.sh docker-symfony-ai:8.4-apache-full-dev
set -euo pipefail

img="$1"
tag="${img##*:}"                     # 8.4-apache-full-dev
php_version="${tag%%-*}"             # 8.4
fail=0
ok()  { printf '  \033[32m✔\033[0m %s\n' "$*"; }
ko()  { printf '  \033[31m✘\033[0m %s\n' "$*"; fail=1; }
run() { docker run --rm --entrypoint "" "$img" "$@"; }

echo "== $img"

actual="$(run php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')"
[ "$actual" = "$php_version" ] && ok "PHP $actual" || ko "PHP $actual (esperado $php_version)"

expected="ctype iconv intl json mbstring pdo_mysql pdo_pgsql tokenizer xml zip"
[[ "$tag" == *-full* ]] && expected="$expected apcu bcmath exif gd pcntl redis sockets xsl amqp"
modules="$(run php -m | tr '[:upper:]' '[:lower:]')"
for ext in $expected; do
  grep -qx "$ext" <<<"$modules" && ok "ext $ext" || ko "falta ext $ext"
done
run php -r 'exit(function_exists("opcache_get_status") ? 0 : 1);' && ok "opcache" || ko "falta opcache"

run composer --version --no-ansi 2>/dev/null | head -1 | grep -q '^Composer version 2' && ok "$(run composer --version --no-ansi 2>/dev/null | head -1)" || ko "composer"

if [[ "$tag" == *-dev ]]; then
  docker run --rm -e XDEBUG_MODE=debug "$img" php -r 'exit(extension_loaded("xdebug") ? 0 : 1);' \
    && ok "xdebug (XDEBUG_MODE=debug)" || ko "xdebug no carga con XDEBUG_MODE=debug"
  run symfony version --no-ansi >/dev/null 2>&1 && ok "symfony CLI" || ko "symfony CLI"
  run php -r 'exit(ini_get("display_errors") ? 0 : 1);' && ok "php.ini-development" || ko "display_errors"
else
  run php -r 'exit(ini_get("display_errors") ? 1 : 0);' && ok "php.ini-production" || ko "display_errors activo en prod"
  run sh -c '! command -v symfony && ! php -m | grep -qi xdebug' >/dev/null && ok "sin xdebug/symfony CLI" || ko "prod contiene herramientas dev"
fi

# Entrypoint: PUID remapea www-data, RUN_AS baja privilegios
out="$(docker run --rm -e PUID=4321 -e PGID=4321 -e RUN_AS=www-data "$img" id -u)"
[ "$out" = 4321 ] && ok "PUID/RUN_AS ($out)" || ko "PUID/RUN_AS -> $out"

if [[ "$tag" == *apache* ]]; then
  run apache2ctl -t >/dev/null 2>&1 && ok "apache2ctl -t" || ko "config Apache inválida"
  tmp="$(mktemp -d)"; chmod 755 "$tmp"; mkdir -p "$tmp/public"; chmod -R a+rX "$tmp"
  echo '<?php echo "OK ".$_SERVER["REQUEST_URI"]." ".($_SERVER["HTTP_AUTHORIZATION"] ?? "-")." ".($_ENV["SMOKE_VAR"] ?? "-");' > "$tmp/public/index.php"
  echo 'asset' > "$tmp/public/robots.txt"
  chmod a+r "$tmp"/public/*
  cid="$(docker run -d -e SMOKE_VAR=yes -v "$tmp:/var/www/html:ro" "$img")"
  trap 'docker rm -f "$cid" >/dev/null 2>&1; rm -rf "$tmp"' EXIT
  for i in $(seq 1 20); do docker exec "$cid" sh -c 'exec 3<>/dev/tcp/127.0.0.1/80' 2>/dev/null && break; sleep 0.5; done
  # curl dentro del contenedor (las imágenes php:* lo incluyen)
  body="$(docker exec "$cid" curl -fsS -H 'Authorization: Bearer abc' http://127.0.0.1/blog/42 || true)"
  [ "$body" = "OK /blog/42 Bearer abc yes" ] && ok "routing a public/index.php + Authorization + env en \$_ENV" || ko "routing: '$body'"
  static="$(docker exec "$cid" curl -fsS http://127.0.0.1/robots.txt || true)"
  [ "$static" = asset ] && ok "archivos estáticos" || ko "estáticos: '$static'"
fi

[ "$fail" = 0 ] && echo "  OK" || { echo "  FALLÓ"; exit 1; }

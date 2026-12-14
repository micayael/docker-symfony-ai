#!/usr/bin/env bash
# Prueba de extremo a extremo: crea un proyecto Symfony, copia template/ y
# levanta dev y prod con Docker Compose.
#   tests/smoke-symfony.sh 8.4 "8.0.*"
#   tests/smoke-symfony.sh 7.1 "4.4.*"
# Variables opcionales: EXTRA_COMPOSE (archivo compose adicional), HTTP_PORT.
set -euo pipefail

php="$1"
sf="$2"
root="$(cd "$(dirname "$0")/.." && pwd)"
port="${HTTP_PORT:-18080}"
work="$(mktemp -d)"
chmod 755 "$work"
app="$work/app"
mkdir -p "$app"
IMAGE_PREFIX="${IMAGE_PREFIX:-docker-symfony-ai}"
HOST_UID="${HOST_UID:-$(id -u)}"
HOST_GID="${HOST_GID:-$(id -g)}"
chown "$HOST_UID:$HOST_GID" "$app"
project="smoke$(echo "$php" | tr -d .)"

extra=()
[ -n "${EXTRA_COMPOSE:-}" ] && extra=(-f "$EXTRA_COMPOSE")

compose_dev()  { env UID="$HOST_UID" GID="$HOST_GID" docker compose -p "$project" --env-file .env.docker -f compose.yaml -f compose.override.yaml "${extra[@]}" "$@"; }
compose_prod() { docker compose -p "$project" --env-file .env.docker -f compose.yaml -f compose.prod.yaml "${extra[@]}" "$@"; }

cleanup() {
  cd "$app" 2>/dev/null && { compose_dev down -v --remove-orphans >/dev/null 2>&1 || true; compose_prod down -v --remove-orphans >/dev/null 2>&1 || true; }
  docker run --rm -v "$work:/w" --entrypoint "" "$IMAGE_PREFIX:$php-cli" sh -c 'find /w -mindepth 1 -delete' >/dev/null 2>&1 || true
  rmdir "$work" 2>/dev/null || true
}
trap cleanup EXIT

echo "== Symfony $sf sobre PHP $php"

# 1. Proyecto nuevo, creado con la propia imagen (como tu usuario)
docker run --rm --network "${CREATE_NETWORK:-bridge}" -u "$HOST_UID:$HOST_GID" -v "$app:/app" -w /app \
  --entrypoint "" "$IMAGE_PREFIX:$php-cli-dev" \
  composer create-project "symfony/skeleton:$sf" . --no-interaction --no-progress --quiet ${CREATE_ARGS:-}

[ -f "$app/public/index.php" ] || { echo "  ✘ create-project no generó el proyecto"; exit 1; }

# 2. Plantilla
cp -r "$root/template/." "$app/"
cd "$app"
sed -i "s|^PHP_BASE_IMAGE=.*|PHP_BASE_IMAGE=$IMAGE_PREFIX:$php-apache-full|; s|^HTTP_PORT=.*|HTTP_PORT=$port|; s|^MAILPIT_PORT=.*|MAILPIT_PORT=$((port+1))|; s|^DATABASE_PORT=.*|DATABASE_PORT=$((port+2))|" .env.docker

wait_http() {
  for _ in $(seq 1 60); do
    code="$(curl -s -o /tmp/smoke-body -w '%{http_code}' "http://127.0.0.1:$port$1" || true)"
    [ "$code" != 000 ] && return 0
    sleep 1
  done
  return 1
}

# 3. Desarrollo
compose_dev up -d --build --wait >/dev/null
wait_http /
grep -q "Symfony" /tmp/smoke-body && echo "  ✔ dev: página de bienvenida de Symfony (HTTP $code)" || { echo "  ✘ dev (HTTP $code)"; head -c 600 /tmp/smoke-body; exit 1; }
compose_dev exec -T -u www-data php php bin/console about --no-ansi | grep -E "Version|Environment" | head -3 | sed 's/^/    /'
compose_dev exec -T -u www-data php touch var/written-by-container
[ "$(stat -c %u var/written-by-container)" = "$HOST_UID" ] && echo "  ✔ dev: archivos creados en el contenedor pertenecen al usuario del host" || { echo "  ✘ owner"; exit 1; }
compose_dev exec -T php php -r 'exit(extension_loaded("pdo_pgsql")?0:1);' && echo "  ✔ dev: pdo_pgsql"
compose_dev down -v --remove-orphans >/dev/null

# 4. Producción
APP_SECRET=smoke-secret compose_prod up -d --build --wait >/dev/null
wait_http /
[ "$code" = 404 ] && ! grep -q "sf-toolbar\|Welcome to Symfony" /tmp/smoke-body \
  && echo "  ✔ prod: responde sin modo debug (HTTP $code, esperado 404 sin rutas)" \
  || { echo "  ✘ prod (HTTP $code)"; head -c 600 /tmp/smoke-body; exit 1; }
env_line="$(compose_prod exec -T php php bin/console about --no-ansi | grep -E '^ +Environment' || true)"
echo "    $env_line"
grep -q prod <<<"$env_line" && echo "  ✔ prod: APP_ENV=prod"
compose_prod exec -T php sh -c '[ -d vendor ] && [ ! -d vendor/symfony/maker-bundle ] && [ -d var/cache/prod ]' \
  && echo "  ✔ prod: vendor sin dev y caché precalentada"
echo "  OK"

# docker-symfony-ai — Imágenes Docker para Symfony (PHP 7.1 → 8.4)

Un único `Dockerfile` multi-stage que genera **72 imágenes** coherentes entre sí:
misma estructura, mismas rutas, mismas variables de entorno y mismo entrypoint
en todas las versiones de PHP. Además, una **plantilla** (`template/`) que copias
en tu proyecto Symfony para tener dev y prod funcionando con Docker Compose.

## 1. Qué imagen elegir

### Tags

```
docker-symfony-ai:<php>-<servidor>[-full][-dev]
```

| Parte      | Valores                     | Significado |
|------------|-----------------------------|-------------|
| `<php>`    | `7.1` … `8.4`               | Versión de PHP |
| servidor   | `cli`                       | Solo PHP CLI: consola, workers de Messenger, cron, CI |
|            | `apache`                    | Apache + mod_php con DocumentRoot en `public/` |
| `-full`    | (opcional)                  | Añade las extensiones típicas de una app web |
| `-dev`     | (opcional)                  | Xdebug, Symfony CLI y `php.ini-development` |

Ejemplos: `docker-symfony-ai:8.4-apache-full` (prod), `docker-symfony-ai:8.4-apache-full-dev` (dev),
`docker-symfony-ai:7.4-cli-full` (worker), `docker-symfony-ai:8.3-cli-dev` (CI/herramientas).

**Recomendación general:** `apache-full` para la web y `cli-full` para workers.

### Por versión de Symfony

| Tu proyecto              | PHP | Imagen recomendada            | Base Debian | Composer | Xdebug |
|--------------------------|-----|-------------------------------|-------------|----------|--------|
| Symfony 3.4 / 4.4        | 7.1 | `docker-symfony-ai:7.1-apache-full` | buster (archivo)   | 2.2 LTS | 2.9 |
| Symfony 4.4 / 5.4        | 7.2 | `docker-symfony-ai:7.2-apache-full` | buster (archivo)   | 2.x | 3.1 |
| Symfony 4.4 / 5.4        | 7.3 | `docker-symfony-ai:7.3-apache-full` | bullseye (archivo) | 2.x | 3.1 |
| Symfony 5.4              | 7.4 | `docker-symfony-ai:7.4-apache-full` | bullseye (archivo) | 2.x | 3.1 |
| Symfony 5.4              | 8.0 | `docker-symfony-ai:8.0-apache-full` | bullseye (archivo) | 2.x | 3.5 |
| Symfony 6.4 LTS          | 8.1 | `docker-symfony-ai:8.1-apache-full` | trixie | 2.x | 3.5 |
| Symfony 6.4 / 7.x        | 8.2 | `docker-symfony-ai:8.2-apache-full` | trixie | 2.x | 3.5 |
| Symfony 7.x              | 8.3 | `docker-symfony-ai:8.3-apache-full` | trixie | 2.x | 3.5 |
| Symfony 7.4 LTS / 8.x    | 8.4 | `docker-symfony-ai:8.4-apache-full` | trixie | 2.x | 3.5 |

Regla rápida: mira `"php"` en el `composer.json` de tu proyecto y elige esa versión.

> ⚠️ PHP 7.1–8.1 ya no reciben parches de seguridad de PHP y 8.2 deja de recibirlos
> el 31/12/2026. Úsalas para mantener proyectos legados, no para proyectos nuevos.
> Las imágenes de 7.1–8.0 usan Debian ya archivado (buster/bullseye): funcionan,
> pero sin actualizaciones del sistema.

### Proyectos antiguos y Composer

Composer ≥ 2.9 (todas las imágenes salvo PHP 7.1) **se niega a instalar versiones con
avisos de seguridad conocidos** al hacer `composer update`/`require`. En un proyecto
legado con versiones sin soporte (p. ej. Symfony 5.4 o 6.x antiguas) verás
*"these were not loaded, because they are affected by security advisories"*.
`composer install` desde un `composer.lock` existente no se ve afectado. Si necesitas
actualizar igualmente (sabiendo el riesgo):

```bash
make composer c="config policy.advisories.block false"
```

### Extensiones

| Variante | Extensiones (además de las que trae PHP: ctype, iconv, mbstring, xml, tokenizer, curl, …) |
|----------|---------------------------------------------------------------------------------|
| base     | `intl` `opcache` `zip` `pdo_mysql` `pdo_pgsql` |
| `-full`  | base + `apcu` `bcmath` `exif` `gd` `pcntl` `redis` `sockets` `xsl` `amqp` |
| `-dev`   | + `xdebug` (desactivado por defecto: `XDEBUG_MODE=off`) |

Todas incluyen Composer, `git`, `unzip` y `acl`. Ocupan ~75–90 MB (base) / ~90–125 MB (full)
más que la imagen oficial de PHP correspondiente.

## 2. Usar las imágenes publicadas

El workflow de GitHub Actions publica todas las variantes en GHCR (amd64 y arm64):

```
ghcr.io/micayael/docker-symfony-ai:<php>-<cli|apache>[-full][-dev]
```

```bash
docker pull ghcr.io/micayael/docker-symfony-ai:8.4-apache-full
```

En tu proyecto basta con poner en `.env.docker`:
`PHP_BASE_IMAGE=ghcr.io/micayael/docker-symfony-ai:8.4-apache-full`.
Si prefieres construirlas tú, sigue la sección 3.

## 3. Construir las imágenes

Requisitos: Docker con Buildx (Docker Desktop o Docker Engine ≥ 23).

```bash
make build PHP=8.4 SERVER=apache FLAVOR=full   # solo lo que necesitas (2 imágenes: prod + dev)
make build PHP=8.4                             # las 8 variantes de PHP 8.4
make build-all                                 # las 72
make list PHP=7.4                              # ver tags sin construir
make test PHP=8.4                              # verificar las imágenes construidas
```

Sin `make`: `PHP_VERSIONS=8.4 SERVERS=apache FLAVORS=full docker buildx bake --load`.

### Publicarlas en un registry (para producción / el equipo)

```bash
docker login ghcr.io
make push REGISTRY=ghcr.io/mi-org PHP=8.4 PLATFORMS=linux/amd64,linux/arm64
# -> ghcr.io/mi-org/docker-symfony-ai:8.4-apache-full, …
```

Si subes este repo a GitHub, `.github/workflows/build.yml` construye, prueba y publica
todas las versiones en GHCR (amd64 + arm64) en cada push a `main` y cada semana
(para recoger los parches de las imágenes oficiales de PHP).

## 4. Usarlo en un proyecto Symfony

```bash
# 1) Copia la plantilla en la raíz de tu proyecto
git clone https://github.com/micayael/docker-symfony-ai.git
cp -r docker-symfony-ai/template/. /ruta/a/mi-proyecto/
cd /ruta/a/mi-proyecto

# 2) Elige la imagen en .env.docker
#    PHP_BASE_IMAGE=docker-symfony-ai:8.4-apache-full    (o ghcr.io/mi-org/docker-symfony-ai:…)

# 3) Arranca
make -f Makefile.docker up
```

App en <http://localhost:8080>, Mailpit en <http://localhost:8025>, PostgreSQL en `localhost:5432`.

Si tu proyecto ya tiene `compose.yaml` / `compose.override.yaml` generados por las recetas
de Symfony, la plantilla los reemplaza: sus servicios (`database`, `mailer`) ya están incluidos
con los mismos marcadores `###> … ###`, así que las recetas futuras siguen funcionando.

¿Proyecto nuevo desde cero?

```bash
mkdir mi-app && cd mi-app
docker run --rm -u "$(id -u):$(id -g)" -v "$PWD:/app" -w /app --entrypoint "" \
  docker-symfony-ai:8.4-cli-dev composer create-project symfony/skeleton:"7.4.*" .
cp -r /ruta/a/docker-symfony-ai/template/. .
make -f Makefile.docker up
```

### Comandos (`Makefile.docker`)

Puedes añadir `include Makefile.docker` a tu `Makefile` y usar `make up` directamente.

| Comando | Qué hace |
|---------|----------|
| `make up` / `make down` | Levanta / para el entorno dev |
| `make sh` | Shell en el contenedor como tu usuario |
| `make console c="debug:router"` | `bin/console` |
| `make composer c="require symfony/orm-pack"` | Composer |
| `make test` | PHPUnit |
| `make xdebug-on` / `make xdebug-off` | Activa/desactiva Xdebug |
| `make prod-up` | Construye y levanta la configuración de producción |

### Archivos de la plantilla

| Archivo | Para qué |
|---------|----------|
| `Dockerfile` | `dev` (imagen `-dev`, código montado) y `prod` (código + `vendor` sin dev, caché precalentada) |
| `compose.yaml` | Base: `php`, `database` (PostgreSQL; MySQL comentado), worker de Messenger comentado |
| `compose.override.yaml` | Dev (se carga solo): volumen del código, Xdebug, Mailpit, puerto de BD |
| `compose.prod.yaml` | Prod: target `prod`, `APP_ENV=prod`, exige `APP_SECRET` |
| `.env.docker` | Imagen PHP, puertos y credenciales de Compose (separado del `.env` de Symfony) |
| `.dockerignore` | Excluye `vendor/`, `var/`, `.git`, `.env.local`, … del build |

## 5. Producción

```bash
export APP_SECRET=$(openssl rand -hex 16)
docker compose --env-file .env.docker -f compose.yaml -f compose.prod.yaml up -d --build --wait
```

O construye solo la imagen y despliégala donde quieras (Kubernetes, ECS, …):

```bash
docker build --target prod --build-arg PHP_BASE_IMAGE=ghcr.io/mi-org/docker-symfony-ai:8.4-apache-full -t mi-app:1.0 .
```

La imagen `prod` usa `php.ini-production`, OPcache sin revalidación de archivos,
`expose_php=Off`, `ServerTokens Prod`, autoloader classmap-authoritative y la caché
de Symfony generada en el build. Pasa los secretos (`APP_SECRET`, `DATABASE_URL`, …)
como variables de entorno, nunca en la imagen.

## 6. Variables de entorno

| Variable | Defecto | Descripción |
|----------|---------|-------------|
| `PUID` / `PGID` | — | Re-mapea `www-data` a tu UID/GID (dev: archivos creados en el contenedor son tuyos) |
| `RUN_AS` | — | `www-data`: ejecuta el comando sin root (workers, cron) |
| `COMPOSER_INSTALL` | `0` | `1`: `composer install` al arrancar si falta `vendor/` |
| `XDEBUG_MODE` | `off` | `debug`, `develop,debug`, `coverage`, `profile` (solo `-dev`) |
| `XDEBUG_CLIENT_HOST` / `_PORT` | `host.docker.internal` / `9003` | IDE (en 7.1, Xdebug 2: puerto 9003 también) |
| `APACHE_DOCUMENT_ROOT` | `/var/www/html/public` | Raíz web |
| `PHP_MEMORY_LIMIT` | `256M` | |
| `PHP_UPLOAD_MAX_FILESIZE` / `PHP_POST_MAX_SIZE` | `32M` | |
| `PHP_MAX_EXECUTION_TIME` | `60` | |
| `PHP_DATE_TIMEZONE` | `UTC` | |
| `OPCACHE_VALIDATE_TIMESTAMPS` | `0` prod / `1` dev | |
| `OPCACHE_MEMORY_CONSUMPTION` | `256` | MB |

### Xdebug con PhpStorm / VS Code

1. `make xdebug-on`
2. PhpStorm: *Settings → PHP → Servers*, nombre `symfony`, mapeo `proyecto → /var/www/html`.
   VS Code: `pathMappings: { "/var/www/html": "${workspaceFolder}" }`, puerto 9003.
3. Activa la escucha y usa la extensión *Xdebug helper* del navegador (modo `trigger`).

## 7. Decisiones técnicas

- **Imágenes oficiales `php:*`** como base: Apache + mod_php y CLI mantenidas por Docker.
- **[`install-php-extensions`](https://github.com/mlocati/docker-php-extension-installer)**
  en lugar de `docker-php-ext-install`/`pecl`: elige automáticamente la versión de cada
  extensión compatible con cada PHP (p. ej. Xdebug 2.9 en 7.1, 3.1 en 7.2–7.4) y sus
  dependencias de sistema. Así el mismo Dockerfile sirve para las 9 versiones.
- **Debian archivado:** las imágenes oficiales de PHP 7.1/7.2 usan buster y las de
  7.3/7.4/8.0 bullseye; ambas ya no están en los mirrors (bullseye dejó de tener soporte
  en agosto de 2026 y sus paquetes de seguridad ya no se descargan de `deb.debian.org`).
  `fix-debian-sources` apunta apt a `archive.debian.org` solo cuando hace falta.
- **`variables_order = "EGPCS"`:** `php.ini-production` usa `GPCS`, y con Apache/mod_php
  las variables de entorno de Docker (`APP_ENV`, `DATABASE_URL`, …) no llegarían a `$_ENV`:
  Symfony cargaría `.env` y arrancaría en `dev` aunque pongas `APP_ENV=prod`.
- **Composer 2.2 LTS en PHP 7.1** (Composer ≥ 2.3 requiere PHP 7.2.5).
- **Apache sin `.htaccess`:** `FallbackResource /index.php` en el VirtualHost (lo que
  recomienda Symfony), cabecera `Authorization` pasada a PHP, `mod_remoteip` para la IP
  real detrás de un proxy.
- **`docker buildx bake`** con matriz en `docker-bake.hcl` en lugar de 72 Dockerfiles.
- Los `.ini` usan `${VAR}`: se ajusta PHP con variables de entorno, sin reconstruir.

### Otras opciones a considerar

- **PHP 8.5** (publicado en noviembre de 2025) funciona con el mismo Dockerfile (probado):
  `make build PHP=8.5`. No está en la lista por defecto porque pediste hasta 8.4.
- **FrankenPHP:** la configuración Docker oficial de la comunidad Symfony
  ([symfony-docker](https://github.com/dunglas/symfony-docker)) usa FrankenPHP (Caddy,
  HTTPS automático, worker mode). Es una buena opción para proyectos nuevos en PHP 8.2+;
  aquí se usa Apache porque funciona igual en todas las versiones desde 7.1.

## Estructura

```
.
├── Dockerfile                  # multi-stage: server-cli/server-apache → base → prod / dev
├── docker-bake.hcl             # matriz de 72 imágenes
├── Makefile                    # build / test / push
├── conf/php/                   # symfony.ini (común) y dev.ini
├── rootfs/                     # entrypoint, fix-debian-sources, vhost de Apache
├── template/                   # ← copia esto en tu proyecto Symfony
├── tests/
│   ├── test-image.sh           # verifica una imagen (extensiones, Apache, Xdebug, …)
│   └── smoke-symfony.sh        # crea un proyecto Symfony real y prueba dev + prod
└── .github/workflows/build.yml # CI: build, test y push a GHCR
```

# Construcción y prueba de las imágenes.
#   make build PHP=8.4                 # las 8 variantes de PHP 8.4
#   make build PHP=7.4,8.4 SERVER=apache FLAVOR=full
#   make build-all                     # las 72 imágenes
#   make test PHP=8.4
#   make push REGISTRY=ghcr.io/mi-org PHP=8.4 PLATFORMS=linux/amd64,linux/arm64

PHP       ?= 7.1,7.2,7.3,7.4,8.0,8.1,8.2,8.3,8.4
SERVER    ?= cli,apache
FLAVOR    ?= base,full
STAGE     ?= prod,dev
IMAGE     ?= docker-symfony-ai
REGISTRY  ?=
PLATFORMS ?=

BAKE_VARS = PHP_VERSIONS=$(PHP) SERVERS=$(SERVER) FLAVORS=$(FLAVOR) STAGES=$(STAGE) \
            IMAGE=$(IMAGE) REGISTRY=$(REGISTRY) PLATFORMS=$(PLATFORMS)

.PHONY: help build build-all test push list

help: ## Ayuda
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-10s\033[0m %s\n", $$1, $$2}'

build: ## Construye (filtra con PHP=, SERVER=, FLAVOR=, STAGE=)
	$(BAKE_VARS) docker buildx bake --load

build-all: ## Construye las 72 imágenes
	$(MAKE) build PHP=7.1,7.2,7.3,7.4,8.0,8.1,8.2,8.3,8.4

list: ## Muestra los tags que se generarían
	@$(BAKE_VARS) docker buildx bake --print 2>/dev/null | grep -A1 '"tags"' | grep -oE '"[^"]+:[^"]+"' | tr -d '"'

test: ## Prueba las imágenes construidas
	@set -e; for tag in $$($(MAKE) -s list); do tests/test-image.sh "$$tag"; done

push: ## Construye y publica en REGISTRY (multi-arch con PLATFORMS=)
	@test -n "$(REGISTRY)" || (echo "Define REGISTRY=ghcr.io/tu-org" && exit 1)
	$(BAKE_VARS) docker buildx bake --push

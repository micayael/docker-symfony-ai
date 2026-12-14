# Construye la matriz de imágenes:
#   docker buildx bake                                   # todas
#   PHP_VERSIONS=8.3,8.4 SERVERS=apache docker buildx bake
#   REGISTRY=ghcr.io/mi-org docker buildx bake --push
#
# Tags generados (IMAGE=docker-symfony-ai):
#   docker-symfony-ai:8.4-cli           docker-symfony-ai:8.4-cli-dev
#   docker-symfony-ai:8.4-cli-full      docker-symfony-ai:8.4-cli-full-dev
#   docker-symfony-ai:8.4-apache        docker-symfony-ai:8.4-apache-dev
#   docker-symfony-ai:8.4-apache-full   docker-symfony-ai:8.4-apache-full-dev

variable "REGISTRY"     { default = "" }
variable "IMAGE"        { default = "docker-symfony-ai" }
variable "PHP_VERSIONS" { default = "7.1,7.2,7.3,7.4,8.0,8.1,8.2,8.3,8.4" }
variable "SERVERS"      { default = "cli,apache" }
variable "FLAVORS"      { default = "base,full" }
variable "STAGES"       { default = "prod,dev" }
variable "PHP_IMAGE"    { default = "php" } # imagen oficial o un mirror
variable "PLATFORMS"    { default = "" } # p. ej. "linux/amd64,linux/arm64"

function "repo" {
  params = []
  result = REGISTRY == "" ? IMAGE : "${REGISTRY}/${IMAGE}"
}

function "tag" {
  params = [php, server, flavor, stage]
  result = "${repo()}:${php}-${server}${flavor == "full" ? "-full" : ""}${stage == "dev" ? "-dev" : ""}"
}

group "default" {
  targets = ["php"]
}

target "php" {
  name = "php${replace(php, ".", "")}-${server}-${flavor}-${stage}"
  matrix = {
    php    = split(",", PHP_VERSIONS)
    server = split(",", SERVERS)
    flavor = split(",", FLAVORS)
    stage  = split(",", STAGES)
  }
  context    = "."
  dockerfile = "Dockerfile"
  target     = stage
  args = {
    PHP_VERSION      = php
    PHP_IMAGE        = PHP_IMAGE
    SERVER           = server
    FLAVOR           = flavor
    COMPOSER_VERSION = php == "7.1" ? "2.2" : "2"
  }
  tags      = [tag(php, server, flavor, stage)]
  platforms = PLATFORMS == "" ? [] : split(",", PLATFORMS)
  labels = {
    "org.opencontainers.image.title"       = "Symfony PHP ${php} (${server}, ${flavor}, ${stage})"
    "org.opencontainers.image.description" = "PHP ${php} ${server} para aplicaciones Symfony"
  }
}

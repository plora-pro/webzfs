#!/usr/bin/env bash
# (PLGJ): Publishes webzfs:<version> to $DOCKER_REGISTRY: logs in, skips a version already there, builds it if missing locally.
set -euo pipefail
. "$(dirname "$0")/common.sh"

usage="publish.sh [--env=<environment>] [--force-push]"
env=""
parse_args --force-push "$@"
force=$flag_set

load_build_settings "$env"
[ -n "${DOCKER_REGISTRY:-}" ] || fail "DOCKER_REGISTRY is not set (environment or build-scripts/env/build*.env)"
[ -n "${DOCKER_REGISTRY_USER:-}" ] || fail "DOCKER_REGISTRY_USER is not set"
[ -n "${DOCKER_REGISTRY_PASSWORD:-}" ] || fail "DOCKER_REGISTRY_PASSWORD is not set"
read_version
local_image="$service:$version"
remote_image="$DOCKER_REGISTRY/$service:$version"

printf '%s' "$DOCKER_REGISTRY_PASSWORD" \
  | docker login "$DOCKER_REGISTRY" -u "$DOCKER_REGISTRY_USER" --password-stdin >/dev/null \
  || fail "docker login to $DOCKER_REGISTRY failed"
[ -n "${DOCKER_CONFIG:-}" ] || trap 'docker logout "$DOCKER_REGISTRY" >/dev/null 2>&1 || true' EXIT  # CI sets DOCKER_CONFIG and logs out itself

if out=$(docker manifest inspect --insecure "$remote_image" 2>&1); then
  if [ "$force" != true ]; then
    echo "publish.sh: $remote_image is already in the registry: not pushed (use --force-push to overwrite it)"
    exit 0
  fi
  echo "publish.sh: $remote_image is already in the registry: overwriting it (--force-push)"
elif grep -q "no such manifest" <<<"$out"; then
  echo "publish.sh: $remote_image is not in the registry yet"
else
  fail "could not check the registry for $remote_image: $out"
fi

if ! docker image inspect "$local_image" >/dev/null 2>&1; then
  echo "publish.sh: $local_image is not in the local Docker image store: building it"
  "$scripts/build.sh" image ${env:+"--env=$env"}
fi

docker tag "$local_image" "$remote_image"
docker push "$remote_image" || fail "docker push of $remote_image failed"
echo "publish.sh: pushed $remote_image"

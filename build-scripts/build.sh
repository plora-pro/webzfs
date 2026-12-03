#!/usr/bin/env bash
# (ZSBZ): Builds the webzfs Docker image webzfs:<version> from the Dockerfile; webzfs is container-only, so no package.
set -euo pipefail
. "$(dirname "$0")/common.sh"

usage="build.sh image [--env=<environment>] [--force-build]"
op=${1:-}
[ $# -gt 0 ] && shift
case "$op" in
  package) container_only ;;
  image) ;;
  *) fail "usage: $usage" ;;
esac

env=""
parse_args --force-build "$@"
force=$flag_set
[ "$env" = local ] && force=true

load_build_settings "$env"
read_version
image="$service:$version"

if [ "$force" != true ] && docker image inspect "$image" >/dev/null 2>&1; then
  echo "build.sh: $image is already in the local Docker image store: not built (use --force-build to rebuild)"
  exit 0
fi

revision="$(git -C "$repo" rev-parse HEAD 2>/dev/null)" || fail "cannot read the git commit of $repo"
args=(--pull --provenance=false --build-arg PACKAGE_MIRROR
      --label "org.opencontainers.image.version=$version"
      --label "org.opencontainers.image.revision=$revision")
if [ -n "${IMAGE_MIRROR:-}" ]; then
  args+=(--build-arg "GHCR_REGISTRY=$IMAGE_MIRROR")
fi
if [ -n "${GITHUB_SERVER_URL:-}" ] && [ -n "${GITHUB_REPOSITORY:-}" ]; then
  args+=(--label "org.opencontainers.image.source=$GITHUB_SERVER_URL/$GITHUB_REPOSITORY")
fi

echo "build.sh: building $image (commit ${revision:0:12})"
docker build "${args[@]}" -t "$image" "$repo" || fail "docker build of $image failed"
echo "build.sh: built $image"

# (KHEI): Shared helpers for build.sh, publish.sh and local-run.sh: env-file loading, VERSION, container-only message.
# shellcheck shell=bash

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scripts="$repo/build-scripts"
env_dir="$scripts/env"
service=webzfs

fail() { echo "$(basename "$0"): $*" >&2; exit 1; }

container_only() {
  echo "$(basename "$0"): webzfs is container-only: there is no package mode." >&2
  echo "Use 'build-scripts/build.sh image' or 'build-scripts/local-run.sh container' (see documents/code-docs/build-scripts.md)." >&2
  exit 1
}

read_env_file() {
  local file=$1 line key n=0
  env_keys=(); env_values=()
  [ -f "$file" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    [[ $line =~ ^[[:space:]]*(#|$) ]] && continue
    key=${line%%=*}
    [[ $line == *=* && $key =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || fail "$file:$n is not a KEY=VALUE line"
    env_keys+=("$key"); env_values+=("${line#*=}")
  done < "$file"
}

load_build_settings() {
  local env=$1 file i
  for file in "$env_dir/build.env" ${env:+"$env_dir/build-$env.env"}; do
    read_env_file "$file"
    for i in "${!env_keys[@]}"; do export "${env_keys[$i]}=${env_values[$i]}"; done
  done
}

read_version() {
  local file="$repo/VERSION" re='^[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]*$' day
  [ -f "$file" ] || fail "VERSION file is missing ($file)"
  [ "$(wc -l < "$file")" -eq 1 ] || fail "VERSION must be exactly one line ($file)"
  version="$(cat "$file")"
  [[ $version =~ $re ]] || fail "VERSION '$version' is not yyyy.mm.dd.N"
  day=${version%.*}
  [ "$(date -u -d "${day//./-}" +%Y.%m.%d 2>/dev/null)" = "$day" ] || fail "VERSION '$version' has no real date"
}

parse_args() {
  local allowed=$1; shift
  flag_set=false
  local arg
  for arg in "$@"; do
    case "$arg" in
      --env=?*) env=${arg#--env=}
                [[ $env =~ ^[A-Za-z0-9_-]+$ ]] || fail "invalid environment name '$env'" ;;
      "$allowed") flag_set=true ;;
      *) fail "unknown argument '$arg' (usage: $usage)" ;;
    esac
  done
}

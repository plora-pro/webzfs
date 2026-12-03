#!/usr/bin/env bash
# (LQEM): Runs webzfs locally as its Docker container (container-only): lock, state check, fresh image, start check.
set -euo pipefail
. "$(dirname "$0")/common.sh"

usage="local-run.sh container [--env=<environment>] [--force-restart]"
mode=${1:-}
[ $# -gt 0 ] && shift
case "$mode" in
  package) container_only ;;
  container) ;;
  *) fail "usage: $usage" ;;
esac

env=local
parse_args --force-restart "$@"
force=$flag_set

runtime="$scripts/runtime"
log="$runtime/local-run.log"
state_mode="$runtime/local-run.mode"
state_id="$runtime/local-run.container"
follower_pid="$runtime/local-run-logs.pid"
container=$service
owner_label="local-run.owner=$service"
port=26619
mkdir -p "$runtime"

exec 9>"$runtime/local-run.lock"
flock -n 9 || { echo "Another local-run operation is in progress" >&2; exit 1; }

stop_follower() {
  local pid
  pid=$(cat "$follower_pid" 2>/dev/null || true)
  if [[ $pid =~ ^[0-9]+$ ]] && tr '\0' ' ' 2>/dev/null < "/proc/$pid/cmdline" | grep -q "docker logs -f"; then
    kill "$pid" 2>/dev/null || true
  fi
  rm -f "$follower_pid"
}

stop_ours() {
  local id=$1
  echo "local-run.sh: stopping container $container (${id:0:12})"
  docker stop -t 75 "$id" >/dev/null || { echo "local-run.sh: could not stop $id; its state is kept in $state_id" >&2; return 1; }
  stop_follower
  docker rm "$id" >/dev/null || { echo "local-run.sh: could not remove $id; its state is kept in $state_id" >&2; return 1; }
  rm -f "$state_id" "$state_mode"
}

ours=""
saved=$(cat "$state_id" 2>/dev/null || true)
if [ -n "$saved" ]; then
  if [ "$(docker container inspect -f '{{.Name}} {{index .Config.Labels "local-run.owner"}}' "$saved" 2>/dev/null)" = "/$container $service" ]; then
    ours=$saved
  else
    echo "local-run.sh: discarding stale state (container ${saved:0:12} is gone or not ours)"
    stop_follower
    rm -f "$state_id" "$state_mode"
  fi
fi
if [ -z "$ours" ] && docker container inspect "$container" >/dev/null 2>&1; then
  fail "a container named '$container' exists that local-run.sh did not start (no matching state in build-scripts/runtime/); stop or rename it first (for example 'docker compose down')"
fi

if [ -n "$ours" ]; then
  state=$(docker container inspect -f '{{.State.Status}} {{.RestartCount}}' "$ours")
  if [ "$state" = "running 0" ] && [ "$force" != true ]; then
    echo "local-run.sh: $container is already running (${ours:0:12}): nothing done (use --force-restart to rebuild and restart)"
    exit 0
  fi
  [ "$state" = "running 0" ] || echo "local-run.sh: $container is not running cleanly ($state): repairing"
  stop_ours "$ours"
fi

declare -A app=()
read_env_file "$env_dir/app.env.example"
for key in "${env_keys[@]}"; do
  [ -n "${!key+x}" ] && app[$key]=${!key}
done
for file in "$env_dir/app.env" "$env_dir/app-$env.env"; do
  read_env_file "$file"
  for i in "${!env_keys[@]}"; do app[${env_keys[$i]}]=${env_values[$i]}; done
done
[ -n "${app[WEBZFS_ADMIN_USER]:-}" ] || app[WEBZFS_ADMIN_USER]=admin
[ -n "${app[WEBZFS_ADMIN_PASSWORD]:-}" ] || fail "WEBZFS_ADMIN_PASSWORD is not set (build-scripts/env/app.env, app-$env.env or the environment)"

load_build_settings "$env"
read_version
image="$service:$version"
"$scripts/build.sh" image --force-build "--env=$env"

args=(--name "$container" --label "$owner_label" --restart unless-stopped --stop-timeout 75
      --privileged --pid host -p "127.0.0.1:$port:$port"
      -v webzfs-data:/opt/webzfs/.config/webzfs
      -v /dev:/dev -v /run/udev:/run/udev:ro -v /mnt:/mnt:rshared)
for dir in /etc/sanoid /etc/zfs; do
  if [ -d "$dir" ]; then args+=(-v "$dir:$dir"); else echo "local-run.sh: $dir does not exist on this host: not mounted"; fi
done
for key in "${!app[@]}"; do args+=(-e "$key"); done

start_failed() {
  echo "local-run.sh: start check failed: $1" >&2
  docker stop -t 75 "$id" >/dev/null 2>&1 || true
  docker logs "$id" > "$log" 2>&1 || true
  stop_follower
  if docker rm "$id" >/dev/null 2>&1; then
    rm -f "$state_id" "$state_mode"
  else
    echo "local-run.sh: cleanup could not remove $id; its state is kept in $state_id" >&2
  fi
  echo "--- last lines of $log ---" >&2
  tail -n 50 "$log" >&2
  exit 1
}

id=$(for key in "${!app[@]}"; do export "$key=${app[$key]}"; done; docker create "${args[@]}" "$image") \
  || fail "docker create of $image failed"
echo "$id" > "$state_id"
echo container > "$state_mode"
: > "$log"
docker start "$id" >/dev/null 2>>"$log" || start_failed "docker start of ${id:0:12} failed: $(head -n 1 "$log")"
setsid nohup docker logs -f "$id" >> "$log" 2>&1 9>&- < /dev/null &
echo $! > "$follower_pid"

start_ns=$(docker image inspect -f '{{json .Config.Healthcheck.StartPeriod}}' "$image" 2>/dev/null || echo 0)
[[ $start_ns =~ ^[0-9]+$ ]] && [ "$start_ns" -gt 0 ] || start_ns=120000000000  # build.md's default start period
deadline=$(( $(date +%s) + start_ns / 1000000000 ))
echo "local-run.sh: started ${id:0:12}; waiting up to $((start_ns / 1000000000))s for it to answer on http://127.0.0.1:$port/"

failed=""
while :; do
  info=$(docker container inspect -f '{{.State.Status}} {{.RestartCount}} {{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$id" 2>/dev/null) \
    || { failed="container ${id:0:12} disappeared"; break; }
  read -r status restarts health <<<"$info"
  if [ "$status" != running ] || [ "$restarts" != 0 ]; then failed="container is $status after $restarts restart(s)"; break; fi
  code=$(curl -s -o /dev/null -m 5 -w '%{http_code}' "http://127.0.0.1:$port/" || true)
  if [ "$health" = healthy ] || [[ $code =~ ^(200|30[0-9])$ ]]; then
    echo "local-run.sh: $container is up (HTTP $code, health $health); logs in $log"
    exit 0
  fi
  if (( $(date +%s) >= deadline )); then failed="no answer within the start period (last HTTP ${code:-none}, health $health)"; break; fi
  sleep 2
done

start_failed "$failed"

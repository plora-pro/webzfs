# Build scripts

The scripts in `build-scripts/` implement the project's build interface,
[build.md](../../../../project-guidelines/project-generic-rules/build.md), for webzfs. webzfs is **container-only**:
it has no package mode, so `build.sh package` and `local-run.sh package` print that and exit 1 (an exception:
[service-application-exceptions.md](../service-application-specific-rules/service-application-exceptions.md#buildmd-package-mode)).
`bump-version.sh` is in [versioning.md](versioning.md#xyld-build-scriptsbump-versionsh). The workflows call
`build.sh image` and `publish.sh` ([webzfs-build.md](webzfs-build.md), [webzfs-deploy.md](webzfs-deploy.md)).

| Command | Does |
| ------- | ---- |
| `build-scripts/build.sh image [--env=<environment>] [--force-build]` | builds `webzfs:<version>` from the `Dockerfile` |
| `build-scripts/publish.sh [--env=<environment>] [--force-push]` | pushes `<DOCKER_REGISTRY>/webzfs:<version>` |
| `build-scripts/local-run.sh container [--env=<environment>] [--force-restart]` | runs the container `webzfs` on `127.0.0.1:26619` |

Unknown arguments, and an environment name other than letters, digits, `-` and `_`, fail with exit 1.

## (KHEI) build-scripts/common.sh

Sourced by the three scripts (not run by itself). It sets `repo`, `scripts`, `env_dir` and `service` (`webzfs`), and
holds:

- `fail`: prints `<script>: <message>` on standard error and exits 1.
- `container_only`: the package-mode message and exit 1.
- `read_env_file`: reads one env file into `env_keys` / `env_values`. Literal `KEY=VALUE` lines only: blank lines and
  lines starting with `#` (after optional spaces) are skipped, the value is everything after the first `=`, taken
  as is (no quotes removed, nothing expanded). A key that is not a shell variable name fails with `file:line`. A
  missing file is empty. The file is never sourced.
- `load_build_settings <environment>`: the `build` family. Exports, in order, the entries of `build.env` and then
  of `build-<environment>.env` (when an environment is given); each overrides the process environment and the
  previous file, as build.md's precedence says. Delegated scripts inherit the result.
- `read_version`: reads `<repo>/VERSION` as versioning.md says: exactly one line (`wc -l`), read with `cat`, matched
  against `^[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]*$`, and the date part round-tripped through `date -u`, so
  `2026.02.30.5`, leading or trailing whitespace, a carriage return, a second line, a leading zero in `N` and a
  missing file all fail with a message. It never invents a version.
- `parse_args <flag> "$@"`: `--env=<environment>` into `env`, the script's one flag into `flag_set`.

## (ZSBZ) build-scripts/build.sh

`build.sh image [--env=<environment>] [--force-build]`; `build.sh package` is the container-only error.

1. Loads the `build` settings and reads `VERSION`; the image is `webzfs:<version>`.
2. Checks the machine's Docker image store with `docker image inspect webzfs:<version>`. If it is there and neither
   `--force-build` nor `--env=local` is given, it prints that it is skipped and exits 0. With `--env=local` it always
   builds.
3. Runs, on the default builder (the local image store):
   `docker build --pull --provenance=false --build-arg PACKAGE_MIRROR` with the labels
   `org.opencontainers.image.version=<version>` and `org.opencontainers.image.revision=<git HEAD>`, plus
   `org.opencontainers.image.source=$GITHUB_SERVER_URL/$GITHUB_REPOSITORY` when both are set (in the workflows), and
   tags `webzfs:<version>`. This is the image the workflows built with their own `docker build` before.
   - `PACKAGE_MIRROR` has no value on the command line, so Docker takes it from the environment (the runner sets
     it; unset locally means the public servers, [PKMR](webzfs-build.md#pkmr-package-mirror)).
   - `--build-arg GHCR_REGISTRY=$IMAGE_MIRROR` is passed whenever `IMAGE_MIRROR` is set, as build.md says. The
     `Dockerfile` declares no `GHCR_REGISTRY` today (its base images come from Docker Hub, through the registry
     mirror), so Docker only warns that the argument was not consumed.

There is no package step before the image: the `Dockerfile`'s stages build the assets and the Python virtualenv
themselves ([FXNT](docker-image.md#fxnt-dockerfile)). It never pushes, starts containers, creates git tags or
changes `VERSION`. A failed build exits non-zero.

## (PLGJ) build-scripts/publish.sh

`publish.sh [--env=<environment>] [--force-push]`:

1. Loads the `build` settings. `DOCKER_REGISTRY`, `DOCKER_REGISTRY_USER` and `DOCKER_REGISTRY_PASSWORD` must be set
   (environment or `build*.env`), or it fails naming the missing one. Reads `VERSION`.
2. Logs in with `docker login <registry> -u <user> --password-stdin` (the password on standard input), so a caller
   needs no login of its own. When `DOCKER_CONFIG` is not set (a local run), it logs out of that registry when it
   exits, so the login does not stay in `~/.docker/config.json` (this also ends a login to that registry you had
   before). When `DOCKER_CONFIG` is set (the workflows point it at the job's temp folder), it leaves the login for
   the workflow's clean up, which logs out and deletes the folder.
3. Checks `<registry>/webzfs:<version>` with `docker manifest inspect --insecure` (the registry is plain HTTP): found
   → prints that it is skipped and exits 0, unless `--force-push`, which overwrites it; "no such manifest" → push;
   any other error (login, network) fails.
4. If `webzfs:<version>` is not in the local image store, runs `build.sh image` with the same `--env`.
5. Tags it `<registry>/webzfs:<version>` and pushes that tag only, never `latest`.

## (LQEM) build-scripts/local-run.sh

`local-run.sh container [--env=<environment>] [--force-restart]`, environment `local` by default;
`local-run.sh package` is the container-only error.

- **Lock:** takes `build-scripts/runtime/local-run.lock` with `flock -n` on file descriptor 9 for the whole run; if
  another run holds it, prints `Another local-run operation is in progress` and exits 1. The kernel releases it when
  the script exits or dies; the detached log follower is started with descriptor 9 closed, so it never holds it.
- **State** in `build-scripts/runtime/` (git-ignored): `local-run.container` (the container ID), `local-run.mode`
  (`container`), `local-run.log` (the container's output) and `local-run-logs.pid` (the log follower).
- **Inspection:** the saved ID counts as ours only if that container still exists, is named `webzfs` and carries the
  label `local-run.owner=webzfs`; otherwise the state is stale and discarded. If a container named `webzfs` exists
  that is not ours (for example one started by `docker compose`), the script refuses with a message and exits 1; it
  never stops a container it did not start. Containers are looked up with `docker container inspect`, since
  `docker inspect webzfs` also matches the image `webzfs:latest`.
- **Ours, running, never restarted:** prints that it is skipped and exits 0, no build, unless `--force-restart`.
  Ours but exited, restarting or restarted: repaired (stopped, removed and started again) without
  `--force-restart`. Stopping is `docker stop -t 75`, then `docker rm`, then the follower is stopped (only when its
  PID is still a `docker logs -f` process) and the state is cleared; if the stop or remove fails, the state is kept.
- **Application settings:** the variable names are those in `env/app.env.example` plus those in the real `app`
  files. Each takes its value from `app-<environment>.env`, else `app.env`, else the process environment.
  `WEBZFS_ADMIN_USER` defaults to `admin`; `WEBZFS_ADMIN_PASSWORD` is required. The values reach `docker run`
  through its environment (`-e NAME` without a value), never its command line.
- **Build:** `build.sh image --force-build --env=<environment>`, always.
- **Run:** `docker create`, the ID saved to the state at once, then `docker start`, so a container that is created
  but fails to start is still ours and is cleaned up (by the start-check failure, or by the next run's repair). It
  is set up the way `docker-compose.yml` runs it ([WOGN](docker-image.md#wogn-docker-composeyml)): container
  `webzfs`, `--restart unless-stopped`, `--stop-timeout 75`, `--privileged`, `--pid host`, port
  `127.0.0.1:26619:26619`, the named volume `webzfs-data` on `/opt/webzfs/.config/webzfs` (the same name as the plain
  `docker run` in DOCKER.md; compose names its own `webzfs_webzfs-data`), `/dev`, `/run/udev` (read-only) and
  `/mnt` (`rshared`). `/etc/sanoid` and `/etc/zfs` are mounted only when they exist on the host, so the script never
  creates them on a machine without ZFS (Docker would create missing bind sources as empty root-owned folders).
  Then it starts `docker logs -f` detached (`setsid nohup`) into `runtime/local-run.log`, emptied first.
- **Start check:** waits up to the image's health-check start period, read from the image (120 s, build.md's fixed
  timing; 120 s also if the image had none). A failed `docker start` fails the check at once. It passes when the container is running with no restart and either its health is `healthy` or
  `http://127.0.0.1:26619/` answers 200 or 3xx (the login redirect). It fails when the container stops, restarts or
  disappears, or nothing answers in time: it then stops and removes the container, writes the container's full
  output to `local-run.log`, clears the state (keeps it, with a message, if the removal fails), prints the last 50
  log lines and exits 1. Note that the image's health check runs inside the container, so a setting that moves the
  app off port 26619 (`PORT`) can pass as `healthy` while the published port does not answer.

## (SOSY) build-scripts/env/build.env.example

Template for `build.env` and `build-<environment>.env`, listing `DOCKER_REGISTRY` (the registry `publish.sh` pushes
to), `DOCKER_REGISTRY_USER` and `DOCKER_REGISTRY_PASSWORD` (its login, used only by `publish.sh`), `PACKAGE_MIRROR`
(the package mirror base URL, [PKMR](webzfs-build.md#pkmr-package-mirror)) and `IMAGE_MIRROR` (passed as
`GHCR_REGISTRY`), all commented out. A line present in a file overrides the environment even when its value is
empty, so a copied template must not blank out a value the environment gives: uncomment only the lines you set.
CI has no such files: the runner gives these as environment variables.

## (ABGX) build-scripts/env/app.env.example

Template for `app.env` and `app-<environment>.env`: `WEBZFS_ADMIN_USER=admin` (the login account) and an empty
`WEBZFS_ADMIN_PASSWORD` (its password, required). Any `.env.example` setting can be added, for example
`SHELL_ALLOWED_USERS` or `RESTRICT_LOGIN`; `SECRET_KEY` is optional, since the entrypoint generates one into the data
volume on the first start ([MGSW](docker-image.md#mgsw-dockerentrypointsh)). These names are also the ones
local-run.sh takes from the environment when no file sets them.

## (MWHR) .gitignore: build scripts

`build-scripts/env/*.env` (the real env files) and `build-scripts/runtime/` are ignored. The upstream `env/` rule (a
Python virtualenv folder) would also hide `build-scripts/env/`, so `!build-scripts/env/` re-includes the folder and
the `*.env.example` templates are committed.

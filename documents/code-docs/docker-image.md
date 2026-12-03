# Docker image

The fork's container files: the `Dockerfile`, its entrypoint and the local compose file. How to use them is in
[DOCKER.md](../../DOCKER.md). The image is built with `build-scripts/build.sh image` and run locally with
`build-scripts/local-run.sh container` ([build-scripts.md](build-scripts.md)); how CI builds it is in
[webzfs-build.md](webzfs-build.md).

## (FXNT) Dockerfile

The image ships the web application plus every userland tool it drives (`zfs`, `zpool`, `zdb`, `smartctl`,
`sanoid`/`syncoid`, `lsblk`/`blkid`, `lsof`, ...). The ZFS **kernel module** must still come from the host: the
container runs privileged with `/dev` mounted (see [docker-compose.yml](#wogn-docker-composeyml) and `DOCKER.md`).
Keep the image's OpenZFS userland close to the host's module version; build with another `BASE_IMAGE` if they
drift apart.

Stages:

1. **assets** (`NODE_IMAGE`): installs the npm packages and builds the Tailwind stylesheet; the runtime stage copies
   the stylesheet and `static/vendor` from it.
2. **python-build** (`BASE_IMAGE`): creates the virtualenv at `/opt/webzfs/.venv`, its final path, so the scripts'
   shebangs stay valid when the runtime stage copies it.
3. **runtime** (`BASE_IMAGE`): installs the runtime packages. `zfsutils-linux` is in Debian's `contrib` component,
   so the step adds `contrib` to `debian.sources` first. It then copies the venv, the app and the built assets,
   installs the entrypoint ([MGSW](#mgsw-dockerentrypointsh)) and drops the host install and update scripts.

- **Build context:** `.dockerignore` leaves out `build-scripts/`. `COPY . /opt/webzfs` would otherwise copy the real
  env files (registry and admin passwords) and the local run's logs from `build-scripts/env/` and
  `build-scripts/runtime/` into the image; the image, its entrypoint and the app never use the scripts.
- **Health check:** `HEALTHCHECK --interval=30s --timeout=10s --start-period=120s --retries=3`, build.md's fixed
  timings: a `python3` one-liner requests `http://127.0.0.1:$PORT/` (default 26619) with a 9-second timeout, just
  under the check's own 10 s, and fails on an error or no answer (the login redirect counts as an answer). The
  deploy's [Check WebZFS is running step](webzfs-deploy.md#rslw-check-webzfs-is-running-step) and
  `local-run.sh`'s start check rely on it.

The download caches are in [TNQG](webzfs-build.md#tnqg-dockerfile-cache-mounts), the package mirror in
[PKMR](webzfs-build.md#pkmr-package-mirror), and the cron packages in
[CUGP](container-scheduler.md#cugp-dockerfile-cron-packages).

### (ICAG) Runtime environment

The `ENV` block of the runtime stage. The app runs as root inside the container, so it calls `zfs`, `zpool` and the
other tools directly instead of through sudo (see `services/utils.py`). `PATH` puts the venv first, `BIND_IP` and
`PORT` make it listen on `0.0.0.0:26619`, and `WEBZFS_SCHEDULER=cron` selects the
[cron scheduler](container-scheduler.md). Real environment variables override the values in `.env`.

## (MGSW) docker/entrypoint.sh

Runs on every container start (under `tini`), then `exec`s the command, gunicorn by default:

1. Creates the data folders (`progress`, `logs`, `generated/systemd`) in the data volume
   `/opt/webzfs/.config/webzfs`.
2. **Persistent `.env`:** on the first start, copies `.env.example` to `webzfs.env` in the data volume with a
   freshly generated `SECRET_KEY`, then links it to `/opt/webzfs/.env`, where the app reads it.
3. **JSON data files:** creates each missing one with the same defaults as `install_linux.sh`.
4. **Login account:** WebZFS authenticates through PAM against the container's `/etc/shadow`, so on every start it
   creates (or refreshes the password of) the account `WEBZFS_ADMIN_USER`, with the password from
   `WEBZFS_ADMIN_PASSWORD` or the first line of `WEBZFS_ADMIN_PASSWORD_FILE`. A user without a password stops the
   container; no user only prints a warning. The password variables are unset afterwards.
5. Warns when `/dev/zfs` is missing (the module is not loaded on the host, or `/dev` is not mounted).
6. Starts cron for scheduled tasks ([JQHA](container-scheduler.md#jqha-entrypoint-cron-start)).

## (WOGN) docker-compose.yml

Runs WebZFS from this checkout. `build-scripts/local-run.sh container` runs the same container settings without
compose ([LQEM](build-scripts.md#lqem-build-scriptslocal-runsh)); the two can't run at the same time, since both name
the container `webzfs`, and local-run.sh refuses to touch a container it did not start. With compose:

1. set `WEBZFS_ADMIN_PASSWORD` (for example in a `.env` file next to the compose file);
2. `docker compose up -d --build`;
3. open `http://localhost:26619`.

- **`privileged`:** ZFS, SMART and the block-device tools need full device access.
- **`pid: host`:** the host's PID namespace, so the process and ARC views show the real host.
- **`environment`:** any `.env.example` setting can be set here too; the commented lines are examples.
- **`ports`:** localhost only by default, matching WebZFS's own default; `"26619:26619"` exposes it on the LAN.
- **Pool mountpoints:** `rshared` makes mounts done in the container (`zpool import`, `zfs mount`) appear on the host,
  and host mounts appear in the container. Add a line for every mountpoint outside `/mnt`, like the commented
  `/tank` example.
- **Host logs (optional):** the commented `/var/log` line gives the observability and support-bundle pages the
  host's log files.

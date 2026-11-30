# Scheduled tasks in the container

A fork change (2026-11-30) so the WebZFS **Scheduling** page works when WebZFS runs as a Docker container, as it
does in the Dokploy service. Scrubs, SMART self-tests, Syncoid jobs and health checks created there now run.

**Why:** on Linux, upstream WebZFS registers each task as a systemd timer with `sudo systemctl`. In the container,
`systemctl` cannot reach the host's systemd ("Running in chroot, ignoring command"), so a task looked saved but never
ran. Upstream already has a second backend for FreeBSD and NetBSD: one WebZFS-managed block in the root crontab. The
container now uses that backend.

| Setting | Where | Meaning |
| ------- | ----- | ------- |
| `WEBZFS_SCHEDULER=cron` | `ENV` in the `Dockerfile` | Linux uses the crontab block instead of systemd timers. Unset or any other value: systemd timers, as upstream. |

How it fits together:

1. The image installs `cron` and the entrypoint starts it ([JQHA](#jqha-entrypoint-cron-start)).
2. Saving, enabling, disabling or deleting a schedule rewrites the WebZFS block in root's crontab
   (`TaskScheduler._sync_crontab_block`, upstream code). Lines outside the block are kept.
3. At startup `reconcile_scheduled_tasks` (`config/app.py`) calls `TaskScheduler.sync_all()`, which rebuilds the
   block from the schedule files in the data volume (`/opt/webzfs/.config/webzfs`). The crontab itself is not in a
   volume and is lost when the container is recreated; this rebuild brings it back.
4. Each cron line runs `python -m services.task_runner --task-type <type> --task-id <id>` from `/opt/webzfs` with
   `HOME` and `PATH` set ([XUIZ](#xuiz-_cron_path_assignment)), and appends its output to
   `/opt/webzfs/webzfs_tasks.log` (inside the container, not kept across restarts). Results and history are written
   by the runner to the data volume, so they show in the UI as before.
5. Every crontab write holds the same file lock (`generated/systemd/.lock` in the data volume) that the systemd
   backend uses, because each gunicorn worker runs the startup sync.

Limits:

- Tasks run only while the WebZFS container is running.
- The UI shows the task's scheduler as `cron` / `root crontab` / `managed`; it does not check that cron is alive.
- Times follow the container's time zone (UTC unless `TZ` is set).

## (EHCC) _uses_systemd

In `services/job_scheduler.py`. True only on Linux when `WEBZFS_SCHEDULER` is not `cron` (case-insensitive,
surrounding spaces ignored). `register_task`, `unregister_task`, `sync_all`, `get_registration_error` and
`get_scheduler_status` call it instead of `_is_linux()`, so with `cron` set every one of them takes the crontab
path. FreeBSD and NetBSD always take the crontab path, as before.

## (XUIZ) _cron_path_assignment

In `services/job_scheduler.py`. Returns `PATH=<the web app's PATH> ` (shell-quoted) for the start of a cron line, or
an empty string when the app has no `PATH`. cron starts jobs with a minimal `PATH` (`/usr/bin:/bin`), which on
Debian misses `/usr/sbin`, where `zpool`, `zfs` and `smartctl` live; with the app's own `PATH` the runner finds the
same tools the web interface uses. It applies to the BSD crontab lines too.

## (CUGP) Dockerfile cron packages

The runtime stage installs `cron` with the other packages and then deletes every file in `/etc/cron.d` and
`/etc/cron.{hourly,daily,weekly,monthly,yearly}`. Those come from Debian packages in the image, chiefly
`zfsutils-linux`'s monthly scrub and trim of every pool. The host runs the same jobs from its own zfsutils-linux,
so leaving them in the container would scrub and trim every pool twice. Only WebZFS's own block runs in the
container's cron.

## (JQHA) Entrypoint cron start

In `docker/entrypoint.sh`, just before `exec`: when `WEBZFS_SCHEDULER` is `cron`, it starts the `cron` daemon (it
detaches by itself). If `cron` is missing or fails to start, it prints a warning and the web interface still starts;
scheduled tasks then do not run.

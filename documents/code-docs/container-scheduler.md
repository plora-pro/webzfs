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
   `HOME` and `PATH` set ([UHBD](#uhbd-taskscheduler_sync_crontab_block)), and appends its output to
   `/opt/webzfs/webzfs_tasks.log` (inside the container, not kept across restarts). Results and history are written
   by the runner to the data volume, so they show in the UI as before.
5. Every crontab write holds the same file lock that the systemd backend uses
   ([LCSU](#lcsu-taskschedulerregister_task)).

Limits:

- Tasks run only while the WebZFS container is running.
- The UI shows the task's scheduler as `cron` / `root crontab` / `managed`; it does not check that cron is alive.
- Times follow the container's time zone (UTC unless `TZ` is set).

## (EHCC) _uses_systemd

In `services/job_scheduler.py`. True only on Linux when `WEBZFS_SCHEDULER` is not `cron` (case-insensitive,
surrounding spaces ignored). The `TaskScheduler` methods below call it instead of `_is_linux()`, so with `cron` set
every one of them takes the crontab path. FreeBSD and NetBSD always take the crontab path, as before.

## (XUIZ) _cron_path_assignment

In `services/job_scheduler.py`. Returns `PATH=<the web app's PATH> ` (shell-quoted) for the start of a cron line, or
an empty string when the app has no `PATH`. cron starts jobs with a minimal `PATH` (`/usr/bin:/bin`), which on
Debian misses `/usr/sbin`, where `zpool`, `zfs` and `smartctl` live; with the app's own `PATH` the runner finds the
same tools the web interface uses. It applies to the BSD crontab lines too.

## Fork changes in upstream TaskScheduler methods

`TaskScheduler` in `services/job_scheduler.py` is upstream code; these methods carry fork edits. Upstream's own
docstrings are kept.

### (QFKI) TaskScheduler.get_registration_error

Checks `_uses_systemd()` instead of `_is_linux()`: with the cron backend there are no systemd registration errors,
so it returns an empty string.

### (LCSU) TaskScheduler.register_task

Chooses the backend with `_uses_systemd()` instead of `_is_linux()`. The crontab path now holds the unit lock
(`generated/systemd/.lock` in the data volume, the same lock the systemd path uses) around `_sync_crontab_block`,
because every gunicorn worker runs the startup sync and two writers would otherwise race on the crontab.

### (YEXJ) TaskScheduler.unregister_task

The same two changes as [register_task](#lcsu-taskschedulerregister_task): backend chosen with `_uses_systemd()`,
and the crontab rewrite under the unit lock.

### (ZTCL) TaskScheduler.sync_all

The same two changes as [register_task](#lcsu-taskschedulerregister_task). Called at startup by
`reconcile_scheduled_tasks`, it rebuilds the crontab block from the schedule files.

### (EPWY) TaskScheduler.get_scheduler_status

Chooses the backend with `_uses_systemd()`, so with the cron backend the UI shows `cron` / `root crontab` /
`managed`.

### (UHBD) TaskScheduler._sync_crontab_block

Each generated cron line now has the app's `PATH` after `HOME`, from [_cron_path_assignment](#xuiz-_cron_path_assignment).

## (HRQK) systemd_env test fixture

In `tests/test_job_scheduler_systemd.py` (upstream). The fork's only change: it removes `WEBZFS_SCHEDULER` from the
environment, so the systemd tests take the systemd backend even when they run where it is set to `cron` (for
example inside the image).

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

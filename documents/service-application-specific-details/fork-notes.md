# webzfs: fork notes

What in this repository is ours, what comes from the original project, and which files agents use. Where webzfs runs
and how it connects: [services.md](../../../../project-knowledge-base/project-specific-details/services.md).

## Original project

webzfs is a fork of the open-source WebZFS project ([webzfs/webzfs](https://github.com/webzfs/webzfs), remote
`upstream`): a ZFS web UI in Python (FastAPI) with server-rendered templates (Jinja and HTMX). It keeps the original
stack, folder layout and design; [monolith.md](../../../../project-guidelines/monolith.md) does not apply to it.
The code is easy to follow by name: `views/zfs_<x>.py` (routes) → `services/zfs_<x>.py` (runs the `zfs`/`zpool`
commands) → `templates/zfs/<x>/` (pages). Upstream's own guide to adding a feature is
[add_feature_demo/README.md](../../add_feature_demo/README.md).

## Ours

- `Dockerfile`, `docker/entrypoint.sh`, `docker-compose.yml` and [DOCKER.md](../../DOCKER.md): running it as a container.
- `build-scripts/`, `VERSION` and `.github/`: building, running, releasing and deploying.
- The "About this fork" note at the top of [README.md](../../README.md).
- Our code changes, each documented in [documents/code-docs/](../code-docs/): `LOGIN_DISABLED`
  ([login-disabled.md](../code-docs/login-disabled.md)) and the cron scheduler in the container
  ([container-scheduler.md](../code-docs/container-scheduler.md)).

Everything else is the original project's code and is changed only when a task needs it, so merges from `upstream`
stay small.

## Not used here

webzfs is built and run only as a container, through `build-scripts/build.sh image` and
`build-scripts/local-run.sh container` ([build-scripts.md](../code-docs/build-scripts.md)). These original-project
files describe other ways and are not used in this project; they stay in the repository unchanged:
- `run.sh`, `run_dev.sh` and [BUILD_AND_RUN.md](../../BUILD_AND_RUN.md) (running on the host);
- `install_*.sh`, `update_*.sh`, `setup_dev_*.sh`, `webzfs-install.yml`, `sudoers.d/`, `ports/` and `flake.nix`
  (installing on a host or other systems).

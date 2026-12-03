# webzfs-build workflow

## (LCHN) .github/workflows/webzfs-build.yml

One workflow, two jobs to do, depending on what started it:

| Started by | What it does |
| ---------- | ------------ |
| a pull request into `main` (opened, new commits, reopened) | builds the image to prove it builds; pushes nothing, tags nothing |
| a push to `main` (a merged pull request), or `workflow_dispatch` on `main` | releases `VERSION`: builds it unless the registry already has it, pushes `<version>` (not `latest`), tags `v<version>`; it never deploys. A manual run may also rerun an already released version, and with `skip_if_present` off overwrite its image ([skip_if_present](#txzy-skip_if_present-input)) |

Either way it removes everything the build produced at the end.

- **Job name:** `build`. The ruleset on `main` requires it, next to `version-check`, so a pull request can merge
  only after its build succeeded. Never rename it.
- **Runner:** any of the plora-pro organization's four runners `dokploy-runner-1` to `dokploy-runner-4` (labels
  `self-hosted`, `dokploy`). Docker commands go to that runner's own Docker-in-Docker sidecar, not to the host's
  Docker engine. A pull request from a **fork**
  never runs there: its job runs on `ubuntu-latest` and fails at once ([Refuse fork pull request](#ahrb-refuse-fork-pull-request-step)).
- **Publishing** (registry check, push, release tag) happens only when the event is not a pull
  request **and** the ref is `main`; the Version step outputs that as `publish`. A `workflow_dispatch` on another
  branch only builds.
- **Registry login** comes from the runner, not from GitHub secrets: it gives every job `DOCKER_REGISTRY`,
  `DOCKER_REGISTRY_USER` and `DOCKER_REGISTRY_PASSWORD`, set in its Dokploy Environment tab, so any repository on
  this runner can push. The workflow has no login step: `publish.sh` logs in itself in the
  [Push image step](#jdlq-push-image-step), and the registry check reads anonymously (the registry allows anonymous
  reads on the LAN). The registry is Nexus's `docker-hosted` repository (`192.168.0.101:11783`). The runner
  also gives `PACKAGE_MIRROR`, the [package mirror](#pkmr-package-mirror) the image build downloads through.
- **Permissions:** `contents: write`, for the release tag. Pull request builds don't use the token: checkout keeps
  no credentials, and the tag step is skipped.
- **Concurrency:** group `webzfs-build-<pull request number>` for pull requests, `webzfs-build-refs/heads/main`
  for `main`; a newer run in the same group cancels the running one. So a new commit on a pull request cancels
  that pull request's previous build, and pull request builds never cancel a release. A cancelled release's
  version is never tagged, and the next pull request's higher `N` still passes the checks.
- **Image tags:** the build pushes only `<registry>/webzfs:<version>`, which never changes. `latest` is moved only by
  the deploy workflow, so it is always the deployed version (decided 2026-12-01). Nexus keeps every tag (Community Edition has no "keep the last N" cleanup); its Docker GC task removes
  only untagged images. Every build tags the image `webzfs:<version>` locally (`build.sh`); only a publishing run
  adds the registry tag `<registry>/webzfs:<version>` (`publish.sh`).
- **Single image manifest:** `build.sh` builds with `--provenance=false`, so each release is one plain image manifest, not an
  image index holding the image plus a build-provenance record. Registry tools that don't follow indexes (for
  example registry web consoles) then see its real size. The image's OCI labels still record its version, commit
  and source.
- The image is built with `build-scripts/build.sh image` and pushed with `build-scripts/publish.sh`
  ([build-scripts.md](build-scripts.md)); webzfs is container-only, so it has no package build (an exception, see
  [service-application-exceptions.md](../service-application-specific-rules/service-application-exceptions.md#buildmd-package-mode)).

### (TXZY) skip_if_present input

A checkbox on **Run workflow** (`workflow_dispatch` only), **on by default**. Pushes and pull requests behave as if it
were on. It decides what a manual run on `main` does when the registry already has `<version>` (added 2026-12-01,
after a manual run of an already released `main` failed in the Version step):

| `skip_if_present` | Image `<version>` in the registry | Image missing |
| ----------------- | --------------------------------- | ------------- |
| on (default) | nothing is built or pushed; the run passes with a notice | built and pushed |
| off | **rebuilt and pushed over it**, with a large warning in the log, as a `::warning::` annotation and in the run summary | built and pushed |

The release tag is never moved: if `v<version>` already exists it stays on its commit. When an overwrite builds a
different commit than the tag's, the warning says that the image no longer matches its tag. No build deploys; run
the deploy workflow afterwards to put the new image on the server.

### (AHRB) Refuse fork pull request step

Runs only for a pull request whose head repository is not this repository. The job then runs on `ubuntu-latest`
(the `runs-on` expression picks it, so a stranger's code never reaches the self-hosted runner), and this step
fails it with "Pull requests from forks are not built". A skipped job would count as passed for the required
`build` check, so the job runs and fails instead. A maintainer who wants to merge such a change pushes the branch
to this repository and opens the pull request from there.

### (ZPVC) Docker config folder step

Points `DOCKER_CONFIG` at the job's temp folder, so the registry login is never written to the runner's home.
It is set in a step because the `runner` context is not available in job-level `env`.

### (THTD) Version step

The release backstop of `release-deploy.md` ([Release](../../../../project-guidelines/project-generic-rules/release-deploy.md#release-after-the-merge)), run for pull requests too: it stops the job before anything is built
unless

1. `VERSION` exists and matches `yyyy.mm.dd.N`;
2. the tag `v<version>` does not exist yet;
3. `N` is greater than the highest `N` among the existing valid `v*` tags (none → passes).

This catches what the branch rule can't: a merge of a failing pull request on a private repository under the
GitHub Free plan, and direct pushes to `main`. Checkout uses `fetch-depth: 0`, so all tags are present.

Exception for `workflow_dispatch`: an existing `v<version>` tag is allowed. The version is then **released**
(`released=true`, with a notice naming the tag's commit), rule 3 is skipped, and the Tag release step will not run.
Pushes and pull requests still fail with "tag v<version> already exists: bump VERSION".

Outputs for the later steps: `version`; `released`; `publish` (`true` only for a push or dispatch on `main`); `image`, which
is `$DOCKER_REGISTRY/webzfs` when publishing (the name the registry check and the push summary use) and plain
`webzfs` otherwise. The build itself always tags the local `webzfs:<version>`. `DOCKER_REGISTRY` is required only
when publishing.

### (YBCW) Registry check step

Publishing runs only. Anonymously (there is no login step; Nexus allows anonymous reads on the LAN), asks the registry for `<image>:<version>` with
`docker manifest inspect --insecure` (the registry is plain HTTP):

- **found**, `skip_if_present` on (always for pushes) → `build=false`: the Build image and Push image steps are
  skipped, and a notice and a summary line say so. The release tag is still created if it is new. This covers a
  re-run after the push succeeded but the tag failed.
- **found**, `skip_if_present` off → `build=true`: built and pushed over the existing image, with the overwrite
  warning described in [skip_if_present](#txzy-skip_if_present-input).
- **"no such manifest"** → `build=true`: build and push as usual.
- **any other error** (registry down, network) → the job fails, rather than guess.



### (XGYL) Build image step

Runs for every non-publishing build (pull requests, manual runs on other branches), and on `main` when the registry
check says `build=true`: no image yet, or `skip_if_present` off. Runs `build-scripts/build.sh image`
([ZSBZ](build-scripts.md#zsbz-build-scriptsbuildsh)), which builds with
`--pull --provenance=false --build-arg PACKAGE_MIRROR` (the runner's value, see [Package mirror](#pkmr-package-mirror)),
the OCI labels `version`, `revision` (the checked-out commit, `GITHUB_SHA`) and `source` (from `GITHUB_SERVER_URL`
and `GITHUB_REPOSITORY`), and tags `webzfs:<version>`; then lists the `webzfs` images. The clean up removes every
`webzfs` image after each run, so the local image check in `build.sh` finds none and always builds.

### (JDLQ) Push image step

Runs when the registry check says `build=true`. Runs `build-scripts/publish.sh`
([PLGJ](build-scripts.md#plgj-build-scriptspublishsh)), with `--force-push` only on a `workflow_dispatch` with
`skip_if_present` off. `publish.sh` logs in with the runner's `DOCKER_REGISTRY_USER` and `DOCKER_REGISTRY_PASSWORD`
(into the job's `DOCKER_CONFIG` folder), checks the registry again, tags the local `webzfs:<version>` as
`<registry>/webzfs:<version>` and pushes that tag only. A missing password fails here, with
`publish.sh: DOCKER_REGISTRY_PASSWORD is not set`. The step adds a "Pushed" line to the run summary.

### (DEWF) Tag release step

Publishing runs only, and only when the Version step found no `v<version>` tag (`released` is not `true`), after the
image is in the registry (pushed now, or found by the registry check). Creates
the annotated tag `v<version>` on the built commit, with the GitHub Actions bot as tagger, and pushes it with the
job's `GITHUB_TOKEN`, passed as an HTTP header for this one command (checkout keeps no credentials). Tags pushed
with `GITHUB_TOKEN` do not start other workflows.

If the job fails after the push but before the tag, a re-run passes the Version step again, finds the image in
the registry, skips the build and push, and creates the tag.

### (CEDP) Clean up step

Always runs, also after a failed or cancelled build. It removes what the run made and keeps what the next build
can reuse (decided 2026-11-30, to stop every build starting from nothing):

1. logs out of the registry and deletes the Docker config folder;
2. removes stopped containers (`docker container prune -f`);
3. removes every `webzfs` image, local or registry-named (`<registry>/webzfs:<tag>`), and then dangling images;
4. removes unused volumes (`docker volume prune -af`);
5. trims the build cache: entries unused for 7 days go (`docker builder prune --filter until=168h`), then the rest is
   capped at 20 GB (`--max-used-space 20GB`, or `--keep-storage 20GB` on an older Docker CLI);
6. prints `docker system df`.

Base images (`debian:trixie-slim`, `node:22-trixie-slim`) and the layer cache stay on the runner's Docker engine
(each runner has its own engine and cache volume), so the next build on that runner reuses every unchanged step,
including the `apt-get` and `pip` layers. A build on another runner uses that runner's cache. Each engine belongs to
its runner alone and fork pull requests never run on it, so only this organisation's own branches share a cache. Cache entries are matched by the exact instruction and its inputs, so a changed
Dockerfile line or dependency file rebuilds from that step on.

## (TNQG) Dockerfile cache mounts

The `Dockerfile` mounts BuildKit caches on the steps that download packages:

| Step | Cache mount |
| ---- | ----------- |
| `npm ci` (assets stage) | `/root/.npm` |
| `apt-get install` (python-build and runtime stages) | `/var/cache/apt` and `/var/lib/apt/lists`, `sharing=locked` |
| `pip install` (python-build stage) | `/root/.cache/pip` |

The mounts are not part of the image, so it is the same as before. When a step's layer is reused, they are not
touched. When it reruns (for example after `requirements.txt` or `package-lock.json` changed), only new or changed
packages are downloaded; the rest come from the mount. For that:

- each apt step deletes `/etc/apt/apt.conf.d/docker-clean` (Debian images ship it to empty the package cache after
  every install) and no longer deletes `/var/lib/apt/lists` itself: both folders are mounts, so nothing of them ends
  up in the layer;
- the python-build stage no longer sets `PIP_NO_CACHE_DIR=1`.

The mounts live in the runner's build cache and are trimmed with it by the [clean up step](#cedp-clean-up-step).

## (PKMR) Package mirror

The `Dockerfile` takes an optional build argument `PACKAGE_MIRROR`: the base URL of the Nexus repositories
(`http://192.168.0.101:11781/repository`), which the runner sets and the workflows pass with
`--build-arg PACKAGE_MIRROR`. Empty or unset (local builds), every step uses the public servers as before.

| Step | With `PACKAGE_MIRROR` |
| ---- | --------------------- |
| `npm ci` (assets stage) | `--registry=<mirror>/npm-group/` |
| `apt-get` (python-build and runtime stages) | see [(APMR)](#apmr-apt-through-the-mirror) |
| `pip install` (python-build stage) | see [(PPMR)](#ppmr-pip-through-the-mirror) |

The packages are the same (Nexus proxies npmjs, PyPI and Debian, whose signatures apt still checks), so the image
is the same; the mirror only keeps the downloads on the LAN. The cache mounts still apply.

### (APMR) apt through the mirror

In the python-build and runtime stages, with `PACKAGE_MIRROR` set, `debian.sources` points at
`<mirror>/debian-trixie` and `<mirror>/debian-trixie-security` for that step only; the original file is put back,
so the image keeps the public Debian sources.

### (PPMR) pip through the mirror

In the python-build stage, with `PACKAGE_MIRROR` set, pip installs with `PIP_INDEX_URL=<mirror>/pypi-group/simple`,
and the mirror's host as `PIP_TRUSTED_HOST` (plain HTTP).

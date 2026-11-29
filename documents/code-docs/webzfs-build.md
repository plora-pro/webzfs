# webzfs-build workflow

## (LCHN) .github/workflows/webzfs-build.yml

Builds the Docker image for the version in `VERSION`, pushes it to the Zot registry, tags the commit, then
removes everything the build produced. Runs on every push to `main` and on demand (`workflow_dispatch`).

- **Runner:** `dokploy-runner-1` (plora-pro organization, labels `self-hosted`, `dokploy`). Docker commands go
  to the runner's own Docker-in-Docker sidecar, not to the host's Docker engine.
- **Registry login** comes from the runner, not from GitHub secrets: it gives every job `DOCKER_REGISTRY`,
  `DOCKER_REGISTRY_USER` and `DOCKER_REGISTRY_PASSWORD`, set in its Dokploy Environment tab, so any repository on
  this runner can push.
- **Permissions:** `contents: write`, for the release tag.
- **Concurrency:** one build per branch; a newer push cancels the running build. A cancelled build's version is
  never tagged, and the next pull request's higher `N` still passes the checks.
- **Image tags:** `<registry>/webzfs:<version>`, which never changes, and `latest`, which moves to the newest
  build. Zot keeps the 20 most recently pushed tags per image (`latest` counts as one).
- **Single image manifest:** `docker build --provenance=false`, so each release is one plain image manifest, not an
  image index holding the image plus a build-provenance record. Registry tools that don't follow indexes (the
  registry console's analytics) then see its real size. The image's OCI labels still record its version, commit
  and source.
- The image is built with `docker build` directly; it will call `build-scripts/build.sh` once that exists
  (`agent-rules/build-deploy.md`).

### (ZPVC) Docker config folder step

Points `DOCKER_CONFIG` at the job's temp folder, so the registry login is never written to the runner's home.
It is set in a step because the `runner` context is not available in job-level `env`.

### (THTD) Version step

The release backstop of `build-deploy.md`: it stops the job before anything is built unless

1. `VERSION` exists and matches `yyyy.mm.dd.N`;
2. the tag `v<version>` does not exist yet;
3. `N` is greater than the highest `N` among the existing valid `v*` tags (none → passes).

This catches what the branch rule can't: a merge of a failing pull request on a private repository under the
GitHub Free plan, and direct pushes to `main`. Checkout uses `fetch-depth: 0`, so all tags are present. The
step outputs `version` and `image` (`$DOCKER_REGISTRY/webzfs`) for the later steps.

### (DEWF) Tag release step

Runs only after both image tags are pushed. Creates the annotated tag `v<version>` on the built commit, with the
GitHub Actions bot as tagger, and pushes it with the job's `GITHUB_TOKEN`, passed as an HTTP header for this one
command (checkout keeps no credentials). Tags pushed with `GITHUB_TOKEN` do not start other workflows.

If the job fails after the push but before the tag, a re-run passes the Version step again and pushes the same
image again before tagging.

### (CEDP) Clean up step

Always runs, also after a failed or cancelled build: logs out of the registry, deletes the Docker config folder,
and runs `docker system prune -af --volumes`. The Docker engine belongs to this runner alone, so this drops the
images, build cache, pulled base images, stopped containers and unused volumes.

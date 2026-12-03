# webzfs: exceptions to the project guidelines

Where webzfs differs from the gps-tracker project guidelines in `../../../../project-guidelines/` (see `project-guidelines-root.md` section 4). Each
entry overrides the named rule, for webzfs only.

## build.md: package mode

- **Overrides:** [build.md, build.sh](../../../../project-guidelines/project-generic-rules/build.md#buildsh) (the
  `package` operation, and `image` building the package first) and
  [build.md, local-run.sh](../../../../project-guidelines/project-generic-rules/build.md#local-runsh) (package mode).
- **Instead:** webzfs is built and run only as a container. `build-scripts/build.sh package` and
  `build-scripts/local-run.sh package` print that webzfs is container-only and exit 1. `build.sh image` builds the
  image straight from the `Dockerfile`, whose stages build the assets and the Python virtualenv; there is no
  package step before it. Everything else follows build.md: `build.sh image`, `publish.sh` and
  `local-run.sh container`, used by the workflows and locally
  ([build-scripts.md](../code-docs/build-scripts.md)).
- **Why:** upstream webzfs is meant to run without Docker. The fork's Docker setup partly breaks that way of
  running, so webzfs is built and run only as a container.
- **Date:** 2026-12-04.

## Deploy and build workflows: older template

- **Overrides:** [github-deployment.md, The deploy workflow](../../../../project-guidelines/project-generic-rules/github-deployment.md#the-deploy-workflow),
  [deploy-target.md, The deploy workflow](../../../../project-knowledge-base/project-specific-rules/deploy-target.md#the-deploy-workflow)
  and [release-deploy.md, Deploying an image](../../../../project-guidelines/project-generic-rules/release-deploy.md#deploying-an-image)
  (steps 4 and 5), and the Version step of
  [github-deployment.md, The build workflow](../../../../project-guidelines/project-generic-rules/github-deployment.md#the-build-workflow).
- **Instead:** `webzfs-deploy.yml` keeps the template from before 2026-12-04: a 60-minute timeout instead of 90;
  no "Stop the running service" step before the redeploy (Dokploy's own redeploy replaces the container); and an
  app check that waits up to 3 minutes for the container to be healthy and the LAN URL `/` to answer 200 or a
  redirect, instead of at least 5 minutes on a health URL answering 200 only. Both workflows read `VERSION` with
  `tr -d '[:space:]'` instead of the template's strict one-line check (`build.sh` still checks it strictly).
- **Why:** decided by the user when webzfs moved to the build scripts; accepted that a start slower than about 3
  minutes (the image's health check allows 120 s before failures count) may fail a deploy that would have
  succeeded.
- **Date:** 2026-12-04.

## agents-guidelines.md: 7. Version Control

- **Overrides:** [agents-guidelines.md, 7. Version Control](../../../../project-guidelines/project-generic-rules/agents-guidelines.md#7-version-control), "No AI
  Mention in Commits", for older commits only.
- **Instead:** the five commits made on 2026-11-29, before the rule reached this repository (`bce78b9`,
  `30aebfb`, `78ad692`, `f7cf080`, `76c78d0`), keep their `Co-Authored-By` trailers; history is not
  rewritten. Every newer commit follows the rule.
- **Why:** they are on the protected `main` with release tags after them; rewriting them would need a ruleset
  bypass and would move every tag.
- **Date:** 2026-12-01.

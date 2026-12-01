# webzfs: exceptions to the project guidelines

Where webzfs differs from the gps-tracker project guidelines in `../../../../project-guidelines/` (see `project-guidelines-root.md` section 4). Each
entry overrides the named rule, for webzfs only.

## build-deploy.md: build.sh

- **Overrides:** [build-deploy.md, build.sh](../../../../project-guidelines/project-generic-rules/build-deploy.md#buildsh), and the templates in
  [github-deployment.md, The build workflow](../../../../project-guidelines/project-generic-rules/github-deployment.md#the-build-workflow) and
  [The deploy workflow](../../../../project-guidelines/project-generic-rules/github-deployment.md#the-deploy-workflow), which call `build-scripts/build.sh`.
- **Instead:** there is no `build-scripts/build.sh`. The build and deploy workflows run `docker build` themselves
  on the repository's `Dockerfile` (image name from the job's `IMAGE_NAME` env, `webzfs`), with the same
  options `build.sh` would use: `--pull --provenance=false --build-arg PACKAGE_MIRROR`, the OCI labels
  `version`, `revision` and `source`, and the tag `<image>:<version>`. Everything else (version backstop,
  registry check, push, release tag, deploy, clean up) follows the templates
  ([webzfs-build.md](../code-docs/webzfs-build.md), [webzfs-deploy.md](../code-docs/webzfs-deploy.md)).
- **Why:** upstream webzfs is meant to run without Docker. The fork added Docker, which partly breaks that way of
  running, so webzfs is built and run directly with Docker.
- **Date:** 2026-12-01.

## build-deploy.md: local-run.sh

- **Overrides:** [build-deploy.md, local-run.sh](../../../../project-guidelines/project-generic-rules/build-deploy.md#local-runsh).
- **Instead:** there is no `build-scripts/local-run.sh`, no `local-container.env.example` and no `local-run.*`
  lines in `.gitignore`. webzfs runs only as its Docker container: locally with `docker compose`
  (`docker-compose.yml`, see [DOCKER.md](../../DOCKER.md)), deployed as the Dokploy service.
- **Why:** upstream webzfs is meant to run without Docker. The fork added Docker, which partly breaks that way of
  running, so webzfs is built and run directly with Docker.
- **Date:** 2026-12-01.

## agents-guidelines.md: 7. Version Control

- **Overrides:** [agents-guidelines.md, 7. Version Control](../../../../project-guidelines/project-generic-rules/agents-guidelines.md#7-version-control), "No AI
  Mention in Commits", for older commits only.
- **Instead:** the five commits made on 2026-11-29, before the rule reached this repository (`bce78b9`,
  `30aebfb`, `78ad692`, `f7cf080`, `76c78d0`), keep their `Co-Authored-By` trailers; history is not
  rewritten. Every newer commit follows the rule.
- **Why:** they are on the protected `main` with release tags after them; rewriting them would need a ruleset
  bypass and would move every tag.
- **Date:** 2026-12-01.

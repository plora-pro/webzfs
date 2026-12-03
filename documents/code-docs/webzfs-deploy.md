# webzfs-deploy workflow

## (TPID) .github/workflows/webzfs-deploy.yml

Deploys a release to the **WebZFS** compose service in Dokploy (project **Administrative**, compose ID
`9clKKh5wTMl5NEkMJBkjP`), which runs `127.0.0.1:11783/webzfs:latest` (Nexus `docker-hosted`) on the Dokploy server, LAN port 11779.

| Started by | Deploys |
| ---------- | ------- |
| `workflow_dispatch` (**Run workflow**), with an optional `version` input | that version (an older one rolls back); **empty = the latest version on `main`**: the run checks out `main` and reads its `VERSION` |

Deploys only when started by hand (decided 2026-12-01): a merge to `main` releases an image but never deploys it. Nothing else starts it: no build, merge or
pull request.

Steps: version → registry login → registry check → build only if the image is missing → point `latest` at the
version → note the newest Dokploy deployment → redeploy the Dokploy service → wait for it to finish → check that
WebZFS is up and stays up → clean up.

- **Job name:** `deploy`. Runner `[self-hosted, dokploy]`, like the build.
- **Permissions:** `contents: read`; it pushes images, never git tags.
- **Concurrency:** one group, `webzfs-deploy`, **not** cancelled: deploys queue and run in order.
- **Service settings** (job `env`): `DOKPLOY_COMPOSE_ID` (`9clKKh5wTMl5NEkMJBkjP`), `DOKPLOY_APP_NAME`
  (`administrative-webzfs-qlowj5`, the compose service's app name, which prefixes its container names) and
  `APP_URL` (`http://192.168.0.101:11779/`).
- **Checkout:** `main`, with full
  history and tags (`fetch-depth: 0`), without keeping the token.
- **Runner settings it needs:** `DOCKER_REGISTRY`, `DOCKER_REGISTRY_USER`, `DOCKER_REGISTRY_PASSWORD` (as for the
  build), plus `DOKPLOY_URL` and `DOKPLOY_API_KEY`, all from the runner's Dokploy Environment tab.
- **`DOCKER_CONFIG`** points at the job's temp folder (first step), as in the build workflow.
- The Dokploy service pulls `latest` on every deploy (`pull_policy: always`), so redeploying is how a new
  `latest` reaches the server.

### (TXON) Version step

Takes the `version` input, or else `VERSION` from the checked-out commit, and fails unless it matches
`yyyy.mm.dd.N` and the runner provides `DOCKER_REGISTRY`, `DOKPLOY_URL` and `DOKPLOY_API_KEY`. Masks the API key
in the log, then outputs `version`, `image` (`$DOCKER_REGISTRY/webzfs`), `dokploy_url` and `dokploy_api_key` for the
later steps. (Runner environment variables are not in the `env` context, so they reach the action's inputs as
step outputs.)

### (WAMR) Registry check step

`docker manifest inspect --insecure <image>:<version>`: found → `exists=true`; "no such manifest" →
`exists=false`; any other error fails the job.

### (CNVL) Build missing image step

Runs only when the registry doesn't have the version. Builds it from the git tag `v<version>` if it exists, else
from the checked-out commit if its `VERSION` is that version; otherwise fails, because there is no source for it.
It runs `build-scripts/build.sh image` ([ZSBZ](build-scripts.md#zsbz-build-scriptsbuildsh), built like the
release: `--pull --provenance=false --build-arg PACKAGE_MIRROR`, OCI labels, local tag `webzfs:<version>`) and then
`build-scripts/publish.sh` ([PLGJ](build-scripts.md#plgj-build-scriptspublishsh)), which tags and pushes
`<image>:<version>`. Release tags made before the build scripts existed have no
`build.sh` or `publish.sh`: the step copies main's `build-scripts/` to the runner's temp folder before checking out
the tag and, when the tag lacks `publish.sh`, puts main's copies into the checked-out tree, so the old source is
built with today's scripts. It never creates a git tag: tags are made only by `webzfs-build`.

### (EXDP) Point latest step

Pulls `<image>:<version>` unless it was just built, tags it `latest` and pushes that. Only this step moves `latest`
(the release build pushes `<version>` only), so `latest` is always the deployed version, and a rollback moves it back.

### (WRZV) Deploy to Dokploy step

[`qbix-tech/dokploy-deploy-action`](https://github.com/qbix-tech/dokploy-deploy-action), pinned to the v1.0.0 commit
`ce0bb2db07974f1a611ca4f8f1c30786b1897af6`. With `type: compose` and `compose_id`, it sends one
`POST <dokploy_url>/api/compose.deploy` with `{"composeId": "<id>"}` and the key in the `X-API-Key` header, and
fails unless the answer is HTTP 200. It contacts no other host.

- It only **starts** the deployment (Dokploy answers 200 once it has queued it); the
  [Wait for deployment](#wjsu-wait-for-deployment-step) step after it decides whether the deploy succeeded.
- The compose ID is always passed: the action's lookup by project and app name doesn't work.

### (MKEL) Last deployment step

Before triggering, reads the service's deployments from Dokploy
(`GET <dokploy_url>/api/deployment.allByCompose?composeId=<id>`, key in the `x-api-key` header, a plain JSON list)
and outputs the `deploymentId` of the newest one (by `createdAt`), or empty when there is none. The wait step uses
it to tell the deployment this run starts from older ones.

### (WJSU) Wait for deployment step

Polls the same list every 10 seconds for up to **10 minutes**, looking at the newest deployment:

- still the one recorded before the trigger, or `running` (or `queued`) → keep waiting;
- a new one with status `done` → the step passes and the job summary names it;
- a new one with any other status (`error`, `cancelled`, ...) → the job fails with Dokploy's `errorMessage`, for
  example a failed image pull;
- 10 minutes without a finished new deployment → the job fails.

So this step is green only when Dokploy's deployment itself finished; whether the app then runs is the next
step's job. Needs `curl` and `jq` on the runner (the deploy action needs
them too).

### (RSLW) Check WebZFS is running step

Runs after the deployment finished, so a deploy that "worked" but left a broken app still fails the job. One probe
checks two things:

1. **The container**, as Dokploy sees it: `GET <dokploy_url>/api/docker.getContainersByAppNameMatch?appName=<app
   name>&appType=docker-compose` (header `x-api-key`), first container in the list. It must be `running` with a
   status containing `(healthy)`, the result of the image's own `HEALTHCHECK` (it requests WebZFS's page every 30
   seconds).
2. **The page**, from the runner: `APP_URL` must answer HTTP 200, or a 3xx redirect (the login page, if login is
   ever turned back on).

The probe repeats every 10 seconds for up to **3 minutes** until both pass. A container in any state other than
`running` or `created` (`restarting`, `exited`, missing, ...) fails the job at once: it crashed. A Dokploy API error
counts as "not yet". After the first success the step waits **60 seconds** and probes once more, so a container that
starts and then crashes soon after still fails the job. Every failure names the last container status and HTTP
answer seen; success writes them to the job summary.

### (NCGV) Clean up step

Always runs: logs out of the registry, deletes the Docker config folder, and removes what the run made while
keeping the base images and a capped layer cache, the same commands as the build's clean up step
([webzfs-build.md](webzfs-build.md#cedp-clean-up-step)).

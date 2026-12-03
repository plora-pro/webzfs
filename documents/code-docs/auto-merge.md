# (GKVV) .github/workflows/auto-merge.yml

Merges a pull request by itself once it is ready, so nobody has to press the merge button. Only pull requests with
the label **`automerge`** are merged; every other pull request is merged by hand as before. From the optional
auto-merge workflow in `project-guidelines/project-generic-rules/github-deployment.md`.

The merge is a normal push to `main`, so it starts `webzfs-build` (release). It does not deploy: `webzfs-deploy`
runs only by hand. After the merge it deletes the pull request's branch.

| Started by | Event |
| ---------- | ----- |
| the `automerge` label being added to a pull request into `main` | `pull_request_target` (`labeled`) |
| `version-check` or `webzfs-build` finishing successfully on a pull request | `workflow_run` (`completed`) |

Whichever of these comes last finds everything ready and merges; the earlier ones stop quietly ("Not merged: …" in
the job summary). Failed or cancelled check runs and pull requests from forks never start the job (its `if`).

- **Job:** `auto-merge`, runner `[self-hosted, dokploy]`, 5-minute timeout.
- **Permissions:** `checks: read` for the job's own `GITHUB_TOKEN`, used only by the [check results
  step](#ubsw-check-results-step). Every other GitHub call uses **`PR_MERGE_TOKEN`** from the runner (the
  DC101-Ops token: Contents and Pull requests read and write). The merge has to use a personal access token: a merge
  made with `GITHUB_TOKEN` would not start the release build. Check runs are read with `GITHUB_TOKEN` because a
  fine-grained personal access token cannot have the Checks permission, and without it GitHub answers 403
  "Resource not accessible by personal access token" on a private repository (found 2026-11-30).
- **Concurrency:** group `auto-merge`, not cancelled: runs queue, so two triggers never merge at once.
- **Which code runs:** both events run the workflow file from `main`, never the pull request's version, so a pull
  request can't change how it gets merged. Nothing from the pull request is checked out.
- **Runner setting it needs:** `PR_MERGE_TOKEN` in the runner's Dokploy Environment tab, passed through by the
  runner's compose file (`PR_MERGE_TOKEN: ${PR_MERGE_TOKEN:-}`). Like every runner variable, any job on the runner
  can read it, PR builds included (decided 2026-11-30).
- **Ruleset:** webzfs is public, so its `main` ruleset is enforced: GitHub itself also refuses a merge that skips the
  required checks or is behind `main`.
- `env`: `LABEL` (`automerge`), `REQUIRED_CHECKS` (`version-check build`), `PR_NUMBER` and `HEAD_SHA` from the event.

## (PYVH) Find pull request step

Fails if the runner has no `PR_MERGE_TOKEN`, and masks it. Takes the pull request number from the event; for a
`workflow_run` without one it asks GitHub which open pull request has `HEAD_SHA` as its head. Stops (no merge, no
failure) unless the pull request:

1. is open, targets `main` and is not a draft;
2. comes from this repository, not a fork;
3. has the `automerge` label;
4. still has `HEAD_SHA` as its newest commit (a newer commit gets its own checks, which trigger again);
5. is up to date with `main` (`compare/main...<sha>` reports `behind_by` 0), as the merge rules in
   `project-guidelines/project-generic-rules/release-deploy.md` require.

Outputs `ready`, `number` and `branch` (the pull request's head branch).

## (UBSW) Check results step

Reads the check runs of `HEAD_SHA` with the job's own `GITHUB_TOKEN` (`CHECKS_TOKEN`, permission `checks: read`) (the newest run per name, its own `auto-merge` left out) and stops unless:

- `version-check` and `build` have both run, finished and succeeded;
- no other check is still running;
- every other check ended `success`, `skipped` or `neutral`.

Outputs `ready`.

## (BTIE) Merge step

`PUT /repos/<repo>/pulls/<number>/merge` with `merge_method: merge` (a merge commit, as for every earlier pull
request) and `sha: HEAD_SHA`, so GitHub refuses if another commit arrived after the checks. Anything but HTTP 200
fails the job with GitHub's message. The branch is deleted by the next step.

## (PHTC) Delete branch step

Runs after a successful merge. Deletes the pull request's branch (`head.ref`, output `branch` of the Find pull
request step) with `DELETE /repos/<repo>/git/refs/heads/<branch>` and `PR_MERGE_TOKEN` (decided 2026-12-01):

- **204** → deleted, noted in the run summary;
- **404 or 422** → already gone (for example deleted by the repository setting "Automatically delete head
  branches"), fine;
- **anything else** → a `::warning::` asking to delete it by hand; the job still passes, because the merge itself
  succeeded.

It never deletes `main`. Only pull requests this workflow merges are covered; a pull request merged by hand keeps
its branch unless the repository setting is on.

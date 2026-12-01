# Versioning

webzfs follows the shared release versioning rule, `project-guidelines/project-generic-rules/build-deploy.md` and `project-guidelines/project-generic-rules/github-deployment.md` (at the gps-tracker root): the
version is `yyyy.mm.dd.N` in the `VERSION` file at the repository root, the developer raises it in every pull
request, and the pipelines fail when it isn't newer. This file documents webzfs's implementation.

## The VERSION file

One line, for example `2026.11.29.1`: the release date (UTC) and the build number `N`, which only ever goes up.
It is the only place the version is written. The first version is `2026.11.29.1`.

## (XYLD) build-scripts/bump-version.sh

Sets the next version in `VERSION`. Run it in a branch before opening a pull request, then commit `VERSION`.

1. `git fetch origin main --tags`: `origin` is the plora-pro fork, the repository releases are built from (the
   original project is `upstream`). The working tree and the current branch are not touched.
2. Reads `VERSION` from `origin/main`. A malformed one stops the script; a missing one counts as `N` = 0.
3. Looks at every `v*` tag whose name is a valid version and keeps the highest `N` of those and main's.
4. Writes today's UTC date and that `N + 1` to `VERSION`, and prints main's version, the newest tag when its `N` is higher, and the old
   and new contents of `VERSION`.

Running it twice on the same day gives the same result. It never commits or pushes.

## (KTHZ) .github/workflows/version-check.yml

The pull request check. It runs on every pull request into `main` (opened, new commits, reopened) on a
GitHub-hosted runner, never the self-hosted one, because pull requests from forks run untrusted code. It has no
path filters: a required check that never runs would block the pull request forever. The job id and name are both
`version-check`, the name the branch rule on `main` requires.

It checks out the pull request's merge commit with full history (`fetch-depth: 0`), so `origin/main` is available
to compare with, and without keeping the token.

### (BIAL) Check VERSION step

Applies the pull request rules of `build-deploy.md` in order and stops at the first that fails, with one `::error::` line saying
what failed and what would pass:

1. `VERSION` exists and matches `yyyy.mm.dd.N` (`N` without leading zeros), and the date is a real date (checked
   by round-tripping it through `date`).
2. The date is on or after the date in main's `VERSION` (dates compare as text, which is correct for
   zero-padded `yyyy.mm.dd`).
3. The date is not after today, in UTC.
4. `N` is greater than main's `N` (compared as integers).

If `main` has no `VERSION` yet, rules 2 and 4 are skipped. On success it adds a line to the job summary.

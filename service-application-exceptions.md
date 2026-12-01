# webzfs: exceptions to the project guidelines

Where webzfs differs from the gps-tracker project guidelines in `../../project-guidelines/` (see `project-guidelines-root.md` section 4). Each
entry overrides the named rule, for webzfs only.

## build-deploy.md: local-run.sh

- **Overrides:** [build-deploy.md, local-run.sh](../../project-guidelines/project-generic-rules/build-deploy.md#local-runsh): the mode without an argument,
  and the container's name.
- **Instead:**
  - **No direct mode.** `build-scripts/local-run.sh` without an argument does not run the app: it exits non-zero
    with a message to use `local-run.sh container`. So `local-run.pid` and `local-run.log` are not used.
  - **Throw-away test container.** `local-run.sh container` names the container `webzfs-test-<4 random letters>`
    (for example `webzfs-test-qxrt`), so it is plainly a disposable test container. It also gives it the label
    `local-run=webzfs`, and finds and removes the previous test container by that label instead of by name.
- **Why:** webzfs drives `zfs`, `zpool` and other root tools through sudo rules that only `install_linux.sh`
  sets up; a direct run on a development host would start but not work. The container runs them as root.
- **Decided:** 2026-11-29.

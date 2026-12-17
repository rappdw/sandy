---
# step-loop settings for this repository. This is the operator's file: no step,
# and no agent of the loop, edits it. /step-loop:step stops if it changes during a run.
step_loop: 1
gate: "bash test/run-tests.sh --host-only"
focused_test: "bash test/run-tests.sh --only host --sections '<sections>'"
integration_branch: build
protected_branch: main
ci: required
issues: true
commit_title: "step <NN>: <Title> (#<issue>)"
pr_title: "step <NN>: <Title> (#<issue>)"
issue_trailer: "Fixes #<issue>"  # PLAN.md's "Which step closes which issue" table decides Fixes or Part of
read_only_paths:
  - .github/
  - .gitmodules
rules_file: CLAUDE.md
docs_that_move:
  - SPECIFICATION.md (and its appendices)
  - SPEC_INTROSPECTION.md
  - docs/guide/ (for what a user sees; a new key or flag needs a row in docs/guide/configuration.md)
regenerate:
  - test/regen-config-docs.sh
  - test/regen-template.sh
  - test/regen-doctor.sh
operator_decisions:
  - CLAUDE.md "Security invariants"
  - CLAUDE.md "Compatibility and versioning"
  - decisions/
process_limit: 512
suite_end_markers:
  - SUITE PASSED
  - SUITE FAILED
  - SUITE COMPLETE WITH SKIPS
models:
  planner: opus
  implementer: sonnet
  verifier: opus
fingerprint_ignored_paths: []
unattended_log: .step-decisions/
---

# Step loop: settings for this repository

These settings are read by the `step-loop` plugin's `/step-loop:step` skill and its
planner, implementer and verifier. They can add rules to the loop, never loosen it.

## Sandbox rules

This machine is a sandy sandbox.

- Never run `tmux`, `docker`, or `sandy --start`, `--stop` or `--attach`: they share
  the live session's tmux server and kill it. A test that needs them uses the
  suite's stubs.
- One test suite at a time, and no `xargs -P` fan-out: the sandbox has a process
  limit (512 is the figure to plan for, though a given launch may set a different
  one). Do not pass the suite a larger `--jobs` than `auto` chooses.
- Leave no process running when you return. Wait for a background job by its pid
  (`wait`, or a poll on `kill -0 <pid>`), never with `until ! pgrep -f X`, which
  matches its own shell and never ends: such loops once pinned a worker for 35 hours.
- `.git/config`, `packed-refs`, `hooks/`, `info/`, `.gitmodules` and
  `.github/workflows/` are read-only here. Push with `git push origin <b>:<b>`
  (`-u` fails on `.git/config`). Do not create git worktrees.
- `/tmp`, and the session scratch directory on it, is a 1 GB tmpfs shared by every
  worker. Check free space (`df -h /tmp`) before copying the tree, and delete only
  your own files.
- If checking out `build` fails on a read-only file, stop and give the operator this
  host command: `git checkout HEAD -- .gitmodules .github/workflows`.

## Platform caveats

- macOS (bash 5 with BSD userland, APFS, `chflags`): this machine and CI are Linux.
  Host-side shell must still be right for macOS (the portability table in
  `CLAUDE.md`), and whatever could behave differently there is listed as unverified.
- A real Docker daemon, a real tmux session, and a real agent login are not
  available here.
- The operator promotes `build` to `main` after their own macOS run of the host
  suite at the head of `build`. Each step's report carries its unverified items for
  that run.

## Notes

- `docs/DESIGN-NOTES.md` holds the reasons behind the rules in `CLAUDE.md`; read the
  relevant part before planning a change to one of them.
- `PLAN.md`'s "Loop settings" table predates this file; this file holds those
  values now.

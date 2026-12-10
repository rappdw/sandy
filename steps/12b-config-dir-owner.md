# Step 12b: `~/.config` is owned by the agent user (follow-up to #611)

Found by the operator's host run of `test/acceptance-antigravity.sh` (2026-12-10,
build 5c92330, macOS Docker Desktop): **K2b FAIL** — `~/.config` is not writable in an
antigravity session. Commit with `Part of #611` (build has not been promoted; #611
closes on promotion via step 12's `Fixes #611`).

## Cause

`/home/sandy` is a tmpfs the root section of `entrypoint.sh` sets up
(`generate_entrypoint`, sandy ~15225). Docker creates the missing parents of a bind
mount's target as root. Every agent mount under `~/.config` therefore leaves
`/home/sandy/.config` (and, for the ADC file mount, `/home/sandy/.config/gcloud`)
owned by root, mode 0755:

- sandy ~28027 `PROFILE_TMPDIR:/home/sandy/.config/anthropic` (claude, ANTHROPIC_PROFILE)
- ~28050 / ~28094 ADC file `:/home/sandy/.config/gcloud/application_default_credentials.json:ro` (gemini / antigravity)
- ~28077 `opencode/config:/home/sandy/.config/opencode`
- ~28090 `antigravity/config:/home/sandy/.config/antigravity`

Any tool that writes `~/.config/<own dir>` (gh, uv, git's XDG config, …) then fails in
those sessions. A plain Claude session has no such mount, so `~/.config` is created by
the user and is writable: that is the behaviour to match.

## Change

In the entrypoint's root section, next to the existing per-directory chowns (the
`.local` block, sandy ~15337-15345), make the mount-created parents belong to
`$RUN_UID:$RUN_GID`:

- `/home/sandy/.config`, and `/home/sandy/.config/gcloud` when it exists.
- Non-recursive (never `-R`: the children are bind mounts from the host sandbox, and a
  recursive chown would write through to host files — same reason as the `.local`
  comment).
- Only when the path is a directory and **not a symlink** (`[ -d p ] && [ ! -L p ]`),
  and use `chown -h` style no-follow semantics; nothing agent-controlled exists on the
  fresh tmpfs at that point, but keep the guard (security invariant: never write
  through a link).
- Create `/home/sandy/.config` if absent? No — leave absence alone (tools create it).
  Only fix ownership of what Docker created.
- `|| true` like its neighbours, so a read-only/odd mount never aborts the entrypoint.

Keep it in the entrypoint heredoc only (container-side); regenerate nothing else unless
a `--check` script says so (`regen-template.sh` covers user-setup, not the entrypoint —
confirm).

## Docs

- SPECIFICATION.md: where the entrypoint's root-section ownership fixes are described
  (Appendix A / E, the generated `entrypoint.sh`), add one sentence: the parents Docker
  creates for mounts under `~/.config` are chowned to the agent user, non-recursively.
- docs/guide/agents.md "Running Antigravity CLI" known-limits item, if it mentions
  `~/.config`, update it. No other guide change expected.

## Tests

New host-suite section **§284** (next free number; must run on its own, survive
`set -euo pipefail` + ERR trap, BSD-portable):

1. Extract the generated entrypoint (via the real `generate_entrypoint` output, as other
   entrypoint sections do — find the existing pattern, e.g. sections that grep/run the
   generated `entrypoint.sh`) and run the ownership block against a scratch root with
   fake `chown` recording calls, for: `.config` present; `.config` + `.config/gcloud`
   present; `.config` absent; `.config` a symlink (must not be chowned/followed). Assert
   the recorded calls are exactly the expected ones, non-recursive.
2. Assert the block runs in the root section (before the privilege drop), by order in
   the generated file.
3. Mutation-test on a scratch copy of `sandy`: drop the chown → (1) red; add `-R` → red;
   drop the link guard → the symlink case red; move it after the privilege drop → (2) red.

No existing-test edit is approved. If one is needed, stop and report.

## Not verifiable here

Real Docker ownership: the operator's next `test/acceptance-antigravity.sh` run (K2b).

## Implementer notes

- The plan's single guard `[ -d p ] && [ ! -L p ]` per path was not enough: with
  `~/.config` a symlink to a directory holding `gcloud`, the `gcloud` path tests as a
  real directory and would have been chowned through the link (caught by §284(4)). The
  block now tests `~/.config` first and looks at `gcloud` only below a real `~/.config`.
- No existing section runs `generate_entrypoint`, so §284 extracts the function with awk
  and runs it into a scratch `SANDY_HOME`, then runs the marked block
  (`# BEGIN/END config-dir-owner`) against a scratch root with a recording `chown`.
- Order check (§284(6)) is: home chown line, then the block, then `exec gosu`.
- docs/guide/agents.md needed no change (its known-limits item does not mention `~/.config`).
  SPECIFICATION.md gained entry 6a in "Entrypoint Flow (Root Phase)".
- Mutations (scratch copies): drop chown -> (1)(2)(5) red; `-R` -> (1)(2)(5) red; drop link
  guard -> (4) red; block moved after the exec -> (6) red (and (0)-(2),(5)).

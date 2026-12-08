# Step 02: Files sandy generates get explicit modes, whatever the caller's umask (#512, #528)

This plan changes no operator decision, adds no dependency, and drops no
criterion. It adds three small behaviours that the brief allows but does not
spell out. Each is listed under Deviations:

1. A warning when the per-launch marker copy cannot be made and the launch
   falls back to the host-side copy. Today that fallback is silent; the
   "Fail loudly" invariant calls for the warning.
2. `chmod 0644` on `$SANDY_HOME/passwd` and `$SANDY_HOME/group`. This is a
   one-line fix the Research section found.
3. `chmod 0755` on the per-launch `claude-policy/` directory. Also a one-line
   fix from the Research section. It matches what `codex-policy/` already does.

Commit trailer: `Fixes #512` and `Part of #528` (PLAN.md, "Which step closes which issue").

## 1. Outcome

A launch gives the same modes under umask 000, 002, 022, 027 and 077:

- **Session marker (#512).** Both copies are exactly `0644`: the host-side
  `$SANDBOX_DIR/sandy-session.json` and the per-launch
  `$SANDBOX_DIR/launch/<id>/sandy-session.json` that is mounted `:ro` at
  `/etc/sandy-session.json`.
  - The composed temp file is `chmod 0644` before it is renamed into place. If
    that chmod fails, the launch is refused before anything is mounted or run.
    The refusal is an `error` that names the file and gives chmod's own reason,
    plus the `.fatal` marker, so a `--start` client exits 6.
  - The per-launch copy is `chmod 0644` after the `cp`. If the `cp` or that
    chmod fails, the launch mounts the host-side copy instead, which is already
    `0644`, and prints a warning.
  - The mount stays `:ro`.
- **Image build (#528).** Every generated agent Dockerfile ends its COPY block
  with:

  ```
  RUN chmod 0755 /usr/local/bin/entrypoint.sh /usr/local/bin/user-setup.sh && chmod 0644 /etc/tmux.conf
  ```

  This replaces `RUN chmod +x …`. The seven files are `Dockerfile`,
  `Dockerfile.gemini`, `.codex`, `.grok`, `.mirror`, `.opencode` and `.full`.
  The Dockerfile text changes, so `BUILD_HASH` changes and every host rebuilds
  each agent image once on its next launch. The skills and project layers above
  it rebuild too, through their parent image id. Nothing suppresses this.
- **Same class, one line each.** `$SANDY_HOME/passwd` and `$SANDY_HOME/group`
  are `0644` on every launch that mounts them, including when the file already
  existed. The per-launch `claude-policy/` directory is `0755`.
- **Documentation.**
  - SPEC Appendix A (intro, A.2 and A.2b), C.9, E.15 and E.16a state the modes.
  - `docs/guide/troubleshooting.md` gains an entry for the new refusal and the
    old `user-setup.sh: Permission denied` crash-loop.
- **Tests.** New host section **§271** proves all of this against the stubbed
  launcher and the real generated Dockerfile text.

## 2. Findings

What I checked, and how. The tree is the step branch at afef4cc.

1. **#512 reproduces.** I extracted `_fx_a6` (run-tests.sh lines 459–653) into
   a scratch harness and ran the real `sandy` through `_a6_launch` under
   `umask 002` and `umask 077`:

   | umask | `$SANDBOX_DIR/sandy-session.json` | `launch/<id>/sandy-session.json` |
   |---|---|---|
   | 002 | `-rw-rw-r--` | `-rw-rw-r--` |
   | 077 | `-rw-------` | `-rw-------` |

   The `launch/<id>/` directory **survives the launch**. It is deleted at the
   *next* launch's start (sandy, `rm -rf "$SANDBOX_DIR/launch" …`, about line
   22666), so a test can `ls -l` both copies after `_a6_launch` returns. The
   agent argv recorded by the stub carries
   `<sb>/launch/<id>/sandy-session.json:/etc/sandy-session.json:ro`.
2. **The marker code** is in sandy at about lines 27531 (temp name), 27894–27905
   (the `printf … > "$_sandy_session_file"`), 27909–27913 (rename), and
   27918–27922 (per-launch copy and mount). Constraints from existing tests:
   - **Extracted spans.** §123, §127, §134, §164, §172, §173 and §176 extract
     from `^printf .{.n  "schema": 1,` up to `> "$_sandy_session_file"`. §177,
     §196 and §204 extract from `^_sandy_effort_json="null"` up to the line
     `_sandy_session_final="${_sandy_session_file%.sandy-tmp.*}"`, and several
     of them set `_sandy_session_file=/dev/stdout` or a plain path.
     **Put the new chmod after the `_sandy_session_final=` line** (inside the
     rename step), never between the printf and that line. That keeps every
     extracted span byte-identical, and a `chmod` of `/dev/stdout` never runs.
   - **§190(8)** greps two exact lines:
     `_sandy_session_mount="$(_sandy_launch_dir)/sandy-session.json"` and
     `RUN_FLAGS+=(-v "$_sandy_session_mount":/etc/sandy-session.json:ro)`.
     **§190(14)** finds the first line starting `_sandy_session_mount=`. Keep
     both lines verbatim, and keep the assignment the first such line.
3. **The `.fatal` contract.** A hard exit on the launch path must call
   `_sandy_daemon_fatal` (sandy about line 566) right before `exit 1`.
   Otherwise a `--start` client polls for 600 s. Its readiness loop turns the
   marker into exit 6 (about line 17876). Precedent for testing it on a plain
   stubbed launch: pass `SANDY_DAEMON_LOG=<path>` and look for
   `<path>.fatal` (§185, §252).
4. **Failure injection works through PATH.** `chmod` is not a bash builtin. A
   `/bin/sh` stub placed ahead on `PATH` (passed as
   `PATH="$stub:$_A6_DIR/bin:$PATH"` in `_a6_launch`'s env list, which
   overrides the harness's own `PATH`) works:
   - it fails only for an argument matching `*/sandy-session.json.sandy-tmp.*`
     (the host-side temp) or `*/launch/*/sandy-session.json` (the per-launch
     copy), selected by an env var;
   - it `exec`s the real chmod for everything else.

   I ran it. The current code does not chmod the marker, so it launched
   normally (rc 0). That is the expected baseline before the change.
5. **The passwd/group branch runs only when the host uid or gid is not 1001.**
   This sandbox's uid is 1001, and so is the GitHub runner's, so CI never takes
   that branch. A `/bin/sh` `id` stub (`-u` prints 501, `-g` prints 20,
   anything else `exec`s the real `id`) makes the stubbed launch take it. I
   ran it under umask 077:
   - `$SANDY_HOME/passwd` and `group` were created at `-rw-------`. They are
     empty, because the docker stub's `cat /etc/passwd` prints nothing; the mode
     test does not care.
   - Both were mounted `:ro` at `/etc/passwd` and `/etc/group`.

   The files are rewritten only when the `sandy:x:<uid>:<gid>:` line is
   missing. A file that already exists keeps whatever mode it was created with,
   so the chmod must run on every launch, not only after a write.
6. **The image side, from the docs and the issue.** The Dockerfile reference
   (docs.docker.com/reference/dockerfile, COPY, fetched today) says: "File
   permissions are preserved." `COPY --chmod` is a Dockerfile-frontend feature
   (minimum version 1.2). The brief excludes it.
   - All seven generators (sandy lines 14076–14376) end with the same
     `COPY tmux.conf` / `COPY entrypoint.sh` / `COPY user-setup.sh` /
     `RUN chmod +x /usr/local/bin/entrypoint.sh /usr/local/bin/user-setup.sh`
     block.
   - Under umask 077 the build-context files are `0600` (seen in finding 1's
     `$SANDY_HOME` listing). So the image gets root-owned `0711` scripts and a
     `0600` `/etc/tmux.conf`, which matches the issue's observed crash-loop.
   - The new line uses absolute modes in a plain `RUN`. That works on every
     builder, and it does not depend on the context modes at all, so a host
     whose existing context files are already `0600` is fixed too.
   - Note: `Dockerfile.base` already uses Dockerfile heredocs
     (`RUN cat > … <<'SS_HELPER'`), which the classic builder cannot parse. So
     "classic builder" is not a real constraint today. The `RUN chmod` form is
     still the one briefed, and it is the safe one.
   - The `RUN cat >` helpers in `Dockerfile.base` run inside the build
     container, whose umask is 022 whatever the host's. They are not affected.
7. **The rebuild.** `BUILD_HASH` is the sha256 of the Dockerfile, plus
   `entrypoint.sh`, `user-setup.sh`, `tmux.conf` and the parent image id
   (sandy about line 21807). The text change therefore moves every agent
   image's hash once.
   - The skills layer hashes its parent image id (about line 22456), and so
     does the project layer (`PROJECT_PARENT_ID`), so they follow.
   - A host that cannot reach build resources defers the rebuild (#218) and
     keeps running the old image until it can rebuild. That is existing
     behaviour.
   - The step must not write `.build_hash*` files or change the hash formula.
8. **The map from agent to Dockerfile** is the `DOCKERFILE_PATH=` block at
   about lines 19920–19943. It names exactly `Dockerfile`, `Dockerfile.gemini`,
   `.codex`, `.opencode`, `.grok`, `.mirror` and `.full`. §271 derives this
   list from that block, so step 06's Antigravity Dockerfile is covered
   automatically, or fails loudly.
9. **Research: host-written files that reach a container or the proxy with a
   mode the umask chose.** I went through every `-v` that sandy adds (`grep -n
   'RUN_FLAGS+=(-v '`, 63 lines, plus the proxy's run).
   - Who reads them matters. In the agent container, root has `DAC_OVERRIDE`
     (`--cap-add DAC_OVERRIDE`, about line 26320). The agent runs as the host
     uid, which owns the file on a Linux host. So owner-only modes are readable
     there. The proxy is root with `--cap-drop ALL` and reads through the
     "other" bits only.
   - My classification rule: **everything sandy mounts at an `/etc` path should
     be world-readable and never group- or world-writable, like the rest of
     `/etc`.** Things read only by the agent (who owns them) are left alone.

   | File (host → container) | Writer | Mode today | This step |
   |---|---|---|---|
   | `launch/<id>/sandy-proxy.json` → proxy `/etc/sandy-proxy.json` | `start_proxy_sidecar` | `chmod 0644` (#461, §207) | none |
   | `sandy-session.json` (both copies) → `/etc/sandy-session.json` | marker block | umask | **fix (#512)** |
   | `launch/<id>/gemini-system-settings.json` → `/etc/sandy-gemini/effort.json` | gemini effort block | `chmod 644` | none |
   | `launch/<id>/claude-policy/managed-settings.json` → `/etc/claude-code/` | claude policy block | file `chmod 0644`; **directory is umask** (`0700` under 077) | **fix: `chmod 0755` the directory** (one line, matches `codex-policy`) |
   | `launch/<id>/codex-policy/` → `/etc/codex` | codex policy block | directory 0755, file 0644 | none |
   | `$SANDY_HOME/passwd`, `group` → `/etc/passwd`, `/etc/group` | UID remap block (about line 28080) | umask; the existing file is never re-moded | **fix: `chmod 0644` every launch** (one line) |
   | `launch/<id>/worktree-dotgit`, `worktree-gitdir` | #582 block | `chmod 0644` | none |
   | `launch/<id>/agent-args/*.md` → `/opt/sandy/agent-args` | `_sandy_aa_compose` | umask | out of scope: read by the agent as owner, mounted `:ro` |
   | `launch/<id>/sessions/` → `/opt/sandy/sessions` | named sessions | umask | out of scope: same reason |
   | `$SANDY_HOME/.empty-ro-file`, `.empty-ro-dir` → protected-path stand-ins | top of sandy and `generate_build_files` | umask | out of scope: empty, `:ro`, read by the owner; loose bits under 002 matter only to host users who can already write all of `$SANDY_HOME` |
   | Build context `entrypoint.sh`, `user-setup.sh`, `tmux.conf` → image | `generate_*` with `cat >` | umask | **fixed in the image by absolute `RUN chmod` (#528)** |
   | Project `.sandy/` staged context (`_sandy_stage_project_context`) | `cp -p` per file, `mkdir -p` per directory | files keep their source mode; **subdirectories get the umask** (`0700` under 077) | out of scope: not one line (needs each source directory's mode; `chmod --reference` is GNU-only) |
   | Credentials, `.secrets` env file, staged agent-home files | various | `chmod 600` on purpose, or rw sandbox dirs | none (owner-only is intended) |

   Not checked from here: what ownership a file shows inside the container on
   macOS Docker Desktop (virtiofs), and under rootless Docker or userns-remap.
   In either case an owner-only file may not be readable by the agent. Neither
   is supported or documented by sandy today. Carried as unverified; see
   Out of scope.
10. **Section number.** The last section on this branch is §270 (step 01). D7
    reserves §269 for another branch. The new section is **§271**, placed after
    §270, before `# BEGIN SUMMARY`.
11. **Not checkable here:** a real `docker build` under umask 077, a real
    container reading `/etc/sandy-session.json` (mode, and that writes or
    chmod through the `:ro` bind fail), a real `--start` client's exit 6 on
    this refusal (proved here only through the `.fatal` file it reads), and
    anything on macOS. These are for the operator's runs.

Dead ends to avoid:

- Do not set `umask` inside sandy, globally or around the writer. The issue
  rules that out, and the refusal criterion needs a chmod that can fail.
- Do not use `COPY --chmod` (brief).
- Do not use `install -m`. It is not on the brief's list, and it changes how
  the copy is created.
- Do not add the chmod between the `printf` and the `_sandy_session_final=`
  line (finding 2).
- Do not chmod with `2>/dev/null || true` on the host-side marker. A failure
  there is a refusal.

## 3. Files

| File | Change |
|---|---|
| `sandy` | (a) The marker rename step: chmod 0644 the composed temp, refuse on failure. (b) The per-launch copy: `cp` then `chmod 0644`; on failure, fall back with a warning. (c) Seven Dockerfile generators: replace the `RUN chmod +x` line, optionally with a one-line `#` comment above it citing #528. (d) The UID remap block: one `chmod 0644` line for passwd/group. (e) The claude policy block: `chmod 0755 "$_sandy_policy_dir"` after its `mkdir -p`. (f) The comments above the marker block mention #512. |
| `SPECIFICATION.md` | Appendix A intro: a "Modes" sentence. A.2 and A.2b code blocks: the new `RUN chmod` line. C.9: a "Mode" paragraph (both copies `0644`, the refusal and its message, the fallback and its warning, still `:ro`). E.15: passwd/group are `0644`. E.16a snippet: the two chmods and the refusal. C.2's "Registration" bullet (about line 2427): `claude-policy/` directory `0755`, file `0644`. |
| `docs/guide/troubleshooting.md` | New entry `## "Could not set mode 0644 on the session marker"` (symptom, cause, fix: check the filesystem holding `~/.sandy` supports chmod and the user owns the sandbox dir). New entry `## user-setup.sh: Permission denied (daemon crash-loops, exit 7)`: images built by an older sandy under a restrictive umask; the first launch after upgrading rebuilds the image once, or run `sandy --rebuild` now. |
| `test/run-tests.sh` | New section §271 (section 6). No existing section is edited. |

No generated file changes. `generate_user_setup()` and `_sandy_doctor_host()`
are untouched, and no key or flag is added, so `test/regen-template.sh`,
`regen-doctor.sh` and `regen-config-docs.sh` need no run. The gate still runs
their `--check`s.

Do not touch: `RELEASE_NOTES.md` (a frozen archive), `CLAUDE.md` (no rule
changes), `SPEC_INTROSPECTION.md` (no schema change), and README.

## 4. Interfaces

**Marker rename step** (illustrative; it replaces sandy lines 27909–27913 and
keeps the `_sandy_session_final=` line first and verbatim):

```bash
_sandy_session_final="${_sandy_session_file%.sandy-tmp.*}"
# #512: an explicit mode, whatever the caller's umask, set before the rename so
# the published marker is never group- or world-writable, not even briefly.
if ! _sandy_session_chmod_err="$(chmod 0644 "$_sandy_session_file" 2>&1)"; then
    error "Could not set mode 0644 on the session marker $_sandy_session_file: ${_sandy_session_chmod_err:-chmod failed}"
    error "It is mounted at /etc/sandy-session.json, and tools that check it refuse a marker that is group- or world-writable, so sandy will not start with it. Nothing was started."
    [ "$_sandy_session_final" = "$_sandy_session_file" ] || rm -f "$_sandy_session_file"
    _sandy_daemon_fatal
    exit 1
fi
if [ "$_sandy_session_final" != "$_sandy_session_file" ]; then
    mv -f "$_sandy_session_file" "$_sandy_session_final"
    _sandy_session_file="$_sandy_session_final"
fi
```

**Per-launch copy** (the first and last lines are verbatim from today):

```bash
_sandy_session_mount="$(_sandy_launch_dir)/sandy-session.json"
if ! { mkdir -p "$(_sandy_launch_dir)" && cp "$_sandy_session_file" "$_sandy_session_mount" \
        && chmod 0644 "$_sandy_session_mount"; } 2>/dev/null; then
    rm -f "$_sandy_session_mount" 2>/dev/null || true
    warn "Could not prepare this launch's own copy of the session marker; mounting $_sandy_session_file (mode 0644) at /etc/sandy-session.json instead."
    _sandy_session_mount="$_sandy_session_file"
fi
RUN_FLAGS+=(-v "$_sandy_session_mount":/etc/sandy-session.json:ro)
```

**Messages** (the tests match the fixed substrings with `grep -F`):

| Case | Stream | Text after `[sandy] ` |
|---|---|---|
| host chmod fails | stderr (`error`), two lines | `Could not set mode 0644 on the session marker <path>: <chmod's stderr>` and `It is mounted at /etc/sandy-session.json, … Nothing was started.` |
| copy or chmod of the per-launch copy fails | stdout (`warn`) | `Could not prepare this launch's own copy of the session marker; mounting <host path> (mode 0644) at /etc/sandy-session.json instead.` |
| passwd/group chmod fails | stdout (`warn`) | `Could not set mode 0644 on <SANDY_HOME>/passwd and group; tools in the container may not resolve the sandy user.` |

**Exit codes.**

| Case | Exit |
|---|---|
| host-side marker chmod fails | 1, plus `${SANDY_DAEMON_LOG}.fatal` when that is set, so `--start` exits 6. No `docker run` of the agent. |
| per-launch copy fails | unchanged (the launch proceeds) |
| passwd/group chmod fails | unchanged (warn, proceed) |

**Dockerfile line** (all seven generators, same text, after the three COPY
lines):

```
RUN chmod 0755 /usr/local/bin/entrypoint.sh /usr/local/bin/user-setup.sh && chmod 0644 /etc/tmux.conf
```

**UID remap** (after the `fi` that closes the generate-if-missing block,
before the two `RUN_FLAGS+=(-v …passwd/group…)` lines):

```bash
chmod 0644 "$SANDY_PASSWD" "$SANDY_GROUP" 2>/dev/null \
    || warn "Could not set mode 0644 on $SANDY_PASSWD and group; tools in the container may not resolve the sandy user."
```

**Claude policy:** `chmod 0755 "$_sandy_policy_dir"` right after
`mkdir -p "$_sandy_policy_dir"`. It is unguarded, under `set -e`, like the
codex one.

## 5. Behaviour and edge cases

- **Order.** Compose the temp, then chmod it, then rename. The published path
  never exists at a loose mode. The temp sits at the sandbox top level, which
  no container mounts, so its brief umask-derived mode before the chmod
  exposes nothing.
- **What a refusal leaves behind.** The previous launch's host-side marker, if
  any, is left exactly as it was: the rename never happened. The temp is
  removed. No `launch/<id>/sandy-session.json` is made.
- **Why `cp` needs its own chmod.** `cp` creates the copy with the source mode
  masked by the umask. Under 077 that gives `0600` even from a `0644` source.
  Under 002 it gives `0644` only because the source is already `0644`. So each
  chmod is caught by its own mutation (section 7).
- **The per-launch destination never exists beforehand.** `launch/` is deleted
  at launch start and the id is fresh. The issue's "existing group-writable
  per-launch destination" therefore cannot occur. The chmod would correct it
  anyway. What can exist is a loose *host-side* marker from an older sandy;
  the rename replaces it, and §271(3) covers that.
- **The fallback** mounts the host-side copy, the pre-#400 behaviour, and a
  path a container has seen. It is kept because the issue keeps it, and it now
  warns. It never mounts a per-launch copy whose chmod failed: the variable is
  switched and the half-made copy is removed.
- **`set -e`.** The chmod runs in an `if !` condition, so its failure does not
  trip `set -e`. The command substitution captures its stderr for the message.
  The message goes through `error`, which prints with `%s`, so chmod's text
  cannot inject escapes (§254).
- **Daemon.** The marker is written by the supervisor under `--start`. The
  refusal calls `_sandy_daemon_fatal` before `exit 1`, as every hard exit on
  that path must. The supervisor's EXIT trap cleans up as for any other
  refusal.
- **passwd/group.** chmod them on **every** launch that mounts them, not only
  after a write: a `0600` or `0664` file from an older run must be corrected.
  A chmod changes metadata only. It is not the content replacement the #400
  invariant is about. (The existing `>` rewrite on a uid change is a separate,
  pre-existing matter. Leave it.)
- **No suppression of the rebuild.** Do not try to keep old image hashes
  valid. The rebuild is what repairs an image built under a tight umask.
- **Portability.** `chmod 0644` and `0755` with octal modes behave the same on
  GNU and BSD. No new GNU-only tool. Test-side mode reads use
  `ls -l … | cut -c1-10`, as §207 does. macOS `ls` may put `@` or `+` in
  column 11, which the cut drops. Stubs are `#!/bin/sh` with no bashisms.

## 6. Tests

New section **§271**, after §270:

```
section "§271: files sandy generates get explicit modes whatever the umask: both session-marker copies are 0644 (a failed chmod refuses the launch; a failed per-launch copy falls back to the 0644 host copy, loudly), every agent Dockerfile sets 0755 scripts and a 0644 tmux.conf, and /etc/passwd, /etc/group and /etc/claude-code are world-readable (#512, #528)"
```

**Setup.**

- Call `_fx_a6` at the top. Make a section-local stub directory with
  `"$(cd "$(mktemp -d)" && pwd -P)"`. It holds:
  - `chmod`: `/bin/sh`. Takes the last argument. Fails with
    `chmod: changing permissions of '<arg>': Operation not permitted` and exit 1
    when `S271_CHMOD_FAIL=host` and the argument matches
    `*/sandy-session.json.sandy-tmp.*`, or when `S271_CHMOD_FAIL=mount` and it
    matches `*/launch/*/sandy-session.json`. Otherwise it `exec`s the real chmod,
    whose path is resolved with `command -v chmod` when the stub is written.
  - `id`: `/bin/sh`. `-u` prints 501, `-g` prints 20, anything else `exec`s the
    real `id`.
- `_s271_launch() { local m="$1"; shift; umask "$m"; _a6_launch "$@"; }`. Start
  each case with `_a6_bg CASE _s271_launch MASK CASE [VAR=…]`, so the umask
  stays in the background subshell. `_a6_join CASE` before its checks. End the
  section with `_a6_done`.
- Mode reader: `_s271_mode() { ls -ld "$1" 2>/dev/null | cut -c1-10; }`.
- The per-launch copy is found from the recorded agent argv: the `-v` value
  ending `:/etc/sandy-session.json:ro`, with that suffix removed. Use `awk` with
  `index`/`substr` on one line, never a neighbour-anchored regex.

**Cases and checks.**

| Check | Case (umask, env) | Asserts |
|---|---|---|
| §271(0) | all launch cases | Each launched case recorded an agent `docker run`, except `fh` (the refusal), and its `out` exists. This proves the probes ran. |
| §271(1) | `u002` (002) | rc 0. Host copy `$sb/sandy-session.json` is `-rw-r--r--`. The mount source is under `$sb/launch/`, is `-rw-r--r--`, and `cmp`-equal to the host copy. The argv value ends `:/etc/sandy-session.json:ro`. |
| §271(2) | `u077` (077) | Same as (1). |
| §271(3) | `seed` (000). Before the launch, `mkdir -p "$(_a6_sandbox seed)"` and write `{}` to its `sandy-session.json`, `chmod 0666`. | rc 0. The host copy is now `-rw-r--r--` and holds `"session_nonce"`. The per-launch copy is `-rw-r--r--`. |
| §271(4) | `fh` (002), `PATH=<stubs>:…`, `S271_CHMOD_FAIL=host`, `SANDY_DAEMON_LOG=$_A6_DIR/fh/d.log` | rc 1. No agent run (`_a6_agent_args fh` empty). `out` contains `Could not set mode 0644 on the session marker`, `Operation not permitted` and `Nothing was started.`. `$_A6_DIR/fh/d.log.fatal` exists. No `sandy-session.json.sandy-tmp.*` is left in the sandbox. No `$sb/sandy-session.json` (fresh case). No `$sb/launch/*/sandy-session.json`. |
| §271(5) | `fm` (002), `PATH=<stubs>:…`, `S271_CHMOD_FAIL=mount` | rc 0. Agent run present. The mount source **is** `$sb/sandy-session.json`, at `-rw-r--r--`. `out` contains `Could not prepare this launch's own copy of the session marker`. No `$sb/launch/*/sandy-session.json` remains. |
| §271(6a) | none (text) | The `DOCKERFILE_PATH="$SANDY_HOME/<name>"` names in sandy's map block (`grep -o` then `sort -u`) number at least 7 and include `Dockerfile.full`. Each one is produced by an extracted generator (next row). |
| §271(6b) | Generator run | All `generate_dockerfile*` functions are extracted with `awk '/^generate_dockerfile[a-z_]*[(][)] [{]$/,/^}$/'` and `eval`ed in `env -i … bash`. `umask 077`, `SANDY_HOME=<scratch>`, `BASE_IMAGE_NAME=sandy-base`. Every function except `generate_dockerfile_base` and `generate_dockerfile_proxy` is called. Asserts that each mapped `<name>.new` exists and contains the three exact COPY lines. |
| §271(6c) | Per mapped Dockerfile | **Execute the generated text** on a scratch root `R`. Under umask 077, create `R/usr/local/bin/{entrypoint.sh,user-setup.sh}` and `R/etc/tmux.conf` (assert each is `-rw-------`: the context modes `cat >` gives under 077, which is the precondition). Join `\`-continued lines. Take every `RUN` after the `COPY user-setup.sh` line whose text names `entrypoint.sh`, `user-setup.sh` or `tmux.conf`; require at least one. Strip `RUN `. Rewrite `/usr/local/bin/` to `$R/usr/local/bin/` and `/etc/tmux.conf` to `$R/etc/tmux.conf`. Run it with `sh -ec`. Then both scripts must be exactly `-rwxr-xr-x` and `tmux.conf` exactly `-rw-r--r--`. One check per Dockerfile name, so a failure names it. |
| §271(7) | `pw` (077), `PATH=<stubs>:…` (id stub) | rc 0. `$_A6_DIR/pw/sh/passwd` and `group` are `-rw-r--r--`. Both are mounted (argv values `<sh>/passwd:/etc/passwd:ro` and `<sh>/group:/etc/group:ro`). |
| §271(7b) | `pwold` (077), id stub. Before the launch: `$_A6_DIR/pwold/sh/passwd` holds `sandy:x:501:20::/home/sandy:/bin/bash` and `group` holds `sandy:x:20:`, both `chmod 0600`, so the regenerate branch is skipped. | rc 0. Both are now `-rw-r--r--`, and the passwd content is unchanged (the file was not rewritten). |
| §271(8) | `u077` | The `/etc/claude-code` mount source (argv value ending `:/etc/claude-code:ro`) is `drwxr-xr-x`, and its `managed-settings.json` is `-rw-r--r--`. |

**Criteria mapped to checks.**

| Brief criterion | Checks | Fake or real |
|---|---|---|
| Under umask 002 and 077 a stubbed launch leaves both marker copies at exactly 0644 | §271(0), (1), (2); also (3) for a pre-existing loose host copy | The real launcher and marker code; docker is a stub |
| If the mode cannot be set on the host-side marker, the launch is refused with a message that says why | §271(4) | Real launcher; the chmod failure is faked by a PATH stub |
| (issue) A failed per-launch copy falls back only to the protected host copy | §271(5) | Real launcher; chmod failure faked |
| Every agent Dockerfile, combo included, sets absolute modes making `user-setup.sh` readable and executable by a non-root user and `tmux.conf` readable, on the generated text under umask 077 | §271(6a), (6b), (6c) | The real generators and the real RUN commands, executed on scratch files. Docker's COPY keeping the mode is taken from the Dockerfile reference and the issue's observed run, not exercised. |
| The text change moves the build hash and each host rebuilds once; the step does not suppress it | Stated in sections 1 and 2 (finding 7). The verifier checks that the diff touches no `.build_hash*` writer and not the `BUILD_HASH=` line (sandy about line 21807). | By inspection |
| Unverified: a real image built under umask 077 starting a real container | Listed in section 7 for the operator | Not run here |
| (added) Research fixes: passwd/group, claude-policy directory | §271(7), (7b), (8) | Real launcher; uid faked by an `id` stub |

The section must survive `set -euo pipefail` and the ERR trap:

- every `ls`, `grep` and `cmp` inside `check`'s `bash -c`;
- no `grep | head`;
- `|| true` only where a missing file is the expected outcome and is asserted
  separately.

The section must not depend on anything another section defines.

## 7. Verification

```sh
bash test/run-tests.sh --only host --sections '§271,§190,§207,§114,§123,§127,§177,§196,§204,§256,§89'
bash test/lint-bash32.sh
test/regen-template.sh --check && test/regen-doctor.sh --check && test/regen-config-docs.sh --check
bash test/run-tests.sh --host-only    # the gate, once, at the end
```

- §190 pins the marker mount lines.
- §114, §123, §127, §177, §196 and §204 extract the marker writer.
- §207 is the proxy's mode check.
- §256 caps a stubbed launch at 350 processes. The step adds about three
  `chmod` processes. Compare its TIMING and count lines with the last run.

**Mutations** (on a copy of `sandy` in the scratch directory, with
`SANDY_SCRIPT` pointed at it, never in this checkout). Each must turn the named
check red:

1. Delete the host-side `chmod 0644 "$_sandy_session_file"`, so the `if` is
   always true and the launch never refuses. Expect §271(1) red (host copy
   `-rw-rw-r--`) and §271(4) red (no refusal).
2. Drop `&& chmod 0644 "$_sandy_session_mount"`. Expect §271(2) red
   (per-launch copy `-rw-------`).
3. Replace `exit 1` in the refusal with `:`. Expect §271(4) red.
4. Remove `_sandy_daemon_fatal` from the refusal. Expect §271(4) red (no
   `.fatal`).
5. In the fallback, do not switch `_sandy_session_mount`. Expect §271(5) red.
6. In `generate_dockerfile_full` only, restore `RUN chmod +x …`. Expect
   §271(6c) red for `Dockerfile.full`, with scripts at `-rwx--x--x`.
7. In `generate_dockerfile_grok` only, drop `&& chmod 0644 /etc/tmux.conf`.
   Expect §271(6c) red for `Dockerfile.grok`.
8. Change one generator to `chmod 0777`. Expect §271(6c) red (exact match).
9. Delete the passwd/group chmod line. Expect §271(7) and (7b) red.
10. Delete the `claude-policy` directory chmod. Expect §271(8) red.

**For the operator** (cannot be done here):

- On a Docker host under `umask 077`, `sandy --rebuild`, then `sandy --start`.
  Confirm no `user-setup.sh: Permission denied`, and that `sandy --exec` shows
  `stat -c %a` of `/usr/local/bin/user-setup.sh` as 755 and of
  `/etc/tmux.conf` as 644.
- Under `umask 002`, `sandy --exec … stat -c %a /etc/sandy-session.json` gives
  644, and `chmod 666 /etc/sandy-session.json` fails in the container.
- macOS host suite run (D2).

## 8. Deviations

1. **The fallback warning** (a new message). The issue keeps the fallback but
   says nothing about announcing it. CLAUDE.md "Fail loudly" covers a silent
   degradation that looks like the mechanism working, and the fallback mounts
   a path containers have already seen (#400). Documented in C.9.
2. **passwd/group and the `claude-policy/` directory** get explicit modes. The
   brief's Research section asks for exactly these "same one-line change"
   fixes. Both mount at `/etc` paths read by non-root processes. On Linux the
   reader owns the file, so nothing was broken there. On macOS Docker Desktop
   the ownership shown in the container is unverified.
3. **The issue's umask 000 and 022 cases** are not each a separate launch.
   §271(3) launches under 000, and 022 is the path every other section takes.
   The brief requires 002 and 077, and both are covered.
4. **The issue's "existing per-launch destination" case** is not tested,
   because it cannot occur (section 5). The pre-existing *host-side* loose
   marker is tested instead (§271(3)).
5. **The issue's in-container checks** (mode inside the container, writes
   through the `:ro` bind fail) need Docker. They are listed for the operator
   under Verification.

## 9. Out of scope

- **`--start` exit 6 end to end** for this refusal. Proved here through the
  `.fatal` file the client reads. The client side is the existing contract
  (§75, §114).
- **Owner-only files read by the agent**: `launch/<id>/agent-args/`,
  `launch/<id>/sessions/`, and `$SANDY_HOME/.empty-ro-file` and
  `.empty-ro-dir`. They are readable by their reader under every umask on
  Linux. They would need modes only under rootless Docker or userns-remap
  (unsupported today) or a macOS ownership mapping (unverified). Worth an issue
  if the operator's Mac run shows a problem.
- **Subdirectories of the staged project `.sandy/` build context** get the
  umask's mode (`0700` under 077), so a project `COPY` of a nested directory
  can produce root-owned `0700` directories in the image. This needs each
  source directory's mode copied, which is not a one-liner portable to BSD.
  Suggest its own issue.
- **The existing `>` rewrite of `$SANDY_HOME/passwd`/`group` on a uid change**,
  a host replacement of a file containers have used (#400 class). This is
  pre-existing and not about modes.
- **The no-tool `crossSessionInbound` write** (the other half of #528) is
  step 03.
- No version bump, release note or README change (D5).

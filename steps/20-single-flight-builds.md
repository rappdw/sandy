# Step 20: Single-flight image builds: a launch waits for another build of the same image instead of building it twice (#727)

Part of #702 (item 5). Closes #727 (`Fixes #727`, `Part of #702`, per PLAN.md's table).
Ships in **2.16.0** (D23); new prose carries `(2.16.0, #727)`.

No operator decision is changed by this plan. Three open questions the brief and the
issue leave unsettled are at the end of section 5 ("Questions for the operator"); the
plan is written for the recommended answer to each. Nothing here needs a patch file.

## 1. Outcome

Every sandy image build that two sandy processes could run at once (Phase 1
`sandy-base`, Phase 1.5 `sandy-proxy`, Phase 2 the agent image, Phase 2.5a/2.5b the
skill-pack images) is guarded by a per-image `mkdir` lock under
`$SANDY_HOME/build-locks/`. A launch, `--build-only`, `--rebuild` or an
`--update-sessions` child that finds an image stale takes that image's lock; a second
process that finds the same image stale while the lock is held prints
`Waiting for sandy (pid N) to finish building IMAGE...`, waits (bounded, wall clock),
then re-reads the hash file and the builder's record and uses the image the first
process built instead of building it again. Different images never wait on each
other. A lock whose holder is gone (pid dead, or the pid now belongs to a process with
another start time) is taken over with a warning naming it. On timeout sandy exits 1
naming the holder and the lock, never building alongside it. The lock is released on
success, on failure, on `set -e` exits and on TERM/HUP/INT. A launch whose images are
up to date never touches a lock and makes no extra process or docker call.

## 2. Findings

What was checked, and how.

**F1. Where builds happen (read `sandy` at fa9912e).** All five shared-image builds
are in the linear launch flow between `# --- Build images (two-phase: base + final) ---`
(≈ line 23495) and the skills phase (≈ 24333-24410), all **before** the workspace lock
is taken (≈ 24520) and before any EXIT trap is installed:
- Phase 1 base (≈ 23624-23638): predicate = hash file vs `BASE_HASH`, image present.
  The `docker build` is **unguarded**: a failure exits through `set -e`.
- Phase 1.5 proxy (≈ 23649-23700), only when `_SANDY_PROXY_ON=true`: `.build_hash_proxy`
  vs `PROXY_HASH`; unguarded `docker build`.
- Phase 2 agent (≈ 23708-23996): `HASH_FILE` vs `BUILD_HASH`, `BASE_REBUILT`, image
  present, then the update checks (docker run + curl, seconds) may set
  `NEEDS_BUILD=true`; then the failed-rebuild backoff (`_sandy_build_fail_recent`),
  `_sandy_build_allowed`, the guarded build, and the three outcomes (success: hash +
  record removal + prune; failure with old image: `rm -f "$HASH_FILE"` + record; failure
  without: `error` + `exit 1`).
- `--build-only` exits at `info "Build complete. Exiting (--build-only)."` right after
  Phase 2, before the skills phase (SPEC §5 says the same).
- Phase 2.5a/2.5b skills (≈ 24333-24410): `SKILLS_BASE_NEEDS_BUILD` and
  `SKILLS_NEEDS_BUILD` both OR in `NEEDS_BUILD`, and 2.5b ORs in
  `SKILLS_BASE_NEEDS_BUILD`; unguarded `docker build`s.
- Phase 3 project image (≈ 26598-26690) is built **after** the workspace lock, and its
  name `sandy-project-<sandbox>` is one per sandbox, so the workspace lock already
  makes it single-flight. `--build-only` (and so every `--update-sessions` child) exits
  before it. It is left out of this step (Deviations, D-1).

**F2. `--update-sessions` builds through `--build-only` children** (≈ 20191-20274):
each child is `( cd "$_upd_ws" && "$_sandy_self" --build-only )`, run one at a time,
with output to a log whose last line the parent shows every 20 s
(`...still refreshing <s> (<n>s: <last line without "[sandy] " and trailing "...">)`).
So covering the launch path covers launch, `--build-only`, `--rebuild` and the
orchestrator's children; the orchestrator itself builds nothing. A waiting line that
ends in `...` reads well in that heartbeat.

**F3. No EXIT trap is active during the build phases.** `grep -n 'trap ' sandy`: the
first top-level traps of the launch flow are the interim
`trap '_sandy_gstack_unstage; _sandy_release_lock' EXIT` (≈ 24580) and the full
`trap 'rc=$?; cleanup; exit $rc' EXIT` + INT/TERM/HUP/QUIT/ABRT (≈ 27163). Earlier
`trap` lines are inside `--rsync` handlers that exit, `$(...)`, `( ... ) &` subshells,
or heredoc (container) bodies. So the lock must install its own release.

**F4. bash runs the EXIT trap on TERM, INT and HUP, and on a `set -e` exit** (ran here,
bash 5.2.37): `bash -c 'trap "echo exit-trap-ran" EXIT; kill -TERM $$'` printed the
trap and exited 143 (INT: 130, HUP: 129); the same with a foreground child (`sleep 2`)
running; `set -e; trap ... EXIT; false` ran the trap, rc 1. So an EXIT trap alone covers
"failure and the traps sandy already handles"; SIGKILL leaves the lock, which the
stale takeover handles. Note: on a TERM to sandy alone, a foreground `docker build`
child is not killed by bash; the docker CLI's build is cancelled only when the CLI
itself dies. Ctrl-C reaches the whole process group, so it does die there.

**F5. A subshell has `$$` of its parent** (`bash -c 'echo $$ $BASHPID; ( echo $$ $BASHPID )'`
printed `391917 391917` then `391917 391918`). CLAUDE.md's §255 note says a bash
subshell signalled just after its fork can run the parent's traps. So the release
must act only when `$BASHPID = $$`, or such a child could remove its parent's lock.

**F6. The process-identity helpers already exist and work** (`_sandy_pid_start`,
`_sandy_self_start`, `_sandy_pid_alive`, `_sandy_hold_read_owner`, ≈ 4700-4790; used by
the git-dir holds, SPEC §9 "A process is identified by its pid and its start").
Extracted with `sed` and run here: for a live `sleep 30`, `/proc` gave `p137669203`,
`_SANDY_PROC_FORCE_PS=1` (the ps path macOS uses) gave `e1797964901`;
`_sandy_pid_alive` was true for the right start, false for `p1` and for `e1` (forced
ps), false once the pid was killed and reaped. Reuse them; do not write a new start
reader.

**F7. The stale-takeover algorithm already exists:** `_sandy_lock_reap_stale`
(≈ 7828, #158): check, `mv L L.reap.<pid>[.<n>]`, re-check what was moved, then remove
it or put it back (rc 0 removed, 1 not stale, 2 restored, 3 could not restore and left
at `_SANDY_LOCK_REAP_PATH`, 4 lost the rename). It calls `_sandy_lock_is_stale`
(pid-only, reads `$L/pid`) twice and only acts on a path matching `*/.*.lock`. §179
extracts exactly `_sandy_lock_state`, `_sandy_lock_is_stale` and
`_sandy_lock_reap_stale` with `sed '/^name() {/,/^}$/p'` and evals them, and §179(…)
greps for the three existing call sites verbatim. An optional second argument naming
the predicate (default `_sandy_lock_is_stale`) keeps all of that true.

**F8. noclobber gives a single owner per lock dir.** `( set -C; printf 'x\n' > f )`
returned 1 when `f` existed and 0 (content written) when it did not (ran here).

**F9. Test patterns.** §234 (run-tests.sh ≈ 31150) runs the real `--build-only`
behind a stub `docker` that logs `-t` targets to `builds.log`, a stub `curl`, `gh`,
`sudo`, `security`, `uname`, and unsets inherited `SANDY_*`/credential variables in a
subshell before `env PATH=... HOME=... SANDY_HOME=... bash "$SANDY_SCRIPT"`. `_bg_run
KEY cmd...` / `_bg_join KEY` (run-tests.sh ≈ 194-240) run a job in a subshell (so `$!`
is the subshell, not sandy; the sandy pid must come from elsewhere: the stub's
`$PPID`, since `docker build` is a direct child of sandy's main shell, and the lock's
`owner` file). The next free section is **§296** (§295 is the last; D7).

**F10. Hash files are shared, Dockerfiles are regenerated by every launch.** The
waiter's "re-read" must therefore compare against the **holder's record of a
successful build**, not only the hash file: an update-check-triggered rebuild (a new
Claude Code release) writes the same `BUILD_HASH` the file already held, so "hash file
now matches" cannot tell "rebuilt" from "not rebuilt". Image ids from the stub are
constant (`sha256:id-<name>`), and a docker id comparison would add a docker call to
every launch; a private build record read with builtins costs nothing.

Dead ends for the implementer:
- Do not use `flock(1)` (not on macOS) or `mv -T`/`ln -s` lock tricks (GNU-only, or a
  link sandy would have to follow).
- Do not take the lock on the up-to-date path: it adds work to every launch.
- Do not compare `docker image inspect -f '{{.Id}}'` before and after: extra docker
  spawn per phase, and several existing stubs print nothing for `-f`.
- Do not rely on `_sandy_lock_state`/`_sandy_lock_is_stale` for this lock: they read a
  one-line `pid` file and ignore the start time; a two-line file reads as `unknown`.
- Do not `rmdir` `build-locks/` after release: a racing `mkdir` of a lock inside it
  would fail with ENOENT.

Not checkable here (Platform caveats): a real Docker daemon (the build is a stub), and
macOS (`ps -o etime=` start reading, BSD `mkdir`/`mv` semantics on APFS). The ps path
is exercised on Linux through `_SANDY_PROC_FORCE_PS=1` (F6); APFS `mkdir` atomicity is
taken from SPEC §9, which already relies on it.

## 3. Files

| File | Change |
|---|---|
| `sandy` | New helpers before `# Phase 1: Base image` (next to `_sandy_build_allowed`); `_sandy_lock_reap_stale` gains an optional predicate argument; each of the five build phases takes the lock around "re-check, build, write hash, write record". |
| `test/run-tests.sh` | New section **§296** at the end (after §295). No existing section is edited. |
| `SPECIFICATION.md` | §5 "Build Hash Caching": new paragraph **Single-flight builds (2.16.0, #727)**; the `--update-sessions --rebuild` (B8 G5) paragraph gains one sentence; §17 "Auto-Update" one sentence; "Runtime-Generated Files (`$SANDY_HOME/`)" table: rows for `build-locks/`; "Directory Layout" tree: a `~/.sandy/build-locks/` block beside `~/.sandy/gitdir-holds/`. |
| `docs/guide/troubleshooting.md` | New entry `## "Waiting for sandy (pid …) to finish building …"` covering the wait, the takeover warning and the timeout, with the `rm -rf` advice. |
| `docs/guide/daemon.md` | Fleet updates (`--update-sessions`) paragraph: one sentence that a `--start` or launch racing it waits for the same image instead of building it twice. |

No generated file changes: no config key, no `_sandy_key_metadata` row, no
`generate_user_setup()` or `_sandy_doctor_host()` edit, no flag (so no `cli_flags`,
`--help` or `configuration.md` row). The three `test/regen-*.sh --check` runs in the
gate must stay clean; the implementer runs them to confirm.

## 4. Interfaces

All private; none is a published contract (SPEC "Everything else under `$SANDY_HOME` is
private").

**On disk**
- `$SANDY_HOME/build-locks/`: directory, `0700`, created on first need with
  `_sandy_hold_mkdir` (which removes a link or non-directory at the path first). Never
  removed by sandy.
- `$SANDY_HOME/build-locks/.<key>.lock/`: the lock (a directory made with `mkdir`).
  `<key>` = the image name with every character outside `[A-Za-z0-9._-]` replaced by
  `_` (`sandy-base`, `sandy-proxy`, `sandy-claude-code`, `sandy-full`,
  `sandy-skills-base-<suffix>`, `sandy-skills-<suffix>`).
- `.<key>.lock/owner`: line 1 the holder's pid (`$$`), line 2 its start
  (`_sandy_self_start`, `p<ticks>` or `e<epoch>`), written with noclobber.
- `$SANDY_HOME/build-locks/.<key>.built`: the last successful build of that image by
  a sandy holding its lock: one line `<pid> <start> <epoch>`, written with `mktemp` in
  `build-locks/` + `mv -f`. (It does not match `*/.*.lock`.)
- `.<key>.lock.reap.<pid>[.<n>]`: transient, from `_sandy_lock_reap_stale`.

**Private tunable**
- `_SANDY_BUILD_LOCK_WAIT_S`: seconds one wait may last; digits only, else the default
  **1800** (Question 1). Read once, beside the other build globals, the way
  `_SANDY_HOLD_WAIT_S` is read (`case ... in ''|*[!0-9]*) ... ;; esac`). Not a config
  key (underscore prefix, never read from a config file), like `_SANDY_HOLD_WAIT_S`.

**Functions** (bash; all return 0 unless stated; none prints to stdout except via
`info`/`warn`/`error`):

```sh
_sandy_image_lock_key IMAGE VAR        # VAR = <key>
_sandy_image_lock_is_stale DIR         # 0 = provably stale (predicate for _sandy_lock_reap_stale)
_sandy_image_lock IMAGE                # returns 0 holding the lock; exits 1 on timeout
_sandy_image_unlock                    # releases what this process holds; always 0
_sandy_build_gen_read IMAGE VAR        # VAR = the .built line, "" when none
_sandy_build_gen_write IMAGE           # after a successful build, under the lock
_sandy_image_built_meanwhile IMAGE GEN0 HASHFILE HASH   # 0 = another sandy built it
_sandy_lock_reap_stale LOCKDIR [PREDICATE]              # PREDICATE default _sandy_lock_is_stale
```

Globals set by `_sandy_image_lock`: `_SANDY_IMGLOCK_HELD` (the lock dir, "" when
none), `_SANDY_IMGLOCK_WAITED` (`true` when the lock was found held by another process
at least once, else `false`), `_SANDY_IMGLOCK_HOLDER` (the last holder pid seen, ""
when none was recorded). Set by `_sandy_image_built_meanwhile`:
`_SANDY_IMGLOCK_BUILDER` (pid from the `.built` line).

`_sandy_lock_reap_stale` change: `local _pred="${2:-_sandy_lock_is_stale}"`; refuse
any other value than `_sandy_lock_is_stale` or `_sandy_image_lock_is_stale`
(`return 1`); call `"$_pred"` where it now calls `_sandy_lock_is_stale` (twice). The
three existing callers pass one argument and behave exactly as before.

**Messages** (exact text; `<P>` pid, `<IMG>` image name, `<L>` lock dir, `<N>` seconds):
- wait, once when first found held by a live holder (`info`):
  `Waiting for sandy (pid <P>) to finish building <IMG>...`
- heartbeat, every 60 s of waiting (`info`):
  `Still waiting for sandy (pid <P>) to finish building <IMG> (<N>s)...`
- reuse, replacing that phase's own up-to-date line (`info`); `<Label>` is the phase's
  existing wording (`Base image`, `Egress proxy image`, `Sandbox image`,
  `Skill pack base image`, `Skill pack image`):
  - waited: `<Label> up to date (sandy pid <B> built it while this launch waited).`
  - not waited: `<Label> up to date (sandy pid <B> built it meanwhile).`
- stale takeover (`warn`):
  - pid gone: `Taking over the build lock for <IMG>: its holder, sandy pid <P>, is no longer running (<L>).`
  - pid reused: `Taking over the build lock for <IMG>: pid <P> now belongs to another process (<L>).`
  - no holder recorded: `Taking over the build lock for <IMG>: it has recorded no holder for 5s (<L>).`
- displaced (rc 3 from the reaper; `warn`):
  `The build lock for <IMG> was re-taken while sandy checked it; the copy it moved is at <path>.`
- timeout (`error`, then `_sandy_daemon_fatal`, then `exit 1`):
  `Gave up waiting for sandy (pid <P>) to finish building <IMG> after <N>s; not building it alongside.`
  (`(pid <P>)` reads `(no holder recorded)` when none was) and
  `  If no sandy is building it, remove the lock and retry: rm -rf '<L>'`
- record write failure (`warn`):
  `Could not record the <IMG> build in <file>; a launch waiting for it may build it again.`

**Exit codes.** Timeout: `1` (under `--start` the `.fatal` marker makes the client exit
`6`, as every other launch-path refusal). No other new exit.

## 5. Behaviour and edge cases

**Acquire (`_sandy_image_lock IMAGE`).** Pseudocode the implementer follows:

```
_sandy_hold_mkdir "$SANDY_HOME/build-locks" || { error "Cannot use .../build-locks ..."; _sandy_daemon_fatal; exit 1; }
L=".../.<key>.lock"; _sandy_self_start me; end=$((SECONDS + wait_s)); next_hb=60
WAITED=false; HOLDER=""; said=""; ownerless_since=""
loop:
  if mkdir "$L" 2>/dev/null; then
      if ( set -C; printf '%s\n%s\n' "$$" "$me" > "$L/owner" ) 2>/dev/null; then
          HELD="$L"; trap '_sandy_image_unlock' EXIT; return 0
      fi
      # another process's owner landed in the dir this one made (a reaper race): not ours
  fi
  _sandy_hold_read_owner "$L/owner" p s
  if [ ! -d "$L" ]; then continue (no sleep, but still subject to the deadline check)
  elif p is digits:
      ownerless_since=""
      if _sandy_pid_alive "$p" "$s"; then
          WAITED=true; HOLDER=$p; print the wait line once; the heartbeat each 60 s waited
      else
          warn the takeover (reused if kill -0 "$p" succeeds, else gone)
          _sandy_lock_reap_stale "$L" _sandy_image_lock_is_stale  -> rc 0: continue at once;
                                                                    rc 3: warn displaced; others: fall through
  else (no owner, or not digits):
      WAITED=true; ownerless_since=${ownerless_since:-$SECONDS}
      after 5 s owner-less in a row: warn "no holder", reap with _SANDY_IMGLOCK_OWNERLESS_OK=1 for that call
  [ "$SECONDS" -lt "$end" ] || timeout (messages above, _sandy_daemon_fatal, exit 1)
  sleep 0.5
```

- The bound is wall clock (`SECONDS`), never an iteration count (#548), and counts
  every pass, a takeover included, so a takeover that cannot succeed ends in the bound.
- `_sandy_image_lock_is_stale DIR`: read `DIR/owner` with `_sandy_hold_read_owner`; pid
  digits → stale iff `! _sandy_pid_alive pid start`; no or non-digit pid → stale only
  while `_SANDY_IMGLOCK_OWNERLESS_OK=1` (the caller has seen it owner-less for 5 s);
  otherwise not stale. A record without a start counts as alive while the pid exists
  (`_sandy_pid_alive`'s fail-safe), exactly as for the holds.
- A holder whose noclobber owner write fails loops again; it never deletes the
  directory it made (another process may own it now).
- The wait line is printed only for a holder whose pid is known; `WAITED` is also true
  for an owner-less lock.

**Release (`_sandy_image_unlock`).** Only when `$BASHPID = $$` (F5), `_SANDY_IMGLOCK_HELD`
is set, and its `owner` line 1 is `$$` and line 2 is this process's start: `rm -rf`
the lock dir, guarded by `case "$L" in "$SANDY_HOME"/build-locks/.*.lock) ...`. Then
clear `_SANDY_IMGLOCK_HELD` and `trap - EXIT`. Idempotent. An owner that is not this
process is left alone (a lock taken over from this process while it was stopped).

**Each phase, the same shape** (the agent phase shown; base, proxy, skills-base and
skills are the same with their own hash file, hash, label and "rebuilt" flag):

```
_sandy_build_gen_read "$IMAGE_NAME" _agent_gen0     # at the top of the phase, before the predicate (builtins only)
... existing predicate and update checks ...
if [ "$NEEDS_BUILD" = true ]; then
    _sandy_image_lock "$IMAGE_NAME"
    if _sandy_image_built_meanwhile "$IMAGE_NAME" "$_agent_gen0" "$HASH_FILE" "$BUILD_HASH"; then
        info "Sandbox image up to date (sandy pid ... built it while this launch waited)."   # or "meanwhile"
        NEEDS_BUILD=false
    elif <existing backoff branch>; then ...
    elif _sandy_build_allowed ...; then
        <existing build>; on success also _sandy_build_gen_write "$IMAGE_NAME" (after the hash write)
    fi
    _sandy_image_unlock
else
    info "Sandbox image up to date."
fi
```

- `_sandy_image_built_meanwhile` is true only when all hold: the current `.built` line
  is non-empty and differs from `GEN0`; `HASHFILE` is a file whose content equals
  `HASH` (read with `read -r`, not a `cat` fork); and `docker image inspect IMAGE`
  succeeds (this one docker call runs only in that rare case). Anything else → the
  phase goes on exactly as today. So a holder's **failed** agent build (no `.built`
  write, hash file removed, failure record written) sends the waiter to the existing
  backoff check, which then skips with the B8 G7 warning instead of building again; a
  holder killed mid-build (no record) sends the waiter to build.
- `GEN0` is read before the predicate so a build that finished while this launch ran
  its update checks is still recognised (the window F10 describes).
- What the skip sets: base: `BASE_REBUILT` stays `false`. Proxy: `_proxy_built` stays
  `false` (so the #299 identity check runs, as for any image this launch did not
  build). Agent: `NEEDS_BUILD=false`, else the skills and project phases would force a
  `--no-cache` rebuild of their own on its account; their hashes fold in the parent id
  (#294 and the project hash), so a parent that really changed still rebuilds them.
  Skills-base: `SKILLS_BASE_NEEDS_BUILD=false` for the same reason (2.5b ORs it in).
  Skills: `SKILLS_REBUILT` stays `false`.
- Success writes the `.built` record **after** the hash file and before unlocking.
  The predecessor prune (`_sandy_prune_old_image`) may stay where it is (before or
  after the unlock; it is best effort).
- `_sandy_build_allowed` runs **under** the lock (so a waiter that finds the image built
  skips the network probe too); its `exit 1` releases through the EXIT trap. So do the
  unguarded `docker build`s of base, proxy and skills (`set -e`), and the agent's
  `error ... exit 1`.
- The lock is taken only when the phase would build. The up-to-date path is unchanged
  apart from one builtin file read.
- `--rebuild` (`_sandy_clear_build_cache`) does not touch `build-locks/`. A `--rebuild`
  launch that waits on another's build of the same image accepts that build
  (Question 3). `--update-sessions --rebuild` already clears once and runs children
  without it (B8 G5), unchanged.
- `SANDY_APPROVE_ONLY` exits before the build phases: the pre-pass never takes a lock.
- No lock is held when `--build-only` exits, when the interim EXIT trap (≈ 24580)
  replaces this one, or when the project phase runs. The implementer confirms each
  phase calls `_sandy_image_unlock` on every path that leaves the `if` (no `return`
  or `continue` jumps out of it in the current code).
- Two different images never share a lock (key = image name), so a codex launch and a
  claude launch build their agent images side by side, and both wait only on
  `sandy-base` if both find it stale.
- The skills-base hash file is shared by every pack suffix while its lock is per
  image: two launches with different packs still race on `.skills_base_build_hash`.
  That is pre-existing and left alone (Out of scope).
- The heartbeat and wait lines go through `info`, like `Building sandbox image...`,
  so under `--update-sessions` the parent's 20 s heartbeat shows
  `...still refreshing <s> (<n>s: Waiting for sandy (pid N) to finish building IMG)`.
- Under `--start` a wait longer than the client's 600 s readiness timeout ends the
  client with its timeout code while the supervisor keeps waiting or building: the
  same as a build that takes longer than 600 s today. Not changed here.

**Portability.** Host-side code; bash 5 and BSD userland: `mkdir`, `mv`, `rm -rf`,
`sleep 0.5`, `read -r`, `SECONDS`, `printf -v`. No `timeout`, `stat -c`, `realpath`,
`flock`. No apostrophe in a comment inside a multi-line `$( )`. `test/lint-bash32.sh`
(§89) must stay clean.

### Questions for the operator

1. **The wait bound.** Options: (a) a private 1800 s default, `_SANDY_BUILD_LOCK_WAIT_S`
   for tests only; (b) a public config key (`SANDY_BUILD_LOCK_WAIT`, passive, with a
   `_sandy_key_metadata` row, docs and `since 2.16.0`); (c) a shorter default such as
   600 s, matching the `--start` client. Trade-off: a first base build or a Chromium
   skills-base build can take many minutes on a slow network, so a short bound fails a
   launch that would have succeeded; a long one keeps a launch behind a stopped
   (Ctrl-Z) holder for that long. **Recommend (a)**: 30 minutes outlasts any build seen
   so far, the stopped-holder case prints the holder pid and the `rm -rf` line, and a
   key can be added later in a minor without breaking anything. Confidence: medium.
   Reversing: adding a key later is additive (one `_sandy_key_metadata` row, the regen,
   a `configuration.md` row); changing the default is one line plus SPEC.
2. **A lock with no recorded holder.** Options: (a) taken over after 5 s owner-less,
   with a warning (as the git-dir hold mutex does); (b) waited out to the bound and then
   refused, naming the `rm -rf` (as the workspace lock leaves an `unknown` lock for a
   human). Such a lock arises only from a SIGKILL between `mkdir` and the owner write,
   or from the reaper's documented rc-3/restore corner. **Recommend (a)**: it heals by
   itself, and the noclobber owner write means a holder that was merely slow cannot end
   up sharing the lock (it loops instead). Confidence: medium-high. Reversing: one
   branch in `_sandy_image_lock` and one check in §296.
3. **`--rebuild` waiting on another's build.** Options: (a) accept the build the holder
   just made (it is `--no-cache`, so as fresh as the one `--rebuild` would make);
   (b) always build again after the wait. **Recommend (a)**: it is what "single-flight"
   means, and (b) brings back the double build for `--rebuild` racing a launch.
   Confidence: medium. Reversing: one condition (`SANDY_REBUILD = true` → skip the
   reuse) and a §296 case.

## 6. Tests

All in new section **§296** (run-tests.sh, after §295). Title:
`section "§296: two sandy processes that find the same image stale build it once: the second waits for the first, naming its pid, then uses the image it built; different images do not wait; a lock whose holder is gone or is another process is taken over with a warning; the wait is bounded and its timeout exits 1 naming the holder without building; the lock is released on success, failure, set -e and TERM/HUP (#727)"`

**Fakes** (all in the section's own `mktemp -d` dir, canonicalized with `cd ... && pwd -P`;
nothing shared with another section): a stub `docker` modelled on §234's, plus:
- `build`: logs `start <target> <PPID>` to `builds.log`; if `<target>` equals
  `$S296_SLOW`, writes its own `$$` to `$S296_D/stub.pid` and polls (0.1 s) until
  `$S296_D/release` exists or 60 s pass; then, if `<target>` equals `$S296_FAIL`, logs
  `fail <target>` and exits 17; else logs `end <target>` and exits 0.
- `image inspect`: present for every image except `sandy-claude-code` when
  `S296_NOIMG=1` (and `sandy-base` when `S296_NOBASE=1`); `-f` prints
  `sha256:id-<name>`.
- `run`, `network`: as §234 (version files at 1.0.0). Stub `curl` (build hosts
  reachable, no releases), `gh`, `sudo`, `security`, `uname` as §234.
- Launches run offline as §234 does (`SANDY_OFFLINE=1`, `SANDY_EGRESS=off`), with the
  `SANDY_*`/credential unset loop, `HOME` and `SANDY_HOME` inside the dir, stdin
  `/dev/null`. Background launches go through `_bg_run`/`_bg_join`; waits for a
  condition are wall-clock poll loops with a deadline (30 s) that end the poll and let
  the check fail with what was seen, never a bare `sleep` as synchronisation.
- Prime once: `--build-only` as `claude`, then as `codex` (each rc 0).

Every proof below is against a **fake docker** and the **real `sandy`** (its real
lock, wait, takeover, re-read and traps). Nothing proves real Docker behaviour.

| Criterion (brief) | Check | Proof |
|---|---|---|
| (pre) control | `§296(pre)`: both primes rc 0; `build-locks/` exists, mode 0700, and holds no `.lock` dir. | fake docker |
| **Once** | `§296(1)`: `rm .build_hash`; A = `--build-only` claude with `S296_SLOW=sandy-claude-code`; once `builds.log` shows `start sandy-claude-code <PA>`, read `build-locks/.sandy-claude-code.lock/owner` line 1 = `<PA>`; start B (same, no slow); poll until B's output has `Waiting for sandy (pid <PA>) to finish building sandy-claude-code...`; touch `release`; join both. Assert: both rc 0; exactly one `start sandy-claude-code` in `builds.log`; B's output has `Sandbox image up to date (sandy pid <PA> built it while this launch waited).`; `.build_hash` holds A's hash (B left it unchanged); no `.lock` dir remains. | fake docker, real lock |
| Once, base image too | `§296(1b)`: `rm .base_build_hash`, `S296_SLOW=sandy-base`, A and B as in (1). Assert: one `start sandy-base`; B's output has the wait line for `sandy-base` and `Base image up to date (sandy pid <PA> built it while this launch waited).`; at most one `start sandy-claude-code` in total (A rebuilds it for `BASE_REBUILT`, B does not); both rc 0. | fake docker |
| **Different images do not wait** | `§296(2)`: `rm .build_hash .build_hash_codex`; A claude slow; once A's build started, run B = codex `--build-only` in the foreground (bounded by its own deadline). Assert: B rc 0 while A is still blocked (`kill -0 <PA>` true and no `end sandy-claude-code` yet); one `start sandy-codex`; B's output has no `Waiting for sandy`. Then release and join A (rc 0). | fake docker |
| **Stale: pid gone** | `§296(3a)`: make `.sandy-claude-code.lock/owner` = a pid from a background `true` the section started, joined and confirmed dead (`! kill -0`), with any start; `rm .build_hash`; launch. Assert rc 0; output has `Taking over the build lock for sandy-claude-code: its holder, sandy pid <P>, is no longer running`; one agent build; no `.lock` dir after. | fake docker |
| **Stale: pid reused** | `§296(3b)`: owner = pid of a live background `sleep 30` with start `p1`; launch. Assert rc 0, the `now belongs to another process` warning naming that pid, one build. `§296(3c)`: the same with `_SANDY_PROC_FORCE_PS=1` and start `e1` (the macOS path on Linux). Kill the sleep with KILL and join it. | fake docker; `/proc` and ps paths both real |
| Stale: no holder (Q2) | `§296(3d)`: an empty `.sandy-claude-code.lock/` (no `owner`); launch with `_SANDY_BUILD_LOCK_WAIT_S=20`. Assert rc 0, the `has recorded no holder for 5s` warning, one build, elapsed under 20 s. | fake docker |
| **Bounded** | `§296(4)`: owner = pid of a live `sleep 60` with its real start (read by `_sandy_pid_start` extracted from `$SANDY_SCRIPT` with `sed '/^_sandy_pid_start() {/,/^}$/p'`); `rm .build_hash`; launch with `_SANDY_BUILD_LOCK_WAIT_S=2` and `SANDY_DAEMON_LOG=$D/dlog`. Assert rc 1; elapsed ≤ 15 s; output has `Gave up waiting for sandy (pid <H>) to finish building sandy-claude-code after 2s; not building it alongside.` and `rm -rf '<lock path>'`; zero `start sandy-claude-code`; the lock still holds `<H>`'s owner (untouched); `$D/dlog.fatal` exists. KILL and join the sleep, remove the lock. | fake docker |
| **Never left behind: success** | folded into `§296(1)`, `(1b)`, `(2)`, `(3a-d)`: no `.lock` dir under `build-locks/` after each. | fake docker |
| **Never left behind: failure** | `§296(5a)`: `S296_NOIMG=1 S296_FAIL=sandy-claude-code`, `rm .build_hash`: rc 1, `no previous image exists`, no `.lock`. `§296(5b)`: kept-image failure (`S296_FAIL` only): rc 0, `.build_failed` written, no `.lock`. `§296(5c)` (`set -e`): `rm .base_build_hash`, `S296_FAIL=sandy-base`: rc non-zero, no `.lock`. | fake docker |
| **Never left behind: signals** | `§296(5d)`: A slow claude; once its build started, `kill -TERM <PA>`; join A: rc 143; no `.lock`. `§296(5e)`: the same with HUP: rc 129; no `.lock`. After each, KILL the stub by `stub.pid` and touch `release`. (INT is not tested: a background job of a non-interactive shell ignores SIGINT.) | fake docker, real traps |
| Waiter after a failed holder (own criterion) | `§296(6)`: A slow with `S296_FAIL=sandy-claude-code` (image kept); B waits; release. Assert: one `start sandy-claude-code`; A rc 0 with `Not retrying this build for 30 minutes`; B rc 0 with `Skipping the agent image rebuild` and no build of its own. | fake docker |
| Up-to-date path untouched (own criterion) | `§296(7)`: a launch with every image current: rc 0, no build, no `.lock` and no `.built` file changes (compare the `.built` lines before and after), and no `Waiting` line. | fake docker |
| Existing reaper unchanged (own criterion) | `§179` passes unchanged (its sed extraction and call-site greps). | real functions |
| **Documents** | `§296(8)`: SPECIFICATION.md has the `Single-flight builds (2.16.0, #727)` paragraph and a `build-locks/` row in the Runtime-Generated Files table; troubleshooting.md has the entry. (A presence check, deliberately the only one; the behaviour checks are above.) | docs |
| **A scratch copy without the lock fails** | Mutation M1 below, run by the verifier; `§296(1)` must fail. | mutation |

Check names follow PLAN.md: `check "§296(<n>) <what is asserted> (<what was seen>)" ...`,
with the mutation that kills it named in the text where there is one, as §234 does.
The section survives `set -euo pipefail` and the ERR trap (capture rcs with `|| rc=$?`,
never `|| true` on a measured status), unsets inherited `SANDY_*`, joins every
background job, KILLs every sleep and stub it started, and leaves no file outside its
directory. Expected runtime: about 12 launches plus a 5 s and a 2 s wait; record the
`TIMING` line.

## 7. Verification

```sh
bash test/run-tests.sh --only host --sections '296,179,233,234,243,178,185,89'
bash test/regen-config-docs.sh --check && bash test/regen-template.sh --check && bash test/regen-doctor.sh --check
bash test/lint-bash32.sh
bash test/run-tests.sh --host-only        # the gate, once, timeout 600000 ms
```

Mutations, each on a scratch copy of `sandy` (`cp sandy "$SCRATCH/sandy"`, run §296
against it with `SANDY_SCRIPT` pointed there, or a harness that does the same), never
in this checkout:

- **M1** `_sandy_image_lock` returns 0 at once without `mkdir` → `§296(1)` sees two
  agent builds and no wait line.
- **M2** `_sandy_image_built_meanwhile` always returns 1 → `§296(1)`: B builds after
  waiting (two builds).
- **M3** `_sandy_image_lock_key` ignores the image (one lock for all) → `§296(2)`: B
  waits.
- **M4** `_sandy_image_lock_is_stale` always returns 1 → `§296(3a)`/`(3b)` time out.
- **M5** `_sandy_image_lock` reads only the pid (drop the start from `_sandy_pid_alive`)
  → `§296(3b)`/`(3c)` wait instead of taking over.
- **M6** on timeout, `break` instead of `exit 1` → `§296(4)` sees a build and rc 0.
- **M7** drop the `trap ... EXIT` from `_sandy_image_lock` → `§296(5a)`, `(5c)`,
  `(5d)`, `(5e)` find a `.lock` left behind.
- **M8** drop `_sandy_daemon_fatal` from the timeout → `§296(4)`'s `.fatal` check fails.
- **M9** drop the `.built` write → `§296(1)`: B builds again.
- **M10** drop `NEEDS_BUILD=false` from the agent skip → not visible under
  `--build-only`; acceptable (the effect is in the skills phase, which `--build-only`
  never reaches). The verifier reads the code for it.

For each mutation, also confirm the check's probe ran (its output names the pid and
counts it saw), so a pass is not vacuous.

macOS items for the operator's Mac run (unverified here): the `e<epoch>` start path
on a real BSD `ps` (exercised on Linux only through `_SANDY_PROC_FORCE_PS=1`);
`mkdir`/`mv` behaviour on APFS for the lock and the reaper; `sleep 0.5`; §296's
timing on a loaded Mac (the 15 s and 20 s ceilings).

## 8. Deviations

- **D-1. The per-project image is not locked.** The brief says "any path that would
  build an image". Phase 3 builds `sandy-project-<sandbox>`, one name per sandbox, and
  only after the workspace lock is held; `--build-only` (and so `--update-sessions`)
  never reaches it. Two processes cannot build it at once today, so a lock there would
  add a second mutex for the same exclusion.
- **D-2. "Re-reads the build hash" is read as "re-reads the hash file and the
  builder's record".** The hash alone cannot tell an update-triggered rebuild from no
  rebuild (F10). The `.built` record is new private state, listed in SPEC's private
  paths.
- **D-3. `_sandy_lock_reap_stale` gains an optional argument.** Existing callers and
  §179 are unchanged; it is reused rather than copied so there is one takeover
  algorithm.

## 9. Out of scope

- `--update-sessions --json`, per-image results and exit 1 on a required build failure
  (step 22, D29); `--restart` (step 23); `--stop-all` records and `--restore-sessions`
  (steps 24, 25).
- The shared `.skills_base_build_hash` across pack suffixes, and concurrent launches
  of different sandy versions rewriting the generated Dockerfiles in `$SANDY_HOME`
  while another builds from them (both pre-existing).
- `--doctor` reporting stale build locks; `--gc` sweeping `.reap.*` leftovers.
- The `--start` client's 600 s readiness timeout against a long build or wait.
- A public config key for the bound (Question 1).

## Operator answers (2026-12-22)

Decided by the operator through decide-with-me, one at a time.

1. **Wait bound (question 1): as recommended.** 30 minutes, fixed. No config key;
   `_SANDY_BUILD_LOCK_WAIT_S` is a private test variable only.
2. **A lock with no recorded holder (question 2): as recommended.** Taken over after
   5 seconds, with a warning (the git-dir hold lock's pattern).
3. **`--rebuild` waiting on another build (question 3): NOT as recommended.** A
   `--rebuild` launch that waited accepts the other process's build **only if that
   build started after this `--rebuild` process started** (compare the holder's
   build start, recorded in the lock or the `.built` record, with this process's own
   start time). If the other build started earlier, `--rebuild` builds the image
   again itself, still under the lock. A non-`--rebuild` waiter accepts any build that
   finished while it waited, as planned. This needs a check for each side: a
   `--rebuild` that waited on a build started after it uses that image (one build),
   and one that waited on a build started before it builds again (two builds, in
   sequence, never overlapping). If the start-time comparison cannot be made
   reliable on macOS, stop and say so rather than falling back silently.
4. **D-1 (the per-project image is not locked): accepted.**

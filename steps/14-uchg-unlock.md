# Step 14: macOS: a session that leaves `.git/config` alone unlocks it at the end (#670)

Closes #670. Suggested commit subject:

    step 14: an already-clear flag needs no unlock and no warning; one release warns once per file (#670)

The body ends with `Fixes #670.` (D6).

Planned on branch `step-14-uchg-unlock` at `a439ec6` (`SANDY_VERSION` `2.13.1-dev`).
Line numbers below are from that commit; search by the quoted text, not the number.

**This step can be done as briefed, with a corrected premise.** No operator decision
changes: no row of the PLAN.md Decisions table, no security invariant or
compatibility rule in `CLAUDE.md`, no record under `decisions/`. No new dependency. No
acceptance criterion is dropped. No config key, flag, exit code or introspection field
changes; `schema_version` stays `4`; `SANDY_VERSION` is not touched (D5). No generated
file changes.

**The brief's Goal premise did not reproduce, and the code confirms why.** The brief
(and #670) say `.git/config` *stays locked* after every session. The operator's Mac
probe (`plans/670-probe-2026-12-12.md`) shows the file ends **unlocked**, and its ctime
does **not** move during the session. The warning is spurious: the flag is cleared
twice-over at teardown, once by the git-dir hold, and the session's own unlock then
sees the ctime the hold's `chflags nouchg` moved. This plan reproduces exactly that on
Linux with stubs (Findings 1–3). So:

- acceptance criterion 1 ("leaves it unlocked, with no warning") is kept, but its
  proof must run **through the git-dir hold** and with a `chflags` stub that moves the
  ctime as macOS does; the existing §248 stubs do neither, which is why the suite
  never saw this;
- criterion 2 is met by the **existing ctime guard**, kept, for a flag that is still
  set: the probe shows ctime is stable on the Mac, so there is no reason to swap it
  for the issue's weaker "same inode and exact flags" test (Deviations 1).

Two small additions beyond the brief (Deviations 2, 3): one release warns at most once
per file (the genuine case printed the same warning twice, measured), and
`_sandy_uchg_manual_lines` gets the same order so `--unlock`'s printed lines agree with
the unlock.

## 1. Outcome

At session end, `_sandy_uchg_unlock` checks whether the flag is still set **before** the
ctime guard. A file whose flag is already clear needs nothing and gets no warning,
whoever cleared it (in practice: the git-dir hold's release a moment earlier in the same
teardown). A file whose flag is still set but whose ctime moved since sandy set it keeps
its flag and is named once, with the command to clear it. A replaced file (another
inode) is still named, before the flag is looked at. `_sandy_uchg_manual_lines`
(`--unlock` with Docker unreachable) applies the same order. `_sandy_uchg_supported`
remains the only switch, and nothing is cleared through a link (those checks precede
the change and are untouched). A new host section §286 proves it against the real
launcher with stubs that model macOS ctime movement.

## 2. Findings

All verified on this Linux machine at `a439ec6`, by reading the code and by running a
probe section in a scratch copy of the tree (`git archive HEAD` into the scratchpad, a
throwaway `§286` appended, `bash test/run-tests.sh --sections 286 --log-dir …`). The
scratch copy has been deleted.

1. **The hold record lists `.git/config`: confirmed.** `_sandy_commondir_seed`
   (sandy ~4492) registers `$WORK_DIR/.git` (and each submodule/worktree admin dir and a
   `.git` file's gitdir) with `_sandy_hold_add` on every platform. `_sandy_uchg_lock`
   (~5161) writes the session record, then `_sandy_hold_sync` (~4887) copies every
   `locked` line whose file's directory is a held dir into
   `$SANDY_HOME/gitdir-holds/<key>/.uchg-locked`, first with ctime `-`, then replaced
   by the session's ctime after `chflags`. `.git/config` and `.git/commondir` are in
   `.git`, so the hold lists both; `.claude/settings.local.json` is not in a held dir,
   so only the session record lists it. This matches the probe's three-line session
   record.
2. **The teardown order produces the warning: confirmed.**
   `_sandy_release_session_protections` (~5097) calls `_sandy_hold_release` first. For
   the last holder it runs `_sandy_uchg_unlock "$_hr_d" "$2"` on the hold's record
   (~5065): the ctime matches, `chflags -h nouchg` clears the flag (on macOS this moves
   the ctime), the record empties and is removed, and the hold dir is `rmdir`ed. Then
   the session's `_sandy_uchg_unlock "$1"` runs: its skip set still names `.git` (the
   sandbox's `.gitdir-holds` is removed only after), but `_sandy_hold_lists` looks for
   the hold's `.uchg-locked`, which is gone, so the line is **not** skipped. Inode
   matches; the ctime test (~5275) runs **before** `_sandy_uchg_is_set` (~5279), the
   ctime differs, and it warns "Not unlocking .git/config: its flags changed after sandy
   set them…" and drops the line. The flag is already clear. `.git/commondir` is
   unseeded (deleted) by the hold, so the session's `[ -e ]` test skips it silently,
   matching the issue's "commondir unlocks without a warning".
3. **Reproduced on Linux with stubs.** In the scratch copy, a section using §248's
   stubs plus a wrapper `chflags` that appends the path to `$A6_LOG/ctime-moves` and a
   wrapper `stat` whose `-f %c` answers `1800000000 + <count of that path's moves>`
   (stub bodies in section 6), launching `SANDY_AGENT=codex A6_OS=Darwin` on a plain
   `.git` repo, printed exactly the Mac's line: `Not unlocking .git/config: its flags
   changed after sandy set them, so they are left as they are.`; `events.log` had one
   `chflags -h nouchg …/.git/config` (the hold's), the flag set was empty at the end,
   and no hold dir remained. With the two lines swapped (is-set test before the ctime
   test) the warning disappeared and everything else was the same.
4. **The existing stubs could not have caught it.** `_fx_s248`'s `stat` answers `%c`
   with the real `stat -c %Z`, and its `chflags` writes only to `$A6_LOG/flags`, so a
   flag change never moves the ctime there. On macOS it does. A new check needs a
   ctime-moving stub; do **not** change `_fx_s248` (other sections depend on it and
   PLAN.md forbids editing tests the brief does not name).
5. **Genuine change prints the warning twice: measured.** Same fixture with
   `S248_RUN='chflags -h nouchg "$A6_WS/.git/config" && chflags -h uchg "$A6_WS/.git/config"'`
   (someone clears and re-sets the flag during the session), with the fix of Finding 3
   applied: the flag stays set (correct), rc 0, and the "flags changed" warning is
   printed **twice**: once by the hold's unlock (which drops its line, so the hold is
   removed) and once by the session's unlock (no hold record left to skip by). Same
   for the "not the file sandy locked" warning by the same route. Pre-existing, but
   it lands on the criterion-2 message, so this step dedupes it (Deviations 2).
6. **No path leaves `.git/config` truly locked when nothing touched it.** Reading
   every caller of `_sandy_uchg_unlock` (only `_sandy_hold_release` and
   `_sandy_release_session_protections`) and of the release
   (`cleanup()` ~26157, the launch's stale-record pass ~23743, `--unlock` ~11659,
   `--stop` ~19117): the flag is left set only when (a) another live holder shares the
   git dir (intended, announced "Left the commondir seed and file locks of …"),
   (b) the hold's mutex stays busy (intended, announced "its hold is busy"),
   (c) the container may still exist (intended, announced), (d) `chflags nouchg`
   fails or the path is a link (kept in the record, rc 1, announced), or (e) the flag
   is set and the ctime moved (the guard). One rare path gives a spurious warning but
   still ends unlocked: if a user clears a flag mid-session and the unsupervised-daemon
   re-lock (`_sandy_unsupervised_daemon_protect` → `_sandy_uchg_lock`, earlier-record
   branch) re-sets it, the session record's ctime is refreshed but `_sandy_hold_sync`
   leaves the hold's line alone (it only replaces `-` lines), so the hold's unlock
   warns and keeps the flag, and the session's unlock then clears it. Out of scope
   (section 9).
7. **The issue's "same inode and flags exactly what sandy set" alternative is weaker,
   not needed.** The probe shows ctime is stable for an untouched file (no Docker or
   virtiofs metadata change; the `com.apple.provenance` xattr was there before the
   launch). The ctime guard also catches a clear-then-re-set by someone else, which a
   flags comparison cannot. In-container `chflags` is denied (DESIGN-NOTES, 2.9.0
   OrbStack probe), so a cleared flag at teardown is sandy's own hold or the user.
8. **Security effect of the reorder: none on actions.** The only action is
   `chflags -h nouchg`, which still requires: path present, not a link, reached through
   no link, same inode, flag set, ctime unchanged. The reorder changes only whether a
   **clear** flag with a moved ctime is warned about; both the old and new code drop
   that record line (`continue` without `_keep`), so the record and return code are
   unchanged.
9. **Section number.** The last section on this branch is §285 (step 13). §286 is next.
10. **Not checkable here:** real `chflags`/`stat -f` on APFS, Docker Desktop or
    OrbStack metadata behaviour. Planned from the operator's probe log and the
    2.9.0 OrbStack measurements in DESIGN-NOTES. The operator's Mac command is in
    section 7.

## 3. Files

| File | Change |
|---|---|
| `sandy` | `_sandy_uchg_unlock` (~5233): move `_sandy_uchg_is_set "$_f" \|\| continue` above the ctime test; new warning text; once-per-release dedupe of its two "Not unlocking" warnings (moved ctime, another inode), keyed by the path's hex. `_sandy_uchg_manual_lines` (~5296): the same is-set-before-ctime order. `_sandy_release_session_protections` (~5097): reset the dedupe set at its start. Update the comment above `_sandy_uchg_unlock` and above `_sandy_file_ctime` to state the order. |
| `test/run-tests.sh` | New section §286 after §285, before `# BEGIN SUMMARY`. No existing section edited. |
| `SPECIFICATION.md` | §9 "macOS lock" paragraph (~line 1141): the unlock's checks in their order, the already-clear rule, the once-per-file warning and its text. `--unlock` row (~line 112): the manual-lines order ("the flag no longer set" is checked before "a ctime that moved"). In the "A git dir two sessions share" paragraph (~1143), one sentence: a line the hold just released is seen clear by the session's own unlock and needs nothing. |
| `docs/guide/security.md` | Line ~69, one sentence after "Sandy unlocks exactly what it locked…": if a lock was changed during the session (cleared and set again), sandy leaves it and prints the `chflags -h nouchg` command to clear it. |
| `docs/DESIGN-NOTES.md` | Under the "A `:ro` file mount holds a path…" entry (~812), a dated sub-bullet "*Unlock order (2026-12-12, #670)*": the Mac probe result (ctime stable during the session; the warning came from the hold-then-session double pass), why the ctime guard is kept, and why a clear flag needs no warning. |

No generated file changes (`test/regen-*.sh --check` stay clean: no key, no
`generate_user_setup` or doctor heredoc touched). `docs/guide/configuration.md` is not
touched (no key or flag).

## 4. Interfaces

No function signature, record format, flag, key, exit code or field changes.

- `_sandy_uchg_unlock` checks, in this order, for each `locked` line not left to a hold:
  1. path decodes (else kept, warned: unchanged);
  2. path present (`-e` or `-L`), else dropped silently (unchanged);
  3. the path is a link or reached through one → kept, warned (unchanged);
  4. inode differs → dropped, warned once per release:
     `Not unlocking <shown>: it is not the file sandy locked (a different file now sits there).`
     (text unchanged);
  5. **flag not set → dropped silently** (moved up);
  6. ctime recorded (not `-`) and differs → dropped, warned once per release, **new text**:
     `Not unlocking <shown>: its flags changed after sandy set them, so it stays locked as it is now (if you did not lock it yourself: chflags -h nouchg <path, %q>).`
     It must keep the substring `its flags changed after sandy set them` (§248(k)
     greps it). `<path, %q>` is `$(printf '%q' "$_f")`, the absolute path.
  7. `chflags -h nouchg` (failure: kept, warned, rc 1: unchanged).
- Dedupe state: a global `_SANDY_UCHG_WARNED`, newline-separated `<path hex>` entries
  (hex is newline-free; never key by the raw path). `_sandy_release_session_protections`
  sets it to empty at its start; `_sandy_uchg_unlock` reads it as
  `${_SANDY_UCHG_WARNED:-}` (safe under `set -u` if called otherwise). Shape:

  ```bash
  case $'\n'"${_SANDY_UCHG_WARNED:-}" in
      *$'\n'"$_h"$'\n'*) ;;
      *) warn "…"; _SANDY_UCHG_WARNED="${_SANDY_UCHG_WARNED:-}$_h"$'\n' ;;
  esac
  ```
  Only the two warnings of steps 4 and 6 are deduped. Others (link, unreadable entry,
  `chflags` failure) keep the line in the record and are not affected.
- `_sandy_uchg_manual_lines`: step 5 (`(<shown>: not locked any more)`) before step 6
  (`(<shown>: its flags changed after sandy set them: no command printed)`, text
  unchanged).

## 5. Behaviour and edge cases

- **Do not move the is-set test above the inode test.** A replaced file whose new file
  has no flag must still be named ("not the file sandy locked"): that is criterion 2's
  "really replaced". §286(4) guards this order.
- **Do not drop or weaken the ctime guard.** A flag that is set with a moved ctime is
  someone else's now; sandy leaves it (criterion 2). §286(3) and §248(k) guard it.
- **Do not make the session skip lines a hold just released** (e.g. by remembering the
  hold's lines). In the rare re-lock path of Finding 6 the session's second look is
  what clears a flag the hold misjudged. With the reorder the double pass is harmless.
- **A clear flag is silent whoever cleared it.** Before, a user who cleared the flag
  mid-session got "left as they are", which was wrong (nothing was left locked). Now
  nothing is printed: the file is in the state the unlock aims for. This is not a
  silent no-op that looks like the mechanism working: no action was needed. Content
  changes are reported by the hash sweep, as before.
- **Return code and record unchanged** for every path: a dropped line is dropped as
  before; rc is 1 only when a line is kept.
- **Dedupe is per release call**, not per process. A later release (e.g. `--unlock`
  after a launch's stale pass) starts with an empty set. Reset it only in
  `_sandy_release_session_protections`, not in `_sandy_uchg_unlock` (the hold's call
  and the session's call must share it).
- **Off switch untouched.** `_sandy_uchg_supported` is consulted only by
  `_sandy_uchg_lock` (unlocking an existing record still works when it returns 1, as
  SPEC says). Add no new `uname`/Darwin test.
- **Portability.** No new external command; `case` and string ops only. The warning's
  `printf '%q'` is a builtin. The hint uses `chflags -h` (BSD form, as elsewhere).
- **§248(k) must still pass unedited**: its record has the flag set and ctime `1`, so
  it reaches step 6, warns, does not unlock, and drops the record.

## 6. Tests

New section **§286**, appended after §285, before `# BEGIN SUMMARY`. Title (one line):

    section "§286: macOS: at session end a flag already clear needs nothing and no warning (the git-dir hold clears .git/config first, which moves its ctime), a flag still set whose ctime moved is left and named once with the command to clear it, a replaced file is named once, --unlock's printed lines judge in the same order, and _sandy_uchg_supported stays the one switch (#670)"

Structure: `_fx_a6; _fx_s248` at the top; everything else local to the section;
`_a6_done` at the end; `unset` its `_S286_*` variables and `unset -f` its functions.
Launches may run side by side with `_a6_bg`/`_a6_join` (as §248) or in place; cases
(5b) and (6) run in place. Must survive `set -euo pipefail` and the ERR trap
(collect failures with `_S286_R="$( { …; } 2>&1)" || true`, as §248 does).
`_a6_launch` already unsets inherited `SANDY_*`.

**Fakes** (all in the section, under `$_A6_DIR/s286bin`, in front of `$_S248_PATH`):

- `chflags`: runs `$_S248_B/chflags "$@"` (its flag set and event log), then on success
  appends the target path to `$A6_LOG/ctime-moves`: *a flag change moves the ctime, as
  on macOS*.
- `stat`: `-f %c PATH` answers `1800000000 + (number of lines in $A6_LOG/ctime-moves
  equal to PATH)`; anything else `exec`s `$_S248_B/stat`. The scratch probe used:

  ```sh
  { printf '#!/bin/sh\n'
    printf '%q "$@" || exit $?\n' "$_S248_B/chflags"
    printf '[ "$1" != -h ] || shift\n'
    printf 'printf "%%s\\n" "$2" >> "$A6_LOG/ctime-moves"\n'; } > "$_S286_B/chflags"
  { printf '#!/bin/sh\n'
    printf 'if [ "$1" = -f ] && [ "$2" = %%c ]; then n="$(grep -cxF "$3" "$A6_LOG/ctime-moves" 2>/dev/null)" || n=0; echo $((1800000000 + ${n:-0})); exit 0; fi\n'
    printf 'exec %q "$@"\n' "$_S248_B/stat"; } > "$_S286_B/stat"
  ```
  (Mind the `$3`-in-a-stub trap: these are written with `printf` in single quotes, so
  `$3` reaches the stub literally.)
- `uname` (A6_OS), `docker` (with `S248_RUN`, `S248_SURVIVE`) are the existing A6/§248
  stubs.
- A local `_s286_repo WS`: `.git/{objects,refs}`, `HEAD`, `.git/config` `[core]` (a
  plain `.git` dir, so the hold path runs). A local `_s286_rec` like §248's `_s248_rec`
  (copy it; §248's function is not shared).

Everything below runs the **real** `sandy` (or, for 5b, a copy with one function
changed) against these fakes. Real `chflags`, APFS and Docker are never involved.

| # | Criterion | Check (all against fakes, real launcher) |
|---|---|---|
| (1) | Brief 1: a session that does not write `.git/config` leaves it unlocked, no warning | Launch `SANDY_AGENT=codex OPENAI_API_KEY=sk-fixture-a6 A6_OS=Darwin` on `_s286_repo`, with `S248_RUN='cat "$SANDY_HOME"/gitdir-holds/*/.uchg-locked > "$A6_LOG/hold-during-run"'`. Assert: rc 0; `.git/config` is in `flags-during-run` and named in the "Locked until this session ends" notice (the lock ran); `hold-during-run` holds a `locked<TAB><hex of ws/.git/config><TAB>…` line (the hold listed it, Finding 1: the hold path really ran); `ctime-moves` lists `.git/config` at least twice (the stub moved the ctime: non-vacuous); `flags` is empty at the end; `out` has no `Not unlocking`; `events.log` has exactly one `chflags -h nouchg <ws>/.git/config`; no directory left under `sh/gitdir-holds/`; the sandbox `.uchg-locked` is gone. **Mutation M1:** the 2.13.0 order (ctime test before is-set) → fails on "Not unlocking" (measured in the scratch probe). |
| (2) | Same rule without a hold (the session's own record) | `--unlock --workspace WS` (in place) with a sandbox record `_s286_rec locked WS/.envrc "" 1` (ctime `1`), `.envrc` present and **not** in `flags`. Assert rc 0, no `Not unlocking` in `out`, no `nouchg` in `events.log`, record removed. **M1** fails it. |
| (3) | Brief 2: a flag changed by someone else (still set, ctime moved) is kept and warned, once | Launch as (1) with `S248_RUN='chflags -h nouchg "$A6_WS/.git/config" && chflags -h uchg "$A6_WS/.git/config"'`. Assert rc 0; `.git/config` still in `flags` at the end; `grep -c` of `Not unlocking .git/config: its flags changed after sandy set them` in `out` is exactly 1; that line contains `chflags -h nouchg $(printf %q "$WS/.git/config")`; the last `chflags` event naming `.git/config` in `events.log` is `chflags -h uchg …` (no teardown `nouchg`). **M2:** drop the ctime test → flag cleared, fails. **M3:** drop the dedupe → count 2, fails (measured: 2 today). |
| (4) | Brief 2: a replaced file is named (before the flag is looked at), once | Launch as (1) with `S248_RUN='mv "$A6_WS/.git/config" "$A6_WS/.git/config.old" && printf "[core]\n" > "$A6_WS/.git/config" && chflags -h nouchg "$A6_WS/.git/config"'` (a new file at the path, flag clear in the stub's set). Assert rc 0; exactly one `Not unlocking .git/config: it is not the file sandy locked` in `out`; no teardown `nouchg` of `.git/config` after the `docker run` line. **M4:** is-set test moved above the inode test → no warning, fails. **M3** → count 2, fails. |
| (5a) | Brief 3: `_sandy_uchg_supported` stays the one switch (Linux) | The (1) fixture with `A6_OS=Linux`: no `^chflags` line in `events.log`, no `ctime-moves` file, rc 0. **M5:** delete `_sandy_uchg_supported \|\| return 0` from `_sandy_uchg_lock` → chflags runs, fails. |
| (5b) | Brief 3, on the Darwin path | Copy `sandy` to the section's temp dir with `_sandy_uchg_supported() { return 1; }` (replace the function body; check the copy differs and `bash -n` passes), swap `_A6_SCRIPT` around one launch as §256/§264 do, launch as (1) with `A6_OS=Darwin`: no `chflags -h uchg` event, no "Locked until" notice, rc 0. **M5** fails it too. |
| (6) | Addition: `--unlock`'s printed lines judge in the unlock's order | In place: record with two lines, `.envrc` (ctime `1`, **not** in `flags`) and `.mcp.json` (ctime `1`, in `flags`); `--unlock --workspace WS` with `S248_SURVIVE=down`. Assert rc 1 (refused, Docker unreachable), `out` has `(.envrc: not locked any more)` and `(.mcp.json: its flags changed after sandy set them: no command printed)`, no `chflags -h nouchg` line, no `^chflags` event. **M6:** the old manual-lines order → `.envrc` reported as "flags changed", fails. |
| (7) | Brief 3: nothing cleared through a link | Unchanged code path (step 3 precedes the change). Covered by the existing §248(e5) (`s248-unl2`: `--unlock` never unlocks through `.claude -> cfg`, exit 1, record kept); run §248 in verification. No new check. |

Every check names its mutation in its text, as the neighbouring sections do. Before
writing the fix, run §286 against the unmodified `sandy` once and confirm (1), (2), (3)
and (4) fail for the reasons above (M1/M3 are the current code). Mutations are made in
a scratch copy of the tree, never in this checkout.

Existing sections that must keep passing unedited: §248 (in particular (k), (e3), (e5), (d)),
§250, §252, §256, §258 (e3), §261, §281(3b).

## 7. Verification

```sh
bash test/run-tests.sh --sections 286,248,258,261,256,89
bash test/lint-bash32.sh
test/regen-config-docs.sh --check && test/regen-template.sh --check && test/regen-doctor.sh --check
bash test/run-tests.sh --host-only          # the gate, once, at the end
```

Mutations (each in a scratch copy: `git archive HEAD | tar -x -C <scratch>`, edit
`sandy` there, run `bash test/run-tests.sh --sections 286 --log-dir <scratch>/logs`):

- M1: move `_sandy_uchg_is_set "$_f" || continue` back below the ctime test → (1), (2) fail.
- M2: delete the ctime test in `_sandy_uchg_unlock` → (3) fails (and §248(k)).
- M3: remove the dedupe (always `warn`) → (3), (4) fail.
- M4: put the is-set test above the inode test → (4) fails.
- M5: delete `_sandy_uchg_supported || return 0` in `_sandy_uchg_lock` → (5a), (5b) fail.
- M6: restore the old order in `_sandy_uchg_manual_lines` → (6) fails.

Also confirm each case's probe ran (non-empty `flags-during-run` / `hold-during-run` /
`ctime-moves` where the check expects them).

**Unverified here (macOS), for the operator's Mac run:** after the step merges, on the
Mac at the PR head:

```sh
bash test/run-tests.sh --host-only
mkdir -p ~/tmp/uchg2 && cd ~/tmp/uchg2 && git init -q
stat -f 'ino=%i ctime=%c flags=%Sf' .git/config
sandy --agent claude -p "say hi" 2>&1 | tee ~/tmp/uchg2.out
stat -f 'ino=%i ctime=%c flags=%Sf' .git/config    # expect flags=-
grep -c 'Not unlocking' ~/tmp/uchg2.out              # expect 0
```

Optional genuine case: start an interactive `sandy` in that repo; from another host
terminal run `chflags nouchg .git/config && chflags uchg .git/config`; exit the
session. Expect one "Not unlocking .git/config: its flags changed…" line with the
`chflags -h nouchg` command, and `flags=uchg` until that command is run.

## 8. Deviations

1. **The ctime guard is kept** rather than replaced by "same inode and exactly the
   flags sandy set" (the issue's alternative; the brief allows "whatever the probe shows
   to be the right test"). The probe shows the ctime is stable for an untouched file, so
   the guard was never the problem; the order of the checks was. The ctime guard is also
   stronger (it catches a clear-and-re-set).
2. **Addition: one release warns at most once per file** (`_SANDY_UCHG_WARNED`). Measured:
   the genuine case printed the same warning twice (hold, then session). Cosmetic, but it
   is criterion 2's message, and the brief asks for the message to describe the rule.
3. **Addition: `_sandy_uchg_manual_lines` uses the same order**, so `--unlock` (Docker
   unreachable) does not call a flag that is clear "changed".
4. **Premise:** the Goal's "the lock stays on" did not reproduce (probe and code). The
   user-visible bug is the spurious warning, which made the file look locked. Criterion 1
   is tested as written (unlocked and no warning), through the hold path.
5. **Warning text changes** (keeps the substring §248(k) greps): it now says the file
   stays locked and gives the command. No test is edited.

## 9. Out of scope

- The stale hold ctime after the unsupervised-daemon re-lock (Finding 6):
  `_sandy_hold_sync` could also replace a hold line whose ctime differs from the
  session's known one. It touches #596's sync, is rare (needs a user to clear a flag
  mid-session), and still ends unlocked. Worth a follow-up issue; not filed by this step
  (D6).
- Any change to how the hold and the session split lines between them.
- Measuring Docker Desktop's behaviour for the write-blocking itself (SPEC still says
  "Docker Desktop is not yet measured" for that; the probe measured ctime only).
- Version, release notes, issue comments (D5, D6).

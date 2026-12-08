# Step 04c: A directory left at a credential mount target is repaired or refused before `docker run` (#646)

Closes #646 (`Fixes #646`).

**Can be done as briefed, with one small deviation.** No operator decision changes:
no row of the PLAN.md Decisions table, no security invariant or compatibility rule
in `CLAUDE.md`, no record under `decisions/`, no new dependency, no dropped
criterion, and no existing test section is edited. The operator should know about
four things (details in section 8):

1. **"Unshared" cannot be detected from the host.** The brief says the source check
   reports "a missing or unshared temp file". Sandy can see that a source is missing
   or not a regular file. Whether Docker Desktop shares the path with its VM is not
   visible to the host, so the check covers missing and wrong-type sources only.
2. **Directory binds into a sandbox home are not checked.** The research found one:
   the host `~/.claude/hooks` → `~/.claude/hooks:ro`, inside the `claude/` mount. The
   brief covers file binds. A file left at that target breaks the launch the same
   way, mirrored. This plan leaves it alone and proves it is left alone. I recommend
   a follow-up issue.
3. **A bind source that is a symlink is refused too**, not only a missing one.
   "Regular file" is read strictly (`-f` and not `-L` on the last component). Sandy
   writes every one of these sources itself, into a fresh `mktemp -d` directory, so
   a link there is never sandy's own doing.
4. **Out of scope, found while researching:** with no `OPENAI_API_KEY`, a directory
   at `codex/auth.json` passes `[ -s … ]`. Sandy then reports "Using Codex
   credentials from this sandbox", and step 04's no-credential refusal does not
   fire. No bind is involved, so this step does not touch it (section 9).

## 1. Outcome

Just before `docker run`, one new helper, `_sandy_check_file_mount_targets`, reads
the assembled `RUN_FLAGS`. It looks for every `-v` file bind whose destination lies
inside another `-v` mount whose source is under `$SANDBOX_DIR`, and checks the host
path the bind lands on (the *target*) and the bind's source:

- **Target is an empty directory:** it is removed with `rmdir`, after a walk from the
  sandbox mount's source has found no link on the way. One `warn` names the sandbox
  path, and the launch goes on.
- **Target is a non-empty directory, a symlink (at the target or on the way), or
  anything else that is not a regular file:** the launch refuses before
  `docker run`. One error names the container path, the sandbox path and an
  `ls -la '<path>'` to inspect it. Under `--start` the `.fatal` marker is written,
  so the client exits `6`.
- **The bind source is missing or not a regular file:** the launch refuses, naming
  the source and the container path.
- **Target is a regular file or absent:** nothing is printed, and the launch is as
  before.

It covers the four credential binds named in the brief (Claude, Gemini, Codex,
OpenCode) and any later file bind into a sandbox home, in foreground launches and
under the `--start` supervisor, because both reach the same `docker run` line. New
host section **§275** proves it through the real launcher against the `_fx_a6`
stubs.

## 2. Findings

**Every `-v` whose destination lies inside a sandbox-owned mount** (read at
`56ad965`, from the argv a stubbed launch records, not from a list). I launched
`claude`, `codex` (with `OPENAI_API_KEY`), `opencode` (with a host `auth.json`) and
`gemini` (with a host `oauth_creds.json`) through the `_fx_a6` stubs (scratch
harness built from `test/run-tests.sh` lines 459–657) and listed the `-v` values of
each agent run:

| sandbox mount (source under `$SANDBOX_DIR`) | nested bind | source type |
|---|---|---|
| `claude:/home/sandy/.claude` | `$CRED_TMPDIR/.credentials.json:/home/sandy/.claude/.credentials.json` (rw) | file |
| `claude:/home/sandy/.claude` | `$HOME/.claude/hooks:/home/sandy/.claude/hooks:ro` (when the host dir exists) | **directory** |
| `gemini:/home/sandy/.gemini` | `$GEMINI_CRED_TMPDIR/oauth_creds.json` (or `tokens.json`)`:/home/sandy/.gemini/<same>:rw` | file |
| `codex:/home/sandy/.codex` | `$CODEX_CRED_TMPDIR/auth.json:/home/sandy/.codex/auth.json:ro` (api_key path only) | file |
| `opencode/share:/home/sandy/.local/share/opencode` | `$OPENCODE_CRED_TMPDIR/auth.json:…/opencode/auth.json:ro` | file |

Nothing else nests:
- Claude's profile mount (`$PROFILE_TMPDIR:/home/sandy/.config/anthropic`) and
  Gemini's ADC mount (`…/.config/gcloud/…:ro`) land on the tmpfs home. `.config` is
  not a sandbox mount (`opencode/config` mounts at `.config/opencode`, a sibling).
- `$SANDBOX_DIR/launch/<id>/…` mounts (`/etc/sandy-session.json`, `/etc/claude-code`,
  `/opt/sandy/agent-args`, `/opt/sandy/sessions`, `/etc/sandy-gemini/effort.json`)
  have sources under `$SANDBOX_DIR`, but nothing is mounted beneath them.
- `$SANDBOX_DIR/venv` and `workspace-*` mount *into* the workspace. Nothing nests
  under them.
- `feature-state/<f>` mounts at `/opt/sandy/feature-state/<f>`, with nothing
  beneath.
- Feature manifest mounts have sources under `$SANDY_HOME/features`, not the
  sandbox. Their submounts have their own preflight (FEATURE-MANIFEST §11:
  "Sandy never asks Docker to create a destination stub").

All four credential binds are one path component below their sandbox mount, so
nothing nests deeper in production today. The walk still checks every component,
for later binds.

**Current behaviour, measured.** With an empty directory planted at each target
(`claude/.credentials.json`, `codex/auth.json`, `opencode/share/auth.json`,
`gemini/oauth_creds.json`), each stubbed launch exits 0 and records the bind, and
the directory is still there afterwards. Nothing checks the target today. The real
failure is Docker's (issue #646 transcript). The stubs cannot reproduce it, so the
tests assert sandy's own behaviour before `docker run`.

**One `docker run` site serves every mode.** `docker run "${RUN_FLAGS[@]}" "$IMAGE_NAME" "$@"`
(`sandy:29459`) runs for foreground, headless and the `--start` supervisor (which
re-enters the full launch flow with `SANDY_DAEMON_SUPERVISOR=1`). The other
`RUN_FLAGS=()` at `sandy:5238` belongs to `--unlock`'s re-lock path, not a launch.
The last `-v` is appended before `_sandy_pin_mount_ancestors` (`sandy:29171`). After
it come only `-e` (`_sandy_gemini_pin_env`) and `--env-file`. So the helper goes
right after `_sandy_gitdir_check_mounts` (`sandy:29179`) and before
`_sandy_protected_hash_snapshot`. A refusal there leaves no uchg lock and no
snapshot behind, and `cleanup()` (EXIT trap) tears down the proxy, the networks and
the temp dirs as it does for `_sandy_symlink_unjudged_refuse` at the same point.

**Helpers to reuse:**
- `_sandy_path_symlink_component ANCHOR PATH [VAR]` (`sandy:2559`): walks every
  component below ANCHOR, the last one included, with bash builtins only. It returns
  0 and names the first link, or returns 1 when there is none.
- `_sandy_pin_clean_rel REL [VAR]` (`sandy:29078`): cleans a destination lexically,
  as Docker does (`//`, `/./`, `x/..`), and returns 1 when it climbs above its root.
- `_sandy_daemon_fatal` (`sandy:667`): writes the `.fatal` marker. The `--start`
  client prints "Daemon startup was refused before it could become ready" and exits 6
  (`sandy:18190`).
- `_sandy_sq` (`sandy:10180`): single-quotes a path for a copy-paste command.
- `error` prints to stderr, `warn` to stdout, both with the `[sandy]` prefix
  (`sandy:620-622`).

**`rmdir` is the right remover (checked on this Linux machine).** `rmdir link` fails
with "Not a directory", and `rmdir link/` fails with "Symbolic link not followed".
`rmdir` on a non-empty directory fails with ENOTEMPTY. So one `rmdir` both tests
emptiness and removes, atomically, and never acts on a final link. Never append a
trailing slash, and never use `rm -rf`. macOS `rmdir(2)` on a link is ENOTDIR as
well. That is from the BSD man page, not run here; it is unverified, for the
operator's Mac run.

**Ownership.** On Linux, runc creates a missing target directory as root inside the
user-owned `$SANDBOX_DIR/<agent>`. Removing an entry needs write permission on the
*parent*, which the user owns, so `rmdir` of a root-owned empty directory works. A
non-empty root-owned one is refused, and the user may need `sudo` to clear it; the
message only says to inspect it. Reasoned from POSIX semantics, not run: there is
no Docker here.

**Docker behaviour (docs, not run: no Docker daemon in this sandbox).**
docs.docker.com/engine/storage/bind-mounts (fetched 2026-12-08): with `-v`, a host
source that does not exist is created, and "It's always created as a directory".
`--mount` refuses instead. This is the origin #646 suspects. A missing source
becomes a directory, and runc then makes the target a directory to match. The
"not a directory" error for a file onto a directory is from the issue's transcript
(Docker Desktop, macOS), not reproduced here.

**Concurrency.** The workspace mutex (SPEC E.0) means no other sandy launch of this
workspace runs while the check runs. Under `--start` the previous container was
force-removed (`docker rm -f "$CONTAINER_NAME"`, `sandy:26508`) before this point,
so no agent process can be writing into the sandbox home between the walk and the
`rmdir`. The walk-then-`rmdir` window therefore has no live writer. Even if it did,
the worst outcome would be the removal of one empty directory.

**Ways to fake a missing source in a launch.** Every credential temp file is created
before the unconditional `docker rm -f "$CONTAINER_NAME"` at `sandy:26508`: the
Gemini, Codex and OpenCode loaders run at 26132–26145 and Claude's `CRED_TMPDIR` at
26494. A section-local `docker` wrapper on `PATH` ahead of the `_fx_a6` stub can
remove the file on that call. The launcher itself, and the check, stay real.

**Dead ends to avoid:**
- *Classifying a bind as file or directory by the target.* The target is exactly
  what is wrong. Classify by the source: a source that is a directory (and not a
  link) is a directory bind and is skipped. Everything else is treated as a file
  bind and must have a regular-file source.
- *Matching anchors on raw destination strings.* `/home/sandy/.local/share/uv` is a
  string prefix of nothing nested, but a raw `case "$dst" in "$adst"*` without the
  `/` boundary would make `.local/share/uv` match `.local/share/uvx/…`. Clean both
  destinations with `_sandy_pin_clean_rel` (on the path without its leading `/`),
  then test `"$adst"/?*`, and take the *longest* matching anchor.
- *Codex link targets.* `load_codex_credentials` already removes a link at
  `codex/auth.json`, with a warning (#368, `sandy:25972`), before the bind exists. A
  codex symlink case therefore never reaches the new check. Test links with Claude
  and OpenCode.
- *Reassigning `RUN_FLAGS`.* The helper only reads it. §175(6), §191 and §225 rely
  on the per-mode resets being the only whole-array assignments.
- *Editing the existing `RUN_FLAGS+=(-v …credentials.json…)` lines.* §40 greps their
  literal text ("Claude credentials mount is rw"). Leave them byte-identical.

## 3. Files

| File | Change |
|---|---|
| `sandy` | New function `_sandy_check_file_mount_targets`, defined and called right after the `_sandy_gitdir_check_mounts` call (≈ line 29179), before `_sandy_protected_hash_snapshot`. A comment block above it gives the reason (#646) and the rules. No other line changes. |
| `test/run-tests.sh` | New section **§275**, after §274 (before `# BEGIN SUMMARY`). No existing section is edited. |
| `SPECIFICATION.md` | §11 "Ephemeral Credential Loading": one paragraph. Appendix E: a new **E.11g "File mounts inside a sandbox home (#646)"** after E.11f, and one sentence in E.11f's "After the pins" paragraph giving the new order (pins → `_sandy_symlink_check_mounts` → `_sandy_gitdir_check_mounts` → `_sandy_check_file_mount_targets` → hash snapshot → uchg lock). E.4: one sentence pointing to E.11g. |
| `docs/guide/troubleshooting.md` | New entry `## "Cannot mount a file at …"` (symptom, cause, fix), and a line on the `Removed an empty directory at …` warning. |
| `docs/DESIGN-NOTES.md` | One paragraph under "Per-project Sandboxes": the #646 incident and why an empty directory is repaired but a non-empty one is refused. |

No generated file changes: no config key, no flag, no schema field. `regen-*.sh`
need not run, and §46, §91 and §119 are unaffected. No `--help` change. Not
`RELEASE_NOTES.md` (the operator writes it at release, D5/D8).

## 4. Interfaces

```bash
# Reads RUN_FLAGS and SANDBOX_DIR; never modifies RUN_FLAGS.
# Returns 0 (after any repairs). On any refusal: prints every problem, then
# "Nothing was started.", calls _sandy_daemon_fatal and exits 1.
_sandy_check_file_mount_targets
```

**Algorithm (normative):**

1. Walk `RUN_FLAGS` as `_sandy_pin_under` does: an element equal to `-v` followed by
   its spec. For each spec, `src="${spec%%:*}"`, `rest="${spec#*:}"`,
   `dst="${rest%%:*}"`. Clean `dst` with `_sandy_pin_clean_rel "${dst#/}" _c` and
   use `/$_c`. Skip a spec whose destination does not clean.
2. **Anchors**: specs whose `src` is `"$SANDBOX_DIR"/?*` (a textual prefix with the
   `/` boundary; `SANDBOX_DIR` is the same variable the specs were built from).
3. For every spec B (anchors included) whose cleaned destination lies strictly under
   an anchor's cleaned destination (`case "$bdst" in "$adst"/?*`), take the anchor A
   with the longest destination. `rel="${bdst#"$adst"/}"`,
   `T="$A_src/$rel"` (the *target*).
4. If B's `src` is a directory and not a link (`[ -d "$src" ] && [ ! -L "$src" ]`),
   it is a directory bind: skip it entirely (section 9).
5. **Source**: unless `[ -f "$src" ] && [ ! -L "$src" ]`, it is a problem (*source*).
6. **Target**, in this order:
   - `_sandy_path_symlink_component "$A_src" "$T" _comp` returns 0: a problem
     (*link* at `$A_src/$_comp`). Do not touch anything.
   - `[ ! -e "$T" ]`: if `T`'s parent, when it is not `A_src`, exists and is not a
     directory, that is a problem (*parent not a directory*). Otherwise it is fine:
     absent.
   - `[ -f "$T" ]`: fine.
   - `[ -d "$T" ]`: `if rmdir -- "$T" 2>/dev/null; then warn …; else` a problem
     (*non-empty directory*).
   - Anything else: a problem (*kind*: `named pipe` for `-p`, `socket` for `-S`,
     `device file` for `-b` or `-c`, else `special file`).
7. Every test sits in an `if` or a `&&` chain, so nothing trips `set -e` or the ERR
   trap. `_sandy_path_symlink_component` returns 1 in the normal case.
8. Collect all problems, then print them all. If there are any, print `Nothing was
   started.`, call `_sandy_daemon_fatal`, `exit 1`.

**Messages** (exact stems; the tests grep for the parts in bold):

- Repair (stdout, `warn`, once per removed directory):
  `Removed an empty directory at <T>: this launch mounts a file at <DST> and Docker cannot mount a file onto a directory (an earlier launch whose file was missing can leave one behind).`
  — bold parts: **`Removed an empty directory at <T>`**.
- Target refusals (stderr, `error`), each followed by
  `  Inspect it with: ls -la <_sandy_sq P>` and `  Move it aside or remove it, then launch again.`,
  where P is the path the line names:
  - `Cannot mount a file at <DST>: this sandbox has a non-empty directory at <T>.`
  - `Cannot mount a file at <DST>: <A_src>/<comp> is a symbolic link; sandy does not mount or remove anything through one.`
  - `Cannot mount a file at <DST>: <T> is a <kind>, not a regular file.`
  - `Cannot mount a file at <DST>: <parent> is not a directory.`
- Source refusal (stderr, `error`, no inspect line):
  `Cannot mount a file at <DST>: its source <src>, which sandy prepared for this launch, is missing or not a regular file (Docker would create an empty directory in its place).`
- Closing line on any refusal: `Nothing was started.`

**Exit codes:** foreground or headless refusal `1`. `--start` client `6`, through
the existing `.fatal` path. No new code.

## 5. Behaviour and edge cases

- **Only binds into sandbox-owned mounts.** The workspace, the gitdir, `/etc`,
  `/opt` and the tmpfs home are not anchors: their sources are not under
  `$SANDBOX_DIR`. Workspace mounts already have their own gates (pins, E.9 (d)).
- **The walk is anchored at the sandbox mount's source** (`$SANDBOX_DIR/claude`,
  `$SANDBOX_DIR/opencode/share`, …). That is the part the agent can write. Links
  above it (a host-side `$SANDY_HOME` reached through a link, macOS `/var` →
  `/private/var` for `TMPDIR`) are not the agent's and are not judged. A link *at*
  the target or on the way is refused, never followed and never removed. #646 asks
  for "refuse"; removing a planted link is a different policy (as §169 does for
  some seeds) and is not taken here.
- **Removal only with `rmdir`, never `rm -rf`**, and never `rmdir "$T/"`. `rmdir`
  is the emptiness test, so there is no separate `ls -A` and no race between test
  and removal.
- **One warning per removed directory**, naming the full host path. With two agents
  (`claude,codex`) and two leftovers there are two warnings.
- **All problems are reported, then one exit.** A combo with two bad targets names
  both. A repair made before another bind is refused stays made. An empty directory
  removed is harmless: Docker would make the same path again as an empty file
  mountpoint.
- **Regular file or absent target: no output at all.** That is today's working
  state. Docker or runc creates the empty mountpoint file, which persists in the
  sandbox as an empty regular file, and is fine on the next launch.
- **Source checks apply only to nested file binds.** Other `-v` sources (workspace,
  `/etc/passwd`, SSH stage) are not checked. A nested bind whose source is a
  directory is a directory bind and is skipped. A *missing* source cannot be
  classified, so it is treated as a file bind and refused. That is right for the
  only nested directory bind (hooks), whose site already tests `[ -d ]` before
  appending.
- **Under `--start`** the refusal runs in the supervisor (stdin `/dev/null`) and
  needs no prompt. The warning goes to the daemon log the client streams.
- **`--login`, `--update-sessions`, the stale-image staging fallback:** all reach
  the same assembly and the same check. No special case.
- **Not an approval gate.** `SANDY_AUTO_APPROVE_PRIVILEGED` does not affect it.
  There is nothing to approve.
- **Portability.** Bash builtins, `rmdir`, `ls`, and `[ -p/-S/-b/-c ]` only: no
  GNUBIN item. `_sandy_sq` uses `sed` with a BRE that has no `\|`. `test/lint-bash32.sh`
  (§89) must stay clean.

## 6. Tests

New section **§275** (next free on this branch: §270–§274 are used; D7). It uses
`_fx_a6` and ends with `_a6_done`. It unsets nothing itself: `_a6_launch` already
strips inherited `SANDY_*` and credential variables. Independent cases run through
`_a6_bg`/`_a6_join`. Section-local helpers are prefixed `_s275_` and unset at the
end, as §273 does.

```
section "§275: a directory, link or other non-file at a file mount target inside a sandbox home is repaired before docker run (an empty directory: removed with one warning, never through a link) or refused (the .fatal marker under --start, the client exits 6), naming the sandbox path and how to inspect it; a missing bind source is refused naming it; a regular file or nothing there, and directory mounts, are unchanged (#646)"
```

**Fixtures (all in `$_A6_DIR/<case>`; target paths via `_a6_sandbox <case>`):**

| agent | how the bind is made (host side) | env | target under the sandbox | container dst |
|---|---|---|---|---|
| claude | `<case>/.claude/.credentials.json` = §215's `_A6_CRED` JSON (expiresAt 4102444800000) | `SANDY_AGENT=claude` | `claude/.credentials.json` | `/home/sandy/.claude/.credentials.json` |
| codex | none | `SANDY_AGENT=codex OPENAI_API_KEY=sk-fixture-s275` | `codex/auth.json` | `/home/sandy/.codex/auth.json` |
| opencode | `<case>/.local/share/opencode/auth.json` = `{}` | `SANDY_AGENT=opencode` | `opencode/share/auth.json` | `/home/sandy/.local/share/opencode/auth.json` |
| gemini | `<case>/.gemini/oauth_creds.json` = `{}` | `SANDY_AGENT=gemini` | `gemini/oauth_creds.json` | `/home/sandy/.gemini/oauth_creds.json` |

All four were measured reachable through the stubs (section 2).

**Section-local fakes** (all under `$_A6_DIR`, made in §275):
- `$_A6_DIR/s275-bin/docker`: a wrapper put on `PATH` ahead of the `_fx_a6` stub
  (pass `PATH=$_A6_DIR/s275-bin:$_A6_DIR/bin:$PATH` among `_a6_launch`'s `VAR=value`
  arguments; `env` takes the later `PATH`). When `S275_UNLINK` is set and its
  arguments start with `rm -f sandy-ws-`, it removes each existing file the
  (deliberately unquoted) glob `$S275_UNLINK` matches, appends
  `s275-unlinked <path>` to `$A6_LOG/events.log`, then `exec`s
  `"$S275_A6_BIN/docker" "$@"`. Each case using it sets `TMPDIR` to its own
  `$_A6_DIR/<case>/tmp` (created first), so the glob only ever matches that case's
  file.
- `_s275_bounded` / `_s275_kill_tree`: copies of §273's `_s273_bounded` /
  `_s273_kill_tree`, for the real `--start` client.
- For check (10), the real helper extracted from `sandy` with `sed`, the way §263(c)
  extracts `_sandy_gitdir_check_mounts`: `_sandy_check_file_mount_targets`,
  `_sandy_path_symlink_component`, `_sandy_pin_clean_rel` (each with its
  `/^name() {/,/^}$/p` range) and `_sandy_sq` (a one-line function: extract the
  single line `/^_sandy_sq() /p`). `error`, `warn` and `_sandy_daemon_fatal` are
  defined as in §263(c).

**Checks.** "Proof" says whether it is against the real launcher (with stubbed
`docker`) or a fake.

| # | Case | Asserts | Criterion | Proof |
|---|---|---|---|---|
| 275(1a–1d) | claude / codex / opencode / gemini, an **empty directory** at the target | rc 0; the agent run (`_a6_agent_args`) has a `-v` whose value ends in `:<dst>`, `:<dst>:ro` or `:<dst>:rw`; the target no longer exists (`! -e && ! -L`); **exactly one** output line contains `Removed an empty directory at <target>`; no `Cannot mount a file` | Empty directory removed with one warn, launch proceeds | real launcher, stub docker |
| 275(2a–2d) | each agent, a **non-empty directory** (holding `keep`) | rc 1; no agent run; output contains `Cannot mount a file at <dst>`, the target path, `ls -la` and `Nothing was started.`; `<target>/keep` still exists | Non-empty directory refused before `docker run`, naming the sandbox path and the inspect command | real launcher |
| 275(3a) | claude, target is a **link to an empty directory** `$_A6_DIR/s275-linkdst` | rc 1; no agent run; output names the target path and `symbolic link`; the link is still a link; `s275-linkdst` still exists | Link refused, the removal never follows a link | real launcher |
| 275(3b) | opencode, target is a **link to a regular file** holding `secret` | rc 1; no agent run; `symbolic link` named; link intact; the file still reads `secret` | Link refused | real launcher |
| 275(4) | claude, a **FIFO** at the target (`mkfifo`) | rc 1; no agent run; output names the target and `not a regular file`; still `-p` | Anything else not a regular file is refused | real launcher |
| 275(5a) | claude, a **regular file** holding `keep` at the target | rc 0; agent run with the bind; content still `keep`; no output line contains the target path; no `Removed an empty directory`, no `Cannot mount a file` | Unchanged: a regular file gives no new output | real launcher |
| 275(5b) | codex, **nothing** at the target | as 5a (absent stays absent, apart from what the stub never creates) | Unchanged: absent gives no new output | real launcher |
| 275(5c) | claude with a host `<case>/.claude/hooks/h.sh` and a **non-empty directory** `claude/hooks/x` in the sandbox | rc 0; the agent run has `-v <case>/.claude/hooks:/home/sandy/.claude/hooks:ro`; `claude/hooks/x` still exists; no `Cannot mount a file`, no `Removed an empty directory` | (own) A directory bind into a sandbox home is untouched | real launcher |
| 275(6) | codex, a non-empty directory, under the **`--start` supervisor** (`SANDY_DAEMON_SUPERVISOR=1 SANDY_DAEMON_LOG=<case>/dlog A6_TERM_ON_DETACH=1 -- --start --workspace <ws>`, stdin `/dev/null`) | rc 1; `<case>/dlog.fatal` exists; no agent run; the refusal names the target | `.fatal` under `--start` | real launcher as supervisor |
| 275(7) | codex, a non-empty directory, the **real `--start` client** (`_s275_bounded 60 … -- --start --workspace <ws>`) | rc `6` (not `hung-60s`); output contains `Cannot mount a file at` and `refused before it could become ready`; no agent run recorded | Client exit 6 | real client and supervisor, stub docker |
| 275(8a) | codex, the **source removed** by the wrapper (`S275_UNLINK='<case>/tmp/sandy-codex-cred.*/auth.json'`) | `events.log` has an `s275-unlinked` line (the fake ran); rc 1; no agent run; output contains `missing or not a regular file`, `sandy-codex-cred.` and `/home/sandy/.codex/auth.json` | Missing bind source is an error naming it | real launcher; the missing file is faked |
| 275(8b) | claude, same with `sandy-cred.*/.credentials.json` | as 8a, with `/home/sandy/.claude/.credentials.json` | Missing bind source (the rw bind) | real launcher; faked removal |
| 275(9) | `SANDY_AGENT=claude,codex` with `OPENAI_API_KEY` and the claude host credential, **empty directories at both** targets | rc 0; both targets gone; two `Removed an empty directory` lines, one per path; the agent run has both binds | (own) Every bind is checked, not only the first | real launcher |
| 275(10) | the extracted helper, with `SANDBOX_DIR=$D/sb`, `RUN_FLAGS=(-v "$D/sb/a:/home/sandy/.a" -v "$D/src:/home/sandy/.a/sub/f:ro")`, `$D/src` a regular file, `$D/sb/a/sub` → `$D/elsewhere` (a link), `$D/elsewhere/f` an empty directory | the helper exits non-zero; its output names `$D/sb/a/sub` as a `symbolic link`; `$D/elsewhere/f` still exists. Control in the same check: with `sub` a real directory holding an empty `f`, the helper returns 0 and `f` is gone (proves the probe ran) | (own) The walk checks every component from the anchor, not only the last | real function, synthetic argv |

Every check message names its mutation, as §273 does. Background cases (1)–(6),
(8) and (9) go through `_a6_bg`; (7) is bounded in the foreground, like §273(1d).

**Mutations** (on a scratch copy of the tree, never this checkout; run
`--sections '§275'` there):

| Mutation in the copy of `sandy` | Must fail |
|---|---|
| M1 the `_sandy_check_file_mount_targets` call deleted | 1a–1d, 2a–2d, 3a, 3b, 4, 6, 7, 8a, 8b, 9 |
| M2 `rmdir` replaced by `false` (an empty dir refused) | 1a–1d, 9 |
| M3 `rmdir -- "$T"` replaced by `rm -rf -- "$T"` | 2a–2d (`keep` gone, rc 0) |
| M4 the `_sandy_path_symlink_component` test removed | 3a and 3b (message lacks `symbolic link`), 10 (`elsewhere/f` removed through the link) |
| M5 the source test removed | 8a, 8b |
| M6 `_sandy_daemon_fatal` removed from the helper | 6, 7 (`hung-60s`) |
| M7 the directory-source skip removed | 5c |
| M8 the walk passed `"$T"` with the anchor one level too high (`$SANDBOX_DIR` instead of `A_src`) | none expected: say so in the verify report (anchoring is only observable when a link sits between the two, which no fixture plants) |
| M9 longest-anchor selection replaced by first match | none expected today (no nested anchors): note it, do not add a test for an impossible argv |

## 7. Verification

```sh
# focused
bash test/run-tests.sh --only host --sections '§275,§273,§215,§263,§89'
# portability lint (also run by §89)
bash test/lint-bash32.sh
# the gate, once, at the end
bash test/run-tests.sh --host-only
```

Also:
- Confirm §40's two literal greps of the credential `RUN_FLAGS+=` lines still pass
  (they are in the host group).
- `grep -n '_sandy_check_file_mount_targets' sandy` shows one definition and one
  call. The call sits after `_sandy_gitdir_check_mounts` and before
  `_sandy_protected_hash_snapshot "$SANDBOX_DIR/.protected-existed-at-launch"`.
- Run the mutations M1–M7 on a scratch copy (copy the tree to the scratch directory,
  edit `sandy` there, `bash test/run-tests.sh --only host --sections '§275'` in the
  copy). Each listed check must fail. Confirm the §275 TIMING line in
  `.test_output/latest/host.log` stays in the range of §273's.
- Read the SPEC E.11g text against the code: anchors, the walk, the order, the
  messages.

**Unverified here (for the operator's Mac run):** §275 on macOS (BSD `rmdir`
on a link, `mkfifo`, and `TMPDIR` under `/var/folders` reached through `/var` →
`/private/var`, which the `-L` test on the last component must not trip). A real
Docker Desktop launch with an empty directory planted at
`~/.sandy/sandboxes/<name>/claude/.credentials.json`: it should warn and start. With
a non-empty one, `sandy --start` should exit 6 with the new message instead of
Docker's raw error.

## 8. Deviations

1. **"Unshared" temp files are not detected.** The brief: "so a missing or unshared
   temp file is reported by sandy". The host sees an unshared file as an ordinary
   file. Only Docker Desktop's VM knows, so the source check catches missing and
   wrong-type sources only. Detecting sharing would need a Docker Desktop settings
   probe, a new dependency on its private config format. Not taken.
2. **Directory binds into sandbox homes are left as they are** (the hooks mount).
   The brief scopes the step to `-v <file>:<path>`. Proved unchanged by 275(5c).
3. **A symlink bind source is refused** as "not a regular file" (a choice the brief
   leaves open). Sandy never makes one.
4. **The Gemini bind is tested**, as the brief allows "if its bind is reachable
   without the real agent". It is (measured, section 2).
5. **A link at the target is refused, not removed**, as the issue proposes. That
   differs from Codex's own `auth.json` handling (#368), which removes a planted
   link with a warning before any bind exists. That handling is unchanged and runs
   first.

## 9. Out of scope

- **Directory binds into a sandbox home** (`~/.claude/hooks`). A regular file at
  `$SANDBOX_DIR/claude/hooks` would break the launch with a host hooks directory.
  Recommend an issue: extend the same helper to directory binds (target must be
  absent or a link-free directory).
- **Codex `-s` on a directory** (`load_codex_credentials`, `sandy:26012`, and step
  04's refusal at `sandy:26028`). In oauth/auto mode with no key, a directory at
  `codex/auth.json` counts as a sandbox login, so the launch starts and codex fails
  inside. No bind is involved. Recommend an issue: use `[ -f … ] && [ ! -L … ] &&
  [ -s … ]` there.
- Any change to how the credential temp files are made, or to Docker Desktop file
  sharing.
- The `--doctor` report: it could list leftover directories at these targets. Not
  asked for.

## Operator answers (2026-12-08)

- **The narrowed criterion is accepted.** The check reports a mount source that is missing or is not a regular file. A file that is not shared (macOS file sharing) can't be detected from the host side: it looks like an ordinary file there. That case is documented as undetectable and left to Docker's own error. The rest of the plan is unchanged.

## Orchestrator additions

- Policy points 2–4 in the plan are approved as written:
  - directory mounts into a sandbox home are left alone;
  - a mount source that is a link is refused;
  - a link at the target is refused, not removed.
- Clarified after verify round 1 (2026-12-08): 'a mount source that is a link is refused' applies to file binds only; a bind whose source resolves to a directory, including through a link (e.g. a stow-managed ~/.claude/hooks), is left alone.

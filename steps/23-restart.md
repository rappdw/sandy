# Step 23: `sandy --restart --workspace P`: restart one daemon session with its recorded agent (#730)

Part of #702 (item 7). Closes #730 (`Fixes #730`, `Part of #702`, per PLAN.md's
table). Ships in **2.16.0** (D23); new prose carries `(2.16.0, #730)`.

**No operator decision is changed by this plan.** D26, D27 and D28 are carried out as
written. Five questions the brief, the issue and D28 leave open are in section 5
("Questions for the operator"), each with a recommendation; the plan is written for
the recommended answer to each. One ordering detail departs from the brief's wording
(the workspace is judged before the build, not after it; both still come before any
stop): see Deviations D-1. **No existing check is edited.** No patch file is needed.

The `--update-sessions` half of D28 ("`--update-sessions`' restarts use the recorded
agent too") already shipped in step 22 (`--start --agent <recorded>`, guarded by
§297(9)). This step changes nothing there; §297 is in the focused run to show it
still holds.

## 1. Outcome

`sandy --restart [--workspace P] [--json]` is a new daemon-family command (a fast-path
block, like `--stop-all` and `--provision`). It finds the daemon container of the
workspace (none: exit `4`), reads the agent selection that container recorded at
launch, judges the workspace (#636), builds the session's images through one
`--build-only --agent <recorded>` child (step 20's locks), checks the stored
approvals with the same recorded `--agent` (never answering a gate), and only then
runs `sandy --stop` and `sandy --start --agent <recorded>` for it. It never checks
whether the session is busy (D27). Every outcome ends with exactly one final stderr
line from D28 and the exit code D28 gives; under `--json` stdout carries one D26
document with one object, `result` one of `restarted`, `no_session`, `refused`,
`failed`. A refusal before the stop leaves the session running and exits `6`. All
other output goes to stderr. `--restart` is listed in `cli_flags` (sub_options
`["--json","--workspace"]`), `--help`, SPECIFICATION.md, SPEC_INTROSPECTION.md,
`docs/guide/daemon.md` (which also says what a stop loses and that a caller must ask
the agent first) and `docs/guide/configuration.md`.

## 2. Findings

Checked against the tree at `1c3c2f4` (branch `step-23-restart`).

**F1. The pieces step 22 left, and where they are.**
- `_sandy_session_recorded_agents SESSION LAUNCH_ID VAR` (`sandy` ≈ 6694) sets VAR to
  the comma-joined set in spawn order, or `""` with `_SANDY_RA_WHY` naming the cause
  (`no sandy.launch_id label`, `unusable launch label`, `unusable session label`,
  `no marker copy for launch <id>`, `the marker records no valid agent list`). It
  reads only the per-launch marker copy, never the sandbox-level marker.
- `_sandy_agents_image AGENTS VAR` (≈ 6739): set → agent image, `sandy-full` for 2+.
- `_sandy_build_report ROLE IMAGE STATE REASON` (≈ 23955): the `--build-only` child
  appends `ROLE<TAB>IMAGE<TAB>STATE<TAB>REASON` to the absolute path in
  `_SANDY_UPD_BUILD_REPORT` when it is an existing regular non-link file and the run
  is `--build-only`. States: `checking`, `built`, `current`, `held_back`, `failed`.
  A required build that fails writes `failed` and then the child exits 1; a base or
  proxy `docker build` that fails ends the child through `set -e` after a
  `checking` line.
- The `--json` redirect of step 22 (≈ 14544, `exec 3>&1 1>&2`) is in the **main**
  parse, which a fast path never reaches; `--restart` does its own (section 4.4).
- `_upd_derive` (the report reader) is a function defined **inside** the
  `--update-sessions` dispatcher and works on that dispatcher's arrays. It cannot be
  called from elsewhere. A small top-level reader is needed (section 4.2); its
  validation rules are copied from `_upd_derive` so both read a report the same way.

**F2. The stored-approval check must be judged with the recorded `--agent`.** Ran
here (scratch workspace with `.sandy/config` = `SANDY_AGENT=codex` and a
`.sandy/Dockerfile`, isolated `HOME`/`SANDY_HOME`, a logging `docker` stub that was
never called):
- `sandy --approvals --workspace W` → exit 2, `unresolved:["passive_privileged","dockerfile"]`,
  with the passive-privileged gate pending on key `SANDY_AGENT`;
- the report pass with `--agent claude`
  (`cd W && SANDY_APPROVE_ONLY=1 SANDY_APPROVE_REPORT=<f> bash sandy --agent claude`)
  → `passive_privileged not_applicable`, `symlinks not_applicable`, `dockerfile pending`.

So `--approvals` as it stands (no `--agent`) judges a **different** set than the
`--start --agent <recorded>` that follows, which is exactly the 2.9.0 bug the
`--start` pre-pass comment describes ("a pass without it would approve a different
KEY=VALUE set than the supervisor hashes"). `--restart` therefore cannot spawn
`sandy --approvals`; it runs the same report pass with `--agent <recorded>`. That
needs the body of `_sandy_emit_approvals` (≈ 9787) split into a judge helper that
takes the agent (section 4.2), with `--approvals`' output unchanged (§183, §260,
§268(16) pin it). Adding `--agent` to `--approvals` itself was considered and
rejected: it changes a published sub-option list for an internal need.
The report honours `SANDY_AUTO_APPROVE_PRIVILEGED=1` (`approved`, `approved_by`
`auto_approve`) for the config-key and Dockerfile gates, as `--start` would; the
gitdir approval (#598) is reported inside the `symlinks` gate (§260(2e)), so it is
covered.

**F3. The `--build-only` child.** `sandy` ≈ 24649: `--build-only` exits after
Phase 2 (the agent image), before the skills and project phases and before the
symlink scan (≈ 29951), so a workspace with a new escaping link does not make the
build fail. The #636 judge (≈ 19265) refuses `--build-only` (exit 1) for a refused
workspace, which is why the workspace is judged first (D-1). Under `</dev/null` the
passive-privileged gate fails closed by dropping keys and the build proceeds (the
`--update-sessions` child relies on the same, ≈ 20480 comment).

**F4. `--stop` and `--start` codes and behaviour** (≈ 19461-19870, 19949-20105):
`--stop` exits `0` stopped, `4` no session, `5` teardown failed; with a live
supervisor it waits up to 15 s, and can exit `0` with a warning while the supervisor
is still finishing, in which case "a `--start` of this workspace finds the workspace
locked" (the lock is `$SANDY_HOME/sandboxes/.<session>.lock`, state readable with
`_sandy_lock_state` ≈ 7828: `live`/`stale`/`unknown`). `--start` exits `0` ready,
`1`, `6`, `7`, `8`, `9`; its TTY approval pre-pass runs only when `[ -t 0 ] && [ -t 2 ]`,
so a `--start` child with `</dev/null` answers nothing and uses the stored
approvals. It resumes the conversation unless `--new` is passed. `--start` does not
set `sandy.updated_at` unless `SANDY_UPDATE_RESTART=1` is in its environment.

**F5. Labels.** The daemon container carries `sandy.daemon=true`,
`sandy.workspace_path` (canonical, `pwd -P` + firmlink fold), `sandy.session` (the
sandbox name, which `_sandy_slug_for` ≈ 10989 computes from the canonical path),
`sandy.daemon_pid`, `sandy.launch_id` (2.14.0). One
`docker ps --filter label=sandy.daemon=true --filter "label=sandy.workspace_path=$WD" --format '{{.ID}}|{{.Label "sandy.session"}}|{{.Label "sandy.launch_id"}}'`
gives all three needed fields (the same Go-template form `_sandy_update_enum_sessions`
uses; not checkable against a real daemon here).

**F6. Where the fast path can sit.** It needs `SANDY_SELF` (1518), `info`/`warn`/
`error`, `_sandy_firmlink_fold` (478), `_sandy_workspace_judge` (3885),
`_sandy_session_recorded_agents`, `_json_escape_v`/`_sandy_json_str`, the approvals
judge (≈ 9787), `_sandy_lock_state` (7828) and `_sandy_slug_for` (10989). The first
place after all of them that is still before the main parse is right after the
`--provision` block's closing `fi` (≈ 14158) and before `# --- Help ---`.

**F7. §91 extracts a fast path's sub-options mechanically** (run-tests.sh ≈ 6871-7030):
from `if [[ "${1:-}" == "--restart" ]]` to the first line that is exactly `fi`, it
collects the `--x)` / `--x=*)` case labels and `= "--x"` tests in the block, plus the
case labels of any function the block calls with `"$@"`. So a block that does
`shift; _sandy_restart "$@"` with `--workspace)`, `--workspace=*)` and `--json)`
labels in `_sandy_restart` yields exactly `{--json, --workspace}`, which §91(13)
compares with the `cli_flags` entry. No other `--x)` label may appear in that function,
and no `--x)` label or `= "--x"` test in the block. **The block must end with its own
`fi` alone on a line at column 0**: written on one line, the extractor would run on to
the next such `fi`, past the `--help` block, whose `== "--help"` test it would then
count as a sub-option of `--restart`. So:
```bash
if [[ "${1:-}" == "--restart" ]]; then
    shift
    _sandy_restart "$@"
fi
``` §91(1) needs `--restart` in `cli_flags`; §91(7)/(11)
need a left-column `  --restart` entry in `--help`; `--json` and `--workspace` are
already known tokens (`_S91_SUBOPT` has `--json`), so no allowlist edit. §119 needs a
`--restart` row in `docs/guide/configuration.md`.

**F8. Test plumbing that exists.** §297(9) (run-tests.sh ≈ 46060) shows how to observe
a restart's `--start` without the client's 600 s loop: the dispatcher's `$0` is a shim
(`. "$REAL" "$@"` keeps `$0` = the shim, so `SANDY_SELF` is the shim), the shim records
`--stop`, and runs `--start` as the supervisor pass
(`SANDY_DAEMON_SUPERVISOR=1 bash "$REAL" "$@"`) behind `_fx_a6`'s `docker` stub with
`A6_TERM_ON_DETACH=1`, which ends it at the agent's `docker run -d`, leaving the run's
argv in `runs/*.args`. The suite exports `SANDY_AUTO_APPROVE_PRIVILEGED=1` globally
(run-tests.sh line 29), so a pending-approval case must strip `SANDY_*` and not set it.
`_sleep_stub` replaces `sleep` for poll loops.

**F9. Consumer boundary.** The docs must say "a caller" or "an orchestrator", never
name a consumer or its protocol (CLAUDE.md, §174). Provenance (#702, #730) is fine.

Dead ends for the implementer:
- Do not spawn `sandy --approvals` for the check (F2).
- Do not call `_upd_derive` or anything else defined inside the `--update-sessions`
  dispatcher; it does not exist outside that block.
- Do not read the sandbox-level `sandy-session.json` for the agent (it is the last
  launch's); `_sandy_session_recorded_agents` already reads the right copy.
- Do not set `SANDY_UPDATE_RESTART` on the `--start` child (that label means "restarted
  for an image update").
- Do not give the `--start` child the caller's stdin: `</dev/null` is what makes it
  answer nothing.
- Do not add any activity, idle or tmux probe (D27).

Not checkable here (Platform caveats): a real Docker daemon (the `docker ps` format,
a real stop/start cycle, a real build), a real agent login, and macOS. Planned from the
code and the stubs; listed for the operator's host run in section 7.

## 3. Files

| File | Change |
|---|---|
| `sandy` | (a) Split `_sandy_emit_approvals` (≈ 9787): new `_sandy_approvals_collect WD AGENTS` defined just above it holds the report pass and the read of the report; `_sandy_emit_approvals` keeps its argument parsing, the #636 refusal and the JSON emit, and calls the helper with `""` (output byte-identical). (b) New top-level `_sandy_build_report_failure` and `_sandy_restart`, then the fast-path block `if [[ "${1:-}" == "--restart" ]]; then shift; _sandy_restart "$@"; fi`, all placed right after the `--provision` block's `fi` (≈ 14158), before `# --- Help ---`. (c) `cli_flags`: a `--restart` entry right after `--stop` (≈ 7577); the `--workspace` entry's "Honored by" list gains `--restart`. (d) `--help`: a `  --restart` entry after `  --stop` in "Daemon sessions"; the `--workspace` entry's list gains `--restart`. (e) The comment above `_sandy_build_report` names `--restart` as a second reader. |
| `test/run-tests.sh` | New section **§298** (next free number, D7) at the end, before `# BEGIN SUMMARY`. No existing check is edited. |
| `SPECIFICATION.md` | §1 "Daemon Flags": a `--restart [--workspace PATH] [--json]` row after `--stop` (order of work, refusals, exit codes, the final line, `--json` by reference to SPEC_INTROSPECTION.md, no busy check, the lock wait, `_SANDY_RESTART_LOCK_WAIT_S` as a private test variable). The `--update-sessions` row's sentence about `_SANDY_UPD_BUILD_REPORT` ("set only by the orchestrator on its child") gains "and by `--restart` on its `--build-only` child". The labels paragraph (≈ 390): `sandy.launch_id`'s marker copy is also read by `--restart`. |
| `SPEC_INTROSPECTION.md` | New `### --restart --json (2.16.0, #730)` after `### --update-sessions --json`. In "Daemon exit codes", one paragraph on `--restart`'s codes. A `Schema versioning` bullet **`2.16.0 (#730)`**: additive, `schema_version` stays `4`; new `cli_flags` entry `--restart` with `sub_options` `["--json","--workspace"]`; `sandy --restart --json` is a new output. |
| `docs/guide/daemon.md` | New subsection `### Restarting a session (--restart, 2.16.0)` after the exit-codes paragraph of "Daemon mode": what it does in order, the recorded agent, the exit codes and final lines, `--json` with an example, and the D27 paragraph: a stop loses everything outside the bind mounts (the container's `/tmp`, anything in `$HOME` outside the mounted directories, running processes and unsaved buffers), sandy does not check whether the agent is busy, and a caller must ask the agent to save its work before calling it. The exit-codes paragraph gains `--restart`'s codes. |
| `docs/guide/configuration.md` | A `--restart` row after `--stop` (line 123); the `--workspace` row (line 111) gains `--restart`; a `--restart` exit codes paragraph after the `--start` one (line 145). |

No generated file changes: no config key is added (`_SANDY_RESTART_LOCK_WAIT_S` is a
private env-only test variable like `_SANDY_BUILD_LOCK_WAIT_S`, with no metadata row),
and `regen-config-docs.sh` does not read `cli_flags`. The implementer runs the three
`test/regen-*.sh --check` to confirm. CLAUDE.md is not changed.

## 4. Interfaces

### 4.1 Command, flags, exit codes, final line

```
sandy --restart [--workspace PATH | --workspace=PATH] [--json]
```
- `--workspace` default: the current directory. Anything else (an unknown argument,
  `--workspace` with no value or an empty one) → `error "--restart: ..."`, exit `1`,
  no `restart:` line, no document (Question 5).
- No reachable Docker (`command -v docker` and `docker ps >/dev/null 2>&1`) →
  `error "--restart requires a reachable Docker daemon."`, exit `1`, no line, no
  document.

Exit codes and the final stderr line, exactly (D28). The line is written with
`printf 'restart: %s\n' "$reason" >&2`: no `[sandy]` prefix, no colour, and nothing is
written to stderr after it.

| Outcome | Exit | Final line | JSON `result` |
|---|---|---|---|
| stopped and started | `0` | `restart: restarted` | `restarted` |
| no daemon container for the workspace | `4` | `restart: no session for <P>` | `no_session` |
| refused before stopping (session left running) | `6` | `restart: refused before stopping (<cause>)` | `refused` |
| `--stop` exited N ≠ 0 (`--start` not run) | N | `restart: stop failed (exit N)` | `failed` |
| `--start` exited N ≠ 0 | N | `restart: start failed (exit N): <cause>` | `failed` |

`<P>`: the canonical workspace path (`pwd -P`, firmlink-folded) when the directory
exists, else the argument as given (trailing `/` removed, except for `/`), through
`_sandy_term_text`.

Refusal causes (D28 shows `approval pending: dockerfile`):
- `workspace missing` — the path is not a directory but a daemon container is
  labelled with it;
- `workspace refused: <_SANDY_WSJ_WHY>` — #636;
- `image build failed: <image>: <reason>` — the `--build-only` child exited non-zero
  (section 4.2; Question 1);
- `approvals could not be checked: <error>` — the report pass gave no complete report;
- `approval pending: <list>` — every unresolved gate in report order
  (`passive_privileged`, `symlinks`, `dockerfile`), `<gate>` when its status is
  `pending`, `<gate> (changed)` or `<gate> (refused)` otherwise, joined by `, `.

`--start` causes (wording for people, not a contract; the exit code is):
`1` `the launch failed`, `6` `refused at launch`, `7` `the container is crash-looping`,
`8` `the session did not become attachable in time`, `9` `a named Claude session did
not come up; the container is left running`, other `unexpected exit`. Before the final
line, for every code except `9`, one `error` line:
`The session is stopped. Start it with: sandy --start --workspace <%q of WD>`.

### 4.2 Helpers (new)

```bash
# Runs the launch's own approval report pass for canonical workspace WD, as a
# launch with --agent AGENTS would judge it (no --agent when AGENTS is ""),
# stdin </dev/null, its stdout and stderr discarded. Sets:
#   _SANDY_APV_ERR        "" when the report is complete, else the cause
#   _SANDY_APV_SB         the sandbox name the pass reported ("" if none)
#   _SANDY_APV_GATES      the gate objects, comma-joined JSON
#   _SANDY_APV_UNRESOLVED newline-joined gate names (pending/changed/refused)
#   _SANDY_APV_UNRES_ST   newline-joined "<gate> <status>" for the same gates
# Always returns 0. Writes nothing but its own mktemp report file, removed.
_sandy_approvals_collect WD AGENTS
```
Body = today's `_sandy_emit_approvals` from the `mktemp` of `rep` through the
`done_seen`/`ngates` test, with the re-exec line gaining `${2:+--agent "$2"}` after
`"$self"`, and the error texts unchanged (`could not create a temporary file for the
report`, `the launch path stopped before reaching the approval gates (exit $rc); run
sandy in this workspace to see why`). The `self` pinning (`case "$self" in */*) ...`)
moves with it. `_sandy_emit_approvals` keeps `local` parsing of `--workspace`, the
`wd` resolution, the #636 `case`, then `[ -n "$err" ] || { _sandy_approvals_collect "$wd" ""; err="$_SANDY_APV_ERR"; sb=...; gates=...; unresolved=...; }`,
then its emit unchanged. No `--x)` case label in `_sandy_approvals_collect`.

```bash
# Reads a --build-only child's report (the _sandy_build_report format) after
# the child exited RC. Sets VAR to "" when RC is 0, else to the refusal cause
# without its "image build failed: " prefix:
#   the first role (base, proxy, agent) whose last valid line is failed:
#       "<image>: <reason>"
#   else the first whose last valid line is checking:
#       "<image>: sandy --build-only exited <RC>"
#   else: "sandy --build-only exited <RC> before checking any image"
# Sets _SANDY_BRF_HELD to newline-joined "<image>: <reason>" for each role whose
# last line is held_back (whatever RC). Valid line: role in base|proxy|agent,
# image matching [A-Za-z0-9][A-Za-z0-9._-]*, state in checking|built|current|
# held_back|failed (the rules _upd_derive applies). Malformed lines are skipped.
# Text through _sandy_term_text, cut to 300 bytes. Only a regular, non-link file
# is read. Always returns 0.
_sandy_build_report_failure FILE RC VAR
```

```bash
# The --restart command. Never returns: every path ends in exit.
_sandy_restart "$@"
```
Private test variable: `_SANDY_RESTART_LOCK_WAIT_S` (digits; anything else or unset →
`30`), read from the environment only.

### 4.3 The document (`--json` only)

One line on stdout, written last, nothing else on stdout:

```json
{"schema_version":4,"results":[{"session":"web-1a2b3c4d","workspace":"/home/u/web","result":"restarted","reason":"restarted"}]}
```
- Keys in that order; exactly one element.
- `session`: the container's `sandy.session` label; when there is no container (or the
  label is empty) the sandbox name `_sandy_slug_for` gives for the canonical path;
  `null` only when the workspace does not exist and no container names it (unknown).
- `workspace`: `<P>` above (never null).
- `result` ∈ `restarted`, `no_session`, `refused`, `failed`.
- `reason`: the final line without its `restart: ` prefix (printable ASCII).
- Strings through `_sandy_json_str` (drops control bytes, escapes), `schema_version`
  from `$SANDY_SCHEMA_VERSION`.

### 4.4 Order of work inside `_sandy_restart`

0. Parse arguments (`--workspace`, `--workspace=`, `--json`; else error, exit 1).
   Then `exec 3>&1 1>&2` (always: Question 4). Children get `3>&-`.
1. Docker reachable, else exit 1 (4.1).
2. Resolve: `P` given or `$(pwd)`. If `[ -d "$P" ]`: `WD="$(cd "$P" && pwd -P)"`,
   `_sandy_firmlink_fold WD`; else `WD` = `P` minus trailing `/`, and `missing=1`.
3. Find the session: the `docker ps` of F5 with `WD`, first line, split on `|` into
   `cid`, `sess`, `lid`. Empty → end `no_session` (exit 4). (A missing directory with
   no container is `no_session` too.)
4. `missing=1` → end `refused`, cause `workspace missing`.
5. `_sandy_workspace_judge "$WD"`; a verdict → end `refused`,
   `workspace refused: $_SANDY_WSJ_WHY`.
6. Recorded agent: `_sandy_session_recorded_agents "$sess" "$lid" agents`. Empty →
   `warn "No recorded agent selection for this session ($_SANDY_RA_WHY); restarting it with its workspace config's agent."`
   and no `--agent` anywhere below (Question 2). Else
   `info "Restarting $sess with the agents it was started with: $agents"`.
7. Build: `tmp="$(mktemp -d)"` (`chmod 700`), `rep="$tmp/build.report"`, `: > "$rep"`;
   `( cd "$WD" && _SANDY_UPD_BUILD_REPORT="$rep" "$SANDY_SELF" --build-only ${agents:+--agent "$agents"} 3>&- ) </dev/null || brc=$?`
   (output streams to stderr). `_sandy_build_report_failure "$rep" "$brc" why`; each
   `_SANDY_BRF_HELD` line → `warn "Kept the existing image: <line>"`. `why` non-empty
   → end `refused`, `image build failed: $why`.
8. Approvals: `_sandy_approvals_collect "$WD" "$agents"`. `_SANDY_APV_ERR` → end
   `refused`, `approvals could not be checked: <err>`. Unresolved → end `refused`,
   `approval pending: <list>` (4.1).
9. Stop: `"$SANDY_SELF" --stop --workspace "$WD" </dev/null 3>&- || src=$?`; `src ≠ 0`
   → end `failed`, `stop failed (exit $src)`, exit `src`.
10. Lock wait: `lock="$SANDY_HOME/sandboxes/.$sess.lock"` (session from the label, else
    the slug); while `_sandy_lock_state "$lock"` gives `live` and
    `SECONDS < start + wait`: `sleep 1`. Still `live` at the end →
    `warn "The workspace lock is still held by pid $_SANDY_LOCK_PID after ${wait}s; starting anyway."`
    Proceed in every case.
11. Start: `"$SANDY_SELF" --start --workspace "$WD" ${agents:+--agent "$agents"} </dev/null 3>&- || trc=$?`.
    `trc ≠ 0` → the hint line (4.1), end `failed`, `start failed (exit $trc): <cause>`,
    exit `trc`. Else end `restarted`, exit 0.

"End" = remove `tmp` if set, print the final line, under `--json` print the document to
fd 3, `exit` with the code. One end function; nothing prints after it.

## 5. Behaviour and edge cases

- **Nothing before step 9 changes a running session.** The build only writes images and
  hash files (a running container keeps its image); the approval pass in report mode
  writes nothing but its temp file (§183 pins "grants nothing, writes nothing"). A
  refusal at any of steps 4-8 leaves the container exactly as it was: exit `6`.
- **Never answers a gate.** Every child gets `</dev/null`; the approval pass runs in
  report mode. `SANDY_AUTO_APPROVE_PRIVILEGED` set by the caller is honoured by the
  report and by the `--start` it predicts, the same way (D7); `--restart` never sets
  it.
- **The check judges what the start will run.** The report pass, the build child and
  the start all get the same `--agent <recorded>` (F2).
- **No busy check (D27).** No `docker exec`, no tmux probe, no activity read, no
  `--force`, no `busy` result.
- **Unsupervised containers** (after a reboot) are handled by `--stop`'s direct teardown;
  `--restart` does nothing special (step 25 relies on this).
- **`--stop` returning `4`** (the session ended between steps 3 and 9) is
  `stop failed (exit 4)`, exit `4`, `failed`, as D28 says ("otherwise `--stop`'s own
  code"); `--start` is not run.
- **The lock wait** (step 10) closes the case F4 describes, where `--stop` exits `0`
  while the supervisor still holds the workspace lock and an immediate `--start` would
  fail. It waits only on a lock whose holder is alive; a stale or pid-less lock is left
  to the launch's own takeover.
- **Resume**: no `--new` is passed, so the conversation resumes as `--start` does.
  `--remote` and other one-time launch flags are not carried over (as step 22).
- **`sandy.updated_at`** is not set by a `--restart` (only `--update-sessions` sets it).
- **The skills and project images** are not built by step 7 (`--build-only` stops
  before them); `--start` builds them as it always does, after the approval that step 8
  checked.
- **Messages**: every path, workspace and session printed goes through `_sandy_term_text`
  (or `%q` in a command hint); the build log streams as the child prints it.
- **Concurrency**: two `--restart`s of one workspace at once are not serialised beyond
  what `--stop`/`--start` already do. Out of scope.
- **Portability**: host-side bash 5 with BSD userland: `mktemp -d`, `chmod`, `read`,
  `printf -v`, parameter expansion, `SECONDS`; no `timeout`, `grep -P`, `sed -i`,
  `realpath`, `date -d`. No apostrophe in a comment inside a multi-line `$( )`.
  §89 (`test/lint-bash32.sh`) must stay clean.

### Questions for the operator

Each is planned for the recommendation. None changes a Decisions row.

1. **A build failure before the stop.** D28 says "builds first" but lists no outcome for
   a failed build. (a) A failed `--build-only` child (a required build: no image, a base
   or proxy build failure, the build lock's wait ran out) refuses before stopping:
   exit `6`, `restart: refused before stopping (image build failed: <image>: <reason>)`,
   the session left running; a held-back optional rebuild (an image is kept) goes on with
   a warning. (b) Go on and stop anyway; the `--start` then fails on the same build and
   the session is down. (c) A new exit code. (a) keeps D28's promise that nothing that
   can be checked first is found out after the stop, and uses D28's own refusal line;
   (b) turns a known failure into downtime; (c) adds a code D28 did not list.
   **Recommend (a)**, confidence high. Reversing: one branch in step 7 and two §298
   checks; nothing merged depends on it (step 25 reads `refused`).
2. **No recorded agent selection** (a container from sandy older than 2.14.0, or an
   unreadable marker copy). (a) Restart with the workspace config's agent and a warning
   naming the cause, as the operator confirmed for `--update-sessions` in step 22
   (its Question 3). (b) Refuse before stopping (exit `6`, `agent selection unknown`).
   (a) keeps old sessions restartable and is no worse than `--stop` + `--start`;
   (b) never brings a session back as the wrong agent but leaves such sessions
   unrestartable by this command. **Recommend (a)**, confidence medium-high.
   Reversing: one branch in step 6 and one check.
3. **The JSON object's keys.** (a) `{"session","workspace","result","reason"}`:
   `session`/`workspace` are the two keys step 22's operator answer gave each
   `sessions[]` element, so a consumer joins both outputs the same way. (b) Add
   `agents` (the recorded set, or `null`), useful to say what came back but `null` would
   be overloaded for `no_session`. (c) Add `exit_code`, which duplicates the process
   status. **Recommend (a)**, confidence medium. Reversing before 2.16.0 ships: the
   emitter, the docs and a few §298 assertions; after it ships, adding a key is additive
   and removing one bumps `schema_version`.
4. **Where the text goes.** (a) Always stderr (stdout carries only the document under
   `--json`, and nothing otherwise). (b) stderr only under `--json`, stdout otherwise (the
   choice made for `--update-sessions` in step 22, to keep existing pipelines). `--restart`
   is new, so no pipeline depends on it, and D28's contract is a stderr line.
   **Recommend (a)**, confidence medium. Reversing: one line (`exec 3>&1 1>&2` only under
   `--json`), the docs and one assertion.
5. **Failures before the command starts** (an unknown argument, `--workspace` without a
   value, no reachable Docker). (a) An `[sandy] ERROR:` line, exit `1`, no `restart:`
   line, no document, as every command does and as step 22 does for
   `--update-sessions`. (b) Add a sixth final line (`restart: failed (<cause>)`) and a
   document with `result` `failed`. D28 lists five lines and none for these; (b) would
   extend D28's list. **Recommend (a)**, confidence medium-high. Reversing: the argument
   and Docker checks move after the stream setup, plus the docs.

## 6. Tests

All new checks are in **§298**, one self-contained section (its own
`cd "$(mktemp -d)" && pwd -P` fixture directory `_S298_D`, survives `set -euo pipefail`
and the ERR trap, every expected non-zero run captured as `|| rc=$?`, every run in a
subshell that first unsets every inherited `SANDY_*`, `_SANDY_*` and credential variable
as `_s297_run` does, then sets what the case needs; `SANDY_AUTO_APPROVE_PRIVILEGED` is
set to `1` only where a case says so). It calls `_fx_a6` and `_fx_schema` at the top and
ends with `_a6_done`; it uses nothing another section defines and removes its own
directories at the end.

**Fakes, all in `_S298_D`:**
- `bin/docker`, logging every call to `docker.log`: `ps` → for an argument
  `label=sandy.workspace_path=X`, print the rest of each line of `ps.txt` that starts
  with `X|` (lines `X|cid|session|launch_id`; with `-q`, print only the cid); `build -t
  IMG` logged to `builds.log`, exit 17 for images in `failimgs`; `image inspect IMG`
  exit 1 for images in `noimg`, else print `sha256:new-IMG` when `-f` is given;
  `inspect --type container ...` exit 1; `run ... --entrypoint cat ...` print `1.0.0`;
  everything else exit 0 (copy §297's stub and add the `ps` filter).
- `bin/curl` as §297's; `_sleep_stub` for `sleep`.
- `shim` (the run's `$0`, so `SANDY_SELF`): `--restart) . "$S298_REAL" "$@"`;
  `--build-only)` record `build <args>` in `events.log`, then `exec bash "$S298_REAL" "$@"`
  (the **real** build under the stub); `--stop)` record `stop <args>`, exit with the
  content of `stop.rc` (default `0`); `--start)` record `start <args>` and whether the
  workspace lock's pid is alive at that moment (`lock-live` / `lock-free`), then exit
  with `start.rc` if present, else run the **real** supervisor pass behind `_fx_a6`'s
  stubs exactly as §297(9) does (`SANDY_DAEMON_SUPERVISOR=1`, `A6_TERM_ON_DETACH=1`,
  `ANTHROPIC_API_KEY=sk-fixture-a6`) and exit 0; anything else (the approval report
  pass, which carries `SANDY_APPROVE_ONLY=1`) record `approve <args>` and
  `exec bash "$S298_REAL" "$@"` (the **real** report pass).
- Launch-marker fixtures `sh/sandboxes/<sess>/launch/<lid>/sandy-session.json` with
  `"agents": [...]`, written by the test.
- `_s298_run TAG [args after --restart]`: stdout → `TAG.out`, stderr → `TAG.err`, rc in
  `_S298_RC`; `_s298_j FILE EXPR` as `_s297_j` (exactly one line, one JSON object, EXPR
  over `d` and `r = d["results"][0]`); `_s298_last TAG` = the last line of `TAG.err`.

**What is real and what is faked:** the `--restart` code, the approval report pass,
the `--build-only` child and its build locks, and (in T1) the `--start` supervisor's
launch path are real; Docker and curl are stubs everywhere; `--stop`'s and `--start`'s
**exit codes** are the shim's (fakes), except T1 where `--start` reaches the real
supervisor. Nothing here proves anything about a real Docker daemon.

| # | Criterion (brief, or added) | Check | Proof against |
|---|---|---|---|
| T1 | Restarted with the **recorded** agent and resume; exit `0`; final line | §298(1): session `sessR`, marker `["claude"]`, workspace config `SANDY_AGENT=codex`, `SANDY_AUTO_APPROVE_PRIVILEGED=1`, `--json`. rc 0; last stderr line exactly `restart: restarted`; `events.log` order is `build`, `approve`, `stop`, `start`; `build` and `approve` and `start` each carry `--agent claude`; `start` is exactly `start --start --workspace <W> --agent claude` (no `--new`); the real supervisor's agent run (`runs/*.args`) names `sandy-claude-code` and no run names `sandy-codex`; document `r == {"session":"sessR","workspace":W,"result":"restarted","reason":"restarted"}` with keys in that order | real build, real report, real supervisor; stop is a fake |
| T2 | The check is judged with the recorded agent (F2) | §298(2): workspace config `SANDY_AGENT=codex` only (no other gate), no approval file, `SANDY_AUTO_APPROVE_PRIVILEGED` unset, marker `["claude"]`, `start.rc`=0 → rc 0, `restart: restarted` (with `--agent claude` the passive-privileged gate is `not_applicable`; judged without it, it is `pending` and the run would refuse) | real report pass |
| T3 | No session → `4` | §298(3): empty `ps.txt` → rc 4, last line exactly `restart: no session for <W>`, no `build`/`approve`/`stop`/`start` event; document `result` `no_session`, `session` = the slug of W (computed in the test as `_a6_sandbox` does) | stub |
| T4 | Refused, approval pending → `6`, session left running, checked before the stop | §298(4): workspace with `.sandy/Dockerfile`, `SANDY_AUTO_APPROVE_PRIVILEGED` unset, marker `["claude"]` → rc 6, last line exactly `restart: refused before stopping (approval pending: dockerfile)`, events `build` then `approve`, **no** `stop`, **no** `start`; document `refused` | real report pass; stop absence observed on the shim |
| T5 | Refused, workspace refused (#636) → `6` | §298(5): the container labelled with the run's `$HOME` (the fixture's home) → rc 6, last line starts `restart: refused before stopping (workspace refused: it is your home directory`, no `build`/`stop`/`start` event | real judge |
| T6 | Refused, workspace missing → `6` | §298(6): container labelled with `$_S298_D/gone/ws` (no such directory) → rc 6, `restart: refused before stopping (workspace missing)`, no `stop` | stub |
| T7 | Refused, required build failed → `6` (Question 1) | §298(7): `sandy-claude-code` in `noimg` and `failimgs` → rc 6, last line exactly `restart: refused before stopping (image build failed: sandy-claude-code: build failed (docker build exit 17) and no previous image exists)`, no `approve`/`stop`/`start` | real build under stub |
| T8 | Held-back optional rebuild goes on | §298(8): image present, `.build_hash` removed, `sandy-claude-code` in `failimgs`, `start.rc`=0 → rc 0, `restart: restarted`, stderr has `Kept the existing image: sandy-claude-code:` | real build under stub |
| T9 | `--stop` failed → its code, no start | §298(9): `stop.rc`=5 → rc 5, last line exactly `restart: stop failed (exit 5)`, no `start` event; document `failed` | fake stop |
| T10 | `--start` failed → its code and cause | §298(10): `start.rc`=7 → rc 7, last line starts `restart: start failed (exit 7): ` with a non-empty cause, and stderr has `The session is stopped. Start it with: sandy --start --workspace`; document `failed`, `reason` starts `start failed (exit 7): ` | fake start |
| T11 | No recorded agent → config's agent with a warning (Question 2) | §298(11): `ps.txt` row with an empty launch id → stderr has `No recorded agent selection for this session (no sandy.launch_id label)`, `build` and `start` events carry **no** `--agent`, rc 0 (`start.rc`=0) | stub |
| T12 | No busy check (D27) | §298(12): across T1-T11, `docker.log` (the restart's own and its build children's calls) has no line starting `exec`, and no `display`/`has-session` | stub |
| T13 | Stream rule | §298(13): for every run above with `--json`, `TAG.out` is exactly one line, one object, `schema_version == 4`, one result in the closed list with a non-empty printable-ASCII reason equal to the last stderr line minus `restart: `; for T3 and T9 rerun without `--json`, `TAG.out` is empty (Question 4) | stub |
| T14 | Lock wait (added) | §298(14): `stop.rc`=0, `start.rc`=0, a lock dir `sh/sandboxes/.sessR.lock/pid` holding the pid of a real `/bin/sleep 3` the test started (not the stubbed `sleep`), killed by itself after 3 s; `_SANDY_RESTART_LOCK_WAIT_S=20` → `start` event records `lock-free`, rc 0. The test then `KILL`s and `wait`s the sleeper if still alive | stub, real lock state |
| T15 | Usage errors (Question 5) | §298(15): `--restart --bogus` and `--restart --workspace` (no value) → rc 1, `TAG.out` empty, stderr has `[sandy]` and `--restart`, no `restart:` line, `docker.log` empty | real parser |
| T16 | Listed (D24) | §91(1)/(7)/(11)/(13) (unchanged code) now cover `--restart`; §298(16): the `cli_flags` entry from `$_SCHEMA_CACHE` has `sub_options == ["--json","--workspace"]` and a description naming `--json`; the `  --restart` `--help` block (awk from `^  --restart` to the next `^  --`) names `--workspace` and `--json` | real `--help`/`--print-schema` |
| T17 | `--approvals` unchanged by the split | §183, §260, §268(16) pass unedited; §298(17): for the T4 workspace, `sandy --approvals --workspace W` still exits 2 with `unresolved` `["dockerfile"]` | real |
| T18 | `--update-sessions`' restarts use the recorded agent (D28, step 22) | §297(9), unedited | real supervisor |
| T19 | Documents | §298(18): SPEC_INTROSPECTION.md has `--restart --json (2.16.0, #730)` and `(#730):** additive`; SPECIFICATION.md and `docs/guide/daemon.md` name `--restart` and `#730`; `docs/guide/configuration.md` has a `--restart` row (presence only; behaviour is checked above) | docs |

Every check title prints the observed rc and the events seen (as §297 does), so a
vacuous pass is visible. Each run's `events.log`, `docker.log` and `builds.log` are
truncated before it.

Mutations to try (each on a scratch copy of the tree, never this checkout); each must
make the named check fail:
- drop `--agent` from the `--start` child → §298(1);
- drop `--agent` from the approvals call (`_sandy_approvals_collect "$WD" ""`) → §298(2);
- move the `--stop` call before the approvals check → §298(4) (a `stop` event appears);
- move the build after the approvals check → §298(1) (event order);
- treat a held-back build as failed → §298(8);
- proceed to the stop after a failed build → §298(7);
- exit 1 instead of passing `--start`'s code through → §298(10);
- print the final line with `error` (adds `[sandy] `) → §298(1)/(3);
- remove `exec 3>&1 1>&2` → §298(13);
- remove the lock wait → §298(14) (`lock-live`);
- add a `--force` or idle probe (`docker exec ... tmux display`) → §298(12);
- remove `--json` from the `--restart` `sub_options` → §91(13), §298(16).

## 7. Verification

```sh
bash test/run-tests.sh --only host --sections 89,91,92,119,183,260,268,297,298
bash test/regen-config-docs.sh --check && bash test/regen-template.sh --check && bash test/regen-doctor.sh --check
bash test/lint-bash32.sh
bash test/run-tests.sh --host-only     # the gate, once, at the end (600000 ms timeout)
```
Then the mutations in section 6, each on a copy of the tracked tree in the scratch
directory (without `research/` and `images/`, about 10 MB; check `df -h /tmp` first),
running only `--sections 298` (and `91` where named) against the copy. Also read the
diff of `_sandy_emit_approvals` and confirm the emitted document is unchanged
(§183 is the guard).

Unverified here, for the operator's host run (a Docker host, not inside sandy): one
`sandy --start` of a scratch workspace with `--agent codex` where the config names
`claude`, then `sandy --restart --workspace <it> --json`: exit 0, one document,
`sandy --print-state` shows the new container running codex, and `sandy --attach`
shows the conversation resumed; then `touch .sandy/Dockerfile` with a `FROM` line and
`--restart` again: exit 6 with the session still running. macOS: §298's timing under a
loaded Mac (T14's real `/bin/sleep 3`, the real build children); `mktemp -d`
canonicalisation in the fixture.

## 8. Deviations

- **D-1. The workspace is judged before the build.** The brief lists "builds first, then
  checks the stored approvals and the workspace". The `--build-only` child itself refuses
  a #636 workspace (exit 1, F3), so building first would report a refused workspace as a
  build failure. Judging it first changes nothing a session can see (both happen before
  any stop) and gives the right cause. The build still comes before the approvals
  check, as D28 says.
- **D-2. The approval check runs the `--approvals` report pass, not the `--approvals`
  command,** so that it can carry `--agent <recorded>` (F2). The judge is the same code;
  `--approvals`' own output is unchanged.
- **D-3. A lock wait between the stop and the start** (step 10), not in the brief: it
  fixes a failure F4 documents, and is bounded (30 s).
- **D-4. A failed build refuses before the stop** (Question 1): D28 lists no outcome for
  it; this uses D28's refusal line and code.

## 9. Out of scope

- `--stop-all` records (step 24) and `--restore-sessions` (step 25). Step 25's take-over
  is expected to call `sandy --restart --workspace W --json` as a child and read its
  document and exit code; nothing here is shaped for it beyond that contract.
- A busy check, `--force`, a `busy` result, or any report of what a stop lost (D27, #726).
- Carrying `--remote`, `--new` or other one-time launch flags across a restart.
- Serialising two concurrent `--restart`s of one workspace.
- Building skills or project images before the stop.
- A document for failures before the command starts (Question 5).

## Operator answers (2026-12-23)

1. **Question 4: (a), always stderr.** All of `--restart`'s text (progress, warnings, the final `restart:` line) goes to stderr in every mode; stdout carries only the D26 document under `--json` and nothing otherwise.
2. **Questions 1, 2, 3 and 5: as recommended.** (1) A required build failure before the stop refuses with exit 6, `refused before stopping (image build failed: …)`, leaving the session running; a held-back optional rebuild proceeds with a warning. (2) No recorded agent: the workspace config's agent, with a warning. (3) The JSON object is `{session, workspace, result, reason}`. (5) Usage errors and an unreachable Docker: `[sandy] ERROR:`, exit 1, no `restart:` line, no document.
3. **Deviations accepted:** the workspace is judged before the build (both still before any stop), and the restart waits up to 30 s between the stop and the start while the workspace lock's holder is alive.

## Orchestrator additions (2026-12-23)

1. **Wording of operator answer (5).** "`[sandy] ERROR:` line" meant "a `[sandy]` error line", as the code prints it through `error()`: one `[sandy] <cause>` line on stderr (for example `[sandy] --restart: unrecognized argument: --bogus (...)`, `[sandy] --restart requires a reachable Docker daemon.`), exit `1`, no `restart:` line, no document. SPECIFICATION.md's `--restart` row says so; the code is unchanged. §298(15) now asserts the exact printed lines and that none is a `restart:` line.
2. **Addition A.** §298(19): when the approval report pass stops before reporting, `--restart` exits `6` with `restart: refused before stopping (approvals could not be checked: ...)` and runs no stop or start.
3. **Addition B.** §298(20): with a readable stdin given to `--restart`, the build, the approval pass, `--stop` and `--start` children each read nothing (the shim probes its own stdin; a control run proves the probe sees a readable stdin).

# Step 25: `sandy --restore-sessions`: start the recorded sessions again and take over unsupervised containers (#732)

Closes #732 and #702 (`Fixes #732`, `Fixes #702`, per PLAN.md's table). Ships in
**2.16.0** (D23); new prose carries `(2.16.0, #732)`.

**No operator decision is changed by this plan.** D25, D26, D27 and D28 are carried
out as written. Six questions the brief, the issue and the decisions leave open are in
section 5 ("Questions for the operator"), each with a recommendation; the plan is
written for the recommended answer to each. Question 4 reads D26's "every one" as
including a recorded session whose record line cannot be read (exit `1`); that is an
interpretation, not an amendment, and it is flagged there. **No existing check is
edited.** No patch file is needed.

## 1. Outcome

`sandy --restore-sessions [--dry-run] [--yes] [--json]` is a new daemon-family command
(a fast path, like `--stop-all` and `--restart`). It reads `$SANDY_HOME/stopped-sessions`
(the record step 24's `--stop-all` writes) by the reader rule fixed there, lists every
daemon container with one `docker ps`, and classifies each session:

- a recorded session with no daemon container → **restore** (`--start` with its
  recorded agent);
- any daemon container whose `sandy.daemon_pid` is not a live supervisor for its
  workspace (the `_sandy_unsupervised_daemon_protect` test), listed in the record or
  not → **take over** (a `sandy --restart --workspace W --json` child, D25);
- a recorded session whose container has a live supervisor → **already running**;
- a recorded or unsupervised session whose workspace is missing or refused (#636) →
  **skip**, named.

It prints the plan (stderr), stops there under `--dry-run`, asks on a TTY, and needs
`--yes` off one. Then it builds once per agent set (step 22's grouping, one
`--build-only --agent <set>` child per group through step 20's locks, read with step
23's `_sandy_build_report_failure`); a group whose required build failed has its
sessions `skipped`, a held-back rebuild goes on and says so. Then, one at a time: each
restore checks its stored approvals with its recorded agent (step 23's
`_sandy_approvals_collect`, never answering) and runs `sandy --start --workspace W
--agent <recorded>`; each take-over runs the `--restart` child and reads its D26
document. A session leaves the record once it is running (restored, taken over, or
already running). `--json` prints the D26 envelope with one
`{session, workspace, result, reason}` object per session, `result` one of
`restored`, `taken_over`, `already_running`, `skipped`, `failed`; exit `0` when every
session ended running, `1` otherwise. All text goes to stderr in every mode. It never
sets `SANDY_AUTO_APPROVE_PRIVILEGED` and never checks whether an agent is busy (D27).
The command is listed in `cli_flags` (`sub_options` `["--dry-run","--json","--yes"]`),
`--help`, SPECIFICATION.md, SPEC_INTROSPECTION.md, `docs/guide/daemon.md` (with the
reboot recipe), `docs/guide/configuration.md`, and `docs/TESTING_PLAN.md` gains the
manual reboot check (#702's `/tmp` credential question).

## 2. Findings

Checked against the tree at `4bdf4d3` (branch `step-25-restore-sessions`).

**F1. What steps 22-24 left, and where (`sandy`).**
- `_sandy_supervisor_alive PID` (5486) reads the global `$WORK_DIR`: alive, and the
  process's command line (`/proc/<pid>/cmdline`, else `ps -ww -o command=`) contains
  ` --start` and ` --workspace $WORK_DIR` as whole arguments.
  `_sandy_unsupervised_daemon_protect` (5514) calls it as
  `[ -n "$_dpid" ] && _sandy_supervisor_alive "$_dpid"` after stripping a non-numeric
  label: that two-part test **is** "the `_sandy_unsupervised_daemon_protect` test".
- `_sandy_session_recorded_agents SESSION LAUNCH_ID VAR` (6694) and
  `_sandy_agents_image AGENTS VAR` (6739).
- `_sandy_json_str` (9752), `_json_escape_v` (6473; escapes `\`, `"`, LF, CR, TAB).
- `_sandy_approvals_collect WD AGENTS` (9797): sets `_SANDY_APV_ERR`,
  `_SANDY_APV_UNRES_ST` (newline-joined `<gate> <status>`), etc.
- The record: the format comment, `_SANDY_SS_WARNED`, `_sandy_stopped_sessions_write CONTENT`
  (10418: removes a link at the path, refuses a non-file, `mktemp` + `chmod 600` + `mv -f`,
  warns once per run) and `_sandy_stop_all_doc` (10443), then the `--stop-all` block
  (10463-10560). The reader rule is stated in that comment: reject unless line 1 is
  exactly `# sandy stopped-sessions v1`; skip `#` and empty lines; split each other line
  on the first two tabs into exactly three non-empty fields; skip and name a malformed
  line. `-` means unknown (session or agents).
- `_sandy_build_report_failure FILE RC VAR` (14297) and `_SANDY_BRF_HELD`; then
  `_sandy_restart_end` / `_sandy_restart` (14338-14473) and the `--restart` fast path
  (14474-14477), right before `# --- Help ---` (14479). Inside `_sandy_restart` two
  pieces this step also needs are inline: the `--start` exit-code → cause table and the
  `approval pending: <list>` formatting from `_SANDY_APV_UNRES_ST`.
- `_sandy_lock_state` (7830), `_sandy_slug_for` (11111), `_sandy_workspace_judge`
  (3885; sets `_SANDY_WSJ_VERDICT`, `_SANDY_WSJ_WHY`).
Everything is defined before 14478, so the new fast path goes right after the
`--restart` block's `fi` and before `# --- Help ---`.

**F2. The `--update-sessions` build pass cannot be called or spawned for this.** Its
grouping, `_upd_derive` and the heartbeat live **inside** the dispatcher (≈ 20532-),
past the main parse, and it only enumerates *running* containers: a session
`--stop-all` stopped has none, so spawning `sandy --update-sessions --dry-run` would
build nothing for the sessions this command most needs. Reuse is therefore at the
level steps 22/23 already made reusable: the grouping rule (sorted agent set; an
unknown set is its own group with no `--agent`; F3 of step 22 explains why the key is
the set and not the image), the child invocation `( cd W && _SANDY_UPD_BUILD_REPORT=<f>
"$SANDY_SELF" --build-only --agent <set> 3>&- ) </dev/null`, and the top-level reader
`_sandy_build_report_failure`. Do not try to lift `_upd_derive` out: §76, §254(3) and
§268(16u/16v) pin the dispatcher's text.

**F3. The take-over child.** `sandy --restart --workspace W --json` (step 23) judges
the workspace, builds, checks approvals with the recorded agent, stops (the
unsupervised teardown in `--stop`, which writes the session-end report:
`_sandy_unsupervised_daemon_protect … stop` at 20344), waits for the lock and starts
with the recorded agent. Its stdout under `--json` is exactly one line,
`{"schema_version":4,"results":[{"session":S|null,"workspace":W,"result":R,"reason":X}]}`,
with `reason` already printable ASCII (`_sandy_term_text`), so the only escapes in it
are `\"` and `\\` (and `\t`/`\n`/`\r`, which term_text has already removed). Checked
here (bash 5.2) that one anchored regex reads it:
`^\{"schema_version":[0-9]+,"results":\[\{"session":(null|"([^"\\]|\\.)*"),"workspace":"([^"\\]|\\.)*","result":"(restarted|no_session|refused|failed)","reason":"(([^"\\]|\\.)*)"\}\]\}$`
gives `BASH_REMATCH[4]` = result and `[5]` = the escaped reason, also for a session and
workspace holding `\"`. A workspace string cannot fake a `"result":"` match because its
`"` are escaped. The `--restart` child's own `--build-only` repeats this command's
build check for its image (each `--build-only` runs the agent's update check: one
`docker run … cat .version` plus one `curl --max-time 5`, uncached, ≈ 24697). That is
a second "current" pass per take-over, accepted (Behaviour, "Double build check").

**F4. The supervisor test works on a fake supervisor.** Checked here:
`bash -c '/bin/sleep 5; :' _ --start --workspace /x/ws &` has
`/proc/<pid>/cmdline` = `bash -c /bin/sleep 5; : _ --start --workspace /x/ws`, which
`_sandy_supervisor_alive` accepts for `WORK_DIR=/x/ws` (the trailing `:` keeps bash from
exec-ing `sleep`, which would replace the command line). Also checked:
`WORK_DIR=/x/ws f` with `f` a function sets `WORK_DIR` only for the call in bash 5
(non-POSIX mode); after it the old value is back. So the new helper can scope
`WORK_DIR` per container without touching the global.

**F5. `--start` on a workspace whose session is already live exits `0`** ("Daemon
session already running", ≈ 19876), so a session that came up between the plan and its
start still counts as restored. `--start` children with `</dev/null` never run the TTY
approval pre-pass (step 23 F4).

**F6. §91** (run-tests.sh ≈ 6880-6960): for a fast path it collects the case labels
(`^\s+--x)` / `--x=*)` followed by space or end) and `= "--x"` tests in the block from
`if [[ "${1:-}" == "--restore-sessions" ]]` to the first line that is exactly `fi`,
plus the case labels of any function the block calls with `"$@"` (from `^name() {`
to `^}$`). So the block must be exactly
```bash
if [[ "${1:-}" == "--restore-sessions" ]]; then
    shift
    _sandy_restore_sessions "$@"
fi
```
and `_sandy_restore_sessions` may hold only the labels `--dry-run)`, `--yes)`,
`--json)` (no other `--x)` label anywhere in its body; a `case` on exit codes `1)`
is fine). Then §91(13) requires `sub_options` `["--dry-run","--json","--yes"]` (byte
order, §91(12)). `--dry-run`, `--yes`, `--json` are already in `_S91_SUBOPT`; §91(1)
needs a `--restore-sessions` `cli_flags` entry, §91(7)/(11) a left-column
`  --restore-sessions` `--help` entry, §119 a row in `docs/guide/configuration.md`.

**F7. Test plumbing that exists.** §298 (run-tests.sh 46151-46540) and §299 (46541-46799):
a shim used as `$0` (`--restore-sessions) . "$REAL" "$@"` keeps `$0` = the shim, so
`SANDY_SELF` is the shim and every child comes back to it), per-case reset, an
`_exec` subshell that unsets every inherited `SANDY_*`/`_SANDY_*`/credential variable
(the suite exports `SANDY_AUTO_APPROVE_PRIVILEGED=1` globally, run-tests.sh line 29),
`_j` (one line, one JSON object, a python predicate), stdin and fd-3 probes in the
shim, a docker stub with the `label=sandy.workspace_path=` filter (for a real
`--restart`), `_sleep_stub`, and a real `/bin/sleep` lock holder killed and waited at
the end. Next free section: **§300** (D7).

**F8. Consumer boundary.** Docs say "a caller" or "an orchestrator", never a
consumer's name or protocol (§174). Provenance (#702, #732) is fine.

Dead ends for the implementer:
- Do not spawn `sandy --update-sessions` for the build pass, and do not call anything
  defined inside its dispatcher (F2).
- Do not spawn `sandy --approvals` (it judges without `--agent`; step 23 F2). Use
  `_sandy_approvals_collect "$WD" "$agents"`.
- Do not call `_sandy_restart` in-process for a take-over: it `exec`s fd 3 and `exit`s.
  Spawn `"$SANDY_SELF" --restart --workspace W --json` and read its document.
- Do not split the `docker ps` line with `IFS='|' read` (a workspace may contain `|`;
  step 24's Addition A). Put the workspace **last** and take everything after the
  fourth `|`.
- Do not read the record with `IFS=$'\t' read` (empty fields collapse, step 24 F4):
  split with parameter expansion.
- Do not add any `docker exec`, tmux or activity probe (D27).
- Do not set or unset `SANDY_AUTO_APPROVE_PRIVILEGED`.

Not checkable here (Platform caveats): a real Docker daemon (the `docker ps` template,
a real restart policy after a reboot, real stop/start/build), a real reboot (whether
`/tmp` is cleared and what Docker does to a missing credential `-v` source), a real
agent login, and macOS (`ps -ww` path of `_sandy_supervisor_alive`, BSD userland).
Planned from the code, the stubs and the checks above; listed for the operator's host
run in section 7 and as a manual check in `docs/TESTING_PLAN.md`.

## 3. Files

| File | Change |
|---|---|
| `sandy` | (a) New `_sandy_daemon_supervised DPID WORKSPACE` right after `_sandy_supervisor_alive` (≈ 5509); `_sandy_unsupervised_daemon_protect` uses it in place of its inline test (behaviour identical). (b) New `_sandy_agents_valid LIST VAR` just above `_sandy_session_recorded_agents` (≈ 6688); `_sandy_session_recorded_agents` validates through it (behaviour identical). (c) New `_sandy_stopped_sessions_read` and `_sandy_stopped_sessions_drop` right after `_sandy_stop_all_doc` (≈ 10448), under the existing record comment, which gains one sentence: `--restore-sessions` reads the record and removes the line of each session it brought back. (d) New `_sandy_start_exit_cause CODE VAR` and `_sandy_approvals_pending_list VAR` just above `_sandy_restart_end` (≈ 14336); `_sandy_restart` uses both in place of its inline code (its output identical). (e) New `_sandy_restart_doc_read FILE`, `_sandy_restore_end` and `_sandy_restore_sessions`, then the fast-path block of F6, all right after the `--restart` block's `fi` (≈ 14477), before `# --- Help ---`, under a comment block that says what the command does. (f) `cli_flags`: a `--restore-sessions` entry right after `--stop-all` (≈ 7588). (g) `--help`: a `  --restore-sessions` entry right after `  --stop-all` (≈ 14623), the name alone on its line and the text indented below it (as `  --login antigravity`). |
| `test/run-tests.sh` | New section **§300** at the end, before `# BEGIN SUMMARY`. No existing check is edited. |
| `SPECIFICATION.md` | §1 "Daemon Flags": a `--restore-sessions [--dry-run] [--yes] [--json]` row after `--stop-all` (classification, order of work, the build pass, approvals, the take-over through `--restart`, the record edits, results and exit codes, no busy check, stderr, `--json` by reference). The `--stop-all` row gains "`--restore-sessions` reads it (2.16.0, #732)". "Runtime-Generated Files" `stopped-sessions` row: "…; `sandy --restore-sessions` removes the line of each session it brought back (#732)". The 2.9.0 "A daemon container with no live supervisor" paragraph (≈ 1164) gains one sentence: `sandy --restore-sessions` takes over every such container (#732). |
| `SPEC_INTROSPECTION.md` | New `### --restore-sessions --json (2.16.0, #732)` after `### --stop-all --json`. "Daemon exit codes": one sentence for `--restore-sessions` (`0`/`1`). `Schema versioning`: a bullet **`2.16.0` (#732)** at the top: additive, `schema_version` stays `4`; new `cli_flags` entry `--restore-sessions` with `sub_options` `["--dry-run","--json","--yes"]`; `sandy --restore-sessions --json` is a new output. |
| `docs/guide/daemon.md` | New subsection `### Restoring sessions after a reboot (`--restore-sessions`, 2.16.0)` right after `### Stopping every session (`--stop-all`)`: what it does, the classes, approvals never answered, `--dry-run`/prompt/`--yes`, the record edits, `--json` with a one-line example and the result list, the exit codes, the D27 note (a take-over is a stop: whatever the container held outside the bind mounts is lost), and **the reboot recipe** (planned: `sandy --stop-all --yes` → reboot → `sandy --restore-sessions --yes`; unplanned: after boot `sandy --restore-sessions --yes` takes over what Docker restarted; an on-boot unit is not shipped, an operator may wire one and it then runs with no terminal, so pending approvals are skipped). The `--stop-all` subsection gains one sentence pointing to it. |
| `docs/guide/configuration.md` | A `--restore-sessions` row after `--stop-all` (line 129), and a `--restore-sessions` exit-codes sentence after the `--restart` one (line 146). |
| `docs/TESTING_PLAN.md` | New `# Host reboot: --stop-all and --restore-sessions (2.16.0, #702)` section before `# Cleanup`, and an RC tracker line under "Channels & network" (or a new "Daemon" group). Content in section 5, "Manual reboot check". |

No generated file changes: no config key (no `_SANDY_*` test variable is added either),
and `regen-config-docs.sh` does not read `cli_flags`. The implementer runs the three
`test/regen-*.sh --check` to confirm. CLAUDE.md and README are not changed.

## 4. Interfaces

### 4.1 Command, flags, exit codes

```
sandy --restore-sessions [--dry-run] [--yes] [--json]
```
It must be the first argument (as `--stop-all`, `--restart`).
- An unknown argument → `error "--restore-sessions: unrecognized argument: $1 (it accepts only --dry-run, --yes and --json)"`, exit `1`, no document.
- `--dry-run` with `--json` → `error "--restore-sessions: --json reports what a run did and --dry-run does nothing; use one or the other."`, exit `1`, no document, before the Docker check (Question 3).
- Then `exec 3>&1 1>&2` **always** (every text line to stderr; fd 3 = the caller's
  stdout, used only for the `--json` document; every child gets `3>&-`). This follows
  the operator's answer for the other new command, `--restart` (step 23 answer 1).
- No reachable Docker (`command -v docker && docker ps >/dev/null 2>&1`) →
  `error "--restore-sessions requires a reachable Docker daemon."`, exit `1`, no document.
- Off a TTY (`[ -t 0 ]` false) without `--yes`, with at least one restore or take-over
  planned → `error "Non-interactive; pass --yes to restore sessions without a prompt."`,
  exit `1`, **no document**, nothing changed (step 24's rule for a refusal before
  acting).
- Exit `0`: every result is `restored`, `taken_over` or `already_running` (including no
  result at all), the record was readable (Question 4), or the prompt was declined.
  Exit `1`: any `skipped` or `failed`, an unreadable record or a malformed record line
  (Question 4), or a refusal above.

### 4.2 Helpers (new)

```bash
# 0 when DPID (a sandy.daemon_pid label) is digits and a live sandy
# supervisor for WORKSPACE (_sandy_supervisor_alive with WORK_DIR=WORKSPACE for
# the call only), else 1. The test _sandy_unsupervised_daemon_protect makes.
_sandy_daemon_supervised DPID WORKSPACE
```
`_sandy_unsupervised_daemon_protect` keeps its digit strip and replaces
`if [ -n "$_dpid" ] && _sandy_supervisor_alive "$_dpid"; then return 0; fi` with
`if _sandy_daemon_supervised "$_dpid" "$WORK_DIR"; then return 0; fi`.

```bash
# Sets VAR to LIST when LIST is 1 to 4 distinct names from claude, gemini,
# codex, opencode, grok, mirror, antigravity, comma-joined with nothing else,
# else to "". Never prints, returns 0.
_sandy_agents_valid LIST VAR
```
`_sandy_session_recorded_agents` strips the brackets, quotes and spaces as today, then
`_sandy_agents_valid "$_ra_t" _ra_list`; `""` → the same `the marker records no valid
agent list` cause. Its results do not change (§297/§298/§299 guard it).

```bash
# Reads $SANDY_HOME/stopped-sessions by the rule above. Sets:
#   _SANDY_SSR_STATE   absent | ok | unreadable
#   _SANDY_SSR_SESS[]  session field ("-" kept as "-")
#   _SANDY_SSR_AG[]    agents field ("-" kept), validated by _sandy_agents_valid
#   _SANDY_SSR_WS[]    workspace field (starts with /, no CR)
#   _SANDY_SSR_BAD     count of malformed lines (duplicates not counted)
# Warns once for an unreadable file and once per malformed or duplicate line
# (messages below). Only a regular, non-link file is read. Returns 0.
_sandy_stopped_sessions_read
```
- `absent`: no file at the path (no warning; `info "No record of stopped sessions."` is
  printed by the caller).
- `unreadable`, with `warn "Ignoring $(_sandy_term_text "$f"): <why>; no recorded session is restored."`:
  `<why>` = `it is a link`, `it is not a regular file`, `it cannot be read`,
  `its first line is not "# sandy stopped-sessions v1"`. Arrays empty.
- Data lines: `L` not empty and not starting `#`. `s="${L%%$'\t'*}"`; the rest after the
  first tab, `a` before the next tab, `w` the rest (it may hold more tabs: then it is
  malformed, see below). Malformed, with `warn "Ignoring line N of <path>: <why>."`:
  fewer than two tabs or an empty field → `it does not have three tab-separated fields`;
  `s` not `-` and not `[A-Za-z0-9][A-Za-z0-9._-]*` → `unusable session name`; `a` not
  `-` and `_sandy_agents_valid` gives `""` → `unusable agent list`; `w` not starting `/`,
  or holding a tab or CR → `the workspace is not an absolute path on one line`.
- A second data line with the same workspace: `warn "Ignoring line N of <path>: a second line for the same workspace."`, not counted in `_SANDY_SSR_BAD`.
- A final line with no newline is read (`|| [ -n "$L" ]`).

```bash
# Removes from $SANDY_HOME/stopped-sessions every data line whose workspace
# field is WORKSPACE: re-reads the file as it is NOW (so a record a newer
# --stop-all wrote is edited, not replaced), keeps every other line verbatim
# (header, comments, malformed lines), and writes it back through
# _sandy_stopped_sessions_write. Does nothing when the file is absent, a link,
# not a regular file, not v1, or holds no such line. Returns 0.
_sandy_stopped_sessions_drop WORKSPACE
```

```bash
# Sets VAR to the --start exit-code cause, the table _sandy_restart used inline:
# 1 "the launch failed", 6 "refused at launch", 7 "the container is
# crash-looping", 8 "the session did not become attachable in time",
# 9 "a named Claude session did not come up; the container is left running",
# anything else "unexpected exit".
_sandy_start_exit_cause CODE VAR
# Sets VAR from _SANDY_APV_UNRES_ST: each "<gate> <status>" as <gate> when
# status is pending, else "<gate> (<status>)", joined by ", " (as _sandy_restart did).
_sandy_approvals_pending_list VAR
```

```bash
# Reads a --restart --json document (the step-23 shape) from FILE: exactly one
# line matching the anchored regex in F3. Sets _SANDY_RDR_RESULT to the result
# and _SANDY_RDR_REASON to the reason unescaped left to right (\" -> ", \\ -> \),
# cut to 300 bytes; both "" when FILE is missing, a link, not one line, or does
# not match. Returns 0.
_sandy_restart_doc_read FILE
```

```bash
# The --restore-sessions command. Never returns.
_sandy_restore_sessions "$@"
# Its one exit after the stream setup: removes the scratch directory, prints
# the summary line, under --json prints the document to fd 3, exits CODE.
_sandy_restore_end CODE
```

### 4.3 The document (`--json` only)

One line on fd 3 (the caller's stdout), written last, nothing else on stdout:

```json
{"schema_version":4,"results":[{"session":"web-1a2b3c4d","workspace":"/home/u/web","result":"restored","reason":"restored"},{"session":"api-5e6f7a8b","workspace":"/home/u/api","result":"taken_over","reason":"taken over"},{"session":"old-3a4b5c6d","workspace":"/home/u/old","result":"skipped","reason":"workspace missing"}]}
```
- Keys `session, workspace, result, reason`, in that order (the object of steps 23/24).
- One element per session in processing order (4.4 step 5); `results: []` when there was
  nothing to do or the prompt was declined.
- `session`: for a record line, its session field, else (`-`) the sandbox name
  `_sandy_slug_for` gives when the workspace directory exists, else `null`; for a
  container, its `sandy.session` label, else the first 12 characters of its id, else
  `null`.
- `workspace`: the record's workspace field, or the container's
  `sandy.workspace_path` label. Never `null`.
- `result` (closed list) and `reason` (printable ASCII, ≤ 300 bytes, not a contract):

| `result` | `reason` (exact forms used by the tests) |
|---|---|
| `restored` | `restored`, or `restored (kept the existing image: <img>: <why>)` when its group's rebuild was held back (several: `; `-joined inside the parentheses) |
| `taken_over` | `taken over`, with the same held-back suffix |
| `already_running` | `already running` |
| `skipped` | `workspace missing`; `workspace refused: <_SANDY_WSJ_WHY>`; `image build failed: <img>: <why>` (the `_sandy_build_report_failure` text); `approvals could not be checked: <err>`; `approval pending: <list>`; for a take-over `--restart` refused (exit `6`): `<cause>; still running without its supervisor`, where `<cause>` is `--restart`'s reason with its `refused before stopping (`…`)` wrapper removed |
| `failed` | restore: `start failed (exit N): <cause>`; take-over: `--restart`'s reason when its result is `failed` (`stop failed (exit N)`, `start failed (exit N): …`); `the container ended before it could be taken over` (its result `no_session`); `sandy --restart exited N without a result` (no readable document) |

- Strings through `_sandy_json_str`; `schema_version` from `$SANDY_SCHEMA_VERSION`.

### 4.4 Order of work inside `_sandy_restore_sessions`

0. Parse (`--dry-run`, `--yes`, `--json`); refuse `--dry-run`+`--json`; `exec 3>&1 1>&2`.
1. Docker reachable.
2. Read the record (`_sandy_stopped_sessions_read`).
3. Enumerate with one
   `docker ps --filter label=sandy.daemon=true --format '{{.ID}}|{{.Label "sandy.session"}}|{{.Label "sandy.launch_id"}}|{{.Label "sandy.daemon_pid"}}|{{.Label "sandy.workspace_path"}}'`;
   per line: id, session, launch id, pid = the first four `|` fields, workspace = the
   rest. A line with an empty workspace: `warn "Daemon container <id12> has no sandy.workspace_path label; leaving it alone."`,
   not in the results. For each container: `_sandy_daemon_supervised "$pid" "$ws"`
   → supervised or not; agents = `_sandy_session_recorded_agents "$sess" "$lid"`.
4. Classify (no Docker call):
   - each record line, in record order: a container with that exact workspace →
     supervised: `already_running`; unsupervised: `take over`. No container: `restore`.
   - then each unsupervised container no record line names, sorted by session label
     (byte order, `LC_ALL=C`; an empty label sorts by its id): `take over`.
   - supervised containers no record line names: not listed (Question 6).
   - for every `restore` and `take over`: a workspace that is not a directory →
     `skip`, `workspace missing`; else `_sandy_workspace_judge` → a verdict: `skip`,
     `workspace refused: <why>`.
5. Plan (stderr): `printf '\nsandy --restore-sessions: %d session(s)\n'`, then one line
   per entry `  - <session or ?> <workspace>: <action>` with `<action>` one of
   `restore (agents: <list>)`, `restore (agents: workspace config)`, `take over`,
   `already running`, `skip (<reason>)`; labels through `_sandy_term_text`. No entry:
   `info "Nothing to restore: no recorded session to start and no daemon container without its supervisor."`.
6. `--dry-run` → `info "--dry-run: nothing started, stopped or built."`, exit by the
   record-readability rule only (`0`, or `1` under Question 4), no record change, no
   build. (No document: `--json` was refused in step 0.)
7. With at least one `restore` or `take over`: without `--yes`, a TTY asks
   `printf '[sandy] Restore %d session(s): start %d, take over %d? [y/N] '` and reads
   `/dev/tty`; anything but `y|Y|yes|YES|Yes` → `info "Aborted - nothing started or stopped."`,
   `results` `[]`, exit `0`, record unchanged. Off a TTY: the error of 4.1. With no
   such entry no prompt and no `--yes` is needed.
8. Build pass (only for `restore` and `take over` entries): groups keyed by the sorted
   agent set (`printf '%s\n' "${a//,/$'\n'}" | LC_ALL=C sort | tr '\n' ','`, as step 22),
   an unknown set (`-`, or no recorded agents for a container) its own group with no
   `--agent`, in first-seen order; the representative is the first member that is a
   take-over whose sidecar exists (`_sandy_update_proxy_cid` is defined later, so use
   `docker inspect --type container -f '{{.Config.Image}}' "sandy-proxy-<session>"`
   and accept a value starting `sandy-proxy:` or equal to `sandy-proxy`), else the
   first member. Per group: `info "Building images for <set or workspace config> (from <workspace>)..."`,
   `: > "$tmp/g<N>.report"`, then
   `( cd "$ws" && _SANDY_UPD_BUILD_REPORT="$rep" "$SANDY_SELF" --build-only ${set:+--agent "$set"} 3>&- ) </dev/null || brc=$?`
   (its output streams to stderr), `_sandy_build_report_failure "$rep" "$brc" why`.
   `why` non-empty → every member `skipped`, `image build failed: $why`. Each
   `_SANDY_BRF_HELD` line → `warn "Kept the existing image: <line>"` and the members'
   held-back suffix (4.3). One group's failure never stops the others.
9. Act, one session at a time, in the step-4 order (skipped and already-running
   entries are only recorded):
   - `restore`: re-judge the workspace (missing/refused now → `skipped` as in step 4);
     agents `-` → `warn "No recorded agent selection for <session>; starting it with its workspace config's agent."` (`<session>` is the document's `session` value, 4.3, or `?` when it is `null`);
     `_sandy_approvals_collect "$ws" "$agents"` (agents `-` → `""`): `_SANDY_APV_ERR`
     → `skipped` `approvals could not be checked: …`; unresolved →
     `skipped` `approval pending: <_sandy_approvals_pending_list>`. Else
     `info "Starting <session> (<workspace>)..."` and
     `"$SANDY_SELF" --start --workspace "$ws" ${agents:+--agent "$agents"} </dev/null 3>&- || trc=$?`.
     `0` → `restored`; else `failed` `start failed (exit $trc): <cause>`.
   - `take over`: `info "Taking over <session> (<workspace>): it has no live supervisor..."`,
     `"$SANDY_SELF" --restart --workspace "$ws" --json </dev/null >"$tmp/r<N>.json" 3>&- || rrc=$?`
     (its stderr streams), `_sandy_restart_doc_read`. Mapping: result `restarted` and
     `rrc` 0 → `taken_over`; `refused` → `skipped` (4.3); `no_session` → `failed`
     `the container ended before it could be taken over`; `failed` → `failed` with its
     reason; no readable document → `failed` `sandy --restart exited $rrc without a result`.
   - After every `restored`, `taken_over` **and** `already_running` whose workspace a
     record line names: `_sandy_stopped_sessions_drop "$ws"` (Question 2). Under no
     other result is the record changed.
10. `_sandy_restore_end`: `info "Restored R, took over T, already running A, skipped S, failed F."`;
    when the record was unreadable or had malformed lines,
    `error "The record of stopped sessions could not be read in full (see the warnings above)."`;
    the document; exit per 4.1.

## 5. Behaviour and edge cases

- **Never answers a gate.** Every child gets `</dev/null` and `3>&-`. The approval
  check for a restore runs in report mode with the recorded `--agent`, exactly what the
  `--start` that follows will judge (step 23 F2); a take-over's check is `--restart`'s
  own. `--yes` confirms only the restore's plan. The command never sets
  `SANDY_AUTO_APPROVE_PRIVILEGED`; one the caller exported is inherited by the children
  and honoured by the report and the start alike, as `--restart` does (D7 behaviour,
  documented, not changed).
- **Build first.** No session is started or stopped before every group's build child
  has finished. `--dry-run` builds nothing (Question 1); an operator who wants the
  images refreshed first runs `sandy --update-sessions --dry-run` for running sessions.
- **Proxy image.** The pass runs the proxy phase only when a group's representative
  runs the egress proxy (its workspace config decides inside the child). A stopped
  session's proxy use cannot be known without loading its config, so a group of
  restores whose first member does not run the proxy leaves a stale `sandy-proxy` to the
  first proxy-using `--start`, which builds it inside its readiness budget, as today.
  Named in SPECIFICATION.md as a known limit.
- **Double build check.** A take-over's `--restart` child runs its own `--build-only`;
  after this pass it finds the images current (one update check per agent, ≤ 5 s each).
  Accepted: it keeps the take-over exactly step 23's path (D25).
- **Take-over is a stop.** `--restart` stops the container: whatever it held outside
  the bind mounts is lost (after a reboot that is only what the agent did since Docker
  restarted it). No busy check (D27). Its session-end report runs through `--stop`'s
  unsupervised teardown. It also replaces the credential mounts a reboot may have
  broken (#702), because the new launch creates fresh `sandy-cred.*` sources.
- **A recorded session that is running unsupervised** is a take-over, not a restore,
  and leaves the record when taken over.
- **The record is edited, never replaced wholesale.** Each drop re-reads the file as it
  is at that moment and removes only the lines for that workspace, so a `--stop-all`
  that ran meanwhile keeps its lines. When the last data line goes, the header stays
  (an empty record). A skipped or failed session stays in the record, so the next
  `--restore-sessions` (after the operator approved a gate, or mounted the volume a
  missing workspace lives on) tries it again. Only `--stop-all` replaces the record.
- **Unknown agent selection** (`-` in the record, or a container with no
  `sandy.launch_id`): started or restarted with the workspace config's agent, with a
  warning (steps 22/23 answers).
- **The record cannot be read** (link, directory, wrong first line) or has malformed
  lines: named in warnings; take-overs and the readable lines still run; exit `1`
  (Question 4). The record is not rewritten when it is unreadable.
- **Concurrency.** Two restores at once are not serialised; each `--start` and
  `--restart` takes its own workspace lock, and the second finds a session already
  running (exit `0`). Out of scope beyond that.
- **Messages.** Every label, workspace and session printed goes through
  `_sandy_term_text`.
- **Portability.** Host-side bash 5 with BSD userland: `mktemp -d` (then `chmod 700`),
  `LC_ALL=C sort`, `tr`, parameter expansion, `[[ =~ ]]`, `BASH_REMATCH`; no `timeout`,
  `grep -P`, `sed -i`, `realpath`, `date -d`, `stat -c`. No apostrophe in a comment
  inside a multi-line `$( )`. §89 (`test/lint-bash32.sh`) stays clean. macOS's
  `_sandy_supervisor_alive` path (`ps -ww`) is unverified here.

### Manual reboot check (`docs/TESTING_PLAN.md`)

On a Linux Docker host (and once on macOS), never inside sandy:
1. Start three scratch workspaces with `sandy --start`: one plain, one with
   `--agent codex` where its config names `claude`, one with `SANDY_EGRESS` on.
2. **Planned.** `sandy --stop-all --yes --json`; read `$SANDY_HOME/stopped-sessions`
   (three lines, `codex` on the second). Reboot. `sandy --restore-sessions --dry-run`
   (three `restore` lines), then `sandy --restore-sessions --yes --json`: exit `0`,
   three `restored`; `sandy --print-state` shows the second running codex; `--attach`
   shows each conversation resumed; the record has only its header.
3. **Unplanned.** Start them again, reboot without `--stop-all`. Before running sandy:
   `ls -ld ${TMPDIR:-/tmp}/sandy-cred.*` (was `/tmp` cleared?), `docker ps` (did Docker
   restart the agent containers, and the proxies?), and for each agent container
   `docker inspect -f '{{range .Mounts}}{{.Source}} -> {{.Destination}}{{"\n"}}{{end}}'`
   then `ls -ld` each credential source (a directory where a file was means Docker
   recreated a missing source). Record what the agent pane shows (`sandy --print-state`
   activity, or `docker logs`). Then `sandy --restore-sessions --yes --json`: three
   `taken_over`, each usable after `--attach`, and the session-end report of each
   printed by its take-over.
4. Record the answers to "is `/tmp` cleared at boot" and "what a resurrected agent
   showed" on the release's tracking issue (#702's open question).

### Questions for the operator

Each is planned for the recommendation. None changes a Decisions row; Question 4 is an
interpretation of D26 and is flagged.

1. **Does `--dry-run` build?** (a) No: the plan only, nothing built, started or stopped.
   (b) Yes, as `--update-sessions --dry-run` does (DEC-U4), so the plan reflects real
   build failures. (a) keeps a dry run quick and side-effect-free over SSH and needs no
   `would_*` results; (b) makes a dry run take minutes and can still not show approval
   or start outcomes. **Recommend (a)**, confidence medium. Reversing: move step 8
   before step 6 and print build outcomes in the plan; §300(9) changes.
2. **Which outcomes take a session out of the record?** (a) `restored`, `taken_over`
   and `already_running` (every outcome where the session ends running); `skipped` and
   `failed` stay, to be retried. (b) Only `restored` (the brief's literal "once
   started"), so a take-over or an already-running entry stays and is reported again
   next time. (c) Every session the run touched, including skipped ones. (a) makes the
   record mean "still to bring back"; (b) leaves stale lines that read
   `already_running` forever; (c) loses a session whose workspace is on a volume not yet
   mounted. **Recommend (a)**, confidence medium-high. Reversing: one condition in
   step 9 and §300(5)/(6).
3. **`--dry-run --json` together.** (a) Refused (exit `1`, one `[sandy]` line, no
   document), as the operator chose for `--stop-all` (step 24 answer 2). (b) A
   document of planned results with new values (`would_restore`, …), which extends the
   brief's closed list. **Recommend (a)**, confidence medium-high. Reversing: relaxing
   to (b) later is additive.
4. **An unreadable record, or malformed lines** (a link, a directory, a wrong first
   line, a line that does not split into three valid fields). (a) Warn naming each, do
   the rest, and **exit `1`**: the record stands for sessions, and a session that
   could not be read did not "end as it should" (D26 read as covering it; CLAUDE.md:
   a maintenance command exits `1` when its goal is unmet), so a caller running
   `--restore-sessions --yes` over SSH sees that something was not restored.
   (b) Warn only; exit from the results alone, as the operator chose for a record
   *write* failure in step 24 (answer 4). (b) can report exit `0` with sessions left
   behind and only a warning to say so. *Flag:* (a) is an interpretation of D26's
   "every one", not a new rule; if the operator reads D26 as "every result object",
   (b) is the literal reading. **Recommend (a)**, confidence medium. Reversing: one exit
   condition, §300(13), the docs.
5. **How a take-over that `--restart` refused is reported.** (a) `skipped` with the
   cause and "still running without its supervisor" (it was not acted on; exit `1`).
   (b) `failed`. `--restart`'s `no_session` (the container ended between the plan and the
   take-over) is `failed` either way. (a) keeps one meaning for `skipped` (sandy decided
   not to act, before acting), the same as a pending approval on a restore.
   **Recommend (a)**, confidence medium-high. Reversing: one mapping line, §300(7).
6. **Daemon sessions with a live supervisor that the record does not list.** (a) Not
   in the plan or the results (the command acts on the record and on unsupervised
   containers). (b) Listed as `already_running`, so `results` covers every daemon
   session on the host. (a) keeps the document about what the command was for; a
   caller that wants the whole fleet reads `--print-state`. **Recommend (a)**,
   confidence medium. Reversing: one branch in step 4, the docs, §300(6).

## 6. Tests

All new checks are in **§300**, one self-contained section: its own fixture dir
`_S300_D="$(cd "$(mktemp -d)" && pwd -P)"`, survives `set -euo pipefail` and the ERR
trap, every expected non-zero run captured as `|| _S300_RC=$?`, every run in a subshell
that first unsets every inherited `SANDY_*`, `_SANDY_*` and credential variable (copy
`_s298_exec`'s list), with `SANDY_EGRESS=off SANDY_OFFLINE=1`, and `umask 022`. It
calls `_fx_schema` at the top (T16) and no other fixture; it uses nothing another section defines, kills (`KILL`) and `wait`s every
process it started, and removes its directory at the end.

**Fakes, all in `_S300_D`:**
- `bin/docker`, logging every call to `docker.log`: `ps` with `label=sandy.daemon=true`
  and no workspace filter → `cat ps.txt` (lines `id|session|launch|pid|workspace`);
  with `label=sandy.workspace_path=X` → for each `ps.txt` line whose workspace is `X`,
  print `id|session|launch` (the `--restart` format, used only by T6c); `inspect
  --type container …` exit 1 (no sidecar); `build`, `image`, `run` as §298's stub
  (T8, T6c); bare `ps` exit 0.
- `bin/curl` as §298's; `_sleep_stub` for `sleep`.
- `shim` (the run's `$0`): `--restore-sessions|--stop-all) . "$S300_REAL" "$@"`.
  `--build-only)` record `build <args> @<pwd>` in `events.log`; if `build.real` exists
  `exec bash "$S300_REAL" "$@"`, else exit 0. `--start)` record `start <args>`; copy the
  record to `snap.<n>` (`.none` when absent); if `start.rewrite` exists, replace the
  record with its content (T19); exit with `startrc/<basename of the workspace>` if
  present, else 0. `--restart)` record `restart <args>`; if `restart.real` exists
  `. "$S300_REAL" "$@"` (T6c); else print the document built from
  `restartres/<basename>` (`result<TAB>reason`, default `restarted<TAB>restarted`) to
  stdout (or the raw content of `restartraw/<basename>`) and exit with
  `restartrc/<basename>` (default 0). `--stop)` (T6c, T21) record `stop <args>`, exit
  `stop.rc` or 0. Anything else (the approval report pass) record `approve <args>`, then
  `exec bash "$S300_REAL" "$@"`. Every branch first appends `<branch> stdin=<got|none>`
  (a `read -t 2` probe) to `stdin.log`, `<branch> aap=<value or unset>` of
  `SANDY_AUTO_APPROVE_PRIVILEGED` to `aap.log`, and tries `echo LEAK >&3 2>/dev/null || true`.
- `_s300_rec LINE...`: writes the record (`sh/stopped-sessions`) with the v1 header, a
  line-2 comment, and each argument as a data line; `_s300_row ID SESSION LAUNCH PID WS
  [AGENTS-JSON]`: a `ps.txt` line and its marker copy (as `_s298_row`).
- A fake **dead** supervisor pid: start `bash -c ':'`, `wait` it, use its pid. A fake
  **live** supervisor: `bash -c "$REALSLEEP 60; :" _ --start --workspace "$WS" &`
  (F4), its pid in the row; `KILL` + `wait` at the end of its case.
- `_s300_run TAG ARGS...`, `_s300_j FILE EXPR` (as `_s299_j`, EXPR over `d` and
  `rs = d["results"]`), `_s300_ev` (event names in order), `_s300_data` (the record's
  data lines).
- Workspaces `ws/A`, `ws/B`, … under `_S300_D` (real directories), `ws/gone` absent.

**What is real and what is faked:** the `--restore-sessions` code, the record reader
and drop, the supervisor test (against real processes), the approval report pass, the
document, and (T6c) the real `--restart` code, (T8) the real `--build-only` child and
its report, and (T21) the real `--stop-all` writer are real; Docker and curl are stubs
everywhere; the exit codes of `--start`, `--stop` and (except T6c) `--restart` are the
shim's (fakes). Nothing here proves anything about a real Docker daemon, a real restart
policy or a real reboot.

| # | Criterion (brief, or added) | Check | Proof against |
|---|---|---|---|
| T1 | **From the record**, in order, with the recorded agent, **build first**, one at a time | §300(1): record lines `sA claude A`, `sB claude,codex B`, `- - C`; `ps.txt` empty; `--yes --json`. rc 0; events are three `build` (args `--build-only --agent claude @A`, `--build-only --agent claude,codex @B`, `--build-only @C`) **before** any `approve`/`start`, then exactly `approve --agent claude`, `start --start --workspace A --agent claude`, `approve --agent claude,codex`, `start --start --workspace B --agent claude,codex`, `approve` (no `--agent`), `start --start --workspace C` (no `--agent`); stderr has `No recorded agent selection for <slug of C>; starting it with its workspace config's agent.`, and the plan lines `restore (agents: claude)` and `restore (agents: workspace config)` | real; start fake |
| T1b | the document | §300(1b): one line, keys `schema_version, results`, three results `restored`/`restored` in record order, keys exactly `session,workspace,result,reason`, sessions `sA`, `sB` and the slug of C | real |
| T2 | **A session leaves the record once started**, one write per start | §300(2): in T1's run `snap.1` (during A's start) still has A's line, `snap.2` (during B's) has no A and still B, final record = the header lines only, line 1 exactly the v1 line | real |
| T3 | **Exit codes / a failed start** | §300(3): T1's fixture with `startrc/B`=8. rc 1; `rs[1]=={"session":"sB","workspace":B,"result":"failed","reason":"start failed (exit 8): the session did not become attachable in time"}`; A and C `restored`; B's line still in the record, A's and C's gone | real; rc fake |
| T4 | **A missing workspace** and a **now refused** one are skipped and named | §300(4): record `sD claude <ws/gone>`, `sH claude <$HOME of the run>`, `sA claude A`. rc 1; D `skipped`/`workspace missing`, H `skipped` with reason starting `workspace refused: it is your home directory`; no `build`, `approve` or `start` event names D or H; A restored; D's and H's lines remain; the plan names both with `skip (` | real judge |
| T5 | **Pending approval**: skipped, never answered | §300(5): `ws/P/.sandy/Dockerfile` (a `FROM` line), record `sP claude P`, no `SANDY_AUTO_APPROVE_PRIVILEGED`. rc 1; `skipped`, reason exactly `approval pending: dockerfile`; events `build`, `approve`, no `start`; P stays in the record | real report pass |
| T6 | **Take-over**, listed or not, through `--restart`, **no busy check** | §300(6): `ps.txt` rows `cE sessE lidE <dead pid> E` (not in the record) and `cF sessF lidF <dead pid> F` with record line `sessF claude F`. rc 0; events contain `restart --restart --workspace E --json` and `... F --json`, no `start` and no `approve` (the shim's fake `--restart` did none); results: F first (record order) then E, both `taken_over`/`taken over`; F's line gone from the record | real classifier, fake restart |
| T6b | **already_running**; unlisted supervised sessions left alone | §300(6b): row `cG sessG lidG <live fake supervisor for G> G` with record line `sessG claude G`, and row `cI sessI lidI <live supervisor for I> I` unlisted. rc 0; one result, G `already_running`; no `restart`/`start` event; G's line removed; I in no result and no event (Question 6) | real processes |
| T6c | Take-over end to end through the **real** `--restart` | §300(6c): `restart.real`, `build.real`, row `cR sessR lidR <dead pid> R` with marker `["claude"]`, `SANDY_AUTO_APPROVE_PRIVILEGED` unset, no gate. rc 0; events `build` (restore's pass), `restart`, `build` (restart's), `approve`, `stop`, `start --start --workspace R --agent claude`; result `taken_over` | real restart, fake stop/start |
| T7 | Take-over outcomes mapped (Question 5) | §300(7): four unlisted unsupervised rows; fake restart results: `refused`+`refused before stopping (approval pending: dockerfile)` rc 6 → `skipped`, reason exactly `approval pending: dockerfile; still running without its supervisor`; `failed`+`stop failed (exit 5)` rc 5 → `failed`, same reason; `no_session` rc 4 → `failed`, `the container ended before it could be taken over`; `restartraw` = `garbage` rc 3 → `failed`, `sandy --restart exited 3 without a result`. rc 1 | fake restart |
| T8 | **Build failure**: required → skipped, held back → goes on and says so, never stops the restore | §300(8): `build.real`; record `sA claude A`, `sX codex X`. (a) `noimg` and `failimgs` hold `sandy-claude-code` → A `skipped`, reason starting `image build failed: sandy-claude-code: `, no `approve`/`start` for A; X `restored`; rc 1. (b) image present, its `.build_hash` removed, `failimgs` `sandy-claude-code` → A `restored`, reason starting `restored (kept the existing image: sandy-claude-code: `, stderr has `Kept the existing image: sandy-claude-code:`; rc 0 | real build under stub |
| T9 | **`--dry-run` stops at the plan**; `--dry-run --json` refused | §300(9): T1's record plus T6's rows; `--dry-run` → rc 0, stderr has the plan with `restore`, `take over`, no `build`/`approve`/`start`/`restart` event, record byte-identical, stdout empty. `--dry-run --json` → rc 1, stdout empty, stderr names both flags, `docker.log` empty | real |
| T10 | **Off a TTY it needs `--yes`** | §300(10): T1's record, stdin `/dev/null`, no `--yes`, `--json` → rc 1, stdout empty, no event, record unchanged | real |
| T10b | **A TTY asks** | §300(10b): a python `pty.fork` runner (deadline 30 s, `-I`, quoted heredoc) starts `bash shim --restore-sessions` on a pty, waits for `[y/N]`, writes `n\n`; rc 0, output has `Aborted`, no `build`/`start` event, record unchanged | real, pty |
| T11 | **Stream rule** | §300(11): every `--json` run above: stdout exactly one line (the document); T3's fixture rerun without `--json`: stdout empty, stderr has the plan and the summary `Restored 2, took over 0, already running 0, skipped 0, failed 1.` | real |
| T12 | **No busy check** (D27) | §300(12): across every run, `docker.log` lines from the restore itself (cases without `build.real`/`restart.real`) all start with `ps` (or `inspect --type container`), never `exec` | stub |
| T13 | Record unreadable / malformed (Question 4) | §300(13): (a) first line `# sandy stopped-sessions v0` plus an unsupervised row E → warning `its first line is not`, record byte-identical, E still `taken_over`, rc 1. (b) a v1 record with `sA claude A`, a line `bad` and a line `sZ nope Z` → warnings `Ignoring line 3` and `Ignoring line 4` (`unusable agent list`), A restored, rc 1, both bad lines still in the record afterwards, A's gone. (c) the record a link to a file → `it is a link`, the target untouched, rc 1. (d) no record, one unsupervised row → rc 0, `taken_over` | real |
| T14 | **Never sets `SANDY_AUTO_APPROVE_PRIVILEGED`** | §300(14): across T1-T8 (none sets it), every `aap.log` line says `aap=unset` | real |
| T15 | Children read nothing and get no fd 3 (added) | §300(15): T1 rerun with a readable stdin file (`_S300_STDIN`) and `--yes --json`: every `stdin.log` line ends `none`; a control line from the shim's own probe of a readable file says `got`; no `.out` file contains `LEAK` | real |
| T16 | **Listed** (D24) | §91(1)/(7)/(11)/(12)/(13) unchanged code now cover `--restore-sessions`; §300(16): from `$_SCHEMA_CACHE` the entry's `sub_options == ["--dry-run","--json","--yes"]` and its description names `stopped-sessions`, `--restart` and `--json`; the `  --restore-sessions` `--help` block (awk from that line to the next `^  --`) names `--dry-run`, `--yes`, `--json` | real `--help`/`--print-schema` |
| T17 | **Documents** | §300(17): SPEC_INTROSPECTION.md has `--restore-sessions --json (2.16.0, #732)` and a `(#732):** additive` bullet; SPECIFICATION.md names `--restore-sessions` and `#732`; `docs/guide/daemon.md` has the new heading, `--restore-sessions --yes` and `--stop-all --yes` in the recipe; `docs/guide/configuration.md` has the row; `docs/TESTING_PLAN.md` has `--restore-sessions` and `sandy-cred` (presence only) | docs |
| T18 | Refactors change nothing | §297, §298, §299, §248, §249, §183 pass unedited (they guard the recorded-agent reader's causes, `--restart`'s flow and the supervisor test in `_sandy_unsupervised_daemon_protect`). They do **not** guard `_sandy_start_exit_cause`, `_sandy_approvals_pending_list` or `_sandy_agents_valid`: §300(3b) (a start exit-code cause), §300(13i) (direct calls of the last two) and §300(13j) (the agent-list rules through a record) do | real |
| T19 | The record is edited, not replaced (added) | §300(19): T1's record; `start.rewrite` holds a v1 record with lines `sNew claude N` and `sB claude,codex B`, written during A's start. Final record: `sNew` present, no A, no B | real |
| T20 | Unlisted take-overs come after the record, sorted (added) | §300(20): unlisted unsupervised rows in `ps.txt` order `zz`, `aa`; record `sA claude A`. Results order: `sA`, `aa`, `zz` | real |
| T21 | Round trip with the real writer (added) | §300(21): `--stop-all --yes` through the shim (fake `--stop`, two rows with markers `["codex"]` and `["claude","gemini"]`), then `ps.txt` emptied and `--restore-sessions --yes --json`: starts carry `--agent codex` and `--agent claude,gemini`, both `restored`, record left with its header only | real writer and reader |

Every check title prints the observed rc and events, so a vacuous pass is visible.
Each run truncates `events.log`, `docker.log`, `stdin.log`, `aap.log` and removes
`snap.*` before it; `docker.log` is appended to `docker.all` after it.

Mutations to try (each on a scratch copy of the tree, never this checkout); each must
make the named check fail:
- drop `--agent` from the restore's `--start` → §300(1), §300(21);
- check approvals without the agent (`_sandy_approvals_collect "$ws" ""`) → §300(1);
- start before the build pass ends (build inside the per-session loop) → §300(1);
- skip the approval check → §300(5);
- stop the whole restore on a failed group (`exit` in step 8) → §300(8a);
- treat a held-back build as failed → §300(8b);
- drop the record line only at the end of the run → §300(2);
- replace the record from the in-memory copy instead of re-reading → §300(19);
- drop the line of a skipped or failed session → §300(3)/(4);
- classify by `kill -0` alone (no command-line check) or invert the supervised test →
  §300(6)/(6b);
- take over only listed containers → §300(6);
- report a refused take-over as `failed` → §300(7);
- exit 0 on a malformed record line → §300(13b);
- remove `exec 3>&1 1>&2` → §300(11);
- drop `3>&-` or `</dev/null` from a child → §300(15);
- export `SANDY_AUTO_APPROVE_PRIVILEGED=1` before the children → §300(5), §300(14);
- let `--dry-run` build → §300(9);
- remove `--json` from the `sub_options` → §91(13), §300(16).

## 7. Verification

```sh
bash test/run-tests.sh --only host --sections '89,91,119,183,248,249,297,298,299,300'
bash test/regen-config-docs.sh --check && bash test/regen-template.sh --check && bash test/regen-doctor.sh --check
bash test/lint-bash32.sh
bash test/run-tests.sh --host-only     # the gate, once, at the end (600000 ms timeout)
```
(Labels as `--list-sections` prints them.) Then the mutations in section 6, each on a
copy of the tracked tree in the scratch directory (without `research/` and `images/`;
check `df -h /tmp` first), running only `--sections 300` (and `91` where named) against
the copy. Read the diff of `_sandy_restart` and `_sandy_unsupervised_daemon_protect`:
the extracted helpers must leave both behaving as before (§298, §248, §249 are the
guards). Confirm `ps --forest` shows no process left by §300 after the run.

Unverified here, for the operator's host run (a Docker host, not inside sandy): the
manual reboot check of section 5 (both the planned and the unplanned path), which also
settles #702's `/tmp` credential question. On macOS also: §300 (the fake supervisor's
command line through `ps -ww -o command=`, BSD `sort`, `mktemp -d`), and one real
take-over after a Docker Desktop restart.

## 8. Deviations

- **D-1. Take-overs are pre-checked for a missing or refused workspace** and skipped
  without calling `--restart`, which would refuse them anyway; the restore names them
  in its plan and spends no build on them.
- **D-2. The build pass is this command's own grouping loop**, not a call into
  `--update-sessions` (F2): that pass enumerates running containers only and lives
  inside a dispatcher other code cannot call. It uses the same grouping rule, child
  invocation and report reader.
- **D-3. Small extractions from steps 23 and 24's code** (`_sandy_start_exit_cause`,
  `_sandy_approvals_pending_list`, `_sandy_agents_valid`, `_sandy_daemon_supervised`)
  so the two commands cannot drift; behaviour unchanged, guarded by unedited checks.
- **D-4. The record keeps its header when emptied**, rather than being deleted, and is
  edited by re-reading it each time (Behaviour).
- **D-5. Already-running and taken-over sessions also leave the record** (Question 2),
  reading "once started" as "once running".

## 9. Out of scope

- An on-boot unit or service file (#702 says so; the guide says how an operator may
  wire one).
- A busy check, `--force`, a `busy` result, `--stop-all --when-idle`, or a report of
  what a stop lost (D27, #726).
- Serialising concurrent restores or a restore racing `--stop-all` beyond the
  re-read in `_sandy_stopped_sessions_drop`.
- Prebuilding the proxy image for restores whose representative does not run the proxy.
- Carrying `--remote`, `--new` or other one-time launch flags.
- Sweeping `$SANDY_HOME/.stopped-sessions.*` temp files.

## Operator answers (2026-12-23)

The operator delegated Question 4 to be settled with tidepool (the known consumer), and did not object to the other recommended defaults before leaving; Question 3 is changed to follow a decision the operator locked on tidepool's side.

1. **Question 4: (c).** Settled with tidepool as the operator directed. tidepool reads both the exit code and `results`, and needs the document to explain an exit 1. Each unreadable record (or malformed line) is warned about on stderr, the readable sessions are still restored, and each bad line also yields a result object `{"session": null, "workspace": null, "result": "failed", "reason": "unreadable record line N"}` (for an unreadable file as a whole: one such object with reason `stopped-sessions could not be read: <cause>`). Exit `1`. `null` means unknown.
2. **Question 3: changed. `--dry-run --json` is supported, not refused** (the operator's locked tidepool decision D38 has tidepool build its confirmation plan from it). It prints the same D26 envelope, `{"schema_version":4,"results":[...]}` with nothing added to the envelope, with one object per session, `{session, workspace, result, reason}`, whose `result` is one of the **planned** values `restore`, `take_over`, `already_running`, `skip` (documented as the dry-run result set, disjoint from the run's `restored`/`taken_over`/... values, so a plan can never be read as an outcome). Unreadable record lines appear as the (c) `failed` objects above. It builds nothing, starts nothing and writes nothing. Exit `0`, or `1` when any `failed` object is present. (The orchestrator chose this shape over an envelope flag so D26's envelope stays unchanged; flagged for the operator's review.) `--stop-all`'s refusal of `--dry-run --json` (step 24) is unchanged.
3. **Questions 1, 2, 5 and 6: as recommended.** (1) `--dry-run` builds nothing. (2) A session leaves the record when restored, taken over or found already running; skipped and failed sessions stay. (5) A take-over `--restart` refuses is `skipped`, reason naming that the container is still running without its supervisor; a container gone before the take-over is `failed`. (6) Supervised sessions the record does not list are not reported.
4. **Deviations accepted:** the build pass repeats step 22's grouping and child call; the four helpers factored out of steps 23-24 with their behaviour guarded by existing checks; the record re-read before each removal; the proxy image prebuilt only when a group's representative runs the proxy.

## Implementer notes

Adjustments made where the plan body and the operator answers (2026-12-23) disagree; the answers won.

- **Question 4 is (c), not (a).** An unreadable record, or a malformed line, is warned about on stderr, the readable sessions still run, and each yields a `failed` result with `session` and `workspace` `null`: `stopped-sessions could not be read: <cause>` for the file as a whole, `unreadable record line N` for a line (N is the line number in the file, the header being line 1). These objects come first in `results`. Exit `1`. A second line for one workspace is warned about but gives no object. The `error` line `The record of stopped sessions could not be read in full (see the warnings above).` is printed at the end. A declined prompt keeps these objects in `results` (the rest is `[]`) and exits `1` when any is present. §300(13a-g) check it; the plan's `_SANDY_SSR_BAD` count became `_SANDY_SSR_BADLN`, the list of the bad line numbers, plus `_SANDY_SSR_CAUSE`.
- **Question 3 is changed: `--dry-run --json` is supported.** No refusal. Same envelope, one object per session, `result` one of `restore`, `take_over`, `already_running`, `skip`; reasons `agents: <list>` / `agents: workspace config`, `no live supervisor`, `already running`, and the skip reason. Builds, starts, stops and writes nothing. Exit `0`, or `1` when a `failed` (unreadable record) object is present; a `skip` does not make a dry run exit `1`. §300(9b)/(9c).
- Helper layout differs from the plan's file table in one place: the record reader, the line parser (`_sandy_ssr_parse`, shared by the reader and the drop so a malformed line is never dropped), the drop, `_sandy_restart_doc_read`, `_sandy_restore_add`, `_sandy_restore_end` and `_sandy_restore_sessions` all sit in one block before `# --- Help ---`, not two. The record comment gained the sentence about `--restore-sessions`.
- The results are accumulated through `_sandy_restore_add` (it cleans the reason and counts the result), not in `_sandy_restore_end`; `_sandy_restore_end` prints the summary and the document.
- `_sandy_approvals_collect` is called with `3>&-` here. Its inner subshell inherits fd 3 otherwise (step 23's `--restart` call does not close it; the shim of §300(6f) therefore does not probe fd 3 while the real `--restart` runs).
- `_sandy_agents_valid` keeps the old loop's behaviour exactly (a trailing comma was and is accepted; `,,` and a leading comma are not).
- Tests added beyond the plan's table: §300(6h) (a live pid that is not a sandy `--start` for the workspace is not a supervisor), §300(9b)/(9c), §300(13e-g), §300(18) (unknown argument).

## Orchestrator additions (2026-12-23)

Four defects from verify round 1, fixed.

1. **Declined prompt, docs and check.** SPECIFICATION.md (the `--restore-sessions` row), SPEC_INTROSPECTION.md (exit-codes sentence and the document section), `docs/guide/daemon.md` and `docs/guide/configuration.md` now state the exact rule: a declined prompt exits `0` with `results` `[]`, unless the record was unreadable or had a malformed line; those `failed` objects are kept and the exit is `1`. §300(10c) (the §300(10b) pty rig, with extra arguments) answers `n` with a malformed record line and asserts exit 1, `Aborted`, nothing run, record unchanged, and the document holding only the failed object.
2. **Duplicate containers are named.** Two daemon containers carrying one `sandy.workspace_path`: `Daemon containers <id12> and <id12> both carry the workspace <path>; acting on <first> only and leaving <second> alone.` §300(13h) asserts the warning and that one take-over runs.
3. **Helper gaps.** §300(13i) calls `_sandy_agents_valid` and `_sandy_approvals_pending_list` directly (functions extracted from `sandy` by name): duplicate, fifth agent, unknown name, empty element, the `, ` join and the `(status)` form. §300(13j) checks the same through a record (four agents restored, a duplicate and a five-agent line unreadable). All four named mutants now fail.
4. **Process leak.** Fake supervisors are `bash -c 'exec -a "<argv0>" sleep 60.31'`: the killed pid is the sleep, and its command line (`sandy-fake --start --workspace W 60.31`) is what `_sandy_daemon_supervised` reads. §300(22) asserts at the end that no process whose command line holds the fixture directory, or is a `sleep 60.31`, is left.

Round 2 (2026-12-23):

5. **`--dry-run` with a failed object exits 1: now checked.** §300(9d)/(9e): `--dry-run --json` and plain `--dry-run` on a record with a malformed line both exit 1, build, check, start and stop nothing, leave the record unchanged, and the document holds the exact `{"session":null,"workspace":null,"result":"failed","reason":"unreadable record line 4"}` object followed by the planned `restore` of the readable session. Deleting the dry-run block's `if [ "$_SANDY_RR_F" -gt 0 ]; then _sandy_restore_end 1; fi` fails them.
6. **A `--restart` child that says `restarted` but exits non-zero.** The plan maps `restarted` with `rrc` 0 to `taken_over`; the code already treated any other pairing as `failed` (the exit status is authoritative), but with the misleading reason `... without a result`. The reason is now `sandy --restart exited N although its document says restarted`. §300(8d) checks result and reason and exit 1.
7. **Docs.** SPECIFICATION.md's `--restore-sessions` row: the Exit sentence is fixed (stray capital, lower-case sentence start), and "a group whose first member does not run the egress proxy" replaces "a stopped session whose first member ...". The two warnings no doc mentioned are now documented with their exact wording in that row and in `docs/guide/daemon.md`: `Daemon containers <id12> and <id12> both carry the workspace <path>; acting on <first> only and leaving <second> alone.` and `Daemon container <id12> has no sandy.workspace_path label; leaving it alone.` (the container is in no result). §300(13k)/(13l) check the second.
8. **T18** is corrected above.
9. **Known gap:** the act-time workspace re-check of a restore (a workspace that vanished or became refused between the plan and the start, mutant M30) has no check; the plan-time check is covered by §300(4).

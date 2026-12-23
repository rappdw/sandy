# Step 24: `--stop-all` records the sessions it stopped (#731)

Part of #702 (item 1). Closes #731 (`Fixes #731`, `Part of #702`, per PLAN.md's
table). Ships in **2.16.0** (D23); new prose carries `(2.16.0, #731)`.

**No operator decision is changed by this plan.** D26 and D27 are carried out as
written. Five questions the brief and the issue leave open are in section 5
("Questions for the operator"), each with a recommendation; the plan is written for
the recommended answer to each. Question 4's option (b) would amend D26's exit rule
and is **not** recommended. **No existing check is edited** (§71b keeps passing
unedited; see F6). No patch file is needed.

## 1. Outcome

`sandy --stop-all [--dry-run] [--yes] [--json]` stops every daemon session as it
does today, and in addition keeps a record, `$SANDY_HOME/stopped-sessions`, of each
session it stopped: its session name, its recorded agent selection (read from the
container's per-launch marker copy with step 22's `_sandy_session_recorded_agents`,
before the stop) and its workspace. The record is a private, versioned, tab-separated
text file, mode `0600`, replaced with `mktemp` + `mv` (never through a link) after
each successful stop of a run, so it always lists exactly the sessions the latest
run that stopped something has stopped so far. A session whose stop failed is not
in it; `--dry-run`, a declined prompt, an empty fleet and a run in which every stop
failed leave it as it was. `--json` prints the D26 envelope on stdout,
`{"schema_version":4,"results":[{"session","workspace","result","reason"},...]}`,
one object per session it tried to stop, `result` `stopped` or `failed`; every
other line goes to stderr under `--json`. Exit `0` when every session stopped (or
there was none), `1` otherwise, as today. No busy or idle check (D27). `--json` is
listed in `--stop-all`'s `sub_options`, `--help`, SPECIFICATION.md,
SPEC_INTROSPECTION.md, `docs/guide/daemon.md` and `docs/guide/configuration.md`.
Step 25 (`--restore-sessions`) reads the record; its format is fixed in 4.2 so that
step can.

## 2. Findings

Checked against the tree at `038c934` (branch `step-24-stop-all-records`).

**F1. Where `--stop-all` is and what it can call.** The fast-path block is
`sandy` lines 10400-10464 (`if [[ "${1:-}" == "--stop-all" ]]; then` ... `fi` at
column 0). Everything this step needs is defined above it: `info`/`warn`/`error`
(648-650; `info` and `warn` print to **stdout**, only `error` to stderr),
`_sandy_term_text` (665), `_sandy_write_atomic` (1161, not used: it names its temp
`$1.sandy-tmp.$$`, the brief asks for `mktemp`), `_sandy_session_recorded_agents`
(6694), `_sandy_json_str` (9752), `SANDY_HOME` (398), `SANDY_VERSION` (105),
`SANDY_SCHEMA_VERSION` (118). `_sandy_update_enum_sessions` (20349) is defined after
the block, which is why the block inlines its own `docker ps` (its comment says so).
The block composes the per-session stop as `"$0" --stop --workspace "${_sa_ws[$_sa_i]}" >/dev/null 2>&1`,
reads `docker ps --filter "label=sandy.daemon=true" --format '{{.Label "sandy.session"}}|{{.Label "sandy.workspace_path"}}'`,
skips a line with an empty workspace, prints the plan with `printf` (stdout), and
exits `1` when any stop failed.

**F2. The recorded agent.** `_sandy_session_recorded_agents SESSION LAUNCH_ID VAR`
sets VAR to the comma-joined set in spawn order or `""` with `_SANDY_RA_WHY`
(`no sandy.launch_id label`, `unusable launch label`, `unusable session label`,
`no marker copy for launch <id>`, `the marker records no valid agent list`). It needs
the `sandy.launch_id` label, so the enumeration's format gains it. The marker copy
under `$SANDBOX/launch/<id>/` is removed only at the **next launch** of that sandbox
(`sandy` ≈ 25480, `rm -rf "$SANDBOX_DIR/launch"`), not by `--stop`; the plan still
reads it before each stop, so the read never depends on that.

**F3. The record's write pattern has a precedent.** `_sandy_build_fail_record`
(≈ 24762) writes a record in `$SANDY_HOME` with `mktemp "$SANDY_HOME/.build_failed.XXXXXX"`
then `mv -f`, removes a link at the destination first (never follows it), and
refuses a directory with a warning. Measured here in a scratch directory (GNU
coreutils): `mv -f tmp rec` where `rec` is a link to a directory **moves the file
into that directory** and leaves the link; so the link removal is load-bearing.
`mktemp FILE.XXXXXX` creates mode `600` here; the plan still `chmod 600`s the temp
(step 02's rule: explicit modes whatever the umask).

**F4. Bash `read` collapses empty tab-separated fields.** Measured:
`IFS=$'\t' read -r a b c <<< $'s\t\t/ws'` gives `a=s b=/ws c=` (tab is IFS
whitespace). So no field of the record may be empty: an unknown value is written as
`-`. With the workspace as the **last** field, `read -r a b c` gives it the rest of
the line unchanged (`$'s\t-\t/w\tx'` → `c=$'/w\tx'`), but the plan refuses to record a
workspace containing a tab, newline or CR anyway (4.2), so a reader never has to
care.

**F5. The `--json` stream redirect.** Step 22 (`sandy` 14769) and step 23 (14270) use
`exec 3>&1 1>&2`, then print the document with `>&3` and start children with `3>&-`.
Measured: `bash -c 'exec 3>&1 1>&2; echo txt; ( echo leak >&3 ) 3>&- 2>/dev/null; printf "doc\n" >&3' 2>/dev/null`
prints only `doc`. Step 22's operator answer 3 chose "text to stderr only under
`--json`" for an existing command; step 23's chose "always stderr" for a new one.
`--stop-all` exists, so Question 3 recommends step 22's rule.

**F6. §71b pins two things this step must keep.** run-tests.sh 5025-5060: (a) its
`docker` stub answers the daemon filter with two-field lines `sess-a|/ws/a`, so the
enumeration's format must keep `session|workspace` as the **first two** fields
(new fields go after them; a two-field line then reads as empty launch id and
id); (b) a structural check greps `sandy` for the exact text
`"$0" --stop --workspace "${_sa_ws[$_sa_i]}"`, so that substring must stay on the stop
line verbatim (redirections may be appended after it). Its dry-run, non-TTY,
empty-fleet checks capture `2>&1`, so they are indifferent to the stream rule.

**F7. §91's fast-path extractor** (run-tests.sh ≈ 6905-6925) collects, from the
`if [[ "${1:-}" == "--stop-all" ]]` line to the first line that is exactly `fi`, every
line matching `^\s+--x)` / `^\s+--x=*)` and every `= "--x"` test, plus the labels of
any function the block calls with `"$@"`. Today that is `{--dry-run, --yes}`. Adding a
`--json)` case label makes it `{--dry-run, --json, --yes}`, which §91(13) compares with
the `cli_flags` entry, so the entry's `sub_options` must become
`["--dry-run","--json","--yes"]` (byte-sorted, §91(12)). No other `--x)` label or
`= "--x"` test may be added inside the block (an error message is fine: the label
regex is anchored at line start). `--json` is already in `_S91_SUBOPT`, so no
allowlist change; §91(7)/(11) need `--json` in the `  --stop-all` `--help` block's
text only because the description must name it (it is already a known token).

**F8. Test plumbing that exists.** §298 (run-tests.sh 46150-) shows the shape: a
fixture dir, a logging `docker` stub, a shim used as `$0` (`--restart) . "$REAL" "$@"`
keeps `$0` = the shim, so the composed `"$0" --stop` reaches the shim), per-case
reset, a subshell runner that unsets every inherited `SANDY_*`/credential variable,
`_s298_j` (one line, one JSON object, a python predicate), marker fixtures
`sandboxes/<sess>/launch/<lid>/sandy-session.json` holding `{"agents": [...]}`
(enough for `_sandy_session_recorded_agents`). §299 copies those patterns under its
own names (sections share nothing).

**F9. Consumer boundary.** Docs say "a caller" or "an orchestrator", never a
consumer's name or protocol (§174). Provenance (#702, #731) is fine.

Dead ends for the implementer:
- Do not call `_sandy_update_enum_sessions` or anything inside the `--update-sessions`
  dispatcher: they are defined after this fast path.
- Do not use `_sandy_write_atomic` for the record (non-`mktemp` temp name, no link
  removal at the destination).
- Do not reorder the `docker ps` format fields or rewrite the stop line's
  `"$0" --stop --workspace "${_sa_ws[$_sa_i]}"` text (F6).
- Do not read the sandbox-level `sandy-session.json` for the agent; the helper reads
  the right (per-launch) copy.
- Do not write the record once at the end only: an interrupted run would lose the
  sessions it had already stopped (5, "Incremental").
- Do not add any `docker exec`, tmux, or activity probe (D27).

Not checkable here (Platform caveats): a real Docker daemon (the `docker ps` Go
template with a third and fourth field, a real stop), and macOS (`mktemp`, `mv -f`,
`chmod`, `date -u` are used in forms that already run on BSD elsewhere in `sandy`).
Planned from the code and the stubs; listed for the operator's host run in section 7.

## 3. Files

| File | Change |
|---|---|
| `sandy` | (a) Two new top-level helpers just above the `# --- sandy --stop-all` comment (≈ 10400): `_sandy_stopped_sessions_write` and `_sandy_stop_all_doc` (4.3), with a comment block that states the record format (4.2) for step 25. (b) The `--stop-all` block: `--json)` in its parser; the `--dry-run`+`--json` refusal; `exec 3>&1 1>&2` under `--json`; the enumeration's format gains `|{{.Label "sandy.launch_id"}}|{{.ID}}` after the existing two fields; arrays for launch id and id; per session, read the recorded agent before the stop, capture the stop's exit status, append a result, and on success append the record line and rewrite the record; the document on every exit after the Docker check (4.4). The stop line keeps `"$0" --stop --workspace "${_sa_ws[$_sa_i]}"` and gains ` 3>&-` after the existing redirections. The block comment gains two sentences (the record, `--json`). (c) `cli_flags` `--stop-all` entry (≈ 7588): description names the record and `--json`, ends `Sub-options: --dry-run, --json, --yes.`; `sub_options` `["--dry-run","--json","--yes"]`. (d) `--help` `  --stop-all` entry (≈ 14522): adds that it records the sessions it stopped in `$SANDY_HOME/stopped-sessions`, and `Sub-options: --dry-run, --yes, --json (one JSON document of per-session results on stdout)`. |
| `test/run-tests.sh` | New section **§299** (next free number, D7) at the end, before `# BEGIN SUMMARY`. No existing check is edited. |
| `SPECIFICATION.md` | §1 "Daemon Flags", the `--stop-all` row (line 97): `--stop-all [--dry-run] [--yes] [--json]`; the record (path, when it is replaced, what it holds, private, `0600`, `mktemp` + `mv`, link removed, directory refused with a warning), `--json` by reference to SPEC_INTROSPECTION.md, the `--dry-run`+`--json` refusal, text on stderr under `--json`, no busy check, exit codes unchanged. "Runtime-Generated Files (`$SANDY_HOME/`)" table (≈ 1879): a `stopped-sessions` row (format in one sentence, private, 2.16.0, #731). |
| `SPEC_INTROSPECTION.md` | New `### --stop-all --json (2.16.0, #731)` after `### --restart --json`. A `Schema versioning` bullet **`2.16.0` (#731)** at the top of the list: additive, `schema_version` stays `4`; the `cli_flags` entry `--stop-all` gains `--json` in `sub_options` (and its description); `sandy --stop-all --json` is a new output. |
| `docs/guide/daemon.md` | New subsection `### Stopping every session (--stop-all)` right after the `--restart` subsection (before `## Fleet updates`): what it does, the prompt and `--yes`, `--dry-run`, the record (where, what, that it is private and replaced only by a run that stopped something, that a failed stop is not in it), `--json` with a one-line example, the exit codes, and one sentence that a stop loses what lives outside the bind mounts and sandy does not check whether an agent is busy (linking the `--restart` paragraph that says so). |
| `docs/guide/configuration.md` | The `--stop-all` row (line 129): `Sub-options: --dry-run, --yes, --json`, and "records the sessions it stopped in `$SANDY_HOME/stopped-sessions`". |

No generated file changes: no config key is added and `regen-config-docs.sh` does not
read `cli_flags`. The implementer runs the three `test/regen-*.sh --check` to confirm.
CLAUDE.md, README and `docs/TESTING_PLAN.md` are not changed (step 25 owns the
reboot recipe and the manual check).

## 4. Interfaces

### 4.1 Command, flags, exit codes

```
sandy --stop-all [--dry-run] [--yes] [--json]
```
- `--json` with `--dry-run` → `error "--stop-all: --json reports the sessions a run stopped and --dry-run stops none; use one or the other (sandy --print-state lists the daemon sessions)."`,
  exit `1`, no document, before the Docker check (Question 2).
- An unknown argument: unchanged (`error "--stop-all: unrecognized argument: $1"`,
  exit 1), no document.
- Under `--json`, right after argument parsing: `exec 3>&1 1>&2`. Without `--json`
  nothing moves (Question 3).
- No reachable Docker: unchanged error, exit 1, no document.
- Non-TTY without `--yes` (sessions found): unchanged error, exit 1, **no document**
  (a refusal before acting, like a usage error).
- Exit codes unchanged: `0` every listed session stopped, none found, or the prompt
  answered no; `1` any stop failed, or a usage/refusal error above.

### 4.2 The record `$SANDY_HOME/stopped-sessions` (private, not a contract)

```
# sandy stopped-sessions v1
# written by sandy --stop-all 2.16.0 at 2026-12-23T10:00:00Z; private to sandy, not a contract
web-1a2b3c4d<TAB>claude<TAB>/home/u/web
api-5e6f7a8b<TAB>claude,codex<TAB>/home/u/api
old-3a4b5c6d<TAB>-<TAB>/home/u/old
```
- Line 1 exactly `# sandy stopped-sessions v1` (the version a reader checks).
- Line 2 exactly `# written by sandy --stop-all <SANDY_VERSION> at <UTC>; private to sandy, not a contract`, `<UTC>` from
  `date -u +%Y-%m-%dT%H:%M:%SZ`, taken once per run (UTC rule, §163).
- Then one line per stopped session, in the order they were stopped:
  `<session>\t<agents>\t<workspace>\n`.
  - `<session>`: the `sandy.session` label when it matches
    `[A-Za-z0-9][A-Za-z0-9._-]*`, else `-`.
  - `<agents>`: the value `_sandy_session_recorded_agents` gave (already validated:
    1-4 known agents, comma-joined, spawn order), else `-` (unknown: a reader starts
    the session with its workspace config's agent, as steps 22 and 23 do).
  - `<workspace>`: the `sandy.workspace_path` label, last on the line. A value that
    does not start with `/`, or that contains a tab, newline or CR, is **not
    recorded** (the session is still stopped and reported `stopped`), with
    `warn "Not recording <session> in $SANDY_HOME/stopped-sessions: its workspace label is not an absolute path on one line (<label through _sandy_term_text>)."`
- No field is ever empty (F4). Mode `0600`. Lines end in `\n`.
- Reader rule (for step 25, stated in the comment above the writer): reject the file
  unless line 1 is exactly the version line; skip lines starting `#` and empty lines;
  split each other line on the first two tabs into exactly three non-empty fields;
  skip (and name) a malformed line.

```bash
# Replaces $SANDY_HOME/stopped-sessions with CONTENT (the whole file, ending in
# a newline): mktemp "$SANDY_HOME/.stopped-sessions.XXXXXX", chmod 600, write,
# mv -f onto the path. A link at the path is removed first, never followed; a
# directory or other non-file at the path is refused. On failure: removes its
# temp, warns once per run
#   "Could not write the record of stopped sessions: <path> is not a file."
#   "Could not write the record of stopped sessions in <path>."
# and returns 1. Returns 0 when the path is then a regular file and not a link.
_sandy_stopped_sessions_write CONTENT
```
"Once per run": a global `_SANDY_SS_WARNED=1` after the first warning, so a run of
ten sessions into an unwritable `SANDY_HOME` prints one warning, not ten.

### 4.3 The document (`--json` only)

One line on fd 3 (the caller's stdout), written last, nothing else on stdout:

```json
{"schema_version":4,"results":[{"session":"web-1a2b3c4d","workspace":"/home/u/web","result":"stopped","reason":"stopped"},{"session":"api-5e6f7a8b","workspace":"/home/u/api","result":"failed","reason":"stop failed (exit 5)"}]}
```
- Keys in that order, the four keys step 23's object has (Question 5).
- One element per session the run tried to stop, in that order. `results: []` for
  an empty fleet and for a declined prompt.
- `session`: the `sandy.session` label; empty → the first 12 characters of the
  container id (step 22's fallback); both empty → `null` (unknown).
- `workspace`: the `sandy.workspace_path` label (never empty: such lines are skipped
  by the enumeration, as today). String, never `null`.
- `result` ∈ `stopped` (`--stop` exited `0`), `failed` (any other exit).
- `reason`: `stopped`, or `stop failed (exit N)`. Printable ASCII; not a contract.
- Strings through `_sandy_json_str`; `schema_version` from `$SANDY_SCHEMA_VERSION`.

```bash
# Under --json, prints the document built from the results accumulated so far
# to fd 3. Without --json, does nothing. Always returns 0.
_sandy_stop_all_doc
```
The block accumulates each element as a JSON fragment in `_sa_results` (comma-joined),
so the helper only wraps it.

### 4.4 Order of work inside the block

0. Parse (`--dry-run`, `--yes`, `--json`; else the existing error). Refuse
   `--dry-run`+`--json`. Under `--json`: `exec 3>&1 1>&2`.
1. Docker reachable (unchanged).
2. Enumerate with
   `--format '{{.Label "sandy.session"}}|{{.Label "sandy.workspace_path"}}|{{.Label "sandy.launch_id"}}|{{.ID}}'`,
   read with `IFS='|' read -r _sa_s _sa_w _sa_l _sa_id`; keep the empty-workspace skip;
   add `_sa_lid+=("$_sa_l")`, `_sa_cid+=("$_sa_id")`. Empty output → `info "No daemon sessions to stop."`,
   `_sandy_stop_all_doc`, exit 0.
3. Plan listing, dry-run exit (`info "--dry-run: nothing stopped."`, exit 0, **no
   record write**), prompt (declined → `_sandy_stop_all_doc`, exit 0), non-TTY without
   `--yes` (error, exit 1, no document) — all unchanged except the two doc calls.
4. `_sa_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"`; `_sa_rec=""` (data lines so far).
5. For each session, in order:
   a. `_sandy_session_recorded_agents "${_sa_sess[$i]}" "${_sa_lid[$i]}" _sa_ag`
      (before the stop).
   b. `info "Stopping ..."` (unchanged), then
      `_sa_rc=0; "$0" --stop --workspace "${_sa_ws[$_sa_i]}" >/dev/null 2>&1 3>&- || _sa_rc=$?`.
   c. `_sa_rc = 0`: count it; append `{"session":…,"workspace":…,"result":"stopped","reason":"stopped"}`;
      if `_sa_ag` is empty, `warn "No recorded agent selection for <session> ($_SANDY_RA_WHY); the record leaves its agent to the workspace config."`;
      if the workspace is recordable (4.2) append the line to `_sa_rec`, then
      `_sandy_stopped_sessions_write "<header>$_sa_rec" || true` (whether or not this
      session's line was recordable, once at least one session stopped).
   d. `_sa_rc ≠ 0`: the existing `warn "  failed to stop ..."` gains `(exit $_sa_rc)`;
      count it; append the `failed` element with `stop failed (exit $_sa_rc)`.
6. Summary `info` (unchanged), then `_sandy_stop_all_doc`, exit `1` if any failed,
   else `0`.

Subtlety in 5c: the first write happens at the first successful stop, and it
**replaces** whatever record an earlier run left. If the only stopped session has an
unrecordable workspace, the record is still replaced (header only), so it never
lists sessions an earlier run stopped alongside this run's. (Question 1.)

## 5. Behaviour and edge cases

- **When the record changes** (Question 1): only after a successful stop in a
  non-dry run, and then it is replaced by this run's list so far. Untouched by
  `--dry-run`, a declined prompt, a non-TTY refusal, an empty fleet, a usage error,
  and a run in which every stop failed. So the record answers "what did the latest
  `--stop-all` that stopped anything stop", and a reflexive second `--stop-all` on a
  host with nothing running does not erase what a later restore needs.
- **Incremental.** The record is rewritten after each successful stop, so a run
  interrupted part-way (Ctrl-C, a lost SSH session) leaves a record of every session it
  had stopped. Each rewrite is a whole-file `mktemp` + `mv`, so a reader never sees a
  half-written file. A temp left by a kill between `mktemp` and `mv`
  (`$SANDY_HOME/.stopped-sessions.XXXXXX`) is harmless and is not swept (out of scope).
- **A failed stop is not recorded** (brief). `--stop` exit `4` (the session ended
  between the enumeration and its stop) counts as `failed`, as it does today
  (exit 1); it is not recorded.
- **Unknown agent selection** is recorded as `-` with a warning naming the cause
  (container from before 2.14.0, unreadable marker copy). The session is still
  stopped and recorded: losing it from the record would be worse than restoring it
  with its workspace config's agent (steps 22/23 precedent).
- **The record is private** (brief): documented as "not a contract" in SPECIFICATION
  and the guide; it is not in `--print-state`, `--print-schema` or the host-side path
  contract.
- **A record write failure** warns once and does not change the exit code or any
  `result` (Question 4): every session did stop, and D26's exit rule is about the
  sessions.
- **Link and directory at the path**: a link is removed, never followed (F3); a
  directory is refused with the warning. The host-side write is into `$SANDY_HOME`,
  which no container mounts, so this is defence in depth, as for `.build_failed`.
- **Concurrency**: two `--stop-all`s at once each replace the whole record; the last
  `mv` wins. Not serialised (out of scope).
- **Stream rule**: under `--json` every line the block prints (`printf` plan, `info`,
  `warn`) goes to stderr through the redirect; the `--stop` child gets `3>&-` and its
  output is discarded as today. Without `--json` nothing moves.
- **No busy check (D27).** The block calls `docker ps` only; no `exec`, no tmux, no
  activity read, no `--force`, no `--when-idle`, no `busy` result.
- **Messages**: new lines print labels through `_sandy_term_text`. The existing plan
  listing is not changed.
- **Portability**: `mktemp FILE.XXXXXX`, `chmod 600`, `mv -f`, `date -u +%Y-%m-%dT%H:%M:%SZ`,
  `[ -L ]`, `printf -v`, parameter expansion; no `timeout`, `stat -c`, `sed -i`,
  `realpath`, `date -d`, `grep -P`. No apostrophe in a comment inside a multi-line
  `$( )`. §89 (`test/lint-bash32.sh`) stays clean.

### Questions for the operator

Each is planned for the recommendation. None changes a Decisions row unless it says so.

1. **When is the record replaced?** The brief says "overwritten on each run".
   (a) Replaced at the first successful stop of a run and rewritten after each
   further one; a run that stops nothing (empty fleet, every stop failed, dry run,
   declined prompt) leaves it alone. (b) Replaced by every run that reaches the stop
   loop, even when every stop failed (the record can then be empty). (c) Replaced by
   every run, including an empty fleet (an empty record). (d) Merged: newly stopped
   sessions added to the existing record. (a) never erases a pending restore for a run
   that stopped nothing, and survives an interrupted run; (b)/(c) read "each run" most
   literally but let an accidental second `--stop-all` on a quiet host wipe the list
   a restore needs; (d) contradicts "overwritten" and keeps stale sessions forever.
   **Recommend (a)**, confidence medium. Reversing: the condition in 4.4 step 5c (or a
   write at step 4) and §299(2)/(4); step 25 (not built) reads the same format either way.
2. **`--dry-run --json` together.** The brief's closed list is `stopped`/`failed`, and a
   dry run stops nothing. (a) Refuse the combination (exit 1, `[sandy]` error, no
   document). (b) Print `results: []` (indistinguishable from an empty fleet).
   (c) Add a result `would_stop` (extends the brief's closed list). (a) adds no
   contract surface and can later be relaxed additively; (b) misleads; (c) adds a
   value every consumer must handle, and step 25 would face pressure to mirror it.
   **Recommend (a)**, confidence medium. Reversing: the refusal line, a §299 check and
   the docs; relaxing it later to (c) is additive.
3. **Where the text goes without `--json`.** (a) Stays on stdout as today; moves to
   stderr only under `--json` (step 22's operator answer for `--update-sessions`, an
   existing command). (b) Always stderr (step 23's answer for the new `--restart`).
   `--stop-all` has existed since 2.x, so a pipeline may read its stdout.
   **Recommend (a)**, confidence high. Reversing: the `exec` condition, docs, one
   assertion.
4. **The record cannot be written** (a directory at the path, an unwritable or
   missing `$SANDY_HOME`). (a) Warn once naming the path; exit and `result`s as D26
   says from the stops alone. (b) Exit `1` (CLAUDE.md: a maintenance command exits `1`
   when its goal is unmet). (b) **would amend D26** ("exit `0` when every one ended as
   it should") and would give a document whose results are all `stopped` with exit 1;
   that is the operator's call, not this plan's. **Recommend (a)**, confidence
   medium-high. Reversing: one exit condition, one §299 check, the docs.
5. **The JSON object's keys.** (a) `{"session","workspace","result","reason"}`, the
   object step 23's operator answer fixed, so one consumer parser reads both outputs.
   (b) Add `agents` (what the record holds). The record is private; publishing the
   agents in the document makes it a contract field. **Recommend (a)**, confidence
   high. Reversing before 2.16.0 ships: emitter, docs, a few §299 assertions; after,
   adding a key is additive, removing one bumps `schema_version`.

## 6. Tests

All new checks are in **§299**, one self-contained section: its own fixture dir
`_S299_D="$(cd "$(mktemp -d)" && pwd -P)"`, survives `set -euo pipefail` and the ERR
trap, every expected non-zero run captured as `|| _S299_RC=$?`, every run in a subshell
that first unsets every inherited `SANDY_*`, `_SANDY_*` and credential variable (copy
`_s298_exec`'s list) and runs under `umask 022`. It calls `_fx_schema` at the top (for
T13), uses nothing another section defines, and removes its directory at the end.

**Fakes, all in `_S299_D`:**
- `bin/docker`, logging every call to `docker.log`: `ps` with an argument
  `label=sandy.daemon=true` → `cat ps.txt` if present; anything else exit 0 (bare
  `ps` is the reachability probe).
- `shim` (the run's `$0`): `--stop-all) . "$S299_REAL" "$@"`; `--stop)` record
  `stop <args>` in `events.log`, copy `$SANDY_HOME/stopped-sessions` to
  `snap.<n>` (n = 1, 2, … per stop; `snap.<n>.none` when absent), try
  `echo LEAK >&3 2>/dev/null || true` (fd 3 must be closed), then exit with the content
  of `stoprc/<basename of the workspace>` if present, else `0`.
- `_s299_row SESSION WORKSPACE LAUNCH-ID [AGENTS-JSON]`: appends
  `SESSION|WORKSPACE|LAUNCH-ID|cid<SESSION>000000` to `ps.txt`, and with both a launch id
  and agents writes `sh/sandboxes/SESSION/launch/LAUNCH-ID/sandy-session.json` holding
  `{\n  "agents": AGENTS\n}\n` (as `_s298_row`). Workspaces are paths under `_S299_D`
  (they need not exist: `--stop-all` reads labels only).
- `_s299_run TAG ARGS...`: `bash shim --stop-all ARGS`, stdout → `TAG.out`, stderr →
  `TAG.err`, rc in `_S299_RC`; `_s299_j FILE EXPR` as `_s298_j` but EXPR over `d` and
  `rs = d["results"]`; `_s299_rec` = the path `$_S299_D/sh/stopped-sessions`.
- An "old record" fixture: a file with the v1 header and the line
  `old-00000000<TAB>claude<TAB>/old/ws`, and its sha256 kept for byte comparison.

**What is real and what is faked:** the `--stop-all` block, the record writer, the
recorded-agent reader (against fixture marker copies) and the document are real;
Docker is a stub and `--stop`'s exit status is the shim's (a fake). Nothing here
proves anything about a real Docker daemon or a real teardown.

| # | Criterion (brief, or added) | Check | Proof against |
|---|---|---|---|
| T1 | **Recording**: each stopped session's workspace and recorded agent selection | §299(1): sessions `sA` (`["claude"]`), `sB` (`["claude","codex"]`), `sC` (empty launch id), all stop, `--yes --json`. rc 0; the record's line 1 is exactly `# sandy stopped-sessions v1`, line 2 matches `^# written by sandy --stop-all [^ ]+ at [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z; ` , then exactly the three lines `sA\tclaude\t<wsA>`, `sB\tclaude,codex\t<wsB>`, `sC\t-\t<wsC>` and nothing else; mode `0600` (python `os.stat`), a regular file; stderr has `No recorded agent selection for sC (no sandy.launch_id label)`; no `.stopped-sessions.*` temp left in `sh/` | real writer and reader; stop is a fake |
| T1b | the document | §299(1b): one line, `list(d)==["schema_version","results"]`, `schema_version==4`, `rs` is three objects in stop order with keys exactly `session,workspace,result,reason`, each `result=="stopped"`, `reason=="stopped"`, sessions `sA,sB,sC`, workspaces the three paths | real |
| T2 | **Overwrite**, and replaced only at the first successful stop, then after each | §299(2): the old record present; sessions `sD`, `sE` stop. `snap.1` (taken during `sD`'s stop) is byte-identical to the old record; `snap.2` (during `sE`'s stop) has `sD`'s line and not `old-00000000` nor `sE`; the final record has exactly `sD`, `sE`, and no `old-00000000` | real |
| T3 | **A failed stop is left out**; `failed` results; exit 1 | §299(3): `sF` rc 0, `sG` rc 5, `sH` rc 4 (`stoprc/` files), `--yes --json`. rc 1; record data lines exactly `sF`'s; document `rs[1]=={"session":"sG",...,"result":"failed","reason":"stop failed (exit 5)"}`, `rs[2]["reason"]=="stop failed (exit 4)"`, `rs[0]["result"]=="stopped"`; stderr names `sG` and `exit 5` | real; rc fake |
| T4 | A run where every stop failed leaves the record alone (Question 1) | §299(4): old record present; `sI` rc 5, `--yes`. rc 1; record sha256 equal to the old one | real |
| T5 | **`--dry-run` writes nothing** | §299(5): (a) old record present, two sessions, `--dry-run` → rc 0, record sha256 unchanged, no `stop` event, no temp file; (b) no record, `--dry-run` → no `stopped-sessions` created | real |
| T6 | `--dry-run --json` refused (Question 2) | §299(6): rc 1, `TAG.out` empty, stderr has `[sandy]` and both `--json` and `--dry-run`, `docker.log` empty (refused before the Docker check), no `stop` event, record unchanged | real parser |
| T7 | Empty fleet | §299(7): empty `ps.txt`, old record present, `--yes --json` → rc 0, `TAG.out` is exactly `{"schema_version":4,"results":[]}` plus newline, record unchanged | real |
| T8 | Non-TTY without `--yes` | §299(8): one session, `--json`, stdin `/dev/null` → rc 1, `TAG.out` empty, no `stop` event, record unchanged | real |
| T9 | **Stream rule** (Question 3) | §299(9): for T1, T3, T7 `TAG.out` is exactly one line and stderr holds `sandy --stop-all: ` and `[sandy] Stopping`; rerun T3's fixture without `--json` (`t9plain`): rc 1, `t9plain.out` has `sandy --stop-all: 3 daemon session(s)` and does not parse as JSON (text stays on stdout) | real |
| T10 | The `--stop` child gets no fd 3 (added) | §299(10): across T1-T3, no `TAG.out` contains `LEAK` (the shim's write to fd 3 found it closed) | real |
| T11 | Link and directory at the record path (added) | §299(11): (a) `sh/stopped-sessions` a link to a directory `sh/linkdir`; one session stops → rc 0; `stopped-sessions` is now a regular file, not a link, holding that session; `sh/linkdir` is empty. (b) `sh/stopped-sessions` a directory; one session stops, `--json` → rc 0, document `stopped`, stderr has exactly one `Could not write the record of stopped sessions: ` line (two sessions stopping, so "once per run" is shown), the directory still a directory (Question 4) | real |
| T12 | **No idle/busy check** (D27) | §299(12): every line of `docker.all` (all runs above) starts with `ps` | stub |
| T13 | **Listed** (D24) | §91(1)/(7)/(11)/(12)/(13) unchanged code now cover `--json`; §299(13): from `$_SCHEMA_CACHE`, the `--stop-all` entry's `sub_options == ["--dry-run","--json","--yes"]` and its description names `--json` and `stopped-sessions`; the `  --stop-all` `--help` block (awk from `^  --stop-all` to the next `^  --`) names `--json` | real `--help`/`--print-schema` |
| T14 | Existing behaviour kept | §71b passes unedited (two-field stub lines, the structural grep) | stub |
| T15 | **Documents** | §299(14): SPEC_INTROSPECTION.md has `--stop-all --json (2.16.0, #731)` and a `(#731):** additive` bullet; SPECIFICATION.md has `stopped-sessions` and `#731`; `docs/guide/daemon.md` names `--stop-all --json` and `stopped-sessions`; `docs/guide/configuration.md`'s `--stop-all` row names `--json` (presence only; behaviour is checked above) | docs |

Every check title prints the observed rc, the events and the record's line count, so a
vacuous pass is visible. Each run truncates `events.log`, `docker.log` and removes
`snap.*` before it; `docker.log` is appended to `docker.all` after it.

Mutations to try (each on a scratch copy of the tree, never this checkout); each must
make the named check fail:
- record every listed session, failed ones included → §299(3);
- write `-` for every agent (skip the reader) → §299(1);
- write the record before the loop (or at step 4) → §299(2) (`snap.1` differs) and §299(4);
- write the record only after the loop → §299(2) (`snap.2` lacks `sD`);
- append to the old record instead of replacing it → §299(2);
- write the record under `--dry-run` → §299(5);
- drop the `-L` removal before `mv` → §299(11a);
- warn on every failed write (no once-per-run guard) → §299(11b);
- drop `exec 3>&1 1>&2` → §299(9)/(1b);
- drop `3>&-` from the stop line → §299(10);
- exit 1 on a record write failure → §299(11b);
- emit a document on the non-TTY refusal → §299(8);
- remove `--json` from `sub_options` → §91(13), §299(13);
- move the redirect so it applies without `--json` → §299(9) (`t9plain.out` empty).

## 7. Verification

```sh
bash test/run-tests.sh --only host --sections '§71b,§89,§91,§119,§297,§298,§299'
bash test/regen-config-docs.sh --check && bash test/regen-template.sh --check && bash test/regen-doctor.sh --check
bash test/lint-bash32.sh
bash test/run-tests.sh --host-only     # the gate, once, at the end (600000 ms timeout)
```
(Labels as `--list-sections` prints them, checked: `§71b`, `§89`, `§91`, ...). Then the
mutations in section 6, each on a copy of the tracked tree in the scratch directory
(without `research/` and `images/`; check `df -h /tmp` first), running only
`--sections 299` (and `91` where named) against the copy. Read the diff of the
`--stop-all` block and confirm the stop line still contains
`"$0" --stop --workspace "${_sa_ws[$_sa_i]}"` and the format still starts
`{{.Label "sandy.session"}}|{{.Label "sandy.workspace_path"}}`.

Unverified here, for the operator's host run (a Docker host, not inside sandy): start
two scratch workspaces with `sandy --start` (one with `--agent codex` where its config
names `claude`), run `sandy --stop-all --yes --json`: exit 0, one document with two
`stopped` objects, `$SANDY_HOME/stopped-sessions` mode `600` listing both with
`codex` for the first; `docker ps` with the four-field template prints the launch id
and container id. On macOS also: the same run (BSD `mktemp`, `mv`, `date -u`).

## 8. Deviations

- **D-1. A run that stops nothing does not overwrite the record** (Question 1). The
  brief says "overwritten on each run"; this plan reads "each run that stops
  something", so that a run which changed nothing cannot erase a pending restore.
- **D-2. `--dry-run --json` is refused** (Question 2): the brief's closed list has no
  value for a session a dry run would stop.
- **D-3. The record is rewritten after each stop**, not once at the end: an
  interrupted run keeps the record of what it stopped.
- **D-4. A record write failure warns and leaves the exit code to D26** (Question 4).

## 9. Out of scope

- `--restore-sessions` and any reader of the record (step 25). Step 25 should read
  the record by the rule in 4.2, and remove a session's line once started (its brief);
  nothing here writes or removes lines outside `--stop-all`.
- A busy check, `--force`, `--when-idle`, a `busy` result, or a report of what a stop
  lost (D27, #726).
- Listing the recorded agents in the plan or the dry-run output.
- A daemon container with an empty `sandy.workspace_path` label: skipped silently by
  the enumeration today; unchanged (a later issue could report it).
- Sweeping temp files left by a killed write; serialising concurrent `--stop-all`s.
- Changing the stop's own stdin or its discarded output.

## Operator answers (2026-12-23)

1. **Question 1: (a).** The record is replaced at the first successful stop of a run and rewritten after each further one; a run that stops nothing (empty fleet, every stop failed, dry run, declined prompt) leaves the existing record untouched.
2. **Questions 2-5: as recommended.** (2) `--dry-run --json` together is refused: exit 1, one `[sandy]` error line, no document. (3) Text stays on stdout without `--json` and moves to stderr only under `--json`. (4) A record write failure is a warning; the exit code is decided only by the stops (D26 unchanged). (5) The JSON objects are `{session, workspace, result, reason}`, with no `agents` key.

## Orchestrator additions (2026-12-23)

- **Blocking finding (round 1).** The record's second line is stated exactly, with its `; private to sandy, not a contract` suffix, in SPECIFICATION.md (section 1 `--stop-all` row) and in section 4.2 above; the comment above the writer in `sandy` already had it.
- **Addition A (regression).** The enumeration line `session|workspace|launch_id|id` is no longer split with `IFS='|' read`, which cut a workspace containing `|`. The session is the text before the first `|`, the container id and launch id are the last two `|` fields, and the workspace is what lies between; a line with fewer fields (§71b's two-field stub) still reads. §299(11c) checks the exact `--stop --workspace` argument, the record line and the document for a workspace containing `|`.
- **Addition B.** `docs/guide/daemon.md`: the heading is `### Stopping every session (`--stop-all`)`; only the record and `--json` are marked 2.16.0 in the text. §299(14) checks the new heading.

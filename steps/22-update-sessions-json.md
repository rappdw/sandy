# Step 22: `--update-sessions --json` reports each image's build result, and exits 1 when a required build failed (#729)

Part of #702 (item 6, and the `--update-sessions` half of item 3). Closes #729
(`Fixes #729`, `Part of #702`, per PLAN.md's table). Ships in **2.16.0** (D23); new
prose carries `(2.16.0, #729)`.

**No operator decision is changed by this plan.** D26 and D29 are carried out as
written. Five questions the brief, the issue and D26 leave open are at the end of
section 5 ("Questions for the operator"), each with a recommendation; the plan is
written for the recommended answer to each. **Two existing checks are edited**
(§254(1)/(3) and §91(17)) because D29 and D24 require it; see Deviations. Nothing
here needs a patch file.

## 1. Outcome

`sandy --update-sessions [--dry-run] [--yes] [--json] ...` refreshes images **once
per image**: daemon sessions are grouped by their recorded agent set, and one
`--build-only` child runs per group, started with that set as `--agent`, from one
representative session's workspace, through step 20's per-image locks. Each child
reports what each build phase did (`sandy-base`, `sandy-proxy` when its workspace
runs the proxy, and the agent image) through a private report file. Under `--json`,
stdout carries exactly one document,
`{"schema_version":4,"results":[{"image","sessions","result","reason"},...]}`, with
`result` one of `built`, `current`, `held_back`, `failed`; everything else (plan
table, progress, summary, warnings) goes to stderr. The run exits `1` when any
required build failed, with or without `--json`, on every path after the build
pass (dry run, nothing to restart, aborted prompt, restarts). A held-back optional
rebuild stays `0`. The rolling restarts start each session with its **recorded**
agent selection (`--start --agent <recorded>`), so a session started with
`--agent X` in a workspace whose config names `Y` comes back as `X` (D28). A session
whose agent selection cannot be read (no `sandy.launch_id` label, or no readable
marker copy: started by sandy older than 2.14.0) is refreshed and restarted as
today, with the workspace config's agent, and a warning names it.

## 2. Findings

Checked against the tree at `52a4e45` (branch `step-22-update-sessions-json`).

**F1. The dispatcher today** (`sandy` ≈ 20116-20437, `if [ "$SANDY_UPDATE_SESSIONS" = "true" ]; then` to its `fi`):
enumerate (`_sandy_update_enum_sessions`, one `docker ps`, `cid|session|workspace|image`),
scope filter, step 2 = **one `--build-only` child per session** (missing workspace
and #636 judge first, then the backgrounded child with the done-marker poll and the
20 s heartbeat), steps 3-4 staleness (`_sandy_image_stale` on the agent,
`_sandy_update_proxy_stale` on the sidecar) and the idle gate, step 5 the plan table
(`printf` to **stdout**), `--dry-run` → `exit 0`, nothing to restart → `exit 0`,
prompt / non-TTY refusal (`exit 1`), step 6 restarts as
`"$_sandy_self" --stop --workspace W` then `SANDY_UPDATE_RESTART=1 "$_sandy_self" --start --workspace W`
(**no `--agent`**, so the workspace config decides the agent: #702 item 3 confirmed
by reading), step 7 summary, `exit 1` only for a failed restart. A failed build sets
`_upd_build_failed[i]=1` (plan reason `skip (build failed)`) and never changes the
exit code. SPEC §1 line 97 and `docs/guide/daemon.md` document that.

**F2. What `--build-only` builds** (≈ 23830-24227): Phase 1 `sandy-base` (always),
Phase 1.5 `sandy-proxy` (only when `_SANDY_PROXY_ON`, from the workspace's egress
config), Phase 2 the agent image `IMAGE_NAME`, then
`info "Build complete. Exiting (--build-only)."` and `exit 0` before the skills and
project phases. Outcomes per phase, read from the code:
- up to date → `info "... up to date."`;
- rebuilt by another sandy while this one waited (step 20,
  `_sandy_image_built_meanwhile`) → `_sandy_image_reused_msg`;
- `_sandy_build_allowed` false with an existing image → warns and continues (no
  `else` branch exists today in any phase; the `elif` just falls through);
- agent: failed-rebuild backoff (`_sandy_build_fail_recent`) → warns and continues;
- agent: optional rebuild failed with an old image → `rm -f "$HASH_FILE"` + record,
  continues;
- **exits 1**: agent required build failed (`error ... and no previous image exists.`
  then `exit 1`), `_sandy_build_allowed` with no image (`exit 1`), `_sandy_image_lock`
  wait timeout (`exit 1`), and any failing base/proxy `docker build` (no `||`, so
  `set -e` ends the child with docker's status).
So "required build failed" is exactly "the child exited non-zero", and every
held-back case is a child that exited 0.

**F3. The agent image is a function of the agent set only.** `IMAGE_NAME` (≈ 21722):
more than one agent → `sandy-full`, else one image per agent; the Dockerfiles are
generated from sandy itself, not from workspace config (`generate_dockerfile_full`
installs every agent regardless of selection; grep of the generators shows no
`SANDY_AGENT`/`_sandy_agent_has` use). **But the update checks are per selected
agent** (`_sandy_agent_has claude && _check_claude_update ...`, ≈ 24160), so a
`--build-only --agent claude,codex` never looks for a gemini release. Grouping two
combos that share `sandy-full` under one child would hide a release of an agent only
one of them runs. Hence the group key is the **sorted agent set**, not the image
name: single-agent sets are exactly one group per image; combos get one child per
distinct set (several children may check `sandy-full`; it is still built at most
once, by the hash file and step 20's lock).

**F4. The recorded agent selection already exists.** Every agent run carries the
label `sandy.launch_id` (2.14.0, #685; SPEC line 390), and the per-launch marker copy
`$SANDY_HOME/sandboxes/<session>/launch/<id>/sandy-session.json` holds
`"agents": ["claude","codex"]` (writer ≈ 30515-30522: the resolved `SANDY_AGENT`,
after `--agent`, in spawn order, no space after commas). `--print-state` already
reads that exact copy for `container_workspace_path` (#689, ≈ 7201) through
`_sandy_ps_act_reg` (every directory on the way is a non-link directory, the file a
regular non-link readable file). `_sandy_ps_marker_read DIR` (≈ 6603) reads
`DIR/sandy-session.json` and sets `_SANDY_MK_AGENTS` to the bracketed list. Both are
defined before every dispatcher. No new label is needed. Sessions an older sandy
started have no label, so the fallback in section 5 is needed.

**F5. `info` and `warn` print to stdout** (`sandy` line 648-650; only `error` goes to
stderr), and the plan table and summary are plain `printf` to stdout. So "stdout is
the JSON document alone" needs a redirect of the whole dispatcher, not a hunt for
each print. Ran here (bash 5.2):
`bash -c 'exec 3>&1 1>&2; echo to-stderr; printf "json\n" >&3' 2>/dev/null` printed
only `json`; `( echo child ) 3>&-` with no fd 3 open runs and returns 0; with
`IFS='|' read -r a b c d e <<< "c|s|w|i"`, `e` is empty and `d` is `i` (so adding a
fifth `docker ps` field at the **end** keeps every existing 4-field stub working).
No other code reached by this dispatcher uses fd 3 (`grep -n '>&3\|3>&\|exec 3' sandy`:
one unrelated container-side close at ≈ 16909).

**F6. `--json` must not be stolen from agents.** The main parse loop
(`REMAINING_ARGS=()` … `done`, ≈ 14398-14463) forwards any unknown flag to the agent
(codex's `exec --json`, for one, is a real agent flag). `--json` today reaches the
agent. The new arm must **both** set a variable and keep forwarding:
`--json) SANDY_UPDATE_JSON=true; REMAINING_ARGS+=("$1") ;;`. The dispatcher never
forwards `"$@"`, so the extra element is inert there.

**F7. §91 derives `--update-sessions`' sub-options mechanically** (run-tests.sh ≈
6877-7030, step 21): it maps each main-loop case label to the `SANDY_[A-Z_]+=`
variables assigned in its arm, then collects `$SANDY_*`/`${SANDY_*}`/`WORK_DIR`
reads inside the dispatcher block. So the arm above plus a `$SANDY_UPDATE_JSON` read
in the block makes §91(15) **require** `--json` in the array; §91(17) hard-codes the
old array and must be updated (Deviations). Consequences for the implementer: the
dispatcher block must **not** read `$SANDY_AGENT_OVERRIDE` (that would add `--agent`
to the required list) and the new internal variable must not start with `SANDY_`
(`_SANDY_UPD_BUILD_REPORT` starts with `_`, which the regex `\$\{?(SANDY_...)` does
not match). `--json` is already in `_S91_SUBOPT` (via `--accounts`), so no allowlist
edit.

**F8. Existing checks pin dispatcher text** (grep of `test/run-tests.sh` for `_upd_`
and the dispatcher's messages), and must stay green unedited:
- §76 (≈ 5208-5221) greps the source for `2>&1 || _upd_rc=$?`,
  `mv -f "$_upd_done.tmp" "$_upd_done"; } &`, `while [ ! -f "$_upd_done" ]; do`,
  `still refreshing $_upd_sess` and **`) </dev/null >"$_upd_build_log"`** (so nothing
  may go between `)` and `</dev/null`, e.g. a `3>&-`).
- §254(3) (≈ 33562) `sed`s exactly one line ending
  ` </dev/null >"$_upd_build_log" 2>&1 || _upd_rc=$?` and asserts the copy differs by
  one line.
- §268(16u/16v) (≈ 36875) extracts, with `awk`, from the comment line
  `# #636: a session an older sandy started` to the first line that is exactly
  eight spaces + `fi`, and runs it inside `for _upd_i in 0; do ... done` with
  `_upd_build_failed=() _upd_refused=() _upd_sess _upd_ws` preset. That block must
  stay verbatim, at the same indentation, inside a per-session loop over `_upd_i`.
- §71, §233 grep `Refreshing images for <session>` (§233 counts 3 for 3 sessions);
  §254 greps `Build failed for <session>` and a plan line `skip (build failed)`;
  §233(3) greps `sessA: Not retrying...` / `sessB: Skipping the agent image rebuild`.
  None of their fixtures has a launch marker, so under this plan they take the
  fallback (one child per session, no `--agent`): exactly today's behaviour and
  messages. Their stubs print four `docker ps` fields (F5).
- §254(1) and §254(3) assert **rc 0** for a required build failure (stub: build exits
  1, `image inspect` exits 1). D29 makes that `1`. These two assertions are edited
  (Deviations).

**F9. Step 20's lock is reached by the children unchanged.** `_sandy_image_lock`
(≈ 23666) is called inside each phase when it would build, and on timeout prints
`Gave up waiting for sandy (pid P) to finish building IMG after Ns; not building it alongside.`
and exits 1. `_SANDY_BUILD_LOCK_WAIT_S` is read from the environment
(≈ 23646), so a test can shorten it for the children. §296 (run-tests.sh ≈ 45425)
shows how to plant a lock held by a live process: `sleep 60 & pid=$!`,
`eval "$(sed -n '/^_sandy_pid_start() {/,/^}$/p' "$SANDY_SCRIPT")"`,
`_sandy_pid_start "$pid" start`, `mkdir -m 700 -p "$SH/build-locks/.sandy-codex.lock"`,
`printf '%s\n%s\n' "$pid" "$start" > .../owner`.

**F10. Proxy sidecar presence.** `_sandy_update_proxy_stale SESS` (≈ 20090) does a
typed `docker inspect --type container -f '{{.Id}}|{{.Config.Image}}' sandy-proxy-<sess>`
and accepts it only when the image reference is `sandy-proxy`; §178 tests it through
the dispatcher. Its first half can be split into a presence helper without changing
§178's behaviour.

**F11. The `--start` client under a stub** (≈ 19579-19700): it forks the supervisor
with `nohup env SANDY_DAEMON_SUPERVISOR=1 SANDY_DAEMON_LOG=<log> ... "$0" <reexec args>`
(the re-exec args carry `--agent "$SANDY_AGENT_OVERRIDE"`), then polls, wall clock,
up to 600 s; it stops within about a second when `<log>.fatal` exists (exit 6). The
supervisor is the real launch path; `_fx_a6`'s docker stub (run-tests.sh ≈ 459) shows
a supervisor reaching its agent `docker run -d` under a stub, given a fixture
credential (`ANTHROPIC_API_KEY=sk-...`; step 04 makes a credential-less daemon refuse).
That is the observation point for the recorded-agent check (section 6, T9).

Dead ends for the implementer:
- Do not group by the `docker ps` image column: once a tag moves, `docker ps` shows a
  raw sha for a stale container (the `_sandy_image_stale` comment, ≈ 7900), and a
  skills or project session's image is not what `--build-only` builds.
- Do not group combos by image name (F3).
- Do not parse the child's log for results: `error()` adds no "ERROR" word, `info`
  lines are not a contract, and docker output is interleaved. Use the report file.
- Do not add `3>&-` between `)` and `</dev/null` on the child line (§76). Put it
  inside the subshell if at all.
- Do not touch the skills or project phases: `--build-only` exits before them.
- Do not read the sandbox-level `sandy-session.json` as the recorded agent: it is the
  last launch's, not necessarily this container's.

Not checkable here (Platform caveats): a real Docker daemon (`docker ps --format
'{{.Label "sandy.launch_id"}}'` is the same Go-template form the existing format
already uses for three labels, so it is taken as valid), and macOS (nothing here is
platform-specific beyond the portability rules; listed for the Mac run).

## 3. Files

| File | Change |
|---|---|
| `sandy` | (a) main parse loop: `SANDY_UPDATE_JSON=false` default beside `SANDY_UPDATE_YES`, and the `--json` arm (F6). (b) Three helpers defined right after `_sandy_ps_marker_read_cmd` (≈ 6690, so later steps' fast paths can use them): `_sandy_session_recorded_agents`, `_sandy_agents_image`, and nothing else there. (c) `_sandy_build_report` defined immediately above `_sandy_build_allowed()`; report calls in Phases 1, 1.5 and 2, in `_sandy_build_allowed`'s no-image exit and in `_sandy_image_lock`'s timeout exit (section 4.3). (d) The launch path's image selection (≈ 21722) calls `_sandy_agents_image` instead of its own `case`, so there is one mapping. (e) `_sandy_update_enum_sessions` gains a fifth field, `{{.Label "sandy.launch_id"}}`, at the end. (f) `_sandy_update_proxy_cid` split out of `_sandy_update_proxy_stale` (which keeps its signature and behaviour). (g) The dispatcher restructured as section 4.4. (h) `cli_flags` entry for `--update-sessions` (≈ 7523): description and `sub_options`. (i) `--help` text (≈ 14225). |
| `test/run-tests.sh` | New section **§297** (next free number, D7). Edit §91(17)'s expected array (and its check title). Edit §254(1) and §254(3): expected rc `0` → `1`, and §254(1)'s title text ("it exits 0 (the documented contract...)" → "it exits 1 (D29: a required build failed)"). No other existing check changes. |
| `SPECIFICATION.md` | §1 "Maintenance Flags" `--update-sessions` row (line 97): synopsis gains `[--json]`; "per session, run that workspace's `sandy --build-only`" → once per recorded agent set; the recorded agent on restart; the exit code (D29); the `--json` document by reference to SPEC_INTROSPECTION.md; the sentence "A session whose image build fails ... does not change the exit code" replaced. §5 B8 G5 paragraph (line 750): "each session's `--build-only` child" → each group's. §8 #299 paragraph (line 1030): "The per-session `--build-only` refresh runs the proxy build phase" → the group's child, from a session that has a sidecar. Labels section (≈ 390): `sandy.launch_id` is also read by `--update-sessions` to find the recorded agent. |
| `SPEC_INTROSPECTION.md` | New `### --update-sessions --json (2.16.0, #729)` after `### --accounts`: the envelope (D26), the object fields, the closed `result` list, `reason` not a contract, `sessions` semantics, exit codes, stream rule. A `Schema versioning` bullet **`2.16.0 (#729)`**: additive, `schema_version` stays `4`; `cli_flags` `--update-sessions` gains `--json` in `sub_options`. |
| `docs/guide/daemon.md` | "Fleet updates" section: once per image (per agent set), the recorded agent on restart, `--json` with an example and the four results, the new exit code rule (replacing "it does not change the exit code"). |
| `docs/guide/configuration.md` | Row for `--update-sessions` (line 130): sub-options gain `--json`. |

No generated file changes: no config key is added, and `regen-config-docs.sh` does not
read `cli_flags`. The implementer runs the three `test/regen-*.sh --check` to confirm.
CLAUDE.md is not changed (no rule or gotcha changes).

## 4. Interfaces

### 4.1 Flag and messages

- `--json` — sub-option of `--update-sessions` only. Elsewhere it is forwarded to the
  agent as today.
- `cli_flags` `--update-sessions`: `sub_options` becomes
  `["--dry-run","--idle-for","--json","--rebuild","--workspace","--yes"]` (byte-sorted);
  description's prose ends `Sub-options: --dry-run, --yes, --idle-for <minutes>, --rebuild, --workspace, --json (one JSON document of per-image build results on stdout).`
- `--help`: the `--update-sessions` entry's sub-option list gains `--json`, wrapped
  like its neighbours.

### 4.2 Helpers (new)

```bash
# Sets VAR to the session's recorded agent set, comma-joined in spawn order
# ("claude" or "claude,codex"), or "" when it cannot be read; sets _SANDY_RA_WHY
# to the cause when "". Never prints, always returns 0. No process, except
# what _sandy_ps_marker_read starts.
_sandy_session_recorded_agents SESSION LAUNCH_ID VAR
```
- `SESSION` must match `^[A-Za-z0-9][A-Za-z0-9._-]*$` and not be `.`/`..`;
  `LAUNCH_ID` must match `^[A-Za-z0-9]{1,64}$` (the activity record's rule). Else
  `""`, `_SANDY_RA_WHY="no sandy.launch_id label"` (empty id) or `"unusable session label"`.
- File: `$SANDY_HOME/sandboxes/$SESSION/launch/$LAUNCH_ID/sandy-session.json`,
  accepted only through
  `_sandy_ps_act_reg "$f" "$SANDY_HOME/sandboxes" "$SANDY_HOME/sandboxes/$SESSION" "$SANDY_HOME/sandboxes/$SESSION/launch" "$SANDY_HOME/sandboxes/$SESSION/launch/$LAUNCH_ID"`.
  Else `_SANDY_RA_WHY="no marker copy for launch $LAUNCH_ID"`.
- Parse `_SANDY_MK_AGENTS` (`_sandy_ps_marker_read` on the launch dir): strip `[`,
  `]`, `"` and spaces; split on `,`; every token in
  `claude gemini codex opencode grok mirror antigravity`, no duplicate, 1 to 4 tokens.
  Else `_SANDY_RA_WHY="the marker records no valid agent list"`.

```bash
# Sets VAR to the agent image for a validated agent set: sandy-full for two or
# more agents, else sandy-claude-code / sandy-gemini-cli / sandy-codex /
# sandy-opencode / sandy-grok / sandy-mirror / sandy-antigravity. "" for anything
# else. printf -v, no fork.
_sandy_agents_image AGENTS VAR
```
The launch path's selection (≈ 21722) becomes
`_sandy_agents_image "$SANDY_AGENT" IMAGE_NAME` with the same results (the `case`
there has no default branch today; an invalid agent was already refused above it).

```bash
# Child side. A no-op unless SANDY_BUILD_ONLY=true and _SANDY_UPD_BUILD_REPORT is
# an absolute path to an existing regular file that is not a link. Appends one
# line ROLE<TAB>IMAGE<TAB>STATE<TAB>REASON; tabs, CR and LF in REASON become
# spaces. Always returns 0.
_sandy_build_report ROLE IMAGE STATE REASON
```
- `ROLE` ∈ `base`, `proxy`, `agent`. `STATE` ∈ `checking`, `built`, `current`,
  `held_back`, `failed`.
- `_SANDY_BUILD_PHASE_ROLE` (global): set by each phase where it writes `checking`, so
  the shared exits (`_sandy_build_allowed`, `_sandy_image_lock`) can report with the
  right role without being told.
- `_SANDY_UPD_BUILD_REPORT` is internal and env-only: no metadata row, never read from
  a config file (the loader only exports keys on the tier lists), set by the
  orchestrator only as a prefix on its `--build-only` child.

```bash
# Sets VAR to the session's proxy sidecar container id ("" when none), with
# exactly the gates _sandy_update_proxy_stale has today (typed inspect of
# sandy-proxy-<SESSION>, .Config.Image reference must be sandy-proxy).
_sandy_update_proxy_cid SESSION VAR
```
`_sandy_update_proxy_stale SESSION` keeps printing `true|false|null|none`, now as
"cid empty → `none`, else `_sandy_image_stale "$cid"`".

### 4.3 What the child reports (reason strings are not a contract)

Each phase writes `checking` first (Phase 1 before its hash test; Phase 1.5 inside
`if [ "$_SANDY_PROXY_ON" = true ]`, before its hash test; Phase 2 right after
`HASH_FILE=`), then exactly one final line on every path that continues:

| Phase path | STATE | REASON |
|---|---|---|
| hash and image fine (the `else` with "... up to date.") | `current` | `up to date` |
| `_sandy_image_built_meanwhile` true | `built` | `built by sandy pid <B> while this refresh waited` / `built by sandy pid <B> meanwhile` (as `_SANDY_IMGLOCK_WAITED`) |
| base/proxy built | `built` | `rebuilt` |
| agent built | `built` | `rebuilt`, or `rebuilt for <_SANDY_AGENT_BUILD_TARGET>` when non-empty |
| `_sandy_build_allowed` false, image exists (new `else` branch in each phase) | `held_back` | `build resources unreachable (<_SANDY_BUILD_NET_WHY>); kept the existing image` |
| agent backoff (`_sandy_build_fail_recent`) | `held_back` | the `_SANDY_BUILD_BACKOFF_NOTE` text |
| agent optional rebuild failed, old image kept | `held_back` | `rebuild failed (docker build exit <N>); kept the existing image` |
| agent required build failed (before its `exit 1`) | `failed` | `build failed (docker build exit <N>) and no previous image exists` |
| `_sandy_build_allowed`, no image (before its `exit 1`) | `failed` | `build resources unreachable (<why>) and no image to fall back to` |
| `_sandy_image_lock` timeout (before its `exit 1`) | `failed` | `gave up waiting for sandy (<pid P / no holder recorded>) to finish building it after <S>s` |

A base or proxy `docker build` that fails ends the child through `set -e` with no
final line; the parent derives that (4.4 step 2c). Do not convert those builds to
`|| ...`: their exit behaviour stays as it is.

### 4.4 The dispatcher (order of work)

0. **Stream.** First statement in the block:
   `if [ "$SANDY_UPDATE_JSON" = true ]; then exec 3>&1 1>&2; fi`. Define
   `_upd_finish RC` (a function inside the block): if any group failed and `RC` is
   0, `RC=1` and `error "<n> required image build(s) failed: <image list>; exiting 1."`;
   under `--json` print the document (4.5) to fd 3; remove the run's private temp
   dir; `exit "$RC"`. Every `exit` after step 1 goes through it.
1. **Enumerate** with the fifth field; `read -r _upd_c _upd_s _upd_w _upd_i _upd_l`;
   keep `_upd_lids[]`. Empty, or empty after the scope filter → `_upd_finish 0`
   (`results: []`), after the existing `info` line.
2. **Prepare** (`_upd_tmp="$(mktemp -d)"`, `chmod 700`).
   - 2a. **Per-session loop** `for ((_upd_i = 0; _upd_i < _upd_n; _upd_i++)); do`:
     set `_upd_ws`, `_upd_sess` as today; the missing-workspace block and the `#636`
     block **verbatim** (F8); then `_sandy_session_recorded_agents` into
     `_upd_agents[i]` (on `""`: `warn "  $_upd_sess: no recorded agent selection ($_SANDY_RA_WHY); refreshing and restarting it with its workspace config's agent."`);
     `_sandy_update_proxy_cid` into `_upd_pcid[i]`; group key: the agent set sorted
     and comma-joined, or `?<i>` when unknown. Groups keep first-seen order.
     Representative: the first session of the group with `_upd_pcid` non-empty, else
     the first. The child's `--agent` value is the representative's recorded set (as
     recorded, spawn order).
   - 2b. `--rebuild`: `_sandy_clear_build_cache` once, unchanged.
   - 2c. **Per-group loop.** Set `_upd_i` to the representative's index and
     `_upd_sess`/`_upd_ws` from it; `info "Refreshing images for $_upd_sess ($_upd_ws)..."`
     (unchanged text), plus, when the group has more than one session,
     `info "  (image <img>, also used by: <s2>, <s3>)"`. Then today's child block,
     unchanged except: `_upd_build_args=(--build-only)` plus `--agent "$sel"` when
     known; a fresh report file `"$_upd_tmp/g<g>.report"` (`: >` it); the child line
     `( cd "$_upd_ws" && _SANDY_UPD_BUILD_REPORT="$_upd_rep" "$_sandy_self" "${_upd_build_args[@]}" 3>&- ) </dev/null >"$_upd_build_log" 2>&1 || _upd_rc=$?`.
     The B8 G7 note and the `Build failed for $_upd_sess` tail are unchanged. Child
     rc = the done marker's value (missing → 1, as today).
   - 2d. **Derive the group's results** from its report (lines whose fields fail
     validation are ignored with one `warn` naming the file): per image, its last
     line. A last line of `checking` → `failed`, reason
     `build failed: sandy --build-only exited <rc>: <last sandy line>` (rc ≠ 0) or
     `the refresh reported no result` (rc 0). When rc ≠ 0 and the group's expected
     agent image (from `_sandy_agents_image` of the representative's set) has no
     line: `failed`, `not checked: the refresh stopped at <first failed image> (<its reason>)`,
     or, when the report is empty,
     `sandy --build-only exited <rc> before checking any image: <last sandy line>`;
     for an unknown set the image is `null`. When rc ≠ 0 and nothing came out
     `failed`, the agent image is `failed` with
     `sandy --build-only exited <rc> after reporting its images`. "Last sandy line":
     the last log line starting `[sandy] `, prefix removed. Every reason goes
     through `_sandy_term_text` and is cut to 300 bytes.
     **The group failed** when rc ≠ 0 or its agent image came out `failed`; then
     every session of the group gets `_upd_build_failed[i]=1` (plan reason
     `build failed`, as today).
   - 2e. **Merge into the image list** (first-appearance order). Sessions per image:
     `base` → every session of each group that reported it; `proxy` → the sessions
     with a sidecar of each group that reported it; `agent` (and the `null` image) →
     the group's sessions. Union, enumeration order, no duplicates. Result per
     image: for `agent`/`null`, `failed` from any group sticks; otherwise, for every
     role, the **last result other than `current`** across groups, else `current`;
     the reason travels with the result it came from. Print a text summary
     (`Images:` then `  <image>: <result> (<reason>)` per image).
3. Steps 3-5 unchanged (staleness, idle, plan table).
4. `--dry-run` → `_upd_finish 0`; nothing to restart → `_upd_finish 0`; prompt
   declined → `_upd_finish 0`; non-TTY without `--yes` → `_upd_finish 1`.
5. Restarts: `--stop` unchanged; the start becomes
   `SANDY_UPDATE_RESTART=1 "$_sandy_self" --start --workspace "$_upd_ws" ${_upd_agents[$_upd_i]:+--agent "${_upd_agents[$_upd_i]}"} 3>&- >/dev/null 2>&1`
   (and `3>&-` on the `--stop` child). Summary unchanged, then
   `_upd_finish 1` when a restart failed, else `_upd_finish 0`.

So: **exit 1** ⇔ a restart failed, or the non-TTY refusal, or any group failed (D29);
**exit 0** otherwise, `held_back` included.

### 4.5 The document

One line on stdout, nothing else, under `--json` only:

```json
{"schema_version":4,"results":[
 {"image":"sandy-base","sessions":["/home/u/a","/home/u/b","/home/u/c"],"result":"current","reason":"up to date"},
 {"image":"sandy-claude-code","sessions":["/home/u/a","/home/u/b"],"result":"built","reason":"rebuilt for claude@2.1.300"},
 {"image":"sandy-codex","sessions":["/home/u/c"],"result":"failed","reason":"build failed (docker build exit 17) and no previous image exists"}]}
```
(shown wrapped; emitted on one line). `schema_version` is `$SANDY_SCHEMA_VERSION`.
Keys in that order. `image` a string or `null` (unknown, never "not applicable").
`sessions` the sessions' workspace paths (`sandy.workspace_path`), `_json_kv_str`
escaping as `--print-state` does. `result` ∈ `built`, `current`, `held_back`,
`failed`. `reason` a non-empty string of printable ASCII. `results: []` when there is
no daemon session (in scope). A failure before the dispatcher starts (an argument
error, no reachable Docker) prints no document and exits non-zero, as every command
does today.

## 5. Behaviour and edge cases

- **`--json` is consumed only by `--update-sessions`** and still forwarded otherwise
  (F6). Under `--update-sessions` it is inert in `"$@"`.
- **Everything but the document goes to stderr under `--json`**, including the
  plan table, the summary, the heartbeat, the prompt (already stderr), and warnings.
  Without `--json` the text stays where it is today (Question 5).
- **Once per image.** A group's child checks base and proxy too, but those are hash
  comparisons; each image is built at most once per pass (hash files + step 20's
  lock). The agent update checks (`docker run --rm --entrypoint cat <image>` + one
  `curl`) run once per agent set instead of once per session.
- **Representative's workspace config governs its child**: its egress setting decides
  whether the proxy phase runs (hence the sidecar preference), and its `SANDY_OFFLINE`
  whether update checks run. A group whose representative is offline skips the
  checks for every session in it. Documented in SPEC; not worked around.
- **Sessions whose workspace is missing or refused** are never representatives and
  appear in no `results` entry; they are skipped exactly as today, with today's
  warning, and do not change the exit code (Question 1).
- **Restart uses the recorded set** even when the workspace config changed since:
  that is D28's "recorded agent selection". A user who wants the config's agent
  stops and starts the session by hand.
- **Unknown recorded agent** → today's behaviour for that session (own child, no
  `--agent` on the build or the restart) plus the warning (Question 3).
- **A failed build never stops the pass**: every other group still builds and every
  restart candidate not depending on it is still planned.
- **Skills and project sessions** are refreshed through their agent image as today;
  `--build-only` does not rebuild a skills or project image, so such a session's
  staleness is judged against an image this pass did not touch (pre-existing; out of
  scope).
- **`--rebuild`** is unchanged: cleared once, children without it.
- **Reasons are printable ASCII**; workspace paths are JSON-escaped like
  `--print-state`'s `workspace_path` (same pre-existing limit for control bytes).
- **Portability:** host-side shell, bash 5, BSD userland: `mktemp -d`, `chmod`,
  `read`, `printf -v`, parameter expansion, `tail -n 1`, `sed -E`; no `timeout`,
  `grep -P`, `sed -i`, `realpath`. No apostrophe in a comment inside a multi-line
  `$( )`. §89 (`test/lint-bash32.sh`) must stay clean.

### Questions for the operator

Each is planned for the recommendation. None changes a Decisions row.

1. **A session whose workspace is missing or refused (#636): in the results or not?**
   (a) Leave it out of `results`; it is skipped with today's warning, exit unchanged
   (`0` unless something else fails). (b) Report its image as `failed` ("no usable
   workspace to build it from"), exit `1`. (a) matches D29's words (it is not a build
   that failed) and today's cron behaviour; such a session can never be restarted
   anyway, and step 25 judges workspaces per session itself. (b) makes it visible to a
   JSON consumer, at the cost of a red cron every night until the operator removes the
   sandbox, and of a `failed` that is not a build failure. **Recommend (a)**,
   confidence medium. Reversing: one branch in step 2a/2e, one check in §297, two doc
   sentences.
2. **What `sessions[]` holds.** (a) Workspace paths, the argument every per-session
   command takes (`--restart --workspace P`, step 23) and `--print-state`'s
   `workspace_path`. (b) Session (sandbox) names, `sandy.session`, a safe charset with
   no escaping question. (c) Objects `{session, workspace}`, against the brief's
   `"sessions":[...]`. **Recommend (a)**, confidence medium: a consumer acts on a
   workspace; names are one `--print-state` join away. Reversing before 2.16.0 ships:
   one emitter line and the docs; after: a contract change.
3. **No recorded agent selection** (sessions from sandy older than 2.14.0, or an
   unreadable marker copy). (a) Refresh and restart with the workspace config's agent,
   as today, with a warning naming the session and the cause. (b) Skip the restart
   (reason `agent selection unknown`). (a) keeps old fleets updating; (b) never
   restarts a session as the wrong agent but leaves it stale until restarted by hand.
   **Recommend (a)**, confidence medium-high (it is no worse than today and says so).
   Reversing: one branch in step 5 of 4.4 and one check.
4. **Which images are reported.** (a) `sandy-base`, `sandy-proxy` and every agent
   image the pass checked. (b) Agent images only, with base and proxy failures folded
   into each agent image's reason. (a) is what the pass actually builds, and the
   proxy is an image a sidecar runs (#299); (b) is one object per session group,
   simpler for step 25. **Recommend (a)**, confidence medium. Reversing: the merge in
   step 2e and a few §297 assertions.
5. **The text report without `--json`.** D26 says "The text report goes to stderr and
   is not a contract", in the context of `--json`. (a) Move it to stderr only under
   `--json` (this plan). (b) Always stderr. (a) changes nothing for people who pipe
   or grep today's output; (b) is uniform across D26 commands but moves the plan
   table of every existing `--update-sessions` user. **Recommend (a)**, confidence
   medium. Reversing: one line (`exec 1>&2` unconditionally) and the docs.

## 6. Tests

All new checks are in **§297** (one self-contained section: its own `mktemp -d`
fixture, its own stubs, `unset` of every inherited `SANDY_*`/credential variable in
each run's subshell as §233 does, survives `set -euo pipefail` + the ERR trap, every
expected non-zero run captured as `&& rc=0 || rc=$?`). Fakes, in the section's own
directory: a `docker` stub (answers `ps` with a fixture list of five fields; `inspect
-f '{{.Image}}|{{.Config.Image}}'` per container from fixture files so a test can make
a session stale or current; `inspect --type container sandy-proxy-*` → nothing (no
sidecars; `SANDY_EGRESS=off`); `image inspect` present or absent per image from a
fixture list; `build -t IMG` logged to `builds.log`, failing with 17 for images in a
fixture list; `run --rm --entrypoint cat IMG ...` logged to `probes.log`, printing
`1.0.0`), a `curl` stub (registry / debian reachability `0`, the claude release URL
answers `1.0.0` so no update is found), `_sleep_stub` from the suite (the poll's
`sleep 1`), and launch-marker fixtures written by the test under
`$SANDY_HOME/sandboxes/<sess>/launch/<id>/sandy-session.json` containing
`"agents": [...]`. **Everything below is proven against a stubbed `docker` and `curl`
with the real `sandy` (dispatcher, real `--build-only` children, real lock code);
nothing proves anything about a real Docker daemon.**

| # | Criterion (brief, or added) | Check | Proof against |
|---|---|---|---|
| T1 | Per image, `built` | §297(1): fresh `SANDY_HOME`, two claude sessions → `sandy-base` and `sandy-claude-code` are `built`, sessions list both workspaces | stub |
| T2 | `current` | §297(2): the same run again → both `current`, reason `up to date`, rc 0 | stub |
| T3 | `held_back`, exit 0 | §297(3): image present, `.build_hash` removed, claude build fails 17 → `sandy-claude-code` `held_back`, reason names exit 17, rc 0; same with the backoff record on a second run (`held_back`, reason starts `The sandy-claude-code rebuild failed`) | stub |
| T4 | `failed`, exit 1 with and without `--json`, and on the nothing-to-restart path | §297(4): `sandy-codex` absent and its build fails 17 → `failed`, reason `build failed (docker build exit 17) and no previous image exists`, rc 1 under `--dry-run --json`; rc 1 under `--dry-run` without `--json` and a stderr line naming `sandy-codex`; rc 1 under `--yes` with nothing stale (path "Nothing to restart"); the claude image in the same run is not `failed` (the pass went on) | stub |
| T5 | Once per image, by recorded agent set | §297(5): sessions B (marker `claude`, workspace config `SANDY_AGENT=codex`), A (marker `claude`), C (marker `codex`), in that `ps` order, `SANDY_AUTO_APPROVE_PRIVILEGED=1`, update checks on (`SANDY_OFFLINE` unset) → `Refreshing images for` appears twice; `probes.log` has exactly one probe of `sandy-claude-code` and one of `sandy-codex`; `sandy-claude-code` sessions are `[wsB, wsA]` and `sandy-codex` `[wsC]` | stub |
| T6 | Through step 20's lock | §297(6): a lock for `sandy-codex` held by a live `sleep` (F9), `.build_hash_codex` removed, `_SANDY_BUILD_LOCK_WAIT_S=2` → `sandy-codex` `failed`, reason contains `gave up waiting for sandy (pid <sleep pid>)`, no `sandy-codex` build in `builds.log`, rc 1, `sandy-claude-code` not `failed`; the holder's lock is left in place, the sleep is killed with `KILL` and joined | stub |
| T7 | Stdout is the document alone | §297(7): with stdout and stderr captured apart (T1-T6 runs), stdout parses with `python3 -I -c 'json.load'` as exactly one object, `schema_version == 4`, every `result` in the closed list and every `reason` a non-empty string; stderr holds the plan table header `SESSION` | stub |
| T8 | Empty fleet | §297(8): `ps` prints nothing → stdout `{"schema_version":4,"results":[]}`, rc 0 | stub |
| T9 | Recorded agent on restart (brief: started `--agent X` against a config naming `Y` comes back `X`) | §297(9): one stale session, marker `["claude"]`, workspace config `SANDY_AGENT=codex`, `ANTHROPIC_API_KEY=sk-fixture` in the run's env, `--yes --json`. The stub answers the `--stop` child (a container id for `ps -q --filter label=sandy.workspace_path=W` until `docker stop`/`rm -f` of it, then nothing) and, for the `--start` supervisor's agent `docker run -d`, records the argv to a file, records its own `$PPID` (the supervisor), touches `"$SANDY_DAEMON_LOG.fatal"` and exits 1, so the client ends in about a second. Assert: the recorded run argv names image `sandy-claude-code` and not `sandy-codex`; the section waits for the supervisor pid with a 30 s `kill -0` deadline, then `KILL`s it. If driving the client through `--stop` is not reachable with a stub in reasonable effort, the implementer reports it instead of weakening the check (the verifier treats a missing T9 as a failed criterion). | stub, real `--stop`/`--start`/supervisor |
| T10 | Fallback when no recorded agent | §297(10): a session with no `sandy.launch_id` (four `ps` fields) → the warning `no recorded agent selection (no sandy.launch_id label)` names it, it gets its own `Refreshing images for` child, and the run still succeeds | stub |
| T11 | `--json` still reaches an agent outside `--update-sessions` | §297(11): `_fx_a6` + `_a6_launch` with `-- -p fixture --json` → the agent run's argv (`_a6_agent_args`) contains `--json`; the section ends with `_a6_done` | stub (`_fx_a6`) |
| T12 | Listed (D24) | §91(15) (unchanged code) now requires `--json` from the new arm and dispatcher read; §91(17) expects the new array; §297(12): the `--update-sessions` `--help` block (from `  --update-sessions` to the next line starting `  --`) names `--json`, and the `cli_flags` description names `--json` (read from `_fx_schema`'s `$_SCHEMA_CACHE`) | real `--help`/`--print-schema` |
| T13 | D29 for existing fixtures | §254(1)/(3) edited to rc `1` | stub |
| T14 | Nothing else moved | §71, §76, §178, §233, §268(16u/v), §296 pass unedited | stub |

Mutations to try (on a scratch copy of the tree, never this checkout); each must make
the named check fail:
- group by session index instead of agent set → §297(5) (two claude probes, three
  children);
- drop `--agent` from the build child → §297(5) (B's child builds codex; claude
  object missing or `failed`, codex probed twice);
- drop `--agent` from the restart `--start` → §297(9);
- `_upd_finish` without the D29 fold → §297(4), §254(1);
- treat `held_back` as failed in the exit → §297(3);
- remove `exec 3>&1 1>&2` → §297(7);
- report `current` in place of `built` (or drop the `built` line) → §297(1);
- drop the `failed` report line in `_sandy_image_lock`'s timeout → §297(6) (reason no
  longer names the holder);
- make the `--json` arm not forward the argument → §297(11);
- remove `--json` from the `sub_options` array → §91(15)/(17).
Confirm each probe ran: every §297 check prints the observed rc and counts in its
title, as §233 does, so a vacuous pass is visible.

## 7. Verification

```sh
bash test/run-tests.sh --only host --sections 71,76,89,91,178,233,254,268,296,297
bash test/regen-config-docs.sh --check && bash test/regen-template.sh --check && bash test/regen-doctor.sh --check
bash test/lint-bash32.sh
bash test/run-tests.sh --host-only            # the gate, once, at the end (600000 ms timeout)
```
Then the mutations in section 6, each on a copy made with the recipe step 21 used
(the tracked tree without `research/` and `images/`, about 10 MB; check `df -h /tmp`
first), running only `--sections 297` (and `91`, `254` where named) against the copy.
Also read the diff of the dispatcher against F8's list: the five §76 strings, the one
§254(3) line, and the verbatim `#636` block at eight spaces.

macOS items for the operator's Mac run (unverified here): §297's timing under a loaded
Mac (T6's 2 s bound, T9's supervisor wait); `mktemp -d` canonicalisation in the fixture
(`cd "$(mktemp -d)" && pwd -P`); BSD `tail`/`sed -E` in the reason extraction.

## 8. Deviations

- **D-1. Two existing checks are edited.** §254(1) and §254(3) assert exit `0` for a
  required build failure, the behaviour D29 replaces; they now assert `1`. §91(17)
  hard-codes `--update-sessions`' array; it gains `--json`. The brief does not name
  these checks, but its acceptance ("exit 1 ... also without `--json`"; "`--json` is
  in `--update-sessions`' `sub_options`") cannot pass without them. No other existing
  check is edited.
- **D-2. "Once per image" is once per recorded agent set.** For single-agent images
  that is the same thing; combos sharing `sandy-full` get one child per distinct set,
  because update checks are per selected agent (F3). `sandy-full` is still built at
  most once per pass.
- **D-3. `sandy-base` and `sandy-proxy` are reported as images too** (Question 4).
- **D-4. SPEC's statement that a failed build "does not change the exit code"** is
  reversed, by D29.

## 9. Out of scope

- `--restart` (step 23), `--stop-all` records (step 24), `--restore-sessions`
  (step 25). The helpers `_sandy_session_recorded_agents` and `_sandy_agents_image`
  are placed so those steps can call them; they are not used there yet.
- Per-session restart results in the JSON (D26 makes `--update-sessions`' objects
  per image; restart failures show in the exit code and the text).
- Carrying `--remote` or other launch flags across an update restart.
- Rebuilding skills and project images in the refresh pass.
- Choosing a representative by its offline setting.
- A JSON document for failures before the dispatcher (argument errors, no Docker).

## Operator answers (2026-12-23)

1. **`sessions[]` holds objects `{"session": <sandy.session name>, "workspace": <workspace path>}`** (option c, not the plan's (a)). Each element is a JSON object with exactly those two string keys, keys in that order, strings escaped as `--print-state` escapes them. A session with no recorded name uses the same 12-character container-id fallback the text output uses today; a workspace that is unknown is `null` (unknown, never "not applicable"). Sort elements by `session`. Update the outcome section's document shape, the docs (SPECIFICATION, SPEC_INTROSPECTION, daemon guide) and every §297 check that reads `sessions` accordingly; at least one check asserts both keys of an element.
2. **A session whose workspace is missing or refused (#636) is reported, not left out** (option c, neither the plan's (a) nor (b)). `result` gains a fifth value, `skipped`: such a session appears in a `results` entry `{"image": <image its recorded agent set maps to, or null when no agent is recorded>, "sessions": [ {session, workspace} ], "result": "skipped", "reason": "workspace missing" | "workspace refused (#636)"}`. Skipped sessions with the same image and the same reason share one entry. `skipped` does **not** change the exit code (exit stays 0 unless something else fails, per D29: it is not a build failure), and the session is still never a group representative and never restarted. Today's stderr warnings stay as they are. The same image may therefore appear in more than one entry (for example `built` and `skipped`); document that consumers must not key `results` on `image` alone. Add §297 checks for: a missing workspace (entry present, reason `workspace missing`, rc 0), a refused workspace (reason `workspace refused (#636)`, rc 0), and an image that appears both `built`/`current` and `skipped` in one run.
3. **Defaults confirmed as planned:** Question 3 (no recorded agent: fall back to the configured agent, with the warning), Question 4 (`sandy-base` and `sandy-proxy` reported as their own images), Question 5 (text output moves to stderr only under `--json`).

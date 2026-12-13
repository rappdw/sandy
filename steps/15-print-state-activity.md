# Step 15: `--print-state` publishes each running session's agent activity (#685)

Closes #685, part of #503. Suggested commit subject:

    step 15: --print-state publishes each running container's agent activity, re-validated and tied to its launch (#685)

The body ends with `Fixes #685.` and `Part of #503.` (D6).

Planned on branch `step-15-print-state-activity` at `374d5ec` (`SANDY_VERSION`
`2.14.0-dev`). Line numbers are from that commit; search by the quoted text, not the
number.

**This step can be built as briefed, and the #685 shape is kept exactly.** Light mode
*can* tie a record entry to the current run with no docker spawn: the running container
gets a new run-time label `sandy.launch_id=<launch id>` that rides the `docker ps`
light mode already makes (one more `{{.Label …}}` in its `--format`), and the activity
helper stamps the same id (it already has it in the environment as `SANDY_LAUNCH_ID`)
on each record entry. No operator decision changes: no Decisions row, no security
invariant, no compatibility rule, no record under `decisions/`. `schema_version` stays
`4` (D15); every new field and key is additive and carries `since` 2.14.0.

**Two interpretations the operator should know about** (neither changes a decision;
both are written so they can be reversed in review):

1. **D14 "one host file per running container".** A container's activity can need up
   to three small host files: the claude record, the codex record (combos), and the
   launch's own copy of the session marker (to check `session_name` against what that
   launch declared, #685's re-validation rule). All are read in **one pass**: one
   `wc -c` and one parser (`node`, else `jq`) process per `--print-state` call, however
   many containers, and **zero** of either when no running container carries the new
   label. No docker spawn is added. The plan reads D14's "one pass, bounded by running
   containers, no docker spawn" as the binding part. If the operator means literally
   one file, the cheaper option is to drop the marker-copy read and publish
   `session_name` always `null` (option B, not planned).
2. **`null` on a proxy sidecar entry.** `running_containers[]` lists proxy sidecars
   too. They carry no launch label, so their `activity` is `null` under the rule "sandy
   cannot tie this container to a recorded launch". CLAUDE.md says `null` must never
   mean "not applicable". The spec text will state the reason as *unknown* (no launch
   tie), the same rule that covers a pre-2.14.0 agent container. The alternative is to
   omit the key on proxy entries, which breaks "every entry carries `activity`" for
   consumers. Recommended and planned: `null`.

Additions beyond the brief (Deviations 1 to 5): a `state_since` field in the record,
so `since` really is the last *state* change; a top-level `launch_id` in the record
file, which is what tells "no session yet in this run" (`[]`) from "no record from this
run" (`null`); a `--print-schema` top-level `activity` vocabulary object, which is how
`--print-schema` "describes the field"; and a mechanical edit to two existing
`--print-state` fixture documents.

## 1. Outcome

`sandy --print-state` and `sandy --print-state light` carry `activity` on every
`running_containers[]` entry. For a container started by sandy 2.14.0 or later, on an
image whose activity helper writes launch ids, it is `{summary, since, sessions[]}`
built from the claude and codex activity records in that container's sandbox. Only
entries written during **that container's launch** count. Every value is re-validated
before it is published. In every other case it is `null`. The agent `docker run`
carries `--label sandy.launch_id=<id>`. The activity helper stamps `launch_id` and
`state_since` on each entry and `launch_id` at the top of `activity-latest.json`.
`--print-schema` publishes the closed vocabularies. SPEC_INTROSPECTION.md,
SPECIFICATION.md (C.2, C.7b.1, the label list, E.2, the key tables) and the guides say
so. A new host section §287 proves it against fixture records and a stubbed `docker`,
in both modes, under `node` and under `jq`.

## 2. Findings

What I checked, and how:

1. **Where the record is and what it holds.** The helper heredoc
   `CLAUDE_ACTIVITY_HELPER` (sandy ~14413–14599, inside `generate_dockerfile_base`)
   writes `~/.claude/activity/activity-latest.json` (claude; host
   `<sandbox>/claude/activity/`, mount at sandy ~28104) and `~/.codex/activity/…`
   (`--agent codex`; host `<sandbox>/codex/activity/`, mount ~28147; an explicit
   `CODEX_HOME` moves it, and then the host cannot find it, so codex reads as unknown).
   File shape: `{"v":1,"sessions":{<sid>: entry}}`. Entry =
   `{v, ts, sandbox, agent, session_id, session_name, seq, event, state,
   subagents_active, detail, last_event, last_event_ts, subagent_ids}`. `ts` is the
   last change of **state or `subagents_active`** (the `changed` test), not of state
   alone. That is why Deviation 1 adds `state_since`. Pruning: an entry other than the
   writer's that is `idle`/`ended` with `last_event_ts` older than 24 h is dropped on
   any write.
2. **The stale-entry problem is real.** I read this sandbox's own record:
   `~/.claude/activity/activity-latest.json` (765 bytes, 2 entries) holds session
   `6635bc70…` in state `working`, `last_event_ts` 2026-12-05, left by an earlier run.
   Without a run filter it would be published as working now.
3. **The launch id reaches hooks.** `SANDY_LAUNCH_ID` is passed with `docker run -e`
   (sandy ~29570). In this sandbox `echo $SANDY_LAUNCH_ID` from a Bash tool call (a
   child of Claude Code, as hooks are) printed `9f9caac1c55162fd`. So Claude Code hooks
   inherit it. **Not verified:** that Codex passes it to managed hooks (no codex here).
   If it does not, codex entries get `launch_id: null` and codex reads as unknown.
   That fails safe; it is listed for the operator's host acceptance.
4. **The marker carries no launch id.** `/etc/sandy-session.json` (format at sandy
   ~29533) has `session_nonce` (a trust value; sandy ~13577 says deliberately not
   reused) but no `launch_id`. Adding one would touch about ten test harnesses that
   eval the marker printf. The helper reads the env var instead, and no marker field
   is added.
5. **Light mode's only docker call is `docker ps`.** Both modes run
   `docker ps --format '{{.ID}}|{{.Names}}|{{.Image}}|{{.CreatedAt}}|{{.Label "sandy.daemon"}}|{{.Label "sandy.session"}}|{{.Label "sandy.updated_at"}}'`
   (sandy ~8824 light, ~8885 full), split by `_sandy_ps_split7_v` (~6701). Adding
   `|{{.Label "sandy.launch_id"}}` costs nothing. `{{.CreatedAt}}` is creation time;
   a time comparison was rejected because it cannot be parsed without GNU `date`, it
   misfiles same-second events, and it is a guess, which #685 forbids.
6. **The label is set where every run gets it.** `RUN_FLAGS+=(--label "sandy.managed=true")`
   and `sandy.role=agent` (~27909) apply to daemon, headless and terminal runs alike.
   `_sandy_launch_id` is minted at ~23766, before that point. Its value is
   `openssl rand -hex 8` (16 hex) or one of two hex fallbacks, so it is always
   `[0-9a-f]+`. The `.sandy-sessions.tsv` header already carries it, and
   `--print-state` already publishes it (`claude_sessions.status.launch_id`), so
   publishing it again exposes nothing new.
7. **One container per sandbox at a time.** The launch sweep says "The lock is held,
   so no other launch, and no container of this sandbox, is using any of it"
   (~23735). The container name is `sandy-<sandbox>`. `launch/<id>/` survives for the
   container's life and is removed only by the next launch's sweep (~23739).
   `launch/<id>/sandy-session.json` is the launch's own marker copy, host-written and
   mounted `:ro` as a single file (~29561–29568). `launch/<id>/` itself is never
   mounted; only `agent-args/` and `sessions/` under it are, both `:ro`. So the copy is
   a host-trusted list of the names that launch declared. If the copy failed
   (`_sandy_session_mount` falls back to the sandbox-level marker with a warning), the
   copy is absent and `session_name` is `null`.
8. **Daemon containers restart under the same launch id.** `--restart unless-stopped`
   (~27852) means a Docker daemon restart or a host reboot restarts the *same*
   container with the same label and env. Entries from before the restart carry the
   same id and stay published until their sessions' next events. That is the same
   honesty limit as #685's "an interrupted turn fires no hook", and `last_event_ts`
   shows it. It is recorded as a limitation (Section 9), not fixed here.
9. **Host parsers.** Host-side JSON in `--print-state` is "node, else jq, else
   unknown" (`_sandy_ps_settings_file`, ~6760). Probed here (node v24.23.0, jq 1.7):
   - `jq -n --rawfile f0 A --rawfile f1 B '$ARGS.named'` gives `{"f0":<text>,"f1":<text>}`.
     `try fromjson catch …` separates parse failures.
   - Integer normalisation agrees: `[1.0,1e2,-0,3.5]` filtered to integers in 0..256
     gives `[1,100,0]` in both (jq: `select(type=="number" and .==floor and .>=0 and .<=256) | floor + 0`;
     node: `Number.isInteger(n) && n>=0 && n<=256`, then `n+0`).
   - Duplicate keys: both keep the last (`{"a":1,"a":2}` gives `{"a":2}`).
   - The timestamp regex below works in `jq test()`.

   `--rawfile` and `$ARGS.named` need jq ≥ 1.6; macOS 15 ships jq 1.7.1 at
   `/usr/bin/jq`. **Not verified:** jq 1.6. An older jq fails the call, and every
   container then reads `null` (unknown), never a guess.
10. **Hostile-file precedent.** `_sandy_ps_settings_file` refuses a link at the dir or
    the file, a non-regular file (a FIFO would block `--print-state` forever) and
    anything over 1 MiB, before any parser opens it. Its size probe is `head -c | wc -c`.
    The same guards apply here, with one `wc -c` over all candidate files. The same
    check-then-read window (TOCTOU) remains in the jq branch, as it does in the
    precedent. The node branch closes it by opening with `O_NOFOLLOW|O_NONBLOCK` and
    checking `fstat`.
11. **Tests that the change touches.**
    - `test/test_claude_activity.py:85` pins the **JSONL line** key set exactly. So
      `launch_id`/`state_since` go on the **entry** and the file top level only, never
      on the JSONL line; that test then stays unchanged.
    - `test/fixtures/print-state/expected-{light,full}.json` are byte-for-byte
      documents compared by §242(2). Every `running_containers[]` entry gains
      `"activity":null` (none of the fixture's rows has a launch label that resolves
      to a sandbox). Fixture row `c5…|u|extra|fields` has `extra` as its 8th field;
      it resolves to sandbox `s`, which does not exist, so its activity is `null`.
    - §68's stub prints 7 fields, so its label is empty and its activity `null`; §68
      is unaffected.
    - §242(3) counts external processes per sandbox in light mode. Its containers carry
      no resolvable label, so no `wc`/parser spawn happens.
    - `unit-checks.sh` extracts `_sandy_ps_split7_v` by name, so that function stays
      byte-identical.
12. **`--print-schema` has no place for state fields.** Its top-level keys are
    `schema_version, sandy, config, cli_flags, agents, protected_paths, skill_packs,
    manifest, compatibility` (run here). The precedent for publishing a closed set is
    `manifest.receives_values` (~7181). Hence a new top-level `activity` object
    (Deviation 3). No test pins the exact set of top-level schema keys (grep found only
    §148(13), which checks `manifest`).
13. **Base image rebuild.** The helper is in `Dockerfile.base`. Changing it changes
    `BASE_HASH` (~22770), so the first 2.14.0 launch rebuilds `sandy-base` (several
    minutes; deferred by #218's gate when the network is down). Until then the old
    helper writes no launch id, and activity reads `null`, which is correct ("too old").
    No new image label or stale-image warning is added (Section 9).

Dead ends to avoid:
- Do not compare entry times with `{{.CreatedAt}}` (point 5).
- Do not read the launch id from the agent-writable `.sandy-sessions.tsv` header, or
  from `<sandbox>/sandy-session.json` (the sandbox-level marker can be a later launch's).
  The **container label** is the tie.
- Do not run a parser per container or per file (D14); one per call.
- Do not add `launch_id` to the JSONL lines (point 11).
- Do not use `python3` on the host: macOS has no python3 by default.

## 3. Files

| File | Change |
|---|---|
| `sandy` | (a) the helper heredoc `CLAUDE_ACTIVITY_HELPER`: entry `launch_id`, `state_since`, top-level `launch_id` (Section 4.3). (b) `RUN_FLAGS+=(--label "sandy.launch_id=$_sandy_launch_id")` next to `sandy.role=agent`. (c) both `docker ps --format` strings gain `\|{{.Label "sandy.launch_id"}}`; a new `_sandy_ps_field8_v` (Section 4.4); `_sandy_ps_split7_v` stays as it is. (d) new `_sandy_ps_activity_prefetch` and `_sandy_ps_activity_emit`, plus the node and jq projector programs, defined before `--print-state`'s fast path can call them (next to `_sandy_ps_settings_file`). (e) both `running_containers` loops call the prefetch once, before the loop, and the emit right after `_sandy_emit_container_daemon_fields`. (f) `--print-schema` emits the top-level `activity` object after `manifest` and before `compatibility`. (g) `_sandy_key_metadata` rows for `SANDY_CLAUDE_ACTIVITY` and `SANDY_CODEX_ACTIVITY`: the descriptions say the run's entries are published re-validated as `running_containers[].activity`. "Passive-safe in both directions" stays (turning the key off only makes activity `null`). `since` stays `2.9.0`. |
| `test/run-tests.sh` | new section **§287** at the end of the host sections (after §286). |
| `test/test_claude_activity.py` | new tests for the helper's launch-id and `state_since` rules (Section 6, C11). Existing tests unchanged. |
| `test/test_codex_activity.py` | one test showing `--agent codex` stamps the same fields. Check how that file subclasses `Base`, and add the env var to the shared `hook()` only through an optional attribute (default: not set). |
| `test/fixtures/print-state/expected-light.json`, `expected-full.json` | insert `,"activity":null` after each running container's `"updated_at":…` value (mechanical; Deviation 4). |
| `test/fixtures/print-state/expected-sizes.json` | the same edit: it also lists the 5 containers (checked). |
| `SPEC_INTROSPECTION.md` | `activity` in the `--print-state` example; a new `> **activity**` paragraph holding the Published shape (Section 4.1) verbatim in substance; the light-mode paragraph names `activity` as a non-docker field light mode *does* compute (unlike `cross_session_inbound`), with its cost; the 2.14.0 entry in "Additive changes"; the `--print-schema` `activity` object. |
| `SPECIFICATION.md` | C.2 "Session activity record": the new fields, the top-level `launch_id`, and that the record is no longer sandbox-internal (its re-validated subset is published as `running_containers[].activity`; the file itself stays private). C.7b.1: codex stamps the same fields. The label paragraph (~389) lists `sandy.launch_id` as a run-time label on every agent run (internal; read by `--print-state`). E.2 base flags (~3190) gains the label line. The key tables are regenerated, never hand-edited. |
| `docs/guide/configuration.md` | the `SANDY_CLAUDE_ACTIVITY` / `SANDY_CODEX_ACTIVITY` rows: one sentence each, "`sandy --print-state` publishes this run's sessions as `activity`". |
| `docs/guide/daemon.md` | a short paragraph: what `activity` tells a poller (`summary`, sort-first use), the `null` cases, that sandy applies no staleness threshold, and `sandy --print-state light \| jq '.running_containers[] \| {sandbox, activity}'`. |
| generated | `test/regen-config-docs.sh` (key descriptions changed → SPECIFICATION.md tables). `regen-template.sh` and `regen-doctor.sh` are unaffected: run them with `--check` to confirm. |

Not changed: `CLAUDE.md`, `PLAN.md`, `README.md`, `SANDY_VERSION`, `.claude/`, `.github/`.

## 4. Interfaces

### 4.1 Published shape (the contract tidepool builds against)

This section is self-contained; the spec paragraph restates it.

**Where.** Every element of `running_containers[]`, in `sandy --print-state` and
`sandy --print-state light`, has the key `activity`. It is never absent on 2.14.0+.
`since`: 2.14.0. `schema_version` stays `4`. When `running_containers` is `null`
(docker unreachable) there are no entries and nothing changes.

**Position.** In each entry, `activity` comes immediately after `updated_at` (light:
it is the last key; full: it comes before `image_stale`). Consumers must not depend on
key order; the position matters only for sandy's byte-compared fixtures.

**Type.** `activity` is `null` or an object with exactly these three keys, in this order:

```json
"activity": {
  "summary": "waiting" | "working" | "idle" | "ended" | null,
  "since": "<UTC timestamp>" | null,
  "sessions": [ <session>, ... ]
}
```

Each `<session>` is an object with exactly these eight keys, in this order:

| key | type | value |
|---|---|---|
| `agent` | string | `"claude"` or `"codex"` |
| `session_id` | string | matches `^[A-Za-z0-9._-]{1,128}$` |
| `session_name` | string \| null | the named session's name (§12), only when it equals a `name` that **this container's launch** declared in its marker's `claude_sessions`; else `null`. Always `null` for `codex`. When non-null it matches `^[A-Za-z0-9][A-Za-z0-9 ._-]{0,63}$`. |
| `state` | string | `"working"`, `"waiting"`, `"idle"` or `"ended"` (the record's own words) |
| `since` | string \| null | UTC time this session entered `state` in this run (record field `state_since`); `null` when missing or invalid |
| `last_event_ts` | string \| null | UTC time of the session's last hook event, change or not; `null` when missing or invalid |
| `subagents_active` | integer \| null | 0..256; `null` when the record's value is not an integer in that range |
| `detail` | string \| null | `"permission_prompt"` or `"idle_prompt"` (the notification type that caused the last state change); else `null` |

**UTC timestamp** means a string matching exactly
`^[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])T([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]Z$`
(e.g. `2026-12-12T18:19:06Z`). These strings sort chronologically as plain strings.

**`sessions`.** One element per `(agent, session_id)` the records of this run hold for
this launch, after re-validation. Sorted by `agent` ascending, then `session_id`
ascending, both by byte (ASCII) order. It may be `[]`. It is not truncated (each
record file is capped at 1 MiB).

**`summary`.** The most urgent `state` among `sessions`, in the order
`waiting` > `working` > `idle` > `ended`. `null` when `sessions` is `[]`.
`subagents_active` does not affect it.

**`since` (top level).** The earliest non-null `since` among the sessions whose
`state` equals `summary` (string minimum). `null` when `summary` is `null`, or when
every such session's `since` is `null`.

**When `activity` is `null` (unknown).** `null` always means sandy cannot say; it is
never used for "no sessions". It is `null` when any of these holds:
- the container carries no valid `sandy.launch_id` label (`^[A-Za-z0-9]{1,64}$`): a
  container started by a sandy before 2.14.0, a proxy sidecar, a foreign container;
- its `sandbox` (the existing join key) does not name a directory
  `$SANDY_HOME/sandboxes/<sandbox>` (not a link, name matching `^[A-Za-z0-9][A-Za-z0-9._-]*$`);
- **no record of this run**: for both `claude` and `codex`, the record is missing,
  unreadable, a link (or under one), not a regular file, over 1 MiB, not JSON, not an
  object, has `v` other than the number `1`, has a `sessions` value that is not an
  object, or has a top-level `launch_id` that is not this container's label value.
  This covers an agent with no hook (gemini, opencode, grok, mirror, antigravity), the
  key turned off this launch, no hook having fired yet in this launch, and an image
  whose helper predates launch ids;
- neither `node` nor `jq` (≥ 1.6) is on the host `PATH`, or the parser failed.

**When `sessions` is `[]`.** At least one record is of this run, and none of its
entries survives re-validation and the run filter. `summary` and `since` are then
`null`.

**Combos.** When both records are of this run, `sessions` holds both agents' entries.
When only one is, `sessions` holds that one's entries, and the other agent contributes
nothing. That is not signalled separately (known limit, Section 9).

**Not a liveness claim.** Sandy applies no staleness threshold. An interrupted turn,
or a daemon container restarted by Docker under the same launch, can leave `working`
or `waiting` until that session's next event; `last_event_ts` is published so that
consumers can judge.

### 4.2 `--print-schema`: new top-level `activity`

Emitted after `manifest`, before `compatibility`, compact like its neighbours:

```json
"activity":{"since":"2.14.0","states":["waiting","working","idle","ended"],"agents":["claude","codex"],"details":["permission_prompt","idle_prompt"]}
```

`states` is in summary precedence order (most urgent first); the spec says so. The
emitter and the projectors must take these lists from one place in `sandy` (e.g. three
`_SANDY_ACT_*` strings or a function), so they cannot drift. §287 checks that every
value the projectors emit is in these lists.

### 4.3 Record (helper) changes, additive within `v: 1`

In `CLAUDE_ACTIVITY_HELPER`:
- `LAUNCH = os.environ.get("SANDY_LAUNCH_ID")`, kept only if it matches
  `^[A-Za-z0-9]{1,64}$`, else `None`.
- The entry (the `entry` dict, **not** `rec`, so the JSONL line is unchanged) gains
  - `"launch_id": LAUNCH`,
  - `"state_since"`: `iso(t)` when the entry is new, when `state` changed, or when
    the stored entry's `launch_id` differs from `LAUNCH`; otherwise the stored
    `state_since` if it is a string matching the timestamp pattern, else `iso(t)`.
- The file becomes `{"v":1,"launch_id":LAUNCH,"sessions":{…}}` (key order: `v`,
  `launch_id`, `sessions`).
- Nothing else changes: other entries are kept as they are (including their own
  `launch_id`), `seq` and `changed` are untouched, pruning is unchanged, and the
  helper still prints nothing and exits 0.

### 4.4 Host side

- Label: `RUN_FLAGS+=(--label "sandy.launch_id=$_sandy_launch_id")` immediately after
  `--label "sandy.role=agent"`, every run kind.
- `docker ps` format (both modes): append `|{{.Label "sandy.launch_id"}}`.
- `_sandy_ps_field8_v LINE` sets `_SANDY_F8` to the 8th `|`-separated field ("" when
  absent). Fields 9+ are ignored. No fork. `_sandy_ps_split7_v` is untouched.
- `_sandy_ps_activity_prefetch MODE ROWS`: ROWS is the filtered `docker ps` output.
  It resets a global associative array `_SANDY_ACT` (`declare -gA`; empty with no
  rows). For each row it derives the sandbox exactly as
  `_sandy_emit_container_daemon_fields` does (factor that derivation into a small
  `_sandy_ps_row_sandbox_v` used by both, rather than copying it). It keeps rows with
  a valid label and sandbox dir (Section 4.1). For each kept row, the candidate files
  are `<sb>/claude/activity/activity-latest.json`,
  `<sb>/codex/activity/activity-latest.json` and `<sb>/launch/<L>/sandy-session.json`.
  A file is a candidate only if no component from `<sb>` down to it is a link and it
  is a regular file (`[ -f ] && [ ! -L ]` per component). One `wc -c` over all
  candidates (BSD pads and adds a `total` line; take the counts in argument order and
  parse each with `read -r n _`). Files over 1048576 bytes are dropped. Then **one**
  projector run: `node -e <prog> -- <spec…>` if node is on PATH, else
  `jq -n -r <prog> --arg spec <…> --rawfile f<i> <path>…`, else none (all `null`).
  Every candidate path that is read appears in the projector's argv, which §287(9)
  relies on.
- Projector input: for each kept container, `cid`, `L`, and the (possibly empty)
  claude-record, codex-record and marker-copy paths. Output: one line per kept
  container, `<cid>\t<activity JSON or null>`, written in one write at the end.
  Prefetch stores only lines whose cid it sent. A container it did not send, a
  missing line, a parser exit ≠ 0, or any stderr (sent to `/dev/null`) gives `null`.
  The node program opens each file with `O_RDONLY|O_NOFOLLOW|O_NONBLOCK`, `fstat`s it
  (regular, ≤ 1 MiB), then reads it.
- `_sandy_ps_activity_emit CID` prints `,"activity":` plus `${_SANDY_ACT[$CID]:-null}`.
- Every spawn is `(trap - ERR; …) 2>/dev/null || …`, so `--print-state`'s
  0-bytes-of-stderr contract and the introspection ERR trap hold.
- Both projector programs follow the portability table in CLAUDE.md: no apostrophe in a
  comment inside a multi-line `'…'`; no backticks or `$(` inside a double-quoted
  program; prefer a quoted heredoc into a variable.

### 4.5 Re-validation (each rule; the projector applies all of them)

Per record (claude, codex): the "of this run" conditions in 4.1. Per entry, the entry
is **dropped** unless all of these hold:
- it is an object;
- its key matches `^[A-Za-z0-9._-]{1,128}$` and equals its `session_id`;
- `agent` is `"claude"` or `"codex"` **and** equals the record's agent (a codex
  entry in the claude file is dropped);
- `launch_id` is a string equal to `L` (**the run filter**);
- `state` is one of the four states.

Per field, an invalid value is **`null`**: `state_since` and `last_event_ts` (the
timestamp pattern), `subagents_active` (an integer 0..256, published as a plain
integer: `1.0` gives `1`, `-0` gives `0`; booleans, strings, `-1`, `257` and `1.5`
give `null`), `detail` (the allowlist), and `session_name` (claude only; it must be
a string, match the name pattern, and equal one of the `claude_sessions[].name`
strings in `<sb>/launch/<L>/sandy-session.json`; with that file missing, unreadable
or unparsable, `null`).

No other record field (`ts`, `seq`, `event`, `last_event`, `subagent_ids`,
`sandbox`, `v`, unknown keys) is published. Every published string is ASCII from a
closed pattern, so node and jq produce the same bytes.

## 5. Behaviour and edge cases

- **The tie is the container's label, not the sandbox marker.** A later launch
  rewriting `<sb>/sandy-session.json` cannot re-tie a running container.
- **Old image, new sandy:** the label is set; the old helper rewrites the file
  without a top-level `launch_id`, so the result is `null`. After the base rebuild,
  the first hook makes it non-null.
- **New sandy, then key turned off on the next launch:** the record's top-level
  `launch_id` is the earlier launch's, so the result is `null`.
- **A resumed session** whose entry came from an earlier launch: its first event in
  this run stamps the new `launch_id` and resets `state_since`, so it is published
  from then on, never before.
- **`[]` is rare by construction:** whoever wrote the top-level `launch_id` also wrote
  its own entry with the same id. `[]` appears only when validation dropped it, or
  for an `ended` entry pruned later. Both are legitimate.
- **Sandbox derivation** must be the existing one (session label, else the single
  strip of `sandy-proxy-`/`sandy-`). Validate the name before building any path.
- **FIFO, link, directory at any record path:** not read, so that record does not
  count. `--print-state` must finish; §287 has a FIFO case.
- **Size cap is per file**, 1048576 bytes inclusive. 1048577 bytes is over.
- **No docker spawn is added in either mode.** Full mode keeps its existing spawns.
- **bash:** associative arrays are fine (bash 5 is required). Under `set -u`, use
  `${_SANDY_ACT[$cid]:-null}`. Reset the array on every call (full and light can run
  in one process in tests).
- **macOS/BSD:** `wc -c` padding and `total`; no `stat -c`, no `timeout`, no GNU
  `date`; jq is `/usr/bin/jq` 1.7.1 on macOS 15. These are unverified here and listed
  for the Mac run.

## 6. Tests

New host section **§287** (next free number on this branch: §286 is the last; D7). It
unsets the `SANDY_*` it inherits (at least `SANDY_LAUNCH_ID`, `SANDY_AGENT`,
`SANDY_HOME`), survives `set -euo pipefail` with the ERR trap, defines everything it
uses, and cleans up only what it made. All fakes live inside the section:
- a `docker` stub on PATH that prints 8-field `ps` rows, logs every invocation to a
  file, answers `network ls` empty and fails `exec`;
- a fixture `$SANDY_HOME` built per case, with sandboxes, `claude/activity/` and
  `codex/activity/` records, and `launch/<L>/sandy-session.json`;
- `_path_farm` PATHs: node+jq, jq-only (`_path_farm DIR node`), and neither
  (`_path_farm DIR node jq`);
- logging shims for `node`, `jq` and `wc` (as §242(3) builds them) for the spawn and
  argv checks.

Assertions parse the output with `python3 -I` in a quoted heredoc (test-side python
is fine). They compare the **whole `activity` value** with an expected compact JSON
string, so the exact shape, key order and types are pinned. Every check also asserts
that the probe ran (the container entry exists, and stderr is empty).

| # | Criterion (brief, or mine) | Check | Fake or real |
|---|---|---|---|
| C1 | **Shape** (brief): `null` or `{summary,since,sessions[]}` exactly; precedence `waiting`>`working`>`idle`>`ended`; summary `since` = earliest among that state | §287(1) a record of run L with four sessions (two `waiting` with different `state_since`, one `working`, one `ended`) gives the exact expected string, in full and in light. §287(2) a table of state sets: {working,idle} gives `working`; {idle,ended} gives `idle`; {ended} gives `ended`; summary-state sessions all with `since` null give a top-level `since` of null. §287(3) every session object has exactly the 8 keys in order, and activity has exactly 3. | real sandy `--print-state`, fake docker, fixture records |
| C2 | **Only this run** (brief) | §287(4) the same record also holds an entry with `launch_id` of another run (state `working`) and one with no `launch_id`; neither is published. **Mutation:** drop the `launch_id == L` comparison; (4) fails. | as C1 |
| C3 | **null means unknown** (brief), each cause | §287(5a) no label (7-field row); (5b) proxy row `sandy-proxy-<sb>`; (5c) label with a bad character (`ab-cd`); (5d) sandbox dir missing; (5e) sandbox dir is a link; (5f) no record files; (5g) record top-level `launch_id` = another run (key off this launch); (5h) record without top-level `launch_id` (old helper); (5i) `v: 2`; (5j) `sessions` not an object; (5k) neither node nor jq on PATH, even with a valid record. Each gives `null`, and the same row with a valid record gives non-null (a positive control in the same fixture). | as C1 |
| C4 | **`[]`, not null, when the record of this run has no surviving session** (brief) | §287(6) a record of run L whose only entry has `state: "busy"` gives `{"summary":null,"since":null,"sessions":[]}`. **Mutation:** return `null` when sessions is empty; fails. | as C1 |
| C5 | **Re-validation**, each #685 rule (brief) | §287(7) one hostile record of run L; each case asserts what is published: (a) **oversize** file (1048577 bytes, valid JSON padded with spaces) gives `null`, and the 1048576-byte one is read; (b) **bad state** dropped; (c) **bad agent** (`"gemini"`) dropped, and an agent mismatched with its file dropped; (d) **bad id** (key `a/b`, a 129-char key, a key ≠ `session_id`) dropped; (e) **bad timestamps** (`2026-13-01T00:00:00Z`, `2026-12-12 18:19:06`, `2026-12-12T18:19:06+00:00`, a number) give `null` for `since`/`last_event_ts`; (f) **counts** `-1`, `257`, `1.5`, `"3"`, `true` give `null`; `0`, `256`, `1.0` give `0`, `256`, `1`; (g) **free-text detail** (`"rm -rf /"`, `"auth_success"`) gives `null`, and `permission_prompt` is kept; (h) **undeclared `session_name`** gives `null`, a declared one is kept, a declared one whose launch marker copy is missing gives `null`, and a codex entry's name gives `null`; (i) **extra fields** (`"evil":"<script>"`, `subagent_ids`, `event`, `ts`, `sandbox`) never appear in the output (the exact-string compare, plus a check that the raw output does not contain `<script>`); (j) **file type**: the record is a symlink to a valid record, its `activity/` dir is a symlink, and it is a FIFO; all give `null`, and `--print-state` returns (the FIFO case runs under a 20 s poll-loop watchdog that kills it with `KILL`). **Mutations:** remove any one rule (one mutant per rule: the cap, the state enum, the agent check, the id regex, the timestamp regex, the count range, the detail allowlist, the declared-name check, the field whitelist, the link/regular-file guard); each makes its case fail. | as C1 |
| C6 | **Ordering** (mine) | §287(8) a claude record and a codex record, both of run L, with ids chosen out of order give `sessions` sorted by agent then id. **Mutation:** skip the sort. | as C1 |
| C7 | **node and jq agree byte for byte** (mine; the §135 precedent) | §287(9) the whole C1–C6 fixture set run under the node+jq PATH and the jq-only PATH; the two `--print-state` outputs are identical (`cmp`), and a check proves the jq-only run used jq (the jq shim log is non-empty and the node shim's is empty). | as C1 |
| C8 | **Light mode carries it with no added docker spawn** (brief) | §287(10) the docker log, light mode, fixture with three labelled containers with records, versus the same with no records and no labels: the same docker invocation count, equal to 2 (`ps` + `network ls`). **Mutation:** add a `docker inspect` per container in the prefetch; fails. | fake docker |
| C9 | **Bounded by running containers, one pass** (brief, D14) | §287(11) a `$SANDY_HOME` with 8 sandboxes, each holding records of some run, of which 2 have running labelled containers. Logging shims show exactly one `node` (or `jq`) invocation and one `wc` for the activity pass, and the projector's argv names record paths of those 2 sandboxes only. With zero labelled containers: zero `node`/`jq`/`wc` invocations from the prefetch. **Mutation:** iterate `sandboxes/*` instead of the rows; fails. | fake docker, real sandy, shims around the real node/jq |
| C10 | **The launch tags its container** (mine) | §287(12) through `_fx_a6` / `_a6_launch` / `_a6_agent_args` / `_a6_pair`: a terminal launch and a `--start` launch each carry the pair `--label sandy.launch_id=<id>`, with `<id>` equal to the same argv's `-e SANDY_LAUNCH_ID=<id>`; end with `_a6_done`. **Mutation:** drop the label; fails. | stub-recorded docker argv |
| C11 | **The helper stamps the run** (mine; needed for C2 to work against the real writer) | in `test/test_claude_activity.py`, new class `LaunchId`: (a) with `SANDY_LAUNCH_ID=L1` the entry and the file top level carry `launch_id: "L1"`; (b) a bad env value (`a-b`, 65 chars) or no env gives `null`; (c) `state_since` = `t` on a new entry and on each state change, unchanged on a non-changing event and on a subagent-only change (where `ts` moves); (d) an entry left by launch L0 that gets an event under L1 gets `launch_id` L1 and `state_since` = now even with an unchanged state; (e) other sessions' entries keep their own `launch_id`; (f) the JSONL line key set is unchanged (the existing line-85 test, untouched, also holds). In `test/test_codex_activity.py`: (a) and (c) for `--agent codex`. Then **end to end:** §287(13) runs the extracted helper (as `test_claude_activity.py` does: the heredoc text) under `SANDY_LAUNCH_ID=L1` to write a real record into a fixture sandbox, then `--print-state light` with a container labelled L1 publishes it, and one labelled L2 gives `null`. | real helper, real sandy, fake docker |
| C12 | **Contract: `--print-schema`** (brief) | §287(14) `_fx_schema`, then `$_SCHEMA_CACHE` has `activity` exactly equal to the Section 4.2 object; every state/agent/detail that C1–C6 emitted is in those lists. | real sandy |
| C13 | **Contract: docs** (brief) | §287(15) SPEC_INTROSPECTION.md has the `activity` paragraph naming `2.14.0` and each null cause; its light-mode paragraph names `activity`; SPECIFICATION.md C.2 names `launch_id` and `state_since` and says the subset is published; the label list names `sandy.launch_id`. This is grep-level and documents presence only; the behaviour is proved by C1–C11. `schema_version` is still 4 (checked on the live output). | docs |
| C14 | **Existing contracts hold** (mine) | §242(2) with the updated fixtures; §242(3) per-sandbox spawns ≤ 2 unchanged; §68 unchanged; the stream contract (stderr 0 bytes) asserted in every §287 run. | existing |

Real versus fake, overall: the projector, the label wiring, the helper and the
`--print-state` emission are real code. Docker is a stub. Real Claude Code and Codex
hook delivery of `SANDY_LAUNCH_ID` is **not** exercised here (Claude: observed in this
sandbox, Findings 3; Codex: unverified). The operator's host acceptance should run one
`--start` claude session and one codex session and look at
`sandy --print-state light | jq '.running_containers[].activity'`.

## 7. Verification

The verifier runs, one suite at a time:

```sh
bash test/run-tests.sh --only host --sections 287,242,68,210,211,119,91,148
bash test/run-tests.sh --only contracts          # test_claude_activity.py, test_codex_activity.py
bash test/lint-bash32.sh
test/regen-config-docs.sh --check && test/regen-template.sh --check && test/regen-doctor.sh --check
bash test/run-tests.sh --host-only               # the gate, once, at the end
```

Mutations, each on a copy of `sandy` in the scratch directory, run against §287
alone with `SANDY_SCRIPT` (or §287's own `$_SBX_SCRIPT` equivalent) pointed at the
copy. Each must turn at least one §287 check red:
1. remove the `launch_id == L` entry filter (C2);
2. remove the top-level `launch_id == L` record test, treating any record as of this
   run (C3 5g/5h);
3. return `null` for an empty `sessions` (C4);
4. one per §4.5 rule (C5), in the node program **and** separately in the jq program;
   run each jq mutant under the jq-only PATH;
5. drop the sort (C6);
6. swap the precedence of `working` and `waiting` (C1);
7. take the latest instead of the earliest `since` (C1);
8. add `docker inspect "$cid"` inside the prefetch (C8);
9. read every `sandboxes/*` instead of the running rows (C9);
10. drop `--label sandy.launch_id=…` from `RUN_FLAGS` (C10);
11. in the helper, write `launch_id` only on new entries (C11d).

Also confirm that each probe actually ran: a mutant that crashes `--print-state` must
fail on "entry missing" or on stderr, not pass.

## 8. Deviations

1. **`state_since` added to the record** (#685 says `since` is "last state change";
   the record's `ts` also moves when `subagents_active` changes, Findings 1). Additive
   within `v: 1` (readers ignore unknown fields).
2. **The tie mechanism.** #685 suggested "add the launch id to each record entry …
   and filter on it". This does that, and also adds the container label
   `sandy.launch_id` (the only way to know a container's launch without `docker
   inspect`) and a top-level `launch_id` in the record (how `[]` is told apart from
   `null`, as the brief requires). The label is internal (spec label list), not a new
   published label.
3. **`--print-schema` gains a top-level `activity` vocabulary object.** The brief asks
   that `--print-schema` describe the field, and `--print-schema` has no section for
   state fields. Additive.
4. **Existing test fixtures edited**: `test/fixtures/print-state/expected-light.json`,
   `expected-full.json` and `expected-sizes.json` (all three list 5 containers) each gain
   `"activity":null` per container. The brief does not name these files. Without the
   edit §242(2) fails on any additive `running_containers` field. No assertion is
   loosened.
5. **D14 read as "one pass"**: up to three capped files per container, one `wc` and
   one parser per call (top of plan, interpretation 1).

## 9. Out of scope

- #503's remainder: a runtime signal, a cross-check against the hook record, and
  `waiting_on`.
- Telling a Docker-restarted daemon container's earlier incarnation from the current
  one under the same launch id (Findings 8). A possible follow-up: `user-setup.sh` at
  container start re-tags this launch's entries as a previous incarnation.
- Per-agent unknown signalling in combos (one record of this run, the other not).
- A stale-image warning or image label for "helper predates launch ids" (activity is
  simply `null` until the base rebuild).
- Adding `launch_id` to the session marker or the JSONL lines.
- Adding tidepool to SPEC_INTROSPECTION.md's Known consumers table (the operator's
  call when tidepool ships).
- Anything macOS-specific beyond portable shell: the `wc -c` parse, `/usr/bin/jq`
  1.7.1, and the FIFO case are unverified here and go to the operator's Mac run.

## Operator answers (2026-12-13)

1. **D14 cost bound: the plan's reading (option A).** Light mode reads at most three
   capped host files per running container carrying a launch label (the claude
   record, the codex record, and that launch's marker copy), in one parser process
   per `--print-state` call, with no docker spawn. `session_name` is validated against
   the launch's marker copy as planned. PLAN.md's D14 row is reworded to say this.
2. **Proxy entries: `activity: null` (option A).** The spec states the reason as
   "no launch tie" (unknown), and adds one line: a proxy sidecar's `activity` is
   `null`; consumers identify proxies by `image`/`name`. No `role` field in this step.

Deviations 1 to 5 in Section 8 (`state_since` and top-level `launch_id` in the record,
the `--print-schema` `activity` object, the `"activity":null` additions to the existing
`--print-state` fixtures) are approved by the orchestrator as in-scope.

## Orchestrator additions (2026-12-13, after verify round 1)

- **One input language for both projectors.** Round 1 found node and jq disagreeing on
  hostile record files (NaN/Infinity, BOM, deep nesting, lone surrogates, over-precise
  numbers). Both projectors now gate the raw text identically before use: strict RFC 8259
  literals, no BOM, surrogate escapes only in high-low pairs, nesting at most 32, numbers
  with at most 15 mantissa and 3 exponent digits. A record that fails the gate is treated
  as "not JSON", so its agent contributes no record of this run (`activity` `null` when
  no other record of this run exists). This widens 4.1's "not JSON" null cause to cover
  these inputs; no field, enum or ordering changes. Approved; the consumer is told.

## Implementer notes (round 3)

Verify round 2 findings and how each was fixed. The section 4.1 shape is unchanged.

1. **Node gate went quadratic on an unterminated string** (`STRL` regex). The gate is
   now one hand-written pass over the text (string, escape, surrogate, depth and
   number state; no regex, no backtracking). Text that is not JSON may pass it;
   `JSON.parse` then refuses it. The jq gate's single token regex was checked for
   super-linear shapes: every repetition is atomic and bounded, and §287(15) times
   nine 1 MiB shapes (unterminated strings with escapes, plain, truncated unicode
   escapes, backslash runs, unclosed and balanced brackets, digit and minus runs)
   on both paths under 5 s. The parser also runs under a 10 s wall-clock bound
   through the existing portable `_sandy_exec_bounded_capture` (no GNU `timeout`);
   a timeout reads as unknown (`null`) for every container of that call.
2. **`-1e-999` published `0` under node and `null` under jq.** Approach change to the
   input language: an exponent may now be at most 3 digits and at most 300 in value
   (it was 3 digits). A number of at most 15 mantissa digits and an exponent within
   300 can neither overflow nor underflow to a signed zero, so both parsers see the
   same number. A record holding one outside that is `null` as a whole (as with the
   15-digit rule of round 1). Written into SPEC_INTROSPECTION.md.
3. **Spec passed as one argument** (128 KiB cap, about 430 containers). The spec now
   goes through a private temp file (`mktemp`, removed after the call) for both
   parsers: node reads it, jq gets it with `--rawfile spec`. §287(16) runs 700
   containers (a spec over 128 KiB) and compares node and jq bytes.

## Orchestrator additions (2026-12-13, after verify round 2)

- **Exponent value cap.** A number's exponent is at most 3 digits *and* at most 300 in
  absolute value, so no accepted number can overflow or underflow to a signed zero on
  either parser. A record holding a number outside that is "not JSON" (unknown) as a
  whole, like the 15-digit rule. Approved; the consumer is told.
- **Parser wall-clock bound.** The projector runs under a 10 s bound via
  `_sandy_exec_bounded_capture`; a timeout reads as `null` (unknown) for every
  container of that call, per CLAUDE.md's bounded-probe rule. Approved.
- **Spec handoff by private temp file** (not argv), removed after the call. Approved.

## Implementer notes (round 4)

Verify round 3 findings and how each was fixed. The section 4.1 shape and the input
language are unchanged.

1. **An empty projector output crashed `--print-state`** (`${_sent[""]}`: bad array
   subscript, rc 1, truncated document). Every labelled container now defaults to
   `null` before the parse. A parse-loop line is skipped unless its id is non-empty,
   made of `[A-Za-z0-9_.-]` and one this call sent; a value is kept only when it is
   `null` or `{"summary":...]}` (so a truncated line cannot be published). The temp
   file write is inside a `{ ...; } 2>/dev/null` group so its own redirect error
   cannot reach stderr; `_sandy_eb_run`'s temp-dir warning is silenced by
   `_SANDY_EB_QUIET=1`, which `--print-state` already sets. §287(17) drives both
   paths with a parser that stalls (bound fired), exits 2, prints garbage, prints a
   partial line, an empty-id line, or nothing: whole document, rc 0, empty stderr,
   all `null`. A test-only knob, the environment variable `_SANDY_TEST_ACT_BOUND`
   (1 to 59, default stays 10, never read from config), shortens the bound.
2. **A FIFO swap stalled `--print-state`** (an unbounded `wc -c`, then jq's
   `--rawfile`). The `wc -c` is gone. Node path: node opens each file `O_NONBLOCK`
   and judges type and size by `fstat` after the open, so nothing external reads a
   record. jq path (a host with no `node`): a bounded `bash -c` copies each candidate
   with `head -c 1048577` into a private `mktemp -d` directory; one `wc -c` then sizes
   the private copies and jq reads only them. A FIFO swapped in at that moment costs
   the bound once and every container reads `null` (a known limit of the jq-only path,
   recorded in SPEC_INTROSPECTION.md). §287(18) makes the real code meet a FIFO
   deterministically: the logging shim for the first tool that runs after sandy's
   file check (node, or head) turns the record into a FIFO just before exec-ing the
   real tool. Node completes in well under the bound; jq waits out a 2 s bound.
   §287(11) now pins that node reads through no other process and that jq makes four
   bounded head copies and one wc over private files.

## Operator answers (2026-12-13, after verify round 4)

Verify round 4 failed on the jq-only path: when the 10 s bound fired on a record swapped for a FIFO, the bound killed the copier's `bash -c` but its `head` child stayed blocked in open() forever, reparented to init (a real flipper leaked 5 in 15 polls); §287(18)'s jq case leaked one such process per run. The loop stopped at its four-round cap. The operator chose **option C**:

1. **Node only computes `activity`.** Remove the jq projector and the jq-path copier for `activity` completely (the jq program, the bounded `head` copier, any temp-copy directory, and every branch that selects them). When `node` is not on `PATH`, every labelled container's `activity` is `null` and no parser process runs. Agent-side writers (the helpers) are unchanged. Document "no node on the host" as a null cause in SPEC_INTROSPECTION.md, SPECIFICATION.md and docs/guide/daemon.md, and record that a jq path is deferred to a follow-up issue (the orchestrator files it after the merge; write "a follow-up issue", no number).
2. The strict input language stays, now enforced by node alone. Tests that compared node and jq bytes become tests that pin node's output on the same hostile corpus (expected values written down, not computed by the code under test), plus a test that a jq-only PATH (no node) yields `activity: null` for every labelled container, exit 0, a complete document, and starts no parser process.
3. **Node `rd()` reads a fixed buffer:** open non-blocking with no-follow as now, fstat, then read at most CAP+1 bytes into a preallocated buffer (loop over readSync until EOF or CAP+1), never `readFileSync(fd)`, so a file that grows after the fstat cannot be read past the cap. Over-cap → that record is unknown, as now.
4. **No test leaves a process behind.** Remove §287(18)'s jq case. Any section that starts a background writer or flipper kills and waits for it in the same section. Add a check at the end of §287 that no process started by the section (e.g. `head -c 1048577`, the parser, a flipper) is still alive.
5. Spec fixes: replace the inaccurate "no number overflows" wording in SPEC_INTROSPECTION.md with what actually holds (a number that passes the gate but does not fit is published as `null` for that field / the entry is dropped, whichever the code does; say exactly which), and state the `session_name` pattern the code enforces.
6. An empty or malformed id in the parser's output line stays skipped (keep the `_sent` guard); add a unit check for an empty-id line if not already covered.

Everything else in the plan (shape 4.1, the 10 s bound, the temp-file spec handoff, the exponent cap) is unchanged. The published shape is unchanged; only the set of null causes widens (no node).

## Implementer notes (round 5)

Option C applied (node-only `activity`).

- `sandy`: removed `_sandy_ps_act_jq_prog_v`, the bounded `head -c` copier, the private copy directory, `wc -c`/`--rawfile` and every node-vs-jq branch. `_sandy_ps_activity_prefetch` returns early when `node` is not on PATH, so every labelled container is `null` and no parser starts. Node `rd()` now opens `O_RDONLY|O_NOFOLLOW|O_NONBLOCK`, fstats (regular file, size <= cap), then reads into a preallocated CAP+1 buffer with a `readSync` loop; more than CAP bytes means the record is unknown. The empty-id and `]}` guards in the parse loop are kept.
- Tests (§287): node/jq byte comparisons are gone (node output is pinned by the expected values in the case tables and the hostile corpus). New (2): a jq-only PATH gives `null` for every labelled container, rc 0, a whole document, and no node/jq/head/wc process. §287(11), (15), (16), (17) and (18) are node only; the jq FIFO case is removed. New (19): at the end, no process the section started is alive. §287(17) `emptyid` still covers an empty-id line.
- Docs: SPEC_INTROSPECTION.md, SPECIFICATION.md and docs/guide/daemon.md name "no node on the host" as a null cause and record a jq path as deferred to a follow-up issue. The overflow wording now says what the code does (`999999999999999e300` passes the gate, is Infinity, so `subagents_active` is `null`), and the `session_name` pattern and declared-name rule are stated.
- Mutations on scratch copies: dropping the empty-id guard fails §287(17) checks; leaking a `sleep 600` fails §287(19).

## Orchestrator additions (after verify round 5)

Approved scope for round 6: (1) skip a `docker ps` row whose id is empty or outside `[A-Za-z0-9_.-]` before it is sent to the parser; (2) reword the stale jq text in §287.

## Implementer notes (round 6)

- `sandy`: `_sandy_ps_activity_prefetch` pass 1 skips a row whose id is empty or outside `[A-Za-z0-9_.-]` (the output loop's test), so it is never a `_sent` subscript. Deviation: the same row still failed in `_sandy_ps_activity_emit` (`${_SANDY_ACT[""]}` is a bad subscript too), so the emit function prints `"activity":null` for an empty id without indexing.
- Tests: new §287(2b) with the two repro rows (empty id and `d01`, same sandbox with a valid record): rc 0, empty stderr, whole document, `d01` computed, the empty-id entry `null`. Mutation on a scratch copy (guard removed from the prefetch) fails §287(2b). Stale jq wording in §287 title, header, case 9/16 comments and the "node+jq PATH" labels reworded; assertions unchanged.

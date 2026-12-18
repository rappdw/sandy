# Step 17: A session waiting on the operator reads `waiting`: a pending question, a plan approval, a declared wait (#703)

**Read this first: three questions the brief leaves open, and one residual risk.**
None of them changes a row of the Decisions table. The plan builds the
recommended option in each case. The operator should still see them before the
step merges.

1. **The dialog's own `permission_prompt` notification (planned: it keeps the
   tool-wait detail).** Measured on Claude Code 2.1.352: an `AskUserQuestion`
   or `ExitPlanMode` dialog fires `PreToolUse`, then `PermissionRequest`, then,
   about 6 s later, `Notification` `permission_prompt`. This happens in
   `bypassPermissions` mode too. If that notification is treated "as today", as a
   literal reading of the brief ("every transition this brief does not name is
   unchanged, a permission_prompt wait included") would have it, `ask_user` and
   `plan_approval` are published for about 6 s and then become
   `permission_prompt`. That defeats D17 and the issue's acceptance ("still shows
   waiting / ask_user after the idle timeout").
   - **A (recommended, planned):** a `permission_prompt` notification that
     arrives while the session is `waiting` with detail `ask_user` or
     `plan_approval` leaves both unchanged. It is the notification for the dialog
     already recorded. Every other `permission_prompt` behaves as today.
   - B: the literal reading: the detail flips to `permission_prompt` after about 6 s.
   - C: also register `PermissionRequest` for Claude. That adds a hook event and
     still needs A.
2. **The allow rule for the marker (planned: written with the activity hooks).**
   The rule goes in the policy settings `/etc/claude-code/managed-settings.json`,
   where the agent cannot remove it. It is written exactly when the activity
   hooks are written (`SANDY_CLAUDE_ACTIVITY` on), whatever `SANDY_SKIP_PERMISSIONS`
   is. With the record off, a declared wait is never recorded, so the marker
   gets no rule and asks for approval like any other command.
   - **A (recommended, planned):** with the hooks. The existing check §210(6)
     ("no policy file when neither part is needed") stays true and is not edited.
   - B: whenever claude runs with permission prompts on, record or not. This
     writes a file in a case where §210(6) asserts none, so it needs §210(6)
     edited, which the brief does not name.
3. **A cancelled dialog stays `waiting` (planned: documented, not guessed).**
   Measured: Esc on either dialog fires no hook at all: no `PostToolUse`, no
   `PostToolUseFailure`, no `Stop`, and no `idle_prompt` within 130 s. The
   session therefore reads `waiting`/`ask_user` (or `plan_approval`) until the
   next `UserPromptSubmit`. The issue's bullet "cancelling leaves no stale
   waiting" cannot be met from hooks. This is the same class of problem as
   today's denied permission prompt, which SPECIFICATION.md already documents.
   Today on 2.1.352 the same cancel reads `waiting`/`permission_prompt` forever
   too. The plan documents it and points readers to `last_event_ts`.
4. **Residual risk the operator should accept or reject: PATH shadowing.**
   The allow rule matches the command *string*. In the image `~/.local/bin`
   comes first on `PATH` (the container probe asserts "local bin first") and is
   writable by the agent user. An executable the agent plants at
   `~/.local/bin/sandy-await-input` would therefore run under the rule with no
   prompt. Planting one needs a write outside the workspace, which permission
   prompts already govern. Bypass mode prompts for nothing anyway.
   - **A (recommended, planned):** accept this and document it in the trust
     paragraph.
   - B: also accept `/usr/local/bin/sandy-await-input` as a marker form and
     allow only that. This changes the accepted forms that D17 fixes, so it is an
     operator decision. It does not cover a shadow that `PATH` order makes
     possible for the bare forms anyway.

No patch file is needed: nothing under `.claude/`, `.github/` or `.gitmodules`
changes.

## 1. Outcome

`/usr/local/bin/sandy-await-input` is in every image (it lives in
Dockerfile.base): a no-op that prints nothing and exits 0. The activity helper
`sandy-claude-activity`, for Claude only, records three new waits:

- a pending `AskUserQuestion`: `waiting` with detail `ask_user`;
- a pending `ExitPlanMode`: `waiting` with detail `plan_approval`;
- a turn that ends after the agent ran the marker: `waiting` with detail `declared`.

A per-session mark on the record's entry carries the declared wait from the
marker's `PreToolUse` to the `Stop`. `idle_prompt` does not downgrade any of the
three. The dialog's own `permission_prompt` does not overwrite `ask_user` or
`plan_approval`.

`_SANDY_ACT_DETAILS` gains the three values, so `--print-schema` lists them and
`--print-state` (light and full) publishes them. With the activity hooks on, the
policy settings allow exactly the two marker command strings. Codex is unchanged.
The docs carry the new transitions, the version they were measured on (2.1.352),
`since` 2.15.0, and the trust statement.

## 2. Findings

### 2.1 Measured in the pty rig (Claude Code 2.1.352, Linux, 2026-12-17)

The rig is the recipe from the maintainer's notes. It runs a real `claude` on a
pty with a scratch `HOME` and `CLAUDE_CONFIG_DIR`, with the token taken from the
running session's `/proc/<pid>/environ` (never printed). It uses `--model
haiku`, puts a logging command hook on every event, and puts a no-op
`sandy-await-input` first on `PATH`.

The rig is kept as `steps/17-session-waiting-state.rig.py`. Every run's hook
sequence (with paths stripped; `t` counts seconds from the first hook,
`keys_at_s` from spawn) is in `steps/17-session-waiting-state.payloads.jsonl`.
The live `/etc/claude-code/managed-settings.json` of this sandbox also ran the
*current* helper in each run, which gives a record of today's behaviour.

| Run | What happened (hook sequence) |
|---|---|
| `ask_answer` (no mode flag; payload `permission_mode` was `auto`) | `UserPromptSubmit`, `PreToolUse` `AskUserQuestion`, `PermissionRequest` `AskUserQuestion` (same instant), `Notification` `permission_prompt` "Claude needs your permission" (+6 s), Enter: `PostToolUse` `AskUserQuestion`, `Stop`, `SubagentStop` (an internal agent id that never started). |
| `ask_bypass_idle` (`bypassPermissions`) | Same up to `permission_prompt` (+6 s). With the dialog open for 90 s: **no `idle_prompt`**. Esc: **nothing** for the remaining 20 s. |
| `ask_esc_wait` (`bypassPermissions`) | Esc 14 s after the dialog opened: **nothing at all** for 132 s, `idle_prompt` included. |
| `plan_approve` (`plan`) | `PreToolUse` `ExitPlanMode`, `PermissionRequest` `ExitPlanMode`, `Notification` `permission_prompt` "Claude Code needs your approval for the plan" (+6 s), Enter: `PostToolUse` `ExitPlanMode` (its `tool_input` is `{}`), the work, `Stop`. |
| `plan_esc` (`plan`) | Esc on the plan dialog: **nothing** for 95 s. |
| `marker_bypass` | `PreToolUse` `Bash` with `tool_input.command` exactly `command -v sandy-await-input >/dev/null && sandy-await-input` (as typed), then `PostToolUse` `Bash`, then `Stop` (+0.8 s), `SubagentStop` (internal), then `Notification` `idle_prompt` "Claude is waiting for your input" **60 s after `Stop`**. |
| `d_none_bare` (`default`, no allow rule) | The bare marker **prompts**: `PermissionRequest`, then `permission_prompt`. The rule is needed. |
| `d_bare_bare` (allow `Bash(sandy-await-input)`) | Bare marker: no prompt. |
| `d_bare_guard` (allow bare only) | The guarded form **prompts**. It needs its own rule; `command -v … >/dev/null` is not auto-allowed. |
| `d_guardonly_guard` (allow the guarded string only) | Guarded form: no prompt. |
| `d_both_guard` (both rules) | Guarded form: no prompt. |
| `d_both_args` (both rules) | `sandy-await-input now` **prompts**: the rule is exact. |
| `d_both_touch` (both rules) | `sandy-await-input; touch x` **prompts**: a compound is judged per part. |
| `d_both_wider` (both rules) | `sandy-await-input; echo hi` runs with no prompt, because Claude Code already auto-allows `echo` (read-only). The rule adds nothing beyond the marker; a "wider" test must use a command that is not read-only. |

What today's helper recorded (current image): `ask_answer` gives `working`, then
`waiting`/`permission_prompt` after 6 s, `working`, `idle`. `ask_esc_wait` and
`plan_esc` stay `waiting`/`permission_prompt` until the end. `marker_bypass`
gives `working`, then `idle`. So on 2.1.352 the issue's "working, then idle"
(seen on 2.1.310) has become "working for 6 s, then waiting/permission_prompt".

Answers to the brief's research list:

- `PreToolUse` and `PostToolUse` fire for `AskUserQuestion` and `ExitPlanMode`
  with those `tool_name` values: **yes**.
- Esc or cancel on each dialog: **no hook fires at all** (and no later
  `idle_prompt`).
- `PreToolUse` for Bash carries `tool_input.command` as typed: **yes**.
- Order after the marker: `PreToolUse`, `PostToolUse`, then `Stop`.
- With permission prompts on, the marker **does** prompt unless allowed. The
  exact rules `Bash(sandy-await-input)` and `Bash(command -v sandy-await-input
  >/dev/null && sandy-await-input)` each prevent it for their own form, and
  allow nothing wider (`… now`, `…; touch x` still prompt).
- Codex's `PreToolUse` command field: **not measured**. `codex` is not
  installed on this machine. The plan keeps Codex's mapping exactly as it is
  (§5.6) and so relies on nothing about it.

### 2.2 Not verifiable here (carried to the operator)

- **That the policy layer honours `permissions.allow`.** The rule was measured
  in userSettings (`~/.claude/settings.json`). `/etc/claude-code` is read-only
  here, and `unshare -rm` is refused, so the policy file could not be swapped.
  The evidence for the policy layer is indirect: the binary has
  `allowManagedPermissionRulesOnly` ("permission rules are restricted to managed
  settings"), so managed rules are a supported source.
  **Operator check (host):** in a real session with `SANDY_SKIP_PERMISSIONS=false`,
  ask Claude to run `sandy-await-input` and see no approval prompt. Also see a
  default launch still start in bypass mode (the CLI flag
  `--permission-mode bypassPermissions` carries the mode, so a `permissions`
  object in the policy file should not change it).
- macOS: the host-side change is one more JSON member in a `printf` block. No
  new BSD/GNU surface is added. The helper and the command run only in the
  container (Linux). The usual Mac run of the host suite covers §289.

### 2.3 Code as it is (build at f17a349)

- The helper is the `CLAUDE_ACTIVITY_HELPER` heredoc inside
  `generate_dockerfile_base` (`sandy` about line 14785). `transition(e, event,
  p)` returns `(state, ids)`. `main()` computes
  `changed = new or state != e.state or len(ids) changed`, builds `rec` with
  `detail = notification_type if event == "Notification" else None`, and, when
  not changed, copies `ts`, `event` and `detail` back from the stored entry. The
  entry is `rec` plus `last_event`, `last_event_ts`, `subagent_ids`,
  `launch_id` and `state_since`.
- `_SANDY_ACT_DETAILS="permission_prompt idle_prompt"` (about line 6815) feeds
  the `--print-schema` `activity.details` list (about line 7576) and the node
  projector's `DETAILS` (replaced from `@DETAILS@`). The projector publishes
  `detail` only when it is in that list. **There is one projector, node.** D14
  removed the jq projector in step 15. The brief's "both projectors" therefore
  means the node projector serving both `--print-state` modes.
- The policy block lies between `# BEGIN claude policy settings` and `# END
  claude policy settings` (about line 30003). It writes
  `skipAutoPermissionPrompt` and `hooks` with `printf`. §210 extracts it by those
  markers and runs it under stubs.
- `test/test_claude_activity.py` (contracts group) runs the extracted helper.
  `test/mutate-codex-activity.py` (run by hand) mutates the helper using these
  anchor strings, which must survive unchanged:
  - `AGENT == "codex" and event == "Interrupt"`
  - `AGENT == "codex" and event == "PermissionRequest"`
  - `session_name(sid) if AGENT == "claude" else None`
  - `or Path.home() / ".codex") if AGENT`
  - `if AGENT is None:`
  - `if out.is_symlink():`
  - ` | os.O_NOFOLLOW`
  - `os.replace(tmp, out / name)`
  - `fcntl.flock(lock, fcntl.LOCK_EX)`
  - `if not event or not sid:`

  Each mutation replaces the **first** occurrence, so do not add an earlier copy
  of any of these strings.
- §287(14) hard-codes the vocabulary object and requires that the details its
  fixtures emit equal the published list. It must change (§3).
- The base image `PATH` is `/home/sandy/.local/bin:…:/usr/local/bin:…`.
  `/usr/local/bin` is on it.

### 2.4 Dead ends to avoid

- Do not key anything on `Notification.message` (prose) or on `PermissionRequest`
  (not registered for Claude, and not needed).
- Do not try to detect a cancelled dialog: nothing fires.
- Do not normalise the marker command (no `strip`, no whitespace collapsing, no
  `startswith`, no `in`). Equality with one of two strings only.
- Do not add `awaiting_input` to the JSONL line. `States.test_turn_sequence_and_line_schema`
  pins the line's key set.

## 3. Files

| File | Change |
|---|---|
| `sandy` | (a) Dockerfile.base heredoc: a new block right after the `CLAUDE_ACTIVITY_HELPER` block: `RUN cat > /usr/local/bin/sandy-await-input <<'AWAIT_INPUT_HELPER' \` / `    && chmod 0755 /usr/local/bin/sandy-await-input`, whose body is `#!/bin/sh`, a comment saying what it is for, and `exit 0`. (b) The helper heredoc: the waits, the mark, the guards and the `changed` clause (§4.2, §5); update its header comment (states, "measured on 2.1.352"). (c) `_SANDY_ACT_DETAILS="permission_prompt idle_prompt ask_user plan_approval declared"`. (d) The policy block: when `_sandy_policy_act=true`, a `"permissions": {"allow": [two strings]}` member after `hooks` (§4.3). (e) The `_sandy_key_metadata` row for `SANDY_CLAUDE_ACTIVITY`: the description adds that `waiting` covers a permission prompt, a question, a plan approval and a declared wait (`sandy-await-input`), and that the policy settings allow exactly that command. Type, default, `since` 2.9.0 and stability stay unchanged. |
| `test/test_claude_activity.py` | New class `Waits` (§6), plus one line-schema assertion. Existing tests are not edited. |
| `test/test_codex_activity.py` | One new test: Codex ignores the marker and the tool waits (§6, C11). |
| `test/run-tests.sh` | New section `§289` after §288 (§6). **Edited (named here):** §287's hostile fixture gains three entries `d5`/`d6`/`d7` with details `ask_user`/`plan_approval`/`declared` and their expected `S(...)` rows. The vocabulary object in §287(14) gains the three values. Nothing else in §287 changes. |
| `test/container_probe.py` | Two checks in the real container (Docker host / CI container group): `shutil.which('sandy-await-input') == '/usr/local/bin/sandy-await-input'` and running it returns 0 with empty stdout and stderr; `/etc/claude-code/managed-settings.json` has `permissions.allow` equal to the two strings. |
| `SPECIFICATION.md` | Appendix A.1: the new `RUN … sandy-await-input` block, after the activity helper block. C.2 "Session activity record": **Registration** (the `permissions.allow` member, when it is written, the two strings, why); **States** (the new transitions; "measured on Claude Code 2.1.310, waits on 2.1.352"; the dialog's own `permission_prompt` keeps the detail; Esc on a dialog fires nothing, so it stays `waiting` until the next prompt); **Files** (the entry's `awaiting_input`; `detail` on a line is the notification type or one of the three); **Safety** (the trust statement, §5.8). Regenerated key table (from `regen-config-docs.sh`). |
| `SPEC_INTROSPECTION.md` | The `--print-schema` example's `activity.details` list; the `detail` sentence in the `activity` block lists the five values, saying that `ask_user`, `plan_approval` and `declared` were added in **2.15.0** (additive, `schema_version` stays 4) and what each means; the trust sentence. Do not reflow the lines §287(15) looks for (`running_containers[]\` entry, both modes, added\n> additively in \`2.14.0\``, and the others in that check's `need` list). |
| `docs/guide/daemon.md` | The activity section: what `waiting` now covers (a permission prompt, an `AskUserQuestion` question, a plan approval, a declared wait), that a cancelled dialog reads `waiting` until the next prompt (judge by `last_event_ts`), and that activity is a report, not a boundary. |
| `docs/guide/agents.md` | A short subsection under the Claude material, e.g. "Declaring a wait (`sandy-await-input`, 2.15.0)": what it does, the two accepted forms, that it must be the last action of the turn, that it is a no-op, that the agent can run it at will (a report, never a boundary), and that it needs `SANDY_CLAUDE_ACTIVITY` on (and asks for approval otherwise, when prompts are on). It names no skill. |
| `docs/guide/configuration.md` | The `SANDY_CLAUDE_ACTIVITY` row: "`waiting` on a permission prompt" becomes the four waits; mention the allow rule for `sandy-await-input`. |
| Generated | Run `test/regen-config-docs.sh` after (e). `regen-template.sh` and `regen-doctor.sh` are untouched by this step, but their `--check` must still pass. |

Nothing under `.claude/`, `.github/` or `.gitmodules` changes. `SANDY_VERSION` is unchanged.

## 4. Interfaces

### 4.1 The command

`/usr/local/bin/sandy-await-input`, mode 0755, owned by root, in Dockerfile.base
(so in every agent image). It ignores its arguments and stdin, prints nothing,
and exits 0. Body:

```sh
#!/bin/sh
# sandy-await-input: a no-op an agent runs as the last action of a turn that
# waits on the operator; the activity hook sees the call and records the wait.
exit 0
```

### 4.2 The helper (record, `v` stays 1)

Constants (names illustrative):

```python
MARKERS = ("sandy-await-input", "command -v sandy-await-input >/dev/null && sandy-await-input")
TOOL_WAITS = {"AskUserQuestion": "ask_user", "ExitPlanMode": "plan_approval"}
HELD = ("ask_user", "plan_approval", "declared")
```

The entry (in `activity-latest.json`) gains `"awaiting_input": true|false`,
written on **every** event, changed or not. A stored value counts as set only
when it is exactly JSON `true`. The JSONL line is unchanged: same eleven keys,
and its `detail` may now also be one of the three new values. Entry `detail`
follows the same rule as today: the detail of the last change.

### 4.3 Policy settings (activity hooks on, either skip value)

```json
{
  "skipAutoPermissionPrompt": true,
  "hooks": { …the ten events, unchanged… },
  "permissions": {"allow": ["Bash(sandy-await-input)", "Bash(command -v sandy-await-input >/dev/null && sandy-await-input)"]}
}
```

`skipAutoPermissionPrompt` appears only when skip is on, as today. With activity
off, there is no `permissions` member (and no file at all when skip is also off,
as today). The two strings are byte-exact: no `:*`, no wildcard, and nothing else
in the array.

### 4.4 Introspection

`--print-schema`:

```json
"activity": {"since": "2.14.0", "states": [...unchanged...], "agents": [...], "details": ["permission_prompt", "idle_prompt", "ask_user", "plan_approval", "declared"]}
```

The object's `since` stays `2.14.0`. No per-value `since` field is added to
the schema; the 2.15.0 is stated in SPEC_INTROSPECTION.md. `schema_version`
stays 4. `running_containers[].activity.sessions[].detail` is one of the five,
else `null`.

No new flag, config key, message or exit code.

## 5. Behaviour and edge cases

Notation: the stored entry has state `S`, detail `D` and mark `M`.
`tool_held` means `S == "waiting"` and `D` is in (`ask_user`, `plan_approval`).
`held` means `S == "waiting"` and `D` is in `HELD`.
Each row says what happens when this event arrives.
Rows marked **sets** assign the state. Rows marked "unchanged" leave `S` and `D` as they are.

### 5.1 Claude (`AGENT == "claude"`)

| Event | New state, detail | Mark |
|---|---|---|
| `UserPromptSubmit` | **sets** `working`, null | cleared |
| `PreToolUse`, `tool_name` `AskUserQuestion` | **sets** `waiting`, `ask_user` | cleared |
| `PreToolUse`, `tool_name` `ExitPlanMode` | **sets** `waiting`, `plan_approval` | cleared |
| `PreToolUse`, `tool_name == "Bash"`, `tool_input` a dict whose `command` is a str equal to one of `MARKERS` | **sets** `working`, null | **set** |
| any other `PreToolUse` | **sets** `working`, null | cleared |
| `PostToolUse` (any tool) | **sets** `working`, null | unchanged |
| `Stop` | **sets** `waiting`, `declared` if `M`, else `idle`, null | unchanged |
| `StopFailure` | **sets** `idle`, null (as today, even when marked) | unchanged |
| `Notification` `permission_prompt` | if `tool_held`: unchanged; else **sets** `waiting`, `permission_prompt` | unchanged |
| `Notification` `idle_prompt` | if `held`: unchanged; else **sets** `idle`, `idle_prompt` | unchanged |
| other `Notification` | unchanged (as today) | unchanged |
| `SessionStart`, `source` not `compact` | **sets** `idle`, null; subagents cleared | cleared |
| `SessionStart` `compact` | unchanged | unchanged |
| `SessionEnd` | **sets** `ended`, null; subagents cleared | cleared |
| `SubagentStart` / `SubagentStop` | unchanged (count as today) | unchanged |

### 5.2 `changed` and the recorded detail

`changed` stays `new or state != S or len(ids) != len(old ids)`, plus one
clause: **the event sets the state, the new state is `waiting`, the new
detail differs from `D`, and the new detail or `D` is one of the three held
details (`ask_user`, `plan_approval`, `declared`)**. That clause logs
`waiting`/`permission_prompt` to `waiting`/`ask_user`, and the reverse, as a
change (a new line, `seq` + 1). It never fires for a session that is not in a
held wait: a `permission_prompt` session whose detail a subagent-only change
re-recorded as null stays unchanged on its next `permission_prompt`, as before
this step (verify round 1).

`state_since` is unchanged in logic: it moves on a change of `state` only, so
waiting-to-waiting with another detail keeps `state_since`.

Detail on a change:

- a row that **sets**: the detail in the table;
- an "unchanged" row, when `held` and something else changed (only the subagent
  count can): `D` is kept;
- otherwise: today's rule (the `notification_type` of a `Notification` event, else
  null).

So a background `SubagentStop` during an open question keeps `ask_user`. For
non-held sessions this is byte-identical to today.

### 5.3 The marker match

The match is exact equality of the Python str to one of the two `MARKERS`. A
missing `tool_input`, a non-dict `tool_input`, a non-str `command`, a different
`tool_name` (case matters: `bash` does not match), leading or trailing
whitespace, extra arguments, a path (`/usr/local/bin/sandy-await-input`),
`command -v sandy-await-input && sandy-await-input` (no redirect), or any
compound is **not** a marker. Every one of those clears the mark, because it is
"any other `PreToolUse`".

### 5.4 The mark's lifetime

- The mark survives `PostToolUse` (the measured order is Pre, Post, Stop), a
  repeated `Stop`, `StopFailure`, compaction, subagent events and notifications.
- After `waiting`/`declared`, Claude Code's `idle_prompt` (measured 60 s later)
  keeps `declared`. The next `UserPromptSubmit` gives `working` and clears the
  mark.
- A `Stop` that follows a `StopFailure` without a new prompt would read
  `declared` if still marked. Accepted: the operator is being waited on.

### 5.5 Ordering hazards (documented limits, not fixed)

Hooks of one session can interleave with a background subagent's tool calls.
A subagent `PreToolUse` after the marker clears the mark, exactly as the brief
defines. A parallel tool call issued after `AskUserQuestion` in the same message
sets `working`. Both are the same class as today's `permission_prompt` races.
Not measured: whether subagent tool-call payloads carry `agent_id`.

### 5.6 Codex

Every new branch (the tool waits, the marker, both guards, the held-detail
carry) applies only when `AGENT == "claude"`. Codex transitions stay
byte-identical: a Codex `PreToolUse` with any `tool_input`, then `Stop`, reads
`idle`. Codex never writes `awaiting_input: true`; it may write
`awaiting_input: false`, or omit the key. Pick one and test it. Writing `false`
uniformly is simpler.

### 5.7 Policy file

The `permissions` member is emitted inside the same `printf` block, only when
`_sandy_policy_act=true`. The JSON must stay valid in all four `(skip, act)`
cases (watch the commas). The strings hold `>`, `&`, `(` and spaces but no `%`,
`\` or `"`, so a `printf '%s'` with a literal is safe. No extra mount and no
mode change: it is the same file, still 0644, in the same 0755 directory.

### 5.8 Trust statement (docs)

The agent can run `sandy-await-input` whenever it likes, and can make any
session read `waiting`/`declared`. Activity is a report from the agent's own
hooks, never a boundary, exactly as before. The allow rule lets that one command
string run with no prompt. A program the agent placed earlier on `PATH` under
that name would run under the same rule (top note, item 4).

### 5.9 Stale image

With a new launch on an image built before this step (a deferred rebuild), the
old helper ignores the marker (reads `idle`), the bare marker is "command not
found", and the guarded form exits 1 quietly. Nothing breaks. No new label and
no new warning: Dockerfile.base changes, so the next build rebuilds the base, as
in 2.14.0.

## 6. Tests

New host section **§289** (title along the lines of: "a Claude session waiting
on the operator reads waiting: a pending AskUserQuestion is ask_user, a pending
ExitPlanMode is plan_approval, a turn ended after sandy-await-input is declared;
the mark clears, idle_prompt and the dialog's own permission_prompt do not
downgrade, only the two exact command strings mark and are allowed in the
policy settings, Codex is unchanged (#703)").

Shape, like §287:

- `_fx_schema` at the top, and the section's own scratch dir.
- A Python driver in a quoted heredoc, run with `python3 -I`, with every
  `SANDY_*` variable unset first. It extracts the real helper from `$SCRIPT` by
  the `CLAUDE_ACTIVITY_HELPER` regex §287(13) uses.
- For each case it feeds the payload sequence to the helper with
  `SANDY_LAUNCH_ID=L1`, `SANDY_ACTIVITY_DIR=<sb>/claude/activity`,
  `SANDY_ACTIVITY_NOW` increasing, and a marker copy at `<sb>/launch/L1/sandy-session.json`.
- It runs the real `sandy --print-state light` and `--print-state` (full) with a
  `docker` stub on `PATH` whose `ps` prints the 8-field rows. It compares each
  container's whole `activity` value.
- Results come back as `ok|FAIL\tdesc\tdetail` lines, which the section turns
  into `check`s.
- It also checks that the driver ran and produced at least N results, so the
  section cannot pass vacuously.
- It ends by removing its scratch dir and unsetting its variables and functions.
- It must survive `set -euo pipefail` with the ERR trap.
- No `head` under pipefail, no GNU-only tools. Check it with `test/lint-bash32.sh`.

**Payloads** are the measured shapes from `17-session-waiting-state.payloads.jsonl`,
written inline in the driver: `hook_event_name`, `session_id`, `tool_name`,
`tool_input.command`, `notification_type`, `source`, `agent_id`. They are
recorded from a real 2.1.352 run but replayed here: Claude Code itself is
**faked** (replayed payloads). The helper, sandy, the projector and node are
**real**. docker is a stub.

One sandbox (one container row) per case, so each case's `summary` is checked
too.

| # | Criterion (brief, or *added*) | Proof | Fake / real |
|---|---|---|---|
| C1 | **The command** prints nothing and exits 0 | §289(1): extract the `AWAIT_INPUT_HELPER` body from `$SCRIPT`, write it to a file, run it under `/bin/sh` with no args, with args (`x --y`) and with stdin data: rc 0 and empty stdout and stderr each time. §289(2): Dockerfile.base (extracted between `<<'DOCKERFILE_BASE'` and `DOCKERFILE_BASE`, as §210(9) does) has the `RUN cat > /usr/local/bin/sandy-await-input <<'AWAIT_INPUT_HELPER'` line followed by `&& chmod 0755 /usr/local/bin/sandy-await-input`, before the `ENV PATH=` line (which keeps `/usr/local/bin` via `$PATH`). Container probe: on `PATH` at that path, rc 0, no output. | §289 real script body, host `sh`; probe: **real image**, Docker host only (CI container group), not runnable here |
| C2 | **Tool waits**: `PreToolUse` `AskUserQuestion` gives `waiting`/`ask_user`, `ExitPlanMode` gives `waiting`/`plan_approval`; `PostToolUse` for either gives `working` | §289 cases `ask` and `plan`. The measured sequence is snapshotted after `PreToolUse` (published `waiting`/`ask_user`, summary `waiting`), after `Notification permission_prompt`, after `Notification idle_prompt` (both still `ask_user`), after `PostToolUse` (`working`/null) and after `Stop` (`idle`/null). The same for `plan_approval`. Unit: `Waits.test_ask_user_question`, `Waits.test_exit_plan_mode`. | replayed payloads; helper and print-state real |
| C3 | **Declared wait**: either exact form marks, and `Stop` gives `waiting`/`declared`; an unmarked `Stop` gives `idle` | §289 cases `declared-bare`, `declared-guarded` (`UserPromptSubmit`, `PreToolUse Bash marker`, `PostToolUse Bash`, `Stop`, internal `SubagentStop`; published `waiting`/`declared`), `plain` (`ls` instead: `idle`/null). Unit: `Waits.test_declared_both_forms`, `Waits.test_unmarked_stop_is_idle`. | replayed |
| C4 | **No other command string marks** | §289 case `near-miss`, one session per string, each followed by `PostToolUse` then `Stop`, all publishing `idle`/null: `" sandy-await-input"`, `"sandy-await-input "`, `"sandy-await-input now"`, `"sandy-await-input; true"`, `"sandy-await-input\n"`, `"command -v sandy-await-input && sandy-await-input"`, `"command -v sandy-await-input >/dev/null && sandy-await-input "`, `"/usr/local/bin/sandy-await-input"`, `"SANDY-AWAIT-INPUT"`; `tool_name` `bash` with the exact string; `tool_name` `Write` with `{"command": "sandy-await-input"}`; `tool_input` as the bare string `"sandy-await-input"`; `command` as `["sandy-await-input"]`. Unit: `Waits.test_only_exact_strings_mark`. | replayed |
| C5 | **The mark clears** on `UserPromptSubmit`, `PreToolUse` of another tool or command, `SessionStart` not `compact`, `SessionEnd` | §289 cases, each ending in `Stop` and publishing `idle`/null: marker then `PreToolUse Read`; marker then `PreToolUse Bash ls`; marker then `UserPromptSubmit` (published `working` before the `Stop`); marker, `Stop` (declared), `SessionStart resume`, `Stop`; marker then `SessionEnd` (published `ended`), then `Stop`; marker then `PreToolUse AskUserQuestion`, `PostToolUse`, `Stop`. Control: marker then `SessionStart compact`, then `Stop`, reads `declared`. Unit: `Waits.test_mark_clears`, `Waits.test_compact_keeps_the_mark`. | replayed |
| C6 | **No downgrade**: `idle_prompt` in any of the three waits leaves it | Inside C2/C3: after `declared`, a `Notification idle_prompt` (the measured +60 s) still publishes `waiting`/`declared`; likewise for `ask_user` and `plan_approval`. Unit: `Waits.test_idle_prompt_does_not_downgrade`. | replayed |
| C7 | **Unnamed transitions unchanged**, a `permission_prompt` wait included | §289 case `perm`: `PreToolUse Write`, `permission_prompt` (`waiting`/`permission_prompt`), `idle_prompt` (`idle`/`idle_prompt`, today's downgrade kept), `PostToolUse` (`working`). Case `plain-idle`: `Stop`, then `idle_prompt` (`idle`; entry detail as today). All existing `test_claude_activity.py`, §210 and §287 checks still pass unedited (except the named §287 edit). | replayed |
| C8 *(added, top note, item 1)* | The dialog's own `permission_prompt` keeps `ask_user`/`plan_approval` | Inside C2: published after `permission_prompt` is still `ask_user` / `plan_approval`. Unit: `Waits.test_dialog_permission_prompt_keeps_the_tool_wait`. | replayed |
| C9 *(added)* | A waiting-to-waiting detail change is logged; a held detail survives a subagent change | Unit: `Waits.test_detail_change_while_waiting_is_a_change`. `PreToolUse Write`, `permission_prompt`, then `PreToolUse AskUserQuestion`: a new JSONL line with `ask_user`, `seq` + 1, `state_since` unchanged. `Waits.test_subagent_change_keeps_held_detail`: `ask_user`, then `SubagentStart a1`: entry `waiting`/`ask_user`, `subagents_active` 1, and the line's `detail` is `ask_user`. | helper real |
| C10 *(added)* | The record's shape: `awaiting_input` on the entry, never on the line | Unit: `Waits.test_mark_is_on_the_entry_only`. It is true after the marker, still true after `PostToolUse`, false after `UserPromptSubmit`, and the JSONL key set is unchanged. | helper real |
| C11 *(added)* | **Codex unchanged** | `test_codex_activity.py`: a new test, e.g. `Codex.test_marker_and_tool_waits_do_not_apply`. `PreToolUse` with `tool_name` `Bash` and `tool_input.command` `sandy-await-input`, then `Stop`, reads `idle`; `PreToolUse` `AskUserQuestion` reads `working`. §289 also publishes one codex-record case reading `idle`. | helper real |
| C12 | **No prompt for the marker**, and nothing wider | §289(policy): run the real policy block (extracted by its BEGIN/END markers, run the way §210 runs it) for `(claude, skip, act)` = `(1,true,1)`, `(1,false,1)`, `(1,true,0)`, `(1,false,0)`, `(0,true,1)`. With `act=1`, `jq '.permissions'` equals exactly `{"allow":["Bash(sandy-await-input)","Bash(command -v sandy-await-input >/dev/null && sandy-await-input)"]}`, the file parses, and `.hooks` still has 10 keys. With `act=0` there is no `permissions` key (or no file). With no claude, no file. Rig (§2.1): with these two rules Claude Code 2.1.352 runs both forms unprompted and still prompts for `sandy-await-input now` and `sandy-await-input; touch x`. Container probe: the mounted policy file carries the two rules. | §289: the real block, stubs around it. Rig: **real Claude Code, userSettings layer**. Policy-layer honouring: **unverified** (§2.2), for the operator's host check |
| C13 | **Vocabulary**: `_SANDY_ACT_DETAILS` has the three; `--print-schema` lists them; published in both modes; any other detail still `null`; no free text; `schema_version` 4 | §289: `$_SCHEMA_CACHE` `activity.details` equals the five-value list in order, and `schema_version` is 4. Every case above is published in light and full mode with identical `activity`. A hand-written entry with detail `"Declared"`, `"declared "` or `"ask_user\n"` publishes `null`. §287(14) (edited) still holds `emitted == set(details)` thanks to fixtures `d5`–`d7`. | real sandy, real node |
| C14 | **Trust unchanged** in the docs | §289(docs): presence checks for the trust sentence in SPECIFICATION.md C.2 Safety, SPEC_INTROSPECTION.md, and docs/guide/agents.md (e.g. "can run `sandy-await-input` whenever" and "a report, never a boundary"). | docs text |
| C15 | **Contract docs**: SPEC_INTROSPECTION lists the three with `since` 2.15.0; SPECIFICATION's state table has the transitions and 2.1.352; docs/guide says what `waiting` covers | §289(docs): presence checks for `ask_user`, `plan_approval`, `declared` and `2.15.0` in SPEC_INTROSPECTION.md's activity block; `2.1.352`, `ask_user` and `sandy-await-input` in SPECIFICATION.md; `ask_user` or `AskUserQuestion`, and `sandy-await-input`, in docs/guide/daemon.md and agents.md. Presence only: C2–C13 prove the behaviour. | docs text |
| C16 *(added)* | Generated docs in sync; portability | `bash test/regen-config-docs.sh --check`, `test/regen-template.sh --check`, `test/regen-doctor.sh --check`; §89 / `test/lint-bash32.sh`. | real |

The brief's test mutations, plus the plan's own, are in §7. The section must fail
for each one. Unit-test names follow the file's existing style
(`class Waits(Base)`, `test_<what>`). §289 check descriptions start
`§289(<n>)`, as other sections do.

## 7. Verification

Run in this order, one suite at a time:

```sh
python3 test/test_claude_activity.py
python3 test/test_codex_activity.py
python3 test/mutate-codex-activity.py        # every anchor still found, all caught
bash test/run-tests.sh --only host --sections '210,287,288,289'
bash test/run-tests.sh --only host --sections '89'          # portability lint
bash test/regen-config-docs.sh --check && bash test/regen-template.sh --check && bash test/regen-doctor.sh --check
bash test/run-tests.sh --host-only                           # the gate, once, timeout 600000
```

Mutations, each on a **scratch copy of the tree**, never this checkout. Check
`df -h /tmp` first, and copy without `.git` and `.test_output`. In the copy, run
`bash test/run-tests.sh --only host --sections '289'`, and for helper mutations
also `SANDY_SCRIPT=<copy>/sandy python3 test/test_claude_activity.py`. Each must
fail:

| Mutation | Expected to fail |
|---|---|
| M1 (brief) Another tool's `PreToolUse` no longer clears the mark | §289 "marker then Read then Stop is idle" |
| M2 (brief) `UserPromptSubmit` no longer clears | §289 marker-then-prompt case |
| M3 (brief) `SessionStart` (non-compact) no longer clears | §289 resume case |
| M4 `SessionEnd` no longer clears | §289 end case |
| M5 (brief) Drop the `idle_prompt` guard | §289 declared / ask / plan after `idle_prompt` |
| M6 (brief) Exact match becomes `.strip() in MARKERS`, or `"sandy-await-input" in command` | §289 near-miss cases |
| M7 Drop the tool-wait `permission_prompt` guard | §289 `ask_user` after `permission_prompt` |
| M8 `_SANDY_ACT_DETAILS` without the three | §289 published details (become `null`), schema list |
| M9 Drop the `AGENT == "claude"` gate on the marker | `test_codex_activity` new test; §289 codex case |
| M10 Allow rule `Bash(sandy-await-input:*)`, or written when `act=0` | §289 policy checks (and §210(6) for the second) |
| M11 Drop the new `changed` clause | `Waits.test_detail_change_while_waiting_is_a_change` |
| M12 Remove the `chmod 0755` or the `RUN` line for the command | §289(2) |
| M13 The command prints something (`echo ok`) or exits 1 | §289(1) |

Also confirm the probe ran: §289's "driver ran" check must fail when the helper
regex is broken. For example, rename the heredoc marker in the copy; the section
then fails instead of passing vacuously.

## 8. Deviations

- **The dialog's `permission_prompt` keeps the tool-wait detail** (top note, item 1).
  The brief says unnamed transitions are unchanged. This one changes only for
  `ask_user`/`plan_approval`, which are new. Without it the new details would
  last about 6 s on 2.1.352.
- **The held detail survives a subagent-count change** (§5.2). Today a
  subagent-only change re-records the detail as null. For the three new waits it
  keeps the detail. Every other path is unchanged.
- **The allow rule is written only with the activity hooks** (top note, item 2), not
  "whenever prompts are on". This keeps §210(6) as it is.
- **"Both projectors" means the one node projector serving both modes.** D14
  (step 15, operator round 4) removed the jq projector.
- **§287 is edited** (fixtures `d5`–`d7` and the §287(14) vocabulary object).
  The brief requires `--print-schema` to list the new values, and §287(14) pins
  the old list.
- **The cancel case is documented, not fixed** (top note, item 3). It is measured that
  nothing fires.
- **The container probe gains two checks.** They run only on a Docker host. They
  are the only real-image proof of C1 and C12.

## 9. Out of scope

- Step 18 (#705): the `decide-with-me` skill, the `AskUserQuestion` routing
  hooks and `SANDY_CLAUDE_DECIDE`. Nothing here names a skill.
- The marker or tool waits for Codex (the mapping is unchanged; its payload was
  not measured) and for any other agent.
- Registering `PermissionRequest` or `PostToolUseFailure` for Claude.
- Detecting a cancelled dialog, or any staleness threshold.
- #704 (a live session reading `ended`).
- A jq projector for `activity` (D14's follow-up).
- A new image label or stale-image warning for the command (§5.9).

## Operator answers (2026-12-18)

The operator decided the four questions in the plan's top note, one at a time, each
on the planner's recommended option:

1. **The marker's allow rule and a planted `sandy-await-input`: accept and
   document.** The rule stays on the bare command name (D17's two forms). The trust
   section of the docs states that the rule matches the command string, so a program
   planted earlier on `PATH` under that name (e.g. in `~/.local/bin`) would run
   without a prompt; planting one needs a write outside the workspace, which is
   itself prompted when prompts are on.
2. **The dialog's own `permission_prompt` keeps the tool wait.** While the session
   holds `ask_user` or `plan_approval`, a `Notification` `permission_prompt` leaves
   state and detail unchanged. Every other `permission_prompt` behaves as today.
3. **A cancelled dialog stays `waiting`, documented.** Nothing fires on Esc
   (measured on 2.1.352), so the wait holds until the next prompt or tool call. The
   docs and SPECIFICATION's state table say so and point consumers to
   `last_event_ts`. No timeout. #703 still closes with this step (`Fixes #703`).
4. **The allow rule is written only with the activity hooks.** §210(6) stays as it
   is. A note in step 18's brief asks that step's planner to revisit this, since
   step 18 is what makes agents run the marker routinely.

## Orchestrator additions

- The new `changed` clause is limited to the held waits (see 5.2). A regression
  check pins the HEAD result for UserPromptSubmit, PreToolUse Write,
  permission_prompt, SubagentStart a1, permission_prompt: `waiting`, detail null,
  seq 3 (in `test_claude_activity.py` and §289).
- §289(12d) and (12e) fail when the extracted policy block did not run (a
  sentinel file written after the block's eval).
- docs/guide/daemon.md: the repeated "a report" is reworded.

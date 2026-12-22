# Step 19: Claude sessions start in the fullscreen renderer unless the operator chose otherwise (#720)

> **STOP: operator decision needed before implementation (D21's own stop condition).**
>
> D21 says: "If the research shows the setting does not override one of Claude Code's
> automatic fallbacks, the step stops and asks." It does not. Measured on Claude Code
> **2.1.352** in the pty rig (Findings F3 to F5): `"tui": "fullscreen"` in the user
> `settings.json` (and in `--settings`) does **not** override the fullscreen boot canary,
> neither its one-launch "strike" nor its sticky "disabled" record. Only
> `CLAUDE_CODE_NO_FLICKER=1`, or removing the record from `.claude.json`, brings
> fullscreen back. So the seed D21 decided, on its own, does not fix the failure #720
> reports.
>
> Options:
>
> 1. **(Recommended) Keep D21's seed, and clear Claude Code's three fallback records when
>    the container starts.** In `user-setup.sh`, in the existing #505 `.claude.json`
>    program, which runs in every Claude container before any agent starts, delete
>    `fullscreenBootPending`, `fullscreenBootStrikes` and `fullscreenAutoDisabled` from
>    the sandbox's `.claude.json`. Claude Code scopes these records to "this machine". It
>    already ignores another host's pending record (F6), and every sandy container is a
>    new host (no `--hostname`). Only the strike and sticky records have no host field,
>    so they are the only ones that carry from one container to the next. The fallback
>    still protects a crash loop *inside* one container. This adds no env var and no
>    config key. The operator's `"tui": "default"` still wins, because it is a setting
>    and nothing here overrides it. D22 (2.15.1, no new key, field or flag) holds. Risk:
>    if Claude Code renames these keys, the clearing silently becomes a no-op. It is
>    documented as measured on 2.1.352, with the rig kept, to re-measure on bumps.
> 2. **Set `CLAUDE_CODE_NO_FLICKER=1` for the Claude pane only when the host
>    `settings.json` has no `tui` key.** This works (F5) and keeps the operator's opt-out,
>    because sandy sets nothing when the host sets `tui`. But it reverses D21's explicit
>    "sandy does not set `CLAUDE_CODE_NO_FLICKER`". It also disables Claude's crash
>    protection even within one container, ignores a `tui` the agent writes into the
>    sandbox settings, and needs the host's `tui` read in all three branches anyway.
> 3. **D21 as written (seed only).** On 2.1.352 it changes nothing measurable: with no
>    `tui` key Claude already starts fullscreen (F2), and the seed does not beat the
>    fallback (F3, F4). It would ship as a "fix" that does not fix #720's symptom. Not
>    recommended.
> 4. **Seed only, and document `SANDY_EXTRA_ENV=CLAUDE_CODE_NO_FLICKER=1` (a privileged
>    key) as the operator's workaround.** No product fix.
>
> **This plan is written for option 1.** If the operator picks option 3, drop §4.3 and
> §6's §295, and keep the rest. Option 2 would need a new plan.

## 1. Outcome

Every Claude sandbox's seeded `settings.json` carries `"tui": "fullscreen"` when the
operator's host `~/.claude/settings.json` does not set `tui`. A host value (`"default"`,
anything else, even `null`) comes through unchanged. This holds in the node, jq and
no-tool branches; the no-tool branch now reads the one host key it needs to honour that
choice. Every Claude container also starts with no record of an earlier container's
fullscreen failures, because `user-setup.sh` removes Claude Code's three per-machine
fallback records from the sandbox `.claude.json` before any agent starts. So the
fallback can no longer leave a sandbox in the classic renderer across launches. sandy
sets no `CLAUDE_CODE_NO_FLICKER` and adds no key. A launch without Claude is unchanged.
SPEC §4, C.2 and the user-setup appendix describe it, and `docs/guide/agents.md` explains
why and how to opt out.

## 2. Findings

All measurements ran on Claude Code **2.1.352** (`claude --version`), on Linux in this
sandbox. The rig is `steps/19-tui-fullscreen-default.rig.py`, derived from step 18's. It
uses a scratch `CLAUDE_CONFIG_DIR` holding a stripped `.claude.json` (all `fullscreen*`
keys and `projects` removed, workspace pre-trusted) and a minimal `settings.json` with or
without `tui`. Claude runs in a 160x50 pty with `TERM=xterm-256color` and
`--debug-file`, and is killed with SIGKILL (or SIGTERM) after N seconds. Fullscreen is
read off the raw output: the alternate screen (`CSI ?1049h`) and mouse tracking
(`CSI ?1000h/?1002h/?1003h/?1006h`). Classic emits none of them. Each run also prints the
`fullscreen*` keys of `.claude.json` and the debug log's `fullscreen` lines. The token
came from `/proc/362/environ` and was never printed.

- **F1. The setting is read.** `"tui": "default"` gives classic (no alt screen, no mouse
  modes); `"tui": "fullscreen"` gives fullscreen.
- **F2. On 2.1.352 the default with no `tui` key is fullscreen.** So the seed changes
  nothing on a healthy sandbox today. It pins the intent against a future default change
  or an A/B. The issue saw a 2.1.348 sandbox in fullscreen and a 2.1.353 one in classic.
  F3 and F4 explain that without any default change.
- **F3. Where the canary is recorded: `.claude.json` (the global config, i.e.
  `$CLAUDE_CONFIG_DIR/.claude.json` = `$SANDBOX_DIR/claude/.claude.json` in sandy).**
  - At start a fullscreen launch writes
    `fullscreenBootPending: {"<pid>": {startedAt, version, host, platform}}`. When healthy
    it removes the entry and logs `fullscreen boot canary: healthy`. Healthy came after
    more than 8 s and within 20 s in the rig.
  - SIGTERM before healthy withdraws the entry (`fullscreen boot canary: withdrawn`) and
    records no strike. SIGKILL before healthy (killed at 1, 2, 3, 5 and 8 s) leaves the
    entry.
  - The next launch on the **same host** with a dead pid becomes
    `fullscreenBootStrikes: {count: 1, version}` and starts **classic** once, with debug
    `fullscreen disabled: a previous fullscreen launch on this machine died before it was
    healthy (strike) · /tui fullscreen or CLAUDE_CODE_NO_FLICKER=1 to override`. The
    launch after that is fullscreen again.
  - A second death before healthy while a strike is recorded gives
    `fullscreenAutoDisabled: {version, at, strikes: 2}` ("(tripped)", then "(disabled)").
    From then on **every** launch is classic. This is the sticky auto-disable.
  - `fullscreenAutoDisabled` whose `version` differs from the running Claude Code is
    dropped and fullscreen returns (set to `2.1.300`: fullscreen, record removed). So a
    Claude Code upgrade clears it, which may be why one version "fixed itself".
- **F4. `tui: "fullscreen"` does not override the canary.** With a fresh pending record:
  the strike launch is classic with `tui: "fullscreen"` (and with `"default"`). With
  `fullscreenAutoDisabled`: classic with `tui: "fullscreen"` (two runs), with
  `--settings '{"tui":"fullscreen"}'`, and with the record's `strikes` field removed.
  **This is D21's stop condition.**
- **F5. `CLAUDE_CODE_NO_FLICKER=1` overrides the sticky record** (fullscreen with
  `fullscreenAutoDisabled` present). It also **overrides the operator's
  `"tui": "default"`** (fullscreen), which confirms D21's reason for not setting it.
  `CLAUDE_CODE_NO_FLICKER=0` with no `tui` gives classic.
- **F6. The pending record is per host.** A pending entry whose `host` was rewritten to
  another name was ignored: the next launch was fullscreen and healthy, and Claude left
  the foreign entry in the file, so such entries accumulate. sandy passes no
  `--hostname` (grep of `sandy`), so each container has a new hostname. A container
  killed during Claude's start cannot by itself trip the canary for the next container.
  The strike and the sticky record have **no host field**, so once tripped **inside one
  container** (for example two SIGKILLs before healthy: an OOM kill under `SANDY_MEM`, a
  crash), they carry into every later container until the Claude Code version changes.
- **F7. Clearing works.** The sticky state with the three keys deleted (nothing else
  changed) came up fullscreen and healthy with `tui: "fullscreen"`. Nothing else under
  the config dir (`state/`, `sessions/`) carries it.
- **F8. sandy's launch flags do not change it.** No `tui`, with
  `--permission-mode bypassPermissions --append-system-prompt x --allowedTools Read
  --settings {"crossSessionInbound":"refuse"}`: fullscreen. `"tui": "default"` with the
  same flags: classic. The managed policy settings (`/etc/claude-code`) could not be
  written here (read-only in this sandbox), so the policy layer was not part of the rig.
- **F9. Binary strings (explanation only, not evidence).** The 2.1.352 binary also holds
  `fullscreen disabled: turned off on this machine after repeated failed starts (recorded
  sticky auto-disable, honoured at REPL mount) · /tui fullscreen or
  CLAUDE_CODE_NO_FLICKER=1 to override`, plus `tengu_fullscreen_crash_auto_off`. The rig
  never produced that message. The only persisted `fullscreen*` config keys in the
  binary are the three above plus `fullscreenUpsellSeenCount`, an upsell counter that is
  not part of this. The JS is bytecode, so the gate could not be read. Whether that path
  reads a fourth record is **unverified**. If it uses `fullscreenAutoDisabled`, option 1
  covers it.
- **F10. tmux (not run: no tmux in this sandbox).** Fullscreen turns on mouse tracking
  (1000/1002/1003/1006, measured). Classic turns on none. sandy's `tmux.conf` has
  `set -g mouse on` and rebinds no `MouseDown*`/`MouseDrag*` key (grep). In tmux's
  default bindings, a drag goes to the pane (`send-keys -M`) when the pane has asked for
  the mouse (`#{mouse_any_flag}`), and enters copy mode otherwise. So the dependency is
  `mouse on` with the default drag bindings. Under classic (no mouse modes) tmux takes
  the drag, which is #720's symptom. **Unverified here**: the operator checks this on
  the host (§7).
- **F11. Code as it is (c87c9cf).** The node branch's `defaults` object is at sandy
  ~25113, the jq `has()` chain at ~25262, and the two no-tool `printf` seeds at
  ~25338/25340. The no-tool branch never reads the host file today, and an existing
  sandbox file there keeps its content except the #505 skip keys. The container-side
  `.claude.json` program is the `<<'SANDY_PRETRUST'` heredoc in `generate_user_setup()`
  (~16113). It is "the copy that cannot be skipped", runs after the staged-file move and
  before any pane, and writes only when something changed. `_sandy_json_set_top` (~1184)
  is the no-tool tokenizer. No reader exists.
- **Dead ends.** Do not read the gate out of the binary (bytecode; the memory note
  "Claude TUI rig" applies). Do not rely on `--settings` (F4). Do not delete records
  host-side with `json_merge`: it is node-only and a no-op without node. The container
  program always has node.

## 3. Files

| File | Change |
|---|---|
| `sandy` | (a) `_sandy_json_get_top`, a new no-tool reader beside `_sandy_json_set_top`. (b) The seeding block: `tui` only-if-absent in the node `defaults` and the jq chain. The no-tool branch reads the host `tui` and puts it, or `"fullscreen"`, into both `printf` seeds. (c) `generate_user_setup()`'s `SANDY_PRETRUST` program deletes the three fallback records. Comments say what was measured, on which version, and to re-measure on Claude Code bumps. |
| `templates/user-setup.sh.tmpl` | Generated. Regenerate with `test/regen-template.sh`; never hand-edit. |
| `test/run-tests.sh` | New §294 (seed, every branch) and §295 (container clearing). Nothing existing is edited. |
| `SPECIFICATION.md` | §4 Seeding step 3 (`tui`, only-if-absent, the no-tool host read), §4 step 6 paragraph and the user-setup `.claude.json` pre-trust paragraph (~line 2303: the three records removed), C.2 "Sandy defaults merged on every launch" JSON (add `"tui": "fullscreen"`). E.13a needs no change; it describes the mechanism, not the keys. |
| `docs/guide/agents.md` | New section "Claude Code's fullscreen renderer" after the Console-profile section: what sandy seeds and why (mouse selection under tmux, the fallback), how to opt out (`"tui": "default"` in the host `~/.claude/settings.json`), that the opt-out applies to host Claude too, that fallback records are cleared per container, and that `/tui` cannot switch a sandy session. |
| `docs/DESIGN-NOTES.md` | A short probe-results entry under "Agent Selection" or "Per-project Sandboxes": F3 to F7, the version, and the pointer to the rig. Rationale only. |
| `steps/19-tui-fullscreen-default.rig.py` | Already written by the planner. The measurement rig, kept like steps 17/18's. Not part of the suite. |

No regenerated config docs: no key changes, so `regen-config-docs.sh` and
`regen-doctor.sh` must still report "no change" (`--check`).

## 4. Interfaces

### 4.1 `_sandy_json_get_top` (new, in `sandy`, directly after `_sandy_json_array_add_top`)

```
# _sandy_json_get_top FILE KEY
#   KEY matches [A-Za-z_][A-Za-z0-9_]* (else rc 2).
#   rc 0: KEY is a top-level key whose value is a JSON string; prints the raw token
#         including its quotes, byte for byte (escapes not decoded), no newline.
#   rc 1: KEY is not a top-level key (nested same-name keys do not count); prints nothing.
#   rc 3: KEY is top-level but its value is not a string (number, object, array,
#         true/false/null); prints nothing.
#   rc 2: refused, with the reason on stderr; the same refusals as _sandy_json_set_top
#         (empty file, not one object, unterminated string, unbalanced brackets, data
#         after the object, a control character, a top-level key with an escape,
#         KEY more than once).
```

It is one awk, with the same tokenizer as `_sandy_json_set_top`, following the precedent
of `_sandy_json_array_add_top` ("same tokenizer and refusals, one awk"). It writes nothing.
It must be BSD-awk-safe, like its siblings.

### 4.2 Seeding block (`sandy`, inside `if _sandy_agent_has claude; then … fi  # end Claude settings seeding`)

- **node:** add `tui:'fullscreen'` to `const defaults = {…}`. The loop already applies
  only-if-absent (`if (!(k in s))`). Single quotes only: the program is a double-quoted
  shell string, and no `"` may appear in any added comment.
- **jq:** add `(if has("tui") then . else .tui = "fullscreen" end) |` beside the
  `spinnerTipsEnabled` line. Use `has()`, never `//=`, because `//=` replaces a host
  `null`/`false` (the §96 lesson). No apostrophe in any added comment (APOSQ: the program
  is a single-quoted string).
- **no-tool:** before the `if [ ! -s "$SEED_SETTINGS" ]` seed, and only when that seed
  will run:

  ```
  _tui_frag=',"tui":"fullscreen"'
  if [ -n "$SEED_HOST_SRC" ] && [ -s "$SEED_HOST_SRC" ]; then
      _tui_v="$(_sandy_json_get_top "$SEED_HOST_SRC" tui 2>"<err capture>")" ; rc=$?
      rc 0 + value matches ^"[A-Za-z0-9_.:@/+-]*"$  -> _tui_frag=",\"tui\":$_tui_v"
      rc 0 otherwise, or rc 3                          -> _tui_frag=""; warn (W1)
      rc 2                                              -> _tui_frag=""; warn (W2)
      rc 1                                              -> keep ',"tui":"fullscreen"'
  fi
  ```

  Both `printf` literals gain `%s` right after `"spinnerTipsEnabled":false`, fed
  `"$_tui_frag"`. The fragment is never built from an unchecked host value. A
  `%` in a value cannot occur (charset), and it goes in as an argument, never as part of
  the format. Unset the temporaries afterwards (`_tui_frag _tui_v …`).
- Warnings (host-side `warn`, one line each):
  - W1: `host settings.json sets tui to a value sandy cannot copy without node or jq; the sandbox settings.json leaves tui out, so Claude Code uses its own choice. Install node or jq to carry it.`
  - W2: `cannot read tui from the host settings.json without node or jq (<reason>); the sandbox settings.json leaves tui out.`
- An existing sandbox `settings.json` in the no-tool branch (`-s`) is **not** given `tui`
  (§5).

### 4.3 Container clearing (`generate_user_setup()`, the `SANDY_PRETRUST` node program)

After the existing `set(...)` lines and before `if (!changed) process.exit(0);`:

```js
// Claude Code fullscreen fallback records (measured on 2.1.352, #720): ...
for (const k of ["fullscreenBootPending", "fullscreenBootStrikes", "fullscreenAutoDisabled"]) {
    if (Object.prototype.hasOwnProperty.call(d, k)) { delete d[k]; changed = true; }
}
```

Exactly these three keys. Never a `fullscreen*` prefix match: `fullscreenUpsellSeenCount`
must survive. Everything else about the program stays: no rewrite when nothing changed,
mode kept, regular-file-only reads, an unparseable file left alone. The shell comment
above the heredoc names the records, says why each container is a new "machine" (F6), and
says to re-measure on Claude Code bumps with `steps/19-tui-fullscreen-default.rig.py`.

No new env var, config key, flag, exit code, schema field or marker field.

## 5. Behaviour and edge cases

- **Only-if-absent means "the key is present", whatever the value.** A host `"tui": null`,
  `false`, `5` or `{}` is kept as is in node (`in`) and jq (`has`). This is "any other
  host value comes through unchanged".
- **The host file is the base, every launch.** An agent that writes `tui` into the
  sandbox `settings.json` is overwritten at the next launch by the host's value, or by the
  seed. That is how every other only-if-absent default behaves, and it is #716's
  territory, not this step's.
- **no-tool, new file:** no host file, an empty one, or one without a top-level `tui`
  gives `"tui":"fullscreen"`. A host string `tui` in the safe charset is copied as is
  (`"default"` → `"default"`). Anything else gives no `tui` plus a warning: sandy never
  guesses past an operator's choice it cannot read. Both permission variants (skip on and
  off) behave the same.
- **no-tool, existing file:** left as is for `tui`. The documented rule for this branch
  is "an existing file keeps its content", apart from the #505 skip keys, and that stays.
  The clearing in §4.3 is what un-sticks such a sandbox; Claude's own default (F2) gives
  fullscreen. This is in SPEC and in Deviations.
- **The clearing runs in every Claude container**, whatever `tui` is. With
  `"tui": "default"` it changes nothing visible. It runs before any pane, named session
  or `--bg` job, so it never edits a file a running Claude holds. It writes only when one
  of the three keys is present. `docker exec`/`--attach` into a running container does
  not re-run it, which is correct: same container, same machine.
- **Within one container the fallback still works.** Two deaths before healthy in one
  container still leave the rest of that container's launches classic. sandy removes the
  record only at the next container start.
- **A session with no Claude agent:** both changes sit behind `_sandy_agent_has claude`
  (host) and `_sandy_has_claude` (container). Nothing else changes.
- **No `CLAUDE_CODE_NO_FLICKER`** anywhere: not in `RUN_FLAGS`, not exported in
  `user-setup.sh`, not in the agent command.
- **Quoting traps:** a `"` in the node seeding program, or a `'` in the jq program, the
  heredoc-wrapped node in `user-setup.sh`, or any comment in a multi-line `'…'` argument,
  has shipped outages before. `bash -n` cannot see them. §294's behavioural run and §89's
  lint catch them.
- **Image hash.** The `user-setup.sh` text changes, so images rebuild once on upgrade.
  This is expected; do not suppress it.

## 6. Tests

New sections take the next free numbers: **§294** and **§295** (D7; §293 is the last
used). Both survive `set -euo pipefail` and the ERR trap, unset the `SANDY_*` variables
inherited from this sandbox, make their scratch with `mktemp -d` canonicalized
(`cd … && pwd -P`), and define and use nothing from another section. All proofs run the
real code, extracted from `sandy` or from the regenerated template. Only `node`/`jq`
availability is varied, with PATH farms, never a fake of Claude Code. Claude Code's own
reaction to the records is proved by the planner's rig against the **real** binary
(F3 to F7), not by the suite.

### §294: the seeded `tui`, in every branch

Model it on §168's `_s168_seed`: extract the seeding block with the same awk, eval the
handoff helpers, `_sandy_write_atomic`, **and** `_sandy_json_set_top`,
`_sandy_json_get_top` (sed ranges from `sandy`), run under a PATH farm per branch, stage,
commit, apply, and read the result back with jq. The farm needs `awk` for the no-tool
branch; §272's `_path_farm` is the pattern. Capture stderr for the warning checks; do not
use §168's `warn() { :; }`, use one that prints.

| Criterion | Checks (all against the real seeding code; fake = PATH farm only) |
|---|---|
| (0) probe | The block is extracted (non-empty, holds `node -e`, `command -v jq`, `end Claude settings seeding`). Each farm really has, or lacks, node and jq. Otherwise the branch checks pass vacuously. |
| **Seeded** | (1:node), (1:jq): with no host file and with a host file lacking `tui` (holding `"theme":"light"`), `.tui == "fullscreen"`, and the host key survives. (1:none-skip) with `SANDY_SKIP_PERMISSIONS=true` and (1:none-noskip) with `=false`, a new sandbox: `.tui == "fullscreen"`, and the result parses as JSON. |
| **Operator wins** | (2:node), (2:jq): host `"default"`, `"fullscreen"`, `"other-value"`, `null`, `false` and `{"x":1}` each come through exactly (jq `-c .tui` equality). (2:none-skip/noskip): host `"default"` → `"default"` in both literals. Host `5` and host `"a b"` → no `tui` key, plus a stderr line naming `tui` (W1). Host `{"tui":"default","tui":"x"}` (duplicate) → no `tui`, W2. A host file with `tui` only nested (`{"a":{"tui":"default"}}`) → `"fullscreen"`, because a nested key is not the operator's top-level choice. |
| **Nothing wider (no Claude)** | (3) the block run with `_sandy_agent_has() { return 1; }` writes no `settings.json`. |
| **Nothing wider (no env, no key)** | (4) on `_fx_a6`'s recorded `docker run` argv for a Claude launch (`_a6_launch` case, `_a6_agent_args`), no token contains `CLAUDE_CODE_NO_FLICKER`; the regenerated template contains no `CLAUDE_CODE_NO_FLICKER`; `$_SCHEMA_CACHE` (`_fx_schema`) has no key matching `TUI\|FULLSCREEN\|FLICKER`. End with `_a6_done`. |
| `_sandy_json_get_top` unit | (5) rc and output for: string (rc 0, raw token), absent (1), nested only (1), non-string (3), malformed or duplicate (2, reason on stderr), escaped top-level key (2). The file is never modified (cmp). |

### §295: the container drops Claude Code's fallback records

Extract the `SANDY_PRETRUST` program from `templates/user-setup.sh.tmpl` with §223's awk.
Needs node and jq; skip with a reason otherwise.

| Criterion (planner's own; the brief missed it because of the stop) | Check |
|---|---|
| (0) probe | The program is extracted (holds `hasTrustDialogAccepted` and `fullscreenAutoDisabled`). |
| (1) each record goes | A `.claude.json` holding all three records, trust already set, plus `"theme":"light"`, `"operatorKey":"keep"` and `"fullscreenUpsellSeenCount":3`: after the run, `has()` is false for each of the three, checked as **three separate checks**, so dropping any one key from the list fails its own check. |
| (2) nothing else changes | theme, operatorKey, `fullscreenUpsellSeenCount` and projects are unchanged (no prefix deletion). |
| (3) one record alone triggers the write | A complete file holding only `fullscreenAutoDisabled` is rewritten without it, which proves `changed = true` is set. |
| (4) no record, no write | A complete file with none of them keeps its inode (as §223(4)). |
| (5) placement | The deletion is inside the program that §223(6) already proves runs after the staged move and before the first pane. Assert that the template line naming `fullscreenAutoDisabled` lies between `<<'SANDY_PRETRUST'` and the closing `SANDY_PRETRUST`. |

**Documents** (criterion from the brief) are verified by reading, not by a new check: SPEC
§4 step 3 and C.2 list `tui`, the pre-trust paragraph names the three records, and
agents.md has the why and the opt-out. Existing guards that must still pass: §119
(no new key, so nothing to add), §46/§114(17a) (`regen-config-docs.sh --check`), the
template regen check, §89/§265 lint.

**Faked vs real:**
- Seeding branches: real code; the only fake is PATH.
- Clearing: real program on real files.
- Claude Code's reaction to `tui` and to the records: real binary, planner's rig, here on
  Linux.
- tmux mouse routing: not tested here (operator host check).
- macOS (BSD awk running `_sandy_json_get_top`, BSD userland in §294's farms):
  unverified, carried for the operator's Mac run.

## 7. Verification

```sh
test/regen-template.sh --check
test/regen-config-docs.sh --check
test/regen-doctor.sh --check
bash test/lint-bash32.sh
bash test/run-tests.sh --only host --sections '294,295,168,223,96,110,114,272,89'
bash test/run-tests.sh --host-only        # the gate, once, 600000 ms timeout
```

Expect the gate at c87c9cf's 4892 checks plus the new ones, with the same 5 skips.

Mutations, each on a scratch copy of the tree (never this checkout), each expected to
turn a named check red:

1. Remove `tui:'fullscreen'` from the node `defaults` → §294(1:node).
2. Node: `s.tui = 'fullscreen'` unconditionally → §294(2:node) (`default`, `null`).
3. Remove the jq `has("tui")` line → §294(1:jq).
4. jq `.tui //= "fullscreen"` → §294(2:jq) `null`/`false` cases.
5. Drop `%s`/`$_tui_frag` from the skip-on `printf` only → §294(1:none-skip); from the
   skip-off one only → §294(1:none-noskip).
6. No-tool ignores the host (`_tui_frag` always fullscreen) → §294(2:none) `default`.
7. No-tool copies an unchecked value (drop the charset test) → §294(2:none) `"a b"`
   (and/or invalid JSON).
8. `_sandy_json_get_top` counts nested keys (drop the depth test) → §294(5) and the
   nested-only case.
9. Delete each of the three keys from §4.3's list, one at a time → §295(1) for that key.
10. Prefix delete (`k.startsWith('fullscreen')`) → §295(2).
11. Omit `changed = true` → §295(3).
12. Export `CLAUDE_CODE_NO_FLICKER=1` in the template or add `-e` to `RUN_FLAGS` →
    §294(4).

Unverified here, for the operator (host, real Docker/tmux, real login):

- In a real sandy session on the host, a mouse drag on Claude's text selects in Claude
  (no yellow tmux copy-mode highlight, no `[0/N]`).
- A sandbox holding `fullscreenAutoDisabled` (with the running version) comes up
  fullscreen at the next `sandy` launch.
- With `"tui": "default"` in the host settings, it comes up classic.
- Managed policy settings present (F8) do not change it.
- The macOS host suite.

## 8. Deviations

- **D21's stop condition is met** (top of plan). The plan adds the container-side clearing
  (option 1), which D21 did not name. It needs the operator's go. It keeps every stated
  part of D21: the seed only when absent, the host wins, no `CLAUDE_CODE_NO_FLICKER`, no
  key. D22 is unaffected.
- **The no-tool branch now reads one host key (`tui`).** The brief requires "operator
  wins in every branch", and that is impossible without a read. The rest of that branch
  still never reads the host file.
- **An existing no-tool sandbox file is not given `tui`.** The brief's acceptance names
  "the no-tool seeds"; this keeps the branch's documented "existing file keeps its
  content" rule. The clearing covers the symptom there.
- **Research item "inside sandy's tmux, a mouse drag is Claude's selection"** could not be
  measured: tmux is forbidden here. It is reasoned in F10 and carried to the operator.
- **The managed policy layer** was not in the rig (read-only here). `--settings` and user
  settings were.

## 9. Out of scope

- #716 (a sandbox's own `settings.json` edits being rebuilt from the host's each launch).
- Seeding `tui` into an existing no-tool sandbox file, or a general no-tool host merge.
- Any `CLAUDE_CODE_NO_FLICKER` handling, a sandy key for the renderer, or `/tui` inside
  sandy sessions.
- Claude Code's unreproduced "turned off on this machine … honoured at REPL mount" path
  beyond what clearing `fullscreenAutoDisabled` covers (F9). If it turns out to use
  another record, that is a follow-up issue.
- Other agents' renderers.

## Operator answers (2026-12-22)

1. **D21 reopened; option A.** The rig showed that `"tui": "fullscreen"` does not override Claude Code's automatic fallback, which is D21's stop condition. The operator chose option A ("go A, clear the fallback records at container start"):
   - Keep the `"tui": "fullscreen"` seed, added only when absent.
   - The container also deletes exactly `fullscreenBootPending`, `fullscreenBootStrikes` and `fullscreenAutoDisabled` from Claude's `.claude.json` at every start, before Claude runs (§4.3 of this plan).
   - No `CLAUDE_CODE_NO_FLICKER` and no new config key: the host `"tui"` value is still the opt-out.
   - D22 holds: the step ships as **2.15.1**.
   - The plan's smaller choices stand as written: `_sandy_json_get_top` for the no-node/no-jq branch; an existing `settings.json` in that branch is not given `tui`; test sections §294 and §295.

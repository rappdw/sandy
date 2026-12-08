# Step 03: A launch with neither node nor jq still pins `crossSessionInbound` (#528)

Closes #528 (`Fixes #528`; step 02 was `Part of #528`).

**Can be done as briefed.** No operator decision changes: no row of the PLAN.md
Decisions table, no security invariant or compatibility rule in `CLAUDE.md`, no
record under `decisions/`. No new dependency (awk is already what the #505 helper
uses). One deviation the operator should see (section 8): an **existing test,
§114(6c), has to be rewritten**, because it asserts the exact behaviour the brief
removes ("a foreign file is left untouched with a warning naming cannot-be-merged").
The brief does not name it. §114(6)'s harness also has to load one more function.

## 1. Outcome

On a host with neither `node` nor `jq` on `PATH`, `_sandy_csi_write`'s last-resort
branch edits the one top-level `crossSessionInbound` value of an existing JSON
object file in place, or inserts it, and keeps every other byte. It does this
through a generalised form of the #505 awk tokenizer, now
`_sandy_json_set_top FILE KEY=LITERAL...`, where a literal is `true`, `false` or
a plain JSON string. `_sandy_json_force_top_true` stays as a thin wrapper, so the
#505 settings-seed caller and its tests are unchanged. A no-tool launch therefore
writes the resolved value into both seams, the sandbox `claude/settings.json`
(userSettings) and the workspace `.claude/settings.local.json`, the same as the node
and jq branches do. It prints the usual `crossSessionInbound=<v> written to … and …`
info line and no "NOT written" line, and the session marker records the value
instead of `null`. A file the tokenizer cannot edit with certainty is still left
byte-identical, with a "NOT written" warning that names the reason. New host section
**§272** proves this against the stubbed launcher in all three tool branches.

## 2. Findings

What I checked, and how:

1. **The bug reproduces as the issue says, in both seams.** I wrote a scratch
   harness that `eval`s `_path_farm` and `_fx_a6` from `test/run-tests.sh`, builds
   a PATH farm without `node` and `jq`, and runs a real stubbed launch
   (`_a6_launch nt PATH="$_A6_DIR/bin:$farm"`). The output was:
   ```
   [sandy] crossSessionInbound NOT written: /tmp/…/claude/settings.json.sandy-launch.<id> exists and cannot be merged (no node/jq on the host); …
   [sandy] crossSessionInbound NOT written: .claude/settings.local.json exists and cannot be merged (no node/jq on the host); …
   ```
   rc was 0 and the agent `docker run` was recorded. The sandbox `settings.json` had
   no `crossSessionInbound`, and `sandy-session.json` held
   `"cross_session_inbound": null`. The sandbox target fails on **every** no-tool
   launch, because the no-tool seed (sandy ~23455–23480) has always just written its
   defaults into the same staged file. The workspace target fails whenever the user
   has their own `.claude/settings.local.json`.
2. **The same fixture is green in the jq and node branches.** I used a farm without
   `node` (the jq branch) and the full PATH (the node branch), with
   `SANDY_CROSS_SESSION_INBOUND=hold`, a pre-existing workspace file
   `{"permissions":…,"crossSessionInbound":"refuse","x":1}`, a host
   `~/.claude/settings.json` of `{"theme":"dark"}` and a pre-existing sandbox
   `settings.json`. Both branches wrote `hold` to both files, kept `permissions`
   and `x` in the workspace file, kept `theme` and `enabledPlugins` in the sandbox
   file, and recorded `"cross_session_inbound": "hold"` in the marker. The three
   launches took about 3 s in all. **Note:** the node and jq seeds rebuild the
   sandbox file from the *host* settings plus the previous `enabledPlugins`, so an
   unrelated key from the previous sandbox file (`keepme`) is gone in those two
   branches by design. The no-tool seed never reads the host file and keeps the
   previous sandbox file whole. "Other keys survive" therefore means different keys
   per branch for the sandbox file (section 6).
3. **Route choice (the brief's Research).** I read
   `docs/security/CROSS_SESSION_INBOUND.md`. §6a/§8 say sandy writes the same
   resolved value into two seams, and only userSettings delivers `accept`. §9 Q0
   (2.1.283, re-measured on 2.1.296) says that **absence of the key now delivers**,
   so sandy's explicit write is load-bearing. I chose **route 2, generalising the
   #505 awk writer**, for three reasons:
   - Route 1 (the no-tool seed writes the key) reaches only the **sandbox** file.
     The seed never touches `$WORK_DIR/.claude/settings.local.json`, so the
     workspace seam would still fail on a user's own file. The acceptance criteria
     need every file the node and jq branches write.
   - Route 1 would have to know the resolved value at seed time. The value is
     resolved in the cross-session block (sandy ~23960–23995), after named-session
     and feature-manifest evaluation, about 400 lines after the seed. Moving either
     block is riskier than this step needs.
   - With route 2, `_sandy_csi_write` stays the **one** writer of this key in both
     seams and all three branches. This keeps the documented contract (C.2a: one
     helper, called once per target, merge-preserving). It also keeps the symlink
     walk, which sits above the branch selection, as the one guard for every branch.
4. **The tokenizer generalises cleanly on mawk.** I wrote a scratch prototype (a
   copy of `_sandy_json_force_top_true` with a `KEY=LITERAL` spec, a string-value
   span scan that honours `\"` escapes, and a per-key replacement length). On
   mawk 1.3.4 it inserted into `{"x":1}`. It replaced a top-level
   `"refuse"`→`"accept"` and left a nested same-name key alone. It replaced a value
   holding `\"` and `\\`. It left an identical value byte-identical with no
   `OVERRIDE`. It refused a numeric value (`key crossSessionInbound is not a
   string`, rc 2). The boolean form (`k=true j=true`) behaved exactly as today.
   Every output parsed with Python's `json`. The prototype was deleted. It is not
   the code to ship, but it shows the shape works.
5. **The existing helper keeps bytes exactly.** On a file with and without a
   trailing newline, `_sandy_json_force_top_true` printed byte-identical output
   when nothing changed (`cmp`), so the `cmp -s` idempotence tail of
   `_sandy_csi_write` keeps working for the no-tool branch.
6. **Where the helper must live.** §223's `_s223_seed` evaluates the settings-seed
   block together with `sed -n '/^# --- Host-to-container handoff (#400)/,/^# Merge
   JSON keys into a file/p'` (sandy lines 898–1096). That range is how
   `_sandy_json_force_top_true` reaches §223 today. The new `_sandy_json_set_top`
   and the wrapper **must stay inside that range** (put them where the current
   function is, before `# Merge JSON keys into a file`), or §223(15)–(18) die with
   "command not found". §223's stub bin has only `mv rm cp cat mktemp readlink awk
   sed tr cmp`, so the helper may use only awk and builtins.
7. **§114 extracts `_sandy_csi_write` alone** (`_S114_CSI_FN`, an awk range) and
   runs it in a fresh bash. §114(6) runs it under a farm without node and jq. Once
   the no-tool branch calls `_sandy_json_set_top`, (6b) and (6c) need that function
   defined in the same `bash -c`. **Do not append it to `_S114_CSI_FN`:**
   §114(4pre-b) asserts that string has exactly one column-0 `}`. Use a separate
   variable (section 6). §129 extracts `_sandy_path_symlink_component` and
   `_sandy_csi_write` into a file. Its no-tool-relevant cases (file link, dir link)
   are refused by the walk before any branch, and its `plain` case creates a fresh
   file (the printf path), so §129 needs no change. Still run it.
8. **Symlinks at launch level (measured on the current code).** With a link at the
   sandbox `claude/settings.json` and another at the workspace
   `.claude/settings.local.json`, both pointing to decoys outside, a no-tool launch:
   - printed `Removed a symlink at claude/settings.json (pointing to …)` (the seed's
     own guard, sandy ~23203, which runs in all three branches);
   - printed `crossSessionInbound NOT written: .claude/settings.local.json traverses
     a symlink (.claude/settings.local.json)`;
   - stopped at the dangerous-symlink gate (`stdin is not a terminal`), rc 1, no
     agent run;
   - left both decoys byte-identical and the workspace link still a link.

   The §272 symlink cases must therefore keep the sandbox-link case and the
   workspace-link case apart. Only the workspace-link case stops at the gate.
   With the sandbox link alone (`lnsb`), the launch ran (rc 0, agent run), the
   link was removed and the decoy was left intact. With `ws/.claude` itself a link
   to an empty directory outside (`lndir`), the launch also ran (rc 0). It printed
   `traverses a symlink (.claude)` and created nothing in the outside directory.
   I did not look into why that directory link does not stop at the symlink gate.
   It is outside this step, and §272(10) must not assert the rc.
9. **Message path.** The "NOT written" warning for the sandbox target names the
   absolute staged path (`…/claude/settings.json.sandy-launch.<id>`), because
   `_rel` strips only `$WORK_DIR`. That is cosmetic and is left alone (section 9).
10. **What else mentions the old behaviour:** SPEC C.2a "Write contract" item 3 and
    the "A skipped write … no node/jq and a foreign file" sentence; SPEC §4 item 3
    (line ~464, which names `_sandy_json_force_top_true`, still true through the
    wrapper); `docs/DESIGN-NOTES.md` ~516 ("a last-resort literal-match rewrite …
    isn't already sandy-shaped"); `docs/security/CROSS_SESSION_INBOUND.md` §10
    test-pointer list (line ~146). `doctor.sh`'s "neither node nor jq" warning
    names only the settings printf fallback and the manifest refusal, so it does
    not need to change. `docs/guide/` never mentions the no-tool cross-session
    branch, so there is no guide change. No generated file changes: the
    `_sandy_key_metadata` description of `SANDY_CROSS_SESSION_INBOUND` says nothing
    about tool branches, and the user-setup template and the doctor heredoc are
    untouched.
11. **Not checkable here:** BSD awk (macOS `/usr/bin/awk`, the one-true-awk). The
    existing #505 tokenizer already runs there (2.12.0 shipped after a Mac run), and
    the generalisation uses only the same constructs: `substr`, `index`, `split`,
    `length`, `RS="\001"`, a print to `"cat 1>&2"`. A Mac run of §272, §223 and
    §114 is the proof. CI is Linux with mawk or gawk.

Dead ends to avoid:
- Do not seed `crossSessionInbound` in the no-tool seed's printf literal "as well".
  The value is not resolved yet at that point (Finding 3). Two writers of the key
  is how the branches drift.
- Do not widen the old `case` literal-match. It cannot merge a user's own file.
- Do not make the helper accept an arbitrary JSON value or "repair" a non-string
  existing value. It must refuse rather than guess, the same rule as #505.
- Do not pipe the helper's stderr through `grep -v` to drop `OVERRIDE` lines. Under
  `pipefail` an empty result exits 1. Use `sed '/^OVERRIDE /d'`.

## 3. Files

| File | Change |
|---|---|
| `sandy` | (a) Replace `_sandy_json_force_top_true`'s body with a new `_sandy_json_set_top` (same place, inside lines 898–1096; Finding 6), and keep `_sandy_json_force_top_true FILE KEY...` as a wrapper that calls `_sandy_json_set_top FILE KEY=true...`. Update the comment above it. (b) In `_sandy_csi_write`'s last-resort branch, replace the literal `case` with a call to `_sandy_json_set_top` (section 4). Keep the column-0 `}` count of `_sandy_csi_write` at one. (c) Update the block comment if it mentions the literal-only rule. |
| `test/run-tests.sh` | New section **§272**, after §271 and before `# BEGIN SUMMARY`. **Edit §114(6)** (Deviation 1): load `_sandy_json_set_top` into the three no-tool `bash -c` runs, and rewrite (6c) to assert the merge. No other existing section is edited. |
| `SPECIFICATION.md` | C.2a "Write contract" item 3 rewritten (section 4's semantics); the "A skipped write … (invalid existing JSON, no node/jq and a foreign file, etc.)" sentence becomes "a file the no-tool editor refuses (not one object, a duplicated key, an existing value that is not a string, …)"; §4 item 3 (#505 paragraph): name `_sandy_json_set_top` as the tokenizer, with `_sandy_json_force_top_true` its boolean form. |
| `docs/DESIGN-NOTES.md` | The "Cross-session inbound" paragraph (~line 516): the third write path is now the top-level-value editor, not a literal-match rewrite; a file it refuses is left untouched with a warning. One sentence citing #528. |
| `docs/security/CROSS_SESSION_INBOUND.md` | §10 test list: add a `§272` bullet (the no-tool branch pins both seams at launch level, #528). In the §114 bullet's "(node/jq/no-tool)" wording nothing changes. |
| `docs/guide/` | No change (Finding 10). |
| Generated files | None regenerate. The verifier runs the three `--check`s anyway. |

## 4. Interfaces

### `_sandy_json_set_top`

```
_sandy_json_set_top FILE KEY=LITERAL [KEY=LITERAL ...] > NEWFILE
```

- `KEY` matches `^[A-Za-z_][A-Za-z0-9_]*$`.
- `LITERAL` is exactly `true`, `false`, or a JSON string `"…"` whose inside matches
  `[A-Za-z0-9_.:@/+-]*` (no quote, backslash, space or control character, so it
  needs no escaping and passes through `awk -v` unchanged).
- A bad spec gives rc 2 and stderr `bad key or value: <spec>`, checked before the
  file is read.
- stdout: the file with each KEY's top-level value set to LITERAL. Everything else
  is copied byte for byte.
  - An absent key is inserted right after the opening brace as `"KEY": LITERAL`.
    Several absent keys are joined with `, `, and a `,` follows when the object was
    not empty. This is today's insertion rule.
  - A present key whose value is byte-identical to LITERAL is left alone.
  - A present key whose value differs is replaced in place, and `OVERRIDE KEY` goes
    to stderr.
- Type rule. A key may change value but never type:
  - a boolean LITERAL replaces only an existing `true` or `false`; anything else
    fails with `key KEY is not true or false` (today's text; §223(18) greps it);
  - a string LITERAL replaces only an existing JSON string (any content, escapes
    included, scanned to the closing unescaped quote); anything else fails with
    `key KEY is not a string`.
- Refusals keep today's rules (rc 2, one reason line on stderr, nothing useful on
  stdout): `empty file`, `the file contains a control character`,
  `not a JSON object`, `unterminated string`, `unbalanced brackets`,
  `data after the object`, `key KEY appears more than once`,
  `a top-level key contains an escape`.
- rc: 0 on success, 2 on refusal.

`_sandy_json_force_top_true FILE KEY...` keeps its signature, output and stderr
exactly. It becomes `_sandy_json_set_top "$f" "${keys[@]/%/=true}"` (or an
equivalent loop).

### `_sandy_csi_write`, last-resort branch

Same signature and return contract (0 = written or already identical, 1 = not
written, with a warning). The branch becomes:

- `! -s "$_f"`: write `{"crossSessionInbound":"<v>"}\n` to `$_t` under `set -C`,
  as now (a write failure is a warning and rc 1).
- otherwise: `_err="$( ( set -C; _sandy_json_set_top "$_f" "crossSessionInbound=\"$_v\"" > "$_t" ) 2>&1 )"`.
  On non-zero: `rm -f "$_t"` and
  `warn "crossSessionInbound NOT written: $_rel cannot be edited without node or jq (<reason>); install node or jq, or fix the file"`,
  then `return 1`. `<reason>` is `$_err` with `OVERRIDE` lines removed
  (`sed '/^OVERRIDE /d'`). `OVERRIDE` lines are otherwise ignored here, because a
  changed value is routine for this key, and the node and jq branches do not warn
  either.
- then the existing common tail: `cmp -s` against the target, then `rm` or `mv -f`.

`_err` is added to the function's `local` line. The "Last resort" comment says what
the branch now does and cites #528.

### Messages

- Gone in the normal case: `crossSessionInbound NOT written: … exists and cannot be
  merged (no node/jq on the host); install node or jq, or set the key by hand`.
- New, only on refusal: `crossSessionInbound NOT written: <rel> cannot be edited
  without node or jq (<reason>); install node or jq, or fix the file`.
- The info lines, the symlink refusal text, exit codes and the marker field are
  unchanged.

## 5. Behaviour and edge cases

- **Idempotence.** The same value gives byte-identical output, the `cmp -s` tail
  removes the temp, and the target keeps its inode and mtime. In the sandbox seam,
  `_sandy_stage_commit` then drops the staged copy (cmp equality without node), so
  the container is handed nothing.
- **Top level only.** A nested `{"mine":{"crossSessionInbound":…}}` must not be
  touched (the tokenizer tracks depth, as today).
- **Strings with escapes as the old value.** `"a\"b\\"` is replaced whole. The
  span scan must skip `\x` pairs, or it ends at the escaped quote and corrupts the
  file. Test it.
- **Non-string old value** (`3`, `null`, `true`, `{}`): refused with a warning, file
  left alone. This differs from node and jq, which overwrite any type. It is
  deliberate (refuse rather than guess, as in #505), and the SPEC says so. Claude
  Code would reject such a value anyway.
- **Syntactic validity.** The tokenizer checks structure (one object, balanced
  brackets, terminated strings, nothing after the object), not full JSON grammar.
  A file that balances but is otherwise invalid gets the key inserted and stays
  invalid. The node branch would refuse it. This is the #505 helper's existing,
  documented limit. Claude Code reports such a file either way. Mention it in SPEC
  C.2a item 3.
- **Symlinks.** No change to the guards. The component walk (`_sandy_path_symlink_component`
  from the anchor, including the final component) runs before any branch, so a
  link at the workspace file or at `.claude` is refused and survives for the
  symlink approval. The temp is `rm -f`'d and then created under `set -C`, so a
  link planted at the predicted temp name is never followed. In the sandbox seam,
  the seed removes a link at `claude/settings.json` (and `.tmp`/`.base`) before
  staging, and the staged copy is a fresh file.
- **Daemon and ordering.** Nothing moves. The workspace write still runs before
  the protected-files `:ro` loop and the snapshot.
- **What a refusal leaves.** As before, if both writes fail the launch continues
  with the key unpinned (Q0: Claude Code's default then delivers). That path is
  now reached only by a file the editor refuses, not by every no-tool launch. It
  is not changed here (section 9).
- **Portability.** Host-side bash plus awk only. No `grep -P`, `sed -i`, etc. The
  awk program sits inside a multi-line single-quoted argument: **no apostrophe in
  any comment inside it** (lint `APOSQ`). Do not put `$(`/backticks in it. The
  `\001` RS trick is unchanged.

## 6. Tests

### §114 edit (Deviation 1)

- Add `_S114_JSON_FN="$(awk '/^_sandy_json_set_top\(\) \{/,/^}$/' "$_S114_SANDY")"`
  beside `_S114_CSI_FN`, with a `check "§114(6pre-b) extracted _sandy_json_set_top"`
  that it is non-empty and contains `awk`, so a rename fails loudly. Prepend
  `$_S114_JSON_FN` to the three no-tool `bash -c` scripts in (6). Do not touch
  `_S114_CSI_FN` (4pre-b).
- (6a) and (6b) keep their assertions (both still hold: an empty file gets the
  compact literal; `{"crossSessionInbound":"hold"}\n` becomes
  `{"crossSessionInbound":"refuse"}\n` exactly).
- (6c) is rewritten as: "no-tool branch: a foreign file is merged: `x` kept, key set
  to accept, no NOT-written warning" (python3 `json` parse of the file, and
  `! grep -q "NOT written" notool.out`).

### New section §272

The next free number: §270 (step 01) and §271 (step 02) are the last sections on
`build`, and D7 reserves §269.

```
section "§272: with neither node nor jq on PATH a launch still pins crossSessionInbound in both settings files, keeping every other key; a file it cannot edit with certainty is left byte-identical with a warning, and a planted symlink is still refused or removed (#528)"
```

Setup: `_fx_a6` at the top, `_a6_done` at the end. Farms come from `_path_farm`:
`$_A6_DIR/s272-nt` without `node jq`, and `$_A6_DIR/s272-jq` without `node`. Each
launch passes `PATH="$_A6_DIR/bin:<farm>"` among `_a6_launch`'s `VAR=value` args
(env applies the later `PATH`; verified in Finding 1), and the node case passes
nothing. Run launches with `_a6_bg`/`_a6_join`. Parse JSON with
`python3 -c 'import json…'`, never a regex anchored on neighbours (§88b). Fixture
files are written with `printf`. `$sb` is `$(_a6_sandbox CASE)`, created with
`mkdir -p "$sb/claude"` before the launch. A `skip` names the missing tool when
the host lacks `node` or `jq` for a branch.

Fixture F (each branch case gets its own copy):
- the workspace `.claude/settings.local.json` is pretty-printed
  `{"permissions":{"allow":["Bash(ls:*)"]},"crossSessionInbound":"refuse","x":1}`
  (replacement path);
- the host `$c/.claude/settings.json` is `{"theme":"dark"}`;
- the sandbox `claude/settings.json` is
  `{"enabledPlugins":{"p@m":true},"mine":{"crossSessionInbound":"refuse"},"keepme":1}`
  (no top-level key: insertion path; a nested same-name key).

All launches use `SANDY_CROSS_SESSION_INBOUND=hold` unless stated.

| Check | Case | Asserts |
|---|---|---|
| §272(0) | `nt`, `jqb`, `nodeb` | Probe ran: each farm lacks the tools it should and has `bash` (`[ ! -e farm/node ]` etc.); each case's rc is 0 and `_a6_agent_args` is non-empty. |
| §272(1) | `nt` (no node, no jq) | The sandbox `claude/settings.json` has top-level `crossSessionInbound == "hold"`, and the workspace file has `"hold"`. |
| §272(2) | `nt` | `out` has no `NOT written` line, and has `crossSessionInbound=hold written to claude/settings.json (sandbox) and .claude/settings.local.json`. |
| §272(3) | `nt` | Other keys survive. Workspace: `permissions.allow == ["Bash(ls:*)"]` and `x == 1`. Sandbox: `enabledPlugins == {"p@m": true}`, `keepme == 1`, `mine.crossSessionInbound == "refuse"` (nested key untouched), and the seed's managed keys `skipDangerousModePermissionPrompt == true` and `permissions.defaultMode == "bypassPermissions"`. |
| §272(4) | `nt` | `$sb/sandy-session.json` field `cross_session_inbound == "hold"` (python parse), not `null`. |
| §272(5) | `nt`, second launch with `SANDY_CROSS_SESSION_INBOUND=accept` | Both files now hold `accept` (replacement of a value sandy itself wrote), other keys still present, no `NOT written`. |
| §272(6) | `nt`, third launch, `accept` again | Idempotent: the workspace file's inode (`ls -i`) and bytes (`cmp` against a copy taken before) are unchanged, and the sandbox `settings.json` bytes are unchanged. |
| §272(7:jq), §272(7:node) | `jqb`, `nodeb` | Parity: the same assertions as (1)–(4), except that the sandbox's "other keys" are what that branch's seed keeps: `theme == "dark"` (host) and `enabledPlugins == {"p@m": true}`, plus the managed keys. A comment explains that `keepme` is not expected there (Finding 2). |
| §272(8) | `lnsb` (no tool): link `$sb/claude/settings.json → $_A6_DIR/lnsb-decoy.json` (holding `{"decoy":"S272"}`); no workspace link | The decoy is byte-identical. `out` has `Removed a symlink at claude/settings.json`. `$sb/claude/settings.json` is a regular file (`[ -f ] && [ ! -L ]`) with `crossSessionInbound == "hold"`. An agent run is recorded. No `NOT written`. |
| §272(9) | `lnws` (no tool): link workspace `.claude/settings.local.json → $_A6_DIR/lnws-decoy.json` (holding `{"decoy":"S272"}`) | The decoy is byte-identical. The workspace path is still a link. No regular file under the workspace contains `S272`. `out` has `crossSessionInbound NOT written: .claude/settings.local.json traverses a symlink`. rc is not asserted (the symlink gate stops it; Finding 8). |
| §272(10) | `lndir` (no tool): `ws/.claude` is a link to `$_A6_DIR/lndir-out/` (an empty dir) | Nothing is created in `lndir-out/` (`find lndir-out -mindepth 1` is empty), and `out` has `traverses a symlink (.claude)`. rc is not asserted (it is 0 today; Finding 8). |
| §272(11) | Unit, `_sandy_csi_write` + `_sandy_path_symlink_component` + `_sandy_json_set_top` extracted with `sed -n '/^NAME() {/,/^}$/p'` and run under `PATH=s272-nt` in `env -i … bash -c` with a recording `warn` | A pre-check asserts all three extracted and `bash -n` clean. Refusals, each on its own file, give rc 1, a warning containing `NOT written` and the reason, the file `cmp`-identical to its copy, and no `*.sandy-tmp.*` left. The files: `{"a": "x` (unterminated string); `[1,2]` (not an object); `{"crossSessionInbound": 3}` (not a string); `{"crossSessionInbound":"hold","crossSessionInbound":"refuse"}` (appears more than once). |
| §272(12) | Unit, `_sandy_json_set_top` alone (awk only) | Insert into `{}`, `{ }` and a pretty file. Replace an escaped old value `"a\"b\\"`. A nested same-name key is untouched. Every output parses with python `json` and has the expected top-level value, and the dict minus the key equals the input minus the key. Same value: byte-identical output and no `OVERRIDE` on stderr. Changed value: `OVERRIDE crossSessionInbound`. A bad spec (`k="a b"`, `k=x`, `k="a\"b"`) gives rc 2 with `bad key or value`. |
| §272(13) | Unit: the wrapper | `_sandy_json_force_top_true` on `{"k": false, "j": 1}` with keys `k z` gives `k` true, `z: true` inserted and `OVERRIDE k`. On `{"k": "no"}` it gives rc 2 and `is not true or false`. This sits beside §223(15)–(18), which keep covering the seed caller. |

End with `_a6_done`, `rm -rf` of the section's own scratch, and `unset` of its own
variables and functions (`_s272_*`). Unset inherited `SANDY_*` is handled by
`_a6_launch`. For the unit runs use `env -i PATH=… HOME=…`.

### Acceptance mapping

| Criterion | Proved by | Fake or real |
|---|---|---|
| With node and jq absent from `PATH`, a stubbed launch leaves the key at the configured value in every settings file the node and jq branches write it to, and prints no "NOT written" line | §272(0), (1), (2), (4), (5), (6); the files list is the same as (7:jq)/(7:node) | The real launcher and the real writers. Docker is the `_fx_a6` stub. The tool absence is real (a PATH farm), not mocked. |
| Other keys already in the file survive, in all three branches | §272(3), (5), (7:jq), (7:node), (12); §114(4b), (5a), (6c) | Real code, docker stubbed. |
| A planted symlink at the settings file is still refused or removed, never written through (§129, §169) | §272(8), (9), (10), (11) and the unchanged §129 | Real launcher and guards, docker stubbed. |
| (added) A file the no-tool editor cannot edit with certainty is left byte-identical, with a warning naming why | §272(11) | Real function |
| (added) The generalised tokenizer edits only the one top-level value, honours escapes, and keeps the boolean form exact | §272(12), (13); §223(15)–(18) | Real function |
| (added) The session marker records the pinned value on a no-tool host | §272(4) | Real launcher, docker stubbed |
| Unverified here: BSD awk on macOS; a real Claude Code honouring the pinned value | the operator's Mac run of §272/§223/§114 | n/a |

## 7. Verification

```sh
bash test/run-tests.sh --only host --sections '§272,§114,§129,§223,§168,§110,§89'
bash test/lint-bash32.sh
test/regen-config-docs.sh --check && test/regen-template.sh --check && test/regen-doctor.sh --check
bash test/run-tests.sh --host-only    # the gate, once, at the end
```

- §114 and §129 extract `_sandy_csi_write`. §223, §168 and §110 run or read the
  three seed branches and the #505 tokenizer. §89 is the portability lint.
- `grep -n "cannot be merged" sandy test/run-tests.sh` should find nothing.

Mutations, each on a scratch copy of `sandy` (point `SANDY_SCRIPT`/the section at
the copy, never edit the checkout):

1. Restore the old literal-match `case` in the no-tool branch. Expect §272(1), (2),
   (3), (4) and (5) red, and §114(6c) red.
2. In `_sandy_json_set_top`, skip insertion for an absent key. Expect §272(1) red
   (sandbox insertion) and §272(12) red.
3. Replace an old string value using the boolean length (fixed 5) instead of its
   span. Expect §272(12) red (output does not parse) and probably (5).
4. Make the string span scan ignore `\` escapes. Expect §272(12) red on the escaped
   old value.
5. Drop the "appears more than once" refusal. Expect §272(11) red.
6. Drop the type rule for string literals (replace any value). Expect §272(11) red
   on `3`.
7. In `_sandy_csi_write`, ignore the helper's rc (fall through to `mv`). Expect
   §272(11) red (a truncated or empty file replaces the original).
8. Remove the `_sandy_path_symlink_component` guard in `_sandy_csi_write`. Expect
   §272(9) red (the link is replaced by a regular file, and with the no-tool
   editor the decoy content lands in the workspace) and §272(10) red.
9. Remove the seed's link-removal loop. Expect §272(8) red on the warning.
10. Have the wrapper pass `=false`, or drop it. Expect §272(13) and §223(15) red.

## 8. Deviations

1. **§114(6) is edited**, though the brief does not name it. (6c) asserts the
   removed behaviour (a foreign file is left alone with "cannot be merged"), so the
   brief's first acceptance criterion cannot hold while it does. (6b)/(6c) also
   need the new helper defined in their `bash -c`. The edit is the smallest one:
   load one function and invert one assertion. Nothing is weakened or skipped.
2. **The no-tool branch now refuses an existing non-string `crossSessionInbound`**,
   which node and jq would overwrite. This is fail-loudly in line with the #505
   helper's "refuse rather than guess". SPEC C.2a states it.
3. **Function name.** The issue's "generalise `_sandy_json_force_top_true`" is done
   by a new `_sandy_json_set_top`, with the old name kept as a wrapper. This
   avoids churn in §223 and the SPEC, and a name that says "true" would be wrong
   for a string.

## 9. Out of scope

- A launch where **both** writes fail (both files refused, or both symlinked)
  still proceeds with the key unpinned, which Q0 says now delivers. This was the
  case before #528 in every branch. Making it fatal, or adding `--settings` as a
  third seam, is a separate decision for the operator; I suggest a follow-up issue.
- In the stub harness, a workspace `.claude` that is a directory link to a path
  outside the workspace did not stop a headless launch at the dangerous-symlink
  gate (Finding 8). I did not investigate it. It may be judged safe on purpose (the
  container sees only a dangling link). The operator may want it looked at.
- The "NOT written" message naming the absolute staged path for the sandbox target
  (Finding 9).
- Full JSON-grammar validation in the no-tool editor (section 5).
- Any change to the node or jq branches, the seed, `doctor.sh` or the docs guide.
- Step 02's work (umask modes), and step 04 onward.

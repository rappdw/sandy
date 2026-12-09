# Step 05: Announce the `all` agent alias as deprecated (#635)

Part of #635 and #610. **#635 stays open** until the 3.0.0 removal (PLAN.md, "Which
step closes which issue"). The commit and the PR body say `Part of #635` and
`Part of #610`, and **nothing else that GitHub reads as a closing keyword**: no
`Fixes`, `Closes`, `Resolves`, and not "close #635" or "fix #635" in prose either,
since GitHub matches those forms anywhere in a commit message once `build` reaches
`main` (D2 keeps each step's commit there). Suggested subject:

    step 05: Announce the `all` agent alias as deprecated (#635)

with a body that ends `Part of #635 (stays open until the 3.0.0 removal).` and
`Part of #610.`

**Can be done as briefed.** No operator decision changes: no row of the PLAN.md
Decisions table, no security invariant or compatibility rule in `CLAUDE.md`, no
record under `decisions/`, no new dependency, no dropped criterion. No existing test
section is edited. `SANDY_VERSION` is not touched (D5).

The brief's stop condition does not fire, though §138 does compare the row with the
version. §138(5) reports a *since* cell that names a later `MAJOR.MINOR` than the
tree's `SANDY_VERSION`. The tree is `2.13.0-dev`, which §138 reads as `2.13`, so a
`2.13.0 (removal: 3.0.0)` row passes. I measured this (section 2). The operator's
2.13.0-dev bump (D8) was the precondition, and it is in place at `1888f08`.

Things the operator should know (none needs an answer before implementation):

1. **§138(2) cannot see this warning by itself.** It takes the first `SANDY_*` token
   of each deprecation `warn` line and greps the README table for it. The table
   already has `SANDY_AGENT` (in the gemini row's `SANDY_AGENT=gemini`), so (2)
   would pass even without the new row. The new section §276 checks the row
   directly. Tightening §138 itself is not this step's job (the brief does not name
   it, and the conventions forbid editing an existing test without that). It may be
   worth an issue.
2. **Consumers.** #635 asks whether sandy-ui offers `all` in an agent picker. A code
   search of rappdw/sandy-ui (`gh search code`) found that its `SANDY_AGENT` field is
   a checkbox group built from `--print-schema`'s `agents[]`, which never contained
   `all`. Nothing offers the alias, so no consumer issue is needed. In any case, a
   step publishes nothing outward (D6).
3. **The schema text changes, and no field does.** `SANDY_AGENT`'s `description` in
   `--print-schema` gains the deprecation. Its `stability` stays `stable`, because
   the key is not deprecated, only one of its values (the precedent is
   `SANDY_CHANNELS`'s `plugin:` form). `schema_version` stays `4`.

## 1. Outcome

Any launch that resolves `SANDY_AGENT` to the alias `all` prints one `warn` line.
That covers the environment, a host or approved workspace config, and
`--agent all`. The line says the alias is deprecated and goes away in sandy 3.0.0,
and names explicit lists as the replacement (`SANDY_AGENT=claude,codex`, and
`SANDY_AGENT=claude,gemini,codex,opencode` for today's four panes). The launch then
goes on exactly as before: `SANDY_AGENT=claude,gemini,codex,opencode` reaches the
container, the image is `sandy-full`, and the pane order is unchanged. An explicit
list never warns. So does a resolved value that is not `all`, for example after
`--agent` overrides a configured `all`. The `--start` approval pass and the
introspection flags print nothing new.

README's `## Deprecated` table gains a row with the *since* cell
`2.13.0 (removal: 3.0.0)`. The following are updated to match: `--help`,
`SANDY_AGENT`'s schema description (and the generated SPECIFICATION table),
SPECIFICATION.md's agent table and `--agent` row, `docs/guide/configuration.md`,
`docs/guide/agents.md`, and SPEC_INTROSPECTION's schema-versioning log.

## 2. Findings

All read or run on this branch (`step-05-deprecate-all-alias`, head `1888f08`).
Line numbers drift, so search by the quoted text.

**How the alias works now.** `_sandy_expand_agent_alias` (~sandy:336) prints
`claude,gemini,codex,opencode` for exactly `all` and leaves any other value
unchanged. It has two callers: the ordered `SANDY_AGENT` gate in
`_sandy_passive_value_privileged` (~sandy:306–307, run by the config loader) and the
resolver (`# --- Resolve agent ---`, ~sandy:20100). In the resolver,
`[ -n "$SANDY_AGENT_OVERRIDE" ] && SANDY_AGENT="$SANDY_AGENT_OVERRIDE"` (the
`--agent` value) runs first, then the default `claude`, then
`SANDY_AGENT="$(_sandy_expand_agent_alias "$SANDY_AGENT")"`. A value such as
`all,codex` or `all,` is not expanded and fails validation as `Invalid agent 'all'`.
That stays unchanged.

**How the Gemini announcement (2.10.0) was built.** It has five parts:

- One `warn` line, ~sandy:26131, inside `if _sandy_agent_has gemini; then`. This is
  the credential-loading block, after `load_mirror`/codex/grok refusals are defined
  and after the `SANDY_APPROVE_ONLY` pass exits (~sandy:20672). It is never reached
  by `--print-schema`, `--print-state`, `--validate-config` (fast paths near the top)
  or by the `--start` client, which forks the supervisor at ~sandy:17960 and does not
  run the launch body.
- A README row whose *since* cell is `2.10.0 (removal: 3.0.0)`.
- The `gemini` object in `agents[]` reports `stability: "deprecated"`.
- A SPEC_INTROSPECTION schema-versioning entry.
- Test §253, which makes real launches through the A6 stubs, counts the warning
  (exactly 1), runs a control agent (0), and runs the three introspection commands
  (none).

**What §138 checks** (test/run-tests.sh, `section "§138: …"`):

- (2): each line of `sandy` matching `^[[:space:]]*(warn "|echo "\[sandy\] WARN)`
  that contains `deprecat` (any case). Its first `SANDY_[A-Z_]+` token must occur in
  the README table. **The new line must therefore be a one-line `warn "…"` that
  contains "deprecated", whose first `SANDY_` token is `SANDY_AGENT`.**
- (3): at least 2 such lines.
- (4): rows starting `` | `SANDY_ `` name a key that still occurs in `sandy`.
- (5): every row's *since* cell is `X.0.0`, `X.Y.Z (exception)` or
  `X.Y.Z (removal: N.0.0)` with N > X, and no later than
  `_S138_CUR = sed -n 's/^SANDY_VERSION="\([0-9]*\.[0-9]*\)\..*/\1/p'`. Cells are
  split on unescaped `|`, so a literal pipe in a cell must be written `\|`.
- (5b) to (5d): the judge on fixtures, plus the gemini row.

**Measured: §138's judge accepts the row at 2.13 and refuses it at 2.12.** I
extracted `_s138_bad_since` from run-tests.sh, ran it on the real table plus
`` | `SANDY_AGENT=all` and `--agent all` (…) | 2.13.0 (removal: 3.0.0) | … | ``,
and read `_S138_CUR` from `sandy`:
`_S138_CUR=2.13`, output `rows=22` (nothing offending). With `2.12` the output was
`future: 2.13.0 (removal: 3.0.0)`. So the row needs the 2.13.0-dev bump, and it is
present.

**Measured: an `all` launch already runs through the A6 stubs.** In a scratch
harness I `eval`ed `_fx_a6` out of run-tests.sh. Extract from `/^_fx_a6() {/` to the
line before `# _s236_mounts`. A plain `/^}$/` range stops early at the inner
functions. All launches used `ANTHROPIC_API_KEY`, `GEMINI_API_KEY`, `OPENAI_API_KEY`
(`sk-fixture-a6`) and `SANDY_CODEX_AUTH=api_key`. Results:

| case | rc | agent argv |
|---|---|---|
| `SANDY_AGENT=all -p fixture` | 0 | `-e`, `SANDY_AGENT=claude,gemini,codex,opencode`, image `sandy-full` |
| `-- --agent all -p fixture` | 0 | the same |
| `SANDY_AGENT=claude,gemini,codex,opencode` | 0 | the same |
| host config `$SANDY_HOME/config` holding `SANDY_AGENT=all` (`CASE/sh/config`) | 0 | the four agents |
| env `SANDY_AGENT=all` with `-- --agent claude -p x` | 0 | `SANDY_AGENT=claude` |
| workspace `.sandy/config` `SANDY_AGENT=all`, no host value, non-TTY | 0 | `SANDY_AGENT=claude`: the gated value is dropped, failing closed |
| host `all` with workspace `SANDY_AGENT=codex,claude` (narrowing, free) | 0 | `SANDY_AGENT=codex,claude` |
| `SANDY_APPROVE_ONLY=1 SANDY_APPROVE_ONLY_RESULT=… --` | 0 | no run; no gemini warning printed |
| `SANDY_DAEMON_SUPERVISOR=1 A6_TERM_ON_DETACH=1 -- --start --workspace …` | 143 (the stub's TERM on detach, as in §274(11b)) | the four agents; gemini warning printed once |

The scratch files are in `/tmp/claude-1001/s/906861439941/scratchpad/step05/`
(`probe.sh`, `probe2.sh`).

**`warn` writes to stdout**, not stderr (`warn() { printf '%b[sandy]%b %s\n' … }`,
~sandy:621). So under `-p` the line precedes the agent's output on stdout. The
gemini warning does the same; this step keeps that precedent and does not change
`warn`.

**An existing check evaluates the resolver region.** run-tests.sh ~1913 (`'all'
alias expands to four agents`) `eval`s `sed -n "/^# --- Resolve agent ---$/,/^#
Parse comma-separated agent list/p"` under `env -i`, with only
`_sandy_expand_agent_alias` defined. Anything added inside that region must be a
plain assignment. A `warn` or `_sandy_agent_has` call there would be `command not
found` and break that check.

**Dead ends to avoid:**

- **Warning inside `_sandy_expand_agent_alias`.** It is called by the config loader's
  ordered gate, so it runs in the `SANDY_APPROVE_ONLY` pass (the `--start` client's
  terminal) and in `_sandy_privileged_baseline`/`--validate-config` paths, and twice
  per launch. That would print in introspection and twice under `--start`.
- **Warning at the resolver (~20105).** The approval pass runs the resolver before it
  exits at ~20672. A `--start` from a terminal would print the line twice: once on
  the client's tty from the pass, once in the supervisor's log.
- **Detecting `all` after expansion** (comparing against
  `claude,gemini,codex,opencode`). That would warn on the explicit list, which is the
  replacement itself.
- **Detecting before the `--agent` override is applied.** That would warn when
  `--agent claude` overrides a configured `all`, even though `all` was not used.

**Introspection.** `all` appears in `--print-schema` only inside `SANDY_AGENT`'s
`description` (`_sandy_key_metadata` row, ~sandy:6004) and in no enum, `agents[]`
entry or `cli_flags` entry. `--agent`'s `cli_flags` description is "Agent(s) for this
run (overrides SANDY_AGENT)." and does not mention `all`. `regen-config-docs.sh`
regenerates the SPECIFICATION.md key table (row ~218) from `--print-schema` and the
key-tier lists in CLAUDE.md. Tiers do not change, so CLAUDE.md is unchanged.

**Help text.** The `-h/--help` heredoc (~sandy:13300) mentions the alias once, in the
`SANDY_AGENT` env entry (`(e.g. "claude,gemini,codex"). Alias: "all" = all four.`).
The `--agent <list>` entry does not mention it.

**Docs that name the alias:** README.md:187 (config table: "or `all`");
SPECIFICATION.md:19 (`all` row of the agent table), :76 (`--agent` row), :1285
(multi-agent mode, "or the alias `all`"); docs/guide/configuration.md:27;
docs/guide/agents.md:175 (and :46, inside the gemini note, which stays correct);
docs/DESIGN-NOTES.md:108, :146, :1121 (history, left alone).

**Next free test section:** §276. §270–§275 are used on this branch, and
`grep -c '§276' test/run-tests.sh` is 0.

## 3. Files

| File | Change |
|---|---|
| `sandy` | (a) In the resolver, after the `--agent` override line and the default and before the expansion, record whether the resolved value is exactly `all`. (b) One `warn` line just before `if _sandy_agent_has gemini; then` in the credential-loading block. (c) `--help`: the `SANDY_AGENT` env entry and the `--agent` flag entry. (d) The `SANDY_AGENT` row of `_sandy_key_metadata`: the description text only. |
| `README.md` | A new row at the end of the `## Deprecated` table. The config-table line ~187 marks `all` deprecated. |
| `SPECIFICATION.md` | Agent table `all` row (~19); `--agent` row (~76); multi-agent paragraph (~1285); the `SANDY_AGENT` key-table row (~218), **regenerated** by `test/regen-config-docs.sh`, never hand-edited. |
| `SPEC_INTROSPECTION.md` | One new entry at the top of `## Schema versioning`, above `2.12.1 (#614)`. |
| `docs/guide/configuration.md` | The `SANDY_AGENT` row's "Alias:" sentence. |
| `docs/guide/agents.md` | The multi-agent code block's `SANDY_AGENT=all` line, plus one sentence after the block. |
| `test/run-tests.sh` | New section §276, after §275 and before `# BEGIN SUMMARY`. |

No other generated file changes: `templates/user-setup.sh.tmpl` and `doctor.sh` are
untouched, so `regen-template.sh` and `regen-doctor.sh` need not run. Running their
`--check` modes is harmless and confirms it. `CLAUDE.md` is untouched;
`regen-config-docs.sh` leaves its tier lists byte-identical because tiers do not
change.

## 4. Interfaces

**Internal flag (not exported, not a config key):**

```bash
# in "# --- Resolve agent ---", after the override and the default:
_SANDY_AGENT_ALL_ALIAS=0
if [ "$SANDY_AGENT" = all ]; then _SANDY_AGENT_ALL_ALIAS=1; fi
SANDY_AGENT="$(_sandy_expand_agent_alias "$SANDY_AGENT")"
```

Use an `if` statement, not `[ … ] && …`, so nothing returns non-zero under
`set -e`. Use plain assignments only (see the eval'd range in section 2). The name
starts `_SANDY_`, so the unknown-key machinery (§274) never sees it. It is not a
config key and needs no tier or metadata row.

**The warning** (one source line, at the indentation of the surrounding code,
immediately before `if _sandy_agent_has gemini; then`):

```bash
if [ "${_SANDY_AGENT_ALL_ALIAS:-0}" = 1 ]; then
    # Announced in README ## Deprecated (2.13.0, removal 3.0.0; #635). Once per
    # launch, here rather than at the resolver: the --start approval pre-pass
    # runs the resolver and exits before this block, and introspection never
    # reaches it.
    warn "SANDY_AGENT=all (or --agent all) is deprecated and will be removed in sandy 3.0.0: name the agents instead, e.g. SANDY_AGENT=claude,codex. For the same four panes as today use SANDY_AGENT=claude,gemini,codex,opencode (see README ## Deprecated)."
fi
```

The text is a contract with the tests and with §138:

- One line, starting `warn "`.
- Contains `deprecated`.
- Its first `SANDY_` token is `SANDY_AGENT`.
- No `$` and no apostrophe. An apostrophe here is harmless to bash, but keep the
  comment free of apostrophes too (APOSQ does not apply outside multi-line quoted
  arguments, but there is no reason to risk it).

The test's needle is the prefix
`SANDY_AGENT=all (or --agent all) is deprecated and will be removed in sandy 3.0.0`.

**README row**, appended after the `GEMINI_MODEL` row (the table's last row):

```
| `SANDY_AGENT=all` and `--agent all`: the `all` agent alias, from any source (environment, host or workspace config, the flag). Warns at every launch that uses it | 2.13.0 (removal: 3.0.0) | name the agents: an explicit list such as `SANDY_AGENT=claude,codex`, or `SANDY_AGENT=claude,gemini,codex,opencode` for the four panes `all` opens today. Agents added after 2.12 (Antigravity first) never join `all`, so its meaning would otherwise change with every lineup change. In 3.0.0 `all` becomes a hard error naming this replacement, in the same release that removes the `gemini` agent it includes |
```

There is no unescaped `|` inside any cell. The second cell is exactly
`2.13.0 (removal: 3.0.0)`. The row starts with `` | `SANDY_ ``, so §138(1) and (4)
also see it.

**`_sandy_key_metadata` `SANDY_AGENT` description.** Replace the sentence
`'all' = 'claude,gemini,codex,opencode'.` with:

```
'all' = 'claude,gemini,codex,opencode', DEPRECATED in 2.13.0, removal in 3.0.0 (README ## Deprecated): a launch that uses it warns; name the agents instead. Agents added later never join it.
```

Leave the rest of the description and every other field unchanged: type
`agent_combo`, default `claude`, since `0.9.0`, stability `stable`. The text contains
no `|`, which is the metadata separator. Then run `test/regen-config-docs.sh`.

**`--help`.** In the `SANDY_AGENT` env entry, replace
`(e.g. "claude,gemini,codex"). Alias: "all" = all four.` with lines that keep the
existing wrapping (21-column indent, about 78 columns):

```
                     (e.g. "claude,gemini,codex"). "all" (= claude,gemini,
                     codex,opencode) is deprecated, removal in 3.0.0:
                     name the agents instead.
```

In the `--agent <list>` entry, add one line after `e.g. --agent claude,gemini or
--agent=claude,opencode`:

```
                     (--agent all is deprecated, removal in 3.0.0)
```

**`cli_flags`**: unchanged. The `--agent` description never named `all`, and a
description change there would add schema churn for no consumer.

**SPECIFICATION.md** (hand-edited prose, not generated):

- Row ~19 `all`: "Alias for `claude,gemini,codex,opencode`, all four agents in a
  4-pane tmux session. **Deprecated in 2.13.0, removal in 3.0.0** (README
  `## Deprecated`, #635): a launch whose resolved `SANDY_AGENT` is `all` (env, host
  or approved workspace config, or `--agent all`) prints one `warn` line, once per
  launch, from the credential-loading block, just before the gemini warning. It is
  never printed by the `--start` approval pre-pass or in `--print-schema` /
  `--print-state` / `--validate-config` output. An explicit list, including
  `claude,gemini,codex,opencode`, never warns. Agents added after 2.12 never join
  `all`. In 3.0.0 it becomes a hard error naming the replacement."
- Row ~76 `--agent`: after "or `all`", add "(deprecated in 2.13.0, removal in 3.0.0;
  warns)".
- ~1285: "or the alias `all`" becomes "or the deprecated alias `all`".

**SPEC_INTROSPECTION.md**, new first bullet under `## Schema versioning`:

```
- **`2.13.0` (#635):** `SANDY_AGENT`'s `description` in `--print-schema` says the `all` alias is deprecated (removal in 3.0.0). No field is added, removed or reshaped, and `SANDY_AGENT`'s `stability` stays `stable` (the key is not deprecated, one of its values is), so `schema_version` stays `4`. The alias was never an `agents[]` entry or an enum value.
```

**docs/guide/configuration.md** row `SANDY_AGENT`. Replace
`Alias: \`all\` = \`claude,gemini,codex,opencode\`.` with
`` Alias: `all` = `claude,gemini,codex,opencode`, **deprecated** in 2.13.0, removal in 3.0.0: every launch that uses it warns; name the agents instead (see [Deprecated](../../README.md#deprecated)). ``.
The row keeps its key in the first cell, so §119's check is unaffected.

**docs/guide/agents.md** ~175:

```
SANDY_AGENT=all                        # deprecated (2.13.0, removal 3.0.0): alias for claude,gemini,codex,opencode
```

After the code block, before "Panes appear in the order listed.", add one sentence:
"`all` is deprecated: it warns at every launch and is removed in sandy 3.0.0. Name
the agents instead; agents added later never join it. See
[Deprecated](../../README.md#deprecated)."

**Exit codes:** none change. The warning never alters an exit code.

## 5. Behaviour and edge cases

- **What "uses `all`" means: the resolved value, after `--agent`.** This covers:
  - `--agent all`, which warns whatever the config says;
  - env, host config or an *approved* workspace config `SANDY_AGENT=all`, which warns
    unless `--agent` overrides it;
  - an *unapproved* workspace `SANDY_AGENT=all` on a non-TTY launch. The value is
    dropped (fail closed) and the launch runs `claude`, so there is no `all`
    warning. Measured in section 2.

  A workspace that narrows a host `all` to `codex,claude` does not warn: it did not
  launch `all`.
- **Exactly `all`.** `all,codex`, `all,`, ` all` and `ALL` are already invalid
  agents and keep their current error. The flag compares to the literal `all`, as the
  helper does.
- **Once per launch.** The block runs once per launch body. Under `--start` it runs in
  the supervisor only, never in the approval pre-pass and never in the client, so the
  user sees it once, from the supervisor's streamed log. Under `--provision` it is the
  same (it runs the `--start` path). Under `-p` it goes to stdout before the agent's
  output, like the gemini warning.
- **Not every invocation is a launch.** `--help`, `--build-only`/`--rebuild
  --build-only` (they exit before the credential block), `--login` (it passes an
  explicit `--agent`) and the maintenance commands do not warn. This matches the
  gemini precedent. §222(13), which runs `SANDY_AGENT=all … --help`, keeps passing.
- **Both warnings.** `all` includes gemini, so an `all` launch prints the `all`
  warning and then the gemini warning, one each. The gemini warning's text ("…
  through SANDY_AGENT, --agent or 'all' …") is unchanged, and §253's needle is a
  prefix that the change does not touch.
- **The ordered gate is unchanged.** `_sandy_expand_agent_alias` still expands `all`
  on both sides of the gate. The step changes no tier, no approval hash and no
  `_sandy_passive_value_privileged` arm. No value loosens anything new, so the
  "a repo may tighten, never loosen" gate needs nothing.
- **The pane order is unchanged.** The expansion string is untouched, so
  `SANDY_AGENT=claude,gemini,codex,opencode` reaches the container, the session
  marker's `agents` and `--print-state`. That is the pane-identity spawn order
  (§171).
- **No suppression key**, as for gemini (decisions/2026-11-20, decision 5).
- **Portability.** The change is pure bash: a string comparison and `warn`. Nothing
  in it touches GNU or BSD userland. The new test uses `grep -cF`, `awk` and
  `tr -d ' '` (BSD `grep -c` output is not padded, but `tr` makes it safe), and no
  GNUBIN tools.

## 6. Tests

New section **§276** (the next free number on this branch, D7). Place it after §275's
last line (`echo ""`) and before `# BEGIN SUMMARY`. Call `_fx_a6` at the top and end
with `_a6_done`. `_a6_launch` already strips inherited `SANDY_*` and credential
variables, so the section needs no unsets of its own beyond its `_S276_*` and
`_s276_*` names, unset at the end. Run independent launches with `_a6_bg` and join
each one before its check, as §253 does. Every launch passes the credential set
`ANTHROPIC_API_KEY=sk-fixture-a6 GEMINI_API_KEY=sk-fixture-a6
OPENAI_API_KEY=sk-fixture-a6 SANDY_CODEX_AUTH=api_key`, so no agent's
no-credential refusal (step 04) fires.

```
section "§276: the all agent alias is deprecated (2.13.0, removal 3.0.0): a launch that resolves SANDY_AGENT to all (env, host config or --agent all) warns once, naming explicit lists as the replacement, and still runs claude,gemini,codex,opencode in that order; an explicit list, or --agent over a configured all, does not warn; the --start approval pass and introspection print nothing; README's Deprecated table carries the row (#635)"
```

Fakes: only the existing A6 stubs (`docker`, `curl`, `gh`, `sudo`, `security`,
`uname` in `$_A6_DIR/bin`, built by `_fx_a6`). Every check below runs the **real
`sandy` launch path** through those stubs and asserts on its output and on the
stub-recorded agent argv. No new fake is needed.

Helpers: `_S276_DEP` is the needle from section 4, and
`_s276_n TEXT CASE` is `grep -cF -- "$1" "$_A6_DIR/$2/out" | tr -d ' ' || true`, as
in §253.

| # | Criterion (brief, or added) | Check | Proof against |
|---|---|---|---|
| 1 | `SANDY_AGENT=all` warns once and the launch proceeds with the same four agents in the same order | Case `s276-env`: `SANDY_AGENT=all` + creds, default `-p fixture`. Assert: rc 0; `_s276_n "$_S276_DEP"` = 1; `_a6_pair "$(_a6_agent_args s276-env)" -e SANDY_AGENT=claude,gemini,codex,opencode`; the args file contains a line exactly `sandy-full` (`grep -qx sandy-full`). | real launch, stubbed docker |
| 2 | `--agent all` warns once, same agents and order | Case `s276-flag`: creds only, `-- --agent all -p fixture`. Same four assertions. | real launch |
| 3 | The warning names explicit lists as the replacement and the removal release, and its first `SANDY_` token is `SANDY_AGENT` (§138's convention) | On `s276-env/out`: the line holding the needle also contains `SANDY_AGENT=claude,codex`, `SANDY_AGENT=claude,gemini,codex,opencode` and `3.0.0`, and `awk 'match($0,/SANDY_[A-Z_]+/){print substr($0,RSTART,RLENGTH);exit}'` on that line prints `SANDY_AGENT`. | real output |
| 4 | An explicit list gives no warning (control, and the replacement itself) | Case `s276-list`: `SANDY_AGENT=claude,gemini,codex,opencode` + creds. Assert: rc 0, count 0, and the same `-e SANDY_AGENT=claude,gemini,codex,opencode` pair (the argv is the same as cases 1 and 2, which proves the two differ only by the warning). | real launch |
| 5 | (added) `all` from a host config warns too | Case `s276-host`: write `SANDY_AGENT=all` to `$_A6_DIR/s276-host/sh/config` (that case's `$SANDY_HOME/config`) before launching with creds and no `SANDY_AGENT`. Assert: rc 0, count 1, the four-agent pair. | real launch |
| 6 | (added) `--agent` over a configured `all` does not warn, because `all` was not used | Case `s276-ovr`: `SANDY_AGENT=all` + creds, `-- --agent claude -p fixture`. Assert: rc 0, count 0, pair `-e SANDY_AGENT=claude`. | real launch |
| 7 | (added) The `--start` approval pre-pass prints nothing; the supervisor prints once | (7a) Case `s276-start`: `SANDY_AGENT=all` + creds `SANDY_APPROVE_ONLY=1 SANDY_APPROVE_ONLY_RESULT="$_A6_DIR/s276-start/result" --`. Assert: rc 0 (numeric), count 0. (7b) Same case: `SANDY_AGENT=all` + creds `SANDY_DAEMON_SUPERVISOR=1 A6_TERM_ON_DETACH=1 -- --start --workspace "$_A6_DIR/s276-start/ws"`. Assert: `out` non-empty and count exactly 1. Do not assert the rc: the stub's TERM gives 143, as in §274(11b). Run 7a and 7b sequentially in the foreground (same CASE). | real launch paths |
| 8 | The warning never appears in `--print-schema`, `--print-state` or `--validate-config` output | Case `s276-intro`, with `SANDY_AGENT=all` in the env and `$_A6_DIR/s276-intro/ws/.sandy/config` holding `SANDY_AGENT=all`. Run `--print-schema`, `--print-state`, and `--validate-config <that config>` (foreground, as §253(8) does). For each: rc 0, output non-empty, and the needle absent. Collect problems into `_S276_IERR` and check it is empty. | real introspection |
| 9 | (added) The schema still lists `SANDY_AGENT` as a stable key and announces the deprecation in its description; the `all` alias is in no `agents[]` entry | In the same case, `--print-schema` parsed with `python3 - "$out" <<'PY'` (quoted heredoc, not `-c`, per PYBACK). Find the `SANDY_AGENT` key object by `name` across `config.privileged_keys`, `config.passive_keys` and `config.env_only_keys` (it is in `passive_keys`; do not anchor on neighbours, §88b). Assert its `stability == "stable"`, its `description` contains `DEPRECATED in 2.13.0`, and no `agents[].name == "all"`. | real schema |
| 10 | The README row exists in the form §138 accepts | Slice the `## Deprecated` table as §138 does (awk between headings). Take the rows whose first cell contains `` `SANDY_AGENT=all` ``: there is exactly one. Splitting it on `|` after setting `\|` aside (as §138's judge does), its first cell also contains `` `--agent all` `` and its second cell, trimmed, is exactly `2.13.0 (removal: 3.0.0)`. | real README |
| 11 | §138 passes | §138 runs unmodified in the same `--sections` selection (section 7). Its (5) now judges one row more. | real tree |

Mutations, each on a scratch copy of the tree (never this checkout). The checks
listed must fail:

| Mutation (in the copy's `sandy`, or README for M8) | Must fail |
|---|---|
| M1 delete the new `warn` line | §276(1), (2), (3), (5), (7b) |
| M2 emit the warning a second time (duplicate the line) | §276(1), (2), (5), (7b) |
| M3 move the `if/warn` to just after the expansion in the resolver | §276(7a) (the approval pass now prints it). Restore the eval'd-range check at ~1913 too: it must also fail, which confirms finding 2's warning |
| M4 set the flag before the `--agent` override line | §276(6) |
| M5 decide on the expanded set (`[ "$SANDY_AGENT" = claude,gemini,codex,opencode ]` after the expansion) instead of the flag | §276(4) |
| M6 change `_sandy_expand_agent_alias`'s output order (e.g. `claude,codex,gemini,opencode`) | §276(1), (2), (5) |
| M7 change the warning's first token (`The all alias is deprecated …`, with `SANDY_AGENT=claude,codex` later) | §276(3) |
| M8 README: change the row's since cell to `2.13.0`, or delete the row | §276(10). With `2.13.0` alone, §138(5) fails too. |

Confirm that each probe actually ran: a mutant that kills the launch early would make
"count 0" checks pass vacuously. Checks (4), (6) and (7a) also assert rc 0 and, for
(4) and (6), the argv pair, so a dead launch fails them.

## 7. Verification

```sh
# focused: the new section, the Deprecated-list rule, the Gemini precedent, the
# config-docs sync, the portability lint
bash test/run-tests.sh --only host --sections '§276,§138,§253,46,§119,§89'
# generated files are in sync (each exits 0 with --check)
test/regen-config-docs.sh --check
test/regen-template.sh --check
test/regen-doctor.sh --check
bash test/lint-bash32.sh
# the gate, once, at the end
bash test/run-tests.sh --host-only
```

Labels checked with `--list-sections`: `46` (no §; the config-docs drift check) and
`§119` (the `docs/guide/configuration.md` row check). §222 (it runs `SANDY_AGENT=all --help`) and the unnumbered `'all' alias
expands…` check near line 1913 are in the full gate.

Also:

- `grep -n '_SANDY_AGENT_ALL_ALIAS' sandy` shows the assignment pair inside
  `# --- Resolve agent ---` (after the override and the default, before the expansion)
  and one read just before `if _sandy_agent_has gemini; then`.
- `sandy --help | grep -n 'all'` shows the two new help lines.
- `bash sandy --print-schema | python3 -c 'import json,sys;…'`: `SANDY_AGENT`
  description has the new sentence, `stability` is `stable`, and `schema_version` is
  4.
- `git diff --stat` touches only the files in section 3, plus `COUNT.jsonl` (the
  orchestrator's).
- The commit message and PR body contain `Part of #635` and `Part of #610`, and no
  closing keyword before `#635` (`grep -Ei '(close[sd]?|fix(e[sd])?|resolve[sd]?) +#635'`
  finds nothing).
- Run M1–M8 on a scratch copy (copy the tree to the scratch directory, edit there,
  `bash test/run-tests.sh --only host --sections '§276,§138'` in the copy). Compare
  §276's `TIMING` line in `.test_output/latest/host.log` with §253's. It should be
  similar: about nine launches, most in the background.

**Unverified here, for the operator's Mac run:**

- §276 on macOS (BSD grep/awk; the A6 harness already runs there for §253).
- A real interactive `sandy --agent all` on a Docker host: the line appears once
  above the 4-pane session.
- A real `sandy --start --agent all` from a terminal: the line appears once (from the
  supervisor's log), not from the approval pass.

## 8. Deviations

1. **§138 is not tightened.** The brief asks that "the README row exists in the form
   §138 accepts, and §138 passes". Both hold. But §138(2) alone cannot tell that this
   warning was announced, because `SANDY_AGENT` already appears in the gemini row. The
   row is checked directly by §276(10) instead of by editing §138, which the
   conventions reserve for edits the brief names.
2. **`cli_flags`'s `--agent` description is left unchanged.** The brief lists
   `--help`, SPECIFICATION.md (`SANDY_AGENT`, `--agent`), README and the guide, not
   the schema's flag text. That text never named `all`.
3. **Added criteria:** host-config source (5), `--agent` over `all` (6), the `--start`
   pre-pass and supervisor (7), and schema stability (9). The brief's "once per
   launch" is only meaningful under `--start` if the pre-pass is silent, so (7) is
   what proves it.
4. **The README row's "use instead" cell says what 3.0.0 will do** (a hard error
   naming the replacement), as #635's plan states. This describes the existing
   decision and makes no new one.

## 9. Out of scope

- The 3.0.0 removal: `all` as a hard error, deleting `_sandy_expand_agent_alias` and
  its two call sites. That is #635's second half, and #613 for gemini.
- Any change to the gemini warning's text, to `warn`'s stream (stdout), or to
  `--validate-config` reporting the alias in its `warnings`.
- Antigravity (steps 06–12). D9 already says it does not join `all`, and nothing here
  adds it.
- DESIGN-NOTES' historical mentions of `all` (~108, ~146, ~1121).
- A sandy-ui issue. None is needed (section 2), and a step publishes nothing outward
  in any case.
- Tightening §138(2) so that it matches a key *and* its value (worth an issue; see the
  note at the top).

# Step 04b: A config key on no tier list warns instead of being dropped silently (#618)

Closes #618 (`Fixes #618`).

**Can be done as briefed once the operator answers one policy question.** The brief's
Research item asks what a `.secrets` (or `config`) file may legitimately hold besides
sandy's own keys, and says: "If the answer needs a policy choice, stop and ask the
operator rather than picking one." It does need one (section 2, "The policy
question"). This plan is written for the recommended answer, **option A**, and the
implementer should not start until the operator confirms it or picks another option.
Nothing else changes an operator decision: no row of the PLAN.md Decisions table, no
security invariant or compatibility rule in `CLAUDE.md`, no record under `decisions/`,
no new dependency (awk is already used throughout), no dropped criterion. No existing
test section needs editing. The introspection contract (`--validate-config` output,
`schema_version`) is unchanged.

### The decision the operator must make

Values for `SANDY_EXTRA_ENV` come from **any of the four config files** (documented in
`docs/guide/configuration.md`, the `SANDY_EXTRA_ENV` row: "Values come from env (wins)
or any of the four config files"; code: `_load_sandy_extra_env`, which greps every
file for `^[A-Za-z_][A-Za-z0-9_]*=`). So `HA_TOKEN=...` in `~/.sandy/.secrets` is
documented usage, and `--validate-config` already lists it under `unknown_keys`.
Warning on every validator-unknown key would therefore warn on documented usage.

| Option | Launch warns for an unknown key when… | Catches | Cost |
|---|---|---|---|
| **A (recommended)** | it starts with `SANDY_`, **or** a sandy config key is within two edits of it (so a "did you mean" exists); never for a name some `SANDY_EXTRA_ENV` list names | `SANDY_AGNET`, `SANDY_EGRES`, `SANDY_FOO`, `ANTHROPIC_API_KY`, `GOOGLE_API_KEYS`, `SANDYAGENT` | A far-off non-`SANDY_` typo (`ANTHROPC_KEY`) stays silent. The launch warns on a subset of `--validate-config`'s `unknown_keys`: the same definition of *unknown*, plus a launch-only filter for what is worth a warning. |
| B | it starts with `SANDY_` (never for a name some `SANDY_EXTRA_ENV` list names) | the issue's examples | Silent on credential typos (`ANTHROPIC_API_KY`), the case where a silent drop costs most. |
| C | always, except names some `SANDY_EXTRA_ENV` list names | everything | Warns on a forwarded value whose name is listed only in some launches' environment. Literal agreement with `--validate-config` would also need the validator to read the other files' `SANDY_EXTRA_ENV` lists and drop those names from `unknown_keys`: a change to an emitted introspection field, which is a contract question, not this step's. |

Option A takes the brief's "agree on which keys are unknown" to mean: both use one
definition of *unknown* (a shared helper), every key the launch warns about is in
`unknown_keys`, every `SANDY_*` key in `unknown_keys` is warned about (except one named
by a `SANDY_EXTRA_ENV` list), and the only keys `unknown_keys` has and the launch does not
warn about are names with no `SANDY_` prefix and no sandy key near them. That is the
deviation to approve (section 8, item 1). Under option B the plan shrinks: drop the
distance arm from the filter and criterion C5 becomes "silent". Under option C the
filter goes away and the validator question has to be answered first.

## 1. Outcome

A launch that reads a config key sandy does not know (`SANDY_AGNET=codex` in
`~/.sandy/config`, `SANDY_EGRES=strict` in `.sandy/config`, `ANTHROPIC_API_KY=…` in
`.sandy/.secrets`) prints one `warn` line per key naming every file and line that sets
it, with "Did you mean SANDY_AGENT?" when a real key is within two edits, and then
carries on exactly as before. The key's value is never printed. Known keys, privileged,
passive and env-only, print nothing new. Removed keys still hard-error. The `--start`
approval pre-pass does not print the warning, so a `--start` from a terminal shows it
once (from the supervisor's streamed log). The introspection flags print nothing new.
`--validate-config` and the launch decide *unknown* with the same helper,
`_sandy_key_unknown`.

## 2. Findings

All read on this branch (`step-04b-unknown-key-warns`, head `1a1f3fd`), in `sandy`
unless named. Line numbers drift; search by name.

**The loader (`_load_sandy_config`, ~18930).** It reads `grep -E '^[A-Z_]+=.+' FILE`
(so keys are only `[A-Z_]`, no digits or lowercase, and an empty value is never read)
and splits each line with `IFS='=' read -r key value`. Privileged tier: `SANDY_EXTRA_ENV`
is recorded, `elif` on privileged+passive → `export`, **no else**. Passive tier: gated
or privileged → `_PASSIVE_PRIVILEGED_PENDING`, `elif` passive → `export`, **no else**.
Keys in `_SANDY_ENV_SET_KEYS` are skipped first, but that snapshot holds only
privileged and passive keys, so an unknown key is never skipped there. Called four times
at ~19021: `$SANDY_HOME/config` and `.secrets` (privileged), `$WORK_DIR/.sandy/config`
and `.secrets` (passive). `_sandy_passive_value_privileged` returns 1 for any name its
`case` does not list, so an unknown key reaches the new else in the passive arm.

**The validator (`_sandy_validate_config`, ~8658).** Same grep. The classification arm is:
privileged, or value-gated in a passive file → `privileged_keys`; `elif` passive → `:`;
`elif` env-only → a warning "env-only key set in a config file — ignored at load time";
`else unknown+=`. So *unknown* = on none of `SANDY_PRIVILEGED_KEYS`,
`SANDY_PASSIVE_KEYS`, `SANDY_ENV_ONLY_KEYS`. Measured in a scratch dir:
`--validate-config` on a host config with `SANDY_AGNET`, `SANDY_HOST_ID`, `HA_TOKEN`,
`SANDY_MODEL`, `ANTHROPIC_API_KY` gives
`"unknown_keys":["SANDY_AGNET","HA_TOKEN","ANTHROPIC_API_KY"]`, `SANDY_HOST_ID` under
`warnings`, rc 0. The validator is a fast path (~9047) that runs long before the loader
is defined, so a shared helper must sit near `_key_in_list` (~345).

**Today's launch is silent.** A headless launch in a scratch dir with a stub `docker`
and that same host config printed nothing naming any of those keys (it stopped
later for an unrelated reason, the scratch stubs lacked `sudo`). The §215 harness
(`_fx_a6`) is what the tests use.

**`warn` writes to stdout** (`warn() { printf … "$*"; }`, ~578); `error` writes to stderr.
`--print-state`, `--print-schema`, `--print-version` and `--validate-config` all exit
before line ~18930, so nothing inside the loader can reach them; the risk is only a
shared helper that prints. `_sandy_key_unknown` and `_sandy_key_suggest` print nothing
except the suggestion on stdout of `_sandy_key_suggest`, which only the launch calls.

**Who runs the loader in one launch.**
- An ordinary launch (interactive, `-p`, `--build-only`, `--rebuild`, `--remote`, `--login`'s
  re-exec): once.
- `--start` client (~17798): exits before the loader. With a terminal it runs the
  approval pre-pass (`SANDY_APPROVE_ONLY=1 "$SANDY_SELF"`, output to `/dev/tty`), then
  forks the supervisor (`SANDY_DAEMON_SUPERVISOR=1`, output to the daemon log) and
  **streams that log to the client terminal** (`tail -n +1 -f "$_sandy_daemon_log"`,
  ~18039). Both processes run the loader, so a warning in both would show twice. The
  existing precedent is the update nag (~19063): "Not in the SANDY_APPROVE_ONLY pre-pass:
  the --start supervisor that follows runs this same line, and the nag would otherwise
  print twice." Same guard here.
- `--approvals` (~8935) re-execs with `SANDY_APPROVE_ONLY=1` and discards output: the
  same guard covers it.

**Removed keys.** `SANDY_RELAY` (passive list) and `SANDY_HANDOFF_RELAY` (privileged list)
stay on the lists so the loader exports them and the hard errors at ~19949 and ~23694
fire; they are not unknown, so they are untouched. `SANDY_HANDOFF_DIRS` (2.2.0) and
`SANDY_FEATURES_DIR` (2.0.0) are on **no** list: their hard errors (~19905, ~19916) fire
only when they are set in the **environment**; from a config file they are silently
dropped today. After this step a config-file copy gets the unknown-key warning (with no
"did you mean"). That is an improvement and changes no hard error. Making them error from
a file is out of scope (section 9).

**Did-you-mean: measured.** An optimal-string-alignment distance (Levenshtein plus
adjacent transposition) in POSIX awk, run on this machine's `awk` (mawk 1.3.4) against
the privileged and passive lists minus `SANDY_RELAY` and `SANDY_HANDOFF_RELAY`,
threshold 2, ties kept in list order, at most 3:

| Input | Suggestion |
|---|---|
| `SANDY_AGNET` | `SANDY_AGENT` (a transposition: Levenshtein would say 2, OSA says 1) |
| `SANDY_EGRES` | `SANDY_EGRESS` |
| `SANDY_GPUS` | `SANDY_CPUS SANDY_GPU` (a tie) |
| `ANTHROPIC_API_KY` | `ANTHROPIC_API_KEY` |
| `GOOGLE_API_KEYS` | `GOOGLE_API_KEY` |
| `SANDYAGENT` | `SANDY_AGENT` |
| `SANDY_RELAX` | none (the removed `SANDY_RELAY` is excluded on purpose) |
| `HA_TOKEN`, `LINEAR_API_KEY`, `GH_TOKEN`, `GITHUB_TOKEN`, `OPENAI_API_BASE`, `CODEX_HOME`, `FIRECRAWL_API_KEY`, `OPENROUTER_API_KEY`, `XAI_KEY`, `SANDY_HANDOFF_DIRS`, `SANDY_FEATURES_DIR`, `SANDY_X` | none |

Each call took 1–11 ms. The forwarded names the docs use as examples
(`HA_TOKEN`, `LINEAR_API_KEY`, `FIRECRAWL_API_KEY`, `OPENROUTER_API_KEY`) are all far
from every key, so under option A they stay silent.

**No existing test is affected.** Every uppercase `NAME=` in `test/run-tests.sh` and
`test/*.py` that is on no list was run through the same distance check: none is within
2 of a config key. No unknown `SANDY_*` name is written into a config file by a
suite section (`SANDY_HANDOFF_DIRS=0` appears only in comments of
`test/acceptance-handoff-dirs.sh`, a stale host harness not in the gate). The repo's own
`.sandy/config` holds no unknown name.

**Dead ends.**
- Do not switch the loader's read to `grep -n` to get line numbers: every line would then
  need its `N:` prefix stripped, in a loop many sections drive. Look up line numbers
  only for an unknown key, with a second read of that one file (rare path).
- Do not warn inside the loader as each line is read: the `SANDY_EXTRA_ENV` lists are not
  all known until the fourth file is read, and "once per key, every location" needs
  every file. Record in the loader; print once after the four calls.
- Do not use `declare -A`: sandy uses none; parallel indexed arrays are the house style.
- Do not use `grep … | head` (GREPM) or `grep -P`; do not put an apostrophe in a comment
  inside the single-quoted awk program (APOSQ).
- Do not print the value, not even truncated: the key may be a credential's misspelling.

**Not verifiable here.** BSD awk (macOS) was not run. The program uses only POSIX awk
(`length`, `substr`, `index`, `SUBSEP` subscripts, function-local arrays), which
one-true-awk supports; carried for the operator's Mac run of §274.

## 3. Files

| File | Change |
|---|---|
| `sandy` | New helpers `_sandy_key_unknown` and `_sandy_key_suggest` right after `_key_in_list` (~352). The validator's last classification arm uses `_sandy_key_unknown`. New globals and `_sandy_note_unknown_key` beside `_PASSIVE_PRIVILEGED_PENDING` (~18889). An `else` arm in both tier branches of `_load_sandy_config`. New `_sandy_warn_unknown_config_keys`, called once right after the four `_load_sandy_config` calls (~19024), before the `SANDY_OFFLINE` block. |
| `test/run-tests.sh` | New section §274 (section 6), after §273. |
| `SPECIFICATION.md` | §2 "Parser": replace "exports only recognized keys" with the unknown-key behaviour (one new paragraph, "Unknown keys (#618)"). |
| `SPEC_INTROSPECTION.md` | `--validate-config`: one sentence after the `source_tier` paragraph saying a launch decides *unknown* the same way and warns for the subset section 5 defines. No change to the output. |
| `docs/guide/configuration.md` | The paragraph under the first code block ("Only allowlisted `KEY=VALUE` lines are parsed…"): add the warning, the silent case and `--validate-config` as the full check. |
| `docs/DESIGN-NOTES.md` | Under "Config tiers (1.0-rc1)", after the `SANDY_ALLOW_LAN_HOSTS` sentence and outside every AUTOGEN block: a short "Unknown keys (#618)" paragraph with the reasons (extra-env values make "unknown" legitimate in any file; why `SANDY_` plus distance; why the pre-pass is silent; why removed keys are not suggested). |

No generated file changes: no key, tier or metadata row is added, so
`test/regen-config-docs.sh`, `regen-template.sh` and `regen-doctor.sh` must all still
pass `--check` untouched. No flag, so no `cli_flags` or `--help` change. `CLAUDE.md` is
not changed (no rule changes).

## 4. Interfaces

```bash
# 0 when KEY is on none of SANDY_PRIVILEGED_KEYS, SANDY_PASSIVE_KEYS,
# SANDY_ENV_ONLY_KEYS (the one definition of "unknown", shared by the
# launch and --validate-config); 1 otherwise. Prints nothing.
_sandy_key_unknown() { ! _key_in_list "$1" "${SANDY_PRIVILEGED_KEYS[@]}" "${SANDY_PASSIVE_KEYS[@]}" "${SANDY_ENV_ONLY_KEYS[@]}"; }

# Prints the config keys nearest KEY, space-separated, or nothing. Candidates:
# SANDY_PRIVILEGED_KEYS then SANDY_PASSIVE_KEYS, in array order, minus
# SANDY_RELAY and SANDY_HANDOFF_RELAY (removed; suggesting them leads to a
# hard error). Distance: optimal string alignment (insert, delete, substitute,
# swap two adjacent characters, each cost 1). Prints the candidates at the
# smallest distance d with 1 <= d <= 2, at most 3, in candidate order.
# Always returns 0.
_sandy_key_suggest KEY
```

Implement `_sandy_key_suggest` as `printf '%s\n' <candidates> | awk -v key="$1" '<program>'`
(one awk process; a length difference above 2 short-circuits to "far"). The program
that produced section 2's table, run on mawk 1.3.4 (a reference, not code to paste
blindly; the candidate filter for the two removed keys can live in the awk or in the
`printf` list):

```awk
function osa(a, b,   la, lb, i, j, c, d, cost, ai, bj) {
    la = length(a); lb = length(b)
    if (la - lb > 2 || lb - la > 2) return 99
    for (i = 0; i <= la; i++) d[i, 0] = i
    for (j = 0; j <= lb; j++) d[0, j] = j
    for (i = 1; i <= la; i++) {
        ai = substr(a, i, 1)
        for (j = 1; j <= lb; j++) {
            bj = substr(b, j, 1)
            cost = (ai == bj) ? 0 : 1
            c = d[i-1, j] + 1
            if (d[i, j-1] + 1 < c) c = d[i, j-1] + 1
            if (d[i-1, j-1] + cost < c) c = d[i-1, j-1] + cost
            if (i > 1 && j > 1 && ai == substr(b, j-1, 1) && substr(a, i-1, 1) == bj && d[i-2, j-2] + 1 < c) c = d[i-2, j-2] + 1
            d[i, j] = c
        }
    }
    return d[la, lb]
}
{ dist = osa(key, $0); if (dist <= 2) { n++; nm[n] = $0; ds[n] = dist; if (best == "" || dist < best) best = dist } }
END { out = ""; k = 0; for (i = 1; i <= n; i++) if (ds[i] == best && k < 3) { k++; out = out (out == "" ? "" : " ") nm[i] } if (out != "") print out }
```

Loader-side state and recorder (beside `_PASSIVE_PRIVILEGED_PENDING`):

```bash
_SANDY_UNKNOWN_KEYS=()       # each unknown key once, first-seen order
_SANDY_UNKNOWN_KEY_LOCS=()   # parallel: "FILE:LINE[, FILE:LINE...]"
_SANDY_UNKNOWN_KEY_FILES=()  # "KEY<TAB>FILE" pairs already recorded
# _sandy_note_unknown_key KEY FILE: if _sandy_key_unknown KEY and the pair
# KEY/FILE is not yet recorded, append "FILE:N" for EVERY line N of FILE
# that the loader's grep would read for KEY (starts with "KEY=" and has at
# least one character after the "="), ascending. Prints nothing; returns 0
# always (it is the last command of a loop body under set -e).
_sandy_note_unknown_key KEY FILE
```

Line numbers come from one `awk -v k="$KEY=" 'index($0, k) == 1 && length($0) > length(k) { print NR }' "$FILE"`
per key per file (1-based, physical lines, comments and blank lines counted).

Loader edits (both arms end with the same new `else`):

```bash
            privileged)
                if [ "$key" = "SANDY_EXTRA_ENV" ]; then …
                elif _key_in_list "$key" "${SANDY_PRIVILEGED_KEYS[@]}" "${SANDY_PASSIVE_KEYS[@]}"; then …
                else
                    _sandy_note_unknown_key "$key" "$file"
                fi ;;
            passive)
                if <gated or privileged>; then …
                elif _key_in_list "$key" "${SANDY_PASSIVE_KEYS[@]}"; then …
                else
                    _sandy_note_unknown_key "$key" "$file"
                fi ;;
```

Validator edit (behaviour identical): the final `else unknown+=("$key")` becomes
`elif _sandy_key_unknown "$key"; then unknown+=("$key")` followed by `fi`.

Emitter, called once after the fourth `_load_sandy_config`:

```bash
# _sandy_warn_unknown_config_keys: nothing in the SANDY_APPROVE_ONLY pass.
# Otherwise one warn per recorded key, in first-seen order, unless the key is
# named by a SANDY_EXTRA_ENV list (every entry of _SANDY_EXTRA_ENV_HOST_LISTS,
# _SANDY_EXTRA_ENV_WS_LISTS — approved or not — and the environment's
# ${SANDY_EXTRA_ENV:-}, comma-split, whitespace-trimmed), or it neither starts
# with SANDY_ nor has a suggestion. Returns 0.
```

Messages (exact; `warn` adds the `[sandy] ` prefix; LOCS is the recorded string):

```
Unknown config key KEY at LOCS is ignored. Did you mean S1?
Unknown config key KEY at LOCS is ignored. Did you mean S1 or S2?
Unknown config key KEY at LOCS is ignored. Did you mean S1, S2 or S3?
Unknown config key KEY at LOCS is ignored: sandy has no such setting.
```

Example: `[sandy] Unknown config key SANDY_AGNET at /home/u/.sandy/config:2, /home/u/proj/.sandy/config:1 is ignored. Did you mean SANDY_AGENT?`

No new exit code, flag, config key, marker or `--print-state` field.

## 5. Behaviour and edge cases

- **Never fatal.** Every new function returns 0; a launch with only unknown keys runs
  exactly as it does today. The sandy session state, the agent's argv and the approvals
  are unchanged.
- **The value is never printed**, in any arm. The message names the key, files and lines.
- **Once per key per process**, however many files and lines set it; all locations in
  one line, in load order (host config, host `.secrets`, workspace config, workspace
  `.secrets`), lines ascending within a file.
- **The approval pre-pass prints nothing** (`SANDY_APPROVE_ONLY=1`, which covers the
  `--start` pre-pass and the `--approvals` report). The supervisor prints it, and the
  `--start` client streams the supervisor's log, so a terminal sees it once. A non-tty
  `--start` (no pre-pass) also sees it once.
- **Env-only keys** (`SANDY_HOST_ID`, `SANDY_AUTO_APPROVE_PRIVILEGED`, …) in a config file
  are not unknown: no warning from the launch (the validator already warns about them;
  a launch warning for them is out of scope).
- **Privileged keys from a workspace file** are not unknown: their existing approval and
  headless-drop output is unchanged and they get no new line.
- **Removed keys on a list** (`SANDY_RELAY`, `SANDY_HANDOFF_RELAY`) still hard-error with
  the existing messages and get no unknown-key line (they are not unknown, and the
  emitter runs before the removed-key blocks, but only for unknown keys). They are never
  offered as a suggestion.
- **A key set in the environment and also misspelled in a file** (`SANDY_AGENT=claude` in
  the env, `SANDY_AGNET=codex` in a file): still warned; the env snapshot holds only known
  keys.
- **`SANDY_EXTRA_ENV` exemption** uses the raw lists, before approval and before
  validation of the names: it only suppresses a warning, never forwards anything.
- **What the parser never reads stays silent**, exactly as today: lowercase or digit-bearing
  names, `export KEY=…`, leading whitespace, and `KEY=` with an empty value. The grep is
  unchanged (section 9).
- **Path display.** The path is the one the loader was given (`$SANDY_HOME/config`,
  `$WORK_DIR/.sandy/config`, …), printed with `%s` by `warn`, as other launch messages
  print `$WORK_DIR`.
- **Performance.** Known keys cost nothing new (the else arm is reached only by names on
  no list). An unknown key costs one awk per file that sets it and one awk for the
  suggestion.
- **set -e / ERR trap.** No `[ … ] && …` at statement level in the new code (use `if`);
  no `grep` whose status 1 can end a pipeline under `pipefail`.

## 6. Tests

New section **§274** (next free on this branch: §270–§273 are used; D7), after §273:

```
section "§274: a config key on no tier list (a SANDY_* name, or one within two edits of a sandy key) warns once per launch, naming every file and line and the key it is probably meant to be, never its value, and the launch carries on; known and removed keys behave as before, the --start approval pass and the introspection flags print nothing new, and --validate-config reports the same keys unknown (#618)"
```

It calls `_fx_a6` at the top and ends with `_a6_done`, then unsets its own functions and
variables. Launches go through `_a6_launch CASE SANDY_AGENT=claude
ANTHROPIC_API_KEY=sk-fixture-a6 …` (headless `-p fixture`, the §215 docker/curl/gh/sudo
stubs; `_a6_launch` already unsets every inherited `SANDY_*` and credential). Fixture
files are written with `printf` into `$_A6_DIR/CASE/sh/{config,.secrets}` and
`$_A6_DIR/CASE/ws/.sandy/{config,.secrets}` before the launch, with a `# comment` first
line in at least one file so the line number is not trivially 1. The introspection and
validator runs use their own `mktemp -d` dirs, `env -i PATH="$stubbin:$PATH"
HOME=… SANDY_HOME=…`, and a `docker` stub that exits 1 (as §92 does). Independent
launches may run under `_a6_bg` / `_a6_join`. Every check prints `rc` and a short
output preview in its label (`_a6_diag` style), and every launch check first requires a
numeric `_A6_RC` and a non-empty `CASE/out`, so a probe that died cannot pass.

Fakes: the §215 stubs in `test/run-tests.sh` (`_fx_a6`) for docker, curl, gh, sudo,
security, uname. Everything sandy does with the config files is the real code. The
`--start` client's log streaming is not exercised (it needs a pty and a real
supervisor fork); it is covered by reading the code.

| # | Check | Criterion | Proof |
|---|---|---|---|
| (1) | Host `config` = `# c` / `SANDY_AGNET=codex`. rc 0, the agent `docker run` happened (`_a6_agent_args` non-empty), and `out` has exactly one line containing `Unknown config key SANDY_AGNET at $SH/config:2 is ignored. Did you mean SANDY_AGENT?` | unknown key in host config warns with file and line; launch proceeds; did-you-mean | real loader, stub docker |
| (2) | Workspace `.sandy/config` = `SANDY_EGRES=strict`. rc 0, agent run, one line `Unknown config key SANDY_EGRES at $WS/.sandy/config:1 is ignored. Did you mean SANDY_EGRESS?` | workspace config; did-you-mean | real |
| (3) | Workspace `.sandy/.secrets` = `SANDY_FOO_BAR_BAZ=1`. One line `Unknown config key SANDY_FOO_BAR_BAZ at $WS/.sandy/.secrets:1 is ignored: sandy has no such setting.` and no `Did you mean` anywhere in `out` | an unknown `SANDY_*` with nothing close still warns | real |
| (4) | `SANDY_AGNET=codex` at host config lines 2 and 4 and workspace config line 1. `grep -c 'Unknown config key SANDY_AGNET'` = 1, and that line contains `$SH/config:2, $SH/config:4, $WS/.sandy/config:1` | once per key per launch, every location | real |
| (5) | Workspace `.sandy/.secrets` = `ANTHROPIC_API_KY=sk-s274-NEVER-PRINTED`. One line `… ANTHROPIC_API_KY at $WS/.sandy/.secrets:1 … Did you mean ANTHROPIC_API_KEY?`, and `grep -c sk-s274-NEVER-PRINTED out` = 0 | close non-`SANDY_` name warns (option A); the value is never printed (added) | real |
| (6a) | Host `.secrets` = `HA_TOKEN=x`: no line in `out` contains `HA_TOKEN` | a far non-`SANDY_` name is silent (option A policy) | real |
| (6b) | Host config `SANDY_EXTRA_ENV=SANDY_MY_TOOL_TOKEN` and `SANDY_MY_TOOL_TOKEN=v`: no `Unknown config key SANDY_MY_TOOL_TOKEN`. Control (6c): the same `SANDY_MY_TOOL_TOKEN=v` without the list warns. | a name a `SANDY_EXTRA_ENV` list names is exempt (added); the control shows the probe can see it | real |
| (7a) | Known keys: host config `SANDY_MODEL=claude-x`, `SANDY_ALLOW_HOSTS=example.com`, `SANDY_CPUS=2`, `SANDY_HOST_ID=h274` (env-only); host `.secrets` `OPENAI_API_KEY=sk-x`; workspace config `SANDY_EFFORT=high`, `SANDY_MEM=4g`, `SANDY_SSH=agent` (privileged from a workspace: its existing headless-drop notice still appears, as a probe that the workspace file was read). rc 0; `out` contains no `Unknown config key` and no `Did you mean`; it does contain the existing drop notice (`wants to set privileged keys`). | known keys, privileged and passive (and env-only), produce no new output | real |
| (7b) | Every key on `SANDY_PRIVILEGED_KEYS`, `SANDY_PASSIVE_KEYS` and `SANDY_ENV_ONLY_KEYS` (the arrays and the two helpers extracted from `sandy` with `sed` ranges, as §266 extracts functions) makes `_sandy_key_unknown` return 1, and the extracted count of keys is ≥ 70 (so an empty extraction cannot pass) | known keys are never unknown, for the whole list | real code, extracted |
| (8a) | Host config `SANDY_RELAY=0`: rc 1, `out` has `SANDY_RELAY was removed in 2.6.0 (set in host config`, and no `Unknown config key` | removed keys still hard-error, unchanged | real |
| (8b) | Workspace config `SANDY_RELAY=1`: rc 1, `(set in workspace config`, no unknown line | same, passive tier | real |
| (8c) | Host config `SANDY_HANDOFF_RELAY=/x`: rc 1, `SANDY_HANDOFF_RELAY was removed as a configuration key in 2.2.0`, no unknown line | same, privileged tier | real |
| (9) | With `$SANDY_HOME/config` = `SANDY_AGNET=codex`, `HA_TOKEN=x`, `ANTHROPIC_API_KY=k` and cwd a workspace whose `.sandy/config` = `SANDY_EGRES=strict`: each of `--print-schema`, `--print-state`, `--print-state light`, `--print-version`, `--validate-config $SH/config`, `--validate-config $WS/.sandy/config` exits 0, writes 0 bytes to stderr, writes exactly one JSON document to stdout (the §92 rule: first byte `{`, `json.loads` of the whole stdout succeeds), and stdout does not contain `Unknown config key` | introspection flags print nothing new (stream contract) | real |
| (10) | Agreement. One fixture: host config `SANDY_AGNET=codex`, `SANDY_FOO_BAR_BAZ=1`, `SANDY_HOST_ID=h`, `SANDY_MODEL=m`, `HA_TOKEN=x`; workspace config `SANDY_EGRES=strict`, `SANDY_CPUS=2`; workspace `.secrets` `ANTHROPIC_API_KY=k`. U = union of `unknown_keys` from `--validate-config` on the three files (parsed with `python3 -c`/quoted heredoc). W = keys named by `Unknown config key (\S+)` in one launch's `out`. Assert U = {`SANDY_AGNET`, `SANDY_FOO_BAR_BAZ`, `HA_TOKEN`, `SANDY_EGRES`, `ANTHROPIC_API_KY`}, W ⊆ U, U \ W = {`HA_TOKEN`}, and `SANDY_HOST_ID` is in neither. | `--validate-config` and the launch agree on which keys are unknown (as option A defines it) | real |
| (11a) | `--start` approval pass: `_a6_launch CASE … SANDY_APPROVE_ONLY=1 SANDY_APPROVE_ONLY_RESULT=$_A6_DIR/CASE/result --` with host config `SANDY_AGNET=codex`: rc 0 and no `Unknown config key` in `out` | the pre-pass prints nothing, so `--start` shows it once (added) | real |
| (11b) | The supervisor for the same CASE: `_a6_launch CASE … SANDY_DAEMON_SUPERVISOR=1 A6_TERM_ON_DETACH=1 -- --start --workspace $_A6_DIR/CASE/ws` (the `_s228_sup` shape): exactly one `Unknown config key SANDY_AGNET` line | the supervisor (whose log the client streams) prints it once; also shows (11a) is not vacuous | real; the client's `tail -f` is not exercised |

The "uses `warn`" criterion is covered by (1)–(5), which match the whole line
`[sandy] Unknown config key …` (`grep -cxF` on the full expected line where the
locations are known, so a different prefix or extra text fails). `_a6_launch` merges
stdout and stderr into `out`, so the stream is not asserted; `warn` is the stdout
writer and no check depends on which stream it uses. Under (11b) the supervisor forces
colour codes on, so that check counts lines containing `Unknown config key SANDY_AGNET`
(`grep -cF`) instead of matching the whole line.

## 7. Verification

```sh
bash test/run-tests.sh --only host --sections '§274,§92,§266,§89'
bash test/regen-config-docs.sh --check && bash test/regen-template.sh --check && bash test/regen-doctor.sh --check
bash test/lint-bash32.sh
bash test/run-tests.sh --host-only          # the gate, once, at the end
```

Also run `--sections` for any section that greps the validator body or the loader
(`grep -n '_load_sandy_config\|_sandy_validate_config' test/run-tests.sh` and run those
sections) to confirm the two small edits there broke no source-shape check.

Mutations, on a scratch copy of the tree (`git archive HEAD | tar -x -C <scratch>` plus
the working-tree diff), never this checkout; run `--sections '§274'` there:

| Mutation in the copy's `sandy` | Must fail |
|---|---|
| delete the `else` arm in the privileged branch of the loader | (1), (4), (6c), (10), (11b) |
| delete the `else` arm in the passive branch | (2), (3), (5), (10) |
| drop the `SANDY_APPROVE_ONLY` guard in the emitter | (11a) |
| warn once per occurrence instead of once per key | (4) |
| record only the first file for a key | (4) |
| make `_sandy_key_suggest` print nothing | (1), (2), (5), (10) |
| drop the distance arm of the filter (warn only `SANDY_*`) | (5), (10) |
| drop the `SANDY_` arm of the filter | (3), (10) |
| append the value to the message | (5) |
| drop the `SANDY_EXTRA_ENV` exemption | (6b) |
| drop `SANDY_ENV_ONLY_KEYS` from `_sandy_key_unknown` | (7a), (7b), (10) |
| add a `warn` to the validator's unknown arm | (9) |
| move the emitter above the four loader calls | (1)–(5) |

Each refused or silent check must also be confirmed to have run its probe: `CASE/out`
non-empty, `_A6_RC` numeric, the extracted key count in (7b) ≥ 70.

macOS (unverified here, for the operator's Mac run): §274 under BSD awk and BSD
userland, in particular the awk distance program and the `index`/`length` line lookup.

## 8. Deviations

1. **The policy for non-`SANDY_` names is the operator's** (the brief says to ask). The
   plan assumes option A; under it the launch warns on a subset of `--validate-config`'s
   `unknown_keys` (both decide *unknown* with one helper; the launch then skips names
   with no `SANDY_` prefix and no sandy key within two edits, which may be
   `SANDY_EXTRA_ENV` values). Criterion "agree on which keys are unknown" is proved in
   that form by (10).
2. **Files covered.** The brief names "host or workspace `config`"; the plan covers all
   four files, `.secrets` included, since the same typo there is just as silent.
3. **Added criteria:** the value is never printed (5); the `SANDY_EXTRA_ENV` exemption
   (6b); the `--start` pre-pass is silent so the warning shows once (11).
4. **`SANDY_HANDOFF_DIRS` and `SANDY_FEATURES_DIR` from a config file** now get the
   unknown-key warning where they were silent; their environment hard errors are
   unchanged.

## 9. Out of scope

- A launch warning for env-only keys (`SANDY_HOST_ID`, …) set in a config file. The
  validator already warns; the launch still drops them silently. A follow-up issue is
  worth opening (same "fail loudly" class).
- Lines the parser never reads (`export KEY=…`, lowercase or digit-bearing names, an
  empty value, leading whitespace). Changing the grep is a parser change with its own
  compatibility questions.
- Making `SANDY_HANDOFF_DIRS` / `SANDY_FEATURES_DIR` hard-error from a config file as
  they do from the environment.
- Value checking (`SANDY_CPUS=banana`), which `--validate-config` also does not do.
- Any change to `--validate-config` output or `schema_version`.

## Operator answers (2026-12-08)

- **Policy: option A.** A launch warns about an unknown name in a config or `.secrets` file when either:
  - the name starts with `SANDY_`, or
  - a real config key is within two edits of it. The warning then includes "Did you mean X?".

  A name listed in any `SANDY_EXTRA_ENV` never warns. Names far from every key, such as `HA_TOKEN`, stay silent. The launch warns on a subset of what `--validate-config` reports. The introspection output and `schema_version` do not change.

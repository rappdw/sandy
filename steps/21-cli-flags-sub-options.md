# Step 21: `--print-schema` `cli_flags` lists each command's sub-options (#728)

PLAN.md's "Which step closes which issue" table (`| 21 | #728 | #702 |`) says
this step closes #728 and is part of #702, so the commit trailer is
`Fixes #728`.

No operator decision changes. One reading of D24 is left open by the brief and
the issue: what `sub_options` holds for a flag that is a launch modifier rather
than a command (`--rebuild`, `--agent`, `--build-only`, ...). It is question 1 at
the end. The plan is written for the recommended answer, `[]`.

## 1. Outcome

Every object in `sandy --print-schema`'s `cli_flags` array carries
`sub_options`: a JSON array of the long flag names that command accepts, sorted,
with no duplicates, `[]` when it takes none. Today's sub-options are all listed
(`--update-sessions` is `["--dry-run","--idle-for","--rebuild","--workspace","--yes"]`).
`schema_version` stays `4`. §91 gains checks that extract each command's real
parser from `sandy` and fail when an array and its parser disagree in either
direction, so the arrays cannot drift. SPEC_INTROSPECTION.md documents the field
and records it as `2.16.0 (#728)`; SPECIFICATION.md's `--print-schema` row names
it; the CLAUDE.md rule on `cli_flags` says a new sub-option goes in its
command's array.

## 2. Findings

All checked on this machine against the checkout at `678edfc` (build,
`2.16.0-dev`).

- **Where the schema is emitted.** `_sandy_emit_schema` in `sandy`; the
  `cli_flags` block starts at the comment `# cli_flags — hand-curated` (line
  ~7466) and is one `printf '{'; _json_kv name ...; printf '}'` line per entry.
  `_json_kv NAME RAW` prints `"NAME":RAW` with RAW verbatim (line ~6489), so an
  array literal can be passed as RAW: `_json_kv sub_options '["--dry-run","--yes"]'`.
  Ran `bash sandy --print-schema` (HOME pointed at a scratch dir): exit 0,
  `schema_version` 4, 36 `cli_flags` entries, in this order: `--rebuild
  --build-only --no-update-check --new --resume --remote --upgrade --agent --help
  --version --print-schema --print-state --sizes --validate-config
  --print-version --approvals --accounts --fingerprint-token --start --attach
  --stop --exec --login --prune-orphans --stop-all --gc --update-sessions
  --reset-sandbox --remove-sandbox --unlock --ack-report --rsync --rsync-from
  --doctor --provision --workspace`.
- **There are three kinds of parser, not one.** This is the main thing the
  implementer must get right.
  1. **Fast-path commands** (22 of the 36): a top-level
     `if [[ "${1:-}" == "--X" ...` block that parses its own arguments and
     exits. The block runs from that line to the first following line that is
     exactly `fi`. I wrote a scratch extractor (Python-equivalent logic in bash;
     deleted) that, per block, collects (a) case labels
     `^\s+--name)` / `^\s+--name=*)` followed by whitespace or end of line,
     (b) equality tests `= "--name"` (the idiom `--print-state` uses for
     `--sizes`), and (c) the case labels of any function the block hands `"$@"`
     to (`_sandy_emit_approvals "$@"`, `_sandy_accounts "$@"`; function body is
     `^NAME() {` to the first `^}$`), minus the command's own name. Its output
     matched every "Sub-options:" description exactly:

     | command | extracted |
     |---|---|
     | `--version`, `--print-version`, `--print-schema`, `--validate-config`, `--fingerprint-token`, `--help` | (none) |
     | `--print-state` | `--sizes` |
     | `--approvals` (via `_sandy_emit_approvals`) | `--workspace` |
     | `--accounts` (via `_sandy_accounts`) | `--json --workspace` |
     | `--prune-orphans` | `--dry-run` |
     | `--stop-all`, `--gc` | `--dry-run --yes` |
     | `--reset-sandbox` | `--all --dry-run --keep-approvals --keep-history --purge-history --workspace --yes` |
     | `--rsync` | `--dest-sandy-home --dest-workspace --dry-run --exclude --no-workspace --workspace --yes` |
     | `--rsync-from` | `--dry-run --exclude --no-workspace --src-sandy-home --src-workspace --workspace --yes` |
     | `--unlock`, `--exec`, `--login` | `--dry-run --workspace` |
     | `--ack-report` | `--workspace` |
     | `--remove-sandbox` | `--dry-run --orphans --sandbox --workspace --yes` |
     | `--doctor` | `--fix --yes` |
     | `--provision` | `--all --dry-run --workspace --yes` |

     `--print-protected-paths` also has a fast-path block; it is on §91's
     PRIVATE list and not a `cli_flags` entry, so it is skipped.
     **Dead end:** the `--help` block contains heredoc text, including the line
     `  --rsync). Installs nothing ...` (line ~14291). The existing §91(1)
     extraction, whose regex has no trailing-character condition, already picks
     `--rsync` up from it (harmlessly, since `--rsync` is a real flag). The
     per-block extraction must require whitespace or end of line after the `)`
     or it will list `--rsync` as a sub-option of `--help`.
     **`--exec`** has a `--)` label (end of options, then CMD); the name regex
     `--[a-z]...` does not match it and it is not a sub-option.
  2. **The main parse loop** (`REMAINING_ARGS=()` then `while [ $# -gt 0 ]; do`
     to the next line `done`, line ~14398-14463) is shared by the bare launch,
     `-p`, `--start`, `--attach`, `--stop` and `--update-sessions`. It accepts
     every flag it knows and forwards unknown ones to the agent, so "the flags
     the parser accepts" is the same list for each of these commands and says
     nothing. What differs is which parsed values each command's dispatcher
     reads. Mapping each case arm's label to the `SANDY_*` variables assigned in
     it (up to `;;`) gives:
     `SANDY_AGENT_OVERRIDE→--agent, SANDY_ATTACH→--attach,
     SANDY_BUILD_ONLY→--build-only, SANDY_NEW_SESSION→--new,
     SANDY_NO_UPDATE_CHECK→--no-update-check, SANDY_REBUILD→--rebuild,
     SANDY_REMOTE_CONTROL→--remote, SANDY_START→--start, SANDY_STOP→--stop,
     SANDY_UPDATE_DRY_RUN→--dry-run, SANDY_UPDATE_IDLE_FOR→--idle-for,
     SANDY_UPDATE_SESSIONS→--update-sessions, SANDY_UPDATE_YES→--yes,
     SANDY_WORKSPACE_ARG→--workspace` (the `-v`/`-vv`/`-vvv` arms set
     `SANDY_VERBOSE` but have no long name and map to nothing).
     The dispatcher blocks `^if [ "$SANDY_UPDATE_SESSIONS" = "true" ]; then$`
     (line ~20114-20437), `^if [ "$SANDY_ATTACH" = "true" ]; then$`
     (~19793-19863) and `^if [ "$SANDY_STOP" = "true" ]; then$` (~19869-19997),
     each to the next `^fi$`, read these variables (counted with grep):
     - `--update-sessions`: `SANDY_REBUILD SANDY_SELF SANDY_UPDATE_DRY_RUN
       SANDY_UPDATE_IDLE_FOR SANDY_UPDATE_SESSIONS SANDY_UPDATE_YES
       SANDY_WORKSPACE_ARG WORK_DIR` → `--dry-run --idle-for --rebuild
       --workspace --yes`, exactly the brief's list.
     - `--attach`: `SANDY_ATTACH SANDY_HOME SANDY_VERBOSE WORK_DIR`.
     - `--stop`: `SANDY_HOME SANDY_STOP WORK_DIR`.
     `WORK_DIR` is the resolved `--workspace` (default cwd), so it must map to
     `--workspace`; without that alias `--attach` and `--stop` come out empty,
     which is wrong (both honour `--workspace`).
  3. **`--start`** cannot be bounded that way: after its dispatcher it runs the
     whole launch path in a supervisor. But it re-execs that supervisor with an
     explicit argv built at line ~19496-19502:
     `_sandy_reexec_args=(--start --workspace "$WORK_DIR")` then one
     `_sandy_reexec_args+=(--X)` per carried flag. The long names on lines
     matching `_sandy_reexec_args(\+)?=\(` minus `--start` are `--agent
     --build-only --new --no-update-check --rebuild --remote --workspace`: the
     flags `--start` carries to the session. That is its list.
- **The remaining ten** (`--rebuild --build-only --no-update-check --new --resume
  --remote --upgrade --agent --sizes --workspace`) are launch modifiers or
  one-shot actions with no arguments of their own (`--upgrade` calls
  `sandy_self_update` with no arguments; `--resume` has no parser case at all,
  it is forwarded). Under the recommended answer to question 1 they get `[]`.
  `--build-only` is the only arguable one (it honours `--agent`, `--rebuild`,
  `--workspace`, `--no-update-check`); see question 1.
- **Existing tests that read `cli_flags`** (grep of `test/`): §91, §270(4),
  §241(8), the `--update-sessions` name check at line ~4741, the schema check at
  ~2786, §283(10) and a description check at ~40708. All read `name` or
  `description` only; none asserts the set of keys in an entry, so an added key
  breaks none of them. `test/regen-config-docs.sh` does not read `cli_flags`.
  `test/test_production_contracts.py` does not read it either.
- **Scratch-copy recipe works.** The tracked tree is ~416 MB because of
  `research/` (submodules) and `images/`; without them it is ~10 MB. This
  copied it and ran §91 from the copy (it passed, 1.5 s), so mutations can be
  run there:

  ```sh
  C="$(mktemp -d)"   # under the session scratch dir; check df -h /tmp first
  git -C /home/sandy/dev/sandy ls-files -z | grep -zvE '^(research|images)/' \
    | tar -C /home/sandy/dev/sandy --null -T - -cf - | tar -C "$C" -xf -
  ( cd "$C" && bash test/run-tests.sh --only host --sections 91 )
  ```

  §91 reads `$(dirname "$0")/../sandy` and `_fx_schema` runs `$SCRIPT`, so a
  mutated `$C/sandy` is what the copy's run tests. (The copy has no `.git`; the
  footer then shows no commit, which is harmless.)
- **Portability.** §91's header avoids awk because of the BWK `$`-anchor trap.
  The new extraction should be one Python script written through a quoted
  heredoc (`cat > "$f" <<'PY'`), which §91 already does five times and which
  `test/lint-bash32.sh` (PYBACK) accepts. Python 3 is already a §91 dependency.
  macOS behaviour of the check is the same Python, so nothing here is
  platform-dependent beyond what §91 already is; still listed as unverified on
  the Mac.

## 3. Files

| File | Change |
|---|---|
| `sandy` | In `_sandy_emit_schema`'s `cli_flags` block, append `printf ','; _json_kv sub_options '<array>'` as the last key of every one of the 36 entries (arrays in §4). Update the comment above the block to say each entry carries `sub_options` and that §91 checks each array against its command's parser. No other code change. |
| `test/run-tests.sh` | §91 only: new checks (12) to (18) (§6), the class lists they need, and their temp files in the section's final `rm -f`. Checks (1) to (11) are left as they are. |
| `SPEC_INTROSPECTION.md` | (a) `--print-schema` example: add `"sub_options": []` to its four `cli_flags` entries, and add a fifth example entry for `--gc` with `["--dry-run", "--yes"]`. (b) A `> **cli_flags[].sub_options** (2.16.0, additive)` note after the `agents[].stability` note, with the meaning in §5. (c) A new first bullet in "## Schema versioning": `**2.16.0 (#728):** additive, so schema_version stays 4. Every cli_flags entry gains sub_options ...`. (d) "## Test coverage" item 9: say §91 also checks each command's `sub_options` against its parser (fast-path block, main-loop dispatcher reads, `--start`'s re-exec argv). |
| `SPECIFICATION.md` | §1 flag table, the `--print-schema` row (line ~121): "CLI flags" becomes "CLI flags (each with the long flag names it accepts, `sub_options`, 2.16.0/#728)". |
| `CLAUDE.md` | "Rules for changing sandy", the `cli_flags` paragraph: add one sentence: "A new sub-option of a command goes in that command's `sub_options` array; §91 checks every array against the command's parser." (This is the rules file's own "update when a rule changes" case; the paragraph is not one of the operator-decision sections.) |
| `docs/DESIGN-NOTES.md` | Line ~1321 ("`cli_flags` is hand-curated, not derived."): add one sentence that since 2.16.0 each entry's `sub_options` is checked per command the same way. |

No `docs/guide/` change: no flag, behaviour, message or exit code a user sees
changes. No generated file changes (`regen-config-docs.sh`, `regen-template.sh`
and `regen-doctor.sh` do not read `cli_flags`; the verifier still runs each
with `--check`). No new config key, so no `configuration.md` row. `SANDY_VERSION`
is not touched (D5).

## 4. Interfaces

`cli_flags[i].sub_options`: array of strings, present on every entry, emitted as
the entry's last key. Each string matches `^--[a-z][a-z-]*$`; the array is
sorted by byte value (Python `sorted`, `LC_ALL=C sort`), has no duplicates and
never contains the entry's own `name`. Short options (`-v`), the end-of-options
marker `--`, positional arguments (`--print-state`'s `light`/`full`,
`--validate-config`'s PATH, `--rsync`'s host, `--exec`'s CMD) and arguments
forwarded to the agent are not listed.

Exact values (entries not listed are `[]`):

```
--print-state      ["--sizes"]
--approvals        ["--workspace"]
--accounts         ["--json","--workspace"]
--start            ["--agent","--build-only","--new","--no-update-check","--rebuild","--remote","--workspace"]
--attach           ["--workspace"]
--stop             ["--workspace"]
--exec             ["--dry-run","--workspace"]
--login            ["--dry-run","--workspace"]
--prune-orphans    ["--dry-run"]
--stop-all         ["--dry-run","--yes"]
--gc               ["--dry-run","--yes"]
--update-sessions  ["--dry-run","--idle-for","--rebuild","--workspace","--yes"]
--reset-sandbox    ["--all","--dry-run","--keep-approvals","--keep-history","--purge-history","--workspace","--yes"]
--remove-sandbox   ["--dry-run","--orphans","--sandbox","--workspace","--yes"]
--unlock           ["--dry-run","--workspace"]
--ack-report       ["--workspace"]
--rsync            ["--dest-sandy-home","--dest-workspace","--dry-run","--exclude","--no-workspace","--workspace","--yes"]
--rsync-from       ["--dry-run","--exclude","--no-workspace","--src-sandy-home","--src-workspace","--workspace","--yes"]
--doctor           ["--fix","--yes"]
--provision        ["--all","--dry-run","--workspace","--yes"]
```

`[]`: `--rebuild --build-only --no-update-check --new --resume --remote --upgrade
--agent --help --version --print-schema --sizes --validate-config
--print-version --fingerprint-token --workspace`.

Illustrative emitter line (the implementer keeps each entry's existing
fields and order and appends the key):

```sh
printf '{'; _json_kv name '"--gc"'; printf ','; _json_kv type '"flag"'; printf ','; _json_kv description '"..."'; printf ','; _json_kv sub_options '["--dry-run","--yes"]'; printf '}'
```

No new flag, config key, message or exit code. `schema_version` stays `4`.
`--print-schema` still exits 0 and keeps its stream contract (§92).

## 5. Behaviour and edge cases

- **What "accepts" means**, per kind of command (this is the field's
  documented meaning, written into the SPEC_INTROSPECTION.md note):
  - a command with its own parser: the flags that parser recognizes;
  - `--attach`, `--stop`, `--update-sessions`: the launcher flags its
    dispatcher reads (the shared main loop parses everything, so its case list
    cannot answer this);
  - `--start`: the launcher flags it carries into the session it starts;
  - everything else: `[]`. A launch modifier such as `--rebuild` or `--agent` is
    not a command; which commands it combines with is recorded on the command's
    side (`--start` lists `--rebuild`), and in the modifier's description, as
    today.
- **Consumer rule** (SPEC note): detect a sub-option by membership, e.g.
  `jq '.cli_flags[] | select(.name=="--update-sessions") | .sub_options | index("--json")'`,
  never by version. An entry without `sub_options` comes from a sandy before
  2.16.0: unknown, not "none"; fall back to the description.
- **Descriptions stay as they are**, "Sub-options: ..." prose included. Nothing
  is removed from the schema.
- **Sorted output, not parser order.** The emitter writes the sorted list; the
  check compares sets and separately checks sortedness, so a parser reorder
  never fails it and an unsorted literal always does.
- **Delegated parsers.** `--approvals` and `--accounts` parse inside a function
  the block calls with `"$@"`. The check must follow that call, or both come
  out `[]` and the check would demand the wrong arrays.
- **The `--help` heredoc** must not contribute (see Findings: the label regex
  needs whitespace or end of line after the `)`).
- **`WORK_DIR` is `--workspace`** for the dispatcher class.
- **The `-v` family** is a short option and maps to nothing; `--attach` reading
  `SANDY_VERBOSE` adds nothing.
- **Steps 22 to 25** add `--json`, `--restart`, `--restore-sessions` and so on.
  A new command must land in one of the classes in §91 (the "every entry is in
  exactly one class" check fails otherwise), which is the point: those steps'
  briefs list their flags in `sub_options` (D24).

## 6. Tests

All new checks are in §91 (the brief names §91; checks (1) to (11) are not
edited). They run against the real `sandy` source and the real `--print-schema`
output (`$_SCHEMA_CACHE` via `_fx_schema`, already called at the top of §91).
**No fakes** are needed: nothing runs Docker, and the extraction reads the
source. Mutations run on a scratch copy (Findings, recipe).

Suggested shape: one Python script `_S91_SUB_PY` (quoted heredoc) taking
`sandy` and the schema file, doing the extraction and printing one line per
problem, prefixed with the check number (`12:`, `13:`, ...); each check below is
then `bash -c '[ -z "$1" ]' -- "$(grep '^13:' "$out" || true)"`-style, with the
problems in the check's failure text. The script must exit non-zero, and a
separate check (12pre) must fail, if it could not find the main loop, any of
the three dispatcher blocks, or the `_sandy_reexec_args` lines, so a moved
anchor cannot make the checks pass vacuously. Every grep that may match nothing
is guarded (`|| true`), as §91 already does, so the section survives `set -euo
pipefail` and the ERR trap.

Class lists the test declares, beside `_S91_SUBOPT`:

```sh
_S91_DISPATCH="--attach --stop --update-sessions"   # main-loop commands: sub_options = launcher flags their dispatcher block reads
_S91_REEXEC="--start"                               # sub_options = flags on its _sandy_reexec_args lines
_S91_NONE="--rebuild --build-only --no-update-check --new --resume --remote --upgrade --agent --sizes --workspace"   # take none: []
```

Fast-path commands are not listed: they are found by the extraction.

| # | Check name (prefix `§91`) | Criterion | Against |
|---|---|---|---|
| 12pre | `(12pre) the sub-option extractor found the main loop, the --attach/--stop/--update-sessions dispatcher blocks, the --start re-exec argv, and >=20 fast-path commands` | anti-vacuity | real source |
| 12 | `(12) every cli_flags entry has sub_options: an array of unique, byte-sorted --long-names, without its own name` | brief "Every entry ... has sub_options, an array of flag names, [] when none" | real schema |
| 13 | `(13) each fast-path command's sub_options equals the flags its own parser accepts (case labels, = tests, and the function it hands "$@" to)` — failure text names the command and the missing/extra flags | brief "Kept true", both directions, fast-path commands | real schema vs real source |
| 14 | `(14) --start's sub_options equals the flags its supervisor re-exec carries` | "Kept true" for `--start` | real |
| 15 | `(15) --attach/--stop/--update-sessions sub_options equal the launcher flags each dispatcher reads (WORK_DIR = --workspace)` | "Kept true" for main-loop commands | real |
| 16 | `(16) every cli_flags entry is in exactly one class (fast-path, re-exec, dispatcher, none), and every 'none' entry has []` | a new command cannot dodge the check; modifiers are `[]` | real |
| 17 | `(17) today's sub-options: --update-sessions is [--dry-run,--idle-for,--rebuild,--workspace,--yes]` and every `_S91_SUBOPT` token is in at least one sub_options array | brief "today's sub-options are all listed (e.g. --update-sessions ...)" | real schema |
| 18 | `(18) schema_version stays 4` | brief "Additive" | real schema |

Documentation criterion ("SPEC_INTROSPECTION.md documents the field and records
it in the changelog list (`since 2.16.0`)"): proved by review, plus one cheap
check (19) `(19) SPEC_INTROSPECTION.md documents cli_flags[].sub_options and has a 2.16.0 (#728) changelog bullet`
(grep for `sub_options` in the `--print-schema` section and for `2.16.0` and
`#728` on one line under "## Schema versioning"). This is a presence check on a
document, which is the only way to check a document; it does not stand in for
any behaviour.

Mutations (brief: "a scratch copy that drops a flag from one array, or adds one
to a parser only, makes §91 fail"), each on the scratch copy, each expected to
turn the named check red and only plausibly-related ones:

| Mutation in `$C/sandy` | Fails |
|---|---|
| drop `"--yes"` from `--gc`'s array | (13) naming `--gc` |
| add `--json) _sa_json=true ;;` to the `--stop-all` parser only | (13) naming `--stop-all` (not (1): `--json` is in SUBOPT) |
| add `--dry-run) ;;` to `_sandy_emit_approvals`'s case only | (13) naming `--approvals` (proves the delegation is followed) |
| drop `"--rebuild"` from `--update-sessions`' array | (15), (17) |
| add a read of `"$SANDY_AGENT_OVERRIDE"` inside the `--update-sessions` dispatcher block | (15) |
| delete the `_sandy_reexec_args+=(--remote)` line | (14) |
| give `--rebuild` `'["--yes"]'` | (16) |
| remove `sub_options` from one entry; or write `["--yes","--dry-run"]` for `--gc` | (12) |
| rename the `REMAINING_ARGS=()` anchor | (12pre), not a silent pass |

## 7. Verification

```sh
cd /home/sandy/dev/sandy
bash test/run-tests.sh --only host --sections '91,92,270,241'   # focused
bash test/lint-bash32.sh
test/regen-config-docs.sh --check; test/regen-template.sh --check; test/regen-doctor.sh --check
bash sandy --print-schema | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["schema_version"]==4; [print(f["name"], f["sub_options"]) for f in d["cli_flags"]]'
bash test/run-tests.sh --host-only    # the gate, once, timeout 600000 ms
```

Then the mutation table in §6 on a scratch copy (recipe in Findings), one
mutation at a time, `bash test/run-tests.sh --only host --sections 91` each,
confirming the named check fails and reading its failure text. Delete the copy
afterwards. Check `df -h /tmp` first (shared 1 GB tmpfs; the copy is ~10 MB).

Also confirm the new checks ran: the §91 `TIMING`/check count in
`.test_output/latest/host.log` rises by the number of new checks.

## 8. Deviations

- **Main-loop commands are not checked against "their parser" literally.**
  `--start`, `--attach`, `--stop` and `--update-sessions` share one parse loop
  that accepts every launcher flag and forwards the rest, so that loop's case
  list would give all four the same meaningless list. The plan checks
  `--attach`/`--stop`/`--update-sessions` against what their dispatcher blocks
  read, and `--start` against the argv it re-execs its supervisor with. This is
  the brief's "extracts each command's parser" applied to where these commands'
  parsing really is.
- **Modifiers get `[]`** (question 1).
- §91's checks (1) to (11) and their comments are left alone; (2), which checks
  SUBOPT tokens against descriptions, stays beside the new (17).

## 9. Out of scope

- Any new flag or sub-option (`--json` for `--update-sessions` is step 22,
  `--restart` step 23, `--stop-all` recording step 24, `--restore-sessions`
  step 25). Those steps add their flags to `sub_options` and, for a new
  command, to one of §91's classes.
- Rewording or removing the "Sub-options: ..." prose in descriptions, or
  checking it against the arrays.
- Giving the bare launch path (`sandy` with no command) a `cli_flags` entry.
- `--help` text: unchanged.

## Questions for the operator

**1. What `sub_options` holds for a flag that is not a command.**
D24 says "an array of the flag names that command accepts (`[]` when none)". Ten
entries are launch modifiers or argument-less actions: `--rebuild --build-only
--no-update-check --new --resume --remote --upgrade --agent --sizes --workspace`.

- **A (recommended): `[]` for all ten.** The relation is recorded on the
  command's side (`--start` lists `--rebuild`, `--agent`, `--build-only`, ...;
  `--update-sessions` lists `--rebuild`). Each array has one checkable source.
  The SPEC note says plainly that `[]` on a modifier means "not a command", and
  descriptions keep saying what each modifier is honoured by. Cost: a consumer
  reading `--build-only`'s `[]` alone could think it takes nothing, though it
  honours `--agent`, `--rebuild`, `--workspace` and `--no-update-check`.
- **B: give `--build-only` (and only it) the launch-path list**, `["--agent",
  "--no-update-check","--rebuild","--workspace"]`, since it ends the run like a
  command. Cost: there is no parser or argv to check it against, so it would be
  a hand-kept list §91 cannot keep true, against D24's "checks every array
  against the command's real parser".
- **C: give every modifier the commands it combines with** (inverse relation).
  Cost: changes the field's meaning per entry; rejected.

Confidence: medium-high. Reversing later (A to B) is additive: one array
changes from `[]` to non-empty and §91 gains a class; it touches `sandy`'s one
line, §91 and the SPEC note, and no merged consumer code depends on
`--build-only`'s array today.

## Operator answers (2026-12-22)

1. **`sub_options` on the ten non-command entries (question 1): A, as recommended.**
   `[]` for `--rebuild`, `--build-only`, `--no-update-check`, `--new`, `--resume`,
   `--remote`, `--upgrade`, `--agent`, `--sizes` and `--workspace`. The SPEC note
   says that `[]` on one of these means it is not a command; the relation is
   published on the command's side.
2. **The three parser families (including `--attach`/`--stop`/`--update-sessions`
   checked against their dispatcher variables, and `--start` against its supervisor
   re-exec arguments): accepted** as the plan's deviation.

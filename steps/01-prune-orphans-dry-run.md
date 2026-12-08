# Step 01: `--prune-orphans` honours `--dry-run` and rejects unknown arguments (#614)

No operator decision is changed by this plan. No new dependency. One design
choice the brief leaves open is decided here (see Deviations, item 1): `--yes` is
**not** accepted by `--prune-orphans` and is rejected like any other unknown
argument, because `--prune-orphans` has no prompt for it to answer.

Commit trailer: `Fixes #614` (PLAN.md "Which step closes which issue").

## 1. Outcome

`sandy --prune-orphans` parses its own trailing arguments, on the pattern `--gc`
and `--stop-all` use, before it touches Docker:

- `--prune-orphans --dry-run` lists the orphaned `sandy_*` networks it would reap,
  removes nothing (no `docker network rm` runs), and exits 0.
- `--prune-orphans` with no argument behaves exactly as today: same reaping, same
  stdout, same exit codes.
- Any other argument (`--yes`, `--workspace X`, a typo, a positional word) prints
  `--prune-orphans: unrecognized argument: <arg>` on stderr and exits 1 without
  running any `docker` command, so nothing is removed.
- `--help`, the `--prune-orphans` `cli_flags` entry in `--print-schema`, SPEC §1
  "Maintenance Flags", `docs/guide/configuration.md` and SPEC_INTROSPECTION's
  schema-versioning log describe `--dry-run`.

A new host-suite section, §270, proves it end to end against a docker stub.

## 2. Findings

What I checked, and how:

1. **The bug reproduces on this branch (7294684).** In a scratch directory I put a
   recording `docker` stub on `PATH` (one dead-PID unattached network, one live-PID
   network) and ran the real launcher:
   `bash sandy --prune-orphans --dry-run` printed `Reaped 1 orphaned sandy
   network(s).`, exited 0, and the stub log ended in `docker network rm
   sandy_net_2147483646`. `bash sandy --prune-orphans --bogus` did the same. The
   handler (sandy, `if [[ "${1:-}" == "--prune-orphans" ]]`, currently around line
   9303) never reads `$2…`.
2. **Call sequence today**, from the stub log: `docker ps` (reachability), then
   `network ls` + `network inspect` (count before), `network ls` + `network
   inspect` + `network rm …` (the reaper), `network ls` (count after; the inspect
   is skipped because nothing is left). So `ps`, `network ls` and `network
   inspect` are the only read-only verbs the path uses; `network rm` is the only
   mutating one. The §270 stub can therefore allow-list `ps|network ls|network
   inspect` and treat anything else as a mutation.
3. **Nothing earlier in the script consumes the arguments.** I scanned every
   `"$@"` loop above the handler (awk over lines < 9303): only `--print-state`'s
   and `--accounts`' own parsers, both inside their own dispatch. The handler sees
   `$@` untouched.
4. **The pattern to copy.** `--stop-all` (sandy ~9343) and `--gc` (~9399) both do
   `shift; while [ $# -gt 0 ]; do case "$1" in --dry-run) …;; *) error
   "--X: unrecognized argument: $1"; exit 1 ;; esac; shift; done` **before** the
   `command -v docker` / `docker ps` probe. `error` prints to stderr with `%s`
   (sandy line ~521), so an argument cannot inject format directives. `info`
   prints to **stdout** with a `[sandy]` prefix; colour variables are empty when
   stdout is not a terminal (sandy ~503-507).
5. **The known consumer passes no arguments.** `gh search code 'prune-orphans'
   --owner rappdw`: sandy-ui's `src/daemon/contract.ts` builds exactly
   `["--prune-orphans"]` (pinned by its `test/daemon-contract.test.ts`), and its
   UI only checks the exit code before re-reading `--print-state`. Rejecting
   unknown arguments and keeping the no-argument stdout byte-identical breaks no
   listed consumer (SPEC_INTROSPECTION "Known consumers").
6. **§91 constraints.** `--dry-run` is already in `_S91_SUBOPT` and already
   appears in other `cli_flags` descriptions, and `--help` tokens must be in
   `cli_flags ∪ SUBOPT` (§91(8)). Adding `--dry-run` to the `--prune-orphans`
   help entry and description therefore needs no change to §91. Do **not** add
   `--yes` to either text (it would be documented but rejected).
7. **§69 already pins the no-argument path** (`--prune-orphans exits 0`, `reports
   exactly 1 reaped` via `^Reaped 1 orphaned sandy network\(s\)\.$`, the rm log
   names only the dead-PID net, exit 1 with docker absent). §69 is not edited; it
   must keep passing, which is the regression proof for "reaped as before" on the
   existing fixture.
8. **Section number.** The last section on this branch is §268; D7 reserves §269
   for `fix/macos-firmlink-paths`. The new section is **§270**, placed after §268
   (after its trailing `echo ""`, before `# BEGIN SUMMARY`).
9. **Not checkable here:** real Docker (no daemon in this sandbox, and the rules
   forbid running `docker`); the lister's real-docker behaviour is unchanged by
   this step and was not re-verified. macOS: nothing in the change is
   platform-specific; the §270 stub is run by `#!/usr/bin/env bash`, which on the
   operator's stock-PATH Mac may be bash 3.2, so the stub must stay 3.2-safe (no
   `${var,,}`, no associative arrays, no `mapfile`). Carried as unverified for the
   operator's Mac run.

Dead ends to avoid:

- Do not route `--dry-run` through the main flag loop or `SANDY_UPDATE_DRY_RUN`:
  the fast path exits long before that loop runs (the `--gc` comment says the
  same).
- Do not change `_sandy_reap_orphan_networks` or `_sandy_orphan_networks_list`:
  `--gc`, the launch-time reaper, `--doctor --fix`, print-state and ensure_network
  share them (DEC-4b), and §64 greps their bodies.
- Do not add a confirmation prompt to the no-argument path; that would change
  behaviour sandy-ui depends on (it runs it non-interactively).

## 3. Files

| File | Change |
|---|---|
| `sandy` | The `--prune-orphans` fast-path handler: argument parsing and the dry-run branch. Its header comment updated. The `cli_flags` entry (in `_sandy_emit_schema`, `_json_kv name '"--prune-orphans"'`, ~line 6651) gains the sub-option. The `--help` entry under "Docker cleanup" (~line 13209) gains the sub-option. The `--gc` handler's comment that says "same reason --prune-orphans never takes sub-flags through it either" (~line 9414) is reworded so it is no longer false (e.g. "the same reason --prune-orphans and --stop-all parse their own"). Comment-only there. |
| `SPECIFICATION.md` | §1 "Maintenance Flags" table row for `--prune-orphans` (line ~104): flag cell becomes `--prune-orphans [--dry-run]`; behaviour cell describes `--dry-run`, the rejection of other arguments, and the exit codes. Line ~716 ("`--prune-orphans` remains unchanged as a documented subset of `--gc`") stays true for the network gate; leave it, or append "(it gained `--dry-run` in 2.12.1, #614)". |
| `docs/guide/configuration.md` | The `--prune-orphans` row (line ~125): append `Sub-options: --dry-run (list what would be reaped, remove nothing)`, in the style of the `--gc` row. |
| `SPEC_INTROSPECTION.md` | One bullet at the top of "## Schema versioning" (above the `2.10.0` bullet): `**2.12.1 (#614):** the --prune-orphans cli_flags description names its one sub-option, --dry-run. No field added or removed, so schema_version stays 4.` (Precedent: the 2.8.0 bullet recording the `--new`/`--resume` description change.) |
| `test/run-tests.sh` | New section §270 (below). No existing section is edited. |

No generated file changes: `cli_flags` is hand-curated and not an input to
`test/regen-config-docs.sh`; no config key is added or retiered; the
`generate_user_setup()` and `_sandy_doctor_host()` heredocs are untouched. The
verifier still runs the three `--check`s (they are in the gate). No `docs/guide/`
page other than `configuration.md` mentions `--prune-orphans`. `RELEASE_NOTES.md`
is a frozen archive (its own header says so); do not touch it. `CLAUDE.md` and
`docs/DESIGN-NOTES.md` need no change (no rule or decision moves).

## 4. Interfaces

**Command line.**

```
sandy --prune-orphans [--dry-run]
```

`--prune-orphans` must still be the first argument (unchanged; it is a
`"${1:-}"` fast path like every maintenance flag). `--dry-run` may be repeated
(idempotent, as in `--gc`).

**Exit codes.**

| Case | Exit | Docker calls |
|---|---|---|
| no argument, Docker reachable (reaped, or none found) | 0 | as today |
| `--dry-run`, Docker reachable (listed, or none found) | 0 | `ps`, `network ls`, `network inspect` only |
| Docker unreachable (with or without `--dry-run`) | 1 | `docker ps` only |
| any other argument, anywhere after `--prune-orphans` (including together with `--dry-run`, before or after it) | 1 | **none** |

**Messages.**

- Unknown argument, stderr, via `error`:
  `[sandy] --prune-orphans: unrecognized argument: <arg>` (exact text after the
  prefix: `--prune-orphans: unrecognized argument: ` followed by the argument as
  given). Same shape as `--gc: unrecognized argument: $1`.
- Docker unreachable: unchanged (`--prune-orphans requires a reachable Docker
  daemon.`).
- No-argument path: unchanged stdout (`No orphaned sandy networks found.` or
  `Reaped N orphaned sandy network(s).`).
- `--dry-run` with none: stdout `No orphaned sandy networks found.` (the same line
  as the no-argument path), exit 0.
- `--dry-run` with N ≥ 1, stdout:

  ```
  Would reap N orphaned sandy network(s):
    - <name>
    - <name>
  [sandy] --dry-run: no networks removed.
  ```

  One `  - <name>` line per network, in the lister's order. The last line is
  `info "--dry-run: no networks removed."`. Tests match the fixed substrings
  `Would reap 2 orphaned sandy network(s):`, `  - <name>` lines, and
  `--dry-run: no networks removed.` with `grep -F`, not the colour codes.

**`--print-schema` `cli_flags` entry** (type stays `flag`, name unchanged):

```
"Reap orphaned sandy_* networks (dead-owner, no attached container) and exit. Sub-options: --dry-run (list what would be reaped, remove nothing)."
```

**`--help` entry** (left column unchanged; wrap at the existing column, 2-space
indent then the 21-column hanging indent the neighbours use):

```
  --prune-orphans    Reap orphaned sandy_* networks (dead-owner, no attached
                     container) and exit. Sub-options: --dry-run (list what
                     would be reaped, remove nothing)
```

**Handler shape** (illustrative, not final code):

```bash
if [[ "${1:-}" == "--prune-orphans" ]]; then
    _sandy_prune_dry_run=false
    shift
    while [ $# -gt 0 ]; do
        case "$1" in
            --dry-run) _sandy_prune_dry_run=true ;;
            *) error "--prune-orphans: unrecognized argument: $1"; exit 1 ;;
        esac
        shift
    done
    # docker reachability probe, unchanged
    if [ "$_sandy_prune_dry_run" = true ]; then
        _sandy_prune_list="$(_sandy_orphan_networks_list)"
        # count with grep -c . || true; none -> "No orphaned..." exit 0
        # else print header, "  - name" lines, info "--dry-run: ...", exit 0
    fi
    # existing before/reap/after block, unchanged
fi
```

## 5. Behaviour and edge cases

1. **Parse before Docker.** The argument loop runs before `command -v docker` /
   `docker ps`, so an unknown argument exits 1 even when Docker is unreachable
   (the argument error wins; Docker is never probed). This is what makes "removes
   nothing" hold by construction, and matches `--gc`.
2. **Reject on any unknown argument, wherever it is.** `--prune-orphans --dry-run
   --bogus` and `--prune-orphans --bogus --dry-run` both exit 1 with nothing run.
   The loop must not stop at the first recognised flag.
3. **Positional words and empty strings are unknown arguments**:
   `--prune-orphans now` → exit 1 naming `now`. `--prune-orphans ""` → exit 1
   (the message ends in an empty name; same as `--gc`, acceptable).
4. **`--yes` is rejected** (Deviations 1). So is `--workspace PATH`, which
   SPEC's `--workspace` entry already says `--prune-orphans` does not accept;
   it used to be silently ignored.
5. **Dry-run lists from one lister call.** Call `_sandy_orphan_networks_list` once
   and derive both the count and the printed names from that output, so the
   count and the list cannot disagree. Never call `_sandy_reap_orphan_networks`
   in the dry-run branch.
6. **Dry-run lists only reap-eligible networks**, i.e. exactly the lister's
   output: a live-PID network and a dead-PID network with a container attached
   (the D9 shape) are not listed. Do not print `docker network ls` output.
7. **The no-argument path is byte-identical on stdout** to today's (§69 pins the
   `Reaped N …` line). Do not add the name list to it.
8. **Unknown-argument error goes to stderr, nothing to stdout.**
9. **`_SANDY_APPROVE_PASS`** stays irrelevant: the reaper already returns early
   under it, and the dry-run branch only lists. Do not add handling.
10. **Not in scope:** `sandy --dry-run --prune-orphans` (flag not first) is not a
    `--prune-orphans` invocation at all; the same is true of `--gc` today. Leave
    it.

## 6. Tests

New section, at the end of the host sections (after §268, before `# BEGIN
SUMMARY`):

```
section "§270: --prune-orphans --dry-run lists the orphaned sandy_* networks it would reap and removes none; any other argument exits 1 naming it, before any docker call; --help and cli_flags name --dry-run (#614)"
```

Section rules (CLAUDE.md "How to write tests", PLAN.md conventions):

- Self-contained: defines its own stub and helpers (`_s270_*` names, `_S270_*`
  variables), unsets them at the end, uses no other section's state. Calls
  `_fx_schema` at its top (for criterion 4b) and reads `$_SCHEMA_CACHE`; no live
  `--print-schema`.
- Survives `set -euo pipefail` + the ERR trap: capture every exit code with
  `cmd && rc=0 || rc=$?`; `grep` that may match nothing gets `|| true` or runs
  inside `check`.
- Runs sandy as `env -u _SANDY_APPROVE_PASS -u SANDY_VERBOSE PATH="$_S270_BIN:$PATH"
  SANDY_HOME="$_S270_HOME" bash "$SCRIPT" --prune-orphans …` with stdin
  `</dev/null`, capturing stdout and stderr separately (two temp files), so a
  check can say which stream a line is on. `_S270_HOME` is a fresh `mktemp -d`.
- BSD-safe: `grep -F`, `grep -c`, `awk` with `index`, `wc -l | tr -d ' '`; no
  `timeout`, no `sed -i`.

**The fake** (lives in the section, written with a quoted heredoc to
`$_S270_BIN/docker`, 3.2-safe bash): a stateful stub modelled on §69's.

- Appends every invocation as one line `docker <args>` to `$_S270_LOG`.
- `ps`: exits `$_S270_PS_RC` (default 0; 1 simulates an unreachable daemon).
- `network ls`: prints four names, minus any already in `$_S270_RM`:
  `sandy_net_2147483646` (dead PID, unattached: orphan),
  `sandy_egress_2147483645` (dead PID, unattached: orphan),
  `sandy_egress_<live pid>` (the section process's `$$`: live, not an orphan),
  `sandy_sidecar_2147483647` (dead PID, container attached: not an orphan).
- `network inspect …`: for each `sandy_*` argument prints `name|` or, for
  `sandy_sidecar_*`, `name|livecontainer`.
- `network rm NAME`: appends NAME to `$_S270_RM`.
- Anything else: exit 0 (and it is logged, which the read-only check catches).

A helper `_s270_run <case> args…` resets the two logs, runs sandy, stores rc,
stdout and stderr per case. A helper `_s270_mutating <log>` prints every log line
that is not `docker ps`, `docker network ls …` or `docker network inspect …`
(awk `index($0,…)==1` tests), so "no mutating docker call" is asserted as an
allow-list, not as "no rm".

All proofs below run the **real `sandy` script** against the **fake docker**. None
runs against a real Docker daemon (not available here, and forbidden).

### Criterion → checks

**A1. Under `--dry-run`, with orphaned networks present, no `docker network rm`
runs, the networks that would be reaped are listed, exit 0.** (fake docker)

- `§270(1a) --prune-orphans --dry-run exits 0`
- `§270(1b) the lister ran: the docker log has a network ls and a network inspect
  naming the two dead-PID candidates` (guards against a vacuous pass where the
  stub was never reached)
- `§270(1c) no docker call other than ps / network ls / network inspect was made
  (no network rm), and the rm record is empty`
- `§270(1d) stdout lists exactly the two orphans as "  - <name>" lines under
  "Would reap 2 orphaned sandy network(s):"`: assert both names present and the
  count of `  - ` lines is 2
- `§270(1e) stdout lists neither the live-PID network nor the container-attached
  one`
- `§270(1f) stdout says "--dry-run: no networks removed." and has no "Reaped"
  line`
- `§270(1g) a second --dry-run run on the same fixture lists the same two
  networks` (nothing changed state between runs)

**A2. Without `--dry-run`, the same fixture is reaped as before.** (fake docker)

- `§270(2a) --prune-orphans exits 0 and prints "Reaped 2 orphaned sandy
  network(s)."`
- `§270(2b) network rm ran for exactly the two orphans, each once, and for
  nothing else` (compare the sorted rm record with the sorted expected pair)
- §69 (unchanged) keeps proving the one-orphan fixture and the docker-absent exit 1.

**A3. An unknown argument exits 1, names the argument, and removes nothing.**
(fake docker)

Cases, each run on the four-network fixture: `--bogus`; `--dry-run --bogus`;
`--bogus --dry-run`; `--yes`; `--workspace /tmp`; `now` (positional).

- `§270(3a) each exits 1`
- `§270(3b) each prints "--prune-orphans: unrecognized argument: <that arg>" on
  stderr` (for `--workspace /tmp` the named argument is `--workspace`)
- `§270(3c) each made no docker call at all (empty log) and the rm record is
  empty`
- `§270(3d) each printed nothing on stdout`

**A4. `--help` and `--print-schema` `cli_flags` describe `--dry-run` for
`--prune-orphans`.** (real script, no docker needed)

- `§270(4a) the --help entry for --prune-orphans names --dry-run`: run `bash
  "$SCRIPT" --help`, slice from the line starting `  --prune-orphans` up to (not
  including) the next line matching `^  -` or a blank line (awk, one line), and
  assert it contains `--dry-run`. Also assert the slice is non-empty (so a moved
  entry fails instead of passing vacuously).
- `§270(4b) the cli_flags entry named --prune-orphans has a description naming
  --dry-run`: python over `$_SCHEMA_CACHE` via a quoted heredoc script, selecting
  the object by `name` (not by neighbours; §88b).
- `§270(4c) neither text offers --yes for --prune-orphans` (the slice and the
  description do not contain `--yes`): keeps docs and parser in agreement.

**Criteria added by this plan.**

- **A5. Dry-run with Docker unreachable exits 1 and lists nothing.** (fake docker
  with `ps` exiting 1)
  - `§270(5) --prune-orphans --dry-run with docker ps failing exits 1, names the
    daemon requirement on stderr, and the log holds only docker ps`
- **A6. Dry-run with no orphans says so and exits 0.** (fake docker whose `network
  ls` prints only the live-PID and attached networks; drive it with an env flag
  the stub reads, e.g. `_S270_NO_ORPHANS=1`)
  - `§270(6) --prune-orphans --dry-run with no orphans prints "No orphaned sandy
    networks found.", exits 0, and makes no mutating docker call`

Section ends with `rm -rf` of its temp dirs, `unset -f _s270_*`, `unset` of its
`_S270_*` variables, and `echo ""`.

## 7. Verification

```sh
cd <step worktree or branch checkout>
bash test/run-tests.sh --only host --sections '270,69,91,89'   # the step's section, the existing prune checks, cli_flags/--help lockstep, portability lint
test/regen-config-docs.sh --check && test/regen-template.sh --check && test/regen-doctor.sh --check
bash test/lint-bash32.sh
bash test/run-tests.sh --host-only    # the gate, once, at the end
```

Read the code too: `sed -n '/^if \[\[ "\${1:-}" == "--prune-orphans" \]\]; then/,/^fi$/p' sandy`
and confirm the argument loop comes before the docker probe and the dry-run
branch never calls `_sandy_reap_orphan_networks`.

Mutations, each on a copy of the tree in the scratch directory (never this
checkout), running `--sections 270` against the copy, each expected to fail at
least the named checks:

| Mutation | Must fail |
|---|---|
| Delete the dry-run branch (the `--dry-run` case still sets the variable) | 1c, 1f |
| In the dry-run branch, call `_sandy_reap_orphan_networks` after printing | 1c, 1g |
| Print `docker network ls` names instead of the lister's | 1d, 1e |
| Remove the `*)` reject case (unknown arguments ignored) | 3a, 3b, 3d (and 3c via the reap) |
| Make the loop `break` after the first recognised flag | 3a for `--dry-run --bogus` |
| Move the argument loop below the docker probe | 3c |
| Accept `--yes` as a no-op | 3a/3b for `--yes` |
| Revert the `--help` text | 4a |
| Revert the `cli_flags` description | 4b |
| Swap the dry-run's `exit 0` for falling through to the reap | 1c, 1f, 1g |

Also confirm the probe ran: in a passing run, `§270(1b)` passing and the section's
check count (in `.test_output/host-section-times.json` / host.log) being the
expected number, not zero.

## 8. Deviations

1. **`--yes` is rejected, not accepted.** The brief and issue name only
   `--dry-run` and "unknown arguments". `--gc` and `--stop-all` accept `--yes`
   because they prompt; `--prune-orphans` never prompts, so accepting `--yes`
   would be a silent no-op, which CLAUDE.md's "fail loudly" rule argues against,
   and it would advertise a sub-option that does nothing. Options: (a) reject it
   (planned); (b) accept it as a no-op for symmetry with `--gc` scripts. The only
   known consumer (sandy-ui) passes no argument, so (a) breaks nothing known.
   This is a design choice within the step, not an operator decision; flagged so
   the operator can overrule it.
2. **Rejecting previously ignored arguments is a behaviour change** for anyone
   who passed a stray argument. It is what the brief and the issue ask for, and a
   bug-fix in a patch release (D8: 2.12.1). No deprecation entry is needed: no
   documented behaviour is removed (SPEC never said extra arguments were
   accepted, and the `--workspace` entry already says `--prune-orphans` does not
   take it).
3. Added criteria A5 and A6 and the read-only allow-list form of A1, beyond the
   brief.

## 9. Out of scope

- Accepting maintenance sub-flags before the maintenance flag
  (`sandy --dry-run --prune-orphans`), for this or any other maintenance command.
- Any change to the orphan predicate, the shared lister/reaper, `--gc`, or the
  launch-time reaper.
- Listing names on the no-argument path or adding a confirmation prompt.
- A machine-readable (`--json`) form of the dry-run plan.
- Any other step's work (umask modes, credentials refusal, etc.).

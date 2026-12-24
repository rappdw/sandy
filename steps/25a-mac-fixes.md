# Step 25a: fixes for the two macOS failures of the 2.16.0 candidate (87b36ed)

A fix to merged steps 20-25, not a PLAN step. PLAN.md and COUNT.jsonl are untouched.

## Findings

Mac run of the host suite on `build` at 87b36ed, two failures:

- `§296(3b)`: variant `b` records the start as `p1`, the Linux /proc format. Without
  /proc (macOS) `_sandy_pid_start` returns `e<secs>`, and `_sandy_pid_alive` treats a
  record in the other format as alive on purpose (fail safe), so sandy waits. This is a
  test bug; variant `c` (`e1` with `_SANDY_PROC_FORCE_PS=1`) covers the macOS path and
  passed there. sandy is unchanged here.
- `§256(a)/(e)`: counted 373 on the Mac against a budget of 370. Measured on this Linux
  box by running `--only host --sections 256` on a copy of v2.15.1 (46b0875) and on a
  copy of 87b36ed, with the section's DEBUG trap and shims also logging
  `$BASH_COMMAND` / the command line per pid: §256(a) 328 -> 334, §256(e) 359 -> 365.
  The 6 extra processes per counted launch are exactly (pids in the new log and not in
  the old, matched by command):
  - 2 x `( set -C; printf ... > owner )` subshells: `_sandy_image_lock` writes its owner
    file in a subshell, once for the base lock and once for the agent lock;
  - 2 x `mkdir` of `build-locks/.sandy-base.lock` and `.sandy-codex.lock`;
  - 2 x `rm -rf` of the same two lock directories in `_sandy_image_unlock`.
  The stubbed launch runs two build phases (base, agent) that find the image stale and
  are held back by `_sandy_build_allowed`, so it takes and releases two image locks;
  v2.15.1 took none. Nothing else on the launch path is new: `_sandy_self_start` forks
  `ps` once on the macOS path, but v2.15.1 already did (checked with
  `_SANDY_PROC_FORCE_PS=1` on both: 361 old, 363 new after this fix, 365 before it).
  `_sandy_build_report`, `_sandy_build_gen_read/_write` and `_sandy_image_built_meanwhile`
  use builtins only on this path.

## Changes

- `sandy`, `_sandy_image_lock`: the owner file is written in the launch's own shell with
  noclobber switched on and restored as the caller had it (the way `_sandy_hold_lock`
  does), not in a `( set -C; ... )` subshell. Same file, same content, same failure
  branch (the directory is not removed when the write fails). Saves 2 processes per
  launch that takes both image locks.
- `test/run-tests.sh`, `§296(3b)`: runs only where `/proc/<pid>/stat` is readable;
  elsewhere it calls `skip` with the reason, so the host group reports partial.
- `test/run-tests.sh`, new `§296(3e)`: runs `_sandy_image_lock` as defined in `sandy`
  (helpers stubbed) with noclobber off and on in the caller, and checks that it is back
  as it was and the owner file holds the pid and the start.

## Remaining

The other 4 (`mkdir` and `rm -rf`, once per lock) are the lock itself: the lock is a
directory and bash has no builtin to create or remove one. Removing them needs a
different lock (a file, or no lock on a held-back phase), which changes behaviour and
the `build-locks/` layout the §296 checks and SPECIFICATION describe. After this fix:
§256(a) 332 (v2.15.1: 328), §256(e) 363 (359). Budgets: 350 unchanged, macOS 370 -> 385 (operator decision, below).
- `test/run-tests.sh`, §256: `_S256_BUDGET_MAC` 370 -> 385, and `370` -> `385` in the section title; the budget comment records the measured counts and the reason. This is the operator's decision (see Operator answers). `_S256_BUDGET` and every check are unchanged.

## Tests

- `§296(3b)` still runs and passes on Linux (host group: 0 skips).
- `§296(3e)` new.
- `§256(a)`, `§256(e)`, `§296` run by `--sections 256,296`, then the full gate.

## Mutations (scratch copies outside the repository)

- `§296(3b)` gate forced to "no /proc": 3b is skipped with the reason and the group
  reports 1 skip (the run in that copy lacked docs, so §296(9) failed there; unrelated).
- `_sandy_image_lock` without the noclobber restore: `§296(3e)` fails.
- The subshell put back: §256(a)/(e) count 334/365 again. That is still under both
  budgets, so §256 does not fail for these two processes alone; it stays a ratchet for
  loops (p2).

## Operator answers (2026-12-24)

- **§256(e) macOS budget:** raise `_S256_BUDGET_MAC` from 370 to **385**. `_S256_BUDGET` (Linux, 350) is unchanged. The comment above the budgets records the measured counts and the reason: the stubbed reference launch reaches two held-back build phases, and each takes step 20's directory lock (one `mkdir`, one `rm -rf`). A launch whose images are current takes no lock. No other §256 edit, and no behaviour change for the 4 remaining processes.

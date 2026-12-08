# Step 04a: macOS: a path spelled through `/System/Volumes/Data` is judged as the directory it is (#637)

Closes #637 (`Fixes #637`).

**Can be done as briefed.** No operator decision changes: no row of the PLAN.md
Decisions table, no security invariant or compatibility rule in `CLAUDE.md`, no
record under `decisions/`, no new dependency, no new key or flag, no dropped
criterion. §269 is the section number D7 reserves for this work. The operator
should still see four things (details in section 8):

1. **Six existing sections need their function lists extended** (§130, §238, §239,
   §251, §261, §268), and §268(16pre)'s count goes from 10 to 11. Each one copies
   sandy functions into a harness, and those functions now call
   `_sandy_firmlink_fold`. Measured on a scratch merge: §261(y) fails outright
   (`_sandy_firmlink_fold: command not found`). §238, §239, §251 and §268 print the
   same error 78 times and pass anyway. The edits only add the function to each
   list. No assertion changes. The brief does not name these sections.
2. **Existing data-volume sandboxes are orphaned, and the launch now says so.** A
   workspace that a user entered through `/System/Volumes/Data` before 2.12.1 has its
   sandbox, approvals and gitdir holds recorded under that spelling. After the fold
   it gets a fresh sandbox. This is the same kind of change as the earlier `pwd -P`
   case-fold. Sandy's existing "sibling sandbox" warning is extended (my addition) so
   that the launch names the old sandbox instead of switching silently. I do not
   read this as a break of the sandbox forward-compat rule, since the sandbox format
   and `SANDY_SANDBOX_MIN_COMPAT` are untouched. It is still a visible change for
   such users, so it is listed here.
3. **The brief says "rebased onto `main`".** The loop integrates on `build`, and the
   step branch is cut from `build` (which holds main plus steps 01 to 04). The
   plan cherry-picks the two branch commits onto the step branch instead.
4. **Optional, operator's call:** `CLAUDE.md`'s security invariants could gain a
   line: "a physical path compared with `$HOME`, `$SANDY_HOME` or the workspace goes
   through `_sandy_firmlink_fold` (or `_sandy_phys_dir`)". That would be an operator
   decision, so this step does not add it. The rule goes into `docs/DESIGN-NOTES.md`
   and the code comment. Recommendation: add the line when promoting `build`, or
   leave it out. Nothing in this step depends on it.

**macOS is unverified here.** This machine and CI are Linux. Every criterion has a
Linux check driven through seams (section 6), and §269(b) runs against the real
firmlink only on macOS. The operator's Mac run of the host suite is what proves
§269(b).

## 1. Outcome

On macOS, `/System/Volumes/Data/Users/me` and `/Users/me` are one directory. Sandy
now treats them as one everywhere it compares a path with `$HOME`, `$SANDY_HOME` or
the workspace:

- **One normalization.** `_sandy_firmlink_fold VAR` rewrites a path that begins
  `/System/Volumes/Data/` to its system-volume spelling. It does so only when some
  leading part of the remainder is the same directory (device and inode, `-ef`) at
  both spellings. It is a no-op off Darwin. It runs inside the shared physical-path
  helper `_sandy_phys_dir`, at every inline `cd … && pwd -P` that resolves a
  workspace, at every `readlink -f` the symlink check judges, on an absolute
  `core.hooksPath`, and once at startup on `$HOME` and `$SANDY_HOME`.
- **One identity primitive.** `_sandy_same_dir` (#642's, the `-ef` test) is the only
  definition. The fold decides with it, and so do #642's identity walks
  (`_sandy_ancestor_is`). The two judgments in `_sandy_guarded_judge` therefore
  agree: the identity walk catches any alias (case, firmlink, bind mount), and the
  fold makes the spelling judgment see the firmlink too. No normalization is added
  inside `_sandy_guarded_rel` or `_sandy_guarded_judge`.
- **Effects:**
  - A gitdir spelled through the data volume that is or holds `$HOME`, or is, lies
    in or holds `$SANDY_HOME`, gets the hard `home`/`sandy` refusal.
  - A link whose target is spelled that way is classed like its plain spelling. A
    link into `$SANDY_HOME` is #209's refusal, and a link into `$HOME` is judged as
    one.
  - A workspace entered through the firmlink gets the same slug, sandbox, container
    path and approvals as its plain spelling. A launch that finds a sandbox recorded
    under the old spelling names it.
  - A data-volume path with no system-volume twin is left as it is.

The work starts from branch `fix/macos-firmlink-paths` (`7276c0a`, `8a2d448`),
cherry-picked onto the step branch and reconciled with #642 (`e656497`). §269 is
rebuilt for the code as it now stands.

## 2. Findings

### What exists

- **The branch** (`git diff a1545e9 8a2d448`) adds `_sandy_firmlink_fold`, the
  constant `_SANDY_FIRMLINK_DATA=/System/Volumes/Data`, a one-line
  `_sandy_same_dir() { [ "$1" -ef "$2" ]; }`, the startup folds of `HOME` and
  `SANDY_HOME` (just below `OS="$(uname -s)"`), and about 40 call sites. It also adds
  §269, SPECIFICATION D.8 plus edits to §3 (sandbox naming), E.8 rule 3, E.9 (d) and
  the screenshot validation, a DESIGN-NOTES subsection, and a paragraph in
  `docs/guide/security.md`.
- **#642 on `build`** (`sandy` ~3394–3520) adds `_sandy_phys_dir`'s neighbours:
  - `_sandy_guarded_rel`, which compares spellings.
  - `_sandy_same_dir`, multi-line, documented as "a function so that a test can
    stand in for the filesystem". It sits at ~3425.
  - `_sandy_ancestor_is`, `_sandy_account_home`, `_sandy_guarded_judge` and
    `_sandy_workspace_judge`.

  `_sandy_gitdir_judge` already calls `_sandy_guarded_judge` (~3855). So on
  `build` the gitdir gate **already refuses a firmlink spelling of `$HOME` or
  `$SANDY_HOME` by identity**, on every OS. Acceptance criterion 1 holds on
  `build` today, through #642's walk. The fold adds the agreeing spelling
  judgment. The symlink gate, the slug, hooksPath, `.gstack` and the screenshot
  check have no identity judgment, so for them the fold is the only fix.
- `grep -c 'System/Volumes' sandy` on `build` is 0. §268(16k) already runs the
  launcher on macOS with `--workspace /System/Volumes/Data$HOME` and expects the
  #636 refusal.

### Merge, measured (`git merge-tree --write-tree HEAD origin/fix/macos-firmlink-paths`)

- Conflicts arise in three files:
  - `sandy` has two hunks: `--rsync` ~10434 and `--provision` ~13141. Both sides
    insert lines after the same `pwd -P`. Resolve both the same way: **fold first,
    then judge**, as `_sandy_firmlink_fold _rsy_wd` followed by #642's
    `_sandy_workspace_judge "$_rsy_wd"` block, and likewise for `_pv_wd`. The
    refusal then names the system-volume spelling, and the slug below matches it.
  - `SPECIFICATION.md` E.8 rule 3 conflicts. Keep #642's text, which already says
    the rule is judged "by the identity of the directories … so a case-variant or
    firmlink spelling … still gets this verdict". Add one clause: on macOS,
    `_sandy_phys_dir` also folds a `/System/Volumes/Data` spelling (D.8), so the
    spelling judgment agrees.
  - `test/run-tests.sh` conflicts only by position. Put §269 between the end of §268
    and `section "§270`.
- Everything else auto-merges. The other fold sites land where the branch put them,
  including the main launch (fold right after the `WORK_DIR=… pwd -P` block, before
  the #636 judge), `--approvals` (fold before judge) and `--rsync-from` (fold before
  judge).
- **The auto-merge leaves `_sandy_same_dir` defined twice:** the branch's one-liner
  at ~423 and #642's multi-line one at ~3479. This breaks tests, as measured:
  §268(16pre) and §130 extract functions with `sed -n '/^_sandy_same_dir() {/,/^}$/p'`,
  and a one-line definition opens a range that runs on to the next `^}$`. With the
  merge unfixed, §268(16pre) fails. Fix it by keeping **only** #642's multi-line
  definition with its comment, moved up to replace the one-liner, above
  `_sandy_firmlink_fold`. It must be defined before the startup
  `_sandy_firmlink_fold HOME` runs. Measured: after that move, §268 passes in full.

### Harnesses that copy folded functions (measured)

The scratch merge, with `_sandy_same_dir` fixed, was run with
`--sections 108,109,129,130,162,182,214,238,239,245,248,251,256,259,261,268,89`:

- **§261(y) fails.** Its `fns.sh` extracts `_sandy_hold_key`, and the call to the
  undefined fold made the check fail.
- **§238 (5×), §239 (1×), §251 (2×) and §268 (69×)** print
  `_sandy_firmlink_fold: command not found` and pass anyway. The 127 is ignored
  because the fold is never the last command of a tested `&&` chain.
- **§130 passes.** It sources its harness with `>/dev/null 2>&1`, which hides the
  error. It extracts `_sandy_phys_dir`, `_sandy_ws_physical`,
  `_sandy_symlink_classify` and `_sandy_symlink_resolve`, which all call the fold.
- The other sections listed pass, and §256 (the process budget) passes, because the
  fold spawns no process.

So each of those six sections must also extract `_sandy_firmlink_fold`. The full host
gate's `host.log` must then contain no `_sandy_firmlink_fold: command not found`.

### The branch's §269 against `build` (measured)

With the branch's §269 unchanged, (2a)–(2g) fail with
`_sandy_guarded_judge: command not found`, because `_sandy_gitdir_judge` now calls
#642's judge. Extending the list (`_sandy_guarded_rel _sandy_ancestor_is
_sandy_account_home _sandy_guarded_judge`) fixes the extraction. Two more things
change:

- **The seam must be symmetric.** The branch's stand-in `_sandy_same_dir` answers
  only `(data spelling, plain)`, but the real `-ef` is symmetric, and #642's walk
  calls it as `(plain ancestor, P)`. With an asymmetric seam the identity walk
  never fires, so the test would model a filesystem that cannot exist.
- **(2f) flips.** It said "off macOS the data spelling is pending, so the fold made
  (2b) refuse". With a faithful seam, #642's identity walk refuses on Linux too. The
  section therefore proves each guard on its own (section 6, §269(2)).

### Behaviour that cannot be checked here

Three things need macOS:

- that `pwd -P`, `cd -P` and `readlink -f` keep a `/System/Volumes/Data` spelling;
- that `[ /System/Volumes/Data/Users -ef /Users ]` is true;
- that `/System/Volumes/Data/usr` and `/usr` are different directories, while
  `/System/Volumes/Data/usr/local` and `/usr/local` are the same.

These come from the branch's design notes and from Apple's firmlink layout
(`/usr/share/firmlinks`). They are carried as unverified, and §269(b) checks the
first two on the operator's Mac. The fold does not depend on the firmlink list: it
walks prefixes, and at each one it continues when the two spellings are different
directories. So `usr` → `usr/local` works whichever of them is firmlinked.

### Dead ends

- **Do not fold `GITDIR_HOST`**, or `GITDIR_CONTAINER` (~26803, ~26825). The
  container reads the `.git` file's text, so the gitdir must be mounted at the
  path that text spells. The same goes for a symlink's container path: it stays
  the link's own text, which the branch's §269(3b) asserts.
- **Do not emulate the firmlink with a symlink at the workspace.** `pwd -P` resolves
  a symlink, so the fold never sees a data-volume spelling and the check passes
  vacuously. Only the `_sandy_same_dir` seam, with two real directories, models
  "same inode, spelling kept". The branch's §269(1) may use a symlink because it
  calls the fold directly, with no `pwd -P` in between.
- **Do not add an environment override for `_SANDY_FIRMLINK_DATA`.** Tests that run
  the whole launcher use a modified copy of `sandy` (precedent: §249, §256, §268
  "older"). Keep the top-level assignment unconditional.
- **Do not convert the inline `cd … && pwd -P` sites to `_sandy_phys_dir`** in this
  step. That is a refactor across about 15 commands. The fold call next to each
  site is what the branch did, and it is the smaller change.

## 3. Files

| File | Change |
|---|---|
| `sandy` | Cherry-pick `7276c0a` and `8a2d448`, then resolve the two conflicts (fold, then judge). Keep the single multi-line `_sandy_same_dir` (#642's comment, extended with one sentence on the fold) above `_sandy_firmlink_fold`, and delete the one-liner and the duplicate at ~3425. Make the fold read `${_SANDY_FIRMLINK_DATA:-/System/Volumes/Data}` inside the function, so a harness that copies only the function still works (the top-level assignment stays). Fold `_sib_ws` in the sibling-sandbox scan (~21630, "Detect sibling sandboxes"), and reword its third warning line (section 4). |
| `test/run-tests.sh` | Add **§269**, rebuilt from the branch's section (section 6). Add `_sandy_firmlink_fold` to the extraction lists of §130 (both the `gitblk.sh` and the `scan.sh` loops), §238, §239, §251, §261 (`fns.sh`) and §268 (`judge.sh`), and change §268(16pre)'s count from 10 to 11, with a `grep -q "^_sandy_firmlink_fold() {"` added beside the others. No other existing check changes. |
| `SPECIFICATION.md` | Take the branch's edits: §3 sandbox naming `<HASH>` (≈ line 293), D.8 (new, after D.7), E.8 rule 3 (merged as above), E.9 (d), and screenshot validation. In D.8, add the #642 reconciliation paragraph, the sibling-warning transition, and the `--print-state` note (section 4). In §4 "Workspaces sandy refuses", amend the **Spelling** bullet: "`_sandy_phys_dir` also folds a macOS `/System/Volumes/Data` spelling (D.8)". |
| `SPEC_INTROSPECTION.md` | One sentence under the `workspace_path` note (≈ line 531): on macOS, `sandy_home` and a `workspace_path` written by 2.12.1 or later are in the system-volume spelling, and an older record may hold the `/System/Volumes/Data` one. This changes a value only, not the schema, so `schema_version` stays `4`. |
| `docs/DESIGN-NOTES.md` | Take the branch's subsection "macOS firmlinks: one directory, two spellings (2.12.1)". Drop its exact §256 numbers (323/355), which were measured on an older tree: say "no process" instead. Add a bullet: **"Fold and identity, not two normalizations"**, explaining why the fold sits in `_sandy_phys_dir` and #642's `-ef` walks stay as the second judgment, both deciding through `_sandy_same_dir`. Add a bullet with the rule for new code: a new site that produces a physical path to compare with `$HOME`, `$SANDY_HOME` or the workspace folds it (or uses `_sandy_phys_dir`), and a path a container resolves (a link's text, the `.git` file's gitdir) is never folded. |
| `docs/guide/security.md` | The branch's paragraph "One directory, two spellings on macOS (2.12.1)". Add: a launch names a sandbox an earlier sandy made under the other spelling. |
| `docs/guide/troubleshooting.md` | No change needed. Its #636 text already names the `/System/Volumes/Data` spelling. |

No generated file changes. No key, flag or schema entry is added, so
`regen-config-docs.sh`, `regen-template.sh` and `regen-doctor.sh` need not be run,
though their `--check` still runs in the gate. Nothing under `.claude/` or `.github/`
is touched.

## 4. Interfaces

```bash
# sandy, just below OS="$(uname -s)":
_SANDY_FIRMLINK_DATA=/System/Volumes/Data      # unconditional

# Whether directories $1 and $2 are the same directory (device and inode, so
# whatever spells them: a case-folded name, a macOS firmlink, a bind mount).
# A function so that a test can stand in for the filesystem. The firmlink fold
# and the #636 identity walks both decide with it. ONE definition, multi-line
# (test harnesses extract it with a sed range ending at ^}$).
_sandy_same_dir() {   # $1 $2 = directories
    [ "$1" -ef "$2" ]
}

# $1 = NAME of a variable holding an absolute path. Rewrites it in place; always
# returns 0. No process (string tests, [ -d ], [ -ef ] via _sandy_same_dir).
_sandy_firmlink_fold() { … }      # body as on the branch, with
                                  # local _ff_d="${_SANDY_FIRMLINK_DATA:-/System/Volumes/Data}"

_sandy_firmlink_fold HOME
_sandy_firmlink_fold SANDY_HOME
```

The fold's rule, which the branch already implements:

1. `${OS:-}` is not `Darwin`: unchanged.
2. The path does not match `"$_ff_d"/?*`: unchanged. That covers the root itself,
   `$_ff_d/`, and a sibling such as `${_ff_d}x/...`.
3. The remainder has an empty, `.` or `..` component: unchanged.
4. Walk the remainder's components, building `/R` one component at a time. Stop
   (unchanged) at the first `$_ff_d/R` that is not a directory. If
   `_sandy_same_dir "$_ff_d/R" "/R"`, set the variable to the path with the
   `$_ff_d` prefix dropped, and stop. The tail need not exist.
5. No leading part matched: unchanged.

`_sandy_phys_dir DIR VAR` keeps its signature. After `pwd -P` and the `//` strip,
it folds. Its comment says so.

**Sibling-sandbox warning** (the launch, "Detect sibling sandboxes"). Before
comparing `_sib_ws` with `$WORK_DIR`, fold it (`[ -z "$_sib_ws" ] ||
_sandy_firmlink_fold _sib_ws`). The third warning line changes from

    Sandy now canonicalizes the workspace path (pwd -P) to fold case-collisions
    on case-insensitive filesystems, but pre-existing duplicates won't auto-merge.

to

    Sandy now canonicalizes the workspace path (pwd -P, and on macOS the
    /System/Volumes/Data spelling), but pre-existing duplicates won't auto-merge.

These are two `warn` lines, as now. The other lines do not change. No test asserts
the old text (checked: `grep` of `test/` and the docs finds none).

**No new exit codes, keys, flags or messages beyond that line.** The existing
refusals and the #209 warning are unchanged. They now fire for the data-volume
spelling, and their messages name the folded (system-volume) path.

## 5. Behaviour and edge cases

- **Order at each workspace site: `pwd -P`, then the `//` strip where present, then
  the fold, then #636's judge, then the slug.** The judge would refuse either
  spelling by identity. Folding first makes the message, the
  `--remove-sandbox --workspace` hint and the slug all use one spelling.
- **`$HOME` and `$SANDY_HOME` are folded once, at startup**, before any comparison,
  and they are exported folded to every child process. `pwd -P` of a path entered
  through the system spelling keeps that spelling. So paths derived from the folded
  values (sandbox dirs, `--remove-sandbox`'s containment asserts,
  `_sandy_fm_canonical`, `_sandy_path_identity`) need no fold of their own.
- **What gets folded is what a repository or a user can spell.** That covers link
  targets (`readlink -f`), the gitdir a `.git` file names (through
  `_sandy_phys_dir`), an absolute `core.hooksPath`, a typed workspace or
  `SANDY_SCREENSHOT_DIR`, and a recorded `workspace_path`.
- **What a container resolves is never folded:** a link's own text (its container
  path), `GITDIR_HOST` and `GITDIR_CONTAINER`, and `WORK_DIR_LOGICAL` (the typed
  spelling, which is forensic only).
- **A data-volume path that is not the same directory as its plain spelling is left
  alone, not refused.** It has no other spelling, so comparing it as spelled is
  already right (the branch's D.8 reasoning).
- **The gitdir "inside the workspace" verdict (E.8 rule 2) stays a spelling test of
  `_sandy_gitdir_host`.** An in-workspace gitdir spelled through the data volume
  falls through to the identity and submodule checks, then to the approval prompt.
  That is fail-safe, and the E.8 rule is unchanged. It is recorded in the audit as
  consistency-only.
- **`--rsync`/`--rsync-from`, other host:** the remote probe is POSIX `sh` and is not
  folded. A remote workspace spelled through the data volume gets that spelling's
  slug there. #642's remote `_rsy_guard` already refuses a remote home or
  `$SANDY_HOME` alias by identity, so only consistency is lost. This is out of
  scope (section 9).
- **Transition.**
  - A sandbox recorded under the data spelling is not found under the folded one.
    The launch's sibling warning names it, through the folded `workspace_path`.
    Remove it with `--remove-sandbox --sandbox NAME`.
  - Approvals keyed on the data spelling's hash ask again, which is fail-safe.
  - A gitdir hold recorded under the data spelling is not matched. It is pruned
    once its container is gone, as before.
- **`--print-state` reports `sandy_home` folded** when the user's `SANDY_HOME` is
  data-spelled. Only the value changes. No field is removed, so `schema_version`
  does not change.
- **Bash and portability.** The fold uses `${!1}` and `printf -v`, which need bash
  5. Bash 5 is fine everywhere outside the bash-3.2 guard, and the fold sits below
  it. It runs no external command, so the GNU-versus-BSD-userland question does not
  arise. `test/lint-bash32.sh` (§89) must stay clean.
- **No process.** The fold is string work plus `[ -d ]` and `[ -ef ]`. A launch's
  process count (§256) must not change.

## 6. Tests

New section **§269** (D7). Its title follows the branch's, extended to say the
workspace gets one sandbox under either spelling. It survives `set -euo pipefail`
and the ERR trap, unsets `SANDY_*` in every subshell that runs sandy, and leaves
nothing behind (`rm -rf` of its temp dir, `unset -f`/`unset` at the end, and
`_a6_done` if it launches). It calls `_fx_a6` at the top, since part (5) launches.

### Fakes and where they live (all inside §269)

- **The unit seam (`seam.sh`).** These are sandy's own functions, extracted with
  `_s269_fn` (a range awk that handles one-liners). The list is the branch's 23
  functions plus `_sandy_guarded_rel _sandy_ancestor_is _sandy_account_home
  _sandy_guarded_judge`, and §269(pre) checks the new count. The seam sets
  `OS=Darwin` and points `_SANDY_FIRMLINK_DATA` at `$T/svd`. It replaces
  `_sandy_same_dir` with `[ "$1" -ef "$2" ] && return 0`, plus a **symmetric** list
  of alias pairs: `$T/svd$T/home`≡`$T/home` and `$T/svd$T/sh`≡`$T/sh`, in both
  orders. It also stubs `_sandy_account_home` to set `""`, so the real account home
  stays out of the fixture. Fake: the firmlink identity, which Linux cannot produce
  without root. Real: every judging function.
- **The launcher seam (`s269-sandy`).** This is a copy of `sandy` in `$_A6_DIR`
  with exactly three edits, each counted to be exactly 1 in §269(5pre):
  1. `^_SANDY_FIRMLINK_DATA=.*` becomes `_SANDY_FIRMLINK_DATA=$_A6_DIR/svd`.
  2. The fold's `[ "${OS:-}" = Darwin ] || return 0` line is deleted.
  3. `_sandy_same_dir`'s body `[ "$1" -ef "$2" ]` becomes `-ef`, or else the pair
     is one of `$_A6_DIR/svd$P`≡`$P` (either order). `P` is each of the case's
     `ws` and `sh` and the second case's `ws`.

  A **control copy** applies edits 1 and 3 but not 2, so the real OS guard is kept.
  It runs through `_a6_launch` with `_A6_SCRIPT` swapped and restored (as §268
  "older" does). The data-volume twins are real directories made with
  `mkdir -p "$_A6_DIR/svd$_A6_DIR/<case>/ws"`. Fake: the firmlink identity, and the
  OS guard is removed. Real: the launcher, `pwd -P`, every fold site on the path,
  the slug, the #636 judge, the container-path mapping and the sibling scan.
- **`(1)`**, the branch's fold-only fixture: a symlink stands in for the firmlink
  under sandy's real `-ef`. This is valid only because nothing calls `pwd -P`
  there.

### Checks

| Check | Proves | Against |
|---|---|---|
| §269(pre) | 27 functions and the constant line extracted, `bash -n` clean, the constant is `/System/Volumes/Data` | real source |
| §269(1a) | a data-volume path whose leading part is the same directory is rewritten to the plain spelling: existing path, path with a non-existent tail, and the leading part itself | real fold, symlink stand-in |
| §269(1b) | a data-volume path that is a different directory is left as it is | real fold |
| §269(1c) | untouched: the plain spelling, a sibling `svdx/...`, the root, the root with a trailing `/`, a `..` component | real fold |
| §269(1d) | with `OS=Linux` the same aliased path is unchanged | real fold |
| §269(1e) **new** | copied **alone** (no constant line), with `OS=Darwin` and `set -u`, the fold neither errors nor changes `/tmp/x` (the in-function default) | real fold |
| §269(1f) **new** | `_sandy_phys_dir "$T/svd$T/home" v` gives `$T/home` under `OS=Darwin` and `$T/svd$T/home` under `OS=Linux` | real helper, seam |
| §269(2a) | control: plain `$HOME` gitdir → `home` (the probe ran) | seam |
| §269(2b) | gitdir `/…svd$HOME` → `home`, not `pending` (both guards live) | seam |
| §269(2c) | `/…svd$SANDY_HOME` and a gitdir inside it → `sandy` | seam |
| §269(2d) | `/…svd$T/other`, with no twin → `pending` (left alone) | seam |
| §269(2e) | `$HOME` and `$SANDY_HOME` themselves data-spelled: the plain gitdir is still `home` / `sandy` | seam |
| §269(2f) **rewritten** | **fold alone:** with `_sandy_ancestor_is() { return 1; }` (identity walk off), `OS=Darwin` still gives `home` and `sandy` for the (2b) and (2c) paths, while `OS=Linux` gives `pending` for the same paths. So the fold is what refuses here. | seam |
| §269(2h) **new** | **identity alone:** with `OS=Linux` (fold off) and the walk live, the (2b) and (2c) paths still give `home` and `sandy` (#642's guard, OS-independent) | seam |
| §269(2g) | `_sandy_gitdir_gate` on `/…svd$HOME`: exit 1, `is or holds your home directory: $T/home`, no approval offered, nothing reached after it | seam |
| §269(3a) | the by-name link `.claude -> /…svd$SANDY_HOME` gets #209's `Ignoring symlink into sandy's own state` and is not added (`N=0`) | seam |
| §269(3b) | a link into `/…svd$HOME/other` is judged and mounted from `$HOME/other`, at the link's own container path | seam |
| §269(3c) | `_sandy_symlink_path_unjudged` refuses a mount through that link as a `$SANDY_HOME` target, even when the gate recorded the data spelling | seam |
| §269(3d) **new** | **same class for both spellings:** the four targets `$HOME/x` (not by-name), `.claude -> $SANDY_HOME` (by-name), `d/y -> $SANDY_HOME/z` (not by-name) and `/opt/x` (outside `$HOME`) are classified once as plain and once as data-spelled. The tuple (entry count, `SYMLINK_HOST_PATHS`, whether the #209 warning was printed) is identical for each pair. | seam |
| §269(3e) **new** | control: with `OS=Linux`, `.claude -> /…svd$SANDY_HOME` is **not** #209's refusal. It becomes an approval entry (`N=1`), so the fold is what produces (3a). | seam |
| §269(4) | `core.hooksPath` naming `/…svd<ws>/.githooks` → mounted `:ro` and watched as `.githooks`. With `OS=Linux` it is neither. | seam, real git |
| §269(5pre) **new** | both launcher copies made, each edit applied exactly once (`grep -c`), both `bash -n` clean | real source |
| §269(5a) **new** | `_a6_launch` through the seamed copy with `--workspace "$_A6_DIR/svd$_A6_DIR/<c>/ws"`, as a headless fixture run. The agent argv exists. `--name` is `sandy-ws-<hash of the plain path>`. `$(_a6_sandbox <c>)` exists and is the only `ws-*` directory under `sh/sandboxes`. The workspace mount pair is `<plain ws>` → `/home/sandy/ws`. (The implementer reads the exact `-v` form from an existing `_a6_pair` use for the workspace.) | launcher seam |
| §269(5b) **new** | `--remove-sandbox --workspace <data spelling> --dry-run` and `--reset-sandbox --workspace <data spelling> --dry-run` each print `no sandbox for <plain> (expected …/ws-<plain hash>)` in a case with no sandbox. Optionally also `--ack-report --workspace`, whose message names the plain path. | launcher seam |
| §269(5c) **new** | **Linux unchanged:** the control copy (OS guard kept) with the same `--workspace` gives `--name sandy-ws-<hash of the data spelling>`, and the plain sandbox does not exist. So the guard holds and the seam alone does not fold. | launcher, control |
| §269(5d) **new** | **left alone through the launcher:** through the seamed copy, a workspace at `$_A6_DIR/svd/elsewhere/ws`, whose twin `/elsewhere/ws` does not exist, keeps its data-spelling slug | launcher seam |
| §269(5e) **new** | through the seamed copy with `SANDY_HOME="$_A6_DIR/svd$_A6_DIR/<c>/sh"`, `--print-state` reports `"sandy_home":"$_A6_DIR/<c>/sh"` (the startup fold) | launcher seam |
| §269(5f) **new** | a sandbox dir `ws-<hash of the data spelling>` is pre-made with a `WORKSPACE.json` whose `"workspace_path"` is the data spelling. A launch through the seamed copy, with the data spelling, warns `Found 1 sandbox(es) that appear to point at this workspace` and names that directory. | launcher seam |
| §269(b1) | macOS only: `/System/Volumes/Data$M -ef $M`, and `pwd -P` keeps the data spelling | **real firmlink** |
| §269(b1r) **new** | macOS: `readlink -f` of a link to `/System/Volumes/Data$M/x` keeps the data spelling. This is the premise of the symlink-gate fix. | real firmlink |
| §269(b2) | macOS: the real fold gives the plain spelling, and `_sandy_gitdir_judge` gives `home` | real firmlink |
| §269(b3) | macOS: `--print-state` with a data-spelled `SANDY_HOME` reports it folded | real firmlink |
| §269(b4) | macOS: `--remove-sandbox --workspace /System/Volumes/Data$W --dry-run` names `ws-<hash of $W>` | real firmlink |
| §269(b5) **new** | macOS: `_sandy_symlink_classify` with nothing overridden, on `.claude -> /System/Volumes/Data$M/sh` with `SANDY_HOME=$M/sh`, prints #209's warning and gives `N=0` | real firmlink |

On Linux, (b) is one `skip` naming the reason, as on the branch.

### Acceptance mapping

| Brief criterion | Checks | Fake or real |
|---|---|---|
| The gitdir gate refuses outright a gitdir that is or holds `$HOME`, or is, lies under or holds `$SANDY_HOME`, spelled through the firmlink | §269(2a)–(2h); §268(16l–s) unchanged; §269(b2) | seam (Linux); real firmlink (macOS, unverified here) |
| The symlink gate classes a firmlink-spelled target the same as the plain spelling | §269(3a)–(3e); §269(b5) | seam; real firmlink (macOS) |
| Entering a workspace through the firmlink gives the same sandbox (slug) | §269(5a), (5b); §269(b4) | launcher seam; real firmlink (macOS) |
| A data-volume path whose remainder is not the same directory is left alone | §269(1b), (2d), (5d) | real fold; seam |
| On Linux nothing changes; the rewrite runs only on Darwin | §269(1d), (1f, Linux half), (5c); the whole host gate otherwise unchanged | real fold; launcher control |
| Linux checks through stubs plus a Darwin-only check against the real firmlink | §269(1)–(5) on Linux; §269(b1)–(b5) on macOS | as stated |
| *(added)* #642's identity judgment and the fold agree, and each guard works alone | §269(2f), (2h); §268 unchanged and passing | seam |
| *(added)* `$HOME`/`$SANDY_HOME` are folded at startup | §269(5e), (2e), (b3) | launcher seam; real firmlink (macOS) |
| *(added)* A sandbox left under the old spelling is named at launch, not silently replaced | §269(5f) | launcher seam |
| *(added)* No harness copies a folded function without the fold | the full gate's `host.log` has no `_sandy_firmlink_fold: command not found`; §268(16pre) at 11 | real |
| *(added)* core.hooksPath through the firmlink stays `:ro` and watched | §269(4) | seam, real git |

## 7. Verification

```sh
cd /home/sandy/dev/sandy
git log --oneline build..HEAD          # the two cherry-picked commits plus the step's
grep -c '^_sandy_same_dir() {' sandy   # 1
grep -n '_sandy_same_dir() { \[' sandy # nothing (no one-liner)
bash -n sandy && bash test/lint-bash32.sh
bash test/run-tests.sh --only host --sections '269,268,130,238,239,251,261,256,154,187,89'
bash test/run-tests.sh --host-only
grep -c '_sandy_firmlink_fold: command not found' .test_output/latest/host.log   # 0
grep -c '_sandy_guarded_judge: command not found' .test_output/latest/host.log   # 0
```

Run only one suite at a time (the 512-pid limit). On Linux the §269(b) skip is the
only new skip.

**Mutations.** Apply each to a copy of `sandy` in the scratch directory, never this
checkout. Run §269 and the named section against the copy (`SANDY_SCRIPT` is derived
from the tree, so copy the tree, or run the copied `test/run-tests.sh` beside the
mutant).

| Mutation | Must fail |
|---|---|
| Fold body → `return 0` first line | §269(1a), (1f), (2f), (3a), (3b), (3c), (3d), (4), (5a), (5b), (5e), (5f). **(2b) and (2c) still pass**, by design: #642's walk refuses alone, as (2h) shows. |
| `_sandy_ancestor_is` → `return 1` | §269(2h); §268(16a–e, l–p) |
| Both of the above | §269(2b), (2c), (2g) |
| Drop the `_sandy_same_dir` test inside the fold (fold whenever `$_ff_d/R` is a directory) | §269(1b), (2d), (5d) |
| Drop the fold's OS guard (in a copy, not the launcher seam) | §269(1d), (1f) |
| Drop `_sandy_firmlink_fold WORK_DIR` at the main launch | §269(5a) |
| Drop the fold in `--remove-sandbox` | §269(5b) |
| Drop the fold in `_sandy_symlink_classify` | §269(3a), (3d) |
| Drop the fold in `_sandy_symlink_path_unjudged` | §269(3c) |
| Drop `_sandy_firmlink_fold SANDY_HOME` at startup | §269(5e) |
| Drop the `_sib_ws` fold | §269(5f) |
| Drop the fold in `_sandy_phys_dir` | §269(1f), (2f) |
| Put back the one-line `_sandy_same_dir` beside the multi-line one | §268(16pre) (and §130(pre)/(1) via the sed range) |
| Remove `_sandy_firmlink_fold` from §261's extraction list (test mutation) | §261(y) |

Also confirm that each probe ran. Every result string §269 compares is echoed into
the check label (the branch's pattern), so a check that passes on an empty result
shows it.

## 8. Deviations

1. **Existing sections edited** (§130, §238, §239, §251, §261, §268): the function
   lists are extended, and §268(16pre)'s count goes from 10 to 11. This is purely
   additive and required: without it §261(y) fails, and four sections run with a
   `command not found` that they hide. No assertion is weakened. The brief does not
   name these sections, against the PLAN.md convention "no existing test edited
   unless the brief names it".
2. **Cherry-picked onto `build`, not rebased onto `main`.** The integration branch is
   `build`, and the step branch was cut from it. The two commits carry the
   maintainer's authorship, and the squash merge folds them into the step's commit.
3. **The branch's §269(2f) is replaced**, because its premise ("off macOS the gate
   would prompt") is false once #642's identity walk exists. It is replaced by
   (2f), which proves the fold alone, and (2h), which proves the walk alone.
4. **Additions beyond the brief:**
   - the sibling-sandbox fold and its reworded warning line (the "fail loudly"
     invariant for the transition);
   - the in-function default for `_SANDY_FIRMLINK_DATA`;
   - the `SPEC_INTROSPECTION.md` sentence;
   - checks (1e), (1f), (3d), (3e), (5*), (b1r) and (b5).
5. **The audit #637 asks for "recorded in the PR".** Steps publish nothing outward
   (D6), so it is recorded in this plan (below) and goes into the step's commit
   message as a summary. The orchestrator's PR body can carry the table.

### Audit: every comparison against `$HOME`, `$SANDY_HOME` and the workspace

S = security-relevant (a repository or link chooses the spelling, and a wrong
verdict loosens a gate); C = consistency-only.

| # | Site | Class | Before | After this step |
|---|---|---|---|---|
| 1 | Gitdir gate home/sandy (`_sandy_gitdir_judge` → `_sandy_guarded_judge`) | S | refused by #642 identity walk | same; the spelling judgment agrees via `_sandy_phys_dir` fold (branch) |
| 2 | Workspace refusal `_sandy_workspace_judge` (launch, `--start`, `--provision`, `--approvals`, `--rsync*` here, `--update-sessions`) | S | identity walk (#642) | same; and folded before the judge (branch + conflict resolution) |
| 3 | Symlink scan `_sandy_symlink_classify` (`$HOME/*`, `$SANDY_HOME` #209) | S | **missed** | fold on target (branch) |
| 4 | By-name sweeps: `_sandy_symlink_walk`, `_resolve`, `_canon`, `_internal_sweep`, the hooks entry of `_byname_rels` | S | **missed** | folded (branch) |
| 5 | Pre-`docker run` check `_sandy_symlink_path_unjudged` / `_unjudged_refuse` | S | **missed** | folded (branch) |
| 6 | `.gstack` overlap `_sandy_gstack_forbidden` | S | **missed** | folded (branch) |
| 7 | `SANDY_SYMLINK_SCAN_SKIP` git dirs `_sandy_symlink_skip_parse` | S | **missed** | folded (branch) |
| 8 | `core.hooksPath` `:ro` mount / watch (`_sandy_extra_hooks_dir`, `_sandy_configured_hooks_rel`) | S | **missed** (hooks writable) | folded (branch `8a2d448`) |
| 9 | `SANDY_SCREENSHOT_DIR` too broad | S | **missed** | folded (branch) |
| 10 | Gitdir hold registry `_sandy_hold_key`, `_sandy_hold_orphans` | S (macOS lock release) | split under two spellings | folded (branch) |
| 11 | Gitdir "inside workspace" (E.8 rule 2, spelling of `_sandy_gitdir_host`) | C | a data-spelled in-workspace gitdir prompts | unchanged (fail-safe) |
| 12 | Pin ancestors / `_sandy_path_identity` / `_sandy_symlink_check_mounts` | C | derived from `WORK_DIR` | consistent through folded `WORK_DIR` and folded link targets |
| 13 | Sandbox slug: launch, `--reset-sandbox`, `--remove-sandbox`, `--unlock`, `--ack-report`, `--exec`, `--login`, `--provision`, `--accounts`, `--approvals`, `--rsync*` (this host) | C | two sandboxes | folded (branch) |
| 14 | Container workspace path (`WORK_DIR == $HOME/*`, `--exec`, `_sandy_container_ws_for`) | C | data spelling lost `/home/sandy/…` | both sides folded |
| 15 | `GITDIR_HOST` / `GITDIR_CONTAINER`, symlink container paths | C | the text's spelling | **deliberately not folded** (the container resolves the text) |
| 16 | `--validate-config` tier | C | host config read as workspace | folded (branch) |
| 17 | Sibling-sandbox warning (`WORKSPACE.json` `workspace_path`) | C | n/a | **folded (this step)** |
| 18 | `--remove-sandbox` containment asserts, `_sandy_fm_canonical` | C | derived from `$SANDY_HOME` | consistent through the startup fold |
| 19 | `--rsync` / `--rsync-from`, other host's probe | C (S part covered by #642's `_rsy_guard` `-ef`) | not folded | **not folded** (POSIX `sh` probe; section 9) |
| 20 | `WORK_DIR_LOGICAL` | C | typed spelling | unchanged (forensic) |

## 9. Out of scope

- Folding on the **remote** side of `--rsync`/`--rsync-from`. The probe is POSIX
  `sh` and would need its own `-ef` walk (it already has one for #642's guard).
  This is a consistency gap only. An issue could be opened later.
- The **single forbidden-paths table** (#637's "follow-up in the same area") is left
  for when `SANDY_MOUNTS` or the next gate lands.
- Converting the inline `cd … && pwd -P` workspace sites to `_sandy_phys_dir`.
- Linux bind-mount aliases of `$HOME`. Only the user can create one, and #642's
  identity walk already covers the refusals.
- A `CLAUDE.md` invariant line (operator's call, see the top).
- Merging or migrating old data-spelled sandboxes automatically. The warning names
  them, and removal stays the user's choice, as for the case-fold siblings.

## Orchestrator additions

Approved by the orchestrator (2026-12-08), and flagged to the operator in the step report:
- Edits to existing sections §130, §238, §239, §251, §261 and §268: add `_sandy_firmlink_fold` to the lists of functions each section copies from `sandy`, and change §268(16pre)'s expected count from 10 to 11. Each harness copies a function that now calls the fold, so these edits can't be avoided. No assertion changes. This is the same kind of edit the operator approved for §116(6) in step 04.
- The plan's own additions: folding the path in the sibling-sandbox scan, and the reworded third warning line.
- The `CLAUDE.md` invariant line (deviation 4) is NOT added in this step. That is the operator's decision.
- (Added after implementation, 2026-12-08) `test/test_production_contracts.py`: add `_sandy_firmlink_fold` and `_sandy_same_dir` to its `SCAN` tuple and to the code the screenshot-directory test extracts. The reason is the same as for the host sections above: without them, three of its tests fail with "command not found". No assertion changes.
- §269(3f) (the by-name sweep `_sandy_symlink_walk`) and §269(5g) (`--exec`) were added at the orchestrator's request after round 1, to kill two surviving mutants.

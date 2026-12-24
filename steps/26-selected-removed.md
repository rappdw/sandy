# Step 26: `selected.json` is a published contract, and records removed sandboxes (#740)

Closes #740 (`Fixes #740`, per PLAN.md's table). Which release it ships in is the
operator's call (the brief); this plan labels new prose `(2.16.0, #740)` because
`build` is `2.16.0-dev` (Question 2).

**No operator decision is changed by this plan.** D23 is untouched; no row of the
Decisions table, no security invariant, no compatibility rule and no record under
`decisions/` moves. Six questions the brief and the issue leave open are in section 6
("Questions for the operator"), each with a recommendation; the plan is written for the
recommended answer to each.

**One existing check is edited:** §137(8) pins `selected.json`'s top-level key set to
exactly `{schema, note, selected, not_selected}`. The brief adds a member, so that pin
must name `removed` too (section 9, Deviations; Question 4). Nothing else in the suite
is edited. No patch file is needed (nothing under `.claude/`, `.github/`,
`.gitmodules` or `STEP-LOOP.md` changes).

## 1. Outcome

`$SANDY_HOME/features/<f>/selected.json` is documented as a published contract in
SPECIFICATION.md (new Appendix C.10, listed under "Host-side path contract") and in
SPEC_INTROSPECTION.md (a new section and a versioning bullet). Its `schema` stays `1`.

The document gains a fifth top-level member, `removed`: `[{"slug", "at"}]`, always
present (`[]` when empty). `sandy --remove-sandbox` (every selector: default /
`--workspace`, `--sandbox`, `--orphans`) writes an entry for each feature whose
selection record (`.selected/<slug>`) or instance tree (`instances/<slug>`) names the
sandbox, with `at` the UTC time the removal of that sandbox started, and publishes it
in `selected.json` **before** it deletes anything of that sandbox (the sandbox
directory, the instance tree, the selection record). A later launch that selects the
same slug keeps the entry; an entry older than 30 days is dropped at the next write of
that feature's `selected.json` (any launch or removal). `--reset-sandbox` and
`--dry-run` write nothing. The removal plan's per-feature NOTE says how many files a
non-empty instance tree holds (`N files will be destroyed`) and that the removal will
be recorded.

## 2. Findings

What I read and ran, at `df75237` (branch `step-26-selected-removed`, PLAN.md diff
uncommitted as the orchestrator left it).

- **Issue #740** (`gh issue view -R rappdw/sandy 740`): matches the brief. Decided by
  the operator: sandy publishes a fact; no hook, no event, nothing run on the host;
  schema stays `1`; no workspace path in the file.
- **`_sandy_fm_record` / `_sandy_fm_forget` / `_sandy_fm_render_selected`**
  (`sandy` lines ~2414-2466). State is one file per slug, `.selected/<slug>`, holding
  `<why>\t<at>` (`why` empty when selected; `at` from `date -u
  '+%Y-%m-%dT%H:%M:%SZ'`, or `?` if `date` fails). The render reads `.selected/*`
  with `printf` only (no parser), writes `selected.json.tmp.$$`, then `mv -f` over
  `selected.json` (#329 per-process temp). It returns `0` on every failure, silently.
  The comment block above it (lines ~2350-2366) and FEATURE-MANIFEST.md D6 justify the
  file by naming one consumer ("the router"); the consumer-boundary rule forbids that
  in text this step touches (section 5.9).
- **Callers.** `_sandy_fm_apply` (non-dry only) records and renders at every launch
  (lines ~2549-2561). `--remove-sandbox` (lines ~12410-12840) renders in its reap loop.
  `--print-state` (lines ~9080-9100) reads `.selected/<slug>` directly for
  `features`/`feature_problems`; it does not read `selected.json` and is unaffected.
  Nothing else writes or reads either.
- **Current removal order** (per sandbox, after the plan, `--dry-run` exit and the
  confirmation gate): containment checks → `chmod -R u+w` → `rm -rf` the sandbox dir
  (exit 1 on failure) → for each feature dir outside `sandboxes/`: `rm -rf
  instances/<slug>`, `_sandy_fm_forget`, `_sandy_fm_render_selected` → lock dir,
  `.claude.json` siblings, approval files. So today a slug's `selected` entry vanishes
  at the same moment its instance tree does, which is the gap #740 describes.
- **The plan note** (line ~12681): `[ -e "${_rms_ft}instances/$_rms_n" ] || [ -e
  "${_rms_ft}.selected/$_rms_n" ]` decides whether a feature gets a NOTE. The new write
  uses the **same** predicate, so the plan names exactly the features that get an
  entry.
- **`--reset-sandbox`** never touches `$SANDY_HOME/features/` (D8, and its code). Good:
  "writes nothing" holds by construction; a test still pins it.
- **Existing tests.** §137 pins the file: (8) exact top-level key set, (9) exact entry
  key sets, (10) `schema == 1`, (11) removal re-renders, (12) a grep that the line
  after `_sandy_fm_forget "$_rms_ft_real"` (within two lines) calls
  `_sandy_fm_render_selected`, (13) a carried-over `at` is never restamped. §99 and
  §213 run the real `--remove-sandbox` against a fabricated `$SANDY_HOME`; §213's
  fixture includes a feature instance tree. Next free section: **§301** (§300 is the
  last, D7 says new sections count up).
- **Portability, checked here (GNU) and from the CLAUDE.md table for BSD:**
  - `date -u '+%s %Y-%m-%dT%H:%M:%SZ'` prints both values from one instant
    (`1798014438 2026-12-23T08:27:18Z`). `%s` is supported by BSD `date` too.
  - `$EPOCHSECONDS` is set (bash 5.2 here; sandy requires bash 5, and it exists from
    5.0), so the render's expiry test needs no `date` spawn.
  - `find DIR -type f | wc -l` counts regular files without following links (a link to
    a directory and a link to a file inside the tree both counted 0); `find LINK -type
    f` on a top-level link to a directory counts 0 (default `-P`, GNU and BSD). `wc -l`
    pads on macOS: strip with `tr -d ' '` or arithmetic.
  - **Dead end:** `mv -f tmp dest` where `dest` is a symlink to a directory moved the
    file *into the target directory* (measured, GNU). The record writer must remove a
    link at the destination first and refuse a directory there (section 5.6). BSD
    `mv` behaves the same way for a link to a directory; `mv -T` is GNU-only, so do not
    use it.
  - Globs: sandy sets no `dotglob`, so `"$d"/*` skips the writer's dot-named temp
    files.
- **Not checkable here:** macOS behaviour of the new code (BSD `find`, `date`, `mv`)
  is planned from the CLAUDE.md portability table and is listed as unverified for the
  operator's Mac run. No Docker, tmux or agent is involved in this step.

## 3. Files

| File | Change |
|---|---|
| `sandy` | New helper `_sandy_fm_mark_removed`; `_sandy_fm_render_selected` renders `removed`, expires old entries, extends `note`, gains an optional `strict` argument; the selected.json comment block rewritten without the consumer's name; `--remove-sandbox` writes the entries before it deletes, and its plan NOTE gains the file count. |
| `test/run-tests.sh` | New section **§301**; §137(8)'s expected key list gains `removed` (the only edit to an existing check). |
| `SPECIFICATION.md` | New **Appendix C.10** `selected.json` (shape, members, rules, write moments); a bullet for it under "Host-side path contract" → "Also a contract, but documented elsewhere"; the `--remove-sandbox` row in §1 "Maintenance Flags" (the entry, its timing, the file count, the failure exit). |
| `SPEC_INTROSPECTION.md` | New section "Feature selection record: `selected.json` (stable, 2.16.0, #740)" after "In-container pane identity"; a versioning bullet at the top of "Schema versioning". |
| `docs/design/FEATURE-MANIFEST.md` | D6 (contract pointer, `removed`, generic wording); D8 (the entry is written before the instance tree is deleted; the plan counts files); §2's tree gains no new public path (the storage is private), §7's last bullet extended. |
| `docs/guide/features.md` | A short paragraph after the `selected.json` sentence (line ~62): what the file holds, `removed`, ignore unknown members, the 30-day window. |
| `docs/DESIGN-NOTES.md` | One or two sentences in the `selected.json` paragraph (line ~1715): why the entry is written before anything is deleted, and why it is kept on reselection. |

No config key, flag, `cli_flags` entry, `--help` text, generated file, template or
`doctor.sh` change, so **no `test/regen-*.sh` run is needed**; the implementer runs
`test/regen-config-docs.sh --check`, `test/regen-template.sh --check` and
`test/regen-doctor.sh --check` once to confirm nothing drifted (the gate does too).
README and CLAUDE.md are unchanged (Question 5).

## 4. Interfaces

### 4.1 `selected.json` (the contract)

```json
{
  "schema": 1,
  "note": "<sandy's explanation, see 4.4>",
  "selected": [
    {"slug": "myrepo-a1b2c3d4", "at": "2026-12-23T08:00:00Z"}
  ],
  "not_selected": [
    {"slug": "scratch-0f0f0f0f", "why": "sandboxes exclude 'scratch-*' matched", "at": "2026-12-22T17:30:00Z"}
  ],
  "removed": [
    {"slug": "myrepo-a1b2c3d4", "at": "2026-12-20T10:00:00Z"}
  ]
}
```

Member order as shown; `removed` is last. Each array is rendered one entry per line,
in the layout `selected` already uses; an empty array is `[]`.

| Member | Meaning |
|---|---|
| `schema` | `1`. Moves only for a change that is not additive (a member removed, renamed or given a new meaning). Readers need not read it. |
| `note` | Free text for humans. Not parsed; may change in any release. |
| `selected[]` | `{slug, at}`: the last launch of that sandbox selected the feature, at `at`. |
| `not_selected[]` | `{slug, why, at}`: the last launch did not; `why` says which rule decided. |
| `removed[]` (2.16.0) | `{slug, at}`: `sandy --remove-sandbox` started removing that sandbox at `at`, and the feature's selection record or instance tree named it then. Kept 30 days. Always present; a sandy older than this release omits the member. |

Rules the contract states (C.10 and SPEC_INTROSPECTION, same words where possible):

1. Readers MUST ignore members they do not know, at the top level and inside entries.
2. `at` is UTC, `YYYY-MM-DDTHH:MM:SSZ`. In `selected`/`not_selected` any other string
   (sandy writes `?` when the host clock cannot be read) means the time is unknown. A
   `removed` entry's `at` is always in that format.
3. A slug appears at most once across `selected` and `not_selected`, and at most once
   in `removed` (the latest removal). Entry order carries no meaning.
4. A slug in both `removed` and `selected` (or `not_selected`) is normal: the sandbox
   was removed and a workspace at the same path was launched again (a slug is
   `<basename>-<first 8 hex of sha256 of the path>`, so the same path gives the same
   slug). Compare the two `at` values.
5. The file carries no workspace path.
6. Sandy alone writes it, replacing it atomically (rename) at each launch and each
   removal; a hand edit is overwritten at the next write. The files sandy keeps beside
   it (`.selected/`, `.removed/`) are private.
7. A `removed` entry is written before anything of that sandbox is deleted, so a
   removal that stops partway (a crash, or exit 1 on a tree it could not delete) still
   leaves its entry. `--reset-sandbox` and `--dry-run` write none.

### 4.2 New helper

```bash
_sandy_fm_mark_removed()   # $1 = feature dir (canonical), $2 = slug,
                           # $3 = epoch seconds (digits), $4 = ISO-8601 UTC "YYYY-MM-DDTHH:MM:SSZ"
                           # returns 0 when $1/.removed/$2 holds "$3\t$4\n", 1 otherwise
```

Defined beside `_sandy_fm_forget`, inside the block §137 extracts (`# --- Feature
manifest (2.0.0)` … `# --- Applying a feature`), so §137 and §301 get it with the
others. Storage (private): `$1/.removed/<slug>`, one line `<epoch>\t<iso>\n`. Behaviour
in 5.6.

A named constant beside it: `_SANDY_FM_REMOVED_TTL=2592000` (30 days in seconds; not a
config key).

### 4.3 `_sandy_fm_render_selected <fdir> [strict]`

Unchanged for one argument (returns `0` on every failure, as today, so the launch path
is untouched). With a second argument `strict`, it returns `1` when it could not write
the temp file or rename it over `selected.json`, and `0` when the document was
published.

### 4.4 The `note` string

Keep the current text verbatim (§137(4) checks `UNKNOWABLE`) and append, generic:

> ` An entry in removed records that sandy --remove-sandbox started removing that sandbox at its at (UTC), before deleting anything; it is kept for 30 days whatever later launches do, so the same slug can also appear in selected or not_selected after a workspace at the same path is launched again: compare the at values.`

The note is a literal inside a `printf` format string and a JSON string, so the
addition must hold no `%`, no double quote and no backslash (the text above has none).

### 4.5 `--remove-sandbox` plan NOTE

For each feature that passes the existing predicate, one line, replacing today's:

- instance tree a real directory holding N ≥ 1 regular files:
  `    NOTE: feature <f>: its instance tree (N files will be destroyed) and selection record for this sandbox will be destroyed; the removal is recorded in its selected.json.`
  with `1 file will be destroyed` when N = 1.
- otherwise (no tree, an empty tree, or a link): today's text plus the same tail:
  `    NOTE: feature <f>: its instance tree and selection record for this sandbox will be destroyed; the removal is recorded in its selected.json.`

The line still starts `    NOTE: feature <f>:` (to stdout, as today).

### 4.6 New error (stderr, exit 1, nothing of that sandbox deleted)

`--remove-sandbox: could not record the removal of <name> in <feature dir>/selected.json; nothing of <name> was removed.`

and, when the clock cannot be read:

`--remove-sandbox: cannot read the clock to record the removal of <name>; nothing of <name> was removed.`

Exit codes are otherwise unchanged (0 success, 1 for the listed refusals).

## 5. Behaviour and edge cases

### 5.1 Where the write goes in `--remove-sandbox`

Inside the per-sandbox execution loop, **after** the containment checks and the
`chmod -R u+w`, **immediately before** `rm -rf "$_rms_real_dir"` (Question 1):

1. One instant per sandbox: `_rms_now="$(date -u '+%s %Y-%m-%dT%H:%M:%SZ' 2>/dev/null)"
   || _rms_now=""`; split into epoch and ISO; if the epoch is not all digits or the ISO
   part does not match `[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z`,
   the clock error of 4.6 and `exit 1`.
2. For each `"$_rms_home_sb/../features"/*/`: the same canonicalisation and the same
   "never inside `sandboxes/`" skip the reap loop uses; then the plan's predicate
   (`[ -e "$ft/instances/$n" ] || [ -e "$ft/.selected/$n" ]`); for a match:
   `_sandy_fm_mark_removed "$ft_real" "$n" "$ep" "$iso" && _sandy_fm_render_selected
   "$ft_real" strict || { error <4.6>; exit 1; }`.
3. Then the existing `rm -rf` of the sandbox dir and the existing reap loop, unchanged
   (keep `_sandy_fm_forget "$_rms_ft_real" "$_rms_n"` followed on the next line by
   `_sandy_fm_render_selected "$_rms_ft_real"`, which §137(12) greps for).

The reap loop's render then publishes the entry without the selected record. The pre-
write loop is a separate loop, not folded into the reap loop, because the reap loop
runs after the sandbox dir is gone.

### 5.2 Every selector, and the dry run

All three selectors build `_rms_ok` and go through the one execution loop, so they all
write. `--dry-run` exits after the plan, before the loop; the non-TTY refusal and an
"n" answer exit before it too. Nothing may be written in the plan loop (it only
counts).

### 5.3 Keep on reselection

`_sandy_fm_record` and `_sandy_fm_apply` must not touch `.removed/`. A relaunch writes
`.selected/<slug>` again; the render shows the slug in `selected` and in `removed`.
A second removal of the same slug overwrites `.removed/<slug>` with the new instant
(one entry per slug, the latest; Question 6).

### 5.4 Expiry

In the render, for each `.removed/*` that is a regular file and not a link: read the
line; if the epoch field is not all digits or there is no tab, `rm -f` it and skip (sandy
is its only writer and always writes both); if `now - epoch > _SANDY_FM_REMOVED_TTL`,
`rm -f` it and skip; otherwise emit it. `now` is `${EPOCHSECONDS:-$(date -u +%s)}`; if
neither yields digits, expire nothing. An epoch in the future (clock moved back) is
kept. Exactly 30 days old is kept; 30 days and one second is dropped. Expiry happens
only when a render runs (any non-dry launch of any sandbox the feature considers, or
any removal); nothing else sweeps.

### 5.5 What gets an entry

Only a feature whose `instances/<slug>` or `.selected/<slug>` exists at that moment
(4.1 rule 7). A feature that never considered the sandbox gets no entry and no
`.removed/` directory, but it is still re-rendered by the reap loop as today (so its
file gains `"removed": []`). A flat feature directory with no manifest has neither
path, so it never gets an entry (it can still get a `selected.json` from the reap loop,
which is today's behaviour; Out of scope).

### 5.6 `_sandy_fm_mark_removed` must not write through a link

- `$1/.removed` a symlink → return 1 (refuse; do not follow, do not remove it: it is in
  the feature dir, which only the operator writes).
- Create it with plain `mkdir` (the parent exists; never `mkdir -p` as a detector),
  then re-test `[ -d ] && [ ! -L ]`.
- Write `$1/.removed/.<slug>.tmp.$$` with `printf '%s\t%s\n'`; on failure `rm -f` it
  and return 1.
- At the destination `$1/.removed/<slug>`: a symlink is removed (`rm -f`) first; a
  directory → `rm -f` the temp and return 1 (measured: `mv -f` onto a link to a
  directory, or onto a directory, moves the file *into* it).
- `mv -f` temp → destination; on failure `rm -f` the temp, return 1.

The render skips `.removed/*` entries that are links or not regular files.

### 5.7 A partial failure

Entries are written for every matching feature before the sandbox dir is touched. If
the third feature's write fails, the first two keep their entries and the removal
exits 1 with nothing of the sandbox deleted. That is consistent with 4.1 rule 7 ("a
removal started"); the operator re-runs and the entries are rewritten with the new
instant. If `rm -rf` of the sandbox dir later fails (the existing exit 1), the entries
stay. Under `--orphans` an exit 1 stops the run there, as the existing containment
errors do.

### 5.8 Concurrency

A launch of another workspace may render the same feature at the same moment. Both
renders read the per-slug files and publish atomically; the later rename wins. A launch
render that read `.removed/` just before the removal wrote it can publish a document
without the new entry until the removal's own reap-loop render, which runs after the
sandbox dir and instance tree are deleted. The durable fact (`.removed/<slug>`) exists
before any deletion, and every later write republishes it. That window is the one
`selected` entries already have; no lock is added. Say this in DESIGN-NOTES, not in
the contract.

### 5.9 Consumer boundary

No new text in code, docs or tests names a consumer, a consumer's protocol or a
consumer's nouns (no "router", "mail", "AMMP", "req_id", "inbox" as a reason).
Justify `removed` by sandy's own facts: a slug comes back when a workspace is recreated
at the same path, so a feature that keeps per-slug state needs to know the sandbox it
knew is gone. Provenance "(#740)" is fine. Rewrite the two passages this step edits
that name one: the comment block above `_sandy_fm_jesc` ("The router executes nothing
…") and FEATURE-MANIFEST.md D6's second paragraph, to "a consumer that executes nothing
(no subprocess) cannot run `sandy --print-state`, so sandy writes a file it can read".
Leave the rest of FEATURE-MANIFEST.md (D7, D11, the header) and §137's comments alone:
they are history this step does not touch.

### 5.10 The file count

In the plan loop: only when `"${_rms_ft}instances/$_rms_n"` is a directory and not a
link, `N="$(find "<that path>" -type f 2>/dev/null | wc -l | tr -d ' ')" || N=0`, and
`N=${N:-0}`. The `|| N=0` matters: under `pipefail` a `find` that meets an unreadable
directory exits non-zero and would abort the plan under `set -e`. `find` never follows
links (default `-P`), so a link the container planted inside the tree is not counted
and not followed.

## 6. Questions for the operator

None of these changes an operator decision. The plan is written for each
recommendation.

**Q1. When is the entry written: before the sandbox directory is deleted, or after it
and before the instance tree?**
- (a) Before anything of the sandbox is deleted (recommended). Matches "`at` = when the
  removal STARTED" literally, and every crash or failure point leaves the entry. Cost:
  a removal that fails with exit 1 at the sandbox dir (files owned by another user)
  leaves an entry for a sandbox that still partly exists; the contract says an entry
  means "a removal started", and re-running rewrites it.
- (b) After the sandbox dir is deleted, before the instance tree. An entry then means
  the sandbox dir is gone. Cost: a crash between the two deletions leaves no entry and
  no sandbox dir, so neither a re-run (`no sandbox named …`) nor `--orphans` (it walks
  sandbox dirs) can ever write it: the instance tree and selection record are stranded
  and the consumer never learns. That is the failure #740 exists to prevent.
- Recommendation (a), confidence **high**. Reversing: move one block in `sandy`, flip
  §301's crash-at-sandbox-dir check, one sentence in C.10, SPEC_INTROSPECTION and D8.

**Q2. Which version label does the new prose carry?** The brief leaves the release to
the operator.
- (a) `2.16.0` (recommended): `build` is `2.16.0-dev`; the change is additive, so a
  minor fits.
- (b) No version, `(#740)` only: never wrong, but every other versioning bullet names
  its release.
- Recommendation (a), confidence **medium** (it depends on whether 2.16.0 is cut before
  this merges). Reversing: four strings (C.10 heading, the SPEC_INTROSPECTION heading
  and bullet, the `removed` row) and D6's parenthetical.

**Q3. If the entry cannot be written, does the removal stop?**
- (a) Refuse: error, exit 1, nothing of that sandbox deleted (recommended). The entry
  before the deletion is the whole point; proceeding would lose the fact with only a
  warning, and CLAUDE.md's maintenance rule is exit 1 when the goal is unmet. Causes
  are rare (a read-only or full disk, a planted link at `.removed`).
- (b) Warn naming the feature and proceed.
- Recommendation (a), confidence **medium**. Reversing: one branch in `sandy`, §301(11)
  and (12), one sentence in C.10.

**Q4. Is `removed` always present, or only when it has entries?**
- (a) Always, `[]` when empty (recommended). A reader can then tell "this sandy records
  removals and there are none" from "this sandy predates the member". Cost: §137(8),
  which pins the key set exactly, must be edited (a contract test whose own comment
  says a key change is a contract change).
- (b) Only when non-empty: §137(8) passes untouched, but absence is ambiguous forever.
- Recommendation (a), confidence **high**. Reversing: the render's `removed` line, §301(9),
  §137(8), one sentence in C.10.

**Q5. Should CLAUDE.md's "Stable published contracts" bullet name `selected.json`?**
That section is the operator's ("Compatibility and versioning"); no step edits it.
- (a) No change (recommended): the bullet already lists "the host-side path contract",
  and this step adds `selected.json` to SPECIFICATION.md's list of contracts there.
- (b) The operator adds "`$SANDY_HOME/features/<f>/selected.json`" to the bullet.
- Recommendation (a), confidence **high**. Reversing: one line in CLAUDE.md, by the
  operator, any time.

**Q6. One `removed` entry per slug, or one per removal?**
- (a) One per slug, the latest removal's `at` (recommended). A reader retiring state
  older than the latest removal covers every earlier one; the storage stays one file per
  slug like `.selected/`.
- (b) One per removal event: a history no reader has asked for, and duplicates in an
  array readers may key by slug.
- Recommendation (a), confidence **high**. Reversing: storage format and render, §301,
  one rule in C.10 (rule 3).

## 7. Tests

New section **§301** in `test/run-tests.sh`, one section, self-contained (no function
or file from another section; it may define its own `_s301_*` helpers). It starts by
unsetting inherited `SANDY_*` variables (as other sections do), survives `set -euo
pipefail` and the ERR trap, uses `$(cd "$(mktemp -d)" && pwd -P)` for every temp dir,
and runs the real `sandy` (`bash "$SANDY_SCRIPT"`) with `SANDY_HOME=<fixture>` and
`</dev/null`, as §213 does. The helpers are extracted with §137's awk block (the
`# --- Feature manifest (2.0.0)` range plus `_sandy_fm_apply`). JSON is read with
`python3` (as §137). Title, for example: `§301: --remove-sandbox records each removed
sandbox in selected.json's removed member before deleting anything (every selector;
a crash leaves the entry; kept when the slug is selected again; dropped after 30 days;
reset and dry run write nothing; the plan counts the instance tree's files) (#740)`.

**Fixture.** `$H/sandboxes/<name>/` with `WORKSPACE.json`; `$H/features/fa/` with
`instances/<name>/` holding 3 regular files (one in a subdirectory) plus a symlink to a
file outside the tree, and `.selected/<name>` (selected); `$H/features/fb/` with only
`.selected/<name>`; `$H/features/fc/` with only `instances/<name>/` (empty);
`$H/features/fz/` naming another slug only. Build it with `_sandy_fm_record` +
`_sandy_fm_render_selected` from the extracted block, so `.selected/` stays in sandy's
own format.

**Fakes.** (1) The host group's existing Docker blocker (so the liveness guard fails
open, as in §99/§213). (2) A PATH `rm` wrapper in the section's own temp `bin/`, for the
crash checks: when one of its arguments equals the path given in `S301_KILL_AT`, it
sends `KILL` to its parent (`kill -KILL "$PPID"`; sandy runs `rm` directly from its own
shell) and exits; otherwise it `exec`s the real `rm` (resolved with `command -v rm`
before PATH is changed). Everything else is real: the real `sandy`, real files.

| # | Criterion | Check | Fake or real |
|---|---|---|---|
| 1 | Removing a sandbox puts the slug in `removed` (brief: `removed`) | `--remove-sandbox --sandbox <name> --yes` exits 0; `fa`, `fb` and `fc`'s `selected.json` each have exactly one `removed` entry for `<name>`; it is gone from their `selected`/`not_selected` | real |
| 2 | `at` format and window | each such `at` matches `^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$` and lies between UTC stamps taken before and after the command (string compare) | real |
| 3 | Only features naming the slug get an entry | `fz`'s `removed` is `[]` and `fz/.removed` does not exist | real |
| 4 | Every selector | the same entry for a sandbox removed with `--workspace W --yes` and for one removed with `--orphans --yes` (an orphan fixture whose workspace dir was removed) | real |
| 5 | No workspace path in the file | the fixture workspace paths (both) are not substrings of any `selected.json` | real |
| 6 | A crash between the entry and the deletion leaves the entry; written before the sandbox dir is deleted (Q1) | `S301_KILL_AT=<sandbox dir>`: rc 137 (or non-zero), the sandbox dir still exists (proves the probe reached the `rm`), `fa/selected.json`'s `removed` names the slug | `rm` wrapper |
| 7 | A crash at the instance tree leaves the entry (the brief's literal case) | `S301_KILL_AT=<fa instances/<name> canonical path>`: the sandbox dir is gone, `fa/instances/<name>` still exists, `fa/selected.json`'s `removed` names the slug | `rm` wrapper |
| 8 | Kept on reselection, beside the new `selected` entry | after (1), write `fa/feature.json` selecting `*`/`claude` and run `_sandy_fm_apply "$H/features" <name> /x/ws claude` (non-dry): `fa/selected.json` has `<name>` in `selected` **and** in `removed`, and the `removed` `at` is the one from (1), unchanged | real helpers |
| 9 | Shape: `removed` always present, exact key sets, `schema` 1, valid JSON | `fz/selected.json` (no removals) has top-level keys exactly `{schema, note, selected, not_selected, removed}` and `removed == []`; every `removed` entry in `fa` is exactly `{slug, at}`; `schema == 1` | real |
| 10 | Dropped after 30 days, at the next write; younger kept | `_sandy_fm_mark_removed fa old-slug <now-31d> <iso>` and `… young-slug <now-29d> <iso>` (epochs from `date -u +%s`; any well-formed ISO), then a real `--remove-sandbox --sandbox <other> --yes` of a sandbox `fa` names: `old-slug` is absent from `removed` and `fa/.removed/old-slug` is gone; `young-slug` is present | real (seeded through sandy's own helper) |
| 11 | A record that cannot be written stops the removal (Q3), never through a link | `fd/.removed` a symlink to an outside dir, `fd/.selected/<name>` present: exit 1, stderr contains `could not record the removal of <name>`, the sandbox dir and every instance tree still exist, the outside dir is empty | real |
| 12 | A `selected.json` that cannot be published stops the removal (`strict`) | `fe` with `.selected/<name>` and an existing writable `.removed/`, then `chmod 0555 fe`: exit 1, the sandbox dir still exists. Skipped with a stated reason when `id -u` is 0 (root ignores the mode) | real |
| 13 | `--reset-sandbox` writes nothing | a sandbox with `fa`-style instance tree and selection record, an existing `selected.json`: `--reset-sandbox --workspace W --yes` leaves `selected.json` byte-identical (`cksum`) and creates no `.removed` | real |
| 14 | `--dry-run` writes nothing | `--remove-sandbox --sandbox <name> --dry-run`: exit 0, `selected.json` byte-identical, no `.removed`, sandbox dir present | real |
| 15 | The plan counts a non-empty instance tree | output of (14) contains `NOTE: feature fa:` with `3 files will be destroyed` (the link not counted) and `the removal is recorded in its selected.json`; the `fc` (empty tree) line has no `files will be destroyed` | real |
| 16 | The note explains `removed` | `note` contains `removed` and `30 days` and still `UNKNOWABLE` | real |
| — | §137(8), edited | expected key list gains `removed` | real helpers |
| — | §137 (all), §99, §213 still pass unedited apart from (8) | the focused run | real |

Mutations (each on a copy of the tree in the scratch directory, never this checkout;
run only `--sections 301` (and `137`) against the copy; each must turn the named check
red, and the unmutated copy must pass):

- **M1, write-before-delete order (required by the brief).** Move the pre-write loop to
  after `rm -rf "$_rms_real_dir"` → (6) red. Move it into the reap loop after the
  instance `rm -rf` → (6) and (7) red.
- **M2, keep-on-reselection (required by the brief).** Add `rm -f "$1/.removed/$2"` to
  `_sandy_fm_record` → (8) red. Separately, make the render skip `.removed/<slug>` when
  `.selected/<slug>` exists → (8) red.
- **M3, expiry.** Never expire → (10) red on `old-slug`. Expire everything (`-ge 0`) →
  (10) red on `young-slug`.
- **M4, file count.** Drop the count from the NOTE → (15) red. Count with `find -L` →
  (15) red (4 instead of 3).
- **M5, dry run.** Call the pre-write loop before the `--dry-run` exit → (14) red.
- **M6, link guard.** Drop the `[ -L "$1/.removed" ]` refusal → (11) red.
- **M7, always present.** Emit `removed` only when non-empty → (9) red.
- **M8, strict.** Call the render without `strict` in the pre-write loop → (12) red
  (non-root only).
- **M9, removal timestamp.** Stamp the record in the render instead of the remover →
  (8) red (the `at` changes on reselection).

## 8. Verification

```sh
git diff --stat build...HEAD            # only the files in section 3, plus steps/26-*.md and COUNT.jsonl
bash test/run-tests.sh --only host --sections '89,99,137,174,213,301'
bash test/regen-config-docs.sh --check && bash test/regen-template.sh --check && bash test/regen-doctor.sh --check
bash test/lint-bash32.sh
bash test/run-tests.sh --host-only      # the gate, once at the end (600000 ms timeout)
```

Then the mutations of section 7 on a scratch copy (check `df -h /tmp` first; delete the
copy afterwards).

Reviewer reads:

- The new code has no GNU-only tool (`stat -c`, `date -d`, `mv -T`, `find -printf`,
  `sed -i` without suffix) and pads nothing with `wc -l` unstripped.
- `grep -n -i 'router\|ammp\|amap\|mail\|req_id' ` over the diff's added lines (code,
  docs, tests) finds nothing (section 5.9); `(#740)` provenance is allowed.
- C.10 and the SPEC_INTROSPECTION section state rules 1 to 7 of 4.1, including "MUST
  ignore unknown members", "need not read `schema`", and that a slug in both `removed`
  and `selected` is normal.
- §137(12)'s adjacency (forget, then render on the next line) is intact.

Unverified here, for the operator's Mac run: BSD `find -type f | wc -l` (padding
stripped), BSD `date -u '+%s …'`, BSD `mv -f` onto a removed link, and §301 under bash
5 with BSD userland.

## 9. Deviations

- **§137(8) is edited** (the conventions say no existing test is edited unless the
  brief names it). The brief adds a top-level member, and §137(8) pins the set exactly;
  its own comment calls a new key a contract change. Only the expected list changes
  (Q4).
- **Two existing passages that name a consumer are rewritten** (the selected.json
  comment block in `sandy` and FEATURE-MANIFEST.md D6's second paragraph), because this
  step edits those passages and the brief requires that nothing name a consumer. The
  rest of FEATURE-MANIFEST.md's history is left alone.
- **The entry is written before the sandbox directory is deleted**, which is earlier
  than the brief's "BEFORE the instance tree is deleted" requires (it is also before
  that). Q1.
- **A record that cannot be written stops the removal** (exit 1), a behaviour the brief
  does not mention. Q3.
- **`docs/DESIGN-NOTES.md` gets one or two sentences** though the brief's "Listed" line
  does not name it: the write-before-delete reason belongs with the existing
  `selected.json` rationale.

## 10. Out of scope

- A consumer's own use of `removed`, and rules naming a sandbox in a consumer's config
  (#740 "Out of scope").
- `--print-state` reporting removals (no field; the file is the record).
- Any lock between concurrent renders (5.8).
- The reap loop rendering a `selected.json` into every feature directory, including a
  flat manifest-less one that is mounted whole into containers (today's behaviour;
  `removed` adds nothing there, since such a directory never gets an entry). Worth its
  own issue.
- `_sandy_fm_record` writing `.selected/<slug>` without a link check (today's
  behaviour, operator-only directory).
- Listing a `selected.json` reader in SPEC_INTROSPECTION's "Known consumers" (a
  consumer joins by opening an issue).
- CLAUDE.md (Q5), README, `SANDY_VERSION`, and any release.

## Operator answers (2026-12-23)

- **Release (planner Question 2):** step 26 ships in **2.17.0**, not 2.16.0. 2.16.0 is cut first from steps 20-25 (D23 unchanged). New prose says `2.17.0`. The step's pull request does not merge into `build` until `build` is bumped to `2.17.0-dev`.
- **Question 3:** (a) refuse. If the removal entry cannot be written (or `selected.json` cannot be published), `--remove-sandbox` errors naming the cause, exits 1, and deletes nothing of that sandbox; re-running after the cause is fixed completes it.
- **Questions 1, 4, 5, 6:** as recommended: the entry is written before the sandbox directory is deleted; `removed` is always present (`[]` when empty), so §137(8)'s expected key list gains `removed` (the one existing check this step edits); no change to CLAUDE.md; one entry per slug, holding the latest removal.

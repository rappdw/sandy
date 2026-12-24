# Step 27: `sandy --print-briefs`: agent-written status briefs through a sandy-owned contract (#744)

Closes #744 (`Fixes #744`, per PLAN.md's "Which step closes which issue" table). Ships
in **2.17.0** (D30); new prose is labelled `(2.17.0, #744)`; `schema_version` stays `4`.

**No operator decision is changed by this plan.** No row of the Decisions table, no
security invariant, no compatibility rule and no record under `decisions/` moves. D30
left one question to the planner (own mount or a subdirectory of an existing rw mount):
this plan picks **its own mount** (section 2, F3). Four interface choices the brief and
the issue leave open are in section 6, "Questions for the operator", each with a
recommendation; the plan is written for the recommended answer to each. None of them
needs an answer before implementation starts; all four are cheap to reverse **before**
2.17.0 ships, and Question 1 (the in-container path) becomes a contract the day it
ships.

**No existing check is edited.** No patch file is needed (nothing under `.claude/`,
`.github/`, `.gitmodules` or `STEP-LOOP.md` changes).

## 1. Outcome

Every launch (each single agent, every combo, headless or not, `--start` included)
creates `$SANDBOX_DIR/brief/` and bind-mounts it read-write at `/opt/sandy/brief` in
the agent container, exports `SANDY_BRIEF_DIR=/opt/sandy/brief`, and records
`"brief_dir": "/opt/sandy/brief"` in `/etc/sandy-session.json`. An agent writes its
status brief there as `<agent>.json` in a format sandy publishes (SPECIFICATION.md
Appendix C.11).

`sandy --print-briefs --json [--workspace PATH]` prints
`{"schema_version":4,"briefs":[...]}`: one element per brief file found, in every
sandbox or in PATH's only. It reads only the fixed names `<agent>.json` for sandy's
seven agents, opens each with `O_NOFOLLOW|O_NONBLOCK` in one step and judges it by
`fstat`, reads at most 8192 bytes, parses strict JSON, and publishes each text field
as well-formed UTF-8 with no control characters, cut on a code-point boundary at 300
bytes per field and 1000 per brief. A file it cannot use still gives an element, with
`reason`. It makes no Docker call, takes no lock and loads no config. `--print-state`
is unchanged and still carries no agent-written text. `--print-schema` lists the flag
with `sub_options` `["--json","--workspace"]`; `--help` and the configuration guide
have entries.

## 2. Findings

Read on branch `step-27-print-briefs` at `5ccdf49` unless named. Line numbers drift;
search by name.

**F1. The issue and its comments are the spec; D30 records the answers.** Read with
`gh issue view -R rappdw/sandy 744 --comments`. Decisions: one brief per agent per
sandbox, `<agent>.json`; the minimal cut is the directory, the marker's `brief_dir`
and `--print-briefs`; `sandy-brief` (#745, step 28) and unprompted briefs (#746,
step 29) are later. #728 (`cli_flags[].sub_options`) is already in `build` (step 21).

**F2. The first writer already exists and matches the format.** Fetched
`skills/sitrep/SKILL.md` from rappdw/thinkkit's latest release (`v0.14.1`) with
`gh api repos/rappdw/thinkkit/contents/skills/sitrep/SKILL.md`. It reads
`/etc/sandy-session.json` with Claude Code's Read tool, takes `brief_dir` from it, skips
the file when `brief_dir` is absent, and writes one JSON object to
`<brief_dir>/claude.json` with Claude Code's Write tool: `"v": 1`, the five text fields,
`needs_you` in the three-value enum, `updated_at` from `date -u +%Y-%m-%dT%H:%M:%SZ`
or `null`, pretty-printed over several lines. So: the marker field (not only the env
var) is load-bearing, `v` is the number `1`, and a strict `v === 1` check accepts what
ships today. The skill is a consumer-agnostic writer; nothing in sandy names it.

**F3. Own mount, not a subdirectory (the D30 question).** The rw mounts present for
*every* agent are the package caches (`pip/`, `uv/`, `npm-global/`, `go/`, `cargo/`,
E.12); a brief has nothing to do with them, and their container paths sit in `$HOME`
where agents index files. The agent homes (`claude/`, `codex/`, …) exist only for the
agents a launch runs, so a combo would need one directory per agent and
`SANDY_BRIEF_DIR` could not be the same for every pane. A dedicated
`$SANDBOX_DIR/brief` → `/opt/sandy/brief` costs one `-v`, is agent-independent, and
mirrors the feature-state precedent (`$SANDBOX_DIR/feature-state/<f>` →
`/opt/sandy/feature-state/<f>`, E.12a), which already proves a bind mount under
`/opt/sandy` works with the agent run's `--read-only` (`RUN_FLAGS+=(--read-only)`,
~30440): Docker creates the mount point.

**F4. The directory itself is not agent-replaceable.** In the container,
`/opt/sandy/brief` is a mount point (renaming or removing it fails, EBUSY) and its
parent is image filesystem; host side, `$SANDBOX_DIR`'s top level is mounted nowhere.
So the agent controls the *entries* of `brief/`, never `brief/` or anything above it.
That is why an `lstat` check on `brief/` before the read is adequate (no agent can win
that race), while the per-file open must be no-follow in one step (the agent can swap
`<agent>.json` at any moment). Hard links: `link(2)` across bind mounts fails (EXDEV),
and an agent can only link an inode it can already reach, so a hard link publishes
nothing the agent could not have written itself; the reader parses it as a brief like
any other file.

**F5. The precedent reader is `--print-state`'s activity projector**
(`_sandy_ps_activity_prefetch`, `_sandy_ps_act_node_prog_v`, ~7040-7370). It is
node-only by operator decision (D14), opens each agent-writable record with
`fs.openSync(p, O_RDONLY|O_NOFOLLOW|O_NONBLOCK)`, judges it by `fstatSync` (`isFile()`,
size), reads into a fixed `CAP+1` buffer, runs one node process for all files under a
wall-clock bound (`_sandy_exec_bounded_capture "$_bound" node -e "$_prog" -- "$_specf"`,
default 10 s, test override `_SANDY_TEST_ACT_BOUND` from the environment only), passes
the work list in a `mktemp` file (Linux caps one argv element at 128 KiB), and accepts
only output lines for ids it sent. Its comment records why there is no jq path: jq can
only open blocking and cannot refuse a link. `--print-briefs` follows the same design.
`_sandy_ps_act_reg` (~7237) is the bash "every component a real directory, file a
regular file" walk; for briefs it is used only on the directories (F4), never as the
file check (that would be check-then-read).

**F6. Checked in a scratch directory with the real tools** (node v24.24.0, jq 1.7,
Python 3.13.5 here):
- `fs.openSync(link, O_RDONLY|O_NOFOLLOW|O_NONBLOCK)` on a symlink throws `ELOOP`; on a
  FIFO it opens at once and `fstatSync(fd).isFile()` is `false`; on a missing name it
  throws `ENOENT`. macOS `open(2)` documents `ELOOP` for `O_NOFOLLOW` on a link
  (FreeBSD returns `EMLINK`); map both. **Not run on macOS here.**
- An 8 MB file read through an 8193-byte buffer reads 8193 bytes and stops.
- `Buffer.toString("utf8")` replaces invalid bytes (`\xff\xfe`) with U+FFFD.
- A **raw** ESC byte inside a JSON string is invalid JSON (`JSON.parse` throws): such a
  file is `not_json`, never a field. Only the escaped form `\u001b` reaches a field, so
  the "no ESC in output" tests must use escapes. A raw UTF-8-encoded C1 (`\xc2\x9b`)
  is valid JSON and does reach a field.
- `JSON.parse` keeps a lone surrogate (`"\ud800"`), and `JSON.stringify` re-emits it as
  the escape `\ud800`: valid JSON, but a strict UTF-8 consumer (Python's
  `.encode("utf-8")`) cannot encode it. It must be replaced. `String.prototype.
  toWellFormed()` exists on node 20+; older node needs the regex fallback
  `/[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]/g`.
- `JSON.stringify` emits U+2028/U+2029 raw: they must be replaced explicitly to keep
  "one line".
- The replacement `s.replace(/[\u0000-\u001f\u007f-\u009f\u2028\u2029\u202a-\u202e\u2066-\u2069]/g, " ")`
  after the surrogate fix gives the expected output on the probe strings.

**F7. The marker writer is evaluated by many harnesses under `set -u`** (§123(11),
§127, §134, §164, §172, §173, §176b, §177(2), §196, §204: they extract the
`printf '{\n  "schema": 1, …' > "$_sandy_session_file"` block and run it with a
handful of stubbed variables). A new argument must carry a default
(`"${_SANDY_BRIEF_CDIR:-/opt/sandy/brief}"`), or every one of them dies on an unset
variable. An argument out of order shifts every later field; §123(11a) parses the
result and catches it.

**F8. §177(1) extracts the agent-home mount block** from the line
`    RUN_FLAGS+=(-v "$SANDBOX_DIR/claude:/home/sandy/.claude")` to the line starting
`# Feature entries (#381` and asserts each agent mounts *exactly* its contracted homes
from the sandbox. The brief mount must sit **after** that anchor (beside the
feature-entries mount block, ~30700), or §177(1) fails for every agent.

**F9. §91 derives each fast-path command's `sub_options` from its parser**: a
top-level `if [[ "${1:-}" == "--X" ]]; then … fi` block, its case labels, and the case
labels of a function it hands `"$@"` to (`_name "$@"`). So `--print-briefs`
dispatched as `if [[ "${1:-}" == "--print-briefs" ]]; then shift; _sandy_print_briefs
"$@" || exit 1; exit 0; fi`, with `--json)`, `--workspace)` and `--workspace=*)` labels
in `_sandy_print_briefs`, gives exactly `["--json","--workspace"]` with no edit to §91's
class lists. Keep the node program in its own function
(`_sandy_brief_node_prog_v`), so no line of it can look like a case label. §91(11)
needs a left-column `  --print-briefs` line in `--help`; §119(4) needs a
``| `--print-briefs` …`` row in `docs/guide/configuration.md`'s flags table.

**F10. `--accounts` is the model for the dispatch and `--workspace` handling**
(`_sandy_accounts`, dispatched at ~11447 right after `_sandy_slug_for`):
`cd "$P" && pwd -P`, `_sandy_firmlink_fold`, `_sandy_slug_for`, glob
`"$SANDY_HOME/sandboxes"/*/` (hidden lock dirs excluded by the glob). Filesystem only;
it runs before config load, the mutex and every Docker preflight.

**F11. The `_a6` harness** (`_fx_a6`, `_a6_launch`, `_a6_agent_args`, `_a6_pair`,
`_a6_sandbox`, `_a6_bg`/`_a6_join`, `_a6_done`) runs the real launcher against a
`docker` stub that saves each `run`'s argv; it is how a check asserts a `-v`/`-e` on
the agent's run (CLAUDE.md "Testing"). A headless launch of an agent with no
credential refuses (step 04), so each agent's case needs its fixture key; existing
cases show them (`SANDY_CODEX_AUTH=api_key OPENAI_API_KEY=sk-fixture-a6`,
`GEMINI_API_KEY=fixture`, `SANDY_AGENT=antigravity` in the `r-env` case, …).

**F12. §287's driver** (`test/run-tests.sh`, ~43372) is the model for the reader
tests: PATH farms (all of `PATH` by symlink, minus `node` for the no-node case), a
logging `node` shim that can swap a record just before exec'ing the real node
(`S287_SWAP`, "the swap an agent can make between sandy's file check and its read"),
and a stall mode for the bound. CI makes node mandatory (`test/suite_runner.py`
`--require-tools` adds `node`, `jq`).

**F13. What does not change.** `--rsync`/`--rsync-from` copy `brief/` like any other
sandbox directory; the issue anticipates copies ("Copies and restores change mtimes,
so both are given"), and a copied link is refused by the reader. `--reset-sandbox`
destroys `brief/` and its "not kept" list names it (it is not in `_rs_regen`), which
is accurate. `--remove-sandbox` removes it with the sandbox. `--print-state` is not
touched.

**Dead ends for the implementer.**
- A bash check (`[ -L f ]`, `[ -f f ]`) followed by any read (`cat`, `<`, `jq`, `node
  readFileSync`) is check-then-read: the agent swaps the name in between. The no-follow
  open in node *is* the check.
- `jq` opens blocking and follows links; `dd iflag=nofollow` is GNU-only; bash
  redirection follows links. None can be the reader.
- `/usr/bin/python3` on a stock macOS can be the Command Line Tools stub that opens an
  install dialog; do not add a python3 reader.
- `fs.readFileSync(path)` follows links and reads the whole file (8 MB, or a FIFO
  forever).
- Do not list `brief/` and read what is there: read the seven fixed names only.
- Do not put the mount inside the §177(1) extraction range (F8), and do not add the
  marker argument without a default (F7).

## 3. Files

| File | Change |
|---|---|
| `sandy` | Constants `_SANDY_BRIEF_CDIR`, `_SANDY_BRIEF_AGENTS`, `_SANDY_BRIEF_REASONS` and the three caps, beside `_SANDY_ACT_*` (~7037, before every fast path). Launch: create `$SANDBOX_DIR/brief` with the link guard, beside the package directories (~27346); the `-v` and `-e` right after the feature-entries mount block (~30708, after F8's anchor); `"brief_dir"` in the marker printf (~32034). Reader: `_sandy_brief_node_prog_v` and `_sandy_print_briefs`, defined just before the `--accounts` dispatch (~11447), and the `--print-briefs` fast-path dispatch beside it. `_sandy_emit_schema`: a `cli_flags` entry after `--accounts`, and `--print-briefs` added to `--workspace`'s "Honored by" list. `--help`: a `--print-briefs` entry in the Introspection block after `--accounts`, and `--print-briefs` in `--workspace`'s list. |
| `test/run-tests.sh` | Two new sections at the end: §302 (launch side) and §303 (the reader, the security boundary, discovery, docs). No existing section edited. |
| `SPECIFICATION.md` | §1 Introspection Flags table: a `--print-briefs` row. §4 "Host-side path contract": a new item 4, "Status-brief directory". §4 "Directory Layout": a `brief/` line. §10 "Environment Variables Passed to Container": `SANDY_BRIEF_DIR`. Appendix C.9: `brief_dir` in the example and a table row. New Appendix C.11 "Status brief `<agent>.json` (stable, 2.17.0, #744)": the file format, the reader's guarantees and the `--print-briefs` document. Appendix E: a new E.12b "Status-brief directory mount (all launches, 2.17.0, #744)"; E.16: `SANDY_BRIEF_DIR`. |
| `SPEC_INTROSPECTION.md` | A new section `### --print-briefs --json [--workspace PATH] (2.17.0, #744)` after `--restore-sessions --json`; a sentence in the Invocation section naming it as a further flag with its own exit codes; a `2.17.0 (#744)` bullet at the top of "Schema versioning" (additive: a new output, a new `cli_flags` entry, a new marker member `brief_dir`; `--print-state` unchanged). |
| `docs/guide/configuration.md` | A flags-table row for `--print-briefs`; `--print-briefs` added to the `--workspace` row's list. No config key is added, so no regen of the key tables is needed. |
| `docs/guide/daemon.md` | A section "What each agent says it is doing: status briefs", after the `container_workspace_path` section: where an agent writes (`brief_dir` in the marker, `SANDY_BRIEF_DIR`), the format in short, `sandy --print-briefs --json` with a `jq` example, that the brief is the agent's claim (untrusted, sanitized, any agent in a combo can overwrite another's), and that `activity` is sandy's measurement and the two are shown side by side, not merged. |
| `docs/DESIGN-NOTES.md` | A short entry "Status briefs (2.17.0, #744)": why its own mount (F3), why the directory check may be `lstat` while the file open must be no-follow (F4), why node only (F5, D14's reasoning), why `--json` is required for now (Question 2). |

Generated files: none change. No config key is added (`SANDY_BRIEF_DIR` is a
container environment variable sandy sets, not a key; it gets no `_sandy_key_metadata`
row), so `test/regen-config-docs.sh`, `test/regen-template.sh` and
`test/regen-doctor.sh` all stay clean; the gate runs each with `--check`, and the
implementer runs `bash test/regen-config-docs.sh --check` once to confirm.

## 4. Interfaces

### 4.1 Constants (in `sandy`, before the fast paths)

```bash
_SANDY_BRIEF_CDIR="/opt/sandy/brief"                       # in-container path (contract)
_SANDY_BRIEF_AGENTS="claude gemini codex opencode grok mirror antigravity"  # --print-schema agents[] order
_SANDY_BRIEF_FIELD_MAX=300      # bytes of UTF-8 per text field
_SANDY_BRIEF_TOTAL_MAX=1000     # bytes of UTF-8 over the five text fields
_SANDY_BRIEF_FILE_MAX=8192      # bytes read from one file
_SANDY_BRIEF_REASONS="link not_regular_file unreadable too_large not_json not_object unsupported_version no_parser reader_failed"
```

The node program receives the agents list, the reasons and the three caps by placeholder
substitution, as `_sandy_ps_act_node_prog_v` does (`@AGENTS@`, `@FIELD_MAX@`, …), so
each number lives in one place.

### 4.2 Launch

- Host: `$SANDBOX_DIR/brief/`, a directory. Created once, kept across launches with
  its contents.
- `docker run` argv of the agent container, every launch (all agents, combos,
  headless, `--start`, `--remote`, `--provision`, `--login`):
  `-v "$SANDBOX_DIR/brief:/opt/sandy/brief"` and `-e "SANDY_BRIEF_DIR=/opt/sandy/brief"`
  (both from `_SANDY_BRIEF_CDIR`). Never on the proxy's run.
- Marker: one new line `  "brief_dir": "%s",` inserted directly after
  `  "agents": %s,` in the format string, with the argument
  `"${_SANDY_BRIEF_CDIR:-/opt/sandy/brief}"` inserted directly after
  `"$_sandy_agents_json"`. Always present from 2.17.0; absent means a sandy predating
  the feature; never `null`.
- Launch warning when `$SANDBOX_DIR/brief` is a link or exists but is not a directory:
  `warn "$SANDBOX_DIR/brief was a link or not a directory; replaced it with an empty directory (an agent's status briefs are written there)."`

### 4.3 `sandy --print-briefs`

```
sandy --print-briefs --json [--workspace PATH | --workspace=PATH]
```

Parser (`_sandy_print_briefs`, case labels exactly `--json)`, `--workspace)`,
`--workspace=*)`, `*)`):

| Situation | stdout | stderr | exit |
|---|---|---|---|
| success (any number of briefs, including none) | one line: the JSON document | empty, except the refusal warnings below | `0` |
| `--json` not given | nothing | `[sandy] ERROR: --print-briefs prints JSON only: run sandy --print-briefs --json` | `1` |
| an unknown argument | nothing | `[sandy] ERROR: --print-briefs: unrecognized argument: <arg> (accepts --json and --workspace PATH)` | `1` |
| `--workspace` with no value, or an empty one | nothing | `[sandy] ERROR: --print-briefs: --workspace requires a PATH` | `1` |
| `--workspace P`, P not an existing directory | nothing | `[sandy] ERROR: --print-briefs: workspace does not exist or is not a directory: <P>` | `1` |
| `$SANDY_HOME/sandboxes` exists but cannot be listed (not a directory, or not readable and searchable) | nothing | `[sandy] ERROR: --print-briefs: cannot list <dir>` | `1` |

`$SANDY_HOME/sandboxes` missing, and `--workspace P` for a P with no sandbox, are
success with `"briefs":[]`.

Refusal warning (stderr, one per sandbox, document still printed, exit `0`), when the
sandbox entry or its `brief` is a link, or `brief` exists and is not a directory:
`[sandy] WARN: --print-briefs: <sandbox>: brief is a link or not a directory; not read`.
A sandbox with no `brief` (made by a sandy older than 2.17.0, or never launched since)
is silent and has no element.

Document (one line; shown wrapped):

```json
{"schema_version":4,"briefs":[
 {"sandbox":"web-1a2b3c4d","agent":"claude","session":"web-1a2b3c4d",
  "updated_at":"2026-12-23T14:00:00Z","mtime":"2026-12-23T14:00:01Z",
  "needs_you":"blocking",
  "fields":{"goal":"…","needs_you_text":"…","done":"…","now":"…","next":"…"},
  "truncated":false},
 {"sandbox":"web-1a2b3c4d","agent":"codex","session":"web-1a2b3c4d",
  "updated_at":null,"mtime":"2026-12-23T13:00:00Z","needs_you":null,
  "fields":{"goal":null,"needs_you_text":null,"done":null,"now":null,"next":null},
  "truncated":false,"reason":"not_json"}]}
```

Element members, in this order:

| member | value |
|---|---|
| `sandbox` | the sandbox name (`sandboxes[].name` in `--print-state`) |
| `agent` | one of the seven agent names: the file was `<agent>.json` |
| `session` | the session the brief belongs to: the `sandy.session` label value, which is the sandbox name (one session per sandbox, D30). Always equal to `sandbox` today; a later per-session brief would carry a sandy-assigned name here |
| `updated_at` | the file's `updated_at` when it is a string `YYYY-MM-DDTHH:MM:SSZ` (calendar-valid ranges as the activity `TS` regex), optionally with 1-9 fraction digits, which are dropped; otherwise `null` |
| `mtime` | `fstat` mtime of the descriptor read, UTC, `YYYY-MM-DDTHH:MM:SSZ` (seconds, truncated); `null` when the file was never opened (`link`, an open error, `no_parser`, `reader_failed`) |
| `needs_you` | `"nothing"`, `"blocking"` or `"when_convenient"` when the file holds exactly that string; anything else (absent, `null`, another string, another type) is `null` |
| `fields` | always the five keys `goal`, `needs_you_text`, `done`, `now`, `next`, each a sanitized string or `null` (absent, `null`, or not a string) |
| `truncated` | `true` when any text was cut: by the field cap, by the brief cap, or because the file was over 8192 bytes and its first 8192 bytes still parsed. Always `false` on an element with `reason` |
| `reason` | present **only** on an element whose file could not be used; then `updated_at` and `needs_you` are `null` and every field is `null` |

`reason` values (closed list for 2.17.0; a consumer must accept new values later):

| reason | when |
|---|---|
| `link` | `<agent>.json` is a symbolic link (the open failed `ELOOP`/`EMLINK`) |
| `not_regular_file` | opened, but `fstat` says not a regular file (FIFO, directory, device, socket: `ENXIO` on open counts) |
| `unreadable` | any other open or read error |
| `too_large` | more than 8192 bytes, and the first 8192 do not parse |
| `not_json` | not strict JSON (`JSON.parse` throws), including an empty file and a raw control byte inside a string |
| `not_object` | JSON, but not an object (array, string, number, `true`/`false`/`null`) |
| `unsupported_version` | an object whose `v` is not the number `1` (absent, `2`, `"1"`, …) |
| `no_parser` | the file exists but node is not on `PATH` |
| `reader_failed` | node did not finish within the bound, exited non-zero, or printed no line for this file |

Element order: sandboxes in byte order of name (`LC_ALL=C` glob), then agents in
`_SANDY_BRIEF_AGENTS` order. The contract says order carries no meaning.

### 4.4 The node program (`_sandy_brief_node_prog_v`, sets `_SANDY_BRIEF_PROG`)

- Invoked as `_sandy_exec_bounded_capture "$_bound" node -e "$_SANDY_BRIEF_PROG" -- "$_specf" "$SANDY_HOME/sandboxes"`;
  `_bound` is 10, or `_SANDY_TEST_BRIEF_BOUND` when it matches `[1-9]|[1-5][0-9]`
  (environment only, never config; no metadata row, like `_SANDY_TEST_ACT_BOUND`).
- Spec file (`mktemp "${TMPDIR:-/tmp}/sandy-brief.XXXXXX"`, removed after): one line
  per candidate, `<index>\t<sandbox>\t<agent>`. Sandbox names are already filtered to
  `^[A-Za-z0-9][A-Za-z0-9._-]*$` and agents come from the fixed list, so no line can
  hold a tab, a newline or a `/`. The root is argv, not a spec field, so a
  `$SANDY_HOME` with a tab or newline still works.
- Per line: path = `root + "/" + sandbox + "/brief/" + agent + ".json"`;
  `fs.openSync(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)`; `ENOENT` → print
  `<index>\tgone`; `fstatSync(fd)`; not `isFile()` → `not_regular_file`; read into a
  `Buffer.allocUnsafe(8193)` until 8193 bytes or EOF; close in `finally`.
- Output: one line per spec line, `<index>\t<element JSON>` or `<index>\tgone`. The
  program builds the whole element (it knows sandbox and agent from the spec).
- Sanitizing one string `s`: (1) well-formed (`toWellFormed()` or the regex fallback,
  F6); (2) every code point in U+0000–U+001F, U+007F–U+009F, U+2028, U+2029,
  U+202A–U+202E, U+2066–U+2069 becomes one U+0020; (3) cut to the field cap by
  iterating code points (`for…of`) and summing `Buffer.byteLength(ch)`, stopping
  before the first that would exceed it.
- Brief cap: walk the fields in the order `goal`, `needs_you_text`, `done`, `now`,
  `next`, each already field-capped; keep a running byte total; a field that would pass
  1000 is cut (code-point boundary) to what remains, possibly `""`; every later string
  field becomes `""`. `null` fields stay `null` and cost nothing.

### 4.5 bash side of `_sandy_print_briefs`

1. Parse arguments (4.3). `--json` absent → error, exit 1.
2. Resolve the sandbox list (`local LC_ALL=C`): with `--workspace`, the one directory
   `$SANDY_HOME/sandboxes/$(_sandy_slug_for "$wd")` if it exists; otherwise every
   `"$SANDY_HOME/sandboxes"/*/`. Skip a name outside the charset silently.
3. Per sandbox: the entry is a link, or `brief` is a link or exists and is not a
   directory → the stderr warning, skip. No `brief` → skip silently.
4. Per agent in `_SANDY_BRIEF_AGENTS`: `[ -L "$f" ] || [ -e "$f" ]` (metadata only;
   nothing is opened) → a candidate. No candidates → print `{"schema_version":4,"briefs":[]}`
   without starting node.
5. No node on `PATH` → every candidate becomes a `no_parser` element built in bash.
   Otherwise write the spec, run node bounded, and read its lines: accept a line only if
   its index was sent and it is `gone` or starts with `{"sandbox":"`; `gone` drops the
   candidate; an index with no accepted line (timeout, crash, garbage, mktemp failure)
   becomes `reader_failed`. Set `_SANDY_EB_QUIET=1` around the call.
6. Print `{"schema_version":` `$SANDY_SCHEMA_VERSION` `,"briefs":[` elements joined by
   `,` `]}` and a newline.

### 4.6 `--print-schema` and `--help`

`cli_flags` entry (after `--accounts`):

```
name "--print-briefs", type "flag",
description "Print each agent's status brief (what it says it is working on and what it needs from you), read from the brief directory each sandbox mounts at /opt/sandy/brief, as one JSON document: {schema_version, briefs[]}, one element per <agent>.json found (sandbox, agent, session, updated_at, mtime, needs_you, fields, truncated, and reason when the file could not be used). The text is the agent's claim, sanitized: valid UTF-8, no control characters, at most 300 bytes per field and 1000 per brief. Filesystem only: no Docker. --json is required. Exit 0, including with no briefs; 1 on a usage error or when the sandboxes cannot be listed. Sub-options: --json, --workspace PATH."
sub_options ["--json","--workspace"]
```

`--help` (Introspection block, after `--accounts`):

```
  --print-briefs          Print each agent's status brief (its goal, what it
                          needs from you, done, now, next) as JSON, read from
                          the sandboxes' brief directories; no Docker needed.
                          --json is required. Sub-options: --json,
                          --workspace PATH
```

## 5. Behaviour and edge cases

- **The open is the check.** No bash test of the file decides anything but "is there
  a name to try" (step 4 of 4.5 uses `-L || -e`, which opens nothing). Whatever the
  name is by the time node opens it, `O_NOFOLLOW` refuses a link and `O_NONBLOCK` plus
  `fstat` refuses a FIFO without blocking. A name gone by then is dropped (`gone`), as
  if the bash check had not seen it.
- **The directory check may be lstat** (F4). Write that reasoning in a comment at the
  check so nobody "fixes" it into something heavier or copies it onto the file.
- **Only the seven names.** `notes.json`, `../x`, `claude.json.bak` and anything else in
  `brief/` are never opened. A new agent added to sandy must be added to
  `_SANDY_BRIEF_AGENTS`; §303 cross-checks it against `--print-schema`'s `agents[]`.
- **Stale briefs are kept and reported.** The launch never deletes or rewrites a
  brief (the host never replaces a file a container used, CLAUDE.md, #400). A
  `codex.json` from an earlier codex launch is still reported after the sandbox moves
  to claude, and a restarted session shows its previous brief; `updated_at` and
  `mtime` say how old it is. Documented, not filtered.
- **Brief directory at launch.** Absent → `mkdir` (the umask decides the mode, like
  the sibling package directories). A link → `rm -f --` (removes the link, never
  follows it), warn, `mkdir`. Exists and is not a directory → `rm -f --`, warn,
  `mkdir`. A `mkdir` that still fails ends the launch through `set -e` like the
  package directories' `mkdir -p` (no separate message). Never `mkdir -p` through the
  path as a detector. Only host-side actors can make `brief` a link (F4); the guard is
  CLAUDE.md's "never write through a link" rule applied anyway.
- **One brief per agent, shared uid.** Any process in the container can write any
  agent's file. The SPEC says so: a brief is the agent's claim, display text, never a
  verdict sandy makes.
- **`needs_you` is never merged with `activity`.** `activity` stays sandy's measurement;
  the docs say consumers may show both.
- **`--print-state` is unchanged.** It never reads `brief/`.
- **No Docker, no lock, no config.** The dispatch is a fast path before the config
  loader, the workspace mutex and the Docker preflight; the function calls no `docker`.
  A poll loop costs one bash and, when any brief exists, one node.
- **A file at exactly 8192 bytes** is read whole (`truncated` only if a field cap
  cuts); **8193 bytes** is over the cap: its first 8192 bytes are parsed, and
  `truncated: true` if they parse, `too_large` if not.
- **Fraction digits in `updated_at`** are dropped, not rounded; the output format is
  always seconds with `Z`. An offset other than `Z` is `null`.
- **A UTF-8 BOM** makes `JSON.parse` throw: `not_json`. Writers must not write one; the
  SPEC says so.
- **Replacement does not count as truncation.** A control character replaced by a
  space leaves `truncated` as it was.
- **stderr.** Normally empty; only the per-sandbox refusal warnings. The bounded-exec
  temp-dir warning is suppressed (`_SANDY_EB_QUIET=1`); that failure shows as
  `reader_failed`.
- **Text never runs.** The content goes only to `JSON.parse` and string operations; no
  value reaches a shell, `eval`, a file name or a terminal from sandy. Output is
  printed with `printf '%s'`.
- **Portability.** Host-side bash only: no `stat`, `timeout`, `realpath`,
  `date -d`; mtimes come from node. `mkfifo`, `touch -t` and `chmod 000` in tests are
  POSIX. The section must survive `set -euo pipefail` and the ERR trap and unset the
  inherited `SANDY_*` variables (CLAUDE.md, the "tests inherit sandy env" memory).

## 6. Questions for the operator

None of these changes a Decisions row. The plan is written for each recommendation.

1. **The in-container path.** Options: (a) `/opt/sandy/brief`, beside
   `/opt/sandy/feature-state` and `/opt/sandy/features`, outside every agent home; (b)
   `/home/sandy/.sandy/brief`, inside `$HOME` where agents index and back up files; (c)
   `/run/sandy/brief`, conventional for runtime state but not a place sandy uses today.
   **Recommend (a)**: agent-independent, never inside a directory an agent scans or a
   user's dotfiles live, and it follows the one existing rw precedent under
   `/opt/sandy`. Confidence: high. Reversal: free until 2.17.0 ships (one constant, the
   docs, §302); after release it is a published host-side path contract entry, so a
   rename needs README's `## Deprecated` table and a major release, and every writer
   (thinkkit's `sitrep` reads `brief_dir`, so it would follow the marker without a
   change).
2. **`--json` required, no text mode in this cut.** Options: (a) `--json` required,
   anything else a usage error; (b) a human-readable text rendering by default, JSON
   with `--json`, as `--accounts` does; (c) always JSON, `--json` accepted and ignored.
   **Recommend (a)**: it matches the issue's synopsis (`--json` unbracketed), keeps
   the step minimal, and leaves room for (b) later as an additive change (the
   no-`--json` invocation goes from an error to a table, which breaks nobody), whereas
   (c) would make a later default text mode a breaking change. Confidence: medium-high.
   Reversal: adding (b) later touches `_sandy_print_briefs`, the help text and docs,
   nothing else.
3. **Node only, no jq or perl fallback.** Options: (a) node only, a host without node
   gets an element with `reason: "no_parser"` per brief file (never a silent empty
   list); (b) add a perl fallback (`sysopen` with `O_NOFOLLOW|O_NONBLOCK`, `JSON::PP`):
   a second implementation of every sanitizing rule to keep byte-identical; (c) jq: not
   possible, it cannot refuse a link or open without blocking (F5). **Recommend (a)**,
   for D14's reasons (one implementation, the activity projector's tested design).
   Confidence: high. Reversal: additive; a fallback can be added later without changing
   the document.
4. **`v` must be the number 1.** Options: (a) any other `v` (absent included) is
   `reason: "unsupported_version"`; (b) ignore `v` and read the known members. A writer
   bumps `v` only for a change readers cannot take as is, so (b) could publish a v2 file
   under v1 meanings. **Recommend (a)**; the shipped writer writes `"v": 1` (F2).
   Confidence: medium-high. Reversal: one line in the node program, the SPEC and two
   tests.

## 7. Tests

New sections at the end of `test/run-tests.sh`: **§302** (launch side) and **§303**
(reader). Each runs on its own (`--sections`), defines everything it uses, calls the
fixtures it needs at its top, unsets inherited `SANDY_*`, and survives
`set -euo pipefail` plus the ERR trap. Checks are named `§302(n)` / `§303(n)`.

**Fakes.** §302: the `_a6` `docker` stub (real launcher, fake container; nothing runs
in a container). §303: a `docker` stub on `PATH` that only logs (to prove no call); a
`node` shim in a PATH directory ahead of the real node that can, before exec'ing the
real node, (a) replace a named file with a symlink or a FIFO (`S303_SWAP`, `S303_SWAP_TO`)
and (b) stall (`exec sleep 600`), exit 2, or print garbage (`S303_MODE`); a PATH farm
without node for `no_parser`. Real node, real filesystem, real `sandy --print-briefs`,
real `--print-schema`/`--help`. Tests live in the section; no new file under `test/`
is required (a heredoc'd python driver inside §303, like §287's, is fine). Assertions
parse stdout with `python3` (one JSON document, whole-element comparison where the
element is fully known; never neighbour-anchored greps, §88b).

### Brief acceptance criteria → checks

**A1. Writer location, every agent and combo.**
- §302(1) for each of `claude`, `codex`, `gemini`, `opencode`, `grok`, `mirror`,
  `antigravity` alone, and the combo `claude,codex`: the agent run's argv has the pair
  `-v` `<sandbox>/brief:/opt/sandy/brief` and the pair `-e`
  `SANDY_BRIEF_DIR=/opt/sandy/brief` (`_a6_pair`), and `<sandbox>/brief` is a directory,
  not a link. Each case with its fixture credential (F11), launched with `_a6_bg`,
  joined before its check, `_a6_done` at the end. *Fake docker.* (Mutation M8a.)
- §302(2) the proxy run, if any is recorded, never carries the brief mount (egress off
  in `_a6`, so assert "no recorded run other than the agent's has it"). *Fake.*
- §302(3) the host marker copy `<sandbox>/sandy-session.json` **and** the per-launch
  copy that is the `/etc/sandy-session.json` mount source both parse, and `brief_dir`
  equals `/opt/sandy/brief`, equals the mount's container side and the env value, for
  the claude case and the codex case. *Fake docker, real writer.* (M8b.)
- §302(4) a symlink planted at `<sandbox>/brief` (to an outside directory holding a
  canary file) before a launch: afterwards `<sandbox>/brief` is a real empty directory,
  the outside directory and canary are untouched, the mount source is the real
  directory, and the launch output has the warning. A regular file planted there is
  likewise replaced. *Fake.* (M8c.)
- §302(5) a brief written by "the agent" (a `claude.json` placed in `<sandbox>/brief`
  between two launches) survives the second launch: same inode, same bytes. *Fake.*
- §302(6) `brief_dir` is never `null` and is present in a marker written for a
  codex-only launch (covered with (3)); §177(1) and §123(11a) still pass unchanged
  (existing checks, run in the gate).
- Contract says agents share a uid: §303(D1) docs check.

**A2. Format published; enum; unknown members ignored.**
- §303(1) a valid `claude.json` (pretty-printed, as the shipped writer writes it,
  `touch -t` to a known time) gives exactly the expected element: every member and
  value, key order included, `session` == `sandbox`, `mtime` == the file's mtime in
  UTC, `truncated: false`, no `reason`. Exit 0, empty stderr, one line on stdout.
  *Real node.*
- §303(2) each of `nothing`, `blocking`, `when_convenient` passes through; `"urgent"`,
  `1`, `null`, `"Blocking"` and an absent `needs_you` give `null` with the rest read.
- §303(3) unknown members (`"x": {"deep": [1,2]}`, `"extra": "y"`) leave the element
  identical to the same file without them.
- §303(4) a non-string field (number, object, `true`) is `null`; a `null` field is
  `null`; an absent field is `null`.
- §303(5) `v` absent, `2` and `"1"` each give `reason: "unsupported_version"` with
  null fields. (Question 4.)

**A3. `--print-briefs` document, one element per file, exit codes, no Docker.**
- §303(6) no `brief` directories, and empty ones: `{"schema_version":4,"briefs":[]}`,
  exit 0, and the node shim's log shows **no** node start.
- §303(7) no `$SANDY_HOME/sandboxes` at all: the empty document, exit 0.
- §303(8) a `sandboxes` directory with mode 000 (skipped when `id -u` is 0, the skip
  counted): exit 1, 0 bytes of stdout, one `[sandy] ERROR:` line.
- §303(9) `--workspace P` lists only P's sandbox (two sandboxes with briefs in the
  home); P with no sandbox gives the empty document, exit 0; P missing gives exit 1;
  `--workspace=P` behaves as `--workspace P`.
- §303(10) usage errors: no `--json` → exit 1 naming `--json`, 0 bytes stdout; an
  unknown argument → exit 1; `--workspace` with no value → exit 1.
- §303(11) two agents in one sandbox (`claude.json`, `codex.json`) give two elements in
  agent order; files `notes.json`, `claude.json.bak` and `evil.json` holding a unique
  token are never reported and the token is in no output. (M9.)
- §303(12) the docker stub's log is empty after every §303 run (no Docker call), and
  no `$SANDY_HOME/sandboxes/.<name>.lock` was created.
- §303(13) the reader's agent list equals `--print-schema`'s `agents[]` names: a
  sandbox with a valid brief for every schema agent name gives one element per name,
  and the set equals the schema's (`_fx_schema`, `$_SCHEMA_CACHE`).
- §303(14) not JSON (`{"v":1,`), an empty file, and a raw ESC byte inside a string each
  give `reason: "not_json"`; a JSON array, a string and `null` give `not_object`; every
  such element has null fields, `needs_you: null`, `updated_at: null`, `truncated:
  false`, and a non-null `mtime`.
- §303(15) `--print-state` and `--print-state light` over a home whose brief holds a
  unique token never contain the token (the brief's "`--print-state` still carries no
  agent-written text"). *docker stub.*

**A4. Field guarantees: UTF-8, no controls, caps, `truncated`.**
- §303(16) invalid UTF-8 (`\xff\xfe`, a lone `\x9b` byte) inside a field: stdout
  decodes as strict UTF-8, the field holds U+FFFD where the bytes were.
- §303(17) escaped `\u001b`, `\u0007`, `\u007f`, `\u009b`, a raw UTF-8 C1
  (`\xc2\x9b`), `\u2028`, `\u2029`, `\u202e`, `\u2066` and a lone `\ud800`: no output
  field holds any code point in the forbidden set or any surrogate (scan every
  character of every field of every element), and `json.dumps(..., ensure_ascii=False)
  .encode("utf-8")` succeeds; each forbidden character became one space and the
  surrogate U+FFFD. (M6, M7.)
- §303(18) a field of exactly 300 bytes is kept whole (`truncated: false`); 301 ASCII
  bytes is cut to 300 (`truncated: true`); 299 ASCII + `é` (2 bytes) is cut to the 299
  ASCII bytes; 298 ASCII + a 4-byte emoji is cut to 298. (M4a.)
- §303(19) five 300-byte fields: the sum of the five fields' UTF-8 lengths is 1000,
  `goal`, `needs_you_text` and `done` are whole, `now` holds 100 bytes, `next` is `""`,
  `truncated: true`. (M4b.)
- §303(20) `updated_at` absent → `null`, the rest read, no `reason`; `"yesterday"`,
  `"2026-13-01T00:00:00Z"` and `"2026-12-23T14:00:00+01:00"` → `null`;
  `"2026-12-23T14:00:00.123Z"` → `"2026-12-23T14:00:00Z"`.

**A5. The read is a security boundary.**
- §303(21) a link at `brief/claude.json` pointing to a host file that is itself a valid
  brief holding a unique token: element `reason: "link"`, `mtime: null`, the token in
  no output. (M1.)
- §303(22) a link at `brief/` (to a directory whose `claude.json` holds a token): no
  element for that sandbox, the token in no output, one stderr warning naming the
  sandbox, exit 0; a sandbox entry that is itself a link is treated the same. (M5.)
- §303(23) **swap between check and read**: `brief/claude.json` is a regular file
  when sandy checks it; the node shim replaces it with a symlink to the token file
  just before exec'ing the real node. Element `reason: "link"`, token in no output.
  Second variant: swapped to a FIFO → `reason: "not_regular_file"`, and the run
  finishes well inside the bound (assert wall time under 5 s with
  `_SANDY_TEST_BRIEF_BOUND` left at its default). (M1, M2.)
- §303(24) a FIFO at `codex.json` (created before the run): `reason:
  "not_regular_file"`, the run finishes under 5 s, and a valid `claude.json` beside it
  is still reported. (M2.)
- §303(25) an 8 MB file: (a) a JSON string field 8 MB long → `reason: "too_large"`; (b)
  a valid brief object followed by 8 MB of spaces → fields read, `truncated: true`;
  both finish under 5 s. (M3.)
- §303(26) the 8 KiB boundary: a valid brief padded with trailing spaces to exactly
  8192 bytes → `truncated: false`; padded to 8193 → `truncated: true`. (M4c.)
- §303(27) content is never interpreted: fields holding `$(touch <canary>)`,
  `` `touch <canary>` `` and `%s%n` come back verbatim and the canary is never created.
- §303(28) no node on `PATH` (the farm): each present file, links and FIFOs included,
  gives `reason: "no_parser"` with `mtime: null`, exit 0; nothing is read (the token
  case is in no output).
- §303(29) node stalls (`S303_MODE=stall`, `_SANDY_TEST_BRIEF_BOUND=2`): every candidate
  is `reason: "reader_failed"`, exit 0, wall time under 8 s; node exits 2 → the same;
  node prints garbage and an unsent index → `reader_failed` for each sent index, the
  garbage in no output.

**A6. Discovery and docs.**
- §303(30) `--print-schema`'s `cli_flags` has `--print-briefs` with `sub_options` exactly
  `["--json","--workspace"]` and a description naming `--json`; the `--workspace` entry's
  description names `--print-briefs`. (§91(12)-(16) and §119(4) also cover it: existing,
  unedited.)
- §303(31) `sandy --help` has a left-column `  --print-briefs` entry.
- §303(D1) docs: SPECIFICATION.md has the Introspection-table row, the host-side path
  contract entry naming `/opt/sandy/brief`, `brief_dir` in C.9, and an Appendix C.11 that
  names all eight file members, the three `needs_you` values, the caps 300/1000/8192,
  every `reason` value from `_SANDY_BRIEF_REASONS` (read from `sandy`, so a new reason
  without docs fails), "MUST ignore unknown members" and the shared-uid caveat;
  SPEC_INTROSPECTION.md has the `--print-briefs` section and a `2.17.0 (#744)`
  versioning bullet; `docs/guide/daemon.md` and `configuration.md` mention
  `--print-briefs`. (Docs presence checks, as §91(19) does; they guard the "Listed"
  criterion, not behaviour.)
- §303(D2) generic: no file among `sandy`, `SPECIFICATION.md`, `SPEC_INTROSPECTION.md`
  and `docs/guide/*.md` names `tidepool` or `sitrep` (the consumer boundary; provenance
  "#744" is allowed). The real test is the second-consumer question, which the
  verifier reads for.

### Criteria added by this plan

- C1 (U+2028/2029 and bidi controls replaced): §303(17). The issue lists C0, C1, ESC,
  DEL; line and paragraph separators break "one line", and bidi overrides make the
  rendered text differ from its bytes.
- C2 (lone surrogates made well-formed): §303(17).
- C3 (a stale brief is kept across launches, never replaced by the host): §302(5).
- C4 (the agent list cannot drift from the schema's agents): §303(13).
- C5 (no node start when there is nothing to read; node stall and garbage are
  `reader_failed`, never a silent empty list): §303(6), §303(29).

### Faked or real, per criterion

| Criterion | Proof against |
|---|---|
| A1 writer location | fake `docker` (stub-recorded argv), real launcher and marker writer; real Docker mount creation under `--read-only` is **unverified here** (F3 precedent) |
| A2 format | real node, real files |
| A3 document and exits | real sandy and node; `docker` is a logging stub to prove it is never called |
| A4 field guarantees | real node |
| A5 security boundary | real node, real symlinks/FIFOs; the mid-run swap is staged by a shim that runs the real node after it |
| A6 discovery and docs | real `--print-schema`/`--help`; docs by text |

**Unverified on this machine (for the operator's Mac run).** `O_NOFOLLOW` → `ELOOP`
on macOS (documented, not run); node's `fstat` mtime on APFS; the 0-mode
`sandboxes` case under macOS; the bind mount appearing writable in-container under
Docker Desktop's file sharing; a real agent (the shipped `sitrep` skill) writing
`/opt/sandy/brief/claude.json` in a real session.

## 8. Verification

```sh
bash test/run-tests.sh --only host --sections '§302,§303,§91,§119,§123,§177'
bash test/regen-config-docs.sh --check && bash test/regen-template.sh --check && bash test/regen-doctor.sh --check
bash test/lint-bash32.sh
bash test/run-tests.sh --host-only        # the gate, once, timeout 600000 ms
```

Read `.test_output/latest/host.log` for §302/§303 check counts (non-zero) and
`TIMING`.

Mutations, each on a copy of `sandy` in the scratch directory (never this checkout),
run with only §302 or §303 against the copy (`SANDY_SCRIPT` pointed at it, as the
existing mutation checks do), and each must turn the named checks red:

| id | mutation | must fail |
|---|---|---|
| M1 | drop `O_NOFOLLOW` from the open | §303(21), §303(23) link variant |
| M2 | drop `O_NONBLOCK` | §303(23) FIFO variant, §303(24) (hang until the bound: `reader_failed`, over 5 s) |
| M3 | replace the bounded read with `fs.readFileSync(path)` | §303(25b), §303(26) |
| M4a | `_SANDY_BRIEF_FIELD_MAX=301`, or count UTF-16 units instead of bytes | §303(18) |
| M4b | `_SANDY_BRIEF_TOTAL_MAX=10000` | §303(19) |
| M4c | `_SANDY_BRIEF_FILE_MAX=16384` | §303(26) |
| M5 | remove the link check on `brief/` | §303(22) |
| M6 | remove the control-character replacement | §303(17) |
| M7 | remove the well-formed (surrogate) step | §303(17) |
| M8a | drop the `-v` (or the `-e`) | §302(1) |
| M8b | drop the marker line and its argument | §302(3) |
| M8c | replace the link guard with a bare `mkdir -p` | §302(4) |
| M9 | list `brief/` and read every `*.json` | §303(11) |

Also confirm each new section's probes ran (non-zero check counts; no `set -u` death
in a probe subshell), and that a deliberately wrong expected element makes §303(1) fail.

## 9. Deviations

1. **`--json` is required** (Question 2). The issue's synopsis shows `--json` without
   brackets; this plan makes its absence a usage error rather than inventing a text
   form.
2. **Usage errors exit 1.** The issue says "exit 1 only when sandy cannot list
   sandboxes". A bad argument (no `--json`, an unknown argument, `--workspace` without
   a value or naming no directory) also exits 1 with nothing on stdout, as every other
   sandy command does; a missing `$SANDY_HOME/sandboxes` and a `--workspace` with no
   sandbox are success with an empty list.
3. **Exact caps.** The issue says "about" 300 / 1,000 bytes and 8 KiB; the plan fixes
   300, 1000 and 8192 and publishes them, so a consumer can size its display.
4. **More characters are replaced** than the issue lists (C1, C2): U+2028, U+2029 and
   the bidi embedding, override and isolate controls, besides C0, DEL and C1; and lone
   surrogates become U+FFFD.
5. **A refused brief directory gives no element**, only a stderr warning: there is no
   agent name to put in an element, and no agent can make `brief/` a link (F4).
6. **`reason` is present only on refused elements**, as in the issue's example, rather
   than `null` on good ones (a `null` would read as "unknown").
7. **`truncated` is `false` on refused elements**, including `too_large`; the reason
   says what happened.

## 10. Out of scope

- The `sandy-brief` helper (#745, step 28) and unprompted briefs (#746, step 29: the
  default `sitrep` install, the standing instruction, `SANDY_CLAUDE_BRIEF`).
- A text (table) mode for `--print-briefs` (Question 2).
- Per-named-session briefs (D30: a later, sandy-assigned name).
- Joining `needs_you` to `activity`, or any brief data in `--print-state`.
- A `--print-schema` object describing the brief caps or reasons.
- Adding a consumer to SPEC_INTROSPECTION.md's "Known consumers" (a consumer joins by
  opening an issue).
- Any change to `--rsync`, `--reset-sandbox` or `--remove-sandbox` (F13).

## Dark-mode answers (2026-12-24)

Taken by the orchestrator in dark mode, recorded in `.step-decisions/dark-20261224-1710Z.md`; treat them as operator answers until the operator reviews them.

1. In-container path: `/opt/sandy/brief`, its own mount (as recommended).
2. `--json` is required; no text mode in this cut (as recommended).
3. Node only; no jq or perl fallback; a host without node gets `reason: "no_parser"` per brief file (as recommended).
4. `v` must be the number `1`; anything else gets `reason: "unsupported_version"` (as recommended).

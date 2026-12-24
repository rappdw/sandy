# Step 28: `sandy-brief`: an in-container helper that stamps and writes the agent's status brief (#745)

Closes #745 (`Fixes #745`, per PLAN.md's "Which step closes which issue" table). Ships
in **2.17.0** (D30); new prose is labelled `(2.17.0, #745)`; `schema_version` stays `4`.

**Read this first: one criterion cannot be met as briefed.** The brief says the helper
takes the agent "from the pane's `SANDY_AGENT`, so each agent in a combo writes its own
file". No pane has its own `SANDY_AGENT` today: the container gets one `-e
SANDY_AGENT=claude,codex` (`RUN_FLAGS+=(-e "SANDY_AGENT=$SANDY_AGENT")`), every pane
inherits that comma list, and the Pane-identity contract (SPECIFICATION.md, fact 3,
stable since 2.4.0) publishes it as the list. This plan adds a **new per-pane variable,
`SANDY_PANE_AGENT`**, that `user-setup.sh` sets in each pane's process, and leaves
`SANDY_AGENT` as it is (Question 1, F3). That is a small launcher change (the
`generate_user_setup` heredoc and its regenerated template) the brief did not list.

**No operator decision is changed by this plan.** No Decisions row, security invariant,
compatibility rule or record under `decisions/` moves. Three questions are in section 6,
each with a recommendation; the plan is written for the recommendations. All three are
cheap to reverse **before** 2.17.0 ships; after it ships, Question 1's variable is part
of a published contract (additive only).

**No existing check is edited.** No patch file is needed: nothing under `.claude/`,
`.github/`, `.gitmodules` or `STEP-LOOP.md` changes.

## 1. Outcome

Every sandy image carries `/usr/local/bin/sandy-brief` (mode 0755, installed in
`Dockerfile.base` right after `sandy-await-input`, so every agent image built `FROM` the
base has it). An agent pipes its brief to it as one JSON object in step 27's format
(Appendix C.11). The helper finds its file without being told, as
`<brief_dir>/<agent>.json`: `brief_dir` from `/etc/sandy-session.json`, falling back to
`SANDY_BRIEF_DIR`; the agent from `SANDY_PANE_AGENT`, falling back to `SANDY_AGENT` when
that names exactly one agent. It checks every member (`needs_you` in the enum, each text
field a string or `null`, one line, no control, ESC, line-separator or bidi characters,
no lone surrogates, no unknown members), cuts text over the 300-byte field cap and the
1000-byte brief cap with a warning on stderr, stamps `updated_at` itself from `date -u`
(or `null`), writes a temp file in the brief directory and renames it into place, and
exits `0`. Anything it refuses exits non-zero, names the member, and writes nothing.

`user-setup.sh` exports `SANDY_PANE_AGENT=<agent>` in a single-agent launch (every
shape: foreground, daemon, headless, `--remote`), runs each combo pane as
`env SANDY_PANE_AGENT=<that pane's agent> bash -c "<cmd>"`, and exports the first agent's
name before a headless combo's `exec`. Step 27's host-side read (`--print-briefs`) is
unchanged and trusts nothing the helper did.

## 2. Findings

Read on branch `step-28-sandy-brief` at `adce81c`. Line numbers drift; search by name.

**F1. The spec.** `gh issue view -R rappdw/sandy 745 --comments`: the issue body is
the brief's source. One comment, from the operator for this planner, relays the first
caller's report that "a skill can pre-approve only an exact command string, so
`sandy-brief` reading JSON on stdin prompts the operator in sessions with prompts on",
and asks the plan to choose between stdin only and a form that can be pre-approved.
That is Question 2. #744's thread (`gh issue view 744 --comments`) has the operator's
decision 2 ("it takes the name from the pane's `SANDY_AGENT`, so in a combo a writer
never has to know its own file name") and decision 3 (the helper lands before or with
#746).

**F2. Step 27 is merged and fixes the target format and the reader.** `sandy` defines
`_SANDY_BRIEF_CDIR="/opt/sandy/brief"`,
`_SANDY_BRIEF_AGENTS="claude gemini codex opencode grok mirror antigravity"`,
`_SANDY_BRIEF_FIELD_MAX=300`, `_SANDY_BRIEF_TOTAL_MAX=1000`, `_SANDY_BRIEF_FILE_MAX=8192`
(~7041). The reader's node program (`_sandy_brief_node_prog_v`, ~11463):
- requires `v === 1`, else `unsupported_version`;
- reads `needs_you` only when it is one of the three strings;
- replaces each code point in `/[\u0000-\u001f\u007f-\u009f\u2028\u2029\u202a-\u202e\u2066-\u2069]/`
  with a space, after making lone surrogates U+FFFD;
- cuts each field to `min(FIELD_MAX, TOTAL_MAX - total)` bytes of UTF-8, walking the
  fields in the order `goal`, `needs_you_text`, `done`, `now`, `next` on code-point
  boundaries, and sets `truncated` when it cuts;
- accepts `updated_at` matching
  `^YYYY-MM-DDTHH:MM:SS(\.\d{1,9})?Z$` with calendar-valid ranges.

The helper uses the same character set, the same order and the same caps. The test
then checks the property that matters: **anything the helper writes, the real reader
reads back with `truncated: false`, no `reason`, and every field byte-identical**
(§304(R)).

**F3. No per-pane `SANDY_AGENT` exists (the blocking finding).**
- The launcher sets the container-wide `-e "SANDY_AGENT=$SANDY_AGENT"` (~31711), already
  joined with commas (~23237).
- In `generate_user_setup` (~19670-19830), the single-agent branch runs
  `bash -c "$AGENT_CMD 2>&1"` under `tmux new-session` (daemon and foreground) or
  `exec`s it (headless, `--remote`).
- The multi-agent branch spawns `tmux new-session … -- bash -c "$_cmd0 2>&1"` and three
  `tmux split-window … -- bash -c "$_cmdN 2>&1"`, and tags each pane with
  `@sandy_pane_agent`. It never sets a per-pane environment variable.
- `_sandy_build_agent_cmd` chooses the per-agent args and wrapper for each pane, but its
  output is a command string, not an environment.
- So inside a combo pane `SANDY_AGENT` is `claude,codex`. The Pane-identity contract
  (SPECIFICATION.md, "Pane-identity contract (stable, 2.4.0, #378)", fact 3) publishes
  exactly that: "The comma-separated list, in-container, is in the order panes were
  created."

Overriding `SANDY_AGENT` per pane would change a published contract (Question 1,
option b). A new variable is additive.

**F4. Where to set the variable without breaking existing checks.**
- §282 runs the real multi-agent slice of `templates/user-setup.sh.tmpl` against a fake
  `tmux`. That fake reads the pane command as the **last** argv element
  (`cmd="${!#}"`, ` 2>&1` stripped) and checks the creation order from its first word.
  Prefixing that string (`export X=…; run-claude`) would break §282(1). Inserting
  `env SANDY_PANE_AGENT=<agent>` **before** `bash -c` leaves the last element unchanged.
- §282(1e) requires the log line `exec bash -c run-<first>` exactly for a headless
  combo, so that path takes `export SANDY_PANE_AGENT="$_first"` on the line before the
  unchanged `exec bash -c "$AGENT_CMD"`.
- `test_production_contracts.py::test_multi_agent_headless_dispatches_to_first_agent`
  spans the multi-agent marker to the `_agent_names=` line and asserts stdout. An
  export and an `unset` add no output.
- §80 counts `tmux (new-session|split-window)` lines and requires each to carry
  `-P -F`. §171(8) counts `tmux new-session -d -P -F` and `set-option -p
  …@sandy_pane_agent` lines in the single-agent block, and §171(9) checks the order of
  exact lines. Keep each spawn on one line, add no tmux call, and add the single-agent
  export as its own line right after `_agent="${_SANDY_AGENTS[0]}"`.
- The implementer runs §80, §171, §282 and the contracts group to confirm. `_cmdN` and
  `_sandy_build_agent_cmd` are untouched, so §106(9), §204, §209, §279 and §280 (which
  compare its output) are unaffected.

**F5. Real tmux semantics this relies on (not runnable here).**
- A pane's process gets the tmux server's global environment, which is copied from the
  client that started the server. So the single-agent export, made before the first
  `new-session`, reaches the pane, and also any window a user opens later in that
  session (tmux(1), "GLOBAL AND SESSION ENVIRONMENT").
- In a combo the export is **not** made globally. The `env` prefix is argv, so it does
  not depend on tmux's environment handling at all. `unset SANDY_PANE_AGENT` before the
  combo's first `new-session` keeps a forwarded value (e.g. through `SANDY_EXTRA_ENV`)
  out of the server's global environment, so a user's own window in a combo has no
  value and the helper refuses there instead of guessing.
- Not run here: no tmux is allowed in this sandbox. Planned from tmux(1) and the
  existing spawn code; the tests fake tmux.

**F6. The helpers' home and the precedents.**
- `generate_dockerfile_base` (~15798) writes a **quoted** heredoc (`<<'DOCKERFILE_BASE'`),
  so nothing in it is expanded. Each helper is a nested `RUN cat > /usr/local/bin/<name>
  <<'<TAG>' \` / `    && chmod 0755 /usr/local/bin/<name>` block.
- `sandy-await-input` (`AWAIT_INPUT_HELPER`, ~16377) is a `/bin/sh` no-op.
  `sandy-ask-guard` (`ASK_GUARD_HELPER`) and `sandy-claude-usage` are
  `#!/usr/bin/python3 -I`. The base image installs `python3` and coreutils (`date`,
  `timeout`).
- `sandy-claude-usage` reads the marker through an environment override,
  `MARKER = Path(os.environ.get("SANDY_USAGE_MARKER", "/etc/sandy-session.json"))`,
  documented nowhere but its code. That is the precedent for a test-only marker
  override.
- §289(1, 2) and §290 extract a helper with
  `re.search(r"<<'TAG' \\\n[^\n]*\n(.*?)\nTAG\n", text, re.S)`, run the real script,
  and check that its `RUN … && chmod 0755` pair sits inside `DOCKERFILE_BASE` before
  `ENV PATH=`. §304 follows them.
- Changing `Dockerfile.base` changes `BASE_HASH` (~25411). Each user's base image (then
  the agent images) rebuilds once on the first launch after upgrading, as for every
  helper added before.
- Every agent image is `FROM ${BASE_IMAGE_NAME}` (eight `FROM` lines), and skill layers
  are `FROM` agent images, so "every image" holds.

**F7. Python's JSON behaviour, checked in the scratch directory with python 3.13.5**
(trixie's python3 is 3.13; the base image is `debian:trixie-slim`):
- `json.loads('{"a":NaN}')` and `Infinity` are **accepted** by default. They must be
  refused with `parse_constant`.
- A **raw** ESC (or any raw C0) byte inside a string raises `JSONDecodeError: Invalid
  control character at: line 1 column 8`. Such input is refused as "not valid JSON"
  with that position, before any member is known. Only the escaped form `\u001b`
  reaches a field, where the field check names it. Both are tested.
- `"\ud800"` parses to a lone surrogate, and `.encode("utf-8")` then raises. It must be
  refused before writing.
- Duplicate keys: last wins, silently. Refuse them with `object_pairs_hook`
  ("fail loudly").
- `True == 1` and `isinstance(True, int)` are both true. A `v` check needs
  `type(v) is int and v == 1`.
- A UTF-8 BOM raises `Unexpected UTF-8 BOM`, so it is refused as "not valid JSON".
- `b"\xff".decode("utf-8")` raises, so invalid UTF-8 on stdin is refused.
- `os.replace(tmp, link)` replaces **the link itself**. The file the link pointed to
  is unchanged (checked: target still `T`, new name a regular file). `os.replace` onto
  a directory fails with `EISDIR` (21).
- `tempfile.mkstemp` opens with `O_CREAT|O_EXCL`, so it never follows a planted name.
- `date -u +%Y-%m-%dT%H:%M:%SZ` prints e.g. `2026-12-24T18:10:32Z`.

**F8. The live sandbox has its own marker.** `/etc/sandy-session.json` exists here (no
`brief_dir` today; `/opt/sandy/brief` is absent). A sandbox launched by 2.17.0 **will**
have a real, writable `/opt/sandy/brief`, and the developer's own `SANDY_AGENT` is in
the environment. Every test must run the helper with an environment built from
nothing: `env -i` style, `SANDY_BRIEF_MARKER` always set to a fixture path, and no
inherited `SANDY_*`. No test may run it with the default marker. The default path is
checked statically (§304(14)). This is the "tests inherit sandy env" trap.

**F9. Pre-approval (the comment's question).**
- Sandy itself pre-approves `sandy-await-input` as two exact strings in the policy
  settings (`"Bash(sandy-await-input)"`, ~32447; docs/guide/agents.md: "recognised,
  byte for byte"). That bears out the caller's report that approval is per exact
  command string.
- A brief on stdin always makes the command line differ (a heredoc or a pipe), so the
  stdin form cannot be pre-approved by an exact rule.
- A "staged file" form (`sandy-brief --staged`, reading a draft at a fixed path) is
  pre-approvable. But the agent must first write the draft, and in a prompted session
  a write to `/opt/sandy/brief` (outside the workspace) is itself prompted. That is the
  same one approval the caller pays today by writing `<agent>.json` directly.
- So a staged form saves no prompt unless sandy also pre-approves the write, which is
  #746's territory (and #746 runs only under `bypassPermissions`).
- Whether Claude Code's prefix rules (`Bash(sandy-brief:*)`) match a heredoc command
  was **not checked**: it needs a prompted Claude session, which this machine cannot
  drive. Planned from the caller's report and sandy's own exact-string precedent.

**F10. The consumer boundary.** §303(D2) fails if `sandy`, SPECIFICATION.md,
SPEC_INTROSPECTION.md or any `docs/guide/*.md` names `tidepool` or `sitrep`. The helper
and its docs describe sandy's contract only. Provenance "#745" is fine.

**Dead ends for the implementer.**
- Do not override `SANDY_AGENT` in a pane (F3: a published contract), and do not
  prefix the `bash -c` string (F4: breaks §282). Use the `env` argv prefix.
- Do not `export SANDY_PANE_AGENT` before a combo's first `new-session`: the tmux server
  would hand that one value to every later pane's environment (F5). The argv prefix
  wins over it for sandy's panes, but a user's own window would inherit a wrong name.
- Do not `mkdir` a missing brief directory. Its absence means a sandy older than
  2.17.0, or a path that is wrong. Say so and exit.
- Do not open the target to write it (`open(target, "w")`). That writes in place
  (a reader sees a partial file) and follows a link. Use `mkstemp` in the same
  directory and `os.replace`.
- Do not use `json.loads` defaults (NaN, duplicates) or `isinstance(v, int)` for `v`
  (F7).
- Do not let a test reach the real marker or `/opt/sandy/brief` (F8).
- Do not put the caps in the helper as `$_SANDY_BRIEF_FIELD_MAX`: the heredoc is quoted.
  Write the numbers, and let §304 check them against `sandy`'s constants by behaviour.

## 3. Files

| File | Change |
|---|---|
| `sandy` | (1) `generate_dockerfile_base`: a new `RUN cat > /usr/local/bin/sandy-brief <<'SANDY_BRIEF_HELPER' \` / `    && chmod 0755 /usr/local/bin/sandy-brief` block directly after the `AWAIT_INPUT_HELPER` block, with a three-line comment above it (what it is, #745, every image). The body is a `#!/usr/bin/python3 -I` script (section 4.1). (2) `generate_user_setup` heredoc: the single-agent export, the four combo `env` prefixes, the headless-combo export and the combo `unset` (section 4.3). Nothing else. |
| `templates/user-setup.sh.tmpl` | Regenerated with `bash test/regen-template.sh`, never by hand. |
| `test/run-tests.sh` | Two new sections at the end: **§304** (the helper) and **§305** (`SANDY_PANE_AGENT` in every pane). No existing section edited. |
| `SPECIFICATION.md` | A.1: the `sandy-brief` block (comment, `RUN` and `chmod` lines, `#!/usr/bin/python3 -I`, a one-line body summary, as `sandy-ask-guard` is shown). A.6 "Claude Code launch" bullet and §12's multi-agent paragraph: the `env SANDY_PANE_AGENT=<agent>` prefix and the single-agent export. "Pane-identity contract": a paragraph after the tables, **"Per-pane agent variable (2.17.0, #745)"** (section 4.3). The four numbered facts are not renumbered. C.11: a new sub-heading **"Writing a brief with `sandy-brief` (2.17.0, #745)"** with the helper's full contract (sections 4.1 and 4.2: input, checks, caps, stamp, target, write, exit codes). It says the host read is unchanged and trusts nothing the helper did. |
| `docs/guide/agents.md` | A new section **"Writing a status brief (`sandy-brief`, 2.17.0)"** after "Declaring a wait": one example (a heredoc piping the JSON), what it checks and cuts, where it writes, the exit codes, that it never prompts in a `bypassPermissions` session but asks for approval like any command when prompts are on (a brief can still be written directly as the file), and that in a combo each pane writes its own file. The "Multi-agent mode" section gets one sentence: each pane's process has `SANDY_PANE_AGENT` naming its agent. |
| `docs/guide/daemon.md` | In "What each agent says it is doing: status briefs (2.17.0)": one sentence that an agent can write its brief with `sandy-brief` (link to the agents guide section), which stamps `updated_at` and checks the format. |
| `docs/DESIGN-NOTES.md` | Under "Status briefs (2.17.0, #744)", a short entry "`sandy-brief` (#745)": why a new `SANDY_PANE_AGENT` and not a per-pane `SANDY_AGENT` (F3); why the `env` argv prefix (F4, F5); why stdin only (F9, Question 2); why strict input (Question 3); why `date -u` from `PATH` (testable, the issue's wording; not a trust boundary). |

**Not changed.** SPEC_INTROSPECTION.md: no introspection output, marker member or
`cli_flags` entry changes (`sandy-brief` is not a sandy flag), and the brief lists only
SPECIFICATION.md and docs/guide. `docs/guide/configuration.md`: no key and no flag.
README and CLAUDE.md: no rule or gotcha changes.

**Generated files.** `templates/user-setup.sh.tmpl` is regenerated by
`test/regen-template.sh`. No config key is added, so `test/regen-config-docs.sh --check`
and `test/regen-doctor.sh --check` stay clean. Run all three with `--check` before the
gate.

## 4. Interfaces

### 4.1 `sandy-brief` (in-container, `/usr/local/bin/sandy-brief`, mode 0755)

```
sandy-brief            # the brief as one JSON object on stdin
sandy-brief --help     # usage on stdout, exit 0 (also -h)
```

**Constants in the script** (written as numbers; §304 checks them by behaviour against
`sandy`'s `_SANDY_BRIEF_*`):

```python
AGENTS = ("claude", "gemini", "codex", "opencode", "grok", "mirror", "antigravity")
FIELDS = ("goal", "needs_you_text", "done", "now", "next")   # the reader's cap order
NEEDS = ("nothing", "blocking", "when_convenient")
FIELD_MAX, TOTAL_MAX = 300, 1000      # bytes of UTF-8
INPUT_MAX = 65536                      # bytes read from stdin
MARKER = os.environ.get("SANDY_BRIEF_MARKER") or "/etc/sandy-session.json"   # override: tests only
```

The forbidden characters are exactly the reader's set: every code point in
U+0000–U+001F, U+007F–U+009F, U+2028, U+2029, U+202A–U+202E and U+2066–U+2069.

**Exit codes.**

| code | meaning | stdout | stderr |
|---|---|---|---|
| `0` | the file was written (perhaps with cut text or a `null` stamp) | `sandy-brief: wrote <path>` | warnings only (`sandy-brief: warning: …`) |
| `1` | the input was refused | empty | one `sandy-brief: <problem>` line per problem, then `sandy-brief: nothing written` |
| `2` | usage: an argument other than `--help`/`-h`, or stdin is a terminal | empty | `sandy-brief: unknown argument: <arg> (the brief is read as JSON on stdin; see sandy-brief --help)` / `sandy-brief: the brief is read as JSON on stdin; pipe it in (see sandy-brief --help)` |
| `3` | no target: no brief directory, or no way to tell which agent this is | empty | one line naming the cause, then `sandy-brief: nothing written` |
| `4` | the write failed | empty | `sandy-brief: could not write <path>: <strerror>`, then `sandy-brief: nothing written` |

**Order of work.** Arguments, then the target (agent, then directory, exit 3 before
stdin is read), then stdin and every check (exit 1), then caps, then the stamp, then the
write. Nothing touches the brief directory before the write step.

**Agent** (first rule that applies):
1. `SANDY_PANE_AGENT` non-empty. It must be in `AGENTS`, else exit 3:
   `SANDY_PANE_AGENT=<value> is not an agent sandy runs (claude, gemini, codex, opencode, grok, mirror, antigravity)`.
2. `SANDY_AGENT` names exactly one entry after splitting on `,` and stripping spaces,
   and it is in `AGENTS`: that one.
3. `SANDY_AGENT` names several:
   `cannot tell which agent this is: SANDY_AGENT names several (<value>) and SANDY_PANE_AGENT is not set`,
   exit 3.
4. `SANDY_AGENT` unset or empty: `cannot tell which agent this is: SANDY_AGENT is not set (is this a sandy container?)`,
   exit 3. Set but not one agent name: the same message as rule 1, naming
   `SANDY_AGENT`, exit 3.

Every value echoed in a message goes through `json.dumps(value)[:80]`, so a hostile
value cannot put a control byte on the terminal.

**Brief directory** (first source that names one):
1. The marker: open `MARKER`; read at most 1 MiB; parse as a JSON object. If it has a
   `brief_dir` member that is a non-empty string, that is the candidate (source
   `the session marker`). A missing, unreadable or non-JSON marker, or one without
   `brief_dir` (a sandy older than 2.17.0), falls through.
2. `SANDY_BRIEF_DIR` non-empty: candidate (source `SANDY_BRIEF_DIR`).
3. Neither: exit 3,
   `no brief directory: <MARKER> has no brief_dir and SANDY_BRIEF_DIR is not set (this container was launched by a sandy older than 2.17.0)`.

The candidate must be an absolute path with no NUL that is an existing directory
(`os.path.isdir`), else exit 3:
`the brief directory <path> (from <source>) does not exist or is not a directory`.
A marker value that fails this check does **not** fall back to `SANDY_BRIEF_DIR`: the
marker is authoritative when it names a directory. The directory is never created.

**Input.**
- Read `INPUT_MAX + 1` bytes from `sys.stdin.buffer`. More than `INPUT_MAX`:
  `input is larger than 65536 bytes`.
- Decode strict UTF-8. On failure:
  `input is not valid UTF-8 (at byte <n>)`.
- Empty or whitespace only: `no input: pipe the brief as one JSON object on stdin`.
- `json.loads(text, parse_constant=<reject>, object_pairs_hook=<reject duplicates>)`.
  Errors, one line each:
  - parse error: `input is not valid JSON: <python's message>` (the message carries the
    line and column, including for a raw control byte);
  - NaN or Infinity: `input is not valid JSON: <NaN|Infinity> is not allowed`;
  - a duplicate key: `member "<k>" appears more than once`.
- Top level not an object: `input must be one JSON object (got <an array|a string|a number|true|false|null>)`.

**Members** (every problem is reported, then exit 1). Allowed: `v`, `goal`,
`needs_you_text`, `needs_you`, `done`, `now`, `next`, `updated_at`.
- Anything else: `unknown member "<k>" (allowed: v, goal, needs_you_text, needs_you, done, now, next, updated_at)`,
  one line per unknown member, in input order.
- `v`: optional. When present it must satisfy `type(v) is int and v == 1`, else
  `v must be the number 1 (got <json>)`. The file always gets `"v":1`.
- `updated_at`: ignored whatever it holds (any type). The helper stamps its own.
- `needs_you`: required, one of `NEEDS`.
  - Missing: `needs_you is required: one of "nothing", "blocking", "when_convenient"`.
  - Anything else: `needs_you must be one of "nothing", "blocking", "when_convenient" (got <json, first 40 chars>)`.
- Each of the five text fields: absent or `null` gives `null` in the file. Otherwise:
  - not a string: `<field> must be a string or null (got <a number|true|false|an object|an array>)`;
  - a lone surrogate: `<field> is not valid Unicode (a lone surrogate at character <n>)`;
  - a forbidden character: `<field> holds a control character U+<XXXX> at character <n>; a field is one line of plain text`.

  `<n>` is 1-based, counted in code points; only the first bad character of a field is
  named.

**Caps** (after every check has passed).
- Each string field is cut to `FIELD_MAX` bytes of UTF-8 on a code-point boundary.
  Warning: `sandy-brief: warning: <field> is <n> bytes; cut to <m> (a field holds at most 300 bytes)`.
- Then walk `FIELDS` in order with a running byte total. A field that would pass
  `TOTAL_MAX` is cut to what remains (possibly `""`, which stays a string, not `null`).
  Warning, one per field cut here:
  `sandy-brief: warning: <field> cut to <m> bytes (the five fields hold at most 1000 bytes together)`.
- `null` fields cost nothing.
- This is the reader's algorithm, so the reader finds nothing left to cut.

**Stamp.** Run `date -u +%Y-%m-%dT%H:%M:%SZ`, found on `PATH`, with stdin
`/dev/null`, a 5 s timeout, capturing stdout. Use the output (stripped) when the exit
code is 0 and it matches the reader's seconds form,
`^[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])T([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]Z$`.
Otherwise (non-zero exit, no `date`, a timeout, any other output) `updated_at` is `null`
and the helper warns
`sandy-brief: warning: could not read the clock (date -u failed); updated_at is null`.
That is still exit 0.

**Output file.** One line:
`json.dumps(obj, ensure_ascii=False, separators=(",", ":")) + "\n"`, encoded UTF-8,
members in C.11's order: `v`, `goal`, `needs_you_text`, `needs_you`, `done`, `now`,
`next`, `updated_at`. All five text members are always present (`null` when absent).
The largest possible file is about 2.2 KB (1000 bytes of `"` or `\` doubled by escaping,
plus the keys), well under the reader's 8192.

**Write.**
- `fd, tmp = tempfile.mkstemp(prefix="." + agent + ".json.", suffix=".tmp", dir=brief_dir)`.
- Write every byte, then `os.fchmod(fd, 0o644)`, `os.fsync(fd)`, close.
- `os.replace(tmp, brief_dir + "/" + agent + ".json")`.
- Any `OSError` at any step: unlink `tmp` if it was created (ignore errors), then exit 4.
  An existing `<agent>.json` is left as it was.
- Success: stdout `sandy-brief: wrote <brief_dir>/<agent>.json`, exit 0.

**`--help` text** (stdout, exit 0), at most about 15 lines. It says:
- the brief is read as one JSON object on stdin, in the format of SPECIFICATION.md
  Appendix C.11;
- the members, and that `needs_you` is required;
- the caps;
- `updated_at` is stamped;
- the target rule;
- the exit codes;
- an example heredoc.

### 4.2 Example (for the docs)

```sh
sandy-brief <<'EOF'
{"needs_you": "blocking",
 "goal": "Move the billing service to the new queue",
 "needs_you_text": "Choose between the two retry policies",
 "done": "Ported the producer", "now": "Porting the consumer", "next": "Run the load test"}
EOF
# -> sandy-brief: wrote /opt/sandy/brief/claude.json
```

### 4.3 `SANDY_PANE_AGENT` (in-container, set by `user-setup.sh`)

- **Single-agent branch**, the line after `_agent="${_SANDY_AGENTS[0]}"`:
  `export SANDY_PANE_AGENT="$_agent"`, with a comment (#745; the tmux server copies it
  to the pane).
- **Combo, headless**: `export SANDY_PANE_AGENT="$_first"` on the line before the
  unchanged `exec bash -c "$AGENT_CMD"`.
- **Combo, after the headless block** (before `_agent_names=`): `unset SANDY_PANE_AGENT`,
  with a comment (#745; the tmux server's global environment must not carry one name
  for every pane).
- **Combo, each spawn**: insert `env SANDY_PANE_AGENT="${_SANDY_AGENTS[N]}"` between
  `--` and `bash -c`. For example:
  `_p_id="$(tmux split-window -h -P -F '#{pane_id}' -t sandy -- env SANDY_PANE_AGENT="${_SANDY_AGENTS[1]}" bash -c "$_cmd1 2>&1")"`.
  Same on the `new-session` line (index 0) and the two other `split-window` lines
  (indices 2 and 3). Each stays one line.

**Contract text** (SPECIFICATION.md, after the Pane-identity tables):

> **Per-pane agent variable (2.17.0, #745).** Every process sandy starts for an agent
> has `SANDY_PANE_AGENT` set to that agent's name: each pane sandy creates, in single-
> and multi-agent mode, the headless run (in a combo, the first agent's), and `--remote`.
> `SANDY_AGENT` keeps the comma-separated list of fact 3. A pane sandy did not create (a
> user split, an agent-teams teammate) has it only in single-agent mode, where the tmux
> server carries it; in a combo it has none. A named Claude background session
> (`.sandy/sessions/`) is started before the panes and may not have it. Additive; a
> reader that finds it unset falls back to `SANDY_AGENT` when that names one agent.

## 5. Behaviour and edge cases

- **Nothing is written before every check passes.** The helper does not create the
  temp file until the output bytes are final. A refused run leaves the directory
  listing (dotfiles included) and every existing file (bytes and inode) as they were.
- **The marker wins over the variable when it names a directory.** A marker whose
  `brief_dir` is wrong is an error, not a fallback, so a brief never silently lands in
  a second directory.
- **Never creates the directory.** In a container launched by a sandy older than
  2.17.0, the image cannot have the helper anyway (it ships in the same base build). In
  practice exit 3 means a wrong `SANDY_BRIEF_DIR`, or the helper run outside sandy.
- **A link at `<agent>.json` is replaced, never written through** (`os.replace` renames
  over the link, F7). A directory at that name makes the rename fail: exit 4, the temp
  file removed. Inside the container the agent owns these entries anyway; this is
  CLAUDE.md's "never write through a link" applied to a container writer.
- **Atomic.** A reader sees the old file or the new one, whole: same-directory temp
  plus `rename(2)`. A helper killed between `mkstemp` and `os.replace` leaves a
  `.<agent>.json.*.tmp` file, which `--print-briefs` never reads (it opens only the
  seven fixed names). The helper does not sweep old temp files.
- **Concurrent writers** (two tool calls at once): each rename is whole; the last wins.
- **Shared uid.** Any process in the container can run the helper with any
  `SANDY_PANE_AGENT` and write any agent's file, exactly as it can write the file
  directly. The helper is a convenience and a format check, never a boundary. The host
  reader re-checks everything (step 27).
- **Control characters are refused, not replaced.** The reader replaces them for
  display. A writer that sends a newline or ESC has a bug the helper should surface.
  Line and paragraph separators and the bidi controls are refused for the same reason
  (they are on the reader's list).
- **Cutting is not refusing.** Text over a cap is cut and warned, with exit 0 (the
  brief's wording). A field cut to `""` by the brief cap stays a string.
- **`updated_at` from the input is ignored**, whatever its type, so a writer can send a
  file it read back. Unknown members are refused (Question 3).
- **The stamp comes from `date` on `PATH`.** An agent could shadow `date`, which only
  falsifies its own brief's time; `mtime` from the host reader is the check on that.
  When the clock cannot be read the file is still written, with `null`.
- **The marker override** (`SANDY_BRIEF_MARKER`) is for tests, as `SANDY_USAGE_MARKER` is
  for `sandy-claude-usage`. Pointing it elsewhere gains an agent nothing it could not do
  directly. Mention it in a code comment only, not in user docs.
- **Stdin a terminal**: exit 2 at once instead of waiting for input nobody will type.
- **Prompted sessions** (Question 2): `sandy-brief <<'EOF' …` asks for approval like
  any command when prompts are on. Under `bypassPermissions` (#746's case) it does not.
  A writer can still write the file directly; both paths meet the same reader.
- **Combo user windows**: no `SANDY_PANE_AGENT`, a list in `SANDY_AGENT`, so exit 3,
  never a guess. The same holds for an agent-teams teammate pane in a combo.
- **Portability.** The helper and the `user-setup.sh` lines run only in the Linux
  container. The test sections run on the host, on Linux and macOS:
  - no `timeout`, `stat -c` or `sed -i`; use `python3 -I` drivers;
  - canonicalize `mktemp -d` (`cd "$(mktemp -d)" && pwd -P`);
  - survive `set -euo pipefail` and the ERR trap;
  - unset inherited `SANDY_*`.

## 6. Questions for the operator

None changes a Decisions row. The plan is written for each recommendation.

1. **How a combo pane knows its own agent.**
   - **Options.**
     - (a) A new per-pane variable `SANDY_PANE_AGENT`, set by `user-setup.sh` in every
       pane, the headless run and `--remote`. `SANDY_AGENT` stays the list.
     - (b) Set `SANDY_AGENT` itself to the pane's agent in each pane. Fact 3 of the
       Pane-identity contract (stable, 2.4.0) publishes `SANDY_AGENT` in the container
       as the comma-separated spawn-order list, and in-pane tools may read it. Changing
       it is a breaking change to a published contract: a README `## Deprecated` entry
       and a major release.
     - (c) No launcher change: the helper asks tmux for `#{@sandy_pane_agent}` of
       `$TMUX_PANE`, using fact 2. It needs `TMUX`/`TMUX_PANE` to reach the tool's
       process, a bounded tmux call on every write, and fails in the headless and
       `--remote` runs (no tmux).
   - **Recommend (a).** It is additive, needs no IPC, survives detach, and meets the
     operator's intent (decision 2 on #744: "a writer never has to know its own file
     name"). The helper falls back to `SANDY_AGENT` when that names one agent, so a
     single-agent session works even where the variable is missing.
   - **Confidence:** medium-high. That each agent's tool subprocess inherits the
     variable is unverified here (Claude Code's Bash tool and Codex's shell tool pass
     the environment through by default; Codex's default excludes match `*KEY*`,
     `*SECRET*`, `*TOKEN*`, and `SANDY_PANE_AGENT` matches none of them).
   - **Reversal cost:** before 2.17.0 ships, small (the five `user-setup.sh` lines, the
     helper's rule 1, §305, the docs). After, the variable is a published contract
     entry (additive; removing it needs the deprecation process). Switching to (c)
     later is additive.

2. **Stdin only, or also a form that can be pre-approved** (the comment on #745).
   - **Options.**
     - (a) Stdin only.
     - (b) Add `sandy-brief --staged`: it reads a draft at a fixed path (for example
       `<brief_dir>/.<agent>.draft.json`), checks, stamps, writes `<agent>.json` and
       removes the draft. The command string is exact, so it can be pre-approved.
     - (c) Add the brief as one argv element (`sandy-brief '<json>'`). It is not an
       exact string either.
   - **Recommend (a).** Under (b) the agent must first write the draft, and in a
     prompted session a write outside the workspace is itself prompted. That is the
     same one approval a writer pays today by writing `<agent>.json` directly, so (b)
     saves nothing unless sandy also pre-approves that write. That is a policy question
     for #746, which runs only under `bypassPermissions`, where stdin does not prompt.
     Writing the file directly stays a supported path. The reader trusts neither.
   - **Confidence:** medium. Whether Claude Code's `Bash(sandy-brief:*)` prefix rule
     matches a heredoc command was not checked (F9).
   - **Reversal cost:** adding (b) later is additive. It touches the helper, its
     section of C.11, the agents guide and §304, and breaks no caller.

3. **How strict the input is.**
   - **Options.**
     - (a) Strict: unknown members refused, `needs_you` required, `v` optional but `1`
       when given, duplicates refused.
     - (b) Lenient: unknown members passed through into the file (C.11 lets a writer
       add members a reader ignores), with a warning. The helper would then also need
       a whole-file size cap.
     - (c) Lenient, and `needs_you` optional (`null`).
   - **Recommend (a).** A misspelt text member (`nxt`) would otherwise vanish from what
     the host shows, which is the "silent no-op" CLAUDE.md says to fail loudly on.
     Moving from strict to lenient later breaks no caller; the reverse would.
     `needs_you` is the member a reader acts on, so a brief without it is a writer's
     bug.
   - **Confidence:** medium.
   - **Reversal cost:** the helper's member check, a C.11 paragraph and two §304 cases.
     The helper ships in the image, so a change reaches users with the next build. No
     stored data is affected.

## 7. Tests

Two new sections at the end of `test/run-tests.sh`, checks named `§304(n)` and
`§305(n)`. Each section:
- runs on its own (`--sections`) and uses nothing another section defines;
- survives `set -euo pipefail` and the ERR trap;
- runs its drivers with `python3 -I` and an environment built from nothing (only
  `PATH`, `HOME`, `TMPDIR`, `LANG=C.UTF-8` and the variables each case sets; F8);
- ends with a `§NNN(0) the driver ran every case to its end` check that also requires a
  minimum number of result lines, as §289 and §290 do. This proves the probes ran.

**Fakes and real.** The helper is the **real** script, extracted from the `sandy`
heredoc by the §290 regex and run as `python3 -I <file>`.
- **Faked**:
  - the container: a temp brief directory stands in for `/opt/sandy/brief`, and a
    fixture marker file (`SANDY_BRIEF_MARKER`) stands in for `/etc/sandy-session.json`;
  - `date`: a stub on a `PATH` farm (all of the real `PATH` by symlink, with `date`
    replaced by a script that prints `$S304_DATE` and exits `$S304_DATE_RC`; for the
    "no date" case, a farm without `date`);
  - tmux (§305): a shell function like §282's, except that it **runs** each pane's argv
    after `--`, synchronously.
- **Real**: the helper, python 3, the filesystem, the `user-setup.sh` template slices,
  and `sandy --print-briefs --json` (node) for the round trip.

The live container's marker, brief directory and `SANDY_*` variables are never
reachable (F8).

### Brief acceptance criteria → checks

**A1. Shipped in every image, beside `sandy-await-input`.**
- §304(1) the heredoc is found and starts `#!/usr/bin/python3 -I`.
- §304(1b) inside `DOCKERFILE_BASE` the exact pair
  `RUN cat > /usr/local/bin/sandy-brief <<'SANDY_BRIEF_HELPER' \` +
  `    && chmod 0755 /usr/local/bin/sandy-brief` appears **after** the
  `AWAIT_INPUT_HELPER` closer and before `ENV PATH="`.
- §304(1c) every `FROM` of an agent Dockerfile generator in `sandy` is
  `FROM ${BASE_IMAGE_NAME}` or `FROM sandy-…`, never `debian`, except
  `generate_dockerfile_base` itself and the proxy's `golang`/`scratch` stages. That is
  "every agent image inherits it", by text.

*Static, against the real generator.* That the build installs and runs it is
**unverified here** (no Docker).

**A2. Input: JSON on stdin in step 27's format; `updated_at` optional and ignored.**
- §304(2) a valid brief (all five fields, `needs_you: "blocking"`, no `updated_at`,
  pretty-printed over several lines) gives:
  - exit 0 and stdout `sandy-brief: wrote <dir>/claude.json`;
  - empty stderr;
  - the directory holds exactly one entry, `claude.json`, and no `.tmp`;
  - the file is one line parsing to exactly
    `{"v":1,"goal":…,"needs_you_text":…,"needs_you":"blocking","done":…,"now":…,"next":…,"updated_at":"2026-12-24T10:00:00Z"}`
    (key order included), with the stub `date` printing that time.

  (M9.)
- §304(3) `updated_at` given as `"1999-01-01T00:00:00Z"`, as `5`, and as `null`: each
  is replaced by the stub's time, and nothing is refused.
- §304(4) `v` absent and `v: 1` both write `"v":1`. `v: 2`, `v: "1"`, `v: true` and
  `v: 1.0` each exit 1, naming `v`, with nothing written.

**A3. Stamp: UTC from the clock, or `null`.**
- §304(5) with the **real** `date` on `PATH`: `updated_at` matches the seconds regex and
  lies within ±5 s of the driver's own UTC time, read before and after the run.
  *Real clock.*
- §304(6) the stub `date` exits 1, prints `garbage`, or prints `2026-13-01T00:00:00Z`;
  and a farm with no `date`. Each gives exit 0, `"updated_at":null` in the file, and
  the clock warning on stderr. (M10.)

**A4. Checks: `needs_you` enum, each field a string or `null`, one line, no control
or ESC; anything else exits non-zero naming the field and writes nothing.**

Each case runs against a brief directory that already holds a known `claude.json`.
"Nothing written" means: exit code as stated, the listing (dotfiles included)
unchanged, and that file's bytes and inode unchanged.
- §304(7) `needs_you` `"urgent"`, `"Blocking"`, `1`, `null` and absent: exit 1, stderr
  names `needs_you`, nothing written. (M1.)
- §304(8) each of the five fields set in turn to `5`, `true`, `{}` and `[]`: exit 1,
  stderr names that field, nothing written. Each field `null` or absent writes `null`.
- §304(9) escaped control characters, in each field in turn:
  - each of `\u0000`, `\u0007`, `\u0009`, `\u000a` (a newline: "one line"), `\u001b`,
    `\u007f`, `\u009b`, a raw UTF-8 C1 (`\xc2\x9b`), `\u2028`, `\u2029`, `\u202e` and
    `\u2066` gives exit 1, stderr naming the field and `U+<XXXX>`, nothing written.
  - Two bad fields in one input give two problem lines.

  (M2.)
- §304(10) a **raw** ESC byte and a raw newline inside a string: exit 1,
  `input is not valid JSON` with a line and column, nothing written.
- §304(11) a lone surrogate (`"\ud800"`) in a field: exit 1, naming the field, nothing
  written.
- §304(12) the input as a whole. Each of these exits 1, naming the problem, with
  nothing written:
  - not JSON;
  - an empty stdin;
  - whitespace only;
  - a JSON array, string, `null` or number at the top;
  - `NaN`;
  - a duplicate `goal`;
  - an unknown member (`"nxt"`, named), and two unknown members (both named);
  - invalid UTF-8 (`\xff`) and a UTF-8 BOM;
  - 65537 bytes of input.

  (M11.)
- §304(13) an argument (`--agent`) gives exit 2. `--help` gives exit 0, the usage on
  stdout, and nothing written.

**A5. Caps: text over a cap is cut, with a warning on stderr.**
- §304(15) using the caps read from `sandy`'s `_SANDY_BRIEF_FIELD_MAX` and
  `_SANDY_BRIEF_TOTAL_MAX` (parsed from the script text, so a drift fails):
  - a field of exactly `FIELD_MAX` ASCII bytes is kept whole, with no warning;
  - `FIELD_MAX + 1` bytes is cut to `FIELD_MAX`, with exit 0 and a warning naming the
    field and both sizes;
  - `FIELD_MAX - 1` ASCII bytes plus `é` is cut to the ASCII part;
  - `FIELD_MAX - 2` bytes plus a 4-byte emoji is cut to `FIELD_MAX - 2`.

  (M3.)
- §304(16) five fields of `FIELD_MAX` bytes each: the file's five fields sum to
  `TOTAL_MAX` bytes; `goal`, `needs_you_text` and `done` are whole; `now` holds
  `TOTAL_MAX - 3*FIELD_MAX` bytes; `next` is `""` (a string). Two warnings, naming
  `now` and `next`. (M4.)
- §304(17) a 300-byte field of `"` characters and a 300-byte field of `\`: the file
  parses, its size is under 8192, and the fields are intact.

**A6. Target: `<brief_dir>/<agent>.json`; marker first, then `SANDY_BRIEF_DIR`; agent
from the pane's variable.**
- §304(18) the marker's `brief_dir` names dir A and `SANDY_BRIEF_DIR` names dir B: the
  file lands in A only. (M12.)
- §304(19) a marker without `brief_dir`, a marker that is not JSON, and no marker file:
  each writes into `SANDY_BRIEF_DIR`.
- §304(20) a marker whose `brief_dir` names a missing path, while `SANDY_BRIEF_DIR`
  names a valid dir: exit 3, the message names the path and "the session marker", and
  nothing is written anywhere. The missing path is **not** created.
- §304(21) agent resolution, each with an empty directory:
  - `SANDY_AGENT=codex` writes `codex.json`;
  - `SANDY_AGENT=claude,codex` with `SANDY_PANE_AGENT=codex` writes `codex.json` only;
  - `SANDY_AGENT=claude,codex` with no `SANDY_PANE_AGENT` gives exit 3, the message
    naming both, and nothing written;
  - `SANDY_PANE_AGENT=../x`, `SANDY_PANE_AGENT=all` and `SANDY_AGENT=bogus` give exit 3
    and nothing written;
  - no `SANDY_AGENT` gives exit 3.

  (M7.)
- §304(22) for each name in `sandy`'s `_SANDY_BRIEF_AGENTS` (parsed from the script),
  `SANDY_PANE_AGENT=<name>` writes `<name>.json`. So the helper's agent list cannot
  drift from the reader's.

**A7. No brief directory: says so, exits non-zero.**
- §304(23) a marker without `brief_dir` and no `SANDY_BRIEF_DIR`: exit 3; stderr names
  the marker path, `SANDY_BRIEF_DIR` and 2.17.0; nothing is created in the driver's
  work directory. (M13.)
- §304(23b) `SANDY_BRIEF_DIR` naming a regular file: exit 3.

**A8. Write: temp file in the same directory, then `mv`; a reader never sees a partial
file; exit 0 when written.**
- §304(24) **replace by rename**:
  - the driver opens the existing `claude.json`, runs the helper, and confirms the name
    now has a different inode;
  - the open descriptor still reads the old content whole;
  - the directory holds no `.tmp`.

  (M5.)
- §304(25) **a reader never sees a partial file**:
  - a reader thread opens and parses `claude.json` in a tight loop while the driver
    runs the helper 60 times, alternating two different briefs whose fields are about
    300 bytes;
  - every read parses as JSON and equals one of the two outputs;
  - there were at least 60 reads.

  Bounded: the driver stops after 30 s. (M5.)
- §304(26) **failure leaves the old file**:
  - the brief directory made read-only (`chmod 555`; skipped and counted when
    `id -u` is 0) gives exit 4, "could not write", the old file unchanged and no `.tmp`;
  - a **directory** planted at `codex.json` gives exit 4, the directory untouched, and
    no `.tmp` left.
- §304(27) a symlink at `claude.json` pointing to an outside canary file: exit 0, the
  name is now a regular file holding the new brief, and the canary is byte-identical.
- §304(28) the written file's mode is `0644` whatever the umask (the run uses
  `umask 077`).

**A9. Trust: step 27's read is unchanged and trusts nothing the helper did.**
- §304(R) **round trip through the real reader**. For the outputs of §304(2), (15),
  (16) and (17) and a brief with every field `null`:
  - copy the written file into `$SANDY_HOME/sandboxes/s304-0000aaaa/brief/claude.json`
    of a fixture home;
  - run `sandy --print-briefs --json` with a logging `docker` stub on `PATH`;
  - the element has no `reason`, `truncated: false`, `needs_you` and `updated_at` as
    written, and every field byte-identical to the helper's.

  This is the property that the helper's checks and caps are the reader's (C1). (M3,
  M4.)
- §304(R2) the reader still refuses what the helper never writes. This holds because
  `_sandy_brief_node_prog_v` and `_sandy_print_briefs` are byte-identical to `build`'s:
  the verifier diffs them (`git diff build -- sandy` shows no line inside those two
  functions). §303 runs unchanged in the gate.

**A10. Listed: SPECIFICATION.md and docs/guide.**
- §304(D1) docs presence, against the text:
  - SPECIFICATION.md A.1 names `sandy-brief` and `SANDY_BRIEF_HELPER`;
  - C.11 has a "`sandy-brief`" sub-heading naming the exit codes `0` to `4`, the caps
    300/1000, `SANDY_PANE_AGENT`, `needs_you` required, and "nothing written";
  - the Pane-identity section names `SANDY_PANE_AGENT` and 2.17.0;
  - `docs/guide/agents.md` has the `sandy-brief` section and names `SANDY_PANE_AGENT`;
  - `docs/guide/daemon.md` names `sandy-brief`.

  This guards the "Listed" criterion, not behaviour.
- §304(D2) no file among `sandy`, SPECIFICATION.md and `docs/guide/*.md` gains a
  consumer name: §303(D2) runs unchanged in the gate.

**A11. In a combo the agent name comes from the pane** (§305: `user-setup.sh`, real
template slices, fake tmux).
- §305(1) for each of `claude,codex`, `codex,gemini,opencode` and
  `claude,codex,opencode,grok` (interactive):
  - the multi-agent slice of `templates/user-setup.sh.tmpl` (cut as §282 cuts it) runs
    with `SANDY_AGENT=<combo>` exported, `SANDY_PANE_AGENT=bogus` exported, the fake
    tmux, and `_sandy_build_agent_cmd` stubbed to print a command that pipes a fixed
    brief into the **real extracted helper**, with the fixture marker naming a temp
    brief directory;
  - afterwards that directory holds exactly `<agent>.json` for each agent of the combo;
  - each pane's argv (as the fake recorded it) has `env SANDY_PANE_AGENT=<a>` where
    `<a>` is the agent its `@sandy_pane_agent` tag names.

  (M8.)
- §305(2) in the same runs, the fake tmux records `${SANDY_PANE_AGENT-unset}` in the
  caller's environment at each `new-session`: `unset`, so the server would carry no
  name.
- §305(3) a headless combo `claude,codex`: the fake `exec` runs its argv (then exits).
  Only `claude.json` is written, and the log still holds `exec bash -c …` (§282(1e)'s
  shape).
- §305(4) the single-agent block of the template (from `    # --- Single-agent launch ---`
  up to the multi-agent `else`, wrapped so it parses), with `SANDY_AGENT=codex`, run for
  daemon, foreground, headless and (`SANDY_AGENT=claude`) `SANDY_REMOTE_CONTROL=true`:
  - the tmux paths run the pane's argv through the fake and the pane writes
    `codex.json`;
  - the `exec` paths record `SANDY_PANE_AGENT` at the `exec` (`codex`, or `claude` for
    `--remote`).

  (M14.)
- §305(5) `bash test/regen-template.sh --check` exits 0, so the template the slices
  read is the heredoc's.

### Criteria added by this plan

- C1 (the helper's output is exactly what the reader publishes, uncut): §304(R).
- C2 (the helper's agent list and caps cannot drift from `sandy`'s): §304(15), (16),
  (22).
- C3 (strict JSON: NaN, duplicates, a BOM and a lone surrogate refused): §304(11), (12).
- C4 (a link at the target is replaced, never written through; mode 0644): §304(27),
  (28).
- C5 (a combo's tmux server carries no `SANDY_PANE_AGENT`): §305(2).
- C6 (the directory is never created): §304(20), (23).

### Faked or real, per criterion

| Criterion | Proof against |
|---|---|
| A1 shipped | the real generator text; a real image build is **unverified** (no Docker) |
| A2, A4, A5 input, checks, caps | the real helper under real python; the container is a temp directory |
| A3 stamp | real `date` (§304(5)) and a `date` stub (§304(6)) |
| A6, A7 target | the real helper, a fixture marker and environment |
| A8 write | the real helper and filesystem; the reader thread is the test's |
| A9 trust | real helper output read by the real `sandy --print-briefs` (node) |
| A10 docs | text |
| A11 combo | real template slices and the real helper; **tmux faked**; real tmux's environment for panes, and each agent's tool subprocess inheriting the variable, are **unverified here** |

**Unverified on this machine (for the operator's Mac run and a host session).**
- The base image build with the new heredoc.
- `sandy-brief` run by a real agent's tool in a real container, single and combo
  (`SANDY_PANE_AGENT` reaching Claude Code's Bash tool and Codex's shell).
- Real tmux handing the single-agent export to the pane.
- `chmod 555` on APFS in §304(26).
- The host sections under macOS bash 5 with BSD userland.

A host check the operator can run is:

```sh
SANDY_AGENT=claude,codex sandy
# then, in each pane's shell tool:
echo '{"needs_you":"nothing","now":"x"}' | sandy-brief
# then, on the host:
sandy --print-briefs --json
```

It should show two elements, `claude` and `codex`.

## 8. Verification

```sh
bash test/run-tests.sh --only host --sections '§304,§305,§282,§171,§80,§303,§289,§290'
bash test/run-tests.sh --only contracts
bash test/regen-template.sh --check && bash test/regen-config-docs.sh --check && bash test/regen-doctor.sh --check
bash test/lint-bash32.sh
bash test/run-tests.sh --host-only        # the gate, once, timeout 600000 ms
```

Read `.test_output/latest/host.log` for §304 and §305 check counts (non-zero) and
`TIMING`. Also confirm `git diff build -- sandy` touches no line inside
`_sandy_brief_node_prog_v` or `_sandy_print_briefs` (A9).

**Mutations.** Run each on a copy of the tree in the scratch directory, never this
checkout:
1. `df -h /tmp` first.
2. `mkdir M && cp -r sandy test templates docs SPECIFICATION.md SPEC_INTROSPECTION.md README.md CLAUDE.md install.sh doctor.sh M/`
   (about 10 MB; never `research/`).
3. Mutate `M/sandy`, then `bash M/test/regen-template.sh` for a `user-setup.sh` mutant.
4. Run `bash M/test/run-tests.sh --only host --sections '§304'` (or `§305`).

Each mutant must turn the named checks red:

| id | mutation | must fail |
|---|---|---|
| M1 | accept any string for `needs_you` | §304(7) |
| M2 | drop the forbidden-character check | §304(9) |
| M3 | `FIELD_MAX = 301`, or count code points instead of bytes | §304(15), §304(R) |
| M4 | drop the brief cap (`TOTAL_MAX` walk) | §304(16), §304(R) |
| M5 | write in place: `open(target, "w").write(out)` instead of `mkstemp` + `os.replace` | §304(24) (same inode); §304(25) may also catch it |
| M7 | ignore `SANDY_PANE_AGENT` (take the first entry of `SANDY_AGENT`) | §304(21), §305(1) |
| M8 | drop the `env SANDY_PANE_AGENT=…` prefix from one `split-window` line | §305(1) |
| M9 | keep the input's `updated_at` when given | §304(3) |
| M10 | write `time.strftime` local time instead of `date -u` | §304(6) (the stub is ignored) |
| M11 | `json.loads` with defaults (no `parse_constant`, no duplicate check) | §304(12) |
| M12 | read `SANDY_BRIEF_DIR` before the marker | §304(18) |
| M13 | `os.makedirs(candidate, exist_ok=True)` before the directory check | §304(20), §304(23) |
| M14 | drop the single-agent `export SANDY_PANE_AGENT` | §305(4) (the headless and `--remote` cases) |

Also confirm:
- each section's probes ran (the `(0)` checks' minimum line counts; no `set -u` death in
  a probe subshell);
- a deliberately wrong expected file makes §304(2) fail.

## 9. Deviations

1. **`SANDY_PANE_AGENT` instead of "the pane's `SANDY_AGENT`"** (Question 1, F3). No
   pane has its own `SANDY_AGENT`, and giving it one would change a published contract.
   This adds a launcher change (five lines in the `user-setup.sh` heredoc and the
   regenerated template) that the brief did not list.
2. **Exit codes 1 to 4**, not just "non-zero". Distinct codes let a skill tell "fix
   your input" (1) from "this session has no brief directory" (3) and from a write
   failure (4).
3. **Stricter than C.11 lets a writer be** (Question 3): unknown members are refused,
   `needs_you` is required, and duplicates, NaN and a BOM are refused.
4. **More characters refused than "control or ESC"**: line and paragraph separators,
   bidi controls and lone surrogates too. These are the reader's own list (F2), so the
   helper never writes what the reader would alter.
5. **Stdin only** (Question 2). There is no pre-approvable form in this step.
6. **A stdout confirmation line on success** (`sandy-brief: wrote <path>`), so the agent
   sees which file it wrote.
7. **No SPEC_INTROSPECTION.md change.** No introspection output changes; the brief
   lists SPECIFICATION.md and docs/guide only.

## 10. Out of scope

- Unprompted briefs, the default skill install, the standing instruction and the
  `SANDY_CLAUDE_BRIEF` key (#746, step 29).
- A pre-approvable form (`--staged`) and any policy-settings allow rule for
  `sandy-brief` (Question 2; #746 if wanted).
- `SANDY_PANE_AGENT` for named Claude background sessions in a combo (they start before
  the panes, through Claude Code's own job runner; documented as may-not-have-it).
- Per-named-session briefs (D30: a later, sandy-assigned name).
- Any change to `--print-briefs`, the brief mount or the marker (step 27).
- Telling the first caller's maintainers the helper shipped. That is outward, and the
  operator's.

## Dark-mode answers (2026-12-24)

Taken by the orchestrator in dark mode, recorded in `.step-decisions/dark-20261224-1710Z.md`; treat them as operator answers until the operator reviews them.

1. A combo pane learns its own agent from the new additive variable `SANDY_PANE_AGENT` (option a, as recommended). The brief's "the pane's `SANDY_AGENT`" is superseded by this; `SANDY_AGENT` and the Pane-identity contract are unchanged.
2. Stdin only; no `--staged` form in this cut (as recommended).
3. Strict input (as recommended): unknown members refused, `needs_you` required, `v` optional but `1` when given, duplicate keys refused.

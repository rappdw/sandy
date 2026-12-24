# Step 29: Unprompted status briefs: the brief skill by default, kept current in bypassPermissions sessions (#746)

Closes #746 (`Fixes #746`, per PLAN.md's "Which step closes which issue" table). Ships
in **2.17.0** (D30). New prose is labelled `(2.17.0, #746)`. `schema_version` stays `4`.

**Read this first.**

- **No operator decision is changed by this plan.** No row of the Decisions table, no
  security invariant, no compatibility rule and no record under `decisions/` moves. D18,
  D20 and D30 are followed as written.
- **The brief asks the planner to put the key's name and tier to the operator before
  implementing.** That is Question 1 below. The plan is written for the recommended answer.
- **One existing check has to change, which PLAN.md's conventions allow only when the brief
  names it (and it does not).** §293 runs the real `sandy --build-only` with every key at its
  default. It asserts exact counts of requests to `raw.githubusercontent.com` (§293(2) none,
  §293(3) exactly one) and "no lookup" with `SANDY_CLAUDE_DECIDE=0` (§293(10), (10b)). With
  `SANDY_CLAUDE_BRIEF` on by default, every one of those runs also fetches
  `skills/sitrep/SKILL.md`, and those checks fail even though decide-with-me behaves exactly
  as before. The plan adds one token, `SANDY_CLAUDE_BRIEF=0`, to `_s293_run`'s `env -i` line,
  so §293 tests decide-with-me alone, as it did before this step. No assertion is edited
  or weakened. The new §306 covers the two skills together. This is Question 4.
- **Two more questions (2 and 3) are put to the operator.** The plan is written for the
  recommended answer to each. All four are cheap to reverse before 2.17.0 ships.
- **Unverified here, for the operator's host check (§7):** that Claude Code reads
  `/etc/claude-code/CLAUDE.md`. Claude Code's documentation names that path for Linux, and
  the rig (F2) measured the same loader from the user tier, but this sandbox's
  `/etc/claude-code` is a read-only mount of its own policy, so the policy tier could not
  be measured.
- **No patch file is needed.** Nothing under `.claude/`, `.github/`, `.gitmodules` or
  `STEP-LOOP.md` changes.
- **Two measurement scripts** are kept beside this plan:
  `steps/29-unprompted-briefs.rig.py` (headless runs) and `steps/29-unprompted-briefs.tui.py`
  (`/clear` and `/compact` on a pty). They are not part of the product or the suite.

### Questions for the operator

**Question 1. The off switch's name and tier (the brief asks for this one).**
- **A (recommended, planned): `SANDY_CLAUDE_BRIEF`.** A bool, default `1`, passive-safe
  with no value gate, Claude-only, `since` 2.17.0, the pattern of `SANDY_CLAUDE_DECIDE`
  (D20). Turning it off loosens nothing. Turning it on from a workspace, against a host
  `0`, installs a skill and adds an instruction to write a file that the host already reads
  as untrusted (step 27). That is a convenience, not a capability, so no approval is needed.
- B: the same key on the privileged tier. A workspace could then never turn it on, at the
  cost of an approval prompt for something that loosens nothing.
- C: another name, such as `SANDY_CLAUDE_SITREP`. It names the skill rather than the
  contract, and the contract (the brief) is what other agents can follow too.
- Confidence: high. Reversing it: before 2.17.0 ships, a rename touches the metadata row,
  the passive list, the regenerated tables, the docs and §306 to §308. After it ships, a
  rename needs a deprecation (CLAUDE.md "Removal needs an announcement first").

**Question 2. Named Claude sessions in the same sandbox write the same `claude.json`.**
Named sessions (`.sandy/sessions/`, `claude --bg`) run in the agent container and read the
same `/etc/claude-code/CLAUDE.md`, and `sandy-brief` names the file from the agent
(`claude`), not from the session. So under bypass every Claude session in a sandbox
rewrites `claude.json`, and the last working turn of any of them wins. D30 already says
"one brief per agent per sandbox, `claude.json`", with a per-session name "added later,
assigned by sandy". Today the skill, invoked by hand in a named session, does the same.
- **A (recommended, planned): accept it and document it.** The brief shows the most recent
  working turn of any Claude session in that sandbox, until the per-session names D30
  anticipates exist.
- B: keep the instruction out of named sessions. Nothing distinguishes a named session's
  process today: no environment variable, and `claude --bg` sessions are started by Claude
  Code itself. It would need new plumbing, and that plumbing belongs with the per-session
  names.
- C: no instruction at all while any named session is declared. This loses the main
  session's brief to protect it.
- Confidence: medium. Reversing it: B or C later touches only the status-brief gate (§4.5)
  and §307.

**Question 3. The `sitrep` copy must carry the line `## Keeping the file current`.**
The brief's check list for the file is a regular file, at most 65536 bytes, and frontmatter
`name: sitrep`. The issue's 2026-12-23 comment from the skill's maintainers says that
heading is stable and that it defines "a turn that did work". It ships in thinkkit
v0.14.1, the current latest. v0.14.0 has looser wording. They ask that sandy check for the
heading, or word the instruction so that it works without it.
- **A (recommended, planned): check for it.** A `sitrep` file without that exact line is
  refused with a warning that names the cause, and sandy keeps the copy it holds. The
  instruction can then defer to the skill's definition (brief: "the skill's definition
  wins") knowing that the definition is there.
- B: check only what the brief lists. The instruction then rests on wording the skill may
  not carry.
- Confidence: medium. Reversing it: one condition in `_sandy_tkskill_valid` and §306(6c).

**Question 4. §293 gets `SANDY_CLAUDE_BRIEF=0` in its environment** (see the top note).
- **A (recommended, planned):** add the one token. Every §293 assertion keeps its meaning
  for decide-with-me, and §306 covers the shared lookup and both skills together.
- B: leave §293 alone and default the new key to `0`. That contradicts the brief ("the
  brief skill by default").
- C: rewrite §293's counts to expect a second skill. That edits many assertions instead
  of one environment token.
- Confidence: high. Reversing it: one token.

## 1. Outcome

A Claude session in a sandy sandbox has thinkkit's `sitrep` skill without any install step.
When it runs with permission prompts off (`SANDY_SKIP_PERMISSIONS=true`, the default, the
sessions whose marker says `"permission_mode": "bypassPermissions"`), it rewrites its
status brief through `sandy-brief` at the end of every turn that did work. Nobody has to
ask for it.

- **The skill.** The decide-with-me machinery (#705) now serves two skills from
  `rappdw/thinkkit` through one shared set of functions. Each launch makes **one** host-side
  `releases/latest` lookup for both. sandy fetches `skills/sitrep/SKILL.md` only for a new
  tag, checks it (a regular file, 1 to 65536 bytes, frontmatter `name: sitrep`, and a line
  `## Keeping the file current`), keeps it in `$SANDY_HOME/sitrep/`, and bakes it into
  `sandy-claude-code` and `sandy-full` as `/usr/local/share/sandy/sitrep/{SKILL.md,release,sha256}`
  with `LABEL sandy.sitrep_skill=<sha256>`. A change of content rebuilds the image; a new
  tag with the same content does not. At launch, `user-setup.sh` copies the skill into
  `~/.claude/skills/sitrep` with the base image's install helper, which now takes the skill
  name. It replaces only sandy's own copy and leaves a user's copy alone with a warning.
- **The standing instruction.** With Claude, the key on, the image carrying the sitrep
  label and prompts off, the launch writes `CLAUDE.md` beside `managed-settings.json` in
  the per-launch policy directory. That directory is already mounted read-only at
  `/etc/claude-code`, so the file is Claude Code's managed-policy memory file. A user's
  `claudeMdExcludes` cannot skip it, the agent cannot edit it, and the rig measured that
  it survives `/clear`, `/compact` and `--resume`, including a resume of a conversation
  started before the file existed. Its text (§4.4) names sandy's contract (`sandy-brief`,
  `brief_dir` in `/etc/sandy-session.json`, the format) and leaves "a turn that did work"
  to the skill.
- **The off switch.** `SANDY_CLAUDE_BRIEF=0` turns off the lookup, the install (sandy's
  own copy is removed) and the instruction. `SANDY_OFFLINE=1` skips the lookup only.
- **Cost (measured, F3):** each working turn gains one Bash call to `sandy-brief` and one
  more model round trip. That is about 200 to 300 output tokens plus one more read of the
  cached context, about $0.012 a working turn on Opus 5.5 in the rig's small context, and
  more in a large one. A turn that only answered a question gains nothing. The guide
  states this.

## 2. Findings

Read on branch `step-29-unprompted-briefs` at `ef15e71`. Line numbers drift, so search by
name.

**F1. The spec.** Read with `gh issue view -R rappdw/sandy 746 --comments`. The issue body
is the brief's source. Comment 1 (the skill's maintainers): the heading
`## Keeping the file current` is stable and defines a turn that did work. "The section
applies when the session's own instructions say to keep the status brief current, which
is the hook for this issue's standing instruction." `name: sitrep` stays, and the file is
about 8 KiB. Comment 2: v0.14.1 is released and carries the heading.

Checked from this machine (2026-12-24):
- `curl -fsS -o /dev/null --max-time 5 -w '%{redirect_url}' https://github.com/rappdw/thinkkit/releases/latest`
  prints `…/releases/tag/v0.14.1`.
- `https://raw.githubusercontent.com/rappdw/thinkkit/v0.14.1/skills/sitrep/SKILL.md`: 8581
  bytes, sha256 `61018283e4631a17d1704cef0fd7c58972373f5fcbc0b26723538cc9367b0d88`.
  Frontmatter `---` / `name: sitrep` / … / `---`. It has an exact line
  `## Keeping the file current`.

What the skill itself does matters here:
- Step 1 reads `/etc/sandy-session.json` with Read and notes `brief_dir` and
  `permission_mode`.
- Step 3 writes `claude.json` with the Write tool and a separate `date -u` Bash call.
- "Keeping the file current" applies when (a) the skill wrote the file and
  `permission_mode` was `bypassPermissions`, or (b) "the session's own instructions tell
  you to keep the status brief current".
- It does **not** mention `sandy-brief`. The standing instruction tells Claude to use
  `sandy-brief`, which is one call instead of two (Write plus `date`), and the rig shows
  Claude follows it (F3).

**F2. Where the instruction lives: measured, managed `CLAUDE.md` chosen.**

*Rig.* Real Claude Code 2.1.352, model `claude-opus-5-5`, scratch `CLAUDE_CONFIG_DIR`, the
session token taken from `/proc/<pid>/environ` and never printed, thinkkit v0.14.1's
`SKILL.md` in `~/.claude/skills/sitrep/`, the real `sandy-brief` (extracted from
`Dockerfile.base`) behind a wrapper that counts calls, and a fixture marker with
`brief_dir` passed through `SANDY_BRIEF_MARKER`. The marker path was replaced by the
fixture's in the skill copy and in the instruction. The instruction was put in the
**user-tier** `~/.claude/CLAUDE.md`, as the proxy for `/etc/claude-code/CLAUDE.md`, which
is read-only here.

*Dead end to avoid.* Claude Code refuses to load any `CLAUDE.md` under a session
scratchpad (`--debug-file` showed: "not loading …: it, or what it links to, is in a
session's scratchpad"). Rig runs must live outside it, for example in `/tmp/<own dir>`.

| Placement | Evidence | Verdict |
|---|---|---|
| `/etc/claude-code/CLAUDE.md` (managed policy memory, in the policy directory sandy already mounts `:ro`) | Docs (code.claude.com/docs/en/memory): the Linux managed path is `/etc/claude-code/CLAUDE.md`, and it "can't be excluded with `claudeMdExcludes`". The rig, with the same loader at the user tier: **TUI run** (`.tui.py`): working turn 1, then `/clear`, then working turn 2, then `/compact`, then working turn 3 gave `sandy-brief` call counts 1, 2, 3, and the brief file named `c.txt` at the end. **Resume** (`rig.py A`): a resumed working turn called `sandy-brief`. **Resume of a conversation begun without the file** (`rig.py C`): turn 1 had no instruction and no call; the file was then added; the resumed turn 2 called `sandy-brief`. So the memory file is re-read from disk on resume. | **Chosen.** It survives `/clear`, `/compact` and resume. It is out of the agent's reach, needs no new mount, does not collide with features' `agent_args`, and is per launch (#400). |
| `--append-system-prompt` in the agent command | Docs (cli-reference, "System prompt flags in resumed conversations"): the prompt is recorded on a conversation's first request, and a later launch's different text "takes effect once the conversation is compacted or when you start a new conversation". So a conversation begun before 2.17.0, resumed after, would not have it. Also, sandy's agent-args composition table (`_sandy_aa_compose_table`) exists because features already pass `--append-system-prompt-file`, and these flags are last-wins. | Rejected. |
| A `SessionStart` hook printing `additionalContext` | Docs: it runs on startup, resume, clear and compact. Not measured. | Workable, but it needs a hook command and puts the text into the conversation again at every source, for no gain over the memory file. |
| Only the skill's own trigger, with no sandy text | The skill's case (a) needs the skill to have been invoked once. Case (b) needs "the session's own instructions". | Not enough on its own: a brief would exist only after someone asked once. |

**F3. Behaviour and cost, measured** (the final §4.4 text; `rig.py`; Opus 5.5; costs are
Claude Code's `total_cost_usd`, which is cumulative in a session, so the deltas are given):

| Run | Turn | Tool calls | Model turns | Output tokens | Cache-read tokens | Turn cost |
|---|---|---|---|---|---|---|
| A (instruction) | 1 working | `Bash` (work), `Bash` (`sandy-brief`) | 3 | 504 | 60,406 | $0.026 |
| C turn 1 (no instruction) | 1 working | `Bash` (work) | 2 | 206 | 39,064 | $0.013 |
| A | 2 question only ("17 × 23") | none | 1 | 3 | 23,280 | $0.005 |
| A | 3 working, resumed | `Bash`, `Bash` (`sandy-brief`) | 3 | 377 | 70,215 | +$0.025 |
| B (no instruction) | 3 working, resumed | `Bash` | 2 | 173 | 39,413 | +$0.013 |

- Each brief was valid: `sandy-brief` exited 0, wrote `claude.json`, and `needs_you` was
  `nothing` with text that matched the work.
- A turn that only answered a question made no call, so the skill's definition was
  followed with no second definition from sandy.
- An earlier wording, which named the skill's heading, made Claude also run `Skill sitrep`
  once on the first working turn (5 model turns, about +3.6k context tokens). The final
  wording did not, in two runs. The guide says the skill may load once per conversation.
- Not measured: Sonnet or Haiku sessions, long contexts, a turn that ends `blocking`, or
  `sandy-await-input` ordering. The guide gives the cost as "one extra call and one model
  round trip per working turn" rather than a fixed price, with the rig's figure as an
  example.

**F4. The code as it is (decide-with-me, step 18 and its fixes):**
- **Constants** `_SANDY_DECIDE_REPO`, `_SANDY_DECIDE_FILE`, `_SANDY_DECIDE_MAX` (~line 515).
- **Host functions** (~20460-20640): `_sandy_decide_tag_ok`, `_sandy_decide_valid`
  (sets `_SANDY_DECIDE_WHY`), `_sandy_decide_select` (sets `_SANDY_DECIDE_SHA`, `_TAG`
  and `_DF`; the Dockerfile block is a quoted heredoc `DECIDE_DF` with `<TAG>`/`<SHA>`
  substituted), `_sandy_decide_refuse`, `_sandy_decide_put` and `_sandy_decide_refresh`.
  The refresh does its own `releases/latest` lookup.
- **Callers.** `ensure_agent_dockerfile` (~20645) calls `_sandy_decide_select` for the
  multi-agent and claude branches only. The refresh call site is ~23618, gated on not
  `_SANDY_APPROVE_PASS`, claude, `SANDY_CLAUDE_DECIDE != 0` and `SANDY_OFFLINE != 1`.
- **Both agent Dockerfiles** end `…chmod 0644 /etc/tmux.conf${_SANDY_DECIDE_DF:-}` then
  `WORKDIR /workspace` (`generate_dockerfile` ~16838, `generate_dockerfile_full` ~17253).
- **Install.** The base-image helper `sandy-decide-install SRC HOME MODE`
  (`DECIDE_INSTALL_HELPER` heredoc in `Dockerfile.base`, ~16705) has the paths and the
  record `~/.claude/.sandy-decide-with-me` hard-coded. `user-setup.sh` calls it between
  `# BEGIN decide-with-me install` and `# END decide-with-me install`.
- **The launch gate** `# BEGIN decide-with-me routing gate` … `# END` (~32638) reads
  `sandy.decide_skill` with `docker image inspect` and adds `-e SANDY_CLAUDE_DECIDE=0|1`.
  The policy block `# BEGIN claude policy settings` … `# END` writes
  `$(_sandy_launch_dir)/claude-policy/managed-settings.json` and mounts the **directory**
  at `/etc/claude-code:ro`. With `SANDY_SKIP_PERMISSIONS=true`, `_sandy_policy_skip=true`,
  so the directory is always written and mounted for a bypass Claude session.
- **The marker** sets `permission_mode` to `"bypassPermissions"` under exactly
  `_sandy_agent_has claude && SANDY_SKIP_PERMISSIONS == true` (~32200). The instruction's
  gate uses the same predicate.

**F5. What the existing tests constrain:**
- **§291** extracts the decide gate block and the policy block by their markers and runs
  them under `set -euo pipefail`. Its docker stub prints one label for every `image` call.
  It passes `_SANDY_DECIDE_SHA`. **§210** runs the policy block alone. So anything new that
  the policy block reads must default under `set -u` (`${_sandy_brief_instr:-false}`), and
  the sitrep label read must live in a **separate** block. Otherwise §291's stub answers it
  with the decide label, and §291(e) "no docker call with the key at 0" breaks.
- **§292** extracts the `DECIDE_INSTALL_HELPER` body (skipping the one line after the
  `RUN cat …` line) and the decide block of the template. It runs the helper with **three**
  arguments and exact decide-with-me messages. The helper's three-argument behaviour and
  messages must be byte-identical for `decide-with-me`.
- **§293**: see the top note. Its Dockerfile checks need `WORKDIR` straight after the decide
  `LABEL` (§293(1b), (13)), but only when no sitrep copy is held, which is always the case
  in §293 once the key is `0`. §293(15) needs the Dockerfile to be byte-identical to
  `generate_dockerfile` with no block.
- **Template budget.** `templates/user-setup.sh.tmpl` is 130230 bytes against a
  131072-byte argument limit (step 18 §A.6; #714), so about 840 bytes are free. The new
  block must stay under about 250 bytes.
- **Next free sections:** §306, §307 and §308 (§305 is step 28's).

**F6. A stale base image must not install sitrep as decide-with-me.** An older
`sandy-decide-install` ignores a fourth argument and would install the sitrep file under
`decide-with-me`. The new `user-setup.sh` line therefore calls the helper through a **new
name**, `/usr/local/bin/sandy-skill-install`, a symlink to `sandy-decide-install` that
only the new base image has, and tests `-x` on that name. A stale base lacks it, so sitrep
is skipped quietly. One body, no copy (the brief: "shared, not copied").

**F7. Not checked here (planned from the documents and the code):**
- The policy-tier `CLAUDE.md` load (host check, §7).
- A real image build and the in-container install (CI's container group, C13).
- macOS: the host-side code is the existing decide-with-me code, parameterised. It uses
  no new tools: `curl`, `awk`, `wc -c | tr -d ' '`, `mktemp` + `mv`, and `_sandy_file_sha256`.
- Real tmux and named sessions.

## 3. Files

| File | Change |
|---|---|
| `sandy` | (a) **Constants** (~515): keep `_SANDY_DECIDE_REPO` and `_SANDY_DECIDE_MAX` and add `_SANDY_TK_SKILLS="decide-with-me sitrep"` (the allowlist of thinkkit skills sandy bakes). `_SANDY_DECIDE_FILE` becomes the per-name path `skills/<name>/SKILL.md` built in the functions. Keep the variable if anything else reads it (grep). (b) **Shared host functions** replacing `_sandy_decide_*` (§4.1): `_sandy_tkskill_vars`, `_sandy_tkskill_valid`, `_sandy_tkskill_select`, `_sandy_tkskill_refuse`, `_sandy_tkskill_put`, `_sandy_tkskill_lookup` and `_sandy_tkskill_refresh`. `_sandy_decide_tag_ok` is kept (renamed `_sandy_tkskill_tag_ok` or kept, the implementer's choice). Nothing else calls the old names (grep `sandy` and `test/` before removing them). (c) **`ensure_agent_dockerfile`**: where it calls `_sandy_decide_select` (multi and claude), call `_sandy_tkskill_select decide-with-me` and then `_sandy_tkskill_select sitrep`. Reset both `_DF` variables at the top. (d) **`generate_dockerfile` and `generate_dockerfile_full`**: the chmod line ends `${_SANDY_DECIDE_DF:-}${_SANDY_SITREP_DF:-}`. (e) **Refresh call site** (~23618): §5.1. (f) **`Dockerfile.base`**: generalise the `DECIDE_INSTALL_HELPER` body to take an optional fourth argument NAME (§4.6). After that heredoc's `RUN`, add a separate line `RUN ln -s sandy-decide-install /usr/local/bin/sandy-skill-install`, and update the helper's comment block. (g) **`generate_user_setup` heredoc**: a new block `# BEGIN sitrep install` … `# END sitrep install` right after `# END decide-with-me install` (§4.6). (h) **A new launch block** `# BEGIN status brief gate` … `# END status brief gate`, after `# END decide-with-me routing gate` and before `# BEGIN claude policy settings`, with a comment above it (§4.5). (i) **Policy block**: write `CLAUDE.md` (§4.5). (j) **Key**: `SANDY_PASSIVE_KEYS` gains `SANDY_CLAUDE_BRIEF` right after `SANDY_CLAUDE_DECIDE`, and a metadata row (§4.7). (k) **Strings that list what offline skips** gain the sitrep skill: the `--no-update-check` `--help` line (~15381, "agent/skill-pack/decide-with-me/sitrep/sandy"), its `cli_flags` description (~7629), the offline `info` line (~22545) and the `SANDY_OFFLINE` metadata description (~6446). |
| `templates/user-setup.sh.tmpl` | Regenerated: `test/regen-template.sh`. Check `wc -c` stays below 131072. |
| `CLAUDE.md` (repository), `SPECIFICATION.md` key tables | Regenerated: `test/regen-config-docs.sh` (the passive-key AUTOGEN list and the key table). No other line of the repository's `CLAUDE.md` changes. |
| `test/run-tests.sh` | New sections §306, §307 and §308 (§6). The **only** edit to existing text: §293's `_s293_run` gains `SANDY_CLAUDE_BRIEF=0` in its `env -i` line, before `${envs[@]+…}` (Question 4). |
| `test/test_container.py` | Seed a sitrep fixture beside the decide-with-me one (`$SANDY_HOME/sitrep/<sha>.md`, `current` = `<sha> vTEST`). The body is `---\nname: sitrep\ndescription: Sandy container-test fixture.\n---\n\n## Keeping the file current\n\nFixture body.\n`. |
| `test/container_probe.py` | The sitrep checks (C13). |
| `SPECIFICATION.md` | §5: rename "The `decide-with-me` skill layer" to cover both skills ("The thinkkit skill layers (`decide-with-me` 2.15.0, `sitrep` 2.17.0)"), or add a sibling subsection for `sitrep` that defers to it; the rebuild-trigger sentence (~587) names both. §6 Skill Pack System: `sitrep` is not a pack either. §17: "sitrep skill updates (2.17.0, #746)": one shared lookup, the fetch, the extra heading rule, content-only rebuild, offline, the key. A.1: `sandy-skill-install` (the symlink) and the helper's NAME argument. A.2 and the full Dockerfile: the sitrep block after the decide block. A.6: "sitrep install" and the helper's NAME rules. C.2 (policy settings): the `CLAUDE.md` member of `/etc/claude-code`: when it is written, its exact text (§4.4), that it is managed memory (not excludable, survives `/clear`/`/compact`/resume, measured on 2.1.352 at the user tier), and that `managed-settings.json` is unchanged by it. C.8a: generalise to `$SANDY_HOME/<name>/` for both names, or add C.8b `$SANDY_HOME/sitrep/`. C.11 "Writing a brief with `sandy-brief`": one sentence that bypass Claude sessions are told to keep it current (§12 cross-reference). Appendix E env flags: `SANDY_CLAUDE_BRIEF=<0\|1>` beside `SANDY_CLAUDE_DECIDE` (~4094). The network-lookups table (~2504): the decide-with-me row becomes "thinkkit skills (decide-with-me, sitrep)", one lookup for both. |
| `SPEC_INTROSPECTION.md` | A versioning line: "`2.17.0` (#746): additive, so `schema_version` stays `4`. `config.passive_keys` gains `SANDY_CLAUDE_BRIEF`." |
| `docs/guide/agents.md` | A section "Unprompted status briefs (2.17.0)" after "Writing a status brief (`sandy-brief`, 2.17.0)": the `sitrep` skill by default (where it comes from, a user's own copy, the thinkkit plugin's `thinkkit:sitrep` coexisting); the standing instruction under bypass only, and why not with prompts on; what "a turn that did work" means (the skill's definition, in one sentence, quoted as the skill's); the measured cost (F3); named sessions sharing `claude.json` (Question 2); `SANDY_CLAUDE_BRIEF=0`. Extend the `decide-with-me` section's "Where it comes from" with one sentence that one lookup serves both skills. |
| `docs/guide/configuration.md` | A `SANDY_CLAUDE_BRIEF` row (§119 checks it), and "sitrep" added in the `SANDY_OFFLINE` and `--no-update-check` rows. |
| `docs/guide/daemon.md` | Fleet updates (~327): a changed `sitrep` also makes images stale. The briefs section (~175): a bypass Claude session keeps its brief current unprompted. |

`SANDY_VERSION` is unchanged (D5). `--print-schema` gains the key from the metadata row.

## 4. Interfaces

### 4.1 Shared host functions

```bash
# _sandy_tkskill_vars NAME -> 0 for a name in _SANDY_TK_SKILLS, else 1. Sets:
#   _TK_P      variable prefix: DECIDE for decide-with-me, SITREP for sitrep
#   _TK_LABEL  label key: decide (sandy.decide_skill) | sitrep (sandy.sitrep_skill)
#   _TK_ISSUE  "#705" | "#746"  (the Dockerfile comment)
#   _TK_FILE   skills/NAME/SKILL.md
#   _TK_DIR    $SANDY_HOME/NAME
#   _TK_LINE   a line the body must carry after the frontmatter: "" | "## Keeping the file current"

# _sandy_tkskill_valid NAME FILE -> 0 | 1; sets _SANDY_TK_WHY.
#   Today's _sandy_decide_valid rules with "name: NAME", plus, when _TK_LINE is
#   set, a line exactly _TK_LINE after the closing "---"
#   (why: "it has no line '## Keeping the file current'").
#   The frontmatter why reads "its frontmatter does not say name: NAME".

# _sandy_tkskill_select NAME -> always 0, no network. Sets _SANDY_<P>_SHA, _SANDY_<P>_TAG,
#   _SANDY_<P>_DF (printf -v). Today's _sandy_decide_select, with the cache dir and the
#   validator per name. A refusal warns unless _SANDY_TK_QUIET=1.

# _sandy_tkskill_lookup -> always 0. Memoised for the process: the first call runs
#   today's redirect curl once and sets _SANDY_TK_URL and _SANDY_TK_LOOKRC (curl's rc,
#   or 1 for an empty URL); later calls reuse them.

# _sandy_tkskill_refresh NAME -> always 0. Today's _sandy_decide_refresh with the lookup
#   replaced by _sandy_tkskill_lookup, and every path and message per name.
```

For `decide-with-me`, every message, every cache path and the Dockerfile block must be
**byte-identical** to today's (§293 and §292 run unchanged). The messages become templates
over NAME, for example `"$name: could not fetch $_TK_FILE from $_SANDY_DECIDE_REPO $tag (curl exit $rc); $keep."`
and `"$name skill: fetched from $_SANDY_DECIDE_REPO $tag."`.

Cache layout per name, as C.8a describes today: `$SANDY_HOME/<name>/` (0755, never a
link) holding `<sha>.md`, `current` (`<sha> <tag>`) and `checked` (`<tag>`).

### 4.2 The Dockerfile block (`_SANDY_SITREP_DF`)

The `DECIDE_DF` template generalised over NAME, ISSUE and LABEL. For sitrep:

```dockerfile
# sitrep skill (#746): rappdw/thinkkit <TAG>, checked and kept by sandy
# on the host; installed into ~/.claude/skills at launch by user-setup.sh. Last
# layer, so its content hash (also in the label) moves the build hash only when
# the file changes.
COPY sitrep/<SHA>.md /usr/local/share/sandy/sitrep/SKILL.md
RUN printf '%s\n' '<TAG>' > /usr/local/share/sandy/sitrep/release \
 && printf '%s\n' '<SHA>' > /usr/local/share/sandy/sitrep/sha256 \
 && chmod 0755 /usr/local/share/sandy /usr/local/share/sandy/sitrep \
 && chmod 0644 /usr/local/share/sandy/sitrep/SKILL.md /usr/local/share/sandy/sitrep/release /usr/local/share/sandy/sitrep/sha256
LABEL sandy.sitrep_skill=<SHA>
```

The order in both Dockerfiles is the decide block, then the sitrep block, then
`WORKDIR /workspace`. With neither copy held, the Dockerfile is byte-identical to today's.
With only decide-with-me held, it is byte-identical to today's with that copy.

### 4.3 Messages (new; sitrep's refresh messages are §4.1's templates with NAME=sitrep)

| Id | Where | Text |
|---|---|---|
| S-I2 | launch, key 0 | `SANDY_CLAUDE_BRIEF=0: the sitrep skill is not installed and the status brief is not kept current this launch.` |
| S-I3 | launch, key 1, prompts on, label valid | `SANDY_SKIP_PERMISSIONS=false: the status brief is not kept current unprompted (each refresh would ask for approval); ask for a sitrep to refresh it.` |
| S-W6 | launch, key 1, label missing or not 64 hex | `image <IMAGE_NAME> has no sitrep skill, so this launch does not install it or keep the status brief current: <cause>.` The cause is step 18's three causes with `_SANDY_SITREP_SHA` in place of `_SANDY_DECIDE_SHA`. |
| W7 (container) | the helper, NAME=sitrep | Today's W7 texts with `decide-with-me` replaced by `sitrep`, for example `~/.claude/skills/sitrep was not installed by sandy, or was changed since; left as it is. Remove it to get sandy's copy.` |

### 4.4 The standing instruction: `/etc/claude-code/CLAUDE.md`

Exactly this text, ending in one newline. It is the text F3 measured, with the real marker
path. Keep it in `sandy` as a quoted heredoc read with `IFS= read -r -d ''` (so nothing is
trimmed), written with `printf '%s'`:

````markdown
# Status brief (sandy)

This session runs under sandy with permission prompts off. Keep this session's status brief current: at the end of every turn that did work, as the last thing before you stop (before `sandy-await-input`, if you run it), rewrite the brief quietly, without printing it. The `sitrep` skill defines a turn that did work and what each line of the brief holds.

Write the brief with one Bash call that pipes one JSON object in sandy's brief format to `sandy-brief`:

    sandy-brief <<'BRIEF'
    {"v": 1, "needs_you": "nothing", "goal": "...", "needs_you_text": null, "done": "...", "now": "...", "next": "..."}
    BRIEF

`needs_you` is `nothing`, `blocking` or `when_convenient`; the five text fields are one line of plain text each. `sandy-brief` checks the object, stamps `updated_at`, and writes `<brief_dir>/<agent>.json`, where `brief_dir` is named in `/etc/sandy-session.json`. Use it rather than writing the file yourself. If it is missing or refuses, say so once and carry on.
````

(1006 bytes. It names sandy's contract: `sandy-brief`, `brief_dir`, the marker and the
format's members. It uses the skill only for the definition, which comes in through
the skill's documented trigger, "the session's own instructions tell you to keep the
status brief current".)

### 4.5 The status brief gate and the policy write

```bash
# BEGIN status brief gate
_sandy_brief_instr=false
_sandy_brief_text=""
if _sandy_agent_has claude; then
    if [ "${SANDY_CLAUDE_BRIEF:-1}" = 0 ]; then
        RUN_FLAGS+=(-e SANDY_CLAUDE_BRIEF=0); info "<S-I2>"
    else
        RUN_FLAGS+=(-e SANDY_CLAUDE_BRIEF=1)
        _sandy_brief_label="$(trap - ERR; docker image inspect -f '{{index .Config.Labels "sandy.sitrep_skill"}}' "$IMAGE_NAME" 2>/dev/null)" || _sandy_brief_label=""
        if [[ "$_sandy_brief_label" =~ ^[0-9a-f]{64}$ ]]; then
            if [ "${SANDY_SKIP_PERMISSIONS:-true}" = true ]; then
                _sandy_brief_instr=true
                IFS= read -r -d '' _sandy_brief_text <<'SANDY_BRIEF_INSTR' || true
<§4.4 text>
SANDY_BRIEF_INSTR
            else
                info "<S-I3>"
            fi
        else
            warn "<S-W6>"
        fi
        unset _sandy_brief_label
    fi
fi
# END status brief gate
```

Inside `# BEGIN claude policy settings`, right after `managed-settings.json` is written and
`chmod`ed and before the `RUN_FLAGS+=(-v …:/etc/claude-code:ro)` line:

```bash
if [ "${_sandy_brief_instr:-false}" = true ] && [ "$_sandy_policy_skip" = true ]; then
    printf '%s' "${_sandy_brief_text:-}" > "$_sandy_policy_dir/CLAUDE.md"
    chmod 0644 "$_sandy_policy_dir/CLAUDE.md"
fi
```

There is no new mount, no new `RUN_FLAGS` entry in the policy block, and no change to
`managed-settings.json`. With no Claude, there is no docker call, no flag and no file.

### 4.6 The install helper and the `user-setup.sh` block

`sandy-decide-install SRC HOME MODE [NAME]`. NAME defaults to `decide-with-me`. A NAME
outside `decide-with-me|sitrep` returns 0 at once, doing nothing. Then `D="$S/$NAME"`,
`M="$C/.sandy-$NAME"`, and every message with `decide-with-me` uses `$NAME`. Every rule
is otherwise today's (A.6). With three arguments, the behaviour and the bytes printed are
unchanged.

`Dockerfile.base`, after the helper's heredoc:

```dockerfile
# sandy-skill-install: the same helper under the name that takes NAME (2.17.0, #746);
# user-setup.sh tests this name, so a base image older than it installs no sitrep.
RUN ln -s sandy-decide-install /usr/local/bin/sandy-skill-install
```

The template block (it must fit the byte budget, F5):

```bash
# BEGIN sitrep install
if _sandy_has_claude && [ -x /usr/local/bin/sandy-skill-install ]; then /usr/local/bin/sandy-skill-install /usr/local/share/sandy/sitrep "$HOME" "${SANDY_CLAUDE_BRIEF:-}" sitrep || true; fi
# END sitrep install
```

The record file is `~/.claude/.sandy-sitrep`. A user's own `~/.claude/skills/sitrep` is
left alone with W7. MODE 0 removes only sandy's own copy. An older launcher passes no MODE,
so nothing happens.

### 4.7 The config key

`SANDY_CLAUDE_BRIEF|bool|1||2.17.0|stable|<description>`, on the passive list, with no value
gate. It is off only when exactly `0`. The description says:
- what it installs (thinkkit's `sitrep` skill from `rappdw/thinkkit`'s latest release:
  looked up on the host, one lookup shared with decide-with-me, the file fetched only when
  the tag is new, checked (a regular file of at most 65536 bytes, frontmatter
  `name: sitrep`, a line `## Keeping the file current`), baked into the Claude image, which
  rebuilds only when the content changes; nothing fetched in the container);
- the install into `~/.claude/skills/sitrep` (a user's own copy left alone with a warning);
- under `SANDY_SKIP_PERMISSIONS=true` (bypassPermissions) a managed `CLAUDE.md` asking
  Claude to rewrite its status brief through `sandy-brief` at the end of every turn that
  did work (one extra tool call per working turn), and never with prompts on;
- that `0` turns off the lookup, the install (sandy's own copy removed) and the
  instruction, and `SANDY_OFFLINE=1` skips only the lookup;
- Claude-only, passive-safe, default 1.

No new flag, exit code or introspection field. No marker field.

## 5. Behaviour and edge cases

### 5.1 Refresh call site

```bash
if [ -z "${_SANDY_APPROVE_PASS:-}" ] && _sandy_agent_has claude && [ "${SANDY_OFFLINE:-0}" != 1 ]; then
    [ "${SANDY_CLAUDE_DECIDE:-1}" = 0 ] || _sandy_tkskill_refresh decide-with-me
    [ "${SANDY_CLAUDE_BRIEF:-1}" = 0 ] || _sandy_tkskill_refresh sitrep
fi
```

- With both keys on there is **one** `releases/latest` request. With one key on there is
  one. With both at `0` there are none.
- A failed lookup gives each enabled skill its own W1 line, each naming its own "keep".
  That is two lines when both are on: accepted, because each tells what happens to a
  different skill.
- A sitrep fetch never touches decide-with-me's cache, and the reverse also holds. The
  `<name>/checked` and `current` files are separate.
- Under `set -e`, every new `[ … ] || …` is safe. `_sandy_tkskill_refresh` never returns
  non-zero.

### 5.2 Build

- Both selects run in `ensure_agent_dockerfile`. A changed sitrep copy changes the
  Dockerfile text and so `BUILD_HASH`, and the existing gated build does the rest.
- The image content never depends on `SANDY_CLAUDE_BRIEF` (step 18 §2.5). `sandy-full`
  carries whatever copies sandy holds, even for a combo without Claude.
- The base image changes (the generalised helper and the symlink), so every user's base,
  and then every agent image, rebuilds once on the first launch of 2.17.0. Steps 27 and 28
  already cause this in 2.17.0.

### 5.3 Install

- MODE comes from `-e SANDY_CLAUDE_BRIEF`, which the status brief gate sets for every
  Claude launch.
- A stale base image (no `sandy-skill-install`) skips sitrep quietly (F6). A stale agent
  image (no `/usr/local/share/sandy/sitrep`) installs nothing, and S-W6 says why.
- The link, user-copy and record rules are today's, applied per name.

### 5.4 The instruction

- It is written only when all of these hold: Claude is in the agent set, the key is on,
  the image's `sandy.sitrep_skill` label is valid, and `SANDY_SKIP_PERMISSIONS=true`. That
  is the same predicate the marker uses for `permission_mode`. The instruction never
  comes from the host cache alone, so the instruction and the installed skill come from
  the same image.
- **Headless and daemon** runs get it (a one-shot `-p` run rewrites the brief at its end).
- **Combos** get it in the policy directory, which only Claude reads. Claude's
  `sandy-brief` writes `claude.json` through `SANDY_PANE_AGENT=claude` (step 28).
- **A user's own `sitrep` copy** is left in force. The instruction still refers to "the
  `sitrep` skill", so the user's copy defines "did work" in that session. The guide says so.
- **The thinkkit plugin** may add `thinkkit:sitrep` beside it. That is harmless: the
  instruction asks for `sandy-brief`, not a skill call.
- **A session switched out of bypass mid-session** (Shift-Tab): the instruction stays, and
  each `sandy-brief` call then asks for approval. The guide says so. The marker's
  `permission_mode` also records only what sandy pinned at launch.
- **`SANDY_AGENT_ARGS` naming another `--permission-mode`**: the marker's predicate ignores
  this today and the instruction follows the marker. It is listed in the guide, not
  handled.
- **Named sessions** share `claude.json` (Question 2).
- **`--bare` or `CLAUDE_CODE_DISABLE_CLAUDE_MDS`**, if a user passes them, disable memory
  files, and the instruction with them. The docs say so (F2's memory page).
- **Trust.** The file is per launch (#400), read-only in the container, and holds only
  sandy's constant text. The brief the agent writes is still read on the host as
  untrusted (step 27), unchanged.

## 6. Tests

New host sections. Each one starts by unsetting the inherited `SANDY_*`, `CLAUDE_*`,
`ANTHROPIC_*` and its own prefix in its subprocess, uses its own
`$(cd "$(mktemp -d)" && pwd -P)`, survives `set -euo pipefail` and the ERR trap, has a
"(pre)" check proving that its extraction or driver ran, uses no `head` under pipefail and
no GNU-only tool, removes its files and unsets its names at the end, and passes
`test/lint-bash32.sh`. Check descriptions start `§30N(<n>)`.

- **§306: lookup, fetch, validation and the update check for both skills.** The real
  `sandy --build-only` runs as in §293, with its own stubs (sections share nothing). The
  stub `curl` logs every URL. It answers `releases/latest` with `$S306_REDIRECT`. A raw
  URL for `…/skills/decide-with-me/SKILL.md` copies `$S306_DBODY`, and one for
  `…/skills/sitrep/SKILL.md` copies `$S306_SBODY` (or exits `$S306_SRAW_RC` when set). It
  exits 0 for the reachability probes, or 7 under `S306_NET_DOWN=1`. The stub `docker` is
  §293's.
- **§307: the status brief gate and the policy write.** Extract
  `# BEGIN decide-with-me routing gate`, `# BEGIN status brief gate` and
  `# BEGIN claude policy settings` (each to its `# END`) and run them in that order, the
  way §291 does. The stub `docker` logs its calls and prints `$S307_SLABEL` when its argv
  contains `sandy.sitrep_skill`, and `$S307_DLABEL` otherwise. The section holds the
  expected §4.4 text as a literal and compares bytes.
- **§308: the install.** Extract the `DECIDE_INSTALL_HELPER` body, as §292 does, and the
  `# BEGIN sitrep install` block from `templates/user-setup.sh.tmpl`. Substitute
  `/usr/local/share/sandy/sitrep` with a scratch source and
  `/usr/local/bin/sandy-skill-install` with the extracted helper's path. Add a
  `sha256sum` shim on macOS.

Fakes: GitHub and thinkkit (the stub `curl` in §306), docker (stubs in §306 and §307), and
the container (the extracted helper run on the host in §308). Real: sandy itself, the
extracted blocks, python3 and jq. Claude Code's behaviour is shown by the rig (F2, F3: real
Claude Code 2.1.352 at the user memory tier). The policy tier is the host check.

| # | Criterion (brief, or *added*) | Proof | Fake / real |
|---|---|---|---|
| C1 | **Skill by default: fetched, checked and baked** | §306(1): fresh home, both keys default, redirect `…/tag/v1`, valid bodies. **Exactly one** `releases/latest` line in the curl log. One raw request for each skill. `$SANDY_HOME/sitrep/<sha>.md` equals the sitrep body and `current` = `<sha> v1`. The Dockerfile has the decide block, then the sitrep block (`COPY sitrep/<sha>.md /usr/local/share/sandy/sitrep/SKILL.md`, `'v1' > /usr/local/share/sandy/sitrep/release`, `LABEL sandy.sitrep_skill=<sha>`), and `WORKDIR /workspace` is the line right after the sitrep `LABEL`. A `docker build … -t sandy-claude-code` ran. I1 for sitrep: `sitrep skill: fetched from rappdw/thinkkit v1.` §306(13): `SANDY_AGENT=claude,codex`: `Dockerfile.full` has the identical sitrep block. | stub; real sandy |
| C2 | **Validation**: a regular file, at most 65536 bytes, frontmatter `name: sitrep` (*and* the heading, Question 3) | §306(6a–6e), each in a fresh home with a new tag, with sitrep bodies of: 65537 bytes; `name: decide-with-me`; no frontmatter; `name: sitrep` outside the frontmatter; a valid frontmatter **without** the heading line (6c'); empty. Each gives rc 0, a sitrep W4 with the matching why (`its frontmatter does not say name: sitrep`, `it has no line '## Keeping the file current'`, …), no `sitrep/<sha>.md`, no `sitrep/current`, no `sitrep` line in the Dockerfile, and the build still ran. The decide block is **still** present (the skills are independent). §306(6f) CONTROL: exactly 65536 bytes with frontmatter and heading is accepted. §306(12): a cached sitrep copy whose byte changed is refused under `--no-update-check` with W5 naming the sitrep path, and the Dockerfile has no sitrep block. | stub |
| C3 | **The image rebuilds only on a content change** | §306(2): the same tag again: one lookup, **no** raw request, no `docker build`. §306(3): tag `v2` with the same sitrep body and the same decide body: one raw request for each skill (each with `/v2/`), no build, `sitrep/current` still `<sha> v1`, `sitrep/checked` = `v2`, Dockerfile byte-identical. §306(4): tag `v3` with only the **sitrep** body changed: a build ran, the Dockerfile has the new sitrep sha and `'v3'`, the decide block is unchanged, and I1b for sitrep is printed. | stub |
| C4 | **`SANDY_OFFLINE=1`: no lookup** | §306(9): `SANDY_OFFLINE=1`, and separately `--no-update-check`: no `rappdw/thinkkit` and no `raw.githubusercontent.com` in the curl log, and both cached copies still select (the Dockerfile is unchanged from the previous run). | stub |
| C5 | **Key at `0`: no lookup** (the first of the three) | §306(10): `SANDY_CLAUDE_BRIEF=0`: one lookup (decide-with-me is still on), a decide raw request on a new tag, **no** `skills/sitrep` request, and no `$SANDY_HOME/sitrep`. §306(10b): the key `0` in a **workspace** `.sandy/config`, with no approval variable set: honoured (passive), the same result. §306(10c): `SANDY_CLAUDE_BRIEF=0 SANDY_CLAUDE_DECIDE=0`: no `rappdw/thinkkit` request at all. §306(10d): `SANDY_CLAUDE_DECIDE=0` alone: one lookup and the sitrep request only. | stub |
| C6 | **Key at `0`: no install, sandy's copy removed** (the second) | §308(10): MODE 0 removes sandy's `~/.claude/skills/sitrep` and `~/.claude/.sandy-sitrep`. §308(11): MODE 0 leaves a user's copy byte-identical and silent. | extracted real helper |
| C7 | **Key at `0`: no instruction** (the third) | §307(c): `(claude, BRIEF=0, sitrep label valid, skip=true)`: no `CLAUDE.md` in the policy directory, flags contain `-e SANDY_CLAUDE_BRIEF=0`, the docker log has **no** `sandy.sitrep_skill` call, and S-I2 is printed. | stub docker; real blocks |
| C8 | **Key at `1` under bypass: skill installed and instruction present** | Install: §308(1): fresh home, MODE 1, NAME sitrep: `~/.claude/skills/sitrep/SKILL.md` equals the source, mode 0644, `~/.claude/.sandy-sitrep` = sha, no output, rc 0. §308(2): run again: same inode. §308(3): the source changed: replaced. Instruction: §307(a): `(claude, BRIEF=1, label valid, skip=true, act=1)`: `<launch>/claude-policy/CLAUDE.md` exists, is byte-identical to §4.4's text, mode 0644, sits in the directory the flags mount at `/etc/claude-code:ro`, and the flags contain `-e SANDY_CLAUDE_BRIEF=1`. §307(a2): `managed-settings.json` is byte-identical to the same case with `BRIEF=0` (the instruction changes no setting). §307(a3): `(skip=true, act=0, DECIDE=0)`: the file is still written (the policy directory exists because of skip). | extracted real blocks and helper; stub docker |
| C9 | **Prompts on: no instruction** | §307(b): `(claude, BRIEF=1, label valid, skip=false, act=1)`: no `CLAUDE.md`, S-I3 printed, and the flag is `-e SANDY_CLAUDE_BRIEF=1` (the skill is still installed). §307(b2): `(skip=false, act=0, DECIDE=0)`: no policy directory at all (§210(6)'s property holds with the new key). | stub; real |
| C10 | **A user's own `sitrep`: left alone with a warning** | §308(4): a user's `~/.claude/skills/sitrep/SKILL.md` with no record: byte-identical afterwards, and stderr has `~/.claude/skills/sitrep was not installed by sandy, or was changed since; left as it is. Remove it to get sandy's copy.` §308(5): sandy's copy edited afterwards: left alone, the same warning. §308(6)–(8): a link at `~/.claude/skills`, at `…/sitrep`, at `…/sitrep/SKILL.md`: the target is unchanged, the link is still a link, and W7-link names the path. | extracted real helper |
| C11 | **The instruction only from the image's skill** | §307(d): label `""`, `abc`, and two shas on two lines: no `CLAUDE.md`, and S-W6 printed. §307(e): no Claude: no `-e SANDY_CLAUDE_BRIEF`, no docker call, no `CLAUDE.md`. | stub |
| C12 | **Shared, not copied** (brief: "The fetch, check and bake code is shared") | §306(1)'s single lookup proves the shared lookup. §306(14): `grep -c` on `sandy` for `releases/latest"` lines run by curl (the `-w '%{redirect_url}'` call) is exactly 1, and the `DECIDE_INSTALL_HELPER` heredoc is the only install body (`grep -c '^_sandy_decide_install() {'` = 1, and the symlink `RUN ln -s sandy-decide-install /usr/local/bin/sandy-skill-install` is present inside `Dockerfile.base`). This is a structural check, backed by C1 and C3's behaviour. | real source |
| C13 *(added)* | **Real image, real install** (Docker host, CI container group) | `container_probe.py`: `/usr/local/share/sandy/sitrep/{SKILL.md,release,sha256}` exist and the hash matches; `~/.claude/skills/sitrep/SKILL.md` equals it; `~/.claude/.sandy-sitrep` = the sha; `/usr/local/bin/sandy-skill-install` is executable; and, because the container test runs with skip permissions on, `/etc/claude-code/CLAUDE.md` exists and contains `sandy-brief` and `brief_dir`. A missing piece is a failed `check(...)`, not an exception. Fixture seeded in `test_container.py`. | **real image**, Docker host only; not runnable here |
| C14 *(added)* | **decide-with-me unchanged** | §292 and §293 (with only the §293 environment token) and §291 and §210 pass unedited. §306(15): with neither copy held and `--no-update-check`, the generated `Dockerfile` equals `generate_dockerfile`'s output with both `_DF` unset. §306(16): with only a decide copy held (`SANDY_CLAUDE_BRIEF=0`), the Dockerfile's last lines before `WORKDIR` are exactly today's decide block (compare with the block `_sandy_tkskill_select decide-with-me` builds, extracted and run as §293(15) runs `generate_dockerfile`). §308(12): the helper run with three arguments and with `… decide-with-me` as the fourth gives identical files and output. §308(13): NAME `../x` or `other` does nothing and prints nothing. | real |
| C15 *(added)* | **A stale base installs no sitrep** | §308(14): the template's sitrep block run with no `sandy-skill-install` at the substituted path (the file absent) creates nothing and prints nothing, rc 0. | extracted real block |
| C16 | **Off switch metadata, docs, generated files** | §306(k): `SANDY_CLAUDE_BRIEF` is in the passive list right after `SANDY_CLAUDE_DECIDE`, and the metadata row starts `SANDY_CLAUDE_BRIEF\|bool\|1\|\|2.17.0\|stable\|`. §119 (existing) checks the configuration.md row. `bash test/regen-config-docs.sh --check`, `bash test/regen-template.sh --check`, `bash test/regen-doctor.sh --check`. §306(docs): SPECIFICATION.md names `sandy.sitrep_skill`, `/usr/local/share/sandy/sitrep`, `sandy-skill-install`, `/etc/claude-code/CLAUDE.md` and `SANDY_CLAUDE_BRIEF`; docs/guide/agents.md names `SANDY_CLAUDE_BRIEF` and `sitrep`; daemon.md names `sitrep`. These are presence checks only; C1 to C15 prove the behaviour. `wc -c templates/user-setup.sh.tmpl` < 131072 (§308(pre2)). | real |
| C17 | **Cost measured on a real session and stated in the guide** | F3 (rig: real Claude Code 2.1.352, Opus 5.5, user memory tier). The guide states it (C16 docs check: agents.md mentions "one extra" tool call). | **real Claude Code**, user tier |
| C18 | **Survives `/clear` and resume** (the brief's placement criterion) | F2: TUI rig (`/clear`, `/compact`) and headless rig (resume, and a resume of a conversation begun before the file existed). Host check for the policy tier (§7). | real Claude Code, user tier; policy tier **unverified** |

## 7. Verification

Run one suite at a time:

```sh
bash test/run-tests.sh --only host --sections '306,307,308'
bash test/run-tests.sh --only host --sections '210,291,292,293,119,89'
bash test/regen-config-docs.sh --check && bash test/regen-template.sh --check && bash test/regen-doctor.sh --check
wc -c templates/user-setup.sh.tmpl          # below 131072
bash test/run-tests.sh --host-only          # the gate, once, with a 600000 ms timeout
```

Read the diff to §293: the only change is `SANDY_CLAUDE_BRIEF=0` on `_s293_run`'s `env -i`
line.

Mutations: on a **scratch copy of the tree**, never this checkout. Check `df -h /tmp` first
and copy without `.git` and `.test_output`. For mutations in the user-setup heredoc, run
`test/regen-template.sh` in the copy. Each mutation must make the named check fail:

| Mutation | Expected to fail |
|---|---|
| M1 the refresh call site ignores `SANDY_CLAUDE_BRIEF` | §306(10) |
| M2 no memo: the lookup runs once per skill | §306(1) (two lookups) |
| M3 the sitrep validator drops the heading rule | §306(6c') |
| M4 the sitrep validator checks `name: decide-with-me` (a wrong per-name value) | §306(6b) or §306(1) |
| M5 the update check compares the tag, not the content | §306(3) |
| M6 the sitrep block is omitted from `generate_dockerfile_full` | §306(13) |
| M7 the gate writes the instruction with prompts on | §307(b) |
| M8 the gate ignores the label (instruction whenever the key is on) | §307(d) |
| M9 the gate reads the label with the key at `0` | §307(c) (a docker call) |
| M10 the policy write drops a byte of the text, or writes it without the newline | §307(a) |
| M11 the helper ignores NAME (always `decide-with-me`) | §308(1) |
| M12 the helper drops the user-copy test | §308(4) |
| M13 MODE 0 does nothing | §308(10) |
| M14 the template block tests `sandy-decide-install` instead of `sandy-skill-install` | §308(14) |
| M15 the helper accepts any NAME | §308(13) |
| M16 decide's message template changes by one word | §293(5) |

Also confirm that each section's "(pre)" check fails when its extraction marker is renamed
in the copy.

**Host check (operator, before promoting `build`; a real Claude login on a Docker host):**

```sh
gh pr checkout <N> --force
bash sandy --rebuild    # expect "sitrep skill: fetched from rappdw/thinkkit v0.14.1."
docker image inspect -f '{{index .Config.Labels "sandy.sitrep_skill"}}' sandy-claude-code   # 61018283… for v0.14.1
sandy                   # in a scratch workspace, default SANDY_SKIP_PERMISSIONS
```

In the session:
1. `cat /etc/claude-code/CLAUDE.md` shows the §4.4 text, and `ls ~/.claude/skills/sitrep`
   shows `SKILL.md`.
2. Ask: "create a file a.txt containing one". After the turn, on the host,
   `sandy --print-briefs --json --workspace <ws>` shows a `claude` brief with a fresh
   `updated_at`. **This is the policy-tier proof.** If no brief appears, keep the pull
   request open: the fallback placement (a `SessionStart` hook, F2) needs the operator's go.
3. Ask "what is 17 times 23?". `updated_at` does not move.
4. `/clear`, then ask for another file. `updated_at` moves.
5. Relaunch with `SANDY_SKIP_PERMISSIONS=false`: there is no `/etc/claude-code/CLAUDE.md`,
   and the skill is still in `~/.claude/skills/sitrep`.
6. Relaunch with `SANDY_CLAUDE_BRIEF=0`: `~/.claude/skills/sitrep` is gone, and there is no
   `CLAUDE.md`.

Rig re-measure, for example on a Claude Code bump: copy the two `steps/29-unprompted-briefs.*.py`
scripts and the §4.4 text into a directory outside any session scratchpad, and follow the
header of `rig.py`.

**macOS (unverified here):** the host-side changes are the parameterised decide-with-me
code with no new tools. §306 and §308 run on the Mac host, and §308 needs the `sha256sum`
shim.

## 8. Deviations

- **§293 gets one environment token** (Question 4). This is an edit to an existing test the
  brief does not name, made so that §293 keeps testing what it tested.
- **The sitrep file must also carry `## Keeping the file current`** (Question 3), beyond the
  brief's check list.
- **The instruction is a managed-policy `CLAUDE.md`**, written beside `managed-settings.json`
  in the existing per-launch policy directory. The brief left the place to the planner,
  "measured". The policy tier itself is the host check (top note).
- **The instruction refers to "the `sitrep` skill" by name** for the definition of a turn
  that did work. The brief asks that the wording name sandy's contract, not one skill's
  internals, and also that "the skill's definition wins". The wording names the contract
  for the *how* (`sandy-brief`, `brief_dir`, the format) and names the skill only as the
  source of the definition. It does not quote or name the skill's sections.
- **The install helper keeps its name** and gains a symlink, `sandy-skill-install`, rather
  than being renamed. The reason is that §292 and A.6 use the old name, and the new name
  guards against stale base images (F6).
- **Two W1 lines when the lookup fails with both skills on** (§5.1).
- **Named sessions share `claude.json`** (Question 2): documented, not prevented.
- **The cost is stated as "one extra call and one model round trip per working turn"**, with
  the rig's Opus figure as an example, not as a price.

## 9. Out of scope

- Per-session brief names for named Claude sessions (D30, "may be added later").
- Instructions for agents other than Claude (Codex, Gemini, Antigravity, …). They can
  follow the same contract, and nothing here prevents it.
- An allow rule for `sandy-brief` in prompted sessions (step 28's Question 2; prompts-on
  sessions get no instruction).
- Reporting the skill's tag or the instruction in `--print-state` or the marker.
- A `SessionStart` hook fallback (only if the host check fails, and only with the
  operator's go).
- Single-layer (cached) rebuilds (step 18, Question 1, option B).

## Dark-mode answers (2026-12-24)

Taken by the orchestrator in dark mode, recorded in `.step-decisions/dark-20261224-1710Z.md`; treat them as operator answers until the operator reviews them.

1. The off switch is `SANDY_CLAUDE_BRIEF`: bool, default `1`, passive-safe with no value gate, Claude-only, since 2.17.0 (as recommended).
2. Named Claude sessions in one sandbox share `claude.json`; accept and document it (as recommended).
3. The fetched sitrep file must contain `## Keeping the file current` (as recommended).
4. §293 gets the single environment token `SANDY_CLAUDE_BRIEF=0`; no assertion changes (as recommended).

If the operator's host check shows Claude Code does not read the policy-level `/etc/claude-code/CLAUDE.md`, the `SessionStart` hook fallback is NOT approved by these answers; it goes to the operator.

## Orchestrator additions

Approved by the orchestrator during implementation (not in the original plan):

- **§303(D2) is scoped, not narrowed.** Step 27's whole-file ban on the words `tidepool` and `sitrep` cannot stay, because this step makes sandy name thinkkit's `sitrep` skill, as it names `decide-with-me`. §303(D2) is now: (D2) `tidepool` stays banned across `sandy`, `SPECIFICATION.md`, `SPEC_INTROSPECTION.md` and `docs/guide/*.md`; (D2a) the contract's own text is extracted and non-empty (so D2b cannot go vacuous); (D2b) `sitrep`, `thinkkit` and `tidepool` are banned inside that text: `SPECIFICATION.md` Appendix C.11 (the slice §303(D1a) takes, including "Writing a brief with `sandy-brief`"), the `### \`--print-briefs` section of `SPEC_INTROSPECTION.md`, the bodies of `_sandy_print_briefs` and `_sandy_brief_node_prog_v` in `sandy`, and the `sandy-brief` helper heredoc. Step 29's own text puts none of those words into those regions (it names `brief_dir`, the format and `sandy-brief` only). Mutation-tested on a scratch copy: `sitrep` inserted in C.11 and in the body of `_sandy_print_briefs` each turn D2b red.

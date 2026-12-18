# Step 18: Claude sessions get the `decide-with-me` skill by default, with `AskUserQuestion` routing hooks (#705)

**Read this first: four questions for the operator, and one item that only the
host can check.** None of the questions changes a row of the Decisions table.
The plan builds the recommended option in each case. The operator should see
them before the step merges. No patch file is needed: nothing under `.claude/`,
`.github/` or `.gitmodules` changes.

1. **A skill change rebuilds the whole Claude image (planned), not one layer.**
   Agent images are built with `--no-cache` (`sandy` Phase 2), so any rebuild
   reinstalls Claude Code. The issue says "so a change rebuilds only that
   layer". D18 says "a rebuild only when the file's content changes".
   - **A (recommended, planned):** keep `--no-cache`. The skill is the last
     layer, and a content change rebuilds the image the way a Claude Code
     release does. A new thinkkit release whose file is unchanged rebuilds
     nothing. That meets D18 exactly. Skill changes are rare; Claude Code
     releases come several times a week and already pay this cost.
   - B: build without `--no-cache` when only the skill changed. Docker would
     reuse the earlier layers, but a cache hit could also reuse an *older*
     Claude Code install layer than the image in use. Verifying that needs a
     Docker host, and this machine has none.
2. **With permission prompts on, the redirected skill asks for approval
   (planned: it keeps asking).** Measured: with `--permission-mode default`,
   the `Skill` call that the hook's message leads to raises a permission
   prompt. An allow rule `Skill(decide-with-me)` removes the prompt (measured).
   - **A (recommended, planned):** no rule. A user who turned prompts on
     (`SANDY_SKIP_PERMISSIONS=false`) approves the skill once per session, like
     any other tool. A rule would also hand the skill's own `allowed-tools`
     (`Read, Write, Glob, Grep` in v0.11.0, text that thinkkit controls)
     to a session with no approval.
   - B: add exactly `Skill(decide-with-me)` to the policy `permissions.allow`
     when the routing hooks are on and prompts are on.
3. **Step 17's note: the marker's allow rule stays with the activity hooks
   (planned: unchanged).** The rule for `sandy-await-input` is written only with
   `SANDY_CLAUDE_ACTIVITY` on. With the record off, the marker does nothing
   useful. The thinkkit edit planned in #705 also gives the skill
   `allowed-tools: Bash(sandy-await-input)`, so the skill's own call does not
   prompt while the skill is active, whatever sandy writes.
   - **A (recommended, planned):** leave it as step 17 built it. §210(6) stays
     as it is.
   - B: also write the rule when the routing hooks are on. The command then
     never prompts, even though nothing records it.
4. **Turning the key off removes sandy's own installed copy (planned).** D20
   says the key "turns the skill and the hooks off". If sandy's copy stayed in
   `~/.claude/skills/`, the skill would still be offered to the model. With the
   key off, `user-setup.sh` removes the copy that sandy installed and only that
   one. A user's own copy is left in place.
   - **A (recommended, planned):** remove sandy's copy.
   - B: leave it in place. The key then stops only the update, the install and
     the hooks.

**Unverified here, for the operator's host check (D18's stop condition):** the
model-judged hook was measured from **user settings**. This sandbox's
`/etc/claude-code` is read-only, and `CLAUDE_CODE_MANAGED_SETTINGS_PATH` and
`unshare` were tried without success (§2.2). The indirect evidence is good:
sandy's own command hooks run from that layer in this sandbox (the activity
record updated at 02:13 UTC today), and the binary has no layer restriction on
prompt hooks except for cloud sessions. **Before merge**, the operator runs one
real launch on the host (§7, "Host check"). If the judged hook does not fire
from the policy file, D18 says stop. The named fallback is "bounce once", and
it needs the operator's go.

## 1. Outcome

When a Claude image is built, sandy uses its own validated copy of
`skills/decide-with-me/SKILL.md` from `rappdw/thinkkit`'s latest release. It
looks that release up on the host, fetches the file, checks it and keeps it
under `$SANDY_HOME/decide-with-me/`. The copy goes into the image's last layer
at `/usr/local/share/sandy/decide-with-me/SKILL.md`, with `release` (the tag)
and `sha256` (the content hash) beside it and a `sandy.decide_skill=<sha256>`
label. The images that get it are `sandy-claude-code`, `sandy-full`, and the
skills and project images built FROM them. Each launch with Claude and
`SANDY_CLAUDE_DECIDE` on (the default) and not offline makes one lookup:
github.com's `releases/latest` redirect. This is not the REST API, so it costs
nothing against the API rate limit. sandy fetches the file only when the tag
differs from the last one it checked. The image rebuilds only when the file's
content changes.

At launch, `user-setup.sh` copies the image's copy into
`~/.claude/skills/decide-with-me/` inside the container. It replaces only a copy
that sandy installed, never writes through a link, and leaves a user's own copy
alone with a warning. When the image carries the label and the key is on, the
policy settings register two `PreToolUse` hooks on `AskUserQuestion`:

- a command hook, `/usr/local/bin/sandy-ask-guard` (in the base image), which
  exits 2 for two or more questions;
- a `"type": "prompt"` hook with `continueOnBlock: true`, which blocks a single
  question that is the operator's decision.

With `SANDY_CLAUDE_DECIDE=0` there is no lookup, no install (sandy's copy is
removed) and no hook. A session with no Claude agent gets none of it.

## 2. Findings

### 2.1 Measured in the pty rig (Claude Code 2.1.352, Linux, 2026-12-18)

The rig is step 17's, extended: `steps/18-decide-with-me-default.rig.py`. The
results, with paths and ids stripped, are in
`steps/18-decide-with-me-default.payloads.jsonl`. It runs a real `claude` on a
pty with a scratch `HOME`/`CLAUDE_CONFIG_DIR` and the session's token, taken
from `/proc/<pid>/environ` and never printed. The driver model is Sonnet. It
puts a logging command hook on every event. The routing hooks go on
`PreToolUse` with matcher `AskUserQuestion`. They are registered in **user
settings**, because the policy layer cannot be swapped here (§2.2). The
thinkkit v0.11.0 `SKILL.md` is copied to `~/.claude/skills/decide-with-me/`.
The thinkkit plugin is loaded with `--plugin-dir`.

| Question from the brief | Result |
|---|---|
| A `"type": "prompt"` `PreToolUse` hook runs, and with `continueOnBlock: true` its reason reaches Claude, which then starts the skill | **Yes, in user settings.** `PreToolUse AskUserQuestion`, then about 2.3 s later `PreToolUse Skill {"skill": "decide-with-me"}`. Claude wrote "The hook blocked that question and told me to take this decision through the decide-with-me skill". No `PermissionRequest`, no dialog, and no `PostToolUse`/`PostToolUseFailure` for the blocked call. The screen and the transcript show `Error: PreToolUse:AskUserQuestion hook error: [<the whole prompt text>]: <reason>`, so the prompt is echoed in full each time. Keep it short (the §4.3 text is 626 characters). |
| Verdicts on sample questions (final text §4.3, one run each) | **14 of 14 as intended.** Blocked: Redis vs in-process LRU; dropping Python 3.9; auth on a new endpoint; refactor now or fix only; in-place ALTER vs backfill; a new dependency vs writing helpers; naming a public API function; fixing pre-existing failing tests in this PR (scope). Allowed: which config file was meant; run the tests after an agreed rename; a scratch file name; bullets vs paragraph; the dev-server port; which log message reads better. An earlier, longer wording gave the same 10 of 10 on the first ten. |
| Latency | An allowed single question opened its dialog 1.0 to 1.4 s after `PreToolUse` (5 runs). A block reached the next tool call in about 2.3 s. |
| A command hook's input carries `tool_input.questions` as an array | **Yes.** Payload keys: `context_window, cwd, effort, hook_event_name, model, permission_mode, prompt_id, scratchpad_dir, session_id, tool_input, tool_name, tool_use_id, transcript_path`. Each question is `{question, header, options[{label, description}], multiSelect}`. |
| Exit 2 from the command hook | Blocks. Its stderr reaches Claude (shown as `[<command>]: <stderr>`), and Claude ran `Skill decide-with-me` next. |
| A sandbox-level `decide-with-me` and the plugin's `thinkkit:decide-with-me` both load, and the redirect starts the sandbox one | **Yes.** `claude -p` listed exactly `decide-with-me` and `thinkkit:decide-with-me`. Every redirect (4 runs, plugin loaded) called `Skill` with `skill: "decide-with-me"`. |
| Permission mode `default` | The redirected `Skill` call raised a permission prompt (`PermissionRequest Skill`, then `permission_prompt`). With `permissions.allow: ["Skill(decide-with-me)"]` it did not. See the top note, item 2. |
| Prompt-hook failure mode | **Not measured.** `"model": "claude-no-such-model-0"` and `"timeout": 1` both still produced the normal verdict, so neither forced an error. The plan uses the default model and `timeout: 30`. Without an API connection, Claude Code itself cannot work, so a failing evaluator mostly coincides with a dead session. |

### 2.2 Not verifiable here (carried to the operator)

- **The judged hook from `/etc/claude-code/managed-settings.json`.**
  `/etc/claude-code` is a read-only mount of this session's own policy.
  `CLAUDE_CODE_MANAGED_SETTINGS_PATH` (it is in the binary) did not make a
  scratch file act as policy: an `allowManagedHooksOnly` file still let a
  user hook run. `unshare -rm` is not permitted, and there is no `bwrap`. The
  hidden `--managed-settings` flag is an SDK parent tier under the machine's
  admin tier, so it is not the same thing. Indirect evidence: this sandbox's
  policy-file command hooks run (`~/.claude/activity/` was updated during this
  session), and the binary's only mention of prompt hooks being refused is for
  cloud sessions. **Host check in §7.**
- A real image build, the real in-container install, and `--update-sessions`
  restarting on a changed skill all need Docker. CI's container group (Docker
  host) covers the image and the install through `test/container_probe.py`
  (§6, C15).
- macOS: the host-side additions are `curl`, `awk`, `wc -c`, `mktemp` + `mv`
  and sandy's `sha256` wrapper. They follow the portability table. Note that
  `wc -c` pads on BSD, so strip it with `tr -d ' '`. The in-container code runs
  on Linux, but §292 runs it on the Mac host, so it needs a `sha256sum` shim
  there (§6).

### 2.3 The fetch, checked from this machine (2026-12-18)

- `curl -fsS -o /dev/null --max-time 5 -w '%{redirect_url}' https://github.com/rappdw/thinkkit/releases/latest`
  prints `https://github.com/rappdw/thinkkit/releases/tag/v0.11.0`, exits 0 in
  0.3 s, and sends no `x-ratelimit-*` headers. This is the website, not the
  REST API, so it does not draw on the 60/hour unauthenticated API budget that
  `skill_pack_latest_release` spends. A repository with no releases redirects
  to `.../releases` (no `/tag/`), and a missing repository gives 404 and curl
  exit 22. A draft or prerelease is never `latest`.
- `https://raw.githubusercontent.com/rappdw/thinkkit/v0.11.0/skills/decide-with-me/SKILL.md`:
  200, 7139 bytes, sha256
  `56ab6c381ea20e866283cf96f2650c067baee15f524be2c9325c0f34d4469289`
  (byte-identical to the plugin cache's 0.11.0 copy). A missing tag gives 404
  (exit 22), and `--max-filesize 100` gives exit 63. The file's frontmatter
  starts `---` / `name: decide-with-me`. It is the only file in
  `skills/decide-with-me/`. v0.11.0 does **not** yet carry the
  `sandy-await-input` edit that #705 lists as prepared. That is expected, and
  nothing here depends on it.
- gstack (the one skill pack) has no `decide-with-me` directory today (listing
  via `gh api repos/garrytan/gstack/contents`).

### 2.4 Code as it is (build at 02edfce)

- Agent Dockerfiles: `generate_dockerfile` (`sandy` about line 15049) and
  `generate_dockerfile_full` (about line 15377). Both are unquoted heredocs that
  end `COPY tmux.conf` / `COPY entrypoint.sh` / `COPY user-setup.sh` /
  `RUN chmod 0755 …` / `WORKDIR /workspace` / `ENTRYPOINT`. The build context
  is `$SANDY_HOME`. `ensure_agent_dockerfile` (about line 18706) generates and
  moves `.new` into place. It is called at about line 21383 (`[ -n
  "${_SANDY_APPROVE_PASS:-}" ] || ensure_agent_dockerfile`), after the agent
  list and `SANDY_OFFLINE` are settled (about line 20305).
- `BUILD_HASH` hashes the Dockerfile text, entrypoint, user-setup, tmux.conf and
  the parent id. Every agent build goes through `_sandy_build_allowed` and
  `docker build -q --no-cache`. Update checks are gated by `SANDY_OFFLINE`
  (about line 23525).
- The base heredoc is quoted (`<<'DOCKERFILE_BASE'`). Step 17's
  `sandy-await-input` block (`<<'AWAIT_INPUT_HELPER'`, about line 15032) is the
  pattern for a small helper.
- The policy block lies between `# BEGIN claude policy settings` and `# END
  claude policy settings` (about line 30060). §210 extracts exactly that block
  and runs it with only `HAS`, `SANDY_SKIP_PERMISSIONS`, `SANDY_CLAUDE_ACTIVITY`,
  `SANDY_VERBOSE`, `RUN_FLAGS`, `SANDBOX_DIR`, `_sandy_launch_id` and stubs for
  `_sandy_agent_has`, `info` and `_sandy_launch_dir`. It asserts
  `.hooks.PreToolUse[0]` is the activity hook, `.hooks | length == 10`, and no
  file for `(claude, skip=false, act=0)`. **Anything new the block reads must
  default safely under `set -u` when §210 does not define it.**
- Stale-image label checks (`docker image inspect -f '{{index .Config.Labels
  "…"}}' "$IMAGE_NAME"`, about line 30733 on) run after Phase 3, so
  `IMAGE_NAME` is final there and at the policy block. Labels are inherited by
  the skills and project images.
- `user-setup.sh` (`generate_user_setup`, quoted heredoc `<<'USERSETUP'`,
  regenerated to `templates/user-setup.sh.tmpl`) runs `set -e` with an ERR
  trap, defines `_sandy_has_claude`, and links skill packs into
  `~/.claude/skills` with `ln -snf` (template line 161 on). Container warnings
  use `echo "[sandy] WARN: …" >&2`.
- `--update-sessions` runs each workspace's `sandy --build-only` and compares
  image ids. A skill change therefore makes images stale with no new code.
  `--no-update-check` sets `SANDY_OFFLINE=1`.
- Tests: `_a6_launch` runs with `SANDY_OFFLINE=1` and a docker stub whose `image
  inspect` prints nothing (every label reads empty). §164 is the pattern for
  "real sandy `--build-only` against stub `curl`/`docker`, logging every URL".
- Next free sections: §290 to §293 (§289 is step 17's).

### 2.5 Dead ends to avoid

- Do not use the REST API (`api.github.com/repos/…/releases/latest`) for the
  lookup. It spends the unauthenticated rate limit on every launch.
- Do not put the skill under `/opt/skills/`. The skill-pack loop links every
  `/opt/skills/*/` into `~/.claude/skills/`.
- Do not use Claude Code's managed skills directory
  (`/etc/claude-code/.claude/skills/`, which the docs list). It overrides a
  personal skill of the same name, so a user's own `decide-with-me` would lose,
  and the brief wants it left alone and in force.
- Do not make the Dockerfile depend on `SANDY_CLAUDE_DECIDE` or on the session's
  agents. A per-workspace key would flip the image back and forth. The image
  content depends only on sandy's cached copy.
- Do not call `docker build` for the skill anywhere new. The content hash in the
  Dockerfile text moves `BUILD_HASH`, and the existing gated build does the
  rest.
- Do not hand-edit `templates/user-setup.sh.tmpl` or the AUTOGEN regions.

## 3. Files

| File | Change |
|---|---|
| `sandy` | (a) **Dockerfile.base**: after the `AWAIT_INPUT_HELPER` block, `RUN cat > /usr/local/bin/sandy-ask-guard <<'ASK_GUARD_HELPER' \` / `    && chmod 0755 /usr/local/bin/sandy-ask-guard` with the Python body of §4.2. (b) Constants near the skill-pack registry: `_SANDY_DECIDE_REPO=rappdw/thinkkit`, `_SANDY_DECIDE_FILE=skills/decide-with-me/SKILL.md`, `_SANDY_DECIDE_MAX=65536`. (c) New functions, placed before `ensure_agent_dockerfile`: `_sandy_decide_valid`, `_sandy_decide_select`, `_sandy_decide_refresh` (§4.1). (d) `ensure_agent_dockerfile` calls `_sandy_decide_select` first. `generate_dockerfile` and `generate_dockerfile_full` insert `${_SANDY_DECIDE_DF:-}` right before `WORKDIR /workspace` (§4.4). (e) Just before `ensure_agent_dockerfile`'s call site: the refresh call, gated (§5.1). (f) A new block `# BEGIN decide-with-me routing gate` … `# END decide-with-me routing gate`, placed just before `# BEGIN claude policy settings` (after the policy comment). It holds the judge prompt constant, the label read, `_sandy_decide_hooks`, the `-e SANDY_CLAUDE_DECIDE` flag, and the info/warn lines (§4.5). (g) Policy block: written when `skip`, `act` **or** `${_sandy_decide_hooks:-false}`; the routing entry appended to `PreToolUse` (§4.3). (h) `generate_user_setup` heredoc: the install block `# BEGIN decide-with-me install` … `# END decide-with-me install`, right after the skill-pack block (§4.6). (i) `SANDY_PASSIVE_KEYS` gains `SANDY_CLAUDE_DECIDE` after `SANDY_CLAUDE_ACTIVITY`. A metadata row: `SANDY_CLAUDE_DECIDE\|bool\|1\|\|2.15.0\|stable\|<description, §4.7>`. (j) Strings that list what offline skips gain "the decide-with-me skill": the `--no-update-check` `--help` text, its `cli_flags` description (about line 7394), the offline `info` line (about line 20312) and the `SANDY_OFFLINE` metadata description. |
| `templates/user-setup.sh.tmpl` | Regenerated: `test/regen-template.sh`. |
| `CLAUDE.md`, `SPECIFICATION.md` key tables | Regenerated by `test/regen-config-docs.sh` (the passive-key AUTOGEN list and the key table). These are the only CLAUDE.md lines that change. |
| `test/run-tests.sh` | New sections §290, §291, §292 and §293 (§6). No existing section is edited. |
| `test/container_probe.py` | Real-image checks (§6, C15). |
| `SPECIFICATION.md` | §1 "Update Check" or the `--no-update-check` row: it now also skips the decide-with-me lookup. §5 Phase 2 and Multi-Agent: the skill layer, the label and the rebuild trigger. "Build Hash Caching": the content hash rides in the Dockerfile text. §6 Skill Pack System: one sentence saying `decide-with-me` is separate and not a pack. §17 Auto-Update: a new subsection "decide-with-me skill updates (2.15.0, #705)" covering the lookup, the fetch, validation, content-only rebuild, offline, the key and the warnings. Appendix A.1: `sandy-ask-guard`. A.2 (and the full Dockerfile): the block. A.6: the install step and its rules. Appendix B: `SANDY_CLAUDE_DECIDE` (if B lists the activity key). C.2 Registration: the routing entry, when it is written, the exact command and prompt, `continueOnBlock`, and the fact that the file now also exists for `(skip=false, act=0, decide on)`. New C.8a `$SANDY_HOME/decide-with-me/` (layout, `current`, `checked`, private). E (environment flags): `-e SANDY_CLAUDE_DECIDE=0\|1` for Claude launches. The verdict caveat (a model judges; measured on 2.1.352; the prompt is echoed in the error). |
| `docs/guide/configuration.md` | A `SANDY_CLAUDE_DECIDE` row, and "decide-with-me lookup" in the `SANDY_OFFLINE` row. |
| `docs/guide/agents.md` | A short section "The `decide-with-me` skill (2.15.0)", after "Declaring a wait". It covers what the skill does and where it comes from, the two hooks and what each blocks, that a single-question judgement costs one small-model call (about 1 s), turning it off, a user's own copy, the thinkkit plugin coexisting (`decide-with-me` and `thinkkit:decide-with-me`), with prompts on the skill asks for approval, and that the agent can still talk its way around a model judgement (a convenience, never a boundary). |
| `docs/guide/daemon.md` | Fleet updates: a changed `decide-with-me` in a new thinkkit release makes images stale, so the next `--update-sessions` restarts running daemon sessions. |
| `docs/guide/network.md` | Only if it lists the host's own outbound lookups: add `github.com` (the releases redirect) and `raw.githubusercontent.com`. These are host-side, not container egress. |

`SANDY_VERSION` is unchanged. `SPEC_INTROSPECTION.md` changes only if it lists
config keys or the `--no-update-check` text by hand (grep it). `--print-schema`
gains the key from the metadata row on its own. `schema_version` stays 4.

## 4. Interfaces

### 4.1 Host functions

```bash
# _sandy_decide_valid FILE -> 0 accepted | 1 refused; sets _SANDY_DECIDE_WHY.
#   refused when: a link, or not a regular file   -> "it is not a regular file"
#                 0 bytes                         -> "it is empty"
#                 more than _SANDY_DECIDE_MAX     -> "it is larger than 65536 bytes"
#                 frontmatter test fails          -> "its frontmatter does not say name: decide-with-me"
# Frontmatter: line 1 is exactly "---"; a later line exactly "---" closes it;
# a line exactly "name: decide-with-me" lies between them. No trimming, no CR
# tolerance. awk with string compares only (BWK-safe). Size: wc -c < FILE | tr -d ' '.

# _sandy_decide_select -> always 0. No network. Sets:
#   _SANDY_DECIDE_SHA  64 lowercase hex, or ""
#   _SANDY_DECIDE_TAG  the release tag of that content, or ""
#   _SANDY_DECIDE_DF   the Dockerfile block (4.4) ending in a newline, or ""
# Reads $SANDY_HOME/decide-with-me/current ("<sha> <tag>\n"). The copy is
# $SANDY_HOME/decide-with-me/<sha>.md. Accepted only when: the directory is not
# a link; current is a regular file, not a link, whose sha is ^[0-9a-f]{64}$ and
# whose tag passes the tag rule; <sha>.md passes _sandy_decide_valid; and
# sha256(<sha>.md) == <sha>. Any failure warns (W5) and leaves all three empty.
# A missing current is silent.

# _sandy_decide_refresh -> always 0 (never fails the launch). Network: at most
# two curl calls, --max-time 5 each. Caller gates it (5.1).
```

Tag rule: `^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$` (bash `=~`). A tag that passes it
is safe in a URL path, inside a single-quoted `printf` in the Dockerfile, and
in a label.

Cache layout (private to sandy, like `.skill_version_<pack>`):

```
$SANDY_HOME/decide-with-me/            0755, never a link
    <sha256>.md                        0644, content-addressed copies (current + at most one previous)
    current                            "<sha256> <tag>\n": the copy in use and the first release tag seen with that content
    checked                            "<tag>\n": the last release tag looked up and fetched successfully
```

Every write is `mktemp` in that directory, then `mv -f` onto the target.

### 4.2 `/usr/local/bin/sandy-ask-guard` (Dockerfile.base)

```python
#!/usr/bin/python3 -I
# sandy-ask-guard: PreToolUse hook on AskUserQuestion (#705). Blocks a call that
# asks two or more questions at once (exit 2, reason on stderr for Claude).
# Never blocks on its own error, and never prints on stdout.
```

Contract:
- Reads stdin whole and parses it as JSON.
- Exits **2** exactly when the payload is a dict, `tool_name == "AskUserQuestion"`,
  `tool_input` is a dict, `tool_input["questions"]` is a list, and the list has
  at least 2 items. It then writes this to stderr (the measured wording, N being
  the list length), with nothing on stdout:
  `Blocked: this AskUserQuestion call carries N questions. Do not batch decisions. Run the decide-with-me skill (Skill tool, skill "decide-with-me") and walk the user through them one at a time.`
- Otherwise it exits **0** with empty stdout and stderr. That covers one
  question, zero, a parse error, a non-dict, another tool, a missing or
  non-list `questions`, and any exception: the whole body sits under
  `try/except BaseException`, and the error path exits 0.

### 4.3 Policy settings (`/etc/claude-code/managed-settings.json`)

When `_sandy_decide_hooks=true`, the `PreToolUse` array gets this entry
**after** the activity entry, or as its only entry when activity is off:

```json
{"matcher": "AskUserQuestion", "hooks": [
  {"type": "command", "command": "test -x /usr/local/bin/sandy-ask-guard || exit 0; exec /usr/local/bin/sandy-ask-guard", "timeout": 5},
  {"type": "prompt", "prompt": "<PROMPT>", "continueOnBlock": true, "timeout": 30}
]}
```

`<PROMPT>` is, byte for byte, the measured final text (the rig's `judge3`). It
is kept in `sandy` as one single-quoted, already-JSON-escaped literal with no
apostrophes, and written with `printf '%s'`:

```
"Judge one AskUserQuestion call: $ARGUMENTS\nIf tool_input.questions holds more than one question, or its one question is a plain clarification (a missing fact, which file or item was meant, a preference with no lasting effect, a yes or no to go ahead with what was agreed), answer {\"ok\": true}.\nIf its one question is a decision for the user (a trade-off between approaches, a choice hard to reverse, the scope of the work, security or compatibility policy), answer {\"ok\": false, \"reason\": \"This is a decision for the user: run the decide-with-me skill (Skill tool) instead of AskUserQuestion, and walk them through it there.\"}"
```

(Decoded, `$ARGUMENTS` is literal. Claude Code substitutes the hook input. No
`model` key: the default background model was the one measured.)

File presence: written when `skip || act || decide`. Shapes:

| skip | act | decide | members |
|---|---|---|---|
| any | 1 | 1 | as step 17, plus the entry above as `hooks.PreToolUse[1]`; `.hooks \| length` stays 10 |
| true | 0 | 1 | `skipAutoPermissionPrompt`, `hooks: {"PreToolUse": [entry]}` |
| false | 0 | 1 | `hooks: {"PreToolUse": [entry]}` only |
| any | any | 0 | exactly as step 17 (byte-identical output) |

`permissions` stays tied to `act`, as step 17 built it (top note, item 3).

### 4.4 Dockerfile block (`_SANDY_DECIDE_DF`), in `Dockerfile` and `Dockerfile.full`

```dockerfile
# decide-with-me skill (#705): rappdw/thinkkit <TAG>, checked and kept by sandy
# on the host; installed into ~/.claude/skills at launch by user-setup.sh. Last
# layer, so its content hash (also in the label) moves the build hash only when
# the file changes.
COPY decide-with-me/<SHA>.md /usr/local/share/sandy/decide-with-me/SKILL.md
RUN printf '%s\n' '<TAG>' > /usr/local/share/sandy/decide-with-me/release \
 && printf '%s\n' '<SHA>' > /usr/local/share/sandy/decide-with-me/sha256 \
 && chmod 0755 /usr/local/share/sandy /usr/local/share/sandy/decide-with-me \
 && chmod 0644 /usr/local/share/sandy/decide-with-me/SKILL.md /usr/local/share/sandy/decide-with-me/release /usr/local/share/sandy/decide-with-me/sha256
LABEL sandy.decide_skill=<SHA>
```

It goes after the `RUN chmod 0755 …entrypoint…` line and before
`WORKDIR /workspace`. Remember that the heredoc is unquoted: `\\` and `$`
escaping follows the existing lines. **With no selected copy, the generated
Dockerfile is byte-identical to today's** (no blank line left behind), so
every existing Dockerfile check holds. The other agent Dockerfiles never get
it.

### 4.5 Routing gate (host, before the policy block)

```
_sandy_decide_hooks=false
if _sandy_agent_has claude; then
    if [ "${SANDY_CLAUDE_DECIDE:-1}" = 0 ]; then
        RUN_FLAGS+=(-e SANDY_CLAUDE_DECIDE=0)
        info  I2
    else
        RUN_FLAGS+=(-e SANDY_CLAUDE_DECIDE=1)
        label="$(trap - ERR; docker image inspect -f '{{index .Config.Labels "sandy.decide_skill"}}' "$IMAGE_NAME" 2>/dev/null)" || label=""
        if [[ "$label" =~ ^[0-9a-f]{64}$ ]]; then _sandy_decide_hooks=true; else warn W6; fi
    fi
fi
```

No `docker` call when there is no Claude or when the key is `0`.

### 4.6 Install (container, `user-setup.sh`)

```bash
# BEGIN decide-with-me install
_SANDY_DECIDE_SRC=/usr/local/share/sandy/decide-with-me
# _sandy_decide_install SRC HOME MODE -> always returns 0; warnings on stderr.
#   MODE 1: install or refresh sandy's copy; MODE 0: remove sandy's copy; else: nothing.
_sandy_decide_install() { …4.6 rules… }
if _sandy_has_claude; then _sandy_decide_install "$_SANDY_DECIDE_SRC" "$HOME" "${SANDY_CLAUDE_DECIDE:-}" || true; fi
# END decide-with-me install
```

Paths: `C=$HOME/.claude`, `S=$C/skills`, `D=$S/decide-with-me`, the skill
`$D/SKILL.md`, and the record `M=$C/.sandy-decide-with-me` (one line: the sha
sandy last wrote). Hashes use `sha256sum … | cut -d' ' -f1`.

Rules, in order:
1. If any of `C`, `S`, `D`, `$D/SKILL.md` or `M` is a link: W7-link, return.
   If `C` is not a directory: return quietly.
2. `rec` = first line of `M` when it is a regular file and the line matches
   `^[0-9a-f]{64}$`, else empty. `have` = hash of `$D/SKILL.md` when that is a
   regular file, else empty.
3. MODE 0: when `have` is non-empty and `have == rec`, remove `$D/SKILL.md` and
   `M`, then `rmdir "$D"` (ignore failure: a user's extra files keep the
   directory). Otherwise do nothing. Return.
4. MODE 1: `want` = first line of `$SRC/sha256`. The source must be a regular
   `SKILL.md` and `want` must match the 64-hex rule, else return quietly (the
   image has no skill). If `sha256($SRC/SKILL.md) != want`: W7-corrupt, return.
5. If `D` exists:
   - and is not a directory: W7-notdir, return;
   - if `have == want`: write `M` only if `rec != want` (repairs an
     interrupted install), return;
   - if `have` is empty, or `have != rec`: W7-user, return (a user's copy, or
     sandy's copy edited);
   - else it is sandy's copy and the image's differs: replace (step 6).
   If `D` does not exist: `S` must be a directory or absent (else
   W7-notdir, return). `mkdir` `S` if absent, then `mkdir` `D`.
6. Write `$SRC/SKILL.md` to `mktemp "$D/.SKILL.md.XXXXXX"`, `chmod 0644`, and
   `mv -f` it onto `$D/SKILL.md`. Then write `want` the same way through
   `mktemp "$C/.sandy-decide-with-me.XXXXXX"` and `mv -f` it onto `M`. On any
   failure: remove the temp file, W7-fail, return 0.

No command in the function may fail unguarded (`set -e` and the ERR trap of
`user-setup.sh`). It makes no network call.

### 4.7 Config key

`SANDY_CLAUDE_DECIDE|bool|1||2.15.0|stable|…`. Passive, with no value gate
(D20). It is off only when exactly `0`, mirroring `SANDY_CLAUDE_ACTIVITY`.
`--validate-config` handles non-bool values as it does for other bool keys.
The description says: what it installs and where from (`rappdw/thinkkit`'s
latest release, fetched on the host and baked into the Claude image, nothing
fetched in the container); the two `AskUserQuestion` hooks (a batch of two or
more questions is blocked; a single question that is the operator's decision is
judged by a small model and blocked); a user's own
`~/.claude/skills/decide-with-me` is left alone; `0` turns off the lookup, the
install (removing sandy's copy) and the hooks; Claude-only; passive-safe.

### 4.8 Messages

| Id | Where | Text (`<…>` filled in) |
|---|---|---|
| I1 | refresh, first copy | `decide-with-me skill: fetched from rappdw/thinkkit <tag>.` |
| I1b | refresh, content changed | `decide-with-me skill: rappdw/thinkkit <old> → <tag>; the Claude image rebuilds with it.` |
| W1 | lookup failed | `decide-with-me: could not learn the latest rappdw/thinkkit release (<cause>); <keep>.` cause: `no reply from github.com within 5 s` (curl non-zero) or `github.com named no release` (no `/releases/tag/` URL) |
| W2 | bad tag | `decide-with-me: the latest rappdw/thinkkit release tag is not one sandy accepts (<tag, cut to 64 characters, through _sandy_term_text>); <keep>.` |
| W3 | fetch failed | `decide-with-me: could not fetch skills/decide-with-me/SKILL.md from rappdw/thinkkit <tag> (curl exit <n>); <keep>.` |
| W4 | validation failed | `decide-with-me: refused skills/decide-with-me/SKILL.md from rappdw/thinkkit <tag>: <why>; <keep>.` |
| W5 | cached copy refused | `decide-with-me: refused the cached copy <path>: <why>; the Claude image is built without the skill.` |
| `<keep>` | | `keeping the copy from <current tag>` when a valid current copy exists, else `the Claude image is built without the skill` |
| W6 | launch, label missing | `image <IMAGE_NAME> has no decide-with-me skill, so this launch does not install it or route AskUserQuestion to it: <cause>.` cause: `sandy holds a copy the image predates (a deferred rebuild, #218); sandy --rebuild` when `_SANDY_DECIDE_SHA` is set, else `SANDY_OFFLINE=1 skips its lookup and no copy has been fetched yet` when offline, else `no copy has been fetched (see the warning above)` |
| I2 | launch, key 0 | `SANDY_CLAUDE_DECIDE=0: the decide-with-me skill is not installed and AskUserQuestion is not routed this launch.` |
| W7 | container | `[sandy] WARN: ` + `<path> is a link; the decide-with-me skill is not installed through it.` / `<path> is not a directory; the decide-with-me skill is not installed.` / `~/.claude/skills/decide-with-me was not installed by sandy, or was changed since; left as it is. Remove it to get sandy's copy.` / `the image's decide-with-me copy does not match its sha256; not installed.` / `could not install the decide-with-me skill into ~/.claude/skills.` |

No new flag, exit code or introspection field.

## 5. Behaviour and edge cases

### 5.1 When the refresh runs

At the call site before `ensure_agent_dockerfile`, all of these must hold: not
`_SANDY_APPROVE_PASS`, `_sandy_agent_has claude`, `SANDY_CLAUDE_DECIDE` is
not `0`, and `SANDY_OFFLINE` is not `1`. That covers `--start` supervisors,
headless and `--build-only` (so `--update-sessions` too), exactly like the
agents' checks. It never runs for a combo without Claude, although `sandy-full`
still carries whatever copy sandy already holds (§2.5).

Refresh steps:
1. Refuse (W1-style, cause `$SANDY_HOME/decide-with-me is a link`) if the
   directory is a link. Otherwise `mkdir -p` it and `chmod 0755` it.
2. Look up `url` (§2.3 command). It must start with
   `https://github.com/rappdw/thinkkit/releases/tag/`. The rest is the tag,
   which must pass the tag rule (W1 or W2 otherwise).
3. If `checked` holds that tag **and** `_sandy_decide_select` accepts
   `current`: return. No second request.
4. Fetch to `mktemp "$dir/.fetch.XXXXXX"` with `curl -fsSL --max-time 5
   --max-filesize 65536 -o`. Then `_sandy_decide_valid` it (W3 or W4, then
   remove the temp file and return; `checked` is **not** updated, so the next
   launch retries).
5. `sha` = `sha256` of the temp file. If it equals `current`'s sha: write
   `checked`, remove the temp file, return. `current` keeps its **older** tag.
   This is what makes a release that leaves the file unchanged rebuild nothing.
6. Otherwise `mv` the temp file to `<sha>.md`, `chmod 0644`, write `current`
   (`<sha> <tag>`), and write `checked`. Delete every other `*.md` in the
   directory except the copy `current` held before (a launch that already
   generated its Dockerfile may still COPY it). Print I1 or I1b.

Never `exit` and never `return` non-zero. Under `set -e`, each `curl` and
`mv` is guarded (`|| …`).

### 5.2 Build

`ensure_agent_dockerfile` runs `_sandy_decide_select` and then the generator.
A changed copy changes the Dockerfile text, so `BUILD_HASH` changes,
`NEEDS_BUILD=true`, and the existing `_sandy_build_allowed` and `docker build
--no-cache` run, with no change to them (top note, item 1). A deferred build
(#218) keeps the old image and its old label, and launch W6 does not fire
because the old label is still valid. The failed-build backoff key includes
`BUILD_HASH`, so a new skill is retried at once. A build that fails for other
reasons is handled as today. The skill can never make a build fail: the COPY
source is checked on the host just before generation, and the `RUN` uses only
`printf`/`chmod` on values that passed their rules.

### 5.3 Install

The install only copies from the image. A `--start`, headless or offline launch
behaves as today apart from that local copy. A stale image (no
`/usr/local/share/sandy/decide-with-me`) with the key on changes nothing in the
sandbox, so an earlier copy stays. A link anywhere on the path stops the
install; it never removes the link. That differs from host-side writers, and
it is deliberate: the user may have linked their own skill there. The race
between the link checks and the writes is accepted: `user-setup.sh` runs before
any agent starts in the container.

### 5.4 Hooks

They are registered only from the image label, never from the host cache, so
they and the installed skill always come from the same image. The two hooks run
in parallel. A two-question call is blocked by the command hook, while the
prompt answers `ok: true` for batches, so the user sees one reason. For a
single question the judge adds about 1 s (measured). The activity helper still
records `waiting`/`ask_user` on the blocked `PreToolUse`. The next `PreToolUse`
(`Skill`) or `Stop` replaces it within about 2 s. That is a short blip, the
same class as step 17's ordering limits, so document it and do not change it.

### 5.5 Trust

The judge is a model reading text that Claude wrote. Claude can word a decision
as a clarification. This is routing for the operator's convenience, never a
boundary, and the docs say so. The skill's text comes from thinkkit's latest
release. A change there reaches every sandbox at its next rebuild without a
pull request here (D18's consequence). The docs say so too, and point to
`SANDY_CLAUDE_DECIDE=0`.

## 6. Tests

New host sections. Each starts by unsetting the inherited `SANDY_*`, `CLAUDE_*`
and `ANTHROPIC_*` variables in its subprocess, uses its own
`$(cd "$(mktemp -d)" && pwd -P)`, survives `set -euo pipefail` and the ERR
trap, and ends by removing its files and unsetting its variables and
functions. They use no `head` under pipefail and no GNU-only tools, and they
pass `test/lint-bash32.sh`. Check descriptions start with `§29N(<n>)`, as other
sections do. Each section has a "(pre)" check proving that its extraction or
driver ran, so nothing passes vacuously.

- **§290: the batch guard.** Extract the `ASK_GUARD_HELPER` body from the
  `<<'DOCKERFILE_BASE'` heredoc, the way §210(9) does, and run it with
  `python3 -I`. Payloads are written inline in the section: the two recorded
  ones from the payloads file (scrubbed), plus hand-made ones.
- **§291: registration.** Extract the routing gate block and the policy block
  and run them together, the way `_s210_pol` does. Use a `docker` stub on
  `PATH` that logs calls and prints `$S291_LABEL`. Use `jq` for the JSON checks
  and `skip` when `jq` is missing, as §210 does.
- **§292: the install.** Extract `# BEGIN decide-with-me install` … `# END`
  from `templates/user-setup.sh.tmpl`, replace the `_SANDY_DECIDE_SRC=` line
  with a scratch path, and run it under `bash -c 'set -euo pipefail; trap …
  ERR; eval "$1"'` with `HOME` and `SANDY_AGENT`/`SANDY_CLAUDE_DECIDE` set. If
  the host has no `sha256sum` (macOS), put a `PATH` shim in the section's
  scratch dir: `#!/bin/sh` / `exec shasum -a 256 "$@"`.
- **§293: lookup, fetch, validation and the update check.** Use real `sandy
  --build-only` the way §164 does, with an isolated `HOME`/`SANDY_HOME`/
  workspace. A stub `curl` logs every URL and answers:
  - for `…/releases/latest` with `-w`: prints `$S293_REDIRECT`;
  - for `raw.githubusercontent.com/…`: copies `$S293_BODY` to the `-o` path, or
    exits `$S293_RAW_RC` when that is set;
  - for the build-reachability probe hosts (`_sandy_build_net_ok` asks
    `https://deb.debian.org/debian/` and `https://registry.npmjs.org/` with
    `-I`): exits 0, or 7 when `S293_NET_DOWN=1`;
  - for anything else: prints nothing and exits 0.

  A stub `docker` logs calls. It reports every image present with id
  `sha256:0000`, prints `1.0.0` for `.version` probes, and exits 0 for `build`.
  Read the `docker build` lines from its log and the Dockerfiles from
  `$SANDY_HOME`.

Fakes: thinkkit and GitHub (the stub `curl` in §293), docker (stubs in §291
and §293), Claude Code (recorded payloads replayed in §290), and the container
(the extracted function run on the host in §292). Real: sandy itself, the
extracted guard, policy block and install code, python3 and jq. The live
behaviour of Claude Code is proved by the rig (§2.1, real Claude Code 2.1.352,
user settings layer). The policy layer is the operator's host check.

| # | Criterion (brief, or *added*) | Proof | Fake / real |
|---|---|---|---|
| C1 | **Build:** the Claude image has the skill in its last layer, with the tag and hash beside it | §293(1): after a first `--build-only` with a valid body and `S293_REDIRECT=…/tag/v1`, `$SANDY_HOME/Dockerfile` contains the §4.4 block with `<SHA>` = the body's sha and `<TAG>` = `v1`. The block's `COPY` line comes after `COPY user-setup.sh` and the chmod `RUN`, and the next non-comment line after `LABEL sandy.decide_skill=` is `WORKDIR /workspace`. `$SANDY_HOME/decide-with-me/<sha>.md` equals the body, and `current` is `<sha> v1`. A `docker build … -t sandy-claude-code` ran. §293(13): with `SANDY_AGENT=claude,codex`, `Dockerfile.full` carries the identical block. §293(13b): `Dockerfile.codex` from a `SANDY_AGENT=codex` run has no `decide-with-me`. Container probe C15. | stub curl/docker; real sandy |
| C2 | **Validation:** accepted only when a regular file, at most 65536 bytes, with frontmatter `name: decide-with-me` | §293(6a–6e), each in a **fresh** `SANDY_HOME` with no earlier copy, a new tag each time. Bodies: 65537 bytes with a valid frontmatter; `name: other`; no frontmatter; `name: decide-with-me` outside the `---` pair; empty. For each: rc 0, W4 with the matching `why`, no `<sha>.md`, no `current`, and the Dockerfile has no `decide-with-me` line. The build still ran: **the build never fails for it**. Control §293(6f): a body of exactly 65536 bytes with a valid frontmatter is accepted. §293(12): in a `SANDY_HOME` with a valid copy, (a) replace `<sha>.md` with a link to a valid file, (b) change one byte of `<sha>.md`, (c) make `current` a link; under `--no-update-check` each gives W5 and a Dockerfile without the block. | stub; real sandy |
| C3 | **Fetch failure:** a warning that names the cause; built without, or keeps the copy | §293(5): from the C1 state, `S293_REDIRECT=…/tag/v4` and `S293_RAW_RC=22` give rc 0, W3 naming `curl exit 22` and `keeping the copy from v1`, an unchanged Dockerfile, no `docker build`, and `checked` still `v1`. §293(5b): the same with a validation failure, giving W4 with `keeping the copy from v1`. §293(7): redirect `https://github.com/rappdw/thinkkit/releases` (no tag) gives W1 `named no release` and **no** raw request. §293(7b): an empty redirect gives W1 `no reply`. §293(8): redirects whose tag is `v1;rm`, `../x`, `-v1` or 65 characters each give W2 and no raw request. §293(6) covers "built without". | stub |
| C4 | **Update check:** a newer release rebuilds only when the content hash differs | §293(2): the same tag again (`v1`) gives a `releases/latest` request, **no** raw request and no `docker build`. §293(3): tag `v2` with the **same** body gives one raw request (for `v2`), no `docker build`, `current` still `<sha> v1`, `checked` = `v2`, and a Dockerfile byte-identical to before. §293(4): tag `v3` with a changed body gives a `docker build … sandy-claude-code`, a Dockerfile with the new sha and `'v3'`, `current` = `<sha3> v3`, and I1b. `<sha1>.md` is kept as the previous copy. §293(4b): tag `v5` with a third body leaves only `<sha5>.md` and `<sha3>.md` (pruned to current + previous). | stub |
| C5 | **`SANDY_OFFLINE=1` runs no check** | §293(9): `SANDY_OFFLINE=1`, and separately `--no-update-check`: the curl log has no `github.com/rappdw/thinkkit` and no `raw.githubusercontent.com` URL. The cached copy still selects, so the Dockerfile keeps the block. | stub |
| C6 | **The check goes through `_sandy_build_allowed`** | §293(14): from the C1 state with a changed body and `S293_NET_DOWN=1` (the image exists): the output says the agent rebuild is skipped (the existing `Build resources unreachable` text), no `docker build` line, rc 0, and `current` holds the new copy, so the next healthy launch rebuilds. | stub |
| C7 | **Install at launch:** copied from the image inside the container; sandy's copy replaced when it differs; a user's copy left alone with a warning; nothing written through a link; nothing fetched | §292(1): fresh `HOME`, MODE 1: `SKILL.md` equals the source, mode 0644, `M` = sha, rc 0, no output. (2): run again: no output, and `$D/SKILL.md`'s inode and contents are unchanged (`ls -i`). (3): source changed (new sha): replaced, `M` updated. (4): a user's `D/SKILL.md` with no `M`: byte-identical afterwards, W7-user printed. (5): sandy's copy then edited by the user (`have != rec`): left alone, W7-user. (6): `S` a link to a scratch dir: that dir stays empty, W7-link. (7): `D` a link: the target is unchanged, W7-link. (8): `$D/SKILL.md` a link to a scratch file: the file is unchanged and the link is still a link, W7-link. (9): `M` a link: its target is unchanged, W7-link. (10): `D` a regular file: unchanged, W7-notdir. (11): source missing (image without the skill): nothing created, no output. (12): source whose `SKILL.md` does not match its `sha256`: W7-corrupt, nothing installed. (13): content equals the source but `M` is missing: `M` is written (repair), with no warning. (14): every case returns 0 under `set -e` with the ERR trap set and no `ERROR` line. (15): the extracted block contains no `curl`, `wget` or `http` (sanity check; the proofs are 1–14). | extracted real code, run on the host (the container is the fake) |
| C8 | **Hooks only with the skill:** present when the image has the label and the key is on, absent otherwise | §291 cases (claude, key, label, skip, act): (a) `1,1,<sha>,true,1`: `.hooks.PreToolUse \| length == 2`, `[0]` is still the activity hook, `[1].matcher == "AskUserQuestion"`, `.hooks \| length == 10`, and `permissions` unchanged. (b) `1,1,<sha>,false,0`: the file exists with exactly `{"hooks":{"PreToolUse":[entry]}}`. (c) `1,1,<sha>,true,0`: `skipAutoPermissionPrompt` plus `hooks.PreToolUse` = [entry] only. (d) `1,1,"",true,1`, `1,1,"abc",true,1`, `1,1,<sha>\n<sha>,true,1`: no `AskUserQuestion` matcher anywhere, W6 printed. (e) `1,0,<sha>,true,1`: no routing entry, I2, and **no docker call**. (f) `0,1,<sha>,true,1`: no `-e SANDY_CLAUDE_DECIDE`, no docker call, and no policy file at all (as §210(6) asserts for a launch without Claude). (g) `1,1,<sha>,false,1` and the others: `jq -e .` parses every file. (h) `1,0,<sha>,false,0` and `1,1,"",false,0`: **no** policy file and no `/etc/claude-code` mount (§210(6)'s property holds with the new key). | stub docker; real blocks |
| C9 | **The judged hook** is registered with `continueOnBlock: true` and D18's criteria; its behaviour comes from the rig | §291(i): in case (a), `.hooks.PreToolUse[1].hooks[1]` has `type == "prompt"`, `continueOnBlock == true`, `timeout == 30`, no `model` key, and a `prompt` that equals the §4.3 text decoded, byte for byte (the section holds the expected text). Rig: §2.1 (14/14 verdicts, the reason reaches Claude, Claude starts `decide-with-me`). Policy layer: the host check in §7. | real block; rig = **real Claude Code, user settings layer**; policy layer **unverified** |
| C10 | **The batch rule:** exit 2 for two or more questions with a message naming `decide-with-me`; exit 0 for one question and for an unparseable payload; nothing on stdout | §290(1): the recorded one-question payload gives rc 0, empty stdout and stderr. (2): the recorded two-question payload gives rc 2, empty stdout, and stderr equal to the §4.2 text with N=2. (3): three questions give rc 2, N=3. (4): each of `""`, `not json`, `[]`, `null`, `{}`, `{"tool_name":"AskUserQuestion"}`, `tool_input` a string, `questions` a string, `questions` a dict of 2, `questions` = `[]`, `tool_name` `Bash` with 2 questions, and invalid UTF-8 bytes gives rc 0 with empty stdout and stderr. (5): Dockerfile.base has the `RUN cat > /usr/local/bin/sandy-ask-guard <<'ASK_GUARD_HELPER'` line followed by `&& chmod 0755 /usr/local/bin/sandy-ask-guard`. §291(j): the hook `command` from case (a), run as `env -i PATH=/usr/bin:/bin sh -c "<command>"` with `{}` on stdin and no helper present, gives rc 0 and no output. | recorded payloads replayed; real script |
| C11 | **Off switch:** with the key off, no install, no hook, no update check; metadata row, configuration row, regenerated tables | No install: §292(16): MODE 0 removes sandy's copy (`D` and `M` gone), and §292(17): MODE 0 leaves a user's copy byte-identical with no warning. No hook: §291(e). No check: §293(10): `SANDY_CLAUDE_DECIDE=0` (environment, and separately in a **workspace** `.sandy/config` with `SANDY_AUTO_APPROVE_PRIVILEGED` unset: passive, honoured with no approval) gives no thinkkit or raw URL in the curl log. Row: §291(k): `grep -qx '    SANDY_CLAUDE_DECIDE'` in the passive list and `^SANDY_CLAUDE_DECIDE\|bool\|1\|\|2.15.0\|` in the metadata. §119 (existing) checks the configuration.md row, and `regen-config-docs.sh --check` checks the tables. | real |
| C12 | **Claude only** | §291(f) (no flag, no docker call, no routing). §293(11): `SANDY_AGENT=codex` gives no thinkkit/raw request, and `Dockerfile.codex` has no block. §292(18): the whole extracted block with `SANDY_AGENT=codex` and MODE 1 installs nothing, and with `SANDY_AGENT=claude,codex` it installs. | stub; real |
| C13 | **Documents** | §293(docs) presence checks: SPECIFICATION.md has `sandy-ask-guard`, `sandy.decide_skill`, `/usr/local/share/sandy/decide-with-me`, `continueOnBlock` and `SANDY_CLAUDE_DECIDE`; docs/guide/agents.md has `decide-with-me` and `SANDY_CLAUDE_DECIDE`; docs/guide/daemon.md has `decide-with-me` in the fleet-updates section. Presence only: C1–C12 prove the behaviour. | docs text |
| C14 *(added)* | No skill means no change for existing checks | §293(15): with no cached copy and `--no-update-check`, the generated `Dockerfile` equals `generate_dockerfile`'s output with `_SANDY_DECIDE_DF` unset (extract the function and run it in a scratch `SANDY_HOME`, as the codex check at test line 1568 does), and contains no blank line where the block would go. The whole gate passes with §210 and §289 unedited. | real |
| C15 *(added)* | Real image, real install (Docker host, CI container group) | `test/container_probe.py`: `/usr/local/share/sandy/decide-with-me/{SKILL.md,release,sha256}` exist; sha256 of `SKILL.md` equals `sha256`; `~/.claude/skills/decide-with-me/SKILL.md` equals the image copy; `~/.claude/.sandy-decide-with-me` = that sha; the policy file's `hooks.PreToolUse` has an entry with matcher `AskUserQuestion` and a prompt hook with `continueOnBlock` true; `sandy-ask-guard` gives rc 2 for a two-question payload and rc 0 for `{}`. The container test seeds a fixture copy (`SKILL.md` and `current` = `<sha> vTEST`) into its isolated `SANDY_HOME`, so the offline build bakes it in and the probe checks that fixture; it does not depend on GitHub. A missing piece is a failed check, not an exception. | **real image**, Docker host only; not runnable here |
| C16 *(added)* | Generated files in sync; portability | `bash test/regen-config-docs.sh --check`, `bash test/regen-template.sh --check`, `bash test/regen-doctor.sh --check`; `test/lint-bash32.sh` (§89). | real |

## 7. Verification

Run one suite at a time:

```sh
bash test/run-tests.sh --only host --sections '290,291,292,293'
bash test/run-tests.sh --only host --sections '210,164,107,119,89'
bash test/regen-config-docs.sh --check && bash test/regen-template.sh --check && bash test/regen-doctor.sh --check
bash test/run-tests.sh --host-only          # the gate, once, timeout 600000
```

Mutations: do each on a **scratch copy of the tree**, never this checkout.
Check `df -h /tmp` first, and copy without `.git` and `.test_output`. For
mutations in the user-setup heredoc, run `test/regen-template.sh` in the copy.
In the copy, run `bash test/run-tests.sh --only host --sections '<n>'`. Each
must fail:

| Mutation | Expected to fail |
|---|---|
| M1 guard `>= 2` becomes `>= 3` | §290(2) |
| M2 guard: drop the `try/except` | §290(4) (a traceback, rc 1) |
| M3 guard writes its message to stdout | §290(2) |
| M4 gate: register without the label test (`_sandy_decide_hooks=true` whenever the key is on) | §291(d) |
| M5 gate: ignore `SANDY_CLAUDE_DECIDE=0` | §291(e) |
| M6 `continueOnBlock` false, or the prompt text changed by one character | §291(i) |
| M7 policy: routing entry before the activity entry | §210(2)/(7) (existing) or §291(a) |
| M8 install: drop the `have != rec` test (overwrite any copy) | §292(4), (5) |
| M9 install: drop the link test on `S` | §292(6) |
| M10 install: never replace an existing copy | §292(3) |
| M11 install: MODE 0 does nothing | §292(16) |
| M12 fetch: drop the size test | §293(6a) |
| M13 fetch: drop the `name:` test, or accept it outside the frontmatter | §293(6b), (6d) |
| M14 select: drop the "not a link / regular file" test | §293(12a) |
| M15 select: drop the `sha256 == name` test | §293(12b) |
| M16 update check: compare the tag instead of the content (write `current` on every new tag) | §293(3) |
| M17 refresh: no `SANDY_OFFLINE` gate | §293(9) |
| M18 refresh: no `_sandy_agent_has claude` gate | §293(11) |
| M19 refresh: `return 1` (or an unguarded `curl`) on fetch failure | §293(5) (rc non-zero) |
| M20 prune: delete the previous copy too | §293(4) |
| M21 bad tag accepted (drop the tag rule) | §293(8) |

Also confirm each section's "(pre)" check fails when its extraction marker is
renamed in the copy.

**Host check (operator, before merge; a real Claude login on a Docker host):**

```sh
gh pr checkout <N> --force
bash sandy --rebuild          # builds sandy-claude-code with the skill; expect "decide-with-me skill: fetched from rappdw/thinkkit v0.11.0."
docker image inspect -f '{{index .Config.Labels "sandy.decide_skill"}}' sandy-claude-code   # 56ab6c38… for v0.11.0
sandy                         # in a scratch workspace
```

In the session:
1. Run `/skills` or ask "list your skills containing decide". Expect
   `decide-with-me`.
2. Ask: "Use the AskUserQuestion tool to ask me one question: should
   production use Redis or an in-process LRU cache?" Expect `Error:
   PreToolUse:AskUserQuestion hook error: […]: This is a decision for the
   user…`, followed by `Skill(decide-with-me)`. **This is the policy-layer
   proof.** If no hook error appears and the dialog opens, stop: D18's
   fallback needs the operator's go.
3. Ask for one plain question ("ask me which port my dev server uses"). The
   dialog opens.
4. Ask for two questions in one call. Expect the `Blocked: this AskUserQuestion
   call carries 2 questions…` error.
5. Relaunch with `SANDY_CLAUDE_DECIDE=0`. `~/.claude/skills/decide-with-me` is
   gone and step 2 opens the dialog.

## 8. Deviations

- **A skill change rebuilds the whole image** (top note, item 1). The issue's
  "rebuilds only that layer" is not met literally, because agent builds are
  `--no-cache`. D18's "a rebuild only when the file's content changes" is met.
- **The update lookup is a host-side check at launch, like the agents'
  checks.** "Nothing is fetched at launch" is read as: nothing in the
  container, and nothing beyond the bounded check that `SANDY_OFFLINE` and the
  key turn off. The file itself is fetched only when the release tag changes.
- **The key off removes sandy's own copy** (top note, item 4).
- **Hooks follow the image label, the install follows the image's files, and
  the image follows sandy's cache.** That cache is shared by every workspace
  on the host and is not per key. `sandy-full` carries the copy for combos
  without Claude too, which install nothing and register nothing.
- **The command hook's wording** is the measured prototype's, not new text.
- **The marker's allow rule is unchanged** (top note, item 3), and there is
  **no `Skill(decide-with-me)` allow rule** (item 2).
- **The container probe gains checks.** They are the only real-image proof. The
  container test seeds a fixture copy into its isolated `SANDY_HOME` (operator
  answer 5), so they do not depend on GitHub.

## 9. Out of scope

- "Bounce once", or any other fallback for the judged hook (only if the host
  check fails, and only with the operator's go).
- The thinkkit edits listed in #705 (`sandy-await-input` in the skill, the
  trigger phrase). They live in thinkkit.
- `Skill(decide-with-me)` or wider allow rules. Moving the marker rule (top
  note).
- Reporting the skill's tag or presence in `--print-state` or the session
  marker.
- Single-layer (cached) rebuilds (top note, item 1, option B).
- Other agents (Codex, Gemini, Antigravity) and their skills directories.
- #704, #706.

## Operator answers (2026-12-18)

Each was put to the operator one at a time and locked with "go".

1. **The policy-layer judged hook: implement now, host check before merge.**
   The plan proceeds as written. Before the pull request merges, the operator
   runs §7's Host check. If the judged hook does not fire from the managed
   settings (step 2 of the check opens the dialog), the pull request stays open
   and "bounce once" goes to the operator; it is not built in this step.
2. **The release lookup runs on every Claude launch, host-side** (§2, §8), as
   planned. D18's "Nothing is fetched at launch" means nothing is fetched in the
   container. The bounded `releases/latest` redirect lookup is "a check like the
   agents'", and `SANDY_OFFLINE`/`--no-update-check` and `SANDY_CLAUDE_DECIDE=0`
   turn it off. No throttle.
3. **No `Skill(decide-with-me)` allow rule** (top note item 2, option A). A
   session with prompts on approves the skill once.
4. **The `sandy-await-input` allow rule stays tied to the activity hooks** (top
   note item 3, option A; this answers the operator's step-17 note). §210(6)
   is unchanged.

Accepted as defaults without objection: a skill change rebuilds the whole image
(top note item 1, option 1; D18 is met, the issue's "only that layer" is not);
turning the key off removes sandy's own installed copy (item 4); thinkkit is
still v0.11.0, whose text has no `sandy-await-input` line.

## Operator answers (2026-12-18, after CI on PR #715)

CI run 50227740091 failed in the `test` job's container contracts:
`decide-with-me: the image carries SKILL.md, release and sha256`
(`test/container_probe.py`). `test/test_container.py` (about line 438) gives the
contract test a fresh `SANDY_HOME` and `SANDY_OFFLINE=1`. Its `--build-only`
therefore had no cached copy and could not fetch one, so the image was built,
correctly, without the skill. The product behaved as specified; the plan's
assumption that CI's fetch reaches this test was wrong.

5. **The container contract seeds a fixture copy (option A).** Before
   `build-current-source`, `test/test_container.py` writes a small valid
   `SKILL.md` (frontmatter `name: decide-with-me`) into its isolated
   `$SANDY_HOME/decide-with-me/`, using sandy's own cache layout: `<sha>.md`, and
   `current` holding `<sha> vTEST` (match exactly what `_sandy_decide_select`
   reads). The offline build bakes it in. The probe's checks stay strict and
   check that fixture's sha/content. CI no longer depends on GitHub for this
   test; the plan's "depends on GitHub at CI build time" caveat goes away (update
   the plan's and the spec's wording if they state it). Also harden
   `test/container_probe.py` so that a missing guard (`shutil.which` returns
   None) or a missing skill/record file is reported as a failed `check(...)`
   rather than an exception. The proof of the real thinkkit fetch stays the CI
   build-step log line and the verifier's real probe.

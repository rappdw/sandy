# sandy: build plan for the `/step-loop:step` loop

The plan `/step-loop:step` runs. Each step below is a brief for one open issue: what must be
true when the step is done. How to build it is the planner's job, written to
`steps/NN-<slug>.md`. The contract is `SPECIFICATION.md`; the rules are in
`CLAUDE.md`; the reasons are in `docs/DESIGN-NOTES.md`.

## Status

| Step | Title | Issue | Depends on | Status |
|---|---|---|---|---|
| 01 | `--prune-orphans` honours `--dry-run` and rejects unknown arguments | #614 | — | done |
| 02 | Files sandy generates get explicit modes, whatever the caller's umask | #512, #528 | — | done |
| 03 | A launch with neither node nor jq still pins `crossSessionInbound` | #528 | 02 | done |
| 04 | A daemon or headless launch with no agent credential refuses instead of starting inert | #616 | — | done |
| 04a | macOS: a path spelled through `/System/Volumes/Data` is judged as the directory it is | #637 | — | done |
| 04b | A config key on no tier list warns instead of being dropped silently | #618 | — | done |
| 04c | A directory left at a credential mount target is repaired or refused before `docker run` | #646 | — | done |
| — | **Stop:** the operator releases 2.12.1 and bumps `build` to `2.13.0-dev` (D8); the agy spike (D13) is run before step 06 | | | |
| 05 | Announce the `all` agent alias as deprecated | #635 | — | done |
| 06 | Antigravity: the agent name and a pinned, verified image layer | #611 | — | done |
| 07 | Antigravity: its own home in the sandbox, apart from Gemini CLI's | #611 | 06 | done |
| 08 | Antigravity: credentials, `--login`, and refusal when there is none | #611 | 04, 07 | done |
| 09 | Antigravity: the agent command (interactive, headless, model, effort, permissions) | #611 | 08 | done |
| 10 | Antigravity: first-run screens seeded, workspace config protected | #611 | 09 | done |
| 11 | Antigravity: combos, pane identity and egress hosts | #611 | 10 | done |
| 12 | Antigravity: the agent guide, and a host acceptance harness | #611 | 11 | done |
| — | **Stop:** the operator released 2.13.0 and bumped `build` to `2.13.1-dev`. Steps 13 and 14 ship as **2.13.1** | | | |
| 13 | `--gc` and the launch sweep reap stranded proxies whatever their image's tag | #679 | — | done |
| 14 | macOS: a session that leaves `.git/config` alone unlocks it at the end | #670 | operator's Mac probe | done |
| — | **Stop:** the operator released 2.13.1 and bumped `build` to `2.14.0-dev`. Step 15 is additive and ships in **2.14.0** (D15) | | | |
| 15 | `--print-state` publishes each running session's agent activity | #685 | — | done |
| 16 | `--print-state` publishes each running container's in-container workspace path | #689 | 15 | done |
| — | **Stop:** the operator released 2.14.0 and bumped `build` to `2.14.1-dev`. Steps 17 and 18 are additive and ship in **2.15.0**, after the operator bumps `build` to `2.15.0-dev` (D19) | | | |
| 17 | A session waiting on the operator reads `waiting`: a pending question, a plan approval, a declared wait | #703 | — | done |
| 18 | Claude sessions get the `decide-with-me` skill by default, with `AskUserQuestion` routing hooks | #705 | 17 | done |
| — | **Stop:** the operator released 2.15.0 and bumped `build` to `2.15.1-dev`. Step 19 ships in **2.15.1** (D22) | | | |
| 19 | Claude sessions start in the fullscreen renderer unless the operator chose otherwise | #720 | — | done |
| — | **Stop:** the operator released 2.15.1 and bumps `build` to `2.16.0-dev`. Steps 20 to 25 (#702, restart and restore) are additive and ship in **2.16.0** (D23) | | | |
| 20 | Single-flight image builds: a launch waits for another build of the same image instead of building it twice | #727 | — | done |
| 21 | `--print-schema` `cli_flags` lists each command's sub-options | #728 | — | done |
| 22 | `--update-sessions --json` reports each image's build result, and exits 1 when a required build failed | #729 | 20, 21 | done |
| 23 | `sandy --restart --workspace P`: restart one daemon session with its recorded agent | #730 | 20, 21 | done |
| 24 | `--stop-all` records the sessions it stopped | #731 | 21 | done |
| 25 | `sandy --restore-sessions`: start the recorded sessions again and take over unsupervised containers | #732 | 22, 23, 24 | done |
| — | **Stop:** the operator released 2.16.0 and bumped `build` to `2.17.0-dev`. Steps 26 to 29 are additive and ship in **2.17.0** (D30) | | | |
| 26 | `selected.json` is a published contract, and records removed sandboxes | #740 | — | done |
| 27 | `sandy --print-briefs`: agent-written status briefs through a sandy-owned contract | #744 | — | done |
| 28 | `sandy-brief`: an in-container helper that stamps and writes the agent's status brief | #745 | 27 | done |
| 29 | Unprompted status briefs: the brief skill by default, kept current in bypassPermissions sessions | #746 | 27, 28 | done |

Status is `todo` or `done`. A step inserted later takes a letter suffix (`04a`) so
existing numbers never move. Only the operator adds a row.

**Which step closes which issue.** A step's commit carries `Fixes #N` only for the
issues listed here; every other step says `Part of #N`.

| Step | Closes | Part of |
|---|---|---|
| 01 | #614 | |
| 02 | #512 | #528 |
| 03 | #528 | |
| 04 | #616 | |
| 04a | #637 | |
| 04b | #618 | |
| 04c | #646 | |
| 05 | | #635 (stays open until the 3.0.0 removal), #610 |
| 06 to 11 | | #611, #610 |
| 12 | #611 | #610 (stays open: Copilot #612, Freehand #643, Gemini removal #613) |
| 13 | #679 | |
| 14 | #670 | |
| 15 | #685 | #503 |
| 16 | #689 | |
| 17 | #703 | #503 |
| 18 | #705 | |
| 19 | #720 | |
| 20 | #727 | #702 |
| 21 | #728 | #702 |
| 22 | #729 | #702 |
| 23 | #730 | #702 |
| 24 | #731 | #702 |
| 25 | #732, #702 | |
| 26 | #740 | |
| 27 | #744 | |
| 28 | #745 | |
| 29 | #746 | |

## Decisions

The operator's decisions for this plan. No agent changes a row. A row marked
`ASSUMED` was proposed by an agent and is not yet confirmed; no step starts while
one remains. The security invariants and the compatibility rules in `CLAUDE.md`,
and the records under `decisions/`, are operator decisions too.

| Id | Decision | Status |
|---|---|---|
| D1 | The gate is `bash test/run-tests.sh --host-only`, run inside the sandbox on Linux. | DECIDED 2026-12-07 (default, not challenged) |
| D2 | Steps merge into `build` by squash. Only the operator promotes `build` to `main`: by a fast-forward push of a `build` commit whose CI has passed (`main` requires linear history, and each step keeps its commit; corrected 2026-12-31, #676), after the operator's own macOS run of the host suite at the head of `build`. | DECIDED 2026-12-07 (default, not challenged) |
| D3 | CI is required: a step merges only when every workflow run for its head commit passed. Before the loop starts, the operator applies `steps/00-loop-setup.ci-on-build.patch`, so CI runs on pull requests to `build`. | DECIDED 2026-12-07 (default, not challenged) |
| D4 | The planner and the verifier run on Opus, the implementer on Sonnet. | DECIDED 2026-12-07 (default, not challenged) |
| D5 | A step never changes `SANDY_VERSION` or cuts a release. Only step 05 edits the README `## Deprecated` table, and only to add the `all` row. The operator does the version bumps D8 needs. | DECIDED 2026-12-07 |
| D6 | A step does not comment on, label or close an issue. The step's commit carries `Fixes #N` or `Part of #N` as the table above says; `Fixes` closes the issue when `build` reaches `main`. | DECIDED 2026-12-07 (default, not challenged) |
| D7 | New test sections start at §270. §268 merged with #642; §269 is used by the `fix/macos-firmlink-paths` branch, which step 04a builds on. | DECIDED 2026-12-07 (default, not challenged) |
| D8 | Two releases. Steps 01 to 04c are fixes and ship as **2.12.1**: the loop stops after step 04c, and the operator promotes `build`, releases 2.12.1 and bumps `build` to `2.13.0-dev`. Steps 05 to 12 ship as **2.13.0**: their new config keys and schema entries carry `since` 2.13.0, and the `all` row reads `2.13.0 (removal: 3.0.0)`. | DECIDED 2026-12-07 |
| D9 | The new agent is named `antigravity` (the binary is `agy`). Its keys are `ANTIGRAVITY_MODEL` and `SANDY_ANTIGRAVITY_AUTH`. It does not join `all`. No `agy` alias for now (one can be added later in a minor release). | DECIDED 2026-12-07 |
| D10 | Antigravity has its own whole home under `$SANDBOX_DIR/antigravity/`, never mounted itself: `antigravity/gemini/` is mounted at `~/.gemini`, and `antigravity/config/` at `~/.config/antigravity` (the spike showed agy keeps sign-in state there too). It never shares a directory with Gemini CLI. A combo with both `gemini` and `antigravity` is refused, with an error saying they share `~/.gemini` and to run them in separate sessions. Combos with any other agent are unaffected. | DECIDED 2026-12-07; layout REVISED by the operator 2026-12-09 (option A, step 07) |
| D11 | Under `auto` the order is: the sandbox's own login (made with `sandy --login antigravity`, kept in its home; a host sign-in sits in the OS keyring and cannot be forwarded), then `GEMINI_API_KEY`, then Google Cloud ADC. Exactly one is used. `SANDY_ANTIGRAVITY_AUTH=auto\|oauth\|api_key\|adc` forces one. `api_key` also writes `"modelProvider": "gemini"` into agy's settings; `adc` mounts the ADC file read-only and sets `AGY_ADC_AUTH=true`. The key is gated by value, as an ordered tier like `SANDY_CODEX_AUTH`: from a workspace `.sandy/config`, `api_key` and the value the environment or host config resolved need no approval, anything else does. With no credential, an interactive launch starts (log in inside); a daemon or headless launch refuses through step 04's helper. | DECIDED 2026-12-07 |
| D12 | Moot: D10 refuses a combo of Gemini CLI and Antigravity, so the two never share `GEMINI_API_KEY` in one session. | DECIDED 2026-12-07 |
| D13 | Before step 06, the operator runs a spike on a Docker host with a real Google login (`steps/antigravity-spike.sh`, written by the 2026-12-07 session). It answers: the release manifest and checksum source; where agy stores a login with no keyring; whether `agy -p` prints with stdout not a terminal; whether `modelProvider` or `AGY_ADC_AUTH` win over a login file in the home; what agy does with no credential; whether `--settings` exists and what else agy writes under `~/.gemini`. The findings go into steps 06 to 10's plans. Steps 06 to 12 are still proved here against stubs, and before promoting them the operator runs `test/acceptance-antigravity.sh` (step 12) with a real login. | DECIDED 2026-12-07 |
| D14 | `activity` is published in both `--print-state` modes. Light mode reads at most three capped host files per running container carrying a launch label (the claude record, the codex record, and that launch's marker copy), in one node parser process per call, with no docker spawn. Only node computes `activity`: a host without node publishes `activity: null` (a jq path is deferred to a follow-up issue). `null` means unknown; there is no not-computed marker for this field. A proxy sidecar's `activity` is `null` (no launch tie). | DECIDED 2026-12-12 (operator, #685 option 1); bound and proxy case DECIDED 2026-12-13; node only DECIDED 2026-12-13 (operator, after verify round 4) |
| D15 | Step 15 adds a field and so ships in a minor, **2.14.0**: its `since` is 2.14.0 and `schema_version` stays `4`. The operator bumped `build` to `2.14.0-dev` with the plan (D5). | DECIDED 2026-12-12 |
| D16 | Step 16 (#689) ships in **2.14.0** with step 15: `running_containers[].container_workspace_path`, a string or `null` (unknown), per running container, read from that launch's marker copy (the `"workspace"` the container sees in `/etc/sandy-session.json`), never derived from the mount rule. A proxy sidecar's is `null`. `since` 2.14.0; `schema_version` stays `4`. | DECIDED 2026-12-13 (operator, "go on #689") |
| D17 | Step 17 (#703) reports three waits on the operator, in the activity helper alone. A pending `AskUserQuestion` is `waiting` with detail `ask_user`. A pending `ExitPlanMode` is `waiting` with detail `plan_approval`. A turn that ends after the agent ran the no-op command `sandy-await-input` (which sandy ships in the image) is `waiting` with detail `declared`. A `Notification` `idle_prompt` does not downgrade any of the three. The `detail` list stays closed and gains exactly those three values. No free text from the agent is published. The design is the comment on #703 dated 2026-12-17; the record is `decisions/2026-12-17-decide-skill-waiting-signal-step-loop.md`. | DECIDED 2026-12-17 |
| D18 | Step 18 (#705): `rappdw/thinkkit` is the only source of the `decide-with-me` skill. sandy fetches that one file from thinkkit's latest release at image build, validates it, keeps it current with a check like the agents' (a rebuild only when the file's content changes), and installs it in each Claude sandbox as `decide-with-me`. Nothing is fetched at launch. Two `PreToolUse` hooks on `AskUserQuestion` go in the managed settings, only when the skill is present: a command hook that blocks two or more questions, and a model-judged hook for a single question that is the operator's decision. One config key turns the skill and the hooks off. If the model-judged hook does not work from the managed settings, or judges badly, the step stops and asks; the named fallback is "bounce once". Same record as D17. | DECIDED 2026-12-17 |
| D19 | Steps 17 and 18 add `detail` values, a config key and an image layer, so they ship in a minor, **2.15.0**: their `since` is 2.15.0 and `schema_version` stays `4`. The operator bumps `build` to `2.15.0-dev` before step 17 (D5). | DECIDED 2026-12-17 |
| D20 | The off switch for step 18 is `SANDY_CLAUDE_DECIDE`, a bool, default `1`, passive-safe (turning a convenience off loosens nothing). | DECIDED 2026-12-17 |
| D21 | Step 19 (#720): sandy adds `"tui": "fullscreen"` to the defaults it writes into the seeded Claude `settings.json` **only when the key is absent**, in every writer branch. The operator's value from the host `~/.claude/settings.json` (`"default"` included) always wins, and that is the opt-out: no new sandy config key. sandy does not set `CLAUDE_CODE_NO_FLICKER`, because it would override the operator's `"default"`. If the research shows the setting does not override one of Claude Code's automatic fallbacks, the step stops and asks. | DECIDED 2026-12-22 (operator, decide-with-me); REVISED by the operator 2026-12-22: the rig showed the setting loses to the fallback records, so the container also deletes `fullscreenBootPending`, `fullscreenBootStrikes` and `fullscreenAutoDisabled` from `.claude.json` at every start (option A, step 19) |
| D22 | Step 19 is a fix (a session must not lose fullscreen to Claude Code's automatic fallback) with no new key, field or flag, so it ships as **2.15.1**. | DECIDED 2026-12-22 (operator, decide-with-me) |
| D23 | Steps 20 to 25 carry out all seven items of #702 and ship in **2.16.0**, in the order item 5 (step 20), items 6 and 7 (steps 22, 23), then items 1 to 3 (steps 24, 25); step 21 comes first because every new flag is listed by it. Item 4 (`--stop-all --when-idle`) is out of sandy's scope (D27). Before step 20 merges, the operator bumps `build` to `2.16.0-dev`. | DECIDED 2026-12-22 (operator, with tidepool, rappdw/tidepool#53) |
| D24 | Each `--print-schema` `cli_flags` entry gains `sub_options`: an array of the flag names that command accepts (`[]` when none). Additive, so `schema_version` stays `4`. §91 checks every array against the command's real parser. Every flag steps 20 to 25 add is listed there; consumers detect support through `cli_flags`, never by version. | DECIDED 2026-12-22 (operator, decide-with-me) |
| D25 | `sandy --restore-sessions [--dry-run] [--yes] [--json]` restores the sessions `--stop-all` recorded **and** takes over every daemon container with no live supervisor through `--restart`'s path, whether or not the record lists it. | DECIDED 2026-12-22 (operator, decide-with-me) |
| D26 | Commands that act on many sessions or images report them with `--json` as `{"schema_version":4,"results":[...]}`, one object per session (or per image for `--update-sessions`), each with a `result` from a closed list and a `reason`; exit `0` when every one ended as it should, `1` otherwise. The text report goes to stderr and is not a contract. | DECIDED 2026-12-22 (operator, decide-with-me) |
| D27 | Sandy never gates a stop or a restart on whether a session looks busy: an agent's unsaved work in the container's tmpfs (`/tmp`, `$HOME` outside the bind mounts) is lost at any stop, and activity hooks cannot see it. No `--force`, no `busy` result, no `--stop-all --when-idle`. Asking the agent before a stop is the orchestrator's job (designed with tidepool over AMMP). The docs say what a stop loses. A report of it is #726, not scheduled. | DECIDED 2026-12-22 (operator) |
| D28 | `sandy --restart --workspace P [--json]` builds first, checks the stored approvals and the workspace before stopping anything (never answering a gate), then stops and starts the session with its **recorded** agent selection. Exit `0` restarted, `4` no session (as `--stop` and `--attach`), `6` refused before stopping (the session is left running), otherwise `--stop`'s or `--start`'s own code. One final stderr line: `restart: restarted`, `restart: no session for <P>`, `restart: refused before stopping (<cause>)`, `restart: stop failed (exit N)`, `restart: start failed (exit N): <cause>`. `--update-sessions`' restarts use the recorded agent too. | DECIDED 2026-12-22 (operator, with tidepool; exit `4` and the `6` line revised by the operator the same day) |
| D29 | `--update-sessions` exits `1` when a required image build failed, with or without `--json` (CLAUDE.md: a maintenance command exits `1` when its goal is unmet); today that failure leaves it at `0`. An optional rebuild that kept the old image (`held_back`) stays `0`. | DECIDED 2026-12-22 (operator) |
| D30 | Steps 26 to 29 are additive and ship in **2.17.0**; `schema_version` stays `4`. For the briefs (#744): one brief per agent per sandbox, `<agent>.json` (a per-session name may be added later, assigned by sandy, with `claude.json` staying the main session's file); step 27 is the minimal cut (brief directory, the marker's `brief_dir`, `--print-briefs`); the `sandy-brief` helper (#745, step 28) lands before or with the unprompted briefs (#746, step 29), which come right after. Whether the brief directory is its own mount or a subdirectory of an existing rw mount is the planner's call. | DECIDED 2026-12-23 (operator; #744 comment 8006607231; step 26 in 2.17.0 per its plan's operator answers) |

## Loop settings

The loop's settings are in `STEP-LOOP.md` at the repository root: integration
branch (`build`), CI (`required`), the gate, read-only paths, sandbox rules and
the rest. That file is the operator's, and it is the only place they are kept.
The round cap (four failed verify rounds, then stop and ask) is the plugin's own.

## The count

The orchestrator appends one line to `COUNT.jsonl` in each step's commit:

    {"step": "01", "title": "<Title>", "rounds": 1, "verdicts": ["PASS"],
     "stops": [], "human_items": 0, "started": "<UTC time>", "finished": "<UTC time>",
     "tokens": {"planner": null, "implementer": null, "verifier": null}}

It is written on one line. `rounds` counts verify rounds. `stops` lists each stop
with its reason. `human_items` counts what went to the operator. A token count the
runtime does not report is `null`.

## Conventions for every step

- **The gate is `bash test/run-tests.sh --host-only`** and it must pass with nothing
  loosened: no skipped, deleted or weakened test, and no existing test edited
  unless the brief names it. While working, run only the sections touched
  (`--only host --sections '§NNN,§89'`); run the whole gate once at the end. One
  suite at a time.
- **Every acceptance criterion has a check that would fail if the behaviour were
  removed.** Assert the property, not the presence of a mechanism: run the thing
  and check the outcome. A check that only exercises a fake, or greps the source
  for a name, proves nothing.
- **Mutation-test the guard, on a copy.** Break the behaviour in a copy of the tree
  in the scratch directory and see the check fail. Never mutate this checkout.
- **Faked and real are stated.** Each step's plan says, for each criterion, whether
  its proof is against a fake or the real thing.
- **macOS is unverified here.** This machine and CI are Linux. Host-side shell must
  still be right for macOS (bash 5 with BSD userland; the table in `CLAUDE.md`),
  and whatever could behave differently there is listed as unverified, for the
  operator's Mac run.
- **Stay inside the step.** Leave later steps' work alone even when it would be
  easy to do now.
- **Documentation moves with the code.** A change to behaviour, a flag, a message,
  an exit code or a config key updates `SPECIFICATION.md` (and its appendix), and
  `docs/guide/` when a user sees it. Generated files are regenerated with their
  script (`test/regen-*.sh`), never edited by hand.
- **New test sections** survive `set -euo pipefail` and the ERR trap, unset the
  `SANDY_*` variables they inherit from this sandbox, and take the next free `§`
  number (Decisions, D7).
- **No `tmux`, no `docker`, no `sandy --start|--stop|--attach`** in this sandbox.
  Tests use the suite's stubs.
- **Nothing under `.claude/` or `.github/`, and not `.gitmodules`.** A workflow
  change is a patch file beside the step's plan, applied by the operator.


---

## Step 01: `--prune-orphans` honours `--dry-run` and rejects unknown arguments (#614)

**Goal.** `sandy --prune-orphans --dry-run` removes nothing and says what it would
remove; an argument it does not know is an error.

**Build.** Sub-flag parsing for `--prune-orphans`, on the pattern `--gc` and
`--stop-all` already use; the `--help` text, the `cli_flags` entry and
SPEC §1 "Maintenance Flags".

**Acceptance.**
- Under `--dry-run`, with orphaned `sandy_*` networks present, no `docker network
  rm` runs (a docker stub records calls), the networks that would be reaped are
  listed, and the exit code is 0.
- Without `--dry-run`, the same fixture is reaped as before.
- An unknown argument exits 1, names the argument, and removes nothing.
- `--help` and `--print-schema` `cli_flags` describe `--dry-run` for
  `--prune-orphans`.

## Step 02: Files sandy generates get explicit modes, whatever the caller's umask (#512, #528)

**Goal.** A launch behaves the same under umask 002, 022, 027 and 077: the session
marker is never group- or world-writable, and the image's scripts and config are
readable by the container user.

**Build.**
- The session marker (#512): mode 0644 on the composed file before its rename, and
  on the per-launch copy before it is mounted, with the refusal and fallback the
  issue describes. The mount stays `:ro`.
- The image build (#528): absolute modes in every agent Dockerfile for
  `entrypoint.sh`, `user-setup.sh` and `/etc/tmux.conf`, in a form the classic
  builder accepts (not `COPY --chmod`).
- SPEC Appendix C.9 (the marker) and the appendix that lists generated files state
  the modes.

**Research.** Which other host-written files reach a container or the proxy with a
mode inherited from the umask. List them in the plan; fix the ones that are the
same one-line change, and name the rest under Out of scope.

**Acceptance.**
- Under umask 002 and under umask 077, a stubbed launch leaves both marker copies
  at exactly 0644.
- If the mode cannot be set on the host-side marker, the launch is refused with a
  message that says why.
- Every generated agent Dockerfile, the combo one included, sets absolute modes
  that make `user-setup.sh` readable and executable by a non-root user and
  `tmux.conf` readable; proved on the generated text under umask 077.
- The Dockerfile text changes, so the build hash changes and each host rebuilds
  once: the plan says so, and the step does not suppress it.
- Unverified here: a real image built under umask 077 starting a real container.

## Step 03: A launch with neither node nor jq still pins `crossSessionInbound` (#528)

**Goal.** On a host with no node and no jq, a launch pins `crossSessionInbound` in
Claude's user settings instead of printing "NOT written … cannot be merged".

**Build.** The no-tool branch, by one of the two routes #528 names under
"Related": the no-tool settings seed writes the key itself, or the awk
top-level-key writer from #505 is generalised to a string value.

**Research.** Read `docs/security/CROSS_SESSION_INBOUND.md` first: sandy's explicit
write is load-bearing and goes to both settings files. Choose the route that keeps
that true and say why.

**Acceptance.**
- With node and jq both absent from `PATH`, a stubbed launch leaves the key at the
  configured value in every settings file the node and jq branches write it to,
  and prints no "NOT written" line.
- Other keys already in the file survive, in all three branches.
- A planted symlink at the settings file is still refused or removed, never
  written through (§129, §169).

## Step 04: A daemon or headless launch with no agent credential refuses instead of starting inert (#616)

**Goal.** `sandy --start --agent codex` with no Codex credential fails fast and says
how to log in, instead of reporting ready for a session parked on a sign-in screen.

**Build.** In `load_codex_credentials`: when nothing is found and the launch is
supervised, headless or has non-TTY stdin, an error naming `sandy --login codex`,
the `.fatal` marker, exit 1 (the `--start` client exits 6). The same gap closed for
OpenCode and Grok where the research finds it. One shared helper, so a new agent
(steps 06 to 12) gets the refusal by calling it.

**Research.** How Gemini and Mirror do this today, and which of Codex, OpenCode and
Grok lack it. An interactive launch on a terminal must still start, so the user can
log in inside the container.

**Acceptance.**
- For each agent that had the gap: `--start`, a headless `-p` launch and a launch
  with non-TTY stdin, each with no credential, exit non-zero, name the login
  command, and (`--start`) leave the `.fatal` marker with the client exiting 6.
- No container is started in those cases (the docker stub records no agent `run`).
- With a credential, each of those launches proceeds as before.
- An interactive launch on a terminal with no credential still starts.
- In a combo, a missing credential for one agent refuses the daemon launch and
  names that agent.
- Unverified here: what Codex's own no-credential screen looks like (host pty rig).

## Step 04a: macOS: a path spelled through `/System/Volumes/Data` is judged as the directory it is (#637)

**Goal.** On macOS, `/System/Volumes/Data/Users/me` and `/Users/me` name the same
directory through a firmlink. Every gate that compares a path with `$HOME`,
`$SANDY_HOME` or the workspace reaches the same verdict whichever spelling it is
given. Today a firmlink spelling slips past the gitdir gate's hard refusal (to the
approval prompt) and counts as "outside `$HOME`" in the symlink gate.

**Start from the existing work.** Branch `fix/macos-firmlink-paths` (2 commits, head
`8a2d448`, no pull request) already implements most of this. It was branched from
`a1545e9`, before #642 (`e656497`) merged. Build on it, rebased onto `main`, rather
than starting again; its own tests may already use §269 (D7).

**Reconcile with #642.** #642's workspace refusal already catches the firmlink by
identity (`-ef` walks over ancestors), not by spelling. The step settles one approach
for the shared physical-path helper so the two don't disagree, and does not add a
second normalization next to #642's.

**Research.** The audit #637 asks for: every comparison against `$HOME`,
`$SANDY_HOME` and the workspace, each classed security-relevant or consistency-only,
recorded in the PR. Which of them the branch already covers.

**Acceptance.**
- The gitdir gate refuses outright a gitdir that is or holds `$HOME`, or that is, lies
  under or holds `$SANDY_HOME`, when spelled through `/System/Volumes/Data`.
- The symlink gate classes a link whose target is spelled through the firmlink the same
  as the plain spelling.
- Entering a workspace through the firmlink gives the same sandbox (slug) as the plain
  path.
- A `/System/Volumes/Data/` path whose remainder is not the same directory (same
  device and inode) is left alone.
- On Linux nothing changes: the rewrite runs only on Darwin.
- Linux-runnable checks through stubs, plus one Darwin-only check against the real
  firmlink. Unverified here (the loop runs on Linux): the Darwin-only check, which the
  operator's macOS run covers.

## Step 04b: A config key on no tier list warns instead of being dropped silently (#618)

**Goal.** A misspelled key (`SANDY_AGNET=codex`, `SANDY_EGRES=strict`) in any config
file gets a warning at launch naming the file, the line and the key, with a "did you
mean" hint when a real key is close. Today `_load_sandy_config` exports only listed
keys and has no else branch, so the launch silently uses defaults.

**Research.** What `.secrets` files hold in practice: whether a name that is neither
`SANDY_*` nor a known credential is legitimate there (the issue leaves the rule for
those files open). If the answer needs a policy choice, stop and ask the operator
rather than picking one. How `--validate-config` already finds `unknown_keys`, so the
launch and the validator share one definition of "unknown".

**Acceptance.**
- An unknown `SANDY_*` key in host or workspace `config` warns once per key per launch,
  with the file and line, and the launch proceeds as before.
- A close misspelling gets a "did you mean" naming the real key.
- Removed keys still hard-error naming the replacement, unchanged.
- Known keys, privileged and passive, produce no new output.
- The warning uses sandy's existing launch warning (`warn`), and the introspection
  flags (`--print-state`, `--print-schema`, `--validate-config`, `--print-version`)
  print nothing new: exactly one JSON document on stdout and nothing on stderr, as
  their stream contract requires (§92).
- `--validate-config` and the launch agree on which keys are unknown.

## Step 04c: A directory left at a credential mount target is repaired or refused before `docker run` (#646)

**Goal.** Sandy binds per-launch credential files onto paths inside the persistent
agent homes in the sandbox. If a directory sits at one of those targets, every launch
of the workspace fails at `docker run` with Docker's raw "not a directory" error,
naming a temp path rather than the sandbox path. The operator hit this on macOS, and
`rmdir` fixed it. The binds are:
- Claude: `$CRED_TMPDIR/.credentials.json` → `~/.claude/.credentials.json`, inside
  `$SANDBOX_DIR/claude` (`sandy:26207`).
- Gemini: `oauth_creds.json` / `tokens.json` → `~/.gemini/`, inside `$SANDBOX_DIR/gemini`.
- Codex: `auth.json` → `~/.codex/auth.json`, inside `$SANDBOX_DIR/codex`.
- OpenCode: `auth.json` → `~/.local/share/opencode/auth.json`, inside
  `$SANDBOX_DIR/opencode/share`.

**Research.**
- Find every `-v <file>:<path>` whose `<path>` lies inside a sandbox-owned rw mount,
  from the argv rather than from this list: Claude's profile mount and any other
  file bind may belong on it too.
- Whether one helper, run once over the assembled argv just before `docker run`, can
  cover them all, both in foreground mode and under the `--start` supervisor.
- The existing symlink-safe helpers (§129, §169) this must reuse.

**Acceptance.**
- **Empty directory at a target:** it is removed with one `warn` naming the sandbox
  path, and the launch proceeds. The removal walks from the sandbox anchor and never
  follows a link.
- **Non-empty directory, a symlink, or anything else that is not a regular file:** the
  launch refuses before `docker run`, with an error naming the sandbox path and the
  command to inspect it. Under `--start` it drops the `.fatal` marker (client exit
  `6`).
- **Missing bind source:** a bind source that is not a regular file when the argv is
  assembled is an error naming it, so a missing or unshared temp file is reported by
  sandy, not discovered by Docker.
- **Unchanged cases:** a target that is a regular file or absent produces no new
  output.
- **Tests:** host tests plant each case in a fixture sandbox for Claude, Codex and
  OpenCode (and Gemini if its bind is reachable without the real agent). They assert
  on the stub-recorded argv and the fixture's state (`_fx_a6`, `_a6_launch`), not by
  grepping `sandy`. Removing the guard in a scratch copy makes them fail.
- **Docs:** SPECIFICATION's launch sequence and appendix E note the check.

## Step 05: Announce the `all` agent alias as deprecated (#635)

**Goal.** Every launch that uses `all` warns that it goes away in 3.0.0 and names
the replacement; the README records the deprecation. `all` still works.

**Build.** The launch warning; the README `## Deprecated` row
(`2.13.0 (removal: 3.0.0)`, Decisions D8); `docs/guide/configuration.md`,
SPECIFICATION.md (`SANDY_AGENT`, `--agent`) and `--help`. The removal itself is
3.0.0 work and stays out.

**Research.** How the Gemini announcement in 2.10.0 was built and what §138 checks
(the warning's first `SANDY_*` token, the *since* cell's form, the rule in
`decisions/2026-11-20-deprecation-in-a-minor.md`). Whether §138 compares the row's
version with `SANDY_VERSION`, which is `2.13.0-dev` and is not this step's to
change: if it does, stop and ask.

**Acceptance.**
- `SANDY_AGENT=all` and `--agent all` each warn once per launch, naming
  `SANDY_AGENT=claude,codex`-style explicit lists as the replacement, and the
  launch proceeds with the same four agents in the same pane order as before.
- An explicit agent list gives no warning.
- The warning never appears in `--print-schema`, `--print-state` or
  `--validate-config` output.
- The README row exists in the form §138 accepts, and §138 passes.

---

Steps 06 to 12 add Antigravity CLI (`agy`) as an agent (#611). Read the issue first:
it records what a research run of the 1.5.13 binary found. Read
`decisions/2026-10-20-mirror-agent.md` and how Mirror is wired in (the most recent
agent added) for the integration surface. Nothing in these steps removes or
changes Gemini CLI. Each step ships the SPECIFICATION text for what it adds; step
12 writes the user guide.

Every step from 06 on carries the same two unverified items, by design: a real
image build, and a real `agy` run with a login. Step 12's harness is how the
operator checks them (Decisions D13).

## Step 06: Antigravity: the agent name and a pinned, verified image layer (#611)

**Goal.** `SANDY_AGENT=antigravity` is a known agent, and sandy can build an image
that contains a pinned, checksum-verified `agy`.

**Build.** The agent name in `SANDY_AGENT` / `--agent` validation and the
`--print-schema` agent list (additive, `since` 2.13.0, no `schema_version`
change); `generate_dockerfile_antigravity` and the combo image's install step; an
update check; the version file.

**Research.** Start from the spike's findings (D13). Known on 2026-12-07: Google's installer
(`https://antigravity.google/cli/install.sh`) reads
`https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/<platform>.json`
(`linux_amd64`, `linux_arm64`), a JSON object with `version`, `url` and `sha512`; the
`url` is a `.tar.gz` on `storage.googleapis.com` holding one member, `antigravity`
(1.5.25 checked: sha512 matched). The installer itself has no version pin and edits
shell rc files, so sandy reads the manifest and extracts the binary itself. Still to
settle: how a pinned (not latest) version is fetched, since the manifest names only
the current release (whether older `url`s stay downloadable, and where their sha512
is recorded once the manifest moves on); the arm64 tarball's name and member. Check
from this machine what can be fetched; say what could not.

**Acceptance.**
- The generated Dockerfile downloads a named version for the build architecture
  (`dpkg --print-architecture`, not a fixed `amd64`), verifies its sha512 and
  fails the build on a mismatch.
- `AGY_CLI_DISABLE_AUTO_UPDATE=true` is set in the image.
- The version probe is `agy --version`, and an empty result fails the build
  (SPEC §5).
- Every build path goes through `_sandy_build_allowed`.
- `--print-schema` lists the agent; §91 and the schema checks pass; the generated
  docs are regenerated.
- `antigravity` is not a member of `all`.
- Until step 08 lands, a launch with `SANDY_AGENT=antigravity` refuses with a
  message that the agent is not complete yet, rather than starting something
  half-built.

## Step 07: Antigravity: its own home in the sandbox, apart from Gemini CLI's (#611)

**Goal.** Antigravity's state persists per sandbox and never shares a directory
with Gemini CLI, in a new sandbox or an existing one.

**Build.** `$SANDBOX_DIR/antigravity/`, mounted whole at `~/.gemini` (Decision D10);
creation on demand in a sandbox made by an older sandy. The refusal of a combo that
holds both `gemini` and `antigravity`, before anything is created or started.

**Research.** The spike's list of what agy writes under `~/.gemini` (D13), to confirm
nothing outside that directory needs persisting.

**Acceptance.**
- The recorded `docker run` argv mounts the sandbox's `antigravity/` paths
  read-write, and no Antigravity path resolves into the sandbox's `gemini/` home.
- A combo holding both `gemini` and `antigravity` (any order, with or without other
  agents) exits non-zero before any container starts, and the error says they share
  `~/.gemini` and to run them in separate sessions. `--start` leaves the `.fatal`
  marker and the client exits 6.
- With `antigravity` alone or beside any other agent, the sandbox's `gemini/` home is
  not mounted unless `gemini` is selected.
- A sandbox created before this step (the frozen fixture) launches with
  `antigravity`: the directory is created, nothing else in the sandbox changes,
  and `SANDY_SANDBOX_MIN_COMPAT` stays `2.0.0` (§51, §60).
- Host-side writes into the new directory follow the staging rule (§190) and
  never write through a planted link (§169).
- `--print-state`'s agent-home mapping covers the new agent, additively.

## Step 08: Antigravity: credentials, `--login`, and refusal when there is none (#611)

**Goal.** Exactly one Antigravity credential reaches the container, chosen in a
documented order; without one, a daemon or headless launch refuses.

**Build.** `load_antigravity_credentials` (Decision D11);
`SANDY_ANTIGRAVITY_AUTH` as a passive key gated by value, as an ordered tier like
`SANDY_CODEX_AUTH` (D11), with its enum validated; for `api_key`, the managed
`"modelProvider": "gemini"` setting; for `adc`, the read-only ADC mount and
`AGY_ADC_AUTH=true`;
`sandy --login antigravity`; the refusal through step 04's helper. The step-06
"not complete yet" refusal is removed here only if step 09 is not needed to launch;
otherwise it stays until step 09.

**Research.** From the spike (D13): where `agy` stores a sandbox login without a
keyring, and whether the selected mode wins over a login file left in the home (the
one-credential rule). The flag or setting that selects `GEMINI_API_KEY` (#611 names
`--settings '{"modelProvider":"gemini"}'`) and ADC. `agy` waited up to 60 s for a
pasted login code with stdin closed: sandy must decide before starting it.

**Acceptance.**
- With a sandbox login and `GEMINI_API_KEY` both present, `auto` uses only the
  login; each `SANDY_ANTIGRAVITY_AUTH` value passes only its credential; an
  invalid value warns, naming the key and the valid values, and behaves as `auto`.
- No case puts two Antigravity credentials in the container's environment or
  mounts, and under `api_key` or `adc` a login file in the home is not what agy uses
  (proved by the spike's answer, not assumed).
- From a workspace `.sandy/config`, `oauth` or `adc` (when not what the user resolved)
  goes through the approval prompt, and a headless or non-TTY launch fails closed.
- `--start`, headless and non-TTY launches with no credential refuse as in step
  04, naming `sandy --login antigravity`.
- No credential value appears in a log line, an error, or `--print-state`.
- The key has its row in `docs/guide/configuration.md` (§119) and the generated
  tier lists are regenerated.

## Step 09: Antigravity: the agent command (interactive, headless, model, effort, permissions) (#611)

**Goal.** Sandy starts `agy` with the right arguments for an interactive session
and for `-p`, and reports a headless run honestly.

**Build.** `build_antigravity_cmd`; `ANTIGRAVITY_MODEL` with `SANDY_MODEL` as the
general key; the `SANDY_EFFORT` mapping; the `SANDY_SKIP_PERMISSIONS` mapping to
`agy`'s bypass flag; continue and resume; `_sandy_translate_args` rules for this
agent.

**Research.** `agy`'s current flags from its own `--help` and the reference page
#611 links, not from memory. Two findings from #611 to design for: a bad key exits
3, and a one-shot run that cannot get an approval **denies the action quietly and
exits 0**.

**Acceptance.**
- Every value interpolated into the command string is quoted with `printf %q`,
  per token for list-valued keys (§128); a model name containing a quote or a
  space cannot break out.
- `-p PROMPT` produces the one-shot form with the prompt intact; an interactive
  launch produces the TUI form; continue is used where a prior session exists and
  `--new` starts fresh.
- An effort value `agy` does not accept is named in a warning, not passed through.
- A headless run that exits 0 after a quiet denial is not presented as plain
  success: sandy says so on stderr, in a form the brief's plan specifies.
- A user's own flags after sandy's are passed on; none is silently dropped (the
  class of #490).

## Step 10: Antigravity: first-run screens seeded, workspace config protected (#611)

**Goal.** A first launch never stops on a theme, render-mode or trust screen, and
the workspace files that steer `agy` are read-only in the container.

**Build.** The seeds that get past each first-run screen, written host-side with
the staging rule; `.agents/` on the protected-path list (hooks, `mcp_config.json`,
skills, workflows, agents); the same treatment Gemini's `.gemini/.env` got, if
`agy` reads a workspace `.env` or `.gemini/settings.json`.

**Research.** The first-run screens and what settles them. This needs the real TUI:
try the pty rig in the scratch directory with a throwaway home. If the binary
cannot be run here, stop with a host action: a script the operator runs on a host
that prints what each screen wrote.

**Acceptance.**
- Each seed is written through `_sandy_stage_begin` / `_sandy_stage_commit`, and an
  existing value of the user's is preserved.
- `.agents/` (when it exists on the host) is mounted read-only with its ancestors
  pinned (§246), and appears in `--print-protected-paths` and the SPEC list.
- A daemon launch whose seed could not be written refuses with `.fatal`; it never
  reports ready for a session on a first-run screen.
- Unverified here unless the rig ran: that the seeds actually skip each screen in
  the pinned `agy` version.

## Step 11: Antigravity: combos, pane identity and egress hosts (#611)

**Goal.** `antigravity` works as one of two to four agents in a combo (any agent
but `gemini`, which step 07 refuses beside it, D10), and under
strict egress it can reach what it needs and nothing else is opened for it.

**Build.** Combo support (the `sandy-full` image already has the binary from step
06): pane spawn order and `@sandy_pane_agent` for the new agent; the hosts `agy`
contacts added to the strict allowlist only when the agent is selected.

**Research.** The egress hosts. #611 has candidates read from the binary, not
confirmed. Measure behind the proxy if a run is possible here; otherwise ship the
candidates marked as unconfirmed in the SPEC and list the measurement as a host
action for step 12's harness.

**Acceptance.**
- In a combo, the pane order follows `SANDY_AGENT` and each pane carries
  `@sandy_pane_agent` with the right name (§171), with `antigravity` in any
  position.
- Under strict egress, the allowlist contains the Antigravity hosts when the agent
  is selected and does not when it is not.
- A combo of five agents is still refused, and the message names the limit.
- Telemetry is on by default in `agy` with no environment opt-out: SPEC and the
  security notes say so. Sandy does not claim to disable it.

## Step 12: Antigravity: the agent guide, and a host acceptance harness (#611)

**Goal.** A user can read how to use the agent, and the operator can prove it on a
real Docker host with one script.

**Build.** The `docs/guide/agents.md` section (install, login, the credential
order, model and effort, what is protected, telemetry, known limits, and that it
cannot share a session with Gemini CLI); the text that still calls Antigravity
"planned for sandy 3.0.0" now that it ships in 2.13.0 (D8): `README.md` (the agent
table and the `## Deprecated` row), `SPECIFICATION.md`, and the Gemini deprecation
warnings in `sandy` (find every instance with
`grep -n -i 'planned for.*3\.0\.0' README.md SPECIFICATION.md sandy docs/guide/*.md`);
`test/acceptance-antigravity.sh` against an isolated `$SANDY_HOME`
(`test/lib-isolated-home.sh`), and an entry in the integration runner.

**Acceptance.**
- The harness, run on a Docker host, checks: the image builds and
  `agy --version` matches the pin; a headless launch with a credential answers a
  trivial prompt; a daemon launch with no credential exits 6 within seconds; a
  first interactive launch reaches the prompt with no first-run screen; state
  persists across two launches; the hosts contacted under strict egress are
  printed for comparison with the allowlist.
- The harness refuses to run inside a sandy sandbox, and exits non-zero on any
  failed check.
- No text says Antigravity is planned for 3.0.0; the Gemini deprecation warning
  and README name it as available since 2.13.0.
- The guide matches the behaviour steps 06 to 11 shipped (the verifier reads it
  against the code), and `docs/guide/configuration.md` has every new key.
- Unverified here: everything the harness checks. This step's report gives the
  operator the exact command to run it.

## Step 13: `--gc` and the launch sweep reap stranded proxies whatever their image's tag (#679)

**Goal.** A proxy sidecar whose agent is gone is removed by `--gc`, and by the
sweep every launch runs, even when the proxy runs an image a later rebuild
untagged. Today both sweeps decide what a container is by its image name
(`_sandy_dead_owner_containers_list`, `_sandy_reap_stranded_proxies`). A
container whose image `docker ps` reports as a bare id matches no name and is
skipped silently, so after a proxy rebuild and a Docker restart (`--restart
on-failure:5`) proxies pile up: the operator found 13 on 2026-12-11.

**Research.**
- What identifies a proxy without its tag: the entrypoint
  (`/usr/local/bin/sandy-proxy`, `generate_dockerfile_proxy`), the image labels
  (`sandy.proxy_src`, `sandy.proxy_epoch`; which sandy versions stamped them),
  and a new run-time label on the proxy's `docker run`. Pick what also covers
  proxies started by earlier sandy versions.
- What identifies an agent container without its tag (the inherited
  `sandy.managed` image label, the `sandy-` name, the `sandy.daemon` label), so a
  daemon agent on a rebuilt image is classified too.
- How to get the fields in one `docker ps -a` (`{{.Command}}`, `{{.Labels}}`)
  rather than a `docker inspect` per container.

**Acceptance.**
- **Untagged proxy, no agent container, lock not held:** reaped by the launch
  sweep (with its existing warning) and listed and reaped by `--gc`.
- **Untagged proxy whose agent container exists, or whose workspace lock is
  held (#498):** kept by both.
- **An agent container named `sandy-proxy-<hash>`** (a workspace named `proxy`,
  #36 "B2") is never treated as a proxy, tagged or not.
- **Untagged daemon agent** is classified by `--gc` like a tagged one (kept when
  its tmux session is alive, reaped when not), and `--print-state`'s orphan count
  agrees with `--gc`.
- **A container neither rule identifies** is still skipped, never reaped.
- **Tests:** a host section stubs `docker ps -a` (and any inspect) with
  bare-id rows for each case above and asserts on what each sweep removes.
  Restoring the name-only gate in a scratch copy makes it fail.
- **Docs:** SPECIFICATION's `--gc` and stranded-proxy text say how a proxy and
  an agent are recognised; DESIGN-NOTES records the incident.

## Step 14: macOS: a session that leaves `.git/config` alone unlocks it at the end (#670)

**Goal.** On macOS, sandy locks `.git/config` (`chflags uchg`) for a session and
clears the lock at the end only if the file's ctime is unchanged. Something
changes that ctime during every session, so the lock stays on and host writes to
`.git/config` fail until `sandy --unlock`.

**Precondition (host action).** The operator runs the probe in #670 on the Mac
(ctime, flags and xattrs before and after a short launch, and the ctime in the
sandbox's uchg record). The planner starts from that output. Without it, this
step stops and asks.

**Acceptance.**
- A session that does not write `.git/config` leaves it unlocked, with no
  "flags changed" warning.
- The guard still keeps the lock (and warns) when the file was really replaced
  or its flags were changed by someone else: same inode and exactly the flags
  sandy set, or whatever the probe shows to be the right test.
- `_sandy_uchg_supported` stays the one off switch; nothing is cleared through
  a link (§248).
- **Tests:** host tests for the new rule, including a mutant that restores the
  ctime-only comparison. macOS behaviour is unverified on Linux; the step's
  report gives the operator the Mac command to confirm it.
- **Docs:** SPECIFICATION §248 text and the session-end message describe the
  new rule.

## Step 15: `--print-state` publishes each running session's agent activity (#685)

**Goal.** Each `running_containers[]` entry in `--print-state` (full and light) carries
`activity`: what the agent sessions of that container's current run are doing
(`working`, `waiting`, `idle`, `ended`), re-validated from the session activity
record that the claude and codex hooks already write. The shape is the one in #685's
proposal; the plan pins every name, enum and null case, because a consumer (tidepool)
builds against it.

**Research.**
- The record's writers (the claude hook in `managed-settings.json`, the codex
  managed hooks), its v1 format, where it sits on the host
  (`<sandbox>/claude/activity/`, `<sandbox>/codex/activity/`), and its 24 h pruning.
- How to tie an entry to the current run cheaply: an additive `launch_id` on each
  record entry (written by the hook from what the container already knows), matched
  against what `--print-state` knows about the running container without a
  `docker inspect`. If no such id is available in light mode, say so and stop.
- The light-mode budget (2 docker spawns) and where `running_containers[]` is built
  in each mode.

**Acceptance.**
- **Shape:** `activity` is `null` or `{summary, since, sessions[]}` exactly as #685
  states. `summary` is the most urgent state (`waiting` > `working` > `idle` >
  `ended`), or `null` with no entries; its `since` is the earliest `since` among
  the sessions in that state.
- **Only this run:** entries from an earlier run of the container's sandbox are not
  published.
- **`null` means unknown:** no hook for the agent, the key off, no record, or a record
  too old to carry the run id. Never `null` for a container whose record says it
  has no sessions; that is an empty list.
- **Re-validation:** every rule in #685's "Re-validation" list, each with a check that
  feeds a hostile record (oversize file, bad enum, bad id, bad timestamp, negative or
  huge count, free-text `detail`, undeclared `session_name`, extra fields) and
  asserts what is published.
- **Light mode:** carries the field, with no added docker spawn (asserted on the
  stub's call count), bounded by running containers, not sandboxes.
- **Contract:** `--print-schema` describes the field; SPEC_INTROSPECTION.md lists it
  with `since` and its null cases; SPECIFICATION.md says that the record (or the
  published subset of it) is no longer sandbox-internal. No `schema_version` bump.
- **Tests:** a host section with fixture records and a stubbed `docker ps`, for both
  modes. A scratch copy that drops the run filter, or any one validation rule, makes
  it fail.

## Step 16: `--print-state` publishes each running container's in-container workspace path (#689)

**Goal.** Each `running_containers[]` entry in `--print-state` (full and light)
carries `container_workspace_path`: the path the container's workspace is mounted at
inside the container, so a host-side tool can map an absolute path an agent printed
back to the host workspace without re-deriving sandy's mount rule (#508 item 2).
#689 states the ask, the consumer's join rule and the caveats.

**Research.**
- That launch's marker copy (`<sandbox>/launch/<id>/`, read by step 15's light-mode
  pass) and its `"workspace"` key; how `_sandy_container_ws_for` computes it today.
- How step 15 ties a running container to its launch (`sandy.launch_id`), so this
  field reuses the same read and adds no docker spawn and no second pass.
- macOS: the `/System/Volumes/Data` spelling of `workspace_path` (2.12.1+) against
  the in-container path.

**Acceptance.**
- **Shape:** `container_workspace_path` is a string or `null`, on every
  `running_containers[]` entry, both modes, beside `activity`.
- **Source:** the value is the launch marker copy's `"workspace"`, validated as an
  absolute path (starts with `/`, no NUL or newline, no `..` or `.` component, no
  trailing `/` except the root, a sane length cap). Anything else is `null`.
- **`null` means unknown:** no launch label, a proxy sidecar, no marker copy, a link
  where the copy or its directory should be, an unreadable or invalid marker, or an
  invalid value. Each has a check beside a positive control.
- **Light mode:** no added docker spawn (asserted on the stub's call count) and no
  extra pass over the sandboxes; it rides step 15's read.
- **Contract:** `--print-schema` describes the field; SPEC_INTROSPECTION.md lists it
  with `since` 2.14.0, its null cases, the consumer's join rule (the path is the
  prefix only when followed by `/` or the end of the string) and #689's two caveats
  (host spelling on macOS; paths outside the workspace are not mapped).
  SPECIFICATION.md C.2 updated. No `schema_version` bump.
- **Tests:** a host section with fixture sandboxes, marker copies and a stubbed
  `docker ps`, both modes, checking the published value against expected strings
  written in the test. A scratch copy that drops the validation or reads the value
  from the mount rule instead of the marker makes it fail.

## Step 17: A session waiting on the operator reads `waiting`: a pending question, a plan approval, a declared wait (#703)

**Goal.** A Claude session that is waiting on the operator is published as `waiting`
in `running_containers[].activity`, with a `detail` that says which kind of wait,
in the three cases D17 names: a pending `AskUserQuestion`, a pending `ExitPlanMode`
approval, and a turn that ends after the agent ran `sandy-await-input`. Today the
first two read `working` and then `idle`, and the third reads `idle`, exactly like a
finished turn. The change is in the activity helper and its vocabulary; the shape
of `activity` (step 15) does not change.

**Research.** Measure on the current Claude Code, in the pty rig, before planning
around any of it. Record the version and what each run showed.
- `PreToolUse` and `PostToolUse` fire for `AskUserQuestion` and for `ExitPlanMode`,
  with those `tool_name` values.
- What Esc or a cancel on each dialog fires: a `PostToolUse`, a failure event, or
  nothing (an interrupt fires nothing today).
- `PreToolUse` for Bash carries `tool_input.command` as the agent typed it.
- The order of `PostToolUse` and `Stop` after the marker command.
- With `SANDY_SKIP_PERMISSIONS=false`, whether the marker's Bash call stops on a
  permission prompt, and which allow rule for the exact command prevents that.
- Whether Codex's `PreToolUse` carries the command. Codex is out of scope for this
  step; write down what was found.

**Acceptance.**
- **The command:** the image has `sandy-await-input` on `PATH`. It prints nothing
  and exits `0`.
- **Tool waits:** `PreToolUse` for `AskUserQuestion` gives `waiting` with detail
  `ask_user`; for `ExitPlanMode`, `waiting` with detail `plan_approval`. The
  `PostToolUse` for either gives `working`.
- **Declared wait:** a `PreToolUse` for Bash whose command is exactly
  `sandy-await-input`, or exactly
  `command -v sandy-await-input >/dev/null && sandy-await-input`, marks the session.
  A `Stop` for a marked session gives `waiting` with detail `declared`. A `Stop`
  for an unmarked session gives `idle`, as today. No other command string marks.
- **The mark clears:** on `UserPromptSubmit` (state `working`), on a `PreToolUse`
  for any other tool or command, on `SessionStart` other than `source=compact`, and
  on `SessionEnd`.
- **No downgrade:** a `Notification` `idle_prompt` that arrives in any of the three
  waits leaves the state `waiting` and its detail unchanged. Every transition this
  brief does not name is unchanged, a `permission_prompt` wait included.
- **No prompt for the marker:** with permission prompts on, the marker's Bash call
  does not wait on an approval. How is for the plan, from the research; it allows
  that one command string and nothing wider.
- **Vocabulary:** `_SANDY_ACT_DETAILS` gains `ask_user`, `plan_approval` and
  `declared`. `--print-schema` lists them, both projectors publish them, and any
  other `detail` is still published as `null`. No free text from the record is
  published. No `schema_version` bump.
- **Trust is unchanged:** the documents say that the agent can run the marker at
  will, and that activity is a report, never a boundary.
- **Contract:** SPEC_INTROSPECTION.md lists the three values with `since` 2.15.0.
  SPECIFICATION.md's state table carries the new transitions and the version they
  were measured on. `docs/guide/` says what `waiting` now covers.
- **Tests:** a host section that feeds the helper recorded hook payload sequences
  and asserts the published `activity` for each case above, in both
  `--print-state` modes. A scratch copy that drops the mark's clearing, the
  `idle_prompt` guard, or the exact-match test on the command makes it fail.

## Step 18: Claude sessions get the `decide-with-me` skill by default, with `AskUserQuestion` routing hooks (#705)

**Goal.** Every Claude session in a sandbox has the `decide-with-me` skill without an
install step, fetched from `rappdw/thinkkit` when the image is built (D18). A batched
`AskUserQuestion` call, and a single question that is the operator's decision, is
blocked with a message that sends Claude to the skill. One config key (D20) turns
both off.

**Research.** Measure in the pty rig, and record the Claude Code version.
- A `"type": "prompt"` `PreToolUse` hook registered in
  `/etc/claude-code/managed-settings.json` runs, and with `continueOnBlock: true`
  its reason reaches Claude, which then starts the skill. Then its verdicts on a set
  of sample questions that the plan lists (decisions and plain clarifications). If
  the hook does not run from there, or the verdicts are poor, stop and ask (D18).
- A command hook's input for `AskUserQuestion` carries `tool_input.questions` as an
  array.
- A sandbox-level skill named `decide-with-me` and the thinkkit plugin's
  `thinkkit:decide-with-me` both load in one session, and the hook's message starts
  the sandbox-level one.
- How to learn thinkkit's latest release and fetch one file from it with no
  credential, within the update checks' existing time bounds and without spending
  GitHub's unauthenticated rate limit on every launch.
- How skill packs link into `~/.claude/skills` today, so the two cannot collide.

**Acceptance.**
- **Build:** the Claude image has the skill in its last layer, with the release tag
  and the file's content hash beside it. The fetched file is accepted only when it
  is a regular file under a size limit the plan sets, whose frontmatter says
  `name: decide-with-me`. A fetch that fails, or a file that fails those tests,
  gives a warning that names the cause; the image is built without the skill, or
  keeps the copy it had. The build never fails for it.
- **Update check:** a newer thinkkit release rebuilds that layer only when the
  file's content hash differs. `SANDY_OFFLINE=1` runs no check. The check goes
  through `_sandy_build_allowed` like every other build.
- **Install at launch:** the sandbox's Claude skills hold `decide-with-me`, copied
  from the image inside the container. A copy that sandy installed is replaced when
  the image's differs. A skill of that name that sandy did not install is left
  alone, with a warning. Nothing is written through a link. Nothing is fetched at
  launch, so a `--start`, headless or offline launch behaves as it does today.
- **Hooks only with the skill:** the two hooks are in the managed settings when the
  image has the skill and the key is on, and absent otherwise.
- **The batch rule:** the command hook exits `2` for a call with two or more
  questions, with a message that names `decide-with-me`. It exits `0` for one
  question, and for a payload it cannot parse: it never blocks on its own error,
  and it prints nothing on stdout.
- **The judged hook** is registered with `continueOnBlock: true` and the criteria
  D18 states. Its behaviour is shown by the research runs, not by a host test.
- **Off switch:** with the key off there is no skill install, no hook and no update
  check. The key has its metadata row, a row in `docs/guide/configuration.md`, and
  the regenerated tables.
- **Claude only:** a session with no Claude agent gets none of this.
- **Documents:** SPECIFICATION.md covers the layer, the check, the install and the
  hooks, with the appendices that list generated files and the managed settings.
  `docs/guide/` has a short section, and the daemon guide says that a changed skill
  makes images stale for `--update-sessions`.
- **Tests:** host sections for the command hook on recorded payloads; for the
  hooks' registration with and without the skill and the key; for the install rules
  (sandy's own copy, a user's copy, a link at the path); for the build's
  fetch-failure and validation-failure paths against a stubbed fetch; and for the
  update check's "same content, no rebuild". A scratch copy that drops any one of
  those guards makes its check fail.

**Note from step 17 (operator, 2026-12-18).** Step 17 writes the marker's allow rule
only when the activity hooks are on, so with `SANDY_CLAUDE_ACTIVITY=0` and
permission prompts on, the marker prompts. The planner decides whether this step's
skill changes that (for example, the rule following the skill instead).

## Step 19: Claude sessions start in the fullscreen renderer unless the operator chose otherwise (#720)

**Goal.** A Claude session in a sandbox starts in Claude Code's fullscreen renderer,
so mouse selection is Claude's own and not tmux copy mode, unless the operator's
host `~/.claude/settings.json` sets `tui` (D21). Today Claude Code can drop a
sandbox to the classic renderer on its own, after a failed start, and `/tui` cannot
switch it back inside a sandy session.

**Research.** Measure in the pty rig, and record the Claude Code version.
- With `"tui": "fullscreen"` in the user `settings.json` and sandy's launch flags
  (custom system prompt, tool allowlist, the managed settings), Claude comes up
  fullscreen. Check it both with a recorded **sticky auto-disable** ("turned off on
  this machine after repeated failed starts") and with a recorded **fullscreen
  boot canary** failure ("a previous fullscreen launch on this machine died before
  it was healthy") in the config dir. Find where each is recorded. If the setting
  does not override one of them, stop and ask (D21).
- Inside sandy's tmux, a mouse drag on text in fullscreen is Claude's selection,
  not tmux copy mode. Note any tmux option it depends on.
- With `"tui": "default"` in the user settings, Claude starts in the classic
  renderer (the opt-out works).

**Acceptance.**
- **Seeded:** with no `tui` key in the host settings, the seeded Claude
  `settings.json` has `"tui": "fullscreen"`, in every branch that writes it (node,
  jq, and the no-tool seeds with permission skipping on and off).
- **Operator wins:** a host `"tui": "default"`, or any other host value, comes
  through unchanged, in every branch.
- **Nothing wider:** sandy sets no `CLAUDE_CODE_NO_FLICKER` and adds no config key.
  A session with no Claude agent is unaffected.
- **Documents:** SPECIFICATION.md lists `tui` with the seeded defaults (§4, C.2),
  and `docs/guide/agents.md` says why, and how to opt out from the host settings.
- **Tests:** a host section for the seeded value and the host value in each
  branch. A scratch copy that drops the default from any one branch makes its
  check fail.

---

## Step 20: Single-flight image builds: a launch waits for another build of the same image instead of building it twice (#727)

**Goal.** Two sandy processes that find the same image stale build it once (#702
item 5). Today two `--start`s, or a `--start` racing `--update-sessions`, both
build; `--update-sessions` avoids it only among its own children (§233).

**Build.** A per-image lock under `$SANDY_HOME`, taken by any path that would
build an image (launch, `--build-only`, `--rebuild`, `--update-sessions`' children).
A `mkdir` lock like the workspace lock (`flock(1)` is not on macOS), recording the
holder's pid and start time.

**Acceptance.**
- **Once:** two concurrent builds of the same stale image run one build; the
  second prints that it is waiting and for which process, then re-reads the build
  hash and uses the image the first built.
- **Different images do not wait** on each other.
- **Stale holder:** a lock whose holder is gone (pid dead, or reused with another
  start time) is taken over, with a warning naming it.
- **Bounded:** the wait has a wall-clock bound; on timeout sandy exits non-zero
  and names the holder, and never builds alongside it.
- **Never left behind:** the lock is released on success, failure and the traps
  sandy already handles.
- **Documents:** SPECIFICATION.md §5/§17 and the private-path list.
- **Tests:** a host section with two real `sandy` processes against a `docker`
  stub that records builds; a scratch copy without the lock makes the check
  fail.

---

## Step 21: `--print-schema` `cli_flags` lists each command's sub-options (#728)

**Goal.** A consumer detects a command's sub-options from the schema, not from
prose or the version (D24).

**Acceptance.**
- **Every entry** of `cli_flags` has `sub_options`, an array of flag names, `[]`
  when the command takes none, and today's sub-options are all listed (e.g.
  `--update-sessions`: `--dry-run`, `--idle-for`, `--rebuild`, `--workspace`,
  `--yes`).
- **Kept true:** §91 extracts each command's parser and fails when a flag it
  accepts is missing from the command's array, or the array names one it does
  not accept.
- **Additive:** `schema_version` stays `4`; SPEC_INTROSPECTION.md documents the
  field and records it in the changelog list (`since 2.16.0`).
- **Tests:** a scratch copy that drops a flag from one array, or adds one to a
  parser only, makes §91 fail.

---

## Step 22: `--update-sessions --json` reports each image's build result, and exits 1 when a required build failed (#729)

**Goal.** A host-wide images-only pass with a published result (#702 item 6):
`sandy --update-sessions --dry-run --json` builds every image the daemon sessions
use and starts nothing.

**Acceptance.**
- **Per image:** `--json` prints the D26 envelope with one object per image:
  `{"image","sessions":[...],"result","reason"}`, `result` one of `built`,
  `current`, `held_back` (an optional rebuild failed and the old image is kept,
  #218), `failed`. The build work runs once per image, through step 20's lock.
- **Exit:** `0` when every image is built, current or held back; `1` when a
  required build failed (D29, also without `--json`).
- **Stdout** is the JSON document alone under `--json`; progress goes to stderr.
- **Listed:** `--json` is in `--update-sessions`' `sub_options` (D24) and in
  `--help`.
- **Recorded agent:** `--update-sessions`' restarts start each session with its
  recorded agent selection (D28; #702 item 3), and a check shows a session
  started with `--agent X` against a config naming Y comes back as X.
- **Documents:** SPECIFICATION.md maintenance flags, SPEC_INTROSPECTION.md (the
  document), `docs/guide/daemon.md`.
- **Tests:** the result for each value of `result`, the exit codes, and the
  once-per-image count, against the `docker` stub.

---

## Step 23: `sandy --restart --workspace P`: restart one daemon session with its recorded agent (#730)

**Goal.** One command that stops and starts a daemon session correctly (#702
item 7), with the contract in D28.

**Acceptance.**
- **Order:** builds first (step 20's path), then checks the stored approvals
  (`--approvals`, #296) and the workspace (#636). An unresolved gate or a refused
  workspace leaves the session running and exits `6`. Only then `--stop`, then
  `--start` with the recorded agent selection and conversation resume.
- **No busy check** (D27): `--restart` restarts whatever the session is doing.
  `docs/guide/daemon.md` says that a stop loses everything outside the bind
  mounts and that a caller must check with the agent first.
- **Exit codes and the final stderr line** exactly as D28, each one checked.
- **`--json`** prints the D26 envelope with one object, `result` one of
  `restarted`, `no_session`, `refused`, `failed`.
- **Listed:** `--restart` in `cli_flags` with `sub_options` `--json`,
  `--workspace` (D24), `--help`, SPECIFICATION.md, `docs/guide/daemon.md`.
- **Tests:** each exit code against the `docker` stub (`_fx_a6`); a scratch copy
  that drops the recorded agent, or stops before checking the approvals, makes
  its check fail.

---

## Step 24: `--stop-all` records the sessions it stopped (#731)

**Goal.** After `sandy --stop-all --yes` the host knows what to bring back (#702
item 1).

**Acceptance.**
- **Record:** `$SANDY_HOME/stopped-sessions` lists each session `--stop-all`
  stopped: its workspace and its recorded agent selection. Written with
  `mktemp` + `mv`, overwritten on each run, a private path (not a contract). A
  session whose stop failed is not in it. `--dry-run` writes nothing.
- **`--json`:** the D26 envelope, one object per session, `result` `stopped` or
  `failed`; exit `0` when every session stopped, `1` otherwise.
- **No idle detection** (D27).
- **Listed:** `--json` in `--stop-all`'s `sub_options`, `--help`, SPECIFICATION.md,
  `docs/guide/daemon.md`.
- **Tests:** recording, the overwrite, a failed stop left out, `--dry-run`.

---

## Step 25: `sandy --restore-sessions`: start the recorded sessions again and take over unsupervised containers (#732)

**Goal.** One command, runnable over SSH without a prompt, that brings a host's
daemon sessions back after a planned or unplanned reboot (#702 items 2 and 3,
D25).

**Acceptance.**
- **Build first:** step 22's once-per-image pass. A session whose required image
  failed is `skipped` with the reason; an optional rebuild that failed starts on
  the old image and says so. A failed build never stops the whole restore.
- **From the record:** each session in `stopped-sessions` that is not running is
  started, one at a time, with its recorded agent, after its approvals are
  checked and never answered (an unresolved gate: `skipped`, "approval pending:
  dockerfile"). A session leaves the record once started. A missing or now
  refused workspace is `skipped` and named. A recorded session already running
  under a live supervisor is `already_running`.
- **Take-over:** every daemon container with no live supervisor (the
  `_sandy_unsupervised_daemon_protect` test) goes through step 23's restart path,
  listed or not, with no busy check (D27): `taken_over`.
- **Conventions:** it prints the plan; `--dry-run` stops there; a TTY asks; off a
  TTY it needs `--yes`. It never sets `SANDY_AUTO_APPROVE_PRIVILEGED`.
- **`--json`:** the D26 envelope, `result` one of `restored`, `taken_over`,
  `already_running`, `skipped`, `failed`; exit `0` when every session ended
  running, `1` otherwise.
- **Listed:** `--restore-sessions` in `cli_flags` with `sub_options` `--dry-run`,
  `--json`, `--yes` (D24), `--help`, SPECIFICATION.md, `docs/guide/daemon.md`
  (including the reboot recipe), `docs/TESTING_PLAN.md` (a manual reboot check on
  a Docker host, which also settles whether `/tmp` is cleared at boot and what
  that does to the credential mounts, #702).
- **Tests:** restore order and exit codes, a missing workspace, a pending
  approval, and the take-over of a container with a dead `sandy.daemon_pid`,
  against the `docker` stub.

---

## Step 26: `selected.json` is a published contract, and records removed sandboxes (#740)

**Goal.** A feature can tell that one of its sandboxes was removed for good, not just
unselected at its last launch, so a feature that keeps per-slug state can retire it
before a recreated workspace reuses the slug. Added by the operator on 2026-12-23
after design work with the maintainers of a feature that keeps per-slug state. Which release it ships in is the operator's
call; D23 is unchanged.

**Acceptance.**
- **Contract:** `$SANDY_HOME/features/<f>/selected.json` is documented as a
  contract (SPECIFICATION.md's JSON-schema appendix and SPEC_INTROSPECTION.md):
  `schema` (stays `1`), `note`, `selected` (`slug`, `at`), `not_selected`
  (`slug`, `why`, `at`), and the rule that readers MUST ignore unknown members.
  Readers are not required to read `schema`.
- **`removed`:** `[{"slug", "at"}]`, `at` the UTC time the removal STARTED, in the
  same format as `at` on `selected` entries; no workspace path. Written by
  `--remove-sandbox` (every selector, `--orphans` included) for each feature whose
  selection record or instance tree names the slug, BEFORE the instance tree is
  deleted, with the file replaced atomically. Kept when a later launch selects the
  slug again; the contract says a slug in both `removed` and `selected` is normal.
  Entries older than 30 days are dropped at the next write. `--reset-sandbox` and
  `--dry-run` write nothing.
- **Plan warning:** the removal plan's per-feature note says how many files a
  non-empty instance tree holds ("N files will be destroyed").
- **Generic:** nothing names a consumer (CLAUDE.md consumer boundary); provenance
  ("requested in #740") is fine.
- **Listed:** SPECIFICATION.md (`--remove-sandbox` row and the appendix),
  SPEC_INTROSPECTION.md (contract and a versioning bullet: additive),
  docs/design/FEATURE-MANIFEST.md (D6, D8), docs/guide/features.md.
- **Tests:** each criterion, including a crash between the entry and the deletion
  leaving the entry, the keep-on-reselection rule, the 30-day expiry, and the file
  count; mutation-test the write-before-delete order and the keep-on-reselection
  rule.

## Step 27: `sandy --print-briefs`: agent-written status briefs through a sandy-owned contract (#744)

**Goal.** A host-side reader can show what each agent says it is doing and what it
needs from the operator, through a contract sandy owns, without reading sandbox files
itself. `--print-state` still carries no agent-written text. The issue body and its
2026-12-23 comments are the spec; D30 records the operator's answers.

**Acceptance.**
- **Writer location:** every launch gives every agent (each single agent and every
  combo) a writable per-sandbox brief directory, host side under `$SANDBOX_DIR`,
  named in the environment as `SANDY_BRIEF_DIR` and in `/etc/sandy-session.json` as
  `brief_dir` (the in-container path; absent on a sandy without the feature, never
  `null` for "not applicable"). The in-container path is a host-side path contract
  entry. Agents share a uid, so one can overwrite another's file; the contract says so.
- **Format:** `<agent>.json` = `{"v":1,"needs_you","goal","needs_you_text","done","now","next","updated_at"}`,
  published in SPECIFICATION's JSON-schema appendix. `needs_you` is `nothing`,
  `blocking` or `when_convenient`; any other value reads as `null`. Readers MUST ignore
  unknown members.
- **`sandy --print-briefs [--workspace P] --json`:** `{"schema_version":4,"briefs":[...]}`,
  one element per brief file found (`sandbox`, `agent`, `session`, `updated_at` from the
  file or `null`, `mtime` in UTC, `needs_you`, `fields`, `truncated`). Every field is
  valid UTF-8 (invalid bytes replaced), has no C0/C1/ESC/DEL, and is cut on a character
  boundary at about 300 bytes per field and 1,000 per brief, with `truncated: true`. A file
  that is not a JSON object gives an element with `needs_you: null`, null fields and a
  `reason`, never a silent skip. Exit `0`, including with no briefs; `1` only when sandy
  cannot list sandboxes. No Docker call. A `cli_flags` entry with `sub_options`
  `["--workspace","--json"]` and a `--help` entry.
- **The read is a security boundary:** refuse a link at the brief directory or above
  it inside `$SANDBOX_DIR`; read only the fixed names `<agent>.json` for known agents;
  open and refuse a link in ONE step (`O_NOFOLLOW` or equivalent, never check-then-read);
  regular files only; read at most about 8 KiB; never run or interpret the content beyond
  a strict JSON parse.
- **Generic:** nothing names a consumer; provenance ("requested in #744") is fine.
- **Listed:** SPECIFICATION.md (flag, marker field, appendix, host-side path contract),
  SPEC_INTROSPECTION.md (the command, the marker field, versioning: additive),
  docs/guide (the command and the brief directory), `--print-schema`.
- **Tests:** each criterion, including a link at `<agent>.json` and at the directory, a
  link swapped in between check and read, a FIFO, an 8 MB file, invalid UTF-8, ESC/C1
  bytes, a field at 301 bytes and a missing `updated_at`; mutation-test the no-follow open
  and the caps.

## Step 28: `sandy-brief`: an in-container helper that stamps and writes the agent's status brief (#745)

**Goal.** Refreshing a brief is one tool call, and the format checks live in one place.

**Acceptance.**
- **Shipped:** `sandy-brief` in every image, beside `sandy-await-input`.
- **Input:** the brief as JSON on stdin in step 27's format; `updated_at` is optional and
  ignored if given.
- **Stamp:** sets `updated_at` itself, in UTC, or `null` if the clock call fails.
- **Checks:** `needs_you` in the enum; each field a string or `null`, one line, no control
  or ESC bytes. Text over a cap is cut with a warning on stderr. Anything else exits
  non-zero naming the field, and writes nothing.
- **Target:** `<brief_dir>/<agent>.json`, `brief_dir` from the marker, falling back to
  `SANDY_BRIEF_DIR`; the agent from the pane's `SANDY_AGENT`, so each agent in a combo
  writes its own file. No brief directory: says so, exits non-zero.
- **Write:** a temp file in the same directory, then `mv`; a reader never sees a partial
  file. Exit `0` when written.
- **Trust:** step 27's host-side read is unchanged and trusts nothing the helper did.
- **Listed:** SPECIFICATION.md and docs/guide.
- **Tests:** a valid input writes one file with `updated_at` stamped; each bad field type
  is refused and nothing written; an over-cap field is cut and warned; control and ESC
  bytes refused; a missing brief directory refused; the write is atomic; in a combo the
  agent name comes from `SANDY_AGENT`.

## Step 29: Unprompted status briefs: the brief skill by default, kept current in bypassPermissions sessions (#746)

**Goal.** A Claude session's brief is current when the agent stops working, without
anyone asking for it.

**Acceptance.**
- **Skill by default:** sandy installs thinkkit's `sitrep` skill in Claude sessions with
  the `decide-with-me` mechanism (#705, D18): latest rappdw/thinkkit release looked up on
  the host, `skills/sitrep/SKILL.md` fetched only for a new tag, checked (a regular file,
  at most 65536 bytes, frontmatter `name: sitrep`), baked into the Claude image (rebuilt
  only on a content change), and copied by `user-setup.sh` into `~/.claude/skills/sitrep`,
  leaving a user's own copy alone with a warning. Nothing is fetched in the container;
  `SANDY_OFFLINE=1` skips the lookup. The fetch, check and bake code is shared with
  `decide-with-me`, not copied.
- **Standing instruction:** in `bypassPermissions` sessions only, sandy adds an
  instruction to keep the session's brief current at the end of every turn that did work,
  written through `sandy-brief` in step 27's format. Its wording names sandy's contract
  (`brief_dir`, the format, `sandy-brief`), not one skill's internals. Where it lives is
  the planner's call, chosen by measuring what survives `/clear` and resume. The skill's
  definition of "a turn that did work" wins.
- **Off switch:** a config key (proposed: `SANDY_CLAUDE_BRIEF`, bool, default `1`,
  passive-safe, Claude-only, the pattern of `SANDY_CLAUDE_DECIDE`, D20). `0` turns off the
  lookup, the install (sandy's own copy is removed) and the instruction. A
  `_sandy_key_metadata` row, a configuration.md row and a regen. The planner puts the
  key's name and tier to the operator before implementing.
- **Cost:** the extra tool call per working turn is measured on a real session and stated
  in the guide.
- **Listed:** SPECIFICATION.md, docs/guide, configuration.md.
- **Tests:** key `1`: skill installed and instruction present under bypass; prompts on:
  no instruction; key `0`: none of the three; `SANDY_OFFLINE=1`: no lookup; a user's own
  `sitrep`: left alone with a warning; the image rebuilds only on a content change.

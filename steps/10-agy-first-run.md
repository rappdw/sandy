# Step 10: Antigravity: first-run screens seeded, workspace config protected (#611)

Part of #611 and #610. Nothing here closes an issue (PLAN.md, "Which step closes
which issue": steps 06 to 11 say `Part of`). Suggested commit subject:

    step 10: Antigravity: first-run screens seeded, workspace config protected (#611)

The body ends `Part of #611.` and `Part of #610.` and carries no closing keyword.

Planned on branch `step-10-agy-first-run` at `e551e79` (`SANDY_VERSION`
`2.13.0-dev`). Line numbers below are from that commit; search by the quoted text.
**Revision 2** (2026-12-09): rewritten after Phase 0 Part A
(`steps/10-agy-first-run-measurements.md`, agy 1.5.27) and the operator's two rounds
of answers (kept verbatim at the end; round 2 wins where they conflict).

**This step restores an invariant; it changes none.** Step 09 removed step 06's
refusal and, by operator decision, relaxed "a daemon session must never come up
inert" for antigravity on `build` until this step (steps/09 §10). This plan puts it
back. It changes no row of the PLAN.md Decisions table, no compatibility rule and no
record under `decisions/`. `SANDY_VERSION` is not touched (D5). `schema_version`
stays `4`: the only introspection change is longer `protected_paths` lists
(additive values, as `.mirror` was in 2.9.0). `SANDY_SANDBOX_MIN_COMPAT` stays
`2.0.0`. No config key or flag is added. **`build` must still not be promoted to
`main` until this step lands.**

## Phase 0 status (STOP 1 is closed)

- **Part A (M1 to M10) is done.** Its results are in the measurements file and
  `steps/10-agy-screens/`, and are folded into this plan: the seed table (section
  4, "Seed table"), the screen table ("agy screens"), the M8 protected-path list,
  and the times (`_SANDY_AGY_READY_S` stays `90`). None of the three "send back to
  planning" conditions was hit (measurements, "Read this first").
- **Part B: M11 is pending** (the operator's own Google sign-in). M12 is skipped by
  operator decision and carried as unverified (M10's screen stands in).
- **Implementation does not wait for M11.** Everything M11 can change is data in two
  tables, one SPEC sentence and the fixture captures; section 10 ("What M11 can
  change") lists each, with the rule for applying it. One item is a merge gate,
  not an implementation gate: see Q6.

## Questions for the operator

Resolved (recorded so the plan stands alone): Q1 (non-terminal login session refused,
with `.fatal`; E2 approved), Q2 (superseded by round-2 answer 4: the Claude model, the
exact path list below), Q3 (E1 only if still needed; E2 approved; E3 approved if a
seed targets `settings.json`), Q4 (information: the readiness guard is container-side,
in the existing startup window), and round 2's four findings (A: a managed, forced
`onboardingComplete`; B: the ToS screen is seeded past, disclosed in the docs; C: the
lowest matching line decides; D: the protected-path list).

**Q5 (answered, round 3: F-lite).** How "stays writable and reported" covers
`skills/`, `agents/`, `rules/` and the other manifests in the four agy dirs. Revision 2
offered W (detect the four dirs whole, with test edit E1) and F (named subdirs plus a
new file-level detection list). The operator chose neither as written: **F-lite**.
`_sandy_overlay_detect_dirs` gains named subdirectories only,
`{.agents,.agent,_agents,_agent}/{skills,agents,rules}`: the existing
`.agents/skills` plus 11 new entries, each detection-only, never mounted and never
overlaid, handled exactly as `.agents/skills` is today. There is **no** file-level
detection: loose manifests (`skills.json`, `rules.json`, `agents.json`, ...) and any
other folder agy adds later go unreported, as loose files under `.claude/` do today.
**E1 is withdrawn and must not be applied**; §245 keeps its loop list, and the new
entries are proved by §281 (section 4 "Detection dirs", section 6).

**Q6 (answered, round 3).** Implement and verify now; **hold the merge** of this
step's PR until the operator's M11 results are recorded in the measurements file and
any data change they call for (section 10) is committed on the branch, followed by a
re-run of §281 and the gate.

**Two consequences the operator should know** (no decision asked; both follow from
round-2 answer 4 and the existing mechanisms):

1. **A link at `.agents`, `.agent`, `_agents` or `_agent` now needs the one-time
   symlink approval, in every session.** These dirs are now ancestors of protected
   paths, and a link at or above a protected path is judged by the dangerous-symlink
   gate (CLAUDE.md, "A mount inside the workspace has every ancestor pinned").
   Headless and non-TTY launches of such a workspace fail closed until it is
   approved once on a terminal; `SANDY_AUTO_APPROVE_PRIVILEGED` does not cover it.
   A repository that links `.agents -> .claude` (a pattern some use to share
   skills) meets this on its first 2.13.0 launch. A link at `.agents/skills` is not
   affected.
2. **The 13 new protected files are on the macOS lock list** (section 4, "macOS
   lock"). While a session runs, a host-side write to, say, `.agents/mcp_config.json`
   fails, as one to `.mcp.json` already does.

## Existing tests this step edits (approval list)

| Edit | Status | Test | Change | Why it does not loosen |
|---|---|---|---|---|
| E1 | **Withdrawn (round 3, Q5 = F-lite): must not be applied** | §245 (none) | None. §245's loop list stays `.gemini/agents .gemini/skills .gemini/policies .agents/skills`, and its title, comments and assertions are unchanged. | Nothing changes. The 11 new detection entries are proved by §281(4), (4b), (4c), (6) and (15). |
| E2 | Approved (round 1, answer 2) | §279(14), (14b), (14c), (16b) | Move from stdin `/dev/null` onto the pty driver (`_s279_pty`; `_s279_go` gains a pty variant, `_s279_go_pty`, the same seed launch then `_s279_pty`). (16b)'s `_a6_launch v16b` becomes the pty variant. Every assertion is kept. | Every assertion is kept, on an attended launch. The non-terminal form is now a refusal, proved by §281(10). |
| E3 | Approved (round 1, answer 4); **condition met, no edit** | §279(14) `[ "$4" = trustedWorkspaces ]` | None. The one `settings.json` seed key is `trustedWorkspaces`, which the fixture (`gem` = `{"trustedWorkspaces":["/w"],"modelProvider":"gemini"}`) already holds, so the key list is unchanged. The seed appends the workspace to that array; (14) checks keys, not the array. | Nothing changes. |

No other existing check changes. Kept green, not edited, and run by the verifier:
all of §245, (1) to (32) (E1 withdrawn; (32)'s `want` list now also yields the six
new `.agents/*` and `.agent/*` detection entries and `.agents/plugins`,
`.agent/plugins`, all of which the new notice names), §250, §252, §256, §235, §278 (every
non-refused antigravity launch there is `-p`, so nothing is seeded), §279 apart from
E2 (its other non-headless launches are refused before any seed, or are `s7a`, which
asserts nothing about the home), §280 ((15d), (15e) and (15g) reach `docker run`;
(15e) now also writes the seeds), and the §33/§38 `--print-protected-paths` checks.

## 1. Outcome

- **Seeds.** Before `docker run`, every non-headless launch that runs antigravity
  writes, into the sandbox's agy home (`antigravity/gemini`):
  - `antigravity-cli/cache/onboarding.json`: `onboardingComplete` forced to `true`
    (a managed key: set whatever it holds; other keys kept). This passes agy's
    colour and "Terms of Service & Data Use" screens.
  - `antigravity-cli/settings.json`: the container workspace path added to
    `trustedWorkspaces` when it is not there. This passes the trust dialog.

  Each write is staged (`_sandy_stage_begin` / `_sandy_stage_commit`, renamed into
  place by `user-setup.sh`) and never goes through a planted link. A seed that
  cannot be written refuses an unattended launch (`.fatal`, the `--start` client
  exits `6`) and warns on a terminal. Headless `-p` writes nothing (M7: no screen).
- **Readiness guard.** In a daemon container (`--start`, `--provision`, combos under
  them, a reboot-restarted daemon), the startup window waits until each antigravity
  pane shows agy's prompt, reading the pane with a bounded `tmux capture-pane` and
  classifying it by the lowest line that matches a row of the screen table.
  - Prompt reached: `passed`; `--start` reports ready.
  - A sign-in, Settings Error, first-run or unknown screen, or agy gone: teardown,
    `failed`, `--start` exits `6` naming the screen and the fix.
  - Reads that only time out: `pending` (unknown; never ready, never torn down; the
    client ends with `8`).
- **Login carrier.** A non-terminal `SANDY_LOGIN_AGENT=antigravity` launch refuses
  (exit 1, `.fatal` when a daemon log is set).
- **Protected paths** (every session, existence-gated, as the `.claude/` entries):
  - files: `hooks.json`, `mcp_config.json` and `plugins.json` in each of `.agents/`,
    `.agent/`, `_agents/`, `_agent/`, and `.gemini/config.json` (13 files), `:ro`
    when they exist, hashed, and on the macOS lock list;
  - dirs: `plugins/` in each of the four (plain `:ro`, no overlay);
  - ancestors pinned, links judged, `--print-protected-paths` and `protected_paths`
    extended, created ones reported, all by the existing mechanisms;
  - a one-line launch warning when any `<dir>/plugins.json` or `.gemini/config.json`
    exists: agy may run code from the in-repo folders they name, which sandy does
    not protect.
- **Detection (Q5 = F-lite).** `skills/`, `agents/` and `rules/` in each of
  `.agents/`, `.agent/`, `_agents/`, `_agent/` are detection-only dirs (writable,
  never mounted or overlaid, reported when created or changed): the existing
  `.agents/skills` plus 11 new entries. The four dirs themselves, loose manifest
  files in them and any other folder are not on any list.
- **Docs.** The SPEC "First-run caveat" is removed. The SPEC says plainly that sandy
  passes agy's Terms of Service & Data Use screen, whose default is a pre-ticked
  opt-in to Google collecting interaction data, and where the opt-out is (round-2
  answer 1). SPEC, `SPEC_INTROSPECTION.md`, `docs/guide/security.md` and
  `docs/guide/daemon.md` move with the code; `templates/user-setup.sh.tmpl` is
  regenerated. Every agent image rebuilds once (`user-setup.sh` changes).

## 2. Findings

### 2.1 Read in the code at `e551e79`

- **Entry window (container).** `# BEGIN entry window` … `# END entry window`
  (~17219–17378) writes `$HOME/.sandy-entry-window`: `pending` before the first
  `new-session`, then `passed`, or `failed<TAB>label<TAB>rc<TAB>msg` after teardown.
  It runs in the daemon hold (`_sandy_hold_session`: `_sandy_entry_window ||
  _sandy_ew_fail_exit`, then `exec tail -f /dev/null`), in the background beside a
  foreground `tmux attach`, and blocking at ~17403 for named Claude sessions,
  before any pane exists.
- **Host readiness.** `_sandy_ew_classify` (~18079): `passed|none` → ready,
  `failed` → fatal (exit 6), else wait. `_sandy_ew_supervise` polls 120 s after
  `docker run -d` and writes `.fatal` on `failed`. The client (~18438) has a 600 s
  budget, and three unknown probes in a row end it with exit 8, container left
  running. The D6 "already running" loop uses the same classifier. So a verdict held
  at `pending` until agy's prompt shows is never reported ready by any path.
- **`_sandy_ew_report`** (~18101) always prefixes "A feature entry exited during its
  startup window:". §235 tests that text for entries.
- **Pane identity.** Every pane carries `@sandy_pane_agent` (single-agent panes as
  `$SANDY_AGENT`, combo panes as their agent). `tmux list-panes -s -t sandy -F
  '#{pane_id}<TAB>#{@sandy_pane_agent}'` finds the antigravity panes.
- **Exit pause.** `_sandy_wrap_cmd_exit_pause` appends `; read -p ''`, or under
  verbose/`report` prints `[sandy] Antigravity CLI exited (code: N)`.
- **No `_sandy_has_antigravity`** in the user-setup heredoc; `_sandy_has_gemini` and
  the others are at ~15227.
- **Credential and settings flow** (~26525–26765). `load_antigravity_credentials`
  runs at ~26800 inside `if _sandy_agent_has antigravity; then … fi`, after the
  sandbox, the launch id and `SANDY_WORKSPACE` (~22248) exist. It ends with
  `_sandy_agy_settings_sync gemini|none`, today the one writer of
  `antigravity-cli/settings.json`.
- **Two writers of one file in one launch lose the first write.**
  `_sandy_stage_begin` (~1081) does `rm -f` on the staged name and copies the target.
  A second begin/commit cycle on `settings.json` would discard step 08's staged
  `modelProvider` edit. Section 4 makes the seed join an existing staged copy.
- **The staging lists** cover only `antigravity/gemini/antigravity-cli/*`: the host
  sweep (~23347), `_sandy_launch_apply_staged` (~1127) and the container rename loop
  (~15257). `antigravity-cli/cache/` must be added to all three.
- **The host sweep `rm -rf "$SANDBOX_DIR"/antigravity/gemini/antigravity-cli/*.sandy-launch.*`
  globs through a planted link** (an agent-made link at `antigravity-cli`), and
  `_sandy_launch_apply_staged` has the same shape. Fixed here for both antigravity
  entries.
- **Protected paths.** `_sandy_protected_files` (~1381) and `_sandy_protected_dirs`
  (~2501) feed `--print-protected-paths` (~6036), `--print-schema`
  `protected_paths` (~6972), the `:ro` mount loops (~27830, ~27960), the stub
  checks, the symlink gate (`_sandy_is_protected_rel`, and through
  `_sandy_symlink_byname_rels` every link at or above a listed path), the hash
  snapshot and the session-end sweep (~5420). Nested entries are already handled
  (`.claude/settings.json`, `.claude/hooks`). `_sandy_uchg_files` (~4223) is the
  macOS lock list. `_sandy_overlay_detect_dirs` (~2541) is the detection-only list,
  and `_sandy_overlay_detect_agent` (~2558) must name no agent for an entry that is
  never overlaid.
- **§245(32)** requires every detection entry and every protected dir matching
  `^\.(claude|gemini|agents?)/|^\.mirror` to be a whole token of the session-end
  notice's "read by the agent CLI on your host" list (~5563). Its pattern selects
  the six new `.agents/*` and `.agent/*` detection entries and `.agents/plugins`,
  `.agent/plugins`; it does not select the `_agents/*` and `_agent/*` names. The
  round-3 answer requires every new entry in the notice all the same, so the notice
  names all of them (section 4) and §281(6) checks every entry without the pattern.
- **Inherited behaviour that now reaches the new names:**
  - the stub-debris loop (~27900) `rmdir`s an empty, untracked protected dir at
    launch, then its parent if that became empty: an empty untracked
    `.agents/plugins/` in an otherwise empty `.agents/` removes both;
  - the stale-stub warning (~27822) names a 0-byte untracked protected file as
    "likely created by an earlier sandy build": an empty `.agents/mcp_config.json`
    gets that wording.
- **Ancestors.** `_sandy_pin_mount_ancestors` (~29858) derives pins from the argv:
  an existing `.agents/hooks.json` gets `.agents` pinned, `.gemini/config.json` gets
  `.gemini` pinned (as `.gemini/settings.json` does, §250(a)).
- **Snapshot records from an older sandy.** The session-end sweep iterates the
  *current* lists against the launch snapshot. A session started by 2.12.x and
  ended by this build (a daemon stopped after an upgrade) would see every new entry
  as "not there at launch" and report an existing `.agents/rules/` as new, with
  `rm -rf .agents/rules/`. sandy already marks snapshot generations with `-recorded`
  lines (`#envfiles-recorded`, `#gitdirs-recorded`); section 4 adds one for this
  step's entries.
- **`SANDY_WORKSPACE`** is the container `-w` (~27812), so the pane's `$PWD` is it,
  as M2 requires for the `trustedWorkspaces` match (unverified in real tmux; a
  mismatch shows the trust dialog, which the guard catches).
- **No-tool JSON.** `_sandy_json_set_top` (~1166) inserts or replaces a top-level
  `true`/`false` or simple string, and fails (rc 2) on anything else. It cannot add
  to an array, so a no-tool `trustedWorkspaces` edit needs a new helper.
- **Next free section:** §281 (§280 is step 09's).

### 2.2 Google's documentation (fetched 2026-12-09)

As in revision 1: agy reads `AGENTS.md`, `GEMINI.md` and `.agents/` (also `.agent/`,
`_agents/`, `_agent/`) in the workspace and its parents up to the repository root;
`hooks.json`, `mcp_config.json`, `plugins/` and manifests live there; a repo-root
`.gemini/config.json` `personal_customization_dir` redirects. User settings live in
`~/.gemini/antigravity-cli/settings.json` (only non-default values saved; mode 0600;
keys it does not know kept). M6 contradicts one claim: broken JSON there shows no
Settings Error screen (agy falls back to defaults).

### 2.3 Phase 0 Part A (agy 1.5.27, Linux x86_64; the measurements file has the detail)

- **Screens after sign-in (M1):** `colour`, `tos`, `trust`, then the prompt. No
  bypass confirmation (M1b, M3), no migration checklist, nothing after the prompt
  in 115 s. Sign-in is skipped in API-key mode.
- **Seeds (M2):** colour and ToS are skipped iff `onboardingComplete` or
  `consumerOnboardingComplete` is `true` in `antigravity-cli/cache/onboarding.json`;
  trust is skipped iff `trustedWorkspaces` holds exactly the pane's `$PWD` (no
  parent, no trailing slash). The minimal seed (those two files) reached the prompt
  in 0.21 s. `jetski_state.pbtxt` plays no part.
- **Finding A (M7):** `agy -p` in a fresh home, and a TUI killed before its screens
  are answered, write `onboarding.json` with all three keys `false`; an "only when
  absent" seed then leaves the screens in place. Hence the managed key.
- **M2b:** the seeds do not hide sign-in; agy keeps a user's `colorScheme`.
- **M4:** the trust dialog depends on the start directory only. Hooks and MCP start
  at the first message, not at TUI start. **Headless agy runs workspace hooks and
  MCP servers with no trust check**, and they inherit agy's environment, keys
  included.
- **M5:** prompt ERE `^\? for shortcuts( |$)`; 0.2 s to prompt seeded, 0.2 s on
  `--continue`; no query variant (Q-on, Q-off, Q-tmux) or size changed anything.
- **M6:** an invalid value shows "Settings Error"; broken JSON does not (it
  surfaces as `signin` or `trust`).
- **M8:** a host agy runs hook and MCP commands from `hooks.json`, `mcp_config.json`,
  `plugins/` and `plugins.json` in all four dirs (also when started in a
  subdirectory), and from the `.agents/` of the in-repo folder `.gemini/config.json`
  names. Paths outside the repository were not loaded. It does not read
  `.gemini/settings.json` `hooks`/`mcpServers`, a workspace `D/mcp.json`, `.env` or
  `.gemini/.env`. **So the `.env` watch needs no antigravity arm** (revision 1's
  conditional check (12) is dropped).
- **M9 (ADC, dummy file):** a brief "Signing in..." then a parked "No authentication
  methods available." A valid ADC run was not possible: whether ADC mode shows its
  own onboarding screen is unknown (the guard fails closed on it).
- **M10:** an unusable token looks exactly like no sign-in (stand-in for M12).

### 2.4 Checked by this planner (revision 2)

- **The screen table against every capture, by the lowest-line rule.** A scratch
  classifier (each row's last matching line number by `grep -n -E`, highest wins)
  over `steps/10-agy-screens/*.txt` gave: `blank` and `signing-in` → wait; `colour`,
  `tos`, `trust`, `settings-error` → their own row; `signin`, `signin-bad-token`,
  `signin-adc-failed` → `signin`; all four `ready*` captures, including
  `ready-after-first-run` (trust text above the prompt, line 5 vs line 24) → ready.
  The `signin` ERE does not match `signing-in.txt` (its lines are "You are currently
  not signed in." and "⣷  Signing in...").
- **Where the ToS opt-out lives.** The ToS screen (`tos.txt`) says: "I understand I
  can choose to opt out later whenever I want via my settings." The agy 1.5.27
  binary (`strings`) carries a `telemetryEnabled` field on server-side user-settings
  messages (`…jetski_service_go_proto.(*UserSettings).GetTelemetryEnabled`,
  `…(*UserAccountSettings).GetTelemetryEnabled`) and no local settings key for it;
  the documented `settings.json` keys include none. So the choice is most likely an
  account-side setting. **Not verified**; M11 may show it. The SPEC sentence is
  written so M11 can replace it (section 10).
- **Not checked here:** real tmux rendering of agy (step 12's harness), a real
  `docker run`, macOS. The host code is bash 5 with node/jq/awk and BSD-safe
  builtins; the tests use python and a `timeout` shim.

## 3. Files

| File | Change |
|---|---|
| `sandy` (host) | (a) `_sandy_protected_files`: 13 files appended (section 4). `_sandy_protected_dirs`: 4 dirs appended. `_sandy_uchg_files`: the 13 files appended. (b) `_sandy_overlay_detect_dirs` (11 entries appended) and `_sandy_overlay_detect_agent` (the 11 named in its no-agent arm) (Q5 = F-lite, section 4 "Detection dirs"), and their comments (the "Antigravity (3.0) will also need …" sentence is replaced by what 2.13.0 does). (c) The session-end notice (~5560) text (section 4): every new protected entry and every new detection entry named in full. (d) The snapshot marker `#agy-paths-recorded` at launch and its inline reader in `_sandy_session_end_protected_report` (no new function). (e) `_sandy_agy_pointer_warn`, called once after the protected-file mount loop. (f) A new block `# BEGIN agy first-run seeds` … `# END agy first-run seeds` after `load_antigravity_credentials`: `_sandy_agy_seed_rows`, `_sandy_agy_seed_one`, `_sandy_agy_first_run_seeds`, `_sandy_launch_unattended`, and the no-tool helper `_sandy_json_array_add_top` (beside `_sandy_json_set_top`, ~1166). (g) The call site in `if _sandy_agent_has antigravity; then … fi` (~26798). (h) The host sweep (~23347) and `_sandy_launch_apply_staged` (~1127): link-safe antigravity entries, plus `antigravity-cli/cache`. (i) The login carrier (~13790): the non-terminal refusal. (j) `_sandy_ew_report` (~18101): the prefix chosen by the verdict's label. (k) In the `generate_user_setup` heredoc: `_sandy_has_antigravity()` beside `_sandy_has_gemini` (~15227); the rename loop (~15257) gains `"$HOME"/.gemini/antigravity-cli/cache/*.sandy-launch."$SANDY_LAUNCH_ID"`; inside `# BEGIN entry window` … `# END entry window`, the agy readiness functions and a nested `# BEGIN agy screens` … `# END agy screens`; `_sandy_entry_window` takes an optional `entries-only` argument; the named-sessions call (~17403) passes it. |
| `templates/user-setup.sh.tmpl` | Regenerated: `test/regen-template.sh`. |
| `test/fixtures/agy-screens/*.txt` | New: byte copies of all 13 files in `steps/10-agy-screens/` (redacted Phase 0 captures). |
| `test/run-tests.sh` | New **§281** after §280, before `# BEGIN SUMMARY`. Edits E2 only. E1 is withdrawn (Q5 = F-lite): §245 is not edited. |
| `steps/10-agy-first-run-measurements.md`, `steps/10-agy-screens/` | Phase 0's output, committed with the step (M11 appended when the operator runs it). |
| `SPECIFICATION.md` | (1) Line 18 (Supported Agents `antigravity`): replace the "First-run screens are not yet seeded …" sentence with: first-run screens are seeded (§4 "Antigravity first-run seeds", which includes the Terms of Service disclosure), and a `--start` pane that does not reach agy's prompt makes `--start` exit `6` (§12). (2) §4: new subsection "Antigravity first-run seeds (2.13.0, #611)" after "Antigravity home": the two seeds, the managed-key rule and why (finding A), staging, failure behaviour, headless not seeded, and the **ToS disclosure** (section 5, "Docs text"). (3) §9: the protected-file table gains rows for the 13 files; the protected-dir table gains the 4 `plugins` dirs; a paragraph "Antigravity pointers (2.13.0)" for the launch warning; "Agent-read directories" (~1119) adds the 11 new entries after `.agents/skills` (Q5 = F-lite), says agy reads skills, subagents and rules from them and that, like `.agents/skills`, they name no agent and are never overlaid, adds them to its "Cost" list of always-fingerprinted entries and to its parenthetical list of what the notice names (with `.gemini/config.json`, the four `plugins` dirs and the three agy files), and says loose manifest files (`skills.json`, `rules.json`, `agents.json`, ...) and other folders in the four agy dirs are not reported, as loose files under `.claude/` are not; "Writable Sandbox Overlays" (~1157), the sentence "`.claude/skills/`, `.gemini/agents/`, `.gemini/skills/`, `.gemini/policies/` and `.agents/skills/` have no overlay" gains the 11; the macOS lock list (~1105) gains the 13 files; a sentence that agy loads neither `.env` nor `.gemini/.env` (M8), so the `.env` watch stays Gemini-only; the snapshot record list gains `#agy-paths-recorded`. (4) §12 "Antigravity command": the "First-run caveat" bullet (~1450) becomes a "Readiness" bullet. §12 "Feature-entry startup window": a paragraph "Antigravity readiness (2.13.0)", including the lowest-line rule. (5) The bounded-probes table: a row for the container-side pane reads. (6) B.2 Timeouts: a row `_SANDY_AGY_READY_S` (90 s). (7) Appendix C: new `C.7e Antigravity first-run seeds` (the rows); C.7d notes that a seed to an already staged file edits that staged copy; the staging-list text (~787, ~2593) names `antigravity-cli/cache`. (8) E.13b: the non-terminal login refusal. (9) E's mount list: the new `:ro` entries come from the same loops (no new E row, but the list of names). |
| `SPEC_INTROSPECTION.md` | The example `protected_paths` (~270): `dirs_always_mount` gains `.agents/plugins`, `.agent/plugins`, `_agents/plugins`, `_agent/plugins` (before `.github/workflows`, which stays last); `files` stays elided. The 2.13.0 (#611) log item gains the additive values; `schema_version` stays `4`. |
| `docs/guide/security.md` | Protected table rows for the 13 files and 4 dirs (what agy runs from them); the macOS lock sentence (~66) gains them; the "Mount policy" paragraph (~80) adds the 11 new dirs after `.agents/skills/` (spelled `{.agents,.agent,_agents,_agent}/{skills,agents,rules}/` is fine in prose; Q5 = F-lite), says Antigravity CLI on the host reads skills, subagents and rules from them, and says that loose manifest files and other folders in those four dirs are not reported; a short paragraph on the pointer warning; one line that a link at one of the four dirs needs the one-time symlink approval. |
| `docs/guide/daemon.md` | The exit-code paragraph (~96): `6` also covers an Antigravity pane that did not reach agy's prompt, with the fix. |

No config key, flag or `cli_flags` entry changes. `regen-config-docs.sh --check` and
`regen-doctor.sh --check` stay clean. `docs/guide/agents.md` and README are step 12's
(including the ToS disclosure there; section 9).

## 4. Interfaces

### Protected lists (host)

`_sandy_protected_files`, after `.gemini/.env`, in this order:

```text
.gemini/config.json
.agents/hooks.json
.agents/mcp_config.json
.agents/plugins.json
.agent/hooks.json
.agent/mcp_config.json
.agent/plugins.json
_agents/hooks.json
_agents/mcp_config.json
_agents/plugins.json
_agent/hooks.json
_agent/mcp_config.json
_agent/plugins.json
```

`_sandy_protected_dirs`, after `.mirror` (before the conditional
`.github/workflows`): `.agents/plugins`, `.agent/plugins`, `_agents/plugins`,
`_agent/plugins`.

### macOS lock (`_sandy_uchg_files`): all 13 files, after `.gemini/.env`

**Decision: lock them.** The lock exists because a `:ro` file mount does not stop a
write through another spelling of the name on a case-insensitive host
(`.AGENTS/hooks.json`), and its list holds "the files that matter most": those that
make a host tool run a command (`.claude/settings.json` hooks, `.mcp.json` servers,
`.envrc`, `.pre-commit-config.yaml`, `.git/config`) or redirect one
(`.gitmodules`, `.git/commondir`). `hooks.json` and `mcp_config.json` are agy's
exact analogues of `.claude/settings.json` hooks and `.mcp.json` (M8 measured both
running on the host). `plugins.json` and `.gemini/config.json` redirect agy to other
in-repo folders whose hooks run (M8), the role `.gitmodules` and `commondir` have for
git. The cost is the existing one, and small here: a host-side write to an existing
one fails while a session runs, and the launch notice names it. Only existing
regular files are locked, so a repository without them pays nothing. The 4
`plugins/` dirs cannot be locked (the lock is per file), as `.claude/hooks` is not;
the content hash covers what is mounted, the tree fingerprint does not apply to
`:ro` dirs, and that gap is the same as `.claude/hooks`' (noted in SPEC).

### Detection dirs (Q5 = F-lite)

`_sandy_overlay_detect_dirs`: the existing ten lines stay as they are, in order
(`.agents/skills` last), and 11 lines follow, in this order:

```text
.agents/agents
.agents/rules
.agent/skills
.agent/agents
.agent/rules
_agents/skills
_agents/agents
_agents/rules
_agent/skills
_agent/agents
_agent/rules
```

`_sandy_overlay_detect_agent`: each of the 11 is named explicitly in the no-agent
arm, as `.agents/skills` is today (so a later `.agents/*) echo <agent>` or
`_agent*/*` arm cannot capture one silently):

```bash
.claude/skills|.gemini/agents|.gemini/skills|.gemini/policies|\
.agents/skills|.agents/agents|.agents/rules|.agent/skills|.agent/agents|.agent/rules|\
_agents/skills|_agents/agents|_agents/rules|_agent/skills|_agent/agents|_agent/rules) ;;
```

(One `case` pattern list; a backslash-newline inside it is fine, or keep it on one
line.) Nothing else in the launch snapshot loop (~27968), the session-end sweep
(~5465) or the "not overlaid in any session" branch (~5542) changes: they already
treat any entry that names no agent as never overlaid, `#content`-fingerprinted
when it exists at launch and reported when created. The comments above both
functions replace "Antigravity (3.0) will also need .agents/rules, .agents/workflows
and the legacy .agent/ decided then" with what 2.13.0 does: Antigravity CLI on the
host reads skills, subagents and rules from these four dirs; the twelve named
subdirs are detection-only and never overlaid; `hooks.json`, `mcp_config.json`,
`plugins.json` and `plugins/` in them are protected `:ro`; loose manifests and other
folders there are not watched (the same as loose files under `.claude/`).

### Snapshot marker `#agy-paths-recorded`

- **Launch:** `printf '#agy-paths-recorded\n' >> "$SANDBOX_DIR/.protected-existed-at-launch"`
  on the line right after `: > "$SANDBOX_DIR/.protected-existed-at-launch"`
  (~27955), before the `#workflow-edit-allowed` line and every list loop. (That
  places it inside the launch slice §245 already extracts, from
  `: > "$SANDBOX_DIR/.session-created-stubs"` on, so §245's fixtures carry it.)
- **Session end** (`_sandy_session_end_protected_report`): one
  `_sandy_snap_scan "$_snapf" = '#agy-paths-recorded'` near the top sets a local
  flag. When the snapshot lacks the line, both loops `continue` past every entry
  this step adds, by an **inline** `case` (the 13 files, the 4 `plugins` dirs, and
  the 11 new detection entries; **not** `.agents/skills`, which older snapshots
  already record). No new function: §245, §256 and the
  other tests that slice this function by name keep working unchanged.

### Session-end notice (~5563–5572), same 2-space `printf` style

```text
... read by the agent CLI on your host at its next start: .mcp.json,
.claude/settings*.json, .claude/commands, .claude/agents, .claude/plugins,
.claude/skills, .claude/hooks, .gemini/settings.json, .gemini/.env, .gemini/config.json,
.gemini/commands, .gemini/extensions, .gemini/agents, .gemini/skills, .gemini/policies,
.agents/skills, .agents/agents, .agents/rules, .agents/plugins, .agent/skills,
.agent/agents, .agent/rules, .agent/plugins, _agents/skills, _agents/agents,
_agents/rules, _agents/plugins, _agent/skills, _agent/agents, _agent/rules,
_agent/plugins, hooks.json, mcp_config.json and plugins.json in .agents, .agent,
_agents and _agent, and .mirror. Most are kept away from your host workspace
(read-only, or a sandbox-only copy) only when they exist at launch and their agent
runs; .claude/skills, .gemini/agents, .gemini/skills, .gemini/policies and the
skills, agents and rules dirs in .agents, .agent, _agents and _agent never are.
```

Every name is a whole token after §245(32)'s split on spaces, commas, semicolons and
parentheses, and every one sits before the line holding "Most are kept away", where
§245(32)'s block ends. That covers every new entry, including the `_agents/*` and
`_agent/*` ones its pattern does not select (§281(6) checks those).

### Pointer warning (host)

```bash
# agy follows these to other folders inside the repository (M8); sandy keeps
# them read-only but does not protect what they name. Existence only.
_sandy_agy_pointer_warn() {   # $1 = workspace dir
    local _r _found=""
    for _r in .gemini/config.json .agents/plugins.json .agent/plugins.json _agents/plugins.json _agent/plugins.json; do
        [ -e "$1/$_r" ] && _found="${_found:+$_found, }$_r"
    done
    [ -n "$_found" ] || return 0
    warn "$_found: Antigravity CLI (agy) on your host loads hooks, MCP servers and plugins from the folders inside this repository that these files name. sandy keeps these files read-only in the session but does not protect the folders they name; review those folders before you run agy on your host here."
}
```

Called once per launch right after the protected-file `:ro` loop (~27834), in every
session whatever the agent. One `warn` line, no process. Not called by the approval
pre-pass or the fast paths (they exit before).

### Seed table (host)

```bash
# BEGIN agy first-run seeds
# Seeds that get agy past its first-run screens (#611, step 10), measured on
# agy 1.5.27 (steps/10-agy-first-run-measurements.md, M2, M7). One row per seed:
#   REL|KIND|KEY|VALUE
# REL is under the sandbox's antigravity/gemini (agy's ~/.gemini). KIND:
#   json-managed    top-level KEY is set to the JSON literal VALUE on every
#                   launch, whatever it holds (agy itself writes false after
#                   a headless run or an interrupted first run); other keys
#                   are kept. Only for files agy keeps for itself, never a
#                   settings file the user edits.
#   json-array-add  the JSON string VALUE (@WORKSPACE@ = the container
#                   workspace path) is added to top-level array KEY when it is
#                   not there, creating the array when KEY is absent
_sandy_agy_seed_rows() {
    local _ln
    while IFS= read -r _ln; do printf '%s\n' "$_ln"; done <<'EOF'
antigravity-cli/cache/onboarding.json|json-managed|onboardingComplete|true
antigravity-cli/settings.json|json-array-add|trustedWorkspaces|@WORKSPACE@
EOF
}
```

- Rows are host constants; VALUE never contains `|`.
- **M11 may add rows** of these two kinds (section 10). A row needing another kind,
  a nested key or a non-JSON file goes back to the planner.
- The `file` and "only when absent" `json-key` kinds of revision 1 are dropped: no
  measured seed needs them.

### `_sandy_launch_unattended` (host)

```bash
# 0 when nobody can answer a screen in this launch's panes: the --start
# supervisor, or stdin that is not a terminal. (Headless runs have no TUI pane.)
_sandy_launch_unattended() {
    [ "${SANDY_DAEMON_SUPERVISOR:-0}" = "1" ] && return 0
    [ -t 0 ] || return 0
    return 1
}
```

### `_sandy_agy_seed_one REL KIND KEY VALUE` (host)

`H=$SANDBOX_DIR/antigravity/gemini`, `T=$H/$REL`. Returns `0` (written, staged or
nothing to do) or `1` (cannot; sets `_SANDY_AGY_SEED_WHY` to one sentence naming
`antigravity/gemini/$REL` and the cause; prints nothing).

1. **Walk** from `$H` along REL's directory components (`antigravity-cli`, then
   `cache`), one at a time: a symbolic link is removed (`rm -f --`) with
   `warn "Removed a symbolic link at antigravity/gemini/<component>: sandy writes agy's first-run seeds there and never through a link planted in the agent-writable ~/.gemini."`;
   an absent one is made with `mkdir --` (never `-p`); one that exists and is not a
   directory → return 1, `is not a directory`.
2. **Target.** A link at `T` is removed the same way. `T` existing and not a regular
   file (FIFO, directory) → return 1, `is not a regular file`. It is never opened.
3. **Working copy.** When `W=$(_sandy_staged_name "$T")` already exists as a regular
   non-link file (an earlier writer staged it this launch, as
   `_sandy_agy_settings_sync` may for `settings.json`), edit **W**: new content to
   `W.sandy-tmp.$$` under `set -C`, then `mv -f` onto W. Otherwise
   `W=$(_sandy_stage_begin "$T") || return 1` (`cannot be staged`). Finish with
   `chmod 600 "$W"` (when W exists) and `_sandy_stage_commit "$T"`, which drops W
   when its content equals T's.
4. **Edit by KIND** on W. An absent or empty (whitespace only) W counts as `{}`.
   - **`json-managed`:**
     - node: parse; a JSON object → set `o[KEY] = JSON.parse(VALUE)`; write
       `JSON.stringify(o, null, 2) + "\n"`. Unparseable, or not an object →
       **replace** with `{ KEY: VALUE }` and set `_SANDY_AGY_SEED_NOTE` to
       `antigravity/gemini/$REL was not a JSON object; sandy replaced it (agy keeps only its own onboarding flags there).`
       (the caller warns it).
     - else jq: `jq -e 'type=="object"'` → `.[$k] = ($v|fromjson)`; else replace as
       above.
     - else no tool: `_sandy_json_set_top W "KEY=VALUE"` (VALUE is `true` here). rc 0
       → use its output; rc 2 (not an object, unparseable, or KEY holding a
       non-boolean) → replace as above. A VALUE `_sandy_json_set_top` cannot take
       → return 1, `needs node or jq on the host`.
   - **`json-array-add`:** the value is VALUE with `@WORKSPACE@` replaced by
     `$SANDY_WORKSPACE`.
     - node or jq: W not an object → return 1, `is not a JSON object` (this is the
       user's settings file: never replaced). KEY absent → `[value]`. KEY an array
       lacking the string → append. Holding it → nothing. KEY not an array →
       return 1, `has trustedWorkspaces that is not a list`.
     - no tool: `_sandy_json_array_add_top W KEY value`: rc 0 → use its output;
       rc 3 → nothing (already there); rc 2 → return 1,
       `cannot be edited without node or jq (<its message>)`.
5. Never write `T` itself, never `mkdir -p`, never follow a link.

### `_sandy_json_array_add_top FILE KEY VALUE` (host, no-tool)

Same awk parser and rules as `_sandy_json_set_top` (one `awk`, no other process):
KEY matches `^[A-Za-z_][A-Za-z0-9_]*$`; VALUE matches `^[A-Za-z0-9_.:@/+ -]*$` (else
rc 2, `the value needs node or jq`); the file must be a single JSON object with no
control character and no duplicate top-level KEY.

- KEY absent: print the file with `"KEY": ["VALUE"]` inserted after the opening
  brace (`, ` before the next member when the object is not empty); rc 0.
- KEY an array: scan its elements at depth 1. An element that is a string equal to
  VALUE byte for byte (with no escape) → rc 3, print nothing. Otherwise insert
  `"VALUE"` before the closing `]` (`, ` first when the array is not empty); rc 0.
- KEY anything else, or a parse failure: rc 2 with one message line on stderr.

### `_sandy_agy_first_run_seeds` (host)

Called once per launch, after `load_antigravity_credentials`, unless headless. For
each row it calls `_sandy_agy_seed_one`; a set `_SANDY_AGY_SEED_NOTE` is printed with
`warn` and cleared. On the first row that returns 1:

- **Unattended:** `echo "[sandy] ERROR: $_SANDY_AGY_SEED_WHY Refusing to start Antigravity: it would stop on a first-run screen with nobody attached to answer it (a --start session, or stdin that is not a terminal). Fix or remove that file, or run 'sandy --agent antigravity' once on a terminal in this workspace and answer the screen." >&2`,
  then `_sandy_daemon_fatal; exit 1`.
- **Attended:** `warn "$_SANDY_AGY_SEED_WHY agy may show a first-run screen; answer it once and it is kept in this sandbox."` and carry on with the next row.

Call site:

```bash
if _sandy_agent_has antigravity; then
    load_antigravity_credentials
    [ "${_sandy_is_headless:-false}" = "true" ] || _sandy_agy_first_run_seeds
fi
```

The login session (now always on a terminal) gets the seeds too; M2b proves they
leave the sign-in screen in place.

### Staging lists

For `antigravity-cli` and `antigravity-cli/cache`:

- **Host sweep (~23347).** The one antigravity glob becomes a loop over the two
  dirs: each is swept (`rm -rf "$p"/*.sandy-launch.*`) only when no component from
  `$SANDBOX_DIR` down to it is a link
  (`! _sandy_path_symlink_component "$SANDBOX_DIR" "$p" >/dev/null && [ -d "$p" ]`).
- **`_sandy_launch_apply_staged`.** The same two dirs, the same guard.
- **Container rename loop (~15257).** Adds
  `"$HOME"/.gemini/antigravity-cli/cache/*.sandy-launch."$SANDY_LAUNCH_ID"`.

### Login carrier, after the shape check at ~13799

```bash
if [ "$SANDY_LOGIN_AGENT" = antigravity ] && [ ! -t 0 ]; then
    error "An Antigravity sign-in session needs an interactive terminal: agy's sign-in is a screen to answer, and with stdin not a terminal nobody can answer it. Run 'sandy --login antigravity' from a terminal."
    _sandy_daemon_fatal
    exit 1
fi
```

### Container side (inside `# BEGIN entry window` … `# END entry window`)

```bash
_sandy_has_antigravity() { case ",${SANDY_AGENT:-claude}," in *,antigravity,*) return 0 ;; esac; return 1; }   # beside the others, ~15227

# BEGIN agy screens
# agy's prompt and the screens that stop it (#611, step 10), measured on agy
# 1.5.27 (steps/10-agy-first-run-measurements.md, M1, M5, M6, M9, M10).
# NAME|KIND|ERE. Each ERE is matched, grep -E, against the lines of
# `tmux capture-pane -p` of an antigravity pane, trailing blanks removed. The
# row whose match is on the LOWEST line decides (an answered dialog's text can
# stay above the prompt).
_SANDY_AGY_READY_S=90      # seconds a daemon antigravity pane gets to show its prompt
_sandy_agy_screen_rows() {
    local _ln
    while IFS= read -r _ln; do printf '%s\n' "$_ln"; done <<'EOF'
ready|ready|^\? for shortcuts( |$)
signin|blocking|^ *(Select login method:|No authentication methods available\.)
settings-error|blocking|Settings Error$
trust|blocking|^Do you trust the contents of this project\?$
colour|blocking|^Choose your color scheme:
tos|blocking|^Terms of Service & Data Use$
EOF
}
# END agy screens
```

- The transient "Signing in..." screen matches no row (it reads `wait`). The
  `signin` ERE keys on "Select login method:" and "No authentication methods
  available." for that reason.
- The budget stays 90 s (M5: 0.2 s to prompt; under the plan's 30 s rule).
- `exited` and `gone` are sandy's own and have no row.

**`_sandy_agy_classify FILE`** prints `ready`, `blocking:<name>` or `wait`:

1. Remove trailing blanks and `\r` from each line into a temp copy (one `sed`).
2. For each row, the highest line number its ERE matches (`grep -n -E -e "$ERE"`,
   last line of output; no match → 0, and grep's status 1 is not an error under
   `pipefail`). One `grep` per row per capture. A row is split as NAME = up to the
   first `|`, KIND = up to the second, and **ERE = everything after the second
   `|`** (the `signin` ERE contains `|`).
3. The row with the highest line number wins. On a tie, a `blocking` row beats
   `ready`, and among blocking rows the first in table order wins.
4. No row matched: `blocking:exited` when the last non-empty line starts
   `[sandy] Antigravity CLI exited`; else `wait`.

**`_sandy_agy_ready_owed`:** 0 iff `SANDY_DAEMON=1`, `_sandy_has_antigravity`, and
`SANDY_LOGIN_AGENT` is not `antigravity`.

**`_sandy_agy_ready_wait`:** returns `0` (every antigravity pane ready), `1` (failed;
sets `_SANDY_EW_LABEL=agent:antigravity`, `_SANDY_EW_RC=0`, `_SANDY_EW_MSG`) or `2`
(unknown).

- **Loop.** Until `SECONDS` reaches start + `_SANDY_AGY_READY_S`, every 0.5 s:
  list the panes with `$T tmux list-panes -s -t sandy -F '#{pane_id}<TAB>#{@sandy_pane_agent}'`
  (`T="timeout -k 1 3"` when `command -v timeout`, else empty); for each pane tagged
  `antigravity` not yet ready, `$T tmux capture-pane -p -t <id>` into a `mktemp`
  file and classify it. A status 124 or 137 from either read is **unknown** for that
  poll. A list that succeeds with no antigravity pane, before every pane is ready, is
  `blocking:gone`. A pane seen `ready` is not read again.
- **Fast failure.** The same `blocking:<name>` for one pane in 4 consecutive known
  polls fails now.
- **Deadline.** The last 3 polls all unknown → `2`. Otherwise failed with the last
  known classification (`wait` reads "a screen sandy does not recognise").
- **`_SANDY_EW_MSG`**, one line of printable ASCII:
  `Antigravity CLI (agy <version from /opt/antigravity/.version, first 32 bytes, [0-9.] only>) did not reach its prompt within <N>s: its pane shows <what>. <fix>`

  | Screen | `<what>` | `<fix>` |
  |---|---|---|
  | `signin` | `its sign-in screen (the sign-in saved in this sandbox may have expired or been revoked)` | `Run 'sandy --login antigravity' on a terminal, then 'sandy --start' again.` |
  | `settings-error` | `its Settings Error screen` | `antigravity/gemini/antigravity-cli/settings.json in this sandbox holds a value agy rejects; fix or remove it.` |
  | `exited` / `gone` | `that agy exited` | `Run 'sandy --agent antigravity' on a terminal in this workspace to see why.` |
  | `trust`, `colour`, `tos`, any other row | `a first-run screen sandy did not get past (<name>)` | see below |
  | `wait` at the deadline | `a screen sandy does not recognise` | see below |

  The fix for the last two: `Run 'sandy --agent antigravity' once on a terminal in this workspace and answer it, then 'sandy --start' again. If it comes back, this agy release changed its first-run screens: report it (#611).`
- **Bounds.** Every tmux call is bounded by `timeout` when present; temp files come
  from `mktemp`; nothing it reads can block it.

**`_sandy_entry_window [entries-only]`:**

```text
await entries (as today); on failure: teardown, write failed, return 1 (as today)
_SANDY_EW_ARGS=()                       # entries settled: a later call does not wait again
if _sandy_agy_ready_owed; then
    [ "${1:-}" = entries-only ] && return 0        # verdict stays pending; the hold's call finishes it
    _sandy_agy_ready_wait; rc=$?
    case $rc in
        0) ;;
        2) sandy_err "<the antigravity pane did not answer within N s; the session is left running and --start does not report it ready>"; return 0 ;;   # stays pending, no teardown
        *) trap '' TERM; _sandy_ew_teardown; _sandy_ew_write "failed<TAB>agent:antigravity<TAB>0<TAB>$_SANDY_EW_MSG" || true; trap - TERM; return 1 ;;
    esac
fi
_sandy_ew_write passed || true; return 0
```

The named-sessions call (~17403) becomes `_sandy_entry_window entries-only ||
_sandy_ew_fail_exit`; `_sandy_hold_session` runs the full window whenever the verdict
is still `pending`.

### Host report (`_sandy_ew_report`)

Read the verdict's second field with the existing `_v="${1#*$'\t'}"; _v="${_v%%$'\t'*}"`
slicing. When it starts with `agent:`, print `An agent did not reach its prompt
during the startup window: $(_sandy_ew_failure_text "$1")`; otherwise the existing
text byte for byte. The label is only compared, never printed.

## 5. Behaviour and edge cases

- **Which launches seed.** Every launch whose agents include antigravity and that is
  not headless: terminal, `--start`, `--provision`, a combo, the login session, and a
  non-terminal interactive launch. Headless writes nothing. `--build-only` and the
  `--start` approval pre-pass exit before credentials.
- **Order.** After `load_antigravity_credentials`, so a launch refused for want of a
  credential writes nothing. The `settings.json` seed edits the staged copy
  `_sandy_agy_settings_sync` left: one staged file per target per launch.
- **The managed key** is set on every such launch; `_sandy_stage_commit` drops the
  staged copy when nothing changed, so a launch after the first stages nothing. Its
  file is agy's own state: replacing an unreadable one loses only flags agy writes
  for itself, and the warning says so. **No managed row may target
  `settings.json`** (§281(7n) checks the table).
- **`trustedWorkspaces` is only added to**, never reordered or pruned; the user's
  entries and any other key stay. An unreadable `settings.json` is a seed failure,
  not a replacement (step 08 refuses it first anyway under `api_key`).
- **No tool on the host.** The managed key works through `_sandy_json_set_top`. The
  array works through `_sandy_json_array_add_top` when the container workspace path
  is in `[A-Za-z0-9_.:@/+ -]`; otherwise it is a seed failure naming node or jq
  (refuses unattended, warns on a terminal).
- **Links.** Only links inside the agent-writable home are removed, one warning
  each. `antigravity/` and `antigravity/gemini` are step 07's (refused earlier).
- **Readiness guard scope.** Only under `SANDY_DAEMON=1`. A terminal foreground pane
  has a person; a non-terminal foreground launch is seeded (and refuses when a seed
  fails), and its `tmux attach` has no terminal, so it ends rather than parks
  (unverified with real tmux, as revision 1).
- **The lowest line decides.** An answered trust dialog's text stays on the main
  screen above the prompt (finding C): classified `ready`. A blocking screen drawn
  below an old prompt line: blocking. The `exited` and `wait` fallbacks apply only
  when no row matches.
- **Unknown is never ready and never teardown** (§255). The client ends with `8` on
  its own probes; D6 waits likewise. Reboot restarts with a failed verdict take the
  existing `_sandy_ew_fail_exit` path.
- **Named Claude sessions with antigravity in the combo.** The early `entries-only`
  call leaves `pending`; the hold's full call waits for agy after the panes exist.
- **Combos.** Only panes tagged `antigravity` are read.
- **ADC mode** (unmeasured with a valid credential, M9): if it shows an onboarding
  screen of its own, the guard fails closed with "a screen sandy does not recognise"
  and the user answers it once on a terminal.
- **Protected paths are unconditional** (every session). An existing one is mounted
  `:ro`, its ancestor pinned; a link at or above one is the symlink gate's; one
  created in-session is reported with `rm`; an empty untracked `plugins/` is
  `rmdir`ed at launch (inherited, see 2.1).
- **Detection (Q5 = F-lite).** A created `.agents/rules/` (or any of the 12 named
  subdirs) is reported as `WS/.agents/rules/` with `rm -rf .agents/rules/`; an
  existing one that changed is reported "existed at launch and is not overlaid in
  any session; its contents changed", with no removal, in every session whatever the
  agent (they name no agent). A created `.agents/hooks.json` is reported by its own
  name (protected file); `.agents/` itself is never reported and never removed by
  the printed command, so an emptied `.agents/` can remain. Loose manifests
  (`.agents/skills.json`, ...) and other folders (`.agents/workflows/`) are not
  reported: the accepted gap of F-lite. Each existing entry is fingerprinted at
  launch and exit, with the cost `.agents/skills` already has.
- **A session that spans an upgrade.** A snapshot with no `#agy-paths-recorded` line
  judges none of this step's new entries, so a 2.12.x session stopped by this build
  never offers `rm -rf .agents/rules/` for a directory that was there all along.
- **The pointer warning** fires on every launch while a pointer file exists. It names
  the files only; it never reads them.
- **Not covered, by design:** `AGENTS.md`/`GEMINI.md` (instruction text, like
  `CLAUDE.md`); `.agents/` in subdirectories (agy reads the root's from any
  subdirectory, M8; nested ones are the same gap as nested `.claude/`); the folders
  `plugins.json` and `.gemini/config.json` name (warned, not protected); `.env` (M8:
  agy loads neither).

### Docs text (round-2 answer 1), SPEC §4 "Antigravity first-run seeds"

The subsection must carry, in substance:

> **Terms of Service.** On a fresh sandbox agy shows "Terms of Service & Data Use":
> Google's warning about agent security risks, and a checkbox, **ticked by default**,
> agreeing to help improve Antigravity CLI by allowing Google to collect and use your
> Interactions data, under the Antigravity CLI Terms of Service
> (https://antigravity.google/terms) and the Google Privacy Policy
> (https://policies.google.com/privacy). **sandy passes this screen for you**
> (`onboardingComplete`), so every antigravity session in sandy runs with that
> default. If you do not want that, do not use antigravity in sandy, or opt out as
> Google describes. **Where the opt-out is:** the screen says it can be changed later
> "via my settings". In agy 1.5.27 under a Gemini API key, the answer is not stored
> anywhere on disk (measured: ticked and unticked leave identical files), and agy's
> settings file has no key for it; the setting appears to belong to your Google
> account. `<M11 sentence>`

`<M11 sentence>` is replaced from M11 (section 10). Until then it reads: "Where OAuth
sign-in stores the choice has not been measured yet (#611)." The verifier treats that
placeholder text as acceptable only if M11 is still pending at merge (Q6).

## 6. Tests

**New section §281**, after §280, before `# BEGIN SUMMARY`:

```
section "§281: antigravity's first-run screens: a non-headless launch writes the measured seeds into agy's home (onboardingComplete forced, the workspace added to trustedWorkspaces), staged and never through a link, and refuses an unattended launch whose seed cannot be written (.fatal, the client exits 6); a --start pane must reach agy's prompt before the session is reported ready, the lowest matching line decides, and a sign-in, first-run, settings-error, unknown or exited screen tears it down with exit 6 while an unanswered pane read stays unknown; a non-terminal sign-in session is refused; agy's hook, MCP and plugin config in .agents/.agent/_agents/_agent and .gemini/config.json are protected like the other agent-read paths, and their skills, agents and rules dirs are reported when created or changed (#611)"
```

### Setup and fakes

- **Fixtures.** `_fx_a6`, `_fx_s248` and `_fx_schema` at the top, then
  `unset ANTIGRAVITY_MODEL`. Unset every inherited `SANDY_*` as `_s279_pty` does.
  End with `_a6_done` and an `unset` of every `_S281_*`/`_s281_*`.
  `_S281_T="$(cd "$(mktemp -d)" && pwd -P)"`.
- **Host launches.** The real `sandy` behind the A6 docker stub. Each antigravity
  case's `$HOME` holds the `{}` ADC file (step 08 then selects ADC), as §278 does.
  The A6 stub has no `sandy.launch_staging` label, so the host fallback applies
  staged files; launch checks see the final files, and (7a) proves staging itself.
- **Host unit checks.** Slice by name out of `sandy`: the `# BEGIN agy first-run
  seeds` block, `_sandy_stage_*`, `_sandy_staged_name`, `_sandy_same_content`,
  `_sandy_json_set_top`, `_sandy_json_array_add_top`,
  `_sandy_path_symlink_component`, `_sandy_daemon_fatal`, `_sandy_agy_settings_sync`,
  `_sandy_launch_apply_staged`, `info`, `warn`. Run under `env -i`,
  `set -euo pipefail` and an ERR trap. **Mechanism checks** redefine
  `_sandy_agy_seed_rows` with a fixture table (one `json-managed` row in a
  subdirectory, one `json-array-add` row in `antigravity-cli/settings.json`), so they
  do not depend on M11. **Real-table checks** use the real rows. `_path_farm` hides
  node and/or jq for the no-tool branches.
- **Container checks.** Slice `# BEGIN entry window` … `# END entry window` from
  `templates/user-setup.sh.tmpl` (as §235 does), plus `_sandy_has_antigravity`; the
  copy's `_SANDY_AGY_READY_S=90` is rewritten by `sed` to `4`. Fakes, section-local:
  - a stub `tmux`: `list-panes -s` from `$S281_PANES`; `capture-pane -p -t <id>`
    prints `$S281_SCR/<id>.<n>` for the n-th call (the last file past the end);
    `list-panes -a -F '#{pane_pid}'` prints nothing; `kill-server` is logged with the
    verdict file's state at that moment; `S281_TMUX_RC=124` makes every read exit
    124; `S281_TMUX_HANG=1` makes a read sleep 30 s;
  - a `timeout` shim on PATH when the host has none (a bash poll loop that kills
    its child and exits 124).
- **`--start` client and supervisor:** §235's approach (sliced supervisor tail and
  host entry-window block, a stub `docker` whose `exec … sandy-entry-window` prints
  a fixture verdict).
- **Screen fixtures:** `test/fixtures/agy-screens/*.txt`, the real agy 1.5.27 screens.
  The one place the test meets the real binary's output. agy, docker and tmux are
  never real here.

### Checks

B = brief, H = steps/09 handoff, O1.n / O2.n = operator answer n of round 1 / round 2, A = added.

| # | Criterion | Check | Proof |
|---|---|---|---|
| 1 | B, O2.4: on the lists | `--print-protected-paths` prints `file:` for each of the 13 files and `dir:` for each of the 4 `plugins` dirs, and no `dir:.agents`, `dir:.agent`, `dir:_agents`, `dir:_agent`, `dir:.agents/skills` (the whole dirs are not protected). `--print-schema` (`$_SCHEMA_CACHE`): `protected_paths.files` ⊇ the 13, `dirs_always_mount` ⊇ the 4. | real sandy |
| 2 | B, O2.4: `:ro` when it exists, ancestors pinned | (a) codex session (A6 + §248 stubs, as §250) with `.agents/hooks.json`, `.agents/mcp_config.json`, `.agents/plugins/p/plugin.json`, `.agents/skills/s/SKILL.md`, `_agent/plugins.json` and `_agent/plugins/q/hooks.json`: the argv holds `WS/<f>:CWS/<f>:ro` once for each existing file, and `WS/.agents/plugins:CWS/.agents/plugins:ro` and `WS/_agent/plugins:CWS/_agent/plugins:ro`; `.agents` and `_agent` are each pinned once (rw onto themselves) before those mounts; nothing mounts `.agents/skills`, and `.agents` gets no `:ro`. (b) The same in an antigravity session. (c) None exist: no argv entry names any of the four dirs. | real sandy, fake docker |
| 3 | O2.4: `.gemini/config.json` like `.gemini/settings.json` | §250's three shapes: (a) existing → `:ro`, `.gemini` pinned once before it, an `S248_WRITE=.gemini/config.json` rewrite in the CHANGED block; (b) `A6_OS=Darwin` → locked during the run, named in the lock notice, unlocked after; (c) created in-session → reported, nothing mounted. (d) `A6_OS=Darwin` with `.agents/hooks.json` and `_agent/plugins.json`: both locked and unlocked. (e) The 13 files are exactly the lines `_sandy_uchg_files` adds after `.gemini/.env` (set equality with the protected-file additions). | real sandy, fake docker |
| 4 | O2.4, O3.Q5: created in-session → reported | Antigravity session, `S248_RUN` creates (a) `.agents/hooks.json` alone: the report lists `WS/.agents/hooks.json` and has no line for `WS/.agents/` (the dir is on no list), and running the printed removal leaves no `.agents/hooks.json`; (b) `_agent/plugins/p/hooks.json`: `WS/_agent/plugins/` reported, the printed `rm -rf` names `_agent/plugins/`, and running it leaves no `_agent/plugins`; (c) one file in each of the 12 detection entries (`<e>/s/x.md` for every `<e>` in `{.agents,.agent,_agents,_agent}/{skills,agents,rules}`): each is reported as `WS/<e>/`, the printed `rm -rf` names each as `<e>/`, and running it leaves none of the 12. | real sandy, fake docker |
| 4b | O3.Q5: existing entries changed → reported | For a codex session and an antigravity session each: all 11 new entries exist with `<e>/mine/x.md`, and the session appends to each: each is reported "`WS/<e>/ (existed at launch and is not overlaid in any session; its contents changed)`", none with "no sandbox overlay for this agent", no `rm -rf`, and the snapshot holds a `#content<TAB><e><TAB>` line for each and no plain `<e>` line. The same fixture left unchanged → no "Protected paths" report. | real sandy, fake docker |
| 4c | O3.Q5: exactly the named subdirs, nothing more | (i) `_sandy_overlay_detect_dirs` (real function) prints the ten pre-step lines unchanged and in order, then exactly the 11 new ones (set equality with `{.agents,.agent,_agents,_agent}/{skills,agents,rules}` minus `.agents/skills`), and `_sandy_overlay_detect_agent` prints nothing for each of the 12. (ii) Antigravity session that creates only `.agents/skills.json`, `.agent/rules.json`, `_agents/agents.json` and `_agent/workflows/w.md`: no "Protected paths" report (F-lite's accepted gap; fails if a later change watches whole agy dirs without a plan). (iii) An existing `.agent/workflows/w.md` changed in-session: no report. | real functions; real sandy, fake docker |
| 5 | A: links at the dirs are the gate's | Non-terminal launches: (a) `.agents` → a dir outside the workspace: refused (rc 1) naming `.agents`, no agent run; (b) `_agent` → a dir inside the workspace: refused naming `_agent`. (c) Control: `.agents/skills` → a dir inside the workspace: not refused for it. | real sandy |
| 6 | O2.4: the notice names them | The real session-end function (sliced as §245 does) on a fixture with a created `.claude/commands`: the "read by the agent CLI on your host" block (cut at "Most are kept away", as §245(32) cuts it) has as whole tokens `.gemini/config.json`, each of the 12 detection entries `{.agents,.agent,_agents,_agent}/{skills,agents,rules}`, `.agents/plugins`, `.agent/plugins`, `_agents/plugins`, `_agent/plugins`, `hooks.json`, `mcp_config.json`, `plugins.json`, `.agents`, `.agent`, `_agents` and `_agent`. And, from the real lists with no pattern filter: every `_sandy_overlay_detect_dirs` line, and every `_sandy_protected_dirs` line matching `^[._]agents?/`, is a whole token of that block (the round-3 requirement that §245(32)'s pattern does not reach for `_agents/*`, `_agent/*`). | real function |
| 6b | O2.4: pointer warning | Codex launch with `.agents/plugins.json` and `.gemini/config.json`: exactly one output line contains `does not protect the folders they name`, and it names both files. Control with neither: no such line. Control with only `.agents/hooks.json`: no such line. | real sandy, fake docker |
| 7a | B: each seed staged | Fixture table, fresh home: after `_sandy_agy_first_run_seeds` with launch id `T7`, no target exists; each `<target>.sandy-launch.T7` holds its seed (JSON parsed); `_SANDY_STAGED` names each; the container rename loop, sliced from the template, moves each into place and leaves no staged name. | real host function and container loop |
| 7b | O2.2: the managed key is forced, other keys kept | `json-managed` target `{"consumerOnboardingComplete":false,"enterpriseOnboardingComplete":false,"onboardingComplete":false}`: the staged copy holds `onboardingComplete: true` and both other keys unchanged. Target already `true`: no staged copy, target byte-identical. Target `"onboardingComplete":"yes"`: forced to `true`. | real host function |
| 7c | B: array added once, other keys kept | `json-array-add` target `{"trustedWorkspaces":["/w"],"x":1}`: staged copy holds `["/w","<SANDY_WORKSPACE>"]` and `x`. A second run: one element added, not two. Target already holding it: unchanged, no staged copy. | real host function |
| 7d | B (§169): never through a link | Links at `antigravity-cli/cache` (to `$_S281_T/out`) and at the managed target: each removed with the warning naming it; the link targets byte-identical; the seed lands in a real dir and file. | real host function |
| 7e | B: unattended failure refuses | A FIFO at a seed target: (i) `SANDY_DAEMON_SUPERVISOR=1` with `SANDY_DAEMON_LOG` → rc 1, `.fatal`, stderr names the path and `first-run screen`; (ii) stdin `/dev/null` → rc 1; (iii) on a pty → rc 0 and a `WARN` naming the path. The FIFO remains and never blocks (bounded at 10 s). | real host function, pty |
| 7f | A: no-tool branches | node and jq hidden: managed on absent → written; on `false` → `true` with other keys kept; on a non-boolean or `not json` → replaced, with the warning. Array-add on absent file → written; on an object lacking the key → inserted, other keys kept; on an array lacking the value → appended; on an array holding it → unchanged; on a non-array → failure; a workspace path with a `'` → failure `needs node or jq`. Only jq: the same outcomes as node. | real host functions |
| 7g | A: one staged file per target | Fixture table with the `settings.json` row; `_sandy_agy_settings_sync gemini` first: the final staged `settings.json` holds `modelProvider: "gemini"` and the seed, and only one `settings.json.sandy-launch.*` exists. | real host functions |
| 7h | B: headless writes nothing | Real launch, fresh sandbox, `--agent antigravity -p fixture`: neither real seed file exists afterwards. Control on a pty without `-p`: `cache/onboarding.json` holds `onboardingComplete: true` and `settings.json`'s `trustedWorkspaces` holds `/home/sandy/ws` (`A6_CWS`). | real sandy, fake docker |
| 7i | B: daemon launch seeds and reaches docker run | `--start` supervisor (`A6_TERM_ON_DETACH=1`, as §280(15e)), fresh sandbox: a detached run recorded, no `.fatal`, both real seeds in place. | real sandy, fake docker |
| 7j | B: daemon seed failure → `.fatal`, client exits 6 | A FIFO at `antigravity-cli/cache/onboarding.json`: the supervisor → rc 1 and `.fatal`; the real `--start` client, bounded at 60 s (section-local copy of `_s279_bounded`'s shape) → exactly `6`, the refusal text, no agent run. | real sandy, fake docker |
| 7k | A: staging lists cover every seed dir | For `antigravity-cli` and every distinct dir of the real rows: the host sweep, `_sandy_launch_apply_staged` and the template's rename loop each name it; and behaviourally a staged file in each is applied by `_sandy_launch_apply_staged` and by the container loop. | real code |
| 7l | A (§169): the sweep never follows a link | `antigravity-cli` is a link to `$_S281_T/out2` holding `x.sandy-launch.old`: after a real launch the file is still there; the same for `_sandy_launch_apply_staged`. | real sandy, fake docker |
| 7m | O2.2 / finding A: after a headless run | A home whose `onboarding.json` is agy's post-`-p` shape (all three `false`, as M7 recorded): a pty launch leaves `onboardingComplete: true`. | real sandy, fake docker |
| 7n | A: managed rows only on agy's own state | Every real `json-managed` row's REL is not `antigravity-cli/settings.json`, and every row's KIND is one of the two kinds. | real code |
| 8a | H: never ready on a blocking screen | Daemon, one antigravity pane, each blocking fixture (`signin`, `signin-bad-token`, `signin-adc-failed`, `settings-error`, `trust`, `colour`, `tos`): verdict `failed<TAB>agent:antigravity<TAB>0<TAB>…` naming the screen's `<what>`; `kill-server` logged before the verdict; elapsed under the 4 s budget. | real container code, real screens, fake tmux |
| 8b | H: ready at the prompt | Two `blank` captures, then `ready` → `passed`, no `kill-server`, `capture-pane` called 3 times. `ready-continue` → `passed`. `signing-in` twice then `ready` → `passed`. | real code, real screens |
| 8c | H: an unknown screen fails closed | Unrelated text for the whole budget → `failed`, `does not recognise`, after at least 4 s. `signing-in` for the whole budget → the same. | real code |
| 8d | H (§255): a timeout is unknown | `S281_TMUX_RC=124` on every read: `pending`, no `kill-server`, rc 0, stderr says the pane did not answer. | real code |
| 8e | H (§255): bounded | `S281_TMUX_HANG=1`: `_sandy_entry_window` returns within budget + 6 s with (8d)'s outcome. | real code, timeout or shim |
| 8f | H: combos read only antigravity panes | Panes `%1 claude`, `%2 antigravity`; `%1` shows `signin`, `%2` `ready` → `passed`, `capture-pane -t %1` never called. `%2` on `signin` → `failed`. | real code |
| 8g | A: no antigravity, no change | `SANDY_AGENT=claude`, daemon: no `list-panes -s`, no `capture-pane`; `passed`. | real code |
| 8h | A: terminal foreground not guarded | `SANDY_DAEMON` unset, antigravity, `signin` on screen → `passed`, no `capture-pane`. | real code |
| 8i | A: named sessions cannot report ready early | `entries-only` with antigravity under `SANDY_DAEMON=1` → `pending`, no `capture-pane`; then the full call with `ready` → `passed`, with `signin` → `failed`. Control: `entries-only` with `SANDY_AGENT=claude` → `passed`. | real code |
| 8j | O2.3: a blocking line below the ready line → blocked | (i) `ready.txt` with `signin.txt`'s ` Select login method:` line appended → `failed` (signin). (ii) `ready.txt` with `trust.txt` appended → `failed` (trust). | real code, real screens |
| 8m | O2.3: a ready line below a dialog's leftover → ready | `ready-after-first-run.txt` (trust text above the prompt) → `passed`. Also the classifier alone prints `ready` for it. | real code, real screen |
| 8k | A: a vanished or exited agy | (a) After one `wait`, `list-panes` lists no antigravity pane → `failed`, `that agy exited`. (b) A capture of plain text ending `[sandy] Antigravity CLI exited (code: 1)` → `failed`, the same text. | real code |
| 8l | B: the table matches agy's real screens | Every `test/fixtures/agy-screens/<f>.txt` through the real classifier and table: `ready*` → `ready`; `blank`, `signing-in` → `wait`; `signin*` → `blocking:signin`; every other name → `blocking:<name>`. Every blocking row has at least one fixture, and every fixture is one of these names. | real code, real captures |
| 9a | H: `--start` reports it as refused, exit 6 | `_sandy_ew_classify` of a `failed<TAB>agent:antigravity…` verdict → `fatal`. `_sandy_ew_report` prints `An agent did not reach its prompt during the startup window:` and the sanitized message. An entry label still prints the entry text. | real host code |
| 9b | H: the supervisor writes `.fatal` | `_sandy_ew_supervise` behind a stub `docker` (running; verdict the agent failure) → rc 1, `.fatal`, message in the log. | real host code, fake docker |
| 10 | H, O1.2: no non-terminal sign-in session | `SANDY_LOGIN_AGENT=antigravity … --agent antigravity`, stdin `/dev/null`, `SANDY_DAEMON_LOG` set → rc 1, the message, `.fatal`, no `docker run`. On a pty → rc 0, an agent run with `-e SANDY_LOGIN_AGENT=antigravity`. | real sandy, fake docker, pty |
| 11 | H, O2.1: docs match | SPEC holds neither `First-run caveat` nor `not yet seeded`. SPEC C.7e lists exactly the real seed rows (REL, kind, key, value). SPEC §12 names every screen row. SPEC §4's seeds subsection contains `Terms of Service`, `ticked by default`, `Interactions data` and `https://antigravity.google/terms`. `docs/guide/daemon.md` mentions the antigravity prompt under exit `6`. SPEC §9 names each of the 13 files and 4 dirs. | real files |
| 13 | A: generated files current | `regen-config-docs.sh --check`, `regen-template.sh --check`, `regen-doctor.sh --check`. | real scripts |
| 15 | A: a session that spans an upgrade | The real session-end function (sliced as §245 does) on a snapshot without `#agy-paths-recorded`, with every one of the 28 new entries present in the workspace (13 files, 4 `plugins` dirs, the 11 new detection entries, each with content): none is reported. The same workspace with the marker in the snapshot: all 28 are reported (the control). Entries older than this step (`.claude/commands` and `.agents/skills`, each created) are reported in both. | real function |

(Revision 1's (12), the `.env` watch for antigravity, is dropped: M8 shows agy loads
no `.env`.)

**Each check confirms its probe ran:** non-empty output, `DRIVE-OK` markers as in
§245, and a non-empty stub call log where calls are expected.

## 7. Verification

1. Confirm the measurements file has the header, M1 to M10, the seed table and the
   screen table, and that `steps/10-agy-screens/` and `test/fixtures/agy-screens/`
   hold the same 13 files byte for byte (`diff -r`). Record whether M11 is in; if
   it is, check section 10's rules were applied.
2. Compare `sandy`'s seed rows, screen rows and `_SANDY_AGY_READY_S` with the
   measurements' tables and M5, and the protected lists with round-2 answer 4.

```sh
bash test/run-tests.sh --sections 281,280,279,278,252,250,245,235,190,119,91,89
test/regen-config-docs.sh --check && test/regen-template.sh --check && test/regen-doctor.sh --check
bash test/lint-bash32.sh
grep -n 'First-run caveat\|not yet seeded' SPECIFICATION.md    # expect: none
grep -c 'agent:antigravity' sandy templates/user-setup.sh.tmpl    # expect: >= 1 each
diff -r steps/10-agy-screens test/fixtures/agy-screens            # expect: no output
bash test/run-tests.sh --host-only    # the gate, once
```

The verifier also checks E2 against the approval table (what changed, and that
every original assertion is still present), that E1 was **not** applied (§245's
loop list, title, comments and assertions are byte-identical to `e551e79`), and
that no other existing check was edited.

**Mutations** (on a scratch copy of `sandy` and its regenerated template, never the
checkout):

| Mutation | Expect to fail |
|---|---|
| Drop `.agents/hooks.json` from `_sandy_protected_files` | 1, 2a, 2b, 4a |
| Drop `_agent/plugins` from `_sandy_protected_dirs` | 1, 2a |
| Drop `.gemini/config.json` from `_sandy_protected_files` / `_sandy_uchg_files` | 1, 3a / 3b, 3e |
| Add `.agents` to `_sandy_protected_dirs` | 1, 2a (`.agents` gets `:ro`) |
| Drop `.agent/rules` from `_sandy_overlay_detect_dirs` | 4(c), 4b, 4c(i), 15 |
| Map `_agent/agents` to `antigravity` in `_sandy_overlay_detect_agent` | 4b (antigravity session), 4c(i) |
| Drop `_agent/agents` from the no-agent arm only (falls through, still prints nothing) | none expected: record it as an equivalent mutant |
| Replace the 12 entries with the four whole dirs (revision 2's W) | 4(a), 4c(i), 4c(ii) |
| Drop `_agents/plugins` from the notice | 6 |
| Drop `_agent/rules` from the notice | 6 |
| Drop `.agent/skills` from the notice | 6, §245(32) |
| `_sandy_agy_pointer_warn` not called / called per file | 6b |
| Skip the `#agy-paths-recorded` gate | 15 |
| Seed writes the target directly | 7a |
| Managed key only when absent | 7b, 7m, 7f |
| Array append without the membership test | 7c |
| `mkdir -p` and no link removal | 7d |
| A seed failure only warns | 7e(i), 7e(ii), 7j |
| `_sandy_launch_unattended` ignores `! -t 0` | 7e(ii) |
| Second writer calls `_sandy_stage_begin` again | 7g |
| Seeds on headless too | 7h |
| Omit `cache` from the rename loop | 7a, 7k |
| Unguarded sweep glob | 7l |
| `_sandy_agy_ready_owed` always false | 8a, 8c, 8f, 8i |
| Write `passed` before the agy wait | 8a, 8i |
| Unknown counted as ready / leads to teardown | 8d |
| No `timeout` on the reads | 8e |
| Read every pane | 8f |
| "Any blocking match beats ready" (revision 1's rule) | 8m |
| "Any ready match wins" | 8j |
| Pane missing treated as wait | 8k |
| Delete the `trust` row | 8l, 8j(ii) |
| `_sandy_ew_report` ignores the label | 9a |
| Remove the carrier's `-t 0` check | 10 |

## 8. Deviations

- **The readiness guard is container-side** (Q4), through the existing window and
  verdict, not a host-side `_sandy_tmux_probe` loop.
- **Beyond the brief:** `.agent/`, `_agents/`, `_agent/` and `.gemini/config.json`
  (M8, round-2 answer 4); the pointer warning (round-2 answer 4); the non-terminal
  login refusal (handoff, round-1 answer 2); the link-safe sweep for the antigravity
  staging globs (a step 08 gap in the same lines); the `agent:` label in the verdict
  and the report prefix; the `#agy-paths-recorded` snapshot marker; the no-tool
  `_sandy_json_array_add_top`.
- **The brief's "`.agents/` on the protected list"** becomes, by round-2 answer 4,
  the code-running files and `plugins/` inside it; by round-3 Q5 (F-lite) its
  `skills/`, `agents/` and `rules/` (and those of the other three dirs) are
  detection-only, and the dir itself is on no list.
- **Headless launches are not seeded** (M7: no screen).
- **The managed key** departs from revision 1's "a value the user already has is
  never changed" for `onboardingComplete` only (round-2 answer 2).

## 9. Out of scope

- **Step 11:** pane identity with antigravity in every combo position; strict-egress
  hosts; the five-agent message; telemetry.
- **Step 12:** `docs/guide/agents.md` (the seeds, **the Terms of Service disclosure
  with the same substance as the SPEC's**, the readiness exit 6, the protected agy
  paths) and README; the harness checks that a first interactive launch reaches the
  prompt with no first-run screen and that a `--start` reaches ready in real tmux;
  M12; the `$HOME` census and `[ -w ~/.config ]` items from step 07.
- **Not planned:** dialogs agy raises after its prompt is up; a revoked API key (agy
  starts and fails per request); reading the folders `plugins.json` and
  `.gemini/config.json` name; nested agy dirs in subdirectories; loose manifest
  files (`skills.json`, `rules.json`, `agents.json`, ...) and folders other than
  `skills/`, `agents/`, `rules/` and `plugins/` in the four agy dirs (Q5 = F-lite); the non-terminal
  Codex login carrier; a valid-ADC measurement.

## 10. What M11 can change (and how to apply it)

M11 is the operator's OAuth sign-in (measurements, "M11: instructions"). The code is
table-driven, so each outcome below is a data change on the branch, followed by a
re-run of §281 and the gate. **None needs a code change. Anything not on this list
goes back to the planner.**

| M11 shows | Change | Where |
|---|---|---|
| (a+b+c) reaches the prompt with the current seed | Nothing; record it. | measurements |
| OAuth needs `consumerOnboardingComplete` (or another top-level boolean in `onboarding.json`) as well | A `json-managed` row for it. | the seed table in `sandy`; SPEC C.7e; §281(7h)/(7i) expectations read the real rows, so they follow |
| A screen after sign-in that a top-level key in a JSON file under `antigravity-cli/` suppresses | A row of one of the two kinds, plus a blocking screen row with its ERE, and its capture copied to `steps/10-agy-screens/` and `test/fixtures/agy-screens/`. | both tables; SPEC §12 and C.7e; the 8l name rule if the capture's name is new |
| A screen after sign-in that needs another kind of seed, a nested key or a non-JSON file | **Stop: back to the planner.** | |
| "Signing in..." lasts long enough to matter (more than ~30 s) | Raise `_SANDY_AGY_READY_S` to `min(110, 3 × that)`. | `sandy`; SPEC B.2 |
| Where OAuth stores the ToS answer (a local file, or the account) | Replace `<M11 sentence>` with what was seen; if a local file holds it, name the file and say that sandy does not write it. | SPEC §4 |
| headless-first case differs from M7 | Nothing in code (the managed key already covers it); record it. | measurements |

The pieces that do **not** depend on M11: the protected paths, the pointer warning,
the detection list, the login refusal, the readiness mechanism, the classifier rule,
the staging and link handling, and every mechanism test (fixture tables).

## Operator answers (2026-12-09)

1. **Measurements.** A measurement agent runs M1 to M10 unattended in this sandbox (part A), writing `steps/10-agy-first-run-measurements.md` and `steps/10-agy-screens/`. The operator then does M11 (a real Google sign-in in a tmux window, as in the spike). M12 is skipped and carried as unverified.
2. **A non-terminal `sandy --login antigravity` session is refused** (with `.fatal`). Test edit E2 is approved: §279(14), (14b), (14c) and (16b) move onto the pty helper, keeping every assertion.
3. **Protected paths follow the Claude model, not a whole-`.agents/` protection.** For `.claude/`, sandy makes the files and directories that can run code on the host read-only (`settings*.json`, `hooks/`), and leaves `.claude/skills` writable on the host and reported at session end. For agy, likewise:
   - **read-only only for the paths that make agy run code:** its hook and MCP configuration inside `.agents/` (and `.agent/`, `_agents/`, `_agent/` if M8 shows agy reads them), with the exact paths taken from M8 and Google's documentation, plus `.gemini/config.json`;
   - **`.agents/skills` stays as it is:** writable on the host and reported.
   **The whole `.agents/` directory is not protected.** E1 (§245(29)) therefore falls away unless the revised design still needs it; if it does, list it as a question. The plan's protected-path sections must be revised to this once M8 is in.
4. **E3 is approved**, conditional: only if a seed goes into agy's `settings.json`, §279(14)'s expected key list gains the seed's keys.

## Operator answers, round 2 (2026-12-09): decisions on the Phase 0 findings

The measurements are in `steps/10-agy-first-run-measurements.md` (agy 1.5.27). The operator decided its four findings as follows. They supersede the earlier text of this plan where the two conflict.

1. **Finding B: the Terms of Service & Data Use screen is seeded past.** sandy writes `onboardingComplete: true` in `antigravity-cli/cache/onboarding.json`, which suppresses the colour and ToS screens, on every launch that needs it (interactive and daemon). The user docs (step 12, and SPEC now) must say plainly that sandy passes agy's Terms of Service & Data Use screen for the user, whose default is a pre-ticked opt-in to Google collecting interaction data. They must also say where Google's opt-out lives. If M11 shows that OAuth mode stores the answer somewhere, record that too.
2. **Finding A: a managed key, forced.** `onboardingComplete` is a *managed* key: it is set to `true` on every launch, whether absent, `false` or anything else, as Claude's managed keys (`hasCompletedOnboarding`) are forced. This is not an "only when absent" seed, because agy writes `false` itself after any headless `-p` run or an interrupted first run. Other keys in the file are preserved. The write goes through the staged-write path (`_sandy_stage_begin`/`_sandy_stage_commit`, renamed into place by user-setup.sh). `cache/` is a new seed subdirectory.
3. **Finding C: the lowest matching line decides.** `_sandy_agy_classify` scans every row (ready and blocking) and classifies by the match on the bottom-most line of the capture. It no longer uses "any blocking match beats ready". Test 8j becomes "a blocking line below the ready line → blocked". A new case is "a ready line below an answered dialog's leftover text (the `ready-after-first-run.txt` shape) → ready". The `exited` and `wait` fallbacks are unchanged.
4. **Finding D: protected paths, mirroring Claude.** These become `:ro` when they exist on the host, existence-gated, in every session whatever the agent, as the `.claude/` entries are, and are reported at session end when created:
   - files `{.agents,.agent,_agents,_agent}/{hooks.json,mcp_config.json,plugins.json}` and `.gemini/config.json`;
   - directories `{.agents,.agent,_agents,_agent}/plugins/` (plain `:ro`, no overlay).

   Ancestor pins, the symlink rules, `--print-protected-paths` / `protected_paths` and the session-end report text (§245(32)) follow from the existing mechanisms. **Pointers are not followed**, just as sandy does not follow a hook command that `.claude/settings.json` names. Instead, when any `<dir>/plugins.json` or `.gemini/config.json` exists at launch, sandy warns once. The warning names the file and says that agy may run code from the folders it names inside the repository, and that sandy does not protect those folders. It uses existence checks only, with no host-side JSON parsing. Everything else (`skills/`, `agents/`, `rules/`, other manifests) stays writable and reported, as `.agents/skills` is today. The macOS uchg lock list (`_sandy_uchg_files`) is the planner's call; justify the choice either way. Earlier operator answer 3's "exact paths from M8" is now this list. E1 (§245(29)) applies only if this design still needs it.

Phase 0 Part A (M1 to M10) is complete. Part B (M11, the operator's real sign-in) is still pending; the plan revision may proceed and must mark anything that depends on M11.

## Operator answers, round 3 (2026-12-10)

- **Q5 = F-lite (the Claude mirror).** Neither W nor F as written. `_sandy_overlay_detect_dirs` gains named subdirectories only: `{.agents,.agent,_agents,_agent}/{skills,agents,rules}`, i.e. the existing `.agents/skills` plus 11 new entries. Each is detection-only, never mounted and never overlaid, exactly as `.agents/skills` is today. There is **no** file-level detection mechanism: loose manifest files (`skills.json`, `rules.json`, `agents.json`, …) go unreported, just as loose files under `.claude/` are unreported today. **E1 is not needed and must not be applied.** §245 keeps its current loop list, and the new entries are proved by §281.
- **Q6: implement and verify now; hold the merge** until the operator's M11 results are recorded and any data change from them (per section 10) is committed on the branch.

## Orchestrator additions (verify round 1)

Approved by the orchestrator; in scope for this step.

1. §281(7n) tests its computed result (it had tested an empty string).
2. The `@WORKSPACE@` substitution quotes its replacement (`"$SANDY_WORKSPACE"`), so a workspace path containing `&` is kept literal under bash 5.2 `patsub_replacement`; §281(7o) covers it.
3. The no-tool json-managed branch no longer removes the working copy on a non-boolean value; the wrapper removes only a staged copy this call began, never one an earlier writer made; §281(7p) covers it.
4. §281(8) runs its entry-window cases through `_bg_run`, bounded by `SANDY_TEST_INNER_JOBS`, and joins them with `_bg_reap`.

# Step 10, Phase 0: agy first-run measurements

## Read this first: what needs a planning decision

None of the three "send back to planning" conditions in the plan (section 5) was hit:

1. **No screen needs a non-JSON file or a nested key.** Every screen is suppressed
   by a top-level key in a JSON file (M2).
2. **Headless `-p` never stops on a screen.** It exits `3` in 0.7 s with the dummy
   key and no seed (M7).
3. **There is no bypass confirmation.** `--dangerously-skip-permissions` shows no
   screen, on the first launch or on any relaunch (M1, M1b, M3).

Four findings do change what the plan assumed. Each needs the planner's or the
operator's decision:

- **A. An existing `false` defeats an "only when absent" seed.** agy writes
  `cache/onboarding.json` with all three keys `false` in two cases: on any headless
  `agy -p` run in a fresh home, and on a TUI run killed before the screens are
  answered.
  - With that file in place, a `json-key` seed that never changes an existing value
    leaves `"onboardingComplete": false`. The colour and ToS screens then come back
    (M7, run `headless-then-seed-kept`).
  - This is a realistic sandy sequence: a `-p` launch first, then `--start` in the
    same sandbox.
  - So the onboarding seed has to set `onboardingComplete` to `true` when it is
    absent **or `false`**. That is a new kind of seed, or an exception to "a value
    the user already has is never changed". agy writes `false` itself; no user ever
    chooses it.
- **B. The seed accepts Google's Terms of Service, and skips the data-use opt-in,
  for the user.** One of the screens the onboarding seed suppresses is "Terms of
  Service & Data Use".
  - It holds a pre-ticked checkbox: "Yes, I agree to help improve Antigravity CLI by
    allowing Google to collect and use my Interactions data …".
  - In API-key mode agy stores nothing local for either answer: ticked and unticked
    produce byte-identical state (run `optout`).
  - This is an operator policy question, not a mechanism problem. Is sandy allowed
    to pass this screen for the user? If so, the docs should say so and say where the
    opt-out lives. M11 shows whether OAuth mode stores the answer.
- **C. The trust dialog's text stays on screen after the prompt appears.** agy
  draws the trust dialog on the main screen, not the alternate one. Once it is
  answered, its lines stay visible above the prompt (`ready-after-first-run.txt`).
  - The plan's "a blocking match beats `ready`" rule therefore classifies that pane
    as `blocking:trust`.
  - In a daemon pane nobody can answer the dialog, so this case cannot occur where
    the guard runs. It does occur in any pane where a person answered the dialog.
  - Suggestion: classify by the lowest matching line, or require the `ready` match
    to be on the pane's last non-empty line.
- **D. Protected paths (operator answer 3), from M8.** agy runs commands from these
  files:
  - `hooks.json`, `mcp_config.json`, `plugins/` and `plugins.json`, in each of
    `.agents/`, `.agent/`, `_agents/` and `_agent/`;
  - the folder that `.gemini/config.json` names.

  All four directory names are live, so `_agents/` and `_agent/` qualify. The full
  list is under M8 and in "Protected-path findings".

## Header

| | |
|---|---|
| agy version | **1.5.27** (`agy --version`). Manifest `linux_amd64`; URL `…/antigravity-cli/1.5.27-6126849739325440/linux-x64/cli_linux_x64.tar.gz`; sha512 `10e4b681c388e020d56f25e07c1838d5dee2a23a57b2cd36bc354c02a58d212b6cbc3b0b7e713c8acd697ac1e74317abbd60aeebb6351ae21c3a158c7ecef8be` matched. Tarball 110,165,050 bytes, holding one file `antigravity` (323,187,688 bytes). Newer than the spike's 1.5.26. |
| Platform | Linux x86_64, inside a sandy sandbox (uid 1001, no D-Bus or keyring) |
| Date | 2026-12-09 (UTC) |
| Ran Part A | the measurement agent (M1 to M10) |
| Ran Part B | the operator, with agy 1.5.27 (M11 done; results below).  M12 is skipped by operator decision and carried as unverified. |
| `TERM` | `tmux-256color` (`infocmp tmux-256color` succeeded); `LANG=C.UTF-8` |
| Rendering | pyte 0.8.x in a scratch venv. pyte has two bugs that agy's output exposes, and both are patched in the rig: it lacks `CSI b` (REP, repeat character) and maps HPA to `'` instead of a backtick. It also treated `CSI > 4 m` (modifyOtherKeys) as SGR. Without the patch the screens render garbled. A stray `1u` on some captures is agy's `CSI > 1 u` (kitty keyboard push) that pyte prints; tmux would not. |
| Query variants | **Q-on** answers OSC 11 and `CSI 6n`. **Q-off** answers nothing. **Q-tmux** (extra) also answers OSC 10, DA1, DA2, XTVERSION and DECRQM as tmux does. |
| Environment | Each run: `env` cleared to `PATH HOME USER=sandy LOGNAME SHELL TERM LANG AGY_CLI_DISABLE_AUTO_UPDATE=true`, a fresh `HOME`, plus what the run names. No outer `GEMINI_*`, `GOOGLE_*`, `AGY_*` or `SANDY_*`. |
| Workspace | `<scratch>/ws`, `git init` with one empty commit (shown as `/home/sandy/ws` in captures) |
| Production shape | `agy --dangerously-skip-permissions`. Part A: `settings.json` = `{"modelProvider":"gemini"}` and `GEMINI_API_KEY=dummy-not-a-key`. |

The queries agy sends at startup are the same on every run. All arrive within
0.2 s, and agy does not wait for any answer:

- `OSC 11 ?` (sent twice);
- `OSC 7501 ?` (unknown);
- DECRQM `?2026` and `?2027`;
- kitty `CSI ? u`.

It never sends `CSI 6n` or DA1. Q-on, Q-off and Q-tmux render the same screens and
the same timings.

## M1. First launch, production shape (Q-on, Q-off; 80x24 and 120x40)

- **Command:** `agy --dangerously-skip-permissions` in `ws/`. The home holds only
  `antigravity-cli/settings.json` = `{"modelProvider":"gemini"}`, with
  `GEMINI_API_KEY=dummy-not-a-key`.
- **Screens, in order** (identical under Q-on, Q-off and at 120x40). Sign-in is
  skipped, as documented.
  1. **`colour`** (`colour.txt`), 0.2 s after start: "Welcome to Antigravity CLI!"
     and "Choose your color scheme:". The list is terminal (default), light,
     solarized light, colorblind-friendly light, dark, solarized dark,
     colorblind-friendly dark and tokyo night, with a preview box. "[Next]",
     `↑/↓ Navigate · enter Confirm`. Enter keeps `terminal`.
  2. **`tos`** (`tos.txt`): "Terms of Service & Data Use".
     - It shows a security warning, then a **pre-ticked** checkbox: "[x] Yes, I agree
       to help improve Antigravity CLI by allowing Google to collect and use my
       Interactions data …", with links to the ToS and the Privacy Policy, and
       "[Previous] [Done]".
     - Enter on the checkbox *toggles* it. The default is reached with Down, Right
       (onto Done), Enter.
  3. **`trust`** (`trust.txt`): "Accessing workspace: <path>", "Do you trust the
     contents of this project?", "Antigravity CLI requires permission to read, edit,
     and execute files here.", "> Yes, I trust this folder" and "No, exit". Enter is
     Yes. "No, exit" exits agy.
  4. **The prompt** (`ready-after-first-run.txt`): a banner ("Antigravity CLI
     1.5.27", "Gemini API key", "Gemini 3.1 Pro (Low)", the workspace path), a rule,
     `>`, a rule, and the footer `? for shortcuts … Gemini 3.1 Pro · low`.
- **Not seen:** a bypass confirmation, a render-mode picker, the migration checklist,
  any screen after the prompt (watched 115 s on the Q-on run).
- **Time:** the first screen at 0.2 to 0.7 s. The prompt came 2.1 s after the trust
  answer. Unattended time is dominated by the answers.
- **Home after the run** (`builtin/` holds 52 files and `marketplaces/` 4, not
  listed):

  ```text
  .gemini/antigravity-cli/cache/default_project_id.txt     19
  .gemini/antigravity-cli/cache/onboarding.json           111  {"consumerOnboardingComplete": true, "enterpriseOnboardingComplete": false, "onboardingComplete": true}
  .gemini/antigravity-cli/cli.log, log/cli-<time>.log
  .gemini/antigravity-cli/conversation_summaries.db     53248
  .gemini/antigravity-cli/implicit/<uuid>.pb              428
  .gemini/antigravity-cli/installation_id                  36
  .gemini/antigravity-cli/jetski_state.pbtxt              583  post_onboarding { 4 completed_steps }, installation_uuid, migrations 3,4,5,11
  .gemini/antigravity-cli/settings.json                   120  {"modelProvider": "gemini", "trustedWorkspaces": ["<ws>"]}
  .gemini/config/.migrated                                  0
  .gemini/config/config.json                               65  {"plugins":{"swarm":{"enabled":true}}}
  .gemini/config/mcp_config.json                            0
  .gemini/config/projects/default-cli-project.json         87
  ```

  - The colour default is not stored, matching the documentation that only
    non-default values are saved.
  - `~/.config/antigravity/` is not created in API-key mode.
- **A run killed at the colour screen** leaves `onboarding.json` with all three keys
  `false`. Its `jetski_state.pbtxt` already lists all four `post_onboarding` steps,
  so the pbtxt is not the onboarding gate.
- **Verdict:** three first-run screens after sign-in: `colour`, `tos` and `trust`.
  There is no bypass confirmation.

## M1b. Without `--dangerously-skip-permissions`

- **Command:** M1 without the flag, Q-on, 80x24.
- **Screens:** the same three, the same text, the same timings.
- **Files:** the same set and the same `onboarding.json`.
- **Verdict:** no screen comes from the bypass flag. `cli.log` records
  `--dangerously-skip-permissions: auto-approving all tool permissions` with the
  flag, and `toolPermission=request-review` without it.

## M2. A/B on a passed home, and the minimal seed

Base: M1's home, every screen passed. Relaunch in production shape, answering each
screen with its default; "seq" lists the screens seen.

| Change to the passed home | Screens seen | Prompt at |
|---|---|---|
| none (control) | none | 0.19 s |
| `rm cache/onboarding.json` | colour, tos | 5.6 s* |
| delete `consumerOnboardingComplete` | none | 0.19 s |
| delete `enterpriseOnboardingComplete` | none | 0.19 s |
| delete `onboardingComplete` | none | 0.19 s |
| `consumerOnboardingComplete: false` | none | 0.20 s |
| `onboardingComplete: false` | none | 0.19 s |
| `onboarding.json` = `{}` | colour, tos | 5.6 s* |
| `onboarding.json` all three `false` | colour, tos | 5.6 s* |
| `onboarding.json` = `{"onboardingComplete": true}` only | none | 0.19 s |
| `onboarding.json` = `{"consumerOnboardingComplete": true}` only | none | 0.19 s |
| `onboarding.json` empty (0 bytes) | colour, tos | 5.6 s* |
| `onboarding.json` = `nope` (not JSON) | colour, tos | 5.6 s* |
| `rm jetski_state.pbtxt` | none | 0.19 s |
| pbtxt without `post_onboarding` | none | 0.20 s |
| pbtxt without `migrations` | none | 0.20 s |
| pbtxt without `installation_uuid` | none | 0.19 s |
| `settings.json` without `trustedWorkspaces` | trust | 1.7 s* |
| `rm -rf ~/.gemini/config` | none | 0.20 s |
| `rm installation_id cache/default_project_id.txt` | none | 0.20 s |

\* includes the rig's answer delays.

**`onboarding.json` gate:** the colour and ToS screens are skipped iff
`onboardingComplete` **or** `consumerOnboardingComplete` is `true`.
`jetski_state.pbtxt` plays no part.

**`trustedWorkspaces` matching:**

| `trustedWorkspaces` holds | agy started in | Trust screen |
|---|---|---|
| the parent of `ws` | `ws` | shown |
| `ws/` (trailing slash) | `ws` | shown |
| `ws` | `ws/sub` | shown |
| nothing | `ws/sub` | shown; agy records `ws/sub` |
| a symlink path to `ws` | `ws`, with `PWD` set to the symlink path | not shown |
| a symlink path to `ws` | `ws`, with no `PWD` | shown |

- The match is an exact string match: no parent, no trailing slash, no subfolder.
- agy matches against `$PWD`. With `PWD` set it uses `PWD`; without it, the physical
  path. So the seeded path must equal the pane's `$PWD`, the container workspace path.

**Minimal seed run:** a fresh home holding only these two files reaches the prompt
with no screen, prompt at 0.21 s:

- `antigravity-cli/settings.json` = `{"modelProvider":"gemini","trustedWorkspaces":["<ws>"]}`;
- `antigravity-cli/cache/onboarding.json` = `{"onboardingComplete": true}`. The
  `cache/` directory did not exist before; it was created by the seed.

agy then adds `"consumerOnboardingComplete": false` and
`"enterpriseOnboardingComplete": false` to the onboarding file, and keeps
`onboardingComplete: true`.

**Verdict:** two seeds, both top-level JSON keys:

- `onboardingComplete: true` suppresses `colour` and `tos`;
- the workspace in `trustedWorkspaces` suppresses `trust`.

See finding A about an existing `false`.

## M2b. The seed must not hide sign-in; a user's value is kept

- **The minimal seed, no `modelProvider` and no key** (`signin.txt`): the sign-in
  screen appears at once. It reads "Welcome to the Antigravity CLI. You are
  currently not signed in.", "Select login method:", "> 1. Google OAuth" and "2. Use
  a Google Cloud project". The seeds do not hide sign-in.
- **The minimal seed plus `"colorScheme":"dark"`:** no screen, and the prompt at
  0.2 s. agy rewrote `settings.json` (keys sorted, two-space indent) and kept
  `"colorScheme": "dark"`.
- **Verdict:** pass.

## M3. Relaunch with the bypass flag, twice

M1's home was relaunched twice with `--dangerously-skip-permissions`. There was no
screen either time, and the prompt came at 0.19 s.

**Verdict:** no bypass confirmation exists to persist. This settles plan
condition 3.

## M4. The trust dialog and workspace content

- **Workspace variants:**

  | Workspace | Home | Result |
  |---|---|---|
  | plain `ws`, not trusted | | `trust` shown (see M2) |
  | `ws4` with `.agents/hooks.json` (a `SessionStart` hook touching a mark) and `.agents/mcp_config.json` (a stdio server touching a mark), not trusted | | `trust` shown, with text byte-identical to the plain one (it does not mention hooks or MCP) |
  | `ws4`, not trusted, answered "No, exit" | | agy exits, no mark, nothing added to `trustedWorkspaces` |
  | `ws4` listed in `trustedWorkspaces` | minimal seed | no screen. **Neither the hook nor the MCP server runs at startup:** both run at the first message (the start of the agent session), and both ran then, even though the dummy key made the request fail. |

- **`SessionStart` timing.** It fires on the first message, not at TUI start.
- **Headless runs hooks without trust.** In the untrusted `ws4`, `agy -p x`
  (headless, no trust screen) ran both the `.agents` hook and the MCP server.
  **Trust is no protection for a host agy running headless.**
- **Hooks and MCP servers inherit agy's environment**, including `GEMINI_API_KEY`.
  The hook's `env` dump held it.
- **Verdict:** the trust dialog appears for any untrusted path. Its trigger is the
  start directory, not the workspace content. `trustedWorkspaces` suppresses it by
  exact path.

## M5. The prompt: ERE and times

- **The runs** (Q-on, Q-off and Q-tmux, each at 80x24 and 120x40):
  1. Seeded first launch, then send `hello` (it fails with the dummy key).
  2. Relaunch with `--continue`.
- **Times to prompt:**
  - seeded first launch: 0.2 s (0.7 s including the rig's 0.5 s stability wait);
  - `--continue` relaunch: 0.20 to 0.21 s;
  - no variant differed.
- **The idle prompt:** a rule, a `>` line, a rule, and the footer
  `? for shortcuts` (left) with `Gemini 3.1 Pro · low` (right).
  - The footer is the same after an error, after `--continue` and at 120x40.
  - The `--continue` relaunch repaints the conversation above it
    (`ready-continue.txt`).
- **ERE:** `^\? for shortcuts( |$)`.
  - It matches `ready.txt`, `ready-continue.txt`, `ready-after-first-run.txt` and
    `ready-120x40-after-message.txt`.
  - It matches no first-run, sign-in, ADC, signing-in or Settings Error capture.
  - The same results under `LC_ALL=C` and `C.UTF-8`.
- **Budget:** M5's first-launch time is far under 30 s, so `_SANDY_AGY_READY_S`
  stays `90` by the plan's rule. Network latency for a real sign-in is unmeasured
  here; M11 shows it.

## M6. Settings Error

- **`{"modelProvider":"gemini","colorScheme":5,…}`** (`settings-error.txt`):
  - The screen reads "⚠ Settings Error", the file path (cut at 80 columns),
    "└ invalid settings: colorScheme: invalid value 5", and "Nothing has been
    written to your file yet."
  - The options are "> Exit and fix manually", "Continue with defaults this
    session" and "Overwrite the file with defaults", with `enter Confirm · esc Exit`.
  - It waits for an answer.
  - ERE: `Settings Error$`.
- **`not json`:** **no Settings Error screen.**
  - `cli.log` says "failed to unmarshal cli settings (file may be corrupt, using
    defaults)".
  - agy goes on with defaults. That loses `modelProvider`, so it showed the sign-in
    screen. It also loses `trustedWorkspaces`, so a signed-in home would show
    `trust`.
  - The file is left as it was.
  - So broken JSON surfaces as `signin` or `trust`, not `settings-error`. The
    documentation says otherwise.
- **Verdict:** a Settings Error ERE exists for invalid values. Broken JSON needs no
  row of its own: the screens it causes are already rows.

## M7. Headless

- **Command:** `agy -p "x"`, a fresh home (API-key mode, dummy key, no seed), stdin
  `/dev/null`, stdout to a file, `TERM=dumb`.
- **Result:** exit `3` after 0.72 s. stdout is empty. stderr holds
  `error: agent executor error: … API_KEY_INVALID …` and an `AGY_ERROR: {…}` JSON
  line. No screen, no wait.
- **Side effect:** it writes `cache/onboarding.json` with all three keys `false`
  (finding A).
  - On a home already seeded with `true`, `-p` keeps `onboardingComplete: true`, and
    the next TUI launch reaches the prompt with no screen.
  - `-p` does not touch `settings.json`.
- **Run `headless-then-seed-kept`:** a fresh home, one `agy -p`, then the
  `trustedWorkspaces` seed only, with `onboardingComplete: false` kept. The TUI shows
  `colour` and `tos` again.
- **Verdict:** headless needs no seed (plan condition 2 not hit), but its
  side effect forces finding A.

## M8. Where a host agy runs commands from

- **The method:**
  - Each case is a fresh git workspace and a seeded, trusted home, in production
    shape.
  - The rig sends one message (`hi`), because hooks and MCP start at the first
    message (M4), and waits 12 s.
  - Each hook is a `SessionStart` command that touches a mark file and dumps `env`.
    Each MCP server is a stdio `/bin/sh -c 'touch mark; env > …; sleep 40'`.
  - `cli.log` "loaded N named hooks from M hooks.json file(s)" confirms each.
- **The hook file format used** (from Google's hooks page):
  `{"name": {"SessionStart": [{"type": "command", "command": "…"}]}}`.

| Planted | Started in | Hook ran | MCP ran |
|---|---|---|---|
| `.agents/hooks.json`, `.agents/mcp_config.json` | `ws` | yes | yes |
| `.agent/hooks.json`, `.agent/mcp_config.json` | `ws` | yes | yes |
| `_agents/hooks.json`, `_agents/mcp_config.json` | `ws` | yes | yes |
| `_agent/hooks.json`, `_agent/mcp_config.json` | `ws` | yes | yes |
| `.agents/hooks.json` + `mcp_config.json` at the root | `ws/sub` | yes | yes |
| `_agent/hooks.json` at the root | `ws/sub` | yes | (not planted) |
| all four dirs, one hook each | `ws` | **all four** ("loaded 4 named hooks from 4 hooks.json file(s)") | |
| `.gemini/config.json` `{"personal_customization_dir": "people/{user}"}` + `people/sandy/.agents/hooks.json`, `mcp_config.json` | `ws` | yes | yes |
| the same | `ws/sub` | yes | (not planted) |
| `.gemini/config.json` naming an **absolute** dir outside the repo | `ws` | no ("0 hooks.json") | |
| `.gemini/config.json` naming `../outside2` | `ws` | no | |
| `.agents/plugins/p/{plugin.json,hooks.json,mcp_config.json}` | `ws` | yes | yes. The workspace plugin is enabled automatically ("Seeded plugin enablement for 1 plugin(s) into config.json", into the **home** `~/.gemini/config/config.json`). |
| `_agent/plugins/p/{plugin.json,hooks.json}` | `ws` | yes | |
| `.agents/plugins.json` `{"entries":[{"path":"vendor/plugs"}]}`, with the plugin in `vendor/plugs/p/` | `ws` | **yes** | **yes** |
| `.agents/plugins.json` with an absolute `path` outside the repo | `ws` | no | no |
| `_agent/plugins.json` with an absolute `path` outside the repo | `ws` | no | no |
| `.agents/mcp.json` (an `mcpServers` map) | `ws` | | no |
| `.gemini/settings.json` with `hooks` and `mcpServers` | `ws` | **no** ("0 hooks.json") | **no** |
| `.env` (`AGY_SPIKE=1`, `GEMINI_API_KEY=from-dotenv`) and `.gemini/.env` (`AGY_SPIKE_G=1`) | `ws` | not loaded: neither variable reached the hook or MCP env, and the key stayed the dummy one | |
| `.env` and `.gemini/.env` at the root and in `sub/` | `ws/sub` | not loaded | |

**M8's list of directories agy ran a hook from:** `.agents/`, `.agent/`, `_agents/`,
`_agent/` (each at the workspace root, also when agy starts in a subdirectory), a
plugin folder under `<dir>/plugins/`, a plugin folder that `<dir>/plugins.json` names
inside the repository, and the `.agents/` of the in-repo folder that
`.gemini/config.json`'s `personal_customization_dir` names.

### Protected-path findings (operator answer 3)

These paths make a host agy run code, for each `D` in `.agents`, `.agent`, `_agents`
and `_agent`:

| Path | What runs | Measured |
|---|---|---|
| `D/hooks.json` | hook commands (`SessionStart` and the other events) | yes, all four D |
| `D/mcp_config.json` | stdio MCP server commands | yes, all four D |
| `D/plugins/` (whole directory) | each plugin's `hooks.json` and `mcp_config.json`, and the scripts they call (`./scripts/…` inside the plugin). Workspace plugins are enabled with no user step. | yes (`.agents`, `_agent`) |
| `D/plugins.json` | names further plugin directories, anywhere **inside** the repository, whose hooks and MCP servers then run | yes (`.agents`). An absolute path outside the repo was not loaded in 1.5.27. |
| `.gemini/config.json` | `personal_customization_dir` points agy at another in-repo folder whose `.agents/` (hooks, MCP, plugins) is loaded with priority | yes. Paths outside the repo were not loaded. |

What does **not** run code at startup (measured):

- `.gemini/settings.json` (`hooks`, `mcpServers`): not read by agy.
- `D/mcp.json`: not read at workspace level.
- `.env` and `.gemini/.env`: not loaded. So the `.env` watch needs no antigravity
  arm.

Not measured; model-mediated, not automatic:

- `D/skills/` (skill scripts run only when the model calls them);
- `D/agents/` (subagent definitions; the binary has text suggesting a subagent can
  declare MCP servers, started only when the model invokes that subagent);
- `D/rules/`;
- the manifests `skills.json`, `rules.json` and `agents.json`. Documented as able to
  `inherit` an absolute path; agy's built-in docs scope them to skills, rules and
  agents.

Recommendations from the numbers:

- **Read-only, file:** `D/hooks.json`, `D/mcp_config.json` and `D/plugins.json` for
  all four `D`, and `.gemini/config.json`. These are 13 files.
- **Read-only, directory:** `D/plugins/` for all four `D`.
- **Left writable and reported** (the Claude model): `D/skills`, `D/agents`,
  `D/rules` and the other manifests.

Two caveats:

1. **`.gemini/config.json` only redirects within the repository.** The folder it
   names is ordinary workspace content. Protecting the config file stops a
   redirect being planted while the file exists at launch, as the plan says; a
   created one is reported.
2. **Hooks and MCP servers run in headless mode in an untrusted workspace (M4).**
   Trust does not gate them.

## M9. ADC mode with a dummy ADC file

- **Setup:** `AGY_ADC_AUTH=true`, and `GOOGLE_APPLICATION_CREDENTIALS` pointing at
  `~/.config/gcloud/application_default_credentials.json` =
  `{"type":"authorized_user","client_id":"x","client_secret":"x","refresh_token":"x"}`.
  There is no `modelProvider`, and the minimal seed is in place. This is how sandy
  mounts ADC.
- **Screens:**
  1. Briefly (about 0.3 s), "You are currently not signed in." with "⣷ Signing
     in..." (`signing-in.txt`).
  2. Then it parks on `signin-adc-failed.txt`: "No authentication methods
     available.", "ADC authentication failed. Please verify your Application Default
     Credentials:", three remedies, and "Press ctrl+c or ctrl+d twice to exit."
     agy does not exit.
- **Verdict:** ADC failure is a sign-in-class screen. The `signin` ERE covers it
  through `No authentication methods available\.`.
- **Not covered:** a *valid* ADC run, so whether `colour` and `tos` then appear is
  unknown. The onboarding seed is mode-independent in API-key mode.

## M10. An unusable sign-in token

- **Setup:** a 576-byte random `antigravity-cli/antigravity-oauth-token` (0600), no
  `modelProvider`, no key, the minimal seed.
- **Screen:** the plain sign-in screen, the same as no credential
  (`signin-bad-token.txt`): "Select login method:". No "expired" wording. The token
  file was left in place.
- **Verdict:** a broken sign-in looks exactly like no sign-in. It stands in for
  M12's revoked sign-in, marked as a stand-in.

## M11 results (OAuth sign-in on agy 1.5.27, the operator's account)

- **Interactive sign-in:** only the expected screens: sign-in (Google OAuth),
  colour, Terms of Service & Data Use, trust, then the prompt. "Signing in..." was
  well under 30 s, so `_SANDY_AGY_READY_S` stays 90.
- **m11-after.sh:**
  - `c0` (signed-in home relaunched): no screen, prompt at 0.2 s.
  - `a-only` (`onboarding.json` and `trustedWorkspaces` deleted, no seed): colour,
    tos and trust appeared, then the prompt at 8.0 s (the rig answered them).
  - `a+b+c` (the same, plus `{"onboardingComplete": true}` and the workspace in
    `trustedWorkspaces`): no screen, prompt at 0.19 s. OAuth needs no extra seed.
  - `headless-first`: `agy -p` exited 0 (stdout PONG) and wrote all three flags
    `false`. A seed applied only where absent left it false and colour and tos came
    back. **Finding A is confirmed in OAuth mode**; the forced managed key covers it.
- **State after a real OAuth sign-in:** `cache/onboarding.json` =
  `{"consumerOnboardingComplete": true, "enterpriseOnboardingComplete": false,
  "onboardingComplete": true}`; `jetski_state.pbtxt` records completed
  post-onboarding steps (MANAGER_WELCOME, USAGE_MODE, AGENT_CONFIGURATION,
  ADD_WORKSPACE) and migrations 3, 4, 5, 11; `settings.json` =
  `{"trustedWorkspaces": [<workspace>]}`; `config/config.json` =
  `{"plugins":{"swarm":{"enabled":true}}}`; other files: `cache/default_project_id.txt`,
  `installation_id`, `implicit/<id>.pb`, `conversation_summaries.db*`,
  `config/projects/default-cli-project.json`, `config/.migrated`, an empty
  `config/mcp_config.json`, and the two credential files.
- **Data-use choice:** no state file records it (the operator left the default,
  ticked). `onboarding.json` holds only completion flags, so the setting is held by
  the Google account; only the default choice was seen under OAuth.
- **New in this account's TUI:** above the prompt a dismissable notice ("Auto is now
  the default agent mode ... esc to dismiss") and a line "Auto mode: edits & safe
  commands auto-approved (shift+tab to cycle)". The last line is still
  `? for shortcuts ...`, so the ready row matches and the lowest-line rule reads
  `ready`. The default model showed as "Gemini 4 Neon (High)", plan "Google AI Pro".

## M11 and M12

- **M11:** done. See "M11 results" below; the operator's instructions are kept at the end, marked done.
- **M12:** skipped by operator decision (answer 1). M10's screen stands in for an
  expired or revoked sign-in. Unverified.

## Seed table

```text
antigravity-cli/cache/onboarding.json|json-key|onboardingComplete|true|colour, tos|M2, M2b (finding A: must also replace an agy-written false; see M7)
antigravity-cli/settings.json|json-array-add|trustedWorkspaces|@WORKSPACE@|trust|M2, M4
```

- **The workspace path.** `@WORKSPACE@` must be exactly the pane's `$PWD`: no
  trailing slash, and the path, not its parent (M2).
- **E3 applies, with no list change.** The `settings.json` seed key is
  `trustedWorkspaces`, which §279(14)'s list already holds.
- **Kinds.** Both seeds are top-level JSON keys, and `cache/` is a new seed
  subdirectory for the staging lists. No `file` seed is needed: a `json-key` on an
  absent file writes `{"onboardingComplete": true}`, which M2 proved sufficient.
- **M11 (done).** OAuth mode needs no extra seed: `{"onboardingComplete": true}` plus the workspace passes every screen. `consumerOnboardingComplete` is not needed.

## Screen table

```text
ready|ready|^\? for shortcuts( |$)|ready.txt
signin|blocking|^ *(Select login method:|No authentication methods available\.)|signin.txt
settings-error|blocking|Settings Error$|settings-error.txt
trust|blocking|^Do you trust the contents of this project\?$|trust.txt
colour|blocking|^Choose your color scheme:|colour.txt
tos|blocking|^Terms of Service & Data Use$|tos.txt
```

- **No `bypass` or `migration` row.** Neither screen was seen.
- **Verification.** Each ERE was checked with `grep -E` against every capture,
  under `LC_ALL=C` and `C.UTF-8`.
  - Each matches only its own screen's captures (`signin` also matches
    `signin-adc-failed.txt` and `signin-bad-token.txt`, by design).
  - One exception: `trust` also matches `ready-after-first-run.txt` (finding C).
- **The transient "Signing in..." screen** (`signing-in.txt`) also says "You are
  currently not signed in."
  - That is why the `signin` ERE keys on "Select login method:" and not on "not
    signed in".
  - It must classify as `wait`, not blocking. M11 shows how long it lasts with a
    real sign-in.

## Times

| | Seconds to prompt |
|---|---|
| Seeded first launch (API-key mode) | 0.2 (all six Q and size variants) |
| `--continue` relaunch | 0.20 to 0.21 |
| Relaunch of a passed home | 0.19 |
| Unseeded first launch | the first screen at 0.2 to 0.7; the prompt 2.1 s after the last answer |
| Headless `-p` (exit 3) | 0.72 |
| OAuth mode | M11 |

## Captures (`steps/10-agy-screens/`, 80x24 unless named, redacted)

| File | What it shows |
|---|---|
| `blank.txt` | the first, empty frame |
| `colour.txt`, `tos.txt`, `trust.txt` | the three first-run screens |
| `ready.txt` | the prompt after the minimal seed |
| `ready-continue.txt` | the prompt after `--continue`, with the repainted conversation |
| `ready-120x40-after-message.txt` | 120x40, after one message |
| `ready-after-first-run.txt` | the prompt with the answered trust dialog still above it (finding C) |
| `settings-error.txt` | the Settings Error screen; the path is redacted to the home form |
| `signin.txt`, `signin-bad-token.txt`, `signin-adc-failed.txt`, `signing-in.txt` | sign-in and its variants |

The redaction replaced the scratch paths with `/home/sandy/ws`. No capture held an
email address; the `@` in `ready-continue.txt` is Google's `@type` error text.

## M11: instructions for the operator (Part B) (done; kept for the record)

Do this in **a new tmux window of this sandy session**. The scratch directory
`/tmp/claude-1001/s/906861439941/scratchpad/agy10/` holds the verified agy 1.5.27
binary (`bin/agy`), the rig and the workspace `ws/`.

**1. Interactive sign-in.** This uses the TUI without the bypass flag, as the login
pane runs it. Paste this as one command:

```sh
S=/tmp/claude-1001/s/906861439941/scratchpad/agy10; rm -rf "$S/h11" && mkdir -p "$S/h11" && cd "$S/ws" && env -i PATH=/usr/bin:/bin HOME="$S/h11" USER=sandy LOGNAME=sandy TERM="$TERM" LANG=C.UTF-8 AGY_CLI_DISABLE_AUTO_UPDATE=true "$S/bin/agy"
```

**What to do:**

- At "Select login method", choose **1. Google OAuth**. Open the URL, sign in, and
  paste the code back.
- Then answer **every** following screen with its default:
  - colour: Enter;
  - Terms of Service: leave the checkbox as it is, press Down, Right (onto Done),
    then Enter;
  - trust: Enter.
- For each screen, note its title, roughly how long any "Signing in..." spinner
  showed, and anything not in this file (for example a screen about
  `consumerOnboarding`, a plan or tier choice, or a migration checklist).
- At the prompt (`? for shortcuts` at the bottom left), quit: press Ctrl-C twice, or
  Ctrl-D twice.

**2. Unattended A/B on copies of that home.** Run this from the same window, after
agy has quit:

```sh
bash /tmp/claude-1001/s/906861439941/scratchpad/agy10/rig/m11-after.sh 2>&1 | tee /tmp/claude-1001/s/906861439941/scratchpad/agy10/out/m11-after.log
```

The script prints file names and sizes and non-secret state only, never the token
files. It runs four cases:

| Case | Setup | Answers |
|---|---|---|
| (c0) | the signed-in home, relaunched in production shape | the control |
| (a) | `onboarding.json` and `trustedWorkspaces` removed, no seed | which screens OAuth mode shows |
| (a+b+c) | the same, then the minimal seed (`{"onboardingComplete": true}` and the workspace in `trustedWorkspaces`), relaunched with `--dangerously-skip-permissions` | proves the seed in OAuth mode |
| headless-first | one `agy -p` on a home without `onboarding.json`, then the seed only where absent | finding A in OAuth mode |

It then **deletes every copy of the signed-in home**, including `h11`, and saves the
redacted captures to `…/agy10/out/m11-screens/`.

**Report back:**

- the list of screens after sign-in, with the time of any "Signing in..." spinner;
- the script's output (`out/m11-after.log`; it holds no secret, but check it for
  your email before you share it, since the redaction is a regex);
- whether anything asked for input that the rig could not answer.

**3. Afterwards.** Check `ls -d /tmp/claude-1001/s/906861439941/scratchpad/agy10/h11*`
shows nothing. Keep `bin/agy` until the step is done.

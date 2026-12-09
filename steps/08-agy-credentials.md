# Step 08: Antigravity: credentials, `--login`, and refusal when there is none (#611)

Part of #611 and #610. Nothing here closes an issue (PLAN.md, "Which step closes
which issue": steps 06 to 11 say `Part of`). Suggested commit subject:

    step 08: Antigravity: credentials, --login, and refusal when there is none (#611)

The body ends `Part of #611.` and `Part of #610.` and carries no closing keyword.

**The step can be planned as briefed.** It changes no row of the PLAN.md Decisions
table, no compatibility rule and no record under `decisions/`. `SANDY_VERSION` is
not touched (D5). `schema_version` stays `4`: one config key and one `cli_flags`
description change, both additive. `SANDY_SANDBOX_MIN_COMPAT` stays `2.0.0`.

## Before implementing: one question for the operator, and four test edits to approve

**Question (a security invariant's reading; planned for the recommendation).**
CLAUDE.md: "At most one credential per agent reaches the container." Under
`SANDY_ANTIGRAVITY_AUTH=api_key` or `adc`, the sandbox's own sign-in
(`antigravity/gemini/antigravity-cli/antigravity-oauth-token`) is still in the
mounted `~/.gemini`. Sandy cannot leave it out without leaving out agy's whole home.
The spike measured (D13, Q4) that `modelProvider: "gemini"` and `AGY_ADC_AUTH=true`
each win over a sign-in in the home, so agy does not use it. The brief accepts this
("under `api_key` or `adc` a login file in the home is not what agy uses (proved by
the spike's answer, not assumed)").

| Option | What | Cost |
|---|---|---|
| **A (recommended, planned)** | Leave the sign-in in the home. Sandy passes exactly one credential (env, mounts, `modelProvider`), and the spike proves the selected mode wins. | The file stays readable inside the container, as it already is under `oauth`. It is this sandbox's own sign-in, made in this sandbox. |
| B | Also overlay `$SANDY_HOME/.empty-ro-file` read-only on the token under `api_key`/`adc`, as Codex hides its login under `api_key`. | Nobody has measured what agy does with an empty, read-only token file. It could fail at start, which would leave a daemon inert. That would need a host run before the step could ship. |

**Existing tests that must change** (the brief does not name them; each is a direct
consequence of this step, and none is loosened):

1. **§278 `_s278_launch`.** Every copy launch of `antigravity` in §278 is non-TTY
   and has no Antigravity credential, so after this step every one of them is
   refused by `_sandy_refuse_no_credential`. The edit: before each copy launch,
   `_s278_launch` writes `{}` to `$_A6_DIR/<CASE>/.config/gcloud/application_default_credentials.json`
   (that case's `$HOME`). `auto` then selects ADC, which writes nothing into the
   home. All of §278's mount, manifest and refusal assertions stay valid as
   written (checked in Findings).
2. **§278(8b).** It plants a link at `antigravity-cli/settings.json` and asserts
   that the link survives a relaunch. This step removes a link at exactly that path
   (the one file sandy now manages there). The edit moves the planted link to
   `antigravity-cli/installation_id`. The check's purpose (a link planted inside
   the home is never followed) is unchanged, and §279 adds the new property for
   `settings.json`.
3. **§277(22).** It asserts `--login antigravity: not available yet`. That route
   now exists. The edit asserts what `sandy --login antigravity </dev/null` now
   does: rc 1, `interactive terminal`, and neither `unknown agent` nor
   `not available yet`.
4. **§240(12).** Its mutation `sed` matches the exact line
   `        SANDY_CLAUDE_AUTH|SANDY_GEMINI_AUTH|SANDY_CODEX_AUTH|SANDY_OPENCODE_AUTH|SANDY_GROK_AUTH)`.
   This step appends `|SANDY_ANTIGRAVITY_AUTH` to that arm. The edit extends the
   `sed` pattern by the same token. The check still requires two mutated arms.

**Choices this plan makes that the operator may overrule** (none changes a
decision):

1. **`modelProvider` lives in agy's own `~/.gemini/antigravity-cli/settings.json`**
   (D11's wording), managed on every launch:
   - it is set under `api_key`;
   - it is removed under every other mode, so a value left by an earlier `api_key`
     launch, or planted by the agent, can never quietly move a later session onto
     the key;
   - the write is staged (§190).

   The alternative is agy's `--settings` flag, which the spike also measured. It
   would put the mode in step 09's command. It still could not remove a value
   planted in the file, because the value agy uses for its sign-in provider was
   never measured.
2. **On a host with neither node nor jq, a file that holds `"modelProvider"` and
   must lose it refuses the launch** (all launch kinds), naming the file and the
   fix. The awk writer (`_sandy_json_set_top`) can set a key but not delete one.
   This is rare: it needs an earlier `api_key` launch, or a planted value, on such
   a host.
3. **`api_key` with no `GEMINI_API_KEY` falls back with a warning.** It falls back
   to the mode the host config or environment chose when that is `oauth` or `adc`,
   and to `auto` otherwise. This is the rule `SANDY_CLAUDE_AUTH` has had since
   2.9.0. It applies because a workspace may set `api_key` with no approval.
4. **`sandy --login antigravity` has only the one-shot route.** When a sandy
   container already runs for the workspace, it is refused with "stop it first".
   A live session may be in `api_key` or `adc` mode, where an `--exec`'d `agy`
   would never show its sign-in, or it may be a `gemini` session, whose `~/.gemini`
   is Gemini CLI's.
5. **Step 06's "not complete yet" refusal stays.** Step 09 is needed to launch:
   there is no `agy` command for a normal pane until `build_antigravity_cmd`
   exists. The refusal therefore also covers the login session that
   `sandy --login antigravity` starts. Its message is reworded, and its test needle
   is unchanged. Everything this step adds is proved on a copy of `sandy` without
   that block, as in step 07.

## 1. Outcome

- **`load_antigravity_credentials`** chooses exactly one Antigravity credential and
  makes it the only one sandy passes:
  - **Order.** Under `auto`: the sandbox's own sign-in
    (`$SANDBOX_DIR/antigravity/gemini/antigravity-cli/antigravity-oauth-token`, a
    non-empty regular file reached through no link), then `GEMINI_API_KEY`, then
    the host's Google ADC file (`~/.config/gcloud/application_default_credentials.json`).
  - **Forcing.** `SANDY_ANTIGRAVITY_AUTH=oauth|api_key|adc` forces one.
  - **What each passes:**

    | Selected | What sandy passes |
    |---|---|
    | `api_key` | the key, through the 0600 env-file, and `"modelProvider": "gemini"` in agy's settings |
    | `adc` | the ADC file, mounted read-only, plus `GOOGLE_APPLICATION_CREDENTIALS` and `AGY_ADC_AUTH=true` |
    | `oauth` | nothing: agy uses the sign-in in its home |

    Every mode other than `api_key` also removes `modelProvider` from agy's settings.
  - **Invalid values.** An invalid value warns, naming the key and the four valid
    values, and behaves as `auto`.
- **`SANDY_ANTIGRAVITY_AUTH` is a new passive key** (`enum:auto,oauth,api_key,adc`,
  default `auto`, since 2.13.0, `experimental`). It is ordered like
  `SANDY_CODEX_AUTH`: from a workspace `.sandy/config`, `api_key` and the value the
  environment or host config resolved are free, and anything else goes through the
  approval prompt (non-terminal launches drop it).
- **No credential.** With none, a `--start`, headless (`-p`, antigravity first) or
  non-terminal launch refuses through `_sandy_refuse_no_credential`, naming
  `sandy --login antigravity` and the path it looked at (`.fatal` marker; the
  `--start` client exits 6). On a terminal it starts with a warning, and agy shows
  its sign-in.
- **`sandy --login antigravity`** re-executes the normal launch as a one-shot login
  session (`SANDY_LOGIN_AGENT=antigravity`):
  - **What it passes.** It passes no credential and removes `modelProvider`.
  - **Its pane.** The pane runs `agy`, whose first screen is its sign-in, then
    reports whether a sign-in was saved.
  - **Still refused.** Like every antigravity launch, it is still refused by step
    06's block until step 09 lands.
- **Docs and generated files.** SPEC (Supported Agents, Config Tiers, §11, C, E.13b,
  E.16), `docs/guide/configuration.md`, `--help`, `cli_flags`, SPEC_INTROSPECTION's
  2.13.0 log, and the regenerated tier lists and tables move with the code.
  `user-setup.sh` changes, so every agent image rebuilds once.

## 2. Findings

Read or run on branch `step-08-agy-credentials` at `eab3da6` (`SANDY_VERSION`
`2.13.0-dev`). Line numbers drift; search by the quoted text. Scratch:
`/tmp/claude-1001/s/906861439941/scratchpad/step08/`.

### What the spike measured (D13) and how it is used

From `steps/antigravity-spike-report.md`. There is no `agy` binary on this machine
and no network, so none of this was re-run here.

- **Where the sign-in lives.** With no D-Bus, agy keeps its sign-in in
  `~/.gemini/antigravity-cli/antigravity-oauth-token` (576 bytes, 0600), plus
  `~/.config/antigravity/credential-user-scope`. Step 07 mounts both homes.
  - **The probe** tests the token file only. Nothing measured whether the scope
    file is needed (unverified).
- **How the sign-in happens.** agy has **no `login` subcommand** (its subcommands
  are `acp`, `agent(s)`, `changelog`, `conversations`, `install`, `mcp`,
  `mic-serve`, `models`, `plugin(s)`, `remote-control`, `update` and `usage`).
  - **The flow.** It is the TUI's first screen: paste-the-code OAuth (redirect
    `https://antigravity.google/oauth-callback`), with no listening port, so it
    works in a container. The operator signed in this way in a tmux window of a
    sandy sandbox.
  - **So the login pane runs plain `agy`.** Then the color-choice screen, then the
    prompt. How to exit agy was not recorded (unverified).
- **What wins.** With a sign-in present:
  - `settings.json` `modelProvider: "gemini"` plus a key gives API-key mode (exit 3
    with an invalid key);
  - `--settings '{"modelProvider":"gemini"}'` does the same;
  - `GEMINI_API_KEY` **without** `modelProvider` is ignored, and the sign-in is used;
  - `AGY_ADC_AUTH=true` beats the sign-in and, with no ADC, fails at once (exit 1,
    `Error: authentication required. Run 'agy' to log in.`).

  So: (a) the forwarded key is used only together with `modelProvider`; (b) a stale
  or planted `modelProvider` would move a non-`api_key` session onto the key when
  the key is in the environment (the opencode combo), or break it when it is not.
  Hence sandy forces the value on every launch.
- **No credential.** Headless, agy prints a login URL, waits **60 s** on stdin
  (`/dev/null` included), and then exits 1. Sandy must decide before agy starts.
- **Not measured.** Real ADC or Vertex, token refresh or expiry, the default value
  of `modelProvider`, and agy's reaction to an empty or read-only token file.

### How the existing agents do this (matched here)

- **`load_codex_credentials`** (~26212):
  - it removes a planted link at its managed file, with a warning;
  - a `SANDY_LOGIN_AGENT=codex` session returns early: no key, no seed, never
    refused;
  - modes are tried in order;
  - it ends in `_sandy_refuse_no_credential codex Codex "<reason>"` and then a
    `warn`.

  Codex's forwarding block (~28849) withholds `OPENAI_API_KEY` under `oauth`, except
  beside opencode, with one info line each way. The opencode block (~28876)
  forwards `GEMINI_API_KEY` when `! _sandy_agent_has gemini`: in an
  `antigravity,opencode` combo it would forward it a second time unless it also
  skips `antigravity`.
- **`load_gemini_credentials`** (~26100):
  - the ADC probe is `-f "$HOME/.config/gcloud/application_default_credentials.json"`;
  - the mount (~27138) is `-v <host file>:/home/sandy/.config/gcloud/application_default_credentials.json:ro`
    plus `-e GOOGLE_APPLICATION_CREDENTIALS=<that path>`;
  - a pinned mode whose file is missing calls `_sandy_refuse_no_credential` and
    then warns.
- **`_sandy_refuse_no_credential AGENT LABEL REASON`** (~690) refuses for the
  supervisor, for a headless run whose first agent is AGENT, or for stdin that is
  not a terminal. It prints `[sandy] ERROR: <reason> Refusing to start <label>: …`,
  writes `.fatal` and exits 1. Otherwise it returns 0.
- **The ordered gate.** `_sandy_passive_value_privileged` (~296) has the arm
  `SANDY_CLAUDE_AUTH|…|SANDY_GROK_AUTH)`: `api_key` is free, the baseline (default
  `auto`) is free, anything else is gated.
  - **The baseline snapshot** is
    `for _base_k in SANDY_AGENT SANDY_CLAUDE_AUTH … SANDY_GROK_AUTH SANDY_PIDS_LIMIT`
    in `_load_sandy_config` (~19209).
  - **`--validate-config`** uses `_sandy_privileged_baseline` (generic).
  - **Values are not checked** against the enum anywhere (not by
    `--validate-config` either), so the launch must check.
- **Claude's `api_key`-with-no-key fallback** (~26421) reads
  `_SANDY_PASSIVE_BASE_SANDY_CLAUDE_AUTH`.
- **The `--login` dispatcher** (~12935):
  - `case "$_lg_agent"` has an `antigravity)` arm that errors today;
  - the TTY check is `[ ! -t 0 ] || [ ! -t 1 ]` (`--dry-run` is exempt);
  - the live lookup is `docker ps` by label, then by name;
  - the one-shot route is `SANDY_LOGIN_AGENT=codex exec "$0" --agent codex --workspace "$_lg_wd"`.

  The carrier validation (~13748, `codex) ;;`) refuses `-p`, `--start`, the
  supervisor, `--remote` and `--provision`. The resolver check (~20389) requires
  `SANDY_AGENT == SANDY_LOGIN_AGENT`, and comes **after** step 06's incomplete block
  (~20379).
- **The container side.** `build_codex_cmd` (~16518) emits its login pane first:
  `codex login --device-auth; _rc=$?; … read -p ''`. `_sandy_build_agent_cmd`
  (~16807) has no `antigravity` arm: with step 06's block removed, a launch would
  run an **empty** `AGENT_CMD`. That is why the block must stay until step 09.
- **The staging protocol (#400).** `_sandy_stage_begin`/`_sandy_stage_commit`
  (~1071), and three lists:
  - the host leftover sweep (`rm -rf "$SANDBOX_DIR/launch" …`, ~23210);
  - `_sandy_launch_apply_staged` (~1117);
  - `user-setup.sh`'s rename loop (~15192, in the `generate_user_setup` heredoc).

  None covers `antigravity/gemini/antigravity-cli/`. §190(13) and §190(9) grep only
  the first line of the sweep and the `.claude` part of the loop, so appending is
  safe.
- **`_sandy_json_set_top`** (~1155) sets top-level keys with no tool, and cannot
  delete one.

### Probes run here

- **`_sandy_json_set_top`** (extracted) on agy-shaped files:
  - `{"trustedWorkspaces": ["/home/sandy/dev/sandy"]}` with `modelProvider="gemini"`
    gives `{"modelProvider": "gemini","trustedWorkspaces": [...]}`, rc 0;
  - `{"modelProvider": "other", "x": {"modelProvider": "n"}}` gives
    `OVERRIDE modelProvider` on stderr, replaces only the top-level value, and
    leaves the nested one, rc 0.

  So for the no-tool branch: an output byte-identical to the input means the key
  is present with that value; an `OVERRIDE` line means it is present with another
  string; anything else means it was inserted (absent).
- **jq 1.7:** `del(.modelProvider)` keeps the other keys.
  `{"x":{"modelProvider":1}} | has("modelProvider")` is `false` (top level only).
- **Tools here:** node v24.23.0 and jq 1.7 are on this machine, so all three
  writer branches can be tested here (with `_path_farm` hiding node and/or jq, as
  §272 does).
- **The A6 docker stub** prints nothing for `docker image inspect -f …sandy.launch_staging…`.
  - So every stubbed launch takes the **host-side staging fallback** (~29290,
    `_sandy_launch_apply_staged` plus the warning `image … predates the
    host-to-container handoff`).
  - Launch-level tests therefore see the **final** `settings.json`. That staging
    happens at all is proved by a unit test of the writer (section 6).
- **Ordering:** `--build-only` exits at `info "Build complete. Exiting (--build-only)."`
  (~22618), before credential loading (~26380). Step 07's directory creation
  (~23446) and the launch id (~23205) come before it too.
- **Checks whose source the ADC mount does not touch:**
  - `_sandy_check_file_mount_targets` (#646, ~29462) judges only binds inside a
    sandbox-home mount;
  - `_sandy_protected_hash_snapshot` (~2967) hashes only `:ro` mounts under the
    workspace or gitdir.

  The ADC mount's destination is on the tmpfs home, so neither check sees it. This
  is the same as Gemini's ADC mount.
- **What breaks in existing sections, and why:**
  - **§278:** its copy launches pass no Antigravity credential and run with
    `</dev/null`, so `[ ! -t 0 ]` makes them unattended.
  - **§278 under the ADC edit:** (1b) asserts no mount destination *under*
    `~/.gemini` or `~/.config/antigravity`; the ADC destination is
    `~/.config/gcloud/…`, so it passes. (1c) asserts no source under `$SB/gemini`;
    the ADC source is `$HOME/.config/…`. (2) runs the extracted mount block under
    `env -i` and checks only `/SB/*` sources; the new block uses
    `${ANTIGRAVITY_ADC_MOUNT:-}`. (7) and (8a): ADC mode writes nothing into the
    home, and once (8a) plants a token, `auto` picks the sign-in, which writes
    nothing either.
  - **§277(22)** asserts the old `--login` message.
  - **§277(10)** counts `^_SANDY_AGY_` inside `# BEGIN agy release source`.
    New constants must stay outside that block and should not use that prefix.
  - **§240(12)** pins the auth arm's exact line.
  - **§116** extracts `load_codex_credentials` only (unaffected).

### Could not be checked here

Each of these goes to step 12's harness or the operator's Mac run:

- **A real agy:**
  - that a sign-in made in the login pane lands in the token file;
  - that `modelProvider` in a settings file that also holds `trustedWorkspaces`
    still selects the key;
  - a real ADC file with `AGY_ADC_AUTH=true` (it may also need a project:
    `GOOGLE_CLOUD_PROJECT` is not forwarded, see Out of scope);
  - how to exit agy;
  - what agy does with an expired or revoked sign-in in a daemon (probably its
    sign-in screen: an inert session that sandy cannot detect from the opaque token).
- **The container rename** of the staged file in a real container.
- **macOS:** the new host code uses builtins, `rm`, `mkdir`, `mv`, `chmod`, `cat`,
  `cmp`, node/jq/awk and `grep -q`. Nothing GNU-only.

### Dead ends to avoid

- **Removing step 06's block:** `_sandy_build_agent_cmd` would hand the pane an
  empty command.
- **Putting the new constants inside `# BEGIN agy release source`** (breaks §277(10)).
- **`mkdir -p "$SANDBOX_DIR/antigravity/gemini/antigravity-cli"`:** it follows a
  link at `antigravity-cli`. Remove the link first, then use a single `mkdir --`.
- **Reading or editing `settings.json` through a link,** or with `[ -f ]` alone
  (it follows links).
- **Deciding the credential in the container:** the refusal must happen before
  `docker run`.
- **Forwarding `GEMINI_API_KEY` from both the antigravity and the opencode blocks.**
- **Echoing an invalid `SANDY_ANTIGRAVITY_AUTH` value raw:** print it only when it
  matches `^[A-Za-z0-9._-]{1,40}$`.
- **`grep … | head` under pipefail** (GREPM): use `grep -q` or `grep -m1`.

## 3. Files

| File | Change |
|---|---|
| `sandy` | (a) `SANDY_PASSIVE_KEYS`: `SANDY_ANTIGRAVITY_AUTH` after `SANDY_GROK_AUTH`. (b) `_sandy_key_metadata`: the new row (section 4); the `GEMINI_API_KEY` row's description gains the Antigravity use. (c) `_sandy_passive_value_privileged`: `|SANDY_ANTIGRAVITY_AUTH` appended to the ordered auth arm. (d) `_load_sandy_config`'s baseline list gains `SANDY_ANTIGRAVITY_AUTH`. (e) New helpers `_sandy_agy_unlink_planted`, `_sandy_agy_settings_sync`, and `load_antigravity_credentials`, after `load_mirror_credentials`, with constants `_SANDY_ANTIGRAVITY_TOKEN_REL` and `_SANDY_ANTIGRAVITY_SETTINGS_REL` beside them. (f) The call `if _sandy_agent_has antigravity; then load_antigravity_credentials; fi` after the mirror call (~26405). (g) A forwarding block after the codex block (~28873), and the opencode block's `GEMINI_API_KEY` condition. (h) The ADC mount lines inside the existing `if _sandy_agent_has antigravity` mount block (~27174). (i) Staging lists: the host sweep (~23210) and `_sandy_launch_apply_staged` (~1121) gain `antigravity/gemini/antigravity-cli/*.sandy-launch.*`. (j) The `--login` dispatcher: the antigravity route. (k) The carrier validation (~13748) accepts `antigravity`. (l) In the `generate_user_setup` heredoc: the rename loop gains `"$HOME"/.gemini/antigravity-cli/*.sandy-launch."$SANDY_LAUNCH_ID"`; a new `build_antigravity_cmd` (login pane plus a refusing fallback) after `build_gemini_cmd`; an `antigravity)` arm in `_sandy_build_agent_cmd`'s dispatch case. (m) Step 06's block: the message and comment reworded (needle kept). (n) `--help`: the `SANDY_AGENT` env entry, the `GEMINI_API_KEY` env entry, and the `--login` entry. (o) `cli_flags` `--login` description. |
| `templates/user-setup.sh.tmpl` | Regenerated with `test/regen-template.sh` (never hand-edited). |
| `CLAUDE.md` | Only the `AUTOGEN:passive-key-list` block, rewritten by `test/regen-config-docs.sh`. |
| `SPECIFICATION.md` | The autogen tables, via `regen-config-docs.sh`. By hand: (1) the Supported Agents `antigravity` row (~18); (2) §1 usage block (~69): `sandy --login antigravity`; (3) Config Tiers "ordered" paragraph (~168): seven keys, naming `SANDY_ANTIGRAVITY_AUTH`; (4) §11: a new `### Antigravity Credentials` after "Grok Credentials", and the callers list of "No credential where nobody can sign in" (~1293); (5) a new Appendix C entry, `C.7d Antigravity antigravity-cli/settings.json (modelProvider, managed)`; (6) the §4/C staging text (~784 and ~2593) naming the new staged directory; (7) E.13b: the antigravity route; (8) E.16: "Antigravity-specific env" and "Antigravity-specific mounts" blocks; (9) the `SANDY_LOGIN_AGENT` row of the pane-command table (~1418). |
| `SPEC_INTROSPECTION.md` | The `2.13.0 (#611)` log item gains: the key `SANDY_ANTIGRAVITY_AUTH` (additive), and the `--login` `cli_flags` description naming antigravity. `schema_version` stays `4`. |
| `docs/guide/configuration.md` | A `SANDY_ANTIGRAVITY_AUTH` row after `SANDY_GROK_AUTH`'s (§119). The `GEMINI_API_KEY` row: also Antigravity's key under `auto`/`api_key`. |
| `test/run-tests.sh` | New **§279** after §278, before `# BEGIN SUMMARY`. The four approved edits: §278 `_s278_launch` and (8b), §277(22), §240(12). |

`docs/guide/agents.md`, `docs/guide/daemon.md` and README are left to step 12 (the
agent is not launchable yet).

## 4. Interfaces

### Config key

```
SANDY_ANTIGRAVITY_AUTH|enum:auto,oauth,api_key,adc|auto||2.13.0|experimental|Antigravity CLI credential selection (#611). auto: the sign-in saved in this sandbox (sandy --login antigravity), then GEMINI_API_KEY, then the host Google ADC file (~/.config/gcloud/application_default_credentials.json); exactly one is passed. oauth, api_key and adc force one. api_key forwards GEMINI_API_KEY through the private env-file and sets "modelProvider": "gemini" in agy's ~/.gemini/antigravity-cli/settings.json (agy ignores the key without it); every other mode removes that setting. adc mounts the ADC file read-only and sets AGY_ADC_AUTH=true. api_key with no key falls back to the host-chosen oauth or adc, else auto. An unknown value warns and acts as auto. Ordered tier: from a workspace .sandy/config, api_key and the value the environment or host config resolved (default auto) are passive-safe; any other value is approval-gated, because it brings in an account credential the host did not choose.
```

Tier: passive (in `SANDY_PASSIVE_KEYS`), ordered by value. Then run
`test/regen-config-docs.sh`.

### Constants and helpers (host side, near `load_mirror_credentials`)

```bash
_SANDY_ANTIGRAVITY_TOKEN_REL="antigravity-cli/antigravity-oauth-token"   # under $SANDBOX_DIR/antigravity/gemini
_SANDY_ANTIGRAVITY_SETTINGS_REL="antigravity-cli/settings.json"

# Removes a symbolic link at antigravity/gemini/antigravity-cli and at its
# settings.json (the one file sandy manages there), one warn each. Never removes
# anything else. Returns 0.
_sandy_agy_unlink_planted()

# _sandy_agy_settings_sync WANT   (WANT = gemini | none)
# Makes the top-level "modelProvider" of antigravity-cli/settings.json "gemini"
# (WANT=gemini) or absent (WANT=none), through the staged copy
# (_sandy_stage_begin/_commit). 0 = done or nothing to do; 1 = refused (one ERROR
# line printed; the caller writes .fatal and exits 1).
_sandy_agy_settings_sync()

# Sets ANTIGRAVITY_SELECTED_AUTH (oauth | api_key | adc | "") and
# ANTIGRAVITY_ADC_MOUNT (host path or ""). May exit 1 (refusal).
load_antigravity_credentials()
```

Globals `ANTIGRAVITY_SELECTED_AUTH=""` and `ANTIGRAVITY_ADC_MOUNT=""` are
initialised beside `GEMINI_ADC_MOUNT=""` (~26079).

### `load_antigravity_credentials`, in order

1. **Validate the mode.** `mode="${SANDY_ANTIGRAVITY_AUTH:-auto}"`. Unless it is
   `auto|oauth|api_key|adc`:
   `warn "SANDY_ANTIGRAVITY_AUTH=<v> is not one of auto, oauth, api_key, adc; using auto."`.
   `<v>` is the value only if it matches `^[A-Za-z0-9._-]{1,40}$`, else
   `(value not shown)`. Then `mode=auto`.
2. **`api_key` with no key.** If `mode=api_key` and `GEMINI_API_KEY` is empty:
   - when `_SANDY_PASSIVE_BASE_SANDY_ANTIGRAVITY_AUTH` is `oauth` or `adc`:
     `warn "SANDY_ANTIGRAVITY_AUTH=api_key but GEMINI_API_KEY is not set; using '<base>', the mode your host config or environment chose."`
     and `mode=<base>`;
   - otherwise: `warn "SANDY_ANTIGRAVITY_AUTH=api_key but GEMINI_API_KEY is not set; using auto."`
     and `mode=auto`.
3. **`_sandy_agy_unlink_planted`.**
4. **The sign-in.** `has_login=1` when
   `! _sandy_path_symlink_component "$SANDBOX_DIR/antigravity/gemini" "$tok" >/dev/null`
   and `[ -f "$tok" ] && [ -s "$tok" ]`. A link on the path gets one warn
   (`… is a symbolic link; it is not counted as a sign-in`), and `has_login=0`.
5. **A login session.** If `SANDY_LOGIN_AGENT=antigravity`:
   - info: `Antigravity sign-in session: no credential is passed (GEMINI_API_KEY and ADC are withheld); agy shows its sign-in.`
   - if `has_login=1`, also info: `This sandbox already holds an Antigravity sign-in (<tok>); agy will start signed in. To sign in again, remove that file first.`
   - if `SANDY_ANTIGRAVITY_AUTH` was set to something other than `oauth`, also info
     that the session ignores it;
   - `_sandy_agy_settings_sync none || { _sandy_daemon_fatal; exit 1; }`;
   - return (`ANTIGRAVITY_SELECTED_AUTH=""`). **Never refused.**
6. **Select.**

   | mode | rule |
   |---|---|
   | `auto` | `has_login` → `oauth`; else key → `api_key`; else ADC file → `adc` |
   | `oauth` | `has_login` → `oauth` |
   | `api_key` | key → `api_key` (step 2 guarantees the key) |
   | `adc` | ADC file → `adc` |

   For `adc`, set `ANTIGRAVITY_ADC_MOUNT="$HOME/.config/gcloud/application_default_credentials.json"`
   when `[ -f ]`.
7. **Lines.** No line names a value, only sources.
   - `oauth`: info `Using the Antigravity sign-in saved in this sandbox (antigravity/gemini/<TOKEN_REL>)`.
   - `api_key`: info `Using GEMINI_API_KEY for Antigravity (modelProvider "gemini" in its settings; the key goes through the private env-file)`.
     If `has_login`, also info that the sandbox's sign-in stays in its home but agy
     does not use it while `modelProvider` is `gemini`.
   - `adc`: info `Using Google Application Default Credentials for Antigravity (read-only mount, AGY_ADC_AUTH=true)`.
   - `auto` resolved to `oauth` with the key set: `warn "GEMINI_API_KEY is set, but Antigravity uses this sandbox's sign-in, which comes first under SANDY_ANTIGRAVITY_AUTH=auto; agy does not get the key. Set SANDY_ANTIGRAVITY_AUTH=api_key to use the key, or =oauth to silence this."`
   - forced `oauth` or `adc` with the key set: one info line saying the key is
     withheld from Antigravity. The opencode exception is the forwarding block's
     line, not this one.
8. **Nothing selected.**
   - **reason:** for `auto`: `no Antigravity credential: run 'sandy --login antigravity' on a terminal (the sign-in is saved in this sandbox; looked for <SANDBOX_DIR>/antigravity/gemini/<TOKEN_REL>), set GEMINI_API_KEY, or run 'gcloud auth application-default login' on the host.`
     For `oauth`: `SANDY_ANTIGRAVITY_AUTH=oauth but this sandbox holds no Antigravity sign-in (<path>): run 'sandy --login antigravity' on a terminal. GEMINI_API_KEY and ADC are not used in this mode.`
     For `adc`: `SANDY_ANTIGRAVITY_AUTH=adc but there is no host ~/.config/gcloud/application_default_credentials.json: run 'gcloud auth application-default login' on the host. The sandbox sign-in and GEMINI_API_KEY are not passed in this mode.`
   - `_sandy_refuse_no_credential antigravity Antigravity "<reason>"` (exits when
     unattended);
   - then `warn` the attended form: the same cause, plus `agy will show its sign-in; the sign-in is saved in this sandbox.` For `adc` the text is instead `agy gets no ADC this launch; it uses this sandbox's sign-in if it has one, or shows its sign-in.`
9. **Settings.** `_sandy_agy_settings_sync gemini` when `api_key`, else
   `_sandy_agy_settings_sync none`; `|| { _sandy_daemon_fatal; exit 1; }`. This
   comes after the refusal, so a refused launch writes nothing.

### `_sandy_agy_settings_sync WANT`

`H=$SANDBOX_DIR/antigravity/gemini`, `D=$H/antigravity-cli`, `T=$D/settings.json`.

- **`WANT=none`, fast path:** if `T` does not exist, or is not a regular file, or
  `! grep -q modelProvider "$T"`, return 0. This needs no tool.
- **The directory.** If `D` is absent and `WANT=gemini`: `mkdir -- "$D"` (its parent
  exists, from step 07). If `D` is not a directory and `WANT=gemini`: refuse.
- **The target.** If `T` exists and is not a regular file and `WANT=gemini`: refuse.
- **Staging.** `W="$(_sandy_stage_begin "$T")"` (copies `T` when it is a regular
  file). The new content goes to `W.sandy-tmp.$$`, created with `set -C`, then
  `mv -f` onto `W`, then `chmod 600 "$W"`.
  - **node:** parse `W` (when non-empty). Not an object: exit 3. Already in the
    wanted state: exit 4, meaning nothing to write. Otherwise set or `delete`.
  - **else jq:** `type=="object"`; `.modelProvider = "gemini"` or `del(.modelProvider)`.
  - **else no tool:**
    - `WANT=gemini`: `T` absent or empty gives `{"modelProvider":"gemini"}\n`;
      otherwise `_sandy_json_set_top "$W" 'modelProvider="gemini"'`.
    - `WANT=none`: run the same `_sandy_json_set_top` into a scratch file. Output
      identical to the input, or an `OVERRIDE modelProvider` line on stderr, means
      the key is at the top level. Then **refuse** (it cannot be removed without
      node or jq). Inserted means it is only nested: return 0. rc 2 means it cannot
      tell: refuse.
- **Commit.** `_sandy_stage_commit "$T"` (drops `W` when identical).
- **Refusal text:** `[sandy] ERROR: antigravity/gemini/antigravity-cli/settings.json <cause>; sandy sets or removes its "modelProvider" so that agy uses exactly the credential sandy selected (SANDY_ANTIGRAVITY_AUTH). <fix>. Nothing was started.` The causes and fixes:
  - `is not a JSON object` → `Fix or remove the file`;
  - `holds "modelProvider" and cannot be edited without node or jq on the host` → `Install node or jq, or delete the "modelProvider" entry from <full path>`;
  - `is not a regular file` → `Remove it`.

  It returns 1. Every write through `_sandy_write_atomic`'s shape. Never `>` onto
  `T`.

### `_sandy_agy_unlink_planted`

For `p` in `$H/antigravity-cli`, then `$H/antigravity-cli/settings.json`: if
`[ -L "$p" ]`, `rm -f -- "$p"` and
`warn "Removed a symbolic link at antigravity/gemini/<rel>: sandy manages modelProvider in antigravity-cli/settings.json and never reads or writes through a link planted in the agent-writable ~/.gemini."`

### Forwarding (after the codex block)

```bash
if _sandy_agent_has antigravity; then
    if [ "${ANTIGRAVITY_SELECTED_AUTH:-}" = api_key ]; then
        _sandy_add_secret_env GEMINI_API_KEY "$GEMINI_API_KEY"
    elif [ -n "${GEMINI_API_KEY:-}" ] && _sandy_agent_has opencode; then
        _sandy_add_secret_env GEMINI_API_KEY "$GEMINI_API_KEY"
        info "GEMINI_API_KEY reaches the container because opencode is in this combo and reads it from the environment; Antigravity does not use it (no modelProvider)."
    fi
    if [ "${SANDY_LOGIN_AGENT:-}" = antigravity ]; then
        RUN_FLAGS+=(-e "SANDY_LOGIN_AGENT=antigravity")
    fi
fi
```

The opencode block's condition becomes
`if ! _sandy_agent_has gemini && ! _sandy_agent_has antigravity && [ -n "${GEMINI_API_KEY:-}" ]; then`.

### Mounts (inside the existing antigravity mount block, after the two homes)

```bash
    if [ -n "${ANTIGRAVITY_ADC_MOUNT:-}" ]; then
        RUN_FLAGS+=(-v "$ANTIGRAVITY_ADC_MOUNT:/home/sandy/.config/gcloud/application_default_credentials.json:ro")
        RUN_FLAGS+=(-e "GOOGLE_APPLICATION_CREDENTIALS=/home/sandy/.config/gcloud/application_default_credentials.json")
        RUN_FLAGS+=(-e "AGY_ADC_AUTH=true")
    fi
```

### `sandy --login antigravity`

- **Dispatcher arm.** `antigravity)` is accepted. The unknown-agent error reads
  `(supported: codex, antigravity)`. The no-TTY message becomes
  `--login needs an interactive terminal (the sign-in shows a URL, and a code to enter or paste).`
  (§195(3) matches only `interactive terminal`.)
- **Route, for antigravity.** The same container lookup as for codex.
  - **A container is found** (with or without `--dry-run`): `error "A sandy session is already running for <wd>. Stop it ('sandy --stop' for a daemon, or exit the foreground session), then run 'sandy --login antigravity' again: the sign-in runs in a one-shot session of its own."`
    and exit 1.
  - **`--dry-run`, nothing running:** print
    `SANDY_LOGIN_AGENT=antigravity <sandy> --agent antigravity --workspace <wd>`
    (`%q`-quoted, as for codex), then
    `  (one-shot launch; its antigravity pane runs agy, whose first screen is its sign-in)`.
    Exit 0.
  - **Otherwise:** `info`, then
    `SANDY_LOGIN_AGENT=antigravity exec "$0" --agent antigravity --workspace "$_lg_wd"`.
- **Carrier.** The carrier `case` gives `codex|antigravity) ;;`, and the error text
  reads `(only codex and antigravity)`.
- **Exit codes:** 1 for usage, no TTY, an unreachable Docker (non-dry-run) or a
  running session. Otherwise the launch's status, which is 1 today because of
  step 06's block.

### Container side (`generate_user_setup` heredoc)

```bash
build_antigravity_cmd() {
    # (#611, step 08) Only the sign-in pane of `sandy --login antigravity` so far.
    # agy has no login subcommand: its TUI's first screen is the sign-in
    # (paste-the-code OAuth, no listening port). Step 09 builds the agent command.
    if [ "${SANDY_LOGIN_AGENT:-}" = "antigravity" ]; then
        printf '%s' "echo '[sandy] Sign in to Antigravity: open the URL agy shows, sign in, and paste the code back. When agy shows its prompt the sign-in is saved in this sandbox; then exit agy.'; agy; _rc=\$?; echo ''; if [ -s \"\$HOME/.gemini/antigravity-cli/antigravity-oauth-token\" ] && [ ! -L \"\$HOME/.gemini/antigravity-cli/antigravity-oauth-token\" ]; then echo '[sandy] Antigravity sign-in saved to this sandbox. Press Enter to exit.'; else echo \"[sandy] No Antigravity sign-in was saved (agy exited with code \$_rc). Press Enter to exit.\"; fi; read -p ''"
        return 0
    fi
    printf '%s' "echo '[sandy] ERROR: this sandy cannot run the antigravity agent yet (#611).' >&2; exit 1"
}
```

- **No apostrophe** may appear inside the single-quoted `echo`s.
- **Dispatch arm:**
  `antigravity) build_antigravity_cmd ${_sandy_aa_pre[@]+"${_sandy_aa_pre[@]}"} "${@:2}" ;;`.
  `_sandy_aa_pre` is empty for antigravity until step 09 adds its lookup arm.
- **The rename loop** gains `"$HOME"/.gemini/antigravity-cli/*.sandy-launch."$SANDY_LAUNCH_ID"`.

### Step 06's block (kept)

New message:
`[sandy] ERROR: The antigravity agent is not complete in this sandy yet (#611; got SANDY_AGENT='…'): sandy can build its image (sandy --agent antigravity --build-only) but does not launch it, or run its sign-in (sandy --login antigravity), until its command is in place. Nothing was started.`
The markers and the condition are unchanged.

### Messages a user can see

All `[sandy] WARN/ERROR/INFO` lines above. None carries the key, the token or the
ADC file's content.

## 5. Behaviour and edge cases

- **One credential, per mode.** With a sign-in (L), a key (K) and an ADC file (A)
  all present:

  | mode | K in env-file | ADC mount + `AGY_ADC_AUTH` | `modelProvider` |
  |---|---|---|---|
  | `auto` | no | no | absent |
  | `oauth` | no | no | absent |
  | `api_key` | yes | no | `gemini` |
  | `adc` | no | yes | absent |

  L stays in the home in every row (the operator question). Beside opencode, K is
  in the env-file in every row, **once**.
- **`auto` without L:** K gives `api_key`; with no K, A gives `adc`; with neither,
  none.
- **Empty values.** An empty token file, or one reached through a link, is not a
  sign-in. An empty `GEMINI_API_KEY` is no key.
- **A planted `modelProvider`** (agent-written, or left by an earlier `api_key`
  launch) is removed under every mode but `api_key`. Other keys
  (`trustedWorkspaces`, …) survive in all three tool branches. On a no-tool host it
  refuses instead (choice 2).
- **Links.** A link at `antigravity-cli/` or at its `settings.json` is removed,
  never followed. Its target, inside or outside the sandbox, is not touched. A link
  at the token file is left alone and not counted.
- **`antigravity-cli/` absent** (a fresh sandbox): created only when `api_key` needs
  to write. Otherwise nothing is created.
- **Approvals.**
  - A workspace `.sandy/config` setting `oauth` or `adc` (or an invalid value)
    under a different baseline is queued for approval. On a non-terminal launch it
    is dropped and the host's mode applies.
  - `api_key` and the baseline value are free.
  - `SANDY_AUTO_APPROVE_PRIVILEGED` covers it, as it covers every gated config key.
- **Combos.**
  - The refusal follows the helper: under `--start` or with non-TTY stdin, any
    member without a credential refuses; headless `-p` refuses only when
    `antigravity` is first.
  - `gemini,antigravity` never gets this far (step 07).
- **A login session** passes nothing, is never refused for lacking a credential,
  removes `modelProvider` (else agy would skip its sign-in), and still goes through
  approvals and the egress posture. Under strict egress the sign-in hosts are step
  11's.
- **Order in the launch.** Credentials run after step 07's directory creation and
  after the launch id, and before the forwarding and mount blocks. A refusal leaves
  no write and no container.
- **Rebuild.** `user-setup.sh` changes (the rename loop and the new function), so
  every agent image's build hash changes and each host rebuilds once. Not
  suppressed.
- **Stale images.** A `sandy-antigravity` built from steps 06 and 07 carries
  `sandy.launch_staging=1` but an older rename loop, so its container would not
  install the staged `settings.json`. Only unreleased dev builds have one; the
  user-setup change forces the rebuild anyway. No released image predates this.

## 6. Tests

New section **§279**, after §278 and before `# BEGIN SUMMARY`:

```
section "§279: antigravity gets exactly one credential, chosen in order (the sandbox sign-in, then GEMINI_API_KEY with modelProvider gemini in agy's settings, then the host ADC file read-only with AGY_ADC_AUTH=true) or forced by SANDY_ANTIGRAVITY_AUTH, an ordered passive key; modelProvider is set only under api_key and removed otherwise, staged and never through a link; with no credential a --start, headless or non-terminal launch refuses naming sandy --login antigravity (.fatal, the client exits 6) and a terminal launch starts; sandy --login antigravity runs a one-shot sign-in session that passes no credential; no credential value is printed (#611)"
```

### Setup

- **Harness.** `_fx_a6` at the top, `_a6_done` at the end. Unset every `_S279_*` /
  `_s279_*` name at the end. Every direct probe runs under `env -i`.
  `_S279_T="$(cd "$(mktemp -d)" && pwd -P)"`.
- **The copy.** `_S279_L` is the real `sandy` minus step 06's block (the same `sed`
  as §278), and (0a) is the same proof that it is exactly that.
  `_s279_launch CASE …` swaps `_A6_SCRIPT` to the copy, as §278 does.
- **Fixture helpers** (section-local):
  - `_s279_seed CASE`: a real-`sandy` launch,
    `A6_NET=1 SANDY_AGENT=claude ANTHROPIC_API_KEY=sk-fixture-a6 -- -p fixture`,
    so that the sandbox exists.
  - `_s279_login CASE`: writes `agy-token-SECRET-T` (0600) at
    `$(_a6_sandbox CASE)/antigravity/gemini/antigravity-cli/antigravity-oauth-token`.
  - `_s279_adc CASE`: writes `{"type":"authorized_user","refresh_token":"adc-SECRET-A"}`
    at `$_A6_DIR/CASE/.config/gcloud/application_default_credentials.json`.
  - The key is `GEMINI_API_KEY=gm-SECRET-K-a6`.
- **`_s279_summary CASE`** prints `K=<n> ADC=<0|1> RO=<0|1> AGY=<0|1> GAC=<0|1> MP=<gemini|none|other|nofile> LEFT=<n>`:
  - `K` is the count of `^GEMINI_API_KEY=` lines in `runs/*.envfile` of the agent
    run;
  - `ADC` is a `-v` whose destination is
    `/home/sandy/.config/gcloud/application_default_credentials.json`, and `RO` its
    `:ro` suffix;
  - `AGY` is `_a6_pair "$args" -e AGY_ADC_AUTH=true`, and `GAC` the
    `GOOGLE_APPLICATION_CREDENTIALS` pair;
  - `MP` is the top-level `modelProvider` of the final
    `antigravity/gemini/antigravity-cli/settings.json`, read with `python3 -I`;
  - `LEFT` is the count of `*.sandy-launch.*` under `antigravity-cli/` (0 proves
    the stub's host-side apply ran).
- **`_s279_refused CASE NEEDLE [RC]`** (modelled on `_s278_refused`): rc, non-empty
  `out`, `Refusing to start Antigravity`, the needle, no agent argv, no
  `^docker run`.
- **The pty driver.** `_s279_pty`, a section-local copy of §273's python pty driver,
  runs the copy.
- **Bounded runs.** `_s279_bounded` copies §278's bounded runner, with
  `_A6_SCRIPT` swapped.

**Fakes.** The A6 stubs (docker, curl, gh, sudo, security, uname); the copy of
`sandy`; fixture tokens, keys and ADC files; for the `--login` dispatcher, a
§195-style stub `docker` (in `$_S279_T/lbin`) whose `ps` answer each case sets; for
the pane, a stub `agy` in `$_S279_T/agybin`. No Docker, tmux or network.

### Checks

Every launch reads a non-empty `out` and a numeric rc. "Copy" means the copy, with
stub docker. "Real" means the real `sandy`.

| # | Criterion (brief, or added) | Check | Proof against |
|---|---|---|---|
| 0 | (added) the copy is the real `sandy` minus exactly step 06's block | As §278(0a). | real file |
| 1 | **Brief:** with a sandbox login and `GEMINI_API_KEY` both present, `auto` uses only the login | `l-auto`: seed, login, then a copy launch with K, `--agent antigravity -p fixture`. Expect rc 0 and an agent argv; the summary gives `K=0 ADC=0 AGY=0 MP=nofile LEFT=0`. `out` has `Using the Antigravity sign-in` and the warn naming `GEMINI_API_KEY` and `SANDY_ANTIGRAVITY_AUTH=api_key`. | copy, stub docker |
| 2 | **Brief:** each value passes only its credential | Each with L, K and A all present. (2a) `oauth`: `K=0 ADC=0 AGY=0 MP=nofile`. (2b) `api_key`: `K=1 ADC=0 AGY=0 MP=gemini LEFT=0`, and `antigravity-cli/` was created. (2c) `adc`: `K=0 ADC=1 RO=1 AGY=1 GAC=1 MP=nofile`; the ADC `-v` source is exactly the case's `$HOME/.config/gcloud/application_default_credentials.json`. (2d) `auto`, K and A only (no L): as (2b). (2e) `auto`, A only: as (2c). | copy |
| 3 | **Brief:** an invalid value warns, naming the key and the valid values, and behaves as `auto` | (3a) `SANDY_ANTIGRAVITY_AUTH=bogus`, L and K: `out` has `SANDY_ANTIGRAVITY_AUTH=bogus is not one of auto, oauth, api_key, adc; using auto`, and the summary equals (1)'s. (3b) The value `a b;c` is not echoed (`(value not shown)`), and the launch is as (1). | copy |
| 4 | **Brief:** no case puts two Antigravity credentials in the env or mounts; under `api_key` or `adc` the login file is not what agy uses | For every case in (1)–(3) and (8): `K + ADC + (MP==gemini ? 1 : 0)` ≤ 1 when opencode is not in the combo, and `ADC == AGY`. The "not what agy uses" half rests on the spike (D13, Q4), cited in the check's text. It is not re-proved here. | copy; the spike's real-agy measurement |
| 5 | **Brief:** from a workspace `.sandy/config`, `oauth` or `adc` (when not the resolved value) goes through approval; a non-TTY launch fails closed | (5a) Loader level, as §240's `_s240_load` (section-local extraction of `_load_sandy_config`, `_sandy_passive_value_privileged`, `_sandy_expand_agent_alias`, `_key_in_list`): workspace `oauth` with no host value gives `PENDING=SANDY_ANTIGRAVITY_AUTH=oauth`, not exported. Workspace `adc` gives the same. Workspace `api_key` is exported, with nothing pending. Workspace `oauth` over host `oauth` is free. Workspace `.sandy/config` `api_key` then `.sandy/.secrets` `oauth` over host `oauth` is free (the baseline is the host's). (5b) Launch level: the workspace `.sandy/config` holds `SANDY_ANTIGRAVITY_AUTH=adc`; L, K and A are present; non-TTY copy launch. Expect rc 0 and the summary as (1): the gated `adc` was dropped and `auto` chose the sign-in. (5c) `--validate-config` on that workspace file lists `SANDY_ANTIGRAVITY_AUTH` in `privileged_keys_requiring_approval`, and an `api_key` file does not. | real functions; copy; real `--validate-config` |
| 6 | **Brief:** `--start`, headless and non-TTY launches with no credential refuse as in step 04, naming `sandy --login antigravity` | No L, K or A. (6a) headless `-p` on a pty: `_s279_refused … "sandy --login antigravity"`. (6b) interactive with stdin `/dev/null`: refused. (6c) supervisor (`SANDY_DAEMON_SUPERVISOR=1 SANDY_DAEMON_LOG=…`): refused, and `.fatal` exists. (6d) `_s279_bounded 60` `--start` client: rc exactly `6`. (6e) `claude,antigravity` with `ANTHROPIC_API_KEY`, stdin `/dev/null`: refused naming Antigravity. (6f) `oauth` with K only: refused, and the reason contains `GEMINI_API_KEY and ADC are not used`. (6g) `adc` with L and K: refused, naming `application_default_credentials.json`. (6h) The refusal names the token path under the case's sandbox. | copy (pty for 6a) |
| 7 | (step 04's contract) an interactive launch on a terminal with no credential still starts; a headless combo refuses only for its first agent | (7a) On a pty, `-- --agent antigravity` with nothing: rc 0, an agent argv, the attended warn `agy will show its sign-in`. (7b) On a pty, `-- --agent claude,antigravity -p fixture` with `ANTHROPIC_API_KEY`: rc 0 (antigravity is not first). (7c) On a pty, `-- --agent antigravity,claude -p fixture`: refused. | copy, pty |
| 8 | (added) opencode carries the key once, and agy does not get `modelProvider` for it | (8a) `antigravity,opencode`, `SANDY_ANTIGRAVITY_AUTH=oauth`, L and K: `K=1` (exactly one line), `MP=nofile`, and the info `opencode is in this combo`. (8b) The same under `api_key`: `K=1 MP=gemini`. | copy |
| 9 | (added) `modelProvider` is managed in all three tool branches, keeping other keys | Fixture `settings.json` = `{"trustedWorkspaces":["/w"],"modelProvider":"other","x":1}`, for each of the three PATHs: full; no node (`_path_farm … node`); neither (`_path_farm … node jq`, passed as `PATH=$_A6_DIR/bin:$farm`). (9a) `api_key` (K): `MP=gemini`, and `trustedWorkspaces` and `x` are kept. (9b) `oauth` (L), node and jq branches: `MP` absent, other keys kept. (9c) `oauth`, no tool: rc 1; `out` names `settings.json`, `node or jq` and `delete the "modelProvider" entry`; no agent argv; file byte-identical. Under the supervisor, `.fatal` too. (9d) `oauth`, no tool, file `{"trustedWorkspaces":["/w"]}`: rc 0, file byte-identical (the grep fast path). (9e) No tool, `{"x":{"modelProvider":"n"}}` under `oauth`: rc 0, file byte-identical (nested only). (9f) `api_key`, file `not json`: rc 1, `is not a JSON object`, no agent argv. | copy |
| 10 | (added) `api_key` with no key falls back to the host's choice | (10a) host `$SANDY_HOME/config` `SANDY_ANTIGRAVITY_AUTH=adc`, workspace `.sandy/config` `api_key` (free), A and L present, no K: `out` has `using 'adc'`, and the summary is (2c)'s. (10b) no host value, workspace `api_key`, L, no K: `using auto`, and as (1) without the warn. | copy |
| 11 | (added) staging, links (§169, §190) | (11a) Unit: `_sandy_agy_settings_sync`, `_sandy_stage_begin`, `_sandy_stage_commit`, `_sandy_same_content`, `_sandy_json_set_top` and `_sandy_path_symlink_component` extracted, `_sandy_launch_id=t1`, a fixture `SANDBOX_DIR` with a `settings.json` (`{"trustedWorkspaces":["/w"]}`). `WANT=gemini`: the target keeps its inode and bytes; `settings.json.sandy-launch.t1` holds `modelProvider` `gemini`, and its mode is `-rw-------`; `_SANDY_STAGED` names the target. Run again on a target that already has it: no staged file. (11b) Container side: the rename loop extracted from `generate_user_setup`'s output (the `case "${SANDY_LAUNCH_ID:-}"` block), run with `HOME` holding `.gemini/antigravity-cli/settings.json.sandy-launch.ID` and `SANDY_LAUNCH_ID=ID`: the target now holds it, and the staged name is gone. (11c) `_sandy_launch_apply_staged` (extracted) on the same layout under `SANDBOX_DIR/antigravity/gemini/` installs it. (11d) A copy launch over a sandbox holding a leftover `antigravity-cli/settings.json.sandy-launch.old0`: gone afterwards. (11e) Links: `antigravity-cli/settings.json` → `$_S279_T/out/t.json` (holding `{"modelProvider":"x"}`). An `oauth` launch: rc 0; the link is gone with a warn naming it; `t.json` is byte-identical; no `settings.json` is created. The same with `api_key`: a regular `settings.json` with `MP=gemini`, and `t.json` is unchanged. (11f) `antigravity-cli` → `$_S279_T/outdir` (holding `settings.json` with `modelProvider`) under `api_key`: the link is removed, a real directory is created, and `outdir` is byte-identical. (11g) A link at the token file pointing at a non-empty file, no K or A: refused (not counted as a sign-in), and `out` names the link. | real functions; copy |
| 12 | **Brief:** no credential value appears in a log line, an error, or `--print-state` | Over every case's `out`, and every `runs/*.args` file: none contains `gm-SECRET-K-a6`, `agy-token-SECRET-T` or `adc-SECRET-A`. The env-file of (2b) contains the key, as the control. `--print-state` (real `sandy`, the (2b) case's `SANDY_HOME`, `GEMINI_API_KEY` set in its environment) contains none of the three. | copy; real `--print-state` |
| 13 | (added, brief Build) `sandy --login antigravity` | Against `$_S279_T/lbin/docker` (§195's shape), `env -i`. (13a) no TTY: rc 1, `interactive terminal`. (13b) `--dry-run`, nothing running: rc 0, the output starts `SANDY_LOGIN_AGENT=antigravity `, holds `--agent antigravity --workspace ` and `agy`. (13c) `--dry-run` with `ps` answering `abc123`: rc 1, `already running`, `sandy --login antigravity again`, and no `docker exec`. (13d) `--login bogus`: rc 1, `supported: codex, antigravity`. (13e) carrier `SANDY_LOGIN_AGENT=antigravity -p hi`: rc 1, `cannot be combined`. (13f) carrier with `--agent claude`: rc 1, `must run SANDY_AGENT=antigravity alone`. | real dispatcher, stub docker |
| 14 | (added) the login session passes nothing and is never refused | Copy, `SANDY_LOGIN_AGENT=antigravity`, `-- --agent antigravity`, stdin `/dev/null`, L, K and A present, `settings.json` with `modelProvider` `gemini`. rc 0, an agent argv; `-e SANDY_LOGIN_AGENT=antigravity`; `K=0 ADC=0 AGY=0`; `modelProvider` absent; `out` has `Antigravity sign-in session` and `already holds an Antigravity sign-in`. Control: the same with no L, K or A is still rc 0 (not refused). | copy |
| 15 | (added) the sign-in pane | Extract `build_antigravity_cmd` from the regenerated `templates/user-setup.sh.tmpl`. (15a) With `SANDY_LOGIN_AGENT=antigravity`, it prints a command that contains `agy;` and no `modelProvider`, `--settings` or `AGY_ADC_AUTH`. (15b) Run it with `bash -c`, `PATH=$_S279_T/agybin:$PATH`, `HOME` a scratch dir, and stdin `printf '\n'`. The stub `agy` writes `$HOME/.gemini/antigravity-cli/antigravity-oauth-token` and exits 0: output has `sign-in saved`. A stub that writes nothing and exits 3: `No Antigravity sign-in was saved (agy exited with code 3)`. (15c) Without `SANDY_LOGIN_AGENT`, the printed command exits 1 with `cannot run the antigravity agent yet`. (15d) `_sandy_build_agent_cmd antigravity` dispatches to it (extracted with the function; a non-empty result). | real generated functions, stub agy |
| 16 | (added; the brief's question) step 06's refusal stays until step 09 | Real `sandy`: (16a) `SANDY_AGENT=antigravity GEMINI_API_KEY=… -p fixture`: rc 1, `not complete in this sandy yet`, no agent argv, and the new text `or run its sign-in (sandy --login antigravity)`. (16b) the carrier `SANDY_LOGIN_AGENT=antigravity -- --agent antigravity`: rc 1 with the same needle. | real launch path |
| 17 | **Brief:** the key has its row in `docs/guide/configuration.md` (§119), and the generated tier lists are regenerated | (17a) `--print-schema` (from `_SCHEMA_CACHE` via `_fx_schema`) has `SANDY_ANTIGRAVITY_AUTH`: type `enum`, choices `["auto","oauth","api_key","adc"]`, default `auto`, `since` `2.13.0`, tier passive. (17b) §119 passes unedited. (17c) The three `regen-*.sh --check` exit 0. (17d) The CLAUDE.md autogen passive list holds the key. | real schema, real scripts |

Each check names its mutation in its text, as §273 and §278 do.

**Every probe proves it ran.** Each launch check requires a non-empty `out`, a
numeric rc and, where it expects a run, an agent argv. Each pair below has a
control:

- (2b) controls the `K=0` of (1), (2a) and (2c), since it can see a key;
- (2c) controls the `ADC=0` elsewhere;
- (9d) controls (9c);
- (11a)'s second run controls its first;
- the (2b) env-file controls (12);
- the second half of (14) controls its first.

`LEFT=0` in (2b) proves that the stub's host-side apply ran, so `MP` reads the
installed file.

**Unverified here:** a real agy behind any of this (the spike stands in for (4)); the
container's own rename; the operator's Mac run of §279 (BSD userland, `/bin/bash`
3.2 never runs it, since §279 runs under the suite's bash 5).

## 7. Verification

```sh
bash test/run-tests.sh --only host --sections '§279,§278,§277,§273,§240,§195,§194,§190,§119,§116,§91,46,48,§89'
test/regen-config-docs.sh --check && test/regen-template.sh --check && test/regen-doctor.sh --check
bash test/lint-bash32.sh
bash test/run-tests.sh --host-only     # the gate, once, at the end
```

Read:

- `git diff build -- test/run-tests.sh`: outside §279, only the four approved edits.
- `git diff build -- sandy`: step 06's block is still there, with the same markers
  and needle; the new constants lie outside `# BEGIN agy release source`; no
  `mkdir -p` under `antigravity/`; no write to `settings.json` except through the
  staged copy; the key goes only through `_sandy_add_secret_env`.
- `grep -n 'GEMINI_API_KEY' sandy`: no `-e GEMINI_API_KEY` anywhere.

**Mutations.** Work in a scratch copy of the tree, never this checkout. Run
`--sections '§279'` there; §279 builds its copy from that tree's `sandy`. Each must
turn the named check red:

| Mutation | Expected red |
|---|---|
| `auto` tries the key before the sign-in | (1), (3a) |
| forward `GEMINI_API_KEY` whatever was selected | (1), (2a), (2c), (4) |
| drop the opencode condition's `! _sandy_agent_has antigravity` | (8) (`K=2`) |
| `_sandy_agy_settings_sync` never sets (`WANT=gemini` a no-op) | (2b), (9a), (11a) |
| never remove (`WANT=none` returns 0 at once) | (9b), (14) |
| drop `AGY_ADC_AUTH=true`, or the `:ro` | (2c) |
| skip the enum check | (3a) |
| echo the invalid value raw | (3b) |
| remove `SANDY_ANTIGRAVITY_AUTH` from the ordered arm | (5a), (5b), (5c) |
| remove it from the baseline list | (5a) (the host-oauth case is queued) |
| delete the `_sandy_refuse_no_credential` call | (6a)–(6h) |
| drop the `api_key` no-key fallback | (10a) |
| write `settings.json` in place (`> "$T"`) instead of staging | (11a) |
| leave `antigravity-cli` out of the user-setup loop / the apply / the sweep | (11b) / (11c) / (11d) |
| skip `_sandy_agy_unlink_planted` | (11e), (11f) |
| count a linked token | (11g) |
| print the key in the `api_key` info line | (12) |
| keep the old `--login antigravity` error arm | (13b), (13c) |
| the login session takes the normal path (no early return) | (14) (refused, or K forwarded) |
| `build_antigravity_cmd` login branch runs `agy --settings …` | (15a) |
| delete step 06's block from the real `sandy` | (16a), (16b) |

## 8. Deviations

- **Four existing-test edits** (top of this plan): §278 `_s278_launch` and (8b),
  §277(22), §240(12). Each is forced by this step's behaviour, and none loosens a
  check.
- **Additions beyond the brief:**
  - the removal of a stale or planted `modelProvider`;
  - the link removal at `antigravity-cli/` and `settings.json`;
  - the no-tool refusal;
  - the `api_key` no-key fallback;
  - the opencode exception;
  - a minimal `build_antigravity_cmd` (login pane only; step 09 owns the rest);
  - the refused live `--login` route.
- **The "not complete yet" refusal stays** (the brief's conditional): step 09 is
  needed to launch.
- **The spike stands in for one acceptance item.** "Under `api_key` or `adc` a login
  file in the home is not what agy uses" is proved by the spike's real-agy
  measurement (D13, Q4), not by a test here. The brief says so.

## 9. Out of scope

- **Step 09:**
  - `build_antigravity_cmd`'s agent forms (interactive, headless, continue, model,
    effort, permissions) and `SANDY_AGENT_ARGS_ANTIGRAVITY`;
  - removing step 06's block;
  - the "Launching …" banner.

  Keep the login branch first, as codex does.
- **Step 10:**
  - first-run seeding (onboarding, color);
  - whether agy reads a workspace `.env`, `.agents/` or `.gemini/settings.json`
    that could name a key or `modelProvider` and outrank sandy's choice;
  - detecting an unknown or sign-in screen in a daemon (an expired sign-in parks
    agy there, and sandy cannot read the token's expiry).
- **Step 11:** the sign-in hosts (`accounts.google.com`, `oauth2.googleapis.com`)
  and the API hosts under strict egress.
- **Step 12:**
  - `docs/guide/agents.md` (credentials, `--login antigravity`), `daemon.md`
    (Antigravity among the refusing agents) and README;
  - the harness checks:
    - a real sign-in through `sandy --login antigravity`;
    - `api_key` and `adc` sessions reaching the model while a sign-in sits in the
      home;
    - whether `credential-user-scope` is needed;
    - real ADC (and whether `GOOGLE_CLOUD_PROJECT` must be forwarded).
- **Not planned anywhere:**
  - a warning when `SANDY_EXTRA_ENV` (privileged, the user's choice) forwards
    `AGY_ADC_AUTH`, `GEMINI_API_KEY` or `GOOGLE_APPLICATION_CREDENTIALS` into an
    antigravity session that selected otherwise;
  - honouring a host `GOOGLE_APPLICATION_CREDENTIALS` path (Gemini does not
    either);
  - forwarding `GOOGLE_API_KEY` (not forwarded, so the Google SDK's preference for
    it cannot add a second key).

## Operator answers (2026-12-09)

1. **One-credential invariant: option A.** Under `api_key` or `adc`, the sandbox's own agy sign-in file stays in the mounted `~/.gemini`. This relies on the spike's measured Q4 result: the selected mode wins over the sign-in. Option B (masking the file with an empty read-only file) is rejected.
2. **All four existing-test edits are approved:**
   - §278's launch helper gives each launch an ADC file;
   - §278(8b)'s planted link moves off `settings.json`;
   - §277(22) expects the new `--login` message;
   - §240(12) matches the gating-rule line that now lists `SANDY_ANTIGRAVITY_AUTH`.
   No other existing test may be edited without a new approval.
3. **All four smaller choices are accepted:**
   - `modelProvider` is written into agy's `settings.json`, not passed with `--settings`;
   - with neither node nor jq, a `settings.json` holding a `modelProvider` sandy must remove refuses the launch and names the fix;
   - `api_key` with no key falls back to the host's chosen mode;
   - `sandy --login antigravity` refuses while a session is already running.

## Orchestrator additions (2026-12-09)

- **The `antigravity)` dispatch arm is unguarded** (implementation deviation 1, accepted). `_sandy_build_agent_cmd` dispatches as `antigravity) build_antigravity_cmd "${@:2}" ;;`, without the `${_sandy_aa_pre[@]+…}` guard the other arms use. §106(9e) counts exactly 7 guarded calls, and no `_sandy_aa_pre` lookup exists for antigravity yet, so the two forms behave the same. §106(9e) is not edited. **Step 09 must switch to the guarded form and update §106(9e) to 8.**
- **Three test-detail corrections to the plan are accepted:**
  - the §279(13c) needle matches the message as written;
  - §279(4) counts a key plus its `modelProvider` as one credential;
  - §279(2b), (2d) and (2e) are split as implemented.

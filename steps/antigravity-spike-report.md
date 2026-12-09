# agy spike report (D13)

- **Run:** 2026-12-09, by the operator together with the 2026-12-08 session.
- **Where:** inside a sandy sandbox, not a throwaway Docker container. The sandbox is a Linux x86_64 container with no D-Bus or keyring, running as uid 1001, which is the environment sandy would give agy.
- **How:** agy ran with `HOME=<scratch>/home` and `AGY_CLI_DISABLE_AUTO_UPDATE=true`, with no `GEMINI_API_KEY`, `GOOGLE_API_KEY` or `GOOGLE_APPLICATION_CREDENTIALS` set.
- **Sign-in:** the operator did the Google sign-in in a tmux window of the same sandbox.
- **Credentials:** none appear in this file, only file names, sizes and modes. The scratch home was deleted after the run.

## Q1. Release manifest and pinned download

- **Manifests:** `https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/<platform>.json`, with `<platform>` = `linux_amd64` or `linux_arm64`. The fields are `version`, `url` and `sha512`.
  ```json
  {"version": "1.5.26",
   "url": "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.26-5842117080252416/linux-x64/cli_linux_x64.tar.gz",
   "sha512": "329e6075826b130477140cc53d19c51dc92336d417283902d33414a0bef4e3fbc9c504c93d8c3174ed5e2449d9378edffefbaeaca0c0a1c40a4b2fb74fb7fe81"}
  {"version": "1.5.26",
   "url": "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.26-5842117080252416/linux-arm/cli_linux_arm64.tar.gz",
   "sha512": "e4c21ab9f2d4e201f987eac13a57a984874d5ac5baea8f8aed7a976bd218f1a691c6cb6ac67aa9316f1653c4da83bc1df2d44748d00b4748cfe507ee5f0c7f4a"}
  ```
- **Download:** the amd64 tarball (109,211,890 bytes) matched the manifest's sha512.
- **Contents:** the tarball holds a single file, `antigravity` (mode 0755, 320,197,608 bytes, a statically linked Go program). Install it as `agy`.
- **Version:** `agy --version` prints `1.5.26`.
- **Pinning:** the version and its build id sit in the URL path, so a version can be pinned by URL plus sha512. The arm64 tarball was not downloaded.

## Q2. Where a sign-in is stored with no keyring

- **Fallback:** with no D-Bus, agy uses file storage. The log says `Using file-based token storage because no D-Bus session bus detected`.
- **What the sign-in wrote** (names, sizes and modes only):

  | File | Bytes | Mode | What it is |
  |---|---|---|---|
  | `~/.gemini/antigravity-cli/antigravity-oauth-token` | 576 | 0600 | **The sign-in itself** |
  | `~/.config/antigravity/credential-user-scope` | 17 | 0600 | Credential scope marker (not a plain word; not read further) |
  | `~/.gemini/antigravity-cli/settings.json` | 61 | | `{"trustedWorkspaces": ["/home/sandy/dev/sandy"]}`, the directory agy was started in |
  | `~/.gemini/antigravity-cli/cache/onboarding.json` | 111 | | `{"consumerOnboardingComplete": true, "enterpriseOnboardingComplete": false, "onboardingComplete": true}` |
  | `~/.gemini/antigravity-cli/cache/marketplaces/antigravity-plugins-{official,partners}/{marketplace,meta}.json` | | | Plugin marketplace cache |

- **Plugin secrets:** these go to `~/.config/antigravity/plugin-secrets.json`, a file-based store. No plugin secret was created in this run.
- **Sign-in flow:** browser OAuth with PKCE. The redirect is `https://antigravity.google/oauth-callback`, and the user pastes the code shown there back into agy, so the container needs no listening port. The OAuth scopes are `cloud-platform`, `userinfo.email`, `userinfo.profile`, `cclog`, `experimentsandconfigs`, `aicode` and `openid`.
- **First-run screens the operator saw** in the TUI: (1) the auth screen, then (2) a terminal color choice, then the agy prompt. No trust dialog appeared, but a trust record was still written (see `trustedWorkspaces` above).

## Q3. `agy -p` with stdout not a terminal

- **Plain:** `agy -p "Reply with the single word PONG" </dev/null >file` exits `0` after 6 s, prints `PONG` on stdout, and writes nothing to stderr.
- **JSON:** with `--output-format json` it exits `0` after 14 s and prints one JSON object:
  `{"conversation_id":"…","status":"SUCCESS","response":"PONG\n","duration_seconds":11.5,"num_turns":1,"usage":{"input_tokens":10122,"output_tokens":26,"thinking_tokens":23,"cache_read_tokens":0,"total_tokens":10148}}`
- **Untrusted directory:** both runs started in a directory not in `trustedWorkspaces`, and headless mode did not stop for trust.

## Q4. What wins over a sign-in stored in the home

All four runs had the sign-in present.

| Setup | Result | Meaning |
|---|---|---|
| `settings.json` with `"modelProvider": "gemini"` + `GEMINI_API_KEY=invalid` | exit `3`, 1 s, `Error 400 … API_KEY_INVALID` (generativelanguage.googleapis.com) | **The API-key mode wins over the sign-in** |
| `--settings '{"modelProvider":"gemini"}'` + the invalid key (nothing written) | exit `3`, 1 s, the same error | `--settings` selects the mode the same way, without writing a file |
| The invalid `GEMINI_API_KEY` alone, no `modelProvider` | exit `0`, `PONG` | **The key is ignored without `modelProvider`**; the sign-in is used |
| `AGY_ADC_AUTH=true` with no ADC file | exit `1`, immediately: `Error: authentication required. Run 'agy' to log in.` | **ADC mode wins over the sign-in**, and fails at once when there are no ADC credentials |

**Step 08:**
- **One credential at a time:** a sign-in file in the home does not override a selected mode, so forwarding a key plus `modelProvider` is safe even with a stale sign-in present. The reverse is not true: a key without `modelProvider` is silently unused. That "unused" case needs a warning, per the "fail loudly" rule.
- **Exit codes:** 3 is an API or model error; 1 is an auth failure.

## Q5. Headless with no credential

- **Result:** `agy -p "Reply with the word PONG" </dev/null` exits `1` after **60 s** with nothing on stdout.
- **stderr:**
  ```
  Authentication required. Please visit the URL to log in:
    https://accounts.google.com/o/oauth2/auth?…&redirect_uri=https%3A%2F%2Fantigravity.google%2Foauth-callback&…
  Waiting for authentication (timeout 60s)...
  Or, paste the authorization code here and press Enter:
  Error: authentication timed out.
  error: authentication failed or timed out
  ```
- **What happens:** agy tries "silent auth", then starts the interactive OAuth flow even though stdin is `/dev/null`, then waits out the 60 s timeout.
- **Step 08:** sandy must refuse before agy starts (#616's `_sandy_refuse_no_credential`). Otherwise a daemon or headless launch hangs for a minute and dies with exit 1.

## Q6. Flags and files

- **`--settings` exists:** "Settings for this session only, never saved: a JSON object of settings.json keys, inline or as a file path". `agy --settings '{"modelProvider":"gemini"}' --version` exits `0`.
- **`--help` (1.5.26), the flags that matter:**
  - **Mode and model:** `--model`, `--effort` (low, medium, high, xhigh or max), `--mode` (accept-edits, auto or plan), `--dangerously-skip-permissions`
  - **Print mode:** `-p`/`--print`/`--prompt`, `--output-format` (text, json or stream-json), `--input-format` (text or stream-json), `--json-schema`, `--print-timeout` (default 0, no limit), `--disable-slash-commands`, `-i`/`--prompt-interactive`
  - **Conversations:** `-c`/`--continue`, `-r`/`--conversation`/`--resume`
  - **Workspace:** `--add-dir`, `--project`, `--new-project`
  - **Logging:** `--log-file`
  - **Remote:** `--remote-agent`, `--remote-control`
  - **Its own sandbox:** `--sandbox` ("terminal restrictions")
- **Subcommands:** `acp`, `agent(s)`, `changelog`, `conversations`, `install`, `mcp`, `mic-serve`, `models`, `plugin(s)`, `remote-control`, `update`, `usage`.
- **Environment variables seen:** `AGY_CLI_DISABLE_AUTO_UPDATE` (honoured; no update was attempted) and `AGY_ADC_AUTH` (Q4).

### Everything agy wrote under the home

```
~/.config/antigravity/                     credential-user-scope (sign-in), plugin-secrets.json (when used)
~/.gemini/config/                          config.json {"plugins":{"swarm":{"enabled":true}}}, mcp_config.json (empty),
                                           projects/default-cli-project.json, .migrated
~/.gemini/antigravity-cli/
  antigravity-oauth-token                  THE SIGN-IN (0600)
  settings.json                            trustedWorkspaces (+ modelProvider etc. when set)
  installation_id, jetski_state.pbtxt      install id; onboarding steps + migrations (protobuf text)
  builtin/                                 ~1 MB of bundled skills/plugins, rewritten at start (.checksum, .manifest)
  cache/                                   default_project_id.txt, onboarding.json, last_conversations.json, marketplaces/
  conversations/<uuid>.db                  one SQLite db per conversation (~450-490 KB each)
  conversation_summaries.db, jetbox_summaries_proto.pb
  brain/<uuid>/.system_generated/logs/     transcripts (jsonl), per conversation
  implicit/<uuid>.pb, presence/<uuid>.lock, crashes/, log/cli-<time>.log, cli.log
```

**Step 07:**
- **Shared directory:** agy shares `~/.gemini/` with Gemini CLI. Its own state is under `~/.gemini/antigravity-cli/` and `~/.gemini/config/`, plus `~/.config/antigravity/`.
- **Collision risk:** `~/.gemini/config/` is the one directory that could collide with Gemini CLI's state, which lives directly under `~/.gemini/` (`settings.json`, `oauth_creds.json`, …).
- **Size:** conversations take about 0.5 MB each.

## Network (for step 11)

- **Hosts contacted in this run** (from agy's logs):
  - `daily-cloudcode-pa.googleapis.com` (the model backend, consumer sign-in)
  - `jetski-webchannel.googleapis.com`
  - `generativelanguage.googleapis.com` (API-key mode)
  - `accounts.google.com` and `oauth2.googleapis.com` (sign-in)
  - `antigravity.google` (the OAuth callback page, in the user's browser)
  - `storage.googleapis.com` and the `…us-central1.run.app` updater (install only)
- **Also named in the binary, untested:** `cloudcode-pa.googleapis.com`, `aiplatform.googleapis.com` (Vertex), `sts.googleapis.com`, `iamcredentials.googleapis.com` (ADC/WIF), `www.googleapis.com`, `play.googleapis.com`, `safebrowsing.googleapis.com`.
- **Caveat:** this sandbox's egress allowed all of these. No strict-egress run was made.

## Not covered

- **arm64:** the arm64 tarball was neither downloaded nor run.
- **Real ADC and Vertex:** no working ADC or Vertex credential was tried. ADC was tested only with no ADC file.
- **Token refresh:** never exercised; the sign-in was minutes old.
- **Seeding the first-run screens:** the terminal color choice was not stored in any JSON or pbtxt file the run wrote (`settings.json`, `cache/*.json`, `config/*.json`, `jetski_state.pbtxt`). The likely gate for skipping both first-run screens is `cache/onboarding.json` (`onboardingComplete: true`) plus `jetski_state.pbtxt`'s `post_onboarding` steps. Step 10 must prove that by running agy, not assume it.

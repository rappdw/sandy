# Step 04: A daemon or headless launch with no agent credential refuses instead of starting inert (#616)

Closes #616 (`Fixes #616`).

**Can be done as briefed.** No operator decision changes: no row of the PLAN.md
Decisions table, no security invariant or compatibility rule in `CLAUDE.md`, no
record under `decisions/`, no new dependency, no dropped criterion. The step
*implements* the invariant "a daemon session must never come up inert" for two
more agents. The operator should still see four things (section 8):

1. **One existing check, §116(6), has to change.** It runs `load_codex_credentials`
   with stdin on `/dev/null` and expects "warn and carry on", which is exactly the
   behaviour the brief removes. The brief does not name it. The edit keeps it as
   the *attended* case by stubbing the refusal helper; the refusal itself is proved
   in the new §273. (Measured: a scratch copy of `sandy` with the refusal added fails
   **only** §116(6) in the whole host group, 1/3817.)
2. **OpenCode is not refused.** The research finds no gap sandy can close safely:
   OpenCode takes credentials from places sandy cannot see, and is not known to park
   on a sign-in dialog. Brief: "where the research finds it".
3. **A headless (`-p`) combo refuses only for the first agent**, because headless
   runs only that agent. Gemini's existing refusal moves onto the shared helper and
   so gets the same narrowing. It is a small loosening of an existing refusal, in a
   case where the refused agent never runs.
4. **Not in the brief, found while researching:** Claude with *no* credential at
   all (`CRED_MODE=none`) under `--start` probably has the same gap (Claude Code's
   `/login` screen). This step leaves it alone; section 9 recommends opening an
   issue.

## 1. Outcome

A shared helper, `_sandy_refuse_no_credential AGENT LABEL REASON`, sits beside
`_sandy_daemon_fatal`. When nobody can answer a sign-in screen (the `--start`
supervisor, a headless `-p` run of that agent, or stdin that is not a terminal),
it prints one error that names the agent, the reason and how to fix it, writes the
`.fatal` marker and exits 1. Otherwise it returns 0 and the caller warns as before.

- `load_codex_credentials` calls the helper when no Codex credential will reach the
  container. A `sandy --start --agent codex` with none exits 6 in about a second
  and names `sandy --login codex`.
- A new `load_grok_credentials` does the same for Grok. Before this step Grok had
  no probe at all. A Grok credential is `XAI_API_KEY`, a non-empty regular
  `~/.grok/auth.json` in the sandbox (`grok login`), or an `api_key`/`env_key` line
  in the sandbox's `~/.grok/config.toml`.
- Gemini's existing refusal (a pinned `oauth`/`adc` mode whose file is missing)
  moves onto the helper. Its reason text is unchanged.
- An interactive launch on a terminal still starts with a warning, so the user can
  log in inside the container.

New host section **§273** proves all of this against the §215 launcher stubs: the
real launcher, the real `--start` client, and a python pty where a terminal is
needed.

## 2. Findings

**How Gemini and Mirror refuse today (read at `8f2fce8`, `sandy`).**
- Gemini (`load_gemini_credentials`, ~25646): only when `SANDY_GEMINI_AUTH` is
  `oauth`/`adc` and that mode's file is missing. Condition
  `SANDY_DAEMON_SUPERVISOR=1 || _sandy_is_headless=true || [ ! -t 0 ]`, then
  `echo "[sandy] ERROR: …" >&2; _sandy_daemon_fatal; exit 1`. In `auto` with no
  credential at all it only warns. That gap is not in this step: Gemini is
  deprecated and leaves in 3.0.0 (#613).
- Mirror (`load_mirror_credentials`, ~25813): no key anywhere, and
  `SUPERVISOR || headless`, then refuse. **No non-TTY arm.** §208(17) asserts that
  the extracted function, run with stdin on `/dev/null` (the runner's stdin), warns
  and returns 0. Moving Mirror onto the helper would change that and need §208(17)
  edited, so Mirror stays as it is (section 8).
- Claude: an *expired* token refuses (`SUPERVISOR || headless`, ~25965). No
  credential at all does not (section 9).

**The gap, by agent.**
- **Codex** (`load_codex_credentials`, ~25712): ends with `warn "No Codex
  credentials found…"` and returns. Confirmed gap.
- **Grok**: there is no `load_grok_credentials`. The only Grok auth code is the
  `XAI_API_KEY` forwarding (~28358) and the `$SANDBOX_DIR/grok` mount.
  `SANDY_GROK_AUTH` is forwarded with `-e` but nothing reads it: not the host, and
  not the container (`grep -n SANDY_GROK_AUTH sandy`: key list, metadata,
  baseline, forward). Confirmed gap.
- **OpenCode** (`load_opencode_credentials`): it deliberately does not warn
  ("env-var-only auth is fully supported"). Its credentials can come from any
  provider key (also through `SANDY_EXTRA_ENV`), `opencode.json` (`apiKey`, a
  local LLM via `SANDY_LOCAL_LLM_HOST`), the host `auth.json`, an `opencode auth
  login` saved in the sandbox's rw `opencode/share`, or OpenCode Zen models. On
  that last one the sources disagree: OpenCode's docs say Zen needs a login and
  API key, and third-party posts say some free models need none (web search,
  2026-12-08; opencode.ai/docs/zen). Sandy cannot tell "no credential" from "a
  credential sandy cannot see", so a refusal would turn working setups away.
  **Not a gap this step closes.**

**Grok's credential store (xAI docs, not this machine).** The Grok Build user
guide (`xai-org/grok-build`,
`crates/codegen/xai-grok-pager/docs/user-guide/02-authentication.md`, fetched
2026-12-08) says the login is stored in `~/.grok/auth.json` (0600), with MCP tokens
in `~/.grok/mcp_credentials.json`. Resolution order: a per-model `api_key` or
`env_key` under `[model.<name>]` in `config.toml`, then the session token in
`auth.json`, then `XAI_API_KEY`. An interactive first launch with no credential
opens a browser to grok.com. `grok login --device-auth` (alias `--device-code`) is
the documented flow for headless or remote machines: it prints a URL and a code and
polls. What `grok -p` does with no credential is not documented. No grok binary is
on this machine, so none of this was run. That is why `auth.json` and `config.toml`
are both counted (fail open toward "has a credential"), and why the message names
`grok login --device-auth` (inside a container no browser opens). Recorded as
unverified.

**Codex: what actually reaches the container.** In `api_key` mode with no key the
function skips the oauth branch, but a non-empty `$SANDBOX_DIR/codex/auth.json` from
an earlier `codex login` still reaches codex through the rw `~/.codex` mount (there
is no `:ro` overlay without a key). So the refusal is keyed on "nothing will reach
the container": no key was materialized and the sandbox `auth.json` is empty or
missing. A planted symlink there was already removed at the top of the function
(#368). `oauth` with only `OPENAI_API_KEY` set: the key is withheld (#429), so
nothing reaches codex and the launch refuses. That is right, since codex 0.139+
does not read the env key (comment ~25750).

**Headless in a combo runs only the first agent** (container side, ~17016: "Headless
mode with multi-agent: route to first agent only"). The host-side `SANDY_AGENT` is
the validated, rejoined list (~19895), so `${SANDY_AGENT%%,*}` is that first agent.

**A non-TTY interactive launch could not work anyway:** it runs `docker run --rm -it`
(~26361), which needs a terminal. Refusing it earlier only gives a clear message.

**Placement.** The loaders run at ~25844 and later, after the image build and the
proxy start (~22310), and before `docker run` of the agent. On exit the EXIT trap
tears down the proxy and the network and releases the lock. That matches Gemini,
Mirror and the expired-token refusal. The `--start` approval pre-pass
(`SANDY_APPROVE_ONLY`) exits before this point, so it never refuses here.

**Measured in a scratch copy** (`/tmp/claude-1001/s/906861439941/scratchpad/p04/`,
deleted after; the repo was never edited). The tracked tree was copied with
`git archive` and given a crude refusal for Codex and Grok. Then:
- `bash test/run-tests.sh --only host` there: **1/3817 failed, §116(6)** (113 s).
  No other existing check launches codex or grok with no credential in a way that
  trips it. §194(6), the login-session path, stayed green, because the login return
  comes first.
- With the §215 stubs extracted into a script:
  - the **real `--start` client** with `SANDY_AGENT=codex`, no credential, stdin on
    `/dev/null`, forked the supervisor. The supervisor refused, the client printed
    the refusal and "Daemon startup was refused before it could become ready", and
    the client **exited 6 in 1 s** with no agent `run` recorded.
  - a supervisor launch (`SANDY_DAEMON_SUPERVISOR=1 SANDY_DAEMON_LOG=… -- --start`)
    gave rc 1 and wrote `dlog.fatal`.
  - on a python pty (`pty.fork`):
    - interactive, no credential: rc 0, an agent `run`, and the warning.
    - `-p`, no credential: rc 1, no `run`.
    - supervisor, no credential: rc 1, no `run`.

  So every criterion can be proved with stubs, and each of the three conditions can
  be isolated: a pty removes the non-TTY arm.

**Dead ends to avoid.**
- Do not extract the whole of `_fx_a6` with a one-`}` awk range. It defines nested
  functions whose closing `}` is also in column 0. (This is only for scratch
  experiments. In the suite, call `_fx_a6`.)
- Do not try to fake a terminal with `script(1)`: its flags differ between util-linux
  and BSD. The suite already drives ptys with `python3 pty.fork` (§260's
  `_S260_PTY`). Write a section-local copy, since sections share nothing but `_fx_*`.
- Do not put the check in the client. The client never loads credentials. The
  supervisor does, and the `.fatal` marker is how the client learns of it.

**Not verifiable here** (carried for the operator):
- What Codex's own no-credential screen looks like (host pty rig; brief).
- What Grok does with no credential, interactive or `-p`, and whether plain
  `grok login` can finish inside a container.
- macOS: the new host code is plain `[ -t 0 ]`, `[ -s ]`, `[ -L ]` and `grep -Eq`
  with `[[:space:]]`, all BSD-safe. The new tests use `python3 pty`, as §260 does on
  the Mac.

## 3. Files

| File | Change |
|---|---|
| `sandy` | New `_sandy_refuse_no_credential`, right after `_sandy_daemon_fatal`. `load_codex_credentials`: refusal before its final warning. New `load_grok_credentials`, defined after `load_opencode_credentials`, with a `if _sandy_agent_has grok; then load_grok_credentials; fi` call after the codex call. `load_gemini_credentials`: its `_missing` refusal goes through the helper. Comments say why (#616). |
| `test/run-tests.sh` | §116(6): stub the helper in `_s116_run` and relabel (section 6). New section **§273** at the end, after §272 and before the summary epilogue. |
| `SPECIFICATION.md` | §11: rewrite the `auto` sentence in "Codex Credentials"; new subsection "Grok Credentials (`SANDY_AGENT=grok`)"; new subsection "No credential where nobody can sign in (#616)", which lists Codex, Grok, Gemini (pinned mode), Mirror and Claude (expired), says why OpenCode is not covered, and gives the combo rule. One clause in the Gemini paragraph (~1208) for the headless-combo narrowing. §1's `--start` exit-6 text already covers "a missing … credential": no change. |
| `docs/guide/agents.md` | Codex: one sentence on the refusal and `sandy --login codex`. Grok: the OAuth row becomes `grok login --device-auth` inside the container, plus one sentence on the refusal. OpenCode: one sentence saying a launch with no visible credential is not refused, and why. |
| `docs/DESIGN-NOTES.md` | Append to the "Grok credentials" paragraph (~121): what sandy counts as a Grok credential and why (the xAI resolution order), and why OpenCode is not refused. |

No generated file changes: no config key, no `_sandy_key_metadata` row, no
`cli_flags`, nothing in the `generate_user_setup()` or `_sandy_doctor_host()`
heredocs. The three `regen-*.sh --check` must stay clean. `CLAUDE.md` is unchanged,
since the invariant already says this. `docs/guide/configuration.md` line 141 already
lists "a missing … credential" under exit 6.

## 4. Interfaces

### `_sandy_refuse_no_credential AGENT LABEL REASON`

```sh
# _sandy_refuse_no_credential AGENT LABEL REASON (#616)
#   AGENT  the agent key (codex, grok, gemini), compared with ${SANDY_AGENT%%,*}
#   LABEL  its display name for the message (Codex, Grok, Gemini)
#   REASON what is missing and how to fix it; one or more sentences, ending in "."
# Nobody can answer a sign-in screen when one of these holds:
#   SANDY_DAEMON_SUPERVISOR=1                          (the --start supervisor)
#   _sandy_is_headless=true AND AGENT is the first in SANDY_AGENT  (-p runs only it)
#   stdin is not a terminal ([ ! -t 0 ])
# Then: print to stderr, _sandy_daemon_fatal, exit 1. Otherwise return 0.
```

The stderr line, exactly (one line):

```
[sandy] ERROR: <REASON> Refusing to start <LABEL>: it would wait at its sign-in with nobody attached to answer it (a --start session, a headless -p run, or stdin that is not a terminal).
```

It is `echo … >&2`, not `error` (which adds colour), the same as the Gemini and Mirror
lines it replaces or sits beside. It never returns non-zero: it either exits 1 or
returns 0.

### Reasons and warnings

| Caller | REASON passed to the helper | Attended warning (unchanged / new) |
|---|---|---|
| `load_codex_credentials` | `no Codex credential: run 'sandy --login codex' on a terminal (it persists in this sandbox), set OPENAI_API_KEY, or run 'codex login' on the host.` | unchanged: `No Codex credentials found. Run 'sandy --login codex' …` |
| `load_grok_credentials` | `no Grok credential: set XAI_API_KEY, or launch 'sandy --agent grok' on a terminal and run 'grok login --device-auth' in the session (the login is saved in this sandbox).` | new: `No Grok credential found (XAI_API_KEY, a 'grok login' saved in this sandbox, or a model key in its ~/.grok/config.toml). Grok will ask you to sign in: run 'grok login --device-auth' in the session; the login is saved in this sandbox.` |
| `load_gemini_credentials` (`_missing` set) | `SANDY_GEMINI_AUTH=$mode but $_missing. GEMINI_API_KEY is not used in this mode.` | unchanged |

### `load_grok_credentials` (new; no arguments, no globals set)

Checks, in this order. The first hit prints an `info` line and returns 0:
1. `XAI_API_KEY` non-empty: `info "Using XAI_API_KEY for Grok"`.
2. `$SANDBOX_DIR/grok/auth.json` is `-s` and not `-L`: `info "Using the Grok login saved in this sandbox (~/.grok/auth.json)"`.
3. `$SANDBOX_DIR/grok/config.toml` is `-f`, not `-L`, and
   `grep -Eq '^[[:space:]]*(api_key|env_key)[[:space:]]*=' …` matches:
   `info "Using the model key in this sandbox's ~/.grok/config.toml"`.

If none hits, it calls `_sandy_refuse_no_credential grok Grok "<reason>"` and then
`warn`s (attended). It writes nothing and removes nothing: sandy never writes into
`grok/`, so there is no planted-link write to guard. A link is simply not counted
as a credential. Mode-agnostic: `SANDY_GROK_AUTH` changes nothing that reaches the
container today, so it changes nothing here.

### Exit codes

None new. The supervisor or a direct launch exits `1`. The `--start` client exits
`6` (refused before launch), as documented in SPEC §1 and `configuration.md`.
`--provision` of such a workspace fails because its `--start` does.

## 5. Behaviour and edge cases

- **Codex refusal condition**, at the end of `load_codex_credentials`, just before
  the existing `warn`:
  `if [ ! -s "$SANDBOX_DIR/codex/auth.json" ]; then _sandy_refuse_no_credential codex Codex "…"; fi`.
  Every success path `return 0`s earlier, so reaching the end means no key was
  materialized and no host file was seeded. The `-s` guard keeps the `api_key`
  mode with no key but an existing sandbox login from refusing (that login reaches
  codex through the rw mount). The warning that follows in that case is today's
  text and stays.
- **The login session is never refused.** `SANDY_LOGIN_AGENT=codex` returns at
  the top of the function, before the refusal, and must stay that way: its purpose
  is to create the credential.
- **Order of the loaders is unchanged:** gemini, codex, (new) grok, opencode,
  mirror, then claude. In a combo the first agent without a credential is the one
  named. Mirror cannot be in a combo.
- **Headless combo:** `SANDY_AGENT=claude,codex sandy -p …` with no Codex credential
  starts (only claude runs). `SANDY_AGENT=codex,claude sandy -p …` refuses. Under
  `--start` or non-TTY stdin every agent in the combo counts, because every pane
  runs.
- **Non-TTY test is `[ ! -t 0 ]`, read in the launching process.** In the
  supervisor stdin is `/dev/null`, so the supervisor arm and the non-TTY arm are
  both true there. The tests isolate each arm on a pty.
- **Gemini's message text** keeps its reason. Its old tail, "Refusing rather than
  starting a Gemini session with no credential that nobody can log in to.", is
  replaced by the helper's tail. Nothing greps the old tail (checked:
  `grep -rn "nobody can log in to" test/ docs/ SPECIFICATION.md` is empty). §252(n)
  greps the reason, which stays.
- **No container is started:** the refusal runs before the agent `docker run`. The
  proxy sidecar (when egress is on) and the network are already up and are torn
  down by the EXIT trap, as with every other pre-run refusal. Tests run with
  `SANDY_EGRESS=off`, the `_a6_launch` default.
- **`set -u`:** read `SANDY_DAEMON_SUPERVISOR`, `_sandy_is_headless` and
  `SANDY_AGENT` through `${…:-}` defaults, as the existing lines do.
- **Do not add a grok `--login`.** Out of scope; the `--login grok` error stays.

## 6. Tests

### §116(6) edit (deviation 1)

In `_s116_run`, add `_sandy_refuse_no_credential() { :; }` to the `bash -c`
preamble, after the `info`/`warn` stubs. The extracted function now calls the helper,
which is not in the extraction; stubbed to "attended", (6) keeps proving its own
property: warn, seed nothing, mount nothing. Relabel (6) to:
`§116(6) no credentials anywhere, attended (the refusal helper returns) -> warns, seeds nothing, mounts nothing; the unattended refusal is §273`.
Change nothing else in §116.

### New section §273

Title:
`§273: a --start, headless or non-terminal launch of codex or grok with no credential refuses before docker run with the .fatal marker (the --start client exits 6), naming the agent and how to log in; with a credential, or on a terminal, it starts; a headless combo refuses only for its first agent; opencode is not refused (#616)`

Start with `_fx_a6`. Unset nothing by hand: `_a6_launch` already strips
`SANDY_*`/`OPENAI_*`/`XAI_*`/… from the launching shell. End with `_a6_done`. All
fakes are the suite's §215 stubs (`docker`, `curl`, `gh`, `sudo`, `security`,
`uname`) plus one section-local python pty driver. The launcher, the `--start`
client and supervisor, and the credential code are real.

Section-local helpers (prefix `_s273_`; nothing shared with other sections):
- `_S273_PTY`: a python script written to `$_A6_DIR/s273-ptydrive.py`, shaped like
  §260's driver but without an answer. It runs argv on a `pty.fork`, collects the
  output for at most 90 s (then SIGKILL), and prints `PTYDRIVE_RC=<rc>`. Do not name
  it `pty.py`.
- `_s273_pty CASE [VAR=value …] [-- args]`: the `_a6_launch` body (same env scrub,
  same env), with the launcher run under the driver. It sets `_A6_RC` from the
  `PTYDRIVE_RC` line, or `lost`.
- `_s273_bounded SECS CASE …`: a copy of `_s268_bounded` and `_s268_kill_tree`
  under §273 names (poll loop, no GNU `timeout`), for the real `--start` client.
  Bound: 60 s. A regression is then `hung-60s`, not a 600 s hang.
- `_s273_refused CASE LABEL LOGINTEXT [DLOG]`. It prints nothing on success, else
  what is wrong (use the `test -z "$(…)"` shape of §252):
  - `_A6_RC` is `1`;
  - `CASE/out` holds `Refusing to start LABEL:` and LOGINTEXT;
  - `_a6_agent_args CASE` is empty;
  - with DLOG, `DLOG.fatal` exists;
  - `CASE/out` is non-empty (the probe ran).
- `_s273_started CASE`: `_A6_RC` is `0`, `_a6_agent_args CASE` is non-empty, and
  `CASE/out` holds no `Refusing to start`.

Fixtures. Each case is its own `$_A6_DIR/<case>` HOME, so there are no host
`~/.codex` or `~/.grok` files unless a case writes them. A sandbox file is planted
by `mkdir -p "$(_a6_sandbox C)/grok"` (or `/codex`) before the launch. The
stdin-`/dev/null` launches can run through `_a6_bg`/`_a6_join`, and so can the pty
ones.

Shorthands used below:
- **SUP** = `SANDY_DAEMON_SUPERVISOR=1 SANDY_DAEMON_LOG=$_A6_DIR/C/dlog A6_TERM_ON_DETACH=1 -- --start --workspace $_A6_DIR/C/ws`
- **INT** = `--` with no arguments (an interactive launch)
- **HL** = the default `-p fixture`

Checks:

| # | Case | How | Expect |
|---|---|---|---|
| 273(1a) | codex, none | SUP on a pty | refused, `Codex`, `sandy --login codex`, `.fatal` |
| 273(1b) | codex, none | HL on a pty | refused |
| 273(1c) | codex, none | INT, stdin `/dev/null` | refused |
| 273(1d) | codex, none | the real client: `_s273_bounded 60 C SANDY_AGENT=codex -- --start --workspace …`, stdin `/dev/null` | `_A6_RC=6`, `out` holds the refusal and `refused before it could become ready`, no agent run |
| 273(1e) | codex, none | INT on a pty | started, `out` holds `No Codex credentials found` |
| 273(2a) | codex + `OPENAI_API_KEY` | SUP, stdin `/dev/null` | started |
| 273(2b) | codex + host `$C/.codex/auth.json` | SUP | started, and the sandbox `codex/auth.json` was seeded |
| 273(2c) | codex + sandbox `codex/auth.json` (non-empty) | SUP | started |
| 273(2d) | codex, `SANDY_CODEX_AUTH=api_key`, no key, sandbox `codex/auth.json` | SUP | started (that login reaches codex) |
| 273(2e) | codex, `SANDY_CODEX_AUTH=oauth`, only `OPENAI_API_KEY` | SUP | refused (the key is withheld, #429) |
| 273(2f) | codex + `OPENAI_API_KEY` | HL | started |
| 273(3a)–(3e) | grok, none | as (1a)–(1e) | `Grok`, `grok login`; (3e) holds `No Grok credential found` |
| 273(4a) | grok + `XAI_API_KEY` | SUP | started |
| 273(4b) | grok + sandbox `grok/auth.json` `{"t":1}` | SUP | started |
| 273(4c) | grok + sandbox `grok/config.toml` `[model.m]` / `api_key = "x"` | SUP | started |
| 273(4d) | grok, sandbox `grok/auth.json` a symlink to a non-empty file in `$C` | SUP | refused, and the link and its target are left as they were |
| 273(4e) | grok, sandbox `grok/auth.json` empty | SUP | refused |
| 273(5a) | `SANDY_AGENT=claude,codex ANTHROPIC_API_KEY=sk-fixture-a6`, no codex credential | SUP | refused, names `Codex` and `sandy --login codex`, no agent run, `.fatal` |
| 273(5b) | `claude,grok` + Anthropic key, no grok credential | SUP | refused, names `Grok` |
| 273(5c) | `claude,codex` + Anthropic key, no codex credential | HL on a pty (see note) | started |
| 273(5d) | `codex,claude` + Anthropic key, no codex credential | HL on a pty | refused, names `Codex` |
| 273(5e) | `claude,codex` + Anthropic key + `OPENAI_API_KEY` | SUP | started |
| 273(6) | `opencode`, no provider key, no auth.json | SUP | started, with no `Refusing to start` (decision recorded in section 8) |
| 273(7) | `gemini`, `SANDY_GEMINI_AUTH=oauth`, no OAuth file | HL on a pty | refused, `Refusing to start Gemini:` and `SANDY_GEMINI_AUTH=oauth but no host ~/.gemini/oauth_creds.json` |
| 273(8) | `SANDY_AGENT=codex SANDY_LOGIN_AGENT=codex`, no credential | INT on a pty | started (a login session is never refused) |

Note on (5c): run it **on a pty**, so that the only arm that could fire is the
headless one, and the check proves the first-agent rule rather than tripping
the non-TTY arm. Likewise (5d) on a pty proves that the headless arm still fires
for the first agent.

Every check message names its mutation, in the suite's style:
`(mutation: …; rc ${_A6_RC:-none})`.

### Acceptance mapping

| Brief criterion | Checks | Fake or real |
|---|---|---|
| Each agent with the gap (Codex, Grok): `--start`, headless `-p` and non-TTY with no credential exit non-zero and name the login command | 273(1a)(1b)(1c), (3a)(3b)(3c) | real launcher and real credential code; Docker stubbed |
| `--start` leaves the `.fatal` marker and the client exits 6 | 273(1a)(3a) (marker), 273(1d)(3d) (real client and real supervisor, exit 6) | real client and supervisor; Docker stubbed |
| No container is started (no agent `run`) | the `_a6_agent_args` arm of every refused check | stub `docker` records every `run` |
| With a credential, each launch proceeds as before | 273(2a)–(2f), (4a)–(4c), (5e) | real; Docker stubbed |
| An interactive launch on a terminal with no credential still starts | 273(1e), (3e), and (8) for the login session | real, on a real pty; Docker stubbed |
| In a combo, a missing credential for one agent refuses the daemon launch and names that agent | 273(5a), (5b) | real; Docker stubbed |
| Unverified: Codex's own no-credential screen (host pty rig) | none; carried for the operator | not checkable here |
| *Own:* the refusal keys on what reaches the container | 273(2d), (2e), (4d), (4e) | real |
| *Own:* headless combo refuses only for its first agent | 273(5c), (5d) | real, on a pty |
| *Own:* OpenCode is not refused | 273(6) | real |
| *Own:* Gemini's refusal goes through the helper and keeps its reason | 273(7), plus §252(n) unchanged | real |
| *Own:* §116(6) still proves the attended warning path | §116(6) as edited | extracted function, helper stubbed |

Run the whole section under `set -euo pipefail` with the ERR trap, as the runner
does (`--sections §273`). Compare its `TIMING` line in
`.test_output/latest/host.log` with §272's: about 35 launches at about 1 s each,
four at a time.

## 7. Verification

```sh
bash test/run-tests.sh --only host --sections '§273,§116,§252,§208,§194,§89'
bash test/regen-config-docs.sh --check && bash test/regen-template.sh --check && bash test/regen-doctor.sh --check
bash test/lint-bash32.sh
bash test/run-tests.sh --host-only          # the gate, once, at the end
```

Mutations: on a scratch copy of the tree (`git archive HEAD | tar -x -C <scratch>`),
never this checkout. Run `--sections '§273,§116,§252'` there and confirm that each
mutation fails the named checks:

| Mutation in the copy's `sandy` | Must fail |
|---|---|
| delete the helper call in `load_codex_credentials` | 273(1a)–(1d), (2e), (5a), (5d) |
| delete the `load_grok_credentials` call | 273(3a)–(3d), (4d), (4e), (5b) |
| drop the `[ ! -t 0 ]` arm | 273(1c), (3c) |
| drop the headless arm | 273(1b), (3b), (5d), (7) |
| drop the supervisor arm | 273(1a), (3a) (on a pty) |
| drop the `_sandy_daemon_fatal` call | the `.fatal` part of (1a)(3a)(5a); (1d)(3d) become `hung-60s` |
| drop the first-agent condition from the headless arm | 273(5c) |
| helper always refuses (no `return 0`) | 273(1e), (3e), (8), and the started checks |
| count a symlinked `grok/auth.json` (drop `! -L`) | 273(4d) |
| drop the `-s` guard before the codex refusal | 273(2d) |
| move the codex refusal above the `SANDY_LOGIN_AGENT` return | 273(8) |
| revert Gemini to its own inline refusal text | 273(7) (the `Refusing to start Gemini:` arm) |

Also confirm that each refused check ran its probe: `CASE/out` is non-empty and
`_A6_RC` is numeric (never `lost`).

## 8. Deviations

1. **§116(6) is edited, though the brief does not name it.** It asserts "warns and
   proceeds" with stdin on `/dev/null`, which the brief turns into a refusal. The
   edit stubs the helper so (6) stays the attended case. §273 owns the unattended
   one. A measured full host run with the refusal added fails only this check.
2. **OpenCode gets no refusal.** Research shows sandy cannot know whether OpenCode
   has a credential (provider keys through `SANDY_EXTRA_ENV`, `opencode.json`, a
   local LLM, a sandbox `opencode auth login`, possibly keyless Zen models), and
   nothing shows it parks on a modal. 273(6) pins this so a later change is
   deliberate. The brief allows it ("where the research finds it").
3. **Mirror keeps its own inline refusal** (supervisor or headless, no non-TTY
   arm). Moving it onto the helper would add a non-TTY refusal and need §208(17)
   edited. That is a behaviour change the brief did not ask for. A non-TTY
   interactive Mirror launch already fails at `docker run -it`. Gemini *is* moved,
   so the helper has three callers and step 08 (Antigravity, D11 "refuses through
   step 04's helper") has one entry point.
4. **Headless combos refuse only for the first agent**, Gemini included. Before this
   step Gemini refused for a missing pinned-mode file even when it was not the agent
   a `-p` run starts. That is a loosening, but only where the agent never runs.
5. **Grok's message names `grok login --device-auth`** and the agents guide's Grok
   row says the same, from xAI's own authentication guide (unverified here). The
   `--login grok` error text, which says plain `grok login`, is left alone.

## 9. Out of scope

- **Claude with no credential at all under `--start`** (`CRED_MODE=none`). It is
  probably inert on Claude Code's `/login`, but an in-container `/login` saved in
  `claude/.credentials.json` (rw, with no host file to overlay it) would have to
  count as a credential, and many tests launch claude with no key. Recommend a new
  issue; this step does not touch it.
- Gemini `auto` with no credential at all (it only warns). Gemini leaves in 3.0.0
  (#613).
- A non-TTY arm for Mirror (deviation 3).
- `sandy --login grok`, seeding a host `~/.grok/auth.json`, and wiring
  `SANDY_GROK_AUTH` to mean anything.
- The `--print-schema` Grok `probe_order` value `host_grok_session` (inaccurate:
  sandy reads no host Grok session). Changing an emitted value is a contract
  question, not this step's.
- Antigravity's refusal (step 08 calls this helper).

## Orchestrator additions

Approved by the orchestrator (2026-12-08): the edit to §116(6) in test/run-tests.sh (stub `_sandy_refuse_no_credential(){ :; }` in `_s116_run` and relabel to the attended case). It is unavoidable — the extracted `load_codex_credentials` now calls the helper — and the assertion is unchanged. Flagged to the operator in the step report.

## Operator answers (2026-12-08)

The operator approved the §116(6) edit (stub of `_sandy_refuse_no_credential`, relabelled to the attended case). The operator asked that the `--provision` and `--start` docs describe the new refusal: a `--start` (and therefore `--provision`, which goes through `--start`) of a Codex or Grok workspace — or a combo including one — with no credential that reaches the container is refused with an error naming the agent and its login command, the client exits 6, and no container is left running; how to fix it (`sandy --login codex`, set XAI_API_KEY / grok login, etc.).

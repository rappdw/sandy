# Sandy — Testing Plan

## Automated suite and implementation plan

The test review identified copied implementation logic, failure paths that could count as success, expensive repeated container starts, and acceptance sections omitted from both scheduled and default manual CI runs. The implementation follows this order:

1. Preserve process status and diagnostics; require positive completion evidence. Headless answers require exit zero and an answer line. Acceptance wrappers require a nonempty successful result. Invalid section selectors fail before Docker access. UDP isolation requires a successful public-resolver control before the blocked request can pass.
2. Replace copied algorithms with production-source contract tests for venv detection, LAN refusal, symlinks, cleanup, settings merges, project paths, and headless routing. Keep distinct parser/platform/security variants. Remove tests for obsolete implicit history migrations; current explicit migration tests remain.
3. Exercise the real launcher and generated entrypoint through a deterministic agent in an approved project image. Three launches batch toolchain, mount, local package install/persistence, cross-workspace isolation, LFS, native-addon warning, and tmux checks. Protected fixtures remain host-writable; container writes must fail with EROFS. The five persistent package mounts must appear in mountinfo.
4. Separate selectable groups, isolate fixture state, retain failure output, and record group/section timings. Run the linter self-test once and share its result. Give the dedicated Go CI job ownership of Go race tests.
5. Run all acceptance sections on Sundays and default manual dispatch, retain the shorter weekday profile, require host tools, add macOS contract coverage, and upload diagnostic artifacts.

Steps 1–4 are implemented in the test scripts. Step 5 is applied in `.github/workflows/test.yml` and `.github/workflows/integration.yml`: separate host, macOS contract, container, and Go jobs; full Sunday/default manual integration runs; and retained diagnostic artifacts. The workflow changes still require CI execution to validate them.

| Group | Command | Dependencies and scope |
| --- | --- | --- |
| Harness | `bash test/run-tests.sh --only harness` | Python + Bash; false-pass, logging, and status regressions |
| Contracts | `bash test/run-tests.sh --only contracts` | Python + Bash + Git; Node and jq for both settings branches. Runs every host-run Python file (`CONTRACT_FILES` in `test/suite_runner.py`: production contracts, the Claude usage/statusline helpers, Claude and Codex activity), each in its own process, so the macOS job runs them too and a unittest skip makes the group partial |
| Host | `bash test/run-tests.sh --host-only` | All three host groups; isolated HOME/TMPDIR, Docker/tmux blocked; ShellCheck and other optional tools reported when absent |
| Container | `bash test/run-tests.sh --only container` | Docker host; production image freshness validation/build; local fixtures, no provider keys |
| Proxy | `bash test/run-tests.sh --only proxy` | Go toolchain; race-enabled Go tests |
| Live integration | `bash test/run-integration-tests.sh` | Docker host and applicable provider credentials; acceptance suites and egress modes |

With no flags, `run-tests.sh` runs all five groups. `--list` lists them; `--only` accepts comma-separated names. `--require-tools` makes missing declared tools a hard error. Each group gets a fresh home and scratch directory, so user credentials/config cannot make a test pass. Both runners retain logs in the ignored workspace `.test_output/`, making host-run logs accessible from the mounted container workspace. Each invocation creates a timestamped run directory and removes older managed runs, retaining at most three across both runners. `.test_output/latest/` is a relative symlink to the newest run. Use `--log-dir PATH` for the main suite or `SANDY_INTEG_LOG_DIR=PATH` for integration to override the log root; overrides use the same rotation. `results.json` records main-suite exit codes, durations, skipped counts, and log paths; integration retains its console output as `integration.log` alongside launch/build/acceptance logs. A partial result means checks were skipped; it is not full coverage. Check counts include looped assertions and are not a source coverage percentage.

The host group runs one section of `test/run-tests.sh` per process, several at a time. A section starts at a `section "…"` or `info "N. …"` line in column 0 and runs to the next one; each process runs the preamble, its section and the epilogue, in its own home, scratch and check-log directory, with `/dev/null` on stdin.

| Option | Effect |
| --- | --- |
| `--jobs N` | Run N sections at once. `--jobs 1` runs the whole file in one process, as before |
| `--jobs auto` (default; `SANDY_TEST_JOBS` sets another default) | One worker per CPU, at most 12. Under a cgroup process limit, at most `(pids.max - pids.current - 100) // 100`, never less than 1 (2 or 3 inside Sandy) |
| `--sections 248,§251,9z1` | Run only the sections with these labels (the text before the first `:` or `.` of the title, with or without `§`), one process each. A name that matches no section is an error. Without `--only` or `--host-only` only the host group runs |
| `--list-sections` | Print each section's position, label and title |
| `SANDY_TEST_SECTION_TIMEOUT=SECONDS` | Time limit for one section (default 900). On expiry its process group is killed and the section fails |

Sections start longest first, by the times of the last run (`.test_output/host-section-times.json`, or the same file under `--log-dir`); without that file, by line count. The same file keeps each section's check count, and a section that ran checks last time and runs none now gets a red `⚠ Host group: section (x of y) <label> ran no check` line under the summary. --sections refuses to run when the bash on `PATH` is older than 5 or its version cannot be read, and when the script cannot be split into sections; with `--jobs` above 1 the group instead says why and runs the whole file in one process. Output is held per section and printed in file order, then one summary is printed by the script's own epilogue from the added-up counters, so the console and `host.log` have the same lines as a `--jobs 1` run: `(x of y)` headers with the position in the whole file, check lines, `TIMING` lines, `Host group: N checks passed.`, the provenance line. While sections run and nothing is ready to print, a `[host] n/253 sections finished … running: …` line appears every 10 seconds (console only). A section that stops before its summary (a command failing under `set -e`), reports no result, or times out fails the group: it appears in the failed list as `section (x of y) <label>: <reason>`, the last lines of its output are repeated above the summary, and its script and output are kept as `host/section-NNN.sh` and `.out` in the run directory. A failed check's log is in `host/section-NNN/`. The generated script is the real file with every other section replaced by empty lines, so a line number in an error is a line of `test/run-tests.sh`. Ctrl-C stops every running section and prints what had finished. When the host group runs split, the harness and contracts groups that come before it start at the same time as its sections, each with its own isolated root and log as before, and each holds one of the `--jobs` slots while it runs, so the sections get the rest. Their output goes to their logs until they finish; then each group's block is printed whole, in group order, and the host block (held until then) follows. `results.json` and the suite summary keep the group order. With `--jobs 1`, without the host group, or when another group comes before it, the groups run one after another as before. The host group needs bash 5 or newer on `PATH` and stops with a message naming the version otherwise.

The main runner prints numbered group headings, individual Python test names and outcomes, and each group's result before continuing. The host group's §207 footer ends only that group. After all selected groups finish, a separate summary ends with `SUITE PASSED`, `SUITE COMPLETE WITH SKIPS`, or `SUITE FAILED`. A failed group keeps the overall run failed even when later groups pass; the final banner names each failed group and its log and exits 1. Full tracebacks stay in the group log; `--verbose` also prints them to the terminal. Automated groups and production-contract probes use noninteractive stdin, so terminal-launched tests cannot hang waiting for approval.

The container fixture overrides only the agent executable through the supported project Dockerfile. It does not reconstruct Docker flags, package wrappers, or entrypoint setup. Production builds may still need the network; fixture package installs use local wheels/modules/packages. Network policy remains in live integration (§13/§13b), with the container fixture explicitly using egress mode 0. Real Docker Desktop, interactive TUI behavior, external provider compatibility, and downloaded Python distributions still require the host/manual runs below. A green host run does not establish these properties.

The integration runner (`run-integration-tests.sh`) also isolates `$SANDY_HOME`, seeding only the build cache. It discovers credential environment variables and the original `$SANDY_HOME/.secrets` before isolation, and preserves `$HOME` for OAuth discovery. Host features, config, approvals, and sandboxes are not imported. The OpenCode smoke project selects a model for an available API key (an explicit `OPENCODE_MODEL` wins); its Google configuration references `GEMINI_API_KEY` without copying the secret into the project. Answer checks strip terminal controls but still require a successful exit and the requested answer; provider errors and timeouts alone cannot count as success.

A skipped integration section never fails the run. Under GitHub Actions (`GITHUB_ACTIONS=true`) each skip also prints a `::warning title=Integration coverage::section N: skipped (reason)` annotation, and the run appends a coverage block to `$GITHUB_STEP_SUMMARY`: "Integration coverage incomplete" with the count and list of skipped sections, or "Integration coverage: complete". The codex and gemini OAuth sections (§9, §10) need a host login file, so under Actions they are listed as "not applicable in CI". They print no warning and do not count as incomplete coverage. Outside Actions every skip prints as before. The final line and exit status are the same either way. Guarded by `run-tests.sh §247`.

Replacement map: old runtime §§1–8, 10–11, 13–16, 19, 31–32, 34–35 move to the container group where applicable; the copied Python-download simulation is replaced by a production startup contract. The optional Gemini image smoke checks in §30 are already covered by live integration §6. Copied host algorithms in §§9, 20, 27, 37, 42, 44, 54, 95–96 move to the contracts group. Existing structural, mutation, explicit migration, and distinct security cases remain. §58's Go invocation moves to the proxy group. §161's real tmux check runs inside the container fixture; §162's context exclusion also runs through the real project image build.

## Manual release checks

Tests that require interactive TUI sessions, human observation, or infrastructure not available to automated scripts. Run these after both test suites pass:

```sh
bash test/run-tests.sh              # all groups; Docker + Go on the host
bash test/run-integration-tests.sh  # headless end-to-end, needs Docker + API keys
```

> **Per-RC walkthrough.** Every checkbox below starts unchecked at each RC
> cut — tick items as you verify them *for this RC*. Skip a section only if you
> have no credential/platform for it (note it as skipped rather than ticking it).
> This walkthrough was written for 1.0 and does not yet cover Grok, Mirror,
> named Claude sessions, feature manifests, `--login` or `--rsync`.

---

## Prerequisites

- [ ] Docker running
- [ ] Both automated suites green (`run-tests.sh`, `run-integration-tests.sh`)
- [ ] Fresh install-from-tag verified (`curl … install.sh` pinned at the RC tag builds + launches)
- [ ] API keys available for the agents you intend to test (codex, gemini, claude, opencode)

---

## RC completion tracker

At-a-glance section status. Tick a section here once **all** its sub-checkboxes
above are done (or the section is consciously skipped for lack of a
credential/platform). Detail lives in each section below.

**Agents**
- [ ] 1.1 Codex — OAuth login persists in the sandbox
- [ ] 1.2 Codex — synthkit skills in TUI
- [ ] 2.1 Gemini — interactive session
- [ ] 2.2 Gemini — extensions seeding
- [ ] 2.3 Gemini — synthkit TOML commands
- [ ] 2.4 Gemini — workspace `.gemini/commands/` overlay
- [ ] 2.5 Gemini — `SANDY_GEMINI_AUTH` pinning (see the note in §2.5)
- [ ] 3.1 Claude — interactive session
- [ ] 3.2 Claude — layout migration (v1 → v1.5)
- [ ] 3.3 Claude — `--remote`

**Multi-agent & OpenCode**
- [ ] 4.1 Dual-pane (claude + gemini)
- [ ] 4.2 Arbitrary combos / triple / 4-agent grid
- [ ] 4b.1 OpenCode — provider selection
- [ ] 4b.2 OpenCode — local-LLM passthrough

**Channels & network**
- [ ] 5 Telegram relay (optional)
- [ ] 6.0 Egress — macOS topology spike (if Docker Desktop changed)
- [ ] 6.1 Egress — permissive mode
- [ ] 6.2 Egress — strict mode
- [ ] 6.3 Egress — off, warning
- [ ] 6.4 Egress — SSH-agent interaction (if `SANDY_SSH=agent`)
- [ ] Host reboot — `--stop-all` then `--restore-sessions`, planned and unplanned (#702)

---

# 1. Codex interactive (`SANDY_AGENT=codex`)

## 1.1 OAuth login persists in the sandbox

**Only if you have `~/.codex/auth.json` from `codex login`.**

On first use the host's `~/.codex/auth.json` is copied into the project's
sandbox, read-write, so `codex login`, `codex logout` and token refresh work
inside the container. The sandbox copy wins on later launches; the host file is
never written.

```sh
mkdir -p ~/sandy-test-codex && cd ~/sandy-test-codex
mkdir -p .sandy && echo 'SANDY_AGENT=codex' > .sandy/config
unset OPENAI_API_KEY
shasum -a 256 ~/.codex/auth.json      # note the host file's hash
sandy                                 # interactive launch
```

Inside the TUI, open a shell pane (Ctrl-b then ") and run:
```sh
touch ~/.codex/auth.json              # MUST succeed: the sandbox copy is writable
```

- [ ] Writing to auth.json succeeds inside the container
- [ ] After exit, `~/.sandy/sandboxes/sandy-test-codex-*/codex/auth.json` exists
- [ ] After exit, the host `~/.codex/auth.json` hash is unchanged

> **Automated**: OAuth detection and seeding are tested in `run-integration-tests.sh` §9. This step verifies the interactive TUI against the seeded copy.

---

## 1.2 Synthkit skills in TUI

```sh
OPENAI_API_KEY=sk-REDACTED sandy
```

Inside the codex TUI:
```
/skills
```

- [ ] List includes `md2pdf`, `md2doc`, `md2html`, `md2email`

Test via natural language prompt (codex skills are context, not slash commands):
```
convert /tmp/hi.md to PDF
```

Or test directly in a shell pane (Ctrl-b then "):
```sh
echo -e "# Hello\n\nThis is a test." > /tmp/hi.md
md2pdf /tmp/hi.md
ls /tmp/hi.pdf
```

- [ ] PDF is produced

> **Note**: Codex skills are NOT slash commands — they appear in `/skills` as context that codex uses when answering prompts. To trigger them, ask naturally (e.g. "convert file.md to PDF") rather than typing `/md2pdf`.
>
> **Automated**: synthkit binary availability and WeasyPrint functionality (via `md2html`) tested in `run-integration-tests.sh` §4. This step verifies codex's `/skills` TUI command discovers them and they produce actual output.

---

# 2. Gemini interactive (`SANDY_AGENT=gemini`)

## 2.1 Interactive session

```sh
mkdir -p ~/sandy-test-gemini && cd ~/sandy-test-gemini
git init && echo "test" > file.txt
mkdir -p .sandy
echo 'SANDY_AGENT=gemini' > .sandy/config
echo 'GEMINI_API_KEY=your_key_here' > .sandy/.secrets

sandy
```

- [ ] Launches into tmux, `gemini` prompt appears
- [ ] `what files are in this directory?` lists `file.txt`
- [ ] Exit with Ctrl+D works cleanly

> **Automated**: headless response and sandbox layout tested in `run-integration-tests.sh` §5. This step verifies the interactive TUI experience.

---

## 2.2 Extensions seeding

```sh
cd ~/sandy-test-gemini
echo 'SANDY_GEMINI_EXTENSIONS=https://github.com/gemini-cli-extensions/security' >> .sandy/config
sandy -p "list your available extensions"
```

- [ ] First run shows `[sandy] Installing Gemini extension: <name>` for each extension
- [ ] Second run is a no-op (idempotent)
- [ ] `ls ~/.sandy/sandboxes/sandy-test-gemini-*/gemini/extensions/` shows `security/`

---

## 2.3 Synthkit TOML commands

```sh
sandy
# In the session:
/md2pdf --help
```

- [ ] Gemini recognizes `/md2pdf` and runs the `md2pdf` binary

---

## 2.4 Workspace `.gemini/commands/` overlay

```sh
mkdir -p .gemini/commands
cat > .gemini/commands/hello.toml <<'EOF'
description = "say hi"
prompt = "Say hi"
EOF

sandy
# Inside gemini session, try: /hello
```

- [ ] `/hello` IS visible inside the session (overlay is seeded from host on first creation)

Inside the session, create a new command file, then after exit:
- [ ] New file is NOT in the host workspace dir
- [ ] New file IS in the sandbox overlay dir (`workspace-gemini-commands/`)
- [ ] Host's `hello.toml` is also in the sandbox overlay dir (seeded copy)

Delete the overlay dir and re-launch to verify re-seeding:
```sh
rm -rf ~/.sandy/sandboxes/sandy-test-gemini-*/workspace-gemini-commands
sandy
# /hello should be visible again (re-seeded from host)
```

---

## 2.5 `SANDY_GEMINI_AUTH` pinning

> **⊘ Skipped since v1.0.0-rc1 — upstream deprecation (not a sandy failure).**
> Google retired the free-tier `gemini-cli` OAuth login ("Gemini Code Assist for
> individuals" → `IneligibleTierError`, redirect to Antigravity), so the OAuth
> sub-path cannot succeed for a free-tier account regardless of sandy. Sandy
> loads and forwards the creds correctly; Google rejects them at the tier check.
> Gemini via `GEMINI_API_KEY` (§2.1–2.4) and via Vertex/ADC is unaffected and is
> the recommended path. Tracked: issue #21. Re-enable this section if a valid
> refreshing OAuth tier returns.

```sh
sed -i.bak '/GEMINI_API_KEY/d' .sandy/.secrets
echo 'SANDY_GEMINI_AUTH=oauth' >> .sandy/config
sandy -p "hi"
```

- [~] Uses only the OAuth path — **skipped (upstream: free-tier OAuth deprecated, issue #21)**
- [ ] If no `~/.gemini/oauth_creds.json` (or legacy `tokens.json`) exists, shows "No Gemini credentials found" warning *(still testable — this is sandy's absent-creds path, independent of Google's tier check)*

---

# 3. Claude interactive (`SANDY_AGENT=claude`)

## 3.1 Interactive session

```sh
mkdir -p ~/sandy-test-claude && cd ~/sandy-test-claude
git init && echo "hello" > README.md
sandy
```

- [ ] Normal tmux session, `claude` prompt
- [ ] `/help` works
- [ ] Exit with Ctrl+D

> **Automated**: headless response and sandbox layout tested in `run-integration-tests.sh` §7.

---

## 3.2 Layout migration (v1 → v1.5)

```sh
SB=$(ls -d ~/.sandy/sandboxes/sandy-test-claude-*/ | head -1)
mv "$SB/claude/"* "$SB/" 2>/dev/null
rmdir "$SB/claude"

cd ~/sandy-test-claude && sandy -p "hi"
```

- [ ] `[sandy] Migrating sandbox to v1.5 layout (claude/ subdir)...` appears once
- [ ] Re-running sandy produces no second migration message (idempotent)

> **Automated**: migration logic tested in `run-tests.sh` §29 (4 scenarios). This verifies the live migration with a real sandbox.

---

## 3.3 `--remote`

```sh
sandy --remote
```

- [ ] Launches `claude remote-control` (requires full OAuth; long-lived tokens are rejected by Claude Code with a clear error)

---

# 4. Multi-agent mode (comma-separated `SANDY_AGENT`)

## 4.0 Matrix coverage sign-off (M4 PR 4.3)

This matrix maps out **every** viable agent combination and where each is
covered. It's a *coverage map*, not a to-do list — most cells run unattended in
CI or are already covered by the single-agent sections you walk elsewhere. The
**"You run this RC"** column is the only thing that needs your hands; everything
else is informational.

| Combo | Automated coverage (no action) | Also covered by | **You run this RC** |
|---|---|---|---|
| `claude` | integ §7 (api_key/oauth) | §3 (you're walking it) | — |
| `gemini` | integ §5/§10 | §2 (you're walking it) | — |
| `codex` | integ §2/§9 | §1 (you're walking it) | — |
| `opencode` | integ §11 (provider key) | — | **§4b.1 / §4b.2** |
| `claude,gemini` | run-tests §54 routing + **integ §21** (topology+identity) | integ §16 if creds | **§4.1** (live response) |
| `claude,codex` | run-tests §54 routing + **integ §21** (topology+identity) | integ §16 if creds | **§4.2** (live response) |
| `gemini,codex` | run-tests §54 routing | integ §16 fallback | covered by §4.2 |
| `claude,gemini,codex` | run-tests §54 routing + **integ §21** (topology+identity) | — | **§4.2** (live response) |
| `all` (4 agents) | run-tests §54 + alias-expand + **integ §21** (topology+identity) | — | **§4.2** (live response) |

**Bottom line — the manual multi-agent work for this RC is exactly:**
walk **§4.1**, **§4.2**, and **§4b** below. That's the whole "You run this RC"
column, collapsed (the single-agent rows are done in §1–§3, which you're already
doing). The three sign-off boxes track these.

**Pane count / geometry / agent-order are automated, not manual (#22).**
`test/acceptance-pane-topology.sh` (invoked as `run-integration-tests.sh` §21)
launches each combo above via `--start`, then inspects the *real* tmux session
with `list-panes` and `capture-pane`: it asserts the pane COUNT matches the
combo's arity, the GEOMETRY forms the documented layout (dual horizontal /
left+2-right / 2×2 grid — as relationships between pane coordinates, never
absolute sizes), and the IDENTITY of each pane (which agent is actually
running there, proven via an env-gated `[sandy:pane-agent] <name>` stdout
marker — see `SANDY_TEST_PANE_TAGS` in docs/DESIGN-NOTES.md, "Agent Selection") matches the documented
on-screen position. §4.1/§4.2 below no longer ask you to eyeball any of that —
what's left for a human is exactly what a script can't drive: does a **real**
agent TUI render correctly and respond to a **real** prompt typed into its
pane.

Why the rest needs no action:
- **Headless** multi-agent routes the `-p` prompt to the **first** agent only
  (no panes); `run-tests.sh §54` pins image selection (`sandy-full`) and
  first-agent routing for every row above, unattended, no Docker.
- **integ §16** runs one *live* combo (first available of `claude,codex` →
  `claude,gemini` → `gemini,codex`) end-to-end and asserts the `sandy-full`
  image was used — so one live multi-pane combo is already exercised in CI.
- **integ §21** (above) covers topology/geometry/identity for all four combo
  shapes end-to-end against real Docker + tmux. The reason §4.1/§4.2 still
  need you: **whether an agent TUI actually renders and responds to a typed
  prompt can only be eyeballed in a real TTY** — that's what no script can see
  and you're signing off.
- A combo with no two-agent credential pair → integ §16 prints
  `skip "multi-agent combo (need 2 of claude/gemini/codex credentials)"` — so if
  you lack a pair, note §4.1/§4.2 skipped, same as any other credential gap.
  §21 itself needs no credentials (the agent doesn't need to authenticate for
  its pane to exist and print its marker) so it always runs on a Docker host.

**Single-agent pane tagging** (the `@sandy_pane_agent` pane option, #378) is
not part of the matrix above. It is proven against a live tmux server by
`bash test/host-check-pane-tag.sh`, which is host-only and wired into no suite
(`run-tests.sh §171` covers the mapping with fixtures). It uses a private tmux
socket and refuses to run inside a sandy sandbox. Run it when the daemon or
foreground single-agent tmux commands change.

Sign-off (tick when the manual rows have been walked this RC):

- [ ] §4.1 dual-pane (claude + gemini)
- [ ] §4.2 `claude,codex` / triple / 4-agent grid
- [ ] §4b OpenCode single-agent

## 4.1 Dual-pane launch (claude + gemini)

```sh
mkdir -p ~/sandy-test-multi && cd ~/sandy-test-multi
git init && echo "multi test" > README.md
mkdir -p .sandy
echo 'SANDY_AGENT=claude,gemini' > .sandy/config
echo 'GEMINI_API_KEY=your_key_here' > .sandy/.secrets

sandy
```

> Pane count, geometry, and which agent runs where are verified automatically
> by `test/acceptance-pane-topology.sh` (`run-integration-tests.sh` §21) — see
> the coverage-matrix note above. Nothing to eyeball here beyond the live
> responses below.

- [ ] Each pane has its own prompt
- [ ] Type a question in Claude pane — it responds
- [ ] `Ctrl-B →` to Gemini pane — ask a question — it responds

## 4.2 Arbitrary combos and triple-pane

```sh
# Test claude,codex combo
echo 'SANDY_AGENT=claude,codex' > .sandy/config
sandy
```

> As in §4.1, pane count/geometry/identity are covered by the automated
> harness (§21), for every combo below — nothing to eyeball there.

- [ ] Each pane has its own prompt and responds independently

```sh
# Test all three agents
echo 'SANDY_AGENT=claude,gemini,codex' > .sandy/config
sandy
```

- [ ] Each pane has its own prompt and responds independently

```sh
# Test all four agents (claude + gemini + codex + opencode in 2x2 grid)
echo 'SANDY_AGENT=all' > .sandy/config
sandy
```

- [ ] Each pane has its own prompt and responds independently

---

# 4b. OpenCode interactive (`SANDY_AGENT=opencode`)

## 4b.1 Provider selection

> **A provider key alone is NOT enough.** OpenCode's built-in default model is a
> Google/Gemini one, so with only e.g. `ANTHROPIC_API_KEY` set it ignores your
> key, falls back to that default, and fails on the first prompt asking for
> `GOOGLE_GENERATIVE_AI_API_KEY` (a *different* var from `GEMINI_API_KEY`). You
> must also tell OpenCode which model to use. Sandy warns about this at launch
> (the "state 3" warning). Tracked: issue #24. Two working paths below.

### Path A — env key + explicit model (`OPENCODE_MODEL`)

```sh
mkdir -p ~/sandy-test-opencode && cd ~/sandy-test-opencode
git init -q
mkdir -p .sandy
cat > .sandy/config <<'EOF'
SANDY_AGENT=opencode
OPENCODE_MODEL=anthropic/claude-sonnet-4-5   # match the key you set below
EOF
# put the matching provider key in .sandy/.secrets (or your shell env):
#   ANTHROPIC_API_KEY / OPENAI_API_KEY / GEMINI_API_KEY
sandy
```

- [ ] OpenCode TUI launches without an auth prompt
- [ ] A simple "say hi" prompt returns a response (using the model you named)
- [ ] **Not** expected here: `opencode.json` is *not* created by this path — the
      model came from the `--model` flag, not a config file (see Path B for that)

### Path B — host config (`opencode.json`, sandy "state 1")

```sh
# on the HOST, write a real opencode config selecting a provider/model:
mkdir -p ~/.config/opencode
cat > ~/.config/opencode/opencode.json <<'EOF'
{ "$schema": "https://opencode.ai/config.json", "model": "anthropic/claude-sonnet-4-5" }
EOF
cd ~/sandy-test-opencode && sandy
```

- [ ] Launch shows `[sandy]   Seeded .config/opencode/opencode.json`
- [ ] `~/.config/opencode/opencode.json` exists in the sandbox
      (`~/.sandy/sandboxes/sandy-test-opencode-*/opencode/config/opencode.json`)
- [ ] A simple "say hi" prompt returns a response

> Use `opencode models` inside a session (or the OpenCode docs) for exact current
> model IDs. `SANDY_LOCAL_LLM_HOST` (§4b.2) is a third path ("state 2" — sandy
> auto-generates the config).

## 4b.2 Local LLM passthrough (Linux + Ollama)

**Prereq**: Ollama running on host port 11434 with at least one model pulled (e.g. `ollama pull gemma2:2b`).

```sh
cd ~/sandy-test-opencode
cat > .sandy/config <<EOF
SANDY_AGENT=opencode
SANDY_LOCAL_LLM_HOST=127.0.0.1:11434
EOF
sandy
```

Inside the session, edit `~/.config/opencode/opencode.json` to add an Ollama provider with `baseURL: "http://host.docker.internal:11434/v1"`.

With the egress proxy on (the default), the proxy forwards `host.docker.internal:11434` to the host and no iptables rule is added. To check the legacy proxy-off path as well, repeat with `SANDY_EGRESS=off` (Linux only), which prints:

- [ ] (`SANDY_EGRESS=off` only) `[sandy] Allowed local LLM: <gw>:11434 (host.docker.internal mapped)` appears at launch
- [ ] `curl http://host.docker.internal:11434/api/tags` succeeds inside the container
- [ ] `curl http://192.168.1.1` still fails (LAN block intact)
- [ ] OpenCode answers a prompt using the local model

---

# 5. Telegram relay (optional)

Prereqs: Telegram bot token + your user ID.

```sh
cd ~/sandy-test-multi  # or any agent project
cat >> .sandy/.secrets <<EOF
TELEGRAM_BOT_TOKEN=123:ABC...
TELEGRAM_ALLOWED_SENDERS=your_user_id
EOF
echo 'SANDY_CHANNELS=telegram' >> .sandy/config

sandy
```

- [ ] `[sandy] Telegram channel relay started` appears
- [ ] DM the bot — message appears as keystrokes in the session
- [ ] Messages from unauthorized users are silently dropped
- [ ] After exit: `ps aux | grep channel-relay` finds nothing (cleanup worked)

---

# 6. Egress proxy (`SANDY_EGRESS`) — macOS

The egress proxy is the one feature CI **cannot** cover: GitHub Actions is
Linux-only, and the whole point of M2.7 is to fix macOS network isolation
(finding F2), where iptables is unreachable. This section is the manual macOS
gate. Run it on real Docker Desktop whenever the proxy code, the launcher
network wiring, or Docker Desktop itself changes.

Prereqs: macOS + Docker Desktop, working Claude (OAuth or `ANTHROPIC_API_KEY`).
`SANDY_PROXY_REF` is **not** needed — M2.7 is on `main`, and a published release
(or rc) pins its own version tag for the proxy build. (Only set it if you're
testing an unmerged proxy branch from a local checkout.)

## 6.0 Re-run the topology spike (do this first when Docker Desktop updated)

```sh
bash test/spike/macos-internal-network-spike.sh
```

- [ ] Ends with `GATE: PASSED on macOS.` (all assertions). If it fails, the
      `--internal` two-network assumptions no longer hold on this Docker Desktop
      version — stop and investigate before trusting the proxy.

## 6.1 Permissive mode (`SANDY_EGRESS=permissive`) — closes F2 with zero friction

```sh
cd ~/some-project
SANDY_EGRESS=permissive SANDY_DEBUG_PROXY=1 \
  sandy -p "run: curl -sS -m 8 https://api.github.com/zen; echo ---; curl -sS -m 5 http://192.168.1.1 || echo LAN-blocked"
```

- [ ] `Creating egress-proxy networks (mode=permissive)` then `Starting egress
      proxy sidecar (… @ <ip>)`
- [ ] Launch summary: `Network: Egress proxy (permissive): public internet
      allowed; LAN/host/metadata blocked`
- [ ] The `[debug] probing the agent resolver view` block shows
      `getent … api.anthropic.com → <proxy-ip>` and `curl … http_code=404
      remote_ip=<proxy-ip>` (a real 404 from the API **through** the proxy)
- [ ] The agent runs: the `zen` quote prints (HTTPS through the proxy works
      end-to-end — no `ECONNRESET`)
- [ ] `http://192.168.1.1` fails fast → `LAN-blocked` (**F2 closed**)
- [ ] On exit, no leaked networks: `docker network ls | grep sandy_` is empty

## 6.2 Strict mode (`SANDY_EGRESS=strict`) — allowlist only

```sh
SANDY_EGRESS=strict \
  sandy -p "run: curl -sS -m 8 https://api.github.com/zen; echo ---; curl -sS -m 6 https://example.com || echo example-blocked"
```

- [ ] Launch summary: `Network: Egress proxy (strict): allowlist + …`
- [ ] `api.github.com` (in the default allowlist) reachable → `zen` quote prints
- [ ] `example.com` (not allowlisted) blocked → `example-blocked`
- [ ] Add it back: `SANDY_ALLOW_HOSTS=example.com SANDY_EGRESS=strict …` →
      `example.com` now reachable (approve the passive-privileged prompt if run
      from a workspace `.sandy/config`)

## 6.3 Off (`SANDY_EGRESS=off`) — explicit opt-out; honest warning still fires

Egress **defaults to `permissive`**, so `off` is an explicit opt-out, not
the default. A bare `sandy` uses the proxy — you must set `SANDY_EGRESS=off`
to get the legacy behavior (no isolation on macOS / iptables-only on Linux).

```sh
SANDY_EGRESS=off sandy -p "echo hi"
```

- [ ] The macOS no-isolation warning banner prints (`Network isolation is NOT
      active on Darwin` … `Fix: set SANDY_EGRESS=permissive …`)
- [ ] Launch summary: `Network: Internet + LAN reachable — NO isolation on
      Darwin …`

## 6.4 SSH-agent interaction (if you use `SANDY_SSH=agent`)

```sh
SANDY_SSH=agent SANDY_EGRESS=permissive \
  sandy -p "run: ssh -o StrictHostKeyChecking=accept-new -T git@github.com 2>&1 | head -1"
```

- [ ] A warning notes host-agent signing is unavailable on macOS under the proxy
- [ ] git-over-SSH still tunnels: the `git@github.com` line returns GitHub's
      `Hi <user>! You've successfully authenticated…` **or** a permission line
      (proves the CONNECT tunnel reached github.com:22), not a connection error

---

# Codex session activity (2.9.0, PR #488)

These checks require the **host**. Never run the Docker or Sandy lifecycle commands inside an existing Sandy sandbox.

```sh
SANDY_AGENT=codex bash ./sandy --rebuild --build-only
bash test/run-tests.sh
SANDY_INTEG_ONLY=2,7,9 bash test/run-integration-tests.sh
```

Sections 2 and 9 cover API-key and OAuth Codex launches, respectively; a missing credential skips that path. After a successful answer, each requires a managed-hook history containing working → idle → ended with `agent: codex`, a null `session_name`, and the correct sandbox identity. Section 7 checks Claude's unchanged policy hooks. No Codex user-hook trust bypass is passed.

Additional acceptance in a disposable, fresh Codex workspace:

- Launch the TUI with `SANDY_AGENT=codex bash /path/to/sandy`. Confirm it reaches the input prompt without a hook trust review. Ask for a shell command, then ask for a long-running command and press Esc. The sandbox's `codex/activity/` history should record `Interrupt` as `idle`. A subagent turn should raise and then lower `subagents_active` on the parent's session.
- Compare `/status` and the selected model with activity enabled and disabled (`SANDY_CODEX_ACTIVITY=0`). The hooks-only requirements must leave approval policy, sandbox mode and model unchanged. Repeat with `SANDY_SKIP_PERMISSIONS=false` to exercise the non-default approval choice.
- Relaunch with `SANDY_AGENT_ARGS='-c features.hooks=false'`: expect an activity warning, a usable agent, and no new activity rows. Repeat with `[features] hooks = false` in that disposable sandbox's Codex config. This checks the managed layer respects the operator's feature setting.
- On the host, run a fresh Codex daemon with `--start`, attach with `--attach`, confirm it is usable without a hook-trust review, then use `--stop`. Repeat through a configured `agent_wrapper` that execs its arguments. Do not mark daemon readiness as passed merely because the container exists.

The bare Codex 0.164.0 PTY/exec probes have already established event order and user-layer feature-off/wrapper behavior. The checks above establish the managed mount and its effective configuration; their results must be recorded separately.

---

# Host reboot: `--stop-all` and `--restore-sessions` (2.16.0, #702)

Run on a Linux Docker host, and once on macOS. Never inside sandy.

1. Start three scratch workspaces with `sandy --start`: one plain, one with `--agent codex` whose config names `claude`, one with `SANDY_EGRESS` on.
2. **Planned.** `sandy --stop-all --yes --json`; read `$SANDY_HOME/stopped-sessions` (three lines, `codex` on the second). Reboot. `sandy --restore-sessions --dry-run` (three `restore` lines), then `sandy --restore-sessions --yes --json`: exit `0`, three `restored`; `sandy --print-state` shows the second running codex; `--attach` shows each conversation resumed; the record has only its header.
3. **Unplanned.** Start them again, reboot without `--stop-all`. Before running sandy: `ls -ld ${TMPDIR:-/tmp}/sandy-cred.*` (was `/tmp` cleared?), `docker ps` (did Docker restart the agent containers, and the proxies?), and for each agent container `docker inspect -f '{{range .Mounts}}{{.Source}} -> {{.Destination}}{{"\n"}}{{end}}'` then `ls -ld` each credential source (a directory where a file was means Docker recreated a missing source). Record what the agent pane shows (`sandy --print-state` activity, or `docker logs`). Then `sandy --restore-sessions --yes --json`: three `taken_over`, each usable after `--attach`, and the session-end report of each printed by its take-over.
4. Record the answers to "is `/tmp` cleared at boot" and "what a resurrected agent showed" on the release's tracking issue (#702's open question).

# Cleanup

```sh
rm -rf ~/sandy-test-claude ~/sandy-test-gemini ~/sandy-test-multi ~/sandy-test-codex ~/sandy-test-opencode
rm -rf ~/.sandy/sandboxes/sandy-test-*
docker rmi sandy-claude-code sandy-gemini-cli sandy-codex sandy-opencode sandy-grok sandy-mirror sandy-full 2>/dev/null || true
```

## Antigravity acceptance (2.13.0)

`test/acceptance-antigravity.sh` is the pre-promotion check for the Antigravity agent. Run it on a Docker host, never inside a sandy sandbox (it refuses there):

```sh
GEMINI_API_KEY=... ACC_AGY_LOGIN=1 ACC_AGY_REBUILD=1 bash test/acceptance-antigravity.sh
```

It runs against an isolated `$SANDY_HOME`. Phases: B (image build and `agy --version` against Google's manifest), N (no credential refuses with exit 6), K (`GEMINI_API_KEY`: headless answer, first `--start` reaches agy's prompt with no first-run screen, state across two launches, strict egress hosts), O (opt-in, `ACC_AGY_LOGIN=1`: a real Google sign-in on a terminal), A (opt-in, `ACC_AGY_ADC=1`: gcloud ADC). `ACC_AGY_TIMEOUT` sets the per-headless-launch seconds (default 300). It exits non-zero on any failed check and when no credential phase ran. Report the RESULT line, every FAIL, and the NOTE lines from K3, K4, O2 and O5: they list the hosts strict egress allowed and denied.

---

# Known failure signatures

| Section | Failure signature | Root cause |
|---|---|---|
| 1.1 | Write to auth.json fails (`Read-only file system`) | The OAuth copy is mounted `:ro` instead of seeded into the sandbox read-write |
| 1.2 | `/skills` empty | YAML frontmatter missing or `_sandy_has_codex` block didn't fire |
| 2.1 | `unknown flag --sandbox=none` | Gemini sandbox env var not set correctly |
| 2.4 | File created in the session appears in the host workspace | Overlay mount not applied |
| 3.2 | Migration runs every launch | Migration guard broken |
| 4.1 | Single tmux pane | Multi-agent pane layout not applied |
| 6.1 | `ECONNRESET` / `tlsv1 alert protocol version` | Transparent path double-sends the ClientHello (`up.Write(prefix)` not removed) |
| 6.1 | probe `remote_ip` is a public IP, not the proxy | DNS redirect not taking effect (agent not on sidecar, or `--dns` not applied) |
| 6.1 | upstream dials time out (slow fail) | Proxy booted on the `--internal` sidecar instead of egress (no default route) |
| 6.1 | leaked `sandy_*` networks after exit | `ensure_network` runs before the cleanup trap is armed |
| 6.3 | no warning banner with proxy off on macOS | `apply_network_isolation` wrongly skipped, or banner removed unconditionally |
| 5 | Relay PID left behind after exit | `cleanup()` trap missing `CHANNEL_RELAY_PID` |

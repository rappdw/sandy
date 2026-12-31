# Sandy Specification

**Version**: describes the `sandy` on the branch it ships with; the exact version is `SANDY_VERSION` in the script (`sandy --print-version`)
**Source**: single-file bash script (`sandy`), installer (`install.sh`), egress proxy (`proxy/`, Go), test suites (`test/run-tests.sh`, `test/run-integration-tests.sh`)

Sandy is a self-contained command that runs an AI coding agent (Claude Code, Gemini CLI, OpenAI Codex CLI, OpenCode, or any comma-separated multi-agent combo) in a Docker container with filesystem isolation, network isolation, resource limits, and per-project credential sandboxes. One script, one command, zero configuration required.

### Supported Agents

| `SANDY_AGENT` | Image | Description |
|---|---|---|
| `claude` (default) | `sandy-claude-code` | Claude Code — full feature support (channels, skill packs, synthkit, remote-control) |
| `gemini` | `sandy-gemini-cli` | Gemini CLI — Google OAuth / ADC / Vertex AI / API key auth. **Deprecated in 2.10.0, removal in 3.0.0** (README `## Deprecated`; replacement: Antigravity CLI, `antigravity`, available since 2.13.0). Any launch whose resolved agent set contains `gemini` (alone, in a combo, or via `all`) prints one `warn` line, once per launch, from the credential-loading block (after the `--start` approval pre-pass has exited, so never twice, and never in `--print-schema` / `--print-state` / `--validate-config` output). `GEMINI_MODEL`, `SANDY_GEMINI_AUTH` and `SANDY_GEMINI_EXTENSIONS` report `stability: "deprecated"`, and so does the `gemini` object in `--print-schema`'s `agents[]` (every agent object carries `stability` since 2.10.0; see SPEC_INTROSPECTION.md); `GEMINI_API_KEY` and the `.gemini/` workspace protections are not deprecated |
| `codex` | `sandy-codex` | OpenAI Codex CLI — `OPENAI_API_KEY` (materialized as an ephemeral read-only `auth.json`) or ChatGPT OAuth (seeded into the rw sandbox so an in-container `codex login` persists) |
| `opencode` | `sandy-opencode` | OpenCode (sst/opencode) — provider-agnostic; reads `ANTHROPIC_API_KEY` / `OPENAI_API_KEY` / `GEMINI_API_KEY` natively, plus optional OAuth from `~/.local/share/opencode/auth.json`. Local-LLM passthrough via `SANDY_LOCAL_LLM_HOST`. |
| `grok` | `sandy-grok` | Grok Build (xAI) — installed from `x.ai/cli/install.sh` (prebuilt binary, relocated to `/usr/local/bin`); authenticates headless from `XAI_API_KEY` (or an in-container `grok login` OAuth session in `~/.grok`). Model via `GROK_MODEL` (passed as `-m` when set; unset, grok uses its own default). Not in the `all` alias. |
| `mirror` | `sandy-mirror` | (2.9.0, experimental, #463) Reflection AI's Mirror CLI — installed from PyPI (`uv tool install reflection-mirror`, into `/opt/mirror`) with `ENV MIRROR_SKIP_UPDATE=1`; authenticates from `REFLECTION_API_KEY` (0600 env-file), else a key saved in the sandbox, else the host `~/.mirror/reflection_api_key` seeded into it (0600). **Single-agent only**: not installed in `sandy-full`, and a combo naming `mirror` is refused. Interactive: `mirror --approval-mode auto\|approve [--model M] [--reasoning-effort L] --continue`; headless: `mirror exec --approval-mode … PROMPT`. Model via `MIRROR_MODEL`. Decisions: `decisions/2026-10-20-mirror-agent.md` |
| `antigravity` | `sandy-antigravity` | (2.13.0, experimental, #611) Google's Antigravity CLI (`agy`). Runs in every launch shape: terminal, headless (`-p`), `--start`, `--provision`, non-terminal interactive, the login session `sandy --login antigravity` starts, and a combo (the agent command is §12 "Antigravity command"; its credential is §11 "Antigravity Credentials", `SANDY_ANTIGRAVITY_AUTH`; a launch with no credential that nobody can answer is refused by `_sandy_refuse_no_credential`, a `--start` supervisor writing the `.fatal` marker so its client exits `6`). First-run screens are seeded (§4 "Antigravity first-run seeds", which includes the Terms of Service & Data Use disclosure), and a `--start` pane that does not reach agy's prompt makes `--start` exit `6` (§12 "Antigravity readiness"). It never runs in a combo with `gemini` (both keep their state in `~/.gemini`; refused, see "Multi-Agent Mode"). Its sandbox home is `antigravity/gemini/` and `antigravity/config/` (§4 "Antigravity home"). The image follows Google's release manifest, with no version pinned in sandy (§5 "Phase 2 (alt): Antigravity Image", §17). Not a member of `all`. Under strict egress it adds `www.gstatic.com` (§8 "Per-agent hosts"); agy's telemetry is on and sandy does not disable it (§8). |
| `<a>,<b>[,<c>[,<d>]]` (e.g. `claude,gemini`, `claude,codex`, `claude,gemini,codex,opencode`) | `sandy-full` | Multi-agent combo — one tmux pane per agent, in the order listed |
| `all` | `sandy-full` | Alias for `claude,gemini,codex,opencode` — all four agents in a 4-pane tmux session. **Deprecated in 2.13.0, removal in 3.0.0** (README `## Deprecated`, #635): a launch whose resolved `SANDY_AGENT` is `all` (env, host or approved workspace config, or `--agent all`) prints one `warn` line, once per launch, from the credential-loading block, just before the gemini warning. It is never printed by the `--start` approval pre-pass or in `--print-schema` / `--print-state` / `--validate-config` output. An explicit list, including `claude,gemini,codex,opencode`, never warns. Agents added after 2.12 never join `all`. In 3.0.0 it becomes a hard error naming the replacement |

The previous `both` alias (= `claude,gemini`) was removed in `v0.12`. Using it now exits with an error pointing at the comma-separated syntax.

---

## Table of Contents

1. [Command-Line Interface](#1-command-line-interface)
2. [Configuration System](#2-configuration-system)
3. [Versioning](#3-versioning)
4. [Per-Project Sandboxes](#4-per-project-sandboxes)
5. [Docker Image Build Pipeline](#5-docker-image-build-pipeline)
6. [Skill Pack System](#6-skill-pack-system)
7. [Container Runtime](#7-container-runtime)
8. [Network Isolation](#8-network-isolation)
9. [Protected Files](#9-protected-files)
10. [SSH Agent Relay](#10-ssh-agent-relay)
11. [Credential Management](#11-credential-management)
12. [Session Management](#12-session-management)
13. [Workspace Path Mapping](#13-workspace-path-mapping)
14. [Environment Detection](#14-environment-detection)
15. [Plugin Marketplace Management](#15-plugin-marketplace-management)
16. [Channel Integration](#16-channel-integration)
17. [Auto-Update](#17-auto-update)
18. [Security Model](#18-security-model)
19. [Test Suite](#19-test-suite)
20. [Installation](#20-installation)
21. [File Inventory](#21-file-inventory)

**Appendices (Implementation Detail)**

- A. [Generated File Templates](#appendix-a-generated-file-templates)
- B. [Runtime Parameters](#appendix-b-runtime-parameters)
- C. [JSON Schemas](#appendix-c-json-schemas)
- D. [Platform-Specific Behavior](#appendix-d-platform-specific-behavior)
- E. [Container Launch Assembly](#appendix-e-container-launch-assembly)

---

## 1. Command-Line Interface

### Usage Modes

```
sandy                          # Interactive session (resume last or start new)
sandy -p "prompt"              # One-shot prompt (no interactive session)
sandy --new                    # Force fresh session
sandy --resume                 # Open session picker (claude's; codex: codex resume)
sandy --login codex            # Log codex in for this workspace's sandbox (#428)
sandy --login antigravity      # Sign Antigravity (agy) in for this workspace's sandbox (#611)
sandy --remote                 # Remote-control server mode (headless)
```

### Administrative Flags

| Flag | Behavior |
|---|---|
| `--agent A[,B,…]` | Select agent(s) for this launch (`claude`, `gemini`, `codex`, `opencode`, `grok`, `mirror`, `antigravity` (2.13.0, experimental; never in a combo with `gemini`), comma-combos, or `all` (deprecated in 2.13.0, removal in 3.0.0; warns)). Highest-precedence source for `SANDY_AGENT` — beats env var and both config tiers |
| `--rebuild` | Force rebuild all Docker images |
| `--build-only` | Build images and exit (for CI/prewarming) |
| `--upgrade` | Self-update sandy from GitHub |
| `--version` / `-v` | Print version string (e.g. `1.0.1-dev-a1b2c3d`). `-v` means this only as the sole argument (`sandy -v`); `-v` followed by anything, including `--version`, `--help` or `--print-version`, is the verbose flag below and launches (2.9.0, decision D4a), because those are first-argument fast paths. `--version` prints the version whatever follows it. **Guaranteed format as of 1.7.0 (#159):** stdout is exactly `sandy <full_version>`, byte-for-byte identical to `--print-version`'s `full_version` field — this is a test-pinned identity (`test/run-tests.sh` §93(2)), and the safe way for a consumer to detect "sandy 1.7.0+" before calling `--print-version` (which pre-1.7.0 sandy would silently forward to the agent instead of rejecting). |
| `--help` | Show help text |
| `--print-protected-paths` | List protected files/dirs as `file:`/`dir:` lines (test-harness surface; see §9) |

### Daemon Flags

A daemon session is a detached container (`--restart unless-stopped`) supervised by a re-exec of sandy; it survives the launching terminal, a host reboot and a Docker restart. User guide: `docs/guide/daemon.md`. Readiness, the feature-entry window and named sessions: §12. The exit codes are a consumer contract.

| Flag | Behavior |
|---|---|
| `--start [--workspace PATH]` | Start a detached session for the workspace and return once it is attachable, streaming the supervisor log meanwhile. Idempotent (a live session is a no-op). Interactive-only: rejects `-p`/`--print`. Exit `0` ready; `1` usage (`-p`/`--print` with `--start`) or any failure not classified below; `6` the launch was refused before the container was ready, and the error names the cause: most often an approval, a missing or expired credential (for Codex and Grok, or a combo including one, a `--start` with no credential that reaches the container is refused with an error naming the agent and its login command, and no container is left running; see section 11, "No credential where nobody can sign in"), or a sandbox below the compatibility floor, but also a config, feature, named-session or network-isolation error, or a feature entry that exited inside its startup window; `7` the container is crash-looping, or a feature entry cannot start at all; `8` timed out (600 s, wall clock) waiting for the session, or three probes of its tmux server in a row could not answer (that container is left running); `9` a named Claude session did not come up (the container is left running) |
| `--attach [--workspace PATH]` | Attach an interactive client (last attach wins; a second one displaces the first). Exit `0` the session ended while attached; `3` clean detach, session still running; `4` no such session |
| `--stop [--workspace PATH]` | With a live supervisor: signal it and wait up to 15 s for both the container and the supervisor to exit (the supervisor tears down container, proxy, networks and lock). If the container is still running after 15 s, exit `5`; if the container is gone but the supervisor is still finishing, warn and exit `0`, and a `--start` issued before it finishes finds the workspace locked. With no live supervisor (after a host reboot or Docker restart): stop and remove the agent container, then run the session-end report against the snapshot and record it (§9), and reap orphaned networks and a stale lock directly; the proxy sidecar is left for the next launch's reaper. In every case, including `4`, it prints the workspace's recorded session-end report (if any) on stderr before it exits, after the supervisor has gone, so the report of the session it stopped is included. Exit `0` stopped; `4` no such session; `5` teardown failed |
| `--restart [--workspace PATH] [--json]` | (2.16.0, #730) Restart ONE daemon session with the agent selection it was started with. Order of work, all of it before anything is stopped except the last two steps: (1) find the workspace's daemon container (`sandy.daemon=true`, `sandy.workspace_path`); none, exit `4`; (2) refuse a workspace that no longer exists or that #636 refuses; (3) read the container's recorded agent set (the per-launch marker copy named by `sandy.launch_id`, the same read `--update-sessions` makes; unreadable: a warning naming the cause, and the workspace config's agent decides); (4) run `sandy --build-only --agent <recorded>` once from the workspace (step 20's build locks apply): a required build that failed refuses, a held-back optional rebuild only warns; (5) run the launch's own approval report pass with `--agent <recorded>` (the pass `--approvals` uses, judged as the `--start` below will judge it) and refuse while any gate is pending, changed or refused; (6) `sandy --stop`; (7) wait up to 30 s (`_SANDY_RESTART_LOCK_WAIT_S`, private, env-only, for tests) while the workspace lock's holder is alive, since `--stop` can return while the supervisor is still finishing; (8) `sandy --start --agent <recorded>` (no `--new`, so the conversation resumes). Every child reads `/dev/null`: nothing is ever answered, and `SANDY_AUTO_APPROVE_PRIVILEGED` is honoured exactly as the `--start` would. It never asks whether the agent is busy and has no `--force`: a stop loses whatever lives outside the bind mounts, so a caller asks the agent to save first. All text goes to stderr, in every mode. The last stderr line is always `restart: <reason>` (no `[sandy]` prefix, nothing after it): `restart: restarted` (exit `0`), `restart: no session for <P>` (exit `4`), `restart: refused before stopping (<cause>)` (exit `6`, the session is left running; causes `workspace missing`, `workspace refused: <why>`, `image build failed: <image>: <reason>`, `approvals could not be checked: <error>`, `approval pending: <gate>[, ...]`), `restart: stop failed (exit N)` (exit N, `--start` not run), `restart: start failed (exit N): <cause>` (exit N, the session is stopped; a line before it gives the `--start` command, except for `9`, where the container is left running). An unknown argument, `--workspace` with no value, or an unreachable Docker prints one `[sandy]` line on stderr naming the cause and exits `1`, with no `restart:` line and no document. With `--json` stdout carries one document and nothing else (SPEC_INTROSPECTION.md, `--restart --json`); `<P>` is the canonical workspace path, or the argument as given when the directory is gone |
| `--ack-report [--workspace PATH]` | (#554) **Filesystem-only.** Prints the workspace's recorded session-end report (`$SANDBOX_DIR/.session-end-report`, §9 "Daemon sessions: the recorded report") on stdout, then deletes it. It first renames the record aside (a `mktemp` name beside it; a link at that path moves as itself, never followed) and prints and deletes only what it renamed, so a block a session appends meanwhile goes to a new record and stays pending. A directory at that path is refused. Exit `0` when the record it found is removed (or there was none), `1` when it cannot be moved aside. |
| `--stop-all [--dry-run] [--yes] [--json]` | Enumerate every daemon session on the host and stop each with the same teardown. Needs only a reachable Docker daemon. A TTY without `--yes` asks; non-interactive without `--yes` exits `1`. Exit `0` all stopped, none found, or the prompt answered no (nothing stopped); `1` any stop failed. **The record (2.16.0, #731):** it keeps `$SANDY_HOME/stopped-sessions`, a private text file (not a contract; mode `0600`), listing the sessions it stopped: line 1 `# sandy stopped-sessions v1`, line 2 exactly `# written by sandy --stop-all <version> at <UTC>; private to sandy, not a contract` (`<UTC>` is `date -u +%Y-%m-%dT%H:%M:%SZ`, taken once per run), then one `<session><TAB><agents><TAB><workspace>` line per stopped session in stop order (`<agents>` is the selection recorded in the session's per-launch marker copy, read before the stop, comma-joined in spawn order; no field is empty, an unknown session or selection is `-`; a workspace label that is not an absolute path on one line is not recorded, with a warning). The record is replaced with `mktemp` + `mv` (a link at the path is removed, never followed; a directory is refused with a warning) after each successful stop, so it always lists exactly the sessions the latest run that stopped something has stopped so far, and a run that stops nothing (an empty fleet, every stop failed, `--dry-run`, a declined prompt) leaves it as it was. A session whose stop failed is not in it. A write failure warns once and changes no result or exit code. **`--json`** prints one document of per-session results on stdout (see SPEC_INTROSPECTION.md, `--stop-all --json`); every other line goes to stderr under `--json`, and without it text stays on stdout. `--json` with `--dry-run` is refused (exit `1`, no document). No busy or idle check is made: a stop loses what lives outside the bind mounts. `sandy --restore-sessions` reads the record (2.16.0, #732) |
| `--restore-sessions [--dry-run] [--yes] [--json]` (2.16.0, #732) | Start the sessions `$SANDY_HOME/stopped-sessions` records again, and take over every daemon container that has no live supervisor. It must be the first argument; it needs only a reachable Docker daemon (else exit `1`, `--restore-sessions requires a reachable Docker daemon.`). **Classification** (one `docker ps --filter label=sandy.daemon=true`; no `docker exec`, no tmux, no activity probe): a recorded session with no daemon container is a **restore**; a daemon container whose `sandy.daemon_pid` is not a live supervisor for its workspace (the test of the 2.9.0 paragraph below: digits, alive, and a `sandy --start --workspace W` command line) is a **take over**, whether the record lists it or not; a recorded session whose container has a live supervisor is **already running**; a supervised container the record does not list is left alone and appears nowhere. Two containers carrying one workspace: the first is acted on and the second named (`Daemon containers <id12> and <id12> both carry the workspace <path>; acting on <first> only and leaving <second> alone.`); a container with no `sandy.workspace_path` label is named (`Daemon container <id12> has no sandy.workspace_path label; leaving it alone.`) and appears in no result. A restore or take-over whose workspace is not a directory, or that the workspace judge refuses (#636), is a **skip**, named. The record is read by the rule in its comment (`_sandy_stopped_sessions_read`: reject unless line 1 is exactly `# sandy stopped-sessions v1`; skip `#` and empty lines; three non-empty tab-separated fields; `-` means unknown); an unreadable file or a malformed line is named in a warning, the readable lines still run, and each yields a `failed` result with `session` and `workspace` `null` (`stopped-sessions could not be read: <cause>`, or `unreadable record line N`), so the exit is `1`. **Order of work:** the plan on stderr (`sandy --restore-sessions: N session(s)`, one `  - <session> <workspace>: <action>` line each, the action `restore (agents: LIST)`, `restore (agents: workspace config)`, `take over`, `already running` or `skip (WHY)`); `--dry-run` stops there (`--dry-run: nothing started, stopped or built.`, nothing built, started, stopped or rewritten); a TTY is asked `[sandy] Restore N session(s): start S, take over T? [y/N]` (anything but `y`/`yes` ends with `Aborted - nothing started or stopped.` and exit `0`), off a TTY it needs `--yes` (`Non-interactive; pass --yes to restore sessions without a prompt.`, exit `1`, no document, nothing changed); then **the build pass**, one `sandy --build-only --agent <sorted set>` child per agent set (an unknown set is its own group with no `--agent`; the representative is the first take-over whose proxy sidecar exists, else the first member), run in the representative workspace through the single-flight locks and read with the `--update-sessions` report reader, before any session is started or stopped (a group whose required build failed has its sessions skipped, `image build failed: <image>: <why>`; a held-back rebuild goes on and is named). A group whose first member does not run the egress proxy leaves a stale `sandy-proxy` image to the first proxy-using `--start`, which builds it within its readiness budget (a known limit). Then, **one session at a time**: a restore re-judges its workspace, checks its stored approvals with the recorded agent (the report pass `--approvals` uses; a gate that is pending, changed or refused skips it, `approval pending: <gates>`, and nothing is answered) and runs `sandy --start --workspace W --agent <recorded>` (none when the record has `-`: the workspace config chooses, with a warning); a take-over runs `sandy --restart --workspace W --json` and reads its document. Every child reads `/dev/null`, has no fd 3, and inherits the caller's `SANDY_AUTO_APPROVE_PRIVILEGED` unchanged: the command never sets it. **The record is edited, not replaced:** once a session is running (`restored`, `taken_over`, or `already_running` for a recorded one) the lines for its workspace are removed from the record as it is at that moment (`_sandy_stopped_sessions_drop`; header and other lines kept, the header stays when the last line goes); a skipped or failed session stays, to be tried again. A take-over is a stop: whatever the container held outside the bind mounts is lost (no busy check). **Results** (`--json`, SPEC_INTROSPECTION.md): `restored`, `taken_over`, `already_running`, `skipped`, `failed`; under `--dry-run --json` the planned values `restore`, `take_over`, `already_running`, `skip`. **Exit:** `0` when every session ended running (including none), `1` on any `skipped` or `failed` result or a refusal. A declined prompt exits `0` with `results` `[]`, unless the record was unreadable or had a malformed line: the `failed` objects for those are kept and the exit is `1`. Under `--dry-run` the exit is `1` only when a `failed` result is present. Every text line goes to stderr in every mode; `--json` prints one document on fd 3 (the caller's stdout), written last |
| `--update-sessions [--workspace PATH] [--dry-run] [--yes] [--idle-for MIN] [--rebuild] [--json]` | Fleet image refresh and rolling restart: sessions are grouped by the agent set their container recorded at launch (the `agents` of the per-launch marker copy named by `sandy.launch_id`, read like `--print-state` reads `container_workspace_path`; sorted, so `claude,codex` and `codex,claude` are one group), and **once per group** the orchestrator runs `sandy --build-only --agent <recorded set>` from one representative session's workspace (the first member with an egress sidecar, else the first), so an image is checked and built once however many sessions share it (2.16.0, #729). A session whose set cannot be read (a container from a sandy older than 2.14.0 has no `sandy.launch_id`; or no readable marker copy) is its own group with no `--agent`, so its workspace config decides, and a warning names it and the cause. Then it compares the running agent **and** proxy image ids with the fresh ones, and `--stop` + `--start` the stale ones. `--dry-run` still refreshes images but never stops or starts anything. Exit `0` unless a restart (`--stop` + `--start`) failed, or there is something to restart and the run has no `--yes` off a terminal (both `1`; with nothing to restart, or under `--dry-run`, it exits `0` first, unless a required build failed, below). A group whose image build fails is reported (`Build failed for <session>` and the tail of its build log), its sessions are skipped, and the run goes on to the other groups; **since 2.16.0 (#729, D29) a required build that failed makes the run exit `1`, with or without `--json`, on every path after the build pass** (dry run, nothing to restart, a declined prompt, restarts). A held-back optional rebuild (a failed rebuild with an image in place, the failed-rebuild backoff, unreachable build resources with an image in place) and a skipped session (missing or refused workspace) stay exit `0`. **A restart starts the session with its recorded agent selection** (`--stop` then `--start --agent <recorded set>`), so a session started with `--agent X` in a workspace whose config names `Y` comes back as `X`; a session with no recorded selection is restarted with its workspace config's agent, as before. **`--json`** (2.16.0, #729) prints one document on stdout, `{"schema_version":4,"results":[{"image","sessions","result","reason"},...]}`, one entry per image (`sandy-base`, `sandy-proxy` when a group runs the proxy phase, each agent image) with `result` `built`, `current`, `held_back`, `failed` or `skipped`, and everything else (plan table, progress, warnings) on stderr; the shape is in SPEC_INTROSPECTION.md. Each `--build-only` child reports what each of its build phases did through a private report file (`_SANDY_UPD_BUILD_REPORT`, internal, env-only, set only by the orchestrator on its child, and by `--restart` on its own `--build-only` child), never by parsing the child's log. The child's exit status reaches the orchestrator through a done-marker written on every path (also on `TERM`/`HUP`, as a failure); if bash's job table shows the child gone and no marker appears within 3 polls, the orchestrator says the refresh `ended without reporting a result` and counts it as a failed build, so the run always ends (#546; before, a failing child under the inherited `set -e` skipped the marker and the run hung). Text read from a child's build log (the heartbeat's phase, the failure tail, a repeated rebuild warning) is reduced to printable ASCII (an em dash becomes `-`) before it is printed (#547); so are the container, supervisor and proxy log dumps of a failed `--start` or launch. Guarded by run-tests §254 |
| `--provision [--workspace PATH \| --all] [--dry-run] [--yes]` | Create a sandbox by running the real launch path once: start a detached session, confirm it is up, stop it. A no-op (exit `0`) for a workspace with a live session. Single workspace: exit `0` after the start and stop succeed (it does not re-check `pip/`), and also `0` when it cannot confirm the session that came up is its own, which it then leaves running; any failed `--start` (including `6`) or failed `--stop` exits `1`; because it goes through `--start`, a Codex or Grok workspace (or a combo including one) with no credential that reaches the container fails the same way, exit `1` with the refusal naming the agent and its login command (`sandy --login codex`; for Grok `XAI_API_KEY` or `grok login --device-auth`), and no container is left running (section 11, "No credential where nobody can sign in"). `--all` covers every existing sandbox that lacks the launch-created state (`pip/`); a sandbox whose workspace is gone is named and counted unprepared; `--all` exits `0` only if every targeted sandbox ends with that state in place |

### Maintenance Flags

Same pre-preflight family as the introspection flags below — these run before config load, mutex acquisition, or any image build, needing only a reachable Docker daemon. Human-readable stdout (action verbs), not introspection JSON.

| Flag | Behavior |
|---|---|
| `--prune-orphans [--dry-run]` | Reap orphaned `sandy_*` networks (dead-owner, no attached container) and exit. `--dry-run` lists the networks it would reap (`Would reap N orphaned sandy network(s):` then one `  - <name>` line each) and removes nothing. Any other argument (including `--yes`, which has no prompt to answer, and `--workspace`) prints `--prune-orphans: unrecognized argument: <arg>` on stderr and exits 1 before any Docker call. Exit 0 (including "found none"), 1 if Docker is unreachable or an argument is unrecognized. |
| `--gc [--dry-run] [--yes]` | One-shot global reclaim (#36, milestone 1.3.0): dead-owner `sandy-*`/`sandy-proxy-*` containers (recognised by what they run, not by their image's current tag, 2.13.1, #679), orphaned `sandy_*` networks (delegates to the same lister/reaper `--prune-orphans` uses — one gate, no drift), orphaned per-project images (`sandy-project-<x>`), orphaned skill-pack images (`sandy-skills(-base)?-<x>`), and dangling sandy images (`<none>:<none>` scoped via the `sandy.managed=1` build label). Prints a plan, then: nothing to reclaim → exit 0; `--dry-run` → prints the plan and exits 0 before any confirm; `--yes` skips the interactive y/N; a TTY without `--yes` is prompted; non-TTY without `--yes` errors and exits 1. Reap order: containers → networks → project images → skills images → dangling images last. Exit 0 on success, 1 if Docker is unreachable or an unrecognized sub-argument was given. See "Unified Resource Reclaim (`sandy --gc`, #36)" in §5 for the container-liveness predicate and provenance-label details. |
| `--reset-sandbox [--workspace PATH \| --all] [--keep-history \| --purge-history] [--keep-approvals] [--dry-run] [--yes]` | (HF-incident Issue 5) **Filesystem-only** — no Docker, no config load, no mutex acquisition. Rebuilds ONE project's sandbox from a known-good skeleton: resolves the target workspace (default cwd) via the same `pwd -P` → `basename-<8-char-sha256>` scheme the launch path uses, refuses while a live session holds the workspace mutex, prints a plan (each persistent entry with its `du -sh` size), then destroys everything in the sandbox dir EXCEPT `WORKSPACE.json` (lineage, always preserved), `agent-args.<agent>` files, — with `--keep-approvals` — the approved-symlinks list and the gitdir approval (E.8), and — with `--keep-history` — `claude/projects/` (emptying `claude/` around it). `--keep-history` keeps **only** `claude/projects/`: with it, the plan also lists under *NOT kept by --keep-history* every destroyed entry that is not one of sandy's own regenerable caches/launch bookkeeping (the rest of `claude/`, other agents' homes, anything a host-side tool keeps in the sandbox), derived from what is present rather than from a list of consumer directory names (#333, 2.4.0); a dry run with the history question unanswered shows the same list; the next launch re-materializes `pip/uv/npm/go/cargo` + agent state from scratch. `--dry-run`/`--yes`/non-TTY discipline matches `--gc`. (2.12.0, #596) A git dir the sandbox's sessions share with another session's (a superproject and its submodule checkout) is named in the plan with the other holder (*Shares git dirs with another session; their commondir seed and file locks stay, for the last of them to release:*); since the reset asks no Docker it releases nothing through the git dir holds and leaves the sandbox's entries in them, which the next session to end prunes once their container is gone; what sandy set in a held dir is listed in the hold, so the last holder still releases it. Exit 0 on success, 1 on a live-lock refusal, a nonexistent workspace, or non-TTY without `--yes`. |
| `--remove-sandbox [--workspace PATH \| --sandbox NAME \| --orphans] [--dry-run] [--yes]` | (#178) **Filesystem-only** (a reachable Docker is used only as a best-effort container-liveness guard; absent Docker fails open). Permanently DELETES a sandbox directory — preserves NOTHING, including `WORKSPACE.json`, unlike `--reset-sandbox`. Three mutually exclusive selectors: default/`--workspace PATH` (workspace must still exist; identical resolution to `--reset-sandbox`), `--sandbox NAME` (targets a sandbox whose workspace is already gone; validated as a single safe path segment), `--orphans` (every sandbox whose recorded `workspace_path` no longer exists — conservative predicate, see `docs/DESIGN-NOTES.md`). More than one selector is an error. Also reaps the sibling lock dir and the per-workspace approval files, including the `.sandy/`-created-by-a-session record (keyed on the 16-char workspace-path hash, distinct from the sandbox name's 8-char hash). Makes the sandbox tree owner-writable (`chmod -R u+w`, no symlink following) before deleting it, so read-only content such as Go's module cache (0444 files in 0555 directories) cannot stop the removal partway; a tree that still cannot be removed (e.g. files owned by another user) is an error naming the directory, exit 1, before the lock, feature-instance and approval reaping. **Records the removal first (2.17.0, #740):** for each feature whose selection record (`.selected/<slug>`) or instance tree (`instances/<slug>`) names the sandbox, it writes a `removed` entry (`{slug, at}`, UTC time the removal of that sandbox started) into that feature's `selected.json` **before** it deletes anything of the sandbox (Appendix C.10); if that cannot be written it errors naming the cause, exits 1 and deletes nothing of that sandbox. The plan's per-feature `NOTE` states how many files a non-empty instance tree holds (`N files will be destroyed`) and that the removal will be recorded. `--reset-sandbox` and `--dry-run` record nothing. Refuses/skips on a live workspace lock or a live `sandy-<name>`/`sandy-proxy-<name>` container (exact match) — single-target modes hard-error, `--orphans` skips and continues. `--dry-run`/`--yes`/non-TTY discipline matches `--gc`. Exit 0 on success (including "nothing to remove"), 1 on an invalid `--sandbox` name, two selectors, a nonexistent target, a live-lock/container refusal in single-target mode, or non-TTY without `--yes`, or a sandbox tree that cannot be removed, or a removal that cannot be recorded in a feature's `selected.json`. See "`sandy --remove-sandbox`" in `docs/DESIGN-NOTES.md`. |
| `--rsync <dest_host> [--workspace PATH] [--dest-workspace PATH] [--dest-sandy-home PATH] [--no-workspace] [--exclude PATTERN]... [--dry-run] [--yes]` | (#374) **Filesystem-only**; needs `ssh` and `rsync` on both ends. **Copies** this workspace's sandbox to `dest_host` (source untouched) under the name the destination computes from its own canonical workspace path, which defaults to the same path relative to `$HOME` (override `--dest-workspace`; `~` is expanded on the destination, and a relative path is taken under the destination `$HOME`). **The workspace itself (#509):** when no directory exists at that path, the workspace is copied FIRST, whole (`.git`, untracked and ignored files; plain `rsync -a`, so symlinks arrive as links; no `--delete`, no `--numeric-ids`, no `.gitignore` filtering), as a new directory: the last path component is created with `mkdir` (not `-p`) immediately before the transfer, so one that appeared since the probe fails it; the sandbox is named for the canonical path the new directory will have, computed before the copy from its deepest existing ancestor (`_SANDY_RSY_CANON_SH`, which refuses a relative path, a `.`/`..` component, or a component that exists but is not a directory), and re-checked with `pwd -P` after it. A workspace that already exists there is never written to (the plan says so); `--no-workspace` copies the sandbox only and keeps the requirement that the workspace already exist. `--exclude PATTERN` (repeatable; rsync syntax, relative to the workspace root, passed as `--exclude=PATTERN`) keeps paths out of the workspace copy; on a CPU architecture change `/.venv/` and `node_modules/` are excluded too; an `--exclude` given when the workspace is not copied is warned about. The plan's `Workspace copy` line names the case, the size before excludes and the excludes, and `Workspace creds` names `.env`, `.env.*` (top two levels, `.git`/`node_modules` pruned) and `.sandy/.secrets` when present. A failed workspace copy copies no sandbox and names the partial directory left on the destination; a workspace path outside `^/[A-Za-z0-9._/@+-]+$` is refused for the copy (it reaches the remote shell as `host:path`). Approvals are keyed on the workspace-path hash, so privileged keys in a copied `.sandy/config` or `.secrets` prompt again on the destination. The destination `SANDY_HOME` is `${SANDY_HOME:-$HOME/.sandy}` as seen by a non-interactive `ssh` shell (override `--dest-sandy-home`). Rewritten for the destination: `WORKSPACE.json` (`sandbox_name`, `workspace_path`; lineage kept), the sandbox's `.claude.json` (read from `claude/.claude.json` when that is a regular file, else from the pre-2.7 sibling `<name>.claude.json`; written to the destination as the sibling `<new-name>.claude.json`, and its `projects` key moved to the new container path via node, else jq, else copied unchanged with a warning), and `claude/projects/<dir>` (renamed when the container path changes, using Claude Code's rule `replace(/[^a-zA-Z0-9]/g,"-")`; a non-ASCII path without node is copied unrenamed and reported). Not copied: `sandy-session.json`, `gemini-system-settings.json`, `relay-state/`, `feature-state/`, `agent-args-composed/`, `launch/`, `proxy.log`, `.protected-existed-at-launch` (and, 2.11.1, `.protected-provisional/`, a provisional report's kept snapshots), `claude/sessions/`. Skipped: `venv/` when the container path changes; `cargo/ go/ npm-global/ pip/ uv/ venv/` when `uname -m` differs (`aarch64`≡`arm64`, `amd64`≡`x86_64`). Credential-bearing files (matched by name under `codex/ grok/ gemini/ opencode/ mirror/ antigravity/` (2.13.0; the names include `*secret*`, which names agy's `plugin-secrets.json`), plus a non-empty `claude/.credentials.json`) are copied and listed in the plan. Refuses (exit 1): a live workspace lock or running `sandy-<name>` container (under `--dry-run` the plan still prints, followed by a warning that a real run would refuse); an existing sandbox or `.claude.json` of that name on the destination; a missing destination workspace under `--no-workspace` (without it a missing workspace is copied, see above); a destination workspace path that cannot be created (`_SANDY_RSY_CANON_SH` refuses it); a workspace outside `$HOME` without `--dest-workspace`; a source or destination workspace sandy refuses (§4 "Workspaces sandy refuses": `$HOME` or a directory holding it, `$SANDY_HOME` or a directory in or holding it, judged before any `ssh` here and from the probe there); a host starting with `-` or outside `[A-Za-z0-9._@-]`; a destination `SANDY_HOME` outside `^/[A-Za-z0-9._/@+-]+$`; a destination sandy whose major is below the sandbox's created major; non-TTY without `--yes`. `--dry-run` prints the plan and exits 0. A sandbox with no `.sandy_created_version` warns that this major check was skipped. Exit 0 only after the copy re-verifies on the destination. See `--rsync` under "Maintenance family" in `docs/DESIGN-NOTES.md`. |
| `--rsync-from <src_host> [--workspace PATH] [--src-workspace PATH] [--src-sandy-home PATH] [--no-workspace] [--exclude PATTERN]... [--dry-run] [--yes]` | (#409) The reverse of `--rsync`, run on the machine that wants the copy: **pulls** `src_host`'s sandbox for this workspace, using only outbound `ssh`/`rsync` from here. The local workspace is `--workspace`, else `$PWD`. **The workspace itself (#509):** a `--workspace PATH` that does not exist here (a relative one is taken under `$PWD`) is pulled too, whole, the same way and with the same `--exclude`/architecture excludes, plan lines and refusals as `--rsync`: into a hidden sibling `.sandy-rsync-from.<basename>.<pid>` of its final path, renamed into place only after the sandbox has also been fetched and rewritten, immediately before the sandbox's own rename, and only if nothing has appeared at that path (a failed pull installs neither; the EXIT trap removes both stages, each step `|| true`). An existing local workspace is never written to; `--no-workspace` keeps the requirement that it exist; the source defaults to the same path relative to `$HOME` on the remote (`--src-workspace`; `~` expanded there), and the source `SANDY_HOME` to `${SANDY_HOME:-$HOME/.sandy}` in a non-interactive `ssh` shell (`--src-sandy-home`). Two `ssh` round trips: the first resolves the remote paths, and the name is computed **here** from the remote canonical path. The second reports what is there (existence, `.claude.json`, `.sandy_created_version`, a live lock pid or running `sandy-<name>` container, the history count, credential files by name, size). The same rewrites as `--rsync`, computed for **this** host: the directory is named for this host's canonical path; `WORKSPACE.json` is rewritten with its lineage kept; `.claude.json` gets its `projects` key moved; `claude/projects/<dir>` is renamed when the container path changes. The never-copied list, the architecture skip and the credential patterns are shared with `--rsync` (`_SANDY_RSY_NEVER`, `_SANDY_RSY_ARCH_DIRS`, `_SANDY_RSY_CRED_*`). The copy is fetched into a hidden `$SANDY_HOME/sandboxes/.rsync-from.<name>.<pid>` directory, rewritten there, and renamed into place only after every transfer succeeded (the EXIT trap removes it otherwise), so a failed pull installs nothing. Refuses (exit 1): a live lock pid or running container for the source on the remote (under `--dry-run` the plan still prints, then says a real run would refuse); a sandbox or `.claude.json` of that name **here** (checked again right before the rename); a missing source workspace or sandbox on the remote; a workspace outside `$HOME` without `--src-workspace`; a workspace here or on the remote that sandy refuses (§4 "Workspaces sandy refuses": `$HOME` or a directory holding it, `$SANDY_HOME` or a directory in or holding it, judged before any `ssh` here and from the probe there); a host starting with `-` or outside `[A-Za-z0-9._@-]`; a source `SANDY_HOME` outside `^/[A-Za-z0-9._/@+-]+$`; a sandbox created by a newer sandy major than this one; non-TTY without `--yes`. `--dry-run` prints the plan and exits 0. Exit 0 only after the local copy verifies. Guarded by `run-tests.sh` §187. **Transport (both directions):** every `ssh` runs with `-T` and every `rsync` with `-e "${RSYNC_RSH:-ssh} -T"`, so a host whose `ssh_config` sets `RequestTTY yes` gets no "Pseudo-terminal will not be allocated" line per transfer, and a caller's `RSYNC_RSH` (a port, an identity) is kept with `-T` appended; the §154/§187 stubs refuse any call without `-T`. |
| `--unlock [--workspace PATH] [--dry-run]` | (2.9.0) **Filesystem-only.** macOS: clears the user-immutable flags (`chflags uchg`) a launch set on the workspace's (and its gitdir's) most sensitive protected files (§9 "macOS lock") when its session ended without clearing them. Reads `$SANDBOX_DIR/.uchg-locked` and clears only its `locked` entries, each on the same file (same inode, ctime unchanged since sandy set it) reached through no link; a `preset` entry (a flag the user had set) is never touched; an entry whose path now holds another file is dropped with a warning; one whose path now passes through a link is kept and named. Refuses (exit `1`) while a session of the workspace holds its launch lock, while a daemon container of the workspace is running, with or without its supervisor, or (2.11.1, #584) while the workspace's container `sandy-<sandbox>` may still exist (a terminal session's container that outlived its teardown has no daemon label; `_sandy_container_gone`, so a Docker that cannot be reached counts as "may still exist"; skipped when there is no `docker` command). When the container is there (inspect prints an id) the refusal names it and `docker rm -f sandy-<sandbox>`. When Docker cannot be reached (inspect fails with anything but "no such container/object"), neither that nor the next launch can help until it answers, so the refusal says Docker could not be reached and prints, for each `locked` entry of the record, the command that would clear it, `chflags -h nouchg <path>` (`%q`-quoted), for the user to run by hand once they know no container of the workspace is running; an entry that fails a check the unlock itself applies (unreadable, gone, a link or reached through one, a different inode, the flag no longer set, a ctime that moved) gets a line saying why instead (`_sandy_uchg_manual_lines`, read-only). Nothing is unlocked in either case. It also refuses (2.12.0, #596) while another running session holds a git dir of the workspace (a superproject and its submodule checkout share `.git/modules/<sub>`), naming the dir and that session's container and workspace (`_sandy_hold_others`); otherwise it releases through the git dir holds as a session end does (`_sandy_release_session_protections`). No `--yes`: it only restores the files' normal state. Exit `0` when no lock of sandy's is left (including none to begin with), `1` otherwise. |
| `--doctor [--fix] [--yes]` | (#124) Standalone host + runtime readiness check. Two sections: HOST runs the embedded `doctor.sh` body (see "`sandy --doctor`" in `docs/DESIGN-NOTES.md` for the heredoc-mirror mechanism); RUNTIME reuses sandy's own predicates verbatim — running-container image staleness (`_sandy_image_stale`), proxy image age, orphaned Docker resources (networks/containers/project images/skills images/dangling images — the same DEC-4b listers `--gc` uses), workspace-lock sanity, a read-only orphaned-sandbox count (never remediated here — see `--remove-sandbox --orphans`), and **below-floor sandboxes**: each sandbox whose `.sandy_created_version` the launch's own `_sandbox_compat_classify` puts below `SANDY_SANDBOX_MIN_COMPAT` (so the launch will refuse it) is listed with its created version, followed by the migration command `sandy --reset-sandbox --all --keep-history --yes` and the upgrade-guide URL (unknown or invalid versions stay silent, because the launch only warns there; never touched by `--fix`). When Docker is unreachable, the Docker-backed checks are replaced by one `skipped: docker unreachable` warning and the filesystem checks (stale locks, orphaned sandboxes, below-floor sandboxes) still run. Every RUNTIME finding is a warning; the exit code comes entirely from HOST's required checks (git, curl, docker). HOST's bash line warns, never fails, under bash < 5 (D.0). `--fix` applies exactly two remediations — removing provably-dead stale workspace locks (the launch path's own predicate and remover, `_sandy_lock_state`/`_sandy_lock_reap_stale` — re-checked at removal time, so a lock re-taken since the listing is never deleted; #158) and reaping orphaned networks via the existing `_sandy_reap_orphan_networks` — never a sandbox, image, or container. `--yes` without `--fix` is an error (exit 1): a CI job that meant `--fix --yes` and dropped `--fix` must not silently run read-only and report success. With `--fix` and something to fix: a TTY without `--yes` is prompted; non-TTY without `--yes` errors and exits 1, mutating nothing. Exit 0 iff every required HOST check passes (warnings, from either section, never fail it); 1 otherwise. Docker is checked, not required, to invoke this flag — an absent Docker is itself a required HOST failure. |

### Introspection Flags (machine-readable JSON)

All introspection flags are **fast-path handlers**: they run before image builds, sandbox setup, mutex acquisition, and docker availability checks, and exit immediately without side effects. This makes them safe to call from non-privileged UI processes, CI tooling, and headless contexts. Output is single-line JSON on stdout with `schema_version: 4`.

| Flag | Behavior |
|---|---|
| `--print-schema` | Emit the static sandy schema: version, config keys (by tier with type/default/description), CLI flags, agents and their credential probe orders, protected path lists, skill packs, the feature-manifest **input** contract (`manifest.top_level_keys` / `manifest.mount_keys`, 2.1.0/#348; `manifest.receives_values`, 2.4.0/#380; `manifest.submount_keys`, 2.8.0/#444), schema compatibility declaration. CLI flags each carry the long flag names they accept (`sub_options`, 2.16.0/#728). Always exits 0. |
| `--print-state` | Emit runtime state: `sandy_home`, installed sandy images, per-sandbox metadata (`.sandy_created_version`, `.sandy_last_version`, `size_bytes`, which is `null` unless `--sizes` is given: `sandy --print-state --sizes` walks each sandbox with `du` and sets the top-level `sizes_computed: true`; `--print-state light --sizes` is a usage error, exit 1, 0 bytes of stdout; 2.9.0), approval files (one per workspace hash), `docker_reachable` (bool), running sandy containers (filtered by image name prefix), `orphan_networks` (int, reap-eligible `sandy_*` network count), and — **full mode only** (#36, milestone 1.3.0) — `dangling_images` and `orphaned_containers` (ints; `null` in light mode even when real orphans exist, mirroring `image_stale`'s full-mode-only convention). When Docker is unreachable, `docker_reachable: false`, `running_containers: null`, `orphan_networks: null`, `dangling_images: null`, `orphaned_containers: null`. Always exits 0. |
| `--validate-config PATH` | Parse a config file, classify it as privileged (exactly `$SANDY_HOME/config` or `$SANDY_HOME/.secrets`) or passive (any other path), and emit `{schema_version, path, source_tier, errors[], warnings[], unknown_keys[], privileged_keys_requiring_approval[], approval_status, approval_file_path}`. Exits 1 if the file does not exist or the flag was called with no argument; exits 0 otherwise (a "pending" approval is not an error — it's the normal state before first interactive approval). |
| `--print-version` | (1.7.0, #159) Emit `{schema_version, version, commit, full_version}` — a standalone version probe so a consumer (e.g. sandy-ui) can detect sandy's version without the chicken-and-egg of reading it out of `--print-schema`'s own payload. `commit` is `""` (not `null`) when unknown, matching `--print-schema`'s `sandy.commit` convention; both are computed by the shared `_sandy_commit_hash()` helper. `full_version` — not `version` — is the stable cache key: `version` alone stays unchanged (e.g. `"1.7.0-dev"`) across every commit on the dev/rc channel until the numbered release ships. Always exits 0. **Not recognized by pre-1.7.0 sandy** — the main parser forwards unknown flags to the wrapped agent rather than erroring, so probe with `--version` first (guaranteed `sandy <full_version>` format, safe on every version) and only call `--print-version` once that confirms 1.7.0+. |

| `--list [view] [filter]` | (2.18.0, #759) The sandboxes on this host as an aligned table for a person to read; see "listing sandboxes" under "E.1a Approval pre-pass under `--start` (#221, #296)". Views: `--accounts`, `--usage`, `--long`, `--sizes`. Filters: `--running`, `--orphans`, `--agent NAME`, `--workspace PATH`. Not JSON and not a contract: scripts read `--print-state` or `--accounts --json`. Exit 0, including with no sandboxes or no match (a note on stderr); 1 on a usage error or when `$SANDY_HOME/sandboxes` cannot be read. |
| `--print-briefs --json [--workspace PATH]` | (2.17.0, #744) Print each agent's status brief (Appendix C.11) as `{schema_version, briefs[]}`, one element per `<agent>.json` found in the sandboxes' brief directories, with every text field sanitized and capped. Filesystem and node only: no Docker, no lock, no config. `--json` is required. Exit 0, including with no briefs; 1 on a usage error or when `$SANDY_HOME/sandboxes` cannot be listed. |

See `SPEC_INTROSPECTION.md` for field-by-field documentation and the stability contract (additive changes within schema_version=4, breaking changes bump the version).

### Verbosity Flags

| Flag | Effect |
|---|---|
| `-v` | With other arguments: show startup section headers, pause on exit. Alone, `sandy -v` prints the version (see `--version`) |
| `-vv` | Add bash trace to `user-setup.sh` |
| `-vvv` | Also trace `entrypoint.sh` and show docker run flags |

### Argument Forwarding

All unrecognized arguments (including `-p "prompt"`, `--resume`, `--continue`) are forwarded to the agent inside the container, through each agent's own translation (`_sandy_translate_args`); for antigravity (2.13.0) that translation passes every token through, so `-p`, `--continue` and `--resume` reach agy verbatim; agy's `--resume` is an alias of `--conversation` and needs a conversation id (`sandy --resume <id>`; `agy conversations list` shows them); a bare `--resume` makes agy exit 2 (measured on 1.5.27). For codex, `--resume` is consumed by `build_codex_cmd` and becomes `codex resume` (#427); codex has no top-level `--resume`, so forwarding it verbatim would stop the TUI from starting.

### Flag Parsing

Flags are parsed with a `while [ $# -gt 0 ]` loop with `shift`. Sandy's flags are consumed; everything else is collected into `REMAINING_ARGS` and forwarded to `claude`.

**First-argument commands (2.18.0, #671).** The maintenance and introspection commands that are recognised only as the first argument (`--login`, `--list`, `--doctor`, `--gc`, `--exec`, ...) are refused anywhere later on the line (exit `1`, "must be the first argument: sandy --login ..."), before Docker is called; they used to be forwarded to the agent. `--version` and `--help` are not in this set, because the agents have them. After a `--`, these words are forwarded as before.

**Invalid `SANDY_<AGENT>_AUTH` (2.18.0, #615).** For Gemini, Codex, OpenCode and Grok, a value outside the key's list is named in a warning and read as `auto`, before the agent's credentials are loaded and before the key is passed to the container (`_sandy_auth_mode_check`); Claude and Antigravity already did this. A value that does not look like a plain word is not printed. The workspace approval gate is unchanged: an invalid value from a workspace still differs from the host's, so it still needs approval.

---

## 2. Configuration System

### Load Order

1. `$SANDY_HOME/config` — user-level defaults (typically `~/.sandy/config`) — **privileged tier**
2. `$SANDY_HOME/.secrets` — user-level credentials — **privileged tier**
3. `.sandy/config` — per-project overrides — **passive tier**
4. `.sandy/.secrets` — per-project credentials — **passive tier**

Later files override earlier values, subject to tier restrictions below.

### Parser

The config parser does **not** use `source`. It reads lines via `grep -E '^[A-Z_]+=.+'`, strips leading/trailing single and double quotes from values (in order: double then single), validates the key against a tier-specific allowlist, and exports only recognized keys. Lines not matching the grep pattern are silently ignored — this includes comments (`#`), blank lines, and lowercase keys. If the config file is unreadable or missing, loading silently succeeds.

**Unknown keys (#618).** A name the parser reads that is on none of `SANDY_PRIVILEGED_KEYS`, `SANDY_PASSIVE_KEYS` or `SANDY_ENV_ONLY_KEYS` is unknown (one helper, `_sandy_key_unknown`, shared with `--validate-config`). It is ignored, and a launch prints one `warn` per such key after all four files are read: `Unknown config key KEY at FILE:LINE[, FILE:LINE...] is ignored. Did you mean S1?` (`S1 or S2`, `S1, S2 or S3`; or `: sandy has no such setting.` with no suggestion), listing every line of every file that sets it, in load order. A suggestion is a sandy config key within two edits (insert, delete, substitute, adjacent swap) of the name, never the removed `SANDY_RELAY` or `SANDY_HANDOFF_RELAY`. The launch warns only when the name starts with `SANDY_` or has a suggestion, and never for a name some `SANDY_EXTRA_ENV` list (any file, or the environment) names: those are forwarded values, so `HA_TOKEN` stays silent. The warning is a subset of `--validate-config`'s `unknown_keys`. The value is never printed. The launch carries on unchanged; nothing is fatal. The `SANDY_APPROVE_ONLY` pass (the `--start` approval pre-pass, `--approvals`) prints nothing, so a `--start` from a terminal shows it once, from the supervisor's streamed log. Env-only keys and removed keys are not unknown and get no such line. The introspection flags print nothing new.

**Env-var precedence.** Before any `_load_sandy_config` call, sandy snapshots which keys are already set in the process environment (`_sandy_snapshot_env_keys` populates `_SANDY_ENV_SET_KEYS`). The loader checks every key against the snapshot and skips the export if the key was env-set. This guarantees env-var precedence: `SANDY_AGENT=codex sandy ...` and shell-level `export` win over both privileged (host) and passive (workspace) config files. Without the snapshot the first config load would export values that the second load would see as "already set," collapsing the workspace-overrides-host semantic. Final precedence: `--agent` CLI flag > env var > workspace passive > host privileged > sandy default.

### Config Tiers (1.0-rc1)

Each call to `_load_sandy_config` takes a `tier` argument (`privileged` or `passive`). Privileged-tier sources may set any recognized key immediately. Passive-tier sources (the two workspace files) may set **passive-safe** keys immediately; any privileged-only key found in a passive source is **collected** into `_PASSIVE_PRIVILEGED_PENDING` rather than exported. After both passive sources load, `_resolve_passive_privileged_approval()` runs: it hashes the sorted `KEY=VALUE` set, checks `$SANDY_HOME/approvals/passive-<wd-hash>.list` (first line is the sha256 of the approved set), and either (a) silently exports if the hash matches, (b) prompts `y/N` on `/dev/tty` the first time with the list of key names (never their values, which are often credentials; the hash still covers the values, so any value edit re-prompts) plus a rationale about repo-committed configs, or (c) fails closed in non-interactive mode (`_sandy_is_headless=true` or non-TTY stdin) with a pointer to "launch sandy interactively from this directory to approve." On approval, the file is written with the hash, a `# workspace:` comment, a `# approved:` timestamp, and the sorted key names (names only, never values), mode 600. Any edit to the workspace config that adds, removes, or changes a privileged key invalidates the hash and re-prompts on the next launch. Revocation is `rm` of the approval file. This prevents a malicious `.sandy/config` committed to a repo from disabling isolation, forwarding an SSH agent, or exfiltrating credentials without a deliberate, workspace-scoped user opt-in.

**Value-aware and ordered passive keys.** A passive key is collected for approval, like a privileged one, when its value weakens isolation (`_sandy_passive_value_privileged`). For most such keys the weakening values are fixed (e.g. `SANDY_EGRESS=off|permissive`, `SANDY_ALLOW_WORKFLOW_EDIT=1`). Seven keys are **ordered** (six since 2.9.0, `SANDY_ANTIGRAVITY_AUTH` since 2.13.0): their weakening is relative to what the host chose, so the gate compares the workspace value with a baseline — the value the privileged sources (env, then `$SANDY_HOME/config` and `.secrets`) resolved, which `_load_sandy_config` snapshots once, at its first passive-tier call, before any workspace value is exported. With no baseline the key's default is used. `SANDY_CLAUDE_AUTH`, `SANDY_GEMINI_AUTH`, `SANDY_CODEX_AUTH`, `SANDY_OPENCODE_AUTH`, `SANDY_GROK_AUTH` and `SANDY_ANTIGRAVITY_AUTH` are free at `api_key` or at the baseline (default `auto`) and gated otherwise. `SANDY_AGENT` is free when every agent it names is in the baseline set (default `claude`; the `all` alias is expanded on both sides by `_sandy_expand_agent_alias`, the same helper the resolver uses), so narrowing and reordering are free and adding or replacing an agent is gated; it is not consulted when `--agent` is given, since the flag replaces the value; the `--start` approval pre-pass is handed `--agent` exactly as the supervisor is, so both hash the same set. The approval is one hash of the exact gated set, so a workspace that widens `SANDY_AGENT` and also sets another gated key re-prompts each time launches alternate between with and without `--agent` — a prompt, never a silent widening. `--validate-config` computes the same baseline from env and the host files (`_sandy_privileged_baseline`). `--approvals` takes no `--agent`, so it reports the set a launch without `--agent` would hash. Upgrading to 2.9.0 re-prompts once in any workspace whose `.sandy/config` sets one of these keys to a gated value, because the approved set changes; as for any gated key, `--start` asks on the client's terminal before the supervisor forks, and a launch with no terminal drops those keys until the workspace is approved from one.

**CI / test-harness escape hatch**: `SANDY_AUTO_APPROVE_PRIVILEGED=1` in the process environment bypasses the prompt and exports the pending keys in-memory without writing an approval file. It bypasses the per-project `.sandy/Dockerfile` gate (§5) the same way, and deliberately does **not** bypass the dangerous-symlink gate (Appendix E.1a). This is intentionally env-only — `SANDY_AUTO_APPROVE_PRIVILEGED` is not in the passive allowlist, so a committed `.sandy/config` cannot set it. Sandy's own `test/run-tests.sh` and `test/run-integration-tests.sh` set this flag at the top of each harness so the suites can run from the sandy repo directory (which carries a real `GEMINI_API_KEY` in `.sandy/.secrets` for integration testing) without blocking on stdin.

**Privileged-only keys** (allowed only from `$SANDY_HOME/config` and `$SANDY_HOME/.secrets`):
<!-- BEGIN AUTOGEN:privileged-key-list Run `test/regen-config-docs.sh` to update. -->
`SANDY_SSH`, `SANDY_SSH_KEYS`, `SANDY_SKIP_PERMISSIONS`, `SANDY_ALLOW_NO_ISOLATION`, `SANDY_ALLOW_LAN_HOSTS`, `SANDY_LOCAL_LLM_HOST`, `SANDY_ALLOW_HOSTS`, `SANDY_EXTRA_ENV`, `SANDY_AGENT_ARGS`, `ANTHROPIC_API_KEY`, `CLAUDE_CODE_OAUTH_TOKEN`, `GEMINI_API_KEY`, `OPENAI_API_KEY`, `XAI_API_KEY`, `REFLECTION_API_KEY`, `GOOGLE_API_KEY`, `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS`, `SANDY_SCREENSHOT_DIR`, `SANDY_GEMINI_EXTENSIONS`, `TELEGRAM_BOT_TOKEN`, `TELEGRAM_ALLOWED_SENDERS`, `DISCORD_BOT_TOKEN`, `DISCORD_ALLOWED_SENDERS`, `SANDY_HANDOFF_RELAY`, `ANTHROPIC_PROFILE`, `SANDY_SYMLINK_SCAN_SKIP`
<!-- END AUTOGEN:privileged-key-list -->

**Passive-safe keys** (allowed from any source):
<!-- BEGIN AUTOGEN:passive-key-list Run `test/regen-config-docs.sh` to update. -->
`SANDY_AGENT`, `SANDY_MODEL`, `SANDY_TEAMMATE_MODE`, `SANDY_EFFORT`, `SANDY_CPUS`, `SANDY_MEM`, `SANDY_PIDS_LIMIT`, `SANDY_GPU`, `SANDY_SKILL_PACKS`, `SANDY_CHANNELS`, `SANDY_CHANNEL_TARGET_PANE`, `SANDY_VERBOSE`, `SANDY_VENV_OVERLAY`, `SANDY_EGRESS`, `SANDY_EGRESS_PROXY`, `SANDY_EGRESS_NO_ISOLATION`, `SANDY_EGRESS_STRICT`, `SANDY_EGRESS_LOG`, `SANDY_ALLOW_WORKFLOW_EDIT`, `CLAUDE_CODE_MAX_OUTPUT_TOKENS`, `CLAUDE_CODE_SUBAGENT_MODEL`, `GEMINI_MODEL`, `SANDY_GEMINI_AUTH`, `GOOGLE_CLOUD_PROJECT`, `GOOGLE_CLOUD_LOCATION`, `GOOGLE_GENAI_USE_VERTEXAI`, `CODEX_MODEL`, `SANDY_CODEX_AUTH`, `OPENCODE_MODEL`, `SANDY_OPENCODE_AUTH`, `GROK_MODEL`, `SANDY_GROK_AUTH`, `ANTIGRAVITY_MODEL`, `SANDY_ANTIGRAVITY_AUTH`, `MIRROR_MODEL`, `SANDY_CLAUDE_AUTH`, `SANDY_TOOL_AUDIT`, `SANDY_CLAUDE_USAGE`, `SANDY_CLAUDE_ACTIVITY`, `SANDY_CLAUDE_DECIDE`, `SANDY_CLAUDE_BRIEF`, `SANDY_CODEX_ACTIVITY`, `SANDY_CLAUDE_CONNECTORS`, `SANDY_SUSPICIOUS`, `SANDY_CROSS_SESSION_INBOUND`, `SANDY_RELAY`, `SANDY_OFFLINE`, `SANDY_GH_ACCOUNT`
<!-- END AUTOGEN:passive-key-list -->

### `SANDY_ALLOW_LAN_HOSTS` Sanity Check

After all config sources are loaded, `SANDY_ALLOW_LAN_HOSTS` (if set) is split on `,` and each entry is validated. Any entry matching `0.0.0.0/0` or `::/0` causes a hard error (`exit 1`) with a clear message. This check runs even against privileged-tier values — a user-level config with a world-open allowlist is almost always a mistake, and the launch refusal prevents silent negation of LAN isolation.

### Allowlisted Variables

The table below is generated from `sandy --print-schema` (the `_sandy_key_metadata` heredoc in the sandy script is the source of truth). Run `test/regen-config-docs.sh` after editing, adding, or retiering a key — `test/run-tests.sh` asserts the blocks are in sync.

<!-- BEGIN AUTOGEN:config-keys-table Run `test/regen-config-docs.sh` to update. -->
| Variable | Tier | Default | Since | Stability | Description |
|---|---|---|---|---|---|
| `SANDY_SSH` | privileged | `token` | 0.1.0 | stable | SSH auth mode: 'token' uses gh CLI (HTTPS); 'agent' forwards the host SSH agent. |
| `SANDY_SSH_KEYS` | privileged | unset | 1.14.0 | stable | Comma-separated FILENAMES under ~/.ssh that may be staged into the container, in ANY SANDY_SSH mode. Default empty = no private key material is staged at all. Only these files, plus config, known_hosts and *.pub, reach the container; everything else in ~/.ssh stays on the host. A name matching no file is warned about rather than silently ignored. Forced empty by SANDY_SUSPICIOUS=1. |
| `SANDY_SKIP_PERMISSIONS` | privileged | `true` | 0.1.0 | stable | Skip the agents' in-session permission prompts: claude bypassPermissions, gemini --yolo, codex --ask-for-approval never, (2.9.0) mirror --approval-mode auto, (2.13.0) antigravity --dangerously-skip-permissions. For mirror, false passes --approval-mode approve, because Mirror remembers the mode across launches. For antigravity, false passes no bypass flag, and a one-shot (-p) run that exits 0 prints a stderr note, because agy denies an action that needs approval without failing (default: true). |
| `SANDY_ALLOW_NO_ISOLATION` | privileged | `0` | 0.1.0 | stable | Allow launch when iptables rules cannot be applied (Linux only). |
| `SANDY_ALLOW_LAN_HOSTS` | privileged | unset | 0.7.9 | stable | Comma-separated IPs/CIDRs to allow through LAN isolation. World-open entries rejected. |
| `SANDY_LOCAL_LLM_HOST` | privileged | unset | 0.12.0 | stable | Single host:port (e.g. '127.0.0.1:11434') to allow through LAN isolation, typically for a local LLM. With the egress proxy on (default) the proxy's forward listener relays host.docker.internal:<port> to the host; with the proxy off (=0, Linux) it inserts one iptables ACCEPT and maps host.docker.internal. |
| `SANDY_ALLOW_HOSTS` | privileged | unset | 0.14.0 | stable | Comma-separated extra egress-proxy allowlist entries (exact host, '*.suffix' wildcard, or 'host:port' for CONNECT/SSH). Appended to the built-in default allowlist. In strict mode (SANDY_EGRESS=strict) these are the only hosts reachable beyond defaults; in permissive mode (SANDY_EGRESS=permissive) they are LAN-exceptions reachable despite the private-IP block. Privileged tier so workspace config requires approval. |
| `SANDY_EXTRA_ENV` | privileged | unset | 0.12.0 | stable | Comma-separated env-var names to forward into the container (e.g. 'HA_TOKEN,FOO_API_KEY'). The name lists COMPOSE (2.4.0): the effective list is the union of the host lists, any approved workspace list, and an env-set list (env ADDS, it does not replace), deduplicated in that order. Values resolve env > workspace .sandy/.secrets > workspace .sandy/config > ~/.sandy/.secrets > ~/.sandy/config. The privileged tier gates the NAME list (workspace config setting SANDY_EXTRA_ENV itself requires approval); once approved, values may come from any source. |
| `SANDY_AGENT_ARGS` | privileged | unset | 1.3.0 | stable | Extra command-line arguments appended to the agent command (claude/codex/gemini/opencode/antigravity) on EVERY launch — bare sandy, headless -p, the --start daemon, and sandy-ui alike. Whitespace-split into argv (no embedded-space/quoting support in v1) and forwarded through the same per-agent translation as command-line pass-through args, ordered AFTER sandy's own flags and BEFORE any command-line args. Privileged tier: free from host ~/.sandy/config, but from a workspace .sandy/config it triggers the per-workspace approval prompt (headless/non-TTY drops it). Never eval'd. Typical use: a fixed --mcp-config <path> or project feature flags. Applies to every selected agent (each pane in a multi-agent combo) unless overridden per agent by an operator file $SANDBOX_DIR/agent-args.<agent> (sandbox top level, agent-unwritable, privileged by location — no prompt); when both are present the sandbox file wins for that agent, values are never merged, and sandy prints a one-line notice. |
| `ANTHROPIC_API_KEY` | privileged | unset | 0.1.0 | stable | Anthropic API key for Claude Code. Not required when using Claude Max OAuth. |
| `CLAUDE_CODE_OAUTH_TOKEN` | privileged | unset | 0.7.0 | stable | Claude Code OAuth token (alternative to ANTHROPIC_API_KEY). |
| `GEMINI_API_KEY` | privileged | unset | 0.9.0 | stable | Google API key for Gemini CLI. Also the key Antigravity CLI uses under SANDY_ANTIGRAVITY_AUTH=auto (when no sign-in is saved in the sandbox) or api_key. |
| `OPENAI_API_KEY` | privileged | unset | 0.10.0 | stable | OpenAI API key for Codex CLI. |
| `XAI_API_KEY` | privileged | unset | 1.5.0 | stable | xAI API key for Grok Build (docs.x.ai). Enables fully-headless auth (resolution: model.api_key > env_key > session token > XAI_API_KEY); alternative is an interactive 'grok login' OAuth session inside the container. |
| `REFLECTION_API_KEY` | privileged | unset | 2.9.0 | experimental | Reflection AI API key for the Mirror CLI (SANDY_AGENT=mirror, #463). Forwarded through the 0600 env-file, never argv; Mirror keeps it out of the commands it runs. Probe order: this variable, then a key saved in the sandbox (an interactive Mirror launch prompts and saves one), then the host ~/.mirror/reflection_api_key, seeded into the sandbox. A --start or headless launch with none of them is refused, since Mirror would wait on its key prompt with nobody attached. |
| `GOOGLE_API_KEY` | privileged | unset | 0.9.0 | stable | Google API key for Vertex AI / ADC. |
| `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS` | privileged | unset | 0.1.0 | experimental | Enable Claude Code experimental agent-teams feature. |
| `SANDY_SCREENSHOT_DIR` | privileged | unset | 0.12.0 | deprecated | Host directory containing screenshots; mounted read-only at /home/sandy/screenshots and exposed as $SANDY_SCREENSHOTS_PATH inside the container. Enables /ss skill across agents. |
| `SANDY_GEMINI_EXTENSIONS` | privileged | unset | 0.9.0 | deprecated | DEPRECATED in 2.10.0, removal in 3.0.0 with the gemini agent (README ## Deprecated). Comma-separated Gemini extensions to enable. |
| `TELEGRAM_BOT_TOKEN` | privileged | unset | 0.7.6 | stable | Telegram bot token for the channel relay. |
| `TELEGRAM_ALLOWED_SENDERS` | privileged | unset | 0.7.6 | stable | Comma-separated Telegram user IDs allowed to send messages. |
| `DISCORD_BOT_TOKEN` | privileged | unset | 0.7.6 | stable | Discord bot token for the channel relay. |
| `DISCORD_ALLOWED_SENDERS` | privileged | unset | 0.7.6 | stable | Comma-separated Discord user IDs allowed to send messages. |
| `SANDY_HANDOFF_RELAY` | privileged | unset | 1.10.0 | deprecated | REMOVED AS A CONFIGURATION KEY in 2.2.0 (#354) -- setting it from the environment or any config file is a HARD ERROR naming the replacement (declare the executable as an 'entry' in a feature manifest). The INTERNAL CHANNEL it later served -- carrying the relay-designated entry's path from host to container-side supervisor -- was itself removed in 2.6.0 (#382, decisions 4-5): the host now passes every adopted entry to the container only via SANDY_FEATURE_ENTRIES (internal, no metadata row; see 'feature_entries' below), and no entry is designated any more -- every entry is supervised and reported identically. What an entry gets: a container-level process (a sibling of the tmux server, not a pane, not a child of any agent session), started once per container by user-setup.sh before the tmux session exists (never in headless -p runs, never under --remote, never under --provision), held to one instance by flock, restarted on death with exponential backoff (1s doubling to 60s, reset after a 60s+ run), never given up on. Every entry's state (.state, supervisor.log) lives at its own $SANDBOX_DIR/feature-state/<feature>, mounted rw at /opt/sandy/feature-state/<feature> and exported to that entry's own process as SANDY_FEATURE_STATE -- an entry reads its own directory from that variable rather than constructing the path, uniform across every entry. Env contract: SANDY_FEATURE_STATE, SANDY_AGENT, SANDY_WORKSPACE. An entry that cannot start FAILS THE LAUNCH, never warn-and-proceed: missing or not executable, its state dir not mounted, or no flock (user-setup.sh exits 1, the container dies, --start reports crash-looping/exit 7) -- one shared 5s startup window covers every entry at once, and since 2.9.0 (B5) it runs alongside the agent, after the panes exist: an entry that starts and then exits non-zero inside it tears the session down (interactive: exit 1; --start: exit 6, was 7). DOCUMENTED EXCEPTION: a stale image predating per-feature entries (a deferred build per #218, or any other image built before the sandy.feature_entries=1 Dockerfile label existed) knows only the removed SANDY_HANDOFF_RELAY channel and so starts NONE of the entries -- sandy warns at launch, naming every one, and --print-state reports them all as state absent. There is no runtime toggle to stop them: SANDY_RELAY is a HARD ERROR as of 2.6.0 (see its own row below) with no per-feature replacement, so every adopted entry always runs. Reported in /etc/sandy-session.json as feature_entries.<feature>.{path} -- schema_version 4 (2.6.0, #382, decisions 1-2): relay{} itself, and its two companions relay_alias and disabled_by, are gone from both the marker and --print-state -- and live in --print-state as feature_entries.<feature>.state (every entry, identically). In daemon mode an entry (and anything else planted at the uid) outlives sessions until the container is recreated -- run sandy --update-sessions --yes on a 24h cron. |
| `ANTHROPIC_PROFILE` | privileged | unset | 1.11.0 | experimental | Privileged. Name of the Anthropic Console profile to use when SANDY_CLAUDE_AUTH=profile (overrides the host active_config); forwarded into the container so Claude Code selects it explicitly (its /status shows the Profile row as profile-explicit). Privileged on purpose: it chooses WHICH profile's token enters the box, and a profile logged in with --scope org:admin carries organization-wide access, so a committed .sandy/config must not be able to select it. Ignored with a notice unless SANDY_CLAUDE_AUTH=profile. |
| `SANDY_SYMLINK_SCAN_SKIP` | privileged | unset | 2.9.0 | stable | Comma-separated workspace-relative directories the launch's symlink scan does not descend into, like the built-in node_modules, .venv* and .git; for a large tree that holds no link the session needs. Entries are literal paths (no globs, no . or ..), named exactly as on disk; one that names no directory is warned about. A link beneath a skipped directory gets no mount of its own and is never copied through (the copied trees use cp -R), so in the container it is only a link, and one pointing outside the workspace dangles. What it cannot hide: every path sandy mounts or copies by name (protected paths such as .claude/settings.json, .github/workflows and .git/config, .git/hooks, .git/info and .git/packed-refs; .gstack; the copied trees .claude/commands, .claude/agents, .claude/plugins, .gemini/extensions, .gemini/commands; the gitdir a .git file names, with its config, hooks, info and packed-refs; and config, hooks and info of each submodule gitdir under .git/modules) is resolved, with each of its prefixes, on every launch, and judged where it lands outside the workspace exactly as the scan judges a link there; an entry that is, holds or lies inside where a copied tree, .git or that gitdir resolves is ignored with a warning; and every mount source is checked again just before the container starts, by where it physically lies however it is spelled, so a link the check did not judge refuses the launch. Under --start it applies to both scans, the approval pass's and the supervisor's (which scans again, so --start scans twice). Privileged: leaving a directory out hides its links from the dangerous-symlink gate, so from a workspace .sandy/config it asks for the one-time approval (and a headless or non-TTY launch refuses); from the environment or the host config it needs none. Those rules still hold as defense in depth. A scan that takes over 5 s prints its duration and names this key. Leaving a directory out also drops its links from the approved-symlinks list at the next launch, so taking it back out of the key later makes any escaping link there a new one, which the dangerous-symlink gate treats as it treats any new link. |
| `SANDY_AGENT` | passive | `claude` | 0.9.0 | stable | Agent(s) to launch. Comma-separated (e.g. 'claude,codex'); a single trailing comma is accepted and dropped (2.9.1), so the launch, the container and the session marker see 'claude' for 'claude,'. 'all' = 'claude,gemini,codex,opencode', DEPRECATED in 2.13.0, removal in 3.0.0 (README ## Deprecated): a launch that uses it warns; name the agents instead. Agents added later never join it. Ordered tier (2.9.0): from a workspace .sandy/config a value is passive-safe only when every agent it names is already in the set the environment or host config resolved (default claude; 'all' expanded on both sides), so narrowing and reordering are free while adding or replacing an agent is approval-gated, because each agent brings its own host credentials into the container. Not consulted when --agent is given (the --start approval pass gets --agent too). The approval is one hash of the exact gated set, so in a workspace that also sets another gated key, alternating launches with and without --agent re-prompt each time the set flips; that is a prompt, never a silent widening. |
| `SANDY_MODEL` | passive | `claude-opus-5` | 0.1.0 | stable | Model ID for the Claude agent. |
| `SANDY_TEAMMATE_MODE` | passive | unset | 1.7.0 | stable | Value passed to 'claude --teammate-mode' (claude only). Empty by default, so sandy does NOT pass the flag and Claude Code uses its own default. Set e.g. 'tmux' to opt in; 'off' or 'none' are also treated as omit. Passive-safe (teammate mode does not affect isolation). Sandy does not seed teammateMode into settings.json either — this flag governs the session, and a host settings.json value is left untouched. |
| `SANDY_EFFORT` | passive | unset | 1.6.0 | stable | Reasoning effort for claude, (2.4.0) codex, (2.7.0) grok and gemini, (2.9.0) mirror, and (2.13.0) antigravity. Claude: 'claude --effort <level>'; levels are model-dependent and an unsupported level falls back to the highest supported at or below it. Codex: '-c model_reasoning_effort=<level>', each sandy level mapped to its exact codex namesake (max -> max, codex's top non-delegating level; never ultra, which adds multi-agent delegation); whether a codex model offers the level is codex's catalog's business. Grok: '--reasoning-effort <level>' (alias --effort; a top-level option, so TUI and headless alike), low/medium/high/xhigh passed as-is and max CLAMPED to xhigh with a launch notice, because grok rejects max outright. Gemini (no flag): a sandy-generated, read-only system settings file named by GEMINI_CLI_SYSTEM_SETTINGS_PATH, holding modelConfigs.customOverrides (and, on every gemini launch since 2.10.0, security.auth.selectedType and enforcedType, the auth type sandy selected) -- Gemini 3 thinkingLevel LOW for low and HIGH otherwise, Gemini 2.5 thinkingBudget 1024/8192/24576 for low/medium/high-and-above; it outranks user and workspace gemini settings and shadows a user's own modelConfigs.customOverrides while set. Mirror: '--reasoning-effort <level>', every sandy level its exact namesake. Antigravity: 'agy --effort <level>', every sandy level its exact namesake (unless the agent args already carry --effort). Empty leaves each agent's own default (Mirror's is max). Ignored, with a notice, for a launch with none of claude, codex, grok, gemini, mirror or antigravity (opencode has no effort surface sandy drives). Passive-safe (effort does not affect isolation). Recorded in sandy-session.json as the sandy-level value. |
| `SANDY_CPUS` | passive | unset | 0.1.0 | stable | CPU limit for container (default: auto-detected). |
| `SANDY_MEM` | passive | unset | 0.1.0 | stable | Memory limit for container (e.g. '8g'; default: auto-detected). |
| `SANDY_PIDS_LIMIT` | passive | `4096` | 2.12.0 | stable | Process and thread limit for the agent container (docker run --pids-limit). The cgroup pids controller counts THREADS, not just processes, and Claude Code sessions use many threads, so several background sessions under one claude agents daemon ran close to the old fixed 512 and one burst over it ended every session in the sandbox at once (#603). Default 4096: still a bound that stops a fork bomb exhausting the host's PID space, which is what the limit is for. A positive integer of at most 9 digits; anything else refuses the launch. Ordered tier: from a workspace .sandy/config a value at or below the one the environment or host config resolved (default 4096) is passive-safe, so a repo may lower it; a higher value is approval-gated. The egress proxy keeps its own fixed --pids-limit 128. |
| `SANDY_GPU` | passive | unset | 0.7.5 | stable | GPU passthrough: 'all', or device IDs like '0' / '0,1'. |
| `SANDY_SKILL_PACKS` | passive | unset | 0.7.10 | stable | Comma-separated skill pack names (e.g. 'gstack'). |
| `SANDY_CHANNELS` | passive | unset | 0.7.6 | stable | Comma-separated channel names (e.g. 'telegram,discord'). |
| `SANDY_CHANNEL_TARGET_PANE` | passive | `0` | 0.9.0 | stable | Which agent's pane receives Telegram host-relay messages in multi-agent mode: a 0-based position in SANDY_AGENT (0 = first agent, up to 3), resolved to the pane tagged with that agent -- not a raw tmux pane index, which differs from spawn order in the 2x2 grid. |
| `SANDY_VERBOSE` | passive | `0` | 0.8.0 | stable | Verbosity (0=quiet, 1=verbose, 2=debug, 3=full trace). |
| `SANDY_VENV_OVERLAY` | passive | `1` | 0.10.0 | stable | Bind-mount a sandbox-owned .venv over the workspace's .venv inside the container. |
| `SANDY_EGRESS` | passive | `permissive` | 2.0.0 | stable | Egress posture, ONE key as of 2.0.0. off = proxy off (legacy: Linux iptables only, NO network isolation on macOS). permissive (default) = proxy on, blocking private/LAN/link-local/CGNAT/cloud-metadata destinations while allowing the internet. strict = proxy on with an allowlist only (model providers, GitHub, npm, PyPI, crates, Go, Debian), (2.13.0) the hosts a selected agent needs beyond it (antigravity: www.gstatic.com, its plugin marketplace), plus SANDY_ALLOW_HOSTS. Replaces a three-way choice encoded as TWO MUTUALLY EXCLUSIVE BOOLEANS (SANDY_EGRESS_NO_ISOLATION, SANDY_EGRESS_STRICT) plus a deprecated tri-state whose 0/1/2 were opaque (SANDY_EGRESS_PROXY) -- all three still work, are listed in README's Deprecated section, and are IGNORED WITH A NOTICE when this key is set (never merged; the winner is named). Value-aware tier: only strict is passive-safe. off and permissive are approval-gated from a workspace .sandy/config, exactly as SANDY_EGRESS_NO_ISOLATION=1 and SANDY_EGRESS_STRICT=0 are -- a workspace value outranks the host config for the same key, so an ungated permissive would silently downgrade a host that chose strict (#371, fixed in 2.4.0; 2.0.0-2.3.x gated only off). Like STRICT=0 it prompts even where the host is already permissive. SANDY_SUSPICIOUS=1 still defaults the posture to strict; an explicit choice wins and a weaker one is named loudly. |
| `SANDY_EGRESS_PROXY` | passive | `1` | 0.14.0 | deprecated | DEPRECATED — use SANDY_EGRESS=off,permissive,strict. Kept as a back-compat alias: 0->NO_ISOLATION=1 (off), 1->permissive (default), 2->STRICT=1 (strict). From a workspace .sandy/config, =0 (off) and =1 (permissive: a downgrade of a host-set =2) are approval-gated, matching SANDY_EGRESS; only =2 is free (#371). |
| `SANDY_EGRESS_NO_ISOLATION` | passive | `0` | 1.0.0 | deprecated | Turn the egress proxy OFF — legacy path (Linux iptables-only; NO network isolation on macOS). WEAKENS isolation, so from a workspace .sandy/config it is quarantined to the per-workspace approval prompt (a committed config cannot silently disable isolation). Mutually exclusive with SANDY_EGRESS_STRICT. Default 0 (proxy on). |
| `SANDY_EGRESS_STRICT` | passive | `0` | 1.0.0 | deprecated | Run the egress proxy in strict mode (allow only the built-in default allowlist + SANDY_ALLOW_HOSTS; deny all other internet). STRENGTHENS isolation, so =1 is passive-safe from any source; =0 (downgrading a host-configured strict) is approval-gated from a workspace source. Mutually exclusive with SANDY_EGRESS_NO_ISOLATION. Default 0 (permissive). |
| `SANDY_EGRESS_LOG` | passive | `0` | 1.4.0 | stable | Log which hosts the agent's egress actually reached (HF-incident Issue 4). The proxy logs each DISTINCT allowed host:port once (deduped) to proxy.log; at session end sandy prints an egress summary (distinct hosts reached + denial count). 0=off (deny-only, the pre-1.4 behavior); 1=per-connection allow lines + session-end summary; summary=session-end summary only (the proxy still records allows to build it). Passive-safe: it only ADDS visibility. Hostnames only — TLS is never terminated, no payload; the log stays in $SANDBOX_DIR. |
| `SANDY_ALLOW_WORKFLOW_EDIT` | passive | `0` | 0.11.1 | stable | Remove .github/workflows from the read-only protection list. |
| `CLAUDE_CODE_MAX_OUTPUT_TOKENS` | passive | `128000` | 0.6.0 | stable | Max output tokens per Claude response. |
| `CLAUDE_CODE_SUBAGENT_MODEL` | passive | unset | 1.11.0 | stable | Model ID for Claude Code SUBAGENTS -- the parallel researchers a skill fans out. Subagents do NOT inherit the orchestrator model, so unset they run on their own default tier: a session pinned to a gated model (e.g. claude-mythos-5-1) silently does its fan-out work on a different one, with nothing in the transcript saying so. Passive-safe: a model ID is not a capability and can only select a model the session credential is already entitled to. |
| `GEMINI_MODEL` | passive | unset | 0.9.0 | deprecated | DEPRECATED in 2.10.0, removal in 3.0.0 with the gemini agent (README ## Deprecated). Gemini model override. |
| `SANDY_GEMINI_AUTH` | passive | `auto` | 0.9.0 | deprecated | DEPRECATED in 2.10.0, removal in 3.0.0 with the gemini agent (README ## Deprecated). Gemini credential probe strategy. auto also mounts the host Gemini OAuth credentials and Google ADC file when present, even beside GEMINI_API_KEY. oauth and adc (2.10.0) withhold GEMINI_API_KEY from the container, except in a combo with opencode, which reads it. Ordered tier (2.9.0): from a workspace .sandy/config, api_key and the value the environment or host config resolved (default auto) are passive-safe; any other value is approval-gated, because it brings in an account credential the host did not choose. |
| `GOOGLE_CLOUD_PROJECT` | passive | unset | 0.9.0 | stable | Google Cloud project for Vertex AI. |
| `GOOGLE_CLOUD_LOCATION` | passive | unset | 0.9.0 | stable | Google Cloud location for Vertex AI. |
| `GOOGLE_GENAI_USE_VERTEXAI` | passive | unset | 0.9.0 | stable | Use Vertex AI backend for Gemini. |
| `CODEX_MODEL` | passive | unset | 0.10.0 | stable | Codex model override, passed as codex -m. Unset: codex uses its own default model (sandy pins none since 2.8.0). |
| `SANDY_CODEX_AUTH` | passive | `auto` | 0.10.0 | stable | Codex credential probe strategy. Ordered tier (2.9.0): from a workspace .sandy/config, api_key and the value the environment or host config resolved (default auto) are passive-safe; any other value is approval-gated, because it brings in an account credential the host did not choose. |
| `OPENCODE_MODEL` | passive | unset | 0.12.0 | stable | OpenCode model override (provider/model format, e.g. 'anthropic/claude-sonnet-4'). |
| `SANDY_OPENCODE_AUTH` | passive | `auto` | 0.12.0 | stable | OpenCode credential probe strategy. Ordered tier (2.9.0): from a workspace .sandy/config, api_key and the value the environment or host config resolved (default auto) are passive-safe; any other value is approval-gated, because it brings in an account credential the host did not choose. |
| `GROK_MODEL` | passive | unset | 1.5.0 | stable | Grok Build model override (passed as -m). Unset: sandy passes no -m and grok uses its own default model. |
| `SANDY_GROK_AUTH` | passive | `auto` | 1.5.0 | stable | Grok Build credential probe strategy. Ordered tier (2.9.0): from a workspace .sandy/config, api_key and the value the environment or host config resolved (default auto) are passive-safe; any other value is approval-gated, because it brings in an account credential the host did not choose. |
| `ANTIGRAVITY_MODEL` | passive | unset | 2.13.0 | experimental | Antigravity CLI (agy) model, passed as --model on every antigravity launch (interactive and headless). Unset: sandy passes no --model and agy uses its own choice. Quoted as one argument; may not start with '-' (a launch refuses it). SANDY_MODEL is Claude's key and is not passed to agy. |
| `SANDY_ANTIGRAVITY_AUTH` | passive | `auto` | 2.13.0 | experimental | Antigravity CLI credential selection (#611). auto: the sign-in saved in this sandbox (sandy --login antigravity), then GEMINI_API_KEY, then the host Google ADC file (~/.config/gcloud/application_default_credentials.json); exactly one is passed. oauth, api_key and adc force one. api_key forwards GEMINI_API_KEY through the private env-file and sets "modelProvider": "gemini" in agy's ~/.gemini/antigravity-cli/settings.json (agy ignores the key without it); every other mode removes that setting. adc mounts the ADC file read-only and sets AGY_ADC_AUTH=true. api_key with no key falls back to the host-chosen oauth or adc, else auto. An unknown value warns and acts as auto. Ordered tier: from a workspace .sandy/config, api_key and the value the environment or host config resolved (default auto) are passive-safe; any other value is approval-gated, because it brings in an account credential the host did not choose. |
| `MIRROR_MODEL` | passive | unset | 2.9.0 | experimental | Mirror CLI model override (passed as --model for that launch only; Mirror's own saved /model choice otherwise applies; default Beam-1.0-501B-A23B). |
| `SANDY_CLAUDE_AUTH` | passive | `auto` | 1.10.0 | stable | Claude Code credential selection. auto (default): a long-lived CLAUDE_CODE_OAUTH_TOKEN wins, else the host OAuth credentials file is mounted and ANTHROPIC_API_KEY is SUPPRESSED (Claude Code resolves an env key ahead of the account credentials, so forwarding both either bills per-use or parks the session on the custom-API-key startup modal). api_key: forward ANTHROPIC_API_KEY and do NOT mount OAuth credentials -- a revocable project key instead of the account refresh token, and the only way to choose per-use billing on a host that has OAuth. oauth: mount OAuth and never forward the API key or a long-lived CLAUDE_CODE_OAUTH_TOKEN (2.8.0, #437): the account login is the only Claude credential in the box, which is also what claude.ai connectors need; with no account login on the host it falls back to the token, with a warning. profile (1.11.0): use an Anthropic Console profile written by `ant auth login` (the Claude Platform CLI) -- the ONLY way to reach a workspace-bound entitlement such as Claude Mythos. Sandy copies just the selected profile (ANTHROPIC_PROFILE, else the host active_config, else default) from $ANTHROPIC_CONFIG_DIR (default ~/.config/anthropic) into an ephemeral rw mount at ~/.config/anthropic and withholds the OAuth credentials file, CLAUDE_CODE_OAUTH_TOKEN and ANTHROPIC_API_KEY, because Claude Code ranks a user_oauth profile BELOW a /login credential and below every env credential -- measured on 2.1.263. Never probed by auto. Ordered tier (2.9.0): from a workspace .sandy/config, api_key and the value the environment or host config resolved (default auto) are passive-safe; any other value, including profile, is approval-gated, because it brings in an account credential the host did not choose (before 2.9.0 only oauth was gated, so a workspace auto silently replaced a host api_key with the account refresh token). api_key narrows only when there is a key: with no ANTHROPIC_API_KEY it falls back to the mode the environment or host config resolved when that is oauth or profile, and to auto otherwise, so a free workspace api_key can never end up wider than the host's choice. |
| `SANDY_TOOL_AUDIT` | passive | `0` | 1.4.0 | stable | Seed a Claude Code PreToolUse audit hook (HF-incident Issue 6) that appends {ts,tool,args} JSONL to ~/.claude/tool-audit.jsonl for per-session tool-use telemetry — instrumenting the agent harness itself, not just the box. Only-if-absent: a user's own PreToolUse hook is never clobbered. Passive-safe (only ADDS visibility). Claude-only (no equivalent seam for codex/gemini/opencode). Not tamper-proof against a determined agent (runs in-box) — telemetry for the primary wrong-but-not-evil adversary. Default 0 (off). |
| `SANDY_CLAUDE_USAGE` | passive | `1` | 2.9.0 | stable | Claude Code status line shows which credential the session bills against (the operator's label from $SANDY_HOME/credential-labels, its fingerprint, or the account login's email), its plan usage (7-day and 5-hour windows) and the last reply's output rate, and records each usage change to ~/.claude/rate-limits/ in the sandbox. Makes sandy's statusLine a managed key; a statusLine command in the host settings.json keeps running, its output printed above sandy's line. 0 restores the earlier behaviour: sandy's model/effort/context line only when no statusLine is configured, and nothing recorded. Claude-only. Passive-safe in both directions (display and a sandbox-local record only). Default 1. |
| `SANDY_CLAUDE_ACTIVITY` | passive | `1` | 2.9.0 | stable | Records each Claude Code session's turn state to ~/.claude/activity/ in the sandbox: activity-latest.json (one entry per session: working, waiting, idle or ended, the running subagent count, and the time of its last hook event) and one JSONL line per change in activity-YYYY-MM-DD.jsonl, kept 14 days. Hook commands in the policy settings, so they run beside the user's own hooks; zero tokens and no prompt change. waiting covers a permission prompt, an AskUserQuestion question, an ExitPlanMode plan approval and a declared wait (the agent ran sandy-await-input as the last action of its turn; the policy settings allow exactly that command, so it runs with no prompt). An interrupted turn fires no hook, so its state stays working or waiting until the next event. Claude-only. sandy --print-state publishes the entries of the container's own launch, re-validated, as running_containers[].activity (2.14.0). Passive-safe in both directions (turning it off only makes activity null). Default 1. |
| `SANDY_CLAUDE_DECIDE` | passive | `1` | 2.15.0 | stable | Installs the decide-with-me skill into Claude Code and routes AskUserQuestion to it (#705). The skill comes from the latest release of rappdw/thinkkit: sandy looks the release up on the host at launch (github.com releases/latest, one bounded request, not the REST API), fetches skills/decide-with-me/SKILL.md only when the tag is new, checks it (a regular file of at most 65536 bytes whose frontmatter says name: decide-with-me) and bakes it into the Claude image, which rebuilds only when the file's content changes; nothing is fetched in the container. At launch user-setup.sh copies it to ~/.claude/skills/decide-with-me; a copy of your own there is left alone with a warning. Two PreToolUse hooks on AskUserQuestion are registered in the policy settings when the image carries the skill: a command hook blocks a call that batches two or more questions, and a small-model prompt hook blocks a single question that is a decision for the user (a trade-off, a hard-to-reverse choice, scope, security or compatibility policy) while letting plain clarifications through; either way Claude is told to run the skill and walk you through the decision one at a time. A model judges, so this is routing for convenience, never a boundary. 0 turns off the lookup, the install (sandy's own copy is removed) and the hooks. SANDY_OFFLINE=1 skips the lookup. Claude-only. Passive-safe. Default 1. |
| `SANDY_CLAUDE_BRIEF` | passive | `1` | 2.17.0 | stable | Installs thinkkit's sitrep skill into Claude Code and, with permission prompts off, asks Claude to keep its status brief current (#746). The skill comes from the latest release of rappdw/thinkkit through the same one host-side lookup as decide-with-me (github.com releases/latest, one bounded request, not the REST API): sandy fetches skills/sitrep/SKILL.md only when the tag is new, checks it (a regular file of at most 65536 bytes whose frontmatter says name: sitrep and which has a line '## Keeping the file current') and bakes it into the Claude image, which rebuilds only when the file's content changes; nothing is fetched in the container. At launch user-setup.sh copies it to ~/.claude/skills/sitrep; a copy of your own there is left alone with a warning. Under SANDY_SKIP_PERMISSIONS=true (bypassPermissions), when the image carries the skill, a managed CLAUDE.md in /etc/claude-code asks Claude to rewrite its status brief through sandy-brief at the end of every turn that did work (one extra tool call per working turn); with prompts on there is no such instruction. 0 turns off the lookup, the install (sandy's own copy is removed) and the instruction. SANDY_OFFLINE=1 skips the lookup. Claude-only. Passive-safe. Default 1. |
| `SANDY_CODEX_ACTIVITY` | passive | `1` | 2.9.0 | stable | Records Codex session activity to ~/.codex/activity/ with the same v1 record as Claude, agent codex and session_name null. Managed hooks in /etc/codex/requirements.toml; Interrupt records idle and PermissionRequest records waiting. sandy --print-state publishes this launch's entries, re-validated, as running_containers[].activity (2.14.0). Default 1; passive-safe in both directions. Respects disabled Codex hooks and warns; requires an image with the shared helper and Codex 0.164.0 or newer (validated floor). |
| `SANDY_CLAUDE_CONNECTORS` | passive | `0` | 1.9.0 | stable | Expose the claude.ai ACCOUNT connectors (Gmail, Google Drive, ...) inside the sandbox (#129). Default 0 = SUPPRESSED. The OAuth token sandy mounts is account-scoped, so without this every connector the user ever enabled on claude.ai was reachable from EVERY sandbox -- including untrusted-repo sessions, with no extra prompt -- which is ambient authority crossing the per-project boundary sandy exists to draw. Implemented by seeding Claude Code's disableClaudeAiConnectors as a MANAGED settings.json key (always overwritten, both directions): Claude resolves it true-in-ANY-settings-scope-wins, so writing false is not enough to expose them -- an inherited true from the host settings.json would win. VALUE-AWARE TIER: 0 is passive-safe wherever it is set, but =1 WEAKENS the sandbox, so a workspace .sandy/config setting it triggers the per-workspace approval prompt like SANDY_EGRESS_NO_ISOLATION=1. Claude-only (the account-connector rider is a Claude Code phenomenon); gates AUTO-FETCHED connectors only -- a server passed explicitly via --mcp-config still follows the normal MCP trust flow. |
| `SANDY_SUSPICIOUS` | passive | `0` | 1.9.0 | experimental | Hardened-credential posture for a workspace you actively distrust (#130) -- the pre-broker slice of #121. When 1: (a) the mounted Claude .credentials.json is REWRITTEN to drop claudeAiOauth.refreshToken, so an exfiltrated copy is worth only the remaining access-token lifetime (hours) instead of permanent renewable account access; the strip is verified after the rewrite and FAILS CLOSED -- if it cannot be performed or verified, no credentials file is mounted at all; (b) if ANTHROPIC_API_KEY is set and no long-lived CLAUDE_CODE_OAUTH_TOKEN is, the API key is used and OAuth credentials are not mounted (clean, instantly-revocable compartmentalization); (c) claude.ai account connectors are forced off, overriding an approved SANDY_CLAUDE_CONNECTORS=1; (d) egress DEFAULTS to strict -- an explicit egress setting still wins but is named loudly. Since 1.12.0 this also covers SANDY_CLAUDE_AUTH=profile (#252): the ephemeral copy of the Console profile has its refresh_token stripped (the host profile is never touched) and cred_mode becomes profile-access-only; a strip that cannot be performed or verified mounts NO profile at all. The resolved posture is recorded as cred_mode in /etc/sandy-session.json so a run protection level is provable after the fact. Passive-safe to turn ON from a committed .sandy/config (a repo may make itself tighter); =0 from a workspace is approval-gated (never looser). HONEST LIMITS: in-session token refresh stops working once the access token expires (rerun sandy or /login -- acceptable for a deliberately short suspicious session); a long-lived CLAUDE_CODE_OAUTH_TOKEN is NOT shrunk by this (recorded honestly as cred_mode oauth-token, with a warning); Claude-only for the credential specifics; real prevention (token never in-container) is #121. |
| `SANDY_CROSS_SESSION_INBOUND` | passive | unset | 1.10.0 | experimental | Claude-only. Pins Claude Code crossSessionInbound (accept = deliver messages from other sessions on this container without a prompt; hold = queue for approval; refuse = drop with a sender-visible status) by writing the SAME resolved value into TWO places every launch, merge-preserving and idempotent: the sandbox's own claude/settings.json (mounted RW as the container's ~/.claude/settings.json, i.e. Claude Code userSettings) and the WORKSPACE project file .claude/settings.local.json (mounted :ro). This split is measured, not assumed, against Claude Code 2.1.251: accept only takes effect when present in userSettings (workspace-file accept alone is a no-op there); hold/refuse are honored from either, and the workspace file's copy is tighten-only so it cannot be loosened by a stale accept and still wins over userSettings when a repo hand-edits it stricter. Never writes ~/.claude/settings.json on the HOST. Default is CONDITIONAL, which is why the schema default is empty, and as of 2.4.0 (#380) it is keyed on a DECLARED NEED rather than on any entry: accept iff a SELECTED feature manifest declares `"receives": ["cross_session"]` AND this is not a headless (-p), --remote or --provision run (none of those leave a session for anything to deliver into), else refuse. An entry alone, with no feature declaring the need, resolves refuse. (Pre-2.6.0 sandy also accepted on the strength of a feature entry alone -- announced for removal in README's Deprecated table in 2.5.0 (#382) and removed in 2.6.0; see docs/DESIGN-NOTES.md "Cross-session inbound".) A declared need is independent of whether any entry process runs at all -- `receives` is its own, separate, privileged statement of what a feature needs to receive, decoupled from whether that feature ships an `entry`. Value-aware tier: hold and refuse are passive-safe wherever set; accept set via a workspace .sandy/config is approval-gated (it lets any process at the workspace uid inside the container inject a turn) -- unchanged, whichever default path resolved it. Residual: the userSettings target is RW in-container (required for /plugin install), so unlike the :ro workspace copy it is agent-mutable mid-session; sandy resets it on the next launch, not mid-session. Recorded in /etc/sandy-session.json as cross_session_inbound, with cross_session_inbound_source (one of explicit, feature:<name> or default) naming WHY. See docs/security/CROSS_SESSION_INBOUND.md. |
| `SANDY_RELAY` | passive | unset | 1.11.0 | deprecated | REMOVED in 2.6.0 (#382) after its 2.5.0 announcement: setting it from ANY source (environment, host config or a workspace .sandy/config), to any value, is a HARD ERROR naming the replacement -- add the sandbox to a feature manifest's "sandboxes": {"exclude": [...]}. There is deliberately no per-feature off switch and no replacement key. The key stays in the passive tier only so the loader recognizes it and fails rather than silently ignoring it as unknown. |
| `SANDY_OFFLINE` | passive | `0` | 2.4.0 | stable | Offline mode (#219): skip the lookups a launch makes only to learn whether something NEWER exists -- the per-agent version checks (a hit forces a --no-cache agent rebuild), skill-pack version resolution from GitHub (falls back to the local cache, then the built-in pin), the decide-with-me and sitrep skill release lookup (falls back to the copy sandy already holds), and sandy's own release nag. Builds that are REQUIRED still run: a missing image or a changed Dockerfile builds through the build-reachability gate and fails there as it always has. For a known-bad network (in-flight wifi, captive portal) or an air-gapped host, where the checks cost latency and a detected update would force a rebuild that cannot succeed. The one-shot CLI form is --no-update-check, which wins over this key. Passive-safe: it defers the auto-patch pickup the wrapped-agent CVE posture relies on, but only until the next launch without it -- equivalent to not relaunching -- and it is never silent: one line at launch, one at session end, and 'offline': true in /etc/sandy-session.json. Default 0. |
| `SANDY_GH_ACCOUNT` | passive | unset | 2.9.0 | stable | Which forwarded gh account is active in the container. Sandy forwards every account the host's gh is logged in to; without this it picks: the only account; else the account named like origin's owner; else the first account GitHub says can push to origin (one API call per account at launch -- what an org-owned repo needs, since no account is named like the org); else the host's active gh account. Chosen on the host at launch, recorded in the session marker as github{account,reason}, and shown by sandy --accounts. The push check is skipped with SANDY_OFFLINE=1. Set it where more than one account can push and the choice is a preference, or host-wide so switching the host's active gh account does not change sandboxes. A name that is not one of the host's accounts warns and falls back to that automatic choice. Passive-safe: it only chooses among tokens already forwarded. |
| `SANDY_AUTO_APPROVE_PRIVILEGED` | env-only | unset | 0.11.2 | internal | Bypass TWO of the launch approval gates: the passive-privileged config-key prompt AND the per-project .sandy/Dockerfile build prompt (an unreviewed project image then builds, running its RUN commands on the host docker daemon with unfiltered network). It does NOT bypass the dangerous-symlink gate, deliberately: that gate is built so no approval of a new escaping symlink can happen without a deliberate human act (a new escape is a hard error, never a re-prompt), and a blanket bypass would silently mount every future escape read-write. Nor, for the same reason, does it answer the 2.12.0 approval of a git directory outside the workspace that a .git file names (#598). Env-only, so a committed config cannot set it. Intended for CI / test harnesses only. |
| `SANDY_CHANNEL` | env-only | unset | 2.8.0 | stable | Which build `sandy --upgrade` installs (install.sh reads the same variable). Unset (default): the latest GitHub release, the version the update notice names; a dev or rc build newer than that release is left alone. release: the same, except that it also replaces a newer dev or rc build with the release. dev: the head of main, pinned to its commit and recording it, so --version tells dev builds apart and the next dev upgrade compares commits. Env-only: it is read before any config file is loaded. A failed release lookup is an error, never a silent fallback to main. |
| `SANDY_CLAUDE_SESSIONS` | env-only | `1` | 2.9.0 | stable | Set to 0 for one launch to ignore the workspace's named Claude sessions (.sandy/sessions/*.md) and get an ordinary claude pane. Default 1: on an interactive or --start launch with claude selected, each session file brings up one named background Claude Code session (created when missing, resumed when found) and the claude pane runs Claude Code's agent view. Env-only, so a committed config cannot switch an operator's agents off. |
| `SANDY_DEBUG_CLEANUP` | env-only | unset | 0.11.4 | internal | Print session-stub cleanup diagnostics on exit. |
| `SANDY_HOST_ID` | env-only | unset | 1.8.0 | stable | Operator override for the host_id reported by --print-state (#179), advisory identity for multi-host fleet aggregation (sandbox names hash only the workspace path, so the same path on two hosts collides). ENV-ONLY -- a committed .sandy/config can never set it, which would otherwise forge the identity of whatever machine the repo is cloned onto. Default is uname -n (host_id_source: hostname); a valid override reports host_id_source: env. Invalid or empty values are silently ignored and fall back to uname -n -- no warning, ever, since --print-state guarantees 0 bytes of stderr. |
<!-- END AUTOGEN:config-keys-table -->

### Model Validation

`SANDY_MODEL` is validated against `^[a-zA-Z0-9._-]+$` to prevent injection.

---

## 3. Versioning

### Version Variables

- **`SANDY_VERSION`**: `X.Y.Z` for releases, `X.Y.(Z+1)-dev` for post-release development
- **`SANDY_COMMIT`**: Empty in source; baked in by `install.sh` for local installs; detected from git at runtime if empty

### Full Version String

`sandy_full_version()` produces strings like `0.7.11-dev-a1b2c3d` by combining `SANDY_VERSION` and the commit hash.

### Update Check

Compares only `SANDY_VERSION` (not hash) against GitHub release tags via `https://api.github.com/repos/rappdw/sandy/releases/latest`. Result cached in `~/.sandy/.update_check` with 24-hour TTL.

---

## 4. Per-Project Sandboxes

### Naming

Each project directory gets a sandbox at `~/.sandy/sandboxes/<NAME>-<HASH>/`:
- `<NAME>`: Sanitized `basename` of project directory (alphanumeric, dots, hyphens)
- `<HASH>`: First 8 characters of SHA256 of the **canonicalized** project path (via `pwd -P` — resolves symlinks and folds case-collisions on case-insensitive filesystems — then, on macOS, the `/System/Volumes/Data` firmlink fold of Appendix D.8)

Each launch also writes `$SANDBOX_DIR/WORKSPACE.json` (non-hidden) — a structured forensic record of which workspace the sandbox belongs to. Fields:

```json
{
  "schema_version": 1,
  "sandbox_name": "myproject-a1b2c3d4",
  "workspace_path": "/Users/dan/dev/myproject",
  "workspace_path_uncanonicalized": "/Users/dan/dev/MyProject",  // optional
  "first_seen_at": "2026-04-26T17:33:01Z",
  "last_seen_at": "2026-04-27T09:14:22Z",
  "sandy_version_first": "0.11.5-dev",
  "sandy_version_last": "0.12.0-dev"
}
```

`workspace_path_uncanonicalized` is present only when the user's typed `pwd` differs from the canonical `pwd -P` (a case-collision or symlinked alias) — useful when diagnosing why two sandboxes ended up with overlapping state. `first_seen_at` is preserved across launches; the `_last` fields refresh on every launch.

On launch, sandy scans sibling sandbox directories: any whose `workspace_path` field matches the current `WORK_DIR` is reported as a likely duplicate via `warn`. For legacy sandboxes lacking `WORKSPACE.json` entirely, sandy falls back to a heuristic: case-insensitive `<NAME>` match with a different `<HASH>`. Detection is read-only — sandy never auto-merges sandbox state, since accumulated settings/plugins/package caches make manual review the right call.

### Workspaces sandy refuses (#636)

The workspace is bind-mounted read-write, so a launch refuses outright, with no approval and no setting to override it, a workspace (physical, `pwd -P`) that is:

- **`$HOME`, or a directory holding it** (`/Users`, `/`): mounted, it hands the agent `~/.ssh`, cloud and git credentials, browser profiles and, by default, `$SANDY_HOME`.
- **`$SANDY_HOME`, a directory in it (a sandbox directory), or a directory holding it**: every sandbox's credentials and history, the approval records, and the host `config`/`.secrets`.

The home directory is `$HOME` **and** the account's own home from the user database (`getpwuid`, read by a `bash` started with no `HOME` in its environment; `_sandy_account_home`. Unsetting `HOME` in the running shell is not enough: bash 5.3 on macOS then expands `~` from the environment it started with), so an empty, unset or wrong `HOME` does not hide it. Two judgments run, and either refuses:

- **Spelling.** `$HOME` and `$SANDY_HOME` are compared physically too (`_sandy_phys_dir`), with a path boundary (`/Users/x` does not hold `/Users/xy`), so a link spelling of either is judged where it lies. On macOS `_sandy_phys_dir` also folds a `/System/Volumes/Data` spelling (D.8). This is the rule the #598 gitdir judgment applies (E.8 "A gitdir outside the workspace", step 3); both go through `_sandy_guarded_rel`.
- **Identity.** `pwd -P` resolves links but does not fold letter case on a case-insensitive volume (`/users/dan` for `/Users/dan` on default APFS), a macOS firmlink (`/System/Volumes/Data/Users/dan`) or a bind mount. So the directories along each path are compared by device and inode (`[ a -ef b ]`, `_sandy_same_dir` / `_sandy_ancestor_is`, builtins only): refused when the home directory or one of its ancestors is the workspace, when the workspace or one of its ancestors is `$SANDY_HOME`, or when `$SANDY_HOME` or one of its ancestors is the workspace.

A `$HOME`, account home or `$SANDY_HOME` that is not a directory is not judged. `_sandy_guarded_judge` holds both judgments; `_sandy_workspace_judge` (home first) and the gitdir judgment of E.8 step 3 (sandy first) both use it.

The check runs right after `WORK_DIR` is resolved, before anything is made for the workspace: no sandbox directory, lock, approval file, daemon log or image build. Message: `Refusing to use <dir> as the workspace: it is your home directory.` (or `it holds your home directory (<home>)`, `it is sandy's own state directory ($SANDY_HOME)`, `it is inside …`, `it holds …`), then why, `Nothing was started.`, and `Run sandy from a project directory, or name one with --workspace PATH.` When `$SANDY_HOME/sandboxes/` already holds a sandbox for that directory (an earlier sandy made it), a last line names the command that removes it: `sandy --remove-sandbox --workspace <dir>`. It applies to:

- foreground, headless (`-p`) and `--build-only` launches, and `--login` (which launches): exit `1`;
- `--start`: the client refuses before it forks a supervisor and exits `6` (refused before launch); its approval pre-pass and the supervisor refuse too (exit `1`, the supervisor writing the `.fatal` marker);
- `--provision`: refused before its plan, exit `1` (with `--all`, that workspace's provision fails);
- `--approvals`: an incomplete report (`complete: false`) whose `error` says the workspace is refused, exit `1`;
- `--rsync` / `--rsync-from`: refused, exit `1`, `Nothing was copied.`, for this host's workspace (before any `ssh`), and for the other host's, judged from its probe, both ways: by spelling (`home_p`, `sandy_home_p`: its physical `$HOME` and SANDY_HOME, the latter spelled by `_rsy_canon` from its nearest existing parent when it does not exist yet), and by the identity verdict the probe computes there (`_SANDY_RSY_GUARD_SH`, the same three `-ef` walks in POSIX `sh`) and prints as its **last** line, `guard=home|sandy|none` (`unknown` when that shell's `test` has no `-ef`, which the caller refuses). Only the last line is read, so a remote path holding a newline cannot forge it; a probe that does not end with a verdict, or ends with `guard=unknown`, is refused (`… did not end with its workspace judgment (last line: <line>) …`, the line reduced to printable ASCII). `--rsync-from` skips the source workspace's size and credential listing when the verdict refuses: `--rsync: refusing the workspace <dir> on <host>: it is or holds that host's home directory (<home>).` (or `… that host's sandy state directory (<dir>)`).

`--update-sessions` skips a session whose workspace is refused, with `<session>: sandy now refuses its workspace <dir> (<why>) — skipping it. End it with: sandy --stop --workspace <dir>; then sandy --remove-sandbox --workspace <dir>`, and its plan reason is `workspace refused (#636)`. `--attach` and `--stop` do not refuse (they reach a session an older sandy started), and neither do the maintenance commands that never launch (`--remove-sandbox`, `--reset-sandbox`, `--unlock`, `--ack-report`, `--print-state`, `--exec`), so a sandbox made for such a workspace before this check can be inspected and removed.

### Host-side path contract (stable, 2.7.0, #386)

Host-side tools (fleet adapters, UIs, dashboards) need some way to find what runs inside a sandbox. This section is the **only** part of the sandbox directory they may depend on. Everything else under `$SANDY_HOME` is private and may change in any release (see "Directory Layout" below). Stable here means the same as for the "Pane-identity contract" in §12: renaming or removing any of these facts is a breaking change, governed by README's `## Deprecated` table (announced in an `X.0.0` and removed no earlier than a later `X.Y.0`, or announced in a minor and removed no earlier than the next `X.0.0`).

**Find a sandbox from `--print-state`, never by constructing its path.** Every path below is relative to that sandbox's `sandboxes[].path`. The slug, the hash and `$SANDY_HOME`'s own layout are not part of the contract. "A consumer constructs a path sandy owns" has broken three times already (#248, #345, #353), which is why this contract publishes as few paths as possible.

**1. Agent home mapping.** Each selected agent's home directory inside the container is a bind mount of one directory in the sandbox. Anything an in-container process writes under that home is therefore readable on the host at the mapped path.

| host (under `sandboxes[].path`) | container | mounted when |
|---|---|---|
| `claude/` | `~/.claude/` | `claude` is among the launch's agents |
| `gemini/` | `~/.gemini/` | `gemini` is among them |
| `codex/` | `~/.codex/` | `codex` is among them |
| `grok/` | `~/.grok/` | `grok` is among them |
| `mirror/` | `~/.mirror/` | `mirror` is the launch's agent (2.9.0) |
| `opencode/config/` | `~/.config/opencode/` | `opencode` is among them |
| `opencode/share/` | `~/.local/share/opencode/` | `opencode` is among them |
| `antigravity/gemini/` | `~/.gemini/` | `antigravity` is among the launch's agents (2.13.0; never together with `gemini`) |
| `antigravity/config/` | `~/.config/antigravity/` | `antigravity` is among them (2.13.0) |

The two `antigravity/` rows were added in 2.13.0; additive, nothing above changed. `antigravity/` itself is never mounted: `antigravity/gemini/` is Antigravity's own `~/.gemini`, and Gemini CLI's `gemini/` is never mounted in a session that runs `antigravity`.

Sandy promises the **mapping, not the contents**. Files Claude Code, another agent or a third-party daemon writes there belong to their writer. The files sandy itself seeds there (for example `claude/settings.json`) are not part of this contract; read what sandy resolved from `--print-state` instead (`cross_session_inbound`, `agent_args`). The container home is `/home/sandy` (2.0.0). Pinned by `run-tests.sh` §177(1), which runs the real mount assembly for each agent alone and asserts these pairs exactly.

**2. Feature mount destinations.** A feature manifest's mount `name` determines its container path (FEATURE-MANIFEST.md D5):
- `payload` → `/opt/sandy/features/<feature>` (read-only by default);
- `.` → `~/.<feature>/`;
- `<name>` → `~/.<feature>/<name>`.

A supervised entry's own state directory is `/opt/sandy/feature-state/<feature>`, exported to that entry as `SANDY_FEATURE_STATE`. An entry reads the variable; it never constructs the path.

**3. Daemon container labels.** A daemon-mode agent container carries:

| label | value |
|---|---|
| `sandy.daemon` | `true` |
| `sandy.workspace_path` | the canonical workspace path |
| `sandy.session` | the sandbox name (`sandboxes[].name`) |
| `sandy.started_at` | UTC launch time |
| `sandy.daemon_pid` | the host supervisor's pid |
| `sandy.updated_at` | UTC time, present only on a restart made by `--update-sessions` |

Other `sandy.*` labels (`sandy.managed`, `sandy.role` (run-time: `agent` or `proxy`), `sandy.launch_id` (run-time, 2.14.0, #685: on every agent run, daemon, headless or terminal, never on the proxy; the value of the run's `-e SANDY_LAUNCH_ID`, which `--print-state` reads from the same `docker ps` it already makes to tie a container to the activity records it wrote; it also uses it to find that launch's marker copy for `running_containers[].container_workspace_path`, #689; `--update-sessions` reads the same copy for the `agents` the container recorded, 2.16.0, #729, and `--restart` reads it likewise, 2.16.0, #730), `sandy.provision_id`, `sandy.provisioned_at`, the image labels `sandy.feature_entries`, `sandy.proxy_src` and `sandy.proxy_epoch`) are internal; the proxy's two are published through `--print-state` as `proxy_image_src`/`proxy_image_epoch`.

**4. Status-brief directory (2.17.0, #744).** `brief/` is mounted read-write at `/opt/sandy/brief` in every agent container, whichever agents the launch runs. An agent writes its status brief there as `<agent>.json` (format: Appendix C.11); the container path is also in the marker's `brief_dir` and the `SANDY_BRIEF_DIR` variable. A tool on the host reads the briefs with `sandy --print-briefs --json`, not by listing the directory.

**Also a contract, but documented elsewhere:**
- the in-container session marker at `/etc/sandy-session.json` (its host copy is private; use `--print-state`);
- the pane-identity contract (§12);
- `$SANDY_HOME/features/<f>/selected.json`, the feature selection record, including its `removed` member (Appendix C.10, 2.17.0, #740);
- the `--print-state` document itself (`SPEC_INTROSPECTION.md`).

### Directory Layout

**Private.** This tree describes the current implementation, for maintainers and debugging. Only the paths in "Host-side path contract" above are stable; everything else here may move, be renamed or disappear in any release. A host tool that needs a value from one of these files should get it from `--print-state`; if `--print-state` doesn't carry it, ask for a field, not a path.

```
~/.sandy/sandboxes/
├── <name>-<hash>/                 # one per workspace; <name>-<hash> is sandboxes[].name
│   ├── claude/                    # CONTRACT → ~/.claude (settings.json, projects/, plugins/, hooks/, …)
│   │                              #   .claude.json: Claude Code's global config (CLAUDE_CONFIG_DIR, #400);
│   │                              #   an operator MCP server block goes here
│   │                              #   sessions/<pid>.json|.key: Claude Code's live-session registry; every
│   │                              #   launch prunes these once no container can exist (#407)
│   ├── gemini/                    # CONTRACT → ~/.gemini
│   ├── codex/                     # CONTRACT → ~/.codex (config.toml, auth.json when seeded)
│   ├── grok/                      # CONTRACT → ~/.grok
│   ├── mirror/                    # CONTRACT → ~/.mirror (config.json, state.db, cli.db, logs/,
│   │                              #   reflection_api_key when saved or seeded; 2.9.0)
│   ├── opencode/
│   │   ├── config/                # CONTRACT → ~/.config/opencode
│   │   └── share/                 # CONTRACT → ~/.local/share/opencode
│   ├── antigravity/               # never mounted itself (2.13.0)
│   │   ├── gemini/                # CONTRACT → ~/.gemini (agy's own; never gemini/)
│   │   └── config/                # CONTRACT → ~/.config/antigravity
│   ├── pip/                       # → ~/.pip-packages (PYTHONUSERBASE)
│   ├── uv/                        # → ~/.local/share/uv
│   ├── npm-global/                # → ~/.npm-global
│   ├── go/                        # → ~/go (GOPATH)
│   ├── cargo/                     # → ~/.cargo
│   ├── venv/                      # → <workspace>/.venv overlay (when the workspace has a .venv/)
│   ├── brief/                     # CONTRACT → /opt/sandy/brief (rw): the agents' <agent>.json status briefs (2.17.0, #744)
│   ├── feature-state/<feature>/   # → /opt/sandy/feature-state/<feature> (rw), one per adopted entry
│   ├── launch/<id>/               # what THIS launch hands its container (#400): deleted at the next launch
│   │   ├── sandy-session.json     #   → /etc/sandy-session.json (ro), the mount source of the marker
│   │   ├── agent-args/            #   → /opt/sandy/agent-args (ro), merged agent_args files (#363)
│   │   ├── gemini-system-settings.json # → /etc/sandy-gemini/effort.json (ro), with gemini + SANDY_EFFORT or (2.10.0) a selected auth type (B.10)
│   │   ├── worktree-dotgit        #   → <workspace>/.git (ro), a linked worktree's .git file as the container spells it (2.12.0, #582; E.8)
│   │   ├── worktree-gitdir        #   → <common dir>/worktrees/<name>/gitdir (ro), its back-pointer, likewise
│   │   └── sandy-proxy.json       #   → the proxy's /etc/sandy-proxy.json (when the proxy is on)
│   ├── workspace-*/               # writable overlays: .claude/commands|agents|plugins, gemini commands
│   ├── agent-args.<agent>         # operator per-agent args (privileged by location)
│   ├── sandy-session.json         # host copy of /etc/sandy-session.json (read it via --print-state)
│   ├── WORKSPACE.json             # workspace lineage (see "Naming")
│   ├── proxy.log                  # egress proxy log (when the proxy is on)
│   ├── .sandy_created_version     # version tracking (see docs/DESIGN-NOTES.md "Sandbox version tracking")
│   ├── .sandy_last_version
│   ├── .sandy-approved-symlinks.list, .sandy-approved-gitdir, .protected-existed-at-launch, .head-at-launch,
│   │   .claude-perm-mode-at-launch, .project_build_hash, …   # launch bookkeeping
│   ├── .session-end-report        # 0600: a daemon session's session-end report, until --ack-report (§9; copied by --rsync like the workspace it describes)
│   ├── .protected-copies/         # 0700: launch copy of each protected file, by SHA-256 (§9; pruned after 30 days unused)
│   ├── .uchg-locked               # macOS only, while a session runs: the files sandy set chflags uchg on (§9)
│   ├── .commondir-seeded          # while a session runs: the commondir files (and a worktree's empty config.worktree) sandy created (§9)
│   ├── .gitdir-holds              # while a session runs: <key><TAB><git dir as spelled, hex> per git dir it holds (§9, #596)
│   ├── .protected-provisional/    # 0700: <launch id>.snap + .info, the launch snapshot of a session whose
│   │                              #   container may have outlived it, kept to judge again once it is gone (§9, #584)
│   │   (these, like .protected-existed-at-launch, are never copied by --rsync / --rsync-from)
│   └── .v1-backup/                # only on a sandbox migrated from the v1 layout
├── <name>-<hash>.claude.json      # LEGACY (≤2.6.x): moved into <name>-<hash>/claude/.claude.json at the next launch (#400)
└── .<name>-<hash>.lock/           # the per-workspace launch mutex
~/.sandy/build-locks/              # 0700, private: single-flight image builds (2.16.0, #727; §5 "Build Hash Caching")
├── .<image>.lock/                 #   while that image builds: owner = holder pid, then its start
└── .<image>.built                 #   the last successful build: pid, lock taken, finished, start
~/.sandy/gitdir-holds/             # 0700, never mounted: one dir per git dir a session holds (§9, #596)
└── x<physical path, hex>/         #   (or s<SHA-256> for a path over 100 characters); 0700
    ├── path                       #   the physical path, hex
    ├── holder.sandy-<name>-<hash> #   one per session holding it: pid<TAB><launcher pid>, start<TAB><its start>, ws<TAB><workspace, hex>
    ├── .commondir-seeded          #   the seeds sandy created in it, whichever session did (the record format)
    ├── .uchg-locked               #   macOS: the flags sandy set in it, whichever session did
    └── lock                       #   a short mutex (noclobber create; pid, then its start; a dead process's is taken over)
```

**Legacy leftovers.** Older sandboxes may still carry directories that no current launch creates:
- `relay-state/` (2.2.0–2.5.x): removed at the next launch, with one info line.
- `handoff/` (≤2.1.x): inert; `--reset-sandbox` destroys it.
- `relay-bin/` (≤2.1.x): a leftover entry is a hard error naming the manifest `entry`.
- `features/` (1.15.x): never read.
- `gstack/` becomes `gstack.migrated/` on the first 0.12+ launch.

**Layout migration (v1 → v1.5)**: On each launch, sandy detects the v1 layout marker (`settings.json` at the sandbox top level with no `claude/` subdir) and moves Claude-owned entries into `claude/`. Idempotent; pre-existing pkg-persistence and workspace-* directories are untouched.

### Seeding

Whenever `claude` is in `SANDY_AGENT`, sandy regenerates `<NAME>/claude/settings.json` **on every launch** (not just first run). As of 0.11.3 this is a plain rw file inside the sandbox mount — the pre-0.11.3 `:ro` sidecar overlay was reverted because it broke `/plugin install` with EROFS. The steps are:

1. Base: read host `~/.claude/settings.json` (or start from `{}` if absent).
2. Overlay: read the previous sandbox `<NAME>/claude/settings.json` (if it exists) and preserve `enabledPlugins` from it onto the base, so plugin installs survive across launches.
3. Merge sandy-required defaults (`spinnerTipsEnabled`, `tui`, `skipDangerousModePermissionPrompt`, `skipAutoPermissionPrompt`) if not already present. **`tui` is seeded as `"fullscreen"` only when the host `settings.json` has no top-level `tui` key** (#720): any host value, `"default"` included (even `null`), is the operator's and comes through unchanged, in every branch. The fullscreen renderer takes the mouse itself, so a drag selects text in Claude Code; the classic renderer leaves the drag to tmux copy mode. The last-resort branch reads that one host key with `_sandy_json_get_top` (a string value in `[A-Za-z0-9_.:@/+-]` is copied; any other value, or a host file it cannot read with certainty, leaves `tui` out and prints a launch warning naming the cause). An existing sandbox `settings.json` in that branch keeps its content and is not given `tui`. sandy sets no `CLAUDE_CODE_NO_FLICKER` and adds no config key. `skipAutoPermissionPrompt` suppresses the 2.1.x auto-mode default offer and tracks `SANDY_SKIP_PERMISSIONS`. **While `SANDY_SKIP_PERMISSIONS` is on (the default), the two prompt-skip keys are managed** (#505): forced to `true` in the node and jq branches, so a host `false` cannot leave the bypass-mode warning dialog up under `--start`, where nobody can answer it. Overriding a host value prints a warning naming the key. The last-resort branch (neither `node` nor `jq`) writes them `true` in a new file, and in an existing sandbox `settings.json` forces them with a small tokenizer (`_sandy_json_set_top`, whose boolean form is `_sandy_json_force_top_true`) that edits only those top-level values and keeps the rest of the file byte for byte, warning per overridden key. A file it cannot edit with certainty (not one object, a duplicated key, a value that is neither `true` nor `false`, an escaped top-level key) fails the launch with an error naming the file, and `--start` gets the `.fatal` marker. With `SANDY_SKIP_PERMISSIONS=false` they stay only-if-absent and a host value is kept. **`teammateMode` is deliberately NOT seeded** (1.7.0): the `--teammate-mode` CLI flag governs the session, so seeding the file too only created a second, divergable source of truth. `SANDY_TEAMMATE_MODE` is also empty by default, so sandy passes no `--teammate-mode` flag at all unless a user opts in; a host `settings.json` value is left untouched. When `SANDY_SKIP_PERMISSIONS=true` (the default), also set `permissions.defaultMode = "bypassPermissions"` (overwrite, not merge — toggling `SANDY_SKIP_PERMISSIONS` between launches reliably propagates). When `SANDY_SKIP_PERMISSIONS=false`, the key is removed if previously sandy-set. `permissions.disableBypassPermissionsMode` (host policy) is left alone.
4. Merge `extraKnownMarketplaces` entries for `claude-plugins-official` and `sandy-plugins`; scrub deprecated entries (`thinkkit`, `ait`, `pka-skills`).
5. Write the merged result back to `<NAME>/claude/settings.json`.
6. (First run only) Copy host `~/.claude.json` → sandbox `<NAME>/claude/.claude.json`, stripping the `projects` key. Before that, a pre-2.7 sibling `<NAME>.claude.json` is moved in (#400).
   Every launch, sandy then merges `hasCompletedOnboarding`, `hasSeenAutoDefaultNudge` and `hasSeenAutoDefaultNotice`, and pre-trusts the workspace (`projects[<container workspace>].hasTrustDialogAccepted`). The host does this with `node`. **`user-setup.sh` applies the same keys again inside the container** (#505), after it moves the staged files into place and before any agent starts. The image always has `node`, so a host without `node` still comes up past the trust, theme and auto-mode dialogs. The host prints one `info` line saying the container will apply them. The container step writes only when a key is missing or not `true`, keeps the file mode, reads only a regular file, and leaves an unparseable `.claude.json` alone so Claude Code reports it. The no-`node` first-run seed (no host `~/.claude.json`) also writes both nudge flags itself.
7. (First run only) Copy host `~/.claude/statsig/` → sandbox `claude/statsig/` (refreshed on every launch from a separate "always-refresh statsig" block).
8. (First run only) Create all persistent subdirectories.

At container launch, `<NAME>/claude` is bind-mounted rw at `/home/sandy/.claude` — there is no child `:ro` overlay on `settings.json`. The agent can write to it (required for `/plugin install`), but sandy-managed keys are re-overwritten on the next launch.

**Consequence:** host-side edits to `~/.claude/settings.json` are picked up automatically on the next sandy launch, and the sandy-managed keys are always re-derived. Agent-owned state (`enabledPlugins`) is preserved across launches. The trade-off vs a strict reset: the agent can modify its own settings mid-session, and those modifications (to keys sandy doesn't manage) persist into the next session as well — the merge overlays rather than wipes.

Whenever `gemini` is in `SANDY_AGENT`, sandy creates `gemini/` and its `commands/`, `extensions/`, `tmp/` subdirs. Gemini settings.json is not seeded from the host (Gemini has no direct host-settings equivalent for sandy to copy).

For `SANDY_AGENT=codex`, sandy creates `codex/` and seeds `codex/config.toml` (first run only; the top-level `sandbox_mode` is then value-checked and repaired on every launch — see C.7b) with:

```toml
sandbox_mode = "danger-full-access"

[notice]
hide_full_access_warning = true
hide_gpt5_1_migration_prompt = true
"hide_gpt-5.1-codex-max_migration_prompt" = true
hide_rate_limit_model_nudge = true
hide_world_writable_warning = true
```

**No model is pinned (2.8.0)**: codex uses its own default model, so a sandbox never stays on a model OpenAI is retiring until sandy itself ships again. `CODEX_MODEL` pins one per launch (`codex -m`), and a `model` line the user writes in `config.toml` is kept. The `sandbox_mode = "danger-full-access"` line is required — codex's Landlock sandbox does not nest cleanly inside sandy's Docker container. Sandy provides the outer isolation, and the CLI is additionally invoked with `--sandbox danger-full-access` as belt-and-suspenders in `build_codex_cmd`. The `[notice]` block suppresses first-run prompts; all five documented keys are seeded even if codex adds more over time.

**Un-pin migration (2.8.0)**: an existing sandbox still carrying sandy's former pin loses it on its next launch. The step removes only an exact top-level `model = "gpt-5.4"` or `model = "gpt-5.5"` line, before the first `[section]` (a `[profiles.*]` model is the user's), and only in a file that carries sandy's seed header (`# Written by sandy on first launch`). It announces the removal in one info line. Any other model line, or a file sandy did not seed, is left alone. Like every launch-time write here it goes through the staged copy (#400). Guarded by `run-tests.sh` §200.

The `[projects."<workspace>"] trust_level = "trusted"` entry is **appended at session start by `user-setup.sh`** (not at host-time) because it needs the container-side `$SANDY_WORKSPACE` path. Re-launches are idempotent: the entry is only appended if a matching line is not already present.

### OpenCode Config Seeding

When `opencode` is in `SANDY_AGENT`, sandy creates `opencode/config/` and `opencode/share/` (mounted at `~/.config/opencode` and `~/.local/share/opencode` inside the container respectively). The seed logic for `opencode/config/opencode.json` runs whenever that file is missing in the sandbox and resolves three input states:

1. **Host config exists** at `$HOME/.config/opencode/opencode.json` → `cp` it into the sandbox. Preferred path; the user's explicit provider/model preferences win.

2. **No host config but `SANDY_LOCAL_LLM_HOST` is set** → auto-generate. Sandy probes `http://${SANDY_LOCAL_LLM_HOST}/v1/models` (3-second timeout, host-side `curl`) for the served model id, prefers `jq` for JSON parsing and falls back to a `grep`/`sed` regex extracting the first `"id":"…"`. If the probe yields a model id, sandy writes a single-provider, single-model `opencode.json` using the `@ai-sdk/openai-compatible` SDK package, with `baseURL` set to `http://host.docker.internal:<port>/v1`, the model id registered, and `"model": "local/<model-id>"` pinned as the default. The model id may contain slashes (e.g. `RedHatAI/gemma-4-31B-it-FP8-block`); opencode parses `provider/model` on the first slash, so `local/<model-id>` works regardless. If the probe fails, sandy emits a warning and proceeds without writing a config.

3. **Neither** → opencode would silently fall back to its built-in default model (currently `gemini-3-pro-preview`), which fails on first request without `GOOGLE_GENERATIVE_AI_API_KEY`. Sandy emits a `warn`-level banner enumerating the three resolutions: export an API key, write the host config, or set `SANDY_LOCAL_LLM_HOST`. Launch proceeds — the user may have an out-of-band auth path the warning didn't anticipate.

The auto-generated config is sandbox-scoped only — sandy never writes to `$HOME/.config/opencode/`. To customize, the user copies the generated file to `$HOME/.config/opencode/opencode.json`, after which the next sandbox creation will prefer state 1.

### Antigravity home (2.13.0, #611)

Antigravity CLI (`agy`) keeps its state in two places, and the container home is a tmpfs, so both are mounted from the sandbox: `$SANDBOX_DIR/antigravity/gemini/` at `~/.gemini` (`antigravity-cli/` with the sign-in token, settings and conversations; `config/`) and `$SANDBOX_DIR/antigravity/config/` at `~/.config/antigravity` (`credential-user-scope`, `plugin-secrets.json`). Both are read-write; whole directories are mounted, so a file a later agy writes there persists with no sandy change. `antigravity/` itself is never mounted, and nothing nests one home inside the other (a link planted in an agent-writable mount could redirect the next launch's mount to any host path).

- **Never Gemini CLI's home.** Gemini CLI and agy both use `~/.gemini`, so each gets its own sandbox directory there. A session that runs `antigravity` neither creates nor mounts `gemini/`, and its seeds, overlays and `.env` scan do not run. Sandy never reads, moves or merges one home into the other (no sharing, no migration). A combo naming both is refused (see "Multi-Agent Mode").
- **Creation.** `_sandy_sandbox_mkdirs` makes `antigravity/`, `antigravity/gemini/` and `antigravity/config/` on demand, component by component from `$SANDBOX_DIR`, never with `mkdir -p`. A component that is a symbolic link (dangling or not), or exists and is not a directory, is refused: `[sandy] ERROR: <path> is a symbolic link; …` (or `is not a directory`, `could not be created`), `Nothing was started.`, exit 1, and under `--start` the `.fatal` marker (the client exits 6). Sandy removes nothing there: these paths are not reachable from a container, so whatever sits there was put there on the host. An older sandbox (any 2.x) gets the three directories on its first antigravity launch; nothing else about it changes, and `SANDY_SANDBOX_MIN_COMPAT` stays `2.0.0`.
- **Host writers.** Sandy writes into `antigravity/gemini/antigravity-cli/` (the `modelProvider` sync, C.7d, and the first-run seeds below, C.7e). A host-side writer stages with `_sandy_stage_begin` / `_sandy_stage_commit` (its directory is on the three staging lists, §190: `antigravity-cli` and `antigravity-cli/cache`) and walks the path from the home root, because the agent can plant links inside.

### Antigravity first-run seeds (2.13.0, #611)

On a fresh sandbox agy stops at first-run screens: a colour choice, "Terms of Service & Data Use", and a trust dialog for the workspace (measured on agy 1.5.27, `steps/10-agy-first-run-measurements.md`; a sign-in screen comes first unless a key or ADC is used). Every non-headless launch whose agents include antigravity (terminal, `--start`, `--provision`, a combo, the login session, a non-terminal interactive launch) writes two seeds into the sandbox's agy home, after the credential is chosen (`_sandy_agy_first_run_seeds`, rows in C.7e):

- `antigravity-cli/cache/onboarding.json`: top-level `onboardingComplete` forced to `true` on every such launch, whatever it holds (a **managed** key, as Claude's `hasCompletedOnboarding` is). Other keys are kept. It is forced, not "only when absent", because agy itself writes `false` for it after any headless `-p` run in a fresh home and after a first run that was interrupted. It passes the colour and Terms of Service screens.
- `antigravity-cli/settings.json`: the container workspace path is added to `trustedWorkspaces` when it is not there (never reordered or pruned; other keys and the user's entries stay). It passes the trust dialog (agy matches the pane's working directory exactly).

Headless (`-p`) launches write nothing (no screen). Each write is staged (`_sandy_stage_begin` / `_sandy_stage_commit`) and renamed into place by `user-setup.sh`; when the `modelProvider` sync already staged `settings.json` in this launch, the seed edits that staged copy (one staged file per target). A directory component or target that is a link is removed with a warning, never written through. A seed that cannot be written (a FIFO or directory at the target, an unreadable `settings.json`, no node or jq and a value the awk writer cannot take) **refuses an unattended launch** (the `--start` supervisor, or stdin that is not a terminal; `.fatal` marker, so the `--start` client exits `6`) and only warns on a terminal.

**Terms of Service.** On a fresh sandbox agy shows "Terms of Service & Data Use": Google's warning about agent security risks, and a checkbox, **ticked by default**, agreeing to help improve Antigravity CLI by allowing Google to collect and use your Interactions data, under the Antigravity CLI Terms of Service (https://antigravity.google/terms) and the Google Privacy Policy (https://policies.google.com/privacy). **sandy passes this screen for you** (`onboardingComplete`), so every antigravity session in sandy runs with that default. If you do not want that, do not use antigravity in sandy, or opt out as Google describes. **Where the opt-out is:** the screen says it can be changed later "via my settings". In agy 1.5.27 under a Gemini API key, the answer is not stored anywhere on disk (measured: ticked and unticked leave identical files), and agy's settings file has no key for it; the setting appears to belong to your Google account. With Google OAuth sign-in (agy 1.5.27), passing the screen records only onboarding-completion flags (`consumerOnboardingComplete`, `onboardingComplete` in `antigravity-cli/cache/onboarding.json`), and no local state file records the data-use choice, so the setting is held by the Google account (only the default, ticked, choice was seen under OAuth; #611).

---

## 5. Docker Image Build Pipeline

Sandy generates all Dockerfiles, entrypoint scripts, and config files at runtime in `$SANDY_HOME/`. Each phase has content-hash-based caching — images only rebuild when their inputs change.

### Phase 1: Base Image (`sandy-base`)

**Dockerfile**: `Dockerfile.base`
**Rebuild trigger**: Content hash of Dockerfile.base changes, or `--rebuild` flag

Contents:
- **OS**: Debian trixie-slim
- **System tools**: build-essential, git, git-lfs, jq, ripgrep, socat, tmux, curl, cmake, openssh-client, less, pkg-config, gosu
- **GitHub CLI**: `gh`
- **Node.js 24 LTS**: Via NodeSource
- **Go 1.26**: Multi-arch binary from go.dev (latest 1.26.x resolved at build time)
- **Rust stable**: Via rustup (installed to `/usr/local/rustup` and `/usr/local/cargo`)
- **Bun**: Via `curl https://bun.sh/install`
- **uv**: Via `curl https://astral.sh/uv/install.sh` (installed to `/usr/local/bin`)
- **Python 3**: Debian system Python + python3-venv
- **Libraries**: libcairo2, libgdk-pixbuf-2.0-0, libpango-1.0-0, libssl-dev, ncurses-term
- **User**: `sandy` (UID 1001, shell `/bin/bash`)

### Phase 1.5: Egress Proxy Image (`sandy-proxy`, only when the proxy is on)

**Dockerfile**: `Dockerfile.proxy` (`generate_dockerfile_proxy`)
**Rebuild trigger**: sha256 of `Dockerfile.proxy` differs from `.build_hash_proxy`, or the image is missing. The Dockerfile carries a monthly `freshness-epoch` line, so the image rebuilds at least once a month; built with `--no-cache --pull`.

Two-stage: `FROM golang:1.26-trixie AS build` compiles `proxy/` (`CGO_ENABLED=0 go build -trimpath`), then `FROM scratch` with the static binary, a `HEALTHCHECK` (`sandy-proxy -healthcheck`) and `ENTRYPOINT ["/usr/local/bin/sandy-proxy"]`. The source is the local checkout's `proxy/` when sandy runs from one (the Dockerfile then carries a content hash of that tree, so a source edit rebuilds), else a `git clone` of the sandy repo at the pinned ref. The image is labelled `sandy.proxy_src` and `sandy.proxy_epoch` (see "Proxy identity labels" below).

### Phase 2: Claude Code Image (`sandy-claude-code`)

**Dockerfile**: `Dockerfile`
**Rebuild trigger**: Content hash of (Dockerfile + entrypoint.sh + user-setup.sh + tmux.conf + the `sandy-base` image id) changes, Claude Code version update, a changed `decide-with-me` or `sitrep` skill (the Dockerfile text carries each content hash, see "The `decide-with-me` skill layer" and "The `sitrep` skill layer" below), or `--rebuild` flag. The base image id makes a base rebuilt by **any** agent's launch rebuild this image on its next launch (2.9.0; see "Build Hash Caching")

Contents:
- `FROM sandy-base`
- Claude Code: Native binary installed via `curl https://claude.ai/install.sh`, relocated to `/usr/local/bin/claude` and `/opt/claude-code`
- synthkit dependencies: libpango1.0-dev, libcairo2-dev, libgdk-pixbuf-2.0-dev (WeasyPrint needs these)
- synthkit: Installed via `UV_TOOL_DIR=/opt/uv-tools UV_TOOL_BIN_DIR=/usr/local/bin uv tool install synthkit`
- `COPY`: entrypoint.sh, user-setup.sh, tmux.conf
- Claude Code version cached at `/opt/claude-code/.version`

### Phase 2 (alt): Gemini CLI Image (`sandy-gemini-cli`)

**Dockerfile**: `Dockerfile.gemini`
**Rebuild trigger**: Content hash changes (the same inputs as `sandy-claude-code`, with `Dockerfile.gemini`, including the `sandy-base` image id), or `--rebuild` flag

`FROM sandy-base` + `npm install -g @google/gemini-cli` + synthkit. Used only when `SANDY_AGENT=gemini`.

### Phase 2 (alt): Codex CLI Image (`sandy-codex`)

**Dockerfile**: `Dockerfile.codex`
**Rebuild trigger**: Content hash changes (the same inputs as `sandy-claude-code`, with `Dockerfile.codex`, including the `sandy-base` image id), Codex CLI version update detected, or `--rebuild` flag

Contents:
- `FROM sandy-base`
- Codex CLI: `npm install -g @openai/codex` (ships a prebuilt Rust binary per platform; Node is only the install vehicle)
- Version cached at `/opt/codex/.version`
- synthkit deps (libpango/cairo/gdk-pixbuf) + synthkit itself (so `md2pdf`, `md2doc`, `md2html`, `md2email` are on PATH)
- `COPY`: entrypoint.sh, user-setup.sh, tmux.conf

Used only when `SANDY_AGENT=codex`. The update check reads the npm registry's `latest` dist-tag for `@openai/codex` (stable releases only; prereleases go to `alpha`), since npm is what the build installs from (2.8.0). On parse failure the check returns no-update (stale but working).

### Phase 2 (alt): OpenCode Image (`sandy-opencode`)

**Dockerfile**: `Dockerfile.opencode`
**Rebuild trigger**: Content hash changes (the same inputs as `sandy-claude-code`, with `Dockerfile.opencode`, including the `sandy-base` image id), OpenCode version update detected, or `--rebuild` flag

Contents:
- `FROM sandy-base`
- OpenCode: `npm install -g opencode-ai` (the `opencode-ai` package ships per-platform binaries via `optionalDependencies` plus a postinstall script that selects the right one)
- Version cached at `/opt/opencode/.version`
- synthkit deps (libpango/cairo/gdk-pixbuf) + synthkit itself (so `md2pdf`, `md2doc`, `md2html`, `md2email` are on PATH; OpenCode does not yet auto-discover skills, but synthkit is useful as a general-purpose toolkit in the session)
- `COPY`: entrypoint.sh, user-setup.sh, tmux.conf

Used only when `SANDY_AGENT=opencode`. The update check hits `https://registry.npmjs.org/opencode-ai/latest` and parses `"version":"X.Y.Z"` with the same `sed -E 's/.*"([^"]+)"$/\1/'` shape as the gemini check.

### Phase 2 (alt): Grok Image (`sandy-grok`)

**Dockerfile**: `Dockerfile.grok`
**Rebuild trigger**: Content hash changes (the same inputs as `sandy-claude-code`, with `Dockerfile.grok`, including the `sandy-base` image id), or `--rebuild` flag. There is no Grok version-update check.

`FROM sandy-base` + the Grok CLI from `curl -fsSL https://x.ai/cli/install.sh | bash`, installed to `/usr/local/bin/grok` (version cached at `/opt/grok/.version`) + synthkit deps and synthkit + `COPY` entrypoint.sh, user-setup.sh, tmux.conf. Used only when `SANDY_AGENT=grok`.

### Phase 2 (alt): Mirror Image (`sandy-mirror`)

**Dockerfile**: `Dockerfile.mirror`
**Rebuild trigger**: Content hash changes (the same inputs as `sandy-claude-code`, with `Dockerfile.mirror`, including the `sandy-base` image id), a newer `reflection-mirror` on PyPI, or `--rebuild` flag

`FROM sandy-base` + `ENV MIRROR_SKIP_UPDATE=1` + `uv tool install reflection-mirror` into `/opt/mirror` (version cached at `/opt/mirror/.version`) + synthkit deps and synthkit + `COPY` entrypoint.sh, user-setup.sh, tmux.conf. Used only when `SANDY_AGENT=mirror` (Mirror is single-agent only and is not in `sandy-full`).

### Phase 2 (alt): Antigravity Image (`sandy-antigravity`)

**Dockerfile**: `Dockerfile.antigravity`
**Rebuild trigger**: Content hash changes (the same inputs as `sandy-claude-code`, with `Dockerfile.antigravity`, including the `sandy-base` image id), a newer release in Google's manifest (§17 "Antigravity CLI Updates"), or `--rebuild` flag. The Dockerfile text names no version, so the hash does not move when Google publishes; the update check is the trigger, as for the npm agents.

`FROM sandy-base` + `ENV AGY_CLI_DISABLE_AUTO_UPDATE=true` + the agy install (below; version cached at `/opt/antigravity/.version`) + synthkit deps and synthkit + `COPY` entrypoint.sh, user-setup.sh, tmux.conf. Hash file `.build_hash_antigravity`. Added in 2.13.0 (#611); `--agent antigravity --build-only` is the only launch that uses it so far.

**The agy install follows Google's release manifest; sandy pins nothing** (operator decision 2026-12-09). Sandy holds no agy version, release URL or sha512. One `RUN` (the same text in `Dockerfile.full`, Appendix A.2c) does, in order:

1. Maps `dpkg --print-architecture` to `linux_amd64` or `linux_arm64`; any other architecture fails the build naming it.
2. Fetches `<manifest base>/<platform>.json` (`_SANDY_AGY_MANIFEST_BASE`, a constant between `# BEGIN agy release source` and `# END agy release source`, assigned unconditionally so no environment value redirects it) and reads its `version`, `url` and `sha512`. The version must be `X.Y.Z` and the sha512 128 hex digits.
3. Refuses a `url` that does not start with `https://storage.googleapis.com/antigravity-public/antigravity-cli/` (`_SANDY_AGY_DOWNLOAD_PREFIX`) and end `.tar.gz`, before fetching it. What follows the prefix must also be a plain relative path: only `A-Z a-z 0-9 . _ -` and `/` between segments, no empty, `.` or `..` segment, no leading `/`. So `%`, `?`, `#`, `\`, `@`, `:`, whitespace and `//` are refused, because curl normalises dot segments (also `%2e%2e`) before sending the request and a URL that merely starts with the prefix could otherwise reach any other bucket on `storage.googleapis.com`; the sha512 comes from the same manifest and does not help. The prefix is an allowlist: the manifest decides the bytes and their checksum, so this is the one thing sandy still fixes about where agy comes from. If Google moves the tarballs, builds fail naming the URL until a sandy release widens the prefix; an existing image keeps running (#218 Layer 2).
4. Downloads the tarball, compares `sha512sum` with the manifest's, installs its single `antigravity` member as `/usr/local/bin/agy` (0755), and fails unless `agy --version` equals the manifest's `version` (otherwise a mismatch would make the update check see a newer release at every launch and rebuild forever, the codex loop of 2.8.0).
5. A second `RUN` writes `agy --version` to `/opt/antigravity/.version` and fails the build on an empty one (§17 "Agent install verification").
6. A third `RUN` (anchor comment `# agy flags sandy relies on`, identical in `Dockerfile.full`) writes `agy --help` to a temp file and fails the build, naming each missing flag, unless the help lists every flag of `_SANDY_AGY_REQUIRED_FLAGS` (`-p --model --effort --dangerously-skip-permissions --continue`, a constant between `# BEGIN agy required flags` and `# END agy required flags`) as a whole token, or when it prints nothing. It holds no `/opt/antigravity/.version` text.

Every failure prints a `sandy: ` message and fails the build: an unreachable or malformed manifest, a URL outside the bucket, a failed download, a sha512 or version mismatch, a missing member. Google's installer script is not used (it edits shell rc files). The accepted cost of following the manifest: agy first-run screens and flags can change under sandy whenever Google ships a release, so later steps must detect an unknown screen and refuse loudly rather than assume.

### The `decide-with-me` skill layer (2.15.0, #705)

`sandy-claude-code` and `sandy-full` (so the skills and project images built FROM them) end with one extra layer, placed after `RUN chmod 0755 …` and before `WORKDIR /workspace`: sandy's own validated copy of `skills/decide-with-me/SKILL.md` from the latest release of `rappdw/thinkkit`. The source is `$SANDY_HOME/decide-with-me/<sha256>.md` (C.8a), so the build context needs nothing else. The layer writes `/usr/local/share/sandy/decide-with-me/SKILL.md`, `release` (the release tag) and `sha256` (the content hash), all `0644` in `0755` directories, and a `LABEL sandy.decide_skill=<sha256>`. `user-setup.sh` copies it into `~/.claude/skills/` at launch (A.6) and the launch registers the `AskUserQuestion` hooks only when the image carries the label (C.2). The other agents' Dockerfiles never get it. `sandy-full` carries whatever copy sandy holds, even for a combo without Claude, which installs nothing and registers nothing.

With no accepted copy the generated Dockerfile is byte-identical to one generated before 2.15.0.

### The `sitrep` skill layer (2.17.0, #746)

The same layer for thinkkit's `skills/sitrep/SKILL.md`, appended after the `decide-with-me` block and before `WORKDIR /workspace` (`_SANDY_SITREP_DF`, in `sandy-claude-code` and `sandy-full` only; both blocks are produced by the same function, `_sandy_tkskill_select NAME`). Source `$SANDY_HOME/sitrep/<sha256>.md` (C.8a), image files `/usr/local/share/sandy/sitrep/{SKILL.md,release,sha256}`, `LABEL sandy.sitrep_skill=<sha256>`. `user-setup.sh` installs it into `~/.claude/skills/sitrep` with `sandy-skill-install` (A.1, A.6), and the launch writes the standing instruction (C.2) only when the image carries the label. With no accepted `sitrep` copy the Dockerfile is as it was before 2.17.0 (with the `decide-with-me` block, if one is held). The block's text carries the content hash, so a changed file changes the Dockerfile text and therefore the build hash, and the existing gated build (`_sandy_build_allowed`, `docker build --no-cache`) runs with no new path. A new release whose file is byte-identical changes nothing and rebuilds nothing. Because agent images build with `--no-cache`, a skill change rebuilds the whole Claude image, the way a Claude Code release does, and not one layer. Also see "decide-with-me skill updates" in §17.

### Phase 2 (alt): Multi-Agent Image (`sandy-full`)

**Dockerfile**: `Dockerfile.full`
**Rebuild trigger**: Content hash changes (the same inputs as `sandy-claude-code`, with `Dockerfile.full`, including the `sandy-base` image id), a version update for any agent in the launching combo that has an update check (claude, gemini, codex, opencode, mirror, antigravity), or `--rebuild` flag

`FROM sandy-base` + Claude Code, Gemini CLI, Codex CLI, OpenCode, Grok and (2.13.0) the Antigravity CLI (each installed as in its own image, each with its `.version` file; the agy block is byte-identical to `Dockerfile.antigravity`'s and adds about 320 MB, so every combo user rebuilds `sandy-full` once) + synthkit deps and synthkit + `osv-scanner` + `COPY` entrypoint.sh, user-setup.sh, tmux.conf. Used for every multi-agent combo; hash file `.build_hash_full`.

### Phase 2.5a: Skill Pack Base Image (`sandy-skills-base-<pack>`)

**Dockerfile**: `Dockerfile.skills-base`
**Rebuild trigger**: Content hash changes, or Phase 2 image rebuilt
**Only generated when**: `SANDY_SKILL_PACKS` is set and a pack requires heavy base dependencies

Contents (for gstack):
- `FROM sandy-claude-code`
- Playwright installed via npm
- Chromium browser installed via `npx playwright install chromium`
- System deps for Chromium via `npx playwright install-deps chromium`

This image changes rarely (only when Playwright version changes) and caches the ~400MB Chromium download.

### Phase 2.5b: Skill Pack Code Image (`sandy-skills-<pack>`)

**Dockerfile**: `Dockerfile.skills`
**Rebuild trigger**: Content hash changes (new version SHA in download URL), base skills image rebuilt, or Phase 2 image rebuilt

Contents (for gstack):
- `FROM sandy-skills-base-<pack>`
- Download gstack source tarball at pinned version/SHA
- `bun install` + `bun run build`
- Make `bin/*` executable

This image rebuilds whenever a new commit is detected on the skill pack repo (fast, since Chromium is cached in the base).

### Phase 3: Per-Project Image (optional, `sandy-project-<name>-<hash>`)

**Dockerfile**: `.sandy/Dockerfile` in project directory
**Rebuild trigger**: Content hash changes, any upstream image rebuilt
**Build context**: a **staged copy** of `.sandy/` holding exactly the files the approval hashed — every regular file except the top-level `config` and `.secrets` (2.7.0, #295) and anything under `sessions/` (2.9.0, named Claude sessions, §12)

User-provided Dockerfile must declare `ARG BASE_IMAGE` and use `FROM ${BASE_IMAGE}`. Sandy invokes `docker build --build-arg BASE_IMAGE=<IMAGE_NAME> -t sandy-project-<name>-<hash> -f <stage>/Dockerfile <stage>` where `<IMAGE_NAME>` is the most-derived image from the build chain (skills image if skill packs enabled, otherwise `sandy-claude-code`) and `<stage>` is a `mktemp -d` directory under `$TMPDIR`, removed after the build.

**Build output.** The build's stdout and stderr go to `$TMPDIR/sandy-project-build.XXXXXX`, so the file holds every `RUN` step's output. When sandy's stderr is a terminal the same output is also shown as it arrives (through `tee`, with `BUILDKIT_PROGRESS=plain`, reduced by one `tr` to printable ASCII, tab and newline kept, every other byte `?`; one stage, so the progress is not block-buffered), so a long layer does not read as a hung launch; off a terminal (daemon, headless, piped) nothing is shown unless the build fails. On failure sandy prints the log's last 40 lines (through `_sandy_term_lines`: SGR colour codes dropped, then printable ASCII, tab and newline kept, an em dash as `-`, every other byte `?`; deleting only C0, as before #547, let the UTF-8 C1 controls CSI and OSC through), names the file, keeps it, and exits with docker's status; on success the file is removed. (The build used to run with `-q`, which discards `RUN` output, so a failure showed only buildkit's one-line summary — `exit code: 100` with no apt `E:` line.)

**The staged context (`_sandy_stage_project_context`, 2.7.0, #295).** `_sandy_context_hash DIR --list` is the one enumeration: the approval hashes that list and the stage copies that list, so the reviewed file set and the file set docker is sent are the same by construction. Before this, docker was handed the raw `.sandy/` dir, so `config` and `.secrets` — excluded from the hash as sandy's own settings — were still **sent**, and a `COPY .secrets` baked the workspace's credentials into an image layer; they are now never staged, so such a `COPY` fails the build. The exclusions are the **top-level** `config`/`.secrets` and everything under `.sandy/sessions/` (named Claude session files are launch configuration, so editing one neither re-prompts nor rebuilds; 2.9.0, §12), and nothing else (the old `! -name config` also skipped a nested helper of that name, which docker sent and a `RUN` could execute while edits to it never re-prompted — such a file now counts, so a workspace that has one re-prompts once). Regular files only: a symlink is neither hashed nor staged. Staging **refuses** (the launch exits 1, nothing left in `$TMPDIR`) when `.sandy/Dockerfile` is itself a symlink (its content was never part of any approval), when a file cannot be copied, or when the staged set does not hash to the value the gate judged (`_SANDY_DF_HASH`) — a context edited between the review and the build is not built.

**Per-workspace approval gate (`_sandy_project_dockerfile_approved`, HF-incident Issue 7).** Building `.sandy/Dockerfile` runs its `RUN` commands on the **host** docker daemon with **unfiltered network** (the build predates and bypasses the egress proxy) and takes all of `.sandy/` as context — so an agent that writes `$WORKSPACE/.sandy/Dockerfile` in one session would get host code-execution on the next launch. Before building, sandy gates on explicit per-workspace approval: a sha256 of the whole build context (`_sandy_context_hash`: every regular file in `.sandy/` except the top-level `config` and `.secrets` and anything under `sessions/`) is checked against `$SANDY_HOME/approvals/dockerfile-<workspace-hash>.list` (same machinery/format as the passive-privileged config gate). An unchanged, already-approved Dockerfile proceeds silently; a **new or edited** one prints the Dockerfile and a warning and prompts `y/N` on an interactive TTY. **Fail-closed when non-interactive** (`_sandy_is_headless` or no tty): sandy skips the project build entirely and runs the **base** agent image, with a pointer to approve interactively — so a committed/agent-written Dockerfile can never build unattended (in CI, `--start`, or sandy-ui). `SANDY_AUTO_APPROVE_PRIVILEGED=1` (env-only, same as the config gate) bypasses the prompt for trusted test harnesses. **Under `--start` the prompt is answered on the client's tty** by the `SANDY_APPROVE_ONLY` pre-pass (2.4.0, #296; Appendix E.1a) before the supervisor forks, so a project image can be approved in daemon mode; declining there means "use the base image", exactly as a foreground `N` does. Approval persists per workspace; any Dockerfile edit re-prompts; revoke with `rm` of the approval file. The `.sandy/` directory is additionally in the protected-dirs list (§9), so an existing one is `:ro` in-session — but only an **existing** one: the mount is existence-gated, so a session that started without `.sandy/` can create one (reported at session end as a newly-appeared protected path, and recorded so the next approval prompt says the context was created by a sandy session — see below), and the approval hash is what keeps a planted Dockerfile from building unreviewed (#295).

**Prompt provenance and reading rule (2.4.0, #295 items 4-5).** Before the listing the prompt states which case applies, from the approval file alone: absent → `PROVENANCE: NO prior approval for this workspace` (with the note that a session starting without `.sandy/` can create one); present with a different first line → `PROVENANCE: the build context CHANGED since you approved it on <date>`, the date read from the file's `# approved:` line (`an unrecorded date` when missing). It then prints one reading rule: a `RUN` line that fetches and installs from a package registry is expected; one that pipes a URL to a shell, writes outside the image, or reads from the build context is what deserves attention.

**A `.sandy/` created by a session is flagged at the next approval (2.7.0, #295 item 3).** Maintainer decision (option C): `.sandy/` stays existence-gated like every other protected directory (always-mounting it `:ro` would bring back the workspace stubs the gate removed), and a session's *creation* of it is recorded instead. `_sandy_note_session_created_sandy_dir SNAPSHOT BY` writes `$SANDY_HOME/approvals/dockerfile-<wd16>.session-created` (mode 600) when `$WORK_DIR/.sandy` is a non-empty directory and `.sandy` is absent from `SNAPSHOT` (`$SANDBOX_DIR/.protected-existed-at-launch`, §9). Format: line 1 the `_sandy_context_hash` of `.sandy/` at that moment, then `# workspace: <path>`, `# recorded: <UTC ISO-8601>`, `# by: session-end|next-launch`. The location is chosen so neither actor it describes can forge or delete it: not under the workspace (a repository or the rw workspace bind) and not under `$SANDBOX_DIR` (whose subdirectories are mounted into the container); it sits beside the approval it qualifies, keyed on the same 16-char workspace hash. Two writers:
- **`session-end`** — `cleanup()`'s session-end sweep (§9), which also runs in the daemon supervisor's own cleanup on `--stop`. The yellow "Protected paths appeared" warning is followed by a line saying the next launch that would build `.sandy/Dockerfile` will flag it, naming the record.
- **`next-launch`** — a session whose cleanup never ran (SIGKILL, a reboot under `--restart unless-stopped`, a `--stop` that found the supervisor dead) leaves its snapshot behind. The gate reads it before the launch's stale-snapshot sweep deletes it, so the creation is still recorded (the date is when it was noticed). In the `--start` pre-pass against a still-live session the same read records what that session has created so far, which is also true.

In the gate, the order is: (1) an approval matching the current hash returns `0` as before — if a record exists it is removed **with a message** (the content was reviewed; this covers a session that recreated bytes the operator had approved, and the supervisor meeting a record its own pre-pass just approved); (2) the `next-launch` read above; (3) the `SANDY_AUTO_APPROVE_PRIVILEGED` bypass, which leaves a record in place (nobody reviewed anything). The record is then the **highest-priority** provenance line: `PROVENANCE: this build context was CREATED BY A SANDY SESSION (recorded <date>)`, a direction to review it as agent-written, then either `byte-for-byte what that session left behind` (record hash = current hash) or `CHANGED since that session ended` (an edit does not make the rest of it the operator's), plus the earlier approval date if one exists for other content. It replaces the `NO prior approval` / `CHANGED since you approved it` lines. **Cleared only by**: answering `y` (the approval file gains a `# provenance: created by a sandy session (recorded <date>); approved after review` line and sandy prints that the flag is cleared), content matching an approval (case 1), or `--remove-sandbox` (which reaps it with the approval file). Declining, or an unanswerable headless prompt, keeps it. The `--start` pre-pass calls the same gate, so it prints the same line on the client tty. Not surfaced in `--print-state` (`dockerfile_approvals` globs `*.list` only). Guarded by `run-tests.sh` §182.

**The review shows the whole Dockerfile (2.7.0, #295).** It prints `.sandy/Dockerfile, all <N> lines:` and then every line, control characters stripped — never a prefix. It used to stop at line 200 with a `(truncated — review the full file)` note while the approval covered every byte, so anything below the fold (a `COPY .secrets`, a `RUN curl … | sh`) was approved unseen. Showing everything was chosen over refusing long files, which would need its own override, i.e. a second way to approve; an operator who will not read it answers N. Every other staged file is named (`+ build-context file (contents not shown): <path>`), and when the workspace has `config` or `.secrets` the prompt says they are not part of the approval and not sent to the build.

**Reachability probe scope (#295 item 6).** The project build passes through `_sandy_build_allowed` like every other build site, but that probe covers only sandy's own build hosts (`deb.debian.org`, `registry.npmjs.org`). A project layer's own download hosts are not probed — sandy cannot derive them from an arbitrary Dockerfile — so a build can fail after the gate passes. The project `docker build` is therefore run under `|| rc=$?`: on failure sandy prints the build's exit code and that scope note, then exits with the build's own status (the launch still fails, as it did under `set -e`).

### Build Hash Caching

The hash inputs are the Dockerfile text, so the `decide-with-me` copy's content hash (in its `COPY`, `RUN` and `LABEL` lines, §5 "The `decide-with-me` skill layer") moves the Claude and `sandy-full` hashes exactly when the file's content changes. The `sitrep` copy's hash does the same (2.17.0, #746).

Each phase stores its content hash in `$SANDY_HOME/`:

| File | Phase |
|---|---|
| `.base_build_hash` | Phase 1 |
| `.build_hash` | Phase 2 (claude) |
| `.build_hash_gemini` | Phase 2 (gemini) |
| `.build_hash_codex` | Phase 2 (codex) |
| `.build_hash_opencode` | Phase 2 (opencode) |
| `.build_hash_grok` | Phase 2 (grok) |
| `.build_hash_mirror` | Phase 2 (mirror) |
| `.build_hash_antigravity` | Phase 2 (antigravity, 2.13.0) |
| `.build_hash_full` | Phase 2 (any multi-agent combo, `sandy-full`) |
| `.build_hash_proxy` | Phase 1.5 (egress proxy) |
| `.skills_base_build_hash` | Phase 2.5a |
| `.skills_build_hash` | Phase 2.5b |
| `<sandbox>/.project_build_hash` | Phase 3 |

A phase rebuilds if: hash differs from stored, upstream phase was rebuilt, Docker image doesn't exist locally, or `--rebuild` flag is set.

**What the agent hash covers.** Each agent image's hash (`BUILD_HASH`, one file per image above) is the sha256 of its Dockerfile, `entrypoint.sh`, `user-setup.sh` and `tmux.conf`, followed by a line `parent:<id>`, where `<id>` is the image id of the image its Dockerfile's `FROM` names (`sandy-base` for every agent image and for `sandy-full`), read with `_sandy_parent_image_id` after Phase 1, so a base this launch rebuilt is the one hashed (2.9.0). Before, the base was covered only by `BASE_REBUILT`, which is true only in the launch that rebuilt it: a base rebuilt by a claude launch rebuilt `sandy-claude-code`, and every other agent image (and `sandy-full`) still matched its hash file and kept running on the old base. Now each of them is rebuilt by its own next launch. The id is stable while the base is, so the key does not move from one launch to the next; when docker cannot resolve the base the line reads `parent:absent`, which is stable too (it arises only when the base image is missing and its build was deferred; a launch with an unreachable daemon exits before Phase 1). **One-time effect on upgrade:** a hash file written by an earlier sandy has no `parent:` line, so every agent image (and `sandy-full`) is rebuilt once, at its first launch after the upgrade, and not again until its inputs or its base change. A rebuild the new base needs follows the usual rules: with build resources unreachable it is skipped with the `skipping the agent image rebuild` warning and no hash is written, so the next healthy launch builds it (#218); a failed one is held back by the failed-rebuild record below, whose key holds `BUILD_HASH` and so changes when the base is rebuilt again. Guarded by run-tests §243.

**What `--rebuild` does.** It deletes the build cache, `_sandy_clear_build_cache`: `.base_build_hash`, every agent's `.build_hash*`, `.build_hash_proxy`, `.skills_build_hash`, and every `.build_failed*` record (below), so a held-back agent rebuild is retried at once. Nothing else: every build already runs `--no-cache`, the version checks are skipped because a phase with no hash rebuilds anyway, and `<sandbox>/.project_build_hash` is not on the list, so `--rebuild` never forces the project image. A `--build-only` launch exits after the agent phase, so its cleared `.skills_build_hash` is acted on by the next full launch.

**`--update-sessions --rebuild` clears the cache once (B8 G5).** The orchestrator calls `_sandy_clear_build_cache` once, before step 2 (also under `--dry-run`, which still refreshes images), and runs each group's `--build-only` child **without** `--rebuild`. The first child to reach an image rebuilds it and writes its hash; a later child using the same image finds it fresh, and a child whose agent differs still rebuilds its own image, whose hash was cleared too. Before, each child cleared the hashes the previous child had just written, so N sessions rebuilt `sandy-base`, the proxy and a shared agent image N times. Guarded by run-tests §233. A child that finds an image stale takes the same single-flight lock as any launch (§5 "Single-flight builds").

**Failed optional agent rebuild backoff (B8 G7).** When an agent image rebuild fails and the existing image is kept (#218 Layer 2: the launch continues with a warning), sandy records the failure in `$SANDY_HOME/.build_failed<suffix>`, the agent's hash-file suffix (`.build_failed` for claude, `.build_failed_codex`, `.build_failed_full`, …). The file is one line, `<epoch> <docker build exit> <image> <build hash> <target>`. `<target>` lists every agent of the image with a newer release, as `<agent>@<version>` comma-joined in check order (claude, gemini, codex, opencode, mirror, antigravity; e.g. `claude@2.0.0,codex@3.0.0`), or is `-` when no check found one (the build was triggered by its inputs). So that the target is complete, the update checks no longer stop at the first agent with an update, and they also run when the build is already forced (changed inputs, a rebuilt base, `--rebuild`) as long as the image exists to probe; this adds probes only, never a build. The key therefore changes when a release appears that this launch's check **sees**. A launch that sees no release (its registry unreachable, or `SANDY_OFFLINE=1`, which runs no checks) has target `-`: after a failure its inputs triggered (target `-`), a release it cannot see leaves the key as it was and waits out the 30 minutes; after a failure a release triggered (target `<agent>@<version>`), its key differs, so it retries the build at once with what it does see, and a failure of that build starts its own 30-minute hold. A failed agent build also deletes the agent's build hash file (`$HASH_FILE`, e.g. `.build_hash`, `.build_hash_full`): the kept image no longer matches it when the trigger was not part of `BUILD_HASH` (a release; a rebuilt base is part of it through the base image id, unless docker gave the rebuilt base the same id), so without the deletion the next launch would report `Sandbox image up to date.` and never retry. With it gone, the next launch needs the build, the record holds it back for the rest of the 30 minutes, and the first launch after them rebuilds. For 30 minutes (`_SANDY_BUILD_FAIL_TTL=1800`) a launch that would attempt the **same** build (same image, build hash and target) skips it, warns `Skipping the agent image rebuild: The <image> rebuild failed N min ago (docker build exit E); it is retried in M min, or now with sandy --rebuild.`, and continues on the existing image. The failing launch itself warns `Not retrying this build for 30 minutes; sandy --rebuild retries it now.`. At session end, both the failing launch and a held-back one print `You ran on the existing image. The <image> rebuild failed …; it is retried in … min, or now with sandy --rebuild.` in place of the generic deferred notice ("rebuilds on the next launch"), which stays for a failure that could not be recorded. `--update-sessions` repeats either warning in its own output, prefixed with the session name, since a child that skipped or recorded a build succeeds and its log is otherwise not shown. The record is ignored when the image does not exist (a required build always runs, and its failure still fails the launch), when the base image was rebuilt in the same launch (`BASE_REBUILT=true`; holding the agent build back would leave the agent image on the old base, so the agent build always runs), when any of the three key fields differ (a newer release, changed inputs, another agent), when its epoch is in the future, or when it is 30 minutes old. It is also ignored with a warning, and the build retried, when it cannot be parsed: an epoch or exit status that is not plain digits, an epoch with a leading zero (shell arithmetic would read it as octal), or a missing key. The same applies when the path is a link or not a plain file. A successful build deletes it, and `--rebuild` deletes every record. An image whose agent reports no version (`_sandy_agent_version_empty`) is unusable, so that failure is never recorded and every launch retries. The epoch must be 1–12 digits and the exit status 1–3 digits, so neither can overflow a comparison. The record is written with `mktemp` + `mv` in `$SANDY_HOME`. A link at the path is removed first, never followed, so `mv` cannot drop the record into the link's target. A directory at the path is refused with a warning (`Could not record the failure: … is not a file`), and that launch keeps the generic notice. Removal (`--rebuild`, a successful build) deletes files and links only and leaves a directory matching `.build_failed*` in place with a warning, so it cannot fail the launch. The age is read from the epoch in the file, not its mtime. Guarded by run-tests §233(3) and §234.

**The two skills hashes additionally fold in their parent image id (2.1.0, #294).** "Upstream phase was rebuilt" only covers a rebuild in *this* launch; a parent rebuilt in an earlier one left the skills images stale forever, so they kept launching with a `user-setup.sh` and `entrypoint.sh` from whenever they were last built — in the field, one predating the relay supervisor entirely, which made a configured relay silently never start. `_sandy_parent_image_id` reads the `FROM` line out of the generated Dockerfile (`Dockerfile.skills` is `FROM` the base image when a pack needs one, `FROM sandy-claude-code` when none does) and returns `absent` when docker cannot resolve it — never an empty string, which would hash identically to a missing parent.

**Single-flight builds (2.16.0, #727).** Two sandy processes that find the same image stale build it once. Every shared-image build (Phase 1 `sandy-base`, Phase 1.5 `sandy-proxy`, Phase 2 the agent image, Phases 2.5a/2.5b the skill-pack images) runs under a per-image lock, `$SANDY_HOME/build-locks/.<key>.lock/` (`<key>` is the image name with every character outside `[A-Za-z0-9._-]` replaced by `_`), made with `mkdir`; `build-locks/` is created `0700` after any link or non-directory at its path is removed, and sandy never removes it. The lock is taken only when the phase is about to build: a launch whose images are current never touches it. The lock holds `owner`: line 1 the holder's pid, line 2 its start (the form of "A process is identified by its pid and its start", §9), written with noclobber. A process that finds the lock held by a live holder prints `Waiting for sandy (pid <P>) to finish building <image>...` once, a heartbeat every 60 s (`Still waiting for sandy (pid <P>) to finish building <image> (<N>s)...`), and waits, for at most 30 minutes of wall clock (`_SANDY_BUILD_LOCK_WAIT_S`, a private test variable, never a config key). Different images never wait on each other, so a codex launch and a claude launch build their agent images side by side. When the lock is free it re-reads what the holder left: the hash file, and the build record `.<key>.built` beside the lock, one line `<pid> <epoch the lock was taken> <epoch the build finished> <that pid's start>`, written (`mktemp` + `mv -f`, never through a link) after a successful build and after the hash file. It uses the image instead of building it again, and says `<Label> up to date (sandy pid <B> built it while this launch waited).` (or `... built it meanwhile).` when it never waited), only when the record differs from the one it read before checking the hash, the hash file holds this launch's hash, and the image exists. The hash file alone cannot say this, since an update-check rebuild writes the hash the file already held. After a holder's **failed** build (no record written, hash file removed, the failed-rebuild record written) the waiter takes the failed-rebuild backoff above instead of building; after a holder killed mid-build (nothing written) it builds. **`--rebuild`** accepts another process's build only when its lock was taken after this process started (both are `EPOCHSECONDS` of a sandy, so no `ps` reading is involved; an unreadable one builds): a `--rebuild` that waited on an earlier build builds the image again itself, after it and under the lock, never alongside it. A lock whose holder pid is gone, or is another process now (a different start), is taken over with a warning naming it (through `_sandy_lock_reap_stale`, whose staleness predicate is an optional second argument), and so is one with no recorded holder after 5 s. When the wait runs out, sandy exits `1` (the `.fatal` marker under `--start`), naming the holder and `rm -rf '<lock>'`, and never builds alongside it. The lock is released by an EXIT trap (bash runs it for `set -e` exits and for TERM, HUP and INT), only in the process that took it, and only while `owner` still names it; SIGKILL leaves it for the takeover. `--build-only`, `--rebuild` and the `--update-sessions` children take the same locks, so a `--start` racing a fleet update waits for the image instead of building it twice. The per-project image (Phase 3) is not locked: it is built after the workspace lock, one image per sandbox. The skills-base hash file is shared by every pack suffix while its lock is per image (unchanged).

### Unified Resource Reclaim (`sandy --gc`, #36, milestone 1.3.0)

**Provenance label.** Every `docker build` sandy runs — all six sites: base, proxy, agent (final), skills-base, skills (final), per-project — stamps `--label sandy.managed=1`. This is the scoping filter `sandy --gc`'s three image listers use so a dangling `<none>:<none>` image left by an unrelated tool's build churn is never mistaken for sandy's own. **Retroactive gap:** images built by a pre-1.3.0 sandy lack the label and are invisible to the dangling-image lister; the gap closes naturally as images get rebuilt going forward (predecessor-image GC, above, still reclaims those one-off via `_sandy_prune_old_image`). **Proxy identity labels (2.7.0, #299).** The proxy build additionally stamps `--label sandy.proxy_src=<id>` and `--label sandy.proxy_epoch=<YYYY-MM>`. Both values are set inside `generate_dockerfile_proxy()` from the very values it writes into `Dockerfile.proxy` as `# proxy-src:`/`# freshness-epoch:` comments, so a label can never disagree with the build input that produced it: `<id>` is `sha256:<content hash of proxy/>` on the local-checkout path and `git:<ref>` on the clone path. A sidecar container inherits them from the image. `--print-state` full mode reports them as `proxy_image_src`/`proxy_image_epoch` (`null` for an image built before them). **Launch-time identity check (2.7.0, #299).** When the proxy is on and this launch did not build the proxy image (up to date by hash, or its rebuild deferred by the #218 reachability gate — also where `SANDY_OFFLINE=1` lands), `_sandy_proxy_identity_check` reads both labels in one `docker image inspect -f '{{with .Config.Labels}}…{{end}}' sandy-proxy` (empty or `<no value>` = missing) and compares them with the values this launch's `generate_dockerfile_proxy()` computed, before `start_proxy_sidecar` runs the image. On any difference it prints one yellow warning naming what differs (source and/or epoch, old vs expected, or "carries no identity labels"), that the proxy is the egress policy chokepoint, and the fix (`sandy --rebuild` after reconnecting; under `SANDY_OFFLINE=1` also naming it), records it for the session-end deferred-refresh notice (#218), which repeats it on its own line, and **proceeds — it never refuses** (maintainer decision, consistent with #218/#219) and always returns 0. A match is silent. An image the same launch just built is not re-inspected (it carries these values by construction), an image docker cannot inspect is left to the build gate, and none of the introspection fast paths runs it. The runtime/digest half of #299's preflight is folded into #127/#245. The running agent container (`RUN_FLAGS`) and the proxy sidecar (`proxy_run`) also carry `--label sandy.managed=true`, and a run-time `--label sandy.role=agent` / `sandy.role=proxy` (2.13.1, #679). They are the fallbacks of the container-kind rules below, used when a rebuild has untagged the container's image.

**Container-liveness predicate.** `--gc`'s dead-owner-container lister (`_sandy_dead_owner_containers_list`) reuses the daemon-mode D6/D9 rule verbatim: *the container is truth only with a LIVE inner tmux session.* One `docker ps -a --filter 'name=^/sandy-'` enumerates every candidate; classification is a **two-pass** walk over the captured output, because a proxy sidecar's liveness is a function of its *paired agent's* liveness, which is only known once every agent has been classified. Agent-vs-proxy is decided by what the container *is* (2.13.1, #679), never by name prefix alone. The `docker ps -a --no-trunc` row carries image, `sandy.role`, `sandy.managed` and the command, and the first match wins: a proxy is image `sandy-proxy`, else `sandy.role=proxy`, else command exactly `/usr/local/bin/sandy-proxy` (every proxy since 0.14.0), and must be named `sandy-proxy-<sandbox>`; an agent is a known agent image name, else `sandy.role=agent`, else any `sandy.managed` label (proxy identity is tested first), and must be named `sandy-*`. This keeps a container recognised after a rebuild moved its image's tag and `docker ps` began printing a bare image id. A container that is neither is skipped, never reaped, and `--gc`'s plan names it on stderr (`kept <name>: not recognised as a sandy agent or egress proxy`). Both this lister and `_sandy_reap_stranded_proxies` carry the identical classification block (test §285). Image names alone were the old rule — a workspace whose sanitized basename happens to be `proxy` produces a container literally named `sandy-proxy-<hash>` running a real agent image, and a name-prefix test would misclassify it as a proxy sidecar (a real pre-release regression, fixed before 1.3.0 shipped).

**Pass 1 — every AGENT container** (any recognized sandy image other than `sandy-proxy`: `sandy-base`, `sandy-claude-code`, `sandy-gemini-cli`, `sandy-codex`, `sandy-opencode`, `sandy-grok`, `sandy-mirror`, `sandy-full`, `sandy-antigravity`, `sandy-project-*`, `sandy-skills*`; the image name is tested first so it works retroactively against containers a pre-1.3.0 sandy started; the label and command rules above cover a container whose image was untagged):

1. **`sandy.daemon=true` labeled**: not running → dead, reap. Running → probe `tmux has-session -t sandy` through `_sandy_tmux_probe 5` (bounded, see "Bounded host probes"), retried **5x with a 1s sleep** between attempts (mirroring `--start`'s own D6 idempotency retry) so a container whose supervisor hasn't created the tmux session yet isn't misread as a zombie mid-startup: success → **ALIVE, KEPT — never touch, regardless of `sandy.daemon_pid` liveness** (the D9 defense: a rebooted host can resurrect a `--restart unless-stopped` container on a dead supervisor pid while the session itself is healthy); a probe that hits its bound → **KEPT** (the server exists but does not answer; an unknown answer never reaps), with no further retries; failure (all 5 attempts) → zombie, reap. The retry is gated to the destructive reap path only (`_sandy_dead_owner_containers_list reap`) — `--print-state`'s `orphaned_containers` COUNT uses a single probe, since a momentarily-stale count is informational and a 5s stall per mid-startup container would defeat its cheap-poll budget.
2. **Not daemon-labeled** (a foreground/interactive agent container): SANDBOX_NAME is derived by stripping *only* the `sandy-` prefix (never `sandy-proxy-` — this branch only ever sees a real agent image). Not running → dead, reap. Running → check `$SANDY_HOME/sandboxes/.<name>.lock/pid`: missing/non-numeric/dead → dead-owner, reap; live pid → KEPT, skip. (Reuses the same `lock_holder_alive` liveness test `--print-state`/the #14 workspace mutex use.)

Every KEPT agent's sandbox name is recorded in a set for pass 2.

**Pass 2 — every PROXY container** (classified as a proxy above, named `sandy-proxy-<name>`): the proxy's *own* running state and lock file are **ignored** — its fate is decided purely by whether its paired agent (`sandy-<name>`) is in the pass-1 KEPT set. Paired agent KEPT → KEPT, skip. Paired agent absent, dead, or reaped → reap, unless the proxy's workspace lock has a live holder or no pid written yet: that is a launch between its proxy and its agent (#498). This is deliberate: a daemon session's proxy never carries `sandy.daemon=true`, so judging it by its own lock file (which holds the *supervisor's* pid) would misjudge it dead the moment a live session's supervisor is SIGKILL/OOM-killed — reaping the proxy would then strand a perfectly healthy agent on a routeless `--internal` sidecar (the exact failure the atomic agent+proxy teardown in `cleanup()` exists to prevent). This was also a real pre-release regression, fixed before 1.3.0 shipped.

The dedicated reaper re-invokes the lister (with `reap` mode) at call time (not a cached earlier snapshot) immediately before each destructive `docker rm -f` — its own authoritative re-probe, since the operation is destructive.

**Image listers.** `_sandy_orphaned_project_images_list` candidates come from `docker images -f label=sandy.managed=1 --format '{{.Repository}}' | grep -E '^sandy-project-'`; the in-use set is a pure filesystem walk of `$SANDY_HOME/sandboxes/*/` recomputing `sandy-project-<basename>` lowercased — the identical transform Phase 3's build path applies, so it can never drift. `_sandy_orphaned_skills_images_list` candidates match `^sandy-skills(-base)?-`; the in-use set is built from **three** sources, all recomputing the suffix via the shared `_sandy_skill_pack_suffix()` helper (also used by both build call sites in Phase 2.5a/2.5b, extracted here to prevent drift): (1) `SANDY_SKILL_PACKS` already set in the `--gc` process's own environment; (2) host `$SANDY_HOME/config` (`~/.sandy/config`), consulted directly since `SANDY_SKILL_PACKS` is passive-safe and commonly set **once, globally** rather than per-workspace — without this source, a host-global default with no per-workspace override would see an empty in-use set and reap the actively-used skills images on every `--gc` run (a real pre-release regression, fixed before 1.3.0 shipped); (3) each sandbox's `WORKSPACE.json` for a still-existing `workspace_path`, greping that workspace's own `.sandy/config` for `SANDY_SKILL_PACKS=`. Sources 1 and 2 aren't tied to any one sandbox, so they only *widen* the in-use set, never narrow it. Known imprecision: a temporarily-unmounted workspace, an edited-but-not-yet-relaunched `.sandy/config`, or a host config sandy can't read for some other reason under-detects as orphaned — a read/parse failure on any of the three sources simply contributes nothing to the in-use set rather than crashing the lister. This residual imprecision is safe because skills/project images are reproducible artifacts — a false-positive reap costs a full skills-base (Chromium/bun) rebuild on the next launch that needs it, not data loss. `_sandy_dangling_images_list` is `docker images -f dangling=true -f label=sandy.managed=1 --format '{{.ID}}'` — no PID/liveness gate needed, since a dangling image is referenced by no tag and `docker rmi` without `-f` is itself the safety net for anything still referenced by a child image.

**Reap order:** containers → networks (delegates to `_sandy_reap_orphan_networks`/`_sandy_orphan_networks_list`, unchanged — one gate shared with `--prune-orphans`) → project images → skills images → dangling images last.

**Flow:** `sandy --gc [--dry-run] [--yes]` computes all five lists up front, prints a human-readable plan, then: nothing to reclaim → exit 0 immediately; `--dry-run` → prints the plan and exits 0 before any confirm step; otherwise `--yes` skips the interactive y/N, a TTY without it is prompted, and non-TTY without it errors "pass `--yes`" and exits 1. A before/after re-count (not the attempt count) drives the final "Reclaimed: N container(s), M network(s), P project image(s), Q skills image(s), R dangling image(s)." summary, so a resource that raced back to life between the plan and the reap isn't falsely claimed. `--dry-run`/`--yes` are parsed by `--gc`'s own trailing-argument loop (distinct locals, not the unrelated `SANDY_UPDATE_DRY_RUN`/`SANDY_UPDATE_YES` `--update-sessions` uses), since the main flag-parsing loop runs after this fast-path dispatch already exits.

`--prune-orphans` remains unchanged as a documented subset of `--gc` (both share the same network lister/reaper) — no deprecation (it gained `--dry-run` in 2.12.1, #614).

---

## 6. Skill Pack System

The `decide-with-me` skill (2.15.0, #705) is not a skill pack: it is a single file sandy fetches from `rappdw/thinkkit` on the host and bakes into the Claude image (§5 "The `decide-with-me` skill layer", §17), it is installed to `~/.claude/skills/decide-with-me/` rather than linked from `/opt/skills/`, and `SANDY_SKILL_PACKS` does not name it. The `sitrep` skill (2.17.0, #746) is not a pack either: same mechanism, `~/.claude/skills/sitrep/` (§5 "The `sitrep` skill layer", §17).

### Registry

Four parallel arrays define available skill packs:

```bash
SKILL_PACK_NAMES=(gstack)
SKILL_PACK_REPOS=("https://github.com/garrytan/gstack")
SKILL_PACK_VERSIONS=("main")          # Fallback only
SKILL_PACK_TAG_PREFIXES=("")          # Empty = use commit SHA
```

### Version Resolution

On each launch, `skill_pack_resolve_versions()` runs for each enabled pack:

1. **GitHub releases API** (5-second timeout): If `tag_prefix` is set, fetch latest non-draft, non-prerelease tag matching the prefix
2. **GitHub commits API** (5-second timeout): If no releases or no prefix, fetch latest commit SHA on default branch (truncated to 12 chars)
3. **Local cache**: `~/.sandy/.skill_version_<pack>` stores last successfully resolved version
4. **Hardcoded fallback**: `SKILL_PACK_VERSIONS` array entry, used only on first run if GitHub is unreachable

The resolved version is embedded in the generated Dockerfile. A new version = different Dockerfile content = hash mismatch = rebuild triggered.

### Container Activation

At container startup, `user-setup.sh`:
0. First of all, moves every `<target>.sandy-launch.$SANDY_LAUNCH_ID` the host staged for this launch onto its target (only that id: a writer's temp or an earlier launch's leftover never matches) (`.claude.json`, `settings.json`, `statsig/`, the cmux hook, gemini `settings.json`, codex `config.toml`, antigravity `antigravity-cli/settings.json`), so that the container, never the host, replaces a path a container has used (#400, C.3)
1. Symlinks `/opt/skills/<pack>/` → `~/.claude/skills/<pack>`
2. Symlinks individual skill directories (those containing `SKILL.md`) into `~/.claude/skills/`
3. Adds `/opt/skills/<pack>/bin` to PATH
4. Sets `PLAYWRIGHT_BROWSERS_PATH=/opt/skills/gstack/.browsers`

### Workspace State (gstack)

When `gstack` is enabled, `~/.gstack/` inside the container is bind-mounted from `<workspace>/.gstack/` on the host (auto-created if missing). This makes gstack state workspace-scoped — visible alongside `.git/` and `.venv/`, persisted independently of the sandbox identity.

A one-shot migration runs on the first 0.12+ launch: if `$SANDBOX_DIR/gstack/` (the legacy location) has content but `<workspace>/.gstack/` is absent, sandy `cp -a`'s the contents to the workspace and renames the legacy dir to `gstack.migrated/` (left in place; manual cleanup after verification).

**The host never writes through a `.gstack` link (2.9.2, #545; `_sandy_gstack_prepare`).** Before the mount, what is at `<workspace>/.gstack` decides:

- **Nothing** (not even a dangling link): sandy creates it with a plain `mkdir` (never `mkdir -p`, which succeeds through a link to a directory). The migration instead copies the legacy contents into a fresh `mktemp -d <workspace>/.gstack.XXXXXX` directory (given the mode a plain `mkdir` would), checks that nothing has appeared at `.gstack`, renames the staging directory into place, and checks the result is that directory and not a link; anything else is refused and the staging directory removed. The rename uses `mv -T` (GNU) or `mv -h` (BSD) when `mv` has one (`_sandy_mv_nofollow_flag`, probed on a scratch file), so a link that appears at `.gstack` at the last moment makes the rename fail instead of moving the copy into where it points; with neither flag, a copy that went into a directory there is named in the refusal (`... the migrated copy went into <dir>/.gstack.XXXXXX`). A launch that exits between `mktemp` and the rename removes the staging directory (the interim EXIT trap, `_sandy_gstack_unstage`).
- **A real directory:** used as it is; nothing is written and no migration runs (as before).
- **A link onto a path sandy protects:** refused, with no prompt, because no approval can make it safe (`_sandy_gstack_forbidden`). That is a link whose target (`readlink -f`, through any chain, relative or absolute) is `/`, the workspace or a directory above it, or is, holds or lies under `.git`, the gitdir a `.git` file names, the directory a `commondir` file in either names (a linked worktree's main `.git`, whose `hooks/` and `config` the host's git uses), a protected path (E.10: the files, the directories, `.sandy` among them, and the `.git` files), the in-workspace `core.hooksPath` directory (mounted `:ro`, E.10; `_sandy_extra_hooks_dir`) or a copied tree (`.claude/commands` and the others). On macOS (`uname -s` = `Darwin`) the paths are compared without case, since the default APFS volume ignores it (`.gstack -> .GIT` is `.git`); elsewhere exactly. The container would get that directory read-write at `~/.gstack`, beside its read-only mounts at their workspace paths, so `.gstack -> .git` would make `.git/hooks` and `.git/config` writable (a hook the host's next git command runs). The refusal (`<workspace>/.gstack is a symlink to <target>, which is, holds or lies under <path>.`, exit 1, `.fatal` under `--start`) is made here, by the scan before the gate (so the `--start` approval pass refuses it too, on the client's terminal), and by the pre-`docker run` check for a link re-pointed after the gate (E.9).
- **Any other link that leads to a directory:** nothing is written and no migration runs. It is kept, not refused: the mount follows it, so the dangerous-symlink gate judges it, inside the workspace (`.gstack -> state/gstack`) as well as outside it, under `$HOME` or not (E.9, #544; a target in `$SANDY_HOME` is never mounted), and the launch mounts it only after the one-time approval. A link to shared gstack state (`.gstack -> ~/shared/gstack`) worked that way before, so refusing it would be a removal.
- **A dangling link, a link to a non-directory, or any other non-directory:** refused before anything is written, naming the path (`<workspace>/.gstack is a symlink that does not lead to a directory (-> <target>)` / `... exists and is not a directory`), exit 1, `.fatal` under `--start`. Before 2.9.2 this was `mkdir -p`'s raw `File exists` under `set -e`.

The legacy `$SANDBOX_DIR/gstack/` is read only when it is a real directory, not a link: an older sandy mounted it read-write into the container, so a link there would be the agent's.

A launch-time nudge prints a warning when the workspace is a git repo and `.gstack/` is not gitignored. Detection prefers `git check-ignore` (so it honors `.git/info/exclude` and parent `.gitignore`s); falls back to a literal grep of the workspace's `.gitignore` when git is unavailable. The warning is informational only — sandy launches normally either way.

### Adding New Packs

Add entries to all four arrays (`SKILL_PACK_NAMES`, `SKILL_PACK_REPOS`, `SKILL_PACK_VERSIONS`, `SKILL_PACK_TAG_PREFIXES`) and add a build recipe case in `generate_skill_pack_dockerfiles()`.

---

## 7. Container Runtime

### Docker Run Flags

```
--rm -it
--name sandy-<SANDBOX_NAME>
--cpus <SANDY_CPUS>
--memory <SANDY_MEM>
--security-opt no-new-privileges:true
--cap-drop ALL
--cap-add SETUID --cap-add SETGID --cap-add CHOWN --cap-add DAC_OVERRIDE --cap-add FOWNER
--cap-add KILL
--pids-limit <SANDY_PIDS_LIMIT>   # default 4096 (#603)
--init
--read-only
--tmpfs /tmp:exec,size=1G
--tmpfs /home/sandy:exec,size=2G,uid=1001,gid=1001
--network <NETWORK_NAME>
```

Optional: `--gpus <SANDY_GPU>` if GPU passthrough is enabled.

### Entrypoint Flow (Root Phase)

`entrypoint.sh` runs as root and performs:

1. Fix tmpfs home directory ownership to match host UID/GID
2. Seed `~/.ssh/known_hosts` from host mount
3. SSH agent relay setup (macOS: socat TCP→Unix relay; Linux: socket permissions fix)
4. Copy host SSH config from `/tmp/host-ssh` to `~/.ssh/` (dereferences symlinks, sets correct permissions)
5. Fix ownership of sandbox-backed persistent mount directories (pip, uv, npm, go, cargo). `~/.gstack/` is intentionally **not** chowned here — it's a workspace bind, so chown'ing inside the container would write through to the host workspace's ownership.
6. Symlink Claude Code binary and data dir into home
6a. Hand `~/.config` and `~/.config/gcloud` to the agent user when they exist as real directories (2.13.0, #611). Docker creates the missing parents of a bind mount target as root, so any agent mount under `~/.config` (opencode, antigravity, the gcloud ADC file, the Anthropic profile) would otherwise leave them root-owned and unwritable for tools that keep their own directory there. The chown is non-recursive (the children are bind mounts from the host sandbox), never follows a symlink, and leaves an absent directory absent. Guarded by run-tests §284.
7. Create pip/pip3 wrapper scripts (auto-add `--user` when outside virtualenvs)
8. Drop privileges: `exec gosu $RUN_UID:$RUN_GID /usr/local/bin/user-setup.sh "$@"`

### User Setup Flow (User Phase)

`user-setup.sh` runs as the `claude` user:

1. Set environment variables (HOME, CARGO_HOME, GOPATH, NPM_CONFIG_PREFIX, PYTHONUSERBASE, PATH)
2. Symlink system Rust toolchain binaries into `~/.cargo/bin`
3. Activate skill packs (symlink into `~/.claude/skills/`)
4. Create synthkit slash commands (`/md2pdf`, `/md2doc`, `/md2html`, `/md2email`)
4a. Create `/ss` screenshot skill files when `SANDY_SCREENSHOTS_PATH` is set (claude `~/.claude/commands/ss.md`, gemini `~/.gemini/commands/ss.toml`, codex `~/.codex/skills/screenshot/SKILL.md`). All call `/usr/local/bin/sandy-ss-paths` internally. Opencode has no slash-command surface in v0; the helper is on PATH for manual invocation. See Appendix E.11a for the host-side mount + env-var pipeline.
5. Remap ANSI color 4 (dark blue → bright blue) for readability
6. Ensure the Claude projects dir for the workspace exists (`settings.json` itself is seeded/merged **host-side** before `docker run` — see §4 Seeding; moved out of user-setup in 0.11.3)
7. Configure git (safe.directory, user name/email, and (2.12.0, #597) `gc.worktreePruneExpire never`: the host's linked worktrees look gone from in the container, so `git gc` there never prunes them; and `gc.reflogExpire never` and `gc.reflogExpireUnreachable never`, so `git gc` skips `reflog expire --all`, which would write the other worktrees' `logs/HEAD` in their read-only admin dirs and fail the gc. An explicit `git reflog expire --all` still fails there)
8. Environment detection (.python-version, broken .venv, foreign native modules, git-lfs). The native-module probe is `timeout 3 find node_modules -maxdepth 8 -name '*.node' -type f -print -quit` (first hit only; a timeout skips the warning). The git-lfs probe prunes `node_modules`
9. Git auth setup (token mode: URL rewriting + gh auth; agent mode: SSH config). Every `~/.gitconfig` write is synchronous and needs no network: the `insteadOf` rewrites, gh's credential helper (`gh auth setup-git --hostname github.com --force`, only when a token was forwarded), then the baseline `GIT_TOKEN` helper. The `gh auth login --with-token` per account (token on stdin) and the `gh auth switch --user "$SANDY_GH_ACTIVE"` run afterwards in one background job, against a staging copy of gh's config dir (`mktemp -d` beside it, respecting a preset `GH_CONFIG_DIR` / `XDG_CONFIG_HOME`) whose `config.yml` and `hosts.yml` are then renamed into place, so no account but the chosen one is ever active in gh's real config (each login makes its own account active), double-forked so PID 1 reaps it, with stdio on `/dev/null` and every other inherited fd closed. git works from the first second, and as the chosen account (gh's helper answers nothing until the staged config lands, and git falls through to the baseline helper, whose `GIT_TOKEN` the host set to the chosen account's token); a `gh` command in the first second or so can run before gh is logged in or switched, and a gh login, account switch or config change the agent makes in that window may be overwritten when the job's staged `config.yml`/`hosts.yml` land. A gh too old for `--force` runs the plain `gh auth setup-git` in the job after the switch and re-adds the baseline helper it removes. The "not forwarded" warning for `SANDY_GH_ACTIVE` is printed synchronously
10. Plugin marketplace refresh (daily, or forced when channels configured)
11. Channel credential seeding (Telegram, Discord: write `.env` and `access.json`)
12. Launch Claude Code via tmux (or remote-control mode)

### UID/GID Remapping

If the host UID differs from the image default (1001), sandy generates custom `passwd` and `group` files with the host UID/GID and mounts them read-only. The entrypoint then uses `gosu` with the remapped UID/GID.

### Environment Variables Passed to Container

**Secret values never ride argv.** Credential values (`ANTHROPIC_API_KEY`, `CLAUDE_CODE_OAUTH_TOKEN`, `GEMINI_API_KEY`, the four `GOOGLE_*` Vertex/Google variables, `OPENAI_API_KEY`, `XAI_API_KEY`, `REFLECTION_API_KEY`, `GIT_TOKEN`, `GH_ACCOUNTS`, `TELEGRAM_BOT_TOKEN`, `DISCORD_BOT_TOKEN`, and every value named by `SANDY_EXTRA_ENV`) are written as `NAME=VALUE` lines to a mode-600 file in a fresh mode-700 `mktemp -d` directory and passed with a single `docker run --env-file` (`_sandy_add_secret_env`, #13), never as `-e` arguments, which any local user can read from the process list. Everything else is a plain `-e`, including the deliberate empty `-e CLAUDE_CODE_OAUTH_TOKEN=`.

**Status brief** (2.17.0, #744): `SANDY_BRIEF_DIR=/opt/sandy/brief`, on every agent container: where the agent writes its `<agent>.json` brief (Appendix C.11).

**Launch handoff** (#400): `SANDY_LAUNCH_ID` — this launch's random `[A-Za-z0-9]+` id; `user-setup.sh` moves exactly the `<target>.sandy-launch.<id>` files carrying it onto their targets before anything else touches an agent home (C.3), and nothing else.

**Claude Code config**: `SANDY_WORKSPACE`, `SANDY_PROJECT_NAME`, `SANDY_SANDBOX_NAME` (the sandbox slug `<basename>-<sha8>`, 1.15.0/#303 — convenience only; the authoritative copy is `sandbox_name` in the `:ro` `/etc/sandy-session.json`), `SANDY_MODEL`, `SANDY_SKIP_PERMISSIONS`, `SANDY_NEW_SESSION`, `SANDY_REMOTE_CONTROL`, `SANDY_VERBOSE`, `SANDY_CHANNELS`, `CLAUDE_CODE_MAX_OUTPUT_TOKENS`, `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS`

**Credentials**: `CLAUDE_CODE_OAUTH_TOKEN` (explicitly emptied if not set, to prevent host env leakage) and `ANTHROPIC_API_KEY` — but **at most one Claude key reaches the container**. Claude Code's own auth precedence resolves `ANTHROPIC_API_KEY` *ahead of* `CLAUDE_CODE_OAUTH_TOKEN`, so forwarding both would silently route to per-use API billing and bypass the OAuth/subscription path. To honor sandy's documented OAuth-first preference, when an OAuth token is configured sandy **suppresses `ANTHROPIC_API_KEY`** (forwarding only the token, with a launch warning). **The same suppression applies one level down**: when the host OAuth *credentials file* is being mounted this launch, `ANTHROPIC_API_KEY` is not forwarded either — Claude Code resolves an environment key ahead of the account credentials, so forwarding both either bills per-use or, if that key has never been approved in this sandbox's `.claude.json`, parks the session on Claude Code's custom-API-key startup modal. In daemon mode that modal is silent and severe: the container is up and `tmux has-session` succeeds, so `--start` returns `0` (ready) for a session that accepts cross-session messages, queues them, and never runs them because nothing is attached to answer the dialog. Under the default `SANDY_CLAUDE_AUTH=auto` the key is therefore forwarded only when **no** Claude OAuth credential reaches the container — including `SANDY_SUSPICIOUS` disposable-key mode and its fail-closed strip path, both of which clear the credential blob deliberately. Resolved order: `CLAUDE_CODE_OAUTH_TOKEN` → host credentials file → `ANTHROPIC_API_KEY`.

**`SANDY_CLAUDE_AUTH` (1.10.0) makes the choice explicit rather than inferred.** Suppression alone left no way to say *"use the API key for this workspace"* on a host that has OAuth: the only escape was `SANDY_SUSPICIOUS=1`, which also strips the refresh token, forces connectors off and defaults egress to strict — a hardening package, not a billing switch. Claude was also the only wrapped agent with no `SANDY_<AGENT>_AUTH` knob.

**`oauth` withholds a long-lived `CLAUDE_CODE_OAUTH_TOKEN` too (2.8.0, #437).** It used to forward the token whenever one was configured, and Claude Code resolves that token ahead of the account login, so `oauth` delivered the token, not the login it names. That also left no per-workspace way to load claude.ai connectors, which Claude Code fetches only for an account login. Now, with `oauth` and a token set, the launch clears the token right after the host credential is read, when an account login exists. That login then takes the normal refresh path, and `cred_mode` records `full`. With no account login on the host it keeps the token and warns. `auto` is unchanged: the token still wins. **Connector warning:** when `SANDY_CLAUDE_CONNECTORS=1` survives to launch (`SANDY_SUSPICIOUS` forces it to `0` earlier) and `cred_mode` is anything but `full` or `access-token-only`, the launch warns, naming the credential in use and the fix. Guarded by `run-tests.sh §197`.

| value | credentials file | `CLAUDE_CODE_OAUTH_TOKEN` | `ANTHROPIC_API_KEY` |
|---|---|---|---|
| `auto` (default) | mounted when present | forwarded when set (wins) | forwarded **only** if neither OAuth form is present |
| `api_key` | **withheld** | **withheld** | forwarded — the only Claude credential in the container |
| `oauth` | mounted when present | forwarded when set | **never** forwarded |
| `profile` | **withheld** | **withheld** | **withheld** — the selected Anthropic Console profile (`ant auth login`) is copied to an ephemeral rw mount at `~/.config/anthropic` and is the only Claude credential present; `ANTHROPIC_PROFILE` (privileged) selects it, else the host `active_config`, else `default` |

`api_key` with no `ANTHROPIC_API_KEY` set warns and falls back — to the mode the privileged sources resolved when that is `oauth` or `profile` (2.9.0: a workspace `api_key` passes the ordered gate free, so its fallback must not be wider than the host's choice), otherwise to `auto` — rather than silently leaving the session with the account credential it asked not to use; an unrecognized value warns and falls back to `auto`.

**Tier: ordered (2.9.0).** From a workspace source, `api_key` is always passive-safe — it strictly *reduces* what is in the container (a revocable project key instead of the account refresh token), the same reasoning as `SANDY_SUSPICIOUS`'s disposable-key mode — and so is the value the privileged sources (env, host config) resolved, default `auto`. `api_key` only narrows while there is a key; with none it falls back to that privileged value when it is `oauth` or `profile` (see above), so the free `api_key` never ends up wider than the host's choice. Any other value, `profile` included, is **approval-gated**: it brings in an account credential the host did not choose. Before 2.9.0 only `oauth` was gated, so a workspace `auto` silently replaced a host `api_key` with the account login. The same rule covers `SANDY_GEMINI_AUTH`, `SANDY_CODEX_AUTH`, `SANDY_OPENCODE_AUTH` and `SANDY_GROK_AUTH` (see Config Tiers). Guarded by `run-tests.sh §117`, `§65` and `§240`.

**Channel credentials**: `TELEGRAM_BOT_TOKEN`, `TELEGRAM_ALLOWED_SENDERS`, `DISCORD_BOT_TOKEN`, `DISCORD_ALLOWED_SENDERS`

**Git**: `GIT_USER_NAME`, `GIT_USER_EMAIL`, `GIT_TOKEN`, `GH_ACCOUNTS`, `SANDY_SSH`, `SSH_RELAY_PORT`

**System**: `HOST_UID`, `HOST_GID`, `DISABLE_AUTOUPDATER=1`, `FORCE_AUTOUPDATE_PLUGINS=true`

### Resource Limits

- **CPU**: Auto-detected from `docker info` (number of CPUs), overridable via `SANDY_CPUS`
- **Memory**: Auto-detected as `available - 1GB` (minimum 2GB), overridable via `SANDY_MEM`
- **PIDs**: `--pids-limit`, default 4096, overridable via `SANDY_PIDS_LIMIT` (a positive integer of at most 9 digits; anything else refuses the launch). The cgroup pids controller counts **threads**, not just processes: size it for every agent session the sandbox runs, background sessions under the agent view included. The fixed 512 before #603 was reached by about six background Claude sessions plus a parallel test run, and the failed fork ended every session at once. From a workspace `.sandy/config`, a value no higher than what the environment or host config resolved (default 4096) is passive; a higher one is approval-gated.
- **Tmpfs**: `/tmp` = 1GB, `/home/sandy` = 2GB (persistent mounts bypass tmpfs)

---

## 8. Network Isolation

### Linux

Per-instance Docker bridge networks are created with names keyed on PID (`sandy_net_$$`) to avoid races between concurrent sessions.

**iptables rules** inserted into the `DOCKER-USER` chain:

| Range | Purpose |
|---|---|
| `10.0.0.0/8` | Home/office LANs, VPNs |
| `172.16.0.0/12` | Docker internals, some LANs |
| `192.168.0.0/16` | Home/office LANs |
| `169.254.0.0/16` | Link-local |
| `100.64.0.0/10` | CGNAT, Tailscale |

The container's own subnet is allowed. Additional hosts/CIDRs can be allowed via `SANDY_ALLOW_LAN_HOSTS`. A single host:port to a local LLM listening on the Docker host can be allowed via `SANDY_LOCAL_LLM_HOST` (see below).

**Rule insertion order** (rules evaluated top-to-bottom):
1. Allow container's own subnet (inserted last, evaluated first)
2. Allow `host.docker.internal:<port>` for `SANDY_LOCAL_LLM_HOST` (tcp, dst = bridge gateway, dport = configured port)
3. Allow specific LAN hosts (if `SANDY_ALLOW_LAN_HOSTS` set)
4. DROP all private ranges

**Cleanup**: Rules and network removed on exit via trap handler.

**Fail-closed**: If `iptables` is not available, sandy aborts unless `SANDY_ALLOW_NO_ISOLATION=1`. **Verified, not assumed (2.4.0, #299)**: the DROP inserts are `|| true`, and a chain that is readable can still refuse an insert (nft-backend mismatch, a sudo policy allowing `-L` but not `-I`, a malformed range), so after inserting sandy re-checks each DROP with `sudo iptables -C DOCKER-USER -i $BRIDGE -d <range> -j DROP`. The first one missing refuses the launch, naming the range (with the `.fatal` marker, so a `--start` client fails in ~1s); under `SANDY_ALLOW_NO_ISOLATION=1` it warns that isolation is **incomplete** instead. "Network isolation rules applied." is printed only when every DROP is present. The ACCEPT rules are not verified: they are holes, and a missing hole fails closed on its own.

### `SANDY_LOCAL_LLM_HOST` — local LLM passthrough

`SANDY_LOCAL_LLM_HOST=<ip>:<port>` (e.g. `127.0.0.1:11434` for Ollama) lets an in-container agent reach a local LLM server running on the Docker host without disabling sandy's broader LAN-isolation posture.

**Validation** (post-config-load, before agent resolve):
- Format: `^[^[:space:]]+:[0-9]+$` — must be `host:port`. Bare IPs are rejected.
- Host portion: `0.0.0.0`, `::`, and empty rejected (world-open).
- Port: integer in `1..65535`.

**Linux behavior**:
- `ensure_network` captures `CONTAINER_GATEWAY` (the bridge gateway IP, equivalent to `host.docker.internal`) from `docker network inspect`.
- `apply_network_isolation` inserts a single `iptables -I DOCKER-USER -i $BRIDGE -p tcp -d $CONTAINER_GATEWAY --dport $PORT -j ACCEPT` rule. The destination is the gateway IP — opencode (or the user's CLI) connects to `host.docker.internal:<port>`, which Linux Docker resolves to the gateway.
- `RUN_FLAGS` adds `--add-host=host.docker.internal:host-gateway` (Linux Docker does NOT auto-resolve this hostname; without the explicit map, the container can't reach the gateway by name).
- `cleanup_network_isolation` removes the rule on exit.

**macOS behavior**: Docker Desktop already auto-resolves `host.docker.internal`. Sandy normally nullifies the hostname (mapping to `127.0.0.1`) when `SANDY_SSH != agent`; setting `SANDY_LOCAL_LLM_HOST` suppresses that nullification. Macros LAN isolation is not active on macOS regardless (see below), so no iptables rule is added.

**Container-side**: `SANDY_LOCAL_LLM_HOST` is forwarded into the container via `-e` so the agent / user shell can introspect the configured target.

### macOS

**Network isolation is NOT active on macOS when the egress proxy is explicitly turned off (`SANDY_EGRESS=off`).** (The default is `permissive`, so this applies only when a user opts out.) Docker Desktop's VM does *not* provide LAN isolation. Containers can reach `host.docker.internal` (→ host gateway), the host's `localhost` services, and any device on the user's physical LAN (`192.168.x.x`, home router, NAS, printers, internal dashboards). Linux iptables DROP rules do not apply and cannot be applied from macOS. (Stress test April 2026 opened a live TCP connection to host SSHD and read its banner — see `ISOLATION_STRESS.md` finding F2.) **Setting `SANDY_EGRESS=permissive` (or `SANDY_EGRESS=strict`) applies real isolation on macOS** — see "Egress Proxy" below.

**Launch warning**: On non-Linux hosts with the proxy off, `apply_network_isolation` prints a warning banner informing the user that network isolation is not active and pointing at `SANDY_EGRESS=permissive|strict` (it named the deprecated `SANDY_EGRESS_PROXY=1/2` before 2.4.0). In proxy mode `apply_network_isolation` is not called (the `--internal` topology is the isolation), so no banner fires.

**Defense-in-depth (`--add-host`)**: sandy appends the following flags to `RUN_FLAGS` on macOS to nullify Docker Desktop's magic hostnames:

| Hostname | Mapped to | Condition |
|---|---|---|
| `gateway.docker.internal` | `127.0.0.1` | always |
| `metadata.google.internal` | `127.0.0.1` | always |
| `host.docker.internal` | `127.0.0.1` | only when `SANDY_SSH != agent` |

When `SANDY_SSH=agent`, `host.docker.internal` is *not* nullified because sandy's own in-container SSH agent relay (`socat … TCP:host.docker.internal:$SSH_RELAY_PORT`) depends on that hostname reaching the host. In that mode, sandy emits an extra warn line noting the exception.

This is defense-in-depth, not a fix — with the proxy off, raw-IP access (`curl http://192.168.1.1`) is unaffected. The fix is the egress proxy (`SANDY_EGRESS=permissive|strict`, below — on by default), which applies uniform isolation on both platforms.

### Egress Proxy (`SANDY_EGRESS`, M2.7; one key since 2.0.0)

`SANDY_EGRESS=off|permissive|strict` (default `permissive`) routes the agent through a `sandy-proxy` sidecar on a Docker `--internal` network unless it is `off`. Because it relies on `--internal` routing rather than iptables, it is the **only** network isolation that works on macOS, and behaves identically on both platforms. **Value-aware tiering**: from a workspace source, a *strengthening* value is passive-safe but a *weakening* value is quarantined to the per-workspace approval prompt (`_sandy_passive_value_privileged`), so a committed `.sandy/config` cannot silently disable or downgrade isolation.

| Setting | Mode (`mode` field in proxy config) | Egress policy | Workspace-config tiering |
|---|---|---|---|
| `SANDY_EGRESS=permissive` *(or unset)* | `permissive` (default) | Block private/LAN/link-local/CGNAT/`169.254.169.254` metadata, (2.18.0, #701) Azure's host endpoint `168.63.129.16` and `0.0.0.0/8`, and well-known DoH resolvers (below); allow all other internet. Resolve-then-check also defeats DNS rebinding. | **approval-gated** (downgrades a host-set strict, #371) |
| `SANDY_EGRESS=strict` | `strict` | Deny all except the built-in default allowlist + `SANDY_ALLOW_HOSTS`; fail closed. | passive-safe (strengthens) |
| `SANDY_EGRESS=off` | — (proxy off) | Linux: legacy iptables. macOS: none. | approval-gated (weakens) |

**Why `permissive` is gated (#371, 2.4.0).** A workspace source outranks the host config for the same key, so an ungated `SANDY_EGRESS=permissive` in a committed `.sandy/config` would override a host `SANDY_EGRESS=strict` with no prompt. 2.0.0–2.3.x gated only `off`, dropping the downgrade case that `SANDY_EGRESS_STRICT=0` had always gated. The gate classifies the **value**, not the delta against the privileged sources, so it also prompts where the host is already permissive (a harmless no-op prompt, the same trade `STRICT=0` makes). Non-interactive and headless launches fail closed: the key is dropped and the host posture stands. Guarded by `run-tests.sh §155` (effective posture, real loader + approval resolver) and `§139(13)`.

**DNS-over-HTTPS resolvers (#154, 2.4.0).** In permissive mode `Policy.Egress` refuses a built-in list of well-known DoH provider names (`proxy/doh.go`: `dns.google`, `dns.google.com`, `cloudflare-dns.com` and its subdomains, `one.one.one.one`, `dns.quad9.net`/`dns9`–`dns12`, `doh.opendns.com`, `dns.nextdns.io`, `doh.cleanbrowsing.org`, AdGuard, `doh.dns.sb`, `dns.mullvad.net`, Control D, `dns0.eu`, AliDNS, `doh.pub`, …). An entry matches itself and any subdomain; every entry is resolver infrastructure in its entirety, never a parent domain that also hosts ordinary sites. The check sits on the one decision point every path reaches — transparent `:443` (SNI), `:80` (Host) and CONNECT (any port, so DoT via CONNECT to a listed name on `:853` too) — and a denial is logged `sandy-proxy: deny … (known DNS-over-HTTPS resolver blocked in permissive mode …)` like any other, so it counts in the session-end egress summary. The DNS responder deliberately still answers the name: it logs nothing, so an NXDOMAIN would make the attempt vanish from `proxy.log`. **The allowlist is consulted first**, so `SANDY_ALLOW_HOSTS` (exact, wildcard or `host:port`) re-allows a listed provider; there is no separate key. **Strict mode is unchanged**: a resolver that is not allowlisted is already denied (`not in allowlist`). Why only this: on the `--internal` sidecar UDP (DoH over QUIC/HTTP-3, DoT over UDP) is dropped at L3 and an agent dialing a resolver IP directly has no route, so a *named* resolver reached through the proxy is what remained. **Limits**: the list is enumerable, not complete — an unlisted or self-hosted provider is not covered, nor is an IP-literal resolver reached through the proxy's own paths (`CONNECT 1.1.1.1:443`, where a public IP is allowed). It raises the cost of lazy DNS-policy bypass; strict mode is the real fix. Guarded by the proxy's Go tests (`doh_test.go`, run by `run-tests.sh §58`).

**Deprecated keys** (still honored, listed in README's `## Deprecated`): the 1.x booleans `SANDY_EGRESS_NO_ISOLATION=1` (= `off`) and `SANDY_EGRESS_STRICT=1|0` (= `strict`|`permissive`, mutually exclusive with `NO_ISOLATION=1` — both set is a hard error), and the older alias `SANDY_EGRESS_PROXY` (`0`→off, `1`→permissive, `2`→strict). `SANDY_EGRESS` is **translated** into the two internal booleans, so everything downstream branches on one representation; when it is set it **wins** and every deprecated value is ignored with a notice naming it (never merged). Their weakening values are gated from a workspace: `NO_ISOLATION=1`, `STRICT=0`, `PROXY=0`, and — since #371 — `PROXY=1` (a downgrade of a host-set `PROXY=2`). Pre-1.0 `SANDY_EGRESS_PROXY` was a plain passive tri-state — a committed `SANDY_EGRESS_PROXY=0` could disable isolation with no prompt (fixed in the 1.0 rc window; guarded by `run-tests.sh §65`).

The launcher normalizes the value once into `_SANDY_PROXY_ON` (bool) and `_SANDY_PROXY_MODE` (`permissive`/`strict`).

**Topology** (`ensure_proxy_networks` / `start_proxy_sidecar`):
- Two per-session networks: `sandy_sidecar_$$` (`--internal`, agent + proxy) and `sandy_egress_$$` (normal bridge, proxy only). The agent's `NETWORK_NAME` is the sidecar.
- The sidecar is created with an explicit `--subnet`/`--gateway` (first non-overlapping `/24`) so the proxy can be pinned to a fixed `--ip` (`<subnet>.2`). The candidate pool (`_sandy_proxy_subnet_candidates`) is **every `/24` in `10.200.0.0/16` and `10.201.0.0/16`** (512 subnets) plus two legacy `/24`s (`172.31.250.0/24`, `192.168.231.0/24`) — so the practical ceiling on concurrent proxy-mode sessions is in the hundreds (was a hardcoded 4-entry list capping at four). If every candidate overlaps, `ensure_proxy_networks` first calls `_sandy_reap_orphan_proxy_networks` — which removes any `sandy_sidecar_*`/`sandy_egress_*` network with **no attached container** (an orphan left by a SIGKILL'd/OOM'd/closed-terminal session that couldn't run its cleanup trap; live sessions are never touched) — then retries once. Only if that still fails is it a hard launch error.
- The proxy container is named **`sandy-proxy-${SANDBOX_NAME}`** (mirrors the agent container `sandy-${SANDBOX_NAME}`), making an orphan traceable to its workspace in `docker ps`. The workspace mutex ⇒ one session per workspace ⇒ the name is unique among live sessions; a stale same-named proxy is `docker rm -f`'d before (re)launch (same as the agent container at §E).
- **`--update-sessions` judges the sidecar too (2.7.0, #299).** Its enumeration keys on `sandy.daemon=true`, which only the agent container carries, so the sidecar used to be invisible to it: a proxy image refreshed on its own (the monthly freshness epoch, a `proxy/` source change) left every live daemon session on the old sidecar. `_sandy_update_proxy_stale` now resolves `sandy-proxy-<sandy.session>` with a typed, exact `docker inspect --type container`, accepts it only when its `.Config.Image` is `sandy-proxy` (agent-vs-proxy by image, never by name — a workspace named `proxy` has an *agent* called `sandy-proxy-<hash>`), and runs the same `_sandy_image_stale` the agent check uses. Either half stale ⇒ restart; the plan's reason is `stale` when the agent moved (the restart recreates the sidecar with it) and `proxy stale` when only the sidecar did. A session with no sidecar (egress `off`) is judged on the agent alone. The per-group `--build-only` refresh (2.16.0, #729: from a session that has a sidecar, when the group has one) runs the proxy build phase, so the sidecar is compared against a freshly built image.
- The proxy runs `--read-only --cap-drop ALL --security-opt no-new-privileges:true --pids-limit 128 --memory 256m --restart on-failure:5 --label sandy.managed=true --label sandy.role=proxy` (HF-incident Issue 2 — hardened at least as much as the agent it protects; `--user` declined because the binary binds privileged ports on a scratch image), with `/etc/sandy-proxy.json` bind-mounted read-only from `$SANDBOX_DIR/launch/<id>/sandy-proxy.json`. That file is `chmod 0644` after it is written (#461): the proxy is root with no `DAC_OVERRIDE`, so it reads a host file through the "other" bits only, and a mode left to the operator's umask (`077` → `0600`) made it die on "permission denied" before binding anything; the file holds no secrets (mode, proxy IP, allow-list). In-proxy, all accept loops share `acceptLoop` (`proxy/accept.go`), which bounds concurrent connections at `maxConns` via a semaphore acquired before `Accept`, so a connection storm is bounded by backpressure rather than by the `--memory` OOM-killer. After start, it is connected to the sidecar network with the fixed `--ip`; if that attach fails (a proxy that already exited has no network namespace, and the daemon says only "network sandbox for container … not found"), the launch reports the proxy's state and `docker logs` before exiting, since cleanup's `docker rm -f` would erase them (#461, `run-tests.sh §207`). **Restart policy:** the proxy is the agent's only route off the `--internal` sidecar, so a mid-session proxy death (crash/OOM/reap) would otherwise strand the agent (every request `FailedToOpenSocket`) until the next launch. `--restart on-failure:5` lets the daemon resurrect it on the **same fixed `--ip`**, so the agent self-heals without a session restart; bounded to 5 so a genuinely broken proxy still gives up. `cleanup()` force-removes it regardless of policy (no zombie). **Readiness gate (#37):** the proxy image bakes a Docker `HEALTHCHECK` (`--interval=1s --start-period=0s --timeout=2s --retries=3`) that re-invokes the binary as `sandy-proxy -healthcheck` — scratch has no shell, so the binary *is* the probe; it dials its own `:443`/`:80`/`:3128` TCP listeners (loopback, valid before the sidecar `--ip` attach) and issues one DNS query on `:53` (UDP has no `Accept`, so a bind is proven by a real reply — NXDOMAIN counts). The launch gate polls `.State.Health.Status` (up to ~15 s) and proceeds only on `healthy`, so it waits for the listeners to **bind**, not merely for the process to start (the pre-#37 gate polled bare `.State.Running`, which flips true before `net.Listen`, leaving a transient "connection refused" window on the agent's first request). It falls back to the legacy `.State.Running` gate when `.State.Health` is absent (`{{if .State.Health}}…{{else}}none{{end}}` — an older HEALTHCHECK-less cached image still launches), fails fast (dumping `docker logs`) if it never comes up, and a non-zero `.RestartCount` short-circuits the poll and is surfaced as a crash-loop warning (a clean proxy never exits). Regressions: `run-tests.sh §56` (legacy self-heal), `§78` (HEALTHCHECK wiring), `proxy/healthcheck_test.go` (probe logic).
- **Death diagnostics.** Two mechanisms make a proxy death root-causable. (1) **Persistent log:** after the readiness gate, sandy streams `docker logs -f "$PROXY_CONTAINER"` to `$SANDBOX_DIR/proxy.log` in the background (PID `PROXY_LOG_PID`, reaped in `cleanup()`), truncated per launch. This survives the `docker rm -f` that erases `docker logs`, so a guard() panic stack, deny lines, and restart boundaries persist; `cleanup()` appends the container's final `docker inspect` state (`exit`/`oom`/`restarts`/`status`/`finished`) so an OOM (`oom=true`, exit 137) is distinguishable from a panic (non-zero exit + stack) or an external kill. (2) **Panic recovery in the proxy binary:** an unrecovered panic in any goroutine crashes the whole Go process, and the proxy runs one goroutine per connection over untrusted wire bytes (TLS ClientHello / HTTP Host). Each per-connection handler (`transparent`, `connect`, `forward`) is wrapped in `guard()` (`proxy/guard.go`), which `recover()`s and logs the panic value + `debug.Stack()` instead of letting one malformed connection take down the agent's only egress route. Regression: `run-tests.sh §57` + `proxy/guard_test.go`.
- Config JSON: `{"mode", "proxy_ip", "allow":[…], "local_llm"?}`. `allow` = built-in defaults + validated `SANDY_ALLOW_HOSTS` (+ `host.docker.internal` when a local LLM is set) + the hosts of each selected agent (2.13.0, "Per-agent hosts").
- Agent `RUN_FLAGS`: `--network <sidecar>` + `--dns <proxy_ip>` + `-e SANDY_PROXY_IP=<ip>` + `-e SANDY_EGRESS_MODE=<off|permissive|strict>` (the resolved posture, forwarded for in-container introspection — informational only; note `SANDY_EGRESS_MODE` is forwarded in **all** modes including `off`, not just proxy mode — see E.16). The per-OS magic-hostname `--add-host` block is bypassed in proxy mode (all resolution goes through the proxy DNS). `apply_network_isolation` (iptables) is skipped.
- `cleanup()` removes the **agent container first** (`docker rm -f "$CONTAINER_NAME"`), before the session-end protected-path report (2.11.1, #584: a write the agent makes until it is gone cannot land after the report has looked, as in `--stop`'s direct teardown since #573), then removes the empty stub directories its mounts created, releases the macOS locks and the seeded `commondir` files (each only once the container is known gone, §9: on Linux, removing an empty stub a surviving container has mounted detaches that mount there), then removes the proxy container, then the egress network, then the sidecar. Removing the agent first is load-bearing in proxy mode: the agent runs `docker run --rm` in the foreground, but the container's lifetime belongs to the daemon, not the `docker run` client — so if that client is killed without the container stopping (closed terminal, killed session, dropped SSH, SIGHUP), the daemon keeps the agent running. Without the explicit agent removal, the rest of `cleanup()` would tear down the proxy and egress route, **stranding the agent** on a routeless `--internal` sidecar (every API request fails `FailedToOpenSocket` until the next launch). It also lets the sidecar `network rm` succeed instead of failing on the still-attached orphan (which would leak the subnet). Guarded with `${CONTAINER_NAME:-}` because the trap is armed before that var is assigned. Regression: `run-tests.sh §55`.
- **Stranded proxies are reaped at launch, never a launch's own (#222, #498).** Every launch runs `_sandy_reap_stranded_proxies`, which removes a `sandy-proxy-<name>` (classified by the shared container-kind rules, so a proxy whose image a rebuild untagged is reaped too, 2.13.1, #679; not by name prefix) whose paired agent container `sandy-<name>` does not exist, the case a host reboot leaves behind. It skips a proxy whose workspace lock (`$SANDY_HOME/sandboxes/.<name>.lock`) has a live holder or no pid written yet (`_sandy_sandbox_lock_held`, built on `_sandy_lock_state`): that is a session still launching, whose proxy starts several seconds before its agent's `docker run`. Before #498 a concurrent launch reaped it in that window, and the agent came up on its sidecar with no DNS or route (`EAI_AGAIN` until restarted); Docker could even give the agent the proxy's freed `.2` address.
- **The proxy must exist when the agent starts (#498).** Immediately before the agent's `docker run`, a proxy-mode launch checks `docker inspect "$PROXY_CONTAINER"`. If the proxy is gone, it exits `1` with an error naming the cause (and writes the daemon `.fatal` marker under `--start`) rather than start a session with no network.
- **`--stop` returns once the supervisor has exited (#498).** It signals the supervisor and waits, up to 15 s, until the agent container is gone **and** the supervisor process has exited, because `cleanup()` removes the proxy, networks and workspace lock after the agent. Before this, `--stop` (and `--stop-all`, which runs it per session) returned while that teardown was still running, so an immediate `--start` of the same workspace found the lock held. A supervisor still alive at the timeout, with its agent already gone, gets a warning; the exit code stays `0`.

**Non-TCP backstop (proxy is TCP-only by design).** The proxy speaks only TCP; it does not proxy UDP/QUIC/ICMP. The `--internal` network is the protocol-agnostic backstop — an L3 `FORWARD` drop with no `MASQUERADE` — so *all* non-TCP egress off the sidecar is dropped before reaching the proxy: raw UDP, QUIC/HTTP-3 over UDP/443 (which would otherwise bypass SNI inspection; it fails closed and clients fall back to TCP-through-proxy), ICMP, and IPv6 (networks are `--ipv6=false`, no v6 route). Verified on macOS Docker Desktop 2026-06-11 and guarded by `test/spike/macos-internal-network-spike.sh` (A1d) and `run-integration-tests.sh` §13b (Linux). **Invariant:** if the proxy ever becomes the *only* egress mechanism (e.g. retiring iptables), a non-TCP block must be re-added or this protection regresses.

**Default allowlist**: `api.anthropic.com`/`*.anthropic.com`, `api.openai.com`/`*.openai.com`, `*.googleapis.com`/`accounts.google.com`/`oauth2.googleapis.com`, GitHub (`github.com`, `github.com:22`, `api.github.com`, `codeload.github.com`, `*.githubusercontent.com`, `ssh.github.com:22`), npm (`registry.npmjs.org`, `*.npmjs.org`), PyPI (`pypi.org`, `files.pythonhosted.org`), crates (`crates.io`, `static.crates.io`, `index.crates.io`), Go (`proxy.golang.org`, `sum.golang.org`, `*.golang.org`), Debian (`deb.debian.org`, `security.debian.org`), (2.9.0) Reflection AI (`api.reflection.ai`, the model API only; Mirror's analytics host is deliberately absent). A selected agent may add hosts beyond this list (below, "Per-agent hosts").

**Per-agent hosts (2.13.0, #611).** `_sandy_agent_egress_hosts AGENT` prints the hosts an agent needs that the default allowlist does not already cover, in the `SANDY_ALLOW_HOSTS` grammar. After the agent list is resolved and every refusal has run (`# BEGIN agent egress hosts`), the hosts of each selected agent are appended to the effective allowlist, so they reach the proxy's `allow` array exactly when that agent is among the session's agents. They are added in every proxy mode like the defaults, and matter only under strict. Under strict, one `info` line names what was added (`Strict egress also allows, for the agents in this session: www.gstatic.com (antigravity)`) so the posture line stays honest. A workspace cannot add an agent without the ordered `SANDY_AGENT` approval, so a repository cannot use this to widen egress silently. Sessions without such an agent are unchanged.

Added only when antigravity runs: `www.gstatic.com`.

| Host | When agy contacts it | How known | Covered by |
|---|---|---|---|
| `www.gstatic.com` | its plugin marketplace, at every TUI start (denied, agy logs a warning, omits the marketplace and otherwise works) | measured on agy 1.5.27 | per-agent entry |
| `play.googleapis.com` | telemetry (`/log`), every mode, before any sign-in | measured on 1.5.27 | `*.googleapis.com` |
| `generativelanguage.googleapis.com` | API-key mode | measured on 1.5.27 | default list |
| `oauth2.googleapis.com` | ADC mode | measured on 1.5.27 | default list |
| `daily-cloudcode-pa.googleapis.com`, `jetski-webchannel.googleapis.com` | Google OAuth mode, model backend | from agy's own logs in the spike, not a proxy measurement; unconfirmed until the operator's run of `test/acceptance-antigravity.sh`, whose sign-in phase prints the hosts reached under strict egress | `*.googleapis.com` |
| `accounts.google.com` | Google OAuth sign-in | from agy's logs, unconfirmed likewise | default list |
| `cloudcode-pa`, `aiplatform`, `sts`, `iamcredentials`, `www` (all `.googleapis.com`) | named in the binary, never seen contacted | unconfirmed | `*.googleapis.com` |
| `antigravity.google` | the OAuth callback page, opened in the user's browser | not contacted by agy | not needed |
| the release manifest host, `storage.googleapis.com` | image build only | step 06 | outside the proxy |

**Antigravity telemetry.** agy sends usage telemetry to `play.googleapis.com` (`/log`, Google's Clearcut client) from its first start, before any sign-in, interactive and `-p` alike (measured, 1.5.27). It is on by default; there is no environment variable to turn it off, and `--settings` refuses `telemetryEnabled`, `telemetry`, `disableTelemetry` and `userDataCollectionForceDisabled` as unknown settings. Strict egress allows it (`*.googleapis.com`). **Sandy does not disable it** and passes no setting or variable for it (unlike Gemini CLI, whose `GEMINI_TELEMETRY_*` OpenTelemetry variables sandy pins (to empty or local defaults); sandy seeds no usage-statistics setting for either agent). It is separate from the Terms of Service data-use choice (§4).


**ssh `ProxyCommand`**: in proxy mode the entrypoint prepends `Host *\n  ProxyCommand socat - PROXY:<proxy-ip>:%h:%p,proxyport=3128` to `~/.ssh/config`, tunneling git-over-SSH through the proxy CONNECT listener. On Linux the SSH-agent socket is a direct bind mount and signing works; on macOS the agent socket relay can't cross `--internal`, so signing is unavailable under the proxy (git-over-SSH still works) — sandy warns and recommends `SANDY_SSH=token`.

**Local LLM**: `SANDY_LOCAL_LLM_HOST` is served by the proxy's forward listener (the `local_llm` config field), not an iptables hole. The proxy is given `--add-host host.docker.internal:host-gateway` on Linux.

---

## 9. Protected Files

Certain files and directories in the workspace are overlaid at container launch to prevent modification. The lists of protected paths are emitted by three helper functions defined at the top of the `sandy` script (`_sandy_protected_files`, `_sandy_protected_git_files`, `_sandy_protected_dirs`). The test harness reads the same lists via `sandy --print-protected-paths` — single source of truth.

### Read-Only Bind Mounts

**Files (existence-gated — only mounted when present on host):**

| Path | Threat mitigated |
|---|---|
| `.bashrc`, `.bash_profile`, `.zshrc`, `.zprofile`, `.profile` | Shell config injection (aliases, PATH hijacking, env poisoning) |
| `.gitconfig` | Credential helper injection, alias hijacking |
| `.ripgreprc` | Search config injection |
| `.mcp.json` | MCP server config tampering |
| `.envrc` | `direnv` auto-sourcing on `cd` |
| `.tool-versions` | asdf toolchain version hijacking |
| `.mise.toml` | mise toolchain hijacking |
| `.nvmrc`, `.node-version` | Node version manager hijacking |
| `.python-version` | pyenv / uv auto-install hijacking |
| `.ruby-version` | rbenv/chruby hijacking |
| `.npmrc`, `.yarnrc`, `.yarnrc.yml` | npm/yarn registry hijacking, auth-token exfiltration |
| `.pypirc` | Python package index auth-token exfiltration |
| `.netrc` | HTTP credential exfiltration (curl/git/wget) |
| `.pre-commit-config.yaml` | pre-commit hook injection |
| `.gemini/settings.json` | (2.9.1, #558) Gemini CLI project settings: `mcpServers` (commands a **host-side** Gemini CLI run on the same workspace starts) and other behaviour. Sandy writes no workspace `.gemini/settings.json` (its effort pin is a separate sandy-owned system settings file), so nothing has to precede this mount. In the macOS lock list. Cost to Gemini users: when the file exists at launch it is `:ro` in-session, so a Gemini CLI write to project-scope settings (e.g. `gemini mcp add` at project scope, or a `/settings` change saved to the workspace scope) fails, and no in-session edit of it persists. |
| `.gemini/.env` | (2.10.0) Gemini CLI loads every variable in it into a **host-side** Gemini CLI run started in the workspace (it is the first env file it looks for there), which can change what that run executes and where it sends credentials. In the macOS lock list. Cost: when the file exists at launch it is `:ro` in-session. A plain `.env` is not protected; it is watched instead ("`.env` files a host-side Gemini CLI loads", below). |
| `.gemini/config.json` | (2.13.0, #611) Antigravity CLI reads a repo-root `.gemini/config.json` whose `personal_customization_dir` redirects it to another in-repo folder; a **host-side** agy then runs that folder's hooks and MCP servers (measured, M8). In the macOS lock list. The folder it names is not protected (launch warning, below). |
| `.agents/hooks.json`, `.agents/mcp_config.json`, `.agents/plugins.json`, `.agent/hooks.json`, `.agent/mcp_config.json`, `.agent/plugins.json`, `_agents/hooks.json`, `_agents/mcp_config.json`, `_agents/plugins.json`, `_agent/hooks.json`, `_agent/mcp_config.json`, `_agent/plugins.json` | (2.13.0, #611) Antigravity CLI runs the commands in `hooks.json` and the MCP servers in `mcp_config.json` from these directories, in the workspace or any parent up to the repository root, when a **host-side** agy starts there; `plugins.json` names plugin folders it loads (measured, M8: headless agy does this with no trust check). Existence-gated `:ro`, hashed, and in the macOS lock list; their directory is pinned, never mounted `:ro` whole. |
| `.claude/settings.json`, `.claude/settings.local.json` | Claude Code project-settings `hooks` injection later executed by a **host-side** Claude Code run on the same workspace (trust-handoff; cf. Cursor CVE-2026-48124). `settings.local.json` is normally writable — `:ro` here means in-session edits to a pre-existing one won't persist. As of 1.10.0, when `claude` is in `SANDY_AGENT`, sandy itself **creates** `.claude/settings.local.json` before this mount (if absent) to write the `SANDY_CROSS_SESSION_INBOUND` pin (§C.2a) — the file becomes existence-gated-and-present on essentially every claude launch, so it is `:ro` in-container immediately after being written. |

**Git-tree files (existence-gated — only mounted when present on host):**

| Path | Threat mitigated |
|---|---|
| `.git/config` | Remote path manipulation, `core.fsmonitor` injection, `core.hooksPath` redirect |
| `.gitmodules` | Submodule URL hijacking |
| `.git/packed-refs` | Bulk ref spoofing / `git gc` repack |
| `.git/commondir` | (2.9.0) Names the directory git takes config, hooks, objects and refs from; read from any gitdir |
| `.git/config.worktree` | (2.9.0) Read as config when `extensions.worktreeConfig` is set |

`.git/HEAD` is intentionally left read-write as of 1.5.0 (#80) so `git switch`/`checkout`/`checkout -b` work inside the container — a symref is not a host-code-execution vector. A HEAD left on an unexpected branch at session end is surfaced by a yellow notice (detection-not-prevention, mirroring the protected-dirs hybrid).

**Directories (existence-gated — mounted read-only when present on host):**

| Path | Threat mitigated |
|---|---|
| `.git/hooks/` | Pre-commit, post-checkout, push hook injection |
| `.git/info/` | `.git/info/attributes` filter-driver injection (arbitrary-command on checkout/add) |
| `.vscode/`, `.idea/` | IDE task/launch config injection |
| `.circleci/` | CircleCI pipeline escape |
| `.devcontainer/` | Devcontainer auto-open escape |
| `.mirror/` | (2.9.0) Mirror extensions (`.mirror/extensions/`, Python that Mirror loads) and the rest of Mirror's undocumented project directory; a host-side Mirror run would otherwise execute what a session planted (decision 4 of `decisions/2026-10-20-mirror-agent.md`) |
| `.sandy/` | sandy's own control dir (`Dockerfile`, `config`, `.secrets`) — `:ro` so the agent can't modify build inputs mid-session (HF-incident Issue 7; pairs with the `.sandy/Dockerfile` build approval gate, §5 Phase 3) |
| `.agents/plugins/`, `.agent/plugins/`, `_agents/plugins/`, `_agent/plugins/` | (2.13.0, #611) Plugins a **host-side** Antigravity CLI loads (their hooks and MCP servers run, M8). Plain `:ro`, no overlay; the parent directory is pinned. |
| `.claude/hooks/` | Claude Code hook-script injection later executed by a **host-side** Claude Code run on the same workspace (trust-handoff). Distinct from the `commands/agents/plugins` overlay, which is writable-in-sandbox by design. |
| `.github/workflows/` | GitHub Actions pipeline escape on `git push`. Omitted from the list when `SANDY_ALLOW_WORKFLOW_EDIT=1`. |

**Submodule gitdirs (recursive walk):**

`_protect_submodule_gitdirs` walks `$WORK_DIR/.git/modules/` (plus, for `--separate-git-dir` / worktree-of-submodule layouts, `$GITDIR_HOST/modules/`) with `_sandy_submodule_gitdirs`: no depth limit, links never followed, one directory level per `find -maxdepth 1`. A directory there is a submodule gitdir when it has what git requires of one (`_sandy_is_gitdir`: `HEAD`, `objects/`, `refs/`); only its own `modules/` is walked further, for nested submodules. Any other directory is a component of a submodule's path and is walked; a partial gitdir (some of those, not all) is not walked through. (2.9.0. Before, it was `find -maxdepth 6 -type f -name config`, so a submodule nested more than six levels down got nothing, and a branch named `config` made `refs/heads/` a "gitdir".) For each submodule gitdir it mounts:

- `<submodule>/config` → read-only (only if present; 2.9.0)
- `<submodule>/hooks/` → read-only (only if present on host)
- `<submodule>/info/` → read-only (only if present on host)
- `<submodule>/commondir`, `<submodule>/config.worktree` → read-only (only if present; 2.9.0)
- the linked-worktree admin files below, for the submodule's own `worktrees/`

**Linked-worktree admin directories (2.9.0).** `git worktree add` keeps `<gitdir>/worktrees/<name>/` for each linked worktree; git run in that worktree reads `commondir` (where its config, hooks, objects and refs come from) and `config.worktree` from there. `_protect_worktree_admin_dirs` mounts both `:ro`, when present, for every such directory (`_sandy_worktree_admin_dirs`: a non-link directory with a `HEAD`) of the top-level `.git`, of each submodule gitdir, and of the gitdir a `.git` file names. They are hashed and, on macOS, locked like the others; the ancestor pins (E.11f) pin `.git/worktrees` and each `<name>` directory; the by-name list carries `worktrees/` and every entry in it, so a link there needs the symlink approval. Cost: at most three mounts per worktree (2.12.0: the admin dir itself, below, replaces its pin), so a repository with 70 linked worktrees adds about 210 mounts. The `gitdir` file there is left writable: it only steers `git worktree` bookkeeping. **Each admin directory itself is mounted `:ro` (2.12.0, #597)**, `-v <gitdir>/worktrees/<name>:<container gitdir>/worktrees/<name>:ro`, for the top-level `.git`, the gitdir a `.git` file names and each submodule gitdir with `worktrees/`, with the `commondir` and `config.worktree` file mounts kept inside it (they are what the content check hashes), and `worktrees/` itself left writable (it is pinned onto itself read-write), so `git worktree add` works. Why: each `<name>/gitdir` names a host path, which does not exist under the container's `$HOME` mapping, so git in the session sees every linked worktree as gone; `git worktree prune` deleted all their admin dirs, and `git gc` those idle for three months, and on the host those worktrees then failed with `fatal: not a git repository`. A read-only admin dir cannot be emptied, and as a mount point it cannot be removed or renamed. The exception is the admin dir the session's own worktree uses (`_SANDY_OWN_WT_ADMIN`, set by a linked-worktree session, 2.12.0, #582; E.8), which git writes (`HEAD`, `index`, `logs/`); its `commondir` and `config.worktree` keep their `:ro` mounts and its `gitdir` gets the container's read-only copy. One more mount per worktree, no process. The ancestor pin of `<name>` is not added (it is a mount destination already), so no destination repeats. A side effect: a git operation in the main checkout that writes another worktree's admin files (`git gc`'s reflog expiry of that worktree's `logs/`, `git worktree lock`/`move`/`remove` of it) fails in the session.

**Hex fields (exact since 2.11.0).** Every `<…, hex>` field in the records below (`#hash`, `#id`, `#gitdir`, `#gitlink`, `#envfile`, `#link`, and (2.12.0) `#gdabsent` and `#mainhead` (E.8) in `.protected-existed-at-launch`; `.uchg-locked`; `.commondir-seeded`) holds the value's bytes as lowercase hexadecimal, two digits per byte and nothing else: `_sandy_hex`, byte for byte what `od -An -v -tx1 | tr -d ' \n'` prints (GNU and BSD `od` agree). An all-ASCII value is encoded in bash with no process; anything else is passed to `od`. `_sandy_unhex` reads it back and refuses anything but hex digits. Through 2.10.1 `od` ran without `-v`, which prints a 16-byte line that repeats the line before it as `*` (and `-An` drops the count), so a value in which a 16-byte-aligned line repeats the line before it was recorded lossily. Examples: 32 identical bytes starting on a 16-byte boundary, a repeated 16-byte block, on BSD also a short last line equal to the start of the line before it, and a run of 47 or more identical bytes, which triggers at any alignment. The alignment that matters is the whole recorded value's (an `#id` value is the canonical path followed by inode numbers). For such a workspace: the session-end sweep skipped its `#hash` records (a protected-file rewrite went unreported), the macOS lock skipped the files (the lock pass decodes the record it has just written), and a seeded `commondir` was never removed. Records an earlier version wrote that hold a `*` are not recovered: they stay unreadable, and an unreadable `.uchg-locked` line is kept and named, as below. The other `od` calls (a link target in `_sandy_tree_fingerprint`, and the `/dev/urandom` fallbacks of the launch id, the `--provision` id and the session nonce) pass `-v` too.

**Created during the session (2.9.0).** A worktree admin directory or submodule gitdir that does not exist at launch gets no mount. So the launch records every one that exists (`_sandy_git_admin_dirs`: those of the top-level `.git` and of `$GITDIR_HOST`; `#gitdir<TAB><path, hex>` lines plus a `#gitdirs-recorded` marker in `.protected-existed-at-launch`), and the session-end sweep lists them again with the same walkers and prints *A git worktree or submodule gitdir was created during this session*, one path each, with advice to review its `commondir`, config and hooks before running git there. The walkers never follow a link, so a link planted in-session where git looks for one (at `worktrees/` or an entry in it, at `modules/`, or at a component of a submodule path below it, in the top-level `.git`, the gitdir a `.git` file names, and every submodule gitdir; `_sandy_git_admin_links`) would get no mount either: the launch records the links there (`#gitlink<TAB><path, hex><TAB><target, hex>`), and the same block names each one that is new or points elsewhere than at launch, with its target. Nothing is offered for removal: it may be the user's own `git worktree add` or `git submodule add`. **Removed during the session (2.12.0, #597).** The same block also checks every admin dir the launch recorded (`#gitdir` lines, builtins only): one that is no longer a directory (or is now a link) is printed under *Linked worktree admin dir removed while this session ran (in the session or on the host)* (each recorded admin dir is a mount point in the container, so in practice it fires for a removal on the host; with what to do: restore it from a backup, or move the worktree aside and add it again; on the host it fails with `fatal: not a git repository`), or, for a submodule gitdir, *Submodule git dir removed while this session ran (in the session or on the host)*. It runs wherever the whole report runs: `cleanup()`, `--stop`'s direct teardown of a supervisor-less daemon, and the re-judgement of a provisional report's kept snapshot.

Portable across macOS/BSD and GNU `find` (no `-printf`).

**Non-default git hooks (`core.hooksPath`).** `.git/hooks/` is protected, but a repo (or the user's global git config) can redirect hooks elsewhere via `core.hooksPath` (e.g. `core.hooksPath = .githooks`). `_sandy_extra_hooks_dir` resolves the effective value at launch (`git -C "$WORK_DIR" config --path --get core.hooksPath`, so git's own tilde-expansion applies) and, when it resolves to a directory **inside the workspace** that is neither the default `.git/hooks` nor the workspace root, mounts it `:ro` (existence-gated at the call site). It canonicalizes (`pwd -P`) *only* to run the containment check — a hooks dir resolving outside the workspace, or the workspace root itself, is rejected — but mounts the path git actually **consults** (the configured value for a relative hooksPath), not the resolved target. Mounting the target would `:ro` the real directory while leaving a *symlinked* hooksPath (`.githooks -> real`) writable in the rw workspace: an agent could `rm .githooks && mkdir .githooks && write a hook`, redirecting host git into a fresh unprotected dir. Locking the configured path instead makes it a `:ro` mount point the agent cannot swap. A hooksPath that resolves onto a directory already in the static protected-dirs list is skipped (a duplicate `-v` would make Docker refuse to launch). This complements the `.git/config` `:ro` mount, which blocks *injecting* a new `core.hooksPath`; this handles a *pre-existing* one (Pillar "Week of Sandbox Escapes" #4 variant). A configured hooks path that contains a newline or tab, or starts with `#`, is refused by `_sandy_configured_hooks_rel` with a warning naming it (`%q`), so it is not watched at session end: the snapshot is one path per line with `#`-typed records, and such a value could otherwise add forged lines. **Create-fresh case (now covered — sandbox-escape eval Issue F):** hooksPath set but its directory absent at launch is existence-gated to no `:ro` mount, so it is caught by **session-end detection** instead. `_sandy_configured_hooks_rel` resolves the configured hooks path *existence-independently* (unlike `_sandy_extra_hooks_dir`, which requires the dir to exist for the mount); the launch snapshot records it only if it existed, and the exit sweep flags a newly-appeared hooks dir with content. Standing rule this reinforces: never gate a trust decision on a filename/path pattern without a symlink/indirection check (also applies to a symlinked `.git` or an external `GIT_DIR`).

**Mount policy (hybrid, existence-gated symmetric model)**: both files and directories are existence-gated. If the host has the path, sandy bind-mounts it `:ro` (kernel-level write prevention, no host-side artifact because Docker is mounting over an existing target). If the host doesn't have the path, sandy adds no mount — the agent can write there during the session, and detection runs on session exit.

**Ancestor pins (2.9.0).** A mount point cannot be renamed or removed in the container (`EBUSY`), but renaming a directory *above* one carries the mount along, so an ancestor rename could move protected mounts aside. A root-level protected path is safe by construction (its only parent is the workspace root, itself a mount). For every other mount inside the workspace, sandy binds each directory strictly between the workspace root and the mount onto itself, **read-write** (`_sandy_pin_mount_ancestors`, E.11f): `.git` (for `.git/config`, `.git/hooks`, `.git/info`, `.git/packed-refs`), `.git/modules` and every directory down to each submodule gitdir, `.github` (for `.github/workflows`), `.claude` (for `.claude/settings.json`, `.claude/settings.local.json`, `.claude/hooks` and the `.claude/{commands,agents,plugins}` overlays), `.gemini` (for `.gemini/settings.json`, `.gemini/.env` and its overlays), the parents of a nested `core.hooksPath`, and the parents of a gitdir that a `.git` file names inside the workspace. The contents stay exactly as writable as before; only the directory itself becomes a mount point that cannot be moved, removed or replaced. Rules: an ancestor is pinned only when it **exists on the host as a directory** (no stub is ever created; a mount whose ancestor is absent, such as a `.gemini/commands` overlay seeded from the sandbox with no `.gemini` on the host, gets no pin); an ancestor reached through **a link at any component** (`_sandy_path_symlink_component`, walked from the workspace root) is never pinned and nor is anything below it (the link is the symlink gate's to judge, E.9, and the launch snapshot records it, below); the workspace root is never pinned; a path already mounted is not pinned again (duplicate destinations make Docker refuse); one pin per directory. A `.git` FILE (linked worktree, submodule checkout) is mounted `:ro` itself, since it names the gitdir the host's git uses (E.10). Residuals: `rm -rf` of a pinned directory still deletes its unmounted contents (the pin and the mounts inside it stay; this is the same data loss any rw workspace path allows, not a host-execution path); a rename that crosses into or out of a pinned directory from elsewhere in the workspace now fails with `EXDEV` (`mv` falls back to copy and delete; a tool that calls `rename(2)` across the boundary gets the error); and a protected path reached through an in-workspace link (`.claude -> real-claude`) is not pinned, because the link itself is an ordinary workspace entry the session can replace; such a link needs the one-time symlink approval ("Links inside the workspace", below), and the session-end identity and content checks report what changed under it.

**Protected file contents (2.9.0).** A `:ro` bind holds the *path* it is mounted at, not the file behind it. On a case-insensitive host file system (the macOS default) another spelling of a protected file's name, looked up through the read-write workspace mount (or the read-write gitdir mount, E.8), can reach the same host file. Two measures:

- *Detection, every host.* After the ancestor pins and the pre-run mount check, `_sandy_protected_hash_snapshot` records, for every `-v SRC:DST:ro` whose destination lies under the workspace or the gitdir a `.git` file names and whose source is a regular file (the protected files and git files, the `.git` file, gitdir and submodule `config`s: everything E.8 and E.10 mount `:ro` as a file), a `#hash<TAB><source path, hex><TAB><sha256>` line in `.protected-existed-at-launch`, and keeps a copy at `$SANDBOX_DIR/.protected-copies/<sha256>` (directory `0700`, files `0600`, written by `mktemp` + `mv` and verified by hash; never mounted into the container; a copy unused for 30 days is pruned at launch). At session end `cleanup()` re-hashes each and prints *Protected files CHANGED during this session*, naming every file that differs or is gone, then, for each whose path has no link at any component, `diff -u <copy> <path>` and `cp <copy> <path>` as suggestions. Sandy never restores a file itself, and a host-side edit during the session (an editor, `git config`) is reported the same way.
- *Prevention, macOS only:* the lock below.

**Antigravity pointers (2.13.0, #611).** `<dir>/plugins.json` and `.gemini/config.json` make a host-side agy load hooks, MCP servers and plugins from other folders inside the repository. Sandy keeps the files themselves read-only but does not follow them (as it does not follow a hook command `.claude/settings.json` names). When any of `.gemini/config.json`, `.agents/plugins.json`, `.agent/plugins.json`, `_agents/plugins.json` or `_agent/plugins.json` exists at launch, sandy prints one warning (`_sandy_agy_pointer_warn`, existence checks only, no JSON parsing, in every session whatever the agent) that names the files, says agy may run code from the in-repo folders they name and that sandy does not protect those folders. agy loads neither `.env` nor `.gemini/.env` (M8), so the `.env` watch below stays Gemini-only. A link at `.agents`, `.agent`, `_agents` or `_agent` is an ancestor of protected paths and so needs the one-time dangerous-symlink approval (headless and non-TTY launches fail closed; `SANDY_AUTO_APPROVE_PRIVILEGED` does not cover it); a link at `.agents/skills` is not affected.

**macOS lock (2.9.0).** On Darwin with `chflags` available (`_sandy_uchg_supported`, the single switch), the launch sets the user-immutable flag on whichever of these exist as regular files reached from their anchor through no link (`_sandy_uchg_lock`, `_sandy_uchg_targets`): under the workspace, `.claude/settings.json`, `.claude/settings.local.json`, `.gemini/settings.json`, `.gemini/.env`, (2.13.0) `.gemini/config.json` and `hooks.json`, `mcp_config.json` and `plugins.json` in each of `.agents/`, `.agent/`, `_agents/` and `_agent/`, `.mcp.json`, `.envrc`, `.pre-commit-config.yaml`, `.mise.toml`, `.gitmodules`, a `.git` file, `.git/config`, `.git/commondir` and `.git/config.worktree` (the fixed list `_sandy_uchg_files`, one path per line); `config`, `commondir` and `config.worktree` of every submodule gitdir under `.git/modules`; `commondir` and `config.worktree` of every linked-worktree admin directory of those gitdirs; and, when `.git` is a file, the same for the gitdir it names and its submodule gitdirs (anchored at that gitdir). The flag is set with `chflags -h` (never through a final link) and the inode is read again afterwards: a file swapped in between is cleared again and named, not left locked. It does so after every host-side write sandy makes into the workspace (the `settings.local.json` pin included) and before `docker run`, and prints one notice naming them (`Locked until this session ends (macOS chflags uchg): … Host-side writes to them fail until then`). A file whose flag is already set is the user's: recorded as `preset` and never cleared. A record line in the earlier workspace-relative format (`locked<TAB><path><TAB><inode>`) is read as such; a line sandy cannot read is kept and named, and the unlock reports failure, so nothing is silently left locked. The record, `$SANDBOX_DIR/.uchg-locked` (outside the workspace), holds `locked<TAB><absolute path, hex><TAB><inode><TAB><ctime>` per flag sandy set (ctime `-` until set; `preset<TAB><path, hex>` for a user's flag), and is written before the first flag is set, so a launch that dies part-way still lists everything it may have locked. Exactly those flags are cleared (`_sandy_uchg_unlock`, `chflags -h nouchg`: same inode, the path itself not a link, a workspace path reached through no link, then (2.13.1, #670) the flag still set, then the ctime recorded after locking unchanged. A flag already clear needs nothing and gets no warning, whoever cleared it: at teardown the git dir hold's release has just cleared `.git/config`, which moves its ctime, and the session's own unlock sees it clear. A flag still set whose ctime moved was changed since, by the user, so the entry is dropped with a warning that names the command to clear it (`chflags -h nouchg <path>`) and the flag left as it is. A replaced file (another inode) is named before the flag is looked at. Each of those two warnings is printed at most once per file per release, though the hold and the session both judge it) by the session's `cleanup()`; at the start of the workspace's next launch, once it holds the workspace mutex (a record found then is stale); by `--stop`'s direct teardown of a supervisor-less daemon (only when no launch holds the workspace); and by `sandy --unlock` (Maintenance Flags). Measured on macOS with OrbStack (2026-11-19): with the flag set, a write, a rename-over and an unlink through another spelling of the name from inside the container all fail, and `chflags` inside the container is denied. Docker Desktop is not yet measured; to turn the lock off, make `_sandy_uchg_supported` return 1 (unlocking an existing record still works). On Linux this path never runs.

**commondir seeding (2.9.0).** git reads `commondir` from any gitdir, and one that does not exist at launch has nothing to mount `:ro` over or lock, so on a case-insensitive host a session could create it under another spelling. So the launch creates `commondir` with the content `.` (the gitdir itself, which is what git assumes when the file is absent) in every gitdir that lacks one: the top-level `.git`, each submodule gitdir, each linked-worktree admin directory, and the gitdir a `.git` file names, with theirs (`_sandy_commondir_seed`, before any git mount; the gitdir a `.git` file names is seeded once it is known and validated). Each is written by `mktemp` in the gitdir and renamed into place with `mv -n`, after a no-link walk from its anchor (the workspace, or that gitdir), and recorded as `seeded<TAB><path, hex><TAB><inode>` in `$SANDBOX_DIR/.commondir-seeded`. It is then mounted `:ro`, hashed and, on macOS, locked like any protected git file. `cleanup()` removes each one after the agent container has been removed and the reports have run (the order is: container removed, reports, locks and seeds released; 2.11.1, #584), and only once the container is known to be gone (`_sandy_container_gone`: `docker inspect` reports `No such container` or `No such object` (podman: the same in lower case) or prints no id; any other error counts as "may still exist", including a daemon that cannot be reached, whose messages also say "no such" (`connect: no such file or directory`, `no such host`; 2.11.1, before which those counted as gone), only while it is still the file sandy wrote: the same inode, no link on the path, and content exactly `.`. One the session rewrote or replaced is kept, and the content report names a rewrite. A replacement that holds exactly `.` and was given the seed's freed inode number back (a filesystem may reuse it for the next file it creates) cannot be told from the seed and is removed. It held what git assumes for an absent file, so removing it changes nothing git reads. **The own worktree's `config.worktree` (2.12.0, #582).** A linked-worktree session's own admin dir is writable (E.8), and with `extensions.worktreeConfig` git in that worktree reads its `config.worktree` as config, so one created in the session (`core.fsmonitor`, `core.hooksPath`) would run on the host's next git there. When it is absent, the same seeding creates it **empty** (an empty config file changes nothing, and is ignored with the extension off), recorded as `seededcw<TAB><path, hex><TAB><inode>` in the same record; it is then mounted `:ro` (`_protect_worktree_admin_dirs`), hashed and locked, and released like a `commondir` seed (through the hold, below; removed only while it is the same inode, no link on the path, and empty). One the user made is never seeded over (`mv -n`) nor recorded. git's other per-worktree files there (`HEAD`, `index`, `logs/`, per-worktree refs, `info/sparse-checkout`) run nothing; hooks, `info/attributes` and `info/exclude` are the common dir's. **A git dir two sessions share (2.12.0, #596).** A superproject session and a session of one of its submodule checkouts, and (#582) a main checkout's session and its linked worktrees' sessions, seed and lock the same git dir. Before 2.12.0 the first of them to end removed the seed the other's container had mounted `:ro` (on Linux the host's `rm` of a file that is a mount point in another mount namespace detaches that mount, so the agent could then create a `commondir` of its own) and, on macOS, cleared the locks the other had recorded as `preset`. Now every git dir a session seeds or locks (each dir `_sandy_commondir_seed` and `_sandy_uchg_lock` act on: the top-level `.git`, a `.git` file's gitdir, each submodule gitdir and each linked-worktree admin dir under them) is registered before anything is seeded or locked there, in a hold registry under `$SANDY_HOME/gitdir-holds/` (Appendix A; private, never mounted, every directory created `0700` after any link or non-directory at its path is removed, so it is never written through a link): one directory per git dir, keyed by its physical path, with a `holder.<container>` entry per session (its launcher pid, that process's start, and workspace), written only under the hold's mutex (`lock`: created with noclobber, holding its pid on line 1 and that process's start on line 2). **A process is identified by its pid and its start** (`_sandy_pid_alive`, 2.12.0), never by its command line, which says nothing reliable (a link named otherwise, a copy, `bash -x -e /path/sandy`, a path with two spaces): it is alive while `kill -0` succeeds (or is refused for permission) and its start is the recorded one. The start is `p<ticks>`, `/proc/<pid>/stat` field 22 (clock ticks since boot, read with builtins after the last `)`, since the command name before it may hold spaces and parentheses), or, where there is no `/proc` (macOS), `e<epoch seconds>`: now minus `ps -o etime=` for another process (one fork, only when a lock is contended or a holder judged), and for this process the same reading of its own pid (once, on first need, then cached: `ps -o etime=` counts from the process's creation, which an `exec` in place keeps, as `sandy --login` re-execing itself or a wrapper that sets up and then execs sandy do, so the time the script started could be seconds later), with the time sandy read when it started (`_SANDY_PROC_T0`) only when ps cannot answer; compared within 3 s. A record without a start (an earlier build of 2.12.0; no release wrote one), or one whose start cannot be read, counts as alive while the pid exists: fail safe. The same holds for holder entries and for #599 claims (`<id>.judging.<pid>.<start>`). Such a lock is waited for at most 60 s (one line after about 5 s names the pid waited for; a stopped (Ctrl-Z) or hung sandy is what this bounds). One whose process is gone, or is another process with that pid, or that stays empty for 5 s, is stale and removed, serialized by a second guard, `takeover.d` (created with `mkdir`, which is atomic on APFS, ext4 and NFS alike, holding its maker's pid and start): only the guard's holder removes a lock, and only after reading it again and finding it still stale; a lock file cannot be replaced while it exists and nobody else removes a dead owner's, so between that read and the removal it is the same lock (no rename, no hard link, and two sessions that saw one stale lock cannot both end up inside). A guard is stale, and removed, when its maker is gone, when it still has no pid after about 1 s (its maker died between its `mkdir` and writing the pid), or when it is still there after about 5 s whoever holds it (a stopped maker). (The residual risk of that last rule: a maker stalled for more than 5 s exactly between reading the lock as stale and its `rm -f` of it (a Ctrl-Z, a hung file system) has its guard removed while it lives, and can then remove a newer owner's lock.) Every pass of the wait, a takeover included, counts toward the 60 s and sleeps, so a takeover that cannot succeed (a lock that cannot be removed, a guard never cleared) ends in the bound, never in a busy loop. Unlocking removes the lock only when it holds this pid. When the 60 s run out both sides fail safe: a release keeps everything (the seed, the locks, its own entry) and says so (*… (its hold is busy: <hold>/lock; if no sandy is running for it, remove that file, then sandy --unlock)*, naming `takeover.d` too when one is there); a registration refuses the launch (exit 1, the `.fatal` marker under `--start`) naming the lock file (and `takeover.d`, when there) to remove, since a session that is not a holder could have its seed and locks released under it. "If no sandy is running for it" matters: removing the lock while a stopped sandy holds it lets that sandy go on, when it resumes, without the lock it believes it holds. A session that cannot register because the hold dir keeps vanishing says so and keeps its own records for that dir, as before 2.12.0. The session lists the dirs it holds in `$SANDBOX_DIR/.gitdir-holds`. Each seed and each flag sandy sets in a held dir is also listed in the hold (`.commondir-seeded`, `.uchg-locked`, the record formats), whichever session set it, so a flag a second session found already set (recorded `preset` in its own record) is still released by whoever ends last. A line the hold has just released is seen clear by the session's own unlock (2.13.1, #670), which needs nothing for it. At every release point (`cleanup()` once the container is known gone; `--stop`'s direct teardown; a launch's release of what an earlier session of its workspace left, now only once that session's container is known gone; `--unlock`; `--reset-sandbox`), `_sandy_release_session_protections` first goes through the holds (`_sandy_hold_release`): under the hold's mutex it drops its own entry, prunes each other entry whose launcher is not alive (its pid gone, or another process with that pid: a different start) and whose container is known gone (`_sandy_container_gone`; a container Docker cannot answer for counts as there), and only when no entry is left releases what the hold lists (the unlock and unseed checks as for the session's own records) and removes the hold. Where another holder remains nothing in that dir is released, and the session says so (*Left the commondir seed and file locks of <dir> (held by <container>) to the session that still uses it.*). Then the session's own records are released, skipping a line in a dir it holds only when that dir's hold lists it (any other line it releases itself). A flag is listed in the hold before `chflags` sets it (ctime `-`, as in the session's own record), so a crash between the two strands nothing; once its ctime is known the line is replaced (one rewrite per hold, under its mutex), so the last holder's unlock compares it; a `-` line left by a crash is judged by inode and flag, as any `-` line. A last holder removes only the files it knows (its own entry, the pruned ones, `path`, `lock`; the lists empty themselves) and then `rmdir`s the hold, never `rm -rf`; an entry that appeared meanwhile (it cannot, under the mutex) keeps the hold. `--unlock` also finds holds in the registry for its workspace's git dirs (its `.git` and the gitdir a `.git` file names, or a dir below either) that no sandbox lists any more (`_sandy_hold_orphans`: a session that ended while another holder ran gave up its entry and its list; if that other holder then crashed, nothing else leads back there), prunes them and releases as a last holder. `.gitdir-holds` is never copied by `--rsync`. A crashed session's entry only keeps the protections longer: the next session to end prunes it once its container is gone. Cost: about five processes per launch for one held git dir (the physical path, the hold directory, and three removals). Guarded by §261.

When the container may still exist (a reboot or a Docker restart during teardown), the seeds and the macOS locks are both kept, and said so: a seed removed under a container Docker later restarts would come back as a directory Docker creates for the missing `-v` source, which breaks every git command there, and an unlock would reopen what the locks close. A `commondir` that is an empty directory is removed (and named) at the next launch and at `--attach` of a supervisor-less container (`_sandy_commondir_fix_dirs`). A crash leaves the file, which is harmless (it says what git already assumed); the next launch keeps such record lines, so its cleanup removes them. The visible change while a session runs is that `git rev-parse --git-common-dir` prints an absolute path instead of `.git`. Measured with git 2.47 (status, commit, worktree add/list/prune, gc, fsck, submodule update); libgit2, gitoxide and JGit are untested. The switch is `_sandy_commondir_seed_enabled` (return 1 to turn it off).

**A daemon container with no live supervisor (2.9.0).** `--restart unless-stopped` brings a daemon container back after a reboot or a Docker restart, but not its supervisor, so that session's cleanup never runs and protection that lapsed is not restored. The next `--attach` or `--start` of the workspace (`--start` when it finds the session running) detects it (`_sandy_unsupervised_daemon_protect`: the `sandy.daemon_pid` label is not a live process whose command line, by `ps -o command=`, is a `--start` for this workspace, so a pid reused after a reboot does not pass for the supervisor). It warns that the session has run without sandy's session-end checks, and on macOS possibly without its file locks, since the restart, and advises `--stop` then `--start`. On macOS it re-applies the locks: workspace files as at launch, and outside the workspace only what the launch record lists (each on its recorded inode, its ctime refreshed), never a gitdir derived again from the `.git` file, which may have been re-pointed since; and, only when no launch snapshot exists, takes the content snapshot from the container's own `:ro` bind mounts (`docker inspect`). A launch snapshot is never overwritten. `--stop`'s direct teardown of such a container warns, stops and removes the container, and only then (so nothing the container writes on its way out escapes the check) runs the session-end report against whatever snapshot exists, records it and removes the snapshot (`_sandy_unsupervised_stop_report`; skipped when `docker stop` or `docker rm -f` failed, since the container may still be writing, and the snapshot is then kept for the next `--stop`), then clears the locks and the seeded `commondir` files as before and prints the record. The whole report runs only against a snapshot the launch completed, recognised by its `#gitdirs-recorded` line (always its last): one that `--attach` or `--start` took from the container's mounts holds only `#hash` lines and says nothing about which paths existed, so against it the report is the content check alone, as before #554 (otherwise every pre-existing protected path would read as an appearance, with a removal command, and a `.sandy/` of the user's would be flagged as session-created). No config is loaded there, so the launch records an effective `SANDY_ALLOW_WORKFLOW_EDIT=1` as a `#workflow-edit-allowed` line at the top of the snapshot, and the report honours it. The gitdir a `.git` file names is not derived again, so only the top-level `.git` is walked for admin dirs and links. `sandy --restore-sessions` (2.16.0, #732) takes over every such container: it runs `sandy --restart` on it, which stops it through this same teardown and starts it again.

**Links inside the workspace (2.9.0).** A link that stays inside the workspace but sits **at or above** a path sandy protects or copies by name (`.claude -> cfg`, `.git -> vendor/repo`, `.envrc -> conf/envrc`, `.claude/commands -> ../shared`) defeats the protection: the `:ro` mount or overlay lands wherever the link resolves in the container, where no ancestor can be pinned, and the link itself is an ordinary workspace entry the session can replace. So the first link on the way to each by-name path (`_sandy_symlink_byname_rels`, which since 2.9.0 also lists the configured `core.hooksPath` directory and the `commondir`/`config.worktree` paths; `.gstack` aside) that resolves inside the workspace joins the dangerous-symlink gate (`_sandy_symlink_internal_sweep`; E.9). It is listed under *Symlinks inside the workspace at or above a path sandy protects*, with the explanation that the path cannot be protected while it sits under a link; approved once and persisted like any other entry (`<link> -> <target>`); refused on a headless or non-TTY launch; and not covered by `SANDY_AUTO_APPROVE_PRIVILEGED`. A new such link beside an existing approval list is the usual hard error, with that explanation added. Nothing is mounted for it. After approval the paths under it get no ancestor pins; the content check above still covers the files.

The earlier "always-mount with empty fixture" pattern for directories left empty stub dirs on the host workspace every session, required heroic cleanup-on-exit and pre-existing-debris preflight logic, and produced user-visible weirdness (file managers, IDE scanners, `ls`, ripgrep all saw the stubs during sessions). For files the same approach was strictly worse — 0-byte stubs broke direnv, polluted `git status`, and tripped every tool that checks for file presence. The 0.13 cleanup unifies both behaviors on the existence-gated model.

**Session-end detection (replacement defense for absent paths).** Sandy snapshots which protected dirs **and files** existed at launch into `$SANDBOX_DIR/.protected-existed-at-launch` (one path per line), plus the configured `core.hooksPath` target if it existed. On session exit, `cleanup()` walks `_sandy_protected_dirs`, `_sandy_protected_files`, and the resolved `core.hooksPath` target (`_sandy_configured_hooks_rel`) again; for each path that's now a non-empty directory (or, for files, present) but wasn't in the launch snapshot, it emits a yellow warning naming the path and showing the `rm -rf` remediation. When the newly-appeared path is `.sandy/` it also writes `$SANDY_HOME/approvals/dockerfile-<wd16>.session-created` and says the next `.sandy/Dockerfile` approval will be flagged as created by a sandy session (2.7.0, #295 item 3; §5). No automatic deletion — we don't know whether the agent's write was legitimate (the user may have asked for `.vscode/settings.json`) or a prompt injection, so we surface it and let the user decide.

**Agent-read directories (2.9.0).** The snapshot and the sweep also cover `_sandy_overlay_detect_dirs`: `.claude/commands`, `.claude/agents`, `.claude/plugins`, `.claude/skills`, `.gemini/extensions`, `.gemini/commands`, and (2.10.1) `.gemini/agents`, `.gemini/skills`, `.gemini/policies` and `.agents/skills`, and (2.13.0, #611) the other eleven of `{.agents,.agent,_agents,_agent}/{skills,agents,rules}`: Antigravity CLI on the host reads skills, subagents and rules from them; like `.agents/skills` they name no agent, are detection-only and never overlaid. Loose manifest files in those four directories (`skills.json`, `rules.json`, `agents.json`, ...) and other folders there are not reported, as loose files under `.claude/` are not. The agent CLI on the host reads these (slash commands, subagents, plugins, skills, extensions, policies), and the first six get a writable sandbox overlay only when the workspace or the sandbox already has the directory (Writable Sandbox Overlays, below), so otherwise a creation lands in the host workspace. `.claude/skills` (2.9.1, #557) gets no overlay in any session: it is always the plain rw workspace path, so in-session skill authoring keeps reaching the host, and the report is what surfaces it (`_sandy_overlay_detect_agent` names no agent for it). The same holds for the four 2.10.1 entries, which also name no agent and are never overlaid: a host-side Gemini CLI loads subagent definitions from `.gemini/agents/*.md` (one can declare stdio MCP servers, which are commands Gemini CLI runs on the host once the user acknowledges the subagent), workspace skills from `.gemini/skills` and `.agents/skills` (the latter is also read by other agent CLIs), and, if Google re-enables them, workspace policies from `.gemini/policies`. Cost: an entry with no overlay this launch (`.claude/skills`, `.gemini/agents`, `.gemini/skills`, `.gemini/policies` and the twelve `{.agents,.agent,_agents,_agent}/{skills,agents,rules}` always, `.gemini/extensions` outside a gemini session) is fingerprinted at launch and again at exit, which lists and hashes its whole tree, so the time grows with what it holds (a skill that bundles a `node_modules`, say); there is no size cap. They are detection-only: this list is separate from `_sandy_protected_dirs`, never mounted `:ro`, and not part of `--print-protected-paths` or the `--print-schema` `protected_paths` object, which list `:ro` protection. The overlay is also agent-conditional: the `.claude/*` copies are mounted only when `claude` is in `SANDY_AGENT`, the `.gemini/*` ones only when `gemini` is (`_sandy_overlay_detect_agent`). So the snapshot records an entry as existing (a plain line) only when it exists **and** its overlay is mounted this launch, and such an entry is not reported (the overlay took its writes). An entry that exists with no overlay this launch (e.g. `.claude/commands` in a codex-only session, even empty) gets a `#content<TAB><path><TAB><fingerprint>` line instead (`_sandy_tree_fingerprint`: the SHA-256 of a sorted listing of every entry's `ls -ldn` line under `LC_ALL=C` with its three date fields dropped (mode, links, owner, size, name, so a `chmod +x` counts; the date is left out because `ls` switches `HH:MM` to the year at six months, and the content hash already covers a real change), each regular file's SHA-256 via `shasum -a 256` or `sha256sum`, batched with `find -exec +`, and each link's target in hex; a CRC was forgeable by a same-length payload fixed up to the same `cksum`. It is `unhashable` when no SHA-256 tool is present, any of those `find`s or hashes fails (the tree, a subdirectory or a file cannot be read), or a name holds a newline, and an `unhashable` entry is always reported), and is reported at exit as *existed at launch with no sandbox overlay for this agent; its contents changed* when the fingerprint differs (for an entry `_sandy_overlay_detect_agent` maps to no agent, which no session overlays, *existed at launch and is not overlaid in any session; its contents changed*; 2.11.1, #585), with no removal command, since the directory is the operator's. An entry absent at launch is reported when it is non-empty at exit, whichever agent ran. The warning's explanation names both kinds of path (code that auto-executes, and files the host agent CLI reads at its next start); for the second it names in full every path sandy watches (`.mcp.json`; `.claude/settings*.json`, `.claude/commands`, `.claude/agents`, `.claude/plugins`, `.claude/skills` and `.claude/hooks` (hook scripts the host Claude Code runs); `.gemini/settings.json`, `.gemini/.env`, `.gemini/commands`, `.gemini/extensions`, `.gemini/agents`, `.gemini/skills` and `.gemini/policies`; `.gemini/config.json`; `{.agents,.agent,_agents,_agent}/{skills,agents,rules,plugins}`, and `hooks.json`, `mcp_config.json` and `plugins.json` in those four directories; `.mirror` (Python the host Mirror loads)), says the rest are kept away from the host workspace only when they exist at launch and their agent runs, and names the entries that never are (`.claude/skills`, `.gemini/agents`, `.gemini/skills`, `.gemini/policies` and the skills, agents and rules directories of the four agy directories). A test (§245(32)) requires every `_sandy_overlay_detect_dirs` entry and every agent-read `_sandy_protected_dirs` entry to appear in that text. The launch snapshot carries a `#agy-paths-recorded` line (2.13.0); the session-end report judges none of the antigravity entries added in 2.13.0 against a snapshot without it, so a session begun by an older sandy and ended by this one never reports a directory that was there all along. For a daemon session the report is also recorded ("Daemon sessions: the recorded report", below).

**`.env` files a host-side Gemini CLI loads (2.10.0).** Gemini CLI looks for an env file from its working directory upward, `<dir>/.gemini/.env` before `<dir>/.env` in each directory, takes the first one it finds, and loads it into its own environment: in a folder the user has trusted, every variable from a `.gemini/.env` and all but a few (`DEBUG`, `DEBUG_MODE`, the IDE-server command) from a `.env`; in an untrusted one only a `.env`, and only its credential and project variables; in either case only variables not already set (measured on the Gemini CLI 0.70.0 source). So such a file written during a session changes the next host-side `gemini` run started in that directory or below it. The workspace root's `.gemini/.env` is a protected file (table above). A plain `.env` is not, because applications use it and it may be the user's. Instead the launch lists every env file (`_sandy_env_files`) and records `#envfile<TAB><workspace-relative path, hex><TAB><state>` for each, then `#envfiles-recorded`, in `.protected-existed-at-launch`, just before `#gitdirs-recorded`; the state is `sha256:<hex>` for a regular file and `link:<target, hex>` for a link (never followed). **Scope**: entries named `.env` (matched in any case, for case-insensitive file systems) that are a regular file, a link, a FIFO (reported as one: a host `gemini` run blocks reading it; sandy never opens it) or a directory (reported: Gemini stops its search there), and links named `.gemini` (which can lead to a `.env` the scan does not enter), in the workspace root and up to `_SANDY_ENV_SCAN_DEPTH` (4) directory levels below it, plus `.gemini/.env` in each of those directories (a `.gemini` directory up to 4 levels down); the root's own `.gemini/.env` is left to the protected-file checks. `find` never follows a link to a directory and does not enter directories named `.git`, `node_modules`, `.venv`, `venv`, `vendor`, `__pycache__`, `.tox`, `.mypy_cache`, `.pytest_cache`, `.cache` or `target` (`_sandy_env_scan_skip_dirs`: dependency, cache and build trees, where nobody starts `gemini`). At session end `_sandy_env_file_report` (called by `_sandy_session_end_protected_report`, so a daemon session's report is recorded too) lists the env files again and prints *.env files CREATED or CHANGED during this session*, one `<ws>/<path> (created|changed)` line each (`; a symbolic link -> <target>` for a link), with why (a host-side Gemini CLI run there loads it), the depth and the skip list. A removed file is not reported, and no removal is offered: the file may be the user's. Nothing runs unless the snapshot has `#envfiles-recorded`, so a snapshot that `--attach`/`--start` took from a daemon's mounts reports nothing here. A directory within the depth that the scan can enter but not list (searchable, not readable, e.g. mode `111`) is named in a separate block, *N directories could not be scanned for .env files* (the first 10), because a host `gemini` run can still open a `.env` in it by name. `find` itself prints only the directories some read bit is missing from (`! -perm -400 -o ! -perm -040 -o ! -perm -004`, octal, which GNU and BSD `find` both take), so the shell tests only those, never every directory. A directory named `.env` that holds `pyvenv.cfg` is a Python virtualenv (`python -m venv .env`): it is neither entered nor reported, since Gemini loads nothing from it (it only stops the search there). The launch scan and the session-end scan each say how long they took when that exceeds 5 s (the session can make the second slow by creating many directories within the depth). **Detection only**: nothing is mounted, removed or restored, and a file deeper than the scan, inside a skipped directory, or reached through a linked directory other than a `.gemini` link is not seen. Cost: one `find` bounded by the depth, plus a hash per env file, at launch and again at exit; measured at about 30 ms each on Linux for a fixture of 5,600 files (2,600 scanned, 3,000 under a skipped `node_modules`).

**Daemon sessions: the recorded report (#554).** The whole session-end sweep (appeared, changed and REPLACED paths, a session-created `.sandy/`, the content check, `.env` files, git admin dirs and links) is one function, `_sandy_session_end_protected_report` (sandbox dir, workspace), which prints on stderr and removes the snapshot; `cleanup()` and `--stop`'s direct teardown both call it through `_sandy_session_end_report`, and both call it only after the agent container has been removed (`cleanup()` since 2.11.1, #584). When `cleanup()` cannot confirm the container is gone, the report still runs, but is **provisional**: it says so (*The container <name> may still exist, so this session-end report is provisional: writes it makes from here are not in it.*, then what to do: for a `--start` session `sandy --stop --workspace <ws>` (or the next launch); for a terminal session, whose container `--stop` does not find (it has no `sandy.daemon` label), `docker rm -f <container>`, then the next launch), and the locks, seeds and stub directories are kept. The launch snapshot is kept for a later judgement (`_sandy_provisional_keep`): moved to `$SANDBOX_DIR/.protected-provisional/<launch id>.snap` (directory `0700`; never in any container), beside `<launch id>.info` (`container`, `daemon`, `gitdir` (the gitdir a `.git` file named, hex) and `ended` lines, tab-separated). The pair is tied by its name, so no other snapshot (one a killed session left at the live name, say) is ever judged in its place, and a later provisional session adds its own pair. Each pair is judged, oldest first, once its container is known gone (`_sandy_provisional_rejudge`), where it lies (2.12.0, #599): claimed by renaming `<id>.snap` to `<id>.judging.<pid>` in the same directory (one rename wins, so a `--stop` and a launch never judge a pair twice; a claim whose pid is gone or now runs another program (`_sandy_pid_is_sandy`), a judge that died mid-judgement, is renamed back to `<id>.snap` at the next judgement and judged then), passed to the report functions as the snapshot to read (`_sandy_session_end_report`'s fifth argument), and removed from there; never moved to the live name `.protected-existed-at-launch`, which a launch running beside `--stop` (it takes no workspace lock) sweeps and writes. `--stop`'s own report of a daemon's live snapshot likewise claims it by renaming it to a name of its own before judging it, and leaves it alone while a live launch holds the workspace lock (it is that launch's), saying so (*A launch of this workspace is running (pid <pid>): its session-end report covers the workspace; this one is not made.*). The pairs are judged by the next launch, right after it force-removes the container of that name (so a `--start` supervisor judges it too), and by `--stop`'s direct teardown of a supervisor-less daemon. The judgement is the whole session-end report against that session's own snapshot (the content check alone for a snapshot without `#gitdirs-recorded`), with that session's gitdir (so admin dirs created in a `.git` file's gitdir are walked) and its `#workflow-edit-allowed`; it is **recorded** like a daemon session's report (block header *An earlier session, <UTC> (judged again once its container was gone: its own report was provisional)*), so `--start`, `--attach`, `--stop` and a terminal launch show it until `sandy --ack-report`; a launch also prints it, between *==== An EARLIER session's end report (it was provisional: …) ====* and *==== End of the earlier session's report … ====*, so it is not read as this launch's. A pair whose container is still not known gone stays, and the launch says so in one line (*An earlier session-end report of this workspace is still provisional …; it is judged once the container is gone: <what to do>.*). `--reset-sandbox` destroys the directory with the rest and says so in its plan (*Drops a pending session-end judgement …*). Guarded by §258. A terminal session (any `cleanup()` without `SANDY_DAEMON_SUPERVISOR=1`) only prints it, as before, and records nothing. The daemon supervisor's `cleanup()` captures it into a temp file in the sandbox, prints it to its log as before, and appends it to `$SANDBOX_DIR/.session-end-report`; `--stop`'s direct teardown only records it (`--stop` prints the record at its end; see "A daemon container with no live supervisor" for which report it runs). The record is plain text: ANSI colour sequences and control bytes other than tab and newline removed, each session's block headed `[sandy] ==== Daemon session ended <UTC, %Y-%m-%dT%H:%M:%SZ> (<reported by its supervisor's cleanup | torn down by --stop; its supervisor was gone>) ====`. It is written to a fresh `mktemp` file beside it (umask 077, so `0600`) and renamed over the old one; the old content is carried over only when it is a regular file, so a link at that path is replaced, never written through. The sandbox dir is outside the workspace and no container mounts it. When the record cannot be written the report is printed instead, with a warning. `_sandy_session_report_show` prints a non-empty regular record on stderr, introduced by *A daemon session of <ws> ended with a protected-path report that has not been acknowledged* and followed by the `sandy --ack-report --workspace <ws>` command; it is called by `--start` (when the session is already running, and otherwise before it forks the supervisor, after any reap of a dead session), `--attach` (first, before tmux takes the screen), `--stop` (at its end in every outcome) and a launch whose stderr is a terminal (not the supervisor, not the `--start` approval pass). It repeats until `sandy --ack-report` removes the record. The record is not part of `--print-state`.

**Links in a reported path (2.9.0).** Every content test above follows links, and so would a printed `rm -rf X/`: a session that planted `.claude/commands -> ../..` used to be told `rm -rf .claude/commands/`, which empties the workspace's parent. For every reported entry (protected dirs and files, the `core.hooksPath` target, and the agent-read directories) the sweep walks the path from the workspace root (`_sandy_path_symlink_component`). When a component is a link it prints `<ws>/<link> -> <target>` (target `%q`-quoted) once per link and remediates with `(cd <ws> && rm <link>)`, which removes the link only; `rm -rf` is printed only for link-free paths. The launch snapshot also records `#link<TAB><component><TAB><target in hex>` for each link already on the way to a watched path at launch (the dangerous-symlink gate judged any that leave the workspace); an entry reached through such a link, still pointing where it did, is reported as *through <link> -> <target>, a link that existed at launch* with no removal command. One retargeted during the session is shown with its new target, annotated *a link that existed at launch, RETARGETED during this session: review it*, and gets no removal command: it was the user's link. Reported paths and targets are printed `%q`-quoted.

**Same object, not just same name (2.9.0).** An entry recorded as existing at launch is skipped at exit only while it is still the object the launch saw. The snapshot records `#id<TAB><path><TAB><hex>` for every watched path that exists (protected dirs and files, the `core.hooksPath` target, the agent-read directories). The identity (`_sandy_path_identity`) is the canonical path the entry resolves to (`pwd -P`) plus the inode (`ls -diL`) of each directory *above* it inside the workspace. That is what a session can change about an existing entry: re-point a link on the way (`.claude -> vendor`, whose `vendor/commands` was overlaid, now `.claude -> other`), or rename a parent aside and recreate it (`mv .claude .claude-x`, which would carry any overlay or `:ro` mount below it away; since the ancestor pins above, a container cannot do that to an existing, link-free parent, and this check remains as defence in depth and for the linked case). The entry's own inode is deliberately excluded: an existing entry is itself a `:ro` or overlay mount point the container cannot move or replace, and a root-level one has the workspace root as its only parent, so a change of its own inode comes from the host (an editor, `mise use` or Claude Code saving atomically by renaming a temp file over it, or a git checkout) and is never reported. `_sandy_replaced_since_launch` compares the identity at exit; a mismatch, or a missing `#id` record (a broken snapshot fails toward a report), puts the entry in a separate block, *Protected paths REPLACED during this session (they existed at launch)*, one line per entry naming either the link on the way and its new target or *a different object now sits at this path*, followed by advice to review it and any renamed-aside sibling. No removal command is offered for a replaced entry: it was the user's before the session. `.sandy/`'s session-created record (§5) still keys on the plain existed line only.

This is *detection*, not *prevention*. The threat window is "between session end and the user's next operation that auto-executes those paths" (`git pull` for hooks, `git push` for CI workflows, opening the project in VS Code/JetBrains for IDE configs). The trade-off is conscious: prevention required the workspace pollution that drove the redesign. For the realistic threat model (agent occasionally wrong via injection or skill bug; user attentive enough to read launch/exit messages), detection is sufficient.

**Permission-mode drift notice (#151).** The same detection-not-prevention shape applies to `settings.json`'s writable `permissions.defaultMode`: Claude Code 2.1.232 has been observed overwriting sandy's `bypassPermissions` pin with `"auto"` via an in-container write ~13s after launch, and since sandy only writes the file host-side *before* `docker run`, it cannot see that write as it happens. At session end, `cleanup()` compares the launch baseline (`$SANDBOX_DIR/.claude-perm-mode-at-launch`, §C.2) against the current mode (re-extracted from `settings.json` via the same `_sandy_settings_default_mode()` helper) and prints a yellow notice — pointing at issue #151 — if they differ, gated so a mode that was never pinned (`"none"`) never fires the warning (that case is Claude Code's own default write, not an override of sandy's pin, and would otherwise be alarm fatigue on every `SANDY_SKIP_PERMISSIONS=false` session). Informational only: sandy re-pins the mode on every launch regardless, so the drift is at most a mid-session surprise, not a persistent one.

**Long-term direction: `fanotify` with `FAN_OPEN_PERM`.** The "right" answer is to intercept write attempts at the syscall level before they hit the filesystem. A small container-side watcher daemon registers `FAN_OPEN_PERM` / `FAN_ACCESS_PERM` on the protected paths; the kernel suspends each open-for-write until the userspace handler responds; sandy returns `FAN_DENY` → caller gets `-EPERM`, no host artifact ever produced. Properties:

- True prevention with no host pollution, even for absent paths
- Honest to the agent (real `-EPERM`, not silent failure or post-hoc cleanup)
- Works in containers on macOS Docker Desktop (the VM kernel is Linux 5.x with fanotify support)
- Requires `CAP_SYS_ADMIN` for fanotify setup; sandy currently `--cap-drop ALL`, so an entrypoint-phase grant + drop-before-agent-runs is needed
- Watcher death blocks all watched-path I/O until a kernel-side timeout — needs supervisor + restart

Estimated implementation: 80-120 lines of Python or C, plus integration into the entrypoint. On the roadmap, unscoped until/unless detection-only proves insufficient against a real attack path.

**Stub cleanup preflight (legacy)**. Workspaces touched by pre-0.13 sandy may still have empty stub dirs left over. On launch, sandy walks `_sandy_protected_dirs` and `rmdir`s any that are empty, and, if that empties its parent (`.github` for `.github/workflows`), the parent. A path that has a link at any component, walked from the workspace root, is skipped (2.9.0, issue 28): `.github -> <dir>` made it `rmdir` an empty `workflows/` wherever the link pointed, outside the workspace. In a git repo it additionally requires the dir isn't git-tracked. Name-match against the small protected-dirs list + the empty check is a sufficient safety bar; the git-tracked exclusion is an additional guard in repos. Under `SANDY_DEBUG_CLEANUP=1`, the trap prints the number of stubs processed plus any `rmdir` failures with errno messages. The session-scoped stub-tracking file (`$SANDBOX_DIR/.session-created-stubs`) is still used for the `.claude/{commands,agents,plugins}` and `.gemini/{extensions,commands}` sandbox overlays (which legitimately need stub creation for the writable-overlay pattern). The protected-dirs path no longer contributes to it.

**Stub cleanup preflight (files)**: sandy scans the workspace on launch for 0-byte files matching the protected-files list that are untracked by git. If any are found (typically leftover stubs from a workspace that ran a pre-0.11.2 always-mount build), sandy prints a one-shot `rm` remediation command. File stubs are not auto-removed — a 0-byte file could be intentional, and the git-untracked heuristic is only a best-effort safety check. Directory stubs *are* auto-removed (see above) because the name-match + empty gate is stronger.

**Intentionally excluded** from the protected list: package manifests (`Makefile`, `justfile`, `package.json`, `pyproject.toml`, `setup.py`, `Cargo.toml`, `build.rs`). The agent legitimately edits these as project source, and they are invoked explicitly by name rather than sourced on `cd` or filesystem scan.

### Writable Sandbox Overlays

| Workspace path | Sandbox source | Behavior |
|---|---|---|
| `.claude/commands/` | `workspace-commands/` | Overlaid only when `claude` is among the session's agents **and** the workspace has the directory (or the sandbox already has a copy); seeded from it; Claude can create/modify freely |
| `.claude/agents/` | `workspace-agents/` | Same condition; Claude can create/modify freely |
| `.claude/plugins/` | `workspace-plugins/` | Same condition; managed via `/plugin install` |

When overlaid, host content at these paths is hidden (not visible inside container), changes persist in the sandbox across sessions, and the host filesystem is not changed. When neither the workspace nor the sandbox has the directory, or the agent the overlay belongs to is not running (`.gemini/*` needs `gemini`), nothing is mounted (no stub is created): writes land in the host workspace. A creation there is reported at session end, and so is a change to one that existed with no overlay (§9 session-end detection, agent-read directories; the two `.gemini` overlays too, since 2.9.1 `.gemini/extensions` included). `.claude/skills/`, `.gemini/agents/`, `.gemini/skills/`, `.gemini/policies/` and `{.agents,.agent,_agents,_agent}/{skills,agents,rules}/` have no overlay: each is always the workspace path, and the same report covers it.

(The Gemini overlays, `.gemini/extensions/` and `.gemini/commands/` from `workspace-gemini-extensions/` and `workspace-gemini-commands/`, work the same way.) On the sandbox's first launch with a populated host directory, the sandbox copy is seeded from it (`_sandy_copy_overlay`): the tree's **contents** are copied (`cp -R <src>/. <tmp>/`, links inside the tree copied as links, never followed) into a fresh `mktemp -d` directory in the sandbox, given the mode a plain `mkdir` would, and renamed into place. **The mounted copy is never a link (2.9.0, issue 26).** Before, `cp -R <src> <dst>` copied a source that was itself a link *as the link*, and Docker follows a link in a `-v` source, so `.claude/commands -> /anywhere` was mounted read-write at its target (with no prompt when the target lay outside `$HOME`), and a relative link resolved beside the sandbox, in `$SANDY_HOME/sandboxes/`. Now:

- A link at a copied tree, or at a prefix of one (`.claude -> <dir>`), that leaves the workspace goes to the dangerous-symlink gate **wherever it points**, a target outside `$HOME` included, like a link at a protected path (E.9). Approved, the copy is seeded from the target's contents and the agent's changes stay in the sandbox; unapproved, the launch is refused as for any escaping link (non-TTY: `need interactive approval`). A link that stays in the workspace (`.claude/commands -> ../shared`) needs the same one-time approval since 2.9.0 (§9 "Links inside the workspace"), and once approved is copied from its target.
- A sandbox copy that is already a link (made by an earlier sandy from a linked source) is refused before anything is mounted: `The sandbox copy of .claude/commands is a symbolic link: <path> -> <target>`, with the fix `rm '<path>'` (only the link; the next launch copies the tree afresh). `.fatal` under `--start`.
- The session-stub cleanup on exit (`.session-created-stubs`, below) never `rmdir`s through a link: a stub whose path, walked from the workspace root, has a link at any component (for example `.claude` made a link by the workspace or by the agent during the session) is left alone, and so are its parents.

### Symlink Protection

Before container launch, sandy checks that `readlink -f` works (`readlink -f /`); without it no link could be judged, so the launch is refused by name instead (`The symlink check needs \`readlink -f\``, `.fatal` under `--start`; 2.9.2). Then it scans the workspace (up to 8 levels deep, not descending into `node_modules/`, `.venv*/`, `.git/` or the directories named in `SANDY_SYMLINK_SCAN_SKIP`) for symlinks pointing outside the project directory (scan details, including the 2.9.0 changes, in E.9). If any are found, sandy consults the persisted approval list at `<NAME>/.sandy-approved-symlinks.list` before proceeding:

- **First launch (no approval list):** the user is prompted (`Proceed anyway? [y/N]`). On `y`, sandy writes the current set to `.sandy-approved-symlinks.list` and proceeds. On anything else, sandy aborts.
- **Identical or reduced set:** proceed silently. Removed entries are pruned from the list silently (deletion of a symlink is always benign).
- **New entry present:** hard error. Sandy names the new symlink in the error message and refuses to start. There is no second-chance prompt — the rationale is that a y/N prompt can be trained past ("I'll click yes again"), but a hard error forces an explicit user action to reapprove (delete the symlink and relaunch, or `rm <NAME>/.sandy-approved-symlinks.list` to clear the persisted set and re-prompt).

When the user accepts, sandy automatically mounts each symlink target into the container so the symlinks resolve correctly:
- **Absolute symlinks** (`data -> /home/user/shared/data`): Target is mounted at the raw symlink path (the literal path the OS looks up inside the container).
- **Relative symlinks** (`data -> ../../shared/data`): Target is mounted at its `$HOME`-relative container path, which is where the relative traversal lands from the container's workspace location.

Duplicate targets are deduplicated by container mount path.

---

## 10. SSH Agent Relay

### Token Mode (default, `SANDY_SSH=token`)

1. Query `gh auth token` on host for the active account's token (`GIT_TOKEN`)
2. Enumerate all authenticated accounts via `gh auth status`, collect each account's token via `gh auth token --user <account>`
3. Pass `GIT_TOKEN` to container: the baseline credential helper's token. Since the optimization pass (B6) it is passed only AFTER step 7, and when an account was chosen it is that account's token from `GH_ACCOUNTS`, not the host's active one (step 7's rule 5 still compares against the host's active token). With nothing chosen it stays the host's active token. Which tokens are forwarded does not change. Consequence: while the in-container gh logins run, and if every one of them fails, git's fallback signs as the chosen account (before, the host's active account)
4. Pass `GH_ACCOUNTS` to container as comma-separated `user:token` pairs (e.g. `user1:tok1,user2:tok2`)
5. In container: configure `git config --global url."https://oauth2:<TOKEN>@github.com/".insteadOf "git@github.com:"` (token mode only)
6. In container: authenticate `gh` CLI with all accounts from `GH_ACCOUNTS` (works in both token and agent modes). Since the optimization pass (F6) the logins and the switch in step 7 run in a background job after the last synchronous git config write, so the agent does not wait on GitHub; see §7 (user-setup.sh, step 9) for the order and the first-second trade
7. On the host, before the session marker is written: choose the account to make active (2.9.0; `_sandy_gh_pick_account`). First match wins: `SANDY_GH_ACCOUNT` when it names a forwarded account (else a warning and the rest of this list); the only account; the account named like origin's owner (case-insensitive); the first account for which `GH_TOKEN=<token> gh api repos/<owner>/<repo>` reports `permissions.push: true` (`_sandy_gh_can_push`: the token in the environment, never argv; abandoned after 5 s by polling and killing the background `gh`, since macOS has no `timeout`; skipped under `SANDY_OFFLINE=1`); the account whose token equals `GIT_TOKEN`, i.e. the host's active account (GIT_TOKEN is reassigned to the chosen account's token only after the pick, so this rule still sees the host's active token; the reassigned value is what git's fallback credential helper sends, step 3). The choice is recorded in the marker as `github: {"account", "reason"}` (`{}` when there was nothing to choose) and passed as `SANDY_GH_ACTIVE`; `user-setup.sh` only runs `gh auth switch --user "$SANDY_GH_ACTIVE"` (or says the account was not forwarded) and decides nothing. Before 2.9.0 the container matched origin's owner only, so an org-owned repo got whichever account `gh auth login` ran last; between #455 and this change the container ran the whole list, where nothing outside could see the result.

Multi-account support: Users with multiple GitHub accounts (e.g. personal + enterprise) authenticated via `gh auth login` will have all accounts available inside the container. The `gh` CLI can then access repos from any authenticated account.

Fallback: If `gh auth token` fails, warn that git push/pull may not work.

### Agent Mode (`SANDY_SSH=agent`)

**Linux**: Direct socket mount. Host `SSH_AUTH_SOCK` socket mounted at `/tmp/ssh-agent.sock` inside container.

**macOS**: Two-hop relay.
1. **Host side**: `socat TCP-LISTEN:<PORT>,bind=127.0.0.1,fork,reuseaddr UNIX-CONNECT:<SSH_AUTH_SOCK>`
2. **Container side** (in entrypoint): `socat UNIX-LISTEN:/tmp/ssh-agent.sock,fork,mode=0600,uid=$RUN_UID TCP:host.docker.internal:<PORT>`
3. Wait for socket to appear (retry loop, 50 attempts x 0.1s)

**SSH config**: Host `~/.ssh/` is **not** mounted. When `SANDY_SSH=agent` or `SANDY_SSH_KEYS` is set, sandy stages a filtered copy (`known_hosts`, `config`, `*.pub`, and only the private keys `SANDY_SSH_KEYS` names; see E.14) and mounts it read-only at `/tmp/host-ssh`. The entrypoint copies each file (dereferencing symlinks, skipping dangling ones) to `~/.ssh/` with correct ownership and permissions (600 for keys, 644 for `.pub`/`config`/`known_hosts`).

---

## 11. Credential Management

### Priority Order

1. **Long-lived token** (`CLAUDE_CODE_OAUTH_TOKEN`): Valid 1 year, generated via `claude setup-token`. Recommended for headless servers. When set, this handles regular API calls; the credential file is still loaded alongside it (without token-refresh logic) so that cloud features like `/ultrareview` have access to the full OAuth credential object. **When the token is set, sandy does not forward `ANTHROPIC_API_KEY`** (Claude Code would resolve the API key ahead of the token and bill per-use) — a warning fires if both are configured.
2. **OAuth credentials**: From host `~/.claude/.credentials.json` (or macOS Keychain). Token expiry checked; refresh attempted on macOS via `claude auth login`.
3. **Fallback**: Skip credential setup; user directed to `/login` inside session.

### Token Expiry Check

`token_needs_refresh()` checks if `claudeAiOauth.expiresAt` is within 5 minutes of current time. Uses Node.js (preferred) or Python 3 (fallback) for timestamp comparison.

### Ephemeral Credential Loading

Credentials are loaded into a temporary file, mounted into the container at `~/.claude/.credentials.json`, and discarded on exit. They are never persisted in the sandbox.

The temporary file is bound as a single file into the per-project agent home (Claude, Gemini, Codex and OpenCode alike). Docker cannot mount a file onto a directory, and a directory is what it leaves at the target when a launch's file was missing, so just before `docker run` sandy checks every such bind and repairs or refuses it (E.11g, #646).

### OAuth Token Isolation

`CLAUDE_CODE_OAUTH_TOKEN` is explicitly set to empty string in the container's environment when not configured, preventing accidental leakage from the host environment.

### Gemini Credentials (whenever `gemini` is in `SANDY_AGENT`)

Sandy's `load_gemini_credentials()` tries the following sources, controlled by `SANDY_GEMINI_AUTH` (`auto` | `api_key` | `oauth` | `adc`):

| Mode | Source | Container mount / env |
|---|---|---|
| `api_key` | `GEMINI_API_KEY` env var on host | Forwarded via `-e GEMINI_API_KEY=…` |
| `oauth` | Host `~/.gemini/oauth_creds.json` (Gemini CLI ≥0.30), falling back to legacy `~/.gemini/tokens.json` | Private ephemeral copy, mounted **read-write** at the same filename under `/home/sandy/.gemini/` so in-session token refresh can cache credentials; never the host file |
| `adc` | `~/.config/gcloud/application_default_credentials.json` | Mounted read-only + `GOOGLE_APPLICATION_CREDENTIALS` env var |

In `auto` mode, all three are probed; a warning is emitted if none are found. OAuth tokens are copied into a fresh 0700 tmpdir as a 0600 file each launch and discarded on exit. The CLI can update that copy during token refresh; writes are never copied back to the host or reused by another launch. The host ADC file remains read-only. Gemini's OAuth refresh is handled inside the CLI itself, so sandy does not run a refresh check.

> **Personal Google accounts (2.10.0).** Since 2026-06-18 Google no longer serves Gemini CLI to free personal accounts or Google AI Pro/Ultra subscriptions (paid API keys, Vertex AI and Gemini Code Assist Standard/Enterprise are still served). When the credential sandy *selects* is the host OAuth file (`GEMINI_SELECTED_AUTH=oauth-personal`: no `GEMINI_API_KEY` in `auto`, or `SANDY_GEMINI_AUTH=oauth`), the launch prints one `warn` line, worded conditionally (if this is a personal Google account, Gemini CLI no longer serves it; Code Assist Standard/Enterprise logins still work), suggesting `GEMINI_API_KEY` or Vertex AI (gcloud ADC), and noting that Antigravity CLI (`SANDY_AGENT=antigravity`, available since 2.13.0) replaces Gemini CLI and signs in with `sandy --login antigravity`. It never refuses the launch, because a Code Assist Standard/Enterprise login still works through the same file. An API key beside the OAuth file (selected first in `auto`) or an ADC-only launch prints nothing.

> **Provider eligibility is separate from credential refresh (issue #21).** An account rejected by Google's tier check with `IneligibleTierError` / `UNSUPPORTED_CLIENT` cannot use that OAuth path merely because the credential copy is writable. Sandy preserves the failure; it does not switch credentials or billing modes silently. Use an eligible OAuth account or explicitly configure `api_key` / `adc` (Vertex).

Vertex AI routing is enabled by setting `GOOGLE_GENAI_USE_VERTEXAI=true` with `GOOGLE_CLOUD_PROJECT` and `GOOGLE_CLOUD_LOCATION`; all three are forwarded into the container when set.

**Only sandy's selection reaches Gemini CLI (2.10.0).** Gemini CLI loads `<workspace>/.gemini/.env`, or else `<workspace>/.env` (the workspace is its working directory, and sandy marks it trusted), into its own environment for every variable not already set, so a key, project or endpoint in such a file would reach the agent beside, or instead of, the credential sandy selected. Two rules close that. (1) `SANDY_GEMINI_AUTH=oauth` or `adc` withholds a host `GEMINI_API_KEY` from the container, as `SANDY_CODEX_AUTH=oauth` does for Codex, except in a combo with opencode, which reads it from the environment: then it stays and the launch says so. In those modes the mode's own file is Gemini's only possible credential, so when it is missing (no host OAuth file, or no ADC file) the launch warns that Gemini has no credential; under the daemon supervisor, a headless (`-p`) run of Gemini (in a combo, only when Gemini is the first agent, the one `-p` runs) or a stdin that is not a terminal it refuses before `docker run` with the `.fatal` marker instead, since nobody could answer Gemini's login dialog (through `_sandy_refuse_no_credential`, #616). The no-credential warning counts a withheld key as absent. `auto` and `api_key` forward it as before. (2) Just before `docker run`, a gemini session sets on the argv (`_sandy_gemini_pin_env`, list `_sandy_gemini_env_pins`) every one of the 57 variables of `_sandy_gemini_env_pins`: credentials and projects (`GEMINI_API_KEY`, `GOOGLE_API_KEY`, `GOOGLE_CLOUD_PROJECT`, `GOOGLE_CLOUD_PROJECT_ID`, `GCLOUD_PROJECT`, the lowercase `gcloud_project` and `google_cloud_project`, `GOOGLE_CLOUD_QUOTA_PROJECT`, `OTLP_GOOGLE_CLOUD_PROJECT`, `GOOGLE_CLOUD_LOCATION`, `GOOGLE_CLOUD_REGION`, `GOOGLE_CLOUD_ACCESS_TOKEN`, `GOOGLE_APPLICATION_CREDENTIALS` and the lowercase `google_application_credentials`, `CLOUDSDK_CONFIG`, `GOOGLE_EXTERNAL_ACCOUNT_ALLOW_EXECUTABLES`), auth selection (`GOOGLE_GENAI_USE_VERTEXAI`, `GOOGLE_GENAI_USE_GCA`, `GEMINI_CLI_USE_COMPUTE_ADC`, `GEMINI_DEFAULT_AUTH_TYPE`, `GEMINI_API_KEY_AUTH_MECHANISM`), Gemini's home and credential storage (`GEMINI_CLI_HOME`, which relocates the OAuth credential, extensions and policies; `GEMINI_FORCE_FILE_STORAGE`, `GEMINI_FORCE_ENCRYPTED_FILE_STORAGE`), endpoints and headers (`GOOGLE_GEMINI_BASE_URL`, `GOOGLE_VERTEX_BASE_URL`, `GEMINI_CLI_CUSTOM_HEADERS`, `GCE_METADATA_HOST`, `GCE_METADATA_IP`, `METADATA_SERVER_DETECTION`), and telemetry (every `GEMINI_TELEMETRY_*` variable Gemini reads: `_ENABLED`, `_TRACES_ENABLED`, `_OTLP_ENDPOINT`, `_OTLP_HEADERS`, `_LOG_PROMPTS`, `_OUTFILE`, `_USE_COLLECTOR`, `_USE_CLI_AUTH`, plus `OTEL_EXPORTER_OTLP_ENDPOINT`, `OTEL_EXPORTER_OTLP_HEADERS` and the `_TRACES_`, `_LOGS_` and `_METRICS_` `ENDPOINT`/`HEADERS` variants), and the network path (`HTTPS_PROXY`, `https_proxy`, `HTTP_PROXY`, `http_proxy`, `ALL_PROXY`, `all_proxy`, and `NODE_TLS_REJECT_UNAUTHORIZED`, which Node reads per connection and which turns certificate checks off only as `"0"`), all set to the empty string; and `CODE_ASSIST_ENDPOINT=https://cloudcode-pa.googleapis.com`, `GOOGLE_CLOUD_UNIVERSE_DOMAIN=googleapis.com`, `GEMINI_TELEMETRY_TARGET=local` and `GEMINI_TELEMETRY_OTLP_PROTOCOL=grpc` that nothing else forwards to the container: not the secret env-file, not an earlier `-e` (the per-agent blocks, `SANDY_EXTRA_ENV`, the ADC mount's `GOOGLE_APPLICATION_CREDENTIALS`), because a later `-e` would override it, so a variable any selected agent was given is never touched. Node counts a variable set to `""` as present, so the file's value is not loaded; Gemini CLI 0.70.0 (measured on its bundle) reads each of the empty ones through a truthy test (`||`, `=== "true"`, `!== "1"`, `if (x)`), so the empty string means unset, except that its telemetry switches read `""` as false (`parseBooleanEnvFlag`), which turns telemetry off and outranks the settings files; the four it reads with `??` and then uses or validates as a value, where `""` would be a broken URL or a fatal config error, get Gemini's own defaults. Sandy itself sets none of the proxy variables for any agent (its egress proxy is transparent), so the empty value is what the session had anyway; a corporate proxy is forwarded with `SANDY_EXTRA_ENV`, which this then leaves alone. Telemetry is therefore off inside sandy (forward the variables with `SANDY_EXTRA_ENV` to turn it on), and a workspace `.gemini/settings.json` cannot turn it on or aim it either, since the pinned environment values outrank its `telemetry` block; its other residual is that it names no credential (those are pinned here and in (3)). When the env file Gemini would load in the container (the root `.gemini/.env`, else the root `.env`, else this sandbox's `gemini/.env`, which is the container's `~/.gemini/.env`, agent-writable and kept across launches, and is never read through a link; the parent directories it walks on the way are the image's or ones Docker creates for the mounts, never host paths) sets one of the pinned names, the launch warns, naming the file and the variables but never their values, and says to set them in sandy's config instead. Cost: a workspace `.env` can no longer supply Gemini's project or key inside sandy (use the config keys, or `SANDY_EXTRA_ENV` for the others, which then is forwarded and not pinned), and another tool in the container that treats an empty `GOOGLE_APPLICATION_CREDENTIALS` as a path fails the same way (forward the real value with `SANDY_EXTRA_ENV`). (3) A workspace `.gemini/settings.json` (committed, or written by an earlier session) outranks the user-scope auth type sandy seeds, so with two credentials forwarded (`auto` forwards the key and mounts the OAuth or ADC file beside it) it could pick the one sandy did not select. So every gemini launch with a credential writes the auth type sandy selected (`gemini-api-key`, `oauth-personal` or `vertex-ai`) as `security.auth.selectedType` and `security.auth.enforcedType` (a workspace `enforcedType` naming another type would otherwise fail a `-p` run and park a session on an auth dialog limited to that type) into sandy's Gemini **system** settings file (the one `SANDY_EFFORT` uses, B.10; mounted `:ro` at `/etc/sandy-gemini/effort.json`), merged with the effort overrides when `SANDY_EFFORT` is set. Measured on the 0.70.0 bundle: Gemini reads `settings.merged.security.auth.selectedType` (the top-level `selectedAuthType` sandy also seeds into `~/.gemini/settings.json` is the legacy name), and `mergeSettings` deep-merges schema defaults, system defaults, user, workspace and then system, so the system value wins. Consequence: an in-session `/auth` change saved to user or workspace scope does not take effect while sandy pins the type; change `SANDY_GEMINI_AUTH` instead. A workspace `security.auth.enforcedType` naming another type makes Gemini refuse to start rather than switch.

**Note**: `gemini auth` (browser OAuth) must be run **on the host** — the container is headless and cannot open a browser.

### Codex Credentials (`SANDY_AGENT=codex`)

Sandy's `load_codex_credentials()` tries the following sources, controlled by `SANDY_CODEX_AUTH` (`auto` | `api_key` | `oauth`):

| Mode | Source | Container mount / env |
|---|---|---|
| `api_key` | `OPENAI_API_KEY` env var on host | Materialized as an ephemeral `auth.json` (`{"OPENAI_API_KEY":"…"}` — what `codex login --with-api-key` writes) mounted at `/home/sandy/.codex/auth.json` **read-only**; the env var is also forwarded via `-e OPENAI_API_KEY=…` for other in-container tooling |
| `oauth` | `$SANDBOX_DIR/codex/auth.json` if present and non-empty, else host `~/.codex/auth.json` | The host copy is **seeded into the sandbox** (`$SANDBOX_DIR/codex/auth.json`, mode 600) and reached through the existing **read-write** `~/.codex` mount — no `:ro` overlay, so an in-container `codex login` can write and persist. The host file is only ever read. **`OPENAI_API_KEY` is not forwarded** (#429), unless opencode shares the container (below) |

In `auto` mode (default), `OPENAI_API_KEY` wins if set; otherwise this sandbox's own `auth.json` is used if present and non-empty; otherwise the host's is seeded in; otherwise nothing will reach codex, and the launch refuses where nobody can answer Codex's sign-in (see "No credential where nobody can sign in", below) and warns on a terminal. The api_key path materializes a file (rather than relying on env passthrough) because codex 0.139+ no longer reads `OPENAI_API_KEY` from the environment for first-party auth — requests go out with no Authorization header at all and fail with 401 "Missing bearer or basic authentication in header".

**The OAuth credential is seeded, not overlaid.** Until 1.10.x the host's `auth.json` was copied to a temp dir and bind-mounted **read-only** over `/home/sandy/.codex/auth.json`. That made `codex login`, `codex logout` and in-session token refresh fail with `Read-only file system (os error 30)` inside the container — while this document, `CLAUDE.md` and sandy's own comments all told the user to re-login *inside the container*, which that configuration makes impossible. The `:ro` was also not providing its two stated properties: the mount source was already an ephemeral **copy** that `cleanup()` removes, so an in-container write could neither reach the host's file nor race it.

Sandy now copies the host's `auth.json` into `$SANDBOX_DIR/codex/auth.json` (mode 600) on first use and lets the agent reach it through the ordinary read-write `~/.codex` mount. An in-container login therefore works and **persists for that sandbox**, and on later launches the sandbox's own copy takes precedence over the host's — without that precedence every relaunch would overwrite a fresh login with the host's stale token. The host file is only ever read; nothing is copied back. `sandy --reset-sandbox` discards the sandbox copy, after which the host's is seeded again.

**The api_key path keeps the read-only overlay.** Its `auth.json` is synthesized from `OPENAI_API_KEY`, which is re-supplied on every launch, so there is nothing an in-container write could usefully persist — and keeping it read-only stops the agent substituting a credential of its own mid-session. In-container `codex login` is consequently still refused on that path; the launch line says so and names the two ways out (unset the key, or set `SANDY_CODEX_AUTH=oauth`).

**In-container login: use `codex login --device-auth`.** The plain `codex login` starts a **local** callback server (`DEFAULT_ISSUER = https://auth.openai.com`, `DEFAULT_PORT = 1455`, fallback `1457`) and expects the browser to redirect to `http://localhost:<port>`. Inside sandy that can never complete: the port is bound in the *container*, so a browser on the host redirects to the *host's* localhost, and under the egress proxy the agent sits on an `--internal` sidecar with no inbound path at all. Codex itself names the fix in that flow's own output — *"On a remote or headless machine? Use `codex login --device-auth` instead."*

The device flow has no callback and binds no port: codex prints a URL (`<issuer>/codex/device`) and a user code, you open it on any machine, and codex **polls** for the token. It therefore works unchanged in the sandbox, and — since the OAuth path is seeded read-write rather than overlaid `:ro` (above) — the resulting `auth.json` persists in `$SANDBOX_DIR/codex/` and wins over the host copy on later launches.

```sh
# workspace .sandy/config, or simply leave OPENAI_API_KEY unset:
SANDY_CODEX_AUTH=oauth
# then, inside the container:
codex login --device-auth
```

**Precondition, and it is the usual trip-up:** with `OPENAI_API_KEY` set, `auto` selects the **api_key** path, whose `auth.json` is a read-only overlay — `codex login` is refused there by design (previous paragraph). Unset the key or pin `SANDY_CODEX_AUTH=oauth` — or use `sandy --login codex` (E.13b), which handles both.

**`oauth` withholds `OPENAI_API_KEY` from the container (#429).** It used to be forwarded as `-e OPENAI_API_KEY=…` whatever the mode, so an `oauth` session still carried a second Codex credential — the one-credential rule Claude follows (`SANDY_CLAUDE_AUTH`) was not applied to codex. Now an explicit `oauth`, or a `--login` session, forwards no key and the launch says so in one info line. `auto` is unchanged: with a key set it resolves to `api_key`, which forwards it. **Exception: opencode in the same container** (`SANDY_AGENT=codex,opencode`). Opencode is provider-agnostic and reads `OPENAI_API_KEY` from the environment, and its own forwarding block skips the key when codex is selected (the codex block owned it), so withholding there would silently break the opencode pane; the key still reaches the container and the info line names why. Guarded by `run-tests.sh §194`, which also checks that `run-integration-tests.sh` pins `SANDY_CODEX_AUTH` on every codex launch (`api_key` where it passes the key, `oauth` in its OAuth section) — the runner uses the real `$SANDY_HOME`, so a maintainer's own `SANDY_CODEX_AUTH=oauth` would otherwise flip the api-key sections onto an OAuth credential.

**Egress**: the device flow is outbound-only to `auth.openai.com`, already covered by the `*.openai.com` entry in `SANDY_DEFAULT_ALLOW_HOSTS`, so it works in **strict** mode with no added host. (`chatgpt.com` is *not* in the default allowlist — irrelevant to the device flow, but a candidate if some other codex sign-in path is ever needed.)

**Provenance**: the flag, the issuer, and the port were read from the codex source (`codex-rs/cli/src/main.rs`, `codex-rs/login/src/{server,device_code_auth}.rs`) at `main`, not from a pinned release — sandy tracks codex at floating-latest, so confirm with `codex login --help` if a build ever disagrees.

### Grok Credentials (`SANDY_AGENT=grok`, #616)

Sandy seeds nothing for Grok; `load_grok_credentials()` only decides whether a credential will be visible to it, in this order: `XAI_API_KEY` non-empty; a non-empty regular `$SANDBOX_DIR/grok/auth.json` (a `grok login` saved in the rw `~/.grok` mount); a regular `$SANDBOX_DIR/grok/config.toml` with an `api_key` or `env_key` line (xAI resolves a per-model key, then the session token, then `XAI_API_KEY`). A symlink is never counted. `SANDY_GROK_AUTH` changes nothing that reaches the container, so it changes nothing here. With none of them the launch refuses or warns as below. Unverified on this project's hosts: what `grok -p` does with no credential, and whether plain `grok login` finishes inside a container; the message names `grok login --device-auth`, which xAI documents for headless and remote machines.

### Antigravity Credentials (`SANDY_AGENT=antigravity`, 2.13.0, #611)

`load_antigravity_credentials()` chooses exactly one Antigravity credential and makes it the only one sandy passes. `SANDY_ANTIGRAVITY_AUTH` (`auto` default, `oauth`, `api_key`, `adc`; an ordered passive key, §3) selects:

| Selected | What sandy passes |
|---|---|
| `api_key` | `GEMINI_API_KEY`, through the 0600 env-file, and `"modelProvider": "gemini"` in agy's `antigravity-cli/settings.json` (agy ignores the key without it; C.7d) |
| `adc` | the host's `~/.config/gcloud/application_default_credentials.json`, mounted read-only at the same path under `/home/sandy`, plus `GOOGLE_APPLICATION_CREDENTIALS` and `AGY_ADC_AUTH=true` |
| `oauth` | nothing: agy uses the sign-in saved in its home (`antigravity/gemini/antigravity-cli/antigravity-oauth-token-unified`, written by agy 1.5.x, or `antigravity-oauth-token`, written by the releases 2.13.0 was measured against; #692) |

- **Order under `auto`.** The sandbox's own sign-in (a non-empty regular file reached through no symbolic link at either name, `-unified` checked first; a link at either name is named in a warning and not counted), then `GEMINI_API_KEY`, then the ADC file. With a sign-in and a key both present `auto` uses only the sign-in and warns that the key is not passed.
- **The sign-in stays in the home** under `api_key` and `adc` too: sandy cannot leave it out without leaving out agy's whole home. The spike measured (D13) that `modelProvider: "gemini"` and `AGY_ADC_AUTH=true` each win over a sign-in in the home, so agy does not use it. Not re-proved by the suite.
- **Invalid value.** A value outside the four warns, naming the key and the four values, and acts as `auto`. The value is echoed only when it matches `^[A-Za-z0-9._-]{1,40}$`.
- **`api_key` with no key** falls back, with a warning, to `oauth` or `adc` when the host config or environment chose that (`_SANDY_PASSIVE_BASE_SANDY_ANTIGRAVITY_AUTH`), else `auto`; a workspace may set `api_key` with no approval.
- **Combos.** `GEMINI_API_KEY` is forwarded once: with `opencode` in the combo it reaches the container in every mode (opencode reads it from the environment), and a line says so.
- **No credential.** `_sandy_refuse_no_credential antigravity Antigravity ...` (below) refuses a `--start`, headless (antigravity first) or non-terminal launch, naming `sandy --login antigravity` and the paths it looked at. On a terminal the launch starts with a warning and agy shows its sign-in.
- **`sandy --login antigravity`** (E.13b) starts a one-shot session that passes no credential and is never refused for lacking one.
- Not messages: no line names the key, the token or the ADC file's content.

### No credential where nobody can sign in (#616)

`_sandy_refuse_no_credential AGENT LABEL REASON` is the one refusal for an agent that would park on a sign-in screen. Nobody can answer one when the launch is the `--start` supervisor, a headless `-p` run of that agent, or stdin that is not a terminal. Then it prints one error naming the agent and how to fix it, writes the `.fatal` marker and exits 1 before `docker run`; the `--start` client reads the marker and exits 6 within about a second (section 1, exit codes). On a terminal the launch starts with a warning, so the user can log in inside the session. Callers: Codex (nothing reaches the container: no key materialized and an empty or missing sandbox `auth.json`; a `sandy --login codex` session is never refused, and an `oauth` pin with only `OPENAI_API_KEY` refuses, since the key is withheld), Grok (above), Gemini (a pinned `oauth` or `adc` mode whose file is missing), and Antigravity (no sign-in, key or ADC under `auto`; a pinned mode whose credential is missing; a `sandy --login antigravity` session is never refused). Mirror (no key anywhere) and Claude (an expired token) keep their own inline refusals, which fire for the supervisor or a headless run and have no non-terminal arm. A headless run of a combo runs only its first agent, so it refuses only when that agent lacks a credential; under `--start` or a non-terminal stdin every agent in the combo counts. OpenCode is not refused: its credentials can come from provider keys sandy cannot see (`SANDY_EXTRA_ENV`, `opencode.json`, a local LLM, a login saved in the sandbox), and it is not known to park on a sign-in dialog.

---

## 12. Session Management

### Tmux Integration

Sandy wraps Claude Code in a tmux session:
- **Session name**: `sandy` (fixed)
- **Window name**: `sandy: <PROJECT_NAME>`
- **Auto-resume**: If session files (`.jsonl`) exist in `~/.claude/projects/<WORKSPACE_KEY>/` and no overriding flags (`--new`, `-p`, `--resume`, `--continue`), sandy automatically adds `--continue` to resume the last session. `WORKSPACE_KEY` is the container workspace path with every non-alphanumeric character replaced by `-` (e.g., `/home/sandy/dev/sandy` → `-home-sandy-dev-sandy`). If no session file is at that path but one exists elsewhere under `~/.claude/projects/`, sandy adds `--resume` (the picker) instead
- **No fallback**: a `claude --continue` that exits non-zero is **not** retried without `--continue`. Earlier versions did, which started a fresh session on Ctrl-C, `/exit` or any failure; the retry was removed on purpose
- **Terminal restore (#493)**: tmux enables mouse reporting, focus events and bracketed paste, and turns them off only when it exits cleanly. When the interactive `docker run` or the `--attach` client returns, and stdout is a terminal, sandy writes the sequences that turn them off and show the cursor (`ESC[?1000l ?1002l ?1003l ?1005l ?1006l ?1015l ?1004l ?2004l ?25h`). It does this on every return, because on an already-reset terminal they do nothing. A container that dies under the client then leaves a usable shell instead of one that types `35;93;1M…` on every mouse move. The daemon supervisor never writes them.

### Tmux Configuration

- History: 10,000 lines
- Mouse support enabled
- 256-color + RGB
- Escape time: 0ms
- OSC passthrough: `allow-passthrough on` (enables terminal notifications and clipboard)
- OSC 52 clipboard support for mouse selections
- Status bar: launch/session-scoped info bar — egress posture (color-coded), agent, workspace, attached-client count, daemon marker, clock (see Appendix A.7 for the exact `#{E:}` env-driven format; see also "Status Lines" in `docs/DESIGN-NOTES.md` for the split with Claude Code's own live statusLine)

### Multi-Agent Mode (comma-separated `SANDY_AGENT`)

When `SANDY_AGENT` contains more than one agent (e.g. `claude,gemini`, `claude,codex`, `claude,gemini,codex,opencode`, or the deprecated alias `all`), the user-setup script creates a tmux session with one pane per agent, in the order listed. Layouts, by on-screen position: 2 agents → side-by-side; 3 agents → left half + top-right + bottom-right; 4 agents → 2×2 grid, agent1 top-left, agent2 top-right, agent3 bottom-right, agent4 bottom-left. **This is the visual layout, not the `pane_index` order** — see "Pane-identity contract" immediately below for the mapping between the two. The launch logic is factored into per-agent helpers (`build_claude_cmd()`, `build_gemini_cmd()`, `build_codex_cmd()`, `build_opencode_cmd()`, `build_grok_cmd()`, and (2.13.0) `build_antigravity_cmd()`) so single-agent and multi-agent paths share the same command construction. Each pane is an independent process; exiting one leaves the others running. (2.17.0, #745) Each pane command is `env SANDY_PANE_AGENT=<that pane's agent> bash -c "<cmd> 2>&1"`, and a headless combo exports the first agent's name before its `exec`; see "Per-pane agent variable" under the Pane-identity contract.

`gemini` and `antigravity` never run in the same session (2.13.0, #611): both keep their state in `~/.gemini`, and each has its own sandbox home mounted there (§4 "Antigravity home"). A combo naming both, in any order and with any other agents, from the environment, either config tier or `--agent`, is refused in the agent resolver (also under `--build-only`) with `gemini and antigravity cannot run in the same session … both keep their state in ~/.gemini … Run them in separate sessions`, exit 1, before any agent Dockerfile, image build, sandbox directory, network or container; a `--start` supervisor writes the `.fatal` marker, so its client exits 6.

`antigravity` may join a combo with any agent except `gemini` and `mirror` (2.13.0, #611): a combo with it builds `sandy-full` (which carries agy), its antigravity pane runs the agent command of §12 "Antigravity command" and is tagged `@sandy_pane_agent antigravity`, and its credential is selected as in §11 (a non-terminal stdin counts every member). Proven in any position of a 2 to 4 agent combo by the §282 checks (pane order, tags, the 2x2 `pane_index` mapping, headless runs the first agent only).

A combo of more than four agents is refused: `at most 4 agents per session (the multi-agent layout is a 2x2 grid); got N in SANDY_AGENT='…'`, exit 1, before any build or container. Every refusal of the agent-list validation (the removed `both` alias, an unknown name, `mirror` in a combo, a duplicate, more than four) also writes, since 2.13.0, the daemon `.fatal` marker (`_sandy_daemon_fatal`), so a non-terminal `--start` client exits `6` in about a second instead of waiting out its readiness budget; terminal and headless exit codes are unchanged.

The previous `both` alias (= `claude,gemini`) was removed in `v0.12` once the comma-separated syntax supported every combination. Using it now exits early with an error message pointing at the new syntax.

### Pane-identity contract (stable, 2.4.0, #378)

Anything inside the container that needs to know which pane runs which agent depends on four facts. Sandy shipped its own in-image consumer of them, `/usr/local/bin/sandy-handoff-sessions`, through 2.5.x; it was removed in 2.6.0 (#382, decision 7), and the four facts are what an external consumer now builds its own copy of such a helper on. As of 2.4.0 these are a **published, stable contract**: renaming or removing any of them is a breaking change governed by README's `## Deprecated` table (announced in an `X.0.0` and removed no earlier than a later `X.Y.0`, or announced in a minor and removed no earlier than the next `X.0.0` — see "Compatibility and versioning" in CLAUDE.md), not a free refactor. As of 2.4.0, fact 2 covers single-agent panes too — sandy tags the sole pane of a single-agent session, not just multi-agent panes — and (through 2.5.x) the helper's own untagged-pane fallback narrowed to match: an untagged pane counted as `$SANDY_AGENT` only when `SANDY_AGENT` named exactly one agent AND the session had exactly one pane (the only shape a pre-2.4.0 single-agent sandy could have produced); any other untagged pane was skipped rather than guessed. A consumer's own copy should apply the same rule.

| # | Fact | Detail |
|---|---|---|
| 1 | Session name | The tmux session is always the literal `sandy`, one window, in both single-agent and multi-agent mode. |
| 2 | `@sandy_pane_agent` tmux pane option | `@sandy_pane_agent` is set, by pane id, on every pane sandy creates, in both single-agent and multi-agent mode (2.4.0+). A pane without it was not created by sandy: a user split, or a pane an agent opened (e.g. an agent-teams teammate). Sandy before 2.4.0 set it in multi-agent mode only. |
| 3 | `SANDY_AGENT` order = spawn order | The comma-separated list, in-container, is in the order panes were created — the same order `agents` reports in the session marker (`/etc/sandy-session.json`) and in `--print-state`. |
| 4 | `pane_index` ≠ spawn order, in the 4-agent grid | The fourth split re-splits pane 0 (`split-window -v -t sandy.0`), and tmux inserts the new pane's index immediately after the one it split. The on-screen layout is unaffected; only the index numbering is: |

| `pane_index` | on-screen position | spawn order |
|---|---|---|
| 0 | top-left | agent 1 |
| 1 | bottom-left | agent 4 |
| 2 | top-right | agent 2 |
| 3 | bottom-right | agent 3 |

For 2- and 3-agent layouts `pane_index` and spawn order coincide; the trap is specific to the fourth pane of the 2×2 grid.

**Read identity from the option, never from `pane_index`, a scrollback marker, or the pane title.** `pane_index` is wrong for the reason above; a scrollback marker is wiped the moment a real credentialed agent redraws or clears its pane; `select-pane -T` (the pane title) is OSC-2-clobberable by anything running inside the pane. `@sandy_pane_agent` is the identity source which the agent's redraws and OSC-2 title writes do not touch, and it binds correctly regardless of the pane-index shuffle.

**Per-pane agent variable (2.17.0, #745).** Every process sandy starts for an agent has `SANDY_PANE_AGENT` set to that agent's name: each pane sandy creates, in single- and multi-agent mode, the headless run (in a combo, the first agent's), and `--remote`. `SANDY_AGENT` keeps the comma-separated list of fact 3. A pane sandy did not create (a user split, an agent-teams teammate) has it only in single-agent mode, where the tmux server carries it; in a combo it has none. A named Claude background session (`.sandy/sessions/`) is started before the panes and may not have it. Additive; a reader that finds it unset falls back to `SANDY_AGENT` when that names one agent. In a combo the variable is an `env` argument of each pane command, and `user-setup.sh` unsets it before the first `new-session`, so the tmux server's global environment carries no one name for every pane.

**Not a security boundary.** A process inside the session can rewrite or clear the option (`tmux set-option -p`). The worst it can do is stop delivery within its own sandbox: a consumer's helper reports an ambiguous target, or delivery waits. It can never redirect delivery elsewhere.

A property test pins this contract in `test/run-tests.sh` §171: a fixture where the option disagrees with `pane_index`-as-spawn-order must still yield the correct agent per row, and the real 4-agent mapping table above is asserted directly. `test/host-check-pane-tag.sh` (host-only, live tmux, not wired into any automated suite) additionally proves the single-agent daemon and foreground launch forms actually tag their pane against a real tmux server.

### Feature-entry startup window (2.9.0, B5)

Decision D1 = (d) of the optimization pass. The block between `# BEGIN entry window` and `# END entry window` in `user-setup.sh`, right after `_sandy_start_entries`, implements it. The window runs **alongside the agent**: every entry is still watched for about 5 s (49 checks 0.1 s apart, about 4.9 s, starting when the window does, not at the entry's own exec), but they start after the panes exist instead of before them, so an interactive launch no longer waits 5s for its first pane and `--start` reports a session whose agent has already been booting for those 5s. The result is a **verdict file**, `$HOME/.sandy-entry-window` (`/home/sandy`, the tmpfs home): container-only (the host never writes it), fresh on every container start, always written through `mktemp` + `mv`.

- `pending` — written by `_sandy_ew_begin` before the first `tmux new-session` on every interactive or daemon launch (gated exactly like `_sandy_start_entries`; headless and `--remote` write none), with or without entries. If the write fails, user-setup refuses (`sandy_err`, `exit 1`) before tmux, so a session never exists without the file.
- `passed` — the window ended with no non-zero first exit. Final.
- `failed<TAB>label<TAB>rc<TAB>message` — written only **after** teardown has finished, so `failed` also means the agents are gone and `docker rm -f` is safe.

**Teardown** (`_sandy_ew_teardown`, run in the container with the agent's uid): `kill -TERM -- -<pid>` on each pane's process group (`tmux list-panes -a -F '#{pane_pid}'`; a pane is a session leader), poll up to 3s until the groups are empty, then `tmux kill-server` (SIGHUP to what is left, such as the exit pause). Once teardown begins the window ignores `TERM`, so it always completes.

**`_sandy_hold_session`** replaces the three launch tails (single-agent daemon and foreground, combo; in a combo it runs after the last `split-window` and `select-pane`, so a teardown never races pane creation). Daemon: it runs the window in the foreground and then `exec tail -f /dev/null`; after a failure it prints the message (to `docker logs`) and **keeps idling** rather than exiting, so `--restart unless-stopped` cannot restart it, lose the tmpfs verdict and report a crash loop. The idle is bounded: a supervisor removes the container within about a second (below), and one still alive after `_SANDY_EW_IDLE_S` (60s) has no supervisor (it came back after a host reboot or a docker restart), so it prints why and exits `1`, and the restart policy retries the launch as it did before 2.9.0. The container cannot see whether a supervisor exists (its pid is a host-side label); the supervisor's removal of the container is the acknowledgement. Foreground: it starts the window as a background watcher (`set +e; trap - ERR`, stdout/stderr to `$HOME/.sandy-entry-window.log`, never to the tty tmux owns), runs `tmux attach -t sandy`, then sends the watcher `TERM` and waits for it. A watcher still in its window exits (the user detached, or the agent exited): the launch returns `tmux attach`'s own status, as before 2.9.0. A watcher already tearing down ignores the `TERM`, and the hold waits for `failed`. On `failed` it prints the message once, on the ordinary terminal after tmux has exited, and exits `1`; host `sandy` exits `1` with the `docker run` status.

**Named Claude sessions** (`SANDY_CLAUDE_SESSIONS_ACTIVE=1`) run the window **blocking**, before `_sandy_claude_sessions_up`, so a failing entry never interrupts their resume prompts and jobs; the verdict is `passed` before `new-session`, and these launches save nothing. A failure there behaves as above (daemon idles; foreground exits `1`). With antigravity in a daemon combo that window is called with `_SANDY_EW_EARLY=1` (read once): it settles the entries and leaves the verdict `pending`, and `_sandy_hold_session`'s full call finishes it once the panes exist (below).

**Antigravity readiness (2.13.0, #611).** Under `SANDY_DAEMON=1` (`--start`, `--provision`, a combo under them, a reboot-restarted daemon) with antigravity among the agents and not the `--login` session (`_sandy_agy_ready_owed`), the window does not write `passed` until every pane tagged `@sandy_pane_agent=antigravity` shows agy's prompt (`_sandy_agy_ready_wait`, container side, inside `# BEGIN entry window`). It lists the panes (`tmux list-panes -s -t sandy`) and reads each unready one with `tmux capture-pane -p -t <id>`, every 0.5 s for up to `_SANDY_AGY_READY_S` (90 s; the prompt measured at 0.2 s), each read bounded by `timeout -k 1 3` when present. A capture is classified by `_sandy_agy_classify` against the screen table (`# BEGIN agy screens`; NAME|KIND|ERE, matched with `grep -E` on each line, trailing blanks and `\r` removed): `ready` `^\? for shortcuts( |$)`; blocking `signin` (`^ *(Select login method:|No authentication methods available\.)`), `settings-error` (`Settings Error$`), `trust` (`^Do you trust the contents of this project\?$`), `colour` (`^Choose your color scheme:`) and `tos` (`^Terms of Service & Data Use$`). **The row whose match is on the lowest line of the capture decides** (the text of an answered dialog stays on screen above the prompt; on a tie a blocking row beats ready, and among blocking rows the first in table order wins). No match: `blocking:exited` when the last non-empty line starts `[sandy] Antigravity CLI exited`, else `wait` (agy's transient "Signing in..." screen is `wait`). Results: every antigravity pane ready: `passed`. The same `blocking:<name>` for one pane in 4 consecutive known polls, or no antigravity pane at all for 4 polls (`gone`): teardown (as for an entry), then `failed<TAB>agent:antigravity<TAB>0<TAB><message>` naming the screen and the fix (`--start` reports it as `An agent did not reach its prompt during the startup window: ...` and exits `6`, via the supervisor's `.fatal` marker like an entry failure). At the deadline: `failed` with the last known screen (`wait` reads "a screen sandy does not recognise"), unless the last polls were all unknown. **A read that times out (124/137) or fails is unknown** (#255): never ready and never a reason to tear down; the verdict stays `pending`, the container keeps running, and the `--start` client ends with `8` on its own probes. A terminal foreground pane has a person and is not guarded. ADC mode with a valid credential was not measured (an onboarding screen of its own would fail closed here, and the user answers it once on a terminal).

**`--start` readiness** reads the verdict with one `docker exec` (`_sandy_ew_probe`; the script is `_SANDY_EW_PROBE_SH`, host block `# BEGIN entry window host`): a `failed` verdict is printed whether or not the session exists (teardown removes the session before `failed` is written); anything else only while `tmux has-session -t sandy` succeeds, with an absent file read as `none`. `_sandy_ew_classify`: ready = the session exists and the verdict is `passed` or `none` (`none` is a pre-B5 image, whose window ran before the session, so the session alone still means ready); `pending` (or no session yet) keeps polling; `failed` is fatal, exit `6`. Within each poll the supervisor's `.fatal` marker is checked first, then the probe. **Supervisor:** after `docker run -d` and before its 30s watch loop, `_sandy_ew_supervise` runs the same probe every 0.25s, for at most 120s and only while the container runs; on `failed` it prints the message to the daemon log (which the client tails), calls `_sandy_daemon_fatal` and exits `1`, and its EXIT trap's `cleanup` removes the container. So teardown and exit `6` do not depend on a live client; the 30s "session gone twice" loop stays the backstop. `passed` is terminal and nothing after it in the window path tears down, so `--start` never reports `0` for a session the window will kill; an entry that dies after the window is a runtime loop, as before. **A second `--start`** that finds a running daemon container for the workspace (the D6 "already running" check) applies the same probe and classifier instead of `has-session` alone: ready → `0` ("already running"); fatal with a live supervisor (the container's `sandy.daemon_pid` passes `kill -0`) → `6` with the message (that supervisor removes the container; nothing is reaped here); fatal with **no** live supervisor (a container brought back by a reboot or docker restart, which would otherwise cycle failed window → 60s idle → exit → restart, answering every `--start` with `6`) → a warning naming it, the existing reap (`--stop`), and a fresh start; pending → keep polling every 1s within the client's 600s budget, then `8`; no session for 5 polls → the existing zombie reap and a fresh start. The agent can forge the file (same uid): it is a report, like `.sandy-sessions.tsv`, deciding an exit code and never what runs. The probe reads the file only when it is a regular file (`[ -f ] && [ ! -p ]`), at most 4096 bytes (`head -c 4096`, then its first line); any other thing at that path reads as `malformed`, and an unrecognised, empty or malformed verdict classifies as `wait`, never ready, so a FIFO or other non-file already in place at that path reads as `malformed` (the container side reads it the same way, `_sandy_ew_line`). The agent owns the file and runs as the probe's uid, so it can still stall a read (swapping the path to a FIFO between the test and the read, holding a file lease) or the `tmux has-session` in the probe (stopping the tmux server); since #548 both are bounded, see "Bounded host probes" below. Its message is therefore printed only after it is reduced to printable ASCII (`LC_ALL=C tr -c '\040-\176' '?'`: deleting only C0 and DEL would pass the UTF-8 C1 controls U+009B CSI and U+009D OSC), and only as a `printf %s` argument (before #547, `error`/`info` were `echo -e` and would have turned a literal `\033` back into ESC; since then they print the message with `%s` too); the container prints it through `sandy_err`, which is `printf %s` too.

**Bounded host probes (#548, 2.10.1).** Every host-side `docker exec` probe runs through `_sandy_exec_bounded SECS CMD...` (block `# BEGIN bounded exec`): CMD runs in the background with stdin `/dev/null`, stdout to a `mktemp -d` file and stderr discarded (the helper's own warnings still reach the caller's stderr, so call sites carry no `2>/dev/null`); `_sandy_exec_bounded_capture` is the same but leaves the output in `_SANDY_EB_OUT`, so a caller can keep both output and status without a `$( )` subshell; a watcher subshell sleeps SECS on `command -p sleep` (the system sleep, so a PATH stub cannot fire it early), then sends CMD `TERM` and, one second later, `KILL`. The helper returns CMD's status and replays its stdout, or returns **124** and replays nothing when the bound was hit. A `mktemp` failure returns **125** without running CMD, warning once per shell on stderr with the `TMPDIR` it tried. When CMD ends first, the watcher and its sleeps are stopped with `KILL` (on the timeout path the first sleep has already ended and its pid is not signalled), never `TERM`: a bash subshell signalled just after its fork runs the parent's traps, which in the supervisor is `cleanup()`. bash 3.2-safe: no GNU `timeout`, no `wait -n`, no `setsid`. Killing the docker client does not stop the process docker started in the container, so the container side has its own bound: `_sandy_tmux_probe SECS C ARGS...` runs `docker exec -u "$(id -u)" C timeout -k 1 <SECS-2> tmux ARGS...`, and the probe scripts run their reads and `tmux` under `timeout -k 1 N` when `timeout` exists. `_sandy_probe_unknown` treats 124, 137 (container-side `KILL`), 125 (no temp dir) and 126/127 (docker could not run `timeout`; tmux answers a missing session with `1`) as **unknown, never "ready" and never "no session"**; `_sandy_probe_unknown_why` names the cause for warnings. Sites, bounds and the policy for a timeout:

| Site | Bound | A timeout means |
|---|---|---|
| `--print-state` `attached_clients` | 5 s | `null` (unknown) |
| `--gc` / `orphaned_containers` liveness | 5 s per probe | kept, never reaped; `--gc` (reap mode) warns on stderr naming the container and the cause, once per run (the reaper's re-probe is quiet); the `--print-state` count is silent |
| `--start` readiness, D6 "already running", supervisor window poll (`_sandy_ew_poll`) | 8 s host; 2 s read, 3 s `has-session` in the container | `_sandy_ew_poll` (run in the calling shell, not `$( )`) sets `_SANDY_EW_OUT=probe-unknown` and `_SANDY_EW_WHY` to the status: the container script's `probe-timeout`, any unknown status, or status `0` with no output (the script always prints on `0`, so that is a failed write, never "no session"); classified `wait`; never counted as "no session", so D6 cannot reap it. A tmux that has not started yet answers `has-session` at once, so a timeout never means "still starting": **three unknown probes in a row** end both the readiness loop and the D6 loop in `8`, with the cause in the message; both **leave the container running** (no teardown, no reap) and say how to end it (`sandy --stop`); `sandy --attach` is suggested only when the cause is not a stalled tmux server (125/126/127/empty), since an attach to a stopped server hangs too; otherwise `8` once the wall-clock budget is spent |
| named-session status (`_sandy_cs_start_check`) | 10 s host; 3 s per read | `pending`; retried (at most 10 polls and 40 s of wall clock, so ~50 s in all), then `9` ("never reported") |
| `--attach` post-detach probe | 5 s | `3` (the session still exists), with a warning |
| `--update-sessions` idle age | 5 s | active (never restarted), with the cause in the skip reason (`active (idle probe: ...)`) |
| bare `sandy` over a daemon container (DEC-B) | 5 s | live: refuses (exit `1`) naming an unresponsive session; never reaps |
| container-side antigravity pane reads (`list-panes -s`, `capture-pane -p`; `timeout -k 1 3`) | 3 s each, 0.5 s poll, 90 s in all (`_SANDY_AGY_READY_S`) | unknown for that poll: the verdict stays `pending`; never ready, never a teardown |
| supervisor watch loop | 5 s | not "gone": resets the gone counter and never tears down, however many in a row; after 4 in a row (about two minutes) one warning per stall, naming the cause; a stopped container still ends the loop |
| `--exec` home lookup | 10 s host; 5 s `getent` | falls back to `/home/sandy` |
| channel relay `list-panes` / `has-session` / `send-keys` | 5 / 5 / 10 s | raw `sandy.N` / keep waiting (30 s wall clock) / the message is reported as not delivered |

The `--start` client's 600 s readiness budget and the D6 budget are wall clock (`SECONDS`), not loop counts, so a slow probe can cost at most its bound. The two interactive execs (`--attach`'s `tmux attach`, `--exec`'s command) are unbounded by design and carry a `# probe-unbounded:` comment, as do the `--exec` description and its `--dry-run` printout, which only print the words. A static ratchet in §255 fails on any non-comment line (backslash continuations joined first) matching `docker[^#]*[[:space:]]exec([[:space:])"']|$)` unless the helper call itself wraps that exec (`_sandy_exec_bounded[_capture] SECS docker … exec`) or the line carries the marker; it catches spellings such as `docker  exec`, `"$DOCKER" exec`, `docker container exec`, `docker --context X exec`, and forms after `command`/`env`/`timeout`, in backticks or braces. It is a heuristic: an exec reached through a variable holding the whole command, an alias or a wrapper function cannot be caught statically. Every message for an unknown probe names its cause (`_sandy_probe_unknown_why`), and no 125/126/127 takes a teardown path. Under `--print-state` the helper's temp-dir warning is suppressed (`_SANDY_EB_QUIET=1`), keeping the zero-bytes-on-stderr stream contract (SPEC_INTROSPECTION.md); an unknown probe still reads as `null` there. `docker ps` / `docker inspect` are not bounded: they talk to dockerd, not to a process in the container, so the agent cannot stall them.

### Named Claude sessions (`.sandy/sessions/`, 2.9.0)

Decided in `decisions/2026-10-12-named-claude-sessions.md`; the facts it rests on were measured against Claude Code 2.1.296 by `test/spike/claude-sessions-spike.sh` (host-run). User-facing description: `docs/guide/agents.md` "Named Claude sessions".

**Files.** Each `$WORK_DIR/.sandy/sessions/<slug>.md` (slug `^[a-z0-9][a-z0-9._-]*$`) declares one long-lived background Claude Code session. Front matter (between two `---` lines) allows exactly `name` (required, `^[A-Za-z0-9][A-Za-z0-9 ._-]*$`, at most 64 characters, unique across files), `session` (a lower-case full session UUID, unique across files) and `receives` (`[cross_session, channels]`, a closed set, each value claimed by at most one file). The body allows exactly the headings `## On create` and `## On resume`, each at most once; `###` and deeper are body text, and only blank lines may precede the first heading. `## On create` is required unless `session:` is set. Section text is trimmed of leading and trailing blank lines. Anything else refuses the launch with `<file>:<line>: <reason>` (`_sandy_sessions_parse`, host-side, pure bash; a symlinked directory or file and any non-`.md` entry refuse too). `.sandy/sessions/` is excluded from `_sandy_context_hash`, so editing a session file never re-prompts the `.sandy/Dockerfile` approval, rebuilds the project image, or enters its build context.

**When they apply** (host block `# BEGIN named claude sessions`, before the cross-session block): claude selected **and** not headless **and** not `--remote` **and** not `--provision` **and** `SANDY_CLAUDE_SESSIONS` (env-only) is not `0`. Otherwise one `info` line names why and nothing changes. When they apply, sandy writes `launch/<id>/sessions/<slug>/{name,receives[,session][,create][,resume][,args][,feature_args]}`, mounts that directory `:ro` at `/opt/sandy/sessions` and forwards `SANDY_CLAUDE_SESSIONS_ACTIVE=1` (always forwarded, as `0` when inactive). `args` is `$SANDBOX_DIR/agent-args.claude.<slug>` after `_sandy_filter_agent_args`. Refusals (exit `1`, `.fatal` marker so `--start` exits `6`): a malformed file; `SANDY_CHANNELS` set with no file claiming `channels`; a selected feature declaring `receives: ["cross_session"]` with no file claiming `cross_session`.

**Routing.** A file claiming `cross_session` resolves the inbound posture to `accept` with `cross_session_inbound_source` `session:<slug>` (below an explicit `SANDY_CROSS_SESSION_INBOUND`, above a feature's declared need), and the `agent_args` of features declaring `receives: ["cross_session"]` are diverted from the shared claude args (`SANDY_AGENT_ARGS_CLAUDE`) to that session's `feature_args` (`_SANDY_FM_AA_DIVERT`; the marker's `agent_args` still records them, since they were passed). `SANDY_CHANNELS` is forwarded in a combo too, and the host Telegram relay does not start, because the pane is agent view. The agent view's pane always reports its exit, `[sandy] Claude Code agent view exited (code: N)`, then waits for Enter, at every `SANDY_VERBOSE` level (#603); other panes report the code only at `SANDY_VERBOSE>=1`.

**Bring-up** (`_sandy_claude_sessions_up` in `user-setup.sh`, after feature entries start and **before** the tmux session exists). For each session, one `claude agents --json --all` lookup (node parses it): the file's `session:` id must be a background job's `sessionId` (else `missing`); otherwise the background jobs whose `name` equals the file's `name` (a job's `sessionId` starts with its short `id`; a copy takes its prompt as its name, so it never matches) decide `resume` (exactly one), `create` (none) or `ambiguous` (several). Then **exactly one** call:

| case | call |
|---|---|
| resume | `claude --bg --resume <full id> [<On resume text>]`, **no flags** |
| create | `claude --bg --name <name> <creation flags> <On create text>` |

A background job's flags are frozen when it is created (`respawnFlags` in `~/.claude/jobs/<id>/state.json`) and reused on every wake; a resume carrying **any** flag, or resuming a job that is already live, makes Claude Code start a copy under a new id (measured), so the resume call carries none and the pane never runs `claude --continue`. Creation flags, in order: `_sandy_claude_base_args` (`--model`, `--teammate-mode`, `--effort`, `--permission-mode bypassPermissions`, the same helper `build_claude_cmd` uses), `SANDY_AGENT_ARGS_CLAUDE`, the session's `args`, its `feature_args`, `--channels <specs>` for the `channels` claimant, and an **inline** `--settings '{"crossSessionInbound":"refuse"}'` for every session that does not claim `cross_session` (inline, so the frozen flags never name a per-launch path; `--settings` outranks userSettings, CROSS_SESSION_INBOUND §9 Q2). After the call sandy polls `agents --json` (2s, up to 60s) until an entry with the job's short `id` has a `pid` (a woken process's own entry carries a transient `sessionId` until it takes a prompt). Output containing `started a copy` is a failure. For a resumed job it compares the creation flags it would pass now with the saved `respawnFlags` (as flag/value pairs, `--name` ignored) and warns on a difference, and warns loudly when a session that does not claim `cross_session` lacks the refuse pin (an adopted session). Results go to `~/.claude/.sandy-sessions.tsv` (host `$SANDBOX_DIR/claude/.sandy-sessions.tsv`): first line `launch<TAB><SANDY_LAUNCH_ID><TAB>done`, then `slug, state (up|ambiguous|missing|failed), session id, name, inbound_pinned (yes|no|receiver|-), drift, reason`. Nothing here fails the container; every pipeline ending in `node` carries its own `|| …` because `user-setup.sh` runs under `set -e` without `pipefail`.

**Pane.** `_sandy_build_agent_cmd claude` returns `build_claude_agents_cmd` when `SANDY_CLAUDE_SESSIONS_ACTIVE=1` and not headless: `claude agents` with `--model`, `--effort` and (for `bypassPermissions`) `--dangerously-skip-permissions`, plus any `--mcp-config`/`--add-dir` pairs from the operator args, so a session dispatched from the view by hand matches. Other agents' panes are unchanged.

**Readiness.** After `tmux has-session` succeeds, `--start` runs `_sandy_cs_start_check`: a bounded `docker exec` (10 s; a timeout reads as `pending`) reads the status file and trusts it only when its first line carries **this** container's `SANDY_LAUNCH_ID` (at most 10 polls and 40 s of wall clock, plus one probe's bound: ~50 s). Any session not `up`, or no status for this launch, prints each failure and exits **`9`**, leaving the container running. The status file is in the agent's own home, so it is a report, not a trust root: it decides an exit code, never what runs.

**Introspection.** The marker carries `claude_sessions` (C.9) and `--print-state` reports `claude_sessions: {declared, status}` per sandbox (SPEC_INTROSPECTION). Guarded by `run-tests.sh` §204, every check mutation-tested.

### Antigravity command (2.13.0, #611)

`build_antigravity_cmd` (container side, the one place the agy command line is made for every shape: foreground pane, `--start` daemon pane, each combo pane, headless) builds, in this order: `agy`; `--dangerously-skip-permissions` while `SANDY_SKIP_PERMISSIONS` is `true` (the default; agy's bypass, so `false` passes no flag); `--model <ANTIGRAVITY_MODEL>` when set; `--effort <level>` when `SANDY_EFFORT` is set; `--continue` (interactive only, below); then every token of the agent args (`SANDY_AGENT_ARGS_ANTIGRAVITY`, feature then operator) and of the command line, through `_sandy_translate_args antigravity`, which passes every token through (`-p`, `-c`, `--resume` are agy's own flags). Every interpolated value is `printf %q`-quoted at the sink, so a model name with a space, quote, `;`, `$(...)` or newline is one argv element.

| Form | Command |
|---|---|
| `SANDY_LOGIN_AGENT=antigravity` | the sign-in pane (E.13b), unchanged |
| interactive (terminal, `--start`, combo pane) | `agy [bypass] [--model m] [--effort e] [--continue] <args>`, then the usual exit pause; an `agent_wrapper` prefixes it |
| headless (`-p`, `--print` or `--prompt` among the args) | the same flags and the prompt intact, no `--continue`, no wrapper, then a trailer that keeps agy's exit code |

- **Continue.** `--continue` is added only for an interactive run, when `SANDY_NEW_SESSION` is not `true`, no user conversation flag (`-c`, `--continue`, `-r`, `--resume`, `--conversation`, with or without `=`) is among the args, and the sandbox already holds an agy conversation: a regular, non-symlink `~/.gemini/antigravity-cli/conversations/*.db`. A user conversation flag suppresses sandy's; `--resume` is passed to agy verbatim; agy's `--resume` is an alias of `--conversation` and needs a conversation id (`sandy --resume <id>`; `agy conversations list` shows them); a bare `--resume` makes agy exit 2 (measured on 1.5.27).
- **Duplicates.** The user's `--model`, `--effort` or `--dangerously-skip-permissions` (in the args or the agent args) wins over sandy's: sandy omits its own, with a stderr note for the model and the effort. The bypass is never emitted twice.
- **Model.** `ANTIGRAVITY_MODEL` is a passive key whose value may not start with `-`: a launch refuses it (`Invalid ANTIGRAVITY_MODEL`, exit 1, `.fatal` under the supervisor), and the builder omits it with a warning if one arrives anyway. `SANDY_MODEL` is Claude's key and is never a fallback: with antigravity and no claude, `SANDY_MODEL` set and `ANTIGRAVITY_MODEL` unset, the launch prints one info line.
- **Effort.** `SANDY_EFFORT` applies to antigravity (B.10): each level maps to its exact `--effort` namesake. A value outside `low|medium|high|xhigh|max` passes no flag and warns on stderr.
- **Headless trailer.** `; _sandy_agy_rc=$?`, a stderr `NOTE` when agy exits 0 without the permission bypass in force (agy denies an action that needs approval without failing in a one-shot run, so exit 0 does not mean every action ran; it is unconditional because sandy cannot tell a quiet denial from success), a one-line stderr hint when agy exits 3 (an API or model error), then `exit "$_sandy_agy_rc"`. agy's exit code is the run's. Nothing is printed on stdout.
- **Image check.** Both agy images fail the build when `agy --help` does not list every flag of `_SANDY_AGY_REQUIRED_FLAGS` (§5 "Phase 2 (alt): Antigravity Image", §17).
- **Readiness (2.13.0, #611).** Sandy seeds agy's first-run screens (§4 "Antigravity first-run seeds"), and a daemon antigravity pane must reach agy's prompt before the session is reported ready ("Antigravity readiness" below), so a `--start` session never comes up parked on a screen.

### Codex Headless Translation (`SANDY_AGENT=codex`)

`build_codex_cmd()` inspects the positional args for `-p`/`--print`/`--prompt`. If present, it emits `codex exec --sandbox danger-full-access --skip-git-repo-check <prompt>` (interactive becomes headless); otherwise `codex --sandbox danger-full-access --ask-for-approval never` (TUI; the approval flag only while `SANDY_SKIP_PERMISSIONS=true`, the default — see below). `--skip-git-repo-check` is required because codex 0.139+ refuses `exec` outside a trusted directory / git repo ("Not inside a trusted directory and --skip-git-repo-check was not specified"); sandy provides the outer isolation, so the gate is redundant and would break headless runs from non-git workspaces. Interactive mode omits the flag — the `[projects."…"] trust_level = "trusted"` entry in `config.toml` covers the TUI path. The sandy `-p`/`--print`/`--prompt` flags are dropped and the remaining arg is passed as the positional prompt, because `codex exec` takes the prompt as a positional argument, not a flag. `--continue`/`-c` is silently dropped (codex has `codex resume` but no headless `--continue` equivalent — matches the gemini behavior). Only the `-c` token is dropped, not the argument after it: since `-c` is also codex's own config flag, an operator `-c key=value` (in `SANDY_AGENT_ARGS` or on the command line) reaches codex as a bare positional `key=value`, which codex takes as a prompt. Use the long form `--config key=value`, which passes through unchanged.

**Interactive resume (#427).** The interactive branch mirrors `build_claude_cmd`'s auto-continue. `_sandy_codex_resume_mode` picks the head of the command:

| condition (first match wins) | command head |
|---|---|
| `SANDY_LOGIN_AGENT=codex` (a `--login` session, E.13b) | `codex login --device-auth` — the whole pane, then a pause |
| `--resume` among the args | `codex resume --sandbox danger-full-access --ask-for-approval never` (codex's own picker) |
| `SANDY_NEW_SESSION=true` (`sandy --new`) | `codex --sandbox danger-full-access --ask-for-approval never` |
| an interactive session exists for this workspace | `codex resume --last --sandbox danger-full-access --ask-for-approval never` |
| otherwise | `codex --sandbox danger-full-access --ask-for-approval never` |

`codex resume` accepts the same `-m`/`-c`/`-s` options as the bare TUI, so `--model` and `-c model_reasoning_effort=…` follow unchanged. **Session detection** (`_sandy_codex_has_session`, container-side, so it reads the sandbox's own codex home): codex-cli 0.160.0 writes each session to `$CODEX_HOME/sessions/YYYY/MM/DD/rollout-<ts>-<uuid>.jsonl`, whose first line is a `session_meta` record carrying `"cwd"` and `"source"`. A session counts when that first line names `"cwd":"<the workspace>"` exactly (closing quote included, so `w-other` and `w/sub` do not match `w`) and its source is not `exec`. That is the set `codex resume --last` itself considers: by default it filters by cwd and skips non-interactive sessions. The pane's cwd is `$WORKSPACE`, so that is what codex records. `state_5.sqlite` is not evidence — codex creates it on first start with no session. Headless `codex exec` is never resumed. Guarded by `run-tests.sh §193`, which runs the built command against a stub `codex` and asserts the argv it received.

For antigravity (2.13.0), `SANDY_LOGIN_AGENT=antigravity` makes `build_antigravity_cmd` print the whole pane: a one-line instruction, `agy`, a report of whether the sign-in was saved, then a pause. Any other antigravity pane is the agent command ("Antigravity command" below).

`codex exec` uses only exit codes 0 (success) and 1 (failure). Sandy does not attempt to emulate Claude's richer exit-code semantics (no tool-denied, no context-exhausted signals) for codex. `--sandbox danger-full-access` on the CLI is belt-and-suspenders alongside the `sandbox_mode` in `config.toml`; do not remove either.

**Approval policy (2.8.1).** Codex full access is two settings, the sandbox mode and the approval policy. With only the sandbox mode, codex keeps its default `on-request` policy and the model still stops to ask before commands. So every interactive form above carries `--ask-for-approval never` while `SANDY_SKIP_PERMISSIONS=true` (the default), matching claude's `bypassPermissions` and gemini's `--yolo`; `SANDY_SKIP_PERMISSIONS=false` omits it and codex keeps its own prompts. `codex exec` has no such flag and never prompts, so headless carries none (verified against codex-cli 0.162.1). It is a CLI flag rather than a `config.toml` line, so toggling `SANDY_SKIP_PERMISSIONS` takes effect at the next launch with nothing to repair. Guarded by §203.

**No app-server daemon (2.9.0, #457).** codex-cli 0.163.0 runs the interactive TUI and `codex resume` through a shared background "app-server daemon" by default. On first use it copies its whole package (about 460 MB) into `~/.codex/packages/app-server-daemon/releases/<version>-<triple>/`, points an absolute `current` symlink at it, and starts the daemon plus an updater that can replace that copy from the network. When the copy is incomplete codex refuses to start (`daemon executable not found at …/current/bin/codex; repair the existing installation`). That does not fit the sandbox: the image is the only source of the agent binary, `~/.codex` is persistent and agent-writable, and a pane should leave no long-lived process behind. So every interactive form in the table above also carries `--no-daemon`, appended after the approval flag, when the installed codex lists `--no-daemon` in its `codex --help` (probed when the pane command is built, because an older codex refuses an unknown flag). It is omitted when the args already carry `--no-daemon` (codex rejects a second one) or `--remote`/`--remote=…` (codex refuses the two together). `codex exec` has no such flag, so headless carries none, and a `--login` session is untouched. Cost: `codex agents`, which needs the shared server, is unavailable from sandy's pane. A `codex/packages/app-server-daemon/` left by an earlier launch is never removed by sandy (the agent home's contents belong to their writer); delete it on the host to reclaim the space. Guarded by §206.

### Remote Control Mode

With `--remote`: no tmux wrapper, launches `claude remote-control --name "sandy: <PROJECT_NAME>"`. Browser/phone can connect to control the session.

**Only supported with `SANDY_AGENT=claude`.** Gemini CLI has no native WebSocket/daemon mode, codex's `mcp-server`/`app-server` modes don't map cleanly to Claude's session-based `--remote` contract, and OpenCode has no equivalent yet; `--remote` with any other value — `gemini`, `codex`, `opencode`, or any multi-agent combo — exits with an error. Tracked as a future enhancement pending upstream support.

### Terminal Notifications

Sandy passes through OSC escape sequences (9/99/777) from Claude Code to the outer terminal. When running inside cmux (detected via `CMUX_WORKSPACE_ID`), sandy auto-installs a notification hook that emits OSC 777 sequences.

Host-side hooks (`~/.claude/hooks/`) are mounted read-only into the container. Host hooks take precedence over auto-setup.

---

## 13. Workspace Path Mapping

The workspace is mounted inside the container at a path that mirrors the host's `$HOME`-relative location:

```
If host path starts with $HOME:
    container path = /home/sandy/<relative-to-HOME>
Else:
    container path = host path (fallback for paths outside $HOME)
```

For example, `~/dev/sandy` on the host becomes `/home/sandy/dev/sandy` inside the container. This preserves the relative path relationship needed for git submodules.

### Git Submodule Support

When `.git` is a file (a submodule checkout, a linked worktree, a `--separate-git-dir`), sandy:
1. Reads the gitdir path from the `.git` file, as git reads it (2.12.0: the content after `gitdir: `, trailing newlines and carriage returns removed; before, every whitespace character was deleted, so a submodule whose name holds a space was refused). A file without the `gitdir: ` prefix, or holding a NUL byte (git trims the whole file and only then stops at the NUL, a path a shell string cannot hold), names nothing: a warning, and no gitdir mount
2. Refuses it unless it is a git directory (`HEAD`, `objects/`, `refs/`) or (2.12.0, #582) a linked worktree's admin directory, which stands for its common dir from here on
3. Outside the workspace, mounts it with no prompt only when it is this workspace's submodule gitdir or the common dir of this workspace's linked worktree, and otherwise only after a one-time approval naming it (2.12.0, #598; E.8)
4. Computes container paths using the same `$HOME`-relative mapping, and mounts the gitdir read-write (its `config`, `hooks/`, `info/`, `commondir` and `config.worktree` `:ro`), preserving the relative relationship

---

## 14. Environment Detection

On every session start, `user-setup.sh` checks the workspace:

### `.python-version`

If present, auto-installs the specified Python version via `uv python install` (idempotent, persists in sandbox's `uv/` directory).

### Broken `.venv`

Only when the workspace `.venv` overlay is **not** active (`SANDY_VENV_OVERLAY=0`, or the overlay was not applied; with the default overlay this branch is never reached, see E.7a): if `.venv/bin/python` is a broken symlink (host/container Python mismatch), sandy prints the link target and two fixes (set `SANDY_VENV_OVERLAY=1`, or recreate inside sandy with `rm -rf .venv && uv venv && uv pip install -e .`). It installs nothing and changes nothing.

### Foreign Native Modules

Scans `node_modules/` for `.node` files. If they're not ELF binaries (e.g., Mach-O from macOS host), warns with `npm rebuild` as the fix.

### Orphaned pip user-site

`PYTHONUSERBASE` (the persistent `pip/` sandbox mount, `~/.pip-packages`) stores `pip install --user` packages under `lib/python3.<minor>/site-packages`. A base-image system-Python bump (e.g. 3.11 → 3.13 with the trixie move) leaves an older `lib/python3.<minor>/` tree on disk but invisible to the new interpreter. Warn-only: for each `lib/python3.*` dir under `$PYTHONUSERBASE` whose minor version doesn't match the running `python3`'s, prints the stale path and a reinstall/`rm -rf` pointer. Never fails the session.

### Git LFS

If workspace is a git repo and `.gitattributes` contains `filter=lfs` (checked up to 3 levels deep), runs `git lfs install` (idempotent).

---

## 15. Plugin Marketplace Management

### Configured Marketplaces

Sandy configures three plugin marketplaces in `settings.json` via `extraKnownMarketplaces`:

| Name | Source |
|---|---|
| `claude-plugins-official` | `{ source: "github", repo: "anthropics/claude-plugins-official" }` |
| `sandy-plugins` | `{ source: "github", repo: "rappdw/sandy-plugins" }` |

The marketplace entries are merged into `$SANDBOX_DIR/claude/settings.json` host-side on every launch, next to the other sandy defaults (see §4 Seeding and §C.2). The merge happens before the container launches — as of 0.11.3 the settings file is rw inside the container (the pre-0.11.3 `:ro` sidecar broke `/plugin install`), so the marketplace merge could in principle live in `user-setup.sh`, but keeping it host-side avoids duplicating the node/jq/fallback triple across entrypoints.

### Deprecated Marketplace Removal

The `thinkkit`, `ait`, and `pka-skills` marketplaces are automatically removed on startup if present (same host-side merge block).

### Refresh Logic

- Marketplace catalogs refreshed daily (24-hour cache via `~/.claude/plugins/.marketplace_updated` timestamp)
- Force refresh when channels are configured (channel plugins may need installing)
- Runs `claude plugin marketplace update` for each marketplace

### Built-in Slash Commands (synthkit)

If synthkit is installed, `user-setup.sh` creates four slash commands in `~/.claude/commands/` (Claude, Markdown), `~/.gemini/commands/` (Gemini, TOML), and/or `~/.codex/skills/<name>/SKILL.md` (Codex, Markdown with YAML frontmatter). OpenCode does not yet have synthkit auto-discovery in v0.13 — `md2pdf`/`md2doc`/`md2html`/`md2email` are still on `PATH` inside the `sandy-opencode` image, but no commands or skill files are created for OpenCode automatically.
- `/md2pdf` — Convert markdown to PDF
- `/md2doc` — Convert markdown to Word (.docx)
- `/md2html` — Convert markdown to HTML
- `/md2email` — Convert markdown to email HTML (clipboard)

For Gemini, the TOML files use `description` and `prompt` fields; the prompt embeds `!{md2pdf {{args}}}` shell execution and `{{args}}` argument substitution per Gemini's command format.

For Codex, skills are drop-in directories: `~/.codex/skills/<name>/SKILL.md`. The file **requires YAML frontmatter** with `name` and `description` keys delimited by `---`, followed by the skill body. Sandy writes one directory per tool (`md2pdf/`, `md2doc/`, `md2html/`, `md2email/`). Codex discovers these on launch and exposes them via `/skills`.

### Gemini Extensions (`SANDY_GEMINI_EXTENSIONS`)

When set, `user-setup.sh` iterates comma-separated URLs/local paths and runs `gemini extensions install <url>` for each, skipping any extension that already exists in `~/.gemini/extensions/`. Extensions persist across sessions via the `gemini/extensions/` sandbox mount.

---

## 16. Channel Integration

Sandy supports Claude Code channels (Telegram, Discord) via two distinct paths:

1. **In-container plugin path** (`SANDY_AGENT=claude` only) — auto-installs the Claude channel plugin from the marketplace and seeds credentials into `~/.claude/channels/`.
2. **Host-side tmux-inject relay** (any other `SANDY_AGENT` value — single `gemini`/`codex` or any multi-agent combo) — agent-agnostic, runs on the host and injects messages into the container's tmux session via `docker exec ... tmux send-keys`.

**Support matrix**:

| Channel | `claude` | `gemini` | `codex` | `opencode` | multi-agent |
|---|---|---|---|---|---|
| Telegram | in-container plugin | host relay | host relay | host relay (untested in v0.13) | host relay |
| Discord | in-container plugin | — | — | — | — |

### In-Container Plugin Setup (Claude)

For each configured channel:
1. Auto-install the channel plugin from the marketplace
2. Create `~/.claude/channels/<channel>/` directory
3. Write `.env` with bot token
4. Write `access.json` with either:
   - `"dmPolicy": "allowlist"` + populated `allowFrom` (if `ALLOWED_SENDERS` set)
   - `"dmPolicy": "pairing"` (if no allowlist, user pairs via `/telegram:access pair <code>`)

### Host-Side Channel Relay (Gemini / Codex / OpenCode / Multi-agent)

`$SANDY_HOME/channel-relay.sh` is a generated bash script that long-polls the Telegram Bot API (`getUpdates`), filters messages by `TELEGRAM_ALLOWED_SENDERS`, and injects them into the container tmux session via:

```
docker exec -u <host-uid> <CONTAINER_NAME> timeout -k 1 8 tmux send-keys -t sandy.<PANE> "<text>" Enter
```

Every exec the relay makes is bounded (`_sandy_tmux_probe`, copied into the script with `declare -f` after its shebang; see "Bounded host probes"). A send that hits its 10 s bound prints a "not delivered" line on the relay's stderr.

`<PANE>` is resolved per message, not taken from `SANDY_CHANNEL_TARGET_PANE` verbatim (#65, 2.4.0). The launcher passes the resolved agent list as `SANDY_CHANNEL_AGENTS` (= `SANDY_AGENT` after alias expansion, in pane-spawn order); the relay maps N to the Nth agent name, then asks the container for `tmux list-panes -t sandy -F '#{pane_index} #{@sandy_pane_agent}'` and targets the pane whose tag carries that name. Raw `sandy.N` is wrong in the 4-agent 2x2 grid, where the last split re-splits pane 0 so `sandy.1` holds the **fourth** agent, `sandy.2` the second and `sandy.3` the third. Agent names are unique within a combo, so the match is unambiguous. When nothing matches (an image predating the tag, or a pre-2.4.0 single-agent session, whose pane was untagged — #378 tags it now) the relay falls back to raw `sandy.N`, where index and spawn order coincide.

The `-u "$(id -u)"` is required: `docker exec` defaults to the image user (root, since sandy sets no `USER`), but the in-container tmux server runs as the gosu-dropped host uid, so its socket lives at `/tmp/tmux-<uid>/`. Without `-u`, root can't see that socket and both `has-session` and `send-keys` silently fail — the host-side relay (gemini/codex/opencode channels) never delivers. (Claude channels use an in-container plugin and are unaffected.)

Launched as a background process before `docker run`, tracked via `CHANNEL_RELAY_PID`, and killed in the cleanup trap. The target pane is `SANDY_CHANNEL_TARGET_PANE=0|1|2|3` — a 0-based position in `SANDY_AGENT` (default `0` = the first agent listed, or the sole pane in single-agent mode), resolved to a pane as above. The launch line names the resolved agent; a value naming no agent in the combo warns.

**Scope**: Telegram only in v0.9.0; Discord via relay is deferred. The relay is stateless — no chat threading, no attachment support, no edit-message reactions. For rich features, use the claude plugin path.

### Multiple Channels

Both Telegram and Discord can be enabled simultaneously with `SANDY_AGENT=claude`:
```
SANDY_CHANNELS=plugin:telegram@claude-plugins-official plugin:discord@claude-plugins-official
```

With any non-`claude` value (single `gemini`/`codex`/`opencode` or any multi-agent combo), only Telegram is currently supported through the relay; `SANDY_CHANNELS=discord` exits with an error.

---

## 17. Auto-Update

### Claude Code Updates

On each launch, sandy checks the installed Claude Code version (cached at `/opt/claude-code/.version`) against the latest release. If an update is available, the Phase 2 image is rebuilt with `--no-cache`. Independently of any release, an agent image is rebuilt when `sandy-base` has been rebuilt since it was built, by whichever agent's launch: its hash includes the base image id (2.9.0, §5 "Build Hash Caching"). Two launches that both find an image stale (or both see a new release) build it once: the second waits for the first and uses its image (2.16.0, #727; §5 "Build Hash Caching"). Inside the container, `DISABLE_AUTOUPDATER=1` prevents Claude Code from attempting self-updates against the read-only filesystem.

### decide-with-me skill updates (2.15.0, #705)

(2.17.0, #746) The `sitrep` skill follows every rule below with `sitrep` for `decide-with-me`, gated on `SANDY_CLAUDE_BRIEF`, through the same functions (see "sitrep skill updates" at the end of this section). Both skills share the one lookup: with both keys on a launch makes one `releases/latest` request.

On each launch whose agent set contains `claude`, with `SANDY_CLAUDE_DECIDE` not `0`, `SANDY_OFFLINE` not `1` and not in the `SANDY_APPROVE_ONLY` pre-pass, sandy makes one lookup on the host: `curl -fsS -o /dev/null --max-time 5 -w '%{redirect_url}' https://github.com/rappdw/thinkkit/releases/latest`. This is github.com's `releases/latest` redirect, not the REST API, so it draws nothing from the API rate limit, and a draft or prerelease is never `latest`. The answer must be `https://github.com/rappdw/thinkkit/releases/tag/<tag>` with a tag matching `^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$`. The same lookup runs for `--build-only`, so `--update-sessions` sees it.

- **Fetch**: when the tag differs from `$SANDY_HOME/decide-with-me/checked`, or no accepted copy is held, sandy fetches `https://raw.githubusercontent.com/rappdw/thinkkit/<tag>/skills/decide-with-me/SKILL.md` (`--max-time 5 --max-filesize 65536`) into a temp file in that directory. Otherwise it makes no second request.
- **Validation**: a regular file (not a link), 1 to 65536 bytes, whose line 1 is exactly `---`, with a later line exactly `---` and a line exactly `name: decide-with-me` between them (no trimming, no CR). A refused file leaves the cache and `checked` untouched, so the next launch retries.
- **Content-only rebuild**: sandy compares the file's sha256 with the held copy. Equal content writes only `checked` and rebuilds nothing, even under a new tag. New content becomes `<sha256>.md`, `current` is rewritten (`<sha256> <tag>`), `checked` follows, every `*.md` except the new one and the previous one is removed, and the Claude image is rebuilt through the usual gate. A build deferred by an unreachable network (#218) keeps the old image and its old label; the new copy waits for the next healthy launch.
- **Failure is never fatal**: every failure (no reply, no release, a bad tag, a fetch error, a refused file, an unusable cache) is one warning that names the cause and says whether sandy keeps the copy from an earlier tag or builds without the skill. The launch and the build go on.
- **Offline and off**: `SANDY_OFFLINE=1` / `--no-update-check` makes no lookup (the held copy is still used); `SANDY_CLAUDE_DECIDE=0` makes no lookup and no install. A launch with no Claude makes no lookup.

### sitrep skill updates (2.17.0, #746)

The lookup is the one above, made once per launch for both skills (`_sandy_tkskill_lookup` is memoised): with both `SANDY_CLAUDE_DECIDE` and `SANDY_CLAUDE_BRIEF` on there is one `releases/latest` request; with one on, one; with both `0`, none. A failed lookup warns once for each enabled skill, each naming what happens to its own copy. The fetch is `https://raw.githubusercontent.com/rappdw/thinkkit/<tag>/skills/sitrep/SKILL.md` (same limits), when the tag differs from `$SANDY_HOME/sitrep/checked` or no accepted copy is held. Validation is the rule above with `name: sitrep`, and in addition a line exactly `## Keeping the file current` after the closing `---` (refused with `it has no line '## Keeping the file current'`). The skills' caches are independent: a refused or changed file of one never touches the other, and the content-only rebuild rule is the same, per skill. `SANDY_CLAUDE_BRIEF=0` makes no `sitrep` request and no install and writes no instruction; `SANDY_OFFLINE=1` / `--no-update-check` make no lookup.
- **Trust**: the file comes from thinkkit's latest release, so a release there reaches every sandbox at its next rebuild without a change in this repository. `SANDY_CLAUDE_DECIDE=0` is the off switch. The text is not run by sandy; it is Claude Code's skill text, like any other the user installs.

### Gemini / Codex Updates

For `SANDY_AGENT=gemini`, `_check_gemini_update` compares the in-image `/opt/gemini-cli/.version` (from `npm list -g`) against the npm registry's latest tag for `@google/gemini-cli`.

For `SANDY_AGENT=codex`, `_check_codex_update` compares the in-image `/opt/codex/.version` against the npm registry's `latest` dist-tag for `@openai/codex` (`https://registry.npmjs.org/@openai/codex/latest`), which carries stable releases only; codex's many prereleases go to the `alpha` tag. Before 2.8.0 it asked GitHub's `releases/latest`, which announces a release several minutes before npm serves it; in that window every launch saw an update, rebuilt `--no-cache`, reinstalled the old version from npm, and did it again. On parse failure the check returns no-update (stale but working).

### Agent install verification (2.8.0)

Every agent's install step fails the image build unless the agent reports a version (`<agent> --version`, or `npm list` for gemini-cli), and that version is written to `/opt/<agent>/.version`. The probes used to end in `|| true`, so an agent that installed but could not run shipped in a "successful" image. That happened on 2026-10-07: npm served `@openai/codex@0.161.0` about two minutes before its `linux-arm64` binary package (and twelve before `linux-x64`), npm silently skipped the missing optional dependency, and the codex pane failed with `Missing optional dependency @openai/codex-linux-arm64`. With the probe required, a rebuild during such a window fails, and an update-triggered rebuild then continues on the existing image (#218 Layer 2) and retries at the first launch 30 minutes later (the failed-rebuild backoff, §5 "Build Hash Caching"), or at once with `--rebuild`. A first-ever build in that window fails the launch instead of shipping a broken agent.

An image built before this can still carry an empty version file, and an empty version never compared as older, so no launch rebuilt it. Each `_check_<agent>_update` (claude, gemini, codex, opencode, and since 2.13.0 antigravity) now treats an empty version file as needing a rebuild (`_sandy_agent_version_empty`). Empty means `cat` succeeded with no output **and** `test -s` confirms the file is empty; a probe that fails (no docker, no file) is unknown and never forces a rebuild. Since a successful build can no longer write an empty file, this cannot loop. Guarded by §201.

**agy flag check (2.13.0, #611).** agy follows Google's manifest, so a release can drop or rename a flag sandy passes. The agy image's flag-check `RUN` (§5 "Phase 2 (alt): Antigravity Image") makes that a failed build; as for any failed agent build, an existing image is kept with a warning and the 30-minute backoff, and a first build fails the launch.

### Antigravity CLI Updates (2.13.0, #611)

For a launch whose agent set contains `antigravity`, `_check_antigravity_update` compares the in-image `/opt/antigravity/.version` with the `version` in Google's release manifest for the host's architecture (`uname -m`: `x86_64`/`amd64` read `linux_amd64.json`, `arm64`/`aarch64` read `linux_arm64.json`, anything else asks nothing). It is what the image build installs from (§5), and it runs with the other update checks, so `SANDY_OFFLINE=1` and `--no-update-check` skip it. Same contract as the others:

- an empty version file rebuilds the image, with a warning (`_sandy_agent_version_empty`);
- a manifest naming a newer `X.Y.Z` prints `Antigravity CLI update available: <installed> → <latest>`, appends `antigravity@<latest>` to the failed-rebuild target and sets `NEEDS_BUILD`; the rebuild then goes through `_sandy_build_allowed`;
- an unreachable manifest, or one whose version is not a plain `X.Y.Z`, is no answer: nothing changes (the image is stale but working), and manifest bytes never reach the terminal or the backoff key.

The two manifest reads (host, for freshness; build, for the bytes) can disagree only when Google publishes between them; the build then installs the newer release and `.version` records what was installed. Guarded by run-tests §277.

### Sandy Self-Update

`sandy --upgrade` replaces the local copy with the latest **release** (2.8.0): it looks up `releases/latest` (`_sandy_latest_release_tag`, matching GitHub's pretty-printed JSON in bash) and downloads `raw.githubusercontent.com/rappdw/sandy/<tag>/sandy`, refusing a file whose `SANDY_VERSION` is not the tag. Both it and `install.sh` first refuse a `SANDY_VERSION` that is not a version string (`X.Y.Z`, `X.Y.Z-rcN`, `X.Y.Z-dev`, `X.Y.Z-rcN-dev`: `_SANDY_VERSION_RE`, one line kept byte-identical in both files) without printing it, since the value comes from the downloaded file and is otherwise printed (#547). A dev or rc build newer than that release is left alone, with the two commands that would move it, unless `SANDY_CHANNEL=release` is set. `SANDY_CHANNEL=dev` instead resolves `main`'s head sha (`_sandy_main_commit`, the API's `application/vnd.github.sha` media type), skips the download if that is the running commit, and otherwise installs `raw.githubusercontent.com/rappdw/sandy/<sha>/sandy` with `SANDY_COMMIT` set to the short sha. A failed lookup exits `1`; nothing falls back to `main`. `install.sh` does the same with the same `SANDY_CHANNEL`, plus `SANDY_URL=<url>` to install exactly one file and `LOCAL_INSTALL` for a checkout. The update check (`sandy_check_update`) uses the same release lookup.

---

## 18. Security Model

### Container Hardening

| Control | Setting |
|---|---|
| Root filesystem | `--read-only` |
| User | Non-root (`sandy`, mapped to host UID) |
| Privilege escalation | `--security-opt no-new-privileges:true` |
| Capabilities | `--cap-drop ALL`, add back only SETUID, SETGID, CHOWN, DAC_OVERRIDE, FOWNER, KILL |
| Process limit | `--pids-limit <SANDY_PIDS_LIMIT>`, default 4096 (counts threads; 512 before #603) |
| Init / zombie reaping | `--init` (2.5.0, #392): Docker's `docker-init` is PID 1, reaps orphaned processes and forwards signals. Without it an orphan became a permanent zombie holding one of the `--pids-limit` slots |
| Network | Per-instance isolated bridge, LAN blocked |
| Tmpfs | `/tmp` (1GB), `/home/sandy` (2GB) |

### Threat Mitigations

| Threat | Mitigation |
|---|---|
| File access outside workspace | Read-only root, bind-mount only workspace |
| LAN/internal network access | Egress proxy on an `--internal` network (default, both platforms); legacy iptables DROP rules when the proxy is off (`SANDY_EGRESS_PROXY=0`, Linux only — macOS has no isolation with the proxy off) |
| Shell config injection | `.bashrc`, `.zshrc`, etc. mounted read-only |
| Git hook injection | `.git/hooks/` mounted read-only |
| IDE config tampering | `.vscode/`, `.idea/` mounted read-only |
| Plugin state pollution of host | Sandbox overlay for `.claude/plugins/`; sandbox-local `settings.json` (host copy never written; `enabledPlugins` preserved per-sandbox since 0.11.3) |
| Symlink escape | Pre-launch scan with interactive prompt |
| OAuth token leakage | Ephemeral credentials, explicit env var blocking |
| Fork bomb | PID limit of 512 |
| Privilege escalation | `no-new-privileges`, capability dropping |

### Not Mitigated

- **DNS/outbound exfiltration**: In the default permissive mode (`SANDY_EGRESS=permissive`), public internet is intentionally available — exfil to arbitrary public hosts is not blocked. Strict mode (`SANDY_EGRESS=strict`) narrows egress to the default allowlist + `SANDY_ALLOW_HOSTS` (domain filtering), but does not stop exfil to an *allowlisted* host (host-relay broker is POST_1.0).
- **Data exfiltration via workspace files**: Workspace is read-write (by design).

---

## 19. Test Suite

**Location**: `test/run-tests.sh` (numbered sections `§N`, stable for incident references; `bash test/run-tests.sh --list` shows the groups) plus `test/run-integration-tests.sh` (headless end-to-end, needs Docker + API keys) and `proxy/*_test.go` (Go unit tests, run by §58)
**Prerequisites**: Docker, sandy images already built (run on the host, not inside sandy)
**Framework**: Custom bash test harness with `check`, `pass`, `fail` helpers

The category list below covers the founding sections and is not exhaustive — later sections are documented next to the features they guard (config tiers §, egress proxy §49–50 and §55–59, sandbox compat floor §51 and §60, OAuth-first auth §52, failure-mode guards §53, multi-agent matrix §54). The regen scripts (`test/regen-config-docs.sh --check`, `test/regen-template.sh --check`) run as part of the suite.

### Test Categories (founding sections)

**Toolchain availability** (8 tests): python3, node, go, rustc, cargo, uv, gcc, git

**Persistent packages** (3 tests): pip, npm -g, go install survive across sessions

**pip behavior** (2 tests): Installs to venv when active, `--user` when not; wrapper script creation

**PATH order** (1 test): `~/.local/bin` is first

**Read-only filesystem** (3 tests): Cannot write to `/usr`, can write to `/tmp` and home

**Dev environment detection** (3 tests): `.python-version` auto-install, broken `.venv` detection, foreign native module warning

**Sandbox isolation** (1 test): Packages don't leak between project sandboxes

**Protected files** (12 tests): Cannot write to `.bashrc`, `.zshrc`, `.git/hooks/`, `.git/config`, `.gitmodules`; sandbox overlays for commands/agents/plugins work correctly

**Git LFS** (2 tests): Available, auto-configured when `.gitattributes` has `filter=lfs`

**UID remapping** (2 tests): Container UID matches host, passwd overlay for non-default UID

**Config parser** (3 tests): Config loaded before SSH setup, doesn't use `source`, uses variable allowlist

**Container naming** (1 test): Name includes sandbox name

**Symlink protection** (3 tests): Detects escaping symlinks, ignores safe internal symlinks, runs before docker

**Terminal notifications** (6 tests): tmux passthrough, host hooks mounted, cmux detection/hook/dedup

**Skill packs** (14 tests): Registration, repo config, Dockerfile generation, build phases, user-setup activation


---

## 20. Installation

### `install.sh` Flow

Host requirement: bash 5 or newer (Appendix D.0): under an older bash sandy re-runs itself under a bash 5 it finds, or exits `1` saying how to install one. `install.sh` does not check it; `sandy --doctor` warns.

1. **Preflight warnings** (non-blocking): Docker installed? Node.js installed? GitHub CLI authenticated?
2. **Create install directory**: Default `~/.local/bin`
3. **Download or copy**: If `LOCAL_INSTALL` env var set, copy local file; otherwise download from GitHub
4. **Bake commit hash**: If installing from a git repo, detect and bake `SANDY_COMMIT` into the script (BSD/GNU sed compatible)
5. **Set executable**: `chmod +x`
6. **PATH check**: Warn if `~/.local/bin` not in PATH, suggest shell-specific config

### First Run

1. Validate Docker installed
2. Generate build files in `$SANDY_HOME/`
3. Build Phase 1 (base) and Phase 2 (Claude Code) images (~15-25 min)
4. Build skill pack images if enabled (~5-10 min additional for Chromium)
5. Create sandbox directory structure and seed from host
6. Create Docker network and apply iptables rules
7. Load credentials
8. Launch container

### Subsequent Runs

1. Check image hashes — skip builds if unchanged (~0 sec)
2. Refresh statsig feature flags from host
3. Create network and iptables rules (~1 sec)
4. Load credentials
5. Launch container (~3-4 sec total startup)

---

## 21. File Inventory

### Repository Files

| File | Lines (at 1.0.0-rc1) | Purpose |
|---|---|---|
| `sandy` | ~6,100 | Main launcher script |
| `install.sh` | ~95 | Installer |
| `doctor.sh` | ~300 | Environment preflight / diagnosis. **Generated** (#124) from the `_sandy_doctor_host()` heredoc in `sandy` — `test/regen-doctor.sh` keeps it in sync; still byte-runnable standalone (`bash doctor.sh` / `curl \| bash`) and, once sandy is installed, invokable as `sandy --doctor` |
| `CLAUDE.md` | ~515 | Claude Code agent guidance |
| `README.md` | ~670 | User documentation |
| `RELEASE_NOTES.md` | ~1360 | **Frozen archive**, v0.6.0–v1.7.0. Not maintained — GitHub Releases is canonical for v1.8.0 onward. |
| `SPECIFICATION.md` | this file | Technical specification |
| `SPEC_INTROSPECTION.md` | — | Introspection JSON stability contract |
| `proxy/` | — | Egress proxy (Go: listeners, policy, DNS, guard + unit tests) |
| `templates/user-setup.sh.tmpl` | — | Shellcheck-lintable mirror of the user-setup heredoc |
| `test/run-tests.sh` | ~4,300 | Pure-script test suite (numbered sections `§N`) |
| `test/run-integration-tests.sh` | ~1,500 | Headless end-to-end suite (needs Docker + keys) |
| `test/fixtures/frozen-sandbox-1.0/` | — | Frozen 1.0 sandbox snapshot (forward-compat guard, §60) |
| `docs/` | — | Roadmap, post-1.0 ideas, testing plan, security docs |
| `examples/gpu/Dockerfile` | 50 | Per-project GPU Dockerfile example |
| `examples/quarto-typst/.sandy/Dockerfile` | 16 | Per-project Quarto+Typst example |
| `analysis/` | — | Security and architecture audit documents |
| `research/` | — | Feature analysis and design sketches |

Line counts are indicative, refreshed at release cuts — not maintained per-commit.

### Runtime-Generated Files (`$SANDY_HOME/`)

| File | Purpose |
|---|---|
| `Dockerfile.base` | Phase 1 base image definition |
| `Dockerfile` | Phase 2 Claude Code image definition |
| `Dockerfile.skills-base` | Phase 2.5a skill pack base definition |
| `Dockerfile.skills` | Phase 2.5b skill pack code definition |
| `entrypoint.sh` | Container root-phase entrypoint |
| `user-setup.sh` | Container user-phase setup script |
| `tmux.conf` | Tmux configuration |
| `passwd` / `group` | UID/GID remapping files (if needed) |
| `.base_build_hash` | Phase 1 content hash |
| `.build_hash` / `.build_hash_<agent>` / `.build_hash_full` | Phase 2 content hash: the agent image's Dockerfile, `entrypoint.sh`, `user-setup.sh`, `tmux.conf`, and the `sandy-base` image id (2.9.0) |
| `.skills_base_build_hash` | Phase 2.5a content hash |
| `.skills_build_hash` | Phase 2.5b content hash |
| `build-locks/` | `0700`. Single-flight image builds (2.16.0, #727; §5 "Build Hash Caching"): `.<key>.lock/` (`owner`: pid, start) while an image builds, `.<key>.built` (one line: pid, lock taken, build finished, start) after its last successful build, transient `.<key>.lock.reap.<pid>`. Private; never removed by sandy |
| `stopped-sessions` | Private record of the sessions the latest `sandy --stop-all` that stopped something stopped: a v1 header, then `<session><TAB><agents><TAB><workspace>` per line; mode `0600`; replaced with `mktemp` + `mv` (2.16.0, #731); `sandy --restore-sessions` removes the line of each session it brought back (#732) |
| `.build_failed[_<agent>\|_full]` | Failed optional agent rebuild record, one line `<epoch> <exit> <image> <build hash> <target>`; holds the same rebuild back for 30 minutes, unless the base image is rebuilt in that launch (B8 G7) |
| `.update_check` | Cached update check result (24-hour TTL) |
| `.skill_version_<pack>` | Cached skill pack version |
| `Dockerfile.gemini` / `.codex` / `.opencode` / `.antigravity` / `.full` | Per-agent / multi-agent image definitions |
| `Dockerfile.proxy` | Egress proxy image definition |
| `channel-relay.sh` | Host-side Telegram relay (agent-agnostic tmux injection) |
| `approvals/` | Per-workspace approval files: `passive-<wd16>.list` (privileged config keys), `dockerfile-<wd16>.list` (`.sandy/Dockerfile`), and `dockerfile-<wd16>.session-created` (a session created `.sandy/`; §5, 2.7.0, #295) |
| `config` | User-level configuration |
| `.secrets` | User-level credentials |
| `sandboxes/` | Per-project sandbox directories |

---

## Appendix A: Generated File Templates

Sandy generates all build and runtime files as heredocs embedded in the script. Each function writes one or more files to `$SANDY_HOME/`. Variable expansion is noted for each template.

**Modes.** What a generated file's mode is must not depend on the caller's umask. Every agent Dockerfile (A.2, A.2b and the other per-agent files, `Dockerfile.full` included) ends its COPY block with `RUN chmod 0755 /usr/local/bin/entrypoint.sh /usr/local/bin/user-setup.sh && chmod 0644 /etc/tmux.conf` (#528), because the build context files take the umask's mode and `COPY` preserves it (under `umask 077` an image would otherwise hold root-owned `0711` scripts a non-root user cannot read, and `user-setup.sh: Permission denied` crash-loops the container). The Dockerfile text changes, so every host rebuilds each agent image once on its next launch. The session marker, `passwd`/`group` and the `claude-policy/` directory have explicit modes too (C.9, E.15, C.2).

### A.1 Dockerfile.base (Phase 1)

**Generator**: `generate_dockerfile_base()` — quoted heredoc (`<<'DOCKERFILE_BASE'`), no variable expansion.

```dockerfile
FROM debian:trixie-slim

# Some Docker Desktop versions prevent the _apt user from reading the
# temp files apt stages for gpgv, producing spurious "invalid signature"
# errors on apt-get update. Run gpgv as root to sidestep the sandbox.
RUN echo 'APT::Sandbox::User "root";' > /etc/apt/apt.conf.d/99-no-sandbox

# System tools + C/C++ toolchain
RUN apt-get update && apt-get install -y \
    build-essential \
    ca-certificates \
    cmake \
    curl \
    git \
    git-lfs \
    gosu \
    jq \
    less \
    libcairo2 \
    libgdk-pixbuf-2.0-0 \
    libpango-1.0-0 \
    libssl-dev \
    ncurses-term \
    openssh-client \
    pkg-config \
    python3 \
    python3-pip \
    python3-venv \
    ripgrep \
    socat \
    tmux \
    unzip \
    && rm -rf /var/lib/apt/lists/*

# GitHub CLI
RUN curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
        | dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) \
        signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] \
        https://cli.github.com/packages stable main" \
        > /etc/apt/sources.list.d/github-cli.list \
    && apt-get update && apt-get install -y gh \
    && rm -rf /var/lib/apt/lists/*

# Node.js 24 LTS via NodeSource
RUN curl -fsSL https://deb.nodesource.com/setup_24.x | bash - \
    && apt-get install -y nodejs \
    && rm -rf /var/lib/apt/lists/*

# Go (arch-aware). GO_VERSION pins the minor line and is the offline fallback;
# each rebuild resolves the newest patch on that line from go.dev so base
# rebuilds pick up Go security fixes (same build-time-latest semantics as the
# Node/Rust/Bun/uv installs above). When this line leaves Go's 2-release
# support window, dl/?mode=json stops listing it and the fallback pin is used --
# bump GO_VERSION to the new supported minor at that point.
ARG GO_VERSION=1.26.5
RUN ARCH="$(dpkg --print-architecture)" \
    && GO_LATEST="$(curl -fsSL --max-time 10 'https://go.dev/dl/?mode=json' \
        | jq -r --arg m "go${GO_VERSION%.*}." \
            '.[].version | select(startswith($m))' \
        | sed 's/^go//' | sort -rV | head -1)" \
    && case "$GO_LATEST" in ''|*[!0-9.]*) GO_LATEST="" ;; esac \
    && curl -fsSL "https://go.dev/dl/go${GO_LATEST:-$GO_VERSION}.linux-${ARCH}.tar.gz" \
       | tar -C /usr/local -xz

# Rust stable (system-wide)
ENV RUSTUP_HOME=/usr/local/rustup
ENV CARGO_HOME=/usr/local/cargo
RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs \
    | sh -s -- -y --no-modify-path --default-toolchain stable \
    && chmod -R a+rX /usr/local/rustup /usr/local/cargo

# Bun
RUN curl -fsSL https://bun.sh/install | BUN_INSTALL=/usr/local bash

# uv — fast Python package/version manager
RUN curl -LsSf https://astral.sh/uv/install.sh | env UV_UNMANAGED_INSTALL=/usr/local/bin sh

# sandy-ss-paths: agent-agnostic helper for the /ss screenshot skill.
# Lists newest N image paths from $SANDY_SCREENSHOTS_PATH (default 1).
RUN cat > /usr/local/bin/sandy-ss-paths <<'SS_HELPER' \
    && chmod +x /usr/local/bin/sandy-ss-paths
#!/bin/bash
# (body — see Appendix E.11a for the host-side mount that defines $SANDY_SCREENSHOTS_PATH)
SS_HELPER

# sandy-claude-statusline: Claude Code native statusLine command (#67).
# Reads the statusLine JSON payload on stdin, emits model/effort/context%.
RUN cat > /usr/local/bin/sandy-claude-statusline <<'STATUSLINE_HELPER' \
    && chmod +x /usr/local/bin/sandy-claude-statusline
#!/bin/bash
# (body — see Appendix C.2 for the seeding side and the output format)
STATUSLINE_HELPER

# sandy-claude-usage: the usage segment sandy-claude-statusline appends unless
# SANDY_CLAUDE_USAGE=0 (credential, plan usage, tok/s), and the usage record.
RUN cat > /usr/local/bin/sandy-claude-usage <<'CLAUDE_USAGE_HELPER' \
    && chmod +x /usr/local/bin/sandy-claude-usage
#!/usr/bin/python3 -I
# (body — see Appendix C.2, "Plan usage on the status line")
CLAUDE_USAGE_HELPER

# sandy-tool-audit: PreToolUse audit hook (HF-incident Issue 6). Seeded into
# settings.json only when SANDY_TOOL_AUDIT=1; reads Claude Code's PreToolUse JSON
# on stdin and appends {ts,tool,args} JSONL to ~/.claude/tool-audit.jsonl. Always
# exits 0 (a non-zero PreToolUse hook would block the tool call).
RUN cat > /usr/local/bin/sandy-tool-audit <<'TOOL_AUDIT_HELPER' \
    && chmod +x /usr/local/bin/sandy-tool-audit
#!/bin/bash
# (body — jq-extracts tool_name + truncated tool_input, appends one JSONL line)
TOOL_AUDIT_HELPER

# sandy-claude-activity: hook command for SANDY_CLAUDE_ACTIVITY, registered in
# the policy settings; records each session's turn state to ~/.claude/activity/.
# --agent codex selects the shared helper's ~/.codex/activity/ record.
LABEL sandy.claude_activity=1
LABEL sandy.agent_activity=1
RUN cat > /usr/local/bin/sandy-claude-activity <<'CLAUDE_ACTIVITY_HELPER' \
    && chmod +x /usr/local/bin/sandy-claude-activity
#!/usr/bin/python3 -I
# (body — see Appendix C.2, "Session activity record")
CLAUDE_ACTIVITY_HELPER

# sandy-await-input: a no-op an agent runs as the last action of a turn that
# waits on the operator (2.15.0, #703); see Appendix C.2, "Waits".
RUN cat > /usr/local/bin/sandy-await-input <<'AWAIT_INPUT_HELPER' \
    && chmod 0755 /usr/local/bin/sandy-await-input
#!/bin/sh
exit 0
AWAIT_INPUT_HELPER

# sandy-brief: checks and writes the agent's status brief (2.17.0, #745); see
# Appendix C.11, "Writing a brief with `sandy-brief`".
RUN cat > /usr/local/bin/sandy-brief <<'SANDY_BRIEF_HELPER' \
    && chmod 0755 /usr/local/bin/sandy-brief
#!/usr/bin/python3 -I
# (reads one JSON object on stdin; refuses what Appendix C.11's format forbids with exit 1, cuts text
# at 300 bytes a field and 1000 a brief, stamps updated_at from `date -u`, and
# renames <brief_dir>/<agent>.json into place; exit codes 0 to 4)
SANDY_BRIEF_HELPER

# sandy-ask-guard: PreToolUse command hook on AskUserQuestion (2.15.0, #705);
# exit 2 for a call that carries two or more questions. See Appendix C.2.
RUN cat > /usr/local/bin/sandy-ask-guard <<'ASK_GUARD_HELPER' \
    && chmod 0755 /usr/local/bin/sandy-ask-guard
#!/usr/bin/python3 -I
# (reads the hook payload from stdin; exits 2 with the reason on stderr when
# tool_name is AskUserQuestion and tool_input.questions is a list of 2 or more;
# exits 0 with no output in every other case, including any error)
ASK_GUARD_HELPER

# sandy-decide-install SRC HOME MODE [NAME]: copies a thinkkit skill the image
# carries into ~/.claude/skills at launch (decide-with-me 2.15.0, #705; NAME
# `sitrep` 2.17.0, #746; any other NAME does nothing); user-setup.sh calls it.
# See A.6.
RUN cat > /usr/local/bin/sandy-decide-install <<'DECIDE_INSTALL_HELPER' \
    && chmod 0755 /usr/local/bin/sandy-decide-install
#!/bin/bash
# (the rules of A.6 "decide-with-me install"; no network call, always exits 0)
DECIDE_INSTALL_HELPER
# sandy-skill-install: a symlink to the helper above (2.17.0, #746); user-setup.sh
# tests this name, so a base image older than it installs no sitrep.
RUN ln -s sandy-decide-install /usr/local/bin/sandy-skill-install

# User
RUN useradd -m -s /bin/bash -u 1001 sandy

ENV LANG=C.UTF-8
ENV LC_ALL=C.UTF-8
ENV PATH="/home/sandy/.local/bin:/usr/local/cargo/bin:/usr/local/go/bin:$PATH"
```

### A.2 Dockerfile (Phase 2)

**Generator**: `generate_dockerfile()` — unquoted heredoc (`<<DOCKERFILE`), expands `${BASE_IMAGE_NAME}`.

```dockerfile
FROM ${BASE_IMAGE_NAME}
# sandy.feature_entries (#381): every entry supported by this image's
# user-setup.sh/entrypoint.sh; a stale image predating this label knows only
# the removed SANDY_HANDOFF_RELAY channel, so it starts NONE of them, and
# sandy warns at launch naming every one (#382, 2.6.0).
LABEL sandy.feature_entries=1

RUN HOME=/home/sandy su -s /bin/bash sandy -c \
    "curl -fsSL https://claude.ai/install.sh | bash" \
 && cp -L /home/sandy/.local/bin/claude /usr/local/bin/claude \
 && mv /home/sandy/.local/share/claude /opt/claude-code \
 && { /usr/local/bin/claude --version | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' > /opt/claude-code/.version \
      || { echo 'sandy: claude was installed but claude --version reports no version (see the error above)' >&2; exit 1; }; }

# synthkit dependencies (WeasyPrint needs pango/cairo/gdk-pixbuf)
RUN apt-get update && apt-get install -y --no-install-recommends \
    libpango1.0-dev libcairo2-dev libgdk-pixbuf-2.0-dev \
 && rm -rf /var/lib/apt/lists/*

RUN UV_TOOL_DIR=/opt/uv-tools UV_TOOL_BIN_DIR=/usr/local/bin \
    uv tool install --python-preference system synthkit

COPY tmux.conf /etc/tmux.conf
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
COPY user-setup.sh /usr/local/bin/user-setup.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh /usr/local/bin/user-setup.sh && chmod 0644 /etc/tmux.conf

# decide-with-me skill (#705): rappdw/thinkkit <TAG>, checked and kept by sandy
# on the host (present only when sandy holds an accepted copy; the block is
# otherwise absent and the file is as it was before 2.15.0)
COPY decide-with-me/<SHA>.md /usr/local/share/sandy/decide-with-me/SKILL.md
RUN printf '%s\n' '<TAG>' > /usr/local/share/sandy/decide-with-me/release \
 && printf '%s\n' '<SHA>' > /usr/local/share/sandy/decide-with-me/sha256 \
 && chmod 0755 /usr/local/share/sandy /usr/local/share/sandy/decide-with-me \
 && chmod 0644 /usr/local/share/sandy/decide-with-me/SKILL.md /usr/local/share/sandy/decide-with-me/release /usr/local/share/sandy/decide-with-me/sha256
LABEL sandy.decide_skill=<SHA>

# sitrep skill (#746): the same block for sitrep, after the decide-with-me one
# (present only when sandy holds an accepted copy)
COPY sitrep/<SHA>.md /usr/local/share/sandy/sitrep/SKILL.md
RUN printf '%s\n' '<TAG>' > /usr/local/share/sandy/sitrep/release \
 && printf '%s\n' '<SHA>' > /usr/local/share/sandy/sitrep/sha256 \
 && chmod 0755 /usr/local/share/sandy /usr/local/share/sandy/sitrep \
 && chmod 0644 /usr/local/share/sandy/sitrep/SKILL.md /usr/local/share/sandy/sitrep/release /usr/local/share/sandy/sitrep/sha256
LABEL sandy.sitrep_skill=<SHA>

WORKDIR /workspace
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
```

Key details:
- The `decide-with-me` block is `_SANDY_DECIDE_DF` (set by `_sandy_tkskill_select decide-with-me`, which reads only the validated cache, C.8a), appended after the `chmod` line. `Dockerfile.full` (A.2's multi-agent counterpart) carries the identical block; no other agent's Dockerfile does. The `sitrep` block is `_SANDY_SITREP_DF` (set by `_sandy_tkskill_select sitrep`), appended right after it in both files (2.17.0, #746).
- Claude Code is installed as user `sandy`, then relocated to `/usr/local/bin/claude` (binary) and `/opt/claude-code` (data) so it survives the tmpfs overlay on `/home/sandy`.
- `UV_TOOL_DIR=/opt/uv-tools` ensures synthkit's venv goes to an accessible location (not `/root/`).
- Version is cached at `/opt/claude-code/.version` for update detection. A missing version fails the build (2.8.0; see "Agent install verification").

### A.2b Dockerfile.codex (Phase 2, alt)

**Generator**: `generate_dockerfile_codex()` — unquoted heredoc (`<<DOCKERFILE`), expands `${BASE_IMAGE_NAME}`.

```dockerfile
FROM ${BASE_IMAGE_NAME}
# sandy.feature_entries (#381): every entry supported by this image's
# user-setup.sh/entrypoint.sh; a stale image predating this label knows only
# the removed SANDY_HANDOFF_RELAY channel, so it starts NONE of them, and
# sandy warns at launch naming every one (#382, 2.6.0).
LABEL sandy.feature_entries=1
# Install Codex CLI as a global npm package. The @openai/codex package ships
# a prebuilt Rust binary per platform; Node is only the installation vehicle.
RUN npm install -g @openai/codex \
 && mkdir -p /opt/codex \
 && { codex --version | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' > /opt/codex/.version \
      || { echo 'sandy: codex was installed but codex --version reports no version (see the error above)' >&2; exit 1; }; }
RUN apt-get update && apt-get install -y --no-install-recommends \
    libpango1.0-dev libcairo2-dev libgdk-pixbuf-2.0-dev \
 && rm -rf /var/lib/apt/lists/*
RUN UV_TOOL_DIR=/opt/uv-tools UV_TOOL_BIN_DIR=/usr/local/bin uv tool install --python-preference system synthkit
COPY tmux.conf /etc/tmux.conf
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
COPY user-setup.sh /usr/local/bin/user-setup.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh /usr/local/bin/user-setup.sh && chmod 0644 /etc/tmux.conf
WORKDIR /workspace
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
```

Key details:
- Version is cached at `/opt/codex/.version` for update detection. A missing version fails the build (2.8.0; see "Agent install verification").
- synthkit deps and synthkit itself are baked in so `md2pdf`/`md2doc`/`md2html`/`md2email` are on PATH regardless of whether Step 7's skill-seeding fires (e.g., if `synthkit` isn't installed at user-setup time).

### A.2c Dockerfile.antigravity (Phase 2, alt)

**Generator**: `generate_dockerfile_antigravity()` — unquoted heredoc (`<<DOCKERFILE`), expands `${BASE_IMAGE_NAME}`, `${_SANDY_AGY_MANIFEST_BASE}` and `${_SANDY_AGY_DOWNLOAD_PREFIX}`. The same agy block (from the `# Antigravity CLI (agy):` comment to the version `RUN`) is in `Dockerfile.full`.

```dockerfile
FROM ${BASE_IMAGE_NAME}
# (the three LABEL lines of A.2b: sandy.feature_entries, sandy.launch_staging, sandy.agent_wrapper)
# Antigravity CLI (agy): the release Google's manifest names for this build's
# architecture (#611), checked against the manifest's sha512; any mismatch
# fails the build. Google's installer is not used (it edits shell rc files).
# Auto-update is off: sandy's update check rebuilds this image when the manifest
# names a newer release.
ENV AGY_CLI_DISABLE_AUTO_UPDATE=true
RUN set -eu; \
    _arch="$(dpkg --print-architecture)"; \
    case "$_arch" in amd64) _plat=linux_amd64 ;; arm64) _plat=linux_arm64 ;; *) <fail: no Linux build for $_arch> ;; esac; \
    _t="$(mktemp -d)"; \
    _m="${_SANDY_AGY_MANIFEST_BASE}/$_plat.json"; \
    curl -fsSL --retry 3 -o "$_t/manifest.json" "$_m" || <fail: could not read the manifest>; \
    _ver / _url / _sha: the "version", "url" and "sha512" values, read with sed; \
    <fail unless _ver is X.Y.Z and _sha is 128 hex digits>; \
    <fail unless _url starts with ${_SANDY_AGY_DOWNLOAD_PREFIX} and ends .tar.gz>; \
    curl -fsSL --retry 3 -o "$_t/agy.tar.gz" "$_url" || <fail: download>; \
    <fail unless sha512sum of the tarball equals _sha>; \
    tar -xzf "$_t/agy.tar.gz" -C "$_t" antigravity || <fail: no antigravity member>; \
    install -m 0755 "$_t/antigravity" /usr/local/bin/agy; \
    <fail unless agy --version equals _ver>; \
    rm -rf "$_t"
RUN mkdir -p /opt/antigravity \
 && { agy --version | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' > /opt/antigravity/.version \
      || { echo 'sandy: agy was installed but agy --version reports no version (see the error above)' >&2; exit 1; }; }
# agy flags sandy relies on (#611): <RUN: agy --help to a temp file; every flag of _SANDY_AGY_REQUIRED_FLAGS must appear as a whole token, else a `sandy: ` message naming the missing ones and exit 1; also fails on empty help>
# then A.2b's synthkit dependency RUNs, the three COPY lines, the chmod RUN, WORKDIR and ENTRYPOINT
```

Key details:
- Version is cached at `/opt/antigravity/.version` for update detection. A missing version fails the build (§17 "Agent install verification").
- The flag-check `RUN` (2.13.0) follows the version `RUN`, in `Dockerfile.full` too; its text is in §5 "Phase 2 (alt): Antigravity Image" step 6.
- No `osv-scanner` (only `Dockerfile.full` has it).
- The line-by-line behaviour and its failure messages are in §5 "Phase 2 (alt): Antigravity Image".

### A.3 Dockerfile.skills-base (Phase 2.5a)

**Generator**: `generate_skill_pack_dockerfiles()` — mixed heredocs. Header is quoted (`<<'SKILLS_BASE_HEADER'`), gstack block is quoted (`<<'GSTACK_BASE_BLOCK'`). No variable expansion.

```dockerfile
FROM sandy-claude-code

# --- gstack base: Playwright + Chromium (rarely changes) ---
ENV PLAYWRIGHT_BROWSERS_PATH=/opt/skills/gstack/.browsers

RUN mkdir -p /opt/skills/gstack \
 && cd /opt/skills/gstack \
 && npm init -y >/dev/null 2>&1 \
 && npm install playwright@latest --save >/dev/null 2>&1 \
 && npx playwright install-deps chromium \
 && npx playwright install chromium \
 && rm -rf node_modules package.json package-lock.json
```

Only generated when a pack requires heavy base dependencies (`needs_base=true`). The temporary npm project bootstraps Playwright just enough to install Chromium, then cleans up.

### A.4 Dockerfile.skills (Phase 2.5b)

**Generator**: `generate_skill_pack_dockerfiles()` — header uses unquoted heredoc (`<<SKILLS_HEADER`, expands `${skills_base_name}`), gstack block uses unquoted heredoc (`<<GSTACK_BLOCK`, expands `${repo}` and `${version}`).

```dockerfile
FROM sandy-skills-base-gstack

# --- gstack skill pack (${version}) ---
RUN mkdir -p /opt/skills/gstack \
 && curl -fsSL "${repo}/archive/${version}.tar.gz" \
    | tar -xz --strip-components=1 -C /opt/skills/gstack

RUN cd /opt/skills/gstack \
 && (bun install --frozen-lockfile 2>/dev/null || bun install) \
 && bun run build \
 && echo "${version}" > browse/dist/.version \
 && rm -rf node_modules/.cache

RUN chmod +x /opt/skills/gstack/bin/*
```

Image naming convention: `sandy-skills-base-<packs>` and `sandy-skills-<packs>` where `<packs>` is the sorted, lowercased, hyphen-joined pack list (e.g., `gstack`).

### A.5 entrypoint.sh

**Generator**: `generate_entrypoint()` — quoted heredoc (`<<'ENTRYPOINT'`), no variable expansion. Inner heredocs (`PIPWRAP`) also quoted.

The entrypoint runs as root and performs:

```bash
#!/bin/bash
# Verbose tracing at level 3+
if [ "${SANDY_VERBOSE:-0}" -ge 3 ]; then set -x; fi

# 0. Host timezone (#384): the host resolved TZ and checked its shape; only the
#    image knows whether the zone exists. No /usr/share/zoneinfo/$TZ and not a
#    POSIX rule string (^[A-Za-z]{3,}[+-]?[0-9]) -> print one line and `unset TZ`
#    (plain UTC), instead of letting glibc label UTC with a made-up abbreviation.

# UID/GID from host (default 1001)
RUN_UID="${HOST_UID:-1001}"
RUN_GID="${HOST_GID:-1001}"

# 1. Fix tmpfs ownership
chown "$RUN_UID:$RUN_GID" /home/sandy

# 2. Seed known_hosts
# Copies from /tmp/host-ssh-known_hosts if present
# Permissions: dir 700, file 644

# 3. SSH agent relay (if SANDY_SSH=agent)
#    macOS: socat UNIX-LISTEN → TCP:host.docker.internal:$SSH_RELAY_PORT
#    Wait: 50 attempts × 0.1s = 5s timeout for socket
#    Linux: chmod 600 + chown on mounted socket

# 4. Copy host SSH config
# From /tmp/host-ssh → ~/.ssh/ (cp -aL to dereference symlinks)
# Permissions: dir 700, keys 600, .pub/config/known_hosts 644

# 5. Fix persistent mount ownership
# Dirs: .pip-packages, .local/share/uv, .npm-global, go, .cargo, .gstack

# 6. Symlink Claude Code
# /usr/local/bin/claude → ~/.local/bin/claude
# /opt/claude-code → ~/.local/share/claude

# 7. pip/pip3 wrappers
# Auto-add --user when outside virtualenvs:
#   if [ -z "$VIRTUAL_ENV" ] && [ "${1:-}" = "install" ]; then
#       exec python3 -m pip install --user "$@"
#   fi

# 8. Drop privileges
exec gosu "$RUN_UID:$RUN_GID" /usr/local/bin/user-setup.sh "$@"
```

### A.6 user-setup.sh

**Generator**: `generate_user_setup()` — quoted heredoc (`<<'USERSETUP'`), no outer variable expansion. Inner heredocs for slash commands use quoted `<<'SKMD'`. Channel access.json uses both quoted and unquoted heredocs depending on mode.

Key implementation details not covered in the main spec:

**Settings.json**: user-setup.sh no longer merges `settings.json` — since 0.11.3 the merge-preserving regeneration happens **host-side** every launch (see §4 Seeding and Appendix C.2: host copy re-read, sandy-managed keys re-overwritten, `enabledPlugins` preserved from the previous session). Container-side, user-setup ensures the Claude projects directory for the workspace exists (path-slug transform, required for `--continue` session lookup).

**sitrep install (2.17.0, #746)**: right after the decide-with-me install, the block between `# BEGIN sitrep install` and `# END` runs `/usr/local/bin/sandy-skill-install /usr/local/share/sandy/sitrep "$HOME" "$SANDY_CLAUDE_BRIEF" sitrep || true` when that name exists. `sandy-skill-install` is a symlink to `sandy-decide-install` made only by a base image of 2.17.0 or later, so an older base installs no `sitrep`. The helper takes an optional fourth argument NAME, default `decide-with-me`; a NAME other than `decide-with-me` or `sitrep` does nothing. With NAME `sitrep` the paths are `D=$C/skills/sitrep` and `M=$C/.sandy-sitrep`, every message says `sitrep`, and every other rule is that of the decide-with-me install below. With three arguments the behaviour and output are unchanged.

**decide-with-me install (2.15.0, #705)**: after the skill packs are activated and only when the agent set contains `claude`, the block between `# BEGIN decide-with-me install` and `# END` runs `/usr/local/bin/sandy-decide-install /usr/local/share/sandy/decide-with-me "$HOME" "$SANDY_CLAUDE_DECIDE" || true` when the helper exists (A.1). The code is a helper in the base image, not in this script, because `user-setup.sh` is close to the size one argument can carry (existing checks pass it whole as one argument; a launcher that grows it past 131072 bytes breaks them). The helper makes no network call and always exits 0. Paths: `C=~/.claude`, `D=$C/skills/decide-with-me`, the record `M=$C/.sandy-decide-with-me` (one line: the sha256 sandy last wrote). Rules, in order: a link at `C`, `~/.claude/skills`, `D`, `D/SKILL.md` or `M` warns and stops (the link is never removed or written through; `C` not a directory stops quietly). Mode `0` (the key off) removes `D/SKILL.md`, `M` and then the empty `D`, only when the file's hash equals the record, so a user's own copy stays untouched and silent. Mode `1`: the image's `SKILL.md` must be a regular file whose hash is its `sha256` (a mismatch warns and installs nothing; no files in the image means the launch installs nothing, quietly). A `D` that is not a directory warns. When `D/SKILL.md` already equals the image's copy only the record is repaired; a file that is absent from the record or differs from it (the user's own copy, or sandy's copy edited) is left alone with a warning, and sandy's own unchanged copy is replaced. Writes go through `mktemp` in the target directory and `mv -f`. Any other key value (an older launcher passes none) does nothing.

**`.claude.json` pre-trust (#505)**: right after the staged-file move (C.3) and before any pane starts, user-setup.sh runs a `node` program (heredoc `<<'SANDY_PRETRUST'`) on `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/.claude.json`. It sets `hasCompletedOnboarding`, `hasSeenAutoDefaultNudge`, `hasSeenAutoDefaultNotice` and `projects[$SANDY_WORKSPACE].hasTrustDialogAccepted` (plus `hasCompletedProjectOnboarding` alongside it). A missing file is created with `theme: "dark"` too. It writes only when something changes, through an exclusive temp and a rename. It reads only a regular file: an in-process `lstat`, then an `O_NOFOLLOW|O_NONBLOCK` open checked again with `fstat`, so a symlink, FIFO or device is refused without blocking. A workspace entry that is not a plain object (an array, say) is replaced. The rewrite keeps the existing file mode (a new file is `0600`). It leaves an unparseable file untouched. Each failure is printed with `sandy_err`, and the launch goes on. The same program deletes exactly three Claude Code records from `.claude.json`: `fullscreenBootPending`, `fullscreenBootStrikes` and `fullscreenAutoDisabled` (#720; never a prefix match, so `fullscreenUpsellSeenCount` stays). Claude Code writes them when a fullscreen start dies before it is healthy and then starts the classic renderer, and `"tui": "fullscreen"` does not override that (measured on 2.1.352). The strike and sticky records carry no host, so without this every later container of the sandbox would start classic. A rewrite happens when one of them is present. Within one container the fallback still protects against a crash loop. It runs only when claude is selected and `SANDY_WORKSPACE` is set. This is the copy that does not depend on the host having `node`; the host-side writes in §4 Seeding remain for hosts that do.

**ANSI color remap**: `printf "\033]4;4;rgb:61/8f/ff\033\\"` (dark blue → bright blue), restored on EXIT trap.

**Marketplace update cache**: Epoch timestamp written to `~/.claude/plugins/.marketplace_updated`. Stale after 86400 seconds (24 hours).

**Channel credential seeding** (`_seed_channel` function):
- Creates `~/.claude/channels/<chan>/` directory
- Writes `.env` (chmod 600) with `TOKEN_VAR=value`
- Writes `access.json` only if it doesn't already exist (preserves user edits)
- Allowlist computed by splitting comma-separated senders: `tr ',' '\n'` → awk to produce JSON array

**Claude Code launch**:
- Tmux mode (2.4.0+, #378): (2.17.0, #745: `user-setup.sh` first runs `export SANDY_PANE_AGENT=<agent>`, so the pane has it; see "Per-pane agent variable" under the Pane-identity contract) `tmux new-session -d -P -F '#{pane_id}' -s sandy -n "sandy: <project>" -- bash -c "<cmd>"`, capturing the new pane's id, then `tmux set-option -p -t <pane_id> @sandy_pane_agent "$SANDY_AGENT"` to tag it, then `_sandy_hold_session`, which runs the feature-entry window and then either `tmux attach -t sandy` (foreground, with the window as a background watcher) or `exec tail -f /dev/null` (daemon, session already detached). `$HOME/.sandy-entry-window` is written `pending` before this `new-session` (2.9.0, B5). See "Pane-identity contract" and "Feature-entry startup window" in §12.
- Auto-continue: injects `--continue` if session files exist and no conflicting flags
- No fallback: a failed `--continue` is not retried without it (removed on purpose; see §12)
- Remote mode: `claude remote-control --name "sandy: <project>"`

**Codex-specific user-setup additions**:
- Helper predicate `_sandy_has_codex() { [ "${SANDY_AGENT:-claude}" = "codex" ]; }` alongside `_sandy_has_claude` / `_sandy_has_gemini`.
- Synthkit seeding block (conditional on `command -v synthkit`) writes `~/.codex/skills/<name>/SKILL.md` with YAML frontmatter for `md2pdf`, `md2doc`, `md2html`, `md2email`.
- Trust-entry appending: after config.toml is in place, if `[projects."$SANDY_WORKSPACE"]` is not already present, append:
  ```toml
  [projects."<workspace>"]
  trust_level = "trusted"
  ```
  This must happen container-side because it needs the in-container workspace path.
- `build_codex_cmd()`: translates sandy's `-p`/`--print`/`--prompt` into `codex exec` with a positional prompt; drops `--continue` and the `-c` token (an operator `-c key=value` therefore arrives as a positional `key=value`; `--config key=value` passes through); interactive only, resumes with `codex resume --last` / opens `codex resume` for `--resume` (#427), or runs `codex login --device-auth` in a `--login` session (#428); injects `--sandbox danger-full-access`, `--ask-for-approval never` (interactive, when `SANDY_SKIP_PERMISSIONS=true`), `--no-daemon` (interactive, when the installed codex has it; #457), `--skip-git-repo-check` (headless only), optional `--model`, and (2.4.0, #116) `-c model_reasoning_effort=<level>` when `SANDY_EFFORT` is set (Appendix B.10).
- Launch dispatch: the `codex` case sits alongside `claude` and `gemini` in the per-agent dispatch; multi-agent combos iterate over the parsed `_SANDY_AGENTS` array and call each `build_*_cmd` in pane order.

**`/ss` screenshot-skill seeding**:
- Gated on `[ -n "${SANDY_SCREENSHOTS_PATH:-}" ]` — sandy only sets that env var when `SANDY_SCREENSHOT_DIR` was provided on the host and passed validation.
- For each enabled agent, writes the native skill format:
  - `_sandy_has_claude`: `~/.claude/commands/ss.md` (markdown frontmatter, `$ARGUMENTS` parsed inside `!\`bash\`` for an optional leading count).
  - `_sandy_has_gemini`: `~/.gemini/commands/ss.toml` (TOML, `{{args}}` parsed inside `!{bash}`).
  - `_sandy_has_codex`: `~/.codex/skills/screenshot/SKILL.md` (YAML frontmatter; codex matches by description).
- All three call `/usr/local/bin/sandy-ss-paths` (baked into Phase 1 base image — see Appendix A.1) to list newest N image paths.
- Opencode has no slash-command/skill surface in v0; the helper is on PATH for manual invocation in a prompt (e.g. `opencode "explain $(sandy-ss-paths 1)"`).

**Per-feature supervised entries** (`_sandy_supervise_entry` / `_sandy_await_entries` / `_sandy_start_entries`, 1.10.0, generalized 2.4.0 #381, every entry made IDENTICAL 2.6.0 #382 decisions 4-5): three functions defined in the heredoc immediately before `cd "$WORKSPACE"`. `_sandy_start_entries` is called once right after it and before the `_SANDY_IS_MULTI` branch — i.e. it precedes every `tmux new-session` call site (single/multi × foreground/daemon) by line order, and is itself gated on `[ "$_sandy_is_headless" != "true" ] && [ "${SANDY_REMOTE_CONTROL:-false}" != "true" ]` so `-p`/`--print`/`--prompt` runs and `sandy --remote` never start any entry (acceptance criterion 8 — under `--remote` there is no tmux session for an entry to target; the host side also clears the entries list in both cases, and under `--provision`, so the gate is belt-and-suspenders). `SANDY_FEATURE_ENTRIES` is the **only** internal channel now: the host sets it from the `entry` of each selected feature manifest (the one remaining producer — the `relay-bin/` slot and the operator key `SANDY_HANDOFF_RELAY` are hard errors, #354). `SANDY_HANDOFF_RELAY` as an internal channel, and `SANDY_RELAY_STATE`, were themselves removed in 2.6.0 (#382, decisions 4-5): neither is ever exported, read, or forwarded by any of this any more. `SANDY_RELAY` itself is gone as of 2.6.0 (#382, decision 3): setting it from any source is a hard error before this launch-assembly stage ever runs, so there is no longer a way to reach `_sandy_start_entries` with the capability suppressed — a selected feature's `entry` is unconditionally adopted. No-op (return 0) only when `SANDY_FEATURE_ENTRIES` is unset.

`_sandy_start_entries` resolves `SANDY_FEATURE_ENTRIES` — a space-separated `<feature>=<container-path>` list (D5 of #381). There is no legacy fallback any more: the pre-#382 back-compat path that treated a lone `SANDY_HANDOFF_RELAY` as a single entry when `SANDY_FEATURE_ENTRIES` was empty is gone, so an image whose host forwards only `SANDY_HANDOFF_RELAY` starts nothing (see the stale-image exception, below). Tokens are validated against `*[!A-Za-z0-9._/=-]*` before use. **Every entry is supervised identically**, with lock `~/.sandy-entry-<feature>.lock`, log prefix `[sandy-entry <feature>]`, and state dir `${SANDY_FEATURE_STATE_ROOT:-/opt/sandy/feature-state}/<feature>` — there is no longer a first-among-equals "relay-designated" entry with a different directory, lock name or log prefix.

For each entry, `_sandy_supervise_entry <label> <exe> <state_dir> <lock> <feature_state>` runs the same body every entry now shares: **a configured entry that cannot start fails the session (acceptance criterion 7)** — when the resolved path (absolute, or `$WORKSPACE/<relative>`) is not an executable file inside the container, when its state dir is not mounted, or when `flock` is not on `PATH`, the function logs one `sandy_err "…"` line (unconditional, not gated on `SANDY_VERBOSE`) and `exit 1`s — `user-setup.sh` is PID 1's command, so the container dies before any tmux session is created (foreground: `docker run` returns nonzero and sandy reports it; daemon: `--start` classifies the container as crash-looping, exit `7`, and dumps the container log tail). The `flock` check therefore runs **before** the subshell is forked, not inside it. The host-side path-shaped validation that used to duplicate part of this (metacharacters, `..`, existence-on-host for a workspace-relative or workspace-absolute `SANDY_HANDOFF_RELAY`) is gone along with the internal channel it validated: a manifest entry's path is already constrained at the source by `_sandy_fm_valid_relpath`/`_sandy_fm_valid_segment`, and the container's own token check above is what remains for `SANDY_FEATURE_ENTRIES`. The invariant this buys: any `feature_entries` member in `/etc/sandy-session.json` means that entry was started, or the session never came up (a stale image is the one documented exception, below).

On success `_sandy_supervise_entry` deletes any `.startup`/`.state` an earlier container left in the entry's state dir (the sandbox directory outlives the container), then forks a detached, `disown`ed subshell that (a) exports `SANDY_FEATURE_STATE` for **that process only** (never the parent shell or any pane) when a value was passed; (b) runs `set +e; trap - ERR; trap '' HUP` — user-setup.sh runs under `set -e` plus an ERR trap, and the loop must survive both a nonzero entry exit and a `HUP` from a closed terminal; (c) takes an exclusive `flock -n` on its own lock file (fd 9), logging "already running (lock held); not starting a second" and writing `already-running` to `.startup` if another instance holds it; (d) otherwise writes `state=started` to the fixed-size `<state_dir>/.state` (via a temp file and `mv`, so a reader never sees a torn file — this is what `--print-state`'s `feature_entries.<name>` reads) and loops forever: log `start`, run the entry with stdin `/dev/null`, fd 9 closed (`9>&-`, so the lock is held by the loop shell and not inherited by the entry's child — killing the loop alone releases it rather than stranding an orphaned holder) and stdout+stderr appended to `<state_dir>/supervisor.log`, record the first run's exit as `rc=<n>` in `.startup`, rewrite `.state` as `looping` with the restart count, last exit code and time, log `exit rc=<n> uptime=<s>s; restart in <b>s`, `sleep` for the current backoff, then double it (capped at 60, reset to 1 if the run stayed up more than 60s).

`_sandy_await_entries <state_dir>=<label> ...` is the **one shared** startup window (D9 of #381) covering every entry at once — N sequential 5s windows would add 5s per already-healthy long-running entry — polling each pending entry's `.startup` for up to 5s and dropping it from the pending set once it reports `already-running` or `rc=0`; the first entry to report a nonzero `rc=<n>` fails the whole session, naming that entry and its own `supervisor.log`. Since 2.9.0 (B5) it **returns 1** with that entry's label, exit code and message in `_SANDY_EW_LABEL`/`_SANDY_EW_RC`/`_SANDY_EW_MSG` instead of exiting, and `_sandy_start_entries` no longer calls it: it only forks the loops (still before the first `tmux new-session`) and records their `<state_dir>=<label>` pairs in `_SANDY_EW_ARGS`. The window itself is `_sandy_entry_window`, which runs after the panes exist; see "Feature-entry startup window" in §12. Later exits are a runtime loop, reported by `--print-state`, never a retroactive launch failure. Each state directory is mounted **rw** because the supervisor writes it, so the agent can write it too: `.state` and `supervisor.log` are diagnostics, never a trust signal. PID 1's fate differs by mode: foreground — user-setup is PID 1 and creates the tmux session detached, tags its pane, then runs (not `exec`s) `tmux attach -t sandy`, which blocks until the session ends and then returns so PID 1's own EXIT trap (the ANSI color-4 restore) still fires, so every loop is a child of PID 1 and dies with the container; daemon — PID 1 becomes `exec tail -f /dev/null`, so the loops (and any of the entries' own double-forked descendants) persist across in-container agent restarts, bounded only by container recreation.

`SANDY_FEATURE_STATE_ROOT` is an env-only test hook (no metadata row) overriding the `/opt/sandy/feature-state` root used to resolve an entry's state directory when it is not passed explicitly.

**Documented exception: a stale image (#381; wording updated 2.6.0 #382 decision 5).** "A configured entry that cannot start fails the session" (acceptance criterion 7, above) has one carve-out. Every generated agent Dockerfile carries `LABEL sandy.feature_entries=1` — inherited through `FROM` into per-project and skill-pack images — so the host can tell a current image from one built before per-feature entries existed (`docker image inspect -f '{{index .Config.Labels "sandy.feature_entries"}}'`; empty or the literal `<no value>` both count as lacking it). With **one or more** entries adopted and the image about to run lacking the label, sandy prints a launch-time `warn` naming **every** entry that will not start and pointing at `sandy --rebuild`; it does not refuse. With zero entries there is nothing a stale image would drop, so nothing is printed. A stale image's `user-setup.sh` only ever knew the removed `SANDY_HANDOFF_RELAY` channel (there is no legacy fallback left for it to fall into, per above), so it starts **none** of the entries — before 2.6.0 it started the one relay-designated entry and only warned about the rest; there is no longer a designated entry for it to fall back to. `--print-state`'s `feature_entries.<name>.state` reports every one of them `absent` for as long as that image is in use.

### A.7 tmux.conf

**Generator**: `generate_tmux_conf()` — quoted heredoc (`<<'TMUXCONF'`), no variable expansion.

```
set -g history-limit 10000
set -g mouse on
set -g default-terminal "tmux-256color"
set -as terminal-features ",tmux-256color:RGB"
set -as terminal-overrides ",*:U8=1"
set -sg escape-time 0

set -g pane-border-lines single
set -g pane-border-style "fg=colour240"
set -g pane-active-border-style "fg=colour51"
set -g pane-border-status top
set -g pane-border-format " #[fg=colour51]#{?@sandy_pane_agent,#{@sandy_pane_agent},#{window_name}}#[default] "

set -g status-position bottom
set -g status-style "bg=colour235,fg=colour248"
set -g status-left "#[fg=colour51,bold] sandy #[default]#[fg=colour248]·#[default] #{?#{==:#{E:SANDY_EGRESS_MODE},strict},#[fg=colour2]★ strict#[default],#{?#{==:#{E:SANDY_EGRESS_MODE},off},#[fg=colour208]★ no-net-iso#[default],#[fg=colour51]★ permissive#[default]}} #[fg=colour248]·#[default] #[fg=colour250]#{E:SANDY_AGENT}#[default] "
set -g status-left-length 70
set -g status-right "#[fg=colour250]#{E:SANDY_PROJECT_NAME}#[default] #[fg=colour248]·#[default] #[fg=colour250]#{session_attached} #{?#{==:#{session_attached},1},client,clients}#[default] #[fg=colour248]·#[default] #{?#{E:SANDY_DAEMON},#[fg=colour214]daemon#[default],#[fg=colour248]session#[default]} #[fg=colour248]·#[default] #[fg=colour248]%H:%M#[default] "
set -g status-right-length 80
set -g window-status-format ""
set -g window-status-current-format ""
set -g window-status-separator ""
set -g window-status-style "bg=colour235,fg=colour235"
set -g window-status-current-style "bg=colour235,fg=colour235"

set -g allow-passthrough on
set -g set-clipboard on
set -g focus-events on
setw -g aggressive-resize on

bind -r H resize-pane -L 5
bind -r J resize-pane -D 5
bind -r K resize-pane -U 5
bind -r L resize-pane -R 5
```

The four `bind -r` lines are the only key bindings sandy adds (#161, 2.4.0);
everything else is tmux's defaults. They give `prefix` + `H`/`J`/`K`/`L` a
5-cell pane resize, repeatable within tmux's `repeat-time`. They exist because
tmux's stock resize keys do not work on macOS out of the box: `prefix` +
Ctrl-Arrow is taken by Mission Control at the system level, and `prefix` +
M-Arrow needs the terminal's Option-as-Meta setting. `L` shadows the stock
`prefix L` (`switch-client -l`, "last session"), which has nothing to switch to
in sandy's single session. Because `tmux.conf` is part of the agent image
hash (see Phase 2 "Rebuild trigger" above), changing it causes one image rebuild.

The status-left/status-right fields read runtime env at *display* time via
tmux's `#{E:VAR}` interpolation (not baked in at heredoc-generation time —
the heredoc is quoted, so nothing is substituted when the file is written).
`SANDY_EGRESS_MODE` drives the egress-posture segment, color-coded:
green (`colour2`) = strict, cyan (`colour51`) = permissive, orange
(`colour208`) = off/no-net-iso (a deliberate warning color — this posture
means no network isolation on macOS). `SANDY_AGENT`, `SANDY_PROJECT_NAME`,
and `SANDY_DAEMON` are forwarded container-side env vars (Appendix E);
`session_attached` is tmux's own built-in format variable, not env-derived.
The window-status lines are blanked (`""`) because sandy's tmux sessions are
single- or multi-pane within one window, not multi-window — a window list
in the status bar would be dead chrome. See `docs/DESIGN-NOTES.md` "Status Lines" for how
this outer bar (launch/session-scoped) complements Claude Code's own native
`statusLine` (Appendix C.2, live per-request model/effort/context%).

---

## Appendix B: Runtime Parameters

All magic numbers, thresholds, timeouts, and limits used in the sandy script.

### B.1 Resource Limits

| Parameter | Value | Context |
|---|---|---|
| Container memory | `available_GB - 1`, min 2GB | Auto-detected from `docker info --format '{{.MemTotal}}'`, converted via `/1073741824`; falls back to `3g` if detection fails (4GB assumed − 1) |
| Container CPUs | All available (from `docker info --format '{{.NCPU}}'`) | Default 2 if detection fails |
| PID limit | 4096 | `--pids-limit <SANDY_PIDS_LIMIT>`; the limit counts threads (#603) |
| PID 1 | `docker-init` | `--init` (2.5.0, #392); the entrypoint chain and, in daemon mode, `tail -f /dev/null` run beneath it |
| tmpfs `/tmp` | 1 GB, exec | `--tmpfs /tmp:exec,size=1G` |
| tmpfs `/home/sandy` | 2 GB, exec | `--tmpfs /home/sandy:exec,size=2G,uid=1001,gid=1001` |
| tmux history | 10,000 lines | `set -g history-limit 10000` |

### B.2 Timeouts

| Operation | Timeout | Context |
|---|---|---|
| GitHub releases API | 5 seconds | `curl --max-time 5` in `skill_pack_latest_release()` |
| GitHub commits API | 5 seconds | `curl --max-time 5` in `skill_pack_latest_release()` |
| Sandy update check API | 3 seconds | `curl --max-time 3` in `sandy_check_update()` |
| Claude Code version check | 5 seconds | `curl --max-time 5` against Google Cloud Storage |
| SSH socket wait (macOS) | 5 seconds | 50 iterations × 0.1s sleep in entrypoint |
| Antigravity readiness | 90 seconds | `_SANDY_AGY_READY_S` in `user-setup.sh`: a daemon antigravity pane's time to show agy's prompt (§12 "Antigravity readiness") |
| OAuth token expiry buffer | 5 minutes | 300,000 ms buffer before `expiresAt` |

### B.2a Sandbox Compatibility

| Parameter | Value | Context |
|---|---|---|
| `SANDY_SANDBOX_MIN_COMPAT` | `2.0.0` | **Hard floor** on sandbox layout compatibility. A sandbox whose `.sandy_created_version` is *known and below* this is **refused at launch** (error + recreation command; sandy exits before `docker run`). Unknown/unreadable markers warn but launch. Classified by `_sandbox_compat_classify()`. **Forward-compat promise:** within a major `X`, this never advances above `X.0.0` (a breaking layout change is a major-version change). |
| `.sandy_created_version` | Written once on sandbox creation | Records the sandy version that created the sandbox. Missing on sandboxes created before 0.10.1. |
| `.sandy_last_version` | Refreshed every launch | Records the most-recent sandy version that touched the sandbox. |

### B.3 Cache TTLs

| Cache | TTL | File |
|---|---|---|
| Update check | 86,400 seconds (24 hours) | `$SANDY_HOME/.update_check` |
| Marketplace refresh | 86,400 seconds (24 hours) | `~/.claude/plugins/.marketplace_updated` |
| Skill pack version | Indefinite (refreshed each launch) | `$SANDY_HOME/.skill_version_<pack>` |

**Offline mode (`SANDY_OFFLINE=1` / `--no-update-check`, 2.4.0, #219)** suspends the lookups these caches front, for one launch:

| Lookup | Normally | Offline |
|---|---|---|
| sandy release (`sandy_check_update`, `releases/latest`, 3s) | once per 24h, after config loading (moved there in 2.4.0 so a config-file `SANDY_OFFLINE` can suppress it; not run in the `SANDY_APPROVE_ONLY` pre-pass, whose `--start` supervisor runs it) | not run |
| agent version (`_check_<agent>_update`, 5s each) | every launch that needs no build; a hit forces a `--no-cache` agent rebuild | not run |
| skill-pack version (GitHub releases → commits, 5s each) | every launch with `SANDY_SKILL_PACKS` | not run; resolves from `.skill_version_<pack>`, else the `SKILL_PACK_VERSIONS` pin |
| thinkkit skills (decide-with-me, sitrep): `releases/latest` redirect, 5s, one lookup for both; each file only when the tag is new (2.15.0, 2.17.0) | every Claude launch with `SANDY_CLAUDE_DECIDE` or `SANDY_CLAUDE_BRIEF` on | not run; the copy sandy already holds is still used |

Builds that are **required** — a missing image, a changed Dockerfile/hash, a rebuilt base — still run through `_sandy_build_allowed`, and its no-image error names offline mode's boundary. Passive-safe (any config source, no approval): it defers the auto-patch pickup only until the next launch without it. Never silent: one `info` line at launch, a yellow line at session end, and `"offline": true` in the session marker (E.16a). The flag wins over any config value (applied after loading, like `--agent`) and is carried into the `--start` supervisor's re-exec argv. Values other than `0`/`1` are a hard error.

### B.4 File Permissions

| Path | Mode | Reason |
|---|---|---|
| `~/.ssh/` | 700 | SSH requires restrictive dir permissions |
| `~/.ssh/*` (private keys) | 600 | SSH refuses keys with group/other access |
| `~/.ssh/*.pub` | 644 | Public keys are non-sensitive |
| `~/.ssh/config` | 644 | SSH config readable |
| `~/.ssh/known_hosts` | 644 | Host fingerprints non-sensitive |
| SSH agent socket | 600 | Only owner should access agent |
| Channel `.env` files | 600 | Contains bot tokens |
| `.credentials.json` (ephemeral) | 600 | Contains OAuth tokens |
| `~/.config/anthropic/` (ephemeral, `SANDY_CLAUDE_AUTH=profile`) | 700 dir, 600 `credentials/*.json` | Exactly one Anthropic Console profile — never the host directory, which can hold an `org:admin` profile |
| pip/pip3 wrappers | +x | Must be executable |
| Skill pack `bin/*` | +x | Must be executable |
| cmux notification hook | +x | Must be executable |
| Rust/Cargo directories | a+rX | System-wide install, readable by all |

### B.5 Scan Depth Limits

| Scan | Max Depth | Excludes |
|---|---|---|
| Symlink protection | 8 levels | `node_modules/`, `.venv*/`, `.git/` (pruned by name, below the workspace root), plus `SANDY_SYMLINK_SCAN_SKIP` directories (E.9) |
| Submodule gitdir walk | 6 levels | — |
| Git LFS detection | 3 levels | — |

### B.6 Docker Security Flags

```
--security-opt no-new-privileges:true
--cap-drop ALL
--cap-add SETUID
--cap-add SETGID
--cap-add CHOWN
--cap-add DAC_OVERRIDE
--cap-add FOWNER
--cap-add KILL
--read-only
```

Capabilities SETUID/SETGID are needed for `gosu` privilege drop. CHOWN/DAC_OVERRIDE/FOWNER are needed for the entrypoint to fix ownership of tmpfs and persistent mounts. KILL (#493) is needed by `--init`'s tini (PID 1, root) to forward signals to its child, which the entrypoint has already dropped to the host uid. Without it, `kill()` fails with EPERM, tini exits on "Unexpected error when forwarding signal", and the container ends. No process at the host uid holds any of these capabilities after the drop.

### B.7 Network Ranges (Linux iptables)

| CIDR | Purpose |
|---|---|
| `10.0.0.0/8` | Class A private (home/office LANs, VPNs) |
| `172.16.0.0/12` | Class B private (Docker internals, some LANs) |
| `192.168.0.0/16` | Class C private (home/office LANs) |
| `169.254.0.0/16` | Link-local |
| `100.64.0.0/10` | CGNAT / Tailscale |

### B.8 Default Values

| Variable | Default | Notes |
|---|---|---|
| `SANDY_MODEL` | `claude-opus-5` | Passed to `claude --model` |
| `SANDY_SSH` | `token` | Git authentication mode |
| `SANDY_SKIP_PERMISSIONS` | `true` | Skip trust dialog |
| `SANDY_VERBOSE` | `0` | No extra output |
| `CLAUDE_CODE_MAX_OUTPUT_TOKENS` | `128000` | Max tokens per response |
| `HOST_UID` / `HOST_GID` | `1001` | Default container user if not remapped |
| Container user | `sandy` | UID 1001, shell `/bin/bash` |
| `SANDY_CROSS_SESSION_INBOUND` | *(conditional)* | Unset resolves to `accept` iff a feature manifest **selected for this launch** declares `"receives": ["cross_session"]` (2.4.0, #380) and this is not a headless `-p`, `--remote` or `--provision` run (none of those leave a live session to deliver into); else `refuse` — never a plain static default (§C.2a). A feature `entry` alone, with no declared `receives`, resolves `refuse` (the entry-alone default was announced for removal in 2.5.0 and removed in 2.6.0, decision 6). Separately and unconditionally, a configured entry that cannot start still fails the launch (§A.6, §E.12a). |
| Per-entry restart backoff | `1s`, ×2 per restart, cap `60s`, reset to `1s` after a run staying up `>60s` | `_sandy_supervise_entry` in `user-setup.sh` (Appendix A.6) |
| Feature-entry startup window | `5s` (50 polls × `0.1s`), shared by every entry, run after the panes exist (2.9.0, B5) | `_sandy_await_entries` via `_sandy_entry_window` in `user-setup.sh` (§12 "Feature-entry startup window") |
| Entry-window teardown grace | `TERM` to each pane process group, then up to `3s` (30 × `0.1s`) before `tmux kill-server` | `_sandy_ew_teardown` in `user-setup.sh` |
| Supervisor verdict poll | every `0.25s`, at most `120s`, only while the container runs | `_sandy_ew_supervise` (host, daemon supervisor) |
| Unsupervised idle after a failed window | `60s`, then exit `1` (restart policy retries) | `_SANDY_EW_IDLE_S`, `_sandy_ew_fail_exit` in `user-setup.sh` |

### B.9 Tool Versions

| Tool | Version | Install Method |
|---|---|---|
| Go | 1.26 (latest patch at build; fallback pin 1.26.5) | Multi-arch binary from go.dev |
| Node.js | 24 LTS | NodeSource `setup_24.x` |
| Rust | stable (latest) | rustup |
| Bun | latest | `curl https://bun.sh/install` |
| uv | latest | `curl https://astral.sh/uv/install.sh` |
| Python | Debian trixie system default (3.13) | `apt-get install python3` |
| Antigravity CLI (`agy`) | the release Google's manifest names at build time, sha512-verified against it (no version pinned in sandy; 2.13.0) | static binary from `storage.googleapis.com/antigravity-public/antigravity-cli/` (§5) |

---

### B.10 Reasoning Effort Mapping (`SANDY_EFFORT`)

| sandy level | claude | codex (`-c model_reasoning_effort=`) | grok (`--reasoning-effort`) | gemini 3 (`thinkingLevel`) | gemini 2.5 (`thinkingBudget`) | mirror (`--reasoning-effort`, 2.9.0) | antigravity (`--effort`, 2.13.0) |
|---|---|---|---|---|---|---|---|
| `low` | `--effort low` | `low` | `low` | `LOW` | `1024` | `low` | `--effort low` |
| `medium` | `--effort medium` | `medium` | `medium` | `HIGH` | `8192` | `medium` | `--effort medium` |
| `high` | `--effort high` | `high` | `high` | `HIGH` | `24576` | `high` | `--effort high` |
| `xhigh` | `--effort xhigh` | `xhigh` | `xhigh` | `HIGH` | `24576` | `xhigh` | `--effort xhigh` |
| `max` | `--effort max` | `max` | `xhigh` (clamped, launch notice) | `HIGH` | `24576` | `max` | `--effort max` |
| _(unset)_ | flag omitted (Claude Code default) | flag omitted (codex/model default) | flag omitted (grok default) | no settings file (gemini-cli default, `HIGH`) | no settings file (gemini-cli default, `8192`) | flag omitted (Mirror's saved `/effort`, else its default `max`) | flag omitted (agy's own default) |

Antigravity (2.13.0, #611): `agy` takes `--effort` with `low|medium|high|xhigh|max` (from the D13 spike's flag list), so every sandy level is its exact namesake and unset passes nothing. A user `--effort` (agent args or command line) wins, with a stderr note. Real agy behaviour is unverified in sandy's tests.

Mirror (2.9.0, #463): `mirror --help` on 0.1.0 lists `--reasoning-effort {none,low,medium,high,xhigh,max}`, so every sandy level is its exact namesake. Unset passes nothing (decision 5): a launch flag would override the user's saved `/effort` for that launch.

Codex (2.4.0, #116) was verified against codex **0.157.1**: `ReasoningEffort::from_str` in `codex-rs/protocol/src/openai_models.rs` accepts `none|minimal|low|medium|high|xhigh|max|ultra|persistent` (any other non-empty string passes through as a custom value), so every sandy level has an exact namesake and the mapping is the identity. `max` maps to codex's `max` ("maximum reasoning depth"), **not** `ultra`, which sorts higher but is "maximum reasoning with automatic task delegation" — a multi-agent behaviour change, not an effort level. `-c` values parse as TOML and fall back to a literal string; both `codex` and `codex exec` take `-c`. Whether a given model offers a level is codex's model catalog's business (in 0.157.1, `gpt-5.4`/`gpt-5.5` top out at `xhigh`). The mapping is a `case`, so a future divergence is one arm and an unmapped value omits the flag rather than inventing one; the value is `printf %q`-quoted at the `bash -c` sink regardless.

Grok (2.7.0, #116): **verified first-hand** on the `sandy-grok` image (`grok --help`): the flag is `--reasoning-effort <EFFORT>` ("Reasoning effort for reasoning models", alias `--effort`), a **top-level** option of `grok [OPTIONS] [PROMPT] [COMMAND]` listed beside `-p, --single`, so it applies to the interactive TUI and to headless alike. Sandy passes the canonical spelling. `--help` does **not** enumerate the accepted values, so the value set rests on third-party probes: `low|medium|high|xhigh` accepted, and `max` a **hard error** (`unknown effort level 'max'`) that would kill the pane at launch. So `max` is **clamped to `xhigh`** — grok's top level — and never passed; the host prints one line naming the clamp when grok is in the agent set, because the marker records the sandy-level `max`. A `case` in `build_grok_cmd`, `printf %q`-quoted, like codex.

Claude's `--effort` is `printf %q`-quoted at the sink too (2.7.0): the value is validated host-side, but R1's rule is to quote at the `bash -c` sink rather than rely on which keys some other block validates.

Gemini (2.7.0, #116) has **no effort flag**; its surface is the settings key `modelConfigs`, verified against gemini-cli **0.61.0** (`@google/gemini-cli` and `@google/gemini-cli-core` from npm; `config/defaultModelConfigs.ts`, `services/modelConfigService.ts`, `cli/src/config/settings.ts`). Every Gemini 3 chat model's alias extends `chat-base-3` (`thinkingLevel: HIGH`) and every 2.5 one extends `chat-base-2.5` (`thinkingBudget: 8192`, `DEFAULT_THINKING_MODE`); an override's `match.model` is matched against the **whole alias chain**, so one override per base covers the family, and helper configs (`web-search`, `classifier`, …) — which extend `base`, not `chat-base` — are untouched. Sandy writes exactly this, and nothing else, into `$SANDBOX_DIR/gemini-system-settings.json`:

```json
{ "modelConfigs": { "customOverrides": [
  { "match": { "model": "chat-base-3" },   "modelConfig": { "generateContentConfig": { "thinkingConfig": { "thinkingLevel": "<LOW|HIGH>" } } } },
  { "match": { "model": "chat-base-2.5" }, "modelConfig": { "generateContentConfig": { "thinkingConfig": { "thinkingBudget": <n> } } } }
] },
  "security": { "auth": { "selectedType": "<the auth type sandy selected>" } } }
```

and names it with `GEMINI_CLI_SYSTEM_SETTINGS_PATH` (mounted `:ro` at `/etc/sandy-gemini/effort.json`; E.16). **Why a system file**: gemini-cli merges `schemaDefaults → systemDefaults → user → workspace → system`, so a system value wins over the rw `~/.gemini/settings.json` and over a committed `.gemini/settings.json` alike, and the `:ro` mount stops the agent editing it. **Mapping**: the bundled `@google/genai` `ThinkingLevel` enum has only `LOW` and `HIGH`, so `low` → `LOW` and every other level → `HIGH` (gemini-cli's own default); for 2.5, `low` → `1024`, `medium` → `8192` (the default), `high`/`xhigh`/`max` → `24576`, the largest budget **every** 2.5 model accepts (Flash and Flash-Lite cap there; Pro would take `32768`, but one override covers the family). **What it can clobber** — stated because a system file outranks the user: the settings merge **replaces arrays** (no merge strategy on `modelConfigs.*`), so the file carries a single key, `modelConfigs.customOverrides`. `modelConfigs.overrides` — the key gemini-cli's own docs use in their examples — is left entirely to the user; a user's own `customOverrides` **is** shadowed while `SANDY_EFFORT` is set. Among overrides, a sandy entry wins over a user `overrides` entry at the same match depth (custom overrides sort later), and **loses** to one that names a concrete model (`gemini-2.5-pro` sits deeper in the chain) — an explicit per-model choice beats the fleet default. A model outside gemini-cli's alias table resolves through `chat-base` only, so neither override reaches it and it runs at its own default. The derived system-defaults path moves to `/etc/sandy-gemini/system-defaults.json`, which does not exist.

(Since 2.10.0 the same file is written on every gemini launch with a credential, holding `security.auth.selectedType` alone when `SANDY_EFFORT` is unset; §11 "Only sandy's selection reaches Gemini CLI". The mount keeps its 2.7.0 name, `effort.json`.)

opencode receives nothing: its TUI takes no effort flag, and `opencode run --variant <name>` silently ignores a name the selected model does not define, so no mapping could be shown to have applied. `SANDY_EFFORT` is cleared, with a notice, for a launch that includes none of claude, codex, grok, gemini, mirror or antigravity.

## Appendix C: JSON Schemas

### C.1 `access.json` (Channel Configuration)

Created at `~/.claude/channels/<channel>/access.json`. Two modes:

**Allowlist mode** (when `<CHANNEL>_ALLOWED_SENDERS` is set):
```json
{
  "dmPolicy": "allowlist",
  "allowFrom": ["user_id_1", "user_id_2"],
  "groups": {},
  "pending": {}
}
```

**Pairing mode** (when no allowlist configured):
```json
{
  "dmPolicy": "pairing",
  "allowFrom": [],
  "groups": {},
  "pending": {}
}
```

`allowFrom` is computed from the comma-separated env var: split on commas, trim whitespace, wrap each in quotes, join with commas.

The file is only written on first run — if it already exists, it's preserved to respect user edits.

### C.2 `settings.json` (Claude Code Configuration)

**Destination.** As of 0.11.3, the seeded settings file lives at `$SANDBOX_DIR/claude/settings.json` — inside the rw sandbox mount, no `:ro` overlay. It is regenerated from the host on every launch with merge-preserving semantics (agent-owned `enabledPlugins` is carried over from the previous sandbox session). The pre-0.11.3 approach used a `:ro` sidecar at `$SANDBOX_DIR/.seed-settings.json`, but that blocked `/plugin install` with EROFS and was reverted. See §4 Seeding for the full flow. Because the directory is agent-writable and the merge runs host-side, a symlink at `settings.json`, `settings.json.tmp` or `settings.json.base` is removed (with a warning naming its target) before the merge, the jq branch pipes its empty-base `{}` instead of staging a file, and its output is written via `mktemp` + `mv` — never through a planted link (§169).

**Marketplace structure** (added idempotently to `extraKnownMarketplaces`):
```json
{
  "extraKnownMarketplaces": {
    "claude-plugins-official": {
      "source": { "source": "github", "repo": "anthropics/claude-plugins-official" }
    },
    "sandy-plugins": {
      "source": { "source": "github", "repo": "rappdw/sandy-plugins" }
    }
  }
}
```

Note the double-nested `source` — the outer key is the `extraKnownMarketplaces` schema, the inner object describes the repository.

**Sandy defaults merged on every launch** (Node.js tier):
```json
{
  "spinnerTipsEnabled": false,
  "tui": "fullscreen",
  "skipDangerousModePermissionPrompt": true,
  "statusLine": { "type": "command", "command": "/usr/local/bin/sandy-claude-statusline", "padding": 0 }
}
```

`enabledPlugins` is **preserved** from the previous sandbox session (and inherited from the host copy on first launch) so `/plugin install` survives relaunches. The file is read-write inside the container — the pre-0.11.3 read-only sidecar was reverted because it broke `/plugin install` with `EROFS`. Host-side edits to `~/.claude/settings.json` still propagate on the next launch (sandy re-reads the host copy every launch), and the sandy-managed keys are re-overwritten every launch regardless of in-session mutations.

**Launch baseline snapshot (#151).** After every host-side writer of `settings.json` has run (the seed merge above, and the cmux hook block) and before `docker run`, sandy extracts `permissions.defaultMode` from the just-seeded file via `_sandy_settings_default_mode()` (a `sed` BRE extraction, "none" when absent/unreadable) and writes it to `$SANDBOX_DIR/.claude-perm-mode-at-launch`. This is rw-writable-settings' one hard blind spot made honest: the file can still be mutated in-container after launch (Claude Code 2.1.232 has been observed doing exactly that, rewriting the pin to `"auto"` ~13s in), and since sandy only controls the file *before* `docker run`, this baseline is what session-end drift detection (§9) compares against. It is not a `:ro` mount and not part of the self-attestation marker's trust boundary — it is a plain sandbox-local scratch file, removed by `cleanup()` (or, for a `SIGKILL`ed prior session, by the stale-snapshot sweep at the next launch) either way.

**`sandbox.enabled` is a MANAGED key, forced `false` every launch (#126, 2.4.0).** Claude Code ships its own Bash sandbox (`/sandbox`; settings key `sandbox.enabled`, Boolean, default unset = no sandbox — verified against code.claude.com/docs `settings-reference` and `sandboxing`) with its **own HTTP/SOCKS egress proxy**, and inside an unprivileged container it needs `enableWeakerNestedSandbox`, whose own caveat is that it is only for when an outer container already provides the boundary. Sandy's container is that boundary and its egress proxy is the single policy chokepoint, so an inner sandbox is redundant and a second, uncoordinated proxy that double-prompts and muddies which posture is in force. Because the host `~/.claude/settings.json` is the merge base, a host `sandbox.enabled: true` would otherwise ride into every sandbox. So all three seeding branches force it, like `disableClaudeAiConnectors`: Node `s.sandbox.enabled = false` (replacing a non-object `sandbox`), jq `.sandbox = ((if (.sandbox|type)=="object" then .sandbox else {} end) | .enabled = false)`, and `"sandbox":{"enabled":false}` in both `printf` literals. **Only `enabled` is forced** — every other key the host set under `sandbox` (`excludedCommands`, `network`, …) is preserved, so re-enabling it outside sandy is one edit. **Honest limit:** this is the userSettings scope, and Claude Code takes a Boolean from the *highest-precedence* scope that sets it, so a workspace's committed `.claude/settings.json` (or a pre-existing `.claude/settings.local.json`) setting `sandbox.enabled: true` still wins. That is a repository asking for *more* isolation, not less, so it is left to the repository; in-session `/sandbox` cannot persist there, because `.claude/settings.local.json` is `:ro` in-container. Guarded by `run-tests.sh §168`, which runs the real seeding block under node, jq-only and no-tool `PATH`s.

**jq branch with no host settings.json (fixed alongside #126).** The jq branch used to read `/dev/null` when the host had no `~/.claude/settings.json`; jq over an empty input emits **nothing**, so the redirect wrote a **0-byte** `settings.json` and every managed key — the `bypassPermissions` pin, #129's connectors-off, #126's sandbox-off — was silently missing on a jq-only host. It now feeds jq a literal `{}` (also for a 0-byte host file).

**`statusLine` (#67)** is set **only if absent** — all three seeding branches (Node `if (!(k in s))`, jq `//=`, and the last-resort `printf` literals) use an only-if-absent guard, so a user's own `statusLine` in `~/.claude/settings.json` is never overwritten. When absent, sandy points it at `/usr/local/bin/sandy-claude-statusline` (baked into the base image, Appendix A.1-adjacent — see the Dockerfile.base `RUN cat > ... STATUSLINE_HELPER` block), a small script that reads Claude Code's statusLine JSON payload from stdin and emits `<model> · [<effort level> · ]<context%>% ctx`, falling back to a bare `sandy` line on any empty/malformed/wrong-shape input so the TUI never shows an error. This is a live, per-request complement to the tmux status bar (Appendix A.7), which is launch/session-scoped and structurally cannot show per-request model/effort/context — see `docs/DESIGN-NOTES.md` "Status Lines".

**Plan usage on the status line (`SANDY_CLAUDE_USAGE`, default `1`, 2.9.0).** With the key on, `statusLine` becomes a **managed** key in the node and jq branches: it is always set to `/usr/local/bin/sandy-claude-statusline`, keeping only a numeric `padding` the host chose (the last-resort branch already writes exactly that). A `statusLine` command in the **host** `~/.claude/settings.json` (read from the host file, never the agent-writable sandbox copy; type `command` or no type; never sandy's own helper, which would run itself) is not lost: the launch passes it to the container as `SANDY_STATUSLINE_WRAP` (Appendix E), and the helper runs it first, with the same stdin and a 2 s limit, printing its output on the line above sandy's. A failing or silent command is dropped. `SANDY_CLAUDE_USAGE=0` restores the only-if-absent seed and forwards nothing to wrap.

The helper then appends the output of `/usr/local/bin/sandy-claude-usage` (Python, `-I`), separated by ` · `:

- **Credential**: a long-lived token or API key is named from the session marker's `credentials.claude` (`label`, else `fingerprint`, Appendix C.9); an account login by `oauthAccount.emailAddress` from `~/.claude/.claude.json`. A token is never named from `oauthAccount`, which then holds an older login (see `--accounts`).
- **Usage**: `rate_limits.seven_day` / `five_hour` from Claude Code's payload, each `<window> <used>% ↻<reset, local time>` (`7d 0% ↻Sun 12:00`, `5h 0% ↻17:40`). A window whose `resets_at` has passed is dropped. Claude Code fills `rate_limits` from the usage headers on API responses, so a new session shows no usage until its first reply.
- **Rate**: `~<n> tok/s`, the last reply's output over the growth of `cost.total_api_duration_ms` since the previous render, keyed by `session_id` in `$TMPDIR/sandy-usage-<uid>/`. Measured against Claude Code 2.1.308: `context_window.total_output_tokens` is the **last message's** output, not a running total, and `cost.total_duration_ms` is session wall-clock time, so their quotient is not a rate. The figure includes time to first token and reads low when several API calls finish between renders.
- **Record**: when either window is present and the credential or a window changed since the last record, `~/.claude/rate-limits/rate-limits-latest.json` is replaced and one JSON line appended to `rate-limits-<UTC date>.jsonl`: `{captured_at, credential, credential_kind, seven_day, five_hour}`, each window `{used_percentage, resets_at, resets_at_utc}`, all times UTC. On the host that is `<sandboxes[].path>/claude/rate-limits/`, private to the sandbox like the rest of `claude/`.

The usage helper never exits non-zero and never prints a secret; with no usage, credential or rate it prints nothing and the line is the plain one.

**Session activity record (`SANDY_CLAUDE_ACTIVITY`, default `1`, 2.9.0).** Each Claude Code session's turn state is recorded to `~/.claude/activity/` in the sandbox (on the host, `<sandboxes[].path>/claude/activity/`, beside `rate-limits/`), so a reader can see which sessions are working without asking them. It costs no tokens and changes no prompt: the hook prints nothing.

- **Registration**: the launch writes the policy settings file `/etc/claude-code/managed-settings.json` (Claude Code's hardcoded Linux policy path), fresh under `$SANDBOX_DIR/launch/<id>/claude-policy/` (the directory `0755`, the file `0644`, whatever the umask) and mounted `:ro`. It holds `skipAutoPermissionPrompt: true` when `SANDY_SKIP_PERMISSIONS=true`, and, with this key on, a `hooks` entry for `SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `Notification`, `Stop`, `StopFailure`, `SubagentStart`, `SubagentStop` and `SessionEnd`, each matching `*` and running `/usr/local/bin/sandy-claude-activity 2>/dev/null; exit 0` with a 5 s timeout. Claude Code runs the hooks of every settings source, so the user's own hooks are untouched, and the agent cannot unregister these. The command exits 0 even with the helper missing, so it can never block a tool. With neither part needed (or no claude in the launch) no file is written and nothing is mounted. `SANDY_CLAUDE_ACTIVITY=0` prints one info line saying nothing is recorded. With the hooks on (whatever `SANDY_SKIP_PERMISSIONS` is) the same file also holds `permissions.allow`, exactly two strings and nothing else: `Bash(sandy-await-input)` and `Bash(command -v sandy-await-input >/dev/null && sandy-await-input)` (2.15.0, #703), so the declared-wait command below runs without a permission prompt in a policy layer the agent cannot edit. The rule is exact: `sandy-await-input now` and `sandy-await-input; touch x` still prompt. With the hooks off there is no `permissions` member and a declared wait is never recorded.
- **States** (measured on Claude Code 2.1.310): `working` on `UserPromptSubmit`, `PreToolUse`, `PostToolUse`; `waiting` on `Notification` type `permission_prompt`; `idle` on `Stop`, `StopFailure`, `Notification` type `idle_prompt`, and `SessionStart` (except source `compact`, which fires mid-turn and changes nothing); `ended` on `SessionEnd`. Other notification types change nothing. **An interrupted turn fires no hook**: Esc mid-turn, and denying a permission prompt, fire neither `Stop` nor any `Notification` (none within 240 s), so the state stays `working` or `waiting` until the session's next event. That is reported through `last_event_ts`, not guessed.
- **Waits** (2.15.0, #703; measured on Claude Code 2.1.352, `detail` values `ask_user`, `plan_approval`, `declared`; Claude only): a `PreToolUse` for `AskUserQuestion` sets `waiting` with `detail` `ask_user`, and for `ExitPlanMode` `waiting` with `plan_approval`; `PostToolUse` of either gives `working`. A `PreToolUse` for `Bash` whose `tool_input.command` is, byte for byte, `sandy-await-input` or `command -v sandy-await-input >/dev/null && sandy-await-input` (the command in `/usr/local/bin`, a no-op that exits 0 and prints nothing) sets a per-session mark, the entry's `awaiting_input: true`; the next `Stop` then sets `waiting` with `detail` `declared` instead of `idle`. The mark is cleared by `UserPromptSubmit`, by any other `PreToolUse` (another tool or another command string), by `SessionStart` (not `compact`) and by `SessionEnd`; it survives `PostToolUse`, subagent events and notifications. `Notification` `idle_prompt` does not downgrade any of the three waits, and the dialog's own `Notification` `permission_prompt` (Claude Code sends it about 6 s after an `AskUserQuestion` or `ExitPlanMode` dialog opens) keeps `ask_user` / `plan_approval`. Every other `permission_prompt` and `idle_prompt` behaves as before. A change of `detail` while `waiting` is a change: it writes a JSONL line. **Esc on either dialog fires no hook at all** (no `PostToolUse`, no `Stop`, no `idle_prompt` within 130 s), so a cancelled dialog reads `waiting` / `ask_user` (or `plan_approval`) until the session's next prompt; a reader judges staleness by `last_event_ts`. Codex is unchanged.
- **Subagents**: `subagents_active` is the number of `agent_id`s seen at `SubagentStart` and not yet at `SubagentStop` (at most 256). Claude Code also fires `SubagentStop` for internal agents whose ids never started; those are ignored. A background subagent outlives its turn's `Stop`, so `idle` with `subagents_active > 0` is common. The set is cleared at `SessionStart` (not `compact`) and `SessionEnd`.
- **Files**: `activity-latest.json` is `{"v":1,"launch_id":<id or null>,"sessions":{<session_id>: entry}}`, replaced atomically under a lock (`.lock`) so sessions sharing one `~/.claude` never lose an update. `activity-<UTC date>.jsonl` gets one line per change of state or of `subagents_active`, never per event:

  `{"v":1,"ts":"2026-10-25T13:02:11Z","sandbox":"<sandbox_name>","agent":"claude","session_id":"…","session_name":null,"seq":42,"event":"PreToolUse","state":"working","subagents_active":0,"detail":null}`

  `sandbox` is the marker's `sandbox_name` (`null` without a marker); `session_name` is the named session's name from sandy's own `~/.claude/.sandy-sessions.tsv` (§12), else `null`; `seq` is per session and increases by one per line, so a reader can detect a gap; `detail` is the notification type on a `Notification` line, or `ask_user`, `plan_approval` or `declared` for the waits above. An entry carries the same fields for its last change, plus `last_event`, `last_event_ts` (every event, change or not), `subagent_ids`, `launch_id` and `state_since` (2.14.0, #685). `launch_id` is the `SANDY_LAUNCH_ID` the writing hook inherited (kept only when it matches `^[A-Za-z0-9]{1,64}$`, else `null`), and the file's top-level `launch_id` is the last writer's, so a reader can tell the entries of the current run from those an earlier launch left. `state_since` is when the session entered its current `state` in this run: set on a new entry, on a change of `state`, and on the first event after a different `launch_id`; a change of `subagents_active` alone moves `ts` but not `state_since`. Neither field is on the JSONL line. **Published.** `sandy --print-state` publishes a re-validated subset of this file as `running_containers[].activity` (SPEC_INTROSPECTION.md): only entries whose `launch_id` equals the container's `sandy.launch_id` label, and only `agent`, `session_id`, `session_name` (when declared by that launch), `state`, `state_since` (as `since`), `last_event_ts`, `subagents_active` and `detail`. The file itself stays private. Only `node` projects it: with no `node` on the host `PATH` every container's `activity` is `null` and no parser starts (a `jq` path is deferred to a follow-up issue). An entry is dropped once it has been `idle` or `ended` for more than 24 h (an `ended` one is kept until then so `seq` survives a resume), and daily files older than 14 days are deleted. `v` changes only when a field is removed or changes meaning; readers ignore unknown fields.
- **Safety**: the helper (Python, `-I`) never prints, always exits 0, accepts only `[A-Za-z0-9._-]` ids up to 128 characters, refuses a symlinked `activity/` directory, and opens `.lock` and the daily file with `O_NOFOLLOW`. It runs in the box, so it is a report from the agent's environment, not tamper-proof evidence. The agent can run `sandy-await-input` whenever it likes and make its session read `waiting` / `declared`: activity is a report, never a boundary. The allow rule lets that one command string run without a prompt; a program the agent placed earlier on `PATH` under that name (for instance in `~/.local/bin`) would run under the same rule, and placing it is a write outside the workspace, which is itself prompted when prompts are on.
- **Status brief instruction (`SANDY_CLAUDE_BRIEF`, default `1`, 2.17.0, #746)**: with Claude in the agent set, the key not `0`, the Claude image carrying `LABEL sandy.sitrep_skill=<64 hex>` (read with `docker image inspect`, once per Claude launch; nothing is read with the key at `0`) and `SANDY_SKIP_PERMISSIONS=true` (the predicate of the marker's `permission_mode: bypassPermissions`), the launch writes `CLAUDE.md` mode `0644` in the same per-launch policy directory as `managed-settings.json`, so it is Claude Code's managed-policy memory file at `/etc/claude-code/CLAUDE.md`: read-only, not skippable with `claudeMdExcludes`, and (measured on Claude Code 2.1.352 at the user memory tier) re-read after `/clear`, `/compact` and `--resume`. It changes no setting in `managed-settings.json`. With prompts on there is no file (the launch says so); with the key at `0` or no label there is no file. A user's own `sitrep` skill still defines "a turn that did work" in that session. Named Claude sessions of one sandbox read the same file and write the same `claude.json` (D30: one brief per agent per sandbox). The text, byte for byte, ending in one newline:

```markdown
# Status brief (sandy)

This session runs under sandy with permission prompts off. Keep this session's status brief current: at the end of every turn that did work, as the last thing before you stop (before `sandy-await-input`, if you run it), rewrite the brief quietly, without printing it. The `sitrep` skill defines a turn that did work and what each line of the brief holds.

Write the brief with one Bash call that pipes one JSON object in sandy's brief format to `sandy-brief`:

    sandy-brief <<'BRIEF'
    {"v": 1, "needs_you": "nothing", "goal": "...", "needs_you_text": null, "done": "...", "now": "...", "next": "..."}
    BRIEF

`needs_you` is `blocking` when your work is stopped until the operator answers (a question you are waiting on, a decision not yet locked, an approval you cannot go on without), however long they may take; `when_convenient` when nothing is stopped (you can keep working, or the work is done and only awaits review); otherwise `nothing`. The five text fields are one line of plain text each. `sandy-brief` checks the object, stamps `updated_at`, and writes `<brief_dir>/<agent>.json`, where `brief_dir` is named in `/etc/sandy-session.json`. Use it rather than writing the file yourself. If it is missing or refuses, say so once and carry on.
```

- **decide-with-me routing (`SANDY_CLAUDE_DECIDE`, default `1`, 2.15.0, #705)**: with the key on and the Claude image carrying `LABEL sandy.decide_skill=<64 hex>` (read with `docker image inspect`, once per Claude launch; nothing is read with the key at `0` or without Claude), the same policy file gets one more `PreToolUse` entry, **after** the activity entry (or as the only entry when activity is off): `{"matcher": "AskUserQuestion", "hooks": [<command>, <prompt>]}`. The command hook is `test -x /usr/local/bin/sandy-ask-guard || exit 0; exec /usr/local/bin/sandy-ask-guard` (timeout 5); `sandy-ask-guard` (A.1) exits `2` with a reason for Claude when `tool_input.questions` holds two or more questions, and otherwise `0`, printing nothing, on every other input including a parse error. The prompt hook is `{"type": "prompt", "prompt": <text>, "continueOnBlock": true, "timeout": 30}` with no `model` key. Its text, byte for byte: `Judge one AskUserQuestion call: $ARGUMENTS`, newline, `If tool_input.questions holds more than one question, or its one question is a plain clarification (a missing fact, which file or item was meant, a preference with no lasting effect, a yes or no to go ahead with what was agreed), answer {"ok": true}.`, newline, `If its one question is a decision for the user (a trade-off between approaches, a choice hard to reverse, the scope of the work, security or compatibility policy), answer {"ok": false, "reason": "This is a decision for the user: run the decide-with-me skill (Skill tool) instead of AskUserQuestion, and walk them through it there."}`. `$ARGUMENTS` is Claude Code's own substitution of the hook input. A block reaches Claude as the hook's reason (`continueOnBlock`), and Claude then runs `Skill decide-with-me` (the thinkkit plugin's `thinkkit:decide-with-me` loads beside it). The file now exists also for `(skip off, activity off, routing on)`, holding only the `hooks` member, and for `(skip on, activity off, routing on)`, holding `skipAutoPermissionPrompt` and the routing entry; with the routing off the file is exactly as before. The `permissions` member stays tied to the activity hooks. The two hooks run in parallel, so a batch of two questions is blocked by the command hook while the prompt answers `ok: true`; the activity record shows `waiting`/`ask_user` for about 2 s on a blocked call until the next `PreToolUse` or `Stop`. With permission prompts on (`SANDY_SKIP_PERMISSIONS=false`) the redirected `Skill` call asks for approval once (no allow rule is written for it). **Caveat**: a model judges the single question, so this is routing for the operator's convenience and never a boundary: Claude can word a decision as a clarification. Measured on Claude Code 2.1.352 (a real `claude` on a pty; the judged hook from the user settings layer, 14 of 14 sample verdicts as intended; an allowed question opens its dialog about 1 s after `PreToolUse`); that the hook fires from the policy layer is checked on a host. A failing evaluator was not measured. The prompt text is echoed in full in the hook error each time, so it is kept short.
- **Stale image**: `Dockerfile.base` carries `LABEL sandy.claude_activity=1` beside the helper. A launch with the key on whose image lacks the label (a deferred rebuild, #218) warns that nothing will be recorded and starts anyway.

**JSON repair** applied before parsing (handles common hand-editing errors):
- Remove trailing commas: regex `,(\s*[}\]])` → `$1`
- Add missing commas between keys: regex `("key")\s*\n(\s*"nextkey")` → `$1,\n$2`
- If parsing still fails, fall back to empty object `{}`

### C.2a Cross-session inbound pin (`crossSessionInbound`, 1.10.0)

**Two files, two purposes — measured against Claude Code 2.1.251, not assumed.** A live probe (nine cases, `docs/security/CROSS_SESSION_INBOUND.md`) found that Claude Code's `crossSessionInbound` resolver treats the workspace's own settings files as **tighten-only**: `hold`/`refuse` written there ARE honored, but `accept` written there is a measured no-op — byte-identical to the key being absent. The only placements the probe found actually deliver `accept` are Claude Code's own **userSettings** (`~/.claude/settings.json`) and the `--settings <file>` CLI flag. Sandy therefore writes the **same resolved value into two files every launch**, via a shared `_sandy_csi_write()` helper (merge-preserving and non-clobbering on a foreign or invalid file) called once per target:

1. **`$SANDBOX_DIR/claude/settings.json`** — the sandbox's own settings file, already seeded/regenerated every launch by the C.2 pipeline above and mounted **RW** as the container's `~/.claude/settings.json` (Claude Code's userSettings). This is the placement that actually makes `accept` deliver (probe case E). Writing here is a *second*, independent write on top of whatever the C.2 seeding pipeline already produced for that launch — `_sandy_csi_write` merges the one key in without touching anything C.2 set.
2. **`$WORK_DIR/.claude/settings.local.json`** — the workspace's own project file, distinct from the sandbox mount, and mounted `:ro` in-container (protected-files list, §9). `hold`/`refuse` are honored here (probe cases B/C) and win over a userSettings `accept` even when the two disagree (probe case H — "a repo may only tighten"). `accept` written here is a no-op for delivery, but is written anyway: it overwrites any stale `hold`/`refuse` sandy itself wrote on an earlier launch (e.g. before a relay was configured), so neither of sandy's own two targets can ever disagree with the current launch's resolution — only a human hand-editing a file afterward can still tighten it, which is the intended "repo may tighten" escape hatch.

Both writes run host-side, after the feature-manifest evaluation (#321) has produced this launch's selected features — their `receives` declarations and their `entry` list (`SANDY_FEATURE_ENTRIES`). The workspace-file write specifically runs before the protected-files `:ro` mount loop and the `.protected-existed-at-launch` snapshot (§9), so that file is immediately read-only in-container and never misreported as a newly-appeared protected file; the sandbox-file write has no such ordering constraint since that file is never `:ro`.

**Gate.** Only runs when `claude` is in `SANDY_AGENT`. `SANDY_CROSS_SESSION_INBOUND` is validated first (`accept`/`hold`/`refuse`/unset; anything else is a hard launch error) — before the agent check, so an invalid value errors regardless of which agent is selected.

**Resolution (updated 2.6.0, decision 6 / #382 — see `docs/DESIGN-NOTES.md` "Cross-session inbound" for the full history).** Precedence: **explicit `SANDY_CROSS_SESSION_INBOUND` > a named Claude session that claims `receives: cross_session` > a selected feature's declared need > `refuse`.** Explicit always wins, in either direction. Otherwise, when named Claude sessions are active this launch (§12, 2.9.0) and one of them claims `cross_session`, the value is `accept`. Otherwise: `accept` iff a **selected** feature manifest (D4 selection, evaluated fresh every launch) declares `"receives": ["cross_session"]` (`docs/design/FEATURE-MANIFEST.md` §11) AND this is not a headless (`-p`/`--print`/`--prompt`), `--remote` or `--provision` run (none of those leave a live tmux session for anything to deliver into — "criterion 8"); otherwise `refuse`. A feature `entry` alone, with no declared `receives`, resolves `refuse` — the entry-alone default (`accept` whenever `SANDY_HANDOFF_RELAY` would still be set once the relay block ran) was announced for removal in README's `## Deprecated` table in 2.5.0 and **removed in 2.6.0**. Separately, and unconditionally regardless of `receives`: a configured feature `entry` that fails to start **fails the launch**, host-side (exit 1 before `docker run`) or in-container (`user-setup.sh` exits 1 and the container dies) — that rule was never conditioned on `crossSessionInbound` and is unaffected by this section. `SANDY_HANDOFF_RELAY` (the internal channel a manifest `entry` travels through) is set only by an adopted entry, never by an operator — an operator-set value is a hard error before this block runs (#354). There is no static default — `--print-schema` reports an empty `default` for this key precisely because the true default is a function of another key's value, not a constant.

**Write contract (`_sandy_csi_write`, three branches per target, each merge-preserving and non-clobbering on a foreign or invalid file):**
1. **node** (preferred, if on PATH): reads the target with `JSON.parse`, rejects (return code 3, translated to a warning) if the parsed value isn't a plain object, sets `crossSessionInbound`, and writes back with 2-space indentation via a temp file + atomic `mv`.
2. **jq** (if node absent): `.crossSessionInbound = $v` merged into the existing object, or `jq -n` to create a fresh `{crossSessionInbound: $v}` if the file is empty/absent; a non-object input makes the `jq` filter itself fail (`error("not an object")`), caught the same way.
3. **Last resort** (neither tool on PATH): if the file is empty/absent, write the compact literal `{"crossSessionInbound":"<v>"}`. If it already exists, the one top-level `crossSessionInbound` value is edited in place (or inserted after the opening brace) by `_sandy_json_set_top`, an awk tokenizer that keeps every other byte, honours string escapes and nesting (a nested same-name key is left alone) and leaves an identical value byte-identical (#528). It never changes a value's type: an existing value that is not a string (node and jq would overwrite it) is refused. It also refuses a file that is not one object, has an unterminated string, unbalanced brackets, data after the object, a duplicated `crossSessionInbound`, or an escaped top-level key. It checks structure, not full JSON grammar, so a file that balances but is otherwise invalid gets the key inserted and stays invalid. A refused file is left byte-identical with a warning `crossSessionInbound NOT written: <file> cannot be edited without node or jq (<reason>)`.

**Idempotence.** In the node and jq branches, a target that already holds a JSON object whose `crossSessionInbound` equals the value is left alone before any temp file is written (#400). Otherwise sandy computes the new content in a `.sandy-tmp.$$` temp file and `cmp -s`s it against the existing target; byte-identical content is discarded, otherwise the temp file is `mv -f`'d over the target. Either way an unchanged value leaves the file and its mtime untouched (matters for IDE file watchers and for a test asserting no-op reruns). Applies independently to each of the two targets.

**Never `$HOME/.claude/settings.json` on the HOST.** Both write targets are inside `$SANDBOX_DIR`/`$WORK_DIR`; the host's own `~/.claude/settings.json` is read (by the separate C.2 seeding pipeline, as its snapshot source) but never written by any of this.

**Logged.** One line per launch naming the value, where it landed, and why:
- both writes succeed: `crossSessionInbound=<value> written to claude/settings.json (sandbox) and .claude/settings.local.json (<reason>)`
- only the sandbox write succeeds: `... written to claude/settings.json (sandbox) only (<reason>)`
- only the workspace write succeeds: `... written to .claude/settings.local.json only (<reason>)` — and, if `<value>` is `accept`, an additional `WARNING:` line explains that Claude Code does not honor `accept` from that file alone, so messages will still be held.

`<reason>` ∈ `explicit SANDY_CROSS_SESSION_INBOUND` / `default: named session '<slug>' claims receives cross_session` / `default: feature <name[, name...]> declares receives cross_session` / `default: feature <name[, name...]> declares receives cross_session, but a <headless run|--remote run|--provision run> has no session to deliver into` / `default: no selected feature declares receives cross_session`. A skipped write to either target additionally logs its own `WARNING:` line naming why (invalid existing JSON, or, with no node/jq, a file the no-tool editor refuses: not one object, a duplicated key, an existing value that is not a string, etc.) and never touches that file. When `claude` isn't selected, a `SANDY_VERBOSE=1` info line says so.

**Residual.** Unlike the `:ro` workspace copy, the sandbox target is RW inside the container (required for `/plugin install` and other in-session settings writes), so it is the one placement where a compromised in-session agent could rewrite its own `crossSessionInbound` — reset on the next launch (same class of managed-key residual as `permissions.defaultMode`, #151), not mitigated mid-session.

**Symlink refusal (R2, 1.13.2).** Before either write, sandy walks every path component below the anchor (`$WORK_DIR` for the workspace target, `$SANDBOX_DIR` for the sandbox target) and **refuses the write if any component is a symlink**, naming the offending component:

```
WARNING: crossSessionInbound NOT written: .claude/settings.local.json traverses a symlink (.claude) -- refusing to write through it
```

The refusal is reported through the same `_written` flags as any other failure, so the log lines above already cover it. The check is a symlink-free-chain test rather than a canonicalize-and-compare containment test: the former needs no `realpath` (GNU-only) and, unlike canonicalization, it leaves the link **in place** for `_sandy_resolve_symlinks` (§ "Persistent symlink approval") to surface. `mkdir -p` is not the detector — it succeeds silently on a symlink-to-directory. Guarded by `run-tests.sh §129`.

**gitignore nudge.** When the workspace write to `.claude/settings.local.json` succeeds and the workspace is a git repo, sandy checks (via `git check-ignore`, or a literal `.gitignore` grep fallback when git is unavailable) whether the file is ignored, and prints a two-line warning if not — mirrors the `.gstack/` nudge (§ "Persistent state (gstack)" in `docs/DESIGN-NOTES.md`).

### C.3 `.claude.json` (User Setup State)

Stored at `$SANDY_HOME/sandboxes/<NAME>/claude/.claude.json` since 2.7.0 (#400). It is **not mounted on its own**: it is inside the `claude/` directory mount, and the container gets `CLAUDE_CONFIG_DIR=/home/sandy/.claude`, so Claude Code reads it from `~/.claude/.claude.json`. Claude Code computes its global config as `join(CLAUDE_CONFIG_DIR || homedir(), ".claude.json")`, and `settings.json`/`.credentials.json` keep their paths.

**Why it moved, and what actually fixed #400.** Through 2.6.x the file was a sibling, `$SANDY_HOME/sandboxes/<NAME>.claude.json`, bind-mounted as a single file. It now lives under the documented `claude/` mapping. The torn-file symptom ("Configuration error … contains invalid JSON" while `--start` reported ready) was **not** caused by that mount; measured, Claude Code's safe write works on both.

The cause was the **host replacing a file the previous container had used**: on macOS, the next container's first read of such a file can come back short, the new bytes at the old length (`test/spike/virtiofs-host-rewrite-spike.sh`: 3 of 20 relaunches after the container had merely read the file, 16 of 60 after it had written it; 0 of 20 with no host write in between; 0 of 60 when the host wrote a fresh name and the next container renamed it over the file itself), whether the host rewrote in place or by rename. Sandy merged keys into `.claude.json` at every launch, so every relaunch set this up.

Since 2.7.0 the host **never replaces a path a container has used**. Every per-launch change to a file in an agent home is written to `<target>.sandy-launch.<id>` beside it (`<id>` random per launch), dropped again when it turns out identical to the target in any JSON formatting, and otherwise moved onto the target by `user-setup.sh` inside the container before any agent starts. This covers `claude/.claude.json`, `claude/settings.json` (including the `crossSessionInbound` pin and the cmux hook merge), `claude/hooks/cmux-notify.sh`, `claude/statsig/`, `gemini/settings.json`, `codex/config.toml` and (2.13.0) `antigravity/gemini/antigravity-cli/settings.json` and `antigravity/gemini/antigravity-cli/cache/onboarding.json`. Files only the container reads (the marker's mount source, the composed agent args, the gemini effort file, the proxy config) get a fresh path under `$SANDBOX_DIR/launch/<id>/` instead; that directory and any staged leftovers are deleted at the start of the next launch. The generated agent images carry `LABEL sandy.launch_staging=1`; against an image without it (a deferred rebuild) the launch applies the staged files host-side, warns, and names `sandy --rebuild`. The one host-written file outside this rule is the workspace's `.claude/settings.local.json` (`:ro`, tighten-only). `run-tests.sh` §190 asserts the properties on the real pipelines.

**Migration (each launch with claude selected):**
- a symlink at `claude/.claude.json` is removed and named;
- a pre-2.7 sibling is moved in **once**, when `claude/.claude.json` does not exist yet;
- a sibling that reappears later is **left untouched** and named in a warning at every launch, so a write to the old path is never dropped silently.

**`--reset-sandbox` always keeps it.** That matches 2.6.x, where the sibling sat outside the reset's reach.

**Operators** who provision MCP servers by writing a top-level MCP server block into the file (§87) write `<sandboxes[].path>/claude/.claude.json`. It falls under the `claude/` → `~/.claude/` mapping in the host-side path contract (§4); sandy never touches that block.

**Seeding from host** (Node.js):
```javascript
let d = JSON.parse(fs.readFileSync(hostPath));
delete d.projects;  // strip host project paths
fs.writeFileSync(sandboxPath, JSON.stringify(d, null, 2) + "\n");
```

Falls back to `cp` if Node.js parsing fails.

**Fallback if no host copy exists**:
```json
{
  "tipsDisabled": true,
  "installMethod": "native"
}
```

**Post-seed merge**: Always ensures `tipsDisabled: true` and `installMethod: "native"` are set.

### C.4 `.credentials.json` (OAuth Credentials)

Loaded ephemerally from the host, never persisted in the sandbox.

**Expected structure for token expiry check**:
```json
{
  "claudeAiOauth": {
    "expiresAt": 1234567890000
  }
}
```

`expiresAt` is milliseconds since epoch. The refresh check uses `Date.now() + 300000 > expiresAt` (5-minute buffer).

### C.5 Channel `.env` Files

Plain `KEY=VALUE` format at `~/.claude/channels/<channel>/.env`:

```
TELEGRAM_BOT_TOKEN=<token>
```
or
```
DISCORD_BOT_TOKEN=<token>
```

Permissions: 600 (owner read-write only).

### C.6 cmux Notification Hook

Auto-generated at `~/.claude/hooks/cmux-notify.sh` when cmux is detected. Merged into `$SANDBOX_DIR/claude/settings.json` host-side during the seed regeneration (see §C.2):

```json
{
  "hooks": {
    "Notification": [
      {
        "matcher": "",
        "hooks": [
          {
            "type": "command",
            "command": "/home/sandy/.claude/hooks/cmux-notify.sh"
          }
        ]
      }
    ]
  }
}
```

The hook script emits `\033]777;notify;<title>;<body>\033\\` OSC sequences.

### C.7 `.update_check` Cache

Plain text file at `$SANDY_HOME/.update_check`:

```
<epoch_timestamp> <latest_version>
```

Example: `1711843200 0.8.0`. Stale after 86,400 seconds.

### C.7b Codex `config.toml` (seeded by sandy)

Written to `$SANDBOX_DIR/codex/config.toml` on first launch of a new sandbox with `SANDY_AGENT=codex`. Mounted into the container at `/home/sandy/.codex/config.toml`.

```toml
# Written by sandy on first launch. Safe to edit, but sandbox_mode must stay
# "danger-full-access" — sandy provides outer isolation; codex's Landlock
# sandbox does not nest cleanly in Docker containers.
sandbox_mode = "danger-full-access"

[notice]
hide_full_access_warning = true
hide_gpt5_1_migration_prompt = true
"hide_gpt-5.1-codex-max_migration_prompt" = true
hide_rate_limit_model_nudge = true
hide_world_writable_warning = true

# [projects."<workspace>"] trust_level = "trusted" appended at session start
# by user-setup.sh, where $SANDY_WORKSPACE is known.
```

The file is created exactly once per sandbox — re-runs preserve user edits. The `[notice]` list may grow upstream; sandy seeds all five documented keys as cheap insurance. Source-of-truth reference: `codex-rs/core/src/config.rs` in the openai/codex repository.

**`sandbox_mode` is additionally repaired by VALUE on every launch.** Creation is first-run only and its gate greps for the *key* `sandbox_mode`, so a file containing `sandbox_mode = "workspace-write"` satisfies that gate and would never be corrected. The gap became reachable when the codex directory went read-write (#238): the user — or codex itself — can edit `config.toml` in-session and the edit persists into every later launch. A non-full-access mode makes codex initialize its own Landlock sandbox **inside** sandy's container, which does not nest; commands then fail to spawn and codex falls back to its approval path, a symptom that reads like a sandy fault and is not one.

So each launch re-reads the file and, if the **top-level** `sandbox_mode` is present and is not `danger-full-access`, rewrites that one line and warns, naming the value it found. The repair is deliberately narrow, because this file is documented as user-editable:

- exactly one line is rewritten; everything else — `model`, `[notice]`, `[projects]`, any user additions — is preserved byte for byte;
- an already-correct file is left byte-identical, with no warning and no churn;
- a **profile-scoped** `sandbox_mode` (under a `[profiles.…]` header) is left alone: it applies only when that profile is selected, and silently rewriting a user's profile is a larger liberty than this repair is entitled to take;
- if the rewrite cannot be completed the original is kept and the failure is warned, rather than leaving a half-written config.

Guarded by `run-tests.sh §118`.

After the first session start, the file additionally contains the trust entry:

```toml
[projects."/home/sandy/dev/myproject"]
trust_level = "trusted"
```

Appended by `user-setup.sh` only if a matching `^[projects."<workspace>"]` line is not already present (idempotent).

### C.7b.1 Codex session activity (`SANDY_CODEX_ACTIVITY`, default `1`, 2.9.0)

With Codex in the launch and this passive-safe key enabled, sandy writes `$SANDBOX_DIR/launch/<id>/codex-policy/requirements.toml` afresh and mounts its directory read-only at `/etc/codex`. The file is readable under a restrictive host umask. Its only top-level table is `[hooks]`; it imposes no model, sandbox, approval, feature-flag or user-hook restriction. Existing user hooks remain separate.

```toml
[hooks]
managed_dir = "/usr/local/bin"

[[hooks.Interrupt]]
[[hooks.Interrupt.hooks]]
type = "command"
command = "/usr/local/bin/sandy-claude-activity --agent codex 2>/dev/null; exit 0"
timeout = 3
```

The same command is registered without matcher filtering for all twelve events: `SessionStart`, `SessionEnd`, `UserPromptSubmit`, `PreToolUse`, `PermissionRequest`, `PostToolUse`, `PreCompact`, `PostCompact`, `SubagentStart`, `SubagentStop`, `Stop`, and `Interrupt`. The 3-second timeout fits Codex's bounded shutdown/interrupt hooks. No user hook-trust bypass flag is added. Managed hook definitions are inline TOML, as specified by the [Codex hooks documentation](https://learn.chatgpt.com/docs/hooks) and the [0.164.0 managed hook loader](https://github.com/openai/codex/blob/rust-v0.164.0/codex-rs/hooks/src/engine/discovery.rs); `managed_dir` identifies the helper location, not a second JSON registration file.

The shared helper retains its legacy executable name and defaults to Claude when no arguments are supplied. It preserves **every C.2 version-1 field and meaning**, JSON serialization, retention, sequence numbering, locking, and file-safety behavior. Codex changes only `agent` to `codex` and keeps `session_name` null. Since 2.14.0 it stamps `launch_id` and `state_since` on each entry and `launch_id` at the top of the file exactly as C.2 describes, from the `SANDY_LAUNCH_ID` its hook inherits (when Codex does not pass it to a managed hook, `launch_id` is `null` and `--print-state` reads Codex activity as unknown). Files live in `~/.codex/activity/` (host: `<sandboxes[].path>/codex/activity/`); an explicit `CODEX_HOME` selects that home instead. `PermissionRequest` sets `waiting`; `Interrupt` sets `idle` without discarding background subagent IDs. Compaction events update the heartbeat without changing state. Other state and subagent transitions follow C.2. The helper prints nothing and always exits zero. Neither the record nor its timestamp proves process liveness; an abrupt kill may leave an old state.

`SANDY_CODEX_ACTIVITY=0` writes no policy or mount and prints one info line. A launch without Codex does neither. A recording launch checks the image's `sandy.agent_activity=1` label and warns if missing. Before executing Codex, its command builder checks `codex --version`: 0.164.0 is the **validated floor**, not a claim that every earlier release lacks hooks. Older or unrecognized versions warn. It also probes `codex features list`, including explicit `-c`/`--config` and `--enable`/`--disable` arguments (note that the translator drops an operator's `-c` token before codex runs, so only `--config`, `--enable` and `--disable` reach codex itself; see §12), and warns when hooks are disabled or their status cannot be read. Warnings do not prevent launching the agent. Sandy never pins `features.hooks=true`; an operator can disable hooks in Codex. An agent wrapper can change the configuration after this check, so its overrides are outside that diagnostic's scope.

**Measured on Codex 0.164.0, Linux arm64:** a bare PTY tool turn emitted `SessionStart → UserPromptSubmit → PreToolUse → PostToolUse → Stop`; Esc mid-tool emitted `Interrupt` with no `Stop`. A subagent emitted matched start/stop IDs on its parent's session. Graceful exit emitted `SessionEnd`. `codex exec`, including through an exec wrapper, emitted the normal sequence followed by `SessionEnd`. A scratch user config with `features.hooks=false` emitted no hooks. These probes used user-layer hooks and a temporary hook-trust bypass; they do not prove managed-layer loading. Host integration sections 2 and 9 check a fresh sandbox's managed hooks after a successful reply. Fresh TUI/daemon trust, feature-off behavior of the managed layer, and unchanged effective approval/sandbox/model settings require host acceptance. Unit and launch-policy tests are in §211; measurements and outstanding host checks are recorded in PR #488.

### C.7c Codex `auth.json` (api_key: ephemeral read-only overlay; oauth: persistent in the sandbox)

The two codex auth paths differ (`load_codex_credentials`; §11 has the full probe order). In every mode a symlink at `$SANDBOX_DIR/codex/auth.json` is removed first, with a warning.

- **api_key** (`OPENAI_API_KEY` set, `SANDY_CODEX_AUTH` is `auto` or `api_key`): sandy generates the file itself, in a fresh tmpdir, as `{"OPENAI_API_KEY":"<key>"}` (with `"` and `\` JSON-escaped) — the same shape `codex login --with-api-key` writes — and mounts it **read-only** over `/home/sandy/.codex/auth.json`. The tmpdir is removed on exit (cleanup trap); the key is never persisted to the sandbox. Required because codex 0.139+ no longer reads the env var for first-party auth.
- **oauth** (mode `auto` or `oauth`, no api-key path taken): **no overlay**. If the sandbox already holds a non-empty `$SANDBOX_DIR/codex/auth.json` (from an in-container `codex login` or `sandy --login codex`), that file is used and the host's is ignored. Otherwise, when the host has `~/.codex/auth.json`, sandy copies it to `$SANDBOX_DIR/codex/auth.json` (mode 600), inside the writable `~/.codex` mount, where it **persists** across launches and codex can refresh or replace it. It is never copied back to the host. Schema is opaque to sandy.
- A `sandy --login codex` session (E.13b) mounts no overlay and seeds nothing.

### C.7d Antigravity `antigravity-cli/settings.json` (`modelProvider`, managed; 2.13.0, #611)

`$SANDBOX_DIR/antigravity/gemini/antigravity-cli/settings.json` (`~/.gemini/antigravity-cli/settings.json` in the container) is agy's own settings file. Sandy manages exactly one top-level key in it, on every launch that selects antigravity (`_sandy_agy_settings_sync`):

- `"modelProvider": "gemini"` is set under `SANDY_ANTIGRAVITY_AUTH=api_key` (agy uses `GEMINI_API_KEY` only together with it);
- it is **removed** under every other mode and in a `--login` session, so a value left by an earlier `api_key` launch, or planted by the agent, cannot move a later session onto the key (or skip the sign-in). Other keys (`trustedWorkspaces`, ...) are kept.
- The write is **staged** (`_sandy_stage_begin` / `_sandy_stage_commit`, C.3): `<target>.sandy-launch.<id>`, created exclusively with mode 0600, dropped when identical, renamed into place by `user-setup.sh` (its loop and the host's leftover sweep and fallback apply cover `antigravity-cli/`). `antigravity-cli/` is created (one `mkdir`, never `-p`) only when the key must be written.
- **Links.** A symbolic link at `antigravity-cli/` or at its `settings.json` is removed with a warning (`_sandy_agy_unlink_planted`), never read or written through; its target is untouched. A link at the token file is not counted as a sign-in.
- **Writers.** node, else jq, else (no tool) the awk `_sandy_json_set_top`, which can set but not delete: on such a host a file holding a top-level `"modelProvider"` that must go **refuses the launch** (all launch kinds, `.fatal` under the supervisor), naming the file and the fix (install node or jq, or delete the entry). A file that is not a JSON object also refuses, as does a non-regular file where `settings.json` must be written. A refused launch writes nothing and starts no container.

### C.7e Antigravity first-run seeds (2.13.0, #611)

Rows of `_sandy_agy_seed_rows` (`REL|KIND|KEY|VALUE`; REL is under `$SANDBOX_DIR/antigravity/gemini`, i.e. agy's `~/.gemini`):

| REL | KIND | KEY | VALUE |
|---|---|---|---|
| `antigravity-cli/cache/onboarding.json` | `json-managed` | `onboardingComplete` | `true` |
| `antigravity-cli/settings.json` | `json-array-add` | `trustedWorkspaces` | `@WORKSPACE@` |

- `json-managed`: the top-level KEY is set to the JSON literal VALUE on every launch, whatever it holds; other keys are kept. A file that is not a JSON object is replaced by `{KEY: VALUE}` with a warning (it is agy's own state, only for such files; no managed row may target `settings.json`).
- `json-array-add`: the string VALUE (`@WORKSPACE@` = the container workspace path) is added to the top-level array KEY, which is created when absent; an entry already there is not added twice; a file that is not a JSON object, or a KEY that is not a list, is a seed failure (never replaced: it is the user's file).
- Writers: node, else jq, else the awk `_sandy_json_set_top` / `_sandy_json_array_add_top` (no-tool; the latter takes a value matching `[A-Za-z0-9_.:@/+ -]*`, else the seed fails naming node or jq).
- Each write goes through the staged copy (C.3, C.7d: when an earlier writer staged the same target in this launch the seed edits that copy), mode 0600, dropped when identical. Directory components are walked one at a time from the home (`mkdir` of a missing one, never `-p`); a link at a component or at the target is removed with a warning; a target that is not a regular file is a seed failure. The staging lists (host sweep, host fallback apply, container rename loop) cover `antigravity-cli` and `antigravity-cli/cache`, and the host sweep and fallback apply skip a directory with a link on the way.
- Headless launches write no seed. A seed failure refuses an unattended launch (exit `1`, `.fatal`) and warns on a terminal (§4).

### C.8 `.skill_version_<pack>` Cache

Plain text file at `$SANDY_HOME/.skill_version_<pack>`:

```
<version_or_sha>
```

Example: `a1b2c3d4e5f6` (commit SHA) or `v1.2.3` (release tag). Updated whenever a newer version is resolved from GitHub.

### C.8a `$SANDY_HOME/decide-with-me/` (decide-with-me cache, 2.15.0, #705)

Private to sandy, like `.skill_version_<pack>`. The directory is `0755` and never a link:

```
<sha256>.md   0644; content-addressed copies of skills/decide-with-me/SKILL.md (the one in use, and at most one previous)
current       "<sha256> <tag>\n": the copy in use and the first release tag seen with that content
checked       "<tag>\n": the last release tag looked up and fetched successfully
```

Every write is `mktemp` in that directory, then `mv -f`. A copy is accepted for a Dockerfile only when the directory and `current` are not links, `current` is `<64 lowercase hex> <tag>` with a tag passing the tag rule (§17), `<sha256>.md` passes the validation of §17 and its sha256 equals its name; anything else warns (`refused the cached copy <path>: <why>; the Claude image is built without the skill`) and is not used. A missing `current` is silent. The previous copy is kept because a launch that generated its Dockerfile just before a refresh still copies it.

### C.8b `$SANDY_HOME/sitrep/` (sitrep cache, 2.17.0, #746)

The same layout, rules and refusal warnings as C.8a, for `skills/sitrep/SKILL.md` (the validation adds the heading line of §17). Every `$SANDY_HOME/<name>/` for `decide-with-me` and `sitrep` is built by the same functions.

### C.9 `sandy-session.json` (Self-Attestation Marker)

`workspace` is also published per running container by `sandy --print-state` as `running_containers[].container_workspace_path` (2.14.0, #689). It is read, in bash with no process, from the per-launch copy `launch/<id>/sandy-session.json` that the container's `sandy.launch_id` label names, and re-validated (absolute, at most 4096 bytes, well-formed UTF-8, no control byte, quote or backslash, no empty, `.` or `..` component, no trailing `/`); anything else, or no copy, is `null`. It is never computed from the mount rule. See SPEC_INTROSPECTION.md.

Written to `$SANDBOX_DIR/sandy-session.json` on every launch (the host-side copy `--print-state` reads) and bind-mounted read-only at `/etc/sandy-session.json` from a per-launch copy, `$SANDBOX_DIR/launch/<id>/sandy-session.json` (#400: a path no container has seen; see Appendix E.16a). The single authoritative in-container proof that the agent is inside sandy.

**Mode (#512).** Both copies are exactly `0644`, whatever the caller's umask. The marker is composed in a temp file, `chmod 0644` before the rename into place, so the published path is never group- or world-writable, not even briefly. If that chmod fails, the launch is refused before anything is mounted or run: `error` names the file and chmod's own reason, then says `Nothing was started.`, the `.fatal` marker is written (a `--start` client exits 6) and sandy exits 1. The per-launch copy is `chmod 0644` after its `cp`; if the copy or that chmod fails, sandy removes the half-made copy, warns `Could not prepare this launch's own copy of the session marker; mounting <host copy> (mode 0644) at /etc/sandy-session.json instead.` and mounts the host-side copy. The mount stays `:ro`.


```json
{
  "schema": 1,
  "sandy_version": "0.14.1-dev-a1b2c3d",
  "egress_mode": "off",
  "workspace": "/home/sandy/dev/myproject",
  "sandbox_name": "myproject-a1b2c3d4",
  "host_uid": 501,
  "host_gid": 20,
  "launched_at": "2026-06-11T12:00:00Z",
  "session_nonce": "3f1c…",
  "effort": "high",
  "permission_mode": "bypassPermissions",
  "cross_session_inbound": "refuse",
  "cross_session_inbound_source": "explicit",
  "agents": ["claude"],
  "brief_dir": "/opt/sandy/brief",
  "image": {"name": "sandy-project-myproject-a1b2c3d4", "id": "sha256:9f2e…", "project_layer": true},
  "agent_args": {"claude": [{"feature": "notify", "args": ["--mcp-config", "/opt/sandy/features/notify/mcp-servers.json"]}]},
  "agent_args_composed": {"claude": [{"flag": "--append-system-prompt-file", "policy": "concat", "composed": true, "from": ["feature 'policy'", "feature 'notify'"], "path": "/opt/sandy/agent-args/claude.append-system-prompt-file.md"}]},
  "agent_wrappers": {"codex": {"feature": "notify", "path": "/opt/sandy/features/notify/codex/launch"}},
  "feature_entries": {
    "notify": {"path": "/opt/sandy/features/notify/relay"},
    "sync-daemon": {"path": "/opt/sandy/features/sync-daemon/watch"}
  },
  "offline": false,
  "cred_mode": "oauth-token",
  "credentials": {"claude": {"kind": "oauth-token", "fingerprint": "3fa1c09e", "label": "corp", "since": "2026-10-12T00:00:00Z"}},
  "github": {"account": "rappdw", "reason": "can push to example-org/example"},
  "claude_sessions": [{"slug": "release-captain", "name": "Release Captain", "receives": ["cross_session"]}]
}
```

| Field | Meaning |
|---|---|
| `schema` | Marker schema version (currently `1`; `effort`, `permission_mode`, `cross_session_inbound`, `cross_session_inbound_source`, `cred_mode`, `credentials`, `github`, `sandbox_name`, `agents`, `image`, `agent_args`, `agent_args_composed`, `feature_entries` and `offline` are all additive fields). `handoff_relay` and `relay.slot` were removed in 2.2.0 (#355); that removal moved `--print-state`'s `schema_version` to `3`. `relay{}` itself — every field — and its two `feature_entries.<name>` companions, `relay_alias` and `disabled_by`, were removed in 2.6.0 (#382, decisions 1-2), moving `schema_version` to `4`, which is the signal a host-side consumer reads. |
| `sandbox_name` | The sandbox slug, `<basename>-<sha8>` — the name of this sandbox's directory under `$SANDY_HOME/sandboxes/` (1.15.0, #303). Previously unavailable in-container and **not derivable**: `SANDY_PROJECT_NAME` is the raw workspace basename while the slug is `tr -cd 'a-zA-Z0-9._-'`-filtered, so it is lossy in both directions, and sandy passes no `--hostname`. Also exported as `SANDY_SANDBOX_NAME`, but this `:ro` copy is authoritative. Spelled to match `WORKSPACE.json`. |
| `sandy_version` | Full version incl. git short hash (`sandy_full_version()`). |
| `egress_mode` | Resolved posture: `off` \| `permissive` \| `strict`. |
| `workspace` | Container-side workspace path (matches `SANDY_WORKSPACE`). |
| `host_uid` / `host_gid` | Host identity sandy mapped the container to. |
| `launched_at` | UTC ISO-8601 launch timestamp (host clock). |
| `session_nonce` | Per-launch random hex; printed host-side under `SANDY_VERBOSE!=0` so an external verifier can match the file to a specific launch. Not exported as an env var. |
| `effort` | Reasoning effort sandy PINNED via `SANDY_EFFORT` (JSON string, e.g. `"high"`), or `null` when sandy did not pin it (agent ran at its own default). It is the **sandy-level** value: since 2.4.0 (#116) it also applies to codex, where each level maps to its codex namesake, and since 2.7.0 to grok, where `max` is clamped to `xhigh`, and to gemini, through a read-only system settings file (Appendix B.10) — so in a combo one value describes every pane that received it; a launch with none of claude, codex, grok, gemini, mirror or antigravity records `null`. Makes a run's effort provable after teardown (1.6.0). |
| `permission_mode` | Permission mode sandy PINNED into settings.json for the claude agent this launch: `"bypassPermissions"` when `SANDY_SKIP_PERMISSIONS=true` (the default), or `null` when it did not (skip off, or claude isn't in `SANDY_AGENT`). Reflects what sandy pinned at launch, not necessarily what's in effect right now — see the settings.json seed step (§C.2) and the session-end drift notice (§9) for why (#151). |
| `cross_session_inbound` | (1.10.0) The `crossSessionInbound` value sandy actually wrote this launch (`"accept"` \| `"hold"` \| `"refuse"`), or `null` when neither of the two write targets (§C.2a) succeeded (claude isn't in `SANDY_AGENT`, or both writes failed and a warning was printed). Does not distinguish which of the two targets received it — see the launch-time log line for that. See §C.2a. |
| `cross_session_inbound_source` | (2.4.0, #380) WHY `cross_session_inbound` resolved to that value: `"explicit"` (an operator-set `SANDY_CROSS_SESSION_INBOUND`) \| `"feature:<name>"` (the first, in sorted feature-directory order, SELECTED feature manifest declaring `"receives": ["cross_session"]`) \| `"default"` (neither an explicit value nor a declared need — includes both the case where nothing at all declares the need, and the criterion-8 case where a need WAS declared but this run is headless/`--remote`/`--provision` and has no session to deliver into). JSON `null`, mirroring `cross_session_inbound`'s own convention, exactly when that field is also `null`. `"relay-legacy"` (the pre-2.4.0 rule: no feature declares the need, but a feature `entry` will start) was a valid value from 2.4.0 through 2.5.x — announced for removal in README's `## Deprecated` table in 2.5.0 (#382) — and was **removed in 2.6.0** (decision 6): a marker written by 2.6.0+ sandy never produces it; only a marker written by an older sandy still on disk can carry it. Additive; `schema_version` does not move. |
| ~~`handoff_relay`~~ | **Removed in 2.2.0 (#355).** (1.10.0) Was a bool: whether `SANDY_HANDOFF_RELAY` was forwarded this launch. `relay.source` other than `"none"` carried the same fact — criterion 7 still holds, so it meant the relay was started or the session never came up. |
| ~~`relay.source`~~ | **Removed in 2.6.0 (#382, decisions 1-2), along with `relay{}` itself.** (2.1.0, #345) Was which producer supplied the relay this launch: `explicit` \| `slot` \| `manifest` \| `none`. `feature_entries.<name>` below is where every entry is now reported, uniformly, with no producer distinction. `explicit` and `slot` had both already stopped occurring in 2.2.0 (#354 removed `SANDY_HANDOFF_RELAY` as an operator-settable config key, the only source of `explicit`; #355 removed the `relay-bin/` slot); #382 decision 3 later made `SANDY_RELAY` a hard error too, and decisions 4-5 removed the internal `SANDY_HANDOFF_RELAY` channel, so by 2.6.0 nothing distinguishable by `source` remained to report. |
| ~~`relay.path`~~ | **Removed in 2.6.0, with `relay{}`.** Was the **container** path of the executable the supervisor was told to start. `feature_entries.<name>.path` is the replacement, per entry. |
| ~~`relay.disabled_by`~~ | **Removed in 2.6.0 (#382, decisions 1-2), with `relay{}`.** In 2.5.x recorded which config source had set `SANDY_RELAY=0` for the relay-designated entry (JSON `null` when it had not been disabled). Removing it in the same bump as `relay{}` was an operator decision (#382 decision 1) to bundle a companion field rather than deprecate it on its own — it never appeared in README's `## Deprecated` table separately, and by the time #382 decision 3 made `SANDY_RELAY=0` a hard error, nothing was left that could still set it. |
| `image` | (2.7.0, #295) WHICH image this launch ran, as `{name, id, project_layer}` on ONE line: `name` is the tag handed to `docker run` (`sandy-claude-code`, `sandy-full`, `sandy-skills-<packs>`, or `sandy-project-<sandbox>`); `id` is the `sha256:` id that name resolved to when the marker was written, or JSON `null` when docker could not answer (never a guess); `project_layer` is `true` iff the per-project `.sandy/Dockerfile` layer is the image that ran. **`project_layer: false` in a workspace that has a `.sandy/Dockerfile` is the fallback, recorded**: the approval gate uses the agent image on a decline or an unanswerable (non-TTY, e.g. a `--start` supervisor) prompt, and until this field nothing on disk said which image ran — the only in-container check was observing the layer's effects. Always an object, never a deliberate `null` (the `--print-state` `marker` rule, SPEC_INTROSPECTION.md). Read back per sandbox by `--print-state` as `image`. Additive; `schema_version` does not move. |
| `agent_args` | (2.1.0, #348) Launch arguments a **feature manifest** contributed this launch, keyed by agent name, each entry naming the feature that supplied it. Emitted on ONE line so a host-side reader can take it with a single match anchored on its own key. Recorded **post-filter** — a dropped mode flag is not reported as applied — and only for agents this launch actually ran. **Three states, never collapsed:** field ABSENT = a sandy predating it, which cannot answer; `{}` = sandy looked and no feature contributed; populated = exactly what was applied, and by whom. Rounding absent to "none applied" would report a configured fleet as unconfigured (same `None`-vs-`[]` rule as `agent_args_files`). LAST LAUNCH, never next launch: a sandbox whose manifest changed reports the old value until it relaunches. **It records what was PASSED and cannot answer whether it took effect — see `agent_args_composed`.** |
| `agent_args_composed` | (2.3.0, #363) What sandy did about **two or more contributors of the same flag** that the agent's parser reads only once, keyed by agent. Each entry: `flag`, `policy` (`concat`\|`report`), `composed` (bool), `from` (contributor labels, in the order sandy passed them) and `path` (the container path of the merged file, or `null`). `composed: false` means the collision was detected and REPORTED but the argv was left alone — either the flag replaces rather than appends (`report`), or a value was under no mount sandy made and therefore unreadable to it. Same three states as `agent_args`: ABSENT = a sandy predating the field; `{}` = looked, no collision; populated = what happened. **This is the field that answers "can the contribution have taken effect"**, which `agent_args` structurally cannot. |
| `agent_wrappers` | (2.9.0) The feature `agent_wrapper` each agent's interactive pane ran through this launch, keyed by agent: `{feature, path}` (`path` is the container path). Only agents this launch ran, and only when the launch was wrapped: headless, `--remote` and `--login` launches are never wrapped and record `{}`. Same three states as `agent_args`: absent = a sandy predating the field, `{}` = nothing wrapped, populated = what ran. One line, read back by `--print-state`. |
| `feature_entries` | (2.4.0, #381) Every feature manifest `entry` this launch adopted, keyed by feature name. Each entry: `{path}` — **launch INTENT only**: the marker is written before `docker run`, so it cannot know whether an entry actually started (that is `--print-state`'s `feature_entries.<name>` object, which adds the LIVE fields `state`/`restarts`/`executable_present`/`state_dir`). `path` is the container path. As of 2.6.0 (#382, decisions 1-2) this is the ONLY field per entry: `relay_alias` and `disabled_by` are removed along with `relay{}` itself — there is no longer a designated entry for `relay_alias` to point at, and no longer a way to disable an entry for `disabled_by` to record (decision 3 made `SANDY_RELAY=0` a hard error). A marker written by a pre-2.6.0 sandy can still carry both keys on disk; `--print-state` still reads such a marker back correctly (§172(7i)/(7j)). Same three states as `agent_args`: ABSENT = a sandy predating the field; `{}` = no feature declared an entry (or every declared one was skip'd by the manifest itself, which is a different, earlier stage than this field covers); populated = every adopted entry. Every entry, including what used to be the relay-designated one, is reported here identically — there is no separate top-level object any more. |
| `claude_sessions` | (2.9.0) The named Claude sessions (`.sandy/sessions/`) this launch **declared**, as `[{slug, name, receives}]` on ONE line, or `[]` when none applied (never `null`). Launch intent only: whether each came up is runtime state the container writes to `~/.claude/.sandy-sessions.tsv`, which `--print-state` reports beside this as `claude_sessions.status`. |
| `offline` | (2.4.0, #219) `true` when `SANDY_OFFLINE=1` / `--no-update-check` suppressed the update lookups this launch (B.3), so a run launched on a possibly-unpatched agent **by choice** is provable after the fact. `false` otherwise. Absent = a sandy predating the field. |
| `brief_dir` | (2.17.0, #744) The in-container directory an agent writes its status brief into, `/opt/sandy/brief` (Appendix C.11). Present on every marker a 2.17.0 or later sandy writes; absent means a sandy that predates the feature; never `null`. |
| `cred_mode` | Worst Claude credential actually present in the container (#130): `profile` (1.11.0 — one Anthropic Console profile from `ant auth login`, workspace-scoped; everything else withheld) \| `profile-access-only` (1.12.0 — that profile with its `refresh_token` stripped under `SANDY_SUSPICIOUS`, so it dies at `expires_at`) \| `oauth-token` (long-lived env token) \| `access-token-only` (refresh token stripped under `SANDY_SUSPICIOUS`) \| `full` (complete OAuth file incl. refresh token) \| `api-key` \| `none`. Tested in that order — first match wins, and under `profile` a host `CLAUDE_CODE_OAUTH_TOKEN` may still be *set* (it is withheld at the forwarding site), so the profile test comes first. States blast radius, not intent; recorded every launch. |
| `credentials` | Which credential each agent used, for the ones that name no account of their own (2.9.0): `claude` when `cred_mode` is `oauth-token` or `api-key`, `codex` when codex ran on an `OPENAI_API_KEY` (the ephemeral `auth.json`). Each is `{kind, fingerprint, label, since}`: `fingerprint` is the first 8 hex digits of the secret's sha256 (what `sandy --fingerprint-token` prints); `label` is the operator's name for that fingerprint from `$SANDY_HOME/credential-labels` at launch, by the same rules `--accounts` uses, and is left out when there is none (so an in-container tool can name the credential without the host file being mounted); `since` is when sandy saw that credential start: this launch if the previous marker named a different fingerprint, a different `cred_mode`, or no marker existed; carried forward if the fingerprint is unchanged; left out when it cannot be known (a previous marker from before this field with the same `cred_mode`). An account login and a profile are not fingerprinted: they rotate, and Claude Code records their account. `{}` when there is nothing to record, never `null`. Read by `--accounts`. |
| `github` | The gh account sandy made active in the container and why (2.9.0): `{"account": "<user>", "reason": "<SANDY_GH_ACCOUNT \| only account \| owns origin \| can push to <owner>/<repo> \| host active account>"}`, chosen on the host before this file is written (§10 step 7). `{}` when the host has no gh accounts or none could be chosen, never `null` (§177). |

`feature_entries.<name>.state_dir` is **not** a marker field: it is `--print-state`-only (2.2.0, #353, generalized per-entry 2.6.0 #382 decisions 1-2, 4-5) — the HOST directory holding `.state` and `supervisor.log` (`$SANDBOX_DIR/feature-state/<name>`, or `$SANDBOX_DIR/relay-state` when reading back an OLD marker's `relay_alias:true` entry that has not relaunched since — the RECOMMENDED compat fallback, §172(7i)/(7j)). Note the frame: `feature_entries.<name>.path` is a CONTAINER path, `state_dir` a HOST path. Live entry state (`state`, restarts, last exit) is likewise `--print-state`-only, because the marker is written before `docker run` and can record only launch intent.

Because the file is a `:ro` bind mount, a committed workspace `.sandy/config` cannot forge it. In-container tooling (the `sandy-isolation-test` kit, CI) should assert on this file rather than on env vars or uid/cap heuristics.

---

### C.10 `$SANDY_HOME/features/<f>/selected.json` (feature selection record, stable, 2.17.0, #740)

A published contract: a host tool that cannot run sandy (no subprocess) reads this file to learn which sandboxes a feature was selected for and which sandboxes sandy has removed. Written by sandy alone, replacing the file atomically (a temp file and a rename) at each launch (`_sandy_fm_apply`, never on `--dry-run`) and each `--remove-sandbox`; a hand edit is overwritten at the next write. The files sandy keeps beside it (`.selected/`, `.removed/`) are private. Stability is documented in `SPEC_INTROSPECTION.md` ("Feature selection record").

```json
{
  "schema": 1,
  "note": "<sandy's explanation, see below>",
  "selected": [
    {"slug": "myrepo-a1b2c3d4", "at": "2026-12-23T08:00:00Z"}
  ],
  "not_selected": [
    {"slug": "scratch-0f0f0f0f", "why": "sandboxes exclude 'scratch-*' matched", "at": "2026-12-22T17:30:00Z"}
  ],
  "removed": [
    {"slug": "myrepo-a1b2c3d4", "at": "2026-12-20T10:00:00Z"}
  ]
}
```

| Member | Meaning |
|---|---|
| `schema` | `1`. Moves only for a change that is not additive (a member removed, renamed or given a new meaning). Readers need not read it. |
| `note` | Free text for humans. Not parsed; may change in any release. |
| `selected[]` | `{slug, at}`: the last launch of that sandbox selected the feature, at `at`. |
| `not_selected[]` | `{slug, why, at}`: the last launch did not; `why` names the rule that decided. |
| `removed[]` (2.17.0) | `{slug, at}`: `sandy --remove-sandbox` started removing that sandbox at `at`, and the feature's selection record or instance tree named it then. Kept 30 days. Always present (`[]` when empty); a sandy older than 2.17.0 omits the member. |

Rules:

1. Readers MUST ignore members they do not know, at the top level and inside entries. New members are additive and do not move `schema`.
2. `at` is UTC, `YYYY-MM-DDTHH:MM:SSZ`. In `selected` and `not_selected` any other string (sandy writes `?` when the host clock cannot be read) means the time is unknown. A `removed` entry's `at` is always in that format.
3. A slug appears at most once across `selected` and `not_selected`, and at most once in `removed` (the latest removal). Entry order carries no meaning.
4. A slug in both `removed` and `selected` (or `not_selected`) is normal: the sandbox was removed and a workspace at the same path was launched again (a slug is `<basename>-<first 8 hex of sha256 of the path>`, so the same path gives the same slug). Compare the two `at` values.
5. The file carries no workspace path.
6. A removal entry is kept 30 days whatever later launches do, and dropped at the next write of that feature's `selected.json` (any launch or removal) once it is older. Nothing else sweeps it.
7. A `removed` entry is written before anything of that sandbox is deleted (the sandbox directory, the feature's instance tree, the selection record), so a removal that stops partway (a crash, or exit 1 on a tree it could not delete) still leaves its entry. If the entry cannot be written, or `selected.json` cannot be published, `--remove-sandbox` exits 1 naming the cause and deletes nothing of that sandbox; running it again completes the removal and rewrites the entry with the new instant. `--reset-sandbox` and `--dry-run` write nothing. All three selectors (default/`--workspace`, `--sandbox`, `--orphans`) write.

A feature gets an entry only when its `instances/<slug>` or `.selected/<slug>` exists at that moment. Every feature directory is still re-rendered by a removal, so its file gains `"removed": []`.

### C.11 Status brief `<agent>.json` (stable, 2.17.0, #744)

What an agent says it is working on, written by the agent and read by `sandy --print-briefs`. Sandy mounts one directory per sandbox, `$SANDBOX_DIR/brief/`, read-write at `/opt/sandy/brief` in every agent container, exports its path as `SANDY_BRIEF_DIR`, and records it in the session marker as `brief_dir` (Appendix C.9). A writer finds the directory from either, preferring the marker, and writes one file per agent: `<brief_dir>/<agent>.json`, where `<agent>` is one of the names in `--print-schema`'s `agents[]` (`claude`, `gemini`, `codex`, `opencode`, `grok`, `mirror`, `antigravity`). A file with any other name is never read. The file holds one JSON object, UTF-8, with no byte order mark:

```json
{
  "v": 1,
  "goal": "Move the billing service to the new queue",
  "needs_you_text": "Choose between the two retry policies",
  "needs_you": "blocking",
  "done": "Ported the producer",
  "now": "Porting the consumer",
  "next": "Run the load test",
  "updated_at": "2026-12-23T14:00:00Z"
}
```

| Member | Meaning |
|---|---|
| `v` | The number `1`. A file whose `v` is anything else (absent, `2`, `"1"`) is refused with reason `unsupported_version`. A writer raises it only for a change a v1 reader cannot take as it is. |
| `goal`, `needs_you_text`, `done`, `now`, `next` | Free text, each a string. Anything that is not a string reads as unknown (`null`). |
| `needs_you` | Exactly `"nothing"`, `"blocking"` or `"when_convenient"`. Anything else reads as unknown (`null`). |
| `updated_at` | `YYYY-MM-DDTHH:MM:SSZ`, UTC; 1 to 9 fraction digits are accepted and dropped. Anything else reads as `null`. |

Readers and writers: **a reader MUST ignore unknown members**, and a writer may add them (they are never published). Writers should replace the file in one step (write a temporary name in the same directory, then rename it); a reader never waits for a write.

**What `sandy --print-briefs --json [--workspace PATH]` guarantees** (the document is `{"schema_version": 4, "briefs": [...]}`, one element per file found, in every sandbox or in PATH's only; order carries no meaning):

- It reads only the seven fixed names, opening each with `O_NOFOLLOW|O_NONBLOCK` in one step and judging the open descriptor with `fstat`: a link, a FIFO, a directory or a device is never read, and nothing waits. It reads at most 8192 bytes, then parses strict JSON with node (a host without node reports every file as `no_parser`). It makes no Docker call, takes no lock and loads no configuration.
- Every text field it publishes is well-formed UTF-8 (a lone surrogate or an invalid byte becomes U+FFFD) with no control character: C0, DEL, C1, U+2028, U+2029 and the bidirectional embedding, override and isolate controls each become one space. A field is cut on a code-point boundary at 300 bytes, and the five fields together at 1000 bytes (taken in the order `goal`, `needs_you_text`, `done`, `now`, `next`; once the total is reached the rest are `""`).
- An element's members, in order: `sandbox` (the sandbox name), `agent`, `session` (the session the brief belongs to: today always the sandbox name, one session per sandbox), `updated_at`, `mtime` (the descriptor's modification time, UTC seconds; `null` when the file was never opened), `needs_you`, `fields` (the five keys, each a string or `null`), `truncated` (a field or brief cap cut text, or the file was over 8192 bytes and its first 8192 still parsed) and, **only** when the file could not be used, `reason`; the other members are then `null` (`truncated` `false`). Consumers MUST accept a `reason` they do not know.

| `reason` | when |
|---|---|
| `link` | the file is a symbolic link |
| `not_regular_file` | a FIFO, directory, device or socket |
| `unreadable` | any other open or read error |
| `too_large` | over 8192 bytes, and the first 8192 do not parse |
| `not_json` | not strict JSON, including an empty file and a byte order mark |
| `not_object` | JSON, but not an object |
| `unsupported_version` | an object whose `v` is not the number `1` |
| `no_parser` | the file exists but node is not on `PATH` |
| `reader_failed` | node did not finish within its bound (10 s), failed, or printed nothing for this file |

A sandbox whose `brief` (or the sandbox entry itself) is a link, or whose `brief` is not a directory, gets no element and one `[sandy] WARN:` line on stderr. A sandbox with no `brief` directory, or one with no file, gets nothing.

#### Writing a brief with `sandy-brief` (2.17.0, #745)

`/usr/local/bin/sandy-brief` (mode 0755, in `Dockerfile.base`, so in every agent image; Appendix A.1) writes the file for an agent. The brief is **one JSON object on stdin**; with `--help` or `-h` it prints its usage and exits `0`; any other argument is exit `2`.

```sh
sandy-brief <<'EOF'
{"needs_you": "blocking", "goal": "Move the billing service to the new queue", "now": "Porting the consumer"}
EOF
# sandy-brief: wrote /opt/sandy/brief/claude.json
```

- **Target.** `<brief_dir>/<agent>.json`. `brief_dir` is the marker's `brief_dir` (the session marker, C.9) when it names a directory, else `SANDY_BRIEF_DIR`; a marker that names a missing directory is an error, never a fallback, and the directory is never created. The agent is `SANDY_PANE_AGENT` (it must be one of the seven names), else `SANDY_AGENT` when it names exactly one agent. In a combo pane `SANDY_PANE_AGENT` is that pane's own agent, so each agent writes its own file; where neither names one agent (a user window in a combo) it refuses. No target is exit `3`.
- **Checks** (every problem is reported, then exit `1` with `nothing written`): the input is at most 65536 bytes of strict UTF-8 and strict JSON (`NaN`, `Infinity`, duplicate keys and a byte order mark are refused); one object; no member other than `v`, `goal`, `needs_you_text`, `needs_you`, `done`, `now`, `next`, `updated_at`; `v` absent or the number `1`; **`needs_you` required** and one of its three values; each text field absent, `null` or a string, with no control character (C0, DEL, C1, U+2028, U+2029, the bidirectional controls: a field is one line) and no lone surrogate. A given `updated_at` is ignored.
- **Caps.** Text over 300 bytes a field, then over 1000 bytes for the five fields together (in the reader's order), is cut on a code-point boundary with a `sandy-brief: warning:` line on stderr, exit `0`. These are the reader's own rules, so what the helper writes is read back unchanged and with `truncated` `false`.
- **Stamp.** `updated_at` is `date -u +%Y-%m-%dT%H:%M:%SZ` run by the helper, or `null` (with a warning) when the clock cannot be read; the file is still written.
- **Write.** One line, members in the order of the example above, all five text members present (`null` when absent). A temporary file in the brief directory, mode `0644`, is renamed over `<agent>.json`: a reader sees the old file or the new one whole, and a link at that name is replaced, never written through. A failure is exit `4` with the old file untouched.
- **Exit codes.** `0` written; `1` input refused; `2` usage (an argument, or stdin is a terminal); `3` no target; `4` the write failed.

A Claude session whose prompts are off (`SANDY_SKIP_PERMISSIONS=true`, the marker's `permission_mode` `bypassPermissions`) is told to run this at the end of every turn that did work (2.17.0, #746; C.2 "status brief instruction").

The host read is unchanged and trusts nothing the helper did: all agents share one uid, and any process may write the file directly, which stays supported. Stdin is the only input form.

**Trust.** A brief is the agent's claim, display text, never a verdict sandy makes. All agents of a sandbox run as one uid and share the directory, so any process in the container can write any agent's file; a stale file stays until its agent replaces it (`updated_at` and `mtime` say how old it is). Sandy never deletes or rewrites a brief. `--print-state`'s `activity` is sandy's own measurement and is unrelated: a consumer may show both, and sandy never merges them. `--print-state` reads no brief.

---

## Appendix D: Platform-Specific Behavior

Sandy runs on both Linux and macOS. The following sections document every point where behavior diverges.

### D.0 Host shell: bash 5 or newer

| Aspect | Linux | macOS |
|---|---|---|
| Interpreter | first `bash` on `PATH` (`sandy` and `install.sh` start with `#!/usr/bin/env bash`) | same |
| Required version | bash 5 or newer | bash 5 or newer; `/bin/bash` is 3.2.57 and unsupported, so install Homebrew's (`brew install bash`) and put it ahead of `/bin` on `PATH` |
| Typical default | bash 5 | bash 3.2 (`/bin/bash`) unless Homebrew bash is installed |
| Userland | GNU coreutils, sed, grep, awk | BSD; host-side code uses only forms both accept (no `timeout`, `stat -c`, `sed -i` without a suffix, `date -d`, `realpath`, `setsid`, …) |

**Under bash < 5, sandy re-runs itself under a bash 5 or refuses (decided 2026-11-24, replacing 2026-11-21's "requirement only").** sandy no longer parses under bash 3.2, so the first lines of the file are a guard written for bash 3.2 (plain `[ ]`, `BASH_VERSINFO`, `type -ap`; bash runs each top-level command as it reads it, so it runs before the parser reaches the rest). With `BASH_VERSINFO[0] < 5` it tries `/opt/homebrew/bin/bash`, `/usr/local/bin/bash`, then each `bash` on `PATH` (`type -ap bash`) other than the running `$BASH`, takes the first regular executable file for which `<it> -c '[ "${BASH_VERSINFO[0]}" -ge 5 ]'` succeeds, and runs `exec <it> "$0" "$@"` with `SANDY_BASH5_REEXEC=1` exported (arguments, environment, stdin and the terminal unchanged). The marker makes it a single attempt: set, and still under bash < 5, there is no second re-exec; under bash 5 the guard unsets it, so nothing after it sees it. With no bash 5 found (or `$0` not a file, e.g. a script read from stdin) it prints to stderr the bash it runs under and its version, that none was found, the install command for this machine (the same mapping as the doctor's `pkg_hint`: `brew install bash` with Homebrew; without it, Homebrew from https://brew.sh, and `sudo port install bash` when MacPorts' `port` exists; on Linux by `/etc/os-release` `ID`: apt, dnf, pacman, apk, zypper, or the distribution's package manager, noting that most ship bash 5 already), on macOS the `PATH` step (`eval "$(/opt/homebrew/bin/brew shellenv)"`, Intel `/usr/local/bin/brew`), and `bash --version` in a new terminal to check; then it exits `1`. `install.sh` only downloads sandy and does not check. The doctor check stays advisory (2026-11-23): `sandy --doctor` and `doctor.sh` report bash < 5 (`BASH_VERSINFO[0] < 5`) as a Required-section **warning**, `! bash <version> (<$BASH>) is too old: sandy requires bash 5 or newer`, with the fix (install bash 5+, put it first on `PATH`; on macOS `brew install bash` plus the Homebrew `shellenv` line). Like every doctor warning it never changes the exit code. That block uses only `[ ]` and `BASH_VERSINFO`, so it runs under bash 3.2; bash 5 or newer keeps the `✓ bash <version>` line. The host test suite (`test/run-tests.sh`) does refuse under bash < 5, naming the bash it found. Container-side code runs on the image's Debian bash and is unaffected.

### D.1 Network Isolation

> **Scope:** this table describes the **legacy `SANDY_EGRESS_PROXY=0`** path. The **default is `1` (permissive)**, under which the egress proxy provides uniform isolation on *both* platforms (see the "Cross-platform fix" note below and the "Egress Proxy" section) — so this table applies only when a user explicitly opts out of the proxy.

| Aspect | Linux | macOS |
|---|---|---|
| Mechanism | iptables `DOCKER-USER` chain | **None** (only under opt-out `=0`; Docker Desktop does *not* provide LAN isolation) |
| Rules applied | DROP for 5 private ranges; ACCEPT for container subnet and allowed hosts | None — LAN, `host.docker.internal`, and host `localhost` are all reachable |
| Fail-closed | Aborts if iptables unavailable, **or if any DROP rule is missing after insertion** (`iptables -C`, 2.4.0, #299) — unless `SANDY_ALLOW_NO_ISOLATION=1`, which warns instead | Prints loud launch warning banner naming `SANDY_EGRESS=permissive\|strict`; proceeds without isolation |
| Defense-in-depth | n/a | `--add-host gateway.docker.internal:127.0.0.1`, `--add-host metadata.google.internal:127.0.0.1`, and (conditionally) `--add-host host.docker.internal:127.0.0.1` |
| Cleanup | Rules and bridge network deleted on exit | Bridge network deleted on exit |

**macOS `--add-host` condition:** `host.docker.internal` is only nullified when `SANDY_SSH != agent`. In agent mode, sandy's in-container SSH agent relay uses that hostname to reach the host-side socat relay (see §10); nullifying it would break SSH. An additional warn line is emitted in that case.

**Cross-platform fix — `SANDY_EGRESS_PROXY` (M2.7):** the egress proxy sidecar (transparent SNI/Host + CONNECT + DNS) implements uniform outbound isolation on both platforms via a Docker `--internal` network. `1`=permissive (block LAN/host, allow internet — **the default**), `2`=strict (allowlist only). Since the proxy is **on by default**, this entire table describes only the opt-out `=0` path. See the "Egress Proxy" section above, `ISOLATION_STRESS.md` finding F2, and `proxy/` for the implementation.

**Linux iptables flow**:
1. Test `sudo iptables -L DOCKER-USER -n` — if fails, abort (or allow with override)
2. Insert DROP rules for each private range (inserted first = evaluated last)
3. Insert ACCEPT for `SANDY_ALLOW_LAN_HOSTS` entries (if set)
4. Insert ACCEPT for container's own subnet (inserted last = evaluated first)
5. Verify each DROP with `sudo iptables -C DOCKER-USER -i $BRIDGE -d <range> -j DROP`; the first missing one aborts, naming it (or warns "INCOMPLETE" under `SANDY_ALLOW_NO_ISOLATION=1`). Only then print "Network isolation rules applied." (2.4.0, #299)
6. On exit: delete rules in reverse, remove Docker network

### D.2 SSH Agent Relay

| Aspect | Linux | macOS |
|---|---|---|
| Host → container | Direct Unix socket mount (`-v $SSH_AUTH_SOCK:/tmp/ssh-agent.sock`) | TCP relay via `socat` |
| Port allocation | N/A | `python3 -c "import socket; s=socket.socket(); s.bind(('127.0.0.1',0)); ..."` |
| Host relay | N/A | `socat TCP-LISTEN:<port>,bind=127.0.0.1,fork,reuseaddr UNIX-CONNECT:<SSH_AUTH_SOCK>` |
| Container relay | N/A (direct socket) | `socat UNIX-LISTEN:/tmp/ssh-agent.sock,fork,mode=0600 TCP:host.docker.internal:<port>` |
| Socket wait | N/A | 50 × 0.1s = 5s timeout |
| Dependency | None extra | Requires `socat` and `python3` on host (checked, error with `brew install` suggestion) |

### D.3 Credential Loading

| Aspect | Linux | macOS |
|---|---|---|
| Primary source | `~/.claude/.credentials.json` (file) | Same file |
| Fallback source | None | macOS Keychain: `security find-generic-password -s "Claude Code-credentials" -a "$(whoami)" -w` |
| Token refresh | Skip (no browser available on headless Linux) | `claude auth login` (can open browser) |
| Browser detection | `can_open_browser()` always returns 1 (false) | Always returns 0 (true) |

### D.4 SHA256 Hash

```bash
sha256() { shasum -a 256 2>/dev/null || sha256sum; }
```

- macOS: `shasum -a 256` (Perl-based, ships with macOS)
- Linux: Falls through to `sha256sum` (coreutils)

### D.5 UID/GID Remapping

| Aspect | Linux | macOS |
|---|---|---|
| Host UID detection | `id -u` (typically non-root, e.g. 1000) | `id -u` (typically 501) |
| Image default UID | 1001 | 1001 |
| Remapping needed | Usually yes (1000 ≠ 1001) | Usually yes (501 ≠ 1001) |
| Implementation | Custom `passwd`/`group` files mounted read-only | Same |

**passwd sed pattern**: `sed "s/^sandy:x:1001:1001:/sandy:x:${HOST_UID}:${HOST_GID}:/"`
**group sed pattern**: `sed "s/^sandy:x:1001:/sandy:x:${HOST_GID}:/"`

(The container user is `sandy` since 2.0.0, #248; it was `claude` before.)

### D.5a Host Timezone Resolution (2.4.0, #384)

`_sandy_host_tz` resolves the zone passed as `-e TZ=` (E.11a-tz). First match wins; a candidate that fails validation is **skipped** and the next source tried, never fatal.

| Step | Source | macOS | Linux |
|---|---|---|---|
| 1 | `$TZ` in sandy's environment (a leading `:` dropped) | same | same |
| 2 | `readlink /etc/localtime`, everything up to and including the last `zoneinfo/` stripped, then a leading `posix/` or `right/` | `/var/db/timezone/zoneinfo/America/Denver` → `America/Denver` | `/usr/share/zoneinfo/Europe/Berlin` (absolute or relative) → `Europe/Berlin` |
| 3 | first line of `/etc/timezone`, trailing whitespace dropped | absent | Debian/Ubuntu, where `/etc/localtime` may be a copy rather than a link |
| 4 | nothing — `TZ` stays unset (UTC, the pre-2.4.0 behaviour) | | |

- Plain `readlink` (no `-f`, which is GNU-only): only the link's text is wanted.
- Validation: `^[A-Za-z0-9_+:,./-]{1,64}$`, no leading `/`, no `..`. POSIX rule strings (`EST5EDT,M3.2.0,M11.1.0`) pass. `TZ=:/etc/localtime` fails the leading-`/` rule after the `:` is dropped and falls through to step 2, which reads that same file.
- An invalid `$TZ` warns only at `SANDY_VERBOSE>=1`.
- `posix/` and `right/` are stripped because the image ships neither variant tree (trixie moved both to `tzdata-legacy`): forwarding `posix/Europe/Berlin` verbatim would be unset by step 0 and the container would read UTC.
- Existence is checked **container-side** by `entrypoint.sh` (A.5 step 0) against the image's zoneinfo, not the host's.
- `tzdata` is not named in `Dockerfile.base`; it arrives transitively in the trixie base, which is what makes the runtime-only design free (no base rebuild). If it ever stops arriving, step 0 unsets `TZ` and the container reads UTC again, which is safe.
- Everything sandy **emits as data** stays UTC regardless: every calendar-time producer is `date -u`, epoch seconds, or jq `todateiso8601` (pinned by `run-tests.sh` §163(17), which runs each one under `TZ=Pacific/Kiritimati`, and by §163(18), a static ratchet over every `date` and human-readable mtime `stat` call in the script, heredocs included — it catches what (17) cannot run, such as a `|| date` fallback behind a `date -u` that succeeds, a backtick `date`, or a `stat -c %y` without `TZ=UTC`).

### D.6 Error Recovery & Fallback Chains

**settings.json merge** (3 tiers, tried in order — target is `$SANDBOX_DIR/claude/settings.json`, rebuilt every launch with merge-preserving semantics):
1. **Node.js**: JSON repair → parse host → read previous sandbox → preserve `enabledPlugins` from previous → merge defaults → merge marketplaces → scrub deprecated → write
2. **jq**: Same shape via `--argjson prev "$_prev_plugins"` read from the previous sandbox settings
3. **printf**: Only if no file exists yet, writes minimal JSON

**.claude.json seeding** (2 tiers):
1. **Node.js**: Parse, delete `projects` key, write pretty-printed
2. **cp**: Raw copy if Node.js fails (host projects key preserved — less clean but functional)

**Token expiry check** (2 tiers):
1. **Node.js**: Parse credentials JSON, check `claudeAiOauth.expiresAt` against `Date.now() + 300000`
2. **Python 3**: Same logic via `json.loads` and `time.time() * 1000`
3. If neither available: warn and return "no refresh needed" (fail-open — the existing credentials are used as-is rather than forcing a re-login)

**Skill pack version resolution** (3 tiers; steps 1–2 are skipped under `SANDY_OFFLINE=1`, B.3):
1. **GitHub releases API**: 5s timeout, looks for tags matching prefix
2. **GitHub commits API**: 5s timeout, gets latest commit SHA (truncated to 12 chars)
3. **Local cache file**: `$SANDY_HOME/.skill_version_<pack>`
4. **Hardcoded fallback**: `SKILL_PACK_VERSIONS` array entry

### D.7 CPU feature floor (x86-64 virtual machines)

Not a Linux/macOS divergence but a host-hardware one, recorded here because it is the platform difference that fails silently (#117). The agent image build runs the native installers of Claude Code (`curl -fsSL https://claude.ai/install.sh | bash`, whose last step executes the downloaded `~/.claude/downloads/claude-<version>-linux-x64 install`) and Grok Build. Both binaries embed a JavaScript runtime that needs at least the **x86-64-v2** feature level. A QEMU/KVM guest on the hypervisor's generic CPU model (`kvm64`/`qemu64`; `lscpu` reports *Common KVM processor*) is offered only the x86-64 baseline — no `sse4_2`, `popcnt`, `avx`, `avx2` — and the binary then **busy-loops in userspace** rather than failing: state `R`, ~90–100% CPU, zero syscalls under `strace`, so the build sits at "Building sandbox image" indefinitely. Real hardware and CI runners expose the full feature set and are unaffected. Sandy does not detect it; the remedy is operator-side — set the VM CPU type to `host` (or an x86-64-v2+ model) and cold-boot. User-facing steps: README "Troubleshooting".

### D.8 macOS firmlinks: `/System/Volumes/Data` (2.12.1)

| Aspect | Linux | macOS |
|---|---|---|
| Two spellings of one directory | none sandy handles (a bind mount the user made is out of scope) | `/Users/me` and `/System/Volumes/Data/Users/me`: the system volume's data directories (`/Users`, `/Applications`, `/Library`, `/opt`, `/private`, `/usr/local`, `/Volumes`, …) are *firmlinks* into the data volume, which is also mounted at `/System/Volumes/Data` |
| `_sandy_firmlink_fold` | no-op (`$OS` is not `Darwin`) | rewrites a path to its system-volume spelling |

A firmlink is not a symbolic link: `cd -P`, `pwd -P` and `readlink -f` keep whichever spelling they are given. Every gate that compares physical paths as strings would therefore see two directories where there is one: a `.git` file naming `/System/Volumes/Data$HOME` was not "your home directory" to the gitdir gate (E.8 rule 3), so its refusal became the one-time approval prompt; a link at a by-name path to `/System/Volumes/Data$SANDY_HOME` was not "`$SANDY_HOME`" to the symlink check (E.9), so #209's refusal became an approvable entry and, once approved, a mount.

`_sandy_firmlink_fold VAR` (no process: a string test, then `[ -d ]` and `[ A -ef B ]`, which compares device and inode) acts only on a path that begins `/System/Volumes/Data/`. Walking the rest one component at a time, it looks for the shortest leading part `/R` such that `/System/Volumes/Data/R` is a directory and is the same directory as `/R`; when it finds one it drops the `/System/Volumes/Data` prefix from the whole path (the tail need not exist). A path that has no such part, and one with an empty, `.` or `..` component, is left as it is. **A data-volume path that is not the same directory as its system-volume spelling is not refused:** it is a directory with no other spelling (anything reachable through a firmlink matches at the firmlink), so comparing it as spelled is already correct, and refusing it would refuse legitimate directories on the data volume for no gain.

Applied to: `$HOME` and `$SANDY_HOME` once at startup, so every comparison (and every child process) sees their system-volume spelling; the workspace wherever it is resolved (the launch's `WORK_DIR`, `--unlock`, `--ack-report`, `--approvals`, `--accounts`, `--reset-sandbox`, `--remove-sandbox`, `--exec`, `--login`, `--provision`, and this host's side of `--rsync` / `--rsync-from`), so a workspace entered through `/System/Volumes/Data` gets the sandbox, container path and approvals of its usual spelling; `_sandy_phys_dir` (the gitdir gate, submodule and linked-worktree recognition), `_sandy_ws_physical`, the gitdir-hold registry key; the symlink check's `REAL_WORK_DIR` and every `readlink -f` it judges (the scan via `_sandy_symlink_classify`, the by-name sweeps, `_sandy_symlink_walk`, `_sandy_symlink_resolve`, `_sandy_symlink_path_unjudged` before `docker run`, the `.gstack` collision check, the skip-list git dirs); an absolute `core.hooksPath` and the workspace it is compared with (`_sandy_extra_hooks_dir`'s `:ro` mount, `_sandy_configured_hooks_rel`'s session-end watch, the by-name list's hooks entry: before, `core.hooksPath = /System/Volumes/Data<workspace>/.githooks` was "outside the workspace", so neither mounted `:ro` nor watched, and the host's git ran hooks the agent could write); `--validate-config`'s tier; and the `SANDY_SCREENSHOT_DIR` "too broad" check. The link's own text, which is what the container resolves, is not rewritten: a link to `/System/Volumes/Data$HOME/x` is mounted from `$HOME/x` at `/System/Volumes/Data$HOME/x` in the container. Not folded: the remote side of `--rsync` / `--rsync-from` (its `pwd -P` runs in the remote's POSIX `sh`) and the feature-manifest canonicalization (its paths are built under the already-folded `$SANDY_HOME` and may not contain `..`).

Transition: a sandbox, approval or gitdir hold recorded under a `/System/Volumes/Data` spelling before 2.12.1 is not found under the folded one, so such a workspace gets a fresh sandbox (the old one can be removed with `--remove-sandbox --sandbox NAME`) and asks its approvals again. The launch's sibling-sandbox scan folds each recorded `workspace_path` too, so it names the old sandbox in its `Found N sandbox(es) that appear to point at this workspace` warning (its third line now reads "Sandy now canonicalizes the workspace path (pwd -P, and on macOS the /System/Volumes/Data spelling), but pre-existing duplicates won't auto-merge.") instead of switching silently. `--print-state` reports `sandy_home` folded when the user's `SANDY_HOME` is data-spelled (a value change only; `schema_version` is unchanged). #636's identity walks (`_sandy_ancestor_is`, through the one `_sandy_same_dir`) and the fold are two judgments that agree: the walk catches any alias on any OS, the fold makes the spelling judgment see the firmlink. §269 tests the fold and the gates with seams on Linux, and the real firmlink on macOS.

---

## Appendix E: Container Launch Assembly

The `docker run` command is assembled incrementally in a `RUN_FLAGS` array. This appendix documents the complete assembly in order.

### E.0 Workspace Mutex

Only one sandy may run against a given workspace at a time. Early in launch (after config loading, before sandbox seeding), sandy takes a per-workspace mutex:

```bash
mkdir -p "$SANDY_HOME/sandboxes"
SANDY_WORKSPACE_LOCK="$SANDY_HOME/sandboxes/.${SANDBOX_NAME}.lock"
if ! mkdir "$SANDY_WORKSPACE_LOCK" 2>/dev/null; then
    _sandy_lock_state "$SANDY_WORKSPACE_LOCK"      # stale | live | unknown
    if [ "$_SANDY_LOCK_STATE" = stale ]; then
        # _sandy_lock_reap_stale: re-check, mv to .reap.<pid>, re-check what
        # moved; rm -rf only if still stale, else put it back. Then retry mkdir.
    else
        # error: another sandy is already running in this workspace (pid <holder>)
        exit 1
    fi
fi
echo "$$" > "$SANDY_WORKSPACE_LOCK/pid"
```

`mkdir` is used as the lock primitive because it is atomic on every POSIX filesystem and requires no external dependency (unlike `flock(1)`, which is not shipped on macOS by default). The lock dir is released by the cleanup trap (`trap cleanup EXIT INT TERM HUP`) on normal exit, Ctrl-C, or sandy crash. A SIGKILL (OOM, `kill -9`) leaves the lock dir behind, but sandy's next launch reads `$LOCK/pid`, probes liveness via `kill -0 <pid>`, and auto-clears the lock when the holder is gone (and reacquires via a second `mkdir`). PID reuse is a theoretical concern — if the OS recycled the holder's PID to an unrelated process, `kill -0` returns true and sandy errors out (false-positive "still held"); the user clears manually. The conservative default is preferred over a false negative that would clobber an active session.

A non-numeric or empty `$LOCK/pid` (corrupt — sandy died mid-write) is left for the user to inspect; auto-clear refuses to act on it.

**One predicate, one remover (2.7.0, #158).** `_sandy_lock_state <lockdir>` (sets `_SANDY_LOCK_STATE` = `stale`|`live`|`unknown` and `_SANDY_LOCK_PID`, no fork beyond the `cat`, silent on stderr) is the only staleness test: the launch, `--print-state`'s `lock_holder_alive`, `--doctor`'s listing and `--stop`'s direct teardown all call it. EPERM from `kill -0` reads as not-alive, as it always did. `_sandy_lock_reap_stale <lockdir>` is the only remover (launch, `--doctor --fix`, `--stop`): re-check → atomic `mv` to `<lockdir>.reap.<pid>[.<n>]` (a fresh name — `mv` into an existing directory would nest) → re-check the pid read **from the moved dir** → `rm -rf` if still stale, otherwise restore it under its name. Return codes: `0` removed, `1` not stale at the re-check (untouched), `2` moved a re-taken lock and restored it, `3` moved a re-taken lock and the name was taken again before it could be restored (both kept; `_SANDY_LOCK_REAP_PATH` names the displaced dir), `4` another reaper won the rename. The helper's header comment enumerates every interleaving. It closes the race where `--doctor --fix` removed a lock a launch had re-taken between listing and removal. Guarded by `run-tests.sh` §179.

Rationale: two agents editing the same codebase would step on each other's edits, and the sandbox-seeding / venv-materialization code paths assume exclusive ownership. Deliberate parallelism should use separate workspaces.

### E.1 Pre-Launch

**Preflight failure-mode guards (M4 PR 4.4).** After the no-Docker-needed fast paths (`--version`/`--help`/`--upgrade`/`--print-*`/`--validate-config`/`--approvals`) have exited, the launch path fails fast with a *specific, actionable* message (non-zero exit) rather than dying later with a raw error:

| Condition | Check | Message (substring) |
|---|---|---|
| Docker client absent | `command -v docker` | "Docker is not installed or not in PATH." |
| Docker **daemon down** | `docker info` (after the binary check, so "not installed" vs "daemon down" stay distinct) | "Docker is installed but the daemon isn't responding." |
| `$SANDY_HOME` not writable | write-probe (`: > "$SANDY_HOME/.sandy-write-test"`) | "SANDY_HOME (…) is not writable" + `chmod u+rwx` hint |
| Corrupt host `~/.claude/.credentials.json` (claude path) | `_creds_is_valid_json` before the OAuth-token branch — empty is valid (absent creds is a legitimate env-var-auth state); skipped if no host JSON parser | with a token: warn + drop the file + use the token; without: "credentials are corrupt … Re-authenticate on the host" + exit |

Each message is asserted by `run-tests.sh §53` (validator unit test + source-level message lock-in) and `run-integration-tests.sh §15` (read-only `SANDY_HOME` and corrupt-creds exercise the real launch path). Already-clean modes: a **partial sandbox** self-repairs (`mkdir -p "$SANDBOX_DIR/claude"` runs unconditionally), and a **missing image** rebuilds via the build gate.

**Stale container removal**: Before starting, any container with the same name is force-removed to handle unclean previous exits:
```bash
docker rm -f "sandy-<SANDBOX_NAME>" 2>/dev/null || true
```

**Stale session-registry prune (#407)**: immediately after that removal, if `$SANDBOX_DIR/claude` exists and `docker ps -a --format '{{.Names}}'` succeeds and lists no line exactly equal to `sandy-<SANDBOX_NAME>`, sandy removes every **regular file** in `$SANDBOX_DIR/claude/sessions/` whose name matches `^[0-9]+\.json$` or `^[0-9]+\.[0-9a-f]{64}\.key(\.tmp\.[0-9a-f]+)?$`. Those files are Claude Code's live-session registry and messaging keys, stamped with a pid-namespace `pidDomain` that no later container can ever match. Other names, symlinks, and a symlinked `claude/` or `sessions/` (warned) are left alone. The count is printed under `SANDY_VERBOSE=1`. Guarded by `run-tests.sh` §186.

### E.1a Approval pre-pass under `--start` (#221, #296)

A launch can meet four approval gates, and under `--start` all of them are answered on the **client's** tty, never in the supervisor (whose stdin is `/dev/null`, so a gate reached there can only fail closed). Before forking, and only when the client has a TTY on stdin and stderr, `--start` runs `cd <workspace> && SANDY_APPROVE_ONLY=1 <sandy>` synchronously on `/dev/tty`. That pass loads config, resolves the gates, persists approvals, and exits before the workspace mutex, the busy-gate, and every image build.

| gate | approval file | resolved in the pre-pass | declined in the pre-pass | `SANDY_AUTO_APPROVE_PRIVILEGED=1` |
|---|---|---|---|---|
| passive-privileged config keys (§2) | `$SANDY_HOME/approvals/passive-<wd16>.list` | yes (config load) | keys dropped, pass continues | **bypasses** |
| dangerous symlinks (E.9) | `$SANDBOX_DIR/.sandy-approved-symlinks.list` | yes (#221) | **refusal**: pass exits nonzero, `--start` exits `6` | **does not bypass** |
| a gitdir outside the workspace that is not this workspace's submodule gitdir (E.8) | `$SANDBOX_DIR/.sandy-approved-gitdir` | yes (2.12.0, #598) | **refusal**: pass exits nonzero, `--start` exits `6` | **does not bypass** |
| per-project `.sandy/Dockerfile` (§5) | `$SANDY_HOME/approvals/dockerfile-<wd16>.list` | yes (2.4.0, #296) | **not a refusal**: pass exits `0`, the session runs the base agent image | **bypasses** |

Side effects of the pass are limited to `mkdir -p "$SANDBOX_DIR"`, the approval files above, the same files an interactive foreground launch writes — including the Dockerfile gate's `dockerfile-<wd16>.session-created` record (§5, #295 item 3), which the gate may write (a snapshot a session left behind shows it created `.sandy/`) or remove (the content is approved), exactly as it does in the foreground.

**A Dockerfile decline is carried to the supervisor, bound to content.** The client passes `SANDY_APPROVE_ONLY_RESULT=<daemon-log>.approve`; on a decline the pass writes `dockerfile_declined=<context-hash>` there. The client validates the hash (`^[0-9a-f]{64}$`), deletes the file, and always passes `SANDY_DOCKERFILE_DECLINED_HASH=<hash or empty>` into the supervisor's `nohup env`. The supervisor's gate, finding no approval, compares that value with the context hash it computes itself: equal → one line (`not approved at the --start prompt — using the base agent image`) and the build is skipped; unequal (the context changed in between) → the ordinary non-interactive fail-closed path. The variable can only ever make sandy build *less*, so an env carrier is safe. Both variables are internal and env-only, like `SANDY_APPROVE_ONLY`.

**Why the symlink gate ignores the bypass.** The symlink approval is designed so that a *new* escaping link is a hard error, never a re-prompt: no approval of new content happens without a deliberate human act. An env-wide bypass would silently mount every future escape read-write. The gitdir approval (E.8) ignores it for the same reason: it hands the agent another repository read-write. The other two gates were built with the bypass for test harnesses, and it remains the only answer for a client that has no terminal at all.

A client with no TTY skips the pre-pass entirely; every gate then fails closed in the supervisor unless its approval was granted earlier or the bypass applies.

**The pass makes no Docker call (2.9.0, optimization pass B2).** Like `--approvals` report mode, the pre-pass skips the Docker preflight (`docker info`), `ensure_build_files`, `ensure_agent_dockerfile` and the network and stranded-proxy reapers (`_SANDY_APPROVE_PASS`); none of them feeds an approval decision, the client has just passed the same preflight, and the supervisor runs all of them. It keeps the `SANDY_HOME`-writability check, since it writes approval files. Guarded by §229.

**The supervisor scans again (2.9.0; decision D12c withdrawn).** The pass hands the supervisor nothing about symlinks: at mount assembly the supervisor runs the full scan, the by-name sweep and the gate exactly as a foreground launch does (E.9), under `/dev/null`, against the approved list the pass may just have written. So a link added after the pass at any path, an approved link retargeted after it, and a link planted at a path sandy mounts or copies by name, are each a new entry, refused by the supervisor (`.fatal`, the client exits `6`) and named, with the approved list unchanged; one planted after the supervisor's gate is refused by the mount check of E.9 (d) (§228, §230, §232, §237, §238). An earlier 2.9.0 candidate had the pass write its links to `launch/<id>/symlinks.list` and the supervisor mount from that list instead of scanning; every bypass found in review came from the list (a link the list did not hold, at a path sandy reaches by name), so it was withdrawn before release, with `SANDY_PREPASS_SYMLINKS` and the `symlinks_list=` result line. **Speed:** `--start` scans the workspace twice, once in the pass and once in the supervisor, as before 2.9.0; each scan is pruned (E.9), and with `SANDY_SYMLINK_SCAN_SKIP` set both scans leave the named directories out. A foreground launch scans once.

**`sandy --approvals [--workspace P]` — the same pass as a report (2.7.0, #296).** Because a client with no TTY cannot be asked, it previously learned nothing either: keys were dropped and the project image skipped with `--start` still exiting `0`. `--approvals` is an introspection fast path that re-execs `cd <workspace> && SANDY_APPROVE_ONLY=1 SANDY_APPROVE_REPORT=<tmpfile> <sandy>` with stdin `/dev/null` and stdout/stderr discarded. With both variables set, each of the three gate functions — `_resolve_passive_privileged_approval`, `_sandy_resolve_symlinks`, `_sandy_project_dockerfile_approved` — appends one record (`status`, gate, one-line JSON) to the file and returns **before** its `mkdir`, prompt, writer and (for symlinks) the approved-list refresh; `_sandy_approve_only_finish` then appends the sandbox name and a `done` line and exits without creating `$SANDBOX_DIR`. The same mode skips the Docker/`SANDY_HOME`-writable preflight, `ensure_build_files`, the network/proxy reapers and `ensure_agent_dockerfile`, so it writes nothing and needs no Docker. The handler assembles one JSON document (`SPEC_INTROSPECTION.md`); a missing `done` line means the launch path exited before the gates and is reported `complete: false`, exit `1`. Statuses: `approved` / `pending` / `changed` / `refused` (symlinks only: a new escape the launch hard-errors on) / `not_applicable`. **Read-only by decision** — there is no grant counterpart. `SANDY_APPROVE_REPORT` alone does nothing, and the `--start` client unsets it for its own pre-pass so an inherited value cannot turn the approval pass into a report. Guarded by `run-tests.sh §183`.

**`sandy --list [view] [filter]` — listing sandboxes (2.18.0, #759).** A fast path beside `--accounts`: filesystem only, no Docker, no lock taken. One row per `$SANDY_HOME/sandboxes/*/`, most recently used first (unknown last), columns two spaces apart, `~` for `$HOME`, `?` for anything unknown (never blank, never a guess).

| View | Columns |
|---|---|
| default | SANDBOX, WORKSPACE, EXISTS (`-d` on the recorded path), LAST USED (mtime of `.sandy_last_version`), AGENTS (the marker's, last launch) |
| `--accounts` | SANDBOX, SESSION (`running` for a live workspace lock, else `stopped`), CLAUDE CREDENTIAL (label, else fingerprint, else account email, else `(problem)`), read from `--accounts --json` itself |
| `--usage` | SANDBOX, CLAUDE CREDENTIAL, 7D, 7D RESETS, 5H, 5H RESETS, RECORDED, from `claude/rate-limits/rate-limits-latest.json` (C.2): the last value a session saw, not a live query. `?` when the record is for another token than the current one, and for a window whose reset has passed. Two account logins cannot be told apart this way |
| `--long` | the default columns, VERSION (last used), then the `--accounts` ones |
| `--sizes` | adds SIZE (`du -skx`) to any view |

`--accounts`, `--usage` and `--long` need `jq` or `node`. Filters combine: `--running`, `--orphans` (a recorded workspace that no longer exists, the test `--remove-sandbox --orphans` uses), `--agent NAME` (in the marker's agents; unknown agents never match), `--workspace PATH`. `claude/` is agent-writable, so a link there is not followed, usage values are checked for shape, and control characters (C0, DEL, C1) and bidi overrides are removed from every cell. All times are UTC.

**`sandy --accounts [--json] [--workspace P]` — which account each sandbox uses (2.8.0).** A fast path dispatched just before `--rsync` (it needs `_sandy_slug_for`), filesystem only. For each `$SANDY_HOME/sandboxes/*/` (or the one sandbox `--workspace` names) it reads fixed field paths from three files with `jq`, else `node` (neither: exit `1`): `oauthAccount.{emailAddress, organizationName, organizationType, organizationRole, billingType, seatTier, organizationRateLimitTier, profileFetchedAt}` from `claude/.claude.json`, falling back to the pre-2.7 sibling `<name>.claude.json`; `cred_mode` and `launched_at` from `sandy-session.json`; `workspace_path` from `WORKSPACE.json`. Fields are joined with `0x1f`, not TAB, because TAB is IFS whitespace and `read` would collapse an empty field. A symlink at `claude/` or `claude/.claude.json` is reported as `problem: "symlink"` and never read; the other two files are skipped if they are links. Session state is `_sandy_lock_state` on the workspace lock. **Per agent (2.9.0):** the marker's `agents` (comma-joined by the projector) selects the rows; with no `agents` field the set is claude plus codex/gemini when their account file exists. Codex: `_sandy_acct_codex` reads `auth_mode`, `last_refresh`, whether `OPENAI_API_KEY` is set, and the `email` (or `https://api.openai.com/profile`.`email`) and `https://api.openai.com/auth`.`chatgpt_plan_type` claims from the base64url middle segment of `tokens.id_token`; nothing else from the file is read or printed. Gemini: `active` from `gemini/google_accounts.json`. A symlink at `codex/`, `gemini/` or either file is reported as `problem: "symlink"` and never read. For a Claude row whose `cred_mode` is `oauth-token` or `api-key` the `oauthAccount` record is not shown as the account (Anthropic refuses `/api/oauth/profile` for such a token, `oauth_scope_insufficient`, so the record is an earlier login's) and is kept as `last_login_record` in `--json`. The marker's `credentials` also give each fingerprinted credential's `credential_fingerprint`, and `$SANDY_HOME/credential-labels` its label (the rest of the line after the fingerprint, trimmed, printable only, 40 characters at most; unparseable lines are named on stderr in table mode). The table (2.9.0) has four columns, SANDBOX, AGENT, CRED (the credential kind) and ACCOUNT: a fingerprinted credential's label, else its fingerprint; otherwise the recorded email. Organization, plan and dates are `--json` only. A codex `credentials.codex` of kind `api-key` replaces the sandbox `auth.json` reading for that row. `--fingerprint-token` prints a fingerprint for stdin (never an argument). `_sandy_acct_date` turns an all-digit record date (Claude Code's `profileFetchedAt` is now epoch milliseconds) into ISO-8601 UTC with jq or node. The JSON shape is in `SPEC_INTROSPECTION.md`. Guarded by `run-tests.sh §196`. Control characters (C0, DEL, C1) in any field become spaces (since 2.18.0), in the table and in `--json`.

### E.2 Base Flags

```bash
--rm -it
--name sandy-<SANDBOX_NAME>
--label sandy.managed=true
--label sandy.role=agent
--label sandy.launch_id=<launch id>
--cpus <SANDY_CPUS>
--memory <SANDY_MEM>
--security-opt no-new-privileges:true
--cap-drop ALL
--cap-add SETUID --cap-add SETGID
--cap-add CHOWN --cap-add DAC_OVERRIDE --cap-add FOWNER
--cap-add KILL
--pids-limit <SANDY_PIDS_LIMIT>   # default 4096 (#603)
--init
--read-only
--tmpfs /tmp:exec,size=1G
--tmpfs /home/sandy:exec,size=2G,uid=1001,gid=1001
--network <NETWORK_NAME>
```

### E.3 GPU Passthrough (conditional)

If `SANDY_GPU` is set and Docker supports GPUs (`docker info --format '{{.Runtimes}}'` contains `nvidia` or `cdi`):
```bash
--gpus <SANDY_GPU>    # e.g., "all" or "device=0,1"
```

### E.4 Credential Mount (conditional)

If credentials were loaded (OAuth token or credentials file):
```bash
-v "<CRED_TMPDIR>/.credentials.json:/home/sandy/.claude/.credentials.json"
```
A file bind into a sandbox home is checked before `docker run` (E.11g).

If `SANDY_CLAUDE_AUTH=profile` resolved a profile (1.11.0) — and then the block above is **not** emitted, because the OAuth file is withheld:
```bash
-v "<PROFILE_TMPDIR>:/home/sandy/.config/anthropic"     # rw, ephemeral; holds ONE profile:
                                                          #   active_config, configs/<name>.json,
                                                          #   credentials/<name>.json (0600)
-e "ANTHROPIC_PROFILE=<name>"                             # only when the operator set it
```

The temporary directory is created per-launch and cleaned up on exit. The mount is **read-write** — Claude Code cloud features (e.g., `/ultrareview`) need to write refreshed or scoped tokens back to the credentials file during a session. The tmpdir is ephemeral (fresh each launch, `rm -rf` on exit), so in-session writes do not persist to the host. Codex `auth.json` and Gemini OAuth mounts remain `:ro` (these agents don't have equivalent cloud features that require token write-back). See §11 for credential loading rules per agent.

**Cleanup trap**: the `cleanup` function that removes the `*_CRED_TMPDIR` directories and `PROFILE_TMPDIR` is registered on `EXIT INT TERM HUP QUIT ABRT`. Each of these directories is created as `mktemp -d "${TMPDIR:-/tmp}/sandy-<kind>.XXXXXXXX"` (`sandy-cred`, `sandy-profile`, `sandy-gemini-cred`, `sandy-codex-cred`, `sandy-opencode-cred`, `sandy-secret-env`, `sandy-ssh-stage`): macOS `mktemp -d` with no template ignores `TMPDIR` and uses the per-user temp folder. It removes each one independently, after the agent container. Every variable `cleanup` deletes, kills or force-removes (the temp dirs above, `SSH_STAGE_TMPDIR`, `SECRET_ENV_TMPDIR`, `CONTAINER_NAME`, `SSH_RELAY_PID`, `CHANNEL_RELAY_PID`) is set to empty immediately before the trap is registered; the proxy and egress-network variables it also acts on (`PROXY_CONTAINER`, `PROXY_LOG_PID`, `EGRESS_NETWORK`, `CONTAINER_SUBNET`) are cleared earlier, before `ensure_network`. Most are assigned only later in the launch, so without this an exit in between (a failed `ensure_network`, Ctrl-C during proxy start) acted on whatever the caller's environment held: `PROFILE_TMPDIR=<dir>` plus a failed network create deleted `<dir>`. `PROFILE_TMPDIR` used to be removed only when `CRED_TMPDIR` was also set, which a profile launch never sets, so through 2.8.0 every profile launch left a copy of the profile's credentials in `$TMPDIR` (`run-tests.sh §226`). Under `--start` these directories belong to the daemon supervisor: the container mounts them for as long as it runs, and they are removed when the supervisor tears the session down (`--stop`, or the agent session ending). `SIGKILL` cannot be trapped, so a residual cleanup window exists in that case alone (a killed supervisor, or a daemon container that a reboot restarts with no supervisor watching it).

### E.5 .claude.json (no mount; `CLAUDE_CONFIG_DIR`)

```bash
-e CLAUDE_CONFIG_DIR=/home/sandy/.claude      # claude selected only
```

There is **no** `.claude.json` mount since 2.7.0 (#400): the file is `<NAME>/claude/.claude.json`, inside the `claude/` directory mount. See C.3. Through 2.6.x this was `-v "<SANDY_HOME>/sandboxes/<NAME>.claude.json:/home/sandy/.claude.json"`, a single-file mount. Removing it was not what fixed #400; see C.3.

### E.6 Host Hooks Mount (conditional)

If `~/.claude/hooks/` exists on the host:
```bash
-v "$HOME/.claude/hooks:/home/sandy/.claude/hooks:ro"
```

### E.7 Workspace Mount

```bash
-v "<HOST_PATH>:<CONTAINER_PATH>"
```

Where `CONTAINER_PATH` follows the workspace path mapping rules (Section 13).

### E.7a Workspace `.venv` Overlay (conditional)

If `$WORK_DIR/.venv` exists on the host, is not a symlink, and `SANDY_VENV_OVERLAY` is not `0`, sandy bind-mounts a sandbox-owned dir over the workspace venv path:

```bash
-v "<SANDBOX_DIR>/venv:<CONTAINER_PATH>/.venv"
-e "SANDY_VENV_OVERLAY_ACTIVE=1"
-e "SANDY_VENV_PYTHON_VERSION=<major.minor>"   # if parseable from pyvenv.cfg
```

Must appear **after** the workspace mount (E.7) so Docker can overlay it on top. The sandbox `venv/` dir is created on the host side before `docker run`.

**Python version resolution (host side)**, in order:
1. `$WORK_DIR/.python-version` — authoritative, user-maintained.
2. `$WORK_DIR/.venv/pyvenv.cfg` `version` / `version_info` line — fallback.

The result is normalized to `major.minor` (`cut -d. -f1-2`) and validated against `^[0-9]+\.[0-9]+$`. Values that don't match are discarded and `SANDY_VENV_PYTHON_VERSION` is left unset — the container then defaults to `3.12` in `user-setup.sh`.

**Symlinked `.venv/`** is explicitly skipped on the host side; an info message fires instead of silently proceeding. Rationale: the symlink target may be a path outside `$WORK_DIR` and overlaying it would shadow unpredictable host state.

**Unshadowed venv warnings.** With no overlay, the host venv sits on the read-write workspace mount, so an agent can modify its interpreter, which a host IDE Python extension may then execute during discovery. Sandy warns in both cases where that happens: a symlinked `.venv` (with the overlay enabled), and `SANDY_VENV_OVERLAY=0` with a `.venv` (directory or symlink) present. Each warning names the risk and the remedy (re-enable the overlay, or keep the host's Python tooling closed on that workspace during an untrusted session).

Inside the container, `user-setup.sh`:
1. If `$WORKSPACE/.venv/pyvenv.cfg` does not exist, materializes a fresh venv via `uv venv --clear --python <version> $WORKSPACE/.venv`. The `--clear` flag is required: the overlay bind-mount target always exists as a directory, and `uv venv` otherwise refuses with "A directory already exists at: .venv". No in-container locking is needed — the host-side workspace mutex (§E.0) guarantees exclusive access.
2. After materialization (or on subsequent launches), compares the overlay's actual `pyvenv.cfg` version against `SANDY_VENV_PYTHON_VERSION`. Mismatch → prints a drift warning with the recreate command. No auto-recreate (would silently nuke installed packages).
3. Activates unconditionally if `$WORKSPACE/.venv/bin/python` exists (`VIRTUAL_ENV` + PATH prepend).

Sandy never writes the host `.venv/`, and reads only `.venv/pyvenv.cfg` from it (tier 2 of the version resolution above, when there is no `.python-version`). Inside the container it is shadowed by the bind mount.

### E.8 Git Submodule Mount (conditional)

If `.git` is a file (a submodule checkout, a linked worktree, a `--separate-git-dir`), the gitdir is also mounted (for a linked worktree, its common dir; see *Linked worktrees* below):
```bash
-v "<HOST_GITDIR>:<CONTAINER_GITDIR>"
```

Both paths use the same `$HOME`-relative mapping to preserve the relative relationship.

The gitdir is resolved by `_sandy_gitdir_rel` / `_sandy_gitdir_host`, and the submodule gitdirs given the `:ro` overlay are listed by `_sandy_submodule_gitdirs`; the by-name symlink sweep (E.9 (a)) calls the same helpers, so a gitdir in the workspace, its `config`, `hooks`, `info` and `packed-refs`, and each submodule gitdir's `config`, `hooks` and `info` are judged at every prefix before they are mounted. `_sandy_gitdir_host` spells a gitdir that lies physically in the workspace as `$WORK_DIR/<rel>` (its parent resolved with `cd -P`/`pwd -P`; the last component kept as named when it is a link), so the mount source and container path of such a gitdir follow the workspace's own spelling.

**A gitdir outside the workspace (2.12.0, #598).** The gitdir is mounted read-write, because git must write its objects and refs. Until 2.12.0 any directory that passed the structural check (`HEAD`, `objects/`, `refs/`; R5a, 1.14.0) was mounted wherever it lay, so a `.git` file saying `gitdir: ../other/.git` gave the agent read-write access to a sibling repository's history with no prompt. The gate is `_sandy_gitdir_judge` / `_sandy_gitdir_gate`, run by the launch and by the `--start` approval pass (E.1a), in this order:

1. **Structure.** Not a git directory, nor a linked worktree's admin directory (below): refused (`.git names a gitdir that is not a git directory`), wherever it lies; nothing can approve it. An admin directory that passes is judged as its common dir by every step below (2.12.0, #582).
2. **Inside the workspace** (as `_sandy_gitdir_host` spells it): unchanged. A gitdir whose last component is a link in the workspace (`gitdir: vendor/lnk`) is inside by that rule and is the dangerous-symlink gate's to judge (E.9), as before.
3. **`$SANDY_HOME`, in it, or a directory holding it; `$HOME` or a directory holding it** (physically, with a path boundary; `/` holds everything): refused outright, approved or not, with no approval offered, as a link into `$SANDY_HOME` is (#209). Mounted read-write, such a directory would hand over every sandbox and approval file, or the home directory (`gitdir: ../..` onto a directory that holds `HEAD`, `objects/`, `refs/`). (#636) Judged exactly as a workspace is (§4 "Workspaces sandy refuses", `_sandy_guarded_judge`): by physical spelling and by the identity of the directories (`-ef` walks), against `$HOME` and the account's own home, so a case-variant or firmlink spelling of either still gets this verdict, never the step-6 prompt (on macOS `_sandy_phys_dir` also folds a `/System/Volumes/Data` spelling first, D.8, so the spelling judgment agrees); `sandy` is checked before `home`. Messages: `… is or holds sandy's own state ($SANDY_HOME): <dir>`, `… is or holds your home directory: <dir>`.
4. **This workspace's submodule gitdir: mounted, no prompt.** Every path is physical (`cd -P`, `pwd -P`), so a workspace reached through a link is judged where it physically lies, and its ancestors are those of that path. The superproject is the *nearest* ancestor of the workspace that holds a `.git` entry (file, directory or link), as git finds it. Its `.gitmodules` must be a regular file declaring a submodule whose `path` (trailing `/` dropped) is the workspace's path relative to the superproject (a name declared with several paths, twice in one section or in two sections of that name, keeps the **last**, which is the one git checks out and maps: measured with git 2.47, `git submodule status` has "no submodule mapping" for the earlier path; a path that two names declare is not matched at all; a last path holding a newline is kept as one that never matches), and the gitdir must be exactly `<superproject gitdir>/modules/<name>`: the submodule's **name**, which git uses for the directory, not its path. A name that is empty, absolute, or has a `.`, `..` or empty component or a backslash is not matched. Both sides are physical, so an equal spelling is the same directory with no link anywhere below the superproject's gitdir (`.git/modules/x` as a link to another repository is not recognized). The superproject's gitdir is its `.git` directory (a git directory by structure, not a link) or, for a submodule of a submodule, the gitdir its own `.git` file names, which must itself be recognized by this rule (up to 8 levels). `.gitmodules` is read by `git config -z -f <file> --get-regexp '^submodule\..*\.path$'`, run from `/` so no repository's config is read, when git is on `PATH`; otherwise by `_sandy_gitmodules_parse`, the subset of git-config syntax `.gitmodules` uses (quoted section names with `\"` and `\\`, keys in any case, quoted values, `\"` `\\` `\t` `\n` `\b`, `#`/`;` comments, a key on the header line); a path value or submodule header it cannot read (an unclosed quote, an unknown escape, a continued line) makes the whole file declare nothing, as git refuses the whole file; another construct it does not follow, and a name holding a newline, is not matched. Costs one `git config` per superproject level, only when a `.git` file names a gitdir outside the workspace.
5. **This workspace's linked worktree (2.12.0, #582): its common dir mounted, no prompt.** Checked after step 3, so a common dir that is or holds `$HOME` or `$SANDY_HOME` is still refused. The admin directory's `gitdir` file (git's back-pointer) must be a regular file, not a link, of one line, naming (absolute, or relative to the admin directory) a `.git` whose parent is physically the workspace. One that names another worktree is refused with no approval offered (`… whose gitdir file names another worktree, not this workspace: it is another checkout of <common dir>`; `foreign_worktree` in `--approvals`): it is someone else's checkout of that repository, and the admin directory it names is reached however the `.git` file spells it (a workspace link included, the `node_modules/v -> ~/victim/.git` plus `gitdir: node_modules/v/worktrees/feat` case).
6. **Anything else** (a `--separate-git-dir`, a sibling repository, a "submodule" no `.gitmodules` declares): **a one-time approval.** The prompt (`Mount it read-write for this workspace? [y/N]`) names the `gitdir:` value and the physical directory, says it is not the submodule git directory of a repository containing the workspace, and that approved it is mounted read-write, giving the agent read-write access to that repository's history (objects, refs, branches), with config, hooks and info read-only. `y` writes `$SANDBOX_DIR/.sandy-approved-gitdir`: a `# approved: <UTC>` line and one line holding the hex of the workspace's and the directory's physical paths, tab-separated. It is never mounted, and it is replaced whole (`mktemp` + `mv` in the sandbox dir; a link at its path is removed first, never written through). Only the latest approval is kept: a launch whose `.git` file names another directory asks again, naming the approved one (`The approval on record is for a different directory`). A record for another workspace path (a sandbox copied by `--rsync`) does not match either. A headless or non-TTY launch refuses (`This git directory needs a one-time approval, but stdin is not a terminal.`, exit `1`, the daemon `.fatal` marker, so `--start` exits `6`) and says to launch once in a terminal. `SANDY_AUTO_APPROVE_PRIVILEGED` does not answer it, for the reason it does not answer the dangerous-symlink gate. `n` aborts (exit `1`). `--reset-sandbox --keep-approvals` keeps the record.

**No link under it (2.12.0, #598 review).** The `:ro` paths mounted from such a gitdir (its `config`, `hooks/`, `info/`, `commondir`, `config.worktree`, and those of each submodule gitdir and worktree admin dir below it) are not workspace paths, so neither the dangerous-symlink gate nor the `-v` check of E.9 (d) judges them, and Docker follows a link at a `-v` source: a superproject shipped with its `.git` (a tarball) whose `modules/lib/config` is a link to `~/.ssh/id_rsa`, or an `info` link planted there by an agent in an earlier superproject session, handed the target to the container with no prompt. `_sandy_gitdir_check_mounts`, run beside that check just before `docker run`, walks every `-v` source under the gitdir from the gitdir, component by component, and refuses the launch when the source or a directory above it is a link, or a component is `.`/`..` (`A path sandy mounts from the git directory outside the workspace … is a link, or is reached through one:`, each `<path> -> <target>` named; exit `1`, `.fatal` under `--start`). No approval is offered: the repository chose the target. The same walk covers a gitdir spelled in the workspace that lies outside it through a workspace link the dangerous-symlink gate judges (`vendor -> ~/other`, `gitdir: vendor/.git`; the `via_link` of `--approvals`): the approved link is above the gitdir and is not judged again, every link below it is, since the approval named `~/other` and never what `~/other/.git/config` points at. A gitdir that lies in the workspace is not walked: a link there is a workspace path, judged (and approvable) at the gate.

*Not extended to every by-name `:ro` mount (decision, 2.12.0).* Below an approved workspace link, the gate's walk treats the target's own tree as the host's (E.9 (a)), so `.claude -> ~/cfg` approved with `~/cfg/settings.json` itself a link mounts what that inner link names. Refusing a second link there would also refuse the dotfile layouts (GNU stow and the like) that approved links exist for, with no way to approve them. A gitdir is different: it is mounted read-write, its `:ro` paths are where git takes code to run, and a git directory has no legitimate link at those paths, so there the rule is strict.

*Residual window.* The walk runs a moment (about a second) before `docker run`. A path that existed at the launch of a concurrent session of the superproject is a mount point in that session's container and cannot be replaced from there. One that did not (say `modules/<sub>/info`, created as a real directory by that session's agent mid-session) could be swapped for a link between this session's walk and its `docker run`. That needs a concurrent superproject session whose agent wins a one-second race, and the superproject's session-end report names the link afterwards. A superproject session's end report names such a link created during the session (§9 "Read-Only Bind Mounts", *Created during the session*: the `#gitlink` lines now include `config`, `hooks`, `info`, `commondir` and `config.worktree` of each submodule gitdir and of the gitdir a `.git` file names, and `commondir` and `config.worktree` of each worktree admin dir).

Outside the workspace the mount source is the physical directory the gate judged (the container path stays the one the `.git` file spells, mapped as above), so a link re-pointed along the spelled path between the gate and `docker run` cannot mount another directory. `--approvals` reports the verdict as the `gitdir` member of its `symlinks` gate (SPEC_INTROSPECTION.md). Tests: host-suite §260 (real submodule, nested submodule, `--separate-git-dir`, sibling repository and linked-worktree layouts made by git, plus four fakes), §264 (linked worktrees), §130.

**Linked worktrees (2.12.0, #582).** A worktree made by `git worktree add` has a `.git` file naming its admin directory, `<common>/worktrees/<name>`, which holds `HEAD`, `commondir`, `gitdir` and the index but no `objects/` or `refs/`, so until 2.12.0 the structural check refused every linked worktree. Now an admin directory is recognized when its structure holds (`_sandy_gitdir_worktree_common`): it is a directory, not a link; its `HEAD` and `commondir` are regular files, not links; `commondir` is one line (trailing newlines and carriage returns removed, as git reads it), absolute or relative to the admin directory, naming a directory that is a git directory by structure (`_sandy_is_gitdir`) and that physically holds the admin directory as `worktrees/<name>` (both sides `cd -P`, so a link anywhere along either path that would make them differ fails it). Anything not passing is refused at step 1. Step 5 then requires the back-pointer to name this workspace. Mounted:

- `GITDIR_HOST` is the common dir (the physical one, when it lies outside the workspace), mounted read-write at its container path, with `config`, `hooks/`, `info/`, `commondir`, `config.worktree` and `packed-refs` `:ro` when present. `packed-refs` is `:ro` for every gitdir a `.git` file names, as a main checkout's `.git/packed-refs` is (E.10). Its other worktrees' admin dirs are `:ro` (#597, §9) and the session's own, `_SANDY_OWN_WT_ADMIN` = `<common>/worktrees/<name>`, is writable, with its `commondir` and `config.worktree` `:ro`; a missing `config.worktree` there is seeded empty first, so it has a mount (§9, *commondir seeding*). The common dir is registered in the git dir hold registry (#596, E.11), so a session of the main checkout and sessions of its worktrees, or of several worktrees, keep its `commondir` seed and macOS locks until the last of them ends. The outside-gitdir no-link check above walks every `:ro` source under it.
- **The container's `.git` and back-pointer.** git writes absolute host paths into the `.git` file and the admin dir's `gitdir` by default, and under the container's `$HOME` mapping those paths do not exist. So the launch writes two files under `$SANDBOX_DIR/launch/<id>/` (never a host file a container has used, §4): `worktree-dotgit` (`gitdir: <container common dir>/worktrees/<name>`) and `worktree-gitdir` (`<container workspace>/.git`), mode `0644`, and mounts them `:ro` over `<workspace>/.git` and `<common>/worktrees/<name>/gitdir`. The host files are never changed. A `.git` file with a relative path is translated the same way (one code path; the container path is absolute either way). A repository outside `$HOME` keeps its path in the container, so the copies name the same paths. The container cannot reach the two host files (the copies are mounted over them); they are hashed for the content check all the same (`_SANDY_HASH_EXTRA`), and the `.git` file is locked on macOS as before.
- **Reported at session end** (`_sandy_git_admin_report`). The common dir is read-write, and what it lacks at launch has no `:ro` mount, so the launch records each of its `config`, `config.worktree`, `hooks`, `info` and `packed-refs` that is absent, and the own admin dir's `config.worktree` when it could not be seeded (`#gdabsent<TAB><path, hex>`), and the session-end sweep names each that now exists (a file, a link or a non-empty directory) under *Git files appeared during this session in the git directory a .git file names*; this applies to a submodule gitdir or `--separate-git-dir` named by a `.git` file too. A worktree session can also switch the main checkout's branch through the common dir's `HEAD`: the launch records it (`#mainhead<TAB><path, hex><TAB><first line, hex>`), and a change is printed as *The main checkout's HEAD was switched during this session (<path>): <old> -> <new>*. The worktree's own `HEAD` switch is the #80 report a main checkout gets.

The symlink scan's by-name list (E.9) and its skip list take the common dir in place of the admin directory. *Not done:* the container's git 2.47 refuses a repository with `extensions.relativeWorktrees` (which git 2.48's `worktree.useRelativePaths` sets), so a worktree made that way fails in the session with git's own error; sandy does not change it.

### E.9 Symlink Protection Scan

Before assembling mounts, sandy scans the workspace for symlinks escaping the project directory (`_sandy_symlink_scan`):
```bash
find <WORKSPACE> -mindepth 1 -maxdepth 8 \
    \( -type d \( -name node_modules -o -name '.venv*' -o -name .git \
        [-o -path <WORKSPACE>/<skip-dir> ...] \) -prune \) \
    -o -type l -print0
```

- **Pruned, not filtered (2.9.0, optimization pass B2).** Before 2.9.0 the scan used `-not -path '*/node_modules/*'` (and the same for `.venv*` and `.git`), which dropped results but still walked those trees; on a large workspace that was most of a launch (measured: 123 s per scan, twice under `--start`). `-prune` never enters them. A directory is pruned by its own name, so a *symlink* named `node_modules` is still a link the scan judges, as before. On every workspace whose own path has no such component the set of links found, and the mounts built from them, are unchanged (§236).
- **Behaviour change (decision D2).** The old patterns also matched the workspace's **own** path, so a workspace under a `/node_modules/`, `/.venv*/` or `/.git/` directory (for example `~/.venvs/proj`) got no symlink scan at all: nothing was surfaced, approved or mounted. The pruned form only looks below the workspace root, so such a workspace is now scanned like any other and gets the approval prompt for its escaping links. `-mindepth 1` keeps the root itself from being pruned when the workspace directory is itself named `node_modules` or `.venv*`.
- **`SANDY_SYMLINK_SCAN_SKIP` (2.9.0, privileged).** Comma-separated workspace-relative directories the scan also prunes (each entry is trimmed; leading `./` and trailing `/` are dropped; it is matched literally, glob characters escaped). An entry that is absolute or has a `.`/`..` component, or that names no real directory (absent, a file, a symlink, or reached through a symlink, none of which the scan would descend into), is warned about by name and ignored. A link beneath a skipped directory is neither judged nor mounted, so one pointing outside the workspace dangles in the container. **What it cannot hide (2.9.0).** (a) *By-name paths are judged where they resolve.* After every scan (`_sandy_symlink_protected_sweep`; the `--start` supervisor's scan included), every workspace path sandy mounts or copies by name is judged. The list (`_sandy_symlink_byname_rels`) is the protected paths of E.10 (`.git/config`, `.git/hooks`, `.git/info` and `.git/packed-refs` among them), `.gstack`, the copied trees (`_sandy_symlink_copied`: `.claude/commands`, `.claude/agents`, `.claude/plugins`, `.gemini/extensions`, `.gemini/commands`), and the git paths derived from the workspace with the same helpers the mount code calls: the gitdir a `.git` FILE names (`_sandy_gitdir_rel` / `_sandy_gitdir_host`, the logical `cd` E.8 always used, re-spelled as `$WORK_DIR/<rel>` whenever it lies physically in the workspace however the file spells it: `gitdir: //<ws>/x` -- bash keeps a leading `//` in `pwd` -- `/./`, `..`, a linked ancestor such as `/tmp` for `/private/tmp`, or another case on a case-insensitive file system) when it lies in the workspace, with its `config`, `hooks`, `info` and `packed-refs`; and `config`, `hooks` and `info` of every submodule gitdir that gets the E.8 `:ro` overlay (`_sandy_submodule_gitdirs`: each directory git would take for a gitdir (`HEAD`, `objects/`, `refs/`), at any depth, without following links (2.9.0; before: each directory holding a file named `config`, to depth 6)) under `.git/modules/` and under that gitdir's `modules/`. Each such path that resolves outside the workspace is walked prefix by prefix, top down (`_sandy_symlink_walk`), with `readlink -f`. A prefix that lands outside the workspace while the one above it was inside is a link in the workspace that leaves it, and is classified exactly as the scan classifies a link at that path (a path on the by-name list, or a path reached through a prefix of one, whatever its target; any other only for a target under `$HOME`; 2.11.1: the whole list, see "Every by-name path, whatever its target" below); below it the walk is in the target's own tree (the host's own links there are not judged), unless that exit was not judged (a target outside `$HOME` at an unprotected path), in which case each further prefix is classified the same way; a prefix that lands inside again (a link back in) makes the next exit a new one. A path that is itself a link is classified as one (mounted after approval, as the scan would); a path reached through a link above it is recorded for the gate only, since sandy already mounts or copies it by name. A pair already judged -- by its by-name path, or where the scan names the link (its parent resolved, plus its name) -- is not judged twice, so a link the scan found is named once, as the scan names it. So `.github -> vendor` with `vendor/workflows -> ~/secret` and `vendor` skipped puts `.github/workflows -> ~/secret` before the gate (§232); a `.git` file `gitdir: vendor/fakegit` with `vendor/fakegit/config -> ~/.aws/credentials`, `gitdir: lnk` with `lnk -> <an outside git directory>`, and `.git -> vendor/fakegit` with `vendor/fakegit/modules/sub/hooks -> <outside>` all reach the gate, in the `--start` supervisor too when planted after the approval pass (§237, §238). (b) *Copied trees and git directories are never skipped.* An entry whose location is, holds, or lies inside where a copied tree resolves, or where `.git` or the gitdir a `.git` file names resolves (compared canonically and case-insensitively, so `vendor` behind `.claude -> vendor` or `.git -> vendor/fakegit` counts), is ignored with a warning naming the tree (`covers .claude/commands, which sandy copies into the sandbox`) or the git directory (`covers where .git or its gitdir resolves`), so the scan walks it. (c) *Nothing is copied through a link.* The copied trees are copied with `cp -R`, which copies a link as a link with both GNU and BSD cp (BSD/Apple `cp -r` follows links, `-RL`). The tree itself is copied by its contents (`<src>/.`) into a real directory, so the copy that is mounted is never a link, and a link at a copied tree (or reached through a prefix of one) that leaves the workspace is judged at the gate wherever it points, as a link at a protected path is (§9 "Writable Sandbox Overlays", issue 26; (d) counts a copied tree as a protected path too). (d) *Every mount is re-checked before `docker run`, by where it physically lies.* `_sandy_symlink_check_mounts` checks the source of every `-v` in the assembled `docker run` argv, and each copied tree's source just before it is copied (`_sandy_symlink_path_unjudged`). Whether a path is in the workspace is never decided from its spelling: the source is walked from `/`, component by component (empty and `.` components skipped, `..` kept), and each prefix is resolved with `readlink -f` and compared with `pwd -P` of the workspace using a path boundary, so `//<ws>/x`, `<ws>/./x`, `<ws>/y/../x`, a trailing `/`, a linked ancestor or another case cannot make a path through the workspace look outside it (Docker resolves the source the same way). A source with no link and no `..` component cannot leave where it is and costs no `readlink`. Once a prefix has resolved inside the workspace, a prefix that lands outside is an exit: every exit, and every prefix below an unjudged exit that the gate would judge (a target under `$HOME`; a by-name path (`_sandy_symlink_is_byname_rel`, the scan's own predicate) by its spelled or its physical workspace name; or one whose workspace name cannot be told), must land at or under a target this launch's gate judged; a target in `$SANDY_HOME` (as spelled or physically; on macOS a target spelled through `/System/Volumes/Data` is folded first, D.8) is never accepted. Otherwise the launch is refused before any container starts (`A path sandy mounts or copies by name leaves the workspace through a link the symlink check did not judge`, each `<prefix> -> <target>` named; `.fatal` under `--start`). Because it is derived from the argv, it covers every mount site, including one (a) does not list, and a link planted between the gate and the mount (§238). Paths with a `node_modules` or `.venv*` component stay out of (a), as they stay out of the scan; (d) still checks them. **Why the key is privileged.** A directory the key leaves out never reaches the dangerous-symlink gate, so a repository must not be able to choose what the gate sees: from a workspace `.sandy/config` the key asks for the one-time privileged-key approval (and, like every privileged key, a headless, `--start` or non-TTY launch refuses until it is approved on a terminal); from the environment or the host `~/.sandy/config` it needs none. Rules (a)-(d) still hold as defense in depth, approved or not: a link the key hides gets no `-v` of its own and is never copied through, so in the container it is only a link; the paths that Docker or cp follow on the host are the by-name paths, which (a) and (d) judge as main's full scan would, at least. A new path sandy mounts or copies by name belongs in `_sandy_symlink_byname_rels` (and in `_sandy_symlink_copied` if it is copied), so that it is judged at the gate, where it can be approved; (d) refuses it otherwise. "Outside" means outside: a sibling directory whose name begins with the workspace's (`<workspace>-secrets`) is outside it (before 2.9.0 a bare prefix test counted it as inside, so a link there was neither judged nor, for a by-name path, kept from being mounted). A protected path reached through a link to a target outside `$HOME` is judged where before only a link at the protected path itself was, and paths under `.git` and under a gitdir are judged where before the scan pruned `.git` and never saw them, so a link there that leaves the workspace is now one approval entry (it was mounted with no prompt). (Before these rules a workspace could set `SANDY_SYMLINK_SCAN_SKIP=.claude`, or `vendor` behind `.claude -> vendor`, and have a target under `$HOME` mounted at a by-name path with no prompt; §230, §232.) Side effect: links left out drop out of the approved-symlinks list at the next launch (the list is refreshed to the current set), so removing a directory from the key later makes its escaping links new ones, which the gate handles as any new link (a hard error once a list exists).
- **Never silent.** A scan still running after 2 s prints `Scanning workspace for symlinks…`; one that took more than 5 s prints its duration and names `SANDY_SYMLINK_SCAN_SKIP` (suggesting `~/.sandy/config`, or `.sandy/config`, which asks for approval once).
- **Links inside the workspace above a protected path (2.9.0).** After the by-name sweep, `_sandy_symlink_internal_sweep` walks each by-name path (`_sandy_symlink_byname_rels`; `.gstack` only while `gstack` is on, #544) from the workspace root, and the first link on the way that resolves inside the workspace joins the same set (and `_SANDY_SL_INTERNAL`, for the wording), so it goes through the approval handling below, with no mount. The first-encounter prompt lists those under *Symlinks inside the workspace at or above a path sandy protects* and says the path cannot be protected while it sits under a link; the hard error for a new entry adds the same explanation. See §9 "Links inside the workspace".
- **A `.gstack` link is judged wherever it points, and refused onto a protected path (2.9.2, #544).** With the `gstack` skill pack on, `<workspace>/.gstack` is mounted read-write at `~/.gstack` (E.12) and Docker follows a link at a `-v` source on the host, so a `.gstack` link mounts its target read-write. `_sandy_symlink_is_byname_mount_rel` names it (only while `gstack` is in `SANDY_SKILL_PACKS`, matched as the mount site matches it), and the scan classifies a link there like a link at a protected path: it joins the dangerous-symlink set **whatever its target**, a target outside `$HOME` included (before, such a target was neither judged nor kept from the mount, so a workspace `.sandy/config` setting the passive `SANDY_SKILL_PACKS=gstack` beside `.gstack -> /anywhere` got that directory mounted read-write with no prompt). A target under `$HOME` is judged and mounted as before. A target inside the workspace is judged too: the internal sweep (below) no longer leaves `.gstack` out while `gstack` is on, and the first-encounter prompt lists it on its own (*A .gstack link inside the workspace (gstack state, mounted read-write at ~/.gstack)*). A target no approval can make safe (the workspace, `.git`, the gitdir, a protected path, a copied tree; §6 "Workspace State (gstack)") is refused right after the scan, before the gate, with no prompt (`_sandy_gstack_refuse_forbidden`; report mode only reports). A target in `$SANDY_HOME` is never mounted: it is warned about once, and the pre-`docker run` check refuses it saying the link must be removed (`A link into sandy's own state ($SANDY_HOME) is never mounted, approved or not`), not "Launch again". The pre-`docker run` check ((d) above) counts `.gstack` the same way, so a `.gstack` link planted after the gate is refused: one that leaves the workspace, one inside it whose target the gate did not judge, and one onto a protected path whatever was judged. Without `gstack` nothing is mounted there and a `.gstack` link is an ordinary workspace link. `SANDY_AUTO_APPROVE_PRIVILEGED` does not cover it (as for every entry of this gate). What the host does at `.gstack` before the mount is in §6 "Workspace State (gstack)" (#545).
- **Every by-name path, whatever its target (2.11.1).** The scan's classification (`_sandy_symlink_classify`) and the pre-`docker run` check (`_sandy_symlink_path_unjudged`, (d)) ask one predicate, `_sandy_symlink_is_byname_rel`, for "a link here is judged wherever it points": a protected path, a copied tree, `.gstack` while `gstack` is on, or any other entry of `_sandy_symlink_byname_rels` (the gitdir a `.git` file names in the workspace, with `config`, `hooks`, `info`, `packed-refs`, `commondir` and `config.worktree`; `config`, `hooks`, `info`, `commondir` and `config.worktree` of every submodule gitdir under `.git/modules` and that gitdir's `modules/`; `worktrees/`, each entry in it and each admin directory's `commondir` and `config.worktree`; the `core.hooksPath` directory). Before, both judged a target outside `$HOME` only at the first three, so a `.git` file `gitdir: vendor/g` with `vendor/g/config` (or `hooks`, `info`, `commondir`, `config.worktree`, a submodule's `config`, `hooks` or `info`, or a worktree admin directory's `commondir`) linked to a host file outside `$HOME` launched with no prompt, and the by-name `:ro` mount handed that file to the container (Docker follows a link at a `-v` source). Now such a link joins the dangerous-symlink set (a headless or non-TTY launch refuses it; not covered by `SANDY_AUTO_APPROVE_PRIVILEGED`), is mounted by its by-name mount after approval (no second mount is made for it), and one planted after the gate is refused by (d). The two use the same predicate on purpose: a path (d) refuses that the scan did not judge would be refused on every launch, and "Launch again" could never help. The list is read on first need, once per scan and once per (d) check (`_SANDY_BYNAME_LOADED`; (d) also adds the `core.hooksPath` directory the mount loop actually mounted, `_extra_hooks`, which its `-v` source is spelled from), so a workspace with no link that leaves it at such a path never reads it. A `core.hooksPath` directory that resolves outside the workspace gets no mount (E.10); a link there is judged all the same, as a link at a protected path is. Paths with a `node_modules` or `.venv*` component stay out of the scan and of (a), as before, so (d) refuses one of those that leaves the workspace (§238(nm)). Guarded by §259.
- **Under `--start` the supervisor scans again** (E.1a), with the same prune and the same `SANDY_SYMLINK_SCAN_SKIP`, so `--start` scans twice (the approval pass, then the supervisor), as before 2.9.0; with the key set both scans leave its directories out.

Each symlink's real path is checked against the workspace root. If any escape, sandy consults the persisted approval list `<SANDBOX_DIR>/.sandy-approved-symlinks.list` (one `<link>\t<target>` per line). The handling is one of three paths:

1. **No approval list yet (first launch):** prompt the user with
   ```
   These could allow Claude to access files outside the sandbox.
   Proceed anyway? [y/N]
   ```
   On `y`/`Y`, sandy writes the current set to the approval list and proceeds. Anything else aborts with exit 1.

2. **Current set is a subset of the approved list:** proceed silently. Sandy rewrites the list to drop entries the user has deleted (symlink removal is benign).

3. **Current set contains an entry not in the approved list:** **hard error**, naming the new symlink(s), with no re-prompt. Rationale: a y/N that fires every session can be trained past; a hard error forces a deliberate user action. Remediation is `rm` the offending link (restoring the approved state), or `rm <SANDBOX_DIR>/.sandy-approved-symlinks.list` to clear the persisted approval and get a fresh prompt on the next launch.

When the user accepts, each symlink target is mounted into the container (see Section 9, Symlink Protection). Mount path depends on symlink type:
- **Absolute**: `-v "<resolved_host_path>:<raw_symlink_value>"`
- **Relative**: `-v "<resolved_host_path>:<HOME_relative_container_path>"`

Deduplicated by container mount path.

### E.10 Protected File Mounts

Three *static* categories, sourced from the single-source-of-truth helpers in `sandy` (`_sandy_protected_files`, `_sandy_protected_git_files`, `_sandy_protected_dirs`) and exposed to the test harness via `sandy --print-protected-paths`, which emits `file:<path>`, `gitfile:<path>`, and `dir:<path>` lines — **plus one dynamic mount** (a redirected `core.hooksPath`, resolved per-workspace at launch) that is *not* part of `--print-protected-paths`, because it depends on the workspace's git config, which the pure pre-workspace fast-path handler can't see. See §9 for the full path list and threat model.

**Regular files — existence-gated (0.11.2)**:
```bash
while IFS= read -r f; do
    [ -e "<WORKSPACE>/$f" ] && -v "<WORKSPACE>/$f:<CONTAINER_WORKSPACE>/$f:ro"
done < <(_sandy_protected_files)
```
The always-mount-with-empty-fixture pattern was reverted for files in 0.11.2 because Docker creates mount targets on the host inside the rw workspace bind, causing 0-byte stub files to appear in the user's workspace (breaking direnv and polluting `git status`). See §9 for the residual F3 gap and its host-side detection mitigation.

**Git-tree files — existence-gated** (meaningless without a real git repo):
```bash
while IFS= read -r f; do
    [ -f "<WORKSPACE>/$f" ] && -v "<WORKSPACE>/$f:<CONTAINER_WORKSPACE>/$f:ro"
done < <(_sandy_protected_git_files)
# 2.9.0: a .git FILE (worktree / submodule checkout) names the host's gitdir
[ -f "<WORKSPACE>/.git" ] && [ ! -L "<WORKSPACE>/.git" ] && \
    -v "<WORKSPACE>/.git:<CONTAINER_WORKSPACE>/.git:ro"
```

**Directories — existence-gated** (same model as files; absent dirs are covered by session-end detection, §9):
```bash
while IFS= read -r d; do
    [ -d "<WORKSPACE>/$d" ] && -v "<WORKSPACE>/$d:<CONTAINER_WORKSPACE>/$d:ro"
done < <(_sandy_protected_dirs)
```
(The `--print-schema` JSON field listing these dirs is still named `dirs_always_mount` — the name is historical, kept for introspection-schema stability; see SPEC_INTROSPECTION.md.)

**Dynamic — redirected `core.hooksPath`** (per-workspace, resolved at launch; see §9):
```bash
_extra_hooks="$(_sandy_extra_hooks_dir "<WORK_DIR>")"
[ -n "$_extra_hooks" ] && [ -d "<WORK_DIR>/$_extra_hooks" ] && \
    -v "<WORK_DIR>/$_extra_hooks:<CONTAINER_WORKSPACE>/$_extra_hooks:ro"
```
Mounts the git-consulted hooks directory — the *configured* path, not its canonical target, so a symlinked hooksPath can't be swapped — when it resolves inside the workspace and is neither `.git/hooks`, the workspace root, nor an already-static-protected dir. Not emitted by `--print-protected-paths` (workspace-git-config dependent).

**Submodule gitdir walk** — after the above loops:
```bash
_protect_submodule_gitdirs "<WORK_DIR>/.git/modules" "<CONTAINER_WORKSPACE>/.git/modules"
# When .git is a file (submodule worktree / --separate-git-dir):
[ -d "<GITDIR_HOST>/modules" ] && \
    _protect_submodule_gitdirs "<GITDIR_HOST>/modules" "<GITDIR_CONTAINER>/modules"
```

For each submodule gitdir found under the root (§9: by structure, no depth limit), the helper emits, each only if present: `config:ro`, `hooks:ro`, `info:ro`, `commondir:ro`, `config.worktree:ro`, and the worktree admin files of its `worktrees/` (`_protect_worktree_admin_dirs`, also run for the top-level `.git` and for `$GITDIR_HOST`).

**`$SANDY_HOME/.empty-ro-file`** (zero-byte) and **`$SANDY_HOME/.empty-ro-dir/`** (empty) are created idempotently by `ensure_build_files()` on every launch and live alongside the generated Dockerfiles.

### E.11 Writable Sandbox Overlays

For each of `commands`, `agents`, `plugins`:
```bash
# Only mount if the workspace has .claude/<subdir> OR the sandbox already has data
if [ -d "<WORKSPACE>/.claude/<subdir>" ] || [ -d "<SANDBOX>/workspace-<subdir>" ]; then
    mkdir -p "<SANDBOX>/workspace-<subdir>"
    -v "<SANDBOX>/workspace-<subdir>:<CONTAINER_WORKSPACE>/.claude/<subdir>"
fi
```

This hides host content at these paths and provides a writable overlay from the sandbox.

### E.11a Screenshot Mount (conditional)

If `SANDY_SCREENSHOT_DIR` is set on the host (and passes validation):
```bash
-v "<SANDY_SCREENSHOT_DIR>:/home/sandy/screenshots:ro"
-e "SANDY_SCREENSHOTS_PATH=/home/sandy/screenshots"
```

Read-only by design — the agent must never mutate the host's screenshot folder. The container-side path is fixed (`/home/sandy/screenshots`) so the `/ss` slash command files generated by `user-setup.sh` and the `sandy-ss-paths` helper baked into the base image can hardcode it.

Validation (run at launch, before any `docker run`):
- Reject shell metacharacters (`; $ \` & | < >`).
- Reject `$HOME` and `/` after canonicalizing both the screenshot path and `$HOME` (`pwd -P`, then the macOS firmlink fold of D.8), including symlink aliases of the home directory.
- Missing directory → warn-and-skip (clear `SANDY_SCREENSHOT_DIR`, no mount). Hard-erroring would be noisy; auto-creating the host dir would silently materialize an empty folder where the user expected content.

`SANDY_SCREENSHOT_DIR` has no default. Unset = no mount, no env var, no skill files generated. See §7 step 4a (`user-setup.sh`) for the per-agent skill file generation that runs container-side once the mount is in place.

### E.11a-tz Host Timezone (conditional, 2.4.0, #384)

When the host zone resolves (D.5a):
```bash
-e "TZ=<zone>"      # e.g. America/Denver, or a POSIX rule string
```

A runtime flag, never a build input: the agent image is shared by every sandbox and cached on `BUILD_HASH`, so baking the zone in would force a rebuild after travel or a DST-policy change and carry one host's zone into an image `--rsync` moves elsewhere. Not a config key — the host's own `$TZ` is the override. Emitted in the shared `RUN_FLAGS` assembly after both the foreground (`--rm -it`) and daemon (`-d --restart unless-stopped`) initialisations, so both paths carry it — right after `--network`, **before** the feature-manifest export loop: docker applies repeated `-e` last-wins, so a manifest that `expose`s `TZ` (an operator's explicit choice) wins over the resolved host zone. An operator's `SANDY_EXTRA_ENV=TZ` does not race it either: `_load_sandy_extra_env` exports the value into sandy's own environment, so step 1 of D.5a resolves to it; the `--start` supervisor resolves it in its own process, which inherits the client's environment. The egress proxy container does not get it. Unresolved → no flag, and the container reads UTC as before. Visible effects: `date`, `ls -l`, git's local display, and the tmux status-bar clock follow the host.

### E.11b User-defined Env Passthrough (conditional)

If `SANDY_EXTRA_ENV` is set (privileged tier; comma-separated env-var names):

**The name list composes (2.4.0, #388).** The effective list is the union of every host list (`$SANDY_HOME/config`, then `$SANDY_HOME/.secrets`), every **approved** workspace list (`$WORK_DIR/.sandy/config`, then `$WORK_DIR/.sandy/.secrets`), and an env-set `SANDY_EXTRA_ENV` — deduplicated, each name keeping the position of its first occurrence (host names first, then names the workspace adds, then names the environment adds). An env-set list **adds**; it does not replace — `SANDY_EXTRA_ENV` is the one key where env is not a complete override, because a replacement is exactly the silent drop being fixed. Before 2.4.0 the source loaded last replaced the whole list, so a workspace forwarding one token of its own silently dropped every name the operator forwards host-wide. Approval is unchanged: a workspace's names join the union only once approved (headless/non-TTY drops them, and the host and env names are still forwarded). `_load_sandy_config` records the per-source lists rather than exporting them, the approval step only marks the workspace lists admitted, and `_load_sandy_extra_env` builds the union and exports it as `SANDY_EXTRA_ENV`, so the container's own `SANDY_EXTRA_ENV` names every forwarded name. When more than one source contributes (or under `SANDY_VERBOSE`), the launch prints the effective list and which source named what. `--validate-config` on a workspace file says the names are **added to** the host list.

```bash
# For each name listed:
-e "<NAME>=<VALUE>"
```

Source resolution for each `<VALUE>` (env wins absolutely; among files, last-match-wins iteration in standard precedence order):

```
env  >  $WORK_DIR/.sandy/.secrets  >  $WORK_DIR/.sandy/config
      >  $SANDY_HOME/.secrets        >  $SANDY_HOME/config
```

Workspace sources are consulted for values, matching the standard `_load_sandy_config` precedence (workspace overrides host). The security boundary lives on the *names*: `SANDY_EXTRA_ENV` is privileged-tier, so a workspace setting it triggers the passive-privileged approval prompt. Once a name is approved, the value can come from any of the four files (or env).

**`SANDY_AGENT_ARGS`** (privileged tier, since 1.3.0) and the per-agent operator override **`$SANDBOX_DIR/agent-args.<agent>`** (#per-agent-args): extra CLI arguments appended to the resolved agent command on every launch. After the passive-privileged approval resolves (so an unapproved workspace `SANDY_AGENT_ARGS` value is empty and contributes nothing), the value is tokenized by a shared host-side function, `_sandy_filter_agent_args()`: it normalizes newlines/CRs to spaces (`tr '\n\r' '  '`) so a multi-line file behaves the same as a whitespace-separated config value, then **whitespace-splits** into argv (`read -ra` — never `eval`), dropping `-p`/`--print`/`--prompt` with a warning (headless-mode flags can't work from config/a file — host-side headless detection already ran). The same tokenizer serves both `SANDY_AGENT_ARGS` and an `agent-args.<agent>` file, so there is exactly one filtering path.

As of 2.1.0 (#348) there is a THIRD source: a feature manifest's `agent_args`. It composes differently from the other two — **additive, first, and never suppressible**. The `agent-args.<agent>`-beats-`SANDY_AGENT_ARGS` exclusivity exists because those two are the same actor speaking from two places and sandy discards source attribution at the approval step, so it refuses the ambiguity; a feature is a different actor whose arguments are part of its own wiring, applied unconditionally exactly as its mounts are. Several features compose in sorted slug order, and each feature's tokens are filtered separately so a dropped mode flag can name the feature that supplied it. Final order: sandy's own flags → feature args → operator args → command-line pass-through. Sandy defines the ORDER; PRECEDENCE belongs to the agent's own parser, so this is deliberately not documented as "the operator wins".

**As of 2.3.0 (#363) that rule carries an exception, because it was load-bearing and wrong for part of its range.** It used to justify itself with `claude --mcp-config` being variadic — generalizing one repeatable flag into an assumption about every flag. For a flag the parser reads ONCE, a second occurrence is not precedence, it is DATA LOSS: it silently discards the first contributor, and sandy is the only layer that knows two contributors existed. Measured on Claude Code 2.1.278, `--append-system-prompt-file`, `--append-subagent-system-prompt-file` and `--system-prompt-file` are all last-wins, while `--mcp-config`, `--add-dir`, `--plugin-dir` and `--plugin-dir-no-mcp` carry real collectors.

`_sandy_aa_compose()` therefore runs after the three sources are merged, over the contributor list **with labels**, consulting a small published policy table (`_sandy_aa_compose_table`, surfaced as `--print-schema` → `manifest.agent_args_compose`). At **two or more** contributors of a listed flag:

- `concat` — resolve each container path back to its host source through sandy's own feature mount table (longest destination prefix wins), concatenate in pass order into `$SANDBOX_DIR/agent-args-composed/<agent>.<flag>.md` with a provenance header per section, mount that directory `:ro` at `/opt/sandy/agent-args/`, and rewrite the argv to pass the flag once.
- `report` — the flag replaces rather than appends, so there is no correct merge: warn naming every contributor, and change nothing.
- a value under no mount sandy made is unreadable to it, so the collision is reported and the argv left alone. Fail open on what sandy cannot see; the collision is still proven.

At **one** contributor nothing happens at all and the argv is byte-identical to 2.2.0 — composition engages only where the alternative is a contribution vanishing. The outcome is recorded in the session marker as `agent_args_composed` and surfaced by `--print-state`.

Unlike pre-1.8.0, the result no longer rides a single top-level `set --` prepend onto `"$@"` (that mechanism could only ever apply ONE value to every pane in a multi-agent combo). Instead, once `$SANDBOX_DIR` resolves, sandy loops over the selected agents and resolves ONE value per agent: the `agent-args.<agent>` file if it exists and filters to at least one surviving token, else the filtered `SANDY_AGENT_ARGS` value, else empty. When both a file and a non-empty `SANDY_AGENT_ARGS` exist for the same agent, **the file wins** — never merged — and sandy prints a one-line notice naming the override (source-agnostic, since approval discards whether the surviving `SANDY_AGENT_ARGS` came from workspace, host, or env). The five results are forwarded into the container as five internal env vars, `SANDY_AGENT_ARGS_CLAUDE`/`_GEMINI`/`_CODEX`/`_OPENCODE`/`_GROK` (via plain `-e`, never the secrets channel — these are not secrets) — not config keys, no `_sandy_key_metadata` row, invisible to `--print-schema` and un-settable from any config file.

Container-side, `_sandy_build_agent_cmd` (the single dispatcher every pane's command construction goes through, including all four multi-agent panes) looks up the calling pane's own agent name against each agent's own env var, `read -ra`-splits the matching value, and **prepends** the resulting tokens onto that pane's own `"${@:2}"` immediately before dispatch — preserving the exact ordering the old top-level prepend gave (sandy flags → config/file tokens → CLI pass-through args), since `build_claude_cmd` scans its own `"$@"` for `--continue`/`--resume` and codex/opencode scan for headless-subcommand selection, and every builder still emits `_sandy_translate_args` last for the actual `%q` quoting (one quoting path, unchanged). The `claude --remote` branch bypasses `_sandy_build_agent_cmd` entirely (it hand-assembles `AGENT_CMD`), so it separately prepends its own `SANDY_AGENT_ARGS_CLAUDE` tokens using the same `read -ra` + its own existing `%q` loop. It is deliberately **not** added to the `--start` re-exec argv as a *second* injection — the `--start` supervisor re-enters the full normal launch flow (config load → the per-agent resolution above → env-forward), so no double application and no extra plumbing. v1 limitation: no embedded-space/quoted-arg support (a value is split on runs of whitespace); `schema_version` stays `1` (additive).

Validation rules:
- Names must match `^[A-Z_][A-Z0-9_]*$` (POSIX env-var convention) — invalid names are skipped with a warning.
- Names that collide with `SANDY_PRIVILEGED_KEYS` or `SANDY_PASSIVE_KEYS` are skipped (those have their own typed path).
- A listed name with no value anywhere produces a launch-time warning, not a failure (the user may have intended a per-host or shell-defined value that's currently absent on this machine).

Use case: tokens for user-installed MCP servers / agent tooling that sandy doesn't know about (Home Assistant API, internal corp APIs, etc.). Without this, users would have to hardcode tokens in `<workspace>/.mcp.json` (less secret-management-friendly) or fork the sandy script.

### E.11c Protected feature submounts (2.8.0, #444)

**Protected submounts (2.8.0, #444).** Optional `submounts` projects a
read-only file or directory beneath a declared feature mount. Entries require
`parent` (a declared mount name), relative `path` (beneath its computed container
destination), and feature-relative `from`; `${slug}` is expanded. `mode` defaults
to `ro` and accepts only `ro`. Optional `agents` contains distinct known agent
names; absent/empty applies to all selected agents. A partial match in a
multi-agent container refuses the whole feature pass. Parents are emitted before
children. Invalid paths, duplicate/overlapping destinations, symlink components,
missing sources or destinations, and file/directory type mismatches refuse
launch. Both endpoints must already exist: no Docker-created destination stub.
The canonical child **source** must neither lie inside nor contain any writable
mount source, including its parent. The canonical child **destination** must
neither lie inside nor contain any other writable mount source; its own parent
is the necessary exception for that destination check only. Thus `work/data` →
`work/results` is refused when `work` is writable. Keep protected sources in a
separate tree, outside writable mount sources. `--print-schema` publishes
`manifest.submount_keys` and `submounts` in `manifest.top_level_keys`; consumers
gate on membership, with `schema_version` still `4`. Guarded by §202, including
the full launch's mount-record-to-`-v` wiring and scratch-copy mutation checks.

For example, with pre-existing `work/results` and `protected/results`:

```json
{
  "mounts": [{"name":"work","from":"work","mode":"rw"}],
  "submounts": [{"parent":"work","path":"results","from":"protected/results"}]
}
```

The shared foreground/daemon launch assembly consumes the validated records as
`-v <feature>/work:/home/sandy/.<feature>/work` followed by
`-v <feature>/protected/results:/home/sandy/.<feature>/work/results:ro`.
No records from a failed feature pass are consumed. Node and jq accept the same
closed entry shape. No model, mailbox, deployment or host-service policy belongs
to this mechanism.

### E.11d Named Claude sessions (conditional, 2.9.0)

```bash
RUN_FLAGS+=(-e "SANDY_CLAUDE_SESSIONS_ACTIVE=${_SANDY_CS_ACTIVE:-0}")      # always; 1 only when they apply
[ "$_SANDY_CS_ACTIVE" = 1 ] && RUN_FLAGS+=(-v "$SANDBOX_DIR/launch/<id>/sessions:/opt/sandy/sessions:ro")
```

One directory per declared session, written host-side from the validated `.sandy/sessions/*.md` (see "Named Claude sessions" in §12). With sessions active, `SANDY_CHANNELS` is forwarded in a multi-agent combo too.

### E.11e Agent wrappers (conditional, 2.9.0)

```bash
RUN_FLAGS+=(-e "SANDY_AGENT_WRAPPER_<AGENT>=${SANDY_AGENT_WRAPPER_<AGENT>}")   # all seven, always; empty unless wrapped
```

A feature manifest may declare `"agent_wrapper": {"<agent>": "payload/<path>"}`: an executable on the feature's payload that the agent's **interactive pane** runs in front of the agent's own command. Sandy still builds the complete native command (model, effort, permission flags, `--no-daemon`, feature `agent_args`, operator args, CLI pass-through, a `resume` head), and the pane runs `<wrapper> <agent> <args...>; read -p ''`. The wrapper is expected to `exec` that argv, adding to it if it needs to. A wrapper that exits non-zero leaves the agent not started; there is no fallback to an unwrapped launch.

Rules, enforced host-side in the `# BEGIN agent wrappers` block (after the per-agent args block), each failing the launch with `_sandy_daemon_fatal` (exit `6` under a daemon client):

- **Manifest.** The value must start with `payload/`, pass the `entry` containment rule (`_sandy_fm_valid_relpath`), and the feature must declare a mount named `payload` with mode `ro`. Otherwise the manifest is refused, which takes its mounts with it. The agent must not be able to edit its own launcher.
- **One per agent.** Two selected features wrapping the same launched agent is an error naming both.
- **The file.** The host path behind the container path must be a regular, executable, non-symlink file.
- **Not wrapped:** headless (`-p`), `--remote` and `sandy --login` (each prints one `info` line naming why). A claude wrapper while named Claude sessions are active is refused, since the sessions themselves are started elsewhere.
- **Stale image.** Every generated agent Dockerfile carries `LABEL sandy.agent_wrapper=1`. When a wrapper was adopted and the image about to run lacks the label (a build deferred by #218, or an older cached image), the launch is **refused** (block `# --- BEGIN stale-image agent wrapper refusal`), because that image would start the agent unwrapped. Compare the feature-entries case, which only warns: there, nothing starts, rather than the wrong thing.

All six `SANDY_AGENT_WRAPPER_*` are initialized empty unconditionally, so a value exported by the launching shell never reaches the container. Container-side, `_sandy_build_agent_cmd` takes its own agent's value, ignores anything not under `/opt/sandy/features/<feature>/` or containing `..`, and `_sandy_wrap_cmd_exit_pause` prefixes it `%q`-quoted. Headless commands return before the prefix, and the codex login pane returns before `_sandy_wrap_cmd_exit_pause`. Recorded as `agent_wrappers` in the session marker and `--print-state`. Guarded by `run-tests.sh §209`.

### E.11f Ancestor pins (conditional, 2.9.0)

Run once, on the fully assembled argv, just before the pre-`docker run` mount-source check (`_sandy_symlink_check_mounts`, E.9 (d)), so the pins' sources are checked too:

```bash
# for every -v whose destination lies strictly under <CONTAINER_WORKSPACE>/,
# for each directory <a> strictly between the workspace root and it:
[ -d "<WORKSPACE>/<a>" ] && ! _sandy_path_symlink_component "<WORKSPACE>" "<WORKSPACE>/<a>" && \
    -v "<WORKSPACE>/<a>:<CONTAINER_WORKSPACE>/<a>"          # read-write, no :ro
```

The same walk runs a second time for the gitdir a `.git` file names when that gitdir is mounted outside the workspace (a submodule checkout, `--separate-git-dir`): destinations under `GITDIR_CONTAINER` are walked from `GITDIR_HOST` (`_sandy_pin_under`, same no-link, existence and dedupe rules), so `<gitdir>/modules`, `<gitdir>/modules/<n>`, `<gitdir>/worktrees` and `<gitdir>/worktrees/<w>` are pinned; their pins follow the gitdir's own mount in the argv and precede the mounts beneath it. Derived from the argv (`_sandy_pin_mount_ancestors`), so every mount site inside the workspace is covered: the E.10 `:ro` mounts and the submodule walk, the E.11 overlays, the E.10 dynamic `core.hooksPath`, an E.8 gitdir inside the workspace, and any later one. The walk for a destination stops at the first ancestor that is a link or is absent; a destination is cleaned lexically first (`//`, `/./`, `x/..`), as Docker cleans it, so a relative `core.hooksPath` such as `tools/x/../hooks` pins `tools`, and one whose `..` climbs above the workspace root is skipped. An ancestor that is already a mount destination, or already pinned, is not repeated. A typical repository gets `.git`, `.github` and `.claude`, plus `.git/modules` and one pin per directory down to each submodule gitdir (`.git/modules/lib`, `.git/modules/lib/a`). Nothing is pinned when the argv has no mount inside the workspace.

**Order.** When there is at least one pin, the argv is rebuilt as: every element up to and including the workspace mount (E.7), then the pins (parents before children, in first-seen order), then every other `-v` whose destination lies inside the workspace (each in its original order, so an E.8 in-workspace gitdir mount, assembled before E.7, moves after it), then the rest of the argv in its original order. Docker also sorts mounts by destination depth before mounting, so a parent is mounted before a child either way; the explicit order does not rely on it. The pin is a bind of a directory onto itself, so it shows the same content the workspace mount already shows there, and the deeper `:ro` and overlay mounts land on top of it.

**Other entry points.** `--attach` and `--exec` use `docker exec` and inherit the container's mounts, and named Claude sessions run inside the same container; a daemon's restart policy restarts the same container with the same mounts; `--update-sessions` recreates each container through this same assembly, so it gets the pins too.

**After the pins.** Once `_sandy_symlink_check_mounts` (then `_sandy_gitdir_check_mounts`, then `_sandy_check_file_mount_targets`, E.11g) has passed, `_sandy_protected_hash_snapshot` records every `:ro` file mount (§9 "Protected file contents") and, on macOS, `_sandy_uchg_lock` sets the session's file locks and prints their notice (§9 "macOS lock"); both run on every launch path, `--start` supervisors included.

**macOS (Docker Desktop, OrbStack).** A pin is a bind of a subdirectory of the already-shared workspace, like every E.10 mount, and needs nothing else from the file-sharing layer. A rename across a pin boundary inside the container returns `EXDEV`, as it does across any bind.

### E.11g File mounts inside a sandbox home (#646)

`_sandy_check_file_mount_targets` reads the assembled `RUN_FLAGS` (never changing it) and judges every `-v` whose destination, cleaned as Docker cleans it (`_sandy_pin_clean_rel`), lies strictly inside another `-v` mount whose source is under `$SANDBOX_DIR` (the *anchor*; the one with the longest destination). Today that is the four credential temp-file binds (`.claude/.credentials.json`, `.gemini/oauth_creds.json` or `tokens.json`, `.codex/auth.json`, `.local/share/opencode/auth.json`). The host path the bind lands on is the *target* (`<anchor source>/<rest of the destination>`).

- A bind whose source resolves to a directory, through a link too (a stow-managed `~/.claude/hooks`), is a directory bind (the host `~/.claude/hooks` mount) and is not judged.
- Any other bind's source must be a regular file and not a link; a missing source, a directory, a link or a special file is refused naming the source and the container path. (A source that is a regular file but not shared with Docker Desktop's VM looks ordinary to the host and cannot be detected; Docker reports that itself.)
- The target is walked from the anchor's source (`_sandy_path_symlink_component`, every component including the last); a link at or on the way to it is refused, never followed and never removed. Links above the anchor source are not judged.
- Absent, or a regular file: nothing happens and nothing is printed. An empty directory is removed with `rmdir` (which is also the emptiness test, and never acts on a link), with one warning, `Removed an empty directory at <target>: ...`, and the launch goes on. A non-empty directory, a named pipe, a socket, a device file, or a file's parent that is not a directory is refused.

Every problem is printed (`Cannot mount a file at <container path>: ...`, with an `ls -la '<path>'` line for the target ones), then `Nothing was started.`, the `.fatal` marker (`_sandy_daemon_fatal`, so the `--start` client exits `6`) and exit `1`. It is not an approval gate. It runs once for every launch path, because they share one `docker run`.

### E.12 Persistent Package Mounts

```bash
-v "<SANDBOX>/pip:<HOME>/.pip-packages"
-v "<SANDBOX>/uv:<HOME>/.local/share/uv"
-v "<SANDBOX>/npm-global:<HOME>/.npm-global"
-v "<SANDBOX>/go:<HOME>/go"
-v "<SANDBOX>/cargo:<HOME>/.cargo"
```

If `gstack` is in `SANDY_SKILL_PACKS`:
```bash
-v "<WORKSPACE>/.gstack:<HOME>/.gstack"
```
Note: gstack mounts from the **workspace**, not the sandbox — see §6 "Workspace State (gstack)" for rationale and the one-shot migration from the legacy `<SANDBOX>/gstack/` location. A `.gstack` link is judged by the dangerous-symlink gate wherever it points, inside the workspace too, and refused by the pre-`docker run` check when it was not judged (E.9, #544); one onto the workspace, `.git`, the gitdir, a protected path or a copied tree, a dangling one, and a non-directory refuse the launch (§6, #544, #545).

### E.12a Feature entry state mounts (conditional on one or more entries this launch; 2.2.0 #353, every entry made identical 2.6.0 #382 decisions 4-5)

```bash
-e "SANDY_FEATURE_ENTRIES=<feature1>=<container path> <feature2>=<container path> ..."
-v "<SANDBOX>/feature-state/<feature1>:/opt/sandy/feature-state/<feature1>"
-v "<SANDBOX>/feature-state/<feature2>:/opt/sandy/feature-state/<feature2>"
```

One `-e` naming the full adopted list, plus one `-v` per adopted entry — all
identical in shape, since 2.6.0 there is no longer a "relay-designated" entry
that gets a different mount, a different env var, or a second mount of the
same directory. Emitted only when `_sandy_fe_list` is non-empty once the
host-side non-start skip block (below) has run; with **zero** entries none of
this runs and zero `RUN_FLAGS` are emitted for it. `SANDY_HANDOFF_RELAY` and
`SANDY_RELAY_STATE` are **never** emitted, exported, or read anywhere in this
path any more — see the removed-mechanism note below.

Each entry's path comes from a feature manifest `entry` selected for this
sandbox (`$SANDY_HOME/features/<name>/feature.json`, `"entry":
"payload/<file>"`), which the host resolves to
`/opt/sandy/features/<name>/<file>`. `<SANDBOX>/feature-state/<feature>/` is
created host-side (`mkdir -p`) for **every** adopted entry, uniformly, before
`RUN_FLAGS` is assembled — see "Host-side launch assembly for feature
entries" in E.16. The mount is **rw** because the supervisor writes `.state`,
`.startup` and `supervisor.log` there — which means the agent can write them
too, so they are diagnostics, never a trust signal. It lives under
`/opt/sandy`, sandy's own in-container namespace, not the agent home: these
are sandy's supervisor's files, not the entry's, and `~/.sandy` in-container
would read as the host config root. An entry finds its own directory by
reading `SANDY_FEATURE_STATE` (exported to that entry's own process only),
never by constructing the path.

> **Removed in 2.2.0: the `~/.handoff` tree.** Until then this section mounted
> `<SANDBOX>/handoff/{outbox,inbox,peer,relay}` at `/home/sandy/.handoff/…`
> under `SANDY_HANDOFF_DIRS` (default on since 1.10.0), with a
> `$SANDBOX_DIR/.handoff-enabled` override marker and a `~/.handoff`
> workspace-collision guard. #352 removed the `inbox`/`outbox`/`peer` lanes
> and their `SANDY_HANDOFF_INBOX`/`_OUTBOX`/`_PEER` env vars, #353 moved relay
> state here, and #355 removed the rest: the directory, the key (setting
> `SANDY_HANDOFF_DIRS` is now a hard error naming the replacement), the marker
> and the `handoff{}`/`handoff_enabled` reporting. A feature that needs
> directories declares them as manifest `mounts` (`mode: ro` for a
> host-written inbound lane); see `docs/design/FEATURE-MANIFEST.md`.

> **Removed in 2.6.0 (#382, decisions 4-5): `relay-state/`, the shared
> directory of the single "relay-designated" entry, and the `SANDY_RELAY_STATE`
> / `SANDY_HANDOFF_RELAY` variables that named it.** Through 2.5.x, the first
> entry adopted (sorted feature-directory order) used
> `<SANDBOX>/relay-state` — mounted at **both**
> `/opt/sandy/relay-state` and `/opt/sandy/feature-state/<feature>` — while
> `SANDY_HANDOFF_RELAY` carried its container path as the internal channel and
> `SANDY_RELAY_STATE` named its directory. 2.6.0 removed the designation
> entirely: every entry now uses its own `feature-state/<feature>`
> identically, as described above. A leftover `<SANDBOX>/relay-state/` from a
> pre-2.6.0 sandbox is **removed** the next time that sandbox launches — `rm
> -rf --` (a symlink is unlinked, never followed), one `info` line naming the
> removal — rather than migrated into a feature-state directory, since the
> designation it tracked no longer exists. Nothing recreates it. This block
> runs after the approval pre-pass exit and under the workspace lock with the
> busy-gate already passed, so no running container ever has it mounted when
> it runs.

**Fail-the-launch rule (acceptance criterion 7) and the three skips (criterion 8).**
There is no host-side path-shaped validation of entry paths any more — the
metacharacter/whitespace/`..`/host-existence checks this section used to
describe (against a workspace-relative or workspace-absolute
`SANDY_HANDOFF_RELAY`) are gone along with the internal channel they
validated. What replaces them: a manifest entry's path is already constrained
at the **source** by `_sandy_fm_valid_relpath`/`_sandy_fm_valid_segment`
([A-Za-z0-9._-] segments only, no `..`), and is always an absolute path under
`/opt/sandy/features/<feature>/<file>` — never a workspace-relative or
workspace-absolute one the host would need to resolve. The container
independently re-validates every `SANDY_FEATURE_ENTRIES` token
(`*[!A-Za-z0-9._/=-]*`) before using it. The in-container
`_sandy_supervise_entry` (Appendix A.6, 2.4.0 #381 — one instance per entry,
not one function total, and since 2.6.0 identical for every entry) is
therefore the **sole** detection point for a configured entry that cannot
start (a missing or non-executable in-container path, an unmounted state
directory, no `flock` binary): it `exit 1`s and the container dies before any
tmux session exists — `--start` classifies the container as crash-looping,
exit `7`, and dumps the container log tail. An entry whose first run exits
non-zero within 5s is caught by the startup window instead, which since 2.9.0
(B5) runs after the panes exist: the session is torn down, an interactive
launch exits `1`, and `--start` exits `6` (it was `7`); see "Feature-entry
startup window" in §12. The option of silently dropping an entry that
cannot start rather than failing the launch was considered and rejected — it
would keep the launch alive with a supervised entry the launch claimed to run
silently absent, and it would make a `feature_entries` member in the marker
ambiguous with an entry that was never configured at all (this rule is
unconditional and does not depend on what `crossSessionInbound` resolves to —
see §C.2a, decision 6).

Three cases are deliberate **skips**, not failures: headless
(`-p`/`--print`/`--prompt`), `sandy --remote` (no tmux session for any entry
to target) and `--provision` (a launch stopped as soon as it is verified, so
an entry would live seconds and deliver nothing). This is the block now
headed `# BEGIN feature entries: non-start cases` / `# END feature entries:
non-start cases` (renamed from `# BEGIN/END handoff relay` in 2.6.0, #382 —
three EVAL-span consumers in `run-tests.sh`, §142/§159/§173, re-anchor their
end to the new header). For a non-empty `_sandy_fe_list` under any of the
three, sandy logs `feature entries not started (<reason>): <feature1>,
<feature2>, ...` — naming **every** adopted entry, comma-separated — and
clears both `_sandy_fe_list` and `SANDY_FEATURE_ENTRIES`, so none of the E.12a
flags above is emitted, the conditional default in §C.2a resolves to
`refuse`, and the marker's `feature_entries` reports `{}`. There is no
host-side path check left to run before this skip decision, since none
exists any more.

### E.12b Status-brief directory mount (all launches, 2.17.0, #744)

```bash
-v "<SANDBOX>/brief:/opt/sandy/brief"
-e "SANDY_BRIEF_DIR=/opt/sandy/brief"
```

On the agent container of every launch (any agent, a combo, headless, `--start`, `--remote`, `--provision`, `--login`), never on the proxy's. The mount is read-write: the agent writes `<agent>.json` there (Appendix C.11). `<SANDBOX>/brief/` is created once and kept with its contents across launches; sandy never replaces a file in it. A link at that path, or a file where the directory belongs, is removed (never followed) and replaced by an empty directory, with a warning. The mount is emitted after the agent-home mounts, so the exact-homes check (§177(1)) never sees it. `/opt/sandy/brief` is a mount point, so inside the container the agent can write the files in it but cannot rename or remove the directory.

### E.13 Sandbox Mount

When the launch includes `claude`, the sandbox's `claude/` subdirectory (not the sandbox directory itself) becomes `~/.claude` inside the container:
```bash
-v "<SANDBOX_DIR>/claude:/home/sandy/.claude"
```

### E.13a Seed `settings.json` (conditional on `claude` agent)

As of 0.11.3, there is no child overlay on `settings.json`. The file lives at `<SANDBOX_DIR>/claude/settings.json` inside the rw sandbox mount (E.13) and is regenerated host-side by the pre-launch seed step (§4 Seeding) every launch. The regeneration re-reads the host `~/.claude/settings.json`, overlays sandy defaults and marketplaces, and preserves `enabledPlugins` from the previous sandbox session. No additional mount flag is emitted.

Rationale: the pre-0.11.3 approach used a `:ro` child overlay (`<SANDBOX_DIR>/.seed-settings.json → /home/sandy/.claude/settings.json:ro`), but that caused `/plugin install` to fail with EROFS because Claude Code writes the plugin list to `settings.json` at install time. The merge-preserving rw approach trades strict F6 reset-on-launch for functional plugin installs, while still guaranteeing sandy-managed keys are re-overwritten every launch.

### E.13b `sandy --login <agent>` (#428)

Logs an agent in so its credential persists in the workspace's sandbox. `codex` and (2.13.0, #611) `antigravity` are supported; the others already have a route, which the error names (claude: read from the host at every launch, so log in there; grok: `grok login` in-session, `~/.grok` is rw; gemini and opencode: host-side auth that sandy reads at each launch). An early dispatcher placed after `--exec`, before config loading and the mutex.

Codex needs it twice over: plain `codex login` binds a callback on the **container's** `localhost:1455`, which a host browser cannot reach (and under the egress proxy the agent has no inbound path at all), so the login must be `codex login --device-auth` (verified on codex-cli 0.160.0); and on the api_key path `auth.json` is a `:ro` overlay that no login can write.

| route | when | what runs |
|---|---|---|
| live | a container runs for the workspace (same lookup as `--exec`: daemon label, then the exact foreground name) | `sandy --exec --workspace <wd> -- codex login --device-auth`, after checking the container's mounts: `/home/sandy/.codex` must be a **rw** bind (a combo without codex has none, and the login would land on tmpfs) and `/home/sandy/.codex/auth.json` must not be a `:ro` overlay (the api_key path). Either failure exits `1` naming the fix: stop the session, rerun |
| one-shot | nothing runs | `SANDY_LOGIN_AGENT=codex sandy --agent codex --workspace <wd>`: the normal launch (image, mounts, egress, approvals all unchanged), whose single pane runs `codex login --device-auth`, reports the result and waits for Enter |

**Antigravity** (`sandy --login antigravity`) has the one-shot route only. agy has no `login` subcommand: its TUI's first screen is the sign-in (paste-the-code OAuth, no listening port, so it works in a container). `SANDY_LOGIN_AGENT=antigravity sandy --agent antigravity --workspace <wd>` is a normal launch whose pane runs `agy`, then reports whether a sign-in was saved: a non-empty regular file, not a link, at `~/.gemini/antigravity-cli/antigravity-oauth-token-unified` (agy 1.5.x) or `antigravity-oauth-token` (#692). It passes no credential (`GEMINI_API_KEY` and ADC are withheld), removes `modelProvider` from agy's settings (C.7d) and is never refused for lacking a credential. With a container already running for the workspace it is **refused** (exit `1`, "stop it first"; with `--dry-run` too): a live session may be in `api_key` or `adc` mode, where an exec'd `agy` would never show its sign-in, or a `gemini` session whose `~/.gemini` is Gemini CLI's. `--dry-run` with nothing running prints `SANDY_LOGIN_AGENT=antigravity <sandy> --agent antigravity --workspace <wd>`. The no-terminal message reads "`--login` needs an interactive terminal". A login session needs a terminal (2.13.0, #611): with stdin not a terminal agy's sign-in is a screen nobody can answer, so the launch is refused (exit `1`, "An Antigravity sign-in session needs an interactive terminal", the `.fatal` marker under a daemon log) after the carrier's shape checks and before any docker run. On a terminal it runs like any other launch (its pane waits on the sign-in) and is exempt from the readiness wait.

`SANDY_LOGIN_AGENT` is an **internal, env-only** carrier (no config key, so no `.sandy/config` can set it). In a login session `load_codex_credentials` mounts no api-key overlay and seeds nothing from the host (a planted symlink at `codex/auth.json` is still removed first, #368); the launch forwards `SANDY_CODEX_AUTH=oauth` and no `OPENAI_API_KEY`. A value other than `codex` or `antigravity`, a resolved agent list other than exactly that agent, or a combination with `-p`, `--start`, `--remote` or `--provision` is refused before any Docker work. The credential lands in `$SANDBOX_DIR/codex/auth.json`, which the `oauth`/`auto` probe prefers over the host's on every later launch.

Exit: `1` for usage, an unsupported agent, no terminal (the device flow needs a person; `--dry-run` is exempt), unreachable Docker, or a live container that cannot persist the login. Otherwise the route's own status. `--dry-run` prints the route (the `docker exec` line, or the one-shot command) and runs nothing. Guarded by `run-tests.sh §195` (both routes and every refusal, against a stub `docker`) and `§194(4)`/`§194(6)` (the login session's credential handling).

### E.13c `sandy --exec` (1.11.0)

Opens a shell, or runs one command, inside the workspace's already-running container. An early dispatcher: it runs after argument parsing and before config loading, image builds, and the mutex — like `--provision` and `--attach`, none of whose side effects it needs.

```
docker exec [-i|-i -t] -u <host-uid>:<host-gid> -w <container-workspace> -e HOME=<container-home> <container> <cmd...>
```

| Element | Resolution |
|---|---|
| container | `docker ps --filter label=sandy.daemon=true --filter label=sandy.workspace_path=<wd>`, else `--filter name=^sandy-<sandbox>$`. The name match is **fully anchored** — foreground runs carry only `sandy.managed=true`, so the label filter alone finds daemon sessions only, and an unanchored name would also match the `sandy-proxy-…` sidecar |
| `-u` | **numeric**, never `-u sandy`. Docker resolves a *name* against the image filesystem, where `useradd -u 1001 sandy` applies; sandy's host-uid `/etc/passwd` is a runtime bind mount docker does not consult. `-u sandy` therefore runs as uid 1001, prints `I have no name!`, and writes as the wrong owner |
| `-w` | the launch path's own `$HOME`-relative mapping (`SANDY_WORKSPACE`), so the shell starts where the agent works |
| `HOME` | read from the container's own passwd (`getent passwd $(id -u)`), defaulting to `/home/sandy` — docker sets HOME only when it can resolve the user, and as root `HOME=/root` is on the read-only rootfs |
| tty | `-i -t` only when stdin is a tty, so `sandy --exec -- cmd \| grep x` and CI callers work |
| exit | `4` — no running container for the workspace (the `--attach`/`--stop` "no such session" convention); `1` — usage or unreachable docker; otherwise **the command's own status** |

Sub-options: `--workspace PATH`, `--dry-run` (print the command, execute nothing), and `-- CMD...` (default `/bin/bash`). A bare first non-option token also begins the command; an unrecognized `-…` is refused with a pointer to `--`. Guarded by `run-tests.sh §120`.

### E.14 SSH Mounts (conditional on `SANDY_SSH`)

**Token mode** (`SANDY_SSH=token`): no SSH mounts unless `SANDY_SSH_KEYS` names keys (then the staged-copy mounts below apply). Git token passed via environment variable.

**Agent mode** (`SANDY_SSH=agent`):

Linux:
```bash
-v "<SSH_AUTH_SOCK>:/tmp/ssh-agent.sock"
-e "SSH_AUTH_SOCK=/tmp/ssh-agent.sock"
```

macOS: Port passed via environment variable (relay handled by entrypoint):
```bash
-e "SSH_RELAY_PORT=<port>"
```

Staged copy (both platforms; when `SANDY_SSH=agent` or `SANDY_SSH_KEYS` is set, and `~/.ssh` exists). The host `~/.ssh` is **never** mounted whole. Sandy stages a filtered copy in a fresh `mktemp -d` directory (mode 700) and mounts that: `known_hosts`, `config` (with `IgnoreUnknown *` prepended), every `*.pub`, and only the private keys named in `SANDY_SSH_KEYS` (a missing `.pub` for a named key is derived with `ssh-keygen -y`). With `SANDY_SSH_KEYS` empty, or forced empty by `SANDY_SUSPICIOUS=1`, no private key material is staged.
```bash
-v "<SSH_STAGE_TMPDIR>:/tmp/host-ssh:ro"
```

If `~/.ssh/known_hosts` exists (same condition as the staged copy; plain token mode with no keys does not mount it):
```bash
-v "$HOME/.ssh/known_hosts:/tmp/host-ssh-known_hosts:ro"
```

### E.15 UID/GID Remapping (conditional)

If host UID ≠ 1001:
```bash
-e "HOST_UID=<uid>"
-e "HOST_GID=<gid>"
-v "<SANDY_HOME>/passwd:/etc/passwd:ro"
-v "<SANDY_HOME>/group:/etc/group:ro"
```

The passwd/group files are `chmod 0644` on every launch that mounts them (also when the file already existed from an earlier run), whatever the umask; a failing chmod is a warning, not a refusal. They are generated by sed:
```bash
sed "s/^sandy:x:1001:1001:/sandy:x:${HOST_UID}:${HOST_GID}:/" /etc/passwd > passwd
sed "s/^sandy:x:1001:/sandy:x:${HOST_GID}:/" /etc/group > group
```

### E.16 Environment Variables

Non-secret values are passed via `-e KEY=VALUE`. Secret values (credentials, tokens, `GH_ACCOUNTS`, the `GOOGLE_*` variables, and every value named by `SANDY_EXTRA_ENV`) go into a mode-600 env-file passed as one `--env-file <SECRET_ENV_FILE>` (§7 "Environment Variables Passed to Container"); they never appear in `docker run` argv. The list below names both kinds:

```bash
# Workspace identity
SANDY_WORKSPACE=<container_path>
SANDY_PROJECT_NAME=<basename>

# Status brief (2.17.0, #744): where the agent writes its <agent>.json
SANDY_BRIEF_DIR=/opt/sandy/brief

# Claude Code config
SANDY_MODEL=<model>
SANDY_SKIP_PERMISSIONS=<true|false>
SANDY_NEW_SESSION=<true|false>
SANDY_REMOTE_CONTROL=<true|false>
SANDY_VERBOSE=<0-3>
CLAUDE_CODE_MAX_OUTPUT_TOKENS=<128000>

# Channels (if configured)
SANDY_CHANNELS=<channel_spec>
TELEGRAM_BOT_TOKEN=<token>
TELEGRAM_ALLOWED_SENDERS=<ids>
DISCORD_BOT_TOKEN=<token>
DISCORD_ALLOWED_SENDERS=<ids>

# Git identity (auto-detected from host git config if not set)
GIT_USER_NAME=<name>
GIT_USER_EMAIL=<email>
SANDY_SSH=<token|agent>
GIT_TOKEN=<token>          # token mode only
GH_ACCOUNTS=<user1:tok1,user2:tok2>  # all gh-authenticated accounts
SANDY_GH_ACCOUNT=<user>    # only when set; which of them is active (validated as a GitHub username)

# Claude credentials (OAuth-first since 0.15.2; block gated on claude ∈ agent set):
#   CLAUDE_CODE_OAUTH_TOKEN set → forward ONLY the token; ANTHROPIC_API_KEY is
#                                 suppressed entirely (launch warning if both set)
#   OAuth credentials MOUNTED   → also suppress ANTHROPIC_API_KEY (it resolves
#                                 ahead of the account credentials; an unapproved
#                                 key parks the session on the startup modal)
#   SANDY_CLAUDE_AUTH=profile   → forward NEITHER; the mounted Console profile is
#                                 the only credential (Claude Code ranks a profile
#                                 below /login and below every env credential)
#   neither                     → forward ANTHROPIC_API_KEY only if non-empty, plus
#                                 CLAUDE_CODE_OAUTH_TOKEN= (emptied vs host-env leak)
CLAUDE_CODE_OAUTH_TOKEN=<token>     # or ANTHROPIC_API_KEY=<key> — never both

# Agent teams (if configured)
CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=<0|1>

# System
HOST_UID=<uid>
HOST_GID=<gid>
SANDY_AGENT=<agent[,agent…]>        # resolved agent selection (drives entrypoint pane layout)
SANDY_EGRESS_MODE=<off|permissive|strict>  # posture introspection — forwarded in ALL modes (informational)
TZ=<zone>                           # host timezone, only when one resolves (2.4.0, #384; E.11a-tz, D.5a)
SANDY_CLAUDE_USAGE=<0|1>            # plan-usage status line on/off (default 1; C.2)
SANDY_CLAUDE_DECIDE=<0|1>           # decide-with-me skill install and AskUserQuestion routing (2.15.0, #705; default 1; Claude launches only; C.2, A.6)
SANDY_CLAUDE_BRIEF=<0|1>            # sitrep skill install and the status-brief instruction (2.17.0, #746; default 1; Claude launches only; C.2, A.6)
SANDY_STATUSLINE_WRAP=<command>     # the host settings.json statusLine command, run first by the helper; only when SANDY_CLAUDE_USAGE is on and the host has one (C.2)
SANDY_FEATURE_ENTRIES=<feature1>=<path> <feature2>=<path> ...  # the full adopted list, one token per entry, only when one or more entries start this launch (E.12a)

# Per-agent operator launch args (#per-agent-args, since 1.8.0). Internal
# channel — not a config key, no _sandy_key_metadata row, never settable from
# a config file. Resolved host-side from SANDY_AGENT_ARGS and/or an operator
# $SANDBOX_DIR/agent-args.<agent> file (file wins per agent, never merged);
# empty string when that agent has neither. _sandy_build_agent_cmd (container-
# side) prepends the calling pane's own value onto that pane's argv before
# dispatch, so each agent in a multi-agent combo sees only its own tokens.
SANDY_AGENT_ARGS_CLAUDE=<tokens|"">
SANDY_AGENT_ARGS_GEMINI=<tokens|"">
SANDY_AGENT_ARGS_CODEX=<tokens|"">
SANDY_AGENT_ARGS_OPENCODE=<tokens|"">
SANDY_AGENT_ARGS_GROK=<tokens|"">
SANDY_AGENT_ARGS_MIRROR=<tokens|"">
```

`DISABLE_AUTOUPDATER=1` and `FORCE_AUTOUPDATE_PLUGINS=true` are exported by the **entrypoint** inside the container, not passed via docker `-e`.

Git identity fallback: if `GIT_USER_NAME`/`GIT_USER_EMAIL` are not set via config, they are read from the host's `git config user.name` and `git config user.email`.

**Gemini-specific env** (whenever `gemini` is in `SANDY_AGENT`):
```bash
GEMINI_API_KEY=<key>                # if set
GEMINI_MODEL=<model>                # if set
SANDY_GEMINI_AUTH=<auto|api_key|oauth|adc>
GEMINI_SANDBOX=false                # gemini's own sandbox off — sandy provides isolation
GOOGLE_CLOUD_PROJECT=<proj>         # Vertex AI
GOOGLE_CLOUD_LOCATION=<region>
GOOGLE_GENAI_USE_VERTEXAI=<true>
GOOGLE_API_KEY=<key>
GOOGLE_APPLICATION_CREDENTIALS=/home/sandy/.config/gcloud/application_default_credentials.json  # adc mode
GEMINI_CLI_SYSTEM_SETTINGS_PATH=/etc/sandy-gemini/effort.json  # when SANDY_EFFORT is set (2.7.0, #116) or, since 2.10.0, gemini has a credential (B.10)
```

When gemini is selected and `SANDY_EFFORT` is set or (2.10.0) sandy selected a Gemini auth type, sandy also mounts `$SANDBOX_DIR/launch/<id>/gemini-system-settings.json` → `/etc/sandy-gemini/effort.json:ro` — generated host-side every launch under this launch's own directory (a fresh path per launch, #400; the previous launch's is deleted), never under the agent-writable `gemini/` (`~/.gemini`); a symlink at the path is removed and named, and the write is `mktemp` + `mv`. Content and rationale: Appendix B.10.

**Codex-specific env** (`SANDY_AGENT=codex`):
```bash
OPENAI_API_KEY=<key>                # if set, and the mode is not oauth (#429) -- unless opencode is also selected
CODEX_MODEL=<model>                 # if set
SANDY_CODEX_AUTH=<auto|api_key|oauth>   # if set; a --login session forwards oauth
SANDY_LOGIN_AGENT=codex             # only in a `sandy --login codex` session (E.13b)
```

`CODEX_HOME` is **not** a sandy config key and is never forwarded — sandy owns the in-container path (`/home/sandy/.codex`) via the sandbox mount, and overriding it would break the mount. (Removed from the passive allowlist in the PR 4.1 surface audit, where it was found declared-but-never-consumed.)

**Codex-specific mounts** (`SANDY_AGENT=codex`):
```bash
-v "$SANDBOX_DIR/codex:/home/sandy/.codex"
# api_key path only (never in a --login session):
-v "$CODEX_CRED_TMPDIR/auth.json:/home/sandy/.codex/auth.json:ro"
```

The codex sandbox dir is writable (codex needs `log/`, `memories/`, session rollouts, sqlite state). On the api_key path the `auth.json` inside it is shadowed by a read-only overlay of the materialized key (see C.7c); the OAuth path seeds the sandbox's own `auth.json` instead, with no overlay, so an in-container login persists.

**Antigravity-specific env** (`antigravity` in `SANDY_AGENT`, 2.13.0):
```bash
GEMINI_API_KEY=<key>                # only when api_key is selected (env-file), or beside opencode (once)
GOOGLE_APPLICATION_CREDENTIALS=/home/sandy/.config/gcloud/application_default_credentials.json   # adc only
AGY_ADC_AUTH=true                   # adc only
SANDY_LOGIN_AGENT=antigravity       # only in a `sandy --login antigravity` session (E.13b)
ANTIGRAVITY_MODEL=<model>           # if set (2.13.0); passed as --model
SANDY_AGENT_ARGS_ANTIGRAVITY=...    # always present, empty unless set (per-agent args, E.11)
SANDY_AGENT_WRAPPER_ANTIGRAVITY=... # always present, empty unless wrapped (E.11e)
```

**OpenCode-specific env** (whenever `opencode` is in `SANDY_AGENT`):
```bash
OPENCODE_MODEL=<model>              # if set
SANDY_OPENCODE_AUTH=<auto|api_key|oauth>
SANDY_LOCAL_LLM_HOST=<host:port>    # if set (local-LLM passthrough — proxy forward listener / iptables hole)
# Provider keys forwarded natively for opencode's provider-agnostic auth (each only if set):
ANTHROPIC_API_KEY=<key>
OPENAI_API_KEY=<key>
GEMINI_API_KEY=<key>
```
OpenCode mounts: `$SANDBOX_DIR/opencode/config` → `~/.config/opencode` and `$SANDBOX_DIR/opencode/share` → `~/.local/share/opencode`; the OAuth path additionally mounts host `~/.local/share/opencode/auth.json` read-only when present.

Antigravity mounts (2.13.0): `$SANDBOX_DIR/antigravity/gemini` → `~/.gemini` and `$SANDBOX_DIR/antigravity/config` → `~/.config/antigravity`, both read-write (no mode suffix), only when `antigravity` is among the agents; `$SANDBOX_DIR/gemini` is not mounted then. With `adc` selected, also `-v <host ~/.config/gcloud/application_default_credentials.json>:/home/sandy/.config/gcloud/application_default_credentials.json:ro`. Under `api_key` or `adc` the sign-in file stays in the mounted home (§11 "Antigravity Credentials").

**Host-side launch assembly for feature entries (RUN_FLAGS, 2.4.0 #381; every entry made identical 2.6.0 #382 decisions 4-5).** When `_sandy_fe_list` is non-empty (one or more entries were adopted), sandy emits, in this order:

```bash
-e "SANDY_FEATURE_ENTRIES=$_sandy_fe_list"      # every ADOPTED entry, "<feature>=<path> ..."
# then, once per entry in $_sandy_fe_list:
-v "$SANDBOX_DIR/feature-state/<feature>:/opt/sandy/feature-state/<feature>"
```

`-e SANDY_FEATURE_ENTRIES` carries the **full** adopted list (D5) so the container-side supervisor (`_sandy_start_entries`) can start and report every one. Each entry gets its own `-v` mount at `/opt/sandy/feature-state/<feature>`, sourced from `$SANDBOX_DIR/feature-state/<feature>` — created host-side (`mkdir -p`) for **every** adopted entry, identically, before `RUN_FLAGS` is assembled — never a `relay-state` source of any kind. There is no longer a designated entry that gets a second mount of a shared directory: since 2.6.0 each entry's mount is a distinct host directory. None of these mount targets collide with the `:ro` feature payload at `/opt/sandy/features/<feature>` — a different tree entirely. With **zero** entries (or the criterion-8 skip having already cleared `_sandy_fe_list`), none of this block runs and zero `RUN_FLAGS` are emitted for it — the E.12a zero-diff invariant. With **exactly one** entry the block still runs in full but emits only ONE `-e` and ONE `-v`, both naming that entry — never a second line, and never a `relay-state` mount.

**Per-feature entry derived env** (1.10.0, generalized 2.4.0 #381, every entry made identical 2.6.0 #382 decisions 4-5). `SANDY_FEATURE_STATE` is container-side only — set inside `_sandy_supervise_entry`'s own subshell in `user-setup.sh`, never passed via docker `-e`. **Every** entry's own child process sees `SANDY_FEATURE_STATE` set to `/opt/sandy/feature-state/<feature>`, exported **inside that entry's own subshell only** (never the parent shell, the tmux server, any agent pane, or any other entry's process) — identically for every entry, since there is no longer a designated one whose process is exported into the parent shell. `SANDY_RELAY_STATE` and `SANDY_HANDOFF_RELAY` are **never** exported to any process any more (2.6.0, #382 decisions 4-5); the pre-#382 legacy fallback path this paragraph used to describe (a lone `SANDY_HANDOFF_RELAY` forwarded with no `SANDY_FEATURE_ENTRIES`) is also gone — such a launcher now starts nothing (E.12a). `SANDY_FEATURE_STATE` plus the ambient `SANDY_AGENT`/`SANDY_WORKSPACE`, anything its feature manifest `export`s, and the rest of the container's inherited environment (including `CLAUDE_CODE_OAUTH_TOKEN` if present — see `docs/security/CROSS_SESSION_INBOUND.md` §8). **Removed in 2.2.0**: `SANDY_HANDOFF_INBOX`, `SANDY_HANDOFF_OUTBOX` and `SANDY_HANDOFF_PEER` (#352, with the lanes they named) and `SANDY_HANDOFF_RELAY_STATE` (#353, replaced by `SANDY_RELAY_STATE`, itself removed in 2.6.0 above). Through 2.5.x, a relay wanting to enumerate live sessions ran sandy's own `/usr/local/bin/sandy-handoff-sessions` rather than parsing `~/.claude/sessions/` itself; that helper was removed in 2.6.0 (#382, decision 7) — see "Pane-identity contract" above for what a replacement is built on.

### E.16a Self-Attestation Marker (all modes)

Immediately after forwarding `SANDY_EGRESS_MODE`, sandy writes a marker file and mounts it read-only:

```bash
_sandy_egress_mode=<off|permissive|strict>        # captured once, reused for the env var + marker
_sandy_session_nonce=$(openssl rand -hex 16 || head -c 16 /dev/urandom | od -An -v -tx1 | tr -d ' \n')
printf '{...}' > "$SANDBOX_DIR/sandy-session.json.sandy-tmp.$$"   # schema in Appendix C.9; composed in a temp
chmod 0644 "$SANDBOX_DIR/sandy-session.json.sandy-tmp.$$" || exit 1   # #512: refuse (error + .fatal marker) when it fails
mv -f "$SANDBOX_DIR/sandy-session.json.sandy-tmp.$$" "$SANDBOX_DIR/sandy-session.json"   # the host-side copy
cp "$SANDBOX_DIR/sandy-session.json" "$SANDBOX_DIR/launch/$id/sandy-session.json" \
    && chmod 0644 "$SANDBOX_DIR/launch/$id/sandy-session.json"   # a path no container has seen (#400); on failure, warn and mount the host copy
RUN_FLAGS+=(-v "$SANDBOX_DIR/launch/$id/sandy-session.json:/etc/sandy-session.json:ro)
```

The nonce is printed host-side only under `SANDY_VERBOSE!=0` and is **not** exported as an env var — the read-only file is the trust root. This is the one authoritative in-container signal of "running inside sandy, at egress mode X." Rationale in `docs/DESIGN-NOTES.md` → *Self-Attestation Marker*.

### E.17 Final Command

```bash
docker run "${RUN_FLAGS[@]}" <IMAGE_NAME> "${REMAINING_ARGS[@]}"
```

Where `<IMAGE_NAME>` is the most-derived image in the build chain:
- `sandy-project-<name>-<hash>` if Phase 3 exists
- `sandy-skills-<packs>` if skill packs enabled
- `sandy-claude-code` otherwise

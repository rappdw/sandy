# Strands Box vs. sandy: comparison and what to take (December 2026)

**Subject.** The `research/strands-box` submodule at `d08fd40` (2026-12-02), https://github.com/strands-agents/box, Apache-2.0. Strands Box is a Rust workspace of about 423k lines in 11 crates, with 377 commits since 2026-10-07; the `box` CLI is labelled preview. It runs Claude Code, Codex, Kiro CLI or pi on the operator's machine under an OS sandbox, and checks each shell command, file operation, network request and MCP tool call against a policy written in Dogwood, a superset of Cedar.

**Method.** Everything here comes from reading the repository; nothing was built or run. Observations cite paths under `research/strands-box/`. Recommendations carry a confidence of H, M or L.

---

## 1. Different bets on where the boundary sits

**sandy** puts the agent in a **Docker container**. On macOS that container runs in a Linux VM. The boundary is the container plus the VM. Inside it the agent may run anything; often it runs with permission prompts off. sandy adds four things on top:
- read-only protected paths, plus `chflags uchg` locks on macOS;
- an egress allowlist enforced by a sidecar proxy that never terminates TLS;
- approval gates for anything a repository could use to loosen the sandbox;
- a persistent sandbox home for each project.

**Strands Box** uses **the host kernel's own sandbox**, with no Docker and no VM.
- **macOS:** a generated Seatbelt profile that starts from `(deny default)` and is applied with `sandbox_init()` (`docs/design/macos-enforcement.md`).
- **Linux:** user, mount, PID, network, UTS and IPC namespaces plus a seccomp allowlist (`docs/design/linux-enforcement.md`).
- **On top of that, a second layer.** The agent's `bash`, `sh`, `zsh` and `python` are hard links to a small socket client. The command text goes to a trusted process outside the sandbox, where a vendored shell ("Strands Shell") or a Python subset ("Monty") expands it and asks the policy engine about each command and each resolved file operation. Any other program is started in its own OS sandbox (`docs/design/shell.md`).
- **Egress:** goes through a gateway that **terminates TLS with a per-run CA** and decides per request, by method, path and body size.

**Inference (H).** The two tools answer different questions:
- sandy: "what can the agent reach?" It answers coarsely and strongly, and leaves what happens inside to the agent.
- Box: "what is the agent doing?" It answers finely and with an audit trail, but on a weaker base. A Seatbelt or namespace escape lands on the real host as the operator, and whatever runs inside a spawned `node`, `npm`, `cargo` or real `python` gets no policy check (`docs/design/decisions.md`, "The sandbox does not govern the code the agent writes").

## 2. Side by side

| Concern | Strands Box | sandy | Verdict |
|---|---|---|---|
| Isolation primitive | Seatbelt (macOS), namespaces + seccomp (Linux); runs as the operator's user on the host kernel | Docker container; on macOS, inside a Linux VM | **sandy stronger** (two boundaries); Box lighter and needs no Docker |
| Platforms | Apple-silicon macOS 15+, Linux arm64/x86_64; Ubuntu 24.04 AppArmor blocks it by default | macOS and Linux wherever Docker runs | sandy broader |
| Filesystem grants | Fine-grained: read, write, list, metadata, exec, deny. Write-only and list-only are real on macOS. `exec` allowlist per program | Whole mounts: workspace rw; protected paths ro | **Box finer** |
| Credential-store floor | Data table `forbidden-paths.json`: `~/.ssh`, `~/.aws`, keychains, browser profiles and more, as `exact`/`overlap` rules, checked before any grant, **including each path's `/System/Volumes/Data` firmlink spelling** (`crates/containment/src/floors.rs`) | The container never mounts `$HOME`; the symlink and gitdir gates judge paths against `$HOME` | Both hold; Box's is declarative, and covers firmlinks (see 3.2) |
| Git internals, rc files, CI workflows | **Writable.** `docs/cli/limitations.md` lists `.git/hooks`, `.git/config` (`core.fsmonitor`, `hooksPath`), `.envrc`, `.vscode/` and others as "code that runs outside the box later" and gives a post-run checklist | Read-only mounts, `uchg` locks on macOS, a session-end report on anything that changed | **sandy much stronger** |
| Resource limits | **None.** "A box does not limit process creation, CPU, or disk use" (`docs/design/limitations.md:102`) | pids (4096), memory and CPU limits | **sandy stronger** |
| Agent state | Per **profile**, shared by every project that uses it; the docs flag this as a cross-project injection channel | Per **project** sandbox home | **sandy stronger** |
| Egress enforcement | Kernel-enforced: an empty network namespace (Linux) or `(deny network*)` (macOS), allowing only the gateway's loopback port. No UDP, no DNS, no IPv6 | `--internal` network, sidecar DNS + SNI/Host/CONNECT allowlist, no IPv6 | Both enforce; different mechanisms |
| Egress decisions | Per request: `net:connect` before DNS and again on the pinned address (IPv4-in-IPv6 unpacked), then `http:request` (method, canonical path, body size), `websocket:connect`, `mcp:call` | Per host (SNI or Host) | **Box finer**, at the cost of MITM |
| TLS | Terminated on every CONNECT; six CA variables set for runtimes; key material in the trust file refuses the run | Never terminated | A conscious trade-off (see 4) |
| Credentials | **Never in the sandbox.** Each `env://` secret becomes a placeholder (`strands_box_` + 64 hex). The gateway swaps in the real value only for the route's destinations, over TLS only, and returns 403 when the placeholder is missing or misplaced. It redacts the secret from responses, re-signs AWS SigV4 (Bedrock), and refreshes tokens through `credsd` (`docs/design/credentials.md`, `docs/design/egress.md`) | Passed in as environment variables or files, one credential per agent | **Box far ahead**; this is the design sandy has been circling (#121/#130, `credential-broker-cb4a.md`) |
| Command policy | Dogwood. Forbid beats permit; an empty policy denies everything. Stateful `temporal` rules count over a shared history (for example, at most six writes in 60 seconds). Tool grammars turn `git push --force` into a typed action, and a command they can't parse is denied | None inside the container | **Box only** |
| MCP policy | Per-tool typed actions generated from the live `tools/list`. If no per-tool rule matches, a coarse `mcp:call` permit still applies (fails open) | None | **Box only** |
| Human approval | None. A decision is only allow or deny; there is a log-only `would_deny` mode | Approval prompts for workspace config that loosens the sandbox, project Dockerfiles, symlink escapes and outside gitdirs | **sandy only** |
| Repository-supplied config | Never loaded automatically. `box run .box/profile.toml` by path counts as consent; profiles elsewhere in the project are refused | Workspace `.sandy/config` is passive; loosening values need approval | Both safe; sandy's is explicit, Box's relies on the operator not running a file they haven't read |
| Lifecycle | Foreground only, no daemon (a stated premise), no attach, no tmux, one agent per box | Daemon, attach and stop, tmux combos of two to four agents, named sessions | **sandy stronger** |
| Agents | Claude, Codex, Kiro, pi. Uses the host's native binary and rejects npm shims and binaries in the workspace | Claude, Codex, OpenCode, Gemini, Grok, Mirror; versions baked into images | sandy broader; Box's binary checks are worth noting |
| Observability | Every decision in `records.jsonl` with the rule's `@id`; OTLP/Langfuse/LangSmith/CloudWatch export; Claude's `TRACEPARENT` links decisions to tool spans; live banner; `box runs history --deny` | `--print-state`, the session marker, the session-end report, the optional tool audit | **Box richer** |
| Diagnostics | Every message is `<source>: <severity>[<code>]: <text>` (`crates/diagnostics`); `box explain B0102 [--format json]` works offline | `--doctor`, plain-language errors | Box more systematic; sandy has a doctor |
| Telemetry | **On by default**, opt out with `box telemetry off`. Sent outside policy to `telemetry.strandsagents.com`; kept 13 months; cannot be deleted (`CLI_TELEMETRY.md`) | None | sandy's position is the better one for a local developer tool |
| Testing | A hostile-workload suite on every PR on Linux and macOS; a 68-cell matrix of real agents; an LLM-judged "golden corpus"; Bolero fuzzing of the grammar parser; a quarantine list pinned empty. No mutation testing found | Large bash suite, mutation testing of guards, Mac runs before merge | Different strengths; see 3.6 |
| Terminal input injection | seccomp refuses `TIOCSTI`, `TIOCLINUX` and `TIOCSETD` | Not addressed specifically | Low value for sandy (see 3.7) |

## 3. What sandy might take

### 3.1 The credential placeholder design is the reference for sandy's broker (confidence H on reading it; M on building it)

**Observation.** Box ships the design sandy's research kept arriving at: real secrets never enter the sandbox. It has five details sandy's earlier sketches lacked:
1. **The placeholder is bound to its destinations.** It is swapped only for the route's host patterns, for example `*.anthropic.com`, and only over TLS. Sent anywhere else, it is worthless.
2. **A missing or misplaced placeholder gets a 403 before policy runs** (`inject="phantom"`). A client that sends nothing never silently goes unauthenticated. `inject="always"` exists for challenge-based clients such as git.
3. **Responses are redacted.** On credentialed requests the gateway demands uncompressed responses and replaces the secret in headers and body, streaming-safe across chunk boundaries.
4. **AWS SigV4 is re-signed in the gateway,** with service and region taken from the host, so Bedrock keys never enter the sandbox.
5. **Rotating tokens are refreshed outside the sandbox** (`credsd://`), with backoff.

**Inference (H).** This repeats the conclusion of `OPENSANDBOX-ANALYSIS-2026-08.md` §3.1: a broker needs TLS termination, and it is only as good as the egress allowlist beneath it. Box confirms both. It terminates TLS on every connection, and it has no credential floor for its own shell: one broad `fs:read` permit exposes `~/.ssh`.

**Recommendation.**
- **(H)** Keep sandy's "never terminate TLS" default.
- **(M)** If the broker (#121/#130) is built, copy points 1–5 as written. Make it an explicit opt-in posture that requires strict egress, and refuse to turn it on under permissive egress. Claude OAuth is the hard case: Box handles it only as a generic Bearer token through `credsd`, with no Claude-specific flow. So the narrower #130 slice, stripping the refresh token, is still the cheaper first step.

### 3.2 Check sandy's path judgements against the macOS firmlink spelling (confidence M; verify on a Mac)

**Observation.**
- **Box:** checks every forbidden path at its `/System/Volumes/Data/...` spelling too, because `canonicalize` does not collapse a firmlink (`crates/containment/src/floors.rs:315-345`). Its latest commit, `d08fd40`, refuses policy paths that spell the home directory that way.
- **sandy:** its `sandy` script contains **no** reference to `/System/Volumes`.

**Inference (M).** Several sandy gates judge a path by string comparison with `$HOME` or `$SANDY_HOME`, after `pwd -P` or the equivalent:
- the 2.12.0 gitdir refusal ("is or contains `$HOME`, under or containing `$SANDY_HOME`");
- the symlink gate's classification of targets;
- `--rsync`'s requirement that the workspace lie under `$HOME`.

A `.git` file or link whose target is written `/System/Volumes/Data/Users/<me>/...` names the same directory. It may not match those prefix checks. What happens then depends on whether `pwd -P` and `realpath` on macOS return the firmlink spelling or the `/Users` one, and on whether Docker Desktop or OrbStack will mount the firmlink path.

**Recommendation (M).** Before changing anything, run a short probe on the Mac:
- What does `cd /System/Volumes/Data/Users/$USER && pwd -P` print?
- Does a `.git` file containing `gitdir: /System/Volumes/Data/Users/$USER/.ssh` get past the gitdir gate in a throwaway workspace?

If either goes wrong, normalize the firmlink prefix in the shared path helper. That is one rule, `/System/Volumes/Data/X` → `/X` when `/X` exists. Then add a mutation-tested check. File it as an issue regardless.

### 3.3 Write the forbidden host paths as a data table (confidence M)

**Observation.**
- **Box:** `forbidden-paths.json` names every forbidden anchor, its rule (`exact`: the path itself; `overlap`: at, under or above it) and its class (`home_namespace`, `credential_store`, `system_tree`, ...). One function judges every grant against it before any backend runs.
- **sandy:** expresses the same ideas in several places: the protected-path lists, the gitdir refusals, the symlink gate, and `SANDY_SSH_KEYS`.

**Recommendation (M).** When sandy next touches one of these gates, or `SANDY_MOUNTS` (#139), move the credential-store and home-namespace anchors into one table, judged by one helper. The value is one place to add `~/.kube` or a firmlink twin, and one table to point tests at. This is not urgent.

### 3.4 Error codes with an offline `explain` (confidence M)

**Observation.**
- **Every message has a stable code.** Each diagnostic is `<source>: <severity>[<code>]: <text>`.
- **Every code is documented.** `docs/user/message-codes.md` lists them all, and `box explain <code> [--format json]` prints the meaning, what to do and a docs link, offline and matched to the version.
- **Errors name the fix.** For example, "passed over X because it is a node script; set `claude.path`".

**Inference (M).** sandy's errors are already specific, but nothing lets a consumer such as sandy-ui or a script recognize one without matching its English text. Daemon exit codes are the only stable surface.

**Recommendation (M).** Add codes to the refusals consumers act on: approval-gate refusals, the gitdir and symlink gates, `.fatal` reasons, and the `--rsync` refusals. Expose the table through `--print-schema`. Start small; an `explain` command can come later.

### 3.5 Run summary and "what would have been denied" (confidence L–M)

**Observation.** Box prints an end-of-run summary naming the exact commands to run next, offers a log-only mode (`would_deny`) for trying a policy, and keeps a per-run history.

**Recommendation (L).** sandy's session-end report could end with the one or two commands that apply:
- `sandy --ack-report`;
- `sandy --unlock` when locks were kept;
- the `--remove-sandbox` line for a provisional snapshot.

A log-only egress mode is the closest sandy equivalent of `would_deny`: log what a stricter allowlist would have refused. That would help users tighten `SANDY_ALLOW_HOSTS` from real traffic. The proxy's log already records the SNI, so this may be a reporting change only.

### 3.6 Testing practices worth borrowing (confidence M)

- **A quarantine list pinned empty.** `QUARANTINE.md`, plus a check that it has no entries, makes skipping a test a visible, reviewed change. sandy's equivalent is "a group with skipped checks is partial"; a pinned list of the allowed macOS-only skips (today §161(2), §162(30-31), §265(d)) would make a new skip fail loudly. **(M)**
- **A hostile-workload suite.** `test-integ/` is a deterministic black-box suite: each case is one file describing what a hostile workload tries and what must be refused. sandy's escape checks are spread across sections. A `test/hostile/` directory with one file per escape would make coverage easy to read, and new escapes cheap to add. It would have to run on the Docker host, outside sandy. **(L–M)**
- **Fuzzing parsers.** Box fuzzes its grammar parser. sandy's equivalents are the `KEY=VALUE` parser, the `.sandy/sessions/*.md` parser, the `.gitmodules` reader and the `.git` file reader. A fuzz harness is not natural in bash, but the hostile-input comparisons used for #591 are the same idea. **(L)**

### 3.7 Small items

- **Refuse to launch with `$HOME` itself as the workspace** (Box does). A search of `sandy` on main found no such refusal for the workspace. Only the gitdir gate refuses a git directory that is or holds `$HOME`. Mounting all of `$HOME` read-write would hand the agent `~/.ssh`, `~/.aws` and the shell rc files. Protected paths cover the rc files, but not the credential stores. **(M; confirm with a run, then file)**
- **Agent binary checks.** Box refuses an agent binary that is writable by the workspace, or is an npm shim. sandy bakes agents into images, so this does not apply, except to feature `agent_wrapper` paths, which are already confined. **(no action)**
- **`TIOCSTI`.** Inside sandy's container the agent's terminal is the container's own pty, so injected input reaches tmux in the container, not the host shell. Blocking it costs a custom seccomp profile for little gain. **(L; no action)**
- **A help page for agents.** `box help agent` prints a guide that a host coding agent follows to edit profiles safely. sandy's equivalent would be a short "configuring sandy" page for agents. CLAUDE.md partly covers it. **(L)**

## 4. What sandy should not take

- **TLS termination by default.** It breaks certificate pinning, it needs a CA variable for each runtime (Box sets six, and anything that ignores them fails), and it turns the proxy into a high-value parser of every request. On a developer's laptop, with their own OAuth tokens, sandy's "never read your traffic" property is worth more. See 3.1.
- **Dropping the VM and container boundary.** Box is lighter, but its own limitations page lists what follows from running on the host kernel as the operator: writable git internals, no resource limits, a shell and Python running unsandboxed in the trusted process, and cross-project state. sandy's container is why none of those apply to it.
- **Telemetry on by default.** It is sent outside the policy, kept 13 months and cannot be deleted. That would contradict sandy's local-only stance.
- **Command-level policy, for now.** Box shows what it takes: a vendored shell, a Python subset, tool grammars, and a policy language with temporal logic. Even then it governs only the builtins, not what runs inside a spawned `node`. sandy's model, a strong boundary with the agent free inside it, is coherent. The parts of Box's policy that matter most to sandy users are reachable more cheaply:
  - per-host egress is already there;
  - per-request egress comes with a broker, if one is built;
  - destructive git actions are already contained by read-only `.git/config` and hooks plus `uchg`.

## 5. What sandy might offer them

These are observations, offered as questions:
- **Protecting git internals.** Their limitations page tells the user to read `.git/config` and hooks before running git. sandy's approach, existence-gated read-only mounts plus `uchg` locks plus a session-end report, is evidence that this can be enforced, at least on the Linux side where they use mount namespaces.
- **Resource limits.** On Linux they already create namespaces. A pids cgroup or `RLIMIT_NPROC` would close their "fork bomb" limitation. sandy's experience with threads counting against the pids limit (#603: 512 was too low for Claude Code background sessions; 4096 is the default now) is directly useful to them.
- **Per-project state.** sandy's per-project sandbox home is a worked answer to their documented "one profile is shared by all projects" gap.

## 6. Open questions

1. Does sandy have the firmlink gap described in 3.2? This needs a Mac probe.
2. Does sandy really launch with `$HOME` as the workspace? Reading the code says yes; a run should confirm it. (3.7)
3. Is a log-only "would have been denied" mode for egress (3.5) just a reporting change over `proxy.log`?
4. Box's agent state is not tied to a project, yet its runs resume Claude sessions; `test-workload` has a resume dimension. How do they keep session history apart when one profile serves many projects? Worth a look before sandy changes its own layout.

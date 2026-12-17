# Omnigent vs. sandy: comparison, integration and what to take (December 2026)

**Subject.** The `research/omnigent` submodule at `6977d3a` (2026-12-16), https://github.com/omnigent-ai/omnigent, Apache-2.0. Omnigent is a Python "meta-harness", in alpha but moving fast (v0.26.0 on 2026-12-15, and the pinned commit is PR #18038). One server, a web UI, a desktop app and a CLI drive Claude Code, Codex, Cursor, OpenCode, Goose, Antigravity, Copilot, Devin, Kiro, Qwen Code, Kimi, Grok Build, Pi and agents defined in YAML. It adds policies (allow, deny or ask, per tool call), shared live sessions, and launchers for about twelve remote sandbox providers.

**Method.** Everything here comes from reading the repository; nothing was built or run. Observations cite paths under `research/omnigent/`. Recommendations carry a confidence of H, M or L. The question that prompted this document is whether sandy and Omnigent should be integrated, with sandy providing isolation and Omnigent providing policy; section 3 answers it.

---

## 1. Omnigent orchestrates; for the agents sandy runs, it does not isolate

Omnigent has a strong OS sandbox, but it covers less than its README suggests. There are two paths, and they differ.

**Path 1: `os_env` agents and the `claude-sdk` harness.** When an agent declares `os_env`, Omnigent wraps it in **bwrap with seccomp** on Linux or **Seatbelt** on macOS (`omnigent/inner/bwrap_sandbox.py`, `omnigent/inner/seatbelt_sandbox.py`). The platform default is chosen when `sandbox.type` is omitted. For `harness: claude-sdk` the sandbox contains the whole Claude CLI, including its hooks, skills and plugin subprocesses (`docs/AGENT_YAML_SPEC.md`, "Local OS access"). That path is careful:
- a private HOME, with host Claude state, credential files and the macOS Keychain kept out;
- direct networking off; HTTP(S) only through a MITM egress proxy that holds per-host rules;
- the model credential replaced by a placeholder that a trusted parent swaps on the way out, and only for `POST /v1/messages` to the selected provider;
- startup that fails closed if a sandbox write grant would cover Omnigent's own interpreter or code, or a hard link to it (`docs/CLAUDE_SANDBOX_TESTING.md`).

**Path 2: the native harnesses.** `claude-native` (the Claude Code TUI), `codex-native`, Cursor and the others run under a **runner** in Omnigent's private tmux server, with **no OS containment from Omnigent**. The spec says so directly: the automatic integration "is specific to `claude-sdk`; it does not change `claude-native` launches". `omnigent/harnesses/claude_native/` has no sandbox code. What reaches a native session is:
- **policy hooks:** `PreToolUse` and `UserPromptSubmit` command hooks that call `POST /v1/sessions/{id}/policies/evaluate` on the server (`omnigent/native/native_policy_hook.py`);
- **whatever box a sandbox provider supplies**, if the session runs in one.

Run locally, a native session is uncontained.

**Inference (H).** For the agents sandy runs, Omnigent is an orchestrator and a policy layer that leaves isolation to someone else. That makes it complementary to sandy, not a competitor. sandy has nothing like Omnigent's orchestration (multiple agents in one session, sessions shared across devices, an approval UI), and Omnigent has nothing like sandy's boundary for native agents.

## 2. Side by side

| Concern | Omnigent | sandy | Verdict |
|---|---|---|---|
| Isolation for native agents | None locally. Remote providers (Modal, Daytona, E2B, OpenShell, Kubernetes, microsandbox, …) supply the box | Docker container; on macOS, inside a Linux VM | **sandy**; Omnigent delegates |
| Isolation for its own SDK agents | bwrap + seccomp / Seatbelt, private HOME, fail-closed trusted-runtime check | n/a (sandy runs the agents' own CLIs) | Omnigent's is strong for what it covers |
| Policy | Server-, agent- and session-level; ALLOW / DENY / ASK per tool call or prompt; cost budgets, call limits, PII scan, GitHub/GitLab/Google rules, CEL (`omnigent/policies/builtins/`, `docs/POLICIES.md`) | None per tool call. sandy's controls are at the boundary: mounts, read-only paths, egress allowlist, approval gates on config | **Omnigent**; sandy has none per call |
| Where policy runs | A command hook inside the agent's environment, calling the server. Fails closed if the server can't be reached | On the host and in sidecars, outside the agent's reach | sandy's can't be bypassed by the agent; Omnigent's can (3.3) |
| Approvals | ASK verdicts go to the web UI, the desktop app or a phone | One-time approval at the client's terminal, before launch; headless launches refuse | Omnigent covers the unattended case sandy can't |
| Egress | MITM proxy with per-host rules, in path 1 only; blocks cloud metadata including Azure WireServer `168.63.129.16` | Sidecar DNS + SNI/Host allowlist, never terminates TLS; permissive mode blocks private, link-local and CGNAT | Different trade-offs; see 4.3 for a gap in sandy |
| Credentials | Swap-on-access proxy, or a single-use placeholder bound to one host (`designs/SANDBOX_CREDENTIAL_PROXY.md`); path 1 only | At most one credential per agent, inside the container | Omnigent's design is the better pattern (4.1) |
| tmux | Private tmux server; `TMUX` and `TMUX_PANE` scrubbed from tools so `kill-server` can't end Claude (`claude_native/main.py`) | Agent shares the tmux server and its uid | Omnigent's scrub is worth copying (4.2) |
| Sessions | Multi-user server, shared live sessions, fork, resume from any device | One operator; named Claude sessions; `--start` daemon; `--print-state` for consumers | Different audiences |
| Platforms | macOS, Linux, Windows (degraded) | macOS and Linux wherever Docker runs | |

## 3. Should sandy and Omnigent be integrated?

**Short answer (M).** Yes, in one shape: **sandy as an Omnigent sandbox provider for the native harnesses**, built outside sandy. Not "sandy runs the agent and Omnigent only manages policy", and not as a mechanism inside sandy. The reasons follow.

### 3.1 Why it fits

- **The layers cover different things.** sandy decides *what the agent can reach*. Omnigent decides *what the agent may do*, one tool call at a time. Neither tool does the other's job, so neither has to give anything up.
- **Omnigent already expects someone else to isolate native agents.** Its provider interface (`SandboxLifecycle` / `SandboxHostLauncher` in `omnigent/onboarding/sandboxes/base.py`) exists so that a provider can supply the box while Omnigent supplies everything else. sandy's box is stronger than most of the providers listed: a container in a VM, read-only protected paths with `uchg` on macOS, pids, memory and CPU limits, a per-project home, and no TLS termination.
- **ASK fills a gap sandy has by design.** A daemon session can't prompt anyone, so today sandy must seed past every dialog or refuse to start. An ASK sent to Omnigent's UI could be answered from a phone.
- **It can be built without touching sandy.** Third-party providers register through the `omnigent.sandbox_providers` entry point (`docs/extending/sandbox_providers.md`). That keeps CLAUDE.md's consumer-boundary rule: no Omnigent-shaped mechanism in sandy.

### 3.2 The conflict: both tools launch the agent

In every Omnigent provider, the provider supplies only the box. Omnigent then starts `omnigent host` inside it (`ExecModelHostLauncher.start_host`), and **that process launches the agent**, in Omnigent's own tmux server, with Omnigent's settings and hooks. sandy's work on the agent sits in the same place:
- credential seeding and the one-credential rule;
- auth modes;
- `settings.json`, regenerated each launch with managed keys;
- onboarding seeds, so a daemon never parks on a dialog;
- named sessions and daemon exit codes.

**Inference (H).** "sandy provides the harness and Omnigent provides policy" doesn't fit Omnigent's design. Omnigent's value (live sessions, swapping harnesses, mirroring, its UI) depends on `omnigent host` owning the agent's process. There are three shapes:

- **A. sandy as a provider; Omnigent launches the agent.** sandy supplies the container, mounts, egress, limits and approvals, and `omnigent host` runs inside it as the entry. sandy's own agent launch is idle in this mode. **This is the workable shape.** Its cost: everything sandy does to the agent in its pane doesn't apply, so the provider has to restate the parts that matter (credentials, 3.5).
- **B. sandy launches the agent; Omnigent only evaluates policy.** A hook in sandy's container calls an Omnigent server. This is cheaper, but Omnigent's evaluate endpoint is keyed by an Omnigent session id, so a session Omnigent didn't create needs registering first; not checked. It also gives up everything in Omnigent but policy.
- **C. Deep integration inside sandy.** sandy learns Omnigent's protocol. **No.** It fails the consumer-boundary rule, and nothing in sandy needs to change for A or B.

### 3.3 Policy inside the container is a guardrail, not a boundary

Omnigent's native policy is a command hook. Inside sandy it would run in the agent's container, under the agent's uid. The agent can:
- edit `~/.claude/settings.json` in its own sandbox home (sandy protects the *workspace* settings files, not the home);
- run a script it wrote, which the hook sees only as command text;
- stop or replace the hook's process.

That is equally true of every Omnigent provider, and of Claude Code's own permission rules. **Recommendation (H):** document Omnigent's policies under sandy as guardrails against mistakes and injected tool calls, never as containment. Containment stays sandy's: anything a policy must *guarantee* (no access to a path, no access to a host) belongs in sandy's mounts or egress allowlist, where the agent can't reach it. Omnigent's policies may only tighten what sandy allows, which mirrors sandy's "a repo may tighten, never loosen".

### 3.4 The host token sits in the agent's container (inference M; check before building)

`start_host` passes the host's launch token to `omnigent host` in its process environment (`HOST_TOKEN_ENV_VAR`, `base.py`). In shape A the agent shares that container and, in sandy, the same uid. It could read the token from `/proc/<pid>/environ` and talk to the server as the host. That probably holds for Omnigent's other exec-model providers too. A sandy provider should start `omnigent host` as a different uid from the agent, or hand it the token through a file only that uid can read. Check how Omnigent's Kubernetes launcher, which boots the host as its entrypoint, handles this before choosing.

### 3.5 Questions for the operator before shape A is built

These touch sandy's invariants, so they are the operator's to decide, not the provider's:
1. **Credentials.** In shape A the agent's sign-in arrives the way Omnigent sends it to managed sandboxes ("This sandbox received its sign-in credentials at launch", `claude_native/bridge.py`; `owner_credential_provider` in `base.py`). Does sandy's one-credential rule still hold there? If so, who enforces it: the provider, or a sandy check at launch?
2. **Approvals.** Omnigent, not a person at a terminal, starts the session. sandy's approval gates resolve on the client's tty before the supervisor forks, and refuse when headless. Either the provider declares everything up front, through sandy's host config with nothing from the workspace, or the launch refuses. The privileged keys, and the symlink and outside-gitdir gates, must not be relaxed to make this work.
3. **Egress.** The host needs the Omnigent server, and the agent needs its model hosts. Both go on `SANDY_ALLOW_HOSTS`, a privileged key, from the host config.

### 3.6 Recommended next step

**(M)** Prototype shape A as a small third-party provider package, against a local Omnigent server, with **no change to sandy**. It should answer four questions:
- Does `omnigent host` run as a sandy entry with sandy's egress proxy and no Docker-in-Docker?
- Does 3.4 reproduce?
- How do credentials arrive?
- What does the operator see when an ASK is pending and the session is detached?

Change sandy only if the prototype finds a generic gap, one that would make sense to a second, unrelated consumer.

**What would change this:** a supported way for Omnigent to attach to an agent that something else launched. That would make shape B as rich as A and keep sandy's agent launch in play.

## 4. What sandy might take

### 4.1 A second, independent instance of the secretless credential design (confidence H on reading it; M on building it)

**Observation.** `designs/SANDBOX_CREDENTIAL_PROXY.md` reaches the same design that `STRANDS-BOX-ANALYSIS-2026-12.md` §3.1 describes:
- **The default is swap-on-access.** The real secret stays in the trusted parent. A request to a bound host goes out with no `Authorization` header, and the proxy adds the real one.
- **Clients that refuse to start without a token** (`gh` is the example) get a random, single-use `oa_cred_` placeholder in their environment, bound to one host.
- **A leak guard:** a placeholder sent to a host it isn't bound to, or an unknown `oa_cred_` value, gets a 403.
- **The model credential is handled the same way,** and only for `POST /v1/messages` and `/v1/messages/count_tokens` to the selected provider, with matching CONNECT, SNI and Host. Redirects and account APIs never get the credential.

**Inference (H).** Two unrelated projects arrived at the same shape independently. That makes it the reference for sandy's broker (#121/#130; `docs/security/CREDENTIAL_BROKER_EVALUATION.md`). Omnigent adds one detail Strands Box lacks: scoping the model credential to the inference routes only. Both terminate TLS to do it.

**Recommendation.** **(H)** Keep sandy's "never terminate TLS" default. **(M)** If the broker is built, add the route scoping to the list already in the Strands Box analysis.

### 4.2 Keep the agent's tools from reaching the tmux server by accident (confidence M)

**Observation.** Omnigent runs Claude in a private tmux server and removes `TMUX` and `TMUX_PANE` from the environment Claude's tools get, so that a tool's `tmux kill-session` or `kill-server` can't end Claude (`omnigent/harnesses/claude_native/main.py`, the comment beside the scrub).

**Inference (M).** In sandy the agent shares the tmux server and its uid, so a scrub can't stop a determined agent. It does stop the accident, and the accident is what has happened. This repository's own rules warn agents not to run `tmux` inside sandy because it kills the live session. Scrubbing `TMUX` and `TMUX_PANE` from the agent's environment would turn a stray `tmux kill-server` into "no server found". Agents that drive tmux on purpose would need a named socket, which the pane-identity contract (session `sandy`, `@sandy_pane_agent`, §171) would have to allow for.

**Recommendation.** **(M)** Open an issue: measure what in sandy (features, consumers, the agent's own tools) relies on `TMUX` being set in the agent's environment, before deciding.

### 4.3 Add Azure WireServer and `0.0.0.0/8` to the proxy's private-address filter (confidence H)

**Observation.** Omnigent's egress code blocks `168.63.129.16` (Azure WireServer, the guest-agent and legacy-metadata address; `omnigent/inner/egress/proxy.py`, `_CLOUD_TRAP_NETWORKS`) and all of `0.0.0.0/8` (`omnigent/inner/tcp_egress_policy.py`). sandy's `isPrivateIP` (`proxy/policy.go`) already covers:
- loopback, link-local (including `169.254.169.254`), RFC 1918, IPv6 ULA and CGNAT;
- by those rules, Alibaba's `100.100.100.200` (inside CGNAT) and the AWS and GCP IPv6 metadata addresses `fd00:ec2::254` and `fd20:ce::254` (inside ULA);
- IPv4-mapped IPv6, because Go's `net.IP` predicates normalise it.

It does **not** cover `168.63.129.16`, which looks public, or `0.0.0.0/8` beyond `0.0.0.0` itself.

**Recommendation.** **(H)** A small fix to sandy's permissive mode: add both to `isPrivateIP`, with tests beside the existing ones. Strict mode is unaffected unless an allowlisted name resolves there, and then the same check catches it.

### 4.4 Fail closed when trusted code is writable (confidence L)

**Observation.** Omnigent refuses to start a contained launch if a write grant would cover code it runs before containment: its interpreter, its framework, or a hard link to either (`docs/CLAUDE_SANDBOX_TESTING.md`).

**Inference (L).** sandy runs from `~/.local/bin`, outside every mount, so the direct case doesn't arise. The general rule may still be worth checking against sandy's features: a feature payload the agent can write, executed on the host side later. No case is known.

## 5. What sandy should not take

- **TLS termination as a default.** It is what makes Omnigent's egress rules and credential swap possible, but sandy's position is deliberate (see the Strands Box and OpenSandbox analyses). If the broker arrives, it arrives as an opt-in posture.
- **Policy enforced inside the agent's environment, presented as security.** It is a good guardrail and a poor boundary (3.3).
- **A server, a database and a web UI.** Omnigent's audience is teams sharing sessions; sandy's is one operator's terminal and the tools that read `--print-state`. That stays the case even if shape A is built.

## 6. What sandy might offer them

- **An isolation provider for native harnesses** that is stronger than a bare container: a VM boundary on macOS, protected paths including `.git/hooks`, `.git/config` and CI workflows, `uchg` locks, resource limits and per-project homes (section 3).
- **`--print-state`**, a stable, versioned description of running sessions that a provider could read instead of probing Docker.
- **The protected-path list.** Strands Box documents `.git/hooks`, `.git/config`, `.envrc` and `.vscode/` as code that runs outside the box later. This review did not check whether Omnigent's `os_env` grants protect those paths; if they don't, sandy's list in SPECIFICATION.md is a ready reference.

## 7. Open questions

1. Does Omnigent's evaluate endpoint accept a session it didn't create (shape B), and if not, what would registering one cost?
2. Is 3.4 real? How does the Kubernetes launcher, which boots the host as its entrypoint, keep the token from the agent?
3. Does `omnigent host` need anything sandy's container lacks (Docker, a privileged namespace, a fixed port), or anything sandy's egress proxy would block (WebSockets to the server, the hook relay's TCP port; see `tests/e2e/test_claude_native_sandbox_loopback_relay.py`)?
4. Omnigent ships about one release a week and is at PR #18038, so this pin goes stale quickly. A prototype should pin an Omnigent release and record it.

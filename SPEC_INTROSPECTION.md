# Sandy Introspection Specification

**Status**: Draft
**Target**: sandy 0.12.0 (new minor — introduces a public schema contract)
**Author**: Design doc for `sandy-ui` integration

## Motivation

Sandy's configuration surface — CLI flags, config keys, env vars, protected-path lists, agent capabilities — is currently spread across:

- Case statements in `_load_sandy_config` (sandy:1710-1790ish)
- Arg parsing blocks scattered near the top of the script
- `_sandy_protected_files` / `_sandy_protected_dirs` heredocs
- Prose in `CLAUDE.md` and `SPECIFICATION.md`
- Magic constants (`SANDY_SANDBOX_MIN_COMPAT`, `SKILL_PACK_*` arrays)

External consumers — most immediately `sandy-ui`, but also editor integrations, shell completions, CI linters — need a **stable, machine-readable contract** so they don't go stale on every sandy release. Today those consumers would have to scrape the bash source or maintain a parallel copy of the allowlist; both options rot fast and silently.

This spec defines a JSON introspection surface emitted by sandy itself as the single source of truth.

## Goals

- **Single source of truth**: one JSON blob describes every user-facing knob sandy exposes. The bash script becomes the authoritative producer; no separate `.proto` / `.yaml` / `schema.json` file to keep in sync.
- **Stable contract**: `schema_version` enables tools to pin a known-good version; additive changes don't break clients.
- **Low maintenance burden**: the schema is generated from existing bash constants where practical (not a hand-maintained duplicate).
- **Introspectable runtime state**: separate from the static schema, surface information about the current user's install — existing sandboxes, pending approvals, lock files, installed agents.
- **Testable**: the test suite verifies the schema stays in lockstep with the implementation (no drift).

## Non-goals

- Not a replacement for `SPECIFICATION.md` or `CLAUDE.md` — those explain *why*; the schema states *what*.
- Not a long-running API (no daemon, no RPC server) — one-shot command output only.
- Not a config *loader* for third parties — external tools should still invoke `sandy` for actual runs, not reimplement the loader.
- Not a remote API — introspection is always local to the machine running sandy.
- Not a generic schema framework (no JSON Schema Draft validation, no OpenAPI) — just "here's the shape".

## Invocation

Four flags added to sandy's existing flat CLI (matching the `--print-protected-paths` debug flag that already exists — `--print-version` joined the other three in 1.7.0, #159), and a fifth, `--approvals` (2.7.0, #296), which carries the same stream contract but has its own exit codes (`0`/`2`/`1`, see its section):

| Flag | Purpose | Reads | Writes |
|---|---|---|---|
| `--print-schema` | Static schema: config keys, flags, agents, paths | nothing on disk | stdout |
| `--print-state` | Runtime state: sandboxes, approvals, locks | `$SANDY_HOME/` | stdout |
| `--validate-config PATH` | Check a config file against the schema | the path given | stdout + exit code |
| `--print-version` | Machine-readable version probe (`schema_version`, `version`, `commit`, `full_version`) | nothing on disk | stdout |
| `--approvals [--workspace PATH]` (2.7.0) | What each launch approval gate would decide for a workspace; grants nothing | the workspace's `.sandy/`, `$SANDY_HOME/approvals/`, the symlink list | stdout + exit code |

`--print-briefs --json [--workspace PATH]` (2.17.0, #744) is a further flag in the same family with its own document and its own exit codes (`0` including with no briefs; `1` on a usage error or when `$SANDY_HOME/sandboxes` cannot be listed); it is described under `### --print-briefs` below.

All four:
- Emit exactly one JSON document to stdout; diagnostics go to stderr only. See "Stream contract (guaranteed, 1.7.0)" below for the precise, test-pinned guarantee.
- Are non-interactive (no TTY required, no prompts)
- Exit 0 on success, non-zero on schema load / validation failure
- Suppress `[sandy] ...` log lines (logging goes to stderr regardless)
- Work without Docker running (for `--print-schema`) — pure script introspection

### Stream contract (guaranteed, 1.7.0)

As of 1.7.0, sandy guarantees a stronger, test-pinned contract for these four flags (#160, extended to `--print-version` by #159): **exactly one JSON document on stdout and nothing else** — including in JSON-shaped failure cases. Concretely:

- `--print-schema`, `--print-state` (both modes, with or without `--sizes`), and `--print-version` always write exactly one JSON document to stdout and zero bytes to stderr, on every exercised code path, except the `--print-state light --sizes` usage error below.
- `--validate-config PATH` on a resolvable invocation (the file exists or does not; the key set is valid, unknown, or requires approval; the file is empty or holds no `KEY=VALUE` line at all, which is valid: no keys, no findings, exit 0, 2.11.1, #583; the path is a directory, not a regular file, or not readable) writes exactly one JSON document to stdout and zero bytes to stderr, with the outcome encoded in the JSON body (`errors[]`, `warnings[]`, `approval_status`) and the exit code — including the file-not-found case, which exits 1 WITH a JSON body naming the failure in `errors[]`, not a bare stderr message. The same holds (2.11.1) for a path that cannot be read as a config file: exit 1, one `errors[]` entry, and no keys: `path is a directory, not a config file: <path>`, `not a regular file: <path>` (a FIFO, a device), `file is not readable: <path>`, or `file could not be read: <path>` (grep failed reading it). Before, a directory was reported as `file does not exist`, and an unreadable file as valid with no keys.
### Daemon exit codes: no code observed is not a verdict (#157)

`--attach`'s exit codes (`0`/`3`/`4`) are *evidence-backed* — sandy discards `tmux attach`'s return value and re-derives the answer by probing live state afterward. If the sandy process is killed by a signal (typically `SIGHUP` from a pty teardown when an editor closes a terminal), that probe never runs and a supervising parent observes **no exit code at all** (`code === null`).

**That state carries no information about the session.** It means the decision procedure did not execute — not that the attach or the session failed — and it must not be mapped onto `5`. Under D9 the durable session is owned by the running labeled container, and a killed *local client* says nothing about it.

Consumers should **reconcile against `--print-state`**, or simply re-run `--attach` (which returns `4` if the session is genuinely gone), rather than infer liveness from a missing code. Sandy deliberately declines to guess: reporting "the session survived" without probing would be an unverified claim.

(`5` is additionally unreachable on the `--attach` path today — both `exit 5` sites are in `--stop` — so treating an unknown state as "attach failed" maps it onto a code `--attach` never emits.)

**`--start` exit codes** are `0` ready, `6` refused before launch, `7` crash-looping, `8` timed out, `9` a named Claude session did not come up (user-facing table: `docs/guide/configuration.md`). **Changed in 2.9.0 (B5):** a feature entry that starts and then exits non-zero inside its 5s startup window now exits **`6`** (the session is torn down and nothing is left running); before 2.9.0 the container crash-looped and `--start` exited `7`. An entry that cannot start at all (missing, not executable, no state mount, no `flock`) still exits `7`. The set of codes is unchanged.

**`--restart` exit codes** (2.16.0, #730) are `0` restarted, `4` no daemon session for the workspace, `6` refused before stopping (a check that runs ahead of the stop failed, so the session is still running), and otherwise the exit status of the `--stop` or `--start` that failed, passed through (`--stop`'s `5`; `--start`'s `1`, `6`, `7`, `8`, `9`, with the meanings above). `1` also means a failure before the command started (an unknown argument, `--workspace` with no value, no reachable Docker), where there is no `restart:` line and no document. The last stderr line otherwise names the outcome (`restart: <reason>`); see `### \`--restart --json\``.

**`--restore-sessions` exit codes** (2.16.0, #732) are `0` when every session ended running (restored, taken over or already running) or there was none, and `1` otherwise: any session skipped or failed, an unreadable record or malformed line (also when the prompt was declined: a declined prompt exits `0` with `results` `[]` only when the record had no such `failed` object), an unknown argument, no reachable Docker, or a run off a terminal without `--yes` that has something to start; see `### \`--restore-sessions --json\``.

- Only the **usage-error** cases depart from the JSON contract: stdout is exactly 0 bytes, stderr is non-empty and carries a `[sandy] ERROR: ...` line, and the exit code is 1. There are two. `--validate-config` invoked with no PATH argument at all: there is no path to validate, so there is nothing to build a JSON body around. `--print-state light --sizes` (2.9.0, in either order): light mode never walks the sandboxes, so the invocation asks for a document sandy will not produce; it is refused rather than answered with a light document that silently drops the flag. The same refusal covers any other argument after `--print-state` that starts with `--` (`--sizes=1`, `--size`), which would otherwise be read as the mode or dropped.
- Consumers may therefore pipe the stdout of any of these four invocations directly into a strict JSON parser (`json.load`, `jq -e`) without pre-filtering: a parse failure signals a genuine sandy bug, not an expected log line sharing the stream.

**Implementation rule.** Introspection handlers (`_sandy_emit_schema`, `_sandy_emit_state`, `_sandy_validate_config`, `_sandy_emit_version`, and their fast-path dispatchers) must never call `info()` or `warn()` — both are stdout writers by design (sandy:291-292; only `error()` redirects to stderr, sandy:293) — and may only call `error()` for the usage-error cases above. A future `info`/`warn` call added inside one of these handlers would corrupt the "pure JSON" guarantee without a single byte landing on stderr to hint at it; see the two-sided (stdout-purity AND stderr-emptiness) assertions in `test/run-tests.sh` §92, which pin exactly this (case (h) covers `--print-version`).

**Honest bound.** This contract covers only bytes sandy itself writes to file descriptors 1 and 2 inside the handler. It says nothing about what an inherited fd 1 already carries before sandy's `printf`s run — e.g. a login shell's prompt hook (PS1/PROMPT_COMMAND) that emits an OSC terminal-title escape sequence on every command, which lands on the same stdout a consumer captures if sandy is invoked from an interactive shell with such a hook installed. That failure mode motivated this section but is out of sandy's control — pipe sandy's introspection flags from a plain, hook-free shell (or a script) for a stream a strict parser can trust. See `test/run-tests.sh` §91 (parser↔cli_flags lockstep), §92 (this stream contract), and §93 (`--print-version`-specific composition/identity guarantees, #159) for the pinned assertions.

### Discoverability

`sandy --help` gains a "Introspection" section listing the four flags. **`sandy --version` / `-v` has a guaranteed, test-pinned format as of 1.7.0 (#159):** its stdout is exactly `sandy <full_version>`, byte-for-byte, where `<full_version>` is the same string `--print-version` reports as `full_version`. This is deliberate — `--version` is the one introspection surface a *pre-1.7.0* sandy also understands (the main parser's catch-all forwards any other unrecognized flag, including `--print-version` itself, straight through to the wrapped agent rather than erroring), so it is the safe probe a consumer uses to detect "is this sandy 1.7.0+" before ever calling `--print-version`. `test/run-tests.sh` §93(2) pins this identity byte-for-byte.

## Output format

### `--print-schema`

Abridged from the real output of `sandy --print-schema` (2.12.0): every field shown is one the command emits, with the values it emits, but each list keeps only a few of its entries, `protected_paths.files` is cut at `"..."`, and long `description` strings end in ` ...`. Run the command for the full document.

```json
{
  "schema_version": 4,
  "sandy": {
    "version": "2.12.0",
    "commit": "2f4bb20",
    "sandbox_min_compat": "2.0.0"
  },
  "config": {
    "privileged_keys": [
      {
        "name": "SANDY_SSH",
        "type": "enum",
        "choices": ["token", "agent"],
        "base_type": "string",
        "default": "token",
        "since": "0.1.0",
        "stability": "stable",
        "description": "SSH auth mode: 'token' uses gh CLI (HTTPS); 'agent' forwards the host SSH agent.",
        "sources": ["home_config", "home_secrets", "env"],
        "passive_approval_required": true
      },
      {
        "name": "ANTHROPIC_API_KEY",
        "type": "secret",
        "base_type": "string",
        "since": "0.1.0",
        "stability": "stable",
        "description": "Anthropic API key for Claude Code. Not required when using Claude Max OAuth.",
        "sources": ["home_config", "home_secrets", "env"],
        "passive_approval_required": true
      }
    ],
    "passive_keys": [
      {
        "name": "SANDY_AGENT",
        "type": "agent_combo",
        "base_type": "string",
        "default": "claude",
        "since": "0.9.0",
        "stability": "stable",
        "description": "Agent(s) to launch. Comma-separated (e.g. 'claude,codex'). ...",
        "sources": ["home_config", "workspace_config", "env"]
      },
      {
        "name": "SANDY_MODEL",
        "type": "string",
        "base_type": "string",
        "default": "claude-opus-5",
        "pattern": "^[a-zA-Z0-9._-]+$",
        "since": "0.1.0",
        "stability": "stable",
        "description": "Model ID for the Claude agent.",
        "sources": ["home_config", "workspace_config", "env"]
      },
      {
        "name": "SANDY_CPUS",
        "type": "int",
        "base_type": "int",
        "since": "0.1.0",
        "stability": "stable",
        "description": "CPU limit for container (default: auto-detected).",
        "sources": ["home_config", "workspace_config", "env"]
      }
    ],
    "env_only_keys": [
      {
        "name": "SANDY_AUTO_APPROVE_PRIVILEGED",
        "type": "bool",
        "base_type": "bool",
        "since": "0.11.2",
        "stability": "internal",
        "description": "Bypass TWO of the launch approval gates: ...",
        "sources": ["env"]
      },
      {
        "name": "SANDY_DEBUG_CLEANUP",
        "type": "bool",
        "base_type": "bool",
        "since": "0.11.4",
        "stability": "internal",
        "description": "Print session-stub cleanup diagnostics on exit.",
        "sources": ["env"]
      }
    ]
  },
  "cli_flags": [
    {
      "name": "--rebuild",
      "type": "flag",
      "description": "Force rebuild of sandy images.",
      "sub_options": []
    },
    {
      "name": "--remote",
      "type": "flag",
      "description": "Run as a remote-controlled Claude session.",
      "agents": ["claude"],
      "sub_options": []
    },
    {
      "name": "--agent",
      "type": "string",
      "arg_name": "LIST",
      "description": "Agent(s) for this run (overrides SANDY_AGENT).",
      "sub_options": []
    },
    {
      "name": "--gc",
      "type": "flag",
      "description": "One-shot global reclaim: ... Sub-options: --dry-run, --yes.",
      "sub_options": ["--dry-run", "--yes"]
    },
    {
      "name": "--version",
      "short": "-v",
      "type": "flag",
      "description": "Show version. The short form -v means this only as the sole argument; with any other argument -v is verbose.",
      "sub_options": []
    }
  ],
  "agents": [
    {
      "name": "claude",
      "image": "sandy-claude-code",
      "features": ["skills", "channels_telegram", "channels_discord", "remote", "synthkit"],
      "credentials": {
        "probe_order": ["CLAUDE_CODE_OAUTH_TOKEN", "host_credentials_file", "ANTHROPIC_API_KEY"]
      },
      "stability": "stable"
    },
    {
      "name": "gemini",
      "image": "sandy-gemini-cli",
      "features": ["synthkit_toml", "extensions"],
      "credentials": {
        "probe_order": ["GEMINI_API_KEY", "host_tokens_json", "host_adc"]
      },
      "stability": "deprecated"
    },
    {
      "name": "codex",
      "image": "sandy-codex",
      "features": ["skills_context"],
      "credentials": {
        "probe_order": ["OPENAI_API_KEY", "sandbox_auth_json", "host_auth_json"]
      },
      "stability": "stable"
    },
    {
      "name": "opencode",
      "image": "sandy-opencode",
      "features": ["local_llm_passthrough", "provider_choice"],
      "credentials": {
        "probe_order": ["provider_env_keys", "host_auth_json"]
      },
      "stability": "stable"
    },
    {
      "name": "grok",
      "image": "sandy-grok",
      "features": [],
      "credentials": {
        "probe_order": ["XAI_API_KEY", "host_grok_session"]
      },
      "stability": "stable"
    },
    {
      "name": "mirror",
      "image": "sandy-mirror",
      "features": [],
      "credentials": {
        "probe_order": ["REFLECTION_API_KEY", "sandbox_saved_key", "host_saved_key"]
      },
      "stability": "experimental"
    },
    {
      "name": "antigravity",
      "image": "sandy-antigravity",
      "features": [],
      "credentials": {
        "probe_order": ["sandbox_oauth_token", "GEMINI_API_KEY", "host_adc"]
      },
      "stability": "experimental"
    }
  ],
  "protected_paths": {
    "files": [".bashrc", ".bash_profile", ".zshrc", ".zprofile", ".profile", "..."],
    "git_files": [".git/config", ".gitmodules", ".git/packed-refs", ".git/commondir", ".git/config.worktree"],
    "dirs_always_mount": [".git/hooks", ".git/info", ".vscode", ".idea", ".circleci", ".devcontainer", ".claude/hooks", ".sandy", ".mirror", ".agents/plugins", ".agent/plugins", "_agents/plugins", "_agent/plugins", ".github/workflows"],
    "dirs_workflow_edit_conditional": [".github/workflows"]
  },
  "skill_packs": [
    {
      "name": "gstack",
      "repo": "https://github.com/garrytan/gstack"
    }
  ],
  "manifest": {
    "top_level_keys": ["schema", "sandboxes", "agents", "create", "mounts", "entry", "expose", "feature", "agent_args", "receives", "submounts", "agent_wrapper"],
    "mount_keys": ["name", "from", "mode", "export"],
    "submount_keys": ["parent", "path", "from", "mode", "agents"],
    "receives_values": ["cross_session"],
    "agent_args_compose": [
      {"agent": "claude", "flag": "--append-system-prompt-file", "policy": "concat"},
      {"agent": "claude", "flag": "--append-subagent-system-prompt-file", "policy": "concat"},
      {"agent": "claude", "flag": "--system-prompt-file", "policy": "report"}
    ]
  },
  "activity": {"since": "2.14.0", "states": ["waiting", "working", "idle", "ended"], "agents": ["claude", "codex"], "details": ["permission_prompt", "idle_prompt", "ask_user", "plan_approval", "declared"]},
  "compatibility": {
    "current_schema_version": 4,
    "supported_schema_versions": [4],
    "deprecated_schema_versions": []
  },
  "container_workspace_path": {"since": "2.14.0", "max_bytes": 4096}
}
```

> **`agents[].stability`** (2.10.0, additive): `stable` | `experimental` |
> `deprecated`, the same vocabulary as a config key's `stability`. `deprecated`
> means the agent is announced in README's `## Deprecated` table; `gemini` is
> (2.10.0, removal in 3.0.0). `mirror` and (2.13.0) `antigravity` are `experimental`. An older sandy
> omits the field; treat its absence as unknown, not as `stable`.

> **`cli_flags[].sub_options`** (2.16.0, additive): every `cli_flags` entry
> carries `sub_options`, an array of the long flag names that command accepts,
> sorted by byte value, without duplicates and without the entry's own name;
> `[]` when it takes none. "Accepts" means: for a command with its own parser,
> the flags that parser recognizes; for `--attach`, `--stop` and
> `--update-sessions` (which share the launcher's parse loop), the launcher
> flags the command reads; for `--start`, the launcher flags it carries into the
> session it starts. Short options, `--`, positional arguments and arguments
> forwarded to the agent are not listed. `[]` on a launch modifier or
> argument-less action (`--rebuild`, `--build-only`, `--no-update-check`,
> `--new`, `--resume`, `--remote`, `--upgrade`, `--agent`, `--sizes`,
> `--workspace`) means it is not a command; the relation is published on the
> command's side (`--start` lists `--rebuild`). Detect a sub-option by
> membership (`jq '.cli_flags[] | select(.name=="--update-sessions") |
> .sub_options | index("--json")'`), never by version. An entry without
> `sub_options` comes from a sandy before 2.16.0: unknown, not "none"; fall back
> to the description's "Sub-options:" prose. `test/run-tests.sh` §91 checks each
> array against its command's parser, in both directions.

> **Field-name note:** `protected_paths.dirs_always_mount` is a historical
> *name* kept for schema stability (`schema_version` 1). Semantics since 0.13:
> these directories are **existence-gated** — bind-mounted `:ro` only when
> present on the host, with session-end detection covering absent paths. Only
> the name is stale; a rename would be a breaking schema change, and it was
> not bundled into either bump so far (`2` in 2.0.0, `3` in 2.2.0).

### `--print-state`

```json
{
  "schema_version": 4,
  "sandy_home": "/Users/drapp/.sandy",
  "host_id": "drapp-mbp",
  "host_id_source": "hostname",
  "installed_images": [
    { "name": "sandy-base", "id": "sha256:abc...", "created": "2026-04-15T..." },
    { "name": "sandy-claude-code", "id": "sha256:def...", "created": "2026-04-15T..." }
  ],
  "sandboxes": [
    {
      "name": "zork-3dfda686",
      "path": "/Users/drapp/.sandy/sandboxes/zork-3dfda686",
      "workspace_path": "/Users/drapp/dev/foo/zork",
      "workspace_exists": true,
      "created_version": "0.11.2",
      "last_used_version": "0.11.4",
      "created_at": "2026-04-15T10:00:00Z",
      "last_used_at": "2026-04-20T14:45:00Z",
      "size_bytes": null,
      "feature_entries": {"notify": {"state": "started", "restarts": 0, "last_exit_code": null, "last_restart_at": null, "executable_present": true, "path": "/opt/sandy/features/notify/relay", "state_dir": "/Users/drapp/.sandy/sandboxes/zork-3dfda686/feature-state/notify"}},
      "agents": ["claude"],
      "image": {"name": "sandy-claude-code", "id": "sha256:def...", "project_layer": false},
      "agent_args_files": {"claude": false, "gemini": false, "codex": false, "opencode": false, "grok": false, "mirror": false, "antigravity": false},
      "features": ["notify"],
      "feature_problems": [],
      "agent_args": {},
      "agent_args_composed": {},
      "agent_wrappers": {},
      "claude_sessions": {"declared": [], "status": null},
      "marker": {"state": "present", "sandy_version": "2.7.0", "launched_at": "2026-04-20T14:00:00Z"},
      "cross_session_inbound": {
        "pinned":             {"value": "accept", "source": "feature:notify", "status": "ok"},
        "user_settings":      {"value": "accept", "status": "ok"},
        "workspace_settings": {"value": null, "status": "file_absent"}
      },
      "lock_held": true,
      "lock_holder_pid": "48211",
      "lock_holder_alive": true
    }
  ],
  "approvals": [
    {
      "workspace_hash": "abc123...",
      "workspace_path_hint": "/Users/drapp/dev/foo/zork",
      "approved_keys_sha256": "def456...",
      "approved_at": "2026-04-15T10:00:00Z"
    }
  ],
  "dockerfile_approvals": [
    {
      "workspace_hash": "abc123...",
      "workspace_path_hint": "/Users/drapp/dev/foo/zork",
      "context_sha256": "9e0f12...",
      "approved_at": "2026-04-16T09:30:00Z"
    }
  ],
  "docker_reachable": true,
  "running_containers": [
    {
      "id": "abc123",
      "name": "sandy-zork-3dfda686",
      "image": "sandy-full",
      "started_at": "2026-04-20T14:00:00Z",
      "sandbox": "zork-3dfda686",
      "daemon": true,
      "attached_clients": 1,
      "updated_at": "2026-04-20T13:30:00Z",
      "activity": {
        "summary": "waiting",
        "since": "2026-04-20T14:02:10Z",
        "sessions": [
          {"agent": "claude", "session_id": "9a1f-0c", "session_name": "Controller", "state": "waiting",
           "since": "2026-04-20T14:02:10Z", "last_event_ts": "2026-04-20T14:02:10Z", "subagents_active": 0, "detail": "permission_prompt"}
        ]
      },
      "container_workspace_path": "/home/sandy/dev/zork",
      "image_stale": false
    },
    {
      "id": "def456",
      "name": "sandy-quux-99999999",
      "image": "sandy-claude-code",
      "started_at": "2026-04-20T13:00:00Z",
      "sandbox": "quux-99999999",
      "daemon": false,
      "attached_clients": null,
      "updated_at": null,
      "activity": null,
      "container_workspace_path": null,
      "image_stale": true
    }
  ],
  "orphan_networks": 0,
  "dangling_images": 1,
  "orphaned_containers": 0,
  "proxy_image_created": "2026-07-28T12:00:00Z",
  "proxy_image_src": "sha256:9f2c…",
  "proxy_image_epoch": "2026-07",
  "sizes_computed": false
}
```

> **`host_id` / `host_id_source`** (top-level, added additively in `1.8.0`,
> #179 — no `schema_version` bump). Advisory host identity for multi-host
> fleet aggregation: sandbox names are `basename-<hash-of-workspace-path>`,
> so the SAME workspace path on two hosts yields the SAME slug, making a
> `--print-state` view merged across machines unattributable without this.
> `host_id` is a JSON string or `null`; `host_id_source` is one of
> `"env"` (an operator-set `SANDY_HOST_ID` was honored), `"hostname"`
> (the `uname -n` default was used), or `null` (neither could be
> determined). Default source is `uname -n` (flagless, guarded — a failure
> or empty result yields `host_id: null, host_id_source: null`, never an
> error). `SANDY_HOST_ID` is an **env-only** config key — set only in the
> process environment, never honored from any `.sandy/config` file (see the
> config-keys table above) — a committed workspace config could otherwise
> forge the identity of whatever machine the repo happens to be cloned onto.
> An invalid or over-long (>128 char) override is silently ignored and
> falls back to `uname -n`, with no diagnostic: `--print-state` guarantees
> zero bytes of stderr (see "Stream contract" above), so `host_id_source`
> flipping to `"hostname"` when an override was set is the only signal of a
> rejected value. **Advisory, not a blind join key** — hostnames are
> neither unique nor immutable in general, and a consumer aggregating
> across hosts should treat `host_id` as an operator-facing label, not a
> cryptographic identity. Emitted identically in both `--print-state` and
> `--print-state light` — `uname -n` is one cheap non-docker spawn, well
> within the light-mode budget (which counts only docker spawns), and a
> fleet poller using light mode is exactly the consumer that needs
> attribution. Sandy itself stays single-host: this field exists so a tool
> layered above sandy can tell instances apart, not to make sandy aware of
> other hosts.

> **`sandbox` / `daemon` / `attached_clients`** (per `running_containers[]` entry,
> added additively in 1.1.0, #17 — no `schema_version` bump). `sandbox` is the
> join key to `sandboxes[].name`: derived from the container's `sandy.session`
> label when present (daemon sessions), else a best-effort strip of the
> `sandy-proxy-`/`sandy-` prefix from the container name. `daemon` is a JSON
> bool from the `sandy.daemon=true` label — `true` for an attachable `sandy
> --start` session, `false` for a bare/foreign container. `attached_clients` is
> a JSON int (tmux's `#{session_attached}` count) for daemon containers, or
> JSON `null` for non-daemon entries — lets a consumer distinguish an attached
> vs. detached daemon session. Both `--print-state` and `--print-state light`
> emit all three fields identically; a client on the pre-1.1.0 shape still
> parses (unknown fields ignored) since `id`/`name`/`image`/`started_at` are
> unchanged.
> Since 2.9.0 (B5) the feature-entry startup window runs after the tmux
> session exists, so during a `--start` the daemon's `attached_clients` reads
> `0` up to about 5s before `--start` reports ready (it used to be `null` for
> the whole window, because the probe found no session). `0` is a true value,
> not "unknown". **Readiness is `--start`'s exit `0`, never
> `attached_clients != null`.** No field was added and `schema_version` is
> unchanged.

> **`updated_at`** (per `running_containers[]` entry, added additively in
> `1.2.0`, #44 — no `schema_version` bump). The container's `sandy.updated_at`
> label as a JSON string (ISO-8601), or JSON `null` when the label is absent.
> `sandy --update-sessions` stamps this label on any container it restarts
> (DEC-U3), so a fresh timestamp means "this session was rolling-restarted for
> an image update," while `null` means a session the user started/stopped
> themselves. The sandy-ui reconnect flow uses it to tell an update-restart
> (auto-reattach silently) from a user-initiated stop. Emitted identically in
> both `--print-state` and `--print-state light` — it rides the same `docker
> ps` label read as `sandbox`/`daemon`, so it costs no extra docker spawn.

> **`activity`** (per `running_containers[]` entry, both modes, added
> additively in `2.14.0`, #685 -- `schema_version` stays `4`). What the agents
> in this container are doing, as far as their own hooks said. It sits right
> after `updated_at` (do not depend on key order). It is `null` or an object
> with exactly these keys, in this order:
>
> ```json
> "activity": { "summary": "waiting"|"working"|"idle"|"ended"|null, "since": "<UTC timestamp>"|null, "sessions": [ <session>, ... ] }
> ```
>
> Each `<session>` has exactly these eight keys, in this order: `agent`
> (`"claude"` or `"codex"`), `session_id` (string, `^[A-Za-z0-9._-]{1,128}$`),
> `session_name` (string or `null`: the named session's name (SPECIFICATION.md
> §12), only when it equals a name **this container's launch** declared in its
> marker's `claude_sessions`; always `null` for `codex`), `state`
> (`"working"`, `"waiting"`, `"idle"` or `"ended"`), `since` (UTC time this
> session entered `state` in this run, or `null`), `last_event_ts` (UTC time of
> the session's last hook event, change or not, or `null`), `subagents_active`
> (integer 0..256, or `null`) and `detail` (one of `"permission_prompt"`,
> `"idle_prompt"`, `"ask_user"`, `"plan_approval"` or `"declared"`, else
> `null`; see below). A **UTC timestamp** is a string matching exactly
> `^[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])T([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]Z$`,
> so timestamps sort chronologically as plain strings. The closed lists are
> also in `--print-schema`'s top-level `activity` object (`states` in summary
> precedence order, most urgent first).
>
> **`detail` values added in `2.15.0`** (#703; additive, `schema_version` stays
> `4`; measured on Claude Code 2.1.352). `"permission_prompt"` and
> `"idle_prompt"` are the notification that caused the last state change. For a
> Claude session in state `waiting`: `"ask_user"` is a pending `AskUserQuestion`
> question, `"plan_approval"` a pending `ExitPlanMode` plan approval, and
> `"declared"` a turn that ended after the agent ran `sandy-await-input` as its
> last action. `idle_prompt` does not downgrade any of the three. Esc on a
> question or plan dialog fires no hook, so a cancelled dialog reads `waiting`
> until the session's next prompt: judge staleness by `last_event_ts`. Trust:
> the agent can run `sandy-await-input` whenever it likes, so a session can
> read `waiting`/`declared` without waiting; activity is a report, never a
> boundary.
>
> `sessions` has one element per `(agent, session_id)` the records of this run
> hold for this launch, sorted by `agent`, then `session_id`, both in byte
> (ASCII) order; it is not truncated and may be `[]`. `summary` is the most
> urgent `state` among them (`waiting` > `working` > `idle` > `ended`;
> `subagents_active` does not affect it), `null` when `sessions` is `[]`. The
> top-level `since` is the earliest non-null `since` among the sessions whose
> `state` equals `summary` (`null` when `summary` is `null` or all of those
> are `null`).
>
> **`null` means unknown, never "no sessions".** `activity` is `null` when
> sandy cannot tie the container to a recorded launch or cannot read the
> record: the container has no valid `sandy.launch_id` label (started by a
> sandy before 2.14.0, or a foreign container); its `sandbox` names no
> directory under `$SANDY_HOME/sandboxes`; **no record of this run** exists
> (for both `claude` and `codex` the record is missing, unreadable, a link, not
> a regular file, over 1 MiB, not an object, has `v` other than `1`,
> has a `sessions` that is not an object, or has a top-level `launch_id` that
> is not this container's label value, which covers an agent with no hook, the
> key turned off for this launch, no hook having fired yet in this launch, and
> an image whose helper predates launch ids). A record is also read as absent
> when it is outside the input language the projector accepts, so that the
> published value is deterministic: it must be strict JSON (RFC 8259: no
> `NaN`/`Infinity`, no byte order mark, no leading zero, bare dot or plus sign,
> a single document), nest at most 32 deep, hold no number with more than 15
> mantissa digits and no exponent of more than 3 digits or beyond 300 in value,
> and hold no surrogate escape that is not a high-low pair. A number the gate
> accepts is then judged on its value: `subagents_active` is published only when
> it is an integer from 0 to 256 and is `null` otherwise (so `999999999999999e300`
> passes the gate, becomes Infinity, and is published as `null` for that field);
> a `session_name` is published only when it matches
> `^[A-Za-z0-9][A-Za-z0-9 ._-]{0,63}$` and equals a name declared in that
> launch's marker copy, and is `null` otherwise. Sandy's own helper writes none
> of the rejected forms.
> `activity` is also `null` for every labelled container when **no `node` is on
> the host `PATH`** (no parser process starts; sandy requires only `node`, never
> `jq`, for this field, and a `jq` path is deferred to a follow-up issue), or
> when the parser failed. **A proxy sidecar's
> `activity` is `null`**, for the same reason (it carries no launch tie);
> consumers identify proxies by `image`/`name`.
>
> `sessions` is `[]` when at least one record is of this run and none of its
> entries survived re-validation and the run filter. With both agents in a
> combo, `sessions` holds both agents' entries when both records are of this
> run, and just that one's when only one is (not signalled separately).
>
> Only entries written during **that container's launch** are published: the
> container's `sandy.launch_id` label is compared with the `launch_id` in each
> entry. Every value is re-validated before it is published (the record lives
> in a directory the agent can write); an invalid entry is dropped and an
> invalid field is `null`, and no other record field is published.
>
> **Not a liveness claim.** Sandy applies no staleness threshold. An
> interrupted turn fires no hook, and a daemon container restarted by Docker
> keeps its launch id, so `working` or `waiting` can persist until that
> session's next event; `last_event_ts` is published so a consumer can judge.
>
> Cost: both modes. With no running container carrying a launch label nothing
> is read. Otherwise at most three small files per such container (the claude
> record, the codex record, and that launch's own copy of the session marker),
> each capped at 1 MiB, are read by one `node` process per
> `--print-state` call, and no docker call is added. Both are agent-writable,
> so no file is opened outside a 10 s wall-clock bound: `node` opens each
> non-blocking, judges it by `fstat` and reads at most 1 MiB + 1 bytes into a
> fixed buffer, so a record swapped for a FIFO or grown past the cap costs
> nothing and reads as unknown. A parser that stalls, exits non-zero or
> prints nothing leaves every `activity` `null` for that call, and `--print-state` still prints its whole
> document with nothing on stderr.

> **`container_workspace_path`** (per `running_containers[]` entry, both modes,
> added additively in `2.14.0`, #689; `schema_version` stays `4`; `--print-schema` has
> a top-level `container_workspace_path` object with `since` and `max_bytes`). A JSON
> string or `null`: the absolute path the container's workspace is mounted at inside
> the container. It equals `workspace` in that container's `/etc/sandy-session.json`
> and is the container's working directory. It is read from that launch's own copy of
> the marker (`launch/<id>/sandy-session.json`, found through the container's
> `sandy.launch_id` label) and re-validated, **never computed from sandy's mount
> rule**, which is not a contract and may change. The value is well-formed UTF-8 with
> no control characters, at most 4096 bytes, with no empty, `.` or `..` component and
> no trailing `/` (except `/` itself); it is published as the marker holds it, with
> no Unicode normalisation. It is `null` when unknown: a container from a sandy
> before 2.14.0 or a foreign one (no valid launch label), **a proxy sidecar** (it has
> no launch label; tell proxies apart by `image` or `name`), a missing or unsafe
> sandbox, launch directory or copy (a link, a non-regular file), or a marker or value
> that fails validation. `null` never depends on `node` or `jq`, or on whether
> activity records exist: the read is one bounded builtin read of the copy's first
> 8 KiB, with no process and no docker call.
>
> **Joining a path an agent printed to the host.** Join the entry to `sandboxes[]` on
> `sandbox` to get the host `workspace_path`. A path P maps to `workspace_path + REST`
> only when P is `container_workspace_path + REST` and REST is empty or starts with
> `/` (the match ends at the end of the string or at a `/`: `/home/sandy/dev/p`
> matches `/home/sandy/dev/p/x`, not `/home/sandy/dev/proj`; when the value is `/`
> every absolute path matches). Every other path is left alone.
>
> **Caveat: host spelling.** `workspace_path` is sandy's canonical spelling (`pwd -P`;
> on macOS the system-volume spelling, `/Users/x/...`, for sandboxes written by 2.12.1
> or later, while an older record may hold `/System/Volumes/Data/...`). The mapped path
> can be spelled differently from what the user typed (a link, the data-volume
> spelling, letter case on a case-insensitive volume); it still names the same file.
>
> **Caveat: paths outside the workspace are not mapped.** `/home/sandy/.claude/...`,
> `/tmp/...` and the like have no host equivalent, or a different one; this field says
> nothing about them.

> **`image_stale`** (per `running_containers[]` entry, **FULL MODE ONLY**,
> added additively in `1.2.0`, #41 — no `schema_version` bump; powers `sandy
> --update-sessions`'s staleness check). Tri-state: `true` when the
> container's running image id differs from the CURRENT id of the image
> REFERENCE it was created with — a rebuild has landed since this container
> launched. The reference is read from the container's own `.Config.Image`
> (the name passed at `docker run`), NOT from `docker ps` (which reports a
> raw sha once a tag has been reassigned, which would make a stale container
> read as current).
> `false` when they match. `null` when it can't be computed (the image name
> no longer resolves, or either `docker inspect` failed). Absent entirely
> from `--print-state light` entries — computing it costs one **batched**
> `docker inspect` for ALL sandy containers (#52 — was one per container)
> plus one `docker image inspect` per unique image name (deduplicated across
> containers sharing an image), which is still over the light-mode two-spawn
> budget (see "Light mode" below). A consumer
> that wants a staleness badge on a light-mode poll fetches full mode
> on demand.

> **`size_bytes`** (per sandbox, **FULL MODE WITH `--sizes` ONLY**, added
> additively in `1.8.0`, #176; opt-in since `2.9.0` — no `schema_version` bump
> either time). Computed only for `sandy --print-state --sizes` (or
> `--print-state full --sizes`); without `--sizes`, full mode reports `null`
> for every sandbox, exactly as light mode always has. The key stays
> **present** either way. Before 2.9.0 every full-mode call walked every
> sandbox, which on a host with ~80 sandboxes was most of the call (~55 of
> ~70 s on a Mac) and timed consumers out. Integer bytes of allocated disk for the
> sandbox directory (`du -skx`, block-allocated size, not apparent size,
> multiplied by 1,024 to convert the KiB result to bytes). `-x` stays on one
> filesystem; a subpath unreadable by the sandy process still yields a
> best-effort partial total (du warns to stderr but still emits a total on
> stdout). `null` on any failure — `du` missing, empty output, non-numeric
> output — `null` when `--sizes` was not given (see `sizes_computed`
> below to tell the two apart), and `null`, always, in `--print-state light`: a du walk over a
> multi-GB sandbox is exactly the cost class the light-mode two-spawn poll
> budget (see "Light mode" below) exists to exclude. The key is **present**
> as `null` in light mode rather than absent, matching the
> `dangling_images`/`orphaned_containers`/`proxy_image_created` precedent
> above. Cost note: `--sizes` costs one `du` walk per sandbox per call —
> seconds-scale at tens of large sandboxes, tens of seconds at ~80 on a Mac,
> and materially worse on a cold cache over a virtiofs mount
> (macOS/OrbStack) — so pass it only when a size figure is actually needed.
> Full mode without it pays nothing for this field.

> **`sizes_computed`** (top-level bool, **both modes**, added additively in
> `2.9.0` — no `schema_version` bump). `true` only when this call ran the
> `size_bytes` walk, that is full mode with `--sizes`; `false` otherwise
> (full mode without `--sizes`, and light mode always). It is the last
> top-level field, so every earlier field keeps its position. It lets a
> consumer tell "sizes were not requested" (`false`, every `size_bytes`
> `null`) from "the walk ran and `du` failed for this sandbox" (`true`, that
> sandbox's `size_bytes` `null`). It is `true` with `--sizes` even when there
> are no sandboxes, or `du` is missing: the walk was asked for and ran.

> **`--sizes`** (flag, `2.9.0`). Accepted after `--print-state`, before or
> after the mode argument (`--print-state --sizes`, `--print-state full
> --sizes`, `--print-state --sizes full`). With `light` it is a usage error
> (see "Stream contract" above: 0 bytes of stdout, a `[sandy] ERROR:` line on
> stderr, exit 1). So is any other argument after `--print-state` that
> starts with `--` (`--sizes=1`, a typo such as `--size`, or `--light` for
> `light`): none ever had a meaning there, and reading one as the mode would
> quietly give full mode without sizes. Before 2.9.0 such an argument gave a
> full-mode document; `--light` in particular did, which two of sandy's own
> tests had relied on without noticing. The mode is the FIRST argument that is not `--sizes`
> (`--print-state full light --sizes` is full mode with sizes, as `$2` was
> before 2.9.0); a later one is ignored, as before. As a launcher argument
> (`sandy --sizes`, `sandy -p … --sizes`) the launcher's parser refuses it
> with exit 1 rather than forwarding it to the agent. The other introspection
> flags (`--print-schema`, `--print-version`, `--validate-config PATH`) do not
> refuse it: they ignore it, as they ignore any extra argument. An older sandy treats `--print-state --sizes` as full mode and
> computes sizes anyway, so a consumer may pass it unconditionally when it
> wants sizes; a consumer that does not want them should simply omit it.

> **`workspace_path`** (per sandbox) is read from the `WORKSPACE.json` marker
> sandy writes into each sandbox on launch; it is JSON `null` (not `""`) for a
> legacy sandbox that predates the marker, or whose marker has no usable path. It is a stable field of the contract — a
> consumer (e.g. sandy-ui) may key its UI on it. On macOS, `sandy_home` and a
> `workspace_path` written by 2.12.1 or later are in the system-volume spelling
> (`/Users/x`, never `/System/Volumes/Data/Users/x`); an older record may hold
> the data-volume one. A value change only: `schema_version` stays `4`.

> **`workspace_exists`** (per sandbox, added additively in `1.8.0`, #178 — no
> `schema_version` bump). Tri-state, and emitted identically in **both**
> `--print-state` and `--print-state light` (unlike `size_bytes` above, this
> costs zero extra process spawns — `[ -d ]` is a shell builtin): `true`/
> `false` via a plain `[ -d "$workspace_path" ]` test when `workspace_path` is
> known; JSON `null` when `workspace_path` itself is `null` (a legacy
> sandbox with no `WORKSPACE.json` marker — unknowable whether the workspace
> exists, so sandy never claims what it cannot prove, the same
> fail-open-on-uncertainty rule the sandbox compat floor uses). This is the
> field `sandy --remove-sandbox --orphans` sweeps on (see the docs/DESIGN-NOTES.md
> "`sandy --remove-sandbox`" section) — `false` marks an orphaned sandbox whose
> workspace has moved, been renamed, or been deleted.
>
> Two residuals, stated rather than glossed:
> - **Network-mount latency.** `workspace_path` is not guaranteed to be a
>   local path — a workspace on an unreachable network mount (NFS, a stale
>   SMB share) can make `[ -d ]` **block**, and light mode is specifically
>   the "cheap enough to poll frequently" mode, so this is new exposure
>   relative to every other light-mode field, which touches only local
>   `$SANDY_HOME` paths. The design is still right (a builtin is genuinely
>   cheap in the normal, locally-mounted case) — this is a known cost in an
>   abnormal one, not a defect to fix by changing modes.
> - **Unmounted-volume false positive.** A workspace that is merely
>   unmounted (removable media, an unmounted network share that resolves
>   instantly to "absent" rather than hanging) reads identically to a
>   genuinely deleted workspace — `workspace_exists: false` either way.
>   `sandy --remove-sandbox --orphans` is the consumer of this field that
>   can actually destroy state on a false positive, and it mitigates this
>   procedurally rather than by trying to distinguish the two cases: it
>   always prints the full plan (workspace path, last-used timestamp, size)
>   before requiring `--yes` or an interactive confirmation — never a silent
>   removal. Operators should not cron `sandy --remove-sandbox --orphans
>   --yes` on a host where workspaces live on removable or intermittently
>   mounted media.

> **`lock_held` / `lock_holder_pid` / `lock_holder_alive`** (per sandbox,
> emitted identically in both modes). **One fact, three views**: the state of
> this sandbox's workspace mutex, the lock `sandy` takes before a launch so
> that only one sandy runs per workspace (docs/DESIGN-NOTES.md "Concurrent launches").
> **Read `lock_holder_alive`**; the other two are context for it.
>
> | `lock_held` | `lock_holder_pid` | `lock_holder_alive` | meaning |
> |---|---|---|---|
> | `false` | `null` | `null` | no lock — nothing holds this workspace |
> | `true` | a numeric string, e.g. `"48211"` | `true` | held by a live process |
> | `true` | a numeric string | `false` | **stale**: the recorded holder is gone (SIGKILL, OOM, a reboot) |
> | `true` | `""` or a non-numeric string | `null` | holder unknowable: the pid file is missing or corrupt, or the lock was taken a moment ago and its pid not yet written |
>
> Exact types: `lock_held` is a JSON bool; `lock_holder_pid` is a JSON
> **string** whenever the lock exists — the pid file's contents passed through
> `_json_escape` verbatim, never a number and never validated — and `null`
> only when it does not; `lock_holder_alive` is `true`/`false` only when that
> string is an integer, else `null`. So a consumer that wants the pid parses
> it itself, and must not treat `lock_holder_pid != null` as "someone is
> running".
>
> **Liveness is `kill -0 <pid>` from the process running `--print-state`** —
> the same predicate the launch path uses to decide a lock is stale (and that
> `sandy --doctor` lists and `--stop` reaps), so `false` here is exactly the
> verdict under which a launch clears the lock rather than refusing. Since
> 2.7.0 (#158) that is one function in sandy, not four copies that happened to
> agree. Two consequences follow from it. PID reuse errs safe: a recycled pid
> reads `true`, and neither this field nor the launch will call it stale. And
> a holder owned by a **different user** reads `false`, because `kill -0`
> fails with `EPERM` as well as `ESRCH` — the launch path judges it the same
> way, so the two still agree, but a consumer that distinguishes the two
> errnos will disagree with sandy on a shared host.
>
> **What it does not tell you: whether a session exists.** The lock is the
> live-operation guard, not the session's identity (daemon-mode D9). A daemon
> session's lock is held by its host-side supervisor, and after a reboot
> `--restart unless-stopped` resurrects the container but not the supervisor,
> so a **running** daemon session can report `lock_holder_alive: false`. For
> "is there a session", read `running_containers[]` with `daemon: true` and a
> matching `sandbox`.
>
> **Clearing a stale lock is also contract, so no consumer needs the lock's
> path.** Where the lock lives on disk, its name and its pid file are private
> and may change in any release; do not glob for them. Two supported paths
> remove a lock whose holder is provably dead (numeric pid, `kill -0` fails —
> this field's `false`):
> - **any launch in that workspace** clears it automatically, with an info line;
> - **`sandy --doctor --fix --yes`** clears every such lock on the host (and
>   reaps orphaned networks, its only other remediation). `sandy --doctor`
>   alone lists them.
>
> **Removal re-checks, so it can never take a live lock (2.7.0, #158).** A
> listing is advisory the moment it is printed — `--doctor --fix` may sit at a
> y/N, and a launch can clear the same stale lock and re-take the workspace in
> the meantime. Before 2.7.0 the fixer removed what it had listed with no
> second look, so a lock re-taken that way was deleted **live** and a second
> sandy could start on the workspace. Every remover (the launch, `--doctor
> --fix`, `--stop`'s direct teardown) now re-checks at removal time, takes the
> lock over with an atomic rename, and re-checks **what the rename moved**
> before deleting it; a lock that turns out to be live is put back. The one
> residual: if a *third* launch takes the name in the instant between that
> rename and the restore, both live locks are kept (neither is deleted) and
> `--doctor` names where the displaced one was left. For a consumer this means
> `--doctor --fix --yes` is safe to run at any time, including against a host
> with launches in flight.
>
> A lock whose holder is **unknowable** (`null` with `lock_held: true`) is
> cleared by neither, deliberately: a pid file sandy cannot read proves
> nothing about the holder. The launch refuses and prints the exact `rm -rf`
> for the operator to run after checking; that is the one case that stays
> manual. `sandy --remove-sandbox` also removes the lock with the sandbox, and
> refuses while it is live.

> **`agent_args_files`** (per sandbox, added additively in `1.8.0`,
> #210 — no `schema_version` bump). One fixed JSON object with all
> agent names (`claude`, `gemini`, `codex`, `opencode`, `grok`, since 2.9.0 `mirror`, and since 2.13.0 `antigravity`) as
> literal boolean keys, regardless of what `SANDY_AGENT` the sandbox was last
> launched with — this fast-path dispatch cannot read a workspace's
> `SANDY_AGENT`, and the fixed key set means a consumer never sees a varying
> shape. Emitted identically in **both** `--print-state` and `--print-state
> light` (five `[ -f ]` builtin tests, zero extra process spawns — the
> `workspace_exists` precedent, not the `size_bytes` one). Each value is
> `true` iff `$SANDBOX_DIR/agent-args.<agent>` exists on disk — **file
> presence only, explicitly not effective launch args**: a workspace or host
> `SANDY_AGENT_ARGS` also supplies args for that agent, and `--print-state`
> never reads config files, so `false` does not mean "no extra args will
> apply next launch" (`--print-state` reads no configs, which is also why
> `agents` reports the last launch rather than the next). File **contents** are never read or reported here —
> reading N files per sandbox is unbounded I/O relative to the light-mode
> poll budget, and it would leak operator-placed argument values (which may
> include things like MCP config paths) to every `--print-state` consumer.
> See docs/DESIGN-NOTES.md "Per-agent override" for the mechanism this field reports on.

> **`claude_sessions`** (per sandbox, added additively in `2.9.0`, no
> `schema_version` bump). Named Claude sessions (`.sandy/sessions/*.md`; see
> SPECIFICATION.md §12 "Named Claude sessions"). `null` = cannot answer (no
> marker, or a marker from a sandy predating the field). Otherwise
> `{declared, status}`: `declared` is the marker's list of
> `{slug, name, receives}` the **last launch** declared (`[]` when none
> applied); `status` is `null` when the container never reported, else
> `{launch_id, sessions: [{slug, state, session_id, name, inbound_pinned,
> drift, reason}]}` with `state` one of `up` | `ambiguous` | `missing` |
> `failed` and `inbound_pinned` one of `yes` | `no` | `receiver` | `-`. The
> status comes from a file in the agent's own home, so treat it as a report:
> every value is escaped and stripped of control bytes, and nothing in it is
> authority for anything. `launch_id` lets a consumer tell a report from the
> current container apart from a leftover. `--start` exits `9` when a
> declared session is not `up` (the container is left running).

> **`agent_args_composed`** (per sandbox, added additively in `2.3.0`,
> #363 — no `schema_version` bump). An object keyed by agent name; each value
> is an array of entries `{flag, policy, composed, from, path}` describing what
> sandy did about **two or more contributors of the same flag**. Read back from
> the sandbox's own session marker, exactly like `agent_args` (2.1.0, #348 —
> which this document does not otherwise describe; that is a gap from 2.1.0,
> not a statement that the field is unstable). Same **LAST LAUNCH, never next
> launch** caveat, and the same three non-collapsible states: field **absent**
> = a sandy predating it, which cannot answer; `{}` = sandy looked and found no
> collision; populated = what happened.
>
> **It answers a different question from `agent_args`, and the distinction is
> the reason it exists.** `agent_args` records what sandy **passed**. Whether a
> contribution can have taken **effect** depends on the agent's parser: for a
> flag that parser reads once, the last occurrence wins and every earlier
> contributor is silently discarded — which shipped, with `agent_args`
> faithfully reporting both contributing features the whole time. `policy` is
> `concat` (sandy merged the contributions into one file it owns, named by
> `path`, a **container** path) or `report` (the flag replaces rather than
> appends, so there is no correct merge). `composed` is `false` whenever sandy
> detected the collision but left the argv alone — a `report` flag, or a value
> under no mount sandy made and therefore unreadable to it. **Do not collapse
> `composed: false` with an absent entry**: one means "looked, collided, said
> so", the other means "no collision". `from` lists the contributor labels in
> the order sandy passed them, so an operator can see which feature lost.
>
> The set of flags sandy will act on is published by `--print-schema` as
> `manifest.agent_args_compose`; a consumer deciding whether two features may
> each ship a given flag should read that rather than infer it.

> **`image`** (per sandbox, added additively in `2.7.0`, #295, no
> `schema_version` bump; emitted in BOTH modes — a marker read, no docker
> call). Which image the **last launch** ran, read back from its marker:
> `{"name": "<tag>", "id": "sha256:…" | null, "project_layer": true | false}`.
> `name` is the tag handed to `docker run`; `id` is what that tag resolved to
> when the launch wrote its marker (`null` when docker could not answer — the
> field itself is still an object); `project_layer` is `true` iff the
> per-project `.sandy/Dockerfile` layer is what ran. The case this exists for:
> a workspace **with** a `.sandy/Dockerfile` whose sandbox reports
> `project_layer: false` launched on the agent image — the approval was
> declined, or asked where nobody could answer (a non-TTY `--start`
> supervisor), and sandy fell back. Compare `id` against `installed_images[]` to tell
> whether the tag has since moved. `null` only under the `marker` rule below,
> or when the marker's `image` line is not in the shape sandy writes (a
> hand-edited or corrupted marker), which is re-emitted as `null` rather than
> passed through, so the stream contract holds.

> **`agent_args`** (per sandbox, added additively in `2.1.0`, #348). What the
> **last launch** passed to each agent on behalf of a feature, read back from
> that launch's own marker: an object keyed by agent, each value an array of
> `{feature, args}`. `{}` means the launch recorded the field and applied none.
> It is the supported source for this value; do not read the host copy of the
> session marker (see "Host-side path contract" in SPECIFICATION.md §4). It is
> never re-evaluated from the manifests, so it can lag a manifest that changed
> since; a consumer comparing the two should report that as *relaunch needed*,
> not as drift. What a `null` means is answered by `marker`, below.

> **`agent_wrappers`** (per sandbox, added additively in `2.9.0`, no
> `schema_version` bump). An object keyed by agent name; each value is
> `{feature, path}`, naming the feature whose `agent_wrapper` the agent's
> interactive pane ran through at the last launch, and that wrapper's container
> path. Read back from the session marker like `agent_args`, with the same
> **LAST LAUNCH** caveat and the same three states: `null` = cannot answer (no
> marker, or one from a sandy predating the field), `{}` = nothing was wrapped
> (including a headless, `--remote` or `--login` launch), populated = what ran.

> **`marker`** (per sandbox, added additively in `2.7.0`, #386, no
> `schema_version` bump). The one place a consumer learns **why a
> marker-derived field is `null`**. The marker-derived fields are `agents`,
> `image`, `agent_args`, `agent_args_composed`, `agent_wrappers`,
> `feature_entries` and `cross_session_inbound.pinned`.
>
> ```json
> "marker": {"state": "absent" | "present" | "unreadable",
>            "sandy_version": "<that launch's version>" | null,
>            "launched_at": "<UTC>" | null}
> ```
>
> Read a marker-derived `null` against `marker.state`:
>
> | `marker.state` | a marker-derived field is `null` because… | what fixes it |
> |---|---|---|
> | `absent` | the sandbox has not been launched, or was `--reset-sandbox`'d since | a launch |
> | `present` | the launch that wrote the marker used a sandy that **predates the field** | a relaunch on a sandy that has it |
> | `unreadable` | the marker exists but is not one sandy wrote in full (truncated, foreign, unreadable) | unknown; never either answer above |
>
> **The invariant that makes `present` safe to read that way: a current sandy
> never writes a marker-derived field as a deliberate `null`.** `agents` is
> always an array, and `image`, `agent_args`, `agent_args_composed`,
> `agent_wrappers` and `feature_entries` are always objects, even when empty. A case where nothing
> applies gets its own non-null encoding, as `cross_session_inbound.pinned`
> does for a sandbox that didn't launch claude. So a missing key can only mean
> an older writer. `run-tests.sh` §177(2) pins this by round-tripping the real
> marker writer through the real reader. Any new marker-derived field must
> keep the invariant. `sandy_version` and `launched_at` are that launch's own,
> for a consumer that reports lag.

> **`cross_session_inbound`** (per sandbox, added additively in `2.7.0`,
> #386, no `schema_version` bump). What sandy pinned for Claude Code's
> `crossSessionInbound`, and what the two files sandy writes say **now**.
> Every object here carries a `status`, so an unreadable file and a file
> without the key are never the same answer. A consumer must treat a
> `status` it doesn't recognise as "can't tell"; the vocabulary may grow.
>
> - **`pinned`**: what the **last launch** resolved, from its marker, as
>   `{value, source, status}`. `null` only under the `marker` rule above.
>   `status` is one of:
>   - `ok`: `value` is `accept`, `hold` or `refuse`, and `source` is `explicit`,
>     `feature:<name>` or `default`. A 2.4.x–2.5.x marker may say
>     `relay-legacy`; a pre-2.4.0 marker has no source, so `null`.
>   - `not_claude`: claude was not among the launched agents, so nothing is
>     pinned. The cross-session surface does not exist in that sandbox.
>   - `not_written`: claude was launched, but sandy refused both writes (a
>     symlinked or non-object settings file; see docs/DESIGN-NOTES.md
>     "Cross-session inbound").
>   - `unknown`: the marker's value is one sandy does not write, or a
>     pre-1.13.0 marker records a null value without the `agents` needed to
>     classify it.
> - **`user_settings`** is `<sandbox>/claude/settings.json`, the container's
>   `~/.claude/settings.json` (Claude Code userSettings). It is rw
>   in-container, so it can drift mid-session. **`workspace_settings`** is
>   `<workspace>/.claude/settings.local.json`, the tighten-only copy. Each is
>   `{value, status}`, read at query time with a real JSON parse (`node`,
>   else `jq`; never bash). `status` is one of:
>   - `ok`: `value` is the string that is there, including an unexpected
>     one. A non-string value is reported as its JSON text, as a string.
>   - `key_absent`: a JSON object without `crossSessionInbound`.
>   - `file_absent`: also covers a workspace that is gone.
>   - `not_object`: unparseable, truncated, or a JSON non-object. A torn
>     userSettings file (#400) reports this, never `key_absent`.
>   - `unreadable`: permission denied; no `node` or `jq` on the host; the
>     workspace path is unknown (no `WORKSPACE.json`); a symlink at the file
>     or at its `claude/` or `.claude/` directory (both locations are
>     writable by something sandy does not trust, so neither is followed); a
>     non-regular file (a FIFO would block the read forever); or a file over
>     1 MiB.
>   - `not_computed`: light mode, below.
>
>   `value` is non-null only for `ok`.
>
> **There is deliberately no `effective` value.** Which value Claude Code
> applies is **Claude Code's** rule, not sandy's. Sandy has measured it (see
> `docs/security/CROSS_SESSION_INBOUND.md`, last against Claude Code
> 2.1.283):
> - a workspace file can tighten (`hold`, `refuse`) but not loosen;
> - `accept` takes effect only from userSettings or `--settings`;
> - since 2.1.283, Claude Code's own **unset** default delivers.
>
> That rule has already changed once, and these two files are **not all of
> its inputs**: Claude Code also reads the committed workspace
> `.claude/settings.json` (tighten-only), and a `--settings` flag (last-wins,
> #393; a feature- or operator-supplied one appears in `agent_args`). A
> consumer that computes a verdict should say which inputs it covered.

> **`dockerfile_approvals`** (top-level, added additively in `2.7.0`, #296 —
> no `schema_version` bump; both modes). One entry per
> `$SANDY_HOME/approvals/dockerfile-<workspace_hash>.list`: the per-project
> `.sandy/Dockerfile` build approvals, the third launch gate's record, which
> `approvals` (the passive-privileged config keys only) never read. Each is
> `{workspace_hash, workspace_path_hint, context_sha256, approved_at}` —
> `workspace_hash` is the 16-char hash of the canonical workspace path (the
> one in the file name), `context_sha256` is the approved build-context hash
> **as stored**, reported verbatim; a consumer that recomputes the context
> hash can tell "approved, unchanged" from "changed since approval" without
> launching. `workspace_path_hint` and `approved_at` read `""` when the file
> lacks the line, exactly as in `approvals`. A separate array rather than a
> kind field on `approvals`, so that array's element shape is unchanged. `[]`
> (never `null`) when there are none. Revoking an approval is still `rm` of
> the file; this field only reports.

> **`orphan_networks`** (top-level, added additively in `1.1.0`, #26 — no
> `schema_version` bump). Integer count of `sandy_(sidecar|egress|net)_<pid>`
> networks that are reap-eligible right now: the owning `<pid>` is dead (or
> non-numeric) **and** no container is attached — the exact gate
> `_sandy_reap_orphan_networks` already applies, so a live session's network,
> and a container-still-attached network (including a D9 reboot-resurrected
> daemon container whose supervisor pid is gone), are never counted. `null`
> when `docker_reachable` is `false` (matches the `running_containers: null`
> convention). Present identically in both `--print-state` and `--print-state
> light`. A UI can call `--prune-orphans` and then re-read this field to
> confirm the count dropped.

> **`dangling_images` / `orphaned_containers`** (top-level, added additively in
> `1.3.0`, #36 — no `schema_version` bump; powers `sandy --gc`). **FULL MODE
> ONLY** — same reasoning as `image_stale`: both cost extra docker spawns
> (`dangling_images` a `docker images -f dangling=true -f label=sandy.managed=1`
> call; `orphaned_containers` a `docker ps -a` plus a bounded `docker exec …
> tmux has-session` probe per running daemon-labeled container), so `--print-
> state light` always reports both as `null` — even when real orphans exist —
> to stay within its two-spawn poll-friendly budget. `dangling_images` is the
> count of `<none>:<none>` images carrying the `sandy.managed=1` build label
> (§1 of the #36 provenance-label change); `orphaned_containers` is the count
> of `sandy-*`/`sandy-proxy-*` containers `sandy --gc`'s container-liveness
> predicate would reap (the same D6/D9 "truth only with a live inner tmux
> session" rule daemon mode uses — a running daemon-labeled container with a
> live session is never counted, regardless of `sandy.daemon_pid` liveness).
> A container is counted whatever its image's current tag (2.13.1, #679); no
> field or `schema_version` change.
> Both are `null` when `docker_reachable` is `false`. A UI can call `sandy --gc
> --yes` and then re-read these fields to confirm the counts dropped.

> **`proxy_image_created`** (top-level, added additively in `1.4.0`, HF-incident
> Issue 3 — no `schema_version` bump). **FULL MODE ONLY** (one extra `docker
> image inspect -f '{{.Created}}' sandy-proxy`, over the light-mode two-spawn
> budget), so `--print-state light` always reports it `null`. It's the RFC 3339
> build timestamp of the local `sandy-proxy` image, or `null` if the image
> doesn't exist or `docker_reachable` is `false`. Surfaces proxy staleness for
> `sandy-ui` and the user — the proxy now auto-rebuilds ~monthly (a freshness
> epoch in `Dockerfile.proxy` + `--pull`, so the golang base + Go stdlib get
> security fixes between sandy releases), and this date makes that visible.

> **`proxy_image_src` / `proxy_image_epoch`** (top-level, added additively in
> `2.7.0`, #299 — no `schema_version` bump). **FULL MODE ONLY**, read in the
> same `docker image inspect` as `proxy_image_created` (so the full-mode spawn
> count does not move); light mode and `docker_reachable: false` report both
> `null`, keys present. They are the `sandy.proxy_src` and
> `sandy.proxy_epoch` labels the proxy build stamps on the `sandy-proxy`
> image, from the same two identities the generated `Dockerfile.proxy` records
> as comments: `proxy_image_src` is `"sha256:<content hash of proxy/>"` when
> the image was built from a checkout's `proxy/` source, or
> `"git:<ref>"` when it was built by the clone path (installed single-file
> copies, `SANDY_PROXY_REF`, CI); `proxy_image_epoch` is the monthly
> freshness epoch, `"YYYY-MM"`. Each is `null` when the image does not exist
> **or predates the labels** — an image is relabelled only when it is
> rebuilt, which the monthly epoch guarantees within a month. Treat the
> values as opaque identities to compare, not to parse beyond the prefix.
> The labels are inherited by every sidecar container created from the
> image. Sandy itself compares them only at **launch** (2.7.0, #299): a proxy
> image whose labels are missing or differ from what that launch computed is
> warned about (never refused) before the sidecar starts -- see
> SPECIFICATION.md "Proxy identity labels". `--print-state` does no comparison;
> a consumer that wants one compares these values itself.

> **Light mode — `sandy --print-state light`.** A second positional arg selects
> a cheap variant for pollers: its steady-state budget is **exactly two** docker
> invocations (vs. ~nine) by (a) skipping `installed_images` — the key stays
> present as `[]` — and (b) deriving `docker_reachable`/`running_containers`
> from a single `docker ps` (its exit status is the reachability signal)
> instead of the `docker info` gates; the second invocation is the `docker
> network ls` behind `orphan_networks` (added in `1.1.0`, #26 — light mode was
> exactly one invocation before that). Two bounded extras apply only when the
> corresponding state exists: one `docker exec … tmux display` per **daemon**
> container (for `attached_clients`, #17) and one `docker network inspect` per
> dead-owner orphan **candidate** (#26) — both zero on a host with no daemon
> sessions and no orphans. Non-docker fields (`sandboxes`, `approvals`,
> `workspace_path`, locks) are **not all** identical to full mode as of
> `1.8.0`: `size_bytes` (#176, above) is the first non-docker field to
> diverge between the two modes — it is always `null` in light mode, because
> the `du` walk it requires costs the same class of latency the light-mode
> budget exists to avoid, even though computing it needs no docker spawn at
> all. (Since 2.9.0 full mode also reports it `null` unless `--sizes` is
> given, so the two modes agree on it by default; `light --sizes` is a usage
> error.) `cross_session_inbound`'s two file objects (2.7.0, #386) are the
> second: each needs a JSON parse per file, so light mode reports them as
> `{"value": null, "status": "not_computed"}`. `pinned` and `marker` come from
> the marker with no parse and are identical in both modes. `running_containers[].activity`
> (2.14.0, #685) is the opposite case: it needs a JSON parse too, but light mode
> *does* compute it, because a poller wants it. It costs no docker call; one
> parser process per call (bounded, see `activity`), only when a running container carries
> a launch label (see `activity`). `running_containers[].container_workspace_path`
> (2.14.0, #689) is identical in both modes, costs no process and needs no `node`. Every other
> non-docker field is still identical between modes. The
> arg is **forward-compatible**: any value other than `light` (including
> none, and an older sandy that ignored `$2`) yields full mode, so a
> consumer may pass `light` unconditionally. No `schema_version` bump — the
> shape is unchanged.

### `--validate-config`

Takes a path to a `.sandy/config`-style file. Real output (paths and the path hash replaced) for a workspace file holding `SANDY_SKIP_PERMISSIONS=false`, `SANDY_SSH=agent`, `FOO_BAR=1`, `SANDY_CPUS=banana` and `SANDY_MODEL=claude-opus-5`:

```json
{
  "schema_version": 4,
  "path": "/Users/drapp/dev/foo/zork/.sandy/config",
  "source_tier": "passive",
  "errors": [],
  "warnings": [
    {"key": "SANDY_SKIP_PERMISSIONS", "message": "weakens isolation / privileged key set from workspace — requires explicit approval", "severity": "warning"},
    {"key": "SANDY_SSH", "message": "weakens isolation / privileged key set from workspace — requires explicit approval", "severity": "warning"}
  ],
  "unknown_keys": ["FOO_BAR"],
  "privileged_keys_requiring_approval": ["SANDY_SKIP_PERMISSIONS", "SANDY_SSH"],
  "approval_status": "pending",
  "approval_file_path": "/Users/drapp/.sandy/approvals/passive-<16 hex of the workspace path hash>.list"
}
```

`source_tier` is `privileged` for exactly `$SANDY_HOME/config` and `$SANDY_HOME/.secrets`, and `passive` for any other path (including any other file under `$SANDY_HOME/`) (the tier the loader would give the file), never a source name such as `workspace`. Values are **not** type-checked: `SANDY_CPUS=banana` above produces no error or warning. The checks are key names (unknown keys) and the approval tier (privileged keys, and passive keys whose value is gated). A launch decides *unknown* the same way (the same helper) and warns for the subset of those keys that start with `SANDY_` or are within two edits of a sandy key, and not for a name a `SANDY_EXTRA_ENV` list names; this output does not change.

Exit code: `0` whenever the file exists, whatever the warnings; `1` when it does not (with a JSON body whose `errors[]` names the missing file) and on a usage error (no PATH, see "Stream contract").

### `--print-version` (1.7.0, #159)

```json
{"schema_version":4,"version":"2.4.0-dev","commit":"d89aaba","full_version":"2.4.0-dev-d89aaba"}
```

The standalone, minimal-payload version probe. It exists to unblock a consumer (`sandy-ui`) that needs to know sandy's version *before* it can safely call `--print-schema` — keying a schema cache off `--print-schema`'s own `sandy.version` field is chicken-and-egg, since that field is inside the payload being cached.

- **`commit`** is `""`, not JSON `null`, when no commit hash is known (e.g. a curl-installed sandy with no `SANDY_COMMIT` baked in, running outside a git checkout) — this matches `--print-schema`'s existing `sandy.commit` convention exactly. Both fields are computed by the same `_sandy_commit_hash()` helper so the two surfaces cannot drift apart.
- **`full_version`** is `version` alone when `commit` is `""`, else `version + "-" + commit`.
- **Cache-keying guidance: key on `full_version`, never on the first dotted-numeric token of `version` (or of `--version`'s output).** `version` is `SANDY_VERSION` verbatim — on the `1.x-dev`/`-rcN` channel this stays e.g. `"1.7.0-dev"` across every commit until the numbered release ships, so a cache keyed on it (or on a regex that strips the suffix down to `1.7.0`) never invalidates across exactly the upgrades a dev-channel consumer makes. `full_version` changes on every commit, so it is the only field that actually behaves like a cache key.
- **Feature-gating guidance: a stripped version is NOT evidence that a feature exists.** This is the same regex as the cache-keying bullet above with a worse consequence, and it is stated separately because reading that bullet does not prevent it. `X.Y.Z-dev` and `X.Y.Z-rcN` compare **equal** to `X.Y.Z` under any `(\d+)\.(\d+)\.(\d+)` match — and under sandy's own `_ver_lt`, which opens `local a="${1%%-*}" b="${2%%-*}"`. So a consumer gating "refuse below `X.Y.Z`" is satisfied by **every build on the `X.Y.Z-dev` line**, including every commit that predates the feature being gated on. The failure is not a stale cache; it is proceeding against a sandy that cannot do the thing, with no error.

  **Probe the capability, not the number**, wherever the capability is observable — and for this surface it always is. A config key is in `--print-schema`'s `config.privileged_keys` / `config.passive_keys` iff sandy supports it; a `sandboxes[]` field is emitted by `--print-state` iff sandy emits it. Both are one JSON read on a fast path that needs no Docker and no workspace, and both test the thing the consumer actually depends on. Keep a version floor if you want one, but do not let it stand in for a capability check.

- **Pre-1.7.0 forwarding hazard.** `--print-version` did not exist before 1.7.0, and sandy's main parser forwards any flag it does not recognize straight through to the wrapped agent instead of erroring — so calling `--print-version` against an older sandy does not fail fast, it silently attempts a full container launch. Probe with `--version` first: its stdout is **exactly** `sandy <full_version>`, byte-for-byte, guaranteed on every sandy old and new and pinned by `run-tests.sh` §93(2)/§93(5).

  **Match the full string; do not parse a numeric triple out of it.** Doing so walks straight into the bullet above: on a `1.7.0-dev` build that predates `--print-version`, a stripped version reads `1.7.0`, a `>= 1.7.0` gate passes, and the call then forwards to the agent and attempts the container launch this bullet exists to prevent. Treat any `-dev`/`-rcN` suffix as **not** the released version. That is conservative in the right direction: a false negative costs one redundant `--version` call, a false positive costs an unintended container launch.

No exit-code surprises: always `0` (see the stream contract above — this flag carries the same guarantee as `--print-schema`/`--print-state`).

### `--approvals [--workspace PATH]` (2.7.0, #296)

What each **launch approval gate** would decide for one workspace, without granting anything. It exists for the client that cannot answer a prompt — CI, cron, a UI with no pty — which otherwise gets a *silently weaker* session: privileged workspace keys dropped (said only in the daemon log), the `.sandy/Dockerfile` not built (the base image runs and `--start` still exits `0`). Only the symlink gate fails loudly. **Read-only by decision**: there is no `--approve`; granting stays an interactive act (a terminal launch, or the `--start` pre-pass on a tty) or the env-only `SANDY_AUTO_APPROVE_PRIVILEGED`.

```json
{
  "schema_version": 4,
  "workspace": "/Users/drapp/dev/foo/zork",
  "sandbox_name": "zork-a1b2c3d4",
  "complete": true,
  "error": null,
  "unresolved": ["dockerfile"],
  "gates": [
    {"gate": "passive_privileged", "status": "approved", "hash": "9e0f…", "approval_file": "/Users/drapp/.sandy/approvals/passive-abc123….list",
     "approved_by": "approval_file", "approved_at": "2026-04-15T10:00:00Z", "if_unanswered": "keys_dropped",
     "keys": ["ANTHROPIC_API_KEY", "SANDY_SSH"], "sources": [".sandy/.secrets", ".sandy/config"]},
    {"gate": "symlinks", "status": "not_applicable", "hash": null, "approval_file": "/Users/drapp/.sandy/sandboxes/zork-a1b2c3d4/.sandy-approved-symlinks.list",
     "approved_by": null, "approved_at": null, "if_unanswered": "launch_refused", "symlinks": [], "new": [],
     "gitdir": {"status": "not_applicable", "relationship": "none", "target": null,
                "approval_file": "/Users/drapp/.sandy/sandboxes/zork-a1b2c3d4/.sandy-approved-gitdir", "approved_at": null}},
    {"gate": "dockerfile", "status": "changed", "hash": "51c2…", "approval_file": "/Users/drapp/.sandy/approvals/dockerfile-abc123….list",
     "approved_by": null, "approved_at": "2026-04-16T09:30:00Z", "if_unanswered": "base_image",
     "dockerfile": "/Users/drapp/dev/foo/zork/.sandy/Dockerfile", "context_files": ["Dockerfile", "setup.sh"], "session_created": false}
  ]
}
```

**Judged by the launch's own code, not re-derived.** The handler re-execs sandy as the `SANDY_APPROVE_ONLY` pre-pass (SPECIFICATION.md Appendix E.1a) in a report mode where each gate records its verdict instead of prompting. That matters for the key gate, which `--validate-config` cannot answer for a workspace: it judges one *file*, while a launch hashes the **combined** `.sandy/config` + `.sandy/.secrets` set and skips every key the **environment** already sets. So the report reflects the environment `--approvals` itself runs in — run it with the environment the launch will have.

- **`gates`** — always exactly three, in this order. `status` is one of:
  - `approved` — the launch proceeds with it; `approved_by` says why: `approval_file` (the stored hash matches) or `auto_approve` (`SANDY_AUTO_APPROVE_PRIVILEGED=1` in this environment — the key and Dockerfile gates only; the symlink gate never honours it).
  - `pending` — no approval on record. A terminal launch would ask; one without a terminal applies `if_unanswered`.
  - `changed` — an approval exists for **different content** (a key value, or any build-context file, changed since; for `symlinks`, 2.12.0, a `.git` file now naming another directory than the one approved). Same consequence as `pending`; `approved_at` is the date of the approval that no longer matches.
  - `refused` — symlinks only: an escape **not** in the approved list, or (2.12.0) a `.git` file naming a directory that is not a git directory or lies in `$SANDY_HOME`. The launch hard-errors on it and no prompt can answer it (by design — see "Persistent symlink approval"); `new` names the entries.
  - `not_applicable` — the workspace asks for nothing this gate governs.
- **`if_unanswered`** — what a launch that cannot ask does: `keys_dropped` (the session runs without them), `launch_refused` (exit `1`; `--start` exit `6`), `base_image` (the agent image runs instead of the project image).
- **`hash`** — what the approval is keyed on, exactly as the writer stores it as the approval file's first line: the key set's hash (it encodes the values, as the stored one does), the build-context hash (`_sandy_context_hash`), and for symlinks the sha256 of the sorted `link -> target` list. `null` when not applicable.
- **Gate-specific members.** `passive_privileged`: `keys` (NAMES only — values are credentials and never appear) and `sources` (workspace-relative). `symlinks`: `symlinks` and `new`, in the approved list's own `link -> target` form, and (added additively in 2.12.0, #598) `gitdir`, the verdict on the git directory a workspace `.git` FILE names (SPECIFICATION.md E.8): `status` (`not_applicable`, `approved`, `pending`, `changed` — approved for another directory — or `refused`), `relationship` (`none` — no `.git` file naming one; `inside_workspace`; `via_link` — spelled inside the workspace but lying outside it through a link there, which the links' half of this gate judges, so the gitdir `status` stays `not_applicable`; `submodule` — recognized, mounted with no prompt; `linked_worktree` — (2.12.0, #582) recognized, the workspace is a linked worktree of that repository, whose common dir `target` is and which is mounted with no prompt; `foreign_worktree` — (2.12.0) a linked-worktree admin dir that names another worktree, refused; `unrecognized` — outside the workspace, needs the one-time approval; `not_a_git_directory`, `sandy_state` — `$SANDY_HOME`, in it or holding it — and `home_directory` — `$HOME` or holding it — all refused), `target` (the physical directory for `via_link` and outside the workspace, as spelled for `inside_workspace` and `not_a_git_directory`, `null` with `none`), `approval_file` (`<sandbox>/.sandy-approved-gitdir`) and `approved_at` (the date the approval on record was given, or `null`). The gate's own `status` is the more severe of the links' verdict and this one (`refused` > `changed` > `pending` > `approved` > `not_applicable`): both refuse a launch that cannot ask, and `SANDY_AUTO_APPROVE_PRIVILEGED` answers neither. The gitdir verdict rides on this gate rather than being a fourth, so `gates` keeps its three entries. A `refused` (or `pending`, `changed`) that comes from the gitdir verdict alone has `symlinks: []` and `new: []`; the gitdir's own record is the `approval_file` in the `gitdir` member, while the gate's top-level `approval_file` stays the symlinks list, and `hash` stays the symlinks list's hash (`null` with no links). `dockerfile`: `dockerfile` (path), `context_files` (what the approval covers and the build is sent; contents not reported), and `session_created` (bool: a sandy session created this `.sandy/` — #295's flag, which the next approval prompt leads with; the report reads it and never clears it).
- **`unresolved`** — the gates whose status is `pending`, `changed` or `refused`. `[]` means an unattended launch gets everything this workspace asks for.
- **`complete: false`** — no report: a bad argument, a missing workspace, or the launch path stopped **before reaching the gates** (an invalid config value, a removed key such as `SANDY_RELAY`). `error` says which; `gates` is then `[]` or partial and must not be read as a verdict. Run `sandy` in the workspace to see the launch's own message.

**Exit codes.** `0` — complete, nothing unresolved. `2` — complete, something unresolved. `1` — no report (`complete: false`). `1` keeps the meaning it has for `--validate-config` ("could not evaluate"); `2` is used by no other introspection flag, so a caller can gate on it (`sandy --approvals || …`) and still tell "would be weaker" from "could not tell". Unlike `--validate-config`, whose `approval_status: "pending"` exits `0`, this flag's whole purpose is that verdict, so it is in the exit code.

**Stream contract and side effects.** The same guarantee as the four flags above — exactly one JSON document on stdout, 0 bytes of stderr, in every case including the error ones (the child's own `[sandy]` output is discarded). It writes **nothing**: no approval file, no sandbox directory (the ordinary pre-pass's `mkdir -p "$SANDBOX_DIR"` is skipped), no generated build files, not even the symlink gate's per-launch refresh of its approved list. It needs **no Docker**: the report mode skips the Docker preflight and the network reapers. (The two empty bind-mount fixtures every sandy invocation creates at the top of `$SANDY_HOME` are the only exception, as for every other flag.) Guarded by `test/run-tests.sh` §183, which grants the "approved" fixture through the real pre-pass on a pty and asserts the report's hashes equal the stored ones.

### `--accounts [--json] [--workspace PATH]` (2.8.0; per agent since 2.9.0)

Which account each agent in each sandbox is signed in to. Filesystem only (no Docker, no config load). A human-readable table by default; `--json` emits one document:

```json
{"schema_version":4,"sandy_home":"/Users/you/.sandy","sandboxes":[
  {"sandbox":"web-1a2b3c4d","workspace_path":"/Users/you/dev/web","session":"running",
   "cred_mode":"full","launched_at":"2026-10-02T00:00:00Z",
   "account":{"email":"you@example.com","organization_name":"Example","organization_type":"claude_max",
              "organization_role":"admin","billing_type":"stripe_subscription","seat_tier":null,
              "rate_limit_tier":"default_claude_max_20x","recorded_at":"2026-10-01T10:00:00.000Z"},
   "plan":"Max 20x","account_file":"claude/.claude.json","problem":null,
   "agents":["claude","codex"],
   "accounts":{
     "claude":{"credential":"full","email":"you@example.com","organization_name":"Example","plan":"Max 20x",
               "recorded_at":"2026-10-01T10:00:00.000Z","last_login_record":null,
               "credential_fingerprint":null,"credential_label":null,"credential_since":null,
               "source":"claude/.claude.json","problem":null},
     "codex":{"credential":"chatgpt","email":"you@example.com","organization_name":null,"plan":"Pro",
              "recorded_at":"2026-10-10T01:02:03Z","last_login_record":null,
              "credential_fingerprint":null,"credential_label":null,"credential_since":null,
              "source":"codex/auth.json","problem":null}}}]}
```

- **`agents`** and **`accounts`** (2.9.0, additive) cover every agent, not only Claude Code. `agents` is the marker's resolved list from the last launch, or `null` when the marker predates it; then `accounts` holds `claude` plus `codex`/`gemini` when their account file exists. `accounts` has one key per agent, in `agents` order, each an object of the same eleven fields (`credential`, `email`, `organization_name`, `plan`, `recorded_at`, `last_login_record`, `credential_fingerprint`, `credential_label`, `credential_since`, `source`, `problem`) or `null` when nothing is recorded (grok and opencode today):
  - `credential`: for claude the marker's `cred_mode`; for codex `chatgpt`, `api-key`, or `auth_mode` verbatim; for gemini `null`.
  - `email`, `plan`, `organization_name`: codex reads the `email` and `chatgpt_plan_type` claims of the ID token in `codex/auth.json` (no token is ever printed); gemini reads `active` from `gemini/google_accounts.json`.
  - `recorded_at`: ISO-8601. Claude Code now records `profileFetchedAt` as epoch milliseconds; since 2.9.0 that is converted here and in `account.recorded_at`, which earlier printed the raw number.
  - `credential_fingerprint`, `credential_label`, `credential_since`: for a credential that names no account of its own (a long-lived `CLAUDE_CODE_OAUTH_TOKEN`, an `ANTHROPIC_API_KEY`, codex's `OPENAI_API_KEY`), the marker's `credentials.<agent>`: the first 8 hex digits of its sha256, the operator's name for it from `$SANDY_HOME/credential-labels` (`<fingerprint> <label>` per line, `#` comments; the label is the rest of the line, trimmed, printable characters only, at most 40 characters; the fingerprint's hex may be either case; a line that does not parse is skipped and named on stderr in table mode, never in `--json`), and when sandy saw it start. `null` otherwise. When the marker says codex ran on an API key, `credential` is `api-key` and the email and plan from the sandbox's `auth.json` are not reported, since that file was not what codex used.
  - **A long-lived token or an API key names no account.** When the marker's `cred_mode` is `oauth-token` or `api-key`, `accounts.claude` reports `email`, `organization_name`, `plan` and `recorded_at` as `null`, and the credential is identified by `credential_fingerprint`/`credential_label` alone. Anthropic will not name the account for such a token: measured 2026-10-13, `GET /api/oauth/profile` with a `claude setup-token` token is refused with `permission_error` "OAuth token does not meet scope requirement any_of(user:profile, user:office)" (`oauth_scope_insufficient`). Claude Code cannot refresh `oauthAccount` with it either, so the record in `.claude.json` is whatever an earlier account login wrote, which after a switch to another account's token is the wrong account. That record is kept as `last_login_record` (`{email, organization_name, plan, recorded_at, source}`), `null` for every other row.
  - `source`, `problem`: as `account_file` and `problem` below, per agent.
- **`github`** (2.9.0, additive), per sandbox: `{account, reason}` from the marker's `github`, the gh account sandy made active at the last launch and why (`SANDY_GH_ACCOUNT`, `only account`, `owns origin`, `can push to <owner>/<repo>`, `host active account`). `null` when the marker records none (no gh accounts on the host, or a marker written before the field). The table shows `account` in its GITHUB column, on each sandbox's first row.
- The top-level `cred_mode`, `account`, `plan`, `account_file` and `problem` stay Claude Code's, unchanged, whether or not the last launch ran claude. Note that for a token or key `account` is that earlier login's record (2.8.0 behaviour, kept for compatibility); read `accounts.claude` for what the launch used.

- **`account`** is copied from the `oauthAccount` block Claude Code writes into the sandbox's `.claude.json` (`claude/.claude.json`, or the pre-2.7 sibling, reported as `account_file: "legacy"`), or `null` when there is none. It is what Claude Code **last recorded**, at `recorded_at`, not a live query. The credential is read from the host at every launch, so a host re-login appears only after the next session runs.
- **`plan`** is derived for display: `organization_type` without its `claude_` prefix and capitalized, plus the `NNx` suffix of `rate_limit_tier` and the `seat_tier` in parentheses when present. Read the raw fields when you need to branch on them.
- **`cred_mode`** comes from the sandbox's session marker: what the last launch put in the container. With `api-key` or `none`, the recorded account is not what billed.
- **`session`** is `running` when a live process holds the workspace lock, otherwise `stopped`, by the same predicate `--print-state` uses.
- **`problem`** is `"symlink"` when `claude/` or `claude/.claude.json` is a symlink (never followed: it was planted from inside a session), `"unreadable"` when the file is not JSON, else `null`.
- Contains personal data (email). Errors (an unknown argument, a missing workspace, no jq or node) go to stderr with exit `1`; success is exit `0`, including an empty sandbox list.

### `--update-sessions --json` (2.16.0, #729)

`sandy --update-sessions [--dry-run] [--yes] [--idle-for MIN] [--rebuild] [--workspace PATH] --json` refreshes the images of every daemon session on the host (once per recorded agent set) and prints **one JSON document on stdout, and nothing else**; the plan table, progress lines, warnings and the summary go to stderr and are not a contract.

```json
{"schema_version":4,"results":[
 {"image":"sandy-base","sessions":[{"session":"web-1a2b3c4d","workspace":"/home/u/a"},{"session":"api-5e6f7a8b","workspace":"/home/u/b"}],"result":"current","reason":"up to date"},
 {"image":"sandy-claude-code","sessions":[{"session":"api-5e6f7a8b","workspace":"/home/u/b"},{"session":"web-1a2b3c4d","workspace":"/home/u/a"}],"result":"built","reason":"rebuilt for claude@2.1.300"},
 {"image":"sandy-codex","sessions":[{"session":"cli-9c0d1e2f","workspace":"/home/u/c"}],"result":"failed","reason":"build failed (docker build exit 17) and no previous image exists"},
 {"image":"sandy-claude-code","sessions":[{"session":"old-3a4b5c6d","workspace":"/home/u/gone"}],"result":"skipped","reason":"workspace missing"}]}
```

(shown wrapped; emitted as one line.) Keys appear in that order.

- **`image`**: `sandy-base`, `sandy-proxy` (only when a group ran the egress-proxy build phase), or an agent image (`sandy-claude-code`, `sandy-gemini-cli`, `sandy-codex`, `sandy-opencode`, `sandy-grok`, `sandy-mirror`, `sandy-antigravity`, `sandy-full`); `null` when it is unknown (a session with no recorded agent selection whose refresh did not get as far as naming one, or a skipped session with none recorded): `null` means unknown, never "not applicable". **The same image can appear in more than one entry** (for example `built` and `skipped`): never key `results` on `image` alone.
- **`sessions`**: an array of `{"session": <the sandy.session name>, "workspace": <the workspace path, or null when unknown>}`, exactly those two keys in that order, sorted by `session`. A session with no recorded name appears under the first 12 characters of its container id. For `sandy-base`, every session of each group that reported it; for `sandy-proxy`, the sessions with an egress sidecar; for an agent image, the sessions that run it.
- **`result`**, a closed list: `built` (this run built the image, or another sandy built it while this one waited); `current` (nothing to build); `held_back` (an optional rebuild did not happen or failed and the existing image was kept: the failed-rebuild backoff, a failed rebuild with an image in place, build resources unreachable with an image in place); `failed` (a required build failed: no image to fall back to, the build lock's wait ran out, a base or proxy build failed, or the child died); `skipped` (the session was left out of the refresh: its workspace is missing, `reason` `workspace missing`, or sandy now refuses it, `workspace refused (#636)`; its entry carries the image its recorded agent set maps to, and entries with the same image and reason share one). A consumer must treat an unknown `result` as `failed`-or-worse for display and not branch on it.
- **`reason`**: a non-empty string of printable ASCII for a person; **its wording is not a contract.**
- **`results: []`** when no daemon session is in scope.
- **Exit status** (with or without `--json`): `1` when any required build failed, on every path after the build pass (a dry run, nothing to restart, a declined prompt, a refusal off a terminal without `--yes`, restarts); also `1` when a restart (`--stop` + `--start`) failed. `0` otherwise: a `held_back` or `skipped` entry does not change it. A failure before the dispatcher starts (an argument error, no reachable Docker) prints no document and exits non-zero, as every command does.
- **Stream rule**: under `--json` stdout is exactly one line, the document, written last; every other line is on stderr.
- **Restart**: a stale session is restarted with `--start --agent <its recorded agent set>`; a session that recorded none is restarted with its workspace config's agent.

### `--restart --json` (2.16.0, #730)

`sandy --restart [--workspace PATH] --json` restarts one daemon session with the agent selection it recorded at launch (the order of work is in SPECIFICATION.md, section 1) and prints **one JSON document on stdout, and nothing else**. With or without `--json`, every text line is on stderr, and the last stderr line is `restart: <reason>`.

```json
{"schema_version":4,"results":[{"session":"web-1a2b3c4d","workspace":"/home/u/web","result":"restarted","reason":"restarted"}]}
```

(emitted as one line.) Keys appear in that order; `results` has exactly one element.

- **`session`**: the container's `sandy.session` label; with no container, or an empty label, the sandbox name sandy computes for the workspace; `null` only when the workspace does not exist and no container names it (unknown).
- **`workspace`**: the canonical workspace path, or the argument as given (printable ASCII) when the directory is gone. Never `null`.
- **`result`**, a closed list: `restarted`, `no_session` (no daemon container for the workspace), `refused` (a check before the stop failed; the session is still running), `failed` (`--stop` or `--start` exited non-zero). A consumer must treat an unknown `result` as `failed`-or-worse.
- **`reason`**: the final stderr line without its `restart: ` prefix; non-empty printable ASCII for a person; **its wording is not a contract.**
- **Exit status**: `0` `restarted`; `4` `no_session`; `6` `refused`; for `failed`, the exit status of the `--stop` or `--start` that failed (`--start`'s `1`, `6`, `7`, `8`, `9` as in "Daemon exit codes"). A failure before the command starts (an argument error, no reachable Docker) prints no document and no `restart:` line, and exits `1`.
- **Stream rule**: under `--json` stdout is exactly one line, written last; without it stdout is empty.
- **No busy check**: sandy does not ask whether the agent is working, and a stop loses whatever lives outside the bind mounts; a caller asks the agent to save first.

### `--stop-all --json` (2.16.0, #731)

`sandy --stop-all --yes --json` stops every daemon session and prints **one JSON document on stdout, and nothing else**; every other line is on stderr. Without `--json`, text stays on stdout.

```json
{"schema_version":4,"results":[{"session":"web-1a2b3c4d","workspace":"/home/u/web","result":"stopped","reason":"stopped"},{"session":"api-5e6f7a8b","workspace":"/home/u/api","result":"failed","reason":"stop failed (exit 5)"}]}
```

(emitted as one line.) Keys appear in that order; `results` has one element per session the run tried to stop, in stop order, and is `[]` when there was none or the prompt was declined.

- **`session`**: the container's `sandy.session` label; when empty, the first 12 characters of the container id; `null` when both are empty (unknown).
- **`workspace`**: the container's `sandy.workspace_path` label. Never `null`.
- **`result`**, a closed list: `stopped` (`--stop` exited `0`), `failed` (any other exit). A consumer must treat an unknown `result` as `failed`-or-worse.
- **`reason`**: `stopped`, or `stop failed (exit N)`; printable ASCII for a person; **its wording is not a contract.**
- **Exit status**: `0` when every session stopped, none was found, or the prompt was declined; `1` when any stop failed. `--json` with `--dry-run` is refused (exit `1`, no document), as is a run off a terminal without `--yes`, an argument error, or no reachable Docker.
- **The record**: the run also keeps `$SANDY_HOME/stopped-sessions`, which is private to sandy and **not** part of this contract.
- **No busy check**: sandy does not ask whether an agent is working, and a stop loses whatever lives outside the bind mounts.

### `--restore-sessions --json` (2.16.0, #732)

`sandy --restore-sessions [--dry-run] [--yes] --json` starts the sessions `$SANDY_HOME/stopped-sessions` records again and takes over every daemon container without a live supervisor (the order of work is in SPECIFICATION.md, section 1). It prints **one JSON document on stdout, and nothing else**; every other line is on stderr, with or without `--json`.

```json
{"schema_version":4,"results":[{"session":"web-1a2b3c4d","workspace":"/home/u/web","result":"restored","reason":"restored"},{"session":"api-5e6f7a8b","workspace":"/home/u/api","result":"taken_over","reason":"taken over"},{"session":"old-3a4b5c6d","workspace":"/home/u/old","result":"skipped","reason":"workspace missing"}]}
```

(emitted as one line.) The envelope is the one of `--restart --json` and `--stop-all --json`; each element has the keys `session`, `workspace`, `result`, `reason`, in that order. `results` has one element per session, in processing order: the record's sessions in record order, then the unsupervised containers the record does not name, sorted by session label (byte order); it is `[]` when there was nothing to do or the prompt was declined (the `failed` objects of an unreadable record, below, are kept).

- **`session`**: for a recorded session, its name in the record; when the record has `-`, the sandbox name sandy computes for the workspace, or `null` when the workspace directory does not exist. For a container, its `sandy.session` label, else the first 12 characters of its id. `null` means unknown.
- **`workspace`**: the record's workspace, or the container's `sandy.workspace_path` label. `null` only for the `failed` result of an unreadable record.
- **`result`**, a closed list: `restored` (started again), `taken_over` (an unsupervised container was restarted), `already_running` (a recorded session whose container has a live supervisor), `skipped` (sandy decided not to act, before acting: workspace missing or refused, a required image build failed, approvals pending or not checkable, or a take-over that `--restart` refused, whose container is still running without its supervisor), `failed` (a start or a restart failed, a container ended before it could be taken over, or the record could not be read). A consumer must treat an unknown `result` as `failed`-or-worse.
- **The record**: an unreadable `stopped-sessions` (a link, not a regular file, not readable, or a first line other than `# sandy stopped-sessions v1`) gives one `{"session":null,"workspace":null,"result":"failed","reason":"stopped-sessions could not be read: <cause>"}` and no recorded session is restored; a malformed line gives `{"session":null,"workspace":null,"result":"failed","reason":"unreadable record line N"}` and the readable lines still run. These objects come first. Unsupervised containers are taken over either way.
- **`reason`**: printable ASCII for a person; **its wording is not a contract.**
- **`--dry-run --json`**: the same envelope, built from the plan, with nothing built, started, stopped or rewritten. `result` is then one of the **planned** values `restore`, `take_over`, `already_running`, `skip`. Three of them differ from the outcome values above, so those plans are never read as outcomes; `already_running` is spelled the same in both lists because it means the same thing in a plan and in a run (the container already has its supervisor, and the restore does nothing to it); an unreadable record is still a `failed` object. A consumer must treat an unknown `result` as `failed`-or-worse here too.
- **Exit status**: `0` when every session ended running (`restored`, `taken_over`, `already_running`), or there was nothing to do; `1` when any `skipped` or `failed` result is present. A declined prompt exits `0` with `results` `[]`, unless the record was unreadable or had a malformed line: those `failed` objects are kept and the exit is `1`. Under `--dry-run`, `0`, or `1` when a `failed` object is present. A refusal (an unknown argument, no reachable Docker, a run off a terminal without `--yes` that has a session to start or take over) prints no document and exits `1`.
- **Stream rule**: under `--json` stdout is exactly one line, written last; without it stdout is empty.
- **No busy check, no answered prompt**: sandy does not ask whether an agent is working (a take-over is a stop and loses whatever lives outside the bind mounts), and it never answers an approval: a pending one skips that session.
- **The record** is private to sandy and **not** part of this contract.

## In-container pane identity (stable, 2.4.0)

Not a flag on this list — it is read from live tmux state **inside** the container, not from a fast-path handler that runs before Docker, so `--print-state` (a host-side, no-container-required probe) cannot report it and never will. It is documented here anyway because, as of 2.4.0, it is a **published, stable contract** an in-container consumer may depend on: full rationale and the 4-agent mapping table live in SPECIFICATION.md's "Pane-identity contract" (section 12).

| Fact | Value |
|---|---|
| tmux session name | `sandy` (fixed, one window) |
| Pane identity source | The `@sandy_pane_agent` tmux **pane option** — set, by pane id, on every pane sandy creates, in both single-agent and multi-agent mode (2.4.0+). A pane without it was not created by sandy: a user split, or a pane an agent opened (e.g. an agent-teams teammate). Sandy before 2.4.0 set it in multi-agent mode only |
| Pane order | `SANDY_AGENT`, in-container, is in **spawn order** — the same order the session marker's `agents` field and `--print-state`'s `sandboxes[].agents` report |
| `pane_index` | **Not** spawn order in the 4-agent grid (the fourth split re-splits pane 0, and tmux inserts the new pane's index right after the one it split) — see SPECIFICATION.md for the exact mapping |

Reading identity from `pane_index`, a scrollback marker, or the pane title is unsupported and unreliable for the reasons in SPECIFICATION.md; read the pane option. **Not a security boundary**: a process inside the session can rewrite or clear the option, and the worst that buys it is stopping delivery within its own sandbox — it can never redirect delivery elsewhere. A property test pins the contract in `test/run-tests.sh` §171.

## Feature selection record: `selected.json` (stable, 2.17.0, #740)

Like the in-container pane identity, this is not a flag on this list. `$SANDY_HOME/features/<f>/selected.json` is a file sandy writes for a host tool that executes nothing (so it cannot run `--print-state`), and as of 2.17.0 it is a **published contract**. Its shape, members and the seven rules are in `SPECIFICATION.md` Appendix C.10; the parts a reader depends on:

- `schema` is `1`. It moves only for a change that is not additive. A reader need not read it.
- Members: `schema`, `note`, `selected[]` (`{slug, at}`), `not_selected[]` (`{slug, why, at}`) and, since 2.17.0, `removed[]` (`{slug, at}`).
- **Readers MUST ignore members they do not know**, at the top level and inside entries. A sandy older than 2.17.0 has no `removed`; one that has it always writes it, `[]` when empty.
- `removed[]` says `sandy --remove-sandbox` started removing that sandbox at `at` (UTC), and the feature's selection record or instance tree named it then. The entry is written before anything of the sandbox is deleted, kept 30 days, and one per slug (the latest removal).
- A slug in both `removed` and `selected` (or `not_selected`) is normal: a workspace recreated at the same path gets the same slug. Compare the two `at` values.
- The file carries no workspace path. Sandy alone writes it, atomically; `.selected/` and `.removed/` beside it are private.
- A selected sandbox's agent dimension is unknowable for a sandbox that is not running (see `sandboxes[].features` above): `selected.json` is last-launch data.

## Config field types

Every config key in `--print-schema` carries a `type` from this closed set, and (since 2.8.0) a `base_type` derived from it:

| `type` | `base_type` | meaning |
|---|---|---|
| `agent_combo` | `string` | an agent name, or a comma-separated list of 2 to 4 (`SANDY_AGENT`) |
| `bool` | `bool` | `0` or `1` |
| `enum` | `string` | one of the values in the key's `choices` |
| `int` | `int` | a whole number |
| `path` | `string` | a host filesystem path |
| `secret` | `string` | a credential; never echo it back |
| `string` | `string` | free text, constrained by `pattern` when one is given |

`cli_flags` entries use a separate `type`, `flag` or `string` (a flag that takes an argument).

**A new type is an additive change** and does not move `schema_version`. A consumer that meets a `type` it does not know must render it by its `base_type`: a text input for `string`, a toggle for `bool`, a number for `int`. That rule is why `base_type` exists. A consumer that switched on `type` alone with no default branch broke on the first `path` field it met.

### `--print-briefs --json [--workspace PATH]` (2.17.0, #744)

`sandy --print-briefs --json` prints what each agent says it is working on, read from the brief directory each sandbox mounts at `/opt/sandy/brief` (Appendix C.11 of `SPECIFICATION.md` is the format an agent writes and the full reader contract). Filesystem and node only: no Docker, no lock, no configuration. `--json` is required (without it: an error, exit 1, nothing on stdout). `--workspace PATH` (or `--workspace=PATH`) limits it to that workspace's sandbox.

```json
{"schema_version":4,"briefs":[{"sandbox":"web-1a2b3c4d","agent":"claude","session":"web-1a2b3c4d","updated_at":"2026-12-23T14:00:00Z","mtime":"2026-12-23T14:00:01Z","needs_you":"blocking","fields":{"goal":"...","needs_you_text":"...","done":"...","now":"...","next":"..."},"truncated":false},{"sandbox":"web-1a2b3c4d","agent":"codex","session":"web-1a2b3c4d","updated_at":null,"mtime":"2026-12-23T13:00:00Z","needs_you":null,"fields":{"goal":null,"needs_you_text":null,"done":null,"now":null,"next":null},"truncated":false,"reason":"not_json"}]}
```

| member | value |
|---|---|
| `sandbox` | the sandbox name (`sandboxes[].name` in `--print-state`) |
| `agent` | one of the names in `--print-schema`'s `agents[]` |
| `session` | the session the brief belongs to; today always equal to `sandbox` (one session per sandbox) |
| `updated_at` | the file's own `updated_at` when it is a UTC `YYYY-MM-DDTHH:MM:SSZ` string, else `null` |
| `mtime` | the file's modification time, UTC seconds; `null` when the file was never opened |
| `needs_you` | `"nothing"`, `"blocking"`, `"when_convenient"`, or `null` (unknown) |
| `fields` | `goal`, `needs_you_text`, `done`, `now`, `next`: each a string or `null` |
| `truncated` | `true` when any text was cut |
| `reason` | present only when the file could not be used (`link`, `not_regular_file`, `unreadable`, `too_large`, `not_json`, `not_object`, `unsupported_version`, `no_parser`, `reader_failed`); a consumer MUST accept a value it does not know |

Every text field is well-formed UTF-8 with no control characters, at most 300 bytes per field and 1000 per brief. The text is what the agent claims: display it, never act on it. Exit `0` on success (including `"briefs":[]`); `1` on a usage error (no `--json`, an unknown argument, `--workspace` without a value or naming no directory) or when `$SANDY_HOME/sandboxes` exists but cannot be listed, with one `[sandy] ERROR:` line on stderr and nothing on stdout. A sandbox whose `brief` is a link or not a directory is skipped with a `[sandy] WARN:` line on stderr. `--print-state` carries no agent-written text and is unchanged.

## Known consumers

Tools known to read sandy's machine-readable output. A consumer joins this list by opening an issue in rappdw/sandy that says what it reads. **The list is a courtesy, not a guarantee to every user:** sandy is public, and unlisted tools are not protected by anything here beyond the rules in "Schema versioning" below.

| consumer | reads | compares `schema_version` |
|---|---|---|
| [rappdw/sandy-ui](https://github.com/rappdw/sandy-ui) | `--print-schema` (config keys, `cli_flags`, agents, `schema_version`, `compatibility`); `--print-state light` (`sandboxes`, `running_containers` incl. `daemon`/`attached_clients`/`updated_at`, `orphan_networks`, `lock_held`/`lock_holder_alive`); `--print-version`; `--approvals`; the `--start`/`--attach`/`--stop` exit codes | Minimum supported sandy 2.6.0 / schema 4 (schemas 2–3 best effort). Newer schema within major 2: one-time warning per sandy version. sandy 2.0–2.5: warning. sandy 1.x or a new major: one-time error. None of these ever blocks a launch. |
| [rappdw/lore](https://github.com/rappdw/lore) | `--print-state` | reads known fields only |
| amap-deploy-sandy | `--print-state`, `--print-schema` (`manifest.*`), the session marker | by equality (3, 4) |

**Notice before a `schema_version` change (2.8.0 policy).** Any change to `schema_version`, at a major release included, first ships in a release candidate (`X.Y.Z-rc1`). When that rc is tagged, an issue is opened in each listed consumer's repo naming what changed. Within a major, a removal must also have been listed in README's `## Deprecated` table, as before. sandy-ui runs its parser and schema gate nightly against sandy's `main` and any rc, and reports a break as a rappdw/sandy issue (decision 4, 2026-10-05): the rc notice covers deliberate changes, the nightly run accidental ones.

## Schema versioning

- **`2.18.0` (#759):** additive, so `schema_version` stays `4`. `cli_flags` gains `--list` with `sub_options` `["--accounts", "--agent", "--long", "--orphans", "--running", "--sizes", "--usage", "--workspace"]`, and the `--workspace` description names it. `--list` prints a table for people; its layout is not a contract, and a script reads `--print-state` or `--accounts --json`. `--accounts --json` now replaces control characters in account fields with spaces; before, one in an agent-written file made the document invalid JSON.
- **`2.17.0` (#746):** additive, so `schema_version` stays `4`. `config.passive_keys` gains `SANDY_CLAUDE_BRIEF` (bool, default `1`), with its `keys[]` metadata row, and the `--no-update-check` description names the sitrep skill.
- **`2.17.0` (#744):** additive, so `schema_version` stays `4`. `sandy --print-briefs --json` is a new output (see its section above), `cli_flags` gains the entry `--print-briefs` with `sub_options` `["--json", "--workspace"]`, the `--workspace` description names it, and the session marker (`/etc/sandy-session.json`) gains `brief_dir` (right after `agents`; always present from 2.17.0, never `null`). `--print-state` is unchanged and still carries no agent-written text.
- **`2.17.0` (#740):** additive, so `schema_version` stays `4` and `selected.json`'s own `schema` stays `1`. `selected.json` is documented as a published contract (see "Feature selection record" above) and gains the member `removed`. `--print-state` and `--print-schema` are unchanged.
- **`2.16.0` (#732):** additive, so `schema_version` stays `4`. `sandy --restore-sessions --json` is a new output (see its section above), and `cli_flags` gains the entry `--restore-sessions` with `sub_options` `["--dry-run","--json","--yes"]`.
- **`2.16.0` (#731):** additive, so `schema_version` stays `4`. `sandy --stop-all --json` is a new output (see its section above), and the `cli_flags` entry `--stop-all` gains `--json` in `sub_options` (and in its description).
- **`2.16.0` (#730):** additive, so `schema_version` stays `4`. `sandy --restart --json` is a new output (see its section above), and `cli_flags` gains the entry `--restart` with `sub_options` `["--json","--workspace"]`; the `--workspace` description names `--restart` among the flags that honor it.
- **`2.16.0` (#729):** additive, so `schema_version` stays `4`. `sandy --update-sessions --json` is a new output (see its section above), and the `cli_flags` entry `--update-sessions` gains `--json` in `sub_options` (and in its description).
- **`2.16.0` (#728):** additive, so `schema_version` stays `4`. Every `cli_flags` entry gains `sub_options` (last key; see the `cli_flags[].sub_options` note above). The "Sub-options:" prose in descriptions is unchanged.
- **`2.15.0` (#705):** additive, so `schema_version` stays `4`. `config.passive_keys` gains `SANDY_CLAUDE_DECIDE` (bool, default `1`), with its `keys[]` metadata row, and the `--no-update-check` and `SANDY_OFFLINE` descriptions name the decide-with-me lookup. No other field changes.
- **`2.14.0` (#685):** additive, so `schema_version` stays `4`. Every `running_containers[]` entry in both `--print-state` modes gains `activity` (right after `updated_at`; `null` or `{summary, since, sessions}`, see the `activity` paragraph above), and `--print-schema` gains a top-level `activity` object (`since`, `states`, `agents`, `details`), between `manifest` and `compatibility`. A consumer that treats `states`/`agents`/`details` as closed sets must accept new values only after a later release adds them. No field is removed or reshaped.
- **`2.14.0` (#689):** additive, so `schema_version` stays `4`. Every `running_containers[]` entry in both `--print-state` modes gains `container_workspace_path` (right after `activity`; a string or `null`, see the `container_workspace_path` paragraph above), and `--print-schema` gains a top-level `container_workspace_path` object (`since`, `max_bytes`) after `compatibility`. No field is removed or reshaped.
- **`2.13.0` (#611):** additive, so `schema_version` stays `4`. `--print-schema`'s `agents[]` gains an `antigravity` object (image `sandy-antigravity`, `features: []`, `stability: "experimental"`, `credentials.probe_order` `["sandbox_oauth_token","GEMINI_API_KEY","host_adc"]`; the entry names may still change before 2.13.0 ships), and `--print-state`'s `installed_images` can name `sandy-antigravity`. The agent launches (experimental). Also additive (credentials step): the config key `SANDY_ANTIGRAVITY_AUTH` (`enum:auto,oauth,api_key,adc`, default `auto`, `experimental`, passive, ordered) appears in `config.passive_keys` with the `GEMINI_API_KEY` description extended, and the `--login` `cli_flags` description now names `antigravity`. No field is removed or reshaped, and `all` does not include it. Also additive (agent command step): the passive config key `ANTIGRAVITY_MODEL` (`string`, pattern `^[^-]`, `experimental`) appears in `config.passive_keys`; the descriptions of `SANDY_EFFORT`, `SANDY_SKIP_PERMISSIONS` and `SANDY_AGENT_ARGS` and of the `--new` and `--resume` `cli_flags` name antigravity; and `--print-state`'s `agent_args_files` gains an `antigravity` boolean, always present.
- **`2.13.0` (#611, first-run step):** additive, so `schema_version` stays `4`. `protected_paths` gains values only: `files` gains `.gemini/config.json` and `hooks.json`, `mcp_config.json` and `plugins.json` in each of `.agents/`, `.agent/`, `_agents/` and `_agent/` (13 paths), and `dirs_always_mount` gains `.agents/plugins`, `.agent/plugins`, `_agents/plugins` and `_agent/plugins` (before `.github/workflows`, which stays last), as `.mirror` did in 2.9.0. A consumer that treats these lists as a closed set must accept the new values. No field is added, removed or reshaped.
- **`2.13.0` (#635):** `SANDY_AGENT`'s `description` in `--print-schema` says the `all` alias is deprecated (removal in 3.0.0). No field is added, removed or reshaped, and `SANDY_AGENT`'s `stability` stays `stable` (the key is not deprecated, one of its values is), so `schema_version` stays `4`. The alias was never an `agents[]` entry or an enum value.
- **2.12.1 (#614):** the --prune-orphans cli_flags description names its one sub-option, --dry-run. No field added or removed, so schema_version stays 4.
- **`2.10.0`:** additive, so `schema_version` stays `4`. No field is removed or reshaped. Every `--print-schema` `agents[]` object gains `stability` (`stable` | `experimental` | `deprecated`; see the note under `--print-schema`), and `gemini` reports `deprecated`. Three config keys move from `stability: stable` to `deprecated`: `GEMINI_MODEL`, `SANDY_GEMINI_AUTH` and `SANDY_GEMINI_EXTENSIONS`. README's `## Deprecated` table announces them and the `gemini` agent under the 2.10.0 rule that allows an announcement in a minor when removal is scheduled no earlier than the next major (`2.10.0 (removal: 3.0.0)`; `decisions/2026-11-20-deprecation-in-a-minor.md`). `GEMINI_API_KEY` is not deprecated.
- **`2.8.0` (#444):** `manifest.top_level_keys` gains `submounts`; the `manifest` object gains `submount_keys` (`["parent", "path", "from", "mode", "agents"]`), the closed input shape for protected children of feature mounts. Both changes are additive, so `schema_version` stays `4`. Capability-gate on key membership, rather than the Sandy version. Existing mount introspection reports the resulting parent/child binds; no new state field is introduced.

- **`2.8.0` (decision 3, 2026-10-05):** every config key object gains `base_type` (`string` | `bool` | `int`), derived from `type`; see "Config field types" above. Additive, so `schema_version` stays `4`.
- **`2.8.0` (decision 1, 2026-10-05):** one new `config.env_only_keys` entry, `SANDY_CHANNEL` (`release` | `dev`): which build `--upgrade` and `install.sh` install. Additive, so `schema_version` stays `4`.
- **`2.8.0`:** one new `cli_flags` entry, `--accounts`, whose sub-options are `--json` and `--workspace`. Additive, so `schema_version` stays `4`. Its `--json` document is described under `### --accounts` above; it carries the same `schema_version`.
- **`2.9.0` (B7b):** `--print-state` full mode no longer computes `size_bytes` by default. A new flag, `--sizes` (`sandy --print-state --sizes`), opts in; without it every `size_bytes` is `null`, as in light mode. The key is still emitted, so no field is removed and `schema_version` stays `4`. One new top-level field, `sizes_computed` (bool, both modes, last), says whether the walk ran. `--print-state light --sizes` is a usage error (exit 1, 0 bytes of stdout). One new `cli_flags` entry, `--sizes`. No listed consumer reads `size_bytes`.
- **`2.9.0`:** additive, so `schema_version` stays `4`: `--print-state` gains `claude_sessions` per sandbox (named Claude sessions), and `--accounts --json` gains `agents` and `accounts` per sandbox, reporting every agent rather than Claude Code alone. The session marker gains `credentials` (each with the operator's `label` when `$SANDY_HOME/credential-labels` names it), and `cli_flags` gains `--fingerprint-token`. The passive key `SANDY_CLAUDE_USAGE` is added. `account.recorded_at` is now ISO-8601 when Claude Code recorded epoch milliseconds.
- **`2.8.0` (#428, #427):** one new `cli_flags` entry, `--login`, whose sub-options are `--workspace` and `--dry-run`; the `--new` and `--resume` descriptions now say they apply to codex too. Additive, so `schema_version` stays `4`. (`--login` is a launch-family flag, not an introspection flag: it has no JSON output.)
- **`2.7.0` (#299):** two new top-level fields, `proxy_image_src` and `proxy_image_epoch` — the proxy image's identity labels, full mode only, `null` when absent. Additive, so `schema_version` stays `4`.
- **`2.7.0` (#296):** a new flag, `--approvals [--workspace PATH]` — a separate document with its own shape (above), carrying the same `schema_version`; nothing in the other outputs changes.
- **`2.7.0` (#296):** one new top-level array, `dockerfile_approvals` (`{workspace_hash, workspace_path_hint, context_sha256, approved_at}` per `.sandy/Dockerfile` approval file, both modes). Additive, so `schema_version` stays `4`; `approvals` is unchanged.
- **`2.7.0` (#295):** one new `sandboxes[]` field, `image` (`{name, id, project_layer}`, both modes), read back from a new session-marker field of the same name. Additive, so `schema_version` stays `4`; it is marker-derived and follows the `marker` rule, and the writer never emits it as `null`.
- **`2.7.0` (#409):** one new `cli_flags` entry, `--rsync-from`, whose sub-options are `--workspace`, `--src-workspace`, `--src-sandy-home`, `--dry-run` and `--yes`. Additive, so `schema_version` stays `4`.
- **`2.7.0` (#386):** two new `sandboxes[]` fields, `marker` (`{state, sandy_version, launched_at}`, both modes) and `cross_session_inbound` (`{pinned, user_settings, workspace_settings}`; the two file objects are `not_computed` in light mode). Additive, so `schema_version` stays `4`. `marker` defines, once for every marker-derived field, what a `null` means, backed by the invariant that a current sandy never writes a deliberate `null` in one. `agent_args` (2.1.0) is now documented here as the supported source for that value. Consumers gate on field presence.
- **`2.6.0` (#382) — `schema_version` moves to `4`.** Removed, together, as one operator decision to avoid a second bump: `relay{}` in its entirety from both the session marker and `--print-state` (`source`, `path`, `disabled_by` in the marker; `state`, `source`, `executable_present`, `path`, `state_dir`, `last_exit_code`, `restarts`, `last_restart_at`, `disabled_by` in `--print-state`) — and its two companion fields, `feature_entries.<name>.relay_alias` and `feature_entries.<name>.disabled_by`, in both the marker and `--print-state`. Those two were never listed separately in README's `## Deprecated` table: they existed only as companions of `relay{}` (`relay_alias` pointed at the entry `relay{}` described; `disabled_by` recorded `SANDY_RELAY=0`), so removing them alongside it kept the announcement honest without forcing a second `X.Y.0`. Every `feature_entries.<name>` value is now exactly `{path}` in the marker and `{state, restarts, last_exit_code, last_restart_at, executable_present, path, state_dir}` in `--print-state` — every entry reported identically, since there is no longer a designated one. **`state` no longer produces `"disabled"`.** For an un-relaunched sandbox whose marker still carries the old `relay_alias`/`disabled_by` shape, `disabled_by` is simply not read any more (there is nothing left to read it into): an entry that was suppressed via the now-hard-error `SANDY_RELAY=0` never wrote a `.state` file, so it reads `"absent"` — the same value a feature that declared no entry at all gets, and the only value `state` reports absent a live `.state` file, `disabled` included. Also removed in this release, none of them emitted-field changes so none independently move `schema_version`: `cross_session_inbound_source` can no longer produce `"relay-legacy"` (the legacy default itself was removed in decision 6, a prior unit); `SANDY_RELAY` is now a hard error naming a feature manifest's `"sandboxes": {"exclude": [...]}` (decision 3); `SANDY_RELAY_STATE`, the `/opt/sandy/relay-state` mount and the internal `SANDY_HANDOFF_RELAY` channel are gone, replaced by `SANDY_FEATURE_STATE` and `/opt/sandy/feature-state/<feature>` per entry (decisions 4-5); and `/usr/local/bin/sandy-handoff-sessions` is no longer installed in the image (decision 7) — the published pane-identity contract (`SPECIFICATION.md`, #378) is what a consumer now builds its own copy on.
- **`2.4.0` (#381):** one new `sandboxes[]` field, `feature_entries` (an object keyed by feature name, emitted in BOTH modes), plus the matching `feature_entries` field in the session marker (`sandy-session.json`, §C.9 of SPECIFICATION.md). Additive, so `schema_version` stays `3`. It generalizes the single relay supervisor into one supervised process **per selected feature's `entry`** — the adoption loop used to silently drop every entry after the first, which is now fixed as well. **`relay{}` is DUAL-REPORTED, unchanged in shape, for exactly the first entry in sorted feature-directory order** (the "relay-designated" entry) — a consumer reading only `relay{}` sees byte-identical behaviour whether one entry exists or several. Every entry, including the designated one, additionally appears under `feature_entries.<name>`, whose live object is `{state, restarts, last_exit_code, last_restart_at, executable_present, path, state_dir, relay_alias, disabled_by}` — the same shape `relay{}` uses, plus `relay_alias` (bool: is this the entry `relay{}` also describes). **`state: "absent"` also covers a stale image**: one built before the `sandy.feature_entries=1` Dockerfile label existed only ever starts the relay-designated entry, so every other adopted entry never gets a `.state` file to report and reads `absent` — the same value a feature that never declared an entry gets, distinguished only by the launch-time warning naming the affected entries and pointing at `sandy --rebuild`. `relay{}` was **listed for deprecation** in README's `## Deprecated` table in 2.5.0 and **removed in 2.6.0** (tracked as #382, decisions 1-2) once its consumer released its migration to reading `feature_entries` directly.
- **`2.4.0` (#378):** documents the pane-identity contract (tmux session `sandy`, the `@sandy_pane_agent` pane option, `SANDY_AGENT` spawn order), and extends it: the launcher now sets `@sandy_pane_agent` in single-agent mode too (both daemon and foreground launch paths), not multi-agent only, and `sandy-handoff-sessions`' untagged-pane fallback is narrowed to the single-agent/single-pane shape a pre-2.4.0 sandy could actually produce. Neither change touches `--print-schema` or `--print-state` output — this stays a fast-path/introspection no-op even though it is not, this time, a no-op for the in-container mechanism itself (2.4.0 also ships `--rsync`, #374) — so `schema_version` is unchanged. (`sandy-handoff-sessions` itself was removed from the image in 2.6.0, #382 decision 7; the contract this bullet documents is unaffected and is what a consumer's own copy is now built on.)
- **`2.4.0` (#380):** `manifest.top_level_keys` gains `receives`, and `--print-schema`'s `manifest` object gains a new field, `manifest.receives_values` (the closed set `receives` accepts — `["cross_session"]` today). One new field in the session marker, `cross_session_inbound_source` (`"explicit"` \| `"feature:<name>"` \| `"relay-legacy"` \| `"default"`, or JSON `null` mirroring `cross_session_inbound`'s own null convention — see §C.9 of SPECIFICATION.md). All additive, so `schema_version` stays `3`. It decouples `SANDY_CROSS_SESSION_INBOUND`'s unset default from the relay: the default now resolves `accept` iff a SELECTED feature manifest declares `"receives": ["cross_session"]`, with the pre-2.4.0 relay-conditional rule surviving, additive-only, as a DEPRECATED legacy path. (`#382` listed it in README's `## Deprecated` table in 2.5.0 and removed the legacy path in 2.6.0 — `cross_session_inbound_source` can no longer produce `"relay-legacy"`; an entry alone now resolves `refuse`.) No `--print-state` field — the marker is the record for this one, matching `agent_args`'s own precedent of `--print-state` not mirroring every marker field.
- **`2.5.0` (#382):** no field is added, removed or reshaped, so `schema_version` stays `3`. README's `## Deprecated` table now **announces** `relay{}` (every field, in the marker and in `--print-state`) under the written minor-deprecation exception; its replacement is `feature_entries.<name>` (2.4.0), where `relay_alias: true` marks the entry `relay{}` describes. `cross_session_inbound_source: "relay-legacy"` still appears in 2.5.0, but the rule behind it is deprecated and now warns at launch. **Done in 2.6.0**: `relay{}`, `relay_alias` and `disabled_by` are removed, `schema_version` moves to `4` — see the `2.6.0` (#382) entry above.
- Current: `schema_version: 4` (moved to `2` in 2.0.0 and to `3` in 2.2.0 — entries below — and to `4` in 2.6.0 — the entry above). `--print-schema`, `--print-state`, `--validate-config` and `--print-version` all emit the same number.
- **Config-key object fields:** each key object carries `name`, `type` (+ `choices` for enums), `default` (omitted if none), `pattern` (omitted if none), `since` (introduction version, omitted if unknown), `stability` (always present: `stable` | `experimental` | `internal` | `deprecated`; `deprecated` marks a key announced in README's `## Deprecated` table, which may be removed in a later minor or, for a row announced in a minor, no earlier than the `N.0.0` it names; a key already removed, whose use is a hard error, keeps its row and this value), `description`, `sources`, `base_type` (since 2.8.0, always present), and `passive_approval_required` (privileged keys only). `since` and `stability` were added additively in `0.15.0` (PR 4.1); per the rule below, older clients ignore them without a version bump.
- **`2.4.0` (#219)**: one new `config.passive_keys` entry, `SANDY_OFFLINE`, one new `cli_flags` entry, `--no-update-check`, and one new field in the session marker, `offline` (bool). Additive, so `schema_version` stays `3`. Probe `SANDY_OFFLINE`'s presence in `passive_keys` to learn whether this sandy honours it — an older sandy forwards an unknown `--no-update-check` to the agent instead of rejecting it.
- **`2.0.0` — `schema_version` moves to `2`, the first bump.** Not additive: `sandboxes[].features` keeps its name and changes its SOURCE. It reported `$SANDBOX_DIR/features/<name>` markers (1.15.0); it now reports which features a sandbox was **selected** for by each feature's own manifest, evaluated at every launch. A consumer that kept parsing the field would silently have a different question answered, which is worse than a break, so the version says so. `feature_problems` likewise becomes `"<feature>: <why this sandbox was not selected>"`.

  **Gate on `schema_version`**, not on the sandy version string and not on probing for a field: `X.Y.Z-dev` compares equal to `X.Y.Z` (see the `--print-version` guidance above), so a version gate admits builds that predate the change.

  **Still last launch**, and unknowably so in one dimension: selection depends on the agents a launch resolved to, so a sandbox absent from both arrays has simply not been launched since the feature was configured — it is not "excluded". `$SANDY_HOME/features/<feature>/selected.json` carries that note in full, for consumers that cannot execute sandy.

  Removed in the same release: `SANDY_FEATURES_DIR` (the features root is fixed at `$SANDY_HOME/features/`, and setting the key is now a hard error naming the replacement) and the per-sandbox marker itself. Full design: `docs/design/FEATURE-MANIFEST.md`.

- **`1.15.0`**: two new `sandboxes[]` fields, `features` (a JSON array of marker names, sorted) and `feature_problems` (a JSON array of `"<entry>: <reason>"` strings), both emitted in BOTH modes; one new field in the session marker, `sandbox_name` (#303); and one new privileged config key, `SANDY_FEATURES_DIR` (#305). Additive, so `schema_version` stays `1`.

  *(Superseded by 2.0.0 — the field now reports manifest selection; the paragraph below describes 1.15.0 behaviour and is kept because the record of what a version emitted is the point of this section.)* **`features`** reported `$SANDBOX_DIR/features/<name>` markers — "this sandbox participates in `<name>`" for an `<name>` that is not sandy's. It is **privileged by construction of where it lives** (a repository cannot write under `$SANDY_HOME`), and it is read **at query time**, so unlike `agents`, `handoff_enabled` and `handoff.state` it does **not** carry the last-launch-not-next-launch caveat. It still reports only what sandy was *told*: a name means a marker exists, never that anything works. Empty and absent both yield `[]`, never `null`. `feature_problems` names every entry sandy will **not** use and why, because an entry that is ignored *and* unmentioned is indistinguishable from one that works. Its strings contain commas, so parse the array as JSON rather than splitting.

  **The marker rule, in full — because consumers WRITE these markers.** An entry is valid iff it is **not a symlink** (tested before the type test, since `-d`/`-f` follow links), its name matches `[A-Za-z0-9._-]+` with **no leading dot** and **no `..` substring anywhere**, and it is **either a regular file or a directory**. Nothing else is examined: not size, not mode, not owner, not contents.

  | valid | rejected, and named in `feature_problems` |
  |---|---|
  | regular file (including zero-byte) | symlink to a file, symlink to a directory |
  | **directory** (contents ignored — stash notes there if you like) | fifo, socket, device |
  | any mode, including `000` | leading dot (`.hidden`), `..` prefix, `..` anywhere in the name |
  | names like `UPPER_ok-1.2` | any character outside `[A-Za-z0-9._-]`, e.g. a space |

  **Direct children only** — sandy never descends into a marker directory, so `features/x/y` is invisible. A consumer mirroring this predicate should mirror it exactly: refusing a shape sandy honours (a **directory** is the one people get wrong) produces a sandbox sandy considers enrolled and the consumer does not, which is the silent disagreement `feature_problems` exists to prevent. If you deliberately accept less, say so in your own output rather than refusing quietly.

  **`sandbox_name`** in `/etc/sandy-session.json` is the sandbox slug, `<basename>-<sha8>`. It was previously unavailable in-container and **not derivable**: `SANDY_PROJECT_NAME` is the raw basename while the slug is `tr -cd 'a-zA-Z0-9._-'`-filtered, so it is lossy in both directions, and sandy passes no `--hostname`. Spelled to match `WORKSPACE.json`'s long-standing host-side field. `SANDY_SANDBOX_NAME` is also exported, but the `:ro` marker is the authoritative copy.

- **`1.13.0`**: one new `sandboxes[]` field, `agents` (a JSON array, emitted in BOTH modes), plus the matching `agents` field in the session marker. Additive, so `schema_version` stays `1`. It is the agent list the sandbox **resolved** to on its last launch — not what any config declares. A consumer cannot derive it: `SANDY_AGENT` settles from env, host config, workspace config or the `--agent` flag, so a workspace naming nothing may still launch as anything. **`null` means unknown and must never be read as `claude`** — `claude` is the default, so inferring it rebuilds the guess this field exists to retire, invisibly, because most sandboxes really are claude. **Last launch, not next launch**: a sandbox whose `SANDY_AGENT` changes reports the old value until relaunched, exactly as `handoff_enabled` and `handoff.state` do.
- **`1.12.0` (#265)**: one new `sandboxes[]` field, `handoff` (an object, emitted in BOTH modes), and one new `--provision` sub-option, `--all`. Additive, so `schema_version` stays `1`. `handoff.state` is `ok` / `missing` / `wrong`, classified from four host-side directory tests; `problems[]` names what is wrong and is empty otherwise. **It is read-only and must stay so** — the consumer it was built for relies on a hand-made pair remaining distinguishable from one a launch created, so a field that repaired would defeat its own purpose. **`ok` is a host-side statement**: the directories are present and well-formed. It does NOT mean the tree is mounted in any container — `--print-state` reads no configs and inspects no running container, exactly as `handoff_enabled` has always cautioned. `--provision --all` consumes the same predicate, so the set it provisions is exactly the set this field does not call `ok`. *(`handoff{}` was removed in 2.2.0 (#355); `--provision --all` keyed on the `relay-state/` directory a launch created from 2.2.0 through 2.5.x, and since 2.6.0 (#382), where a launch no longer creates that directory, keys on `pip/` instead — created unconditionally by every launch and destroyed by `--reset-sandbox`.)*
- **`2.1.0` (#345, #344)**: two new `relay` sub-fields, `source` and `executable_present`, plus a **fix** to `relay.path`. Additive, so `schema_version` stays `2`.

  **`source`** — `explicit` \| `slot` \| `manifest` \| `none`: WHICH producer supplied the relay. `relay.slot` could never answer this and was being read as if it could: it is written only by the relay-bin slot block, so an explicit `SANDY_HANDOFF_RELAY`, a manifest `entry` and no relay at all all report `absent`. A consumer shipped a check on it that reported **every correctly-migrated sandbox as broken**, and would have called one still running a shim healthy. `slot` keeps its old meaning unchanged.

  **`relay.path` was wrong in this surface and is now fixed.** It was derived from the slot directory alone, so a manifest entry and an explicit path both reported `null` — measured as byte-identical objects. It now comes from the launch marker, so it names whatever actually ran.

  **`executable_present`** — `true` \| `false` \| `null`: whether the executable the supervisor started is still there, checked host-side at QUERY time. Migrating off the slot means removing a mounted executable from under a running relay, and every sandbox up at that moment keeps `state: "started"`, `restarts: 0` and no other signal, for as long as the process survives. **This is a fact, not a health verdict** — it is deliberately reported *alongside* `state` rather than changing it. `null` means sandy cannot answer, which is the honest value for an `explicit` path resolved inside the container: the host may have no corresponding file. Never inferred from a process-name match — the relay's executable is named by the operator and its children by whatever it runs, so such a probe answers confidently and wrongly.

- **`2.2.0` (#355) — `schema_version` moves to `3`.** Removed: `handoff_enabled` and `handoff{}` from `sandboxes[]`; `handoff_relay` and `relay.slot` from the session marker; `relay.slot` from `--print-state`. They described the `~/.handoff` tree and the `relay-bin` slot, both removed in this release.

  **The bump IS the signal.** A removed field is otherwise silent: a consumer gating on `schema_version: 2` keeps finding `2` and merely stops seeing the field, inside a schema it was told was stable. Every removal in this release is bundled into this one move, because a consumer comparing `schema_version` by equality pays a refusal and a release for each bump.

  **`relay.disabled_by` is KEPT**, against the original plan. It was to go with `relay.slot` as slot-specific, but #354 re-scoped `SANDY_RELAY` to gate a manifest `entry` — so the key it names is live, and this is the only host-side signal that a cloned repo shipping `SANDY_RELAY=0` has disabled a feature entry an operator installed fleet-wide. *(Superseded by `2.6.0`, #382 decisions 1-2 — `SANDY_RELAY=0` became a hard error in decision 3, leaving nothing left for the field to record, and it is removed entirely along with `relay{}`; see the `2.6.0` entry above.)*

- **`2.2.0` (#353)**: one new `relay` sub-field, **`state_dir`** — the HOST directory holding `.state` and `supervisor.log`. Additive, `schema_version` unchanged.

  Emitted so a consumer reads a path sandy **names** instead of constructing one. It reports whichever location that sandbox's last launch actually used: `relay-state` after the move, `handoff/relay` for a sandbox that has not relaunched since the upgrade. **Two frames in one object:** `path` is a CONTAINER path (where the executable lives); `state_dir` is a HOST path (openable by the tool reading this document).

- **`2.2.0` (#354)**: `relay.slot` can no longer report `present` — the `relay-bin/` slot is removed, so its reachable values are `absent` and `disabled`. `relay.source` loses `explicit` and `slot` for the same reason: a manifest `entry` is the only producer. **Both fields keep emitting**, and `--print-state` still reads the retired values back out of markers written by an older sandy, because it reports the LAST LAUNCH. `schema_version` is unchanged — no field was removed; the removals are bundled into the single move in #355.

  `SANDY_RELAY` is **re-scoped, not retired**: it now gates a manifest `entry`, which it did not before. A launch that declines to start a declared entry says so by name and records `disabled_by`. *(Superseded by `2.6.0`, #382 decision 3 — `SANDY_RELAY` is now a hard error from any source; there is no longer a way to decline to start a declared entry, and `disabled_by` itself is removed along with `relay{}`; see the `2.6.0` entry above.)*

- **`2.2.0` (#352)**: `handoff.dirs` now reports **one** key, `relay`, instead of four. The `inbox`, `outbox` and `peer` lanes were removed along with their container env vars; a feature manifest names its own directories via `mounts`. **`schema_version` is unchanged** — no field was removed, and `handoff.dirs` was always an object whose keys describe the directories that exist. A consumer that hardcoded four keys should read whatever keys are present. `handoff{}` and `handoff_enabled` themselves are removed in the bundled `schema_version: 3` move, not here.

- **`1.11.0` (#258)**: one new `sandboxes[]` field, `relay` (an object, emitted in BOTH modes), and one new `config_keys.passive` entry, `SANDY_RELAY`. Additive, so `schema_version` stays `1`. `relay.state` is one of `absent`, `started`, `failed`, `looping`, `disabled`; the counters come from a small fixed-size `$SANDBOX_DIR/handoff/relay/.state` file (`$SANDBOX_DIR/relay-state/.state` since 2.2.0, #353) the in-container supervisor rewrites — **not** from parsing `supervisor.log`, which is append-only and unbounded under a crash loop. **This is the only surface carrying LIVE relay state.** The session marker's `relay.slot` records launch INTENT and cannot record anything else: the marker is bind-mounted `:ro` and therefore written before `docker run`, while the relay starts in-container. A consumer asking "is the entry working?" must read `--print-state`, never the marker and never the deprecated `handoff_relay` boolean, which has always meant intent. Both are **diagnostics, not a security signal** — the state directory is mounted rw (`~/.handoff/relay` then, `/opt/sandy/relay-state` since 2.2.0), so the agent can write the state file.
- **Additive changes** (new keys in existing objects, new flags in `cli_flags`): no version bump. In `1.7.0`, one new `sandboxes[]` field: `handoff_enabled` (bool — whether `$SANDBOX_DIR/.handoff-enabled`, the operator-side handoff marker, is present; reports the marker only, not a workspace `SANDY_HANDOFF_DIRS` value). In `1.10.0` the handoff tree became **on by default** (`SANDY_HANDOFF_DIRS` default `1`, `0` opts out), which narrows what the marker *means* — "forced on for this sandbox over any opt-out" rather than "enrolled" — but not the field's name, type, or source: still marker presence only, no bump. Consumers wanting to know whether a sandbox actually has the tree should check the container's mounts (`~/.handoff/{inbox,outbox,peer}`), not this field. *(The tree, the marker and this field were all removed in 2.2.0 — see the `schema_version: 3` entry above.)* Clients ignore unknown fields. Three additive changes shipped this way: `since`/`stability` on config-key objects (`0.15.0`, PR 4.1, above); in `1.1.0` (#17), three new `cli_flags` entries (`--start`, `--attach`, `--stop` — daemon-mode flags) plus three new `running_containers[]` fields (`sandbox`, `daemon`, `attached_clients` — see `--print-state` below); and, also in `1.1.0` (#26), one more `cli_flags` entry (`--prune-orphans` — reap orphaned sandy networks and exit) plus one new top-level `--print-state` field (`orphan_networks` — see above). In `1.2.0`, one more `cli_flags` entry (`--update-sessions` — fleet image refresh + rolling restart across every daemon session on the host, scopeable to a single session with `--workspace PATH`, #41) plus two new `running_containers[]` fields: `image_stale` (FULL MODE ONLY, #41 — see above) and `updated_at` (both modes, #44 — see above). In `1.3.0`, one more `cli_flags` entry (`--gc` — unified reclaim of dead-owner containers, orphaned networks, orphaned per-project/skill images, and dangling sandy images, with `--dry-run`/`--yes` sub-options, #36) plus two new top-level `--print-state` fields: `dangling_images` and `orphaned_containers` (both FULL MODE ONLY — see above). In `1.7.0`, one more `cli_flags` entry (`--workspace` — the parsers have accepted this flag since `1.1.0` (#17); only the schema advertisement was missing, #156) plus the guaranteed stream contract for `--print-schema`/`--print-state`/`--validate-config` documented above (#160) — the stream contract formalizes and test-pins behavior every one of these handlers already had, so it carries no field or shape change and needs no `schema_version` bump either. Also in `1.7.0` (#159), a new `cli_flags` entry (`--print-version`) plus the new `--print-version` flag itself (see the `### --print-version` section above) — a wholly new, additive introspection surface, not a change to any existing emitted shape, so it needs no `schema_version` bump either; it does, however, extend the 1.7.0 stream contract (above) to cover this fourth flag. In `1.8.0` (#176), one new `sandboxes[]` field: `size_bytes` (FULL MODE ONLY, always `null` in `--print-state light` — see above) — the allocated-disk-usage figure for each sandbox, computed via `du -skx`. Also in `1.8.0` (#178), one more `cli_flags` entry (`--remove-sandbox` — permanently delete a sandbox directory, with three mutually exclusive selectors: default/`--workspace PATH`, `--sandbox NAME`, `--orphans`; sub-options `--dry-run`/`--yes`) plus one new `sandboxes[]` field: `workspace_exists` (tri-state, emitted identically in BOTH `--print-state` modes since it costs no extra process spawn — see above). The existing `--workspace` `cli_flags` entry's description was also updated to name `--remove-sandbox` among the flags it honors, per the drift discipline #156 established. Also in `1.8.0` (#179), two new top-level `--print-state` fields: `host_id` and `host_id_source` (see above) — advisory host identity for multi-host fleet aggregation, sourced from `uname -n` by default with an env-only `SANDY_HOST_ID` override, emitted identically in both `--print-state` modes. `SANDY_HOST_ID` also appears as a new `env_only_keys` entry in `--print-schema`. Also in `1.8.0` (#210), one new `sandboxes[]` field: `agent_args_files` (an object of five fixed agent-name booleans — see above — reporting per-agent `$SANDBOX_DIR/agent-args.<agent>` operator-file presence, emitted identically in both `--print-state` modes). No new `cli_flags` entry — the existing `--remove-sandbox` and `--reset-sandbox` selectors are unchanged; the former now also names any `agent-args.<agent>` files it will destroy in its printed plan, and the latter preserves them unconditionally.
- **Breaking changes** (an emitted field changes semantics or is removed): bump `schema_version`. Sandy emits only the current version — there is no parallel `--schema-version N` output, and `supported_schema_versions` lists exactly one value. The bump is the signal: it may move in a minor, and it is the only way a consumer learns a field is gone (CLAUDE.md "Compatibility and versioning"). `2.0.0` (`features` changed source), `2.2.0` (the handoff and relay-slot removals) and `2.6.0` (`relay{}` and its two companion fields removed) are the three bumps so far.
- **Compatibility range**: each sandy version declares `supported_schema_versions` and `deprecated_schema_versions` so clients can decide to warn/refuse.

Clients should:
1. Pin a minimum supported `schema_version`.
2. Read only known fields — ignore the rest gracefully.
3. Surface a soft warning when `sandy.version` is newer than the client's tested `max_sandy_version`.

## Implementation strategy

### Lift allowlists to named bash arrays

Today the config tier lists are inlined in `_load_sandy_config` case statements. First, refactor them into module-level arrays at the top of the script (near `SANDY_VERSION`):

```bash
SANDY_PRIVILEGED_KEYS=(
    SANDY_SSH SANDY_SKIP_PERMISSIONS SANDY_ALLOW_NO_ISOLATION SANDY_ALLOW_LAN_HOSTS
    ANTHROPIC_API_KEY CLAUDE_CODE_OAUTH_TOKEN
    GEMINI_API_KEY OPENAI_API_KEY GOOGLE_API_KEY
    CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS
)

SANDY_PASSIVE_KEYS=(
    SANDY_AGENT SANDY_MODEL SANDY_CPUS SANDY_MEM SANDY_GPU
    SANDY_SKILL_PACKS SANDY_CHANNELS SANDY_CHANNEL_TARGET_PANE
    SANDY_VERBOSE SANDY_VENV_OVERLAY SANDY_ALLOW_WORKFLOW_EDIT
    CLAUDE_CODE_MAX_OUTPUT_TOKENS
    GEMINI_MODEL SANDY_GEMINI_AUTH SANDY_GEMINI_EXTENSIONS
    GOOGLE_CLOUD_PROJECT GOOGLE_CLOUD_LOCATION GOOGLE_GENAI_USE_VERTEXAI
    CODEX_MODEL SANDY_CODEX_AUTH CODEX_HOME
    TELEGRAM_BOT_TOKEN TELEGRAM_ALLOWED_SENDERS
    DISCORD_BOT_TOKEN DISCORD_ALLOWED_SENDERS
)

SANDY_ENV_ONLY_KEYS=(
    SANDY_AUTO_APPROVE_PRIVILEGED SANDY_DEBUG_CLEANUP
)
```

The case statements become array iterations:

```bash
_key_in_list() {
    local target="$1"; shift
    local k
    for k in "$@"; do [ "$k" = "$target" ] && return 0; done
    return 1
}

# In _load_sandy_config:
if [ "$tier" = "privileged" ]; then
    if _key_in_list "$key" "${SANDY_PRIVILEGED_KEYS[@]}" "${SANDY_PASSIVE_KEYS[@]}"; then
        export "$key=$value"
    fi
elif [ "$tier" = "passive" ]; then
    if _key_in_list "$key" "${SANDY_PRIVILEGED_KEYS[@]}"; then
        # queue for approval (existing logic)
    elif _key_in_list "$key" "${SANDY_PASSIVE_KEYS[@]}"; then
        export "$key=$value"
    fi
fi
```

This refactor is prerequisite to `--print-schema` — otherwise the schema generator would have to parse the case statements or maintain a parallel list.

### Key metadata

For each key, additional metadata (type, default, description, pattern) is harder to derive from code alone. Two options:

**Option A: Inline metadata via associative arrays.** bash 4+ only (macOS ships 3.2). Would require a shebang bump or a feature detect. Rejected.

**Option B: Heredoc table parsed at introspection time.**

```bash
_sandy_key_metadata() {
    cat <<'EOF'
key	type	default	pattern	description
SANDY_MODEL	string	claude-opus-5	^[a-zA-Z0-9._-]+$	Model ID for Claude agent
SANDY_CPUS	int	2		Number of CPUs allocated to the container
SANDY_SSH	enum:token,agent	token		SSH auth mode: token (gh CLI) or agent (forward host SSH agent)
...
EOF
}
```

The introspection command parses this tab-separated table and emits JSON. Tables stay human-editable; `--print-schema` output stays programmatically consumable.

### Schema emitter

A single new function `_sandy_emit_schema()` that:
1. Walks `SANDY_PRIVILEGED_KEYS` and `SANDY_PASSIVE_KEYS`
2. Joins each with metadata from `_sandy_key_metadata`
3. Emits JSON via `printf` + manual escaping (no `jq` dependency — sandy doesn't require jq)

### State emitter

`_sandy_emit_state()`:
- Walks `$SANDY_HOME/sandboxes/*/` for directory listing
- Reads each sandbox's `.sandy_created_version` and `.sandy_last_version` files; `created_at` / `last_used_at` are those files' **mtimes in UTC**, `YYYY-MM-DDTHH:MM:SSZ` (whole seconds) on both GNU and BSD `stat`. Before 2.4.0 they were rendered in the host's **local** time with a `Z` appended — off by the UTC offset on any non-UTC host — and the GNU branch carried nanoseconds (`…T14:45:00.123456789Z`). A consumer that compensated for either should stop; `--remove-sandbox`'s "last used" plan line shares the fix.
- Walks `$SANDY_HOME/approvals/passive-*.list` for approval entries, and `$SANDY_HOME/approvals/dockerfile-*.list` for `dockerfile_approvals` (2.7.0, #296)
- Calls `docker ps --filter label=sandy --format json` for running containers (if Docker is reachable; silent skip if not)
- With `--sizes` (full mode only), calls `du -skx` once per sandbox for `size_bytes`; without it, no size walk at all

### JSON-without-jq safety

No external JSON library. Use a small set of helper functions:

```bash
_json_escape() {
    # Escape a string for JSON: backslash, quote, control chars
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//$'\n'/\\n}"
    s="${s//$'\r'/\\r}"
    s="${s//$'\t'/\\t}"
    printf '"%s"' "$s"
}

_json_kv() {
    # "key": "escaped_value",
    printf '"%s":%s' "$1" "$(_json_escape "$2")"
}
```

## Test coverage

Additions to `test/run-tests.sh`:

1. **Schema is valid JSON**
   ```sh
   sandy --print-schema | python3 -c "import sys, json; json.load(sys.stdin)"
   ```
2. **Schema version matches constant**
   ```sh
   sandy --print-schema | jq -r .schema_version | grep -qE '^[0-9]+$'
   ```
3. **Every key in `SANDY_PRIVILEGED_KEYS` appears in schema**
4. **Every key in `SANDY_PASSIVE_KEYS` appears in schema**
5. **No schema-listed key is missing from the case-statement dispatch** (the array refactor makes this trivially true)
6. **`--validate-config` catches known-bad configs** (privileged key in passive source, unknown key, a passive key set to a gated value; values are not type-checked)
7. **`--print-state` works with empty `$SANDY_HOME`** (returns empty arrays, not errors)
8. **`--print-state` on a real sandbox reports correct metadata**
9. **§91 (1.7.0, #156) parser↔cli_flags lockstep** — extracts every flag sandy's real parsers accept (fast-path if-dispatches + case labels) and diffs it against `cli_flags`, both directions, against a small hand-verified allowlist of sub-options/private/forwarded exceptions; since 2.16.0 (#728) it also checks each entry's `sub_options` against its command's parser (fast-path block, the dispatcher block's reads for `--attach`/`--stop`/`--update-sessions`, `--start`'s re-exec argv)
10. **§92 (1.7.0, #160/#159) stream contract pin** — for `--print-schema`, `--print-state` (both modes), `--validate-config` (valid/unknown/privileged-from-passive fixture, missing-file, no-`KEY=VALUE`-line (f2: empty, comments only, blank lines only, only non-key lines; 2.11.1, #583), unreadable-file and directory (f3, exit 1 with the reason in `errors[]`; 2.11.1), and no-argument cases), and `--print-version` (case (h), base + `SANDY_VERBOSE=1`), asserts stdout is exactly one JSON document (or exactly 0 bytes in the no-argument case) and stderr is exactly 0 bytes (or non-empty and contains `ERROR` in the no-argument case) — two-sided, so a future `info`/`warn` call landing on stdout is caught even though it would leave stderr untouched
11. **§93 (1.7.0, #159) machine-readable version** — pins `--print-version`'s `.version` against `SANDY_VERSION` in source; the `--version` ⇄ `--print-version.full_version` identity byte-for-byte; cross-surface agreement between `--print-schema`'s `sandy.version`/`sandy.commit` and `--print-version`'s `version`/`commit` (both computed via the shared `_sandy_commit_hash()` helper); the `full_version = version[-commit]` composition and the `commit` hex-hash shape; two NEGATIVE fixtures — a stubbed-`git`, outside-any-repo copy (`commit==""`, `full_version==version`) and the same copy with `install.sh`'s exact `SANDY_COMMIT` bake-in sed applied (`commit=="abc1234"`); and `.schema_version` against `SANDY_SCHEMA_VERSION` in source
12. **§241 (2.9.0, B7b) opt-in size walk** — with a `du` stub that logs every call: full mode without `--sizes` makes zero `du` calls and reports every `size_bytes` `null` with `sizes_computed: false`; `--sizes` (before or after `full`) makes one call per sandbox and reports the stub's KiB × 1024 with `sizes_computed: true`, the last top-level key; light makes zero calls; `light --sizes` (either order), `--sizes=1` and a misspelled `--size` exit 1 with 0 bytes of stdout and a `[sandy] ERROR` line; the first non-`--sizes` argument is the mode; `sizes_computed` is `true` with `--sizes` even with no sandboxes or no `du` on `PATH`; `--sizes` as a launcher argument is refused. §98 covers the walk itself (`-k`, garbage and failing `du`) and now passes `--sizes`.

## Migration for sandy itself

- 0.11.x → 0.12.0: refactor adds `SANDY_*_KEYS` arrays, `--print-schema` ships. No user-facing behavior change.
- 0.12.x: `sandy-ui` can begin consuming the schema.
- Future deprecations go through the `schema_version` bump mechanism.

## Open questions

1. **Should `--print-schema` be versioned independently of `SANDY_VERSION`?** Yes — `schema_version` is the contract; `sandy_version` is informational. `schema_version` changes far less often.
2. **Do we need a JSON Schema (Draft-07) sidecar for validation in clients?** Not initially — the shape is documented here. If demand materializes, publish `sandy-schema-v1.json` as an artifact on GitHub Releases.
3. **Should `--print-state` shell out to Docker?** Yes for running-container listing, but gracefully skip if Docker is unreachable (return `"running_containers": null` with a `"docker_reachable": false` flag).
4. **Do we expose credentials in the state output?** Never. Output redacts any env var whose name is in a `SECRETS` list (anything ending in `_KEY`, `_TOKEN`, `_SECRET`, `.credentials.json` paths). Only existence flags, never values.
5. **Shell completion generation** — bash/zsh/fish completions could be auto-generated from the schema. Out of scope for 0.12.0; tracked as a 0.13+ nice-to-have.

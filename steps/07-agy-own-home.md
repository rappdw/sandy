# Step 07: Antigravity: its own home in the sandbox, apart from Gemini CLI's (#611)

Part of #611 and #610. Nothing here closes an issue (PLAN.md, "Which step closes
which issue": steps 06 to 11 say `Part of`). Suggested commit subject:

    step 07: Antigravity: its own home in the sandbox, apart from Gemini CLI's (#611)

The body ends `Part of #611.` and `Part of #610.` and carries no closing keyword.

## STOP: one question for the operator before this step is implemented

**This plan departs from the text of Decision D10, which is the operator's.** D10
says Antigravity's home is `$SANDBOX_DIR/antigravity/`, mounted at `~/.gemini`. The
spike (D13, Q2 and Q6) measured that agy also writes **outside** `~/.gemini`:

- `~/.config/antigravity/credential-user-scope` (0600), written by the sign-in;
- `~/.config/antigravity/plugin-secrets.json`, agy's store for plugin secrets.

The container home is a 2 GB tmpfs (`--tmpfs /home/sandy`), so anything not
mounted is lost when the session ends. The brief's Research item ("confirm nothing
outside that directory needs persisting") therefore comes back negative, and the
layout D10 names cannot hold everything agy keeps. Whichever layout ships becomes
part of the host-side path contract (SPEC §4, stable), so it must be chosen before
2.13.0.

| Option | Layout | Cost |
|---|---|---|
| **A (recommended, planned below)** | `$SANDBOX_DIR/antigravity/gemini/` → `~/.gemini`, and `$SANDBOX_DIR/antigravity/config/` → `~/.config/antigravity`. `antigravity/` itself is not mounted. | Departs from D10's literal path, but keeps what D10 decided: one whole `~/.gemini` that agy owns, never shared with Gemini CLI, and no migration at 3.0.0. It follows the OpenCode precedent (`opencode/config/`, `opencode/share/`): one sandbox directory per agent, holding one subdirectory per home. |
| B | D10 as written: `$SANDBOX_DIR/antigravity/` → `~/.gemini`, plus a sibling `$SANDBOX_DIR/antigravity-config/` → `~/.config/antigravity`. | Keeps D10's text, but gives one agent two top-level sandbox entries. Every place that lists agent directories (the `--rsync` credential scan, `--reset-sandbox`'s plan, the docs) has to know both names. |
| C | D10 as written, and `~/.config/antigravity` stays on the tmpfs. | Nothing measured whether a sign-in survives without `credential-user-scope`. If it does not, every launch asks for a new sign-in. That is a daemon parked on a login screen (a security invariant), which step 08 would then have to refuse on every launch. Plugin secrets are also lost at each exit. |
| D (rejected) | `antigravity/` mounted at `~/.gemini`, with a nested `antigravity/.config-antigravity/` mounted at `~/.config/antigravity`. | **Unsafe.** The nested directory is inside an agent-writable mount but is not itself a mount point at that path, so the agent can replace it with a symlink to any host path. The next launch's `docker run -v` would then mount that host path into the container. |

**Recommendation: A.** If the operator chooses B or C, only these parts of the plan
change: the two mount lines, the `_sandy_sandbox_mkdirs` arguments, the contract
rows, and checks (1), (6), (7) and (8). Section 8 lists the deltas.

**Smaller choices this plan makes (they need no operator decision, but the operator
may overrule them):**

1. The `gemini` + `antigravity` refusal also applies under `--build-only`. Building
   a `sandy-full` for a combo that can never launch is pointless, and the brief says
   "before anything is created or started".
2. `--rsync` / `--rsync-from` list `antigravity/` among the credential-bearing
   directories. `'*secret*'` joins the credential file-name patterns, so agy's
   `plugin-secrets.json` is named in the plan rather than copied silently. This
   applies to every agent directory, so another agent's file with `secret` in its
   name is now named too. That only makes the plan show more; nothing else changes.
3. Step 06's "not complete yet" message stops listing "sandbox home" among what is
   missing. Its test needle (`The antigravity agent is not complete in this sandy
   yet`) is unchanged.

**What this plan does not change:** no PLAN.md Decisions row other than the D10
question above, no security invariant, no compatibility rule, no record under
`decisions/`. `SANDY_VERSION` stays as it is (D5). `schema_version` stays `4`.
`SANDY_SANDBOX_MIN_COMPAT` stays `2.0.0`. No config key and no generated file
changes.

**What is observed here but left alone** (pre-existing, out of scope): the
`mirror`-in-a-combo refusal (`mirror runs alone for now`) exits without
`_sandy_daemon_fatal`. A non-terminal `sandy --start --agent claude,mirror` client
therefore probably waits out its 600 s readiness budget instead of exiting 6.
Unverified; worth an issue.

## 1. Outcome

- **Mounts.** A launch whose agent set contains `antigravity` mounts the sandbox's
  `antigravity/gemini/` at `/home/sandy/.gemini` and `antigravity/config/` at
  `/home/sandy/.config/antigravity`, both read-write.
- **Creation.** Both directories are created on demand, component by component from
  `$SANDBOX_DIR`. That works in a new sandbox and in one made by any 2.x sandy.
  Sandy refuses to create or mount them through a symbolic link, or over something
  that is not a directory.
- **Gemini's home.** The sandbox's `gemini/` home is created and mounted only when
  `gemini` is selected. Nothing agy uses resolves into it.
- **The combo refusal.** A combo naming both `gemini` and `antigravity` is refused
  in the agent resolver: in any order, with or without other agents, from the
  environment, host or workspace config, or `--agent`, and under `--build-only` too.
  It exits 1 before any agent Dockerfile, image build, sandbox directory, network
  or container exists. The error says both agents keep their state in `~/.gemini`
  and to run them in separate sessions. A `--start` supervisor writes the `.fatal`
  marker, so the client exits 6.
- **The path contract.** SPEC §4's host-side path contract gains the two
  Antigravity rows (additive).
- **`--rsync`.** The `--rsync` / `--rsync-from` plans name agy's credential files.
- **Still refused.** Step 06's "not complete yet" block stays (step 08 or 09 removes
  it). Every production launch naming `antigravity` is therefore still refused, and
  the new home is exercised only by tests. Those tests run the real `sandy` minus
  exactly that block.

## 2. Findings

Read or run on branch `step-07-agy-own-home` at `2faf5ab` (`SANDY_VERSION`
`2.13.0-dev`). Line numbers drift; search by the quoted text. Scratch:
`/tmp/claude-1001/s/906861439941/scratchpad/step07/`.

### What agy writes, and what must persist (from the spike, D13)

| Container path | What | Must persist? |
|---|---|---|
| `~/.gemini/antigravity-cli/` | sign-in token (`antigravity-oauth-token`, 0600), `settings.json` (`trustedWorkspaces`, later `modelProvider`), `installation_id`, `jetski_state.pbtxt`, `cache/` (`onboarding.json`, …), `conversations/<uuid>.db` (~0.5 MB each), `brain/`, logs, `builtin/` (~1 MB, rewritten at start) | yes |
| `~/.gemini/config/` | `config.json`, `mcp_config.json`, `projects/`, `.migrated` | yes |
| `~/.config/antigravity/` | `credential-user-scope` (0600, written by the sign-in), `plugin-secrets.json` (when a plugin stores a secret) | yes (see the question above) |
| anything else under `$HOME` | nothing observed | — |

Gemini CLI's own state sits directly under `~/.gemini/` (`settings.json`,
`oauth_creds.json`, `trustedFolders.json`, `commands/`, `extensions/`). With
separate homes, agy's `~/.gemini/config/` can never meet Gemini's files.

**Coping with layout changes (the operator follows Google's manifest, step 06
option B):**

- **Whole directories are mounted, not files.** A new file or subdirectory that a
  later agy writes under `~/.gemini` or `~/.config/antigravity` persists with no
  sandy change.
- **A new location elsewhere under `$HOME`** (for example `~/.cache/antigravity`)
  lands on the tmpfs and is lost at exit. That fails toward less persistence, not
  toward exposure: nothing is shared with Gemini CLI or with the host.
- **If agy moves its sign-in out of the mounted homes,** step 08's credential probe
  finds nothing. A daemon or headless launch then refuses loudly (step 04's helper)
  instead of parking on a login. Step 08's message should name the path it looked
  at, so the move is diagnosable.
- **Detection belongs to step 12.** Its real-login acceptance harness should, after
  a session, list every path agy created under `$HOME` outside the two mounts, and
  fail when there is one. That census is recorded under "Out of scope" for step 12.
- **`XDG_CONFIG_HOME` is not set in the container** (only `user-setup.sh`'s gh code
  reads it), so `~/.config/antigravity` is where agy writes. A user who sets it
  through the privileged `SANDY_EXTRA_ENV` moves agy's config off the mount; that is
  the user's choice.

### How agent homes work today (matched here)

- **Home mount block.** `RUN_FLAGS+=(-v "$SANDBOX_DIR/<agent>:/home/sandy/.<agent>")`
  per `_sandy_agent_has <agent>`, from `RUN_FLAGS+=(-v "$SANDBOX_DIR/claude:/home/sandy/.claude")`
  down to `# Feature entries (#381` (~27040–27113). OpenCode mounts two
  subdirectories of `opencode/`. No mount carries `:rw` or `:ro`; the default is
  read-write.
- **Directory creation.** "Ensure per-agent config dirs exist" (~23378) does plain
  `mkdir -p "$SANDBOX_DIR/<agent>"` per agent, after the sandbox exists and before
  the network and `docker run`.
- **The tmpfs home.** `RUN_FLAGS+=(--tmpfs /home/sandy:exec,size=2G,uid=1001,gid=1001)`
  (~26877).
- **Gemini's guards.** Every host-side touch of `$SANDBOX_DIR/gemini`: the mkdir and
  seed (~23490), the `settings.json` writer (~26108), the mount (~27066), the
  workspace overlays (~27758), and the `.env` pin scan (~29672, `_sandy_agent_has
  gemini || return 0`). Each is guarded by `_sandy_agent_has gemini`. Container-side,
  every `~/.gemini` writer in `user-setup.sh` is behind `_sandy_has_gemini`. The
  staged-file rename loop (~15148) globs `$HOME/.gemini/*.sandy-launch.$SANDY_LAUNCH_ID`
  unconditionally, but only the host creates such names, so it is harmless in an
  antigravity session.
- **Agent resolution** (~20248–20335):
  - In order: alias expansion, the validation `case`, the `mirror`-in-a-combo
    refusal, the duplicate check, the cap of 4 and `_SANDY_IS_MULTI=false`.
  - Then `IMAGE_NAME`, the `_sandy_agent_has()` definition, and step 06's
    `# BEGIN antigravity incomplete` block.
  - §208(18) evals `/^# Parse comma-separated agent list and validate/,/^_SANDY_IS_MULTI=false/`,
    where `_sandy_daemon_fatal` is undefined. The new refusal must therefore go
    **after** `_sandy_agent_has()` and **before** the incomplete block.
  - `ensure_agent_dockerfile` (which writes `Dockerfile.full`) and the sandbox
    `mkdir` both come later.
- **`_sandy_daemon_fatal`** (~677): `: > "${SANDY_DAEMON_LOG}.fatal"` when set;
  always returns 0.
- **The staging protocol (#400, §190)** covers fixed directory lists in three places:
  - the host's leftover sweep (`rm -rf "$SANDBOX_DIR/launch" … gemini/*.sandy-launch.* …`, ~23159);
  - `_sandy_launch_apply_staged` (~1120);
  - `user-setup.sh`'s rename loop (~15148).

  Step 07 writes no file into the new homes, so it stages nothing and does not touch
  those lists (section 9).
- **The link-walk helper** `_sandy_path_symlink_component ANCHOR PATH [VAR]` (~2569)
  exists and is what later host-side writers into these homes should use.
- **`--rsync`.** `_SANDY_RSY_CRED_DIRS=(codex grok gemini opencode mirror)` and
  `_SANDY_RSY_CRED_NAMES=('auth*.json' '*credential*' 'oauth_creds*' '*token*' '*api_key*')`
  (~10237).
  - `*token*` matches `antigravity-oauth-token` and `*credential*` matches
    `credential-user-scope`.
  - `plugin-secrets.json` matches no pattern.
  - The two "none matched by name (codex/, grok/, gemini/, opencode/, mirror/ are
    copied as they are)" lines are at ~10737 and ~11156.
  - No test pins these lists.
- **`--reset-sandbox`, `--remove-sandbox`.** Generic over the directory's entries:
  `antigravity/` is destroyed and named in the "not kept" list with no change.
- **`--print-state`.** It has no agent-home field. The "agent-home mapping" the
  brief names is SPEC §4's "Host-side path contract" table, which consumers apply to
  `--print-state`'s `sandboxes[].path`. §177(1) pins that table against the real
  mount block for claude, gemini, codex, grok and opencode.
- **The frozen fixture** (`test/fixtures/frozen-sandbox-1.0`, §60) is a **1.0**
  sandbox that sandy 2.x **refuses** by design (`below-floor`). It cannot "launch
  with antigravity"; see section 8.

### Probes run on this machine (stubs only; no Docker, no network)

I copied `sandy` with the `# BEGIN antigravity incomplete` … `# END antigravity
incomplete` block deleted (`sed '/^# BEGIN antigravity incomplete/,/^# END antigravity incomplete/d'`).
The copy is 8 lines shorter: 29842 → 29834. I ran it under the A6 stub set (the
`docker` stub copied from `_fx_a6`, plus failing `curl`/`gh`/`security`):

| Launch | Result |
|---|---|
| `A6_NET=1 … --agent antigravity -p fixture` | rc 0. One agent `docker run` recorded. Its `-v` list has only the five package mounts: **no `~/.gemini` mount at all** today, and no `gemini/` in the sandbox. The banner says "Launching Claude Code sandbox..." (cosmetic; step 09). |
| `A6_NET=1 ANTHROPIC_API_KEY=… OPENAI_API_KEY=… XAI_API_KEY=… --agent antigravity,claude,codex,grok -p fixture` | rc 0 (builds `sandy-full` through the stubs). The argv mounts `claude/`, `codex/` (+ its `:ro` auth file) and `grok/`, and no `gemini/`. |

So a launch with the incomplete block removed reaches `docker run`, alone and in a
4-agent combo, and the A6 harness can record it.

**What could not be checked here:**

- **A real `docker run`:** that the mounts work, and how runc creates the missing
  `~/.config` parent on the tmpfs. runc makes missing mount-point parents as root,
  so in an antigravity session `~/.config` is probably `root:root 0755`. That
  matches what an OpenCode session (`~/.config/opencode`) or a Claude profile mount
  (`~/.config/anthropic`) already gets today. agy writes only inside
  `~/.config/antigravity` (the mount, owned by the host user). Other tools writing
  `~/.config/<x>` (gh's `~/.config/gh`) would fail in such a session.
  - This is unverified here, and not changed by this step.
  - Step 12's host run should check `[ -w ~/.config ]` in an antigravity session.
  - If it fails, the remedy is one line in the entrypoint's root section,
    `chown "$RUN_UID:$RUN_GID" /home/sandy/.config 2>/dev/null || true`, beside the
    `.local` chown. It is a separate fix: it changes `entrypoint.sh`, so every image
    rebuilds once.
- **macOS:** all host code here is bash 5 + `[ -L ]`/`[ -d ]`/`mkdir`; the tests
  use `ls -ldi`, `shasum -a 256`/`sha256sum`, `find … | LC_ALL=C sort`. Written for
  BSD userland, run here only on Linux.
- **Whether agy needs `credential-user-scope` to keep a sign-in** (question above).

### Dead ends to avoid

- **The new refusal inside §208(18)'s eval range** (beside the mirror check):
  `_sandy_daemon_fatal` is undefined there.
- **The new refusal after step 06's incomplete block:** that block would fire first,
  and a `gemini,antigravity` user would be told "not complete yet" instead of why
  the combo can never run.
- **`mkdir -p "$SANDBOX_DIR/antigravity/gemini"`:** it follows a link at
  `antigravity` silently. That is "canonicalize then write", which CLAUDE.md forbids.
- **Mounting `antigravity/` itself anywhere,** or nesting one home inside the other
  (option D above).
- **Testing through step 06's refused launch:** it never reaches the mount code. Use
  the stripped copy, built inside the section (section 6). Precedent: §256 and §264
  swap `_A6_SCRIPT` for a scratch copy.
- **Asserting `--print-state` output for the mapping:** there is no such field (see
  above). The contract is the SPEC table plus the real mount block.
- **Editing §177's agent loop:** not named by the brief. §278 carries its own
  extraction check instead.

## 3. Files

| File | Change |
|---|---|
| `sandy` | (a) A new helper `_sandy_sandbox_mkdirs` next to `_sandy_path_symlink_component` (~2569). (b) The combo refusal block right after the `_sandy_agent_has()` definition (~20327), before `# BEGIN antigravity incomplete`. (c) In the incomplete block's message, `its sandbox home, credentials and command are in place` becomes `its credentials and command are in place`. (d) An `if _sandy_agent_has antigravity` block in "Ensure per-agent config dirs exist", after the mirror one (~23394). (e) An `if _sandy_agent_has antigravity` mount block after the opencode mount block, immediately before `# Feature entries (#381` (~27113). (f) `antigravity` appended to `_SANDY_RSY_CRED_DIRS`, and `'*secret*'` to `_SANDY_RSY_CRED_NAMES`. (g) Both "none matched by name (…)" lines gain `antigravity/`. (h) `--help`, `--agent` entry: `(mirror runs alone; antigravity: image only so far)` becomes `(mirror runs alone; antigravity: not launchable yet, and never with gemini)`, keeping the 21-column indent and wrapping. |
| `SPECIFICATION.md` | (1) Supported Agents row `antigravity` (~18). (2) §1 `--agent` row (~77): "never in a combo with `gemini`". (3) §4 "Host-side path contract" table: two rows, plus a sentence after the table noting the 2.13.0 addition is additive. (4) §4 Directory Layout tree: `antigravity/` with `gemini/` and `config/`, marked `CONTRACT`. (5) A new §4 subsection "Antigravity home (2.13.0)" after "OpenCode Config Seeding". (6) The Multi-Agent Mode paragraph (~1304): the combo refusal. (7) Appendix E.16, after the OpenCode mounts paragraph (~3789): "Antigravity mounts". (8) The `--rsync` (~109) and `--rsync-from` rows: credential dirs gain `antigravity/` and names gain `*secret*`. |
| `docs/guide/configuration.md` | `SANDY_AGENT` row: `antigravity` never in a combo with `gemini` (refused, both keep state in `~/.gemini`). No new key, so §119 is unaffected. |
| `docs/guide/agents.md` | "Multi-agent mode": one sentence that a combo of `gemini` and `antigravity` is refused and why. The full Antigravity section is step 12's. |
| `test/run-tests.sh` | New section **§278**, after §277 and before `# BEGIN SUMMARY`. No existing section is edited. |

**No generated file changes.** No key, tier or `_sandy_key_metadata` row changes,
and `generate_user_setup()` and `_sandy_doctor_host()` are untouched, so all three
`regen-*.sh --check` stay clean. README's layout tree (~84) is left for step 12, with
the rest of the agent's README text.

## 4. Interfaces

### `_sandy_sandbox_mkdirs REL...`

```bash
# Create each $SANDBOX_DIR/<REL> as a real directory, walking from $SANDBOX_DIR one
# component at a time: an absent component is made with mkdir (never -p), an
# existing directory is accepted, and a component that is a symbolic link, or
# exists and is not a directory, is refused -- sandy never creates or mounts an
# agent home through a link. On refusal: one ERROR line per offending path, then
# return 1 (the caller writes the .fatal marker and exits). Returns 0 otherwise.
# RELs are fixed relative names from sandy itself (no ".", "..", or leading "/").
_sandy_sandbox_mkdirs() { ... }
```

- **Walk.** For each `REL`, walk `$SANDBOX_DIR/<c1>`, `…/<c1>/<c2>`, and so on.
  - `[ -L "$p" ]`: refuse with `link`.
  - `[ -e "$p" ] && [ ! -d "$p" ]`: refuse with `not a directory`.
  - `[ ! -e "$p" ]`: `mkdir -- "$p"`. If that fails, re-test: a directory that
    appeared meanwhile, and is not a link, is accepted. Anything else is refused
    with `could not be created`.
- **Message** (exact shape; the tests match on the quoted parts):

  ```
  [sandy] ERROR: <path> is a symbolic link; sandy mounts this sandbox directory into the container as an agent home and will not create or mount it through a link. Inspect it with: ls -la '<path>'. If you did not put it there, remove it and launch again. Nothing was started.
  ```

  The middle varies: `is not a directory`, or `could not be created`. Print with
  `printf '%s\n'` to stderr. `<path>` is the full host path.
- **Portability.** Builtins plus `mkdir` only.

### Directory creation (in "Ensure per-agent config dirs exist", after mirror)

```bash
if _sandy_agent_has antigravity; then
    # Antigravity's own home (#611, D10): ~/.gemini and ~/.config/antigravity,
    # never Gemini CLI's gemini/. Host-side writers into these directories
    # (credentials, first-run seeds) must stage (_sandy_stage_begin/commit, with
    # the directory added to the three staging lists) and walk from the home
    # root with _sandy_path_symlink_component: the agent can plant links inside.
    _sandy_sandbox_mkdirs antigravity antigravity/gemini antigravity/config \
        || { _sandy_daemon_fatal; exit 1; }
fi
```

### Mounts (after the opencode block, before `# Feature entries (#381`)

```bash
if _sandy_agent_has antigravity; then
    # agy keeps its state under ~/.gemini (antigravity-cli/, config/) and its
    # sign-in scope and plugin secrets under ~/.config/antigravity (#611 spike).
    # Its own sandbox directories, never gemini/ (D10).
    RUN_FLAGS+=(-v "$SANDBOX_DIR/antigravity/gemini:/home/sandy/.gemini")
    RUN_FLAGS+=(-v "$SANDBOX_DIR/antigravity/config:/home/sandy/.config/antigravity")
fi
```

### The combo refusal (right after `_sandy_agent_has()`, before the incomplete block)

```bash
# Gemini CLI and Antigravity CLI both keep their state in ~/.gemini; each has
# its own sandbox home mounted there (D10), so they never share a session.
if _sandy_agent_has gemini && _sandy_agent_has antigravity; then
    echo "[sandy] ERROR: gemini and antigravity cannot run in the same session (got SANDY_AGENT='$SANDY_AGENT'): both keep their state in ~/.gemini, and sandy gives each its own. Run them in separate sessions, one launch with gemini and another with antigravity. Nothing was started." >&2
    _sandy_daemon_fatal
    exit 1
fi
```

- **Test needles:** `both keep their state in ~/.gemini` and `Run them in separate sessions`.
- **The value printed** is the validated, rejoined `SANDY_AGENT`: only known agent
  names and commas.
- **Exit codes:**

  | Launch | Exit |
  |---|---|
  | foreground, headless, `--build-only`, supervisor | `1` |
  | `--start` client | `6` |

### Contract rows (SPEC §4, "Host-side path contract", table 1)

| host (under `sandboxes[].path`) | container | mounted when |
|---|---|---|
| `antigravity/gemini/` | `~/.gemini/` | `antigravity` is among the launch's agents (2.13.0; never together with `gemini`) |
| `antigravity/config/` | `~/.config/antigravity/` | `antigravity` is among them (2.13.0) |

### `--rsync`

```bash
_SANDY_RSY_CRED_DIRS=(codex grok gemini opencode mirror antigravity)
_SANDY_RSY_CRED_NAMES=('auth*.json' '*credential*' 'oauth_creds*' '*token*' '*api_key*' '*secret*')
```

Both "none matched by name" lines read `(codex/, grok/, gemini/, opencode/, mirror/,
antigravity/ are copied as they are)`. `find` recurses, so
`antigravity/gemini/antigravity-cli/antigravity-oauth-token`,
`antigravity/config/credential-user-scope` and
`antigravity/config/plugin-secrets.json` are listed. Nothing else about `--rsync`
changes.

## 5. Behaviour and edge cases

- **Order inside the resolver.** The existing checks, in order: invalid name; `mirror`
  in a combo; duplicate; more than 4. Each fires before the new refusal (for example
  `gemini,antigravity,gemini` reports the duplicate). Then the new refusal, then
  step 06's incomplete block. So `claude,antigravity` still gets "not complete yet",
  and `gemini,antigravity` gets the D10 message.
- **What "nothing was started" means.** `ensure_build_files` (base Dockerfile,
  entrypoint, user-setup, tmux.conf) runs before resolution for every launch, as it
  does for every other refusal. No agent Dockerfile (`Dockerfile.full`), image build,
  sandbox directory, lock, network or container comes into being.
- **Workspace config.** A workspace `.sandy/config` asking for
  `SANDY_AGENT=gemini,antigravity` when the host resolved something else still goes
  through the ordered-tier approval first. It is then refused (the same as
  `claude,mirror` today). On a non-terminal launch the unapproved value is dropped
  and the host's agents run, as for any unapproved gated value.
- **Combos that are not refused:** `gemini` with any agent other than `antigravity`,
  and `antigravity` with any agent other than `gemini`.
- **Gemini's home in an antigravity session.** `$SANDBOX_DIR/gemini/` is neither
  created nor mounted, and Gemini's seeds, overlays, `.env` scan and staged files are
  not touched.
  - A sandbox whose `gemini/` holds agy state (for example a user ran `agy` by hand
    in a 2.13 `claude,gemini` pane, where `sandy-full` has the binary) keeps it
    there.
  - Sandy never reads, moves or merges it into `antigravity/`. D10: no sharing and
    no migration.
- **An existing sandbox** (made by any 2.x sandy). The first antigravity launch
  creates `antigravity/`, `antigravity/gemini/` and `antigravity/config/`, all empty.
  - Nothing else differs from what any agent's launch does to a sandbox: the
    per-launch files sandy always rewrites (`WORKSPACE.json`'s `_last` fields,
    `.sandy_last_version`, `launch/`, the session marker) and the package caches.
  - `.sandy_created_version` is never rewritten. `SANDY_SANDBOX_MIN_COMPAT` stays
    `2.0.0`, and no migration block is added.
- **A link or non-directory where a home goes.**
  - What it covers: `antigravity`, `antigravity/gemini` or `antigravity/config` is a
    symlink (dangling or not, pointing anywhere, including into `gemini/`), or a
    file, FIFO and so on.
  - What happens: refused with the message above. `.fatal` is written under
    `--start`, and nothing is mounted, created through it or removed.
  - Why refuse rather than remove: these three paths are not reachable from any
    container (`antigravity/` is never mounted, and the other two are mount roots,
    which cannot be renamed from inside). So whatever sits there was put there on
    the host, and sandy leaves the host user's files alone.
  - The other agents' `mkdir -p` is not changed (out of scope).
- **Links inside the homes.** The agent can create any link inside `~/.gemini` or
  `~/.config/antigravity`. Step 07 writes nothing inside the homes, so it can follow
  none. Section 9 records the rule for steps 08 and 10.
- **Docker creates no source.** The directories exist before `docker run`, so Docker
  never creates a root-owned source directory. A launch on Linux with a host uid
  other than 1001 gets them owned by the host user, like every other agent home.
- **Under `--start`.** Directory creation runs in the supervisor (the pre-pass exits
  before it), so a refusal there writes `.fatal` and the client exits 6.
- **The incomplete block stays.** Production launches of `antigravity` (alone or in
  any combo without `gemini`) still refuse with step 06's message, before
  directory creation. Only the D10 refusal is reachable by users in this step.

## 6. Tests

New section **§278**, after §277 and before `# BEGIN SUMMARY`:

```
section "§278: antigravity has its own sandbox home, apart from Gemini CLI's: antigravity/gemini/ is mounted read-write at ~/.gemini and antigravity/config/ at ~/.config/antigravity, created on demand (an older sandbox included, nothing else in it changed) and never through a link or over a non-directory; gemini/ is neither created nor mounted unless gemini runs; a combo of gemini and antigravity is refused before anything is built or started (.fatal under --start, the client exits 6); the path contract lists both homes; --rsync names agy's credential files (#611)"
```

**Setup and conventions.**

- Call `_fx_a6` at the top and end with `_a6_done`. Unset every `_S278_*` /
  `_s278_*` name at the end.
- Unset `SANDY_*` inherited from the live session. `_a6_launch` does that for its
  launches; any direct `bash -c` probe uses `env -i`.
- `_S278_T="$(cd "$(mktemp -d)" && pwd -P)"`.

**The launchable copy (`_S278_L`).**

- Build it with
  `sed '/^# BEGIN antigravity incomplete/,/^# END antigravity incomplete/d' "$SANDY_SCRIPT" > "$_S278_T/sandy-launchable"`.
- `_s278_launch CASE ARGS...` runs `_a6_launch` with `_A6_SCRIPT` swapped to the
  copy and restored afterwards (§256's `_S256_SAVED` pattern). Inside `_a6_bg` the
  swap happens in the background subshell, so it is self-contained.
- Every launch that must reach `docker run` uses the copy. Every refusal launch uses
  the real `sandy` (`_a6_launch`).

**Helpers** (section-local; nothing from another section):

- `_s278_pairs FILE`: every `-v` value in an argv file, one per line.
- `_s278_dst_src FILE DST`: the sources mounted at exactly `DST`.
- `_s278_manifest DIR`: for each entry under DIR, in `find . | LC_ALL=C sort` order,
  one line with the relative path, the type (`f`/`d`/`l`) and the inode
  (`ls -ldi | awk '{print $1}'`). Files add mode (`ls -ld | cut -c1-10`), size
  (`wc -c <`, spaces stripped) and the SHA-256 (`shasum -a 256 || sha256sum`). Links
  add their `readlink`. Directory sizes and times are left out.
- `_s278_refused CASE [RC]`: prints what is wrong, nothing when the launch was
  refused correctly.
  - rc is `${2:-1}`;
  - `out` is non-empty and holds both needles;
  - no agent argv (`_a6_agent_args`);
  - no `^docker build` and no `^docker run` line in `events.log`;
  - no `sh/Dockerfile.full`, `sh/Dockerfile.antigravity` or `sh/Dockerfile.gemini`;
  - `$(_a6_sandbox CASE)` absent.

  This is modelled on `_s277_refused`.
- `_s278_bounded` / `_s278_kill_tree`: copies of `_s277_bounded` / `_s277_kill_tree`.

**Fakes:**

- the existing A6 stubs (`docker` records argv, `curl` passes the two build probes
  under `A6_NET=1`, plus `gh`, `sudo`, `security`, `uname`), from `_fx_a6`;
- the launchable copy of `sandy`, minus only step 06's incomplete block (see (0));
- for (9), the `--rsync` lister functions extracted from the real `sandy`.

Nothing touches the network, Docker or tmux.

**Credentials for combo launches.**

- All launches are non-terminal, so step 04 refuses a codex or grok member with no
  credential. Pass `ANTHROPIC_API_KEY=sk-fixture-a6`, `OPENAI_API_KEY=sk-fixture-a6`,
  `XAI_API_KEY=xai-fixture-a6` and `GEMINI_API_KEY=gm-fixture-a6` as each case
  needs.
- Put `antigravity` first in combos, so `-p` runs it and no first-agent headless
  refusal applies.

| # | Criterion (brief, or added) | Check | Proof against |
|---|---|---|---|
| 0 | (added) The launchable copy is the real `sandy` minus exactly step 06's block | (0a) The real `sandy` contains the needle `The antigravity agent is not complete in this sandy yet` and both marker lines. The copy contains neither. `diff` of the two prints only `<` lines (no `>`), and their count equals the block's length (`awk` between the markers, inclusive). The copy passes `bash -n`. | real file |
| 1 | Brief: the argv mounts the sandbox's `antigravity/` paths read-write, and no Antigravity path resolves into `gemini/` | Launch case `a-alone`: `_s278_launch a-alone A6_NET=1 -- --agent antigravity -p fixture`. Expect rc 0 and an agent argv. (1a) `_a6_pair "$args" -v "$SB/antigravity/gemini:/home/sandy/.gemini"` and `_a6_pair "$args" -v "$SB/antigravity/config:/home/sandy/.config/antigravity"`, exact strings, so no `:ro`. (1b) Exactly one `-v` has destination `/home/sandy/.gemini`, and exactly one `/home/sandy/.config/antigravity`. No `-v` destination lies under either (no sub-mounts this step). (1c) For each source mounted at or under those destinations, `(cd -P "$src" && pwd)` is neither `$SB/gemini` nor under it. No `-v` source at all is `$SB/gemini` or under it. (1d) `$SB/antigravity/gemini` and `$SB/antigravity/config` are directories and not links. `$SB/gemini` does not exist. | real launch path (copy), stub docker |
| 2 | (added) The mapping is exact: antigravity alone mounts its two homes and no other sandbox home | Extract the agent-home mount block with §177's `awk` (its own copy: from `    RUN_FLAGS+=(-v "$SANDBOX_DIR/claude:/home/sandy/.claude")` to `# Feature entries (#381`, with `if _sandy_agent_has claude; then` prepended). Run it under `env -i`, with `_sandy_agent_has` true only for `antigravity`, `SANDBOX_DIR=/SB` and empty credential tempdirs. The `/SB/*` `-v` values, sorted, equal exactly `/SB/antigravity/config:/home/sandy/.config/antigravity` and `/SB/antigravity/gemini:/home/sandy/.gemini`. (2-pre) The extracted block contains `SANDBOX_DIR/antigravity/gemini` and passes `bash -n` (guards against a moved anchor making (2) vacuous). | real code range |
| 3 | Brief: with `antigravity` alone or beside any other agent, `gemini/` is not mounted unless `gemini` is selected | Copy launches, in the background: `a-claude` (`antigravity,claude`), `a-codex` (`antigravity,codex`), `a-opencode` (`antigravity,opencode`), `a-grok` (`antigravity,grok`), `a-four` (`antigravity,claude,codex,grok`), each with `A6_NET=1` and the keys it needs, `-p fixture`. Each: rc 0, an agent argv, the two antigravity pairs of (1a), no `-v` source `$SB/gemini…`, `$SB/gemini` absent, and the partner's own home pair present (`claude/`→`~/.claude`, `codex/`→`~/.codex`, `opencode/config/`→`~/.config/opencode`, `grok/`→`~/.grok`). The partner pair is the control that the launch reached mount assembly. (3-ctl) `g-alone`: the **real** `sandy`, `SANDY_AGENT=gemini GEMINI_API_KEY=gm-fixture-a6 A6_NET=1 -- -p fixture`. rc 0; `-v "$SB/gemini:/home/sandy/.gemini"` present; `$SB/antigravity` absent. This proves the absence checks can see a `gemini/` mount. | real launch paths (copy for antigravity; real `sandy` for the control) |
| 4 | Brief: a combo holding both exits non-zero before any container starts, and the error says they share `~/.gemini` and to run them in separate sessions (any order, with or without other agents) | Real `sandy`, each through `_s278_refused`: (4a) `d-ga`: `-- --agent gemini,antigravity -p fixture`. (4b) `d-ag`: `SANDY_AGENT=antigravity,gemini`. (4c) `d-three`: `SANDY_AGENT=claude,gemini,antigravity ANTHROPIC_API_KEY=…`. (4d) `d-four`: `-- --agent antigravity,codex,gemini,grok` with keys. (4e) `d-cfg`: the host config `$c/sh/config` holds `SANDY_AGENT=gemini,antigravity`, launched with `-- -p fixture` (the source is config, not env). (4f) `d-int`: `-- --agent gemini,antigravity`, interactive (no `-p`). (4g) `d-build`: `A6_NET=1 -- --agent gemini,antigravity --build-only`. Each gives rc 1, both needles, no build, no run, no agent Dockerfile and no sandbox directory. (4h) Ordering: in each of (4a)–(4g), `out` does **not** contain `not complete in this sandy yet`. | real launch paths, stub docker |
| 5 | Brief: `--start` leaves the `.fatal` marker and the client exits 6 | (5a) `d-sup`: `SANDY_AGENT=gemini,antigravity SANDY_DAEMON_SUPERVISOR=1 SANDY_DAEMON_LOG=$_A6_DIR/d-sup/d.log A6_TERM_ON_DETACH=1 -- --start --workspace $_A6_DIR/d-sup/ws`. `_s278_refused d-sup` is empty and `d.log.fatal` exists. (5b) `_s278_bounded 60 d-cli SANDY_AGENT=gemini,antigravity -- --start --workspace $_A6_DIR/d-cli/ws`. `_s278_refused d-cli 6` is empty: rc exactly `6`, not `hung-60s`. | real launch paths |
| 6 | (added) The refusal does not over-reach | (6a) `n-gc`: real `sandy`, `SANDY_AGENT=gemini,claude GEMINI_API_KEY=… ANTHROPIC_API_KEY=… A6_NET=1 -- -p fixture`. rc 0, an agent argv, no needle. (6b) `n-ca`: real `sandy`, `SANDY_AGENT=claude,antigravity ANTHROPIC_API_KEY=…`. rc 1, `out` contains step 06's `not complete in this sandy yet` and **not** `both keep their state in ~/.gemini`. | real launch paths |
| 7 | Brief: a sandbox made before this step launches with `antigravity`; the directory is created, nothing else in the sandbox changes, `SANDY_SANDBOX_MIN_COMPAT` stays `2.0.0` (§51, §60) | **Fixture**, cases `o-agy` and `o-ctl`, built the same way. First launch: the **real** `sandy`, `SANDY_AGENT=claude,gemini ANTHROPIC_API_KEY=… GEMINI_API_KEY=… A6_NET=1 -- -p fixture` (rc 0; creates `claude/`, `gemini/`, the caches). Then write `2.0.0` into `$SB/.sandy_created_version`, and add `gemini/oauth_creds.json` (0600, `{}`) and `gemini/antigravity-cli/state` (agy state left by a hand run). Record `_s278_manifest` of `claude/` and `gemini/`, and the sorted top-level names. Second launch: `o-agy` through the copy with `--agent antigravity -p fixture`; `o-ctl` through the copy with `SANDY_AGENT=grok XAI_API_KEY=…`. (7a) `o-agy`: rc 0; `out` holds `Reusing sandbox` and not `Creating new sandbox`; no compat warning (`Sandbox version`/`below`); `.sandy_created_version` still reads `2.0.0`. (7b) `antigravity/`, `antigravity/gemini/` and `antigravity/config/` are directories, the last two empty. (7c) The `claude/` and `gemini/` manifests are byte-identical before and after (same inodes, modes and hashes), including `gemini/antigravity-cli/state`. (7d) Top-level names after `o-agy` minus `antigravity` equal top-level names after `o-ctl` minus `grok`: whatever else changed is what any agent's launch changes. (7e) The real `sandy`'s `SANDY_SANDBOX_MIN_COMPAT=` line reads `"2.0.0"`, and `_sandbox_compat_classify 2.0.0` (extracted) prints `ok`. §51 and §60 pass unedited. | real launch paths (copy for the second launch), stub docker |
| 8 | Brief: host-side writes into the new directory follow the staging rule (§190) and never write through a planted link (§169) | (8a) **Persistence, no replacement.** After `a-alone` (1), write `antigravity/gemini/antigravity-cli/antigravity-oauth-token` (0600), `antigravity/gemini/config/config.json` and `antigravity/config/credential-user-scope` (0600), standing in for what agy writes. Record `_s278_manifest "$SB/antigravity"`, then relaunch `a-alone`. rc 0, and the manifest is identical (same inodes, modes and bytes: no file was replaced). (8b) **Links planted inside are not followed.** In `a-alone`'s sandbox: `antigravity/gemini/antigravity-cli/settings.json` → `$_S278_T/out1/target` (out1 exists and is empty), and `antigravity/config/cache` → `$_S278_T/out2` (an empty dir). Relaunch: rc 0; `out1` and `out2` are still empty; both links still exist with the same `readlink`. (8c) **A link at a home root is refused.** `l-root`: a fresh copy-launch fixture whose `$SB/antigravity` is a link to `$_S278_T/elsewhere` (an existing empty dir), made by creating `$SB` with `mkdir -p` and `ln -s` before the launch. Expect rc 1; `out` names `$SB/antigravity` and `symbolic link`; no agent argv; `elsewhere` is still empty; the link is unchanged. (8d) `l-gem`: `$SB/antigravity/` is a real dir and `$SB/antigravity/gemini` is a link to `$SB/gemini` (which exists, holding `settings.json`). Expect rc 1, names `antigravity/gemini`, no agent argv, `gemini/` manifest unchanged. This is "no Antigravity path resolves into `gemini/`", under a link. (8e) `l-file`: `$SB/antigravity/config` is a regular file holding `x`. Expect rc 1, `not a directory`, the file unchanged, no agent argv. (8f) `l-sup`: as (8c) with `SANDY_DAEMON_SUPERVISOR=1 SANDY_DAEMON_LOG=… -- --start …`. rc 1 and `.fatal` present. | real launch paths (copy) |
| 9 | (added) `--rsync` / `--rsync-from` name agy's credential files | Extract `_SANDY_RSY_CRED_DIRS=`, `_SANDY_RSY_CRED_NAMES=`, `_sandy_sq`, `_sandy_rsy_cred_find` and `_sandy_rsy_cred_find_sh` from the real `sandy` with `sed -n`. Fixture sandbox `$_S278_T/rs/sb` holds `antigravity/gemini/antigravity-cli/antigravity-oauth-token`, `antigravity/config/credential-user-scope`, `antigravity/config/plugin-secrets.json`, a non-credential `antigravity/gemini/antigravity-cli/settings.json` and a control `codex/auth.json`. (9a) `_sandy_rsy_cred_find` lists exactly those three agy files plus `codex/auth.json` (sorted, relative). (9b) `sh -c "$(_sandy_rsy_cred_find_sh "$sb")"` lists the same set (the remote form). (9c) Both "none matched by name" texts in the real `sandy` contain `antigravity/`: `grep -c` = 2. | real functions on a fixture |
| 10 | Brief: the agent-home mapping covers the new agent, additively | (10a) Slice SPEC §4's "Host-side path contract" section with §177's `awk`. It has a row holding `` `antigravity/gemini/` `` and `` `~/.gemini/` ``, and one holding `` `antigravity/config/` `` and `` `~/.config/antigravity/` ``. The existing `gemini/` row still maps to `~/.gemini/` (additive: nothing removed). (10b) §177 passes unedited (the five agents' mappings are unchanged). | real document; real code range (§177) |
| 11 | (added) The helper itself | `_sandy_sandbox_mkdirs`, extracted, under `env -i` with `SANDBOX_DIR=$_S278_T/mk`. Cases: (11a) all absent → rc 0 and three directories. (11b) Run again → rc 0, inodes unchanged. (11c) A dangling link at `antigravity` → rc 1, nothing created at its target path, message names it. (11d) A FIFO at `antigravity/config` (`mkfifo`) → rc 1, `not a directory`, nothing blocks (run under `_s278_bounded`-style polling, or check that the `[ -d ]` test never opens it). | real function |
| 12 | (added) docs and generated files | (12a) `grep` the `SANDY_AGENT` row of `docs/guide/configuration.md` for `antigravity` and `gemini` on the same line as `~/.gemini`. (12b) The three `regen-*.sh --check` exit 0. | real files and scripts |

**Every probe proves it ran:**

- each launch check reads a non-empty `out`, and its rc is a number (not `lost`);
- (3-ctl) controls the absence checks of (1) and (3), and (6a) controls (4);
- (7d)'s `o-ctl` controls (7c);
- (2-pre) controls (2);
- (11a) controls (11c)–(11d).

**Mutation notes.** Each check names its mutation in its text, as §273 and §277 do
(section 7).

**Unverified here:**

- a real container with these mounts, and agy keeping its sign-in and
  conversations across two sessions;
- `~/.config` ownership in an antigravity session (section 2);
- the host checks on macOS.

These are for the operator's Mac run and step 12's acceptance harness.

## 7. Verification

```sh
bash test/run-tests.sh --only host --sections '§278,§277,§177,§273,§275,§60,51,§208,§89,28a2,28b,28c'
test/regen-config-docs.sh --check && test/regen-template.sh --check && test/regen-doctor.sh --check
bash test/lint-bash32.sh
bash test/run-tests.sh --host-only     # the gate, once, at the end
```

Also confirm by reading:

- `git diff build -- sandy`:
  - The new refusal sits between `_sandy_agent_has()` and `# BEGIN antigravity
    incomplete`, outside §208(18)'s range (which ends at `_SANDY_IS_MULTI=false`).
  - The mount block sits inside §177's extraction range (before `# Feature entries
    (#381`).
  - No `mkdir -p` is used for the antigravity homes.
- `grep -n 'antigravity' sandy`: no new place writes a file into `antigravity/`.

**Mutations** (in a scratch copy of the tree, never this checkout: copy the
worktree to the scratch directory, mutate its `sandy`, and run
`bash test/run-tests.sh --only host --sections '§278'` there. §278 builds its
launchable copy from whatever `sandy` the run uses, so the copy launches carry the
mutation too). Each must turn the named check red:

| Mutation | Expected red |
|---|---|
| delete the combo refusal block | (4a)–(4g), (5a), (5b) |
| refuse only the literal `gemini,antigravity` (`case "$SANDY_AGENT" in gemini,antigravity)`) | (4b)–(4f) |
| drop `_sandy_daemon_fatal` from the refusal | (5a); (5b) becomes `hung-60s` |
| move the refusal below the incomplete block | (4h) |
| move the refusal after `ensure_agent_dockerfile` | (4a) etc. (`Dockerfile.full` written) |
| exempt `--build-only` (`&& [ "$SANDY_BUILD_ONLY" != true ]`) | (4g) |
| mount `$SANDBOX_DIR/gemini` for antigravity too (`if _sandy_agent_has gemini \|\| _sandy_agent_has antigravity` on the gemini mount) | (1c), (3) |
| mount `$SANDBOX_DIR/antigravity` (no `/gemini`) at `~/.gemini` | (1a), (2) |
| drop the `~/.config/antigravity` mount | (1a), (2) |
| append `:ro` to either mount | (1a), (2) |
| replace `_sandy_sandbox_mkdirs` with `mkdir -p` of the three paths | (8c), (8d), (8e), (11c) |
| drop the directory-creation block (mounts only) | (1d), (7b) |
| `mkdir -p "$SANDBOX_DIR/gemini"` inside the antigravity creation block | (1d), (3), (7d) |
| drop `_sandy_daemon_fatal` from the creation block's failure path | (8f) |
| the helper refuses only links, not non-directories | (8e), (11d) |
| remove `antigravity` from `_SANDY_RSY_CRED_DIRS` | (9a), (9b) |
| remove `'*secret*'` | (9a) (`plugin-secrets.json`) |
| delete one contract row from SPEC | (10a) |
| restore step 06's block in the launchable copy (a `sed` that matches nothing) | (0a), and (1)–(3), (7), (8) go red with rc 1 |

## 8. Deviations

- **The layout departs from D10's literal path** (the question at the top). This is
  planned as option A pending the operator's answer. If the answer is B or C:
  - **B:** the mounts become `-v $SANDBOX_DIR/antigravity:/home/sandy/.gemini` and
    `-v $SANDBOX_DIR/antigravity-config:/home/sandy/.config/antigravity`. The helper
    is called with `antigravity antigravity-config`. `_SANDY_RSY_CRED_DIRS` gains
    both names. The contract rows, the "none matched" text, and checks (1), (2),
    (7b) and (8c)–(8e) use the two top-level names.
  - **C:** keep only the `~/.gemini` mount, from `$SANDBOX_DIR/antigravity`, and
    `_sandy_sandbox_mkdirs antigravity`. Drop the `~/.config/antigravity` row and
    pairs. Add an "Unverified/at risk" note that a sign-in may not survive a session,
    for step 08 to measure.
- **"The frozen fixture" cannot be used.** `test/fixtures/frozen-sandbox-1.0` is a
  1.0 sandbox that 2.x refuses on purpose (§60). Criterion 7 is proven instead on a
  sandbox the real `sandy` makes, with `.sandy_created_version` set to `2.0.0`, the
  oldest version the floor accepts. §60's refusal of the frozen fixture stays green
  and unedited.
- **"`--print-state`'s agent-home mapping"** is read as SPEC §4's host-side path
  contract table. `--print-state` carries no agent-home field; consumers apply that
  table to `sandboxes[].path`. No `--print-state` field is added. `agent_args_files`
  and the other per-agent `--print-state` entries are step 09's, per step 06's plan.
- **The home is proven on a copy of `sandy` without step 06's refusal block,** since
  that block is still in force (the brief keeps it until step 08 or 09). Check (0)
  proves the copy differs by exactly that block.
- **Additions beyond the brief:**
  - the link and non-directory refusal (`_sandy_sandbox_mkdirs`);
  - the `--rsync` credential naming;
  - the `--build-only` coverage of the combo refusal;
  - the one-line edit to step 06's refusal message.

## 9. Out of scope

- **Step 08:**
  - `load_antigravity_credentials` and `SANDY_ANTIGRAVITY_AUTH`;
  - the credential probe (it reads `antigravity/gemini/antigravity-cli/antigravity-oauth-token`,
    and should name that path in its refusal so a future agy move is visible);
  - `sandy --login antigravity`;
  - `modelProvider` (`--settings` or a staged `settings.json`);
  - the ADC mount;
  - removing step 06's block (or leaving it for step 09).
- **Rule for steps 08 and 10, recorded here.** Any host-side write into
  `antigravity/gemini/` or `antigravity/config/`:
  - stages with `_sandy_stage_begin` / `_sandy_stage_commit`;
  - adds its directory (for example `antigravity/gemini/antigravity-cli`) to the
    three staging lists: the leftover sweep near `rm -rf "$SANDBOX_DIR/launch"`,
    `_sandy_launch_apply_staged`, and `user-setup.sh`'s rename loop, the last via
    `test/regen-template.sh`;
  - first checks the path with
    `_sandy_path_symlink_component "$SANDBOX_DIR/antigravity/gemini" "<path>"`,
    because the agent can plant links inside the home.
- **Step 09:** the agent command, `build_antigravity_cmd`, the "Launching …" banner
  name, and `agent_args_files` / `SANDY_AGENT_ARGS_ANTIGRAVITY`.
- **Step 10:** first-run seeding, and whether agy reads a workspace
  `.gemini/settings.json`, `.gemini/.env` or `~/.gemini/.env` (issue #611, "still
  open"). The `.agents/` protected path.
- **Step 11:** combos in panes and egress.
- **Step 12:**
  - README's layout tree and `docs/guide/agents.md`'s Antigravity section;
  - the acceptance harness. It should include (i) a census of paths agy writes
    under `$HOME` outside the two mounts, failing on any; (ii) `[ -w ~/.config ]`
    in an antigravity session; (iii) a sign-in that survives a second session.
- **Not planned anywhere:**
  - the `~/.config` root ownership fix (section 2), if the host run shows it is
    needed;
  - the `mirror` combo refusal's missing `.fatal` (top of this plan);
  - `--validate-config` judging combos (it accepts `gemini,antigravity` as it
    accepts `claude,mirror`).

## Operator answers (2026-12-09)

1. **The D10 layout is option A.** `$SANDBOX_DIR/antigravity/gemini/` is mounted at `~/.gemini`, and `$SANDBOX_DIR/antigravity/config/` at `~/.config/antigravity`. `antigravity/` itself is never mounted. The operator revised the D10 row in PLAN.md to match. Options B and C are rejected.
2. **The three smaller choices are all accepted:**
   - the gemini+antigravity combo refusal applies under `--build-only` too;
   - `*secret*` is added to `--rsync`'s credential name patterns for every agent;
   - step 06's "not complete yet" refusal stops listing "sandbox home" as missing.

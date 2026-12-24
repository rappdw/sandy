# Daemon mode and maintenance

Sessions that outlive the terminal, remote access, fleet updates, and a shell inside a running sandbox. Part of the [sandy guides](README.md); back to the [project README](../../README.md).

## Daemon mode

By default a sandy session lives and dies with the terminal that launched it.
**Daemon mode decouples the two** — start a session detached, attach and detach
interactive clients whenever you like, and stop it explicitly when you're done:

```bash
sandy --start      # launch a detached session for this workspace; returns once attachable
sandy --attach     # attach an interactive client (last-attach-wins; a second attach
                   # cleanly displaces the first — no screen mirroring)
sandy --stop       # tear the session down completely (container, networks, lock)
```

The container runs with `--restart unless-stopped`, so a daemon session
**survives a host reboot or Docker restart** — close your laptop, come back
tomorrow, and `sandy --attach` picks up where you left off. `--start` is
idempotent (a second `--start` is a no-op), and running bare `sandy` in a
workspace that already has a daemon session errors with a hint to `--attach` or
`--stop` rather than clobbering it. `--start` is interactive-only (it rejects
`-p`/`--print`).

**First-run dialogs.** Nobody is attached to a daemon session to answer a
dialog, so sandy answers Claude Code's first-run ones before it starts: the
theme picker, the folder-trust prompt for your workspace, the auto-mode offer
and the bypass-permissions warning. The trust and first-run answers are also
written inside the container, so the host does not need `node` (before #505 a
host without `node` skipped the trust step silently).

One limit: `--start` reports ready as soon as the session exists and every
feature entry has passed its 5s startup window. It does not yet check that the
agent got past every dialog, so after changing credentials or Claude Code
versions, `sandy --attach` once to look.

**Feature entries and readiness (2.9.0).** A feature's supervised entry gets a
5s startup window, which now runs alongside the agent: the agent is already
booting while the entries settle, so the session is usable when `--start`
returns `0`. If an entry starts and then exits inside the window, the session
is torn down and `--start` exits `6` (it was `7`, "crash-looping", before
2.9.0); nothing is left running. An entry that cannot start at all (missing,
not executable) still exits `7`. A second `--start` during the first one's
window waits for the same verdict rather than reporting "already running" at
once. A daemon container that comes back on its own (after a reboot or a
Docker restart, with no `sandy --start` watching it) and whose entry fails
idles for 60s, then exits so Docker's restart policy tries again; the next
`sandy --start` for that workspace sees no supervisor behind it, removes it and
starts a fresh session (with a supervisor still alive, it exits `6` instead).
A container that comes back this way and keeps running has no supervisor, so
sandy's end-of-session checks never run for it, and on macOS its file locks may
have lapsed. Since 2.9.0 the next `sandy --attach` or `sandy --start` of that
workspace says so, re-applies the macOS locks and records the protected files'
contents (if no record exists); `sandy --stop` says so too and runs the
session-end checks the supervisor would have run (below). For a fully
protected session, `--stop` it and `--start` again.

### The session-end report of a daemon session

When a session ends, sandy reports protected paths that appeared, changed or
were replaced in the workspace during it (a new `.git/hooks/` hook,
`.github/workflows/` file, `.vscode/` task, `.claude/commands/` command, and so
on; see [Security](security.md)). A terminal session prints that report as it
exits. The report runs once the agent's container has been removed (2.11.1), so
it also covers anything the agent wrote in its last moments. If sandy cannot
confirm the container is gone (Docker unreachable during the teardown), the
report says it is provisional and what to do (for a terminal session:
`docker rm -f <container>`, then launch again). The next launch, or
`sandy --stop` of a daemon session, checks the workspace again once the
container is gone, and records that report until `sandy --ack-report`. A daemon session has no terminal: its supervisor's output goes to a log
file under `~/.sandy/sandboxes/` that nobody reads. So a daemon
session also **records** the report in its sandbox
(`~/.sandy/sandboxes/<name>/.session-end-report`, outside the workspace and
never visible to a container), one block per session headed by the UTC time it
ended. `--stop` of a session with no live supervisor runs the same checks once the
container is gone and records them too (only the changed-file check when the
session's own launch record is missing).

The next `sandy --start`, `--attach`, `--stop` (at its end, so it includes the
report of the session it just stopped) and terminal launch of that workspace
prints the record, and keeps printing it until you acknowledge it:

```sh
sandy --ack-report --workspace /path/to/project   # prints it, then removes it
```

Acknowledging is explicit rather than automatic because a reported path may be
yours and kept on purpose (a `.vscode/` you asked the agent to set up); sandy
cannot tell. A terminal session records nothing, so its report is printed
once, as before.
See
[Installing a relay](features.md#installing-a-relay) for the two failure shapes.

**Exit codes** — `--start`: `0` = ready, `1` = a usage error (`-p` with
`--start`) or a failure not covered below, `6` = the launch was refused before
the container was ready, and the error names the cause: most often an approval
to answer, a missing or expired credential the agent would prompt for (a Codex, Grok or Antigravity workspace, or a combo including one, with no credential that reaches the container is refused with an error naming the agent and its login command, such as `sandy --login codex` or `sandy --login antigravity`, and no container is left running; `--provision` goes through `--start` and fails too, with exit `1`), or a
sandbox below the compatibility floor, but also a config, feature,
named-session or network-isolation error, or (2.9.0; `7` before) a feature
entry that started and then exited inside its startup window, or (2.13.0) an Antigravity pane that did not reach agy's prompt: it showed a sign-in, Settings Error, first-run or unrecognised screen, or agy exited (the message names the screen and the fix, usually `sandy --login antigravity` and then `--start` again; a pane that merely does not answer a read leaves the session running and the client ends with `8`), `7` = the
container is crash-looping
(including a feature entry that cannot start at all), `8` = timed out (600s, wall clock) waiting
for the session, `9` = a named Claude session (`.sandy/sessions/`) did not come
up (the container is left running; see
[Named Claude sessions](agents.md#named-claude-sessions-sandysessions)).
`--attach`: `0` = the session ended while you were attached,
`3` = you detached cleanly and the session is still running, `4` = no such
session (`5` is a `--stop` code, unreachable on `--attach`). `--stop`: `0` = stopped, `4` = no such session,
`5` = teardown failed. `--restart` (2.16.0): `0` = restarted, `4` = no session, `6` = refused before stopping, otherwise the code of the `--stop` or `--start` that failed (see [Restarting a session](#restarting-a-session---restart-2160)). `--stop` waits up to 15s for the session's supervisor to finish its teardown (proxy, networks, lock). If the container is gone but the supervisor is still finishing, `--stop` warns and exits `0`, and a `--start` issued before it finishes finds the workspace locked; wait for the supervisor and retry. Starting several workspaces at once is safe: a launch never removes another launch's proxy while that launch is still starting (#498).

**An unresponsive session** (2.10.1, #548). Sandy checks a session by asking
its tmux server, and the agent can stop that server (it runs as the same
user). Every such check now gives up after a few seconds, and the answer is
"unknown", never "ready" and never "gone". So `--start` exits `8` after three
unanswered checks in a row (seconds, not the full 600s budget), saying why,
and leaves the session running for you to `--attach` or `--stop`;
`--attach` exits `3` after a warning; a bare `sandy` refuses rather than
reaping the container; `--gc` keeps the container and says why; and
`--update-sessions` skips it as active, giving the cause. The supervisor never tears down a
session because it does not answer: after about two minutes it logs one
warning, and `sandy --stop` ends the session.

This is what [`sandy-ui`](https://github.com/rappdw/sandy-ui) uses to keep a
session alive across a VSCode quit/relaunch.

### What the agents in a session are doing (`activity`, 2.14.0)

`sandy --print-state` and `sandy --print-state light` give every entry of
`running_containers[]` an `activity` field. For a session started by sandy 2.14.0
or later it reads the activity record the session's own hooks wrote
(`SANDY_CLAUDE_ACTIVITY`, `SANDY_CODEX_ACTIVITY`) and returns
`{summary, since, sessions[]}`. `summary` is the most urgent state among the
sessions (`waiting`, then `working`, `idle`, `ended`), so a poller can sort on it
first; `sessions[]` lists each session with its own state, when it entered it,
the time of its last hook event, its running subagent count and (for a named
Claude session) its name. Only what was written during **this** launch counts,
and every value is checked before it is shown.

A session in `waiting` has a `detail` saying what it waits for (2.15.0, measured
on Claude Code 2.1.352): `permission_prompt` (a tool permission prompt),
`ask_user` (an `AskUserQuestion` question is open), `plan_approval` (an
`ExitPlanMode` plan is waiting for approval) or `declared` (the turn ended after
the agent ran `sandy-await-input`, see [Agents](agents.md)). `idle_prompt` does not turn
any of the last three into `idle`. Cancelling a question or plan dialog with Esc
fires no hook, so the session stays `waiting` until its next prompt: judge a
wait that looks stale by the session's `last_event_ts`. Activity comes from the
agent's own hooks: a report, never a boundary.

`activity` is `null` when sandy cannot say: a container from an older sandy (or
a proxy sidecar, which has no launch to tie to; tell proxies apart by `image`
or `name`), no hook yet in this launch, an agent without hooks, the key turned
off, or no `node` on the host (a `jq` path is deferred to a follow-up issue). `null` is "unknown", never "idle". An empty
`sessions` with a `null` summary means the record exists and holds no session.
Sandy applies no staleness threshold: an interrupted turn fires no hook, so a
`working` state can outlive the work. Judge it by `last_event_ts`. The first
launch on 2.14.0 rebuilds the base image; until then activity stays `null`.

```sh
sandy --print-state light | jq '.running_containers[] | {sandbox, activity}'
```

### Mapping paths an agent prints (`container_workspace_path`, 2.14.0)

Every entry of `running_containers[]` in `sandy --print-state` and `sandy --print-state light` has `container_workspace_path`: the path the session's workspace is mounted at inside the container (the `workspace` its `/etc/sandy-session.json` reports, and its working directory). Sandy reads it from that launch's own marker copy rather than working it out, so it stays right if the mount rule changes. To map a path P the agent printed to the host, join the entry to `sandboxes[]` on `sandbox` and take its `workspace_path`: P maps to `workspace_path` plus the rest only when P is `container_workspace_path` followed by the end of the string or a `/` (`/home/sandy/dev/p` matches `/home/sandy/dev/p/x`, not `/home/sandy/dev/proj`); leave every other path alone. Two caveats: `workspace_path` is sandy's canonical spelling (on macOS `/Users/...`, and an older record may hold `/System/Volumes/Data/...`), so the mapped path can be spelled differently from what you typed while naming the same file; and paths outside the workspace (`/home/sandy/.claude/...`, `/tmp/...`) are not mapped. The field is `null` for a container from an older sandy and for a proxy sidecar, and `null` does not depend on `node`.

```sh
sandy --print-state light | jq '.running_containers[] | {sandbox, container_workspace_path}'
```

### What each agent says it is doing: status briefs (2.17.0)

Every session has a directory the agents can write a short status into, and a command that collects them. It is the agent's own account of its work, next to `activity` (which sandy measures itself).

An agent writes one file, `<agent>.json` (`claude.json`, `codex.json`, ...), into the directory named by the `brief_dir` member of `/etc/sandy-session.json` (also the `SANDY_BRIEF_DIR` environment variable; it is `/opt/sandy/brief`). The file is one JSON object: `"v": 1`, the text fields `goal`, `needs_you_text`, `done`, `now` and `next`, `needs_you` (`nothing`, `blocking` or `when_convenient`) and `updated_at` (UTC). The full format is in `SPECIFICATION.md`, Appendix C.11. An agent can write its brief with the `sandy-brief` command, which checks the format and stamps `updated_at` itself (see [Writing a status brief](agents.md#writing-a-status-brief-sandy-brief-2170)). A Claude session with permission prompts off keeps its brief current unprompted, at the end of every turn that did work (see [Unprompted status briefs](agents.md#unprompted-status-briefs-2170), `SANDY_CLAUDE_BRIEF`).

```sh
sandy --print-briefs --json | jq -r '.briefs[] | select(.needs_you == "blocking") | "\(.sandbox) \(.agent): \(.fields.needs_you_text)"'
sandy --print-briefs --json --workspace ~/dev/web
```

It prints `{"schema_version":4,"briefs":[...]}`, one element per brief file found, and needs no Docker. A file sandy cannot use still gives an element with a `reason` (`link`, `not_json`, `too_large`, ...), never a silent gap. Text is cut to 300 bytes per field and 1000 per brief, and control characters are replaced.

Treat the text as a claim, not a fact. Every agent in a sandbox shares one user, so any of them (or anything running in the container) can write another agent's file, and a brief from an earlier session stays until its agent replaces it: `updated_at` and `mtime` say how old it is. A sandbox's briefs are not deleted by a restart. `activity` in `--print-state` is sandy's own measurement and the two are never merged; show both if you want both.

### Remote access: what sandy covers, and what sits below it

Three things get conflated when sandy runs on a remote machine (an always-on
workstation or GPU box you reach from a laptop). Sandy owns exactly one of them.

- **Session persistence — sandy's layer.** A daemon session lives on the host
  that ran `sandy --start`, independent of any client. When your SSH or VS Code
  Remote connection drops, only the *client* is gone: the container and its tmux
  session keep running. Reconnect however you like, then `sandy --attach` (from
  the workspace, or with `--workspace PATH`) and carry on. If your client was
  killed mid-attach (a `SIGHUP` from a closed terminal), just run `--attach`
  again; it exits `4` if the session is genuinely gone. A foreground `sandy`
  (no `--start`) is the exception: it is tied to the terminal that launched it
  and cannot be reattached.
- **Connection resilience — below sandy.** Keeping the client link itself alive
  across laptop sleep or a flaky network is a transport problem: Remote-SSH, VS
  Code Remote Tunnels, mosh, Eternal Terminal, autossh and the like. Sandy needs,
  and takes, **zero changes** for any of them — it neither bundles nor checks
  for one, and there is no `sandy --tunnel`. Pick whichever you already trust.
- **Session mobility — not a sandy feature.** Reaching a session *from* another
  device is just the two above: get a shell on the host (SSH, over Tailscale or
  any VPN) and `sandy --attach`. Moving a running session *to* a different
  machine is something sandy does not do; the session stays on the host that
  started it. `sandy --rsync <host>` copies a sandbox's state to another host so
  a new session can start there (and the workspace too, when that host has
  none), and `sandy --rsync-from <host>` pulls one from
  another host to this one. Both refuse while a session is live.

These transports run on the **host**, outside sandy's containers, so they are
orthogonal to its isolation: sandy's network blocking applies to what the
*agent* can reach from inside the container (the `--internal` sidecar and egress
proxy), and a host-side `sshd`, `etserver` or tunnel is neither weakened by it
nor governed by it. Securing the path to your host is the host's business.

### Restarting a session (`--restart`, 2.16.0)

`sandy --restart [--workspace PATH] [--json]` restarts one session with the agents it was started with, so a session you started with `--agent codex` in a workspace whose config says `claude` comes back as `codex`. In order, and all of it before anything is stopped except the last two steps: it finds the workspace's daemon container (none: exit `4`), refuses a workspace that is gone or that sandy now refuses, builds the images with one `sandy --build-only --agent <recorded>`, checks the stored approvals as the start will judge them, runs `sandy --stop`, waits (up to 30 s) while the supervisor still holds the workspace lock, and runs `sandy --start --agent <recorded>`. The conversation resumes, as with `--start`. A container from a sandy older than 2.14.0 recorded no selection; it is restarted with its workspace config's agent, and a warning says so.

`--restart` never answers a prompt. A privileged workspace key, an escaping symlink or a `.sandy/Dockerfile` nobody approved refuses the restart **before** the stop, with exit `6` and the session still running; approve it from a terminal (`sandy --start --workspace PATH` asks, or see `sandy --approvals`), then restart.

The last stderr line is always `restart: <reason>` and nothing is written after it (every other line is also on stderr; with `--json`, stdout carries one result document):

| Exit | Last line | Meaning |
|---|---|---|
| `0` | `restart: restarted` | stopped and started |
| `4` | `restart: no session for /home/u/web` | no daemon container for that workspace |
| `6` | `restart: refused before stopping (approval pending: dockerfile)` | the session is still running; the cause also names a missing or refused workspace, a required image build that failed, or approvals that could not be checked |
| `--stop`'s | `restart: stop failed (exit 5)` | `--start` was not run |
| `--start`'s | `restart: start failed (exit 7): the container is crash-looping` | the session is stopped; a line before it gives the `--start` command (not for `9`, where the container is left running) |

```json
{"schema_version":4,"results":[{"session":"web-1a2b3c4d","workspace":"/home/u/web","result":"restarted","reason":"restarted"}]}
```

`result` is `restarted`, `no_session`, `refused` or `failed`; `reason` is for people. The full contract is in `SPEC_INTROSPECTION.md` (issue #730).

**A restart does not check whether the agent is busy, and a stop loses work.** Everything outside the bind mounts is gone: the container's `/tmp`, anything in `$HOME` outside the mounted directories, running processes and unsaved buffers. Files in the workspace and the sandbox's agent home survive. A caller that wants the agent's work saved must ask the agent to save it before it calls `--restart`.

### Stopping every session (`--stop-all`)

`sandy --stop-all [--dry-run] [--yes] [--json]` lists every daemon session on the host and stops each with the same teardown as `sandy --stop`. On a terminal it asks first; without a terminal it needs `--yes`. `--dry-run` lists the sessions and stops nothing.

Since 2.16.0 it also keeps a record of what it stopped, `$SANDY_HOME/stopped-sessions`: a private text file (mode `0600`, not a contract) with one line per stopped session holding its name, the agents it was started with, and its workspace. The record is replaced after each successful stop, so it lists exactly the sessions the latest run that stopped something has stopped. A session whose stop failed is not in it. A run that stops nothing (no sessions, every stop failed, `--dry-run`, a declined prompt) leaves the record as it was. If the record cannot be written, sandy warns once; the exit code is still decided only by the stops.

Also since 2.16.0, `--json` prints one document of per-session results on stdout, and every other line goes to stderr (without `--json`, text stays on stdout). `--json` cannot be combined with `--dry-run`.

```json
{"schema_version":4,"results":[{"session":"web-1a2b3c4d","workspace":"/home/u/web","result":"stopped","reason":"stopped"}]}
```

`result` is `stopped` or `failed`; `reason` is for people. The full contract is in `SPEC_INTROSPECTION.md` (issue #731). Exit `0` when every session stopped (or there was none), `1` when any stop failed.

Like `--restart`, it does not check whether an agent is busy, and a stop loses whatever lives outside the bind mounts (see the paragraph above). [`--restore-sessions`](#restoring-sessions-after-a-reboot---restore-sessions-2160) reads the record and starts those sessions again.

### Restoring sessions after a reboot (`--restore-sessions`, 2.16.0)

`sandy --restore-sessions [--dry-run] [--yes] [--json]` starts the sessions `sandy --stop-all` recorded in `$SANDY_HOME/stopped-sessions` again, each with the agents it was started with, and takes over every daemon container that is running without its supervisor. It sorts every session into one class:

- **restore**: a recorded session with no daemon container. It runs `sandy --start --agent <recorded>` (the workspace config's agent when the record has none, with a warning).
- **take over**: a daemon container whose supervisor is gone (what Docker leaves after a reboot or a Docker restart, see above), listed in the record or not. It runs `sandy --restart --workspace PATH`, so the session is stopped through the normal teardown and started again.
- **already running**: a recorded session whose container has a live supervisor. Nothing is done.
- **skip**: a workspace that no longer exists or that sandy now refuses, named. It stays in the record.

A supervised session the record does not list is left alone. If two containers carry the same workspace, the first is acted on and a warning names both (`Daemon containers <id12> and <id12> both carry the workspace <path>; acting on <first> only and leaving <second> alone.`); a container with no `sandy.workspace_path` label is left alone with `Daemon container <id12> has no sandy.workspace_path label; leaving it alone.` and appears in no result.

It prints the plan on stderr first. `--dry-run` stops there: nothing is built, started, stopped or rewritten. On a terminal it then asks `[y/N]`; without a terminal it needs `--yes`. Then it builds each agent set's images once, before any session is started or stopped (a session whose required image cannot be built is skipped, a rebuild that is only held back goes on), and then works on one session at a time.

**It never answers an approval.** A restore checks the stored approvals with the recorded agent first; a privileged workspace key, an escaping symlink or a `.sandy/Dockerfile` nobody approved skips that session (`approval pending: dockerfile`). Approve it from a terminal (`sandy --start --workspace PATH` asks, or see `sandy --approvals`) and run `--restore-sessions` again. A session leaves the record once it is running (restored, taken over, or found already running); a skipped or failed one stays, so the next run tries it again. The record is edited line by line, never replaced, so a `--stop-all` that ran in the meantime keeps its lines.

**A take-over is a stop.** Like `--restart` it does not ask whether the agent is busy: whatever the container held outside the bind mounts (its `/tmp`, processes, unsaved buffers) is lost. After a reboot that is only what the agent did since Docker brought the container back.

An unreadable record (a link, not a regular file, or no `# sandy stopped-sessions v1` first line) restores nothing from it; a malformed line is skipped. Each is named in a warning and gives a `failed` result with a null `session` and `workspace`; unsupervised containers are still taken over.

`--json` prints one document of per-session results on stdout, every text line staying on stderr:

```json
{"schema_version":4,"results":[{"session":"web-1a2b3c4d","workspace":"/home/u/web","result":"restored","reason":"restored"}]}
```

`result` is `restored`, `taken_over`, `already_running`, `skipped` or `failed`. With `--dry-run --json` it is the planned `restore`, `take_over`, `already_running` or `skip`, and nothing is done. `reason` is for people. The full contract is in `SPEC_INTROSPECTION.md` (issue #732). Exit `0` when every session ended running (or there was none), `1` when any was skipped or failed, the record could not be read, or the run needed `--yes` and had none. Declining the prompt exits `0` with `results` `[]`, unless the record could not be read in full: those `failed` results are kept and the exit is `1`.

**Rebooting the machine:**

1. Planned: `sandy --stop-all --yes`, reboot, then `sandy --restore-sessions --yes`. Every session comes back with its agent and conversation.
2. Unplanned (power loss, an update that rebooted): Docker may have restarted the agent containers, but their supervisors are gone. After boot, `sandy --restore-sessions --yes` takes over each one.

Sandy does not ship an on-boot unit. If you wire `sandy --restore-sessions --yes` into one, it runs with no terminal, so any session with an approval pending is skipped and reported, not answered.

## Fleet updates (`--update-sessions`)

Daemon sessions can sit up for days, running an ever-staler image. `sandy --update-sessions` is a **global** maintenance command (ignores cwd — it operates on every daemon session on the host) that refreshes each session's images and rolling-restarts the ones that came out stale:

```bash
sandy --update-sessions --dry-run           # show the plan, refresh images, restart nothing
sandy --update-sessions --yes               # restart every stale session, no confirmation prompt
sandy --update-sessions --idle-for 30 --yes # only restart sessions idle 30+ minutes (cron-friendly)
sandy --update-sessions --rebuild --yes     # force a rebuild before checking staleness (each image once, however many sessions share it)
sandy --update-sessions --yes --workspace ~/dev/myproj   # scope to ONE session (per-session update)
sandy --update-sessions --dry-run --json   # one JSON document of per-image build results on stdout
```

Sessions are grouped by the agents they were started with (the selection each container recorded at launch), and **once per group** it runs `sandy --build-only --agent <that selection>` from one session's workspace, so a shared image is checked and built once however many sessions use it (2.16.0, #729). A session from a sandy older than 2.14.0 recorded no selection; it is refreshed on its own with its workspace config's agent, and a warning says so. It then compares the running container's image ID against the freshly-built one — for the agent container **and** its egress-proxy sidecar, so a proxy image refresh (the monthly base/stdlib refresh, or a proxy fix) reaches live sessions even when the agent image did not change; the plan says `restart (proxy stale)` for those — and, for anything stale, does `sandy --stop` followed by `sandy --start` for you. `--dry-run` still refreshes images (so the printed plan reflects reality) but never stops or starts anything. Without `--idle-for`, every stale session is a restart candidate; a TTY without `--yes` gets a y/N confirmation, and a non-interactive run without `--yes` refuses with exit `1` — pass `--yes` explicitly for cron/launchd. A restart starts the session with the agents it was started with (`--start --agent <recorded>`), so a session you started with `--agent codex` in a workspace whose config says `claude` comes back as `codex`. A group whose image build fails is reported (`Build failed for <session>` with the tail of its build log) and its sessions are skipped, and the run goes on to the other groups. **A required build that failed makes the run exit `1`** (with or without `--json`, also under `--dry-run` and when there is nothing to restart), so a cron job notices it; so does a failed restart, and a non-interactive run without `--yes` when there is something to restart. Everything else exits `0`, including an optional rebuild that failed and left the existing image in place (the result is `held_back`).

With `--json`, stdout carries one JSON document and nothing else (the plan and progress go to stderr):

```json
{"schema_version":4,"results":[
 {"image":"sandy-claude-code","sessions":[{"session":"web-1a2b3c4d","workspace":"/home/u/web"}],"result":"built","reason":"rebuilt"},
 {"image":"sandy-codex","sessions":[{"session":"api-5e6f7a8b","workspace":"/home/u/api"}],"result":"failed","reason":"build failed (docker build exit 17) and no previous image exists"}]}
```

One entry per image, with `result` one of `built`, `current`, `held_back`, `failed`, or `skipped` (a session whose workspace is missing or refused, which is never refreshed or restarted; it does not change the exit code). The same image can appear in more than one entry, so do not key on `image` alone; `reason` is for people. The full contract is in `SPEC_INTROSPECTION.md`.

A cron/launchd recipe for a nightly quiet-hours refresh:

```cron
0 3 * * * /path/to/sandy --update-sessions --idle-for 30 --yes >> ~/.sandy/update-sessions.log 2>&1
```

A `--start` or an ordinary launch that races a fleet update, and finds the same image stale, waits for the build that is running and uses it instead of building the image a second time (2.16.0, #727; see Troubleshooting, "Waiting for sandy (pid …) to finish building …").

A changed `decide-with-me` or `sitrep` skill (a new thinkkit release with different file content, 2.15.0 and 2.17.0) makes the Claude image stale like a Claude Code release does, so the next `--update-sessions` restarts running daemon sessions with it. A release whose file is unchanged changes nothing. `SANDY_CLAUDE_DECIDE=0` and `SANDY_CLAUDE_BRIEF=0` (both) or `--no-update-check` skip the lookup.

Restarted sessions carry a `sandy.updated_at` container label so tooling (e.g. `sandy-ui`) can distinguish "restarted for an image update" from a session you stopped and started yourself.


## Getting a shell inside a running sandbox (`sandy --exec`)

```sh
sandy --exec                  # interactive shell in this workspace's container
sandy --exec -- codex login --device-auth   # or simply: sandy --login codex
sandy --exec --workspace ~/other-project -- git status
sandy --exec --dry-run        # print the docker exec command, run nothing
```

**Do not hand-roll this.** The obvious form is wrong in a way that does not announce itself:

```sh
docker exec -it -u sandy <container> /bin/bash      # -> "I have no name!"
```

The image creates the user with `useradd -u 1001 sandy`, but sandy bind-mounts a generated `/etc/passwd` carrying **your** uid so bind-mount ownership works. Docker resolves `-u <name>` against the container's *image* filesystem, not the runtime mount — so `-u sandy` runs as **uid 1001**. The prompt reading `I have no name!` is the harmless symptom; the real one is that every write lands as the wrong owner on a workspace mount owned by you.

`--exec` uses the numeric `-u $(id -u):$(id -g)`, sets `-w` to the container-side workspace path, and sets `HOME` explicitly (as root, `HOME=/root` sits on the read-only rootfs — which is why an in-container `codex logout` fails with `Read-only file system`). It finds a daemon container by label and a foreground one by exact name, exits `4` when the workspace has no running container, and otherwise passes the command's own exit status through.

For an interactive *agent* session, attach to the tmux session instead: `sandy --attach`.

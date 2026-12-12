# Step 13: `--gc` and the launch sweep reap stranded proxies whatever their image's tag (#679)

Closes #679. Suggested commit subject:

    step 13: --gc and the launch sweep reap stranded proxies whatever their image's tag (#679)

The body ends with `Fixes #679.` (D6).

Planned on branch `step-13-reap-stranded-proxies` at `d8ce9fb` (`SANDY_VERSION`
`2.13.1-dev`). Line numbers below are from that commit; search by the quoted text,
not the number.

**This step can be done as briefed. No operator decision changes:** no row of the
PLAN.md Decisions table, no security invariant or compatibility rule in `CLAUDE.md`,
no record under `decisions/`. No new dependency. No acceptance criterion is dropped.
No config key, flag, exit code or introspection field is added; `schema_version`
stays `4`; `SANDY_VERSION` is not touched (D5). No generated file changes.

**No existing test is edited.** PLAN.md's conventions forbid editing an existing test
the brief does not name, and five existing harnesses (§79, §109, §277(21),
and two Python contract tests) extract `_sandy_dead_owner_containers_list` or
`_sandy_reap_stranded_proxies` *alone* and evaluate it. A shared helper function
would be undefined in those harnesses and break them. So the classification is one
block of code, written **byte-identically inside both functions**, between marker
comments, and the new §285 checks that the two copies are identical (the same
technique as the two feature projectors, §135) and that both sweeps give the same
answer on the same rows. Section 5 lists the literal strings the existing presence
checks grep for, which the block must keep.

Two additions beyond the brief, both small (section 8):

1. Agent containers also get a run-time `sandy.role=agent` label, not only proxies
   `sandy.role=proxy`. A run-time label overrides an image label of the same key, so
   a `LABEL sandy.role=proxy` planted in an approved `.sandy/Dockerfile` cannot make
   a new agent container look like a proxy.
2. `--gc`'s plan says on stderr which `sandy-*` containers it could not identify and
   is leaving alone ("Fail loudly"; the bug was a silent `continue`). `--print-state`,
   `--doctor` and the reaper's own re-probe stay silent.

## 1. Outcome

Both sweeps decide what a container is from what it is, not from its image's current
tag:

- **Proxy:** image name `sandy-proxy` (as today), or the run-time label
  `sandy.role=proxy` (new proxies), or the command `/usr/local/bin/sandy-proxy`
  (every proxy since 0.14.0, the first one). It must also be named
  `sandy-proxy-<sandbox>`.
- **Agent:** a known agent image name (as today), or the run-time label
  `sandy.role=agent` (new agents), or the `sandy.managed` label (every sandy-built
  image since 1.3.0 carries it, and agent containers inherit it; agent and proxy
  runs have also set it at run time since 1.3.0). Proxy identity is tested first, so
  `sandy.managed` on a proxy does not make it an agent.
- **Neither:** skipped, never reaped. `--gc`'s plan names it on stderr.

The fields come from the one `docker ps -a` each sweep already runs, now with
`--no-trunc` and three more columns (`sandy.role`, `sandy.managed`, `{{.Command}}`).
No `docker inspect` is added.

As a result, a proxy left on an image a rebuild untagged, with no agent container and
no held workspace lock, is reaped at the next launch (with the existing warning) and
listed and reaped by `--gc`. A daemon agent on an untagged image is judged by `--gc`
like a tagged one, and `--print-state`'s `orphaned_containers`, which calls the same
lister, agrees with it. The agent and proxy `docker run`s carry `sandy.role`.
New host section **§285** proves it against a fake `docker` that renders `docker ps`
output the way the real CLI does, and against the real launcher for the launch
sweep and the labels.

## 2. Findings

**Where the sweeps decide by name** (read in `sandy` at `d8ce9fb`):

- `_sandy_dead_owner_containers_list` (line 7851) runs
  `docker ps -a --filter 'name=^/sandy-' --format '{{.ID}}|{{.Names}}|{{.State}}|{{.Label "sandy.daemon"}}|{{.Image}}'`.
  Pass 1 stashes rows whose `${_cimg%%:*}` is `sandy-proxy`, classifies rows whose
  image base is in a fixed agent list, and `continue`s past every other row with no
  word (line 7872, `*) continue ;;`). Pass 2 judges each stashed proxy by its paired
  agent being in the pass-1 KEPT set, then by `_sandy_sandbox_lock_held` (#498).
  Callers: `--gc`'s plan (`reap` mode, line 9889), `_sandy_gc_reap_containers`
  (`reap`, `_SANDY_GC_QUIET_KEEP=1`, line 7999), `--print-state` full
  `orphaned_containers` (default mode, line 8858), `--doctor`'s runtime count
  (default mode, line 12783).
- `_sandy_reap_stranded_proxies` (line 7968, called at line 19530 on every launch
  after the fast paths and before config loading) runs
  `docker ps -a --filter 'name=^/sandy-proxy-' --format '{{.Names}}|{{.Image}}'`
  and skips any row whose image base is not `sandy-proxy`. Then, per proxy: kept
  when `docker ps -a --filter "name=^/sandy-${_sb}$"` prints the agent's name, kept
  when the lock is held, otherwise `warn "Removing stranded egress proxy $_name (its
  agent container is gone)."` and `docker rm -f`.

**What `docker ps` prints, checked in the CLI and daemon source** (fetched with
`gh api repos/docker/cli/contents/cli/command/formatter/container.go` and
`repos/moby/moby/contents/daemon/container/view.go`, `daemon/list.go`,
`daemon/commit.go`, default branches, 2026-12-11; no daemon could be run here):

- `{{.Image}}`: the daemon sets the summary's `Image` to the image **id**
  (`sha256:…`) when the reference the container was created with no longer
  resolves to the same id (`refreshImage` in `daemon/list.go`). The CLI then prints
  the 12-hex truncated id, or the full `sha256:<64 hex>` under `--no-trunc`. A
  still-tagged image prints as the reference given to `docker run` (`sandy-proxy`).
  This is the bare id the issue saw.
- `{{.Command}}`: the daemon builds it as `Path` alone when there are no args, else
  `Path` + space-joined args (args containing a space are wrapped in `'…'`). The CLI
  returns `strconv.Quote(command)`, so **the printed value has literal double quotes**
  (`"/usr/local/bin/sandy-proxy"`) and newlines are escaped (one row per line). It is
  cut to 20 display characters (19 + `…`) **unless `--no-trunc`**: truncated,
  `/usr/local/bin/sandy-proxy` reads `"/usr/local/bin/sand…"`, which cannot tell it
  apart from another binary. So `--no-trunc` is required.
- `docker run --init` does not change `Path`: the init process is added to the
  OCI spec, not to the container's `Path`. (Only the agent uses `--init`; the proxy
  does not.)
- `{{.Label "k"}}` reads the container's `Config.Labels`, which at create time are
  the run-time labels **merged with the image's labels**, a run-time label winning
  over an image label of the same key (`merge` in `daemon/commit.go`). So
  `sandy.managed` (image `=1`, run `=true`), `sandy.proxy_src` and
  `sandy.proxy_epoch` (proxy image, 2.7.0+) are visible on the container row, and a
  run-time `sandy.role` overrides any image `sandy.role`.
- `--no-trunc` also prints the full 64-hex `{{.ID}}` (fine: `docker exec` takes it)
  and, for `{{.Names}}`, every name including legacy `--link` aliases joined by
  commas. Sandy never uses `--link`, so a sandy container has one name.
- `{{.Labels}}` (all labels) is comma-joined and sorted; use `{{.Label "…"}}` per key
  instead, so no parsing is needed.

**What identifies a proxy without its tag, and since when** (`git log -S`, mapped
with `git describe --contains`):

| Mark | Where | Since | Covers old proxies |
|---|---|---|---|
| `ENTRYPOINT ["/usr/local/bin/sandy-proxy"]`, no args on `docker run` | `generate_dockerfile_proxy` (lines 15136, 15165), `proxy_run` (line 23256) | 0.14.0 (`f68eb3c`, the first proxy) | all |
| image labels `sandy.proxy_src`, `sandy.proxy_epoch` | proxy `docker build` (line 22756) | 2.7.0 (`08d24ea`) | 2.7.0+ only |
| run label `sandy.managed=true` | `proxy_run` (line 23277) | 1.3.0 (`11f4ca6`) | not a proxy mark: agents carry it too |
| run label `sandy.role=proxy` | new in this step | 2.13.1 | new only |

The command is the only mark every proxy has, so it is the retroactive rule; the
new label is the forward one, so a later change of the proxy's entrypoint path does
not silently undo this fix. `sandy.proxy_src` is not needed (the command covers
everything it would).

**What identifies an agent without its tag:** the `sandy.managed` label (image label
on every sandy build since 1.3.0, inherited by agent images through `FROM`, and the
run label since 1.3.0), the `sandy-` name (the filter), and `sandy.daemon=true` for
daemon agents. Agent images use `ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]` (the
eight agent Dockerfiles), but a project `.sandy/Dockerfile` may change it, so the
command is not used for agents. A pre-1.3.0 agent container on an untagged image has
no label and stays unidentified: skipped, and named in `--gc`'s plan.

**Other containers sandy names `sandy-*`:** only the agent (`--name "$CONTAINER_NAME"`,
lines 27777–27827) and the proxy (`--name "$PROXY_CONTAINER"`, line 23260). The
`docker run --rm --entrypoint cat|test|bash` probes have no `--name`.

**Existing tests that extract or pin these functions** (they must keep passing
unedited):

- §79 (run-tests.sh ~5376–5420, 5500–5700): its `docker` shim answers any
  `ps` with `$2 = -a` with fixed **five-field** rows `id|name|state|daemon|image`,
  and keys `exec` on `$4` (the container id). Structural greps on the lister:
  `"$_img_base" = "sandy-proxy"` must be present, `sandy-proxy-*) _sbname=` and
  `sandy\.daemon_pid` must be absent, `_kept_agents` present. It counts
  `--label "sandy.managed=true"` at least twice in the file. A shim row is named
  `unrelated` (no `sandy-` prefix) and the dry-run output, **stderr included**, must
  not contain `unrelated`.
- §109(6)–(12) (~10132–10180): greps in `_sandy_reap_stranded_proxies` for
  `docker ps -a --filter "name=^/sandy-` and `sandy-proxy" ]`; the behavioral stub
  answers `ps` by the `name=^/…` filter with two-field rows `name|image`, and the
  harness evaluates the function alone with only `warn` defined.
- §277(21a) (~38914): evaluates the lister alone under `env -i` with
  `docker() { printf "%s\n" "$ROW"; }` and expects `c1|sandy-ws-12345678|exited||sandy-antigravity:latest`
  listed and `…|sandy-unknown:latest` not listed, output empty.
- `test/test_production_contracts.py` `test_stranded_proxy_reaper_spares_a_launch_in_progress`
  and `test_gc_spares_the_proxy_of_a_launch_in_progress` (lines 371–399): evaluate the
  sweep or the lister with `_sandy_lock_state` and `_sandy_sandbox_lock_held` only; the
  `docker()` stub matches `"$1 $2" = "ps -a"` and `*"name=^/sandy-proxy-"*`, and
  answers with `name|image` or `id|name|state|daemon|image` rows.
- §92(c2) (~7020–7095): every `$(… docker …)` inside the lister must contain
  `trap - ERR` or `|| true`.

Consequences, all in section 4 and 5: keep `ps -a` as the first two arguments
(`docker ps -a --no-trunc …`), keep the existing fields first and in their order and
append the new ones, keep the literals above, define no new function that either
function calls.

**Dead end to avoid:** `docker inspect` per container (or `.Config.Image`, which keeps
the original reference `sandy-proxy` after the tag moves, as `_sandy_update_proxy_stale`
uses). It would identify both kinds, but costs a call per container on the
`--print-state` path and is not needed; and a helper function, for the reason above.

**Not checkable here:** a real Docker daemon, Docker Desktop or OrbStack on macOS,
Podman's `docker` emulation. The behaviour above is from the source. The operator can
confirm it on the Mac, read-only, with:

    docker ps -a --no-trunc --filter 'name=^/sandy-' --format '{{.Names}}|{{.Image}}|{{.Label "sandy.role"}}|{{.Label "sandy.managed"}}|{{.Command}}'

Expected for a stranded proxy on a rebuilt image: `sandy-proxy-<sb>|sha256:<64 hex>||true|"/usr/local/bin/sandy-proxy"`.

## 3. Files

| File | Change |
|---|---|
| `sandy` | `_sandy_dead_owner_containers_list` and `_sandy_reap_stranded_proxies`: the new `ps` formats and the identical classification block; the lister's stderr note for an unidentified `sandy-*` container in `reap` mode; their header comments (the "decided by IMAGE" paragraphs, around lines 7781–7850 and 7924–7962). `start_proxy_sidecar`'s `proxy_run`: add `--label "sandy.role=proxy"`. The `RUN_FLAGS` label block (line 27829–27835): add `RUN_FLAGS+=(--label "sandy.role=agent")` and rewrite the #36 comment ("NOT the operative predicate") to say what each label is now used for. |
| `test/run-tests.sh` | New section **§285** at the end of the sections (after §284), with its own fake `docker` (section 6). No existing section changes. |
| `SPECIFICATION.md` | §1 `--gc` row (line 107): one clause, containers are recognised by what they run, not their image's tag. §5 "Unified Resource Reclaim": the provenance paragraph's last sentence (line 746: `sandy.managed=true` is now the agent fallback, and `sandy.role`), the "Container-liveness predicate" paragraph and the Pass 1 / Pass 2 headers (lines 748–757): the classification rules of section 5 and the stderr note. §8 proxy bullet (line 1015): the proxy run carries `--label sandy.managed=true --label sandy.role=proxy`. The stranded-proxy bullet (line 1020): "(by image, not name prefix)" becomes the shared classification, untagged images included (2.13.1, #679). The internal-labels sentence (line 389): add `sandy.role` (`agent` or `proxy`, run-time). Appendix E.2 (line 3186): add `--label sandy.managed=true` and `--label sandy.role=agent`. |
| `SPEC_INTROSPECTION.md` | The `orphaned_containers` note (~line 883): one sentence, a container is counted whatever its image's current tag (2.13.1, #679); no field change, no `schema_version` change. |
| `docs/DESIGN-NOTES.md` | `sandy --gc` section (line 364): replace "The image-name gate (not the `sandy.managed` label) is the operative container predicate" with the new rules, and add an incident record "Stranded proxies on an untagged image (#679, 2026-12-11)": what was seen (13 proxies on macOS, sandy 2.13.0, after `--stop-all` and `--gc`), the cause (tag moved on rebuild, `--restart on-failure:5` revived them, both sweeps matched image names and skipped bare ids silently, the `--gc` dangling-image lister could not reclaim the images they held), the fix and why each mark was chosen (the table in section 2), and the residual gap (pre-1.3.0 agent containers on an untagged image: no label; skipped and named). |
| `docs/guide/configuration.md` | The `--gc` row (line 137): "dead-owner containers (agents and egress proxies, including ones left on an image a rebuild replaced)". |

No generated file changes (`doctor.sh` and `templates/user-setup.sh.tmpl` contain
neither function; no key or flag changes). The verifier still runs the three
`--check`s.

## 4. Interfaces

**`_sandy_dead_owner_containers_list [reap]`**: signature, output (one container name
per line on stdout) and callers unchanged. Its `ps` becomes exactly:

    docker ps -a --no-trunc --filter 'name=^/sandy-' \
        --format '{{.ID}}|{{.Names}}|{{.State}}|{{.Label "sandy.daemon"}}|{{.Image}}|{{.Label "sandy.role"}}|{{.Label "sandy.managed"}}|{{.Command}}'

read with `IFS='|' read -r _cid _cname _cstate _cdaemon _cimg _ck_role _ck_managed _ck_cmd`
(the command is last, so a `|` inside it stays in `_ck_cmd`).

**`_sandy_reap_stranded_proxies`**: unchanged signature and warning. Its `ps` becomes:

    docker ps -a --no-trunc --filter 'name=^/sandy-proxy-' \
        --format '{{.Names}}|{{.Image}}|{{.Label "sandy.role"}}|{{.Label "sandy.managed"}}|{{.Command}}'

read with `IFS='|' read -r _name _img _ck_role _ck_managed _ck_cmd`. The paired-agent
check (`docker ps -a --filter "name=^/sandy-${_sb}$" --format '{{.Names}}'`) and the
lock check are unchanged.

**The classification block**, identical bytes in both functions, between
`# BEGIN container kind (#679)` and `# END container kind` lines (the marker lines
themselves identical too, same indentation in both). Inputs: `_ck_name`, `_ck_img`,
`_ck_role`, `_ck_managed`, `_ck_cmd`; it may use `_img_base` as scratch; it sets
`_ck_kind` to `proxy`, `agent` or empty. Each function declares all of these `local`
and assigns `_ck_name` / `_ck_img` from its own row variables before the block. Rules,
first match wins:

1. `_img_base="${_ck_img%%:*}"`; `[ "$_img_base" = "sandy-proxy" ]` → `proxy`.
2. `_img_base` in `sandy-base|sandy-claude-code|sandy-gemini-cli|sandy-codex|sandy-opencode|sandy-grok|sandy-mirror|sandy-full|sandy-antigravity|sandy-project-*|sandy-skills*` → `agent` (the list moves here from the lister's `case`, unchanged).
3. `_ck_role` is `proxy` or `agent` → that.
4. `_ck_cmd` is exactly `"/usr/local/bin/sandy-proxy"` (with the double quotes docker
   prints) or exactly `/usr/local/bin/sandy-proxy` (unquoted, for a `docker`
   emulation that does not quote) → `proxy`. No prefix match: `…/sandy-proxy -x` or
   `…/sandy-proxy2` is not a proxy.
5. `_ck_managed` non-empty → `agent`.
6. Otherwise empty.

Then the name gate: `proxy` requires `_ck_name` to match `sandy-proxy-?*`; `agent`
requires `sandy-?*`; otherwise `_ck_kind` becomes empty. Illustrative shape:

```bash
        # BEGIN container kind (#679)
        _ck_kind=""
        _img_base="${_ck_img%%:*}"
        if [ "$_img_base" = "sandy-proxy" ]; then
            _ck_kind=proxy
        else
            case "$_img_base" in
                sandy-base|...|sandy-skills*) _ck_kind=agent ;;
                *) case "$_ck_role" in
                       proxy|agent) _ck_kind="$_ck_role" ;;
                       *) case "$_ck_cmd" in
                              '"/usr/local/bin/sandy-proxy"'|/usr/local/bin/sandy-proxy) _ck_kind=proxy ;;
                              *) [ -z "$_ck_managed" ] || _ck_kind=agent ;;
                          esac ;;
                   esac ;;
            esac
        fi
        case "$_ck_kind:$_ck_name" in
            proxy:sandy-proxy-?*|agent:sandy-?*) : ;;
            *) _ck_kind="" ;;
        esac
        # END container kind
```

**Lister pass 1** after the block: `proxy` → stash the name for pass 2 (as today);
`agent` → today's daemon / foreground logic, unchanged, with `_sbname="${_cname#sandy-}"`;
empty → when `$_mode = reap`, `${_SANDY_GC_QUIET_KEEP:-0} != 1` and the name starts
with `sandy-`, print on stderr (same `printf '%b[sandy]%b %s\n' "${YELLOW:-}" "${NC:-}"`
form as `_sandy_gc_probe_has_session`'s keep note):

    [sandy] kept <name>: not recognised as a sandy agent or egress proxy (image <image>), so --gc leaves it

then `continue`. Pass 2 unchanged.

**Sweep** after the block: anything but `proxy` → `continue` (silent: this runs on
every launch). Then `_sb="${_name#sandy-proxy-}"` and the rest as today.

**Labels on `docker run`** (internal, like `sandy.managed`; not part of a published
contract):

| Container | New run label |
|---|---|
| proxy (`proxy_run`, next to `--label "sandy.managed=true"`) | `--label "sandy.role=proxy"` |
| agent (`RUN_FLAGS`, next to `--label "sandy.managed=true"`) | `--label "sandy.role=agent"` |

Both as their own array elements, one `--label` per line, so §79's count of
`--label "sandy.managed=true"` is unchanged.

No message, exit code, flag, key or introspection field changes, apart from the new
`--gc` stderr note.

## 5. Behaviour and edge cases

- **Literals the existing checks grep for, which must stay:** in the lister,
  `"$_img_base" = "sandy-proxy"` and `_kept_agents`, and no `sandy-proxy-*) _sbname=`
  and no `sandy.daemon_pid`; in the sweep, `docker ps -a --filter "name=^/sandy-`
  (the unchanged paired-agent line satisfies it) and `sandy-proxy" ]`. Rule 1 written
  as `[ "$_img_base" = "sandy-proxy" ]` satisfies both. Every `$(… docker …)` in the
  lister keeps `trap - ERR` (§92(c2)).
- **`ps -a` stays the first two arguments** of both `ps` calls; put `--no-trunc` after
  `-a`. The contract tests' stubs match `"$1 $2" = "ps -a"`.
- **Old five- and two-field rows still work.** Rows from §79's shim, §109's stub and
  the contract tests have no role, managed or command columns: `read` leaves them
  empty, and rules 1–2 classify those rows by image as today. A row from a name the
  filter would not pass (`unrelated`) gets no note, because the note requires the
  `sandy-` prefix.
- **Proxy identity is tested before `sandy.managed`.** Every proxy carries
  `sandy.managed` (run and image), so testing it first would make every untagged proxy
  an agent.
- **Image name is tested before labels and command.** An old container on a tagged
  image is classified exactly as before. A project image with a planted
  `LABEL sandy.role=proxy` is still `sandy-project-*` while tagged; once untagged, a
  container started by this or a later sandy has the run label `sandy.role=agent`,
  which overrides it.
- **The B2 case (a workspace named `proxy`)** gives an agent container named
  `sandy-proxy-<hash>`. Tagged: rule 2. Untagged: rule 3 (`agent`) or, from a sandy
  before this step, rule 5 (its command is the entrypoint script, not the proxy's).
  Never a proxy, so neither sweep reaps it as one. The only way left to make such an
  agent look like a proxy is an approved project Dockerfile that sets
  `ENTRYPOINT ["/usr/local/bin/sandy-proxy"]` *and* a container started by a sandy
  older than this step; that agent could not run sandy's entrypoint anyway. Accepted;
  recorded in DESIGN-NOTES.
- **A proxy-marked container not named `sandy-proxy-*`** is skipped (and noted by
  `--gc`), never stripped to a wrong sandbox name. Today a `sandy-proxy`-imaged row
  with another name would be judged with its full name as the sandbox; nothing sandy
  starts looks like that.
- **The launch sweep keeps its narrower predicate**: a proxy is reaped only when no
  container named `sandy-<sb>` exists in any state and the lock is not held (live
  holder or no pid written yet, #498). It does not use the agent half of the
  classification, and never reports unidentified containers (it runs on every
  launch).
- **`--gc` keeps its liveness predicate**: an untagged daemon agent is probed with
  `has-session` like a tagged one (reap-mode retry included) and kept on success, on
  an unknown answer (124/137), reaped on failure or when not running; an untagged
  foreground agent is judged by its lock. Its proxy follows it through the KEPT set.
- **`--print-state` and `--doctor`** call the lister without `reap`, so the note is
  never printed there, and their counts equal the number of names `--gc`'s plan
  lists for the same `docker` state (the zombie probe is single-shot, which gives
  the same answer against a static fake).
- **`--no-trunc` IDs** are 64 hex; `_sandy_gc_probe_has_session` passes the id to
  `docker exec`, which accepts it. Nothing prints the id.
- **Portability:** no new external command; `case` patterns only; the `…` byte never
  appears in sandy's code (only in the fake). The `--format` string contains double
  quotes inside single quotes, as the current `{{.Label "sandy.daemon"}}` does.

## 6. Tests

New section **§285** (the next free number: §284 is the last section on this branch,
D7 starts at §270, and no branch uses §285 — `git log --all -S'section "§285'` is
empty). Title:

    §285: --gc and the launch sweep recognise a proxy or an agent by what it runs, not its image's tag: an untagged proxy with no agent and no held lock is reaped by both, one with its agent or a held lock is kept, an agent named sandy-proxy-<hash> is never a proxy, an untagged daemon agent is judged like a tagged one and --print-state's count agrees, an unidentified container is skipped and named; agent and proxy runs carry sandy.role (#679)

It survives `set -euo pipefail` and the ERR trap, makes its own
`D="$(cd "$(mktemp -d)" && pwd -P)"`, unsets the `SANDY_*` it inherits (`env -i` or
`_a6_launch`, which does), calls `_fx_a6` at the top and ends with `_a6_done`.

**The fake (section-local, under `$D/bin/docker`, against which every sweep check
runs).** A bash stub that hands `ps` to a Python renderer written by the section
(`python3 -I "$D/ps.py" "$@"`) and, for anything else, appends `docker <args>` to
`$S285_LOG` and handles: `exec -u <uid> <id> timeout …` → exit 0 when `<id>` is a
prefix of an alive row's id, 1 otherwise; `stop` → 0; `rm -f <name>` → append the
name to `$S285_GONE` and exit 0; anything else → exit 0 with no output. The renderer
reads the rows from a fixture file and mirrors the CLI as checked in section 2:

- rows in `$S285_GONE` are not listed;
- filters: `--filter name=^/P` keeps names starting with `P`, and `name=^/P$` only the
  name `P`; any other filter (`label=…`) matches nothing; without `-a` it prints
  nothing at all (the sweeps always pass `-a`; this keeps `--print-state`'s
  `running_containers` and the launch's label lookups empty, so they make no further
  calls);
- `-q` prints ids; `--format F` substitutes `{{.ID}}`, `{{.Names}}`, `{{.State}}`,
  `{{.Image}}`, `{{.Command}}`, `{{.Label "<key>"}}` (the row's label or empty) and
  any other `{{…}}` with empty;
- without `--no-trunc`: `{{.ID}}` is the first 12 characters, an untagged row's
  `{{.Image}}` is the first 12 hex of its image id, `{{.Command}}` is cut to 19
  characters plus `…` when longer than 20, then wrapped in double quotes; with
  `--no-trunc`: the full id, `sha256:<64 hex>` for an untagged image, the full command
  in double quotes. A tagged row prints its image name either way.

So dropping `--no-trunc` is caught: the proxy's command then reads
`"/usr/local/bin/sand…"`.

**Fixture rows** (ids are distinct 64-hex strings; "untagged" = an image id;
lock = `$SANDY_HOME/sandboxes/.<sb>.lock/pid`, "live" = the test shell's `$$`):

| # | Name | State | `sandy.daemon` | Image | `sandy.role` | `sandy.managed` | Command | Other | `--gc` | Launch sweep |
|---|---|---|---|---|---|---|---|---|---|---|
| r1 | `sandy-proxy-gone-1111aaaa` | running | | untagged | | `true` | `/usr/local/bin/sandy-proxy` | no agent, no lock | reap | reap + warning |
| r2 | `sandy-proxy-paired-2222bbbb` | running | | untagged | `proxy` | `true` | `/usr/local/bin/sandy-proxy` | agent r3 | keep | keep |
| r3 | `sandy-paired-2222bbbb` | running | `true` | untagged | `agent` | `true` | `/usr/local/bin/entrypoint.sh` | has-session ok, no lock | keep | — |
| r4 | `sandy-proxy-locked-3333cccc` | running | | untagged | | `true` | proxy cmd | live lock | keep | keep |
| r5 | `sandy-proxy-unwritten-4444dddd` | exited | | untagged | | `true` | proxy cmd | lock dir, no pid | keep | keep |
| r6 | `sandy-proxy-newrole-5555eeee` | running | | untagged | `proxy` | `true` | `/opt/sandy/proxy-v2` | no agent, no lock | reap | reap |
| r7 | `sandy-proxy-6666ffff` (B2, new) | running | | untagged | `agent` | `true` | `/usr/local/bin/entrypoint.sh` | live lock `.proxy-6666ffff` | keep | keep |
| r8 | `sandy-proxy-7777aaaa` (B2, old) | running | | untagged | | `true` | `/usr/local/bin/entrypoint.sh` | live lock `.proxy-7777aaaa` | keep | keep |
| r9 | `sandy-proxy-8888bbbb` (B2, tagged) | running | | `sandy-claude-code` | | `true` | `/usr/local/bin/entrypoint.sh` | live lock `.proxy-8888bbbb` | keep | keep |
| r10 | `sandy-zombie-9999cccc` | running | `true` | untagged | `agent` | `true` | entrypoint | has-session fails | reap | — |
| r11 | `sandy-exited-aaaa1111` | exited | `true` | untagged | | `true` | entrypoint | | reap | — |
| r12 | `sandy-tagzombie-bbbb2222` | running | `true` | `sandy-claude-code` | | `true` | entrypoint | has-session fails | reap | — |
| r13 | `sandy-mystery-cccc3333` | running | | untagged | | | `/bin/sh` | | skip + note | — |
| r14 | `sandy-proxy-mystery-dddd4444` | running | | untagged | | | `/bin/sh` | no agent, no lock | skip + note | keep |
| r15 | `sandy-odd-eeee5555` | running | | untagged | | `true` | `/usr/local/bin/sandy-proxy` | | skip + note | — |
| r16 | `sandy-proxy-trailing-ffff6666` | running | | untagged | | | `/usr/local/bin/sandy-proxy -x` | no agent, no lock | skip + note | keep |

For the B2 rows, `sandy-<hash>` (e.g. `sandy-6666ffff`) does not exist and
`.6666ffff.lock` does not exist, so misreading one as a proxy reaps it in both sweeps;
read as an agent it is kept by its live lock. Expected `--gc` list: r1, r6, r10, r11,
r12 (five). Expected launch-sweep removals: r1, r6.

**Checks** (criterion → check → fake or real):

| Criterion (brief, or *added*) | Check | Against |
|---|---|---|
| Untagged proxy, no agent, no lock: reaped by the launch sweep with its warning | (1) the real `sandy -p fixture` (`_a6_launch s285-l SANDY_AGENT=claude ANTHROPIC_API_KEY=sk-fixture-a6 PATH="$D/lbin:$_A6_DIR/bin:$PATH" S285_…=…`, where `$D/lbin/docker` renders `ps -a … --filter name=…` through the renderer and `exec`s `$_A6_DIR/bin/docker` for everything else; `env` applies its assignments in order, so this `PATH` overrides `_a6_launch`'s, checked: `env A=1 A=2 sh -c 'echo $A'` prints `2`) removes exactly `sandy-proxy-gone-1111aaaa` and `sandy-proxy-newrole-5555eeee` among `sandy-proxy-*` names (events log `docker rm -f sandy-proxy-…`), and its output contains `Removing stranded egress proxy sandy-proxy-gone-1111aaaa (its agent container is gone).` The lock files of r4, r5, r7, r8, r9 are made in `$_A6_DIR/s285-l/sh/sandboxes` before the launch. Control: the renderer was asked for `name=^/sandy-proxy-` (it logs each `ps` call), so the check cannot pass on a sweep that never ran. | real launcher, fake `docker` |
| same, the sweep logic over all rows | (2) the two functions extracted from `sandy` (`sed -n '/^name() {/,/^}$/p'` for `_sandy_lock_state`, `_sandy_sandbox_lock_held`, `_sandy_reap_stranded_proxies`), run under `set -euo pipefail` with `warn` recording to a file and `$D/bin` first on `PATH`: removed set is exactly {r1, r6}; one warning, for each of them | fake |
| Untagged proxy, no agent, no lock: listed and reaped by `--gc` | (3) `bash "$SANDY_SCRIPT" --gc --dry-run` (env -i, `SANDY_HOME=$D/home`, `$D/bin` first, `_sleep_stub` so the 5× retries cost nothing) lists exactly r1, r6, r10, r11, r12 as `  - <name>` lines and exits 0; (4) `--gc --yes </dev/null` then runs `docker rm -f` for exactly those five names (log) and prints `Reclaimed: 5 container(s)` | real `sandy`, fake `docker` |
| Untagged proxy whose agent exists, or whose lock is held: kept by both | in (1)/(2): r2, r4, r5 not removed; in (3)/(4): r2, r4, r5 not listed or removed | as above |
| An agent named `sandy-proxy-<hash>` is never a proxy, tagged or not | in (1)/(2): r7, r8, r9 not removed; in (3)/(4): not listed (each `grep -x "  - sandy-proxy-…"` absent) | as above |
| Untagged daemon agent classified like a tagged one | in (3): r10 (untagged, has-session fails) and r12 (tagged twin) both listed; r3 (untagged, alive) not listed and keeps its proxy r2; r11 (untagged, exited) listed | real `sandy`, fake `docker` |
| `--print-state`'s orphan count agrees with `--gc` | (5) `bash "$SANDY_SCRIPT" --print-state` (full) over the same fake state: `orphaned_containers` (read with `python3 -I`) equals the number of `  - ` lines in (3)'s plan, and both are 5 | real `sandy`, fake `docker` |
| A container neither rule identifies is skipped, never reaped | r13–r16 absent from (1)–(4)'s removals; (6, *added*) the `--gc --dry-run` stderr has `kept sandy-mystery-cccc3333: not recognised as a sandy agent or egress proxy` and likewise for r14, r15, r16, and (7) `--print-state`'s stderr does not contain `not recognised` (the note is `reap`-mode only) | real `sandy`, fake `docker` |
| *Added:* the two classification blocks cannot drift | (8) the text between `# BEGIN container kind (#679)` and `# END container kind` occurs exactly twice in `sandy`, once inside each function, and the two copies are byte-identical (`awk` the two ranges into files, `cmp`) | the real source |
| *Added:* new containers carry their role | (9) in (1)'s launch, the agent's recorded argv (`_a6_agent_args s285-l`) has `_a6_pair "$f" --label sandy.role=agent`; (10) the real `start_proxy_sidecar`, extracted and run as §207 does (its own copy of §207's stub, `umask` untouched), records a proxy `docker run` with `--label` followed by `sandy.role=proxy`, and the argv's last element is the proxy image | real code, fake `docker` |
| Restoring the name-only gate makes it fail | verifier mutation M1 (section 7) | — |

Fakes: only the section's own `docker` (bash + `ps.py`), `$D/lbin/docker` (the wrapper
over `_fx_a6`'s stub for check 1), and `_sleep_stub`. Nothing real is claimed for a
Docker daemon: what the fake renders is from the CLI and daemon source (section 2),
not from running Docker.

Existing sections §79, §109, §277 and §92 and the contract tests must pass unedited;
the verifier runs them.

## 7. Verification

```sh
bash test/run-tests.sh --only host --sections '285,79,109,277,92,207,89'
bash test/run-tests.sh --only contracts          # the two stranded-proxy contract tests
bash test/lint-bash32.sh
test/regen-config-docs.sh --check && test/regen-template.sh --check && test/regen-doctor.sh --check
bash test/run-tests.sh --host-only               # the gate, once, at the end
```

One suite at a time (pid limit). Mutations, each on a copy of `sandy` in the scratch
directory, run against §285 with `SANDY_SCRIPT` pointed at the copy (or by running
the section's script from `.test_output/latest/host/` against the copy):

| # | Mutation | Expected to fail |
|---|---|---|
| M1 | Restore the name-only gate: in both blocks, delete rules 3–5 | (1)–(5): r1, r6, r10, r11 not reaped; the count drops |
| M2 | Drop `--no-trunc` from the lister's `ps` | (3)–(5): r1 not listed (truncated command); r10/r11 still are (managed), so check (3)'s exact set fails |
| M3 | Drop `--no-trunc` from the sweep's `ps` | (1), (2): r1 not removed |
| M4 | Drop rule 3 (role) in both blocks | (1), (2): r6 kept by the sweep |
| M5 | Drop rule 4 (command) in both blocks | (1)–(4): r1 not reaped |
| M6 | Drop rule 5 (managed) in both blocks | (3), (5): r10, r11 not listed; r3 not KEPT, so r2 listed |
| M7 | Move rule 5 above rule 4 | (1)–(4): r1 becomes an agent, not reaped by the sweep |
| M8 | Make the command match a prefix (`"/usr/local/bin/sandy-proxy"*`) | r16 reaped by the sweep |
| M9 | Drop the name gate | r15 listed by `--gc` (as a proxy of sandbox `sandy-odd-…`) |
| M10 | Classify `sandy-proxy-*` names as proxies by name | r7, r8, r9 reaped |
| M11 | Change one block only (e.g. M4 in the sweep) | (8) |
| M12 | Drop `_sandy_sandbox_lock_held` from the sweep | (1), (2): r4, r5 reaped |
| M13 | Drop the `--gc` note, or print it in every mode | (6), or (7) |
| M14 | Remove `--label "sandy.role=agent"` / `"sandy.role=proxy"` | (9) / (10) |

The verifier also reads the doc changes against section 3 and checks that the
§285 probes ran (each check names the rows it saw; a fixture that rendered nothing
must fail check (1)'s control and (3)'s exact set).

## 8. Deviations

- **One identical block in two functions, not a helper** (the issue and the brief do
  not prescribe either). Reason: a helper breaks five existing harnesses that
  evaluate these functions alone, and PLAN.md forbids editing existing tests the
  brief does not name. The drift risk is closed by check (8) and by running both
  sweeps over the same rows.
- **`sandy.role=agent` on agent containers** is added; the issue names only the proxy
  label. It costs one label and closes the planted-image-label route described in
  section 5.
- **`--gc` names the containers it cannot identify** (on stderr, plan only). Not in
  the brief; it follows the "Fail loudly" invariant, since a silent skip is what let
  the proxies pile up.
- **`sandy.proxy_src` / `sandy.proxy_epoch` are not used** for identification, though
  the brief lists them for research: the command covers every proxy since 0.14.0, a
  superset of the 2.7.0+ proxies those labels cover.

## 9. Out of scope

- `--print-state`'s `running_containers` (it filters by name as well as image, so
  untagged containers are already listed) and `image_stale`.
- `_sandy_update_proxy_stale` (`--update-sessions`), which reads `.Config.Image` and
  is unaffected by the tag moving.
- Reaping the dangling proxy images these containers held: once the containers go,
  the next `--gc` removes them through the existing dangling-image lister.
- Step 14 (#670), and any change to `--remove-sandbox`'s exact-name container guard.

## Orchestrator additions

- `docs/DESIGN-NOTES.md` "Provenance label" paragraph: the stale "not yet the operative predicate" sentence now names `sandy.managed` and `sandy.role` as the #679 fallback rules.
- `sandy` comment "Foreground runs carry only sandy.managed=true" now also names `sandy.role=agent`.
- `test/run-tests.sh` §285: unused `_S285_LB` removed.

# Step 11: Antigravity: combos, pane identity and egress hosts (#611)

Part of #611 and #610. Nothing here closes an issue (PLAN.md, "Which step closes
which issue": steps 06 to 11 say `Part of`). Suggested commit subject:

    step 11: Antigravity: combos, pane identity and egress hosts (#611)

The body ends `Part of #611.` and `Part of #610.` and carries no closing keyword.

Planned on branch `step-11-agy-combos-egress` at `7e9dfbd` (`SANDY_VERSION`
`2.13.0-dev`, step 10 merged). Line numbers below are from that commit; search by
the quoted text, not the number.

**What this plan does not change:** no row of the PLAN.md Decisions table, no
security invariant, no compatibility rule, no record under `decisions/`.
`SANDY_VERSION` is not touched (D5). `schema_version` stays `4` (no introspection
field changes; one key *description* changes, see Files). `SANDY_SANDBOX_MIN_COMPAT`
stays `2.0.0`. No config key or flag is added.

**Most of the brief is already true in the code.** The multi-agent pane code is
agent-generic, and steps 06 to 10 already made `antigravity` work in combos
(`sandy-full` carries agy; credentials, seeds, readiness and the gemini refusal all
handle combos). What this step adds is: the proof of pane identity with antigravity
in every position, the one Antigravity host the default strict allowlist does not
already cover, the docs for egress and telemetry, and (if the operator agrees, Q2)
the `.fatal` marker on the five-agent refusal and its siblings.

## Questions for the operator

Three questions. The plan is written for the recommended answer of each; the other
answers are small, and section 8 says what changes under each.

**Q1. What strict egress adds for Antigravity.** Measured here on agy 1.5.27
(section 2): every host agy contacted at run time is already covered by the default
list that every session gets (`*.googleapis.com`, `accounts.google.com`), except
one: `www.gstatic.com`, from which agy's TUI fetches its plugin marketplace
(`/antigravity/plugins/marketplace.json`, `/antigravity/plugins-partners/marketplace.json`)
at every start. Denied, agy logs a warning in its own log file, omits the
marketplace and otherwise works (measured: prompt reached, model called). The
options:

- **A (recommended).** A per-agent list, appended to the effective allowlist only
  when that agent runs, holding `www.gstatic.com` for `antigravity` and nothing for
  the others. agy's plugin marketplace then works under strict, and the brief's
  "contains when selected, does not when not" is true and provable. One `info` line
  under strict names what was added, so the network posture line stays honest. Risk:
  `www.gstatic.com` is Google's static-content CDN (no user uploads); strict already
  allows `*.googleapis.com`, which includes `storage.googleapis.com` (any user's
  bucket), a far larger channel. Adding an agent from a workspace `.sandy/config` is
  already approval-gated (the ordered `SANDY_AGENT` tier), so a repository cannot use
  this to widen egress silently.
- **B.** Add nothing. Document that agy's plugin marketplace is unavailable under
  strict unless the user adds `www.gstatic.com` to `SANDY_ALLOW_HOSTS`. The brief's
  "does not when it is not" criterion then has nothing to test, and section 8 records
  it as a deviation.
- **C.** Option A plus explicit, redundant entries for agy's model and sign-in hosts
  (`daily-cloudcode-pa.googleapis.com`, `jetski-webchannel.googleapis.com`, ...). The
  proxy behaves identically (the wildcard already matches them); it only documents.
  Not recommended: a test of those entries would test a mechanism, not a property.
- (Not offered: moving the Google hosts out of the default list into per-agent lists
  for gemini and antigravity. That narrows strict for every other agent, a behaviour
  change far beyond this brief.)

**Q2. The five-agent refusal under a non-terminal `--start`.** The brief asks that "a
combo of five agents is still refused, and the message names the limit". It is, and
the message does (`at most 4 agents per session (the multi-agent layout is a 2x2
grid); got 5 in SANDY_AGENT='…'`). But checked here (section 2): the refusal, like
its siblings in the same block (an unknown agent name, the removed `both` alias,
`mirror` in a combo, a duplicate agent), exits 1 **without** `_sandy_daemon_fatal`.
A terminal `--start` client is fine (its approval pre-pass exits 1, the client exits
6 at once). A non-terminal client (sandy-ui, scripts) skips the pre-pass, forks the
supervisor, which refuses without the marker, and the client waits out its 600 s
readiness budget (then probably exits 8). Step 07's plan noted the `mirror` case and
left it. Options:

- **A.** Leave it. The step tests only the terminal and headless refusal.
- **B.** Add `_sandy_daemon_fatal` to the five-agent refusal only (the one the brief
  names).
- **C (recommended).** Add it to all five refusals of the agent-list block (from
  `# Aliases for common combos` to `_SANDY_IS_MULTI=false`: `both`, an unknown name,
  `mirror` in a combo, a duplicate, more than four), and pin it with a pairing check
  like §114(11s) (every `exit 1` in the block preceded by `_sandy_daemon_fatal`).
  Each is a one-line addition of a mechanism that already exists; no exit code a
  terminal user sees changes (still 1), only a non-terminal `--start` client's (600 s
  then 8, becomes about 1 s then 6, the documented "refused before launch" code). It
  is beyond the brief, which is why it is asked.

**Q3. The OAuth-mode host measurement (M13).** No credential exists in this sandbox,
so what agy contacts *when signed in with Google OAuth* is known only from agy's own
logs in the spike (`daily-cloudcode-pa.googleapis.com`,
`jetski-webchannel.googleapis.com`, both under `*.googleapis.com`), not from a proxy
measurement. `steps/11-agy-egress-measure.sh` (written by this planner, self-tested
here with `--selftest`) measures it with the operator's sign-in, in a tmux window of a
sandy session as M11 was (section 7, "Host action"). Options:

- **A (recommended).** Implement and merge without waiting. M13 can only show a host
  the allowlist does not cover; that is a data change (one row in
  `_sandy_agent_egress_hosts` and one in SPEC §8's table) that step 12 applies, and
  step 12's harness re-checks the hosts under real strict egress anyway. The SPEC
  marks the OAuth rows as "from agy's logs, not a proxy measurement".
- **B.** Implement and verify now, hold the merge until M13 is run and recorded (as
  step 10's Q6 did for M11).

## Existing tests this step edits

**None**, under the recommended answers. The new code adds no line any existing check
counts, and the five refusal messages keep their exact text. Kept green, not edited,
and run by the verifier:

- §208(18) and §277(19) `eval` the agent-list slice (`# Parse comma-separated agent
  list and validate` … `_SANDY_IS_MULTI=false`) without `_sandy_daemon_fatal` defined.
  Under Q2 = B or C the refusal branches there print an extra
  `_sandy_daemon_fatal: command not found` line on stderr before `exit 1`. Their
  assertions are substring matches on the refusal text (`*"mirror runs alone"*464*`,
  `*"Invalid agent 'antigravityx'"*…`) and `= OK` on the valid paths, which never call
  the helper, so they stay green unedited. If the implementer finds otherwise, that is
  an existing-test edit and goes back to the operator; do not edit them.
- §222 (`both`, `Invalid agent 'codex+claude'`): real launches, messages unchanged.
- 28a2 "max-4 agent guard present" greps `at most 4 agents per session`: unchanged.
- §207 (the proxy config writer), §171, §80, §114(11s), §277 to §281.

## 1. Outcome

When the step is done:

- `antigravity` is proved to work as one of two to four agents in any position: each
  pane sandy creates runs the agent its tag names, panes are created in `SANDY_AGENT`
  order, the 2x2 grid's `pane_index` mapping is the one SPEC §12 publishes, a headless
  combo runs only its first agent, and the host passes the exact order to the
  container (`-e SANDY_AGENT=…`) and the session marker (`agents`).
- Under `SANDY_EGRESS=strict`, the proxy's `allow` list is the default list plus
  `www.gstatic.com` exactly when `antigravity` is among the agents, and exactly the
  same list as before when it is not (Q1 = A). One `info` line names the addition.
  Every host agy was seen to contact is matched by that list.
- A combo of five or more agents is refused naming the limit, before any build or
  container; under Q2 = C every refusal in the agent-list block also writes the
  daemon `.fatal` marker, so a non-terminal `--start` client exits 6 in about a
  second.
- SPEC §8 lists Antigravity's hosts (measured, from logs, or only named in the binary,
  each with the entry that covers it) and says that agy's telemetry is on by default,
  has no environment opt-out, goes to a host strict egress allows, and that sandy does
  not disable it. `docs/security/THREAT_MODEL.md` carries the same as a residual.
  `docs/guide/network.md` and `configuration.md` say strict also allows a selected
  agent's own hosts.

## 2. Findings

### Read in the code at `7e9dfbd`

- **Pane code is generic.** The multi-agent block (`# --- Multi-agent launch (2-4
  panes) ---`, sandy ~17752, template `templates/user-setup.sh.tmpl` ~2377 to the
  last line `fi`) builds each pane's command with `_sandy_build_agent_cmd
  "${_SANDY_AGENTS[i]}"` and tags it by pane id with `tmux set-option -p -t "$_p_id"
  @sandy_pane_agent "${_SANDY_AGENTS[i]}"`. `_sandy_build_agent_cmd` already
  dispatches `antigravity` (step 09). Nothing in it names an agent. No code change is
  needed for pane identity.
- **Combos already handled by earlier steps:** image `sandy-full` with the agy block
  (§277(4)); the gemini refusal (§278(4)); credentials and the non-terminal rule that
  counts every member (§279(6e), (7b), (7c), (8)); seeds in combos (SPEC §4); the
  daemon readiness guard reads only panes tagged `antigravity`
  (`_sandy_agy_ready_wait`, §281(8f)); the opencode/`GEMINI_API_KEY` overlap (§279(8)).
- **No producer-side property test exists for multi-agent tagging.** §171(11) runs
  the *single-agent* block with a stubbed `tmux`; the multi-agent block is covered only
  by greps (§80: "-P -F", marker gates) and the host-only
  `test/acceptance-pane-topology.sh` (real tmux, default combos without antigravity).
  §282(1) below adds the property test, modelled on §171(11).
- **The allowlist is static today.** `SANDY_DEFAULT_ALLOW_HOSTS` (~20527) is the same
  for every agent; `_SANDY_ALLOW_EFFECTIVE` (~20574) = defaults + validated
  `SANDY_ALLOW_HOSTS` + `host.docker.internal` (local LLM). It is built **before** the
  agent list is resolved (~20695 to ~20816), and read only by `start_proxy_sidecar`
  (~23158), which writes it as `"allow":[…]` into
  `$SANDBOX_DIR/launch/<id>/sandy-proxy.json` (§207 proves that write). So a per-agent
  append must sit after the agent resolver and before the proxy starts.
- **The proxy's matcher** (`proxy/allowlist.go`): exact names, and `*.suffix`
  matching any strictly longer name ending in `.suffix` (not the apex); lower-cased.
  There is no deny list in strict mode.
- **The four-agent cap** (~20750): `[ "$_SANDY_AGENT_COUNT" -gt 4 ]`, message as in Q2,
  `exit 1`, no `_sandy_daemon_fatal`. Its comment ("With five selectable agents now
  (grok added)") is stale: there are seven agents, mirror runs alone and gemini and
  antigravity never together, so five can still be named together.
- **Checked by running the real `sandy`** (scratch fixture: stub `docker` that exits 1,
  `env -i`, `SANDY_DAEMON_SUPERVISOR=1 SANDY_DAEMON_LOG=…`): `--agent
  claude,codex,opencode,grok,antigravity -p x` and `--agent claude,mirror -p x` both
  exit 1 and leave **no** `.fatal` file. The client side (non-terminal clients skip
  the approval pre-pass at ~18585 `if [ -t 0 ] && [ -t 2 ]`, then poll for
  `.fatal` or the session for `_sandy_timeout_s=600`) was read, not run.
- `_sandy_daemon_fatal` is defined at ~687, before the agent block.

### Measured here: the hosts agy 1.5.27 contacts (no credential in this sandbox)

Method: a logging CONNECT proxy on 127.0.0.1 (python3, forwarding; logs only
`CONNECT host:port`), agy run with `HTTPS_PROXY` set, a throwaway `HOME`,
`AGY_CLI_DISABLE_AUTO_UPDATE=true`, the binary at
`/tmp/claude-1001/s/906861439941/scratchpad/agy10/bin/agy` (`--version` 1.5.27). agy
honours `HTTPS_PROXY`: every connection of every run arrived at the logging proxy.

| Run | Hosts (CONNECT, port 443) |
|---|---|
| `agy -p`, no credential (stopped at 25 s; it waits 60 s for a pasted code) | `play.googleapis.com` |
| `agy --settings '{"modelProvider":"gemini"}' -p` with an invalid `GEMINI_API_KEY` (exit 3) | `generativelanguage.googleapis.com`, `play.googleapis.com` |
| `AGY_ADC_AUTH=true` with a fake `authorized_user` ADC file (exit 1) | `oauth2.googleapis.com`, `play.googleapis.com` |
| TUI, no credential, at "Select login method" for 15 s | `play.googleapis.com` |
| TUI, API-key mode, seeded home (onboarding + trust), at the prompt, then "say hi" | `www.gstatic.com` (twice, at start), `play.googleapis.com`, `generativelanguage.googleapis.com` |
| Same, with `www.gstatic.com` refused (403) by the logging proxy | `www.gstatic.com` refused four times; agy reached the prompt and called the model. Its log: `Marketplace "https://www.gstatic.com/antigravity/plugins/marketplace.json" is unavailable, omitting it` (and `plugins-partners`) |

- **`www.gstatic.com` is the plugin marketplace.** The binary names exactly
  `https://www.gstatic.com/antigravity/plugins/marketplace.json`,
  `…/plugins-partners/marketplace.json` and `…/web/dev/tailwindcss.min.js`.
- **`play.googleapis.com` is telemetry.** The binary names
  `https://play.googleapis.com/log` and carries Google's Clearcut client
  (`clearcut_go_client_telemetry_go_proto`, `ClearcutGolangClientTelemetry`). It is
  contacted in every mode, before any sign-in, in TUI and `-p` alike.
- **No telemetry opt-out found.** No `AGY_*` name in the binary refers to telemetry
  (`strings` lists 80-odd `AGY_*` names: `AGY_CLI_DISABLE_AUTO_UPDATE`,
  `AGY_ADC_AUTH`, `AGY_CLI_THEME`, `AGY_LLM_GATEWAY_*`, …; none is a telemetry
  switch). `--settings` validates its keys: `telemetryEnabled`, `telemetry`,
  `disableTelemetry` and `userDataCollectionForceDisabled` are each refused with
  `Error: --settings: unknown setting "<key>"`, exit 1. So sandy must never pass an
  unknown setting to agy (it would fail the launch); this step passes none.
- **From the spike (agy's own logs, operator's OAuth sign-in, 1.5.26), not measured
  through a proxy:** `daily-cloudcode-pa.googleapis.com` (model backend),
  `jetski-webchannel.googleapis.com`, `accounts.google.com` and
  `oauth2.googleapis.com` (sign-in), `antigravity.google` (the OAuth callback page,
  opened in the user's browser, not by agy).
- **Named in the binary, never seen contacted:** `cloudcode-pa.googleapis.com`,
  `aiplatform.googleapis.com` (Vertex), `sts.googleapis.com` and
  `iamcredentials.googleapis.com` (ADC / workload identity), `www.googleapis.com`,
  `safebrowsing.googleapis.com`, plus many Google web pages (docs, policies) that
  are links shown to the user. Build-time only (outside the proxy, step 06):
  `storage.googleapis.com` and the `…us-central1.run.app` manifest host.
- **Coverage:** every host above that agy itself contacts is matched by the default
  list (`*.googleapis.com`, `accounts.google.com`) except `www.gstatic.com`.

### Dead ends to avoid

- `strings` does not show `daily-cloudcode-pa…` or `jetski-webchannel…` as URLs; the
  names are composed at run time. Do not derive the host list from `strings` alone.
- The step-10 rig's `--auto` answers did not get past the colour screen in API-key
  mode with an unseeded home; seed the home (`seedhome` in the rig's `lib.sh`) to
  measure past it.
- Do not test the allowlist by a full `_a6_launch` with `SANDY_EGRESS=strict`: the
  A6 docker stub answers no proxy health query, so `start_proxy_sidecar` fails. Use
  §207's approach (the real `start_proxy_sidecar` against its own stub) fed by the
  real allowlist and agent slices.
- `_SANDY_ALLOW_EFFECTIVE` cannot be extended where it is built (~20574): the agent
  list does not exist yet there.
- Do not run `tmux` to check pane indices. The real-tmux proof is the host harness
  (section 7, host action).

### Not verifiable here (carried as unverified)

- What agy contacts when signed in with OAuth (Q3, M13).
- Real tmux pane numbering with antigravity in a combo (`test/acceptance-pane-topology.sh`
  on a Docker host with credentials).
- The real proxy's decision under strict for these names (the host check uses a shell
  copy of the matcher; the Go matcher itself is tested by `proxy/allowlist_test.go`).
- macOS: all new host code is plain bash 5 with no GNU-only tool; the operator's Mac
  run covers it.

## 3. Files

| File | Change |
|---|---|
| `sandy` | (a) `_sandy_agent_egress_hosts()` right after the closing `)` of `SANDY_DEFAULT_ALLOW_HOSTS`, with its comment. (b) The append block `# BEGIN agent egress hosts` … `# END agent egress hosts`, immediately before `export SANDY_AGENT` (~20816), with its one `info` line. (c) The cap's stale comment rewritten. (d) Under Q2 = C, `_sandy_daemon_fatal` before each `exit 1` of the agent-list block (B: the cap only). (e) The `SANDY_EGRESS` row of `_sandy_key_metadata`: the strict clause gains the per-agent hosts (text in section 4). |
| `SPECIFICATION.md` | §8 "Egress Proxy": the `Config JSON` bullet (~1016), the `Default allowlist` paragraph (~1025) gains a pointer, and a new paragraph **"Per-agent hosts (2.13.0, #611)"** with the Antigravity host table and the telemetry statement. §12 "Multi-Agent Mode" (~1358): one sentence on the four-agent cap and (Q2) its `.fatal`; the antigravity combo sentence (~1362) names §282. The agent table row for `antigravity` (~18): "strict egress adds `www.gstatic.com` (§8); agy's telemetry is on, see §8". The generated key table row for `SANDY_EGRESS` is regenerated, never hand-edited. |
| `docs/guide/network.md` | The `SANDY_EGRESS=strict` row: "…plus the hosts a selected agent needs beyond that list (antigravity: `www.gstatic.com`, its plugin marketplace) plus `SANDY_ALLOW_HOSTS`". |
| `docs/guide/configuration.md` | The `SANDY_EGRESS` row (hand-written): the same clause. |
| `docs/security/THREAT_MODEL.md` | §5: a new row **R8** "Agent telemetry (Antigravity)" (text in section 5). |
| `docs/DESIGN-NOTES.md` | One paragraph beside the Mirror egress note (~1146, "Strict egress adds `api.reflection.ai` only"): why antigravity adds only `www.gstatic.com`, why the model hosts are not duplicated, and that telemetry is not blocked. |
| `test/run-tests.sh` | New section **§282**, after §281 and before `# BEGIN SUMMARY`. |
| Generated | `test/regen-config-docs.sh` (the `SANDY_EGRESS` description lands in SPECIFICATION.md's key table). `regen-template.sh` and `regen-doctor.sh` have nothing to regenerate (the user-setup heredoc and the doctor are untouched); the verifier still runs all three with `--check`. |
| `steps/11-agy-egress-measure.sh` | Already written by this planner: the M13 measurement (Q3). Not shipped, not run by any suite. |

Not touched: `CLAUDE.md` (no rule changes), `README.md` and `docs/guide/agents.md`
(step 12), `test/acceptance-pane-topology.sh` (the host action passes its combos in
`SANDY_TEST_COMBOS` instead).

## 4. Interfaces

### `_sandy_agent_egress_hosts AGENT` (sandy, after `SANDY_DEFAULT_ALLOW_HOSTS=(…)`)

```bash
# Hosts an agent needs under strict egress that the default list above does not
# already cover. Added to the effective allowlist only when that agent runs
# (# BEGIN agent egress hosts). One host per line; nothing for most agents.
# antigravity: agy's TUI fetches its plugin marketplace from www.gstatic.com at
# every start (measured on 1.5.27, #611); its model, sign-in and telemetry hosts
# are under *.googleapis.com / accounts.google.com above.
_sandy_agent_egress_hosts() {
    case "$1" in
        antigravity) printf '%s\n' www.gstatic.com ;;
    esac
    return 0
}
```

Each printed entry uses the `SANDY_ALLOW_HOSTS` grammar (exact host, `*.suffix` or
`host:port`).

### The append block (sandy, immediately before `export SANDY_AGENT`)

```bash
# BEGIN agent egress hosts
# A selected agent's own hosts join the allowlist (#611). After the agent list is
# resolved and every refusal above has run; before start_proxy_sidecar reads it.
_SANDY_AGENT_EGRESS_ADDED=()
for _a in "${_SANDY_AGENTS[@]}"; do
    while IFS= read -r _h; do
        [ -n "$_h" ] || continue
        _SANDY_ALLOW_EFFECTIVE+=("$_h")
        _SANDY_AGENT_EGRESS_ADDED+=("$_h ($_a)")
    done < <(_sandy_agent_egress_hosts "$_a")
done
if [ "$_SANDY_PROXY_ON" = true ] && [ "$_SANDY_PROXY_MODE" = strict ] \
   && [ "${#_SANDY_AGENT_EGRESS_ADDED[@]}" -gt 0 ] && [ -z "${_SANDY_APPROVE_PASS:-}" ]; then
    info "Strict egress also allows, for the agents in this session: $(IFS=,; printf '%s' "${_SANDY_AGENT_EGRESS_ADDED[*]}" | sed 's/,/, /g')"
fi
# END agent egress hosts
```

The message for antigravity is exactly:
`Strict egress also allows, for the agents in this session: www.gstatic.com (antigravity)`.
The implementer may write the join without `sed`; the text must match. Order inside
`allow` does not matter to the proxy; the added hosts come last.

### The cap (and, under Q2 = C, its siblings)

Message text unchanged:
`[sandy] ERROR: at most 4 agents per session (the multi-agent layout is a 2x2 grid); got N in SANDY_AGENT='…'`.
New comment, replacing the stale one:

```bash
# Cap at 4: the multi-agent tmux layout tops out at a 2x2 grid. Seven agents
# exist; mirror runs alone and gemini never runs beside antigravity, so up to
# five can still be named together. Refuse rather than drop panes.
```

Under Q2 = C each of the five refusals between `# Aliases for common combos` and
`_SANDY_IS_MULTI=false` becomes `<message>; _sandy_daemon_fatal; exit 1` (the helper
call on its own line or after the message, always before `exit 1`). Under B only the
cap. Exit codes stay 1.

### `SANDY_EGRESS` metadata description (sandy `_sandy_key_metadata`)

Replace `strict = proxy on with an allowlist only (model providers, GitHub, npm, PyPI,
crates, Go, Debian) plus SANDY_ALLOW_HOSTS.` with `strict = proxy on with an allowlist
only (model providers, GitHub, npm, PyPI, crates, Go, Debian), (2.13.0) the hosts a
selected agent needs beyond it (antigravity: www.gstatic.com, its plugin marketplace),
plus SANDY_ALLOW_HOSTS.` Keep the description free of `|`. Then run
`test/regen-config-docs.sh`.

### SPEC §8 "Per-agent hosts (2.13.0, #611)" (new paragraph after "Default allowlist")

Content, in the SPEC's own style:

- Mechanism: `_sandy_agent_egress_hosts AGENT`, appended after agent resolution
  (`# BEGIN agent egress hosts`), in every proxy mode like the defaults, mattering
  only under strict; the `info` line; a workspace cannot add an agent without the
  ordered `SANDY_AGENT` approval.
- One line that §282(6) parses: **`Added only when antigravity runs: \`www.gstatic.com\`.`**
  (backticked names on that line are the agent's list; keep it to one line).
- A table: Host | when agy contacts it | how known | covered by — with the rows of
  section 2 (measured: `play.googleapis.com`, `generativelanguage.googleapis.com`,
  `oauth2.googleapis.com`, `www.gstatic.com`; from agy's logs in the spike, OAuth:
  `daily-cloudcode-pa.googleapis.com`, `jetski-webchannel.googleapis.com`,
  `accounts.google.com`; named in the binary only, unconfirmed: `cloudcode-pa`,
  `aiplatform`, `sts`, `iamcredentials`, `www` `.googleapis.com`; not contacted by agy:
  `antigravity.google`, the user's browser opens it; build only: the manifest host and
  `storage.googleapis.com`). Say the OAuth rows are unconfirmed until a proxy
  measurement (M13 / step 12's harness).
- **Telemetry**, as its own sentence group: agy sends usage telemetry to
  `play.googleapis.com` (`/log`, Google's Clearcut) from its first start, before any
  sign-in, interactive and `-p` alike (measured, 1.5.27). It is on by default; there is
  no environment variable to turn it off, and `--settings` refuses
  `telemetryEnabled`, `telemetry`, `disableTelemetry` and
  `userDataCollectionForceDisabled` as unknown. Strict egress allows it
  (`*.googleapis.com`). **Sandy does not disable it** and passes no setting or
  variable for it. (It is separate from the Terms of Service data-use choice, §4.)

### `docs/security/THREAT_MODEL.md` R8

`| R8 | **Agent telemetry (Antigravity).** agy sends usage telemetry to Google (play.googleapis.com) from its first start, on by default, with no environment opt-out; strict egress allows it (*.googleapis.com). | wrong-agent (privacy) | Accepted with disclosure (SPEC §8 "Per-agent hosts"). Sandy does not disable it. Use another agent where that matters. |`

## 5. Behaviour and edge cases

- **Order of refusals.** The cap runs before the gemini+antigravity refusal, so
  `claude,gemini,codex,grok,antigravity` gets the cap message. Either refusal is
  correct; §282 asserts the cap with combos that hold no gemini.
- **The append block runs after every refusal in the agent area** (the gemini rule,
  the login checks, `SANDY_SKILL_PACKS`, channels, `--remote`), so a refused launch
  never prints the info line.
- **Every proxy mode gets the entry**, as every mode gets the defaults: in permissive
  mode the list seeds DNS redirection and LAN exceptions; `www.gstatic.com` is a
  public Google name, as the defaults are. Under `SANDY_EGRESS=off` the list is unused.
  The info line prints only under strict.
- **Duplicates** (the user also lists `www.gstatic.com` in `SANDY_ALLOW_HOSTS`) are
  harmless: the proxy keeps a set.
- **The approval pre-pass** (`_SANDY_APPROVE_PASS`) prints nothing new.
- **A headless combo** (`-p`) still runs only the first agent; the allowlist follows
  the selected agents, not the one `-p` runs (the container is the same). Not
  narrowed: the same container could run the others' binaries.
- **`set -u`:** `_SANDY_AGENTS` is never empty after validation; the empty
  `_SANDY_AGENT_EGRESS_ADDED` is only measured with `${#…}`, safe in bash 5.
- **Q2 = C:** `_sandy_daemon_fatal` writes only when `SANDY_DAEMON_LOG` is set, so
  terminal and headless launches are unchanged.
- **Telemetry wording:** never "sandy turns telemetry off" for antigravity (it does
  for gemini; keep the two apart in SPEC and THREAT_MODEL).

## 6. Tests

New section **§282** (the next free number on this branch; §281 is the last), after
§281 and before `# BEGIN SUMMARY`:

```
section "§282: antigravity in combos and under strict egress: with antigravity in any position of a 2-4 agent combo each pane runs the agent its @sandy_pane_agent names, panes follow SANDY_AGENT order with the published 2x2 index mapping, a headless combo runs only its first agent, and the host passes that order to the container and the marker; strict egress allows www.gstatic.com exactly when antigravity runs and changes nothing else, and covers every host agy was seen to contact; five agents are refused naming the limit (.fatal under --start, the client exits 6); SPEC and the threat model say agy's telemetry is on, has no environment opt-out, and is not disabled by sandy (#611)"
```

(Under Q2 = A drop "(.fatal under --start, the client exits 6)".)

### Setup and fakes

- `_fx_a6` at the top, `_a6_done` at the end. Unset `SANDY_AGENT` and every
  `SANDY_*` the live session exports before any direct `bash -c` (use `env -i` for
  probes, as §207 does). `_S282_T="$(cd "$(mktemp -d)" && pwd -P)"`; remove it and
  unset every `_S282_*` / `_s282_*` name at the end.
- **Fake tmux (part 1):** a shell function in a harness script, as §171(11)'s
  `sa_harness.sh`, keeping state in files (the block calls it inside `$(…)`):
  - `new-session … -- bash -c CMD`: a new id `%N` (counter file); the pane list file
    becomes that one pane; it is the active pane; logs `create %N CMD`; prints `%N`.
  - `split-window … -t T -- bash -c CMD`: `T` is `sandy` (the active pane) or
    `sandy.K` (the pane at index K); the new pane is inserted right after T in the
    list and becomes active (tmux's behaviour, SPEC §12 fact 4); logs and prints as
    above.
  - `set-option -p -t ID @sandy_pane_agent VAL`: logs `tag ID VAL`; any other shape
    logs `bad-set-option …`.
  - `select-pane …`: logs it. Anything else: logs `other …`.
  - `_sandy_build_agent_cmd() { printf 'run-%s' "$1"; }`, `sandy_log() { :; }`,
    `_sandy_hold_session() { echo hold >> LOG; }`, `exec()` logging `exec <args>` and
    exiting 0 (for the headless branch).
  - The harness sets `_SANDY_AGENTS` (from its argument, `IFS=, read -ra`),
    `_SANDY_AGENT_COUNT`, `_sandy_is_headless`, `SANDY_PROJECT_NAME`, `WORKSPACE`,
    unsets `SANDY_TEST_PANE_TAGS`, runs under `set -euo pipefail`, sources the slice,
    then prints the final pane list as `index id tag cmd`.
  - The slice: from `templates/user-setup.sh.tmpl` (the regenerated mirror of the
    heredoc; `regen-template.sh --check` keeps it in step), the lines from
    `    # --- Multi-agent launch (2-4 panes) ---` up to, not including, the first
    line that is exactly `fi` after it. Extract with `awk` `index()`, as §171 does.
- **Host launches (part 2, 4):** the A6 stubs; real `sandy`.
- **Egress (part 3):** `env -i` `bash -c` that evals, in order: the real slice from
  `^SANDY_DEFAULT_ALLOW_HOSTS=(` to the line before `# Validate SANDY_SCREENSHOT_DIR`
  (the defaults, `_sandy_agent_egress_hosts`, the `SANDY_ALLOW_HOSTS` loop and the local
  LLM line; `warn` and `info` defined to print, `_SANDY_PROXY_ON=true`,
  `_SANDY_PROXY_MODE` from the case), the real agent-list slice (`# Parse
  comma-separated agent list and validate` … `_SANDY_IS_MULTI=false`, as §208 takes it),
  the real `# BEGIN agent egress hosts` … `# END agent egress hosts` block, then the
  real `start_proxy_sidecar` with §207's stub `docker` (copied into this section, not
  shared) and the variables §207 sets. It prints the config's `allow` array, one
  entry per line (python3 `json.load`), and the info lines.
- **Matcher (part 3):** a shell copy of `proxy/allowlist.go`'s `AllowedName`
  (lower-case; exact, or a `*.suf` entry whose `.suf` is a proper suffix). This is a
  fake of the proxy; say so in a comment.

### Checks

| # | Criterion (brief, or added) | Check | Proof against |
|---|---|---|---|
| 1 | Brief: in a combo the pane order follows `SANDY_AGENT` and each pane carries `@sandy_pane_agent` with the right name, antigravity in any position | For each of `antigravity,claude`; `claude,antigravity`; `antigravity,codex,claude`; `codex,antigravity,claude`; `codex,claude,antigravity`; `antigravity,claude,codex,grok`; `claude,antigravity,codex,grok`; `claude,codex,antigravity,grok`; `claude,codex,grok,antigravity`: **(1a)** creation order of commands is `run-a0 … run-a(n-1)`; **(1b)** every created pane is tagged exactly once, by its own id, with the agent its command runs, and no `bad-set-option` or `other` line; **(1c)** final index order is `a0 a1` / `a0 a1 a2` / `a0 a3 a1 a2` (SPEC §12's table); **(1d)** `hold` is logged once, last, after `select-pane -t sandy.0`; **(1pre)** each harness exited 0 and logged at least n `create` lines (vacuity guard). The check title lists the failing combos. | fake tmux, real template block |
| 1e | Added: a headless combo runs only its first agent, antigravity first or not | `_sandy_is_headless=true` for `antigravity,claude` and `claude,antigravity`: the log holds exactly one `exec bash -c run-<first>` and no `create`. | fake, real block |
| 2 | Added: the host passes the order on | Real launches (A6, `A6_NET=1`, `-p fixture`, each in `_a6_bg`): `c-3` = `claude,codex,antigravity` (`ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, `GEMINI_API_KEY` fixture values); `c-4` = `grok,antigravity,opencode,claude` (`XAI_API_KEY`, `GEMINI_API_KEY`, `ANTHROPIC_API_KEY`). Each: rc 0; the agent argv has the pair `-e` / `SANDY_AGENT=<exact order>`, holds `sandy-full`, and the pair `-v` / `$SB/antigravity/gemini:/home/sandy/.gemini`; `$SB/sandy-session.json`'s `agents` (python3) equals the order. | real sandy, stub docker |
| 3a | Brief: under strict the allowlist contains the Antigravity hosts when the agent is selected | `allow` (from the real `start_proxy_sidecar`) contains `www.gstatic.com` for `antigravity`, `claude,antigravity`, `antigravity,codex,grok,opencode` (strict). | real code slices, stub docker |
| 3b | Brief: … and does not when it is not | No `www.gstatic.com` for `claude`, `gemini`, `codex,grok`, `claude,codex,opencode,grok` (strict). | same |
| 3c | Brief goal: nothing else is opened for it | For each antigravity case, `allow` minus `allow` of the same case without antigravity (e.g. `claude,antigravity` vs `claude`) is exactly `{www.gstatic.com}`, and equals the lines `_sandy_agent_egress_hosts antigravity` prints. The no-antigravity lists equal the defaults (the `SANDY_DEFAULT_ALLOW_HOSTS` array, read from the slice) exactly. | same |
| 3d | Added: agy can reach what it needs | Every host of section 2's measured and logged rows (`play.googleapis.com`, `generativelanguage.googleapis.com`, `oauth2.googleapis.com`, `www.gstatic.com`, `daily-cloudcode-pa.googleapis.com`, `jetski-webchannel.googleapis.com`, `accounts.google.com`) matches the antigravity `allow` under the matcher; `www.gstatic.com` does not match the `claude` list (control that the matcher can say no). | real list, fake matcher |
| 3e | Added: user and local-LLM entries still reach the config | With `SANDY_ALLOW_HOSTS=example.org,*.corp.test` and `SANDY_LOCAL_LLM_HOST=127.0.0.1:11434`, `antigravity` strict: `allow` holds both user entries, `host.docker.internal` and `www.gstatic.com`. | real slices |
| 3f | Added: the posture line stays honest | Strict + `claude,antigravity`: the output holds `Strict egress also allows, for the agents in this session: www.gstatic.com (antigravity)` once; permissive + antigravity and strict + `claude`: not at all. | real slice |
| 4a | Brief: a combo of five agents is still refused, and the message names the limit | Real launches `--agent claude,codex,opencode,grok,antigravity -p fixture` and `--agent antigravity,claude,codex,opencode,grok -p fixture` (keys for all): rc 1, output holds `at most 4 agents per session` and `got 5`, no agent argv, no `docker build`/`docker run` in `events.log`, no `Dockerfile.full`, no sandbox dir. | real sandy |
| 4b | Added: six is refused the same way | `--agent claude,codex,opencode,grok,antigravity,gemini`: rc 1, `got 6` (the cap wins over the gemini rule). | real sandy |
| 4c | Q2 = B/C: the supervisor writes `.fatal` | `SANDY_DAEMON_SUPERVISOR=1 SANDY_DAEMON_LOG=$_A6_DIR/<c>/d.log A6_TERM_ON_DETACH=1 -- --start --workspace …` with the five-agent combo: rc 1 and `d.log.fatal` exists. Under C also: `claude,mirror`, `claude,claude`, `claude,nope`, `both`, each `.fatal`. | real sandy |
| 4d | Q2 = B/C: the client exits 6 | A section-local copy of §278's bounded launcher (poll loop, no GNU `timeout`), 60 s: `SANDY_AGENT=<five> -- --start --workspace …` with stdin `/dev/null`: rc exactly `6`, not `hung-60s`. | real sandy |
| 4e | Q2 = C: no refusal in the block can lose the marker | In the slice `# Aliases for common combos` … `_SANDY_IS_MULTI=false`, the count of `exit 1` equals the count of `_sandy_daemon_fatal` and is ≥ 5 (as §114(11s)). | structure (backs 4c) |
| 5a | Brief: telemetry is on by default with no environment opt-out; SPEC says so | The SPEC §8 slice (from `**Per-agent hosts` to the next blank line after its table and telemetry text, `awk` `index()`) names `play.googleapis.com`, `telemetry`, `no environment variable`, and `Sandy does not disable it`. | docs |
| 5b | Brief: … and the security notes say so | `docs/security/THREAT_MODEL.md` has a table row beginning `| R8 |` naming `Antigravity`, `telemetry` and `does not disable`. | docs |
| 5c | Brief: sandy does not claim to disable it | The real antigravity-alone launch's argv (A6, `GEMINI_API_KEY`, `-p fixture`) and env-file hold no variable whose name contains `TELEMETRY`, `ANALYTICS` or `CLEARCUT` (case-insensitive), and the agy home's `antigravity-cli/settings.json` (if written) has no such key. | real sandy |
| 6 | Added: docs and code agree on the list | The backticked names on SPEC's `Added only when antigravity runs:` line, as a set, equal the lines `_sandy_agent_egress_hosts antigravity` prints; `docs/guide/network.md`'s strict row names each of them. | docs vs real code |

### Mutations (section 7) each turn a named check red; that is part of the proof.

## 7. Verification

```sh
bash test/run-tests.sh --only host --sections '§282,§171,§207,§208,§222,§114,§277,§278,§279,§280,§281,§80,28a2,§89'
test/regen-config-docs.sh --check && test/regen-template.sh --check && test/regen-doctor.sh --check
bash test/lint-bash32.sh
bash test/run-tests.sh --host-only     # the gate, once, at the end
```

Also confirm by reading `git diff build -- sandy`:

- `_sandy_agent_egress_hosts` sits inside the slice §282(3) takes (between
  `SANDY_DEFAULT_ALLOW_HOSTS=(` and `# Validate SANDY_SCREENSHOT_DIR`), outside
  §208(20)'s `SANDY_DEFAULT_ALLOW_HOSTS=(`…`)` range.
- The append block is after the `--remote` check and before `export SANDY_AGENT`,
  outside §208(18)'s range (which ends at `_SANDY_IS_MULTI=false`).
- The refusal messages are byte-identical to before.
- The SPEC key table row for `SANDY_EGRESS` came from `regen-config-docs.sh`.

**Mutations** (in a scratch copy of the tree, never this checkout; run
`bash test/run-tests.sh --only host --sections '§282'` in the copy):

| Mutation | Expected red |
|---|---|
| delete the append loop (keep the function) | 3a, 3c, 3f (6 stays green: it reads the function and the docs) |
| make the function print `www.gstatic.com` for every agent (drop the `case`) | 3b, 3c |
| map `gemini` instead of `antigravity` | 3a, 3b |
| add `*.gstatic.com` to antigravity's list | 3c, 6 |
| move the append block above `# Parse comma-separated agent list` (empty `_SANDY_AGENTS`) | 3a (and the slice order the check uses fails `set -u`; the check must report it, not pass) |
| drop the info line, or print it under permissive too | 3f |
| template copy: tag slot 3 with `${_SANDY_AGENTS[2]}` | 1b |
| template copy: drop `-t "$_p_id"` from slot 2's `set-option` | 1b |
| template copy: split the fourth pane at `sandy.1` | 1c |
| template copy: build `_cmd1` from `${_SANDY_AGENTS[2]}` | 1a, 1b |
| template copy: headless branch uses `${_SANDY_AGENTS[1]}` | 1e |
| cap `-gt 4` → `-gt 5` | 4a |
| drop `_sandy_daemon_fatal` from the cap (Q2 = B/C) | 4c, 4d (`hung-60s`), 4e |
| drop it from the `mirror` refusal (Q2 = C) | 4c (mirror case), 4e |
| remove the R8 row, or the SPEC telemetry sentence | 5b, 5a |
| add `-e AGY_TELEMETRY=false` to the antigravity run flags | 5c |

**Host action (operator, not blocking under Q3 = A):**

1. **M13, OAuth hosts.** In a new tmux window of a sandy session (as M11):
   `bash steps/11-agy-egress-measure.sh` and follow its prompts (sign in with Google
   OAuth, answer each screen with its default, type
   `list the files here, then create hello.txt containing hi`, wait, Ctrl-C twice).
   It prints each phase's hosts with `covered` / `NOT COVERED` and deletes the
   throwaway home (the token with it). Report the output. A `NOT COVERED` host is a
   data change: one line in `_sandy_agent_egress_hosts`, one SPEC row; §282(3)/(6)
   follow from the code. Limit: it sees only connections that honour `HTTPS_PROXY`
   (all of agy's did here); step 12's harness checks under real strict egress.
2. **Real tmux pane numbering** (optional, before promoting `build`; needs a Docker
   host and a credential for each agent):
   `SANDY_TEST_COMBOS="claude,antigravity antigravity,codex,claude claude,codex,grok,antigravity" bash test/acceptance-pane-topology.sh`.

## 8. Deviations

- **"The Antigravity hosts"** in the brief's criterion is read as *the hosts added
  for Antigravity* (`www.gstatic.com`). agy's model, sign-in and telemetry hosts are
  in the default list every session already gets (`*.googleapis.com`,
  `accounts.google.com`, shared with Gemini CLI), so they are present whether or not
  antigravity runs. §282(3d) proves they are reachable; removing them from the default
  list is out of scope (Q1, not offered).
- **Q1 = B:** no code for egress; §282(3a)–(3c), (3f) and (6) are dropped; (3d) asserts
  every host but `www.gstatic.com` is covered, and SPEC says the marketplace is
  unavailable under strict unless allowed. The brief's "does not when not" is then
  recorded as not applicable.
- **Q2 = C goes beyond the brief** (four sibling refusals). Q2 = A drops (4c)–(4e).
- **An `info` line is added** (Q1 = A) that the brief does not name, so the strict
  posture line is not contradicted by a host sandy added.
- **The research measurement ran without strict egress** (no Docker here): hosts were
  observed through a logging proxy via `HTTPS_PROXY`, not through sandy's transparent
  proxy. The brief allows shipping unconfirmed candidates; the OAuth rows are marked
  so in SPEC.

## 9. Out of scope

- **Step 12:** `docs/guide/agents.md` (it should repeat the telemetry statement and
  the marketplace host), README, the acceptance harness (which prints the hosts
  contacted under real strict egress), and folding in M13's result if Q3 = A.
- **Not planned:** blocking agy's telemetry (a deny list in strict mode does not
  exist); narrowing the default Google hosts per agent; a `cli_flags` or schema entry
  for per-agent hosts; extending `test/acceptance-pane-topology.sh`'s default combos;
  the other `.fatal`-less refusals near the agent block (`SANDY_SKILL_PACKS`,
  channels, `--remote`), which are not part of the agent-list validation;
  `_sandy_build_net_ok`'s probes of the agy download hosts (step 06's note).

## Operator answers (2026-12-10)

- **Q1 = A.** Under `SANDY_EGRESS=strict`, add `www.gstatic.com` only when antigravity
  is among the session's agents, with the launch info line. No redundant model-host
  entries (not C). Sessions without antigravity are unchanged.
- **Q2 = C.** All five agent-list refusals (cap, unknown name, `both`, mirror in a
  combo, duplicate) call `_sandy_daemon_fatal` before `exit 1`, with a check that
  pairs every `exit 1` in that block with the marker. Exit codes stay 1. Approved
  beyond the brief.
- **Q3 = A.** Do not hold the merge for M13. The operator runs
  `steps/11-agy-egress-measure.sh` before promoting build; any extra host is a data
  change in step 12.
- **Telemetry (default, not objected to):** `play.googleapis.com` is documented
  (SPEC §8 + THREAT_MODEL R8), not blocked.
- No existing-test edits are approved by these answers; if one turns out to be
  needed, stop and report it.

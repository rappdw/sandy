# Step 12: Antigravity: the agent guide, and a host acceptance harness (#611)

Closes #611; #610 stays open (PLAN.md, "Which step closes which issue"). Suggested
commit subject:

    step 12: Antigravity: the agent guide, and a host acceptance harness (#611)

The body ends with `Fixes #611.` and `Part of #610.` (D6: `Fixes` closes #611 when
`build` reaches `main`; nothing here comments on or closes an issue directly).

Planned on branch `step-12-agy-guide-acceptance` at `26ae5e0` (`SANDY_VERSION`
`2.13.0-dev`, steps 06 to 11 merged). Line numbers are from that commit; search by the
quoted text, not the number.

**What this plan does not change:** no security invariant, no compatibility rule, no
record under `decisions/`. `SANDY_VERSION` is not touched (D5). `schema_version`
stays `4`: the only introspection change is the *text* of one `cli_flags`
description (`--resume`), which is not a field. No config key or flag is added.
`SANDY_SANDBOX_MIN_COMPAT` stays `2.0.0`. Antigravity stays `experimental`.

**Two things need the operator before implementation (questions below):**

1. **An existing-test edit (Q1).** §253 pins the old Gemini deprecation text
   (`_S253_DEP`, which contains "Antigravity CLI, planned for 3.0.0"). The brief
   requires that text to change, so §253's constant must change with it. Without
   the edit §253(1) and (4) fail, and §253(8) turns vacuous (it would pass because
   the old text is no longer printed anywhere).
2. **The brief and D5 read differently (Q2).** D5 says "Only step 05 edits the
   README `## Deprecated` table, and only to add the `all` row". The step 12 brief,
   also in PLAN.md, says to update "the `## Deprecated` row". This plan edits only
   the *use instead* cell of the existing `gemini` row. It adds no row, removes
   none, and leaves every *since* cell as it is. That is one cell's wording, not a
   change to what is deprecated. I read the brief as the operator's explicit
   instruction for this one cell and do not treat it as a change to D5. The
   operator should confirm.

A third input is pending and does **not** block: the M13 OAuth host measurement
(step 11, Q3 = A). Section 5, "Pending operator input: M13", says what changes if
it reports a host strict egress does not cover. That data change needs a
pre-approval for two §282 edits (Q3).

## Questions for the operator

**Q1. Edit §253's expected deprecation text.** §253 (`test/run-tests.sh` ~30074)
asserts `_S253_DEP="is deprecated and will be removed in sandy 3.0.0; Antigravity
CLI, planned for 3.0.0, replaces it"`. The new warning text is in section 4.

- **A (recommended).** Change only that constant to the new substring
  `is deprecated and will be removed in sandy 3.0.0; Antigravity CLI (SANDY_AGENT=antigravity), available since sandy 2.13.0, replaces it`.
  Nothing else in §253 changes. §253(5) already requires only that the
  personal-account line contain `Antigravity`, after `GEMINI_API_KEY`,
  `Vertex AI (gcloud ADC)` and `Code Assist Standard/Enterprise`. The new wording
  keeps that order.
- **B.** Keep the old text in the warning. That fails the brief's acceptance
  criterion "the Gemini deprecation warning … name it as available since 2.13.0".

**Q2. The `## Deprecated` cell (D5).** Section 3 gives the new wording.

- **A (recommended).** Edit the `gemini` row's *use instead* cell as the brief says.
  No row is added or removed, and no *since* cell changes.
- **B.** Leave README's Deprecated table alone. The row would then keep saying
  "planned for sandy 3.0.0", and the brief's criterion "no text says Antigravity is
  planned for 3.0.0" fails. §283(1) would need an exception for that one cell.

**Q3. Pre-approve the §282 edits that an M13 host would need.** If M13 (or the
operator's first harness run) shows agy needs a host outside the strict allowlist,
two existing checks pin today's single host:
- §282(3d): the measured host list (~42224, `for h in play.googleapis.com … accounts.google.com`);
- §282(3f): the posture line `_S282_LINE` (~42239). With two hosts it reads
  `…: www.gstatic.com (antigravity), <host> (antigravity)`.

- **A (recommended).** Pre-approve exactly these two edits for the M13 data change
  only: add the host to the (3d) list, and extend `_S282_LINE` with
  `, <host> (antigravity)`.
- **B.** No pre-approval. If M13 shows a host before this step merges, the loop
  stops and asks.

**Q4. Run the new integration section only on Sundays in CI (a workflow patch).**
CI's integration job has `GEMINI_API_KEY` (`.github/workflows/integration.yml:186`),
so the new section 27 would run on every scheduled run. It starts four daemon
sessions and takes several minutes. The weekday profile already skips the other
long acceptance sections (`19,20,21`).

- **A (recommended).** Write `steps/12-agy-guide-acceptance.ci-weekday-skip.patch`,
  which changes the weekday skip list to `19,20,21,27`. The operator applies it.
- **B.** No patch: section 27 runs on every scheduled run.

## 1. Outcome

When the step is done:

- **The user guide.** `docs/guide/agents.md` has a "Running Antigravity CLI
  (`SANDY_AGENT=antigravity`, 2.13.0, experimental)" section. It covers what the
  agent is, install and updates, sign-in and the credential order, model and
  effort, permissions, sessions and `--resume`, the first-run screens and the
  Terms of Service disclosure, telemetry, strict egress, what is protected, combos
  and the `gemini` refusal, and known limits. Every statement matches what steps
  06 to 11 shipped (SPEC sections are cited per item in section 4).
- **No text calls Antigravity "planned for 3.0.0".** README, SPEC, the guides and
  the two warnings in `sandy` name it as available since 2.13.0. README's agent
  table gains an Antigravity row and its layout tree gains `antigravity/`. The
  stale sentence in `docs/guide/configuration.md` that says first-run screens are
  "not yet seeded" goes. The `--resume` help and its `cli_flags` description stop
  promising an agy picker (agy has none; section 2).
- **`test/acceptance-antigravity.sh`.** A host harness against an isolated
  `$SANDY_HOME`, run on a Docker host. It:
  - refuses inside a sandy sandbox;
  - checks the image build and that `agy --version` matches Google's manifest;
  - checks that a no-credential daemon launch refuses with exit 6 within seconds;
  - with a credential: a headless answer, a first `--start` that reaches agy's
    prompt with no first-run screen, an interactive answer, state across two
    launches, and the hosts reached and denied under strict egress (printed);
  - optionally, a real Google sign-in through `sandy --login antigravity` and an
    ADC run;
  - exits non-zero on any failed check, and when no credential phase ran.
- **Integration runner section 27** runs the harness when `GEMINI_API_KEY` is
  available, and skips otherwise.
- **Host-suite §283** proves the documentation properties, the harness's sandbox
  refusal, its pass/fail arithmetic and its wiring. The harness itself runs only on
  the operator's Docker host.

## 2. Findings

What I checked and how, on this machine (Linux, inside sandy, no Docker):

- **Every "planned for 3.0.0" instance.** The brief's `grep -n -i 'planned for.*3\.0\.0'`
  misses one: `docs/guide/agents.md:66-67` breaks the phrase across a blockquote
  line ("support is planned\n> for sandy 3.0.0"). A Python scan that joins lines
  and drops `> ` markers found eight instances:
  - README.md:206 and :260;
  - SPECIFICATION.md:13 and :1279;
  - docs/guide/agents.md:44-45 and :66-67;
  - sandy:26590 (the personal-account warning) and sandy:27293 (the deprecation
    warning).

  It also found a stale sentence that step 10 should have removed: in
  `docs/guide/configuration.md:27`, the `SANDY_AGENT` row says "Its first-run
  screens are not yet seeded for unattended sessions … until #611's seeding lands".
- **This sandbox's `grep` is ugrep.** `grep -o '.{0,80}…'` fails with "exceeds
  complexity limits". For multi-line document scans use Python (`python3 - <<'PY'`,
  the PYBACK rule), as §283 does.
- **Tests that pin the changed text.** Only §253 (`_S253_DEP`, Q1). Nothing pins the
  README cells, the agents guide, the `--resume` help line or its `cli_flags`
  description (grep over `test/*.sh`, `test/*.py`).
- **agy's real flag behaviour,** measured offline with the scratch agy 1.5.27
  (`HOME` a throwaway dir, stdin `/dev/null`, `timeout 15`):
  - `agy --version` prints `1.5.27` and exits 0;
  - `agy --help`, `agy --version` and `agy conversations list` write nothing under
    `HOME` (`find` afterwards showed only the empty dir);
  - `agy conversations list` in an empty home prints `No saved conversations found.`
    and exits 0;
  - **bare `agy --resume` exits 2 with `flag needs an argument: -resume`**, and
    `--resume` is an alias of `--conversation` (by ID). So `sandy --resume`, which
    steps 09 and 11 pass to agy as is, makes the antigravity pane exit at once, and
    a `--start` with it ends in the readiness verdict `exited` (exit 6). sandy's
    `--help` ("antigravity's, passed to agy as is" under "Open session picker"),
    the `cli_flags` description and SPEC line 138 suggest a picker that does not
    exist. `sandy --resume <id>` passes both tokens and works as agy's
    `--conversation <id>`. This step fixes the text, not the behaviour (section 8);
  - an unknown flag with `-p` exits 2 (`flags provided but not defined`), but with
    `--version` it is ignored;
  - a repeated `--effort` and an invalid `--effort bogus` are both accepted with
    `--version`.
- **Acceptance infrastructure the new harness inherits.**
  - §105(w) loops over `test/acceptance-*.sh`. It requires a line ending
    `_isolate_sandy_home`, a call to `_cleanup_sandy_home`, and, if the file
    assigns `SANDY_HOME_DIR=`, a re-derivation after isolation.
  - §152(3) requires every `test/acceptance-*.sh` to contain the literal
    `RESULT: %d passed, %d failed` and a line starting `[ "$FAIL" -eq 0 ]`.
  - §152(2) requires every runner wrapper's RESULT grep to end `| tail -1 || true)"`.
  - `test/result_checks.py`:
    - `acceptance` mode needs exit 0, exactly one `RESULT: N passed, M failed`
      line (trailing ` …` allowed), N > 0 and M = 0;
    - `answer` mode needs exit 0 and a line equal to the word once `` `* .!`` are
      stripped;
    - `timeout` is the portable timeout (no GNU `timeout` on macOS);
    - `selection` validates section ids against `section "N.` lines.
  - `test/lint-bash32.sh --list` covers every `test/*.sh` and `test/acceptance-*.sh`,
    so §89 lints the new harness automatically.
  - The integration runner's last section is 26, so **27** is free. Its acceptance
    wrappers (§19 to §26) share one shape (`SANDY="$SANDY_SCRIPT" bash "$h" 2>&1 | tee`,
    `PIPESTATUS`, the guarded grep, `result_checks.py acceptance`).
- **Isolation.** `test/lib-isolated-home.sh` copies only the build cache. Host config
  and `.secrets` are not copied, so the harness takes `GEMINI_API_KEY` from its
  environment. `HOME` is not changed: on macOS Docker Desktop's context lives under
  `~/.docker`, so never set `HOME` to a temp dir in the harness. The host ADC file
  is `$HOME/.config/gcloud/application_default_credentials.json`, so
  under `auto` a host that has one would select ADC for a "no credential" launch.
  The harness pins `SANDY_ANTIGRAVITY_AUTH=oauth` for that launch when the file
  exists (an `oauth` pin with no sign-in refuses the same way, sandy:27262).
- **Inside-sandbox markers.** `/etc/sandy-session.json` exists in every sandy
  container (the published marker), and the container env has `SANDY_LAUNCH_ID` and
  `SANDY_SANDBOX_NAME` (checked here with `env`). The existing host harnesses
  refuse on the marker file (`test/host-check-pane-tag.sh:26`,
  `steps/antigravity-spike.sh:21`).
- **Strict-egress evidence.**
  - `$SANDBOX_DIR/proxy.log` is truncated at each launch (sandy ~23353).
  - With `SANDY_EGRESS_LOG=1` the proxy writes
    `sandy-proxy: allow :<port> <host>` once per distinct host
    (`proxy/egresslog.go:39`).
  - Denials are `sandy-proxy: deny :<port> <host> (<reason>)` or
    `sandy-proxy: deny CONNECT <host>:<port> (<reason>)` (`proxy/transparent.go:58`,
    `proxy/connect.go:53`).
  - The posture line `Strict egress also allows, for the agents in this session: www.gstatic.com (antigravity)`
    is `info`, which prints to **stdout** at every verbosity (sandy:640).
  - The deprecated `SANDY_EGRESS_PROXY`, which the integration runner exports as
    `0`, loses to `SANDY_EGRESS` with a warning (sandy ~20450). The harness unsets
    it anyway.
- **`--build-only` exits (sandy ~23055) before the credential loader** (~27315), so a
  build needs no credential and is never refused for lacking one.
- **Messages the harness keys on:**
  - the no-credential refusal (sandy:711):
    `[sandy] ERROR: <reason> Refusing to start Antigravity: …`, where every reason
    names `sandy --login antigravity` except the `adc` one;
  - the headless NOTE (sandy:17096):
    `[sandy] NOTE: agy -p exited 0 without the permission bypass: …`, printed to
    stderr only when agy exits 0 without the bypass.
- **Not shown by `--accounts`.** `_sandy_accounts` (sandy ~9530 to 9590) has no
  `antigravity` arm: the row appears with an empty CRED and ACCOUNT. This goes in
  the guide's known limits.
- **`GOOGLE_CLOUD_PROJECT` is forwarded only inside the gemini block** (sandy ~29784).
  An Antigravity ADC session does not get it unless the user forwards it with
  `SANDY_EXTRA_ENV`. This goes in the guide's known limits and the harness's ADC
  observation.
- **D5 vs the brief** (Q2), and **§253** (Q1), above.
- **M11 is recorded** (SPEC line 539 has the OAuth result). **M13 is not.**

**Could not be checked here:** everything the harness does: a real image build and
`agy --help` check, real `docker run`, tmux, a model answer, a Google sign-in, ADC,
strict egress through the real proxy, and the `$HOME` census. Also macOS: the
harness is host shell and must follow the BSD rules (section 5). §283 runs here and
on CI. The operator runs the harness (section 7, "Host action").

**Dead ends to avoid:**

- **Running the harness, tmux or docker in this sandbox.** §283 never runs the harness
  past its guard.
- **Setting `HOME` in the harness** (it breaks Docker Desktop's context on macOS).
- **Passing `GEMINI_API_KEY` in argv** (`env GEMINI_API_KEY=… sandy`, or as an
  argument to `result_checks.py timeout`). Export it inside a subshell instead.
- **GNU `timeout` on the host**: use `python3 test/result_checks.py timeout N cmd…`.
- **Matching the agy answer in a pane against a word the prompt contains.** The pane
  echoes the prompt. Ask for a number that the prompt does not contain
  ("What is 20+22? …" → `42`).
- **`grep … | head` under pipefail** (GREPM). Use `grep -m1`.
- **A `.{0,N}` grep pattern** (ugrep here). Use Python for the document scans.
- **Editing any existing test other than §253's constant** (and §282 under Q3, only
  if M13 needs it).

## 3. Files

| File | Change |
|---|---|
| `docs/guide/agents.md` | (a) New section `## Running Antigravity CLI (\`SANDY_AGENT=antigravity\`, 2.13.0, experimental)`, after the Mirror section and before "Multi-agent mode" (content: section 4). (b) Gemini section: the two blockquotes (~44 and ~66) say Antigravity CLI is available since 2.13.0 and link the new section. (c) Codex `--login` paragraph (~95): "Other agents already have a route" gains "antigravity: `sandy --login antigravity` (2.13.0)". (d) "Multi-agent mode": the first sentence lists Antigravity (with the gemini exception); the images sentence lists `sandy-antigravity` and says `sandy-full` bundles **six** CLIs; the config-dirs sentence adds antigravity's `~/.gemini` (its own) and `~/.config/antigravity`. |
| `docs/guide/README.md` | The Agents row (~8) lists Antigravity. |
| `docs/guide/configuration.md` | (a) `SANDY_AGENT` row (~27): drop "Its first-run screens are not yet seeded … until #611's seeding lands". (b) A new `--login antigravity` row after `--login codex` (~124). (c) `--resume` row (~112): add the antigravity behaviour (section 4). (d) `--start` exit codes paragraph (~143): "for Codex and Grok" → "for Codex, Grok and Antigravity", naming `sandy --login antigravity`. |
| `docs/guide/daemon.md` | Exit-code paragraph (~98): "(a Codex or Grok workspace, …)" → "(a Codex, Grok or Antigravity workspace, …)", and the login commands name `sandy --login antigravity`. |
| `README.md` | (a) Agents table (~205): a new row after Mirror, `\| Antigravity CLI (Google, 2.13.0, experimental; never with Gemini CLI) \| \`antigravity\` \| A Google sign-in kept per project (\`sandy --login antigravity\`), \`GEMINI_API_KEY\`, or gcloud ADC \|`. (b) The Gemini row's first cell: "Antigravity CLI, planned for sandy 3.0.0, replaces it" → "Antigravity CLI (`antigravity`, available since 2.13.0) replaces it". (c) Deprecated `gemini` row's *use instead* cell (Q2): "Antigravity CLI (`agy`, `SANDY_AGENT=antigravity`), available since sandy 2.13.0 (experimental), which replaces Gemini CLI." followed by the rest of the cell as it is. (d) The layout tree (~84): an `antigravity/` entry with `gemini/` (mounted at `~/.gemini`, agy's own) and `config/` (at `~/.config/antigravity`), "only if SANDY_AGENT uses antigravity". (e) ~101: the persisting-logins sentence adds "an Antigravity sign-in (`sandy --login antigravity`, 2.13.0)". (f) "You run several agents." (~70): add Antigravity. |
| `SPECIFICATION.md` | (a) Line 13: "replacement: Antigravity CLI, planned for 3.0.0" → "replacement: Antigravity CLI, `antigravity`, available since 2.13.0". (b) Line 1279: "noting that Antigravity CLI support is planned for 3.0.0" → "noting that Antigravity CLI (`SANDY_AGENT=antigravity`, available since 2.13.0) replaces Gemini CLI and signs in with `sandy --login antigravity`". (c) Line 138 (Argument Forwarding): after "`--resume` reach agy verbatim", add: "agy's `--resume` is an alias of `--conversation` and needs a conversation id (`sandy --resume <id>`; `agy conversations list` shows them); a bare `--resume` makes agy exit 2 (measured on 1.5.27)". (d) §12 "Antigravity command", the Continue bullet: the same one-line note. (e) §8 table (~1037): "unconfirmed until M13 or step 12's harness" → "unconfirmed until the operator's run of `test/acceptance-antigravity.sh`, whose sign-in phase prints the hosts reached under strict egress". |
| `sandy` | (a) sandy:26590, the personal-account `warn`: replace "Antigravity CLI support is planned for sandy 3.0.0." with "Antigravity CLI, which replaces Gemini CLI, is available since sandy 2.13.0 (SANDY_AGENT=antigravity; sign in with sandy --login antigravity)." (b) sandy:27293, the deprecation `warn`: replace "Antigravity CLI, planned for 3.0.0, replaces it." with "Antigravity CLI (SANDY_AGENT=antigravity), available since sandy 2.13.0, replaces it." (c) `--help` `--resume` entry (~13633): "Open session picker (claude, codex's own picker; for antigravity, agy needs a conversation id: sandy --resume <id>)". (d) `cli_flags` `--resume` description (~7018): "Open session picker. For codex (#427) this is codex resume, its own picker. For antigravity (#611) it reaches agy verbatim; agy has no picker and needs a conversation id after it (sandy --resume <id>)." No other line changes. |
| `test/acceptance-antigravity.sh` | **New.** The harness (sections 4 and 5). Mode `0755` like the others (check `git ls-files -s test/acceptance-daemon.sh` and match it). |
| `test/run-integration-tests.sh` | (a) New section `27. Antigravity acceptance (#611) — test/acceptance-antigravity.sh` after section 26, the same wrapper shape as 26, gated on `HAS_GEMINI_API_KEY`: `skip "antigravity acceptance (no GEMINI_API_KEY)"` otherwise. (b) The header's "What runs with what" table gains `GEMINI_API_KEY │ … + §27: antigravity acceptance (test/acceptance-antigravity.sh)`. |
| `test/run-tests.sh` | New **§283** after §282, before `# BEGIN SUMMARY` (section 6). **§253: only the `_S253_DEP` constant** (Q1). |
| `docs/DESIGN-NOTES.md` | The acceptance-harness list (~964): add `acceptance-uds-delivery.sh` (§25) and `acceptance-named-sessions.sh` (§26), both missing today, and `acceptance-antigravity.sh` (§27). |
| `docs/TESTING_PLAN.md` | A short section "Antigravity acceptance (2.13.0)": the command, the opt-in variables, and that it is the D13 pre-promotion check. |
| `steps/12-agy-guide-acceptance.ci-weekday-skip.patch` | **Only under Q4 = A.** A `git diff`-format patch of `.github/workflows/integration.yml` changing `'19,20,21'` to `'19,20,21,27'` in the weekday `SANDY_INTEG_SKIP` expression (line ~190) and in the `skip` input's description (~30). The step never edits `.github/`. |

**Not changed, and why:**
- `regen-config-docs.sh`, `regen-template.sh` and `regen-doctor.sh` have nothing to
  regenerate: no key, no heredoc and no doctor change. Their `--check` must stay
  clean. Under the M13 data change, `regen-config-docs.sh` *is* run (section 5).
- `SPEC_INTROSPECTION.md`: its 2.13.0 entry already says the `--resume` description
  "names antigravity", which stays true.
- `CLAUDE.md`: no rule or gotcha changes.

## 4. Interfaces

### Warning texts (sandy)

```
warn "The gemini agent (Gemini CLI) is deprecated and will be removed in sandy 3.0.0; Antigravity CLI (SANDY_AGENT=antigravity), available since sandy 2.13.0, replaces it. This launch selected it through SANDY_AGENT, --agent or 'all' (see README ## Deprecated)."

warn "Gemini will use your host Google-account login (~/.gemini OAuth). If this is a personal Google account (free, Google AI Pro/Ultra), Gemini CLI no longer serves it (since 2026-06-18): set GEMINI_API_KEY or use Vertex AI (gcloud ADC). Gemini Code Assist Standard/Enterprise logins still work. Antigravity CLI, which replaces Gemini CLI, is available since sandy 2.13.0 (SANDY_AGENT=antigravity; sign in with sandy --login antigravity)."
```

The deprecated thing comes first (§138's rule). The personal-account line keeps
§253(5)'s order and never names `SANDY_GEMINI_AUTH`.

### The guide section (docs/guide/agents.md)

Write it in the style of the Mirror section: one paragraph, a credential table,
then bullets. Each item below names its source, so the verifier can read it
against the code:

1. **What it is.** Google's Antigravity CLI (`agy`), the replacement for Gemini
   CLI. Experimental in 2.13.0 and not part of `all` (SPEC line 18).
2. **Install and updates.** The image follows Google's release manifest, with the
   download sha512-verified against it. Sandy pins no version. A launch checks the
   manifest and rebuilds `sandy-antigravity` when a newer release exists (skipped
   with `SANDY_OFFLINE=1` / `--no-update-check`). The build fails if `agy --help`
   no longer lists a flag sandy passes. agy's own auto-update is off. (SPEC §5
   "Phase 2 (alt)", §17 "Antigravity CLI Updates".)
3. **Credentials table**, under `auto` in this order (SPEC §11 "Antigravity
   Credentials"). The sign-in comes first, and exactly one credential is used:

   | Path | How | Notes |
   |---|---|---|
   | Google sign-in | `sandy --login antigravity` in the workspace | Kept in this sandbox. A sign-in on your host cannot be reused: agy keeps it in the OS keyring. |
   | API key | `GEMINI_API_KEY` in `.sandy/.secrets` or env | Sandy also sets `modelProvider: "gemini"` in agy's settings, which agy needs to use the key. |
   | ADC | `gcloud auth application-default login` on the host | Mounted read-only, with `AGY_ADC_AUTH=true`. |

   - `SANDY_ANTIGRAVITY_AUTH=auto|oauth|api_key|adc` forces one, and is gated as
     the configuration guide says.
   - With a sign-in and a key both present, `auto` uses the sign-in and warns.
   - The sign-in stays in the home under `api_key` and `adc`, but agy does not use
     it (measured in the D13 spike).
4. **`sandy --login antigravity`** (SPEC E.13b):
   - a one-shot session whose pane is agy's sign-in (paste-the-code OAuth);
   - it reports whether the sign-in was saved;
   - it needs a terminal (a non-terminal one is refused);
   - it is refused while a session for the workspace is running ("stop it first");
   - `--workspace` and `--dry-run` are accepted.
5. **No credential** (SPEC §11): `--start`, a headless run or a non-terminal launch
   is refused (exit 1; a `--start` client exits 6) and the error names
   `sandy --login antigravity`. On a terminal the launch starts and agy shows its
   sign-in.
6. **Model and effort** (SPEC §12 "Antigravity command"):
   - `ANTIGRAVITY_MODEL` passes `--model` (it may not start with `-`);
   - `SANDY_MODEL` is Claude's key and is never used for agy;
   - `SANDY_EFFORT` passes `--effort` with the same level name;
   - unset, sandy passes neither;
   - your own `--model` or `--effort` in the args wins, with a note.
7. **Permissions:**
   - with `SANDY_SKIP_PERMISSIONS=true` (the default) agy gets
     `--dangerously-skip-permissions`; with `false`, nothing;
   - in a one-shot `-p` run agy denies an action that needs approval without
     failing, so sandy prints a NOTE when such a run exits 0 without the bypass;
   - exit 3 is an API or model error, and sandy prints a hint.
8. **Sessions:**
   - an interactive launch continues the workspace's last conversation
     (`--continue`) when this sandbox holds one;
   - `sandy --new` starts fresh;
   - **`sandy --resume <conversation-id>` opens a specific conversation** (agy's
     `--resume` needs an id; `agy conversations list` inside the session shows
     them). A bare `sandy --resume` makes agy exit at once;
   - headless runs never continue, unless you pass `-c` yourself.
9. **First run, and the Terms of Service** (SPEC §4 "Antigravity first-run seeds",
   the same substance):
   - sandy marks agy's onboarding complete and trusts the workspace on every
     non-headless launch, so no colour, Terms of Service or trust screen appears;
   - **this means sandy passes agy's "Terms of Service & Data Use" screen for you.**
     That screen's checkbox, ticked by default, agrees to let Google collect and
     use your Interactions data to improve Antigravity CLI;
   - link the Terms of Service (https://antigravity.google/terms) and the Google
     Privacy Policy (https://policies.google.com/privacy);
   - where the opt-out lives: as SPEC says, no local file records the choice, and
     it appears to belong to your Google account. If you do not want that, do not
     use antigravity in sandy, or opt out as Google describes;
   - **readiness:** a `--start` session is reported ready only when agy shows its
     prompt. A sign-in, Settings Error, unrecognised screen or exited agy makes
     `--start` exit 6, with a message naming the screen and the fix (SPEC §12
     "Antigravity readiness"; `daemon.md`).
10. **Telemetry** (SPEC §8):
    - agy sends usage telemetry to `play.googleapis.com` from its first start, on
      by default;
    - there is no environment opt-out, and **sandy does not disable it**;
    - strict egress allows it (`*.googleapis.com`);
    - it is separate from the Terms of Service choice.
11. **Strict egress** (SPEC §8 "Per-agent hosts"): with antigravity selected, strict
    also allows `www.gstatic.com` (agy's plugin marketplace), and the launch says
    so. Everything else agy uses is in the default list.
12. **What is protected** (security.md, SPEC §9). One paragraph and a link to
    [Security notes](security.md), no table copy:
    - read-only in every session when they exist:
      `.agents/`, `.agent/`, `_agents/` and `_agent/` `hooks.json`,
      `mcp_config.json` and `plugins.json`; their `plugins/` folders; and
      `.gemini/config.json`;
    - a launch warns when `plugins.json` or `.gemini/config.json` exists, because
      sandy does not protect the folders they name;
    - `skills/`, `agents/` and `rules/` in those four directories stay writable and
      are reported at session end;
    - agy reads neither `.env` nor `.gemini/.env`.
13. **Home** (SPEC §4 "Antigravity home"):
    - its own `antigravity/gemini/` (at `~/.gemini`) and `antigravity/config/`
      (at `~/.config/antigravity`) in the sandbox;
    - never Gemini CLI's `gemini/`;
    - conversations and the sign-in persist across launches.
14. **Combos** (SPEC "Multi-Agent Mode"):
    - antigravity can share a session with any agent except `gemini` (refused:
      both keep their state in `~/.gemini`) and `mirror` (which runs alone);
    - a combo uses `sandy-full`.
15. **Known limits:**
    - experimental;
    - `--remote`, skill packs and Discord channels are not supported (as for
      codex);
    - `sandy --accounts` shows no account for it;
    - under ADC, `GOOGLE_CLOUD_PROJECT` is not forwarded (forward it with
      `SANDY_EXTRA_ENV=GOOGLE_CLOUD_PROJECT` if agy asks for a project);
    - a valid-ADC first run was not measured;
    - an expired sign-in in a `--start` session ends in exit 6 at readiness; run
      `sandy --login antigravity` again;
    - a combo with `gemini` is refused.

The section mentions no consumer by name (CLAUDE.md consumer boundary).

### `test/acceptance-antigravity.sh`

**Usage (header comment and `--help`-free):**

```
bash test/acceptance-antigravity.sh                       # uses ../sandy next to this script
SANDY=/path/to/sandy bash test/acceptance-antigravity.sh
```

**Environment it reads:**

| Variable | Meaning |
|---|---|
| `SANDY` | the sandy to test (default: `<script dir>/../sandy`, canonicalized) |
| `GEMINI_API_KEY` | enables phase K (API key). Read once into a private variable, then **unset** from the environment; exported only inside the subshells of launches that should have it |
| `ACC_AGY_LOGIN=1` | enables phase O (a real Google sign-in). Needs stdin and stdout to be a terminal, else the harness exits 2 before doing anything |
| `ACC_AGY_ADC=1` | enables phase A. Needs the host ADC file, else exit 2 |
| `ACC_AGY_REBUILD=1` | phase B passes `--rebuild` (recommended once before promotion) |
| `ACC_AGY_TIMEOUT` | per headless launch, seconds (default 300) |
| `ANTIGRAVITY_MODEL` | passed through untouched if set (the operator's choice) |
| `SANDY_TEST_NO_ISOLATE=1` | the lib's opt-out, as in every harness |

**Exit status:** `0` = every check passed and at least one check ran. `1` = a check
failed, or none ran. `2` = refused or a precondition is missing (inside a sandy
sandbox; no `docker`, `python3`, `curl` or `git`; `ACC_AGY_LOGIN=1` without a
terminal; `ACC_AGY_ADC=1` without the ADC file; `SANDY` not executable).

**Output:**
- one line per check, `  PASS <title>` / `  FAIL <title>`;
- `  NOTE <text>` lines for observations, which never change the counts;
- phase headers `== B. …`;
- last of all, exactly one
  `RESULT: <p> passed, <f> failed` line, followed when phases were skipped by
  ` (skipped: K, A)`, printed with `printf 'RESULT: %d passed, %d failed%s\n'`;
- the last line of the file is
  `[ "$FAIL" -eq 0 ] && [ "$PASS" -gt 0 ]`.

**Marked blocks (§283 extracts them; keep the markers exact):**

```
# BEGIN acc-agy guard
if [ -e /etc/sandy-session.json ] || [ -n "${SANDY_LAUNCH_ID:-}" ] || [ -n "${SANDY_SANDBOX_NAME:-}" ]; then
    echo "Refusing: this looks like a sandy sandbox (/etc/sandy-session.json or the container's SANDY_ variables). Run this on the Docker host; tmux and docker here would reach the live session." >&2
    exit 2
fi
# END acc-agy guard

# BEGIN acc-agy tally
PASS=0; FAIL=0; SKIPPED=""
ck()   { local t="$1"; shift; if "$@" >/dev/null 2>&1; then printf '  PASS %s\n' "$t"; PASS=$((PASS+1)); else printf '  FAIL %s\n' "$t"; FAIL=$((FAIL+1)); fi; }
note() { printf '  NOTE %s\n' "$*"; }
skip_phase() { SKIPPED="${SKIPPED:+$SKIPPED, }$1"; printf '  SKIP phase %s: %s\n' "$1" "$2"; }
# END acc-agy tally
...
# BEGIN acc-agy result
echo
_sfx=""; [ -z "$SKIPPED" ] || _sfx=" (skipped: $SKIPPED)"
printf 'RESULT: %d passed, %d failed%s\n' "$PASS" "$FAIL" "$_sfx"
[ "$FAIL" -eq 0 ] && [ "$PASS" -gt 0 ]
# END acc-agy result
```

(`ck` takes a command and its arguments, never an `eval` string.)

The guard block is the **first executable statement** of the file, after the
shebang, the comments and `set -uo pipefail`. It runs before anything is unset,
sourced or probed. The result block is the end of the file.

**Phases and checks.** Each workspace is `$(cd "$(mktemp -d)" && pwd -P)/acc-agy-<phase>-$$`
with `git init -q`. Each sandbox is the one `"$SANDY_HOME"/sandboxes/<basename>-*`
(the isolated home holds only this run's). `cid WS` is
`docker ps -q --filter label=sandy.daemon=true --filter "label=sandy.workspace_path=$WS"`
taken with `grep -m1 .`. `dx C …` is `docker exec -u "$(id -u)" -e HOME=/home/sandy C …`.
The headless question is `What is 20+22? Reply with only the number.` and the answer
is checked with `python3 "$DIR/result_checks.py" answer "$rc" 42 < out`.

- **B (always): the image.**
  - B0 (`NOTE`): the docker server arch and the manifest URL. The base is read from
    `sandy`'s `_SANDY_AGY_MANIFEST_BASE=` line, not hard-coded. The platform is
    `linux_amd64` or `linux_arm64` from `docker version --format '{{.Server.Arch}}'`.
  - The manifest's `version` is fetched (`curl -fsSL`) before and after the build.
  - B1: `"$SANDY" --agent antigravity --build-only [--rebuild]`, run in a temp
    workspace with stdin `/dev/null`, exits 0.
  - B2: `docker image inspect sandy-antigravity` succeeds.
  - B3: `docker run --rm --network none --entrypoint agy sandy-antigravity --version`
    equals `docker run --rm --network none --entrypoint cat sandy-antigravity /opt/antigravity/.version`,
    and equals the manifest's version before or after the build. The title prints
    all three.
- **N (always): no credential.** A fresh workspace with no key in the environment;
  `SANDY_ANTIGRAVITY_AUTH=oauth` when the host ADC file exists, else unset (`auto`).
  - N1: `--start --agent antigravity --workspace WS` exits 6 within 30 s of wall
    clock (`date +%s`), the output contains `Refusing to start Antigravity`, and no
    container for WS remains.
  - N2: headless `-p` in WS exits 1 within 30 s, with the same text, and no
    container remains.
- **K (GEMINI_API_KEY): API key.** Workspaces WK1 (headless) and WK2 (interactive).
  - K1: headless in WK1 answers 42.
  - K2 (first interactive launch, fresh WK2): `--start` exits 0. Then:
    - (a) `dx C tmux capture-pane -p -t sandy` has a line matching
      `^\? for shortcuts` and no line matching any of `Choose your color scheme`,
      `Terms of Service & Data Use`, `Do you trust the contents of this project`,
      `Select login method`, `Settings Error`;
    - (b) `dx C sh -c '[ -w "$HOME/.config" ]'`, for step 07's carry. On failure
      the title names the remedy, a one-line `chown` in the entrypoint's root
      section;
    - (c) census reference: `dx C mktemp` gives a file in the container's `/tmp`,
      then one second's sleep;
    - (d) the harness types the question into the pane
      (`tmux send-keys -t sandy -l '<question>'`, then `send-keys -t sandy Enter`)
      and polls the capture every 2 s for up to 120 s for a line that holds `42` as
      a whole word. Check: found;
    - (e) census: `dx C find /home/sandy -xdev \( -type f -o -type l \) -newer <ref> -print`
      prints nothing. `-xdev` keeps it on the home tmpfs, so the mounted
      `~/.gemini` and `~/.config/antigravity` are excluded. Anything listed was
      written by agy during the prompt into a place lost at exit. The title lists
      the paths;
    - (f) `NOTE`: `dx C find /home/sandy -xdev -maxdepth 3` (paths only), for the
      operator to eyeball startup writes;
    - (g) `--stop --workspace WK2` exits 0, and the host has at least one regular
      `"$SB"/antigravity/gemini/antigravity-cli/conversations/*.db`.
  - K3 (second launch of WK2, under strict egress): `SANDY_EGRESS=strict SANDY_EGRESS_LOG=1 --start` exits 0. Then:
    - (a) the agy process in the container was started with `--continue` (read
      `/proc/<pid>/cmdline` of every pid inside one `dx C sh -c …`, NUL to space,
      and look for a command starting with `agy ` that holds ` --continue`);
    - (b) `dx C sh -c 'cd "$SANDY_WORKSPACE" && agy conversations list'` exits 0
      and does not print `No saved conversations found.`;
    - (c) type the question again and expect `42` (as K2(d));
    - (d) `--stop` exits 0;
    - (e) `"$SB/proxy.log"` has a `sandy-proxy: allow :443 www.gstatic.com` line;
    - (f) it has no `sandy-proxy: deny ` line;
    - NOTE lines: every distinct allowed host, then every deny line.
  - K4 (strict headless in WK1): `SANDY_EGRESS=strict SANDY_EGRESS_LOG=1 -p`
    answers 42, its stdout holds
    `Strict egress also allows, for the agents in this session: www.gstatic.com (antigravity)`,
    and the proxy log has no deny line. NOTE lines list the hosts.
  - K5 (bypass, the default): `-p 'Create a file named acc-bypass.txt in the current directory containing the word ok, then reply DONE.'`
    exits 0 and `WK1/acc-bypass.txt` exists on the host.
  - K6 (no bypass): the same with `SANDY_SKIP_PERMISSIONS=false` and
    `acc-deny.txt`. Check: stderr has `[sandy] NOTE: agy -p exited 0 without the permission bypass`
    if and only if the run exited 0. `NOTE`: the exit code and whether
    `acc-deny.txt` was created (agy's behaviour, carried from step 09).
- **O (ACC_AGY_LOGIN=1): a real Google sign-in.** Workspace WO.
  - O0: the harness prints what to do (sign in with Google, then leave agy; the
    pane reports whether the sign-in was saved and waits for Enter). It then runs
    `"$SANDY" --login antigravity --workspace WO` on the terminal, without the key
    in the environment. Check: `"$SB"/antigravity/gemini/antigravity-cli/antigravity-oauth-token`
    is a non-empty regular file and not a symlink. Its content is never read.
  - O1: headless, `SANDY_ANTIGRAVITY_AUTH=oauth`, answers 42.
  - O2: `SANDY_ANTIGRAVITY_AUTH=oauth SANDY_EGRESS=strict SANDY_EGRESS_LOG=1 --start`
    exits 0; the capture passes K2(a)'s test; a typed question gets `42`; `--stop`
    exits 0; the proxy log has no deny line. NOTE lines list every host. **This is
    the M13 measurement under real strict egress.**
  - O3 (the premise behind step 08's one-credential answer A):
    `SANDY_ANTIGRAVITY_AUTH=api_key` with `GEMINI_API_KEY=acc-agy-invalid-key-0000`
    (a fixed, obviously invalid string), headless. Check: it exits non-zero and has
    no answer line `42`, so agy used the key, not the sign-in in the home.
  - O4: headless `SANDY_ANTIGRAVITY_AUTH=oauth` again answers 42. This shows sandy
    removed `modelProvider`, and the sign-in survived five launches.
  - O5: strict headless under oauth answers 42 with no deny line. NOTE lines list
    the hosts.
- **A (ACC_AGY_ADC=1): ADC.** Workspace WA, no key.
  - A1: headless `SANDY_ANTIGRAVITY_AUTH=adc` answers 42.
  - On failure, if `GOOGLE_CLOUD_PROJECT` is set, it reruns once with
    `SANDY_EXTRA_ENV=GOOGLE_CLOUD_PROJECT` and reports the outcome as a `NOTE`
    (step 08's carry).
- **No credential phase ran** (neither K nor O): one `FAIL` titled `no credential phase ran: set GEMINI_API_KEY, or ACC_AGY_LOGIN=1 on a terminal`.

**Cleanup (EXIT trap):** `--stop --workspace` every workspace it made (errors
ignored); remove the workspaces' temp parents; `_cleanup_sandy_home`. That removes
the sign-in token with the isolated home. It never removes images.

### Integration runner section 27

```
# ============================================================
section "27. Antigravity acceptance (#611) — test/acceptance-antigravity.sh"
# ============================================================
if [ "$_SECTION_ON" = true ]; then
<comment: what it proves; API-key phases only, sign-in and ADC are opt-in on a terminal>
_acc_agy="$_INT_SELF_DIR/acceptance-antigravity.sh"
if [ "$HAS_GEMINI_API_KEY" != true ]; then
    skip "antigravity acceptance (no GEMINI_API_KEY)"
elif [ -f "$_acc_agy" ]; then
    <the section 26 wrapper, verbatim shape, with labels "antigravity acceptance">
else
    skip "antigravity acceptance (acceptance-antigravity.sh not found)"
fi
fi  # section 27
```

The runner never sets `ACC_AGY_LOGIN` or `ACC_AGY_ADC`.

## 5. Behaviour and edge cases

- **The guard comes first and has no bypass.** No variable turns it off. The marker
  path is fixed. §283 tests the block by extracting it and replacing the path in
  the extracted text (section 6).
- **Unset what the environment brings.** After the guard, and after reading
  `SANDY_TEST_NO_ISOLATE`, unset every exported `SANDY_*` except `SANDY_HOME`
  (`compgen -e`). `SANDY_HOME` is the lib's seed source, and the lib re-exports it.
  Then `_isolate_sandy_home`, at the end of its line (§105(w)).
  - Also unset `GEMINI_API_KEY` (kept privately), `SANDY_EGRESS_PROXY`,
    `GOOGLE_APPLICATION_CREDENTIALS` and `AGY_ADC_AUTH`.
  - Every launch sets `--agent antigravity` and, where it matters,
    `SANDY_ANTIGRAVITY_AUTH`, `SANDY_EGRESS` and `SANDY_SKIP_PERMISSIONS`
    explicitly in its own subshell.
- **Secrets.** The key is exported only inside `( … )` subshells. It never appears
  in argv, a title, a NOTE or a file the harness writes. The harness never prints
  sandy's or agy's output wholesale.
  - On a failed check it prints the last 20 lines of that launch's combined output
    through `sed 's/^/    /'`. sandy never echoes the key (SPEC §11, "Not
    messages").
  - O3's invalid key is a fixed literal, not a secret.
- **Timeouts.** Every `sandy` call is wrapped in
  `python3 "$DIR/result_checks.py" timeout <s> …`:
  - headless: `ACC_AGY_TIMEOUT`;
  - `--start`: 700 s, above the client's own 600 s budget;
  - `--stop`: 120 s;
  - `--login`: no timeout (a person is typing).

  Timing for N1/N2 uses `date +%s` around the call.
- **stdin.** Every launch except O0 gets `</dev/null`. A non-terminal `--start`
  skips the approval pre-pass, and the isolated home has no workspace config, so
  nothing prompts.
- **macOS (host shell):**
  - canonicalize `mktemp -d` (`cd … && pwd -P`), because the workspace label holds
    the canonical path;
  - no GNU `timeout`, `sed -i`, `stat -c`, `readlink -f` or `grep -P`;
  - `wc -l | tr -d ' '`; `grep -m1`, never `grep | head`;
  - no `.{0,N}` patterns;
  - `docker exec` bodies are Linux (mark them `# lint-bash32: allow GNUBIN` only if
    the lint flags one).
- **The proxy log is read after `--stop`.** The log streamer stops with the session,
  and the file stays in the sandbox until the next launch truncates it. K3 and O2
  read it before the next launch of the same workspace.
- **A deny line fails the check even when an optional feature caused it.** That is
  deliberate: a denial is exactly what Q3 / M13 turns into a data change, and the
  operator decides.
- **Order of phases:** B, N, K, O, A. K runs before O so that the API-key
  first-launch checks never see a sign-in. Each phase uses its own workspace, so
  sandboxes never mix credentials.
- **A failing check does not stop the run**, except:
  - if B1 fails, every later phase is skipped with a `FAIL`
    `image build failed; later phases not run`;
  - if a `--start` fails, that session's in-container checks are skipped and
    counted as one `FAIL`.
- **Nothing here changes sandy's behaviour.** The `sandy` edits are two message
  strings, one `--help` line and one `cli_flags` description.

### Pending operator input: M13 (step 11, Q3 = A)

If the operator records M13's output, or the first harness run's O2/O5 NOTE lines,
before this step merges, and it shows a host `H` that is **not** covered by the
strict list, the implementer applies this data change on the branch:

1. **`sandy`, `_sandy_agent_egress_hosts`:**
   `antigravity) printf '%s\n' www.gstatic.com H ;;`, and its comment above.
2. **`sandy`, `_sandy_key_metadata`:** the `SANDY_EGRESS` description's
   "(antigravity: www.gstatic.com, its plugin marketplace)" names `H` too. Then run
   `test/regen-config-docs.sh`.
3. **`SPECIFICATION.md` §8:**
   - the "Added only when antigravity runs" line;
   - a table row for `H` ("measured (M13), OAuth", covered by "per-agent entry");
   - the example posture line;
   - the OAuth rows' "How known" becomes "measured (M13)" for the hosts M13 saw.
4. **The guides:**
   - `docs/guide/network.md:17`;
   - the `SANDY_EGRESS` row in `docs/guide/configuration.md:64`;
   - the guide section's strict-egress item.
5. **§282, only under Q3 = A:**
   - (3d)'s host list gains `H`;
   - `_S282_LINE` becomes `…: www.gstatic.com (antigravity), H (antigravity)`.

Then re-run §282, §283 and the gate. A host under `*.googleapis.com` or
`accounts.google.com` needs nothing: record it in the SPEC table's "How known"
column only. Anything that is not a host list change goes back to the planner.

## 6. Tests

New section **§283** (the next free number on this branch: §282 is the last, and
nothing on `build` uses §283 or later). It survives `set -euo pipefail` and the ERR
trap. It calls `_fx_schema` and `_fx_a6` at the top, unsets `SANDY_AGENT`,
`SANDY_ANTIGRAVITY_AUTH`, `ANTIGRAVITY_MODEL`, `SANDY_GEMINI_AUTH` and
`GEMINI_API_KEY`, and ends with `_a6_done`. Repository paths come from
`"$(cd "$(dirname "$0")/.." && pwd)"`, so a scratch copy of the tree can be
mutation-tested. Fakes: the suite's A6 docker stub (existing) for (2); a
recording stub directory, made in the section's `mktemp -d`, for (5). Both live in
the section.

Section title: `§283: Antigravity is documented as shipped in 2.13.0 (no "planned for 3.0.0", the Gemini warnings and README name it, the agents guide has its section with every Antigravity key), and test/acceptance-antigravity.sh refuses inside a sandy sandbox, exits non-zero on a failed or empty run, and is wired into the integration runner as section 27 (#611)`.

| # | Criterion (brief or added) | Check | Fake or real |
|---|---|---|---|
| 0 | vacuity | §283(0): the scan read README.md, SPECIFICATION.md, SPEC_INTROSPECTION.md, sandy and every `docs/guide/*.md` (at least 12 files, each non-empty), and `test/acceptance-antigravity.sh` exists | real files |
| 1 | Brief: no text says Antigravity is planned for 3.0.0 | §283(1): one `python3 - <<'PY'` scan of those files. It joins lines with `re.sub(r'\n(?:>\s*)?', ' ', text)` and searches case-insensitively for `planned\s+for\s+(sandy\s+)?3\.0\.0`, `support\s+is\s+planned` and `not\s+yet\s+seeded`. Check: no match; the title names file:line for each hit. Mutations: restore agents.md:66's two-line text (proves the join); restore sandy:27293; restore configuration.md's "not yet seeded" | real files |
| 2 | Brief: the Gemini deprecation warning names Antigravity as available since 2.13.0 | §283(2): `_a6_launch s283-oauth SANDY_AGENT=gemini` with a seeded host `.gemini/oauth_creds.json` (its own seeding function, `_s283_seed_oauth`, as §253 seeds). Check: rc 0, agent args non-empty (it reached `docker run`); the line holding `is deprecated and will be removed in sandy 3.0.0` contains `Antigravity CLI (SANDY_AGENT=antigravity), available since sandy 2.13.0`; the line holding `Gemini CLI no longer serves it` contains `available since sandy 2.13.0` and `sandy --login antigravity`; neither line contains `planned`. Mutations: either string reverted in a copy of `sandy` | real launch, A6 docker stub |
| 2b | (existing, edited per Q1) | §253(1) and (4) count the new `_S253_DEP` exactly once, and (8) proves introspection prints neither | real launch, A6 stub |
| 3 | Brief: README names it as available since 2.13.0 | §283(3), Python over README.md: (a) under `## Agents`, a table row whose second cell is `` `antigravity` `` and whose first cell has `Antigravity CLI` and `2.13.0`; (b) under `## Deprecated`, the row whose first cell starts `the \`gemini\` agent` has a third cell with `antigravity` and `2.13.0` and without `planned`; (c) the first fenced block after `## Virtual Environments` has a line with `antigravity/`. Mutations: delete the agent row; restore the old Deprecated cell | real file |
| 4 | Brief: the guide matches the behaviour, and every new key is in it. §119 already proves `configuration.md` has every key. This check proves the agents guide section exists and names what it must | §283(4): the agents.md slice from the heading starting `## Running Antigravity CLI` to the next `## `. Check: it exists and holds every config key in `$_SCHEMA_CACHE` whose name contains `ANTIGRAVITY` (at least 2 found, a vacuity guard), plus `sandy --login antigravity`, `GEMINI_API_KEY`, `SANDY_EFFORT`, `SANDY_SKIP_PERMISSIONS`, `www.gstatic.com`, `play.googleapis.com`, `Terms of Service`, `https://antigravity.google/terms` and `sandy --resume <`. Also `docs/guide/README.md`'s Agents row names Antigravity. Mutations: drop the section heading; drop `ANTIGRAVITY_MODEL` from it. **The verifier still reads the section against the code (brief); this check only ratchets that nothing is dropped** | real files, schema from the real sandy |
| 5 | Brief: the harness refuses inside a sandy sandbox (the whole file) | §283(5): a stub dir holding `docker`, `sandy`, `curl`, `tmux` and `git`, each `printf '%s\n' "$0 $*" >> "$D/calls.log"; exit 0`. Run, for each of `SANDY_LAUNCH_ID=t` and `SANDY_SANDBOX_NAME=t`: `env -i PATH="$D/bin:/usr/bin:/bin" HOME="$D/home" TMPDIR="$D/tmp" <var> SANDY="$D/bin/sandy" "$BASH" test/acceptance-antigravity.sh </dev/null`. Check: rc 2, stderr has `Refusing`, and `calls.log` does not exist. Mutations: delete the guard; move it below the `command -v docker` probe (with the probe changed to call `docker version`). In this sandbox the marker file also triggers, so the env case is proved on CI and the marker case by (6) | real harness file, stub tools |
| 6 | Brief: the refusal itself (each trigger) | §283(6): extract `# BEGIN acc-agy guard` … `# END acc-agy guard` with `awk` and replace `/etc/sandy-session.json` in the extracted text with `$D/marker`. Run each case with `env -i PATH=… "$BASH" -c "$guard; exit 0"`: (a) marker present → rc 2; (b) no marker, `SANDY_LAUNCH_ID=t` → 2; (c) no marker, `SANDY_SANDBOX_NAME=t` → 2; (d) no marker, neither variable → 0 (the vacuity guard, which proves the extraction ran). Also (e): the extracted block names `/etc/sandy-session.json` exactly once before substitution. Mutations: drop each of the three tests in a copy | extracted real block |
| 7 | Brief: exits non-zero on any failed check (and, added, on a run with no check) | §283(7): extract the `acc-agy tally` and `acc-agy result` blocks, and run each case under `set -uo pipefail` with `"$BASH" -c`: (a) `ck t true; ck t false` → rc ≠ 0 and output has `RESULT: 1 passed, 1 failed`; (b) `ck t true; ck t true; note x` → rc 0 and `RESULT: 2 passed, 0 failed`; (c) nothing → rc ≠ 0; (d) `skip_phase K "x"; ck t true` → rc 0 and the RESULT line ends ` (skipped: K)`; (e) `python3 test/result_checks.py acceptance <rc>` on each case's output agrees: (a) and (c) rejected, (b) and (d) accepted. Mutations: drop `[ "$PASS" -gt 0 ]` (c fails); make `note` count a pass (b's count changes) | extracted real blocks, real result_checks.py |
| 8 | Brief: an entry in the integration runner | §283(8): (a) `python3 test/result_checks.py selection test/run-integration-tests.sh 27 ''` exits 0; (b) the slice from `section "27.` to `fi  # section 27` names `acceptance-antigravity.sh`, `HAS_GEMINI_API_KEY`, `SANDY="$SANDY_SCRIPT"` and `result_checks.py" acceptance`, and has a `skip "antigravity acceptance (no GEMINI_API_KEY)"`. §152(2) and (3) and §105(w) cover the wrapper's guard, the RESULT line and the isolation without edits. Mutation: rename the section to 28 (a fails) | real files |
| 9 | Added: the harness parses and is linted | §283(9): `"$BASH" -n test/acceptance-antigravity.sh`. §89 already lints it (it is in `lint-bash32.sh --list`) | real file |
| 10 | Added: `--resume` no longer promises an agy picker | §283(10): `bash "$SANDY_SCRIPT" --help`, then the `--resume` entry and its continuation line contain `conversation id`, and the `$_SCHEMA_CACHE` `--resume` description contains `conversation id`; neither contains `antigravity's`. Mutation: restore the old help line | real sandy output |
| — | Brief: the harness checks (image and version, headless answer, no-credential exit 6, first launch reaches the prompt, persistence, strict-egress hosts) | **Not runnable here.** The verifier reads the harness against section 4. The operator runs it (section 7, "Host action") | real, on the operator's host only |
| — | Brief: unverified here, the exact command given | The step's report repeats section 7's host-action command | — |

**§283's own fakes:** the recording stub dir (5), the seeded fake OAuth file (2) and
the extraction scripts (6, 7). All are made in the section's `mktemp -d` and removed
at its end. Nothing is shared with another section. `_fx_a6` and `_fx_schema` are
the existing fixtures.

## 7. Verification

In this sandbox (one suite at a time):

```sh
bash test/run-tests.sh --only host --sections '283,253,282,105,152,119,138,91,89'
test/regen-config-docs.sh --check && test/regen-template.sh --check && test/regen-doctor.sh --check
bash test/lint-bash32.sh
bash -n test/acceptance-antigravity.sh
python3 test/result_checks.py selection test/run-integration-tests.sh 27 ''
bash test/run-tests.sh --host-only      # the gate, once, at the end
```

Read, do not run: `test/acceptance-antigravity.sh` against section 4. In particular:
- the guard is the first statement;
- no `GEMINI_API_KEY` in any argv;
- no `HOME=` assignment;
- every `sandy` call is under `result_checks.py timeout` (except `--login`);
- the cleanup trap stops every workspace;
- the result block is last.

Also read the guide section against SPEC §4, §5, §8, §9, §11, §12 and E.13b (item
by item, section 4's list).

**Mutations (on a scratch copy, never this checkout).** Make the copy with
`git ls-files | grep -v -e '^research/' -e '^images/' | tar -cf - -T - | tar -xf - -C "$S"`,
then run `bash "$S/test/run-tests.sh" --only host --sections 283` (and 253 where
named):

| Mutation | Expected failure |
|---|---|
| restore sandy:27293's "Antigravity CLI, planned for 3.0.0, replaces it" | §283(1), §283(2), §253(1) |
| restore sandy:26590's "Antigravity CLI support is planned for sandy 3.0.0." | §283(1), §283(2) |
| restore agents.md's two-line "support is planned\n> for sandy 3.0.0" | §283(1) (proves the line join) |
| restore configuration.md's "not yet seeded" sentence | §283(1) |
| remove README's Antigravity agent row | §283(3a) |
| drop `ANTIGRAVITY_MODEL` from the guide section | §283(4) |
| delete the harness's guard block | §283(5) (rc not 2 and stub called; on Linux CI, and here because the stub `docker` is then reached) |
| change `-n "${SANDY_SANDBOX_NAME:-}"` to `-z` in the guard | §283(6c), (6d) |
| remove `&& [ "$PASS" -gt 0 ]` from the result block | §283(7c), (7e) |
| rename integration section 27 to 28 | §283(8a) |
| restore the old `--resume` help line | §283(10) |

**Host action (the operator, on a Docker host, before promoting `build`; D13):**

```sh
git fetch origin build && git switch --detach FETCH_HEAD     # or the step-12 branch head
GEMINI_API_KEY=… ACC_AGY_LOGIN=1 ACC_AGY_REBUILD=1 bash test/acceptance-antigravity.sh
# add ACC_AGY_ADC=1 if gcloud ADC is set up on the host
```

On macOS use Homebrew bash 5 (`bash --version` reports 5.x). Report the RESULT line,
every FAIL, and every NOTE from phases K3, K4, O2 and O5 (the hosts). An uncovered
host is section 5's M13 data change. A `FAIL` on K2(b) (`~/.config` not writable)
is step 07's known remedy, which becomes a follow-up.

## 8. Deviations

- **"`agy --version` matches the pin":** sandy pins nothing. The operator decided on
  2026-12-09 (step 06) that the image follows Google's manifest. B3 compares
  against the manifest's version at build time and the in-image `.version`.
- **"A first interactive launch reaches the prompt":** proved with a fresh
  workspace's `--start`. It is a non-headless launch that writes the same seeds as
  a terminal launch (SPEC §4), and it is the case with nobody to answer a screen.
  The pane capture is read independently of sandy's readiness verdict. A
  pty-driven foreground launch is not in the harness.
- **Beyond the brief, small:**
  - the `--resume` text fix in `--help`, `cli_flags`, SPEC and the configuration
    guide (agy has no picker; measured);
  - the stale `configuration.md` "not yet seeded" sentence;
  - README's layout tree and persisting-logins sentence (step 07's handoff);
  - `daemon.md` (step 08's handoff);
  - the DESIGN-NOTES and TESTING_PLAN entries;
  - the harness's step 07 / 08 / 09 carry-over checks: the `~/.config` write test,
    the `$HOME` census, the invalid-key premise, the NOTE, and the bypass write;
  - the "no credential phase ran" failure;
  - integration section 27's credential gate.
- **The brief's README `## Deprecated` edit** against D5 (Q2).
- **§253's constant** (Q1).
- **A deny line fails K3, K4, O2 and O5**, where the brief asks only that the hosts
  be printed. A denial under strict is a gap in the allowlist for this agent, and
  the operator should see a red result.

## 9. Out of scope

- **Changing `sandy --resume` for antigravity.** For example, refusing a bare
  `--resume` with a message, or mapping it to something. That is a behaviour change
  for a later issue, which the operator may open. This step only makes the text
  true.
- The `~/.config` ownership fix (step 07) and forwarding `GOOGLE_CLOUD_PROJECT` for
  ADC (step 08). Both are follow-ups if the host run shows they are needed.
- `--accounts` support for antigravity.
- Combos with real tmux. Step 11's host action covers them:
  `SANDY_TEST_COMBOS="claude,antigravity antigravity,codex,claude claude,codex,grok,antigravity" bash test/acceptance-pane-topology.sh`.
- Any workflow edit (Q4 is a patch file for the operator).
- Gemini CLI's removal (#613), the deprecation's schedule, and `all`'s removal.
- Changing Antigravity's `experimental` stability.

## Operator answers (2026-12-10)

- **Q1 = A.** Change only the `_S253_DEP` constant in §253 to the new substring
  (`is deprecated and will be removed in sandy 3.0.0; Antigravity CLI (SANDY_AGENT=antigravity), available since sandy 2.13.0, replaces it`).
  No other §253 change. Approved existing-test edit.
- **Q2 = A.** Edit only the `gemini` row's *use instead* cell in README `## Deprecated`,
  as a narrow, recorded exception to D5. No row added or removed, no *since* cell
  changed. D5's wording is not edited.
- **Q3 = A.** If M13 (or the operator's first harness run) shows a host not covered by
  strict, apply the section 5 data change, including exactly two §282 edits: add the
  host to (3d)'s list, and extend `_S282_LINE` with `, <host> (antigravity)`. No other
  §282 edit is approved. M13 has not been recorded yet: implement without it.
- **Q4 = A.** Write `steps/12-agy-guide-acceptance.ci-weekday-skip.patch` (git-diff
  format, `.github/workflows/integration.yml`: `'19,20,21'` → `'19,20,21,27'` at the
  weekday `SANDY_INTEG_SKIP` expression and in the `skip` input description). The
  step never edits `.github/`; the operator applies the patch.
- No other existing-test edit is approved; if one is needed, stop and report it.

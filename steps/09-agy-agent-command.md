# Step 09: Antigravity: the agent command (interactive, headless, model, effort, permissions) (#611)

Part of #611 and #610. Nothing here closes an issue (PLAN.md, "Which step closes
which issue": steps 06 to 11 say `Part of`). Suggested commit subject:

    step 09: Antigravity: the agent command (interactive, headless, model, effort, permissions) (#611)

The body ends `Part of #611.` and `Part of #610.` and carries no closing keyword.

**Revised 2026-12-09 after the operator's answers** (at the end of this file).

**Step 06's "not complete yet" refusal is removed outright.** Every launch shape
now runs antigravity: terminal, headless, `--start`, `--provision`, non-terminal
interactive, and combos. The exception is a combo that also names `gemini`, which
step 07's refusal still stops.

**One invariant is relaxed, on `build` only.** The operator accepted that an
unattended antigravity session may sit on agy's first-run screens until step 10
seeds them. That relaxes CLAUDE.md's "a daemon session must never come up inert"
on `build` only. No release carries it, because 2.13.0 ships after steps 05 to 12.
Section 10 gives what step 10 must do to restore it.

Apart from that operator-accepted relaxation, the step changes no row of the
PLAN.md Decisions table, no compatibility rule and no record under `decisions/`.
`SANDY_VERSION` is not touched (D5).

`schema_version` stays `4`. All the schema changes are additive:

- one new passive key, `ANTIGRAVITY_MODEL`;
- longer descriptions for three existing keys and two `cli_flags`;
- one new key in `--print-state`'s `agent_args_files` object.

`SANDY_SANDBOX_MIN_COMPAT` stays `2.0.0`.

## Before implementing: existing-test edits

### Approved by the operator, or pre-approved by the orchestrator

**A. The step's own consequences** (operator answer 1; §106(9e) was pre-approved by
step 08's orchestrator):

| Test | Change |
|---|---|
| §106(9e) | Count 7 → 8. The title reads "all 7 dispatch arms (8 calls …)". |
| §106(13a) | `want` gains `"antigravity": False`. |
| §279(15c) | `_S279_BA` also extracts `_sandy_translate_args` and `_sandy_wrap_cmd_exit_pause`. The check asserts the non-login pane starts `agy ` and holds no `Sign in to Antigravity`. |
| §277(20a), (20b) and §277's title | See table B. With the block gone, these are part of the removal edits. |
| §279(16a) | See table B. |

**B. Edits that follow from removing step 06's block.** These are pre-approved by
the orchestrator. They were found with
`grep -n "antigravity incomplete\|not complete\|sandy-launchable\|_S278_L\|_S279_L\|_S278_INC\|_S277_NEEDLE\|_s277_refused" test/run-tests.sh`.
None loosens what a test proves about steps 07 and 08.

| Test (line at `b1cf6a6`) | Change | Why it does not loosen steps 07–08 |
|---|---|---|
| §278 setup (~38954–38972): `_S278_L` built by `sed` deleting the block, and `_s278_launch` running the copy | `_S278_L="$SANDY_SCRIPT"`. The `sed` line goes, and the comments at ~38954 and ~38962 say the launches use the real `sandy`. `_s278_launch` keeps its ADC fixture. | The copy was defined as the real `sandy` minus exactly the block, and §278(0a) proved that. With no block, the two are byte-identical. Every launch in §278 therefore exercises the same code, now the shipped file instead of a derivative. |
| §278(0a) and `_s278_copy_ok` (~39045–39058) | Replaced by **§278(0a)**: "the real `sandy` holds neither `# BEGIN antigravity incomplete`, `# END antigravity incomplete` nor `not complete in this sandy yet`, so §278's launches reach `docker run` (mutation: re-add the block → this fails and every launch below refuses)". `_s278_copy_ok` is deleted, and its name is dropped from the `unset -f` line. | (0a) only guarded the copy's construction, and there is no copy now. The new (0a) asserts the property the copy stood in for. Nothing about the home layout (§278(1)–(9)) was ever proved by (0a). |
| §278 `_s278_refused` (~39003): `! grep -qF "$_S278_INC"` ("the not-complete-yet refusal fired instead") | Unchanged. It stays a negative assertion that is now always true. `_S278_INC` stays defined. | It is not weakened: (4a–4g), (5a) and (5b) still require step 07's combo needles, no build or run, and no sandbox. |
| §278(6b) and `_s278_ca_ok` (~39220–39226): `claude,antigravity` must get the not-complete refusal | (6b) launches `n-ca` with `_s278_launch` (ADC fixture; now the real `sandy`) instead of `_a6_launch`. It asserts rc 0, an agent run, `-v $SB/antigravity/gemini:/home/sandy/.gemini` on the argv, and step 07's combo needle **absent**. The title becomes "claude,antigravity is not refused by the gemini rule: it runs with antigravity's home mounted". | (6)'s purpose is that step 07's refusal does not over-reach. A combo that now **runs** proves that more strongly than a different refusal masking it did. (6a) is unchanged. |
| §277(20a) to (20f) and `_s277_refused` (~38853–38911), plus §277's title | `_s277_refused` becomes `_s277_credrefused`. It requires the expected rc, `sandy --login antigravity` in the output, the old needle **absent**, and no agent run. Each case keeps its launch: (20a) env `-p`, (20b) `--agent -p`, (20c) `claude,antigravity -p`, (20d) non-terminal interactive, (20e) supervisor plus `.fatal`, (20f) the `--start` client, rc 6. The "no Dockerfile, no image, no sandbox" lines are dropped. Each title names step 08's credential refusal. §277's title: "… every launch naming it refuses until the agent is complete" becomes "… a launch with no Antigravity credential that nobody can answer is refused by step 08's credential check". | The dropped lines asserted step 06's ordering, before any Dockerfile, which no longer exists. What remains is step 08's property: no credential, unattended → refused, `.fatal`, exit 6. That is now proved on the real `sandy` (§279(6) proves it on the copy). |
| §279 setup (~39433–39438): `_S279_L` copy, `chmod +x`, and the comment | `_S279_L="$SANDY_SCRIPT"`. The `sed` and `chmod` lines go: the tracked file is mode 100755, and the `--start` client execs `$0`. The comment says "the real sandy". `_s279_launch` and `_s279_pty` are unchanged and run it. | Same argument as for §278: the copy equalled the real `sandy` minus the block. Every §279 check (1)–(14) keeps its assertions and now runs the shipped file. |
| §279(0) and `_s279_copy_ok` (~39634–39647) | Replaced by **§279(0)**: "the real `sandy` holds neither marker nor the needle (mutation: re-add the block → this fails and the launches below refuse)". `_s279_copy_ok` is deleted and dropped from `unset -f`. | Same as §278(0a). |
| §279(16a) (~39994–39997) | `v16a` (`SANDY_AGENT=antigravity GEMINI_API_KEY=… -p fixture`, real `sandy`) asserts rc 0, an agent run, `-e SANDY_AGENT=antigravity`, and the needle absent. Title: "the real sandy now starts a headless antigravity run with a key". | It used to prove that step 06's block was in force. It now proves the real path through step 08's `api_key` selection reaches `docker run`, which is (1)–(4)'s property on the shipped file. |
| §279(16b) (~39998–40000) | `v16b` (`SANDY_LOGIN_AGENT=antigravity -- --agent antigravity`, non-terminal) asserts rc 0, an agent run, `-e SANDY_LOGIN_AGENT=antigravity` on the argv, and the needle absent. Title: "… and the login session runs on the real sandy". | Step 08 made a login session never refused for a missing credential (§279(14c), on the copy). This proves it on the real file. The (16) header comment changes from "step 06's refusal stays until step 09" to "the real sandy runs what the copy ran". |

### Not edited, checked

None of these changes:

- **§201.** It counts RUN lines that mention `/opt/<x>/.version`. The new RUN must not
  contain that string.
- **§277(1)–(19) and (21)–(24).** The install block is byte-unchanged, and the new RUN
  comes after the block's last line.
- **§278 home and combo-refusal checks.** (1)–(5) and (7)–(9) run step 07's `gemini`
  refusal, which sits before where the block was.
- **§208, §167, §184, §106(1)–(12) and §209(19).**

No new question: every existing-test edit in this plan is in table A or table B.

### Choices (all accepted by the operator, answer 3)

1. **The flag check runs in both Dockerfiles, `sandy-full` included** (§4).
2. **`SANDY_MODEL` is never a fallback for agy.** When antigravity runs without
   claude, `SANDY_MODEL` is set and `ANTIGRAVITY_MODEL` is not, sandy prints one
   info line.
3. **`ANTIGRAVITY_MODEL` may not start with `-`.** The launch refuses such a value
   with `.fatal`, the builder omits it with a warning, and the schema pattern is
   `^[^-]`.
4. **The user's `--model`, `--effort` or `--dangerously-skip-permissions` wins over
   sandy's**, with a stderr note for the model and the effort.

Also kept from the first version, and not questioned: `--resume` is passed to agy
verbatim. Any user conversation flag suppresses sandy's auto `--continue`.

## 1. Outcome

**The agent command.** `build_antigravity_cmd` builds agy's real command line:

- **Interactive:** a terminal pane, a `--start` daemon pane or a combo pane.
  - `agy`, then `--dangerously-skip-permissions` while `SANDY_SKIP_PERMISSIONS=true`,
    then `--model <ANTIGRAVITY_MODEL>`, then `--effort <level>` from `SANDY_EFFORT`.
  - Then `--continue`, when this sandbox already holds an agy conversation and
    neither `--new` nor a user conversation flag was given.
  - Then every user and agent-args token.
  - The usual exit pause wraps it, and an `agent_wrapper` applies.
- **Headless:** `-p PROMPT`.
  - The same flags and the prompt intact, with no `--continue`.
  - A trailer keeps agy's exit code. It adds one stderr `NOTE` when agy exits 0
    without the permission bypass, and a one-line hint when agy exits 3.
- **Quoting.** Every interpolated value is `printf %q`-quoted at the sink.

**Per-agent args and wrappers.** `SANDY_AGENT_ARGS_ANTIGRAVITY` and
`SANDY_AGENT_WRAPPER_ANTIGRAVITY` exist end to end. `_sandy_translate_args
antigravity` passes every token through; today it drops them all.

**Model and effort.** `ANTIGRAVITY_MODEL` is a new passive key. `SANDY_EFFORT`
now applies to antigravity.

**Step 06's block is deleted, markers and message included.** Every launch that
names antigravity, except the `gemini` combo, now proceeds to steps 07 and 08 and
to `docker run`:

- **Unattended launches.** `--start`, `--provision` and non-terminal interactive
  launches proceed when a credential exists. Without one, they are refused by step
  08's `_sandy_refuse_no_credential` as before.
- **Combos.** A combo with antigravity builds and runs `sandy-full`. Its
  antigravity pane gets the agy command, its pane identity, and step 08's
  credential.

**The image build.** `Dockerfile.antigravity` and `Dockerfile.full` fail the build
when the installed agy does not list a flag sandy relies on.

**The banner.** The single-agent banner says `Launching Antigravity CLI sandbox...`.

**Docs and generated files move with the code:**

- SPEC and SPEC_INTROSPECTION;
- `docs/guide/configuration.md`;
- `--help` and `cli_flags`;
- the regenerated tier lists and tables;
- `templates/user-setup.sh.tmpl`.

`user-setup.sh` and both Dockerfiles change, so every agent image rebuilds once.

## 2. Findings

### What was checked, and how

- **The code at `b1cf6a6`, read directly.**
  - **`build_antigravity_cmd`** (~16826) holds only step 08's login branch and an
    error placeholder.
  - **`_sandy_build_agent_cmd`** (~16847) has no `SANDY_AGENT_ARGS_ANTIGRAVITY` or
    `SANDY_AGENT_WRAPPER_ANTIGRAVITY` arm, and dispatches antigravity unguarded.
  - **`_sandy_translate_args`** (~16081) has no `antigravity` arm and no default,
    so it drops every user token for antigravity today (the #490 class).
  - **Host-side lists of six agents:**
    - the per-agent args block (~24772–24857);
    - the wrappers block (~24881–24936);
    - `RUN_FLAGS` forwarding (~28351–28365);
    - the stale-image wrapper refusal (~29568);
    - `--print-state`'s `agent_args_files` loop (~8261).
  - **The `SANDY_EFFORT` block** (~28196–28228) clears the value for an
    antigravity-only launch.
  - **The banner** (~29500) falls through to "Claude Code".
- **Step 06's block** (~20422–20429) is the only code holding the markers and the
  needle. Nothing else in `sandy` refers to it.
- **Container side, every pane goes through `_sandy_build_agent_cmd`:**
  - headless: `exec bash -c "$AGENT_CMD"` (~17335);
  - the daemon single-agent pane (~17336, `SANDY_DAEMON=1`);
  - the foreground pane;
  - each multi-agent pane (~17417–17447), tagged with `@sandy_pane_agent`.

  So the builder is the one place the agy command is made, for every shape.
- **The A6 docker stub** records a supervisor's detached `run -d` and then SIGTERMs
  the caller when `A6_TERM_ON_DETACH=1` (fixture comment ~448). That is how §228
  drives a `--start` supervisor to `docker run` without a daemon. This step's
  `--start` checks use it.
- **agy 1.5.26's flags**, from the D13 spike (Q3, Q6) and the orchestrator's
  measured list:
  - `--model`, `--effort` (low|medium|high|xhigh|max), `--mode`,
    `--dangerously-skip-permissions`;
  - `-p/--print/--prompt`, `--output-format`, `--print-timeout`, `--settings`,
    `--add-dir`;
  - `-c/--continue`, `-r/--conversation/--resume`.

  `agy -p` prints with stdout not a terminal and exits 0. Exit 3 means an API or
  model error, and exit 1 an auth failure. `agy --help` ran in the spike's
  container before any sign-in (`antigravity-spike.sh` line 115).
- **Conversations** are `~/.gemini/antigravity-cli/conversations/<uuid>.db`
  (spike home listing).
- **#611's quiet denial** (exit 0) comes from the 2026-11-20 research run, not the
  spike.
- **This machine has no agy binary and no network.** The help-text fixture in §280
  is built from the flag list above, so it is a fake.

### Could not be checked here (carried to step 10's rig or step 12's harness)

- **agy's real `--help` text**, and whether `agy --help` exits promptly at image
  build.
- **`--continue` behaviour:**
  - after a `-p` conversation;
  - with no matching conversation;
  - bare `--resume`.
- **How agy handles flags:** whether it rejects unknown flags, and what it does with
  repeated ones.
- **Screens and persistence:**
  - whether the bypass flag shows a TUI confirmation screen;
  - whether the bypass persists across launches;
  - whether `-p` in a never-onboarded home shows anything;
  - whether the quiet denial happens under the bypass.
- **What an unattended antigravity session does at its first-run screens on
  `build`.** The spike saw sign-in, then a colour choice. The session is expected
  to sit there. That is the accepted relaxation, and step 10 must measure and close
  it.
- **macOS:** unverified like every step. The host code here is bash, `grep -E`,
  `awk` and the python pty driver.

### Dead ends to avoid

- **Putting the flag check inside the download RUN or the version RUN.** §277
  executes the download RUN with a version-only stub. §201 runs every RUN
  mentioning `/opt/<x>/.version` with a stub printing `1.2.3`. So use a **new RUN
  after the version RUN**, with no `/opt/antigravity/.version` text anywhere in it.
  Use `agy --version` in its message.
- **`grep … | head` or `printf … | grep -q` on the help text.** Write the help to a
  `mktemp` file and grep the file.
- **A substring match.** Match whole tokens:
  `(^|[^A-Za-z0-9-])FLAG([^A-Za-z0-9-]|$)`.
- **Reading `_sandy_is_headless` inside the builder.** Scan its own `"$@"`.
- **Anything sandy prints on stdout in headless mode.**
- **A `SANDY_*` name for the flag constant.** §274 inspects those names.
- **New helper functions called by the builder.** §279(15) extracts named
  functions only, so keep the probe and the scan inline.
- **An apostrophe inside a single-quoted literal** in the builder's output. Use
  `$(printf %q "$msg")`.
- **Forgetting that `_a6_launch` does not unset `ANTIGRAVITY_*`.** §280 runs
  `unset ANTIGRAVITY_MODEL` at its top.
- **Leaving a stale copy helper.** After the removal, a `sed` that deletes nothing
  would still "work". That is why §278(0a) and §279(0) become checks that the real
  file holds no block, not that a copy equals it.

## 3. Files

| File | Change |
|---|---|
| `sandy` | (a) `# BEGIN agy required flags` / `# END agy required flags` after `# END agy release source`, holding `_SANDY_AGY_REQUIRED_FLAGS`. (b) The flag-check `RUN` in `generate_dockerfile_antigravity` and `generate_dockerfile_full`, right after the agy version RUN, identical text. (c) `build_antigravity_cmd` rewritten, with the login branch kept first and unchanged. (d) An `antigravity)` arm in `_sandy_translate_args`. (e) `_sandy_build_agent_cmd`: arms in both lookups, the guarded dispatch, "7-arm". (f) **Delete step 06's block**, from `# BEGIN antigravity incomplete` to `# END antigravity incomplete` inclusive. (g) `ANTIGRAVITY_MODEL` in `SANDY_PASSIVE_KEYS` and in the metadata, before `SANDY_ANTIGRAVITY_AUTH`. (h) Metadata descriptions extended: `SANDY_EFFORT`, `SANDY_SKIP_PERMISSIONS`, `SANDY_AGENT_ARGS`. (i) `ANTIGRAVITY_MODEL` validation. (j) The `SANDY_EFFORT` block's condition and message. (k) Forwarding of `ANTIGRAVITY_MODEL`, and the `SANDY_MODEL` info line. (l) Per-agent args: init, arm, the always-on `-e`. (m) Wrappers: init, arm, the always-on `-e`, the stale-image test. (n) The `agent_args_files` loop. (o) The banner arm. (p) `--help` entries: `SANDY_AGENT` ("antigravity (2.13.0, experimental; never with gemini)"; the "not launchable yet" text goes), `--agent` (same), `SANDY_EFFORT`, `SANDY_SKIP_PERMISSIONS`, `--new`, `--resume`, and a new `ANTIGRAVITY_MODEL`. (q) `cli_flags` `--new` and `--resume`. |
| `templates/user-setup.sh.tmpl` | Regenerate: `test/regen-template.sh`. |
| `CLAUDE.md` (the AUTOGEN passive list only), and the `SPECIFICATION.md` key tables | Regenerate: `test/regen-config-docs.sh`. |
| `SPECIFICATION.md` (by hand) | **Line 18, the Supported Agents row:** drop the refusal text; say what runs, and that first-run screens are not yet seeded for unattended sessions (#611, in progress). **Line 78, the `--agent` row:** drop "only `--build-only` accepts it". **Line 138, Argument Forwarding:** antigravity forwards everything, and `--resume` reaches agy verbatim. **§4 (~528):** the "Not launchable yet" bullet goes. **§11 (~1310):** the step 09 sentence goes. **§12, a new subsection "Antigravity command (2.13.0, #611)"**, replacing ~1447: the forms, the headless trailer and NOTE, the continue probe, duplicates, effort, and the first-run caveat. **Multi-Agent Mode (~1341):** antigravity may join a combo except with gemini. **§5 Phase 2 (alt) Antigravity image:** add the flag-check step. **§17:** a missing flag is a failed build, and the image is kept. **Appendices:** A.2c and the full Dockerfile get the new RUN; B.10 gets an antigravity column (identity, unset passes nothing); E.11e reads "all seven"; E.13b (~3652) says the login session runs; E.16 adds `ANTIGRAVITY_MODEL=<model>  # if set`, `SANDY_AGENT_ARGS_ANTIGRAVITY` and `SANDY_AGENT_WRAPPER_ANTIGRAVITY`. **~3398:** "those five env vars" → "each agent's". |
| `SPEC_INTROSPECTION.md` | **The 2.13.0 entry (~1129):** `ANTIGRAVITY_MODEL`; the extended descriptions; `agent_args_files` gains `antigravity`; "The agent is not launchable yet" → the agent launches, experimental. **~337 and ~658:** `antigravity` added to `agent_args_files`. |
| `docs/guide/configuration.md` | A new `ANTIGRAVITY_MODEL` row (§119). Update the `SANDY_AGENT`, `SANDY_EFFORT`, `SANDY_SKIP_PERMISSIONS`, `SANDY_ANTIGRAVITY_AUTH` ("the agent is not launchable yet" goes) and `SANDY_AGENT_ARGS` rows. |
| `test/run-tests.sh` | The new **§280**, and the edits in tables A and B. |

`docs/guide/agents.md`, `daemon.md` and README are step 12's (PLAN.md).

## 4. Interfaces

### `_SANDY_AGY_REQUIRED_FLAGS`

```bash
# BEGIN agy required flags
# The agy options sandy's agent command relies on (build_antigravity_cmd, #611).
# agy follows Google's manifest (no pin), so every image build checks that the
# installed agy still lists each of them (the RUN after the agy install) and
# fails, naming the missing ones, rather than start an agy that would reject or
# ignore them. Assigned unconditionally.
_SANDY_AGY_REQUIRED_FLAGS="-p --model --effort --dangerously-skip-permissions --continue"
# END agy required flags
```

### The flag-check RUN, as it must read in the generated Dockerfile

The text is identical in both files. The anchor comment starts
`# agy flags sandy relies on`.

```dockerfile
# agy flags sandy relies on (#611): agy follows Google's manifest, so a release
# that drops or renames one fails this build; the image in use is kept.
RUN _h="$(mktemp)"; agy --help > "$_h" 2>&1 || true; _miss=""; \
    for _f in -p --model --effort --dangerously-skip-permissions --continue; do \
        grep -Eq -- "(^|[^A-Za-z0-9-])$_f([^A-Za-z0-9-]|\$)" "$_h" || _miss="$_miss $_f"; \
    done; \
    if [ ! -s "$_h" ] || [ -n "$_miss" ]; then \
        echo "sandy: Antigravity CLI $(agy --version 2>/dev/null) does not list the flags sandy passes to it:${_miss:- (agy --help printed nothing)}. Not using this release; it needs a sandy update (#611)." >&2; rm -f "$_h"; exit 1; \
    fi; rm -f "$_h"
```

The flag list is `${_SANDY_AGY_REQUIRED_FLAGS}`, expanded at generation time.
§280(16) executes the generated line under `sh -c`.

### `build_antigravity_cmd "$@"` (container side)

1. **Login.** `SANDY_LOGIN_AGENT=antigravity` returns step 08's sign-in pane,
   byte-unchanged.
2. **Scan `"$@"`:**
   - `-p|--print|--prompt` → headless;
   - `--model|--model=*` → user model;
   - `--effort|--effort=*` → user effort;
   - `--dangerously-skip-permissions` → user bypass;
   - `-c|--continue|-r|--resume|--resume=*|--conversation|--conversation=*` → no
     auto-continue.
3. **Start** with `cmd="agy"`.
4. **Bypass.** With `SANDY_SKIP_PERMISSIONS` (default `true`) `= true` and no user
   bypass, append ` --dangerously-skip-permissions`. "Bypass in force" means sandy
   or the user passed it.
5. **Model.** For a non-empty `ANTIGRAVITY_MODEL`:
   - with a user model: stderr `[sandy] ANTIGRAVITY_MODEL is not passed to agy: the agent args already carry --model.`
   - a value starting with `-`: stderr `[sandy] WARN: ANTIGRAVITY_MODEL starts with '-'; not passed to agy.`
   - otherwise: ` --model $(printf %q "$ANTIGRAVITY_MODEL")`.
6. **Effort.** `SANDY_EFFORT`:
   - `low|medium|high|xhigh|max` → ` --effort $(printf %q "$lvl")`, unless the user
     has one (then stderr `[sandy] SANDY_EFFORT is not passed to agy: the agent args already carry --effort.`);
   - empty → nothing;
   - anything else → stderr `[sandy] WARN: SANDY_EFFORT=<value> is not an effort level agy accepts (low, medium, high, xhigh, max); agy runs at its own default.`
     and no flag.
7. **Continue.** Only for an interactive run, with `SANDY_NEW_SESSION != true` and
   the scan allowing it: the first `$HOME/.gemini/antigravity-cli/conversations/*.db`
   that is a regular file and not a symlink → ` --continue`.
8. **User tokens.** `cmd+="$(_sandy_translate_args antigravity "$@")"`.
9. **Headless.** Append the trailer, print, return 0:

   ```text
   ; _sandy_agy_rc=$?
   [only when the bypass is NOT in force:]
   ; if [ "$_sandy_agy_rc" -eq 0 ]; then printf '%s\n' <%q NOTE> >&2; fi
   ; if [ "$_sandy_agy_rc" -eq 3 ]; then printf '%s\n' <%q HINT3> >&2; fi
   ; exit "$_sandy_agy_rc"
   ```

   - **NOTE:** `[sandy] NOTE: agy -p exited 0 without the permission bypass: in a one-shot run agy denies an action that needs approval without failing, so exit 0 does not mean every action ran. Check its output, or run with SANDY_SKIP_PERMISSIONS=true.`
   - **HINT3:** `[sandy] agy -p exited 3, an API or model error (for example an invalid GEMINI_API_KEY, or a model agy does not offer: check ANTIGRAVITY_MODEL); see agy's message above.`
10. **Otherwise** `_sandy_wrap_cmd_exit_pause "Antigravity CLI" "$cmd"`. The same
    form serves the foreground pane, the daemon pane (`SANDY_DAEMON=1`) and a combo
    pane.

### `_sandy_translate_args`, the new arm

```bash
antigravity)
    # agy takes sandy's surface natively: -p/--print/--prompt, -c/--continue
    # and --resume are its own flags, so every token passes through.
    out+=" $(printf '%q' "$arg")"
    ;;
```

### `_sandy_build_agent_cmd`

- `antigravity) _sandy_aa_val="${SANDY_AGENT_ARGS_ANTIGRAVITY:-}" ;;`
- `antigravity) _SANDY_AW_PATH="${SANDY_AGENT_WRAPPER_ANTIGRAVITY:-}" ;;`
- `antigravity) build_antigravity_cmd ${_sandy_aa_pre[@]+"${_sandy_aa_pre[@]}"} "${@:2}" ;;`

### Host side

- **Metadata row** (before `SANDY_ANTIGRAVITY_AUTH`):

  ```text
  ANTIGRAVITY_MODEL|string||^[^-]|2.13.0|experimental|Antigravity CLI (agy) model, passed as --model on every antigravity launch (interactive and headless). Unset: sandy passes no --model and agy uses its own choice. Quoted as one argument; may not start with '-' (a launch refuses it). SANDY_MODEL is Claude's key and is not passed to agy.
  ```

- **Validation**, after `SANDY_MODEL`'s:

  ```bash
  if _sandy_agent_has antigravity; then
      case "${ANTIGRAVITY_MODEL:-}" in
          -*) error "Invalid ANTIGRAVITY_MODEL: it starts with '-', which agy could read as a flag. Set a model name (see agy models)."
              _sandy_daemon_fatal; exit 1 ;;
      esac
  fi
  ```

- **`SANDY_EFFORT` block.** Add `|| _sandy_agent_has antigravity`. The message
  becomes `… applies to claude, codex, grok, gemini, mirror and antigravity only …`.
- **Forwarding** (the antigravity block, after the login carrier):

  ```bash
  if [ -n "${ANTIGRAVITY_MODEL:-}" ]; then
      RUN_FLAGS+=(-e "ANTIGRAVITY_MODEL=$ANTIGRAVITY_MODEL")
  elif [ -n "${SANDY_MODEL:-}" ] && ! _sandy_agent_has claude; then
      info "SANDY_MODEL is Claude Code's model key and is not passed to agy; set ANTIGRAVITY_MODEL to choose Antigravity's model."
  fi
  ```

- **Step 06's block is deleted** (~20422–20429), with no replacement. The step 07
  `gemini` + `antigravity` refusal just above it stays byte-unchanged.
- **Banner:** `antigravity) info "Launching Antigravity CLI sandbox..." ;;`
- **`--print-state`:** `agent_args_files` gains `"antigravity": <bool>`, always
  present.

## 5. Behaviour and edge cases

- **Argv order:** sandy's flags, then `--continue`, then agent args (feature →
  operator), then the command line.
- **Headless:**
  - No auto `--continue`.
  - The exit code is agy's.
  - The NOTE appears only on exit 0 with the bypass off. It is unconditional then,
    because sandy cannot tell a quiet denial from success. It says what is unknown,
    not that something was denied.
- **`--start`, the supervisor and `--provision`.**
  - With a credential, the supervisor reaches `docker run -d` with
    `-e SANDY_DAEMON=1 -e SANDY_AGENT=antigravity`. The container's daemon branch
    builds the pane through `_sandy_build_agent_cmd antigravity`, which is the
    interactive form, with `--continue` when a conversation exists.
  - Without a credential, step 08 refuses: `.fatal`, and the client exits 6.
  - **Known gap until step 10:** with a credential, a fresh sandbox's pane can sit
    on agy's first-run colour screen, and `--start` reports ready once the tmux
    session and entry window are up. This is the operator-accepted relaxation
    (§10).
- **Non-terminal interactive.**
  - With a credential, it launches.
  - Without one, step 08 refuses it.
  - A non-terminal login session runs (step 08's rule), and its pane waits on the
    sign-in. This is the same gap.
- **Combos.**
  - `antigravity` beside claude, codex, opencode or grok builds `sandy-full`, which
    already carries agy and now the flag check.
  - The antigravity pane gets `@sandy_pane_agent antigravity` from the generic pane
    code.
  - Headless combos route to the first agent, as for every agent.
  - `gemini` beside it is still refused by step 07.
  - `mirror` beside anything is still refused (mirror runs alone).
  - The step 08 credential rule for combos is unchanged: every member counts on a
    non-terminal stdin.
- **Quoting.** `ANTIGRAVITY_MODEL`, the effort, every user token, NOTE and HINT3
  reach `bash -c` through `printf %q`. A model with a space, a quote, `;`, `$(…)` or
  a newline is one argv element.
- **`--build-only`.** It is unchanged in behaviour and now has no exemption to
  carry.
- **The build check.** A failed check behaves like any failed agent build:
  - with an existing image: the image is kept, with a warning and the 30-minute
    backoff;
  - on a first build: the launch fails.
- **`SANDY_EFFORT`.** The host still errors on a value outside the enum. The
  builder's warning is the in-container guard. The marker's `effort` records the
  level for antigravity-only launches.
- **Security invariants:**
  - quote at the sink: kept;
  - a repo may tighten, never loosen: kept, because `ANTIGRAVITY_MODEL` cannot carry
    a flag and `SANDY_AGENT_ARGS` stays privileged;
  - fail loudly: kept;
  - one credential: unchanged (step 08);
  - daemon never inert: **relaxed on `build` for antigravity until step 10**, by
    operator decision.

## 6. Tests

**New section: §280.** Its title:

> §280: antigravity's agent command: interactive agy carries --dangerously-skip-permissions (SANDY_SKIP_PERMISSIONS), --model (ANTIGRAVITY_MODEL, quoted, never a leading '-'), --effort (SANDY_EFFORT) and --continue when the sandbox holds a conversation (not for --new, headless or a user conversation flag); -p runs one-shot with the prompt intact and keeps agy's exit code, adding a stderr NOTE when it exits 0 without the bypass; user and agent-args tokens all pass, after sandy's; sandy's own value yields to the user's with a note; the image build fails when agy no longer lists a flag sandy uses; step 06's refusal is gone, so terminal, headless, non-terminal, --start and combo launches with a credential reach docker run (#611)

### Setup

- **Fixtures.** `_fx_a6` and `_fx_schema` first, then `unset ANTIGRAVITY_MODEL`.
- **The stub agy** writes each argv element as `[elem]` on its own line to
  `$D/argv`, prints `OUT:stdout`, and exits `${AGY_STUB_RC:-0}`.
- **The builder.** The functions come from `templates/user-setup.sh.tmpl`:
  `_sandy_translate_args`, `_sandy_wrap_cmd_exit_pause`, `build_antigravity_cmd`
  and `_sandy_build_agent_cmd`.
  - The runner evaluates them under `env -i` and `set -euo pipefail`, then runs
    `bash -c "$(build_antigravity_cmd …)"`.
  - It captures stdout, stderr and rc.
  - Every check first confirms its probe ran.
- **Real launches** use the real `sandy` behind the A6 stubs (`_a6_bg`/`_a6_join`,
  `A6_NET=1`).
  - Each antigravity case's `$HOME` holds the `{}` ADC file, so step 08 selects ADC.
  - `--start` cases use `SANDY_DAEMON_SUPERVISOR=1 SANDY_DAEMON_LOG=… A6_TERM_ON_DETACH=1 -- --start --workspace …`,
    as §228's `_s228_sup` does.
- **The pty driver** is a section-local copy of §279's.

**Fakes:**

- the stub agy;
- the A6 docker and tmux stubs;
- the fixture help texts;
- the pty standing in for a user's terminal.

**Real agy is never run.**

### Checks

| # | Criterion (B = brief, A = added, O = operator) | Check | Proof |
|---|---|---|---|
| 1 | B: interactive → TUI form | Default env, no args, no conversation: argv exactly `[--dangerously-skip-permissions]`. The pane string starts `agy ` and ends with the exit pause. The same output with `SANDY_DAEMON=1` (the daemon pane takes the same form, no trailer). | real builder, fake agy |
| 2 | B: permissions mapping | `SANDY_SKIP_PERMISSIONS=false`: argv empty. User `--dangerously-skip-permissions`: it appears exactly once. | real builder, fake agy |
| 3 | B: quoting (§128) | `ANTIGRAVITY_MODEL` = `m1`; `a b'c"d`; `x;touch $D/PWNED;x`; `$(touch $D/PWNED)`; a value with a newline. Each is one argv element, byte-equal, and `PWNED` is never created. A user arg `"a b"` is one element too. | real builder, fake agy |
| 4 | B: effort; an unaccepted value is warned, not passed | Each of the five levels maps to the same `--effort` value. Unset gives none. `SANDY_EFFORT=ultra` gives none, and stderr names `ultra` and the valid list. | real builder, fake agy |
| 5 | B: `-p PROMPT` one-shot, prompt intact | A prompt with quotes, `$(x)`, a backtick and `;`, with a conversation present: argv exactly `[--dangerously-skip-permissions] [-p] [<prompt>]`, stdout `OUT:stdout`, rc 0. | real builder, fake agy |
| 6 | B: continue where a session exists; `--new` starts fresh | (a) A `x.db` file → `--continue` after sandy's flags. (b) No file → none. (c) `SANDY_NEW_SESSION=true` → none. (d) The user passes `-c`, `--continue`, `--resume`, `-r id`, `--conversation id` or `--conversation=id` → no sandy `--continue`, and the user's tokens kept. (e) A symlinked `.db` → none. | real builder, fake agy |
| 7 | B: user flags after sandy's, none dropped (#490 class) | Through `_sandy_build_agent_cmd antigravity` with `SANDY_AGENT_ARGS_ANTIGRAVITY='--add-dir /a --output-format json'`, CLI `--mystery 'x y' -c`, and `ANTIGRAVITY_MODEL=m`: argv exactly `[--dangerously-skip-permissions] [--model] [m] [--add-dir] [/a] [--output-format] [json] [--mystery] [x y] [-c]`. `SANDY_AGENT_ARGS_CODEX=--zz` never appears. | real dispatcher + builder, fake agy |
| 8 | O: the user's value wins, loudly | `ANTIGRAVITY_MODEL=m` with user `--model u`: only `[--model] [u]`, and a note naming `ANTIGRAVITY_MODEL`. `SANDY_EFFORT=high` with user `--effort=low`: only `[--effort=low]`, and a note naming `SANDY_EFFORT`. | real builder, fake agy |
| 9 | B: a quiet-denial exit 0 is not presented as success | (a) Skip false, `-p q`, rc 0: rc 0, stdout exactly `OUT:stdout`, and one stderr line starting `[sandy] NOTE: agy -p exited 0 without the permission bypass`. (b) The bypass on: no NOTE. (c) Skip false but the user passes the bypass: no NOTE. (d) Stub rc 3: rc 3, `exited 3`, no NOTE. (e) Stub rc 1 with skip false: rc 1, no NOTE, no hint. | real builder, fake agy |
| 10 | A: `agent_wrapper` | Through the dispatcher with `SANDY_AGENT_WRAPPER_ANTIGRAVITY=/opt/sandy/features/f/w`: the pane starts `/opt/sandy/features/f/w agy `. With `-p`: no wrapper. A path outside the features root is ignored. | real dispatcher |
| 11 | A: login pane unchanged | `SANDY_LOGIN_AGENT=antigravity`: `agy;` present, no `--dangerously-skip-permissions`, `Sign in to Antigravity` present. | real builder |
| 12 | A: guarded dispatch | §106(9e) at 8, plus: with every `SANDY_AGENT_ARGS_*` unset, `_sandy_build_agent_cmd antigravity x` gives argv `[--dangerously-skip-permissions] [x]`. | real dispatcher, fake agy |
| 13 | A: host per-agent args | The per-agent args block with agents=`antigravity`: (a) `SANDY_AGENT_ARGS=--x` → `SANDY_AGENT_ARGS_ANTIGRAVITY=--x`. (b) The `agent-args.antigravity` file wins, with a notice. (c) A forged env value with agents=`codex` → empty. | real host block |
| 14 | A: forwarding and validation on a real launch | (a) `SANDY_AGENT=antigravity ANTIGRAVITY_MODEL='a b' SANDY_EFFORT=high SANDY_AGENT_ARGS=--add-dir -- -p fixture`: rc 0, an agent run; `-e` pairs `ANTIGRAVITY_MODEL=a b`, `SANDY_EFFORT=high`, `SANDY_AGENT_ARGS_ANTIGRAVITY=--add-dir` and an empty but present `SANDY_AGENT_WRAPPER_ANTIGRAVITY=`; `Launching Antigravity CLI sandbox`. (b) Control: claude with `ANTIGRAVITY_MODEL=z` → no such pair. (c) `ANTIGRAVITY_MODEL=--dangerously-skip-permissions` → rc 1, `Invalid ANTIGRAVITY_MODEL`, no agent run. (d) Supervisor with the same value: rc 1 and `.fatal`. (e) `SANDY_MODEL=gm` with antigravity `-p` → the info line, no `ANTIGRAVITY_MODEL=` pair. | real sandy, fake docker |
| 15 | O: step 06's refusal is gone, so newly allowed paths run | **(a) The block is gone:** the real `sandy` holds neither marker nor `not complete in this sandy yet`. **(b) Terminal:** pty `--agent antigravity` → an agent run, `-e SANDY_AGENT=antigravity`. **(c) Login:** pty `SANDY_LOGIN_AGENT=antigravity -- --agent antigravity` → an agent run carrying `-e SANDY_LOGIN_AGENT=antigravity`. **(d) Non-terminal interactive:** `/dev/null` stdin, `-- --agent antigravity` → rc 0, an agent run (no `-p` in the container args). **(e) `--start` supervisor:** a detached `docker run` recorded, carrying `-e SANDY_DAEMON=1` and `-e SANDY_AGENT=antigravity`, with the `-v …/antigravity/gemini:/home/sandy/.gemini` mount and `-e ANTIGRAVITY_MODEL=m` (set in the case), and no `.fatal`. **(f) Combo, headless:** `SANDY_AGENT=claude,antigravity ANTHROPIC_API_KEY=… -- -p fixture` → rc 0, an agent run on image `sandy-full`, both `claude/` and `antigravity/gemini` mounted, `SANDY_AGENT=claude,antigravity`. **(g) Combo, `--start`:** `SANDY_AGENT=antigravity,codex OPENAI_API_KEY=…` → detached run, `-e SANDY_DAEMON=1`, `sandy-full`. **(h) Combo pane command:** `_sandy_build_agent_cmd antigravity` under `SANDY_AGENT=claude,antigravity` gives the same agy form as (1). **(i) Control:** `gemini,antigravity` is still refused with step 07's needle (§278(4) unchanged, so this is a pointer). | real sandy, fake docker; the pty stands in for a terminal |
| 16 | O and A: flag drift fails the build | Both Dockerfiles generated as §277 does. (a) Exactly one RUN containing `agy --help` in each, after the line holding `agy --version reports no version`, identical in both, and neither contains `/opt/antigravity/.version`. (b) Under `sh -c` with a stub whose `--help` prints the 1.5.26-shaped fixture → rc 0. (c) The help lacks `--effort` but lists `--effort-level` → rc ≠ 0, and a `sandy: ` line names `--effort`. (d) The help lacks `--dangerously-skip-permissions` and `--continue` → both named. (e) Empty help, rc 1 → fails with `printed nothing`. | real generated RUN, fake help |
| 17 | A: every flag sandy emits is checked | The `-`-prefixed elements the builder adds itself (`--dangerously-skip-permissions`, `--model`, `--effort`, `--continue`), plus `-p`, are each a word of `_SANDY_AGY_REQUIRED_FLAGS` (taken from its block). | real builder + constant |
| 18 | A: `SANDY_EFFORT` applies to antigravity | The effort block, as §167 extracts it: `antigravity` + `high` keeps `high` with no `ignored` line. Control: `opencode` still clears it. | real host block |
| 19 | A: introspection | `ANTIGRAVITY_MODEL` is a passive key: `string`, pattern `^[^-]`, since `2.13.0`, `experimental`. The `SANDY_EFFORT` and `SANDY_SKIP_PERMISSIONS` descriptions name antigravity. `--print-state` `agent_args_files.antigravity` is true with the file and false without, in both modes, with 0 bytes of stderr. | real sandy |
| 20 | A: generated files are current | `regen-config-docs.sh --check`, `regen-template.sh --check` and `regen-doctor.sh --check`. | real scripts |

**Other sections:**

- §119 covers the configuration row.
- §89 covers portability.
- The tables A and B edits keep §106, §277, §278 and §279 green on the real file.

## 7. Verification

The verifier runs:

```sh
bash test/run-tests.sh --only host --sections 280,279,278,277,228,208,201,167,128,119,106,91,89
test/regen-config-docs.sh --check && test/regen-template.sh --check && test/regen-doctor.sh --check
bash test/lint-bash32.sh
grep -n 'antigravity incomplete\|not complete in this sandy yet\|sandy-launchable' sandy test/run-tests.sh   # expect: none
bash test/run-tests.sh --host-only     # the gate, once
```

The verifier also checks each table B edit against its row: what was removed, and
that each step 07 or 08 assertion is still present.

**Mutations.** Make each one on a copy of `sandy` in the scratch directory, never
the checkout, then run `regen-template` on the copy.

| Mutation | Expect to fail |
|---|---|
| Drop `%q` on the model | 3 |
| Delete the translate arm | 5, 7 |
| Unguarded dispatch | §106(9e) |
| Drop the args lookup arm | 7 |
| Drop the wrapper arm | 10 |
| Effort pass-through | 4 |
| Always or never add `--continue` | 5 and 6b, or 6a |
| Ignore `--new` | 6c |
| Count symlinks | 6e |
| Remove the NOTE | 9a |
| NOTE on stdout | 9a |
| Drop `exit "$_sandy_agy_rc"` | 9d |
| NOTE under the bypass | 9b |
| No duplicate scan | 8 |
| No host leading-dash refusal | 14c, 14d |
| No forwarding `-e` | 14a, 15e |
| Effort block lacks antigravity | 18, 14a |
| **Re-add step 06's block** | 15a, §278(0a), §279(0), 15b–15g |
| Re-add only its combo clause | 15f, 15g, §278(6b) |
| Re-add only a daemon clause | 15e, 15g |
| Drop a required flag | 17 |
| Substring grep | 16c |
| Non-fatal RUN | 16c–e |
| RUN in one generator only | 16a |
| Remove the banner arm | 14a |

## 8. Deviations

- **Step 06's block is removed, and the daemon-never-inert invariant is relaxed for
  antigravity on `build` until step 10.** Both are operator decisions (answer 2).
  No release carries the relaxation.
- **Combos are allowed here, ahead of step 11** (operator answer 2). Step 11 keeps
  pane identity tests, egress hosts and the five-agent limit.
- **Additions beyond the brief:**
  - the build-time flag check;
  - the leading-dash rule;
  - yielding to user flags;
  - the exit-3 hint;
  - the `SANDY_MODEL` info line;
  - the banner;
  - `agent_args_files`;
  - wiring per-agent args and wrappers.

  The last of these closes a silent drop.
- **Existing-test edits:** tables A and B. All are approved or pre-approved.
- **The help text is a fixture.** agy's real flag behaviour is unverified here.

## 9. Out of scope

- **Step 10:** everything in §10.
- **Step 11:**
  - pane-order and `@sandy_pane_agent` checks with antigravity in every position;
  - the strict-egress hosts. Under `SANDY_EGRESS=strict` agy cannot reach Google
    until then; the default `permissive` is fine.
  - the five-agent limit message;
  - telemetry documentation.
- **Step 12:**
  - `docs/guide/agents.md`, README and `daemon.md`;
  - the harness checks:
    - real `agy --help` passing the build check;
    - `--continue` and `--resume`;
    - repeated and unknown flags;
    - the quiet denial with and without the bypass;
    - `-p` in a fresh home;
    - whether the bypass persists.
- **Not planned:**
  - the grok and mirror banners (they say "Claude Code" too);
  - `_sandy_aa_compose` entries for agy;
  - `--print-timeout`.

## 10. Step 10 handoff: restoring "a daemon session must never come up inert" for antigravity

After this step, an antigravity pane started where nobody can answer it may sit on
one of agy's first-run screens. That covers:

- `--start` and `--provision`;
- a non-terminal interactive launch;
- a non-terminal `sandy --login antigravity` session;
- an antigravity pane in a detached combo.

The spike saw the sign-in screen, then a terminal colour choice. It also left two
screens unmeasured: a confirmation for `--dangerously-skip-permissions`, and a
re-sign-in after an expired token. Step 10 must leave no such case. For every
unattended antigravity launch, one of these holds:

1. **Seed past every screen.** Write the seeds host-side with
   `_sandy_stage_begin` / `_sandy_stage_commit`, keeping the user's existing values,
   before `docker run`. The candidates are `antigravity-cli/cache/onboarding.json`
   and `jetski_state.pbtxt`, plus whatever the colour choice writes.
   - What settles each screen must be proved by running agy (the pty rig), not
     assumed.
   - Step 10 must include the bypass-confirmation question measured in this plan.
2. **Refuse with `.fatal`** when a seed cannot be written (the client exits 6). The
   same applies when the session would still face a screen sandy cannot settle:
   - a non-terminal login session (refuse it, as the `--start` login carrier
     already is);
   - an expired or unusable sign-in, if it can be detected.
3. **Never report ready for a pane on a first-run screen.** Under option B (no
   pin), a new agy release may add or move a screen. A seed written for 1.5.26 is
   therefore not enough on its own. Step 10 needs a launch-time guard that fails
   closed:
   - a bounded readiness probe of the antigravity pane (`_sandy_tmux_probe`,
     wall-clock budget; a timeout means *unknown*, never ready) that recognises
     agy's ready prompt;
   - or an equivalent signal from agy.

   An unrecognised screen in a `--start` launch then ends in `.fatal` or exit 6, not
   in "ready".
4. **Tests on the real `sandy`:**
   - §280(15d), (15e) and (15g) keep proving that the launch reaches `docker run`;
   - step 10 adds the refusals for the unsettleable cases and the readiness
     behaviour, each mutation-tested;
   - the SPEC Supported Agents row's first-run caveat (written here) is removed.

Until step 10 lands, `build` must not be promoted to `main`. PLAN.md already orders
steps 10 to 12 before the 2.13.0 release.

## Operator answers (2026-12-09)

1. **The four existing-test edits are approved:**
   - §277(20a), (20b) and §277's title;
   - §279(16a);
   - §279(15c);
   - §106(13a).
   The §106(9e) edit from 7 to 8 was already pre-approved.
2. **Step 06's "not complete yet" refusal is removed outright in this step**, not narrowed. The operator chose this knowing that a `--start`, `--provision` or non-terminal antigravity session on `build` may sit on agy's first-run screens (the terminal colour choice) until step 10 seeds them. That relaxes the "a daemon session must never come up inert" invariant on `build` only, until step 10. 2.13.0 ships only after steps 05–12, so no release carries it. Step 10 must restore the invariant for antigravity.
   - **Combos:** combos that include antigravity also stop being refused by step 06's block. The gemini+antigravity combo refusal from step 07 stays.
3. **All four smaller choices are accepted:**
   - the `agy --help` flag check runs in both Dockerfiles, `sandy-full` included;
   - `SANDY_MODEL` is never a fallback for agy;
   - `ANTIGRAVITY_MODEL` may not start with `-`;
   - the user's own `--model`, `--effort` or permission-bypass flag wins over sandy's, with a stderr note.

## Orchestrator additions (2026-12-09)

- **Test edits that follow from removing step 06's block are pre-approved.** They cover tests that build a "launchable copy" of `sandy` by deleting that block, or that assert the block refuses: §278(0a) and its copy helper, §279(0) and its copy helper, §279(16b), and any other check that tests step 06's refusal text or markers. Each may be converted to run the real `sandy` (the copy is no longer needed), or removed where it only asserted the step 06 refusal.
- **The revised plan must list every such edit explicitly**, and none may loosen what the test proves about steps 07–08 behaviour. The verifier checks each one against this list. Any other existing-test edit still needs approval.

### Orchestrator additions, round 1 (2026-12-09)

- **Two more existing-test edits are approved.** Both are mechanical consequences of adding a seventh agent to per-agent args, and neither loosens a check:
  - **§106(10c):** the count of `SANDY_AGENT_ARGS_<AGENT>` `-e` forwards goes from 6 to 7, and `ANTIGRAVITY` joins its per-agent loop.
  - **The §242 `--print-state` fixtures:** `test/fixtures/print-state/expected-{light,full,sizes}.json` gain `"antigravity":false` in `agent_args_files`. This is an additive field in emitted output, so `schema_version` stays 4.
- **Implementation deviations 1–4 are accepted:**
  - an empty `agy --help` gives its own message;
  - the user-bypass case label is quoted for §91;
  - three `--help` lines no longer spell agy flag names, for §91(8);
  - the stub details in §280.

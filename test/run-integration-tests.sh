#!/bin/bash
# Integration tests for sandy — requires Docker, API keys, and real agent sessions.
#
# These tests launch real sandy sessions with real API calls. They complement
# test/run-tests.sh --host-only by verifying end-to-end
# behavior that can only be checked with a running container and live credentials.
#
# Credentials are auto-detected; sections without credentials are skipped.
# The more credentials you provide, the more tests run.
#
# ── Setup ──────────────────────────────────────────────────────────────
#
#   1. Run unit tests first:
#        bash test/run-tests.sh
#
#   2. Provide credentials via env vars, well-known paths, or ~/.sandy/.secrets
#      (the user-level secrets file that sandy itself reads — credentials placed
#      here are auto-detected by these tests too):
#
#      CODEX (OpenAI Codex CLI):
#        • export OPENAI_API_KEY="sk-..."          ← OpenAI API key
#          OR
#        • Run `codex login` on the host           ← creates ~/.codex/auth.json
#          (OAuth path tested separately; API key covers most tests)
#
#      GEMINI (Google Gemini CLI):
#        • export GEMINI_API_KEY="AI..."           ← from https://aistudio.google.com/apikey
#          OR
#        • Run `gemini auth` on the host            ← creates ~/.gemini/tokens.json
#
#      CLAUDE (Anthropic Claude Code):
#        • export ANTHROPIC_API_KEY="sk-ant-..."
#          OR
#        • Have ~/.claude/.credentials.json         ← from Claude Max / OAuth login
#
#   3. Run:
#        bash test/run-integration-tests.sh
#
#      To force image rebuilds (slow, but tests the full build pipeline):
#        SANDY_INTEG_REBUILD=1 bash test/run-integration-tests.sh
#
# ── What runs with what ────────────────────────────────────────────────
#
#   Credentials provided    │ Tests that run
#   ────────────────────────┼──────────────────────────────────────────
#   (none)                  │ no agent turn (§1 guards: now run-tests.sh §222)
#   OPENAI_API_KEY           │ §2-4: codex build/headless/seeding/container
#                           │   (pinned SANDY_CODEX_AUTH=api_key, #429)
#   + ~/.codex/auth.json    │ + §9: OAuth seeding (pinned SANDY_CODEX_AUTH=oauth)
#   GEMINI_API_KEY          │ §5-6: gemini build/headless/container
#                           │ + §27: antigravity acceptance (test/acceptance-antigravity.sh)
#   + ~/.gemini/tokens.json │ + §10: OAuth detection
#   ANTHROPIC_API_KEY       │ §7: claude headless regression
#   XAI_API_KEY             │ §12b: grok build/headless (§12c builds w/o creds)
#   Any two of the above    │ + §8: cross-agent switching regression
#
# ── Notes ──────────────────────────────────────────────────────────────
#
#   • Each test creates temp project dirs that are cleaned up on exit.
#   • Sandy state is isolated; only build cache and discovered credentials are
#     reused. Host features, config, approvals, and sandboxes are not imported.
#   • First run with a new agent builds its Docker image (can take minutes).
#   • API calls are minimal — each headless test sends one short prompt.
#   • Tests never write credentials to disk or commit anything.
#
# ── Flags ─────────────────────────────────────────────────────────────
#
#   -v      Pass SANDY_VERBOSE=1 to sandy (info messages)
#   -vv     Pass SANDY_VERBOSE=2 to sandy (+ set -x)
#   -vvv    Pass SANDY_VERBOSE=3 to sandy (+ docker run flags dump)
#
#   SANDY_INTEG_TIMEOUT=600  Override per-test timeout (default 300s)
#
#   SANDY_INTEG_ONLY=7,13         Run only the listed sections (comma-separated
#                                 ids, exact-token match — e.g. ONLY=1 does not
#                                 also select 12/12b/13). Deselected sections
#                                 print a header + "deselected" note but do not run.
#   SANDY_INTEG_SKIP=19,20,21     Skip the listed sections (comma-separated ids).
#                                 SKIP wins over ONLY when a section is in both.
#   SANDY_INTEG_NO_MODEL_PIN=1    Disable the Haiku model pin (§2a) and run every
#                                 claude launch at sandy's own default model.
#
set -euo pipefail

python3 "$(dirname "$0")/result_checks.py" selection "$0" "${SANDY_INTEG_ONLY:-}" "${SANDY_INTEG_SKIP:-}"

# The integration test harness runs sandy from directories that may legitimately
# carry privileged-tier keys in workspace .sandy/config (e.g. this repo's own
# ~/dev/sandy/.sandy/.secrets with GEMINI_API_KEY). Auto-approve them in-memory
# so the per-workspace prompt in _resolve_passive_privileged_approval() doesn't
# block the non-interactive test run. This env var is intentionally not on the
# passive config allowlist — a committed .sandy/config cannot set it.
export SANDY_AUTO_APPROVE_PRIVILEGED=1

# As of 1.0 the egress proxy is the default (SANDY_EGRESS_PROXY=1). The
# agent-functionality sections (§1-12) test builds / headless / credentials and
# must NOT be coupled to proxy correctness (a proxy bug would otherwise hang or
# fail every section, masking what they actually verify) — and they'd pay a
# proxy build + sidecar startup per launch. Pin them to legacy/no-proxy here;
# §13 sets SANDY_EGRESS_PROXY=1 explicitly to exercise the proxy end-to-end.
# Respect an explicit override so a maintainer can force the whole suite onto
# the proxy if they want.
export SANDY_EGRESS_PROXY="${SANDY_EGRESS_PROXY:-0}"

# Pin a fast/cheap Claude model for smoke runs. Nearly every assertion in this
# suite is about sandy's PLUMBING (launch, mounts, proxy allow/deny, creds,
# sandbox layout) — not model quality — so claude runs use Haiku instead of the
# slow/expensive default. Env-tier beats config-tier in sandy's precedence, so
# this single export reaches every launch, including the acceptance harnesses
# (env inheritance, same route as SANDY_AUTO_APPROVE_PRIVILEGED).
#   - Escape hatch: SANDY_INTEG_NO_MODEL_PIN=1 runs the suite exactly as before.
#   - A maintainer-set SANDY_MODEL always wins (the pin only fills an empty slot).
#   - Section 7 deliberately opts back out so exactly one canonical test still
#     proves the DEFAULT-model path end to end.
#   - gemini/codex/opencode/grok are NOT pinned: no fast-model id for them is
#     documented anywhere in this repo, and inventing one would fail the suite.
_MODEL_PIN_ACTIVE=false
if [ "${SANDY_INTEG_NO_MODEL_PIN:-0}" != "1" ] && [ -z "${SANDY_MODEL:-}" ]; then
    export SANDY_MODEL="claude-haiku-4-5-20251001"
    _MODEL_PIN_ACTIVE=true
fi
# Per-test opt-out: splice into a run_sandy_headless env-args position to run
# that one launch at sandy's own default model. Empty when the pin is off, so a
# maintainer's explicit SANDY_MODEL is never overridden.
_DEFAULT_MODEL_ENV=()
[ "$_MODEL_PIN_ACTIVE" = true ] && _DEFAULT_MODEL_ENV=("SANDY_MODEL=")

SANDY_SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/sandy"
# Absolute path to THIS suite's own directory, resolved ONCE before any `cd`.
# The §19/§20 acceptance harnesses live beside this script; resolving them via a
# bare `$(dirname "$0")` at use-site broke because the suite `cd`s into scratch
# workspaces first (relative $0 → wrong dir → silently skipped).
_INT_SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$_INT_SELF_DIR/lib-isolated-home.sh"
SANDY_HOME="${SANDY_HOME:-$HOME/.sandy}"
PASS=0
FAIL=0
SKIP=0
ERRORS=()
COMPLETED=false
TEST_DIRS=()
SANDBOX_DIRS=()
SANDY_INTEG_LOG_DIR="$(python3 "$_INT_SELF_DIR/log_paths.py" integration "${SANDY_INTEG_LOG_DIR:-}")"
export SANDY_INTEG_LOG_DIR
exec > >(tee "$SANDY_INTEG_LOG_DIR/integration.log") 2>&1
printf 'Integration logs: %s\n' "$SANDY_INTEG_LOG_DIR"

# Identical Linux/macOS status and process-group cleanup. The old Perl exec
# fallback used SIGALRM's status and could leave grandchildren running.
timeout() {
    python3 "$_INT_SELF_DIR/result_checks.py" timeout "$@"
}

# Verbosity: -v, -vv, -vvv (passed through to sandy)
VERBOSE=0
for _arg in "$@"; do
    case "$_arg" in
        -vvv) VERBOSE=3 ;;
        -vv)  VERBOSE=2 ;;
        -v)   VERBOSE=1 ;;
    esac
done

# --- Helpers ---

# --- BEGIN SANDY_INTEG_COVERAGE ---
# Every skip in this suite goes through skip(), so this is the one place a
# skipped section becomes visible. Outside GitHub Actions it prints the ⊘ line
# and counts it, exactly as before. Under Actions (GITHUB_ACTIONS=true) a run
# that skipped a section used to end "All N tests passed (K skipped)" and show
# green, so nothing on the run page said that a whole agent went untested
# (decision D11). There each skip also prints a ::warning annotation, and the
# end of the run appends a coverage block to $GITHUB_STEP_SUMMARY. A skip still
# never turns the run red, and the final line and exit status do not change.
#
# Sections that can never run in CI (they need a login file that exists only on
# a maintainer's host) are "not applicable in CI" under Actions: no warning, not
# counted as incomplete coverage, but still listed in the summary. They still
# count in SKIP, so the final line reads the same. Outside Actions they are
# ordinary skips. Keyed by section id, not by message text:
#   9   Codex OAuth read-only mount (~/.codex/auth.json)
#   10  Gemini OAuth (~/.gemini/oauth_creds.json or tokens.json)
# Kept self-contained (state and functions only) so run-tests.sh §247 can
# extract this exact block and drive it.
_INTEG_CI_NA_SECTIONS="9 10"
_COV_SKIP_COUNT=0
_COV_SKIP_LINES=()
_COV_NA_COUNT=0
_COV_NA_LINES=()

_integ_under_actions() { [ "${GITHUB_ACTIONS:-}" = true ]; }

_integ_section_ci_na() {
    local _s
    for _s in $_INTEG_CI_NA_SECTIONS; do
        if [ "$_s" = "$1" ]; then return 0; fi
    done
    return 1
}

# Workflow-command data escaping (%, CR, LF), so a reason cannot end the
# annotation early or smuggle in a second command line.
_integ_annotation_escape() {
    local _v="$1"
    _v="${_v//\%/%25}"
    _v="${_v//$'\r'/%0D}"
    _v="${_v//$'\n'/%0A}"
    printf '%s' "$_v"
}

skip() {
    SKIP=$((SKIP + 1))
    local _sec="${_CUR_SECTION_ID:-?}" _what="$*"
    if _integ_under_actions && _integ_section_ci_na "$_sec"; then
        _COV_NA_LINES[_COV_NA_COUNT]="section ${_sec}: ${_what}"
        _COV_NA_COUNT=$((_COV_NA_COUNT + 1))
        printf "  \033[0;33m⊘ %s (not applicable in CI)\033[0m\n" "$*"
        return 0
    fi
    _COV_SKIP_LINES[_COV_SKIP_COUNT]="section ${_sec}: ${_what}"
    _COV_SKIP_COUNT=$((_COV_SKIP_COUNT + 1))
    printf "  \033[0;33m⊘ %s (skipped)\033[0m\n" "$*"
    if _integ_under_actions; then
        printf '::warning title=Integration coverage::%s\n' \
            "$(_integ_annotation_escape "section ${_sec}: skipped (${_what})")"
    fi
    return 0
}

# The coverage block of the job summary, as markdown on stdout.
_integ_coverage_md() {
    local _i _desel=0
    if [ "$_COV_SKIP_COUNT" -gt 0 ]; then
        printf '### Integration coverage incomplete\n\n'
        printf '%d skipped:\n\n' "$_COV_SKIP_COUNT"
        _i=0
        while [ "$_i" -lt "$_COV_SKIP_COUNT" ]; do
            printf -- '- %s\n' "${_COV_SKIP_LINES[$_i]}"
            _i=$((_i + 1))
        done
    else
        printf '### Integration coverage: complete\n'
    fi
    if [ "$_COV_NA_COUNT" -gt 0 ]; then
        printf '\nNot applicable in CI (%d; each needs a host login file, so not counted above):\n\n' "$_COV_NA_COUNT"
        _i=0
        while [ "$_i" -lt "$_COV_NA_COUNT" ]; do
            printf -- '- N/A: %s\n' "${_COV_NA_LINES[$_i]}"
            _i=$((_i + 1))
        done
    fi
    # A section deselected by SANDY_INTEG_ONLY / SANDY_INTEG_SKIP (a dispatch
    # input) did not run either. Say so, so "complete" never stands alone.
    _i=0
    while [ "$_i" -lt "${_SEC_COUNT:-0}" ]; do
        if [ "${_SEC_STATES[$_i]}" = deselected ]; then _desel=$((_desel + 1)); fi
        _i=$((_i + 1))
    done
    if [ "$_desel" -gt 0 ]; then
        printf '\n%d section(s) deselected by SANDY_INTEG_ONLY/SANDY_INTEG_SKIP and not run.\n' "$_desel"
    fi
    printf '\n'
}

# Appends that block to $GITHUB_STEP_SUMMARY, under Actions only and only when
# it is set. A write error prints one note and returns 0: a report about the
# run must never be what fails it.
_integ_coverage_summary() {
    _integ_under_actions || return 0
    [ -n "${GITHUB_STEP_SUMMARY:-}" ] || return 0
    if ! _integ_coverage_md 2>/dev/null >>"$GITHUB_STEP_SUMMARY"; then
        printf "\033[0;33m! could not append the coverage block to GITHUB_STEP_SUMMARY (%s)\033[0m\n" "$GITHUB_STEP_SUMMARY"
    fi
    return 0
}
# --- END SANDY_INTEG_COVERAGE ---

# --- BEGIN SANDY_INTEG_SECTION_HOOK ---
# Sentinel pair (mirrors the AUTOGEN sentinel convention used elsewhere in
# this repo) so run-tests.sh's own suite-hook section can extract this exact,
# real block and drive it directly, rather than maintaining a hand-copied
# duplicate that could silently drift from the shipped logic. Deliberately
# not spelling out the sed invocation here: it would repeat this pair's own
# marker text inline and confuse a naive range-match into stopping early, at
# this very comment. Keep this block self-contained so the extraction stays
# valid as a standalone script.
info()  { printf "\033[0;36m%s\033[0m\n" "$*"; }
pass()  { PASS=$((PASS + 1)); printf "  \033[0;32m✓ %s\033[0m\n" "$*"; }
fail()  { FAIL=$((FAIL + 1)); ERRORS+=("$*"); printf "  \033[0;31m✗ %s\033[0m\n" "$*"; }
# skip() lives in the SANDY_INTEG_COVERAGE block above: it also records coverage.

# --- Section timing + selection (SANDY_INTEG_ONLY / SANDY_INTEG_SKIP) ---
# Clock: bash's builtin SECONDS (integer). BSD date has no %N and bash 3.2 has
# no EPOCHREALTIME, so SECONDS is the only portable choice. State: parallel
# indexed arrays + a scalar count (no associative arrays on bash 3.2; the scalar
# count avoids the ${#arr[@]}-on-empty-array edge under set -u).
_SEC_COUNT=0
_SEC_IDS=()
_SEC_TITLES=()
_SEC_TIMES=()
_SEC_STATES=()          # run | deselected
_CUR_SECTION_ID=""
_CUR_SECTION_TITLE=""
_CUR_SECTION_START=0
_CUR_SECTION_STATE="run"
_SECTION_ON=true

# --- Eager per-section credential refresh (SANDY_INTEG_CRED_REFRESH_CMD) ---
# Lazy in-container WIF exchange binds the whole run to the GitHub JWT's
# measured ~300s lifetime, and individual sections (§13, §14) already exceed
# that on their own -- see docs/CI-KEYLESS-AUTH.md. The fix run eagerly here:
# at the start of every RUN (not deselected) section, if the last refresh is
# at least 60s old, re-mint+re-exchange and export a fresh ANTHROPIC_AUTH_TOKEN
# so every section starts with a token close to the full ~598s access-token
# budget rather than one that has been aging across prior sections.
# -9999 as the initial "last refresh" so the very first eligible section
# always refreshes (age is trivially >= 60).
_CRED_LAST_REFRESH=-9999
# The directory the suite was LAUNCHED from, captured when this block is
# sourced -- before setup_project() or any section `cd`s into a scratch
# workspace. The refresh command is a string the caller wrote relative to
# where they launched us (CI: `bash test/ci-wif-access-token.sh`, from the
# repo root), so it has to run there. It used to run in whatever directory
# the suite happened to be in: the first section's refresh worked, and every
# one after the first setup_project() failed `No such file or directory`,
# rc=127 (#257). The token then silently stopped refreshing.
_INT_LAUNCH_DIR="${_INT_LAUNCH_DIR:-$PWD}"
_cred_refresh_if_due() {
    [ -n "${SANDY_INTEG_CRED_REFRESH_CMD:-}" ] || return 0
    [ "$_SECTION_ON" = true ] || return 0
    local _age
    _age=$(( SECONDS - _CRED_LAST_REFRESH ))
    [ "$_age" -ge 60 ] || return 0
    # RC-guarded, never `|| true` before the rc read: a refresh failure must
    # be recorded and keep the previous token, not silently vanish or abort
    # the suite. The subshell cd scopes the directory change to the refresh.
    local _rc=0 _tok=""
    # `exec`: bash 3.2 forks the last command of a && list inside $( ), and
    # under the suite's set -E the inherited ERR trap then fires IN the
    # subshell on a failed refresh -- noise the rc guard below cannot stop,
    # and exactly what §103(b1) forbids. bash 5 execs it implicitly, so only
    # macOS saw it (and the pre-#257 bare $(bash -c ...) had it too).
    _tok="$(cd "$_INT_LAUNCH_DIR" && exec bash -c "$SANDY_INTEG_CRED_REFRESH_CMD")" || _rc=$?
    if [ "$_rc" -eq 0 ] && [ -n "$_tok" ]; then
        export ANTHROPIC_AUTH_TOKEN="$_tok"
        _CRED_LAST_REFRESH=$SECONDS
        # Mask on the runner's own log processor -- only meaningful (and only
        # emitted) under GITHUB_ACTIONS, never in a plain terminal run.
        if [ -n "${GITHUB_ACTIONS:-}" ]; then
            printf '::add-mask::%s\n' "$_tok"
        fi
    else
        # A FAILURE, not a yellow `!` (#257). That line sat mid-log for an
        # unknown number of runs while the mechanism was inert, and the run
        # was green. The section still proceeds on the previous token -- it
        # may well be valid -- but the run is red at the end, and under
        # GitHub Actions the failure is an annotation on the run page rather
        # than one line in a hundred sections of log.
        fail "credential refresh failed for section $_CUR_SECTION_ID (rc=$_rc) -- keeping previous token"
        if [ -n "${GITHUB_ACTIONS:-}" ]; then
            printf '::error title=Credential refresh failed::section %s: SANDY_INTEG_CRED_REFRESH_CMD exited %d (run from %s); continuing on the previous token\n' \
                "$_CUR_SECTION_ID" "$_rc" "$_INT_LAUNCH_DIR"
        fi
    fi
}

# True when "$1" appears as a comma-separated token of "$2" (exact-token match,
# so ONLY=1 does not select 12/12b/13...).
_section_in_list() {
    # Whitespace is stripped from the list first: a natural `ONLY=7, 13` would
    # otherwise tokenize as `7` and ` 13`, and ` 13` never matches `13` — the
    # section would be silently deselected and the run would do nothing.
    local _list
    _list="$(printf '%s' "$2" | tr -d '[:space:]')"
    case ",$_list," in
        *",$1,"*) return 0 ;;
    esac
    return 1
}

_section_enabled() {
    if [ -n "${SANDY_INTEG_ONLY:-}" ] && ! _section_in_list "$1" "$SANDY_INTEG_ONLY"; then
        return 1
    fi
    if [ -n "${SANDY_INTEG_SKIP:-}" ] && _section_in_list "$1" "$SANDY_INTEG_SKIP"; then
        return 1
    fi
    return 0
}

# Close the previous section's timer (no-op before the first section).
_section_close() {
    [ -n "$_CUR_SECTION_ID" ] || return 0
    local _dur=$(( SECONDS - _CUR_SECTION_START ))
    _SEC_IDS[_SEC_COUNT]="$_CUR_SECTION_ID"
    _SEC_TITLES[_SEC_COUNT]="$_CUR_SECTION_TITLE"
    _SEC_TIMES[_SEC_COUNT]="$_dur"
    _SEC_STATES[_SEC_COUNT]="$_CUR_SECTION_STATE"
    _SEC_COUNT=$(( _SEC_COUNT + 1 ))
    if [ "$_CUR_SECTION_STATE" = "run" ]; then
        printf "  \033[0;90m(section %s took %ds)\033[0m\n" "$_CUR_SECTION_ID" "$_dur"
    fi
    _CUR_SECTION_ID=""
}

# section "N. Title..." — drop-in replacement for the old `info "N. Title..."`
# header lines. Same visible output; additionally closes the previous section's
# timer and decides whether the body runs. Body is wrapped in
#   if [ "$_SECTION_ON" = true ]; then ... fi
section() {
    _section_close
    _CUR_SECTION_ID="${1%%.*}"
    _CUR_SECTION_TITLE="$1"
    _CUR_SECTION_START=$SECONDS
    info "$1"
    if _section_enabled "$_CUR_SECTION_ID"; then
        _SECTION_ON=true
        _CUR_SECTION_STATE="run"
    else
        _SECTION_ON=false
        _CUR_SECTION_STATE="deselected"
        printf "  \033[0;33mo section %s deselected (SANDY_INTEG_ONLY/SANDY_INTEG_SKIP)\033[0m\n" "$_CUR_SECTION_ID"
    fi
    _cred_refresh_if_due
}
# --- END SANDY_INTEG_SECTION_HOOK ---

_print_timing_table() {
    [ "$_SEC_COUNT" -gt 0 ] || return 0
    echo ""
    info "Per-section timing (slowest first, seconds):"
    local _i=0
    while [ "$_i" -lt "$_SEC_COUNT" ]; do
        if [ "${_SEC_STATES[$_i]}" = "run" ]; then
            printf '%6d  %s\n' "${_SEC_TIMES[$_i]}" "${_SEC_TITLES[$_i]}"
        fi
        _i=$(( _i + 1 ))
    done | sort -rn
    printf "\033[0;36mTotal wall-clock: %ds\033[0m\n" "$SECONDS"
}

# Print a one-line run-provenance footer: UTC timestamp, short commit + describe,
# and clean/dirty (tracked changes vs HEAD — untracked scratch files don't count).
# This suite is long-running; the footer says which build a scrolled-back result
# came from. macOS/BSD-portable: `date -u` fmt, `git describe`, `git diff --quiet`.
_run_provenance() {
    local repo ts sha desc tree
    repo="$(dirname "$SANDY_SCRIPT")"
    ts="$(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || echo '?')"
    sha="$(git -C "$repo" rev-parse --short HEAD 2>/dev/null || echo '?')"
    desc="$(git -C "$repo" describe --tags --always 2>/dev/null || echo '?')"
    if git -C "$repo" diff --quiet HEAD 2>/dev/null; then tree="clean"; else tree="dirty"; fi
    printf "\033[0;36m── run finished %s · commit %s (%s) · tree: %s\033[0m\n" "$ts" "$sha" "$desc" "$tree"
}

_emit_summary() {
    local code=$?
    printf '\033>' 2>/dev/null || true
    command -v tput >/dev/null 2>&1 && tput rmkx 2>/dev/null || true
    # A non-zero exit AFTER the run completed means something in the tail work
    # (timing table, ONLY-token warning, provenance footer) failed under `set -e`.
    # Without this branch that is completely silent: the summary already printed
    # "All N tests passed", COMPLETED is true, and the run just... exits 1. Say so.
    if [ "$COMPLETED" = true ] && [ "$code" -ne 0 ] && [ "$FAIL" -eq 0 ]; then
        printf "\033[0;31m✗ suite exited %d AFTER completing successfully — a post-summary step failed\033[0m\n" "$code" >&2
        printf "\033[0;33m  Tests themselves passed. Look at the tail work: timing table, ONLY-token warning, provenance footer.\033[0m\n" >&2
    fi
    if [ "$COMPLETED" = false ] && [ "$((PASS + FAIL))" -gt 0 ]; then
        echo ""
        printf "\033[0;31m✗ integration test suite aborted early (exit=%d)\033[0m\n" "$code" >&2
        printf "\033[0;33mPartial results: %d passed, %d failed, %d skipped (of %d run)\033[0m\n" \
            "$PASS" "$FAIL" "$SKIP" "$((PASS + FAIL + SKIP))" >&2
        if [ "${#ERRORS[@]}" -gt 0 ]; then
            printf "\033[0;31mRecorded failures:\033[0m\n" >&2
            for e in "${ERRORS[@]}"; do
                printf "  \033[0;31m- %s\033[0m\n" "$e" >&2
            done
        fi
        _section_close 2>/dev/null || true
        _print_timing_table >&2 2>/dev/null || true
    fi
}

cleanup() {
    _emit_summary
    # For every test workspace, also nuke sandy's per-workspace sandbox dir
    # and the sibling `<name>-<hash>.claude.json` sidecar file in
    # $SANDY_HOME/sandboxes/. Derive the sandbox name using the same formula
    # sandy uses at launch (basename + first 8 chars of sha256(phys_dir)).
    # This catches workspaces registered via setup_project AND throwaway
    # workspaces created by ensure_image_built that never called resolve_sandbox.
    for d in "${TEST_DIRS[@]+"${TEST_DIRS[@]}"}"; do
        if [ -n "$d" ] && [ -d "$d" ]; then
            local _phys _base _hash _sbname
            _phys="$(cd "$d" && pwd -P 2>/dev/null)" || _phys="$d"
            _base="$(basename "$_phys" | tr -cd 'a-zA-Z0-9._-')"
            _base="${_base:-project}"
            _hash="$(printf '%s' "$_phys" | shasum -a 256 2>/dev/null || printf '%s' "$_phys" | sha256sum)"
            _hash="${_hash%% *}"
            _sbname="${_base}-${_hash:0:8}"
            rm -rf "$SANDY_HOME/sandboxes/$_sbname" 2>/dev/null || true
            rm -f  "$SANDY_HOME/sandboxes/$_sbname.claude.json" 2>/dev/null || true
            rm -rf "$SANDY_HOME/sandboxes/.$_sbname.lock" 2>/dev/null || true
        fi
        rm -rf "$d" 2>/dev/null || true
    done
    for d in "${SANDBOX_DIRS[@]+"${SANDBOX_DIRS[@]}"}"; do
        rm -rf "$d" 2>/dev/null || true
        rm -f "$d.claude.json" 2>/dev/null || true
        rm -rf "$(dirname "$d")/.$(basename "$d").lock" 2>/dev/null || true
    done
    # Tear down any leaked egress-proxy sidecars + per-instance networks so the
    # suite never leaves Docker state behind. With default egress=permissive,
    # every section that launches sandy creates these, and a SIGKILLed run leaks
    # them. (Function is defined later in the file but resolved at EXIT time.)
    sweep_leaked_sandy_networks 2>/dev/null || true
    _cleanup_sandy_home
}
trap cleanup EXIT INT TERM HUP

# Create a temporary project dir pre-configured for a given agent.
# Sets PROJECT_DIR and SANDBOX_DIR as side effects.
setup_project() {
    local agent="$1" name="$2"
    PROJECT_DIR="$(mktemp -d)"
    TEST_DIRS+=("$PROJECT_DIR")
    cd "$PROJECT_DIR"
    git init -q
    echo "integration test" > README.md
    mkdir -p .sandy
    echo "SANDY_AGENT=$agent" > .sandy/config
    # Give sandy a moment to settle the sandbox name
    SANDBOX_DIR=""
}

# Resolve the sandbox dir after first sandy launch.
# Adds the resolved dir to SANDBOX_DIRS for cleanup on exit.
# Uses the same naming scheme as sandy: <basename>-<8char-sha256-of-path>
resolve_sandbox() {
    # Sandy uses $(pwd) which resolves symlinks on macOS (/var → /private/var).
    # Use pwd -P from the project dir to match.
    local phys_dir base short_hash
    phys_dir="$(cd "$PROJECT_DIR" && pwd -P)"
    base="$(basename "$phys_dir" | tr -cd 'a-zA-Z0-9._-')"
    base="${base:-project}"
    short_hash="$(printf '%s' "$phys_dir" | shasum -a 256 2>/dev/null || printf '%s' "$phys_dir" | sha256sum)"
    short_hash="${short_hash%% *}"
    short_hash="${short_hash:0:8}"
    SANDBOX_DIR="$SANDY_HOME/sandboxes/${base}-${short_hash}"
    if [ ! -d "$SANDBOX_DIR" ]; then
        # Fallback: find an actual directory matching the prefix (not the
        # sibling <name>.claude.json sidecar file that lives next to it).
        SANDBOX_DIR=""
        for _d in "$SANDY_HOME/sandboxes/${base}-"*/; do
            [ -d "$_d" ] || continue
            SANDBOX_DIR="${_d%/}"
            break
        done
    fi
    if [ -n "$SANDBOX_DIR" ] && [ -d "$SANDBOX_DIR" ]; then
        SANDBOX_DIRS+=("$SANDBOX_DIR")
    fi
}

# Codex 0.164.0 exec fires hooks. A fresh sandbox with no user hook trust
# bypass proves managed registration, not merely that the helper can run.
check_codex_activity() {
    local result
    result="$(python3 - "$SANDBOX_DIR" <<'PYACT'
import json, sys
from pathlib import Path
root = Path(sys.argv[1])
try:
    rows = [json.loads(line) for f in sorted((root / 'codex/activity').glob('activity-*.jsonl'))
            for line in f.read_text().splitlines()]
    assert rows, 'no activity records'
    assert all(r['v'] == 1 and r['agent'] == 'codex' and r['session_name'] is None
               and r['sandbox'] == root.name for r in rows), 'wrong record identity'
    for sid in {r['session_id'] for r in rows}:
        events = [(r['event'], r['state']) for r in rows if r['session_id'] == sid]
        if ('UserPromptSubmit', 'working') in events:
            tail = events[events.index(('UserPromptSubmit', 'working')) + 1:]
            if ('Stop', 'idle') in tail and ('SessionEnd', 'ended') in tail:
                print('ok'); break
    else:
        raise AssertionError('no completed turn: %s' % [(r['event'], r['state']) for r in rows])
except (OSError, ValueError, KeyError, AssertionError) as e:
    print(str(e))
PYACT
)"
    if [ "$result" = ok ]; then
        pass "codex/activity/ records working, idle and ended through managed hooks without user hook trust"
    else
        fail "codex/activity/ records working, idle and ended through managed hooks without user hook trust"
        echo "    ($result)" >&2
    fi
}

# Ensure a sandy image is built. Uses `sandy --build-only` which builds the
# image(s) for the given SANDY_AGENT and exits before any container runs — no
# credentials required. Returns 0 if the image exists (either already or after
# a successful build), 1 otherwise. Used by in-container check sections that
# only need the image, not a running session.
ensure_image_built() {
    local agent="$1" image="$2"
    case "${_VALIDATED_IMAGES:-|}" in *"|$image|"*) return 0 ;; esac
    info "  Validating $image against current source (no credentials needed)..."
    local tmp_dir build_log rc=0
    tmp_dir="$(mktemp -d)"
    TEST_DIRS+=("$tmp_dir")
    build_log="$(mktemp "$SANDY_INTEG_LOG_DIR/build.XXXXXX")"
    # Production freshness checks decide whether a rebuild is necessary.
    # An existing stale image must not turn a failed build into a pass.
    (cd "$tmp_dir" && git init -q 2>/dev/null && \
        SANDY_AGENT="$agent" timeout "${SANDY_INTEG_TIMEOUT:-600}" \
        "$SANDY_SCRIPT" --build-only >"$build_log" 2>&1) || rc=$?
    if [ "$rc" -ne 0 ]; then
        warn "Build validation failed (exit=$rc); log: $build_log"
        return "$rc"
    fi
    docker image inspect "$image" &>/dev/null || return 1
    _VALIDATED_IMAGES="${_VALIDATED_IMAGES:-|}$image|"
}

# Run sandy headless and capture combined output. Returns the exit code.
# Usage: sandy_output=$(run_sandy_headless [env vars] -- [sandy args])
run_sandy_headless() {
    local env_args=() sandy_args=()
    local past_separator=false
    for arg in "$@"; do
        if [ "$arg" = "--" ]; then
            past_separator=true
            continue
        fi
        if [ "$past_separator" = true ]; then
            sandy_args+=("$arg")
        else
            env_args+=("$arg")
        fi
    done
    local rebuild_flag=""
    if [ "${SANDY_INTEG_REBUILD:-}" = "1" ]; then
        rebuild_flag="--rebuild"
    fi
    local verbose_flag=""
    case "$VERBOSE" in
        3) verbose_flag="-vvv" ;;
        2) verbose_flag="-vv" ;;
        1) verbose_flag="-v" ;;
    esac
    # Timeout: headless sandy should complete within 5 minutes.
    # Image builds can be slow on first run, so this is generous.
    local timeout_sec="${SANDY_INTEG_TIMEOUT:-300}"
    # Keep streams and status independently. A timeout or an error message is
    # never evidence that an agent answered. Logs survive failed runs.
    local log_dir rc=0
    log_dir="$(mktemp -d "$SANDY_INTEG_LOG_DIR/launch.XXXXXX")"
    timeout "$timeout_sec" env "${env_args[@]+"${env_args[@]}"}" \
        "$SANDY_SCRIPT" $rebuild_flag $verbose_flag "${sandy_args[@]}" \
        </dev/null >"$log_dir/stdout" 2>"$log_dir/stderr" || rc=$?
    printf '%s\n' "$rc" > "$log_dir/status"
    cat "$log_dir/stdout" "$log_dir/stderr"
    if [ "$VERBOSE" -gt 0 ] || [ "$rc" -ne 0 ]; then
        printf 'Headless launch exit=%s; logs: %s\n' "$rc" "$log_dir" >&2
    fi
    if [ "$rc" -ne 0 ]; then
        python3 "$_INT_SELF_DIR/result_checks.py" diagnose "$rc" < "$log_dir/stderr" >&2
    fi

    # When `timeout` fires it SIGTERMs sandy, but sandy is blocked in its
    # foreground `docker run`, which doesn't receive the signal — so sandy's
    # cleanup trap can't run and the agent container is orphaned (a wedged
    # headless agent keeps running and pegs a CPU). Reap our test containers
    # (all named sandy-tmp.* — setup_project uses mktemp dirs). Force-removing
    # the container also makes the orphaned `docker run` exit, which unblocks
    # sandy so its own trap finally runs and tears down networks/sandboxes.
    reap_test_containers
    return "$rc"
}

# A line containing just the requested answer is positive completion evidence.
_headless_answer() {
    printf '%s\n' "$3" | python3 "$_INT_SELF_DIR/result_checks.py" answer "$1" "$2"
}

# Give the smoke project a provider/model pair whose credential is available.
# OpenCode does not select a provider just because its key is in the environment.
# Its Google provider also expects a different key name than Gemini CLI; use
# the documented env reference so no secret is written into the project file.
_configure_opencode_smoke() {
    python3 - <<'PY'
import json
import os
from pathlib import Path

providers = (
    ('ANTHROPIC_API_KEY', 'anthropic/claude-haiku-4-5'),
    ('OPENAI_API_KEY', 'openai/gpt-4.1-mini'),
    ('GEMINI_API_KEY', 'google/gemini-2.5-flash'),
)
model = os.environ.get('OPENCODE_MODEL') or next(
    (model for key, model in providers if os.environ.get(key)), '')
config = {'$schema': 'https://opencode.ai/config.json'}
if model:
    config['model'] = model
if model.startswith('google/') and os.environ.get('GEMINI_API_KEY'):
    config['provider'] = {'google': {'options': {'apiKey': '{env:GEMINI_API_KEY}'}}}
Path('opencode.json').write_text(json.dumps(config, indent=2) + '\n')
print(model)
PY
}

# Force-remove any leftover sandy test containers (named sandy-tmp.*). Safe:
# the harness runs sections sequentially and owns every sandy-tmp.* container.
reap_test_containers() {
    local ids
    ids="$(docker ps -aq --filter 'name=sandy-tmp' 2>/dev/null)"
    [ -n "$ids" ] && docker rm -f $ids >/dev/null 2>&1 || true
    # Also reap leaked egress-proxy sidecars — but ONLY the test ones. The filter
    # MUST be scoped to `sandy-proxy-tmp` (test sandboxes use mktemp dirs named
    # tmp.*), NOT a bare `sandy-proxy-` substring. `docker --filter name=` is a
    # SUBSTRING match, so `sandy-proxy-` would also force-remove a developer's
    # REAL concurrent session proxy (`sandy-proxy-<project>-<hash>`), stranding
    # its agent on a routeless sidecar — every request FailedToOpenSocket until
    # that session is restarted. (This bug is exactly what made a real proxy
    # "disappear" while the suite ran; the agent's --restart policy can't save it
    # because the container is *removed*, not just stopped.)
    local pids
    pids="$(docker ps -aq --filter 'name=sandy-proxy-tmp' 2>/dev/null)"
    [ -n "$pids" ] && docker rm -f $pids >/dev/null 2>&1 || true
}

# Remove any leaked sandy per-instance networks (sandy_{net,sidecar,egress}_<pid>)
# AND the detached proxy sidecars that hold them open. Called before §13 (so a
# leftover from an earlier suite run can't pre-fail the leak assertion) and from
# the EXIT trap (so this suite never leaves leaks behind). NOT used to satisfy
# §13's assertion — that polls for sandy's own teardown.
#
# The egress proxy is launched with `docker run -d` (detached), so after a
# SIGKILLed run the sandy-proxy-<pid> container keeps RUNNING and stays attached
# to its sidecar network — `docker network rm` then fails with "active endpoints"
# until the container is gone. So: kill the proxy containers first, then
# force-disconnect any lingering endpoints, then remove the networks. (Avoid
# `xargs -r` — the -r/--no-run-if-empty flag is GNU-only, absent on macOS.)
sweep_leaked_sandy_networks() {
    # Scoped to test proxies only (sandy-proxy-tmp) — see reap_test_containers for
    # why a bare `sandy-proxy-` substring would nuke a real concurrent session.
    local pids
    pids="$(docker ps -aq --filter 'name=sandy-proxy-tmp' 2>/dev/null)"
    [ -n "$pids" ] && docker rm -f $pids >/dev/null 2>&1 || true
    local net cid attached real
    for net in $(docker network ls --format '{{.Name}}' 2>/dev/null | grep -E '^sandy_(net|sidecar|egress)_' || true); do
        # Network names are PID-keyed and indistinguishable from a real session's,
        # so gate on the ATTACHED containers: if anything other than a test
        # container (sandy-tmp.* / sandy-proxy-tmp.*) is attached, this network
        # belongs to a real session — hands off (don't disconnect, don't remove).
        attached="$(docker network inspect "$net" --format '{{range .Containers}}{{.Name}} {{end}}' 2>/dev/null || true)"
        real=0
        for cid in $attached; do
            case "$cid" in
                sandy-tmp.*|sandy-proxy-tmp.*) : ;;
                *) real=1 ;;
            esac
        done
        [ "$real" = 1 ] && continue
        # No real session attached (leaked or test-only): detach leftovers, remove.
        for cid in $attached; do
            docker network disconnect -f "$net" "$cid" >/dev/null 2>&1 || true
        done
        docker network rm "$net" >/dev/null 2>&1 || true
    done
}

# --- Preflight ---

if ! command -v docker &>/dev/null; then
    echo "Error: docker not found. Integration tests require Docker."
    exit 1
fi

if ! docker info &>/dev/null 2>&1; then
    echo "Error: Docker daemon not running."
    exit 1
fi

if [ -n "${SANDY_INTEG_ONLY:-}" ] || [ -n "${SANDY_INTEG_SKIP:-}" ]; then
    info "Section selection active: ONLY='${SANDY_INTEG_ONLY:-}' SKIP='${SANDY_INTEG_SKIP:-}'"
    info "  (subset runs assume images are already built — a cold image build"
    info "   inside a selected section counts against SANDY_INTEG_TIMEOUT)"
fi

# Detect available credentials.
# Check env vars, well-known credential files, AND ~/.sandy/.secrets (the
# user-level secrets file that sandy itself reads at launch). Sandy loads
# .sandy/.secrets as KEY=VALUE pairs — we do the same here so integration
# tests see whatever the user has configured without requiring them to
# also export to the shell environment.
HAS_OPENAI_API_KEY=false
HAS_CODEX_OAUTH=false
HAS_GEMINI_API_KEY=false
HAS_GEMINI_OAUTH=false
HAS_CLAUDE=false
HAS_OPENCODE_OAUTH=false
HAS_XAI_API_KEY=false

# Source credentials before isolating SANDY_HOME (same file sandy reads).
# This is a safe KEY=VALUE file (no shell code) — sandy validates it against an
# allowlist, so we only extract the variables we care about.
if [ -f "$SANDY_HOME/.secrets" ]; then
    while IFS='=' read -r _key _val; do
        # Strip leading/trailing whitespace and skip comments/blanks
        _key="$(echo "$_key" | tr -d '[:space:]')"
        _val="$(echo "$_val" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
        [ -z "$_key" ] || [[ "$_key" == \#* ]] && continue
        case "$_key" in
            OPENAI_API_KEY)            [ -z "${OPENAI_API_KEY:-}" ]            && export OPENAI_API_KEY="$_val" ;;
            GEMINI_API_KEY)            [ -z "${GEMINI_API_KEY:-}" ]            && export GEMINI_API_KEY="$_val" ;;
            ANTHROPIC_API_KEY)         [ -z "${ANTHROPIC_API_KEY:-}" ]         && export ANTHROPIC_API_KEY="$_val" ;;
            CLAUDE_CODE_OAUTH_TOKEN)   [ -z "${CLAUDE_CODE_OAUTH_TOKEN:-}" ]   && export CLAUDE_CODE_OAUTH_TOKEN="$_val" ;;
            XAI_API_KEY)               [ -z "${XAI_API_KEY:-}" ]               && export XAI_API_KEY="$_val" ;;
        esac
    done < "$SANDY_HOME/.secrets"
fi

# Reuse only build-cache files, never the operator's features/config/sandboxes.
# Keep HOME unchanged so the normal OAuth credential discovery still works.
# The exported credentials above survive; no secrets file is copied.
_isolate_sandy_home

[ -n "${OPENAI_API_KEY:-}" ] && HAS_OPENAI_API_KEY=true
[ -n "${XAI_API_KEY:-}" ] && HAS_XAI_API_KEY=true
[ -f "$HOME/.codex/auth.json" ] && HAS_CODEX_OAUTH=true
[ -f "$HOME/.local/share/opencode/auth.json" ] && HAS_OPENCODE_OAUTH=true
[ -n "${GEMINI_API_KEY:-}" ] && HAS_GEMINI_API_KEY=true
# Gemini OAuth: check oauth_creds.json (≥0.30) and legacy tokens.json.
HAS_GEMINI_OAUTH=false
HAS_GEMINI_ADC=false
for _gtp in "$HOME/.gemini/oauth_creds.json" \
            "$HOME/.gemini/tokens.json"; do
    [ -f "$_gtp" ] && HAS_GEMINI_OAUTH=true && break
done
[ -f "$HOME/.config/gcloud/application_default_credentials.json" ] && HAS_GEMINI_ADC=true
# Claude: API key, OAuth token, credential file, or workload identity federation.
#
# WIF (#190) supplies NONE of the first three -- it hands the client a federation
# rule plus a short-lived identity token to exchange, and Claude Code resolves
# that itself. Without this branch the suite reported "no Anthropic credentials"
# and skipped every claude section while the workflow had authenticated
# perfectly: a GREEN run that tested nothing ("All 0 tests passed"). A skip is a
# legitimate outcome here, so nothing failed and the gap was invisible.
#
# The identity token is required as well as the rule id: the rule alone is just
# configuration, and an exchange cannot happen without an assertion to present.
# This branch is kept for an operator passing raw WIF vars straight through
# (lazy in-container exchange) -- it is no longer what the Integration workflow
# itself does (see ANTHROPIC_AUTH_TOKEN below), but it is still a valid way to
# supply Claude credentials to this suite.
# Provider-side API errors that mean "sandy did its job — the agent launched
# and REACHED the API — but the provider refused for account reasons". Sections
# SKIP on these rather than FAIL. One variable, because the same regex was
# previously pasted at every site and drifted as one: a real host ran dry of
# OpenAI credits and the resulting "You have no credits remaining" stream error
# matched nothing, failing two codex sections as if sandy were broken. It
# happened again with codex's "ERROR: Quota exceeded. Check your plan and
# billing details." (PR #391's integration run), hence the reversed phrasing.
# Deliberately tight: billing/quota/rate/auth phrasings only — never a bare
# "billing" or "error", which would mask genuine sandy faults that merely
# mention them.
_API_ERR_RE='HTTP error: [45][0-9][0-9]|[45][0-9][0-9] (Unauthorized|Forbidden|Too Many Requests)|rate.?limit|insufficient.?quota|no credits remaining|exceeded your current quota|quota exceeded'

HAS_CLAUDE_WIF=false
if [ -n "${ANTHROPIC_FEDERATION_RULE_ID:-}" ] && [ -n "${ANTHROPIC_IDENTITY_TOKEN:-}" ]; then
    HAS_CLAUDE_WIF=true
fi
# ANTHROPIC_AUTH_TOKEN: an already-exchanged Anthropic access token (bearer),
# eagerly minted host-side (test/ci-wif-access-token.sh) rather than exchanged
# lazily in-container from a WIF identity token. This is what the Integration
# workflow's WIF path forwards -- see docs/CI-KEYLESS-AUTH.md "Token lifetimes".
if [ -n "${ANTHROPIC_API_KEY:-}" ] || [ -n "${CLAUDE_CODE_OAUTH_TOKEN:-}" ] \
        || [ -n "${ANTHROPIC_AUTH_TOKEN:-}" ] \
        || [ -f "$HOME/.claude/.credentials.json" ] || [ "$HAS_CLAUDE_WIF" = true ]; then
    HAS_CLAUDE=true
fi

echo ""
info "Sandy Integration Tests"

# For test gating, each agent is available if ANY of its auth methods works.
HAS_CODEX=false
HAS_GEMINI=false
HAS_OPENCODE=false
HAS_GROK=false
[ "$HAS_OPENAI_API_KEY" = true ] || [ "$HAS_CODEX_OAUTH" = true ] && HAS_CODEX=true
[ "$HAS_GEMINI_API_KEY" = true ] || [ "$HAS_GEMINI_OAUTH" = true ] || [ "$HAS_GEMINI_ADC" = true ] && HAS_GEMINI=true
# OpenCode auth: either the OAuth file, or any provider API key the user has set
# (opencode reads ANTHROPIC_API_KEY, OPENAI_API_KEY, GEMINI_API_KEY natively).
[ "$HAS_OPENCODE_OAUTH" = true ] || [ -n "${ANTHROPIC_API_KEY:-}" ] || [ -n "${OPENAI_API_KEY:-}" ] || [ -n "${GEMINI_API_KEY:-}" ] && HAS_OPENCODE=true
# Grok auth: XAI_API_KEY (grok's headless-native path; host ~/.grok OAuth seeding
# is deferred, so the env/secrets key is the only gated auth for these tests).
[ "$HAS_XAI_API_KEY" = true ] && HAS_GROK=true

_label() { if [ "$1" = true ]; then printf "\033[0;32m✓\033[0m"; else printf "\033[0;31m✗\033[0m"; fi; }
_auth_detail() {
    local methods=()
    for pair in "$@"; do
        local name="${pair%%=*}" val="${pair#*=}"
        [ "$val" = true ] && methods+=("$name")
    done
    if [ "${#methods[@]}" -gt 0 ]; then
        printf "%s" "(${methods[*]})"
    else
        printf "none configured"
    fi
}

echo "  Codex:    $(_label $HAS_CODEX)  $(_auth_detail "api-key=$HAS_OPENAI_API_KEY" "oauth=$HAS_CODEX_OAUTH")"
echo "  Gemini:   $(_label $HAS_GEMINI)  $(_auth_detail "api-key=$HAS_GEMINI_API_KEY" "oauth=$HAS_GEMINI_OAUTH" "adc=$HAS_GEMINI_ADC")"
echo "  Claude:   $(_label $HAS_CLAUDE)  $(_auth_detail "wif=$HAS_CLAUDE_WIF" "auth-token=$([ -n "${ANTHROPIC_AUTH_TOKEN:-}" ] && echo true || echo false)" "api-key=$([ -n "${ANTHROPIC_API_KEY:-}" ] && echo true || echo false)" "oauth-token=$([ -n "${CLAUDE_CODE_OAUTH_TOKEN:-}" ] && echo true || echo false)" "credentials-file=$([ -f "$HOME/.claude/.credentials.json" ] && echo true || echo false)")"
echo "  OpenCode: $(_label $HAS_OPENCODE)  $(_auth_detail "anthropic-key=$([ -n "${ANTHROPIC_API_KEY:-}" ] && echo true || echo false)" "openai-key=$HAS_OPENAI_API_KEY" "gemini-key=$HAS_GEMINI_API_KEY" "oauth=$HAS_OPENCODE_OAUTH")"
echo "  Grok:     $(_label $HAS_GROK)  $(_auth_detail "api-key=$HAS_XAI_API_KEY")"
echo ""

# --- fail closed when a credential was INTENDED but did not arrive ----------
# The #196 class of false green, seen again in run 32681634083: the Integration
# workflow announced "auth: workload identity federation", the exchange silently
# produced nothing, Claude came up "none configured", every claude section
# skipped cleanly, and the run went GREEN having tested nothing.
#
# Skipping is the right behavior when no credential was intended -- that is what
# keeps this suite useful on a repo with no secrets. It is a FALSE GREEN when one
# was. The two cases are indistinguishable from inside the suite, so the operator
# declares the intent: SANDY_INTEG_REQUIRE_CLAUDE=1 means "a claude credential is
# expected", which turns a silent skip into a hard failure that names the cause.
#
# Checked AFTER the banner prints, so the log shows the full credential table
# first -- the table is the diagnosis, the error is just the verdict.
# >>> SANDY_REQUIRE_CLAUDE_GUARD (extracted verbatim by run-tests.sh §104)
if [ "${SANDY_INTEG_REQUIRE_CLAUDE:-0}" = "1" ] && [ "$HAS_CLAUDE" != true ]; then
    printf "\033[0;31mSANDY_INTEG_REQUIRE_CLAUDE=1, but no claude credential is configured.\033[0m\n"
    printf "This run would have skipped every claude section and reported success.\n"
    printf "Refusing to report a green run that tested nothing (see the table above).\n"
    exit 1
fi
# <<< SANDY_REQUIRE_CLAUDE_GUARD

_all_true=true
for _v in $HAS_CODEX $HAS_GEMINI $HAS_CLAUDE $HAS_OPENCODE $HAS_GROK; do
    [ "$_v" = true ] || _all_true=false
done

if [ "$_all_true" = false ]; then
    printf "\033[0;33mSome credentials are missing — affected tests will be skipped.\033[0m\n"
    printf "Enter \033[1ms\033[0m for setup help, or press \033[1mEnter\033[0m to continue: "
    read -r _choice </dev/tty || _choice=""
    echo ""
    if [ "$_choice" = "s" ] || [ "$_choice" = "S" ]; then
        echo ""
        echo "  Missing credentials — how to fix:"
        echo ""
        if [ "$HAS_CODEX" = false ]; then
            echo "  CODEX (need at least one):"
            echo "    export OPENAI_API_KEY=\"sk-...\"       # https://platform.openai.com/api-keys"
            echo "    codex login                          # creates ~/.codex/auth.json"
            echo ""
        fi
        if [ "$HAS_GEMINI" = false ]; then
            echo "  GEMINI (need at least one):"
            echo "    export GEMINI_API_KEY=\"AI...\"       # https://aistudio.google.com/apikey"
            echo "    gemini auth                          # creates ~/.gemini/oauth_creds.json"
            echo "    gcloud auth application-default login # Google ADC"
            echo ""
        fi
        if [ "$HAS_CLAUDE" = false ]; then
            echo "  CLAUDE (need at least one):"
            echo "    export ANTHROPIC_API_KEY=\"sk-ant-...\"  # Anthropic API key"
            echo "    export CLAUDE_CODE_OAUTH_TOKEN=\"...\"   # long-lived OAuth token"
            echo "    claude                                  # interactive login → ~/.claude/.credentials.json"
            echo ""
        fi
        if [ "$HAS_OPENCODE" = false ]; then
            echo "  OPENCODE (provider-agnostic — any of these works):"
            echo "    export ANTHROPIC_API_KEY=\"sk-ant-...\"   # opencode reads natively"
            echo "    export OPENAI_API_KEY=\"sk-...\""
            echo "    export GEMINI_API_KEY=\"AI...\""
            echo "    opencode auth login                     # OAuth → ~/.local/share/opencode/auth.json"
            echo ""
        fi
        if [ "$HAS_GROK" = false ]; then
            echo "  GROK (xAI Grok Build):"
            echo "    export XAI_API_KEY=\"xai-...\"           # https://console.x.ai"
            echo ""
        fi
        echo "  To persist credentials, add them to ~/.sandy/.secrets (one per line):"
        echo "    OPENAI_API_KEY=sk-..."
        echo "    GEMINI_API_KEY=AI..."
        echo "    CLAUDE_CODE_OAUTH_TOKEN=..."
        echo "  This file is auto-read by both sandy and these tests."
        echo ""
        printf "Set the missing credentials and re-run, or press \033[1mEnter\033[0m to continue: "
        read -r _choice2 </dev/tty || _choice2=""
        echo ""
    fi
fi

# ============================================================
# ============================================================
# Image warm-up — hoist cold `docker build` out of the timed tests.
# ============================================================
# The per-test timeout (SANDY_INTEG_TIMEOUT, default 300s) exists to bound an
# agent TURN, not a multi-minute image build. Any change to the base Dockerfile
# invalidates EVERY image, so the next run would otherwise rebuild the whole
# stack inside whichever test happened to trigger it first. That is exactly how
# the bookworm->trixie migration produced three unrelated-looking failures:
# section 15b died with SIGALRM mid `apt-get install` on the base image, and the
# codex launch blew its 300s budget building base+proxy+codex before codex ever
# ran (so: no answer -> test failed, and no sandbox dir yet -> a second test
# failed). None of it was an agent bug.
#
# Building up front under a generous timeout means per-test timeouts only ever
# cover the agent turn, and the timing table separates build cost from test
# cost. Production freshness checks run once per image; a present but stale
# image is rebuilt here before an agent turn starts its shorter timeout.
#   Skip with SANDY_INTEG_NO_WARM=1; timeout via SANDY_INTEG_BUILD_TIMEOUT.
if [ "${SANDY_INTEG_NO_WARM:-0}" != "1" ]; then
    _warm_start=$SECONDS
    _warm_built=0
    info "Warming agent images (cold builds hoisted out of timed tests)..."
    # Generous build timeout for this phase only; restored afterwards so the
    # per-test budget is untouched.
    _warm_old_timeout="${SANDY_INTEG_TIMEOUT:-}"
    export SANDY_INTEG_TIMEOUT="${SANDY_INTEG_BUILD_TIMEOUT:-1800}"
    _warm_one() { # $1=flag $2=agent $3=image
        [ "$1" = true ] || return 0
        info "  validating/building $3 ..."
        ensure_image_built "$2" "$3" || warn "  warm-up: $3 did not build; its tests will build it inline"
        _warm_built=$(( _warm_built + 1 ))
    }
    _warm_one "$HAS_CLAUDE"   claude   sandy-claude-code
    _warm_one "$HAS_CODEX"    codex    sandy-codex
    _warm_one "$HAS_GEMINI"   gemini   sandy-gemini-cli
    _warm_one "$HAS_OPENCODE" opencode sandy-opencode
    _warm_one "$HAS_GROK"     grok     sandy-grok
    # sandy-full (the multi-agent superset) is only exercised by the combo
    # section, which needs two credentialed agents to be meaningful.
    _warm_n=0
    for _f in "$HAS_CLAUDE" "$HAS_CODEX" "$HAS_GEMINI" "$HAS_OPENCODE" "$HAS_GROK"; do
        [ "$_f" = true ] && _warm_n=$(( _warm_n + 1 ))
    done
    [ "$_warm_n" -ge 2 ] && _warm_one true claude,gemini sandy-full
    if [ -n "$_warm_old_timeout" ]; then
        export SANDY_INTEG_TIMEOUT="$_warm_old_timeout"
    else
        unset SANDY_INTEG_TIMEOUT
    fi
    _warm_dur=$(( SECONDS - _warm_start ))
    if [ "$_warm_built" -gt 0 ]; then
        info "  warm-up built $_warm_built image(s) in ${_warm_dur}s"
    else
        info "  all images already present (${_warm_dur}s)"
    fi
    # Record as a pseudo-section so build cost shows in the timing table without
    # being selectable (a deselected warm-up would defeat the purpose).
    _SEC_IDS[_SEC_COUNT]="0"
    _SEC_TITLES[_SEC_COUNT]="0. Image warm-up (${_warm_built} built)"
    _SEC_TIMES[_SEC_COUNT]="$_warm_dur"
    _SEC_STATES[_SEC_COUNT]="run"
    _SEC_COUNT=$(( _SEC_COUNT + 1 ))
fi

section "1. Feature guards: moved to run-tests.sh §222 (host group)"
# ============================================================
# The 13 guard checks that stood here needed neither Docker nor credentials,
# and asserted only the error text. They run on every PR now as run-tests.sh
# §222, which also asserts that each guard STOPS the launch (no image or
# container work after it). The number stays, and naming it in
# SANDY_INTEG_ONLY reports a skip: a run that selects only moved checks must
# not end "All 0 tests passed". A run that did not ask for it just says where
# the checks went, so the usual skip count is unchanged.
_moved_to_host() {  # $1 section id, $2 what moved and where
    if [ -n "${SANDY_INTEG_ONLY:-}" ] && _section_in_list "$1" "$SANDY_INTEG_ONLY"; then
        skip "$2 (selected, but it runs only in the host group: bash test/run-tests.sh --host-only)"
    else
        info "   $2"
    fi
}
if [ "$_SECTION_ON" = true ]; then
    _moved_to_host 1 "§1 feature guards moved to run-tests.sh §222"
fi  # section 1
# ============================================================
section "2. Codex — image build and headless response"
# ============================================================
if [ "$_SECTION_ON" = true ]; then

if [ "$HAS_OPENAI_API_KEY" = true ]; then
    setup_project codex "integ-codex"

    # #429: pin the auth mode. This section tests the api-key path, and a
    # SANDY_CODEX_AUTH=oauth in the maintainer's ~/.sandy/config (this runner
    # uses the real $SANDY_HOME) would otherwise withhold the key and run the
    # section on whatever OAuth credential the host has. Env beats config.
    _out="$(run_sandy_headless "OPENAI_API_KEY=$OPENAI_API_KEY" "SANDY_CODEX_AUTH=api_key" -- -p "reply with exactly one word: pineapple")" && _headless_rc=0 || _headless_rc=$?
    _exit=$_headless_rc

    # Image should exist after first run
    if docker image inspect sandy-codex &>/dev/null; then
        pass "sandy-codex image exists after build"
    else
        fail "sandy-codex image exists after build"
    fi

    # Positive check first: codex must have produced the requested word.
    # codex 0.139+ logs retryable ERROR lines on stderr — its experimental
    # Responses-websocket transport can 401 with a plain API key before
    # falling back to HTTPS and succeeding (openai/codex#19821, #15492) — so
    # matching bare "error" is a false positive when the session as a whole
    # works. Mirror the gemini treatment (§8): pass on the answer; a codex
    # *API* error (401/403/429/quota) means sandy did its job — it launched
    # codex and codex reached the API — so SKIP rather than FAIL. Empty
    # output or anything else is still sandy's responsibility → FAIL.
    # (strip the echoed prompt line — codex exec prints the prompt in its
    # transcript, which would otherwise satisfy the positive check)
    if _headless_answer "$_headless_rc" pineapple "$_out"; then
        pass "codex headless responds without errors"
    elif [ "$_headless_rc" -lt 124 ] && [ -n "$_out" ] \
         && echo "$_out" | grep -qiE "$_API_ERR_RE"; then
        skip "codex headless responds without errors — codex API error, not a sandy fault ($(echo "$_out" | grep -oiE "$_API_ERR_RE" | head -1))"
    else
        fail "codex headless responds without errors"
        if [ -z "$_out" ]; then
            echo "    (empty output — codex produced nothing; sandy launch/credential issue)" >&2
        else
            echo "    (no 'pineapple' in output and no recognizable API error; tail: $(echo "$_out" | tail -4 | tr '\n' ' '))" >&2
        fi
    fi

    # Check for Landlock specifically
    if echo "$_out" | grep -qi "landlock"; then
        fail "no Landlock errors in codex output"
    else
        pass "no Landlock errors in codex output"
    fi

    resolve_sandbox
    if _headless_answer "$_headless_rc" pineapple "$_out"; then check_codex_activity; fi

    if [ -n "$SANDBOX_DIR" ] && [ -d "$SANDBOX_DIR" ]; then
        # Config.toml seeding
        _cfg="$SANDBOX_DIR/codex/config.toml"
        if [ -f "$_cfg" ]; then
            pass "codex/config.toml exists in sandbox"

            if grep -q 'sandbox_mode = "danger-full-access"' "$_cfg"; then
                pass "config.toml contains sandbox_mode = danger-full-access"
            else
                fail "config.toml contains sandbox_mode = danger-full-access"
            fi

            _hide_count="$(grep -cE '^(hide_|"hide)' "$_cfg" || echo 0)"
            if [ "$_hide_count" -ge 5 ]; then
                pass "config.toml has all 5 hide keys ($_hide_count found)"
            else
                fail "config.toml has all 5 hide keys (only $_hide_count found)"
            fi

            _proj_count="$(grep -c '^\[projects\.' "$_cfg" || echo 0)"
            if [ "$_proj_count" -ge 1 ]; then
                pass "config.toml has trust entry for workspace"
            else
                fail "config.toml has trust entry for workspace"
            fi
        else
            fail "codex/config.toml exists in sandbox"
        fi

        # Idempotency: run again and check trust entry isn't duplicated
        run_sandy_headless "OPENAI_API_KEY=$OPENAI_API_KEY" "SANDY_CODEX_AUTH=api_key" -- -p "reply one word: test" >/dev/null 2>&1 || fail "headless fixture launch failed (see launch logs)"
        _proj_count="$(grep -c '^\[projects\.' "$_cfg" 2>/dev/null || echo 0)"
        if [ "$_proj_count" -eq 1 ]; then
            pass "trust entry idempotent on relaunch (count=$_proj_count)"
        else
            fail "trust entry idempotent on relaunch (count=$_proj_count)"
        fi

        # Sandbox forcing: delete config.toml, relaunch, verify it's re-seeded
        rm -f "$_cfg"
        _out="$(run_sandy_headless "OPENAI_API_KEY=$OPENAI_API_KEY" "SANDY_CODEX_AUTH=api_key" -- -p "reply one word: test")" && _headless_rc=0 || _headless_rc=$?
        if [ -f "$_cfg" ]; then
            pass "config.toml re-seeded after deletion"
        else
            fail "config.toml re-seeded after deletion"
        fi
        if echo "$_out" | grep -qi "landlock"; then
            fail "no Landlock errors after config.toml deletion (belt-and-suspenders)"
        else
            pass "no Landlock errors after config.toml deletion (belt-and-suspenders)"
        fi

        # Verify no cross-agent subdirs were created
        if [ ! -d "$SANDBOX_DIR/claude" ] && [ ! -d "$SANDBOX_DIR/gemini" ]; then
            pass "codex sandbox has no claude/ or gemini/ subdirs"
        else
            fail "codex sandbox has no claude/ or gemini/ subdirs"
        fi
    else
        fail "sandbox directory exists for codex project"
    fi
else
    skip "codex image build and headless (no OPENAI_API_KEY)"
fi

# (Section 3 removed — CODEX_API_KEY aliasing was dropped; codex uses OPENAI_API_KEY natively)

fi  # section 2
# ============================================================
section "4. Codex — in-container checks (sandy-codex image)"
# ============================================================
if [ "$_SECTION_ON" = true ]; then

if ensure_image_built codex sandy-codex; then
    # Check codex is on PATH
    _ver="$(docker run --rm --entrypoint bash sandy-codex -c 'codex --version 2>/dev/null || echo MISSING')"
    if [ "$_ver" != "MISSING" ] && [ -n "$_ver" ]; then
        pass "codex binary on PATH in sandy-codex image (v$_ver)"
    else
        fail "codex binary on PATH in sandy-codex image"
    fi

    # Check version file
    _vfile="$(docker run --rm --entrypoint cat sandy-codex /opt/codex/.version 2>/dev/null || true)"
    if [ -n "$_vfile" ]; then
        pass "/opt/codex/.version populated ($_vfile)"
    else
        fail "/opt/codex/.version populated"
    fi

    # Check node is available (needed for npm install)
    _node="$(docker run --rm --entrypoint bash sandy-codex -c 'node --version 2>/dev/null || echo MISSING')"
    if [ "$_node" != "MISSING" ]; then
        pass "node available in sandy-codex image ($_node)"
    else
        fail "node available in sandy-codex image"
    fi

    # Check synthkit is installed
    _sk="$(docker run --rm --entrypoint bash sandy-codex -c 'command -v md2pdf && echo OK || echo MISSING')"
    if echo "$_sk" | grep -q "OK"; then
        pass "synthkit (md2pdf) available in sandy-codex image"
    else
        fail "synthkit (md2pdf) available in sandy-codex image"
    fi

    # Check WeasyPrint works via synthkit's isolated venv (uv tool install
    # puts weasyprint in /opt/uv-tools/, not the system Python).
    _wp="$(docker run --rm --entrypoint bash sandy-codex -c 'echo "# test" | md2html /dev/stdin 2>&1 && echo OK || echo MISSING')"
    if echo "$_wp" | grep -q "OK"; then
        pass "WeasyPrint functional in sandy-codex image (md2html)"
    else
        fail "WeasyPrint functional in sandy-codex image (md2html)"
    fi
else
    fail "codex in-container checks (failed to build sandy-codex image)"
fi

fi  # section 4
# ============================================================
section "5. Gemini — image build and headless response"
# ============================================================
if [ "$_SECTION_ON" = true ]; then

if [ "$HAS_GEMINI" = true ]; then
    setup_project gemini "integ-gemini"

    # Pass GEMINI_API_KEY if available; otherwise let sandy detect OAuth/ADC.
    _gemini_env=()
    [ -n "${GEMINI_API_KEY:-}" ] && _gemini_env+=("GEMINI_API_KEY=$GEMINI_API_KEY")
    _out="$(run_sandy_headless "${_gemini_env[@]+"${_gemini_env[@]}"}" -- -p "reply with exactly one word: banana")" && _headless_rc=0 || _headless_rc=$?
    if docker image inspect sandy-gemini-cli &>/dev/null; then
        pass "sandy-gemini-cli image exists after build"
    else
        fail "sandy-gemini-cli image exists after build"
    fi

    if _headless_answer "$_headless_rc" banana "$_out"; then
        pass "gemini headless responds without errors"
    else
        fail "gemini headless responds without errors"
    fi

    resolve_sandbox
    if [ -n "$SANDBOX_DIR" ] && [ -d "$SANDBOX_DIR/gemini" ]; then
        pass "sandbox has gemini/ subdir"
    else
        fail "sandbox has gemini/ subdir"
    fi

    # Verify no cross-agent subdirs were created
    if [ -n "$SANDBOX_DIR" ] && [ ! -d "$SANDBOX_DIR/claude" ] && [ ! -d "$SANDBOX_DIR/codex" ]; then
        pass "gemini sandbox has no claude/ or codex/ subdirs"
    else
        fail "gemini sandbox has no claude/ or codex/ subdirs"
    fi
else
    skip "gemini image build and headless (no Gemini credentials)"
fi

fi  # section 5
# ============================================================
section "6. Gemini — in-container checks (sandy-gemini-cli image)"
# ============================================================
if [ "$_SECTION_ON" = true ]; then

if ensure_image_built gemini sandy-gemini-cli; then
    _ver="$(docker run --rm --entrypoint bash sandy-gemini-cli -c 'gemini --version 2>/dev/null || echo MISSING')"
    if [ "$_ver" != "MISSING" ] && [ -n "$_ver" ]; then
        pass "gemini binary on PATH in sandy-gemini-cli image"
    else
        fail "gemini binary on PATH in sandy-gemini-cli image"
    fi

    _node="$(docker run --rm --entrypoint bash sandy-gemini-cli -c 'node --version 2>/dev/null || echo MISSING')"
    if [ "$_node" != "MISSING" ]; then
        pass "node available in sandy-gemini-cli image ($_node)"
    else
        fail "node available in sandy-gemini-cli image"
    fi

    _sk="$(docker run --rm --entrypoint bash sandy-gemini-cli -c 'command -v md2pdf && echo OK || echo MISSING')"
    if echo "$_sk" | grep -q "OK"; then
        pass "synthkit (md2pdf) available in sandy-gemini-cli image"
    else
        fail "synthkit (md2pdf) available in sandy-gemini-cli image"
    fi

    _wp="$(docker run --rm --entrypoint bash sandy-gemini-cli -c 'echo "# test" | md2html /dev/stdin 2>&1 && echo OK || echo MISSING')"
    if echo "$_wp" | grep -q "OK"; then
        pass "WeasyPrint functional in sandy-gemini-cli image (md2html)"
    else
        fail "WeasyPrint functional in sandy-gemini-cli image (md2html)"
    fi
else
    fail "gemini in-container checks (failed to build sandy-gemini-cli image)"
fi

fi  # section 6
# ============================================================
section "7. Claude — headless regression"
# ============================================================
if [ "$_SECTION_ON" = true ]; then

if [ "$HAS_CLAUDE" = true ]; then
    setup_project claude "integ-claude"

    # Canonical default-model test: the ONE launch in this suite that
    # deliberately opts OUT of the Haiku pin above, so the DEFAULT Claude
    # model path is still exercised end to end.
    _out="$(run_sandy_headless ${_DEFAULT_MODEL_ENV[@]+"${_DEFAULT_MODEL_ENV[@]}"} -- -p "reply with exactly one word: cherry")" && _headless_rc=0 || _headless_rc=$?
    # Image should exist after first run
    if docker image inspect sandy-claude-code &>/dev/null; then
        pass "sandy-claude-code image exists after build"
    else
        fail "sandy-claude-code image exists after build"
    fi

    _claude_ok=false
    if _headless_answer "$_headless_rc" cherry "$_out"; then
        pass "claude headless responds without errors"
        _claude_ok=true
    else
        fail "claude headless responds without errors"
        # Show first few lines of output for debugging
        echo "    (output was: $(echo "$_out" | head -3 | tr '\n' ' '))" >&2
    fi

    resolve_sandbox
    if [ "$_claude_ok" = true ]; then
        if [ -n "$SANDBOX_DIR" ] && [ -d "$SANDBOX_DIR/claude" ]; then
            pass "sandbox has claude/ subdir (v1.5 layout)"
        else
            fail "sandbox has claude/ subdir (v1.5 layout)"
            echo "    (SANDBOX_DIR=$SANDBOX_DIR, contents: $(ls "$SANDBOX_DIR" 2>/dev/null | tr '\n' ' '))" >&2
        fi

        # settings.json should NOT be at top level
        if [ -n "$SANDBOX_DIR" ] && [ ! -f "$SANDBOX_DIR/settings.json" ]; then
            pass "no settings.json at sandbox top level (v1.5 layout)"
        else
            fail "no settings.json at sandbox top level (v1.5 layout)"
        fi

        # Verify no cross-agent subdirs were created
        if [ -n "$SANDBOX_DIR" ] && [ ! -d "$SANDBOX_DIR/gemini" ] && [ ! -d "$SANDBOX_DIR/codex" ]; then
            pass "claude sandbox has no gemini/ or codex/ subdirs"
        else
            fail "claude sandbox has no gemini/ or codex/ subdirs"
        fi

        # SANDY_CLAUDE_ACTIVITY (default on): the hooks live in the POLICY
        # settings, which no in-sandbox test can exercise (/etc/claude-code is
        # mounted read-only there). This launch is the proof that Claude Code
        # runs them: one session went working, then idle, in this sandbox.
        _act_res="$(python3 - "$SANDBOX_DIR" <<'PY'
import json, os, sys
d = os.path.join(sys.argv[1], "claude", "activity")
try:
    names = sorted(n for n in os.listdir(d) if n.startswith("activity-") and n.endswith(".jsonl"))
    lines = [json.loads(x) for n in names for x in open(os.path.join(d, n)) if x.strip()]
except (OSError, ValueError) as e:
    print("unreadable: %s" % e); sys.exit(0)
for sid in {l.get("session_id") for l in lines}:
    seq = [(l.get("event"), l.get("state")) for l in lines if l.get("session_id") == sid]
    if ("UserPromptSubmit", "working") in seq and ("Stop", "idle") in seq[seq.index(("UserPromptSubmit", "working")):]:
        if lines[-1].get("sandbox") == os.path.basename(sys.argv[1].rstrip("/")):
            print("ok"); sys.exit(0)
print("no session went working then idle: %s" % [(l.get("event"), l.get("state"), l.get("sandbox")) for l in lines][-8:])
PY
)"
        if [ "$_act_res" = ok ]; then
            pass "claude/activity/ records the headless turn (working, then idle) via the policy-settings hooks"
        else
            fail "claude/activity/ records the headless turn (working, then idle) via the policy-settings hooks"
            echo "    ($_act_res)" >&2
        fi
    else
        skip "sandbox layout checks (claude session failed)"
    fi
else
    skip "claude headless regression (no Anthropic credentials)"
fi

fi  # section 7
# ============================================================
section "7b. Claude — in-container checks (sandy-claude-code image)"
# ============================================================
if [ "$_SECTION_ON" = true ]; then

if ensure_image_built claude sandy-claude-code; then
    _ver="$(docker run --rm --entrypoint bash sandy-claude-code -c 'claude --version 2>/dev/null || echo MISSING')"
    if [ "$_ver" != "MISSING" ] && [ -n "$_ver" ]; then
        pass "claude binary on PATH in sandy-claude-code image (v$_ver)"
    else
        fail "claude binary on PATH in sandy-claude-code image"
    fi

    _node="$(docker run --rm --entrypoint bash sandy-claude-code -c 'node --version 2>/dev/null || echo MISSING')"
    if [ "$_node" != "MISSING" ]; then
        pass "node available in sandy-claude-code image ($_node)"
    else
        fail "node available in sandy-claude-code image"
    fi

    _sk="$(docker run --rm --entrypoint bash sandy-claude-code -c 'command -v md2pdf && echo OK || echo MISSING')"
    if echo "$_sk" | grep -q "OK"; then
        pass "synthkit (md2pdf) available in sandy-claude-code image"
    else
        fail "synthkit (md2pdf) available in sandy-claude-code image"
    fi

    _wp="$(docker run --rm --entrypoint bash sandy-claude-code -c 'echo "# test" | md2html /dev/stdin 2>&1 && echo OK || echo MISSING')"
    if echo "$_wp" | grep -q "OK"; then
        pass "WeasyPrint functional in sandy-claude-code image (md2html)"
    else
        fail "WeasyPrint functional in sandy-claude-code image (md2html)"
    fi
else
    fail "claude in-container checks (failed to build sandy-claude-code image)"
fi

fi  # section 7b
# ============================================================
section "8. Cross-agent regression"
# ============================================================
if [ "$_SECTION_ON" = true ]; then

# If we have both claude and codex keys, verify switching agents
# on the same project dir works without cross-contamination.
if [ "$HAS_CLAUDE" = true ] && [ "$HAS_OPENAI_API_KEY" = true ]; then
    setup_project codex "integ-switch"

    # Start as codex. Same positive-check-first logic as §2: codex 0.139+
    # logs retryable websocket-401 ERROR lines before its HTTPS fallback
    # succeeds, so bare "error" matching is a false positive; a real codex
    # API error is skipped (not sandy's fault), anything else fails.
    _out="$(run_sandy_headless "OPENAI_API_KEY=$OPENAI_API_KEY" "SANDY_CODEX_AUTH=api_key" -- -p "reply one word: first")" && _headless_rc=0 || _headless_rc=$?
    if _headless_answer "$_headless_rc" first "$_out"; then
        pass "codex session works in switch test"
    elif [ "$_headless_rc" -lt 124 ] && [ -n "$_out" ] \
         && echo "$_out" | grep -qiE "$_API_ERR_RE"; then
        skip "codex session works in switch test — codex API error, not a sandy fault ($(echo "$_out" | grep -oiE "$_API_ERR_RE" | head -1))"
    else
        fail "codex session works in switch test"
        if [ -z "$_out" ]; then
            echo "    (empty output — codex produced nothing; sandy launch/credential issue)" >&2
        else
            echo "    (no 'first' in output and no recognizable API error; tail: $(echo "$_out" | tail -4 | tr '\n' ' '))" >&2
        fi
    fi

    # Switch to claude
    echo "SANDY_AGENT=claude" > "$PROJECT_DIR/.sandy/config"
    _out="$(run_sandy_headless -- -p "reply one word: second")" && _headless_rc=0 || _headless_rc=$?
    if _headless_answer "$_headless_rc" second "$_out"; then
        pass "claude session works after switching from codex"
    else
        fail "claude session works after switching from codex"
    fi

    resolve_sandbox
elif [ "$HAS_CLAUDE" = true ] && [ "$HAS_GEMINI" = true ]; then
    setup_project gemini "integ-switch"

    _gemini_env=()
    [ -n "${GEMINI_API_KEY:-}" ] && _gemini_env+=("GEMINI_API_KEY=$GEMINI_API_KEY")
    _out="$(run_sandy_headless "${_gemini_env[@]+"${_gemini_env[@]}"}" -- -p "reply one word: first")" && _headless_rc=0 || _headless_rc=$?
    # Positive check: model must have responded with the requested word.
    # Negative check: only sandy-level/flag-level failures, NOT bare "error" —
    # gemini-cli logs an _ApiError stack trace on transient 503s before its
    # own retry-with-backoff succeeds, and matching that as "error" here is a
    # false positive (the session as a whole still works).
    # A gemini *API* error (4xx/5xx, "critical error", 503/quota) means sandy did
    # its job — it launched gemini and gemini reached the API — and gemini's own
    # backend failed. That's not a sandy regression, so SKIP rather than FAIL
    # (a red suite on a transient Google API blip is a false alarm). A sandy-level
    # failure (empty output = didn't launch, or a flag-translation error) still
    # FAILS, because those are sandy's responsibility.
    if _headless_answer "$_headless_rc" first "$_out"; then
        pass "gemini session works in switch test"
    elif [ "$_headless_rc" -lt 124 ] && [ -n "$_out" ] \
         && ! echo "$_out" | grep -qi "unknown flag" \
         && echo "$_out" | grep -qiE 'status: *[45][0-9][0-9]|critical error|503|500|RESOURCE_EXHAUSTED|quota|UNAVAILABLE|rate.?limit'; then
        skip "gemini session works in switch test — gemini API error, not a sandy fault ($(echo "$_out" | grep -oiE 'status: *[0-9]+|critical error|RESOURCE_EXHAUSTED|quota|UNAVAILABLE|rate.?limit' | head -1))"
    else
        fail "gemini session works in switch test"
        if [ -z "$_out" ]; then
            echo "    (empty output — gemini produced nothing; sandy launch/credential issue)" >&2
        elif echo "$_out" | grep -qi "unknown flag"; then
            echo "    (flag-translation error — real sandy bug: $(echo "$_out" | grep -i 'unknown flag' | head -1))" >&2
        else
            echo "    (responded but without 'first' and no recognizable API error: $(echo "$_out" | tail -4 | tr '\n' ' '))" >&2
        fi
    fi

    echo "SANDY_AGENT=claude" > "$PROJECT_DIR/.sandy/config"
    _out="$(run_sandy_headless -- -p "reply one word: second")" && _headless_rc=0 || _headless_rc=$?
    if _headless_answer "$_headless_rc" second "$_out"; then
        pass "claude session works after switching from gemini"
    else
        fail "claude session works after switching from gemini"
    fi

    resolve_sandbox
else
    skip "cross-agent regression (need at least 2 sets of credentials)"
fi

fi  # section 8
# ============================================================
section "9. Codex — OAuth read-only mount"
# ============================================================
if [ "$_SECTION_ON" = true ]; then

if [ "$HAS_CODEX_OAUTH" = true ]; then
    setup_project codex "integ-codex-oauth"
    # Unset the API key and pin oauth (#429), so the OAuth path is what runs
    # regardless of a SANDY_CODEX_AUTH in the maintainer's ~/.sandy/config.
    _out="$(run_sandy_headless "OPENAI_API_KEY=" "SANDY_CODEX_AUTH=oauth" -- -p "reply one word: test")" && _headless_rc=0 || _headless_rc=$?
    if _headless_answer "$_headless_rc" test "$_out"; then
        pass "codex OAuth session returns the requested answer"
    else
        fail "codex OAuth session did not complete (exit=$_headless_rc; see launch logs)"
    fi

    resolve_sandbox
    if _headless_answer "$_headless_rc" test "$_out"; then check_codex_activity; fi
else
    skip "codex OAuth read-only mount (no ~/.codex/auth.json)"
fi

fi  # section 9
# ============================================================
section "10. Gemini — OAuth path"
# ============================================================
if [ "$_SECTION_ON" = true ]; then

if [ "$HAS_GEMINI_OAUTH" = true ]; then
    setup_project gemini "integ-gemini-oauth"
    # Verify the OAuth path even when GEMINI_API_KEY is set in the harness env
    # (§5/§6 rely on it). Force the OAuth probe with SANDY_GEMINI_AUTH=oauth — which
    # makes load_gemini_credentials skip the api-key branch entirely — and empty the
    # key for this one invocation so it can't shadow OAuth in-container. This lets
    # BOTH gemini auth modes be verified in a single suite run.
    _out="$(run_sandy_headless "GEMINI_API_KEY=" "SANDY_GEMINI_AUTH=oauth" -- -p "reply one word: test")" && _headless_rc=0 || _headless_rc=$?
    if _headless_answer "$_headless_rc" test "$_out"; then
        pass "gemini OAuth session returns the requested answer"
    else
        fail "gemini OAuth session did not complete (exit=$_headless_rc; see launch logs)"
    fi

    resolve_sandbox
else
    skip "gemini OAuth (no ~/.gemini/oauth_creds.json or tokens.json)"
fi

fi  # section 10
# ============================================================
section "11. OpenCode — image build and headless response"
# ============================================================
if [ "$_SECTION_ON" = true ]; then

if [ "$HAS_OPENCODE" = true ]; then
    setup_project opencode "integ-opencode"

    # Pair a model with an available credential instead of accepting an
    # arbitrary built-in default (which may be a different provider).
    _oc_model="$(_configure_opencode_smoke)"
    _env_args=()
    [ -n "$_oc_model" ] && _env_args+=("OPENCODE_MODEL=$_oc_model")
    [ -n "${ANTHROPIC_API_KEY:-}" ] && _env_args+=("ANTHROPIC_API_KEY=$ANTHROPIC_API_KEY")
    [ -n "${OPENAI_API_KEY:-}" ]    && _env_args+=("OPENAI_API_KEY=$OPENAI_API_KEY")
    [ -n "${GEMINI_API_KEY:-}" ]    && _env_args+=("GEMINI_API_KEY=$GEMINI_API_KEY")
    _out="$(run_sandy_headless "${_env_args[@]}" -- -p "reply with exactly one word: pineapple")" && _headless_rc=0 || _headless_rc=$?
    if docker image inspect sandy-opencode &>/dev/null; then
        pass "sandy-opencode image exists after build"
    else
        fail "sandy-opencode image exists after build"
    fi

    if _headless_answer "$_headless_rc" pineapple "$_out"; then
        pass "opencode headless responds without errors"
    else
        fail "opencode headless responds without errors"
    fi

    resolve_sandbox

    if [ -n "$SANDBOX_DIR" ] && [ -d "$SANDBOX_DIR" ]; then
        # Sandbox layout: config + share subdirs under opencode/
        if [ -d "$SANDBOX_DIR/opencode/config" ]; then
            pass "opencode/config dir exists in sandbox"
        else
            fail "opencode/config dir exists in sandbox"
        fi
        if [ -d "$SANDBOX_DIR/opencode/share" ]; then
            pass "opencode/share dir exists in sandbox"
        else
            fail "opencode/share dir exists in sandbox"
        fi
        # No cross-agent contamination
        if [ ! -d "$SANDBOX_DIR/claude" ] && [ ! -d "$SANDBOX_DIR/codex" ] && [ ! -d "$SANDBOX_DIR/gemini" ]; then
            pass "opencode sandbox has no claude/, codex/, or gemini/ subdirs"
        else
            fail "opencode sandbox has no claude/, codex/, or gemini/ subdirs"
        fi
    else
        fail "sandbox directory exists for opencode project"
    fi
else
    skip "opencode image build and headless (no provider key or OAuth file)"
fi

fi  # section 11
# ============================================================
section "12. OpenCode — in-container checks (sandy-opencode image)"
# ============================================================
if [ "$_SECTION_ON" = true ]; then

if ensure_image_built opencode sandy-opencode; then
    _ver="$(docker run --rm --entrypoint bash sandy-opencode -c 'opencode --version 2>/dev/null || echo MISSING')"
    if [ "$_ver" != "MISSING" ] && [ -n "$_ver" ]; then
        pass "opencode binary on PATH in sandy-opencode image (v$_ver)"
    else
        fail "opencode binary on PATH in sandy-opencode image"
    fi

    _vfile="$(docker run --rm --entrypoint cat sandy-opencode /opt/opencode/.version 2>/dev/null || true)"
    if [ -n "$_vfile" ]; then
        pass "/opt/opencode/.version populated ($_vfile)"
    else
        fail "/opt/opencode/.version populated"
    fi

    _node="$(docker run --rm --entrypoint bash sandy-opencode -c 'node --version 2>/dev/null || echo MISSING')"
    if [ "$_node" != "MISSING" ]; then
        pass "node available in sandy-opencode image ($_node)"
    else
        fail "node available in sandy-opencode image"
    fi

    _sk="$(docker run --rm --entrypoint bash sandy-opencode -c 'command -v md2pdf && echo OK || echo MISSING')"
    if echo "$_sk" | grep -q OK; then
        pass "synthkit (md2pdf) available in sandy-opencode image"
    else
        fail "synthkit (md2pdf) available in sandy-opencode image"
    fi
else
    fail "opencode in-container checks (failed to build sandy-opencode image)"
fi

fi  # section 12
# ============================================================
section "12b. Grok — image build and headless response"
# ============================================================
if [ "$_SECTION_ON" = true ]; then

if [ "$HAS_GROK" = true ]; then
    setup_project grok "integ-grok"

    # grok's headless-native auth is XAI_API_KEY, forwarded by the launcher.
    _out="$(run_sandy_headless "XAI_API_KEY=$XAI_API_KEY" -- -p "reply with exactly one word: pineapple")" && _headless_rc=0 || _headless_rc=$?
    if docker image inspect sandy-grok &>/dev/null; then
        pass "sandy-grok image exists after build"
    else
        fail "sandy-grok image exists after build"
    fi

    if _headless_answer "$_headless_rc" pineapple "$_out"; then
        pass "grok headless responds without auth errors"
    else
        fail "grok headless responds without auth errors"
        echo "    (output: $(echo "$_out" | head -6 | tr '\n' ' '))" >&2
    fi

    resolve_sandbox

    if [ -n "$SANDBOX_DIR" ] && [ -d "$SANDBOX_DIR" ]; then
        # Sandbox layout: a grok/ subdir mounting at ~/.grok
        if [ -d "$SANDBOX_DIR/grok" ]; then
            pass "grok/ dir exists in sandbox"
        else
            fail "grok/ dir exists in sandbox"
        fi
        # No cross-agent contamination
        if [ ! -d "$SANDBOX_DIR/claude" ] && [ ! -d "$SANDBOX_DIR/codex" ] && [ ! -d "$SANDBOX_DIR/gemini" ] && [ ! -d "$SANDBOX_DIR/opencode" ]; then
            pass "grok sandbox has no claude/, codex/, gemini/, or opencode/ subdirs"
        else
            fail "grok sandbox has no claude/, codex/, gemini/, or opencode/ subdirs"
        fi
    else
        fail "sandbox directory exists for grok project"
    fi
else
    skip "grok image build and headless (no XAI_API_KEY)"
fi

fi  # section 12b
# ============================================================
section "12c. Grok — in-container checks (sandy-grok image)"
# ============================================================
if [ "$_SECTION_ON" = true ]; then
# Credentials-free: this is the authoritative check that grok's prebuilt-binary
# install path (curl https://x.ai/cli/install.sh | bash, NOT npm) actually
# resolves and lands a grok binary — the one link the static suite can't verify.

if ensure_image_built grok sandy-grok; then
    _ver="$(docker run --rm --entrypoint bash sandy-grok -c 'grok --version 2>/dev/null || echo MISSING')"
    if [ "$_ver" != "MISSING" ] && [ -n "$_ver" ]; then
        pass "grok binary on PATH in sandy-grok image (v$_ver)"
    else
        fail "grok binary on PATH in sandy-grok image"
    fi

    _vfile="$(docker run --rm --entrypoint cat sandy-grok /opt/grok/.version 2>/dev/null || true)"
    if [ -n "$_vfile" ]; then
        pass "/opt/grok/.version populated ($_vfile)"
    else
        fail "/opt/grok/.version populated"
    fi

    _node="$(docker run --rm --entrypoint bash sandy-grok -c 'node --version 2>/dev/null || echo MISSING')"
    if [ "$_node" != "MISSING" ]; then
        pass "node available in sandy-grok image ($_node)"
    else
        fail "node available in sandy-grok image"
    fi

    _sk="$(docker run --rm --entrypoint bash sandy-grok -c 'command -v md2pdf && echo OK || echo MISSING')"
    if echo "$_sk" | grep -q OK; then
        pass "synthkit (md2pdf) available in sandy-grok image"
    else
        fail "synthkit (md2pdf) available in sandy-grok image"
    fi
else
    fail "grok in-container checks (failed to build sandy-grok image)"
fi

fi  # section 12c
# ============================================================
section "13. Egress proxy (M2.7) — end-to-end through the sidecar"
# ============================================================
if [ "$_SECTION_ON" = true ]; then
# Proves the agent reaches the model API THROUGH the proxy on the --internal
# two-network topology (the macOS F2 fix; identical on Linux). Requires Claude
# credentials. The proxy image builds from THIS checkout's proxy/ (the local
# COPY path), which is exactly the source under test. Do NOT pin
# SANDY_PROXY_REF here: an explicit ref forces the `git clone ... && git
# checkout <ref>` path, which fails outright on any unpushed branch -- the
# normal state of a branch under test -- and even when it succeeds it builds
# GitHub's copy of that branch, not the working tree. (This used to pin the
# current branch name, from before the local COPY path existed.)
# NOTE: the macOS-specific LAN-block behavior is covered by the manual checklist
# in TESTING_PLAN.md §6 (CI can't reach Docker Desktop's VM networking).
if [ "$HAS_CLAUDE" = true ]; then
    setup_project claude "integ-proxy"

    # Clear any networks leaked by an earlier section / a previous suite run that
    # was SIGKILLed — otherwise the leak assertion below trips on someone else's
    # leftover, not this run's. (This is a clean-slate sweep, not the assertion.)
    sweep_leaked_sandy_networks

    # Snapshot the sandy networks that already exist (e.g. a developer's live
    # concurrent session, whose proxy/networks we must NOT disturb) so the leak
    # check below flags only networks THIS run created and failed to tear down —
    # not someone else's in-use session networks. Without this, running the suite
    # with a real session open false-fails: the global grep at the assertion sees
    # that session's sandy_* networks and reports them as "leaked".
    _pre_nets="$(docker network ls --format '{{.Name}}' | grep -E '^sandy_(sidecar|egress)_' || true)"

    # Permissive (=1): the agent must reach api.anthropic.com via the proxy.
    _out="$(run_sandy_headless "SANDY_EGRESS_PROXY=1" -- -p "reply with exactly one word: proxied")" && _headless_rc=0 || _headless_rc=$?
    if echo "$_out" | grep -q "Creating egress-proxy networks (mode=permissive)"; then
        pass "proxy mode 1 stands up the egress-proxy networks + sidecar"
    else
        fail "proxy mode 1 stands up the egress-proxy networks + sidecar"
        echo "    (output: $(echo "$_out" | head -6 | tr '\n' ' '))" >&2
    fi

    if _headless_answer "$_headless_rc" proxied "$_out"; then
        pass "agent reaches the model API through the proxy (no ECONNRESET)"
    else
        fail "agent reaches the model API through the proxy"
        echo "    (output: $(echo "$_out" | tail -6 | tr '\n' ' '))" >&2
    fi

    # Networks must be torn down on exit — a leak exhausts Docker's address pool.
    # Poll for up to ~5s: when the run is SIGTERM'd by `timeout`, the agent
    # container reap (in run_sandy_headless) unblocks sandy's cleanup trap, which
    # then removes the networks — but that teardown can lag the check by a beat.
    # Polling verifies SANDY's own teardown (not the reaper's) without racing it.
    _nets_cleared=false
    _leaked_nets=""
    for _i in $(seq 1 10); do
        # Leak = sandy networks present now that were NOT in the pre-run baseline
        # (so a concurrent real session's networks never count as this run's leak).
        _leaked_nets="$(docker network ls --format '{{.Name}}' | grep -E '^sandy_(sidecar|egress)_' | grep -vxF "$_pre_nets" | grep -E '^sandy_' || true)"
        if [ -z "$_leaked_nets" ]; then
            _nets_cleared=true; break
        fi
        sleep 0.5
    done
    if [ "$_nets_cleared" = true ]; then
        pass "proxy networks cleaned up after exit (no address-pool leak)"
    else
        fail "proxy networks cleaned up after exit (no address-pool leak)"
        echo "    (still leaked after ~5s: $(echo "$_leaked_nets" | tr '\n' ' '))" >&2
    fi

    # Opt-out (=0): no proxy path; the agent still works (legacy isolation).
    _out0="$(run_sandy_headless "SANDY_EGRESS_PROXY=0" -- -p "reply with exactly one word: direct")" && _headless_rc=0 || _headless_rc=$?
    if _headless_answer "$_headless_rc" direct "$_out0" && ! echo "$_out0" | grep -q "egress-proxy networks"; then
        pass "SANDY_EGRESS_PROXY=0 opts out of the proxy path"
    else
        fail "SANDY_EGRESS_PROXY=0 opts out of the proxy path"
        echo "    (output: $(echo "$_out0" | tail -4 | tr '\n' ' '))" >&2
    fi
else
    skip "egress proxy end-to-end (no Claude credentials)"
fi

fi  # section 13
# ============================================================
section "13b. Egress proxy — non-TCP egress backstop (--internal drops UDP/QUIC)"
# ============================================================
if [ "$_SECTION_ON" = true ]; then
# A successful request through the normal bridge is the positive control.
# Repeat that exact UDP DNS request on an internal bridge: only that request
# must fail. Public resolver unavailability is a control failure, never a pass.
# A server on a second Docker bridge would be a false control: Docker's own
# inter-bridge isolation can block it even when --internal has been removed.
_NTNET="sandy_nontcp_test_$$"
_udp_probe='command -v nslookup >/dev/null && command -v timeout >/dev/null || exit 127
if timeout 5 nslookup example.com 8.8.8.8 >/dev/null 2>&1; then
    echo SANDY_UDP_REACHABLE
else
    rc=$?
    case "$rc" in 1|124|143) echo SANDY_UDP_BLOCKED ;; *) exit "$rc" ;; esac
fi'
_udp_control_rc=0
_udp_control="$(docker run --rm --network bridge alpine:3.20 sh -c "$_udp_probe" 2>&1)" || _udp_control_rc=$?
if printf '%s\n' "$_udp_control" | python3 "$_INT_SELF_DIR/result_checks.py" probe "$_udp_control_rc" SANDY_UDP_REACHABLE; then
    pass "non-TCP positive control: normal bridge reaches the UDP resolver"
    if docker network create --internal --driver bridge --ipv6=false "$_NTNET" >/dev/null; then
        _udp_rc=0
        _udp_out="$(docker run --rm --network "$_NTNET" alpine:3.20 sh -c "$_udp_probe" 2>&1)" || _udp_rc=$?
        if printf '%s\n' "$_udp_out" | python3 "$_INT_SELF_DIR/result_checks.py" probe "$_udp_rc" SANDY_UDP_BLOCKED; then
            pass "non-TCP backstop: internal bridge blocks the proven UDP request"
        else
            fail "non-TCP backstop: egress escaped or probe failed (exit=$_udp_rc): $_udp_out"
        fi
    else
        fail "non-TCP fixture could not create the internal network"
    fi
else
    fail "non-TCP control failed (exit=$_udp_control_rc): $_udp_control"
fi
docker network rm "$_NTNET" >/dev/null 2>&1 || true

fi  # section 13b
# ============================================================
section "14. Sandbox compatibility floor (M4 PR 4.2) — hard refuse below floor"
# ============================================================
if [ "$_SECTION_ON" = true ]; then
# The 1.x forward-compat promise: a sandbox created below SANDY_SANDBOX_MIN_COMPAT
# is refused at launch (the launcher exits before docker run). Exercise the real
# launch path: create a sandbox, downgrade its marker below the floor, and assert
# sandy refuses; then restore an above-floor marker and assert it proceeds. The
# pure classifier is unit-tested in run-tests.sh §51; this covers the wiring.
if [ "$HAS_CLAUDE" = true ]; then
    setup_project claude "integ-compat"
    # First launch creates the sandbox authentically.
    run_sandy_headless -- -p "reply with exactly one word: floor" >/dev/null 2>&1 || fail "headless fixture launch failed (see launch logs)"
    resolve_sandbox
    if [ -n "$SANDBOX_DIR" ] && [ -d "$SANDBOX_DIR" ]; then
        _marker="$SANDBOX_DIR/.sandy_created_version"
        _orig_ver="$(cat "$_marker" 2>/dev/null || true)"

        # (a) Below-floor marker → sandy must refuse with the recreation hint.
        echo "0.5.0" > "$_marker"
        _out="$(run_sandy_headless -- -p "should not run")" && _headless_rc=0 || _headless_rc=$?
        # The 2.0 message names the rename, not a generic floor (#248), so it
        # no longer says "below the ... refuses to launch against it"; this
        # grepped the 1.x wording and failed against a correct refusal. Anchor
        # on the refusal line and on the migration command it prints.
        if [ "$_headless_rc" -eq 6 ] && echo "$_out" | grep -q "cannot be used by" && echo "$_out" | grep -q "reset-sandbox"; then
            pass "below-floor sandbox is hard-refused at launch"
        else
            fail "below-floor sandbox is hard-refused at launch"
            echo "    (output: $(echo "$_out" | head -4 | tr '\n' ' '))" >&2
        fi
        # The refusal must NOT have reached the container launch banner.
        if echo "$_out" | grep -qi "Launching .*sandbox"; then
            fail "below-floor refusal happens before container launch"
        else
            pass "below-floor refusal happens before container launch"
        fi

        # (b) Restore an above-floor marker → sandy proceeds (no refuse message).
        echo "${_orig_ver:-$("$SANDY_SCRIPT" --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)}" > "$_marker"
        _out2="$(run_sandy_headless -- -p "reply with exactly one word: ok")" && _headless_rc=0 || _headless_rc=$?
        # Same message as (a). With the 1.x wording this negative check could
        # never fail -- the string no longer exists -- so it proved nothing.
        if _headless_answer "$_headless_rc" ok "$_out2"; then
            pass "above-floor sandbox launches without the floor refusal"
        else
            fail "above-floor sandbox launches and answers (exit=$_headless_rc)"
            echo "    (output: $(echo "$_out2" | head -4 | tr '\n' ' '))" >&2
        fi
    else
        fail "compat floor: sandbox dir resolved after first launch"
    fi
else
    skip "sandbox compatibility floor (needs Claude credentials)"
fi

fi  # section 14
# ============================================================
section "15. Failure-mode guards (M4 PR 4.4) — fail cleanly, not cryptically"
# ============================================================
if [ "$_SECTION_ON" = true ]; then
# Sandy must exit non-zero with a SPECIFIC, actionable message on the common
# launch failures. Pure-script coverage (the credential validator + source-level
# message lock-in) is run-tests.sh §53; here we exercise the real launch path.
# Note: "Docker daemon down" can't be automated (we won't stop the host daemon) —
# it's a manual check; "missing image → rebuild" is covered by the build-on-demand
# behavior in §2/§5/§7/§11. (set -euo pipefail is active → capture rc with
# `&& rc=0 || rc=$?`.)

# 15a. Read-only SANDY_HOME: moved to run-tests.sh §222(14) (host group).
_moved_to_host 15 "§15a read-only SANDY_HOME moved to run-tests.sh §222(14)"

# 15b. Corrupt ~/.claude/.credentials.json with no token → clean re-login error.
# Override HOME to a throwaway dir holding a corrupt creds file; gate on a built
# claude image (the guard fires after the cached build). CLAUDE_CODE_OAUTH_TOKEN
# emptied so the hard-error branch (not the token-fallback branch) is exercised.
if [ "$HAS_CLAUDE" = true ]; then
    _bad_home="$(mktemp -d)"; mkdir -p "$_bad_home/.claude"
    printf '{ this is not valid json' > "$_bad_home/.claude/.credentials.json"
    _bad_sbx="$(mktemp -d)"
    # Seed the throwaway SANDY_HOME with the real one's generated Dockerfiles
    # and build-hash files. Without this, sandy sees no .base_build_hash
    # (sandy:6013) and rebuilds the base image with --no-cache --pull (6016)
    # BEFORE it ever reaches the credential check (~2000 lines later, 8136) —
    # so this test blew its timeout and died with SIGALRM mid `apt-get install`
    # instead of asserting anything. Seeding makes the hash match and the image
    # inspect succeed, so every build is skipped and the test exercises what it
    # is actually about: the corrupt-credentials error path.
    _real_sandy_home="${SANDY_HOME:-$HOME/.sandy}"
    cp -a "$_real_sandy_home"/Dockerfile* "$_bad_sbx"/ 2>/dev/null || true
    cp -a "$_real_sandy_home"/.base_build_hash "$_real_sandy_home"/.build_hash* \
          "$_real_sandy_home"/.skills_build_hash "$_bad_sbx"/ 2>/dev/null || true
    setup_project claude "integ-corrupt-creds"
    _fm_out2="$(HOME="$_bad_home" SANDY_HOME="$_bad_sbx" CLAUDE_CODE_OAUTH_TOKEN="" \
        timeout 300 "$SANDY_SCRIPT" -p "noop" 2>&1)" && _fm_rc2=0 || _fm_rc2=$?
    rm -rf "$_bad_home" "$_bad_sbx"
    if [ "${_fm_rc2:-0}" -ne 0 ] && echo "$_fm_out2" | grep -q "credentials are corrupt"; then
        pass "corrupt credentials (no token) → clean re-login error + non-zero exit"
    else
        fail "corrupt credentials (no token) → clean re-login error + non-zero exit"
        echo "    (rc=$_fm_rc2; tail: $(echo "$_fm_out2" | tail -4 | tr '\n' ' '))" >&2
    fi
else
    skip "corrupt-credentials guard (needs Claude image built)"
fi

fi  # section 15
# ============================================================
section "16. Multi-agent combo (M4 PR 4.3) — sandy-full + headless routes to first agent"
# ============================================================
if [ "$_SECTION_ON" = true ]; then
# §8 covers *sequential* single-agent switching; this covers a genuine
# multi-agent *combo* session: SANDY_AGENT=<a>,<b> selects the sandy-full
# superset image and, in headless (-p) mode, routes the prompt to the FIRST
# agent only (sandy/2561). We pick a combo whose first agent we have creds for
# so the routed agent is the one we verify; the other agent only needs to be
# installed in the image (no creds, since its pane isn't created headless).
# Asserting sandy-full exists after the run proves the superset image — not a
# single-agent image — was the one built/used.
#
# Matrix cells NOT auto-tested here (documented per roadmap, not silently
# skipped): the multi-PANE interactive experience (claude+gemini dual-pane,
# the 3-/4-agent grids, per-pane channel routing) is manual-only — it requires
# a TTY to observe the panes — and lives in docs/TESTING_PLAN.md §4 / §4b.
_combo=""; _routed=""
if [ "$HAS_CLAUDE" = true ] && [ "$HAS_CODEX" = true ]; then
    _combo="claude,codex"; _routed="claude"
elif [ "$HAS_CLAUDE" = true ] && [ "$HAS_GEMINI" = true ]; then
    _combo="claude,gemini"; _routed="claude"
elif [ "$HAS_GEMINI" = true ] && [ "$HAS_CODEX" = true ]; then
    _combo="gemini,codex"; _routed="gemini"
fi

if [ -n "$_combo" ]; then
    setup_project "$_combo" "integ-combo"
    _combo_env=()
    [ -n "${GEMINI_API_KEY:-}" ] && _combo_env+=("GEMINI_API_KEY=$GEMINI_API_KEY")
    [ -n "${OPENAI_API_KEY:-}" ] && _combo_env+=("OPENAI_API_KEY=$OPENAI_API_KEY")
    _out="$(run_sandy_headless "${_combo_env[@]+"${_combo_env[@]}"}" -- -p "reply one word: alpha")" && _headless_rc=0 || _headless_rc=$?
    # Positive-first, matching §8: the routed agent must have answered. A routed
    # agent's own API blip (gemini 5xx, codex 401-then-fallback) is sandy doing
    # its job → SKIP, not FAIL; empty output (didn't launch) still FAILS.
    if _headless_answer "$_headless_rc" alpha "$_out"; then
        pass "combo $_combo → headless routes to $_routed, which responds"
    elif [ "$_headless_rc" -lt 124 ] && [ -n "$_out" ] \
         && echo "$_out" | grep -qiE "status: *[45][0-9][0-9]|critical error|503|500|RESOURCE_EXHAUSTED|quota|UNAVAILABLE|$_API_ERR_RE"; then
        skip "combo $_combo → routed $_routed reached API but it errored, not a sandy fault ($(echo "$_out" | grep -oiE 'status: *[0-9]+|critical error|RESOURCE_EXHAUSTED|quota|HTTP error: [45][0-9][0-9]|[45][0-9][0-9] [A-Za-z]+' | head -1))"
    else
        fail "combo $_combo → headless routes to $_routed, which responds"
        if [ -z "$_out" ]; then
            echo "    (empty output — combo didn't launch; sandy multi-agent launch/credential issue)" >&2
        else
            echo "    (no 'alpha' and no recognizable API error; tail: $(echo "$_out" | tail -4 | tr '\n' ' '))" >&2
        fi
    fi

    # The combo must have built/used the sandy-full superset image, not a
    # single-agent one. (Build-on-demand in run_sandy_headless creates it.)
    if docker image inspect sandy-full >/dev/null 2>&1; then
        pass "combo $_combo uses the sandy-full superset image"
    else
        fail "combo $_combo uses the sandy-full superset image"
        echo "    (sandy-full not present after a multi-agent launch — image selection regressed)" >&2
    fi

    resolve_sandbox
else
    skip "multi-agent combo (need 2 of claude/gemini/codex credentials)"
fi

fi  # section 16
# ============================================================
section "17. Claude auth — OAuth-first suppresses ANTHROPIC_API_KEY when both are set"
# ============================================================
if [ "$_SECTION_ON" = true ]; then
# Billing-correctness invariant: Claude Code resolves ANTHROPIC_API_KEY AHEAD of
# CLAUDE_CODE_OAUTH_TOKEN, so if sandy forwarded both, the API key would silently
# win and bill per-use — bypassing the OAuth/subscription path. With both set,
# sandy must (a) warn, and (b) forward ONLY the token. We exercise the real launch
# path with throwaway fake creds (the agent fails auth, but the forwarding decision
# is made + printed before that) and assert on the runtime warning + the -vvv
# RUN_FLAGS. Source-level structure is guarded by run-tests.sh §52(e).
#
# Needs only a built claude image (no real key) — gated on HAS_CLAUDE like §15b.
if [ "$HAS_CLAUDE" = true ] || docker image inspect sandy-claude-code &>/dev/null; then
    setup_project claude "integ-oauth-first"
    _OF_OUT="$(run_sandy_headless \
        "ANTHROPIC_API_KEY=sk-fake-test-key-do-not-use" \
        "CLAUDE_CODE_OAUTH_TOKEN=fake-oauth-token-do-not-use" \
        -- -vvv -p "noop")" && _headless_rc=0 || _headless_rc=$?
    # (a) the runtime suppression warning fires (proves the both-set branch ran).
    if echo "$_OF_OUT" | grep -q "not forwarding ANTHROPIC_API_KEY"; then
        pass "both creds set → OAuth-first suppression warning fires at launch"
    else
        fail "both creds set → OAuth-first suppression warning fires at launch"
        echo "    (tail: $(echo "$_OF_OUT" | tail -5 | tr '\n' ' '))" >&2
    fi

    # (b) the actual forwarded env (RUN_FLAGS, printed under -vvv): the OAuth
    # token flag is present, the ANTHROPIC_API_KEY flag is ABSENT ENTIRELY
    # (suppression drops the -e flag, so no ANTHROPIC_API_KEY= line at all).
    # Secret VALUES are redacted in the -vvv dump (they must never land in a
    # pasted trace), so assert on the key name, not the fake value — which is
    # also the definitive "the container won't get the key" check.
    _OF_FLAGS="$(echo "$_OF_OUT" | sed -n '/Docker run flags:/,/^$/p')"
    if echo "$_OF_FLAGS" | grep -q "CLAUDE_CODE_OAUTH_TOKEN=<redacted>" \
       && ! echo "$_OF_FLAGS" | grep -q "ANTHROPIC_API_KEY="; then
        pass "RUN_FLAGS forward the OAuth token but NOT ANTHROPIC_API_KEY"
    else
        fail "RUN_FLAGS forward the OAuth token but NOT ANTHROPIC_API_KEY"
        echo "    (flags seen: $(echo "$_OF_FLAGS" | tr '\n' ' ' | head -c 300))" >&2
    fi
    # And the raw fake secret values must NOT appear anywhere in the -vvv output.
    if echo "$_OF_OUT" | grep -q "fake-oauth-token-do-not-use\|sk-fake-test-key-do-not-use"; then
        fail "secret values redacted from -vvv trace"
        echo "    (a raw fake credential leaked into -vvv output)" >&2
    else
        pass "secret values redacted from -vvv trace"
    fi

    resolve_sandbox
else
    skip "OAuth-first credential suppression (needs the sandy-claude-code image)"
fi

fi  # section 17
# ============================================================
section "18. Introspection — --print-state full-mode docker-spawn budget (#25)"
# ============================================================
if [ "$_SECTION_ON" = true ]; then
# #25 cut full-mode --print-state's FIXED cost from ~9 spawns to ~3 (ONE
# batched `docker image inspect` for the whole image inventory + one
# `docker ps` + one `docker network ls`). On top of that fixed cost, full mode
# does per-container work that legitimately SCALES with host state:
#   - image_stale (#41): one `docker inspect` per running sandy container,
#   - attached_clients (#17): one `docker exec` per DAEMON container,
#   - orphan_networks (#26): one `docker network inspect` per dead-owner
#     candidate network,
#   plus a few cached `docker image inspect`s for image_stale's refs.
# The old flat "<= 3" budget silently assumed an IDLE host (zero sessions,
# zero orphan networks) — true on clean CI, false on a dev box with live
# daemon sessions, where the real count runs into the dozens. So compute the
# expected ceiling from the ACTUAL host state (a separate, UN-counted
# print-state for the container/daemon counts + a `network ls` for the orphan
# candidate ceiling). This stays a real guard: the #25 regression it exists to
# catch — reverting the image inventory to one `docker image inspect` PER
# image (~6) instead of one batched call — still blows past the +slack on any
# host, idle or busy.
_sc_pstate="$("$SANDY_SCRIPT" --print-state 2>/dev/null || echo '{}')"
_sc_rc_ct="$(printf '%s' "$_sc_pstate" | python3 -c 'import json,sys
try: d=json.load(sys.stdin)
except Exception: d={}
rc=d.get("running_containers") or []
print(len(rc))' 2>/dev/null || echo 0)"
_sc_dm_ct="$(printf '%s' "$_sc_pstate" | python3 -c 'import json,sys
try: d=json.load(sys.stdin)
except Exception: d={}
rc=d.get("running_containers") or []
print(sum(1 for c in rc if c.get("daemon") is True))' 2>/dev/null || echo 0)"
_sc_net_ct="$(docker network ls --format '{{.Name}}' 2>/dev/null | grep -cE '^sandy_(sidecar|egress|net)_' || echo 0)"
# 3 fixed + 1 inspect/sandy-container + 1 exec/daemon-container + 1 net-inspect
# per candidate + 6 slack (cached image-ref inspects, candidate-vs-orphan gap).
_sc_budget=$(( 3 + _sc_rc_ct + _sc_dm_ct + _sc_net_ct + 6 ))
_sc_shim="$(mktemp -d)"; _sc_log="$(mktemp)"; TEST_DIRS+=("$_sc_shim")
_sc_real="$(command -v docker)"
cat > "$_sc_shim/docker" <<SH
#!/bin/sh
printf '%s\n' "\$*" >> "$_sc_log"
exec "$_sc_real" "\$@"
SH
chmod +x "$_sc_shim/docker"
PATH="$_sc_shim:$PATH" "$SANDY_SCRIPT" --print-state >/dev/null 2>&1 || true
_sc_n="$(grep -c . "$_sc_log" 2>/dev/null || echo 99)"
if [ "$_sc_n" -le "$_sc_budget" ]; then
    pass "full --print-state spawns within host-scaled budget [got $_sc_n, budget $_sc_budget: 3 fixed + ${_sc_rc_ct}c + ${_sc_dm_ct}d + ${_sc_net_ct}net + 6]"
else
    fail "full --print-state exceeded host-scaled budget [got $_sc_n, budget $_sc_budget]"
    sed 's/^/      /' "$_sc_log" >&2
fi
rm -f "$_sc_log"

fi  # section 18
# ============================================================
section "19. Daemon-mode lifecycle acceptance (#17) — test/acceptance-daemon.sh"
# ============================================================
if [ "$_SECTION_ON" = true ]; then
# The daemon lifecycle (start → attach in a real PTY → abrupt kill -9 of the
# client → container/supervisor/agent-process survive → reattach with state
# intact → --stop full teardown) is a real-Docker end-to-end scenario. It lives
# in a standalone harness so it stays independently runnable as the release
# gate; invoked here so a full integration run always covers it. The harness
# self-cleans (its own EXIT trap + scratch workspaces), so it needs nothing
# from this suite's cleanup. SANDY is pinned to this suite's sandy; the harness
# inherits this suite's credential/auto-approve env for its --start.
_acc_daemon="$_INT_SELF_DIR/acceptance-daemon.sh"
if [ -f "$_acc_daemon" ]; then
    _acc_out="$(mktemp "$SANDY_INTEG_LOG_DIR/acceptance.XXXXXX")"
    set +e   # a failing harness exits non-zero; don't let set -e abort the suite
    SANDY="$SANDY_SCRIPT" bash "$_acc_daemon" 2>&1 | tee "$_acc_out"
    _acc_rc=${PIPESTATUS[0]}
    set -e
    # `|| true`: an UNGUARDED grep here exits 1 when the harness died before
    # printing its RESULT line, which under set -e aborts the suite BEFORE
    # fail() runs -- reporting a dead harness as "0 failed". Measured.
    _acc_res="$(grep -oE 'RESULT: [0-9]+ passed, [0-9]+ failed' "$_acc_out" | tail -1 || true)"
    if python3 "$_INT_SELF_DIR/result_checks.py" acceptance "$_acc_rc" < "$_acc_out"; then
        pass "daemon-mode acceptance (${_acc_res:-all assertions passed})"
    else
        fail "daemon-mode acceptance (${_acc_res:-NO RESULT LINE — the harness died before printing one; exited $_acc_rc}) — see harness output above"
    fi
else
    skip "daemon-mode acceptance (acceptance-daemon.sh not found)"
fi

fi  # section 19
# ============================================================
section "20. Fleet-update acceptance (#41) — test/acceptance-update-sessions.sh"
# ============================================================
if [ "$_SECTION_ON" = true ]; then
# Two real daemon sessions → --update-sessions --dry-run (no-op) → forced
# (--rebuild) and organic staleness → scoped rolling restart with new container
# ids + sandy.updated_at labels → image_stale:false after → --stop. Every
# --update-sessions call in the harness is --workspace-scoped, so it only ever
# touches its own scratch sessions — but note the harness's --rebuild step
# rebuilds the SHARED agent image, which will (correctly) mark any OTHER daemon
# sessions on this host as stale afterward; that is inherent to what it tests,
# not a side effect of running it here. Same invocation contract as §19.
_acc_upd="$_INT_SELF_DIR/acceptance-update-sessions.sh"
if [ -f "$_acc_upd" ]; then
    _acc_out="$(mktemp "$SANDY_INTEG_LOG_DIR/acceptance.XXXXXX")"
    set +e
    SANDY="$SANDY_SCRIPT" bash "$_acc_upd" 2>&1 | tee "$_acc_out"
    _acc_rc=${PIPESTATUS[0]}
    set -e
    # `|| true`: an UNGUARDED grep here exits 1 when the harness died before
    # printing its RESULT line, which under set -e aborts the suite BEFORE
    # fail() runs -- reporting a dead harness as "0 failed". Measured.
    _acc_res="$(grep -oE 'RESULT: [0-9]+ passed, [0-9]+ failed' "$_acc_out" | tail -1 || true)"
    if python3 "$_INT_SELF_DIR/result_checks.py" acceptance "$_acc_rc" < "$_acc_out"; then
        pass "fleet-update acceptance (${_acc_res:-all assertions passed})"
    else
        fail "fleet-update acceptance (${_acc_res:-NO RESULT LINE — the harness died before printing one; exited $_acc_rc}) — see harness output above"
    fi
else
    skip "fleet-update acceptance (acceptance-update-sessions.sh not found)"
fi

fi  # section 20
# ============================================================
section "21. Multi-agent pane-topology acceptance (#22) — test/acceptance-pane-topology.sh"
# ============================================================
if [ "$_SECTION_ON" = true ]; then
# Four combos (claude,gemini / claude,codex / claude,gemini,codex / all) each
# launched via --start with SANDY_TEST_PANE_TAGS=1, then the real tmux session
# is inspected via list-panes + capture-pane: pane COUNT, GEOMETRY
# (relationship-based, never absolute sizes — the detached session has no
# client size), and IDENTITY (each pane's stdout marker names the agent
# actually running there) are all asserted against the documented split-pane
# layout. Same invocation contract as §19/§20 — self-cleaning harness, SANDY
# pinned to this suite's sandy, run sequentially (one live container at a
# time) inside the harness itself.
_acc_topo="$_INT_SELF_DIR/acceptance-pane-topology.sh"
if [ -f "$_acc_topo" ]; then
    _acc_out="$(mktemp "$SANDY_INTEG_LOG_DIR/acceptance.XXXXXX")"
    set +e   # a failing harness exits non-zero; don't let set -e abort the suite
    SANDY="$SANDY_SCRIPT" bash "$_acc_topo" 2>&1 | tee "$_acc_out"
    _acc_rc=${PIPESTATUS[0]}
    set -e
    # `|| true`: an UNGUARDED grep here exits 1 when the harness died before
    # printing its RESULT line, which under set -e aborts the suite BEFORE
    # fail() runs -- reporting a dead harness as "0 failed". Measured.
    _acc_res="$(grep -oE 'RESULT: [0-9]+ passed, [0-9]+ failed' "$_acc_out" | tail -1 || true)"
    if python3 "$_INT_SELF_DIR/result_checks.py" acceptance "$_acc_rc" < "$_acc_out"; then
        pass "multi-agent pane-topology acceptance (${_acc_res:-all assertions passed})"
    else
        fail "multi-agent pane-topology acceptance (${_acc_res:-NO RESULT LINE — the harness died before printing one; exited $_acc_rc}) — see harness output above"
    fi
else
    skip "multi-agent pane-topology acceptance (acceptance-pane-topology.sh not found)"
fi

fi  # section 21

# ============================================================
section "22. Toolchain freshness — pinned Go minors still upstream-supported"
# ============================================================
if [ "$_SECTION_ON" = true ]; then
# This catches ROT, not regression — a distinction that cost real security
# coverage. run-tests.sh asserts the base image's Go pin is not an *ancient*
# minor, but that is a STATIC floor: it keeps passing a pin that was supported
# when written and has since aged out. That is precisely what happened before
# 1.6.0 — the egress proxy pinned `golang:1.24-bookworm`, a floating minor tag
# that genuinely delivered 12 patch releases while 1.24 was supported, then went
# silent for ~6 months once Go dropped it. The documented monthly --pull refresh
# kept running and kept refreshing the Debian layer, but no longer the Go stdlib
# that implements the proxy's TLS/HTTP/CONNECT I/O. Nothing failed; the
# mechanism just went quiet, and no test could see it.
#
# Only a LIVE check can see that, so it lives here: this suite has network,
# run-tests.sh deliberately does not. Go supports exactly its two newest majors
# and go.dev/dl/?mode=json lists only those, so membership in that set IS the
# support question — no hardcoded version list to rot in its own right.
#
# Unreachable go.dev => SKIP, never fail: a flaky fetch must not red a suite
# that is otherwise about sandy's own behavior.
_GO_SUPPORTED="$(curl -fsSL --max-time 20 'https://go.dev/dl/?mode=json' 2>/dev/null \
    | grep -oE '"version": *"go[0-9]+\.[0-9]+' | sed 's/.*go//' | sort -u | tr '\n' ' ')"
if [ -z "$_GO_SUPPORTED" ]; then
    skip "Go pins still upstream-supported (go.dev unreachable)"
else
    info "  Go upstream currently supports: $_GO_SUPPORTED"
    _go_pin_check() { # $1=human label  $2=pinned minor (e.g. 1.26)
        case " $_GO_SUPPORTED " in
            *" $2 "*)
                pass "$1: Go $2 is still upstream-supported"
                ;;
            *)
                fail "$1: Go $2 is NO LONGER SUPPORTED (upstream: $_GO_SUPPORTED)"
                echo "    Go has stopped patching this line, so the monthly image refresh is" >&2
                echo "    silently a no-op for the Go stdlib — the exact rot 1.6.0 fixed." >&2
                echo "    Fix: bump the pin in sandy's generate_dockerfile_* to a supported minor." >&2
                ;;
        esac
    }
    _GO_PROXY_PIN="$(grep -oE 'FROM golang:[0-9]+\.[0-9]+' "$SANDY_SCRIPT" | head -1 | sed 's/.*golang://')"
    _GO_BASE_PIN="$(grep -oE 'ARG GO_VERSION=[0-9]+\.[0-9]+' "$SANDY_SCRIPT" | head -1 | sed 's/.*=//')"
    # The proxy is the security-critical one: it parses untrusted wire bytes
    # (TLS ClientHello, HTTP Host) at the isolation boundary.
    if [ -n "$_GO_PROXY_PIN" ]; then
        _go_pin_check "egress proxy image" "$_GO_PROXY_PIN"
    else
        fail "could not extract the proxy Go pin from $SANDY_SCRIPT (FROM golang:X.Y)"
    fi
    if [ -n "$_GO_BASE_PIN" ]; then
        _go_pin_check "base image" "$_GO_BASE_PIN"
    else
        fail "could not extract the base Go pin from $SANDY_SCRIPT (ARG GO_VERSION=X.Y)"
    fi
fi

# --- Node + Debian: tiered support, so WARN on degraded, FAIL on EOL ---------
# Go is binary (in the supported set or not). Node and Debian instead DEGRADE:
# Node goes Active LTS -> Maintenance -> EOL, Debian goes regular -> LTS -> EOL,
# and the middle tier still receives security fixes. So a pin entering the
# middle tier is a "plan the bump" signal (warn), and only EOL is a failure.
#
# Python is deliberately NOT checked separately: sandy does not pin it: it is
# whatever the Debian base ships, so Debian's clock IS Python's clock here.
# Rust/Bun/uv/the npm agent CLIs/grok all resolve at build time and cannot rot.
_TODAY="$(date -u +%Y-%m-%d)"

# Node: the authoritative release schedule, straight from nodejs/Release.
_NODE_PIN="$(grep -oE 'setup_[0-9]+\.x' "$SANDY_SCRIPT" | head -1 | sed 's/setup_//; s/\.x//')"
_NODE_SCHED="$(curl -fsSL --max-time 20 'https://raw.githubusercontent.com/nodejs/Release/main/schedule.json' 2>/dev/null)"
if [ -z "$_NODE_PIN" ]; then
    fail "could not extract the Node major from $SANDY_SCRIPT (setup_NN.x)"
elif [ -z "$_NODE_SCHED" ]; then
    skip "Node $_NODE_PIN still supported (nodejs release schedule unreachable)"
else
    _NODE_DATES="$(printf '%s' "$_NODE_SCHED" | python3 -c 'import json,sys; e=json.load(sys.stdin).get("v"+sys.argv[1],{}); print(e.get("maintenance",""), e.get("end",""))' "$_NODE_PIN" 2>/dev/null)"
    _NODE_MAINT="${_NODE_DATES%% *}"; _NODE_END="${_NODE_DATES##* }"
    if [ -z "$_NODE_END" ]; then
        fail "Node $_NODE_PIN is not in the upstream release schedule at all"
    elif [[ "$_TODAY" > "$_NODE_END" ]]; then
        fail "Node $_NODE_PIN reached END OF LIFE on $_NODE_END — no more security fixes"
        echo "    Fix: bump setup_NN.x in sandy's generate_dockerfile_base to a supported major." >&2
    elif [ -n "$_NODE_MAINT" ] && [[ "$_TODAY" > "$_NODE_MAINT" ]]; then
        pass "Node $_NODE_PIN is supported (EOL $_NODE_END)"
        printf "  \033[0;33m! Node %s entered Maintenance LTS on %s — critical fixes only; plan the bump\033[0m\n" "$_NODE_PIN" "$_NODE_MAINT"
    else
        pass "Node $_NODE_PIN is Active LTS (maintenance $_NODE_MAINT, EOL $_NODE_END)"
    fi
fi

# Debian: endoflife.date carries both the regular-support end and the LTS end.
_DEB_PIN="$(grep -oE 'FROM debian:[a-z]+-slim' "$SANDY_SCRIPT" | head -1 | sed 's/FROM debian://; s/-slim//')"
_DEB_JSON="$(curl -fsSL --max-time 20 'https://endoflife.date/api/debian.json' 2>/dev/null)"
if [ -z "$_DEB_PIN" ]; then
    fail "could not extract the Debian suite from $SANDY_SCRIPT (FROM debian:<suite>-slim)"
elif [ -z "$_DEB_JSON" ]; then
    skip "Debian $_DEB_PIN still supported (endoflife.date unreachable)"
else
    _DEB_DATES="$(printf '%s' "$_DEB_JSON" | python3 -c 'import json,sys
want = sys.argv[1].lower()
for r in json.load(sys.stdin):
    if str(r.get("codename","")).lower() == want:
        print(r.get("eol",""), r.get("extendedSupport",""))
        break' "$_DEB_PIN" 2>/dev/null)"
    _DEB_EOL="${_DEB_DATES%% *}"; _DEB_LTS="${_DEB_DATES##* }"
    if [ -z "$_DEB_EOL" ]; then
        fail "Debian '$_DEB_PIN' not found upstream — is the suite name right?"
    elif [ "$_DEB_LTS" != "True" ] && [ -n "$_DEB_LTS" ] && [[ "$_TODAY" > "$_DEB_LTS" ]]; then
        fail "Debian $_DEB_PIN is fully EOL (LTS ended $_DEB_LTS) — no security fixes at all"
        echo "    Fix: bump FROM debian:<suite>-slim in generate_dockerfile_base." >&2
    elif [[ "$_TODAY" > "$_DEB_EOL" ]]; then
        pass "Debian $_DEB_PIN still receives LTS security support (until $_DEB_LTS)"
        printf "  \033[0;33m! Debian %s left REGULAR support on %s — community LTS only (narrower package/arch coverage); plan the bump\033[0m\n" "$_DEB_PIN" "$_DEB_EOL"
    else
        pass "Debian $_DEB_PIN is in regular security support (until $_DEB_EOL)"
    fi
fi
fi  # section 22

# ============================================================
section "23. Relay acceptance + the read-only-mount proof (2.2.0: #352/#353/#354/#355) — test/acceptance-handoff-dirs.sh"
# ============================================================
if [ "$_SECTION_ON" = true ]; then
# Phases A-D and F are GONE, with the mechanisms they tested. 2.2.0 removed
# the ~/.handoff tree (#352, #353), the SANDY_HANDOFF_DIRS opt-out and the
# .handoff-enabled marker (#355), and the relay-bin slot (#354). The file name
# is kept so this section keeps its number and its history.
#
# Phase E (1.10.0): the relay supervisor — it actually starts with the
# container, restarts a killed relay, never runs twice, and survives an
# --update-sessions recreation; also that the crossSessionInbound pin lands in
# BOTH measured-working files and that the workspace copy is genuinely :ro
# in-container. run-tests.sh §114 covers the same supervisor logic structurally
# (no Docker); this is the one place that proves it against a real container.
#
# Phase G (2.2.0): THE read-only-mount claim — that a :ro mount returns EROFS
# for a file the container uid OWNS, which permission bits could never
# guarantee and no script-text check can establish. It has moved twice as its
# host mechanisms were deleted: phase B (the inbox lane) -> F3 (the relay slot)
# -> G (a feature manifest mount declared mode: ro), which is the only :ro
# mount sandy still makes. run-tests.sh §97(16) is the tripwire that goes red
# if it is ever left with no runtime home at all.
# Same invocation contract as §19-§21 — self-cleaning harness, SANDY pinned
# to this suite's sandy.
_acc_handoff="$_INT_SELF_DIR/acceptance-handoff-dirs.sh"
if [ -f "$_acc_handoff" ]; then
    _acc_out="$(mktemp "$SANDY_INTEG_LOG_DIR/acceptance.XXXXXX")"
    set +e   # a failing harness exits non-zero; don't let set -e abort the suite
    SANDY="$SANDY_SCRIPT" bash "$_acc_handoff" 2>&1 | tee "$_acc_out"
    _acc_rc=${PIPESTATUS[0]}
    set -e
    # `|| true`: an UNGUARDED grep here exits 1 when the harness died before
    # printing its RESULT line, which under set -e aborts the suite BEFORE
    # fail() runs -- reporting a dead harness as "0 failed". Measured.
    _acc_res="$(grep -oE 'RESULT: [0-9]+ passed, [0-9]+ failed' "$_acc_out" | tail -1 || true)"
    if python3 "$_INT_SELF_DIR/result_checks.py" acceptance "$_acc_rc" < "$_acc_out"; then
        pass "handoff-handoff directories acceptance (${_acc_res:-all assertions passed})"
    else
        fail "handoff-handoff directories acceptance (${_acc_res:-NO RESULT LINE — the harness died before printing one; exited $_acc_rc}) — see harness output above"
    fi
else
    skip "handoff-handoff directories acceptance (acceptance-handoff-dirs.sh not found)"
fi

fi  # section 23

# ============================================================
section "24. Non-interactive sandbox provisioning acceptance (#177) — test/acceptance-provision.sh"
# ============================================================
if [ "$_SECTION_ON" = true ]; then
# run-tests.sh §102 covers --provision's own guard/TOCTOU/exit-code logic
# behind a stubbed docker and a fake $0 standing in for the daemon
# supervisor (see CLAUDE.md "sandy --provision"). The real-Docker behavior a
# static check cannot see: a real --start/--stop round trip actually
# materializing a sandbox (WORKSPACE.json, version markers, no leftover
# container/lock), --provision being safely re-runnable, and — the whole
# point of #177's constraint 2 — a genuinely LIVE session being left
# completely untouched (same container id, session still alive) rather than
# bounced. Same invocation contract as §19-§23 — self-cleaning harness,
# SANDY pinned to this suite's sandy.
_acc_provision="$_INT_SELF_DIR/acceptance-provision.sh"
if [ -f "$_acc_provision" ]; then
    _acc_out="$(mktemp "$SANDY_INTEG_LOG_DIR/acceptance.XXXXXX")"
    set +e   # a failing harness exits non-zero; don't let set -e abort the suite
    SANDY="$SANDY_SCRIPT" bash "$_acc_provision" 2>&1 | tee "$_acc_out"
    _acc_rc=${PIPESTATUS[0]}
    set -e
    # `|| true`: an UNGUARDED grep here exits 1 when the harness died before
    # printing its RESULT line, which under set -e aborts the suite BEFORE
    # fail() runs -- reporting a dead harness as "0 failed". Measured.
    _acc_res="$(grep -oE 'RESULT: [0-9]+ passed, [0-9]+ failed' "$_acc_out" | tail -1 || true)"
    if python3 "$_INT_SELF_DIR/result_checks.py" acceptance "$_acc_rc" < "$_acc_out"; then
        pass "provision-non-interactive sandbox provisioning acceptance (${_acc_res:-all assertions passed})"
    else
        fail "provision-non-interactive sandbox provisioning acceptance (${_acc_res:-NO RESULT LINE — the harness died before printing one; exited $_acc_rc}) — see harness output above"
    fi
else
    skip "provision-non-interactive sandbox provisioning acceptance (acceptance-provision.sh not found)"
fi

fi  # section 24

# ============================================================
section "25. UDS cross-session delivery under accept (uds_handoff.md acceptance criterion 7.4) — test/acceptance-uds-delivery.sh"
# ============================================================
if [ "$_SECTION_ON" = true ]; then
# The one criterion the 1.10.0 probe could NOT close from where it ran. That
# probe measured Claude Code's resolver against a scratch pty session in a
# throwaway HOME; it never measured the thing sandy ships — a daemon
# container, sandy's own settings seeding, sandy's uid. So `accept actually
# lifts the hold` was established for the resolver and merely inferred for
# sandy. This closes that, with a NEGATIVE control (explicit refuse, identical
# injection) so a green result cannot mean "the agent made that file for some
# other reason". Needs credentials: the agent has to complete a turn for the
# sentinel to appear, so the harness skips loudly without them rather than
# reporting a pass that measured nothing (the §104 failure mode).
# Same invocation contract as §19-§24 — self-cleaning harness, SANDY pinned
# to this suite's sandy.
_acc_uds="$_INT_SELF_DIR/acceptance-uds-delivery.sh"
if [ -f "$_acc_uds" ]; then
    _acc_out="$(mktemp "$SANDY_INTEG_LOG_DIR/acceptance.XXXXXX")"
    set +e   # a failing harness exits non-zero; don't let set -e abort the suite
    SANDY="$SANDY_SCRIPT" bash "$_acc_uds" 2>&1 | tee "$_acc_out"
    _acc_rc=${PIPESTATUS[0]}
    set -e
    # (N noted ...) is #412: delivered but the model did not act. It does not
    # fail the section, so it is carried into the summary line, where it stays
    # visible instead of becoming a silent permanent state.
    _acc_res="$(grep -oE 'RESULT: [0-9]+ passed, [0-9]+ failed( \([0-9]+ skipped\))?( \([0-9]+ noted[^)]*\))?' "$_acc_out" | tail -1 || true)"
    if [ "$_acc_rc" -eq 0 ] && grep -q 'RESULT: 0 passed, 0 failed' "$_acc_out"; then
        skip "uds-delivery cross-session delivery acceptance (${_acc_res:-skipped}) — no Claude credentials"
    elif python3 "$_INT_SELF_DIR/result_checks.py" acceptance "$_acc_rc" < "$_acc_out"; then
        pass "uds-delivery cross-session delivery acceptance (${_acc_res:-all assertions passed})"
    else
        fail "uds-delivery cross-session delivery acceptance (${_acc_res:-NO RESULT LINE — the harness died before printing one; exited $_acc_rc}) — see harness output above"
    fi
else
    skip "uds-delivery cross-session delivery acceptance (acceptance-uds-delivery.sh not found)"
fi

fi  # section 25

# ============================================================
section "26. Named Claude sessions survive a relaunch (2.9.0) — test/acceptance-named-sessions.sh"
# ============================================================
if [ "$_SECTION_ON" = true ]; then
# run-tests.sh §204 proves each piece against stubs; this proves against the
# Claude Code the image really ships that a relaunch RESUMES each declared
# session under the same id rather than starting a copy, that the pane is
# agent view, and that an unknown session: id makes --start exit 9 with the
# container left running. Needs credentials (each session takes real turns).
_acc_ns="$_INT_SELF_DIR/acceptance-named-sessions.sh"
if [ -f "$_acc_ns" ]; then
    _acc_out="$(mktemp "$SANDY_INTEG_LOG_DIR/acceptance.XXXXXX")"
    set +e
    SANDY="$SANDY_SCRIPT" bash "$_acc_ns" 2>&1 | tee "$_acc_out"
    _acc_rc=${PIPESTATUS[0]}
    set -e
    _acc_res="$(grep -oE 'RESULT: [0-9]+ passed, [0-9]+ failed' "$_acc_out" | tail -1 || true)"
    if python3 "$_INT_SELF_DIR/result_checks.py" acceptance "$_acc_rc" < "$_acc_out"; then
        pass "named-sessions acceptance (${_acc_res:-all assertions passed})"
    else
        fail "named-sessions acceptance (${_acc_res:-NO RESULT LINE — the harness died before printing one; exited $_acc_rc}) — see harness output above"
    fi
else
    skip "named-sessions acceptance (acceptance-named-sessions.sh not found)"
fi

fi  # section 26

# ============================================================
section "27. Antigravity acceptance (#611) — test/acceptance-antigravity.sh"
# ============================================================
if [ "$_SECTION_ON" = true ]; then
# run-tests.sh §283 proves the harness refuses inside a sandy sandbox and
# fails on a failed or empty run; this proves against the agy the image really
# ships that it builds, answers headless, reaches its prompt on a first
# --start with no first-run screen, keeps its state across launches, and what
# strict egress reaches. API-key phases only: the Google sign-in and ADC phases
# need a person at a terminal, so the runner never sets ACC_AGY_LOGIN or
# ACC_AGY_ADC.
_acc_agy="$_INT_SELF_DIR/acceptance-antigravity.sh"
if [ "$HAS_GEMINI_API_KEY" != true ]; then
    skip "antigravity acceptance (no GEMINI_API_KEY)"
elif [ -f "$_acc_agy" ]; then
    _acc_out="$(mktemp "$SANDY_INTEG_LOG_DIR/acceptance.XXXXXX")"
    set +e
    SANDY="$SANDY_SCRIPT" bash "$_acc_agy" 2>&1 | tee "$_acc_out"
    _acc_rc=${PIPESTATUS[0]}
    set -e
    _acc_res="$(grep -oE 'RESULT: [0-9]+ passed, [0-9]+ failed' "$_acc_out" | tail -1 || true)"
    if python3 "$_INT_SELF_DIR/result_checks.py" acceptance "$_acc_rc" < "$_acc_out"; then
        pass "antigravity acceptance (${_acc_res:-all assertions passed})"
    else
        fail "antigravity acceptance (${_acc_res:-NO RESULT LINE — the harness died before printing one; exited $_acc_rc}) — see harness output above"
    fi
else
    skip "antigravity acceptance (acceptance-antigravity.sh not found)"
fi

fi  # section 27

# ============================================================
# Summary
# ============================================================
_section_close
COMPLETED=true
echo ""
TOTAL=$((PASS + FAIL + SKIP))
if [ "$FAIL" -eq 0 ]; then
    printf "\033[0;32mAll %d tests passed" "$((PASS))"
    if [ "$SKIP" -gt 0 ]; then
        printf " (%d skipped — see reasons above)" "$SKIP"
    fi
    printf ".\033[0m\n"
else
    printf "\033[0;31m%d/%d tests failed:\033[0m\n" "$FAIL" "$((PASS + FAIL))"
    for e in "${ERRORS[@]}"; do
        printf "  \033[0;31m- %s\033[0m\n" "$e"
    done
    if [ "$SKIP" -gt 0 ]; then
        printf "\033[0;33m(%d tests skipped — see reasons above)\033[0m\n" "$SKIP"
    fi
fi
_print_timing_table
# Under GitHub Actions: the coverage block of the job summary (D11). Never fails.
_integ_coverage_summary || true

# `|| true` is not decoration. This is a COSMETIC footer -- a timestamp, a commit
# id, clean/dirty -- and it runs AFTER COMPLETED=true, so a non-zero return here
# aborts under `set -e` with _emit_summary staying silent (it only reports when
# COMPLETED is false). That is exactly what happened on the first federated CI
# run: all 5 tests passed, the summary and timing table printed, and the suite
# then exited 1 with no diagnostic whatsoever. A provenance line must never be
# able to fail a 27-minute suite.
_run_provenance || true
[ "$FAIL" -eq 0 ] || exit 1

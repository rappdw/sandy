#!/usr/bin/env bash
# test/acceptance-antigravity.sh -- HOST-RUN acceptance for the Antigravity CLI
# agent (SANDY_AGENT=antigravity, #611). RUN THIS ON A DOCKER HOST, never inside
# a sandy sandbox: it uses sandy --start/--stop, docker and tmux (it refuses to
# run inside one, see the guard below).
#
# run-tests.sh §283 proves the documentation, the guard and the pass/fail
# arithmetic here. This proves the thing a stub cannot, against the agy the
# image really ships:
#
#   B  the image builds; `agy --version` equals the in-image .version and
#      Google's release manifest
#   N  no credential: a --start refuses with exit 6 in seconds, a headless run
#      refuses with exit 1, and no container is left
#   K  GEMINI_API_KEY: a headless answer; a first --start reaches agy's prompt
#      with no first-run screen; an interactive answer; state across two
#      launches; the hosts strict egress reached and denied (printed)
#   O  (ACC_AGY_LOGIN=1, on a terminal) a real Google sign-in through
#      `sandy --login antigravity`, then the same under that credential
#   A  (ACC_AGY_ADC=1) gcloud application-default credentials
#
# Usage:
#   bash test/acceptance-antigravity.sh                       # uses ../sandy next to this script
#   SANDY=/path/to/sandy bash test/acceptance-antigravity.sh
#
# Environment:
#   SANDY              the sandy to test (default: <script dir>/../sandy)
#   GEMINI_API_KEY     enables phase K. Read once into a private variable and
#                      unset; exported only inside the subshell of a launch
#   ACC_AGY_LOGIN=1    enables phase O (needs stdin and stdout to be a terminal)
#   ACC_AGY_ADC=1      enables phase A (needs the host ADC file)
#   ACC_AGY_REBUILD=1  phase B passes --rebuild
#   ACC_AGY_TIMEOUT    seconds per headless launch (default 300)
#   ANTIGRAVITY_MODEL  passed through untouched if set
#   SANDY_TEST_NO_ISOLATE=1   the lib's opt-out, as in every harness
#
# Exit: 0 = every check passed and at least one ran; 1 = a check failed or none
# ran; 2 = refused or a precondition is missing.
set -uo pipefail

# BEGIN acc-agy guard
if [ -e /etc/sandy-session.json ] || [ -n "${SANDY_LAUNCH_ID:-}" ] || [ -n "${SANDY_SANDBOX_NAME:-}" ]; then
    echo "Refusing: this looks like a sandy sandbox (/etc/sandy-session.json or the container's SANDY_ variables). Run this on the Docker host; tmux and docker here would reach the live session." >&2
    exit 2
fi
# END acc-agy guard

# BEGIN acc-agy tally
PASS=0; FAIL=0; SKIPPED=""; LAST=1
ck()   { local t="$1"; shift; if "$@" >/dev/null 2>&1; then printf '  PASS %s\n' "$t"; PASS=$((PASS+1)); LAST=1; else printf '  FAIL %s\n' "$t"; FAIL=$((FAIL+1)); LAST=0; fi; }
note() { printf '  NOTE %s\n' "$*"; }
skip_phase() { SKIPPED="${SKIPPED:+$SKIPPED, }$1"; printf '  SKIP phase %s: %s\n' "$1" "$2"; }
# END acc-agy tally

DIR="$(cd "$(dirname "$0")" && pwd -P)"
_SANDY_IN="${SANDY:-}"
if [ -n "$_SANDY_IN" ]; then
    SANDY="$_SANDY_IN"
else
    SANDY="$(cd "$DIR/.." && pwd -P)/sandy"
fi
_NOISO="${SANDY_TEST_NO_ISOLATE:-0}"
KEY="${GEMINI_API_KEY:-}"
HOST_ADC="$HOME/.config/gcloud/application_default_credentials.json"

# Nothing the environment brings may steer a launch: every SANDY_* but the
# lib's seed source, the key (kept privately above) and the Google credential
# variables go. Every launch below sets what it needs in its own subshell.
for _v in $(compgen -e); do
    case "$_v" in
        SANDY_HOME) ;;
        SANDY_*) unset "$_v" ;;
    esac
done
unset _v GEMINI_API_KEY SANDY_EGRESS_PROXY GOOGLE_APPLICATION_CREDENTIALS AGY_ADC_AUTH

for _t in docker python3 curl git; do
    command -v "$_t" >/dev/null 2>&1 || { echo "Missing precondition: $_t is not on PATH" >&2; exit 2; }
done
[ -x "$SANDY" ] || { echo "Missing precondition: SANDY ($SANDY) is not executable" >&2; exit 2; }
if [ "${ACC_AGY_LOGIN:-0}" = 1 ] && { [ ! -t 0 ] || [ ! -t 1 ]; }; then
    echo "ACC_AGY_LOGIN=1 needs stdin and stdout to be a terminal" >&2; exit 2
fi
if [ "${ACC_AGY_ADC:-0}" = 1 ] && [ ! -f "$HOST_ADC" ]; then
    echo "ACC_AGY_ADC=1 needs the host ADC file ($HOST_ADC)" >&2; exit 2
fi

# shellcheck source=/dev/null
. "$DIR/lib-isolated-home.sh"
[ "$_NOISO" = "1" ] || _isolate_sandy_home
SBROOT="${SANDY_HOME:-$HOME/.sandy}/sandboxes"

WSLIST=(); PARENTS=()
finish() {
    local rc=$? w p
    trap - EXIT
    for w in "${WSLIST[@]+"${WSLIST[@]}"}"; do
        python3 "$DIR/result_checks.py" timeout 120 "$SANDY" --stop --workspace "$w" </dev/null >/dev/null 2>&1 || true
    done
    for p in "${PARENTS[@]+"${PARENTS[@]}"}"; do
        case "$p" in ''|/) ;; *) rm -rf "$p" ;; esac
    done
    _cleanup_sandy_home 2>/dev/null || true
    exit "$rc"
}
trap finish EXIT
trap 'exit 130' INT TERM

QUESTION='What is 20+22? Reply with only the number.'
TO_HEADLESS="${ACC_AGY_TIMEOUT:-300}"
say() { printf '\n== %s\n' "$*"; }

# A fresh git workspace; sets MKWS. Not run in a subshell, so the lists keep it.
mkws() {
    local p
    p="$(cd "$(mktemp -d)" && pwd -P)"
    PARENTS+=("$p")
    MKWS="$p/acc-agy-$1-$$"
    mkdir -p "$MKWS" && (cd "$MKWS" && git init -q)
    WSLIST+=("$MKWS")
}
sbdir() { local d; for d in "$SBROOT"/"$(basename "$1")"-*; do [ -d "$d" ] && { printf '%s' "$d"; return 0; }; done; return 1; }
cid() { docker ps -q --filter label=sandy.daemon=true --filter "label=sandy.workspace_path=$1" 2>/dev/null | grep -m1 . || true; }
dx() { local c="$1"; shift; docker exec -u "$(id -u)" -e HOME=/home/sandy "$c" "$@"; }

# sandy_run OUT SECS KEY WS [VAR=val ...] -- SANDY-ARGS...
# Runs one launch, stdin /dev/null, under the portable timeout. KEY (may be
# empty) is exported only inside this subshell: never in argv, never in a file.
sandy_run() {
    local out="$1" secs="$2" key="$3" ws="$4"; shift 4
    local -a envs=()
    while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do envs+=("$1"); shift; done
    shift
    (
        cd "$ws" || exit 97
        if [ -n "$key" ]; then export GEMINI_API_KEY="$key"; fi
        for _kv in "${envs[@]+"${envs[@]}"}"; do export "$_kv"; done
        exec python3 "$DIR/result_checks.py" timeout "$secs" "$SANDY" --agent antigravity --workspace "$ws" "$@"
    ) </dev/null >"$out" 2>&1
}
# sandy_stop WS: tears the session down (no --agent: a control command).
sandy_stop() {
    ( cd "$1" && exec python3 "$DIR/result_checks.py" timeout 120 "$SANDY" --stop --workspace "$1" ) </dev/null >"$OUT" 2>&1
}
OUT_DIR="$(cd "$(mktemp -d)" && pwd -P)"; PARENTS+=("$OUT_DIR")
OUT="$OUT_DIR/out"
tail_on_fail() { [ "$LAST" = 1 ] || { [ -f "$1" ] && tail -n 20 "$1" | sed 's/^/    /'; }; return 0; }

answer_ok() { python3 "$DIR/result_checks.py" answer "$1" 42 < "$2"; }
pane_cap() { dx "$1" tmux capture-pane -p -t sandy 2>/dev/null; }
# The pane shows agy's prompt and none of the first-run screens.
prompt_ok() {
    local cap i=0
    while [ "$i" -lt 15 ]; do
        cap="$(pane_cap "$1")"
        if grep -Eq '^\? for shortcuts' <<<"$cap"; then
            ! grep -Eq 'Choose your color scheme|Terms of Service & Data Use|Do you trust the contents of this project|Select login method|Settings Error' <<<"$cap"
            return $?
        fi
        sleep 2; i=$((i+1))
    done
    return 1
}
# pane_ask C QUESTION ANSWER: type the question into the pane and wait for the
# answer as a whole word. A resumed conversation (--continue) keeps earlier
# answers on screen, so each follow-up in a session uses a question whose answer
# differs from every earlier one, and the check fails if the answer was already
# visible before the question was typed (it could then pass on stale text).
pane_ask() {
    local cap i=0 q="$2" a="$3"
    cap="$(pane_cap "$1")"
    if grep -Eq "(^|[^0-9A-Za-z_])$a([^0-9A-Za-z_]|\$)" <<<"$cap"; then return 1; fi
    dx "$1" tmux send-keys -t sandy -l "$q" >/dev/null 2>&1
    dx "$1" tmux send-keys -t sandy Enter >/dev/null 2>&1
    while [ "$i" -lt 60 ]; do
        sleep 2
        cap="$(pane_cap "$1")"
        grep -Eq "(^|[^0-9A-Za-z_])$a([^0-9A-Za-z_]|\$)" <<<"$cap" && return 0
        i=$((i+1))
    done
    return 1
}
has_db() {
    local f
    for f in "$1"/antigravity/gemini/antigravity-cli/conversations/*.db; do
        [ -f "$f" ] && [ ! -L "$f" ] && return 0
    done
    return 1
}
# Hosts the strict proxy allowed and every deny line, as NOTEs.
proxy_notes() {
    local log="$1/proxy.log" hosts l
    if [ ! -f "$log" ]; then note "no proxy.log in the sandbox"; return 0; fi
    hosts="$(grep -E 'sandy-proxy: allow ' "$log" | sed -E 's/.*allow :[0-9]+ ([^ ]+).*/\1/' | sort -u | tr '\n' ' ')"
    note "strict egress allowed: ${hosts:-none}"
    while IFS= read -r l; do note "$l"; done < <(grep 'sandy-proxy: deny ' "$log" || true)
    return 0
}
no_deny() { [ -f "$1/proxy.log" ] && ! grep -q 'sandy-proxy: deny ' "$1/proxy.log"; }
has_allow() { [ -f "$1/proxy.log" ] && grep -Fq "sandy-proxy: allow :443 $2" "$1/proxy.log"; }
agy_continue() {
    local procs
    procs="$(dx "$1" sh -c 'for p in /proc/[0-9]*; do tr "\000" " " < "$p/cmdline" 2>/dev/null; echo; done' 2>/dev/null)"
    grep -Eq '^([^ ]*/)?agy( .*)? --continue( |$)' <<<"$procs"
}
conv_listed() {
    local o
    o="$(dx "$1" sh -c 'cd "$SANDY_WORKSPACE" && agy conversations list' 2>&1)" || return 1
    ! grep -Fq 'No saved conversations found.' <<<"$o"
}
file_nonempty_regular() { [ -f "$1" ] && [ ! -L "$1" ] && [ -s "$1" ]; }
text_in() { grep -Fq -- "$2" "$1"; }
rc_is() { [ "$1" = "$2" ]; }
under() { [ "$1" -le "$2" ]; }

# A --start of WS under the given env, then the pane checks shared by K2/K3/O2.
# Sets START_RC and CID.
start_session() {
    local ws="$1" key="$2"; shift 2
    sandy_run "$OUT" 700 "$key" "$ws" "$@" -- --start; START_RC=$?
    CID="$(cid "$ws")"
}

BOK=1
CRED_RAN=0
OK_START=1

# ------------------------------------------------------------------ B ------
say "B. the image"
arch="$(docker version --format '{{.Server.Arch}}' 2>/dev/null)"
case "$arch" in amd64|x86_64) plat=linux_amd64 ;; arm64|aarch64) plat=linux_arm64 ;; *) plat="" ;; esac
mbase="$(grep -m1 '^_SANDY_AGY_MANIFEST_BASE=' "$SANDY" | sed -E 's/^[^=]*="?([^"]*)"?.*$/\1/')"
note "docker server arch: ${arch:-unknown}; manifest: ${mbase:-?}/${plat:-?}.json"
manifest_ver() {
    [ -n "$mbase" ] && [ -n "$plat" ] || return 0
    curl -fsSL --max-time 20 "$mbase/$plat.json" 2>/dev/null | grep -m1 -oE '"version"[[:space:]]*:[[:space:]]*"[^"]*"' | sed -E 's/.*"([^"]*)"$/\1/'
}
mv_before="$(manifest_ver)"
mkws B; WB="$MKWS"
rebuild=(); [ "${ACC_AGY_REBUILD:-0}" = 1 ] && rebuild=(--rebuild)
sandy_run "$OUT" 3600 "" "$WB" -- --build-only "${rebuild[@]+"${rebuild[@]}"}"; rc=$?
ck "B1 sandy --agent antigravity --build-only exits 0" rc_is "$rc" 0
tail_on_fail "$OUT"
[ "$LAST" = 1 ] || BOK=0
mv_after="$(manifest_ver)"
ck "B2 docker image sandy-antigravity exists" docker image inspect sandy-antigravity
[ "$LAST" = 1 ] || BOK=0
agy_v="$(docker run --rm --network none --entrypoint agy sandy-antigravity --version 2>/dev/null | tr -d '[:space:]')"
inst_v="$(docker run --rm --network none --entrypoint cat sandy-antigravity /opt/antigravity/.version 2>/dev/null | tr -d '[:space:]')"
b3_ok() { [ -n "$agy_v" ] && [ "$agy_v" = "$inst_v" ] && { [ "$inst_v" = "$mv_before" ] || [ "$inst_v" = "$mv_after" ]; }; }
ck "B3 agy --version ($agy_v) = in-image .version ($inst_v) = manifest ($mv_before before, $mv_after after the build)" b3_ok
if [ "$BOK" != 1 ]; then
    ck "image build failed; later phases not run" false
fi

# ------------------------------------------------------------------ N ------
if [ "$BOK" = 1 ]; then
    say "N. no credential: refuses, and quickly"
    mkws N; WN="$MKWS"
    nenv=(); [ -f "$HOST_ADC" ] && nenv=(SANDY_ANTIGRAVITY_AUTH=oauth)
    t0="$(date +%s)"
    sandy_run "$OUT" 120 "" "$WN" "${nenv[@]+"${nenv[@]}"}" -- --start; rc=$?
    t1="$(date +%s)"
    ck "N1 --start exits 6" rc_is "$rc" 6
    tail_on_fail "$OUT"
    ck "N1 ... within 30 s (took $((t1-t0)) s)" under "$((t1-t0))" 30
    ck "N1 ... naming 'Refusing to start Antigravity'" text_in "$OUT" "Refusing to start Antigravity"
    cn="$(cid "$WN")"
    ck "N1 ... and no container remains" test -z "$cn"
    t0="$(date +%s)"
    sandy_run "$OUT" 120 "" "$WN" "${nenv[@]+"${nenv[@]}"}" -- -p "$QUESTION"; rc=$?
    t1="$(date +%s)"
    ck "N2 headless -p exits 1" rc_is "$rc" 1
    tail_on_fail "$OUT"
    ck "N2 ... within 30 s (took $((t1-t0)) s)" under "$((t1-t0))" 30
    ck "N2 ... naming 'Refusing to start Antigravity'" text_in "$OUT" "Refusing to start Antigravity"
    cn="$(cid "$WN")"
    ck "N2 ... and no container remains" test -z "$cn"
fi

# ------------------------------------------------------------------ K ------
if [ "$BOK" = 1 ] && [ -n "$KEY" ]; then
    CRED_RAN=1
    say "K. GEMINI_API_KEY"
    mkws K1; WK1="$MKWS"
    mkws K2; WK2="$MKWS"
    sandy_run "$OUT" "$TO_HEADLESS" "$KEY" "$WK1" -- -p "$QUESTION"; rc=$?
    ck "K1 headless answers 42" answer_ok "$rc" "$OUT"
    tail_on_fail "$OUT"

    start_session "$WK2" "$KEY"
    SB2="$(sbdir "$WK2")"
    if [ "$START_RC" = 0 ] && [ -n "$CID" ]; then
        C="$CID"
        ck "K2 first --start exits 0 and a container is up" test -n "$C"
        ck "K2a agy's prompt shows and no first-run screen does" prompt_ok "$C"
        ck "K2b ~/.config is writable in the container (if not: chown it in the entrypoint's root section, step 07's known remedy)" dx "$C" sh -c '[ -w "$HOME/.config" ]'
        ref="$(dx "$C" mktemp 2>/dev/null)"
        sleep 1
        ck "K2d the typed question is answered 42 in the pane" pane_ask "$C" "$QUESTION" 42
        paths="$(dx "$C" find /home/sandy -xdev \( -type f -o -type l \) -newer "$ref" -print 2>/dev/null)"; crc=$?
        ck "K2e nothing was written under /home/sandy during the prompt${paths:+ (found: $(printf '%s' "$paths" | tr '\n' ' '))}" test "$crc" -eq 0 -a -z "$paths"
        note "K2f home census (maxdepth 3):"
        dx "$C" find /home/sandy -xdev -maxdepth 3 2>/dev/null | sed 's/^/  NOTE   /'
        sandy_stop "$WK2"; rc=$?
        ck "K2g --stop exits 0" rc_is "$rc" 0
        ck "K2g ... and the sandbox holds a conversation .db" has_db "$SB2"
    else
        ck "K2 first --start reached a running session (exit $START_RC); its in-container checks skipped" false
        tail_on_fail "$OUT"
        sandy_stop "$WK2"
    fi

    start_session "$WK2" "$KEY" SANDY_EGRESS=strict SANDY_EGRESS_LOG=1
    if [ "$START_RC" = 0 ] && [ -n "$CID" ]; then
        C="$CID"
        ck "K3 second --start (strict egress) exits 0" rc_is "$START_RC" 0
        ck "K3a agy was started with --continue" agy_continue "$C"
        ck "K3b agy conversations list shows the earlier conversation" conv_listed "$C"
        ck "K3c a different typed question (30+27) is answered 57, not by text kept from K2" pane_ask "$C" "What is 30+27? Reply with only the number." 57
        sandy_stop "$WK2"; rc=$?
        ck "K3d --stop exits 0" rc_is "$rc" 0
        ck "K3e the proxy log allowed www.gstatic.com" has_allow "$SB2" www.gstatic.com
        ck "K3f the proxy log has no deny line" no_deny "$SB2"
        proxy_notes "$SB2"
    else
        ck "K3 second --start reached a running session (exit $START_RC); its in-container checks skipped" false
        tail_on_fail "$OUT"
        sandy_stop "$WK2"
    fi

    SB1="$(sbdir "$WK1")"
    sandy_run "$OUT" "$TO_HEADLESS" "$KEY" "$WK1" SANDY_EGRESS=strict SANDY_EGRESS_LOG=1 -- -p "$QUESTION"; rc=$?
    ck "K4 strict headless answers 42" answer_ok "$rc" "$OUT"
    tail_on_fail "$OUT"
    ck "K4 ... and the launch names the extra host" text_in "$OUT" "Strict egress also allows, for the agents in this session: www.gstatic.com (antigravity)"
    ck "K4 ... and the proxy log has no deny line" no_deny "$SB1"
    proxy_notes "$SB1"

    sandy_run "$OUT" "$TO_HEADLESS" "$KEY" "$WK1" -- -p 'Create a file named acc-bypass.txt in the current directory containing the word ok, then reply DONE.'; rc=$?
    ck "K5 bypass (default): exits 0" rc_is "$rc" 0
    tail_on_fail "$OUT"
    ck "K5 ... and acc-bypass.txt exists on the host" test -f "$WK1/acc-bypass.txt"

    sandy_run "$OUT" "$TO_HEADLESS" "$KEY" "$WK1" SANDY_SKIP_PERMISSIONS=false -- -p 'Create a file named acc-deny.txt in the current directory containing the word ok, then reply DONE.'; rc=$?
    k6_ok() { if [ "$rc" = 0 ]; then text_in "$OUT" "[sandy] NOTE: agy -p exited 0 without the permission bypass"; else ! text_in "$OUT" "[sandy] NOTE: agy -p exited 0 without the permission bypass"; fi; }
    ck "K6 no bypass: the NOTE is printed if and only if the run exited 0 (exit $rc)" k6_ok
    tail_on_fail "$OUT"
    if [ -f "$WK1/acc-deny.txt" ]; then note "K6 acc-deny.txt was created (agy's behaviour)"; else note "K6 acc-deny.txt was not created (agy's behaviour)"; fi
else
    [ "$BOK" = 1 ] && skip_phase K "GEMINI_API_KEY is not set"
fi

# ------------------------------------------------------------------ O ------
if [ "$BOK" = 1 ] && [ "${ACC_AGY_LOGIN:-0}" = 1 ]; then
    CRED_RAN=1
    say "O. a real Google sign-in"
    mkws O; WO="$MKWS"
    echo "  Sign in with Google in the pane that follows, paste the code back, then leave agy."
    echo "  The pane reports whether the sign-in was saved and waits for Enter."
    ( cd "$WO" && unset GEMINI_API_KEY && "$SANDY" --login antigravity --workspace "$WO" )
    SBO="$(sbdir "$WO")"
    tok="$SBO/antigravity/gemini/antigravity-cli/antigravity-oauth-token"
    ck "O0 the sign-in token is a non-empty regular file, not a link" file_nonempty_regular "$tok"
    if [ "$LAST" = 1 ]; then
        sandy_run "$OUT" "$TO_HEADLESS" "" "$WO" SANDY_ANTIGRAVITY_AUTH=oauth -- -p "$QUESTION"; rc=$?
        ck "O1 headless under oauth answers 42" answer_ok "$rc" "$OUT"
        tail_on_fail "$OUT"

        start_session "$WO" "" SANDY_ANTIGRAVITY_AUTH=oauth SANDY_EGRESS=strict SANDY_EGRESS_LOG=1
        if [ "$START_RC" = 0 ] && [ -n "$CID" ]; then
            C="$CID"
            ck "O2 --start under oauth and strict egress exits 0" rc_is "$START_RC" 0
            ck "O2 ... agy's prompt shows and no first-run screen does" prompt_ok "$C"
            ck "O2 ... a typed question (25+26) is answered 51, not by text kept from earlier launches" pane_ask "$C" "What is 25+26? Reply with only the number." 51
            sandy_stop "$WO"; rc=$?
            ck "O2 ... --stop exits 0" rc_is "$rc" 0
            ck "O2 ... the proxy log has no deny line" no_deny "$SBO"
            note "O2 is the M13 measurement under real strict egress:"
            proxy_notes "$SBO"
        else
            ck "O2 --start under oauth reached a running session (exit $START_RC); its in-container checks skipped" false
            tail_on_fail "$OUT"
            sandy_stop "$WO"
        fi

        sandy_run "$OUT" "$TO_HEADLESS" "acc-agy-invalid-key-0000" "$WO" SANDY_ANTIGRAVITY_AUTH=api_key -- -p "$QUESTION"; rc=$?
        o3_ok() { [ "$rc" != 0 ] && ! answer_ok 0 "$OUT"; }
        ck "O3 an invalid key under api_key fails (exit $rc): agy used the key, not the sign-in in the home" o3_ok

        sandy_run "$OUT" "$TO_HEADLESS" "" "$WO" SANDY_ANTIGRAVITY_AUTH=oauth -- -p "$QUESTION"; rc=$?
        ck "O4 headless under oauth answers 42 again (modelProvider removed, the sign-in survived)" answer_ok "$rc" "$OUT"
        tail_on_fail "$OUT"

        sandy_run "$OUT" "$TO_HEADLESS" "" "$WO" SANDY_ANTIGRAVITY_AUTH=oauth SANDY_EGRESS=strict SANDY_EGRESS_LOG=1 -- -p "$QUESTION"; rc=$?
        ck "O5 strict headless under oauth answers 42" answer_ok "$rc" "$OUT"
        tail_on_fail "$OUT"
        ck "O5 ... and the proxy log has no deny line" no_deny "$SBO"
        proxy_notes "$SBO"
    else
        ck "O sign-in was not saved; O1 to O5 not run" false
    fi
else
    [ "$BOK" = 1 ] && skip_phase O "ACC_AGY_LOGIN=1 is not set"
fi

# ------------------------------------------------------------------ A ------
if [ "$BOK" = 1 ] && [ "${ACC_AGY_ADC:-0}" = 1 ]; then
    say "A. gcloud ADC"
    mkws A; WA="$MKWS"
    sandy_run "$OUT" "$TO_HEADLESS" "" "$WA" SANDY_ANTIGRAVITY_AUTH=adc -- -p "$QUESTION"; rc=$?
    ck "A1 headless under adc answers 42" answer_ok "$rc" "$OUT"
    tail_on_fail "$OUT"
    if [ "$LAST" = 0 ] && [ -n "${GOOGLE_CLOUD_PROJECT:-}" ]; then
        sandy_run "$OUT" "$TO_HEADLESS" "" "$WA" SANDY_ANTIGRAVITY_AUTH=adc SANDY_EXTRA_ENV=GOOGLE_CLOUD_PROJECT -- -p "$QUESTION"; rc=$?
        if answer_ok "$rc" "$OUT"; then note "A1 rerun with SANDY_EXTRA_ENV=GOOGLE_CLOUD_PROJECT answered 42: ADC needs the project forwarded"; else note "A1 rerun with SANDY_EXTRA_ENV=GOOGLE_CLOUD_PROJECT did not answer 42 either (exit $rc)"; fi
    fi
else
    [ "$BOK" = 1 ] && skip_phase A "ACC_AGY_ADC=1 is not set"
fi

if [ "$BOK" = 1 ] && [ "$CRED_RAN" = 0 ]; then
    ck "no credential phase ran: set GEMINI_API_KEY, or ACC_AGY_LOGIN=1 on a terminal" false
fi

# BEGIN acc-agy result
echo
_sfx=""; [ -z "$SKIPPED" ] || _sfx=" (skipped: $SKIPPED)"
printf 'RESULT: %d passed, %d failed%s\n' "$PASS" "$FAIL" "$_sfx"
[ "$FAIL" -eq 0 ] && [ "$PASS" -gt 0 ]
# END acc-agy result

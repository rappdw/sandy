#!/usr/bin/env bash
# Step 11, measurement M13 (operator-assisted): which hosts agy contacts when it is
# signed in with Google OAuth. Run it in a new tmux window of a sandy session (as
# M11 was), NOT on a bare host shell: it needs no Docker and no tmux of its own.
#
#   bash steps/11-agy-egress-measure.sh [AGY_BINARY]
#   bash steps/11-agy-egress-measure.sh --selftest [AGY_BINARY]   # no sign-in: a dummy key
#
# What it does:
#   1. starts a small logging CONNECT proxy on 127.0.0.1 (python3, forwards traffic,
#      records only "CONNECT host:port", never a payload);
#   2. runs agy with HTTPS_PROXY pointing at it and a throwaway HOME:
#      phase "tui": interactive. Sign in (1. Google OAuth), answer every screen with
#        its default, then type:  list the files here, then create hello.txt containing hi
#        wait for the answer, and quit (Ctrl-C twice);
#      phase "print": one headless `agy -p` with the same sign-in;
#   3. prints the distinct hosts of each phase, and for each whether sandy's strict
#      allowlist (the default list, plus www.gstatic.com when antigravity runs) covers it;
#   4. deletes the throwaway HOME (the sign-in token with it) and everything else it made.
# It prints host names only. Nothing it prints is secret.
set -euo pipefail
SELFTEST=0
if [ "${1:-}" = --selftest ]; then SELFTEST=1; shift; fi
AGY="${1:-/tmp/claude-1001/s/906861439941/scratchpad/agy10/bin/agy}"
[ -x "$AGY" ] || { echo "no agy binary at $AGY" >&2; exit 1; }
command -v python3 >/dev/null || { echo "python3 is needed" >&2; exit 1; }
S="$(mktemp -d "${TMPDIR:-/tmp}/agy-m13.XXXXXX")"
PP=""
cleanup() { [ -z "$PP" ] || kill "$PP" 2>/dev/null || true; rm -rf "$S"; }
trap cleanup EXIT
mkdir -p "$S/home" "$S/ws"
( cd "$S/ws" && git init -q && git -c user.name=t -c user.email=t@t commit -q --allow-empty -m init ) || true
cat > "$S/proxy.py" <<'PY'
import socket, sys, threading, time
port_file, log_file = sys.argv[1], sys.argv[2]
log = open(log_file, "a", buffering=1)
def pipe(a, b):
    try:
        while True:
            d = a.recv(65536)
            if not d:
                break
            b.sendall(d)
    except Exception:
        pass
    finally:
        for s in (a, b):
            try:
                s.shutdown(socket.SHUT_RDWR)
            except Exception:
                pass
def handle(c):
    try:
        buf = b""
        while b"\r\n\r\n" not in buf:
            d = c.recv(4096)
            if not d:
                return
            buf += d
        meth, target = buf.split(b"\r\n", 1)[0].decode("latin1").split(" ")[:2]
        phase = open(port_file + ".phase").read().strip()
        log.write("%s %s %s\n" % (phase, meth, target))
        if meth != "CONNECT":
            c.sendall(b"HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n")
            return
        h, p = target.rsplit(":", 1)
        u = socket.create_connection((h, int(p)), timeout=20)
        u.settimeout(None)
        c.sendall(b"HTTP/1.1 200 Connection established\r\n\r\n")
        rest = buf.split(b"\r\n\r\n", 1)[1]
        if rest:
            u.sendall(rest)
        threading.Thread(target=pipe, args=(c, u), daemon=True).start()
        pipe(u, c)
    except Exception as e:
        log.write("error %r\n" % (e,))
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 0))
s.listen(64)
open(port_file, "w").write(str(s.getsockname()[1]))
while True:
    c, _ = s.accept()
    threading.Thread(target=handle, args=(c,), daemon=True).start()
PY
echo tui > "$S/port.phase"
python3 -I "$S/proxy.py" "$S/port" "$S/hosts.log" &
PP=$!
for _ in $(seq 50); do [ -s "$S/port" ] && break; sleep 0.1; done
[ -s "$S/port" ] || { echo "the logging proxy did not start" >&2; exit 1; }
PX="http://127.0.0.1:$(cat "$S/port")"
run_agy() {
    ( cd "$S/ws" && env -i PATH=/usr/bin:/bin HOME="$S/home" USER=sandy LOGNAME=sandy TERM="${TERM:-xterm-256color}" \
        LANG=C.UTF-8 AGY_CLI_DISABLE_AUTO_UPDATE=true HTTPS_PROXY="$PX" ${EXTRA_ENV:+"$EXTRA_ENV"} "$AGY" "$@" )
}
EXTRA_ENV=""
if [ "$SELFTEST" = 1 ]; then
    EXTRA_ENV="GEMINI_API_KEY=AIzaSelfTestNotAKey000000000000000000"
    echo "selftest: skipping the interactive phase; a dummy key with modelProvider gemini"
    echo print > "$S/port.phase"
    run_agy --settings '{"modelProvider":"gemini"}' -p "Reply with the single word PONG" </dev/null >/dev/null 2>&1 || true
else
    echo "Phase tui: sign in, answer each screen with its default, type the prompt, wait, then Ctrl-C twice."
    run_agy || true
    echo print > "$S/port.phase"
    echo "Phase print: one headless run (about 10 s)..."
    run_agy --dangerously-skip-permissions -p "Reply with the single word PONG" </dev/null >/dev/null 2>&1 || echo "  (agy -p exited non-zero)"
fi
sleep 2
covered() {   # sandy's strict allowlist for an antigravity session, by the proxy's rule
    case "$1" in
        api.anthropic.com|statsig.anthropic.com|api.openai.com|generativelanguage.googleapis.com|oauth2.googleapis.com|accounts.google.com) return 0 ;;
        www.gstatic.com) return 0 ;;   # added only when antigravity runs (step 11)
        *.anthropic.com|*.openai.com|*.googleapis.com) return 0 ;;
    esac
    return 1
}
for ph in tui print; do
    echo "== hosts contacted in phase $ph =="
    awk -v p="$ph" '$1==p && $2=="CONNECT" {print $3}' "$S/hosts.log" | sort -u | while IFS= read -r hp; do
        h="${hp%:*}"
        if covered "$h"; then printf '  %-50s covered\n' "$hp"; else printf '  %-50s NOT COVERED\n' "$hp"; fi
    done
done
printf "proxy errors: %s\n" "$(grep -c "^error" "$S/hosts.log" || true)"
echo "Done. The throwaway home (and the sign-in token) is deleted on exit."

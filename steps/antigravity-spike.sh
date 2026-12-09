#!/usr/bin/env bash
# Antigravity CLI (agy) spike for PLAN.md decision D13.
#
# Run on a Docker host (macOS or Linux), never inside a sandy sandbox. It runs agy in
# throwaway containers with no keyring (as in sandy) and writes a report answering:
#   Q1 the release manifest and checksum, and the pinned download verifies
#   Q2 where a sign-in is stored when there is no keyring
#   Q3 whether `agy -p` prints when stdout is not a terminal
#   Q4 whether modelProvider/GEMINI_API_KEY or AGY_ADC_AUTH win over a sign-in in the home
#   Q5 what headless agy does with no credential (exit code, how long)
#   Q6 whether --settings exists, and everything agy writes under its home
#
# One step is interactive: you sign in to agy inside a container (Q2). Have a Google
# account that can use Antigravity CLI. No API key is needed: Q4 uses a deliberately
# invalid key, so a failing run shows agy used the key rather than the sign-in.
#
# Usage: bash steps/antigravity-spike.sh [OUTPUT_DIR]
# The output directory holds your agy sign-in afterwards. Delete it when done.
set -euo pipefail

if [ -f /etc/sandy-session.json ]; then
    echo "Refusing: this is a sandy sandbox. Run the spike on the Docker host." >&2
    exit 2
fi
command -v docker >/dev/null || { echo "docker not found" >&2; exit 2; }
command -v curl >/dev/null || { echo "curl not found" >&2; exit 2; }

OUT="${1:-$HOME/agy-spike-$(date -u +%Y%m%dT%H%M%SZ)}"
mkdir -p "$OUT/home"
OUT="$(cd "$OUT" && pwd -P)"
HOMEDIR="$OUT/home"
REPORT="$OUT/report.md"
IMAGE="agy-spike:local"
BASE_URL="https://antigravity-cli-auto-updater-974169037036.us-central1.run.app"

say() { printf '%s\n' "$*" | tee -a "$REPORT"; }
section() { printf '\n## %s\n\n' "$*" | tee -a "$REPORT"; }
sha512_of() {
    if command -v sha512sum >/dev/null; then sha512sum "$1" | awk '{print $1}'
    else shasum -a 512 "$1" | awk '{print $1}'; fi
}
# Every file under the home, with size, never contents (it holds a credential).
home_listing() {
    (cd "$HOMEDIR" && find . -mindepth 1 \( -type f -o -type l \) -print | LC_ALL=C sort | while IFS= read -r f; do
        printf '%s\t%s\n' "$f" "$( { wc -c < "$f" 2>/dev/null || echo '?'; } | tr -d ' ')"
    done)
}

: > "$REPORT"
say "# agy spike report"
say ""
say "- run at: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
say "- host: $(uname -s) $(uname -m); docker server arch: $(docker version --format '{{.Server.Arch}}')"

# ---------------------------------------------------------------- Q1
section "Q1. Release manifest and pinned download"
case "$(docker version --format '{{.Server.Arch}}')" in
    amd64|x86_64) PLAT=linux_amd64 ;;
    arm64|aarch64) PLAT=linux_arm64 ;;
    *) echo "unsupported docker arch" >&2; exit 2 ;;
esac
for p in linux_amd64 linux_arm64; do
    curl -fsSL "$BASE_URL/manifests/$p.json" -o "$OUT/manifest-$p.json"
    say "- \`$p\` manifest saved to \`manifest-$p.json\`:"
    say '```json'
    say "$(cat "$OUT/manifest-$p.json")"
    say '```'
done
M="$OUT/manifest-$PLAT.json"
field() { sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" "$M" | head -n 1; }
VERSION="$(field version)"; URL="$(field url)"; WANT="$(field sha512)"
say "- using $PLAT: version \`$VERSION\`"
say "- url: \`$URL\`"
curl -fsSL "$URL" -o "$OUT/agy-download"
GOT="$(sha512_of "$OUT/agy-download")"
if [ "$GOT" = "$WANT" ]; then say "- sha512 matches the manifest"; else say "- **sha512 MISMATCH**: got $GOT"; exit 1; fi
case "$URL" in
    *.tar.gz*)
        say "- tarball members:"; say '```'; say "$(tar -tzf "$OUT/agy-download")"; say '```'
        mkdir -p "$OUT/bin"
        member="$(tar -tzf "$OUT/agy-download" | grep -m1 -E '(^|/)antigravity$')"
        tar -xzf "$OUT/agy-download" -C "$OUT/bin" "$member"
        mv "$OUT/bin/$member" "$OUT/bin/agy" ;;
    *) mkdir -p "$OUT/bin"; cp "$OUT/agy-download" "$OUT/bin/agy" ;;
esac
chmod 755 "$OUT/bin/agy"

docker build -q -t "$IMAGE" - >/dev/null <<'DOCKERFILE'
FROM debian:stable-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates && rm -rf /var/lib/apt/lists/*
DOCKERFILE

# Run agy in a fresh container: no keyring, no auto-update, the spike home as $HOME.
run_agy() {
    docker run --rm -i --user "$(id -u):$(id -g)" \
        -e HOME=/home/spike -e AGY_CLI_DISABLE_AUTO_UPDATE=true "$@"
}
VOLS=(-v "$OUT/bin/agy:/usr/local/bin/agy:ro" -v "$HOMEDIR:/home/spike" -w /home/spike)
say "- \`agy --version\` in the container: \`$(run_agy "${VOLS[@]}" "$IMAGE" agy --version 2>&1 | head -n 1)\`"

# ---------------------------------------------------------------- Q5
section "Q5. Headless with no credential"
start=$(date +%s)
set +e
run_agy "${VOLS[@]}" "$IMAGE" timeout 120 agy -p "Reply with the word PONG" \
    </dev/null >"$OUT/q5.stdout" 2>"$OUT/q5.stderr"
rc=$?
set -e
say "- exit code: $rc (124 means it was still waiting after 120 s); took $(( $(date +%s) - start )) s"
say "- stdout bytes: $(wc -c < "$OUT/q5.stdout" | tr -d ' '); stderr (first 15 lines):"
say '```'; say "$(head -n 15 "$OUT/q5.stderr")"; say '```'

# ---------------------------------------------------------------- Q6a
section "Q6. Flags"
run_agy "${VOLS[@]}" "$IMAGE" agy --help >"$OUT/help.txt" 2>&1 || true
say "- full \`agy --help\` saved to \`help.txt\`"
if grep -q -- '--settings' "$OUT/help.txt"; then say "- \`--settings\` appears in --help"; else say "- \`--settings\` does NOT appear in --help"; fi
set +e
run_agy "${VOLS[@]}" "$IMAGE" agy --settings '{"modelProvider":"gemini"}' --version >"$OUT/q6-settings.out" 2>&1
rc=$?
set -e
say "- \`agy --settings '{...}' --version\` exit code: $rc; output: \`$(head -n 2 "$OUT/q6-settings.out" | tr '\n' ' ')\`"
home_listing > "$OUT/home-before-login.tsv"

# ---------------------------------------------------------------- Q2
section "Q2. Sign-in storage with no keyring"
cat <<'MSG'

=== Interactive step ===
agy will start in a container. Sign in with your Google account when it asks,
answer any first-run screens, send one short prompt to confirm it works, then quit
agy (its quit command, or Ctrl-C twice). The spike continues after it exits.
Note any first-run screens you see (theme, trust, telemetry...): step 10 needs them.

MSG
printf 'Press Enter to start agy... '; read -r _
docker run --rm -it --user "$(id -u):$(id -g)" -e HOME=/home/spike \
    -e AGY_CLI_DISABLE_AUTO_UPDATE=true "${VOLS[@]}" "$IMAGE" agy || true
home_listing > "$OUT/home-after-login.tsv"
say "- files added or changed by the sign-in (path, bytes; contents are never read):"
say '```'
say "$(diff "$OUT/home-before-login.tsv" "$OUT/home-after-login.tsv" | sed -n 's/^> //p')"
say '```'
printf 'First-run screens you saw (one line, Enter for none): '; read -r screens
say "- first-run screens reported by the operator: ${screens:-none}"

# ---------------------------------------------------------------- Q3
section "Q3. Headless output when stdout is not a terminal"
set +e
run_agy "${VOLS[@]}" "$IMAGE" timeout 180 agy -p "Reply with the single word PONG" \
    </dev/null >"$OUT/q3-pipe.stdout" 2>"$OUT/q3-pipe.stderr"
rc_pipe=$?
run_agy "${VOLS[@]}" "$IMAGE" timeout 180 agy -p "Reply with the single word PONG" --output-format json \
    </dev/null >"$OUT/q3-json.stdout" 2>"$OUT/q3-json.stderr"
rc_json=$?
set -e
say "- plain, stdout to a file: exit $rc_pipe, stdout: \`$(head -c 200 "$OUT/q3-pipe.stdout" | tr '\n' ' ')\`"
say "- \`--output-format json\`, stdout to a file: exit $rc_json, stdout (first 300 bytes): \`$(head -c 300 "$OUT/q3-json.stdout" | tr '\n' ' ')\`"

# ---------------------------------------------------------------- Q4
section "Q4. Does the selected mode win over the sign-in in the home?"
SETTINGS="$HOMEDIR/.gemini/antigravity-cli/settings.json"
mkdir -p "$(dirname "$SETTINGS")"
[ -f "$SETTINGS" ] && cp "$SETTINGS" "$OUT/settings.json.orig"
printf '{"modelProvider": "gemini"}\n' > "$SETTINGS"
set +e
run_agy -e GEMINI_API_KEY=invalid-spike-key "${VOLS[@]}" "$IMAGE" timeout 180 agy -p "Reply with the single word PONG" \
    </dev/null >"$OUT/q4-key.stdout" 2>"$OUT/q4-key.stderr"
rc_key=$?
set -e
if [ -f "$OUT/settings.json.orig" ]; then cp "$OUT/settings.json.orig" "$SETTINGS"; else rm -f "$SETTINGS"; fi
say "- modelProvider=gemini + an INVALID GEMINI_API_KEY + the sign-in present: exit $rc_key"
say "  stdout: \`$(head -c 200 "$OUT/q4-key.stdout" | tr '\n' ' ')\`; stderr: \`$(head -n 3 "$OUT/q4-key.stderr" | tr '\n' ' ')\`"
say "  (a failure mentioning the key means the API-key mode won; PONG means agy used the sign-in)"
set +e
run_agy -e AGY_ADC_AUTH=true "${VOLS[@]}" "$IMAGE" timeout 180 agy -p "Reply with the single word PONG" \
    </dev/null >"$OUT/q4-adc.stdout" 2>"$OUT/q4-adc.stderr"
rc_adc=$?
set -e
say "- AGY_ADC_AUTH=true with NO ADC file + the sign-in present: exit $rc_adc"
say "  stdout: \`$(head -c 200 "$OUT/q4-adc.stdout" | tr '\n' ' ')\`; stderr: \`$(head -n 3 "$OUT/q4-adc.stderr" | tr '\n' ' ')\`"
say "  (a credentials error means ADC mode won; PONG means agy used the sign-in)"

# ---------------------------------------------------------------- Q6b
section "Q6. Everything agy wrote under its home"
home_listing > "$OUT/home-final.tsv"
say '```'; say "$(cat "$OUT/home-final.tsv")"; say '```'

section "Done"
say "- report: $REPORT"
say "- **$HOMEDIR holds your agy sign-in.** Delete it when done: rm -rf '$OUT'"
echo
echo "Report written to $REPORT. Send it back (it contains no credential values)."

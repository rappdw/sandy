# Step 06: Antigravity: the agent name and a verified image layer that follows Google's manifest (#611)

Part of #611 and #610. Nothing here closes an issue (PLAN.md, "Which step closes
which issue": steps 06 to 11 say `Part of`). Suggested commit subject:

    step 06: Antigravity: the agent name and a pinned, verified image layer (#611)

(the brief's title). The body ends `Part of #611.` and `Part of #610.` and carries
no closing keyword anywhere.

**The step can be planned as briefed.** It changes no row of the PLAN.md Decisions
table, no security invariant, no compatibility rule and no record under
`decisions/`. `SANDY_VERSION` is not touched (D5). `schema_version` stays `4`: the
`agents[]` entry is additive.

**Settled by the operator on 2026-12-09** (see "Operator answers" at the end):

- **Option B: sandy follows Google's manifest, with no pin.** Sandy holds no agy
  version, tarball URL or sha512. Each image build reads the manifest for its
  architecture and verifies the tarball against the manifest's `sha512`. A
  host-side update check rebuilds the image when the manifest names a newer
  release, the way codex, opencode, gemini, claude and mirror rebuild today.
  - **Known cost, accepted by the operator:** agy's first-run screens and flags can
    change under sandy whenever Google ships a release. Steps 09 and 10 map flags
    and seed first-run screens against the version the spike measured (1.5.26).
    A later agy can add or move a screen, and a daemon session could then park
    on it. That is the "a daemon session must never come up inert" invariant, so
    those steps must detect an unknown screen and refuse loudly, not assume.
    Step 12's real-login acceptance run is the check before release.
  - **Rejected, option A (a pin in sandy's source):** it would have kept sandy on
    a measured version and anchored the sha512 in a reviewed commit. The cost was
    a sandy change for every agy release (Google ships almost daily: 1.5.26 and
    1.5.27 came a day apart), with users lagging behind.
- **The §201 edit is approved** (section 8).

**Two choices this plan makes that the operator may want to overrule** (I
recommend both; neither blocks implementation):

1. **The manifest's `url` must start with
   `https://storage.googleapis.com/antigravity-public/antigravity-cli/`.** The
   build refuses any other URL before fetching it. Under option B the manifest
   decides both the bytes and their checksum, so this prefix is the one thing
   sandy still fixes about where agy comes from: an allowlist, not trust in
   whatever the manifest says. The cost: if Google moves the tarballs, builds fail
   loudly, naming the URL, until a sandy release widens the prefix. An existing
   image keeps running (#218 Layer 2).
2. **The build fails when the installed binary's `agy --version` is not the
   manifest's `version`.** Otherwise a mismatch would make the update check see a
   "newer" release at every launch and rebuild forever. That is the codex loop
   fixed in 2.8.0 (SPEC §17). With this check, a mismatch becomes a failed build
   instead, which the existing failed-rebuild backoff holds for 30 minutes. The
   spike measured the two as equal (`1.5.26` for both).

Things the operator should know:

3. **`sandy-full` gets agy too** (the brief's "combo image's install step"). Every
   combo user rebuilds `sandy-full` once after this merges, because
   `Dockerfile.full` changes. Under option B they also rebuild it whenever a
   combo **containing antigravity** sees a newer agy. The image grows by the
   static binary, about 320 MB (amd64) or 300 MB (arm64) uncompressed, for every
   combo user.
4. **`agents[]` entry.** `stability: "experimental"` (Mirror's precedent; the agent
   does not launch yet). `credentials.probe_order` is D11's order, named
   `["sandbox_oauth_token", "GEMINI_API_KEY", "host_adc"]`. Step 08 implements it
   and may rename an entry before 2.13.0 ships.
5. **The spike report is committed with this step.** So is
   `steps/antigravity-spike.sh`, which D13 names. Both are untracked now.

## 1. Outcome

`antigravity` is a valid value of `SANDY_AGENT` and `--agent`. It is listed in
`--print-schema`'s `agents[]` (image `sandy-antigravity`, `experimental`) and
accepted by both feature-manifest projectors. It is not a member of `all`.

`sandy --agent antigravity --build-only` generates `$SANDY_HOME/Dockerfile.antigravity`
and builds `sandy-antigravity` through the normal Phase 2 path:

- The build is gated by `_sandy_build_allowed`, hashed into
  `.build_hash_antigravity`, cleared by `--rebuild`, and held back by the
  failed-rebuild backoff.
- The Dockerfile sets `AGY_CLI_DISABLE_AUTO_UPDATE=true`.
- The build fetches Google's manifest for the build architecture
  (`dpkg --print-architecture`: amd64 or arm64; anything else fails) and
  validates its three fields. It downloads the manifest's `url`, which must lie
  under Google's agy bucket, checks the tarball against the manifest's
  `sha512`, installs the single `antigravity` member as `/usr/local/bin/agy`,
  checks that `agy --version` equals the manifest's `version`, and writes the
  version to `/opt/antigravity/.version`, failing on an empty one.
- Any failure fails the build with a `sandy: ` message: an unreachable or
  malformed manifest, a URL outside the bucket, a failed download, a sha512 or
  version mismatch, or a missing member.

`sandy-full` installs agy with a byte-identical block.

A launch with antigravity in its agent set runs `_check_antigravity_update` with
the other update checks. Like them, it is skipped under `SANDY_OFFLINE=1`.

- **An empty version file:** the image is rebuilt.
- **The manifest (for the host's architecture) names a newer version than the
  image's:** it prints `Antigravity CLI update available: <inst> → <latest>`, adds
  `antigravity@<latest>` to the failed-rebuild target, and sets `NEEDS_BUILD`. The
  rebuild then goes through `_sandy_build_allowed`.
- **An unreachable or junk manifest:** nothing changes; the image is stale but
  working.

Every launch that names antigravity refuses, except `--build-only`: alone or in a
combo, from the environment, config or `--agent`, foreground, headless or daemon.
The refusal happens before any Dockerfile, sandbox or container is made, with a
message that the agent is not complete yet. A `--start` supervisor writes the
`.fatal` marker, so its client exits 6. `sandy --login antigravity` says the same
instead of "unknown agent".

`--print-state`'s `installed_images` and the dead-owner container lister recognise
`sandy-antigravity`.

## 2. Findings

Read or run on branch `step-06-agy-image-layer` at `c6a593e` (`SANDY_VERSION`
`2.13.0-dev`). Line numbers drift; search by the quoted text.

### Network facts checked from this machine on 2026-12-09 (00:36 UTC)

Scratch: `/tmp/claude-1001/s/906861439941/scratchpad/step06-net/`.

| What | How | Result |
|---|---|---|
| Current manifests | `curl …/manifests/linux_amd64.json`, `linux_arm64.json` | Both now say **1.5.27**. Pretty-printed JSON, one key per line: `{\n  "version": "1.5.27",\n  "url": "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.27-6126849739325440/linux-x64/cli_linux_x64.tar.gz",\n  "sha512": "10e4…f8be"\n}`. arm64: `…/linux-arm/cli_linux_arm64.tar.gz`. The two platforms carry the same version. |
| Older release after the manifest moved | `curl -I` on both 1.5.26 URLs | `HTTP/2 200` for both. That does not matter under option B, but it means a manifest that briefly lags still points at a live object. |
| A versioned manifest | `…/manifests/linux_amd64/1.5.26.json`, `…/manifests/1.5.26/linux_amd64.json` | `404`. `?version=1.5.26` is ignored (it serves 1.5.27). Only "latest" exists, which is all option B needs. |
| Listing the bucket | `storage/v1/b/antigravity-public/o?prefix=antigravity-cli/` | `401` (anonymous listing denied). |
| arm64 1.5.26 tarball | streamed through `tar -tvzf` and `sha512sum` | One member, `-rwxr-xr-x root/root 300700648 antigravity`, sha512 equal to the spike's manifest value. The manifest's checksum does match the bytes it names, on arm64 as well. |
| Tar member of the 1.5.27 tarballs (both arches) | ranged first 64 KB, decoded the ustar header | name `antigravity`, mode `0000755`, typeflag `0` (regular file). |

**What I could not check here:**

- running the arm64 binary;
- any `docker build` (no Docker here, and it must not be run);
- whether `agy --version` always equals the manifest `version` beyond 1.5.26
  (the spike, Q1). Choice 2 above turns a future mismatch into a loud build
  failure rather than a rebuild loop.

### From the spike report (D13)

- **Q1:** the manifest fields are `version`, `url` and `sha512`. Each tarball holds
  a single `antigravity` (0755, statically linked Go); install it as `agy`.
  `agy --version` prints `1.5.26`, equal to the manifest's version.
- **Q6:** `AGY_CLI_DISABLE_AUTO_UPDATE` is honoured (no update attempted).
- **Q5:** the 60 s hang with no credential. This is why this step refuses every
  launch until the credential step lands.

### How the other agents' freshness works (matched here)

- **Image builds** are always `docker build --no-cache`, so each rebuild installs
  whatever the registry calls latest at build time (npm, PyPI, Claude's
  installer). The Dockerfile text names no version, so `BUILD_HASH` does not move
  when a release appears. The **update check** is what triggers that rebuild.
- **`_check_<agent>_update`** (~22142–22220):
  - reads `/opt/<agent>/.version` with `docker run --rm --entrypoint cat`;
  - calls `_sandy_agent_version_empty` (an empty file means rebuild, a failed probe
    means unknown);
  - fetches `latest` with `curl -fsSL --max-time 5 … || true`;
  - when `[ -n "$latest" ] && [ -n "$inst" ] && _ver_lt "$inst" "$latest"`, prints
    `info "<Name> update available: $inst → $latest"`, appends `<agent>@$latest`
    to `_SANDY_AGENT_BUILD_TARGET` and returns 0. Otherwise it returns 1.
  - A parse failure is "no update" (stale but working).
- **Offline:** the whole update-check block is skipped under `SANDY_OFFLINE=1`
  (#219). A required build (missing image, changed inputs, rebuilt base) still
  runs, because it is not a check. If its resources are unreachable,
  `_sandy_build_allowed` keeps an existing image with a warning, or exits 1 when
  there is none.
- **A failed optional rebuild** keeps the existing image (#218 Layer 2) and is
  recorded in `.build_failed_<suffix>`. The key includes the target, so a newer
  release retries at once and the same one waits 30 minutes.
- **The calls:** `_sandy_agent_has mirror && _check_mirror_update && NEEDS_BUILD=true`
  (~22310). The check-order comment at ~22231 and SPEC §5 list
  `claude,gemini,codex,opencode,mirror`.

### How agents are wired today (what the new name must touch)

- **Validation:** `case "$_a" in claude|gemini|codex|opencode|grok|mirror) ;;` and
  the `Invalid agent … (valid: claude, gemini, codex, opencode, grok, mirror, or
  comma-separated combo)` line (~20125). §208(18) evals the range
  `/^# Parse comma-separated agent list and validate/,/^_SANDY_IS_MULTI=false/`.
- **Image name:** `case "$SANDY_AGENT" in … mirror) IMAGE_NAME="sandy-mirror" ;;` (~20170).
- **`ensure_agent_dockerfile`** (~17591) and the `DOCKERFILE_PATH`/`BUILD_HASH_FILE_NAME`
  case (~20210). Both have claude as the `*)` default.
- **`_sandy_clear_build_cache`** (~18473): one `rm -f` naming every hash file.
- **`--build-only`** exits after Phase 2 (~22386). Nothing between agent resolution
  and that exit creates the sandbox directory (the mkdirs are at ~22970 and inside
  `_sandy_approve_only_finish`). `ensure_build_files` runs *before* resolution, for
  every launch.
- **`--start` refusals:**
  - `_sandy_daemon_fatal` (~667) writes `.fatal`, and the client exits 6.
  - On a tty, the approval pre-pass runs the resolver first, and a refusal there
    makes the client exit 6 (~18033).
- **`--print-schema` `agents[]`:** hand-written `printf`s (~6847–6890), `name` then
  `image` first. §148(16) parses `"name":"\([a-z]*\)","image":"sandy-.*`.
  §148(16)/(17) require the list to equal, **in order**, the JS projector's
  `const AGENTS = [...]` (~1608) and the jq projector's `def agents_known: [...]` (~1714).
- **Image-name lists:**
  - the dead-owner lister's pass 1 (~7632);
  - `installed_images` (~7943/7945).

  §28a2 greps the substrings `sandy-opencode|sandy-grok|sandy-mirror|sandy-full` and
  `sandy-opencode sandy-grok sandy-mirror sandy-full`, so **the new name goes after
  `sandy-full`**.
- **Other §28a2 greps:** `claude|gemini|codex|opencode|grok|mirror)` (so append
  `|antigravity`) and `valid: claude, gemini, codex, opencode, grok`.
- **`--login`** (~12882): an unlisted agent gets `unknown agent '…' (supported: codex)`.
- **Tests that iterate generators:**
  - §271(6a–6c) covers every `DOCKERFILE_PATH` and every `generate_dockerfile*`
    under umask 077. It needs the three `COPY` lines and the #528 `chmod` RUN.
  - §201(A) lists six generators and hard-codes 10 install steps (section 8).
  - §172(11) is unaffected.
- **The base image has `curl`, `sed`, `grep`, `tar`, `gzip`, `dpkg` and coreutils.**
  It also has `jq`, but the build does not use it. Parsing with `sed` keeps the
  RUN line runnable by the host test on a machine without jq (§272 farms jq away
  from `PATH` in places, and the macOS host may lack it).
- **No `since` on `agents[]` objects** (section 8). **Next free test section: §277.**

### Dead ends to avoid

- **Google's installer** (`antigravity.google/cli/install.sh`): it edits shell rc
  files and adds nothing a manifest read does not give.
- **Putting the version into the Dockerfile text** (a host-resolved release record
  baked into the generated file). The other agents don't do that, and it would
  make Dockerfile generation depend on the network. Under option B the Dockerfile
  names the *manifest*, and `--no-cache` plus the update check give freshness.
- **The refusal inside the §208(18) eval range** (`_sandy_daemon_fatal` is
  undefined there), or in `ensure_agent_dockerfile` or later (a Dockerfile would
  already be written for a launch that refuses).
- **`SANDY_*` names for the source constants:** §274 inspects those; use `_SANDY_*`.
  Assign them unconditionally, never with `${X:-default}`, so no environment value
  can redirect the download.
- **A version check in the version-probe RUN:** §201 runs every version-probe RUN
  with a stub that prints `1.2.3`. The manifest-version equality check belongs in
  the download RUN.
- **`sha512sum -c`:** compare the first field of `sha512sum`'s output. That gives a
  message showing both hashes, and the host test can shim `sha512sum` with
  `shasum -a 512` on macOS.
- **`grep … | head`** (GREPM): use `grep -m1`, or `sed -n … | head -n 1`, which
  is not a grep pipeline.

## 3. Files

| File | Change |
|---|---|
| `sandy` | (a) A release-source block near `BASE_IMAGE_NAME=` (~412), between `# BEGIN agy release source` and `# END agy release source`. (b) `generate_dockerfile_antigravity`. (c) The agy block in `generate_dockerfile_full`, after Grok and before the synthkit deps; its comment "Install all five agents" becomes "six (Mirror runs alone)". (d) `antigravity)` arms in `ensure_agent_dockerfile`, `IMAGE_NAME` and `DOCKERFILE_PATH`. (e) Validation case and `Invalid agent` message. (f) The refusal block. (g) `_check_antigravity_update` after `_check_mirror_update`, its call last in the update-check block, and `antigravity` appended to the check-order comment (~22231). (h) `.build_hash_antigravity` in `_sandy_clear_build_cache`. (i) The `agents[]` object. (j) `"antigravity"` appended to both projector lists. (k) `sandy-antigravity` after `sandy-full` in the dead-owner case, both `installed_images` lists, and their enumerating comments (~7560, ~7930). (l) `--login antigravity` arm. (m) `--help` (`SANDY_AGENT` and `--agent` entries). |
| `SPECIFICATION.md` | Supported Agents table row. §1 `--agent` row (~76). §5: a new "Phase 2 (alt): Antigravity Image (`sandy-antigravity`)" (rebuild trigger: content hash, a newer manifest version, `--rebuild`); the `sandy-full` subsection (installs agy; antigravity joins the agents whose update check can rebuild it); the Build Hash table row; the failed-rebuild "check order" list (add `antigravity`); the `--gc` Pass 1 list (~701). §17: a new "Antigravity CLI Updates" subsection, plus antigravity in "Agent install verification". §21: runtime files (`Dockerfile.antigravity`). New **Appendix A.2c Dockerfile.antigravity**. B.9 Tool Versions row (latest per Google's manifest, sha512-verified against it). |
| `SPEC_INTROSPECTION.md` | The `agents[]` example gains the antigravity object; the `agents[].stability` note names it `experimental`; a new first bullet under `## Schema versioning` (2.13.0, #611, additive, `schema_version` stays `4`). |
| `docs/guide/configuration.md` | The `SANDY_AGENT` row gains `antigravity`: 2.13.0, in progress; its image builds with `--build-only`; launches refuse until #611 is complete; not in `all`. No new key, so §119 is unaffected. |
| `test/run-tests.sh` | New section **§277** before `# BEGIN SUMMARY`; the §201 edit (section 8). |
| `steps/antigravity-spike-report.md`, `steps/antigravity-spike.sh` | Committed as they are. |

**No generated file changes**:

- no key or tier changes, so `test/regen-config-docs.sh --check` stays clean and
  `CLAUDE.md` is untouched;
- `user-setup.sh` and `doctor.sh` are untouched.

The verifier runs all three `--check`s. README and `docs/guide/agents.md` are left
for step 12, since the agent is not launchable.

## 4. Interfaces

### Release-source block (top-level, near `BASE_IMAGE_NAME=`)

```bash
# BEGIN agy release source
# Antigravity CLI (agy) follows Google's release manifest (#611; operator
# decision 2026-12-09, steps/06): each image build installs the release the
# manifest for its architecture names, verified against the manifest sha512, and
# _check_antigravity_update rebuilds when the manifest moves. The download must
# lie under the prefix below. Assigned unconditionally: no environment value may
# redirect where agy comes from.
_SANDY_AGY_MANIFEST_BASE="https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests"
_SANDY_AGY_DOWNLOAD_PREFIX="https://storage.googleapis.com/antigravity-public/antigravity-cli/"
# END agy release source
```

No version, URL of a release, or sha512 appears anywhere in `sandy`. The marker
lines are exact (tests extract the block with `sed -n`). The comment must contain
no apostrophes.

### The agy install block (in both generators, byte-identical)

Here it is as **generated**, with the two constants interpolated. In `sandy` it
lives in the unquoted `<<DOCKERFILE` heredoc:

- every container-side `$` is written `\$`;
- every line-continuation `\` is written `\\`;
- a regex `\.` is written `\\.`, as in the Grok block;
- the two constants are interpolated with `${_SANDY_AGY_MANIFEST_BASE}` and
  `${_SANDY_AGY_DOWNLOAD_PREFIX}`.

```dockerfile
# Antigravity CLI (agy): the release Google's manifest names for this build's
# architecture (#611), checked against the manifest's sha512; any mismatch
# fails the build. Google's installer is not used (it edits shell rc files).
# Auto-update is off: sandy's update check rebuilds this image when the manifest
# names a newer release.
ENV AGY_CLI_DISABLE_AUTO_UPDATE=true
RUN set -eu; \
    _arch="$(dpkg --print-architecture)"; \
    case "$_arch" in \
        amd64) _plat=linux_amd64 ;; \
        arm64) _plat=linux_arm64 ;; \
        *) echo "sandy: Antigravity CLI has no Linux build for architecture $_arch (amd64 and arm64 only)" >&2; exit 1 ;; \
    esac; \
    _t="$(mktemp -d)"; \
    _m="https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/$_plat.json"; \
    curl -fsSL --retry 3 -o "$_t/manifest.json" "$_m" \
      || { echo "sandy: could not read the Antigravity CLI release manifest $_m" >&2; exit 1; }; \
    _ver="$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$_t/manifest.json" | head -n 1)"; \
    _url="$(sed -n 's/.*"url"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$_t/manifest.json" | head -n 1)"; \
    _sha="$(sed -n 's/.*"sha512"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$_t/manifest.json" | head -n 1)"; \
    printf '%s\n' "$_ver" | grep -Eqx '[0-9]+\.[0-9]+\.[0-9]+' \
      || { echo "sandy: the Antigravity CLI manifest $_m names no valid version" >&2; exit 1; }; \
    printf '%s\n' "$_sha" | grep -Eqx '[0-9a-f]{128}' \
      || { echo "sandy: the Antigravity CLI manifest $_m names no valid sha512" >&2; exit 1; }; \
    case "$_url" in \
        https://storage.googleapis.com/antigravity-public/antigravity-cli/*.tar.gz) ;; \
        *) echo "sandy: the Antigravity CLI manifest $_m names a download outside https://storage.googleapis.com/antigravity-public/antigravity-cli/; not fetching it" >&2; exit 1 ;; \
    esac; \
    curl -fsSL --retry 3 -o "$_t/agy.tar.gz" "$_url" \
      || { echo "sandy: could not download Antigravity CLI $_ver from $_url" >&2; exit 1; }; \
    _got="$(sha512sum "$_t/agy.tar.gz" | cut -d' ' -f1)"; \
    [ "$_got" = "$_sha" ] \
      || { echo "sandy: the Antigravity CLI $_ver download for $_arch does not match the sha512 its manifest names (expected $_sha, got $_got); not installing it" >&2; exit 1; }; \
    tar -xzf "$_t/agy.tar.gz" -C "$_t" antigravity \
      || { echo "sandy: the Antigravity CLI $_ver tarball holds no antigravity binary" >&2; exit 1; }; \
    install -m 0755 "$_t/antigravity" /usr/local/bin/agy; \
    _iv="$(agy --version | grep -m1 -oE '[0-9]+\.[0-9]+\.[0-9]+' || true)"; \
    [ "$_iv" = "$_ver" ] \
      || { echo "sandy: Antigravity CLI from $_url reports version ${_iv:-none}, but its manifest names $_ver; not installing it" >&2; exit 1; }; \
    rm -rf "$_t"
RUN mkdir -p /opt/antigravity \
 && { agy --version | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' > /opt/antigravity/.version \
      || { echo 'sandy: agy was installed but agy --version reports no version (see the error above)' >&2; exit 1; }; }
```

Rules the tests rely on:

- **`ENV` placement.** The line is exactly `ENV AGY_CLI_DISABLE_AUTO_UPDATE=true`
  and comes before both RUNs.
- **What §201 sees.** The download RUN mentions no `/opt/<x>/.version`, so §201
  does not treat it as an install-verification step. The version RUN has the
  standard shape, so §201 runs it.
- **Messages.** Every failure message starts `sandy: `.
- **Validation before the download.** All three fields are validated, and the
  URL prefix checked, before the tarball is fetched. A malformed manifest never
  causes a download.
- **Equality check.** The check that `agy --version` equals the manifest's
  `version` is **in the download RUN**, after `install` (choice 2 at the top).
- **Block boundaries.** The block runs from the comment line
  `# Antigravity CLI (agy): …` to the version RUN's last line, identical in both
  Dockerfiles.

### `generate_dockerfile_antigravity()`

It writes `$SANDY_HOME/Dockerfile.antigravity.new` with `generate_dockerfile_codex`'s
skeleton:

- `FROM ${BASE_IMAGE_NAME}`;
- the three `LABEL`s and their comments;
- **the agy block**;
- the synthkit deps RUN and the `uv tool install … synthkit` RUN;
- the three `COPY` lines and the #528 `chmod` RUN;
- `WORKDIR /workspace` and the `ENTRYPOINT`.

No `osv-scanner`.

### Agent name surfaces

| Where | Value |
|---|---|
| validation | `claude\|gemini\|codex\|opencode\|grok\|mirror\|antigravity) ;;`; message `(valid: claude, gemini, codex, opencode, grok, mirror, antigravity, or comma-separated combo)` |
| `IMAGE_NAME` | `antigravity) IMAGE_NAME="sandy-antigravity" ;;` |
| `ensure_agent_dockerfile` | `antigravity) generate_dockerfile_antigravity; f="Dockerfile.antigravity" ;;` |
| `DOCKERFILE_PATH` / `BUILD_HASH_FILE_NAME` | `$SANDY_HOME/Dockerfile.antigravity` / `.build_hash_antigravity` |
| version file | `/opt/antigravity/.version` |
| JS projector | `const AGENTS = ["claude", "gemini", "codex", "opencode", "grok", "mirror", "antigravity"];` |
| jq projector | `def agents_known: ["claude","gemini","codex","opencode","grok","mirror","antigravity"];` |
| `_sandy_expand_agent_alias` | **unchanged** |

### `--print-schema` `agents[]` object (after mirror)

```json
{"name":"antigravity","image":"sandy-antigravity","features":[],
 "credentials":{"probe_order":["sandbox_oauth_token","GEMINI_API_KEY","host_adc"]},
 "stability":"experimental"}
```

Emit it with the existing `printf '{'; _json_kv name '"antigravity"'; printf ',';
_json_kv image '"sandy-antigravity"' …` pattern, so `name` and `image` stay
adjacent.

### The refusal (immediately after the `_sandy_agent_has()` definition)

```bash
# BEGIN antigravity incomplete (#611): only its image exists so far. The step
# that makes the agent launchable removes this block.
if _sandy_agent_has antigravity && [ "$SANDY_BUILD_ONLY" != true ]; then
    echo "[sandy] ERROR: The antigravity agent is not complete in this sandy yet (#611; got SANDY_AGENT='$SANDY_AGENT'): sandy can build its image (sandy --agent antigravity --build-only) but does not launch it until its sandbox home, credentials and command are in place. Nothing was started." >&2
    _sandy_daemon_fatal
    exit 1
fi
# END antigravity incomplete
```

The test needle is `The antigravity agent is not complete in this sandy yet`.

**Exit codes:**

| Launch | Exit |
|---|---|
| foreground, headless or supervisor | `1` |
| `--start` client | `6` |
| `--build-only` | unaffected |

### `--login antigravity`

A new arm before `*)`:

```bash
antigravity) error "--login antigravity: not available yet. Antigravity support is still being built (#611); this sandy cannot launch it."; exit 1 ;;
```

### `_check_antigravity_update` (after `_check_mirror_update`; same contract as the others)

```bash
# Ask Google's release manifest, which is what the build installs from. The
# host's architecture picks the manifest; both platforms carry one version.
_check_antigravity_update() {
    local inst latest rc=0 plat
    inst="$(docker run --rm --entrypoint cat "$IMAGE_NAME" /opt/antigravity/.version 2>/dev/null)" || rc=$?
    _sandy_agent_version_empty "$rc" "$inst" /opt/antigravity/.version "Antigravity CLI" && return 0
    case "$(uname -m 2>/dev/null || true)" in
        x86_64|amd64)  plat=linux_amd64 ;;
        arm64|aarch64) plat=linux_arm64 ;;
        *) return 1 ;;
    esac
    latest="$(curl -fsSL --max-time 5 "$_SANDY_AGY_MANIFEST_BASE/$plat.json" 2>/dev/null \
        | grep -m1 -oE '"version"[[:space:]]*:[[:space:]]*"[^"]*"' \
        | sed -E 's/.*"([^"]*)"$/\1/' || true)"
    [[ "$latest" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
    if [ -n "$inst" ] && _ver_lt "$inst" "$latest"; then
        info "Antigravity CLI update available: $inst → $latest"
        _SANDY_AGENT_BUILD_TARGET="${_SANDY_AGENT_BUILD_TARGET:+$_SANDY_AGENT_BUILD_TARGET,}antigravity@$latest"
        return 0
    fi
    return 1
}
```

- **Call:** last in the update-check block,
  `_sandy_agent_has antigravity && _check_antigravity_update && NEEDS_BUILD=true`.
- **Junk manifest values:** anything other than a plain `X.Y.Z` is treated as no
  answer, so manifest bytes never reach the terminal or the backoff key (the
  #547 habit).

### `--help`

- `SANDY_AGENT` entry: add `"antigravity" (2.13.0, in progress: image only)` on a
  wrapped line, keeping the 21-column indent.
- `--agent` entry: `opencode, grok, mirror.` becomes
  `opencode, grok, mirror, antigravity (image only so far).`
- Leave the closing "All other arguments are forwarded …" line for step 09.

## 5. Behaviour and edge cases

### Where the manifest is fetched

In two places, each for its own purpose:

- **At build time, inside the Dockerfile's download RUN.** The fetch names the
  build's own architecture (`dpkg`), so the bytes installed are the ones the
  manifest vouches for at that moment.
- **On the host, in `_check_antigravity_update`**, for freshness only. That fetch
  uses the host's architecture (`uname -m`; on Docker Desktop that is also the
  build's).

The two can disagree only when Google publishes between them. The build then
installs the newer release, and `.version` records what was actually installed.

### What a fetch failure does

| Situation | Result |
|---|---|
| `SANDY_OFFLINE=1` | No host-side manifest fetch (the whole update-check block is skipped, #219). A *required* build (no image, changed inputs, rebuilt base, `--rebuild`) still runs and needs the network, as for every agent. With `deb.debian.org`/`registry.npmjs.org` unreachable, `_sandy_build_allowed` keeps an existing image or exits 1 when there is none. |
| Host-side manifest unreachable, or junk | `_check_antigravity_update` returns 1: no rebuild; the image is stale but working (the npm checks' behaviour). |
| Build-time manifest unreachable, malformed, off-prefix URL, failed download, sha512 or version mismatch, missing member, empty version | The RUN fails with a `sandy: ` message. With an image already present, Layer 2 keeps it, records the failure (key includes `antigravity@<latest>` when the update check triggered it) and holds the same build back 30 minutes. With no image: `Agent image build failed … and no previous image exists`, exit 1. |
| Network gate | `_sandy_build_net_ok` probes `deb.debian.org` and `registry.npmjs.org`, not the manifest host or `storage.googleapis.com` (Claude's and Grok's sources are not probed either). A build that passes the gate but cannot reach Google fails as in the row above. Changing the probe set is out of scope. |

### Other edge cases

- **Rebuild trigger.** The Dockerfile text does not change when agy releases, so
  `BUILD_HASH` does not move. The update check is the trigger, exactly as for the
  npm agents, and every build is `--no-cache`. In `sandy-full` the check runs only
  when antigravity is in the launching combo, like every other agent's.
- **Publish race.** If Google publishes a manifest before the tarball is
  readable, the build fails, Layer 2 keeps the image, and the 30-minute backoff
  applies. The 2.8.0 codex/npm race was handled the same way.
- **What the refusal covers.**
  - It fires for any launch whose validated set contains `antigravity`: env,
    host or approved workspace config, `--agent`, alone or in a combo, `-p`,
    interactive, `--start` (pre-pass and supervisor), `--provision`, and
    `--approvals` report mode.
  - It comes after validation and the `all` expansion, and before
    `ensure_agent_dockerfile`, the sibling scan, the build and any sandbox mkdir.
  - An unapproved workspace `SANDY_AGENT=antigravity` on a non-tty launch is
    dropped by the ordered gate, and `claude` runs, as today.
- **`--build-only` is the only exemption.** From a terminal, `--start --agent
  antigravity --build-only` is still refused by the pre-pass, which does not
  receive `--build-only`. Plain `--build-only` is the documented route.
- **`gemini,antigravity` under `--build-only`** builds `sandy-full`. Step 07
  refuses that combo (D10).
- **Build architecture.** It is the image's (`dpkg`): Apple Silicon Docker Desktop
  gets arm64, and an emulated amd64 build gets amd64. Anything else fails, naming
  the arch.
- **`AGY_CLI_DISABLE_AUTO_UPDATE`** is image `ENV`, so `sandy --exec agy` gets it.
  In `sandy-full` it reaches every agent, which is harmless.
- **Agent args and wrappers.** The projectors now accept `antigravity`. The
  host-side per-agent `case`s (~16635, ~24565, ~24645) have no arm yet, and
  nothing reaches them while launches refuse (step 09).
- **Portability.** Host additions use bash, `uname -m`, `curl`, `grep -m1 -oE` and
  `sed -E`, all BSD-safe. The RUN block uses POSIX `sh`, `sed`, `grep -E`, `cut`,
  `tar`, `install` and `mktemp`, so the host test can execute it on Linux and
  macOS. `sha512sum` is shimmed with `shasum` where it is absent.

## 6. Tests

New section **§277**, after §276 and before `# BEGIN SUMMARY`:

```
section "§277: antigravity is a known agent whose image follows Google's release manifest: --build-only builds sandy-antigravity through the build gate (own hash file, cleared by --rebuild); the generated Dockerfiles set AGY_CLI_DISABLE_AUTO_UPDATE and install the release the manifest names for the build architecture, failing on an unreachable or malformed manifest, a download outside Google's bucket, a sha512 or version mismatch, an unknown architecture or an empty version; a newer manifest version rebuilds through the gate and an unreachable one does not; --print-schema lists it, all does not include it, and every launch naming it refuses until the agent is complete (#611)"
```

- **Setup.** Call `_fx_a6` and `_fx_schema` at the top, end with `_a6_done`, and
  unset every `_S277_*` / `_s277_*` name.
- **Launches.** Through `_a6_launch` / `_a6_bg` + `_a6_join`. The bounded `--start`
  client uses a section-local `_s277_bounded`, copied from §273's
  `_s273_bounded` and `_s273_kill_tree`.
- **Build records.** `_s277_built CASE`:
  `sed -n 's/^docker build .* -t \([^ ]*\) .*/\1/p' "$_A6_DIR/$1/events.log"`.

**Fakes. Nothing touches the network.**

| Fake | Where | Used by |
|---|---|---|
| A6 stubs | existing, `_fx_a6` | all real launches |
| **RUN-line stubs:** `dpkg` prints `$S277_ARCH`. `curl` parses `-o FILE` and the URL, and logs the URL to `$S277_T/curl.log`. A URL ending `/manifests/<plat>.json` gets `$S277_T/m-<plat>.json` copied to FILE, or exit 22 when that file is absent. A tarball URL gets `$S277_T/dl/<ver>/<basename>`, `<ver>` taken from the path segment after `antigravity-cli/` up to `-`, or exit 22. `sha512sum` is written **only if** `command -v sha512sum` fails: `exec shasum -a 512 "$@"`. | `$_S277_T/bin` | (7)–(10) |
| **Fixture tarballs:** `dl/<ver>/cli_linux_x64.tar.gz` and `…/cli_linux_arm64.tar.gz`, each holding a 0755 `antigravity` script that prints `agy-<arch> <ver>`. Versions `9.9.9` (both arches) and `9.9.10` (amd64), plus `dl/9.9.11/cli_linux_x64.tar.gz` whose script prints `9.9.12` (version mismatch) and `dl/9.9.13/cli_linux_x64.tar.gz` holding a file named `other` (no member). Built under `COPYFILE_DISABLE=1` (macOS bsdtar would add `._` entries) with `tar -czf … -C <dir> <member>`. sha512 via `{ sha512sum "$f" 2>/dev/null \|\| shasum -a 512 "$f"; } \| cut -d' ' -f1`. | `$_S277_T/dl` | (7)–(9) |
| **Fixture manifests:** written per case, pretty-printed like Google's: `{\n  "version": "V",\n  "url": "https://storage.googleapis.com/antigravity-public/antigravity-cli/V-1/linux-x64/cli_linux_x64.tar.gz",\n  "sha512": "S"\n}` | `$_S277_T/m-<plat>.json` | (7)–(9) |
| **Function stubs** `docker`, `curl`, `uname`, `info`, `warn`, in a `bash -c` per case (§201(B) style) | inline | (12)–(15) |
| **Launch wrappers:** `docker` prints `$S277_INST` for a `run … --entrypoint cat … /opt/antigravity/.version` call and otherwise `exec`s the A6 docker. `curl` answers a `/manifests/linux_` URL with a manifest naming `$S277_LATEST`, logging `curl <args>` to `$A6_LOG/events.log`, and otherwise `exec`s the A6 curl. Put on `PATH` through the launch's env (`"PATH=$_S277_T/wbin:$_A6_DIR/bin:$PATH"`, as §271 passes `PATH=`). | `$_S277_T/wbin` | (16) |
| **`--print-state` docker:** everything exits 0 silently, except `image inspect … --format …`, which prints `sandy-antigravity:latest\|sha256:feed\|2026-12-09T00:00:00Z` | `$_S277_T/psbin` | (21b) |

**Running a generated RUN on the host.** Generate with the real constants:

1. `eval` the release-source block and `generate_dockerfile_antigravity`, with
   `SANDY_HOME=$_S277_T/gen`.
2. Join continuation lines with §201's `awk`, and take the logical line
   containing `dpkg --print-architecture`.
3. Replace `/usr/local/bin/` with `$_S277_T/root/usr/local/bin/`.
4. Run it with `sh -c` and `PATH="$_S277_T/bin:$_S277_T/root/usr/local/bin:$PATH"`,
   so the RUN's own `agy --version` finds the installed fixture.
5. Clear `curl.log` and `root/` before each case.

| # | Criterion (brief, operator, or added) | Check | Proof against |
|---|---|---|---|
| 1 | Brief: every build path goes through `_sandy_build_allowed` | (1a) `b-net`: `A6_NET=1 -- --agent antigravity --build-only`. Expect rc 0; built `sandy-antigravity` with `-f …/b-net/sh/Dockerfile.antigravity`; `sh/.build_hash_antigravity` non-empty; `sh/.build_hash` absent. (1b) `b-nonet`: the same without `A6_NET`. Expect rc 0, no `-t sandy-antigravity` build, `skipping the agent image rebuild` in `out`, no hash file. | real launch, stubbed docker/curl |
| 2 | (added) its own hash file | In `b-net`: `A6_NET=1 SANDY_AGENT=claude ANTHROPIC_API_KEY=sk-fixture-a6 -- --build-only`, then `A6_NET=1 -- --agent antigravity --build-only`. Expect the last launch builds nothing and prints `Sandbox image up to date.` | real launch |
| 3 | (added) `--rebuild` clears it | `b-rb`: write `x` to `sh/.build_hash_antigravity`, then launch `-- --agent antigravity --rebuild --build-only` (no net). Expect rc 0 and the file gone. | real launch |
| 4 | Brief: the combo image's install step | `b-full`: `A6_NET=1 ANTHROPIC_API_KEY=sk-fixture-a6 -- --agent claude,antigravity --build-only`. Expect rc 0, built `sandy-full`, and `sh/Dockerfile.full` holding the block. | real launch |
| 5 | Brief: `AGY_CLI_DISABLE_AUTO_UPDATE=true` in the image | In both generated files: `grep -cx 'ENV AGY_CLI_DISABLE_AUTO_UPDATE=true'` = 1, and that line comes before the first line containing `dpkg --print-architecture`. | real generated text (the image: unverified) |
| 6 | (added) same block in both Dockerfiles | `awk` from `# Antigravity CLI (agy):` to the first later line containing `agy --version reports no version`. Both non-empty and equal; neither file contains `antigravity.google/cli/install.sh`. | real generated text |
| 7 | Brief + operator: installs the release the manifest names, **for the build architecture** | (7a) `S277_ARCH=amd64`, a manifest for 9.9.9 with the amd64 fixture's sha. Expect rc 0; `curl.log` is exactly the `…/manifests/linux_amd64.json` URL, then the manifest's tarball URL; `agy` prints `agy-amd64 9.9.9`, mode `-rwxr-xr-x` (`ls -ld \| cut -c1-10`). (7b) `S277_ARCH=arm64`: the `linux_arm64` manifest, the arm64 tarball, `agy-arm64 9.9.9`. (7c) **Follows the manifest:** amd64 with a manifest for 9.9.10 and its sha. Expect `agy-amd64 9.9.10`. The same generated text installed two versions, so nothing in it fixes one. | generated RUN, host `sh`; real `sed`/`tar`/`install`/`sha512sum`; stubbed `dpkg`/`curl` |
| 8 | Brief + operator: verifies the tarball against the manifest's sha512 and fails on a mismatch | (8a) amd64, a manifest for 9.9.9 carrying the **arm64** fixture's sha. Expect rc ≠ 0, a stderr line starting `sandy: ` that contains `sha512`, and no `agy`. (7a) is the positive control. | generated RUN |
| 9 | Operator: fails on an unreachable or malformed manifest; (added) an off-bucket URL, a version mismatch, a missing member and an unknown arch | Each case must give rc ≠ 0, a stderr line starting `sandy: `, and no `agy`. (9a) no `m-linux_amd64.json`: message names the manifest URL, and `curl.log` has only the manifest URL. (9b) manifest body `not json`. (9c) `"version": "latest"`. (9d) a sha of 127 hex characters. (9e) url `http://storage.googleapis.com/antigravity-public/antigravity-cli/9.9.9-1/linux-x64/cli_linux_x64.tar.gz`. (9f) url `https://example.invalid/antigravity-cli/9.9.9-1/linux-x64/cli_linux_x64.tar.gz`. For (9b)–(9f), `curl.log` holds only the manifest URL: nothing was downloaded. (9g) a manifest for 9.9.11 with the right sha, whose binary prints 9.9.12: message contains `reports version 9.9.12`. (9h) a manifest for 9.9.13 with the right sha, tarball without `antigravity`: message contains `holds no antigravity binary`. (9i) `S277_ARCH=riscv64`: names `riscv64`, and `curl.log` is empty. | generated RUN |
| 10 | (added) the release source is sound, and sandy carries no agy version | `eval` only the release-source block. `_SANDY_AGY_MANIFEST_BASE` starts `https://` and ends `/manifests`. `_SANDY_AGY_DOWNLOAD_PREFIX` is exactly `https://storage.googleapis.com/antigravity-public/antigravity-cli/`. The block defines no other variable: `grep -c '^_SANDY_AGY_'` on it = 2. The generated Dockerfile's manifest URL starts with the base. See the note below this table on a separate "no hard-coded version" test. | real constants and real generated text |
| 11 | Brief: version probe `agy --version`; an empty result fails the build | The §201 extension (section 8): both new version RUNs pass with a stub `agy` that works and fail with `sandy: ` with one that does not. Counts 12/12. | generated RUN, stub agent |
| 12 | (added, matches others) an empty version file rebuilds | Extract `_ver_lt`, `_sandy_agent_version_empty`, `_check_antigravity_update` and the release-source block, and run it in `env -i … bash -c` with function stubs, as `_s201` does. Case: cat rc 0, empty, `test -s` rc 1. Expect rc 0 and a warning with `Antigravity CLI` and `reports no version`. | real function, fake docker |
| 13 | Operator: a changed manifest version triggers a rebuild | inst `1.5.26`, manifest (pretty-printed) `9.9.9`, uname `x86_64`. Expect rc **0**; info `Antigravity CLI update available: 1.5.26 → 9.9.9`; `_SANDY_AGENT_BUILD_TARGET` (printed by the harness) ends `antigravity@9.9.9`; logged URL ends `/manifests/linux_amd64.json`. | real function, fake docker/curl |
| 14 | (added, matches others) no rebuild when not newer, unreachable or junk | Cases: latest = inst; inst newer than latest; curl exits 7 with no output; latest `1.5.27\033[31m`; inst empty with the `test -s` probe saying non-empty (a docker that answers nothing). Each gives rc 1, no info, and an empty target. | real function |
| 15 | (added) the host architecture picks the manifest | uname `aarch64` → the URL ends `/manifests/linux_arm64.json`; uname `ppc64le` → rc 1 and no curl call. | real function |
| 16 | Operator: wired into the launch, rebuilds through `_sandy_build_allowed`, skipped offline | First `u-*` launch per case: `A6_NET=1 -- --agent antigravity --build-only` (builds and writes the hash). Then: (16a) `u-new`: `A6_NET=1 SANDY_OFFLINE=0 S277_INST=1.5.26 S277_LATEST=9.9.9` plus the wrapper `PATH`. Expect rc 0, `out` has `Antigravity CLI update available: 1.5.26 → 9.9.9`, and `sandy-antigravity` rebuilt. (16b) `u-same`: the same with `S277_LATEST=1.5.26`. Expect nothing built and `Sandbox image up to date.` (16c) `u-gate`: like (16a) without `A6_NET`. Expect the update line, then `skipping the agent image rebuild`, and nothing built. (16d) `u-off`: like (16a) with the harness default `SANDY_OFFLINE=1`. Expect no `/manifests/linux_` curl line in `events.log`, no update line, nothing built. | real launch path, fake docker/curl |
| 17 | Brief: `--print-schema` lists the agent | `python3` on `$_SCHEMA_CACHE`: `antigravity` with image `sandy-antigravity`, `features == []`, `probe_order == ["sandbox_oauth_token","GEMINI_API_KEY","host_adc"]`, `stability == "experimental"`; names unique. §148(16)/(17), §253(9) and §91 pass unedited. | real `--print-schema` |
| 18 | Brief: not a member of `all` | `_sandy_expand_agent_alias all` = `claude,gemini,codex,opencode` exactly. §276's `all` launches (rc 0) would be refused if it included antigravity. | real function; real launch (§276) |
| 19 | (added) the name validates | §208(18)'s range under `env -i`: `antigravity` and `claude,antigravity` give `OK`; `antigravityx` gives `Invalid agent 'antigravityx'`, and the message lists `antigravity`. | real code range |
| 20 | Brief: until it is complete, a launch refuses rather than starting something half-built | (20a) `SANDY_AGENT=antigravity` (`-p fixture`). (20b) `-- --agent antigravity -p fixture`. (20c) `SANDY_AGENT=claude,antigravity ANTHROPIC_API_KEY=sk-fixture-a6`. (20d) `-- --agent antigravity` (interactive). Each: rc 1; the needle in `out`; no agent argv; no `docker build` line; no `sh/Dockerfile.antigravity`; `$(_a6_sandbox CASE)` absent. (20e) `SANDY_AGENT=antigravity SANDY_DAEMON_SUPERVISOR=1 SANDY_DAEMON_LOG=$_A6_DIR/r-sup/d.log -- --start`: rc 1 and `d.log.fatal` present. (20f) `_s277_bounded 60 r-cli SANDY_AGENT=antigravity -- --start --workspace $_A6_DIR/r-cli/ws`: rc **6** (not `hung-60s`), the needle, no agent argv. | real launch paths |
| 21 | (added) the image is recognised | (21a) `_sandy_dead_owner_containers_list` with `docker()` printing `c1\|sandy-ws-12345678\|exited\|\|sandy-antigravity:latest` prints `sandy-ws-12345678`. Control: image `sandy-unknown:latest` prints nothing. (21b) Real `sandy --print-state` with `psbin` on `PATH` (isolated `HOME`/`SANDY_HOME`, `SANDY_*` unset): `installed_images[].name` contains `sandy-antigravity`. | real function / real `--print-state`, fake docker |
| 22 | (added) `--login antigravity` | `sandy --login antigravity </dev/null` (isolated home): rc 1, `--login antigravity: not available yet`, no `unknown agent`. | real CLI |
| 23 | (added) `--help` | The `--agent` entry block of `sandy --help` contains `antigravity`. | real CLI |
| 24 | Brief: generated docs regenerated | The three `regen-*.sh --check` exit 0 (no key changes). | real scripts |

Every probe check also proves that its probe ran:

- every launch check reads a non-empty `out`;
- (7a) is the control for (8) and (9);
- (13) is the control for (14);
- (16b) is the control for (16a).

Each check names its mutation in its text, as §273 does.

**A test that `sandy` carries no hard-coded agy version or sha512 is not needed as a
separate check.** (7c) proves the property itself: the same generated RUN
installs 9.9.9 or 9.9.10 according to the manifest it is served. A pin in the RUN,
or a version baked into the Dockerfile, would install the wrong one or fail its
sha512. (10)'s count of exactly two `_SANDY_AGY_*` constants catches a pin
variable reintroduced beside them. A grep of `sandy` for 128-hex strings would
test presence, not behaviour (CLAUDE.md, "assert the property"), and could
collide with unrelated hashes.

**Unverified here** (for the operator's host run and step 12's acceptance harness):

- a real `docker build` of both Dockerfiles on amd64 and arm64;
- the real manifest and download from Google inside the builder;
- `agy --version` on arm64;
- the image size;
- the new host checks on macOS (BSD `tar`, the `shasum` shim, `ls -ld` modes):
  written for BSD userland but run here only on Linux.

## 7. Verification

```sh
bash test/run-tests.sh --only host --sections '§277,§201,§271,§148,§253,§276,§208,§217,§172,§91,§89,28a2,28b,28c'
test/regen-config-docs.sh --check && test/regen-template.sh --check && test/regen-doctor.sh --check
bash test/lint-bash32.sh
bash test/run-tests.sh --host-only     # the gate, once, at the end
```

Also confirm by reading:

- `git status`: the spike report and script are added.
- `grep -nE 'antigravity-cli/[0-9]|[0-9a-f]{128}' sandy` finds nothing agy-related
  (a reading check for the verifier, not a suite check).

**Mutations** (on a scratch copy of `sandy`, never this checkout). Each must turn
the named check red:

| Mutation | Expected red |
|---|---|
| delete the `antigravity incomplete` block | (20a)–(20f) |
| drop `&& [ "$SANDY_BUILD_ONLY" != true ]` | (1a), (4), (16) |
| drop `_sandy_daemon_fatal` from the block | (20e); (20f) becomes `hung-60s` |
| hard-code `_ver`, `_url`, `_sha` in the RUN to fixed 9.9.9 values (a pin) | (7c), (10) |
| swap the `amd64)`/`arm64)` platform assignments | (7a)/(7b) |
| replace the sha comparison with `:` | (8a) |
| drop the version validation / the sha512 validation | (9c) / (9d) |
| drop the URL `case` (or widen it to `https://*`) | (9e)/(9f) |
| drop the `agy --version` = manifest check | (9g) |
| make the arch `*)` fall through to amd64 | (9i) |
| remove the `ENV` line from `generate_dockerfile_full` only / move it below the download RUN | (5), (6) / (5) |
| drop the `\|\| { echo 'sandy: agy … reports no version' …; }` from either version RUN | §201(A2) |
| `_check_antigravity_update` returns 1 on a newer release | (13), (16a) |
| drop the `[[ "$latest" =~ … ]]` guard | (14) junk case |
| remove the update-check call line | (16a) |
| skip the update check's `_sandy_agent_version_empty` | (12) |
| map antigravity's hash file to `.build_hash` | (1a), (2) |
| remove `.build_hash_antigravity` from `_sandy_clear_build_cache` | (3) |
| append `,antigravity` to the `all` expansion | (18), §276 |
| drop `antigravity` from the jq `agents_known` only / drop the `agents[]` object | §148(17) / (17), §148(16) |
| remove `sandy-antigravity` from the dead-owner case / an `installed_images` list | (21a) / (21b) |
| remove the `--login` arm | (22) |

## 8. Deviations

- **The agy version follows Google's manifest; it is not pinned.** The brief's
  title says "a pinned, verified image layer", and its Research section asked how
  a pinned, not-latest version would be fetched. The operator chose option B
  (Operator answers, 1). "Pinned" survives only in the weaker sense that each
  build installs the exact release and checksum the manifest names at that
  moment. Option A was rejected; see the top of this plan for both rationales and
  the cost the operator accepted (first-run screens and flags can change under
  sessions when agy moves).
- **The build, not sandy, holds the checksum.** The sha512 comes from the same
  manifest as the URL. Sandy adds the bucket-prefix allowlist and the
  version-equality check on top (choices 1 and 2 at the top).
- **§201 is edited** (approved by the operator: Operator answers, 2). The edit:
  - adds `generate_dockerfile_antigravity` to its generator list;
  - adds `agy` to the stub binaries (`for _b in claude codex opencode grok agy`);
  - changes 10 to 12 in (A-pre), (A1) and (A2) and their texts ("across the seven
    agent Dockerfiles").

  Nothing is removed or weakened.
- **No `since` on the `agents[]` entry:** `agents[]` objects have no such field.
  The 2.13.0 provenance goes into SPEC_INTROSPECTION's schema-versioning log and
  the SPEC agent table. This step adds no config key.
- **The spike script is committed** as well as the report (D13 names it).

## 9. Out of scope

- **Step 07:**
  - the `$SANDBOX_DIR/antigravity/` home at `~/.gemini`;
  - refusing `gemini` + `antigravity` (D10);
  - `--print-state`'s agent-home mapping.
- **Step 08:**
  - credentials, `SANDY_ANTIGRAVITY_AUTH` and `sandy --login antigravity`;
  - the no-credential refusal;
  - removing (or keeping until step 09) the `antigravity incomplete` block;
  - the final `probe_order` names.
- **Step 09:**
  - `build_antigravity_cmd` and the dispatch arm (~16684);
  - the `SANDY_AGENT_ARGS_ANTIGRAVITY` / `SANDY_AGENT_WRAPPER_ANTIGRAVITY` arms
    (~16635, ~24565, ~24645);
  - `--print-state` `agent_args_files` for `antigravity` (~8197);
  - `ANTIGRAVITY_MODEL`, effort and permissions;
  - the `--help` forwarding line.

  Under option B the flags it maps can change with agy releases. It should fail
  loudly on a flag agy rejects.
- **Step 10:** first-run screens and the `.agents/` protected path. Under option B
  the seeding must detect a screen it does not know and refuse a daemon launch,
  not assume the 1.5.26 screens.
- **Step 11:** combos in panes, pane identity, egress hosts. The manifest host and
  `storage.googleapis.com` matter only at build time, which runs outside the proxy.
- **Step 12:** README and `docs/guide/agents.md`, and the real-login acceptance
  harness.
- **Not planned anywhere:** adding the manifest host and `storage.googleapis.com`
  to `_sandy_build_net_ok`'s probes. Under option B a build needs both; today
  only Debian and npm are probed. This could be a separate issue.

## Operator answers (2026-12-09)

1. **agy version: option B, follow the manifest.** Sandy does not pin an agy version, URL or sha512. The build reads Google's manifest (`…/manifests/linux_<arch>.json`) and downloads and verifies the tarball against the manifest's `sha512`. The update check rebuilds when the manifest's version moves, as it does for the other agents. Option A (a pin inside sandy) is rejected. The plan's pin and update-check parts are revised accordingly.
2. **The §201 edit is approved:** extend the install-step count and checks to cover the two agy install blocks (`sandy-antigravity` and `sandy-full`). Nothing is loosened.

## Orchestrator additions (2026-12-09)

The orchestrator accepts the planner's two recommendations from the option-B revision:
- **The download URL must be under `https://storage.googleapis.com/antigravity-public/antigravity-cli/`.** The build refuses any other URL before fetching.
- **The build fails if the installed `agy --version` differs from the manifest's `version`.**

Neither changes an operator decision. The operator has been told and may still overrule either.

### Orchestrator additions, round 1 (2026-12-09)

- **Two existing-test edits are approved.** Both are direct consequences of adding a seventh agent and an update check, and neither loosens a check:
  - "schema lists all six agents" is extended to the seven agents, now including `antigravity`.
  - "agent update checks use _ver_lt (5 sites)" changes from 5 to 6, for `_check_antigravity_update`.
- **§277(9g) is accepted as relaxed.** The version-equality failure stops the build but does not assert that no `agy` file is left. The install block runs `install` before the equality check, and a failed RUN layer is discarded by Docker, so the leftover file never reaches an image. The verifier should still confirm that a mismatch exits non-zero with the `sandy: ` message.

### Orchestrator additions, round 2 (2026-12-09)

- **Download-path rule** (the fix for verify round 1's blocking finding). After the bucket prefix, the rest of the URL must be a plain relative path: `[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*`, with no `.` or `..` segment. This closes a dot-segment and percent-encoding escape from the allowlisted bucket. It is covered by §277(9j1–9j6) and its control (9k), and described in SPEC §5.

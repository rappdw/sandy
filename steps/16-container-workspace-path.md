# Step 16: `--print-state` publishes each running container's in-container workspace path (#689)

Closes #689. Suggested commit subject:

    step 16: --print-state publishes each running container's in-container workspace path, read from its launch's marker copy (#689)

The body ends with `Fixes #689.` (D6).

Planned on branch `step-16-container-workspace-path` at `b6b3f7f` (`SANDY_VERSION`
`2.14.0-dev`). Line numbers are from that commit; search by the quoted text, not the
number.

**This step can be built as briefed, and no operator decision changes.** D16 is kept
exactly: a per-container string or `null`, read from that launch's marker copy and
never from the mount rule, `null` for a proxy sidecar, `since` 2.14.0, `schema_version`
stays `4`. D14's "only node computes `activity`" is about `activity`, and this plan
leaves `activity` byte-for-byte as step 15 shipped it. No security invariant or
compatibility rule changes.

**The three choices the orchestrator asked for:**

1. **Where the value is read: in bash, inside step 15's existing row pass, with no
   process.** Recommended over riding the node projector. The marker copy is
   host-written into `<sandbox>/launch/<id>/`, which no container can write (Findings
   3), so none of step 15's hostile-file machinery is needed for it. The field then
   does not depend on `node`: macOS ships no node, and both known consumers
   (sandy-ui, tidepool) mostly run on Macs, where a node-only field would often be
   `null` even though sandy knows the value. It costs one builtin `read` of at most
   8 KiB per labelled running container: no fork, no bound to time out, nothing left
   running. The cost is a second reader of the same file: when activity records exist,
   node also opens the copy for `session_name`. Deviation 1.
2. **Validation and null cases:** Section 4.3 (the value) and Section 4.4 (every null
   cause). In short, the copy must be a real file reached through real directories.
   Its first 8 KiB must start `{\n  "schema": 1,\n` and contain no NUL, and must hold
   exactly one complete `  "workspace": "<v>",` line. `<v>` must be absolute, at most
   4096 bytes, well-formed UTF-8, with no `"`, `\`, control byte or DEL, no empty, `.`
   or `..` component, and no trailing `/` unless it is `/` itself. Anything else is
   `null`.
3. **Placement: immediately after `activity`.** In light mode it is the last key. In
   full mode it comes before `image_stale`.

**Interpretations the operator should know about** (neither changes a decision):

- **`--print-schema` gets a top-level `container_workspace_path` object, placed
  after `compatibility`** (Deviation 2). The brief asks `--print-schema` to describe
  the field, and the precedent is step 15's top-level `activity` object. It cannot
  go between `activity` and `compatibility`: §287(14) pins `activity` immediately
  before `compatibility`, and PLAN.md forbids editing an existing test the brief does
  not name. Alternative: no `--print-schema` change, with the field documented in
  SPEC_INTROSPECTION.md only.
- **#689's macOS caveat is reversed** (Deviation 3). The issue says 2.12.1+ sandboxes
  use the `/System/Volumes/Data/...` spelling. In the code and in SPEC_INTROSPECTION.md
  it is the other way round: the workspace is firmlink-folded to the system-volume
  spelling (`/Users/x/...`), and only an older record may hold the data-volume one.
  The docs state the caveat as the code behaves.

## 1. Outcome

`sandy --print-state` and `sandy --print-state light` carry `container_workspace_path`
on every `running_containers[]` entry, right after `activity`. For a container that
carries a valid `sandy.launch_id` label (sandy 2.14.0+), whose sandbox holds that
launch's marker copy `launch/<id>/sandy-session.json`, it is the copy's `"workspace"`
value, re-validated. That is the path the container sees as `/etc/sandy-session.json`'s
`workspace`, its `-w` directory and the target of its workspace mount. In every other
case it is `null`. The read happens in the row pass `_sandy_ps_activity_prefetch`
already makes. It needs no `node` and starts no process, and it adds no docker call.
`--print-schema` gains `"container_workspace_path":{"since":"2.14.0","max_bytes":4096}`.
SPEC_INTROSPECTION.md, SPECIFICATION.md (C.9, the label paragraph) and
docs/guide/daemon.md describe the field, the consumer's join rule and both caveats.
New host section **§288** proves it against fixture marker copies and a stubbed
`docker`, in both modes, with and without `node`, plus an end-to-end case through a
stubbed real launch.

## 2. Findings

What I checked, and how:

1. **What the marker holds.** The marker printf (sandy ~29841) writes `"workspace":
   "%s"` from `$SANDY_WORKSPACE` with no escaping, on line 5, after `{`,
   `"schema": 1`, `"sandy_version"` and `"egress_mode"`. That puts it inside the first
   few hundred bytes plus the path. This sandbox's own `/etc/sandy-session.json`
   (1219 bytes) starts `{\n  "schema": 1,\n  "sandy_version": "2.13.1",\n
   "egress_mode": "permissive",\n  "workspace": "/home/sandy/dev/sandy",`.
   `SANDY_WORKSPACE` is the same value the run uses for `-w` (~28729) and as the
   workspace mount target `-v "$WORK_DIR:$SANDY_WORKSPACE"` (~28706). So the marker
   value is exactly the mount point. Since the value is unescaped, a path holding `"`
   or `\` makes an ambiguous marker, which must read as `null`.
2. **How the path is computed today.** The launch computes it inline at ~22943: when
   `$WORK_DIR` is under `$HOME/`, the result is `/home/sandy/<rest>`; otherwise it is
   `$WORK_DIR` itself. `--exec` does the same at ~5468, and `_sandy_container_ws_for`
   (~10762) is the `--rsync` copy of the rule. Both `WORK_DIR` and `HOME` are
   firmlink-folded first (`_sandy_firmlink_fold`, ~478 and ~18622). On macOS's
   case-insensitive volume, `pwd -P` keeps the user's letter case. So `/users/dan/p`
   with `HOME=/Users/dan` is mounted at `/users/dan/p`, not `/home/sandy/p`. That is
   one concrete reason a consumer cannot re-derive the rule, and why D16 forbids it.
3. **The copy is host-only.** It is written by `cp` + `chmod 0644`, and a failed copy
   is removed (`rm -f`), with the sandbox-level marker mounted instead (~29870–29876).
   No container can write it. `$SANDBOX_DIR` itself is never mounted. Everything
   mounted from under `launch/<id>/` is mounted `:ro` (`agent-args/` ~28564,
   `sessions/` ~29411, the marker ~29877, `claude-policy/` ~29951, `codex-policy/`
   ~29975, gemini settings ~29362, worktree files ~28688, the proxy config ~23666).
   #636 refuses a workspace that holds `$SANDY_HOME`. So the guards needed are
   against links and non-regular files, as a precaution. A check-then-open race is
   open only to a host process running as the user, as it is for every sandbox-level
   file `--print-state` already reads in bash (`_sandy_ps_marker_read`,
   `WORKSPACE.json`).
4. **The copy survives the container's life.** `launch/` is swept only by the next
   launch of the same sandbox, under the lock (~24044). Only one container per sandbox
   runs at a time (step 15 Findings 7).
5. **Step 15's pass, as it stands** (`_sandy_ps_activity_prefetch`, ~7030):
   - It returns at once when `node` is not on PATH.
   - It skips a row before reading the marker-copy path when the row has neither
     activity record (`[ -n "$_c$_x" ] || continue`).
   - The node program prints `null` for a container with no record of this run.

   So riding the node pass as it is would give `null` for every gemini, opencode,
   grok, mirror or antigravity container. It would also give `null` for a claude
   container before its first hook, and on every node-less host. That is why the
   read sits **before** both of those exits (Section 4.2).
6. **A bash reader is cheap and portable.** Measured here with bash 5.2.37:
   - `LC_ALL=C IFS= read -r -d '' -n 8192 v < f` reads the head with no fork.
     Its status is 1 at EOF, or 0 when it stopped at a NUL or at the count, and the
     two cases of 0 are told apart by `${#v}`.
   - A 1 MiB file read with `-n 1048577` took 11 ms.
   - Inside a function, `local LC_ALL=C` makes `${#s}`, `${s:n}` and glob byte
     ranges work on bytes. The caller's locale is back on return: `é` measured 1
     before, 2 inside and 1 after, under `LC_ALL=C.UTF-8` and under
     `LANG=C.UTF-8`.
   - A glob-based UTF-8 well-formedness loop (Section 4.3) passed 27 cases:
     - accepted: Cyrillic, `café`, an emoji;
     - rejected: a lone `\xc3`, the overlong `\xc0\xaf`, the surrogate
       `\xed\xa0\x80`, `\xff`.

     It took 55 ms on a 4000-byte all-non-ASCII path, the worst case. It skips
     pure-ASCII values with one `case`.
   - `[ -f fifo ]` is false, so a FIFO is never opened.

   The prototypes were scratch files, now deleted. **macOS not verified:**
   `local LC_ALL=C` and bash's own glob byte ranges are bash code, not libc, so
   they should behave the same under Homebrew bash 5. That goes on the Mac run.
7. **The tests this touches.**
   - The byte-compared `test/fixtures/print-state/expected-{light,full,sizes}.json`
     list 5 containers, none with a launch label. Each needs
     `,"container_workspace_path":null` after its `"activity":null`. §242(2) checks
     those documents under `LC_ALL=C` and a UTF-8 locale.
   - §287(14) pins `kk.index("activity") + 1 == kk.index("compatibility")` in
     `--print-schema` (hence Deviation 2).
   - §287(15) pins phrases in SPEC_INTROSPECTION.md and SPECIFICATION.md, among
     them ``**no `node` is on\n> the host `PATH`**``,
     ``no `node` on the host `PATH` every container`` and
     `` `sandy.launch_id` (run-time, 2.14.0``. Do not reflow or reword those
     sentences.
   - §242(3) counts processes per sandbox in light mode; this step adds none.
   - §68 and §71 read named fields only.
   - `unit-checks.sh` extracts `_sandy_ps_split7_v` by name. Leave that function
     untouched.
8. **The next free section is §288.** §287 is the last host section; `grep '§288'`
   finds nothing.

Dead ends to avoid:
- Do not get the value from `_sandy_container_ws_for`, `WORKSPACE.json` or `$HOME`
  (D16). §288 has a fixture where those disagree with the copy.
- Do not read `<sandbox>/sandy-session.json`, the sandbox-level marker. A later
  launch rewrites it, and it is not tied to the container. The container's label is
  the tie.
- Do not put the read after `command -v node || return 0`, or after the
  `[ -n "$_c$_x" ] || continue` skip (Findings 5).
- Do not run `sed`, `grep`, `head` or a parser on the copy. The read is one builtin
  `read`.
- Do not search the whole file with `${t#*pattern}`: on a large string bash's
  shortest-prefix match can go quadratic. Search only the 8 KiB head.
- Do not use `[[ =~ ]]` for the UTF-8 check. It goes through libc regex, whose
  byte-range handling differs on macOS. Use `case` globs under `local LC_ALL=C`.

## 3. Files

| File | Change |
|---|---|
| `sandy` | (a) `_SANDY_CWP_MAX=4096`, defined next to the `_SANDY_ACT_*` lists. (b) New `_sandy_ps_cwp_valid` and `_sandy_ps_cwp_read_v`, defined beside `_sandy_ps_act_reg`. (c) `_sandy_ps_activity_prefetch` also fills `_SANDY_CWP` (Section 4.2); its header comment says so. (d) New `_sandy_ps_cwp_emit`. (e) Both `running_containers` loops (light ~9133, full ~9209) call `_sandy_ps_cwp_emit "$_cid"` right after `_sandy_ps_activity_emit "$_cid"`. (f) `--print-schema` emits `,"container_workspace_path":{"since":"2.14.0","max_bytes":4096}` after the `compatibility` object, with `max_bytes` from `_SANDY_CWP_MAX`. Nothing else changes: not the node program, `_sandy_ps_split7_v`, `_sandy_ps_field8_v` or `_sandy_ps_act_reg`. |
| `test/run-tests.sh` | New section **§288** after §287, before `# BEGIN SUMMARY`. |
| `test/fixtures/print-state/expected-light.json`, `expected-full.json`, `expected-sizes.json` | Insert `,"container_workspace_path":null` immediately after each running container's `"activity":null`. Mechanical (Deviation 4). |
| `SPEC_INTROSPECTION.md` | (a) The `--print-state` example: the first entry gets `"container_workspace_path": "/home/sandy/dev/zork"` after `activity`, the second `null`. (b) The `--print-schema` example gets the new object after `compatibility`. (c) A new `> **container_workspace_path**` paragraph right after the `activity` paragraph (content in Section 4.1). (d) The light-mode paragraph (~1051): one sentence saying `container_workspace_path` is identical in both modes, costs no process and needs no `node`. (e) A `2.14.0 (#689)` bullet after the `2.14.0 (#685)` one under additive changes. |
| `SPECIFICATION.md` | (a) C.9's `workspace` row: also published per running container by `--print-state` as `running_containers[].container_workspace_path`, read from the per-launch copy `launch/<id>/sandy-session.json` that the container's `sandy.launch_id` label names (2.14.0, #689). (b) The label paragraph (~389): append that `--print-state` also uses `sandy.launch_id` to find that launch's marker copy for `container_workspace_path`. Keep the existing text, including `` `sandy.launch_id` (run-time, 2.14.0``. |
| `docs/guide/daemon.md` | A short subsection after "What the agents in a session are doing" (Section 4.6). |
| generated | None. No config key, flag or heredoc changes. Confirm with `test/regen-config-docs.sh --check`, `test/regen-template.sh --check` and `test/regen-doctor.sh --check`. |

Not changed: `CLAUDE.md`, `PLAN.md`, `README.md`, `docs/guide/configuration.md` (no
key), `SANDY_VERSION`, `.claude/`, `.github/`, `decisions/`.

## 4. Interfaces

### 4.1 Published shape (SPEC_INTROSPECTION.md restates it)

- **Where.** Every element of `running_containers[]`, in `sandy --print-state` and in
  `sandy --print-state light`, has the key `container_workspace_path`. It is never
  absent on 2.14.0+. It is the same in both modes. `since` is 2.14.0 and
  `schema_version` stays `4`. When `running_containers` is `null` (docker
  unreachable), there are no entries.
- **Position.** Immediately after `activity`. Consumers must not depend on key order.
- **Type.** A JSON string or `null`. `null` means unknown, never "not applicable".
- **Value.** The absolute path the container's workspace is mounted at inside the
  container. It equals `"workspace"` in that container's `/etc/sandy-session.json`
  and is its working directory. It is read from that launch's own marker copy, never
  computed from sandy's mount rule, which is not a contract and may change (#508).
  It obeys Section 4.3.
- **The consumer's join rule** (from #689):
  1. Join `running_containers[]` to `sandboxes[]` on `sandbox` to get the host
     `workspace_path`.
  2. A path P the agent printed maps to `workspace_path + REST` only when P is
     `container_workspace_path + REST` and REST is empty or starts with `/`.
     `container_workspace_path` `/home/sandy/dev/p` matches `/home/sandy/dev/p/x`,
     not `/home/sandy/dev/proj`. When the value is `/`, every absolute path matches.
  3. Every other path is left alone.
- **Caveat: host spelling.** `workspace_path` is sandy's canonical host spelling:
  `pwd -P`, and on macOS the system-volume spelling (`/Users/x/...`) for sandboxes
  written by 2.12.1 or later; an older record may hold `/System/Volumes/Data/...`.
  The mapped path can be spelled differently from what the user typed (a link, the
  data-volume spelling, letter case on a case-insensitive volume). It still names the
  same file.
- **Caveat: paths outside the workspace are not mapped.** `/home/sandy/.claude/...`,
  `/tmp/...` and the like have no host equivalent, or a different one (#537). This
  field says nothing about them.
- **Bytes.** The string is well-formed UTF-8 with no control characters. It is
  published as the marker holds it, with no Unicode normalisation, so it compares
  byte for byte with the same launch's `workspace_path` bytes.

### 4.2 Host side

```
_SANDY_CWP_MAX=4096
declare -gA _SANDY_CWP      # container id -> JSON string text ("..." or null), reset per call
```

- `_sandy_ps_cwp_valid VALUE` returns 0 when VALUE meets Section 4.3, else 1. It
  sets `local LC_ALL=C` and starts no process.
- `_sandy_ps_cwp_read_v FILE` sets the global `_SANDY_CWP_V` to the JSON text of
  the value (built with `_json_escape_v`, which leaves a valid value as it is apart
  from the quotes) or to `null`. It sets `local LC_ALL=C`, starts no process and
  always returns 0. It runs, in order:
  1. `IFS= read -r -d '' -n 8192 _t 2>/dev/null < "$FILE" || _rc=$?`
  2. Status 1 (EOF) is fine, and so is status 0 with `${#_t} == 8192`. Anything else
     is `null`: a NUL in the head, or a read error.
  3. `_t` must start with `$'{\n  "schema": 1,\n'`, else `null`.
  4. With `_k=$'\n  "workspace": "'`, `_t` must contain `_k`, else `null`. Let
     `_r="${_t#*"$_k"}"`, which is safe because `_t` is at most 8 KiB. When `_r`
     contains `_k` again, the value is `null`. When `_r` holds no `\n`, the line is
     not complete in the head, and the value is `null`.
  5. `_v="${_r%%$'\n'*}"` must end with `",`, else `null`. Strip those two
     characters.
  6. `_sandy_ps_cwp_valid "$_v"`, else `null`.
- `_sandy_ps_activity_prefetch ROWS` keeps its name and its behaviour for `activity`.
  New order of work:
  1. `declare -gA _SANDY_ACT=() _SANDY_CWP=()`, then
     `[ -n "$_rows" ] || return 0` as now.
  2. Note whether `node` is on PATH: `_have_node=1` or empty. Remove the early
     `return`.
  3. Pass 1 per row keeps its existing checks, in order: the id, the label
     (`[A-Za-z0-9]`, length 1–64), the sandbox name, and that
     `$_root/$_sb` is a directory and not a link. Then:
     ```
     if _sandy_ps_act_reg "$_root/$_sb/launch/$_lab/sandy-session.json" \
            "$_root/$_sb/launch" "$_root/$_sb/launch/$_lab"; then
         _m="$_root/$_sb/launch/$_lab/sandy-session.json"
         _sandy_ps_cwp_read_v "$_m"; _SANDY_CWP["$_cid"]="$_SANDY_CWP_V"
     else _m=""; fi
     [ -n "$_have_node" ] || continue
     ```
     The rest of pass 1 continues as now: the `$_root` tab/newline guard, the
     record checks and `[ -n "$_c$_x" ] || continue`. It reuses `_m` instead of
     calling `_sandy_ps_act_reg` on the marker a second time.
  4. Everything after pass 1 is unchanged. With no node, `_cand` is empty and the
     function returns before any spawn, as before.
- `_sandy_ps_cwp_emit CID` prints `,"container_workspace_path":` followed by
  `${_SANDY_CWP[$CID]:-null}`. For an empty CID it prints `null` without indexing
  the array (step 15's round 6: an empty subscript is a bash error).
- `--print-schema`: after the `compatibility` object's closing `}`, print
  `,"container_workspace_path":{"since":"2.14.0","max_bytes":<_SANDY_CWP_MAX>}`.
- All new code survives `set -euo pipefail` and the introspection ERR trap. Every
  status that can be non-zero is consumed (`|| _rc=$?`, `if`). Nothing reaches
  stderr: `--print-state` guarantees 0 bytes there.

### 4.3 Validation of the value (each rule has a §288 case)

The value is valid only when all of these hold, judged on bytes:

1. It is non-empty and at most `_SANDY_CWP_MAX` (4096) bytes.
2. It starts with `/`.
3. It contains no `"`, no `\`, no byte 0x01–0x1F and no 0x7F. A NUL cannot reach
   this point: the read refuses it.
4. Unless the value is exactly `/`:
   - it does not end with `/`;
   - `"$v/"` contains none of `//`, `/./` or `/../`. That excludes empty, `.` and
     `..` components, including at the end; `/a/..b` and `/a/.b` are fine.
5. Its bytes are well-formed UTF-8: no lone continuation or lead bytes, no overlong
   forms (C0, C1, E0 80–9F, F0 80–8F), no surrogates (ED A0–BF), nothing above
   U+10FFFF (F4 90+, F5–FF). Skip the loop when every byte is in 0x01–0x7F.

The prototype that passed (Findings 6), for the implementer to adapt:

```bash
local LC_ALL=C s="$1" H=$'\x80'-$'\xbf'
case "$s" in *[!$'\x01'-$'\x7f']*) ;; *) return 0 ;; esac
while [ -n "$s" ]; do
    case "$s" in
        [$'\x01'-$'\x7f']*) s="${s:1}" ;;
        [$'\xc2'-$'\xdf'][$H]*) s="${s:2}" ;;
        $'\xe0'[$'\xa0'-$'\xbf'][$H]*) s="${s:3}" ;;
        [$'\xe1'-$'\xec'$'\xee'$'\xef'][$H][$H]*) s="${s:3}" ;;
        $'\xed'[$'\x80'-$'\x9f'][$H]*) s="${s:3}" ;;
        $'\xf0'[$'\x90'-$'\xbf'][$H][$H]*) s="${s:4}" ;;
        [$'\xf1'-$'\xf3'][$H][$H][$H]*) s="${s:4}" ;;
        $'\xf4'[$'\x80'-$'\x8f'][$H][$H]*) s="${s:4}" ;;
        *) return 1 ;;
    esac
done
```

Rule 3's glob is `*[$'\x01'-$'\x1f'$'\x7f''"\']*`: the last element is the
single-quoted pair `"\`.

### 4.4 When it is `null` (each has a §288 case)

1. The row's container id is empty or holds a character outside `[A-Za-z0-9_.-]`.
2. The container has no valid `sandy.launch_id` label: none (a container started
   by a sandy before 2.14.0, or a foreign one), a character outside `[A-Za-z0-9]`,
   or more than 64 characters. **A proxy sidecar's value is `null` for this reason**
   (it carries no launch label). Consumers tell proxies apart by `image`/`name`.
3. Its `sandbox` name is invalid, or `$SANDY_HOME/sandboxes/<sandbox>` is missing
   or is a link.
4. `launch/` or `launch/<id>/` under it is missing or a link. Or the copy is
   missing, a link, not a regular file (a FIFO or a directory) or unreadable. This
   covers a launch whose copy could not be made (sandy warned and mounted the
   sandbox-level marker) and a label naming a launch dir that is gone.
5. The marker is invalid:
   - its first 8 KiB holds a NUL, or does not start `{\n  "schema": 1,\n` (that
     includes an empty file, another `schema` and CRLF line ends);
   - the head holds no complete `  "workspace": "…",` line, or more than one.
6. The value breaks a rule of Section 4.3.

`null` never depends on `node` or `jq`, or on whether activity records exist.

### 4.5 `--print-schema`

```json
"container_workspace_path":{"since":"2.14.0","max_bytes":4096}
```

It is the last top-level key, after `compatibility`. `max_bytes` is the length cap of
Section 4.3, rule 1.

### 4.6 docs/guide/daemon.md subsection

The subsection is titled "Mapping paths an agent prints (`container_workspace_path`,
2.14.0)". It is one paragraph plus a jq example:
- what the field is, and that it comes from the launch, not a rule;
- the join rule (prefix followed by `/` or the end);
- the two caveats;
- `null` for an older container or a proxy, and that `null` does not depend on `node`.

```sh
sandy --print-state light | jq '.running_containers[] | {sandbox, container_workspace_path}'
```

## 5. Behaviour and edge cases

- **The tie is the label, not the sandbox marker.** §288 gives the sandbox-level
  `sandy-session.json` a different `workspace` from the copy and expects the copy's
  value.
- **No activity record, no node: still a value.** A gemini container, or a claude
  container before its first hook, on a host without node, gets its path.
- **`activity` is unchanged.** Moving the node test after pass 1 changes no
  `activity` output, and no spawn: pass 1 runs only builtins (`[ -d ]`, `[ -f ]`,
  `[ -L ]`, `[ -r ]`, `read`). §287 must still pass unchanged.
- **The head only.** A marker larger than 8 KiB whose workspace line sits in the
  head reads fine. Real markers put it on line 5, and a 4096-byte path ends before
  byte ~4300. A workspace line that starts or ends past byte 8192 is `null`.
- **A FIFO never blocks.** `_sandy_ps_act_reg` requires `[ -f ]` before the `read`
  opens the file. The race is open only to a host process running as the user
  (Findings 3).
- **Root.** A value of `/` is allowed (rule 4's exception) and maps every absolute
  path. #636 refuses `/` as a workspace in practice; the rule only keeps the
  validator honest.
- **Locale.** The validator and the reader set `local LC_ALL=C`. The caller's locale
  is back on return, which matters because `_json_escape_v` and the rest of
  `--print-state` run in the caller's locale (§242 runs `C` and UTF-8). §288 runs
  its non-ASCII cases under both.
- **Duplicate container ids** in `docker ps` cannot happen; if one did, the last row
  would win, as it does for `activity`.
- **macOS/BSD:** no external tool is used. `local LC_ALL=C` with bash's own glob
  byte ranges, and `read -n` in bytes under `C`, are bash 5 behaviour. They are
  unverified on macOS and listed for the operator's Mac run.

## 6. Tests

New host section **§288**, the next free number (D7). Its title:

    §288: --print-state publishes each running container's in-container workspace path (#689): read from that launch's marker copy, never from the mount rule; validated; null when unknown, proxies included; with or without node; no docker call or process added

The section unsets the `SANDY_*` variables it inherits. It survives
`set -euo pipefail` and the ERR trap. It defines everything it uses, removes only what
it made, and starts no background process (if a watchdog is used, the section kills it
and waits for it). It calls `_fx_schema` and `_fx_a6` at the top and ends with
`_a6_done`.

The fakes live in the section and follow §287's driver (a `python3 -I` quoted-heredoc
driver is fine on the test side):
- **docker stub** on PATH: logs every call, prints 8-field `ps` rows from a file,
  answers `network ls` with nothing, exits 0;
- **one fixture `$SANDY_HOME`** holding every case. Marker copies are written by the
  test in sandy's layout (seven lines minimum: `{`, schema, `sandy_version`,
  `egress_mode`, `workspace`, `sandbox_name`, `}`). End-to-end case E proves that
  layout matches a marker the real printf wrote;
- **PATH farms** like §287's: `both` (real node and jq), `nonode` (node dropped) and
  `none` (node and jq dropped);
- **logging shims** for the process count in C9, as §242(3) builds them, for
  `tail sed cat grep awk stat basename head tr wc cut sort uname id date dirname du node jq python3 mktemp`.

Every assertion compares the published value with a literal expected string (or
`None`), written in the test. It also checks that the entry exists, that stderr is
empty, that rc is 0 and that the document parses, so a crashed `--print-state` fails
rather than passing.

| # | Criterion (brief, or mine) | Check | Fake or real |
|---|---|---|---|
| C1 | **Shape** (brief): string or `null` on every entry, both modes, beside `activity` | §288(1) In light and full mode over the whole fixture, every `running_containers[]` entry has the key, its value is `str` or `None`, and the key sits right after `activity`: last in light, followed by `image_stale` in full. Light and full give the same value for every id. | real sandy, fake docker, fixture files |
| C2 | **Source is the marker copy** (brief, D16) | §288(2a) Sandbox `p1`: copy `launch/L1/` says `/home/sandy/dev/p1`; the sandbox-level marker says `/home/sandy/elsewhere`; `WORKSPACE.json` says `<HOME>/dev/p1`. Row labelled `L1` → `"/home/sandy/dev/p1"`. §288(2b) Sandbox `p2`: `WORKSPACE.json` says `$HOME/dev/p2`, where `$HOME` is the HOME of the `--print-state` run, so the mount rule would give `/home/sandy/dev/p2`. Its copy says `/srv/p2-elsewhere` → `"/srv/p2-elsewhere"`. §288(2c) A daemon row whose sandbox comes from the `sandy.session` label (name not `sandy-<sb>`) → its copy's value. **Mutations:** compute from `WORKSPACE.json` + `_sandy_container_ws_for` (2b fails); read `<sb>/sandy-session.json` (2a fails). | as C1 |
| C3 | **Validation** (brief), each rule of 4.3 | §288(3) A table of copies, one per sandbox, each with an expected value. **Valid:** `/`; a 4096-byte path; `/home/sandy/dev/café`; `/home/sandy/Документы/p`; `/a/..b`; `/a/.b`; `/a b`; `/x/😀`. **`null`:** empty; `rel/x`; `/a/`; `/a//b`; `/a/./b`; `/a/../b`; `/a/..`; `/.`; a 4097-byte path; `/a"b`; `/a\b`; a tab; a 0x01 byte; 0x7F; lone `\xc3`; `\xc0\xaf`; `\xed\xa0\x80`; `\xff`; `\xf4\x90\x80\x80`. Run under `LC_ALL=C` and under a UTF-8 locale (detected as §242 does; when none exists, run C only and name that in the check). **Mutations, one per rule:** each makes its case fail. | as C1 |
| C4 | **`null` means unknown** (brief), each cause of 4.4, each beside a positive control | §288(4) **(a)** a 7-field row (no label) for `p1` → `null`, while the labelled `p1` row → value; **(b)** a proxy row `sandy-proxy-p1-…`, unlabelled → `null`; **(c)** label `ab-cd`, and a 65-character label → `null`; **(d)** label → a missing launch dir → `null`; **(e)** sandbox missing, and the sandbox is a link to `p1` → `null`; **(f)** `launch` a link, `launch/<L>` a link, the copy a link to a valid copy, the copy a directory, the copy a FIFO → `null`, with the FIFO case finishing under a 20 s watchdog that kills it with `KILL`; **(g)** an unreadable copy (`chmod 000`) → `null`, skipped with a stated reason when running as root; **(h)** invalid markers: empty file; `"schema": 2`; CRLF line ends; a NUL before the workspace line; no workspace line; two workspace lines; the workspace line as the last line with no `",`; a workspace line starting after byte 8192 → `null`; **(i)** a marker of about 200 KiB whose workspace line is on line 5 → value; **(j)** an empty container id in a row next to a valid one: rc 0, empty stderr, the empty-id entry `null`, the valid one its value. **Mutations:** drop the link checks (f fails); replace `[ -f ]` with `[ -e ]` (the FIFO hangs, so the watchdog fires and the check fails); drop the schema-prefix check (h fails); allow a second workspace line (h fails). | as C1 |
| C5 | **Independent of node and of activity records** (mine; it is the reason for choice 1) | §288(5) The C2 fixture (no activity records anywhere) under the `nonode` and `none` farms gives the same values as under `both`. A logging node shim shows zero node calls in the `both` run of a fixture with no records. **Mutations:** keep the early `command -v node \|\| return 0` (5 fails); read after `[ -n "$_c$_x" ] \|\| continue` (2a fails, since it has no record). | as C1 |
| C6 | **`activity` unchanged** (mine) | §288(6) Sandbox `p6` has a claude record of run `L6` (one valid `working` entry, written by the test) and a copy. Under `both`: `activity` is the expected object and `container_workspace_path` is its value. Under `nonode`: `activity` is `null` and the path is still its value. Also, §287 passes unchanged (Verification). | as C1 |
| C7 | **Light mode: no added docker spawn** (brief) | §288(7) The docker log in light mode: three labelled rows with valid copies, against the same rows unlabelled, make the same number of calls, which is 2 (`ps`, `network ls`). In full mode the counts are also equal. **Mutation:** add `docker inspect "$_cid"` in the prefetch; this fails. | fake docker |
| C8 | **No extra pass over the sandboxes** (brief) | §288(8) A `$SANDY_HOME` with 8 sandboxes, each with a valid copy under a launch dir. Two rows point at 2 of them. The output has exactly 2 non-null values, for those 2 ids. This is mostly by construction, since the only loop is over rows; the verifier confirms it in review. Honest limit: a builtin read leaves no trace to count, so this check cannot see a pass that reads files but discards them. | as C1 |
| C9 | **No process added** (mine; the bash choice's claim) | §288(9) The §242(3)-style shim count for one light run: 4 labelled rows with valid copies and no records, against the same 4 rows unlabelled, give equal counts. **Mutation:** read the copy with `head -c 8192` instead of `read`; the counts differ. | fake docker, shims over the real tools |
| C10 | **End to end, with the real marker writer** (round 2: 10a proves the writer's printf and the reader agree on the layout, and does NOT catch a mount-rule mutant since the rule gives the same value there; 10b catches it, because the `--print-state` HOME is a parent of the workspace) | §288(10a) `_a6_launch s288-in SANDY_AGENT=claude ANTHROPIC_API_KEY=sk-fixture-a6 -- -p fixture`. From the recorded agent argv (`_a6_agent_args`), take `L` from `-e SANDY_LAUNCH_ID=L` and `W` from `-w W`. Run `--print-state light` with the §288 docker stub printing a row for `sandy-<basename of _a6_sandbox s288-in>` labelled `L`, with `SANDY_HOME=$_A6_DIR/s288-in/sh` and `HOME=$_A6_DIR/s288-in`. Expect the literal `"/home/sandy/ws"`, and `W` equal to it. §288(10b) The same with the workspace outside HOME: `mkdir` a separate home and pass `HOME=<it>` as an `_a6_launch` env override, so `env`'s later assignment wins. Expect the literal `"$_A6_DIR/s288-out/ws"` (canonical; `_A6_DIR` is already `pwd -P`). The `--print-state` run's HOME is the in-HOME fixture home, so a mount-rule mutant reading `WORKSPACE.json` gives `/home/sandy/...` and fails 10b. | real launch (stubbed docker), real marker printf, real `--print-state` |
| C11 | **Contract: `--print-schema`** (brief) | §288(11) `$_SCHEMA_CACHE` has `container_workspace_path == {"since":"2.14.0","max_bytes":4096}` as its last top-level key, and `schema_version` is 4. A 4097-byte value is `null` in C3, so the published cap is the enforced one. | real sandy |
| C12 | **Contract: docs** (brief) | §288(12) A grep-level check, like §287(15):<br>• SPEC_INTROSPECTION.md has the `container_workspace_path` paragraph naming `2.14.0`, `#689`, "never computed from sandy's mount rule", the proxy `null`, "the end of the string", the system-volume spelling caveat and the "not mapped" caveat;<br>• its example carries the key;<br>• SPECIFICATION.md's C.9 names `container_workspace_path`;<br>• docs/guide/daemon.md names it.<br>This proves presence only; the behaviour is C1–C10. | docs |
| C13 | **Existing contracts hold** (mine) | §242(2) with the three fixture files edited, under `C` and UTF-8; §242(3) unchanged; §287 unchanged (all of it, including (14) and (15)); §68 and §71; the stream contract (stderr 0 bytes) in every §288 run. | existing |

Real against fake, overall: the reader, the validator, the emission, the label wiring
and the marker printf are real code. Docker is a stub. A real container (that its
`/etc/sandy-session.json` and mount match the published value) is **not** exercised
here. For the operator's host acceptance:

```sh
sandy --start
sandy --print-state light | jq '.running_containers[] | {name, container_workspace_path}'
docker exec <ctr> pwd
```

The published value should equal what `pwd` prints in the container.

## 7. Verification

Run one suite at a time:

```sh
bash test/run-tests.sh --only host --sections 288,287,242,68,71
bash test/lint-bash32.sh
test/regen-config-docs.sh --check && test/regen-template.sh --check && test/regen-doctor.sh --check
bash test/run-tests.sh --host-only               # the gate, once, at the end
```

Make each mutation on a copy of the tree in the scratch directory, never in this
checkout. Run §288 against the copy (`--sections 288` from the copy's
`test/run-tests.sh`). Each mutation must turn at least one §288 check red:

1. Publish the raw value with no `_sandy_ps_cwp_valid` (C3).
2. Drop each rule of 4.3 in turn: the length cap, the leading `/`, the quote and
   backslash test, the control-byte test, the trailing-`/` test, the `//`, `/./` and
   `/../` test, and the UTF-8 loop (C3).
3. Compute the value from `WORKSPACE.json` with `_sandy_container_ws_for "$ws" "$HOME"`
   (C2b, C10b).
4. Read `$_root/$_sb/sandy-session.json` instead of the launch copy (C2a).
5. Keep `command -v node >/dev/null 2>&1 || return 0` at the top (C5).
6. Do the read after `[ -n "$_c$_x" ] || continue` (C2a, C5).
7. Use `[ -e ]` for the file in place of `_sandy_ps_act_reg` (C4f: links, and the
   FIFO through the watchdog).
8. Drop the schema-prefix check, and separately the second-workspace-line check
   (C4h).
9. Read with `head -c 8192 "$_m"` in a command substitution (C9).
10. Add `docker inspect "$_cid" >/dev/null 2>&1 || true` per row in the prefetch (C7).
11. Emit the field before `activity` (C1).
12. Drop the `--print-schema` object (C11).

Also confirm that each probe ran. A mutant that breaks `--print-state` (unbalanced
JSON, a bad subscript) must fail on "entry missing", on rc or on stderr, never pass.

## 8. Deviations

1. **Read in bash, not by the node projector** (choice 1). The brief says the field
   "rides step 15's read". This plan rides step 15's **pass**: the same row loop, the
   same label, sandbox and path checks, no extra docker call and no extra pass over the
   sandboxes. It reads the copy with a builtin, so the field does not inherit
   `activity`'s node-only null case. The alternative is the node pass: extend the
   node program to read `workspace` and print a third column, send every labelled
   container with a copy (not only those with records), and accept `null` on a
   node-less host. It is not planned.
2. **`--print-schema` object placed after `compatibility`.** §287(14) pins
   `activity` immediately before `compatibility`, and PLAN.md forbids editing an
   unnamed test. Consumers must not depend on key order anyway.
3. **#689's macOS caveat corrected.** The issue says 2.12.1+ uses the
   `/System/Volumes/Data` spelling. Sandy folds to the system-volume spelling
   (`/Users/...`), as SPEC_INTROSPECTION.md's `workspace_path` paragraph already
   says. The docs state the behaviour as it is.
4. **Existing test fixtures edited:** `test/fixtures/print-state/expected-light.json`,
   `expected-full.json` and `expected-sizes.json` gain
   `"container_workspace_path":null` per container. The brief does not name these
   files. Without the edit §242(2) fails on any additive `running_containers` field
   (step 15's Deviation 4, approved). No assertion is loosened.
5. **The spec section is C.9, not C.2.** The brief says "SPECIFICATION.md C.2
   updated". C.2 is Claude's `settings.json` and the activity record. The marker,
   with its `workspace` field, is C.9, so that is the section updated, plus the
   `sandy.launch_id` label paragraph. C.2 is not touched.

## 9. Out of scope

- Changing the mount rule (#508 item 2). This field is what keeps consumers correct
  when it changes.
- Mapping paths outside the workspace (#537), and the host path of the agent state
  dir.
- A per-sandbox (predicted) container path.
- A `jq` path for `activity` (step 15's follow-up issue). This field needs no parser.
- Adding tidepool to SPEC_INTROSPECTION.md's Known consumers table.
- Anything macOS-specific beyond portable shell. `local LC_ALL=C`, glob byte ranges
  and `read -n` in bytes are unverified here and go to the operator's Mac run.

## Orchestrator answers (2026-12-13, before implementing)

1. **`--print-schema` entry:** as the plan proposes, a top-level `"container_workspace_path"` entry placed after `compatibility`. §287(14) is not edited.
2. **macOS spelling:** the plan's corrected caveat stands. Since 2.12.1, `workspace_path` on macOS is the `/Users/...` spelling, never `/System/Volumes/Data/...` (SPEC_INTROSPECTION.md). Document it that way. The orchestrator tells the consumer that filed #689.
3. **SPECIFICATION.md:** C.9 and the `sandy.launch_id` label paragraph in place of C.2 are approved, as are the fixture updates and the new §288.

## Implementer notes

Built as planned. Files: `sandy` (the `_SANDY_CWP_MAX`, `_sandy_ps_cwp_valid`, `_sandy_ps_cwp_read_v`, `_sandy_ps_cwp_emit` functions; `_sandy_ps_activity_prefetch` restructured so the marker-copy read comes before the node check and before the no-record skip; both `running_containers` loops; the `--print-schema` object after `compatibility`), `test/run-tests.sh` (new §288, plus the one-line docs-check normalisation inside §288 only), the three `test/fixtures/print-state/expected-*.json`, `SPEC_INTROSPECTION.md`, `SPECIFICATION.md` (C.9 and the label paragraph), `docs/guide/daemon.md`. Generated files unchanged (all three `--check` pass); `lint-bash32.sh` clean.

Small deviations: the JSON text of the value is `"` + value + `"` directly rather than via `_json_escape_v`, since validation already excludes every character it would escape. The `/a/` trailing-slash rule is redundant with the `//` rule (`"$s/"` becomes `/a//`), so dropping it is an equivalent mutant; it is kept as an explicit rule. Unreadable-copy case (4g) is skipped when running as root. UTF-8 runs use the same locale detection as §242.

Mutations (on a scratch copy, §288 only), all killed except the equivalent one: no validator; length cap; leading slash; quote/backslash; control bytes; trailing slash (survives, equivalent); `//`,`/./`,`/../`; `/../` alone; UTF-8 loop; early node return; read after the no-record skip; `[ -e ]` instead of the link-safe walk; schema prefix; second workspace line; `head -c` process; `docker inspect` per row; emit before `activity`; schema object dropped; reading the sandbox-level marker. Not run: the "compute from WORKSPACE.json and the mount rule" mutant (covered by construction by C2b and §288(10b), not mutated).

Unverified: macOS (`local LC_ALL=C`, glob byte ranges and `read -n` in bytes under bash 5 Homebrew).

## Orchestrator additions (after verify round 1)

1. §288(10a)/(10b) titles overclaimed the mount-rule mutation. Fix: 10b's `--print-state` HOME is now a parent of the workspace so the rule would give a different value; 10a's title says what it checks (layout agreement). The plan's C10 row is corrected.
2. Case 4e was mislabelled: relabelled "no launch dir under an existing sandbox", and a real "sandbox missing" case added.
3. Coverage gaps: (C) a NUL after a valid workspace line; (D) E0 overlong `\xe0\x80\x80` is null and U+0800 `\xe0\xa0\x80` accepted; (F) a marker of 4200 two-byte characters before the workspace line (8400 bytes, about 4200 characters), run under the UTF-8 pass, so a character-counting reader would publish the value.

## Implementer notes (round 2)

Only `test/run-tests.sh` (§288) and this plan changed; no product code. No bug was exposed. Mutations on a scratch copy (deleted), all killed: drop the E0 `\xa0` lower bound (kills via an unparseable document, the validator no longer keeps the bytes out); drop the `${#_t} -eq 8192` check (NUL-after case, C and UTF-8); drop `local LC_ALL=C` from `_sandy_ps_cwp_read_v` (only the UTF-8 run of the multibyte case fails, as intended); compute from WORKSPACE.json and the mount rule (2b in both locales and 10b fail).

## Implementer notes (round 3)

Test-only (`test/run-tests.sh` §288 and this plan). Audit: every null case's fixture is now valid except for its named cause. Fixed: 4e2 (the link target holds a valid `launch/Lc` copy with workspace `/home/sandy/dev/LEAK`), 4c (valid copies at `launch/ab-cd` and under the 65-character label), and 4b (the proxy row names a sandbox that exists and holds a valid copy; before, the sandbox was missing). The other null cases (3 table, 4a, 4d, 4f, 4g, 4h) were already valid apart from their cause; the control case, 4a's labelled counterpart and 4i serve as positive controls. Non-blocking: the unused `extra_head` argument is gone; an unparseable document no longer skips the per-case checks, so the E0, F4 and control-byte cases fail on their own value line.

Mutations on a scratch copy (deleted), all killed by the named case: sandbox-link guard removed (4e2, both locales); label check removed (4c bad character and 65 characters, both locales); E0 lower bound removed and control-byte test removed (each fails its own "3 null: ..." line, plus the whole-document check).

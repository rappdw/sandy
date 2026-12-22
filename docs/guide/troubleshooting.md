# Troubleshooting

Known problems and their fixes. Part of the [sandy guides](README.md); back to the [project README](../../README.md).

## Sandy says it requires bash 5 (macOS bash 3.2)

**Symptom.** `sandy` stops at once with `[sandy] ERROR: sandy requires bash 5
or newer; this is bash 3.2.57 at /bin/bash.`, followed by how to install one.

**Cause.** Sandy requires bash 5 or newer on the host. `sandy` starts with
`#!/usr/bin/env bash`, so it runs under the first `bash` on your `PATH`; on a
Mac without Homebrew's bash first on `PATH`, that is `/bin/bash`, bash 3.2.57.
Under a bash older than 5, sandy first looks for a newer one, at
`/opt/homebrew/bin/bash`, `/usr/local/bin/bash` and then on your `PATH`, and
re-runs itself under the first bash 5 it finds, with the same arguments, so
with Homebrew's bash installed it works even when `/bin/bash` comes first. It
stops with this message only when it finds none, and the message names the
install command for your machine (Homebrew, MacPorts, or your Linux
distribution's package manager). Since 2.12.0 sandy no longer even parses
under bash 3.2, so it cannot run there at all. `sandy --doctor` (or the
standalone `doctor.sh`) still warns under bash 4 or older (`! bash 3.2.57
(/bin/bash) is too old: sandy requires bash 5 or newer`).

**Fix.** Install a current bash and put it first on `PATH`:

```bash
brew install bash
# open a new terminal, then:
command -v bash      # /opt/homebrew/bin/bash (Apple silicon) or /usr/local/bin/bash (Intel)
bash --version       # GNU bash, version 5.x
```

If `command -v bash` still prints `/bin/bash`, Homebrew's `bin` directory is not
ahead of `/bin` on your `PATH`; add `eval "$(/opt/homebrew/bin/brew shellenv)"`
(Intel: `/usr/local/bin/brew`) to your shell's startup file. Your login shell
does not need to change. Linux distributions already ship bash 5.

## The build hangs at "Building sandbox image" on a VM (generic CPU model)

**Symptom.** On a QEMU/KVM virtual machine — Proxmox is the common case — the
first launch stops at `[sandy] Building sandbox image (may take a few
minutes)...` and never finishes. The build makes no further progress, and one process
sits at ~90–100% CPU indefinitely, typically
`/home/sandy/.claude/downloads/claude-<version>-linux-x64 install` (or the Grok
Build binary being installed the same way).

**Cause.** Claude Code and Grok Build ship as **native binaries** with an
embedded JavaScript runtime, and the image build runs each one's own installer
(Claude Code's installer ends by executing the downloaded binary's `install`
step). On a VM that uses the hypervisor's **generic CPU model** — `kvm64` or
`qemu64`, which `lscpu` reports as *Common KVM processor* / *QEMU Virtual CPU*
— the guest is offered only the x86-64 baseline feature set: no `sse4_2`,
`popcnt`, `avx` or `avx2`. The runtime then spins in userspace instead of
failing. It is not a network or egress stall, and not cross-architecture
emulation (both sides are x86_64); the same build works in CI and on real
hardware because those expose the full feature set.

**How to tell.** On the VM:

```bash
lscpu | grep 'Model name'                        # "Common KVM processor" / "QEMU Virtual CPU" is the tell
grep -oE 'sse4_2|popcnt|avx2' /proc/cpuinfo | sort -u   # empty, or missing entries, means a generic model
/lib64/ld-linux-x86-64.so.2 --help | grep x86-64-v      # glibc >= 2.33: is x86-64-v2 "supported"?
```

And, to rule out the network: find the spinning process (`ps aux | grep
'downloads/claude'` on the VM — `docker build` steps are ordinary host
processes on Linux) and run `sudo strace -f -p <pid>`. A process in state `R`
making **no syscalls at all** is a pure userspace spin; a network stall would
be blocked in `connect`/`recv`/`poll`.

**Fix.** Give the VM real CPU features — the agent binaries need at least an
**x86-64-v2** feature level:

- **Proxmox**: VM → Hardware → Processors → Type → `host` (or `x86-64-v2-AES`
  / `x86-64-v3` if live migration between different hosts rules out `host`).
- **libvirt / virt-manager**: `<cpu mode='host-passthrough'/>`, or tick "Copy
  host CPU configuration". **Plain QEMU**: `-cpu host`.
- **Cold-boot the VM** — stop it, then start it. A reboot from inside the guest
  keeps the old CPU model; the type only changes on a fresh power cycle.
- Re-check with the `grep` above (the flags should now appear), then run
  `sandy` again. An interrupted build is retried on the next launch; no
  `--rebuild` is needed.

## An agent pane fails with "Missing optional dependency"

**Symptom.** After an image rebuild, an agent pane exits at once with an error
like `Error: Missing optional dependency @openai/codex-linux-arm64`.

**Cause.** Codex and OpenCode ship their real binary as a separate
per-platform npm package. npm publishes the main package first and the
platform packages over the following minutes, and an install in that window
silently skips the platform package that does not exist yet. Before 2.8.0 the
image build did not check that the installed agent runs, so the broken
agent shipped, and no later launch rebuilt it.

**Fix.** `sandy --rebuild`. Since 2.8.0 a build whose agent cannot report its
version fails, so a rebuild during a publish window keeps the existing image
and retries 30 minutes later (see below). An image already broken this way is
rebuilt automatically at its next launch.

## "Skipping the agent image rebuild"

**Symptom.** A launch prints `Skipping the agent image rebuild: The
sandy-claude-code rebuild failed 4 min ago (docker build exit 100); it is
retried in 26 min, or now with sandy --rebuild.` and starts on the existing
image.

**Cause.** An earlier launch tried to rebuild the agent image (an agent update,
or a sandy upgrade that changed the image), the build failed, and sandy kept
the existing image. So that every launch on a bad network does not repeat the
whole failed build, the same rebuild is not tried again for 30 minutes. A
different agent, changed image inputs, or a newer agent release that sandy's
update check can see are not held back, an image that does not exist yet
is always built, and a rebuilt base image is never held back: the agent
image is rebuilt on top of it at its next launch, whichever agent's launch
rebuilt the base. A release the check cannot see (its registry unreachable, or
`SANDY_OFFLINE=1`) waits out the 30 minutes too. If the failed rebuild was for a
new release, a launch that cannot see that release rebuilds at once with what
it does see, and a failure of that build is held back for 30 minutes in turn.

**Fix.** Nothing, if you are happy on the existing image: the rebuild is tried
again automatically once the 30 minutes are up, or sooner once the base image
is rebuilt (for example after a sandy upgrade that changes it).
A successful rebuild clears the hold. To retry at once (say, after
fixing the network), run `sandy --rebuild`.

## "Waiting for sandy (pid …) to finish building …"

**Symptom.** A launch prints `Waiting for sandy (pid 12345) to finish building
sandy-claude-code...`, then every minute `Still waiting for sandy (pid 12345) to
finish building sandy-claude-code (60s)...`, and carries on once the other
build is done: `Sandbox image up to date (sandy pid 12345 built it while this
launch waited).`

**Cause.** Another sandy, a launch, a `--start`, a `--build-only` or an
`--update-sessions` run, is building the same image. Sandy builds an image
once: the second launch waits for the first and uses what it built, instead of
running the same build again. Different images do not wait for each other. A
`sandy --rebuild` that waited on a build that started before it did builds the
image again afterwards, so it never uses an image older than the request.

**Fix.** Normally nothing: wait. If the pid named is not a sandy that is
building (a stopped `Ctrl-Z` sandy, a hung one), end it. A lock whose sandy has
gone, or whose pid now belongs to another process, is taken over with a
warning (`Taking over the build lock for …`), as is one with no holder after 5
seconds. After 30 minutes the launch gives up with `Gave up waiting for sandy
(pid …) to finish building …` and exit `1`, and it prints the lock to remove:

```sh
rm -rf ~/.sandy/build-locks/.sandy-claude-code.lock
```

Remove it only when no sandy is building that image.

## "Refusing to use … as the workspace"

**Symptom.** A launch stops at once with
`Refusing to use /Users/you as the workspace: it is your home directory.`
(or `it holds your home directory`, or names sandy's own state directory,
`$SANDY_HOME`), followed by `Nothing was started.` `sandy --start` exits `6`;
other launches exit `1`.

**Cause.** sandy mounts the workspace read-write. Run from your home directory
(or from `/`, `/Users`, or `~/.sandy` and anything under it), that would hand
the agent `~/.ssh`, your cloud and git credentials, browser profiles, and every
sandbox's credentials and approvals. No approval or setting can make that
safe, so sandy refuses it outright. It compares the directories themselves,
so a link to your home directory, a different letter case on macOS
(`/users/you`) or the `/System/Volumes/Data` spelling count too, and a
sibling such as `/Users/you-work` does not. Your account's home counts even
when `HOME` is empty or points elsewhere. `--rsync` and `--rsync-from` refuse such a workspace on either host.

**Fix.** `cd` into a project directory and run `sandy` there, or name one with
`sandy --workspace PATH`. If an older sandy already made a sandbox for your
home directory, the refusal names it. Remove it with
`sandy --remove-sandbox --workspace ~`. `--print-state`, `--reset-sandbox`,
`--unlock`, `--ack-report`, `--stop` and `--attach` still work for it.

## "Could not set mode 0644 on the session marker"

**Symptom.** A launch stops at once with `Could not set mode 0644 on the session marker <path>: <reason>` and `Nothing was started.`; under `--start` the client exits 6.

**Cause.** Sandy gives the session marker (`/etc/sandy-session.json` in the container) an explicit mode of `0644`, whatever your umask, and will not start with a marker it cannot make safe. The `<reason>` is chmod's own message, usually a filesystem that does not support chmod, or a sandbox directory your user does not own.

**Fix.** Check that the filesystem holding `~/.sandy` supports chmod and that you own `~/.sandy/sandboxes/<name>`. Then launch again.

## "Cannot mount a file at …"

**Symptom.** A launch stops at once with `Cannot mount a file at /home/sandy/.claude/.credentials.json: …` (or `.codex/auth.json`, `.gemini/oauth_creds.json`, `.local/share/opencode/auth.json`) and `Nothing was started.`; under `--start` the client exits 6. Before the fix Docker reported a raw "not a directory" mount error here.

**Cause.** Sandy mounts each agent credential as a single file into your per-project sandbox (`~/.sandy/sandboxes/<name>/`). Docker cannot mount a file onto a directory. A launch whose temporary file was missing can leave an empty directory at that path. Sandy removes an empty one itself and says so (`Removed an empty directory at …`). The launch stops when the path is a non-empty directory, a link, or a special file, or when the temporary file sandy prepared is missing.

**Fix.** Inspect the path the message names with the `ls -la` command it prints, move it aside or remove it, then launch again. A link there is never followed or removed by sandy. A root-owned directory may need `sudo` to clear. A file that exists but is not shared with Docker Desktop (macOS file sharing) cannot be detected by sandy; check Docker Desktop's file sharing settings.

## user-setup.sh: Permission denied (daemon crash-loops, exit 7)

**Symptom.** A container exits at once with `user-setup.sh: Permission denied`, and a `--start` session reports it is crash-looping (exit 7).

**Cause.** The image was built by an older sandy under a restrictive umask (for example `umask 077`). The build-context files then had mode `0600`, and `COPY` keeps the mode, so a non-root user could not read or run `user-setup.sh`. Sandy now sets absolute modes in every agent Dockerfile (#528).

**Fix.** The first launch after upgrading rebuilds the image once, because the Dockerfile text changed. To do it now, run `sandy --rebuild`.

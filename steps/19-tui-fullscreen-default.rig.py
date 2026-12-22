# Step 19 measurement rig (Claude Code renderer choice). Not part of the product or the suite.
# Derived from steps/18-decide-with-me-default.rig.py. Run inside a sandy container with a Claude login.
# RIG_CLAUDE_PID=<pid of a running claude holding CLAUDE_CODE_OAUTH_TOKEN> python3 rig.py NAME TUI DUR [KEEP]
#   NAME  run directory under runs/ (a run reuses the directory's .claude.json when KEEP=keep, so recorded
#         fullscreen state carries from one run to the next, as in one sandbox's config dir)
#   TUI   none | fullscreen | default | <other>: the "tui" value in the user settings.json (none = absent)
#   DUR   seconds before the rig kills Claude (SIGKILL): a short DUR simulates a start that died early
# Env: RIG_ARGS (extra claude args, space separated), RIG_ENV (K=V,K=V extra env), RIG_SIG (KILL|TERM).
# Prints: alt-screen enters (CSI ?1049h), mouse-tracking enables (CSI ?1000/1002/1003/1006h), the
# fullscreen* keys of the global config after the run, and any "fullscreen" debug-log lines.
# The token is never printed.
import json, os, pty, select, signal, sys, time, fcntl, termios, struct, re, shutil
BASE = os.path.dirname(os.path.abspath(__file__))
name, tui, dur = sys.argv[1], sys.argv[2], float(sys.argv[3])
keep = len(sys.argv) > 4 and sys.argv[4] == "keep"
run = os.path.join(BASE, "runs", name)
home = os.path.join(run, "home"); cdir = os.path.join(home, ".claude"); ws = os.path.join(run, "ws")
if not keep:
    shutil.rmtree(run, ignore_errors=True)
for d in (cdir, ws): os.makedirs(d, exist_ok=True)
settings = {"spinnerTipsEnabled": False, "skipDangerousModePermissionPrompt": True, "skipAutoPermissionPrompt": True,
            "permissions": {"defaultMode": "bypassPermissions"}}
if tui != "none": settings["tui"] = tui
json.dump(settings, open(os.path.join(cdir, "settings.json"), "w"), indent=1)
gc = os.path.join(cdir, ".claude.json")
if not (keep and os.path.exists(gc)):
    src = json.load(open("/home/sandy/.claude/.claude.json"))
    for k in list(src):
        if k in ("projects","claudeAiMcpEverConnected","announcementImpressions","githubRepoPaths") or k.startswith("fullscreen"):
            src.pop(k, None)
    src["projects"] = {ws: {"hasTrustDialogAccepted": True, "hasCompletedProjectOnboarding": True, "allowedTools": []}}
    json.dump(src, open(gc, "w"))
if not os.path.isdir(os.path.join(cdir, "statsig")) and os.path.isdir("/home/sandy/.claude/statsig"):
    shutil.copytree("/home/sandy/.claude/statsig", os.path.join(cdir, "statsig"))
tok = None
for kv in open("/proc/%d/environ" % int(os.environ["RIG_CLAUDE_PID"]), "rb").read().split(b"\0"):
    if kv.startswith(b"CLAUDE_CODE_OAUTH_TOKEN="): tok = kv.split(b"=",1)[1].decode()
env = {"HOME": home, "CLAUDE_CONFIG_DIR": cdir, "PATH": "/usr/local/bin:/usr/bin:/bin", "TERM": "xterm-256color",
       "SHELL": "/bin/bash", "LANG": "C.UTF-8", "CLAUDE_CODE_OAUTH_TOKEN": tok}
for kv in filter(None, os.environ.get("RIG_ENV", "").split(",")):
    k, v = kv.split("=", 1); env[k] = v
dbg = os.path.join(run, "debug-%d.log" % int(time.time()))
args = ["claude", "--debug-file", dbg] + os.environ.get("RIG_ARGS", "").split()
pid, fd = pty.fork()
if pid == 0:
    os.chdir(ws); os.execvpe("claude", args, env)
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 50, 160, 0, 0))
out = bytearray(); t0 = time.time()
while time.time() - t0 < dur:
    r, _, _ = select.select([fd], [], [], 0.1)
    if r:
        try: b = os.read(fd, 65536)
        except OSError: break
        if not b: break
        out += b
sig = signal.SIGKILL if os.environ.get("RIG_SIG", "KILL") == "KILL" else signal.SIGTERM
try: os.kill(pid, sig)
except OSError: pass
time.sleep(1.5)
try: os.kill(pid, signal.SIGKILL)
except OSError: pass
try: os.waitpid(pid, 0)
except OSError: pass
b = bytes(out)
open(os.path.join(run, "raw-%s.bin" % int(t0)), "wb").write(b)
mouse = {m: b.count(("\x1b[?%sh" % m).encode()) for m in ("1000", "1002", "1003", "1006")}
print("run=%s tui=%s dur=%s alt_enter=%d mouse=%s bytes=%d" % (name, tui, dur, b.count(b"\x1b[?1049h"), mouse, len(b)))
try: g = json.load(open(gc)); print("  config:", {k: v for k, v in g.items() if k.startswith("fullscreen")})
except Exception as e: print("  config unreadable:", e)
try:
    for line in open(dbg, errors="replace"):
        if re.search(r"fullscreen|tui|renderer|NO_FLICKER|canary", line, re.I): print("  dbg:", line.rstrip()[:300])
except FileNotFoundError: print("  no debug file")

# Step 18 measurement rig (Claude Code 2.1.352, 2026-12-18). Not part of the product or the suite.
# Derived from steps/17-session-waiting-state.rig.py. Run inside a sandy container that has a Claude login.
# Beside this file it expects: scen/<name>.json ({"args": [...], "dur": s, "settings": {...},
# "route": {"batch": 1, "judge": "<file with the prompt hook text>", "model"?: ..., "timeout"?: ...},
# "skill": 1 (copy decide-skill.md to ~/.claude/skills/decide-with-me/SKILL.md), "plugin": 1 (load thinkkit 0.11.0
# with --plugin-dir), "steps": [[at_s, keys], ...]}), decide-skill.md (thinkkit v0.11.0's SKILL.md), batchhook.py
# (a prototype of the batch rule: exit 2 with a stderr message naming decide-with-me for >= 2 questions, else 0),
# and the judge text file (the measured final text is the prompt in plan section 4.3).
# RIG_CLAUDE_PID=<pid of a running claude that holds CLAUDE_CODE_OAUTH_TOKEN> python3 rig.py <name>
# Hooks are registered in userSettings: /etc/claude-code is read-only in the sandbox. The token is never printed.
# Results: 18-decide-with-me-default.payloads.jsonl.
import json, os, pty, select, signal, sys, time, fcntl, termios, struct, re, shutil
BASE = os.path.dirname(os.path.abspath(__file__))
scen = sys.argv[1]
cfg = json.load(open(os.path.join(BASE, "scen", scen + ".json")))
run = os.path.join(BASE, "runs", scen)
shutil.rmtree(run, ignore_errors=True)
home = os.path.join(run, "home"); cdir = os.path.join(home, ".claude"); ws = os.path.join(run, "ws"); binp = os.path.join(run, "bin")
for d in (cdir, ws, binp): os.makedirs(d)
log = os.path.join(run, "hooks.jsonl")
logger = os.path.join(binp, "hooklog")
open(logger, "w").write("#!/bin/bash\nin=$(cat)\nprintf '{\"t\":%s,\"p\":%s}\\n' \"$(date +%s.%N)\" \"$in\" >> " + log + "\nexit 0\n")
os.chmod(logger, 0o755)
EV = ["SessionStart","UserPromptSubmit","PreToolUse","PostToolUse","PostToolUseFailure","PermissionRequest","PermissionDenied","Notification","Stop","StopFailure","SubagentStart","SubagentStop","SessionEnd"]
hooks = {e: [{"matcher": "*", "hooks": [{"type": "command", "command": logger, "timeout": 5}]}] for e in EV}
route = cfg.get("route", {})
pre = []
if route.get("batch"):
    pre.append({"type": "command", "command": os.path.join(BASE, "batchhook.py"), "timeout": 5})
if route.get("judge"):
    h = {"type": "prompt", "prompt": open(os.path.join(BASE, route["judge"])).read(), "continueOnBlock": True}
    for k in ("model", "timeout"):
        if k in route: h[k] = route[k]
    if "continueOnBlock" in route: h["continueOnBlock"] = route["continueOnBlock"]
    pre.append(h)
if pre:
    hooks["PreToolUse"].append({"matcher": "AskUserQuestion", "hooks": pre})
settings = {"hooks": hooks}
settings.update(cfg.get("settings", {}))
json.dump(settings, open(os.path.join(cdir, "settings.json"), "w"), indent=1)
if cfg.get("skill"):
    sd = os.path.join(cdir, "skills", "decide-with-me"); os.makedirs(sd)
    shutil.copy(os.path.join(BASE, "decide-skill.md"), os.path.join(sd, "SKILL.md"))
src = json.load(open("/home/sandy/.claude/.claude.json"))
for k in ("projects","claudeAiMcpEverConnected","announcementImpressions","githubRepoPaths"): src.pop(k, None)
src["projects"] = {ws: {"hasTrustDialogAccepted": True, "hasCompletedProjectOnboarding": True, "allowedTools": []}}
json.dump(src, open(os.path.join(cdir, ".claude.json"), "w"))
if os.path.isdir("/home/sandy/.claude/statsig"): shutil.copytree("/home/sandy/.claude/statsig", os.path.join(cdir, "statsig"))
tok = None
for kv in open("/proc/%d/environ" % int(os.environ["RIG_CLAUDE_PID"]), "rb").read().split(b"\0"):
    if kv.startswith(b"CLAUDE_CODE_OAUTH_TOKEN="): tok = kv.split(b"=",1)[1].decode()
env = {"HOME": home, "CLAUDE_CONFIG_DIR": cdir, "PATH": binp + ":/usr/local/bin:/usr/bin:/bin", "TERM": "xterm-256color", "SHELL": "/bin/bash", "LANG": "C.UTF-8", "CLAUDE_CODE_OAUTH_TOKEN": tok}
args = ["claude"] + cfg.get("args", [])
if cfg.get("plugin"):
    args += ["--plugin-dir", "/home/sandy/.claude/plugins/cache/sandy-plugins/thinkkit/0.11.0"]
pid, fd = pty.fork()
if pid == 0:
    os.chdir(ws); os.execvpe("claude", args, env)
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 50, 160, 0, 0))
out = bytearray(); t0 = time.time()
steps = cfg["steps"]; si = 0; dur = cfg.get("dur", 90); marks = []
while time.time() - t0 < dur:
    r, _, _ = select.select([fd], [], [], 0.2)
    if r:
        try: b = os.read(fd, 65536)
        except OSError: break
        if not b: break
        out += b
    while si < len(steps) and time.time() - t0 >= steps[si][0]:
        k = steps[si][1].encode().decode("unicode_escape").encode("latin-1")
        os.write(fd, k); marks.append((round(time.time()-t0,1), steps[si][1][:30])); si += 1
for sg in (signal.SIGTERM, signal.SIGKILL):
    try: os.kill(pid, sg)
    except OSError: pass
    time.sleep(1)
try: os.waitpid(pid, 0)
except OSError: pass
txt = re.sub(rb"\x1b\[[0-9;?]*[A-Za-z]|\x1b\][^\x07]*\x07|\x1b[()][A-Z0-9]|\x1b[=>]", b"", bytes(out)).decode("utf-8","replace")
open(os.path.join(run, "screen.txt"), "w").write(txt)
print("keys:", marks)
if os.path.exists(log):
    for ln in open(log):
        d = json.loads(ln); p = d["p"]; t = d["t"] - t0
        ex = {k: p.get(k) for k in ("tool_name","notification_type","source","agent_id","error") if k in p}
        if "tool_input" in p: ex["tool_input"] = json.dumps(p["tool_input"])[:400]
        if "tool_response" in p: ex["tool_response"] = json.dumps(p["tool_response"])[:300]
        if "message" in p: ex["message"] = p["message"][:100]
        print("%6.1f %s %s" % (t, p.get("hook_event_name"), json.dumps(ex)))

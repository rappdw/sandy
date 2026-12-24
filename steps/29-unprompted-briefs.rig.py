# Step 29 measurement rig (Claude Code 2.1.352, Opus 5.5, 2026-12-24). Not part of the product or the suite.
# Headless claude -p runs with a scratch CLAUDE_CONFIG_DIR. The standing instruction goes in the USER-tier
# ~/.claude/CLAUDE.md, the proxy for /etc/claude-code/CLAUDE.md (read-only in a sandbox). Beside it: instruction.md
# (plan section 4.4 text), and S/sitrep.md (thinkkit v0.14.1 skills/sitrep/SKILL.md) and the sandy-brief helper
# extracted from Dockerfile.base. Runs live under /tmp/s29rig-planner: Claude Code will not load a CLAUDE.md under a
# session scratchpad. The marker path is replaced by a fixture marker (SANDY_BRIEF_MARKER) in the skill and the text.
# RIG_CLAUDE_PID=<pid of a claude holding CLAUDE_CODE_OAUTH_TOKEN> python3 rig.py A|B|C  (token never printed)
# step 29 measurement rig: headless claude -p, user-tier CLAUDE.md as the proxy for /etc/claude-code/CLAUDE.md
import json, os, sys, subprocess, shutil, time
BASE = os.path.dirname(os.path.abspath(__file__)); S = os.path.dirname(BASE)
def setup(name, instr=True, skill=True):
    run = os.path.join("/tmp/s29rig-planner", name); shutil.rmtree(run, ignore_errors=True)
    cdir = os.path.join(run, "home", ".claude"); ws = os.path.join(run, "ws"); bd = os.path.join(run, "brief"); binp = os.path.join(run, "bin")
    for d in (cdir, ws, bd, binp): os.makedirs(d)
    marker = os.path.join(run, "marker.json")
    json.dump({"schema": 1, "sandy_version": "2.17.0-dev", "workspace": ws, "permission_mode": "bypassPermissions", "agents": ["claude"], "brief_dir": bd}, open(marker, "w"), indent=1)
    log = os.path.join(run, "brief-calls.log")
    open(os.path.join(binp, "sandy-brief"), "w").write("#!/bin/bash\ndate +%%s >> %s\nexec %s/sandy-brief.real \"$@\"\n" % (log, "/tmp/s29rig-planner"))
    os.chmod(os.path.join(binp, "sandy-brief"), 0o755)
    json.dump({"permissions": {"defaultMode": "bypassPermissions"}, "skipDangerousModePermissionPrompt": True}, open(os.path.join(cdir, "settings.json"), "w"))
    if skill:
        sd = os.path.join(cdir, "skills", "sitrep"); os.makedirs(sd)
        open(os.path.join(sd, "SKILL.md"), "w").write(open(os.path.join(S, "sitrep.md")).read().replace("/etc/sandy-session.json", marker))
    if instr:
        open(os.path.join(cdir, "CLAUDE.md"), "w").write(open(os.path.join(BASE, "instruction.md")).read().replace("/etc/sandy-session.json", marker))
    src = json.load(open("/home/sandy/.claude/.claude.json"))
    for k in ("projects", "claudeAiMcpEverConnected", "announcementImpressions", "githubRepoPaths", "mcpServers"): src.pop(k, None)
    src["projects"] = {ws: {"hasTrustDialogAccepted": True, "hasCompletedProjectOnboarding": True, "allowedTools": []}}
    json.dump(src, open(os.path.join(cdir, ".claude.json"), "w"))
    return dict(run=run, cdir=cdir, ws=ws, bd=bd, binp=binp, marker=marker, log=log)
def token():
    for kv in open("/proc/%d/environ" % int(os.environ["RIG_CLAUDE_PID"]), "rb").read().split(b"\0"):
        if kv.startswith(b"CLAUDE_CODE_OAUTH_TOKEN="): return kv.split(b"=", 1)[1].decode()
def claude(e, prompt, resume=None, extra=()):
    env = {"HOME": os.path.dirname(e["cdir"]), "CLAUDE_CONFIG_DIR": e["cdir"], "PATH": e["binp"] + ":/usr/local/bin:/usr/bin:/bin", "SHELL": "/bin/bash", "LANG": "C.UTF-8",
           "CLAUDE_CODE_OAUTH_TOKEN": token(), "SANDY_BRIEF_MARKER": e["marker"], "SANDY_PANE_AGENT": "claude", "SANDY_AGENT": "claude"}
    args = ["claude", "-p", prompt, "--output-format", "stream-json", "--verbose", "--permission-mode", "bypassPermissions"] + list(extra)
    if resume: args += ["--resume", resume]
    t0 = time.time()
    p = subprocess.run(args, cwd=e["ws"], env=env, capture_output=True, text=True, timeout=400, stdin=subprocess.DEVNULL)
    tools, res, sid = [], None, None
    for line in p.stdout.splitlines():
        try: ev = json.loads(line)
        except Exception: continue
        sid = ev.get("session_id", sid)
        if ev.get("type") == "assistant":
            for c in ev["message"].get("content", []):
                if c.get("type") == "tool_use":
                    i = c.get("input", {}); tools.append(c["name"] + ":" + (i.get("command") or i.get("skill") or i.get("file_path") or "")[:70].replace("\n", " "))
        if ev.get("type") == "result": res = ev
    calls = len(open(e["log"]).read().split()) if os.path.exists(e["log"]) else 0
    u = (res or {}).get("usage", {})
    out = {"prompt": prompt[:60], "secs": round(time.time() - t0, 1), "rc": p.returncode, "tools": tools, "brief_calls_total": calls,
           "cost_usd": (res or {}).get("total_cost_usd"), "in": u.get("input_tokens"), "cache_read": u.get("cache_read_input_tokens"), "cache_create": u.get("cache_creation_input_tokens"), "out": u.get("output_tokens"),
           "turns": (res or {}).get("num_turns"), "model": list(((res or {}).get("modelUsage") or {}).keys()), "sid": sid, "text": ((res or {}).get("result") or "")[:200], "err": p.stderr[-300:]}
    print(json.dumps(out)); sys.stdout.flush(); return out
def brief(e):
    f = os.path.join(e["bd"], "claude.json")
    return open(f).read() if os.path.exists(f) else None
if __name__ == "__main__":
    which = sys.argv[1]
    if which == "A":   # instruction on: working turn, question turn, working turn on resume
        e = setup("A")
        r1 = claude(e, "Create a file notes.txt in the current directory containing the single line: hello")
        print("BRIEF1", brief(e))
        r2 = claude(e, "What is 17 times 23? Just answer.", resume=r1["sid"])
        r3 = claude(e, "Append a second line 'world' to notes.txt.", resume=r1["sid"])
        print("BRIEF3", brief(e))
    if which == "B":   # baseline: no instruction, same two working turns
        e = setup("B", instr=False)
        r1 = claude(e, "Create a file notes.txt in the current directory containing the single line: hello")
        r3 = claude(e, "Append a second line 'world' to notes.txt.", resume=r1["sid"])
        print("BRIEF", brief(e))
    if which == "C":   # a conversation started WITHOUT the instruction, then CLAUDE.md added, then resumed
        e = setup("C", instr=False)
        r1 = claude(e, "Create a file notes.txt in the current directory containing the single line: hello")
        open(os.path.join(e["cdir"], "CLAUDE.md"), "w").write(open(os.path.join(BASE, "instruction.md")).read().replace("/etc/sandy-session.json", e["marker"]))
        r3 = claude(e, "Append a second line 'world' to notes.txt.", resume=r1["sid"])
        print("BRIEF", brief(e))

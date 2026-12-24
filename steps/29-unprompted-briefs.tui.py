# Step 29 TUI rig: one interactive claude on a pty; a working turn, /clear, a working turn, /compact, a working turn.
# Counts sandy-brief calls through the wrapper rig.py installs. Needs 29-unprompted-briefs.rig.py importable as rig.
import rig, os, pty, select, time, fcntl, termios, struct, signal, json
e = rig.setup("T")
env = {"HOME": os.path.dirname(e["cdir"]), "CLAUDE_CONFIG_DIR": e["cdir"], "PATH": e["binp"] + ":/usr/local/bin:/usr/bin:/bin", "TERM": "xterm-256color", "SHELL": "/bin/bash", "LANG": "C.UTF-8",
       "CLAUDE_CODE_OAUTH_TOKEN": rig.token(), "SANDY_BRIEF_MARKER": e["marker"], "SANDY_PANE_AGENT": "claude", "SANDY_AGENT": "claude"}
steps = [(12, "Create a file a.txt containing: one"), (12.5, "\r"), (50, "/clear"), (50.5, "\r"), (56, "Create a file b.txt containing: two"), (56.5, "\r"), (95, "/compact"), (95.5, "\r"), (150, "Create a file c.txt containing: three"), (150.5, "\r")]
pid, fd = pty.fork()
if pid == 0:
    os.chdir(e["ws"]); os.execvpe("claude", ["claude", "--permission-mode", "bypassPermissions"], env)
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 50, 160, 0, 0))
t0 = time.time(); si = 0; out = bytearray(); marks = []
def calls(): return len(open(e["log"]).read().split()) if os.path.exists(e["log"]) else 0
while time.time() - t0 < 195:
    r, _, _ = select.select([fd], [], [], 0.2)
    if r:
        try: b = os.read(fd, 65536)
        except OSError: break
        if not b: break
        out += b
    while si < len(steps) and time.time() - t0 >= steps[si][0]:
        os.write(fd, steps[si][1].encode()); marks.append((round(time.time() - t0, 1), steps[si][1][:20], calls())); si += 1
marks.append((round(time.time() - t0, 1), "end", calls()))
for sg in (signal.SIGTERM, signal.SIGKILL):
    try: os.kill(pid, sg)
    except OSError: pass
    time.sleep(1)
try: os.waitpid(pid, 0)
except OSError: pass
print(marks)
print(sorted(os.listdir(e["ws"])))
print(open(os.path.join(e["bd"], "claude.json")).read() if os.path.exists(os.path.join(e["bd"], "claude.json")) else None)
open("/tmp/s29rig-planner/T/screen.raw", "wb").write(bytes(out))

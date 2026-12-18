"""sandy-claude-activity, run for real.

The helper is baked into Dockerfile.base by sandy's generate_dockerfile_base
heredoc; this extracts it from the script (so it tests what ships) and feeds it
hook payloads shaped like the ones Claude Code 2.1.310 sent in a measured TUI
run. Run by the contracts group (suite_runner.py); also runnable on its own:
python3 test/test_claude_activity.py
"""
import datetime
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SANDY = Path(os.environ.get("SANDY_SCRIPT") or Path(__file__).resolve().parent.parent / "sandy")
T0 = 1_790_000_000  # a fixed UTC epoch, so dates and ages are exact


def _heredoc(name):
    text = SANDY.read_text()
    m = re.search(r"<<'%s' \\\n[^\n]*\n(.*?)\n%s\n" % (name, name), text, re.S)
    if not m:
        raise RuntimeError("heredoc %s not found in sandy" % name)
    return m.group(1) + "\n"


def day(t):
    return datetime.datetime.fromtimestamp(t, tz=datetime.timezone.utc).strftime("%Y-%m-%d")


class Base(unittest.TestCase):
    agent = "claude"
    helper_args = ()
    launch = None  # SANDY_LAUNCH_ID for the hook; None leaves it unset

    def setUp(self):
        self.td = Path(tempfile.mkdtemp())
        self.helper = self.td / "sandy-claude-activity"
        self.helper.write_text(_heredoc("CLAUDE_ACTIVITY_HELPER"))
        self.helper.chmod(0o755)
        self.out = self.td / "activity"
        self.marker = self.td / "marker.json"
        self.marker.write_text(json.dumps({"sandbox_name": "proj-1a2b3c4d"}))
        self.tsv = self.td / "sessions.tsv"
        self.t = T0

    def tearDown(self):
        shutil.rmtree(self.td, ignore_errors=True)

    def hook(self, event, sid="s1", raw=None, **extra):
        p = dict(extra, hook_event_name=event, session_id=sid)
        env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "HOME": str(self.td),
               "SANDY_ACTIVITY_DIR": str(self.out), "SANDY_ACTIVITY_MARKER": str(self.marker),
               "SANDY_ACTIVITY_SESSIONS": str(self.tsv), "SANDY_ACTIVITY_NOW": str(self.t)}
        if self.launch is not None:
            env["SANDY_LAUNCH_ID"] = self.launch
        r = subprocess.run([sys.executable, "-I", str(self.helper), *self.helper_args], input=raw if raw is not None else json.dumps(p),
                           capture_output=True, text=True, env=env, timeout=20)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(r.stdout, "", "a hook must print nothing (UserPromptSubmit stdout reaches the prompt)")
        return r

    def lines(self):
        out = []
        for f in sorted(self.out.glob("activity-*.jsonl")):
            out += [json.loads(x) for x in f.read_text().splitlines()]
        return out

    def latest(self):
        return json.loads((self.out / "activity-latest.json").read_text())

    def entry(self, sid="s1"):
        return self.latest()["sessions"][sid]


def _iso(t):
    return datetime.datetime.fromtimestamp(t, tz=datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


class LaunchId(Base):
    """#685: the record says which launch wrote each entry, and when the entry
    entered its current state in that launch."""
    launch = "L1"

    def test_entry_and_file_carry_the_launch(self):
        self.hook("UserPromptSubmit")
        self.assertEqual(self.entry()["launch_id"], "L1")
        self.assertEqual(self.latest()["launch_id"], "L1")
        self.assertEqual(list(self.latest()), ["v", "launch_id", "sessions"])

    def test_bad_or_missing_env_is_null(self):
        for bad in ("a-b", "x" * 65, "", "a b"):
            self.launch = bad
            self.hook("UserPromptSubmit", sid="s" + str(len(bad)))
            self.assertIsNone(self.entry("s" + str(len(bad)))["launch_id"], bad)
            self.assertIsNone(self.latest()["launch_id"], bad)
        self.launch = None
        self.hook("UserPromptSubmit", sid="none")
        self.assertIsNone(self.entry("none")["launch_id"])
        self.launch = "x" * 64
        self.hook("UserPromptSubmit", sid="max")
        self.assertEqual(self.entry("max")["launch_id"], "x" * 64)

    def test_state_since_moves_on_a_state_change_only(self):
        self.hook("UserPromptSubmit")
        self.assertEqual(self.entry()["state_since"], _iso(T0))
        self.t += 30
        self.hook("PreToolUse", tool_name="Bash")
        self.assertEqual(self.entry()["state_since"], _iso(T0), "a non-changing event")
        self.t += 30
        self.hook("SubagentStart", agent_id="a1")
        e = self.entry()
        self.assertEqual(e["subagents_active"], 1)
        self.assertEqual((e["ts"], e["state_since"]), (_iso(T0 + 60), _iso(T0)),
                         "a subagent-only change moves ts, not state_since")
        self.t += 30
        self.hook("Stop")
        self.assertEqual(self.entry()["state_since"], _iso(T0 + 90))

    def test_an_entry_of_an_earlier_launch_is_restamped(self):
        self.launch = "L0"
        self.hook("Stop")
        self.assertEqual(self.entry()["state_since"], _iso(T0))
        self.t += 600
        self.launch = "L1"
        self.hook("Stop")
        e = self.entry()
        self.assertEqual((e["launch_id"], e["state"], e["state_since"]), ("L1", "idle", _iso(T0 + 600)))
        self.assertEqual(self.latest()["launch_id"], "L1")

    def test_other_sessions_keep_their_launch(self):
        self.launch = "L0"
        self.hook("UserPromptSubmit", sid="old")
        self.launch = "L1"
        self.t += 5
        self.hook("UserPromptSubmit", sid="new")
        self.assertEqual((self.entry("old")["launch_id"], self.entry("old")["state_since"]), ("L0", _iso(T0)))
        self.assertEqual(self.entry("new")["launch_id"], "L1")

    def test_a_bad_stored_state_since_is_replaced(self):
        self.hook("UserPromptSubmit")
        d = self.latest()
        d["sessions"]["s1"]["state_since"] = "yesterday"
        (self.out / "activity-latest.json").write_text(json.dumps(d))
        self.t += 10
        self.hook("PreToolUse")
        self.assertEqual(self.entry()["state_since"], _iso(T0 + 10))

    def test_the_history_line_is_unchanged(self):
        self.hook("UserPromptSubmit")
        self.assertNotIn("launch_id", self.lines()[0])
        self.assertNotIn("state_since", self.lines()[0])


class States(Base):
    def test_turn_sequence_and_line_schema(self):
        for ev in ("SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Stop"):
            self.hook(ev, source="startup") if ev == "SessionStart" else self.hook(ev)
        ls = self.lines()
        self.assertEqual([(l["event"], l["state"], l["seq"]) for l in ls],
                         [("SessionStart", "idle", 1), ("UserPromptSubmit", "working", 2), ("Stop", "idle", 3)])
        self.assertEqual(set(ls[0]), {"v", "ts", "sandbox", "agent", "session_id", "session_name", "seq",
                                      "event", "state", "subagents_active", "detail"})
        self.assertEqual((ls[0]["v"], ls[0]["agent"], ls[0]["sandbox"], ls[0]["session_name"]),
                         (1, self.agent, "proj-1a2b3c4d", None))
        self.assertTrue(re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ", ls[0]["ts"]))
        self.assertEqual(self.latest()["v"], 1)

    def test_only_changes_are_logged_but_last_event_ts_moves(self):
        self.hook("UserPromptSubmit")
        self.t += 30
        self.hook("PreToolUse", tool_name="Bash")
        self.t += 30
        self.hook("PostToolUse", tool_name="Bash")
        self.assertEqual(len(self.lines()), 1)
        e = self.entry()
        self.assertEqual((e["state"], e["seq"], e["event"], e["last_event"]), ("working", 1, "UserPromptSubmit", "PostToolUse"))
        self.assertEqual(e["last_event_ts"], datetime.datetime.fromtimestamp(T0 + 60, tz=datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"))

    def test_notifications(self):
        self.hook("UserPromptSubmit")
        self.hook("PreToolUse", tool_name="Write")
        self.hook("Notification", notification_type="permission_prompt", message="Claude needs your permission")
        self.assertEqual((self.entry()["state"], self.entry()["detail"]), ("waiting", "permission_prompt"))
        self.hook("PostToolUse", tool_name="Write")
        self.assertEqual(self.entry()["state"], "working")
        self.hook("Notification", notification_type="auth_success")
        self.assertEqual(self.entry()["state"], "working", "an unrelated notification is not a state")
        self.hook("Notification", notification_type="idle_prompt")
        self.assertEqual(self.entry()["state"], "idle")

    def test_stopfailure_and_session_end(self):
        self.hook("UserPromptSubmit")
        self.hook("StopFailure")
        self.assertEqual(self.entry()["state"], "idle")
        self.hook("SessionEnd")
        self.assertEqual(self.entry()["state"], "ended")
        self.assertEqual(self.lines()[-1]["seq"], 3)

    def test_sessions_are_separate(self):
        self.hook("UserPromptSubmit", sid="a")
        self.hook("UserPromptSubmit", sid="b")
        self.hook("Stop", sid="a")
        self.assertEqual((self.entry("a")["state"], self.entry("a")["seq"]), ("idle", 2))
        self.assertEqual((self.entry("b")["state"], self.entry("b")["seq"]), ("working", 1))

    def test_session_name_from_sandys_record(self):
        self.tsv.write_text("launch\tL1\tdone\nctl\tup\ts-named\tController\tyes\tnone\t-\n")
        self.hook("UserPromptSubmit", sid="s-named")
        self.hook("UserPromptSubmit", sid="s-other")
        self.assertEqual(self.entry("s-named")["session_name"], "Controller")
        self.assertIsNone(self.entry("s-other")["session_name"])

    def test_no_marker_gives_null_sandbox(self):
        self.marker.unlink()
        self.hook("UserPromptSubmit")
        self.assertIsNone(self.entry()["sandbox"])


class Waits(Base):
    """#703: a pending question, a plan approval and a declared wait read waiting."""
    launch = "L1"
    M1 = "sandy-await-input"
    M2 = "command -v sandy-await-input >/dev/null && sandy-await-input"

    def sd(self, sid="s1"):
        e = self.entry(sid)
        return e["state"], e["detail"]

    def step(self, ev, **kw):
        self.t += 7
        self.hook(ev, **kw)

    def turn_to_marker(self, cmd, tool="Bash"):
        self.step("UserPromptSubmit")
        self.step("PreToolUse", tool_name=tool, tool_input={"command": cmd})
        self.step("PostToolUse", tool_name=tool, tool_input={"command": cmd})

    def test_ask_user_question(self):
        self.step("UserPromptSubmit")
        self.step("PreToolUse", tool_name="AskUserQuestion", tool_input={"questions": []})
        self.assertEqual(self.sd(), ("waiting", "ask_user"))
        self.step("Notification", notification_type="permission_prompt")
        self.assertEqual(self.sd(), ("waiting", "ask_user"))
        self.step("Notification", notification_type="idle_prompt")
        self.assertEqual(self.sd(), ("waiting", "ask_user"))
        self.step("PostToolUse", tool_name="AskUserQuestion")
        self.assertEqual(self.sd(), ("working", None))
        self.step("Stop")
        self.assertEqual(self.sd(), ("idle", None))

    def test_exit_plan_mode(self):
        self.step("UserPromptSubmit")
        self.step("PreToolUse", tool_name="ExitPlanMode", tool_input={})
        self.assertEqual(self.sd(), ("waiting", "plan_approval"))
        self.step("Notification", notification_type="permission_prompt")
        self.step("Notification", notification_type="idle_prompt")
        self.assertEqual(self.sd(), ("waiting", "plan_approval"))
        self.step("PostToolUse", tool_name="ExitPlanMode", tool_input={})
        self.assertEqual(self.sd(), ("working", None))

    def test_declared_both_forms(self):
        for i, cmd in enumerate((self.M1, self.M2)):
            sid = "d%d" % i
            self.step("UserPromptSubmit", sid=sid)
            self.step("PreToolUse", sid=sid, tool_name="Bash", tool_input={"command": cmd})
            self.assertEqual(self.sd(sid), ("working", None))
            self.step("PostToolUse", sid=sid, tool_name="Bash", tool_input={"command": cmd})
            self.step("Stop", sid=sid)
            self.step("SubagentStop", sid=sid, agent_id="internal")
            self.assertEqual(self.sd(sid), ("waiting", "declared"))
            self.step("Notification", sid=sid, notification_type="idle_prompt")
            self.assertEqual(self.sd(sid), ("waiting", "declared"))

    def test_unmarked_stop_is_idle(self):
        self.turn_to_marker("ls")
        self.step("Stop")
        self.assertEqual(self.sd(), ("idle", None))

    def test_only_exact_strings_mark(self):
        bad = [(" " + self.M1, "Bash", None), (self.M1 + " ", "Bash", None), (self.M1 + " now", "Bash", None),
               (self.M1 + "; true", "Bash", None), (self.M1 + "\n", "Bash", None),
               ("command -v sandy-await-input && sandy-await-input", "Bash", None),
               (self.M2 + " ", "Bash", None), ("/usr/local/bin/sandy-await-input", "Bash", None),
               ("SANDY-AWAIT-INPUT", "Bash", None), (self.M1, "bash", None), (self.M1, "Write", None),
               (None, "Bash", self.M1), (None, "Bash", {"command": [self.M1]}), (None, "Bash", {}), (None, "Bash", 5)]
        for i, (cmd, tool, ti) in enumerate(bad):
            sid = "b%d" % i
            self.step("UserPromptSubmit", sid=sid)
            self.step("PreToolUse", sid=sid, tool_name=tool, tool_input=ti if ti is not None else {"command": cmd})
            self.step("PostToolUse", sid=sid, tool_name=tool)
            self.step("Stop", sid=sid)
            self.assertEqual(self.sd(sid), ("idle", None), (cmd, tool, ti))

    def test_mark_clears(self):
        cases = {
            "read": [("PreToolUse", {"tool_name": "Read"})],
            "bash": [("PreToolUse", {"tool_name": "Bash", "tool_input": {"command": "ls"}})],
            "prompt": [("UserPromptSubmit", {})],
            "resume": [("Stop", {}), ("SessionStart", {"source": "resume"})],
            "end": [("SessionEnd", {})],
            "ask": [("PreToolUse", {"tool_name": "AskUserQuestion"}), ("PostToolUse", {"tool_name": "AskUserQuestion"})],
        }
        for name, evs in cases.items():
            self.step("UserPromptSubmit", sid=name)
            self.step("PreToolUse", sid=name, tool_name="Bash", tool_input={"command": self.M1})
            for ev, kw in evs:
                self.step(ev, sid=name, **kw)
            self.step("Stop", sid=name)
            self.assertEqual(self.sd(name), ("idle", None), name)
            self.assertFalse(self.entry(name)["awaiting_input"], name)

    def test_compact_keeps_the_mark(self):
        self.turn_to_marker(self.M1)
        self.step("SessionStart", source="compact")
        self.step("Stop")
        self.assertEqual(self.sd(), ("waiting", "declared"))

    def test_idle_prompt_does_not_downgrade(self):
        self.turn_to_marker(self.M1)
        self.step("Stop")
        self.step("Notification", notification_type="idle_prompt")
        self.assertEqual(self.sd(), ("waiting", "declared"))
        self.step("UserPromptSubmit")
        self.assertEqual(self.sd(), ("working", None))

    def test_dialog_permission_prompt_keeps_the_tool_wait(self):
        self.step("PreToolUse", tool_name="AskUserQuestion")
        n = len(self.lines())
        self.step("Notification", notification_type="permission_prompt")
        self.assertEqual((self.sd(), len(self.lines())), (("waiting", "ask_user"), n))
        # any other permission_prompt behaves as before
        self.step("PreToolUse", sid="o", tool_name="Write")
        self.step("Notification", sid="o", notification_type="permission_prompt")
        self.assertEqual(self.sd("o"), ("waiting", "permission_prompt"))
        self.step("Notification", sid="o", notification_type="idle_prompt")
        self.assertEqual(self.sd("o"), ("idle", "idle_prompt"))

    def test_detail_change_while_waiting_is_a_change(self):
        self.step("PreToolUse", tool_name="Write")
        self.step("Notification", notification_type="permission_prompt")
        before = self.entry()
        n = len(self.lines())
        self.step("PreToolUse", tool_name="AskUserQuestion")
        ls = self.lines()
        self.assertEqual(len(ls), n + 1)
        self.assertEqual((ls[-1]["state"], ls[-1]["detail"], ls[-1]["seq"]), ("waiting", "ask_user", before["seq"] + 1))
        self.assertEqual(self.entry()["state_since"], before["state_since"])

    def test_permission_prompt_after_a_subagent_change_is_not_a_change(self):
        # as at HEAD: the subagent-only change re-records the detail as null, and the
        # next permission_prompt (same state, no held wait) is not a change
        for ev, kw in (("UserPromptSubmit", {}), ("PreToolUse", {"tool_name": "Write"}),
                       ("Notification", {"notification_type": "permission_prompt"}),
                       ("SubagentStart", {"agent_id": "a1"})):
            self.step(ev, **kw)
        self.assertEqual((self.sd(), self.entry()["seq"]), (("waiting", None), 3))
        self.step("Notification", notification_type="permission_prompt")
        self.assertEqual((self.sd(), self.entry()["seq"], len(self.lines())), (("waiting", None), 3, 3))

    def test_subagent_change_keeps_held_detail(self):
        self.step("PreToolUse", tool_name="AskUserQuestion")
        self.step("SubagentStart", agent_id="a1")
        e = self.entry()
        self.assertEqual((e["state"], e["detail"], e["subagents_active"]), ("waiting", "ask_user", 1))
        self.assertEqual((self.lines()[-1]["detail"], self.lines()[-1]["subagents_active"]), ("ask_user", 1))

    def test_mark_is_on_the_entry_only(self):
        self.step("UserPromptSubmit")
        self.assertIs(self.entry()["awaiting_input"], False)
        self.step("PreToolUse", tool_name="Bash", tool_input={"command": self.M1})
        self.assertIs(self.entry()["awaiting_input"], True)
        self.step("PostToolUse", tool_name="Bash")
        self.assertIs(self.entry()["awaiting_input"], True)
        self.step("UserPromptSubmit")
        self.assertIs(self.entry()["awaiting_input"], False)
        for l in self.lines():
            self.assertEqual(set(l), {"v", "ts", "sandbox", "agent", "session_id", "session_name", "seq",
                                      "event", "state", "subagents_active", "detail"})

    def test_a_stored_mark_counts_only_when_true(self):
        self.turn_to_marker(self.M1)
        latest = self.latest()
        latest["sessions"]["s1"]["awaiting_input"] = "true"
        (self.out / "activity-latest.json").write_text(json.dumps(latest))
        self.step("Stop")
        self.assertEqual(self.sd(), ("idle", None))


class Subagents(Base):
    def test_counted_by_id_and_internal_stops_ignored(self):
        self.hook("UserPromptSubmit")
        self.hook("SubagentStop", agent_id="internal1", agent_type="")
        self.assertEqual(self.entry()["subagents_active"], 0, "a stop for an id that never started must not count")
        self.hook("SubagentStart", agent_id="a1", agent_type="general-purpose")
        self.hook("SubagentStart", agent_id="a2", agent_type="general-purpose")
        self.hook("SubagentStop", agent_id="internal2", agent_type="")
        self.assertEqual(self.entry()["subagents_active"], 2)
        self.hook("Stop")
        e = self.entry()
        self.assertEqual((e["state"], e["subagents_active"]), ("idle", 2), "a background subagent outlives the turn")
        self.hook("SubagentStop", agent_id="a1")
        self.assertEqual(self.entry()["subagents_active"], 1)
        self.assertEqual([l["subagents_active"] for l in self.lines()], [0, 1, 2, 2, 1])

    def test_session_start_resets_but_compact_does_not(self):
        self.hook("UserPromptSubmit")
        self.hook("SubagentStart", agent_id="a1")
        self.hook("SessionStart", source="compact")
        self.assertEqual((self.entry()["state"], self.entry()["subagents_active"]), ("working", 1))
        self.hook("SessionStart", source="resume")
        self.assertEqual((self.entry()["state"], self.entry()["subagents_active"]), ("idle", 0))


class Retention(Base):
    def test_prune_idle_or_ended_after_24h_only(self):
        for sid in ("old-idle", "old-ended", "old-working", "fresh-idle"):
            self.hook("UserPromptSubmit", sid=sid)
        self.hook("Stop", sid="old-idle")
        self.hook("SessionEnd", sid="old-ended")
        self.t += 23 * 3600
        self.hook("Stop", sid="fresh-idle")
        self.t += 2 * 3600
        self.hook("UserPromptSubmit", sid="now")
        self.assertEqual(sorted(self.latest()["sessions"]), ["fresh-idle", "now", "old-working"])

    def test_daily_files_kept_14_days(self):
        self.out.mkdir()
        old, keep = self.out / ("activity-%s.jsonl" % day(T0 - 15 * 86400)), self.out / ("activity-%s.jsonl" % day(T0 - 13 * 86400))
        other = self.out / "notes.txt"
        for f in (old, keep, other):
            f.write_text("x\n")
        self.hook("UserPromptSubmit")
        self.assertFalse(old.exists())
        self.assertTrue(keep.exists() and other.exists())
        self.assertTrue((self.out / ("activity-%s.jsonl" % day(T0))).exists())


class Robustness(Base):
    def test_bad_input_prints_nothing_and_records_nothing(self):
        for raw in ("", "not json", "[1,2]", "null", json.dumps({"hook_event_name": "Stop"}),
                    json.dumps({"hook_event_name": "Stop", "session_id": "../../etc"}),
                    json.dumps({"hook_event_name": "Stop", "session_id": "x" * 500})):
            self.hook("Stop", raw=raw)
        self.assertFalse((self.out / "activity-latest.json").exists())

    def test_never_writes_through_a_planted_link(self):
        self.out.mkdir()
        victim = self.td / "victim"
        victim.write_text("keep\n")
        (self.out / ("activity-%s.jsonl" % day(T0))).symlink_to(victim)
        (self.out / "activity-latest.json").symlink_to(victim)
        self.hook("UserPromptSubmit")
        self.assertEqual(victim.read_text(), "keep\n")
        (self.out / ".lock").unlink()
        (self.out / ".lock").symlink_to(victim)
        (self.out / "activity-latest.json").unlink()
        self.hook("Stop")
        self.assertEqual(victim.read_text(), "keep\n")
        self.assertFalse((self.out / "activity-latest.json").exists(), "a planted lock link stops the write")

    def test_symlinked_activity_dir_is_refused(self):
        real = self.td / "elsewhere"
        real.mkdir()
        self.out.symlink_to(real)
        self.hook("UserPromptSubmit")
        self.assertEqual(list(real.iterdir()), [])

    def test_concurrent_hooks_lose_no_session(self):
        env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "HOME": str(self.td),
               "SANDY_ACTIVITY_DIR": str(self.out), "SANDY_ACTIVITY_MARKER": str(self.marker),
               "SANDY_ACTIVITY_SESSIONS": str(self.tsv), "SANDY_ACTIVITY_NOW": str(self.t)}
        procs = [subprocess.Popen([sys.executable, "-I", str(self.helper), *self.helper_args], stdin=subprocess.PIPE, env=env)
                 for _ in range(40)]
        for i, p in enumerate(procs):
            p.stdin.write(json.dumps({"hook_event_name": "UserPromptSubmit", "session_id": "c%d" % i}).encode())
            p.stdin.close()
        for p in procs:
            p.wait(timeout=60)
        self.assertEqual(len(self.latest()["sessions"]), 40, "an unlocked read-modify-write drops sessions")
        self.assertEqual(len(self.lines()), 40)


if __name__ == "__main__":
    unittest.main(verbosity=1)

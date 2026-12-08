"""Host properties executed against production source, never copied algorithms."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parent.parent
SOURCE = (ROOT / "sandy").read_text()


def span(start, end, source=SOURCE):
    if source.count(start) != 1 or source.count(end) != 1:
        raise AssertionError("production extraction anchor missing or ambiguous")
    return source.split(start, 1)[1].split(end, 1)[0]


def function(name, source=SOURCE):
    match = re.search(r"^" + re.escape(name) + r"\(\)\s*\{.*?^\}", source, re.M | re.S)
    if not match:
        raise AssertionError("missing production function: " + name)
    return match[0] + "\n"


def gemini_credential_probe_source():
    """Run the production loader and mount assembly with synthetic credentials."""
    staged_name = next(line for line in SOURCE.splitlines() if line.startswith('_sandy_staged_name()'))
    mount_start = '    RUN_FLAGS+=(-v "$SANDBOX_DIR/gemini:/home/sandy/.gemini")'
    mount_end = '\nfi\nif _sandy_agent_has codex; then\n    RUN_FLAGS+=(-v "$SANDBOX_DIR/codex:/home/sandy/.codex")'
    return ('set -euo pipefail\ninfo() { :; }; warn() { echo "$*" >&2; }\n'
            + staged_name + '\n' + function('_gemini_write_auth_type') + function('load_gemini_credentials')
            + '\n_sandy_launch_id=credential-probe\nGEMINI_CRED_TMPDIR=""\nGEMINI_ADC_MOUNT=""\n'
            + 'RUN_FLAGS=()\nmkdir -p "$SANDBOX_DIR/gemini"\nload_gemini_credentials\n'
            + mount_start + span(mount_start, mount_end)
            + '\nprintf "%s\\0" "$GEMINI_CRED_TMPDIR" "$GEMINI_SELECTED_AUTH" "${RUN_FLAGS[@]}"\n')


def gemini_credential_cleanup_source():
    start = '    if [ -n "${GEMINI_CRED_TMPDIR:-}" ]; then\n        rm -rf "$GEMINI_CRED_TMPDIR" || true\n'
    end = '    if [ -n "${CODEX_CRED_TMPDIR:-}" ]; then\n        rm -rf "$CODEX_CRED_TMPDIR" || true\n'
    return start + span(start, end)


class ProductionContracts(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.home = self.root / "home"
        self.ws = self.home / "workspace"
        self.sb = self.root / "sandbox"
        for path in (self.ws, self.sb / "claude", self.home / ".claude"):
            path.mkdir(parents=True, exist_ok=True)
        self.env = {"PATH": os.environ["PATH"], "HOME": str(self.home),
                    "WORK_DIR": str(self.ws), "SANDBOX_DIR": str(self.sb),
                    "SANDY_HOME": str(self.home / ".sandy"), "SANDBOX_IS_NEW": "true"}

    def run_source(self, code, **env):
        prefix = 'set -euo pipefail\ninfo() { :; }; warn() { echo "$*" >&2; }; error() { echo "$*" >&2; }\n'
        return subprocess.run(["bash", "-c", prefix + code], env={**self.env, **env},
                              stdin=subprocess.DEVNULL, text=True, capture_output=True, timeout=20)

    def test_gemini_oauth_refresh_is_private_per_launch_and_cleaned_up(self):
        host_dir = self.home / '.gemini'
        host_dir.mkdir()
        original = '{"access_token":"fixture-old","refresh_token":"fixture-refresh"}'
        for filename in ('oauth_creds.json', 'tokens.json'):
            with self.subTest(filename=filename):
                host = host_dir / filename
                host.write_text(original)
                copies = []
                for _ in range(2):
                    run = self.run_source(gemini_credential_probe_source(), SANDY_GEMINI_AUTH='oauth',
                                          TMPDIR=str(self.root))
                    self.assertEqual(run.returncode, 0, run.stderr)
                    directory, auth, *flags = run.stdout.rstrip('\0').split('\0')
                    copy = Path(directory) / filename
                    copies.append(copy)
                    self.assertEqual(auth, 'oauth-personal')
                    self.assertIn(str(copy) + ':/home/sandy/.gemini/' + filename + ':rw', flags)
                    self.assertEqual(Path(directory).stat().st_mode & 0o777, 0o700)
                    self.assertEqual(copy.stat().st_mode & 0o777, 0o600)
                    self.assertFalse(copy.samefile(host))
                    self.assertEqual(copy.read_text(), original)
                self.assertNotEqual(copies[0], copies[1])
                copies[0].write_text('{"access_token":"fixture-refreshed"}')
                self.assertEqual(host.read_text(), original)
                self.assertEqual(copies[1].read_text(), original)
                # Cleanup must unlink a planted symlink without following it.
                (copies[0].parent / 'planted').symlink_to(host_dir, target_is_directory=True)
                for copy in copies:
                    run = self.run_source(gemini_credential_cleanup_source(), GEMINI_CRED_TMPDIR=str(copy.parent))
                    self.assertEqual(run.returncode, 0, run.stderr)
                    self.assertFalse(copy.parent.exists())
                self.assertEqual(host.read_text(), original)
                host.unlink()
        # API-key mode must not import OAuth, and the original ADC file stays RO.
        (host_dir / 'oauth_creds.json').write_text(original)
        run = self.run_source(gemini_credential_probe_source(), SANDY_GEMINI_AUTH='api_key',
                              GEMINI_API_KEY='fixture-key', TMPDIR=str(self.root))
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual(run.stdout.split('\0')[:2], ['', 'gemini-api-key'])
        self.assertNotIn('oauth_creds.json', run.stdout)
        adc = self.home / '.config/gcloud/application_default_credentials.json'
        adc.parent.mkdir(parents=True)
        adc.write_text('{}')
        run = self.run_source(gemini_credential_probe_source(), SANDY_GEMINI_AUTH='adc', TMPDIR=str(self.root))
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertIn(str(adc) + ':/home/sandy/.config/gcloud/application_default_credentials.json:ro', run.stdout)

    def test_virtualenv_detection_and_version_precedence(self):
        code = "SANDY_VENV_OVERLAY_ACTIVE=false\n" + span(
            "SANDY_VENV_OVERLAY_ACTIVE=false\n", "# Skill pack persistent state.")
        code += '\nprintf "%s|%s" "$SANDY_VENV_OVERLAY_ACTIVE" "$SANDY_VENV_PYTHON_VERSION"\n'
        venv = self.ws / ".venv"
        self.assertEqual(self.run_source(code).stdout, "false|")
        venv.mkdir()
        for cfg, expected in (("version_info = 3.10.16.final.0", "3.10"),
                              ("version = 3.11.5", "3.11"), ("home = /usr/bin", "")):
            (venv / "pyvenv.cfg").write_text(cfg + "\n")
            run = self.run_source(code)
            self.assertEqual(run.returncode, 0, run.stderr)
            self.assertEqual(run.stdout, "true|" + expected)
        (self.ws / ".python-version").write_text("3.12\n")
        self.assertEqual(self.run_source(code).stdout, "true|3.12")
        (self.ws / ".python-version").write_text("3.11; touch INJECTED\n")
        self.assertEqual(self.run_source(code).stdout, "true|")
        self.assertEqual(self.run_source(code, SANDY_VENV_OVERLAY="0").stdout, "false|")
        shutil.rmtree(venv)
        venv.symlink_to(self.sb)
        self.assertEqual(self.run_source(code).stdout, "false|")
        self.assertFalse((self.ws / "INJECTED").exists())
        # Removing the actual production opt-out must change this observation.
        venv.unlink()
        venv.mkdir()
        mutant = code.replace('[ "${SANDY_VENV_OVERLAY:-1}" != "0" ]', 'true', 1)
        self.assertNotEqual(mutant, code)
        self.assertNotEqual(self.run_source(mutant, SANDY_VENV_OVERLAY="0").stdout, "false|")

    def test_world_open_lan_refusal_and_positive_control(self):
        code = span('# Sanity: reject world-open SANDY_ALLOW_LAN_HOSTS values.',
                    '# Validate SANDY_LOCAL_LLM_HOST (host:port).')
        # The first line after the anchor is prose continuing its comment.
        code = code[code.index('\nif ['):]
        for value in ("0.0.0.0/0", "::/0", "10.0.0.1, ::/0"):
            run = self.run_source(code, SANDY_ALLOW_LAN_HOSTS=value)
            self.assertEqual(run.returncode, 1, run.stderr)
            self.assertIn("world-open entry", run.stderr)
        for value in ("", "10.0.0.1", "192.168.1.0/24"):
            self.assertEqual(self.run_source(code, SANDY_ALLOW_LAN_HOSTS=value).returncode, 0)
        mutant = code.replace("exit 1 ;;", "true ;;")
        self.assertNotEqual(mutant, code)
        self.assertEqual(self.run_source(mutant, SANDY_ALLOW_LAN_HOSTS="::/0").returncode, 0)

    def test_screenshot_directory_rejects_home_through_symlink_aliases(self):
        code = span('# Validate SANDY_SCREENSHOT_DIR.', '# D3 (2.0.0): SANDY_FEATURES_DIR')
        code = function('_sandy_firmlink_fold') + function('_sandy_same_dir') + code[code.index('\nif ['):]
        alias = self.root / 'home-alias'
        alias.symlink_to(self.home, target_is_directory=True)
        for home in (self.home, alias):
            for screenshot in (self.home, alias, Path('/')):
                with self.subTest(home=home, screenshot=screenshot):
                    run = self.run_source(code, HOME=str(home), SANDY_SCREENSHOT_DIR=str(screenshot))
                    self.assertEqual(run.returncode, 1, run.stdout + run.stderr)
                    self.assertIn('too broad', run.stderr)
            specific = alias / 'screenshots'
            specific.mkdir(exist_ok=True)
            run = self.run_source(code + '\nprintf "%s" "$SANDY_SCREENSHOT_DIR"',
                                  HOME=str(home), SANDY_SCREENSHOT_DIR=str(specific))
            self.assertEqual(run.returncode, 0, run.stderr)
            self.assertEqual(run.stdout, str(specific.resolve()))

    def test_python_version_drives_the_real_startup_install(self):
        code = span('# Auto-install Python version if .python-version exists (uv is idempotent & fast)',
                    '# Workspace .venv overlay. When SANDY_VENV_OVERLAY_ACTIVE=1, sandy has bind-')
        bindir = self.root / 'bin'
        bindir.mkdir()
        uv = bindir / 'uv'
        uv.write_text('#!/bin/sh\nprintf "%s\\n" "$*" >> "$UV_CALLS"\nexit "${UV_EXIT:-0}"\n')
        uv.chmod(0o755)
        calls = self.root / 'uv-calls'
        env = {'PATH': str(bindir) + os.pathsep + os.environ['PATH'],
               'WORKSPACE': str(self.ws), 'UV_CALLS': str(calls)}
        run = self.run_source(code, **env)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertFalse(calls.exists())
        (self.ws / '.python-version').write_text(' 3.12\n')
        run = self.run_source(code, **env)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual(calls.read_text(), 'python install 3.12\n')
        self.assertIn('Python 3.12 ready', run.stdout)
        run = self.run_source(code, UV_EXIT='1', **env)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertNotIn('ready', run.stdout)
        calls.unlink()
        (self.ws / '.python-version').write_text('\n')
        self.assertEqual(self.run_source(code, **env).returncode, 0)
        self.assertFalse(calls.exists())

    def cleanup_code(self):
        body = span("# Pre-existing-debris auto-cleanup:", "# Protected dirs: existence-gated.")
        return function("_sandy_protected_dirs") + "_sandy_is_git_repo=false" + body.split("_sandy_is_git_repo=false", 1)[1]

    TTY_OFF = ("\x1b[?1000l", "\x1b[?1002l", "\x1b[?1003l", "\x1b[?1006l", "\x1b[?2004l", "\x1b[?25h")

    def test_attach_client_restores_the_terminal_after_the_session_dies(self):
        # #493: tmux turns mouse reporting on and resets it only on a clean
        # exit. Run the real --attach dispatcher on a pty, against a docker
        # stub whose "tmux attach" turns mouse mode on and then dies the way
        # a crashed container does; the terminal must end with the modes off.
        import pty
        import select
        bin_dir = self.root / "bin"
        bin_dir.mkdir()
        stub = bin_dir / "docker"
        stub.write_text(
            '#!/bin/bash\n'
            'case "$1" in\n'
            '  ps) echo cid0493 ;;\n'
            '  exec) case "$*" in *"tmux attach"*) printf "\\033[?1000h\\033[?1006h\\033[?2004h"; exit 1 ;;'
            ' *has-session*) exit 1 ;; esac ;;\n'
            '  inspect) echo false ;;\n'
            'esac\nexit 0\n')
        stub.chmod(0o755)
        (self.home / ".sandy").mkdir(exist_ok=True)
        master, slave = pty.openpty()
        env = {**self.env, "PATH": str(bin_dir) + ":" + os.environ["PATH"], "TERM": "xterm"}
        process = subprocess.Popen(["bash", str(Path(__file__).resolve().parent.parent / "sandy"),
                                    "--attach", "--workspace", str(self.ws)],
                                   stdin=slave, stdout=slave, stderr=slave, env=env, cwd=str(self.ws))
        os.close(slave)
        output = b""
        while True:
            ready, _, _ = select.select([master], [], [], 20)
            if not ready:
                process.kill()
                self.fail("attach did not finish; output so far: " + output.decode(errors="replace"))
            try:
                chunk = os.read(master, 4096)
            except OSError:
                break
            if not chunk:
                break
            output += chunk
        process.wait(timeout=10)
        os.close(master)
        text = output.decode(errors="replace")
        self.assertIn("\x1b[?1000h", text, "the stub attach never ran: " + text[-2000:])
        tail = text.split("\x1b[?1000h", 1)[1]
        for sequence in self.TTY_OFF:
            self.assertIn(sequence, tail)

    def test_terminal_restore_writes_nothing_off_a_terminal(self):
        run = self.run_source(function("_sandy_tty_restore") + "_sandy_tty_restore\n")
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual(run.stdout, "")

    PHASE3 = ('PROJECT_DOCKERFILE="$WORK_DIR/.sandy/Dockerfile"\n', '\n# --- Platform already detected')

    def project_build(self, docker_rc, tty=False):
        # Run the real Phase 3 block with the gate approving and a docker stub
        # whose build prints the way a failing apt step does, ESC included.
        (self.ws / ".sandy").mkdir()
        (self.ws / ".sandy" / "Dockerfile").write_text("ARG BASE_IMAGE\nFROM ${BASE_IMAGE}\nRUN false\n")
        tmp = self.root / "tmp"
        tmp.mkdir()
        start, end = self.PHASE3
        code = (
            'sha256() { shasum -a 256 2>/dev/null || sha256sum; }\n'
            '_sandy_context_hash() { echo ctxhash; }\n'
            '_sandy_project_dockerfile_approved() { return 0; }\n'
            '_sandy_build_allowed() { return 0; }\n'
            '_sandy_stage_project_context() { local d; d="$(mktemp -d)"; cp "$1/Dockerfile" "$d/"; echo "$d"; }\n'
            'docker() {\n'
            '  case "$1" in\n'
            '    image) [ "$2" = inspect ] && [ "$3" = -f ] && echo sha256:parent; return 1 ;;\n'
            '    build) echo "progress=${BUILDKIT_PROGRESS:-unset}"\n'
            '           printf "#5 [2/2] RUN false\\n#5 0.4 E: \\033[31mThe repository is not signed.\\033[0m\\n"\n'
            '           echo "ERROR: failed to solve: exit code: 100" >&2; return "$DOCKER_RC" ;;\n'
            '  esac\n'
            '}\n'
            'SANDBOX_NAME=Ws-deadbeef; IMAGE_NAME=sandy-claude-code; NEEDS_BUILD=false; SKILLS_REBUILT=false\n'
            + function("_sandy_term_lines") + start + span(start, end) + '\necho "IMAGE=$IMAGE_NAME"\n')
        if not tty:
            run = self.run_source(code, TMPDIR=str(tmp), DOCKER_RC=str(docker_rc))
            return run, sorted(tmp.glob("sandy-project-build.*"))
        # stderr on a pty, the way an interactive launch sees it.
        import pty
        import select
        prefix = 'set -euo pipefail\ninfo() { :; }; warn() { echo "$*" >&2; }; error() { echo "$*" >&2; }\n'
        master, slave = pty.openpty()
        process = subprocess.Popen(["bash", "-c", prefix + code], stdin=subprocess.DEVNULL,
                                   stdout=subprocess.PIPE, stderr=slave, text=True,
                                   env={**self.env, "TMPDIR": str(tmp), "DOCKER_RC": str(docker_rc)})
        os.close(slave)
        output = b""
        while True:
            ready, _, _ = select.select([master], [], [], 20)
            if not ready:
                process.kill()
                self.fail("project build did not finish; output so far: " + output.decode(errors="replace"))
            try:
                chunk = os.read(master, 4096)
            except OSError:
                break
            if not chunk:
                break
            output += chunk
        stdout = process.communicate(timeout=10)[0]
        os.close(master)
        run = subprocess.CompletedProcess(process.args, process.returncode, stdout,
                                          output.decode(errors="replace").replace("\r\n", "\n"))
        return run, sorted(tmp.glob("sandy-project-build.*"))

    def test_failed_project_build_shows_its_output_and_keeps_the_log(self):
        run, logs = self.project_build(17)
        self.assertEqual(run.returncode, 17, run.stderr)
        # The failure tail drops SGR colour codes and keeps the text (#547).
        self.assertIn("E: The repository is not signed.", run.stderr)
        self.assertNotIn("\x1b", run.stderr)
        self.assertIn("exit code: 100", run.stderr)
        self.assertEqual(len(logs), 1, run.stderr)
        self.assertIn("Full build log: " + str(logs[0]), run.stderr)
        self.assertIn("\x1b[31m", logs[0].read_text())

    def test_project_build_on_a_terminal_shows_its_output_as_it_runs(self):
        # A long layer must not look like a hung launch: on a terminal the
        # RUN output is shown while it builds, even when the build succeeds.
        run, logs = self.project_build(0, tty=True)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertIn("IMAGE=sandy-project-ws-deadbeef", run.stdout)
        self.assertIn("progress=plain", run.stderr)
        # The live copy is one tr stage: every byte outside printable ASCII,
        # tab and newline becomes ? (#547).
        self.assertIn("E: ?[31mThe repository is not signed.?[0m", run.stderr)
        self.assertNotIn("\x1b", run.stderr)
        self.assertEqual(logs, [])

    def test_failed_project_build_on_a_terminal_keeps_the_log(self):
        run, logs = self.project_build(17, tty=True)
        self.assertEqual(run.returncode, 17, run.stderr)
        self.assertNotIn("\x1b", run.stderr)
        self.assertEqual(len(logs), 1, run.stderr)
        self.assertIn("Full build log: " + str(logs[0]), run.stderr)
        self.assertIn("\x1b[31m", logs[0].read_text())
        self.assertIn("exit code: 100", logs[0].read_text())

    def test_successful_project_build_removes_its_log(self):
        run, logs = self.project_build(0)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertIn("IMAGE=sandy-project-ws-deadbeef", run.stdout)
        self.assertNotIn("E: ", run.stderr + run.stdout)
        self.assertEqual(logs, [])
        self.assertTrue((self.sb / ".project_build_hash").is_file())

    def proxy_locks(self):
        # #498 fixtures: a launch in progress (live holder), one that has made
        # its lock but not written its pid yet, a reboot leftover (dead
        # holder), and a proxy with no lock at all.
        locks = self.home / ".sandy" / "sandboxes"
        dead = subprocess.Popen(["true"]); dead.wait()
        for name, pid in (("live", str(os.getpid())), ("unwritten", None), ("dead", str(dead.pid))):
            (locks / ("." + name + ".lock")).mkdir(parents=True)
            if pid is not None:
                (locks / ("." + name + ".lock") / "pid").write_text(pid + "\n")
        return ("live", "unwritten", "dead", "nolock")

    def test_stranded_proxy_reaper_spares_a_launch_in_progress(self):
        names = self.proxy_locks()
        rows = "".join("sandy-proxy-%s|sandy-proxy:latest\\n" % n for n in names)
        code = (function("_sandy_lock_state") + function("_sandy_sandbox_lock_held")
                + function("_sandy_reap_stranded_proxies")
                + 'docker() {\n'
                  '  case "$1 $2" in\n'
                  '    "ps -a") case "$*" in *"name=^/sandy-proxy-"*) printf "' + rows + '" ;; esac ;;\n'
                  '    "rm -f") echo "RM $3" >> "$RM_LOG" ;;\n'
                  '  esac\n'
                  '  return 0\n'
                  '}\n'
                  '_sandy_reap_stranded_proxies\n')
        rm_log = self.root / "removed"
        rm_log.touch()
        run = self.run_source(code, RM_LOG=str(rm_log))
        self.assertEqual(run.returncode, 0, run.stderr)
        removed = sorted(line[3:] for line in rm_log.read_text().splitlines())
        self.assertEqual(removed, ["sandy-proxy-dead", "sandy-proxy-nolock"], run.stdout + run.stderr)

    def test_gc_spares_the_proxy_of_a_launch_in_progress(self):
        names = self.proxy_locks()
        rows = "".join("id%d|sandy-proxy-%s|running||sandy-proxy:latest\\n" % (i, n) for i, n in enumerate(names))
        code = (function("_sandy_lock_state") + function("_sandy_sandbox_lock_held")
                + function("_sandy_dead_owner_containers_list")
                + 'docker() { [ "$1 $2" = "ps -a" ] && printf "' + rows + '"; return 0; }\n'
                  '_sandy_dead_owner_containers_list reap\n')
        run = self.run_source(code)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual(sorted(run.stdout.split()), ["sandy-proxy-dead", "sandy-proxy-nolock"], run.stdout + run.stderr)

    PRE_RUN = ('# #498: the proxy must still exist.', '\n_run_rc=0\ndocker run "${RUN_FLAGS[@]}"')

    def pre_run_check(self, proxy_exists):
        start, end = self.PRE_RUN
        log = self.root / "daemon.log"
        code = (function("_sandy_daemon_fatal")
                + 'docker() { [ "$1" = inspect ] && [ "$PROXY_EXISTS" = 1 ]; }\n'
                  'PROXY_CONTAINER=sandy-proxy-ws-deadbeef\n'
                + start + span(start, end) + '\necho LAUNCHED\n')
        return self.run_source(code, PROXY_EXISTS="1" if proxy_exists else "0",
                               SANDY_DAEMON_LOG=str(log)), Path(str(log) + ".fatal")

    def test_launch_refuses_an_agent_whose_proxy_was_removed(self):
        run, fatal = self.pre_run_check(False)
        self.assertEqual(run.returncode, 1, run.stderr)
        self.assertNotIn("LAUNCHED", run.stdout)
        self.assertIn("sandy-proxy-ws-deadbeef was removed before the agent started", run.stderr)
        self.assertTrue(fatal.exists(), "a --start client would wait out its timeout")
        run, fatal = self.pre_run_check(True)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertIn("LAUNCHED", run.stdout)

    def test_stop_returns_only_after_the_supervisor_exits(self):
        # #498: a supervisor whose cleanup removes the agent first and then
        # keeps tearing down. --stop must not report the session stopped
        # while that teardown (proxy, networks, the workspace lock) runs.
        bin_dir = self.root / "bin"
        bin_dir.mkdir()
        agent, exited = self.root / "agent-present", self.root / "supervisor-exited"
        agent.touch()
        # Its command line is a real supervisor's (`sandy --start --workspace
        # WS`): --stop signals only a pid that _sandy_supervisor_alive
        # recognises, never whatever process now holds the label's pid.
        supervisor = subprocess.Popen(
            ["bash", "-c", 'trap \'rm -f "$AGENT_FILE"; sleep 2; touch "$EXITED_FILE"; exit 0\' TERM; while :; do sleep 0.1; done',
             "sandy", "--start", "--workspace", str(self.ws.resolve())],
            env={**os.environ, "AGENT_FILE": str(agent), "EXITED_FILE": str(exited)})
        self.addCleanup(lambda: supervisor.poll() is None and supervisor.kill())
        # A real supervisor is disowned, so init reaps it; reap this one the
        # same way, or kill -0 keeps seeing a zombie.
        import threading
        threading.Thread(target=supervisor.wait, daemon=True).start()
        stub = bin_dir / "docker"
        stub.write_text('#!/bin/bash\n'
                        'case "$1" in\n'
                        '  ps) [ -f "$AGENT_MARK" ] && echo cid498 ;;\n'
                        '  inspect) case "$*" in *daemon_pid*) echo "$SUP_PID" ;; *) echo ws-deadbeef ;; esac ;;\n'
                        'esac\nexit 0\n')
        stub.chmod(0o755)
        (self.home / ".sandy").mkdir(exist_ok=True)
        env = {**self.env, "PATH": str(bin_dir) + ":" + os.environ["PATH"],
               "AGENT_MARK": str(agent), "SUP_PID": str(supervisor.pid)}
        run = subprocess.run(["bash", str(ROOT / "sandy"), "--stop", "--workspace", str(self.ws)],
                             env=env, cwd=str(self.ws), stdin=subprocess.DEVNULL,
                             capture_output=True, text=True, timeout=30)
        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
        self.assertFalse(agent.exists(), "the stub supervisor never received TERM: " + run.stderr)
        self.assertTrue(exited.exists(), "--stop returned while the supervisor was still tearing down")
        self.assertNotIn("still finishing its teardown", run.stderr)

    def test_cleanup_non_git_empty_and_populated_directories(self):
        code = self.cleanup_code()
        (self.ws / ".vscode").mkdir()
        (self.ws / ".idea").mkdir()
        (self.ws / ".idea/keep").write_text("keep")
        (self.ws / "unrelated").mkdir()
        run = self.run_source(code)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertFalse((self.ws / ".vscode").exists())
        self.assertEqual((self.ws / ".idea/keep").read_text(), "keep")
        self.assertTrue((self.ws / "unrelated").is_dir())
        # Mutation proves that the assertion above depends on the real rmdir.
        (self.ws / ".vscode").mkdir()
        mutant = code.replace('if rmdir "$_p"', 'if false "$_p"')
        self.assertNotEqual(mutant, code)
        self.run_source(mutant)
        self.assertTrue((self.ws / ".vscode").exists())

    def test_cleanup_git_preserves_tracked_and_hidden_content(self):
        subprocess.run(["git", "init", "-q", str(self.ws)], check=True)
        (self.ws / ".vscode").mkdir()
        (self.ws / ".vscode/tracked").write_text("tracked")
        subprocess.run(["git", "-C", str(self.ws), "add", ".vscode/tracked"], check=True)
        (self.ws / ".idea").mkdir()
        (self.ws / ".idea/.hidden").write_text("keep")
        (self.ws / ".devcontainer").mkdir()
        # Tracked in the index, but its only file was deleted from the working
        # tree: the directory is empty, so only the git ls-files gate keeps it.
        (self.ws / ".circleci").mkdir()
        (self.ws / ".circleci/config.yml").write_text("tracked")
        subprocess.run(["git", "-C", str(self.ws), "add", ".circleci/config.yml"], check=True)
        (self.ws / ".circleci/config.yml").unlink()
        run = self.run_source(self.cleanup_code())
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertTrue((self.ws / ".circleci").is_dir(), "an empty but git-tracked directory was removed")
        self.assertTrue((self.ws / ".vscode/tracked").exists())
        self.assertTrue((self.ws / ".idea/.hidden").exists())
        self.assertFalse((self.ws / ".devcontainer").exists())

    def test_cleanup_each_layer_alone_keeps_a_populated_directory(self):
        # The empty check and rmdir are two layers: with the other one taken
        # out of the extracted code, either must still keep a populated
        # protected directory, and a populated parent of an emptied one.
        code = self.cleanup_code()
        gate, parent_gate = '[ -z "$(ls -A "$_p" 2>/dev/null)" ] || continue', ' && [ -z "$(ls -A "$_pp" 2>/dev/null)" ]'
        # Each variant below removes a layer by its exact text. If a rewording
        # leaves that text absent, the variant is the unchanged code and the
        # test would pass while testing one layer twice, so say so instead.
        for anchor in (gate, parent_gate, 'rmdir "$_p"', 'rmdir "$_pp"'):
            self.assertIn(anchor, code, "the cleanup loop no longer contains this text; update the variants")
        only_rmdir = code.replace(gate, ':').replace(parent_gate, '')
        only_gate = code.replace('rmdir "$_p"', 'rm -rf "$_p"').replace('rmdir "$_pp"', 'rm -rf "$_pp"')
        for name, variant in (("rmdir alone", only_rmdir), ("empty check alone", only_gate)):
            with self.subTest(name):
                for d in (".idea", ".github"):
                    shutil.rmtree(self.ws / d, ignore_errors=True)
                (self.ws / ".idea").mkdir()
                (self.ws / ".idea/keep").write_text("keep")
                (self.ws / ".github/workflows").mkdir(parents=True)
                (self.ws / ".github/keep").write_text("keep")
                run = self.run_source(variant)
                self.assertEqual(run.returncode, 0, run.stderr)
                self.assertTrue((self.ws / ".idea/keep").exists(), name + " removed a populated directory")
                self.assertTrue((self.ws / ".github/keep").exists(), name + " removed a populated parent")
                self.assertFalse((self.ws / ".github/workflows").exists(), name + " kept an empty directory")

    def test_symlinks_use_the_production_resolver(self):
        names = ("_sandy_protected_files", "_sandy_protected_git_files", "_sandy_protected_dirs",
                 "_sandy_is_protected_rel") + self.SCAN + ("_sandy_resolve_symlinks",)
        code = "".join(function(name) for name in names)
        code += '\n_sandy_resolve_symlinks\nprintf "%s\\n" "${SYMLINK_HOST_PATHS[@]+"${SYMLINK_HOST_PATHS[@]}"}"\n'
        (self.home / "outside").mkdir()
        (self.ws / "internal").mkdir()
        (self.ws / "safe").symlink_to(self.ws / "internal")
        run = self.run_source(code)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertNotIn(str(self.ws / "internal"), run.stdout)
        (self.ws / "escape").symlink_to(self.home / "outside")
        run = self.run_source(code)
        self.assertEqual(run.returncode, 1)
        self.assertIn("Dangerous symlinks need interactive approval", run.stderr)
        self.assertIn(str(self.home / "outside"), run.stderr)
        (self.sb / ".sandy-approved-symlinks.list").write_text("escape -> " + str(self.home / "outside") + "\n")
        run = self.run_source(code)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertIn(str(self.home / "outside"), run.stdout)

    # The scan helpers _sandy_resolve_symlinks calls (optimization pass B2).
    SCAN = ("_sandy_firmlink_fold", "_sandy_same_dir", "_sandy_symlink_recorded", "_sandy_symlink_classify", "_sandy_fnmatch_escape", "_sandy_dir_has_entry", "_sandy_symlink_skip_parse", "_sandy_symlink_copied", "_sandy_symlink_is_copied_rel",
            "_sandy_symlink_inside", "_sandy_symlink_resolve", "_sandy_gitdir_rel", "_sandy_gitdir_host", "_sandy_submodule_gitdirs", "_sandy_symlink_byname_rels",
            "_sandy_symlink_canon", "_sandy_symlink_target_judged", "_sandy_symlink_walk",
            "_sandy_symlink_protected_sweep", "_sandy_symlink_is_internal_entry", "_sandy_symlink_any_internal",
            "_sandy_symlink_internal_sweep", "_sandy_symlink_scan", "_sandy_ws_physical",
            "_sandy_symlink_is_byname_rel", "_sandy_symlink_is_byname_mount_rel", "_sandy_worktree_admin_dirs", "_sandy_is_gitdir")
    RESOLVER = ("_sandy_protected_files", "_sandy_protected_git_files", "_sandy_protected_dirs",
                "_sandy_is_protected_rel") + SCAN + ("_sandy_resolve_symlinks",)

    def counted_resolver(self):
        # Each list generator appends its name to $COUNT_FILE, then runs the
        # production body, so the test sees how often the scan read the lists.
        code = "".join(function(name) for name in self.RESOLVER)
        for name in self.RESOLVER[:3]:
            code += ('eval "_orig' + name + '() $(declare -f ' + name + ' | tail -n +2)"\n'
                     + name + '() { echo ' + name + ' >> "$COUNT_FILE"; _orig' + name + '; }\n')
        return code

    def test_symlink_scan_reads_the_protected_lists_once(self):
        # macOS bash 3.2 kept three descriptors open per protected-path check
        # until the scan ended, so ~80 links outside $HOME exhausted the
        # 256-fd default. CI's bash 5 cannot show the leak; what it CAN show
        # is the property the fix rests on: the lists are read once per scan,
        # not once per link, and every link is still classified.
        outside = self.root / "outside"
        outside.mkdir()
        for i in range(300):
            (outside / f"t{i}").write_text("x")
            (self.ws / f"l{i}").symlink_to(outside / f"t{i}")
        (outside / "npmrc").write_text("x")
        (self.ws / ".npmrc").symlink_to(outside / "npmrc")
        (self.sb / ".sandy-approved-symlinks.list").write_text(".npmrc -> " + str(outside / "npmrc") + "\n")
        count = self.root / "count"
        code = self.counted_resolver() + '\n_sandy_resolve_symlinks\nprintf "%s\\n" "${DANGEROUS_SYMLINKS[@]}"\n'
        run = self.run_source(code, COUNT_FILE=str(count))
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual(run.stdout.splitlines(), [".npmrc -> " + str(outside / "npmrc")])
        self.assertEqual(sorted(count.read_text().split()), sorted(self.RESOLVER[:3]))

    def test_symlink_scan_rereads_the_protected_lists_each_scan(self):
        # .github/workflows is protected only while SANDY_ALLOW_WORKFLOW_EDIT
        # is off, so a list cached by one scan must not answer for the next.
        outside = self.root / "outside"
        outside.mkdir()
        (self.ws / ".github").mkdir()
        (self.ws / ".github/workflows").symlink_to(outside)
        code = (self.counted_resolver() + '\nSANDY_ALLOW_WORKFLOW_EDIT=1 _sandy_resolve_symlinks\n'
                + 'echo first-scan-ok\nSANDY_ALLOW_WORKFLOW_EDIT=0\n_sandy_resolve_symlinks\n')
        run = self.run_source(code, COUNT_FILE=str(self.root / "count"))
        self.assertIn("first-scan-ok", run.stdout)
        self.assertEqual(run.returncode, 1, run.stderr)
        self.assertIn(".github/workflows -> " + str(outside), run.stderr)

    def settings_code(self):
        staging = span('_sandy_launch_id=""   # minted once per launch, right after the sandbox dir exists\n',
                       '\njson_merge() {')
        seed = 'if _sandy_agent_has claude; then\n    SEED_SETTINGS="$SANDBOX_DIR/claude/settings.json"' + span(
            'if _sandy_agent_has claude; then\n    SEED_SETTINGS="$SANDBOX_DIR/claude/settings.json"',
            'fi  # end Claude settings seeding') + 'fi\n'
        return (staging + '\n_sandy_launch_id=T1\n_sandy_agent_has() { return 0; }\n'
                + seed + '\n_sandy_launch_apply_staged "$SANDBOX_DIR"\n')

    def test_current_project_path_preserves_unrelated_history(self):
        code = '_sandy_has_claude() { return 0; }\n' + span(
            '# Ensure project-level config dirs exist (Claude only — Gemini uses .gemini/)',
            '# Plugin marketplace configuration is merged into settings.json host-side at')
        workspace = self.ws / 'project.with_under score'
        workspace.mkdir()
        old = self.home / '.claude/projects/old-project/history.jsonl'
        old.parent.mkdir(parents=True)
        old.write_text('history\n')
        run = self.run_source(code, WORKSPACE=str(workspace))
        self.assertEqual(run.returncode, 0, run.stderr)
        normalized = re.sub('[^a-zA-Z0-9]', '-', str(workspace))
        self.assertTrue((self.home / '.claude/projects' / normalized).is_dir())
        self.assertTrue((workspace / '.claude').is_dir())
        self.assertEqual(old.read_text(), 'history\n')

    def test_multi_agent_headless_dispatches_to_first_agent(self):
        block = span('# --- Multi-agent launch (2-4 panes) ---',
                     '    _agent_names="$(IFS=\' + \'; echo "${_SANDY_AGENTS[*]}")"')
        prefix = ('_sandy_is_headless=true\nsandy_log() { :; }\n'
                  '_sandy_build_agent_cmd() { printf "printf ROUTED:%s" "$1"; }\n')
        for agents in ('claude codex', 'gemini claude codex', 'codex gemini opencode grok'):
            code = prefix + '_SANDY_AGENTS=(' + agents + ')\n' + block
            run = self.run_source(code)
            self.assertEqual(run.returncode, 0, run.stderr)
            self.assertEqual(run.stdout, 'ROUTED:' + agents.split()[0])
            mutant = code.replace('_SANDY_AGENTS[0]', '_SANDY_AGENTS[1]')
            self.assertNotEqual(self.run_source(mutant).stdout, run.stdout)

    def test_real_settings_seed_preserves_plugins_and_manages_skip_keys_on_both_parsers(self):
        for parser in ("node", "jq"):
            with self.subTest(parser=parser):
                if not shutil.which(parser):
                    self.skipTest("requires " + parser)
                # Use an explicit tool directory to force each production branch.
                bindir = self.root / ("bin-" + parser)
                bindir.mkdir()
                for tool in ("bash", parser, "cat", "rm", "mv", "mktemp", "cmp", "diff", "readlink"):
                    executable = shutil.which(tool)
                    if executable:
                        (bindir / tool).symlink_to(executable)
                host = self.home / ".claude/settings.json"
                target = self.sb / "claude/settings.json"
                target.unlink(missing_ok=True)
                host.write_text(json.dumps({"flavor": "A", "skipAutoPermissionPrompt": False}))
                code = self.settings_code()
                run = self.run_source(code, PATH=str(bindir))
                self.assertEqual(run.returncode, 0, run.stderr)
                first = json.loads(target.read_text())
                self.assertEqual(first["flavor"], "A")
                # #505: a host false is overridden while SANDY_SKIP_PERMISSIONS is on.
                self.assertIs(first["skipAutoPermissionPrompt"], True)
                first["enabledPlugins"] = {"fixture-plugin": True}
                target.write_text(json.dumps(first))
                host.write_text(json.dumps({"flavor": "B"}))
                run = self.run_source(code, PATH=str(bindir), SANDBOX_IS_NEW="false")
                self.assertEqual(run.returncode, 0, run.stderr)
                second = json.loads(target.read_text())
                self.assertEqual(second["flavor"], "B")
                self.assertTrue(second["enabledPlugins"]["fixture-plugin"])
                self.assertIs(second["skipAutoPermissionPrompt"], True)
                # With SANDY_SKIP_PERMISSIONS=false the keys are only-if-absent again,
                # so a host false is kept.
                host.write_text(json.dumps({"flavor": "C", "skipAutoPermissionPrompt": False}))
                run = self.run_source(code, PATH=str(bindir), SANDBOX_IS_NEW="false", SANDY_SKIP_PERMISSIONS="false")
                self.assertEqual(run.returncode, 0, run.stderr)
                third = json.loads(target.read_text())
                self.assertEqual(third["flavor"], "C")
                self.assertIs(third["skipAutoPermissionPrompt"], False)


if __name__ == "__main__":
    unittest.main()

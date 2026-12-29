"""What behaves differently on Windows. Everything that does not need Windows itself runs on every system."""
import ast
import contextlib
import importlib.machinery
import importlib.util
import io
import json
import os
import re
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import xml.etree.ElementTree as ET
from datetime import datetime
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "ccauth"


def load(name, path):
    loader = importlib.machinery.SourceFileLoader(name, str(path))
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader(name, loader))
    loader.exec_module(module)
    return module


cli = load("ccauth_cli_windows", CLI)
try:
    gui = load("ccauth_gui_windows", ROOT / "windows" / "ccauth_gui.py")
except ImportError:   # a Python without Tk
    gui = None

NPM_SHIM = r'''@ECHO off
GOTO start
:find_dp0
SET dp0=%~dp0
EXIT /b
:start
SETLOCAL
CALL :find_dp0

IF EXIST "%dp0%\node.exe" (
  SET "_prog=%dp0%\node.exe"
) ELSE (
  SET "_prog=node"
  SET PATHEXT=%PATHEXT:;.JS;=;%
)

endLocal & goto #_undefined_# 2>NUL || title %COMSPEC% & "%_prog%"  "%dp0%\node_modules\@openai\codex\bin\codex.js" %*
'''


class WindowsTests(unittest.TestCase):
    def setUp(self):
        stack = contextlib.ExitStack()
        self.addCleanup(stack.close)
        self.home = Path(stack.enter_context(tempfile.TemporaryDirectory()))
        self.store = self.home / ".ccauth"
        stack.enter_context(patch.multiple(cli, HOME=str(self.home), STORE=str(self.store), LANG="zh"))

    def test_every_text_file_names_its_encoding(self):
        """Without one, Python on a Chinese Windows reads UTF-8 files as GBK."""
        missing = []
        for path in (CLI, ROOT / "windows" / "ccauth_gui.py"):
            for node in ast.walk(ast.parse(path.read_text(encoding="utf-8"))):
                if not isinstance(node, ast.Call):
                    continue
                f = node.func
                name = f.id if isinstance(f, ast.Name) else f.attr if isinstance(f, ast.Attribute) else ""
                owner = f.value.id if isinstance(f, ast.Attribute) and isinstance(f.value, ast.Name) else ""
                if not ((name == "open" and isinstance(f, ast.Name)) or (owner, name) == ("os", "fdopen")
                        or name in ("read_text", "write_text")):
                    continue
                mode = next((a.value for a in node.args[1:2] if isinstance(a, ast.Constant)), "r")
                if "b" not in str(mode) and not any(k.arg == "encoding" for k in node.keywords):
                    missing.append(f"{path.name}:{node.lineno}")
        self.assertEqual(missing, [])

    def test_a_byte_order_mark_is_no_part_of_a_file(self):
        self.store.mkdir()
        path = self.store / "x.json"
        path.write_text(json.dumps({"reason": "请求超时"}, ensure_ascii=False), encoding="utf-8-sig")
        self.assertEqual(cli._read_json(str(path)), {"reason": "请求超时"})
        self.assertTrue(cli._read_text(str(path)).startswith("{"))

    def test_a_file_can_be_replaced_while_others_read_it(self):
        self.store.mkdir()
        path = str(self.store / "state.json")
        cli._write_private(path, json.dumps({"n": -1}))
        stop, lost = threading.Event(), []

        def reader():
            while not stop.is_set():
                if cli._read_json(path) is None:
                    lost.append(1)
                time.sleep(0.002)

        threads = [threading.Thread(target=reader) for _ in range(3)]
        for t in threads:
            t.start()
        try:
            for n in range(200):
                cli._write_private(path, json.dumps({"n": n, "text": "中" * 2000}, ensure_ascii=False))
        finally:
            stop.set()
            for t in threads:
                t.join()
        self.assertEqual((cli._read_json(path)["n"], lost), (199, []))

    def test_a_file_that_is_not_utf8_reads_as_missing(self):
        self.store.mkdir()
        path = self.store / "state.json"
        path.write_bytes('{"name": "中文"}'.encode("gbk"))
        self.assertEqual(cli._read_json(str(path), {}), {})
        path.write_bytes(b'\xef\xbb\xbf{"n": 1}')
        self.assertEqual(cli._read_json(str(path)), {"n": 1})

    def test_settings_that_cannot_be_read_are_left_alone(self):
        path = Path(cli.agy_cli_settings())
        path.parent.mkdir(parents=True)
        for text, after in (('{"theme": "暗", // mine\n}', None), ('{"theme": "暗"}', {"theme": "暗", "modelProvider": "gemini"}),
                            ("", {"modelProvider": "gemini"})):
            path.write_text(text, encoding="utf-8")
            cli.agy_cli_model_provider(True)
            now = path.read_text(encoding="utf-8")
            self.assertEqual(now if after is None else json.loads(now), text if after is None else after)

    def test_toml_paths_survive_a_round_trip(self):
        for value in (r"C:\Users\new user\.ccauth\codex\model-catalog.json", r"\\server\share", 'a "quoted" word'):
            lines = cli._toml_set([], None, "model_catalog_json", value)
            self.assertEqual(cli._toml_get(lines, None, "model_catalog_json"), value)
        self.assertEqual(cli._toml_get([r"notify = 'C:\tools\x.exe'"], None, "notify"), r"C:\tools\x.exe")

    def test_turning_the_routing_off_removes_our_catalog_from_the_config(self):
        config = self.home / ".codex" / "config.toml"
        config.parent.mkdir()
        config.write_text('model = "gpt-5"\n', encoding="utf-8")
        with patch.object(cli, "codex_catalog_path", return_value=r"C:\Users\u\.ccauth\codex\model-catalog.json"), \
                patch.object(cli, "codex_write_catalog", return_value=r"C:\Users\u\.ccauth\codex\model-catalog.json"), \
                patch.dict(os.environ, {"CCAUTH_CODEX_CONFIG": str(config)}):
            cli.codex_state_save({"enabled": True, "main": "gpt-6.1-sol", "subagent": "follow"})
            cli.codex_sync(quiet=True, force=True)
            self.assertIn("model-catalog.json", config.read_text(encoding="utf-8"))
            self.assertFalse(cli.codex_sync(quiet=True))
            cli.codex_restore()
        self.assertNotIn("model_catalog_json", config.read_text(encoding="utf-8"))

    def test_a_config_saved_by_notepad_gets_no_second_model(self):
        config = self.home / ".codex" / "config.toml"
        config.parent.mkdir()
        config.write_bytes(b'\xef\xbb\xbfmodel = "gpt-5"\r\nmodel_provider = "custom"\r\n')
        with patch.dict(os.environ, {"CCAUTH_CODEX_CONFIG": str(config)}):
            cli.codex_state_save({"enabled": True, "main": "gpt-6.1-sol", "subagent": "follow"})
            cli.codex_sync(quiet=True, force=True)
        text = config.read_text(encoding="utf-8")
        self.assertEqual(re.findall(r"(?m)^\ufeff?model = (.*)$", text), ['"gpt-6.1-sol"'], text)

    def test_a_port_of_another_program(self):
        import socket
        with socket.socket() as other:
            other.bind(("127.0.0.1", 0))
            other.listen()
            port, said, asked = other.getsockname()[1], [], []
            with patch.object(cli, "IS_MAC", False), patch.object(cli.time, "sleep", asked.append), \
                    self.assertRaises(SystemExit):
                cli._listen(port, None, said.append)
            self.assertEqual((said, len(asked)), ([f"port {port} is used by another program"], 19))

            def free(seconds):
                if seconds >= 30:
                    other.close()
            with patch.object(cli, "IS_MAC", True), patch.object(cli.time, "sleep", free):
                server = cli._listen(port, None, said.append)
            server.server_close()
            self.assertEqual((server.server_address[1], len(said)), (port, 2))

    def test_the_author_is_told_when_the_router_cannot_start(self):
        import socket
        with socket.socket() as other:
            other.bind(("127.0.0.1", 0))
            other.listen()
            port, out = other.getsockname()[1], io.StringIO()
            ticks = iter(range(0, 1000, 20))
            with patch.object(cli, "CODEX_PORT", port), patch.object(cli, "codex_router_alive", return_value=False), \
                    patch.object(cli.time, "monotonic", lambda: next(ticks)), contextlib.redirect_stdout(out):
                cli.codex_wait_router()
        self.assertIn(str(port), out.getvalue())

    def test_npm_commands_are_started_without_cmd_exe(self):
        shim = self.home / "codex.cmd"
        shim.write_text(NPM_SHIM, encoding="utf-8")
        script = "node_modules/@openai/codex/bin/codex.js"

        def norm(p):
            return p.replace("\\", "/")

        with patch.multiple(cli, IS_WIN=True), \
                patch.object(cli.os.path, "normpath", side_effect=norm), \
                patch.object(cli.shutil, "which", return_value="node.exe"):
            self.assertEqual(cli.program_command(str(shim)), [str(shim)])   # the script is missing
            (self.home / script).parent.mkdir(parents=True)
            (self.home / script).write_text("", encoding="utf-8")
            self.assertEqual(cli.program_command(str(shim)), ["node.exe", norm(os.path.join(str(self.home), script))])
        self.assertEqual(cli.program_command("/usr/bin/codex"), ["/usr/bin/codex"])

    def test_the_daily_task_runs_on_battery_and_catches_up(self):
        program = r"C:\工具 & more\ccauth-gui.exe"
        with patch.object(cli, "windows_quiet_command", side_effect=lambda a: [program, "--background", *a]):
            xml = cli.windows_checkin_task(datetime(2026, 12, 30, 9, 30))
        root = ET.fromstring(xml.split("\n", 1)[1])
        texts = {e.tag.split("}")[1]: e.text for e in root.iter()}
        starts = [e.text for e in root.iter() if e.tag.endswith("StartBoundary")]
        # Never in the past: Windows would run the task at once.
        self.assertEqual(starts, ["2026-12-31T00:10:00", "2026-12-30T12:10:00"])
        self.assertEqual((texts["Command"], texts["Arguments"]), (program, "--background daily"))
        self.assertEqual((texts["DisallowStartIfOnBatteries"], texts["StopIfGoingOnBatteries"],
                          texts["StartWhenAvailable"]), ("false", "false", "true"))

    def test_background_programs_open_no_console(self):
        folder = self.home / "app"
        folder.mkdir()
        exe = str(folder / "ccauth.exe")
        with patch.object(cli.sys, "frozen", True, create=True), patch.object(cli.sys, "executable", exe):
            self.assertEqual(cli.windows_quiet_command(["daily"]), [exe, "daily"])
            (folder / "ccauth-gui.exe").write_bytes(b"")
            self.assertEqual(cli.windows_quiet_command(["daily"]),
                             [str(folder / "ccauth-gui.exe"), "--background", "daily"])

    def test_the_packaged_program_is_not_used_as_python(self):
        python = sys.executable
        with patch.object(cli.sys, "frozen", True, create=True), patch.object(cli.sys, "executable", "ccauth.exe"), \
                patch.object(cli.shutil, "which", side_effect=lambda n: python if n == "python" else None):
            self.assertTrue(os.path.samefile(cli.find_python(), python))
        with patch.object(cli.sys, "frozen", True, create=True), patch.object(cli.shutil, "which", return_value=None):
            self.assertIsNone(cli.find_python())
            with contextlib.redirect_stderr(io.StringIO()), self.assertRaisesRegex(RuntimeError, "Python 3"):
                cli.agy_browser_python()

    def test_lines_of_a_pipe_are_waited_for_only_briefly(self):
        source = "import sys,time; print('one', flush=True); time.sleep(1.5); print('two', flush=True)"
        for windows in (True,) if os.name == "nt" else (False, True):
            with patch.object(cli, "IS_WIN", windows), \
                    subprocess.Popen([sys.executable, "-c", source], stdout=subprocess.PIPE) as p:
                next_line = cli._pipe_lines(p.stdout)
                got = [next_line(20), next_line(0.1), next_line(20), next_line(20)]
            self.assertEqual([x if x is None else x.strip() for x in got], [b"one", None, b"two", b""])

    def test_the_system_proxy_is_read(self):
        env = {k: v for k, v in os.environ.items() if k.lower() != "https_proxy"}
        for found, want in (({"https": "https://127.0.0.1:7890"}, "http://127.0.0.1:7890"),
                            ({"https": "http://127.0.0.1:7890"}, "http://127.0.0.1:7890"),
                            ({"socks": "socks://127.0.0.1:7891"}, ""), ({}, "")):
            with patch.multiple(cli, IS_WIN=True, IS_MAC=False), patch.dict(os.environ, env, clear=True), \
                    patch.object(cli.urllib.request, "getproxies_registry", return_value=found, create=True):
                self.assertEqual(cli.system_https_proxy(), want)

    @unittest.skipIf(gui is None, "needs Tk")
    def test_the_window_passes_a_password_on(self):
        env = {"USERPROFILE": str(self.home), "HOME": str(self.home), "CCAUTH_HOME": str(self.store)}
        with patch.dict(os.environ, env):
            code, text = gui.run_cli(["station", "save", "demo", "--url", "https://relay.example.invalid",
                                      "--user", "张三"], stdin_text="密码 p@ss")
            self.assertEqual(code, 0, text)
            code, text = gui.run_cli(["station", "secret", "demo"])
        self.assertEqual((json.loads(text)["username"], json.loads(text)["password"]), ("张三", "密码 p@ss"))

    @unittest.skipIf(gui is None, "needs Tk")
    def test_background_commands_write_the_log(self):
        with patch.dict(os.environ, {"CCAUTH_HOME": str(self.store)}):
            self.assertEqual(gui.background(["version"]), 0)
        self.assertIn(cli.VERSION, (self.store / "agy" / "checkin.log").read_text(encoding="utf-8"))

    def test_versions_agree(self):
        plist = (ROOT / "mac" / "Info.plist").read_text(encoding="utf-8")
        self.assertEqual(re.search(r"ShortVersionString</key><string>([^<]+)", plist).group(1), cli.VERSION)

    @unittest.skipUnless(os.name == "nt", "Windows only")
    def test_a_closed_port_is_reported_quickly(self):
        started = time.monotonic()
        with patch.multiple(cli, CODEX_PORT=1, AGY_PORT=1):
            self.assertFalse(cli.codex_router_alive() or cli.agy_bridge_alive())
        self.assertLess(time.monotonic() - started, 1.5)

    @unittest.skipUnless(os.name == "nt", "Windows only")
    def test_login_start_needs_no_administrator(self):
        import winreg
        name = "ccauth-test-" + str(os.getpid())

        def value():
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, cli.WIN_RUN_KEY) as k:
                return winreg.QueryValueEx(k, name)[0]

        cli.windows_login_start(name, ["codex", "router"])
        self.assertIn("codex router", value())
        cli.windows_login_start(name, None)
        self.assertRaises(OSError, value)
        cli.windows_login_start(name, None)

    @unittest.skipUnless(os.name == "nt", "Windows only")
    def test_listeners_of_a_port(self):
        import socket
        with socket.create_server(("127.0.0.1", 0)) as s:
            self.assertEqual(cli.windows_listeners(s.getsockname()[1]), [str(os.getpid())])


if __name__ == "__main__":
    unittest.main()

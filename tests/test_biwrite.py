import contextlib
import importlib.machinery
import importlib.util
import io
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

CLI = Path(__file__).resolve().parents[1] / "ccauth"
loader = importlib.machinery.SourceFileLoader("ccauth_cli_biwrite", str(CLI))
cli = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
loader.exec_module(cli)
KEY = "fixture-secret-never-printed"


class BiwriteTests(unittest.TestCase):
    def setUp(self):
        stack = contextlib.ExitStack()
        self.addCleanup(stack.close)
        self.home = Path(stack.enter_context(tempfile.TemporaryDirectory()))
        self.store = self.home / ".ccauth"
        stack.enter_context(patch.multiple(cli, HOME=str(self.home), STORE=str(self.store), LANG="zh"))

    def station(self, name, key=KEY):
        dest = self.store / "agy" / "sites" / (name + ".json")
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(json.dumps({"url": "https://api.example.com", "key": key, "mode": "newapi",
                                    "username": "someone", "password": "hidden-password"}))

    def results(self, *rows):
        (self.store / "probe.json").write_text(json.dumps({"results": list(rows)}), encoding="utf-8")

    def run_cli(self, *args):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            cli.cmd_biwrite(list(args))
        self.assertNotIn(KEY, out.getvalue())
        self.assertNotIn("hidden-password", out.getvalue())
        return out.getvalue()

    def test_each_status(self):
        for n in ("main", "lab", "backup", "spare", "new"):
            self.station(n)
        self.station("nokey", key="")
        self.results(
            {"site": "main", "model": "m1", "available": True, "endpoint": "/v1/responses"},
            {"site": "main", "model": "m2", "available": False, "reason": "x"},
            {"site": "lab", "model": "m1", "available": True, "endpoint": "/v1/responses", "client": "codex"},
            {"site": "backup", "model": "m1", "available": False, "reason": "仅允许官方 Codex 客户端"},
            {"site": "spare", "model": "m1", "available": False, "reason": "额度不足"})
        d = json.loads(self.run_cli("--json"))
        self.assertEqual(d["version"], 1)
        self.assertEqual({s["name"]: s["status"] for s in d["stations"]},
                         {"main": "candidate", "lab": "codex_only", "backup": "codex_only",
                          "spare": "unavailable", "new": "untested"})
        main = next(s for s in d["stations"] if s["name"] == "main")
        self.assertEqual(main["models"], [{"model": "m1", "endpoint": "/v1/responses"}])

    def test_text_output_and_empty_store(self):
        self.assertIn("没有已保存", self.run_cli())
        self.station("main")
        self.assertIn("尚未检测", self.run_cli())

    def test_unknown_argument_is_refused(self):
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            cli.cmd_biwrite(["--delete"])

    def test_open_falls_back_to_the_download_page(self):
        with patch.multiple(cli, IS_MAC=False, IS_WIN=False), patch("webbrowser.open") as opened:
            self.assertIn(cli.BIWRITE_RELEASES, self.run_cli("open"))
        opened.assert_called_once_with(cli.BIWRITE_RELEASES)

    def test_windows_finds_the_program(self):
        exe = self.home / "BiWrite" / "biwrite.exe"
        with patch.dict(os.environ, {"LOCALAPPDATA": str(self.home)}):
            self.assertIsNone(cli._biwrite_windows_exe())
            exe.parent.mkdir()
            exe.write_bytes(b"")
            self.assertEqual(cli._biwrite_windows_exe(), str(exe))
            with patch.multiple(cli, IS_MAC=False, IS_WIN=True), \
                    patch.object(cli.os, "startfile", create=True) as start:
                self.assertIn("已打开", self.run_cli("open"))
            start.assert_called_once_with(str(exe))


if __name__ == "__main__":
    unittest.main()

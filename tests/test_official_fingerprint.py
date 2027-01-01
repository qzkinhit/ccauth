"""The fingerprint test of official accounts, with stand-ins for codex and agy. No account and no network is used."""
import base64
import contextlib
import importlib.machinery
import importlib.util
import io
import json
import os
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]


def load(name, path):
    loader = importlib.machinery.SourceFileLoader(name, str(path))
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader(name, loader))
    loader.exec_module(module)
    return module


cli = load("ccauth_cli_official_fp", ROOT / "ccauth")
try:
    gui = load("ccauth_gui_official_fp", ROOT / "windows" / "ccauth_gui.py")
except ImportError:   # a Python without Tk
    gui = None

# Both stand-ins write down what they were given, and answer as the file "mode" says.
FAKE = r'''
import base64, json, os, sys, time, uuid
here = os.path.dirname(os.path.abspath(__file__))
args = sys.argv[1:]
mode = open(os.path.join(here, "mode"), encoding="utf-8").read()
def read(p):
    try:
        return open(p, encoding="utf-8").read()
    except OSError:
        return None
def jwt(exp):
    return "h." + base64.urlsafe_b64encode(json.dumps({"exp": exp, "email": "a@example.com"}).encode()).decode().rstrip("=") + ".s"
seen = {"args": args, "cwd": os.getcwd(), "env": {k: os.environ.get(k) for k in (
    "HOME", "CODEX_HOME", "OPENAI_API_KEY", "GEMINI_API_KEY", "GOOGLE_GEMINI_BASE_URL", "SSH_CONNECTION")}}
home = os.environ.get("CODEX_HOME")
if home:
    seen["auth"], seen["config"] = json.loads(read(home + "/auth.json")), read(home + "/config.toml")
    seen["device"] = read(home + "/installation_id")
else:
    conf = os.path.join(os.environ.get("HOME", ""), ".gemini", "antigravity-cli")
    seen["token"], seen["device"] = read(conf + "/antigravity-oauth-token"), read(conf + "/installation_id")
with open(os.path.join(here, "seen-" + uuid.uuid4().hex), "w", encoding="utf-8") as f:
    json.dump(seen, f)
if mode == "slow":
    time.sleep(60)
if mode == "pause":
    time.sleep(1.5)
if mode == "limit":
    print(json.dumps({"type": "error", "message": "You've hit your usage limit, a@example.com"}))
    sys.exit(1)
if mode == "old agy" and "--no-server" in args:
    print("flags provided but not defined: -no-server", file=sys.stderr)
    sys.exit(2)
if home:
    a = seen["auth"]
    if a["tokens"]["refresh_token"] and mode != "no renewal":
        a["tokens"].update(access_token=jwt(time.time() + 9e5), refresh_token="new-refresh")
        with open(home + "/auth.json", "w", encoding="utf-8") as f:
            json.dump(a, f)
    if mode == "no renewal":
        print(json.dumps({"type": "turn.failed", "error": {"message": "401 Unauthorized: refresh token was already used"}}))
        sys.exit(1)
    os.makedirs(home + "/sessions/2027")
    used = "gpt-small" if mode == "switched" else None
    with open(home + "/sessions/2027/r.jsonl", "w", encoding="utf-8") as f:
        f.write(json.dumps({"type": "turn_context", "payload": {"model": used or "gpt-6.3-astra"}}) + "\n")
    with open(args[args.index("-o") + 1], "w", encoding="utf-8") as f:
        f.write("1, 2, 3")
    print(json.dumps({"type": "turn.completed", "usage": {"reasoning_output_tokens": 30}}))
elif args[-1] == "models":
    print("gemini-9-nova-low\tNova (Low)\ngemini-9-nova-high\tNova (High)\nnova-orchestrator\tMix")
else:
    print(json.dumps({"response": "4, 5, 6", "usage": {"thinking_tokens": 12}}, indent=1))
'''


def jwt(exp, email="a@example.com"):
    return "h." + base64.urlsafe_b64encode(json.dumps({"exp": exp, "email": email}).encode()).decode().rstrip("=") + ".s"


def codex_auth(account, expires_in=9e5, refresh="old-refresh"):
    return {"OPENAI_API_KEY": None, "last_refresh": "2026-01-01T00:00:00Z",
            "tokens": {"id_token": jwt(1, account + "@example.com"), "access_token": jwt(time.time() + expires_in),
                       "refresh_token": refresh, "account_id": "id-" + account}}


def verdict(**kw):
    return dict({"status": "match", "label": "指纹吻合", "summary": "", "top1_model": "gpt-6.3-astra", "top1_prob": 0.97,
                 "claim_rank": 1, "total_models": 90,
                 "top3": [{"rank": 1, "model": "gpt-6.3-astra", "prob": 0.97, "score": 3.0}]}, **kw)


class OfficialFingerprintTests(unittest.TestCase):
    def setUp(self):
        stack = contextlib.ExitStack()
        self.addCleanup(stack.close)
        self.home = Path(stack.enter_context(tempfile.TemporaryDirectory()))
        self.store = self.home / ".ccauth"
        self.fake = self.home / "fake"
        self.fake.mkdir()
        (self.fake / "program.py").write_text(FAKE, encoding="utf-8")
        self.mode("ok")
        self.asked = []

        def analyze(outputs, claimed_model, bank=None, artifact=None):
            self.asked.append((outputs, claimed_model))
            return verdict(top1_model=claimed_model)

        stack.enter_context(patch.dict(os.environ, {"OPENAI_API_KEY": "other", "GEMINI_API_KEY": "other",
                                                    "GOOGLE_GEMINI_BASE_URL": "http://127.0.0.1:1"}))
        os.environ.pop("CODEX_HOME", None)
        stack.enter_context(patch.multiple(
            cli, HOME=str(self.home), STORE=str(self.store), LANG="zh", IS_MAC=True,
            _find_codex_binary=lambda: "program", _find_agy_binary=lambda: "program",
            program_command=lambda _p: [sys.executable, str(self.fake / "program.py")],
            system_https_proxy=lambda: "", lmfpd_supports_detector=lambda *_: True, lmfpd_analyze_outputs=analyze,
            _lmfpd_load_data=lambda: ({}, {"model_ids": ["gpt-6.3-astra", "gpt-6-luna", "gemini-4-neon", "claude-opus-5.5"]}),
            lmfpd_generate_challenges=lambda n: [{"prompt": f"question {i}", "expected_count": 100} for i in range(n)]))
        self.live = Path(cli.codex_auth_path())
        self.live.parent.mkdir(parents=True)
        cli.codex_official_write("here", codex_auth("here"))
        cli.codex_official_write("there", codex_auth("there"))
        self.live.write_text(json.dumps(codex_auth("here", refresh="live-refresh")), encoding="utf-8")
        session = {"token": {"refresh_token": "r"}, "id_token_email": "g@example.com"}
        self.session = json.dumps(session)
        cli.agy_official_write("work", "go-keyring-base64:" + base64.b64encode(self.session.encode()).decode())

    def mode(self, text):
        (self.fake / "mode").write_text(text, encoding="utf-8")

    def seen(self):
        return [json.loads(p.read_text(encoding="utf-8")) for p in self.fake.glob("seen-*")]

    def run_cli(self, kind, *args):
        out, err, code = io.StringIO(), io.StringIO(), 0
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            try:
                (cli.codex_main if kind == "codex" else cli.agy_main)(["fingerprint", *args])
            except SystemExit as e:
                code = e.code or 0
        return code, out.getvalue() + err.getvalue()

    def result(self, kind, name):
        return cli.official_fp_store()["results"][kind][name]

    def left_over(self):
        return [p for p in (self.store / "fingerprint").rglob("*") if p.is_dir() and p.name not in ("run", "renew")]

    def test_codex_is_asked_with_the_choice_and_without_the_refresh_token(self):
        (self.live.parent / "installation_id").write_text("device-1", encoding="utf-8")
        before = self.live.read_bytes()
        code, text = self.run_cli("codex", "here", "--model", "gpt-6.3-astra", "--effort", "high", "--fast")
        self.assertEqual(code, 0, text)
        self.assertIn("指纹吻合", text)
        seen = self.seen()
        self.assertEqual(sorted(s["args"][-1] for s in seen), ["question 0", "question 1", "question 2"])
        for s in seen:
            self.assertEqual(s["auth"]["tokens"]["refresh_token"], "")
            self.assertEqual(s["device"], "device-1")
            self.assertIsNone(s["env"]["OPENAI_API_KEY"])
            for line in ('model = "gpt-6.3-astra"', 'model_reasoning_effort = "high"', 'service_tier = "fast"'):
                self.assertIn(line, s["config"])
        self.assertEqual(len({s["env"]["CODEX_HOME"] for s in seen}), 3)
        self.assertEqual(self.live.read_bytes(), before)
        rec = self.result("codex", "here")
        self.assertEqual((rec["status"], rec["fast"], rec["effort"], rec["answered"], rec["think_tokens"]),
                         ("match", True, "high", 3, 30))
        self.assertEqual(self.left_over(), [])
        self.assertNotIn("refresh", (self.store / "fingerprint" / "official.json").read_text(encoding="utf-8"))

    def test_without_a_name_the_signed_in_account_is_tested_and_the_choice_is_kept(self):
        self.run_cli("codex", "there", "--model", "gpt-6.2-sol", "--effort", "medium", "--samples", "1")
        code, text = self.run_cli("codex")
        self.assertEqual(code, 0, text)
        self.assertEqual((self.result("codex", "here")["model"], self.result("codex", "here")["effort"]), ("gpt-6.2-sol", "medium"))
        self.assertEqual(self.result("codex", "here")["asked"], 1)
        self.assertFalse(self.result("codex", "here")["fast"])
        self.assertNotIn("service_tier", self.seen()[-1]["config"])

    def test_an_account_that_is_signed_in_but_not_saved(self):
        self.live.write_text(json.dumps(codex_auth("nobody")), encoding="utf-8")
        code, text = self.run_cli("codex", "--samples", "1")
        self.assertEqual(code, 0, text)
        self.assertEqual(list(cli.official_fp_store()["results"]["codex"]), [cli.OFFICIAL_FP_CURRENT])
        self.assertIn(cli.OFFICIAL_FP_CURRENT, cli.gui_official_fp()["codex"]["results"])
        self.live.unlink()
        code, text = self.run_cli("codex", "--samples", "1")
        self.assertEqual(code, 1)
        self.assertIn("没有找到 Codex 官方登录", text)

    def test_an_expired_sign_in_is_renewed_only_when_asked_and_saved_again(self):
        cli.codex_official_write("there", codex_auth("there", expires_in=-60))
        self.assertEqual(cli.gui_official_fp()["codex"]["expired"], ["there"])
        code, text = self.run_cli("codex", "there")
        self.assertEqual((code, self.seen()), (1, []))
        self.assertIn("--renew", text)
        before = self.live.read_bytes()
        code, text = self.run_cli("codex", "there", "--renew")
        self.assertEqual(code, 0, text)
        given = [s["auth"]["tokens"]["refresh_token"] for s in self.seen()]
        self.assertEqual(sorted(given), ["", "", "old-refresh"])   # renewed exactly once
        self.assertEqual(cli.codex_official_read("there")["auth"]["tokens"]["refresh_token"], "new-refresh")
        self.assertEqual(self.result("codex", "there")["answered"], 3)
        self.assertEqual(cli.gui_official_fp()["codex"]["expired"], [])
        self.assertEqual(self.live.read_bytes(), before)
        self.assertEqual(self.left_over(), [])

    def test_a_sign_in_that_cannot_be_renewed_stays_as_it_was(self):
        cli.codex_official_write("there", codex_auth("there", expires_in=-60))
        self.mode("no renewal")
        code, text = self.run_cli("codex", "there", "--renew")
        self.assertEqual((code, len(self.seen())), (1, 1))
        self.assertIn("登录已失效", text)
        self.assertEqual(cli.codex_official_read("there")["auth"]["tokens"]["refresh_token"], "old-refresh")
        self.assertEqual(self.left_over(), [])

    def test_a_renewed_sign_in_survives_a_test_that_was_cut_short(self):
        cli.codex_official_write("there", codex_auth("there", expires_in=-9e5))
        home = Path(cli._official_fp_renew_dir("there")) / "home"
        for auth, kept in ((codex_auth("there", expires_in=-60, refresh="new-refresh"), "new-refresh"),
                           (codex_auth("there", expires_in=-9e6, refresh="older"), "new-refresh"),
                           (codex_auth("somebody", refresh="foreign"), "new-refresh")):
            home.mkdir(parents=True)
            (home / "auth.json").write_text(json.dumps(auth), encoding="utf-8")
            cli.official_fp_settle("there")
            self.assertEqual(cli.codex_official_read("there")["auth"]["tokens"]["refresh_token"], kept)
            self.assertFalse(home.exists())

    def test_the_account_cannot_be_switched_to_while_it_is_renewed(self):
        os.makedirs(cli._official_fp_renew_dir("there"))
        cli.codex_state_save(dict(cli.codex_state(), official_profile="there"))
        for name in ("there", None):
            with cli._official_fp_lock("codex-there"), contextlib.redirect_stderr(io.StringIO()) as err:
                with self.assertRaises(SystemExit):
                    cli.ccmd_use_official(name)
            self.assertIn("等它测完", err.getvalue())

    def test_the_live_sign_in_is_never_renewed(self):
        self.live.write_text(json.dumps(codex_auth("here", expires_in=-60)), encoding="utf-8")
        code, text = self.run_cli("codex", "here", "--renew")
        self.assertEqual((code, self.seen()), (1, []))
        self.assertIn("打开 Codex 用一次", text)
        self.assertEqual(cli.gui_official_fp()["codex"]["expired"], [])

    def test_one_test_per_account_at_a_time(self):
        self.mode("pause")
        first = threading.Thread(target=cli.official_fp_command, args=("codex", ["here", "--samples", "1", "--json"]))
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()) as err:
            first.start()
            while not self.seen():
                time.sleep(0.05)
            with self.assertRaises(SystemExit):
                cli.official_fp_command("codex", ["here"])
            first.join()
        self.assertIn("这个号正在测", err.getvalue())
        self.assertEqual(len(self.seen()), 1)
        self.assertEqual(self.result("codex", "here")["status"], "match")

    def test_reasons_are_plain_and_hold_no_address(self):
        self.mode("limit")
        code, text = self.run_cli("codex", "here")
        self.assertEqual(code, 1)
        self.assertIn("没测成 · 这个号的额度用完了", text)
        self.assertNotIn("example.com", cli._official_fp_reason("codex", 1, "strange failure for a@example.com"))
        for said, reason in (("workspace routing discovery failed", "连不上官方服务器"),   # codex without a network
                             ("workspace routing discovery unauthorized (401)", "登录已失效"),
                             ("authentication failed or timed out", "先检查网络"),       # agy, for either
                             ("The 'gpt-x' model is not supported when using Codex with a ChatGPT account.", "不能用这个模型")):
            self.assertIn(reason, cli._official_fp_reason("codex", 1, said))
        self.mode("slow")
        with patch.dict(cli.OFFICIAL_FP_TIMEOUT, {"low": 2}):
            began = time.time()
            code, text = self.run_cli("codex", "here", "--effort", "low")
        self.assertLess(time.time() - began, 30)
        self.assertIn("等太久没有回答", text)
        self.assertEqual(self.left_over(), [])

    def test_codex_that_changed_the_model_is_reported(self):
        self.mode("switched")
        code, text = self.run_cli("codex", "here", "--model", "gpt-6.3-astra", "--samples", "1")
        self.assertEqual(code, 0, text)
        self.assertIn("Codex 中途换成了 gpt-small", text)

    def test_agy_reads_the_account_from_a_file_and_never_from_the_keychain(self):
        Path(cli.agy_id_files()["cli"]).parent.mkdir(parents=True)
        Path(cli.agy_id_files()["cli"]).write_text("device-2", encoding="utf-8")
        started = []
        real = cli.subprocess.Popen

        def popen(cmd, *a, **kw):
            started.append(cmd)
            return real(cmd, *a, **kw)

        with patch.object(cli.subprocess, "Popen", popen):
            code, text = self.run_cli("agy", "work", "--model", "gemini-4-neon-high")
        self.assertEqual(code, 0, text)
        self.assertEqual([c for c in started if "security" in str(c[0])], [])
        questions = [s for s in self.seen() if s["args"][-1] != "models"]
        self.assertEqual(len(questions), 3)
        for s in questions:
            self.assertEqual((s["token"], s["device"]), (self.session, "device-2"))
            self.assertNotEqual(s["env"]["HOME"], str(self.home))
            self.assertTrue(s["env"]["SSH_CONNECTION"])
            self.assertIsNone(s["env"]["GEMINI_API_KEY"])
            self.assertIsNone(s["env"]["GOOGLE_GEMINI_BASE_URL"])
            self.assertEqual(s["args"][s["args"].index("--model") + 1], "gemini-4-neon-high")
        self.assertEqual(self.left_over(), [])
        self.assertEqual(cli.official_fp_models("agy"), [{"id": "gemini-9-nova", "efforts": ["low", "high"], "fast": False}])
        self.assertEqual(self.result("agy", "work")["think_tokens"], 12)

    def test_an_agy_without_the_no_server_option(self):
        self.mode("old agy")
        code, text = self.run_cli("agy", "work", "--samples", "1")
        self.assertEqual(code, 0, text)

    def test_outside_macos_only_the_signed_in_google_account(self):
        with patch.object(cli, "IS_MAC", False):
            code, text = self.run_cli("agy", "work", "--samples", "1")
            self.assertEqual((code, self.seen()), (1, []))
            self.assertIn("只能测当前登录的账号", text)
            code, text = self.run_cli("agy", "--samples", "1")
        self.assertEqual(code, 0, text)
        self.assertIn(cli.OFFICIAL_FP_CURRENT, cli.official_fp_store()["results"]["agy"])

    def test_wrong_input_asks_nothing(self):
        for args in (("codex", "nobody"), ("codex", "here", "there"), ("codex", "here", "--effort", "wild"),
                     ("codex", "here", "--samples", "9"), ("codex", "here", "--model", "a b"), ("codex", "--what"),
                     ("agy", "work", "--fast"), ("agy", "work", "--model", "gemini-4-neon", "--effort", "max")):
            code, text = self.run_cli(*args)
            self.assertEqual(code, 1, args)
            self.assertTrue(text.startswith("ccauth: "), text)
        self.assertEqual(self.seen(), [])

    def test_no_quota_is_used_without_the_library(self):
        with patch.object(cli, "_lmfpd_load_data", lambda: (None, None)):
            code, text = self.run_cli("codex", "here")
        self.assertEqual((code, self.seen()), (1, []))
        self.assertIn("指纹库没有下载下来", text)

    def test_the_verdict_names_the_model_of_the_account(self):
        art = {"model_ids": ["gpt-6.3-astra", "gpt-6-luna", "claude-opus-5.5"]}

        def check(model, **kw):
            with patch.object(cli, "lmfpd_analyze_outputs", lambda o, claim, **_: verdict(**kw)):
                return cli.official_fp_verdict([{}], model, {}, art)

        self.assertEqual(check("claude-opus-5-5", top1_model="claude-opus-5.5")["status"], "match")
        self.assertEqual(check("gpt-6.3-astra", status="close_sibling", top1_model="gpt-6-luna")["status"], "close")
        self.assertEqual(check("gpt-6.3-astra", status="tier_downgrade", top1_model="gpt-6-luna")["status"], "tier_downgrade")
        new = check("gpt-7")
        self.assertEqual((new["status"], new["known"], new["claim_rank"]), ("family", False, None))
        self.assertIn("指纹库里还没有 gpt-7", cli.official_fp_line(dict(new, model="gpt-7")))

    def test_models_come_from_codex_itself(self):
        (self.live.parent / "models_cache.json").write_text(json.dumps({"models": [
            {"slug": "gpt-new", "visibility": "list", "supported_reasoning_levels": [{"effort": "low"}, {"effort": "ultra"}],
             "additional_speed_tiers": []},
            {"slug": "gpt-quick", "visibility": "list", "supported_reasoning_levels": [{"effort": "high"}],
             "additional_speed_tiers": ["fast"]},
            {"slug": "hidden", "visibility": "hide"}]}), encoding="utf-8")
        self.assertEqual(cli.official_fp_models("codex"), [{"id": "gpt-new", "efforts": ["low"], "fast": False},
                                                           {"id": "gpt-quick", "efforts": ["high"], "fast": True}])
        self.assertEqual(cli.official_fp_choice("codex")["model"], "gpt-new")
        self.assertEqual(self.run_cli("codex", "here", "--model", "gpt-new", "--fast")[0], 1)

    def test_a_broken_store_file_is_no_obstacle(self):
        (self.store / "fingerprint").mkdir()
        for text in ("", "[]", '{"choice": 3, "results": {"codex": 1}}', '{"choice": {"codex": 1}}'):
            (self.store / "fingerprint" / "official.json").write_text(text, encoding="utf-8")
            self.assertEqual(cli.gui_official_fp()["codex"]["results"], {})

    @unittest.skipIf(gui is None or gui.tk.TkVersion < 8.6, "needs Tk 8.6")
    def test_the_windows_page(self):
        try:
            root = gui.tk.Tk()
        except gui.tk.TclError:
            self.skipTest("no display")
        self.addCleanup(root.destroy)
        root.withdraw()
        cli.codex_official_write("there", codex_auth("there", expires_in=-60))
        calls, questions = [], []
        state = {"codex": {"officials": cli.gui_codex_officials({})}, "agy": {"officials": []}, "official_fp": cli.gui_official_fp()}
        with patch.object(gui.App, "refresh", lambda app: None), \
                patch.object(gui.App, "background", lambda app, fn, *a: fn(*a)()), \
                patch.object(gui, "run_cli", lambda args, *a, **kw: (calls.append(args), (0, "ok"))[1]), \
                patch.object(gui.messagebox, "askyesno", lambda *a: (questions.append(a), True)[1]):
            app = gui.App(root)
            app.state = state
            app.fill_official()
            rows = app.off_tree.get_children()
            self.assertEqual(list(rows), ["codex/here", "codex/there", "agy/@current"])
            self.assertEqual([app.off_tree.item(i, "values")[3] for i in rows], ["已登录", "登录过期", ""])
            app.fp_pick["codex"]["fast"].set(True)
            for iid in rows:
                app.off_tree.selection_set(iid)
                app.test_fingerprint()
            self.assertEqual(calls[0][:3], ["codex", "fingerprint", "here"])
            self.assertIn("--fast", calls[0])
            self.assertNotIn("--renew", calls[0])
            self.assertIn("--renew", calls[1])
            self.assertEqual(len(questions), 1)
            self.assertEqual(calls[2][:3], ["agy", "fingerprint", "--model"])
            self.assertIn("--no-fast", calls[2])
            self.assertEqual(app.testing_fp, set())


if __name__ == "__main__":
    unittest.main()

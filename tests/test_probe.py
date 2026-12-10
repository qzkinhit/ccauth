import contextlib
import importlib.machinery
import importlib.util
import io
import json
import os
import sqlite3
import stat
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from unittest.mock import patch


CLI = Path(__file__).resolve().parents[1] / "ccauth"
loader = importlib.machinery.SourceFileLoader("ccauth_cli", str(CLI))
cli = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
loader.exec_module(cli)
KEY = "fixture-secret-only-for-loopback"
CHAT_OK = {"choices": [{"message": {"content": "pong"}, "finish_reason": "stop"}]}
CLAUDE_OK = {"type": "message", "content": [{"type": "text", "text": "pong"}]}


def catalog(*models):
    return {"data": [{"id": model} for model in models]}


class ProbeTests(unittest.TestCase):
    def setUp(self):
        stack = self.stack = contextlib.ExitStack()
        self.addCleanup(stack.close)
        self.home = Path(stack.enter_context(tempfile.TemporaryDirectory()))
        self.store = self.home / ".ccauth"
        stack.enter_context(patch.multiple(cli, HOME=str(self.home), STORE=str(self.store), LANG="zh", PROBE_INTERVAL=0))
        stack.enter_context(patch.dict(os.environ, {"no_proxy": "127.0.0.1", "NO_PROXY": "127.0.0.1"}))

    def relay(self, answer):
        calls = []

        class Handler(BaseHTTPRequestHandler):
            def handle_request(self):
                data = self.rfile.read(int(self.headers.get("Content-Length", 0)))
                body = json.loads(data) if data else None
                calls.append((self.path, body, self.headers, time.monotonic()))
                status, result, *headers = answer(self.path, body)
                self.send_response(status)
                for k, v in (headers[0] if headers else {}).items():
                    self.send_header(k, v)
                self.end_headers()
                if callable(result):
                    result(self.wfile)
                else:
                    self.wfile.write(result if isinstance(result, bytes) else json.dumps(result).encode())

            do_GET = do_POST = handle_request

            def log_message(self, *args):
                pass

        server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=server.serve_forever, args=(0.02,), daemon=True).start()
        self.stack.callback(server.server_close)
        self.stack.callback(server.shutdown)
        return "http://127.0.0.1:" + str(server.server_port), calls

    def save(self, name, root, models=(), key=KEY, folder="providers", **extra):
        dest = self.store / "agy" / folder / (name + ".json")
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(json.dumps(dict(name=name, url=root, key=key, models=list(models), **extra)))

    def switch(self, rows):
        db = self.home / ".cc-switch" / "cc-switch.db"
        db.parent.mkdir()
        with contextlib.closing(sqlite3.connect(str(db))) as conn:
            conn.execute("create table providers (app_type text, name text, settings_config text)")
            conn.executemany("insert into providers values (?,?,?)", [(a, n, json.dumps(c)) for a, n, c in rows])
            conn.commit()
        return db

    def probe(self, name=None):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            cli.cmd_probe(name)
        state = cli.probe_state()
        self.assertNotIn(KEY, out.getvalue() + json.dumps(state))
        return state["results"], out.getvalue()

    def test_native_protocols_fallback_and_output_caps(self):
        def answer(path, body):
            if body is None:
                return 200, catalog("gpt-primary", "gpt-fallback", "codex-small", "models/gemini-native",
                                    "gemini-chat", "claude-local", "other", "gpt-primary", KEY)
            if path.endswith("/responses"):
                if body["model"] == "gpt-primary":
                    return 200, (b'event: response.created\ndata: {"type":"response.created"}\n\n'
                                 b'event: response.completed\ndata: {"type":"response.completed",'
                                 b'"response":{"status":"completed","output":[{"type":"message"}]}}\n\n')
                if body["model"] == "codex-small":
                    return 200, {"status": "incomplete", "incomplete_details": {"reason": "max_output_tokens"}}
                return 200, b'data: {"type":"response.failed","response":{"error":{"message":"bad route"}}}\n\n'
            if path.endswith("gemini-native:generateContent"):
                return 200, {"candidates": [{"finishReason": "MAX_TOKENS"}]}
            if path.endswith(":generateContent"):
                return 404, {"error": {"message": KEY}}
            if path.endswith("/messages"):
                return 200, CLAUDE_OK
            return 200, CHAT_OK

        root, calls = self.relay(answer)
        self.save("relay", root + "/prefix/v1/", ["stale"])
        with patch.object(cli.subprocess, "run", wraps=subprocess.run) as run:
            results, table = self.probe()
        self.assertTrue(all(KEY not in repr(call.args) for call in run.call_args_list))
        self.assertEqual(len(results), 7)
        self.assertTrue(all(r["available"] and r["http_status"] == 200 for r in results))
        self.assertIn("检测时间", table)
        self.assertEqual([c[0][len("/prefix"):] for c in calls], [
            cli.PROBE_MODELS, cli.PROBE_RESPONSES, cli.PROBE_RESPONSES, cli.PROBE_CHAT, cli.PROBE_RESPONSES,
            "/v1beta/models/gemini-native:generateContent", "/v1beta/models/gemini-chat:generateContent",
            cli.PROBE_CHAT, cli.PROBE_MESSAGES, cli.PROBE_CHAT])
        for path, body, headers, _ in calls:
            self.assertNotIn(KEY, path)
            self.assertNotIn("curl", headers["User-Agent"].lower())
            if not path.endswith(("/messages", ":generateContent")):
                self.assertEqual(headers["Authorization"], "Bearer " + KEY)
            else:
                self.assertIsNone(headers["Authorization"])
            if body is None:
                continue
            if path.endswith("/responses"):
                self.assertEqual(body["input"][0]["content"], [{"type": "input_text", "text": "ping"}])
                self.assertTrue(body["stream"])
                self.assertFalse(body["store"])
                cap = body["max_output_tokens"]
            elif path.endswith(":generateContent"):
                self.assertEqual(headers["x-goog-api-key"], KEY)
                self.assertEqual(body["contents"][0]["parts"], [{"text": "ping"}])
                cap = body["generationConfig"]["maxOutputTokens"]
            else:
                if path.endswith("/messages"):
                    self.assertEqual(headers["x-api-key"], KEY)
                    self.assertEqual(headers["anthropic-version"], "2023-06-01")
                self.assertEqual(body["messages"], [{"role": "user", "content": "ping"}])
                cap = body.get("max_tokens", body.get("max_completion_tokens"))
            self.assertIn(cap, range(1, 9))

    def test_cc_switch_active_credentials_aliases_and_saved_lists(self):
        root, calls = self.relay(lambda p, b: (404, {}) if b is None else (200, CHAT_OK))
        wrong, forbidden = self.relay(lambda p, b: (500, {}))
        self.save("local", root, ["cached-chat"], folder="sites", mode="key")
        self.save("web-login", wrong, folder="sites", mode="browser")
        config = ('model_provider = "active"\nmodel = "gpt-saved"\n[model_providers.inactive]\n'
                  f'base_url = "{wrong}"\n[model_providers.active]\nbase_url = "{root}/v1"\n')
        db = self.switch([
            ("codex", "Switch alias", {"auth": {"OPENAI_API_KEY": KEY}, "config": config,
                                       "modelCatalog": {"models": [{"model": "listed-chat"}]}}),
            ("claude", "Claude", {"env": {"ANTHROPIC_BASE_URL": root, "ANTHROPIC_AUTH_TOKEN": KEY + "-a",
                                          "ANTHROPIC_DEFAULT_SONNET_MODEL": "claude-saved"}}),
            ("gemini", "Gemini", {"env": {"GOOGLE_GEMINI_BASE_URL": root + "/v1beta", "GEMINI_API_KEY": KEY + "-b",
                                          "GEMINI_MODEL": "gemini-saved"}}),
            ("kimi", "Kimi", {"provider": {"base_url": root + "/v1", "api_key": KEY + "-c"},
                              "models": {"friendly": {"model": "kimi-saved"}}}),
            ("opencode", "O", {"options": {"baseURL": root, "apiKey": KEY + "-d"}, "models": {"model-id": {}}}),
            ("codex", "OAuth only", {"auth": {"tokens": {"access_token": KEY}}, "config": config}),
            ("codex", "No endpoint", {"auth": {"OPENAI_API_KEY": KEY}}),
            ("claude", "Placeholder", {"env": {"ANTHROPIC_BASE_URL": wrong, "ANTHROPIC_AUTH_TOKEN": "${KEY}"}}),
        ])
        before = db.read_bytes()
        sites, _ = cli.probe_sites()
        self.assertEqual({s["name"]: s["models"] for s in sites}, {
            "local": ["cached-chat", "listed-chat", "gpt-saved"], "Claude": ["claude-saved"],
            "Gemini": ["gemini-saved"], "Kimi": ["kimi-saved"], "O": ["model-id"]})
        results, _ = self.probe("Switch alias")
        self.assertEqual({r["site"] for r in results}, {"local"})
        self.assertEqual({r["model"] for r in results}, {"cached-chat", "listed-chat", "gpt-saved"})
        self.assertEqual(sum(body is None for _, body, _, _ in calls), 1)
        self.assertFalse(forbidden)
        self.assertEqual(before, db.read_bytes())

    def test_paginated_native_catalogs_and_configured_auth_headers(self):
        def gemini(path, body):
            if body:
                return 200, {"candidates": [{"content": {"parts": [{"text": "pong"}]}}]}
            if path.endswith("?pageToken=next"):
                return 200, {"models": [{"name": "models/gemini-two"}]}
            return 200, {"models": [{"name": "models/gemini-one"}], "nextPageToken": "next"}

        def claude(path, body):
            if body:
                return 200, CLAUDE_OK
            if path.endswith("?after_id=claude-first"):
                return 200, catalog("claude-second")
            return 200, dict(catalog("claude-first"), has_more=True, last_id="claude-first")

        first, gemini_calls = self.relay(gemini)
        second, claude_calls = self.relay(claude)
        self.switch([
            ("gemini", "Gemini", {"env": {"GOOGLE_GEMINI_BASE_URL": first + "/v1beta", "GEMINI_API_KEY": KEY}}),
            ("claude", "Claude", {"env": {"ANTHROPIC_BASE_URL": second, "ANTHROPIC_AUTH_TOKEN": KEY + "-b"}}),
        ])
        rows, _ = self.probe()
        self.assertEqual(len(rows), 4)
        self.assertTrue(all(r["available"] for r in rows))
        self.assertEqual(len(gemini_calls), 4)
        for _, _, headers, _ in gemini_calls:
            self.assertEqual(headers["x-goog-api-key"], KEY)
            self.assertIsNone(headers["Authorization"])
        self.assertEqual(len(claude_calls), 4)
        for _, _, headers, _ in claude_calls:
            self.assertEqual(headers["Authorization"], "Bearer " + KEY + "-b")
            self.assertEqual(headers["anthropic-version"], "2023-06-01")
            self.assertIsNone(headers["x-api-key"])

    def test_quota_on_generation_stops_fallback_and_remaining_models(self):
        for status in (200, 402, 403, 429):
            with self.subTest(status=status):
                root, calls = self.relay(lambda p, b: (200, catalog("gpt-first", "claude-next", "other"))
                                         if b is None else (status, {"error": {"code": "insufficient_user_quota",
                                                                              "message": KEY}}))
                self.save("one", root)
                rows, _ = self.probe("one")
                tested = next(r for r in rows if r["model"] == "gpt-first")
                self.assertIs(tested["available"], False)
                self.assertEqual(tested["http_status"], status)
                self.assertIn(tested["reason"], ("额度不足", "请求限流"))
                self.assertEqual([p for p, *_ in calls], [cli.PROBE_MODELS, cli.PROBE_RESPONSES])
                skipped = [r for r in rows if r["model"] != "gpt-first"]
                self.assertEqual(len(skipped), 2)
                self.assertTrue(all(r["available"] is None and r["http_status"] is None and
                                    r["endpoint"] is None and r["elapsed_ms"] is None for r in skipped))

    def test_catalog_rate_limit_stops_same_host_but_not_other_hosts(self):
        root, calls = self.relay(lambda p, b: (429, {"message": KEY}))
        other, _ = self.relay(lambda p, b: (200, catalog("active")) if b is None else (200, CHAT_OK))
        self.save("a", root, ["saved-model"])
        self.save("b", root + "/second", ["another-model"], key=KEY + "-b")
        self.save("c", other)
        rows, _ = self.probe()
        self.assertEqual(len(calls), 1)
        self.assertEqual([(r["site"], r["available"], r["http_status"]) for r in rows],
                         [("a", None, 429), ("a", None, None), ("b", None, None), ("c", True, 200)])

    def test_unusable_responses_and_no_forwarding_on_redirect(self):
        target, forwarded = self.relay(lambda p, b: (200, CHAT_OK))

        def answer(path, body):
            if body is None:
                return 200, catalog("claude-html", "claude-redirect", "other-error", "codex-no-terminal")
            model = body.get("model")
            if model == "claude-redirect":
                return 302, {}, {"Location": target}
            if model == "claude-html":
                return 200, b"<html>login</html>"
            if path == cli.PROBE_RESPONSES:
                return 200, b'data: {"type":"response.created"}\n\ndata: [DONE]\n\n'
            return 200, {"error": {"message": KEY}, "choices": CHAT_OK["choices"]}

        root, calls = self.relay(answer)
        self.save("bad", root)
        rows, table = self.probe()
        self.assertFalse(forwarded)
        self.assertTrue(all(r["available"] is False and r["reason"] for r in rows))
        self.assertIn("未跟随重定向", table)
        self.assertEqual([p for p, b, *_ in calls if b and b["model"] == "codex-no-terminal"],
                         [cli.PROBE_RESPONSES, cli.PROBE_CHAT])

    def test_named_run_preserves_other_rows_and_uses_previous_catalog(self):
        live = [True]
        first, calls = self.relay(lambda p, b: ((200, catalog("first-model")) if live[0] else (503, {}))
                                  if b is None else (200, CHAT_OK))
        second, other_calls = self.relay(lambda p, b: (200, catalog("other-model")) if b is None else (200, CHAT_OK))
        self.save("a", first, folder="sites", mode="key")
        self.save("b", second)
        old, _ = self.probe()
        live[0] = False
        other_calls.clear()
        rows, table = self.probe("a")
        self.assertEqual(rows[1], old[1])
        self.assertEqual(calls[-1][1]["model"], "first-model")
        self.assertTrue(rows[0]["available"])
        self.assertNotIn("other-model", table)
        self.assertFalse(other_calls)
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            cli.cmd_probe("missing")
        self.assertEqual(cli.probe_state()["results"], rows)

    def test_spacing_including_catalog_fallback_and_second_key(self):
        def answer(path, body):
            if body is None:
                return 200, catalog("gpt-fixture") if path.startswith("/a/") else catalog()
            return (404, {}) if path.endswith("/responses") else (200, CHAT_OK)

        root, calls = self.relay(answer)
        self.save("a", root + "/a")
        self.save("b", root + "/b", key=KEY + "-b")
        with patch.object(cli, "PROBE_INTERVAL", 1.0):
            self.probe()
        self.assertEqual(len(calls), 4)
        self.assertTrue(all(after[3] - before[3] >= 1.0 for before, after in zip(calls, calls[1:])))

    def test_at_most_three_hosts_in_parallel(self):
        active, peak = 0, 0
        lock, ready = threading.Lock(), threading.Event()

        def answer(path, body):
            nonlocal active, peak
            with lock:
                active += 1
                peak = max(peak, active)
                if active == 3:
                    ready.set()
            ready.wait(2)
            time.sleep(0.05)
            with lock:
                active -= 1
            return 503, {}

        for n in range(5):
            root, _ = self.relay(answer)
            self.save(str(n), root)
        rows, _ = self.probe()
        self.assertEqual(peak, 3)
        self.assertEqual(len(rows), 5)
        self.assertTrue(all(r["model"] is None and r["reason"] for r in rows))

    def test_request_deadline_even_when_bytes_keep_arriving(self):
        def trickle(w):
            try:
                for _ in range(40):
                    w.write(b" ")
                    w.flush()
                    time.sleep(0.05)
            except OSError:
                pass

        root, _ = self.relay(lambda p, b: (200, catalog("claude-slow")) if b is None else (200, trickle))
        self.save("slow", root)
        with patch.object(cli, "PROBE_TIMEOUT", 0.3):
            rows, _ = self.probe()
        self.assertIs(rows[0]["available"], False)
        self.assertEqual(rows[0]["reason"], "请求超时")
        self.assertLess(rows[0]["elapsed_ms"], 1500)

    def test_cli_table_state_permissions_and_no_network_on_state(self):
        root, calls = self.relay(lambda p, b: (200, catalog("claude-cli")) if b is None else (200, CLAUDE_OK))
        self.save("example", root)
        cache = self.store / "probe.json"
        cache.write_text("{}")
        cache.chmod(0o644)
        env = dict(os.environ, HOME=str(self.home), CCAUTH_HOME=str(self.store), CCAUTH_LANG="zh",
                   CCAUTH_AGY_PORT="0", CCAUTH_CODEX_PORT="0", CLAUDE_CONFIG_DIR=str(self.home / ".claude"))
        def invoke(*args):
            return subprocess.run([sys.executable, str(CLI), *args], check=True, env=env,
                                  stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)

        result = invoke("probe", "example")
        self.assertIn("claude-cli", result.stdout)
        self.assertIn(cli.PROBE_MESSAGES, result.stdout)
        self.assertNotIn(KEY, result.stdout + result.stderr + cache.read_text())
        if os.name != "nt":
            self.assertEqual(stat.S_IMODE(cache.stat().st_mode), 0o600)
        self.assertEqual(json.loads(invoke("state").stdout)["probe"], json.loads(cache.read_text()))
        self.assertEqual(len(calls), 2)

    def test_legacy_profile_named_probe_is_not_overwritten(self):
        self.store.mkdir()
        cache = self.store / "probe.json"
        profile = json.dumps({"email": "fixture@example.invalid", "credentials": KEY})
        cache.write_text(profile)
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            cli.cmd_probe()
        self.assertEqual(cache.read_text(), profile)
        self.assertIn("probe", cli.prof_names())
        self.assertEqual(cli.prof_path("probe"), str(cache))
        self.assertEqual(cli.probe_state()["results"], [])

    def test_second_invocation_cannot_duplicate_requests(self):
        root, calls = self.relay(lambda p, b: (200, {}))
        self.save("busy", root)
        with (self.store / "probe.lock").open("w+b") as lock:
            if os.name == "nt":
                cli.msvcrt.locking(lock.fileno(), cli.msvcrt.LK_NBLCK, 1)
            else:
                cli.fcntl.flock(lock, cli.fcntl.LOCK_EX | cli.fcntl.LOCK_NB)
            with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                cli.cmd_probe()
        self.assertFalse(calls)


if __name__ == "__main__":
    unittest.main()

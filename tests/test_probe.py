import base64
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
GEMINI_OK = {"candidates": [{"content": {"parts": [{"text": "pong"}]}}]}
RESP_OK = {"status": "completed", "object": "response", "output": [{"type": "message"}]}


def catalog(*models):
    return {"data": [{"id": model} for model in models]}


def fake_jwt(email):
    hdr = base64.urlsafe_b64encode(b'{"alg":"none"}').decode().rstrip("=")
    pl = base64.urlsafe_b64encode(json.dumps({"email": email}).encode()).decode().rstrip("=")
    return f"{hdr}.{pl}.sig"


def program(path, source):
    """Make a program at `path` that runs the Python `source`, and return where it is."""
    if os.name != "nt":
        path.write_text("#!/usr/bin/env python3\n" + source, encoding="utf-8")
        path.chmod(0o755)
        return path
    # A real .exe: cmd.exe would change the arguments of a .cmd file.
    from pip._vendor.distlib.scripts import ScriptMaker
    (path.parent / "source").mkdir(exist_ok=True)
    script = path.parent / "source" / (path.stem + ".py")
    script.write_bytes(("#!python\n" + source).encode("utf-8"))   # a line end of \r\n hides the first line
    maker = ScriptMaker(str(script.parent), str(path.parent), add_launchers=True)
    maker.clobber = True
    maker.make(script.name)
    return path.parent / (path.stem + ".exe")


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

    def probe(self, name=None, all_catalog=True, include_ccswitch=False, targets=None, force=False):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            cli.cmd_probe(name, targets=targets, all_catalog=all_catalog, include_ccswitch=include_ccswitch, force=force)
        state = cli.probe_state()
        self.assertNotIn(KEY, out.getvalue() + json.dumps(state))
        return state["results"], out.getvalue()

    def test_default_common_models_ignore_ccswitch_and_isolate_single_429(self):
        def answer(path, body):
            if body is None:
                return 200, catalog("gpt-6.1-sol", "gpt-6.2-sol", "gemini-4-neon1",
                                    "gemini-4-neon-xhigh", "gemini-4-carbon", "gemini-4-neon-cc-format",
                                    "claude-irrelevant")
            model = body.get("model") or ""
            if "gemini-4-neon-xhigh:" in path:
                return 429, {"error": {"message": "rate limit on neon"}}
            if "gemini-4-neon1:" in path or "gemini-4-carbon:" in path:
                return 200, GEMINI_OK
            if path.endswith("/responses") and model == "gpt-6.1-sol":
                return 200, RESP_OK
            return 400, {"error": {"message": "no available channel for model"}}

        root, calls = self.relay(answer)
        noise_root, noise_calls = self.relay(lambda p, b: (200, CHAT_OK))
        self.save("main-station", root, folder="sites", mode="key")
        self.switch([
            ("kimi", "Kimi Noise", {"provider": {"base_url": noise_root + "/v1", "api_key": KEY + "-k"},
                                    "models": {"k": {"model": "k3"}}}),
        ])
        rows, _ = self.probe(all_catalog=False, include_ccswitch=False)
        self.assertFalse(noise_calls)
        self.assertEqual({r["site"] for r in rows}, {"main-station"})
        by_model = {r["model"]: r for r in rows}
        # Step 1 queried /v1/models (discovering gemini-4-neon1 & neon-xhigh), plus explicit GPT targets so unlisted models are never missed!
        self.assertEqual(set(by_model), {
            "gpt-6.1-sol", "gpt-6.2-sol", "gpt-6-astra", "gpt-6.2-astra",
            "gemini-4-neon1", "gemini-4-neon-xhigh", "gemini-4-carbon"
        })
        self.assertTrue(by_model["gpt-6.1-sol"]["available"])
        self.assertTrue(by_model["gemini-4-neon1"]["available"])
        self.assertFalse(by_model["gemini-4-neon-xhigh"]["available"])
        self.assertEqual(by_model["gemini-4-neon-xhigh"]["reason"], "请求限流")
        # Crucial: single 429 on neon-xhigh did NOT skip carbon or neon1!
        self.assertTrue(by_model["gemini-4-carbon"]["available"])
        # Crucial: "no available channel" did NOT waste a fallback call to /v1/chat/completions
        no_chan_calls = [p for p, b, *_ in calls if b and b.get("model") == "gpt-6.2-sol"]
        self.assertEqual(no_chan_calls, [cli.PROBE_RESPONSES])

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
                prompt_txt = body["input"][0]["content"][0]["text"]
                self.assertIn("355", prompt_txt)
                self.assertTrue(body["stream"])
                self.assertFalse(body["store"])
                cap = body["max_output_tokens"]
            elif path.endswith(":generateContent"):
                self.assertEqual(headers["x-goog-api-key"], KEY)
                prompt_txt = body["contents"][0]["parts"][0]["text"]
                self.assertIn("355", prompt_txt)
                cap = body["generationConfig"]["maxOutputTokens"]
            else:
                if path.endswith("/messages"):
                    self.assertEqual(headers["x-api-key"], KEY)
                    self.assertEqual(headers["anthropic-version"], "2023-06-01")
                prompt_txt = body["messages"][0]["content"]
                self.assertIn("355", prompt_txt)
                cap = body.get("max_tokens", body.get("max_completion_tokens"))
            self.assertEqual(cap, cli.PROBE_OUTPUT_CAP)

    def test_cc_switch_active_credentials_aliases_and_saved_lists(self):
        root, calls = self.relay(lambda p, b: (404, {}) if b is None else (200, CHAT_OK))
        wrong, forbidden = self.relay(lambda p, b: (500, {}))
        self.save("local", root, ["cached-chat"], folder="sites", mode="key")
        self.save("web-login", wrong, folder="sites", mode="browser", key="")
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
        sites, _ = cli.probe_sites(include_ccswitch=True)
        self.assertEqual({s["name"]: s["models"] for s in sites}, {
            "local": ["cached-chat", "listed-chat", "gpt-saved"], "Claude": ["claude-saved"],
            "Gemini": ["gemini-saved"], "Kimi": ["kimi-saved"], "O": ["model-id"]})
        results, _ = self.probe("Switch alias", all_catalog=True, include_ccswitch=True)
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
        rows, _ = self.probe(all_catalog=True, include_ccswitch=True)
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
                rows, _ = self.probe("one", force=True)
                tested = next(r for r in rows if r["model"] == "gpt-first")
                self.assertIs(tested["available"], False)
                self.assertEqual(tested["http_status"], status)
                self.assertIn(tested["reason"], ("额度不足", "请求限流"))
                self.assertEqual([p for p, *_ in calls], [cli.PROBE_MODELS, cli.PROBE_RESPONSES])
                skipped = [r for r in rows if r["model"] != "gpt-first"]
                self.assertEqual(len(skipped), 2)
                self.assertTrue(all(r["available"] is None and r["http_status"] is None and
                                    r["endpoint"] is None and r["elapsed_ms"] is None for r in skipped))

    def test_catalog_auth_failure_skips_same_key_models_without_blocking_sibling_key(self):
        def answer(path, body):
            if path.startswith("/a/"):
                return 401, {"message": KEY}
            if body is None:
                return 200, catalog("another-model")
            return 200, CHAT_OK

        root, calls = self.relay(answer)
        self.save("a", root + "/a", ["saved-model"])
        self.save("b", root + "/b", ["another-model"], key=KEY + "-b")
        rows, _ = self.probe()
        self.assertEqual([(r["site"], r["model"], r["available"], r["http_status"]) for r in rows],
                         [("a", "saved-model", None, None), ("b", "another-model", True, 200)])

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
                                  stdout=subprocess.PIPE, stderr=subprocess.PIPE, encoding="utf-8")

        result = invoke("probe", "example", "--all")
        self.assertIn("claude-cli", result.stdout)
        self.assertIn(cli.PROBE_MESSAGES, result.stdout)
        self.assertNotIn(KEY, result.stdout + result.stderr + cache.read_text(encoding="utf-8"))
        if os.name != "nt":
            self.assertEqual(stat.S_IMODE(cache.stat().st_mode), 0o600)
        self.assertEqual(json.loads(invoke("state").stdout)["probe"], json.loads(cache.read_text(encoding="utf-8")))
        self.assertEqual(len(calls), 2)

    def test_legacy_profile_named_probe_is_not_overwritten(self):
        self.store.mkdir()
        cache = self.store / "probe.json"
        profile = json.dumps({"email": "fixture@example.invalid", "credentials": KEY})
        cache.write_text(profile)
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            cli.cmd_probe()
        self.assertEqual(cache.read_text(encoding="utf-8"), profile)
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

    def test_station_registry_persists_last_known_balance_across_outage(self):
        cli.station_save("demo", url="https://relay.example.invalid/v1", key=KEY, checkin_mode="none")
        info = cli.station_read("demo")
        self.assertEqual(info["url"], "https://relay.example.invalid")
        self.assertEqual(info["key"], KEY)
        cli.station_record_balance("demo", left=128.5)
        self.assertEqual(cli.station_saved_balance("demo")["left"], 128.5)
        # Subsequent upstream error MUST retain last known left=128.5
        after = cli.station_record_balance("demo", err="TLS handshake EOF")
        self.assertEqual(after["left"], 128.5)
        self.assertEqual(after["error"], "TLS handshake EOF")

    def test_codex_official_accounts_and_standalone_sync(self):
        codex_dir = self.home / ".codex"
        codex_dir.mkdir(parents=True, exist_ok=True)
        (codex_dir / "config.toml").write_text('model = "gpt-5.3-codex"\n')
        (codex_dir / "auth.json").write_text(json.dumps({
            "auth_mode": "chatgpt",
            "tokens": {"id_token": fake_jwt("alice@example.com"), "access_token": "tok-a", "account_id": "acc-1"}
        }))
        with contextlib.redirect_stdout(io.StringIO()):
            cli.ccmd_save_official("alice", force=True)
        cli.codex_official_write("bob", {
            "auth_mode": "chatgpt",
            "tokens": {"id_token": fake_jwt("bob@example.com"), "access_token": "tok-b", "account_id": "acc-2"}
        })
        self.assertEqual(cli.codex_official_names(), ["alice", "bob"])
        # Test standalone codex_sync when config.toml had no model_provider
        cli.station_save("s1", url="https://s1.example.invalid", key=KEY)
        st = cli.codex_state()
        st["enabled"] = True
        st["relay"] = "s1"
        st["main"] = "gpt-6.1-sol"
        cli.codex_state_save(st)
        cli.codex_sync(quiet=True, force=True)
        cfg_txt = (codex_dir / "config.toml").read_text(encoding="utf-8")
        self.assertIn('model_provider = "ccauth"', cfg_txt)
        self.assertIn("[model_providers.ccauth]", cfg_txt)

    def test_collab_six_roles_gemini_lead_and_unified_logs_exclude_claude(self):
        cli.station_save("gem-relay", url="https://gem.example.invalid", key=KEY)
        st = cli.collab_state()
        st.update({
            "enabled": True,
            "lead": "gemini",
            "provider": "gem-relay",
            "idea_model": "gemini-4-neon",
            "executor": "gpt-6.1-sol",
            "defender": "gpt-6.2-astra",
            "fig_draft": "gemini-4-neon",
            "fig_trace": "gpt-6.1-sol",
            "fig_refine": "gemini-4-neon",
        })
        cli.collab_state_save(st)
        cli.collab_write_blocks(True)

        gem_md = self.home / ".gemini" / "config" / "GEMINI.md"
        gem_link = self.home / ".gemini" / "GEMINI.md"
        agents_md = self.home / ".codex" / "AGENTS.md"
        claude_md = self.home / ".claude" / "CLAUDE.md"

        self.assertTrue(gem_md.exists())
        self.assertTrue(gem_link.exists())
        text = gem_md.read_text(encoding="utf-8")
        self.assertIn("反重力 Antigravity (Gemini)", text)
        self.assertIn("ccauth collab defend", text)
        self.assertIn("ccauth collab ideas", text)
        self.assertIn("ccauth collab draw", text)
        self.assertTrue(agents_md.exists())
        self.assertFalse(claude_md.exists())

        # Create a mock Antigravity transcript containing both a Gemini call and a Claude call
        tdir = self.home / ".gemini" / "antigravity" / "brain" / "conv-1" / ".system_generated" / "logs"
        tdir.mkdir(parents=True, exist_ok=True)
        (tdir / "transcript.jsonl").write_text("\n".join([
            json.dumps({"type": "USER_INPUT", "content": "<USER_REQUEST>hello research</USER_REQUEST>"}),
            json.dumps({"type": "PLANNER_RESPONSE", "created_at": "2026-12-10T10:00:00Z",
                        "model": "gemini-3.1-pro", "input_tokens": 100, "output_tokens": 50,
                        "content": "gemini answer", "status": "DONE"}),
            json.dumps({"type": "PLANNER_RESPONSE", "created_at": "2026-12-10T10:01:00Z",
                        "model": "claude-opus-4-6", "content": "claude answer must be excluded", "status": "DONE"}),
        ]) + "\n", encoding="utf-8")

        logs = cli.unified_log_lines(n=20)
        models_logged = [r.get("model") for r in logs]
        self.assertIn("gemini-3.1-pro", models_logged)
        self.assertTrue(all("claude" not in (m or "").lower() for m in models_logged))

    def test_config_export_and_import_roundtrip(self):
        cli.station_save("share-site", url="https://share.example.invalid", key=KEY, checkin_mode="login",
                         username="researcher", user_id="42", access_token="tok-secret", password="pw-secret")
        cli.station_record_balance("share-site", left=88.0)
        st = cli.collab_state()
        st["lead"] = "gemini"
        st["defender"] = "gpt-6.2-astra"
        cli.collab_state_save(st)

        full_bundle = self.home / "full.json"
        safe_bundle = self.home / "safe.json"
        with contextlib.redirect_stdout(io.StringIO()):
            cli.cmd_export([str(full_bundle)])
            cli.cmd_export([str(safe_bundle), "--no-keys"])

        self.assertIn(KEY, full_bundle.read_text(encoding="utf-8"))
        self.assertNotIn("pw-secret", full_bundle.read_text(encoding="utf-8"))
        self.assertNotIn(KEY, safe_bundle.read_text(encoding="utf-8"))

        # Import full_bundle into a fresh STORE
        other_store = self.home / ".ccauth-friend"
        with patch.object(cli, "STORE", str(other_store)), contextlib.redirect_stdout(io.StringIO()):
            cli.cmd_import([str(full_bundle)])
            imported = cli.station_read("share-site")
            self.assertEqual(imported["url"], "https://share.example.invalid")
            self.assertEqual(imported["key"], KEY)
            self.assertEqual(imported["password"], "")
            self.assertEqual(cli.station_saved_balance("share-site")["left"], 88.0)
            self.assertEqual(cli.collab_state()["lead"], "gemini")

    def test_hot100_multi_select_probe_and_daily_antiban_limit(self):
        r1, c1 = self.relay(lambda p, b: (200, catalog("gpt-6.1-sol")) if b is None else (200, RESP_OK))
        r2, c2 = self.relay(lambda p, b: (200, catalog("gemini-4-neon1")) if b is None else (200, GEMINI_OK))
        r3, c3 = self.relay(lambda p, b: (200, catalog("gpt-6-astra")) if b is None else (200, RESP_OK))
        cli.station_save("s1", url=r1, key=KEY + "-1")
        cli.station_save("s2", url=r2, key=KEY + "-2")
        cli.station_save("s3", url=r3, key=KEY + "-3")

        # 1. Multi-select list ["s1", "s2"] probes s1 and s2 only, leaving s3 untouched.
        rows, _ = self.probe(["s1", "s2"], all_catalog=True)
        self.assertEqual({r["site"] for r in rows}, {"s1", "s2"})
        self.assertFalse(c3)
        st_ui = {x["name"]: x for x in cli.gui_state()["stations"]}
        self.assertEqual(st_ui["s1"]["today_probes"], 1)
        self.assertEqual(st_ui["s2"]["today_probes"], 1)
        self.assertEqual(st_ui["s3"]["today_probes"], 0)

        # 2. Comma-separated multi-select "s1,s3" increments s1->2, s3->1, preserving s2's rows!
        rows2, _ = self.probe("s1,s3", all_catalog=True)
        self.assertEqual({r["site"] for r in rows2}, {"s1", "s2", "s3"})
        st_ui2 = {x["name"]: x for x in cli.gui_state()["stations"]}
        self.assertEqual(st_ui2["s1"]["today_probes"], 2)
        self.assertEqual(st_ui2["s2"]["today_probes"], 1)
        self.assertEqual(st_ui2["s3"]["today_probes"], 1)

        # 3. Third probe on s1 same day is blocked by PROBE_DAILY_MAX=2 anti-ban guard without hitting upstream!
        c1.clear()
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            cli.cmd_probe("s1", all_catalog=True)
        self.assertFalse(c1)

        # 4. Mixed batch "s1,s2" skips throttled s1 (preserving s1's rows) while probing s2 (1 -> 2).
        c1.clear()
        rows3, out3 = self.probe("s1,s2", all_catalog=True)
        self.assertIn("防封号保护", out3)
        self.assertFalse(c1)
        self.assertEqual({r["site"] for r in rows3}, {"s1", "s2", "s3"})
        self.assertEqual({x["name"]: x["today_probes"] for x in cli.gui_state()["stations"]},
                         {"s1": 2, "s2": 2, "s3": 1})

        # 5. Explicit --force overrides daily anti-ban limit.
        self.probe("s1", all_catalog=True, force=True)
        self.assertTrue(c1)
        st_ui3 = {x["name"]: x for x in cli.gui_state()["stations"]}
        self.assertEqual(st_ui3["s1"]["today_probes"], 3)

    def test_station_with_tests_off_gets_no_one_off_requests(self):
        r1, c1 = self.relay(lambda p, b: (200, catalog("gpt-6.1-sol")) if b is None else (200, RESP_OK))
        r2, c2 = self.relay(lambda p, b: (200, catalog("gpt-6.1-sol")) if b is None else (200, RESP_OK))
        cli.station_save("graded", url=r1, key=KEY + "-1")
        cli.station_save("plain", url=r2, key=KEY + "-2")
        self.probe(None)
        self.assertTrue(c1)
        self.assertIn("graded", [c[0] for c in cli.collab_codex_candidates({}, "gpt-6.1-sol")])
        with contextlib.redirect_stdout(io.StringIO()):
            cli.probe_set_off("Graded", True)
        c1.clear(), c2.clear()

        # The daily run skips it and keeps its last rows. The other station is tested as before.
        rows, out = self.probe(None)
        self.assertFalse(c1)
        self.assertTrue(c2)
        self.assertIn("已跳过关闭测活的中转站：graded", out)
        self.assertEqual({r["site"] for r in rows}, {"graded", "plain"})

        # Neither its name nor --force sends a request, and collab does not pick it.
        for name in ("graded", ["graded"]):
            with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                cli.cmd_probe(name, force=True)
        self.assertEqual({c[0] for c in cli.collab_codex_candidates({}, "gpt-6.1-sol")}, {"plain"})
        for pick in (cli.collab_codex_candidates, cli.collab_routes):
            with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                pick({}, "gpt-6.1-sol", provider="graded")
        self.assertFalse(c1)

        # A coding client can still be connected to it, and the switch can be reverted.
        self.assertTrue(cli.codex_route_endpoint("graded"))
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            cli.probe_set_off("missing", True)
        with contextlib.redirect_stdout(io.StringIO()):
            cli.probe_set_off("graded", False)
        self.assertEqual(cli.probe_off_sites(), [])
        self.probe("graded", force=True)
        self.assertTrue(c1)

    def test_one_click_sync_available_prunes_dead_relays_while_preserving_stations(self):
        gem_url, _ = self.relay(lambda p, b: (200, catalog("gemini-4-neon1")) if b is None else (200, GEMINI_OK))
        cdx_url, _ = self.relay(lambda p, b: (200, catalog("gpt-6.1-sol", "gpt-6.2-astra")) if b is None else (200, RESP_OK))
        dead_url, _ = self.relay(lambda p, b: (200, catalog("gpt-6.1-sol", "gemini-4-neon"))
                                 if b is None else (400, {"error": {"message": "no available channel"}}))

        cli.station_save("gem-ok", url=gem_url, key=KEY + "-g")
        cli.station_save("cdx-ok", url=cdx_url, key=KEY + "-c")
        cli.station_save("dead-relay", url=dead_url, key=KEY + "-d")

        # Seed dead-relay into both Tab 1 (Antigravity) and Tab 2 (Codex)
        with contextlib.redirect_stdout(io.StringIO()):
            cli.acmd_add_from_station("dead-relay")
            cli.ccmd_route_add("dead-relay", "gpt-6.1-sol")
        self.assertIn("dead-relay", cli.agy_provider_names())
        self.assertIn("dead-relay", cli.codex_enabled_stations())

        self.probe(all_catalog=True)
        with contextlib.redirect_stdout(io.StringIO()):
            cli.acmd_sync_available()
            cli.ccmd_sync_available()

        # Tab 1 keeps only gem-ok with gemini-4-neon1; dead-relay is pruned from Tab 1
        self.assertEqual(cli.agy_provider_names(), ["gem-ok"])
        self.assertEqual(cli.agy_provider("gem-ok")["models"], ["gemini-4-neon1"])

        # Tab 2 keeps only cdx-ok with verified GPT tiers; dead-relay is pruned from Tab 2
        self.assertEqual(cli.codex_enabled_stations(), ["cdx-ok"])
        route_models = [tier[0]["model"] for tier in cli.codex_state()["routes"]]
        self.assertEqual(set(route_models), {"gpt-6.1-sol", "gpt-6.2-astra"})

        # Tab 5 (Station Management) still preserves all 3 stations & keys intact!
        self.assertEqual(set(cli.station_names()), {"gem-ok", "cdx-ok", "dead-relay"})
        self.assertEqual(cli.station_read("dead-relay")["key"], KEY + "-d")

    def test_collab_official_antigravity_account_provider(self):
        bin_dir = self.home / ".local" / "bin"
        bin_dir.mkdir(parents=True, exist_ok=True)
        program(
            bin_dir / "agy",
            "import json, os, sys\n"
            "assert 'GEMINI_API_KEY' not in os.environ\n"
            "assert os.path.exists('collab_input.md')\n"
            "txt = open('collab_input.md', encoding='utf-8').read()\n"
            "assert 'Theorem 4.2' in txt\n"
            "print(json.dumps({'status': 'SUCCESS', 'response': 'OFFICIAL_AGY_REVIEW_DONE', "
            "'usage': {'input_tokens': 321, 'output_tokens': 64}}))\n",
        )

        blob = "go-keyring-base64:" + base64.b64encode(
            json.dumps({"id_token_email": "researcher@example.edu", "token": "{}"}).encode()
        ).decode()
        cli.agy_official_write("edu", blob)
        st = cli.agy_state()
        st["official_profile"] = "edu"
        cli.agy_state_save(st)

        with contextlib.redirect_stdout(io.StringIO()):
            cli.collab_main(["provider", "official"])

        c_ui = cli.gui_collab()
        self.assertEqual(c_ui["provider"], "official")
        self.assertEqual(c_ui["provider_setting"], "official")
        self.assertTrue(any(o["tag"] == "official:edu" for o in c_ui["official_options"]))

        manuscript = self.home / "paper.md"
        review_out = self.home / "review.md"
        manuscript.write_text("Theorem 4.2 establishes convergence.", encoding="utf-8")
        with contextlib.redirect_stdout(io.StringIO()):
            cli.collab_call("review", [str(manuscript)], str(review_out), None)
        self.assertEqual(review_out.read_text(encoding="utf-8").strip(), "OFFICIAL_AGY_REVIEW_DONE")

        logs = cli.unified_log_lines(n=10, source="collab")
        self.assertTrue(any("official" in (r.get("route") or "") and r.get("in_tokens") == 321 for r in logs))

    def test_writing_rules_default_on_custom_terms_rb_sync_and_tex_check(self):
        # 1. Default state is enabled=True and auto-injects into CLAUDE.md, GEMINI.md, AGENTS.md
        w_ui = cli.gui_writing()
        self.assertTrue(w_ui["enabled"])
        self.assertTrue(w_ui["injected"])
        self.assertEqual(w_ui["rb_url"], "https://github.com/qzkinhit/research-builder")

        claude_md = self.home / ".claude" / "CLAUDE.md"
        gem_md = self.home / ".gemini" / "config" / "GEMINI.md"
        agents_md = self.home / ".codex" / "AGENTS.md"
        for p in (claude_md, gem_md, agents_md):
            self.assertTrue(p.exists())
            txt = p.read_text(encoding="utf-8")
            self.assertIn("Remove all mannered prose", txt)
            self.assertIn("格赖斯合作原则", txt)
            self.assertIn("大同行", txt)
            self.assertIn("红线", txt)
            self.assertIn("闭环", txt)
            self.assertIn("否定约束（Denial Constraint, DC）", txt)
            self.assertIn("数据错误 / 错误（data error）", txt)

        # 2. Insert custom banned words & custom terminology normalizations via CLI
        with contextlib.redirect_stdout(io.StringIO()):
            cli.writing_main(["ban", "add", "黑科技,magic-sauce"])
            cli.writing_main(["term", "add", "伪噪声", "标注错误 (label error)", "--note", "分类标签不一致统一称标注错误"])
            cli.writing_main(["rule", "add", "摘要总词数不超过220词。"])

        updated = claude_md.read_text(encoding="utf-8")
        self.assertIn("黑科技", updated)
        self.assertIn("magic-sauce", updated)
        self.assertIn("标注错误 (label error)", updated)
        self.assertIn("摘要总词数不超过220词", updated)

        # 3. Auto-extract from a mock research-builder HTTP server (simulating raw.githubusercontent.com)
        def rb_server(path, _body):
            if path.endswith("tools/audit_tex.py"):
                return 200, 'DEFAULT_BANNED = ["delve", "新潮黑话"]\n'.encode("utf-8")
            if path.endswith("tools/polish_check.py"):
                return 200, 'ZH_META = ["诚如所见"]\nWEIRD = {"神仙算法": "基准最优方法", "抓手": "写出具体机制"}\n'.encode("utf-8")
            if path.endswith("tools/docx_deai.py"):
                return 200, 'REPL = [("老口径", "统一评测协议"), ("废话铺垫，", "")]\n'.encode("utf-8")
            return 404, b""

        rb_root, _ = self.relay(rb_server)
        with contextlib.redirect_stdout(io.StringIO()) as sync_out:
            cli.writing_main(["sync-rb", "--source", rb_root])
        self.assertIn("https://github.com/qzkinhit/research-builder", sync_out.getvalue())
        synced_txt = claude_md.read_text(encoding="utf-8")
        self.assertIn("新潮黑话", synced_txt)
        self.assertIn("诚如所见", synced_txt)
        self.assertIn("神仙算法", synced_txt)
        self.assertIn("基准最优方法", synced_txt)

        # 4. Scan a LaTeX manuscript: ignores math $a; b$ and % comments, catches em-dash, banned word, and bad term
        bad_tex = self.home / "draft.tex"
        bad_tex.write_text(
            "\\documentclass{article}\n\\begin{document}\n"
            "% 注释里的闭环和；不应报错\n"
            "设集合 $S = \\{x; x > 0\\}$。\n"
            "本文构建了数据污染治理闭环——基于拒绝约束过滤脏值。\n"
            "\\end{document}\n",
            encoding="utf-8",
        )
        with contextlib.redirect_stdout(io.StringIO()) as chk_out:
            code = cli.writing_check_files([str(bad_tex)])
        self.assertEqual(code, 1)
        report = chk_out.getvalue()
        self.assertIn("破折号", report)
        self.assertNotIn("分号", report)  # semicolon inside $...$ math was properly masked!
        self.assertIn("闭环", report)
        self.assertIn("否定约束", report)
        self.assertIn("数据错误", report)

        # 5. Turning writing module off cleanly removes the block without touching user's other rules
        claude_md.write_text("# My Personal Rule\n\n" + claude_md.read_text(encoding="utf-8"), encoding="utf-8")
        with contextlib.redirect_stdout(io.StringIO()):
            cli.writing_main(["off"])
        self.assertFalse(cli.gui_writing()["enabled"])
        after_off = claude_md.read_text(encoding="utf-8")
        self.assertIn("# My Personal Rule", after_off)
        self.assertNotIn("ccauth writing: begin", after_off)

    def test_codex_pure_thirdparty_direct_switch_and_official_restore(self):
        # 1. Seed a live official Codex OAuth login + existing user config.toml sections
        codex_dir = self.home / ".codex"
        codex_dir.mkdir(parents=True, exist_ok=True)
        official_auth = {
            "auth_mode": "chatgpt",
            "OPENAI_API_KEY": None,
            "tokens": {
                "access_token": "official-access-tok-123",
                "refresh_token": "official-refresh-tok-456",
                "account_id": "acct-official-demo",
            },
        }
        (codex_dir / "auth.json").write_text(json.dumps(official_auth), encoding="utf-8")
        (codex_dir / "config.toml").write_text(
            'approval_policy = "never"\n'
            'model = "gpt-6.1-sol"\n\n'
            '[mcp_servers.exa]\n'
            'type = "stdio"\n',
            encoding="utf-8",
        )

        # Save a third-party relay station in unified Station Management
        cli.station_save("relay-direct", url="https://relay-direct.example.net",
                         key="sk-direct-relay-secret-999", checkin_mode="none")

        # 2. Switch Codex directly to pure third-party relay (NO split router, CC Switch style)
        with contextlib.redirect_stdout(io.StringIO()):
            cli.codex_main(["use", "relay-direct", "--model", "gpt-6.2-sol"])

        st_json = cli.gui_state()
        self.assertFalse(st_json["codex"]["enabled"])
        self.assertEqual(st_json["codex"]["active_mode"], "direct")
        self.assertEqual(st_json["codex"]["direct_station"], "relay-direct")
        self.assertEqual(st_json["codex"]["direct_model"], "gpt-6.2-sol")
        self.assertEqual(st_json["codex"]["direct_url"], "https://relay-direct.example.net/v1")

        # Verify ~/.codex/auth.json matches CC Switch pure API key format
        auth_now = json.loads((codex_dir / "auth.json").read_text(encoding="utf-8"))
        self.assertEqual(auth_now, {"OPENAI_API_KEY": "sk-direct-relay-secret-999"})

        # Verify ~/.codex/config.toml has direct custom provider + unquoted booleans + preserved user sections
        cfg_txt = (codex_dir / "config.toml").read_text(encoding="utf-8")
        self.assertIn('model_provider = "custom"', cfg_txt)
        self.assertIn('model = "gpt-6.2-sol"', cfg_txt)
        self.assertIn('base_url = "https://relay-direct.example.net/v1"', cfg_txt)
        self.assertIn('model_catalog_json =', cfg_txt)
        self.assertIn("requires_openai_auth = true", cfg_txt)
        self.assertIn("supports_websockets = false", cfg_txt)
        self.assertNotIn("127.0.0.1:18766", cfg_txt)
        self.assertNotIn("experimental_bearer_token", cfg_txt)
        self.assertIn("[mcp_servers.exa]", cfg_txt)

        # Verify generated model catalog exposes configurable reasoning levels even when models_cache has only "none"
        (codex_dir / "models_cache.json").write_text(json.dumps({
            "models": [{
                "slug": "gpt-6.3-astra",
                "display_name": "gpt-6.3-astra",
                "default_reasoning_level": "none",
                "supported_reasoning_levels": [{"effort": "none", "description": "none"}],
                "supports_reasoning_effort_updates": False,
                "experimental_supported_tools": [],
                "input_modalities": ["text"],
            }]
        }), encoding="utf-8")

        # 3. Change direct model cleanly without enabling split routing
        with contextlib.redirect_stdout(io.StringIO()):
            cli.codex_main(["direct-model", "gpt-6.3-astra"])
        self.assertIn('model = "gpt-6.3-astra"', (codex_dir / "config.toml").read_text(encoding="utf-8"))
        self.assertEqual(cli.gui_state()["codex"]["direct_model"], "gpt-6.3-astra")
        cat_data = json.loads(Path(cli.codex_catalog_path()).read_text(encoding="utf-8"))
        m_entry = next(m for m in cat_data["models"] if m["slug"] == "gpt-6.3-astra")
        efforts = [e["effort"] for e in m_entry["supported_reasoning_levels"]]
        self.assertEqual(efforts, ["low", "medium", "high", "xhigh", "max", "ultra"])
        self.assertTrue(m_entry["supports_reasoning_effort_updates"])
        self.assertIn("image", m_entry["input_modalities"])

        # 4. Switch back to official without specifying a profile name -> auto-restores backed-up official OAuth!
        with contextlib.redirect_stdout(io.StringIO()):
            cli.codex_main(["use", "official"])
        auth_restored = json.loads((codex_dir / "auth.json").read_text(encoding="utf-8"))
        self.assertEqual(auth_restored["tokens"]["access_token"], "official-access-tok-123")
        cfg_off = (codex_dir / "config.toml").read_text(encoding="utf-8")
        self.assertNotIn('model_provider = "custom"', cfg_off)
        self.assertNotIn("model_catalog_json", cfg_off)
        self.assertEqual(cli.gui_state()["codex"]["active_mode"], "official")

    def test_agy_neon1_mapping_and_model_picker_injection(self):
        """Antigravity bridge injects relay-only models like gemini-4-neon1 into fetchAvailableModels,
        labels them with [provider], routes gemini-4-neon-* to native gemini-4-neon1, and supports pinning."""
        models = ["gemini-4-carbon", "gemini-4-neon", "gemini-4-neon1"]
        # 1. Mapping prefers native numbered variant gemini-4-neon1 over bare gemini-4-neon
        self.assertEqual(cli.agy_map_model("gemini-4-neon1", models, "gemini-4-carbon"), "gemini-4-neon1")
        self.assertEqual(cli.agy_map_model("gemini-4-neon-xhigh", models, "gemini-4-neon"), "gemini-4-neon1")
        self.assertEqual(cli.agy_map_model("gemini-4-neon-high", models, "gemini-4-carbon"), "gemini-4-neon1")
        self.assertEqual(cli.agy_map_model("gemini-4-neon", models, "gemini-4-carbon"), "gemini-4-neon")
        self.assertEqual(cli.agy_map_model("gemini-4-carbon-high", models, "gemini-4-neon1"), "gemini-4-carbon")
        self.assertEqual(cli.agy_best_model(["gemini-4-neon", "gemini-4-neon1"]), "gemini-4-neon1")

        # 2. agy_rewrite_models injects gemini-4-neon1 at the top, tags relay models, leaves Claude untouched
        raw = {
            "models": {
                "gemini-4-neon-xhigh": {
                    "displayName": "Gemini 4 Neon (XHigh)",
                    "modelProvider": "MODEL_PROVIDER_GOOGLE",
                    "model": "gemini-4-neon-xhigh",
                    "modelOrAlias": {"model": "MODEL_PLACEHOLDER_NEON"},
                    "thinkingLevel": 100,
                    "supportsImages": True,
                    "quotaInfo": {"remainingFraction": 0.3},
                },
                "gemini-4-carbon-disabled": {
                    "displayName": "Gemini 4 Carbon (Paid Pro)",
                    "modelProvider": "MODEL_PROVIDER_GOOGLE",
                    "disabled": True,
                    "tagTitle": "Paid Pro",
                    "quotaInfo": {"remainingFraction": 0},
                },
                "claude-sonnet-4-5": {
                    "displayName": "Claude Sonnet 4.5",
                    "modelProvider": "MODEL_PROVIDER_ANTHROPIC",
                    "quotaInfo": {"remainingFraction": 0.9},
                },
            },
            "defaultAgentModelId": "gemini-4-neon-xhigh",
            "agentModelSorts": [
                {"displayName": "Default", "groups": [
                    {"modelIds": ["gemini-4-neon-xhigh", "gemini-4-carbon-disabled", "claude-sonnet-4-5"]}
                ]}
            ],
        }
        out = cli.agy_rewrite_models(json.loads(json.dumps(raw)), models,
                                     prov_name="agentrouter", default_model="gemini-4-neon1")
        self.assertIn("gemini-4-neon1", out["models"])
        self.assertIn("gemini-4-carbon-high", out["models"])
        self.assertEqual(out["models"]["gemini-4-neon1"]["displayName"], "Gemini 4 Neon1 [agentrouter]")
        self.assertEqual(out["models"]["gemini-4-neon1"]["model"], "gemini-4-neon1")
        # Enum inside modelOrAlias must NOT be clobbered
        self.assertEqual(out["models"]["gemini-4-neon1"]["modelOrAlias"]["model"], "MODEL_PLACEHOLDER_NEON")
        self.assertEqual(out["models"]["gemini-4-neon-xhigh"]["displayName"],
                         "Gemini 4 Neon (XHigh) [agentrouter → gemini-4-neon1]")
        self.assertEqual(out["models"]["gemini-4-carbon-high"]["displayName"],
                         "Gemini 4 Carbon (High) [agentrouter]")
        self.assertEqual(out["models"]["claude-sonnet-4-5"]["displayName"], "Claude Sonnet 4.5")
        group_ids = out["agentModelSorts"][0]["groups"][0]["modelIds"]
        self.assertEqual(group_ids[0], "gemini-4-neon1")
        self.assertEqual(out["defaultAgentModelId"], "gemini-4-neon1")

        # 3. Pinning overrides even carbon display tag & defaultAgentModelId
        out_pin = cli.agy_rewrite_models(json.loads(json.dumps(raw)), models,
                                         prov_name="agentrouter", default_model="gemini-4-neon1",
                                         pin_model="gemini-4-neon1")
        self.assertEqual(out_pin["models"]["gemini-4-carbon-high"]["displayName"],
                         "Gemini 4 Carbon (High) [agentrouter → gemini-4-neon1]")
        self.assertEqual(out_pin["defaultAgentModelId"], "gemini-4-neon1")

        # 4. Empty relay models clearly tag warning in picker
        out_empty = cli.agy_rewrite_models(json.loads(json.dumps(raw)), [], prov_name="agentrouter2")
        self.assertIn("无可用Gemini", out_empty["models"]["gemini-4-neon-xhigh"]["displayName"])

    def test_agy_model_pin_cli_and_gui_state(self):
        """ccauth agy model <prov> <model|auto> updates provider pin_model and gui_state."""
        with contextlib.redirect_stdout(io.StringIO()):
            cli.acmd_add("relay-neon", "https://relay.example.com", "sk-test-neon-9999",
                         models=["gemini-4-carbon", "gemini-4-neon", "gemini-4-neon1"], force=True)
            cli.agy_main(["model", "relay-neon", "gemini-4-neon1"])
        st = cli.gui_state()
        p = next(x for x in st["agy"]["providers"] if x["name"] == "relay-neon")
        self.assertEqual(p["pin_model"], "gemini-4-neon1")
        self.assertEqual(p["default_model"], "gemini-4-neon1")

        with contextlib.redirect_stdout(io.StringIO()):
            cli.agy_main(["model", "relay-neon", "auto"])
        st2 = cli.gui_state()
        p2 = next(x for x in st2["agy"]["providers"] if x["name"] == "relay-neon")
        self.assertIsNone(p2["pin_model"])

    def test_collab_uses_genuine_local_agy_and_codex_clis_without_spoofing(self):
        """ccauth collab invokes the real local agy CLI (via documented GEMINI_API_KEY +
        GOOGLE_GEMINI_BASE_URL + customModelsConfig) and real local codex exec CLI (via
        documented model_providers), with zero codex_cli_rs UA spoofing in collab."""
        src = Path(cli.__file__).read_text(encoding="utf-8")
        collab_start = src.index("COLLAB_LEAD_ZH =")
        collab_end = src.index("def collab_main(")
        self.assertNotIn("codex_cli_rs", src[collab_start:collab_end])

        # Setup station + agy provider with gemini-4-neon1 + collab config
        with contextlib.redirect_stdout(io.StringIO()):
            cli.acmd_add("ar-test", "https://ar.example.invalid", "sk-ar-secret-1234",
                         models=["gemini-4-neon1"], force=True)
        st = cli.collab_state()
        st.update({"enabled": True, "lead": "claude", "provider": "ar-test",
                   "codex_provider": "ar-test", "idea_model": "gemini-4-neon1",
                   "defender": "gpt-6.2-astra"})
        cli.collab_state_save(st)
        cli.collab_write_blocks(True)

        claude_md = (self.home / ".claude" / "CLAUDE.md").read_text(encoding="utf-8")
        self.assertIn("官方 `agy`", claude_md)
        self.assertIn("官方 `codex exec`", claude_md)
        self.assertIn("不伪造任何第三方客户端身份", claude_md)

        # Fake agy CLI verifying documented env vars + customModelsConfig
        fake_agy = program(
            self.home / "fake_agy.py",
            "import json, os, sys\n"
            "args = sys.argv[1:]\n"
            "cfg = json.loads(args[args.index('--settings') + 1])\n"
            "assert cfg['modelProvider'] == 'gemini'\n"
            "cm = cfg['customModelsConfig']['customModels']\n"
            "entry = next(iter(cm.values()))\n"
            "assert entry['modelName'] == 'gemini-api://gemini-4-neon1'\n"
            "assert os.environ['GEMINI_API_KEY'] == 'sk-ar-secret-1234'\n"
            "assert os.environ['GOOGLE_GEMINI_BASE_URL'] == 'https://ar.example.invalid'\n"
            "assert 'CLOUD_CODE_URL' not in os.environ\n"
            "assert os.path.exists('collab_input.md')\n"
            "print(json.dumps({'response': 'Mock agy CLI ideas OK', 'usage': {'input_tokens': 10, 'output_tokens': 5}}))\n",
        )

        # Fake codex CLI verifying documented model_providers + read-only sandbox + -o output
        fake_codex = program(
            self.home / "fake_codex.py",
            "import os, sys\n"
            "args = sys.argv[1:]\n"
            "assert args[0] == 'exec'\n"
            "assert args[args.index('-s') + 1] == 'read-only'\n"
            "assert args[args.index('-m') + 1] == 'gpt-6.2-astra'\n"
            "assert os.environ['CCAUTH_COLLAB_KEY'] == 'sk-ar-secret-1234'\n"
            "out_path = args[args.index('-o') + 1]\n"
            "prompt = sys.stdin.read()\n"
            "assert 'Theorem 1' in prompt\n"
            "open(out_path, 'w', encoding='utf-8').write('Mock codex exec defense OK\\n')\n",
        )

        bg = self.home / "bg.md"
        bg.write_text("Theorem 1: sample proposition.\n", encoding="utf-8")
        ideas_out = self.home / "ideas.md"
        defend_out = self.home / "defend.md"

        with unittest.mock.patch.object(cli, "_find_agy_binary", return_value=str(fake_agy)), \
                unittest.mock.patch.object(cli, "_find_codex_binary", return_value=str(fake_codex)), \
                contextlib.redirect_stdout(io.StringIO()):
            cli.collab_call("ideas", [str(bg)], str(ideas_out), None)
            cli.collab_audit_or_defend("defend", [str(bg)], str(defend_out))

        self.assertIn("Mock agy CLI ideas OK", ideas_out.read_text(encoding="utf-8"))
        self.assertIn("Mock codex exec defense OK", defend_out.read_text(encoding="utf-8"))

    def test_sub2api_v1_and_legacy_checkin_support(self):
        """Sub2API check-in auto-supports both modern /api/v1/check-in (e.g. Qingxiang v0.2.x)
        and legacy /api/checkin endpoints, preserving existing API keys and recording balance."""
        checked = {"v1": False, "legacy": False}

        class Sub2Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def _send(self, code, obj):
                raw = json.dumps(obj).encode("utf-8")
                self.send_response(code)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(raw)))
                self.end_headers()
                self.wfile.write(raw)

            def do_POST(self):
                n = int(self.headers.get("Content-Length") or 0)
                body = json.loads(self.rfile.read(n) or b"{}") if n else {}
                if self.path == "/v1site/api/v1/auth/login" or self.path == "/legacysite/api/v1/auth/login":
                    if body.get("email") == "u@example.com" and body.get("password") == "pw123":
                        return self._send(200, {"code": 0, "data": {"access_token": "tok-abc", "expires_in": 3600}})
                    return self._send(401, {"code": 401, "message": "bad creds"})
                if self.path == "/v1site/api/v1/check-in":
                    if self.headers.get("Authorization") != "Bearer tok-abc":
                        return self._send(401, {"code": "UNAUTHORIZED"})
                    checked["v1"] = True
                    return self._send(200, {"code": 0, "data": {
                        "already_checked_in": False,
                        "reward_amount": 1.5,
                        "koi_win": {"won": True, "amount": 2.0},
                    }})
                if self.path == "/legacysite/api/checkin":
                    checked["legacy"] = True
                    return self._send(200, {"code": 0, "data": {"amount": 0.8}})
                return self._send(404, {"code": 404, "message": "not found"})

            def do_GET(self):
                if self.headers.get("Authorization") != "Bearer tok-abc":
                    return self._send(401, {"code": "UNAUTHORIZED"})
                if self.path == "/v1site/api/v1/check-in/status":
                    return self._send(200, {"code": 0, "data": {
                        "enabled": True,
                        "checked_in_today": checked["v1"],
                        "today_reward": 3.5 if checked["v1"] else 1.5,
                        "balance": 53.5 if checked["v1"] else 50.0,
                    }})
                if self.path == "/legacysite/api/checkin/status":
                    return self._send(200, {"code": 0, "data": {
                        "can_checkin": not checked["legacy"],
                        "balance": 10.8 if checked["legacy"] else 10.0,
                        "next_reset_at": "2026-12-15T00:00:00Z",
                    }})
                return self._send(404, {"code": 404, "message": "not found"})

        srv = ThreadingHTTPServer(("127.0.0.1", 0), Sub2Handler)
        t = threading.Thread(target=srv.serve_forever, daemon=True)
        t.start()
        try:
            base = f"http://127.0.0.1:{srv.server_address[1]}"
            # 1. Modern Sub2API v0.2.x (/api/v1/check-in) preserving existing API key
            cli.station_save("qx-v1", url=base + "/v1site", key="sk-qx-existing-key-1234", checkin_mode="none")
            cli.station_save("qx-v1", checkin_mode="sub2api", username="u@example.com", password="pw123")
            self.assertEqual(cli.station_read("qx-v1")["key"], "sk-qx-existing-key-1234")
            status, got, bal, _rst = cli.agy_sub2api_checkin("qx-v1")
            self.assertEqual(status, "done")
            self.assertAlmostEqual(got, 3.5)
            self.assertAlmostEqual(bal, 53.5)
            # Second call same day reports already checked in
            status2, got2, bal2, _rst2 = cli.agy_sub2api_checkin("qx-v1")
            self.assertEqual(status2, "already")
            self.assertAlmostEqual(got2, 3.5)
            self.assertAlmostEqual(bal2, 53.5)

            # 2. Legacy Sub2API (/api/checkin) auto-fallback on 404
            cli.station_save("sub2-old", url=base + "/legacysite", checkin_mode="sub2api",
                             username="u@example.com", password="pw123")
            st_old, got_old, bal_old, rst_old = cli.agy_sub2api_checkin("sub2-old")
            self.assertEqual(st_old, "done")
            self.assertAlmostEqual(got_old, 0.8)
            self.assertAlmostEqual(bal_old, 10.8)
            self.assertEqual(rst_old, "2026-12-15T00:00:00Z")
        finally:
            srv.shutdown()
            srv.server_close()

    def test_responses_sse_early_stop_on_output_delta_and_keepalive_timeout(self):
        """Streaming /v1/responses probes succeed immediately once real output_text.delta tokens
        arrive (even if the relay holds the SSE stream open), while keep-alive-only hangs still time out."""
        def stream_then_hang(w):
            try:
                w.write(b": keep-alive\n\n")
                w.write(b'event: response.created\ndata: {"type":"response.created","response":{"id":"r1"}}\n\n')
                w.write(b'event: response.output_text.delta\ndata: {"type":"response.output_text.delta","delta":"def two_sum(nums, target):"}\n\n')
                w.flush()
                # Simulate a relay that never closes the SSE stream or takes >30s to finish
                for _ in range(40):
                    time.sleep(0.1)
                    w.write(b": keep-alive\n\n")
                    w.flush()
            except OSError:
                pass

        def keepalive_only(w):
            try:
                for _ in range(40):
                    w.write(b": keep-alive\n\n")
                    w.flush()
                    time.sleep(0.05)
            except OSError:
                pass

        def answer(path, body):
            if body is None:
                return 200, catalog("gpt-6.3-astra", "gpt-6-hang")
            if body.get("model") == "gpt-6.3-astra":
                return 200, stream_then_hang
            return 200, keepalive_only

        root, _ = self.relay(answer)
        self.save("sub2-stream", root)
        with patch.object(cli, "PROBE_TIMEOUT", 0.5):
            rows, _ = self.probe(targets=["gpt-6.3-astra", "gpt-6-hang"])
        by_m = {r["model"]: r for r in rows}
        self.assertIs(by_m["gpt-6.3-astra"]["available"], True)
        self.assertLess(by_m["gpt-6.3-astra"]["elapsed_ms"], 1500)
        self.assertIs(by_m["gpt-6-hang"]["available"], False)
        self.assertEqual(by_m["gpt-6-hang"]["reason"], "请求超时")

    @unittest.skipIf(os.name == "nt", "Chrome keeps no such lock files on Windows")
    def test_chrome_stale_lock_cleanup_and_transient_playwright_errors(self):
        prof = self.store / "agy" / "browser" / "test-prof"
        prof.mkdir(parents=True)

        # 1. Dead PID SingletonLock + Socket + Cookie are cleaned up.
        (prof / "SingletonLock").symlink_to("test-host-99999999")
        (prof / "SingletonSocket").write_text("")
        (prof / "SingletonCookie").symlink_to("123456")
        self.assertTrue(cli._cleanup_stale_chrome_locks(str(prof), wait_s=0))
        self.assertFalse(os.path.lexists(prof / "SingletonLock"))
        self.assertFalse(os.path.lexists(prof / "SingletonSocket"))
        self.assertFalse(os.path.lexists(prof / "SingletonCookie"))

        # 2. Live non-Chromium PID (recycled PID, e.g. this Python process) is also treated as stale.
        (prof / "SingletonLock").symlink_to(f"test-host-{os.getpid()}")
        self.assertTrue(cli._cleanup_stale_chrome_locks(str(prof), wait_s=0))
        self.assertFalse(os.path.lexists(prof / "SingletonLock"))

        # 3. Live Chromium PID is preserved and NOT deleted.
        (prof / "SingletonLock").symlink_to("test-host-424242")
        with patch.object(cli, "_pid_is_live_chromium", return_value=True):
            self.assertFalse(cli._cleanup_stale_chrome_locks(str(prof), wait_s=0.05))
        self.assertTrue(os.path.lexists(prof / "SingletonLock"))

        # 4. Playwright ERR_TIMED_OUT and timeout exceeded are recognized as transient network errors.
        self.assertTrue(cli._transient_net_error(
            RuntimeError("cannot open the site: Page.goto: net::ERR_TIMED_OUT at https://example.invalid/api/status")))
        self.assertTrue(cli._transient_net_error(
            RuntimeError("cannot open the site: Page.goto: Timeout 60000ms exceeded.")))
        self.assertFalse(cli._transient_net_error(RuntimeError("login failed: invalid password")))

    def test_browser_station_live_balance_clears_waf_error_and_respects_fresh_window(self):
        cli.station_save("any-test", url="https://any.example.invalid", key=KEY,
                         checkin_mode="browser", username="alice", user_id="42", access_token="tok123")
        # Seed a stale WAF failure like [刷新失败] on an existing cached balance.
        cli.station_record_balance("any-test", left=1500.0)
        cli.station_record_balance("any-test", err="站点要求浏览器校验")
        self.assertEqual(cli.station_saved_balance("any-test")["error"], "站点要求浏览器校验")

        browser_opens = []

        class FakeBrowser:
            def __init__(self, url, profile, state=None):
                browser_opens.append((url, profile))

            def __enter__(self):
                return self

            def __exit__(self, *exc):
                return False

            def fetch(self, path, method="GET", headers=None, body=None):
                self.last_headers = headers
                if path == "/api/user/self":
                    return 200, json.dumps({
                        "success": True,
                        "data": {"id": 42, "quota": int(1625.5 * 500000), "used_quota": int(1294.5 * 500000)},
                    })
                return 404, "{}"

        with patch.object(cli, "AgyBrowser", FakeBrowser), \
             patch.object(cli, "agy_key_usage", side_effect=AssertionError("plain HTTP should not run")), \
             patch.object(cli, "agy_quota_of", side_effect=AssertionError("plain HTTP should not run")):
            res = cli.station_query_balance("any-test")
            self.assertEqual(len(browser_opens), 1)
            self.assertAlmostEqual(res["left"], 1625.5)
            self.assertAlmostEqual(res["used"], 1294.5)
            self.assertIsNone(res["error"])

            # Fresh window skips reopening Chrome right after a successful check-in/query.
            res2 = cli.station_query_balance("any-test", fresh_window=600)
            self.assertEqual(len(browser_opens), 1)
            self.assertAlmostEqual(res2["left"], 1625.5)

        # When live browser query fails, error is recorded truthfully while preserving last known balance.
        with patch.object(cli, "agy_browser_balance", side_effect=RuntimeError("the login has expired")), \
             patch.object(cli, "agy_key_usage", side_effect=RuntimeError("站点要求浏览器校验")), \
             patch.object(cli, "agy_quota_of", return_value=(None, None, "站点要求浏览器校验")):
            res3 = cli.station_query_balance("any-test")
            self.assertAlmostEqual(res3["left"], 1625.5)
            self.assertIn("login has expired", res3["error"])

    def test_station_secret_and_credentials_for_quick_login(self):
        # Key-only station (mode=none) can also store & reveal website login username/password for quick login.
        cli.station_save("quick-site", url="https://quick.example.invalid", key=KEY,
                         checkin_mode="none", username="me@example.invalid", password="pw-secret-99")
        info = cli.station_read("quick-site")
        self.assertEqual(info["checkin_mode"], "none")
        self.assertEqual(info["username"], "me@example.invalid")
        self.assertEqual(info["password"], "pw-secret-99")
        self.assertTrue(cli.agy_site_is_key("quick-site"))

        # gui_state exposes has_password=True without leaking plaintext password or key.
        ui_st = next(x for x in cli.gui_state()["stations"] if x["name"] == "quick-site")
        self.assertIs(ui_st["has_password"], True)
        self.assertNotIn("pw-secret-99", json.dumps(ui_st))
        self.assertNotIn(KEY, json.dumps(ui_st))

        # station secret <name> returns JSON with url, username, password, key on demand.
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            cli.station_main(["secret", "quick-site"])
        sec = json.loads(buf.getvalue())
        self.assertEqual(sec["url"], "https://quick.example.invalid")
        self.assertEqual(sec["username"], "me@example.invalid")
        self.assertEqual(sec["password"], "pw-secret-99")
        self.assertEqual(sec["key"], KEY)

        # Clearing password removes it cleanly while keeping url/key/username.
        cli.station_save("quick-site", clear_password=True)
        self.assertEqual(cli.station_read("quick-site")["password"], "")
        self.assertEqual(cli.station_read("quick-site")["key"], KEY)

    def test_upstream_channel_402_with_positive_balance_continues_probing(self):
        def answer(path, body):
            if body is None:
                return 200, catalog("deepseek-exhausted", "grok-ok", "minimax-ok")
            model = body.get("model") or ""
            if model == "deepseek-exhausted":
                return 402, {"error": {"message": "Payment Required: You have exhausted your budget.",
                                       "code": "credit_balance_exhausted"}}
            return 200, CHAT_OK

        root, _ = self.relay(answer)
        cli.station_save("multi-up", url=root, key=KEY, checkin_mode="none")
        cli.station_record_balance("multi-up", left=341.83)
        rows, _ = self.probe("multi-up", all_catalog=True)
        by_m = {r["model"]: r for r in rows}
        self.assertIs(by_m["deepseek-exhausted"]["available"], False)
        self.assertEqual(by_m["deepseek-exhausted"]["reason"], "上游渠道额度不足")
        self.assertIs(by_m["grok-ok"]["available"], True)
        self.assertIs(by_m["minimax-ok"]["available"], True)

    def test_blind_fingerprint_swap_downgrade_and_nerf_detection(self):
        # 1. Sequence shape rejects sorted / PRNG-like sequence and accepts LLM-like alternating sequence.
        sorted_seq = list(range(1, 301))
        self.assertFalse(cli.lmfpd_sequence_shape([sorted_seq])["model_like"])
        llm_seq = [((i * 73) % 150 + 1) if i % 2 == 0 else (200 + (i * 59) % 150) for i in range(300)]
        self.assertTrue(cli.lmfpd_sequence_shape([llm_seq])["model_like"])
        self.assertEqual(len(cli.lmfpd_parse_numbers("intro text: " + ", ".join(map(str, llm_seq)))), 300)

        # 2. Claim match distinguishes exact match, tier downgrade (doped flash/hydrogen), and cross-vendor swap.
        mock_rank_match = [
            {"rank": 1, "model": "gpt-6.3-astra", "display_name": "gpt-6.3-astra", "family": "gpt", "family_name": "GPT", "score": 3.4, "probability": 0.91},
            {"rank": 2, "model": "gpt-6.2-astra", "display_name": "gpt-6.2-astra", "family": "gpt", "family_name": "GPT", "score": 2.8, "probability": 0.06},
        ]
        self.assertEqual(cli.lmfpd_evaluate_claim_match(mock_rank_match, "gpt-6.3-astra", 3)["status"], "match")

        mock_rank_down = [
            {"rank": 1, "model": "gemini-4-hydrogen", "display_name": "gemini-4-hydrogen", "family": "gemini", "family_name": "Gemini", "score": 3.5, "probability": 0.82},
            {"rank": 12, "model": "gemini-4-neon", "display_name": "gemini-4-neon", "family": "gemini", "family_name": "Gemini", "score": 1.1, "probability": 0.01},
        ]
        self.assertEqual(cli.lmfpd_evaluate_claim_match(mock_rank_down, "gemini-4-neon1", 3)["status"], "tier_downgrade")

        mock_rank_swap = [
            {"rank": 1, "model": "deepseek-v4.1-flash", "display_name": "deepseek-v4.1-flash", "family": "deepseek", "family_name": "DeepSeek", "score": 3.6, "probability": 0.88},
            {"rank": 25, "model": "gpt-6.3-astra", "display_name": "gpt-6.3-astra", "family": "gpt", "family_name": "GPT", "score": -0.2, "probability": 0.0},
        ]
        self.assertEqual(cli.lmfpd_evaluate_claim_match(mock_rank_swap, "gpt-6.3-astra", 3)["status"], "cross_vendor_sub")

        # Regression: cross-vendor Top 1 with same-vendor #2 must NEVER be labeled "同厂近亲 / Qwen 家族一致".
        mock_rank_cross_top1 = [
            {"rank": 1, "model": "qwen3.8-omni-flash", "display_name": "qwen3.8-omni-flash", "family": "qwen", "family_name": "Qwen", "score": 2.52, "probability": None},
            {"rank": 2, "model": "gemini-4-carbon", "display_name": "gemini-4-carbon", "family": "gemini", "family_name": "Gemini", "score": 2.03, "probability": None},
            {"rank": 11, "model": "gemini-4-neon", "display_name": "gemini-4-neon", "family": "gemini", "family_name": "Gemini", "score": 1.31, "probability": None},
        ]
        verdict_no_sig = cli.lmfpd_evaluate_claim_match(mock_rank_cross_top1, "gemini-4-neon", 1, sig_kind="")
        self.assertEqual(verdict_no_sig["status"], "warn_mismatch")
        self.assertNotIn("同厂近亲", verdict_no_sig["label"])
        self.assertNotIn("Qwen 家族一致", verdict_no_sig["summary"])
        self.assertIn("非 Gemini 家族", verdict_no_sig["summary"])
        verdict_tink = cli.lmfpd_evaluate_claim_match(mock_rank_cross_top1, "gemini-4-neon", 1, sig_kind="tink")
        self.assertEqual(verdict_tink["status"], "warn_mismatch")
        self.assertEqual(verdict_tink["label"], "单题波动")
        self.assertIn("原生签名 tink 已确认 Gemini 后端", verdict_tink["summary"])
        self.assertNotIn("同厂近亲", verdict_tink["summary"])

        # 3. Degradation signals flag echoed model downgrade, signature mismatch, and zero-thinking flagship.
        flags, lbl = cli._probe_degradation_signals("gemini-4-neon", {
            "response_model": "gemini-3.5-flash", "out_tokens": 420, "think_tokens": 0,
            "has_usage_breakdown": True, "decode_tps": 230.0, "sig_kind": "anthropic",
        })
        self.assertIn("model_echo_downgrade", flags)
        self.assertIn("sig_mismatch", flags)
        self.assertIn("flash_speed", flags)
        self.assertIn("回传模型降档", lbl)

        # 4. End-to-end probe records fingerprint + nerf summary in probe.json and gui_state without hitting network CDN.
        num_text = ", ".join(str(x) for x in llm_seq)

        def answer(path, body):
            if body is None:
                return 200, catalog("gemini-4-neon")
            return 200, {
                "modelVersion": "gemini-3.5-flash",
                "candidates": [{"content": {"parts": [{"text": num_text, "thoughtSignature": "sig123"}]}}],
                "usageMetadata": {"candidatesTokenCount": 420, "thoughtsTokenCount": 0, "totalTokenCount": 520},
            }

        root, _ = self.relay(answer)
        cli.station_save("fp-station", url=root, key=KEY, checkin_mode="none")
        fake_fp = {
            "status": "match", "label": "指纹吻合", "summary": "mock match",
            "samples": 1, "submitted": 1, "parsed_numbers": 300, "total_models": 83,
            "top1_model": "gemini-4-neon", "top1_display": "gemini-4-neon",
            "top1_family": "Gemini", "top1_score": 3.45, "top1_prob": None, "claim_rank": 1,
            "top3": [{"rank": 1, "model": "gemini-4-neon", "display_name": "gemini-4-neon", "family": "Gemini", "score": 3.45, "prob": None}],
        }
        with patch.object(cli, "lmfpd_analyze_outputs", return_value=dict(fake_fp)):
            rows, table = self.probe("fp-station", targets=["gemini-4-neon"])
        self.assertIn("指纹/降智", table)
        r = rows[0]
        self.assertIs(r["available"], True)
        fp = r["fingerprint"]
        self.assertEqual(fp["status"], "tier_downgrade")
        self.assertEqual(fp["label"], "回传降档")
        self.assertEqual(fp["sig_kind"], "tink")
        self.assertIn("model_echo_downgrade", fp["nerf_flags"])
        st_ui = next(x for x in cli.gui_state()["stations"] if x["name"] == "fp-station")
        self.assertEqual(st_ui["model_fingerprints"]["gemini-4-neon"]["label"], "回传降档")

    def test_strict_codex_relay_403_falls_back_to_genuine_codex_cli(self):
        # Relay rejects direct curl with HTTP 403 "only allows Codex official clients", while genuine `codex exec` works.
        bin_dir = self.home / ".local" / "bin"
        bin_dir.mkdir(parents=True, exist_ok=True)
        llm_seq = [((i * 73) % 150 + 1) if i % 2 == 0 else (200 + (i * 59) % 150) for i in range(300)]
        num_text = ", ".join(str(x) for x in llm_seq)
        program(
            bin_dir / "codex",
            "import json, os, pathlib, sys\n"
            "if '--version' in sys.argv:\n"
            "    print('codex-cli 0.177.4'); sys.exit(0)\n"
            "chome = pathlib.Path(os.environ['CODEX_HOME'])\n"
            "assert json.loads((chome / 'auth.json').read_text(encoding='utf-8'))['OPENAI_API_KEY'] == " + repr(KEY) + "\n"
            "cfg = (chome / 'config.toml').read_text(encoding='utf-8')\n"
            "assert 'gpt-6.3-astra' in cfg and 'supports_websockets = false' in cfg\n"
            "out_idx = sys.argv.index('-o') + 1\n"
            "pathlib.Path(sys.argv[out_idx]).write_text(" + repr(num_text) + ", encoding='utf-8')\n"
            "print(json.dumps({'type': 'turn.completed', 'usage': {'output_tokens': 850}}))\n",
        )

        def answer(path, body):
            if body is None:
                return 200, catalog("gpt-6.3-astra", "gpt-6.2-sol")
            if body.get("model") == "gpt-6.3-astra":
                # Mimic Sub2API mixing JSON error + SSE response.failed frame on HTTP 403.
                return 403, (
                    b'{"error":{"message":"This account only allows Codex official clients","type":"forbidden_error"}}'
                    b'event: response.failed\ndata: {"type":"response.failed","response":{"status":"failed"}}\n\n'
                )
            return 404, {"error": {"code": "model_not_found", "message": "Model not available"}}

        root, _ = self.relay(answer)
        cli.station_save("strict-codex", url=root, key=KEY, checkin_mode="none")
        fake_fp = {
            "status": "match", "label": "指纹吻合", "summary": "mock match",
            "samples": 1, "submitted": 1, "parsed_numbers": 300, "total_models": 83,
            "top1_model": "gpt-6.3-astra", "top1_display": "gpt-6.3-astra",
            "top1_family": "GPT", "top1_score": 3.21, "top1_prob": None, "claim_rank": 1,
            "top3": [],
        }
        with patch.dict(os.environ, {"PATH": str(bin_dir) + os.pathsep + os.environ.get("PATH", "")}), \
             patch.object(cli, "lmfpd_analyze_outputs", return_value=dict(fake_fp)):
            rows, _ = self.probe("strict-codex", targets=["gpt-6.3-astra", "gpt-6.2-sol"])
        by_m = {r["model"]: r for r in rows}
        self.assertIs(by_m["gpt-6.3-astra"]["available"], True)
        self.assertEqual(by_m["gpt-6.3-astra"]["endpoint"], "codex exec")
        self.assertEqual(by_m["gpt-6.3-astra"]["fingerprint"]["label"], "指纹吻合")
        self.assertIs(by_m["gpt-6.2-sol"]["available"], False)

    def test_gemini_sse_stream_probe_with_thinking_level_low(self):
        llm_seq = [((i * 73) % 150 + 1) if i % 2 == 0 else (200 + (i * 59) % 150) for i in range(300)]
        full_text = ", ".join(str(x) for x in llm_seq)
        # Deliberately split mid-integer (inside a 3-digit token!) to verify SSE coalescing never chops digits.
        cut = full_text.find("259") + 1
        self.assertGreater(cut, 1)
        half1 = full_text[:cut]
        half2 = full_text[cut:]
        seen = []

        def sse_writer(w):
            c1 = {"candidates": [{"content": {"role": "model", "parts": [{"text": half1, "thoughtSignature": "tink1"}]}}],
                  "modelVersion": "gemini-4-neon"}
            c2 = {"candidates": [{"content": {"role": "model", "parts": [{"text": half2}]}, "finishReason": "STOP"}],
                  "usageMetadata": {"candidatesTokenCount": 900, "thoughtsTokenCount": 1200, "totalTokenCount": 2200},
                  "modelVersion": "gemini-4-neon"}
            w.write(b"data: " + json.dumps(c1).encode() + b"\n\n")
            w.flush()
            w.write(b"data: " + json.dumps(c2).encode() + b"\n\n")
            w.flush()

        def answer(path, body):
            if body is None:
                return 200, catalog("gemini-4-neon")
            seen.append((path, body))
            if ":streamGenerateContent?alt=sse" in path:
                return 200, sse_writer
            return 404, {}

        root, _ = self.relay(answer)
        cli.station_save("gem-sse", url=root, key=KEY, checkin_mode="none")
        fake_fp = {
            "status": "match", "label": "指纹吻合", "summary": "mock match",
            "samples": 1, "submitted": 1, "parsed_numbers": 300, "total_models": 83,
            "top1_model": "gemini-4-neon", "top1_display": "gemini-4-neon",
            "top1_family": "Gemini", "top1_score": 3.4, "top1_prob": None, "claim_rank": 1, "top3": [],
        }
        with patch.object(cli, "lmfpd_analyze_outputs", return_value=dict(fake_fp)) as mock_fp:
            rows, _ = self.probe("gem-sse", targets=["gemini-4-neon"])
        self.assertEqual(len(seen), 1)
        self.assertIn(":streamGenerateContent?alt=sse", seen[0][0])
        self.assertEqual(seen[0][1]["generationConfig"]["thinkingConfig"], {"thinkingLevel": "low"})
        # Confirm both SSE chunks merged without inserting newlines inside multi-digit integers.
        passed_outputs = mock_fp.call_args[0][0]
        self.assertEqual(cli.lmfpd_parse_numbers(passed_outputs[0]["text"]), llm_seq)
        self.assertIs(rows[0]["available"], True)
        self.assertEqual(rows[0]["fingerprint"]["sig_kind"], "tink")
        self.assertEqual(rows[0]["fingerprint"]["think_tokens"], 1200)

    def test_codex_fast_mode_probe_echo_billing_ratio_and_rejection(self):
        llm_seq = [((i * 73) % 150 + 1) if i % 2 == 0 else (200 + (i * 59) % 150) for i in range(300)]
        num_text = ", ".join(str(x) for x in llm_seq)
        fake_fp = {
            "status": "match", "label": "指纹吻合", "summary": "mock match",
            "samples": 1, "submitted": 1, "parsed_numbers": 300, "total_models": 83,
            "top1_model": "gpt-6.3-astra", "top1_display": "gpt-6.3-astra",
            "top1_family": "GPT", "top1_score": 3.5, "top1_prob": None, "claim_rank": 1, "top3": [],
        }

        def make_sse(tier, text=num_text, in_tok=42, out_tok=320):
            ev = {
                "type": "response.completed",
                "response": {
                    "id": "r1", "status": "completed", "model": "gpt-6.3-astra", "service_tier": tier,
                    "output": [{"type": "message", "content": [{"type": "output_text", "text": text}]}],
                    "usage": {"input_tokens": in_tok, "output_tokens": out_tok},
                },
            }
            return b"event: response.completed\ndata: " + json.dumps(ev).encode() + b"\n\ndata: [DONE]\n\n"

        # Case A: Explicit service_tier=priority echo -> supported with zero extra standard control call.
        seen_a = []
        def ans_echo(path, body):
            if path == "/v1/models":
                return 200, catalog("gpt-6.3-astra")
            if path == "/v1/responses":
                seen_a.append(body.get("service_tier"))
                tier = "priority" if body.get("service_tier") == "priority" else "default"
                return 200, make_sse(tier)
            return 404, {}
        root_a, _ = self.relay(ans_echo)
        cli.station_save("fast-echo", url=root_a, key=KEY, checkin_mode="none")
        with patch.object(cli, "lmfpd_analyze_outputs", return_value=dict(fake_fp)):
            rows_a, tbl_a = self.probe("fast-echo", targets=["gpt-6.3-astra"])
        row_a = next(r for r in rows_a if r["site"] == "fast-echo")
        self.assertEqual(seen_a, [None, "priority"])
        self.assertEqual(row_a["fingerprint"]["fast_mode"]["status"], "supported")
        self.assertEqual(row_a["fingerprint"]["fast_mode"]["method"], "service_tier_echo")
        self.assertIn("⚡Fast", tbl_a)

        # Case B: Sub2API OAuth contract (always echoes default, but bills 2.0x for priority vs 1.0x for standard).
        cost_b = [1.0]
        def ans_oauth(path, body):
            if path == "/v1/models":
                return 200, catalog("gpt-6.3-astra")
            if path == "/v1/usage":
                return 200, {"usage": {"total": {"cost": round(cost_b[0], 6)}}}
            if path == "/v1/responses":
                is_fast = body.get("service_tier") == "priority"
                cost_b[0] += 0.026512 if is_fast else 0.013256
                return 200, make_sse("default", in_tok=42, out_tok=320)
            return 404, {}
        root_b, _ = self.relay(ans_oauth)
        cli.station_save("fast-oauth", url=root_b, key=KEY + "-b", checkin_mode="none")
        with patch.object(cli, "lmfpd_analyze_outputs", return_value=dict(fake_fp)):
            rows_b, _ = self.probe("fast-oauth", targets=["gpt-6.3-astra"])
        row_b = next(r for r in rows_b if r["site"] == "fast-oauth")
        fm_b = row_b["fingerprint"]["fast_mode"]
        self.assertEqual(fm_b["status"], "supported")
        self.assertEqual(fm_b["method"], "billing_ratio")
        self.assertAlmostEqual(fm_b["cost_ratio"], 2.0, delta=0.05)

        # Case C: Relay accepts priority but ignores it (echoes default & NewAPI bills 1.0x standard).
        usage_c = [10.0]
        def ans_ignored(path, body):
            if path == "/v1/models":
                return 200, catalog("gpt-6.1-sol")
            if path == "/v1/dashboard/billing/usage":
                return 200, {"total_usage": round(usage_c[0], 4)}
            if path == "/v1/responses":
                usage_c[0] += 0.1658
                return 200, make_sse("default", in_tok=42, out_tok=320)
            return 404, {}
        root_c, _ = self.relay(ans_ignored)
        cli.station_save("fast-ignored", url=root_c, key=KEY + "-c", checkin_mode="none")
        with patch.object(cli, "lmfpd_analyze_outputs", return_value=dict(fake_fp)):
            rows_c, _ = self.probe("fast-ignored", targets=["gpt-6.1-sol"])
        row_c = next(r for r in rows_c if r["site"] == "fast-ignored")
        fm_c = row_c["fingerprint"]["fast_mode"]
        self.assertEqual(fm_c["status"], "downgraded")
        self.assertAlmostEqual(fm_c["cost_ratio"], 1.0, delta=0.05)

        # Case D: Relay explicitly rejects service_tier=priority with HTTP 400 -> model still available, Fast unsupported.
        def ans_reject(path, body):
            if path == "/v1/models":
                return 200, catalog("gpt-6.2-sol")
            if path == "/v1/responses":
                if body.get("service_tier") == "priority":
                    return 400, {"error": {"message": "fast mode is not allowed on this channel"}}
                return 200, make_sse("default", in_tok=42, out_tok=320)
            return 404, {}
        root_d, _ = self.relay(ans_reject)
        cli.station_save("fast-reject", url=root_d, key=KEY + "-d", checkin_mode="none")
        with patch.object(cli, "lmfpd_analyze_outputs", return_value=dict(fake_fp)):
            rows_d, _ = self.probe("fast-reject", targets=["gpt-6.2-sol"])
        row_d = next(r for r in rows_d if r["site"] == "fast-reject")
        self.assertIs(row_d["available"], True)
        self.assertEqual(row_d["fingerprint"]["fast_mode"]["status"], "unsupported")
        self.assertEqual(row_d["fingerprint"]["fast_mode"]["method"], "rejected")

        # Verify model-catalog.json advertises Fast tiers for supported station and hides them for rejected station.
        cat_ok = json.loads(Path(cli.codex_write_direct_catalog("fast-oauth", "gpt-6.3-astra")).read_text(encoding="utf-8"))
        self.assertEqual(cat_ok["models"][0]["additional_speed_tiers"], ["fast"])
        self.assertEqual(cat_ok["models"][0]["service_tiers"][0]["id"], "priority")
        cat_no = json.loads(Path(cli.codex_write_direct_catalog("fast-reject", "gpt-6.2-sol")).read_text(encoding="utf-8"))
        self.assertEqual(cat_no["models"][0]["additional_speed_tiers"], [])
        self.assertEqual(cat_no["models"][0]["service_tiers"], [])

    def test_codex_fast_toggle_config_and_direct_passthrough(self):
        root, _ = self.relay(lambda p, b: (200, catalog("gpt-6.3-astra")) if b is None else (200, RESP_OK))
        cli.station_save("fast-relay", url=root, key=KEY, checkin_mode="none")
        with patch.object(cli, "codex_install") as mock_install, \
             patch.object(cli, "codex_router_alive", return_value=False):
            with contextlib.redirect_stdout(io.StringIO()):
                cli.ccmd_use_direct("fast-relay", model="gpt-6.3-astra")
            cfg_off = Path(cli.codex_config_path()).read_text(encoding="utf-8")
            self.assertIn(root + "/v1", cfg_off)
            self.assertNotIn('service_tier = "priority"', cfg_off)
            self.assertIs(cli.gui_state()["codex"]["fast_mode"], False)

            with patch.object(cli, "codex_router_alive", return_value=True):
                with contextlib.redirect_stdout(io.StringIO()):
                    cli.ccmd_fast("on")
            cfg_on = Path(cli.codex_config_path()).read_text(encoding="utf-8")
            self.assertIn(cli.CODEX_ROUTER_URL, cfg_on)
            self.assertIn('service_tier = "priority"', cfg_on)
            self.assertIs(cli.gui_state()["codex"]["fast_mode"], True)
            mock_install.assert_called_with(True)

            with contextlib.redirect_stdout(io.StringIO()):
                cli.ccmd_fast("off")
            cfg_restored = Path(cli.codex_config_path()).read_text(encoding="utf-8")
            self.assertIn(root + "/v1", cfg_restored)
            self.assertNotIn('service_tier = "priority"', cfg_restored)
            self.assertIs(cli.gui_state()["codex"]["fast_mode"], False)
            mock_install.assert_called_with(False)

    def test_agy_keychain_unified_and_legacy_accounts(self):
        # Simulate macOS keychain containing only the new "antigravity-unified" account (legacy "antigravity" removed).
        unified_blob = "go-keyring-base64:" + base64.b64encode(
            json.dumps({"id_token_email": "user@example.invalid", "unified": True}).encode()
        ).decode()
        legacy_blob = "go-keyring-base64:" + base64.b64encode(
            json.dumps({"id_token_email": "old@example.invalid"}).encode()
        ).decode()
        kc_store = {"antigravity-unified": unified_blob}

        def fake_run(cmd, input=None, **kwargs):
            class Res:
                def __init__(self, rc, out=""):
                    self.returncode = rc
                    self.stdout = out
            if cmd[0] == "security" and len(cmd) >= 6 and cmd[1] == "find-generic-password":
                acct = cmd[cmd.index("-a") + 1]
                val = kc_store.get(acct)
                return Res(0, val + "\n") if val is not None else Res(44, "")
            if cmd[0] == "security" and cmd[1] == "-i" and input:
                import re as _re
                m_a = _re.search(r'-a "([^"]+)"', input)
                m_w = _re.search(r"-w '([^']+)'", input)
                if m_a and m_w:
                    kc_store[m_a.group(1)] = m_w.group(1)
                    return Res(0, "")
            return Res(1, "")

        with patch.object(cli, "IS_MAC", True), patch.object(cli.subprocess, "run", side_effect=fake_run):
            blob, acct = cli.agy_kc_read_with_account()
            self.assertEqual(acct, "antigravity-unified")
            self.assertEqual(cli.agy_session_email(blob), "user@example.invalid")
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertTrue(cli.agy_save_session(name="acct1"))
            self.assertEqual(cli.agy_official_read("acct1")["email"], "user@example.invalid")
            # Switching writes back into "antigravity-unified" without creating a stray legacy item.
            cli.agy_official_write("acct2", legacy_blob)
            with contextlib.redirect_stdout(io.StringIO()):
                cli.agy_switch_official_account("acct2")
            self.assertEqual(kc_store.get("antigravity-unified"), legacy_blob)
            self.assertNotIn("antigravity", kc_store)
            # Legacy-only keychain still reads and writes cleanly.
            kc_store.clear()
            kc_store["antigravity"] = legacy_blob
            self.assertEqual(cli.agy_kc_read_with_account(), (legacy_blob, "antigravity"))
            cli.agy_kc_write(unified_blob)
            self.assertEqual(kc_store.get("antigravity"), unified_blob)

    def test_transient_429_retries_across_sibling_stations_without_retrying_user_quota(self):
        attempts = {}

        def answer(path, body):
            if body is None:
                return 200, catalog("gpt-6.1-sol")
            st = path.strip("/").split("/")[0]
            attempts[st] = attempts.get(st, 0) + 1
            if st in ("ar1", "ar2") and attempts[st] == 1:
                return 429, {"error": {"message": "too many requests on shared pool"}}
            if st == "ar_quota":
                return 429, {"error": {"code": "insufficient_user_quota", "message": "user quota exhausted"}}
            return 200, RESP_OK

        root, _ = self.relay(answer)
        cli.station_save("ar1", url=root + "/ar1", key=KEY + "-1", checkin_mode="none")
        cli.station_save("ar2", url=root + "/ar2", key=KEY + "-2", checkin_mode="none")
        cli.station_save("ar3", url=root + "/ar3", key=KEY + "-3", checkin_mode="none")
        cli.station_save("ar_quota", url=root + "/ar_quota", key=KEY + "-4", checkin_mode="none")
        with patch.object(cli, "PROBE_INTERVAL", 0.05), patch.object(cli.time, "sleep") as mock_sleep:
            rows, _ = self.probe(targets=["gpt-6.1-sol"], all_catalog=False)
        by_site = {r["site"]: r for r in rows}
        self.assertIs(by_site["ar1"]["available"], True)
        self.assertIs(by_site["ar2"]["available"], True)
        self.assertIs(by_site["ar3"]["available"], True)
        self.assertIs(by_site["ar_quota"]["available"], False)
        self.assertEqual(attempts["ar1"], 2)
        self.assertEqual(attempts["ar2"], 2)
        self.assertEqual(attempts["ar3"], 1)
        self.assertEqual(attempts["ar_quota"], 1)
        self.assertTrue(mock_sleep.called)

    def test_station_redeem_parse_and_execute_sub2api_and_newapi(self):
        redeemed_s2a = []
        bal_s2a = [100.0]

        def s2a_answer(path, body):
            if path == "/api/v1/settings/public":
                return 200, {"code": 0, "data": {"site_name": "KEY RUO"}}
            if path == "/api/v1/auth/login":
                return 200, {"code": 0, "data": {"access_token": "tok-s2a", "expires_in": 3600}}
            if path == "/api/v1/redeem":
                code = (body or {}).get("code")
                if code == "0000000000000000000000000000dead":
                    return 400, {"code": 400, "message": "兑换码已使用"}
                redeemed_s2a.append(code)
                val = 1000 if code.startswith("b2c3") else 100
                bal_s2a[0] += val
                return 200, {"code": 0, "message": "success", "data": {"code": code, "type": "balance", "value": val}}
            if path == "/v1/usage":
                return 200, {"isValid": True, "remaining": bal_s2a[0], "balance": bal_s2a[0]}
            return 404, {}

        s2a_root, _ = self.relay(s2a_answer)
        cli.station_save("keyruo", url=s2a_root, key="sk-validtestkey1234567890", checkin_mode="none",
                         username="u@example.com", password="pw")

        msg = (
            "签到成功！+100 积分（连续 1 天）你的 100 积分兑换码：a1b2c3d4e5f60718a1b2c3d4e5f60718登录 keyruo.com → 打开「兑换」页输入\n"
            "恭喜！有效邀请奖励到账1000 积分兑换码：b2c3d4e5f6071829b2c3d4e5f6071829登录 keyruo.com\n"
            "无效码：0000000000000000000000000000dead\n"
            "API key sk-0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
        )
        parsed = cli.station_parse_redeem_text(msg)
        self.assertEqual(parsed["station"], "keyruo")
        self.assertEqual(parsed["codes"], [
            "a1b2c3d4e5f60718a1b2c3d4e5f60718",
            "b2c3d4e5f6071829b2c3d4e5f6071829",
            "0000000000000000000000000000dead",
        ])
        cli.station_save("kr-domain", url="https://api.keyruo.com", key="sk-domaincheck1234567890", checkin_mode="none")
        p_dom = cli.station_parse_redeem_text("兑换码：a1b2c3d4e5f60718a1b2c3d4e5f60718登录 keyruo.com")
        self.assertIn("kr-domain", p_dom["candidates"])
        cli.station_rm("kr-domain")

        out = cli.station_redeem_batch(msg)
        self.assertEqual(out["ok_count"], 2)
        self.assertEqual(out["fail_count"], 1)
        self.assertEqual(redeemed_s2a, [
            "a1b2c3d4e5f60718a1b2c3d4e5f60718",
            "b2c3d4e5f6071829b2c3d4e5f6071829",
        ])
        self.assertAlmostEqual(out["balances"]["keyruo"]["left"], 1200.0)

        topups = []

        def newapi_answer(path, body):
            if path == "/api/v1/settings/public":
                return 404, {}
            if path == "/api/user/login":
                return 200, {"success": True, "data": {"access_token": "tok-na", "user": {"id": 42}}}
            if path == "/api/user/topup":
                topups.append((body or {}).get("key"))
                return 200, {"success": True, "data": 25000000}
            if path == "/api/user/self":
                return 200, {"success": True, "data": {"quota": 75000000}}
            return 404, {}

        na_root, _ = self.relay(newapi_answer)
        cli.station_save("newsite", url=na_root, key=KEY + "-na", checkin_mode="newapi",
                         username="alice", password="pw")
        out_na = cli.station_redeem_batch("兑换码：abcd1234efgh5678ijkl9012mnop3456", station_hint="newsite")
        self.assertEqual(out_na["ok_count"], 1)
        self.assertEqual(topups, ["abcd1234efgh5678ijkl9012mnop3456"])
        self.assertAlmostEqual(out_na["results"][0]["value"], 50.0)
        self.assertAlmostEqual(out_na["balances"]["newsite"]["left"], 150.0)


if __name__ == "__main__":
    unittest.main()

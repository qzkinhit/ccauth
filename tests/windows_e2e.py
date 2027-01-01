"""Goes through the packaged ccauth on a real Windows, with made-up stations on this computer only.

    python tests/windows_e2e.py <folder with ccauth.exe and ccauth-gui.exe> <folder for screenshots>

It creates and removes a scheduled task and a login entry of the current user, so run it on a machine
that nobody uses, such as a CI runner."""
import base64
import contextlib
import ctypes
import ctypes.wintypes
import glob
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

DIST, SHOTS = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve()
KEY = "sk-local-fixture-000111222333"
ROUTER = "http://127.0.0.1:18766"
failed = 0


def check(name, ok, detail=""):
    global failed
    failed += not ok
    print(("PASS" if ok else "FAIL"), name, "::", str(detail).replace("\n", " | ")[:600], flush=True)


# ---- a relay on this computer ----

NUMBERS = ", ".join(str((i * 73) % 340 + 1) for i in range(300))
calls = []


def sse(model):
    item = {"id": "msg_1", "type": "message", "role": "assistant", "status": "completed",
            "content": [{"type": "output_text", "text": NUMBERS, "annotations": []}]}
    done = {"id": "resp_1", "object": "response", "status": "completed", "model": model, "output": [item],
            "usage": {"input_tokens": 20, "output_tokens": 600, "total_tokens": 620}}
    events = [{"type": "response.created", "response": {**done, "status": "in_progress", "output": []}},
              {"type": "response.output_item.added", "output_index": 0,
               "item": {**item, "status": "in_progress", "content": []}},
              {"type": "response.output_text.delta", "item_id": "msg_1", "output_index": 0, "content_index": 0,
               "delta": NUMBERS},
              {"type": "response.output_item.done", "output_index": 0, "item": item},
              {"type": "response.completed", "response": done}]
    return "".join(f"event: {e['type']}\ndata: {json.dumps(e)}\n\n" for e in events).encode()


class Relay(BaseHTTPRequestHandler):
    def reply(self, status, body, kind="application/json"):
        body = body if isinstance(body, bytes) else json.dumps(body, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def handle_request(self):
        raw = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        body = json.loads(raw) if raw[:1] == b"{" else {}
        calls.append((self.path, body, dict(self.headers)))
        if self.path.startswith("/v1/models"):
            return self.reply(200, {"data": [{"id": m} for m in ("gpt-6.1-sol", "gpt-6.2-sol", "gpt-6.3-astra")]})
        if self.path.startswith("/v1/responses"):
            strict = body.get("model") == "gpt-6.3-astra"
            if strict and not (self.headers.get("originator") or "").startswith("codex_exec"):
                return self.reply(403, {"error": {"message": "This group only allows Codex official clients"}})
            if body.get("model") == "gpt-6.2-sol":
                return self.reply(404, {"error": {"message": "没有这个模型"}})
            return self.reply(200, sse(body.get("model")), "text/event-stream")
        return self.reply(404, {"error": {"message": "没有这个接口"}})

    do_GET = do_POST = handle_request

    def log_message(self, *args):
        pass


server = ThreadingHTTPServer(("127.0.0.1", 0), Relay)
threading.Thread(target=server.serve_forever, daemon=True).start()
RELAY = f"http://127.0.0.1:{server.server_port}"

# ---- running ccauth ----

HOME = Path(tempfile.mkdtemp()) / "用户 名"
HOME.mkdir()
ENV = {k: v for k, v in os.environ.items() if not k.startswith(("PYTHON", "CCAUTH", "CODEX"))}
ENV.update(USERPROFILE=str(HOME), CCAUTH_LANG="zh", NO_PROXY="127.0.0.1")


def ccauth(*args, stdin=None, env=ENV, timeout=300):
    r = subprocess.run([str(DIST / "ccauth.exe"), *args], input=(stdin or "").encode("utf-8"), env=env,
                       capture_output=True, timeout=timeout)
    return r.returncode, (r.stdout + r.stderr).decode("utf-8", "replace").strip()


def until(seconds, test):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if test():
            return True
        time.sleep(0.25)
    return False


def alive():
    with contextlib.suppress(OSError):
        with urllib.request.urlopen(ROUTER + "/ccauth/health", timeout=2) as r:
            return r.status == 200
    return False


def processes(name):
    out = subprocess.run(["tasklist", "/FI", f"IMAGENAME eq {name}", "/FO", "CSV", "/NH"], capture_output=True).stdout
    return out.decode("oem", "replace").count(f'"{name}"')


def consoles():
    """Visible console windows, by title."""
    found = []

    @ctypes.WINFUNCTYPE(ctypes.c_bool, ctypes.wintypes.HWND, ctypes.wintypes.LPARAM)
    def each(hwnd, _):
        if ctypes.windll.user32.IsWindowVisible(hwnd):
            kind, title = ctypes.create_unicode_buffer(200), ctypes.create_unicode_buffer(200)
            ctypes.windll.user32.GetClassNameW(hwnd, kind, 200)
            ctypes.windll.user32.GetWindowTextW(hwnd, title, 200)
            if kind.value in ("ConsoleWindowClass", "CASCADIA_HOSTING_WINDOW_CLASS"):
                found.append(f"{hwnd}:{title.value}")
        return True

    ctypes.windll.user32.EnumWindows(each, 0)
    return set(found)


class Watch:
    """Notes every console window that shows up in the meantime."""
    def __enter__(self):
        self.before, self.new, self.stop = consoles(), set(), threading.Event()

        def look():
            while not self.stop.is_set():
                self.new |= consoles() - self.before
                time.sleep(0.03)
        self.thread = threading.Thread(target=look)
        self.thread.start()
        return self

    def __exit__(self, *exc):
        self.stop.set()
        self.thread.join()


def screenshot(name):
    from PIL import ImageGrab
    SHOTS.mkdir(parents=True, exist_ok=True)
    ImageGrab.grab().save(SHOTS / f"{name}.png")


def window_has_content():
    """The middle of the screen is not one plain colour."""
    from PIL import ImageGrab
    screen = ImageGrab.grab().convert("L")
    w, h = screen.size
    dark, light = screen.crop((w // 8, h // 8, w * 7 // 8, h * 3 // 4)).getextrema()
    return light - dark > 60


def ask_router(model="gpt-6.1-sol"):
    body = {"model": model, "stream": True, "input": [{"role": "user", "content": [{"type": "input_text", "text": "你好"}]}]}
    req = urllib.request.Request(ROUTER + "/v1/responses", data=json.dumps(body).encode(), method="POST",
                                 headers={"Content-Type": "application/json", "Authorization": "Bearer ccauth-codex-router"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")


# ---- the checks ----

def stations():
    code, text = ccauth("station", "save", "alpha", "--url", RELAY, "--key", KEY, "--user", "张三", stdin="密码 p@ss\n")
    check("a station is saved with a password", code == 0, text)
    code, text = ccauth("station", "secret", "alpha")
    saved = json.loads(text) if code == 0 else {}
    check("and read back unchanged", (saved.get("username"), saved.get("password"), saved.get("key")) == ("张三", "密码 p@ss", KEY),
          (saved.get("username"), saved.get("password")))
    started = time.monotonic()
    code, text = ccauth("state")
    check("the state loads", code == 0 and json.loads(text)["platform"] == "Windows", f"{time.monotonic() - started:.1f}s")


def probing():
    code, text = ccauth("probe", "alpha", "--models", "gpt-6.1-sol,gpt-6.2-sol", "--force")
    print(text, flush=True)
    rows = {r.get("model"): r for r in json.loads(ccauth("state")[1])["probe"]["results"]}
    check("a model is found available", rows.get("gpt-6.1-sol", {}).get("available") is True, rows.get("gpt-6.1-sol"))
    check("results with Chinese text are read back", any("一" <= c <= "鿿" for r in rows.values() for c in str(r.get("reason"))),
          [r.get("reason") for r in rows.values()])


def codex_program():
    """The real Codex command of npm, whose Windows command is a .cmd file."""
    code, text = ccauth("probe", "alpha", "--models", "gpt-6.3-astra", "--force")
    rows = {r.get("model"): r for r in json.loads(ccauth("state")[1])["probe"]["results"]}
    row = rows.get("gpt-6.3-astra", {})
    asked = [json.dumps(b, ensure_ascii=False) for p, b, h in calls
             if p.startswith("/v1/responses") and (h.get("originator") or h.get("Originator") or "").startswith("codex_exec")]
    check("the installed Codex is started", bool(asked) and row.get("available") is True, (len(asked), row))
    # The question has several lines. cmd.exe would end it at the first one.
    lines = max((a.count("\\n") for a in asked), default=0)
    check("with the whole question", lines > 3 and any("300" in a for a in asked), lines)


def routing():
    config = HOME / ".codex" / "config.toml"
    config.parent.mkdir(exist_ok=True)
    before = 'model_provider = "custom"\nmodel = "gpt-5"\n# 注释\n\n[model_providers.custom]\nname = "custom"\nbase_url = "https://other.example.invalid/v1"\n'
    config.write_text(before, encoding="utf-8")
    unpacked = set(glob.glob(os.path.join(tempfile.gettempdir(), "_MEI*")))
    check("no router at first", not alive())
    code, text = ccauth("codex", "routes", "alpha:gpt-6.1-sol")
    check("a route is saved", code == 0, text)
    with Watch() as seen:
        code, text = ccauth("codex", "on")
        check("the routing is turned on", code == 0 and alive(), text)
        time.sleep(3)
        check("the router outlives the command", alive())
        status, reply = ask_router()
        check("it passes a request on", status == 200 and "response.completed" in reply, (status, reply[:200]))
        last = next((h for p, b, h in reversed(calls) if p.startswith("/v1/responses")), {})
        check("with the station's key", last.get("Authorization") == "Bearer " + KEY)
        code, text = ccauth("codex", "on")
        check("turning it on again leaves one router", code == 0 and alive() and listeners() == 1, listeners())
        status, _ = ask_router()
        check("which answers", status == 200, status)
    check("no console window appears", not seen.new, seen.new)
    log = json.loads(ccauth("log", "--json", "-n", "5")[1])
    check("the calls are in the log", any(r.get("ok") for r in log), len(log))
    text = config.read_text(encoding="utf-8")
    check("the config points to the router", ROUTER in text and "注释" in text, text)

    config.write_text(before, encoding="utf-8")   # CC Switch writes the whole file
    check("a rewritten config is corrected", until(15, lambda: ROUTER in config.read_text(encoding="utf-8")))

    entry = login_entry()
    check("the router starts at login", entry and "ccauth-gui.exe" in entry and "--background" in entry, entry)
    kill_router()
    unpacked |= set(glob.glob(os.path.join(tempfile.gettempdir(), "_MEI*")))   # killed before it could clean up
    check("the router is gone", not alive())
    with Watch() as seen:
        subprocess.Popen(entry, env=ENV)
        check("the login command starts it", until(40, alive))
        time.sleep(1)
    check("without a window", not seen.new, seen.new)

    code, text = ccauth("codex", "off")
    check("the routing is turned off", code == 0 and not alive(), text)
    check("no ccauth is left running", until(15, lambda: processes("ccauth.exe") + processes("ccauth-gui.exe") == 0),
          (processes("ccauth.exe"), processes("ccauth-gui.exe")))
    check("no login entry is left", login_entry() is None)
    text = config.read_text(encoding="utf-8")
    check("the config is as it was", "other.example.invalid" in text and "18766" not in text and "model_catalog_json" not in text, text)
    left = set(glob.glob(os.path.join(tempfile.gettempdir(), "_MEI*"))) - unpacked
    check("no unpacked folder is left", not left, left)


def listeners():
    out = subprocess.run(["netstat", "-ano", "-p", "TCP"], capture_output=True, text=True, errors="replace").stdout
    return len([1 for ln in out.splitlines() if "127.0.0.1:18766 " in ln and "0.0.0.0:0" in ln])


def kill_router():
    subprocess.run(["taskkill", "/F", "/T", "/IM", "ccauth.exe"], capture_output=True)
    until(5, lambda: not alive())


def login_entry():
    import winreg
    with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Microsoft\Windows\CurrentVersion\Run") as k:
        with contextlib.suppress(OSError):
            return winreg.QueryValueEx(k, "ccauth-codex-router")[0]
    return None


def schedule():
    # Task Scheduler uses the real home folder of this account.
    real = {k: v for k, v in ENV.items() if k != "USERPROFILE"} | {"USERPROFILE": os.environ["USERPROFILE"]}
    old = subprocess.run(["schtasks", "/Create", "/SC", "DAILY", "/TN", "ccauth-checkin-0010", "/TR", "cmd /c exit", "/ST", "00:10", "/F"],
                         capture_output=True)
    code, text = ccauth("agy", "checkin", "--install", env=real)
    check("the daily check-in is scheduled", code == 0, text)
    r = subprocess.run(["schtasks", "/Query", "/TN", "ccauth-checkin-0010"], capture_output=True)
    check("the task of an older version is replaced", old.returncode == 0 and r.returncode != 0)
    check("the state says so", json.loads(ccauth("state", env=real)[1])["checkin"]["scheduled"] is True)
    r = subprocess.run(["powershell", "-NoProfile", "-Command",
                        "$t=Get-ScheduledTask ccauth-checkin; $i=Get-ScheduledTaskInfo ccauth-checkin; "
                        "'{0} {1} {2} {3} {4}' -f $t.Triggers.Count,$t.Settings.StartWhenAvailable,"
                        "$t.Settings.DisallowStartIfOnBatteries,$i.LastTaskResult,$i.NextRunTime.ToString('HH:mm')"],
                       capture_output=True, text=True)
    check("twice a day, on battery, and it has not run yet", r.stdout.split()[:4] == ["2", "True", "False", "267011"], r.stdout + r.stderr)
    log = Path(os.environ["USERPROFILE"]) / ".ccauth" / "agy" / "checkin.log"
    with Watch() as seen:
        subprocess.run(["schtasks", "/Run", "/TN", "ccauth-checkin"], capture_output=True)
        ran = until(60, lambda: log.exists() and "正在每日自动" in log.read_text(encoding="utf-8"))
        time.sleep(3)
    check("it runs", ran, log.read_text(encoding="utf-8")[-300:] if log.exists() else "no log")
    check("without a window", not seen.new, seen.new)
    until(60, lambda: processes("ccauth.exe") + processes("ccauth-gui.exe") == 0)
    code, text = ccauth("agy", "checkin", "--uninstall", env=real)
    check("it is removed", code == 0 and json.loads(ccauth("state", env=real)[1])["checkin"]["scheduled"] is False, text)


def without_admin(command, folder):
    """Start a command with this user's rights minus the administrator's, as a program started normally has."""
    from ctypes import wintypes as w
    k, a = ctypes.WinDLL("kernel32", use_last_error=True), ctypes.WinDLL("advapi32", use_last_error=True)

    class Startup(ctypes.Structure):
        _fields_ = [("cb", w.DWORD), ("a", w.LPWSTR * 3), ("b", w.DWORD * 8), ("c", w.WORD * 2), ("d", w.HANDLE * 4)]

    class Started(ctypes.Structure):
        _fields_ = [("process", w.HANDLE), ("thread", w.HANDLE), ("pid", w.DWORD), ("tid", w.DWORD)]

    class Label(ctypes.Structure):
        _fields_ = [("sid", ctypes.c_void_p), ("attributes", w.DWORD)]

    def ok(result):
        if not result:
            raise ctypes.WinError(ctypes.get_last_error())
    level, token, sid = w.HANDLE(), w.HANDLE(), ctypes.c_void_p()
    ok(a.SaferCreateLevel(2, 0x20000, 1, ctypes.byref(level), None))   # the user's scope, normal user
    ok(a.SaferComputeTokenFromLevel(level, None, ctypes.byref(token), 0, None))
    ok(a.ConvertStringSidToSidW("S-1-16-8192", ctypes.byref(sid)))     # medium integrity
    label = Label(sid, 0x20)
    ok(a.SetTokenInformation(token, 25, ctypes.byref(label), ctypes.sizeof(label)))
    startup, started = Startup(), Started()
    startup.cb = ctypes.sizeof(startup)
    ok(a.CreateProcessAsUserW(token, None, ctypes.create_unicode_buffer(command), None, None, False, 0x08000000, None,
                              str(folder), ctypes.byref(startup), ctypes.byref(started)))
    k.CloseHandle(started.thread)
    return started.process


def plain_user():
    """Most people work without administrator rights."""
    # Not inside a folder of tempfile: Python gives those to administrators and the owner only.
    folder = Path(tempfile.gettempdir()) / f"ccauth-plain-{os.getpid()}"
    folder.mkdir()
    subprocess.run(["icacls", str(folder), "/grant", f"{os.environ['USERNAME']}:(OI)(CI)F"], capture_output=True)
    for name in ("ccauth.exe", "ccauth-gui.exe"):
        (folder / name).write_bytes((DIST / name).read_bytes())
    out, script, exe = folder / "out.txt", folder / "run.cmd", "ccauth.exe"
    script.write_text("@echo off\r\nset CCAUTH_LANG=en\r\n"
                      "echo start > out.txt\r\n"
                      "schtasks /Create /F /SC ONLOGON /TN ccauth-e2e-control /TR cmd.exe >> out.txt 2>&1\r\n"
                      "echo control %errorlevel% >> out.txt\r\n"
                      f"{exe} agy checkin --install < nul >> out.txt 2>&1\r\necho task %errorlevel% >> out.txt\r\n"
                      f"{exe} station save alpha --url {RELAY} --key {KEY} < nul >> out.txt 2>&1\r\n"
                      f"{exe} codex on < nul >> out.txt 2>&1\r\necho router %errorlevel% >> out.txt\r\n"
                      "reg query HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Run >> out.txt 2>&1\r\n"
                      f"{exe} codex off < nul >> out.txt 2>&1\r\necho off %errorlevel% >> out.txt\r\n"
                      f"{exe} agy checkin --uninstall < nul >> out.txt 2>&1\r\necho removed %errorlevel% >> out.txt\r\n"
                      "echo end >> out.txt\r\n", encoding="ascii")
    os.environ.update({k: ENV[k] for k in ("CCAUTH_LANG", "NO_PROXY")}, USERPROFILE=str(folder))
    process = without_admin("cmd.exe /d /c run.cmd", folder)

    def text():
        if out.exists():
            return out.read_text(encoding="utf-8", errors="replace")
        code = ctypes.c_ulong()
        ctypes.windll.kernel32.GetExitCodeProcess(process, ctypes.byref(code))
        return f"not started, {code.value:#x}"
    ended = until(100, lambda: "\nend" in text())
    check("the program really runs without administrator rights", "control 1" in text(), text()[:300])
    check("without them the task is created", "task 0" in text(), text())
    check("and the router is set to start at login", "router 0" in text() and "ccauth-codex-router" in text() and "Warning" not in text(), text()[-900:])
    check("and both are taken back", ended and "off 0" in text() and "removed 0" in text(), text()[-300:])
    check("no task is left", subprocess.run(["schtasks", "/Query", "/TN", "ccauth-checkin"], capture_output=True).returncode != 0)


def jwt(**claims):
    return "h." + base64.urlsafe_b64encode(json.dumps(claims).encode()).decode().rstrip("=") + ".s"


def official():
    """Two made-up Codex sign-ins. Nothing is sent for them: one has expired, the other has no network."""
    auth = HOME / ".codex" / "auth.json"
    auth.parent.mkdir(exist_ok=True)
    for name, ends in (("old", -60), ("lab", 9e5)):
        auth.write_text(json.dumps({"OPENAI_API_KEY": None, "last_refresh": "2026-12-30T00:00:00Z", "tokens": {
            "id_token": jwt(email=f"{name}@example.com"), "access_token": jwt(exp=time.time() + ends),
            "refresh_token": "none", "account_id": name}}), encoding="utf-8")
        code, text = ccauth("codex", "save", name)
        check(f"the official account {name} is saved", code == 0, text)
    code, text = ccauth("codex", "fingerprint", "old")
    check("an expired sign-in asks for a renewal", code == 1 and "--renew" in text, text)
    before = auth.read_bytes()
    offline = ENV | {"HTTPS_PROXY": "http://127.0.0.1:9", "HTTP_PROXY": "http://127.0.0.1:9"}
    code, text = ccauth("codex", "fingerprint", "lab", "--samples", "1", "--fast", env=offline)
    check("a fingerprint without an answer says why", code == 1 and "没测成" in text and "Traceback" not in text, text)
    left = [str(p) for p in (HOME / ".ccauth" / "fingerprint").glob("run/*")]
    check("no copy of the sign-in is left, no process either", not left and not processes("codex.exe"), left)
    check("the sign-in in use is as before", auth.read_bytes() == before)


def window():
    os.environ.update({k: ENV[k] for k in ("USERPROFILE", "CCAUTH_LANG", "NO_PROXY")})
    spec = importlib.util.spec_from_file_location("ccauth_gui", Path(__file__).resolve().parents[1] / "windows" / "ccauth_gui.py")
    gui = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(gui)
    gui.HERE = str(DIST)
    root = gui.tk.Tk()
    root.attributes("-topmost", True)   # the runner keeps a console window open
    errors = []
    root.report_callback_exception = lambda *e: errors.append(repr(e[1]))
    gui.messagebox.askyesno = lambda *a, **k: True
    app = gui.App(root)

    def wait(test, seconds=40):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            root.update()
            if test():
                return True
            time.sleep(0.02)
        return False

    def names():
        return [app.st_tree.item(i, "values")[0] for i in app.st_tree.get_children()]

    check("the window lists the stations", wait(lambda: "alpha" in names()), names())
    app.nb.select(app.tab_stations)
    for field, value in ((app.s_name, "beta"), (app.s_url, RELAY), (app.s_key, KEY + "b"), (app.s_user, "李四"), (app.s_pw, "另一个 密码")):
        field.insert(0, value)
    app.save_new_station()
    check("a station with a password is saved in the window", wait(lambda: "beta" in names()), app.out.get("1.0", "end"))
    secret = json.loads(ccauth("station", "secret", "beta")[1])
    check("with the password as typed", (secret["username"], secret["password"]) == ("李四", "另一个 密码"), secret["username"])

    row = next(i for i in app.st_tree.get_children() if app.st_tree.item(i, "values")[0] == "beta")
    app.st_tree.selection_set(row)
    app.edit_station_key_dialog()
    dialog = next(w for w in root.winfo_children() if isinstance(w, gui.tk.Toplevel))
    root.update()

    def inside(w):
        for c in w.winfo_children():
            yield c
            yield from inside(c)
    fields = [w for w in inside(dialog) if w.winfo_class() == "TEntry"]
    check("the saved data can be looked at", [f.get() for f in fields][1:3] == ["李四", "另一个 密码"])
    wait(lambda: False, 1)
    screenshot("dialog")
    fields[1].delete(0, "end")
    fields[1].insert(0, "王五")
    next(w for w in inside(dialog) if w.winfo_class() == "TButton" and w.cget("text") == "保存修改").invoke()
    check("and changed", wait(lambda: json.loads(ccauth("station", "secret", "beta")[1]).get("username") == "王五", 30))
    wait(lambda: False, 3)

    rows = app.off_tree.get_children()
    check("the official accounts are listed", {"codex/lab", "codex/old", "agy/@current"} <= set(rows), rows)
    check("with the last fingerprint", "没测成" in str(app.off_tree.item("codex/lab", "values")), app.off_tree.item("codex/lab", "values"))
    check("and a model, an effort and fast to choose", app.fp_pick["codex"]["model"].get() and app.fp_pick["codex"]["effort"].get()
          and app.fp_pick["codex"]["fast"].get() and app.fp_pick["agy"]["model"].get())
    app.off_tree.selection_set("agy/@current")
    app.test_fingerprint()
    check("a test runs beside the rest", app.off_tree.item("agy/@current", "values")[4] == "测试中…")
    check("and ends with its reason", wait(lambda: not app.testing_fp and "没有找到 agy" in str(
        app.off_tree.item("agy/@current", "values")), 90), app.off_tree.item("agy/@current", "values"))

    for number, tab in enumerate(app.nb.tabs()):
        app.nb.select(tab)
        wait(lambda: False, 0.6)
        screenshot(f"tab-{number}")
    bottom = app.out.winfo_rooty() + app.out.winfo_height()
    check("the window fits the screen", bottom <= root.winfo_screenheight(), (bottom, root.winfo_screenheight()))
    log = HOME / ".ccauth" / "codex" / "requests.jsonl"
    log.parent.mkdir(exist_ok=True)
    log.write_text(json.dumps({"ts": "2026-12-30T08:00:00+08:00", "ok": True, "route": "alpha", "model": "gpt-6.1-sol",
                               "ms": 1200, "user": "你好"}, ensure_ascii=False) + "\n", encoding="utf-8")
    app.log_src.set("all")
    app.load_logs()
    check("the log is listed", wait(lambda: bool(app.log_tree.get_children())))
    app.run(["biwrite"])
    check("BiWrite's list is shown", wait(lambda: "alpha" in app.out.get("1.0", "end")), app.out.get("1.0", "end"))
    check("no error in the window", not errors, errors)
    root.destroy()


def biwrite():
    """With the real BiWrite of its last release."""
    code, text = ccauth("biwrite", "--json")
    rows = {s["name"]: s for s in json.loads(text)["stations"]}
    check("BiWrite's list names the available models", rows["alpha"]["status"] == "candidate"
          and "gpt-6.1-sol" in [m["model"] for m in rows["alpha"]["models"]], rows.get("alpha"))
    check("without a key in it", KEY not in text)
    setup = next(iter(Path(os.environ.get("BIWRITE_SETUP", ".")).glob("*.exe")), None)
    if not setup:
        return check("BiWrite's installer is there", False)
    subprocess.run([str(setup), "/S"], timeout=180)
    real = ENV | {"USERPROFILE": os.environ["USERPROFILE"]}
    code, text = ccauth("biwrite", "open", env=real)
    check("ccauth opens BiWrite", "已打开 BiWrite" in text and until(30, lambda: processes("biwrite.exe") > 0), text)
    started = time.monotonic()
    drawn = until(60, window_has_content)
    check("which shows its window", drawn, f"after {time.monotonic() - started:.1f}s")
    time.sleep(1)
    screenshot("biwrite")
    subprocess.run(["taskkill", "/F", "/T", "/IM", "biwrite.exe"], capture_output=True)


def bundle():
    path = str(HOME / "配置 备份.json")
    code, text = ccauth("export", path)
    check("the settings are exported", code == 0 and "alpha" in Path(path).read_text(encoding="utf-8"), text)
    other = ENV | {"CCAUTH_HOME": str(HOME / "另一处")}
    code, text = ccauth("import", path, env=other)
    check("and imported elsewhere", code == 0 and json.loads(ccauth("station", "secret", "alpha", env=other)[1])["key"] == KEY, text)
    subprocess.run(["powershell", "-NoProfile", "-Command", "Set-Clipboard '兑换码 ABCD-1234'"], capture_output=True)
    code, text = ccauth("redeem", "--clipboard", "--dry-run", "--json")
    check("the clipboard is read", "empty input" not in text and "仅在" not in text, text)


STEPS = {"data": (stations, probing, bundle), "codex": (stations, codex_program), "router": (stations, routing),
         "schedule": (schedule, plain_user), "window": (stations, probing, official, window, biwrite)}
for step in STEPS[os.environ["STEP"]]:
    print("----", step.__name__, flush=True)
    try:
        step()
    except Exception as e:  # noqa: BLE001
        import traceback
        traceback.print_exc()
        check(step.__name__ + " finished", False, repr(e))
print("failed", failed, flush=True)
sys.exit(bool(failed))

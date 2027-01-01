"""ccauth for Windows: a native Tk front end for the ccauth command-line tool.

Every action runs `ccauth ...`; the window reads `ccauth state` (JSON) to draw itself.
Packaged with PyInstaller next to ccauth.exe (see .github/workflows/release.yml).
"""

import datetime
import json
import os
import queue
import subprocess
import sys
import threading
import tkinter as tk
import webbrowser
from tkinter import filedialog, messagebox, simpledialog, ttk
from tkinter.scrolledtext import ScrolledText

HERE = os.path.dirname(os.path.abspath(sys.executable if getattr(sys, "frozen", False) else __file__))


def cli():
    exe = os.path.join(HERE, "ccauth.exe")
    if os.path.exists(exe):
        return [exe]
    script = os.path.join(HERE, "..", "ccauth")
    return [sys.executable, script]


NO_WINDOW = 0x08000000 if os.name == "nt" else 0  # CREATE_NO_WINDOW


def cli_env():
    env = dict(os.environ, PYTHONIOENCODING="utf-8", PYTHONUTF8="1")
    env.setdefault("CCAUTH_LANG", "zh")
    return env


def background(args):
    """`ccauth-gui --background codex router`: run a ccauth command without any window. Task Scheduler and
    the login start use this, because Windows opens a console window for ccauth.exe itself."""
    store = os.environ.get("CCAUTH_HOME") or os.path.join(os.path.expanduser("~"), ".ccauth")
    serves = args[:2] == ["codex", "router"]
    log = os.path.join(store, "codex", "router.log") if serves else os.path.join(store, "agy", "checkin.log")
    os.makedirs(os.path.dirname(log), exist_ok=True)
    with open(log, "ab") as out:
        p = subprocess.Popen(cli() + args, stdin=subprocess.DEVNULL, stdout=out, stderr=out, env=cli_env(),
                             cwd=store, creationflags=NO_WINDOW)
    return 0 if serves else p.wait()


def run_cli(args, stdin_text=None, timeout=600):
    try:
        r = subprocess.run(cli() + [str(a) for a in args], input=(stdin_text + "\n").encode("utf-8") if stdin_text else b"",
                           capture_output=True, timeout=timeout, env=cli_env(), creationflags=NO_WINDOW)
    except Exception as e:  # noqa: BLE001
        return 1, f"无法运行 ccauth：{e}"
    out = (r.stdout or b"").decode("utf-8", "replace") + (r.stderr or b"").decode("utf-8", "replace")
    return r.returncode, out.strip()


def money(v):
    return "—" if v is None else f"${v:.2f}"


def fmt_balance(b):
    if not isinstance(b, dict):
        return "未查询"
    if b.get("left") is not None:
        s = f"${b['left']:.2f}"
        return s + (" [刷新失败]" if b.get("error") else "")
    if b.get("used") is not None:
        return f"已用 ${b['used']:.2f}"
    if b.get("error"):
        return "查询失败"
    return "未查询"


def short(ts):
    return (ts or "")[:16].replace("T", " ")


class App:
    def __init__(self, root, selftest=False):
        self.root = root
        self.selftest = selftest
        self.selftest_ok = None
        self.state = None
        self.q = queue.Queue()

        # Non-blocking probe queue so users can click multiple stations without graying out UI
        self.probing = False
        self.active_probes = set()
        self.probe_queue = []
        self.force_probes = set()
        self.testing_fp = set()   # official accounts as "codex/name" or "agy/name"

        root.title("ccauth")
        # Smaller than the screen, which has 1280x720 points on many laptops.
        width, height = min(1140, root.winfo_screenwidth() - 40), min(780, root.winfo_screenheight() - 110)
        left, over = (root.winfo_screenwidth() - width) // 2, max(0, (root.winfo_screenheight() - 110 - height) // 2)
        root.geometry(f"{width}x{height}+{left}+{over}")
        root.minsize(min(960, width), min(640, height))
        style = ttk.Style()
        if "vista" in style.theme_names():
            style.theme_use("vista")
        style.configure("Treeview", rowheight=26)

        top = ttk.Frame(root, padding=(12, 8))
        top.pack(fill="x")
        self.title = ttk.Label(top, text="ccauth", font=("Segoe UI", 13, "bold"))
        self.title.pack(side="left")
        self.busy = ttk.Label(top, text="", foreground="#2563eb")
        self.busy.pack(side="left", padx=12)
        ttk.Button(top, text="刷新", command=self.refresh).pack(side="right", padx=(4, 0))
        ttk.Button(top, text="导出配置…", command=self.export_dialog).pack(side="right", padx=4)
        ttk.Button(top, text="导入配置…", command=self.import_dialog).pack(side="right", padx=4)
        ttk.Button(top, text="导入到 BiWrite", command=lambda: self.run(["biwrite", "open"])).pack(side="right", padx=4)

        self.nb = ttk.Notebook(root)
        self.nb.pack(fill="both", expand=True, padx=10)

        self.build_agy()
        self.build_codex()
        self.build_official()
        self.build_collab()
        self.build_writing()
        self.build_logs()
        self.build_stations()
        self.claude = self.build_accounts("Claude 账号", [], "切换后重启 claude 会话生效；ccauth 绝不代理或监控 Claude 官方请求。")

        out = ttk.Frame(root, padding=(10, 6))
        out.pack(fill="x")
        self.out = ScrolledText(out, height=6, font=("Consolas", 9), wrap="word")
        self.out.pack(fill="x")
        self.out.insert("end", "操作结果会显示在这里。")
        self.out.configure(state="disabled")

        root.after(100, self.poll)
        self.refresh()
        if selftest:
            root.after(12000, self.finish_selftest)

    # ---- plumbing ----

    def background(self, fn, *a):
        threading.Thread(target=lambda: self.q.put(fn(*a)), daemon=True).start()

    def poll(self):
        try:
            while True:
                cb = self.q.get_nowait()
                if callable(cb):
                    cb()
        except queue.Empty:
            pass
        self.root.after(100, self.poll)

    def show(self, ok, text):
        self.out.configure(state="normal")
        self.out.delete("1.0", "end")
        self.out.insert("end", ("完成\n" if ok else "失败\n") + (text or "（没有输出）"))
        self.out.configure(state="disabled")

    def update_busy_label(self):
        parts = []
        if self.active_probes:
            parts.append("正在实测: " + ",".join(sorted(self.active_probes)))
        if self.testing_fp:
            parts.append("正在测指纹: " + ",".join(sorted(self.fp_label(i) for i in self.testing_fp)))
        if self.probe_queue:
            parts.append(f"排队({len(self.probe_queue)}): " + ",".join(self.probe_queue))
        self.busy.configure(text=" ｜ ".join(parts))

    def run(self, args, stdin_text=None, confirm=None):
        if confirm and not messagebox.askyesno("ccauth", confirm):
            return
        self.busy.configure(text="执行中…")

        def work():
            code, text = run_cli(args, stdin_text)
            return lambda: (self.show(code == 0, text), self.refresh())

        self.background(work)

    def refresh(self):
        def work():
            code, text = run_cli(["state"], timeout=60)
            return lambda: self.apply_state(code, text)

        self.background(work)

    def apply_state(self, code, text):
        self.update_busy_label()
        if code != 0:
            self.show(False, text)
            return
        try:
            self.state = json.loads(text)
        except ValueError:
            self.show(False, "无法解析 ccauth state：\n" + text[:800])
            return
        self.title.configure(text=f"ccauth {self.state.get('version', '')}")
        self.fill_agy()
        self.fill_codex()
        self.fill_official()
        self.fill_collab()
        self.fill_writing()
        self.fill_stations()
        self.fill_accounts(self.claude, self.state["claude"])
        if self.selftest and self.selftest_ok is None:
            self.root.after(200, self.finish_selftest)

    def finish_selftest(self):
        self.selftest_ok = self.state is not None
        print("selftest", "ok" if self.selftest_ok else "failed: state not loaded", flush=True)
        self.root.destroy()

    def place(self, win, width, height):
        """Put a dialog over the middle of the window."""
        left = self.root.winfo_rootx() + (self.root.winfo_width() - width) // 2
        over = self.root.winfo_rooty() + (self.root.winfo_height() - height) // 3
        win.geometry(f"{width}x{height}+{max(0, left)}+{max(0, over)}")

    @staticmethod
    def selected_all(tree):
        # str: Tk hands back a name such as 123 as a number.
        return [str(tree.item(i, "values")[0]) for i in tree.selection()]

    @staticmethod
    def selected(tree):
        sel = tree.selection()
        return str(tree.item(sel[0], "values")[0]) if sel else None

    @staticmethod
    def entry(parent, label, width=22, show=None):
        ttk.Label(parent, text=label).pack(side="left", padx=(8, 4))
        e = ttk.Entry(parent, width=width, show=show or "")
        e.pack(side="left")
        return e

    # ---- import / export ----

    def import_dialog(self):
        path = filedialog.askopenfilename(title="导入 ccauth 配置文件", filetypes=[("JSON 配置文件", "*.json")])
        if path:
            self.run(["import", path])

    def export_dialog(self):
        win = tk.Toplevel(self.root)
        win.title("导出 ccauth 配置")
        self.place(win, 480, 230)
        win.transient(self.root)
        f = ttk.Frame(win, padding=14)
        f.pack(fill="both", expand=True)
        inc_keys = tk.BooleanVar(value=True)
        inc_sec = tk.BooleanVar(value=False)
        inc_off = tk.BooleanVar(value=False)
        ttk.Checkbutton(f, text="包含中转站 API Key（朋友导入后可直接使用公益站）", variable=inc_keys).pack(anchor="w", pady=3)
        ttk.Checkbutton(f, text="包含签到密码与系统访问令牌（分享他人建议不勾选）", variable=inc_sec).pack(anchor="w", pady=3)
        ttk.Checkbutton(f, text="包含个人官方账号 OAuth 登录态（仅本人迁移电脑勾选）", variable=inc_off).pack(anchor="w", pady=3)

        def do_export():
            default_name = "ccauth-config.json" if inc_keys.get() else "ccauth-template-nokeys.json"
            dest = filedialog.asksaveasfilename(title="保存配置文件", initialfile=default_name,
                                                defaultextension=".json", filetypes=[("JSON", "*.json")])
            if not dest:
                return
            args = ["export", dest]
            if not inc_keys.get():
                args.append("--no-keys")
            if inc_sec.get():
                args.append("--include-checkin-secrets")
            if inc_off.get():
                args.append("--include-official")
            win.destroy()
            self.run(args)

        btns = ttk.Frame(f)
        btns.pack(fill="x", pady=(16, 0))
        ttk.Button(btns, text="选择位置并导出…", command=do_export).pack(side="right")
        ttk.Button(btns, text="取消", command=win.destroy).pack(side="right", padx=6)

    # ---- non-blocking multi-station probe queue with 1-2/day anti-ban protection ----

    def enqueue_probe(self, stations=None):
        all_key_sts = [s for s in (self.state or {}).get("stations", []) if s.get("has_key")]
        st_map = {s["name"]: s for s in all_key_sts}
        targets = [s["name"] for s in all_key_sts] if not stations else [
            n for n in stations if n not in self.active_probes
        ]
        if len(targets) == 1 and targets[0] in self.probe_queue:
            self.probe_queue.remove(targets[0])
            self.force_probes.discard(targets[0])
            self.update_busy_label()
            self.fill_stations()
            return
        targets = [n for n in targets if n not in self.probe_queue and n not in self.active_probes]
        if not targets:
            return

        max_daily = ((self.state or {}).get("probe") or {}).get("daily_max") or 2
        over = [n for n in targets if (st_map.get(n) or {}).get("today_probes", 0) >= max_daily]
        under = [n for n in targets if (st_map.get(n) or {}).get("today_probes", 0) < max_daily]
        force = False
        if over:
            msg = (f"防封号提示：以下站点今日已用指纹盲测测满 {max_daily} 次：\n"
                   + "、".join(over) + "\n\n建议每天测 1～2 次以防风控封号。")
            if under:
                ans = messagebox.askyesnocancel(
                    "防封号频控提示",
                    msg + f"\n\n点「是」仅测未满 {max_daily} 次的 {len(under)} 个站点（推荐）；\n点「否」强制重测全部 {len(targets)} 个站点；\n点「取消」放弃。")
                if ans is None:
                    return
                if ans is True:
                    targets = under
                else:
                    force = True
            else:
                if not messagebox.askyesno("防封号频控提示", msg + "\n\n确定仍要强制重测吗？"):
                    return
                force = True

        for n in targets:
            if n not in self.probe_queue and n not in self.active_probes:
                self.probe_queue.append(n)
                if force:
                    self.force_probes.add(n)
        self.update_busy_label()
        self.fill_stations()
        self._drain_probe_queue()

    def _drain_probe_queue(self):
        if self.probing or not self.probe_queue:
            return
        self.probing = True
        batch = list(self.probe_queue)
        self.probe_queue.clear()
        use_force = any(n in self.force_probes for n in batch)
        for n in batch:
            self.force_probes.discard(n)
        self.active_probes = set(batch)
        self.update_busy_label()
        self.fill_stations()

        def work():
            cmd = ["probe", ",".join(batch)] + (["--force"] if use_force else [])
            if getattr(self, "probe_calibrate", None) is not None and self.probe_calibrate.get():
                cmd.append("--calibrate")
            code, text = run_cli(cmd, timeout=900)

            def done():
                self.probing = False
                self.active_probes.clear()
                self.update_busy_label()
                self.show(code == 0, text)
                self.refresh()
                if self.probe_queue:
                    self._drain_probe_queue()

            return done

        self.background(work)

    # ---- Tab 1: Antigravity (反重力) ----

    def build_agy(self):
        self.tab_agy = ttk.Frame(self.nb, padding=10)
        self.nb.add(self.tab_agy, text="反重力")
        hdr = ttk.Frame(self.tab_agy)
        hdr.pack(fill="x", pady=(0, 6))
        self.agy_status_lbl = ttk.Label(hdr, text="当前模式：读取中…", font=("Segoe UI", 10, "bold"))
        self.agy_status_lbl.pack(side="left")
        ttk.Button(hdr, text="去签到栏测模型", command=lambda: self.nb.select(self.tab_stations)).pack(side="right", padx=4)
        ttk.Button(hdr, text="一键同步可用站点与模型", command=lambda: self.run(["agy", "sync-available"])).pack(side="right", padx=4)

        ttk.Label(self.tab_agy, foreground="#555",
                  text="点击「一键同步可用站点与模型」可自动导入实测能用 Gemini 的 Key，并将失效站点从此处移除（原 Key 仍保留在签到栏）。").pack(anchor="w", pady=(0, 6))

        cols = ("名字", "地址", "Key", "主模型", "余额", "实测可用 Gemini 模型")
        self.agy_tree = ttk.Treeview(self.tab_agy, columns=cols, show="headings", height=9)
        for c, w in zip(cols, (120, 210, 75, 145, 110, 380)):
            self.agy_tree.heading(c, text=c)
            self.agy_tree.column(c, width=w, anchor="w")
        self.agy_tree.pack(fill="both", expand=True)

        b = ttk.Frame(self.tab_agy)
        b.pack(fill="x", pady=8)
        ttk.Button(b, text="刷新余额", command=lambda: self.run(["station", "balance"])).pack(side="left")
        ttk.Button(b, text="实测所选站点模型", command=lambda: self.selected(self.agy_tree) and self.enqueue_probe([self.selected(self.agy_tree)])).pack(side="left", padx=6)
        ttk.Label(b, text="锁定主模型").pack(side="left", padx=(10, 4))
        self.agy_pin_mdl = ttk.Combobox(b, width=18, values=["auto", "gemini-4-neon1", "gemini-4-carbon", "gemini-4-neon"])
        self.agy_pin_mdl.set("auto")
        self.agy_pin_mdl.pack(side="left", padx=(0, 4))
        ttk.Button(b, text="应用主模型", command=lambda: self.selected(self.agy_tree) and self.run(
            ["agy", "model", self.selected(self.agy_tree), self.agy_pin_mdl.get() or "auto"])).pack(side="left", padx=(0, 6))
        ttk.Button(b, text="从此栏移除所选", command=lambda: self.selected(self.agy_tree) and self.run(
            ["agy", "rm", self.selected(self.agy_tree)],
            confirm=f"从反重力列表移除 {self.selected(self.agy_tree)}？（原 Key 仍保留在中转站管理中）")).pack(side="left", padx=6)

        imp = ttk.LabelFrame(self.tab_agy, text="从「中转站管理与签到」添加已有公益站", padding=8)
        imp.pack(fill="x", pady=(4, 0))
        self.agy_pick = ttk.Combobox(imp, width=42, state="readonly")
        self.agy_pick.pack(side="left", padx=6)
        ttk.Button(imp, text="一键添加到反重力", command=lambda: self.agy_pick.get() and self.run(
            ["agy", "add-station", self.agy_pick.get().split(" ")[0]])).pack(side="left", padx=6)

    def fill_agy(self):
        agy = self.state.get("agy") or {}
        act = agy.get("active", "official")
        self.agy_status_lbl.configure(text="当前模式：" + ("官方 Google 登录" if act == "official" else f"第三方中转 {act}"))
        t = self.agy_tree
        t.delete(*t.get_children())
        for p in agy.get("providers") or []:
            avail = p.get("available_gemini") or []
            m_txt = ("✓ " + "、".join(avail)) if avail else ("列表: " + "、".join(p.get("models") or []) if p.get("models") else "无可用 Gemini")
            pin_txt = f"锁定 {p['pin_model']}" if p.get("pin_model") else "自动（优先 neon1）"
            t.insert("", "end", values=(p["name"], p.get("url") or "", "…" + p.get("key_tail", ""),
                                        pin_txt, fmt_balance(p.get("balance")), m_txt))
        cands = [f"{s['name']} ({fmt_balance(s.get('balance'))})" for s in (self.state.get("stations") or [])
                 if s.get("has_key") and not s.get("in_agy")]
        self.agy_pick.configure(values=cands)
        # The balance is part of the text, so the choice is kept by its name.
        picked = self.agy_pick.get().split(" ")[0]
        self.agy_pick.set(next((c for c in cands if c.split(" ")[0] == picked), cands[0] if cands else ""))

    # ---- Tab 2: Codex Management (Codex 管理) ----

    def build_codex(self):
        self.tab_codex = ttk.Frame(self.nb, padding=10)
        self.nb.add(self.tab_codex, text="Codex 管理")
        top = ttk.Frame(self.tab_codex)
        top.pack(fill="x", pady=(0, 6))
        self.cdx_on = tk.BooleanVar()
        ttk.Checkbutton(top, text="开启 Codex 分流与第三方中转接管 (127.0.0.1:18766)", variable=self.cdx_on,
                        command=lambda: self.run(["codex", "on" if self.cdx_on.get() else "off"])).pack(side="left")
        self.cdx_fast = tk.BooleanVar()
        ttk.Checkbutton(top, text="⚡ 开启 Codex Fast 模式 (priority)", variable=self.cdx_fast,
                        command=lambda: self.run(["codex", "fast", "on" if self.cdx_fast.get() else "off"])).pack(side="left", padx=(10, 0))
        self.cdx_router_lbl = ttk.Label(top, text="", foreground="#16a34a")
        self.cdx_router_lbl.pack(side="left", padx=12)
        ttk.Button(top, text="去签到栏测模型", command=lambda: self.nb.select(self.tab_stations)).pack(side="right", padx=4)
        ttk.Button(top, text="一键同步可用站点与模型", command=lambda: self.run(["codex", "sync-available"])).pack(side="right", padx=4)

        cfg = ttk.LabelFrame(self.tab_codex, text="主代理与子代理模型设置", padding=8)
        cfg.pack(fill="x", pady=4)
        ttk.Label(cfg, text="主代理模型").pack(side="left")
        self.cdx_main = ttk.Combobox(cfg, width=22, state="readonly")
        self.cdx_main.pack(side="left", padx=(4, 12))
        self.cdx_main.bind("<<ComboboxSelected>>", lambda _e: self.run(["codex", "main", self.cdx_main.get()]))

        ttk.Label(cfg, text="子代理模型").pack(side="left")
        self.cdx_sub = ttk.Combobox(cfg, width=22, state="readonly")
        self.cdx_sub.pack(side="left", padx=(4, 12))
        self.cdx_sub.bind("<<ComboboxSelected>>", lambda _e: self.run(["codex", "subagent", self.cdx_sub.get()]))

        ttk.Label(cfg, text="思考强度").pack(side="left")
        self.cdx_eff = ttk.Combobox(cfg, width=10, state="readonly", values=["max", "xhigh", "high", "medium", "low", "off"])
        self.cdx_eff.pack(side="left", padx=4)
        self.cdx_eff.bind("<<ComboboxSelected>>", lambda _e: self.run(["codex", "effort", self.cdx_eff.get()]))

        cols = ("优先级", "目标模型", "候选站点与实测状态")
        self.cdx_tree = ttk.Treeview(self.tab_codex, columns=cols, show="headings", height=8)
        for c, w in zip(cols, (80, 180, 740)):
            self.cdx_tree.heading(c, text=c)
            self.cdx_tree.column(c, width=w, anchor="w")
        self.cdx_tree.pack(fill="both", expand=True, pady=6)

        rb = ttk.Frame(self.tab_codex)
        rb.pack(fill="x")
        ttk.Button(rb, text="删除所选路由级", command=lambda: self.selected(self.cdx_tree) is not None and self.run(
            ["codex", "route-rm", str(int(self.selected(self.cdx_tree)) - 1)])).pack(side="left")
        ttk.Button(rb, text="清空全部路由", command=lambda: self.run(
            ["codex", "routes", "off"], confirm="清空全部 Codex 分流路由？")).pack(side="left", padx=6)
        ttk.Button(rb, text="切回 Codex 官方直连", command=lambda: self.run(["codex", "use", "official"])).pack(side="right")

        add_r = ttk.LabelFrame(self.tab_codex, text="纯第三方中转直连（类似 CC Switch，不开分流）或追加分流路由", padding=8)
        add_r.pack(fill="x", pady=(8, 0))
        ttk.Label(add_r, text="站点").pack(side="left")
        self.cdx_add_st = ttk.Combobox(add_r, width=22, state="readonly")
        self.cdx_add_st.pack(side="left", padx=(4, 12))
        ttk.Label(add_r, text="模型").pack(side="left")
        self.cdx_add_mdl = ttk.Combobox(add_r, width=22)
        self.cdx_add_mdl.pack(side="left", padx=(4, 12))
        ttk.Button(add_r, text="纯中转直连到此站（不开分流）", command=lambda: self.cdx_add_st.get() and self.run(
            ["codex", "use", self.cdx_add_st.get()] + (["--model", self.cdx_add_mdl.get()] if self.cdx_add_mdl.get() else []))).pack(side="left", padx=(0, 6))
        ttk.Button(add_r, text="追加到分流路由", command=lambda: self.cdx_add_st.get() and self.cdx_add_mdl.get() and self.run(
            ["codex", "route-add", self.cdx_add_st.get(), self.cdx_add_mdl.get()])).pack(side="left")

    def fill_codex(self):
        cdx = self.state.get("codex") or {}
        self.cdx_on.set(bool(cdx.get("enabled")))
        self.cdx_fast.set(bool(cdx.get("fast_mode")))
        mode = "routing" if cdx.get("enabled") else (cdx.get("active_mode") or "official")
        fast_tag = " · ⚡Fast" if cdx.get("fast_mode") else ""
        if mode == "routing":
            status_txt = ("多站分流运行中 (127.0.0.1:18766)" if cdx.get("router") else "多站分流已开启（等待服务）") + fast_tag
            status_fg = "#16a34a" if cdx.get("router") else "#d97706"
        elif mode == "direct":
            status_txt = f"纯第三方中转直连：{cdx.get('direct_station') or 'custom'} ({cdx.get('direct_model') or '?'}){fast_tag}"
            status_fg = "#16a34a"
        else:
            status_txt = f"官方 OpenAI 登录直连{fast_tag}"
            status_fg = "#2563eb"
        self.cdx_router_lbl.configure(text=status_txt, foreground=status_fg)
        m_opts = cdx.get("model_options") or ["gpt-6.1-sol", "gpt-6.2-sol", "gpt-6-astra", "gpt-6.2-astra"]
        self.cdx_main.configure(values=m_opts)
        self.cdx_main.set(cdx.get("main") or m_opts[0])
        sub_opts = ["follow"] + [m for m in m_opts if not m.lower().startswith("gemini")]
        self.cdx_sub.configure(values=sub_opts)
        self.cdx_sub.set(cdx.get("subagent") or "gpt-6.1-sol")
        self.cdx_eff.set(cdx.get("subagent_effort") or "max")

        t = self.cdx_tree
        t.delete(*t.get_children())
        for tier in cdx.get("routes_ui") or []:
            hops = []
            for h in tier.get("hops") or []:
                tag = "✓可用" if h["status"] == "available" else (f"✗{h['reason']}" if h["status"] == "unavailable" else "未实测")
                hops.append(f"{h['name']}({tag})")
            t.insert("", "end", values=(str(tier["index"] + 1), tier["model"], " + ".join(hops)))

        st_names = [s["name"] for s in (self.state.get("stations") or []) if s.get("has_key")]
        self.cdx_add_st.configure(values=st_names)
        if self.cdx_add_st.get() not in st_names:
            self.cdx_add_st.set(st_names[0] if st_names else "")
        self.cdx_add_mdl.configure(values=m_opts)
        if not self.cdx_add_mdl.get():
            self.cdx_add_mdl.set(m_opts[0])

    # ---- Official accounts of Codex and Antigravity, with their fingerprint test ----

    FP_KINDS = (("codex", "Codex"), ("agy", "反重力"))
    FP_CURRENT = "@current"

    def fp_label(self, iid):
        name = iid.split("/", 1)[1]
        return "当前登录" if name == self.FP_CURRENT else name

    def build_official(self):
        f = ttk.Frame(self.nb, padding=10)
        self.nb.add(f, text="官方账号")
        self.tab_official = f
        self.fp_pick = {}
        box = ttk.LabelFrame(f, text="测指纹用", padding=8)
        box.pack(fill="x", pady=(0, 8))
        for row, (kind, title) in enumerate(self.FP_KINDS):
            ttk.Label(box, text=title).grid(row=row, column=0, sticky="w", padx=(0, 10), pady=2)
            model = ttk.Combobox(box, width=24, state="readonly")
            model.grid(row=row, column=1, pady=2)
            ttk.Label(box, text="思考强度").grid(row=row, column=2, padx=(14, 4))
            effort = ttk.Combobox(box, width=10, state="readonly")
            effort.grid(row=row, column=3)
            fast = tk.BooleanVar()
            tick = ttk.Checkbutton(box, text="fast", variable=fast)
            if kind == "codex":
                tick.grid(row=row, column=4, padx=(14, 0))
            model.bind("<<ComboboxSelected>>", lambda _e, k=kind: self.fp_fit(k))
            self.fp_pick[kind] = {"model": model, "effort": effort, "fast": fast, "tick": tick}

        cols = ("名字", "类型", "账号", "状态", "最近一次指纹", "测试条件", "时间")
        self.off_tree = ttk.Treeview(f, columns=cols, show="headings", height=9)
        for c, w in zip(cols, (90, 65, 190, 65, 340, 230, 120)):
            self.off_tree.heading(c, text=c)
            self.off_tree.column(c, width=w, anchor="w")
        self.off_tree.pack(fill="both", expand=True)
        b = ttk.Frame(f)
        b.pack(fill="x", pady=8)
        ttk.Button(b, text="测所选账号的指纹", command=self.test_fingerprint).pack(side="left")
        ttk.Button(b, text="切换到所选", command=lambda: self.official_act("use", "切换到官方账号 {n}？")).pack(side="left", padx=6)
        ttk.Button(b, text="删除所选", command=lambda: self.official_act("forget", "删除已保存的官方账号 {n}？")).pack(side="left")
        sv = ttk.LabelFrame(f, text="把当前登录的 Codex 账号保存为", padding=8)
        sv.pack(fill="x")
        name = self.entry(sv, "名字", 18)
        ttk.Button(sv, text="保存", command=lambda: name.get().strip() and self.run(
            ["codex", "save", name.get().strip(), "--force"])).pack(side="left", padx=8)

    def fp_state(self, kind):
        return ((self.state or {}).get("official_fp") or {}).get(kind) or {}

    def fp_fit(self, kind):
        """Offer only what the chosen model has."""
        w = self.fp_pick[kind]
        m = next((x for x in self.fp_state(kind).get("models") or [] if x["id"] == w["model"].get()), None)
        efforts = m["efforts"] if m else []
        w["effort"].configure(values=efforts)
        if w["effort"].get() not in efforts:
            w["effort"].set(efforts[0] if efforts else "")
        fast = bool(m and m["fast"])
        w["tick"].configure(state="normal" if fast else "disabled")
        if not fast:
            w["fast"].set(False)

    def fill_official(self):
        t = self.off_tree
        picked = t.selection()
        t.delete(*t.get_children())
        for kind, title in self.FP_KINDS:
            fp = self.fp_state(kind)
            w, choice = self.fp_pick[kind], fp.get("choice") or {}
            models = [m["id"] for m in fp.get("models") or []]
            w["model"].configure(values=models)
            if w["model"].get() not in models:   # the first time
                w["model"].set(choice.get("model") or (models[0] if models else ""))
                w["effort"].set(choice.get("effort") or "")
                w["fast"].set(bool(choice.get("fast")))
            self.fp_fit(kind)
            rows = [(a["name"], a.get("email") or "", bool(a.get("current")))
                    for a in (self.state.get(kind) or {}).get("officials") or []]
            if not any(r[2] for r in rows):
                rows.append((self.FP_CURRENT, "", True))
            for name, email, current in rows:
                iid = f"{kind}/{name}"
                r = (fp.get("results") or {}).get(name) or {}
                line = "测试中…" if iid in self.testing_fp else r.get("line", "")
                state = "" if name == self.FP_CURRENT else "已登录" if current else ("登录过期" if name in (fp.get("expired") or []) else "")
                t.insert("", "end", iid=iid, values=(self.fp_label(iid), title, email, state, line,
                                                     r.get("asked_for", ""), short(r.get("at"))))
        t.selection_set([i for i in picked if t.exists(i)])

    def official_act(self, verb, confirm):
        sel = self.off_tree.selection()
        if not sel:
            return
        kind, name = sel[0].split("/", 1)
        if name != self.FP_CURRENT:
            self.run([kind, "use", "official", name] if verb == "use" else [kind, verb, name], confirm=confirm.format(n=name))

    def test_fingerprint(self):
        sel = self.off_tree.selection()
        if not sel or sel[0] in self.testing_fp:
            return
        iid = sel[0]
        kind, name = iid.split("/", 1)
        w = self.fp_pick[kind]
        args = [kind, "fingerprint"] + ([name] if name != self.FP_CURRENT else [])
        args += ["--model", w["model"].get(), "--samples", "3", "--fast" if w["fast"].get() else "--no-fast"]
        if w["effort"].get():
            args += ["--effort", w["effort"].get()]
        if name in (self.fp_state(kind).get("expired") or []):
            if not messagebox.askyesno("ccauth", f"{name} 保存的登录已过期。\n\n先让 Codex 更新它的登录再测，更新后会存回这个账号。"
                                                 "当前正在用的账号不受影响。要继续吗？"):
                return
            args.append("--renew")
        self.testing_fp.add(iid)
        self.fill_official()
        self.update_busy_label()

        def work():
            code, text = run_cli(args, timeout=3000)

            def done():
                self.testing_fp.discard(iid)
                self.show(code == 0, text)
                self.refresh()
            return done

        self.background(work)

    # ---- Tab 3: Collaboration Mode (协作模式，支持反重力官方账号) ----

    def build_collab(self):
        f = ttk.Frame(self.nb, padding=12)
        self.nb.add(f, text="协作模式")
        top = ttk.Frame(f)
        top.pack(fill="x", pady=(0, 8))
        self.col_on = tk.BooleanVar()
        ttk.Checkbutton(top, text="开启六角色多模型协作模式（自动写入全局规则文件）", variable=self.col_on,
                        command=lambda: self.run(["collab", "on" if self.col_on.get() else "off"])).pack(side="left")
        self.col_calls_lbl = ttk.Label(top, text="", foreground="#555")
        self.col_calls_lbl.pack(side="right")

        self.col_prov_map = {}
        grid = ttk.LabelFrame(f, text="角色分工与模型动态绑定（支持直接选择反重力官方 Google 账号）", padding=12)
        grid.pack(fill="x")

        def add_combo(row, label, desc, on_pick, width=42):
            ttk.Label(grid, text=label, font=("Segoe UI", 9, "bold")).grid(row=row, column=0, sticky="w", pady=5)
            cb = ttk.Combobox(grid, width=width, state="readonly")
            cb.grid(row=row, column=1, sticky="w", padx=10, pady=5)
            cb.bind("<<ComboboxSelected>>", on_pick)
            ttk.Label(grid, text=desc, foreground="#555").grid(row=row, column=2, sticky="w", pady=5)
            return cb

        self.col_lead = add_combo(0, "主决策模型", "负责总决策、关键核心代码与核心论文写作",
                                  lambda _e: self.run(["collab", "lead", self.col_lead.get().split(" ")[0]]))
        self.col_lead.configure(values=["claude (默认，写入 CLAUDE.md)", "gemini (反重力 Antigravity，写入 GEMINI.md)", "codex (Codex 主代理，写入 AGENTS.md)"])

        self.col_gprov = add_combo(1, "Gemini 调用渠道", "可直接选反重力官方 Google 账号（免中转 Key）或公益站",
                                   lambda _e: self.run(["collab", "provider", self.col_prov_map.get(self.col_gprov.get(), "auto")]))
        self.col_writer = add_combo(2, "写作审核代理", "只出 Markdown 审核意见与汇报转述，交主决策模型改稿",
                                    lambda _e: self.run(["collab", "writers", self.col_writer.get()]))
        self.col_idea = add_combo(3, "Idea 代理", "科研创新点构思与瓶颈突破方案（默认 neon）",
                                  lambda _e: self.run(["collab", "idea-model", self.col_idea.get()]))
        self.col_exec = add_combo(4, "执行与监督代理", "实验脚本、批量跑数与常规代码数据核查（默认 sol）",
                                  lambda _e: self.run(["collab", "executor", self.col_exec.get()]))
        self.col_defend = add_combo(5, "防御性/理论审核", "严苛定理反例排查与泄漏挑刺（默认 astra，主模型取舍）",
                                    lambda _e: self.run(["collab", "defender", self.col_defend.get()]))
        self.col_fdraft = add_combo(6, "画图 1：生图构图", "视觉版式规划与高清初稿生成（默认 neon）",
                                    lambda _e: self.run(["collab", "figure", "--draft", self.col_fdraft.get()]))
        self.col_ftrace = add_combo(7, "画图 2：原生临摹", "生成可编辑 python-pptx / SVG 脚本并渲染（默认 sol）",
                                    lambda _e: self.run(["collab", "figure", "--trace", self.col_ftrace.get()]))
        self.col_frefine = add_combo(8, "画图 3：视觉微调", "双图对比审视与排版坐标精修（默认 neon）",
                                     lambda _e: self.run(["collab", "figure", "--refine", self.col_frefine.get()]))

    def fill_collab(self):
        c = self.state.get("collab") or {}
        self.col_on.set(bool(c.get("enabled")))
        self.col_calls_lbl.configure(text=f"今日协作调用：{c.get('calls_today', 0)} 次")
        lead = c.get("lead") or "claude"
        for v in self.col_lead.cget("values"):
            if v.startswith(lead):
                self.col_lead.set(v)
                break

        self.col_prov_map.clear()
        prov_labels = []
        auto_lbl = f"自动跟随第一栏反重力当前选择（当前：{c.get('provider_label') or c.get('provider') or '?'}）"
        self.col_prov_map[auto_lbl] = "auto"
        prov_labels.append(auto_lbl)
        for opt in c.get("official_options") or []:
            self.col_prov_map[opt["label"]] = opt["tag"]
            prov_labels.append(opt["label"])
        for st in self.state.get("stations") or []:
            if st.get("has_key"):
                gems = st.get("available_gemini") or []
                lbl = f"中转站：{st['name']}（{'实测: ' + ','.join(gems) if gems else '无实测 Gemini'}）"
                self.col_prov_map[lbl] = st["name"]
                prov_labels.append(lbl)
        self.col_gprov.configure(values=prov_labels)
        cur_setting = c.get("provider_setting") or "auto"
        picked_lbl = next((k for k, v in self.col_prov_map.items() if v == cur_setting), auto_lbl)
        self.col_gprov.set(picked_lbl)

        g_opts = c.get("gemini_options") or ["gemini-4-neon-high", "gemini-4-carbon-high"]
        c_opts = c.get("codex_options") or ["gpt-6.1-sol", "gpt-6.2-sol", "gpt-6-astra", "gpt-6.2-astra"]
        for cb, opts, val in (
            (self.col_writer, g_opts, c.get("model")),
            (self.col_idea, g_opts, c.get("idea_model")),
            (self.col_exec, c_opts, c.get("executor")),
            (self.col_defend, c_opts, c.get("defender")),
            (self.col_fdraft, g_opts, c.get("fig_draft")),
            (self.col_ftrace, c_opts, c.get("fig_trace")),
            (self.col_frefine, g_opts, c.get("fig_refine")),
        ):
            cb.configure(values=opts)
            if val:
                cb.set(val)

    # ---- Tab 4: Scientific Writing Rules (写作规则，默认开启 + research-builder 提取) ----

    def build_writing(self):
        f = ttk.Frame(self.nb, padding=10)
        self.nb.add(f, text="写作规则")

        top = ttk.Frame(f)
        top.pack(fill="x", pady=(0, 6))
        self.wrt_on = tk.BooleanVar(value=True)
        ttk.Checkbutton(top, text="启用科研与技术写作规则提示词自动注入（默认开启，可随时关闭）", variable=self.wrt_on,
                        command=lambda: self.run(["writing", "on" if self.wrt_on.get() else "off"])).pack(side="left")
        ttk.Button(top, text="扫描文稿违禁词…", command=self.check_manuscript_dialog).pack(side="right", padx=3)
        ttk.Button(top, text="开源主页 research-builder",
                   command=lambda: webbrowser.open("https://github.com/qzkinhit/research-builder")).pack(side="right", padx=3)
        ttk.Button(top, text="从 research-builder 自动提取最新词库",
                   command=lambda: self.run(["writing", "sync-rb"])).pack(side="right", padx=3)

        core = ttk.LabelFrame(f, text="软件内置三大核心总则（写死底座，源自开源体系 github.com/qzkinhit/research-builder）", padding=8)
        core.pack(fill="x", pady=(0, 6))
        ttk.Label(core, justify="left", wraplength=1040, foreground="#333", text=(
            "1. Remove all mannered prose：科学严谨，正文严禁破折号（—— / — / ---）和分号（；/ ;）句式，不滥用冒号解释与括号夹注，禁用修辞短句、对仗排比与拟人化表达。\n"
            "2. 格赖斯合作原则与四项会话准则：信息充分不冗余、论述真实有依据、回应紧扣问题、表达清晰有序，彻底杜绝 AI 口吻、元话术铺垫与谜语人悬念。\n"
            "3. 大同行线性可读性：假定审稿人为大同行，保证从前往后顺畅读懂，首次出现即给定义，图注表注自足，减少读者往后翻找定义。"
        )).pack(anchor="w")

        mid = ttk.Frame(f)
        mid.pack(fill="both", expand=True)

        # Left pane: Banned words
        left = ttk.LabelFrame(mid, text="科研写作禁用词红线（中英文双语 + 自定义）", padding=6)
        left.pack(side="left", fill="both", expand=True, padx=(0, 4))
        bcols = ("禁用词", "语种", "分类/来源", "状态")
        self.ban_tree = ttk.Treeview(left, columns=bcols, show="headings", height=7)
        for c, w in zip(bcols, (140, 50, 140, 60)):
            self.ban_tree.heading(c, text=c)
            self.ban_tree.column(c, width=w, anchor="w")
        self.ban_tree.pack(fill="both", expand=True)
        bb = ttk.Frame(left)
        bb.pack(fill="x", pady=(6, 0))
        self.ban_entry = ttk.Entry(bb, width=22)
        self.ban_entry.pack(side="left")
        ttk.Button(bb, text="添加违禁词", command=self.add_banned_word).pack(side="left", padx=4)
        ttk.Button(bb, text="停用/删除所选", command=self.toggle_selected_banned).pack(side="right")

        # Right pane: Terminology normalization
        right = ttk.LabelFrame(mid, text="科研术语规范对照（误用词 → 标准严谨术语）", padding=6)
        right.pack(side="left", fill="both", expand=True, padx=(4, 0))
        tcols = ("误用/不规范词", "标准严谨术语", "说明", "状态")
        self.term_tree = ttk.Treeview(right, columns=tcols, show="headings", height=7)
        for c, w in zip(tcols, (145, 195, 220, 55)):
            self.term_tree.heading(c, text=c)
            self.term_tree.column(c, width=w, anchor="w")
        self.term_tree.pack(fill="both", expand=True)
        tb = ttk.Frame(right)
        tb.pack(fill="x", pady=(6, 0))
        self.term_bad_e = self.entry(tb, "误用词", 12)
        self.term_good_e = self.entry(tb, "→ 标准术语", 16)
        ttk.Button(tb, text="添加规范", command=self.add_term_norm).pack(side="left", padx=6)
        ttk.Button(tb, text="停用/删除所选", command=self.toggle_selected_term).pack(side="right")

    def check_manuscript_dialog(self):
        paths = filedialog.askopenfilenames(
            title="选择待检文稿（.tex / .md / .txt / .docx / .pptx）",
            filetypes=[("学术与技术文稿", "*.tex *.md *.txt *.docx *.pptx"), ("所有文件", "*.*")])
        if paths:
            self.run(["writing", "check"] + list(paths))

    def add_banned_word(self):
        v = self.ban_entry.get().strip()
        if v:
            self.ban_entry.delete(0, "end")
            self.run(["writing", "ban", "add", v])

    def toggle_selected_banned(self):
        sel = self.ban_tree.selection()
        if not sel:
            return
        vals = self.ban_tree.item(sel[0], "values")
        word, status = vals[0], vals[3]
        self.run(["writing", "ban", "rm" if status == "生效" else "enable", word])

    def add_term_norm(self):
        b, g = self.term_bad_e.get().strip(), self.term_good_e.get().strip()
        if b and g:
            self.term_bad_e.delete(0, "end")
            self.term_good_e.delete(0, "end")
            self.run(["writing", "term", "add", b, g])

    def toggle_selected_term(self):
        sel = self.term_tree.selection()
        if not sel:
            return
        vals = self.term_tree.item(sel[0], "values")
        bad_w, status = vals[0], vals[3]
        self.run(["writing", "term", "rm" if status == "生效" else "enable", bad_w])

    def fill_writing(self):
        w = (self.state or {}).get("writing") or {}
        self.wrt_on.set(bool(w.get("enabled", True)))
        bt = self.ban_tree
        bt.delete(*bt.get_children())
        for item in w.get("banned_items") or []:
            bt.insert("", "end", values=(
                item["term"], item["lang"], item["cat"], "生效" if item.get("enabled") else "已停用"
            ))
        tt_tree = self.term_tree
        tt_tree.delete(*tt_tree.get_children())
        for item in w.get("term_items") or []:
            tt_tree.insert("", "end", values=(
                item["bad"], item["good"], item.get("note") or "", "生效" if item.get("enabled") else "已停用"
            ))

    # ---- Tab 5: Unified Call Logs (调用日志) ----

    def build_logs(self):
        f = ttk.Frame(self.nb, padding=10)
        self.nb.add(f, text="调用日志")
        bar = ttk.Frame(f)
        bar.pack(fill="x", pady=(0, 6))
        ttk.Label(bar, text="来源筛选：").pack(side="left")
        self.log_src = ttk.Combobox(bar, width=14, state="readonly", values=["all", "agy", "codex", "collab"])
        self.log_src.set("all")
        self.log_src.pack(side="left", padx=4)
        self.log_src.bind("<<ComboboxSelected>>", lambda _e: self.load_logs())
        ttk.Label(bar, text="（汇总反重力、Codex 与协作调用，绝不监控 Claude 官方账号）", foreground="#666").pack(side="left", padx=8)
        ttk.Button(bar, text="刷新日志", command=self.load_logs).pack(side="right")

        cols = ("时间", "来源", "结果", "去向", "模型", "耗时", "提问摘要")
        self.log_tree = ttk.Treeview(f, columns=cols, show="headings", height=12)
        for c, w in zip(cols, (80, 75, 65, 140, 210, 70, 410)):
            self.log_tree.heading(c, text=c)
            self.log_tree.column(c, width=w, anchor="w")
        self.log_tree.pack(fill="both", expand=True)

    def load_logs(self):
        src = self.log_src.get() or "all"

        def work():
            code, text = run_cli(["log", "--json", "-n", "200", "--source", src], timeout=30)

            def done():
                if code != 0:
                    return
                try:
                    rows = json.loads(text)
                except ValueError:
                    return
                t = self.log_tree
                t.delete(*t.get_children())
                for r in reversed(rows):
                    ts = (r.get("ts") or "")[11:19]
                    st = "成功" if r.get("ok") else f"失败 {r.get('status') or 0}"
                    ms = f"{(r.get('ms') or 0) / 1000:.1f}s"
                    t.insert("", "end", values=(ts, r.get("source") or "-", st, r.get("route") or "-",
                                                r.get("model") or "-", ms, (r.get("user") or "").replace("\n", " ")[:120]))

            return done

        self.background(work)

    # ---- Tab 5: Unified Station Management, Check-in & Multi-Select Hot 100 Probe ----

    def build_stations(self):
        self.tab_stations = ttk.Frame(self.nb, padding=10)
        self.nb.add(self.tab_stations, text="中转站管理与签到")

        top = ttk.Frame(self.tab_stations)
        top.pack(fill="x", pady=(0, 6))
        self.sched = tk.BooleanVar()
        ttk.Checkbutton(top, text="自动每日签到与巡检（任务计划程序，默认每日一次查余额与测模型）", variable=self.sched,
                        command=lambda: self.run(["agy", "checkin", "--install" if self.sched.get() else "--uninstall"])
                        ).pack(side="left")
        ttk.Button(top, text="全部立即签到", command=lambda: self.run(["agy", "checkin"])).pack(side="right", padx=3)
        ttk.Button(top, text="全部查余额", command=lambda: self.run(["station", "balance"])).pack(side="right", padx=3)
        ttk.Button(top, text="全部实测模型", command=lambda: self.enqueue_probe(None)).pack(side="right", padx=3)

        self.probe_calibrate = tk.BooleanVar(value=False)
        cal_row = ttk.Frame(self.tab_stations)
        cal_row.pack(fill="x", pady=(0, 4))
        ttk.Label(cal_row, foreground="#555",
                  text="支持按住 Ctrl / Shift 多选多站批量测活（采用 lm-detector 300 整数盲测同步识别 83 模型真身指纹与降档/换壳/降智）。"
                  ).pack(side="left")
        ttk.Checkbutton(cal_row, text="3题校准盲测（解锁百分比置信度）", variable=self.probe_calibrate).pack(side="right")

        cols = ("站点", "Key", "余额", "签到状态", "今日已测", "检测队列", "实测可用模型")
        self.st_tree = ttk.Treeview(self.tab_stations, columns=cols, show="headings", height=9, selectmode="extended")
        for c, w in zip(cols, (130, 80, 125, 130, 80, 90, 420)):
            self.st_tree.heading(c, text=c)
            self.st_tree.column(c, width=w, anchor="w")
        self.st_tree.pack(fill="both", expand=True)

        act = ttk.Frame(self.tab_stations)
        act.pack(fill="x", pady=6)
        ttk.Button(act, text="全选有Key站点", command=self.select_all_key_stations).pack(side="left")
        ttk.Button(act, text="选今日未测", command=self.select_unprobed_today).pack(side="left", padx=4)
        ttk.Button(act, text="实测所选站点模型（支持多选/排队）",
                   command=lambda: self.selected_all(self.st_tree) and self.enqueue_probe(self.selected_all(self.st_tree))
                   ).pack(side="left", padx=8)
        ttk.Button(act, text="单站查余额", command=lambda: self.selected(self.st_tree) and self.run(
            ["station", "balance", self.selected(self.st_tree)])).pack(side="left", padx=4)
        ttk.Button(act, text="单站签到", command=lambda: self.selected(self.st_tree) and self.run(
            ["agy", "checkin", self.selected(self.st_tree)])).pack(side="left", padx=4)
        ttk.Button(act, text="打开官网", command=self.open_station_website).pack(side="left", padx=4)
        ttk.Button(act, text="查看账号/Key", command=self.edit_station_key_dialog).pack(side="left", padx=4)
        ttk.Button(act, text="删除所选", command=lambda: self.selected(self.st_tree) and self.run(
            ["station", "rm", self.selected(self.st_tree)],
            confirm=f"删除中转站 {self.selected(self.st_tree)}？")).pack(side="right")

        add = ttk.LabelFrame(self.tab_stations, text="新增或更新中转站 / 签到账号（一账号对应一 Key）", padding=8)
        add.pack(fill="x", pady=(4, 0))
        r1 = ttk.Frame(add)
        r1.pack(fill="x")
        self.s_name = self.entry(r1, "名字", 13)
        self.s_url = self.entry(r1, "地址", 26)
        self.s_key = self.entry(r1, "API Key", 26, show="•")
        ttk.Label(r1, text="签到方式").pack(side="left", padx=(8, 4))
        self.s_mode = ttk.Combobox(r1, width=10, state="readonly", values=["none", "newapi", "login", "browser", "sub2api"])
        self.s_mode.set("none")
        self.s_mode.pack(side="left")

        r2 = ttk.Frame(add)
        r2.pack(fill="x", pady=(6, 0))
        self.s_user = self.entry(r2, "用户名/邮箱(可空)", 18)
        self.s_uid = self.entry(r2, "用户ID(可空)", 10)
        self.s_pw = self.entry(r2, "签到密码(可空)", 16, show="•")
        ttk.Button(r2, text="保存中转站", command=self.save_new_station).pack(side="left", padx=10)

    def select_all_key_stations(self):
        self.st_tree.selection_remove(*self.st_tree.selection())
        for iid in self.st_tree.get_children():
            vals = self.st_tree.item(iid, "values")
            if vals and vals[1] != "未配Key":
                self.st_tree.selection_add(iid)

    def select_unprobed_today(self):
        self.st_tree.selection_remove(*self.st_tree.selection())
        for iid in self.st_tree.get_children():
            vals = self.st_tree.item(iid, "values")
            if vals and vals[1] != "未配Key" and str(vals[4]).startswith("0/"):
                self.st_tree.selection_add(iid)

    def open_station_website(self):
        name = self.selected(self.st_tree)
        if not name:
            return
        st = next((x for x in (self.state.get("stations") or []) if x["name"] == name), {})
        u = (st.get("url") or "").strip()
        if u:
            if not u.startswith(("http://", "https://")):
                u = "https://" + u
            webbrowser.open(u)

    def edit_station_key_dialog(self):
        name = self.selected(self.st_tree)
        if not name:
            return
        code, raw = run_cli(["station", "secret", name], timeout=15)
        sec = {}
        if code == 0 and raw:
            try:
                sec = json.loads(raw)
            except Exception:
                sec = {}
        st = next((x for x in (self.state.get("stations") or []) if x["name"] == name), {})
        win = tk.Toplevel(self.root)
        win.title(f"站点凭据与配置：{name}")
        self.place(win, 620, 310)
        win.transient(self.root)

        frm = ttk.Frame(win, padding=12)
        frm.pack(fill="both", expand=True)

        def copy_val(v):
            s = v.get().strip()
            if s:
                self.root.clipboard_clear()
                self.root.clipboard_append(s)
                self.root.update()

        url_var = tk.StringVar(value=sec.get("url") or st.get("url") or "")
        user_var = tk.StringVar(value=sec.get("username") or st.get("username") or "")
        pw_var = tk.StringVar(value=sec.get("password") or "")
        key_var = tk.StringVar(value=sec.get("key") or "")

        r0 = ttk.Frame(frm)
        r0.pack(fill="x", pady=4)
        ttk.Label(r0, text="中转站官网", width=11).pack(side="left")
        ttk.Entry(r0, textvariable=url_var).pack(side="left", fill="x", expand=True, padx=4)
        ttk.Button(r0, text="复制", width=6, command=lambda: copy_val(url_var)).pack(side="left", padx=2)
        ttk.Button(r0, text="打开官网", width=9, command=lambda: url_var.get().strip() and webbrowser.open(
            url_var.get().strip() if url_var.get().strip().startswith(("http://", "https://"))
            else "https://" + url_var.get().strip())).pack(side="left", padx=2)

        r1 = ttk.Frame(frm)
        r1.pack(fill="x", pady=4)
        ttk.Label(r1, text="登录账号", width=11).pack(side="left")
        ttk.Entry(r1, textvariable=user_var).pack(side="left", fill="x", expand=True, padx=4)
        ttk.Button(r1, text="复制", width=6, command=lambda: copy_val(user_var)).pack(side="left", padx=2)

        r2 = ttk.Frame(frm)
        r2.pack(fill="x", pady=4)
        ttk.Label(r2, text="登录密码", width=11).pack(side="left")
        pw_ent = ttk.Entry(r2, textvariable=pw_var, show="•")
        pw_ent.pack(side="left", fill="x", expand=True, padx=4)
        pw_shown = {"v": False}

        def toggle_pw():
            pw_shown["v"] = not pw_shown["v"]
            pw_ent.configure(show="" if pw_shown["v"] else "•")
            pw_btn.configure(text="隐藏" if pw_shown["v"] else "显示")

        pw_btn = ttk.Button(r2, text="显示", width=6, command=toggle_pw)
        pw_btn.pack(side="left", padx=2)
        ttk.Button(r2, text="复制", width=6, command=lambda: copy_val(pw_var)).pack(side="left", padx=2)

        r3 = ttk.Frame(frm)
        r3.pack(fill="x", pady=4)
        ttk.Label(r3, text="API Key", width=11).pack(side="left")
        key_ent = ttk.Entry(r3, textvariable=key_var, show="•")
        key_ent.pack(side="left", fill="x", expand=True, padx=4)
        key_shown = {"v": False}

        def toggle_key():
            key_shown["v"] = not key_shown["v"]
            key_ent.configure(show="" if key_shown["v"] else "•")
            key_btn.configure(text="隐藏" if key_shown["v"] else "显示")

        key_btn = ttk.Button(r3, text="显示", width=6, command=toggle_key)
        key_btn.pack(side="left", padx=2)
        ttk.Button(r3, text="复制", width=6, command=lambda: copy_val(key_var)).pack(side="left", padx=2)

        btns = ttk.Frame(frm)
        btns.pack(fill="x", pady=(14, 0))

        def do_save():
            u = url_var.get().strip()
            if not u:
                return
            args = ["station", "save", name, "--url", u, "--user", user_var.get().strip()]
            if key_var.get().strip():
                args += ["--key", key_var.get().strip()]
            pw = pw_var.get() or None
            win.destroy()
            self.run(args, stdin_text=pw)

        ttk.Button(btns, text="取消", command=win.destroy).pack(side="right", padx=4)
        ttk.Button(btns, text="保存修改", command=do_save).pack(side="right", padx=4)

    def save_new_station(self):
        n, u, k = self.s_name.get().strip(), self.s_url.get().strip(), self.s_key.get().strip()
        if not n or not u:
            return
        args = ["station", "save", n, "--url", u, "--mode", self.s_mode.get(),
                "--user", self.s_user.get().strip(), "--uid", self.s_uid.get().strip()]
        if k:
            args += ["--key", k]
        pw = self.s_pw.get() or None
        self.s_key.delete(0, "end")
        self.s_pw.delete(0, "end")
        self.run(args, stdin_text=pw)

    def fill_stations(self):
        if not self.state:
            return
        ck = self.state.get("checkin") or {}
        self.sched.set(bool(ck.get("scheduled")))
        prev_sel = set(self.selected_all(self.st_tree))
        t = self.st_tree
        t.delete(*t.get_children())
        today = datetime.date.today().isoformat()
        max_daily = ((self.state.get("probe") or {}).get("daily_max")) or 2
        for st in self.state.get("stations") or []:
            n = st["name"]
            r = (ck.get("records") or {}).get(n) or {}
            if st.get("checkin_mode", "none") == "none":
                ck_txt = "仅 API Key"
            elif r.get("status") == "error":
                ck_txt = "失败"
            elif r.get("date") == today:
                aw = r.get("awarded")
                ck_txt = "今日已签" + (f" +${aw:.2f}" if aw is not None else "")
            else:
                ck_txt = "今日未签"
            q_state = "检测中…" if n in self.active_probes else ("排队中" if n in self.probe_queue else "空闲")
            avail = st.get("available_models") or []
            fp_map = st.get("model_fingerprints") or {}
            if avail:
                parts = []
                for m in avail:
                    fp = fp_map.get(m) or {}
                    lbl = fp.get("label") or ""
                    fm = fp.get("fast_mode") or {}
                    fst = fm.get("status") or ""
                    ftag = {"supported": "⚡Fast", "likely": "Fast疑似", "downgraded": "无Fast", "unsupported": "不支持Fast"}.get(fst, "")
                    tags = [t for t in (lbl, ftag) if t]
                    parts.append(f"{m}[{'/'.join(tags)}]" if tags else m)
                avail_txt = "✓ " + "、".join(parts)
            else:
                avail_txt = "✗ 无可用模型" if st.get("probed_at") else "尚未实测"
            iid = t.insert("", "end", values=(
                n,
                ("…" + st.get("key_tail", "")) if st.get("has_key") else "未配Key",
                fmt_balance(st.get("balance")),
                ck_txt,
                f"{st.get('today_probes', 0)}/{max_daily} 次",
                q_state,
                avail_txt,
            ))
            if n in prev_sel:
                t.selection_add(iid)

    # ---- Tab 6: Claude Official Accounts ----

    def build_accounts(self, title, prefix, note):
        f = ttk.Frame(self.nb, padding=10)
        self.nb.add(f, text=title)
        cur = ttk.Label(f, text="当前账号：")
        cur.pack(anchor="w")
        ttk.Label(f, text=note, foreground="#666").pack(anchor="w", pady=(2, 6))
        cols = ("名字", "账号", "保存时间", "当前")
        tree = ttk.Treeview(f, columns=cols, show="headings", height=8)
        for c, w in zip(cols, (120, 300, 160, 60)):
            tree.heading(c, text=c)
            tree.column(c, width=w, anchor="w")
        tree.pack(fill="both", expand=True)
        b = ttk.Frame(f)
        b.pack(fill="x", pady=8)

        def act(verb, confirm, extra=()):
            n = self.selected(tree)
            if n:
                self.run(prefix + [verb, n] + list(extra), confirm=confirm.format(n=n))

        ttk.Button(b, text="切换到所选", command=lambda: act("use", "切换到 {n}？")).pack(side="left")
        ttk.Button(b, text="用当前账号覆盖所选", command=lambda: act("save", "用当前登录的账号覆盖 {n}？", ["--force"])
                   ).pack(side="left", padx=6)
        ttk.Button(b, text="删除所选", command=lambda: act("rm", "删除 {n}？")).pack(side="left")
        sv = ttk.LabelFrame(f, text="把当前登录的账号保存为", padding=8)
        sv.pack(fill="x")
        name = self.entry(sv, "名字", 18)
        ttk.Button(sv, text="保存", command=lambda: self.run(prefix + ["save", name.get()])).pack(side="left", padx=8)
        return {"tree": tree, "cur": cur}

    def fill_accounts(self, w, data):
        w["cur"].configure(text="当前账号：" + (data.get("current") or "未登录"))
        t = w["tree"]
        t.delete(*t.get_children())
        for p in data["profiles"]:
            t.insert("", "end", values=(p["name"], p.get("email") or "", short(p.get("savedAt")),
                                        "✓" if p.get("current") else ""))


def main():
    if sys.argv[1:2] == ["--background"]:
        sys.exit(background(sys.argv[2:]))
    root = tk.Tk()
    app = App(root, selftest="--selftest" in sys.argv)
    root.mainloop()
    if app.selftest_ok is False:
        sys.exit(1)


if __name__ == "__main__":
    main()

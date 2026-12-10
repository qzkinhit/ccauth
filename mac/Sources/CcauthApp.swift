// ccauth for macOS: a native front end for the ccauth command-line tool.
// Every action runs `ccauth ...`; the window reads `ccauth state` (JSON) to draw itself.

import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - State decoded from `ccauth state`

struct AppState: Decodable {
    var version: String
    var claude: Accounts
    var stations: [StationInfo]?
    var balances: [String: BalanceInfo]?
    var agy: Agy
    var checkin: Checkin
    var probe: ProbeState?
    var codex: CodexState
    var collab: CollabState?
}

struct BalanceInfo: Decodable {
    var left: Double?
    var used: Double?
    var at: String?
    var error: String?
}

struct UnavailBrief: Decodable, Hashable {
    var model: String
    var reason: String
}

struct StationInfo: Decodable, Identifiable {
    var name: String
    var url: String?
    var has_key: Bool
    var key_tail: String
    var checkin_mode: String
    var username: String?
    var user_id: String?
    var has_token: Bool?
    var has_password: Bool?
    var in_agy: Bool
    var in_codex: Bool
    var balance: BalanceInfo?
    var probed_at: String?
    var today_probes: Int?
    var available_models: [String]?
    var available_gemini: [String]?
    var available_native_gemini: [String]?
    var available_codex: [String]?
    var unavailable_models: [UnavailBrief]?
    var id: String { name }
}

struct OfficialOption: Decodable, Hashable {
    var tag: String
    var label: String
}

struct CollabState: Decodable {
    var enabled: Bool
    var lead: String?
    var provider: String?
    var provider_label: String?
    var provider_setting: String?
    var official_available: Bool?
    var official_options: [OfficialOption]?
    var codex_provider: String?
    var model: String?
    var writers: [String]?
    var writer_options: [String]?
    var idea_model: String?
    var executor: String?
    var executor_alt: [String]?
    var executor_options: [String]?
    var defender: String?
    var defender_alt: [String]?
    var fig_draft: String?
    var fig_trace: String?
    var fig_refine: String?
    var gemini_options: [String]?
    var codex_options: [String]?
    var model_hints: [String: String]?
    var calls_today: Int?
    var reserve_usd: Double?
}

struct Accounts: Decodable {
    var current: String?
    var profiles: [Profile]
}

struct Profile: Decodable, Identifiable {
    var name: String
    var email: String?
    var savedAt: String?
    var current: Bool
    var id: String { name }
}

struct OfficialAccount: Decodable, Identifiable {
    var name: String
    var email: String?
    var savedAt: String?
    var current: Bool
    var id: String { name }
}

struct Agy: Decodable {
    var active: String
    var bridge: Bool
    var officials: [OfficialAccount]?
    var session_saved: Bool
    var providers: [Provider]
}

struct Provider: Decodable, Identifiable {
    var name: String
    var url: String?
    var key_tail: String
    var models: [String]
    var cheap: String?
    var writer: String?
    var hint: Bool
    var fallback: String?
    var account: String?
    var exhausted: Bool
    var balance: BalanceInfo?
    var available_gemini: [String]?
    var available_native_gemini: [String]?
    var unavailable_models: [UnavailBrief]?
    var probed_at: String?
    var id: String { name }
}

struct Checkin: Decodable {
    var records: [String: CheckinRecord]
    var scheduled: Bool
}

struct CheckinRecord: Decodable {
    var at: String?
    var date: String?
    var status: String?
    var awarded: Double?
    var balance: Double?
    var error: String?
}

struct ProbeState: Decodable {
    var checked_at: String?
    var checked_date: String?
    var daily_max: Int?
    var targets: [String]?
    var results: [ModelProbe]
}

struct ModelProbe: Decodable, Identifiable {
    var site: String
    var model: String?
    var available: Bool?
    var endpoint: String?
    var elapsed_ms: Int?
    var http_status: Int?
    var reason: String
    var checked_at: String
    var id: String { site + "::" + (model ?? "(catalog)") }
}

struct RouteHopUI: Decodable, Hashable {
    var name: String
    var model: String
    var status: String
    var reason: String
}

struct RouteTierUI: Decodable, Identifiable {
    var index: Int
    var model: String
    var hops: [RouteHopUI]
    var id: Int { index }
}

struct CodexState: Decodable {
    var enabled: Bool
    var active_mode: String?
    var officials: [OfficialAccount]?
    var stations: [String]?
    var main: String?
    var subagent: String?
    var subagent_effort: String?
    var relay: String?
    var upstream: String?
    var ccswitch_model: String?
    var fallback_models: [String]?
    var routes_ui: [RouteTierUI]?
    var model_options: [String]?
    var router: Bool
}

// MARK: - Running the command-line tool

enum Runner {
    static func firstExisting(_ paths: [String]) -> String? {
        paths.first { FileManager.default.isExecutableFile(atPath: $0) || FileManager.default.fileExists(atPath: $0) }
    }

    static var script: String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return firstExisting([home + "/.local/bin/ccauth"] + [Bundle.main.path(forResource: "ccauth", ofType: nil)].compactMap { $0 })
    }

    static var python: String? {
        firstExisting(["/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"])
    }

    static func exec(_ args: [String], input: String? = nil) async -> (Int32, String) {
        guard let py = python, let sc = script else {
            return (127, "找不到 python3 或 ccauth。请先安装 ccauth：https://github.com/qzkinhit/ccauth")
        }
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: py)
                p.arguments = [sc] + args
                var env = ProcessInfo.processInfo.environment
                env["CCAUTH_LANG"] = env["CCAUTH_LANG"] ?? "zh"
                env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
                p.environment = env
                let out = Pipe()
                p.standardOutput = out
                p.standardError = out
                let inp = Pipe()
                p.standardInput = inp
                do {
                    try p.run()
                } catch {
                    cont.resume(returning: (126, "无法运行 ccauth：\(error.localizedDescription)"))
                    return
                }
                if let input = input {
                    inp.fileHandleForWriting.write((input + "\n").data(using: .utf8)!)
                }
                try? inp.fileHandleForWriting.close()
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                cont.resume(returning: (p.terminationStatus, String(data: data, encoding: .utf8) ?? ""))
            }
        }
    }
}

// MARK: - Store

@MainActor
final class Store: ObservableObject {
    @Published var page: Page? = .agy
    @Published var state: AppState?
    @Published var quotaLoading = false
    @Published var probing = false
    @Published var activeProbeSites: Set<String> = []
    @Published var queuedProbeSites: [String] = []
    @Published var busy = false
    @Published var output = ""
    @Published var outputOK = true
    @Published var showOutput = false
    @Published var loadError: String?
    @Published var showExportSheet = false
    private var queuedForceSites: Set<String> = []

    func refresh() async {
        let (code, text) = await Runner.exec(["state"])
        guard code == 0, let data = text.data(using: .utf8) else {
            loadError = text.isEmpty ? "ccauth state 返回 \(code)" : text
            return
        }
        do {
            state = try JSONDecoder().decode(AppState.self, from: data)
            loadError = nil
        } catch {
            loadError = "无法解析 ccauth state 的输出：\(error)"
        }
    }

    func run(_ args: [String], input: String? = nil, confirm: String? = nil) {
        if let confirm = confirm {
            let alert = NSAlert()
            alert.messageText = confirm
            alert.addButton(withTitle: "确定")
            alert.addButton(withTitle: "取消")
            if alert.runModal() != .alertFirstButtonReturn { return }
        }
        Task {
            busy = true
            let (code, text) = await Runner.exec(args, input: input)
            output = text.trimmingCharacters(in: .whitespacesAndNewlines)
            outputOK = code == 0
            showOutput = true
            await refresh()
            busy = false
        }
    }

    func refreshBalances(station: String? = nil) {
        Task {
            quotaLoading = true
            var cmd = ["station", "balance"]
            if let station = station { cmd.append(station) }
            let (code, text) = await Runner.exec(cmd)
            output = text.trimmingCharacters(in: .whitespacesAndNewlines)
            outputOK = code == 0
            if code != 0 || station != nil {
                showOutput = true
            }
            await refresh()
            quotaLoading = false
        }
    }

    func probeButtonLabel(for site: String, normal: String = "测模型") -> String {
        if activeProbeSites.contains(site) { return "检测中…" }
        if queuedProbeSites.contains(site) { return "排队中(取消)" }
        return normal
    }

    func toggleOrEnqueueProbe(_ requested: [String] = []) {
        let allKeyStations = (state?.stations ?? []).filter(\.has_key)
        let stationMap = Dictionary(uniqueKeysWithValues: allKeyStations.map { ($0.name, $0) })

        // Single-station click on an already-queued station cancels it from the waiting queue.
        if requested.count == 1, let single = requested.first {
            if activeProbeSites.contains(single) { return }
            if let idx = queuedProbeSites.firstIndex(of: single) {
                queuedProbeSites.remove(at: idx)
                queuedForceSites.remove(single)
                return
            }
        }

        let targets = requested.isEmpty ? allKeyStations.map(\.name) : requested.filter {
            !activeProbeSites.contains($0) && !queuedProbeSites.contains($0)
        }
        guard !targets.isEmpty else { return }

        let maxDaily = state?.probe?.daily_max ?? 2
        let overLimit = targets.filter { (stationMap[$0]?.today_probes ?? 0) >= maxDaily }
        let underLimit = targets.filter { (stationMap[$0]?.today_probes ?? 0) < maxDaily }

        var finalTargets = targets
        var useForce = false
        if !overLimit.isEmpty {
            let alert = NSAlert()
            alert.messageText = "防封号提示：每日建议只测 1～2 次"
            alert.informativeText = "以下站点今天已用 Hot 100 编程题实测满 \(maxDaily) 次：\n\(overLimit.joined(separator: "、"))\n\n频繁发起模型检测容易触发公益站/中转站风控封号。"
            if !underLimit.isEmpty {
                alert.addButton(withTitle: "仅测未满 \(maxDaily) 次的站点（\(underLimit.count) 个）")
                alert.addButton(withTitle: "强制全部重测（\(targets.count) 个）")
                alert.addButton(withTitle: "取消")
                let resp = alert.runModal()
                if resp == .alertFirstButtonReturn {
                    finalTargets = underLimit
                    useForce = false
                } else if resp == .alertSecondButtonReturn {
                    finalTargets = targets
                    useForce = true
                } else {
                    return
                }
            } else {
                alert.addButton(withTitle: "取消（推荐）")
                alert.addButton(withTitle: "仍要强制重测")
                let resp = alert.runModal()
                if resp == .alertSecondButtonReturn {
                    finalTargets = targets
                    useForce = true
                } else {
                    return
                }
            }
        }

        for n in finalTargets where !activeProbeSites.contains(n) && !queuedProbeSites.contains(n) {
            queuedProbeSites.append(n)
            if useForce { queuedForceSites.insert(n) }
        }
        drainProbeQueue()
    }

    private func drainProbeQueue() {
        guard !probing, !queuedProbeSites.isEmpty else { return }
        probing = true
        Task {
            defer {
                probing = false
                activeProbeSites.removeAll()
            }
            while !queuedProbeSites.isEmpty {
                let batch = queuedProbeSites
                queuedProbeSites.removeAll()
                let batchForce = batch.contains { queuedForceSites.contains($0) }
                for b in batch { queuedForceSites.remove(b) }
                activeProbeSites = Set(batch)

                var cmd = ["probe", batch.joined(separator: ",")]
                if batchForce { cmd.append("--force") }
                let (code, text) = await Runner.exec(cmd)
                activeProbeSites.removeAll()
                await refresh()
                output = text.trimmingCharacters(in: .whitespacesAndNewlines)
                outputOK = code == 0
                showOutput = true
            }
        }
    }

    func importConfigDialog() {
        let panel = NSOpenPanel()
        panel.title = "导入 ccauth 配置文件"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            run(["import", url.path])
        }
    }
}

// MARK: - Helpers & Spacious Layout Primitives

func pickerOptions(_ list: [String], current: String?, off: String?, hints: [String: String] = [:]) -> [(String, String)] {
    var out: [(String, String)] = []
    if let off = off { out.append(("off", off)) }
    for m in list {
        if let h = hints[m], !h.isEmpty {
            out.append((m, "\(m)（\(h)）"))
        } else {
            out.append((m, m))
        }
    }
    if let c = current, !c.isEmpty, c != "off", !list.contains(c) {
        let h = hints[c] ?? "当前已选"
        out.append((c, "\(c)（\(h)）"))
    }
    return out
}

func shortTime(_ iso: String?) -> String {
    guard let s = iso, s.count >= 16 else { return "" }
    return String(s.prefix(16)).replacingOccurrences(of: "T", with: " ")
}

func formatBalance(_ b: BalanceInfo?) -> String {
    guard let b = b else { return "余额未查询" }
    let t = shortTime(b.at)
    let suffix = t.isEmpty ? "" : "（\(String(t.dropFirst(5)))）"
    if let left = b.left {
        if let err = b.error, !err.isEmpty {
            return String(format: "上次 $%.2f%@ [刷新失败]", left, suffix)
        }
        return String(format: "余额 $%.2f%@", left, suffix)
    }
    if let used = b.used {
        return String(format: "不限额 key，已用 $%.2f%@", used, suffix)
    }
    if let err = b.error, !err.isEmpty {
        return "查询失败：\(err.prefix(24))"
    }
    return "余额未查询"
}

func checkinModeLabel(_ mode: String) -> String {
    switch mode {
    case "newapi": return "站内按钮签到"
    case "login": return "登录即签到"
    case "browser": return "浏览器过盾签到"
    case "sub2api": return "Sub2API 签到"
    default: return "仅 API Key"
    }
}

struct StatusDot: View {
    var on: Bool
    var onText: String
    var offText: String
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(on ? Color.green : Color.secondary.opacity(0.5)).frame(width: 8, height: 8)
            Text(on ? onText : offText)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(on ? .primary : .secondary)
        }
    }
}

struct Tag: View {
    var text: String
    var color: Color = .accentColor
    var body: some View {
        Text(text)
            .font(.caption)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 8)
            .padding(.vertical, 2.5)
            .foregroundStyle(color == .accentColor ? Color.primary : color)
            .background(Capsule().fill(color.opacity(0.16)))
    }
}

/// Full-width scrollable page container (replaces macOS `FormStyle.grouped`'s cramped ~500pt column cap).
struct PageScroll<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                content
            }
            .frame(maxWidth: 1020, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }
}

/// Native macOS grouped card section with full width, non-truncating header actions, and optional footer.
struct CardSection<Header: View, Content: View>: View {
    var footer: String? = nil
    @ViewBuilder var content: Content
    @ViewBuilder var header: Header

    init(footer: String? = nil, @ViewBuilder content: () -> Content, @ViewBuilder header: () -> Header) {
        self.footer = footer
        self.content = content()
        self.header = header()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                header
            }
            .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 12) {
                content
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.78))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 1)
            )

            if let footer = footer, !footer.isEmpty {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }
}

extension CardSection where Header == AnyView {
    init(_ title: String, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.footer = footer
        self.content = content()
        self.header = AnyView(Text(title).font(.headline))
    }
}

/// Flow layout that wraps tags, chips, and badges onto the next line instead of clipping horizontally.
struct FlowRow: Layout {
    var hSpacing: CGFloat = 8
    var vSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowH: CGFloat = 0
        var usedW: CGFloat = 0
        for sub in subviews {
            let sz = sub.sizeThatFits(.unspecified)
            if x > 0 && x + sz.width > maxW {
                usedW = max(usedW, x - hSpacing)
                x = 0
                y += rowH + vSpacing
                rowH = 0
            }
            x += sz.width + hSpacing
            rowH = max(rowH, sz.height)
        }
        usedW = max(usedW, max(0, x - hSpacing))
        return CGSize(width: proposal.width ?? usedW, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowH: CGFloat = 0
        for sub in subviews {
            let sz = sub.sizeThatFits(.unspecified)
            if x > bounds.minX && x + sz.width > bounds.maxX {
                x = bounds.minX
                y += rowH + vSpacing
                rowH = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + hSpacing
            rowH = max(rowH, sz.height)
        }
    }
}

/// Clean two-column setting row whose label and control never squeeze each other into ellipsis.
struct FieldRow<Control: View>: View {
    var title: String
    var subtitle: String? = nil
    @ViewBuilder var control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body)
                if let subtitle = subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control
        }
    }
}

// MARK: - Export Configuration Sheet

struct ExportConfigSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var includeKeys = true
    @State private var includeCheckinSecrets = false
    @State private var includeOfficial = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("导出 ccauth 配置").font(.title3).bold()
            Text("可将当前的中转站地址、分流路由与六角色协作模式一键打包为 JSON 文件分享给朋友，或用于多台电脑迁移备份。")
                .font(.callout).foregroundStyle(.secondary)

            Toggle("包含中转站 API Key（朋友导入后可直接使用这些公益站与中转站）", isOn: $includeKeys)
            Toggle("包含签到账号密码与系统访问令牌（分享给他人建议不勾选）", isOn: $includeCheckinSecrets)
            Toggle("包含个人官方账号登录态（Claude / Google / Codex OAuth，仅本人迁移电脑时勾选）", isOn: $includeOfficial)

            if !includeKeys {
                Text("当前为脱敏模板导出：仅导出站点地址、Codex 路由结构与协作模式分工，朋友导入后在「中转站管理与签到」填入自己的 Key 即可。")
                    .font(.caption).foregroundStyle(.orange)
            }

            HStack(spacing: 10) {
                Spacer()
                Button("取消") { dismiss() }
                    .fixedSize(horizontal: true, vertical: false)
                Button("选择保存位置并导出…") {
                    let panel = NSSavePanel()
                    panel.title = "导出 ccauth 配置"
                    panel.allowedContentTypes = [.json]
                    panel.nameFieldStringValue = includeKeys ? "ccauth-config.json" : "ccauth-template-nokeys.json"
                    if panel.runModal() == .OK, let url = panel.url {
                        var args = ["export", url.path]
                        if !includeKeys { args.append("--no-keys") }
                        if includeCheckinSecrets { args.append("--include-checkin-secrets") }
                        if includeOfficial { args.append("--include-official") }
                        dismiss()
                        store.run(args)
                    }
                }
                .buttonStyle(.borderedProminent)
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.top, 6)
        }
        .padding(20)
        .frame(width: 560)
    }
}

// MARK: - Tab 1: Antigravity (反重力)

struct AgyView: View {
    @EnvironmentObject var store: Store
    let s: AppState
    @State private var pickStation = ""
    @State private var newName = ""
    @State private var newURL = ""
    @State private var newKey = ""
    @State private var accountName = ""

    var candidateStations: [StationInfo] {
        (s.stations ?? []).filter { $0.has_key && !$0.in_agy }
    }

    var selectedCandidate: StationInfo? {
        candidateStations.first { $0.name == pickStation } ?? candidateStations.first
    }

    var body: some View {
        PageScroll {
            CardSection("Google 官方账号") {
                let list = s.agy.officials ?? []
                if list.isEmpty {
                    Text("还没有保存的官方账号。在 Antigravity 里登录 Google 账号后，在下面起个名字保存。")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(list.enumerated()), id: \.element.id) { idx, a in
                    if idx > 0 { Divider() }
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text(a.name).font(.headline).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                                if a.current && s.agy.active == "official" {
                                    Tag(text: "使用中", color: .green)
                                } else if a.current {
                                    Tag(text: "已登录")
                                }
                            }
                            Text("\(a.email ?? "?")  ·  保存于 \(shortTime(a.savedAt))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 12)
                        HStack(spacing: 8) {
                            Button(a.current && s.agy.active == "official" ? "当前使用" : "切换到这个账号") {
                                store.run(["agy", "use", "official", a.name],
                                          confirm: "切换到官方账号 \(a.name)（\(a.email ?? "")）？切换后需完全退出 Antigravity 再打开。")
                            }
                            .disabled(a.current && s.agy.active == "official")
                            Button("删除", role: .destructive) {
                                store.run(["agy", "forget", a.name], confirm: "删除已保存的官方账号 \(a.name)？")
                            }
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
                if !list.isEmpty { Divider() }
                HStack(spacing: 10) {
                    Text("保存当前登录账号为").fixedSize(horizontal: true, vertical: false)
                    TextField("名字，如 work", text: $accountName)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)
                    Button("保存账号") {
                        store.run(["agy", "save", accountName])
                        accountName = ""
                    }
                    .disabled(accountName.trimmingCharacters(in: .whitespaces).isEmpty)
                    .fixedSize(horizontal: true, vertical: false)
                    Spacer()
                }
            }

            CardSection("Antigravity 运行模式", footer: "切换官方账号或第三方中转后，需完全退出 Antigravity 桌面版再重新打开。") {
                FieldRow(title: "当前模式") {
                    Tag(text: s.agy.active == "official" ? "官方 Google 登录" : "第三方中转：\(s.agy.active)",
                        color: s.agy.active == "official" ? .blue : .green)
                }
                Divider()
                FieldRow(title: "本地桥服务") {
                    StatusDot(on: s.agy.bridge, onText: "运行中 (127.0.0.1:18765)", offText: "未运行")
                }
                Divider()
                FieldRow(title: "官方登录态备份") {
                    Text(s.agy.session_saved ? "已保存副本" : "未保存").foregroundStyle(.secondary)
                }
                Divider()
                HStack(spacing: 10) {
                    Button("更新当前官方登录态") { store.run(["agy", "save"]) }
                    Button("切回官方 Google 登录") { store.run(["agy", "use", "official"]) }
                        .disabled(s.agy.active == "official")
                    Spacer()
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            CardSection {
                HStack(alignment: .center, spacing: 12) {
                    Text("提示：先在「中转站管理与签到」测一次模型，再点右侧「一键同步可用站点与模型」，即可自动同步所有实测能用 Gemini（如 neon / neon1 / carbon）的 Key，并将失效站点从本页清理移除（原 Key 仍保留在签到栏）。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("去签到栏测模型") { store.page = .stations }
                        .controlSize(.small)
                        .fixedSize(horizontal: true, vertical: false)
                }
                Divider()
                if s.agy.providers.isEmpty {
                    Text("暂未添加第三方中转站，可点击右上角「一键同步可用站点与模型」自动同步，或在下方手动导入/新建。")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(s.agy.providers.enumerated()), id: \.element.id) { idx, p in
                    if idx > 0 { Divider() }
                    ProviderRow(p: p, s: s)
                }
            } header: {
                Text("已加入反重力的第三方中转站").font(.headline)
                Spacer()
                HStack(spacing: 8) {
                    Button("一键同步可用站点与模型") { store.run(["agy", "sync-available"]) }
                        .buttonStyle(.borderedProminent)
                    Button(store.quotaLoading ? "查询中…" : "全部刷新余额") { store.refreshBalances() }
                        .disabled(store.quotaLoading)
                }
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
            }

            CardSection("从「中转站管理与签到」添加已有公益站") {
                if candidateStations.isEmpty {
                    Text("「中转站管理与签到」中所有带 API Key 的站点均已加入反重力，可前往第五栏新增更多公益站。")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    FieldRow(title: "选择已配置的公益站") {
                        Picker("", selection: Binding(
                            get: { selectedCandidate?.name ?? "" },
                            set: { pickStation = $0 }
                        )) {
                            ForEach(candidateStations) { st in
                                let gem = st.available_gemini ?? []
                                let hint = gem.isEmpty ? "实测无可用 Gemini" : "实测可用: \(gem.joined(separator: ", "))"
                                Text("\(st.name)（\(formatBalance(st.balance))｜\(hint)）").tag(st.name)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 520)
                    }
                    if let cand = selectedCandidate {
                        HStack(alignment: .center, spacing: 12) {
                            let gem = cand.available_gemini ?? []
                            if !gem.isEmpty {
                                Text("✓ 该站实测可用 Gemini 模型：\(gem.joined(separator: "、"))")
                                    .font(.caption).foregroundStyle(.green)
                            } else if cand.probed_at != nil {
                                Text("⚠️ 该站最近一次实测无可用的 Gemini 模型（可能仅支持 Codex/GPT，或当前渠道限流）")
                                    .font(.caption).foregroundStyle(.orange)
                            } else {
                                Text("该站尚未实测模型可用性，添加后建议点击「实测模型」验证真实可用情况。")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 12)
                            Button("一键添加到反重力") {
                                store.run(["agy", "add-station", cand.name])
                            }
                            .buttonStyle(.borderedProminent)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
            }

            CardSection("直接新建第三方中转站", footer: "新建保存后将同时自动归档到「中转站管理与签到」栏目。") {
                FieldRow(title: "站点名字") {
                    TextField("如 relay2", text: $newName)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 420)
                }
                FieldRow(title: "站点地址") {
                    TextField("https://example.com", text: $newURL)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 420)
                }
                FieldRow(title: "API Key") {
                    SecureField("sk-...", text: $newKey)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 420)
                }
                HStack {
                    Spacer()
                    Button("新建并加入反重力") {
                        store.run(["agy", "add", newName, "--url", newURL, "--key", newKey, "--force"])
                        newName = ""
                        newURL = ""
                        newKey = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newName.isEmpty || newURL.isEmpty || newKey.isEmpty)
                    .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
        .onAppear {
            if pickStation.isEmpty { pickStation = candidateStations.first?.name ?? "" }
        }
    }
}

struct ProviderRow: View {
    @EnvironmentObject var store: Store
    let p: Provider
    let s: AppState

    var modelHints: [String: String] {
        var map: [String: String] = [:]
        for m in (p.available_gemini ?? []) { map[m] = "✓ 实测可用" }
        for u in (p.unavailable_models ?? []) { map[u.model] = "✗ \(u.reason)" }
        return map
    }

    var allCandidateModels: [String] {
        var out: [String] = []
        for m in (p.available_gemini ?? []) + p.models {
            if !out.contains(m) { out.append(m) }
        }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Line 1: Station Name + Primary Status Tags + Action Buttons (never truncated)
            HStack(spacing: 8) {
                Text(p.name).font(.headline).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                if !p.key_tail.isEmpty { Tag(text: "key …\(p.key_tail)") }
                if s.agy.active == p.name { Tag(text: "使用中", color: .green) }
                if p.exhausted { Tag(text: "今日额度用尽", color: .orange) }
                Spacer(minLength: 12)
                HStack(spacing: 8) {
                    if s.agy.active != p.name {
                        Button("切换到这里") { store.run(["agy", "use", p.name]) }
                            .buttonStyle(.borderedProminent)
                    }
                    Button("查余额") { store.refreshBalances(station: p.name) }
                        .disabled(store.quotaLoading)
                    Button(store.probeButtonLabel(for: p.name, normal: "实测模型")) { store.toggleOrEnqueueProbe([p.name]) }
                        .disabled(store.activeProbeSites.contains(p.name))
                    Button("移除", role: .destructive) {
                        store.run(["agy", "rm", p.name], confirm: "从反重力列表中移除 \(p.name)？（站点与 Key 仍保留在中转站管理中）")
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            // Line 2: URL + Persisted Balance
            HStack(spacing: 12) {
                Text(p.url ?? "").font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 12)
                Text(formatBalance(p.balance))
                    .font(.callout).bold()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(p.balance?.left != nil || p.balance?.used != nil ? .primary : .secondary)
            }

            // Line 3: Real probed Gemini availability banner
            let avail = p.available_gemini ?? []
            let nativeGem = p.available_native_gemini ?? []
            let unavail = p.unavailable_models ?? []
            VStack(alignment: .leading, spacing: 4) {
                if !avail.isEmpty {
                    Text("✓ 实测真实可用 Gemini：" + avail.map { m in
                        nativeGem.contains(m) ? m : "\(m)（Chat接口）"
                    }.joined(separator: "、"))
                    .font(.caption).bold().foregroundStyle(.green)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                } else if p.probed_at != nil {
                    Text("⚠️ 最近一次实测（\(shortTime(p.probed_at))）该站没有真实可用的 Gemini 模型，请勿盲目切换！")
                        .font(.caption).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("尚未进行真实请求实测（列表模型仅供参考：\(p.models.isEmpty ? "无" : p.models.joined(separator: "、"))），请点击「实测模型」。")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !unavail.isEmpty {
                    Text("✗ 实测不可用：" + unavail.map { "\($0.model)（\($0.reason)）" }.joined(separator: "、"))
                        .font(.caption).foregroundStyle(.red.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }

            // Line 4: Step model routing & fallback settings in clean 2x2 grid
            HStack(spacing: 20) {
                HStack(spacing: 8) {
                    Text("工具步骤").font(.callout).foregroundStyle(.secondary).fixedSize()
                    Picker("", selection: Binding(get: { p.cheap ?? "off" },
                                                  set: { store.run(["agy", "cheap", p.name, $0]) })) {
                        ForEach(pickerOptions(allCandidateModels, current: p.cheap, off: "关闭（全程主模型）", hints: modelHints), id: \.0) {
                            Text($0.1).tag($0.0)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                }
                HStack(spacing: 8) {
                    Text("写作步骤").font(.callout).foregroundStyle(.secondary).fixedSize()
                    Picker("", selection: Binding(get: { p.writer ?? "off" },
                                                  set: { store.run(["agy", "writer", p.name, $0]) })) {
                        ForEach(pickerOptions(allCandidateModels, current: p.writer, off: "关闭", hints: modelHints), id: \.0) {
                            Text($0.1).tag($0.0)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                }
            }

            HStack(spacing: 20) {
                HStack(spacing: 8) {
                    Text("备用 Key").font(.callout).foregroundStyle(.secondary).fixedSize()
                    Picker("", selection: Binding(get: { p.fallback ?? "off" },
                                                  set: { store.run(["agy", "fallback", p.name, $0]) })) {
                        ForEach(pickerOptions(s.agy.providers.map(\.name).filter { $0 != p.name },
                                              current: p.fallback, off: "无"), id: \.0) { Text($0.1).tag($0.0) }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 260)
                }
                Toggle("附加省调用提示词", isOn: Binding(get: { p.hint },
                                                      set: { store.run(["agy", "hint", p.name, $0 ? "on" : "off"]) }))
                    .fixedSize()
                Spacer()
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Tab 2: Codex Management (官方账号 + 第三方中转 + 分流路由)

struct CodexView: View {
    @EnvironmentObject var store: Store
    let s: AppState
    @State private var officialName = ""
    @State private var pickStation = ""
    @State private var shareStation = "off"
    @State private var pickModel = ""

    var stationsWithKey: [StationInfo] {
        (s.stations ?? []).filter { $0.has_key }
    }

    var stationMap: [String: StationInfo] {
        Dictionary(uniqueKeysWithValues: (s.stations ?? []).map { ($0.name, $0) })
    }

    var selectedStation: StationInfo? {
        stationsWithKey.first { $0.name == pickStation } ?? stationsWithKey.first
    }

    var selectedStationModels: [String] {
        guard let st = selectedStation else { return ["gpt-6.1-sol", "gpt-6.2-sol", "gpt-6-astra", "gpt-6.2-astra"] }
        var out: [String] = []
        for m in (st.available_codex ?? []) + (st.available_gemini ?? []) + ["gpt-6.1-sol", "gpt-6.2-sol", "gpt-6-astra", "gpt-6.2-astra"] {
            if !out.contains(m) { out.append(m) }
        }
        return out
    }

    var selectedStationHints: [String: String] {
        guard let st = selectedStation else { return [:] }
        var h: [String: String] = [:]
        for m in (st.available_models ?? []) { h[m] = "✓ 该站实测可用" }
        for u in (st.unavailable_models ?? []) { h[u.model] = "✗ \(u.reason)" }
        return h
    }

    var globalModelHints: [String: String] {
        var h: [String: String] = [:]
        let rows = s.probe?.results ?? []
        let allM = s.codex.model_options ?? []
        for m in allM {
            let okSites = rows.filter { $0.model == m && $0.available == true }.map(\.site)
            if !okSites.isEmpty {
                h[m] = "✓ 实测可用(\(okSites.prefix(2).joined(separator: ",")))"
            } else if rows.contains(where: { $0.model == m && $0.available == false }) {
                h[m] = "✗ 实测不可用"
            }
        }
        return h
    }

    var body: some View {
        PageScroll {
            // 1. Official OpenAI / Codex OAuth Accounts
            CardSection("Codex 官方账号（OpenAI OAuth）") {
                let offs = s.codex.officials ?? []
                if offs.isEmpty {
                    Text("还没有保存的 Codex 官方账号。在 Codex 中登录官方账号后，在下方起名保存。")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(offs.enumerated()), id: \.element.id) { idx, a in
                    if idx > 0 { Divider() }
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text(a.name).font(.headline).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                                if a.current && !s.codex.enabled {
                                    Tag(text: "官方直连中", color: .green)
                                } else if a.current {
                                    Tag(text: "已登录凭据")
                                }
                            }
                            Text("\(a.email ?? "?")  ·  保存于 \(shortTime(a.savedAt))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 12)
                        HStack(spacing: 8) {
                            Button(a.current && !s.codex.enabled ? "当前使用" : "切到此官方账号") {
                                store.run(["codex", "use", "official", a.name],
                                          confirm: "切换 Codex 到官方账号 \(a.name)（\(a.email ?? "")）并关闭第三方分流？新开会话生效。")
                            }
                            .disabled(a.current && !s.codex.enabled)
                            Button("删除", role: .destructive) {
                                store.run(["codex", "forget", a.name], confirm: "删除已保存的 Codex 官方账号 \(a.name)？")
                            }
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
                if !offs.isEmpty { Divider() }
                HStack(spacing: 10) {
                    Text("保存当前登录官方账号为").fixedSize(horizontal: true, vertical: false)
                    TextField("名字，如 personal", text: $officialName)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 220)
                    Button("保存官方账号") {
                        store.run(["codex", "save", officialName, "--force"])
                        officialName = ""
                    }
                    .disabled(officialName.trimmingCharacters(in: .whitespaces).isEmpty)
                    .fixedSize(horizontal: true, vertical: false)
                    Spacer()
                    Button("切回官方直连模式") { store.run(["codex", "use", "official"]) }
                        .disabled(!s.codex.enabled && s.codex.active_mode == "official")
                        .fixedSize(horizontal: true, vertical: false)
                }
            }

            // 2. Split Routing & Main / Subagent Configuration
            CardSection("分流总控与主/子代理配置",
                        footer: "主代理选 Gemini 模型时发往上方选定的 Gemini 中转站；选 GPT/Codex 模型及派出的子代理按下方「第三方中转优先级路由」自动故障转移与分担负载。") {
                FieldRow(title: "开启 ccauth 分流与第三方中转接管") {
                    Toggle("", isOn: Binding(
                        get: { s.codex.enabled },
                        set: { store.run(["codex", $0 ? "on" : "off"]) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
                Divider()
                FieldRow(title: "本地分流服务") {
                    StatusDot(on: s.codex.router, onText: "运行中 (127.0.0.1:18766)", offText: "未运行")
                }
                Divider()

                let mOpts = s.codex.model_options ?? ["gpt-6.1-sol", "gpt-6-astra", "gemini-4-neon"]
                FieldRow(title: "主代理模型") {
                    Picker("", selection: Binding(
                        get: { s.codex.main ?? "gpt-6.1-sol" },
                        set: { store.run(["codex", "main", $0]) }
                    )) {
                        ForEach(pickerOptions(mOpts, current: s.codex.main, off: nil, hints: globalModelHints), id: \.0) {
                            Text($0.1).tag($0.0)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 440)
                }
                Divider()

                FieldRow(title: "Gemini 请求走中转站") {
                    Picker("", selection: Binding(
                        get: { s.codex.relay ?? (stationsWithKey.first?.name ?? "") },
                        set: { store.run(["codex", "relay", $0]) }
                    )) {
                        ForEach(stationsWithKey) { st in
                            let gem = st.available_gemini ?? []
                            let label = gem.isEmpty ? "\(st.name)（实测无 Gemini）" : "\(st.name)（实测可用: \(gem.joined(separator: ","))）"
                            Text(label).tag(st.name)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 440)
                }
                Divider()

                let subOpts = [("follow", "跟随默认模型（\(s.codex.ccswitch_model ?? s.codex.main ?? "?")）")] +
                    pickerOptions(mOpts.filter { !$0.lowercased().hasPrefix("gemini") },
                                  current: s.codex.subagent == "follow" ? nil : s.codex.subagent,
                                  off: nil, hints: globalModelHints)
                FieldRow(title: "子代理默认模型") {
                    Picker("", selection: Binding(
                        get: { s.codex.subagent ?? "gpt-6.1-sol" },
                        set: { store.run(["codex", "subagent", $0]) }
                    )) {
                        ForEach(subOpts, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 440)
                }
                Divider()

                FieldRow(title: "子代理思考强度") {
                    Picker("", selection: Binding(
                        get: { s.codex.subagent_effort ?? "max" },
                        set: { store.run(["codex", "effort", $0]) }
                    )) {
                        ForEach([("max", "max（最强）"), ("xhigh", "xhigh"), ("high", "high"),
                                 ("medium", "medium"), ("low", "low"), ("off", "交给 Codex 决定")], id: \.0) {
                            Text($0.1).tag($0.0)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 240)
                }
            }

            // 3. Enabled Codex Third-Party Stations & Priority Routes
            CardSection {
                HStack(alignment: .center, spacing: 12) {
                    Text("提示：先在「中转站管理与签到」测一次模型，再点右侧「一键同步可用站点与模型」，即可自动同步所有实测能用 GPT / Codex（如 6.1/6.2 sol、astra）的 Key 并生成优先级故障转移路由，同时将失效站点从此处清理移除（原 Key 仍保留在签到栏）。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("去签到栏测模型") { store.page = .stations }
                        .controlSize(.small)
                        .fixedSize(horizontal: true, vertical: false)
                }
                Divider()
                let tiers = s.codex.routes_ui ?? []
                if tiers.isEmpty {
                    Text("当前未配置多站分流路由（非 Gemini 请求将回退至 CC Switch 上游 \(s.codex.upstream ?? "未记录")）。建议在下方添加公益站路由。")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    ForEach(Array(tiers.enumerated()), id: \.element.id) { idx, tier in
                        if idx > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) {
                                Tag(text: "第 \(tier.index + 1) 级")
                                Text(tier.model).font(.system(.body, design: .monospaced)).bold()
                                Spacer()
                                HStack(spacing: 6) {
                                    Button("上移") { store.run(["codex", "route-move", "\(tier.index)", "up"]) }
                                        .controlSize(.small).disabled(tier.index == 0)
                                    Button("下移") { store.run(["codex", "route-move", "\(tier.index)", "down"]) }
                                        .controlSize(.small).disabled(tier.index + 1 >= tiers.count)
                                    Button("删除", role: .destructive) {
                                        store.run(["codex", "route-rm", "\(tier.index)"])
                                    }
                                    .controlSize(.small)
                                }
                                .fixedSize(horizontal: true, vertical: false)
                            }
                            FlowRow(hSpacing: 8, vSpacing: 6) {
                                Text("候选站点：").font(.caption).foregroundStyle(.secondary)
                                ForEach(tier.hops, id: \.self) { hop in
                                    switch hop.status {
                                    case "available":
                                        Tag(text: "\(hop.name) ✓实测可用", color: .green)
                                    case "unavailable":
                                        Tag(text: "\(hop.name) ✗\(hop.reason.isEmpty ? "不可用" : hop.reason)", color: .red)
                                    default:
                                        Tag(text: "\(hop.name) (未实测)", color: .secondary)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                let cStations = s.codex.stations ?? []
                if !cStations.isEmpty {
                    Divider().padding(.vertical, 4)
                    Text("已加入 Codex 的第三方中转站状态").font(.subheadline).bold().foregroundStyle(.secondary)
                    ForEach(Array(cStations.enumerated()), id: \.element) { idx, sn in
                        if idx > 0 { Divider() }
                        let info = stationMap[sn]
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 10) {
                                Text(sn).font(.headline).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                                Text(formatBalance(info?.balance)).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                                Spacer(minLength: 12)
                                HStack(spacing: 8) {
                                    Button("首选切到此站") { store.run(["codex", "use", sn]) }
                                    Button(store.probeButtonLabel(for: sn, normal: "实测模型")) { store.toggleOrEnqueueProbe([sn]) }
                                        .disabled(store.activeProbeSites.contains(sn))
                                    Button("移除", role: .destructive) {
                                        store.run(["codex", "rm-station", sn], confirm: "从 Codex 路由与列表中移除 \(sn)？（仍保留在中转站管理中）")
                                    }
                                }
                                .fixedSize(horizontal: true, vertical: false)
                            }
                            let okCdx = info?.available_codex ?? []
                            if !okCdx.isEmpty {
                                Text("✓ 实测可用 Codex 模型：\(okCdx.joined(separator: "、"))").font(.caption).foregroundStyle(.green)
                            } else if info?.probed_at != nil {
                                Text("⚠️ 最近实测无可用 Codex 模型").font(.caption).foregroundStyle(.orange)
                            } else {
                                Text("尚未实测常用模型").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            } header: {
                Text("第三方中转站与优先级分流路由（按顺序自动故障转移）").font(.headline)
                Spacer()
                HStack(spacing: 8) {
                    Button("一键同步可用站点与模型") { store.run(["codex", "sync-available"]) }
                        .buttonStyle(.borderedProminent)
                    if !(s.codex.routes_ui ?? []).isEmpty {
                        Button("清空全部路由") {
                            store.run(["codex", "routes", "off"], confirm: "清空全部 Codex 自定义分流路由？")
                        }
                    }
                }
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
            }

            // 4. Add Station from 中转站管理与签到 into Codex
            CardSection("从「中转站管理与签到」添加公益站到 Codex") {
                if stationsWithKey.isEmpty {
                    Text("请先前往「中转站管理与签到」添加至少一个带 API Key 的公益站或中转站。")
                        .foregroundStyle(.secondary)
                } else {
                    FieldRow(title: "选择已配置的公益站") {
                        Picker("", selection: Binding(
                            get: { selectedStation?.name ?? "" },
                            set: { newVal in
                                pickStation = newVal
                                if let st = stationsWithKey.first(where: { $0.name == newVal }) {
                                    pickModel = (st.available_codex?.first) ?? "gpt-6.1-sol"
                                }
                            }
                        )) {
                            ForEach(stationsWithKey) { st in
                                let cdx = st.available_codex ?? []
                                let hint = cdx.isEmpty ? "实测无可用 GPT" : "实测可用: \(cdx.joined(separator: ", "))"
                                Text("\(st.name)（\(formatBalance(st.balance))｜\(hint)）").tag(st.name)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 500)
                    }
                    Divider()

                    FieldRow(title: "同级负载均衡站点（可选）") {
                        Picker("", selection: $shareStation) {
                            Text("无（单站一级）").tag("off")
                            ForEach(stationsWithKey.filter { $0.name != (selectedStation?.name ?? "") }) { st in
                                Text("与 \(st.name) 按会话共同分担").tag(st.name)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 360)
                    }
                    Divider()

                    FieldRow(title: "路由目标模型") {
                        Picker("", selection: Binding(
                            get: { pickModel.isEmpty ? (selectedStationModels.first ?? "gpt-6.1-sol") : pickModel },
                            set: { pickModel = $0 }
                        )) {
                            ForEach(pickerOptions(selectedStationModels, current: pickModel.isEmpty ? nil : pickModel,
                                                  off: nil, hints: selectedStationHints), id: \.0) {
                                Text($0.1).tag($0.0)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 420)
                    }

                    if let st = selectedStation {
                        let okCdx = st.available_codex ?? []
                        let bad = st.unavailable_models ?? []
                        VStack(alignment: .leading, spacing: 4) {
                            if !okCdx.isEmpty {
                                Text("✓ \(st.name) 实测真实可用 Codex 模型：\(okCdx.joined(separator: "、"))")
                                    .font(.caption).foregroundStyle(.green)
                            } else if st.probed_at != nil {
                                Text("⚠️ \(st.name) 最近实测没有可用的 Codex/GPT 模型，添加前请留意或重新检测。")
                                    .font(.caption).foregroundStyle(.orange)
                            } else {
                                Text("提示：\(st.name) 尚未实测常用模型，可先点「实测该站模型」。")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            if !bad.isEmpty {
                                Text("✗ 该站不可用记录：" + bad.map { "\($0.model)(\($0.reason))" }.joined(separator: "、"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        HStack(spacing: 10) {
                            Button(store.probeButtonLabel(for: st.name, normal: "实测该站模型")) { store.toggleOrEnqueueProbe([st.name]) }
                                .disabled(store.activeProbeSites.contains(st.name))
                            Spacer()
                            Button("一键切换 Codex 到此站") {
                                let m = pickModel.isEmpty ? (selectedStationModels.first ?? "gpt-6.1-sol") : pickModel
                                store.run(["codex", "use", st.name, "--model", m])
                            }
                            Button("追加到分流路由表") {
                                let m = pickModel.isEmpty ? (selectedStationModels.first ?? "gpt-6.1-sol") : pickModel
                                let names = (shareStation != "off" && shareStation != st.name) ? "\(st.name)+\(shareStation)" : st.name
                                store.run(["codex", "route-add", names, m])
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
        }
        .onAppear {
            if pickStation.isEmpty, let first = stationsWithKey.first {
                pickStation = first.name
                pickModel = first.available_codex?.first ?? "gpt-6.1-sol"
            }
        }
    }
}

// MARK: - Tab 3: Collaboration Mode (六角色动态联动 + 生图临摹微调流水线)

struct CollabView: View {
    @EnvironmentObject var store: Store
    let s: AppState

    var stationsWithKey: [StationInfo] {
        (s.stations ?? []).filter { $0.has_key }
    }

    var body: some View {
        PageScroll {
            if let c = s.collab {
                let hints = c.model_hints ?? [:]
                let gemOpts = c.gemini_options ?? c.writer_options ?? ["gemini-4-neon", "gemini-4-carbon"]
                let cdxOpts = c.codex_options ?? c.executor_options ?? ["gpt-6.1-sol", "gpt-6.2-sol", "gpt-6-astra", "gpt-6.2-astra"]

                CardSection("主决策模型与权责总控",
                            footer: "主决策模型负责路线决策、亲自编写并执行关键核心代码、亲自承担论文与核心文档写作，并统筹裁决其余代理的返回意见。切换主决策模型后自动更新对应客户端的全局规则文件，新开会话即自动生效。") {
                    FieldRow(title: "开启多模型协作模式") {
                        Toggle("", isOn: Binding(
                            get: { c.enabled },
                            set: { store.run(["collab", $0 ? "on" : "off"]) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                    Divider()
                    FieldRow(title: "主决策模型", subtitle: "负责总决策、关键算法核心代码与论文正文核心写作执笔") {
                        Picker("", selection: Binding(
                            get: { c.lead ?? "claude" },
                            set: { store.run(["collab", "lead", $0]) }
                        )) {
                            Text("Claude（默认，写入 ~/.claude/CLAUDE.md）").tag("claude")
                            Text("反重力 Antigravity 官方或中转（写入 ~/.gemini/config/GEMINI.md）").tag("gemini")
                            Text("Codex 主代理（写入 ~/.codex/AGENTS.md）").tag("codex")
                        }
                        .labelsHidden()
                        .frame(maxWidth: 460)
                    }
                    if c.lead == "gemini" {
                        HStack(spacing: 10) {
                            Text(s.agy.active == "official"
                                 ? "✓ 当前第一栏反重力正在使用 Google 官方账号，新开 Antigravity 会话即以官方账号担任主决策模型。"
                                 : "当前第一栏反重力处于第三方中转（\(s.agy.active)），如需用官方账号担任主决策模型可点右侧切回。")
                                .font(.caption)
                                .foregroundStyle(s.agy.active == "official" ? .green : .secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            if s.agy.active != "official" {
                                Button("切第一栏回官方 Google 账号") { store.run(["agy", "use", "official"]) }
                                    .controlSize(.small)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                    }
                }

                CardSection("Gemini 创意与审读侧（支持直接选反重力官方账号或第三方中转）") {
                    let provSetting = c.provider_setting ?? "auto"
                    let isOfficialActive = (c.provider ?? "").hasPrefix("official")
                    FieldRow(title: "Gemini 调用渠道", subtitle: "可直接选择反重力官方 Google 账号（无需中转 Key），或选择第三方公益站") {
                        Picker("", selection: Binding(
                            get: { provSetting },
                            set: { store.run(["collab", "provider", $0]) }
                        )) {
                            Text("自动跟随第一栏反重力当前选择（当前：\(c.provider_label ?? c.provider ?? "?")）").tag("auto")
                            Divider()
                            ForEach(c.official_options ?? [], id: \.tag) { opt in
                                Text(opt.label).tag(opt.tag)
                            }
                            Divider()
                            ForEach(stationsWithKey) { st in
                                let gem = st.available_gemini ?? []
                                Text("中转站：\(st.name)（\(gem.isEmpty ? "无实测 Gemini" : "实测可用: " + gem.joined(separator: ","))）").tag(st.name)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 460)
                    }
                    if isOfficialActive {
                        Text("✓ 当前由反重力官方 Google 账号（\(c.provider_label ?? "official")）直接承担写作审读、Idea 构思与画图构图/微调，不消耗第三方中转站余额；即使第一栏切在第三方中转也能独立走官方通道。")
                            .font(.caption).foregroundStyle(.green)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Divider()

                    FieldRow(title: "写作审核代理", subtitle: "只出 Markdown 审核意见与工程汇报转述，交主决策模型核实改稿") {
                        Picker("", selection: Binding(
                            get: { c.model ?? "gemini-4-neon" },
                            set: { v in
                                let chain = ([v] + (c.writers ?? []).filter { $0 != v }).joined(separator: ",")
                                store.run(["collab", "writers", chain])
                            }
                        )) {
                            ForEach(pickerOptions(gemOpts, current: c.model, off: nil, hints: hints), id: \.0) {
                                Text($0.1).tag($0.0)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 440)
                    }
                    FieldRow(title: "写作备用回退链") {
                        Text((c.writers ?? []).dropFirst().joined(separator: " → ").isEmpty ? "自动回退同站其他可用 Gemini" :
                             (c.writers ?? []).dropFirst().joined(separator: " → "))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Divider()

                    FieldRow(title: "Idea 代理", subtitle: "科研创新点构思与瓶颈突破方案（默认 neon，支持联网检索）") {
                        Picker("", selection: Binding(
                            get: { c.idea_model ?? "gemini-4-neon" },
                            set: { store.run(["collab", "idea-model", $0]) }
                        )) {
                            ForEach(pickerOptions(gemOpts, current: c.idea_model, off: nil, hints: hints), id: \.0) {
                                Text($0.1).tag($0.0)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 440)
                    }
                    Divider()

                    HStack {
                        Text("今日协作调用：\(c.calls_today ?? 0) 次").font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Text("余额安全保留线：至少一个 Key 保留 $\(Int(c.reserve_usd ?? 30))").font(.callout).foregroundStyle(.secondary)
                    }
                }

                CardSection("Codex 执行与严苛理论审核侧（动态联动第二栏 Codex 支持的模型）",
                            footer: "说明：防御性审核模型（如 astra）非常谨慎保守，专门用于排查定理证明漏洞、实验泄漏与审稿人攻击面；全局规则已指示主决策模型仅吸取其实质硬伤，绝不照搬保守免责套话。") {
                    FieldRow(title: "Codex 调用通道") {
                        Picker("", selection: Binding(
                            get: { c.codex_provider ?? "auto" },
                            set: { store.run(["collab", "codex-provider", $0]) }
                        )) {
                            Text("自动按第二栏 Codex 路由与实测可用站点择优").tag("auto")
                            ForEach(stationsWithKey) { st in
                                let cdx = st.available_codex ?? []
                                Text("\(st.name)（\(cdx.isEmpty ? "无实测 GPT" : "实测可用: " + cdx.joined(separator: ","))）").tag(st.name)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 440)
                    }
                    Divider()

                    FieldRow(title: "执行与监督代理", subtitle: "实验脚本、批量跑数、常规代码与数据监督审核（默认 sol）") {
                        Picker("", selection: Binding(
                            get: { c.executor ?? "gpt-6.1-sol" },
                            set: { v in
                                let chain = ([v] + (c.executor_alt ?? []).filter { $0 != v }).joined(separator: ",")
                                store.run(["collab", "executor", chain])
                            }
                        )) {
                            ForEach(pickerOptions(cdxOpts, current: c.executor, off: nil, hints: hints), id: \.0) {
                                Text($0.1).tag($0.0)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 440)
                    }
                    FieldRow(title: "执行代理备选") {
                        Text((c.executor_alt ?? []).isEmpty ? "自动匹配同系可用版本" : (c.executor_alt ?? []).joined(separator: "、"))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Divider()

                    FieldRow(title: "防御性审核代理", subtitle: "理论推导挑刺、数学反例排查与评测泄漏审核（默认 astra）") {
                        Picker("", selection: Binding(
                            get: { c.defender ?? "gpt-6-astra" },
                            set: { store.run(["collab", "defender", $0]) }
                        )) {
                            ForEach(pickerOptions(cdxOpts, current: c.defender, off: nil, hints: hints), id: \.0) {
                                Text($0.1).tag($0.0)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 440)
                    }
                }

                CardSection("画图代理（生图 → 临摹 → 微调三段式闭环流水线）",
                            footer: "主决策模型可一键调用：ccauth collab draw <需求文件...> -d <输出目录> [--format pptx|svg]，自动完成初稿构图生图、原生可编辑 PPTX/SVG 脚本临摹渲染与视觉微调闭环。") {
                    FieldRow(title: "第 1 步：生图与视觉构图", subtitle: "Gemini 视觉版式规划与高清初稿生成（默认 neon）") {
                        Picker("", selection: Binding(
                            get: { c.fig_draft ?? "gemini-4-neon" },
                            set: { store.run(["collab", "figure", "--draft", $0]) }
                        )) {
                            ForEach(pickerOptions(gemOpts, current: c.fig_draft, off: nil, hints: hints), id: \.0) {
                                Text($0.1).tag($0.0)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 440)
                    }
                    Divider()
                    FieldRow(title: "第 2 步：原生可编辑临摹实现", subtitle: "Codex 生成 python-pptx / SVG 可编辑脚本并渲染预览（默认 sol）") {
                        Picker("", selection: Binding(
                            get: { c.fig_trace ?? "gpt-6.1-sol" },
                            set: { store.run(["collab", "figure", "--trace", $0]) }
                        )) {
                            ForEach(pickerOptions(cdxOpts, current: c.fig_trace, off: nil, hints: hints), id: \.0) {
                                Text($0.1).tag($0.0)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 440)
                    }
                    Divider()
                    FieldRow(title: "第 3 步：双图对比与视觉微调", subtitle: "Gemini 多模态审视渲染预览图并修正排版坐标（默认 neon）") {
                        Picker("", selection: Binding(
                            get: { c.fig_refine ?? "gemini-4-neon" },
                            set: { store.run(["collab", "figure", "--refine", $0]) }
                        )) {
                            ForEach(pickerOptions(gemOpts, current: c.fig_refine, off: nil, hints: hints), id: \.0) {
                                Text($0.1).tag($0.0)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 440)
                    }
                }
            } else {
                Text("当前 ccauth 版本不支持新版协作模式，请刷新或重装。").foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Tab 4: Unified Call Logs (调用日志：反重力 + Codex + 协作代理，绝不监控 Claude 官方)

struct Attempt: Decodable {
    var model: String
    var code: String
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        model = (try? c.decode(String.self)) ?? "-"
        if let i = try? c.decode(Int.self) {
            code = "\(i)"
        } else {
            code = (try? c.decode(String.self)) ?? "0"
        }
    }
}

struct LogRec: Decodable, Identifiable {
    var seq: Int?
    var source: String?
    var ts: String?
    var asked: String?
    var model: String?
    var route: String?
    var ok: Bool?
    var status: Int?
    var ms: Int?
    var ttfb_ms: Int?
    var in_tokens: Int?
    var out_tokens: Int?
    var user: String?
    var reply: String?
    var error: String?
    var tries: [Attempt]?
    var path: String?
    var id: String { "\(seq ?? 0)-\(source ?? "")-\(ts ?? "")-\(model ?? "")" }
    var time: String { ts.map { String($0.dropFirst(11).prefix(8)) } ?? "" }
    var sourceLabel: String {
        switch source {
        case "agy": return "反重力"
        case "codex": return "Codex"
        case "collab": return "协作代理"
        default: return source ?? "-"
        }
    }
    var modelText: String { (asked == model || model == nil || (asked ?? "").isEmpty) ? (model ?? asked ?? "-") : "\(asked ?? "-") → \(model ?? "-")" }
    var seconds: String { String(format: "%.1fs", Double(ms ?? 0) / 1000) }
    var tokens: String { in_tokens.map { "\($0) / \(out_tokens ?? 0)" } ?? "" }
}

struct CallLogView: View {
    @State private var rows: [LogRec] = []
    @State private var sourceFilter = "all"
    @State private var live = true
    @State private var selection: LogRec.ID?
    @State private var note = ""

    func load() async {
        let (code, text) = await Runner.exec(["log", "--json", "-n", "300", "--source", sourceFilter])
        guard code == 0, let data = text.data(using: .utf8),
              let r = try? JSONDecoder().decode([LogRec].self, from: data) else {
            note = text.isEmpty ? "" : String(text.prefix(300))
            return
        }
        rows = r.reversed()
        note = ""
    }

    var picked: LogRec? { rows.first { $0.id == selection } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("来源", selection: $sourceFilter) {
                    Text("全部").tag("all")
                    Text("反重力").tag("agy")
                    Text("Codex").tag("codex")
                    Text("协作代理").tag("collab")
                }
                .pickerStyle(.segmented)
                .frame(width: 280)
                .fixedSize(horizontal: true, vertical: false)
                .onChange(of: sourceFilter) { _, _ in Task { await load() } }

                Toggle("实时刷新", isOn: $live)
                    .toggleStyle(.switch)
                    .fixedSize(horizontal: true, vertical: false)

                Text("汇总反重力、Codex 与协作代理调用（严格排除 Claude 官方账号以防风控）")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)

                Spacer(minLength: 8)
                Text("\(rows.count) 条")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)
                Button("立即刷新") { Task { await load() } }
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(10)

            VSplitView {
                Table(rows, selection: $selection) {
                    TableColumn("时间") { Text($0.time).monospacedDigit() }.width(68)
                    TableColumn("来源") { r in
                        Tag(text: r.sourceLabel,
                            color: r.source == "agy" ? .purple : (r.source == "codex" ? .blue : .orange))
                    }.width(76)
                    TableColumn("结果") { r in
                        Text(r.ok == true ? "成功" : "失败 \(r.status ?? 0)").foregroundStyle(r.ok == true ? .green : .red)
                    }.width(68)
                    TableColumn("去向") { Text($0.route ?? "-") }.width(min: 120, ideal: 165)
                    TableColumn("模型（请求 → 实际）") { Text($0.modelText) }.width(min: 180, ideal: 250)
                    TableColumn("耗时") { Text($0.seconds).monospacedDigit() }.width(60)
                    TableColumn("Token 入/出") { Text($0.tokens).monospacedDigit() }.width(100)
                    TableColumn("提问 / 任务") { Text(($0.user ?? "").replacingOccurrences(of: "\n", with: " ")).lineLimit(1) }
                }
                .frame(minHeight: 220)

                if let r = picked {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("来源：\(r.sourceLabel)  ｜  去向：\(r.route ?? "-")  ｜  时间：\(r.ts ?? "")  ｜  模型：\(r.modelText)")
                                .font(.caption).bold().foregroundStyle(.secondary)
                            if let tries = r.tries, !tries.isEmpty {
                                Text("尝试过程：" + tries.map { "\($0.model)（\($0.code)）" }.joined(separator: " → "))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let t = r.ttfb_ms {
                                Text("首字耗时：\(String(format: "%.1f", Double(t) / 1000)) 秒，总耗时：\(r.seconds)")
                            }
                            if let u = r.user, !u.isEmpty {
                                Divider()
                                Text("提问 / 输入：").font(.caption).bold().foregroundStyle(.secondary)
                                Text(u).fixedSize(horizontal: false, vertical: true)
                            }
                            if let p = r.reply, !p.isEmpty {
                                Divider()
                                Text("回复摘要：").font(.caption).bold().foregroundStyle(.secondary)
                                Text(p).fixedSize(horizontal: false, vertical: true)
                            }
                            if let e = r.error, !e.isEmpty, r.ok != true {
                                Divider()
                                Text("错误详情：" + e)
                                    .foregroundStyle(.red)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .font(.system(.callout))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                    }
                    .frame(minHeight: 160, idealHeight: 230)
                    .background(.bar)
                }
            }
            if !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary).padding(6) }
        }
        .task {
            await load()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if live && NSApplication.shared.isActive { await load() }
            }
        }
    }
}

// MARK: - Tab 5: Unified Relay Station Management & Check-in (中转站管理与签到)

struct StationEditSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let station: StationInfo

    @State private var url: String
    @State private var apiKey = ""
    @State private var keyLoaded = false
    @State private var showPlainKey = false
    @State private var clearKey = false
    @State private var checkinMode: String
    @State private var username: String
    @State private var userId: String
    @State private var accessToken = ""
    @State private var password = ""

    init(station: StationInfo) {
        self.station = station
        _url = State(initialValue: station.url ?? "")
        _checkinMode = State(initialValue: station.checkin_mode)
        _username = State(initialValue: station.username ?? "")
        _userId = State(initialValue: station.user_id ?? "")
    }

    func revealKey() {
        Task {
            let (code, text) = await Runner.exec(["station", "key", station.name])
            if code == 0 {
                apiKey = text.trimmingCharacters(in: .whitespacesAndNewlines)
                keyLoaded = true
                showPlainKey = true
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("查看与修改站点：\(station.name)").font(.title3).bold()
                Spacer()
                if station.has_key { Tag(text: "当前 key …\(station.key_tail)", color: .green) }
                else { Tag(text: "未配置 Key", color: .orange) }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    FieldRow(title: "中转站地址") {
                        TextField("https://example.com", text: $url)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 400)
                    }

                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text("API Key").fixedSize()
                            if showPlainKey {
                                TextField(station.has_key ? "留空保持原 Key 不变，或点右侧读取" : "sk-...", text: $apiKey, axis: .vertical)
                                    .lineLimit(1...3)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(.body, design: .monospaced))
                            } else {
                                SecureField(station.has_key ? "留空保持原 Key 不变，或点右侧读取" : "sk-...", text: $apiKey)
                                    .textFieldStyle(.roundedBorder)
                            }
                            Button(showPlainKey ? "隐藏" : (keyLoaded ? "显示" : "读取当前 Key")) {
                                if !keyLoaded && station.has_key {
                                    revealKey()
                                } else {
                                    showPlainKey.toggle()
                                }
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            if !apiKey.isEmpty {
                                Button("复制") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(apiKey, forType: .string)
                                }
                                .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                        if station.has_key {
                            Toggle("清空已保存的 API Key", isOn: $clearKey).font(.caption)
                        }
                    }

                    Divider()
                    FieldRow(title: "每日签到方式") {
                        Picker("", selection: $checkinMode) {
                            Text("仅 API Key（不参与签到，如 Sub2API 公益站 Key）").tag("none")
                            Text("NewAPI 站内按钮签到（如 wududu）").tag("newapi")
                            Text("老版登录即签到（如 AgentRouter）").tag("login")
                            Text("无头浏览器过盾签到（如 AnyRouter）").tag("browser")
                            Text("Sub2API 邮箱密码签到").tag("sub2api")
                        }
                        .labelsHidden()
                        .frame(maxWidth: 400)
                    }

                    if checkinMode != "none" {
                        Divider()
                        FieldRow(title: "用户名 / 邮箱") {
                            TextField("", text: $username)
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 360)
                        }
                        if checkinMode == "login" || checkinMode == "browser" || checkinMode == "newapi" {
                            FieldRow(title: "用户 ID（可空）") {
                                TextField("自动获取", text: $userId)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(maxWidth: 360)
                            }
                        }
                        if checkinMode == "login" || checkinMode == "browser" {
                            FieldRow(title: "系统访问令牌（可空）") {
                                TextField("留空保持已保存令牌", text: $accessToken)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(maxWidth: 360)
                            }
                        }
                        FieldRow(title: "签到登录密码") {
                            SecureField("留空保持已保存密码不变", text: $password)
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 360)
                        }
                        if checkinMode == "browser" {
                            HStack(spacing: 12) {
                                Text("若是 LinuxDO 第三方授权登录，可点击右侧弹出独立 Chrome 登录一次自动保存会话：")
                                    .font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Button("弹窗登录 Chrome") {
                                    dismiss()
                                    store.run(["station", "browser-login", station.name])
                                }
                                .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                    }
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.75))
                )
            }

            HStack(spacing: 10) {
                Spacer()
                Button("取消") { dismiss() }
                    .fixedSize(horizontal: true, vertical: false)
                Button("保存修改") {
                    var args = ["station", "save", station.name, "--url", url, "--mode", checkinMode,
                                "--user", username, "--uid", userId]
                    if clearKey {
                        args.append("--clear-key")
                    } else if !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        args += ["--key", apiKey.trimmingCharacters(in: .whitespacesAndNewlines)]
                    }
                    if !accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        args += ["--token", accessToken.trimmingCharacters(in: .whitespacesAndNewlines)]
                    }
                    let pwInput = password.isEmpty ? nil : password
                    dismiss()
                    store.run(args, input: pwInput)
                }
                .buttonStyle(.borderedProminent)
                .disabled(url.trimmingCharacters(in: .whitespaces).isEmpty)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(20)
        .frame(width: 620, height: checkinMode == "none" ? 310 : 510)
    }
}

struct ProbeResults: View {
    let probe: ProbeState?
    let filterSite: String
    let onlyAvailable: Bool

    var filteredRows: [ModelProbe] {
        guard let rows = probe?.results else { return [] }
        return rows.filter { r in
            (filterSite == "all" || r.site == filterSite) && (!onlyAvailable || r.available == true)
        }
    }

    var body: some View {
        let rows = filteredRows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Text("站点").frame(width: 145, alignment: .leading)
                    Text("实测模型").frame(width: 190, alignment: .leading)
                    Text("真实可用").frame(width: 78, alignment: .leading)
                    Text("接口").frame(width: 86, alignment: .leading)
                    Text("耗时").frame(width: 74, alignment: .trailing)
                    Text("原因 / 详情").frame(maxWidth: .infinity, alignment: .leading)
                    Text("检测时间").frame(width: 128, alignment: .trailing)
                }
                .font(.caption).bold().foregroundStyle(.secondary)
                .padding(.bottom, 8)

                ForEach(Array(rows.enumerated()), id: \.element.id) { idx, r in
                    Divider()
                    HStack(alignment: .top, spacing: 10) {
                        Text(r.site)
                            .font(.callout).bold()
                            .frame(width: 145, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(r.model ?? "（模型列表）")
                            .font(.system(.callout, design: .monospaced))
                            .frame(width: 190, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                        Group {
                            switch r.available {
                            case true: Text("✓ 可用").bold().foregroundStyle(.green)
                            case false: Text("✗ 不可用").foregroundStyle(.red)
                            default: Text("未检测").foregroundStyle(.secondary)
                            }
                        }
                        .font(.callout)
                        .frame(width: 78, alignment: .leading)

                        let ep = r.endpoint ?? "-"
                        Text(ep.hasPrefix("/v1beta/") ? "Gemini原生" : (ep == "/v1/responses" ? "Responses" : (ep == "/v1/chat/completions" ? "Chat" : ep)))
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(width: 86, alignment: .leading)

                        Text(r.elapsed_ms.map { "\($0) ms" } ?? "—")
                            .font(.callout).monospacedDigit()
                            .frame(width: 74, alignment: .trailing)

                        Text(r.reason.isEmpty ? "—" : r.reason)
                            .font(.callout)
                            .foregroundStyle(r.reason.isEmpty ? .secondary : .primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)

                        Text(shortTime(r.checked_at))
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            .frame(width: 128, alignment: .trailing)
                    }
                    .padding(.vertical, 6)
                    .background(idx.isMultiple(of: 2) ? Color.clear : Color.primary.opacity(0.025))
                }
            }
        } else {
            Text(probe?.checked_at == nil ? "还没有实测记录，点击上方「全部实测常用模型」或单站「测模型」开始。" : "当前筛选条件下没有记录。")
                .foregroundStyle(.secondary)
        }
    }
}

struct StationsView: View {
    @EnvironmentObject var store: Store
    let s: AppState

    @State private var editingStation: StationInfo?
    @State private var selectedStations: Set<String> = []
    @State private var targetModelsInput = ""
    @State private var probeSiteFilter = "all"
    @State private var probeOnlyAvailable = false

    // New station form
    @State private var newName = ""
    @State private var newURL = ""
    @State private var newKey = ""
    @State private var showNewKey = false
    @State private var newMode = "none"
    @State private var newUser = ""
    @State private var newUID = ""
    @State private var newToken = ""
    @State private var newPassword = ""

    var today: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    var stations: [StationInfo] { s.stations ?? [] }

    var body: some View {
        PageScroll {
            // 1. Global Schedule, Batch Check-in / Balance / Common Model Probe
            CardSection("全局自动巡检与常用模型检测设置") {
                FieldRow(title: "自动每日签到与巡检",
                         subtitle: "每天自动签到，并默认每日一次更新最新余额与常用模型实测（所有结果持久化保存）") {
                    Toggle("", isOn: Binding(
                        get: { s.checkin.scheduled },
                        set: { store.run(["agy", "checkin", $0 ? "--install" : "--uninstall"]) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }

                Divider()
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("采用 LeetCode Hot 100 真实编程题测试模型代码生成能力（防封号建议每天测 1～2 次）")
                            .font(.callout)
                        Text("支持下方多选批量实测；单点「测模型」时其余站点绝不置灰，可随时继续点击加入检测队列。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    if store.probing { ProgressView().controlSize(.small) }
                    HStack(spacing: 8) {
                        Button(store.probing ? "加入全站队列" : "全部实测常用模型") { store.toggleOrEnqueueProbe() }
                        Button(store.quotaLoading ? "查询中…" : "全部查余额") { store.refreshBalances() }
                            .disabled(store.quotaLoading)
                        Button("全部立即签到") { store.run(["agy", "checkin"]) }
                            .buttonStyle(.borderedProminent)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }

                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("常用模型匹配族（先查各站 /v1/models 可用列表，再对匹配到的模型如 neon/neon1/carbon/sol/astra 发真实请求验证）")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .top, spacing: 8) {
                        TextField("gpt-6.1-sol, gpt-6.2-sol, gpt-6-astra, gpt-6.2-astra, gemini-4-neon, gemini-4-carbon",
                                  text: $targetModelsInput, axis: .vertical)
                            .lineLimit(2...5)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.callout, design: .monospaced))
                        Button("保存检测列表") {
                            store.run(["probe", "--set-models", targetModelsInput])
                        }
                        .disabled(targetModelsInput.trimmingCharacters(in: .whitespaces).isEmpty)
                        .fixedSize(horizontal: true, vertical: false)
                        Button("恢复默认") {
                            store.run(["probe", "--reset-models"])
                            targetModelsInput = "gpt-6.1-sol, gpt-6.2-sol, gpt-6-astra, gpt-6.2-astra, gemini-4-neon, gemini-4-carbon"
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }

            // 2. Unified Station Accounts List (1 Account <-> 1 Key, Balance, Checkin, Probed Models, Multi-Select Probe)
            CardSection {
                HStack(spacing: 8) {
                    Button("全选有Key站点") {
                        selectedStations = Set(stations.filter(\.has_key).map(\.name))
                    }
                    Button("选今日未测") {
                        selectedStations = Set(stations.filter { $0.has_key && ($0.today_probes ?? 0) == 0 }.map(\.name))
                    }
                    Button("清空选择") {
                        selectedStations.removeAll()
                    }
                    .disabled(selectedStations.isEmpty)
                    if !store.activeProbeSites.isEmpty {
                        Tag(text: "正在实测：\(store.activeProbeSites.sorted().joined(separator: "、"))", color: .green)
                    }
                    if !store.queuedProbeSites.isEmpty {
                        Tag(text: "排队中(\(store.queuedProbeSites.count))：\(store.queuedProbeSites.joined(separator: "、"))", color: .blue)
                    }
                    Spacer()
                    Button("实测已选站点 (\(selectedStations.count))") {
                        let ordered = stations.map(\.name).filter { selectedStations.contains($0) }
                        store.toggleOrEnqueueProbe(ordered)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selectedStations.isEmpty)
                }
                .controlSize(.small)
                .fixedSize(horizontal: false, vertical: true)
                Divider()

                if stations.isEmpty {
                    Text("还没有配置任何中转站，请在下方新增。").foregroundStyle(.secondary)
                }
                let maxDaily = s.probe?.daily_max ?? 2
                ForEach(Array(stations.enumerated()), id: \.element.id) { idx, st in
                    if idx > 0 { Divider() }
                    let r = s.checkin.records[st.name]
                    let todayCnt = st.today_probes ?? 0
                    VStack(alignment: .leading, spacing: 7) {
                        // Line 1: Multi-select Checkbox + Station Name + Key & Daily Count Badges + Non-blocking Action Buttons
                        HStack(spacing: 10) {
                            Toggle("", isOn: Binding(
                                get: { selectedStations.contains(st.name) },
                                set: { on in
                                    if on { selectedStations.insert(st.name) }
                                    else { selectedStations.remove(st.name) }
                                }
                            ))
                            .toggleStyle(.checkbox)
                            .labelsHidden()
                            .disabled(!st.has_key)

                            Text(st.name)
                                .font(.headline)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            if st.has_key {
                                Tag(text: "key …\(st.key_tail)", color: .accentColor)
                                Tag(text: "今日已测 \(todayCnt)/\(maxDaily) 次",
                                    color: todayCnt >= maxDaily ? .orange : (todayCnt > 0 ? .green : .secondary))
                            } else {
                                Tag(text: "未配 Key", color: .orange)
                            }
                            Spacer(minLength: 12)
                            HStack(spacing: 8) {
                                if st.checkin_mode != "none" {
                                    Button("签到") { store.run(["agy", "checkin", st.name]) }
                                }
                                Button("查余额") { store.refreshBalances(station: st.name) }
                                    .disabled(store.quotaLoading)
                                Button(store.probeButtonLabel(for: st.name)) { store.toggleOrEnqueueProbe([st.name]) }
                                    .disabled(!st.has_key || store.activeProbeSites.contains(st.name))
                                Button("查看/改Key") { editingStation = st }
                                Button("删除", role: .destructive) {
                                    store.run(["station", "rm", st.name], confirm: "确定删除中转站 \(st.name) 及其保存的配置？")
                                }
                            }
                            .fixedSize(horizontal: true, vertical: false)
                        }

                        // Line 2: URL + Check-in Mode + Username + Membership Badges
                        HStack(spacing: 8) {
                            Text(st.url ?? "")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Tag(text: checkinModeLabel(st.checkin_mode), color: .secondary)
                            if let u = st.username, !u.isEmpty {
                                Text("账号：\(u)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            if st.in_agy { Tag(text: "已入反重力", color: .purple) }
                            if st.in_codex { Tag(text: "已入Codex", color: .blue) }
                        }

                        // Line 3: Balance + Check-in Status + Probe Timestamp
                        HStack(spacing: 16) {
                            Text(formatBalance(st.balance))
                                .font(.callout).bold()
                                .foregroundStyle(st.balance?.left != nil || st.balance?.used != nil ? .primary : .secondary)

                            if st.checkin_mode != "none" {
                                HStack(spacing: 4) {
                                    Text("签到：").font(.caption).foregroundStyle(.secondary)
                                    if r?.status == "error" {
                                        Text("失败（\((r?.error ?? "").prefix(42))）").font(.caption).foregroundStyle(.red)
                                    } else if r?.status == "wait" {
                                        Text("暂无可领").font(.caption).foregroundStyle(.orange)
                                    } else if r?.date == today {
                                        let gain = r?.awarded.map { String(format: " +$%.2f", $0) } ?? ""
                                        Text("今日已签\(gain)").font(.caption).foregroundStyle(.green)
                                    } else {
                                        Text("今日未签（上次 \(shortTime(r?.at))）").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            Spacer()
                            if let pat = st.probed_at {
                                Text("实测于 \(shortTime(pat))")
                                    .font(.caption).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }

                        // Line 4: Real probed model availability summary (stacked cleanly with full vertical growth)
                        let avail = st.available_models ?? []
                        let unavail = st.unavailable_models ?? []
                        if !avail.isEmpty || !unavail.isEmpty {
                            VStack(alignment: .leading, spacing: 3) {
                                if !avail.isEmpty {
                                    Text("✓ 实测可用：" + avail.joined(separator: "、"))
                                        .font(.caption).bold().foregroundStyle(.green)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .textSelection(.enabled)
                                } else {
                                    Text("✗ 本次实测无可用常用模型")
                                        .font(.caption).foregroundStyle(.orange)
                                }
                                if !unavail.isEmpty {
                                    Text("不可用：" + unavail.map { "\($0.model)（\($0.reason)）" }.joined(separator: "，"))
                                        .font(.caption).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .textSelection(.enabled)
                                }
                            }
                        } else if !st.has_key {
                            Text("提示：该签到账号尚未关联 API Key，点击「查看/改Key」补充后即可实测常用模型并在反重力/Codex 中使用。")
                                .font(.caption).foregroundStyle(.orange)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("中转站与账号列表（一账号对应一 Key，支持勾选多站批量测模型或排队单测）").font(.headline)
                Spacer()
            }

            // 3. Detailed Probe Results List (full height inside outer PageScroll — zero nested scroll trap or clipping!)
            CardSection {
                ProbeResults(probe: s.probe, filterSite: probeSiteFilter, onlyAvailable: probeOnlyAvailable)
            } header: {
                Text("常用模型真实请求检测明细").font(.headline)
                Spacer()
                HStack(spacing: 10) {
                    Toggle("仅看可用", isOn: $probeOnlyAvailable)
                        .toggleStyle(.checkbox)
                        .font(.callout)
                        .fixedSize()
                    Text("筛选站点").font(.callout).foregroundStyle(.secondary).fixedSize()
                    Picker("", selection: $probeSiteFilter) {
                        Text("全部站点").tag("all")
                        ForEach(stations) { st in Text(st.name).tag(st.name) }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }
            }

            // 4. Add New Station Unified Form
            CardSection("新增中转站 / 签到账号") {
                FieldRow(title: "站点名字") {
                    TextField("如 anyrouter-main 或 xingchi", text: $newName)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 440)
                }
                FieldRow(title: "站点地址") {
                    TextField("https://example.com", text: $newURL)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 440)
                }
                FieldRow(title: "API Key（可随时修改）") {
                    HStack(spacing: 8) {
                        if showNewKey {
                            TextField("sk-...", text: $newKey)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.body, design: .monospaced))
                        } else {
                            SecureField("sk-...", text: $newKey)
                                .textFieldStyle(.roundedBorder)
                        }
                        Button(showNewKey ? "隐藏" : "显示") { showNewKey.toggle() }
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .frame(maxWidth: 440)
                }
                FieldRow(title: "每日签到类型") {
                    Picker("", selection: $newMode) {
                        Text("仅 API Key（无每日签到，如 Sub2API 公益站）").tag("none")
                        Text("NewAPI 站内按钮签到（需用户名+密码）").tag("newapi")
                        Text("老版登录即签到（如 AgentRouter）").tag("login")
                        Text("浏览器过盾签到（如 AnyRouter，支持弹窗或密码）").tag("browser")
                        Text("Sub2API 邮箱密码签到").tag("sub2api")
                    }
                    .labelsHidden()
                    .frame(maxWidth: 440)
                }
                if newMode != "none" {
                    Divider()
                    FieldRow(title: "用户名或邮箱") {
                        TextField("", text: $newUser)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 440)
                    }
                    if newMode == "login" || newMode == "browser" || newMode == "newapi" {
                        FieldRow(title: "用户 ID（可空）") {
                            TextField("", text: $newUID)
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 440)
                        }
                    }
                    if newMode == "login" || newMode == "browser" {
                        FieldRow(title: "系统访问令牌（可空）") {
                            TextField("", text: $newToken)
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 440)
                        }
                    }
                    FieldRow(title: "签到登录密码") {
                        SecureField("浏览器弹窗登录模式可留空", text: $newPassword)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 440)
                    }
                }
                HStack(spacing: 10) {
                    if newMode == "browser" && newPassword.isEmpty {
                        Button("保存并弹出 Chrome 登录保存会话") {
                            var args = ["station", "save", newName, "--url", newURL, "--mode", "browser"]
                            if !newKey.isEmpty { args += ["--key", newKey] }
                            Task {
                                _ = await Runner.exec(args)
                                store.run(["station", "browser-login", newName])
                                newName = ""; newURL = ""; newKey = ""
                            }
                        }
                        .disabled(newName.isEmpty || newURL.isEmpty)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    Spacer()
                    Button("保存中转站") {
                        var args = ["station", "save", newName, "--url", newURL, "--mode", newMode,
                                    "--user", newUser, "--uid", newUID]
                        if !newKey.isEmpty { args += ["--key", newKey] }
                        if !newToken.isEmpty { args += ["--token", newToken] }
                        let pw = newPassword.isEmpty ? nil : newPassword
                        store.run(args, input: pw)
                        newName = ""; newURL = ""; newKey = ""; newPassword = ""; newToken = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newName.isEmpty || newURL.isEmpty || (newMode == "none" && newKey.isEmpty))
                    .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
        .sheet(item: $editingStation) { st in
            StationEditSheet(station: st).environmentObject(store)
        }
        .onAppear {
            if targetModelsInput.isEmpty {
                targetModelsInput = (s.probe?.targets ?? ["gpt-6.1-sol", "gpt-6.2-sol", "gpt-6-astra", "gpt-6.2-astra", "gemini-4-neon", "gemini-4-carbon"]).joined(separator: ", ")
            }
        }
    }
}

// MARK: - Tab 6: Claude Official Accounts

struct AccountsView: View {
    @EnvironmentObject var store: Store
    let title: String
    let note: String
    let prefix: [String]
    let accounts: Accounts
    @State private var newName = ""

    var body: some View {
        PageScroll {
            CardSection(title, footer: note) {
                FieldRow(title: "当前登录账号") {
                    Text(accounts.current ?? "未登录").bold().textSelection(.enabled)
                }
            }

            CardSection("已保存的账号") {
                if accounts.profiles.isEmpty {
                    Text("还没有保存的账号").foregroundStyle(.secondary)
                }
                ForEach(Array(accounts.profiles.enumerated()), id: \.element.id) { idx, p in
                    if idx > 0 { Divider() }
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text(p.name).font(.headline).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                                if p.current { Tag(text: "当前使用", color: .green) }
                            }
                            Text("\(p.email ?? "")  ·  保存于 \(shortTime(p.savedAt))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 12)
                        HStack(spacing: 8) {
                            if !p.current {
                                Button("切换到此账号") {
                                    store.run(prefix + ["use", p.name], confirm: "切换到 \(p.name)（\(p.email ?? "")）？")
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            Button("覆盖保存") {
                                store.run(prefix + ["save", p.name, "--force"], confirm: "用当前登录的账号覆盖 \(p.name)？")
                            }
                            Button("删除", role: .destructive) {
                                store.run(prefix + ["rm", p.name], confirm: "删除 \(p.name)？")
                            }
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }

            CardSection("把当前登录的账号保存为") {
                HStack(spacing: 10) {
                    Text("账号档案名").fixedSize()
                    TextField("如 work", text: $newName)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 280)
                    Button("保存") {
                        store.run(prefix + ["save", newName])
                        newName = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newName.isEmpty)
                    .fixedSize(horizontal: true, vertical: false)
                    Spacer()
                }
            }
        }
    }
}

// MARK: - Main Window (Six Tabs, Gemini CLI Tab Removed)

enum Page: String, CaseIterable, Identifiable {
    case agy, codex, collab, calllog, stations, claude
    var id: String { rawValue }
    var title: String {
        switch self {
        case .agy: return "反重力"
        case .codex: return "Codex 管理"
        case .collab: return "协作模式"
        case .calllog: return "调用日志"
        case .stations: return "中转站管理与签到"
        case .claude: return "Claude 账号"
        }
    }
    var icon: String {
        switch self {
        case .agy: return "arrow.triangle.branch"
        case .codex: return "point.3.connected.trianglepath.dotted"
        case .collab: return "person.3"
        case .calllog: return "list.bullet.rectangle"
        case .stations: return "server.rack"
        case .claude: return "person.crop.circle"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var store: Store
    @State private var outputExpanded = false

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $store.page) { p in
                Label(p.title, systemImage: p.icon).tag(p)
            }
            .navigationSplitViewColumnWidth(min: 185, ideal: 205)
        } detail: {
            Group {
                if let s = store.state {
                    switch store.page ?? .agy {
                    case .agy: AgyView(s: s)
                    case .codex: CodexView(s: s)
                    case .collab: CollabView(s: s)
                    case .calllog: CallLogView()
                    case .stations: StationsView(s: s)
                    case .claude:
                        AccountsView(title: "Claude Code 官方账号",
                                     note: "切换后请重启 claude 会话生效。ccauth 绝不代理或监控 Claude 官方账号请求。",
                                     prefix: [], accounts: s.claude)
                    }
                } else if let err = store.loadError {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle").font(.largeTitle)
                        Text(err).textSelection(.enabled).frame(maxWidth: 540)
                        Button("重试") { Task { await store.refresh() } }
                    }.padding()
                } else {
                    ProgressView("读取中…")
                }
            }
            .navigationTitle((store.page ?? .agy).title)
            .toolbar {
                ToolbarItem {
                    if store.busy || store.probing || store.quotaLoading {
                        ProgressView().controlSize(.small)
                    }
                }
                ToolbarItem {
                    Button { store.importConfigDialog() } label: {
                        Label("导入配置", systemImage: "square.and.arrow.down")
                    }
                    .help("从 JSON 文件导入朋友分享或备份的中转站与协作配置")
                }
                ToolbarItem {
                    Button { store.showExportSheet = true } label: {
                        Label("导出配置", systemImage: "square.and.arrow.up")
                    }
                    .help("导出当前中转站、分流路由与协作配置分享给朋友")
                }
                ToolbarItem {
                    Button { Task { await store.refresh() } } label: {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }
                }
            }
            .sheet(isPresented: $store.showExportSheet) {
                ExportConfigSheet().environmentObject(store)
            }
            .safeAreaInset(edge: .bottom) {
                if store.showOutput {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            Image(systemName: store.outputOK ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                .foregroundStyle(store.outputOK ? .green : .red)
                            Text(store.outputOK ? "执行完成" : "执行失败").bold()
                            Spacer()
                            Button(outputExpanded ? "收起高度" : "展开高度") {
                                outputExpanded.toggle()
                            }
                            .buttonStyle(.borderless)
                            .fixedSize()
                            Button("复制输出") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(store.output, forType: .string)
                            }
                            .buttonStyle(.borderless)
                            .fixedSize()
                            Button("关闭") { store.showOutput = false }
                                .buttonStyle(.borderless)
                                .fixedSize()
                        }
                        ScrollView([.horizontal, .vertical]) {
                            Text(store.output.isEmpty ? "（没有输出）" : store.output)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .fixedSize(horizontal: true, vertical: true)
                                .padding(.trailing, 12)
                                .padding(.bottom, 6)
                        }
                        .frame(maxWidth: .infinity, maxHeight: outputExpanded ? 420 : 195, alignment: .topLeading)
                    }
                    .padding(12)
                    .background(.bar)
                }
            }
        }
        .task {
            await store.refresh()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                if !store.busy && !store.probing && NSApplication.shared.isActive { await store.refresh() }
            }
        }
    }
}

@main
struct CcauthApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        WindowGroup("ccauth") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 960, minHeight: 640)
        }
        .defaultSize(width: 1180, height: 820)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("导入配置…") { store.importConfigDialog() }.keyboardShortcut("i", modifiers: [.command, .shift])
                Button("导出配置…") { store.showExportSheet = true }.keyboardShortcut("e", modifiers: [.command, .shift])
                Divider()
                Button("刷新") { Task { await store.refresh() } }.keyboardShortcut("r")
            }
        }
    }
}

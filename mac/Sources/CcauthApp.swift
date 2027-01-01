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
    var writing: WritingState?
    var official_fp: [String: OfficialFP]?
}

/// Fingerprint test of the official accounts, under the keys "codex" and "agy".
struct OfficialFP: Decodable {
    struct Model: Decodable {
        var id: String
        var efforts: [String]
        var fast: Bool
    }
    struct Choice: Decodable {
        var model: String
        var effort: String
        var fast: Bool
    }
    struct Result: Decodable {
        var status: String
        var line: String
        var asked_for: String
        var at: String?
    }
    var models: [Model]
    var choice: Choice
    var results: [String: Result]
    var expired: [String]
}

struct WritingPrinciple: Decodable, Identifiable {
    var id: String
    var title: String
    var detail: String
}

struct BannedWordItem: Decodable, Identifiable {
    var term: String
    var lang: String
    var cat: String
    var source: String
    var enabled: Bool
    var id: String { term }
}

struct TermNormItem: Decodable, Identifiable {
    var bad: String
    var good: String
    var note: String
    var source: String
    var enabled: Bool
    var id: String { bad }
}

struct WritingState: Decodable {
    var enabled: Bool
    var injected: Bool?
    var targets: [String]
    var principles: [WritingPrinciple]
    var custom_rules: [String]
    var banned_items: [BannedWordItem]
    var active_banned_count: Int
    var term_items: [TermNormItem]
    var active_term_count: Int
    var rb_url: String
    var biwrite_url: String?
    var rb_synced_at: String?
    var rb_source: String?
    var preview: String?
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
    var model_fingerprints: [String: ProbeFingerprint]?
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
    var default_model: String?
    var pin_model: String?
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

struct FingerprintTopCandidate: Decodable, Hashable {
    var rank: Int?
    var model: String?
    var display_name: String?
    var family: String?
    var score: Double?
    var prob: Double?
}

struct FingerprintSequence: Decodable, Hashable {
    var autocorrelation: Double?
    var small_step_share: Double?
    var nearby_pair_share: Double?
    var model_like: Bool?
}

struct ProbeFastMode: Decodable, Hashable {
    var status: String?
    var label: String?
    var summary: String?
    var method: String?
    var response_service_tier: String?
    var cost_ratio: Double?
    var fast_tps: Double?
    var std_tps: Double?
    var speed_ratio: Double?
}

struct ProbeFingerprint: Decodable, Hashable {
    var status: String?
    var label: String?
    var summary: String?
    var samples: Int?
    var submitted: Int?
    var parsed_numbers: Int?
    var total_models: Int?
    var top1_model: String?
    var top1_display: String?
    var top1_family: String?
    var top1_score: Double?
    var top1_prob: Double?
    var claim_rank: Int?
    var top3: [FingerprintTopCandidate]?
    var sequence: FingerprintSequence?
    var response_model: String?
    var out_tokens: Int?
    var think_tokens: Int?
    var decode_tps: Double?
    var sig_kind: String?
    var nerf_flags: [String]?
    var nerf_label: String?
    var fast_mode: ProbeFastMode?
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
    var fingerprint: ProbeFingerprint?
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
    var direct_station: String?
    var direct_model: String?
    var direct_url: String?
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
    var fast_mode: Bool?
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
    @Published var probeCalibrate = false
    @Published var activeProbeSites: Set<String> = []
    @Published var queuedProbeSites: [String] = []
    @Published var busy = false
    @Published var fpRunning: Set<String> = []
    @Published var fpPick: [String: OfficialFP.Choice] = [:]
    @Published var output = ""
    @Published var outputOK = true
    @Published var showOutput = false
    @Published var loadError: String?
    @Published var showExportSheet = false
    @Published var isWindowFullScreen = false
    private var queuedForceSites: Set<String> = []

    static let defaultFontScale: Double = 1.08
    @Published var fontScale: Double = {
        let saved = UserDefaults.standard.double(forKey: "ccauth_font_scale")
        return (saved >= 0.85 && saved <= 1.50) ? saved : 1.08
    }() {
        didSet {
            let clamped = min(1.38, max(0.90, fontScale))
            if abs(clamped - fontScale) > 0.0001 {
                fontScale = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: "ccauth_font_scale")
        }
    }
    @Published var fullScreenBoost: Bool = {
        if UserDefaults.standard.object(forKey: "ccauth_fullscreen_boost") == nil { return true }
        return UserDefaults.standard.bool(forKey: "ccauth_fullscreen_boost")
    }() {
        didSet {
            UserDefaults.standard.set(fullScreenBoost, forKey: "ccauth_fullscreen_boost")
        }
    }

    var effectiveUIScale: CGFloat {
        let boosted = (fullScreenBoost && isWindowFullScreen) ? (fontScale * 1.12) : fontScale
        return CGFloat(min(1.38, max(0.90, boosted)))
    }

    func adjustFontScale(by delta: Double) {
        fontScale = ((fontScale + delta) * 100).rounded() / 100
    }

    func resetFontScale() {
        fontScale = Self.defaultFontScale
    }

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

    /// What the next fingerprint test asks for, limited to what the chosen model offers.
    func fpChoice(_ kind: String) -> OfficialFP.Choice? {
        guard let fp = state?.official_fp?[kind], let first = fp.models.first else { return nil }
        var c = fpPick[kind] ?? fp.choice
        let m = fp.models.first { $0.id == c.model } ?? first
        c.model = m.id
        if !m.efforts.contains(c.effort) { c.effort = m.efforts.first ?? "" }
        c.fast = c.fast && m.fast
        return c
    }

    /// Runs beside everything else: a test takes from half a minute to several minutes.
    func testFingerprint(_ kind: String, _ name: String) {
        let id = kind + "/" + name
        guard let c = fpChoice(kind), !fpRunning.contains(id) else { return }
        var args = [kind, "fingerprint", name, "--model", c.model, "--samples", "3", c.fast ? "--fast" : "--no-fast"]
        if !c.effort.isEmpty { args += ["--effort", c.effort] }
        if state?.official_fp?[kind]?.expired.contains(name) == true {
            let alert = NSAlert()
            alert.messageText = "\(name) 保存的登录已过期"
            alert.informativeText = "先让 Codex 更新它的登录再测，更新后会存回这个账号。当前正在用的账号不受影响。"
            alert.addButton(withTitle: "更新并测试")
            alert.addButton(withTitle: "取消")
            if alert.runModal() != .alertFirstButtonReturn { return }
            args.append("--renew")
        }
        fpRunning.insert(id)
        Task {
            let before = state?.official_fp?[kind]?.results[name]?.at
            let (code, text) = await Runner.exec(args)
            await refresh()
            fpRunning.remove(id)
            if code != 0 && state?.official_fp?[kind]?.results[name]?.at == before {
                output = text.trimmingCharacters(in: .whitespacesAndNewlines)
                outputOK = false
                showOutput = true
            }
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
            alert.informativeText = "以下站点今天已用指纹盲测实测满 \(maxDaily) 次：\n\(overLimit.joined(separator: "、"))\n\n频繁发起模型检测容易触发公益站/中转站风控封号。"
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
                if probeCalibrate { cmd.append("--calibrate") }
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

private struct UIScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1.08
}

private struct WindowWideKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var uiScale: CGFloat {
        get { self[UIScaleKey.self] }
        set { self[UIScaleKey.self] = newValue }
    }
    var isWindowWide: Bool {
        get { self[WindowWideKey.self] }
        set { self[WindowWideKey.self] = newValue }
    }
}

enum AppTextRole {
    case sheetTitle      // Modal sheet header
    case sectionTitle    // Card section header (distinctly larger than row titles)
    case itemTitle       // Station / account / row primary title
    case subhead         // Sub-section header (never smaller than body text)
    case body            // Primary form & control text
    case callout         // Secondary descriptions, URLs, balances
    case note            // Auxiliary hints, status summaries, footers (replaces tiny 10pt .caption)
    case tag             // Pill tags & word chips
    case monoBody        // Monospaced model IDs & inputs
    case monoNote        // Monospaced command output & logs
    case sidebar         // Left navigation sidebar items
}

private struct ScaledFontModifier: ViewModifier {
    @Environment(\.uiScale) private var scale
    let role: AppTextRole

    var resolvedFont: Font {
        switch role {
        case .sheetTitle:   return .system(size: round(18.0 * scale), weight: .bold)
        case .sectionTitle: return .system(size: round(15.8 * scale), weight: .semibold)
        case .itemTitle:    return .system(size: round(15.0 * scale), weight: .semibold)
        case .subhead:      return .system(size: round(14.2 * scale), weight: .semibold)
        case .body:         return .system(size: round(13.8 * scale))
        case .callout:      return .system(size: round(13.3 * scale))
        case .note:         return .system(size: round(12.5 * scale))
        case .tag:          return .system(size: round(12.2 * scale), weight: .medium)
        case .monoBody:     return .system(size: round(13.2 * scale), design: .monospaced)
        case .monoNote:     return .system(size: round(12.5 * scale), design: .monospaced)
        case .sidebar:      return .system(size: round(14.0 * scale))
        }
    }

    func body(content: Content) -> some View {
        content.font(resolvedFont)
    }
}

private struct ScaledMaxWidthModifier: ViewModifier {
    @Environment(\.uiScale) private var scale
    let base: CGFloat
    func body(content: Content) -> some View {
        content.frame(maxWidth: round(base * scale))
    }
}

extension View {
    func appFont(_ role: AppTextRole) -> some View {
        modifier(ScaledFontModifier(role: role))
    }
    func scaledMaxWidth(_ base: CGFloat) -> some View {
        modifier(ScaledMaxWidthModifier(base: base))
    }
}

/// App lifecycle & CleanQuit tray integration:
/// - Preserves native macOS traffic-light full-screen exit button (never mutates state mid-transition).
/// - Closing the window (`×` or `⌘W`) stashes ccauth into CleanQuit's menu bar icon when CleanQuit is installed,
///   or falls back automatically to a standalone ccauth menu bar icon when CleanQuit is absent.
@MainActor
final class AppLifecycleController: NSObject, NSApplicationDelegate {
    static let shared = AppLifecycleController()

    nonisolated private static let cleanQuitBundleID = "io.github.cleanquit.app"
    nonisolated private static let selfBundleID = Bundle.main.bundleIdentifier ?? "io.github.qzkinhit.ccauth"

    private static let stashRegisterNote = Notification.Name("io.github.cleanquit.stash.register")
    private static let stashUnregisterNote = Notification.Name("io.github.cleanquit.stash.unregister")
    private static let stashAckNote = Notification.Name("io.github.cleanquit.stash.ack")
    private static let stashRestoreNote = Notification.Name("io.github.cleanquit.stash.restore")
    private static let stashQuitNote = Notification.Name("io.github.cleanquit.stash.quit")
    private static let stashPingNote = Notification.Name("io.github.cleanquit.stash.ping")

    weak var mainWindow: NSWindow?
    weak var store: Store?

    private var windowTokens: [NSObjectProtocol] = []
    private var dncTokens: [NSObjectProtocol] = []
    private var wsTokens: [NSObjectProtocol] = []

    private var isStashed = false
    private var ackedByCleanQuit = false
    private var pendingStashAfterExitFullScreen = false
    private var standaloneStatusItem: NSStatusItem?
    private var fallbackWorkItem: DispatchWorkItem?

    func applicationWillFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
        setupCrossAppObservers()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag || isStashed {
            restoreMainWindow()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        sendUnregisterToCleanQuit()
        hideStandaloneStatusItem()
    }

    private func setupCrossAppObservers() {
        guard dncTokens.isEmpty else { return }
        let dnc = DistributedNotificationCenter.default()

        let ackTok = dnc.addObserver(forName: Self.stashAckNote, object: nil, queue: .main) { [weak self] note in
            guard (note.userInfo?["bundleID"] as? String) == Self.selfBundleID else { return }
            Task { @MainActor in
                guard let self, self.isStashed else { return }
                self.ackedByCleanQuit = true
                self.fallbackWorkItem?.cancel()
                self.fallbackWorkItem = nil
                self.hideStandaloneStatusItem()
            }
        }

        let restoreTok = dnc.addObserver(forName: Self.stashRestoreNote, object: nil, queue: .main) { [weak self] note in
            guard (note.userInfo?["bundleID"] as? String) == Self.selfBundleID else { return }
            Task { @MainActor in
                self?.restoreMainWindow()
            }
        }

        let quitTok = dnc.addObserver(forName: Self.stashQuitNote, object: nil, queue: .main) { [weak self] note in
            guard (note.userInfo?["bundleID"] as? String) == Self.selfBundleID else { return }
            Task { @MainActor in
                self?.requestTrueQuit()
            }
        }

        let pingTok = dnc.addObserver(forName: Self.stashPingNote, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isStashed else { return }
                self.sendRegisterToCleanQuit()
            }
        }

        dncTokens = [ackTok, restoreTok, quitTok, pingTok]

        let wsTok = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == Self.cleanQuitBundleID else { return }
            Task { @MainActor in
                guard let self, self.isStashed else { return }
                self.ackedByCleanQuit = false
                self.showStandaloneStatusItem()
            }
        }
        wsTokens = [wsTok]
    }

    func attachWindow(_ win: NSWindow) {
        guard mainWindow !== win else { return }
        windowTokens.forEach { NotificationCenter.default.removeObserver($0) }
        windowTokens.removeAll()

        mainWindow = win
        win.isRestorable = false
        win.collectionBehavior.insert(.fullScreenPrimary)
        ensureStandardButtonsAndCloseHook(on: win)
        store?.isWindowFullScreen = win.styleMask.contains(.fullScreen)

        let enterTok = NotificationCenter.default.addObserver(
            forName: NSWindow.didEnterFullScreenNotification,
            object: win,
            queue: .main
        ) { [weak self, weak win] _ in
            Task { @MainActor in
                guard let self, let win else { return }
                self.store?.isWindowFullScreen = true
                self.ensureStandardButtonsAndCloseHook(on: win)
            }
        }

        let exitTok = NotificationCenter.default.addObserver(
            forName: NSWindow.didExitFullScreenNotification,
            object: win,
            queue: .main
        ) { [weak self, weak win] _ in
            Task { @MainActor in
                guard let self, let win else { return }
                self.store?.isWindowFullScreen = false
                self.ensureStandardButtonsAndCloseHook(on: win)
                if self.pendingStashAfterExitFullScreen {
                    self.pendingStashAfterExitFullScreen = false
                    self.performStash(win)
                }
            }
        }

        windowTokens = [enterTok, exitTok]
    }

    private func ensureStandardButtonsAndCloseHook(on win: NSWindow) {
        for kind: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            if let btn = win.standardWindowButton(kind) {
                btn.isHidden = false
                btn.isEnabled = true
                if kind == .closeButton {
                    btn.target = self
                    btn.action = #selector(handleCloseButton(_:))
                }
            }
        }
    }

    @objc func handleCloseButton(_ sender: Any?) {
        stashMainWindow()
    }

    func exitFullScreenIfNeeded() {
        guard let win = mainWindow ?? NSApp.keyWindow ?? NSApp.mainWindow else { return }
        if win.styleMask.contains(.fullScreen) {
            win.toggleFullScreen(nil)
        }
    }

    func toggleFullScreen() {
        guard let win = mainWindow ?? NSApp.keyWindow ?? NSApp.mainWindow else { return }
        win.toggleFullScreen(nil)
    }

    func stashMainWindow() {
        guard let win = mainWindow ?? NSApp.keyWindow ?? NSApp.mainWindow else { return }
        if win.styleMask.contains(.fullScreen) {
            pendingStashAfterExitFullScreen = true
            win.toggleFullScreen(nil)
            return
        }
        performStash(win)
    }

    private func performStash(_ win: NSWindow) {
        isStashed = true
        ackedByCleanQuit = false
        win.orderOut(nil)
        NSApp.setActivationPolicy(.accessory)

        let runningCQ = NSRunningApplication.runningApplications(withBundleIdentifier: Self.cleanQuitBundleID)
            .first(where: { !$0.isTerminated })
        let installedCQURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.cleanQuitBundleID)
            ?? (FileManager.default.fileExists(atPath: "/Applications/CleanQuit.app")
                ? URL(fileURLWithPath: "/Applications/CleanQuit.app")
                : nil)

        fallbackWorkItem?.cancel()

        if runningCQ != nil {
            sendRegisterToCleanQuit()
            scheduleStandaloneFallback(after: 0.45)
        } else if let cqURL = installedCQURL {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = false
            NSWorkspace.shared.openApplication(at: cqURL, configuration: cfg) { [weak self] _, err in
                Task { @MainActor in
                    guard let self, self.isStashed else { return }
                    if err == nil {
                        self.sendRegisterToCleanQuit()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                            guard let self, self.isStashed, !self.ackedByCleanQuit else { return }
                            self.sendRegisterToCleanQuit()
                        }
                    } else {
                        self.showStandaloneStatusItem()
                    }
                }
            }
            scheduleStandaloneFallback(after: 1.15)
        } else {
            showStandaloneStatusItem()
        }
    }

    private func scheduleStandaloneFallback(after seconds: Double) {
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isStashed, !self.ackedByCleanQuit else { return }
            self.showStandaloneStatusItem()
        }
        fallbackWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func currentStatusSubtitle() -> String {
        guard let s = store?.state else { return "中转站分流与协作工作台" }
        let agyText = s.agy.active == "official" ? "反重力官方" : "反重力:\(s.agy.active)"
        let cdxText = s.codex.enabled ? "Codex分流开启" : "Codex直连"
        return "\(agyText) · \(cdxText)"
    }

    private func sendRegisterToCleanQuit() {
        DistributedNotificationCenter.default().postNotificationName(
            Self.stashRegisterNote,
            object: nil,
            userInfo: [
                "bundleID": Self.selfBundleID,
                "name": "ccauth",
                "subtitle": currentStatusSubtitle(),
                "bundlePath": Bundle.main.bundlePath,
                "pid": "\(ProcessInfo.processInfo.processIdentifier)"
            ],
            deliverImmediately: true
        )
    }

    private func sendUnregisterToCleanQuit() {
        DistributedNotificationCenter.default().postNotificationName(
            Self.stashUnregisterNote,
            object: nil,
            userInfo: ["bundleID": Self.selfBundleID],
            deliverImmediately: true
        )
    }

    private func showStandaloneStatusItem() {
        if standaloneStatusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            if let btn = item.button {
                let img = NSImage(systemSymbolName: "arrow.triangle.branch", accessibilityDescription: "ccauth")
                img?.isTemplate = true
                btn.image = img
                btn.toolTip = "ccauth（点击展开或管理）"
            }
            standaloneStatusItem = item
        }
        rebuildStandaloneMenu()
    }

    private func rebuildStandaloneMenu() {
        guard let item = standaloneStatusItem else { return }
        let menu = NSMenu()

        let openItem = NSMenuItem(title: "打开 ccauth 主界面", action: #selector(handleMenuRestore(_:)), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let infoItem = NSMenuItem(title: currentStatusSubtitle(), action: nil, keyEquivalent: "")
        infoItem.isEnabled = false
        menu.addItem(infoItem)

        menu.addItem(.separator())

        let checkinItem = NSMenuItem(title: "后台执行全部立即签到", action: #selector(handleMenuCheckin(_:)), keyEquivalent: "")
        checkinItem.target = self
        menu.addItem(checkinItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "彻底退出 ccauth", action: #selector(handleMenuQuit(_:)), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
    }

    private func hideStandaloneStatusItem() {
        if let item = standaloneStatusItem {
            NSStatusBar.system.removeStatusItem(item)
            standaloneStatusItem = nil
        }
    }

    @objc private func handleMenuRestore(_ sender: Any?) {
        restoreMainWindow()
    }

    @objc private func handleMenuCheckin(_ sender: Any?) {
        store?.run(["agy", "checkin"])
    }

    @objc private func handleMenuQuit(_ sender: Any?) {
        requestTrueQuit()
    }

    func restoreMainWindow() {
        fallbackWorkItem?.cancel()
        fallbackWorkItem = nil
        isStashed = false
        ackedByCleanQuit = false
        pendingStashAfterExitFullScreen = false
        hideStandaloneStatusItem()
        sendUnregisterToCleanQuit()

        NSApp.setActivationPolicy(.regular)
        if let win = mainWindow ?? NSApp.windows.first {
            ensureStandardButtonsAndCloseHook(on: win)
            if win.isMiniaturized { win.deminiaturize(nil) }
            win.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func requestTrueQuit() {
        fallbackWorkItem?.cancel()
        isStashed = false
        hideStandaloneStatusItem()
        sendUnregisterToCleanQuit()
        NSApp.terminate(nil)
    }
}

/// Attaches the hosting NSWindow once without firing state mutations during resize/full-screen animations.
struct MainWindowAccessor: NSViewRepresentable {
    let store: Store

    func makeNSView(context: Context) -> AccessorView {
        let v = AccessorView()
        v.store = store
        return v
    }

    func updateNSView(_ nsView: AccessorView, context: Context) {}

    final class AccessorView: NSView {
        weak var store: Store?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let win = window else { return }
            AppLifecycleController.shared.store = store
            AppLifecycleController.shared.attachWindow(win)
        }
    }
}

struct StatusDot: View {
    @Environment(\.uiScale) private var uiScale
    var on: Bool
    var onText: String
    var offText: String
    var body: some View {
        HStack(spacing: 6) {
            let d = round(8.5 * uiScale)
            Circle().fill(on ? Color.green : Color.secondary.opacity(0.5)).frame(width: d, height: d)
            Text(on ? onText : offText)
                .appFont(.callout)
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
            .appFont(.tag)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .foregroundStyle(color == .accentColor ? Color.primary : color)
            .background(Capsule().fill(color.opacity(0.16)))
    }
}

/// Model, effort and fast for the fingerprint tests of one kind of official account.
struct FingerprintPicker: View {
    @EnvironmentObject var store: Store
    let kind: String

    private func set(_ change: (inout OfficialFP.Choice) -> Void) {
        guard var c = store.fpChoice(kind) else { return }
        change(&c)
        store.fpPick[kind] = c
    }

    var body: some View {
        if let fp = store.state?.official_fp?[kind], let c = store.fpChoice(kind) {
            let m = fp.models.first { $0.id == c.model }
            HStack(spacing: 10) {
                Text("测指纹用").fixedSize(horizontal: true, vertical: false)
                Picker("", selection: Binding(get: { c.model }, set: { v in set { $0.model = v } })) {
                    ForEach(fp.models, id: \.id) { Text($0.id).tag($0.id) }
                }
                .labelsHidden()
                .scaledMaxWidth(220)
                if let m = m, !m.efforts.isEmpty {
                    Text("思考强度").fixedSize(horizontal: true, vertical: false)
                    Picker("", selection: Binding(get: { c.effort }, set: { v in set { $0.effort = v } })) {
                        ForEach(m.efforts, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .scaledMaxWidth(120)
                }
                if m?.fast == true {
                    Toggle("fast", isOn: Binding(get: { c.fast }, set: { v in set { $0.fast = v } }))
                        .toggleStyle(.checkbox)
                        .fixedSize(horizontal: true, vertical: false)
                }
                Spacer()
            }
        }
    }
}

struct FingerprintButton: View {
    @EnvironmentObject var store: Store
    let kind: String
    let name: String

    var body: some View {
        let running = store.fpRunning.contains(kind + "/" + name)
        Button(running ? "测试中…" : "测指纹") { store.testFingerprint(kind, name) }
            .disabled(running || store.fpChoice(kind) == nil)
            .help("用这个账号问 3 道指纹题，会用掉一点额度，不切换账号")
    }
}

/// The last fingerprint of an account, under its name.
struct FingerprintResult: View {
    @EnvironmentObject var store: Store
    let kind: String
    let name: String

    var body: some View {
        if let r = store.state?.official_fp?[kind]?.results[name] {
            VStack(alignment: .leading, spacing: 1) {
                Text(r.line).foregroundStyle(fpStatusColor(r.status))
                Text("\(r.asked_for)  ·  \(shortTime(r.at))").foregroundStyle(.secondary)
            }
            .appFont(.note)
            .textSelection(.enabled)
        }
    }
}

/// Full-width responsive scrollable page container using LazyVStack for smooth 120fps full-screen scrolling.
struct PageScroll<Content: View>: View {
    @Environment(\.uiScale) private var uiScale
    @Environment(\.isWindowWide) private var isWindowWide
    @ViewBuilder var content: Content
    var body: some View {
        let maxColWidth: CGFloat = isWindowWide ? max(1540, round(1360 * uiScale)) : max(1240, round(1160 * uiScale))
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                content
            }
            .frame(maxWidth: maxColWidth, alignment: .leading)
            .padding(.horizontal, isWindowWide ? 32 : 24)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }
}

/// Native macOS grouped card section with opaque GPU-friendly fill, non-truncating header actions, and optional footer.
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
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 10) {
                header
            }
            .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 13) {
                content
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 1)
            )

            if let footer = footer, !footer.isEmpty {
                Text(footer)
                    .appFont(.note)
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
        self.header = AnyView(Text(title).appFont(.sectionTitle))
    }
}

/// Cached flow layout that precomputes subview sizes once instead of re-measuring on every scroll/layout pass.
struct FlowRow: Layout {
    var hSpacing: CGFloat = 8
    var vSpacing: CGFloat = 6

    struct CacheData {
        var sizes: [CGSize] = []
    }

    func makeCache(subviews: Subviews) -> CacheData {
        CacheData(sizes: subviews.map { $0.sizeThatFits(.unspecified) })
    }

    func updateCache(_ cache: inout CacheData, subviews: Subviews) {
        cache.sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout CacheData) -> CGSize {
        if cache.sizes.count != subviews.count {
            cache.sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        }
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowH: CGFloat = 0
        var usedW: CGFloat = 0
        for sz in cache.sizes {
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

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout CacheData) {
        if cache.sizes.count != subviews.count {
            cache.sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        }
        var x = bounds.minX
        var y = bounds.minY
        var rowH: CGFloat = 0
        for (idx, sub) in subviews.enumerated() {
            let sz = cache.sizes[idx]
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
            VStack(alignment: .leading, spacing: 3) {
                Text(title).appFont(.body)
                if let subtitle = subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .appFont(.note)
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
    @Environment(\.uiScale) private var uiScale
    @Environment(\.dismiss) private var dismiss
    @State private var includeKeys = true
    @State private var includeCheckinSecrets = false
    @State private var includeOfficial = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("导出 ccauth 配置").appFont(.sheetTitle)
            Text("可将当前的中转站地址、分流路由与六角色协作模式一键打包为 JSON 文件分享给朋友，或用于多台电脑迁移备份。")
                .appFont(.callout).foregroundStyle(.secondary)

            Toggle("包含中转站 API Key（朋友导入后可直接使用这些公益站与中转站）", isOn: $includeKeys)
            Toggle("包含签到账号密码与系统访问令牌（分享给他人建议不勾选）", isOn: $includeCheckinSecrets)
            Toggle("包含个人官方账号登录态（Claude / Google / Codex OAuth，仅本人迁移电脑时勾选）", isOn: $includeOfficial)

            if !includeKeys {
                Text("当前为脱敏模板导出：仅导出站点地址、Codex 路由结构与协作模式分工，朋友导入后在「中转站管理与签到」填入自己的 Key 即可。")
                    .appFont(.note).foregroundStyle(.orange)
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
        .padding(22)
        .frame(width: round(580 * min(uiScale, 1.25)))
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
                                Text(a.name).appFont(.itemTitle).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                                if a.current && s.agy.active == "official" {
                                    Tag(text: "使用中", color: .green)
                                } else if a.current {
                                    Tag(text: "已登录（未启用）", color: .secondary)
                                }
                            }
                            Text("\(a.email ?? "?")  ·  保存于 \(shortTime(a.savedAt))")
                                .appFont(.note).foregroundStyle(.secondary)
                            FingerprintResult(kind: "agy", name: a.name)
                        }
                        Spacer(minLength: 12)
                        HStack(spacing: 8) {
                            FingerprintButton(kind: "agy", name: a.name)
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
                if !list.isEmpty {
                    Divider()
                    FingerprintPicker(kind: "agy")
                    Divider()
                }
                HStack(spacing: 10) {
                    Text("保存当前登录账号为").fixedSize(horizontal: true, vertical: false)
                    TextField("名字，如 work", text: $accountName)
                        .textFieldStyle(.roundedBorder)
                        .scaledMaxWidth(260)
                    Button("保存账号") {
                        store.run(["agy", "save", accountName])
                        accountName = ""
                    }
                    .disabled(accountName.trimmingCharacters(in: .whitespaces).isEmpty)
                    .fixedSize(horizontal: true, vertical: false)
                    Spacer()
                }
            }

            CardSection("Antigravity 运行模式", footer: "切换官方账号或第三方中转后，需 ⌘Q 完全退出 Antigravity 桌面版再重新打开。切到中转后，Antigravity 右上角头像仍显示原 Google 账号（用于维持桌面端登录态，属正常现象）；请在模型下拉菜单中确认带 [站点名] 标记的模型（如 Gemini 4 Neon1 [agentrouter]），或在「调用日志」页核实请求已走中转。") {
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
                        .appFont(.note)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("去签到栏测模型") { store.page = .stations }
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
                Text("已加入反重力的第三方中转站").appFont(.sectionTitle)
                Spacer()
                HStack(spacing: 8) {
                    Button("一键同步可用站点与模型") { store.run(["agy", "sync-available"]) }
                        .buttonStyle(.borderedProminent)
                    Button(store.quotaLoading ? "查询中…" : "全部刷新余额") { store.refreshBalances() }
                        .disabled(store.quotaLoading)
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            CardSection("从「中转站管理与签到」添加已有公益站") {
                if candidateStations.isEmpty {
                    Text("「中转站管理与签到」中所有带 API Key 的站点均已加入反重力，可前往「中转站管理与签到」新增更多公益站。")
                        .appFont(.callout).foregroundStyle(.secondary)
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
                        .scaledMaxWidth(520)
                    }
                    if let cand = selectedCandidate {
                        HStack(alignment: .center, spacing: 12) {
                            let gem = cand.available_gemini ?? []
                            if !gem.isEmpty {
                                Text("✓ 该站实测可用 Gemini 模型：\(gem.joined(separator: "、"))")
                                    .appFont(.note).foregroundStyle(.green)
                            } else if cand.probed_at != nil {
                                Text("⚠️ 该站最近一次实测无可用的 Gemini 模型（可能仅支持 Codex/GPT，或当前渠道限流）")
                                    .appFont(.note).foregroundStyle(.orange)
                            } else {
                                Text("该站尚未实测模型可用性，添加后建议点击「实测模型」验证真实可用情况。")
                                    .appFont(.note).foregroundStyle(.secondary)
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
                        .scaledMaxWidth(440)
                }
                FieldRow(title: "站点地址") {
                    TextField("https://example.com", text: $newURL)
                        .textFieldStyle(.roundedBorder)
                        .scaledMaxWidth(440)
                }
                FieldRow(title: "API Key") {
                    SecureField("sk-...", text: $newKey)
                        .textFieldStyle(.roundedBorder)
                        .scaledMaxWidth(440)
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
                Text(p.name).appFont(.itemTitle).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                if !p.key_tail.isEmpty { Tag(text: "key …\(p.key_tail)", color: .secondary) }
                if s.agy.active == p.name { Tag(text: "使用中", color: .green) }
                if let pin = p.pin_model, !pin.isEmpty { Tag(text: "锁定 \(pin)", color: .purple) }
                if p.exhausted { Tag(text: "今日额度用尽", color: .orange) }
                Spacer(minLength: 12)
                HStack(spacing: 8) {
                    if s.agy.active == p.name {
                        Button("当前使用中") {}
                            .disabled(true)
                    } else if p.models.isEmpty && (p.available_gemini ?? []).isEmpty {
                        Button("切换到这里") {
                            store.run(["agy", "use", p.name],
                                      confirm: "\(p.name) 当前未检测到任何可用的 Gemini 模型（该 Key 可能仅支持 Codex/GPT），切换后反重力 Gemini 对话会报错 503。确认仍要切换到这里吗？")
                        }
                        .buttonStyle(.bordered)
                    } else {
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
                Text(p.url ?? "").appFont(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 12)
                Text(formatBalance(p.balance))
                    .appFont(.callout).bold()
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
                    .appFont(.note).bold().foregroundStyle(.green)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                } else if p.probed_at != nil {
                    Text("⚠️ 最近一次实测（\(shortTime(p.probed_at))）该站没有真实可用的 Gemini 模型，请勿盲目切换！")
                        .appFont(.note).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("尚未进行真实请求实测（列表模型仅供参考：\(p.models.isEmpty ? "无" : p.models.joined(separator: "、"))），请点击「实测模型」。")
                        .appFont(.note).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !unavail.isEmpty {
                    Text("✗ 实测不可用：" + unavail.map { "\($0.model)（\($0.reason)）" }.joined(separator: "、"))
                        .appFont(.note).foregroundStyle(.red.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }

            // Line 4: Main model pinning + step routing settings
            HStack(spacing: 8) {
                Text("主模型映射").appFont(.callout).foregroundStyle(.secondary).fixedSize()
                Picker("", selection: Binding(get: { p.pin_model ?? "auto" },
                                              set: { store.run(["agy", "model", p.name, $0]) })) {
                    ForEach(pickerOptions(allCandidateModels, current: p.pin_model, off: "自动映射（优先 neon1 等原生变体）", hints: modelHints), id: \.0) {
                        Text($0.1).tag($0.0 == "off" ? "auto" : $0.0)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)
            }

            HStack(spacing: 20) {
                HStack(spacing: 8) {
                    Text("工具步骤").appFont(.callout).foregroundStyle(.secondary).fixedSize()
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
                    Text("写作步骤").appFont(.callout).foregroundStyle(.secondary).fixedSize()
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
                    Text("备用 Key").appFont(.callout).foregroundStyle(.secondary).fixedSize()
                    Picker("", selection: Binding(get: { p.fallback ?? "off" },
                                                  set: { store.run(["agy", "fallback", p.name, $0]) })) {
                        ForEach(pickerOptions(s.agy.providers.map(\.name).filter { $0 != p.name },
                                              current: p.fallback, off: "无"), id: \.0) { Text($0.1).tag($0.0) }
                    }
                    .labelsHidden()
                    .scaledMaxWidth(280)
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
        let mode = s.codex.enabled ? "routing" : (s.codex.active_mode ?? "official")
        let isOfficialActive = (mode == "official")
        let isDirectActive = (mode == "direct")

        PageScroll {
            // 1. Codex Runtime Mode Overview (mirrors Tab 1 Antigravity: Official / Pure Third-Party Direct / Split Routing)
            CardSection("Codex 运行模式（官方 / 纯第三方中转直连 / 多站分流）",
                        footer: "切换官方账号、纯第三方中转直连或开启多站分流后，新开 Codex 会话（或重启 Codex 应用）生效。纯第三方中转直连不启动本地代理，直接按 CC Switch 格式写入 ~/.codex/config.toml 与 auth.json。") {
                FieldRow(title: "当前运行模式") {
                    if mode == "routing" {
                        Tag(text: "多站分流与故障转移 (127.0.0.1:18766)", color: .purple)
                    } else if isDirectActive {
                        Tag(text: (s.codex.fast_mode == true
                                   ? "纯第三方中转 + Fast 透明转发：\(s.codex.direct_station ?? "custom")"
                                   : "纯第三方中转直连（不开分流）：\(s.codex.direct_station ?? "custom")"),
                            color: .green)
                    } else {
                        Tag(text: "官方 OpenAI 登录直连", color: .blue)
                    }
                    if s.codex.fast_mode == true {
                        Tag(text: "⚡ Fast 已开启", color: .mint)
                    }
                }
                Divider()
                FieldRow(title: "⚡ Codex Fast 模式（强制 priority 加速）",
                         subtitle: "第三方 API Key 模式下 Codex 桌面端会隐藏界面小闪电并下发 default 档位。开启后由 ccauth 本地透明转发自动注入 service_tier=priority，桌面端与 CLI 同时生效（按中转站 Fast 倍率计费，如千刀/轻享约 2x），若站点拒收会自动回退普通档。") {
                    Toggle("", isOn: Binding(
                        get: { s.codex.fast_mode == true },
                        set: { store.run(["codex", "fast", $0 ? "on" : "off"]) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
                if isDirectActive {
                    Divider()
                    let directSt = s.codex.direct_station.flatMap { stationMap[$0] }
                    let directModelPool: [String] = {
                        var out: [String] = []
                        for m in (directSt?.available_codex ?? []) + (s.codex.model_options ?? []) + ["gpt-6.2-sol", "gpt-6.1-sol", "gpt-6.2-astra", "gpt-6-astra"] {
                            if !out.contains(m) { out.append(m) }
                        }
                        return out
                    }()
                    let directHints: [String: String] = {
                        var h: [String: String] = [:]
                        for m in (directSt?.available_models ?? []) { h[m] = "✓ 该站实测可用" }
                        for u in (directSt?.unavailable_models ?? []) { h[u.model] = "✗ \(u.reason)" }
                        return h
                    }()
                    if let durl = s.codex.direct_url, !durl.isEmpty {
                        FieldRow(title: "当前直连地址") {
                            Text(durl).appFont(.monoBody).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                        Divider()
                    }
                    FieldRow(title: "纯中转直连模型", subtitle: "直接写入 ~/.codex/config.toml，无需经过本地分流") {
                        Picker("", selection: Binding(
                            get: { s.codex.direct_model ?? "gpt-6.1-sol" },
                            set: { store.run(["codex", "direct-model", $0]) }
                        )) {
                            ForEach(pickerOptions(directModelPool, current: s.codex.direct_model, off: nil, hints: directHints), id: \.0) {
                                Text($0.1).tag($0.0)
                            }
                        }
                        .labelsHidden()
                        .scaledMaxWidth(460)
                    }
                }
                Divider()
                HStack(spacing: 10) {
                    Button("切回官方直连模式") { store.run(["codex", "use", "official"]) }
                        .disabled(isOfficialActive)
                    if s.codex.enabled {
                        Button("关闭分流并恢复直连") { store.run(["codex", "off"]) }
                    }
                    Spacer()
                    StatusDot(on: s.codex.router,
                              onText: s.codex.enabled ? "分流服务运行中 (:18766)" : "Fast 透明转发运行中 (:18766)",
                              offText: "本地转发未开启（纯直连）")
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            // 2. Official OpenAI / Codex OAuth Accounts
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
                                Text(a.name).appFont(.itemTitle).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                                if a.current && isOfficialActive {
                                    Tag(text: "官方直连中", color: .green)
                                } else if a.current {
                                    Tag(text: "已登录凭据（未启用）", color: .secondary)
                                }
                            }
                            Text("\(a.email ?? "?")  ·  保存于 \(shortTime(a.savedAt))")
                                .appFont(.note).foregroundStyle(.secondary)
                            FingerprintResult(kind: "codex", name: a.name)
                        }
                        Spacer(minLength: 12)
                        HStack(spacing: 8) {
                            FingerprintButton(kind: "codex", name: a.name)
                            Button(a.current && isOfficialActive ? "当前使用" : "切到此官方账号") {
                                store.run(["codex", "use", "official", a.name],
                                          confirm: "切换 Codex 到官方账号 \(a.name)（\(a.email ?? "")）？新开会话生效。")
                            }
                            .disabled(a.current && isOfficialActive)
                            Button("删除", role: .destructive) {
                                store.run(["codex", "forget", a.name], confirm: "删除已保存的 Codex 官方账号 \(a.name)？")
                            }
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
                if !offs.isEmpty {
                    Divider()
                    FingerprintPicker(kind: "codex")
                    Divider()
                }
                HStack(spacing: 10) {
                    Text("保存当前登录官方账号为").fixedSize(horizontal: true, vertical: false)
                    TextField("名字，如 personal", text: $officialName)
                        .textFieldStyle(.roundedBorder)
                        .scaledMaxWidth(240)
                    Button("保存官方账号") {
                        store.run(["codex", "save", officialName, "--force"])
                        officialName = ""
                    }
                    .disabled(officialName.trimmingCharacters(in: .whitespaces).isEmpty)
                    .fixedSize(horizontal: true, vertical: false)
                    Spacer()
                }
            }

            // 3. Direct Third-Party Relay Stations (CC Switch style — NO split routing required!)
            CardSection {
                HStack(alignment: .center, spacing: 12) {
                    Text("类似 CC Switch 与第一栏反重力：点击任意站点的「直连切到此站」即可关闭分流、直接将中转站地址与 API Key 写入 Codex 配置；也可点右上角「一键同步可用站点与模型」自动拉取实测可用的 Codex 中转站。")
                        .appFont(.note)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("去签到栏测模型") { store.page = .stations }
                        .fixedSize(horizontal: true, vertical: false)
                }
                Divider()
                let cStations = s.codex.stations ?? []
                if cStations.isEmpty {
                    Text("暂未加入第三方中转站，可点击右上角「一键同步可用站点与模型」自动同步，或在下方「从签到栏一键直连或添加」中任选站点直接切换。")
                        .appFont(.callout).foregroundStyle(.secondary)
                } else {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(cStations.enumerated()), id: \.element) { idx, sn in
                            if idx > 0 { Divider() }
                            let info = stationMap[sn]
                            let isThisDirect = isDirectActive && s.codex.direct_station == sn
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 10) {
                                    Text(sn).appFont(.itemTitle).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                                    if let kt = info?.key_tail, !kt.isEmpty {
                                        Tag(text: "key …\(kt)", color: .secondary)
                                    }
                                    if isThisDirect {
                                        Tag(text: "当前纯中转直连中", color: .green)
                                    }
                                    Spacer(minLength: 12)
                                    HStack(spacing: 8) {
                                        if isThisDirect {
                                            Button("当前直连中") {}
                                                .disabled(true)
                                        } else {
                                            Button("直连切到此站") { store.run(["codex", "use", sn]) }
                                                .buttonStyle(.borderedProminent)
                                        }
                                        Button("查余额") { store.refreshBalances(station: sn) }
                                            .disabled(store.quotaLoading)
                                        Button(store.probeButtonLabel(for: sn, normal: "实测模型")) { store.toggleOrEnqueueProbe([sn]) }
                                            .disabled(store.activeProbeSites.contains(sn))
                                        Button("移除", role: .destructive) {
                                            store.run(["codex", "rm-station", sn], confirm: "从 Codex 路由与列表中移除 \(sn)？（仍保留在中转站管理中）")
                                        }
                                    }
                                    .fixedSize(horizontal: true, vertical: false)
                                }

                                HStack(spacing: 12) {
                                    Text(info?.url ?? "").appFont(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                    Spacer(minLength: 12)
                                    Text(formatBalance(info?.balance))
                                        .appFont(.callout).bold()
                                        .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                                        .foregroundStyle(info?.balance?.left != nil || info?.balance?.used != nil ? .primary : .secondary)
                                }

                                let okCdx = info?.available_codex ?? []
                                let bad = info?.unavailable_models ?? []
                                let fpMapCdx = info?.model_fingerprints ?? [:]
                                if !okCdx.isEmpty {
                                    let decorated = okCdx.map { m -> String in
                                        let fst = fpMapCdx[m]?.fast_mode?.status ?? ""
                                        if fst == "supported" { return "\(m)(⚡Fast)" }
                                        if fst == "likely" { return "\(m)(Fast疑似)" }
                                        if fst == "downgraded" { return "\(m)(无Fast)" }
                                        if fst == "unsupported" { return "\(m)(不支持Fast)" }
                                        return m
                                    }
                                    Text("✓ 实测可用 Codex 模型：\(decorated.joined(separator: "、"))").appFont(.note).bold().foregroundStyle(.green)
                                } else if info?.probed_at != nil {
                                    Text("⚠️ 最近实测无可用 Codex 模型").appFont(.note).foregroundStyle(.orange)
                                } else {
                                    Text("尚未实测常用模型，点击「实测模型」验证真实可用情况").appFont(.note).foregroundStyle(.secondary)
                                }
                                if !bad.isEmpty {
                                    Text("✗ 实测不可用：" + bad.map { "\($0.model)（\($0.reason)）" }.joined(separator: "、"))
                                        .appFont(.note).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
            } header: {
                Text("已加入 Codex 的第三方中转站（支持纯直连切换，不开分流）").appFont(.sectionTitle)
                Spacer(minLength: 12)
                HStack(spacing: 8) {
                    Button("一键同步可用站点与模型") { store.run(["codex", "sync-available"]) }
                        .buttonStyle(.borderedProminent)
                    Button(store.quotaLoading ? "查询中…" : "全部刷新余额") { store.refreshBalances() }
                        .disabled(store.quotaLoading)
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            // 4. Pick any station from 中转站管理与签到 to Direct-Switch or Add to Codex
            CardSection("从「中转站管理与签到」一键直连切换或添加到 Codex") {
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
                        .scaledMaxWidth(520)
                    }
                    Divider()

                    FieldRow(title: "目标模型（直连或分流使用）") {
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
                        .scaledMaxWidth(440)
                    }
                    Divider()

                    FieldRow(title: "分流同级负载均衡站点（仅追加分流路由时可选）") {
                        Picker("", selection: $shareStation) {
                            Text("无（单站一级）").tag("off")
                            ForEach(stationsWithKey.filter { $0.name != (selectedStation?.name ?? "") }) { st in
                                Text("与 \(st.name) 按会话共同分担").tag(st.name)
                            }
                        }
                        .labelsHidden()
                        .scaledMaxWidth(380)
                    }

                    if let st = selectedStation {
                        let okCdx = st.available_codex ?? []
                        let bad = st.unavailable_models ?? []
                        VStack(alignment: .leading, spacing: 4) {
                            if !okCdx.isEmpty {
                                Text("✓ \(st.name) 实测真实可用 Codex 模型：\(okCdx.joined(separator: "、"))")
                                    .appFont(.note).foregroundStyle(.green)
                            } else if st.probed_at != nil {
                                Text("⚠️ \(st.name) 最近实测没有可用的 Codex/GPT 模型，切换前请留意或重新检测。")
                                    .appFont(.note).foregroundStyle(.orange)
                            } else {
                                Text("提示：\(st.name) 尚未实测常用模型，可先点「实测该站模型」。")
                                    .appFont(.note).foregroundStyle(.secondary)
                            }
                            if !bad.isEmpty {
                                Text("✗ 该站不可用记录：" + bad.map { "\($0.model)(\($0.reason))" }.joined(separator: "、"))
                                    .appFont(.note).foregroundStyle(.secondary)
                            }
                        }
                        let chosenM = pickModel.isEmpty ? (selectedStationModels.first ?? "gpt-6.1-sol") : pickModel
                        let alreadyDirectHere = isDirectActive && s.codex.direct_station == st.name && s.codex.direct_model == chosenM
                        HStack(spacing: 10) {
                            Button(store.probeButtonLabel(for: st.name, normal: "实测该站模型")) { store.toggleOrEnqueueProbe([st.name]) }
                                .disabled(store.activeProbeSites.contains(st.name))
                            Spacer()
                            Button("仅加入列表") {
                                store.run(["codex", "add-station", st.name])
                            }
                            Button("追加到分流路由表") {
                                let names = (shareStation != "off" && shareStation != st.name) ? "\(st.name)+\(shareStation)" : st.name
                                store.run(["codex", "route-add", names, chosenM])
                            }
                            if alreadyDirectHere {
                                Button("当前已直连此站") {}
                                    .disabled(true)
                            } else {
                                Button("纯中转直连到此站（不开分流）") {
                                    store.run(["codex", "use", st.name, "--model", chosenM])
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }

            // 5. Optional Advanced Split Routing & Multi-Station Priority Failover
            CardSection {
                FieldRow(title: "开启 ccauth 多站分流与自动故障转移",
                         subtitle: "关闭时走上方「官方直连」或「纯第三方中转直连」；开启后由本地路由 (127.0.0.1:18766) 拆分主/子代理模型并按优先级自动切换候选站") {
                    Toggle("", isOn: Binding(
                        get: { s.codex.enabled },
                        set: { store.run(["codex", $0 ? "on" : "off"]) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
                Divider()

                let mOpts = s.codex.model_options ?? ["gpt-6.1-sol", "gpt-6-astra", "gemini-4-neon"]
                FieldRow(title: "分流主代理模型") {
                    Picker("", selection: Binding(
                        get: { s.codex.main ?? "gpt-6.1-sol" },
                        set: { store.run(["codex", "main", $0]) }
                    )) {
                        ForEach(pickerOptions(mOpts, current: s.codex.main, off: nil, hints: globalModelHints), id: \.0) {
                            Text($0.1).tag($0.0)
                        }
                    }
                    .labelsHidden()
                    .scaledMaxWidth(460)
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
                    .scaledMaxWidth(460)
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
                    .scaledMaxWidth(460)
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
                    .scaledMaxWidth(260)
                }

                Divider()
                HStack {
                    Text("分流优先级故障转移路由表").appFont(.subhead)
                    Spacer()
                    if !(s.codex.routes_ui ?? []).isEmpty {
                        Button("清空全部路由") {
                            store.run(["codex", "routes", "off"], confirm: "清空全部 Codex 自定义分流路由？")
                        }
                        .fixedSize()
                    }
                }
                let tiers = s.codex.routes_ui ?? []
                if tiers.isEmpty {
                    Text("当前未配置多站分流路由（开启分流时非 Gemini 请求将回退至上游 \(s.codex.upstream ?? "未记录")）。")
                        .appFont(.callout).foregroundStyle(.secondary)
                } else {
                    ForEach(Array(tiers.enumerated()), id: \.element.id) { idx, tier in
                        if idx > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) {
                                Tag(text: "第 \(tier.index + 1) 级")
                                Text(tier.model).appFont(.monoBody).bold()
                                Spacer()
                                HStack(spacing: 6) {
                                    Button("上移") { store.run(["codex", "route-move", "\(tier.index)", "up"]) }
                                        .disabled(tier.index == 0)
                                    Button("下移") { store.run(["codex", "route-move", "\(tier.index)", "down"]) }
                                        .disabled(tier.index + 1 >= tiers.count)
                                    Button("删除", role: .destructive) {
                                        store.run(["codex", "route-rm", "\(tier.index)"])
                                    }
                                }
                                .fixedSize(horizontal: true, vertical: false)
                            }
                            FlowRow(hSpacing: 8, vSpacing: 6) {
                                Text("候选站点：").appFont(.note).foregroundStyle(.secondary)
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
            } header: {
                Text("高级：多站分流与故障转移配置（可选开启）").appFont(.sectionTitle)
                Spacer()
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
                        .scaledMaxWidth(480)
                    }
                    if c.lead == "gemini" {
                        HStack(spacing: 10) {
                            Text(s.agy.active == "official"
                                 ? "✓ 当前第一栏反重力正在使用 Google 官方账号，新开 Antigravity 会话即以官方账号担任主决策模型。"
                                 : "当前第一栏反重力处于第三方中转（\(s.agy.active)），如需用官方账号担任主决策模型可点右侧切回。")
                                .appFont(.note)
                                .foregroundStyle(s.agy.active == "official" ? .green : .secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            if s.agy.active != "official" {
                                Button("切第一栏回官方 Google 账号") { store.run(["agy", "use", "official"]) }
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
                        .scaledMaxWidth(480)
                    }
                    if isOfficialActive {
                        Text("✓ 当前由反重力官方 Google 账号（\(c.provider_label ?? "official")）直接承担写作审读、Idea 构思与画图构图/微调，不消耗第三方中转站余额；即使第一栏切在第三方中转也能独立走官方通道。")
                            .appFont(.note).foregroundStyle(.green)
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
                        .scaledMaxWidth(460)
                    }
                    FieldRow(title: "写作备用回退链") {
                        Text((c.writers ?? []).dropFirst().joined(separator: " → ").isEmpty ? "自动回退同站其他可用 Gemini" :
                             (c.writers ?? []).dropFirst().joined(separator: " → "))
                            .appFont(.callout).foregroundStyle(.secondary)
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
                        .scaledMaxWidth(460)
                    }
                    Divider()

                    HStack {
                        Text("今日协作调用：\(c.calls_today ?? 0) 次").appFont(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Text("余额安全保留线：至少一个 Key 保留 $\(Int(c.reserve_usd ?? 30))").appFont(.callout).foregroundStyle(.secondary)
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
                        .scaledMaxWidth(460)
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
                        .scaledMaxWidth(460)
                    }
                    FieldRow(title: "执行代理备选") {
                        Text((c.executor_alt ?? []).isEmpty ? "自动匹配同系可用版本" : (c.executor_alt ?? []).joined(separator: "、"))
                            .appFont(.callout).foregroundStyle(.secondary)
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
                        .scaledMaxWidth(460)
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
                        .scaledMaxWidth(460)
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
                        .scaledMaxWidth(460)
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
                        .scaledMaxWidth(460)
                    }
                }
            } else {
                Text("当前 ccauth 版本不支持新版协作模式，请刷新或重装。").foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Tab 4: Scientific Writing Rules (写作规则：内置总则 + 禁用词红线 + 科研术语规范 + research-builder 提取)

struct WritingPreviewSheet: View {
    @Environment(\.uiScale) private var uiScale
    @Environment(\.dismiss) private var dismiss
    let previewText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("当前注入全局规则文件的完整提示词预览").appFont(.sheetTitle)
                Spacer()
                Button("复制全文") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(previewText, forType: .string)
                }
                .fixedSize()
                Button("关闭") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .fixedSize()
            }
            Text("该段落使用 <!-- ccauth writing: begin --> 独立包裹写入对应客户端的全局指令文件，关闭写作规则模块时自动剥离，绝不影响其他个人配置。")
                .appFont(.note).foregroundStyle(.secondary)
            ScrollView {
                Text(previewText)
                    .appFont(.monoBody)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        }
        .padding(22)
        .frame(width: round(780 * min(uiScale, 1.25)), height: round(560 * min(uiScale, 1.25)))
    }
}

struct WritingView: View {
    @EnvironmentObject var store: Store
    @Environment(\.uiScale) private var uiScale
    let s: AppState

    @State private var newBannedInput = ""
    @State private var bannedFilter = "all"
    @State private var bannedSearch = ""

    @State private var newBadTerm = ""
    @State private var newGoodTerm = ""
    @State private var newTermNote = ""

    @State private var newCustomRule = ""
    @State private var showPreview = false

    func checkManuscriptDialog() {
        let panel = NSOpenPanel()
        panel.title = "选择待检文稿（支持 .tex / .md / .txt / .docx / .pptx）"
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            store.run(["writing", "check"] + panel.urls.map(\.path))
        }
    }

    func toggleTarget(_ client: String, current: [String], on: Bool) {
        var next = current.filter { $0 != client }
        if on { next.append(client) }
        let arg = next.isEmpty ? "none" : next.joined(separator: ",")
        store.run(["writing", "targets", arg])
    }

    var body: some View {
        PageScroll {
            if let w = s.writing {
                // 1. Module Switch, Target Clients & research-builder Open-Source Sync
                CardSection("写作规则总控与 research-builder 开源联动",
                            footer: "开启后（默认开启），写作规则与词库将以独立锚点注入所选客户端的全局规则文件，并在协作模式调用写作审读时同步生效；关闭开关立即移除注入段落。") {
                    FieldRow(title: "启用写作规则与提示词自动注入（默认开启）",
                             subtitle: w.enabled ? "已生效：新开会话写论文、回复、技术文档与报告时自动执行下列硬纪律" : "已关闭：当前不向客户端注入写作约束") {
                        Toggle("", isOn: Binding(
                            get: { w.enabled },
                            set: { store.run(["writing", $0 ? "on" : "off"]) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                    Divider()

                    FieldRow(title: "提示词注入目标客户端") {
                        HStack(spacing: 16) {
                            Toggle("Claude (~/.claude/CLAUDE.md)", isOn: Binding(
                                get: { w.targets.contains("claude") },
                                set: { toggleTarget("claude", current: w.targets, on: $0) }
                            ))
                            .toggleStyle(.checkbox).fixedSize()

                            Toggle("反重力 (~/.gemini/config/GEMINI.md)", isOn: Binding(
                                get: { w.targets.contains("gemini") },
                                set: { toggleTarget("gemini", current: w.targets, on: $0) }
                            ))
                            .toggleStyle(.checkbox).fixedSize()

                            Toggle("Codex (~/.codex/AGENTS.md)", isOn: Binding(
                                get: { w.targets.contains("codex") },
                                set: { toggleTarget("codex", current: w.targets, on: $0) }
                            ))
                            .toggleStyle(.checkbox).fixedSize()
                        }
                    }
                    Divider()

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .center, spacing: 10) {
                            Image(systemName: "sparkles.rectangle.stack")
                                .foregroundStyle(Color.accentColor)
                            Text("开源科研写作体系 research-builder 联动")
                                .appFont(.subhead)
                            Tag(text: "推荐开源项目", color: .purple)
                            if let sat = w.rb_synced_at {
                                Tag(text: "上次提取 \(shortTime(sat))", color: .green)
                            }
                            Spacer()
                        }
                        Text("本模块的核心去 AI 腔红线与学术用词体系提炼自开源科研技能库 research-builder（涵盖数据质量与实证论文五阶段构建、32 条学术去 AI 腔模式、中英双语 LaTeX/Word/PPT 审计脚本，配套双语编辑器 BiWrite）。支持随时从 GitHub 仓库一键拉取最新词库：")
                            .appFont(.note)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        FlowRow(hSpacing: 10, vSpacing: 8) {
                            Button("从 research-builder 自动提取最新词库") {
                                store.run(["writing", "sync-rb"])
                            }
                            .buttonStyle(.borderedProminent)

                            Button("开源主页 github.com/qzkinhit/research-builder") {
                                if let u = URL(string: w.rb_url) { NSWorkspace.shared.open(u) }
                            }

                            if let bw = w.biwrite_url, let bu = URL(string: bw) {
                                Button("双语论文编辑器 BiWrite") {
                                    NSWorkspace.shared.open(bu)
                                }
                            }

                            Button("扫描文稿违禁词…") { checkManuscriptDialog() }
                            Button("预览注入提示词") { showPreview = true }
                        }
                    }
                }

                // 2. Hardcoded Core Writing Principles + Custom Prose Rules
                CardSection("核心写作总则（软件内置锁定底座）") {
                    ForEach(Array(w.principles.enumerated()), id: \.element.id) { idx, p in
                        if idx > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 8) {
                                Tag(text: "总则 \(idx + 1)", color: .blue)
                                Text(p.title).appFont(.subhead)
                                Tag(text: "内置写死", color: .secondary)
                            }
                            Text(p.detail)
                                .appFont(.callout)
                                .foregroundStyle(.primary.opacity(0.92))
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }

                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("自定义补充写作规则（可选，与上方三大内置总则一并注入）")
                            .appFont(.subhead)
                        ForEach(Array(w.custom_rules.enumerated()), id: \.offset) { rIdx, ruleTxt in
                            HStack(spacing: 10) {
                                Tag(text: "补充 \(rIdx + 1)", color: .orange)
                                Text(ruleTxt)
                                    .appFont(.callout)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                Button("删除", role: .destructive) {
                                    store.run(["writing", "rule", "rm", "\(rIdx + 1)"])
                                }
                                .fixedSize()
                            }
                        }
                        HStack(spacing: 8) {
                            TextField("输入自定义句子或章节规则，如：摘要控制在 200 词内，禁止战报式表述…", text: $newCustomRule)
                                .textFieldStyle(.roundedBorder)
                            Button("追加规则") {
                                let t = newCustomRule.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !t.isEmpty else { return }
                                store.run(["writing", "rule", "add", t])
                                newCustomRule = ""
                            }
                            .disabled(newCustomRule.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .fixedSize()
                        }
                    }
                }

                // 3. Scientific Banned Terms Library (Bilingual + Custom + CLI insertion)
                CardSection {
                    HStack(spacing: 8) {
                        TextField("添加自定义违禁词（支持中英文，多个词用逗号分隔，如：黑科技, silver bullet）", text: $newBannedInput)
                            .textFieldStyle(.roundedBorder)
                        Button("添加违禁词") {
                            let v = newBannedInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !v.isEmpty else { return }
                            store.run(["writing", "ban", "add", v])
                            newBannedInput = ""
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(newBannedInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .fixedSize()
                    }
                    Text("命令行亦可随时插入违禁词：ccauth writing ban add <违禁词1,违禁词2>")
                        .appFont(.note).foregroundStyle(.secondary)

                    FlowRow(hSpacing: 16, vSpacing: 6) {
                        HStack(spacing: 5) {
                            Circle().fill(Color.red).frame(width: 8, height: 8)
                            Text("红色：软件内置禁用词")
                        }
                        HStack(spacing: 5) {
                            Circle().fill(Color.blue).frame(width: 8, height: 8)
                            Text("蓝色：从 research-builder 提取的禁用词")
                        }
                        HStack(spacing: 5) {
                            Circle().fill(Color.purple).frame(width: 8, height: 8)
                            Text("紫色（×）：用户自定义禁用词")
                        }
                        Text("（点击任意词条可临时停用/重新启用，自定义词条点击即删除）")
                    }
                    .appFont(.note)
                    .foregroundStyle(.secondary)

                    Divider()

                    let filteredBanned = w.banned_items.filter { item in
                        let passTab: Bool = {
                            switch bannedFilter {
                            case "zh": return item.lang == "zh"
                            case "en": return item.lang == "en"
                            case "custom": return item.source != "builtin"
                            default: return true
                            }
                        }()
                        let q = bannedSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        let passSearch = q.isEmpty || item.term.lowercased().contains(q) || item.cat.lowercased().contains(q)
                        return passTab && passSearch
                    }

                    FlowRow(hSpacing: 8, vSpacing: 8) {
                        ForEach(filteredBanned) { item in
                            let chipColor: Color = {
                                switch item.source {
                                case "custom": return .purple
                                case "rb": return .blue
                                default: return .red
                                }
                            }()
                            Button {
                                if item.enabled {
                                    store.run(["writing", "ban", "rm", item.term])
                                } else {
                                    store.run(["writing", "ban", "enable", item.term])
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(item.term)
                                        .strikethrough(!item.enabled)
                                    if item.source == "custom" {
                                        Text("×").bold()
                                    }
                                }
                                .appFont(.tag)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4.5)
                                .foregroundStyle(item.enabled ? chipColor : Color.secondary)
                                .background(
                                    Capsule().fill(
                                        item.enabled ? chipColor.opacity(0.14) : Color.secondary.opacity(0.10)
                                    )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text("科研写作禁用词红线（生效 \(w.active_banned_count) 个）").appFont(.sectionTitle)
                    Spacer(minLength: 12)
                    HStack(spacing: 8) {
                        Picker("", selection: $bannedFilter) {
                            Text("全部").tag("all")
                            Text("中文").tag("zh")
                            Text("英文").tag("en")
                            Text("提取/自定义").tag("custom")
                        }
                        .pickerStyle(.segmented)
                        .fixedSize(horizontal: true, vertical: false)
                        TextField("搜索词条…", text: $bannedSearch)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: round(160 * uiScale))
                    }
                }

                // 4. Scientific Terminology Normalization Table
                CardSection {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            TextField("误用/不规范词（如：污染 / 拒绝约束）", text: $newBadTerm)
                                .textFieldStyle(.roundedBorder)
                            Text("→").bold().foregroundStyle(.secondary)
                            TextField("标准严谨术语（如：数据错误 / 否定约束 DC）", text: $newGoodTerm)
                                .textFieldStyle(.roundedBorder)
                        }
                        HStack(spacing: 8) {
                            TextField("适用语境说明（可空，如：泛指脏数据时统一称错误，仅对抗投毒称 data poisoning）", text: $newTermNote)
                                .textFieldStyle(.roundedBorder)
                            Button("保存术语规范") {
                                let b = newBadTerm.trimmingCharacters(in: .whitespacesAndNewlines)
                                let g = newGoodTerm.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !b.isEmpty, !g.isEmpty else { return }
                                var args = ["writing", "term", "add", b, g]
                                let n = newTermNote.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !n.isEmpty { args += ["--note", n] }
                                store.run(args)
                                newBadTerm = ""; newGoodTerm = ""; newTermNote = ""
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(newBadTerm.trimmingCharacters(in: .whitespaces).isEmpty ||
                                      newGoodTerm.trimmingCharacters(in: .whitespaces).isEmpty)
                            .fixedSize()
                        }
                        Text("命令行亦可随时插入术语规范：ccauth writing term add \"拒绝约束\" \"否定约束 (Denial Constraint, DC)\"")
                            .appFont(.note).foregroundStyle(.secondary)
                    }

                    Divider()

                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(w.term_items.enumerated()), id: \.element.id) { idx, item in
                            if idx > 0 { Divider() }
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 8) {
                                        Text("✗ " + item.bad)
                                            .appFont(.callout).bold()
                                            .foregroundStyle(item.enabled ? .red : .secondary)
                                            .strikethrough(!item.enabled)
                                        Text("→")
                                            .foregroundStyle(.secondary)
                                        Text("✓ " + item.good)
                                            .appFont(.callout).bold()
                                            .foregroundStyle(item.enabled ? .green : .secondary)
                                        if item.source == "custom" {
                                            Tag(text: "自定义", color: .purple)
                                        } else if item.source == "rb" {
                                            Tag(text: "research-builder", color: .blue)
                                        }
                                    }
                                    if !item.note.isEmpty {
                                        Text(item.note)
                                            .appFont(.note)
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                Spacer(minLength: 8)
                                if item.source == "custom" {
                                    Button("删除", role: .destructive) {
                                        store.run(["writing", "term", "rm", item.bad])
                                    }
                                    .fixedSize()
                                } else {
                                    Button(item.enabled ? "停用" : "启用") {
                                        store.run(["writing", "term", item.enabled ? "rm" : "enable", item.bad])
                                    }
                                    .fixedSize()
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } header: {
                    Text("科研术语规范对照表（生效 \(w.active_term_count) 条）").appFont(.sectionTitle)
                    Spacer()
                    Button("恢复默认词库") {
                        store.run(["writing", "reset"], confirm: "确定清空自定义增删并恢复默认写作词库与术语规范？")
                    }
                    .fixedSize()
                }
            } else {
                Text("正在加载写作规则模块…").foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showPreview) {
            WritingPreviewSheet(previewText: s.writing?.preview ?? "")
                .environment(\.uiScale, store.effectiveUIScale)
                .environment(\.font, .system(size: round(13.8 * store.effectiveUIScale)))
        }
    }
}

// MARK: - Tab 5: Unified Call Logs (调用日志：反重力 + Codex + 协作代理，绝不监控 Claude 官方)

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
    var service_tier: String?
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
    var modelText: String {
        let base = (asked == model || model == nil || (asked ?? "").isEmpty) ? (model ?? asked ?? "-") : "\(asked ?? "-") → \(model ?? "-")"
        if service_tier == "priority" || service_tier == "fast" {
            return "\(base) · ⚡Fast"
        }
        return base
    }
    var seconds: String { String(format: "%.1fs", Double(ms ?? 0) / 1000) }
    var tokens: String { in_tokens.map { "\($0) / \(out_tokens ?? 0)" } ?? "" }
}

struct CallLogView: View {
    @Environment(\.uiScale) private var uiScale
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
                .fixedSize(horizontal: true, vertical: false)
                .onChange(of: sourceFilter) { _, _ in Task { await load() } }

                Toggle("实时刷新", isOn: $live)
                    .toggleStyle(.switch)
                    .fixedSize(horizontal: true, vertical: false)

                Text("汇总反重力、Codex 与协作代理调用（严格排除 Claude 官方账号以防风控）")
                    .appFont(.note).foregroundStyle(.secondary).lineLimit(1)

                Spacer(minLength: 8)
                Text("\(rows.count) 条")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)
                Button("立即刷新") { Task { await load() } }
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(12)

            VSplitView {
                Table(rows, selection: $selection) {
                    TableColumn("时间") { Text($0.time).monospacedDigit() }
                        .width(min: round(72 * uiScale), ideal: round(82 * uiScale))
                    TableColumn("来源") { r in
                        Tag(text: r.sourceLabel,
                            color: r.source == "agy" ? .purple : (r.source == "codex" ? .blue : .orange))
                    }.width(min: round(82 * uiScale), ideal: round(96 * uiScale))
                    TableColumn("结果") { r in
                        Text(r.ok == true ? "成功" : "失败 \(r.status ?? 0)").foregroundStyle(r.ok == true ? .green : .red)
                    }.width(min: round(72 * uiScale), ideal: round(86 * uiScale))
                    TableColumn("去向") { Text($0.route ?? "-") }
                        .width(min: round(125 * uiScale), ideal: round(175 * uiScale))
                    TableColumn("模型（请求 → 实际）") { Text($0.modelText) }
                        .width(min: round(185 * uiScale), ideal: round(265 * uiScale))
                    TableColumn("耗时") { Text($0.seconds).monospacedDigit() }
                        .width(min: round(62 * uiScale), ideal: round(72 * uiScale))
                    TableColumn("Token 入/出") { Text($0.tokens).monospacedDigit() }
                        .width(min: round(105 * uiScale), ideal: round(122 * uiScale))
                    TableColumn("提问 / 任务") { Text(($0.user ?? "").replacingOccurrences(of: "\n", with: " ")).lineLimit(1) }
                }
                .frame(minHeight: 220)

                if let r = picked {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("来源：\(r.sourceLabel)  ｜  去向：\(r.route ?? "-")  ｜  时间：\(r.ts ?? "")  ｜  模型：\(r.modelText)")
                                .appFont(.note).bold().foregroundStyle(.secondary)
                            if let tries = r.tries, !tries.isEmpty {
                                Text("尝试过程：" + tries.map { "\($0.model)（\($0.code)）" }.joined(separator: " → "))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let t = r.ttfb_ms {
                                Text("首字耗时：\(String(format: "%.1f", Double(t) / 1000)) 秒，总耗时：\(r.seconds)")
                            }
                            if let u = r.user, !u.isEmpty {
                                Divider()
                                Text("提问 / 输入：").appFont(.note).bold().foregroundStyle(.secondary)
                                Text(u).fixedSize(horizontal: false, vertical: true)
                            }
                            if let p = r.reply, !p.isEmpty {
                                Divider()
                                Text("回复摘要：").appFont(.note).bold().foregroundStyle(.secondary)
                                Text(p).fixedSize(horizontal: false, vertical: true)
                            }
                            if let e = r.error, !e.isEmpty, r.ok != true {
                                Divider()
                                Text("错误详情：" + e)
                                    .foregroundStyle(.red)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .appFont(.callout)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                    }
                    .frame(minHeight: 160, idealHeight: 230)
                    .background(.bar)
                }
            }
            if !note.isEmpty { Text(note).appFont(.note).foregroundStyle(.secondary).padding(6) }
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

private struct StationSecretPayload: Decodable {
    var name: String?
    var url: String?
    var key: String?
    var username: String?
    var user_id: String?
    var password: String?
    var access_token: String?
}

private func openStationWebsite(_ raw: String) {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !s.isEmpty else { return }
    if !s.hasPrefix("http://") && !s.hasPrefix("https://") {
        s = "https://" + s
    }
    if let u = URL(string: s) {
        NSWorkspace.shared.open(u)
    }
}

struct StationEditSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.uiScale) private var uiScale
    @Environment(\.dismiss) private var dismiss
    let station: StationInfo

    @State private var url: String
    @State private var apiKey = ""
    @State private var keyLoaded = false
    @State private var showPlainKey = false
    @State private var copiedKey = false
    @State private var clearKey = false
    @State private var copiedURL = false
    @State private var checkinMode: String
    @State private var username: String
    @State private var copiedUser = false
    @State private var userId: String
    @State private var accessToken = ""
    @State private var tokenLoaded = false
    @State private var showPlainToken = false
    @State private var copiedToken = false
    @State private var password = ""
    @State private var passwordLoaded = false
    @State private var showPlainPassword = false
    @State private var copiedPassword = false
    @State private var clearPassword = false

    init(station: StationInfo) {
        self.station = station
        _url = State(initialValue: station.url ?? "")
        _checkinMode = State(initialValue: station.checkin_mode)
        _username = State(initialValue: station.username ?? "")
        _userId = State(initialValue: station.user_id ?? "")
    }

    private func flashCopy(_ text: String, flag: Binding<Bool>) {
        let val = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !val.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(val, forType: .string)
        flag.wrappedValue = true
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await MainActor.run { flag.wrappedValue = false }
        }
    }

    private func fetchSecrets() async -> StationSecretPayload? {
        let (code, text) = await Runner.exec(["station", "secret", station.name])
        guard code == 0, let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(StationSecretPayload.self, from: data)
    }

    func revealKey() {
        Task {
            if let sec = await fetchSecrets() {
                await MainActor.run {
                    apiKey = sec.key ?? ""
                    keyLoaded = true
                    showPlainKey = true
                }
                return
            }
            let (code, text) = await Runner.exec(["station", "key", station.name])
            await MainActor.run {
                if code == 0 {
                    apiKey = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    keyLoaded = true
                    showPlainKey = true
                }
            }
        }
    }

    func copyKey() {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            flashCopy(trimmed, flag: $copiedKey)
            return
        }
        guard station.has_key else { return }
        Task {
            if let sec = await fetchSecrets(), let k = sec.key, !k.isEmpty {
                await MainActor.run {
                    apiKey = k
                    keyLoaded = true
                    flashCopy(k, flag: $copiedKey)
                }
                return
            }
            let (code, text) = await Runner.exec(["station", "key", station.name])
            await MainActor.run {
                if code == 0 {
                    let k = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    apiKey = k
                    keyLoaded = true
                    flashCopy(k, flag: $copiedKey)
                }
            }
        }
    }

    func revealPassword() {
        Task {
            guard let sec = await fetchSecrets() else { return }
            await MainActor.run {
                password = sec.password ?? ""
                passwordLoaded = true
                showPlainPassword = true
            }
        }
    }

    func copyPassword() {
        if !password.isEmpty {
            flashCopy(password, flag: $copiedPassword)
            return
        }
        guard station.has_password == true else { return }
        Task {
            guard let sec = await fetchSecrets(), let pw = sec.password, !pw.isEmpty else { return }
            await MainActor.run {
                password = pw
                passwordLoaded = true
                flashCopy(pw, flag: $copiedPassword)
            }
        }
    }

    func revealToken() {
        Task {
            guard let sec = await fetchSecrets() else { return }
            await MainActor.run {
                accessToken = sec.access_token ?? ""
                tokenLoaded = true
                showPlainToken = true
            }
        }
    }

    func copyToken() {
        let trimmed = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            flashCopy(trimmed, flag: $copiedToken)
            return
        }
        guard station.has_token == true else { return }
        Task {
            guard let sec = await fetchSecrets(), let tok = sec.access_token, !tok.isEmpty else { return }
            await MainActor.run {
                accessToken = tok
                tokenLoaded = true
                flashCopy(tok, flag: $copiedToken)
            }
        }
    }

    @ViewBuilder
    private func monoPreviewBox(_ text: String) -> some View {
        ScrollView(.horizontal, showsIndicators: true) {
            Text(text)
                .appFont(.monoBody)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .textSelection(.enabled)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
        }
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text("站点凭据与配置：\(station.name)").appFont(.sheetTitle)
                Spacer()
                if station.has_password == true { Tag(text: "已存密码", color: .blue) }
                if station.has_key { Tag(text: "当前 key …\(station.key_tail)", color: .green) }
                else { Tag(text: "未配置 Key", color: .orange) }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // 1. Official Website URL with one-click Open & Copy
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text("中转站官网").appFont(.body).bold().fixedSize()
                            Spacer()
                            Button(copiedURL ? "已复制" : "复制网址") {
                                flashCopy(url, flag: $copiedURL)
                            }
                            .disabled(url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .fixedSize(horizontal: true, vertical: false)
                            Button("打开官网") {
                                openStationWebsite(url)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        TextField("https://example.com", text: $url)
                            .textFieldStyle(.roundedBorder)
                            .appFont(.monoBody)
                            .frame(maxWidth: .infinity)
                    }

                    Divider()
                    // 2. Quick-login Account & Password (available for all stations, with reveal + copy)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text("登录账号 / 邮箱").appFont(.body).bold().fixedSize()
                            Spacer()
                            Button(copiedUser ? "已复制" : "复制账号") {
                                flashCopy(username, flag: $copiedUser)
                            }
                            .disabled(username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        TextField("网站登录用户名或邮箱（可留空）", text: $username)
                            .textFieldStyle(.roundedBorder)
                            .appFont(.monoBody)
                            .frame(maxWidth: .infinity)

                        HStack(spacing: 8) {
                            Text("登录密码").appFont(.body).bold().fixedSize()
                            Spacer()
                            Button(showPlainPassword ? "隐藏明文" : (passwordLoaded ? "显示明文" : "读取当前密码")) {
                                if !passwordLoaded && station.has_password == true {
                                    revealPassword()
                                } else {
                                    showPlainPassword.toggle()
                                }
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            Button(copiedPassword ? "已复制" : "复制密码") {
                                copyPassword()
                            }
                            .disabled(password.isEmpty && station.has_password != true)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        .padding(.top, 2)

                        if showPlainPassword {
                            TextField(station.has_password == true ? "留空保持原密码不变，或点右上角读取" : "输入网站或签到登录密码（可留空）",
                                      text: $password)
                                .textFieldStyle(.roundedBorder)
                                .appFont(.monoBody)
                                .frame(maxWidth: .infinity)
                        } else {
                            SecureField(station.has_password == true ? "留空保持原密码不变，或点右上角读取" : "输入网站或签到登录密码（可留空）",
                                        text: $password)
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: .infinity)
                        }
                        if showPlainPassword && !password.isEmpty {
                            monoPreviewBox(password)
                        }
                        if station.has_password == true {
                            Toggle("清空已保存的登录密码", isOn: $clearPassword).appFont(.note)
                        }
                    }

                    Divider()
                    // 3. API Key with reveal + copy + single-line horizontal preview
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text("API Key").appFont(.body).bold().fixedSize()
                            Spacer()
                            Button(showPlainKey ? "隐藏明文" : (keyLoaded ? "显示明文" : "读取当前 Key")) {
                                if !keyLoaded && station.has_key {
                                    revealKey()
                                } else {
                                    showPlainKey.toggle()
                                }
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            Button(copiedKey ? "已复制" : "复制 Key") {
                                copyKey()
                            }
                            .disabled(apiKey.isEmpty && !station.has_key)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        if showPlainKey {
                            TextField(station.has_key ? "留空保持原 Key 不变，或点右上角读取" : "sk-...", text: $apiKey)
                                .textFieldStyle(.roundedBorder)
                                .appFont(.monoBody)
                                .frame(maxWidth: .infinity)
                        } else {
                            SecureField(station.has_key ? "留空保持原 Key 不变，或点右上角读取" : "sk-...", text: $apiKey)
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: .infinity)
                        }
                        if showPlainKey && !apiKey.isEmpty {
                            monoPreviewBox(apiKey)
                        }
                        if station.has_key {
                            Toggle("清空已保存的 API Key", isOn: $clearKey).appFont(.note)
                        }
                    }

                    Divider()
                    // 4. Check-in Mode & Optional Session Fields
                    FieldRow(title: "每日签到方式") {
                        Picker("", selection: $checkinMode) {
                            Text("仅 API Key（不参与签到，如 Sub2API 公益站 Key）").tag("none")
                            Text("NewAPI 站内按钮签到（如 wududu）").tag("newapi")
                            Text("老版登录即签到（如 AgentRouter）").tag("login")
                            Text("无头浏览器过盾签到（如 AnyRouter）").tag("browser")
                            Text("Sub2API 邮箱密码签到").tag("sub2api")
                        }
                        .labelsHidden()
                        .scaledMaxWidth(400)
                    }

                    if checkinMode != "none" {
                        if checkinMode == "login" || checkinMode == "browser" || checkinMode == "newapi" {
                            FieldRow(title: "用户 ID（可空）") {
                                TextField("自动获取", text: $userId)
                                    .textFieldStyle(.roundedBorder)
                                    .scaledMaxWidth(360)
                            }
                        }
                        if checkinMode == "login" || checkinMode == "browser" {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    Text("系统访问令牌（可空）").appFont(.body).fixedSize()
                                    Spacer()
                                    if station.has_token == true {
                                        Button(showPlainToken ? "隐藏令牌" : (tokenLoaded ? "显示令牌" : "读取令牌")) {
                                            if !tokenLoaded {
                                                revealToken()
                                            } else {
                                                showPlainToken.toggle()
                                            }
                                        }
                                        .fixedSize(horizontal: true, vertical: false)
                                        Button(copiedToken ? "已复制" : "复制令牌") {
                                            copyToken()
                                        }
                                        .fixedSize(horizontal: true, vertical: false)
                                    }
                                }
                                if showPlainToken {
                                    TextField("留空保持已保存令牌", text: $accessToken)
                                        .textFieldStyle(.roundedBorder)
                                        .appFont(.monoBody)
                                        .frame(maxWidth: .infinity)
                                } else {
                                    SecureField("留空保持已保存令牌", text: $accessToken)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(maxWidth: .infinity)
                                }
                            }
                        }
                        if checkinMode == "browser" {
                            HStack(spacing: 12) {
                                Text("若是 LinuxDO 第三方授权登录，可点击右侧弹出独立 Chrome 登录一次自动保存会话：")
                                    .appFont(.note).foregroundStyle(.secondary)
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
                    if clearPassword {
                        args.append("--clear-password")
                    }
                    let pwInput = (!clearPassword && !password.isEmpty) ? password : nil
                    dismiss()
                    store.run(args, input: pwInput)
                }
                .buttonStyle(.borderedProminent)
                .disabled(url.trimmingCharacters(in: .whitespaces).isEmpty)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(22)
        .frame(width: round(700 * min(uiScale, 1.25)), height: round(640 * min(uiScale, 1.25)))
    }
}

private func fpStatusColor(_ status: String?) -> Color {
    switch status ?? "" {
    case "match": return .green
    case "close_sibling", "scored_unmapped": return .teal
    case "warn_mismatch", "nerf_warn", "family", "close": return .orange
    case "tier_downgrade", "cross_vendor_sub", "not_model": return .red
    default: return .secondary
    }
}

private func fastModeColor(_ status: String?) -> Color {
    switch status ?? "" {
    case "supported": return .mint
    case "likely": return .teal
    case "downgraded": return .orange
    case "unsupported": return .red
    default: return .secondary
    }
}

private func fastModeCompact(_ fm: ProbeFastMode) -> String {
    switch fm.status ?? "" {
    case "supported":
        if let cr = fm.cost_ratio {
            return String(format: "⚡Fast %.1fx", cr)
        }
        return "⚡Fast"
    case "likely": return "Fast疑似"
    case "downgraded": return "无Fast"
    case "unsupported": return "不支持Fast"
    default: return fm.label ?? ""
    }
}

private func fpCompactBadge(_ fp: ProbeFingerprint) -> String {
    let lbl = fp.label ?? ""
    guard !lbl.isEmpty else { return "" }
    let st = fp.status ?? ""
    if st == "insufficient" || st == "no_bank" {
        return "\(lbl)(\(fp.parsed_numbers ?? 0)数)"
    }
    var parts: [String] = [lbl]
    if let p = fp.top1_prob {
        parts.append(String(format: "%.1f%%", p * 100))
    } else if let rk = fp.claim_rank, st == "match" {
        parts.append("#\(rk)")
    } else if let t1 = fp.top1_display, !t1.isEmpty, st != "match" {
        parts.append("Top1:\(t1)")
    }
    if let nl = fp.nerf_label, !nl.isEmpty {
        parts.append(nl)
    }
    return parts.joined(separator: " ")
}

private func fpHoverDetails(_ fp: ProbeFingerprint) -> String {
    var lines: [String] = []
    if let s = fp.summary, !s.isEmpty { lines.append(s) }
    if let fm = fp.fast_mode {
        let flbl = fm.label ?? ""
        let fsum = fm.summary ?? ""
        if !fsum.isEmpty {
            lines.append("Codex Fast：\(flbl)，\(fsum)")
        } else if !flbl.isEmpty {
            lines.append("Codex Fast：\(flbl)")
        }
    }
    if let top3 = fp.top3, !top3.isEmpty {
        let rankStr = top3.map { c -> String in
            let rk = c.rank ?? 0
            let name = c.display_name ?? c.model ?? "?"
            let fam = c.family ?? ""
            if let p = c.prob {
                return String(format: "#%d %@ (%@) %.1f%% z=%.2f", rk, name, fam, p * 100, c.score ?? 0)
            }
            return String(format: "#%d %@ (%@) z=%.2f", rk, name, fam, c.score ?? 0)
        }.joined(separator: "\n")
        lines.append("Top 3 候选：\n" + rankStr)
    }
    var meta: [String] = []
    if let n = fp.parsed_numbers, n > 0 { meta.append("有效整数 \(n)") }
    if let smp = fp.samples, smp > 0 { meta.append("样本 \(smp)/\(fp.submitted ?? smp)") }
    if let rm = fp.response_model, !rm.isEmpty { meta.append("回传 \(rm)") }
    if let ot = fp.out_tokens, ot > 0 { meta.append("输出 \(ot) tok") }
    if let tt = fp.think_tokens { meta.append("思考 \(tt) tok") }
    if let tps = fp.decode_tps, tps > 0 { meta.append(String(format: "%.1f t/s", tps)) }
    if let sig = fp.sig_kind, !sig.isEmpty { meta.append("签名 \(sig)") }
    if !meta.isEmpty { lines.append(meta.joined(separator: " · ")) }
    if let seq = fp.sequence, let ac = seq.autocorrelation, let ss = seq.small_step_share {
        lines.append(String(format: "序列特征：自相关 %.3f · 近邻步 %.1f%%", ac, ss * 100))
    }
    return lines.joined(separator: "\n")
}

struct ProbeResults: View {
    @Environment(\.uiScale) private var uiScale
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
        let wSite = round(130 * uiScale)
        let wModel = round(185 * uiScale)
        let wOk = round(78 * uiScale)
        let wEp = round(84 * uiScale)
        let wMs = round(74 * uiScale)
        let wAt = round(128 * uiScale)
        if !rows.isEmpty {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Text("站点").frame(width: wSite, alignment: .leading)
                    Text("实测模型").frame(width: wModel, alignment: .leading)
                    Text("真实可用").frame(width: wOk, alignment: .leading)
                    Text("接口").frame(width: wEp, alignment: .leading)
                    Text("耗时").frame(width: wMs, alignment: .trailing)
                    Text("指纹研判 / 降智与原因").frame(maxWidth: .infinity, alignment: .leading)
                    Text("检测时间").frame(width: wAt, alignment: .trailing)
                }
                .appFont(.note).bold().foregroundStyle(.secondary)
                .padding(.bottom, 8)

                ForEach(Array(rows.enumerated()), id: \.element.id) { idx, r in
                    Divider()
                    HStack(alignment: .top, spacing: 10) {
                        Text(r.site)
                            .appFont(.callout).bold()
                            .frame(width: wSite, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(r.model ?? "（模型列表）")
                            .appFont(.monoBody)
                            .frame(width: wModel, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                        Group {
                            switch r.available {
                            case true: Text("✓ 可用").bold().foregroundStyle(.green)
                            case false: Text("✗ 不可用").foregroundStyle(.red)
                            default: Text("未检测").foregroundStyle(.secondary)
                            }
                        }
                        .appFont(.callout)
                        .frame(width: wOk, alignment: .leading)

                        let ep = r.endpoint ?? "-"
                        Text(ep.hasPrefix("/v1beta/") ? "Gemini原生" : (ep == "/v1/responses" ? "Responses" : (ep == "/v1/chat/completions" ? "Chat" : ep)))
                            .appFont(.note).foregroundStyle(.secondary)
                            .frame(width: wEp, alignment: .leading)

                        Text(r.elapsed_ms.map { "\($0) ms" } ?? "—")
                            .appFont(.callout).monospacedDigit()
                            .frame(width: wMs, alignment: .trailing)

                        VStack(alignment: .leading, spacing: 3) {
                            if let fp = r.fingerprint, r.available == true {
                                FlowRow(hSpacing: 6, vSpacing: 4) {
                                    Tag(text: fpCompactBadge(fp), color: fpStatusColor(fp.status))
                                    if let fm = fp.fast_mode, !fastModeCompact(fm).isEmpty {
                                        Tag(text: fastModeCompact(fm), color: fastModeColor(fm.status))
                                    }
                                    if let t1 = fp.top1_display, !t1.isEmpty {
                                        let scoreTxt: String = {
                                            if let p = fp.top1_prob {
                                                return String(format: "Top1: %@ (%.1f%%, z=%.2f)", t1, p * 100, fp.top1_score ?? 0)
                                            }
                                            if let z = fp.top1_score {
                                                return String(format: "Top1: %@ (z=%.2f)", t1, z)
                                            }
                                            return "Top1: \(t1)"
                                        }()
                                        Text(scoreTxt).appFont(.note).foregroundStyle(.secondary)
                                    }
                                    if let tps = fp.decode_tps, tps > 0 {
                                        Text(String(format: "%.0f t/s", tps)).appFont(.note).foregroundStyle(.secondary)
                                    }
                                    if let tt = fp.think_tokens, tt > 0 {
                                        Text("思考 \(tt) tok").appFont(.note).foregroundStyle(.secondary)
                                    }
                                }
                                if let sum = fp.summary, !sum.isEmpty {
                                    Text(sum)
                                        .appFont(.note)
                                        .foregroundStyle(fpStatusColor(fp.status) == .red || fpStatusColor(fp.status) == .orange ? fpStatusColor(fp.status) : .secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .textSelection(.enabled)
                                }
                                if let fm = fp.fast_mode, let fsum = fm.summary, !fsum.isEmpty {
                                    Text("Fast：\(fsum)")
                                        .appFont(.note)
                                        .foregroundStyle(fm.status == "supported" ? .mint : .secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .textSelection(.enabled)
                                }
                            } else {
                                Text(r.reason.isEmpty ? "—" : r.reason)
                                    .appFont(.callout)
                                    .foregroundStyle(r.reason.isEmpty ? .secondary : .primary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(r.fingerprint.map(fpHoverDetails) ?? r.reason)

                        Text(shortTime(r.checked_at))
                            .appFont(.note).foregroundStyle(.secondary).monospacedDigit()
                            .frame(width: wAt, alignment: .trailing)
                    }
                    .padding(.vertical, 7)
                    .background(idx.isMultiple(of: 2) ? Color.clear : Color.primary.opacity(0.025))
                }
            }
        } else {
            Text(probe?.checked_at == nil ? "还没有实测记录，点击上方「全部实测常用模型」或单站「测模型」开始。" : "当前筛选条件下没有记录。")
                .foregroundStyle(.secondary)
        }
    }
}

struct RedeemCodeSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.uiScale) private var uiScale
    @Environment(\.dismiss) private var dismiss
    let stations: [StationInfo]
    @State var selectedStation: String

    @State private var rawText = ""
    @State private var running = false
    @State private var resultText = ""
    @State private var resultOK: Bool? = nil

    init(stations: [StationInfo], initialStation: String = "") {
        self.stations = stations
        _selectedStation = State(initialValue: initialStation)
    }

    private func buildArgs(dryRun: Bool) -> [String] {
        var args = ["station", "redeem", "--stdin"]
        if !selectedStation.isEmpty {
            args += ["--station", selectedStation]
        }
        if dryRun {
            args.append("--dry-run")
        }
        return args
    }

    private func runRedeem(dryRun: Bool) {
        let payload = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !payload.isEmpty else { return }
        running = true
        resultText = ""
        resultOK = nil
        Task {
            let (code, text) = await Runner.exec(buildArgs(dryRun: dryRun), input: payload)
            if !dryRun {
                await store.refresh()
            }
            await MainActor.run {
                running = false
                resultOK = (code == 0)
                resultText = text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text("兑换码自动识别与兑换").appFont(.sheetTitle)
                Spacer()
                Button("从剪贴板粘贴") {
                    if let s = NSPasteboard.general.string(forType: .string) {
                        rawText = s
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            Text("直接粘贴 Telegram 等机器人发来的完整签到/邀请消息，支持一次粘贴多条兑换码，自动提取兑换码与目标站点并调用官网接口完成兑换与余额刷新。")
                .appFont(.note)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            FieldRow(title: "目标站点") {
                Picker("", selection: $selectedStation) {
                    Text("自动识别（按消息域名或站点名匹配）").tag("")
                    ForEach(stations) { st in
                        let cred = (st.has_password == true || st.has_token == true) ? "" : "（未存登录凭据）"
                        Text("\(st.name)\(cred)").tag(st.name)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: round(360 * uiScale))
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $rawText)
                    .appFont(.monoBody)
                    .frame(minHeight: round(130 * uiScale), maxHeight: round(220 * uiScale))
                    .padding(4)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(nsColor: .textBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                    )
                if rawText.isEmpty {
                    Text("例如：\n签到成功！+100 积分（连续 1 天）你的 100 积分兑换码：a1b2c3d4e5f6登录 keyruo.com → 打开「兑换」页输入…")
                        .appFont(.note)
                        .foregroundStyle(.tertiary)
                        .padding(10)
                        .allowsHitTesting(false)
                }
            }

            if !resultText.isEmpty {
                ScrollView {
                    Text(resultText)
                        .appFont(.monoBody)
                        .foregroundStyle(resultOK == true ? Color.primary : Color.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(10)
                }
                .frame(maxHeight: round(130 * uiScale))
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill((resultOK == true ? Color.green : Color.red).opacity(0.08))
                )
            }

            HStack(spacing: 10) {
                if running {
                    ProgressView().controlSize(.small)
                    Text("处理中…").appFont(.note).foregroundStyle(.secondary)
                }
                Spacer()
                Button("识别预览") { runRedeem(dryRun: true) }
                    .disabled(running || rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .fixedSize(horizontal: true, vertical: false)
                Button("关闭") { dismiss() }
                    .fixedSize(horizontal: true, vertical: false)
                Button("立即自动兑换") { runRedeem(dryRun: false) }
                    .buttonStyle(.borderedProminent)
                    .disabled(running || rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(20)
        .frame(width: round(580 * uiScale))
    }
}

struct StationsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.uiScale) private var uiScale
    let s: AppState

    @State private var editingStation: StationInfo?
    @State private var showRedeemSheet = false
    @State private var redeemDefaultStation = ""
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

    @ViewBuilder
    private var newStationCredentialsSection: some View {
        let isKeyOnly = (newMode == "none")
        let userTitle = isKeyOnly ? "网站登录账号/邮箱（可选，供自动兑换码）" : "用户名或邮箱"
        let userHint = isKeyOnly ? "留空仅用 Key 查余额，填写后支持自动兑换码" : ""
        let pwTitle = isKeyOnly ? "网站登录密码（可选，供自动兑换码）" : "签到登录密码"
        let pwHint = isKeyOnly ? "用于机器人兑换码自动兑换，可留空" : "浏览器弹窗登录模式可留空"
        Divider()
        FieldRow(title: userTitle) {
            TextField(userHint, text: $newUser)
                .textFieldStyle(.roundedBorder)
                .scaledMaxWidth(440)
        }
        if newMode == "login" || newMode == "browser" || newMode == "newapi" {
            FieldRow(title: "用户 ID（可空）") {
                TextField("", text: $newUID)
                    .textFieldStyle(.roundedBorder)
                    .scaledMaxWidth(440)
            }
        }
        if newMode == "login" || newMode == "browser" {
            FieldRow(title: "系统访问令牌（可空）") {
                TextField("", text: $newToken)
                    .textFieldStyle(.roundedBorder)
                    .scaledMaxWidth(440)
            }
        }
        FieldRow(title: pwTitle) {
            SecureField(pwHint, text: $newPassword)
                .textFieldStyle(.roundedBorder)
                .scaledMaxWidth(440)
        }
    }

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
                    VStack(alignment: .leading, spacing: 4) {
                        Text("采用开源 lm-detector 300 整数盲测请求，测活的同时识别 83 模型真身指纹、换壳、降档与降智信号（防封号建议每天测 1～2 次）")
                            .appFont(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 12) {
                            Toggle("3 题校准盲测（解锁 Softmax 百分比置信度，默认 1 题快速盲测）", isOn: $store.probeCalibrate)
                                .toggleStyle(.checkbox)
                                .appFont(.note)
                            Button("更新指纹库") { store.run(["probe", "--update-bank"]) }
                                .controlSize(.small)
                                .disabled(store.busy)
                        }
                    }
                    Spacer(minLength: 12)
                    if store.probing { ProgressView().controlSize(.small) }
                    HStack(spacing: 8) {
                        Button(store.probing ? "加入全站队列" : "全部实测常用模型") { store.toggleOrEnqueueProbe() }
                        Button(store.quotaLoading ? "查询中…" : "全部查余额") { store.refreshBalances() }
                            .disabled(store.quotaLoading)
                        Button("兑换码兑换") {
                            redeemDefaultStation = ""
                            showRedeemSheet = true
                        }
                        .disabled(store.busy)
                        Button("全部立即签到") { store.run(["agy", "checkin"]) }
                            .buttonStyle(.borderedProminent)
                            .disabled(store.busy)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }

                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("常用模型匹配族（先查各站 /v1/models 可用列表，再对匹配到的模型如 neon/neon1/carbon/sol/astra 发真实请求验证）")
                        .appFont(.note).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .top, spacing: 8) {
                        TextField("gpt-6.1-sol, gpt-6.2-sol, gpt-6-astra, gpt-6.2-astra, gemini-4-neon, gemini-4-carbon",
                                  text: $targetModelsInput, axis: .vertical)
                            .lineLimit(2...5)
                            .textFieldStyle(.roundedBorder)
                            .appFont(.monoBody)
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
                FlowRow(hSpacing: 8, vSpacing: 8) {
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
                    Button("实测已选站点 (\(selectedStations.count))") {
                        let ordered = stations.map(\.name).filter { selectedStations.contains($0) }
                        store.toggleOrEnqueueProbe(ordered)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selectedStations.isEmpty)

                    if !store.activeProbeSites.isEmpty {
                        Tag(text: "正在实测：\(store.activeProbeSites.sorted().joined(separator: "、"))", color: .green)
                    }
                    if !store.queuedProbeSites.isEmpty {
                        Tag(text: "排队中(\(store.queuedProbeSites.count))：\(store.queuedProbeSites.joined(separator: "、"))", color: .blue)
                    }
                }
                Divider()

                if stations.isEmpty {
                    Text("还没有配置任何中转站，请在下方新增。").foregroundStyle(.secondary)
                }
                let maxDaily = s.probe?.daily_max ?? 2
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(stations.enumerated()), id: \.element.id) { idx, st in
                    if idx > 0 { Divider() }
                    let r = s.checkin.records[st.name]
                    let todayCnt = st.today_probes ?? 0
                    VStack(alignment: .leading, spacing: 8) {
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
                                .appFont(.itemTitle)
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
                                        .disabled(store.busy)
                                }
                                if st.has_password == true || st.has_token == true {
                                    Button("兑换码") {
                                        redeemDefaultStation = st.name
                                        showRedeemSheet = true
                                    }
                                    .disabled(store.busy)
                                    .help("识别并自动兑换 \(st.name) 的兑换码")
                                }
                                Button("查余额") { store.refreshBalances(station: st.name) }
                                    .disabled(store.quotaLoading)
                                Button(store.probeButtonLabel(for: st.name)) { store.toggleOrEnqueueProbe([st.name]) }
                                    .disabled(!st.has_key || store.activeProbeSites.contains(st.name))
                                Button("账号/Key") { editingStation = st }
                                    .help("查看或复制官网地址、登录账号、登录密码与 API Key")
                                Button("删除", role: .destructive) {
                                    store.run(["station", "rm", st.name], confirm: "确定删除中转站 \(st.name) 及其保存的配置？")
                                }
                            }
                            .fixedSize(horizontal: true, vertical: false)
                        }

                        // Line 2: Clickable Website URL + Check-in Mode + Username/Password Badge + Membership Badges
                        HStack(spacing: 8) {
                            if let siteUrl = st.url, !siteUrl.isEmpty {
                                Button {
                                    openStationWebsite(siteUrl)
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "safari")
                                        Text(siteUrl)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                }
                                .buttonStyle(.link)
                                .appFont(.callout)
                                .help("点击在浏览器打开官网：\(siteUrl)")
                            }
                            Tag(text: checkinModeLabel(st.checkin_mode), color: .secondary)
                            if let u = st.username, !u.isEmpty {
                                Text("账号：\(u)")
                                    .appFont(.note)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .textSelection(.enabled)
                            }
                            if st.has_password == true {
                                Tag(text: "已存密码", color: .blue)
                            }
                            Spacer(minLength: 8)
                            if st.in_agy { Tag(text: "已入反重力", color: .purple) }
                            if st.in_codex { Tag(text: "已入Codex", color: .blue) }
                        }

                        // Line 3: Balance + Check-in Status + Probe Timestamp
                        HStack(spacing: 16) {
                            Text(formatBalance(st.balance))
                                .appFont(.callout).bold()
                                .foregroundStyle(st.balance?.left != nil || st.balance?.used != nil ? .primary : .secondary)

                            if st.checkin_mode != "none" {
                                HStack(spacing: 4) {
                                    Text("签到：").appFont(.note).foregroundStyle(.secondary)
                                    if r?.status == "error" {
                                        Text("失败（\((r?.error ?? "").prefix(42))）").appFont(.note).foregroundStyle(.red)
                                            .help(r?.error ?? "")
                                    } else if r?.status == "wait" {
                                        Text("暂无可领").appFont(.note).foregroundStyle(.orange)
                                    } else if r?.date == today {
                                        let gain = r?.awarded.map { String(format: " +$%.2f", $0) } ?? ""
                                        Text("今日已签\(gain)").appFont(.note).foregroundStyle(.green)
                                    } else {
                                        Text("今日未签（上次 \(shortTime(r?.at))）").appFont(.note).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            Spacer()
                            if let pat = st.probed_at {
                                Text("实测于 \(shortTime(pat))")
                                    .appFont(.note).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }

                        // Line 4: Real probed model availability + fingerprint / nerf summary
                        let avail = st.available_models ?? []
                        let unavail = st.unavailable_models ?? []
                        let fpMap = st.model_fingerprints ?? [:]
                        if !avail.isEmpty || !unavail.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                if !avail.isEmpty {
                                    FlowRow(hSpacing: 6, vSpacing: 4) {
                                        Text("✓ 实测可用：")
                                            .appFont(.note).bold().foregroundStyle(.green)
                                        ForEach(avail, id: \.self) { m in
                                            if let fp = fpMap[m], let badge = Optional(fpCompactBadge(fp)), !badge.isEmpty {
                                                let fmTail: String = {
                                                    if let fm = fp.fast_mode, !fastModeCompact(fm).isEmpty {
                                                        return " · \(fastModeCompact(fm))"
                                                    }
                                                    return ""
                                                }()
                                                Tag(text: "\(m) · \(badge)\(fmTail)", color: fpStatusColor(fp.status))
                                                    .help(fpHoverDetails(fp))
                                            } else {
                                                Tag(text: m, color: .green)
                                            }
                                        }
                                    }
                                } else {
                                    Text("✗ 本次实测无可用常用模型")
                                        .appFont(.note).foregroundStyle(.orange)
                                }
                                if !unavail.isEmpty {
                                    Text("不可用：" + unavail.map { "\($0.model)（\($0.reason)）" }.joined(separator: "，"))
                                        .appFont(.note).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .textSelection(.enabled)
                                }
                            }
                        } else if !st.has_key {
                            Text("提示：该签到账号尚未关联 API Key，点击「账号/Key」补充后即可实测常用模型并在反重力/Codex 中使用。")
                                .appFont(.note).foregroundStyle(.orange)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 4)
                    }
                }
            } header: {
                Text("中转站与账号列表（一账号对应一 Key，支持勾选多站批量测模型或排队单测）").appFont(.sectionTitle)
                Spacer()
            }

            // 3. Detailed Probe Results List (full height inside outer PageScroll — zero nested scroll trap or clipping!)
            CardSection {
                ProbeResults(probe: s.probe, filterSite: probeSiteFilter, onlyAvailable: probeOnlyAvailable)
            } header: {
                Text("常用模型真实请求检测明细").appFont(.sectionTitle)
                Spacer()
                HStack(spacing: 10) {
                    Toggle("仅看可用", isOn: $probeOnlyAvailable)
                        .toggleStyle(.checkbox)
                        .appFont(.callout)
                        .fixedSize()
                    Text("筛选站点").appFont(.callout).foregroundStyle(.secondary).fixedSize()
                    Picker("", selection: $probeSiteFilter) {
                        Text("全部站点").tag("all")
                        ForEach(stations) { st in Text(st.name).tag(st.name) }
                    }
                    .labelsHidden()
                    .frame(width: round(200 * uiScale))
                }
            }

            // 4. Add New Station Unified Form
            CardSection("新增中转站 / 签到账号") {
                FieldRow(title: "站点名字") {
                    TextField("如 anyrouter-main 或 xingchi", text: $newName)
                        .textFieldStyle(.roundedBorder)
                        .scaledMaxWidth(440)
                }
                FieldRow(title: "站点地址") {
                    TextField("https://example.com", text: $newURL)
                        .textFieldStyle(.roundedBorder)
                        .scaledMaxWidth(440)
                }
                FieldRow(title: "API Key（可随时修改）") {
                    HStack(spacing: 8) {
                        if showNewKey {
                            TextField("sk-...", text: $newKey)
                                .textFieldStyle(.roundedBorder)
                                .appFont(.monoBody)
                        } else {
                            SecureField("sk-...", text: $newKey)
                                .textFieldStyle(.roundedBorder)
                        }
                        Button(showNewKey ? "隐藏" : "显示") { showNewKey.toggle() }
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .scaledMaxWidth(440)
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
                    .scaledMaxWidth(440)
                }
                newStationCredentialsSection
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
            StationEditSheet(station: st)
                .environmentObject(store)
                .environment(\.uiScale, store.effectiveUIScale)
                .environment(\.font, .system(size: round(13.8 * store.effectiveUIScale)))
        }
        .sheet(isPresented: $showRedeemSheet) {
            RedeemCodeSheet(stations: stations, initialStation: redeemDefaultStation)
                .environmentObject(store)
                .environment(\.uiScale, store.effectiveUIScale)
                .environment(\.font, .system(size: round(13.8 * store.effectiveUIScale)))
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
                                Text(p.name).appFont(.itemTitle).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                                if p.current { Tag(text: "当前使用", color: .green) }
                            }
                            Text("\(p.email ?? "")  ·  保存于 \(shortTime(p.savedAt))")
                                .appFont(.note).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 12)
                        HStack(spacing: 8) {
                            if p.current {
                                Button("当前使用") {}
                                    .disabled(true)
                            } else {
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
                        .scaledMaxWidth(280)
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
    case agy, codex, collab, writing, calllog, stations, claude
    var id: String { rawValue }
    var title: String {
        switch self {
        case .agy: return "反重力"
        case .codex: return "Codex 管理"
        case .collab: return "协作模式"
        case .writing: return "写作规则"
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
        case .writing: return "text.book.closed"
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
        let scale = store.effectiveUIScale
        NavigationSplitView {
            List(Page.allCases, selection: $store.page) { p in
                Label(p.title, systemImage: p.icon)
                    .appFont(.sidebar)
                    .padding(.vertical, 3)
                    .tag(p)
            }
            .navigationSplitViewColumnWidth(min: 205, ideal: 225)
        } detail: {
            Group {
                if let s = store.state {
                    switch store.page ?? .agy {
                    case .agy: AgyView(s: s)
                    case .codex: CodexView(s: s)
                    case .collab: CollabView(s: s)
                    case .writing: WritingView(s: s)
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
                if store.isWindowFullScreen {
                    ToolbarItem {
                        Button {
                            AppLifecycleController.shared.exitFullScreenIfNeeded()
                        } label: {
                            Label("退出全屏", systemImage: "arrow.down.right.and.arrow.up.left")
                        }
                        .help("退出全屏恢复窗口模式（也可移至屏幕最顶端点击绿色按钮或按 ⌃⌘F）")
                    }
                }
                ToolbarItem {
                    Menu {
                        Button("放大字号 (⌘+)") { store.adjustFontScale(by: 0.08) }
                        Button("缩小字号 (⌘-)") { store.adjustFontScale(by: -0.08) }
                        Button("恢复默认舒适字号 (⌘0)") { store.resetFontScale() }
                        Divider()
                        ForEach([
                            (0.95, "紧凑 (95%)"),
                            (1.00, "标准 (100%)"),
                            (1.08, "舒适 (108%，默认)"),
                            (1.20, "大号 (120%)"),
                            (1.35, "特大 (135%)"),
                        ], id: \.0) { val, title in
                            Button(abs(store.fontScale - val) < 0.02 ? "✓ \(title)" : title) {
                                store.fontScale = val
                            }
                        }
                        Divider()
                        Toggle("全屏自动放大字号", isOn: $store.fullScreenBoost)
                    } label: {
                        Label("字号 \(Int(round(scale * 100)))%", systemImage: "textformat.size")
                    }
                    .help("调节界面全局字号（支持 ⌘+ / ⌘- / ⌘0，全屏状态默认自动放大）")
                }
                ToolbarItem {
                    Button { store.run(["biwrite", "open"]) } label: {
                        Label("导入到 BiWrite", systemImage: "square.and.pencil")
                    }
                    .help("打开 BiWrite，在设置中点「从 ccauth 导入」，可用的模型已勾选，导入时不发送请求")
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
                ExportConfigSheet()
                    .environmentObject(store)
                    .environment(\.uiScale, scale)
                    .environment(\.font, .system(size: round(13.8 * scale)))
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
                                .appFont(.monoNote)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: true, vertical: true)
                                .padding(.trailing, 12)
                                .padding(.bottom, 6)
                        }
                        .frame(maxWidth: .infinity, maxHeight: outputExpanded ? 440 : 205, alignment: .topLeading)
                    }
                    .padding(12)
                    .background(.bar)
                }
            }
        }
        .background(MainWindowAccessor(store: store))
        .environment(\.uiScale, scale)
        .environment(\.isWindowWide, store.isWindowFullScreen)
        .environment(\.font, .system(size: round(13.8 * scale)))
        .controlSize(.regular)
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
    @NSApplicationDelegateAdaptor(AppLifecycleController.self) private var appDelegate
    @StateObject private var store = Store()

    var body: some Scene {
        WindowGroup("ccauth") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 1000, minHeight: 660)
        }
        .defaultSize(width: 1260, height: 860)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("导入配置…") { store.importConfigDialog() }.keyboardShortcut("i", modifiers: [.command, .shift])
                Button("导出配置…") { store.showExportSheet = true }.keyboardShortcut("e", modifiers: [.command, .shift])
                Divider()
                Button("收起到 CleanQuit / 菜单栏") { AppLifecycleController.shared.stashMainWindow() }
                    .keyboardShortcut("w", modifiers: .command)
                Button("刷新") { Task { await store.refresh() } }.keyboardShortcut("r")
            }
            CommandMenu("字号与显示") {
                Button(store.isWindowFullScreen ? "退出全屏" : "进入全屏") {
                    AppLifecycleController.shared.toggleFullScreen()
                }
                .keyboardShortcut("f", modifiers: [.command, .control])
                Divider()
                Button("放大字号") { store.adjustFontScale(by: 0.08) }
                    .keyboardShortcut("=", modifiers: .command)
                Button("缩小字号") { store.adjustFontScale(by: -0.08) }
                    .keyboardShortcut("-", modifiers: .command)
                Button("恢复默认字号") { store.resetFontScale() }
                    .keyboardShortcut("0", modifiers: .command)
                Divider()
                Toggle("全屏自动放大字号", isOn: $store.fullScreenBoost)
            }
        }
    }
}

import Foundation
import AppKit
import SwiftUI

/// 一次更新检查拿到的发布信息
struct UpdateInfo: Identifiable, Equatable {
    let version: String       // 1.1.2（去掉 tag 前缀 v）
    let tag: String           // v1.1.2
    let notes: String         // Release 说明（Markdown 原文）
    let dmgURL: URL?          // .dmg 附件地址，没有则为 nil
    let pageURL: URL          // Release 页面

    var id: String { tag }
}

/// 更新检查状态
enum UpdateState: Equatable {
    case idle
    case checking
    case upToDate
    case available(UpdateInfo)
    case failed(String)
}

/// 轻量更新检查：请求 GitHub Releases 的 latest 接口，与当前 Info.plist 版本比对。
/// 只做「发现新版本 -> 提供下载链接」，不自动替换应用。
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    private static let owner = "ChanClay"
    private static let repository = "trace"
    private static let apiURL = URL(string: "https://api.github.com/repos/\(owner)/\(repository)/releases/latest")!
    private static let pageURL = URL(string: "https://github.com/\(owner)/\(repository)/releases/latest")!
    /// 自动检查的最小间隔（启动、切回前台、定时器都受它约束）
    private static let autoCheckInterval: TimeInterval = 3600

    @Published private(set) var state: UpdateState = .idle
    /// 发现的新版本（主窗口顶部提示条使用）
    @Published private(set) var latest: UpdateInfo?
    @Published private(set) var isChecking = false

    @Published var autoCheckEnabled: Bool = UpdateChecker.storedAutoCheck {
        didSet { UserDefaults.standard.set(autoCheckEnabled, forKey: Keys.autoCheck) }
    }

    private let defaults = UserDefaults.standard
    private var completion: ((UpdateState) -> Void)?

    private enum Keys {
        static let lastCheck = "update.lastCheckAt"
        static let skipped = "update.skippedVersion"
        static let autoCheck = "update.autoCheck"
    }

    // MARK: - 当前版本

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    var currentBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    var versionText: String { "\(currentVersion)（build \(currentBuild)）" }

    var summaryText: String {
        switch state {
        case .idle: return "尚未检查"
        case .checking: return "正在检查…"
        case .upToDate: return "已是最新版本"
        case .available(let info): return "发现新版本 \(info.version)"
        case .failed(let message): return "检查失败：\(message)"
        }
    }

    var homePageURL: URL { Self.pageURL }

    // MARK: - 检查

    /// 静默检查：自动检查开关打开、距上次检查超过 1 小时才请求。
    /// 启动、切回前台、后台定时器都调它，命中间隔就跳过。
    func checkOnLaunch() {
        guard autoCheckEnabled, latest == nil, !isChecking else { return }
        let last = defaults.object(forKey: Keys.lastCheck) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) > Self.autoCheckInterval else { return }
        check(silent: true)
    }

    func check(silent: Bool = false, completion: ((UpdateState) -> Void)? = nil) {
        guard !isChecking else { return }
        isChecking = true
        self.completion = completion
        if !silent { state = .checking }

        let current = currentVersion
        Task {
            let result: UpdateState
            do {
                let info = try await Self.fetchLatest()
                result = Self.compare(info.version, current) > 0 ? .available(info) : .upToDate
            } catch {
                result = .failed(error.localizedDescription)
            }
            await MainActor.run {
                self.isChecking = false
                if silent, case .failed = result {
                    // 静默检查失败不打扰用户，状态保持原样
                } else {
                    self.state = result
                }
                switch result {
                case .available(let info): self.latest = info
                case .upToDate: self.latest = nil
                default: break
                }
                self.defaults.set(Date(), forKey: Keys.lastCheck)
                let callback = self.completion
                self.completion = nil
                callback?(result)
            }
        }
    }

    // MARK: - 操作

    /// 打开安装包（有 dmg 附件直接下载 dmg，否则打开 Release 页面）
    func openDownload(_ info: UpdateInfo) {
        NSWorkspace.shared.open(info.dmgURL ?? info.pageURL)
    }

    /// 打开 Release 页面查看更新说明
    func openPage(_ info: UpdateInfo) {
        NSWorkspace.shared.open(info.pageURL)
    }

    /// 「以后再说」：记下版本号，不再为这一版弹提示条
    func skip(_ info: UpdateInfo) {
        defaults.set(info.version, forKey: Keys.skipped)
        objectWillChange.send()
    }

    func isSkipped(_ info: UpdateInfo) -> Bool {
        defaults.string(forKey: Keys.skipped) == info.version
    }

    // MARK: - 网络

    private static func fetchLatest() async throws -> UpdateInfo {
        var request = URLRequest(url: apiURL)
        request.timeoutInterval = 12
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Trace-Updater/1", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.network("无效的服务器响应")
        }
        switch http.statusCode {
        case 200:
            break
        case 403, 429:
            throw UpdateError.network("请求过于频繁，请稍后再试")
        case 404:
            throw UpdateError.network("还没有发布过版本")
        default:
            throw UpdateError.network("服务器返回 \(http.statusCode)")
        }

        guard let object = try? JSONSerialization.jsonObject(with: data),
              let json = object as? [String: Any] else {
            throw UpdateError.network("返回内容无法解析")
        }

        let tag = json["tag_name"] as? String ?? ""
        var version = tag
        if version.hasPrefix("v") || version.hasPrefix("V") {
            version = String(version.dropFirst())
        }
        guard !version.isEmpty else { throw UpdateError.network("发布缺少版本号") }

        let notes = (json["body"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let page = (json["html_url"] as? String).flatMap(URL.init(string:)) ?? pageURL

        var dmg: URL?
        if let assets = json["assets"] as? [[String: Any]] {
            for asset in assets {
                guard let name = asset["name"] as? String,
                      name.lowercased().hasSuffix(".dmg"),
                      let raw = asset["browser_download_url"] as? String,
                      let url = URL(string: raw) else { continue }
                dmg = url
                break
            }
        }

        return UpdateInfo(version: version, tag: tag, notes: notes, dmgURL: dmg, pageURL: page)
    }

    // MARK: - 版本比较

    /// 逐段比较点分版本号：lhs > rhs 返回 1，相等 0，小于 -1
    static func compare(_ lhs: String, _ rhs: String) -> Int {
        func parts(_ value: String) -> [Int] {
            value.split(separator: ".").map { Int($0.prefix(while: { $0.isNumber })) ?? 0 }
        }
        let a = parts(lhs)
        let b = parts(rhs)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y ? 1 : -1 }
        }
        return 0
    }

    private static var storedAutoCheck: Bool {
        UserDefaults.standard.object(forKey: Keys.autoCheck) as? Bool ?? true
    }
}

enum UpdateError: LocalizedError {
    case network(String)

    var errorDescription: String? {
        switch self {
        case .network(let message): return message
        }
    }
}

/// 主窗口顶部的「有新版本」提示条
struct UpdateBanner: View {
    @ObservedObject private var checker = UpdateChecker.shared

    var body: some View {
        Group {
            if let info = checker.latest, !checker.isSkipped(info) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Trace \(info.version) 已发布")
                            .font(.system(size: 12, weight: .medium))
                        Text("当前版本 \(checker.currentVersion)，下载安装包覆盖安装即可，数据不受影响")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button("更新说明") { checker.openPage(info) }
                        .buttonStyle(.link)
                        .font(.system(size: 11))
                    Button("下载") { checker.openDownload(info) }
                        .controlSize(.small)
                    Button {
                        checker.skip(info)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("以后再说")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.accentColor.opacity(0.10))
                Divider()
            }
        }
    }
}

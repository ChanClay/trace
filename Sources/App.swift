import SwiftUI
import AppKit

@main
struct TraceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .navigationTitle("Trace")
                .frame(minWidth: 860, minHeight: 520)
                .background(WindowConfigurator())
        }
        .commands {
            CommandGroup(after: .appInfo) {
                Button("检查更新…") {
                    UpdateChecker.shared.check { state in
                        switch state {
                        case .available(let info):
                            store.showToast("发现新版本 \(info.version)", actionTitle: "下载") {
                                UpdateChecker.shared.openDownload(info)
                            }
                        case .upToDate:
                            store.showToast("已是最新版本")
                        case .failed(let message):
                            store.showToast("检查更新失败：\(message)")
                        default:
                            break
                        }
                    }
                }
            }
            CommandGroup(after: .newItem) {
                Button("周报") {
                    store.activeSheet = .weekly
                }
                .keyboardShortcut("w", modifiers: [.command, .shift])
                Button("月报") {
                    store.activeSheet = .monthly
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
            }
        }
        Settings {
            SettingsView()
                .environmentObject(store)
                .frame(width: 520, height: 440)
        }
    }
}

/// 主窗口：记录并恢复上次的宽高与位置（每次打开沿用同一份窗口数据）
struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async { context.coordinator.attach(to: view.window) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { context.coordinator.attach(to: nsView.window) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        /// 窗口最小尺寸，与 App.swift 中的 minWidth / minHeight 保持一致
        private static let minSize = NSSize(width: 860, height: 520)
        private weak var window: NSWindow?
        private var tokens: [NSObjectProtocol] = []
        private var pendingSave: DispatchWorkItem?
        /// 恢复窗口期间忽略系统的自动缩放，避免恢复结果被覆盖
        private var ignoreEventsUntil: Date = .distantPast

        func attach(to window: NSWindow?) {
            guard let window, self.window !== window else { return }
            self.window = window
            MainWindow.current = window
            observe(window)
            restore(window)
        }

        /// 恢复上次退出时的窗口大小与位置；没有记录时使用默认窗口
        private func restore(_ window: NSWindow) {
            let saved = WindowFrameStore.load() ?? .default
            ignoreEventsUntil = Date().addingTimeInterval(0.8)
            window.setFrame(Self.restoredRect(from: saved), display: true)
            saveNow()
        }

        private func observe(_ window: NSWindow) {
            let center = NotificationCenter.default
            for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
                let token = center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    guard let self, Date() >= self.ignoreEventsUntil else { return }
                    self.scheduleSave()
                }
                tokens.append(token)
            }
            let token = center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
                self?.saveNow()
            }
            tokens.append(token)
        }

        /// 拖动 / 缩放过程中会连续触发，延迟一点再落盘
        private func scheduleSave() {
            pendingSave?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.saveNow() }
            pendingSave = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }

        private func saveNow() {
            guard let window else { return }
            let f = window.frame
            WindowFrameStore.save(WindowFrame(x: f.origin.x, y: f.origin.y,
                                              width: f.width, height: f.height))
        }

        /// 恢复窗口：宽高沿用记录值，左右在所属屏幕上居中，顶部距离保持不变
        static func restoredRect(from saved: WindowFrame) -> NSRect {
            let width = max(saved.width, minSize.width)
            let height = max(saved.height, minSize.height)
            // 目标屏幕：记录位置所在屏幕，否则主屏
            let anchor = NSPoint(x: saved.x + saved.width / 2, y: saved.y)
            let screen = NSScreen.screens.first(where: { $0.frame.contains(anchor) })
                ?? NSScreen.main
                ?? NSScreen.screens.first
            guard let screen else {
                return NSRect(x: saved.x, y: saved.y, width: width, height: height)
            }
            // 顶部距离（屏幕顶 → 窗口顶）保持不变
            let topOffset = screen.frame.maxY - (saved.y + saved.height)
            let x = screen.visibleFrame.midX - width / 2
            let y = screen.frame.maxY - topOffset - height
            return NSRect(x: x, y: y, width: width, height: height)
        }

        /// 默认窗口（925 × 745，左右居中，顶部距离不变）
        static func defaultRect() -> NSRect {
            restoredRect(from: .default)
        }
    }
}

/// 主窗口辅助：供设置页查看 / 调整当前窗口
enum MainWindow {
    /// 主窗口引用（由 WindowConfigurator 注册）
    static weak var current: NSWindow?

    static var window: NSWindow? {
        if let current, current.isVisible { return current }
        return NSApp.windows.first(where: { $0.isVisible && $0.title == "Trace" && !($0 is NSPanel) })
            ?? NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) })
            ?? NSApp.mainWindow
    }

    /// 当前主窗口的实际大小与位置
    static func currentFrame() -> WindowFrame? {
        guard let window else { return nil }
        let f = window.frame
        return WindowFrame(x: f.origin.x, y: f.origin.y, width: f.width, height: f.height)
    }

    /// 立刻套用默认窗口（925 × 745，左右居中）
    static func applyDefaultFrame() {
        guard let window else { return }
        window.setFrame(WindowConfigurator.Coordinator.defaultRect(), display: true)
    }
}

import SwiftUI
import AppKit

/// 应用终止策略：关机 / 注销 / Cmd+Q 时直接放行，不让弹窗或模态窗口拦下退出
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // 兜底：清掉所有窗口（含 sheet / 面板）的「模态时阻止应用终止」标记
        for window in sender.windows {
            window.preventsApplicationTerminationWhenModal = false
        }
        return .terminateNow
    }
}

extension View {
    /// 让该视图作为 sheet 呈现时不阻止应用退出（Cmd+Q / 注销 / 关机）
    func allowsAppTermination() -> some View {
        modifier(AppTerminationAllowanceModifier())
    }

    /// 让该视图上的确认弹窗（confirmationDialog / alert）不阻止应用退出
    func allowsDialogTermination() -> some View {
        modifier(DialogTerminationAllowanceModifier())
    }
}

private struct AppTerminationAllowanceModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.4, *) {
            content
                .presentationPreventsAppTermination(false)
                .background(SheetTerminationAccessor())
        } else {
            // 兜底：macOS 15.0–15.3 还没有 presentationPreventsAppTermination
            content.background(SheetTerminationAccessor())
        }
    }
}

private struct DialogTerminationAllowanceModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.4, *) {
            content.dialogPreventsAppTermination(false)
        } else {
            content
        }
    }
}

/// 找到 sheet 所在的 NSWindow，关闭「模态时阻止应用终止」
private struct SheetTerminationAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { Self.disableTerminationBlocking(for: view) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { Self.disableTerminationBlocking(for: nsView) }
    }

    private static func disableTerminationBlocking(for view: NSView) {
        var window = view.window
        while let current = window {
            current.preventsApplicationTerminationWhenModal = false
            window = current.sheetParent
        }
    }
}

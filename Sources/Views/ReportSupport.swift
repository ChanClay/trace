import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum ClipboardHelper {
    static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}

enum FileHelper {
    static func save(text: String, suggestedName: String) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

}

/// 报表弹窗内的操作反馈状态
/// 说明：报表以 sheet 形式呈现时属于独立窗口，主窗口的 toast 会被遮挡，
/// 因此弹窗内单独维护一份反馈提示。
final class ReportFeedback: ObservableObject {
    @Published var message: String?
    private var hideTask: Task<Void, Never>?

    func show(_ text: String) {
        hideTask?.cancel()
        message = text
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            self?.message = nil
        }
    }

    deinit {
        hideTask?.cancel()
    }
}

/// 弹窗内的反馈提示条
struct ReportFeedbackToast: View {
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.green)
            Text(text)
                .font(.system(size: 12))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.3)))
        .shadow(radius: 8, y: 3)
    }
}

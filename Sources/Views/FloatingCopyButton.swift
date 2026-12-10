import SwiftUI

/// 悬浮复制按钮：常驻显示图标，鼠标悬停时展开标题
struct FloatingCopyButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button {
            action()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .semibold))
                if isHovering {
                    Text(title)
                        .font(.system(size: 11))
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, isHovering ? 10 : 7)
            .padding(.vertical, 6)
            .background(Capsule().fill(.regularMaterial))
            .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.20)))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
            .animation(.easeOut(duration: 0.15), value: isHovering)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(title)
    }
}

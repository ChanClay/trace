import SwiftUI

/// 底部回收站托盘：把卡片拖进来即删除（可撤销）
/// 仅在拖拽卡片时出现，平时隐藏
struct DeleteTray: View {
    @EnvironmentObject private var store: AppStore
    @State private var isTargeted = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "trash")
                .font(.system(size: 16, weight: .medium))
            Text(isTargeted ? "松开即删除" : "拖到这里删除")
                .font(.system(size: 12))
                .fixedSize()
        }
        .foregroundStyle(isTargeted ? Color.white : Color.secondary)
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .frame(minWidth: 200, minHeight: 54)
        .background(Capsule().fill(isTargeted ? Color.red : Color.secondary.opacity(0.08)))
        .overlay(
            Capsule().strokeBorder(isTargeted ? Color.red : Color.secondary.opacity(0.18),
                                   style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        )
        .shadow(color: .black.opacity(isTargeted ? 0.2 : 0), radius: 8, y: 3)
        .scaleEffect(isTargeted ? 1.05 : 1)
        .animation(.easeOut(duration: 0.12), value: isTargeted)
        .help("把卡片拖到这里删除（可撤销）")
        .dropDestination(for: String.self) { ids, _ in
            var items: [TodoItem] = []
            for raw in ids {
                guard let uuid = UUID(uuidString: raw),
                      let index = store.todos.firstIndex(where: { $0.id == uuid }) else { continue }
                items.append(store.todos[index])
            }
            guard !items.isEmpty else { return false }
            store.deleteWithUndo(items)
            return true
        } isTargeted: { targeted in
            isTargeted = targeted
        }
    }
}

/// 监听系统拖拽会话（macOS 26+）：拖拽进行中回调 true，结束后回调 false
/// 用于在拖拽卡片时显示删除托盘
struct DragSessionObserver: ViewModifier {
    let onActiveChange: (Bool) -> Void

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.onDragSessionUpdated { session in
                switch session.phase {
                case .initial, .active:
                    onActiveChange(true)
                case .ended(_), .dataTransferCompleted:
                    onActiveChange(false)
                default:
                    break
                }
            }
        } else {
            content
        }
    }
}

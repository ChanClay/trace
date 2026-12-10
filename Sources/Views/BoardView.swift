import SwiftUI
import AppKit

/// 看板：待办 / 进行中 / 已完成 三个 row，卡片可拖拽换状态
struct BoardView: View {
    @EnvironmentObject private var store: AppStore
    let items: [TodoItem]
    var onOpen: (TodoItem) -> Void = { _ in }
    /// 「进行中」一行是否展示持续事项（由各面板自行记忆）
    @Binding var showContinuous: Bool

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                ForEach(TodoStatus.allCases) { status in
                    StatusRow(status: status,
                              items: items.filter { $0.status == status },
                              onOpen: onOpen,
                              showContinuous: $showContinuous)
                    if status != TodoStatus.allCases.last {
                        Divider().padding(.leading, 14)
                    }
                }
            }
        }
    }
}

struct StatusRow: View {
    @EnvironmentObject private var store: AppStore
    let status: TodoStatus
    let items: [TodoItem]
    var onOpen: (TodoItem) -> Void = { _ in }
    @Binding var showContinuous: Bool
    @State private var isTargeted = false
    /// 手风琴：折叠后隐藏该状态下的卡片
    @State private var isCollapsed = false
    /// 标题行悬停状态（提示整行可点击）
    @State private var isHeaderHovering = false

    /// 当前行实际展示的事项：关闭开关时，「进行中」一行隐藏持续事项
    private var visibleItems: [TodoItem] {
        if status == .doing && !showContinuous {
            return items.filter { !$0.isContinuous }
        }
        return items
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            headerBar
            if isCollapsed {
                // 折叠状态下被拖拽命中时，显示「拖到这里」提示区
                if isTargeted {
                    dropHint
                        .transition(.opacity)
                }
            } else {
                content
            }
        }
        .background(isTargeted ? Color.accentColor.opacity(0.07) : Color.clear)
        .animation(.easeOut(duration: 0.15), value: isCollapsed)
        .animation(.easeOut(duration: 0.15), value: isTargeted)
    }

    /// 折叠 / 展开切换
    private func toggleCollapse() {
        withAnimation(.easeOut(duration: 0.15)) { isCollapsed.toggle() }
    }

    /// 状态行标题：整行任意位置都可点击折叠 / 展开
    private var headerBar: some View {
        HStack(spacing: 5) {
            Image(systemName: status.symbolName)
                .font(.system(size: 10))
                .foregroundStyle(status.tint)
            Text(status.label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(status.tint)
            Text("\(visibleItems.count)")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            Spacer()
            if status == .doing {
                continuousToggle
            }
            Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.tertiary)
                .frame(width: 12)
        }
        .contentShape(Rectangle())
        .onTapGesture { toggleCollapse() }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, isCollapsed ? 6 : 0)
        .background(isHeaderHovering ? Color.secondary.opacity(0.06) : Color.clear)
        .onHover { isHeaderHovering = $0 }
        .help(isCollapsed ? "展开\(status.label)" : "折叠\(status.label)")
        // 折叠时标题行本身作为拖放目标，保证折叠状态下也能把卡片拖进来
        .modifier(CollapseDropTarget(enabled: isCollapsed,
                                    isTargeted: $isTargeted) { ids in
            store.move(ids: ids, to: status)
        })
    }

    /// 「拖到这里」提示区
    private var dropHint: some View {
        RoundedRectangle(cornerRadius: 6)
            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            .foregroundStyle(Color.secondary.opacity(isTargeted ? 0.55 : 0.18))
            .frame(height: 32)
            .overlay {
                Text("拖到这里")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .opacity(isTargeted ? 1 : 0.55)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .dropDestination(for: String.self) { ids, _ in
                store.move(ids: ids, to: status)
                return true
            } isTargeted: { targeted in
                isTargeted = targeted
            }
    }

    @ViewBuilder
    private var content: some View {
        if visibleItems.isEmpty {
            dropHint
        } else {
            // 卡片自动换行铺满窗口宽度，避免出现需要横向滚动才能看到的卡片
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.cardWidth, maximum: Self.cardWidth), spacing: 8)],
                      alignment: .leading,
                      spacing: 8) {
                ForEach(visibleItems) { item in
                    TodoCard(item: store.binding(for: item.id), onOpen: onOpen, height: cardHeight)
                        .environmentObject(store)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .dropDestination(for: String.self) { ids, _ in
                store.move(ids: ids, to: status)
                return true
            } isTargeted: { targeted in
                isTargeted = targeted
            }
        }
    }

    /// 卡片宽度
    private static let cardWidth: CGFloat = 170
    /// 卡片内边距
    private static let cardPadding: CGFloat = 8
    /// 标题字号
    private static let titleFont = NSFont.systemFont(ofSize: 12)
    /// 标题单行行高
    private static var titleLineHeight: CGFloat {
        let font = Self.titleFont
        return font.ascender - font.descender + font.leading
    }

    /// 同一行卡片统一高度：按本行最长标题占用的行数决定（不低于默认高度）
    private var cardHeight: CGFloat {
        let contentWidth = Self.cardWidth - Self.cardPadding * 2 - 3 - 7
        let lines = visibleItems.map { titleLineCount($0.title, width: contentWidth) }.max() ?? 1
        // 内边距 + 标题 + 间距 + 底部信息行
        let needed = Self.cardPadding * 2 + CGFloat(lines) * Self.titleLineHeight + 4 + 13 + 3
        return max(68, needed)
    }

    /// 标题在给定宽度下占用的行数
    private func titleLineCount(_ title: String, width: CGFloat) -> Int {
        guard !title.isEmpty else { return 1 }
        let rect = (title as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin],
            attributes: [.font: Self.titleFont],
            context: nil)
        return max(1, Int(round(rect.height / Self.titleLineHeight)))
    }

    /// 持续事项开关：控制「进行中」一行是否展示持续事项（按面板各自记忆）
    private var continuousToggle: some View {
        Toggle(isOn: $showContinuous) {
            Text("展示持续事项")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
        .help("是否在「进行中」展示持续事项（长期推进中，每期周报 / 月报都会收录）")
    }
}

/// 折叠状态下让标题行成为拖放目标
private struct CollapseDropTarget: ViewModifier {
    let enabled: Bool
    @Binding var isTargeted: Bool
    let onDrop: ([String]) -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.dropDestination(for: String.self) { ids, _ in
                onDrop(ids)
                return true
            } isTargeted: { targeted in
                isTargeted = targeted
            }
        } else {
            content
        }
    }
}

struct TodoCard: View {
    @EnvironmentObject private var store: AppStore
    @Binding var item: TodoItem
    var onOpen: (TodoItem) -> Void = { _ in }
    /// 卡片高度（由所在行统一计算，保证同一行卡片等高）
    var height: CGFloat = 68

    var body: some View {
        cardContent
            .draggable(item.id.uuidString) {
                // 拖拽开始：显示底部删除托盘
                cardContent.onAppear { store.beginCardDrag() }
            }
            .modifier(DragSessionObserver { active in
                if active { store.beginCardDrag() } else { store.endCardDrag() }
            })
            .onTapGesture { onOpen(item) }
            .help("点击查看详情，拖拽可移动到其他 row")
            .contextMenu {
                ForEach(TodoStatus.allCases) { target in
                    Button(target.label) { store.move(ids: [item.id.uuidString], to: target) }
                }
                Divider()
                Menu("移动到项目线") {
                    Button("未分类") { item.projectID = nil }
                    ForEach(store.orderedProjects()) { project in
                        Button(project.name) { item.projectID = project.id }
                    }
                }
                Button(item.isContinuous ? "取消持续事项" : "标记为持续事项") {
                    store.toggleContinuous(item)
                }
                Button("归档") { store.archive(item) }
                Divider()
                Button("删除", role: .destructive) { store.delete(item) }
            }
    }

    private var cardContent: some View {
        TodoCardBody(item: item)
            .environmentObject(store)
            .padding(8)
            .frame(width: 170, height: height, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(item.status.tint.opacity(0.28)))
    }
}

/// 卡片内容（同时用于卡片本体与拖拽预览）
struct TodoCardBody: View {
    @EnvironmentObject private var store: AppStore
    let item: TodoItem

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(item.status.tint)
                .frame(width: 3)
                .frame(maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.system(size: 12))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(item.status == .done ? Color.secondary : Color.primary)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Circle()
                        .fill(item.status.tint)
                        .frame(width: 5, height: 5)
                    Text(store.projectName(for: item.projectID))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if item.isContinuous {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 9))
                            .foregroundStyle(Color.accentColor)
                            .help("持续事项：每期周报 / 月报都会收录")
                    }
                    Spacer(minLength: 2)
                    if !DateHelper.calendar.isDateInToday(item.date) {
                        Text(DateHelper.md(item.date))
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
    }
}

/// 归档视图
struct ArchivedView: View {
    @EnvironmentObject private var store: AppStore
    let items: [TodoItem]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 8)], spacing: 8) {
                ForEach(items) { item in
                    ArchivedCard(item: item)
                        .environmentObject(store)
                }
            }
            .padding(14)
        }
        .dropDestination(for: String.self) { ids, _ in
            for raw in ids {
                guard let uuid = UUID(uuidString: raw),
                      let index = store.todos.firstIndex(where: { $0.id == uuid }) else { continue }
                store.archive(store.todos[index])
            }
            return true
        }
    }
}

/// 归档视图中的卡片（标题完整换行显示，高度自适应）
private struct ArchivedCard: View {
    @EnvironmentObject private var store: AppStore
    let item: TodoItem

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.title)
                .font(.system(size: 11))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Text(store.projectName(for: item.projectID))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(DateHelper.ymd(item.archivedAt ?? item.date))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("恢复") { store.restore(item) }
                    .buttonStyle(.link)
                    .font(.system(size: 10))
            }
        }
        .padding(8)
        .frame(minWidth: 170, maxWidth: 170, minHeight: 58, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.12)))
        .contextMenu {
            Button("彻底删除", role: .destructive) { store.delete(item) }
        }
    }
}

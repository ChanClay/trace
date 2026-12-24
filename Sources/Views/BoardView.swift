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

/// 归档视图（支持多选批量恢复 / 彻底删除）
struct ArchivedView: View {
    @EnvironmentObject private var store: AppStore
    let items: [TodoItem]
    /// 已选中的归档事项
    @State private var selection: Set<UUID> = []
    /// 被折叠的年份
    @State private var collapsedYears: Set<Int> = []

    /// 按归档年份分组（新到旧）
    private var groups: [(year: Int, items: [TodoItem])] {
        let grouped = Dictionary(grouping: items) { item in
            DateHelper.calendar.component(.year, from: item.archivedAt ?? item.date)
        }
        return grouped.keys.sorted(by: >).map { year in
            (year, grouped[year] ?? [])
        }
    }

    /// 当前可见（筛选后）的选中项
    private var selectedItems: [TodoItem] {
        items.filter { selection.contains($0.id) }
    }

    private var allSelected: Bool {
        !items.isEmpty && selectedItems.count == items.count
    }

    var body: some View {
        VStack(spacing: 0) {
            selectionBar
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(groups, id: \.year) { group in
                        yearHeader(group.year, count: group.items.count, items: group.items)
                        if !collapsedYears.contains(group.year) {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 8)], spacing: 8) {
                                ForEach(group.items) { item in
                                    ArchivedCard(item: item,
                                                 isSelected: selection.contains(item.id)) {
                                        toggle(item.id)
                                    }
                                    .environmentObject(store)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.bottom, 12)
                        }
                    }
                }
                .padding(.top, 4)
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
        // 列表变化（筛选 / 恢复 / 删除）后丢弃已不可见的选中项
        .onChange(of: items) { _, newItems in
            selection.formIntersection(Set(newItems.map(\.id)))
        }
    }

    /// 年份分组标题：标题区域可点击折叠 / 展开，年份后提供导出
    private func yearHeader(_ year: Int, count: Int, items: [TodoItem]) -> some View {
        let collapsed = collapsedYears.contains(year)
        return HStack(spacing: 5) {
            HStack(spacing: 5) {
                Text("\(year) 年")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("\(count)")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 2)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeOut(duration: 0.15)) {
                    if collapsed {
                        collapsedYears.remove(year)
                    } else {
                        collapsedYears.insert(year)
                    }
                }
            }
            .help(collapsed ? "展开 \(year) 年" : "折叠 \(year) 年")

            Button {
                exportYear(year, items: items)
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("导出 \(year) 年归档事项")

            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    /// 导出某一年的归档事项为 Markdown 文件
    private func exportYear(_ year: Int, items: [TodoItem]) {
        let text = archivedMarkdown(year: year, items: items)
        if FileHelper.save(text: text, suggestedName: "Trace-归档-\(year).md") != nil {
            store.showToast("已导出 \(year) 年归档事项")
        } else {
            store.showToast("导出已取消")
        }
    }

    private func archivedMarkdown(year: Int, items: [TodoItem]) -> String {
        var lines = ["# \(year) 年归档事项", ""]
        for item in items {
            lines.append("- \(item.title)")
            lines.append("  - 项目：\(store.projectName(for: item.projectID))")
            lines.append("  - 状态：\(item.status.label)")
            lines.append("  - 日期：\(DateHelper.ymd(item.date))")
            if let completedAt = item.completedAt {
                lines.append("  - 完成：\(DateHelper.ymd(completedAt))")
            }
            if let archivedAt = item.archivedAt {
                lines.append("  - 归档：\(DateHelper.ymd(archivedAt))")
            }
            let note = item.note.trimmingCharacters(in: .whitespacesAndNewlines)
            if !note.isEmpty {
                lines.append("  - 备注：\(note.replacingOccurrences(of: "\n", with: " "))")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// 多选操作栏
    private var selectionBar: some View {
        HStack(spacing: 8) {
            Button { toggleAll() } label: {
                HStack(spacing: 4) {
                    Image(systemName: allSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 11))
                        .foregroundStyle(allSelected ? Color.accentColor : Color.secondary)
                    Text(allSelected ? "取消全选" : "全选")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .help("全选当前列表中的归档事项")

            if selection.isEmpty {
                Text("点击卡片可多选，批量恢复或删除")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            } else {
                Text("已选 \(selectedItems.count) 项")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if !selection.isEmpty {
                Button { restoreSelected() } label: {
                    Label("恢复", systemImage: "arrow.uturn.backward")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .help("把选中的归档事项恢复到看板")

                Button { deleteSelected() } label: {
                    Label("彻底删除", systemImage: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                }
                .buttonStyle(.borderless)
                .help("彻底删除选中的归档事项（可撤销）")

                Button("取消") { selection.removeAll() }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
                    .help("清除选择")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    private func toggle(_ id: UUID) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }

    private func toggleAll() {
        if allSelected {
            selection.removeAll()
        } else {
            selection = Set(items.map(\.id))
        }
    }

    private func restoreSelected() {
        let targets = selectedItems
        guard !targets.isEmpty else { return }
        store.restore(ids: Set(targets.map(\.id)))
        selection.removeAll()
    }

    private func deleteSelected() {
        let targets = selectedItems
        guard !targets.isEmpty else { return }
        store.deleteWithUndo(targets)
        selection.removeAll()
    }
}

/// 归档视图中的卡片（标题完整换行显示，高度自适应；点击切换选中）
private struct ArchivedCard: View {
    @EnvironmentObject private var store: AppStore
    let item: TodoItem
    let isSelected: Bool
    let onToggle: () -> Void

    @State private var isHovering = false

    var body: some View {
        content
            .contentShape(Rectangle())
            .onTapGesture { onToggle() }
            .onHover { isHovering = $0 }
            .help(isSelected ? "点击取消选择" : "点击选中，可批量恢复 / 删除")
            .animation(.easeOut(duration: 0.12), value: isSelected)
    }

    private var content: some View {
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
        .background(RoundedRectangle(cornerRadius: 8)
            .fill(isSelected ? Color.accentColor.opacity(0.12)
                             : Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8)
            .strokeBorder(isSelected ? Color.accentColor.opacity(0.85)
                                     : Color.secondary.opacity(0.12),
                          lineWidth: isSelected ? 1.5 : 1))
        .overlay(alignment: .topTrailing) { selectionIndicator }
        .contextMenu {
            Button(isSelected ? "取消选择" : "选择此项") { onToggle() }
            Divider()
            Button("彻底删除", role: .destructive) { store.delete(item) }
        }
    }

    /// 右上角选中状态圆点
    private var selectionIndicator: some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 11))
            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.55))
            .padding(5)
            .opacity(isSelected || isHovering ? 1 : 0)
    }
}

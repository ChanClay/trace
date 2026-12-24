import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection: SidebarSelection? = .all
    @State private var timeFilter: TimeFilter = .all
    @State private var projectFilter: ProjectFilter = .all
    @State private var anchor = Date()
    @State private var searchText = ""
    @State private var newTitle = ""
    @State private var newProjectID: UUID?
    @State private var detailTarget: DetailTarget?
    /// 输入焦点目标：新增待办输入框 / 看板顶部项目名
    enum FocusTarget { case newTitle, projectName }
    @FocusState private var focusTarget: FocusTarget?
    /// 看板顶部项目名双击进入编辑态
    @State private var isRenamingProject = false
    @State private var projectNameDraft = ""
    /// 各面板（侧栏视图）各自的「展示持续事项」开关状态
    /// 默认：「全部待办」不展示持续事项，其余面板展示
    @State private var showContinuousByPanel: [SidebarSelection: Bool] = [:]

    var body: some View {
        NavigationSplitView {
            SidebarView(selection: $selection)
                .navigationSplitViewColumnWidth(min: 150, ideal: 175, max: 230)
        } detail: {
            detailPane
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    selection = .notes
                } label: {
                    Label("记事本", systemImage: "note.text")
                }
                Button {
                    store.activeSheet = .weekly
                } label: {
                    Label("周报", systemImage: "doc.text.magnifyingglass")
                }
                Button {
                    store.activeSheet = .monthly
                } label: {
                    Label("月报", systemImage: "doc.richtext")
                }
            }
        }
        .sheet(item: $store.activeSheet) { sheet in
            switch sheet {
            case .weekly:
                WeeklyReportSheet().environmentObject(store).allowsAppTermination()
            case .monthly:
                MonthlyReportSheet().environmentObject(store).allowsAppTermination()
            }
        }
        .sheet(item: $detailTarget) { target in
            if let item = store.todos.first(where: { $0.id == target.id }) {
                TodoDetailSheet(item: item)
                    .environmentObject(store)
                    .allowsAppTermination()
            }
        }
        .overlay(alignment: .bottom) { toastView }
        .onAppear {
            syncTargetProject()
            store.archiveExpiredTodos()
            UpdateChecker.shared.checkOnLaunch()
        }
        .onChange(of: activeSelection) { _, _ in
            projectFilter = .all
            isRenamingProject = false
            syncTargetProject()
        }
        .onChange(of: store.defaultProjectID) { _, _ in
            guard !isProjectScoped else { return }
            newProjectID = store.defaultProject()?.id
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.archiveExpiredTodos()
                UpdateChecker.shared.checkOnLaunch()
            } else {
                // 切到后台时把记事本里还在等待落盘的输入先存下来
                store.save()
            }
        }
        .onDisappear { store.save() }
        .onReceive(Timer.publish(every: 1800, on: .main, in: .common).autoconnect()) { _ in
            store.archiveExpiredTodos()
            // 应用长期开着也能拿到新版本提示（自身还有 1 小时的间隔约束）
            UpdateChecker.shared.checkOnLaunch()
        }
    }

    /// 内容区：记事本 / 看板
    @ViewBuilder
    private var detailPane: some View {
        VStack(spacing: 0) {
            UpdateBanner()
            if activeSelection == .notes {
                NotesView()
                    .environmentObject(store)
            } else {
                todoPane
            }
        }
    }

    private var todoPane: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            if activeSelection != .archived {
                addBar
                Divider()
            }
            listArea
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            scopeTitleView
            Text(scopeSubtitle)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            if timeFilter == .week || timeFilter == .month {
                dateNav
            }
            if activeSelection == .all || activeSelection == .archived {
                projectFilterButton
            }
            filterButton
            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("搜索", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .frame(width: 100)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    /// 顶部标题：项目视图下双击标题可重命名项目
    @ViewBuilder
    private var scopeTitleView: some View {
        if let projectID = scopedProjectID {
            if isRenamingProject {
                TextField("项目名称", text: $projectNameDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 180)
                    .focused($focusTarget, equals: .projectName)
                    .onSubmit { commitProjectRename(projectID) }
                    .onExitCommand { cancelProjectRename() }
                    .onChange(of: focusTarget) { _, target in
                        if target != .projectName && isRenamingProject {
                            commitProjectRename(projectID)
                        }
                    }
            } else {
                Text(scopeTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { beginProjectRename(projectID) }
                    .help("双击重命名项目")
            }
        } else {
            Text(scopeTitle)
                .font(.system(size: 15, weight: .semibold))
        }
    }

    private func beginProjectRename(_ id: UUID) {
        projectNameDraft = store.projectName(for: id)
        isRenamingProject = true
        // 让输入框先渲染出来再聚焦
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            focusTarget = .projectName
        }
    }

    private func commitProjectRename(_ id: UUID) {
        let trimmed = projectNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            store.renameProject(id, to: trimmed)
        }
        isRenamingProject = false
        focusTarget = nil
    }

    private func cancelProjectRename() {
        isRenamingProject = false
        focusTarget = nil
    }

    private var filterButton: some View {
        Menu {
            ForEach(TimeFilter.allCases) { filter in
                Button {
                    timeFilter = filter
                    if filter == .week || filter == .month { anchor = Date() }
                } label: {
                    if timeFilter == filter {
                        Label(filter.title, systemImage: "checkmark")
                    } else {
                        Text(filter.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: timeFilter.symbol)
                    .font(.system(size: 10))
                Text(timeFilter.title)
                    .font(.system(size: 11))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.10)))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("按时间筛选")
    }

    /// 归档视图：按项目筛选（位于时间筛选左侧）
    private var projectFilterButton: some View {
        Menu {
            Button {
                projectFilter = .all
            } label: {
                if projectFilter == .all {
                    Label("全部项目", systemImage: "checkmark")
                } else {
                    Text("全部项目")
                }
            }
            Button {
                projectFilter = .unclassified
            } label: {
                if projectFilter == .unclassified {
                    Label("未分类", systemImage: "checkmark")
                } else {
                    Text("未分类")
                }
            }
            if !store.orderedProjects().isEmpty {
                Divider()
            }
            ForEach(store.orderedProjects()) { project in
                Button {
                    projectFilter = .project(project.id)
                } label: {
                    if projectFilter == .project(project.id) {
                        Label(project.name, systemImage: "checkmark")
                    } else {
                        Text(project.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "folder")
                    .font(.system(size: 10))
                Text(projectFilterTitle)
                    .font(.system(size: 11))
            }
            .foregroundStyle(projectFilter == .all ? Color.secondary : Color.accentColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5)
                .fill(Color.secondary.opacity(projectFilter == .all ? 0.10 : 0.18)))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("按项目筛选")
    }

    private var projectFilterTitle: String {
        switch projectFilter {
        case .all: return "全部项目"
        case .unclassified: return "未分类"
        case .project(let id): return store.projectName(for: id)
        }
    }

    private var dateNav: some View {
        HStack(spacing: 2) {
            Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                .help("上一周期")
            Text(anchorTitle)
                .font(.system(size: 12).monospacedDigit())
                .frame(minWidth: 78)
            Button { shift(1) } label: { Image(systemName: "chevron.right") }
                .help("下一周期")
            if !isCurrentPeriod {
                Button("今天") { anchor = Date() }
                    .buttonStyle(.link)
                    .font(.system(size: 12))
            }
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
    }

    private var addBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.tint)
            TextField("添加待办，回车保存", text: $newTitle)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($focusTarget, equals: .newTitle)
                .onSubmit(addTodo)
            projectPicker
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }

    /// 归属项目：项目视图下固定为当前项目，其余情况可自由切换（默认为默认项目）
    @ViewBuilder
    private var projectPicker: some View {
        if isProjectScoped {
            Text(store.projectName(for: scopedProjectID))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.secondary.opacity(0.12)))
                .help(targetProjectHelp)
        } else {
            Menu {
                Button("未分类") { newProjectID = nil }
                Divider()
                ForEach(store.orderedProjects()) { project in
                    Button(project.isDefault ? "★ \(project.name)" : project.name) {
                        newProjectID = project.id
                    }
                }
            } label: {
                Text(newProjectID == nil ? "未分类" : store.projectName(for: newProjectID))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.secondary.opacity(0.12)))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(targetProjectHelp)
        }
    }

    /// 新建卡片的归属提示
    private var targetProjectHelp: String {
        "新建卡片归属「\(store.projectName(for: targetProjectID))」"
    }

    /// 当前面板的「展示持续事项」开关绑定（每个面板各自记忆）
    private var showContinuousBinding: Binding<Bool> {
        let key = activeSelection
        return Binding(
            get: { showContinuousByPanel[key] ?? defaultShowContinuous(for: key) },
            set: { showContinuousByPanel[key] = $0 }
        )
    }

    /// 各面板的默认展示策略：「全部待办」默认不展示持续事项
    private func defaultShowContinuous(for panel: SidebarSelection) -> Bool {
        if case .all = panel { return false }
        return true
    }

    @ViewBuilder
    private var listArea: some View {
        Group {
            if activeSelection == .archived {
                if filteredTodos.isEmpty {
                    if hasArchivedFilter {
                        ContentUnavailableView("没有符合条件的归档事项",
                                               systemImage: "line.3.horizontal.decrease.circle",
                                               description: Text("调整顶部的时间筛选或项目筛选"))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ContentUnavailableView("暂无归档", systemImage: "archivebox",
                                               description: Text("已完成的事项会自动归档到这里，可随时恢复"))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    ArchivedView(items: filteredTodos)
                        .environmentObject(store)
                }
            } else if filteredTodos.isEmpty {
                ContentUnavailableView("暂无待办", systemImage: "checklist",
                                       description: Text("在上方输入框添加任务，或调整筛选条件"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                BoardView(items: filteredTodos,
                         onOpen: openDetail,
                         showContinuous: showContinuousBinding)
                    .environmentObject(store)
            }
        }
        .overlay(alignment: .bottom) {
            // 仅在拖拽卡片时显示删除托盘；托盘常驻视图树，保证拖拽时能被注册为放置目标
            DeleteTray()
                .environmentObject(store)
                .padding(.bottom, 12)
                .opacity(store.isDraggingCard ? 1 : 0)
                .allowsHitTesting(store.isDraggingCard)
                .animation(.easeOut(duration: 0.15), value: store.isDraggingCard)
        }
        .modifier(DragSessionObserver { active in
            if active { store.beginCardDrag() } else { store.endCardDrag() }
        })
    }

    @ViewBuilder
    private var toastView: some View {
        if let toast = store.toast {
            HStack(spacing: 10) {
                Text(toast.text)
                if let title = toast.actionTitle {
                    Button(title) {
                        toast.action?()
                        store.dismissToast()
                    }
                    .buttonStyle(.link)
                }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.3)))
            .shadow(radius: 8, y: 3)
            .padding(.bottom, 46)
            .transition(.opacity)
        }
    }

    private var activeSelection: SidebarSelection {
        selection ?? .all
    }

    /// 当前是否处于某个项目（项目 / 未分类）视图中
    private var isProjectScoped: Bool {
        switch activeSelection {
        case .project, .unclassified: return true
        case .all, .archived, .notes: return false
        }
    }

    /// 项目视图下新增待办归属的项目（未分类视图为 nil）
    private var scopedProjectID: UUID? {
        if case .project(let id) = activeSelection { return id }
        return nil
    }

    /// 新建卡片归属的项目：项目 / 未分类视图取当前视图，其余情况取用户选择（默认为默认项目）
    private var targetProjectID: UUID? {
        if isProjectScoped { return scopedProjectID }
        return newProjectID
    }

    private var scopeTitle: String {
        switch activeSelection {
        case .all: return "全部待办"
        case .project(let id): return store.projectName(for: id)
        case .unclassified: return "未分类"
        case .archived: return "归档"
        case .notes: return "记事本"
        }
    }

    private var scopeSubtitle: String {
        switch activeSelection {
        case .all: return "\(store.todos.filter { !$0.isArchived }.count) 项"
        case .project(let id): return "\(store.count(for: id)) 项"
        case .unclassified: return "\(store.count(for: nil)) 项"
        case .archived: return archivedSubtitle
        case .notes: return "\(store.notes.count) 篇"
        }
    }

    /// 归档视图：有筛选时显示「命中 / 总数」
    private var archivedSubtitle: String {
        let total = store.archivedCount()
        let shown = filteredTodos.count
        return shown == total ? "\(total) 项" : "\(shown) / \(total) 项"
    }

    /// 是否处于筛选状态（归档视图）
    private var hasArchivedFilter: Bool {
        timeFilter != .all || projectFilter != .all
    }

    /// 当前是否停留在当前周期（决定是否显示「今天」）
    private var isCurrentPeriod: Bool {
        switch timeFilter {
        case .month:
            return DateHelper.startOfMonth(anchor) == DateHelper.startOfMonth(Date())
        case .week:
            return DateHelper.startOfWeek(anchor, firstWeekday: store.settings.firstWeekday)
                == DateHelper.startOfWeek(Date(), firstWeekday: store.settings.firstWeekday)
        default:
            return true
        }
    }

    private var anchorTitle: String {
        if timeFilter == .month {
            return DateHelper.monthTitle(anchor)
        }
        let (start, _) = DateHelper.workWeek(anchor, firstWeekday: store.settings.firstWeekday)
        let lastDay = start.addingTimeInterval(4 * 86400)
        return "\(DateHelper.md(start)) - \(DateHelper.md(lastDay))"
    }

    private func shift(_ direction: Int) {
        if timeFilter == .month {
            anchor = DateHelper.addMonths(anchor, direction)
        } else {
            anchor = DateHelper.addWeeks(anchor, direction)
        }
    }

    private var filteredTodos: [TodoItem] {
        var items = store.todos

        // 归档视图只显示已归档事项；其它视图隐藏归档事项
        if activeSelection == .archived {
            items = items.filter { $0.isArchived }
        } else {
            items = items.filter { !$0.isArchived }
        }

        switch timeFilter {
        case .all:
            break
        case .today:
            items = items.filter { DateHelper.calendar.isDateInToday($0.date) }
        case .week:
            let start = DateHelper.startOfWeek(anchor, firstWeekday: store.settings.firstWeekday)
            let end = DateHelper.endOfWeek(anchor, firstWeekday: store.settings.firstWeekday)
            items = items.filter { $0.date >= start && $0.date < end }
        case .month:
            let start = DateHelper.startOfMonth(anchor)
            let end = DateHelper.endOfMonth(anchor)
            items = items.filter { $0.date >= start && $0.date < end }
        }

        switch activeSelection {
        case .all:
            break
        case .project(let id):
            items = items.filter { $0.projectID == id }
        case .unclassified:
            items = items.filter { $0.projectID == nil }
        case .archived:
            break
        case .notes:
            items = []
        }

        // 顶栏项目筛选（全部待办 / 归档视图）
        if activeSelection == .all || activeSelection == .archived {
            switch projectFilter {
            case .all:
                break
            case .unclassified:
                items = items.filter { $0.projectID == nil }
            case .project(let id):
                items = items.filter { $0.projectID == id }
            }
        }

        if !searchText.isEmpty {
            items = items.filter {
                $0.title.localizedCaseInsensitiveContains(searchText)
                    || $0.note.localizedCaseInsensitiveContains(searchText)
            }
        }
        return sorted(items)
    }

    private func sorted(_ items: [TodoItem]) -> [TodoItem] {
        items.sorted { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date > rhs.date }
            return lhs.createdAt > rhs.createdAt
        }
    }

    private func openDetail(_ item: TodoItem) {
        detailTarget = DetailTarget(id: item.id)
    }

    private func addTodo() {
        store.addTodo(title: newTitle,
                      projectID: targetProjectID,
                      date: DateHelper.startOfDay(Date()))
        newTitle = ""
    }

    /// 切换视图时同步新建卡片的归属项目：项目视图固定当前项目，其余视图回到默认项目
    private func syncTargetProject() {
        if isProjectScoped {
            newProjectID = scopedProjectID
        } else if activeSelection != .archived {
            newProjectID = store.defaultProject()?.id
        }
    }
}

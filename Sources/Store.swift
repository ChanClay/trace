import Foundation
import Combine
import SwiftUI
import AppKit

@MainActor
final class AppStore: ObservableObject {
    @Published var todos: [TodoItem] = []
    @Published var projects: [Project] = []
    @Published var settings = AppSettings()
    @Published var activeSheet: ActiveSheet?
    @Published var toast: ToastMessage?
    /// 是否正在拖拽卡片（拖拽期间才显示底部删除托盘）
    @Published var isDraggingCard = false
    /// Markdown 笔记（记事本），最新的在最前
    @Published var notes: [MarkdownNote] = []
    /// 记事本里当前选中的笔记
    @Published var activeNoteID: UUID?

    private let fileURL: URL
    /// 应用数据目录（data.json 与记事本图片都放在这里）
    private(set) var dataDirectory: URL
    private var pendingRestore: [(index: Int, item: TodoItem)] = []
    private var dragWatchTask: Task<Void, Never>?
    /// 笔记输入时延迟落盘，避免每次按键都写整个文件
    private var pendingSave: DispatchWorkItem?

    struct ToastMessage: Identifiable, Equatable {
        let id = UUID()
        let text: String
        var actionTitle: String?
        var action: (() -> Void)?

        static func == (lhs: ToastMessage, rhs: ToastMessage) -> Bool {
            lhs.id == rhs.id
        }
    }

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Trace", isDirectory: true)
        let legacyDir = base.appendingPathComponent("AIReport", isDirectory: true)
        // 旧版本数据目录迁移
        if !FileManager.default.fileExists(atPath: dir.path),
           FileManager.default.fileExists(atPath: legacyDir.path) {
            try? FileManager.default.moveItem(at: legacyDir, to: dir)
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        dataDirectory = dir
        fileURL = dir.appendingPathComponent("data.json")
        load()
        // 关机 / 注销 / 退出时把还没落盘的输入（如记事本延迟保存）立刻写入
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                               object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.save() }
        }
    }

    // MARK: - 持久化

    struct Payload: Codable {
        var todos: [TodoItem]
        var projects: [Project]
        var settings: AppSettings
        var notes: [MarkdownNote] = []

        init(todos: [TodoItem], projects: [Project], settings: AppSettings, notes: [MarkdownNote] = []) {
            self.todos = todos
            self.projects = projects
            self.settings = settings
            self.notes = notes
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            todos = try container.decodeIfPresent([TodoItem].self, forKey: .todos) ?? []
            projects = try container.decodeIfPresent([Project].self, forKey: .projects) ?? []
            settings = try container.decodeIfPresent(AppSettings.self, forKey: .settings) ?? AppSettings()
            notes = try container.decodeIfPresent([MarkdownNote].self, forKey: .notes) ?? []
        }
    }

    func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            seedDefaults()
            save()
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let payload = try? decoder.decode(Payload.self, from: data) else {
            seedDefaults()
            save()
            return
        }
        todos = payload.todos
        projects = payload.projects
        settings = payload.settings
        notes = payload.notes
        if activeNoteID == nil || !notes.contains(where: { $0.id == activeNoteID }) {
            activeNoteID = notes.first?.id
        }
        if projects.isEmpty { seedDefaults() }
        migrateSettings()
    }

    func save() {
        pendingSave?.cancel()
        pendingSave = nil
        let payload = Payload(todos: todos, projects: projects, settings: settings, notes: notes)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(payload) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    /// 输入过程中的延迟保存（0.5 秒内的连续编辑只写一次文件）
    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.pendingSave = nil
            self?.save()
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func seedDefaults() {
        if projects.isEmpty {
            projects = [
                Project(name: "默认项目", order: 0),
                Project(name: "示例项目", order: 1)
            ]
        }
        if notes.isEmpty {
            let sample = MarkdownNote(title: "Markdown 示例", text: Self.sampleNote)
            notes = [sample]
            if activeNoteID == nil { activeNoteID = sample.id }
        }
    }

    /// 旧版本默认「周六起算 + 实际条目范围」，迁移为「周一起算 + 工作周（周一~周五）」
    private func migrateSettings() {
        if settings.firstWeekday == 7 && settings.weekRangeMode == .actual {
            settings.firstWeekday = 2
            settings.weekRangeMode = .workweek
        }
        // 规范化存档，补齐新增设置项
        save()
    }

    // MARK: - 待办操作

    func addTodo(title: String,
                 projectID: UUID?,
                 date: Date,
                 status: TodoStatus = .todo,
                 isContinuous: Bool = false,
                 note: String = "") {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var item = TodoItem(title: trimmed,
                            projectID: projectID,
                            date: DateHelper.startOfDay(date),
                            status: status,
                            note: note,
                            isContinuous: isContinuous)
        if status == .done { item.completedAt = Date() }
        todos.append(item)
        save()
    }

    func update(_ item: TodoItem) {
        guard let index = todos.firstIndex(where: { $0.id == item.id }) else { return }
        todos[index] = item
        save()
    }

    func toggle(_ item: TodoItem) {
        guard let index = todos.firstIndex(where: { $0.id == item.id }) else { return }
        todos[index].status = todos[index].status == .done ? .todo : .done
        todos[index].completedAt = todos[index].status == .done ? Date() : nil
        save()
    }

    /// 标记 / 取消持续事项（持续事项每期周报 / 月报都会收录）
    func setContinuous(_ item: TodoItem, _ value: Bool) {
        guard let index = todos.firstIndex(where: { $0.id == item.id }) else { return }
        guard todos[index].isContinuous != value else { return }
        todos[index].isContinuous = value
        save()
    }

    func toggleContinuous(_ item: TodoItem) {
        setContinuous(item, !item.isContinuous)
    }

    func delete(_ item: TodoItem) {
        todos.removeAll { $0.id == item.id }
        save()
    }

    func delete(ids: Set<UUID>) {
        todos.removeAll { ids.contains($0.id) }
        save()
    }

    /// 拖拽删除：先删除，再给一次撤销机会
    func deleteWithUndo(_ items: [TodoItem]) {
        let ids = Set(items.map(\.id))
        let snapshot = todos.enumerated()
            .filter { ids.contains($0.element.id) }
            .map { ($0.offset, $0.element) }
        guard !snapshot.isEmpty else { return }
        todos.removeAll { ids.contains($0.id) }
        pendingRestore = snapshot
        save()
        showToast("已删除 \(snapshot.count) 条待办", actionTitle: "撤销") { [weak self] in
            self?.restorePending()
        }
    }

    func restorePending() {
        guard !pendingRestore.isEmpty else { return }
        for (index, item) in pendingRestore.sorted(by: { $0.0 < $1.0 }) {
            todos.insert(item, at: min(index, todos.count))
        }
        pendingRestore = []
        save()
        showToast("已恢复")
    }

    // MARK: - 归档

    /// 已完成事项自动归档（持续事项不参与自动归档）
    /// - 按天：完成时间超过设定天数（默认 30 天 ≈ 一个月）
    /// - 按自然月：进入下一个自然月后，上个月完成的事项归档
    func archiveExpiredTodos() {
        guard settings.autoArchive else { return }
        let now = Date()
        var cutoff: Date? = nil
        switch settings.archiveRule {
        case .afterDays:
            guard settings.archiveAfterDays > 0 else { return }
            cutoff = now.addingTimeInterval(-Double(settings.archiveAfterDays) * 86400)
        case .byMonth:
            break
        }
        // 当前自然月的起点：早于它的都属于「上个月」，按自然月规则需归档
        let currentMonthStart = DateHelper.startOfMonth(now)
        var changed = false
        for index in todos.indices {
            let item = todos[index]
            guard item.archivedAt == nil, item.status == .done, !item.isContinuous else { continue }
            let reference = item.completedAt ?? item.date
            let expired: Bool
            switch settings.archiveRule {
            case .afterDays:
                expired = reference < (cutoff ?? now)
            case .byMonth:
                expired = reference < currentMonthStart
            }
            if expired {
                todos[index].archivedAt = now
                changed = true
            }
        }
        if changed { save() }
    }

    func archive(_ item: TodoItem) {
        guard let index = todos.firstIndex(where: { $0.id == item.id }) else { return }
        todos[index].archivedAt = Date()
        save()
    }

    func restore(_ item: TodoItem) {
        guard let index = todos.firstIndex(where: { $0.id == item.id }) else { return }
        todos[index].archivedAt = nil
        save()
    }

    /// 批量恢复归档事项
    func restore(ids: Set<UUID>) {
        var restored = 0
        for index in todos.indices where ids.contains(todos[index].id) {
            guard todos[index].archivedAt != nil else { continue }
            todos[index].archivedAt = nil
            restored += 1
        }
        guard restored > 0 else { return }
        save()
        showToast("已恢复 \(restored) 项")
    }

    func archivedCount() -> Int {
        todos.filter { $0.isArchived }.count
    }

    /// 拖拽落位：把待办移动到指定状态（同时解除归档）
    func move(ids: [String], to status: TodoStatus) {
        for raw in ids {
            guard let uuid = UUID(uuidString: raw) else { continue }
            guard let index = todos.firstIndex(where: { $0.id == uuid }) else { continue }
            todos[index].status = status
            if status == .done {
                if todos[index].completedAt == nil { todos[index].completedAt = Date() }
            } else {
                todos[index].completedAt = nil
            }
            todos[index].archivedAt = nil
        }
        save()
    }

    /// 参与报表的待办（归档项是否计入由设置决定；私有项目一律不计入）
    func reportTodos() -> [TodoItem] {
        let privateIDs = privateProjectIDs()
        return todos.filter { item in
            if let projectID = item.projectID, privateIDs.contains(projectID) { return false }
            return settings.includeArchivedInReport || !item.isArchived
        }
    }

    func binding(for id: UUID) -> Binding<TodoItem> {
        Binding(
            get: { [weak self] in
                self?.todos.first(where: { $0.id == id }) ?? TodoItem(title: "", date: Date())
            },
            set: { [weak self] newValue in
                guard let self, let index = self.todos.firstIndex(where: { $0.id == id }) else { return }
                self.todos[index] = newValue
                self.save()
            }
        )
    }

    // MARK: - 项目

    /// 新建项目：始终追加到末尾，不改动已有项目的顺序
    func addProject(name: String, isPrivate: Bool = false) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let order = (projects.map(\.order).max() ?? -1) + 1
        projects.append(Project(name: trimmed, order: order, isPrivate: isPrivate))
        save()
    }

    /// 项目设置：同时更新名称与私有属性
    func updateProject(_ id: UUID, name: String, isPrivate: Bool) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = projects.firstIndex(where: { $0.id == id }) else { return }
        projects[index].name = trimmed
        projects[index].isPrivate = isPrivate
        save()
    }

    func renameProject(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = projects.firstIndex(where: { $0.id == id }) else { return }
        projects[index].name = trimmed
        save()
    }

    func deleteProject(_ id: UUID) {
        projects.removeAll { $0.id == id }
        for index in todos.indices where todos[index].projectID == id {
            todos[index].projectID = nil
        }
        save()
    }

    func moveProject(_ id: UUID, offset: Int) {
        let sorted = projects.sorted { $0.order < $1.order }
        guard let index = sorted.firstIndex(where: { $0.id == id }) else { return }
        let target = index + offset
        guard sorted.indices.contains(target) else { return }
        let moved = sorted[index]
        let other = sorted[target]
        projects = projects.map { project -> Project in
            var project = project
            if project.id == moved.id { project.order = other.order }
            if project.id == other.id { project.order = moved.order }
            return project
        }
        save()
    }

    /// 拖拽排序：把项目按新的顺序重排 order
    func moveProjects(from offsets: IndexSet, to destination: Int) {
        var sorted = projects.sorted { $0.order < $1.order }
        guard !offsets.isEmpty, offsets.allSatisfy(sorted.indices.contains) else { return }
        sorted.move(fromOffsets: offsets, toOffset: min(max(destination, 0), sorted.count))
        for (index, project) in sorted.enumerated() {
            if let idx = projects.firstIndex(where: { $0.id == project.id }) {
                projects[idx].order = index
            }
        }
        save()
    }

    func projectName(for id: UUID?) -> String {
        guard let id else { return "未分类" }
        return projects.first(where: { $0.id == id })?.name ?? "未分类"
    }

    func orderedProjects() -> [Project] {
        projects.sorted { $0.order < $1.order }
    }

    func count(for projectID: UUID?) -> Int {
        todos.filter { $0.projectID == projectID && !$0.isArchived }.count
    }

    // MARK: - 拖拽状态

    /// 开始拖拽卡片：显示底部删除托盘
    func beginCardDrag() {
        isDraggingCard = true
        dragWatchTask?.cancel()
        // 轮询鼠标按键：拖拽结束（松开左键）后隐藏托盘
        dragWatchTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled, let self else { return }
                if NSEvent.pressedMouseButtons & 1 == 0 {
                    self.endCardDrag()
                    return
                }
            }
        }
    }

    /// 结束拖拽卡片：隐藏底部删除托盘
    func endCardDrag() {
        dragWatchTask?.cancel()
        dragWatchTask = nil
        isDraggingCard = false
    }

    // MARK: - 项目默认属性

    /// 显式指定的默认项目（未设置时为 nil）
    var defaultProjectID: UUID? {
        projects.first(where: { $0.isDefault })?.id
    }

    /// 生效的默认项目：优先使用被标记为默认的项目，否则回落到第一个项目
    func defaultProject() -> Project? {
        if let explicit = projects.first(where: { $0.isDefault }) { return explicit }
        return orderedProjects().first
    }

    /// 设定默认项目（传 nil 表示取消）；不会改变任何项目的顺序
    func setDefaultProject(_ id: UUID?) {
        for index in projects.indices {
            projects[index].isDefault = (id != nil && projects[index].id == id)
        }
        save()
    }

    func project(with id: UUID?) -> Project? {
        guard let id else { return nil }
        return projects.first(where: { $0.id == id })
    }

    /// 私有项目 ID 集合（私有项目不纳入周报 / 月报统计）
    func privateProjectIDs() -> Set<UUID> {
        Set(projects.filter { $0.isPrivate }.map(\.id))
    }

    /// 某个项目是否为私有项目（未分类视为非私有）
    func isPrivateProject(_ id: UUID?) -> Bool {
        project(with: id)?.isPrivate ?? false
    }

    // MARK: - 记事本（Markdown 笔记）

    /// 当前查看的笔记：优先选中的那篇，否则回落到第一篇
    var activeNote: MarkdownNote? {
        if let activeNoteID, let note = notes.first(where: { $0.id == activeNoteID }) { return note }
        return notes.first
    }

    func note(with id: UUID) -> MarkdownNote? {
        notes.first(where: { $0.id == id })
    }

    @discardableResult
    func addNote(title: String = NoteDefaults.untitledTitle, text: String = "") -> UUID {
        let note = MarkdownNote(title: title, text: text)
        notes.insert(note, at: 0)
        activeNoteID = note.id
        save()
        return note.id
    }

    func updateNoteTitle(_ id: UUID, title: String) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].title != title else { return }
        notes[index].title = title
        scheduleSave()
    }

    func updateNoteText(_ id: UUID, text: String) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].text != text else { return }
        notes[index].text = text
        notes[index].updatedAt = Date()
        // 标题仍是默认值时，跟随正文第一行自动命名
        if notes[index].title.isEmpty || notes[index].title == NoteDefaults.untitledTitle {
            if let derived = Self.title(fromMarkdown: text) {
                notes[index].title = derived
            }
        }
        scheduleSave()
    }

    /// 删除笔记：给一次撤销机会
    func deleteNote(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        let removed = notes.remove(at: index)
        if activeNoteID == id { activeNoteID = notes.first?.id }
        save()
        showToast("已删除「\(removed.title)」", actionTitle: "撤销") { [weak self] in
            guard let self else { return }
            self.notes.insert(removed, at: min(index, self.notes.count))
            self.activeNoteID = removed.id
            self.save()
            self.showToast("已恢复笔记")
        }
    }

    /// 从磁盘导入 Markdown 文件为一篇新笔记
    @discardableResult
    func importNote(from url: URL) -> UUID? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let name = url.deletingPathExtension().lastPathComponent
        let note = MarkdownNote(title: name.isEmpty ? NoteDefaults.untitledTitle : name,
                                text: text,
                                basePath: url.deletingLastPathComponent().path)
        notes.insert(note, at: 0)
        activeNoteID = note.id
        save()
        return note.id
    }

    /// 在笔记末尾追加一段 Markdown（例如插入图片）
    func insertMarkdown(_ snippet: String, into id: UUID) {
        guard let note = note(with: id) else { return }
        var text = note.text
        if text.isEmpty {
            text = snippet + "\n"
        } else if text.hasSuffix("\n\n") {
            text += snippet + "\n"
        } else if text.hasSuffix("\n") {
            text += "\n" + snippet + "\n"
        } else {
            text += "\n\n" + snippet + "\n"
        }
        updateNoteText(id, text: text)
    }

    /// 把一张图片复制到数据目录的 images/ 下，返回可直接写进 Markdown 的相对路径
    @discardableResult
    func importImage(from url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return importImage(data: data, fileExtension: url.pathExtension)
    }

    /// 粘贴 / 拖拽进来、只拿到图片数据的导入
    @discardableResult
    func importImage(data: Data, fileExtension: String) -> String? {
        let images = dataDirectory.appendingPathComponent("images", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)) != nil else {
            return nil
        }
        let ext = fileExtension.isEmpty ? "png" : fileExtension.lowercased()
        let name = "\(Self.fileStamp()).\(ext)"
        let destination = images.appendingPathComponent(name)
        guard (try? data.write(to: destination)) != nil else { return nil }
        return "images/\(name)"
    }

    /// 图片解析的候选目录：笔记来源目录优先，其次是应用数据目录（「插入图片」的存放处）
    func imageSearchDirectories(for note: MarkdownNote?) -> [URL] {
        var directories: [URL] = []
        if let basePath = note?.basePath, !basePath.isEmpty {
            directories.append(URL(fileURLWithPath: basePath, isDirectory: true))
        }
        directories.append(dataDirectory)
        return directories
    }

    private static func fileStamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let suffix = UUID().uuidString.prefix(6).lowercased()
        return "\(formatter.string(from: Date()))-\(suffix)"
    }

    func noteTitleBinding(_ id: UUID) -> Binding<String> {
        Binding(
            get: { [weak self] in self?.note(with: id)?.title ?? "" },
            set: { [weak self] in self?.updateNoteTitle(id, title: $0) }
        )
    }

    func noteTextBinding(_ id: UUID) -> Binding<String> {
        Binding(
            get: { [weak self] in self?.note(with: id)?.text ?? "" },
            set: { [weak self] in self?.updateNoteText(id, text: $0) }
        )
    }

    /// 从正文提取标题：取第一个有内容的行，去掉标题 / 列表标记
    private static func title(fromMarkdown text: String) -> String? {
        for raw in text.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("```") || line.hasPrefix(">") || line.hasPrefix("|") { return nil }
            while let first = line.first, "#-*+>\t ".contains(first) {
                line.removeFirst()
            }
            line = line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            return String(line.prefix(40))
        }
        return nil
    }

    /// 首次启动时放进记事本的示例内容
    private static let sampleNote = """
    # Markdown 记事本

    在这里写 Markdown，右侧实时预览。代码块右上角有「复制」按钮；顶部的「复制全文」可以一次取走整篇源码。

    ## 常用语法

    - **加粗**、*斜体*、`行内代码`
    - [链接](https://www.markdownguide.org)
    - 任务列表：
      - [x] 支持标题、列表、引用、表格
      - [ ] 写下你的第一条笔记

    > 引用块用 `>` 开头。

    ## 代码块（一键复制）

    ```swift
    let greeting = "Hello, Trace"
    print(greeting)
    ```

    ## 表格

    | 语法 | 说明 |
    | --- | --- |
    | `#` | 标题 |
    | `-` | 列表 |
    | `>` | 引用 |

    ## 图片

    点顶部「插入图片」，或复制一张图片 / 截图后直接 Cmd+V 粘贴、把图片文件拖进编辑器，图片都会存进应用数据目录的 images/ 下并自动插入引用；也可以直接写网络图片：

    ![网络图片示例](https://upload.wikimedia.org/wikipedia/commons/thumb/4/48/Markdown-mark.svg/240px-Markdown-mark.svg.png)

    ---

    也可以点「打开」导入磁盘上已有的 .md 文件，或把当前笔记「另存为」导出。
    """

    // MARK: - 提示

    func showToast(_ text: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        toast = ToastMessage(text: text, actionTitle: actionTitle, action: action)
        let message = toast
        let duration: TimeInterval = action == nil ? 2 : 6
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            if self?.toast == message { self?.toast = nil }
        }
    }

    func dismissToast() {
        toast = nil
    }
}

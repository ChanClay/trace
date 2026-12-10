import Foundation

enum ReportBuilder {
    // MARK: - 数据结构

    /// 报表的一段（一个时间区间），内部按项目分组
    struct ReportSection {
        var title: String
        var groups: [(name: String, items: [TodoItem])]
    }

    // MARK: - 组装

    /// 按周生成若干段
    static func weekSections(weeks: [Date],
                             todos: [TodoItem],
                             projects: [Project],
                             settings: AppSettings) -> [ReportSection] {
        weeks.sorted().compactMap { weekStart in
            let start = DateHelper.startOfWeek(weekStart, firstWeekday: settings.firstWeekday)
            let end = DateHelper.endOfWeek(weekStart, firstWeekday: settings.firstWeekday)
            var items = itemsInWindow(todos, start: start, end: end)
            items = filterForReport(items, settings: settings)
            guard !items.isEmpty else { return nil }
            return ReportSection(
                title: weekRange(items: items, start: start, end: end, mode: settings.weekRangeMode),
                groups: groupedByProject(items, projects: projects)
            )
        }
    }

    /// 自定义区间生成一段
    static func rangeSection(start: Date,
                             end: Date,
                             todos: [TodoItem],
                             projects: [Project],
                             settings: AppSettings) -> ReportSection? {
        let s = DateHelper.startOfDay(start)
        let e = DateHelper.endOfDay(end)
        guard e >= s else { return nil }
        var items = itemsInWindow(todos, start: s, end: e, inclusiveEnd: true)
        items = filterForReport(items, settings: settings)
        guard !items.isEmpty else { return nil }
        return ReportSection(
            title: "\(DateHelper.md(s))-\(DateHelper.md(e))",
            groups: groupedByProject(items, projects: projects)
        )
    }

    // MARK: - Markdown 输出

    static func markdown(for sections: [ReportSection]) -> String {
        sections.map { section in
            var lines: [String] = ["## \(section.title)", ""]
            for group in section.groups {
                lines.append("### \(group.name)")
                for item in group.items {
                    lines.append("- \(cleanTitle(item.title))")
                }
                lines.append("")
            }
            while lines.last?.isEmpty == true { lines.removeLast() }
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n---\n\n")
    }

    /// 生成单周的 markdown 片段（不含分隔线），无内容时返回 nil
    static func weekBlock(weekStart: Date,
                          todos: [TodoItem],
                          projects: [Project],
                          settings: AppSettings) -> String? {
        let sections = weekSections(weeks: [weekStart], todos: todos, projects: projects, settings: settings)
        guard !sections.isEmpty else { return nil }
        return markdown(for: sections)
    }

    /// 多周拼接成完整周报文档（参考 week.md 的 --- 分隔格式）
    static func fullWeekDocument(weeks: [Date],
                                 todos: [TodoItem],
                                 projects: [Project],
                                 settings: AppSettings) -> String {
        markdown(for: weekSections(weeks: weeks, todos: todos, projects: projects, settings: settings))
    }

    /// 自定义时间区间的 markdown 片段
    static func rangeBlock(start: Date,
                           end: Date,
                           todos: [TodoItem],
                           projects: [Project],
                           settings: AppSettings) -> String? {
        guard let section = rangeSection(start: start, end: end, todos: todos, projects: projects, settings: settings) else {
            return nil
        }
        return markdown(for: [section])
    }

    private static func weekRange(items: [TodoItem], start: Date, end: Date, mode: WeekRangeMode) -> String {
        let weekStart = DateHelper.md(start)
        let weekEnd = DateHelper.md(end.addingTimeInterval(-1))
        let workWeekEnd = DateHelper.md(start.addingTimeInterval(4 * 86400))
        switch mode {
        case .full:
            return "\(weekStart)-\(weekEnd)"
        case .workweek:
            return "\(weekStart)-\(workWeekEnd)"
        case .actual:
            // 进行中的持续事项不参与范围计算，避免标题被拉长到远古日期
            let days = items.filter { !$0.isOngoingContinuous }.map { DateHelper.startOfDay(reportDate(for: $0)) }
            guard let min = days.min(), let max = days.max() else { return "\(weekStart)-\(workWeekEnd)" }
            if min == max { return "\(weekStart)-\(workWeekEnd)" }
            return "\(DateHelper.md(min))-\(DateHelper.md(max))"
        }
    }

    // MARK: - 分组

    static func groupedByProject(_ items: [TodoItem], projects: [Project]) -> [(name: String, items: [TodoItem])] {
        var groups: [(name: String, items: [TodoItem])] = []
        let known = Set(projects.map(\.id))
        for project in projects.sorted(by: { $0.order < $1.order }) {
            let groupItems = items
                .filter { $0.projectID == project.id }
                .sorted(by: sortByDateThenCreated)
            if !groupItems.isEmpty { groups.append((project.name, groupItems)) }
        }
        let others = items
            .filter { item in item.projectID == nil || !known.contains(item.projectID!) }
            .sorted(by: sortByDateThenCreated)
        if !others.isEmpty { groups.append(("其他", others)) }
        return groups
    }

    static func sortByDateThenCreated(_ lhs: TodoItem, _ rhs: TodoItem) -> Bool {
        if lhs.date != rhs.date { return lhs.date < rhs.date }
        return lhs.createdAt < rhs.createdAt
    }

    // MARK: - 月报（本地模板）

    static func monthlySummary(todos: [TodoItem],
                                projects: [Project],
                                settings: AppSettings,
                                month: Date) -> String {
        let start = DateHelper.startOfMonth(month)
        let end = DateHelper.endOfMonth(month)
        var items = itemsInWindow(todos, start: start, end: end)
        items = filterForReport(items, settings: settings)
        guard !items.isEmpty else { return "本月暂无工作记录。" }

        let groups = groupedByProject(items, projects: projects)
        let names = groups.map(\.name)

        var sentences: [String] = []
        let countText = "\(items.count) 项"
        switch names.count {
        case 1:
            sentences.append("本月主要围绕\(names[0])这一条线推进工作，共记录\(countText)任务。")
        case 2:
            sentences.append("本月主要围绕\(names[0])与\(names[1])两条线推进工作，共记录\(countText)任务。")
        default:
            sentences.append("本月主要围绕\(names.dropLast().joined(separator: "、"))与\(names[names.count - 1])等\(names.count)条线推进工作，共记录\(countText)任务。")
        }

        for group in groups {
            let body = group.items.map { sentenceTitle($0.title) }.joined(separator: "，")
            sentences.append("\(group.name)方面，" + body + "。")
        }

        return sentences.joined()
    }

    // MARK: - 月报素材（用于 AI 生成）

    static func monthlyDigest(todos: [TodoItem], projects: [Project], settings: AppSettings, month: Date) -> [String] {
        let start = DateHelper.startOfMonth(month)
        let end = DateHelper.endOfMonth(month)
        var items = itemsInWindow(todos, start: start, end: end)
        items = filterForReport(items, settings: settings)
        let groups = groupedByProject(items, projects: projects)
        var lines: [String] = []
        for group in groups {
            for item in group.items {
                lines.append("- [\(DateHelper.md(item.date))][\(group.name)] \(cleanTitle(item.title))")
            }
        }
        return lines
    }

    static let monthStyleSample = "主要围绕原 AI 建站系统与新 AI 建站系统两条线推进工作。原系统方面，累计完成 50 个上线客户站 Pagespeed 优化，并持续修复客户站定制装修相关 bug，同时开放注入预览链接、优化复制模板逻辑，保障线上站点质量与稳定性。新系统方面，完成项目创建存储逻辑调整及 projects 表适配，新增语言表、外部系统信息表，打通 tradeadmin 创建项目及 trade 创建/修改接口联调，并添加项目更新接口；前端侧统一对话框样式，优化元素定向选择操作台、用户消息卡片与项目展示页；能力建设上新增 Webcoding canvas 绘制与 SVG 图片动效替换 skill；同时集中修复元素选中、项目更新时间、模板预览渲染、外部模板记录、代码审核硬编码误通过及多语言同步等多项 bug。此外，完成独立翻译服务的提取与搭建，实现翻译 agent 进程拆分提速，优化 i18n 配置并预留客户站后台翻译逻辑，为后续多语言能力落地打好基础。"

    // MARK: - 工具

    /// 条目参与统计的时间点：
    /// - 已完成：按完成时间归期（缺失完成时间时回退到计划日期）
    /// - 未完成：按计划日期
    /// 这样「上周计划、本周才完成」的事项只会出现在完成的那一期报表里。
    static func reportDate(for item: TodoItem) -> Date {
        if item.status == .done, let completedAt = item.completedAt {
            return completedAt
        }
        return item.date
    }

    /// 取某个时间区间内的条目：
    /// - 普通条目：按 `reportDate` 落在区间内（已完成看完成时间，未完成看计划日期）
    /// - 进行中的持续事项：无视日期，每一期报表都会收录
    static func itemsInWindow(_ todos: [TodoItem],
                              start: Date,
                              end: Date,
                              inclusiveEnd: Bool = false) -> [TodoItem] {
        todos.filter { item in
            if item.isOngoingContinuous { return true }
            let day = reportDate(for: item)
            return inclusiveEnd
                ? (day >= start && day <= end)
                : (day >= start && day < end)
        }
    }

    /// 是否收录进报表（不考虑时间区间）
    /// - 已完成 → 收录
    /// - 持续事项 → 收录（无论完成状态）
    /// - 其它未完成（待办 / 进行中）→ 由「包含其它未完成事项」开关决定
    static func isIncludedInReport(_ item: TodoItem, settings: AppSettings) -> Bool {
        if item.status == .done { return true }
        if item.isContinuous { return true }
        return settings.includePendingInReport
    }

    /// 报表收录过滤
    static func filterForReport(_ items: [TodoItem], settings: AppSettings) -> [TodoItem] {
        items.filter { isIncludedInReport($0, settings: settings) }
    }

    static func cleanTitle(_ title: String) -> String {
        var text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasPrefix("- ") || text.hasPrefix("* ") {
            text.removeFirst(2)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 月报句子用：去掉结尾句号，便于用逗号串联
    static func sentenceTitle(_ title: String) -> String {
        var text = cleanTitle(title)
        while text.hasSuffix("。") || text.hasSuffix(".") {
            text.removeLast()
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

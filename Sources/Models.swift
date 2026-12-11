import Foundation

enum TodoStatus: String, Codable, CaseIterable, Identifiable {
    case todo
    case doing
    case done

    var id: String { rawValue }

    var label: String {
        switch self {
        case .todo: return "待办"
        case .doing: return "进行中"
        case .done: return "已完成"
        }
    }

    var symbolName: String {
        switch self {
        case .todo: return "circle"
        case .doing: return "circle.lefthalf.filled"
        case .done: return "checkmark.circle.fill"
        }
    }
}

/// 项目：待办的归属分组
struct Project: Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    var order: Int = 0
    /// 是否为默认项目：主面板快捷新建卡片时默认归属它
    var isDefault: Bool = false
    /// 是否为私有项目：不计入周报 / 月报统计，侧栏图标用另一种颜色区分
    var isPrivate: Bool = false
}

extension Project: Codable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        order = try container.decodeIfPresent(Int.self, forKey: .order) ?? 0
        isDefault = try container.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
        isPrivate = try container.decodeIfPresent(Bool.self, forKey: .isPrivate) ?? false
    }
}

struct TodoItem: Identifiable, Hashable {
    var id: UUID = UUID()
    var title: String
    var projectID: UUID?
    var date: Date
    var status: TodoStatus = .todo
    var note: String = ""
    var createdAt: Date = Date()
    var completedAt: Date?
    var archivedAt: Date?
    /// 持续事项：长期推进中，每期周报 / 月报都会收录（不依赖完成状态）
    var isContinuous: Bool = false

    var isArchived: Bool { archivedAt != nil }
    /// 仍在进行中的持续事项
    var isOngoingContinuous: Bool { isContinuous && status != .done }
}

extension TodoItem: Codable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        projectID = try container.decodeIfPresent(UUID.self, forKey: .projectID)
        date = try container.decodeIfPresent(Date.self, forKey: .date) ?? Date()
        status = try container.decodeIfPresent(TodoStatus.self, forKey: .status) ?? .todo
        note = try container.decodeIfPresent(String.self, forKey: .note) ?? ""
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt)
        archivedAt = try container.decodeIfPresent(Date.self, forKey: .archivedAt)
        isContinuous = try container.decodeIfPresent(Bool.self, forKey: .isContinuous) ?? false
    }
}

enum WeekRangeMode: String, Codable, CaseIterable, Identifiable {
    case workweek
    case actual
    case full

    var id: String { rawValue }

    var label: String {
        switch self {
        case .workweek: return "工作周（周一~周五）"
        case .actual: return "实际条目范围"
        case .full: return "完整周（周一~周日）"
        }
    }
}

/// 自动归档时机
enum ArchiveRule: String, Codable, CaseIterable, Identifiable {
    /// 完成后满 N 天归档
    case afterDays
    /// 按自然月：进入下一个自然月后，上个月完成的事项自动归档
    case byMonth

    var id: String { rawValue }

    var label: String {
        switch self {
        case .afterDays: return "完成后若干天"
        case .byMonth: return "按自然月（跨月归档）"
        }
    }
}

struct AppSettings: Codable {
    /// 1 = 周日, 2 = 周一, ..., 7 = 周六
    var firstWeekday: Int = 2
    var weekRangeMode: WeekRangeMode = .workweek
    var includePendingInReport: Bool = false
    var llmEnabled: Bool = false
    var llmBaseURL: String = "https://api.deepseek.com/v1"
    var llmModel: String = "deepseek-chat"
    var llmTemperature: Double = 0.4
    var llmMonthlyLength: Int = 400
    /// 完成后多少天自动归档（默认 30 天 ≈ 一个月）
    var archiveAfterDays: Int = 30
    /// 自动归档时机：按天 / 按自然月
    var archiveRule: ArchiveRule = .afterDays
    var autoArchive: Bool = true
    /// 归档事项是否仍计入周报 / 月报
    var includeArchivedInReport: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        firstWeekday = try container.decodeIfPresent(Int.self, forKey: .firstWeekday) ?? 2
        weekRangeMode = try container.decodeIfPresent(WeekRangeMode.self, forKey: .weekRangeMode) ?? .workweek
        includePendingInReport = try container.decodeIfPresent(Bool.self, forKey: .includePendingInReport) ?? false
        llmEnabled = try container.decodeIfPresent(Bool.self, forKey: .llmEnabled) ?? false
        llmBaseURL = try container.decodeIfPresent(String.self, forKey: .llmBaseURL) ?? "https://api.deepseek.com/v1"
        llmModel = try container.decodeIfPresent(String.self, forKey: .llmModel) ?? "deepseek-chat"
        llmTemperature = try container.decodeIfPresent(Double.self, forKey: .llmTemperature) ?? 0.4
        llmMonthlyLength = try container.decodeIfPresent(Int.self, forKey: .llmMonthlyLength) ?? 400
        archiveAfterDays = try container.decodeIfPresent(Int.self, forKey: .archiveAfterDays) ?? 30
        archiveRule = try container.decodeIfPresent(ArchiveRule.self, forKey: .archiveRule) ?? .afterDays
        autoArchive = try container.decodeIfPresent(Bool.self, forKey: .autoArchive) ?? true
        includeArchivedInReport = try container.decodeIfPresent(Bool.self, forKey: .includeArchivedInReport) ?? true
    }
}

/// 主窗口的位置与尺寸（AppKit 坐标系：原点为屏幕左下角）
struct WindowFrame: Codable, Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    /// 默认值：920 × 680，主屏左右居中（x 275），顶部距屏幕顶 162pt（y 114）
    static let `default` = WindowFrame(x: 275, y: 114, width: 920, height: 680)
    /// 默认窗口顶部距屏幕顶部的距离（pt）
    static let defaultTopOffset: Double = 162

    /// 形如「924 × 744」
    var sizeText: String { "\(Int(width)) × \(Int(height))" }
    /// 形如「x 292, y 123」
    var originText: String { "x \(Int(x)), y \(Int(y))" }
}

/// 窗口位置与尺寸的本地持久化（存 UserDefaults，与业务数据 data.json 分开）
enum WindowFrameStore {
    private static let key = "TraceMainWindowFrame"

    /// 读取上次保存的窗口数据；没有记录时返回 nil
    static func load() -> WindowFrame? {
        guard let dict = UserDefaults.standard.dictionary(forKey: key) else { return nil }
        guard let x = dict["x"] as? Double,
              let y = dict["y"] as? Double,
              let width = dict["width"] as? Double,
              let height = dict["height"] as? Double else { return nil }
        return WindowFrame(x: x, y: y, width: width, height: height)
    }

    static func save(_ frame: WindowFrame) {
        UserDefaults.standard.set([
            "x": frame.x, "y": frame.y, "width": frame.width, "height": frame.height
        ], forKey: key)
    }

    /// 清除记录（下次打开回到默认窗口）
    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

enum ActiveSheet: String, Identifiable {
    case weekly
    case monthly

    var id: String { rawValue }
}

/// 记事本里的 Markdown 笔记
struct MarkdownNote: Identifiable, Hashable {
    var id: UUID = UUID()
    var title: String
    var text: String
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    /// 笔记来源目录（从磁盘导入的 .md 才有），用于解析正文里的相对图片路径
    var basePath: String?
}

extension MarkdownNote: Codable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        text = try container.decodeIfPresent(String.self, forKey: .text) ?? ""
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        basePath = try container.decodeIfPresent(String.self, forKey: .basePath)
    }
}

enum NoteDefaults {
    /// 新建笔记的默认标题（标题为它时，会随正文第一行自动更新）
    static let untitledTitle = "未命名笔记"
}

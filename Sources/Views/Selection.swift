import SwiftUI

/// 侧栏维度：全部 / 某个项目 / 未分类 / 归档 / Markdown 记事本
enum SidebarSelection: Hashable {
    case all
    case project(UUID)
    case unclassified
    case archived
    case notes

    var id: String {
        switch self {
        case .all: return "all"
        case .project(let id): return "project-" + id.uuidString
        case .unclassified: return "unclassified"
        case .archived: return "archived"
        case .notes: return "notes"
        }
    }
}

/// 时间筛选（顶部筛选按钮）
enum TimeFilter: String, CaseIterable, Identifiable {
    case all
    case today
    case week
    case month

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .today: return "今天"
        case .week: return "本周"
        case .month: return "本月"
        }
    }

    var symbol: String {
        switch self {
        case .all: return "line.3.horizontal.decrease.circle"
        case .today: return "sun.max"
        case .week: return "calendar"
        case .month: return "calendar.badge.clock"
        }
    }
}

/// 项目筛选（归档视图顶部的筛选按钮）
enum ProjectFilter: Hashable {
    case all
    case unclassified
    case project(UUID)
}

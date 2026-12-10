import SwiftUI

extension TodoStatus {
    /// 三态配色：待开始=黄，进行中=绿，已完成=紫
    var tint: Color {
        switch self {
        case .todo: return Color(red: 0.95, green: 0.72, blue: 0.16)
        case .doing: return Color(red: 0.18, green: 0.70, blue: 0.36)
        case .done: return Color(red: 0.55, green: 0.36, blue: 0.83)
        }
    }

    /// 浅色底，用于选中态背景
    var softTint: Color {
        tint.opacity(0.16)
    }
}

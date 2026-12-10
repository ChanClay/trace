import Foundation

enum DateHelper {
    static var calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "zh_CN")
        cal.firstWeekday = 1
        return cal
    }()

    static func startOfDay(_ date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    static func startOfWeek(_ date: Date, firstWeekday: Int) -> Date {
        var cal = calendar
        cal.firstWeekday = firstWeekday
        let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return cal.date(from: comps) ?? startOfDay(date)
    }

    static func endOfWeek(_ date: Date, firstWeekday: Int) -> Date {
        startOfWeek(date, firstWeekday: firstWeekday).addingTimeInterval(7 * 86400)
    }

    /// 工作周：周一 ~ 周五（返回周一 00:00 与周六 00:00）
    static func workWeek(_ date: Date, firstWeekday: Int) -> (start: Date, end: Date) {
        let start = startOfWeek(date, firstWeekday: firstWeekday)
        return (start, start.addingTimeInterval(5 * 86400))
    }

    /// 工作周最后一天（周五）的日期
    static func workWeekLastDay(_ date: Date, firstWeekday: Int) -> Date {
        workWeek(date, firstWeekday: firstWeekday).start.addingTimeInterval(4 * 86400)
    }

    /// 是否为周末（周六 / 周日）
    static func isWeekend(_ date: Date) -> Bool {
        let weekday = calendar.component(.weekday, from: date)
        return weekday == 1 || weekday == 7
    }

    static func startOfMonth(_ date: Date) -> Date {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: comps) ?? startOfDay(date)
    }

    static func endOfMonth(_ date: Date) -> Date {
        let start = startOfMonth(date)
        return calendar.date(byAdding: .month, value: 1, to: start) ?? start
    }

    static func endOfDay(_ date: Date) -> Date {
        calendar.date(bySettingHour: 23, minute: 59, second: 59, of: date) ?? date
    }

    static func addDays(_ date: Date, _ value: Int) -> Date {
        calendar.date(byAdding: .day, value: value, to: date) ?? date
    }

    static func addWeeks(_ date: Date, _ value: Int) -> Date {
        calendar.date(byAdding: .weekOfYear, value: value, to: date) ?? date
    }

    static func addMonths(_ date: Date, _ value: Int) -> Date {
        calendar.date(byAdding: .month, value: value, to: date) ?? date
    }

    /// 10.8
    static func md(_ date: Date) -> String {
        let comps = calendar.dateComponents([.month, .day], from: date)
        return "\(comps.month ?? 0).\(comps.day ?? 0)"
    }

    /// 10月8日
    static func monthDay(_ date: Date) -> String {
        let comps = calendar.dateComponents([.month, .day], from: date)
        return "\(comps.month ?? 0)月\(comps.day ?? 0)日"
    }

    /// 2024-10-08
    static func ymd(_ date: Date) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    /// 2024年10月
    static func monthTitle(_ date: Date) -> String {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return "\(comps.year ?? 0)年\(comps.month ?? 0)月"
    }

    /// 2024-10-12 ~ 2024-10-18
    static func fullRange(_ start: Date, _ end: Date) -> String {
        "\(ymd(start)) ~ \(ymd(end))"
    }

    /// 周六
    static func weekdayName(_ date: Date) -> String {
        let symbols = calendar.weekdaySymbols
        let idx = calendar.component(.weekday, from: date) - 1
        return symbols.indices.contains(idx) ? symbols[idx] : ""
    }

    /// 10月8日 周二
    static func display(_ date: Date) -> String {
        "\(monthDay(date)) \(weekdayName(date))"
    }
}

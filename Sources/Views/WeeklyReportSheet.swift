import SwiftUI
import AppKit

enum WeeklyMode: String, CaseIterable, Identifiable {
    case week
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .week: return "按周"
        case .custom: return "自定义区间"
        }
    }
}

struct WeeklyReportSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var mode: WeeklyMode = .week
    @State private var weekStart = Date()
    @State private var customStart = Date()
    @State private var customEnd = Date()
    @StateObject private var feedback = ReportFeedback()

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            contextBar
            Divider()
            preview
            Divider()
            footerBar
        }
        .frame(width: 700, height: 620)
        .overlay(alignment: .bottom) {
            if let message = feedback.message {
                ReportFeedbackToast(text: message)
                    .padding(.bottom, 54)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: feedback.message)
        .onAppear {
            weekStart = DateHelper.startOfWeek(Date(), firstWeekday: store.settings.firstWeekday)
            customStart = DateHelper.startOfWeek(Date(), firstWeekday: store.settings.firstWeekday)
            customEnd = DateHelper.addDays(customStart, 4)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Text("周报")
                .font(.system(size: 14, weight: .semibold))
            Picker("", selection: $mode) {
                ForEach(WeeklyMode.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 150)
            Spacer()
            Toggle("包含其它未完成", isOn: Binding(
                get: { store.settings.includePendingInReport },
                set: {
                    store.settings.includePendingInReport = $0
                    store.save()
                }
            ))
            .toggleStyle(.switch)
            .controlSize(.mini)
            .font(.system(size: 11))
            .help("默认只收录已完成事项与持续事项；打开后普通待办 / 进行中也会写入")
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help("关闭")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private var contextBar: some View {
        HStack(spacing: 8) {
            if mode == .week {
                Button { weekStart = DateHelper.addWeeks(weekStart, -1) } label: { Image(systemName: "chevron.left") }
                    .help("上一周")
                Text(weekTitle)
                    .font(.system(size: 12).monospacedDigit())
                    .frame(minWidth: 96)
                Button { weekStart = DateHelper.addWeeks(weekStart, 1) } label: { Image(systemName: "chevron.right") }
                    .help("下一周")
                Button("本周") {
                    weekStart = DateHelper.startOfWeek(Date(), firstWeekday: store.settings.firstWeekday)
                }
                .buttonStyle(.link)
                .font(.system(size: 11))
            } else {
                HStack(spacing: 4) {
                    Text("起始")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    DatePicker("", selection: $customStart, displayedComponents: .date)
                        .labelsHidden()
                }
                HStack(spacing: 4) {
                    Text("结束")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    DatePicker("", selection: $customEnd, displayedComponents: .date)
                        .labelsHidden()
                }
                Menu {
                    Button("最近 7 天") {
                        customStart = DateHelper.addDays(Date(), -6)
                        customEnd = Date()
                    }
                    Button("最近 30 天") {
                        customStart = DateHelper.addDays(Date(), -29)
                        customEnd = Date()
                    }
                    Button("本月") {
                        customStart = DateHelper.startOfMonth(Date())
                        customEnd = DateHelper.endOfMonth(Date()).addingTimeInterval(-1)
                    }
                    Button("上周") {
                        let thisWeek = DateHelper.startOfWeek(Date(), firstWeekday: store.settings.firstWeekday)
                        customStart = DateHelper.addWeeks(thisWeek, -1)
                        customEnd = DateHelper.addDays(customStart, 4)
                    }
                } label: {
                    Text("快捷区间")
                        .font(.system(size: 11))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            Spacer()
            Text(mode == .week ? "按工作周（周一~周五）统计" : "共 \(itemCount) 条记录")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
    }

    private var preview: some View {
        ScrollView {
            Text(markdownText.isEmpty ? "该区间暂无记录" : markdownText)
                .font(.system(size: 13, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
            Button {
                let name = "周报-\(DateHelper.ymd(weekStart)).md"
                if let url = FileHelper.save(text: markdownText, suggestedName: name) {
                    feedback.show("已保存到 \(url.lastPathComponent)")
                }
            } label: {
                Label("另存为...", systemImage: "square.and.arrow.down")
            }
            Spacer()
            Button {
                ClipboardHelper.copy(markdownText)
                feedback.show("周报已复制")
            } label: {
                Label("复制", systemImage: "doc.on.doc")
            }
            Button("关闭") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var weekTitle: String {
        let (start, _) = DateHelper.workWeek(weekStart, firstWeekday: store.settings.firstWeekday)
        let lastDay = DateHelper.addDays(start, 4)
        var text = "\(DateHelper.md(start)) - \(DateHelper.md(lastDay))"
        let weekendCount = weekendCountInWeek
        if weekendCount > 0 { text += " · 周末 \(weekendCount) 项" }
        return text
    }

    private var weekendCountInWeek: Int {
        let start = DateHelper.startOfWeek(weekStart, firstWeekday: store.settings.firstWeekday)
        let end = DateHelper.endOfWeek(weekStart, firstWeekday: store.settings.firstWeekday)
        return store.todos.filter {
            // 私有项目不计入统计
            guard !store.isPrivateProject($0.projectID) else { return false }
            let day = ReportBuilder.reportDate(for: $0)
            return day >= start && day < end && DateHelper.isWeekend(day)
        }.count
    }

    private var itemCount: Int {
        let items = ReportBuilder.itemsInWindow(store.reportTodos(),
                                                start: DateHelper.startOfDay(customStart),
                                                end: DateHelper.endOfDay(customEnd),
                                                inclusiveEnd: true)
        return ReportBuilder.filterForReport(items, settings: store.settings).count
    }

    /// 当前区间对应的报表分段
    private var sections: [ReportBuilder.ReportSection] {
        switch mode {
        case .week:
            return ReportBuilder.weekSections(weeks: [weekStart],
                                              todos: store.reportTodos(),
                                              projects: store.orderedProjects(),
                                              settings: store.settings)
        case .custom:
            if DateHelper.startOfDay(customEnd) < DateHelper.startOfDay(customStart) { return [] }
            guard let section = ReportBuilder.rangeSection(start: customStart,
                                                          end: customEnd,
                                                          todos: store.reportTodos(),
                                                          projects: store.orderedProjects(),
                                                          settings: store.settings) else {
                return []
            }
            return [section]
        }
    }

    private var markdownText: String {
        ReportBuilder.markdown(for: sections)
    }
}

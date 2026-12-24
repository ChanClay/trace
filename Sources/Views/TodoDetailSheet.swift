import SwiftUI

struct DetailTarget: Identifiable {
    let id: UUID
}

struct TodoDetailSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    private let original: TodoItem
    @State private var draft: TodoItem
    @State private var showDeleteConfirm = false

    init(item: TodoItem) {
        original = item
        _draft = State(initialValue: item)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            form
            Divider()
            footerBar
        }
        .frame(width: 470, height: 540)
        .onExitCommand { dismiss() }
        .onChange(of: draft.status) { _, newValue in
            if newValue == .done {
                if draft.completedAt == nil { draft.completedAt = Date() }
            } else {
                draft.completedAt = nil
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Text("待办详情")
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            if let completedAt = draft.completedAt {
                Text("完成于 \(DateHelper.display(completedAt))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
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
        .padding(.vertical, 10)
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TextField("待办内容", text: $draft.title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .medium))
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))

                HStack(spacing: 6) {
                    ForEach(TodoStatus.allCases) { status in
                        Button {
                            draft.status = status
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: status.symbolName)
                                    .font(.system(size: 10))
                                    .foregroundStyle(status.tint)
                                Text(status.label)
                                    .font(.system(size: 11))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(draft.status == status ? status.softTint : Color.clear))
                            .overlay(
                                Capsule().strokeBorder(draft.status == status
                                                      ? status.tint.opacity(0.55)
                                                      : Color.secondary.opacity(0.15))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 8)
                    createdDateChip
                }

                if draft.status == .done {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(TodoStatus.done.tint)
                        Text("完成日期")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        DateField(title: "完成日期", date: completedDateBinding)
                    }
                }

                Picker("项目", selection: $draft.projectID) {
                    Text("未分类").tag(UUID?.none)
                    ForEach(store.orderedProjects()) { project in
                        Text(project.name).tag(UUID?.some(project.id))
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Toggle(isOn: $draft.isContinuous) {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.accentColor)
                            Text("持续事项")
                                .font(.system(size: 12))
                        }
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    Text(draft.isContinuous
                         ? "已标记为持续事项：只要还没完成，每一期周报 / 月报都会自动收录它。"
                         : "标记为持续事项后，即使一直进行中，每次生成周报 / 月报也会把它写进去。")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("备注")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    TextEditor(text: $draft.note)
                        .font(.system(size: 12))
                        .frame(height: 150)
                        .scrollContentBackground(.hidden)
                        .padding(4)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
                }
            }
            .padding(16)
        }
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
            Button(role: .destructive) {
                showDeleteConfirm = true
            } label: {
                Label("删除", systemImage: "trash")
            }
            Button {
                store.archive(draft)
                dismiss()
            } label: {
                Label("归档", systemImage: "archivebox")
            }
            Spacer()
            Button("取消") { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button("保存") {
                save()
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .confirmationDialog("确定删除这条待办？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                store.delete(original)
                dismiss()
            }
            Button("取消", role: .cancel) {}
        }
        .allowsDialogTermination()
    }

    private func save() {
        var item = draft
        item.title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if item.title.isEmpty { item.title = original.title }
        if item.status != .done { item.completedAt = nil }
        store.update(item)
    }

    /// 创建日期：卡片创建后固定为创建当天，不可修改
    private var createdDateChip: some View {
        HStack(spacing: 5) {
            Image(systemName: "calendar")
                .font(.system(size: 11))
            Text(DateHelper.display(draft.date))
                .font(.system(size: 12))
        }
        .foregroundStyle(.secondary)
        .help("创建日期（卡片创建当天，不可修改）")
    }

    /// 完成日期：只改日期部分（统一存为当天 00:00，不保留时间）
    private var completedDateBinding: Binding<Date> {
        Binding(
            get: { draft.completedAt ?? Date() },
            set: { newValue in
                draft.completedAt = DateHelper.startOfDay(newValue)
            }
        )
    }
}

/// 日期选择：点击展开日历面板，只选日期不选时间
struct DateField: View {
    let title: String
    @Binding var date: Date
    @State private var showPicker = false

    var body: some View {
        Button {
            showPicker = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "calendar")
                    .font(.system(size: 11))
                Text(DateHelper.display(date))
                    .font(.system(size: 12))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.10)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("选择\(title)")
        .popover(isPresented: $showPicker) {
            DatePicker(title, selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .padding(10)
        }
    }
}

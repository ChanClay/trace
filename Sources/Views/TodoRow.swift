import SwiftUI

struct TodoRow: View {
    @EnvironmentObject private var store: AppStore
    @Binding var item: TodoItem
    var showsProject: Bool = true

    var body: some View {
        HStack(spacing: 10) {
            Button {
                store.toggle(item)
            } label: {
                Image(systemName: item.status.symbolName)
                    .font(.system(size: 14))
                    .foregroundStyle(item.status == .done ? TodoStatus.done.tint : Color.secondary)
            }
            .buttonStyle(.plain)
            .help("切换完成状态")

            TextField("待办内容", text: $item.title)
                .textFieldStyle(.plain)
                .strikethrough(item.status == .done, color: .secondary)
                .foregroundStyle(item.status == .done ? Color.secondary : Color.primary)

            if item.isContinuous {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.accentColor)
                    .help("持续事项：每期周报 / 月报都会收录")
            }

            Menu {
                Picker("状态", selection: $item.status) {
                    ForEach(TodoStatus.allCases) { status in
                        Text(status.label).tag(status)
                    }
                }
            } label: {
                Image(systemName: item.status.symbolName)
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 22)

            if showsProject {
                Menu {
                    Button("未分类") { item.projectID = nil }
                    Divider()
                    ForEach(store.orderedProjects()) { project in
                        Button(project.name) { item.projectID = project.id }
                    }
                } label: {
                    Text(store.projectName(for: item.projectID))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            DatePicker("", selection: $item.date, displayedComponents: .date)
                .datePickerStyle(.compact)
                .labelsHidden()
                .frame(width: 104)

            Button {
                store.delete(item)
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .opacity(0.4)
            .help("删除")
        }
        .padding(.vertical, 3)
        .contextMenu {
            Button("标记完成") { item.status = .done }
            Button("标记进行中") { item.status = .doing }
            Button("重置为待办") { item.status = .todo }
            Menu("移动到项目") {
                Button("未分类") { item.projectID = nil }
                ForEach(store.orderedProjects()) { project in
                    Button(project.name) { item.projectID = project.id }
                }
            }
            Button(item.isContinuous ? "取消持续事项" : "标记为持续事项") {
                store.toggleContinuous(item)
            }
            Divider()
            Button("删除", role: .destructive) { store.delete(item) }
        }
    }
}

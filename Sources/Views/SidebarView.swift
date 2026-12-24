import SwiftUI

enum ProjectDialog: Identifiable {
    case create
    case settings(Project)

    var id: String {
        switch self {
        case .create: return "create"
        case .settings(let project): return project.id.uuidString
        }
    }
}

struct SidebarView: View {
    @EnvironmentObject private var store: AppStore
    @Binding var selection: SidebarSelection?
    @State private var dialog: ProjectDialog?

    /// 该项目行当前是否处于选中状态（用于图标配色，避免蓝色图标压在蓝色选中底色上看不清）
    private func isSelected(_ project: Project) -> Bool {
        selection == .project(project.id)
    }

    /// 项目图标：默认项目为星标，私有项目为橙色的锁，其余为文件夹
    @ViewBuilder
    private func projectIcon(for project: Project) -> some View {
        if project.isPrivate {
            Image(systemName: "lock.fill")
                .foregroundStyle(Color.orange)
        } else if project.isDefault {
            Image(systemName: "star.fill")
                .foregroundStyle(isSelected(project) ? Color.white : Color.accentColor)
        } else {
            Image(systemName: "folder")
        }
    }

    private func helpText(for project: Project) -> String {
        var notes: [String] = []
        if project.isDefault { notes.append("默认项目：快捷新建卡片时默认归属它") }
        if project.isPrivate { notes.append("私有项目：不计入周报 / 月报统计") }
        return notes.isEmpty ? project.name : notes.joined(separator: "\n")
    }

    var body: some View {
        List(selection: $selection) {
            Section {
                Label("全部待办", systemImage: "tray.full")
                    .tag(SidebarSelection.all)
                HStack(spacing: 6) {
                    Label("归档", systemImage: "archivebox")
                    Spacer(minLength: 4)
                    Text("\(store.archivedCount())")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .tag(SidebarSelection.archived)
            }
            Section {
                ForEach(store.orderedProjects()) { project in
                    HStack(spacing: 6) {
                        Label {
                            Text(project.name)
                        } icon: {
                            projectIcon(for: project)
                        }
                        .layoutPriority(1)
                        .help(helpText(for: project))
                        Spacer(minLength: 4)
                        Text("\(store.count(for: project.id))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .tag(SidebarSelection.project(project.id))
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button("设置...") {
                            dialog = .settings(project)
                        }
                        Button(project.isDefault ? "取消默认项目" : "设为默认项目") {
                            store.setDefaultProject(project.isDefault ? nil : project.id)
                        }
                        Button("上移") { store.moveProject(project.id, offset: -1) }
                        Button("下移") { store.moveProject(project.id, offset: 1) }
                        Divider()
                        Button("删除项目", role: .destructive) { store.deleteProject(project.id) }
                    }
                }
                .onMove { offsets, destination in
                    // 拖拽排序
                    store.moveProjects(from: offsets, to: destination)
                }
                HStack(spacing: 6) {
                    Label("未分类", systemImage: "tray")
                    Spacer(minLength: 4)
                    Text("\(store.count(for: nil))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .tag(SidebarSelection.unclassified)
            } header: {
                HStack {
                    Text("项目")
                    Spacer()
                    Button {
                        dialog = .create
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.plain)
                    .help("新建项目")
                }
            }
            Section {
                HStack(spacing: 6) {
                    Label("Markdown 记事本", systemImage: "note.text")
                    Spacer(minLength: 4)
                    Text("\(store.notes.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .tag(SidebarSelection.notes)
            } header: {
                Text("工具")
            }
        }
        .listStyle(.sidebar)
        .sheet(item: $dialog) { current in
            switch current {
            case .create:
                ProjectSettingsSheet(project: nil)
                    .environmentObject(store)
                    .allowsAppTermination()
            case .settings(let project):
                ProjectSettingsSheet(project: project)
                    .environmentObject(store)
                    .allowsAppTermination()
            }
        }
    }
}

/// 新建项目 / 项目设置：可改名称与私有属性
struct ProjectSettingsSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    /// nil 表示新建
    let project: Project?

    @State private var name: String
    @State private var isPrivate: Bool
    @FocusState private var isNameFocused: Bool

    init(project: Project?) {
        self.project = project
        _name = State(initialValue: project?.name ?? "")
        _isPrivate = State(initialValue: project?.isPrivate ?? false)
    }

    private var isEditing: Bool { project != nil }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(isEditing ? "项目设置" : "新建项目")
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 12)
            Divider()
            VStack(alignment: .leading, spacing: 14) {
                TextField("项目名称", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .focused($isNameFocused)
                    .onSubmit(save)
                Toggle(isOn: $isPrivate) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("私有项目")
                        Text("不计入周报 / 月报统计，侧栏图标显示为橙色锁")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            Divider()
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("保存", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: 380)
        .onAppear {
            // 让输入框先渲染出来再聚焦
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                isNameFocused = true
            }
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let project {
            store.updateProject(project.id, name: trimmed, isPrivate: isPrivate)
        } else {
            store.addProject(name: trimmed, isPrivate: isPrivate)
        }
        dismiss()
    }
}

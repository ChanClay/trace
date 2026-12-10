import SwiftUI

enum ProjectDialog: Identifiable {
    case create
    case rename(Project)

    var id: String {
        switch self {
        case .create: return "create"
        case .rename(let project): return project.id.uuidString
        }
    }
}

struct SidebarView: View {
    @EnvironmentObject private var store: AppStore
    @Binding var selection: SidebarSelection?
    @State private var dialog: ProjectDialog?
    @State private var nameText = ""

    private var dialogTitle: String {
        switch dialog {
        case .create: return "新建项目"
        case .rename: return "重命名项目"
        case nil: return ""
        }
    }

    /// 该项目行当前是否处于选中状态（用于图标配色，避免蓝色星星压在蓝色选中底色上看不清）
    private func isSelected(_ project: Project) -> Bool {
        selection == .project(project.id)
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
                        if project.isDefault {
                            Label {
                                Text(project.name)
                            } icon: {
                                Image(systemName: "star.fill")
                                    .foregroundStyle(isSelected(project) ? Color.white : Color.accentColor)
                            }
                            .layoutPriority(1)
                            .help("默认项目：快捷新建卡片时默认归属它")
                        } else {
                            Label(project.name, systemImage: "folder")
                                .layoutPriority(1)
                        }
                        Spacer(minLength: 4)
                        Text("\(store.count(for: project.id))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .tag(SidebarSelection.project(project.id))
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button("重命名") {
                            nameText = project.name
                            dialog = .rename(project)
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
                        nameText = ""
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
        .alert(dialogTitle, isPresented: Binding(
            get: { dialog != nil },
            set: { if !$0 { dialog = nil } }
        )) {
            TextField("项目名称", text: $nameText)
            Button("保存") {
                switch dialog {
                case .create:
                    store.addProject(name: nameText)
                case .rename(let project):
                    store.renameProject(project.id, to: nameText)
                case nil:
                    break
                }
                dialog = nil
            }
            Button("取消", role: .cancel) { dialog = nil }
        }
    }
}

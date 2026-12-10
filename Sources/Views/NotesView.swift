import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// 记事本的显示模式
enum NoteViewMode: String, CaseIterable, Identifiable {
    case edit
    case split
    case preview

    var id: String { rawValue }

    var title: String {
        switch self {
        case .edit: return "编辑"
        case .split: return "分栏"
        case .preview: return "预览"
        }
    }
}

/// Markdown 记事本：左侧笔记列表，右侧「编辑 + 实时预览」
/// 打开 / 切换笔记默认看预览，只有新建笔记时分栏（边写边看）
struct NotesView: View {
    @EnvironmentObject private var store: AppStore
    @State private var mode: NoteViewMode = .preview
    @State private var searchText = ""
    /// 分栏模式下编辑器与预览共用的滚动同步
    @StateObject private var splitSync = MarkdownSplitSync()

    /// 列表选中：手动切换笔记时回到预览模式（新建走 store.addNote，不经过这里）
    private var listSelection: Binding<UUID?> {
        Binding(
            get: { store.activeNoteID },
            set: { newValue in
                if newValue != store.activeNoteID { mode = .preview }
                store.activeNoteID = newValue
            }
        )
    }

    private var filteredNotes: [MarkdownNote] {
        guard !searchText.isEmpty else { return store.notes }
        return store.notes.filter {
            $0.title.localizedCaseInsensitiveContains(searchText)
                || $0.text.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            if store.notes.isEmpty {
                emptyState
            } else {
                HStack(spacing: 0) {
                    noteList
                        .frame(width: 206)
                    Divider()
                    if let note = store.activeNote {
                        editorPane(note)
                    } else {
                        emptyState
                    }
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            if store.activeNoteID == nil { store.activeNoteID = store.notes.first?.id }
        }
        .onChange(of: mode) { _, newMode in
            if newMode == .split {
                // 编辑器刚创建时可能还没布局完成，等一轮再对齐预览
                DispatchQueue.main.async { splitSync.refreshFromEditor() }
            } else {
                splitSync.reset()
            }
        }
        .onChange(of: store.activeNoteID) { _, _ in
            splitSync.reset()
        }
    }

    // MARK: - 顶部栏

    private var headerBar: some View {
        HStack(spacing: 10) {
            Text("记事本")
                .font(.system(size: 15, weight: .semibold))
            Text("\(store.notes.count) 篇")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Picker("", selection: $mode) {
                ForEach(NoteViewMode.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 160)
            .help("左侧编辑 / 右侧预览")
            Button {
                store.addNote()
                mode = .split
            } label: {
                Image(systemName: "square.and.pencil")
            }
            .buttonStyle(.borderless)
            .help("新建笔记")
            Button {
                openFile()
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.borderless)
            .help("打开 Markdown 文件")
            if let note = store.activeNote {
                Button {
                    insertImage(into: note.id)
                } label: {
                    Image(systemName: "photo.badge.plus")
                }
                .buttonStyle(.borderless)
                .help("插入图片")
                Button {
                    copyAll(note)
                } label: {
                    Label("复制全文", systemImage: "doc.on.doc")
                }
                .help("复制整篇 Markdown 源码")
                Button {
                    saveAs(note)
                } label: {
                    Label("另存为", systemImage: "square.and.arrow.down")
                }
                .help("另存为 .md 文件")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    // MARK: - 笔记列表

    private var noteList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                TextField("搜索笔记", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            Divider()
            List(selection: listSelection) {
                ForEach(filteredNotes) { note in
                    NoteListRow(note: note)
                        .tag(note.id)
                        .contextMenu {
                            Button("另存为...") { saveAs(note) }
                            Divider()
                            Button("删除笔记", role: .destructive) { store.deleteNote(note.id) }
                        }
                }
            }
            .listStyle(.sidebar)
            .overlay {
                if filteredNotes.isEmpty {
                    Text("没有匹配的笔记")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - 编辑 / 预览

    private func editorPane(_ note: MarkdownNote) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("笔记标题", text: store.noteTitleBinding(note.id))
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: 360)
                Text(note.updatedAt, format: .dateTime.month().day().hour().minute())
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                Spacer(minLength: 8)
                Text("\(note.text.count) 字")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                Button(role: .destructive) {
                    store.deleteNote(note.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .help("删除笔记")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            Divider()
            content(note)
        }
    }

    @ViewBuilder
    private func content(_ note: MarkdownNote) -> some View {
        switch mode {
        case .edit:
            markdownEditor(note)
        case .preview:
            MarkdownPreview(text: note.text,
                            baseDirectories: store.imageSearchDirectories(for: note),
                            sync: splitSync)
        case .split:
            HSplitView {
                markdownEditor(note, sync: splitSync)
                    .frame(minWidth: 220)
                MarkdownPreview(text: note.text,
                                baseDirectories: store.imageSearchDirectories(for: note),
                                sync: splitSync)
                    .frame(minWidth: 240)
            }
        }
    }

    private func markdownEditor(_ note: MarkdownNote, sync: MarkdownSplitSync? = nil) -> some View {
        MarkdownTextEditor(
            text: store.noteTextBinding(note.id),
            onPasteImage: { image, name in
                markdownSnippet(for: image, name: name)
            },
            onPasteImageFile: { url, name in
                guard let relative = store.importImage(from: url) else { return nil }
                return "![\(name)](\(relative))"
            },
            sync: sync
        )
    }

    /// 粘贴 / 拖入的图片：存进数据目录，返回插入正文的 Markdown 片段
    private func markdownSnippet(for image: NSImage, name: String) -> String? {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return nil }
        guard let relative = store.importImage(data: png, fileExtension: "png") else { return nil }
        let alt = name.isEmpty ? "图片" : name
        return "![\(alt)](\(relative))"
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("还没有笔记", systemImage: "note.text")
        } description: {
            Text("新建一篇 Markdown 笔记，右侧实时预览；代码块可在预览里一键复制。")
        } actions: {
            Button("新建笔记") {
                store.addNote()
                mode = .split
            }
            Button("打开 Markdown 文件") { openFile() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 操作

    private func copyAll(_ note: MarkdownNote) {
        guard !note.text.isEmpty else {
            store.showToast("笔记内容为空")
            return
        }
        ClipboardHelper.copy(note.text)
        store.showToast("已复制整篇 Markdown")
    }

    private func saveAs(_ note: MarkdownNote) {
        let name = sanitizedFileName(note.title) + ".md"
        if let url = FileHelper.save(text: note.text, suggestedName: name) {
            store.showToast("已保存到 \(url.lastPathComponent)")
        }
    }

    /// 选一张图片，复制进应用数据目录，并把引用追加到笔记末尾
    private func insertImage(into noteID: UUID) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let relative = store.importImage(from: url) else {
            store.showToast("无法导入该图片")
            return
        }
        let alt = url.deletingPathExtension().lastPathComponent
        store.insertMarkdown("![\(alt)](\(relative))", into: noteID)
        store.showToast("已插入 \(url.lastPathComponent)")
    }

    private func openFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        var types: [UTType] = [.plainText]
        if let markdown = UTType(filenameExtension: "md") {
            types.insert(markdown, at: 0)
        }
        panel.allowedContentTypes = types
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if store.importNote(from: url) != nil {
            mode = .preview
            store.showToast("已导入 \(url.lastPathComponent)")
        } else {
            store.showToast("无法读取该文件")
        }
    }

    private func sanitizedFileName(_ title: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|")
        let cleaned = title
            .components(separatedBy: invalid)
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? NoteDefaults.untitledTitle : cleaned
    }
}

/// 笔记列表的一行：只显示标题（正文摘要是 Markdown 原文，直接显示会很乱）
private struct NoteListRow: View {
    let note: MarkdownNote

    private var title: String {
        note.title.isEmpty ? NoteDefaults.untitledTitle : note.title
    }

    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .truncationMode(.middle)
            .help(title)
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Markdown 解析

/// 预览用的块级元素
enum MarkdownBlockKind: Hashable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case list(items: [String], ordered: Bool)
    case quote(String)
    case code(language: String, code: String)
    case table(header: [String], rows: [[String]])
    case image(alt: String, source: String)
    case rule
}

struct MarkdownBlock: Identifiable, Hashable {
    let id: Int
    /// 该块在原文中的行号范围（从 0 开始），用于编辑器 ↔ 预览的滚动同步
    let lineRange: Range<Int>
    let kind: MarkdownBlockKind
}

/// 轻量 Markdown 解析：只处理预览需要的块级结构（标题 / 段落 / 列表 / 引用 / 代码块 / 表格 / 分隔线），
/// 行内语法（加粗、斜体、行内代码、链接）交给 AttributedString 处理。
enum MarkdownParser {
    static func parse(_ text: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var index = 0
        var blockStart = 0

        func append(_ kind: MarkdownBlockKind) {
            let end = max(index, blockStart + 1)
            blocks.append(MarkdownBlock(id: blocks.count,
                                        lineRange: blockStart..<end,
                                        kind: kind))
        }

        while index < lines.count {
            blockStart = index
            let rawLine = lines[index]
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                index += 1
                continue
            }

            // 代码块（``` 或 ~~~）
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                let fence = String(line.prefix(3))
                let language = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                index += 1
                while index < lines.count {
                    if lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(fence) {
                        index += 1
                        break
                    }
                    codeLines.append(lines[index])
                    index += 1
                }
                append(.code(language: language, code: codeLines.joined(separator: "\n")))
                continue
            }

            // 标题
            if let heading = heading(in: line) {
                append(.heading(level: heading.level, text: heading.text))
                index += 1
                continue
            }

            // 分隔线
            if isRule(line) {
                append(.rule)
                index += 1
                continue
            }

            // 表格
            if line.contains("|"),
               index + 1 < lines.count,
               isTableSeparator(lines[index + 1].trimmingCharacters(in: .whitespaces)) {
                let header = splitRow(line)
                index += 2
                var rows: [[String]] = []
                while index < lines.count {
                    let rowLine = lines[index].trimmingCharacters(in: .whitespaces)
                    guard !rowLine.isEmpty, rowLine.contains("|") else { break }
                    var cells = splitRow(rowLine)
                    if cells.count < header.count {
                        cells += Array(repeating: "", count: header.count - cells.count)
                    }
                    rows.append(Array(cells.prefix(header.count)))
                    index += 1
                }
                append(.table(header: header, rows: rows))
                continue
            }

            // 图片（`![说明](地址)` 独占一行）
            if let image = imageLine(line) {
                append(.image(alt: image.alt, source: image.source))
                index += 1
                continue
            }

            // 独占一行的裸图片地址（例如直接粘贴进来的 /Users/…/a.png）
            if let bare = MarkdownImageResolver.bareImageSource(line) {
                append(.image(alt: MarkdownImageResolver.displayName(for: bare), source: bare))
                index += 1
                continue
            }

            // 引用
            if line.hasPrefix(">") {
                var quoteLines: [String] = []
                while index < lines.count {
                    let quote = lines[index].trimmingCharacters(in: .whitespaces)
                    guard quote.hasPrefix(">") else { break }
                    quoteLines.append(String(quote.dropFirst()).trimmingCharacters(in: .whitespaces))
                    index += 1
                }
                append(.quote(quoteLines.joined(separator: "\n")))
                continue
            }

            // 列表
            if let first = listItem(in: rawLine) {
                let ordered = first.ordered
                var items: [String] = []
                while index < lines.count {
                    let candidate = lines[index]
                    if let item = listItem(in: candidate), item.ordered == ordered {
                        items.append(item.text)
                        index += 1
                    } else if !candidate.trimmingCharacters(in: .whitespaces).isEmpty,
                              candidate.hasPrefix("  ") || candidate.hasPrefix("\t") {
                        // 列表项的续行
                        if let last = items.popLast() {
                            items.append(last + " " + candidate.trimmingCharacters(in: .whitespaces))
                        }
                        index += 1
                    } else {
                        break
                    }
                }
                append(.list(items: items, ordered: ordered))
                continue
            }

            // 段落
            var paragraphLines = [line]
            index += 1
            while index < lines.count {
                let next = lines[index].trimmingCharacters(in: .whitespaces)
                if next.isEmpty || isBlockStart(next) { break }
                paragraphLines.append(next)
                index += 1
            }
            append(.paragraph(paragraphLines.joined(separator: "\n")))
        }

        return blocks
    }

    /// 行内 Markdown → AttributedString（保留换行与空格）
    static func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }

    // MARK: - 辅助判断

    private static func heading(in line: String) -> (level: Int, text: String)? {
        let hashes = line.prefix { $0 == "#" }
        guard !hashes.isEmpty, hashes.count <= 6 else { return nil }
        let rest = line.dropFirst(hashes.count)
        guard rest.isEmpty || rest.hasPrefix(" ") else { return nil }
        return (hashes.count, rest.trimmingCharacters(in: .whitespaces))
    }

    private static func isRule(_ line: String) -> Bool {
        let stripped = line.replacingOccurrences(of: " ", with: "")
        guard stripped.count >= 3, let first = stripped.first, "-*_".contains(first) else { return false }
        return stripped.allSatisfy { $0 == first }
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        guard line.contains("-") else { return false }
        let allowed = Set("|-: \t")
        return line.allSatisfy { allowed.contains($0) }
    }

    private static func splitRow(_ line: String) -> [String] {
        var content = line
        if content.hasPrefix("|") { content.removeFirst() }
        if content.hasSuffix("|") { content.removeLast() }
        return content
            .split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func listItem(in rawLine: String) -> (ordered: Bool, text: String)? {
        let line = rawLine.trimmingCharacters(in: .whitespaces)
        for prefix in ["- ", "* ", "+ "] where line.hasPrefix(prefix) {
            return (false, checkboxText(String(line.dropFirst(prefix.count))))
        }
        let digits = line.prefix { $0.isNumber }
        if !digits.isEmpty {
            let rest = line.dropFirst(digits.count)
            if rest.hasPrefix(". ") || rest.hasPrefix(") ") {
                return (true, checkboxText(String(rest.dropFirst(2))))
            }
        }
        return nil
    }

    /// 任务列表项渲染成勾选框文本
    private static func checkboxText(_ text: String) -> String {
        if text.hasPrefix("[ ] ") { return "☐ " + text.dropFirst(4) }
        if text.lowercased().hasPrefix("[x] ") { return "☑ " + text.dropFirst(4) }
        return text
    }

    /// 解析独占一行的图片语法：`![说明](地址)` / `![说明](地址 "标题")`
    static func imageLine(_ line: String) -> (alt: String, source: String)? {
        guard line.hasPrefix("!["), line.hasSuffix(")") else { return nil }
        guard let closeBracket = line.firstIndex(of: "]") else { return nil }
        let altStart = line.index(line.startIndex, offsetBy: 2)
        guard altStart <= closeBracket else { return nil }
        let alt = String(line[altStart..<closeBracket])

        let afterBracket = line.index(after: closeBracket)
        guard afterBracket < line.endIndex, line[afterBracket] == "(" else { return nil }
        let innerStart = line.index(after: afterBracket)
        let innerEnd = line.index(before: line.endIndex)
        guard innerStart <= innerEnd else { return nil }
        var inner = String(line[innerStart..<innerEnd]).trimmingCharacters(in: .whitespaces)

        // 去掉可选的 "title"（空格后紧跟引号才算）
        if let space = inner.firstIndex(of: " ") {
            let title = inner[inner.index(after: space)...].trimmingCharacters(in: .whitespaces)
            if title.hasPrefix("\"") || title.hasPrefix("'") {
                inner = String(inner[..<space])
            }
        }
        if inner.hasPrefix("<"), inner.hasSuffix(">") {
            inner = String(inner.dropFirst().dropLast())
        }
        guard !inner.isEmpty else { return nil }
        return (alt, inner)
    }

    private static func isBlockStart(_ line: String) -> Bool {
        if line.hasPrefix("```") || line.hasPrefix("~~~") { return true }
        if line.hasPrefix(">") { return true }
        if heading(in: line) != nil { return true }
        if isRule(line) { return true }
        if listItem(in: line) != nil { return true }
        if imageLine(line) != nil { return true }
        if MarkdownImageResolver.bareImageSource(line) != nil { return true }
        return false
    }
}

/// 图片地址解析：网络地址直接给 URL，本地地址按候选目录查找
enum MarkdownImageResolver {
    static func remoteURL(for source: String) -> URL? {
        guard let url = URL(string: source), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return url
    }

    /// 扩展名是否为图片
    static func isImageFile(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return false }
        return type.conforms(to: .image)
    }

    /// 把「/Users/…/a.png」「~/a.png」「file:///Users/…/a.png」解析成本地文件地址
    static func localFileURL(for source: String) -> URL? {
        var path = source.trimmingCharacters(in: .whitespaces)
        guard !path.isEmpty, !path.contains("\n") else { return nil }

        if path.hasPrefix("file://") {
            let stripped = String(path.dropFirst("file://".count))
            guard let decoded = stripped.removingPercentEncoding, !decoded.isEmpty else { return nil }
            return URL(fileURLWithPath: decoded)
        }

        if path.hasPrefix("~") {
            path = (path as NSString).expandingTildeInPath
        }
        guard path.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: path)
    }

    /// 整段文本是不是一个图片地址（粘贴时用来区分「复制的图片」和「复制的文字」）
    static func looksLikeImageReference(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\n"), trimmed.count <= 2000 else { return false }
        if let remote = remoteURL(for: trimmed), isImageFile(remote) { return true }
        if let local = localFileURL(for: trimmed), isImageFile(local) { return true }
        return false
    }

    /// 独占一行、内容就是图片地址的行 → 直接当作图片显示
    /// （兼容之前把图片路径当文本粘贴进来的笔记，不用重新粘贴）
    static func bareImageSource(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.contains(" "), !trimmed.contains("\t") else { return nil }
        guard looksLikeImageReference(trimmed) else { return nil }
        return trimmed
    }

    /// 取地址里的文件名作为图片说明
    static func displayName(for source: String) -> String {
        let name = (source as NSString).lastPathComponent
        let base = (name as NSString).deletingPathExtension
        return base.isEmpty ? "图片" : base
    }

    static func fileURL(for source: String, baseDirectories: [URL]) -> URL? {
        var path = source
        if let decoded = path.removingPercentEncoding, !decoded.isEmpty {
            path = decoded
        }

        if path.hasPrefix("file://") {
            guard let url = URL(string: source) ?? URL(string: path) else { return nil }
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }

        if path.hasPrefix("~") {
            path = (path as NSString).expandingTildeInPath
        }

        if path.hasPrefix("/") {
            return FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
        }

        if path.hasPrefix("./") { path = String(path.dropFirst(2)) }

        for directory in baseDirectories {
            let candidate = directory.appendingPathComponent(path).standardizedFileURL
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return nil
    }
}

// MARK: - 文档内锚点

/// 标题锚点：支持 `[目录](#标题)` 这类文档内跳转
enum MarkdownAnchors {
    /// GitHub 风格 slug：小写、空格 / 连字符转 `-`、其它标点丢弃（中文保留）
    static func slug(_ text: String) -> String {
        var output = ""
        var pendingDash = false
        for character in text.lowercased() {
            if character.isLetter || character.isNumber {
                if pendingDash, !output.isEmpty { output.append("-") }
                pendingDash = false
                output.append(character)
            } else if character == " " || character == "-" || character == "_" || character == "." {
                pendingDash = true
            }
        }
        return output
    }

    /// 锚点 → block id，重复标题按 GitHub 规则加 `-1`、`-2`
    static func map(for blocks: [MarkdownBlock]) -> [String: Int] {
        var map: [String: Int] = [:]
        var counters: [String: Int] = [:]
        for block in blocks {
            guard case .heading(_, let raw) = block.kind else { continue }
            let plain = String(MarkdownParser.inline(raw).characters)
                .trimmingCharacters(in: .whitespaces)
            let base = slug(plain)
            guard !base.isEmpty else { continue }
            let seen = counters[base, default: 0]
            counters[base] = seen + 1
            map[seen == 0 ? base : "\(base)-\(seen)"] = block.id
            // 原样标题只登记第一次出现的，避免同名标题把第一个锚点覆盖掉
            if map[plain.lowercased()] == nil { map[plain.lowercased()] = block.id }
            let rawKey = raw.trimmingCharacters(in: .whitespaces).lowercased()
            if map[rawKey] == nil { map[rawKey] = block.id }
        }
        return map
    }

    /// 按 fragment 找目标：先原样、再忽略大小写、最后按 slug
    static func target(for fragment: String, in map: [String: Int]) -> Int? {
        let trimmed = fragment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let id = map[trimmed] { return id }
        if let id = map[trimmed.lowercased()] { return id }
        if let id = map[slug(trimmed)] { return id }
        return nil
    }
}

// MARK: - 预览视图

/// Markdown 预览：块级渲染，代码块与表格可选中，代码块右上角一键复制，目录链接可跳转
struct MarkdownPreview: View {
    let text: String
    /// 本地图片相对路径的查找目录
    var baseDirectories: [URL] = []
    /// 分栏模式下与编辑器共享的滚动同步（单独预览时用默认实例即可）
    var sync: MarkdownSplitSync = MarkdownSplitSync()

    private var blocks: [MarkdownBlock] { MarkdownParser.parse(text) }

    private static let contentSpace = "markdownPreviewContent"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if blocks.isEmpty {
                        Text("在左侧输入 Markdown，这里会实时预览")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(blocks) { block in
                            MarkdownBlockView(block: block, baseDirectories: baseDirectories)
                                .id(block.id)
                                .onGeometryChange(for: MarkdownSplitSync.BlockFrame.self) { geometry in
                                    let frame = geometry.frame(in: .named(Self.contentSpace))
                                    return MarkdownSplitSync.BlockFrame(minY: frame.minY,
                                                                        height: frame.height)
                                } action: { frame in
                                    sync.update(frame: frame, forBlock: block.id)
                                }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .coordinateSpace(name: Self.contentSpace)
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y
            } action: { _, offset in
                reportScroll(offsetY: offset)
            }
            .overlay {
                // 独立订阅滚动信号，避免每次同步都重建整篇预览
                MarkdownPreviewScrollDriver(blocks: blocks, sync: sync, proxy: proxy)
            }
            .environment(\.openURL, OpenURLAction { url in
                open(url, proxy: proxy)
            })
        }
        .background(Color(nsColor: .textBackgroundColor))
        .onAppear { updateSpans() }
        .onChange(of: text) { _, _ in updateSpans() }
    }

    // MARK: - 滚动同步

    /// 预览渲染后把「块 → 源码行」登记给同步器，滚动时不用重新解析 Markdown
    private func updateSpans() {
        sync.update(spans: blocks.map {
            MarkdownSplitSync.BlockSpan(id: $0.id, lines: $0.lineRange)
        })
    }

    /// 预览滚动 → 换算成源码行号驱动编辑器
    private func reportScroll(offsetY: CGFloat) {
        let spans = sync.spans
        guard !spans.isEmpty else { return }

        var current: MarkdownSplitSync.BlockSpan?
        for span in spans {
            guard let frame = sync.frames[span.id] else { continue }
            if frame.minY <= offsetY + 1 {
                current = span
            } else {
                break
            }
        }

        guard let span = current, let frame = sync.frames[span.id] else {
            // 停在所有块之上（顶部留白）时对齐到第一行；块位置未知则不同步，避免乱跳
            guard let first = spans.first,
                  let top = sync.frames[first.id],
                  offsetY <= top.minY else { return }
            sync.previewDidScroll(toLine: first.lines.lowerBound)
            return
        }

        let ratio = min(max((offsetY - frame.minY) / max(frame.height, 1), 0), 1)
        let offsetLines = Int((ratio * CGFloat(max(span.lines.count, 1))).rounded(.down))
        let line = min(span.lines.lowerBound + offsetLines, span.lines.upperBound - 1)
        sync.previewDidScroll(toLine: line)
    }

    /// 链接点击：`#锚点` 在预览内滚动，其余外链交给系统
    private func open(_ url: URL, proxy: ScrollViewProxy) -> OpenURLAction.Result {
        if url.absoluteString.hasPrefix("#") {
            let raw = String(url.absoluteString.dropFirst())
            let decoded = (raw.removingPercentEncoding ?? raw)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let id = MarkdownAnchors.target(for: decoded, in: MarkdownAnchors.map(for: blocks)) {
                withAnimation(.easeInOut(duration: 0.25)) {
                    proxy.scrollTo(id, anchor: .top)
                }
            }
            return .handled
        }
        if url.isFileURL {
            NSWorkspace.shared.open(url)
            return .handled
        }
        if url.scheme == nil,
           let file = MarkdownImageResolver.fileURL(for: url.absoluteString, baseDirectories: baseDirectories) {
            NSWorkspace.shared.open(file)
            return .handled
        }
        return .systemAction
    }
}

/// 编辑器滚动后把预览滚到对应块。
/// 单独成一个小视图订阅同步信号，避免每次同步都重建整篇预览。
private struct MarkdownPreviewScrollDriver: View {
    let blocks: [MarkdownBlock]
    @ObservedObject var sync: MarkdownSplitSync
    let proxy: ScrollViewProxy

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .onChange(of: sync.previewFocus) { _, focus in
                guard let focus, let block = block(containing: focus.line) else { return }
                proxy.scrollTo(block.id, anchor: .top)
            }
    }

    /// 行号 → 所在块（找不到时退回第一块）
    private func block(containing line: Int) -> MarkdownBlock? {
        var current = blocks.first
        for block in blocks {
            if block.lineRange.lowerBound <= line {
                current = block
            } else {
                break
            }
        }
        return current
    }
}

private struct MarkdownBlockView: View {
    let block: MarkdownBlock
    let baseDirectories: [URL]

    var body: some View {
        switch block.kind {
        case .heading(let level, let text):
            Text(MarkdownParser.inline(text))
                .font(headingFont(level))
                .textSelection(.enabled)
                .padding(.top, level <= 2 ? 6 : 2)
                .frame(maxWidth: .infinity, alignment: .leading)

        case .paragraph(let text):
            Text(MarkdownParser.inline(text))
                .font(.system(size: 13))
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

        case .list(let items, let ordered):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { offset, item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(ordered ? "\(offset + 1)." : "•")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(minWidth: ordered ? 18 : 10, alignment: .trailing)
                        Text(MarkdownParser.inline(item))
                            .font(.system(size: 13))
                            .lineSpacing(3)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

        case .quote(let text):
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.secondary.opacity(0.35))
                    .frame(width: 3)
                Text(MarkdownParser.inline(text))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)

        case .code(let language, let code):
            MarkdownCodeBlockView(language: language, code: code)

        case .table(let header, let rows):
            MarkdownTableView(header: header, rows: rows)

        case .image(let alt, let source):
            MarkdownImageView(alt: alt, source: source, baseDirectories: baseDirectories)

        case .rule:
            Divider()
                .padding(.vertical, 2)
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .system(size: 22, weight: .bold)
        case 2: return .system(size: 18, weight: .bold)
        case 3: return .system(size: 15, weight: .semibold)
        default: return .system(size: 13, weight: .semibold)
        }
    }
}

/// 代码块：标题栏常驻「复制」按钮，复制后短暂显示勾选
private struct MarkdownCodeBlockView: View {
    let language: String
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(language.isEmpty ? "CODE" : language.uppercased())
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button {
                    copy()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 9, weight: .semibold))
                        Text(copied ? "已复制" : "复制")
                            .font(.system(size: 10))
                    }
                    .foregroundStyle(copied ? Color.green : Color.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.12)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("复制这段代码")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)

            Divider()

            ScrollView(.horizontal, showsIndicators: true) {
                Text(code)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.18)))
    }

    private func copy() {
        ClipboardHelper.copy(code)
        copied = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            copied = false
        }
    }
}

/// 图片缓存：避免每次重绘都重新读盘 / 重新下载
private enum MarkdownImageCache {
    static let shared = NSCache<NSString, NSImage>()
}

/// 图片块：本地或网络图片，可点击放大，右上角一键复制图片
private struct MarkdownImageView: View {
    let alt: String
    let source: String
    let baseDirectories: [URL]

    @State private var image: NSImage?
    @State private var localURL: URL?
    @State private var failed = false
    @State private var copied = false
    @State private var showFullSize = false

    private var cacheKey: String {
        source + "|" + (baseDirectories.first?.path ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 520, maxHeight: 420, alignment: .leading)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Color.secondary.opacity(0.18)))
                    .overlay(alignment: .topTrailing) { copyButton(image) }
                    .onTapGesture { showFullSize = true }
                    .help("点击放大，右上角可复制图片")
                    .contextMenu {
                        Button("复制图片") { copyImage(image) }
                        Button("放大查看") { showFullSize = true }
                        if let localURL {
                            Button("在 Finder 中显示") { revealInFinder(localURL) }
                        }
                        Divider()
                        Button("复制图片地址") { ClipboardHelper.copy(source) }
                    }
            } else if failed {
                HStack(spacing: 6) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.system(size: 12))
                    Text("无法加载图片：\(source)")
                        .font(.system(size: 11))
                        .lineLimit(2)
                }
                .foregroundStyle(.secondary)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color.secondary.opacity(0.18)))
            } else {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("正在加载图片…")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(8)
            }

            if !alt.isEmpty {
                Text(alt)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: cacheKey) { await load() }
        .sheet(isPresented: $showFullSize) {
            fullSizePreview
                .allowsAppTermination()
        }
    }

    private func copyButton(_ image: NSImage) -> some View {
        Button {
            copyImage(image)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 9, weight: .semibold))
                Text(copied ? "已复制" : "复制")
                    .font(.system(size: 10))
            }
            .foregroundStyle(copied ? Color.green : Color.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Capsule().fill(.regularMaterial))
            .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.20)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(8)
        .help("复制图片")
    }

    @ViewBuilder
    private var fullSizePreview: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(alt.isEmpty ? "图片预览" : alt)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                if let localURL {
                    Text(localURL.lastPathComponent)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if let image {
                    Button {
                        copyImage(image)
                    } label: {
                        Label("复制图片", systemImage: "doc.on.doc")
                    }
                }
                Button("关闭") { showFullSize = false }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            Divider()
            if let image {
                ScrollView([.horizontal, .vertical]) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: max(120, image.size.width),
                               height: max(80, image.size.height))
                        .padding(16)
                }
                .background(Color(nsColor: .windowBackgroundColor))
            }
        }
        .frame(minWidth: 480, minHeight: 360)
    }

    @MainActor
    private func load() async {
        failed = false
        image = nil
        localURL = nil

        if let cached = MarkdownImageCache.shared.object(forKey: cacheKey as NSString) {
            image = cached
            localURL = MarkdownImageResolver.fileURL(for: source, baseDirectories: baseDirectories)
            return
        }

        let trimmed = source.trimmingCharacters(in: .whitespaces)
        if let remote = MarkdownImageResolver.remoteURL(for: trimmed) {
            do {
                let (data, _) = try await URLSession.shared.data(from: remote)
                guard let loaded = NSImage(data: data) else {
                    failed = true
                    return
                }
                MarkdownImageCache.shared.setObject(loaded, forKey: cacheKey as NSString)
                image = loaded
            } catch {
                failed = true
            }
            return
        }

        if let fileURL = MarkdownImageResolver.fileURL(for: trimmed, baseDirectories: baseDirectories),
           let loaded = NSImage(contentsOf: fileURL) {
            MarkdownImageCache.shared.setObject(loaded, forKey: cacheKey as NSString)
            image = loaded
            localURL = fileURL
        } else {
            failed = true
        }
    }

    private func copyImage(_ image: NSImage) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
        copied = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            copied = false
        }
    }

    private func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

/// 表格：可横向滚动
private struct MarkdownTableView: View {
    let header: [String]
    let rows: [[String]]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    ForEach(header.indices, id: \.self) { index in
                        Text(MarkdownParser.inline(header[index]))
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                Divider()
                ForEach(rows.indices, id: \.self) { row in
                    GridRow {
                        ForEach(rows[row].indices, id: \.self) { column in
                            Text(MarkdownParser.inline(rows[row][column]))
                                .font(.system(size: 12))
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            .padding(10)
        }
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.18)))
    }
}

import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Markdown 编辑器：在系统 TextEditor 之外补上「粘贴图片 / 拖入图片」，其余行为保持一致
struct MarkdownTextEditor: NSViewRepresentable {
    @Binding var text: String
    /// 粘贴或拖入图片时回调，返回要插入正文的 Markdown 片段（返回 nil 则退回默认粘贴）
    var onPasteImage: ((NSImage, String) -> String?)?
    /// 拿到图片文件地址时的回调（直接拷贝文件字节，比先解码再编码更稳）
    var onPasteImageFile: ((URL, String) -> String?)?
    /// 分栏模式下的滚动同步（nil 表示不参与同步）
    var sync: MarkdownSplitSync? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor
        scrollView.borderType = .noBorder

        let textView = MarkdownTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 320))
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.textColor = .textColor
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.isEditable = true
        textView.isSelectable = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude,
                                  height: CGFloat.greatestFiniteMagnitude)
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.lineFragmentPadding = 4
        textView.textContainerInset = NSSize(width: 4, height: 10)
        textView.usesFindBar = true
        // 写 Markdown 时不要被智能标点 / 自动替换改坏语法
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.string = text
        textView.onPasteImage = onPasteImage
        textView.onPasteImageFile = onPasteImageFile

        scrollView.documentView = textView
        context.coordinator.attach(to: scrollView)
        context.coordinator.observeScrolling(scrollView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? MarkdownTextView else { return }
        context.coordinator.parent = self
        context.coordinator.attach(to: scrollView)
        textView.onPasteImage = onPasteImage
        textView.onPasteImageFile = onPasteImageFile
        guard textView.string != text else { return }

        // 外部改动（例如「插入图片」追加到末尾）时同步内容并收拾光标
        let previous = textView.string
        let selection = textView.selectedRange()
        textView.string = text
        let length = (text as NSString).length
        if text.hasPrefix(previous) {
            textView.setSelectedRange(NSRange(location: length, length: 0))
        } else {
            textView.setSelectedRange(NSRange(location: min(selection.location, length), length: 0))
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate, MarkdownScrollSyncTarget {
        var parent: MarkdownTextEditor
        weak var scrollView: NSScrollView?

        /// 行首字符位置缓存：滚动时按顶部字符索引二分出行号
        private var cachedLineStarts: [Int]?
        private var cachedLineText: String?

        init(_ parent: MarkdownTextEditor) {
            self.parent = parent
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        /// 绑定滚动视图，并把自身注册成同步器的编辑器句柄
        func attach(to scrollView: NSScrollView) {
            self.scrollView = scrollView
            parent.sync?.editorTarget = self
        }

        /// 监听滚动：编辑器滚动后上报视口顶部行号
        func observeScrolling(_ scrollView: NSScrollView) {
            scrollView.contentView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self,
                                                   selector: #selector(boundsDidChange(_:)),
                                                   name: NSView.boundsDidChangeNotification,
                                                   object: scrollView.contentView)
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            cachedLineText = nil
            cachedLineStarts = nil
            guard parent.text != textView.string else { return }
            parent.text = textView.string
        }

        @objc private func boundsDidChange(_ notification: Notification) {
            guard let sync = parent.sync, let line = currentTopLine() else { return }
            sync.editorDidScroll(toLine: line)
        }

        // MARK: - MarkdownScrollSyncTarget

        func currentTopLine() -> Int? {
            guard let textView = scrollView?.documentView as? NSTextView else { return nil }
            return topLine(in: textView)
        }

        /// 预览滚动时把编辑器滚到对应源码行
        func syncScroll(toLine line: Int) {
            guard let scrollView,
                  let textView = scrollView.documentView as? MarkdownTextView,
                  let layoutManager = textView.layoutManager,
                  let container = textView.textContainer else { return }

            let text = textView.string
            let starts = lineStarts(for: text)
            guard !starts.isEmpty else { return }

            let index = min(max(line, 0), starts.count - 1)
            let start = starts[index]
            let end = index + 1 < starts.count ? starts[index + 1] : (text as NSString).length
            let length = end - start
            guard length > 0 else { return }

            let glyphRange = layoutManager.glyphRange(forCharacterRange: NSRange(location: start, length: length),
                                                      actualCharacterRange: nil)
            var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: container)
            rect.origin.y += textView.textContainerOrigin.y

            let clipView = scrollView.contentView
            let maxOffset = max(0, textView.bounds.height - clipView.bounds.height)
            let target = min(max(0, rect.minY), maxOffset)
            guard abs(clipView.bounds.origin.y - target) > 0.5 else { return }
            clipView.scroll(to: NSPoint(x: clipView.bounds.origin.x, y: target))
            scrollView.reflectScrolledClipView(clipView)
        }

        // MARK: - 行号换算

        private func topLine(in textView: NSTextView) -> Int? {
            guard let layoutManager = textView.layoutManager,
                  let container = textView.textContainer else { return nil }
            let visible = textView.visibleRect
            guard visible.height > 0 else { return nil }

            let origin = textView.textContainerOrigin
            let point = NSPoint(x: 1, y: max(0, visible.minY - origin.y))
            let glyphIndex = layoutManager.glyphIndex(for: point, in: container)
            let characterIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)

            let starts = lineStarts(for: textView.string)
            guard !starts.isEmpty else { return 0 }
            return lineIndex(forCharacter: characterIndex, in: starts)
        }

        private func lineIndex(forCharacter index: Int, in starts: [Int]) -> Int {
            var low = 0
            var high = starts.count - 1
            while low < high {
                let mid = (low + high + 1) / 2
                if starts[mid] <= index {
                    low = mid
                } else {
                    high = mid - 1
                }
            }
            return low
        }

        /// 每行起始字符位置；文本变化时重建
        private func lineStarts(for text: String) -> [Int] {
            if cachedLineText == text, let cached = cachedLineStarts { return cached }

            var starts: [Int] = [0]
            let content = text as NSString
            var searchStart = 0
            while searchStart < content.length {
                let range = content.range(of: "\n",
                                          options: [],
                                          range: NSRange(location: searchStart, length: content.length - searchStart))
                guard range.location != NSNotFound else { break }
                starts.append(range.location + 1)
                searchStart = range.location + 1
            }

            cachedLineText = text
            cachedLineStarts = starts
            return starts
        }
    }
}

/// 支持粘贴 / 拖入图片的 NSTextView
final class MarkdownTextView: NSTextView {
    var onPasteImage: ((NSImage, String) -> String?)?
    var onPasteImageFile: ((URL, String) -> String?)?

    override func paste(_ sender: Any?) {
        if insertImageFromPasteboard() { return }
        super.paste(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if insertImageFromDrag(sender) { return true }
        return super.performDragOperation(sender)
    }

    // MARK: - 粘贴

    private func insertImageFromPasteboard() -> Bool {
        let pasteboard = NSPasteboard.general
        let text = (pasteboard.string(forType: .string) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // 复制的是一段普通文字：按文本粘贴；只有「整条文字就是一个图片地址」时才当图片处理
        // （很多 App 复制图片时剪贴板里会同时带一条图片路径，不能因此退化成粘贴路径）
        if !text.isEmpty, !MarkdownImageResolver.looksLikeImageReference(text) {
            return false
        }

        // 1. Finder 里复制的图片文件（QQ 等截图工具也可能只给 file-url）
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                             options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let url = urls.first(where: MarkdownImageResolver.isImageFile),
           insertFile(url) {
            return true
        }

        // 2. 剪贴板文字就是本地图片路径（/Users/…、~/…、file://…）
        if let local = MarkdownImageResolver.localFileURL(for: text),
           MarkdownImageResolver.isImageFile(local) {
            if insertFile(local) { return true }
            // 文件已经被截图工具清掉时，至少插入图片引用，绝不把路径当文字粘进去
            insertSnippet("![\(MarkdownImageResolver.displayName(for: text))](<\(local.path)>)")
            return true
        }

        // 3. 剪贴板文字是网络图片地址：直接插入远程引用，不必下载
        if let remote = MarkdownImageResolver.remoteURL(for: text),
           MarkdownImageResolver.isImageFile(remote) {
            let name = MarkdownImageResolver.displayName(for: remote.absoluteString)
            insertSnippet("![\(name)](<\(remote.absoluteString)>)")
            return true
        }

        // 4. 位图（复制图片、截图后按 Cmd+V）
        let imageTypes: [NSPasteboard.PasteboardType] = [.png, .tiff]
        if pasteboard.availableType(from: imageTypes) != nil,
           let image = NSImage(pasteboard: pasteboard) {
            return insert(image, name: "图片")
        }

        return false
    }

    private func insertImageFromDrag(_ sender: NSDraggingInfo) -> Bool {
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                               options: [.urlReadingFileURLsOnly: true]) as? [URL],
              let url = urls.first(where: MarkdownImageResolver.isImageFile) else { return false }
        return insertFile(url)
    }

    // MARK: - 插入

    /// 优先把文件原样拷进数据目录；拿不到文件再退回内存里的位图
    private func insertFile(_ url: URL) -> Bool {
        let name = url.deletingPathExtension().lastPathComponent
        if let onPasteImageFile, let snippet = onPasteImageFile(url, name) {
            insertSnippet(snippet)
            return true
        }
        guard let image = NSImage(contentsOf: url) else { return false }
        return insert(image, name: name)
    }

    private func insert(_ image: NSImage, name: String) -> Bool {
        guard let onPasteImage, let snippet = onPasteImage(image, name) else { return false }
        insertSnippet(snippet)
        return true
    }

    /// 在光标处插入片段；图片只有独占一行才会被预览成图片，所以按需补换行
    private func insertSnippet(_ snippet: String) {
        let range = selectedRange()
        let content = string as NSString
        var leading = ""
        var trailing = ""

        if range.location > 0, content.character(at: range.location - 1) != 10 {
            leading = "\n\n"
        }
        let tail = range.location + range.length
        if tail < content.length, content.character(at: tail) != 10 {
            trailing = "\n"
        }

        insertText(leading + snippet + trailing, replacementRange: range)
    }
}

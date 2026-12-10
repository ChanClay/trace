import Foundation
import Combine
import CoreGraphics

/// 编辑器一侧接收滚动指令的句柄（由 MarkdownTextEditor 的 Coordinator 实现）
protocol MarkdownScrollSyncTarget: AnyObject {
    /// 把编辑器滚动到指定源码行（行号从 0 开始），让该行贴着视口顶部
    func syncScroll(toLine line: Int)
    /// 当前视口顶部所在的源码行
    func currentTopLine() -> Int?
}

/// 分栏模式下「源码编辑器 ↔ 预览」的滚动同步。
///
/// 两边都以「源码行号」为基准对齐：
/// - 编辑器滚动 → 上报视口顶部行号 → 预览滚动到包含该行的块
/// - 预览滚动 → 用块的位置换算成源码行号 → 编辑器滚动到该行
///
/// 程序性滚动会引发对侧的回流事件，用 driver + 时间窗抑制，避免两边互相拉扯。
/// 只在 UI 主线程使用。
final class MarkdownSplitSync: ObservableObject {
    /// 一次同步信号，token 让相同行号的连续推送也能触发滚动
    struct LineSignal: Equatable {
        let line: Int
        let token: Int
    }

    /// 预览块在内容坐标系中的位置
    struct BlockFrame: Equatable {
        let minY: CGFloat
        let height: CGFloat
    }

    /// 预览块与源码行的对应关系
    struct BlockSpan: Equatable {
        let id: Int
        let lines: Range<Int>
    }

    /// 编辑器滚动后，预览需要对齐到的源码行
    @Published private(set) var previewFocus: LineSignal?

    /// 编辑器句柄（弱引用，编辑器视图销毁后自动失效）
    weak var editorTarget: MarkdownScrollSyncTarget?

    /// 预览块的源码行范围（预览渲染时更新）
    private(set) var spans: [BlockSpan] = []
    /// 各块在预览内容坐标系中的位置（预览布局时更新）
    private(set) var frames: [Int: BlockFrame] = [:]

    private var token = 0
    private var lastDriver: Driver = .none
    private var lastDriverAt = Date.distantPast
    private var lastEditorLine: Int?
    private var lastPreviewLine: Int?
    /// 程序性滚动引起的回流事件在这个时间窗内被忽略
    private let suppressWindow: TimeInterval = 0.2

    private enum Driver {
        case none
        case editor
        case preview
    }

    /// 切换笔记 / 退出分栏时清空状态
    func reset() {
        token = 0
        lastDriver = .none
        lastDriverAt = .distantPast
        lastEditorLine = nil
        lastPreviewLine = nil
        previewFocus = nil
        spans = []
        frames = [:]
    }

    func update(spans newSpans: [BlockSpan]) {
        guard newSpans != spans else { return }
        spans = newSpans
        let validIDs = Set(newSpans.map(\.id))
        frames = frames.filter { validIDs.contains($0.key) }
    }

    func update(frame: BlockFrame, forBlock id: Int) {
        guard frames[id] != frame else { return }
        frames[id] = frame
    }

    // MARK: - 编辑器驱动预览

    func editorDidScroll(toLine line: Int) {
        guard line != lastEditorLine else { return }
        guard !shouldIgnore(.editor) else { return }
        lastEditorLine = line
        lastDriver = .editor
        lastDriverAt = Date()
        token += 1
        previewFocus = LineSignal(line: line, token: token)
    }

    /// 进入分栏 / 切换笔记后，主动把预览对齐到编辑器当前位置
    func refreshFromEditor() {
        guard let target = editorTarget else { return }
        // 编辑器刚创建、还没完成布局时按顶部处理
        let line = target.currentTopLine() ?? 0
        lastEditorLine = line
        lastDriver = .editor
        lastDriverAt = Date()
        token += 1
        previewFocus = LineSignal(line: line, token: token)
    }

    // MARK: - 预览驱动编辑器

    func previewDidScroll(toLine line: Int) {
        guard line != lastPreviewLine else { return }
        guard !shouldIgnore(.preview) else { return }
        lastPreviewLine = line
        lastDriver = .preview
        lastDriverAt = Date()
        editorTarget?.syncScroll(toLine: line)
    }

    private func shouldIgnore(_ side: Driver) -> Bool {
        guard lastDriver != .none, lastDriver != side else { return false }
        return Date().timeIntervalSince(lastDriverAt) < suppressWindow
    }
}

import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var updateChecker = UpdateChecker.shared
    @State private var apiKey = ""
    @State private var isTesting = false
    @State private var testResult: String?
    @State private var testSucceeded = false
    /// 主窗口当前记录的大小与位置
    @State private var windowFrame = WindowFrameStore.load() ?? .default

    private let weekdayOptions: [(Int, String)] = [
        (2, "周一"),
        (3, "周二"),
        (4, "周三"),
        (5, "周四"),
        (6, "周五"),
        (7, "周六"),
        (1, "周日")
    ]

    var body: some View {
        TabView {
            reportTab
                .tabItem { Label("周报", systemImage: "doc.text") }
            aiTab
                .tabItem { Label("月报 AI", systemImage: "sparkles") }
            projectTab
                .tabItem { Label("项目", systemImage: "folder") }
            windowTab
                .tabItem { Label("窗口", systemImage: "macwindow") }
            dataTab
                .tabItem { Label("数据", systemImage: "externaldrive") }
            aboutTab
                .tabItem { Label("关于", systemImage: "info.circle") }
        }
        .frame(width: 520, height: 420)
        .onAppear {
            apiKey = SecretStore.read()
            windowFrame = WindowFrameStore.load() ?? .default
        }
    }

    private var reportTab: some View {
        Form {
            Picker("一周起始日", selection: Binding(
                get: { store.settings.firstWeekday },
                set: { store.settings.firstWeekday = $0; store.save() }
            )) {
                ForEach(weekdayOptions, id: \.0) { option in
                    Text(option.1).tag(option.0)
                }
            }
            Picker("周报标题范围", selection: Binding(
                get: { store.settings.weekRangeMode },
                set: { store.settings.weekRangeMode = $0; store.save() }
            )) {
                ForEach(WeekRangeMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            Toggle("报表包含其它未完成事项", isOn: Binding(
                get: { store.settings.includePendingInReport },
                set: { store.settings.includePendingInReport = $0; store.save() }
            ))
            Text("默认报表只收录「已完成」和「持续事项」；打开该开关后，普通待办与进行中的事项也会一并写入。进行中的持续事项每一期周报 / 月报都会收录。")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("报表按完成时间归期：已完成的事项计入其完成日期所在的那一周 / 那一月（未记录完成时间时按计划日期）；未完成的事项按计划日期归期。")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("一周按工作周划分：周一 ~ 周五。周六、周日的待办归入其所在的那个工作周，不会遗漏；界面与周报标题都会提示本周包含的周末事项数量。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    private var aiTab: some View {
        Form {
            Toggle("使用 AI 生成月报", isOn: Binding(
                get: { store.settings.llmEnabled },
                set: { store.settings.llmEnabled = $0; store.save() }
            ))
            TextField("接口地址", text: Binding(
                get: { store.settings.llmBaseURL },
                set: { store.settings.llmBaseURL = $0; store.save() }
            ))
            TextField("模型名称", text: Binding(
                get: { store.settings.llmModel },
                set: { store.settings.llmModel = $0; store.save() }
            ))
            SecureField("API 密钥", text: $apiKey)
                .onChange(of: apiKey) { _, newValue in
                    SecretStore.write(newValue)
                }
            HStack(spacing: 8) {
                Button("测试连接") {
                    Task { await testConnection() }
                }
                .disabled(isTesting)
                if isTesting {
                    ProgressView()
                        .controlSize(.small)
                }
                if let result = testResult {
                    Text(result)
                        .font(.caption)
                        .foregroundStyle(testSucceeded ? Color.green : Color.red)
                        .lineLimit(2)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("月报篇幅")
                    Spacer()
                    Text("\(store.settings.llmMonthlyLength) 字")
                        .foregroundStyle(.secondary)
                }
                Slider(value: Binding(
                    get: { Double(store.settings.llmMonthlyLength) },
                    set: { store.settings.llmMonthlyLength = Int($0); store.save() }
                ), in: 150...800, step: 50)
            }
            Text("兼容 OpenAI 聊天补全协议（Chat Completions），例如 DeepSeek、Kimi、通义等均可直接填写。密钥保存在系统钥匙串，另在 ~/Library/Application Support/Trace/credentials.json（仅本机、权限 600）留一份备份：应用签名变化导致钥匙串读不到时会自动恢复，不用重填；密钥不会写入 data.json，也不会上传。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    private func testConnection() async {
        isTesting = true
        testResult = nil
        defer { isTesting = false }
        do {
            let reply = try await LLMClient.testConnection(settings: store.settings, apiKey: apiKey)
            testSucceeded = true
            testResult = "连接成功，模型回复：\(reply)"
        } catch {
            testSucceeded = false
            testResult = error.localizedDescription
        }
    }

    /// 项目：默认项目
    private var projectTab: some View {
        Form {
            Picker("默认项目", selection: Binding(
                get: { store.defaultProjectID },
                set: { store.setDefaultProject($0) }
            )) {
                Text("未设置（使用第一个项目）").tag(UUID?.none)
                ForEach(store.orderedProjects()) { project in
                    Text(project.name).tag(UUID?.some(project.id))
                }
            }
            Text("主面板在「全部待办」视图下快捷新建卡片时，会自动归属到默认项目，不用每次手动切换所属项目；在某个项目的视图下则直接归属该项目。侧栏项目右键菜单也可直接「设为默认项目」。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    /// 窗口：主窗口大小与位置（每次打开沿用）
    private var windowTab: some View {
        Form {
            HStack {
                Text("窗口大小")
                Spacer()
                Text(windowFrame.sizeText)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Text("窗口位置")
                Spacer()
                Text(windowFrame.originText)
                    .foregroundStyle(.secondary)
            }
            Text("每次打开 Trace 都会沿用这里记录的宽、高与顶部距离，左右则始终在所属屏幕上居中；拖动或缩放主窗口后会自动更新，下次打开即以此为准。")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("恢复默认窗口大小与位置") {
                WindowFrameStore.clear()
                MainWindow.applyDefaultFrame()
                refreshWindowFrame()
            }
            Text("默认窗口：\(WindowFrame.default.sizeText)，在所属屏幕左右居中，顶部距屏幕顶 \(Int(WindowFrame.defaultTopOffset)) pt。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            refreshWindowFrame()
        }
    }

    /// 刷新窗口页显示的实际大小与位置
    private func refreshWindowFrame() {
        if let live = MainWindow.currentFrame() {
            windowFrame = live
        }
    }

    private var dataTab: some View {
        Form {
            Toggle("已完成事项自动归档", isOn: Binding(
                get: { store.settings.autoArchive },
                set: {
                    store.settings.autoArchive = $0
                    store.save()
                    store.archiveExpiredTodos()
                }
            ))
            Picker("归档时机", selection: Binding(
                get: { store.settings.archiveRule },
                set: {
                    store.settings.archiveRule = $0
                    store.save()
                    store.archiveExpiredTodos()
                }
            )) {
                ForEach(ArchiveRule.allCases) { rule in
                    Text(rule.label).tag(rule)
                }
            }
            if store.settings.archiveRule == .afterDays {
                HStack {
                    Text("完成后多少天归档")
                    Spacer()
                    Text("\(store.settings.archiveAfterDays) 天")
                    Stepper("", value: Binding(
                        get: { store.settings.archiveAfterDays },
                        set: {
                            store.settings.archiveAfterDays = $0
                            store.save()
                            store.archiveExpiredTodos()
                        }
                    ), in: 1...180, step: 1)
                    .labelsHidden()
                    .frame(width: 110)
                }
            } else {
                Text("按自然月归档：进入下一个自然月后，上个月完成的事项会自动归档（例：10 月完成的事项在 11 月 1 日自动归档）；本月完成的事项仍留在看板。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Toggle("归档事项仍计入周报 / 月报", isOn: Binding(
                get: { store.settings.includeArchivedInReport },
                set: { store.settings.includeArchivedInReport = $0; store.save() }
            ))
            Text("归档后事项默认不在看板显示，可在侧栏「归档」中查看或恢复。")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Button("导出数据 (JSON)") {
                    guard let data = store.exportData() else { return }
                    let panel = NSSavePanel()
                    panel.nameFieldStringValue = "ai-report-data.json"
                    panel.allowedContentTypes = [.json]
                    if panel.runModal() == .OK, let url = panel.url {
                        try? data.write(to: url)
                        store.showToast("已导出")
                    }
                }
                Button("导入数据 (JSON)") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.json]
                    if panel.runModal() == .OK, let url = panel.url,
                       let data = try? Data(contentsOf: url) {
                        if store.importData(data) {
                            store.showToast("导入成功")
                        } else {
                            store.showToast("导入失败")
                        }
                    }
                }
            }
            Text("数据默认保存在 ~/Library/Application Support/Trace/data.json")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("当前共 \(store.todos.count) 条待办，\(store.projects.count) 个项目。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    /// 关于：版本信息与更新检查
    private var aboutTab: some View {
        Form {
            HStack {
                Text("当前版本")
                Spacer()
                Text(updateChecker.versionText)
                    .foregroundStyle(.secondary)
            }
            Toggle("启动时自动检查更新", isOn: $updateChecker.autoCheckEnabled)
            HStack(spacing: 8) {
                Button("检查更新") {
                    updateChecker.check()
                }
                .disabled(updateChecker.isChecking)
                if updateChecker.isChecking {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(updateChecker.summaryText)
                    .font(.caption)
                    .foregroundStyle(summaryColor)
                    .lineLimit(2)
            }
            if case .available(let info) = updateChecker.state {
                HStack(spacing: 8) {
                    Button("下载 \(info.version)") {
                        updateChecker.openDownload(info)
                    }
                    Button("更新说明") {
                        updateChecker.openPage(info)
                    }
                    if !updateChecker.isSkipped(info) {
                        Button("忽略此版本") {
                            updateChecker.skip(info)
                        }
                    }
                }
                if !info.notes.isEmpty {
                    ScrollView {
                        Text(info.notes)
                            .font(.caption)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 88)
                }
            }
            Text("更新来自 GitHub Releases：只请求 api.github.com 查询最新版本号，不会上传任何本地数据。下载后把 Trace.app 覆盖到「应用程序」即完成升级，数据保存在 ~/Library/Application Support/Trace，不受影响。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    private var summaryColor: Color {
        switch updateChecker.state {
        case .failed: return .red
        case .available: return .green
        default: return .secondary
        }
    }
}

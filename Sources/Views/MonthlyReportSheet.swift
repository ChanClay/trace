import SwiftUI
import AppKit

enum MonthlyMode: String, CaseIterable, Identifiable {
    case local
    case ai

    var id: String { rawValue }

    var title: String {
        switch self {
        case .local: return "本地模板"
        case .ai: return "AI 生成"
        }
    }
}

struct MonthlyReportSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var month = Date()
    @State private var mode: MonthlyMode = .local
    @State private var aiText = ""
    @State private var isGenerating = false
    @State private var errorText = ""
    @StateObject private var feedback = ReportFeedback()

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            preview
            Divider()
            footerBar
        }
        .frame(width: 680, height: 560)
        .overlay(alignment: .bottom) {
            if let message = feedback.message {
                ReportFeedbackToast(text: message)
                    .padding(.bottom, 54)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: feedback.message)
        .onAppear {
            month = DateHelper.startOfMonth(Date())
            mode = store.settings.llmEnabled ? .ai : .local
        }
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            Text("月报")
                .font(.system(size: 18, weight: .semibold))
            HStack(spacing: 4) {
                Button { month = DateHelper.addMonths(month, -1) } label: { Image(systemName: "chevron.left") }
                Text(DateHelper.monthTitle(month))
                    .font(.callout.monospacedDigit())
                    .frame(minWidth: 84)
                Button { month = DateHelper.addMonths(month, 1) } label: { Image(systemName: "chevron.right") }
            }
            .buttonStyle(.bordered)
            Picker("", selection: $mode) {
                ForEach(MonthlyMode.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 150)
            if mode == .ai {
                Text(store.settings.llmModel)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            if mode == .ai {
                Button {
                    Task { await generateAI() }
                } label: {
                    if isGenerating {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("生成")
                    }
                }
                .disabled(isGenerating)
            }
            Spacer()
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

    private var preview: some View {
        VStack(spacing: 0) {
            if mode == .ai && SecretStore.read().isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                    Text("尚未配置 API 密钥，无法调用 AI 生成月报。")
                        .font(.system(size: 11))
                    Spacer()
                    Button("去设置") { openSettings() }
                        .buttonStyle(.link)
                        .font(.system(size: 11))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.10))
            }
            if !errorText.isEmpty {
                HStack {
                    Text(errorText)
                        .font(.caption)
                        .foregroundStyle(.red)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background(Color.red.opacity(0.08))
            }
            ScrollView {
                Text(previewText)
                    .font(.system(size: 13))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var previewText: String {
        if mode == .ai {
            return aiText.isEmpty ? "点击「生成」按钮，由 AI 根据本月工作记录撰写月报。" : aiText
        }
        return localText.isEmpty ? "本月暂无工作记录。" : localText
    }

    /// 本地模板月报实时计算
    private var localText: String {
        ReportBuilder.monthlySummary(todos: store.reportTodos(),
                                     projects: store.orderedProjects(),
                                     settings: store.settings,
                                     month: month)
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
            Button {
                if let url = FileHelper.save(text: previewText, suggestedName: "月报-\(DateHelper.monthTitle(month)).md") {
                    feedback.show("已保存到 \(url.lastPathComponent)")
                }
            } label: {
                Label("另存为...", systemImage: "square.and.arrow.down")
            }
            Spacer()
            Button {
                ClipboardHelper.copy(previewText)
                feedback.show("月报已复制")
            } label: {
                Label("复制", systemImage: "doc.on.doc")
            }
            Button("关闭") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }

    private func generateAI() async {
        isGenerating = true
        errorText = ""
        defer { isGenerating = false }
        let digest = ReportBuilder.monthlyDigest(todos: store.reportTodos(),
                                                 projects: store.orderedProjects(),
                                                 settings: store.settings,
                                                 month: month)
        let key = SecretStore.read()
        do {
            let text = try await LLMClient.generateMonthlySummary(digest: digest,
                                                                  settings: store.settings,
                                                                  apiKey: key)
            aiText = text
        } catch {
            errorText = error.localizedDescription
        }
    }
}

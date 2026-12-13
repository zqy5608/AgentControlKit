#if os(iOS)
import SwiftUI

struct TaskComposerView: View {
    @ObservedObject var viewModel: CompanionViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedWorkspaceID: String?
    @State private var prompt: String
    @State private var selectedMode = ComposerMode.fast
    @State private var selectedModel = ComposerModelChoice.defaultValue

    init(viewModel: CompanionViewModel, initialPrompt: String = "") {
        self.viewModel = viewModel
        self._prompt = State(initialValue: initialPrompt)
    }

    var body: some View {
        CompanionScreen {
            composerHero
            workspaceCard
            modeCard
            promptCard
            modelCard
            launchCard
            errorCard
        }
        .navigationTitle("新运行")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: selectDefaultWorkspace)
        .onChange(of: viewModel.workspaces) { _ in
            selectDefaultWorkspace()
        }
    }

    private var composerHero: some View {
        CompanionCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("从手机启动 Codex")
                    .font(.title2.weight(.semibold))
                Text("工作区和运行时仍在 Mac 上，iPhone 只发送意图并跟进结果。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var workspaceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CompanionSectionTitle(title: "工作区")
            if viewModel.workspaces.isEmpty {
                CompanionUnavailableView("没有允许的工作目录", systemImage: "folder.badge.questionmark", message: "请先在 Mac 端添加可启动的位置。")
            } else {
                CompanionCard {
                    Picker("目录", selection: selectedWorkspaceBinding) {
                        ForEach(viewModel.workspaces) { workspace in
                            Text(workspace.displayName)
                                .tag(workspace.id)
                        }
                    }

                    if let selectedWorkspace {
                        Text(selectedWorkspace.path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                }
            }
        }
    }

    private var modeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CompanionSectionTitle(title: "运行模式", subtitle: "模式会转换成自有提示词，不依赖第三方实现。")
            CompanionCard {
                Picker("运行模式", selection: $selectedMode) {
                    ForEach(ComposerMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Text(selectedMode.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
            }
        }
    }

    private var promptCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CompanionSectionTitle(title: "指令", subtitle: "可直接写任务，也可以插入命令模板。")
            CompanionCard {
                VStack(alignment: .leading, spacing: 12) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(PromptTemplate.allCases) { template in
                                CompanionActionChip(title: template.title, systemImage: template.systemImage) {
                                    insert(template.text)
                                }
                            }
                        }
                    }

                    TextEditor(text: $prompt)
                        .frame(minHeight: 170)
                        .padding(10)
                        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
    }

    private var modelCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CompanionSectionTitle(title: "模型")
            CompanionCard {
                Picker("模型", selection: $selectedModel) {
                    ForEach(ComposerModelChoice.allCases) { model in
                        Text(model.title).tag(model)
                    }
                }
            }
        }
    }

    private var launchCard: some View {
        Button {
            Task { await startTask() }
        } label: {
            Label(viewModel.isWorking ? "启动中" : "启动运行", systemImage: viewModel.isWorking ? "hourglass" : "paperplane.fill")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(!canStart)
    }

    @ViewBuilder
    private var errorCard: some View {
        if let errorMessage = viewModel.errorMessage {
            CompanionCard {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        }
    }

    private var selectedWorkspaceBinding: Binding<String> {
        Binding(
            get: { selectedWorkspaceID ?? viewModel.workspaces.first?.id ?? "" },
            set: { selectedWorkspaceID = $0 }
        )
    }

    private var canStart: Bool {
        selectedWorkspace != nil
            && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !viewModel.isWorking
    }

    private var selectedWorkspace: CompanionWorkspace? {
        let id = selectedWorkspaceID ?? viewModel.workspaces.first?.id
        return viewModel.workspaces.first { $0.id == id }
    }

    private var composedPrompt: String {
        selectedMode.apply(to: prompt.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func selectDefaultWorkspace() {
        guard selectedWorkspace == nil else { return }
        selectedWorkspaceID = viewModel.workspaces.first?.id
    }

    private func insert(_ text: String) {
        if prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            prompt = text
        } else {
            prompt += "\n\(text)"
        }
    }

    private func startTask() async {
        guard let selectedWorkspace else { return }
        if await viewModel.startCodexTask(
            cwd: selectedWorkspace.path,
            prompt: composedPrompt,
            model: selectedModel.modelValue
        ) {
            dismiss()
        }
    }
}

private enum ComposerMode: String, CaseIterable, Identifiable {
    case fast
    case plan

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fast:
            return "快速"
        case .plan:
            return "计划"
        }
    }

    var detail: String {
        switch self {
        case .fast:
            return "直接执行，适合明确的小改动。"
        case .plan:
            return "先梳理步骤和风险，再开始执行，适合大改造。"
        }
    }

    func apply(to prompt: String) -> String {
        switch self {
        case .fast:
            return prompt
        case .plan:
            return "先给出简短执行计划，确认关键风险后再按计划实现。\n\n\(prompt)"
        }
    }
}

private enum ComposerModelChoice: String, CaseIterable, Identifiable {
    case defaultValue
    case gpt55
    case gpt52

    var id: String { rawValue }

    var title: String {
        switch self {
        case .defaultValue:
            return "Mac 默认"
        case .gpt55:
            return "GPT-5.5"
        case .gpt52:
            return "GPT-5.2"
        }
    }

    var modelValue: String? {
        switch self {
        case .defaultValue:
            return nil
        case .gpt55:
            return "gpt-5.5"
        case .gpt52:
            return "gpt-5.2"
        }
    }
}

private enum PromptTemplate: String, CaseIterable, Identifiable {
    case status
    case review
    case tests
    case compact

    var id: String { rawValue }

    var title: String {
        switch self {
        case .status:
            return "状态"
        case .review:
            return "Review"
        case .tests:
            return "测试"
        case .compact:
            return "压缩"
        }
    }

    var systemImage: String {
        switch self {
        case .status:
            return "waveform.path.ecg"
        case .review:
            return "magnifyingglass"
        case .tests:
            return "checkmark.seal"
        case .compact:
            return "rectangle.compress.vertical"
        }
    }

    var text: String {
        switch self {
        case .status:
            return "/status"
        case .review:
            return "/review"
        case .tests:
            return "运行相关测试并修复失败。"
        case .compact:
            return "/compact"
        }
    }
}
#endif

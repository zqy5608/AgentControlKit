import AgentControlCore
import SwiftUI

struct DashboardView: View {
    @ObservedObject var model: AgentControlAppModel

    var body: some View {
        let text = model.text

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HeaderView(
                    title: "Agent Control",
                    subtitle: text.t("本机原生控制台", "Native local control console"),
                    systemImage: "command.circle"
                ) {
                    Button {
                        Task { await model.refresh() }
                    } label: {
                        Label(text.t("刷新", "Refresh"), systemImage: "arrow.clockwise")
                    }

                    Button {
                        Task { await model.toggleGateway() }
                    } label: {
                        Label {
                            Text(model.isGatewayRunning ? text.t("停止本地桥", "Stop Bridge") : text.t("启动本地桥", "Start Bridge"))
                        } icon: {
                            LocalBridgeIcon(size: .inline, isRunning: model.isGatewayRunning, isProminent: true)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
                    MetricTile(title: text.t("会话", "Sessions"), value: "\(model.sessions.count)", systemImage: "bubble.left.and.bubble.right")
                    MetricTile(title: text.t("工作区", "Workspaces"), value: "\(model.workspaces.count)", systemImage: "folder")
                    MetricTile(title: text.t("已配对设备", "Paired Devices"), value: "\(model.pairedDevices.count)", systemImage: "iphone")
                    MetricTile(title: text.t("Codex 模型", "Codex Model"), value: model.codexModel, systemImage: "cpu")
                    MetricTile(title: text.t("思考级别", "Reasoning"), value: model.codexReasoningEffortDisplayName, systemImage: "brain.head.profile")
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(text.t("新建会话", "New Session"))
                                .font(.headline)
                            Spacer()
                            Picker(text.t("工作区", "Workspace"), selection: $model.selectedWorkspacePath) {
                                ForEach(model.workspaces) { workspace in
                                    Text(workspace.displayName).tag(workspace.path)
                                }
                            }
                            .labelsHidden()
                            .frame(maxWidth: 260)
                            CodexModelPicker(model: model)
                                .labelsHidden()
                                .frame(maxWidth: 210)
                            CodexReasoningEffortPicker(model: model)
                                .labelsHidden()
                                .frame(maxWidth: 120)
                        }

                        TextEditor(text: $model.draftPrompt)
                            .font(.body)
                            .frame(minHeight: 110)
                            .scrollContentBackground(.hidden)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(.quaternary)
                            )

                        HStack {
                            Text(model.selectedWorkspacePath)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Text("Codex Runtime")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(model.codexModel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(model.codexReasoningEffortDisplayName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                Task { await model.createSession() }
                            } label: {
                                Label(text.t("启动", "Start"), systemImage: "play.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(model.draftPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .padding(4)
                }

                if let session = model.sessions.first {
                    RecentSessionSummary(session: session, text: text)
                }
            }
            .padding(24)
        }
    }

    private var attentionCount: Int {
        model.sessions.filter { $0.needsAttention || $0.needsApprovalResponse || $0.needsQuestionResponse }.count
    }
}

private struct RecentSessionSummary: View {
    let session: AgentSession
    let text: AppText

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(text.t("最近会话", "Recent Session"), systemImage: "clock")
                        .font(.headline)
                    Spacer()
                    Text(text.phaseText(session.phase))
                        .foregroundStyle(.secondary)
                }
                Text(session.displayTitle)
                    .font(.title3.weight(.semibold))
                if let message = session.lastMessage {
                    Text(message)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
    }
}

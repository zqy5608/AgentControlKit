import AgentControlCore
import AgentControlTelegram
import SwiftUI

struct SessionsView: View {
    @ObservedObject var model: AgentControlAppModel
    @State private var collapsedProjectIDs: Set<String> = []

    var body: some View {
        HStack(spacing: 0) {
            sessionList
                .frame(minWidth: 280, idealWidth: 330, maxWidth: 380)
            Divider()
            if let session = model.selectedSession {
                SessionDetailView(model: model, session: session)
            } else {
                EmptyStateView(
                    title: model.text.t("没有会话", "No Sessions"),
                    message: model.text.t("从总览创建一个本机会话后，这里会显示对话和控制动作。", "Create a local session from the dashboard to see the conversation and controls here."),
                    systemImage: "bubble.left"
                )
            }
        }
    }

    private var sessionList: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(model.text.t("会话", "Sessions"))
                        .font(.title2.weight(.semibold))
                    Spacer()
                    Button {
                        Task { await model.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help(model.text.t("刷新", "Refresh"))
                }

                TelegramHeaderSubscriptionActions(model: model)
            }
            .padding()

            List(selection: $model.selectedSessionID) {
                ForEach(projectGroups) { group in
                    DisclosureGroup(isExpanded: expansionBinding(for: group)) {
                        ForEach(group.sessions) { session in
                            SessionRow(session: session, text: model.text)
                                .tag(Optional(session.id))
                        }
                    } label: {
                        ProjectGroupHeader(group: group, text: model.text)
                    }
                    .disclosureGroupStyle(.automatic)
                }
            }
            .listStyle(.sidebar)
        }
    }

    private func expansionBinding(for group: SessionProjectGroup) -> Binding<Bool> {
        Binding {
            !collapsedProjectIDs.contains(group.id)
        } set: { isExpanded in
            if isExpanded {
                collapsedProjectIDs.remove(group.id)
            } else {
                collapsedProjectIDs.insert(group.id)
            }
        }
    }

    private var projectGroups: [SessionProjectGroup] {
        let grouped = Dictionary(grouping: model.sessions) { session in
            SessionProjectGroup.normalizedPath(session.cwd)
        }

        return grouped.map { path, sessions in
            SessionProjectGroup(path: path, sessions: sessions.sorted {
                if $0.lastActivity == $1.lastActivity {
                    return $0.id < $1.id
                }
                return $0.lastActivity > $1.lastActivity
            })
        }
        .sorted {
            if $0.lastActivity == $1.lastActivity {
                return $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
            return $0.lastActivity > $1.lastActivity
        }
    }
}

private struct SessionProjectGroup: Identifiable {
    let path: String
    let sessions: [AgentSession]

    var id: String { path }

    var title: String {
        let lastComponent = URL(fileURLWithPath: path, isDirectory: true).lastPathComponent
        return lastComponent.isEmpty ? path : lastComponent
    }

    func countText(_ text: AppText) -> String {
        text.t("\(sessions.count) 会话", "\(sessions.count) sessions")
    }

    var lastActivity: Date {
        sessions.map(\.lastActivity).max() ?? .distantPast
    }

    static func normalizedPath(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return NSHomeDirectory() }
        return URL(fileURLWithPath: trimmed, isDirectory: true).standardizedFileURL.path
    }
}

private struct ProjectGroupHeader: View {
    let group: SessionProjectGroup
    let text: AppText

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: "folder")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(group.title)
                    .font(.headline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(group.countText(text))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(group.path)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .textCase(nil)
        .padding(.top, 6)
    }
}

private struct SessionRow: View {
    let session: AgentSession
    let text: AppText

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(session.displayTitle)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(AppFormatters.shortID(session.id))
                    Text(text.phaseText(session.phase))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }
}

private struct SessionDetailView: View {
    @ObservedObject var model: AgentControlAppModel
    let session: AgentSession

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if let intervention = session.intervention {
                        InterventionBanner(model: model, intervention: intervention)
                    }

                    ForEach(session.conversation) { item in
                        ConversationItemView(item: item, text: model.text)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            ComposerView(model: model)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.displayTitle)
                        .font(.title2.weight(.semibold))
                        .lineLimit(1)
                    Text("\(session.provider.rawValue) · \(AppFormatters.shortID(session.id)) · \(session.cwd)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                StatusPill(
                    text: model.text.phaseText(session.phase),
                    tone: AppFormatters.sessionTone(session)
                )
            }

            HStack {
                Button {
                    Task { await model.approveSelected(forSession: false) }
                } label: {
                    Label(model.text.t("批准一次", "Approve Once"), systemImage: "checkmark")
                }
                .disabled(!session.needsApprovalResponse)

                Button {
                    Task { await model.denySelected() }
                } label: {
                    Label(model.text.t("拒绝", "Deny"), systemImage: "xmark")
                }
                .disabled(!session.needsApprovalResponse)

                Button {
                    Task { await model.backupSession(session) }
                } label: {
                    Label(model.text.t("备份会话", "Back Up Session"), systemImage: "square.and.arrow.down")
                }
                .disabled(!model.backupFeatureEnabled || model.isBackupRunning)

                Button {
                    Task { await model.backupProject(for: session) }
                } label: {
                    Label(model.text.t("备份项目", "Back Up Project"), systemImage: "folder")
                }
                .disabled(!model.backupFeatureEnabled || model.isBackupRunning)
            }
            .controlSize(.small)

            TelegramSubscriptionControls(model: model, session: session)
        }
        .padding(18)
    }
}

private struct TelegramHeaderSubscriptionActions: View {
    @ObservedObject var model: AgentControlAppModel

    var body: some View {
        if !model.telegramSubscriptions.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(model.telegramSubscriptions) { subscription in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.text.t("Telegram 用户 \(subscription.userID)", "Telegram user \(subscription.userID)"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        Button(role: .destructive) {
                            Task {
                                await model.clearTelegramSessionSubscriptions(subscription: subscription)
                            }
                        } label: {
                            Label(model.text.t("取消会话订阅", "Cancel Session Subscriptions"), systemImage: "bell.slash.fill")
                        }
                        .disabled(!hasSessionSubscriptions(subscription))
                        .help(model.text.t("取消会话和项目订阅", "Cancel session and project subscriptions"))
                        .controlSize(.small)
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    private func hasSessionSubscriptions(_ subscription: TelegramSubscription) -> Bool {
        !subscription.watchedSessionIDs.isEmpty
            || !subscription.watchedProjectIDs.isEmpty
    }
}

private struct TelegramSubscriptionControls: View {
    @ObservedObject var model: AgentControlAppModel
    let session: AgentSession

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label(model.text.t("Telegram 订阅", "Telegram Subscriptions"), systemImage: "paperplane")
                    .font(.headline)
                Spacer()
                StatusPill(
                    text: model.telegramSubscriptions.isEmpty
                        ? model.text.t("未配置", "Not Configured")
                        : model.text.t("\(model.telegramSubscriptions.count) 用户", "\(model.telegramSubscriptions.count) users"),
                    tone: model.telegramSubscriptions.isEmpty ? .inactive : .running
                )
            }

            if model.parsedAllowedTelegramUsers().isEmpty {
                Text(model.text.t("先在 Telegram 设置中添加允许用户 ID。", "Add allowed user IDs in Telegram settings first."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if model.telegramSubscriptions.isEmpty {
                Text(model.text.t("当前没有可配置的 Telegram 接收人。", "There are no configurable Telegram recipients."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.telegramSubscriptions) { subscription in
                    TelegramSubscriptionRow(model: model, session: session, subscription: subscription)
                }
            }
        }
        .padding(10)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct TelegramSubscriptionRow: View {
    @ObservedObject var model: AgentControlAppModel
    let session: AgentSession
    let subscription: TelegramSubscription

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(model.text.t("用户 \(subscription.userID)", "User \(subscription.userID)"))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                StatusPill(
                    text: receivesSession ? model.text.t("会收到此会话", "Receives this session") : model.text.t("不会收到此会话", "Does not receive this session"),
                    tone: receivesSession ? .running : .inactive
                )
            }

            Button {
                Task {
                    await model.setTelegramSessionSubscription(
                        !receivesSession,
                        session: session,
                        subscription: subscription
                    )
                }
            } label: {
                Label(
                    receivesSession ? model.text.t("取消", "Cancel") : model.text.t("订阅", "Subscribe"),
                    systemImage: receivesSession ? "bell.slash" : "bell"
                )
            }
            .controlSize(.small)
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 4)
    }

    private var receivesSession: Bool {
        subscription.receivesNotifications(for: session)
    }
}

private struct InterventionBanner: View {
    @ObservedObject var model: AgentControlAppModel
    let intervention: AgentIntervention

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Label(intervention.title, systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundStyle(AppStatusTone.warning.color)
                Text(intervention.message)
                    .foregroundStyle(.secondary)
                HStack {
                    Button {
                        Task { await model.approveSelected(forSession: false) }
                    } label: {
                        Label(model.text.t("批准一次", "Approve Once"), systemImage: "checkmark")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        Task { await model.approveSelected(forSession: true) }
                    } label: {
                        Label(model.text.t("批准本会话", "Approve for Session"), systemImage: "checkmark.seal")
                    }

                    Button(role: .cancel) {
                        Task { await model.denySelected() }
                    } label: {
                        Label(model.text.t("拒绝", "Deny"), systemImage: "xmark")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
    }
}

private struct ConversationItemView: View {
    let item: AgentConversationItem
    let text: AppText

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(title)
                        .font(.headline)
                    Text(AppFormatters.time.string(from: item.timestamp))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(item.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }

    private var title: String {
        switch item.kind {
        case .user:
            return text.t("用户", "User")
        case .assistant:
            return "Agent"
        case .thinking:
            return text.t("思考", "Thinking")
        case .tool:
            return item.toolName ?? text.t("工具", "Tool")
        case .interrupted:
            return text.t("中断", "Interrupted")
        }
    }

    private var icon: String {
        switch item.kind {
        case .user:
            return "person.crop.circle"
        case .assistant:
            return "sparkles"
        case .thinking:
            return "brain"
        case .tool:
            return "wrench.and.screwdriver"
        case .interrupted:
            return "pause.circle"
        }
    }

    private var color: Color {
        switch item.toolStatus {
        case .error:
            return .red
        case .success:
            return .green
        default:
            return .secondary
        }
    }
}

private struct ComposerView: View {
    @ObservedObject var model: AgentControlAppModel

    var body: some View {
        VStack(spacing: 10) {
            TextEditor(text: $model.draftMessage)
                .frame(minHeight: 74, maxHeight: 110)
                .scrollContentBackground(.hidden)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(.quaternary)
                )

            HStack {
                Text(model.text.t("继续当前会话", "Continue Current Session"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    Task { await model.sendDraftMessage() }
                } label: {
                    Label(model.text.t("发送", "Send"), systemImage: "paperplane.fill")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: [.command])
                .disabled(model.draftMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
    }
}

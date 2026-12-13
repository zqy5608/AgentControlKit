#if os(iOS)
import SwiftUI
import os.log

struct SessionDetailView: View {
    @ObservedObject var viewModel: CompanionViewModel
    let sessionID: String

    @State private var message = ""
    @State private var sendHint: String?
    @State private var isSending = false
    @State private var didApplyInitialBottomScroll = false

    private static let logger = Logger(subsystem: "com.agentcontrolkit.companion", category: "SessionDetail")
    private let bottomAnchorID = "session-chat-bottom"

    var body: some View {
        chatTimeline
            .background(Color(.systemGroupedBackground))
        .navigationTitle(session?.displayTitle ?? "会话")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !conversation.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(role: .destructive) {
                            viewModel.clearConversationCache(sessionID: sessionID)
                        } label: {
                            Label("清除本会话缓存", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if session != nil {
                VStack(spacing: 0) {
                    SessionQuickCommandStrip { command in
                        insertCommand(command)
                    }

                    SessionChatComposer(
                        text: $message,
                        isSending: isSending,
                        sendHint: sendHint,
                        onSend: handleSendTap
                    )
                }
            }
        }
        .task(id: sessionID) {
            await viewModel.loadRecentConversation(sessionID: sessionID)
        }
        .task(id: session?.lastActivity) {
            guard session != nil else { return }
            do {
                try await Task.sleep(nanoseconds: 350_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await viewModel.loadRecentConversation(sessionID: sessionID)
        }
    }

    private var chatTimeline: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if let session {
                        SessionChatHeader(session: session)
                            .padding(.top, 12)

                        if viewModel.conversationCanLoadEarlier(for: sessionID) {
                            LoadEarlierConversationRow(
                                isLoading: viewModel.isLoadingEarlierConversation(for: sessionID)
                            ) {
                                Task { await viewModel.loadEarlierConversation(sessionID: sessionID) }
                            }
                            .onAppear {
                                Task { await viewModel.loadEarlierConversation(sessionID: sessionID) }
                            }
                        }

                        if visibleConversation.isEmpty {
                            SessionChatEmptyState(
                                fallbackText: nil
                            ) {
                                Task { await viewModel.loadRecentConversation(sessionID: sessionID) }
                            }
                        } else {
                            ForEach(visibleConversation) { item in
                                SessionChatBubble(item: item)
                            }
                        }

                        if session.needsApprovalResponse || session.needsQuestionResponse {
                            SessionChatInterventionCard(
                                session: session,
                                isWorking: viewModel.isWorking,
                                onApprove: { forSession in
                                    Task { await viewModel.approve(sessionID: sessionID, forSession: forSession) }
                                },
                                onDeny: {
                                    Task { await viewModel.deny(sessionID: sessionID) }
                                },
                                onAnswer: { answers in
                                    Task { await viewModel.answer(sessionID: sessionID, answers: answers) }
                                }
                            )
                            .id(session.intervention?.id ?? session.activePermission?.toolUseId ?? session.phase.value)
                        }
                    } else {
                        CompanionUnavailableView("会话不可用", systemImage: "tray")
                            .frame(maxWidth: .infinity)
                            .padding(.top, 80)
                    }

                    if let errorMessage = viewModel.sessionError(for: sessionID) {
                        SessionChatErrorBanner(message: errorMessage)
                    }

                    Color.clear
                        .frame(height: 1)
                        .id(bottomAnchorID)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                await viewModel.loadEarlierConversation(sessionID: sessionID)
            }
            .onAppear {
                didApplyInitialBottomScroll = false
                scheduleScrollToBottom(proxy, animated: false)
                if !visibleConversation.isEmpty {
                    didApplyInitialBottomScroll = true
                }
            }
            .onChange(of: latestConversationSignature) { _ in
                scheduleScrollToBottom(proxy, animated: didApplyInitialBottomScroll)
                didApplyInitialBottomScroll = true
            }
        }
    }

    private var session: CompanionSession? {
        viewModel.sessions.first { $0.id == sessionID }
    }

    private var conversation: [CompanionConversationItem] {
        viewModel.conversation(for: sessionID)
    }

    private var visibleConversation: [CompanionConversationItem] {
        let cachedConversation = conversation
        if !cachedConversation.isEmpty {
            return cachedConversation
        }

        guard let session,
              let text = (session.lastMessage ?? session.previewText)?
                  .trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            return []
        }

        return [
            CompanionConversationItem(
                id: "session-preview-\(session.id)",
                kind: .assistant,
                text: text,
                timestamp: session.lastActivity
            )
        ]
    }

    private var latestConversationSignature: String {
        let latest = visibleConversation.last
        return [
            latest?.id ?? "empty",
            "\(latest?.text.count ?? 0)",
            session?.phase.value ?? "missing",
            "\(session?.lastActivity.timeIntervalSince1970 ?? 0)"
        ].joined(separator: "|")
    }

    private var sendBlockedReason: String? {
        guard let session else {
            return "会话不可用，请返回列表后重新打开。"
        }
        if session.needsApprovalResponse {
            return "这个会话正在等待授权，请先处理授权请求。"
        }
        if session.needsQuestionResponse {
            return "这个会话正在等待回答，请先处理问题。"
        }
        if message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "请先输入要发送的内容。"
        }
        if isSending {
            return "正在发送中，请稍后再试。"
        }
        return nil
    }

    private func handleSendTap() {
        let blockedReason = sendBlockedReason
        Self.logger.info("Continue send button tapped session=\(sessionID, privacy: .public) blocked=\((blockedReason != nil), privacy: .public) reason=\(blockedReason ?? "", privacy: .public)")
        guard blockedReason == nil else {
            sendHint = blockedReason
            return
        }
        sendHint = nil
        Task { await sendMessage() }
    }

    private func sendMessage() async {
        isSending = true
        defer { isSending = false }
        guard await viewModel.sendMessage(sessionID: sessionID, text: message) else { return }
        message = ""
        await viewModel.loadRecentConversation(sessionID: sessionID)
    }

    private func insertCommand(_ command: String) {
        if message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            message = command
        } else {
            message += "\n\(command)"
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool) {
        let action = {
            proxy.scrollTo(bottomAnchorID, anchor: .bottom)
        }
        if animated {
            withAnimation(.snappy(duration: 0.22)) {
                action()
            }
        } else {
            action()
        }
    }

    private func scheduleScrollToBottom(_ proxy: ScrollViewProxy, animated: Bool) {
        scrollToBottom(proxy, animated: animated)
        DispatchQueue.main.async {
            scrollToBottom(proxy, animated: animated)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                scrollToBottom(proxy, animated: animated)
            }
        }
    }
}
#endif

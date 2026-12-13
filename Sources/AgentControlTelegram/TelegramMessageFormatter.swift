import AgentControlCore
import Foundation

public enum TelegramNotificationKind: String, Equatable, Sendable {
    case completed
    case attention
    case failed
}

public enum TelegramMessageLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    public static let defaultValue = TelegramMessageLanguage.simplifiedChinese

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .english:
            return "English"
        case .simplifiedChinese:
            return "中文"
        }
    }
}

public struct TelegramFormattedMessage: Equatable, Sendable {
    public let text: String
    public let parseMode: TelegramParseMode?

    public init(text: String, parseMode: TelegramParseMode? = nil) {
        self.text = text
        self.parseMode = parseMode
    }

    public static func plain(_ text: String) -> TelegramFormattedMessage {
        TelegramFormattedMessage(text: text)
    }
}

enum TelegramSubscriptionCallback: Equatable, Sendable {
    case watchSession(String)
    case unwatchSession(String)
    case watchProject(String)
    case unwatchProject(String)

    var callbackData: String {
        switch self {
        case .watchSession(let sessionID):
            return "ac:ws:\(sessionID)"
        case .unwatchSession(let sessionID):
            return "ac:us:\(sessionID)"
        case .watchProject(let sessionID):
            return "ac:wp:\(sessionID)"
        case .unwatchProject(let sessionID):
            return "ac:up:\(sessionID)"
        }
    }

    init?(_ data: String?) {
        guard let data else { return nil }
        let parts = data.split(separator: ":", maxSplits: 2).map(String.init)
        guard parts.first == "ac", parts.count >= 2 else { return nil }

        switch parts[1] {
        case "ws" where parts.count == 3:
            self = .watchSession(parts[2])
        case "us" where parts.count == 3:
            self = .unwatchSession(parts[2])
        case "wp" where parts.count == 3:
            self = .watchProject(parts[2])
        case "up" where parts.count == 3:
            self = .unwatchProject(parts[2])
        default:
            return nil
        }
    }
}

public struct TelegramMessageFormatter: Sendable {
    private let shortSessionIDLength = 12
    public let language: TelegramMessageLanguage

    public init(language: TelegramMessageLanguage = .english) {
        self.language = language
    }

    public func help() -> String {
        if isChinese {
            return """
            Agent Control 指令:
            /id - 显示你的 Telegram 用户 ID
            /status - 显示会话统计
            /sessions - 列出最近会话
            /session <id> - 查看会话详情
            /use <id> - 将此聊天绑定到会话
            /new <prompt> - 启动新的 Codex 会话并绑定
            普通文本 - 发送给已绑定会话
            /continue <id> <prompt> - 发送给指定会话
            /continue <prompt> - 发送给已绑定会话
            /watch project <name|path|session-id> - 订阅项目
            /watch <id> - 订阅会话
            /unwatch project <name|path|session-id> 或 /unwatch <id> - 取消订阅
            /watching - 显示当前订阅
            /mute - 暂停主动通知
            /unmute - 恢复主动通知
            """
        }

        return """
        Agent Control commands:
        /id - show your Telegram user id
        /status - show active session count
        /sessions - list recent sessions
        /session <id> - show session detail
        /use <id> - bind this chat to a session
        /new <prompt> - start and bind a new Codex session
        plain text - send prompt to the bound session
        /continue <id> <prompt> - send prompt to a session
        /continue <prompt> - send prompt to the bound session
        /watch project <name|path|session-id> - subscribe to a project
        /watch <id> - subscribe to a session
        /unwatch project <name|path|session-id> or /unwatch <id> - remove subscriptions
        /watching - show subscriptions
        /mute - pause proactive notifications
        /unmute - resume proactive notifications
        """
    }

    public func userIDHelp(userID: Int64) -> String {
        localized(
            "你的 Telegram 用户 ID 是 \(userID)。请把这个 ID 添加到 Mac 端允许用户列表。",
            "Your Telegram user id is \(userID). Add this id to the host app allowlist."
        )
    }

    public func unauthorized(userID: Int64?) -> String {
        if let userID {
            return localized(
                "此 Telegram 用户未被允许。用户 ID: \(userID)",
                "This Telegram user is not allowed. User id: \(userID)"
            )
        }
        return localized("此 Telegram 用户未被允许。", "This Telegram user is not allowed.")
    }

    public func status(sessions: [AgentSession]) -> String {
        let active = sessions.filter { $0.phase.isActive }.count
        let attention = sessions.filter { $0.needsAttention || $0.needsApprovalResponse || $0.needsQuestionResponse }.count
        return localized(
            "Agent Control 正在运行。\n会话: \(sessions.count)\n运行中: \(active)\n需要处理: \(attention)",
            "Agent Control is running.\nSessions: \(sessions.count)\nActive: \(active)\nNeeds attention: \(attention)"
        )
    }

    public func sessionsList(sessions: [AgentSession]) -> String {
        let sorted = sortedSessions(sessions)
        guard !sorted.isEmpty else {
            return localized("没有会话。", "No sessions.")
        }

        return sorted.prefix(12).map { session in
            let shortID = shortSessionID(session.id)
            let title = session.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let phase = phaseText(session.phase)
            let provider = session.provider.rawValue
            return "\(shortID)  \(provider)  \(phase)  \(title)"
        }.joined(separator: "\n")
    }

    public func sessionDetail(_ session: AgentSession) -> String {
        var lines: [String] = [
            "\(session.displayTitle)",
            "id: \(session.id)",
            "provider: \(session.provider.rawValue)",
            "\(localized("状态", "phase")): \(phaseText(session.phase))",
            "cwd: \(session.cwd)",
        ]

        if let lastMessage = latestAgentMessage(in: session) {
            lines.append("")
            lines.append(shortText(lastMessage, limit: 900))
        }

        if let intervention = session.intervention {
            lines.append("")
            lines.append("\(localized("需要处理", "Needs attention")): \(intervention.title)")
            lines.append(shortText(intervention.message, limit: 900))
        }

        return lines.joined(separator: "\n")
    }

    public func watchUsage() -> String {
        localized(
            "用法: /watch project <name|path|session-id> 或 /watch <session-id>",
            "Usage: /watch project <name|path|session-id> or /watch <session-id>"
        )
    }

    public func unwatchUsage() -> String {
        localized(
            "用法: /unwatch project <name|path|session-id> 或 /unwatch <session-id>",
            "Usage: /unwatch project <name|path|session-id> or /unwatch <session-id>"
        )
    }

    public func watching(subscription: TelegramSubscription?) -> String {
        guard let subscription else {
            return noWatchesText
        }

        var lines: [String] = []
        if !subscription.watchedSessionIDs.isEmpty {
            lines.append("\(localized("订阅会话", "Watching sessions")): \(subscription.watchedSessionIDs.joined(separator: ", "))")
        }
        if !subscription.watchedProjectIDs.isEmpty {
            lines.append("\(localized("订阅项目", "Watching projects")): \(subscription.watchedProjectIDs.joined(separator: ", "))")
        }
        if let active = subscription.activeSessionID {
            lines.append("\(localized("已绑定会话", "Bound session")): \(active)")
        }
        if subscription.isMuted {
            lines.append(localized("主动通知: 已暂停", "Muted: yes"))
        }
        return lines.isEmpty ? noWatchesText : lines.joined(separator: "\n")
    }

    public func activeSessionBound(_ session: AgentSession) -> String {
        localized(
            "此聊天已绑定到 \(session.displayTitle) (\(shortSessionID(session.id)))。",
            "This chat is now bound to \(session.displayTitle) (\(shortSessionID(session.id)))."
        )
    }

    public func activeSessionBoundMessage(_ session: AgentSession) -> TelegramFormattedMessage {
        TelegramFormattedMessage(
            text: localized(
                "此聊天已绑定到 \(htmlItalic(session.displayTitle)) (\(shortSessionID(session.id)))。",
                "This chat is now bound to \(htmlItalic(session.displayTitle)) (\(shortSessionID(session.id)))."
            ),
            parseMode: .html
        )
    }

    public func activeSessionCleared() -> String {
        localized("已清除当前聊天绑定的会话。", "Active session binding cleared.")
    }

    public func continueAccepted(session: AgentSession, attachments: [AgentInputAttachment]) -> String {
        var message = localized(
            "已发送到 \(session.displayTitle)。Agent 正在运行。",
            "Sent to \(session.displayTitle). Agent is running."
        )
        if !attachments.isEmpty {
            message += "\n\(localized("附件", "Attachments")): \(attachments.map(\.displayName).joined(separator: ", "))"
        }
        return message
    }

    public func continueAcceptedMessage(session: AgentSession, attachments: [AgentInputAttachment]) -> TelegramFormattedMessage {
        var message = localized(
            "已发送到 \(htmlItalic(session.displayTitle))。Agent 正在运行。",
            "Sent to \(htmlItalic(session.displayTitle)). Agent is running."
        )
        if !attachments.isEmpty {
            let names = attachments.map { htmlEscaped($0.displayName) }.joined(separator: ", ")
            message += "\n\(localized("附件", "Attachments")): \(names)"
        }
        return TelegramFormattedMessage(text: message, parseMode: .html)
    }

    public func agentStillRunning() -> String {
        localized(
            "Agent 仍在运行。完成后会通过订阅通知发送结果。",
            "Agent is still running. The result will be sent through subscription notifications when it completes."
        )
    }

    public func sessionSubscriptionKeyboard(
        session: AgentSession,
        subscription: TelegramSubscription?
    ) -> TelegramInlineKeyboardMarkup {
        let receivesSession = subscription?.receivesNotifications(for: session) ?? false
        let receivesProject = subscription?.receivesProjectNotifications(for: session) ?? false

        let sessionAction: TelegramSubscriptionCallback = receivesSession
            ? .unwatchSession(session.id)
            : .watchSession(session.id)
        let projectAction: TelegramSubscriptionCallback = receivesProject
            ? .unwatchProject(session.id)
            : .watchProject(session.id)

        return TelegramInlineKeyboardMarkup(rows: [
            [
                TelegramInlineKeyboardButton(
                    text: receivesSession
                        ? localized("取消会话订阅", "Cancel session subscription")
                        : localized("订阅会话", "Subscribe session"),
                    callbackData: sessionAction.callbackData
                ),
            ],
            [
                TelegramInlineKeyboardButton(
                    text: receivesProject
                        ? localized("取消项目订阅", "Cancel project subscription")
                        : localized("订阅项目", "Subscribe project"),
                    callbackData: projectAction.callbackData
                ),
            ],
        ])
    }

    public func notification(kind: TelegramNotificationKind, session: AgentSession) -> String {
        if kind == .completed {
            return latestAgentMessage(in: session).map { shortText($0, limit: 1200) }
                ?? localized("Agent 暂无新的回复。", "Agent has no new reply yet.")
        }

        let title: String
        switch kind {
        case .completed:
            title = localized("完成", "Completed")
        case .attention:
            title = localized("需要处理", "Needs attention")
        case .failed:
            title = localized("失败", "Failed")
        }

        var lines = [
            "\(title): \(session.displayTitle)",
            "id: \(shortSessionID(session.id))",
            "provider: \(session.provider.rawValue)",
        ]

        if let message = session.failureMessage ?? session.lastMessage, !message.isEmpty {
            lines.append("")
            lines.append(shortText(message, limit: 700))
        }
        return lines.joined(separator: "\n")
    }

    public func privateChatRequired() -> String {
        localized("此指令需要在已授权的私聊中使用。", "This command requires an authorized private chat.")
    }

    public func provideSessionID() -> String {
        localized("请提供会话 ID，例如 /session abcdef123456", "Provide a session id, for example /session abcdef123456")
    }

    public func sessionNotFound() -> String {
        localized("未找到会话。", "Session not found.")
    }

    public func unsupportedCommand() -> String {
        "\(localized("不支持此指令。", "Unsupported command."))\n\n\(help())"
    }

    public func useUsage() -> String {
        localized("用法: /use <session-id>", "Usage: /use <session-id>")
    }

    public func watchingProject(_ name: String) -> String {
        localized("正在订阅项目 \(name)。", "Watching project \(name).")
    }

    public func watchingSession(_ session: AgentSession) -> String {
        localized(
            "正在订阅 \(session.displayTitle) (\(shortSessionID(session.id)))。",
            "Watching \(session.displayTitle) (\(shortSessionID(session.id)))."
        )
    }

    public func projectWatchRemoved(_ name: String) -> String {
        localized("已取消项目 \(name) 的订阅。", "Watch removed for project \(name).")
    }

    public func watchRemoved(_ id: String) -> String {
        localized("已取消 \(id) 的订阅。", "Watch removed for \(id).")
    }

    public func proactivePaused() -> String {
        localized("已暂停 Telegram 主动通知。指令仍然可用。", "Proactive Telegram notifications paused. Commands still work.")
    }

    public func proactiveResumed() -> String {
        localized("已恢复 Telegram 主动通知。", "Proactive Telegram notifications resumed.")
    }

    public func bindFirstUsage() -> String {
        localized(
            "请先使用 /use <session-id> 绑定会话，或发送 /continue <session-id> <prompt>。",
            "Bind a session first with /use <session-id>, or send /continue <session-id> <prompt>."
        )
    }

    public func continueUsage() -> String {
        localized(
            "用法: /continue <session-id> <prompt>，或先用 /use <session-id> 绑定会话。",
            "Usage: /continue <session-id> <prompt>, or bind first with /use <session-id>."
        )
    }

    public func newSessionUsage() -> String {
        localized(
            "用法: /new <prompt>，例如 /new 生成一个随机数。",
            "Usage: /new <prompt>, for example /new generate a random number."
        )
    }

    public func unknownSubscriptionAction() -> String {
        localized("未知订阅操作。", "Unknown subscription action.")
    }

    public func usePrivateChat() -> String {
        localized("请在私聊中使用 Agent Control。", "Use Agent Control in a private chat.")
    }

    public func subscribedToSession(_ session: AgentSession) -> String {
        localized("已订阅 \(session.displayTitle)。", "Subscribed to \(session.displayTitle).")
    }

    public func sessionSubscriptionCancelled() -> String {
        localized("已取消会话订阅。", "Session subscription cancelled.")
    }

    public func subscribedToProject(_ name: String) -> String {
        localized("已订阅项目 \(name)。", "Subscribed to project \(name).")
    }

    public func projectSubscriptionCancelled() -> String {
        localized("已取消项目订阅。", "Project subscription cancelled.")
    }

    func shortSessionID(_ id: String) -> String {
        String(id.prefix(shortSessionIDLength))
    }

    public func shortText(_ text: String, limit: Int = 1200) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return trimmed }
        return "\(trimmed.prefix(limit))..."
    }

    public func latestAgentMessage(in session: AgentSession) -> String? {
        if let message = session.conversation.reversed().first(where: {
            $0.kind == .assistant && isVisibleAgentMessage($0.text)
        })?.text {
            return message.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard let lastMessage = session.lastMessage,
              isVisibleAgentMessage(lastMessage)
        else {
            return nil
        }
        return lastMessage.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func sortedSessions(_ sessions: [AgentSession]) -> [AgentSession] {
        sessions.sorted { lhs, rhs in
            if lhs.lastActivity != rhs.lastActivity {
                return lhs.lastActivity > rhs.lastActivity
            }
            return lhs.id < rhs.id
        }
    }

    private var isChinese: Bool {
        language == .simplifiedChinese
    }

    private var noWatchesText: String {
        localized("没有订阅或绑定会话。", "No watches or active session binding.")
    }

    private func localized(_ chinese: String, _ english: String) -> String {
        isChinese ? chinese : english
    }

    private func htmlItalic(_ text: String) -> String {
        "<i>\(htmlEscaped(text))</i>"
    }

    private func htmlEscaped(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private func phaseText(_ phase: AgentSessionPhase) -> String {
        guard isChinese else { return phase.rawValue }
        switch phase {
        case .idle:
            return "空闲"
        case .processing:
            return "运行中"
        case .waitingForInput:
            return "等待输入"
        case .waitingForApproval:
            return "等待确认"
        case .compacting:
            return "压缩上下文"
        case .ended:
            return "已结束"
        }
    }

    private func isVisibleAgentMessage(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let lowercased = trimmed.lowercased()
        if lowercased.hasPrefix("<permissions instructions>")
            || lowercased.hasPrefix("<environment_context>")
            || lowercased.hasPrefix("<app-context>")
            || lowercased.hasPrefix("<developer_context>")
            || lowercased.hasPrefix("<user_editable_context>")
            || lowercased.hasPrefix("# agents.md instructions") {
            return false
        }
        if lowercased.contains("filesystem sandboxing defines which files")
            && lowercased.contains("approval policy") {
            return false
        }
        if lowercased.contains("# codex desktop context")
            && lowercased.contains("you are running inside the codex") {
            return false
        }
        return true
    }
}

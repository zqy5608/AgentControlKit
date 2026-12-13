import AgentControlCore
import Foundation

public struct TelegramAccessPolicy: Equatable, Sendable {
    public let allowedUserIDs: Set<String>

    public init(allowedUserIDs: [String]) {
        self.allowedUserIDs = Set(allowedUserIDs.compactMap(Self.normalizedUserID(_:)))
    }

    public func isPrivateChat(_ message: TelegramMessage) -> Bool {
        message.chat.type == "private"
    }

    public func isAllowed(_ message: TelegramMessage) -> Bool {
        guard isPrivateChat(message), let fromID = message.from?.id else { return false }
        return allowedUserIDs.contains(String(fromID))
    }

    public static func normalizedUserID(_ rawValue: String) -> String? {
        var value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasPrefix("telegram:") {
            value.removeFirst("telegram:".count)
        } else if value.lowercased().hasPrefix("tg:") {
            value.removeFirst("tg:".count)
        }
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.allSatisfy(\.isNumber) else { return nil }
        return value
    }
}

public struct TelegramCommand: Equatable, Sendable {
    public let name: String
    public let arguments: String

    public init?(_ text: String?) {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/") else { return nil }

        let parts = trimmed.split(maxSplits: 1, whereSeparator: \.isWhitespace)
        guard let rawCommand = parts.first else { return nil }

        var command = String(rawCommand.dropFirst())
        if let mentionIndex = command.firstIndex(of: "@") {
            command = String(command[..<mentionIndex])
        }
        command = command.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !command.isEmpty else { return nil }

        self.name = command
        self.arguments = parts.count > 1
            ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
            : ""
    }
}

public struct TelegramCommandSender: Equatable, Sendable {
    public let userID: String
    public let chatID: Int64

    public init(userID: String, chatID: Int64) {
        self.userID = userID
        self.chatID = chatID
    }
}

public enum TelegramBotMenu {
    public static let commands: [TelegramBotMenuCommand] = [
        TelegramBotMenuCommand(command: "id", description: "Show Telegram user id for the allowlist"),
        TelegramBotMenuCommand(command: "status", description: "Show agent control status"),
        TelegramBotMenuCommand(command: "sessions", description: "List recent agent sessions"),
        TelegramBotMenuCommand(command: "session", description: "Show one session detail"),
        TelegramBotMenuCommand(command: "use", description: "Bind this chat to a session"),
        TelegramBotMenuCommand(command: "continue", description: "Send a prompt or attachments to a session"),
        TelegramBotMenuCommand(command: "unbind", description: "Clear the active session binding"),
        TelegramBotMenuCommand(command: "watch", description: "Subscribe to project or session notifications"),
        TelegramBotMenuCommand(command: "unwatch", description: "Cancel project or session notifications"),
        TelegramBotMenuCommand(command: "watching", description: "Show current subscriptions"),
        TelegramBotMenuCommand(command: "mute", description: "Pause proactive notifications"),
        TelegramBotMenuCommand(command: "unmute", description: "Resume proactive notifications"),
        TelegramBotMenuCommand(command: "help", description: "Show command help"),
    ]
}

public struct TelegramContinueCommand: Equatable, Sendable {
    public let sessionArgument: String
    public let prompt: String

    public init?(_ arguments: String) {
        let trimmed = arguments.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let parts = trimmed.split(maxSplits: 1, whereSeparator: \.isWhitespace)
        guard let sessionPart = parts.first else { return nil }
        guard parts.count > 1 else { return nil }

        self.sessionArgument = String(sessionPart).trimmingCharacters(in: .whitespacesAndNewlines)
        let prompt = String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return nil }
        self.prompt = prompt
    }
}

public enum TelegramSessionResolver {
    public static func requestedSessionID(from argument: String) -> String? {
        let requested = argument
            .split(whereSeparator: \.isWhitespace)
            .first
            .map(String.init)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return requested.isEmpty ? nil : requested
    }

    public static func bestPrefixMatch(for requested: String, in sessions: [AgentSession]) -> (session: AgentSession, count: Int)? {
        let matches = sessions.filter { $0.id.hasPrefix(requested) }
        guard !matches.isEmpty else { return nil }

        let sorted = matches.sorted { lhs, rhs in
            if lhs.lastActivity != rhs.lastActivity {
                return lhs.lastActivity > rhs.lastActivity
            }
            if lhs.phase.isActive != rhs.phase.isActive {
                return lhs.phase.isActive && !rhs.phase.isActive
            }
            return lhs.id > rhs.id
        }
        return (sorted[0], matches.count)
    }
}

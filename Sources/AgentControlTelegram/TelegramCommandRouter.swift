import AgentControlCore
import Foundation

public struct TelegramCommandRouter: Sendable {
    private let backend: AgentControlBackend
    private let formatter: TelegramMessageFormatter
    private let subscriptionStore: TelegramSubscriptionStore

    public init(
        backend: AgentControlBackend,
        formatter: TelegramMessageFormatter = TelegramMessageFormatter(),
        subscriptionStore: TelegramSubscriptionStore = TelegramSubscriptionStore()
    ) {
        self.backend = backend
        self.formatter = formatter
        self.subscriptionStore = subscriptionStore
    }

    public func response(for command: TelegramCommand?, sender: TelegramCommandSender? = nil) async -> String {
        await formattedResponse(for: command, sender: sender).text
    }

    public func formattedResponse(
        for command: TelegramCommand?,
        sender: TelegramCommandSender? = nil
    ) async -> TelegramFormattedMessage {
        guard let command else {
            return .plain(formatter.help())
        }

        switch command.name {
        case "start", "help":
            return .plain(formatter.help())
        case "status":
            let sessions = (try? await backend.listSessions()) ?? []
            return .plain(formatter.status(sessions: sessions))
        case "sessions":
            let sessions = (try? await backend.listSessions()) ?? []
            return .plain(formatter.sessionsList(sessions: sessions))
        case "session":
            guard !command.arguments.isEmpty else {
                return .plain(formatter.provideSessionID())
            }
            guard let session = await resolveSession(argument: command.arguments) else {
                return .plain(formatter.sessionNotFound())
            }
            return .plain(formatter.sessionDetail(session))
        case "use":
            guard let sender else { return .plain(formatter.privateChatRequired()) }
            return await useMessage(arguments: command.arguments, sender: sender)
        case "unbind":
            guard let sender else { return .plain(formatter.privateChatRequired()) }
            subscriptionStore.clearActiveSession(userID: sender.userID, chatID: sender.chatID)
            return .plain(formatter.activeSessionCleared())
        case "watch":
            guard let sender else { return .plain(formatter.privateChatRequired()) }
            return .plain(await watch(arguments: command.arguments, sender: sender))
        case "unwatch":
            guard let sender else { return .plain(formatter.privateChatRequired()) }
            return .plain(await unwatch(arguments: command.arguments, sender: sender))
        case "watching":
            guard let sender else { return .plain(formatter.privateChatRequired()) }
            return .plain(formatter.watching(subscription: subscriptionStore.subscription(for: sender.userID)))
        case "mute":
            guard let sender else { return .plain(formatter.privateChatRequired()) }
            subscriptionStore.setMuted(true, userID: sender.userID, chatID: sender.chatID)
            return .plain(formatter.proactivePaused())
        case "unmute":
            guard let sender else { return .plain(formatter.privateChatRequired()) }
            subscriptionStore.setMuted(false, userID: sender.userID, chatID: sender.chatID)
            return .plain(formatter.proactiveResumed())
        default:
            return .plain(formatter.unsupportedCommand())
        }
    }

    public func resolveSession(argument: String) async -> AgentSession? {
        guard let requested = TelegramSessionResolver.requestedSessionID(from: argument) else {
            return nil
        }

        if let exact = try? await backend.session(id: requested) {
            return exact
        }

        let sessions = (try? await backend.listSessions()) ?? []
        return TelegramSessionResolver.bestPrefixMatch(for: requested, in: sessions)?.session
    }

    private func use(arguments: String, sender: TelegramCommandSender) async -> String {
        await useMessage(arguments: arguments, sender: sender).text
    }

    private func useMessage(arguments: String, sender: TelegramCommandSender) async -> TelegramFormattedMessage {
        guard !arguments.isEmpty else {
            return .plain(formatter.useUsage())
        }
        guard let session = await resolveSession(argument: arguments) else {
            return .plain(formatter.sessionNotFound())
        }
        subscriptionStore.bindActiveSession(userID: sender.userID, chatID: sender.chatID, sessionID: session.id)
        return formatter.activeSessionBoundMessage(session)
    }

    private func watch(arguments: String, sender: TelegramCommandSender) async -> String {
        guard let command = commandHead(arguments) else {
            return formatter.watchUsage()
        }

        if command.head == "project" {
            guard let project = await resolveProject(argument: command.tail) else {
                return formatter.sessionNotFound()
            }
            for projectID in project.projectIDs {
                subscriptionStore.watchProject(userID: sender.userID, chatID: sender.chatID, projectID: projectID)
            }
            return formatter.watchingProject(project.displayName)
        }

        guard let session = await resolveSession(argument: command.head) else {
            return formatter.sessionNotFound()
        }
        subscriptionStore.watchSession(userID: sender.userID, chatID: sender.chatID, sessionID: session.id)
        return formatter.watchingSession(session)
    }

    private func unwatch(arguments: String, sender: TelegramCommandSender) async -> String {
        guard let command = commandHead(arguments) else {
            return formatter.unwatchUsage()
        }

        if command.head == "project" {
            guard let project = await resolveProject(argument: command.tail) else {
                return formatter.sessionNotFound()
            }
            for projectID in project.projectIDs {
                subscriptionStore.unwatchProject(userID: sender.userID, chatID: sender.chatID, projectID: projectID)
            }
            return formatter.projectWatchRemoved(project.displayName)
        }

        let resolvedSessionID = await resolveSession(argument: command.head)?.id ?? command.head
        subscriptionStore.unwatchSession(userID: sender.userID, chatID: sender.chatID, sessionID: resolvedSessionID)
        return formatter.watchRemoved(resolvedSessionID)
    }

    private func resolveProject(argument: String) async -> ProjectSubscriptionTarget? {
        let requested = argument.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requested.isEmpty else { return nil }

        if let session = await resolveSession(argument: requested) {
            return ProjectSubscriptionTarget(sessions: [session], fallbackDisplayName: requested)
        }

        let requestedProjectID = TelegramSubscriptionStore.normalizedProjectID(requested)
        let sessions = (try? await backend.listSessions()) ?? []
        let matches = sessions.filter { session in
            if TelegramSubscriptionStore.projectID(for: session) == requestedProjectID {
                return true
            }
            if session.projectName.localizedCaseInsensitiveCompare(requested) == .orderedSame {
                return true
            }
            return URL(fileURLWithPath: session.cwd, isDirectory: true)
                .lastPathComponent
                .localizedCaseInsensitiveCompare(requested) == .orderedSame
        }
        guard !matches.isEmpty else { return nil }
        return ProjectSubscriptionTarget(sessions: matches, fallbackDisplayName: requested)
    }

    private func commandHead(_ arguments: String) -> (head: String, tail: String)? {
        let trimmed = arguments.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(maxSplits: 1, whereSeparator: \.isWhitespace)
        let head = parts.first.map(String.init)?.lowercased() ?? ""
        let tail = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return (head, tail)
    }
}

private struct ProjectSubscriptionTarget {
    let displayName: String
    let projectIDs: [String]

    init(sessions: [AgentSession], fallbackDisplayName: String) {
        let projectIDs = Array(Set(sessions.map(TelegramSubscriptionStore.projectID(for:)))).sorted()
        self.projectIDs = projectIDs
        let projectName = sessions.first?.projectName.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.displayName = projectName.isEmpty ? fallbackDisplayName : projectName
    }
}

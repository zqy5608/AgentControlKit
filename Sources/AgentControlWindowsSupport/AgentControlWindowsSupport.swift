import AgentControlCodex
import AgentControlCore
import Foundation

public struct AgentControlWindowsInvocation: Equatable, Sendable {
    public static let defaultEndpoint = "ws://127.0.0.1:1455"
    public static let defaultModel = "gpt-5.5"

    public var endpoint: String
    public var token: String?
    public var command: AgentControlWindowsCommand

    public init(endpoint: String, token: String? = nil, command: AgentControlWindowsCommand) {
        self.endpoint = endpoint
        self.token = token?.nonEmpty
        self.command = command
    }

    public static func parse(
        _ arguments: [String],
        environment: [String: String] = ProcessInfo.processInfo.environment,
        currentDirectory: String = FileManager.default.currentDirectoryPath
    ) throws -> AgentControlWindowsInvocation {
        var reader = ArgumentReader(arguments)
        var endpoint = environment["AGENTCONTROL_CODEX_APP_SERVER_ENDPOINT"].nonEmpty ?? defaultEndpoint
        var token = environment["AGENTCONTROL_CODEX_APP_SERVER_TOKEN"].nonEmpty

        while let option = reader.peek(), option.hasPrefix("--") {
            switch option {
            case "--endpoint":
                _ = reader.next()
                endpoint = try reader.requireValue(after: "--endpoint")
            case "--token":
                _ = reader.next()
                token = try reader.requireValue(after: "--token")
            case "--help", "-h":
                _ = reader.next()
                return AgentControlWindowsInvocation(endpoint: endpoint, token: token, command: .help)
            default:
                throw AgentControlWindowsError.unknownOption(option)
            }
        }

        guard let command = reader.next() else {
            return AgentControlWindowsInvocation(endpoint: endpoint, token: token, command: .help)
        }

        let parsedCommand: AgentControlWindowsCommand
        switch command {
        case "help":
            parsedCommand = .help
        case "status":
            try reader.ensureConsumed()
            parsedCommand = .status
        case "sessions":
            parsedCommand = try parseSessions(&reader, environment: environment, currentDirectory: currentDirectory)
        case "list":
            try reader.ensureConsumed()
            parsedCommand = .listSessions
        case "show":
            parsedCommand = try parseShow(&reader)
        case "start":
            parsedCommand = try parseStart(&reader, environment: environment, currentDirectory: currentDirectory)
        case "send":
            parsedCommand = try parseSend(&reader)
        case "approve":
            parsedCommand = try parseApprove(&reader)
        case "deny":
            parsedCommand = try parseDeny(&reader)
        case "answer":
            parsedCommand = try parseAnswer(&reader)
        default:
            throw AgentControlWindowsError.unknownCommand(command)
        }

        return AgentControlWindowsInvocation(endpoint: endpoint, token: token, command: parsedCommand)
    }

    private static func parseSessions(
        _ reader: inout ArgumentReader,
        environment: [String: String],
        currentDirectory: String
    ) throws -> AgentControlWindowsCommand {
        guard let subcommand = reader.next() else {
            throw AgentControlWindowsError.usage("Usage: agentcontrol-win sessions list|show|start|send|approve|deny|answer")
        }

        switch subcommand {
        case "list":
            try reader.ensureConsumed()
            return .listSessions
        case "show":
            return try parseShow(&reader)
        case "start":
            return try parseStart(&reader, environment: environment, currentDirectory: currentDirectory)
        case "send":
            return try parseSend(&reader)
        case "approve":
            return try parseApprove(&reader)
        case "deny":
            return try parseDeny(&reader)
        case "answer":
            return try parseAnswer(&reader)
        default:
            throw AgentControlWindowsError.unknownCommand("sessions \(subcommand)")
        }
    }

    private static func parseShow(_ reader: inout ArgumentReader) throws -> AgentControlWindowsCommand {
        guard let sessionID = reader.next(), !sessionID.hasPrefix("--") else {
            throw AgentControlWindowsError.usage("Usage: agentcontrol-win sessions show <session-id> [--limit <n>]")
        }

        var limit = AgentConversationPaging.defaultPageLimit
        while let option = reader.next() {
            switch option {
            case "--limit":
                let rawLimit = try reader.requireValue(after: "--limit")
                guard let parsedLimit = Int(rawLimit) else {
                    throw AgentControlWindowsError.invalidValue("--limit", rawLimit)
                }
                limit = min(max(parsedLimit, AgentConversationPaging.minPageLimit), AgentConversationPaging.maxPageLimit)
            default:
                throw AgentControlWindowsError.unknownOption(option)
            }
        }
        return .showSession(id: sessionID, limit: limit)
    }

    private static func parseStart(
        _ reader: inout ArgumentReader,
        environment: [String: String],
        currentDirectory: String
    ) throws -> AgentControlWindowsCommand {
        var cwd = currentDirectory
        var prompt: String?
        var model = environment["AGENTCONTROL_CODEX_MODEL"].nonEmpty ?? defaultModel
        var reasoningEffort = environment["AGENTCONTROL_CODEX_REASONING_EFFORT"].nonEmpty
        var fullAuto = environmentBool(environment["AGENTCONTROL_CODEX_FULL_AUTO"]) ?? true

        while let option = reader.next() {
            switch option {
            case "--cwd":
                cwd = try reader.requireValue(after: "--cwd")
            case "--prompt":
                prompt = try reader.requireValue(after: "--prompt")
            case "--model":
                model = try reader.requireValue(after: "--model")
            case "--reasoning-effort":
                reasoningEffort = try reader.requireValue(after: "--reasoning-effort")
            case "--full-auto":
                fullAuto = true
            case "--no-full-auto":
                fullAuto = false
            default:
                throw AgentControlWindowsError.unknownOption(option)
            }
        }

        guard let prompt = prompt?.nonEmpty else {
            throw AgentControlWindowsError.usage("Usage: agentcontrol-win sessions start --cwd <path> --prompt <text>")
        }

        return .startSession(
            cwd: cwd,
            prompt: prompt,
            model: model.nonEmpty,
            reasoningEffort: reasoningEffort.nonEmpty,
            fullAuto: fullAuto
        )
    }

    private static func parseSend(_ reader: inout ArgumentReader) throws -> AgentControlWindowsCommand {
        guard let sessionID = reader.next(), !sessionID.hasPrefix("--") else {
            throw AgentControlWindowsError.usage("Usage: agentcontrol-win sessions send <session-id> --message <text>")
        }

        var message: String?
        while let option = reader.next() {
            switch option {
            case "--message":
                message = try reader.requireValue(after: "--message")
            default:
                throw AgentControlWindowsError.unknownOption(option)
            }
        }

        guard let message = message?.nonEmpty else {
            throw AgentControlWindowsError.usage("Usage: agentcontrol-win sessions send <session-id> --message <text>")
        }
        return .sendMessage(sessionID: sessionID, message: message)
    }

    private static func parseApprove(_ reader: inout ArgumentReader) throws -> AgentControlWindowsCommand {
        guard let sessionID = reader.next(), !sessionID.hasPrefix("--") else {
            throw AgentControlWindowsError.usage("Usage: agentcontrol-win sessions approve <session-id> [--scope <scope>]")
        }

        var scope: String?
        while let option = reader.next() {
            switch option {
            case "--scope":
                scope = try reader.requireValue(after: "--scope")
            default:
                throw AgentControlWindowsError.unknownOption(option)
            }
        }
        return .approve(sessionID: sessionID, scope: scope?.nonEmpty)
    }

    private static func parseDeny(_ reader: inout ArgumentReader) throws -> AgentControlWindowsCommand {
        guard let sessionID = reader.next(), !sessionID.hasPrefix("--") else {
            throw AgentControlWindowsError.usage("Usage: agentcontrol-win sessions deny <session-id> [--reason <text>]")
        }

        var reason: String?
        while let option = reader.next() {
            switch option {
            case "--reason":
                reason = try reader.requireValue(after: "--reason")
            default:
                throw AgentControlWindowsError.unknownOption(option)
            }
        }
        return .deny(sessionID: sessionID, reason: reason?.nonEmpty)
    }

    private static func parseAnswer(_ reader: inout ArgumentReader) throws -> AgentControlWindowsCommand {
        guard let sessionID = reader.next(), !sessionID.hasPrefix("--") else {
            throw AgentControlWindowsError.usage("Usage: agentcontrol-win sessions answer <session-id> --answer <question-id=value>")
        }

        var answers: [String: [String]] = [:]
        while let option = reader.next() {
            switch option {
            case "--answer":
                let rawPair = try reader.requireValue(after: "--answer")
                let pair = rawPair.split(separator: "=", maxSplits: 1).map(String.init)
                guard pair.count == 2,
                      let questionID = pair[0].nonEmpty,
                      let answer = pair[1].nonEmpty else {
                    throw AgentControlWindowsError.invalidValue("--answer", rawPair)
                }
                answers[questionID, default: []].append(answer)
            default:
                throw AgentControlWindowsError.unknownOption(option)
            }
        }

        guard !answers.isEmpty else {
            throw AgentControlWindowsError.usage("Usage: agentcontrol-win sessions answer <session-id> --answer <question-id=value>")
        }
        return .answer(sessionID: sessionID, answers: answers)
    }

    private static func environmentBool(_ rawValue: String?) -> Bool? {
        switch rawValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "1", "true", "yes", "on":
            return true
        case "0", "false", "no", "off":
            return false
        default:
            return nil
        }
    }
}

public enum AgentControlWindowsCommand: Equatable, Sendable {
    case help
    case status
    case listSessions
    case showSession(id: String, limit: Int)
    case startSession(cwd: String, prompt: String, model: String?, reasoningEffort: String?, fullAuto: Bool)
    case sendMessage(sessionID: String, message: String)
    case approve(sessionID: String, scope: String?)
    case deny(sessionID: String, reason: String?)
    case answer(sessionID: String, answers: [String: [String]])
}

public enum AgentControlWindowsError: LocalizedError, Equatable, Sendable {
    case usage(String)
    case unknownCommand(String)
    case unknownOption(String)
    case missingValue(String)
    case invalidValue(String, String)

    public var errorDescription: String? {
        switch self {
        case .usage(let message):
            return message
        case .unknownCommand(let command):
            return "Unknown command: \(command)"
        case .unknownOption(let option):
            return "Unknown option: \(option)"
        case .missingValue(let option):
            return "Missing value for \(option)"
        case .invalidValue(let option, let value):
            return "Invalid value for \(option): \(value)"
        }
    }
}

public struct AgentControlWindowsRunner: Sendable {
    public init() {}

    public func run(_ invocation: AgentControlWindowsInvocation) async throws -> String {
        switch invocation.command {
        case .help:
            return Self.helpText
        case .status:
            return await status(invocation)
        case .listSessions:
            let backend = try makeBackend(invocation, reasoningEffort: nil, fullAuto: true)
            defer { backend.transport.disconnect() }
            let sessions = try await backend.backend.listSessions()
            return Self.formatSessionList(sessions)
        case .showSession(let id, let limit):
            let backend = try makeBackend(invocation, reasoningEffort: nil, fullAuto: true)
            defer { backend.transport.disconnect() }
            guard let session = try await backend.backend.session(id: id) else {
                throw AgentControlError.notFound("Session not found: \(id)")
            }
            let conversation = try await backend.backend.conversation(sessionID: session.id, before: nil, limit: limit)
            return Self.formatSessionDetail(session, conversation: conversation)
        case .startSession(let cwd, let prompt, let model, let reasoningEffort, let fullAuto):
            let backend = try makeBackend(invocation, reasoningEffort: reasoningEffort, fullAuto: fullAuto)
            defer { backend.transport.disconnect() }
            let session = try await backend.backend.startSession(
                AgentStartSessionRequest(cwd: cwd, prompt: prompt, provider: .codex, model: model)
            )
            return "Started session.\n\n" + Self.formatSessionSummary(session)
        case .sendMessage(let sessionID, let message):
            let backend = try makeBackend(invocation, reasoningEffort: nil, fullAuto: true)
            defer { backend.transport.disconnect() }
            let session = try await backend.backend.sendMessage(
                sessionID: sessionID,
                request: AgentSessionMessageRequest(text: message)
            )
            return "Sent message.\n\n" + Self.formatSessionSummary(session)
        case .approve(let sessionID, let scope):
            let backend = try makeBackend(invocation, reasoningEffort: nil, fullAuto: true)
            defer { backend.transport.disconnect() }
            let session = try await backend.backend.approve(
                sessionID: sessionID,
                request: AgentApprovalRequest(scope: scope)
            )
            return "Approved request.\n\n" + Self.formatSessionSummary(session)
        case .deny(let sessionID, let reason):
            let backend = try makeBackend(invocation, reasoningEffort: nil, fullAuto: true)
            defer { backend.transport.disconnect() }
            let session = try await backend.backend.deny(
                sessionID: sessionID,
                request: AgentDenyRequest(reason: reason)
            )
            return "Denied request.\n\n" + Self.formatSessionSummary(session)
        case .answer(let sessionID, let answers):
            let backend = try makeBackend(invocation, reasoningEffort: nil, fullAuto: true)
            defer { backend.transport.disconnect() }
            let session = try await backend.backend.answer(
                sessionID: sessionID,
                request: AgentAnswerRequest(answers: answers)
            )
            return "Answered request.\n\n" + Self.formatSessionSummary(session)
        }
    }

    private func status(_ invocation: AgentControlWindowsInvocation) async -> String {
        do {
            let endpoint = try CodexAppServerEndpoint(invocation.endpoint)
            let checker = CodexAppServerWebSocketHealthChecker(
                authentication: CodexAppServerAuthentication(bearerToken: invocation.token)
            )
            let status = await checker.check(endpoint)
            var lines = [
                "Endpoint: \(endpoint.rawValue)",
                "State: \(status.state == .reachable ? "reachable" : "unreachable")",
            ]
            if let detail = status.detail?.nonEmpty {
                lines.append("Detail: \(detail)")
            }
            return lines.joined(separator: "\n")
        } catch {
            return "Endpoint: \(invocation.endpoint)\nState: invalid\nDetail: \(error.localizedDescription)"
        }
    }

    private func makeBackend(
        _ invocation: AgentControlWindowsInvocation,
        reasoningEffort: String?,
        fullAuto: Bool
    ) throws -> (
        backend: CodexAppServerBackend,
        transport: CodexAppServerWebSocketTransport
    ) {
        let endpoint = try CodexAppServerEndpoint(invocation.endpoint)
        let transport = CodexAppServerWebSocketTransport(
            endpoint: endpoint.webSocketURL,
            authentication: CodexAppServerAuthentication(bearerToken: invocation.token)
        )
        let backend = CodexAppServerBackend(
            transport: transport,
            runtimeOptions: CodexAppServerBackend.RuntimeOptions(
                reasoningEffort: reasoningEffort,
                fullAuto: fullAuto
            )
        )
        return (backend, transport)
    }

    public static let helpText = """
    AgentControl Windows CLI

    Usage:
      agentcontrol-win [--endpoint <ws-url>] [--token <token>] status
      agentcontrol-win [--endpoint <ws-url>] [--token <token>] sessions list
      agentcontrol-win [--endpoint <ws-url>] [--token <token>] sessions show <session-id> [--limit <n>]
      agentcontrol-win [--endpoint <ws-url>] [--token <token>] sessions start --cwd <path> --prompt <text> [--model <model>] [--reasoning-effort <effort>] [--no-full-auto]
      agentcontrol-win [--endpoint <ws-url>] [--token <token>] sessions send <session-id> --message <text>
      agentcontrol-win [--endpoint <ws-url>] [--token <token>] sessions approve <session-id> [--scope <scope>]
      agentcontrol-win [--endpoint <ws-url>] [--token <token>] sessions deny <session-id> [--reason <text>]
      agentcontrol-win [--endpoint <ws-url>] [--token <token>] sessions answer <session-id> --answer <question-id=value>

    Environment:
      AGENTCONTROL_CODEX_APP_SERVER_ENDPOINT defaults to ws://127.0.0.1:1455
      AGENTCONTROL_CODEX_APP_SERVER_TOKEN provides the bearer token when required
      AGENTCONTROL_CODEX_MODEL defaults to gpt-5.5 for new sessions
      AGENTCONTROL_CODEX_REASONING_EFFORT sets new-session effort
      AGENTCONTROL_CODEX_FULL_AUTO can be true or false
    """

    static func formatSessionList(_ sessions: [AgentSession]) -> String {
        guard !sessions.isEmpty else {
            return "No sessions."
        }

        return sessions.map(formatSessionSummary).joined(separator: "\n\n")
    }

    static func formatSessionSummary(_ session: AgentSession) -> String {
        [
            "ID: \(session.id)",
            "Project: \(session.projectName)",
            "CWD: \(session.cwd)",
            "Phase: \(session.phase.rawValue)",
            "Last activity: \(session.lastActivity)",
            "Preview: \(session.previewText?.singleLineSummary ?? session.lastMessage?.singleLineSummary ?? "-")",
        ].joined(separator: "\n")
    }

    static func formatSessionDetail(
        _ session: AgentSession,
        conversation: AgentConversationResponse
    ) -> String {
        var sections = [formatSessionSummary(session)]
        let renderedConversation = conversation.conversation.map { item in
            "[\(item.kind.rawValue)] \(item.text.singleLineSummary)"
        }
        if renderedConversation.isEmpty {
            sections.append("Conversation: empty")
        } else {
            sections.append("Conversation:\n" + renderedConversation.joined(separator: "\n"))
        }
        if conversation.hasMore {
            sections.append("More messages are available before cursor: \(conversation.oldestCursor ?? "-")")
        }
        return sections.joined(separator: "\n\n")
    }
}

private struct ArgumentReader {
    private let arguments: [String]
    private var index: Int = 0

    init(_ arguments: [String]) {
        self.arguments = arguments
    }

    func peek() -> String? {
        guard index < arguments.count else { return nil }
        return arguments[index]
    }

    mutating func next() -> String? {
        guard index < arguments.count else { return nil }
        defer { index += 1 }
        return arguments[index]
    }

    mutating func requireValue(after option: String) throws -> String {
        guard let value = next(), !value.hasPrefix("--") else {
            throw AgentControlWindowsError.missingValue(option)
        }
        return value
    }

    func ensureConsumed() throws {
        if let argument = peek() {
            throw AgentControlWindowsError.unknownOption(argument)
        }
    }
}

private extension Optional where Wrapped == String {
    var nonEmpty: String? {
        flatMap(\.nonEmpty)
    }
}

private extension String {
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var singleLineSummary: String {
        let collapsed = replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard collapsed.count > 160 else {
            return collapsed.isEmpty ? "-" : collapsed
        }
        let endIndex = collapsed.index(collapsed.startIndex, offsetBy: 157)
        return String(collapsed[..<endIndex]) + "..."
    }
}

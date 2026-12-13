import Foundation

public enum AgentProvider: String, Codable, Equatable, Sendable {
    case codex
    case claude
    case gemini
    case qwen
    case opencode
    case other
}

public enum AgentSessionPhase: String, Codable, Equatable, Sendable {
    case idle
    case processing
    case waitingForInput
    case waitingForApproval
    case compacting
    case ended

    public var description: String {
        switch self {
        case .idle:
            return "Idle"
        case .processing:
            return "Processing"
        case .waitingForInput:
            return "Waiting for input"
        case .waitingForApproval:
            return "Waiting for approval"
        case .compacting:
            return "Compacting"
        case .ended:
            return "Ended"
        }
    }

    public var needsAttention: Bool {
        self == .waitingForApproval || self == .waitingForInput
    }

    public var isActive: Bool {
        switch self {
        case .processing, .waitingForApproval, .compacting:
            return true
        case .idle, .waitingForInput, .ended:
            return false
        }
    }
}

public struct AgentWorkspace: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let path: String
    public let displayName: String

    public init(path: String, displayName: String? = nil) {
        self.id = path
        self.path = path
        self.displayName = displayName
            ?? URL(fileURLWithPath: path, isDirectory: true).lastPathComponent.nonEmpty
            ?? path
    }
}

public struct AgentInputAttachment: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Equatable, Sendable {
        case image
        case file
    }

    public let kind: Kind
    public let path: String
    public let displayName: String
    public let mimeType: String?
    public let sizeBytes: Int?

    public init(
        kind: Kind,
        path: String,
        displayName: String,
        mimeType: String? = nil,
        sizeBytes: Int? = nil
    ) {
        self.kind = kind
        self.path = path
        self.displayName = displayName
        self.mimeType = mimeType
        self.sizeBytes = sizeBytes
    }
}

public enum AgentToolStatus: String, Codable, Equatable, Sendable {
    case pending
    case running
    case success
    case error
}

public struct AgentConversationItem: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Equatable, Sendable {
        case user
        case assistant
        case thinking
        case tool
        case interrupted
    }

    public let id: String
    public var kind: Kind
    public var text: String
    public var toolName: String?
    public var toolStatus: AgentToolStatus?
    public var timestamp: Date

    public init(
        id: String = UUID().uuidString,
        kind: Kind,
        text: String,
        toolName: String? = nil,
        toolStatus: AgentToolStatus? = nil,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.toolName = toolName
        self.toolStatus = toolStatus
        self.timestamp = timestamp
    }
}

public struct AgentPermission: Codable, Equatable, Sendable {
    public let toolUseID: String
    public let toolName: String
    public let formattedInput: String?
    public let receivedAt: Date

    public init(
        toolUseID: String,
        toolName: String,
        formattedInput: String? = nil,
        receivedAt: Date = Date()
    ) {
        self.toolUseID = toolUseID
        self.toolName = toolName
        self.formattedInput = formattedInput
        self.receivedAt = receivedAt
    }
}

public struct AgentInterventionOption: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let detail: String?

    public init(id: String, title: String, detail: String? = nil) {
        self.id = id
        self.title = title
        self.detail = detail
    }
}

public struct AgentInterventionQuestion: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let header: String
    public let prompt: String
    public let detail: String?
    public let options: [AgentInterventionOption]
    public let allowsMultiple: Bool
    public let allowsOther: Bool
    public let isSecret: Bool

    public init(
        id: String,
        header: String,
        prompt: String,
        detail: String? = nil,
        options: [AgentInterventionOption] = [],
        allowsMultiple: Bool = false,
        allowsOther: Bool = false,
        isSecret: Bool = false
    ) {
        self.id = id
        self.header = header
        self.prompt = prompt
        self.detail = detail
        self.options = options
        self.allowsMultiple = allowsMultiple
        self.allowsOther = allowsOther
        self.isSecret = isSecret
    }
}

public struct AgentIntervention: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Equatable, Sendable {
        case approval
        case question
        case notice
    }

    public let id: String
    public let kind: Kind
    public let title: String
    public let message: String
    public let supportsSessionScope: Bool
    public let supportsInlineResponse: Bool
    public let questions: [AgentInterventionQuestion]
    public let metadata: [String: String]

    public init(
        id: String,
        kind: Kind,
        title: String,
        message: String,
        supportsSessionScope: Bool = false,
        supportsInlineResponse: Bool = false,
        questions: [AgentInterventionQuestion] = [],
        metadata: [String: String] = [:]
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.message = message
        self.supportsSessionScope = supportsSessionScope
        self.supportsInlineResponse = supportsInlineResponse
        self.questions = questions
        self.metadata = metadata
    }
}

public struct AgentSession: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var provider: AgentProvider
    public var ingress: String
    public var phase: AgentSessionPhase
    public var cwd: String
    public var projectName: String
    public var displayTitle: String
    public var previewText: String?
    public var lastMessage: String?
    public var failureMarker: String?
    public var failureMessage: String?
    public var hasCompletedAssistantReply: Bool
    public var clientKind: String
    public var clientName: String?
    public var needsAttention: Bool
    public var needsApprovalResponse: Bool
    public var needsQuestionResponse: Bool
    public var supportsSessionScopedApproval: Bool
    public var activePermission: AgentPermission?
    public var intervention: AgentIntervention?
    public var conversation: [AgentConversationItem]
    public var lastActivity: Date
    public var createdAt: Date

    public init(
        id: String = UUID().uuidString,
        provider: AgentProvider = .codex,
        ingress: String = "host",
        phase: AgentSessionPhase = .waitingForInput,
        cwd: String,
        projectName: String? = nil,
        displayTitle: String? = nil,
        previewText: String? = nil,
        lastMessage: String? = nil,
        failureMarker: String? = nil,
        failureMessage: String? = nil,
        hasCompletedAssistantReply: Bool = false,
        clientKind: String = "agent",
        clientName: String? = nil,
        needsAttention: Bool? = nil,
        needsApprovalResponse: Bool = false,
        needsQuestionResponse: Bool = false,
        supportsSessionScopedApproval: Bool = false,
        activePermission: AgentPermission? = nil,
        intervention: AgentIntervention? = nil,
        conversation: [AgentConversationItem] = [],
        lastActivity: Date = Date(),
        createdAt: Date = Date()
    ) {
        self.id = id
        self.provider = provider
        self.ingress = ingress
        self.phase = phase
        self.cwd = cwd
        self.projectName = projectName
            ?? URL(fileURLWithPath: cwd, isDirectory: true).lastPathComponent.nonEmpty
            ?? cwd
        self.displayTitle = displayTitle ?? self.projectName
        self.previewText = previewText
        self.lastMessage = lastMessage
        self.failureMarker = failureMarker
        self.failureMessage = failureMessage
        self.hasCompletedAssistantReply = hasCompletedAssistantReply
        self.clientKind = clientKind
        self.clientName = clientName
        self.needsAttention = needsAttention ?? phase.needsAttention
        self.needsApprovalResponse = needsApprovalResponse
        self.needsQuestionResponse = needsQuestionResponse
        self.supportsSessionScopedApproval = supportsSessionScopedApproval
        self.activePermission = activePermission
        self.intervention = intervention
        self.conversation = conversation
        self.lastActivity = lastActivity
        self.createdAt = createdAt
    }
}

public extension AgentSession {
    static let transportTextLimit = 1_200

    var transportSummary: AgentSession {
        var summary = self
        summary.conversation = []
        summary.previewText = summary.previewText?.truncatedForTransport(limit: Self.transportTextLimit)
        summary.lastMessage = summary.lastMessage?.truncatedForTransport(limit: Self.transportTextLimit)
        summary.failureMessage = summary.failureMessage?.truncatedForTransport(limit: Self.transportTextLimit)
        return summary
    }
}

public struct AgentSessionListResponse: Codable, Equatable, Sendable {
    public let sessions: [AgentSession]
    public let archivedSessionIDs: [String]

    public init(sessions: [AgentSession], archivedSessionIDs: [String] = []) {
        self.sessions = sessions
        self.archivedSessionIDs = archivedSessionIDs
    }

    private enum CodingKeys: String, CodingKey {
        case sessions
        case archivedSessionIDs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.sessions = try container.decode([AgentSession].self, forKey: .sessions)
        self.archivedSessionIDs = try container.decodeIfPresent([String].self, forKey: .archivedSessionIDs) ?? []
    }
}

public struct AgentSessionResponse: Codable, Equatable, Sendable {
    public let session: AgentSession

    public init(session: AgentSession) {
        self.session = session
    }
}

public struct AgentWorkspaceListResponse: Codable, Equatable, Sendable {
    public let workspaces: [AgentWorkspace]

    public init(workspaces: [AgentWorkspace]) {
        self.workspaces = workspaces
    }
}

public struct AgentOKResponse: Codable, Equatable, Sendable {
    public let ok: Bool

    public init(ok: Bool = true) {
        self.ok = ok
    }
}

public struct AgentConversationResponse: Codable, Equatable, Sendable {
    public let sessionID: String
    public let conversation: [AgentConversationItem]
    public let hasMore: Bool
    public let oldestCursor: String?

    public init(
        sessionID: String,
        conversation: [AgentConversationItem],
        hasMore: Bool,
        oldestCursor: String?
    ) {
        self.sessionID = sessionID
        self.conversation = conversation
        self.hasMore = hasMore
        self.oldestCursor = oldestCursor
    }
}

public struct AgentGatewayEvent: Codable, Equatable, Sendable {
    public let type: String
    public let sessions: [AgentSession]?
    public let session: AgentSession?
    public let workspaces: [AgentWorkspace]?
    public let archivedSessionIDs: [String]?

    public init(
        type: String,
        sessions: [AgentSession]? = nil,
        session: AgentSession? = nil,
        workspaces: [AgentWorkspace]? = nil,
        archivedSessionIDs: [String]? = nil
    ) {
        self.type = type
        self.sessions = sessions
        self.session = session
        self.workspaces = workspaces
        self.archivedSessionIDs = archivedSessionIDs
    }
}

public enum AgentClientLogLevel: String, Codable, Equatable, Sendable {
    case debug
    case info
    case success
    case warning
    case error
}

public struct AgentClientLogRequest: Codable, Equatable, Sendable {
    public let level: AgentClientLogLevel
    public let source: String
    public let category: String
    public let message: String
    public let detail: String?
    public let metadata: [String: String]

    public init(
        level: AgentClientLogLevel,
        source: String,
        category: String,
        message: String,
        detail: String? = nil,
        metadata: [String: String] = [:]
    ) {
        self.level = level
        self.source = source
        self.category = category
        self.message = message
        self.detail = detail
        self.metadata = metadata
    }
}

public struct AgentStartSessionRequest: Codable, Equatable, Sendable {
    public let cwd: String
    public let prompt: String
    public let provider: AgentProvider?
    public let model: String?

    public init(cwd: String, prompt: String, provider: AgentProvider? = nil, model: String? = nil) {
        self.cwd = cwd
        self.prompt = prompt
        self.provider = provider
        self.model = model
    }
}

public struct AgentSessionMessageRequest: Codable, Equatable, Sendable {
    public let text: String
    public let expectedTurnID: String?
    public let attachments: [AgentInputAttachment]

    public init(
        text: String,
        expectedTurnID: String? = nil,
        attachments: [AgentInputAttachment] = []
    ) {
        self.text = text
        self.expectedTurnID = expectedTurnID
        self.attachments = attachments
    }

    private enum CodingKeys: String, CodingKey {
        case text
        case expectedTurnID = "expectedTurnId"
        case attachments
    }
}

public struct AgentApprovalRequest: Codable, Equatable, Sendable {
    public let scope: String?

    public init(scope: String? = nil) {
        self.scope = scope
    }
}

public struct AgentDenyRequest: Codable, Equatable, Sendable {
    public let reason: String?

    public init(reason: String? = nil) {
        self.reason = reason
    }
}

public struct AgentAnswerRequest: Codable, Equatable, Sendable {
    public let answers: [String: [String]]

    public init(answers: [String: [String]]) {
        self.answers = answers
    }
}

public enum AgentControlError: LocalizedError, Equatable, Sendable {
    case badRequest(String)
    case unauthorized(String)
    case notFound(String)
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .badRequest(let message), .unauthorized(let message), .notFound(let message), .failed(let message):
            return message
        }
    }
}

extension String {
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func truncatedForTransport(limit: Int) -> String {
        guard count > limit else { return self }
        return String(prefix(limit)) + "..."
    }
}

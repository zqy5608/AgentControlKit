import Foundation

public enum AgentGitWorkspaceAction: String, Codable, CaseIterable, Equatable, Sendable {
    case status
    case diff
    case branches
    case log
    case remoteURL
    case commit
    case push
    case pull
    case checkout
    case createBranch
    case stash
    case stashPop
    case revertPatchPreview
    case revertPatchApply
    case checkpointCapture
    case checkpointRestorePreview
    case checkpointRestoreApply
    case hardResetToRemote
    case removeWorktree
    case permanentDelete
}

public enum AgentGitWorkspaceRisk: String, Codable, Equatable, Sendable {
    case readOnly
    case reversibleMutation
    case remoteMutation
    case destructive
}

public struct AgentGitWorkspaceDecision: Codable, Equatable, Sendable {
    public let action: AgentGitWorkspaceAction
    public let risk: AgentGitWorkspaceRisk
    public let isAllowedByDefault: Bool
    public let requiresExplicitConfirmation: Bool
    public let auditSummary: String

    public init(
        action: AgentGitWorkspaceAction,
        risk: AgentGitWorkspaceRisk,
        isAllowedByDefault: Bool,
        requiresExplicitConfirmation: Bool,
        auditSummary: String
    ) {
        self.action = action
        self.risk = risk
        self.isAllowedByDefault = isAllowedByDefault
        self.requiresExplicitConfirmation = requiresExplicitConfirmation
        self.auditSummary = auditSummary
    }
}

public struct AgentGitWorkspaceRequest: Codable, Equatable, Sendable {
    public let cwd: String
    public let action: AgentGitWorkspaceAction
    public let message: String?
    public let branchName: String?
    public let remoteName: String?
    public let confirm: Bool

    public init(
        cwd: String,
        action: AgentGitWorkspaceAction,
        message: String? = nil,
        branchName: String? = nil,
        remoteName: String? = nil,
        confirm: Bool = false
    ) {
        self.cwd = cwd
        self.action = action
        self.message = message
        self.branchName = branchName
        self.remoteName = remoteName
        self.confirm = confirm
    }
}

public struct AgentGitWorkspaceResult: Codable, Equatable, Sendable {
    public let decision: AgentGitWorkspaceDecision
    public let command: [String]
    public let cwd: String
    public let exitCode: Int32
    public let standardOutput: String
    public let standardError: String

    public init(
        decision: AgentGitWorkspaceDecision,
        command: [String],
        cwd: String,
        exitCode: Int32,
        standardOutput: String,
        standardError: String
    ) {
        self.decision = decision
        self.command = command
        self.cwd = cwd
        self.exitCode = exitCode
        self.standardOutput = standardOutput
        self.standardError = standardError
    }

    public var outputText: String {
        [standardOutput, standardError]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}

public struct AgentGitWorkspaceResponse: Codable, Equatable, Sendable {
    public let result: AgentGitWorkspaceResult

    public init(result: AgentGitWorkspaceResult) {
        self.result = result
    }
}

public enum AgentGitWorkspaceError: LocalizedError, Equatable, Sendable {
    case workspaceMissing
    case workspaceNotAllowed(String)
    case unsupportedAction(AgentGitWorkspaceAction)
    case confirmationRequired(AgentGitWorkspaceDecision)
    case blockedByPolicy(AgentGitWorkspaceDecision)
    case commandFailed(Int32, String)
    case launchFailed(String)

    public var errorDescription: String? {
        switch self {
        case .workspaceMissing:
            return "Workspace is required."
        case .workspaceNotAllowed(let path):
            return "Workspace is not allowed: \(path)"
        case .unsupportedAction(let action):
            return "Git action is not supported yet: \(action.rawValue)"
        case .confirmationRequired(let decision):
            return "Confirmation required for \(decision.action.rawValue)."
        case .blockedByPolicy(let decision):
            return decision.auditSummary
        case .commandFailed(_, let message):
            return message
        case .launchFailed(let message):
            return "Git could not be launched: \(message)"
        }
    }
}

public protocol AgentGitWorkspaceServicing: Sendable {
    func runGitWorkspaceAction(_ request: AgentGitWorkspaceRequest) async throws -> AgentGitWorkspaceResult
}

public struct AgentGitWorkspaceSafetyPolicy: Equatable, Sendable {
    public var allowsRemoteMutation: Bool
    public var allowsDestructiveActions: Bool

    public init(
        allowsRemoteMutation: Bool = false,
        allowsDestructiveActions: Bool = false
    ) {
        self.allowsRemoteMutation = allowsRemoteMutation
        self.allowsDestructiveActions = allowsDestructiveActions
    }

    public func decision(for action: AgentGitWorkspaceAction) -> AgentGitWorkspaceDecision {
        let risk = Self.risk(for: action)
        let requiresConfirmation = Self.requiresConfirmation(action)
        let allowed: Bool
        switch risk {
        case .readOnly:
            allowed = true
        case .reversibleMutation:
            allowed = true
        case .remoteMutation:
            allowed = allowsRemoteMutation
        case .destructive:
            allowed = allowsDestructiveActions
        }

        return AgentGitWorkspaceDecision(
            action: action,
            risk: risk,
            isAllowedByDefault: allowed,
            requiresExplicitConfirmation: requiresConfirmation || risk != .readOnly,
            auditSummary: Self.auditSummary(for: action, risk: risk, allowed: allowed)
        )
    }

    public static func risk(for action: AgentGitWorkspaceAction) -> AgentGitWorkspaceRisk {
        switch action {
        case .status, .diff, .branches, .log, .remoteURL, .revertPatchPreview, .checkpointRestorePreview:
            return .readOnly
        case .commit, .checkout, .createBranch, .stash, .stashPop, .revertPatchApply, .checkpointCapture, .checkpointRestoreApply:
            return .reversibleMutation
        case .push, .pull:
            return .remoteMutation
        case .hardResetToRemote, .removeWorktree, .permanentDelete:
            return .destructive
        }
    }

    public static func requiresConfirmation(_ action: AgentGitWorkspaceAction) -> Bool {
        switch action {
        case .status, .diff, .branches, .log, .remoteURL, .revertPatchPreview, .checkpointRestorePreview:
            return false
        case .commit, .checkout, .createBranch, .stash, .stashPop, .revertPatchApply, .checkpointCapture, .checkpointRestoreApply,
             .push, .pull, .hardResetToRemote, .removeWorktree, .permanentDelete:
            return true
        }
    }

    private static func auditSummary(
        for action: AgentGitWorkspaceAction,
        risk: AgentGitWorkspaceRisk,
        allowed: Bool
    ) -> String {
        let permission = allowed ? "allowed" : "blocked"
        return "\(action.rawValue) is \(permission) as \(risk.rawValue)"
    }
}

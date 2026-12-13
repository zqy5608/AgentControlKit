import AgentControlCore
import AgentControlGitSafety
import Foundation

actor AgentGitWorkspaceService: AgentGitWorkspaceServicing {
    private let workspaceProvider: @Sendable () async throws -> [AgentWorkspace]
    private let policy: AgentGitWorkspaceSafetyPolicy

    init(
        workspaceProvider: @escaping @Sendable () async throws -> [AgentWorkspace],
        policy: AgentGitWorkspaceSafetyPolicy = AgentGitWorkspaceSafetyPolicy(allowsRemoteMutation: true)
    ) {
        self.workspaceProvider = workspaceProvider
        self.policy = policy
    }

    func runGitWorkspaceAction(_ request: AgentGitWorkspaceRequest) async throws -> AgentGitWorkspaceResult {
        let cwd = request.cwd.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cwd.isEmpty else {
            throw AgentGitWorkspaceError.workspaceMissing
        }
        try await validateWorkspace(cwd)

        let decision = policy.decision(for: request.action)
        guard decision.isAllowedByDefault else {
            throw AgentGitWorkspaceError.blockedByPolicy(decision)
        }
        if decision.requiresExplicitConfirmation && !request.confirm {
            throw AgentGitWorkspaceError.confirmationRequired(decision)
        }

        switch request.action {
        case .status, .diff, .branches, .log, .remoteURL, .commit, .push, .pull, .checkout, .createBranch, .stash:
            return try await runSupportedAction(request, cwd: cwd, decision: decision)
        case .stashPop, .revertPatchPreview, .revertPatchApply, .checkpointCapture, .checkpointRestorePreview,
             .checkpointRestoreApply, .hardResetToRemote, .removeWorktree, .permanentDelete:
            throw AgentGitWorkspaceError.unsupportedAction(request.action)
        }
    }

    private func validateWorkspace(_ cwd: String) async throws {
        let allowedWorkspaces = try await workspaceProvider()
        guard allowedWorkspaces.isEmpty || allowedWorkspaces.contains(where: { $0.path == cwd }) else {
            throw AgentGitWorkspaceError.workspaceNotAllowed(cwd)
        }
    }

    private func runSupportedAction(
        _ request: AgentGitWorkspaceRequest,
        cwd: String,
        decision: AgentGitWorkspaceDecision
    ) async throws -> AgentGitWorkspaceResult {
        switch request.action {
        case .commit:
            return try await runCommit(request, cwd: cwd, decision: decision)
        default:
            let arguments = try gitArguments(for: request)
            let output = try await runProcess(arguments: arguments, cwd: cwd)
            return try resultOrThrow(output, decision: decision, command: ["git"] + arguments, cwd: cwd)
        }
    }

    private func runCommit(
        _ request: AgentGitWorkspaceRequest,
        cwd: String,
        decision: AgentGitWorkspaceDecision
    ) async throws -> AgentGitWorkspaceResult {
        let message = request.message?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let message, !message.isEmpty else {
            throw AgentGitWorkspaceError.commandFailed(2, "Commit message is required.")
        }

        let addOutput = try await runProcess(arguments: ["add", "-A"], cwd: cwd)
        if addOutput.exitCode != 0 {
            return try resultOrThrow(addOutput, decision: decision, command: ["git", "add", "-A"], cwd: cwd)
        }

        let commitOutput = try await runProcess(arguments: ["commit", "-m", message], cwd: cwd)
        let standardOutput = [addOutput.standardOutput, commitOutput.standardOutput]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        let standardError = [addOutput.standardError, commitOutput.standardError]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        return try resultOrThrow(
            ProcessOutput(exitCode: commitOutput.exitCode, standardOutput: standardOutput, standardError: standardError),
            decision: decision,
            command: ["git", "add", "-A", "&&", "git", "commit", "-m", message],
            cwd: cwd
        )
    }

    private func gitArguments(for request: AgentGitWorkspaceRequest) throws -> [String] {
        switch request.action {
        case .status:
            return ["status", "--short", "--branch"]
        case .diff:
            return ["diff", "--stat"]
        case .branches:
            return ["branch", "--all", "--verbose"]
        case .log:
            return ["log", "--oneline", "-n", "20"]
        case .remoteURL:
            return ["remote", "-v"]
        case .push:
            if let remote = request.remoteName?.trimmingCharacters(in: .whitespacesAndNewlines), !remote.isEmpty {
                return ["push", remote, "HEAD"]
            }
            return ["push"]
        case .pull:
            if let remote = request.remoteName?.trimmingCharacters(in: .whitespacesAndNewlines), !remote.isEmpty {
                return ["pull", "--ff-only", remote]
            }
            return ["pull", "--ff-only"]
        case .checkout:
            guard let branch = request.branchName?.trimmingCharacters(in: .whitespacesAndNewlines), !branch.isEmpty else {
                throw AgentGitWorkspaceError.commandFailed(2, "Branch name is required.")
            }
            return ["checkout", branch]
        case .createBranch:
            guard let branch = request.branchName?.trimmingCharacters(in: .whitespacesAndNewlines), !branch.isEmpty else {
                throw AgentGitWorkspaceError.commandFailed(2, "Branch name is required.")
            }
            return ["checkout", "-b", branch]
        case .stash:
            return ["stash", "push", "-u"]
        case .commit, .stashPop, .revertPatchPreview, .revertPatchApply, .checkpointCapture, .checkpointRestorePreview,
             .checkpointRestoreApply, .hardResetToRemote, .removeWorktree, .permanentDelete:
            throw AgentGitWorkspaceError.unsupportedAction(request.action)
        }
    }

    private func runProcess(arguments: [String], cwd: String) async throws -> ProcessOutput {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            let stdoutBuffer = LockedDataBuffer()
            let stderrBuffer = LockedDataBuffer()

            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["git"] + arguments
            process.currentDirectoryURL = URL(fileURLWithPath: cwd, isDirectory: true)
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if !data.isEmpty {
                    stdoutBuffer.append(data)
                }
            }
            stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if !data.isEmpty {
                    stderrBuffer.append(data)
                }
            }

            process.terminationHandler = { terminatedProcess in
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                stdoutBuffer.append(stdoutPipe.fileHandleForReading.availableData)
                stderrBuffer.append(stderrPipe.fileHandleForReading.availableData)
                continuation.resume(returning: ProcessOutput(
                    exitCode: terminatedProcess.terminationStatus,
                    standardOutput: stdoutBuffer.stringValue(),
                    standardError: stderrBuffer.stringValue()
                ))
            }

            do {
                try process.run()
            } catch {
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(throwing: AgentGitWorkspaceError.launchFailed(error.localizedDescription))
            }
        }
    }

    private func resultOrThrow(
        _ output: ProcessOutput,
        decision: AgentGitWorkspaceDecision,
        command: [String],
        cwd: String
    ) throws -> AgentGitWorkspaceResult {
        let result = AgentGitWorkspaceResult(
            decision: decision,
            command: command,
            cwd: cwd,
            exitCode: output.exitCode,
            standardOutput: output.standardOutput,
            standardError: output.standardError
        )
        guard output.exitCode == 0 else {
            throw AgentGitWorkspaceError.commandFailed(output.exitCode, result.outputText)
        }
        return result
    }
}

private struct ProcessOutput {
    let exitCode: Int32
    let standardOutput: String
    let standardError: String
}

private final class LockedDataBuffer: @unchecked Sendable {
    private var data = Data()
    private let lock = NSLock()

    func append(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    func stringValue() -> String {
        lock.lock()
        let value = String(data: data, encoding: .utf8) ?? ""
        lock.unlock()
        return value
    }
}

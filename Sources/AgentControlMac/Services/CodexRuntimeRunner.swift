import AgentControlCore
import Foundation

struct CodexRuntimeConfiguration: Equatable, Sendable {
    var mode: CodexRuntimeMode
    var executablePath: String
    var model: String
    var reasoningEffort: String
    var fullAuto: Bool
    var skipGitRepoCheck: Bool
    var appServerEndpoint: String
    var appServerAuthToken: String?

    static let defaultModel = "gpt-5.5"
    static let legacyDefaultModel = "gpt-5.2"
    static let defaultReasoningEffort = "xhigh"
    static let defaultAppServerEndpoint = "ws://127.0.0.1:1455"
    static let supportedModels = [
        CodexRuntimeOption(id: "gpt-5.5", displayName: "GPT-5.5"),
        CodexRuntimeOption(id: "gpt-5.4", displayName: "GPT-5.4"),
        CodexRuntimeOption(id: "gpt-5.4-mini", displayName: "GPT-5.4-Mini"),
        CodexRuntimeOption(id: "gpt-5.3-codex", displayName: "GPT-5.3 Codex"),
        CodexRuntimeOption(id: "gpt-5.3-codex-spark", displayName: "GPT-5.3 Codex Spark"),
        CodexRuntimeOption(id: "gpt-5.2", displayName: "GPT-5.2"),
    ]
    static let supportedReasoningEfforts = [
        CodexRuntimeOption(id: "low", displayName: "低"),
        CodexRuntimeOption(id: "medium", displayName: "中"),
        CodexRuntimeOption(id: "high", displayName: "高"),
        CodexRuntimeOption(id: "xhigh", displayName: "超高"),
    ]

    static var `default`: CodexRuntimeConfiguration {
        CodexRuntimeConfiguration(
            mode: .appServer,
            executablePath: CodexExecutableResolver.defaultExecutablePath(),
            model: defaultModel,
            reasoningEffort: defaultReasoningEffort,
            fullAuto: true,
            skipGitRepoCheck: true,
            appServerEndpoint: defaultAppServerEndpoint,
            appServerAuthToken: nil
        )
    }

    init(
        mode: CodexRuntimeMode = .exec,
        executablePath: String,
        model: String,
        reasoningEffort: String,
        fullAuto: Bool,
        skipGitRepoCheck: Bool,
        appServerEndpoint: String = defaultAppServerEndpoint,
        appServerAuthToken: String? = nil
    ) {
        self.mode = mode
        self.executablePath = executablePath
        self.model = model
        self.reasoningEffort = reasoningEffort
        self.fullAuto = fullAuto
        self.skipGitRepoCheck = skipGitRepoCheck
        self.appServerEndpoint = appServerEndpoint
        let trimmedToken = appServerAuthToken?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.appServerAuthToken = trimmedToken?.isEmpty == false ? trimmedToken : nil
    }

    static func modelOptions(including selectedModel: String) -> [CodexRuntimeOption] {
        let normalized = selectedModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty,
              !supportedModels.contains(where: { $0.id == normalized }) else {
            return supportedModels
        }
        return [CodexRuntimeOption(id: normalized, displayName: normalized)] + supportedModels
    }

    static func normalizedReasoningEffort(_ value: String) -> String {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard supportedReasoningEfforts.contains(where: { $0.id == normalized }) else {
            return defaultReasoningEffort
        }
        return normalized
    }
}

enum CodexRuntimeMode: String, CaseIterable, Identifiable, Sendable {
    case exec
    case appServer

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .exec:
            return "CLI"
        case .appServer:
            return "App Server"
        }
    }
}

struct CodexRuntimeOption: Identifiable, Hashable, Sendable {
    let id: String
    let displayName: String
}

struct CodexRuntimeResult: Sendable {
    let threadID: String?
    let finalMessage: String
    let rawOutput: String
    let standardError: String
}

enum CodexRuntimeStreamEvent: Sendable, Equatable {
    case threadStarted(String)
    case agentMessage(String)
    case toolUpdate(name: String, text: String, status: AgentToolStatus)
    case failure(String)
}

enum CodexRuntimeError: LocalizedError, Sendable {
    case executableMissing(String)
    case launchFailed(String)
    case failed(exitCode: Int32, message: String)
    case noFinalMessage(String)

    var errorDescription: String? {
        switch self {
        case .executableMissing(let path):
            return "Codex executable was not found at \(path)."
        case .launchFailed(let message):
            return "Codex could not be launched: \(message)"
        case .failed(_, let message):
            return message
        case .noFinalMessage(let output):
            return output.isEmpty ? "Codex finished without a final message." : output
        }
    }
}

enum CodexExecutableResolver {
    private static let bundledDesktopExecutablePath = "/Applications/Codex.app/Contents/Resources/codex"
    private static let legacyExecutablePaths = [
        "/opt/homebrew/bin/codex",
        "/usr/local/bin/codex",
        "/usr/bin/codex",
        "codex",
    ]

    static func defaultExecutablePath() -> String {
        let candidates = [bundledDesktopExecutablePath] + legacyExecutablePaths
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) } ?? "codex"
    }

    static func shouldMigrateStoredPath(_ path: String) -> Bool {
        let normalized = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard FileManager.default.isExecutableFile(atPath: bundledDesktopExecutablePath) else {
            return false
        }
        return legacyExecutablePaths.contains(normalized)
    }
}

protocol CodexRuntimeRunning: Sendable {
    func run(
        prompt: String,
        cwd: String,
        resumeThreadID: String?,
        attachments: [AgentInputAttachment],
        configuration: CodexRuntimeConfiguration,
        eventHandler: (@Sendable (CodexRuntimeStreamEvent) async -> Void)?
    ) async throws -> CodexRuntimeResult
}

struct CodexRuntimeRunner: CodexRuntimeRunning {
    func run(
        prompt: String,
        cwd: String,
        resumeThreadID: String?,
        attachments: [AgentInputAttachment],
        configuration: CodexRuntimeConfiguration,
        eventHandler: (@Sendable (CodexRuntimeStreamEvent) async -> Void)? = nil
    ) async throws -> CodexRuntimeResult {
        let command = try makeCommand(
            prompt: enrichedPrompt(prompt, attachments: attachments),
            cwd: cwd,
            resumeThreadID: resumeThreadID,
            attachments: attachments,
            configuration: configuration
        )

        let output = try await runProcess(
            executableURL: command.executableURL,
            arguments: command.arguments,
            currentDirectory: cwd,
            eventHandler: eventHandler
        )
        let parsed = parseJSONLines(output.standardOutput)

        if output.exitCode != 0 {
            let message = parsed.errorMessage
                ?? output.standardError.nonEmpty
                ?? output.standardOutput.nonEmpty
                ?? "Codex exited with code \(output.exitCode)."
            throw CodexRuntimeError.failed(exitCode: output.exitCode, message: message)
        }

        guard let finalMessage = parsed.finalMessage?.nonEmpty else {
            throw CodexRuntimeError.noFinalMessage("Codex finished without a final message.")
        }

        return CodexRuntimeResult(
            threadID: parsed.threadID,
            finalMessage: finalMessage,
            rawOutput: output.standardOutput,
            standardError: output.standardError
        )
    }

    func makeCommand(
        prompt: String,
        cwd: String,
        resumeThreadID: String?,
        attachments: [AgentInputAttachment],
        configuration: CodexRuntimeConfiguration
    ) throws -> (executableURL: URL, arguments: [String]) {
        let executablePath = configuration.executablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let executableURL: URL
        var arguments: [String]

        if executablePath.contains("/") {
            guard FileManager.default.isExecutableFile(atPath: executablePath) else {
                throw CodexRuntimeError.executableMissing(executablePath)
            }
            executableURL = URL(fileURLWithPath: executablePath)
            arguments = []
        } else {
            executableURL = URL(fileURLWithPath: "/usr/bin/env")
            arguments = [executablePath.isEmpty ? "codex" : executablePath]
        }

        if let resumeThreadID, !resumeThreadID.isEmpty {
            arguments.append(contentsOf: ["exec", "resume", "--json"])
        } else {
            arguments.append(contentsOf: ["exec", "--json"])
        }

        let model = configuration.model.trimmingCharacters(in: .whitespacesAndNewlines)
        if !model.isEmpty {
            arguments.append(contentsOf: ["-m", model])
        }
        let reasoningEffort = CodexRuntimeConfiguration.normalizedReasoningEffort(configuration.reasoningEffort)
        if !reasoningEffort.isEmpty {
            arguments.append(contentsOf: ["-c", "model_reasoning_effort=\"\(reasoningEffort)\""])
        }
        if configuration.fullAuto {
            arguments.append(contentsOf: ["-s", "danger-full-access"])
        } else {
            arguments.append(contentsOf: ["-s", "workspace-write"])
        }
        if configuration.skipGitRepoCheck {
            arguments.append("--skip-git-repo-check")
        }

        for attachment in attachments where attachment.kind == .image && FileManager.default.fileExists(atPath: attachment.path) {
            arguments.append(contentsOf: ["-i", attachment.path])
        }

        if let resumeThreadID, !resumeThreadID.isEmpty {
            arguments.append(resumeThreadID)
        } else {
            arguments.append(contentsOf: ["-C", cwd])
        }
        arguments.append(prompt)

        return (executableURL, arguments)
    }

    private func runProcess(
        executableURL: URL,
        arguments: [String],
        currentDirectory: String,
        eventHandler: (@Sendable (CodexRuntimeStreamEvent) async -> Void)?
    ) async throws -> ProcessOutput {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            let stdinPipe = Pipe()
            let stdoutBuffer = LockedDataBuffer()
            let stderrBuffer = LockedDataBuffer()
            let stdoutLines = LockedLineAccumulator()

            process.executableURL = executableURL
            process.arguments = arguments
            if FileManager.default.fileExists(atPath: currentDirectory) {
                process.currentDirectoryURL = URL(fileURLWithPath: currentDirectory, isDirectory: true)
            }
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe
            process.standardInput = stdinPipe

            stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if !data.isEmpty {
                    stdoutBuffer.append(data)
                    Self.emitStreamEvents(from: stdoutLines.append(data), eventHandler: eventHandler)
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
                let finalStdout = stdoutPipe.fileHandleForReading.availableData
                stdoutBuffer.append(finalStdout)
                Self.emitStreamEvents(from: stdoutLines.append(finalStdout) + stdoutLines.flush(), eventHandler: eventHandler)
                stderrBuffer.append(stderrPipe.fileHandleForReading.availableData)

                continuation.resume(returning: ProcessOutput(
                    exitCode: terminatedProcess.terminationStatus,
                    standardOutput: stdoutBuffer.stringValue(),
                    standardError: stderrBuffer.stringValue()
                ))
            }

            do {
                try process.run()
                stdinPipe.fileHandleForWriting.closeFile()
            } catch {
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(throwing: CodexRuntimeError.launchFailed(error.localizedDescription))
            }
        }
    }

    private func enrichedPrompt(_ prompt: String, attachments: [AgentInputAttachment]) -> String {
        guard !attachments.isEmpty else { return prompt }
        let attachmentText = attachments.map { attachment in
            "- \(attachment.displayName): \(attachment.path)"
        }.joined(separator: "\n")
        return """
        \(prompt)

        Attachments available on the local filesystem:
        \(attachmentText)
        """
    }

    private static func emitStreamEvents(
        from lines: [String],
        eventHandler: (@Sendable (CodexRuntimeStreamEvent) async -> Void)?
    ) {
        guard let eventHandler else { return }
        for line in lines {
            guard let event = streamEvent(from: line) else { continue }
            Task {
                await eventHandler(event)
            }
        }
    }

    private static func streamEvent(from line: String) -> CodexRuntimeStreamEvent? {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["type"] as? String else {
            return nil
        }

        if type == "thread.started", let value = object["thread_id"] as? String {
            return .threadStarted(value)
        }

        if type == "turn.failed",
           let error = object["error"] as? [String: Any],
           let message = error["message"] as? String {
            return .failure(message)
        }
        if type == "error", let message = object["message"] as? String {
            return .failure(message)
        }

        guard type == "item.completed",
              let item = object["item"] as? [String: Any],
              let itemType = item["type"] as? String else {
            return nil
        }

        switch itemType {
        case "agent_message":
            if let text = item["text"] as? String {
                return .agentMessage(text)
            }
        case "tool_call":
            let name = (item["name"] as? String)
                ?? (item["tool_name"] as? String)
                ?? "tool"
            return .toolUpdate(name: name, text: "工具调用完成：\(name)", status: .success)
        case "tool_call_output":
            let text = (item["output"] as? String)
                ?? (item["text"] as? String)
                ?? "工具输出已返回。"
            return .toolUpdate(name: "tool output", text: text, status: .success)
        default:
            break
        }
        return nil
    }

    private func parseJSONLines(_ text: String) -> ParsedCodexOutput {
        var threadID: String?
        var finalMessage: String?
        var errorMessage: String?

        for line in text.split(whereSeparator: \.isNewline) {
            guard let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = object["type"] as? String else {
                continue
            }

            if type == "thread.started", let value = object["thread_id"] as? String {
                threadID = value
            }

            if type == "item.completed",
               let item = object["item"] as? [String: Any],
               item["type"] as? String == "agent_message",
               let text = item["text"] as? String {
                finalMessage = text
            }

            if type == "turn.failed",
               let error = object["error"] as? [String: Any],
               let message = error["message"] as? String {
                errorMessage = message
            } else if type == "error", let message = object["message"] as? String {
                errorMessage = message
            }
        }

        return ParsedCodexOutput(threadID: threadID, finalMessage: finalMessage, errorMessage: errorMessage)
    }
}

private struct ProcessOutput {
    let exitCode: Int32
    let standardOutput: String
    let standardError: String
}

private struct ParsedCodexOutput {
    let threadID: String?
    let finalMessage: String?
    let errorMessage: String?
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

private final class LockedLineAccumulator: @unchecked Sendable {
    private var pending = Data()
    private let lock = NSLock()

    func append(_ chunk: Data) -> [String] {
        guard !chunk.isEmpty else { return [] }
        lock.lock()
        pending.append(chunk)
        let lines = consumeCompleteLines()
        lock.unlock()
        return lines
    }

    func flush() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        guard !pending.isEmpty else { return [] }
        let line = String(data: pending, encoding: .utf8)?
            .trimmingCharacters(in: .newlines)
        pending.removeAll(keepingCapacity: true)
        return line?.isEmpty == false ? [line!] : []
    }

    private func consumeCompleteLines() -> [String] {
        var lines: [String] = []
        let newline = Data([0x0A])
        while let range = pending.range(of: newline) {
            let lineData = pending[..<range.lowerBound]
            if let line = String(data: lineData, encoding: .utf8)?
                .trimmingCharacters(in: .newlines),
               !line.isEmpty {
                lines.append(line)
            }
            pending.removeSubrange(pending.startIndex..<range.upperBound)
        }
        return lines
    }
}

private extension String {
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

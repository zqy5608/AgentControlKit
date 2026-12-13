import Foundation

@MainActor
final class CodexAppServerProcessController {
    private var process: Process?
    private var endpoint: String?

    deinit {
        process?.terminate()
    }

    func ensureRunning(executablePath: String, endpoint: String) async throws {
        let normalizedEndpoint = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedEndpoint.isEmpty else { return }
        if process?.isRunning == true, self.endpoint == normalizedEndpoint {
            return
        }

        stop()

        let command = try makeCommand(executablePath: executablePath, endpoint: normalizedEndpoint)
        let process = Process()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.executableURL = command.executableURL
        process.arguments = command.arguments
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        drain(stdoutPipe)
        drain(stderrPipe)
        try process.run()

        self.process = process
        self.endpoint = normalizedEndpoint
        try? await Task.sleep(nanoseconds: 350_000_000)
    }

    func stop() {
        process?.terminate()
        process = nil
        endpoint = nil
    }

    private func makeCommand(executablePath: String, endpoint: String) throws -> (executableURL: URL, arguments: [String]) {
        let trimmedPath = executablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedPath.contains("/") {
            guard FileManager.default.isExecutableFile(atPath: trimmedPath) else {
                throw CodexRuntimeError.executableMissing(trimmedPath)
            }
            return (URL(fileURLWithPath: trimmedPath), ["app-server", "--listen", endpoint])
        }

        return (
            URL(fileURLWithPath: "/usr/bin/env"),
            [trimmedPath.isEmpty ? "codex" : trimmedPath, "app-server", "--listen", endpoint]
        )
    }

    private func drain(_ pipe: Pipe) {
        pipe.fileHandleForReading.readabilityHandler = { handle in
            _ = handle.availableData
        }
    }
}

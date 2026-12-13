@testable import AgentControlMacRuntime
import XCTest

final class CodexRuntimeRunnerTests: XCTestCase {
    func testDefaultRuntimeUsesGPT55AndXHighReasoning() {
        XCTAssertEqual(CodexRuntimeConfiguration.default.mode, .appServer)
        XCTAssertEqual(CodexRuntimeConfiguration.default.model, "gpt-5.5")
        XCTAssertEqual(CodexRuntimeConfiguration.default.reasoningEffort, "xhigh")
        XCTAssertEqual(CodexRuntimeConfiguration.default.appServerEndpoint, "ws://127.0.0.1:1455")
        XCTAssertNil(CodexRuntimeConfiguration.default.appServerAuthToken)
    }

    func testCommandIncludesModelAndReasoningEffort() throws {
        let configuration = CodexRuntimeConfiguration(
            executablePath: "codex",
            model: "gpt-5.5",
            reasoningEffort: "high",
            fullAuto: true,
            skipGitRepoCheck: true
        )

        let command = try CodexRuntimeRunner().makeCommand(
            prompt: "Hello",
            cwd: "/tmp",
            resumeThreadID: nil,
            attachments: [],
            configuration: configuration
        )

        XCTAssertEqual(command.arguments.prefix(2), ["codex", "exec"])
        XCTAssertContainsArgumentPair(command.arguments, flag: "-m", value: "gpt-5.5")
        XCTAssertContainsArgumentPair(command.arguments, flag: "-c", value: "model_reasoning_effort=\"high\"")
        XCTAssertContainsArgumentPair(command.arguments, flag: "-s", value: "danger-full-access")
        XCTAssertContainsArgumentPair(command.arguments, flag: "-C", value: "/tmp")
    }

    func testInvalidReasoningEffortFallsBackToDefault() throws {
        let configuration = CodexRuntimeConfiguration(
            executablePath: "codex",
            model: "gpt-5.5",
            reasoningEffort: "invalid",
            fullAuto: true,
            skipGitRepoCheck: true
        )

        let command = try CodexRuntimeRunner().makeCommand(
            prompt: "Hello",
            cwd: "/tmp",
            resumeThreadID: nil,
            attachments: [],
            configuration: configuration
        )

        XCTAssertContainsArgumentPair(command.arguments, flag: "-c", value: "model_reasoning_effort=\"xhigh\"")
    }

    private func XCTAssertContainsArgumentPair(
        _ arguments: [String],
        flag: String,
        value: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let index = arguments.firstIndex(of: flag),
              arguments.indices.contains(arguments.index(after: index)) else {
            XCTFail("Missing argument flag \(flag)", file: file, line: line)
            return
        }
        XCTAssertEqual(arguments[arguments.index(after: index)], value, file: file, line: line)
    }
}

import AgentControlWindowsSupport
import XCTest

final class AgentControlWindowsCommandTests: XCTestCase {
    func testEmptyArgumentsShowHelp() throws {
        let invocation = try AgentControlWindowsInvocation.parse(
            [],
            environment: [:],
            currentDirectory: #"C:\work"#
        )

        XCTAssertEqual(invocation.endpoint, AgentControlWindowsInvocation.defaultEndpoint)
        XCTAssertEqual(invocation.command, .help)
    }

    func testParsesStartSessionWithGlobalAndRuntimeOptions() throws {
        let invocation = try AgentControlWindowsInvocation.parse(
            [
                "--endpoint", "ws://localhost:1455",
                "--token", "secret",
                "sessions", "start",
                "--cwd", #"C:\work\project"#,
                "--prompt", "Implement Windows support",
                "--model", "gpt-5.4",
                "--reasoning-effort", "high",
                "--no-full-auto",
            ],
            environment: [:],
            currentDirectory: #"C:\fallback"#
        )

        XCTAssertEqual(invocation.endpoint, "ws://localhost:1455")
        XCTAssertEqual(invocation.token, "secret")
        XCTAssertEqual(
            invocation.command,
            .startSession(
                cwd: #"C:\work\project"#,
                prompt: "Implement Windows support",
                model: "gpt-5.4",
                reasoningEffort: "high",
                fullAuto: false
            )
        )
    }

    func testStartSessionUsesEnvironmentDefaults() throws {
        let invocation = try AgentControlWindowsInvocation.parse(
            ["start", "--prompt", "Use defaults"],
            environment: [
                "AGENTCONTROL_CODEX_APP_SERVER_ENDPOINT": "ws://10.0.0.2:1455",
                "AGENTCONTROL_CODEX_APP_SERVER_TOKEN": "from-env",
                "AGENTCONTROL_CODEX_MODEL": "gpt-5.3-codex",
                "AGENTCONTROL_CODEX_REASONING_EFFORT": "medium",
                "AGENTCONTROL_CODEX_FULL_AUTO": "false",
            ],
            currentDirectory: #"C:\work\default"#
        )

        XCTAssertEqual(invocation.endpoint, "ws://10.0.0.2:1455")
        XCTAssertEqual(invocation.token, "from-env")
        XCTAssertEqual(
            invocation.command,
            .startSession(
                cwd: #"C:\work\default"#,
                prompt: "Use defaults",
                model: "gpt-5.3-codex",
                reasoningEffort: "medium",
                fullAuto: false
            )
        )
    }

    func testParsesAnswerPairs() throws {
        let invocation = try AgentControlWindowsInvocation.parse(
            ["answer", "abc123", "--answer", "choice=yes", "--answer", "choice=also-yes"],
            environment: [:],
            currentDirectory: #"C:\work"#
        )

        XCTAssertEqual(
            invocation.command,
            .answer(sessionID: "abc123", answers: ["choice": ["yes", "also-yes"]])
        )
    }

    func testMissingPromptThrowsUsageError() {
        XCTAssertThrowsError(
            try AgentControlWindowsInvocation.parse(
                ["sessions", "start", "--cwd", #"C:\work"#],
                environment: [:],
                currentDirectory: #"C:\fallback"#
            )
        ) { error in
            XCTAssertEqual(
                error as? AgentControlWindowsError,
                .usage("Usage: agentcontrol-win sessions start --cwd <path> --prompt <text>")
            )
        }
    }
}

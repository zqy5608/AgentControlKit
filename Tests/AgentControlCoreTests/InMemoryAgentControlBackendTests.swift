import XCTest
@testable import AgentControlCore

final class InMemoryAgentControlBackendTests: XCTestCase {
    func testTransportSummaryDropsConversationButKeepsSessionFields() {
        let longMessage = String(repeating: "large", count: 400)
        let session = AgentSession(
            id: "session-1",
            phase: .waitingForInput,
            cwd: "/tmp/project",
            displayTitle: "Project",
            previewText: longMessage,
            lastMessage: longMessage,
            conversation: [
                AgentConversationItem(id: "1", kind: .user, text: longMessage)
            ],
            lastActivity: Date(timeIntervalSince1970: 100)
        )

        let summary = session.transportSummary

        XCTAssertEqual(summary.id, session.id)
        XCTAssertEqual(summary.displayTitle, "Project")
        XCTAssertEqual(summary.previewText?.count, AgentSession.transportTextLimit + 3)
        XCTAssertEqual(summary.lastMessage?.count, AgentSession.transportTextLimit + 3)
        XCTAssertEqual(summary.lastActivity, Date(timeIntervalSince1970: 100))
        XCTAssertTrue(summary.conversation.isEmpty)
    }

    func testStartAndContinueSession() async throws {
        let backend = InMemoryAgentControlBackend(
            workspaces: [AgentWorkspace(path: "/tmp/demo")],
            clock: { Date(timeIntervalSince1970: 100) }
        )

        let session = try await backend.startSession(AgentStartSessionRequest(
            cwd: "/tmp/demo",
            prompt: "Build a plan",
            provider: .codex
        ))

        XCTAssertEqual(session.provider, .codex)
        XCTAssertEqual(session.cwd, "/tmp/demo")
        XCTAssertEqual(session.conversation.count, 1)

        let updated = try await backend.sendMessage(
            sessionID: session.id,
            request: AgentSessionMessageRequest(text: "Continue")
        )

        XCTAssertEqual(updated.phase, .processing)
        XCTAssertEqual(updated.lastMessage, "Continue")
        XCTAssertEqual(updated.conversation.count, 2)
    }

    func testConversationPagingUsesCursor() async throws {
        let session = AgentSession(
            id: "session-1",
            cwd: "/tmp/demo",
            conversation: [
                AgentConversationItem(id: "1", kind: .user, text: "one"),
                AgentConversationItem(id: "2", kind: .assistant, text: "two"),
                AgentConversationItem(id: "3", kind: .user, text: "three"),
            ]
        )
        let backend = InMemoryAgentControlBackend(sessions: [session])

        let page = try await backend.conversation(sessionID: "session-1", before: "3", limit: 1)

        XCTAssertEqual(page.sessionID, "session-1")
        XCTAssertEqual(page.conversation.map(\.id), ["2"])
        XCTAssertTrue(page.hasMore)
        XCTAssertEqual(page.oldestCursor, "2")
    }
}

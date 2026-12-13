import AgentControlCodex
import AgentControlCore
import XCTest

final class CodexAppServerBackendTests: XCTestCase {
    func testStartSessionCreatesThreadThenStartsTurn() async throws {
        let transport = MockCodexTransport(responses: [
            "thread/start": CodexAppServerRPCResponse(
                id: "1",
                result: .object([
                    "thread": .object([
                        "id": .string("thread-1"),
                        "title": .string("New task"),
                        "cwd": .string("/tmp/project"),
                    ]),
                ])
            ),
            "turn/start": CodexAppServerRPCResponse(id: "2", result: .object(["ok": .bool(true)])),
        ])
        let backend = CodexAppServerBackend(
            workspaces: [AgentWorkspace(path: "/tmp/project")],
            transport: transport,
            clock: { Date(timeIntervalSince1970: 10) }
        )

        let session = try await backend.startSession(AgentStartSessionRequest(
            cwd: "/tmp/project",
            prompt: "Build this",
            provider: .codex,
            model: "gpt-test"
        ))

        XCTAssertEqual(session.id, "thread-1")
        XCTAssertEqual(session.phase, .processing)
        XCTAssertEqual(session.conversation.map(\.kind), [.user])
        XCTAssertEqual(session.conversation.first?.text, "Build this")
        let requestedMethods = await transport.requestedMethods()
        let sentRequests = await transport.requests()
        XCTAssertEqual(requestedMethods, ["thread/start", "turn/start"])
        XCTAssertEqual(sentRequests[0].params?.objectValue?["model"]?.stringValue, "gpt-test")
        XCTAssertEqual(sentRequests[0].params?.objectValue?["approvalPolicy"]?.stringValue, "never")
        XCTAssertEqual(sentRequests[0].params?.objectValue?["sandbox"]?.stringValue, "danger-full-access")
        let turnParams = try XCTUnwrap(sentRequests[1].params?.objectValue)
        XCTAssertEqual(turnParams["approvalPolicy"]?.stringValue, "never")
        XCTAssertEqual(turnParams["sandboxPolicy"]?.objectValue?["type"]?.stringValue, "dangerFullAccess")
        XCTAssertEqual(turnParams["input"]?.arrayValue?.first?.objectValue?["type"]?.stringValue, "text")
        XCTAssertEqual(turnParams["input"]?.arrayValue?.first?.objectValue?["text"]?.stringValue, "Build this")
    }

    func testListSessionsUsesEmptyObjectParamsForThreadList() async throws {
        let transport = MockCodexTransport(responses: [
            "thread/list": CodexAppServerRPCResponse(id: "1", result: .object(["data": .array([])])),
        ])
        let backend = CodexAppServerBackend(transport: transport)

        _ = try await backend.listSessions()

        let sentRequests = await transport.requests()
        XCTAssertEqual(sentRequests.first?.method, "thread/list")
        XCTAssertEqual(sentRequests.first?.params?.objectValue?.count, 0)
    }

    func testArchivedThreadsAreHiddenFromSessionList() async throws {
        let transport = MockCodexTransport(responses: [
            "thread/list": CodexAppServerRPCResponse(
                id: "1",
                result: .object([
                    "threads": .array([
                        .object([
                            "id": .string("active-thread"),
                            "title": .string("Active"),
                            "cwd": .string("/tmp/project"),
                            "status": .object(["type": .string("idle")]),
                        ]),
                        .object([
                            "id": .string("archived-thread"),
                            "title": .string("Archived"),
                            "cwd": .string("/tmp/project"),
                            "archivedAt": .string("2026-05-12T17:00:00Z"),
                            "status": .object(["type": .string("idle")]),
                        ]),
                    ]),
                ])
            ),
            "thread/read": CodexAppServerRPCResponse(
                id: "2",
                result: .object([
                    "thread": .object([
                        "id": .string("archived-thread"),
                        "title": .string("Archived"),
                        "cwd": .string("/tmp/project"),
                        "archived": .bool(true),
                    ]),
                ])
            ),
        ])
        let backend = CodexAppServerBackend(transport: transport)

        let sessions = try await backend.listSessions()
        let archivedSession = try await backend.session(id: "archived-thread")

        XCTAssertEqual(sessions.map(\.id), ["active-thread"])
        XCTAssertNil(archivedSession)
    }

    func testThreadListCompletionSummarySynthesizesAssistantReplyWhenCompletionEventIsMissing() async throws {
        let transport = MockCodexTransport(responses: [
            "thread/start": CodexAppServerRPCResponse(
                id: "1",
                result: .object([
                    "thread": .object([
                        "id": .string("thread-1"),
                        "title": .string("New task"),
                        "cwd": .string("/tmp/project"),
                    ]),
                ])
            ),
            "turn/start": CodexAppServerRPCResponse(id: "2", result: .object(["ok": .bool(true)])),
        ])
        let backend = CodexAppServerBackend(
            workspaces: [AgentWorkspace(path: "/tmp/project")],
            transport: transport
        )

        _ = try await backend.startSession(AgentStartSessionRequest(cwd: "/tmp/project", prompt: "Build this"))
        await transport.setResponse(
            CodexAppServerRPCResponse(
                id: "3",
                result: .object([
                    "threads": .array([
                        .object([
                            "id": .string("thread-1"),
                            "title": .string("New task"),
                            "cwd": .string("/tmp/project"),
                            "preview": .string("Finished from thread summary"),
                            "updatedAt": .number(20),
                            "status": .object(["type": .string("idle")]),
                        ]),
                    ]),
                ])
            ),
            for: "thread/list"
        )

        let sessions = try await backend.listSessions()
        let completed = try XCTUnwrap(sessions.first)

        XCTAssertEqual(completed.phase, .waitingForInput)
        XCTAssertTrue(completed.hasCompletedAssistantReply)
        XCTAssertEqual(completed.lastMessage, "Finished from thread summary")
        XCTAssertEqual(completed.conversation.map(\.kind), [.user, .assistant])
    }

    func testThreadUpdatedCompletionSummarySynthesizesAssistantReplyWhenCompletionEventIsMissing() async throws {
        let transport = MockCodexTransport(responses: [
            "thread/start": CodexAppServerRPCResponse(
                id: "1",
                result: .object([
                    "thread": .object([
                        "id": .string("thread-2"),
                        "title": .string("New task"),
                        "cwd": .string("/tmp/project"),
                    ]),
                ])
            ),
            "turn/start": CodexAppServerRPCResponse(id: "2", result: .object(["ok": .bool(true)])),
        ])
        let backend = CodexAppServerBackend(
            workspaces: [AgentWorkspace(path: "/tmp/project")],
            transport: transport
        )

        _ = try await backend.startSession(AgentStartSessionRequest(cwd: "/tmp/project", prompt: "Build this"))
        await backend.ingest(CodexAppServerRPCNotification(
            method: "thread/updated",
            params: .object([
                "thread": .object([
                    "id": .string("thread-2"),
                    "title": .string("New task"),
                    "cwd": .string("/tmp/project"),
                    "preview": .string("Finished from thread update"),
                    "updatedAt": .number(20),
                    "status": .object(["type": .string("idle")]),
                ]),
            ])
        ))

        let completedSession = try await backend.session(id: "thread-2")
        let completed = try XCTUnwrap(completedSession)

        XCTAssertEqual(completed.phase, .waitingForInput)
        XCTAssertTrue(completed.hasCompletedAssistantReply)
        XCTAssertEqual(completed.lastMessage, "Finished from thread update")
        XCTAssertEqual(completed.conversation.map(\.kind), [.user, .assistant])
    }

    func testIdleThreadUpdateSynthesizesReplyWhenPreviewWasUpdatedWhileRunning() async throws {
        let transport = MockCodexTransport(responses: [
            "thread/start": CodexAppServerRPCResponse(
                id: "1",
                result: .object([
                    "thread": .object([
                        "id": .string("thread-3"),
                        "title": .string("New task"),
                        "cwd": .string("/tmp/project"),
                    ]),
                ])
            ),
            "turn/start": CodexAppServerRPCResponse(id: "2", result: .object(["ok": .bool(true)])),
        ])
        let backend = CodexAppServerBackend(
            workspaces: [AgentWorkspace(path: "/tmp/project")],
            transport: transport
        )

        _ = try await backend.startSession(AgentStartSessionRequest(cwd: "/tmp/project", prompt: "Build this"))
        await backend.ingest(CodexAppServerRPCNotification(
            method: "thread/updated",
            params: .object([
                "thread": .object([
                    "id": .string("thread-3"),
                    "title": .string("New task"),
                    "cwd": .string("/tmp/project"),
                    "preview": .string("Finished while still marked running"),
                    "updatedAt": .number(20),
                    "status": .object(["type": .string("active")]),
                ]),
            ])
        ))

        let runningSession = try await backend.session(id: "thread-3")
        XCTAssertEqual(runningSession?.phase, .processing)
        XCTAssertFalse(runningSession?.hasCompletedAssistantReply == true)

        await backend.ingest(CodexAppServerRPCNotification(
            method: "thread/updated",
            params: .object([
                "thread": .object([
                    "id": .string("thread-3"),
                    "title": .string("New task"),
                    "cwd": .string("/tmp/project"),
                    "preview": .string("Finished while still marked running"),
                    "updatedAt": .number(21),
                    "status": .object(["type": .string("idle")]),
                ]),
            ])
        ))

        let completedSession = try await backend.session(id: "thread-3")
        let completed = try XCTUnwrap(completedSession)

        XCTAssertEqual(completed.phase, .waitingForInput)
        XCTAssertTrue(completed.hasCompletedAssistantReply)
        XCTAssertEqual(completed.lastMessage, "Finished while still marked running")
        XCTAssertEqual(completed.conversation.map(\.kind), [.user, .assistant])
    }

    func testTurnCompletedForUnknownThreadIsAppliedWhenThreadSnapshotArrives() async throws {
        let transport = MockCodexTransport(responses: [
            "thread/list": CodexAppServerRPCResponse(
                id: "1",
                result: .object([
                    "threads": .array([
                        .object([
                            "id": .string("external-thread"),
                            "title": .string("External Codex task"),
                            "cwd": .string("/tmp/project"),
                            "preview": .string("Fallback preview"),
                            "updatedAt": .number(50),
                            "status": .object(["type": .string("idle")]),
                        ]),
                    ]),
                ])
            ),
        ])
        let backend = CodexAppServerBackend(
            workspaces: [AgentWorkspace(path: "/tmp/project")],
            transport: transport,
            clock: { Date(timeIntervalSince1970: 40) }
        )

        await backend.ingest(CodexAppServerRPCNotification(
            method: "turn/completed",
            params: .object([
                "threadId": .string("external-thread"),
                "text": .string("Done from Codex app"),
            ])
        ))

        let sessions = try await backend.listSessions()
        let completed = try XCTUnwrap(sessions.first)

        XCTAssertEqual(completed.id, "external-thread")
        XCTAssertEqual(completed.phase, .waitingForInput)
        XCTAssertTrue(completed.hasCompletedAssistantReply)
        XCTAssertEqual(completed.lastMessage, "Done from Codex app")
        XCTAssertEqual(completed.conversation.map(\.kind), [.assistant])
    }

    func testUnknownThreadCompletionWaitsUntilThreadIsIdle() async throws {
        let backend = CodexAppServerBackend(
            transport: MockCodexTransport(responses: [:]),
            clock: { Date(timeIntervalSince1970: 40) }
        )

        await backend.ingest(CodexAppServerRPCNotification(
            method: "turn/completed",
            params: .object([
                "threadId": .string("external-thread"),
                "text": .string("Done from Codex app"),
            ])
        ))
        await backend.ingest(CodexAppServerRPCNotification(
            method: "thread/updated",
            params: .object([
                "thread": .object([
                    "id": .string("external-thread"),
                    "title": .string("External Codex task"),
                    "cwd": .string("/tmp/project"),
                    "preview": .string("Done from Codex app"),
                    "updatedAt": .number(45),
                    "status": .object(["type": .string("active")]),
                ]),
            ])
        ))

        let runningSession = try await backend.session(id: "external-thread")
        XCTAssertEqual(runningSession?.phase, .processing)
        XCTAssertFalse(runningSession?.hasCompletedAssistantReply == true)

        await backend.ingest(CodexAppServerRPCNotification(
            method: "thread/updated",
            params: .object([
                "thread": .object([
                    "id": .string("external-thread"),
                    "title": .string("External Codex task"),
                    "cwd": .string("/tmp/project"),
                    "preview": .string("Done from Codex app"),
                    "updatedAt": .number(50),
                    "status": .object(["type": .string("idle")]),
                ]),
            ])
        ))

        let completedSession = try await backend.session(id: "external-thread")
        let completed = try XCTUnwrap(completedSession)

        XCTAssertEqual(completed.phase, .waitingForInput)
        XCTAssertTrue(completed.hasCompletedAssistantReply)
        XCTAssertEqual(completed.lastMessage, "Done from Codex app")
        XCTAssertEqual(completed.conversation.map(\.kind), [.assistant])
    }

    func testTurnStartParamsCanUseWorkspaceWriteWhenFullAutoIsDisabled() async throws {
        let transport = MockCodexTransport(responses: [
            "thread/start": CodexAppServerRPCResponse(
                id: "1",
                result: .object(["thread": .object(["id": .string("thread-1"), "cwd": .string("/tmp")])])
            ),
            "turn/start": CodexAppServerRPCResponse(id: "2", result: .object(["ok": .bool(true)])),
        ])
        let backend = CodexAppServerBackend(
            workspaces: [AgentWorkspace(path: "/tmp")],
            transport: transport,
            runtimeOptions: CodexAppServerBackend.RuntimeOptions(reasoningEffort: "high", fullAuto: false)
        )

        _ = try await backend.startSession(AgentStartSessionRequest(cwd: "/tmp", prompt: "Run"))

        let sentRequests = await transport.requests()
        XCTAssertEqual(sentRequests[0].params?.objectValue?["approvalPolicy"]?.stringValue, "on-request")
        XCTAssertEqual(sentRequests[0].params?.objectValue?["sandbox"]?.stringValue, "workspace-write")
        XCTAssertEqual(sentRequests[1].params?.objectValue?["effort"]?.stringValue, "high")
        XCTAssertEqual(sentRequests[1].params?.objectValue?["sandboxPolicy"]?.objectValue?["type"]?.stringValue, "workspaceWrite")
    }

    func testApprovalRequestCanBeResolved() async throws {
        let transport = MockCodexTransport(responses: [
            "thread/start": CodexAppServerRPCResponse(
                id: "1",
                result: .object(["thread": .object(["id": .string("thread-1"), "cwd": .string("/tmp")])])
            ),
            "turn/start": CodexAppServerRPCResponse(id: "2", result: .object(["ok": .bool(true)])),
            "agent/approval/resolve": CodexAppServerRPCResponse(id: "3", result: .object(["ok": .bool(true)])),
        ])
        let backend = CodexAppServerBackend(
            workspaces: [AgentWorkspace(path: "/tmp")],
            transport: transport
        )

        _ = try await backend.startSession(AgentStartSessionRequest(cwd: "/tmp", prompt: "Run"))
        await backend.ingest(CodexAppServerRPCNotification(
            method: "agent/approval/requested",
            params: .object([
                "threadId": .string("thread-1"),
                "requestId": .string("approval-1"),
                "message": .string("Allow command?"),
            ])
        ))

        let waiting = try await backend.session(id: "thread-1")
        XCTAssertEqual(waiting?.phase, .waitingForApproval)
        XCTAssertTrue(waiting?.needsApprovalResponse == true)

        let approved = try await backend.approve(sessionID: "thread-1", request: AgentApprovalRequest(scope: "once"))
        XCTAssertEqual(approved.phase, .processing)
        XCTAssertFalse(approved.needsApprovalResponse)
        let requestedMethods = await transport.requestedMethods()
        XCTAssertEqual(requestedMethods.last, "agent/approval/resolve")
    }
}

private actor MockCodexTransport: CodexAppServerTransport {
    private var sentRequests: [CodexAppServerRPCRequest] = []
    private var responses: [String: CodexAppServerRPCResponse]

    init(responses: [String: CodexAppServerRPCResponse]) {
        self.responses = responses
    }

    func send(_ request: CodexAppServerRPCRequest) async throws -> CodexAppServerRPCResponse {
        sentRequests.append(request)
        let response = responses[request.method]

        guard let response else {
            return CodexAppServerRPCResponse(
                id: request.id,
                error: CodexAppServerRPCError(code: -32601, message: "No mock response")
            )
        }
        return response
    }

    func requestedMethods() -> [String] {
        requests().map(\.method)
    }

    func requests() -> [CodexAppServerRPCRequest] {
        return sentRequests
    }

    func setResponse(_ response: CodexAppServerRPCResponse, for method: String) {
        responses[method] = response
    }
}

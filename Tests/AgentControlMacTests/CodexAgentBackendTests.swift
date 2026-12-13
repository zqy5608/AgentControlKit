import AgentControlCodex
@testable import AgentControlCore
@testable import AgentControlMacRuntime
import Foundation
import SQLite3
import XCTest

final class CodexAgentBackendTests: XCTestCase {
    func testAppServerModeRoutesStartSessionThroughAppServerTransport() async throws {
        let transport = RecordingAppServerTransport(responses: [
            "thread/start": CodexAppServerRPCResponse(
                id: "1",
                result: .object([
                    "thread": .object([
                        "id": .string("thread-appserver-1"),
                        "title": .string("App Server task"),
                        "cwd": .string("/tmp/project"),
                    ]),
                ])
            ),
            "turn/start": CodexAppServerRPCResponse(id: "2", result: .object(["ok": .bool(true)])),
        ])
        let backend = CodexAgentBackend(
            workspaces: [AgentWorkspace(path: "/tmp/project")],
            configuration: CodexRuntimeConfiguration(
                mode: .appServer,
                executablePath: "codex",
                model: "gpt-test",
                reasoningEffort: "high",
                fullAuto: false,
                skipGitRepoCheck: false,
                appServerEndpoint: "ws://127.0.0.1:1455"
            ),
            runner: FailingCodexRuntimeRunner(),
            appServerTransportFactory: { _, _ in transport }
        )

        let session = try await backend.startSession(AgentStartSessionRequest(
            cwd: "/tmp/project",
            prompt: "Build through app-server"
        ))

        XCTAssertEqual(session.id, "thread-appserver-1")
        XCTAssertEqual(session.ingress, "codex-app-server")
        XCTAssertEqual(session.phase, .processing)
        let requests = await transport.requests()
        XCTAssertEqual(requests.map(\.method), ["thread/start", "turn/start"])
        XCTAssertEqual(requests[0].params?.objectValue?["model"]?.stringValue, "gpt-test")
        XCTAssertEqual(requests[1].params?.objectValue?["effort"]?.stringValue, "high")
        XCTAssertEqual(requests[1].params?.objectValue?["sandboxPolicy"]?.objectValue?["type"]?.stringValue, "workspaceWrite")
        XCTAssertEqual(requests[1].params?.objectValue?["input"]?.arrayValue?.first?.objectValue?["text"]?.stringValue, "Build through app-server")
    }

    func testAppServerModeNormalizesHTTPEndpointBeforeCreatingTransport() async throws {
        let transport = RecordingAppServerTransport(responses: [
            "thread/list": CodexAppServerRPCResponse(id: "1", result: .object(["threads": .array([])])),
        ])
        let capturedEndpoint = CapturedEndpoint()
        let backend = CodexAgentBackend(
            workspaces: [],
            configuration: CodexRuntimeConfiguration(
                mode: .appServer,
                executablePath: "codex",
                model: "gpt-test",
                reasoningEffort: "high",
                fullAuto: false,
                skipGitRepoCheck: false,
                appServerEndpoint: "http://127.0.0.1:1455"
            ),
            runner: FailingCodexRuntimeRunner(),
            appServerTransportFactory: { endpoint, _ in
                capturedEndpoint.set(endpoint)
                return transport
            }
        )

        _ = try await backend.listSessions()

        XCTAssertEqual(capturedEndpoint.value()?.absoluteString, "ws://127.0.0.1:1455")
    }

    func testAppServerModePassesTokenToTransportFactory() async throws {
        let transport = RecordingAppServerTransport(responses: [
            "thread/list": CodexAppServerRPCResponse(id: "1", result: .object(["threads": .array([])])),
        ])
        let capturedAuthentication = CapturedAuthentication()
        let backend = CodexAgentBackend(
            workspaces: [],
            configuration: CodexRuntimeConfiguration(
                mode: .appServer,
                executablePath: "codex",
                model: "gpt-test",
                reasoningEffort: "high",
                fullAuto: false,
                skipGitRepoCheck: false,
                appServerEndpoint: "ws://127.0.0.1:1455",
                appServerAuthToken: "secret-token"
            ),
            runner: FailingCodexRuntimeRunner(),
            appServerTransportFactory: { _, authentication in
                capturedAuthentication.set(authentication)
                return transport
            }
        )

        _ = try await backend.listSessions()

        XCTAssertEqual(capturedAuthentication.value()?.authorizationHeaderValue, "Bearer secret-token")
    }

    func testAppServerModeIngestsStreamingCompletionNotification() async throws {
        let transport = RecordingAppServerTransport(responses: [
            "thread/start": CodexAppServerRPCResponse(
                id: "1",
                result: .object([
                    "thread": .object([
                        "id": .string("thread-appserver-2"),
                        "title": .string("Streaming task"),
                        "cwd": .string("/tmp/project"),
                    ]),
                ])
            ),
            "turn/start": CodexAppServerRPCResponse(id: "2", result: .object(["ok": .bool(true)])),
        ])
        let backend = CodexAgentBackend(
            workspaces: [AgentWorkspace(path: "/tmp/project")],
            configuration: CodexRuntimeConfiguration(
                mode: .appServer,
                executablePath: "codex",
                model: "gpt-test",
                reasoningEffort: "high",
                fullAuto: false,
                skipGitRepoCheck: false,
                appServerEndpoint: "ws://127.0.0.1:1455"
            ),
            runner: FailingCodexRuntimeRunner(),
            appServerTransportFactory: { _, _ in transport }
        )

        let session = try await backend.startSession(AgentStartSessionRequest(
            cwd: "/tmp/project",
            prompt: "Watch completion"
        ))

        await transport.emit(CodexAppServerRPCNotification(
            method: "turn/completed",
            params: .object([
                "threadId": .string(session.id),
                "text": .string("Completed from event stream"),
            ])
        ))

        let completed = try await waitForSession(id: session.id, in: backend) { session in
            session.hasCompletedAssistantReply
        }
        XCTAssertEqual(completed.phase, .waitingForInput)
        XCTAssertEqual(completed.lastMessage, "Completed from event stream")
    }

    func testAppServerModeMergesIndexedCodexDesktopSessions() async throws {
        let sessionID = "019e1e2d-db65-7662-bd12-cfedac1481cc"
        let rootURL = try makeCodexSessionRoot(
            sessionID: sessionID,
            body: """
            {"timestamp":"2026-05-12T21:58:00.000Z","type":"session_meta","payload":{"id":"\(sessionID)","timestamp":"2026-05-12T21:58:00.000Z","cwd":"/tmp/project","originator":"Codex Desktop"}}
            {"timestamp":"2026-05-12T21:58:01.000Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"你好"}]}}
            {"timestamp":"2026-05-12T21:58:02.000Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"你好，我在。"}]}}
            {"timestamp":"2026-05-12T21:58:03.000Z","type":"event_msg","payload":{"type":"task_complete","last_agent_message":"你好，我在。"}}
            """
        )
        let transport = RecordingAppServerTransport(responses: [
            "thread/list": CodexAppServerRPCResponse(id: "1", result: .object(["threads": .array([])])),
        ])
        let backend = CodexAgentBackend(
            workspaces: [],
            configuration: CodexRuntimeConfiguration(
                mode: .appServer,
                executablePath: "codex",
                model: "gpt-test",
                reasoningEffort: "high",
                fullAuto: false,
                skipGitRepoCheck: false,
                appServerEndpoint: "ws://127.0.0.1:1455"
            ),
            runner: FailingCodexRuntimeRunner(),
            appServerTransportFactory: { _, _ in transport },
            codexSessionIndex: CodexSessionIndex(rootURL: rootURL)
        )

        let sessions = try await backend.listSessions()
        let indexedSession = try XCTUnwrap(sessions.first { $0.id == sessionID })

        XCTAssertEqual(indexedSession.ingress, "codex-runtime")
        XCTAssertEqual(indexedSession.lastMessage, "你好，我在。")
        XCTAssertTrue(indexedSession.hasCompletedAssistantReply)
    }

    func testAppServerModeFallsBackToIndexedSessionsWhenThreadListTimesOut() async throws {
        let sessionID = "019e1e2d-db65-7662-bd12-cfedac1481cc"
        let rootURL = try makeCodexSessionRoot(
            sessionID: sessionID,
            body: """
            {"timestamp":"2026-05-12T21:58:00.000Z","type":"session_meta","payload":{"id":"\(sessionID)","timestamp":"2026-05-12T21:58:00.000Z","cwd":"/tmp/project","originator":"Codex Desktop"}}
            {"timestamp":"2026-05-12T21:58:01.000Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"连接测试"}]}}
            {"timestamp":"2026-05-12T21:58:02.000Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"本地索引可用。"}]}}
            {"timestamp":"2026-05-12T21:58:03.000Z","type":"event_msg","payload":{"type":"task_complete","last_agent_message":"本地索引可用。"}}
            """
        )
        let transport = RecordingAppServerTransport(
            responses: [
                "thread/list": CodexAppServerRPCResponse(id: "1", result: .object(["threads": .array([])])),
            ],
            responseDelay: 500_000_000
        )
        let backend = CodexAgentBackend(
            workspaces: [],
            configuration: CodexRuntimeConfiguration(
                mode: .appServer,
                executablePath: "codex",
                model: "gpt-test",
                reasoningEffort: "high",
                fullAuto: false,
                skipGitRepoCheck: false,
                appServerEndpoint: "ws://127.0.0.1:1455"
            ),
            runner: FailingCodexRuntimeRunner(),
            appServerTransportFactory: { _, _ in transport },
            codexSessionIndex: CodexSessionIndex(rootURL: rootURL),
            appServerListTimeout: 0.02
        )

        let sessions = try await backend.listSessions()

        let indexedSession = try XCTUnwrap(sessions.first { $0.id == sessionID })
        XCTAssertEqual(indexedSession.lastMessage, "本地索引可用。")
        XCTAssertTrue(indexedSession.hasCompletedAssistantReply)

        _ = try await backend.listSessions()
        let requests = await transport.requests()
        XCTAssertEqual(requests.filter { $0.method == "thread/list" }.count, 1)
    }

    func testAppServerModeHidesSessionsArchivedByLocalCodexState() async throws {
        let activeID = "019e1e2d-db65-7662-bd12-cfedac1481cc"
        let archivedID = "019df90c-18e0-7c31-9e34-c2d8de10ab86"
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlKitTests-\(UUID().uuidString)", isDirectory: true)
        let activeRootURL = rootURL.appendingPathComponent("sessions", isDirectory: true)
        let archivedRootURL = rootURL.appendingPathComponent("archived_sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: activeRootURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: archivedRootURL, withIntermediateDirectories: true)
        try makeSessionJSONL(sessionID: archivedID, title: "Archived task")
            .write(to: archivedRootURL.appendingPathComponent("rollout-\(archivedID).jsonl"), atomically: true, encoding: .utf8)
        let transport = RecordingAppServerTransport(responses: [
            "thread/list": CodexAppServerRPCResponse(
                id: "1",
                result: .object([
                    "threads": .array([
                        .object([
                            "id": .string(activeID),
                            "title": .string("Active task"),
                            "cwd": .string("/tmp/project"),
                            "updatedAt": .number(1_778_623_228),
                            "status": .object(["type": .string("idle")]),
                        ]),
                        .object([
                            "id": .string(archivedID),
                            "title": .string("Archived task"),
                            "cwd": .string("/tmp/project"),
                            "updatedAt": .number(1_778_623_229),
                            "status": .object(["type": .string("idle")]),
                        ]),
                    ]),
                ])
            ),
        ])
        let backend = CodexAgentBackend(
            workspaces: [],
            configuration: CodexRuntimeConfiguration(
                mode: .appServer,
                executablePath: "codex",
                model: "gpt-test",
                reasoningEffort: "high",
                fullAuto: false,
                skipGitRepoCheck: false,
                appServerEndpoint: "ws://127.0.0.1:1455"
            ),
            runner: FailingCodexRuntimeRunner(),
            appServerTransportFactory: { _, _ in transport },
            codexSessionIndex: CodexSessionIndex(rootURL: activeRootURL, archivedRootURL: archivedRootURL)
        )

        let sessions = try await backend.listSessions()
        let archivedSessionIDs = await backend.archivedSessionIDs()

        XCTAssertEqual(sessions.map(\.id), [activeID])
        XCTAssertEqual(archivedSessionIDs, Set([archivedID]))
    }

    func testAppServerModeHidesSessionsArchivedByDesktopStateDatabase() async throws {
        let activeID = "019e1e2d-db65-7662-bd12-cfedac1481cc"
        let archivedID = "019df90c-18e0-7c31-9e34-c2d8de10ab86"
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlKitTests-\(UUID().uuidString)", isDirectory: true)
        let activeRootURL = rootURL.appendingPathComponent("sessions", isDirectory: true)
        let stateDatabaseURL = rootURL.appendingPathComponent("state_5.sqlite", isDirectory: false)
        try FileManager.default.createDirectory(at: activeRootURL, withIntermediateDirectories: true)
        try writeStateDatabase(
            [
                (id: activeID, cwd: "/tmp/project", archived: false),
                (id: archivedID, cwd: "/tmp/project", archived: true),
            ],
            to: stateDatabaseURL
        )
        let transport = RecordingAppServerTransport(responses: [
            "thread/list": CodexAppServerRPCResponse(
                id: "1",
                result: .object([
                    "threads": .array([
                        .object([
                            "id": .string(activeID),
                            "title": .string("Active task"),
                            "cwd": .string("/tmp/project"),
                            "updatedAt": .number(1_778_623_228),
                            "status": .object(["type": .string("idle")]),
                        ]),
                        .object([
                            "id": .string(archivedID),
                            "title": .string("Archived task"),
                            "cwd": .string("/tmp/project"),
                            "updatedAt": .number(1_778_623_229),
                            "status": .object(["type": .string("idle")]),
                        ]),
                    ]),
                ])
            ),
        ])
        let backend = CodexAgentBackend(
            workspaces: [],
            configuration: CodexRuntimeConfiguration(
                mode: .appServer,
                executablePath: "codex",
                model: "gpt-test",
                reasoningEffort: "high",
                fullAuto: false,
                skipGitRepoCheck: false,
                appServerEndpoint: "ws://127.0.0.1:1455"
            ),
            runner: FailingCodexRuntimeRunner(),
            appServerTransportFactory: { _, _ in transport },
            codexSessionIndex: CodexSessionIndex(rootURL: activeRootURL, stateDatabaseURL: stateDatabaseURL)
        )

        let sessions = try await backend.listSessions()
        let archivedSessionIDs = await backend.archivedSessionIDs()

        XCTAssertEqual(sessions.map(\.id), [activeID])
        XCTAssertEqual(archivedSessionIDs, Set([archivedID]))
    }


    func testListWorkspacesHidesArchivedOnlyCodexProjects() async throws {
        let activeID = "019e1e2d-db65-7662-bd12-cfedac1481cc"
        let archivedID = "019df90c-18e0-7c31-9e34-c2d8de10ab86"
        let activePath = "/tmp/active-project"
        let archivedPath = "/tmp/archived-project"
        let emptyPath = "/tmp/empty-project"
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlKitTests-\(UUID().uuidString)", isDirectory: true)
        let activeRootURL = rootURL.appendingPathComponent("sessions", isDirectory: true)
        let archivedRootURL = rootURL.appendingPathComponent("archived_sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: activeRootURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: archivedRootURL, withIntermediateDirectories: true)
        try makeSessionJSONL(sessionID: activeID, title: "Active task", cwd: activePath)
            .write(to: activeRootURL.appendingPathComponent("rollout-\(activeID).jsonl"), atomically: true, encoding: .utf8)
        try makeSessionJSONL(sessionID: archivedID, title: "Archived task", cwd: archivedPath)
            .write(to: archivedRootURL.appendingPathComponent("rollout-\(archivedID).jsonl"), atomically: true, encoding: .utf8)
        let backend = CodexAgentBackend(
            workspaces: [
                AgentWorkspace(path: archivedPath),
                AgentWorkspace(path: activePath),
                AgentWorkspace(path: emptyPath),
            ],
            configuration: CodexRuntimeConfiguration(
                mode: .exec,
                executablePath: "codex",
                model: "gpt-test",
                reasoningEffort: "high",
                fullAuto: false,
                skipGitRepoCheck: false
            ),
            runner: FailingCodexRuntimeRunner(),
            codexSessionIndex: CodexSessionIndex(rootURL: activeRootURL, archivedRootURL: archivedRootURL)
        )

        _ = try await backend.listSessions()
        let workspaces = try await backend.listWorkspaces()

        XCTAssertEqual(Set(workspaces.map(\.path)), Set([activePath, emptyPath]))
    }

    func testAppServerModeHidesSessionsMissingFromDesktopIndex() async throws {
        let indexedID = "019e1e2d-db65-7662-bd12-cfedac1481cc"
        let unindexedID = "019dfb75-b9de-71a1-ac99-239fe43d9026"
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlKitTests-\(UUID().uuidString)", isDirectory: true)
        let activeRootURL = rootURL.appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: activeRootURL, withIntermediateDirectories: true)
        try """
        {"id":"\(indexedID)","thread_name":"Desktop session","updated_at":"2026-05-12T21:53:21.662654Z"}
        """.write(
            to: rootURL.appendingPathComponent("session_index.jsonl"),
            atomically: true,
            encoding: .utf8
        )
        let transport = RecordingAppServerTransport(responses: [
            "thread/list": CodexAppServerRPCResponse(
                id: "1",
                result: .object([
                    "threads": .array([
                        .object([
                            "id": .string(indexedID),
                            "title": .string("Desktop session"),
                            "cwd": .string("/tmp/project"),
                            "updatedAt": .number(1_778_623_228),
                            "status": .object(["type": .string("idle")]),
                        ]),
                        .object([
                            "id": .string(unindexedID),
                            "title": .string("CLI child session"),
                            "cwd": .string("/tmp/project"),
                            "updatedAt": .number(1_778_623_229),
                            "status": .object(["type": .string("idle")]),
                        ]),
                    ]),
                ])
            ),
        ])
        let backend = CodexAgentBackend(
            workspaces: [],
            configuration: CodexRuntimeConfiguration(
                mode: .appServer,
                executablePath: "codex",
                model: "gpt-test",
                reasoningEffort: "high",
                fullAuto: false,
                skipGitRepoCheck: false,
                appServerEndpoint: "ws://127.0.0.1:1455"
            ),
            runner: FailingCodexRuntimeRunner(),
            appServerTransportFactory: { _, _ in transport },
            codexSessionIndex: CodexSessionIndex(rootURL: activeRootURL)
        )

        let sessions = try await backend.listSessions()
        let hiddenSession = try await backend.session(id: unindexedID)

        XCTAssertEqual(sessions.map(\.id), [indexedID])
        XCTAssertNil(hiddenSession)
    }

    func testAppServerModeHidesSessionsFromDeletedProjects() async throws {
        let visibleID = "019e1e2d-db65-7662-bd12-cfedac1481cc"
        let deletedProjectID = "019e08eb-1f96-7480-905a-acff880435ef"
        let visiblePath = "/tmp/visible-project"
        let deletedPath = "/tmp/deleted-project"
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlKitTests-\(UUID().uuidString)", isDirectory: true)
        let activeRootURL = rootURL.appendingPathComponent("sessions", isDirectory: true)
        let globalStateURL = rootURL.appendingPathComponent(".codex-global-state.json", isDirectory: false)
        try FileManager.default.createDirectory(at: activeRootURL, withIntermediateDirectories: true)
        try """
        {"id":"\(visibleID)","thread_name":"Visible project session","updated_at":"2026-05-12T21:53:21.662654Z"}
        {"id":"\(deletedProjectID)","thread_name":"Deleted project session","updated_at":"2026-05-12T21:54:21.662654Z"}
        """.write(
            to: rootURL.appendingPathComponent("session_index.jsonl"),
            atomically: true,
            encoding: .utf8
        )
        try """
        {"electron-saved-workspace-roots":["\(visiblePath)"],"project-order":["\(visiblePath)"]}
        """.write(to: globalStateURL, atomically: true, encoding: .utf8)
        let transport = RecordingAppServerTransport(responses: [
            "thread/list": CodexAppServerRPCResponse(
                id: "1",
                result: .object([
                    "threads": .array([
                        .object([
                            "id": .string(visibleID),
                            "title": .string("Visible project session"),
                            "cwd": .string(visiblePath),
                            "updatedAt": .number(1_778_623_228),
                            "status": .object(["type": .string("idle")]),
                        ]),
                        .object([
                            "id": .string(deletedProjectID),
                            "title": .string("Deleted project session"),
                            "cwd": .string(deletedPath),
                            "updatedAt": .number(1_778_623_229),
                            "status": .object(["type": .string("idle")]),
                        ]),
                    ]),
                ])
            ),
        ])
        let backend = CodexAgentBackend(
            workspaces: [],
            configuration: CodexRuntimeConfiguration(
                mode: .appServer,
                executablePath: "codex",
                model: "gpt-test",
                reasoningEffort: "high",
                fullAuto: false,
                skipGitRepoCheck: false,
                appServerEndpoint: "ws://127.0.0.1:1455"
            ),
            runner: FailingCodexRuntimeRunner(),
            appServerTransportFactory: { _, _ in transport },
            codexSessionIndex: CodexSessionIndex(rootURL: activeRootURL, globalStateURL: globalStateURL)
        )

        let sessions = try await backend.listSessions()
        let hiddenSession = try await backend.session(id: deletedProjectID)

        XCTAssertEqual(sessions.map(\.id), [visibleID])
        XCTAssertNil(hiddenSession)
    }

    func testAppServerModeUsesIndexedCompletionWhenAppServerSnapshotIsIncomplete() async throws {
        let sessionID = "019e1e2d-db65-7662-bd12-cfedac1481cc"
        let rootURL = try makeCodexSessionRoot(
            sessionID: sessionID,
            body: """
            {"timestamp":"2026-05-12T21:58:00.000Z","type":"session_meta","payload":{"id":"\(sessionID)","timestamp":"2026-05-12T21:58:00.000Z","cwd":"/tmp/project","originator":"Codex Desktop"}}
            {"timestamp":"2026-05-12T21:58:01.000Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"这是测试消息"}]}}
            {"timestamp":"2026-05-12T21:58:02.000Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"收到测试消息，一切正常。"}]}}
            {"timestamp":"2026-05-12T21:58:03.000Z","type":"event_msg","payload":{"type":"task_complete","last_agent_message":"收到测试消息，一切正常。"}}
            """
        )
        let transport = RecordingAppServerTransport(responses: [
            "thread/list": CodexAppServerRPCResponse(
                id: "1",
                result: .object([
                    "threads": .array([
                        .object([
                            "id": .string(sessionID),
                            "title": .string("发送测试消息"),
                            "cwd": .string("/tmp/project"),
                            "preview": .string("这是测试消息"),
                            "updatedAt": .number(1_778_623_228),
                            "status": .object(["type": .string("idle")]),
                        ]),
                    ]),
                ])
            ),
        ])
        let backend = CodexAgentBackend(
            workspaces: [],
            configuration: CodexRuntimeConfiguration(
                mode: .appServer,
                executablePath: "codex",
                model: "gpt-test",
                reasoningEffort: "high",
                fullAuto: false,
                skipGitRepoCheck: false,
                appServerEndpoint: "ws://127.0.0.1:1455"
            ),
            runner: FailingCodexRuntimeRunner(),
            appServerTransportFactory: { _, _ in transport },
            codexSessionIndex: CodexSessionIndex(rootURL: rootURL)
        )

        let sessions = try await backend.listSessions()
        let session = try XCTUnwrap(sessions.first { $0.id == sessionID })

        XCTAssertEqual(session.ingress, "codex-runtime")
        XCTAssertTrue(session.hasCompletedAssistantReply)
        XCTAssertEqual(session.lastMessage, "收到测试消息，一切正常。")
    }

    func testAppServerModeFallsBackToIndexedCodexDesktopSessionLookup() async throws {
        let sessionID = "019e1e2d-db65-7662-bd12-cfedac1481cc"
        let rootURL = try makeCodexSessionRoot(
            sessionID: sessionID,
            body: """
            {"timestamp":"2026-05-12T21:58:00.000Z","type":"session_meta","payload":{"id":"\(sessionID)","timestamp":"2026-05-12T21:58:00.000Z","cwd":"/tmp/project","originator":"Codex Desktop"}}
            {"timestamp":"2026-05-12T21:58:01.000Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"你好"}]}}
            {"timestamp":"2026-05-12T21:58:02.000Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"你好，我在。"}]}}
            """
        )
        let transport = RecordingAppServerTransport(responses: [
            "thread/read": CodexAppServerRPCResponse(
                id: "1",
                error: CodexAppServerRPCError(code: -32004, message: "not found")
            ),
        ])
        let backend = CodexAgentBackend(
            workspaces: [],
            configuration: CodexRuntimeConfiguration(
                mode: .appServer,
                executablePath: "codex",
                model: "gpt-test",
                reasoningEffort: "high",
                fullAuto: false,
                skipGitRepoCheck: false,
                appServerEndpoint: "ws://127.0.0.1:1455"
            ),
            runner: FailingCodexRuntimeRunner(),
            appServerTransportFactory: { _, _ in transport },
            codexSessionIndex: CodexSessionIndex(rootURL: rootURL)
        )

        let session = try await backend.session(id: sessionID)

        XCTAssertEqual(session?.id, sessionID)
        XCTAssertEqual(session?.ingress, "codex-runtime")
        XCTAssertEqual(session?.lastMessage, "你好，我在。")
    }

    func testAppServerConversationFallsBackToIndexedSessionWhenThreadReadFails() async throws {
        let sessionID = "019e1e45-0957-7192-ae7f-ff7da99d8d72"
        let rootURL = try makeCodexSessionRoot(
            sessionID: sessionID,
            body: """
            {"timestamp":"2026-05-12T23:20:00.000Z","type":"session_meta","payload":{"id":"\(sessionID)","timestamp":"2026-05-12T23:20:00.000Z","cwd":"/tmp/project","originator":"Codex Desktop"}}
            {"timestamp":"2026-05-12T23:20:01.000Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"添加新功能。"}]}}
            {"timestamp":"2026-05-12T23:20:02.000Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"已安装并启动到物理设备成功。"}]}}
            """
        )
        let transport = RecordingAppServerTransport(responses: [
            "thread/list": CodexAppServerRPCResponse(
                id: "1",
                result: .object([
                    "threads": .array([
                        .object([
                            "id": .string(sessionID),
                            "title": .string("添加新功能。"),
                            "cwd": .string("/tmp/project"),
                            "updatedAt": .number(1_778_623_228),
                            "status": .object(["type": .string("idle")]),
                        ]),
                    ]),
                ])
            ),
            "thread/read": CodexAppServerRPCResponse(
                id: "2",
                error: CodexAppServerRPCError(
                    code: -32004,
                    message: "thread not found: \(sessionID)"
                )
            ),
        ])
        let backend = CodexAgentBackend(
            workspaces: [],
            configuration: CodexRuntimeConfiguration(
                mode: .appServer,
                executablePath: "codex",
                model: "gpt-test",
                reasoningEffort: "high",
                fullAuto: false,
                skipGitRepoCheck: false,
                appServerEndpoint: "ws://127.0.0.1:1455"
            ),
            runner: FailingCodexRuntimeRunner(),
            appServerTransportFactory: { _, _ in transport },
            codexSessionIndex: CodexSessionIndex(rootURL: rootURL)
        )

        _ = try await backend.listSessions()
        let response = try await backend.conversation(sessionID: sessionID, before: nil, limit: 12)

        XCTAssertEqual(response.conversation.map(\.text), [
            "添加新功能。",
            "已安装并启动到物理设备成功。",
        ])
    }

    func testAppControlledSessionIsNotOverwrittenByRuntimeIndexAfterFailure() async throws {
        let sessionID = "019dfb5b-2cc6-7832-9c7b-ce3ab3d0d48a"
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlKitTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let fileURL = rootURL.appendingPathComponent("rollout-\(sessionID).jsonl")
        let indexedSession = """
        {"timestamp":"2026-05-06T03:35:49.713Z","type":"session_meta","payload":{"id":"\(sessionID)","timestamp":"2026-05-06T03:35:49.713Z","cwd":"/tmp","originator":"Codex Desktop"}}
        {"timestamp":"2026-05-06T03:36:04.820Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Original prompt"}]}}
        {"timestamp":"2026-05-06T03:36:07.106Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Old reply"}]}}
        {"timestamp":"2026-05-06T03:36:07.282Z","type":"event_msg","payload":{"type":"task_complete","last_agent_message":"Old reply"}}
        """
        try indexedSession.write(to: fileURL, atomically: true, encoding: .utf8)

        let backend = CodexAgentBackend(
            workspaces: [],
            configuration: CodexRuntimeConfiguration(
                mode: .exec,
                executablePath: "codex",
                model: "gpt-test",
                reasoningEffort: "high",
                fullAuto: false,
                skipGitRepoCheck: false
            ),
            runner: FailingCodexRuntimeRunner(),
            codexSessionIndex: CodexSessionIndex(rootURL: rootURL)
        )

        let imported = try await backend.session(id: sessionID)
        XCTAssertEqual(imported?.lastMessage, "Old reply")

        _ = try await backend.sendMessage(
            sessionID: sessionID,
            request: AgentSessionMessageRequest(text: "生成一个随机数")
        )

        let failed = try await waitForSession(id: sessionID, in: backend) { session in
            session.failureMessage != nil
        }

        XCTAssertEqual(failed.failureMessage, "runtime failed for test")
        XCTAssertEqual(failed.lastMessage, "runtime failed for test")
        XCTAssertFalse(failed.hasCompletedAssistantReply)
    }

    func testExecModeIngestsRuntimeStreamEventsBeforeProcessCompletes() async throws {
        let backend = CodexAgentBackend(
            workspaces: [AgentWorkspace(path: "/tmp/project")],
            configuration: CodexRuntimeConfiguration(
                mode: .exec,
                executablePath: "codex",
                model: "gpt-test",
                reasoningEffort: "high",
                fullAuto: true,
                skipGitRepoCheck: true
            ),
            runner: StreamingCodexRuntimeRunner()
        )

        let session = try await backend.startSession(AgentStartSessionRequest(
            cwd: "/tmp/project",
            prompt: "Stream"
        ))

        let streamed = try await waitForSession(id: session.id, in: backend) { session in
            session.conversation.contains { $0.text == "Streaming update" }
        }
        XCTAssertEqual(streamed.lastMessage, "Streaming update")

        let completed = try await waitForSession(id: session.id, in: backend) { session in
            session.lastMessage == "Final answer"
        }
        XCTAssertTrue(completed.hasCompletedAssistantReply)
    }


    private func waitForSession(
        id: String,
        in backend: CodexAgentBackend,
        matching predicate: @escaping (AgentSession) -> Bool
    ) async throws -> AgentSession {
        for _ in 0..<50 {
            if let session = try await backend.session(id: id), predicate(session) {
                return session
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("Timed out waiting for session update")
        throw TestRuntimeError.failure
    }

    private func makeCodexSessionRoot(sessionID: String, body: String) throws -> URL {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlKitTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let fileURL = rootURL.appendingPathComponent("rollout-\(sessionID).jsonl")
        try body.write(to: fileURL, atomically: true, encoding: .utf8)
        return rootURL
    }

    private func makeSessionJSONL(sessionID: String, title: String, cwd: String = "/tmp/project") -> String {
        """
        {"timestamp":"2026-05-12T21:58:00.000Z","type":"session_meta","payload":{"id":"\(sessionID)","timestamp":"2026-05-12T21:58:00.000Z","cwd":"\(cwd)","originator":"Codex Desktop"}}
        {"timestamp":"2026-05-12T21:58:01.000Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"\(title)"}]}}
        """
    }

    private func writeStateDatabase(
        _ records: [(id: String, cwd: String, archived: Bool)],
        to url: URL
    ) throws {
        var database: OpaquePointer?
        guard sqlite3_open(url.path, &database) == SQLITE_OK,
              let database else {
            throw sqliteError(database)
        }
        defer { sqlite3_close(database) }

        try executeSQLite(
            """
            CREATE TABLE threads (
                id TEXT PRIMARY KEY,
                cwd TEXT NOT NULL,
                archived INTEGER NOT NULL DEFAULT 0
            )
            """,
            database: database
        )

        for record in records {
            try executeSQLite(
                """
                INSERT INTO threads (id, cwd, archived)
                VALUES (\(sqlString(record.id)), \(sqlString(record.cwd)), \(record.archived ? 1 : 0))
                """,
                database: database
            )
        }
    }

    private func executeSQLite(_ sql: String, database: OpaquePointer) throws {
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else {
            throw sqliteError(database)
        }
    }

    private func sqlString(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "''"))'"
    }

    private func sqliteError(_ database: OpaquePointer?) -> NSError {
        let message = database.map { String(cString: sqlite3_errmsg($0)) } ?? "Unable to open SQLite database."
        return NSError(domain: "CodexAgentBackendTests.SQLite", code: 1, userInfo: [
            NSLocalizedDescriptionKey: message,
        ])
    }
}

private final class CapturedAuthentication: @unchecked Sendable {
    private let lock = NSLock()
    private var authentication: CodexAppServerAuthentication?

    func set(_ authentication: CodexAppServerAuthentication) {
        lock.lock()
        self.authentication = authentication
        lock.unlock()
    }

    func value() -> CodexAppServerAuthentication? {
        lock.lock()
        defer { lock.unlock() }
        return authentication
    }
}

private final class CapturedEndpoint: @unchecked Sendable {
    private let lock = NSLock()
    private var endpoint: URL?

    func set(_ endpoint: URL) {
        lock.lock()
        self.endpoint = endpoint
        lock.unlock()
    }

    func value() -> URL? {
        lock.lock()
        defer { lock.unlock() }
        return endpoint
    }
}

private struct FailingCodexRuntimeRunner: CodexRuntimeRunning {
    func run(
        prompt: String,
        cwd: String,
        resumeThreadID: String?,
        attachments: [AgentInputAttachment],
        configuration: CodexRuntimeConfiguration,
        eventHandler: (@Sendable (CodexRuntimeStreamEvent) async -> Void)?
    ) async throws -> CodexRuntimeResult {
        throw TestRuntimeError.failure
    }
}

private struct StreamingCodexRuntimeRunner: CodexRuntimeRunning {
    func run(
        prompt: String,
        cwd: String,
        resumeThreadID: String?,
        attachments: [AgentInputAttachment],
        configuration: CodexRuntimeConfiguration,
        eventHandler: (@Sendable (CodexRuntimeStreamEvent) async -> Void)?
    ) async throws -> CodexRuntimeResult {
        await eventHandler?(.threadStarted("thread-streaming"))
        await eventHandler?(.agentMessage("Streaming update"))
        try await Task.sleep(nanoseconds: 20_000_000)
        return CodexRuntimeResult(
            threadID: "thread-streaming",
            finalMessage: "Final answer",
            rawOutput: "",
            standardError: ""
        )
    }
}

private actor RecordingAppServerTransport: CodexAppServerEventTransport {
    let notifications: AsyncStream<CodexAppServerRPCNotification>

    private var sentRequests: [CodexAppServerRPCRequest] = []
    private let responses: [String: CodexAppServerRPCResponse]
    private let responseDelay: UInt64
    private let notificationContinuation: AsyncStream<CodexAppServerRPCNotification>.Continuation

    init(responses: [String: CodexAppServerRPCResponse], responseDelay: UInt64 = 0) {
        var continuation: AsyncStream<CodexAppServerRPCNotification>.Continuation?
        self.notifications = AsyncStream { streamContinuation in
            continuation = streamContinuation
        }
        self.notificationContinuation = continuation!
        self.responses = responses
        self.responseDelay = responseDelay
    }

    func send(_ request: CodexAppServerRPCRequest) async throws -> CodexAppServerRPCResponse {
        sentRequests.append(request)
        if responseDelay > 0 {
            try await Task.sleep(nanoseconds: responseDelay)
        }
        guard let response = responses[request.method] else {
            return CodexAppServerRPCResponse(
                id: request.id,
                error: CodexAppServerRPCError(code: -32601, message: "No mock response")
            )
        }
        return response
    }

    func requests() -> [CodexAppServerRPCRequest] {
        sentRequests
    }

    func emit(_ notification: CodexAppServerRPCNotification) {
        notificationContinuation.yield(notification)
    }
}

private enum TestRuntimeError: LocalizedError {
    case failure

    var errorDescription: String? {
        "runtime failed for test"
    }
}

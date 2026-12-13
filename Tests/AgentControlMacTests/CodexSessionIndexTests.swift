@testable import AgentControlMacRuntime
import SQLite3
import XCTest

final class CodexSessionIndexTests: XCTestCase {
    func testLoadsCodexRuntimeSessionsFromJSONL() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlMacTests-\(UUID().uuidString)", isDirectory: true)
        let sessionsURL = rootURL
            .appendingPathComponent("2026", isDirectory: true)
            .appendingPathComponent("05", isDirectory: true)
            .appendingPathComponent("05", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsURL, withIntermediateDirectories: true)

        let fileURL = sessionsURL.appendingPathComponent("rollout-2026-05-05T12-12-43-019df920-b6bb-7ed2-a26c-6f1096c1e50d.jsonl")
        let jsonl = [
            """
            {"timestamp":"2026-05-05T17:12:48.774Z","type":"session_meta","payload":{"id":"019df920-b6bb-7ed2-a26c-6f1096c1e50d","timestamp":"2026-05-05T17:12:43.979Z","cwd":"/Users/example/Programming/AgentControlKit","source":"exec"}}
            """,
            """
            {"timestamp":"2026-05-05T17:12:48.776Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"<environment_context>ignored</environment_context>"},{"type":"input_text","text":"List current sessions"}]}}
            """,
            """
            {"timestamp":"2026-05-05T17:12:51.937Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Here are the sessions."}]}}
            """,
            """
            {"timestamp":"2026-05-05T17:12:52.032Z","type":"event_msg","payload":{"type":"task_complete","last_agent_message":"Here are the sessions."}}
            """,
        ].joined(separator: "\n")
        try jsonl.write(to: fileURL, atomically: true, encoding: .utf8)

        var index = CodexSessionIndex(rootURL: rootURL)
        let sessions = try index.loadSessions()

        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions[0].id, "019df920-b6bb-7ed2-a26c-6f1096c1e50d")
        XCTAssertEqual(sessions[0].cwd, "/Users/example/Programming/AgentControlKit")
        XCTAssertEqual(sessions[0].displayTitle, "List current sessions")
        XCTAssertEqual(sessions[0].lastMessage, "Here are the sessions.")
        XCTAssertEqual(sessions[0].conversation.map(\.kind), [.user, .assistant])
    }

    func testSummaryLoadSkipsToolItems() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlMacTests-\(UUID().uuidString)", isDirectory: true)
        let sessionsURL = rootURL
            .appendingPathComponent("2026", isDirectory: true)
            .appendingPathComponent("05", isDirectory: true)
            .appendingPathComponent("05", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsURL, withIntermediateDirectories: true)

        let fileURL = sessionsURL.appendingPathComponent("rollout-2026-05-05T12-12-43-019df920-b6bb-7ed2-a26c-6f1096c1e50d.jsonl")
        let largeOutput = String(repeating: "x", count: 200_000)
        let jsonl = [
            """
            {"timestamp":"2026-05-05T17:12:48.774Z","type":"session_meta","payload":{"id":"019df920-b6bb-7ed2-a26c-6f1096c1e50d","timestamp":"2026-05-05T17:12:43.979Z","cwd":"/Users/example/Programming/AgentControlKit","source":"exec"}}
            """,
            """
            {"timestamp":"2026-05-05T17:12:48.776Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Run review"}]}}
            """,
            """
            {"timestamp":"2026-05-05T17:12:49.000Z","type":"response_item","payload":{"type":"function_call","name":"shell","arguments":"swift test"}}
            """,
            """
            {"timestamp":"2026-05-05T17:12:50.000Z","type":"response_item","payload":{"type":"function_call_output","output":"\(largeOutput)"}}
            """,
            """
            {"timestamp":"2026-05-05T17:12:51.937Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Review complete."}]}}
            """,
        ].joined(separator: "\n")
        try jsonl.write(to: fileURL, atomically: true, encoding: .utf8)

        var index = CodexSessionIndex(rootURL: rootURL)
        let sessions = try index.loadSessions()

        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions[0].displayTitle, "Run review")
        XCTAssertEqual(sessions[0].lastMessage, "Review complete.")
        XCTAssertEqual(sessions[0].conversation.map(\.kind), [.user, .assistant])
        XCTAssertFalse(sessions[0].conversation.contains { $0.text == largeOutput })
    }

    func testIgnoresBootstrapOnlyUserMessages() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlMacTests-\(UUID().uuidString)", isDirectory: true)
        let sessionsURL = rootURL
            .appendingPathComponent("2026", isDirectory: true)
            .appendingPathComponent("05", isDirectory: true)
            .appendingPathComponent("05", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsURL, withIntermediateDirectories: true)

        let fileURL = sessionsURL.appendingPathComponent("rollout-2026-05-05T12-12-43-019df920-b6bb-7ed2-a26c-6f1096c1e50d.jsonl")
        let jsonl = [
            """
            {"timestamp":"2026-05-05T17:12:48.774Z","type":"session_meta","payload":{"id":"019df920-b6bb-7ed2-a26c-6f1096c1e50d","timestamp":"2026-05-05T17:12:43.979Z","cwd":"/Users/example/Programming/AgentControlKit","source":"exec"}}
            """,
            """
            {"timestamp":"2026-05-05T17:12:48.776Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"# AGENTS.md instructions for /Users/example/Programming/AgentControlKit\\n\\n<INSTRUCTIONS>Safety rules</INSTRUCTIONS>"},{"type":"input_text","text":"<environment_context>\\n  <cwd>/Users/example/Programming/AgentControlKit</cwd>\\n</environment_context>"}]}}
            """,
            """
            {"timestamp":"2026-05-05T17:13:12.000Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"会话要显示现在所有的可用会话"}]}}
            """,
            """
            {"timestamp":"2026-05-05T17:13:14.000Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"已显示所有会话。"}]}}
            """
        ].joined(separator: "\n")
        try jsonl.write(to: fileURL, atomically: true, encoding: .utf8)

        var index = CodexSessionIndex(rootURL: rootURL)
        let sessions = try index.loadSessions()

        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions[0].displayTitle, "会话要显示现在所有的可用会话")
        XCTAssertEqual(sessions[0].conversation.map(\.kind), [.user, .assistant])
        XCTAssertFalse(sessions[0].conversation.contains { $0.text.contains("<environment_context>") })
    }

    func testArchivedSessionsAreNotLoadedFromActiveIndex() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlMacTests-\(UUID().uuidString)", isDirectory: true)
        let activeURL = rootURL.appendingPathComponent("sessions", isDirectory: true)
        let archivedURL = rootURL.appendingPathComponent("archived_sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: activeURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: archivedURL, withIntermediateDirectories: true)

        let activeID = "019df920-b6bb-7ed2-a26c-6f1096c1e50d"
        let archivedID = "019df90c-18e0-7c31-9e34-c2d8de10ab86"
        try sessionJSONL(id: activeID, title: "Active session")
            .write(to: activeURL.appendingPathComponent("rollout-\(activeID).jsonl"), atomically: true, encoding: .utf8)
        try sessionJSONL(id: archivedID, title: "Archived session")
            .write(to: activeURL.appendingPathComponent("rollout-\(archivedID).jsonl"), atomically: true, encoding: .utf8)
        try sessionJSONL(id: archivedID, title: "Archived session")
            .write(to: archivedURL.appendingPathComponent("rollout-\(archivedID).jsonl"), atomically: true, encoding: .utf8)

        var index = CodexSessionIndex(rootURL: activeURL, archivedRootURL: archivedURL)
        let sessions = try index.loadSessions()

        XCTAssertEqual(sessions.map(\.id), [activeID])
        XCTAssertEqual(index.archivedSessionIDs(), Set([archivedID]))
    }

    func testStateDatabaseArchivedThreadsAreNotLoadedFromActiveIndex() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlMacTests-\(UUID().uuidString)", isDirectory: true)
        let activeURL = rootURL.appendingPathComponent("sessions", isDirectory: true)
        let stateDatabaseURL = rootURL.appendingPathComponent("state_5.sqlite", isDirectory: false)
        try FileManager.default.createDirectory(at: activeURL, withIntermediateDirectories: true)

        let activeID = "019e1e2d-db65-7662-bd12-cfedac1481cc"
        let archivedID = "019df90c-18e0-7c31-9e34-c2d8de10ab86"
        let activePath = "/tmp/active-project"
        let archivedPath = "/tmp/archived-project"
        try sessionJSONL(id: activeID, title: "Active session", cwd: activePath)
            .write(to: activeURL.appendingPathComponent("rollout-\(activeID).jsonl"), atomically: true, encoding: .utf8)
        try sessionJSONL(id: archivedID, title: "Archived session", cwd: archivedPath)
            .write(to: activeURL.appendingPathComponent("rollout-\(archivedID).jsonl"), atomically: true, encoding: .utf8)
        try writeStateDatabase(
            [
                (id: activeID, cwd: activePath, archived: false),
                (id: archivedID, cwd: archivedPath, archived: true),
            ],
            to: stateDatabaseURL
        )

        var index = CodexSessionIndex(rootURL: activeURL, stateDatabaseURL: stateDatabaseURL)
        let sessions = try index.loadSessions()

        XCTAssertEqual(sessions.map(\.id), [activeID])
        XCTAssertEqual(index.archivedSessionIDs(), Set([archivedID]))
        XCTAssertEqual(index.indexedSessionIDs(), Set([activeID]))
        XCTAssertEqual(index.archivedWorkspacePaths(), Set([archivedPath]))
    }

    func testSessionsMissingFromDesktopIndexAreNotLoaded() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlMacTests-\(UUID().uuidString)", isDirectory: true)
        let activeURL = rootURL.appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: activeURL, withIntermediateDirectories: true)

        let indexedID = "019e1e2d-db65-7662-bd12-cfedac1481cc"
        let unindexedID = "019dfb75-b9de-71a1-ac99-239fe43d9026"
        try sessionJSONL(id: indexedID, title: "Desktop session")
            .write(to: activeURL.appendingPathComponent("rollout-\(indexedID).jsonl"), atomically: true, encoding: .utf8)
        try sessionJSONL(id: unindexedID, title: "CLI child session")
            .write(to: activeURL.appendingPathComponent("rollout-\(unindexedID).jsonl"), atomically: true, encoding: .utf8)
        try """
        {"id":"\(indexedID)","thread_name":"Desktop session","updated_at":"2026-05-12T21:53:21.662654Z"}
        """.write(
            to: rootURL.appendingPathComponent("session_index.jsonl"),
            atomically: true,
            encoding: .utf8
        )

        var index = CodexSessionIndex(rootURL: activeURL)
        let sessions = try index.loadSessions()

        XCTAssertEqual(sessions.map(\.id), [indexedID])
        XCTAssertEqual(index.indexedSessionIDs(), Set([indexedID]))
    }

    func testDesktopIndexTakesPrecedenceOverStateDatabaseActiveRows() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlMacTests-\(UUID().uuidString)", isDirectory: true)
        let activeURL = rootURL.appendingPathComponent("sessions", isDirectory: true)
        let stateDatabaseURL = rootURL.appendingPathComponent("state_5.sqlite", isDirectory: false)
        try FileManager.default.createDirectory(at: activeURL, withIntermediateDirectories: true)

        let indexedID = "019e1e2d-db65-7662-bd12-cfedac1481cc"
        let staleStateID = "019dfb75-b9de-71a1-ac99-239fe43d9026"
        let indexedPath = "/tmp/indexed-project"
        let stalePath = "/tmp/stale-project"
        try sessionJSONL(id: indexedID, title: "Desktop session", cwd: indexedPath)
            .write(to: activeURL.appendingPathComponent("rollout-\(indexedID).jsonl"), atomically: true, encoding: .utf8)
        try sessionJSONL(id: staleStateID, title: "Stale state session", cwd: stalePath)
            .write(to: activeURL.appendingPathComponent("rollout-\(staleStateID).jsonl"), atomically: true, encoding: .utf8)
        try """
        {"id":"\(indexedID)","thread_name":"Desktop session","updated_at":"2026-05-12T21:53:21.662654Z"}
        """.write(
            to: rootURL.appendingPathComponent("session_index.jsonl"),
            atomically: true,
            encoding: .utf8
        )
        try writeStateDatabase(
            [
                (id: indexedID, cwd: indexedPath, archived: false),
                (id: staleStateID, cwd: stalePath, archived: false),
            ],
            to: stateDatabaseURL
        )

        var index = CodexSessionIndex(rootURL: activeURL, stateDatabaseURL: stateDatabaseURL)
        let sessions = try index.loadSessions()

        XCTAssertEqual(sessions.map(\.id), [indexedID])
        XCTAssertEqual(index.indexedSessionIDs(), Set([indexedID]))
        XCTAssertEqual(index.activeWorkspacePaths(), Set([normalizedPath(indexedPath)]))
    }

    func testDeletedProjectsAreNotLoadedFromDesktopIndex() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlMacTests-\(UUID().uuidString)", isDirectory: true)
        let activeURL = rootURL.appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: activeURL, withIntermediateDirectories: true)

        let visibleID = "019e1e2d-db65-7662-bd12-cfedac1481cc"
        let deletedProjectID = "019e08eb-1f96-7480-905a-acff880435ef"
        let visiblePath = "/tmp/visible-project"
        let deletedPath = "/tmp/deleted-project"
        try sessionJSONL(id: visibleID, title: "Visible project session", cwd: visiblePath)
            .write(to: activeURL.appendingPathComponent("rollout-\(visibleID).jsonl"), atomically: true, encoding: .utf8)
        try sessionJSONL(id: deletedProjectID, title: "Deleted project session", cwd: deletedPath)
            .write(to: activeURL.appendingPathComponent("rollout-\(deletedProjectID).jsonl"), atomically: true, encoding: .utf8)
        try """
        {"id":"\(visibleID)","thread_name":"Visible project session","updated_at":"2026-05-12T21:53:21.662654Z"}
        {"id":"\(deletedProjectID)","thread_name":"Deleted project session","updated_at":"2026-05-12T21:54:21.662654Z"}
        """.write(
            to: rootURL.appendingPathComponent("session_index.jsonl"),
            atomically: true,
            encoding: .utf8
        )
        let globalStateURL = rootURL.appendingPathComponent(".codex-global-state.json", isDirectory: false)
        try writeGlobalProjectState(paths: [visiblePath], to: globalStateURL)

        var index = CodexSessionIndex(rootURL: activeURL, globalStateURL: globalStateURL)
        let sessions = try index.loadSessions()

        XCTAssertEqual(sessions.map(\.id), [visibleID])
        XCTAssertEqual(index.visibleWorkspacePaths(), Set([normalizedPath(visiblePath)]))
    }

    func testDefaultIndexCanSeeLocalCodexDirectoryWhenPresent() throws {
        let rootURL = CodexSessionIndex.defaultSessionsURL()
        guard FileManager.default.fileExists(atPath: rootURL.path) else {
            throw XCTSkip("Local Codex session directory is not present.")
        }

        var index = CodexSessionIndex()
        let sessions = try index.loadSessions()
        XCTAssertFalse(sessions.isEmpty)
        XCTAssertFalse(sessions.contains { $0.displayTitle.hasPrefix("<environment_context>") })
    }

    private func sessionJSONL(id: String, title: String, cwd: String = "/tmp/project") -> String {
        [
            """
            {"timestamp":"2026-05-05T17:12:48.774Z","type":"session_meta","payload":{"id":"\(id)","timestamp":"2026-05-05T17:12:43.979Z","cwd":"\(cwd)","source":"exec"}}
            """,
            """
            {"timestamp":"2026-05-05T17:12:48.776Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"\(title)"}]}}
            """,
            """
            {"timestamp":"2026-05-05T17:12:51.937Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Done."}]}}
            """,
        ].joined(separator: "\n")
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

    private func writeGlobalProjectState(paths: [String], to url: URL) throws {
        let quotedPaths = paths.map { "\"\($0)\"" }.joined(separator: ",")
        try """
        {
          "electron-saved-workspace-roots": [\(quotedPaths)],
          "project-order": [\(quotedPaths)]
        }
        """.write(to: url, atomically: true, encoding: .utf8)
    }

    private func normalizedPath(_ path: String) -> String {
        URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.path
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
        return NSError(domain: "CodexSessionIndexTests.SQLite", code: 1, userInfo: [
            NSLocalizedDescriptionKey: message,
        ])
    }
}

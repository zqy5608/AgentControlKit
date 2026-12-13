@testable import AgentControlMacRuntime
import SQLite3
import XCTest

final class CodexConversationBackupServiceTests: XCTestCase {
    func testBacksUpSingleCodexSessionWithMarkdownManifestAndRawJSONL() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodexConversationBackupServiceTests-\(UUID().uuidString)", isDirectory: true)
        let sessionsURL = rootURL.appendingPathComponent("sessions", isDirectory: true)
        let destinationURL = rootURL.appendingPathComponent("backups", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsURL, withIntermediateDirectories: true)

        let sessionID = "019df920-b6bb-7ed2-a26c-6f1096c1e50d"
        let fileURL = sessionsURL.appendingPathComponent("rollout-\(sessionID).jsonl", isDirectory: false)
        try sessionJSONL(id: sessionID, title: "Back this up", cwd: "/tmp/project-a")
            .write(to: fileURL, atomically: true, encoding: .utf8)

        let service = CodexConversationBackupService(
            index: CodexSessionIndex(rootURL: sessionsURL),
            now: { Date(timeIntervalSince1970: 1_768_000_000) }
        )
        let result = try service.backup(
            scope: .session(id: sessionID),
            destinationURL: destinationURL,
            includeRawJSONL: true
        )

        XCTAssertEqual(result.sessionCount, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.manifestPath))
        let manifest = try String(contentsOfFile: result.manifestPath)
        XCTAssertTrue(manifest.contains(#""sessionCount" : 1"#))
        XCTAssertTrue(manifest.contains(#""rawJSONLPath""#))
        XCTAssertTrue(manifest.contains(#""rawJSONLSHA256""#))
        XCTAssertTrue(manifest.contains(#""rawJSONLCompression" : "zlib""#))

        let backupRootURL = URL(fileURLWithPath: result.destinationPath, isDirectory: true)
        let markdownURL = try firstFile(named: "conversation.md", under: backupRootURL)
        let markdown = try String(contentsOf: markdownURL)
        XCTAssertTrue(markdown.contains("# Back this up"))
        XCTAssertTrue(markdown.contains("Assistant reply"))

        let stats = try service.storageStats(destinationURL: destinationURL)
        XCTAssertEqual(stats.snapshotCount, 1)
        XCTAssertEqual(stats.rawBlobCount, 1)
        XCTAssertEqual(result.rawBlobsWritten, 1)
        XCTAssertEqual(result.rawBlobsReused, 0)
    }

    func testUnchangedRawJSONLIsStoredOnceAcrossSnapshots() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodexConversationBackupServiceTests-\(UUID().uuidString)", isDirectory: true)
        let sessionsURL = rootURL.appendingPathComponent("sessions", isDirectory: true)
        let destinationURL = rootURL.appendingPathComponent("backups", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsURL, withIntermediateDirectories: true)

        let sessionID = "019df920-b6bb-7ed2-a26c-6f1096c1e50d"
        let fileURL = sessionsURL.appendingPathComponent("rollout-\(sessionID).jsonl", isDirectory: false)
        try sessionJSONL(id: sessionID, title: "Deduplicate this", cwd: "/tmp/project-a")
            .write(to: fileURL, atomically: true, encoding: .utf8)

        var currentDate = Date(timeIntervalSince1970: 1_768_000_000)
        let service = CodexConversationBackupService(
            index: CodexSessionIndex(rootURL: sessionsURL),
            now: { currentDate }
        )
        let first = try service.backup(
            scope: .session(id: sessionID),
            destinationURL: destinationURL,
            includeRawJSONL: true
        )
        currentDate = currentDate.addingTimeInterval(60)
        let second = try service.backup(
            scope: .session(id: sessionID),
            destinationURL: destinationURL,
            includeRawJSONL: true
        )

        XCTAssertEqual(first.rawBlobsWritten, 1)
        XCTAssertEqual(first.rawBlobsReused, 0)
        XCTAssertEqual(second.rawBlobsWritten, 0)
        XCTAssertEqual(second.rawBlobsReused, 1)
        let stats = try service.storageStats(destinationURL: destinationURL)
        XCTAssertEqual(stats.snapshotCount, 2)
        XCTAssertEqual(stats.rawBlobCount, 1)
    }

    func testRetentionPruneMovesOldSnapshotsThroughSafeDelete() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodexConversationBackupServiceTests-\(UUID().uuidString)", isDirectory: true)
        let sessionsURL = rootURL.appendingPathComponent("sessions", isDirectory: true)
        let destinationURL = rootURL.appendingPathComponent("backups", isDirectory: true)
        let trashURL = rootURL.appendingPathComponent("trash", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: trashURL, withIntermediateDirectories: true)

        let sessionID = "019df920-b6bb-7ed2-a26c-6f1096c1e50d"
        let fileURL = sessionsURL.appendingPathComponent("rollout-\(sessionID).jsonl", isDirectory: false)
        try sessionJSONL(id: sessionID, title: "Prune this", cwd: "/tmp/project-a")
            .write(to: fileURL, atomically: true, encoding: .utf8)

        var currentDate = Date(timeIntervalSince1970: 1_768_000_000)
        let service = CodexConversationBackupService(
            index: CodexSessionIndex(rootURL: sessionsURL),
            now: { currentDate },
            safeDelete: { url in
                let target = trashURL.appendingPathComponent("\(UUID().uuidString)-\(url.lastPathComponent)")
                try FileManager.default.moveItem(at: url, to: target)
            }
        )
        for index in 0..<3 {
            currentDate = Date(timeIntervalSince1970: 1_768_000_000 + TimeInterval(index * 60))
            _ = try service.backup(
                scope: .session(id: sessionID),
                destinationURL: destinationURL,
                includeRawJSONL: true,
                retentionPolicy: CodexConversationBackupRetentionPolicy(
                    isEnabled: false,
                    retentionDays: 90,
                    maxSessionSnapshots: 10,
                    maxProjectSnapshots: 20,
                    maxAllSnapshots: 10,
                    maxSizeBytes: 0
                )
            )
        }

        currentDate = currentDate.addingTimeInterval(60)
        let dryRun = try service.prune(
            destinationURL: destinationURL,
            policy: CodexConversationBackupRetentionPolicy(
                isEnabled: true,
                retentionDays: 90,
                maxSessionSnapshots: 2,
                maxProjectSnapshots: 20,
                maxAllSnapshots: 10,
                maxSizeBytes: 0
            ),
            dryRun: true
        )
        XCTAssertEqual(dryRun.snapshotsSelected, 1)
        XCTAssertEqual(dryRun.rawBlobsSelected, 0)

        let report = try service.prune(
            destinationURL: destinationURL,
            policy: CodexConversationBackupRetentionPolicy(
                isEnabled: true,
                retentionDays: 90,
                maxSessionSnapshots: 2,
                maxProjectSnapshots: 20,
                maxAllSnapshots: 10,
                maxSizeBytes: 0
            ),
            dryRun: false
        )
        XCTAssertEqual(report.snapshotsSelected, 1)
        XCTAssertEqual(report.rawBlobsSelected, 0)
        XCTAssertEqual(try service.storageStats(destinationURL: destinationURL).snapshotCount, 2)
    }

    func testProjectBackupFiltersByCodexWorkspacePath() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodexConversationBackupServiceTests-\(UUID().uuidString)", isDirectory: true)
        let sessionsURL = rootURL.appendingPathComponent("sessions", isDirectory: true)
        let destinationURL = rootURL.appendingPathComponent("backups", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsURL, withIntermediateDirectories: true)

        let includedID = "019df920-b6bb-7ed2-a26c-6f1096c1e50d"
        let excludedID = "019df90c-18e0-7c31-9e34-c2d8de10ab86"
        try sessionJSONL(id: includedID, title: "Project A", cwd: "/tmp/project-a")
            .write(to: sessionsURL.appendingPathComponent("rollout-\(includedID).jsonl"), atomically: true, encoding: .utf8)
        try sessionJSONL(id: excludedID, title: "Project B", cwd: "/tmp/project-b")
            .write(to: sessionsURL.appendingPathComponent("rollout-\(excludedID).jsonl"), atomically: true, encoding: .utf8)

        let service = CodexConversationBackupService(index: CodexSessionIndex(rootURL: sessionsURL))
        let result = try service.backup(
            scope: .project(path: "/tmp/project-a"),
            destinationURL: destinationURL,
            includeRawJSONL: false
        )

        XCTAssertEqual(result.sessionCount, 1)
        let manifest = try String(contentsOfFile: result.manifestPath)
        XCTAssertTrue(manifest.contains(includedID))
        XCTAssertFalse(manifest.contains(excludedID))
        XCTAssertFalse(manifest.contains(#""rawJSONLPath" : "#))
    }

    func testMultipleProjectBackupFiltersAllSelectedWorkspacePaths() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodexConversationBackupServiceTests-\(UUID().uuidString)", isDirectory: true)
        let sessionsURL = rootURL.appendingPathComponent("sessions", isDirectory: true)
        let destinationURL = rootURL.appendingPathComponent("backups", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsURL, withIntermediateDirectories: true)

        let firstID = "019df920-b6bb-7ed2-a26c-6f1096c1e50d"
        let secondID = "019df90c-18e0-7c31-9e34-c2d8de10ab86"
        let excludedID = "019df914-1879-7df2-a2d0-11e70afe55d0"
        try sessionJSONL(id: firstID, title: "Project A", cwd: "/tmp/project-a")
            .write(to: sessionsURL.appendingPathComponent("rollout-\(firstID).jsonl"), atomically: true, encoding: .utf8)
        try sessionJSONL(id: secondID, title: "Project B", cwd: "/tmp/project-b")
            .write(to: sessionsURL.appendingPathComponent("rollout-\(secondID).jsonl"), atomically: true, encoding: .utf8)
        try sessionJSONL(id: excludedID, title: "Project C", cwd: "/tmp/project-c")
            .write(to: sessionsURL.appendingPathComponent("rollout-\(excludedID).jsonl"), atomically: true, encoding: .utf8)

        let service = CodexConversationBackupService(index: CodexSessionIndex(rootURL: sessionsURL))
        let result = try service.backup(
            scope: .projects(paths: ["/tmp/project-a", "/tmp/project-b"]),
            destinationURL: destinationURL,
            includeRawJSONL: false
        )

        XCTAssertEqual(result.sessionCount, 2)
        let manifest = try String(contentsOfFile: result.manifestPath)
        XCTAssertTrue(manifest.contains(firstID))
        XCTAssertTrue(manifest.contains(secondID))
        XCTAssertFalse(manifest.contains(excludedID))
    }

    func testRestoreSnapshotWritesCodexVisibleSessionState() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodexConversationBackupServiceTests-\(UUID().uuidString)", isDirectory: true)
        let sourceSessionsURL = rootURL.appendingPathComponent("source-sessions", isDirectory: true)
        let backupURL = rootURL.appendingPathComponent("backups", isDirectory: true)
        let codexHomeURL = rootURL.appendingPathComponent(".codex", isDirectory: true)
        let restoredSessionsURL = codexHomeURL.appendingPathComponent("sessions", isDirectory: true)
        let stateDatabaseURL = codexHomeURL.appendingPathComponent("state_5.sqlite", isDirectory: false)
        try FileManager.default.createDirectory(at: sourceSessionsURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: codexHomeURL, withIntermediateDirectories: true)
        try writeCodexThreadsDatabase(to: stateDatabaseURL)

        let sessionID = "019df920-b6bb-7ed2-a26c-6f1096c1e50d"
        let cwd = "/tmp/restored-project"
        try sessionJSONL(id: sessionID, title: "Restore this", cwd: cwd)
            .write(
                to: sourceSessionsURL.appendingPathComponent("rollout-\(sessionID).jsonl"),
                atomically: true,
                encoding: .utf8
            )

        let backupService = CodexConversationBackupService(
            index: CodexSessionIndex(rootURL: sourceSessionsURL),
            now: { Date(timeIntervalSince1970: 1_768_000_000) }
        )
        let backupResult = try backupService.backup(
            scope: .session(id: sessionID),
            destinationURL: backupURL,
            includeRawJSONL: true
        )

        let restoreService = CodexConversationBackupService(
            index: CodexSessionIndex(rootURL: restoredSessionsURL),
            now: { Date(timeIntervalSince1970: 1_768_000_120) }
        )
        let restoreResult = try restoreService.restoreSnapshot(
            snapshotOrManifestURL: URL(fileURLWithPath: backupResult.manifestPath),
            backupDestinationURL: backupURL
        )

        XCTAssertEqual(restoreResult.restoredSessions, 1)
        XCTAssertEqual(restoreResult.skippedSessions, 0)
        XCTAssertEqual(restoreResult.conflictedSessions, 0)
        XCTAssertEqual(restoreResult.indexEntriesWritten, 1)
        XCTAssertEqual(restoreResult.stateRowsWritten, 1)
        XCTAssertEqual(restoreResult.workspaceRootsUpdated, 2)
        XCTAssertNotNil(restoreResult.safetyBackupPath)

        let restoredPath = try XCTUnwrap(restoreResult.sessions.first?.sessionPath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: restoredPath))

        let indexText = try String(contentsOf: codexHomeURL.appendingPathComponent("session_index.jsonl"))
        XCTAssertTrue(indexText.contains(sessionID))
        XCTAssertTrue(indexText.contains("Restore this"))

        let stateRow = try readThreadRow(id: sessionID, from: stateDatabaseURL)
        XCTAssertEqual(stateRow.cwd, cwd)
        XCTAssertEqual(stateRow.title, "Restore this")
        XCTAssertEqual(stateRow.archived, 0)
        XCTAssertEqual(stateRow.rolloutPath, restoredPath)

        var restoredIndex = CodexSessionIndex(rootURL: restoredSessionsURL)
        let restoredSessions = try restoredIndex.loadSessions()
        XCTAssertEqual(restoredSessions.map(\.id), [sessionID])
        XCTAssertEqual(restoredSessions.first?.displayTitle, "Restore this")
    }

    func testRestoreSnapshotCanTargetSelectedSessions() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodexConversationBackupServiceTests-\(UUID().uuidString)", isDirectory: true)
        let sourceSessionsURL = rootURL.appendingPathComponent("source-sessions", isDirectory: true)
        let backupURL = rootURL.appendingPathComponent("backups", isDirectory: true)
        let restoredSessionsURL = rootURL
            .appendingPathComponent(".codex", isDirectory: true)
            .appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceSessionsURL, withIntermediateDirectories: true)

        let firstID = "019df920-b6bb-7ed2-a26c-6f1096c1e50d"
        let secondID = "019df90c-18e0-7c31-9e34-c2d8de10ab86"
        try sessionJSONL(id: firstID, title: "Restore first", cwd: "/tmp/project-a")
            .write(to: sourceSessionsURL.appendingPathComponent("rollout-\(firstID).jsonl"), atomically: true, encoding: .utf8)
        try sessionJSONL(id: secondID, title: "Restore second", cwd: "/tmp/project-b")
            .write(to: sourceSessionsURL.appendingPathComponent("rollout-\(secondID).jsonl"), atomically: true, encoding: .utf8)

        let backupService = CodexConversationBackupService(index: CodexSessionIndex(rootURL: sourceSessionsURL))
        let backupResult = try backupService.backup(
            scope: .all,
            destinationURL: backupURL,
            includeRawJSONL: true
        )
        let restoreService = CodexConversationBackupService(index: CodexSessionIndex(rootURL: restoredSessionsURL))
        let restoreResult = try restoreService.restoreSnapshot(
            snapshotOrManifestURL: URL(fileURLWithPath: backupResult.destinationPath, isDirectory: true),
            backupDestinationURL: backupURL,
            sessionIDs: [secondID]
        )

        XCTAssertEqual(restoreResult.restoredSessions, 1)
        XCTAssertEqual(restoreResult.sessions.map(\.id), [secondID])
        let restoredFiles = try allFiles(namedExtension: "jsonl", under: restoredSessionsURL)
        XCTAssertEqual(restoredFiles.count, 1)
        XCTAssertTrue(restoredFiles[0].lastPathComponent.contains(secondID))
    }

    func testRestoreSnapshotUnarchivesExistingMatchingSession() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodexConversationBackupServiceTests-\(UUID().uuidString)", isDirectory: true)
        let sourceSessionsURL = rootURL.appendingPathComponent("source-sessions", isDirectory: true)
        let backupURL = rootURL.appendingPathComponent("backups", isDirectory: true)
        let codexHomeURL = rootURL.appendingPathComponent(".codex", isDirectory: true)
        let restoredSessionsURL = codexHomeURL.appendingPathComponent("sessions", isDirectory: true)
        let archivedSessionsURL = codexHomeURL.appendingPathComponent("archived_sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceSessionsURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: restoredSessionsURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: archivedSessionsURL, withIntermediateDirectories: true)

        let sessionID = "019df920-b6bb-7ed2-a26c-6f1096c1e50d"
        let sessionContents = sessionJSONL(id: sessionID, title: "Restore archived", cwd: "/tmp/project-a")
        try sessionContents.write(
            to: sourceSessionsURL.appendingPathComponent("rollout-\(sessionID).jsonl"),
            atomically: true,
            encoding: .utf8
        )

        let backupService = CodexConversationBackupService(index: CodexSessionIndex(rootURL: sourceSessionsURL))
        let backupResult = try backupService.backup(
            scope: .session(id: sessionID),
            destinationURL: backupURL,
            includeRawJSONL: true
        )

        let existingFileURL = restoredTestSessionFileURL(
            rootURL: restoredSessionsURL,
            id: sessionID,
            createdAt: try XCTUnwrap(iso8601TestDate("2026-05-05T17:12:43.979Z"))
        )
        try FileManager.default.createDirectory(
            at: existingFileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try sessionContents.write(to: existingFileURL, atomically: true, encoding: .utf8)
        let archivedMarkerURL = archivedSessionsURL.appendingPathComponent("rollout-\(sessionID).jsonl")
        try sessionContents.write(to: archivedMarkerURL, atomically: true, encoding: .utf8)

        let restoreService = CodexConversationBackupService(index: CodexSessionIndex(rootURL: restoredSessionsURL))
        let restoreResult = try restoreService.restoreSnapshot(
            snapshotOrManifestURL: URL(fileURLWithPath: backupResult.manifestPath),
            backupDestinationURL: backupURL
        )

        XCTAssertEqual(restoreResult.restoredSessions, 0)
        XCTAssertEqual(restoreResult.skippedSessions, 1)
        XCTAssertEqual(restoreResult.archivedMarkersMoved, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: archivedMarkerURL.path))
        XCTAssertNotNil(restoreResult.safetyBackupPath)

        var restoredIndex = CodexSessionIndex(rootURL: restoredSessionsURL)
        let restoredSessions = try restoredIndex.loadSessions()
        XCTAssertEqual(restoredSessions.map(\.id), [sessionID])
    }

    private func restoredTestSessionFileURL(rootURL: URL, id: String, createdAt: Date) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy/MM/dd/yyyy-MM-dd'T'HH-mm-ss"
        let parts = formatter.string(from: createdAt).split(separator: "/").map(String.init)
        return rootURL
            .appendingPathComponent(parts[0], isDirectory: true)
            .appendingPathComponent(parts[1], isDirectory: true)
            .appendingPathComponent(parts[2], isDirectory: true)
            .appendingPathComponent("rollout-\(parts[3])-\(id).jsonl", isDirectory: false)
    }

    private func iso8601TestDate(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value)
    }

    private func sessionJSONL(id: String, title: String, cwd: String) -> String {
        [
            """
            {"timestamp":"2026-05-05T17:12:48.774Z","type":"session_meta","payload":{"id":"\(id)","timestamp":"2026-05-05T17:12:43.979Z","cwd":"\(cwd)","source":"exec"}}
            """,
            """
            {"timestamp":"2026-05-05T17:12:48.776Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"\(title)"}]}}
            """,
            """
            {"timestamp":"2026-05-05T17:12:51.937Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Assistant reply"}]}}
            """,
        ].joined(separator: "\n")
    }

    private func writeCodexThreadsDatabase(to url: URL) throws {
        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &database), SQLITE_OK)
        defer { sqlite3_close(database) }
        let sql = """
        CREATE TABLE threads (
            id TEXT PRIMARY KEY,
            rollout_path TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            source TEXT NOT NULL,
            model_provider TEXT NOT NULL,
            cwd TEXT NOT NULL,
            title TEXT NOT NULL,
            sandbox_policy TEXT NOT NULL,
            approval_mode TEXT NOT NULL,
            tokens_used INTEGER NOT NULL DEFAULT 0,
            has_user_event INTEGER NOT NULL DEFAULT 0,
            archived INTEGER NOT NULL DEFAULT 0,
            archived_at INTEGER,
            cli_version TEXT NOT NULL DEFAULT '',
            first_user_message TEXT NOT NULL DEFAULT '',
            memory_mode TEXT NOT NULL DEFAULT 'enabled',
            model TEXT,
            reasoning_effort TEXT,
            agent_path TEXT,
            created_at_ms INTEGER,
            updated_at_ms INTEGER,
            thread_source TEXT,
            preview TEXT NOT NULL DEFAULT ''
        );
        """
        XCTAssertEqual(sqlite3_exec(database, sql, nil, nil, nil), SQLITE_OK)
    }

    private func readThreadRow(id: String, from url: URL) throws -> (cwd: String, title: String, archived: Int, rolloutPath: String) {
        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil), SQLITE_OK)
        defer { sqlite3_close(database) }
        var statement: OpaquePointer?
        XCTAssertEqual(
            sqlite3_prepare_v2(database, "SELECT cwd, title, archived, rollout_path FROM threads WHERE id = ?", -1, &statement, nil),
            SQLITE_OK
        )
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, id, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        XCTAssertEqual(sqlite3_step(statement), SQLITE_ROW)
        let cwd = String(cString: sqlite3_column_text(statement, 0))
        let title = String(cString: sqlite3_column_text(statement, 1))
        let archived = Int(sqlite3_column_int(statement, 2))
        let rolloutPath = String(cString: sqlite3_column_text(statement, 3))
        return (cwd, title, archived, rolloutPath)
    }

    private func allFiles(namedExtension pathExtension: String, under rootURL: URL) throws -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return enumerator.compactMap { item -> URL? in
            guard let url = item as? URL, url.pathExtension == pathExtension else { return nil }
            return url
        }
    }

    private func firstFile(named name: String, under rootURL: URL) throws -> URL {
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            throw NSError(domain: "CodexConversationBackupServiceTests", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Unable to enumerate \(rootURL.path)",
            ])
        }
        for case let fileURL as URL in enumerator {
            if fileURL.lastPathComponent == name {
                return fileURL
            }
        }
        throw NSError(domain: "CodexConversationBackupServiceTests", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Missing file named \(name)",
        ])
    }
}

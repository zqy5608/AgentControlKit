import AgentControlCore
import Compression
import CryptoKit
import Foundation
import SQLite3

public enum AgentControlBackupAutomationMode: String, CaseIterable, Identifiable, Sendable {
    case off
    case interval
    case onCompletion

    public var id: String { rawValue }

    public var cliValue: String {
        switch self {
        case .off:
            return "off"
        case .interval:
            return "interval"
        case .onCompletion:
            return "on-completion"
        }
    }

    public init?(cliValue: String) {
        switch cliValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "off", "disabled", "none":
            self = .off
        case "interval", "timed", "schedule", "scheduled":
            self = .interval
        case "on-completion", "completion", "completed", "condition", "conditional":
            self = .onCompletion
        default:
            return nil
        }
    }
}

public enum AgentControlBackupScopeSelection: String, CaseIterable, Identifiable, Sendable {
    case all
    case session
    case project

    public var id: String { rawValue }

    public var cliValue: String {
        switch self {
        case .all:
            return "all"
        case .session:
            return "session"
        case .project:
            return "project"
        }
    }

    public init?(cliValue: String) {
        switch cliValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "all", "everything", "全部":
            self = .all
        case "session", "conversation", "thread", "chat", "对话", "会话":
            self = .session
        case "project", "workspace", "repo", "项目", "工作区":
            self = .project
        default:
            return nil
        }
    }
}

public struct CodexConversationBackupResult: Sendable {
    public let scopeDescription: String
    public let destinationPath: String
    public let manifestPath: String
    public let sessionCount: Int
    public let filesWritten: Int
    public let rawBlobsWritten: Int
    public let rawBlobsReused: Int
    public let pruneReport: CodexConversationBackupPruneReport?
}

public struct CodexConversationBackupRetentionPolicy: Equatable, Sendable {
    public var isEnabled: Bool
    public var retentionDays: Int
    public var maxSessionSnapshots: Int
    public var maxProjectSnapshots: Int
    public var maxAllSnapshots: Int
    public var maxSizeBytes: Int64

    public init(
        isEnabled: Bool = true,
        retentionDays: Int = 90,
        maxSessionSnapshots: Int = 10,
        maxProjectSnapshots: Int = 20,
        maxAllSnapshots: Int = 10,
        maxSizeBytes: Int64 = 5 * 1_073_741_824
    ) {
        self.isEnabled = isEnabled
        self.retentionDays = Self.normalizedRetentionDays(retentionDays)
        self.maxSessionSnapshots = Self.normalizedSnapshotLimit(maxSessionSnapshots)
        self.maxProjectSnapshots = Self.normalizedSnapshotLimit(maxProjectSnapshots)
        self.maxAllSnapshots = Self.normalizedSnapshotLimit(maxAllSnapshots)
        self.maxSizeBytes = Self.normalizedMaxSizeBytes(maxSizeBytes)
    }

    public static let `default` = CodexConversationBackupRetentionPolicy()

    public static func normalizedRetentionDays(_ value: Int) -> Int {
        min(max(value, 1), 3_650)
    }

    public static func normalizedSnapshotLimit(_ value: Int) -> Int {
        min(max(value, 1), 1_000)
    }

    public static func normalizedMaxSizeBytes(_ value: Int64) -> Int64 {
        max(value, 0)
    }

    public static func bytes(gigabytes: Int) -> Int64 {
        normalizedMaxSizeBytes(Int64(max(gigabytes, 0)) * 1_073_741_824)
    }

    public var maxSizeGigabytes: Int {
        guard maxSizeBytes > 0 else { return 0 }
        return max(1, Int((maxSizeBytes + 1_073_741_823) / 1_073_741_824))
    }
}

public struct CodexConversationBackupStorageStats: Sendable {
    public let snapshotCount: Int
    public let rawBlobCount: Int
    public let totalBytes: Int64
    public let latestSnapshotPath: String?
    public let latestSnapshotDate: Date?
}

public struct CodexConversationBackupSnapshotSummary: Identifiable, Sendable {
    public let id: String
    public let generatedAt: Date
    public let scope: String
    public let sessionCount: Int
    public let snapshotPath: String
    public let manifestPath: String
}

public struct CodexConversationBackupPruneReport: Sendable {
    public let dryRun: Bool
    public let snapshotsScanned: Int
    public let snapshotsSelected: Int
    public let rawBlobsSelected: Int
    public let bytesBefore: Int64
    public let bytesSelected: Int64
    public let bytesAfterEstimate: Int64
    public let selectedPaths: [String]

    public var hasWork: Bool {
        snapshotsSelected > 0 || rawBlobsSelected > 0
    }
}

public enum CodexConversationRestoreSessionStatus: String, Sendable {
    case restored
    case skippedExisting
    case skippedConflict
}

public struct CodexConversationRestoredSession: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let cwd: String
    public let sessionPath: String
    public let status: CodexConversationRestoreSessionStatus
}

public struct CodexConversationRestoreResult: Sendable {
    public let snapshotPath: String
    public let manifestPath: String
    public let restoredSessions: Int
    public let skippedSessions: Int
    public let conflictedSessions: Int
    public let filesWritten: Int
    public let indexEntriesWritten: Int
    public let stateRowsWritten: Int
    public let workspaceRootsUpdated: Int
    public let archivedMarkersMoved: Int
    public let safetyBackupPath: String?
    public let sessions: [CodexConversationRestoredSession]
}

enum CodexConversationBackupScope: Equatable {
    case session(id: String)
    case sessions(ids: [String])
    case project(path: String)
    case projects(paths: [String])
    case all
}

final class CodexConversationBackupService {
    private var index: CodexSessionIndex
    private let fileManager: FileManager
    private let now: () -> Date
    private let safeDelete: (URL) throws -> Void

    init(
        index: CodexSessionIndex = CodexSessionIndex(),
        fileManager: FileManager = .default,
        now: @escaping () -> Date = Date.init,
        safeDelete: ((URL) throws -> Void)? = nil
    ) {
        self.index = index
        self.fileManager = fileManager
        self.now = now
        self.safeDelete = safeDelete ?? { url in
            try Self.moveToTrash(url, fileManager: fileManager)
        }
    }

    static func defaultDestinationURL(fileManager: FileManager = .default) -> URL {
        let downloadsURL = fileManager.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        return downloadsURL.appendingPathComponent("AgentControlCodexBackups", isDirectory: true)
    }

    static func ensureDestinationWritable(
        _ destinationURL: URL,
        fileManager: FileManager = .default
    ) throws {
        try fileManager.createDirectory(at: destinationURL, withIntermediateDirectories: true)
        guard fileManager.isWritableFile(atPath: destinationURL.path) else {
            throw AgentControlError.unauthorized("Backup destination is not writable: \(destinationURL.path)")
        }
    }

    func backup(
        scope: CodexConversationBackupScope,
        destinationURL: URL,
        includeRawJSONL: Bool,
        retentionPolicy: CodexConversationBackupRetentionPolicy? = nil
    ) throws -> CodexConversationBackupResult {
        try Self.ensureDestinationWritable(destinationURL, fileManager: fileManager)

        let records = try filteredRecords(for: scope)
        guard !records.isEmpty else {
            throw AgentControlError.notFound("No Codex conversations matched \(scopeDescription(scope)).")
        }

        let backupRootURL = try uniqueBackupRootURL(
            in: destinationURL,
            scope: scope,
            records: records
        )
        try fileManager.createDirectory(at: backupRootURL, withIntermediateDirectories: true)

        var sessionManifests: [CodexConversationBackupSessionManifest] = []
        var filesWritten = 0
        var rawBlobsWritten = 0
        var rawBlobsReused = 0
        for record in records {
            let sessionBackup = try writeSessionBackup(
                record,
                rootURL: backupRootURL,
                destinationURL: destinationURL,
                includeRawJSONL: includeRawJSONL
            )
            sessionManifests.append(sessionBackup.manifest)
            filesWritten += sessionBackup.filesWritten
            if sessionBackup.didWriteRawBlob {
                rawBlobsWritten += 1
            } else if sessionBackup.didReuseRawBlob {
                rawBlobsReused += 1
            }
        }

        let manifestURL = backupRootURL.appendingPathComponent("manifest.json", isDirectory: false)
        let manifest = CodexConversationBackupManifest(
            generatedAt: now(),
            scope: scopeDescription(scope),
            sessionCount: records.count,
            sessions: sessionManifests
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(manifest).write(to: manifestURL, options: .atomic)
        filesWritten += 1
        let pruneReport: CodexConversationBackupPruneReport?
        if let retentionPolicy, retentionPolicy.isEnabled {
            pruneReport = try prune(
                destinationURL: destinationURL,
                policy: retentionPolicy,
                dryRun: false
            )
        } else {
            pruneReport = nil
        }

        return CodexConversationBackupResult(
            scopeDescription: manifest.scope,
            destinationPath: backupRootURL.path,
            manifestPath: manifestURL.path,
            sessionCount: records.count,
            filesWritten: filesWritten,
            rawBlobsWritten: rawBlobsWritten,
            rawBlobsReused: rawBlobsReused,
            pruneReport: pruneReport
        )
    }

    func storageStats(destinationURL: URL) throws -> CodexConversationBackupStorageStats {
        guard fileManager.fileExists(atPath: destinationURL.path) else {
            return CodexConversationBackupStorageStats(
                snapshotCount: 0,
                rawBlobCount: 0,
                totalBytes: 0,
                latestSnapshotPath: nil,
                latestSnapshotDate: nil
            )
        }

        let snapshots = try snapshotRecords(in: destinationURL)
        let latest = snapshots.sorted {
            if $0.generatedAt == $1.generatedAt {
                return $0.snapshotURL.path > $1.snapshotURL.path
            }
            return $0.generatedAt > $1.generatedAt
        }.first
        return CodexConversationBackupStorageStats(
            snapshotCount: snapshots.count,
            rawBlobCount: try rawBlobURLs(in: destinationURL).count,
            totalBytes: try directorySize(destinationURL),
            latestSnapshotPath: latest?.snapshotURL.path,
            latestSnapshotDate: latest?.generatedAt
        )
    }

    func snapshotSummaries(destinationURL: URL) throws -> [CodexConversationBackupSnapshotSummary] {
        try snapshotRecords(in: destinationURL)
            .sorted {
                if $0.generatedAt == $1.generatedAt {
                    return $0.snapshotURL.path > $1.snapshotURL.path
                }
                return $0.generatedAt > $1.generatedAt
            }
            .map {
                CodexConversationBackupSnapshotSummary(
                    id: $0.snapshotURL.path,
                    generatedAt: $0.generatedAt,
                    scope: $0.scope,
                    sessionCount: $0.sessionCount,
                    snapshotPath: $0.snapshotURL.path,
                    manifestPath: $0.manifestURL.path
                )
            }
    }

    func prune(
        destinationURL: URL,
        policy: CodexConversationBackupRetentionPolicy,
        dryRun: Bool
    ) throws -> CodexConversationBackupPruneReport {
        guard fileManager.fileExists(atPath: destinationURL.path) else {
            return CodexConversationBackupPruneReport(
                dryRun: dryRun,
                snapshotsScanned: 0,
                snapshotsSelected: 0,
                rawBlobsSelected: 0,
                bytesBefore: 0,
                bytesSelected: 0,
                bytesAfterEstimate: 0,
                selectedPaths: []
            )
        }

        let snapshots = try snapshotRecords(in: destinationURL)
        var selectedSnapshotPaths: Set<String> = []
        let cutoff = Calendar.current.date(
            byAdding: .day,
            value: -policy.retentionDays,
            to: now()
        ) ?? now().addingTimeInterval(TimeInterval(-policy.retentionDays * 86_400))

        for snapshot in snapshots where snapshot.generatedAt < cutoff {
            selectedSnapshotPaths.insert(snapshot.snapshotURL.path)
        }

        selectSnapshotsExceedingLimit(
            from: snapshots,
            kind: "session",
            limit: policy.maxSessionSnapshots,
            into: &selectedSnapshotPaths
        )
        selectSnapshotsExceedingLimit(
            from: snapshots,
            kind: "project",
            limit: policy.maxProjectSnapshots,
            into: &selectedSnapshotPaths
        )
        selectSnapshotsExceedingLimit(
            from: snapshots,
            kind: "all",
            limit: policy.maxAllSnapshots,
            into: &selectedSnapshotPaths
        )

        let bytesBefore = try directorySize(destinationURL)
        var selectedSnapshots = snapshots.filter { selectedSnapshotPaths.contains($0.snapshotURL.path) }
        var selectedSnapshotBytes = try selectedSnapshots.reduce(into: Int64(0)) { total, snapshot in
            total += try directorySize(snapshot.snapshotURL)
        }

        if policy.maxSizeBytes > 0 {
            var estimatedBytesAfter = bytesBefore - selectedSnapshotBytes
            let remainingOldestFirst = snapshots
                .filter { !selectedSnapshotPaths.contains($0.snapshotURL.path) }
                .sorted {
                    if $0.generatedAt == $1.generatedAt {
                        return $0.snapshotURL.path < $1.snapshotURL.path
                    }
                    return $0.generatedAt < $1.generatedAt
                }
            for snapshot in remainingOldestFirst where estimatedBytesAfter > policy.maxSizeBytes {
                selectedSnapshotPaths.insert(snapshot.snapshotURL.path)
                let size = try directorySize(snapshot.snapshotURL)
                selectedSnapshotBytes += size
                estimatedBytesAfter -= size
            }
            selectedSnapshots = snapshots.filter { selectedSnapshotPaths.contains($0.snapshotURL.path) }
        }

        let remainingSnapshots = snapshots.filter { !selectedSnapshotPaths.contains($0.snapshotURL.path) }
        let referencedBlobPaths = Set(remainingSnapshots.flatMap(\.referencedBlobPaths))
        let rawBlobs = try rawBlobURLs(in: destinationURL)
        let selectedRawBlobs = rawBlobs.filter {
            !referencedBlobPaths.contains(relativePath(for: $0, rootURL: destinationURL))
        }
        let selectedBlobBytes = try selectedRawBlobs.reduce(into: Int64(0)) { total, blobURL in
            total += try fileSize(blobURL)
        }
        let selectedBytes = selectedSnapshotBytes + selectedBlobBytes
        let selectedURLs = selectedSnapshots.map(\.snapshotURL) + selectedRawBlobs

        if !dryRun {
            for url in selectedURLs.sorted(by: { $0.path > $1.path }) {
                guard fileManager.fileExists(atPath: url.path) else { continue }
                try safeDelete(url)
            }
        }

        return CodexConversationBackupPruneReport(
            dryRun: dryRun,
            snapshotsScanned: snapshots.count,
            snapshotsSelected: selectedSnapshots.count,
            rawBlobsSelected: selectedRawBlobs.count,
            bytesBefore: bytesBefore,
            bytesSelected: selectedBytes,
            bytesAfterEstimate: max(0, bytesBefore - selectedBytes),
            selectedPaths: selectedURLs.map(\.path).sorted()
        )
    }

    func restoreSnapshot(
        snapshotOrManifestURL: URL,
        backupDestinationURL: URL,
        sessionIDs: [String] = []
    ) throws -> CodexConversationRestoreResult {
        let manifestURL = try resolvedManifestURL(from: snapshotOrManifestURL)
        let manifest = try decodedManifest(at: manifestURL)
        let selectedIDs = Set(uniqueNonEmptyStrings(sessionIDs))
        let selectedSessions = selectedIDs.isEmpty
            ? manifest.sessions
            : manifest.sessions.filter { selectedIDs.contains($0.id) }
        guard !selectedSessions.isEmpty else {
            throw AgentControlError.notFound("No sessions in the selected backup snapshot matched the requested restore scope.")
        }

        let codexHomeURL = codexHomeURL(forSessionsRoot: index.sessionsRootURL)
        var safetyBackup = RestoreSafetyBackup(
            codexHomeURL: codexHomeURL,
            fileManager: fileManager,
            timestamp: timestampFileComponent(now())
        )
        try fileManager.createDirectory(at: index.sessionsRootURL, withIntermediateDirectories: true)

        var restored: [CodexConversationRestoredSession] = []
        var filesWritten = 0
        var archivedMarkersMoved = 0
        var metadataByID: [String: RestoredSessionMetadata] = [:]

        for session in selectedSessions {
            let rawData = try rawSessionData(
                for: session,
                backupDestinationURL: backupDestinationURL
            )
            let targetURL = restoredSessionFileURL(for: session)
            let metadata = restoreMetadata(
                from: rawData,
                fallback: session,
                targetURL: targetURL
            )
            metadataByID[session.id] = metadata

            if fileManager.fileExists(atPath: targetURL.path) {
                let existingData = try Data(contentsOf: targetURL)
                let status: CodexConversationRestoreSessionStatus = existingData == rawData
                    ? .skippedExisting
                    : .skippedConflict
                if status == .skippedExisting {
                    archivedMarkersMoved += try moveArchivedSessionMarkers(
                        sessionID: session.id,
                        safetyBackup: &safetyBackup
                    )
                }
                restored.append(CodexConversationRestoredSession(
                    id: session.id,
                    title: session.title,
                    cwd: session.cwd,
                    sessionPath: targetURL.path,
                    status: status
                ))
                continue
            }

            try fileManager.createDirectory(
                at: targetURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try rawData.write(to: targetURL, options: .atomic)
            filesWritten += 1
            archivedMarkersMoved += try moveArchivedSessionMarkers(
                sessionID: session.id,
                safetyBackup: &safetyBackup
            )
            restored.append(CodexConversationRestoredSession(
                id: session.id,
                title: session.title,
                cwd: session.cwd,
                sessionPath: targetURL.path,
                status: .restored
            ))
        }

        let sessionsForIndex = restored.filter { $0.status != .skippedConflict }
        let indexEntriesWritten = try appendDesktopSessionIndexEntries(
            sessions: sessionsForIndex,
            metadataByID: metadataByID,
            safetyBackup: &safetyBackup
        )
        let stateRowsWritten = try upsertDesktopStateRows(
            sessions: sessionsForIndex,
            metadataByID: metadataByID,
            safetyBackup: &safetyBackup
        )
        let workspaceRootsUpdated = try updateDesktopGlobalProjectState(
            sessions: sessionsForIndex,
            safetyBackup: &safetyBackup
        )

        return CodexConversationRestoreResult(
            snapshotPath: manifestURL.deletingLastPathComponent().path,
            manifestPath: manifestURL.path,
            restoredSessions: restored.filter { $0.status == .restored }.count,
            skippedSessions: restored.filter { $0.status == .skippedExisting }.count,
            conflictedSessions: restored.filter { $0.status == .skippedConflict }.count,
            filesWritten: filesWritten,
            indexEntriesWritten: indexEntriesWritten,
            stateRowsWritten: stateRowsWritten,
            workspaceRootsUpdated: workspaceRootsUpdated,
            archivedMarkersMoved: archivedMarkersMoved,
            safetyBackupPath: safetyBackup.createdBackupURL?.path,
            sessions: restored
        )
    }

    private func resolvedManifestURL(from snapshotOrManifestURL: URL) throws -> URL {
        var isDirectory: ObjCBool = false
        if fileManager.fileExists(atPath: snapshotOrManifestURL.path, isDirectory: &isDirectory),
           isDirectory.boolValue {
            let manifestURL = snapshotOrManifestURL.appendingPathComponent("manifest.json", isDirectory: false)
            guard fileManager.fileExists(atPath: manifestURL.path) else {
                throw AgentControlError.notFound("Backup snapshot is missing manifest.json: \(snapshotOrManifestURL.path)")
            }
            return manifestURL
        }

        guard snapshotOrManifestURL.lastPathComponent == "manifest.json",
              fileManager.fileExists(atPath: snapshotOrManifestURL.path) else {
            throw AgentControlError.notFound("Backup restore expects a snapshot directory or manifest.json file.")
        }
        return snapshotOrManifestURL
    }

    private func decodedManifest(at manifestURL: URL) throws -> CodexConversationBackupManifest {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(
            CodexConversationBackupManifest.self,
            from: Data(contentsOf: manifestURL)
        )
    }

    private func rawSessionData(
        for session: CodexConversationBackupSessionManifest,
        backupDestinationURL: URL
    ) throws -> Data {
        guard let rawPath = trimmedNonEmpty(session.rawJSONLPath) else {
            throw AgentControlError.badRequest("Backup snapshot for \(session.id) does not include raw JSONL; restore to Codex requires raw backup data.")
        }
        let rawBlobURL = backupDestinationURL.appendingPathComponent(rawPath, isDirectory: false)
        guard fileManager.fileExists(atPath: rawBlobURL.path) else {
            throw AgentControlError.notFound("Raw backup blob is missing: \(rawBlobURL.path)")
        }

        let compressedData = try Data(contentsOf: rawBlobURL)
        let rawData: Data
        switch session.rawJSONLCompression {
        case nil, "", "zlib":
            rawData = try decompressedZlib(compressedData, expectedSize: session.rawJSONLByteCount)
        default:
            throw AgentControlError.badRequest("Unsupported raw JSONL compression for \(session.id): \(session.rawJSONLCompression ?? "")")
        }

        if let expectedBytes = session.rawJSONLByteCount, rawData.count != expectedBytes {
            throw AgentControlError.failed("Restored raw JSONL byte count does not match manifest for \(session.id).")
        }
        if let expectedHash = session.rawJSONLSHA256, sha256Hex(rawData) != expectedHash {
            throw AgentControlError.failed("Restored raw JSONL checksum does not match manifest for \(session.id).")
        }
        return rawData
    }

    private func decompressedZlib(_ data: Data, expectedSize: Int?) throws -> Data {
        guard !data.isEmpty else { return Data() }
        guard let expectedSize, expectedSize >= 0 else {
            throw AgentControlError.badRequest("Raw backup blob is missing its original byte count.")
        }
        guard expectedSize > 0 else { return Data() }

        return try data.withUnsafeBytes { sourceBuffer in
            guard let source = sourceBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                throw AgentControlError.failed("Unable to read backup data for decompression.")
            }
            var destination = Data(count: expectedSize)
            let decodedCount = destination.withUnsafeMutableBytes { destinationBuffer -> Int in
                guard let target = destinationBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                    return 0
                }
                return compression_decode_buffer(
                    target,
                    expectedSize,
                    source,
                    data.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
            guard decodedCount == expectedSize else {
                throw AgentControlError.failed("Unable to decompress raw Codex JSONL backup.")
            }
            return destination
        }
    }

    private func restoredSessionFileURL(for session: CodexConversationBackupSessionManifest) -> URL {
        let datePath = sessionDatePathComponents(session.createdAt)
        return index.sessionsRootURL
            .appendingPathComponent(datePath.year, isDirectory: true)
            .appendingPathComponent(datePath.month, isDirectory: true)
            .appendingPathComponent(datePath.day, isDirectory: true)
            .appendingPathComponent("rollout-\(datePath.timestamp)-\(session.id).jsonl", isDirectory: false)
    }

    private func sessionDatePathComponents(_ date: Date) -> (year: String, month: String, day: String, timestamp: String) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy/MM/dd/yyyy-MM-dd'T'HH-mm-ss"
        let parts = formatter.string(from: date).split(separator: "/").map(String.init)
        return (parts[0], parts[1], parts[2], parts[3])
    }

    private func restoreMetadata(
        from rawData: Data,
        fallback session: CodexConversationBackupSessionManifest,
        targetURL: URL
    ) -> RestoredSessionMetadata {
        let rawText = String(decoding: rawData, as: UTF8.self)
        var metadata = RestoredSessionMetadata(
            id: session.id,
            title: session.title,
            cwd: session.cwd,
            rolloutPath: targetURL.path,
            createdAt: session.createdAt,
            updatedAt: session.lastActivity,
            source: "vscode",
            modelProvider: "openai",
            cliVersion: "",
            firstUserMessage: session.title,
            memoryMode: "enabled",
            model: nil,
            reasoningEffort: nil,
            agentPath: nil,
            threadSource: "user",
            preview: session.title
        )

        rawText.enumerateLines { line, stop in
            guard let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  object["type"] as? String == "session_meta",
                  let payload = object["payload"] as? [String: Any] else {
                return
            }
            metadata.source = self.trimmedNonEmpty(payload["source"] as? String) ?? metadata.source
            metadata.modelProvider = self.trimmedNonEmpty(payload["model_provider"] as? String) ?? metadata.modelProvider
            metadata.cliVersion = self.trimmedNonEmpty(payload["cli_version"] as? String) ?? metadata.cliVersion
            metadata.threadSource = self.trimmedNonEmpty(payload["thread_source"] as? String) ?? metadata.threadSource
            metadata.model = self.trimmedNonEmpty(payload["model"] as? String) ?? metadata.model
            metadata.reasoningEffort = self.trimmedNonEmpty(payload["reasoning_effort"] as? String) ?? metadata.reasoningEffort
            metadata.agentPath = self.trimmedNonEmpty(payload["agent_path"] as? String) ?? metadata.agentPath
            stop = true
        }

        return metadata
    }

    private func appendDesktopSessionIndexEntries(
        sessions: [CodexConversationRestoredSession],
        metadataByID: [String: RestoredSessionMetadata],
        safetyBackup: inout RestoreSafetyBackup
    ) throws -> Int {
        guard !sessions.isEmpty else { return 0 }
        let existingIDs = desktopSessionIndexIDs()
        let missing = sessions.filter { !existingIDs.contains($0.id) }
        guard !missing.isEmpty else { return 0 }

        try safetyBackup.copyIfExists(index.desktopSessionIndexURL)
        try fileManager.createDirectory(
            at: index.desktopSessionIndexURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if !fileManager.fileExists(atPath: index.desktopSessionIndexURL.path) {
            fileManager.createFile(atPath: index.desktopSessionIndexURL.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: index.desktopSessionIndexURL)
        defer { try? handle.close() }
        try handle.seekToEnd()
        if try fileSize(index.desktopSessionIndexURL) > 0 {
            try handle.write(contentsOf: Data("\n".utf8))
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        for session in missing {
            let updatedAt = metadataByID[session.id]?.updatedAt ?? now()
            let line = DesktopSessionIndexLine(
                id: session.id,
                threadName: session.title,
                updatedAt: updatedAt
            )
            let data = try encoder.encode(line)
            try handle.write(contentsOf: data)
            try handle.write(contentsOf: Data("\n".utf8))
        }
        return missing.count
    }

    private func desktopSessionIndexIDs() -> Set<String> {
        guard fileManager.fileExists(atPath: index.desktopSessionIndexURL.path),
              let data = try? Data(contentsOf: index.desktopSessionIndexURL) else {
            return []
        }
        let text = String(decoding: data, as: UTF8.self)
        var ids = Set<String>()
        for line in text.split(whereSeparator: \.isNewline) {
            guard let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let id = trimmedNonEmpty(object["id"] as? String) else {
                continue
            }
            ids.insert(id)
        }
        return ids
    }

    private func upsertDesktopStateRows(
        sessions: [CodexConversationRestoredSession],
        metadataByID: [String: RestoredSessionMetadata],
        safetyBackup: inout RestoreSafetyBackup
    ) throws -> Int {
        guard !sessions.isEmpty,
              fileManager.fileExists(atPath: index.desktopStateDatabaseURL.path) else {
            return 0
        }

        try safetyBackup.copyIfExists(index.desktopStateDatabaseURL)
        var database: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(index.desktopStateDatabaseURL.path, &database, flags, nil) == SQLITE_OK,
              let database else {
            let message = database.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown SQLite error"
            sqlite3_close(database)
            throw AgentControlError.failed("Unable to open Codex state database for restore: \(message)")
        }
        defer { sqlite3_close(database) }

        let columns = try sqliteColumns(in: database, table: "threads")
        var rowsWritten = 0
        for session in sessions {
            guard let metadata = metadataByID[session.id] else { continue }
            try upsertThread(metadata, columns: columns, database: database)
            rowsWritten += 1
        }
        return rowsWritten
    }

    private func sqliteColumns(in database: OpaquePointer, table: String) throws -> [SQLiteColumn] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "PRAGMA table_info(\(table))", -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw AgentControlError.failed("Unable to inspect Codex state database schema.")
        }
        defer { sqlite3_finalize(statement) }

        var columns: [SQLiteColumn] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let nameText = sqlite3_column_text(statement, 1) else { continue }
            let name = String(cString: nameText)
            let notNull = sqlite3_column_int(statement, 3) != 0
            let hasDefault = sqlite3_column_text(statement, 4) != nil
            columns.append(SQLiteColumn(name: name, notNull: notNull, hasDefault: hasDefault))
        }
        guard !columns.isEmpty else {
            throw AgentControlError.failed("Codex state database is missing the threads table.")
        }
        return columns
    }

    private func upsertThread(
        _ metadata: RestoredSessionMetadata,
        columns: [SQLiteColumn],
        database: OpaquePointer
    ) throws {
        let values = sqliteValues(for: metadata)
        let writableColumns = columns.compactMap { column -> String? in
            guard values[column.name] != nil else { return nil }
            return column.name
        }
        let missingRequired = columns.filter {
            $0.notNull && !$0.hasDefault && values[$0.name] == nil && $0.name != "id"
        }
        guard missingRequired.isEmpty else {
            throw AgentControlError.failed("Codex state database has unsupported required thread columns: \(missingRequired.map(\.name).joined(separator: ", "))")
        }

        let placeholders = Array(repeating: "?", count: writableColumns.count).joined(separator: ", ")
        let assignments = writableColumns
            .filter { $0 != "id" }
            .map { "\($0)=excluded.\($0)" }
            .joined(separator: ", ")
        let sql = """
        INSERT INTO threads (\(writableColumns.joined(separator: ", ")))
        VALUES (\(placeholders))
        ON CONFLICT(id) DO UPDATE SET \(assignments)
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw AgentControlError.failed("Unable to prepare Codex state restore statement: \(String(cString: sqlite3_errmsg(database)))")
        }
        defer { sqlite3_finalize(statement) }

        for (index, column) in writableColumns.enumerated() {
            try bind(values[column] ?? .null, at: Int32(index + 1), statement: statement)
        }
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw AgentControlError.failed("Unable to restore Codex state row: \(String(cString: sqlite3_errmsg(database)))")
        }
    }

    private func sqliteValues(for metadata: RestoredSessionMetadata) -> [String: SQLiteValue] {
        let createdSeconds = Int64(metadata.createdAt.timeIntervalSince1970)
        let updatedSeconds = Int64(metadata.updatedAt.timeIntervalSince1970)
        let createdMilliseconds = Int64((metadata.createdAt.timeIntervalSince1970 * 1000).rounded())
        let updatedMilliseconds = Int64((metadata.updatedAt.timeIntervalSince1970 * 1000).rounded())
        return [
            "id": .text(metadata.id),
            "rollout_path": .text(metadata.rolloutPath),
            "created_at": .integer(createdSeconds),
            "updated_at": .integer(updatedSeconds),
            "source": .text(metadata.source),
            "model_provider": .text(metadata.modelProvider),
            "cwd": .text(metadata.cwd),
            "title": .text(metadata.title),
            "sandbox_policy": .text(#"{"type":"danger-full-access"}"#),
            "approval_mode": .text("never"),
            "tokens_used": .integer(0),
            "has_user_event": .integer(1),
            "archived": .integer(0),
            "archived_at": .null,
            "git_sha": .null,
            "git_branch": .null,
            "git_origin_url": .null,
            "cli_version": .text(metadata.cliVersion),
            "first_user_message": .text(metadata.firstUserMessage),
            "agent_nickname": .null,
            "agent_role": .null,
            "memory_mode": .text(metadata.memoryMode),
            "model": metadata.model.map(SQLiteValue.text) ?? .null,
            "reasoning_effort": metadata.reasoningEffort.map(SQLiteValue.text) ?? .null,
            "agent_path": metadata.agentPath.map(SQLiteValue.text) ?? .null,
            "created_at_ms": .integer(createdMilliseconds),
            "updated_at_ms": .integer(updatedMilliseconds),
            "thread_source": .text(metadata.threadSource),
            "preview": .text(metadata.preview),
        ]
    }

    private func bind(_ value: SQLiteValue, at index: Int32, statement: OpaquePointer) throws {
        switch value {
        case .integer(let integer):
            sqlite3_bind_int64(statement, index, integer)
        case .text(let text):
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            sqlite3_bind_text(statement, index, text, -1, transient)
        case .null:
            sqlite3_bind_null(statement, index)
        }
    }

    private func updateDesktopGlobalProjectState(
        sessions: [CodexConversationRestoredSession],
        safetyBackup: inout RestoreSafetyBackup
    ) throws -> Int {
        let paths = Array(Set(sessions.map { CodexSessionIndex.normalizedWorkspacePath($0.cwd) })).sorted()
        guard !paths.isEmpty else { return 0 }

        try safetyBackup.copyIfExists(index.desktopGlobalStateURL)
        var object: [String: Any]
        if fileManager.fileExists(atPath: index.desktopGlobalStateURL.path),
           let data = try? Data(contentsOf: index.desktopGlobalStateURL),
           let decoded = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            object = decoded
        } else {
            object = [:]
        }

        var updatedCount = 0
        for key in ["electron-saved-workspace-roots", "project-order"] {
            var existing = (object[key] as? [String]) ?? []
            var seen = Set(existing.map(CodexSessionIndex.normalizedWorkspacePath))
            for path in paths where !seen.contains(path) {
                existing.append(path)
                seen.insert(path)
                updatedCount += 1
            }
            object[key] = existing
        }

        guard updatedCount > 0 else { return 0 }
        try fileManager.createDirectory(
            at: index.desktopGlobalStateURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: index.desktopGlobalStateURL, options: .atomic)
        return updatedCount
    }

    private func moveArchivedSessionMarkers(
        sessionID: String,
        safetyBackup: inout RestoreSafetyBackup
    ) throws -> Int {
        guard fileManager.fileExists(atPath: index.archivedSessionsRootURL.path),
              let enumerator = fileManager.enumerator(
                at: index.archivedSessionsRootURL,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
              ) else {
            return 0
        }

        var markerURLs: [URL] = []
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "jsonl" {
            guard CodexSessionIndex.sessionID(from: fileURL) == sessionID else { continue }
            markerURLs.append(fileURL)
        }

        var moved = 0
        for fileURL in markerURLs {
            try safetyBackup.moveIntoBackup(fileURL, label: "archived_sessions")
            moved += 1
        }
        return moved
    }

    private func codexHomeURL(forSessionsRoot sessionsRootURL: URL) -> URL {
        if sessionsRootURL.lastPathComponent == "sessions" {
            return sessionsRootURL.deletingLastPathComponent()
        }
        return sessionsRootURL
    }

    private func filteredRecords(for scope: CodexConversationBackupScope) throws -> [CodexSessionRecord] {
        let records = try index.loadSessionRecords(mode: .full)
        switch scope {
        case .session(let id):
            return records.filter { $0.session.id == id }
        case .sessions(let ids):
            let selectedIDs = Set(uniqueNonEmptyStrings(ids))
            return records.filter { selectedIDs.contains($0.session.id) }
        case .project(let path):
            let normalizedPath = CodexSessionIndex.normalizedWorkspacePath(path)
            return records.filter {
                CodexSessionIndex.normalizedWorkspacePath($0.session.cwd) == normalizedPath
            }
        case .projects(let paths):
            let selectedPaths = Set(normalizedProjectPaths(paths))
            return records.filter {
                selectedPaths.contains(CodexSessionIndex.normalizedWorkspacePath($0.session.cwd))
            }
        case .all:
            return records
        }
    }

    private func uniqueBackupRootURL(
        in destinationURL: URL,
        scope: CodexConversationBackupScope,
        records: [CodexSessionRecord]
    ) throws -> URL {
        let snapshotsURL = destinationURL.appendingPathComponent("snapshots", isDirectory: true)
        try fileManager.createDirectory(at: snapshotsURL, withIntermediateDirectories: true)
        let baseName = "\(timestampFileComponent(now()))-\(scopeFileComponent(scope, records: records))"
        var candidate = snapshotsURL.appendingPathComponent(baseName, isDirectory: true)
        var suffix = 2
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = snapshotsURL.appendingPathComponent("\(baseName)-\(suffix)", isDirectory: true)
            suffix += 1
        }
        return candidate
    }

    private func writeSessionBackup(
        _ record: CodexSessionRecord,
        rootURL: URL,
        destinationURL: URL,
        includeRawJSONL: Bool
    ) throws -> SessionBackupWriteResult {
        let sessionFolderName = safeFileComponent(
            "\(AppFormatters.shortID(record.session.id))-\(record.session.displayTitle)"
        )
        let sessionURL = rootURL.appendingPathComponent(sessionFolderName, isDirectory: true)
        try fileManager.createDirectory(at: sessionURL, withIntermediateDirectories: true)

        let markdownURL = sessionURL.appendingPathComponent("conversation.md", isDirectory: false)
        try markdown(for: record.session, sourceFileURL: record.fileURL, includeRawJSONL: includeRawJSONL)
            .write(to: markdownURL, atomically: true, encoding: .utf8)

        let metadataURL = sessionURL.appendingPathComponent("session.json", isDirectory: false)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(record.session).write(to: metadataURL, options: .atomic)

        let rawPath: String?
        let rawHash: String?
        let rawByteCount: Int?
        let rawCompression: String?
        var didWriteRawBlob = false
        var didReuseRawBlob = false
        if includeRawJSONL {
            let rawData = try Data(contentsOf: record.fileURL)
            let hash = sha256Hex(rawData)
            let rawBlobURL = rawBlobURL(for: hash, destinationURL: destinationURL)
            if fileManager.fileExists(atPath: rawBlobURL.path) {
                didReuseRawBlob = true
            } else {
                try fileManager.createDirectory(
                    at: rawBlobURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try compressedZlib(rawData).write(to: rawBlobURL, options: .atomic)
                didWriteRawBlob = true
            }
            rawPath = relativePath(for: rawBlobURL, rootURL: destinationURL)
            rawHash = hash
            rawByteCount = rawData.count
            rawCompression = "zlib"
        } else {
            rawPath = nil
            rawHash = nil
            rawByteCount = nil
            rawCompression = nil
        }

        return SessionBackupWriteResult(
            manifest: CodexConversationBackupSessionManifest(
                id: record.session.id,
                title: record.session.displayTitle,
                cwd: record.session.cwd,
                projectName: record.session.projectName,
                phase: record.session.phase.rawValue,
                createdAt: record.session.createdAt,
                lastActivity: record.session.lastActivity,
                conversationItemCount: record.session.conversation.count,
                sourceJSONLPath: record.fileURL.path,
                markdownPath: relativePath(for: markdownURL, rootURL: rootURL),
                metadataPath: relativePath(for: metadataURL, rootURL: rootURL),
                rawJSONLPath: rawPath,
                rawJSONLSHA256: rawHash,
                rawJSONLByteCount: rawByteCount,
                rawJSONLCompression: rawCompression
            ),
            filesWritten: 2 + (didWriteRawBlob ? 1 : 0),
            didWriteRawBlob: didWriteRawBlob,
            didReuseRawBlob: didReuseRawBlob
        )
    }

    private func markdown(
        for session: AgentSession,
        sourceFileURL: URL,
        includeRawJSONL: Bool
    ) -> String {
        var lines: [String] = []
        lines.append("# \(session.displayTitle)")
        lines.append("")
        lines.append("- Session ID: `\(session.id)`")
        lines.append("- Project: `\(session.projectName)`")
        lines.append("- Workspace: `\(session.cwd)`")
        lines.append("- Phase: `\(session.phase.rawValue)`")
        lines.append("- Created: `\(iso8601String(session.createdAt))`")
        lines.append("- Last Activity: `\(iso8601String(session.lastActivity))`")
        lines.append("- Source JSONL: `\(sourceFileURL.path)`")
        if includeRawJSONL {
            lines.append("- Raw backup: content-addressed compressed blob referenced by `manifest.json`")
        }
        lines.append("")
        lines.append("## Conversation")
        lines.append("")

        if session.conversation.isEmpty {
            lines.append("_No visible conversation messages were parsed._")
            lines.append("")
            return lines.joined(separator: "\n")
        }

        for item in session.conversation {
            lines.append("### \(roleName(for: item)) - \(iso8601String(item.timestamp))")
            lines.append("")
            if let toolName = trimmedNonEmpty(item.toolName) {
                lines.append("Tool: `\(toolName)`")
                lines.append("")
            }
            lines.append(item.text)
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }

    private func scopeDescription(_ scope: CodexConversationBackupScope) -> String {
        switch scope {
        case .session(let id):
            return "session:\(id)"
        case .sessions(let ids):
            return "sessions:\(uniqueNonEmptyStrings(ids).joined(separator: ","))"
        case .project(let path):
            return "project:\(CodexSessionIndex.normalizedWorkspacePath(path))"
        case .projects(let paths):
            return "projects:\(normalizedProjectPaths(paths).joined(separator: ","))"
        case .all:
            return "all"
        }
    }

    private func scopeFileComponent(
        _ scope: CodexConversationBackupScope,
        records: [CodexSessionRecord]
    ) -> String {
        switch scope {
        case .session(let id):
            return "session-\(AppFormatters.shortID(id))"
        case .sessions(let ids):
            return "sessions-\(uniqueNonEmptyStrings(ids).count)-selected"
        case .project(let path):
            let name = trimmedNonEmpty(URL(fileURLWithPath: path, isDirectory: true).lastPathComponent) ?? "project"
            return "project-\(safeFileComponent(name))"
        case .projects(let paths):
            return "projects-\(normalizedProjectPaths(paths).count)-selected"
        case .all:
            return "all-\(records.count)-sessions"
        }
    }

    private func uniqueNonEmptyStrings(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for value in values {
            guard let trimmed = trimmedNonEmpty(value), !seen.contains(trimmed) else { continue }
            seen.insert(trimmed)
            result.append(trimmed)
        }
        return result
    }

    private func normalizedProjectPaths(_ paths: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for path in paths {
            guard let trimmed = trimmedNonEmpty(path) else { continue }
            let normalized = CodexSessionIndex.normalizedWorkspacePath(trimmed)
            guard !seen.contains(normalized) else { continue }
            seen.insert(normalized)
            result.append(normalized)
        }
        return result
    }

    private func selectSnapshotsExceedingLimit(
        from snapshots: [CodexConversationBackupSnapshotRecord],
        kind: String,
        limit: Int,
        into selectedSnapshotPaths: inout Set<String>
    ) {
        var grouped: [String: [CodexConversationBackupSnapshotRecord]] = [:]
        for snapshot in snapshots {
            for identity in snapshot.scopeIdentities where identity.hasPrefix("\(kind):") {
                grouped[identity, default: []].append(snapshot)
            }
        }

        for group in grouped.values {
            let newestFirst = group.sorted {
                if $0.generatedAt == $1.generatedAt {
                    return $0.snapshotURL.path > $1.snapshotURL.path
                }
                return $0.generatedAt > $1.generatedAt
            }
            for snapshot in newestFirst.dropFirst(limit) {
                selectedSnapshotPaths.insert(snapshot.snapshotURL.path)
            }
        }
    }

    private func snapshotRecords(in destinationURL: URL) throws -> [CodexConversationBackupSnapshotRecord] {
        let snapshotsURL = destinationURL.appendingPathComponent("snapshots", isDirectory: true)
        guard fileManager.fileExists(atPath: snapshotsURL.path),
              let enumerator = fileManager.enumerator(
                at: snapshotsURL,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
              ) else {
            return []
        }

        var records: [CodexConversationBackupSnapshotRecord] = []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        for case let fileURL as URL in enumerator where fileURL.lastPathComponent == "manifest.json" {
            let manifest = try decoder.decode(
                CodexConversationBackupManifest.self,
                from: Data(contentsOf: fileURL)
            )
            let snapshotURL = fileURL.deletingLastPathComponent()
            records.append(CodexConversationBackupSnapshotRecord(
                snapshotURL: snapshotURL,
                manifestURL: fileURL,
                generatedAt: manifest.generatedAt,
                scope: manifest.scope,
                sessionCount: manifest.sessionCount,
                scopeIdentities: scopeIdentities(for: manifest),
                referencedBlobPaths: manifest.sessions.compactMap(\.rawJSONLPath)
            ))
        }
        return records
    }

    private func scopeIdentities(for manifest: CodexConversationBackupManifest) -> [String] {
        if manifest.scope == "all" {
            return ["all:all"]
        }
        if manifest.scope.hasPrefix("session:") || manifest.scope.hasPrefix("sessions:") {
            return manifest.sessions.map { "session:\($0.id)" }
        }
        if manifest.scope.hasPrefix("project:") || manifest.scope.hasPrefix("projects:") {
            return Array(Set(manifest.sessions.map {
                "project:\(CodexSessionIndex.normalizedWorkspacePath($0.cwd))"
            })).sorted()
        }
        return ["scope:\(manifest.scope)"]
    }

    private func rawBlobURLs(in destinationURL: URL) throws -> [URL] {
        let blobsURL = destinationURL.appendingPathComponent("blobs", isDirectory: true)
        guard fileManager.fileExists(atPath: blobsURL.path),
              let enumerator = fileManager.enumerator(
                at: blobsURL,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
              ) else {
            return []
        }
        return enumerator.compactMap { item -> URL? in
            guard let url = item as? URL else { return nil }
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory),
                  !isDirectory.boolValue else {
                return nil
            }
            return url
        }
    }

    private func rawBlobURL(for hash: String, destinationURL: URL) -> URL {
        let prefix = String(hash.prefix(2))
        return destinationURL
            .appendingPathComponent("blobs", isDirectory: true)
            .appendingPathComponent("sha256", isDirectory: true)
            .appendingPathComponent(prefix, isDirectory: true)
            .appendingPathComponent("\(hash).jsonl.zlib", isDirectory: false)
    }

    private func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func compressedZlib(_ data: Data) throws -> Data {
        guard !data.isEmpty else { return Data() }
        return try data.withUnsafeBytes { sourceBuffer in
            guard let source = sourceBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                throw AgentControlError.failed("Unable to read backup data for compression.")
            }
            var destinationSize = max(64, data.count + 64)
            while destinationSize <= max(data.count * 4, 1_048_576) {
                var destination = Data(count: destinationSize)
                let encodedCount = destination.withUnsafeMutableBytes { destinationBuffer -> Int in
                    guard let target = destinationBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                        return 0
                    }
                    return compression_encode_buffer(
                        target,
                        destinationSize,
                        source,
                        data.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
                if encodedCount > 0 {
                    destination.count = encodedCount
                    return destination
                }
                destinationSize *= 2
            }
            throw AgentControlError.failed("Unable to compress raw Codex JSONL backup.")
        }
    }

    private func directorySize(_ url: URL) throws -> Int64 {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return 0 }
        guard isDirectory.boolValue else { return try fileSize(url) }
        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            total += try fileSize(fileURL)
        }
        return total
    }

    private func fileSize(_ url: URL) throws -> Int64 {
        let attributes = try fileManager.attributesOfItem(atPath: url.path)
        return (attributes[.size] as? NSNumber)?.int64Value ?? 0
    }

    private func roleName(for item: AgentConversationItem) -> String {
        switch item.kind {
        case .user:
            return "User"
        case .assistant:
            return "Assistant"
        case .thinking:
            return "Thinking"
        case .tool:
            return "Tool"
        case .interrupted:
            return "Interrupted"
        }
    }

    private func timestampFileComponent(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }

    private func iso8601String(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    private func relativePath(for fileURL: URL, rootURL: URL) -> String {
        let rootPath = rootURL.standardizedFileURL.path
        let filePath = fileURL.standardizedFileURL.path
        guard filePath.hasPrefix(rootPath + "/") else { return fileURL.lastPathComponent }
        return String(filePath.dropFirst(rootPath.count + 1))
    }

    private func safeFileComponent(_ value: String) -> String {
        let invalidCharacters = CharacterSet(charactersIn: "/\\?%*|\"<>:\n\r\t")
        let sanitized = value.unicodeScalars.map { scalar -> Character in
            invalidCharacters.contains(scalar) ? "-" : Character(scalar)
        }
        let collapsed = String(sanitized)
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = trimmedNonEmpty(collapsed) ?? "codex-session"
        return String(fallback.prefix(96))
    }

    private func trimmedNonEmpty(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func moveToTrash(_ url: URL, fileManager: FileManager) throws {
        #if os(macOS)
        var resultingURL: NSURL?
        try fileManager.trashItem(at: url, resultingItemURL: &resultingURL)
        #else
        throw AgentControlError.failed("Safe backup cleanup is only available on macOS.")
        #endif
    }
}

private struct SessionBackupWriteResult {
    let manifest: CodexConversationBackupSessionManifest
    let filesWritten: Int
    let didWriteRawBlob: Bool
    let didReuseRawBlob: Bool
}

private struct DesktopSessionIndexLine: Encodable {
    let id: String
    let threadName: String
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case threadName = "thread_name"
        case updatedAt = "updated_at"
    }
}

private struct RestoredSessionMetadata {
    let id: String
    let title: String
    let cwd: String
    let rolloutPath: String
    let createdAt: Date
    let updatedAt: Date
    var source: String
    var modelProvider: String
    var cliVersion: String
    var firstUserMessage: String
    var memoryMode: String
    var model: String?
    var reasoningEffort: String?
    var agentPath: String?
    var threadSource: String
    var preview: String
}

private struct SQLiteColumn {
    let name: String
    let notNull: Bool
    let hasDefault: Bool
}

private enum SQLiteValue {
    case integer(Int64)
    case text(String)
    case null
}

private struct RestoreSafetyBackup {
    let codexHomeURL: URL
    let fileManager: FileManager
    let timestamp: String
    private(set) var createdBackupURL: URL?
    private var copiedPaths = Set<String>()

    init(codexHomeURL: URL, fileManager: FileManager, timestamp: String) {
        self.codexHomeURL = codexHomeURL
        self.fileManager = fileManager
        self.timestamp = timestamp
        self.createdBackupURL = nil
        self.copiedPaths = []
    }

    mutating func copyIfExists(_ url: URL) throws {
        guard fileManager.fileExists(atPath: url.path),
              !copiedPaths.contains(url.standardizedFileURL.path) else {
            return
        }
        let backupURL = try ensureBackupURL()
        let target = backupURL
            .appendingPathComponent("state", isDirectory: true)
            .appendingPathComponent(url.lastPathComponent, isDirectory: false)
        try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fileManager.copyItem(at: url, to: uniqueURL(for: target))
        copiedPaths.insert(url.standardizedFileURL.path)
    }

    mutating func moveIntoBackup(_ url: URL, label: String) throws {
        guard fileManager.fileExists(atPath: url.path) else { return }
        let backupURL = try ensureBackupURL()
        let target = backupURL
            .appendingPathComponent(label, isDirectory: true)
            .appendingPathComponent(url.lastPathComponent, isDirectory: false)
        try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fileManager.moveItem(at: url, to: uniqueURL(for: target))
    }

    private mutating func ensureBackupURL() throws -> URL {
        if let createdBackupURL {
            return createdBackupURL
        }
        let root = codexHomeURL
            .appendingPathComponent("manual-backups", isDirectory: true)
            .appendingPathComponent("agentcontrol-restore-\(timestamp)", isDirectory: true)
        var candidate = root
        var suffix = 2
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = URL(fileURLWithPath: "\(root.path)-\(suffix)", isDirectory: true)
            suffix += 1
        }
        try fileManager.createDirectory(at: candidate, withIntermediateDirectories: true)
        createdBackupURL = candidate
        return candidate
    }

    private func uniqueURL(for url: URL) -> URL {
        guard fileManager.fileExists(atPath: url.path) else { return url }
        let directory = url.deletingLastPathComponent()
        let stem = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var suffix = 2
        while true {
            let name = ext.isEmpty ? "\(stem)-\(suffix)" : "\(stem)-\(suffix).\(ext)"
            let candidate = directory.appendingPathComponent(name, isDirectory: false)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
            suffix += 1
        }
    }
}

private struct CodexConversationBackupSnapshotRecord {
    let snapshotURL: URL
    let manifestURL: URL
    let generatedAt: Date
    let scope: String
    let sessionCount: Int
    let scopeIdentities: [String]
    let referencedBlobPaths: [String]
}

private struct CodexConversationBackupManifest: Codable {
    let schemaVersion: Int
    let generatedAt: Date
    let scope: String
    let sessionCount: Int
    let sessions: [CodexConversationBackupSessionManifest]

    init(
        generatedAt: Date,
        scope: String,
        sessionCount: Int,
        sessions: [CodexConversationBackupSessionManifest]
    ) {
        self.schemaVersion = 1
        self.generatedAt = generatedAt
        self.scope = scope
        self.sessionCount = sessionCount
        self.sessions = sessions
    }
}

private struct CodexConversationBackupSessionManifest: Codable {
    let id: String
    let title: String
    let cwd: String
    let projectName: String
    let phase: String
    let createdAt: Date
    let lastActivity: Date
    let conversationItemCount: Int
    let sourceJSONLPath: String
    let markdownPath: String
    let metadataPath: String
    let rawJSONLPath: String?
    let rawJSONLSHA256: String?
    let rawJSONLByteCount: Int?
    let rawJSONLCompression: String?
}

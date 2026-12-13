import AgentControlCore
import AgentControlTelegram
import Foundation

public enum AgentControlHeadlessService: String, CaseIterable, Sendable {
    case lan
    case telegram
}

public struct AgentControlCLIConfigUpdate: Sendable {
    public var runtimeMode: String?
    public var codexExecutablePath: String?
    public var codexAppServerEndpoint: String?
    public var codexModel: String?
    public var codexReasoningEffort: String?
    public var codexFullAuto: Bool?
    public var codexSkipGitRepoCheck: Bool?
    public var telegramAllowedUsers: String?
    public var telegramMessageLanguage: String?
    public var telegramSilentNotifications: Bool?

    public init(
        runtimeMode: String? = nil,
        codexExecutablePath: String? = nil,
        codexAppServerEndpoint: String? = nil,
        codexModel: String? = nil,
        codexReasoningEffort: String? = nil,
        codexFullAuto: Bool? = nil,
        codexSkipGitRepoCheck: Bool? = nil,
        telegramAllowedUsers: String? = nil,
        telegramMessageLanguage: String? = nil,
        telegramSilentNotifications: Bool? = nil
    ) {
        self.runtimeMode = runtimeMode
        self.codexExecutablePath = codexExecutablePath
        self.codexAppServerEndpoint = codexAppServerEndpoint
        self.codexModel = codexModel
        self.codexReasoningEffort = codexReasoningEffort
        self.codexFullAuto = codexFullAuto
        self.codexSkipGitRepoCheck = codexSkipGitRepoCheck
        self.telegramAllowedUsers = telegramAllowedUsers
        self.telegramMessageLanguage = telegramMessageLanguage
        self.telegramSilentNotifications = telegramSilentNotifications
    }
}

public struct AgentControlCLIStatus: Sendable {
    public let defaultsSuiteName: String
    public let applicationSupportPath: String
    public let codexRuntimeMode: String
    public let codexExecutablePath: String
    public let codexAppServerEndpoint: String
    public let codexModel: String
    public let codexReasoningEffort: String
    public let codexFullAuto: Bool
    public let codexSkipGitRepoCheck: Bool
    public let hasCodexAppServerToken: Bool
    public let lanEnabled: Bool
    public let gatewayStatus: String
    public let gatewayURL: String
    public let pairingCode: String?
    public let telegramEnabled: Bool
    public let telegramStatus: String
    public let hasTelegramToken: Bool
    public let telegramAllowedUsers: [String]
    public let telegramMessageLanguage: String
    public let telegramSilentNotifications: Bool
    public let workspaceCount: Int
    public let sessionCount: Int
    public let backupFeatureEnabled: Bool
    public let backupDestinationPath: String
    public let backupAutomationMode: String
    public let backupScope: String
    public let backupScopeSessionID: String
    public let backupScopeProjectPath: String
    public let backupIntervalMinutes: Int
    public let backupScheduleText: String
    public let backupScheduleInterval: Int
    public let backupScheduleUnit: String
    public let backupScheduleTime: String
    public let backupScheduleYear: Int
    public let backupScheduleWeekday: Int
    public let backupScheduleMonthDay: Int
    public let backupScheduleYearMonth: Int
    public let backupScheduleYearDay: Int
    public let backupIncludeRawJSONL: Bool
    public let backupRetentionEnabled: Bool
    public let backupRetentionDays: Int
    public let backupRetentionMaxSessionSnapshots: Int
    public let backupRetentionMaxProjectSnapshots: Int
    public let backupRetentionMaxAllSnapshots: Int
    public let backupRetentionMaxSizeBytes: Int64
    public let backupLastSummary: String
    public let backupStorageSnapshotCount: Int
    public let backupStorageRawBlobCount: Int
    public let backupStorageTotalBytes: Int64
    public let latestDeliverySummary: String
}

public struct AgentControlCLIBackupConfigUpdate: Sendable {
    public var enabled: Bool?
    public var destinationPath: String?
    public var automationMode: String?
    public var scope: String?
    public var scopeSessionID: String?
    public var scopeSessionIDs: [String]?
    public var scopeProjectPath: String?
    public var scopeProjectPaths: [String]?
    public var intervalMinutes: Int?
    public var scheduleText: String?
    public var scheduleInterval: Int?
    public var scheduleUnit: String?
    public var scheduleTime: String?
    public var scheduleYear: Int?
    public var scheduleWeekday: String?
    public var scheduleMonthDay: Int?
    public var scheduleYearMonth: Int?
    public var scheduleYearDay: Int?
    public var includeRawJSONL: Bool?
    public var retentionEnabled: Bool?
    public var retentionDays: Int?
    public var retentionMaxSessionSnapshots: Int?
    public var retentionMaxProjectSnapshots: Int?
    public var retentionMaxAllSnapshots: Int?
    public var retentionMaxSizeGigabytes: Int?

    public init(
        enabled: Bool? = nil,
        destinationPath: String? = nil,
        automationMode: String? = nil,
        scope: String? = nil,
        scopeSessionID: String? = nil,
        scopeSessionIDs: [String]? = nil,
        scopeProjectPath: String? = nil,
        scopeProjectPaths: [String]? = nil,
        intervalMinutes: Int? = nil,
        scheduleText: String? = nil,
        scheduleInterval: Int? = nil,
        scheduleUnit: String? = nil,
        scheduleTime: String? = nil,
        scheduleYear: Int? = nil,
        scheduleWeekday: String? = nil,
        scheduleMonthDay: Int? = nil,
        scheduleYearMonth: Int? = nil,
        scheduleYearDay: Int? = nil,
        includeRawJSONL: Bool? = nil,
        retentionEnabled: Bool? = nil,
        retentionDays: Int? = nil,
        retentionMaxSessionSnapshots: Int? = nil,
        retentionMaxProjectSnapshots: Int? = nil,
        retentionMaxAllSnapshots: Int? = nil,
        retentionMaxSizeGigabytes: Int? = nil
    ) {
        self.enabled = enabled
        self.destinationPath = destinationPath
        self.automationMode = automationMode
        self.scope = scope
        self.scopeSessionID = scopeSessionID
        self.scopeSessionIDs = scopeSessionIDs
        self.scopeProjectPath = scopeProjectPath
        self.scopeProjectPaths = scopeProjectPaths
        self.intervalMinutes = intervalMinutes
        self.scheduleText = scheduleText
        self.scheduleInterval = scheduleInterval
        self.scheduleUnit = scheduleUnit
        self.scheduleTime = scheduleTime
        self.scheduleYear = scheduleYear
        self.scheduleWeekday = scheduleWeekday
        self.scheduleMonthDay = scheduleMonthDay
        self.scheduleYearMonth = scheduleYearMonth
        self.scheduleYearDay = scheduleYearDay
        self.includeRawJSONL = includeRawJSONL
        self.retentionEnabled = retentionEnabled
        self.retentionDays = retentionDays
        self.retentionMaxSessionSnapshots = retentionMaxSessionSnapshots
        self.retentionMaxProjectSnapshots = retentionMaxProjectSnapshots
        self.retentionMaxAllSnapshots = retentionMaxAllSnapshots
        self.retentionMaxSizeGigabytes = retentionMaxSizeGigabytes
    }
}

public struct AgentControlCLIBackupStatus: Sendable {
    public let enabled: Bool
    public let destinationPath: String
    public let automationMode: String
    public let scope: String
    public let scopeSessionID: String
    public let scopeProjectPath: String
    public let intervalMinutes: Int
    public let scheduleText: String
    public let scheduleInterval: Int
    public let scheduleUnit: String
    public let scheduleTime: String
    public let scheduleYear: Int
    public let scheduleWeekday: Int
    public let scheduleMonthDay: Int
    public let scheduleYearMonth: Int
    public let scheduleYearDay: Int
    public let includeRawJSONL: Bool
    public let retentionEnabled: Bool
    public let retentionDays: Int
    public let retentionMaxSessionSnapshots: Int
    public let retentionMaxProjectSnapshots: Int
    public let retentionMaxAllSnapshots: Int
    public let retentionMaxSizeBytes: Int64
    public let storageSnapshotCount: Int
    public let storageRawBlobCount: Int
    public let storageTotalBytes: Int64
    public let lastSummary: String
}

public struct AgentControlCLIBackupPruneStatus: Sendable {
    public let dryRun: Bool
    public let snapshotsScanned: Int
    public let snapshotsSelected: Int
    public let rawBlobsSelected: Int
    public let bytesBefore: Int64
    public let bytesSelected: Int64
    public let bytesAfterEstimate: Int64
    public let selectedPaths: [String]
}

public struct AgentControlCLIBackupSnapshotStatus: Sendable {
    public let generatedAt: Date
    public let scope: String
    public let sessionCount: Int
    public let snapshotPath: String
    public let manifestPath: String
}

public struct AgentControlLogSummary: Sendable {
    public let timestamp: Date
    public let level: String
    public let source: String
    public let category: String
    public let message: String
    public let detail: String
}

public enum AgentControlCLIControllerError: LocalizedError {
    case invalidRuntimeMode(String)
    case invalidReasoningEffort(String)
    case invalidTelegramLanguage(String)
    case invalidBackupMode(String)
    case invalidBackupScope(String)
    case invalidBackupInterval(Int)
    case invalidBackupSchedule(String)
    case invalidBackupScheduleInterval(Int, String, Int)
    case invalidBackupScheduleUnit(String)
    case invalidBackupScheduleTime(String)
    case invalidBackupScheduleYear(Int)
    case invalidBackupScheduleWeekday(String)
    case invalidBackupScheduleDay(Int)
    case invalidBackupScheduleMonth(Int)
    case missingPrompt
    case missingMessage

    public var errorDescription: String? {
        switch self {
        case .invalidRuntimeMode(let value):
            return "Invalid runtime mode: \(value). Use app-server or exec."
        case .invalidReasoningEffort(let value):
            return "Invalid reasoning effort: \(value). Use low, medium, high, or xhigh."
        case .invalidTelegramLanguage(let value):
            return "Invalid Telegram language: \(value). Use en or zh-Hans."
        case .invalidBackupMode(let value):
            return "Invalid backup mode: \(value). Use off, interval, or on-completion."
        case .invalidBackupScope(let value):
            return "Invalid backup scope: \(value). Use all, session, or project."
        case .invalidBackupInterval(let value):
            return "Invalid backup interval: \(value). Use a value from \(BackupScheduleParser.minimumMinutes) to \(BackupScheduleParser.maximumMinutes) minutes."
        case .invalidBackupSchedule(let value):
            return "Invalid backup schedule: \(value). Try daily, weekly, monthly, yearly, every 2 months, 每天, 每周, 每月, 每年, or 每 60 分钟."
        case .invalidBackupScheduleInterval(let value, let unit, let maximum):
            return "Invalid backup schedule interval: \(value). Use a value from 1 to \(maximum) for unit \(unit)."
        case .invalidBackupScheduleUnit(let value):
            return "Invalid backup schedule unit: \(value). Use minute, hour, day, week, month, or year."
        case .invalidBackupScheduleTime(let value):
            return "Invalid backup schedule time: \(value). Use HH:mm, for example 09:30."
        case .invalidBackupScheduleYear(let value):
            return "Invalid backup schedule year: \(value). Use a value from 1970 to 9999."
        case .invalidBackupScheduleWeekday(let value):
            return "Invalid backup schedule weekday: \(value). Use 1-7, monday, tuesday, 周一, 周二, etc."
        case .invalidBackupScheduleDay(let value):
            return "Invalid backup schedule day: \(value). Use 1-31."
        case .invalidBackupScheduleMonth(let value):
            return "Invalid backup schedule month: \(value). Use 1-12."
        case .missingPrompt:
            return "Prompt is required."
        case .missingMessage:
            return "Message text is required."
        }
    }
}

@MainActor
public final class AgentControlCommandLineController {
    private let model: AgentControlAppModel
    private let defaults: UserDefaults

    public convenience init() {
        self.init(model: AgentControlAppModel(), defaults: AgentControlMacStorage.sharedDefaults)
    }

    init(model: AgentControlAppModel, defaults: UserDefaults = AgentControlMacStorage.sharedDefaults) {
        self.model = model
        self.defaults = defaults
    }

    public func status(refreshFirst: Bool = true) async -> AgentControlCLIStatus {
        if refreshFirst {
            await model.refresh()
        }
        model.refreshBackupStorageStatsForCurrentDestination()
        return makeStatus()
    }

    public func updateConfiguration(_ update: AgentControlCLIConfigUpdate) async throws -> AgentControlCLIStatus {
        if let runtimeMode = update.runtimeMode {
            guard let mode = parseRuntimeMode(runtimeMode) else {
                throw AgentControlCLIControllerError.invalidRuntimeMode(runtimeMode)
            }
            model.codexRuntimeMode = mode
        }
        if let codexExecutablePath = update.codexExecutablePath {
            model.codexExecutablePath = codexExecutablePath
        }
        if let codexAppServerEndpoint = update.codexAppServerEndpoint {
            model.codexAppServerEndpoint = codexAppServerEndpoint
        }
        if let codexModel = update.codexModel {
            model.codexModel = codexModel
        }
        if let codexReasoningEffort = update.codexReasoningEffort {
            let normalized = CodexRuntimeConfiguration.normalizedReasoningEffort(codexReasoningEffort)
            guard normalized == codexReasoningEffort else {
                throw AgentControlCLIControllerError.invalidReasoningEffort(codexReasoningEffort)
            }
            model.codexReasoningEffort = normalized
        }
        if let codexFullAuto = update.codexFullAuto {
            model.codexFullAuto = codexFullAuto
        }
        if let codexSkipGitRepoCheck = update.codexSkipGitRepoCheck {
            model.codexSkipGitRepoCheck = codexSkipGitRepoCheck
        }
        if let telegramAllowedUsers = update.telegramAllowedUsers {
            model.telegramAllowedUsers = telegramAllowedUsers
        }
        if let telegramMessageLanguage = update.telegramMessageLanguage {
            guard TelegramMessageLanguage(rawValue: telegramMessageLanguage) != nil else {
                throw AgentControlCLIControllerError.invalidTelegramLanguage(telegramMessageLanguage)
            }
            model.telegramMessageLanguage = telegramMessageLanguage
        }
        if let telegramSilentNotifications = update.telegramSilentNotifications {
            model.telegramSilentNotifications = telegramSilentNotifications
        }
        await model.refresh()
        return makeStatus()
    }

    public func saveToken(kind: String, token: String) async throws -> AgentControlCLIStatus {
        switch normalizedTokenKind(kind) {
        case "telegram":
            model.telegramToken = token
            await model.saveTelegramToken()
        case "codex-app-server":
            model.codexAppServerToken = token
            await model.saveCodexAppServerToken()
        default:
            throw AgentControlError.badRequest("Unknown token kind: \(kind)")
        }
        return await status(refreshFirst: false)
    }

    public func clearToken(kind: String) async throws -> AgentControlCLIStatus {
        switch normalizedTokenKind(kind) {
        case "telegram":
            await model.clearTelegramToken()
        case "codex-app-server":
            await model.clearCodexAppServerToken()
        default:
            throw AgentControlError.badRequest("Unknown token kind: \(kind)")
        }
        return await status(refreshFirst: false)
    }

    public func run(services: Set<AgentControlHeadlessService>) async -> AgentControlCLIStatus {
        await model.bootstrapIfNeeded()
        if services.contains(.lan), !model.isGatewayRunning {
            await model.startGateway()
        }
        if services.contains(.telegram), !model.isTelegramRunning {
            await model.toggleTelegram()
        }
        return makeStatus()
    }

    public func stop(_ services: Set<AgentControlHeadlessService>) async -> AgentControlCLIStatus {
        if services.contains(.lan), model.isGatewayRunning {
            model.stopGateway()
        }
        if services.contains(.telegram), model.isTelegramRunning {
            await model.toggleTelegram()
        }
        await model.refresh()
        return makeStatus()
    }

    public func startPairingWindow() async -> AgentControlCLIStatus {
        await model.startPairingWindow()
        return makeStatus()
    }

    public func listSessions() async throws -> [AgentSession] {
        await model.bootstrapIfNeeded()
        await model.refresh()
        return model.sessions
    }

    public func startSession(
        cwd: String,
        prompt: String,
        waitForCompletion: Bool
    ) async throws -> AgentSession {
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPrompt.isEmpty else {
            throw AgentControlCLIControllerError.missingPrompt
        }

        await model.bootstrapIfNeeded()
        await model.addWorkspace(path: cwd)
        let session = try await model.startSession(cwd: cwd, prompt: trimmedPrompt, source: "CLI")
        if waitForCompletion {
            return try await waitForSessionToSettle(session.id)
        }
        return session
    }

    public func sendMessage(
        sessionID: String,
        message: String,
        waitForCompletion: Bool
    ) async throws -> AgentSession {
        let trimmedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedMessage.isEmpty else {
            throw AgentControlCLIControllerError.missingMessage
        }

        await model.bootstrapIfNeeded()
        let session = try await model.sendMessage(sessionID: sessionID, text: trimmedMessage, source: "CLI")
        if waitForCompletion {
            return try await waitForSessionToSettle(session.id)
        }
        return session
    }

    public func backupStatus() -> AgentControlCLIBackupStatus {
        model.refreshBackupStorageStatsForCurrentDestination()
        return makeBackupStatus()
    }

    public func updateBackupConfiguration(
        _ update: AgentControlCLIBackupConfigUpdate
    ) throws -> AgentControlCLIBackupStatus {
        if let enabled = update.enabled {
            model.backupFeatureEnabled = enabled
        }

        if let destinationPath = update.destinationPath {
            let trimmed = destinationPath.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                throw AgentControlError.badRequest("Backup destination path is required.")
            }
            model.backupDestinationPath = trimmed
            defaults.removeObject(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupDestinationBookmark)
        }

        if let automationMode = update.automationMode {
            guard let mode = AgentControlBackupAutomationMode(cliValue: automationMode) else {
                throw AgentControlCLIControllerError.invalidBackupMode(automationMode)
            }
            model.backupAutomationMode = mode
        }

        if let scope = update.scope {
            guard let scopeSelection = AgentControlBackupScopeSelection(cliValue: scope) else {
                throw AgentControlCLIControllerError.invalidBackupScope(scope)
            }
            model.backupScopeSelection = scopeSelection
        }

        if update.scopeSessionID != nil || update.scopeSessionIDs != nil {
            let rawValues = (update.scopeSessionIDs ?? []) + splitScopeValues(update.scopeSessionID)
            model.backupScopeSessionIDs = Set(rawValues.compactMap(Self.nonEmpty))
        }

        if update.scopeProjectPath != nil || update.scopeProjectPaths != nil {
            let rawValues = (update.scopeProjectPaths ?? []) + splitScopeValues(update.scopeProjectPath)
            model.backupScopeProjectPaths = Set(rawValues.compactMap(Self.normalizedNonEmptyProjectPath))
        }

        if let intervalMinutes = update.intervalMinutes {
            guard (BackupScheduleParser.minimumMinutes...BackupScheduleParser.maximumMinutes).contains(intervalMinutes) else {
                throw AgentControlCLIControllerError.invalidBackupInterval(intervalMinutes)
            }
            let components = BackupScheduleParser.scheduleComponents(forMinutes: intervalMinutes)
            model.backupScheduleUnit = components.unit
            model.backupScheduleInterval = components.interval
        }

        if let scheduleText = update.scheduleText {
            let trimmed = scheduleText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let schedule = BackupScheduleParser.parse(trimmed, time: model.backupScheduleTime) else {
                throw AgentControlCLIControllerError.invalidBackupSchedule(scheduleText)
            }
            model.backupScheduleUnit = schedule.unit
            model.backupScheduleInterval = schedule.interval
        }

        if let scheduleUnit = update.scheduleUnit {
            guard let unit = BackupScheduleUnit(cliValue: scheduleUnit) else {
                throw AgentControlCLIControllerError.invalidBackupScheduleUnit(scheduleUnit)
            }
            model.backupScheduleUnit = unit
        }

        if let scheduleInterval = update.scheduleInterval {
            guard (BackupScheduleParser.minimumInterval...BackupScheduleParser.maxInterval(for: model.backupScheduleUnit)).contains(scheduleInterval) else {
                throw AgentControlCLIControllerError.invalidBackupScheduleInterval(
                    scheduleInterval,
                    model.backupScheduleUnit.rawValue,
                    BackupScheduleParser.maxInterval(for: model.backupScheduleUnit)
                )
            }
            model.backupScheduleInterval = scheduleInterval
        }

        if let scheduleTime = update.scheduleTime {
            guard let time = BackupScheduleParser.parseTime(scheduleTime) else {
                throw AgentControlCLIControllerError.invalidBackupScheduleTime(scheduleTime)
            }
            model.backupScheduleTime = time
        }

        if let scheduleWeekday = update.scheduleWeekday {
            guard let weekday = BackupScheduleParser.parseWeekday(scheduleWeekday) else {
                throw AgentControlCLIControllerError.invalidBackupScheduleWeekday(scheduleWeekday)
            }
            model.backupScheduleWeekday = weekday
        }

        if let scheduleMonthDay = update.scheduleMonthDay {
            guard (1...31).contains(scheduleMonthDay) else {
                throw AgentControlCLIControllerError.invalidBackupScheduleDay(scheduleMonthDay)
            }
            model.backupScheduleMonthDay = scheduleMonthDay
        }

        if let scheduleYearMonth = update.scheduleYearMonth {
            guard (1...12).contains(scheduleYearMonth) else {
                throw AgentControlCLIControllerError.invalidBackupScheduleMonth(scheduleYearMonth)
            }
            model.backupScheduleYearMonth = scheduleYearMonth
        }

        if let scheduleYearDay = update.scheduleYearDay {
            guard (1...BackupScheduleParser.maxDay(inMonth: model.backupScheduleYearMonth)).contains(scheduleYearDay) else {
                throw AgentControlCLIControllerError.invalidBackupScheduleDay(scheduleYearDay)
            }
            model.backupScheduleYearDay = scheduleYearDay
        }

        if let scheduleYear = update.scheduleYear {
            guard (1970...9999).contains(scheduleYear) else {
                throw AgentControlCLIControllerError.invalidBackupScheduleYear(scheduleYear)
            }
            model.backupScheduleTime = dateForYearSchedule(year: scheduleYear)
        }

        if let includeRawJSONL = update.includeRawJSONL {
            model.backupIncludeRawJSONL = includeRawJSONL
        }

        if let retentionEnabled = update.retentionEnabled {
            model.backupRetentionEnabled = retentionEnabled
        }

        if let retentionDays = update.retentionDays {
            guard retentionDays >= 1 else {
                throw AgentControlError.badRequest("Backup retention days must be at least 1.")
            }
            model.backupRetentionDays = retentionDays
        }

        if let retentionMaxSessionSnapshots = update.retentionMaxSessionSnapshots {
            guard retentionMaxSessionSnapshots >= 1 else {
                throw AgentControlError.badRequest("Session snapshot limit must be at least 1.")
            }
            model.backupRetentionMaxSessionSnapshots = retentionMaxSessionSnapshots
        }

        if let retentionMaxProjectSnapshots = update.retentionMaxProjectSnapshots {
            guard retentionMaxProjectSnapshots >= 1 else {
                throw AgentControlError.badRequest("Project snapshot limit must be at least 1.")
            }
            model.backupRetentionMaxProjectSnapshots = retentionMaxProjectSnapshots
        }

        if let retentionMaxAllSnapshots = update.retentionMaxAllSnapshots {
            guard retentionMaxAllSnapshots >= 1 else {
                throw AgentControlError.badRequest("All-conversations snapshot limit must be at least 1.")
            }
            model.backupRetentionMaxAllSnapshots = retentionMaxAllSnapshots
        }

        if let retentionMaxSizeGigabytes = update.retentionMaxSizeGigabytes {
            guard retentionMaxSizeGigabytes >= 0 else {
                throw AgentControlError.badRequest("Backup size limit must be 0 or greater.")
            }
            model.backupRetentionMaxSizeGB = retentionMaxSizeGigabytes
        }

        return makeBackupStatus()
    }

    public func backupSession(
        id: String,
        destinationPath: String? = nil,
        includeRawJSONL: Bool? = nil
    ) async throws -> CodexConversationBackupResult {
        try await model.performCodexConversationBackup(
            scope: .session(id: id),
            destinationPathOverride: destinationPath,
            includeRawOverride: includeRawJSONL,
            source: "CLI"
        )
    }

    public func backupProject(
        path: String,
        destinationPath: String? = nil,
        includeRawJSONL: Bool? = nil
    ) async throws -> CodexConversationBackupResult {
        try await model.performCodexConversationBackup(
            scope: .project(path: path),
            destinationPathOverride: destinationPath,
            includeRawOverride: includeRawJSONL,
            source: "CLI"
        )
    }

    public func backupAll(
        destinationPath: String? = nil,
        includeRawJSONL: Bool? = nil
    ) async throws -> CodexConversationBackupResult {
        try await model.performCodexConversationBackup(
            scope: .all,
            destinationPathOverride: destinationPath,
            includeRawOverride: includeRawJSONL,
            source: "CLI"
        )
    }

    public func pruneBackups(
        destinationPath: String? = nil,
        dryRun: Bool
    ) async throws -> AgentControlCLIBackupPruneStatus {
        let report = try await model.performBackupPrune(
            destinationPathOverride: destinationPath,
            dryRun: dryRun,
            source: "CLI"
        )
        return AgentControlCLIBackupPruneStatus(report)
    }

    public func restoreBackup(
        snapshotPath: String,
        destinationPath: String? = nil,
        sessionIDs: [String] = []
    ) async throws -> CodexConversationRestoreResult {
        try await model.performBackupRestore(
            snapshotPath: snapshotPath,
            destinationPathOverride: destinationPath,
            sessionIDs: sessionIDs,
            source: "CLI"
        )
    }

    public func listBackupSnapshots() -> [AgentControlCLIBackupSnapshotStatus] {
        model.refreshBackupStorageStatsForCurrentDestination()
        return model.backupSnapshotSummaries.map(AgentControlCLIBackupSnapshotStatus.init)
    }

    public func recentLogs(limit: Int) async -> [AgentControlLogSummary] {
        await model.refreshLogs()
        return model.logEntries.prefix(max(0, limit)).map { entry in
            AgentControlLogSummary(
                timestamp: entry.timestamp,
                level: entry.level.rawValue,
                source: entry.source,
                category: entry.category,
                message: entry.message,
                detail: entry.detail
            )
        }
    }

    public func waitUntilInterrupted() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 3_600_000_000_000)
        }
    }

    private func waitForSessionToSettle(_ sessionID: String) async throws -> AgentSession {
        while true {
            await model.refresh()
            if let session = model.sessions.first(where: { $0.id == sessionID }),
               !session.phase.isActive {
                return session
            }
            try await Task.sleep(nanoseconds: 700_000_000)
        }
    }

    private func makeStatus() -> AgentControlCLIStatus {
        AgentControlCLIStatus(
            defaultsSuiteName: AgentControlMacStorage.defaultsSuiteName,
            applicationSupportPath: AgentControlMacStorage.applicationSupportURL().path,
            codexRuntimeMode: displayRuntimeMode(model.codexRuntimeMode),
            codexExecutablePath: model.codexExecutablePath,
            codexAppServerEndpoint: model.codexAppServerEndpoint,
            codexModel: model.codexModel,
            codexReasoningEffort: model.codexReasoningEffort,
            codexFullAuto: model.codexFullAuto,
            codexSkipGitRepoCheck: model.codexSkipGitRepoCheck,
            hasCodexAppServerToken: model.hasCodexAppServerToken,
            lanEnabled: defaults.bool(forKey: AgentControlMacStorage.DefaultsKeys.lanEnabled),
            gatewayStatus: AppFormatters.gatewayStatusText(model.gatewayStatus),
            gatewayURL: model.gatewayURL,
            pairingCode: model.pairingCode,
            telegramEnabled: defaults.bool(forKey: AgentControlMacStorage.DefaultsKeys.telegramEnabled),
            telegramStatus: AppFormatters.telegramStatusText(model.telegramStatus),
            hasTelegramToken: model.hasTelegramToken,
            telegramAllowedUsers: model.parsedAllowedTelegramUsers(),
            telegramMessageLanguage: model.telegramMessageLanguage,
            telegramSilentNotifications: model.telegramSilentNotifications,
            workspaceCount: model.workspaces.count,
            sessionCount: model.sessions.count,
            backupFeatureEnabled: model.backupFeatureEnabled,
            backupDestinationPath: model.backupDestinationPath,
            backupAutomationMode: model.backupAutomationMode.cliValue,
            backupScope: model.backupScopeSelection.cliValue,
            backupScopeSessionID: model.backupScopeSessionIDs.sorted().joined(separator: ","),
            backupScopeProjectPath: model.backupScopeProjectPaths.sorted().joined(separator: ","),
            backupIntervalMinutes: model.backupIntervalMinutes,
            backupScheduleText: model.backupScheduleText,
            backupScheduleInterval: model.backupScheduleInterval,
            backupScheduleUnit: model.backupScheduleUnit.rawValue,
            backupScheduleTime: BackupScheduleParser.timeString(for: model.backupScheduleTime),
            backupScheduleYear: model.backupScheduleYear,
            backupScheduleWeekday: model.backupScheduleWeekday,
            backupScheduleMonthDay: model.backupScheduleMonthDay,
            backupScheduleYearMonth: model.backupScheduleYearMonth,
            backupScheduleYearDay: model.backupScheduleYearDay,
            backupIncludeRawJSONL: model.backupIncludeRawJSONL,
            backupRetentionEnabled: model.backupRetentionEnabled,
            backupRetentionDays: model.backupRetentionDays,
            backupRetentionMaxSessionSnapshots: model.backupRetentionMaxSessionSnapshots,
            backupRetentionMaxProjectSnapshots: model.backupRetentionMaxProjectSnapshots,
            backupRetentionMaxAllSnapshots: model.backupRetentionMaxAllSnapshots,
            backupRetentionMaxSizeBytes: model.backupRetentionMaxSizeBytes,
            backupLastSummary: model.backupLastSummary,
            backupStorageSnapshotCount: model.backupStorageStats.snapshotCount,
            backupStorageRawBlobCount: model.backupStorageStats.rawBlobCount,
            backupStorageTotalBytes: model.backupStorageStats.totalBytes,
            latestDeliverySummary: model.telegramLastDeliverySummary
        )
    }

    private func makeBackupStatus() -> AgentControlCLIBackupStatus {
        AgentControlCLIBackupStatus(
            enabled: model.backupFeatureEnabled,
            destinationPath: model.backupDestinationPath,
            automationMode: model.backupAutomationMode.cliValue,
            scope: model.backupScopeSelection.cliValue,
            scopeSessionID: model.backupScopeSessionIDs.sorted().joined(separator: ","),
            scopeProjectPath: model.backupScopeProjectPaths.sorted().joined(separator: ","),
            intervalMinutes: model.backupIntervalMinutes,
            scheduleText: model.backupScheduleText,
            scheduleInterval: model.backupScheduleInterval,
            scheduleUnit: model.backupScheduleUnit.rawValue,
            scheduleTime: BackupScheduleParser.timeString(for: model.backupScheduleTime),
            scheduleYear: model.backupScheduleYear,
            scheduleWeekday: model.backupScheduleWeekday,
            scheduleMonthDay: model.backupScheduleMonthDay,
            scheduleYearMonth: model.backupScheduleYearMonth,
            scheduleYearDay: model.backupScheduleYearDay,
            includeRawJSONL: model.backupIncludeRawJSONL,
            retentionEnabled: model.backupRetentionEnabled,
            retentionDays: model.backupRetentionDays,
            retentionMaxSessionSnapshots: model.backupRetentionMaxSessionSnapshots,
            retentionMaxProjectSnapshots: model.backupRetentionMaxProjectSnapshots,
            retentionMaxAllSnapshots: model.backupRetentionMaxAllSnapshots,
            retentionMaxSizeBytes: model.backupRetentionMaxSizeBytes,
            storageSnapshotCount: model.backupStorageStats.snapshotCount,
            storageRawBlobCount: model.backupStorageStats.rawBlobCount,
            storageTotalBytes: model.backupStorageStats.totalBytes,
            lastSummary: model.backupLastSummary
        )
    }

    private func dateForYearSchedule(year: Int) -> Date {
        let calendar = Calendar.current
        let timeComponents = calendar.dateComponents([.hour, .minute], from: model.backupScheduleTime)
        var day = model.backupScheduleYearDay
        while day >= 1 {
            var components = DateComponents()
            components.year = year
            components.month = model.backupScheduleYearMonth
            components.day = day
            components.hour = timeComponents.hour ?? 9
            components.minute = timeComponents.minute ?? 0
            components.second = 0
            components.nanosecond = 0
            if let date = calendar.date(from: components) {
                let resolved = calendar.dateComponents([.year, .month, .day], from: date)
                if resolved.year == year,
                   resolved.month == model.backupScheduleYearMonth,
                   resolved.day == day {
                    return date
                }
            }
            day -= 1
        }
        return model.backupScheduleTime
    }

    private func splitScopeValues(_ value: String?) -> [String] {
        guard let value else { return [] }
        return value.split(separator: ",").map(String.init)
    }

    private static func nonEmpty(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func normalizedNonEmptyProjectPath(_ value: String?) -> String? {
        guard let value = nonEmpty(value) else { return nil }
        return CodexSessionIndex.normalizedWorkspacePath(value)
    }

    private func normalizedTokenKind(_ kind: String) -> String {
        let normalized = kind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "codex", "app-server", "codex-appserver", "codex-app-server":
            return "codex-app-server"
        default:
            return normalized
        }
    }

    private func parseRuntimeMode(_ value: String) -> CodexRuntimeMode? {
        switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "exec", "cli":
            return .exec
        case "app-server", "appserver":
            return .appServer
        default:
            return nil
        }
    }

    private func displayRuntimeMode(_ mode: CodexRuntimeMode) -> String {
        switch mode {
        case .exec:
            return "exec"
        case .appServer:
            return "app-server"
        }
    }
}

private extension AgentControlCLIBackupPruneStatus {
    init(_ report: CodexConversationBackupPruneReport) {
        self.init(
            dryRun: report.dryRun,
            snapshotsScanned: report.snapshotsScanned,
            snapshotsSelected: report.snapshotsSelected,
            rawBlobsSelected: report.rawBlobsSelected,
            bytesBefore: report.bytesBefore,
            bytesSelected: report.bytesSelected,
            bytesAfterEstimate: report.bytesAfterEstimate,
            selectedPaths: report.selectedPaths
        )
    }
}

private extension AgentControlCLIBackupSnapshotStatus {
    init(_ snapshot: CodexConversationBackupSnapshotSummary) {
        self.init(
            generatedAt: snapshot.generatedAt,
            scope: snapshot.scope,
            sessionCount: snapshot.sessionCount,
            snapshotPath: snapshot.snapshotPath,
            manifestPath: snapshot.manifestPath
        )
    }
}

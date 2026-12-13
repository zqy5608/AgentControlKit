import AgentControlCore
import AgentControlCodex
import AgentControlGitSafety
import AgentControlLAN
import AgentControlTelegram
import AppKit
import Foundation

struct AgentControlBackupProjectOption: Identifiable, Equatable {
    let path: String
    let displayName: String

    var id: String { path }
}

@MainActor
public final class AgentControlAppModel: ObservableObject {
    @Published var selectedSection: AppSection? = .dashboard
    @Published var selectedSessionID: String?
    @Published var selectedWorkspacePath: String = ""
    @Published var draftPrompt: String = ""
    @Published var draftMessage: String = ""
    @Published var codexRuntimeMode: CodexRuntimeMode {
        didSet {
            defaults.set(codexRuntimeMode.rawValue, forKey: DefaultsKeys.codexRuntimeMode)
            updateCodexConfiguration()
        }
    }
    @Published var codexExecutablePath: String {
        didSet {
            defaults.set(codexExecutablePath, forKey: DefaultsKeys.codexExecutablePath)
            updateCodexConfiguration()
        }
    }
    @Published var codexAppServerEndpoint: String {
        didSet {
            defaults.set(codexAppServerEndpoint, forKey: DefaultsKeys.codexAppServerEndpoint)
            updateCodexConfiguration()
        }
    }
    @Published var codexAppServerToken: String = ""
    @Published var codexModel: String {
        didSet {
            defaults.set(codexModel, forKey: DefaultsKeys.codexModel)
            defaults.set(DefaultsKeys.currentCodexModelDefaultVersion, forKey: DefaultsKeys.codexModelDefaultVersion)
            updateCodexConfiguration()
        }
    }
    @Published var codexReasoningEffort: String {
        didSet {
            defaults.set(codexReasoningEffort, forKey: DefaultsKeys.codexReasoningEffort)
            updateCodexConfiguration()
        }
    }
    @Published var codexFullAuto: Bool {
        didSet {
            defaults.set(codexFullAuto, forKey: DefaultsKeys.codexFullAuto)
            updateCodexConfiguration()
        }
    }
    @Published var codexSkipGitRepoCheck: Bool {
        didSet {
            defaults.set(codexSkipGitRepoCheck, forKey: DefaultsKeys.codexSkipGitRepoCheck)
            updateCodexConfiguration()
        }
    }
    @Published var showDockIcon: Bool {
        didSet {
            defaults.set(showDockIcon, forKey: DefaultsKeys.showDockIcon)
            DockIconController.apply(showDockIcon: showDockIcon)
        }
    }
    @Published var appLanguagePreference: String {
        didSet {
            defaults.set(appLanguagePreference, forKey: DefaultsKeys.appLanguagePreference)
            applyAppLanguage()
        }
    }
    @Published private(set) var launchAtLogin: Bool
    @Published private(set) var launchAtLoginStatusKind: LoginItemStatusKind
    @Published var telegramToken: String = ""
    @Published var telegramAllowedUsers: String {
        didSet {
            defaults.set(telegramAllowedUsers, forKey: DefaultsKeys.telegramAllowedUsers)
            refreshTelegramSubscriptions(resetNoRecipientMarkers: true)
        }
    }
    @Published var telegramMessageLanguage: String {
        didSet {
            defaults.set(telegramMessageLanguage, forKey: DefaultsKeys.telegramMessageLanguage)
        }
    }
    @Published var telegramSilentNotifications: Bool {
        didSet {
            defaults.set(telegramSilentNotifications, forKey: DefaultsKeys.telegramSilentNotifications)
        }
    }
    @Published var backupDestinationPath: String {
        didSet {
            defaults.set(backupDestinationPath, forKey: DefaultsKeys.codexBackupDestinationPath)
        }
    }
    @Published var backupFeatureEnabled: Bool {
        didSet {
            defaults.set(backupFeatureEnabled, forKey: DefaultsKeys.codexBackupFeatureEnabled)
            configureBackupAutomationLoop()
        }
    }
    @Published var backupAutomationMode: AgentControlBackupAutomationMode {
        didSet {
            defaults.set(backupAutomationMode.rawValue, forKey: DefaultsKeys.codexBackupAutomationMode)
            configureBackupAutomationLoop()
        }
    }
    @Published var backupScopeSelection: AgentControlBackupScopeSelection {
        didSet {
            defaults.set(backupScopeSelection.rawValue, forKey: DefaultsKeys.codexBackupScope)
        }
    }
    @Published var backupScopeSessionIDs: Set<String> {
        didSet {
            let normalized = Set(backupScopeSessionIDs.compactMap(Self.nonEmpty))
            if normalized != backupScopeSessionIDs {
                backupScopeSessionIDs = normalized
                return
            }
            let sorted = normalized.sorted()
            defaults.set(sorted, forKey: DefaultsKeys.codexBackupScopeSessionIDs)
            defaults.set(sorted.first ?? "", forKey: DefaultsKeys.codexBackupScopeSessionID)
        }
    }
    @Published var backupScopeProjectPaths: Set<String> {
        didSet {
            let normalized = Set(backupScopeProjectPaths.compactMap(Self.normalizedNonEmptyProjectPath))
            if normalized != backupScopeProjectPaths {
                backupScopeProjectPaths = normalized
                return
            }
            let sorted = normalized.sorted()
            defaults.set(sorted, forKey: DefaultsKeys.codexBackupScopeProjectPaths)
            defaults.set(sorted.first ?? "", forKey: DefaultsKeys.codexBackupScopeProjectPath)
        }
    }
    @Published var backupIntervalMinutes: Int {
        didSet {
            let normalized = BackupScheduleParser.normalizedMinutes(backupIntervalMinutes)
            if normalized != backupIntervalMinutes {
                backupIntervalMinutes = normalized
                return
            }
            defaults.set(normalized, forKey: DefaultsKeys.codexBackupIntervalMinutes)
        }
    }
    @Published var backupScheduleInterval: Int {
        didSet {
            let normalized = BackupScheduleParser.normalizedInterval(backupScheduleInterval, unit: backupScheduleUnit)
            if normalized != backupScheduleInterval {
                backupScheduleInterval = normalized
                return
            }
            defaults.set(normalized, forKey: DefaultsKeys.codexBackupScheduleInterval)
            syncBackupScheduleIntervalText(with: normalized)
            updateBackupScheduleDerivedState()
        }
    }
    @Published var backupScheduleIntervalText: String {
        didSet {
            guard !isSyncingBackupScheduleIntervalText else { return }
            updateBackupScheduleInterval(from: backupScheduleIntervalText)
        }
    }
    @Published var backupScheduleUnit: BackupScheduleUnit {
        didSet {
            defaults.set(backupScheduleUnit.rawValue, forKey: DefaultsKeys.codexBackupScheduleUnit)
            backupScheduleInterval = BackupScheduleParser.normalizedInterval(backupScheduleInterval, unit: backupScheduleUnit)
            updateBackupScheduleDerivedState()
        }
    }
    @Published var backupScheduleTime: Date {
        didSet {
            defaults.set(backupScheduleTime, forKey: DefaultsKeys.codexBackupScheduleTime)
            syncBackupYearFieldsFromSelectedDate()
            updateBackupScheduleDerivedState()
        }
    }
    @Published var backupScheduleWeekday: Int {
        didSet {
            let normalized = BackupScheduleParser.normalizedWeekday(backupScheduleWeekday)
            if normalized != backupScheduleWeekday {
                backupScheduleWeekday = normalized
                return
            }
            defaults.set(normalized, forKey: DefaultsKeys.codexBackupScheduleWeekday)
            updateBackupScheduleDerivedState()
        }
    }
    @Published var backupScheduleMonthDay: Int {
        didSet {
            let normalized = BackupScheduleParser.normalizedMonthDay(backupScheduleMonthDay)
            if normalized != backupScheduleMonthDay {
                backupScheduleMonthDay = normalized
                return
            }
            defaults.set(normalized, forKey: DefaultsKeys.codexBackupScheduleMonthDay)
            updateBackupScheduleDerivedState()
        }
    }
    @Published var backupScheduleYearMonth: Int {
        didSet {
            let normalized = BackupScheduleParser.normalizedMonth(backupScheduleYearMonth)
            if normalized != backupScheduleYearMonth {
                backupScheduleYearMonth = normalized
                return
            }
            defaults.set(normalized, forKey: DefaultsKeys.codexBackupScheduleYearMonth)
            backupScheduleYearDay = BackupScheduleParser.normalizedYearDay(backupScheduleYearDay, month: normalized)
            updateBackupScheduleDerivedState()
        }
    }
    @Published var backupScheduleYearDay: Int {
        didSet {
            let normalized = BackupScheduleParser.normalizedYearDay(backupScheduleYearDay, month: backupScheduleYearMonth)
            if normalized != backupScheduleYearDay {
                backupScheduleYearDay = normalized
                return
            }
            defaults.set(normalized, forKey: DefaultsKeys.codexBackupScheduleYearDay)
            updateBackupScheduleDerivedState()
        }
    }
    @Published var backupScheduleText: String {
        didSet {
            defaults.set(backupScheduleText, forKey: DefaultsKeys.codexBackupScheduleText)
        }
    }
    @Published var backupIncludeRawJSONL: Bool {
        didSet {
            defaults.set(backupIncludeRawJSONL, forKey: DefaultsKeys.codexBackupIncludeRawJSONL)
        }
    }
    @Published var backupRetentionEnabled: Bool {
        didSet {
            defaults.set(backupRetentionEnabled, forKey: DefaultsKeys.codexBackupRetentionEnabled)
        }
    }
    @Published var backupRetentionDays: Int {
        didSet {
            let normalized = CodexConversationBackupRetentionPolicy.normalizedRetentionDays(backupRetentionDays)
            if normalized != backupRetentionDays {
                backupRetentionDays = normalized
                return
            }
            defaults.set(normalized, forKey: DefaultsKeys.codexBackupRetentionDays)
        }
    }
    @Published var backupRetentionMaxSessionSnapshots: Int {
        didSet {
            let normalized = CodexConversationBackupRetentionPolicy.normalizedSnapshotLimit(backupRetentionMaxSessionSnapshots)
            if normalized != backupRetentionMaxSessionSnapshots {
                backupRetentionMaxSessionSnapshots = normalized
                return
            }
            defaults.set(normalized, forKey: DefaultsKeys.codexBackupRetentionMaxSessionSnapshots)
        }
    }
    @Published var backupRetentionMaxProjectSnapshots: Int {
        didSet {
            let normalized = CodexConversationBackupRetentionPolicy.normalizedSnapshotLimit(backupRetentionMaxProjectSnapshots)
            if normalized != backupRetentionMaxProjectSnapshots {
                backupRetentionMaxProjectSnapshots = normalized
                return
            }
            defaults.set(normalized, forKey: DefaultsKeys.codexBackupRetentionMaxProjectSnapshots)
        }
    }
    @Published var backupRetentionMaxAllSnapshots: Int {
        didSet {
            let normalized = CodexConversationBackupRetentionPolicy.normalizedSnapshotLimit(backupRetentionMaxAllSnapshots)
            if normalized != backupRetentionMaxAllSnapshots {
                backupRetentionMaxAllSnapshots = normalized
                return
            }
            defaults.set(normalized, forKey: DefaultsKeys.codexBackupRetentionMaxAllSnapshots)
        }
    }
    @Published var backupRetentionMaxSizeBytes: Int64 {
        didSet {
            let normalized = CodexConversationBackupRetentionPolicy.normalizedMaxSizeBytes(backupRetentionMaxSizeBytes)
            if normalized != backupRetentionMaxSizeBytes {
                backupRetentionMaxSizeBytes = normalized
                return
            }
            defaults.set(normalized, forKey: DefaultsKeys.codexBackupRetentionMaxSizeBytes)
        }
    }

    @Published private(set) var sessions: [AgentSession] = []
    @Published private(set) var workspaces: [AgentWorkspace] = []
    @Published private(set) var pairedDevices: [AgentPairedDevice] = []
    @Published private(set) var gatewayStatus = AgentLocalNetworkGatewayStatus.stopped(port: AgentLocalNetworkGateway.defaultPort)
    @Published private(set) var gatewayURL: String = ""
    @Published private(set) var pairingCode: String?
    @Published private(set) var telegramStatus = TelegramControlStatus.stopped
    @Published private(set) var codexAppServerStatusText = AppText(language: .system()).t("未测试", "Not tested")
    @Published private(set) var hasCodexAppServerToken = false
    @Published private(set) var hasTelegramToken = false
    @Published private(set) var telegramSubscriptions: [TelegramSubscription] = []
    @Published private(set) var telegramLastDeliverySummary = AppText(language: .system()).t("尚未发送测试推送。", "No test push has been sent.")
    @Published private(set) var backupLastSummary = AppText(language: .system()).t("尚未执行备份。", "No backups have run yet.")
    @Published private(set) var isBackupRunning = false
    @Published private(set) var isBackupPruning = false
    @Published private(set) var isBackupRestoring = false
    @Published private(set) var backupStorageStats = CodexConversationBackupStorageStats(
        snapshotCount: 0,
        rawBlobCount: 0,
        totalBytes: 0,
        latestSnapshotPath: nil,
        latestSnapshotDate: nil
    )
    @Published private(set) var backupSnapshotSummaries: [CodexConversationBackupSnapshotSummary] = []
    @Published private(set) var logEntries: [RuntimeLogEntry] = []
    @Published var alertMessage: String?

    private let backend: CodexAgentBackend
    private let gitWorkspaceService: AgentGitWorkspaceService
    private let pairingStore: AgentPairingStore
    private let telegramSubscriptionStore: TelegramSubscriptionStore
    private let telegramCredentialStore: TelegramCredentialStore
    private let codexAppServerCredentialStore: CodexAppServerCredentialStore
    private let runtimeLogStore: RuntimeLogStore
    private let backupService: CodexConversationBackupService
    private let defaults: UserDefaults
    private var gateway: AgentLocalNetworkGateway?
    private var telegramService: TelegramControlService?
    private let appServerProcess = CodexAppServerProcessController()
    private var refreshTask: Task<Void, Never>?
    private var backupAutomationTask: Task<Void, Never>?
    private var telegramNotificationAttempts = TelegramNotificationAttemptRegistry()
    private var automaticBackupMarkers: Set<String> = []
    private var isSyncingBackupScheduleIntervalText = false
    private var knownPairedDeviceIDs: Set<UUID> = []
    private var isPublishingSessionSnapshot = false
    private var didSeedPairedDevicesForLog = false
    private var lastGatewayStatusForLog = AgentLocalNetworkGatewayStatus.stopped(port: AgentLocalNetworkGateway.defaultPort)
    private var lastTelegramStatusForLog = TelegramControlStatus.stopped
    private var didBootstrap = false

    var selectedSession: AgentSession? {
        guard let selectedSessionID else { return sessions.first }
        return sessions.first { $0.id == selectedSessionID } ?? sessions.first
    }

    private static func nonEmpty(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private static let byteCountFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        formatter.countStyle = .file
        return formatter
    }()

    private static func normalizedNonEmptyProjectPath(_ value: String?) -> String? {
        guard let value = nonEmpty(value) else { return nil }
        return CodexSessionIndex.normalizedWorkspacePath(value)
    }

    private static func storedStringSet(
        defaults: UserDefaults,
        listKey: String,
        legacyKey: String
    ) -> Set<String> {
        var values: [String] = []
        if let storedValues = defaults.stringArray(forKey: listKey) {
            values.append(contentsOf: storedValues)
        }
        if let legacyValue = defaults.string(forKey: legacyKey) {
            values.append(legacyValue)
        }
        return Set(values.compactMap(nonEmpty))
    }

    private static func storedProjectPathSet(
        defaults: UserDefaults,
        listKey: String,
        legacyKey: String
    ) -> Set<String> {
        Set(storedStringSet(defaults: defaults, listKey: listKey, legacyKey: legacyKey)
            .compactMap(normalizedNonEmptyProjectPath))
    }

    var telegramRecipientSummary: String {
        guard !telegramSubscriptions.isEmpty else {
            return text.t("未配置允许用户。", "No allowed users configured.")
        }

        if text.isChinese {
            return "\(telegramSubscriptions.count) 个允许用户；只有订阅会话、项目或绑定会话后才会推送。"
        }

        return "\(telegramSubscriptions.count) allowed users; notifications are sent only for subscribed sessions, projects, or bound sessions."
    }

    public var isGatewayRunning: Bool {
        gatewayStatus.isRunning
    }

    var isTelegramRunning: Bool {
        telegramStatus.isRunning
    }

    public var appLanguage: AppLanguage {
        (AppLanguagePreference(rawValue: appLanguagePreference) ?? .system).resolved()
    }

    var text: AppText {
        AppText(language: appLanguage)
    }

    var launchAtLoginStatusText: String {
        text.loginItemStatusText(launchAtLoginStatusKind)
    }

    var appLanguageOptions: [AppLanguagePreference] {
        AppLanguagePreference.allCases
    }

    var codexModelOptions: [CodexRuntimeOption] {
        CodexRuntimeConfiguration.modelOptions(including: codexModel)
    }

    var codexReasoningEffortOptions: [CodexRuntimeOption] {
        CodexRuntimeConfiguration.supportedReasoningEfforts
    }

    var codexReasoningEffortDisplayName: String {
        codexReasoningEffortOptions.first { $0.id == codexReasoningEffort }?.displayName
            ?? codexReasoningEffort
    }

    var codexRuntimeModeOptions: [CodexRuntimeMode] {
        CodexRuntimeMode.allCases
    }

    var backupAutomationModeOptions: [AgentControlBackupAutomationMode] {
        AgentControlBackupAutomationMode.allCases
    }

    var backupScopeOptions: [AgentControlBackupScopeSelection] {
        AgentControlBackupScopeSelection.allCases
    }

    var backupSessionScopeOptions: [AgentSession] {
        sessions
    }

    var backupProjectScopeOptions: [AgentControlBackupProjectOption] {
        var optionsByPath: [String: AgentControlBackupProjectOption] = [:]

        func insert(path: String, displayName: String? = nil) {
            let trimmedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedPath.isEmpty else { return }
            let normalizedPath = CodexSessionIndex.normalizedWorkspacePath(trimmedPath)
            let resolvedName = Self.nonEmpty(displayName)
                ?? Self.nonEmpty(URL(fileURLWithPath: normalizedPath, isDirectory: true).lastPathComponent)
                ?? normalizedPath
            optionsByPath[normalizedPath] = AgentControlBackupProjectOption(
                path: normalizedPath,
                displayName: resolvedName
            )
        }

        for workspace in workspaces {
            insert(path: workspace.path, displayName: workspace.displayName)
        }
        for session in sessions {
            insert(path: session.cwd)
        }
        for path in backupScopeProjectPaths {
            insert(path: path)
        }

        return optionsByPath.values.sorted {
            if $0.displayName == $1.displayName {
                return $0.path.localizedStandardCompare($1.path) == .orderedAscending
            }
            return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
    }

    var backupScheduleStatusText: String {
        return text.t(
            "当前定时：\(backupScheduleText)",
            "Current schedule: \(backupScheduleText)"
        )
    }

    var backupScheduleYear: Int {
        Calendar.current.component(.year, from: backupScheduleTime)
    }

    var backupRetentionMaxSizeGB: Int {
        get {
            CodexConversationBackupRetentionPolicy(
                maxSizeBytes: backupRetentionMaxSizeBytes
            ).maxSizeGigabytes
        }
        set {
            backupRetentionMaxSizeBytes = CodexConversationBackupRetentionPolicy.bytes(gigabytes: newValue)
        }
    }

    var backupStorageSummary: String {
        let sizeText = Self.byteCountFormatter.string(fromByteCount: backupStorageStats.totalBytes)
        if text.isChinese {
            return "\(backupStorageStats.snapshotCount) 个备份点，\(backupStorageStats.rawBlobCount) 个去重原始块，占用 \(sizeText)。"
        }
        return "\(backupStorageStats.snapshotCount) snapshot(s), \(backupStorageStats.rawBlobCount) deduplicated raw blob(s), \(sizeText)."
    }

    var backupRetentionPolicy: CodexConversationBackupRetentionPolicy {
        CodexConversationBackupRetentionPolicy(
            isEnabled: backupRetentionEnabled,
            retentionDays: backupRetentionDays,
            maxSessionSnapshots: backupRetentionMaxSessionSnapshots,
            maxProjectSnapshots: backupRetentionMaxProjectSnapshots,
            maxAllSnapshots: backupRetentionMaxAllSnapshots,
            maxSizeBytes: backupRetentionMaxSizeBytes
        )
    }

    public convenience init() {
        self.init(defaults: AgentControlMacStorage.sharedDefaults)
    }

    init(
        defaults: UserDefaults = AgentControlMacStorage.sharedDefaults,
        codexAppServerCredentialStore: CodexAppServerCredentialStore? = nil,
        telegramCredentialStore: TelegramCredentialStore? = nil,
        runtimeLogStore: RuntimeLogStore = RuntimeLogStore(),
        backupService: CodexConversationBackupService = CodexConversationBackupService()
    ) {
        self.defaults = defaults
        self.telegramSubscriptionStore = TelegramSubscriptionStore(defaults: defaults)
        let resolvedCodexAppServerCredentialStore = codexAppServerCredentialStore ?? CodexAppServerCredentialStore()
        self.codexAppServerCredentialStore = resolvedCodexAppServerCredentialStore
        let resolvedTelegramCredentialStore = telegramCredentialStore ?? TelegramCredentialStore()
        self.telegramCredentialStore = resolvedTelegramCredentialStore
        self.runtimeLogStore = runtimeLogStore
        self.backupService = backupService
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let defaultConfiguration = CodexRuntimeConfiguration.default
        let storedRuntimeMode = defaults.string(forKey: DefaultsKeys.codexRuntimeMode)
        let shouldMigrateLegacyRuntimeMode = defaults.integer(forKey: DefaultsKeys.codexRuntimeModeDefaultVersion) == 0
            && storedRuntimeMode == CodexRuntimeMode.exec.rawValue
        let resolvedRuntimeMode = shouldMigrateLegacyRuntimeMode
            ? defaultConfiguration.mode
            : (CodexRuntimeMode(rawValue: storedRuntimeMode ?? "") ?? defaultConfiguration.mode)
        defaults.set(DefaultsKeys.currentCodexRuntimeModeDefaultVersion, forKey: DefaultsKeys.codexRuntimeModeDefaultVersion)
        let storedExecutablePath = defaults.string(forKey: DefaultsKeys.codexExecutablePath)
        let resolvedExecutablePath: String
        if let storedExecutablePath,
           !CodexExecutableResolver.shouldMigrateStoredPath(storedExecutablePath) {
            resolvedExecutablePath = storedExecutablePath
        } else {
            resolvedExecutablePath = defaultConfiguration.executablePath
            defaults.set(resolvedExecutablePath, forKey: DefaultsKeys.codexExecutablePath)
        }
        let storedModel = defaults.string(forKey: DefaultsKeys.codexModel)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let shouldMigrateLegacyDefaultModel = defaults.integer(forKey: DefaultsKeys.codexModelDefaultVersion) == 0
            && storedModel == CodexRuntimeConfiguration.legacyDefaultModel
        let resolvedModel: String
        if let storedModel, !storedModel.isEmpty, !shouldMigrateLegacyDefaultModel {
            resolvedModel = storedModel
        } else {
            resolvedModel = defaultConfiguration.model
            defaults.set(resolvedModel, forKey: DefaultsKeys.codexModel)
        }
        defaults.set(DefaultsKeys.currentCodexModelDefaultVersion, forKey: DefaultsKeys.codexModelDefaultVersion)
        let storedReasoningEffort = defaults.string(forKey: DefaultsKeys.codexReasoningEffort)
            ?? defaultConfiguration.reasoningEffort
        let resolvedReasoningEffort = CodexRuntimeConfiguration.normalizedReasoningEffort(storedReasoningEffort)
        defaults.set(resolvedReasoningEffort, forKey: DefaultsKeys.codexReasoningEffort)
        let resolvedFullAuto = Self.boolDefault(
            defaults: defaults,
            key: DefaultsKeys.codexFullAuto,
            defaultValue: defaultConfiguration.fullAuto
        )
        let resolvedSkipGitRepoCheck = Self.boolDefault(
            defaults: defaults,
            key: DefaultsKeys.codexSkipGitRepoCheck,
            defaultValue: defaultConfiguration.skipGitRepoCheck
        )
        let storedAppServerEndpoint = defaults.string(forKey: DefaultsKeys.codexAppServerEndpoint)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedAppServerEndpoint = storedAppServerEndpoint?.isEmpty == false
            ? storedAppServerEndpoint!
            : defaultConfiguration.appServerEndpoint
        defaults.set(resolvedAppServerEndpoint, forKey: DefaultsKeys.codexAppServerEndpoint)
        let resolvedShowDockIcon = DockIconController.savedShowDockIcon(defaults: defaults)
        let resolvedAppLanguagePreference = AppLanguagePreference(
            rawValue: defaults.string(forKey: DefaultsKeys.appLanguagePreference) ?? ""
        ) ?? .system
        let loginItemStatus = LoginItemController.statusSnapshot()
        let defaultBackupDestinationPath = CodexConversationBackupService.defaultDestinationURL().path
        let storedBackupDestinationPath = defaults.string(forKey: DefaultsKeys.codexBackupDestinationPath)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedBackupDestinationPath = storedBackupDestinationPath?.isEmpty == false
            ? storedBackupDestinationPath!
            : defaultBackupDestinationPath
        defaults.set(resolvedBackupDestinationPath, forKey: DefaultsKeys.codexBackupDestinationPath)
        let resolvedBackupFeatureEnabled = Self.boolDefault(
            defaults: defaults,
            key: DefaultsKeys.codexBackupFeatureEnabled,
            defaultValue: true
        )
        defaults.set(resolvedBackupFeatureEnabled, forKey: DefaultsKeys.codexBackupFeatureEnabled)
        let resolvedBackupMode = AgentControlBackupAutomationMode(
            rawValue: defaults.string(forKey: DefaultsKeys.codexBackupAutomationMode) ?? ""
        ) ?? .off
        let resolvedBackupScope = AgentControlBackupScopeSelection(
            rawValue: defaults.string(forKey: DefaultsKeys.codexBackupScope) ?? ""
        ) ?? .all
        let resolvedBackupScopeSessionIDs = Self.storedStringSet(
            defaults: defaults,
            listKey: DefaultsKeys.codexBackupScopeSessionIDs,
            legacyKey: DefaultsKeys.codexBackupScopeSessionID
        )
        let resolvedBackupScopeProjectPaths = Self.storedProjectPathSet(
            defaults: defaults,
            listKey: DefaultsKeys.codexBackupScopeProjectPaths,
            legacyKey: DefaultsKeys.codexBackupScopeProjectPath
        )
        let storedBackupInterval = defaults.object(forKey: DefaultsKeys.codexBackupIntervalMinutes) as? Int
        let resolvedBackupTime = defaults.object(forKey: DefaultsKeys.codexBackupScheduleTime) as? Date
            ?? BackupScheduleParser.defaultTime()
        let resolvedBackupWeekday = BackupScheduleParser.normalizedWeekday(
            defaults.object(forKey: DefaultsKeys.codexBackupScheduleWeekday) as? Int
                ?? BackupScheduleParser.defaultWeekday(date: resolvedBackupTime)
        )
        let resolvedBackupMonthDay = BackupScheduleParser.normalizedMonthDay(
            defaults.object(forKey: DefaultsKeys.codexBackupScheduleMonthDay) as? Int
                ?? BackupScheduleParser.defaultMonthDay(date: resolvedBackupTime)
        )
        let resolvedBackupYearMonth = BackupScheduleParser.normalizedMonth(
            defaults.object(forKey: DefaultsKeys.codexBackupScheduleYearMonth) as? Int
                ?? BackupScheduleParser.defaultYearMonth(date: resolvedBackupTime)
        )
        let resolvedBackupYearDay = BackupScheduleParser.normalizedYearDay(
            defaults.object(forKey: DefaultsKeys.codexBackupScheduleYearDay) as? Int
                ?? BackupScheduleParser.defaultMonthDay(date: resolvedBackupTime),
            month: resolvedBackupYearMonth
        )
        let storedBackupScheduleText = defaults.string(forKey: DefaultsKeys.codexBackupScheduleText)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedBackupSchedule = storedBackupScheduleText.flatMap {
            BackupScheduleParser.parse($0, time: resolvedBackupTime)
        }
        let storedBackupScheduleUnit = (defaults.string(forKey: DefaultsKeys.codexBackupScheduleUnit))
            .flatMap(BackupScheduleUnit.init(rawValue:))
        let storedBackupScheduleInterval = defaults.object(forKey: DefaultsKeys.codexBackupScheduleInterval) as? Int
        let fallbackBackupScheduleComponents = BackupScheduleParser.scheduleComponents(forMinutes: storedBackupInterval ?? 60)
        let resolvedBackupScheduleUnit = storedBackupScheduleUnit
            ?? parsedBackupSchedule?.unit
            ?? fallbackBackupScheduleComponents.unit
        let resolvedBackupScheduleInterval = BackupScheduleParser.normalizedInterval(
            storedBackupScheduleInterval ?? parsedBackupSchedule?.interval ?? fallbackBackupScheduleComponents.interval,
            unit: resolvedBackupScheduleUnit
        )
        let resolvedBackupInterval = BackupScheduleParser.normalizedMinutes(
            resolvedBackupScheduleInterval * resolvedBackupScheduleUnit.minutes
        )
        let resolvedBackupScheduleText = BackupScheduleParser.displayText(
            interval: resolvedBackupScheduleInterval,
            unit: resolvedBackupScheduleUnit,
            time: resolvedBackupTime,
            weekday: resolvedBackupWeekday,
            monthDay: resolvedBackupMonthDay,
            yearMonth: resolvedBackupYearMonth,
            yearDay: resolvedBackupYearDay,
            text: AppText(language: resolvedAppLanguagePreference.resolved())
        )
        defaults.set(resolvedBackupInterval, forKey: DefaultsKeys.codexBackupIntervalMinutes)
        defaults.set(resolvedBackupScheduleInterval, forKey: DefaultsKeys.codexBackupScheduleInterval)
        defaults.set(resolvedBackupScheduleUnit.rawValue, forKey: DefaultsKeys.codexBackupScheduleUnit)
        defaults.set(resolvedBackupTime, forKey: DefaultsKeys.codexBackupScheduleTime)
        defaults.set(resolvedBackupWeekday, forKey: DefaultsKeys.codexBackupScheduleWeekday)
        defaults.set(resolvedBackupMonthDay, forKey: DefaultsKeys.codexBackupScheduleMonthDay)
        defaults.set(resolvedBackupYearMonth, forKey: DefaultsKeys.codexBackupScheduleYearMonth)
        defaults.set(resolvedBackupYearDay, forKey: DefaultsKeys.codexBackupScheduleYearDay)
        defaults.set(resolvedBackupScheduleText, forKey: DefaultsKeys.codexBackupScheduleText)
        defaults.set(resolvedBackupScope.rawValue, forKey: DefaultsKeys.codexBackupScope)
        defaults.set(resolvedBackupScopeSessionIDs.sorted(), forKey: DefaultsKeys.codexBackupScopeSessionIDs)
        defaults.set(resolvedBackupScopeSessionIDs.sorted().first ?? "", forKey: DefaultsKeys.codexBackupScopeSessionID)
        defaults.set(resolvedBackupScopeProjectPaths.sorted(), forKey: DefaultsKeys.codexBackupScopeProjectPaths)
        defaults.set(resolvedBackupScopeProjectPaths.sorted().first ?? "", forKey: DefaultsKeys.codexBackupScopeProjectPath)
        let resolvedBackupIncludeRawJSONL = Self.boolDefault(
            defaults: defaults,
            key: DefaultsKeys.codexBackupIncludeRawJSONL,
            defaultValue: true
        )
        let defaultRetentionPolicy = CodexConversationBackupRetentionPolicy.default
        let resolvedBackupRetentionEnabled = Self.boolDefault(
            defaults: defaults,
            key: DefaultsKeys.codexBackupRetentionEnabled,
            defaultValue: defaultRetentionPolicy.isEnabled
        )
        let resolvedBackupRetentionDays = CodexConversationBackupRetentionPolicy.normalizedRetentionDays(
            Self.intDefault(
                defaults: defaults,
                key: DefaultsKeys.codexBackupRetentionDays,
                defaultValue: defaultRetentionPolicy.retentionDays
            )
        )
        let resolvedBackupRetentionMaxSessionSnapshots = CodexConversationBackupRetentionPolicy.normalizedSnapshotLimit(
            Self.intDefault(
                defaults: defaults,
                key: DefaultsKeys.codexBackupRetentionMaxSessionSnapshots,
                defaultValue: defaultRetentionPolicy.maxSessionSnapshots
            )
        )
        let resolvedBackupRetentionMaxProjectSnapshots = CodexConversationBackupRetentionPolicy.normalizedSnapshotLimit(
            Self.intDefault(
                defaults: defaults,
                key: DefaultsKeys.codexBackupRetentionMaxProjectSnapshots,
                defaultValue: defaultRetentionPolicy.maxProjectSnapshots
            )
        )
        let resolvedBackupRetentionMaxAllSnapshots = CodexConversationBackupRetentionPolicy.normalizedSnapshotLimit(
            Self.intDefault(
                defaults: defaults,
                key: DefaultsKeys.codexBackupRetentionMaxAllSnapshots,
                defaultValue: defaultRetentionPolicy.maxAllSnapshots
            )
        )
        let resolvedBackupRetentionMaxSizeBytes = CodexConversationBackupRetentionPolicy.normalizedMaxSizeBytes(
            Self.int64Default(
                defaults: defaults,
                key: DefaultsKeys.codexBackupRetentionMaxSizeBytes,
                defaultValue: defaultRetentionPolicy.maxSizeBytes
            )
        )
        defaults.set(resolvedBackupRetentionEnabled, forKey: DefaultsKeys.codexBackupRetentionEnabled)
        defaults.set(resolvedBackupRetentionDays, forKey: DefaultsKeys.codexBackupRetentionDays)
        defaults.set(resolvedBackupRetentionMaxSessionSnapshots, forKey: DefaultsKeys.codexBackupRetentionMaxSessionSnapshots)
        defaults.set(resolvedBackupRetentionMaxProjectSnapshots, forKey: DefaultsKeys.codexBackupRetentionMaxProjectSnapshots)
        defaults.set(resolvedBackupRetentionMaxAllSnapshots, forKey: DefaultsKeys.codexBackupRetentionMaxAllSnapshots)
        defaults.set(resolvedBackupRetentionMaxSizeBytes, forKey: DefaultsKeys.codexBackupRetentionMaxSizeBytes)
        self.codexRuntimeMode = resolvedRuntimeMode
        self.codexExecutablePath = resolvedExecutablePath
        self.codexModel = resolvedModel
        self.codexReasoningEffort = resolvedReasoningEffort
        self.codexFullAuto = resolvedFullAuto
        self.codexSkipGitRepoCheck = resolvedSkipGitRepoCheck
        self.codexAppServerEndpoint = resolvedAppServerEndpoint
        self.showDockIcon = resolvedShowDockIcon
        self.appLanguagePreference = resolvedAppLanguagePreference.rawValue
        self.launchAtLogin = loginItemStatus.isRequested
        self.launchAtLoginStatusKind = loginItemStatus.kind
        self.backupDestinationPath = resolvedBackupDestinationPath
        self.backupFeatureEnabled = resolvedBackupFeatureEnabled
        self.backupAutomationMode = resolvedBackupMode
        self.backupScopeSelection = resolvedBackupScope
        self.backupScopeSessionIDs = resolvedBackupScopeSessionIDs
        self.backupScopeProjectPaths = resolvedBackupScopeProjectPaths
        self.backupIntervalMinutes = resolvedBackupInterval
        self.backupScheduleInterval = resolvedBackupScheduleInterval
        self.backupScheduleIntervalText = "\(resolvedBackupScheduleInterval)"
        self.backupScheduleUnit = resolvedBackupScheduleUnit
        self.backupScheduleTime = resolvedBackupTime
        self.backupScheduleWeekday = resolvedBackupWeekday
        self.backupScheduleMonthDay = resolvedBackupMonthDay
        self.backupScheduleYearMonth = resolvedBackupYearMonth
        self.backupScheduleYearDay = resolvedBackupYearDay
        self.backupScheduleText = resolvedBackupScheduleText
        self.backupIncludeRawJSONL = resolvedBackupIncludeRawJSONL
        self.backupRetentionEnabled = resolvedBackupRetentionEnabled
        self.backupRetentionDays = resolvedBackupRetentionDays
        self.backupRetentionMaxSessionSnapshots = resolvedBackupRetentionMaxSessionSnapshots
        self.backupRetentionMaxProjectSnapshots = resolvedBackupRetentionMaxProjectSnapshots
        self.backupRetentionMaxAllSnapshots = resolvedBackupRetentionMaxAllSnapshots
        self.backupRetentionMaxSizeBytes = resolvedBackupRetentionMaxSizeBytes
        let backend = CodexAgentBackend(
            workspaces: [AgentWorkspace(path: home, displayName: "Home")],
            configuration: CodexRuntimeConfiguration(
                mode: resolvedRuntimeMode,
                executablePath: resolvedExecutablePath,
                model: resolvedModel,
                reasoningEffort: resolvedReasoningEffort,
                fullAuto: resolvedFullAuto,
                skipGitRepoCheck: resolvedSkipGitRepoCheck,
                appServerEndpoint: resolvedAppServerEndpoint
            )
        )
        self.backend = backend
        self.gitWorkspaceService = AgentGitWorkspaceService(
            workspaceProvider: {
                try await backend.listWorkspaces()
            }
        )
        let storageURL = Self.applicationSupportURL()
            .appendingPathComponent("paired-devices.json", isDirectory: false)
        self.pairingStore = AgentPairingStore(storage: FilePairedDeviceStorage(fileURL: storageURL))
        self.logEntries = (try? runtimeLogStore.loadCachedEntries()) ?? []
        Self.migrateLegacyTelegramTokenIfNeeded(
            defaults: defaults,
            credentialStore: resolvedTelegramCredentialStore
        )
        self.hasCodexAppServerToken = resolvedCodexAppServerCredentialStore.hasToken
        self.hasTelegramToken = resolvedTelegramCredentialStore.hasToken
        self.telegramAllowedUsers = defaults.string(forKey: DefaultsKeys.telegramAllowedUsers) ?? ""
        self.telegramMessageLanguage = defaults.string(forKey: DefaultsKeys.telegramMessageLanguage)
            ?? TelegramMessageLanguage.defaultValue.rawValue
        self.telegramSilentNotifications = Self.boolDefault(
            defaults: defaults,
            key: DefaultsKeys.telegramSilentNotifications,
            defaultValue: false
        )
        self.telegramSubscriptions = telegramSubscriptionStore.configurableSubscriptions(
            forAllowedUserIDs: Self.parsedTelegramUserIDs(from: self.telegramAllowedUsers)
        )
        self.selectedWorkspacePath = home
        applyAppLanguage()
    }

    deinit {
        refreshTask?.cancel()
        backupAutomationTask?.cancel()
    }

    public func bootstrapIfNeeded() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        await backend.setChangeHandler { [weak self] in
            await self?.publishSessionSnapshot()
        }
        recordLog(level: .info, source: "Mac", category: "app", message: "Agent Control Mac started")
        await prepareCodexRuntimeIfNeeded(currentRuntimeConfiguration())
        await restoreServiceSwitches()
        await refresh()
        startRefreshLoop()
        configureBackupAutomationLoop()
        await refreshBackupStorageStats()
    }

    public func refresh() async {
        do {
            reloadSharedConfigurationFromStorage()
            let previousSessions = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
            let previousPairedDeviceIDs = knownPairedDeviceIDs
            refreshLaunchAtLoginStatus()
            workspaces = try await backend.listWorkspaces()
            sessions = try await backend.listSessions()
            cleanupArchivedSessionSubscriptions(await backend.archivedSessionIDs())
            if selectedWorkspacePath.isEmpty || !workspaces.contains(where: { $0.path == selectedWorkspacePath }) {
                selectedWorkspacePath = workspaces.first?.path ?? ""
            }
            if selectedSessionID == nil {
                selectedSessionID = sessions.first?.id
            } else if let selectedSessionID, !sessions.contains(where: { $0.id == selectedSessionID }) {
                self.selectedSessionID = sessions.first?.id
            }

        pairedDevices = await pairingStore.devices()
        pairingCode = await pairingStore.activePairingCode()
            gatewayStatus = gateway?.status ?? .stopped(port: AgentLocalNetworkGateway.defaultPort)
            gatewayURL = gateway?.displayURL ?? ""
            telegramStatus = telegramService?.status ?? .stopped
            refreshTelegramSubscriptions()
            recordRuntimeTransitions(previousPairedDeviceIDs: previousPairedDeviceIDs)
            await gateway?.broadcastSessions(sessions)
            await handleConditionalBackups(previous: previousSessions, current: sessions)
            await notifySessionTransitions(previous: previousSessions, current: sessions)
        } catch {
            recordLog(level: .error, source: "Mac", category: "refresh", message: "Refresh failed", detail: error.localizedDescription)
            alertMessage = error.localizedDescription
        }
    }

    public func refreshAppLanguageFromSystem() {
        guard appLanguagePreference == AppLanguagePreference.system.rawValue else { return }
        applyAppLanguage()
        objectWillChange.send()
    }

    public func toggleGateway() async {
        if isGatewayRunning {
            stopGateway()
        } else {
            await startGateway()
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) async {
        do {
            try LoginItemController.setEnabled(enabled)
            refreshLaunchAtLoginStatus()
            recordLog(
                level: enabled ? .success : .warning,
                source: "Mac",
                category: "app",
                message: enabled ? "Launch at login enabled" : "Launch at login disabled"
            )
        } catch {
            refreshLaunchAtLoginStatus()
            recordLog(
                level: .error,
                source: "Mac",
                category: "app",
                message: "Failed to update launch at login",
                detail: error.localizedDescription
            )
            alertMessage = error.localizedDescription
        }
    }

    func openLoginItemsSettings() {
        LoginItemController.openLoginItemsSettings()
    }

    func startGateway() async {
        await startGateway(persistSwitchState: true)
    }

    private func startGateway(persistSwitchState: Bool) async {
        do {
            if gateway == nil {
                let gateway = AgentLocalNetworkGateway(
                    backend: backend,
                    gitWorkspaceService: gitWorkspaceService,
                    pairingStore: pairingStore
                )
                gateway.clientLogHandler = { [weak self] request, device in
                    self?.recordClientLog(request, device: device)
                }
                self.gateway = gateway
            }
            try gateway?.start()
            if await pairingStore.activePairingCode() == nil {
                _ = await pairingStore.startPairingWindow()
            }
            if persistSwitchState {
                defaults.set(true, forKey: DefaultsKeys.lanEnabled)
            }
            recordLog(level: .success, source: "Mac", category: "bridge", message: "Mac bridge started")
            await refresh()
        } catch {
            recordLog(level: .error, source: "Mac", category: "bridge", message: "Mac bridge failed to start", detail: error.localizedDescription)
            alertMessage = error.localizedDescription
            await refresh()
        }
    }

    func stopGateway() {
        stopGateway(persistSwitchState: true)
    }

    private func stopGateway(persistSwitchState: Bool) {
        if persistSwitchState {
            defaults.set(false, forKey: DefaultsKeys.lanEnabled)
        }
        gateway?.stop()
        recordLog(level: .info, source: "Mac", category: "bridge", message: "Mac bridge stopped")
        Task { await refresh() }
    }

    func startPairingWindow() async {
        let code = await pairingStore.startPairingWindow()
        recordLog(level: .info, source: "Mac", category: "pairing", message: "Pairing code generated", metadata: ["code": code])
        await refresh()
    }

    func cancelPairing() async {
        await pairingStore.cancelPairing()
        recordLog(level: .warning, source: "Mac", category: "pairing", message: "Pairing code cancelled")
        await refresh()
    }

    func removePairedDevice(_ device: AgentPairedDevice) async {
        do {
            try await pairingStore.revokeDevice(id: device.id)
            recordLog(
                level: .warning,
                source: "Mac",
                category: "pairing",
                message: "Paired device removed",
                metadata: ["deviceID": device.id.uuidString, "deviceName": device.name]
            )
            await refresh()
        } catch {
            recordLog(level: .error, source: "Mac", category: "pairing", message: "Failed to remove paired device", detail: error.localizedDescription)
            alertMessage = error.localizedDescription
        }
    }

    func chooseWorkspace() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.prompt = text.t("添加", "Add")
        panel.message = text.t(
            "选择允许 AgentControlMac 启动会话的工作区",
            "Choose a workspace where AgentControlMac can start sessions."
        )
        guard panel.runModal() == .OK, let url = panel.url else { return }

        Task {
            await addWorkspace(path: url.path)
        }
    }

    func addWorkspace(path: String) async {
        await backend.addWorkspace(path: path)
        selectedWorkspacePath = path
        await refresh()
    }

    func removeSelectedWorkspace() async {
        guard !selectedWorkspacePath.isEmpty else { return }
        await backend.removeWorkspace(path: selectedWorkspacePath)
        selectedWorkspacePath = ""
        await refresh()
    }

    func chooseBackupDestination() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: backupDestinationPath, isDirectory: true)
            .deletingLastPathComponent()
        panel.prompt = text.t("选择", "Choose")
        panel.message = text.t(
            "选择 Codex 对话备份保存目录",
            "Choose where Codex conversation backups are saved."
        )
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try storeBackupDestination(url)
            backupLastSummary = text.t("备份路径已更新。", "Backup destination updated.")
        } catch {
            recordLog(level: .error, source: "Backup", category: "permission", message: "Failed to store backup destination permission", detail: error.localizedDescription)
            alertMessage = error.localizedDescription
        }
    }

    func setBackupAutomationMode(_ mode: AgentControlBackupAutomationMode) async {
        guard mode != .off else {
            backupAutomationMode = .off
            backupLastSummary = text.t("自动备份已关闭。", "Automatic backup is disabled.")
            recordLog(level: .info, source: "Backup", category: "schedule", message: "Automatic Codex backup disabled")
            return
        }

        guard await ensureBackupDestinationPermissionIfNeeded() else {
            backupAutomationMode = .off
            return
        }

        backupAutomationMode = mode
        let message: String
        switch mode {
        case .off:
            message = "Automatic Codex backup disabled"
        case .interval:
            message = "Timed Codex backup enabled"
        case .onCompletion:
            message = "Conditional Codex backup enabled"
        }
        recordLog(level: .success, source: "Backup", category: "schedule", message: message)
    }

    func setBackupFeatureEnabled(_ enabled: Bool) async {
        guard enabled else {
            backupFeatureEnabled = false
            backupLastSummary = text.t("备份功能已关闭。", "Backup is disabled.")
            recordLog(level: .info, source: "Backup", category: "feature", message: "Codex backup feature disabled")
            return
        }

        guard await ensureBackupDestinationPermissionIfNeeded() else {
            backupFeatureEnabled = false
            return
        }

        backupFeatureEnabled = true
        backupLastSummary = text.t("备份功能已开启。", "Backup is enabled.")
        recordLog(level: .success, source: "Backup", category: "feature", message: "Codex backup feature enabled")
    }

    func normalizeBackupScheduleIntervalText() {
        let normalized = BackupScheduleParser.normalizedInterval(
            parsedBackupScheduleInterval ?? backupScheduleInterval,
            unit: backupScheduleUnit
        )
        backupScheduleInterval = normalized
        syncBackupScheduleIntervalText(with: normalized)
    }

    func backupSelectedSession() async {
        guard let session = selectedSession else { return }
        await backupSession(session)
    }

    func backupSession(_ session: AgentSession) async {
        await runCodexConversationBackup(scope: .session(id: session.id), source: "Mac", updateLastRun: false)
    }

    func backupProject(for session: AgentSession) async {
        await runCodexConversationBackup(scope: .project(path: session.cwd), source: "Mac", updateLastRun: false)
    }

    func backupSelectedWorkspace() async {
        guard !selectedWorkspacePath.isEmpty else { return }
        await runCodexConversationBackup(scope: .project(path: selectedWorkspacePath), source: "Mac", updateLastRun: false)
    }

    func backupAllCodexConversations() async {
        await runCodexConversationBackup(scope: .all, source: "Mac", updateLastRun: false)
    }

    func backupNowIgnoringAutomationPlan() async {
        let scope = resolvedImmediateBackupScope()
        await runCodexConversationBackup(scope: scope, source: "Mac", updateLastRun: false)
    }

    func refreshBackupStorageStats() async {
        refreshBackupStorageStatsForCurrentDestination()
    }

    func refreshBackupStorageStatsForCurrentDestination() {
        do {
            let access = try resolvedBackupDestinationAccess()
            defer { access.stop() }
            backupStorageStats = try backupService.storageStats(destinationURL: access.url)
            backupSnapshotSummaries = try backupService.snapshotSummaries(destinationURL: access.url)
        } catch {
            recordLog(level: .warning, source: "Backup", category: "storage", message: "Failed to read backup storage stats", detail: error.localizedDescription)
        }
    }

    func pruneBackupStorage(dryRun: Bool) async {
        guard !isBackupPruning else { return }
        isBackupPruning = true
        defer { isBackupPruning = false }

        do {
            let report = try await performBackupPrune(dryRun: dryRun, source: "Mac")
            backupLastSummary = backupPruneSummaryText(report)
        } catch {
            backupLastSummary = text.t("清理失败：\(error.localizedDescription)", "Cleanup failed: \(error.localizedDescription)")
            recordLog(level: .error, source: "Backup", category: "retention", message: "Backup cleanup failed", detail: error.localizedDescription)
            alertMessage = error.localizedDescription
        }
    }

    func restoreBackupSnapshot(_ snapshot: CodexConversationBackupSnapshotSummary) async {
        guard !isBackupRestoring else { return }
        isBackupRestoring = true
        defer { isBackupRestoring = false }

        do {
            let result = try await performBackupRestore(
                snapshotPath: snapshot.manifestPath,
                source: "Mac"
            )
            backupLastSummary = backupRestoreSummaryText(result)
            await refresh()
        } catch {
            backupLastSummary = text.t("恢复失败：\(error.localizedDescription)", "Restore failed: \(error.localizedDescription)")
            recordLog(level: .error, source: "Backup", category: "restore", message: "Backup restore failed", detail: error.localizedDescription)
            alertMessage = error.localizedDescription
        }
    }

    func performCodexConversationBackup(
        scope: CodexConversationBackupScope,
        destinationPathOverride: String? = nil,
        includeRawOverride: Bool? = nil,
        updateLastRun: Bool = true,
        source: String = "CLI"
    ) async throws -> CodexConversationBackupResult {
        guard backupFeatureEnabled else {
            throw AgentControlError.badRequest(text.t("备份功能已关闭。", "Backup is disabled."))
        }

        let destinationURL: URL
        let stopAccessing: () -> Void
        if let destinationPathOverride = destinationPathOverride?.trimmingCharacters(in: .whitespacesAndNewlines),
           !destinationPathOverride.isEmpty {
            destinationURL = URL(fileURLWithPath: destinationPathOverride, isDirectory: true)
            stopAccessing = {}
        } else {
            let access = try resolvedBackupDestinationAccess()
            destinationURL = access.url
            stopAccessing = access.stop
        }
        defer { stopAccessing() }

        let result = try backupService.backup(
            scope: scope,
            destinationURL: destinationURL,
            includeRawJSONL: includeRawOverride ?? backupIncludeRawJSONL,
            retentionPolicy: backupRetentionPolicy
        )
        backupStorageStats = try backupService.storageStats(destinationURL: destinationURL)
        backupSnapshotSummaries = try backupService.snapshotSummaries(destinationURL: destinationURL)
        if updateLastRun {
            markBackupRun()
        }
        backupLastSummary = backupSummaryText(result)
        recordLog(
            level: .success,
            source: source,
            category: "backup",
            message: "Codex conversations backed up",
            metadata: [
                "scope": result.scopeDescription,
                "sessionCount": "\(result.sessionCount)",
                "destination": result.destinationPath,
            ]
        )
        return result
    }

    func performBackupPrune(
        destinationPathOverride: String? = nil,
        dryRun: Bool,
        source: String = "CLI"
    ) async throws -> CodexConversationBackupPruneReport {
        let destinationURL: URL
        let stopAccessing: () -> Void
        if let destinationPathOverride = destinationPathOverride?.trimmingCharacters(in: .whitespacesAndNewlines),
           !destinationPathOverride.isEmpty {
            destinationURL = URL(fileURLWithPath: destinationPathOverride, isDirectory: true)
            stopAccessing = {}
        } else {
            let access = try resolvedBackupDestinationAccess()
            destinationURL = access.url
            stopAccessing = access.stop
        }
        defer { stopAccessing() }

        let report = try backupService.prune(
            destinationURL: destinationURL,
            policy: backupRetentionPolicy,
            dryRun: dryRun
        )
        backupStorageStats = try backupService.storageStats(destinationURL: destinationURL)
        backupSnapshotSummaries = try backupService.snapshotSummaries(destinationURL: destinationURL)
        recordLog(
            level: report.hasWork ? .warning : .info,
            source: source,
            category: "retention",
            message: dryRun ? "Backup cleanup dry run completed" : "Backup cleanup completed",
            metadata: [
                "snapshots": "\(report.snapshotsSelected)",
                "rawBlobs": "\(report.rawBlobsSelected)",
                "bytes": "\(report.bytesSelected)",
            ]
        )
        return report
    }

    func performBackupRestore(
        snapshotPath: String,
        destinationPathOverride: String? = nil,
        sessionIDs: [String] = [],
        source: String = "CLI"
    ) async throws -> CodexConversationRestoreResult {
        let backupDestinationURL: URL
        let stopAccessing: () -> Void
        if let destinationPathOverride = destinationPathOverride?.trimmingCharacters(in: .whitespacesAndNewlines),
           !destinationPathOverride.isEmpty {
            backupDestinationURL = URL(fileURLWithPath: destinationPathOverride, isDirectory: true)
            stopAccessing = {}
        } else {
            let access = try resolvedBackupDestinationAccess()
            backupDestinationURL = access.url
            stopAccessing = access.stop
        }
        defer { stopAccessing() }

        let result = try backupService.restoreSnapshot(
            snapshotOrManifestURL: URL(fileURLWithPath: snapshotPath),
            backupDestinationURL: backupDestinationURL,
            sessionIDs: sessionIDs
        )
        backupStorageStats = try backupService.storageStats(destinationURL: backupDestinationURL)
        backupSnapshotSummaries = try backupService.snapshotSummaries(destinationURL: backupDestinationURL)
        backupLastSummary = backupRestoreSummaryText(result)
        recordLog(
            level: result.conflictedSessions > 0 ? .warning : .success,
            source: source,
            category: "restore",
            message: "Codex conversations restored from backup",
            metadata: [
                "restored": "\(result.restoredSessions)",
                "skipped": "\(result.skippedSessions)",
                "conflicted": "\(result.conflictedSessions)",
                "snapshot": result.snapshotPath,
            ]
        )
        return result
    }

    func createSession() async {
        let prompt = draftPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        let cwd = selectedWorkspacePath.isEmpty ? (workspaces.first?.path ?? NSHomeDirectory()) : selectedWorkspacePath

        do {
            let session = try await startSession(cwd: cwd, prompt: prompt, source: "Mac")
            draftPrompt = ""
            selectedSection = .sessions
            selectedSessionID = session.id
            await refresh()
        } catch {
            recordLog(level: .error, source: "Mac", category: "session", message: "Failed to start Codex session from Mac", detail: error.localizedDescription)
            alertMessage = error.localizedDescription
        }
    }

    func startSession(cwd: String, prompt: String, source: String) async throws -> AgentSession {
        let session = try await backend.startSession(AgentStartSessionRequest(
            cwd: cwd,
            prompt: prompt,
            provider: .codex,
            model: codexModel
        ))
        recordLog(
            level: .success,
            source: source,
            category: "session",
            message: "Started Codex session from \(source)",
            metadata: ["sessionID": session.id, "cwd": cwd]
        )
        return session
    }

    func sendDraftMessage() async {
        let text = draftMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let session = selectedSession else { return }

        do {
            let updated = try await sendMessage(sessionID: session.id, text: text, source: "Mac")
            draftMessage = ""
            selectedSessionID = updated.id
            await refresh()
        } catch {
            recordLog(level: .error, source: "Mac", category: "session", message: "Failed to send message from Mac", detail: error.localizedDescription)
            alertMessage = error.localizedDescription
        }
    }

    func sendMessage(sessionID: String, text: String, source: String) async throws -> AgentSession {
        let updated = try await backend.sendMessage(
            sessionID: sessionID,
            request: AgentSessionMessageRequest(text: text)
        )
        recordLog(
            level: .success,
            source: source,
            category: "session",
            message: "Sent message from \(source)",
            metadata: ["sessionID": updated.id]
        )
        return updated
    }

    func approveSelected(forSession: Bool) async {
        guard let session = selectedSession else { return }
        do {
            _ = try await backend.approve(
                sessionID: session.id,
                request: AgentApprovalRequest(scope: forSession ? "session" : "once")
            )
            recordLog(
                level: .info,
                source: "Mac",
                category: "approval",
                message: forSession ? "Approved session from Mac" : "Approved once from Mac",
                metadata: ["sessionID": session.id]
            )
            await refresh()
        } catch {
            recordLog(level: .error, source: "Mac", category: "approval", message: "Failed to approve from Mac", detail: error.localizedDescription)
            alertMessage = error.localizedDescription
        }
    }

    func denySelected() async {
        guard let session = selectedSession else { return }
        do {
            _ = try await backend.deny(
                sessionID: session.id,
                request: AgentDenyRequest(reason: text.t("由 Mac 应用拒绝", "Denied from the Mac app"))
            )
            recordLog(
                level: .warning,
                source: "Mac",
                category: "approval",
                message: "Denied request from Mac",
                metadata: ["sessionID": session.id]
            )
            await refresh()
        } catch {
            recordLog(level: .error, source: "Mac", category: "approval", message: "Failed to deny from Mac", detail: error.localizedDescription)
            alertMessage = error.localizedDescription
        }
    }

    func saveCodexAppServerToken() async {
        let token = codexAppServerToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            alertMessage = text.t("请输入 Codex App Server token。", "Enter a Codex App Server token.")
            return
        }

        codexAppServerCredentialStore.saveToken(token)
        codexAppServerToken = ""
        hasCodexAppServerToken = codexAppServerCredentialStore.hasToken
        updateCodexConfiguration()
        recordLog(level: .success, source: "Mac", category: "codex-app-server", message: "Codex app-server token saved to Keychain")
        await refresh()
    }

    func clearCodexAppServerToken() async {
        codexAppServerCredentialStore.deleteToken()
        codexAppServerToken = ""
        hasCodexAppServerToken = false
        updateCodexConfiguration()
        recordLog(level: .warning, source: "Mac", category: "codex-app-server", message: "Codex app-server token cleared")
        await refresh()
    }

    func checkCodexAppServerConnection() async {
        do {
            let endpoint = try CodexAppServerEndpoint(codexAppServerEndpoint)
            let checker = CodexAppServerWebSocketHealthChecker(
                authentication: CodexAppServerAuthentication(
                    bearerToken: codexAppServerCredentialStore.loadToken()
                )
            )
            let status = await checker.check(endpoint)
            switch status.state {
            case .reachable:
                codexAppServerStatusText = text.t("连接正常", "Connected")
                recordLog(
                    level: .success,
                    source: "Mac",
                    category: "codex-app-server",
                    message: "Codex app-server health check succeeded",
                    metadata: ["endpoint": endpoint.webSocketURL.absoluteString]
                )
            case .unreachable:
                let detail = status.detail ?? text.t("未知错误", "Unknown error")
                codexAppServerStatusText = text.t("不可达：\(detail)", "Unreachable: \(detail)")
                recordLog(
                    level: .error,
                    source: "Mac",
                    category: "codex-app-server",
                    message: "Codex app-server health check failed",
                    detail: detail,
                    metadata: ["endpoint": endpoint.webSocketURL.absoluteString]
                )
                alertMessage = text.t("Codex App Server 不可达：\(detail)", "Codex App Server is unreachable: \(detail)")
            }
        } catch {
            codexAppServerStatusText = text.t("配置无效", "Invalid configuration")
            recordLog(
                level: .error,
                source: "Mac",
                category: "codex-app-server",
                message: "Codex app-server endpoint is invalid",
                detail: error.localizedDescription
            )
            alertMessage = error.localizedDescription
        }
    }

    func setTelegramSessionSubscription(
        _ isSubscribed: Bool,
        session: AgentSession,
        subscription: TelegramSubscription
    ) async {
        if isSubscribed {
            telegramSubscriptionStore.watchSession(
                userID: subscription.userID,
                chatID: subscription.chatID,
                sessionID: session.id
            )
        } else {
            telegramSubscriptionStore.unwatchSession(
                userID: subscription.userID,
                chatID: subscription.chatID,
                sessionID: session.id
            )
        }
        recordTelegramSubscriptionChange(
            level: isSubscribed ? .success : .warning,
            message: isSubscribed ? "Session subscription enabled" : "Session subscription disabled",
            metadata: ["userID": subscription.userID, "sessionID": session.id]
        )
    }

    func setTelegramProjectSubscription(
        _ isSubscribed: Bool,
        session: AgentSession,
        subscription: TelegramSubscription
    ) async {
        let projectID = TelegramSubscriptionStore.projectID(for: session)
        if isSubscribed {
            telegramSubscriptionStore.watchProject(
                userID: subscription.userID,
                chatID: subscription.chatID,
                projectID: projectID
            )
        } else {
            telegramSubscriptionStore.unwatchProject(
                userID: subscription.userID,
                chatID: subscription.chatID,
                projectID: projectID
            )
        }
        recordTelegramSubscriptionChange(
            level: isSubscribed ? .success : .warning,
            message: isSubscribed ? "Project subscription enabled" : "Project subscription disabled",
            metadata: ["userID": subscription.userID, "projectID": projectID]
        )
    }

    func clearTelegramSessionSubscriptions(subscription: TelegramSubscription) async {
        telegramSubscriptionStore.clearNotificationSubscriptions(
            userID: subscription.userID,
            chatID: subscription.chatID
        )
        recordTelegramSubscriptionChange(
            level: .warning,
            message: "All session subscriptions disabled",
            metadata: ["userID": subscription.userID]
        )
    }

    func sendTelegramTestNotification() async {
        guard let service = await telegramDeliveryServiceForOneShotSend() else { return }
        let message = text.t(
            "这是一条 AgentControlMac Telegram 测试推送。",
            "This is an AgentControlMac Telegram test push."
        )
        let session = AgentSession(
            id: "telegram-test-\(Int(Date().timeIntervalSince1970))",
            provider: .codex,
            phase: .waitingForInput,
            cwd: NSHomeDirectory(),
            displayTitle: text.t("AgentControlMac 测试推送", "AgentControlMac test push"),
            lastMessage: message,
            hasCompletedAssistantReply: true,
            conversation: [
                AgentConversationItem(kind: .assistant, text: message),
            ],
            lastActivity: Date()
        )
        let deliveries = await service.notify(
            kind: .completed,
            session: session,
            disableNotification: telegramSilentNotifications
        )
        recordTelegramDeliveryResults(deliveries, kind: .completed, session: session, isTest: true)
    }

    func toggleTelegram() async {
        if isTelegramRunning {
            await stopTelegram()
            return
        }

        await startTelegram(persistSwitchState: true)
    }

    func saveTelegramToken() async {
        guard savePendingTelegramTokenIfNeeded() else {
            alertMessage = text.t("请输入 Telegram Bot Token。", "Enter a Telegram Bot Token.")
            return
        }

        recordLog(level: .success, source: "Mac", category: "telegram", message: "Telegram bot token saved to Keychain")
        if isTelegramRunning {
            await restartTelegram()
        } else {
            await refresh()
        }
    }

    func clearTelegramToken() async {
        telegramCredentialStore.deleteToken()
        telegramToken = ""
        hasTelegramToken = false
        defaults.set(false, forKey: DefaultsKeys.telegramEnabled)
        telegramService?.stop()
        telegramService = nil
        recordLog(level: .warning, source: "Mac", category: "telegram", message: "Telegram bot token cleared")
        await refresh()
    }

    private func startTelegram(persistSwitchState: Bool) async {
        _ = savePendingTelegramTokenIfNeeded()

        guard let token = telegramCredentialStore.loadToken() else {
            if persistSwitchState {
                defaults.set(false, forKey: DefaultsKeys.telegramEnabled)
            }
            telegramStatus = .failed(message: "Missing Telegram bot token")
            recordLog(level: .error, source: "Telegram", category: "startup", message: "Telegram token missing")
            alertMessage = text.t("请先保存 Telegram Bot Token。", "Save the Telegram Bot Token first.")
            return
        }

        let allowedUsers = parsedAllowedTelegramUsers()
        guard !allowedUsers.isEmpty else {
            if persistSwitchState {
                defaults.set(false, forKey: DefaultsKeys.telegramEnabled)
            }
            telegramStatus = .failed(message: "Missing Telegram allowed user")
            recordLog(level: .warning, source: "Telegram", category: "startup", message: "Telegram allowed user list is empty")
            alertMessage = text.t("请输入至少一个 Telegram 用户 ID。", "Enter at least one Telegram user ID.")
            return
        }

        let service = makeTelegramService(token: token)
        telegramService = service
        service.start()
        if persistSwitchState {
            defaults.set(true, forKey: DefaultsKeys.telegramEnabled)
        }
        recordLog(level: .info, source: "Telegram", category: "startup", message: "Telegram service starting")
        await refresh()
    }

    private func restartTelegram() async {
        telegramService?.stop()
        telegramService = nil
        await startTelegram(persistSwitchState: true)
    }

    private func stopTelegram() async {
        defaults.set(false, forKey: DefaultsKeys.telegramEnabled)
        telegramService?.stop()
        telegramService = nil
        recordLog(level: .info, source: "Telegram", category: "startup", message: "Telegram service stopped")
        await refresh()
    }

    private func telegramDeliveryServiceForOneShotSend() async -> TelegramControlService? {
        _ = savePendingTelegramTokenIfNeeded()

        guard let token = telegramCredentialStore.loadToken() else {
            telegramLastDeliverySummary = text.t(
                "测试失败：请先保存 Telegram Bot Token。",
                "Test failed: save the Telegram Bot Token first."
            )
            alertMessage = text.t("请先保存 Telegram Bot Token。", "Save the Telegram Bot Token first.")
            return nil
        }

        guard !parsedAllowedTelegramUsers().isEmpty else {
            telegramLastDeliverySummary = text.t(
                "测试失败：请先添加至少一个允许用户 ID。",
                "Test failed: add at least one allowed user ID first."
            )
            alertMessage = text.t("请输入至少一个 Telegram 用户 ID。", "Enter at least one Telegram user ID.")
            return nil
        }

        return telegramService ?? makeTelegramService(token: token)
    }

    private func savePendingTelegramTokenIfNeeded() -> Bool {
        let typedToken = telegramToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typedToken.isEmpty else { return telegramCredentialStore.hasToken }
        telegramCredentialStore.saveToken(typedToken)
        telegramToken = ""
        hasTelegramToken = telegramCredentialStore.hasToken
        return true
    }

    private func makeTelegramService(token: String) -> TelegramControlService {
        TelegramControlService(
            token: token,
            allowedUserIDsProvider: { [defaults] in
                Self.parsedTelegramUserIDs(
                    from: defaults.string(forKey: DefaultsKeys.telegramAllowedUsers) ?? ""
                )
            },
            backend: backend,
            subscriptionStore: telegramSubscriptionStore,
            messageLanguageProvider: { [defaults] in
                TelegramMessageLanguage(rawValue: defaults.string(forKey: DefaultsKeys.telegramMessageLanguage) ?? "")
                    ?? TelegramMessageLanguage.defaultValue
            }
        )
    }

    func refreshLogs() async {
        do {
            logEntries = try runtimeLogStore.loadCachedEntries()
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func clearLogCache() async {
        do {
            logEntries = try runtimeLogStore.clearCache()
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func runCodexConversationBackup(
        scope: CodexConversationBackupScope,
        source: String,
        updateLastRun: Bool = true
    ) async {
        guard backupFeatureEnabled else {
            backupLastSummary = text.t("备份功能已关闭。", "Backup is disabled.")
            recordLog(level: .info, source: source, category: "backup", message: "Codex backup skipped because feature is disabled")
            return
        }

        guard !isBackupRunning else {
            backupLastSummary = text.t("已有备份正在运行。", "A backup is already running.")
            return
        }

        isBackupRunning = true
        backupLastSummary = text.t(
            "正在备份 Codex 对话，请稍候。",
            "Backing up Codex conversations. Please wait."
        )
        defer { isBackupRunning = false }

        do {
            _ = try await performCodexConversationBackup(
                scope: scope,
                updateLastRun: updateLastRun,
                source: source
            )
        } catch {
            backupLastSummary = text.t("备份失败：\(error.localizedDescription)", "Backup failed: \(error.localizedDescription)")
            recordLog(level: .error, source: "Backup", category: "backup", message: "Codex backup failed", detail: error.localizedDescription)
            alertMessage = error.localizedDescription
        }
    }

    private func storeBackupDestination(_ url: URL) throws {
        try CodexConversationBackupService.ensureDestinationWritable(url)
        let bookmark = try url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        defaults.set(bookmark, forKey: DefaultsKeys.codexBackupDestinationBookmark)
        backupDestinationPath = url.path
        recordLog(
            level: .success,
            source: "Backup",
            category: "permission",
            message: "Backup destination permission saved",
            metadata: ["destination": url.path]
        )
    }

    private func ensureBackupDestinationPermissionIfNeeded() async -> Bool {
        do {
            let access = try resolvedBackupDestinationAccess()
            defer { access.stop() }
            try CodexConversationBackupService.ensureDestinationWritable(access.url)
            return true
        } catch {
            chooseBackupDestination()
            do {
                let access = try resolvedBackupDestinationAccess()
                defer { access.stop() }
                try CodexConversationBackupService.ensureDestinationWritable(access.url)
                return true
            } catch {
                backupLastSummary = text.t("备份路径不可写。", "Backup destination is not writable.")
                recordLog(level: .error, source: "Backup", category: "permission", message: "Backup destination is not writable", detail: error.localizedDescription)
                alertMessage = error.localizedDescription
                return false
            }
        }
    }

    private func resolvedBackupDestinationAccess() throws -> BackupDestinationAccess {
        if let bookmark = defaults.data(forKey: DefaultsKeys.codexBackupDestinationBookmark) {
            var stale = false
            let url = try URL(
                resolvingBookmarkData: bookmark,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            )
            let didAccess = url.startAccessingSecurityScopedResource()
            if stale {
                try storeBackupDestination(url)
            }
            return BackupDestinationAccess(url: url, stop: {
                if didAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            })
        }

        return BackupDestinationAccess(
            url: URL(fileURLWithPath: backupDestinationPath, isDirectory: true),
            stop: {}
        )
    }

    private func backupSummaryText(_ result: CodexConversationBackupResult) -> String {
        let cleanupText: String
        if let report = result.pruneReport, report.hasWork {
            cleanupText = text.isChinese
                ? " 已清理 \(report.snapshotsSelected) 个旧备份点和 \(report.rawBlobsSelected) 个孤立原始块。"
                : " Cleaned up \(report.snapshotsSelected) old snapshot(s) and \(report.rawBlobsSelected) orphan raw blob(s)."
        } else {
            cleanupText = ""
        }
        if text.isChinese {
            return "已备份 \(result.sessionCount) 个 Codex 对话到 \(result.destinationPath)。\(cleanupText)"
        }
        return "Backed up \(result.sessionCount) Codex conversation(s) to \(result.destinationPath).\(cleanupText)"
    }

    private func backupPruneSummaryText(_ report: CodexConversationBackupPruneReport) -> String {
        let sizeText = Self.byteCountFormatter.string(fromByteCount: report.bytesSelected)
        if report.dryRun {
            if text.isChinese {
                return "试算清理：将移动 \(report.snapshotsSelected) 个备份点和 \(report.rawBlobsSelected) 个孤立原始块到废纸篓，预计释放 \(sizeText)。"
            }
            return "Cleanup dry run: \(report.snapshotsSelected) snapshot(s) and \(report.rawBlobsSelected) orphan raw blob(s) would move to Trash, freeing \(sizeText)."
        }
        if text.isChinese {
            return "已清理 \(report.snapshotsSelected) 个备份点和 \(report.rawBlobsSelected) 个孤立原始块，释放 \(sizeText)。"
        }
        return "Cleaned up \(report.snapshotsSelected) snapshot(s) and \(report.rawBlobsSelected) orphan raw blob(s), freeing \(sizeText)."
    }

    private func backupRestoreSummaryText(_ result: CodexConversationRestoreResult) -> String {
        let safetyText: String
        if let safetyBackupPath = result.safetyBackupPath {
            safetyText = text.isChinese
                ? " 修改前状态已备份到 \(safetyBackupPath)。"
                : " Previous state was copied to \(safetyBackupPath)."
        } else {
            safetyText = ""
        }
        if text.isChinese {
            return "已恢复 \(result.restoredSessions) 个 Codex 对话，跳过 \(result.skippedSessions) 个已存在对话，\(result.conflictedSessions) 个存在冲突。\(safetyText)"
        }
        return "Restored \(result.restoredSessions) Codex conversation(s), skipped \(result.skippedSessions) existing conversation(s), with \(result.conflictedSessions) conflict(s).\(safetyText)"
    }

    private func configureBackupAutomationLoop() {
        backupAutomationTask?.cancel()
        backupAutomationTask = nil
        guard backupFeatureEnabled, backupAutomationMode == .interval else { return }
        backupAutomationTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.performIntervalBackupIfNeeded()
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
    }

    private func performIntervalBackupIfNeeded() async {
        guard backupFeatureEnabled, backupAutomationMode == .interval, !isBackupRunning else { return }
        let shouldRun = BackupScheduleParser.shouldRun(
            lastRunAt: backupLastRunAt(),
            interval: backupScheduleInterval,
            unit: backupScheduleUnit,
            time: backupScheduleTime,
            weekday: backupScheduleWeekday,
            monthDay: backupScheduleMonthDay,
            yearMonth: backupScheduleYearMonth,
            yearDay: backupScheduleYearDay
        )
        guard shouldRun else {
            return
        }
        guard let scope = resolvedAutomaticBackupScope() else {
            return
        }
        await runCodexConversationBackup(scope: scope, source: "Backup")
    }

    private func resolvedImmediateBackupScope() -> CodexConversationBackupScope {
        switch backupScopeSelection {
        case .all:
            return .all
        case .session:
            let sessionIDs = backupScopeSessionIDs.sorted()
            guard !sessionIDs.isEmpty else { return .all }
            return sessionIDs.count == 1 ? .session(id: sessionIDs[0]) : .sessions(ids: sessionIDs)
        case .project:
            let projectPaths = backupScopeProjectPaths.sorted()
            guard !projectPaths.isEmpty else { return .all }
            return projectPaths.count == 1 ? .project(path: projectPaths[0]) : .projects(paths: projectPaths)
        }
    }

    private func resolvedAutomaticBackupScope() -> CodexConversationBackupScope? {
        switch backupScopeSelection {
        case .all:
            return .all
        case .session:
            let sessionIDs = backupScopeSessionIDs.sorted()
            guard !sessionIDs.isEmpty else {
                backupLastSummary = text.t(
                    "定时备份已跳过：请选择要备份的对话。",
                    "Timed backup skipped: choose a conversation to back up."
                )
                return nil
            }
            return sessionIDs.count == 1 ? .session(id: sessionIDs[0]) : .sessions(ids: sessionIDs)
        case .project:
            let projectPaths = backupScopeProjectPaths.sorted()
            guard !projectPaths.isEmpty else {
                backupLastSummary = text.t(
                    "定时备份已跳过：请选择要备份的项目。",
                    "Timed backup skipped: choose a project to back up."
                )
                return nil
            }
            return projectPaths.count == 1 ? .project(path: projectPaths[0]) : .projects(paths: projectPaths)
        }
    }

    private func handleConditionalBackups(
        previous: [String: AgentSession],
        current: [AgentSession]
    ) async {
        guard backupFeatureEnabled, backupAutomationMode == .onCompletion else { return }
        for session in current {
            guard let marker = backupConditionMarker(for: session, previous: previous[session.id]),
                  !automaticBackupMarkers.contains(marker) else {
                continue
            }
            automaticBackupMarkers.insert(marker)
            await runCodexConversationBackup(scope: .session(id: session.id), source: "Backup")
        }
    }

    private func backupConditionMarker(
        for session: AgentSession,
        previous: AgentSession?
    ) -> String? {
        if let marker = session.failureMarker {
            return "failed:\(session.id):\(marker)"
        }
        guard session.hasCompletedAssistantReply, !session.phase.isActive else { return nil }
        guard previous?.hasCompletedAssistantReply != true || previous?.lastActivity != session.lastActivity else {
            return nil
        }
        return "completed:\(session.id):\(session.lastActivity.timeIntervalSince1970)"
    }

    private func markBackupRun() {
        defaults.set(Date().timeIntervalSince1970, forKey: DefaultsKeys.codexBackupLastRunAt)
    }

    private func backupLastRunAt() -> Date? {
        let timestamp = defaults.double(forKey: DefaultsKeys.codexBackupLastRunAt)
        guard timestamp > 0 else { return nil }
        return Date(timeIntervalSince1970: timestamp)
    }

    func parsedAllowedTelegramUsers() -> [String] {
        Self.parsedTelegramUserIDs(from: telegramAllowedUsers)
    }

    private func refreshTelegramSubscriptions(resetNoRecipientMarkers: Bool = false) {
        telegramSubscriptions = telegramSubscriptionStore.configurableSubscriptions(
            forAllowedUserIDs: parsedAllowedTelegramUsers()
        )
        if resetNoRecipientMarkers {
            telegramNotificationAttempts.resetNoRecipientMarkers()
        }
    }

    private func cleanupArchivedSessionSubscriptions(_ archivedSessionIDs: Set<String>) {
        let cleanup = telegramSubscriptionStore.removeArchivedSessionReferences(archivedSessionIDs)
        guard cleanup.didChange else { return }
        refreshTelegramSubscriptions(resetNoRecipientMarkers: true)
        recordLog(
            level: .info,
            source: "Telegram",
            category: "subscription",
            message: "Archived sessions unsubscribed",
            metadata: [
                "archivedSessionCount": "\(archivedSessionIDs.count)",
                "removedSessionReferences": "\(cleanup.removedSessionReferenceCount)",
                "clearedActiveSessions": "\(cleanup.clearedActiveSessionCount)",
            ]
        )
    }

    private func recordTelegramSubscriptionChange(
        level: RuntimeLogLevel,
        message: String,
        metadata: [String: String]
    ) {
        refreshTelegramSubscriptions(resetNoRecipientMarkers: true)
        recordLog(
            level: level,
            source: "Telegram",
            category: "subscription",
            message: message,
            metadata: metadata
        )
    }

    private static func parsedTelegramUserIDs(from rawValue: String) -> [String] {
        let ids = rawValue
            .split { character in
                character == "," || character == "\n" || character == " "
            }
            .map(String.init)
            .compactMap(TelegramAccessPolicy.normalizedUserID(_:))
        return Array(Set(ids)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func startRefreshLoop() {
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }

    private func restoreServiceSwitches() async {
        if defaults.bool(forKey: DefaultsKeys.telegramEnabled) {
            await startTelegram(persistSwitchState: false)
        }

        if defaults.bool(forKey: DefaultsKeys.lanEnabled) {
            await startGateway(persistSwitchState: false)
        }
    }

    private func updateCodexConfiguration() {
        let configuration = currentRuntimeConfiguration()
        Task {
            await prepareCodexRuntimeIfNeeded(configuration)
            await backend.updateConfiguration(configuration)
        }
    }

    private func currentRuntimeConfiguration() -> CodexRuntimeConfiguration {
        let appServerAuthToken = codexRuntimeMode == .appServer
            ? codexAppServerCredentialStore.loadToken()
            : nil
        return CodexRuntimeConfiguration(
            mode: codexRuntimeMode,
            executablePath: codexExecutablePath,
            model: codexModel,
            reasoningEffort: codexReasoningEffort,
            fullAuto: codexFullAuto,
            skipGitRepoCheck: codexSkipGitRepoCheck,
            appServerEndpoint: codexAppServerEndpoint,
            appServerAuthToken: appServerAuthToken
        )
    }

    private func prepareCodexRuntimeIfNeeded(_ configuration: CodexRuntimeConfiguration) async {
        guard configuration.mode == .appServer else {
            appServerProcess.stop()
            return
        }

        do {
            let endpoint = try CodexAppServerEndpoint(configuration.appServerEndpoint).webSocketURL
            guard endpoint.isLoopbackWebSocket else { return }
            try await appServerProcess.ensureRunning(
                executablePath: configuration.executablePath,
                endpoint: endpoint.absoluteString
            )
            recordLog(level: .success, source: "Mac", category: "codex-app-server", message: "Local Codex app-server is running", metadata: ["endpoint": endpoint.absoluteString])
        } catch {
            recordLog(level: .error, source: "Mac", category: "codex-app-server", message: "Failed to prepare local Codex app-server", detail: error.localizedDescription)
        }
    }

    private func publishSessionSnapshot() async {
        guard !isPublishingSessionSnapshot else { return }
        isPublishingSessionSnapshot = true
        defer { isPublishingSessionSnapshot = false }

        do {
            let previousSessions = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
            let latestSessions = try await backend.listSessions()
            sessions = latestSessions
            if selectedSessionID == nil {
                selectedSessionID = latestSessions.first?.id
            }
            await gateway?.broadcastSessions(latestSessions)
            await handleConditionalBackups(previous: previousSessions, current: latestSessions)
            await notifySessionTransitions(previous: previousSessions, current: latestSessions)
        } catch {
            recordLog(level: .error, source: "Mac", category: "session", message: "Failed to publish session update", detail: error.localizedDescription)
        }
    }

    private func refreshLaunchAtLoginStatus() {
        let snapshot = LoginItemController.statusSnapshot()
        launchAtLogin = snapshot.isRequested
        launchAtLoginStatusKind = snapshot.kind
    }

    private func reloadSharedConfigurationFromStorage() {
        let previousCodexTokenState = hasCodexAppServerToken
        codexAppServerCredentialStore.refreshState()
        hasCodexAppServerToken = codexAppServerCredentialStore.hasToken
        if hasCodexAppServerToken != previousCodexTokenState {
            updateCodexConfiguration()
        }

        telegramCredentialStore.refreshState()
        hasTelegramToken = telegramCredentialStore.hasToken

        let storedRuntimeMode = defaults.string(forKey: DefaultsKeys.codexRuntimeMode)
        let resolvedRuntimeMode = CodexRuntimeMode(rawValue: storedRuntimeMode ?? "") ?? codexRuntimeMode
        if codexRuntimeMode != resolvedRuntimeMode {
            codexRuntimeMode = resolvedRuntimeMode
        }

        let defaultConfiguration = CodexRuntimeConfiguration.default
        let storedExecutablePath = defaults.string(forKey: DefaultsKeys.codexExecutablePath)
        let resolvedExecutablePath = storedExecutablePath?.isEmpty == false
            ? storedExecutablePath!
            : defaultConfiguration.executablePath
        if codexExecutablePath != resolvedExecutablePath {
            codexExecutablePath = resolvedExecutablePath
        }

        let storedEndpoint = defaults.string(forKey: DefaultsKeys.codexAppServerEndpoint)
        let resolvedEndpoint = storedEndpoint?.isEmpty == false
            ? storedEndpoint!
            : defaultConfiguration.appServerEndpoint
        if codexAppServerEndpoint != resolvedEndpoint {
            codexAppServerEndpoint = resolvedEndpoint
        }

        let storedModel = defaults.string(forKey: DefaultsKeys.codexModel)
        let resolvedModel = storedModel?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? storedModel!
            : defaultConfiguration.model
        if codexModel != resolvedModel {
            codexModel = resolvedModel
        }

        let resolvedReasoningEffort = CodexRuntimeConfiguration.normalizedReasoningEffort(
            defaults.string(forKey: DefaultsKeys.codexReasoningEffort)
                ?? defaultConfiguration.reasoningEffort
        )
        if codexReasoningEffort != resolvedReasoningEffort {
            codexReasoningEffort = resolvedReasoningEffort
        }

        let resolvedFullAuto = Self.boolDefault(
            defaults: defaults,
            key: DefaultsKeys.codexFullAuto,
            defaultValue: defaultConfiguration.fullAuto
        )
        if codexFullAuto != resolvedFullAuto {
            codexFullAuto = resolvedFullAuto
        }

        let resolvedSkipGitRepoCheck = Self.boolDefault(
            defaults: defaults,
            key: DefaultsKeys.codexSkipGitRepoCheck,
            defaultValue: defaultConfiguration.skipGitRepoCheck
        )
        if codexSkipGitRepoCheck != resolvedSkipGitRepoCheck {
            codexSkipGitRepoCheck = resolvedSkipGitRepoCheck
        }

        let resolvedShowDockIcon = DockIconController.savedShowDockIcon(defaults: defaults)
        if showDockIcon != resolvedShowDockIcon {
            showDockIcon = resolvedShowDockIcon
        }

        let resolvedLanguagePreference = defaults.string(forKey: DefaultsKeys.appLanguagePreference)
            ?? AppLanguagePreference.system.rawValue
        if appLanguagePreference != resolvedLanguagePreference {
            appLanguagePreference = resolvedLanguagePreference
        }

        let resolvedTelegramAllowedUsers = defaults.string(forKey: DefaultsKeys.telegramAllowedUsers) ?? ""
        if telegramAllowedUsers != resolvedTelegramAllowedUsers {
            telegramAllowedUsers = resolvedTelegramAllowedUsers
        }

        let resolvedTelegramMessageLanguage = defaults.string(forKey: DefaultsKeys.telegramMessageLanguage)
            ?? TelegramMessageLanguage.defaultValue.rawValue
        if telegramMessageLanguage != resolvedTelegramMessageLanguage {
            telegramMessageLanguage = resolvedTelegramMessageLanguage
        }

        let resolvedSilentNotifications = Self.boolDefault(
            defaults: defaults,
            key: DefaultsKeys.telegramSilentNotifications,
            defaultValue: false
        )
        if telegramSilentNotifications != resolvedSilentNotifications {
            telegramSilentNotifications = resolvedSilentNotifications
        }

        let storedBackupDestinationPath = defaults.string(forKey: DefaultsKeys.codexBackupDestinationPath)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedBackupDestinationPath = storedBackupDestinationPath?.isEmpty == false
            ? storedBackupDestinationPath!
            : CodexConversationBackupService.defaultDestinationURL().path
        if backupDestinationPath != resolvedBackupDestinationPath {
            backupDestinationPath = resolvedBackupDestinationPath
        }

        let resolvedBackupFeatureEnabled = Self.boolDefault(
            defaults: defaults,
            key: DefaultsKeys.codexBackupFeatureEnabled,
            defaultValue: true
        )
        if backupFeatureEnabled != resolvedBackupFeatureEnabled {
            backupFeatureEnabled = resolvedBackupFeatureEnabled
        }

        let resolvedBackupMode = AgentControlBackupAutomationMode(
            rawValue: defaults.string(forKey: DefaultsKeys.codexBackupAutomationMode) ?? ""
        ) ?? .off
        if backupAutomationMode != resolvedBackupMode {
            backupAutomationMode = resolvedBackupMode
        }

        let resolvedBackupScope = AgentControlBackupScopeSelection(
            rawValue: defaults.string(forKey: DefaultsKeys.codexBackupScope) ?? ""
        ) ?? .all
        if backupScopeSelection != resolvedBackupScope {
            backupScopeSelection = resolvedBackupScope
        }

        let resolvedBackupScopeSessionIDs = Self.storedStringSet(
            defaults: defaults,
            listKey: DefaultsKeys.codexBackupScopeSessionIDs,
            legacyKey: DefaultsKeys.codexBackupScopeSessionID
        )
        if backupScopeSessionIDs != resolvedBackupScopeSessionIDs {
            backupScopeSessionIDs = resolvedBackupScopeSessionIDs
        }

        let resolvedBackupScopeProjectPaths = Self.storedProjectPathSet(
            defaults: defaults,
            listKey: DefaultsKeys.codexBackupScopeProjectPaths,
            legacyKey: DefaultsKeys.codexBackupScopeProjectPath
        )
        if backupScopeProjectPaths != resolvedBackupScopeProjectPaths {
            backupScopeProjectPaths = resolvedBackupScopeProjectPaths
        }

        let resolvedBackupTime = defaults.object(forKey: DefaultsKeys.codexBackupScheduleTime) as? Date
            ?? backupScheduleTime
        if backupScheduleTime != resolvedBackupTime {
            backupScheduleTime = resolvedBackupTime
        }

        let resolvedBackupWeekday = BackupScheduleParser.normalizedWeekday(
            defaults.object(forKey: DefaultsKeys.codexBackupScheduleWeekday) as? Int
                ?? backupScheduleWeekday
        )
        if backupScheduleWeekday != resolvedBackupWeekday {
            backupScheduleWeekday = resolvedBackupWeekday
        }

        let resolvedBackupMonthDay = BackupScheduleParser.normalizedMonthDay(
            defaults.object(forKey: DefaultsKeys.codexBackupScheduleMonthDay) as? Int
                ?? backupScheduleMonthDay
        )
        if backupScheduleMonthDay != resolvedBackupMonthDay {
            backupScheduleMonthDay = resolvedBackupMonthDay
        }

        let resolvedBackupYearMonth = BackupScheduleParser.normalizedMonth(
            defaults.object(forKey: DefaultsKeys.codexBackupScheduleYearMonth) as? Int
                ?? backupScheduleYearMonth
        )
        if backupScheduleYearMonth != resolvedBackupYearMonth {
            backupScheduleYearMonth = resolvedBackupYearMonth
        }

        let resolvedBackupYearDay = BackupScheduleParser.normalizedYearDay(
            defaults.object(forKey: DefaultsKeys.codexBackupScheduleYearDay) as? Int
                ?? backupScheduleYearDay,
            month: resolvedBackupYearMonth
        )
        if backupScheduleYearDay != resolvedBackupYearDay {
            backupScheduleYearDay = resolvedBackupYearDay
        }

        let storedBackupScheduleText = defaults.string(forKey: DefaultsKeys.codexBackupScheduleText)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedBackupSchedule = storedBackupScheduleText.flatMap {
            BackupScheduleParser.parse($0, time: resolvedBackupTime)
        }
        let storedBackupScheduleUnit = defaults.string(forKey: DefaultsKeys.codexBackupScheduleUnit)
            .flatMap(BackupScheduleUnit.init(rawValue:))
        let fallbackBackupScheduleComponents = BackupScheduleParser.scheduleComponents(
            forMinutes: defaults.object(forKey: DefaultsKeys.codexBackupIntervalMinutes) as? Int ?? backupIntervalMinutes
        )
        let resolvedBackupScheduleUnit = storedBackupScheduleUnit
            ?? parsedBackupSchedule?.unit
            ?? fallbackBackupScheduleComponents.unit
        if backupScheduleUnit != resolvedBackupScheduleUnit {
            backupScheduleUnit = resolvedBackupScheduleUnit
        }

        let resolvedBackupScheduleInterval = BackupScheduleParser.normalizedInterval(
            defaults.object(forKey: DefaultsKeys.codexBackupScheduleInterval) as? Int
                ?? parsedBackupSchedule?.interval
                ?? fallbackBackupScheduleComponents.interval,
            unit: resolvedBackupScheduleUnit
        )
        if backupScheduleInterval != resolvedBackupScheduleInterval {
            backupScheduleInterval = resolvedBackupScheduleInterval
        }
        syncBackupScheduleIntervalText(with: resolvedBackupScheduleInterval)

        let resolvedBackupInterval = BackupScheduleParser.normalizedMinutes(
            resolvedBackupScheduleInterval * resolvedBackupScheduleUnit.minutes
        )
        if backupIntervalMinutes != resolvedBackupInterval {
            backupIntervalMinutes = resolvedBackupInterval
        }

        let resolvedBackupScheduleText = BackupScheduleParser.displayText(
            interval: resolvedBackupScheduleInterval,
            unit: resolvedBackupScheduleUnit,
            time: resolvedBackupTime,
            weekday: resolvedBackupWeekday,
            monthDay: resolvedBackupMonthDay,
            yearMonth: resolvedBackupYearMonth,
            yearDay: resolvedBackupYearDay,
            text: text
        )
        if backupScheduleText != resolvedBackupScheduleText {
            backupScheduleText = resolvedBackupScheduleText
        }

        let resolvedBackupIncludeRawJSONL = Self.boolDefault(
            defaults: defaults,
            key: DefaultsKeys.codexBackupIncludeRawJSONL,
            defaultValue: true
        )
        if backupIncludeRawJSONL != resolvedBackupIncludeRawJSONL {
            backupIncludeRawJSONL = resolvedBackupIncludeRawJSONL
        }

        let defaultRetentionPolicy = CodexConversationBackupRetentionPolicy.default
        let resolvedBackupRetentionEnabled = Self.boolDefault(
            defaults: defaults,
            key: DefaultsKeys.codexBackupRetentionEnabled,
            defaultValue: defaultRetentionPolicy.isEnabled
        )
        if backupRetentionEnabled != resolvedBackupRetentionEnabled {
            backupRetentionEnabled = resolvedBackupRetentionEnabled
        }

        let resolvedBackupRetentionDays = CodexConversationBackupRetentionPolicy.normalizedRetentionDays(
            Self.intDefault(
                defaults: defaults,
                key: DefaultsKeys.codexBackupRetentionDays,
                defaultValue: defaultRetentionPolicy.retentionDays
            )
        )
        if backupRetentionDays != resolvedBackupRetentionDays {
            backupRetentionDays = resolvedBackupRetentionDays
        }

        let resolvedBackupRetentionMaxSessionSnapshots = CodexConversationBackupRetentionPolicy.normalizedSnapshotLimit(
            Self.intDefault(
                defaults: defaults,
                key: DefaultsKeys.codexBackupRetentionMaxSessionSnapshots,
                defaultValue: defaultRetentionPolicy.maxSessionSnapshots
            )
        )
        if backupRetentionMaxSessionSnapshots != resolvedBackupRetentionMaxSessionSnapshots {
            backupRetentionMaxSessionSnapshots = resolvedBackupRetentionMaxSessionSnapshots
        }

        let resolvedBackupRetentionMaxProjectSnapshots = CodexConversationBackupRetentionPolicy.normalizedSnapshotLimit(
            Self.intDefault(
                defaults: defaults,
                key: DefaultsKeys.codexBackupRetentionMaxProjectSnapshots,
                defaultValue: defaultRetentionPolicy.maxProjectSnapshots
            )
        )
        if backupRetentionMaxProjectSnapshots != resolvedBackupRetentionMaxProjectSnapshots {
            backupRetentionMaxProjectSnapshots = resolvedBackupRetentionMaxProjectSnapshots
        }

        let resolvedBackupRetentionMaxAllSnapshots = CodexConversationBackupRetentionPolicy.normalizedSnapshotLimit(
            Self.intDefault(
                defaults: defaults,
                key: DefaultsKeys.codexBackupRetentionMaxAllSnapshots,
                defaultValue: defaultRetentionPolicy.maxAllSnapshots
            )
        )
        if backupRetentionMaxAllSnapshots != resolvedBackupRetentionMaxAllSnapshots {
            backupRetentionMaxAllSnapshots = resolvedBackupRetentionMaxAllSnapshots
        }

        let resolvedBackupRetentionMaxSizeBytes = CodexConversationBackupRetentionPolicy.normalizedMaxSizeBytes(
            Self.int64Default(
                defaults: defaults,
                key: DefaultsKeys.codexBackupRetentionMaxSizeBytes,
                defaultValue: defaultRetentionPolicy.maxSizeBytes
            )
        )
        if backupRetentionMaxSizeBytes != resolvedBackupRetentionMaxSizeBytes {
            backupRetentionMaxSizeBytes = resolvedBackupRetentionMaxSizeBytes
        }
    }

    private func applyAppLanguage() {
        if ["未测试", "Not tested"].contains(codexAppServerStatusText) {
            codexAppServerStatusText = text.t("未测试", "Not tested")
        }
        if ["尚未发送测试推送。", "No test push has been sent."].contains(telegramLastDeliverySummary) {
            telegramLastDeliverySummary = text.t("尚未发送测试推送。", "No test push has been sent.")
        }
        if ["尚未执行备份。", "No backups have run yet."].contains(backupLastSummary) {
            backupLastSummary = text.t("尚未执行备份。", "No backups have run yet.")
        }
    }

    private func notifySessionTransitions(previous: [String: AgentSession], current: [AgentSession]) async {
        guard telegramService != nil else { return }
        for session in current {
            guard let notification = notificationKind(for: session, previous: previous[session.id]) else { continue }
            guard !telegramSubscriptionStore.recipients(
                for: session,
                allowedUserIDs: parsedAllowedTelegramUsers()
            ).isEmpty else {
                continue
            }
            guard telegramNotificationAttempts.shouldAttempt(notification.marker) else { continue }
            let deliveries = await telegramService?.notify(
                kind: notification.kind,
                session: session,
                disableNotification: telegramSilentNotifications
            ) ?? []
            if deliveries.isEmpty {
                telegramNotificationAttempts.recordNoRecipients(notification.marker)
            } else {
                telegramNotificationAttempts.recordDelivered(notification.marker)
            }
            recordTelegramDeliveryResults(
                deliveries,
                kind: notification.kind,
                session: session,
                isTest: false
            )
        }
    }

    private func recordTelegramDeliveryResults(
        _ deliveries: [TelegramNotificationDelivery],
        kind: TelegramNotificationKind,
        session: AgentSession,
        isTest: Bool
    ) {
        guard !deliveries.isEmpty else {
            let message = isTest
                ? text.t("没有可推送的 Telegram 接收人。", "No Telegram recipients are available.")
                : "No Telegram recipients for session notification"
            telegramLastDeliverySummary = isTest
                ? text.t(
                    "\(message) 请检查允许用户、订阅和用户静音设置。",
                    "\(message) Check allowed users, subscriptions, and user mute settings."
                )
                : text.t(
                    "会话 \(AppFormatters.shortID(session.id)) 没有 Telegram 接收人。",
                    "Session \(AppFormatters.shortID(session.id)) has no Telegram recipients."
                )
            recordLog(
                level: .warning,
                source: "Telegram",
                category: isTest ? "test-push" : "notification",
                message: message,
                metadata: ["sessionID": session.id, "kind": kind.rawValue]
            )
            return
        }

        let counts = deliveries.reduce(into: (sent: 0, skipped: 0, failed: 0)) { counts, delivery in
            if delivery.wasSkipped {
                counts.skipped += 1
            } else if delivery.didSend {
                counts.sent += 1
            } else {
                counts.failed += 1
            }
        }
        if text.isChinese {
            let sentText = "\(counts.sent) 个成功"
            let failedText = counts.failed == 0 ? "" : "，\(counts.failed) 个失败"
            let skippedText = counts.skipped == 0 ? "" : "，\(counts.skipped) 个已由直接回复覆盖"
            telegramLastDeliverySummary = "\(isTest ? "测试推送" : "最近推送")：\(sentText)\(failedText)\(skippedText)。"
        } else {
            let failedText = counts.failed == 0 ? "" : ", \(counts.failed) failed"
            let skippedText = counts.skipped == 0 ? "" : ", \(counts.skipped) covered by direct replies"
            telegramLastDeliverySummary = "\(isTest ? "Test push" : "Latest push"): \(counts.sent) sent\(failedText)\(skippedText)."
        }

        let category = isTest ? "test-push" : "notification"
        for delivery in deliveries {
            let level: RuntimeLogLevel
            let message: String
            let detail: String

            if delivery.wasSkipped {
                level = .info
                message = "Telegram notification skipped because a direct reply already covered it"
                detail = ""
            } else if delivery.didSend {
                level = .success
                message = isTest ? "Telegram test notification delivered" : "Telegram notification delivered"
                detail = ""
            } else {
                level = .error
                message = isTest ? "Telegram test notification failed" : "Telegram notification failed"
                detail = delivery.errorMessage ?? "Unknown Telegram delivery error"
            }

            recordTelegramDeliveryLog(
                level: level,
                category: category,
                message: message,
                detail: detail,
                delivery: delivery,
                kind: kind,
                sessionID: session.id
            )
        }

        if isTest, counts.failed > 0 {
            alertMessage = text.t(
                "Telegram 测试推送有 \(counts.failed) 个接收人失败。请查看日志详情。",
                "Telegram test push failed for \(counts.failed) recipients. Check the log details."
            )
        }
    }

    private func recordTelegramDeliveryLog(
        level: RuntimeLogLevel,
        category: String,
        message: String,
        detail: String = "",
        delivery: TelegramNotificationDelivery,
        kind: TelegramNotificationKind,
        sessionID: String
    ) {
        recordLog(
            level: level,
            source: "Telegram",
            category: category,
            message: message,
            detail: detail,
            metadata: [
                "userID": delivery.userID,
                "chatID": "\(delivery.chatID)",
                "sessionID": sessionID,
                "kind": kind.rawValue,
            ]
        )
    }

    private func notificationKind(
        for session: AgentSession,
        previous: AgentSession?
    ) -> (kind: TelegramNotificationKind, marker: String)? {
        if let marker = session.failureMarker {
            return (.failed, "failed:\(session.id):\(marker)")
        }

        if session.needsAttention || session.needsApprovalResponse || session.needsQuestionResponse {
            let marker = session.intervention?.id ?? "\(session.lastActivity.timeIntervalSince1970)"
            return (.attention, "attention:\(session.id):\(marker)")
        }

        guard session.hasCompletedAssistantReply, !session.phase.isActive else { return nil }
        guard previous?.hasCompletedAssistantReply != true || previous?.lastActivity != session.lastActivity else {
            return nil
        }
        return (.completed, "completed:\(session.id):\(session.lastActivity.timeIntervalSince1970)")
    }

    private func recordRuntimeTransitions(previousPairedDeviceIDs: Set<UUID>) {
        let currentPairedDeviceIDs = Set(pairedDevices.map(\.id))
        if !didSeedPairedDevicesForLog {
            didSeedPairedDevicesForLog = true
            knownPairedDeviceIDs = currentPairedDeviceIDs
        } else {
            let newDevices = pairedDevices.filter { !previousPairedDeviceIDs.contains($0.id) }
            for device in newDevices {
                recordLog(
                    level: .success,
                    source: "iPhone",
                    category: "pairing",
                    message: "Device paired",
                    metadata: ["deviceID": device.id.uuidString, "deviceName": device.name]
                )
            }
            knownPairedDeviceIDs = currentPairedDeviceIDs
        }

        if gatewayStatus != lastGatewayStatusForLog {
            let level: RuntimeLogLevel = AppFormatters.gatewayTone(gatewayStatus) == .error ? .error : (gatewayStatus.isRunning ? .success : .info)
            recordLog(
                level: level,
                source: "Bridge",
                category: "status",
                message: AppFormatters.gatewayStatusText(gatewayStatus),
                detail: gatewayStatus.message,
                metadata: ["port": "\(gatewayStatus.port)"]
            )
            lastGatewayStatusForLog = gatewayStatus
        }

        if telegramStatus != lastTelegramStatusForLog {
            recordLog(
                level: runtimeLogLevel(for: telegramStatus),
                source: "Telegram",
                category: "status",
                message: AppFormatters.telegramStatusText(telegramStatus),
                detail: telegramStatus.message,
                metadata: telegramStatus.botUsername.map { ["bot": $0] } ?? [:]
            )
            lastTelegramStatusForLog = telegramStatus
        }
    }

    private func recordClientLog(_ request: AgentClientLogRequest, device: AgentPairedDeviceRecord) {
        var metadata = request.metadata
        metadata["deviceID"] = device.id.uuidString
        metadata["deviceName"] = device.name
        recordLog(
            level: RuntimeLogLevel(request.level),
            source: request.source,
            category: request.category,
            message: request.message,
            detail: request.detail ?? "",
            metadata: metadata
        )
    }

    private func runtimeLogLevel(for status: TelegramControlStatus) -> RuntimeLogLevel {
        switch AppFormatters.telegramTone(status) {
        case .running:
            return .success
        case .inactive:
            return .info
        case .warning:
            return .warning
        case .error:
            return .error
        }
    }

    private func recordLog(
        level: RuntimeLogLevel,
        source: String,
        category: String,
        message: String,
        detail: String = "",
        metadata: [String: String] = [:]
    ) {
        do {
            logEntries = try runtimeLogStore.append(RuntimeLogEntry(
                level: level,
                source: source,
                category: category,
                message: message,
                detail: detail,
                metadata: metadata
            ))
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private static func applicationSupportURL() -> URL {
        AgentControlMacStorage.applicationSupportURL()
    }

    private static func migrateLegacyTelegramTokenIfNeeded(
        defaults: UserDefaults,
        credentialStore: TelegramCredentialStore
    ) {
        if let legacyToken = defaults.string(forKey: DefaultsKeys.telegramToken)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !legacyToken.isEmpty,
           !credentialStore.hasToken {
            credentialStore.saveToken(legacyToken)
        }
        defaults.removeObject(forKey: DefaultsKeys.telegramToken)
    }

    private var parsedBackupScheduleInterval: Int? {
        let trimmed = backupScheduleIntervalText.trimmingCharacters(in: .whitespacesAndNewlines)
        return Int(trimmed)
    }

    private func updateBackupScheduleInterval(from rawValue: String) {
        let digitText = rawValue.filter(\.isNumber)
        if digitText != rawValue {
            backupScheduleIntervalText = digitText
            return
        }
        guard let interval = Int(digitText) else { return }
        let normalized = BackupScheduleParser.normalizedInterval(interval, unit: backupScheduleUnit)
        if backupScheduleInterval != normalized {
            backupScheduleInterval = normalized
        }
        if interval != normalized {
            syncBackupScheduleIntervalText(with: normalized)
        }
    }

    private func syncBackupScheduleIntervalText(with interval: Int) {
        let text = "\(interval)"
        guard backupScheduleIntervalText != text else { return }
        isSyncingBackupScheduleIntervalText = true
        backupScheduleIntervalText = text
        isSyncingBackupScheduleIntervalText = false
    }

    private func updateBackupScheduleDerivedState() {
        backupIntervalMinutes = BackupScheduleParser.normalizedMinutes(
            backupScheduleInterval * backupScheduleUnit.minutes
        )
        backupScheduleText = BackupScheduleParser.displayText(
            interval: backupScheduleInterval,
            unit: backupScheduleUnit,
            time: backupScheduleTime,
            weekday: backupScheduleWeekday,
            monthDay: backupScheduleMonthDay,
            yearMonth: backupScheduleYearMonth,
            yearDay: backupScheduleYearDay,
            text: text
        )
    }

    private func syncBackupYearFieldsFromSelectedDate() {
        guard backupScheduleUnit == .year else { return }
        let components = Calendar.current.dateComponents([.month, .day], from: backupScheduleTime)
        if let month = components.month {
            let normalizedMonth = BackupScheduleParser.normalizedMonth(month)
            if backupScheduleYearMonth != normalizedMonth {
                backupScheduleYearMonth = normalizedMonth
            }
        }
        if let day = components.day {
            let normalizedDay = BackupScheduleParser.normalizedYearDay(day, month: backupScheduleYearMonth)
            if backupScheduleYearDay != normalizedDay {
                backupScheduleYearDay = normalizedDay
            }
        }
    }

    private static func boolDefault(defaults: UserDefaults, key: String, defaultValue: Bool) -> Bool {
        guard defaults.object(forKey: key) != nil else { return defaultValue }
        return defaults.bool(forKey: key)
    }

    private static func intDefault(defaults: UserDefaults, key: String, defaultValue: Int) -> Int {
        guard defaults.object(forKey: key) != nil else { return defaultValue }
        return defaults.integer(forKey: key)
    }

    private static func int64Default(defaults: UserDefaults, key: String, defaultValue: Int64) -> Int64 {
        guard let value = defaults.object(forKey: key) else { return defaultValue }
        if let number = value as? NSNumber {
            return number.int64Value
        }
        if let int = value as? Int {
            return Int64(int)
        }
        return defaultValue
    }

}

private struct BackupDestinationAccess {
    let url: URL
    let stop: () -> Void
}

private extension URL {
    var isLoopbackWebSocket: Bool {
        guard scheme == "ws" || scheme == "wss" else { return false }
        let normalizedHost = host?.lowercased() ?? ""
        return normalizedHost == "localhost"
            || normalizedHost == "127.0.0.1"
            || normalizedHost == "::1"
            || normalizedHost == "[::1]"
    }
}

struct TelegramNotificationAttemptRegistry {
    private var deliveredMarkers: Set<String> = []
    private var noRecipientMarkers: Set<String> = []

    func shouldAttempt(_ marker: String) -> Bool {
        !deliveredMarkers.contains(marker) && !noRecipientMarkers.contains(marker)
    }

    mutating func recordNoRecipients(_ marker: String) {
        noRecipientMarkers.insert(marker)
    }

    mutating func recordDelivered(_ marker: String) {
        noRecipientMarkers.remove(marker)
        deliveredMarkers.insert(marker)
    }

    mutating func resetNoRecipientMarkers() {
        noRecipientMarkers.removeAll()
    }
}

private typealias DefaultsKeys = AgentControlMacStorage.DefaultsKeys

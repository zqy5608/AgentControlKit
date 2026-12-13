import Foundation

public enum AgentControlMacStorage {
    public static let defaultsSuiteName = "com.agentcontrolkit.mac"
    public static let applicationSupportDirectoryName = "AgentControlMac"

    public static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: defaultsSuiteName) ?? .standard
    }

    public static func applicationSupportURL(
        fileManager: FileManager = .default
    ) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent(applicationSupportDirectoryName, isDirectory: true)
    }

    public enum DefaultsKeys {
        static let codexRuntimeMode = "codexRuntimeMode"
        static let codexRuntimeModeDefaultVersion = "codexRuntimeModeDefaultVersion"
        static let currentCodexRuntimeModeDefaultVersion = 1
        static let codexExecutablePath = "codexExecutablePath"
        static let codexModel = "codexModel"
        static let codexModelDefaultVersion = "codexModelDefaultVersion"
        static let currentCodexModelDefaultVersion = 1
        static let codexReasoningEffort = "codexReasoningEffort"
        static let codexFullAuto = "codexFullAuto"
        static let codexSkipGitRepoCheck = "codexSkipGitRepoCheck"
        static let codexAppServerEndpoint = "codexAppServerEndpoint"
        static let showDockIcon = DockIconController.showDockIconDefaultsKey
        static let appLanguagePreference = AppLanguagePreference.defaultsKey
        static let lanEnabled = "lanEnabled"
        static let telegramEnabled = "telegramEnabled"
        static let telegramToken = "telegramToken"
        static let telegramAllowedUsers = "telegramAllowedUsers"
        static let telegramMessageLanguage = "telegramMessageLanguage"
        static let telegramSilentNotifications = "telegramSilentNotifications"
        static let codexBackupDestinationPath = "codexBackupDestinationPath"
        static let codexBackupDestinationBookmark = "codexBackupDestinationBookmark"
        static let codexBackupFeatureEnabled = "codexBackupFeatureEnabled"
        static let codexBackupAutomationMode = "codexBackupAutomationMode"
        static let codexBackupScope = "codexBackupScope"
        static let codexBackupScopeSessionID = "codexBackupScopeSessionID"
        static let codexBackupScopeSessionIDs = "codexBackupScopeSessionIDs"
        static let codexBackupScopeProjectPath = "codexBackupScopeProjectPath"
        static let codexBackupScopeProjectPaths = "codexBackupScopeProjectPaths"
        static let codexBackupIntervalMinutes = "codexBackupIntervalMinutes"
        static let codexBackupScheduleText = "codexBackupScheduleText"
        static let codexBackupScheduleInterval = "codexBackupScheduleInterval"
        static let codexBackupScheduleUnit = "codexBackupScheduleUnit"
        static let codexBackupScheduleTime = "codexBackupScheduleTime"
        static let codexBackupScheduleWeekday = "codexBackupScheduleWeekday"
        static let codexBackupScheduleMonthDay = "codexBackupScheduleMonthDay"
        static let codexBackupScheduleYearMonth = "codexBackupScheduleYearMonth"
        static let codexBackupScheduleYearDay = "codexBackupScheduleYearDay"
        static let codexBackupIncludeRawJSONL = "codexBackupIncludeRawJSONL"
        static let codexBackupRetentionEnabled = "codexBackupRetentionEnabled"
        static let codexBackupRetentionDays = "codexBackupRetentionDays"
        static let codexBackupRetentionMaxSessionSnapshots = "codexBackupRetentionMaxSessionSnapshots"
        static let codexBackupRetentionMaxProjectSnapshots = "codexBackupRetentionMaxProjectSnapshots"
        static let codexBackupRetentionMaxAllSnapshots = "codexBackupRetentionMaxAllSnapshots"
        static let codexBackupRetentionMaxSizeBytes = "codexBackupRetentionMaxSizeBytes"
        static let codexBackupLastRunAt = "codexBackupLastRunAt"
    }

    public enum Keychain {
        static let codexAppServerService = "com.agentcontrolkit.mac.codex-app-server"
        static let codexAppServerAccount = "auth-token"
        static let telegramService = "com.agentcontrolkit.mac.telegram-control"
        static let telegramAccount = "bot-token"
    }
}

import AgentControlCore
import AgentControlLAN
import AgentControlTelegram
import Foundation

public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    static let defaultValue = AppLanguage.english

    public var id: String { rawValue }

    static func system(preferredLanguages: [String] = Locale.preferredLanguages) -> AppLanguage {
        guard let preferredLanguage = preferredLanguages.first?.lowercased() else {
            return defaultValue
        }
        return preferredLanguage.hasPrefix("zh") ? .simplifiedChinese : .english
    }

    var telegramMessageLanguage: TelegramMessageLanguage {
        switch self {
        case .english:
            return .english
        case .simplifiedChinese:
            return .simplifiedChinese
        }
    }
}

enum AppLanguagePreference: String, CaseIterable, Identifiable, Sendable {
    case system
    case english
    case simplifiedChinese

    static let defaultsKey = "appLanguagePreference"

    var id: String { rawValue }

    func resolved(systemLanguage: AppLanguage = .system()) -> AppLanguage {
        switch self {
        case .system:
            return systemLanguage
        case .english:
            return .english
        case .simplifiedChinese:
            return .simplifiedChinese
        }
    }
}

struct AppText: Equatable, Sendable {
    let language: AppLanguage

    var isChinese: Bool {
        language == .simplifiedChinese
    }

    func t(_ chinese: String, _ english: String) -> String {
        isChinese ? chinese : english
    }

    func languagePreferenceName(_ preference: AppLanguagePreference) -> String {
        switch preference {
        case .system:
            return t("跟随系统", "System")
        case .english:
            return "English"
        case .simplifiedChinese:
            return "中文"
        }
    }

    func telegramLanguageName(_ language: TelegramMessageLanguage) -> String {
        switch language {
        case .english:
            return "English"
        case .simplifiedChinese:
            return "中文"
        }
    }

    func backupAutomationModeName(_ mode: AgentControlBackupAutomationMode) -> String {
        switch mode {
        case .off:
            return t("关闭", "Off")
        case .interval:
            return t("定时备份", "Timed")
        case .onCompletion:
            return t("完成/失败时备份", "On completion/failure")
        }
    }

    func backupScopeSelectionName(_ scope: AgentControlBackupScopeSelection) -> String {
        switch scope {
        case .all:
            return t("全部", "All")
        case .session:
            return t("对话", "Conversations")
        case .project:
            return t("项目", "Projects")
        }
    }

    func phaseText(_ phase: AgentSessionPhase) -> String {
        switch phase {
        case .idle:
            return t("空闲", "Idle")
        case .processing:
            return t("运行中", "Running")
        case .waitingForInput:
            return t("等待输入", "Waiting for input")
        case .waitingForApproval:
            return t("等待确认", "Waiting for approval")
        case .compacting:
            return t("压缩上下文", "Compacting")
        case .ended:
            return t("已结束", "Ended")
        }
    }

    func gatewayStatusText(_ status: AgentLocalNetworkGatewayStatus) -> String {
        if status.isRunning {
            return t("运行中", "Running")
        }
        return status.message == "Stopped" ? t("未启动", "Stopped") : t("错误", "Error")
    }

    func telegramStatusText(_ status: TelegramControlStatus) -> String {
        switch status.state {
        case .running:
            return t("运行中", "Running")
        case .stopped:
            return t("未启动", "Stopped")
        case .starting:
            return t("连接中", "Connecting")
        case .failed:
            return status.message.localizedCaseInsensitiveContains("retrying")
                ? t("重试中", "Retrying")
                : t("错误", "Error")
        }
    }

    func sectionTitle(_ section: AppSection) -> String {
        switch section {
        case .dashboard:
            return t("总览", "Dashboard")
        case .sessions:
            return t("会话", "Sessions")
        case .backups:
            return t("备份", "Backups")
        case .localNetwork:
            return t("本地桥", "Bridge")
        case .telegram:
            return "Telegram"
        case .logs:
            return t("日志", "Logs")
        case .workspaces:
            return t("工作区", "Workspaces")
        }
    }

    func sectionDetail(_ section: AppSection) -> String {
        switch section {
        case .dashboard:
            return t("运行状态", "Runtime status")
        case .sessions:
            return t("本机 agent 会话", "Local agent sessions")
        case .backups:
            return t("Codex 对话归档", "Codex conversation archive")
        case .localNetwork:
            return t("配对、信任和重连", "Pairing, trust, and reconnect")
        case .telegram:
            return t("Bot 控制入口", "Bot control")
        case .logs:
            return t("运行日志", "Runtime logs")
        case .workspaces:
            return t("允许启动的位置", "Allowed launch paths")
        }
    }

    func runtimeLogLevelName(_ level: RuntimeLogLevel) -> String {
        switch level {
        case .debug:
            return t("调试", "Debug")
        case .info:
            return t("信息", "Info")
        case .success:
            return t("成功", "Success")
        case .warning:
            return t("警告", "Warning")
        case .error:
            return t("错误", "Error")
        }
    }

    func loginItemStatusText(_ status: LoginItemStatusKind) -> String {
        switch status {
        case .enabled:
            return t("已启用", "Enabled")
        case .requiresApproval:
            return t("等待系统允许", "Waiting for system approval")
        case .notRegistered:
            return t("未启用", "Disabled")
        case .notFound:
            return t("当前 App 无法注册登录项", "This app cannot register as a login item")
        case .unknown:
            return t("状态未知", "Unknown status")
        }
    }
}

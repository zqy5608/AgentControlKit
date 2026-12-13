import AgentControlCore
import AgentControlMacRuntime
import Darwin
import Foundation

@main
struct AgentControlCLI {
    static func main() async {
        do {
            try await AgentControlCLICommand().run(Array(CommandLine.arguments.dropFirst()))
        } catch {
            fputs("错误：\(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}

@MainActor
private struct AgentControlCLICommand {
    private let controller = AgentControlCommandLineController()

    func run(_ arguments: [String]) async throws {
        guard let command = arguments.first else {
            printHelp()
            return
        }

        let rest = Array(arguments.dropFirst())
        switch command {
        case "help", "--help", "-h":
            printHelp()
        case "status":
            printStatus(await controller.status())
        case "config":
            try await runConfig(rest)
        case "token":
            try await runToken(rest)
        case "run":
            try await runHeadless(rest)
        case "bridge":
            try await runBridge(rest)
        case "telegram":
            try await runTelegram(rest)
        case "sessions":
            try await runSessions(rest)
        case "backup":
            try await runBackup(rest)
        case "logs":
            try await runLogs(rest)
        default:
            throw CLIError.unknownCommand(command)
        }
    }

    private func runConfig(_ arguments: [String]) async throws {
        guard let subcommand = arguments.first else {
            printConfig(await controller.status())
            return
        }

        switch subcommand {
        case "get":
            printConfig(await controller.status())
        case "set":
            let update = try parseConfigUpdate(Array(arguments.dropFirst()))
            let status = try await controller.updateConfiguration(update)
            print("配置已写入同一份 App 设置。")
            printConfig(status)
        default:
            throw CLIError.unknownCommand("config \(subcommand)")
        }
    }

    private func runToken(_ arguments: [String]) async throws {
        guard arguments.count >= 2 else {
            throw CLIError.usage("用法：agentcontrol token set|clear telegram|codex-app-server [token|--stdin]")
        }

        let action = arguments[0]
        let kind = arguments[1]
        switch action {
        case "set":
            let token: String
            if arguments.dropFirst(2).contains("--stdin") {
                token = String(data: FileHandle.standardInput.readDataToEndOfFile(), encoding: .utf8) ?? ""
            } else if arguments.count >= 3 {
                token = arguments[2]
            } else {
                throw CLIError.usage("请提供 token，或使用 --stdin 从标准输入读取。")
            }
            let status = try await controller.saveToken(kind: kind, token: token)
            print("Token 已保存到 App 和 CLI 共用的 Keychain 项。")
            printTokenStatus(status)
        case "clear":
            let status = try await controller.clearToken(kind: kind)
            print("Token 已清除。")
            printTokenStatus(status)
        default:
            throw CLIError.unknownCommand("token \(action)")
        }
    }

    private func runHeadless(_ arguments: [String]) async throws {
        let services = try parseServices(arguments)
        let status = await controller.run(services: services)
        print("AgentControl CLI 已进入终端运行模式。按 Ctrl+C 停止当前 CLI 进程。")
        printStatus(status)
        await controller.waitUntilInterrupted()
    }

    private func runBridge(_ arguments: [String]) async throws {
        guard let subcommand = arguments.first else {
            printStatus(await controller.status())
            return
        }

        switch subcommand {
        case "start":
            let status = await controller.run(services: [.lan])
            print("本地桥已在 CLI 进程中启动。按 Ctrl+C 停止当前 CLI 进程。")
            printStatus(status)
            await controller.waitUntilInterrupted()
        case "stop":
            printStatus(await controller.stop([.lan]))
        case "pairing-code":
            let status = await controller.startPairingWindow()
            print("配对码：\(status.pairingCode ?? "未生成")")
            if !status.gatewayURL.isEmpty {
                print("本地桥地址：\(status.gatewayURL)")
            }
        case "status":
            printStatus(await controller.status())
        default:
            throw CLIError.unknownCommand("bridge \(subcommand)")
        }
    }

    private func runTelegram(_ arguments: [String]) async throws {
        guard let subcommand = arguments.first else {
            printStatus(await controller.status())
            return
        }

        switch subcommand {
        case "start":
            let status = await controller.run(services: [.telegram])
            print("Telegram 控制已在 CLI 进程中启动。按 Ctrl+C 停止当前 CLI 进程。")
            printStatus(status)
            await controller.waitUntilInterrupted()
        case "stop":
            printStatus(await controller.stop([.telegram]))
        case "status":
            printStatus(await controller.status())
        default:
            throw CLIError.unknownCommand("telegram \(subcommand)")
        }
    }

    private func runSessions(_ arguments: [String]) async throws {
        guard let subcommand = arguments.first else {
            throw CLIError.usage("用法：agentcontrol sessions list|start|send")
        }

        switch subcommand {
        case "list":
            let sessions = try await controller.listSessions()
            printSessions(sessions)
        case "start":
            var parser = OptionParser(Array(arguments.dropFirst()))
            let cwd = try parser.value(after: "--cwd") ?? FileManager.default.currentDirectoryPath
            let prompt = try parser.requiredValue(after: "--prompt")
            let wait = parser.consumeFlag("--wait")
            let session = try await controller.startSession(cwd: cwd, prompt: prompt, waitForCompletion: wait)
            printSession(session)
        case "send":
            guard arguments.count >= 2 else {
                throw CLIError.usage("用法：agentcontrol sessions send <session-id> --message <text> [--wait]")
            }
            var parser = OptionParser(Array(arguments.dropFirst(2)))
            let sessionID = arguments[1]
            let message = try parser.requiredValue(after: "--message")
            let wait = parser.consumeFlag("--wait")
            let session = try await controller.sendMessage(sessionID: sessionID, message: message, waitForCompletion: wait)
            printSession(session)
        default:
            throw CLIError.unknownCommand("sessions \(subcommand)")
        }
    }

    private func runBackup(_ arguments: [String]) async throws {
        guard let subcommand = arguments.first else {
            printBackupStatus(controller.backupStatus())
            return
        }

        switch subcommand {
        case "status":
            printBackupStatus(controller.backupStatus())
        case "snapshots", "list":
            printBackupSnapshots(controller.listBackupSnapshots())
        case "config":
            try runBackupConfig(Array(arguments.dropFirst()))
        case "prune":
            var parser = OptionParser(Array(arguments.dropFirst()))
            let dryRun = parser.consumeFlag("--dry-run")
            let report = try await controller.pruneBackups(
                destinationPath: try parser.value(after: "--destination"),
                dryRun: dryRun
            )
            printBackupPruneReport(report)
        case "restore":
            guard arguments.count >= 2 else {
                throw CLIError.usage("用法：agentcontrol backup restore <snapshot-path|manifest-path> [--destination <backup-root>] [--session-id <id>] [--session-ids <id,id>]")
            }
            var parser = OptionParser(Array(arguments.dropFirst(2)))
            let sessionIDs = splitCommaSeparatedValues(try parser.value(after: "--session-ids") ?? "")
                + splitCommaSeparatedValues(try parser.value(after: "--session-id") ?? "")
            let result = try await controller.restoreBackup(
                snapshotPath: arguments[1],
                destinationPath: try parser.value(after: "--destination"),
                sessionIDs: sessionIDs
            )
            printBackupRestoreResult(result)
        case "session":
            guard arguments.count >= 2 else {
                throw CLIError.usage("用法：agentcontrol backup session <session-id> [--destination <path>] [--no-raw]")
            }
            var parser = OptionParser(Array(arguments.dropFirst(2)))
            let result = try await controller.backupSession(
                id: arguments[1],
                destinationPath: try parser.value(after: "--destination"),
                includeRawJSONL: parser.consumeFlag("--no-raw") ? false : nil
            )
            printBackupResult(result)
        case "project":
            guard arguments.count >= 2 else {
                throw CLIError.usage("用法：agentcontrol backup project <project-path> [--destination <path>] [--no-raw]")
            }
            var parser = OptionParser(Array(arguments.dropFirst(2)))
            let result = try await controller.backupProject(
                path: arguments[1],
                destinationPath: try parser.value(after: "--destination"),
                includeRawJSONL: parser.consumeFlag("--no-raw") ? false : nil
            )
            printBackupResult(result)
        case "all":
            var parser = OptionParser(Array(arguments.dropFirst()))
            let result = try await controller.backupAll(
                destinationPath: try parser.value(after: "--destination"),
                includeRawJSONL: parser.consumeFlag("--no-raw") ? false : nil
            )
            printBackupResult(result)
        default:
            throw CLIError.unknownCommand("backup \(subcommand)")
        }
    }

    private func runBackupConfig(_ arguments: [String]) throws {
        guard let subcommand = arguments.first else {
            printBackupStatus(controller.backupStatus())
            return
        }

        switch subcommand {
        case "get":
            printBackupStatus(controller.backupStatus())
        case "set":
            var parser = OptionParser(Array(arguments.dropFirst()))
            let scopeSessionID = try parser.value(after: "--scope-session") ?? parser.value(after: "--session-id")
            let scopeProjectPath = try parser.value(after: "--scope-project") ?? parser.value(after: "--project-path")
            let scopeSessionIDs = try parser.value(after: "--scope-sessions").map(splitCommaSeparatedValues)
            let scopeProjectPaths = try parser.value(after: "--scope-projects").map(splitCommaSeparatedValues)
            let status = try controller.updateBackupConfiguration(AgentControlCLIBackupConfigUpdate(
                enabled: parser.boolValue(after: "--enabled"),
                destinationPath: parser.value(after: "--destination"),
                automationMode: parser.value(after: "--mode"),
                scope: parser.value(after: "--scope"),
                scopeSessionID: scopeSessionID,
                scopeSessionIDs: scopeSessionIDs,
                scopeProjectPath: scopeProjectPath,
                scopeProjectPaths: scopeProjectPaths,
                intervalMinutes: parser.intValue(after: "--interval-minutes"),
                scheduleText: parser.value(after: "--schedule"),
                scheduleInterval: parser.intValue(after: "--schedule-interval"),
                scheduleUnit: parser.value(after: "--schedule-unit"),
                scheduleTime: parser.value(after: "--schedule-time"),
                scheduleYear: parser.intValue(after: "--schedule-year"),
                scheduleWeekday: parser.value(after: "--schedule-weekday"),
                scheduleMonthDay: parser.intValue(after: "--schedule-month-day"),
                scheduleYearMonth: parser.intValue(after: "--schedule-year-month"),
                scheduleYearDay: parser.intValue(after: "--schedule-year-day"),
                includeRawJSONL: parser.boolValue(after: "--include-raw"),
                retentionEnabled: parser.boolValue(after: "--retention-enabled"),
                retentionDays: parser.intValue(after: "--retention-days"),
                retentionMaxSessionSnapshots: parser.intValue(after: "--retention-max-session"),
                retentionMaxProjectSnapshots: parser.intValue(after: "--retention-max-project"),
                retentionMaxAllSnapshots: parser.intValue(after: "--retention-max-all"),
                retentionMaxSizeGigabytes: parser.intValue(after: "--retention-max-size-gb")
            ))
            print("备份配置已写入同一份 App 设置。")
            printBackupStatus(status)
        default:
            throw CLIError.unknownCommand("backup config \(subcommand)")
        }
    }

    private func runLogs(_ arguments: [String]) async throws {
        var parser = OptionParser(arguments)
        let limit = try parser.intValue(after: "--limit") ?? 20
        let logs = await controller.recentLogs(limit: limit)
        guard !logs.isEmpty else {
            print("暂无日志。")
            return
        }
        let formatter = ISO8601DateFormatter()
        for entry in logs {
            let detail = entry.detail.isEmpty ? "" : " - \(entry.detail)"
            print("[\(formatter.string(from: entry.timestamp))] \(entry.level) \(entry.source)/\(entry.category): \(entry.message)\(detail)")
        }
    }

    private func parseConfigUpdate(_ arguments: [String]) throws -> AgentControlCLIConfigUpdate {
        var parser = OptionParser(arguments)
        return try AgentControlCLIConfigUpdate(
            runtimeMode: parser.value(after: "--runtime-mode"),
            codexExecutablePath: parser.value(after: "--codex"),
            codexAppServerEndpoint: parser.value(after: "--endpoint"),
            codexModel: parser.value(after: "--model"),
            codexReasoningEffort: parser.value(after: "--reasoning"),
            codexFullAuto: parser.boolValue(after: "--full-auto"),
            codexSkipGitRepoCheck: parser.boolValue(after: "--skip-git-repo-check"),
            telegramAllowedUsers: parser.value(after: "--telegram-users"),
            telegramMessageLanguage: parser.value(after: "--telegram-language"),
            telegramSilentNotifications: parser.boolValue(after: "--telegram-silent")
        )
    }

    private func parseServices(_ arguments: [String]) throws -> Set<AgentControlHeadlessService> {
        var services: Set<AgentControlHeadlessService> = []
        for argument in arguments {
            switch argument {
            case "--lan":
                services.insert(.lan)
            case "--telegram":
                services.insert(.telegram)
            case "--all":
                services = Set(AgentControlHeadlessService.allCases)
            default:
                throw CLIError.usage("未知运行选项：\(argument)")
            }
        }
        return services
    }

    private func printStatus(_ status: AgentControlCLIStatus) {
        print("状态")
        print("- 设置域：\(status.defaultsSuiteName)")
        print("- 数据目录：\(status.applicationSupportPath)")
        print("- Codex：\(status.codexRuntimeMode), model=\(status.codexModel), reasoning=\(status.codexReasoningEffort)")
        print("- App Server：\(status.codexAppServerEndpoint), token=\(status.hasCodexAppServerToken ? "已保存" : "未保存")")
        print("- 本地桥：\(status.gatewayStatus), enabled=\(status.lanEnabled), url=\(status.gatewayURL.isEmpty ? "未启动" : status.gatewayURL)")
        print("- Telegram：\(status.telegramStatus), enabled=\(status.telegramEnabled), token=\(status.hasTelegramToken ? "已保存" : "未保存")")
        print("- 备份：enabled=\(status.backupFeatureEnabled), \(status.backupAutomationMode), scope=\(status.backupScope), path=\(status.backupDestinationPath)")
        print("- 工作区：\(status.workspaceCount)，会话：\(status.sessionCount)")
    }

    private func printConfig(_ status: AgentControlCLIStatus) {
        print("共享配置")
        print("- runtime-mode: \(status.codexRuntimeMode)")
        print("- codex: \(status.codexExecutablePath)")
        print("- endpoint: \(status.codexAppServerEndpoint)")
        print("- model: \(status.codexModel)")
        print("- reasoning: \(status.codexReasoningEffort)")
        print("- full-auto: \(status.codexFullAuto)")
        print("- skip-git-repo-check: \(status.codexSkipGitRepoCheck)")
        print("- telegram-users: \(status.telegramAllowedUsers.joined(separator: ","))")
        print("- telegram-language: \(status.telegramMessageLanguage)")
        print("- telegram-silent: \(status.telegramSilentNotifications)")
        print("- backup-enabled: \(status.backupFeatureEnabled)")
        print("- backup-destination: \(status.backupDestinationPath)")
        print("- backup-mode: \(status.backupAutomationMode)")
        print("- backup-scope: \(status.backupScope)")
        print("- backup-scope-session: \(status.backupScopeSessionID)")
        print("- backup-scope-project: \(status.backupScopeProjectPath)")
        print("- backup-interval-minutes: \(status.backupIntervalMinutes)")
        print("- backup-schedule: \(status.backupScheduleText)")
        print("- backup-schedule-interval: \(status.backupScheduleInterval)")
        print("- backup-schedule-unit: \(status.backupScheduleUnit)")
        print("- backup-schedule-time: \(status.backupScheduleTime)")
        print("- backup-schedule-year: \(status.backupScheduleYear)")
        print("- backup-schedule-weekday: \(status.backupScheduleWeekday)")
        print("- backup-schedule-month-day: \(status.backupScheduleMonthDay)")
        print("- backup-schedule-year-month: \(status.backupScheduleYearMonth)")
        print("- backup-schedule-year-day: \(status.backupScheduleYearDay)")
        print("- backup-include-raw: \(status.backupIncludeRawJSONL)")
        print("- backup-retention-enabled: \(status.backupRetentionEnabled)")
        print("- backup-retention-days: \(status.backupRetentionDays)")
        print("- backup-retention-max-session: \(status.backupRetentionMaxSessionSnapshots)")
        print("- backup-retention-max-project: \(status.backupRetentionMaxProjectSnapshots)")
        print("- backup-retention-max-all: \(status.backupRetentionMaxAllSnapshots)")
        print("- backup-retention-max-size-bytes: \(status.backupRetentionMaxSizeBytes)")
        print("- backup-storage-snapshots: \(status.backupStorageSnapshotCount)")
        print("- backup-storage-raw-blobs: \(status.backupStorageRawBlobCount)")
        print("- backup-storage-bytes: \(status.backupStorageTotalBytes)")
    }

    private func printTokenStatus(_ status: AgentControlCLIStatus) {
        print("- Codex App Server token: \(status.hasCodexAppServerToken ? "已保存" : "未保存")")
        print("- Telegram token: \(status.hasTelegramToken ? "已保存" : "未保存")")
    }

    private func printSessions(_ sessions: [AgentSession]) {
        guard !sessions.isEmpty else {
            print("暂无会话。")
            return
        }
        for session in sessions {
            print("\(session.id) [\(session.phase.rawValue)] \(session.displayTitle) - \(session.cwd)")
        }
    }

    private func printSession(_ session: AgentSession) {
        print("会话：\(session.id)")
        print("- 状态：\(session.phase.rawValue)")
        print("- 标题：\(session.displayTitle)")
        print("- 工作区：\(session.cwd)")
        print("- 最近消息：\(session.lastMessage ?? "")")
    }

    private func printBackupStatus(_ status: AgentControlCLIBackupStatus) {
        print("Codex 对话备份")
        print("- enabled: \(status.enabled)")
        print("- destination: \(status.destinationPath)")
        print("- mode: \(status.automationMode)")
        print("- scope: \(status.scope)")
        print("- scope-session: \(status.scopeSessionID)")
        print("- scope-project: \(status.scopeProjectPath)")
        print("- interval-minutes: \(status.intervalMinutes)")
        print("- schedule: \(status.scheduleText)")
        print("- schedule-interval: \(status.scheduleInterval)")
        print("- schedule-unit: \(status.scheduleUnit)")
        print("- schedule-time: \(status.scheduleTime)")
        print("- schedule-year: \(status.scheduleYear)")
        print("- schedule-weekday: \(status.scheduleWeekday)")
        print("- schedule-month-day: \(status.scheduleMonthDay)")
        print("- schedule-year-month: \(status.scheduleYearMonth)")
        print("- schedule-year-day: \(status.scheduleYearDay)")
        print("- include-raw: \(status.includeRawJSONL)")
        print("- retention-enabled: \(status.retentionEnabled)")
        print("- retention-days: \(status.retentionDays)")
        print("- retention-max-session: \(status.retentionMaxSessionSnapshots)")
        print("- retention-max-project: \(status.retentionMaxProjectSnapshots)")
        print("- retention-max-all: \(status.retentionMaxAllSnapshots)")
        print("- retention-max-size-bytes: \(status.retentionMaxSizeBytes)")
        print("- storage-snapshots: \(status.storageSnapshotCount)")
        print("- storage-raw-blobs: \(status.storageRawBlobCount)")
        print("- storage-bytes: \(status.storageTotalBytes)")
        print("- last: \(status.lastSummary)")
    }

    private func printBackupResult(_ result: CodexConversationBackupResult) {
        print("备份完成")
        print("- 范围：\(result.scopeDescription)")
        print("- 会话数：\(result.sessionCount)")
        print("- 文件数：\(result.filesWritten)")
        print("- 新原始块：\(result.rawBlobsWritten)")
        print("- 复用原始块：\(result.rawBlobsReused)")
        print("- 目录：\(result.destinationPath)")
        print("- manifest：\(result.manifestPath)")
        if let report = result.pruneReport, report.hasWork {
            print("- 自动清理：\(report.snapshotsSelected) 个备份点，\(report.rawBlobsSelected) 个原始块，\(report.bytesSelected) bytes")
        }
    }

    private func printBackupPruneReport(_ report: AgentControlCLIBackupPruneStatus) {
        print(report.dryRun ? "备份清理试算" : "备份清理完成")
        print("- scanned-snapshots: \(report.snapshotsScanned)")
        print("- selected-snapshots: \(report.snapshotsSelected)")
        print("- selected-raw-blobs: \(report.rawBlobsSelected)")
        print("- bytes-before: \(report.bytesBefore)")
        print("- bytes-selected: \(report.bytesSelected)")
        print("- bytes-after-estimate: \(report.bytesAfterEstimate)")
        if !report.selectedPaths.isEmpty {
            print("- selected-paths:")
            for path in report.selectedPaths {
                print("  \(path)")
            }
        }
    }

    private func printBackupRestoreResult(_ result: CodexConversationRestoreResult) {
        print("备份恢复完成")
        print("- restored: \(result.restoredSessions)")
        print("- skipped-existing: \(result.skippedSessions)")
        print("- skipped-conflict: \(result.conflictedSessions)")
        print("- files-written: \(result.filesWritten)")
        print("- index-entries-written: \(result.indexEntriesWritten)")
        print("- state-rows-written: \(result.stateRowsWritten)")
        print("- workspace-roots-updated: \(result.workspaceRootsUpdated)")
        print("- archived-markers-moved: \(result.archivedMarkersMoved)")
        print("- snapshot: \(result.snapshotPath)")
        print("- manifest: \(result.manifestPath)")
        if let safetyBackupPath = result.safetyBackupPath {
            print("- safety-backup: \(safetyBackupPath)")
        }
        for session in result.sessions {
            print("- \(session.status.rawValue): \(session.id) \(session.title)")
            print("  path: \(session.sessionPath)")
        }
    }

    private func printBackupSnapshots(_ snapshots: [AgentControlCLIBackupSnapshotStatus]) {
        guard !snapshots.isEmpty else {
            print("暂无备份点。")
            return
        }
        let formatter = ISO8601DateFormatter()
        for snapshot in snapshots {
            print("\(formatter.string(from: snapshot.generatedAt)) [\(snapshot.scope)] \(snapshot.sessionCount) sessions")
            print("- path: \(snapshot.snapshotPath)")
            print("- manifest: \(snapshot.manifestPath)")
        }
    }

    private func printHelp() {
        print(
            """
            AgentControl CLI

            用法：
              agentcontrol status
              agentcontrol run [--lan] [--telegram] [--all]
              agentcontrol config get
              agentcontrol config set [--model gpt-5.5] [--runtime-mode app-server|exec] [--endpoint ws://127.0.0.1:1455]
              agentcontrol token set telegram <token>
              agentcontrol token set codex-app-server --stdin
              agentcontrol bridge start|stop|pairing-code|status
              agentcontrol telegram start|stop|status
              agentcontrol sessions list
              agentcontrol sessions start --cwd <path> --prompt <text> [--wait]
              agentcontrol sessions send <session-id> --message <text> [--wait]
              agentcontrol backup status
              agentcontrol backup snapshots
              agentcontrol backup config set [--enabled on|off] [--destination <path>] [--mode off|interval|on-completion] [--scope all|session|project] [--scope-sessions <id,id>] [--scope-projects <path,path>] [--schedule-interval 1] [--schedule-unit minute|hour|day|week|month|year] [--schedule-time 09:00] [--schedule-weekday monday] [--schedule-month-day 15] [--schedule-year 2026] [--schedule-year-month 5] [--schedule-year-day 14] [--retention-enabled on|off] [--retention-days 90] [--retention-max-session 10] [--retention-max-project 20] [--retention-max-all 10] [--retention-max-size-gb 5]
              agentcontrol backup prune [--dry-run] [--destination <path>]
              agentcontrol backup restore <snapshot-path|manifest-path> [--destination <backup-root>] [--session-id <id>] [--session-ids <id,id>]
              agentcontrol backup session <session-id> [--destination <path>] [--no-raw]
              agentcontrol backup project <project-path> [--destination <path>] [--no-raw]
              agentcontrol backup all [--destination <path>] [--no-raw]
              agentcontrol logs [--limit 20]

            App 和 CLI 共用 \(AgentControlMacStorage.defaultsSuiteName) 设置域、同一组 Keychain service 和同一个 Application Support 数据目录。
            """
        )
    }
}

private func splitCommaSeparatedValues(_ value: String) -> [String] {
    value.split(separator: ",").map(String.init)
}

private struct OptionParser {
    private var arguments: [String]

    init(_ arguments: [String]) {
        self.arguments = arguments
    }

    mutating func consumeFlag(_ flag: String) -> Bool {
        guard let index = arguments.firstIndex(of: flag) else { return false }
        arguments.remove(at: index)
        return true
    }

    mutating func value(after flag: String) throws -> String? {
        guard let index = arguments.firstIndex(of: flag) else { return nil }
        let valueIndex = arguments.index(after: index)
        guard valueIndex < arguments.endIndex else {
            throw CLIError.usage("缺少 \(flag) 的值。")
        }
        let value = arguments[valueIndex]
        arguments.remove(at: valueIndex)
        arguments.remove(at: index)
        return value
    }

    mutating func requiredValue(after flag: String) throws -> String {
        guard let value = try value(after: flag) else {
            throw CLIError.usage("缺少必填参数 \(flag)。")
        }
        return value
    }

    mutating func intValue(after flag: String) throws -> Int? {
        guard let rawValue = try value(after: flag) else { return nil }
        guard let value = Int(rawValue) else {
            throw CLIError.usage("\(flag) 必须是整数。")
        }
        return value
    }

    mutating func boolValue(after flag: String) throws -> Bool? {
        guard let rawValue = try value(after: flag) else { return nil }
        switch rawValue.lowercased() {
        case "1", "true", "yes", "on", "enabled":
            return true
        case "0", "false", "no", "off", "disabled":
            return false
        default:
            throw CLIError.usage("\(flag) 必须是 on/off 或 true/false。")
        }
    }
}

private enum CLIError: LocalizedError {
    case unknownCommand(String)
    case usage(String)

    var errorDescription: String? {
        switch self {
        case .unknownCommand(let command):
            return "未知命令：\(command)。运行 agentcontrol help 查看用法。"
        case .usage(let message):
            return message
        }
    }
}

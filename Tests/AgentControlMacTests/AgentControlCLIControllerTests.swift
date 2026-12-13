@testable import AgentControlMacRuntime
import XCTest

@MainActor
final class AgentControlCLIControllerTests: XCTestCase {
    func testConfigUpdateWritesTheSameDefaultsReadByAppModel() async throws {
        let suiteName = "AgentControlCLIControllerTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defaults.set(CodexRuntimeMode.exec.rawValue, forKey: AgentControlMacStorage.DefaultsKeys.codexRuntimeMode)
        defaults.set(
            AgentControlMacStorage.DefaultsKeys.currentCodexRuntimeModeDefaultVersion,
            forKey: AgentControlMacStorage.DefaultsKeys.codexRuntimeModeDefaultVersion
        )

        let logURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlCLIControllerTests-\(UUID().uuidString).json")
        let model = AgentControlAppModel(
            defaults: defaults,
            codexAppServerCredentialStore: CodexAppServerCredentialStore(
                service: "test.codex.\(UUID().uuidString)"
            ),
            telegramCredentialStore: TelegramCredentialStore(
                service: "test.telegram.\(UUID().uuidString)"
            ),
            runtimeLogStore: RuntimeLogStore(cacheURL: logURL)
        )
        let controller = AgentControlCommandLineController(model: model, defaults: defaults)

        let status = try await controller.updateConfiguration(AgentControlCLIConfigUpdate(
            codexModel: "gpt-cli-test",
            codexReasoningEffort: "medium",
            telegramAllowedUsers: "123, 456",
            telegramSilentNotifications: true
        ))

        XCTAssertEqual(status.codexModel, "gpt-cli-test")
        XCTAssertEqual(status.codexReasoningEffort, "medium")
        XCTAssertEqual(status.telegramAllowedUsers, ["123", "456"])
        XCTAssertTrue(status.telegramSilentNotifications)
        XCTAssertEqual(defaults.string(forKey: AgentControlMacStorage.DefaultsKeys.codexModel), "gpt-cli-test")
        XCTAssertEqual(defaults.string(forKey: AgentControlMacStorage.DefaultsKeys.codexReasoningEffort), "medium")
        XCTAssertEqual(defaults.string(forKey: AgentControlMacStorage.DefaultsKeys.telegramAllowedUsers), "123, 456")
        XCTAssertTrue(defaults.bool(forKey: AgentControlMacStorage.DefaultsKeys.telegramSilentNotifications))

        let appModelReadingSameDefaults = AgentControlAppModel(
            defaults: defaults,
            codexAppServerCredentialStore: CodexAppServerCredentialStore(
                service: "test.codex.\(UUID().uuidString)"
            ),
            telegramCredentialStore: TelegramCredentialStore(
                service: "test.telegram.\(UUID().uuidString)"
            ),
            runtimeLogStore: RuntimeLogStore(cacheURL: logURL)
        )
        XCTAssertEqual(appModelReadingSameDefaults.codexModel, "gpt-cli-test")
        XCTAssertEqual(appModelReadingSameDefaults.codexReasoningEffort, "medium")
        XCTAssertEqual(appModelReadingSameDefaults.parsedAllowedTelegramUsers(), ["123", "456"])
        XCTAssertTrue(appModelReadingSameDefaults.telegramSilentNotifications)
    }

    func testBackupConfigUpdateWritesSharedDefaults() throws {
        let suiteName = "AgentControlCLIControllerTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defaults.set(AppLanguagePreference.simplifiedChinese.rawValue, forKey: AgentControlMacStorage.DefaultsKeys.appLanguagePreference)

        let model = AgentControlAppModel(
            defaults: defaults,
            codexAppServerCredentialStore: CodexAppServerCredentialStore(
                service: "test.codex.\(UUID().uuidString)"
            ),
            telegramCredentialStore: TelegramCredentialStore(
                service: "test.telegram.\(UUID().uuidString)"
            ),
            runtimeLogStore: RuntimeLogStore(
                cacheURL: FileManager.default.temporaryDirectory
                    .appendingPathComponent("AgentControlCLIControllerTests-\(UUID().uuidString).json")
            )
        )
        let controller = AgentControlCommandLineController(model: model, defaults: defaults)

        let status = try controller.updateBackupConfiguration(AgentControlCLIBackupConfigUpdate(
            enabled: false,
            destinationPath: "/tmp/codex-backups",
            automationMode: "on-completion",
            scope: "project",
            scopeSessionID: "session-123",
            scopeSessionIDs: ["session-456"],
            scopeProjectPath: "/tmp/codex-project",
            scopeProjectPaths: ["/tmp/codex-project-two"],
            scheduleInterval: 2,
            scheduleUnit: "month",
            scheduleTime: "09:30",
            scheduleYear: 2026,
            scheduleMonthDay: 15,
            includeRawJSONL: false,
            retentionEnabled: false,
            retentionDays: 30,
            retentionMaxSessionSnapshots: 8,
            retentionMaxProjectSnapshots: 12,
            retentionMaxAllSnapshots: 6,
            retentionMaxSizeGigabytes: 2
        ))

        XCTAssertFalse(status.enabled)
        XCTAssertEqual(status.destinationPath, "/tmp/codex-backups")
        XCTAssertEqual(status.automationMode, "on-completion")
        XCTAssertEqual(status.scope, "project")
        XCTAssertEqual(status.scopeSessionID, "session-123,session-456")
        XCTAssertEqual(status.scopeProjectPath, "/tmp/codex-project,/tmp/codex-project-two")
        XCTAssertEqual(status.intervalMinutes, 86_400)
        XCTAssertEqual(status.scheduleText, "每 2 个月 15 日 09:30")
        XCTAssertEqual(status.scheduleInterval, 2)
        XCTAssertEqual(status.scheduleUnit, "month")
        XCTAssertEqual(status.scheduleTime, "09:30")
        XCTAssertEqual(status.scheduleYear, 2026)
        XCTAssertEqual(status.scheduleMonthDay, 15)
        XCTAssertFalse(status.includeRawJSONL)
        XCTAssertFalse(status.retentionEnabled)
        XCTAssertEqual(status.retentionDays, 30)
        XCTAssertEqual(status.retentionMaxSessionSnapshots, 8)
        XCTAssertEqual(status.retentionMaxProjectSnapshots, 12)
        XCTAssertEqual(status.retentionMaxAllSnapshots, 6)
        XCTAssertEqual(status.retentionMaxSizeBytes, 2 * 1_073_741_824)
        XCTAssertFalse(defaults.bool(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupFeatureEnabled))
        XCTAssertEqual(defaults.string(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupDestinationPath), "/tmp/codex-backups")
        XCTAssertEqual(defaults.string(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupAutomationMode), AgentControlBackupAutomationMode.onCompletion.rawValue)
        XCTAssertEqual(defaults.string(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupScope), AgentControlBackupScopeSelection.project.rawValue)
        XCTAssertEqual(defaults.string(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupScopeSessionID), "session-123")
        XCTAssertEqual(
            defaults.stringArray(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupScopeSessionIDs),
            ["session-123", "session-456"]
        )
        XCTAssertEqual(defaults.string(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupScopeProjectPath), "/tmp/codex-project")
        XCTAssertEqual(
            defaults.stringArray(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupScopeProjectPaths),
            ["/tmp/codex-project", "/tmp/codex-project-two"]
        )
        XCTAssertEqual(defaults.integer(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupIntervalMinutes), 86_400)
        XCTAssertEqual(defaults.integer(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupScheduleInterval), 2)
        XCTAssertEqual(defaults.string(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupScheduleUnit), "month")
        XCTAssertEqual(defaults.integer(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupScheduleMonthDay), 15)
        XCTAssertEqual(defaults.string(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupScheduleText), "每 2 个月 15 日 09:30")
        XCTAssertNotNil(defaults.object(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupScheduleTime) as? Date)
        XCTAssertFalse(defaults.bool(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupIncludeRawJSONL))
        XCTAssertFalse(defaults.bool(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupRetentionEnabled))
        XCTAssertEqual(defaults.integer(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupRetentionDays), 30)
        XCTAssertEqual(defaults.integer(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupRetentionMaxSessionSnapshots), 8)
        XCTAssertEqual(defaults.integer(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupRetentionMaxProjectSnapshots), 12)
        XCTAssertEqual(defaults.integer(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupRetentionMaxAllSnapshots), 6)
        let storedRetentionSize = defaults.object(
            forKey: AgentControlMacStorage.DefaultsKeys.codexBackupRetentionMaxSizeBytes
        ) as? NSNumber
        XCTAssertEqual(storedRetentionSize?.int64Value, 2 * 1_073_741_824)
    }

    func testDisabledBackupFeatureBlocksCLIBackupRuns() async throws {
        let suiteName = "AgentControlCLIControllerTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)

        let model = AgentControlAppModel(
            defaults: defaults,
            codexAppServerCredentialStore: CodexAppServerCredentialStore(
                service: "test.codex.\(UUID().uuidString)"
            ),
            telegramCredentialStore: TelegramCredentialStore(
                service: "test.telegram.\(UUID().uuidString)"
            ),
            runtimeLogStore: RuntimeLogStore(
                cacheURL: FileManager.default.temporaryDirectory
                    .appendingPathComponent("AgentControlCLIControllerTests-\(UUID().uuidString).json")
            )
        )
        let controller = AgentControlCommandLineController(model: model, defaults: defaults)

        _ = try controller.updateBackupConfiguration(AgentControlCLIBackupConfigUpdate(enabled: false))

        do {
            _ = try await controller.backupAll()
            XCTFail("Disabled backup feature should block backup runs.")
        } catch {
            XCTAssertFalse(error.localizedDescription.isEmpty)
        }
    }

    func testImmediateBackupDoesNotChangeAutomaticBackupLastRun() async throws {
        let suiteName = "AgentControlCLIControllerTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)

        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlCLIControllerTests-\(UUID().uuidString)", isDirectory: true)
        let sessionsURL = rootURL.appendingPathComponent("sessions", isDirectory: true)
        let destinationURL = rootURL.appendingPathComponent("backups", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsURL, withIntermediateDirectories: true)
        let sessionID = "019df920-b6bb-7ed2-a26c-6f1096c1e50d"
        try sessionJSONL(id: sessionID, title: "Immediate backup", cwd: "/tmp/project-a")
            .write(
                to: sessionsURL.appendingPathComponent("rollout-\(sessionID).jsonl"),
                atomically: true,
                encoding: .utf8
            )

        let model = AgentControlAppModel(
            defaults: defaults,
            codexAppServerCredentialStore: CodexAppServerCredentialStore(
                service: "test.codex.\(UUID().uuidString)"
            ),
            telegramCredentialStore: TelegramCredentialStore(
                service: "test.telegram.\(UUID().uuidString)"
            ),
            runtimeLogStore: RuntimeLogStore(
                cacheURL: rootURL.appendingPathComponent("runtime-log.json")
            ),
            backupService: CodexConversationBackupService(
                index: CodexSessionIndex(rootURL: sessionsURL)
            )
        )
        model.backupDestinationPath = destinationURL.path
        model.backupAutomationMode = .interval
        model.backupScopeSelection = .all
        let originalLastRunAt = Date(timeIntervalSince1970: 1_768_000_000)
        defaults.set(
            originalLastRunAt.timeIntervalSince1970,
            forKey: AgentControlMacStorage.DefaultsKeys.codexBackupLastRunAt
        )

        await model.backupNowIgnoringAutomationPlan()

        XCTAssertEqual(
            defaults.double(forKey: AgentControlMacStorage.DefaultsKeys.codexBackupLastRunAt),
            originalLastRunAt.timeIntervalSince1970
        )
        XCTAssertEqual(model.backupStorageStats.snapshotCount, 1)
    }

    func testSharedStorageIdentityMatchesMacAppBundleDomain() {
        XCTAssertEqual(AgentControlMacStorage.defaultsSuiteName, "com.agentcontrolkit.mac")
        XCTAssertEqual(AgentControlMacStorage.applicationSupportDirectoryName, "AgentControlMac")
        XCTAssertEqual(
            AgentControlMacStorage.Keychain.codexAppServerService,
            "com.agentcontrolkit.mac.codex-app-server"
        )
        XCTAssertEqual(
            AgentControlMacStorage.Keychain.telegramService,
            "com.agentcontrolkit.mac.telegram-control"
        )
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
}

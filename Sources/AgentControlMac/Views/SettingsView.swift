import AgentControlLAN
import AgentControlTelegram
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AgentControlAppModel

    var body: some View {
        let text = model.text

        Form {
            Section(text.t("应用", "App")) {
                Picker(text.t("App 语言", "App Language"), selection: $model.appLanguagePreference) {
                    ForEach(model.appLanguageOptions) { preference in
                        Text(text.languagePreferenceName(preference)).tag(preference.rawValue)
                    }
                }
                .pickerStyle(.segmented)

                Toggle(text.t("在 Dock 中显示图标", "Show Dock icon"), isOn: $model.showDockIcon)
                HStack {
                    Toggle(text.t("开机自动启动", "Launch at login"), isOn: Binding(
                        get: { model.launchAtLogin },
                        set: { enabled in
                            Task { await model.setLaunchAtLogin(enabled) }
                        }
                    ))
                    Spacer()
                    Button {
                        model.openLoginItemsSettings()
                    } label: {
                        Label(text.t("登录项设置", "Login Items Settings"), systemImage: "gearshape")
                    }
                }
                Text(model.launchAtLoginStatusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Codex Runtime") {
                LabeledContent(text.t("运行模式", "Run Mode")) {
                    Picker(text.t("运行模式", "Run Mode"), selection: $model.codexRuntimeMode) {
                        ForEach(model.codexRuntimeModeOptions) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 220)
                }
                LabeledContent(text.t("模型", "Model")) {
                    CodexModelPicker(model: model)
                        .frame(maxWidth: 260)
                }
                LabeledContent(text.t("思考级别", "Reasoning")) {
                    CodexReasoningEffortPicker(model: model)
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 260)
                }
                if model.codexRuntimeMode == .appServer {
                    TextField(text.t("WebSocket 地址", "WebSocket URL"), text: $model.codexAppServerEndpoint)
                        .settingsTextField()
                    LabeledContent(text.t("认证 Token", "Auth Token")) {
                        CredentialField(
                            text: text,
                            accessibilityLabel: text.t("认证 Token", "Auth Token"),
                            value: $model.codexAppServerToken,
                            hasSavedValue: model.hasCodexAppServerToken,
                            saveAction: { Task { await model.saveCodexAppServerToken() } },
                            clearAction: { Task { await model.clearCodexAppServerToken() } }
                        )
                    }
                    HStack {
                        Button {
                            Task { await model.checkCodexAppServerConnection() }
                        } label: {
                            Label(text.t("测试连接", "Test Connection"), systemImage: "network")
                        }
                        Text(model.codexAppServerStatusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    TextField(text.t("Codex 可执行文件", "Codex Executable"), text: $model.codexExecutablePath)
                        .settingsTextField()
                    Toggle(text.t("CLI fallback 使用 danger-full-access", "Use danger-full-access for CLI fallback"), isOn: $model.codexFullAuto)
                    Toggle(text.t("允许非 Git 工作区", "Allow non-Git workspaces"), isOn: $model.codexSkipGitRepoCheck)
                }
            }

            Section("Telegram") {
                LabeledContent(text.t("服务", "Service")) {
                    HStack(spacing: 10) {
                        StatusPill(
                            text: text.telegramStatusText(model.telegramStatus),
                            tone: AppFormatters.telegramTone(model.telegramStatus)
                        )
                        Button {
                            Task { await model.toggleTelegram() }
                        } label: {
                            Label(
                                model.isTelegramRunning ? text.t("停止", "Stop") : text.t("启动", "Start"),
                                systemImage: model.isTelegramRunning ? "stop.fill" : "play.fill"
                            )
                        }
                    }
                }
                LabeledContent("Bot Token") {
                    CredentialField(
                        text: text,
                        accessibilityLabel: "Bot Token",
                        value: $model.telegramToken,
                        hasSavedValue: model.hasTelegramToken,
                        saveAction: { Task { await model.saveTelegramToken() } },
                        clearAction: { Task { await model.clearTelegramToken() } }
                    )
                }
                Toggle(text.t("发送为静音通知", "Send as silent notifications"), isOn: $model.telegramSilentNotifications)
                LabeledContent(text.t("允许用户 ID", "Allowed User IDs")) {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("", text: $model.telegramAllowedUsers)
                            .settingsTextField(maxWidth: 420)
                            .accessibilityLabel(text.t("允许用户 ID", "Allowed User IDs"))
                        Text(model.telegramRecipientSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                LabeledContent(text.t("Telegram 提示语言", "Telegram Message Language")) {
                    Picker(text.t("Telegram 提示语言", "Telegram Message Language"), selection: $model.telegramMessageLanguage) {
                        ForEach(TelegramMessageLanguage.allCases) { language in
                            Text(text.telegramLanguageName(language)).tag(language.rawValue)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 220)
                }
                LabeledContent(text.t("测试推送", "Test Push")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            Task { await model.sendTelegramTestNotification() }
                        } label: {
                            Label(text.t("发送测试推送", "Send Test Push"), systemImage: "paperplane.fill")
                        }
                        .disabled(!model.hasTelegramToken && model.telegramToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Text(model.telegramLastDeliverySummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                LabeledContent(text.t("端口", "Port"), value: "\(AgentLocalNetworkGateway.defaultPort)")
                LabeledContent("Bonjour", value: AgentLocalNetworkGateway.bonjourType)
            } header: {
                Label {
                    Text(text.t("本地桥", "Bridge"))
                } icon: {
                    LocalBridgeIcon(size: .inline, isRunning: model.isGatewayRunning)
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}

private struct CredentialField: View {
    let text: AppText
    let accessibilityLabel: String
    @Binding var value: String
    let hasSavedValue: Bool
    let saveAction: () -> Void
    let clearAction: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SecureField("", text: $value)
                    .settingsTextField()
                    .accessibilityLabel(accessibilityLabel)
                Button(action: saveAction) {
                    Label(text.t("保存", "Save"), systemImage: "key.fill")
                }
                .disabled(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if hasSavedValue {
                    Button(role: .destructive, action: clearAction) {
                        Label(text.t("清除", "Clear"), systemImage: "key.slash.fill")
                    }
                }
            }
            Text(hasSavedValue
                ? text.t("已保存在 Keychain；输入新 token 可替换。", "Saved in Keychain. Enter a new token to replace it.")
                : text.t("Token 只保存到 Keychain。", "Token is only saved to Keychain.")
            )
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private extension View {
    func settingsTextField(maxWidth: CGFloat = 360) -> some View {
        textFieldStyle(.roundedBorder)
            .frame(minWidth: 260, maxWidth: maxWidth)
    }
}

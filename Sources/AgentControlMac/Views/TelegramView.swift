import SwiftUI

struct TelegramView: View {
    @ObservedObject var model: AgentControlAppModel

    var body: some View {
        let allowedUsers = model.parsedAllowedTelegramUsers()
        let text = model.text

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HeaderView(
                    title: text.t("Telegram 控制", "Telegram Control"),
                    subtitle: text.telegramStatusText(model.telegramStatus),
                    systemImage: "paperplane"
                ) {
                    Button {
                        Task { await model.toggleTelegram() }
                    } label: {
                        Label(
                            model.isTelegramRunning ? text.t("停止", "Stop") : text.t("启动", "Start"),
                            systemImage: model.isTelegramRunning ? "stop.fill" : "play.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 14) {
                        LabeledContent(text.t("状态", "Status")) {
                            StatusPill(
                                text: text.telegramStatusText(model.telegramStatus),
                                tone: AppFormatters.telegramTone(model.telegramStatus)
                            )
                        }

                        LabeledContent(text.t("允许用户 ID", "Allowed User IDs")) {
                            TextField("", text: $model.telegramAllowedUsers)
                                .textFieldStyle(.roundedBorder)
                                .frame(minWidth: 260, maxWidth: 420)
                                .accessibilityLabel(text.t("允许用户 ID", "Allowed User IDs"))
                        }

                        LabeledContent(text.t("已解析用户", "Parsed Users")) {
                            Text(allowedUsers.isEmpty ? text.t("无", "None") : allowedUsers.joined(separator: ", "))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(4)
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(text.t("命令", "Commands"))
                            .font(.headline)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], alignment: .leading, spacing: 10) {
                            CommandBadge(command: "/id")
                            CommandBadge(command: "/status")
                            CommandBadge(command: "/sessions")
                            CommandBadge(command: "/session <id>")
                            CommandBadge(command: "/use <id>")
                            CommandBadge(command: "/continue")
                            CommandBadge(command: "/watch")
                            CommandBadge(command: "/mute")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }
            }
            .padding(24)
        }
    }
}

private struct CommandBadge: View {
    let command: String

    var body: some View {
        Text(command)
            .font(.system(.body, design: .monospaced))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}

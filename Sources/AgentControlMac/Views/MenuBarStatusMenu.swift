import AppKit
import SwiftUI

struct MenuBarStatusMenu: View {
    @ObservedObject var model: AgentControlAppModel
    let openMainWindow: () -> Void

    var body: some View {
        let text = model.text

        Button(text.t("打开主窗口", "Open Main Window"), action: openMainWindow)
            .keyboardShortcut("o", modifiers: [.command])

        Button(text.t("刷新", "Refresh")) {
            Task { await model.refresh() }
        }
        .keyboardShortcut("r", modifiers: [.command])

        Divider()

        let gatewayTone = AppFormatters.gatewayTone(model.gatewayStatus)
        bridgeStatusItem(
            title: "\(text.t("本地桥", "Bridge")) \(text.gatewayStatusText(model.gatewayStatus))",
            tone: gatewayTone,
            isRunning: model.isGatewayRunning
        )

        let telegramTone = AppFormatters.telegramTone(model.telegramStatus)
        statusItem(
            title: "Telegram \(text.telegramStatusText(model.telegramStatus))",
            tone: telegramTone
        )

        Divider()

        Button(model.isGatewayRunning ? text.t("停止本地桥", "Stop Bridge") : text.t("启动本地桥", "Start Bridge")) {
            Task { await model.toggleGateway() }
        }

        Button(model.isTelegramRunning ? text.t("停止 Telegram", "Stop Telegram") : text.t("启动 Telegram", "Start Telegram")) {
            Task { await model.toggleTelegram() }
        }

        Divider()

        Toggle(text.t("显示 Dock 图标", "Show Dock Icon"), isOn: $model.showDockIcon)

        Divider()

        Button(text.t("退出 Agent Control", "Quit Agent Control")) {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: [.command])
    }

    private func statusItem(title: String, tone: AppStatusTone) -> some View {
        Label(title, systemImage: tone.systemImage)
            .foregroundStyle(tone.color)
    }

    private func bridgeStatusItem(title: String, tone: AppStatusTone, isRunning: Bool) -> some View {
        Label {
            Text(title)
        } icon: {
            LocalBridgeIcon(size: .inline, isRunning: isRunning)
        }
        .foregroundStyle(tone.color)
    }
}

struct MenuBarStatusLabel: View {
    @ObservedObject var model: AgentControlAppModel

    var body: some View {
        LocalBridgeIcon(size: .menuBar, isRunning: model.isGatewayRunning || model.isTelegramRunning)
            .help("Agent Control")
    }
}

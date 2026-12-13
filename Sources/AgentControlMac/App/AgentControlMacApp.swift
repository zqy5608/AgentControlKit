import AgentControlMacRuntime
import SwiftUI

@main
struct AgentControlMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @StateObject private var model = AgentControlAppModel()

    var body: some Scene {
        WindowGroup("Agent Control", id: "main") {
            AgentControlRootView(model: model)
                .frame(minWidth: 960, minHeight: 640)
                .onReceive(NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)) { _ in
                    model.refreshAppLanguageFromSystem()
                }
                .task {
                    await model.bootstrapIfNeeded()
                }
        }
        .defaultSize(width: 1080, height: 720)
        .windowResizability(.contentMinSize)
        .commands {
            CommandMenu(menuText.commandMenuTitle) {
                Button(menuText.openMainWindow) {
                    openMainWindow()
                }
                .keyboardShortcut("o", modifiers: [.command])

                Divider()

                Button(menuText.refresh) {
                    Task { await model.refresh() }
                }
                .keyboardShortcut("r", modifiers: [.command])

                Divider()

                Button(model.isGatewayRunning ? menuText.stopGateway : menuText.startGateway) {
                    Task { await model.toggleGateway() }
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            }
        }

        MenuBarExtra {
            AgentControlMenuBarRootMenu(model: model, openMainWindow: openMainWindow)
        } label: {
            AgentControlMenuBarRootLabel(model: model)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            AgentControlSettingsRootView(model: model)
                .frame(width: 520)
        }
    }

    private func openMainWindow() {
        AgentControlMacDockController.restoreSavedPolicy()
        openWindow(id: "main")
        AgentControlMacDockController.activateApp()
    }

    private var menuText: MacApplicationMenuText {
        MacApplicationMenuText(language: model.appLanguage)
    }
}

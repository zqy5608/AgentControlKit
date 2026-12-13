import SwiftUI

public struct AgentControlRootView: View {
    @ObservedObject private var model: AgentControlAppModel

    public init(model: AgentControlAppModel) {
        self.model = model
    }

    public var body: some View {
        ContentView(model: model)
    }
}

public struct AgentControlSettingsRootView: View {
    @ObservedObject private var model: AgentControlAppModel

    public init(model: AgentControlAppModel) {
        self.model = model
    }

    public var body: some View {
        SettingsView(model: model)
    }
}

public struct AgentControlMenuBarRootMenu: View {
    @ObservedObject private var model: AgentControlAppModel
    private let openMainWindow: () -> Void

    public init(
        model: AgentControlAppModel,
        openMainWindow: @escaping () -> Void
    ) {
        self.model = model
        self.openMainWindow = openMainWindow
    }

    public var body: some View {
        MenuBarStatusMenu(model: model, openMainWindow: openMainWindow)
    }
}

public struct AgentControlMenuBarRootLabel: View {
    @ObservedObject private var model: AgentControlAppModel

    public init(model: AgentControlAppModel) {
        self.model = model
    }

    public var body: some View {
        MenuBarStatusLabel(model: model)
    }
}

@MainActor
public enum AgentControlMacDockController {
    public static func restoreSavedPolicy(activate: Bool = false) {
        DockIconController.restoreSavedPolicy(activate: activate)
    }

    public static func activateApp() {
        DockIconController.activateApp()
    }

    public static func hideForBackground() {
        DockIconController.hideForBackground()
    }
}

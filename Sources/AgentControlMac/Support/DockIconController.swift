import AppKit
import Foundation

enum DockIconController {
    static let showDockIconDefaultsKey = "showDockIcon"

    static func savedShowDockIcon(defaults: UserDefaults = AgentControlMacStorage.sharedDefaults) -> Bool {
        guard defaults.object(forKey: showDockIconDefaultsKey) != nil else {
            return true
        }
        return defaults.bool(forKey: showDockIconDefaultsKey)
    }

    @MainActor
    static func apply(showDockIcon: Bool, activate: Bool = false) {
        NSApp.setActivationPolicy(showDockIcon ? .regular : .accessory)
        if activate {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @MainActor
    static func restoreSavedPolicy(activate: Bool = false, defaults: UserDefaults = AgentControlMacStorage.sharedDefaults) {
        apply(showDockIcon: savedShowDockIcon(defaults: defaults), activate: activate)
    }

    @MainActor
    static func hideForBackground() {
        apply(showDockIcon: false)
    }

    @MainActor
    static func activateApp() {
        NSApp.activate(ignoringOtherApps: true)
    }
}

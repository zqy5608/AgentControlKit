import AgentControlMacRuntime
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AgentControlMacDockController.restoreSavedPolicy(activate: true)
        applyApplicationIcon()
        observeWindowClose()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        NotificationCenter.default.removeObserver(self)
    }

    private func observeWindowClose() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowWillClose(_:)),
            name: NSWindow.willCloseNotification,
            object: nil
        )
    }

    @objc private func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              Self.shouldHideDockAfterClosing(window)
        else {
            return
        }

        if !Self.hasVisibleAppWindow(excluding: window) {
            AgentControlMacDockController.hideForBackground()
        }
    }

    private static func shouldHideDockAfterClosing(_ window: NSWindow) -> Bool {
        window.level == .normal && (window.canBecomeMain || window.canBecomeKey)
    }

    private static func hasVisibleAppWindow(excluding closingWindow: NSWindow) -> Bool {
        NSApp.windows.contains { window in
            window !== closingWindow &&
            window.isVisible && shouldHideDockAfterClosing(window)
        }
    }

    private func applyApplicationIcon() {
        let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
            ?? Bundle.module.url(forResource: "AppIcon", withExtension: "icns")
        guard let iconURL, let image = NSImage(contentsOf: iconURL) else {
            return
        }
        NSApp.applicationIconImage = image
    }
}

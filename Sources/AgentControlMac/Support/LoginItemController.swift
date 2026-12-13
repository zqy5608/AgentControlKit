import AppKit
import ServiceManagement

struct LoginItemStatusSnapshot: Equatable {
    let isRequested: Bool
    let kind: LoginItemStatusKind

    var message: String {
        AppText(language: .simplifiedChinese).loginItemStatusText(kind)
    }
}

enum LoginItemStatusKind: Equatable, Sendable {
    case enabled
    case requiresApproval
    case notRegistered
    case notFound
    case unknown
}

enum LoginItemController {
    static func statusSnapshot() -> LoginItemStatusSnapshot {
        switch SMAppService.mainApp.status {
        case .enabled:
            return LoginItemStatusSnapshot(isRequested: true, kind: .enabled)
        case .requiresApproval:
            return LoginItemStatusSnapshot(isRequested: true, kind: .requiresApproval)
        case .notRegistered:
            return LoginItemStatusSnapshot(isRequested: false, kind: .notRegistered)
        case .notFound:
            return LoginItemStatusSnapshot(isRequested: false, kind: .notFound)
        @unknown default:
            return LoginItemStatusSnapshot(isRequested: false, kind: .unknown)
        }
    }

    static func setEnabled(_ enabled: Bool) throws {
        let service = SMAppService.mainApp
        if enabled {
            guard service.status != .enabled else { return }
            try service.register()
        } else {
            guard service.status != .notRegistered else { return }
            try service.unregister()
        }
    }

    static func openLoginItemsSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}

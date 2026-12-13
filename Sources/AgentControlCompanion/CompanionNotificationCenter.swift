#if os(iOS)
import UserNotifications

enum CompanionSessionNotificationKind {
    case completed
    case approvalRequired
    case failed

    var identifier: String {
        switch self {
        case .completed:
            return "completed"
        case .approvalRequired:
            return "approval"
        case .failed:
            return "failed"
        }
    }
}

@MainActor
final class CompanionNotificationCenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = CompanionNotificationCenter()

    private override init() {
        super.init()
    }

    func configureForegroundPresentation() {
        UNUserNotificationCenter.current().delegate = self
    }

    func requestAuthorizationIfNeeded() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()

        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    func notify(_ kind: CompanionSessionNotificationKind, for session: CompanionSession, marker: String) async {
        guard await requestAuthorizationIfNeeded() else { return }

        let content = UNMutableNotificationContent()
        content.title = title(for: kind, session: session)
        content.body = body(for: kind, session: session)
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "agent-control-\(kind.identifier)-\(session.id)-\(marker)",
            content: content,
            trigger: nil
        )
        try? await UNUserNotificationCenter.current().add(request)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    private func title(for kind: CompanionSessionNotificationKind, session: CompanionSession) -> String {
        switch kind {
        case .completed:
            return "任务已完成"
        case .approvalRequired:
            return session.intervention?.title ?? "需要审核权限"
        case .failed:
            return "任务失败"
        }
    }

    private func body(for kind: CompanionSessionNotificationKind, session: CompanionSession) -> String {
        switch kind {
        case .completed:
            return compact(session.lastMessage ?? session.previewText ?? session.displayTitle)
        case .approvalRequired:
            return approvalBody(for: session)
        case .failed:
            return compact(session.failureMessage ?? session.lastMessage ?? session.previewText ?? session.displayTitle)
        }
    }

    private func approvalBody(for session: CompanionSession) -> String {
        if let message = session.intervention?.message, !message.isEmpty {
            return compact(message)
        }
        if let toolName = session.activePermission?.toolName, !toolName.isEmpty {
            return "Codex 请求执行 \(toolName)"
        }
        if let lastMessage = session.lastMessage ?? session.previewText, !lastMessage.isEmpty {
            return compact(lastMessage)
        }
        return session.phase.description
    }

    private func compact(_ text: String) -> String {
        let normalized = text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.count > 180 else { return normalized }
        return "\(normalized.prefix(180))..."
    }
}
#endif

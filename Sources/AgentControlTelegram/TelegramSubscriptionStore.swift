import AgentControlCore
import Foundation

public struct TelegramSubscription: Codable, Equatable, Identifiable, Sendable {
    public var userID: String
    public var chatID: Int64
    public var watchedSessionIDs: [String]
    public var watchedProjectIDs: [String]
    public var activeSessionID: String?
    public var isMuted: Bool
    public var updatedAt: Date

    public var id: String { userID }

    public init(
        userID: String,
        chatID: Int64,
        watchedSessionIDs: [String] = [],
        watchedProjectIDs: [String] = [],
        activeSessionID: String? = nil,
        isMuted: Bool = false,
        updatedAt: Date = Date()
    ) {
        self.userID = userID
        self.chatID = chatID
        self.watchedSessionIDs = watchedSessionIDs
        self.watchedProjectIDs = watchedProjectIDs
        self.activeSessionID = activeSessionID
        self.isMuted = isMuted
        self.updatedAt = updatedAt
    }

    public func receivesNotifications(for session: AgentSession) -> Bool {
        guard !isMuted else { return false }
        let projectID = TelegramSubscriptionStore.projectID(for: session)
        if activeSessionID == session.id || watchedSessionIDs.contains(session.id) {
            return true
        }
        if watchedProjectIDs.contains(projectID) {
            return true
        }
        return false
    }

    public func receivesProjectNotifications(for session: AgentSession) -> Bool {
        guard !isMuted else { return false }
        let projectID = TelegramSubscriptionStore.projectID(for: session)
        return watchedProjectIDs.contains(projectID)
    }

}

public struct TelegramSubscriptionStore: @unchecked Sendable {
    public static let didChangeNotification = Notification.Name("TelegramSubscriptionStoreDidChange")

    public struct CleanupResult: Equatable, Sendable {
        public let removedSessionReferenceCount: Int
        public let clearedActiveSessionCount: Int

        public var didChange: Bool {
            removedSessionReferenceCount > 0 || clearedActiveSessionCount > 0
        }
    }

    private let defaults: UserDefaults
    private let key: String

    public init(
        defaults: UserDefaults = .standard,
        key: String = "agentControlTelegramSubscriptions"
    ) {
        self.defaults = defaults
        self.key = key
    }

    public func loadSubscriptions() -> [TelegramSubscription] {
        guard let data = defaults.data(forKey: key) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([TelegramSubscription].self, from: data)) ?? []
    }

    public func subscription(for userID: String) -> TelegramSubscription? {
        let normalized = TelegramAccessPolicy.normalizedUserID(userID)
        return loadSubscriptions().first { $0.userID == normalized }
    }

    public func registerPrivateChat(userID: String, chatID: Int64) {
        guard let normalized = TelegramAccessPolicy.normalizedUserID(userID) else { return }
        var subscriptions = loadSubscriptions()
        var subscription = subscriptions.first { $0.userID == normalized }
            ?? TelegramSubscription(userID: normalized, chatID: chatID)
        subscription.chatID = chatID
        subscription.updatedAt = Date()
        upsert(subscription, into: &subscriptions)
        save(subscriptions)
    }

    public func clearNotificationSubscriptions(userID: String, chatID: Int64) {
        mutate(userID: userID, chatID: chatID) { subscription in
            subscription.watchedSessionIDs = []
            subscription.watchedProjectIDs = []
        }
    }

    @discardableResult
    public func removeArchivedSessionReferences(_ sessionIDs: Set<String>) -> CleanupResult {
        let archivedSessionIDs = Set(sessionIDs.map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty })
        guard !archivedSessionIDs.isEmpty else {
            return CleanupResult(removedSessionReferenceCount: 0, clearedActiveSessionCount: 0)
        }

        var subscriptions = loadSubscriptions()
        var removedSessionReferenceCount = 0
        var clearedActiveSessionCount = 0

        for index in subscriptions.indices {
            let previousCount = subscriptions[index].watchedSessionIDs.count
            subscriptions[index].watchedSessionIDs.removeAll { archivedSessionIDs.contains($0) }
            let removedFromSubscription = previousCount - subscriptions[index].watchedSessionIDs.count
            var didChangeSubscription = removedFromSubscription > 0
            removedSessionReferenceCount += removedFromSubscription

            if let activeSessionID = subscriptions[index].activeSessionID,
               archivedSessionIDs.contains(activeSessionID) {
                subscriptions[index].activeSessionID = nil
                clearedActiveSessionCount += 1
                didChangeSubscription = true
            }

            if didChangeSubscription {
                subscriptions[index].updatedAt = Date()
            }
        }

        let result = CleanupResult(
            removedSessionReferenceCount: removedSessionReferenceCount,
            clearedActiveSessionCount: clearedActiveSessionCount
        )
        if result.didChange {
            save(subscriptions)
        }
        return result
    }

    public func watchSession(userID: String, chatID: Int64, sessionID: String) {
        mutate(userID: userID, chatID: chatID) { subscription in
            let normalizedSessionID = sessionID.trimmingCharacters(in: .whitespacesAndNewlines)
            addSanitized(normalizedSessionID, to: &subscription.watchedSessionIDs)
        }
    }

    public func unwatchSession(userID: String, chatID: Int64, sessionID: String) {
        mutate(userID: userID, chatID: chatID) { subscription in
            let normalizedSessionID = sessionID.trimmingCharacters(in: .whitespacesAndNewlines)
            subscription.watchedSessionIDs.removeAll { $0 == normalizedSessionID }
        }
    }

    public func watchProject(userID: String, chatID: Int64, projectID: String) {
        mutate(userID: userID, chatID: chatID) { subscription in
            let normalizedProjectID = Self.normalizedProjectID(projectID)
            addSanitized(normalizedProjectID, to: &subscription.watchedProjectIDs)
        }
    }

    public func unwatchProject(userID: String, chatID: Int64, projectID: String) {
        mutate(userID: userID, chatID: chatID) { subscription in
            let normalizedProjectID = Self.normalizedProjectID(projectID)
            subscription.watchedProjectIDs.removeAll { $0 == normalizedProjectID }
        }
    }

    public func setMuted(_ isMuted: Bool, userID: String, chatID: Int64) {
        mutate(userID: userID, chatID: chatID) { subscription in
            subscription.isMuted = isMuted
        }
    }

    public func bindActiveSession(userID: String, chatID: Int64, sessionID: String) {
        mutate(userID: userID, chatID: chatID) { subscription in
            subscription.activeSessionID = sessionID.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    public func clearActiveSession(userID: String, chatID: Int64) {
        mutate(userID: userID, chatID: chatID) { subscription in
            subscription.activeSessionID = nil
        }
    }

    public func recipients(for session: AgentSession, allowedUserIDs: [String]) -> [TelegramSubscription] {
        effectiveSubscriptions(forAllowedUserIDs: allowedUserIDs)
            .filter { $0.receivesNotifications(for: session) }
    }

    public func configurableSubscriptions(forAllowedUserIDs allowedUserIDs: [String]) -> [TelegramSubscription] {
        effectiveSubscriptions(forAllowedUserIDs: allowedUserIDs)
    }

    private func effectiveSubscriptions(forAllowedUserIDs allowedUserIDs: [String]) -> [TelegramSubscription] {
        let allowed = Set(allowedUserIDs.compactMap(TelegramAccessPolicy.normalizedUserID(_:)))
        guard !allowed.isEmpty else { return [] }

        var subscriptionsByUserID: [String: TelegramSubscription] = [:]
        for subscription in loadSubscriptions() where allowed.contains(subscription.userID) {
            subscriptionsByUserID[subscription.userID] = subscription
        }

        return allowed.sorted().compactMap { userID in
            subscriptionsByUserID[userID]
                ?? allowedUserPlaceholderSubscription(userID: userID)
        }
    }

    public static func projectID(for session: AgentSession) -> String {
        normalizedProjectID(session.cwd)
    }

    public static func normalizedProjectID(_ rawValue: String) -> String {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        return URL(fileURLWithPath: trimmed, isDirectory: true).standardizedFileURL.path
    }

    public func removeSubscription(userID: String) {
        guard let normalized = TelegramAccessPolicy.normalizedUserID(userID) else { return }
        var subscriptions = loadSubscriptions()
        subscriptions.removeAll { $0.userID == normalized }
        save(subscriptions)
    }

    public func clear() {
        defaults.removeObject(forKey: key)
        postDidChange()
    }

    private func mutate(userID: String, chatID: Int64, mutation: (inout TelegramSubscription) -> Void) {
        guard let normalized = TelegramAccessPolicy.normalizedUserID(userID) else { return }
        var subscriptions = loadSubscriptions()
        var subscription = subscriptions.first { $0.userID == normalized }
            ?? TelegramSubscription(userID: normalized, chatID: chatID)
        subscription.chatID = chatID
        mutation(&subscription)
        subscription.updatedAt = Date()
        upsert(subscription, into: &subscriptions)
        save(subscriptions)
    }

    private func upsert(_ subscription: TelegramSubscription, into subscriptions: inout [TelegramSubscription]) {
        if let index = subscriptions.firstIndex(where: { $0.userID == subscription.userID }) {
            subscriptions[index] = subscription
        } else {
            subscriptions.append(subscription)
        }
    }

    private func allowedUserPlaceholderSubscription(userID: String) -> TelegramSubscription? {
        guard let chatID = Int64(userID) else { return nil }
        return TelegramSubscription(userID: userID, chatID: chatID)
    }

    private func save(_ subscriptions: [TelegramSubscription]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(subscriptions) {
            defaults.set(data, forKey: key)
            postDidChange()
        }
    }

    private func addSanitized(_ value: String, to values: inout [String]) {
        values = sanitizedUniqueValues(values + [value])
    }

    private func sanitizedUniqueValues(
        _ values: [String],
        transform: (String) -> String = { $0 }
    ) -> [String] {
        Array(Set(values.map {
            transform($0.trimmingCharacters(in: .whitespacesAndNewlines))
        }.filter { !$0.isEmpty })).sorted()
    }

    private func postDidChange() {
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }
}

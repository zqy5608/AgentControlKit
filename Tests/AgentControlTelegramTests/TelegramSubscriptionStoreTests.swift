import XCTest
@testable import AgentControlCore
@testable import AgentControlTelegram

final class TelegramSubscriptionStoreTests: XCTestCase {
    func testNewPrivateChatDoesNotReceiveUntilSubscribed() {
        let session = makeSession()
        let store = makeStore()

        store.registerPrivateChat(userID: "123", chatID: 99)

        XCTAssertTrue(store.recipients(for: session, allowedUserIDs: ["123"]).isEmpty)
    }

    func testAllowedUserWithoutStoredSubscriptionIsConfigurableButDoesNotReceive() throws {
        let session = makeSession()
        let store = makeStore()

        XCTAssertTrue(store.recipients(for: session, allowedUserIDs: ["tg:123"]).isEmpty)

        let configurable = try XCTUnwrap(store.configurableSubscriptions(forAllowedUserIDs: ["tg:123"]).first)
        XCTAssertEqual(configurable.userID, "123")
        XCTAssertEqual(configurable.chatID, 123)
        XCTAssertNil(store.subscription(for: "123"))
    }

    func testConfigurableSubscriptionsIncludeAllowedUsersWithoutImplicitPush() throws {
        let store = makeStore()

        let subscription = try XCTUnwrap(store.configurableSubscriptions(forAllowedUserIDs: ["tg:123"]).first)

        XCTAssertEqual(subscription.userID, "123")
        XCTAssertEqual(subscription.chatID, 123)
    }

    func testUnwatchSessionRemovesWatchedSession() {
        let session = makeSession()
        let store = makeStore()

        store.watchSession(userID: "123", chatID: 99, sessionID: session.id)
        XCTAssertEqual(store.recipients(for: session, allowedUserIDs: ["123"]).map(\.chatID), [99])

        store.unwatchSession(userID: "123", chatID: 99, sessionID: session.id)

        XCTAssertTrue(store.recipients(for: session, allowedUserIDs: ["123"]).isEmpty)
    }

    func testProjectSubscriptionMatchesSessionsInProject() {
        let session = makeSession()
        let store = makeStore()

        store.watchProject(
            userID: "123",
            chatID: 99,
            projectID: TelegramSubscriptionStore.projectID(for: session)
        )

        XCTAssertEqual(store.recipients(for: session, allowedUserIDs: ["123"]).map(\.chatID), [99])
    }

    func testUnwatchProjectRemovesWatchedProject() {
        let session = makeSession()
        let store = makeStore()

        store.watchProject(
            userID: "123",
            chatID: 99,
            projectID: TelegramSubscriptionStore.projectID(for: session)
        )
        XCTAssertEqual(store.recipients(for: session, allowedUserIDs: ["123"]).map(\.chatID), [99])

        store.unwatchProject(
            userID: "123",
            chatID: 99,
            projectID: TelegramSubscriptionStore.projectID(for: session)
        )

        XCTAssertTrue(store.recipients(for: session, allowedUserIDs: ["123"]).isEmpty)
    }

    func testClearingNotificationSubscriptionsRemovesSessionsAndProjects() throws {
        let session = makeSession()
        let store = makeStore()

        store.registerPrivateChat(userID: "123", chatID: 99)
        store.watchSession(userID: "123", chatID: 99, sessionID: session.id)
        store.watchProject(
            userID: "123",
            chatID: 99,
            projectID: TelegramSubscriptionStore.projectID(for: session)
        )
        store.clearNotificationSubscriptions(userID: "123", chatID: 99)

        let subscription = try XCTUnwrap(store.subscription(for: "123"))
        XCTAssertTrue(subscription.watchedSessionIDs.isEmpty)
        XCTAssertTrue(subscription.watchedProjectIDs.isEmpty)
        XCTAssertTrue(store.recipients(for: session, allowedUserIDs: ["123"]).isEmpty)
    }

    func testActiveSessionBindingReceivesNotifications() {
        let session = makeSession()
        let store = makeStore()

        store.bindActiveSession(userID: "123", chatID: 99, sessionID: session.id)

        let recipients = store.recipients(for: session, allowedUserIDs: ["123"])

        XCTAssertEqual(recipients.map(\.chatID), [99])
    }

    func testArchivedSessionReferencesAreRemovedFromSubscriptions() throws {
        let session = makeSession()
        let archivedSessionID = "archived-session"
        let store = makeStore()

        store.registerPrivateChat(userID: "123", chatID: 99)
        store.watchSession(userID: "123", chatID: 99, sessionID: session.id)
        store.watchSession(userID: "123", chatID: 99, sessionID: archivedSessionID)
        store.bindActiveSession(userID: "123", chatID: 99, sessionID: archivedSessionID)

        let cleanup = store.removeArchivedSessionReferences([archivedSessionID])
        let subscription = try XCTUnwrap(store.subscription(for: "123"))

        XCTAssertTrue(cleanup.didChange)
        XCTAssertEqual(cleanup.removedSessionReferenceCount, 1)
        XCTAssertEqual(cleanup.clearedActiveSessionCount, 1)
        XCTAssertEqual(subscription.watchedSessionIDs, [session.id])
        XCTAssertNil(subscription.activeSessionID)
        XCTAssertEqual(store.recipients(for: session, allowedUserIDs: ["123"]).map(\.chatID), [99])
    }

    func testMutedActiveSessionBindingDoesNotReceiveNotifications() {
        let session = makeSession()
        let store = makeStore()

        store.bindActiveSession(userID: "123", chatID: 99, sessionID: session.id)
        store.setMuted(true, userID: "123", chatID: 99)

        XCTAssertTrue(store.recipients(for: session, allowedUserIDs: ["123"]).isEmpty)
    }

    func testUnauthorizedActiveSessionBindingDoesNotReceiveNotifications() {
        let session = makeSession()
        let store = makeStore()

        store.bindActiveSession(userID: "123", chatID: 99, sessionID: session.id)

        XCTAssertTrue(store.recipients(for: session, allowedUserIDs: ["456"]).isEmpty)
    }

    private func makeSession() -> AgentSession {
        AgentSession(id: "abcdef1234567890", provider: .codex, cwd: "/tmp/demo", displayTitle: "Demo")
    }

    private func makeStore(
        defaults: UserDefaults? = nil
    ) -> TelegramSubscriptionStore {
        TelegramSubscriptionStore(
            defaults: defaults ?? makeDefaults(),
            key: "subscriptions"
        )
    }

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "AgentControlKitTests-\(UUID().uuidString)")!
    }
}

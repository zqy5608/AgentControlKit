import XCTest
@testable import AgentControlCore
@testable import AgentControlTelegram

final class TelegramCommandRouterTests: XCTestCase {
    private let sender = TelegramCommandSender(userID: "123", chatID: 99)

    func testCommandParserRemovesBotMention() {
        let command = TelegramCommand("/continue@AgentBot abc hello")

        XCTAssertEqual(command?.name, "continue")
        XCTAssertEqual(command?.arguments, "abc hello")
    }

    func testPlainTextIsNotParsedAsCommand() {
        XCTAssertNil(TelegramCommand("分析 App 是否能与 Codex Desktop 联动。"))
    }

    func testAccessPolicyAcceptsPrefixedAllowlistIDs() {
        let policy = TelegramAccessPolicy(allowedUserIDs: ["tg:12345"])
        let message = TelegramMessage(
            messageID: 1,
            from: TelegramUser(id: 12345),
            chat: TelegramChat(id: 99, type: "private"),
            text: "/status"
        )

        XCTAssertTrue(policy.isAllowed(message))
    }

    func testRouterResolvesSessionPrefix() async {
        let session = makeSession()
        let (router, _) = makeRouter(sessions: [session])

        let response = await router.response(
            for: TelegramCommand("/session abc"),
            sender: sender
        )

        XCTAssertTrue(response.contains("abcdef123"))
        XCTAssertTrue(response.contains("Demo"))
    }

    func testUseCommandBindsActiveSession() async {
        let session = makeSession()
        let (router, store) = makeRouter(sessions: [session])

        let response = await router.response(for: TelegramCommand("/use abc"), sender: sender)

        XCTAssertTrue(response.contains("bound"))
        XCTAssertEqual(store.subscription(for: sender.userID)?.activeSessionID, session.id)
    }

    func testUseCommandFormatsBoundSessionTitleForTelegram() async {
        let session = makeSession()
        let (router, _) = makeRouter(sessions: [session])

        let response = await router.formattedResponse(
            for: TelegramCommand("/use abc"),
            sender: sender
        )

        XCTAssertEqual(response.parseMode, .html)
        XCTAssertTrue(response.text.contains("<i>Demo</i>"))
    }

    func testWatchProjectCommandSubscribesProject() async {
        let session = makeProjectSession()
        let (router, store) = makeRouter(sessions: [session])

        let response = await router.response(for: TelegramCommand("/watch project AgentControlKit"), sender: sender)

        XCTAssertTrue(response.contains("Watching project AgentControlKit"))
        XCTAssertEqual(store.recipients(for: session, allowedUserIDs: ["123"]).map(\.chatID), [99])
    }

    func testUnwatchProjectCommandExcludesProject() async {
        let session = makeProjectSession()
        let (router, store) = makeRouter(sessions: [session])

        _ = await router.response(for: TelegramCommand("/unwatch project abcdef123456"), sender: sender)

        XCTAssertTrue(store.recipients(for: session, allowedUserIDs: ["123"]).isEmpty)
    }

    func testUnbindCommandClearsActiveSession() async {
        let session = makeSession()
        let (router, store) = makeRouter(sessions: [session])

        _ = await router.response(for: TelegramCommand("/use abc"), sender: sender)
        let response = await router.response(for: TelegramCommand("/unbind"), sender: sender)

        XCTAssertTrue(response.contains("cleared"))
        XCTAssertNil(store.subscription(for: sender.userID)?.activeSessionID)
    }

    private func makeSession() -> AgentSession {
        AgentSession(id: "abcdef123", provider: .codex, cwd: "/tmp/demo", displayTitle: "Demo")
    }

    private func makeProjectSession() -> AgentSession {
        AgentSession(
            id: "abcdef123456",
            provider: .codex,
            cwd: "/tmp/AgentControlKit",
            projectName: "AgentControlKit",
            displayTitle: "Demo"
        )
    }

    private func makeRouter(
        sessions: [AgentSession]
    ) -> (router: TelegramCommandRouter, store: TelegramSubscriptionStore) {
        let store = TelegramSubscriptionStore(
            defaults: UserDefaults(suiteName: "AgentControlKitTests-\(UUID().uuidString)")!,
            key: "subscriptions"
        )
        let backend = InMemoryAgentControlBackend(sessions: sessions)
        return (TelegramCommandRouter(backend: backend, subscriptionStore: store), store)
    }
}

import XCTest
@testable import AgentControlCore
@testable import AgentControlTelegram

final class TelegramControlServiceTests: XCTestCase {
    func testCompletedNotificationUsesExplicitSubscriptionRecipient() async {
        let session = makeCompletedSession()
        let store = makeStore()
        store.watchSession(userID: "123", chatID: 123, sessionID: session.id)
        let transport = TelegramRequestRecorder()
        let service = TelegramControlService(
            token: "test-token",
            allowedUserIDs: ["tg:123"],
            backend: InMemoryAgentControlBackend(),
            apiBaseURL: URL(string: "https://telegram.example")!,
            transport: transport,
            subscriptionStore: store
        )

        let deliveries = await service.notify(kind: .completed, session: session)

        let messages = await transport.sentMessages()
        XCTAssertEqual(deliveries, [
            TelegramNotificationDelivery(userID: "123", chatID: 123, didSend: true),
        ])
        XCTAssertEqual(
            messages,
            [
                SentTelegramMessage(
                    chatID: 123,
                    text: "All done",
                    disableNotification: false
                ),
            ]
        )
    }

    func testNotifyReadsAllowedUserProviderAtDeliveryTime() async {
        let session = makeCompletedSession()
        let store = makeStore()
        store.watchSession(userID: "123", chatID: 123, sessionID: session.id)
        let transport = TelegramRequestRecorder()
        var allowedUsers: [String] = []
        let service = TelegramControlService(
            token: "test-token",
            allowedUserIDsProvider: { allowedUsers },
            backend: InMemoryAgentControlBackend(),
            apiBaseURL: URL(string: "https://telegram.example")!,
            transport: transport,
            subscriptionStore: store
        )

        let initialDeliveries = await service.notify(kind: .completed, session: session)
        XCTAssertTrue(initialDeliveries.isEmpty)

        allowedUsers = ["tg:123"]
        let deliveries = await service.notify(kind: .completed, session: session)

        XCTAssertEqual(deliveries, [
            TelegramNotificationDelivery(userID: "123", chatID: 123, didSend: true),
        ])
    }

    func testNotifyReturnsDeliveryFailureWhenTelegramSendFails() async {
        let session = makeCompletedSession()
        let store = makeStore()
        store.watchSession(userID: "123", chatID: 123, sessionID: session.id)
        let transport = TelegramRequestRecorder(sendMessageResponse: Data(#"{"ok":false,"error_code":403,"description":"Forbidden: bot was blocked by the user"}"#.utf8))
        let service = TelegramControlService(
            token: "test-token",
            allowedUserIDs: ["tg:123"],
            backend: InMemoryAgentControlBackend(),
            apiBaseURL: URL(string: "https://telegram.example")!,
            transport: transport,
            subscriptionStore: store
        )

        let deliveries = await service.notify(kind: .completed, session: session)

        XCTAssertEqual(deliveries, [
            TelegramNotificationDelivery(
                userID: "123",
                chatID: 123,
                didSend: false,
                errorMessage: "Forbidden: bot was blocked by the user"
            ),
        ])
    }

    func testPollingConflictRetriesAndRecovers() async {
        let transport = TelegramPollingTransport(getUpdatesResponses: [
            Data(#"{"ok":false,"error_code":409,"description":"Conflict: terminated by other getUpdates request"}"#.utf8),
            Data(#"{"ok":true,"result":[]}"#.utf8),
        ])
        let service = TelegramControlService(
            token: "test-token",
            allowedUserIDs: ["tg:123"],
            backend: InMemoryAgentControlBackend(),
            apiBaseURL: URL(string: "https://telegram.example")!,
            transport: transport,
            offsetStore: TelegramUpdateOffsetStore(
                defaults: UserDefaults(suiteName: "AgentControlKitTests-\(UUID().uuidString)")!,
                key: "lastUpdateID"
            ),
            subscriptionStore: makeStore()
        )

        service.start()
        let didRetry = await waitUntil(timeout: 2) {
            service.status.isRunning
                && service.status.message.localizedCaseInsensitiveContains("retrying")
        }
        XCTAssertTrue(didRetry)

        let didRecover = await waitUntil(timeout: 3) {
            let getUpdatesCallCount = await transport.getUpdatesCallCount
            return service.status.state == .running && getUpdatesCallCount >= 2
        }
        XCTAssertTrue(didRecover)
        service.stop()
    }

    private func makeCompletedSession() -> AgentSession {
        AgentSession(
            id: "abcdef1234567890",
            provider: .codex,
            cwd: "/tmp/demo",
            displayTitle: "Demo",
            conversation: [
                AgentConversationItem(kind: .assistant, text: "All done"),
            ]
        )
    }

    private func makeStore() -> TelegramSubscriptionStore {
        let defaults = UserDefaults(suiteName: "AgentControlKitTests-\(UUID().uuidString)")!
        return TelegramSubscriptionStore(defaults: defaults, key: "subscriptions")
    }

    private func waitUntil(timeout: TimeInterval, condition: @escaping () async -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if await condition() {
                return true
            }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return false
    }
}

private actor TelegramRequestRecorder: TelegramHTTPTransport {
    private var messages: [SentTelegramMessage] = []
    private let sendMessageResponse: Data

    init(sendMessageResponse: Data = Data(#"{"ok":true,"result":{"message_id":1}}"#.utf8)) {
        self.sendMessageResponse = sendMessageResponse
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if request.url?.lastPathComponent == "sendMessage" {
            let body = request.httpBody ?? Data()
            messages.append(try JSONDecoder().decode(SentTelegramMessage.self, from: body))
        }

        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        return (sendMessageResponse, response)
    }

    func sentMessages() -> [SentTelegramMessage] {
        messages
    }
}

private struct SentTelegramMessage: Decodable, Equatable {
    let chatID: Int64
    let text: String
    let disableNotification: Bool

    private enum CodingKeys: String, CodingKey {
        case chatID = "chat_id"
        case text
        case disableNotification = "disable_notification"
    }
}

private actor TelegramPollingTransport: TelegramHTTPTransport {
    private var getUpdatesResponses: [Data]
    private(set) var getUpdatesCallCount = 0

    init(getUpdatesResponses: [Data]) {
        self.getUpdatesResponses = getUpdatesResponses
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        switch request.url?.lastPathComponent {
        case "getMe":
            data = Data(#"{"ok":true,"result":{"id":1,"is_bot":true,"first_name":"Test Bot","username":"test_bot"}}"#.utf8)
        case "setMyCommands", "deleteWebhook":
            data = Data(#"{"ok":true,"result":true}"#.utf8)
        case "getUpdates":
            getUpdatesCallCount += 1
            if getUpdatesResponses.isEmpty {
                try? await Task.sleep(nanoseconds: 50_000_000)
                data = Data(#"{"ok":true,"result":[]}"#.utf8)
            } else {
                data = getUpdatesResponses.removeFirst()
            }
        default:
            data = Data(#"{"ok":true,"result":{"message_id":1}}"#.utf8)
        }

        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        return (data, response)
    }
}

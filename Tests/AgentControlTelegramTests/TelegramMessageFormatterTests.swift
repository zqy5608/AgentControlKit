import XCTest
@testable import AgentControlCore
@testable import AgentControlTelegram

final class TelegramMessageFormatterTests: XCTestCase {
    func testSessionPrefixesUseTwelveCharacters() {
        let formatter = TelegramMessageFormatter()
        let session = AgentSession(
            id: "abcdef1234567890",
            provider: .codex,
            cwd: "/tmp/demo",
            displayTitle: "Demo"
        )

        let listPrefix = formatter.sessionsList(sessions: [session])
            .split(whereSeparator: \.isWhitespace)
            .first

        XCTAssertEqual(String(listPrefix ?? ""), "abcdef123456")
        XCTAssertTrue(formatter.activeSessionBound(session).contains("(abcdef123456)"))
    }

    func testSessionKeyboardShowsSubscriptionActions() {
        let formatter = TelegramMessageFormatter()
        let session = AgentSession(
            id: "abcdef1234567890",
            provider: .codex,
            cwd: "/tmp/demo",
            displayTitle: "Demo"
        )
        let subscription = TelegramSubscription(
            userID: "123",
            chatID: 99,
            watchedSessionIDs: [session.id],
            watchedProjectIDs: [TelegramSubscriptionStore.projectID(for: session)]
        )

        let keyboard = formatter.sessionSubscriptionKeyboard(session: session, subscription: subscription)

        XCTAssertEqual(keyboard.inlineKeyboard[0][0].callbackData, "ac:us:abcdef1234567890")
        XCTAssertEqual(keyboard.inlineKeyboard[1][0].callbackData, "ac:up:abcdef1234567890")
        XCTAssertEqual(keyboard.inlineKeyboard.count, 2)
    }

    func testCompletedNotificationUsesLatestVisibleAgentMessage() {
        let formatter = TelegramMessageFormatter(language: .simplifiedChinese)
        let session = AgentSession(
            id: "abcdef1234567890",
            provider: .codex,
            cwd: "/tmp/demo",
            displayTitle: "Demo",
            lastMessage: """
            <permissions instructions>
            Filesystem sandboxing defines which files can be read or written.
            Approval policy is currently never.
            </permissions instructions>
            """,
            hasCompletedAssistantReply: true,
            conversation: [
                AgentConversationItem(
                    kind: .assistant,
                    text: """
                    <permissions instructions>
                    Filesystem sandboxing defines which files can be read or written.
                    Approval policy is currently never.
                    </permissions instructions>
                    """
                ),
                AgentConversationItem(kind: .assistant, text: "随机数字是 48291。"),
            ]
        )

        let message = formatter.notification(kind: .completed, session: session)

        XCTAssertEqual(message, "随机数字是 48291。")
    }

    func testChineseSystemMessagesAreLocalized() {
        let formatter = TelegramMessageFormatter(language: .simplifiedChinese)
        let session = AgentSession(
            id: "abcdef1234567890",
            provider: .codex,
            cwd: "/tmp/demo",
            displayTitle: "演示"
        )

        XCTAssertTrue(formatter.activeSessionBound(session).contains("此聊天已绑定"))
        XCTAssertTrue(formatter.continueAccepted(session: session, attachments: []).contains("已发送到"))
    }

    func testFormattedSystemMessagesItalicizeAndEscapeSessionTitle() {
        let formatter = TelegramMessageFormatter(language: .simplifiedChinese)
        let session = AgentSession(
            id: "abcdef1234567890",
            provider: .codex,
            cwd: "/tmp/demo",
            displayTitle: "Demo <One> & Two"
        )

        let message = formatter.activeSessionBoundMessage(session)

        XCTAssertEqual(message.parseMode, .html)
        XCTAssertTrue(message.text.contains("<i>Demo &lt;One&gt; &amp; Two</i>"))
    }
}

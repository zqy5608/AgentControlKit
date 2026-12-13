@testable import AgentControlMacRuntime
import XCTest

final class TelegramNotificationAttemptRegistryTests: XCTestCase {
    func testNoRecipientMarkerThrottlesUntilReset() {
        var registry = TelegramNotificationAttemptRegistry()

        XCTAssertTrue(registry.shouldAttempt("completed:session-1"))

        registry.recordNoRecipients("completed:session-1")
        XCTAssertFalse(registry.shouldAttempt("completed:session-1"))

        registry.resetNoRecipientMarkers()
        XCTAssertTrue(registry.shouldAttempt("completed:session-1"))
    }

    func testDeliveredMarkerSurvivesNoRecipientReset() {
        var registry = TelegramNotificationAttemptRegistry()

        registry.recordDelivered("completed:session-1")
        registry.resetNoRecipientMarkers()

        XCTAssertFalse(registry.shouldAttempt("completed:session-1"))
    }

    func testDeliveredMarkerClearsPriorNoRecipientThrottle() {
        var registry = TelegramNotificationAttemptRegistry()

        registry.recordNoRecipients("completed:session-1")
        registry.recordDelivered("completed:session-1")

        XCTAssertFalse(registry.shouldAttempt("completed:session-1"))
    }
}

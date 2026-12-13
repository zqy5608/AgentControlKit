@testable import AgentControlMacRuntime
import XCTest

final class AppFormattersTests: XCTestCase {
    func testShortIDUsesTwelveCharacters() {
        XCTAssertEqual(AppFormatters.shortID("abcdef1234567890"), "abcdef123456")
    }
}

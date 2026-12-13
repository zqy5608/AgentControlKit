@testable import AgentControlMacRuntime
import XCTest

final class RuntimeLogStoreTests: XCTestCase {
    func testAppendLoadsAndClearsRuntimeLogCache() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlMacRuntimeLogTests-\(UUID().uuidString)", isDirectory: true)
        let cacheURL = rootURL.appendingPathComponent("runtime-log-cache.json", isDirectory: false)
        let store = RuntimeLogStore(cacheURL: cacheURL, maximumEntryCount: 3)

        let first = RuntimeLogEntry(
            level: .info,
            source: "Mac",
            category: "app",
            message: "Started"
        )
        let second = RuntimeLogEntry(
            level: .error,
            source: "Telegram",
            category: "status",
            message: "Failed",
            detail: "Invalid token",
            metadata: ["bot": "agent_control_bot"]
        )

        XCTAssertEqual(try store.append(first), [first])
        XCTAssertEqual(try store.append(second).map(\.id), [second.id, first.id])

        let cached = try store.loadCachedEntries()
        XCTAssertEqual(cached.map(\.id), [second.id, first.id])
        XCTAssertEqual(cached[0].level, .error)
        XCTAssertEqual(cached[0].source, "Telegram")
        XCTAssertEqual(cached[0].detail, "Invalid token")
        XCTAssertEqual(cached[0].metadata["bot"], "agent_control_bot")

        XCTAssertEqual(try store.clearCache(), [])
        XCTAssertEqual(try store.loadCachedEntries(), [])
    }

    func testRuntimeLogCacheIsCapped() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentControlMacRuntimeLogTests-\(UUID().uuidString)", isDirectory: true)
        let cacheURL = rootURL.appendingPathComponent("runtime-log-cache.json", isDirectory: false)
        let store = RuntimeLogStore(cacheURL: cacheURL, maximumEntryCount: 2)

        let entries = (0..<3).map { index in
            RuntimeLogEntry(
                id: "\(index)",
                level: .debug,
                source: "iPhone",
                category: "test",
                message: "Entry \(index)"
            )
        }

        _ = try store.append(entries[0])
        _ = try store.append(entries[1])
        let cached = try store.append(entries[2])

        XCTAssertEqual(cached.map(\.id), ["2", "1"])
    }
}

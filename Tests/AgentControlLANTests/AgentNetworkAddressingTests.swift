import Foundation
@testable import AgentControlLAN
import XCTest

final class AgentNetworkAddressingTests: XCTestCase {
    func testBonjourTXTRecordRoundTripsCanonicalBaseURL() {
        let record = AgentBonjourTXTRecord.make(baseURL: "http://192.168.1.44:41731")

        let url = AgentBonjourTXTRecord.baseURL(from: record)

        XCTAssertEqual(url?.absoluteString, "http://192.168.1.44:41731")
    }

    func testBonjourTXTRecordNormalizesAwayPathAndQuery() {
        let record = AgentBonjourTXTRecord.make(baseURL: "http://192.168.1.44:41731/v1/pair?code=123456")

        let url = AgentBonjourTXTRecord.baseURL(from: record)

        XCTAssertEqual(url?.absoluteString, "http://192.168.1.44:41731")
    }

    func testPrioritizedHostsPreferUsableLANIPv4() {
        let hosts = AgentNetworkAddressing.prioritizedHosts([
            "fe80::abcd%en0",
            "127.0.0.1",
            "100.64.0.2",
            "192.168.1.44",
            "::1",
        ])

        XCTAssertEqual(hosts.first, "192.168.1.44")
        XCTAssertFalse(hosts.contains("127.0.0.1"))
        XCTAssertFalse(hosts.contains("fe80::abcd%en0"))
    }

    func testBaseURLStringEscapesIPv6ScopeForURLHost() {
        let urlString = AgentNetworkAddressing.baseURLString(host: "2001:db8::1", port: 41731)

        XCTAssertEqual(urlString, "http://[2001:db8::1]:41731")
    }
}

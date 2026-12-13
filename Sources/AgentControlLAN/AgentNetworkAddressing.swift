import Foundation

#if canImport(Darwin)
import Darwin
#endif

enum AgentNetworkAddressing {
    static func baseURLString(host: String, port: UInt16, scheme: String = "http") -> String {
        "\(scheme)://\(urlHost(host)):\(port)"
    }

    static func normalizedBaseURL(from string: String) -> URL? {
        guard let url = URL(string: string) else { return nil }
        return normalizedBaseURL(url)
    }

    static func normalizedBaseURL(_ url: URL) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        components.scheme = scheme
        components.path = ""
        components.query = nil
        components.fragment = nil
        return components.url
    }

    static func preferredHost(fallbacks: [String]) -> String {
        let candidates = localHostCandidates() + fallbacks
        return prioritizedHosts(candidates).first ?? "localhost"
    }

    static func localHostCandidates() -> [String] {
        #if canImport(Darwin)
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let firstInterface = interfaces else {
            return []
        }
        defer { freeifaddrs(interfaces) }

        var candidates: [HostCandidate] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = firstInterface
        while let interface = cursor {
            defer { cursor = interface.pointee.ifa_next }

            let flags = Int32(interface.pointee.ifa_flags)
            guard flags & IFF_UP != 0,
                  flags & IFF_LOOPBACK == 0,
                  let address = interface.pointee.ifa_addr else {
                continue
            }

            guard address.pointee.sa_family == sa_family_t(AF_INET)
                || address.pointee.sa_family == sa_family_t(AF_INET6) else {
                continue
            }

            guard let host = numericHost(from: address, length: socklen_t(address.pointee.sa_len)) else {
                continue
            }

            let interfaceName = String(cString: interface.pointee.ifa_name)
            guard let candidate = HostCandidate(host: host, interfaceName: interfaceName) else {
                continue
            }
            candidates.append(candidate)
        }
        return uniqueHosts(candidates.sorted().map(\.host))
        #else
        return []
        #endif
    }

    static func socketHosts(from addresses: [Data]) -> [String] {
        let candidates = addresses.compactMap { data -> HostCandidate? in
            data.withUnsafeBytes { buffer -> HostCandidate? in
                guard let baseAddress = buffer.baseAddress else { return nil }
                let sockaddrPointer = baseAddress.assumingMemoryBound(to: sockaddr.self)
                guard sockaddrPointer.pointee.sa_family == sa_family_t(AF_INET)
                    || sockaddrPointer.pointee.sa_family == sa_family_t(AF_INET6) else {
                    return nil
                }

                guard let host = numericHost(from: sockaddrPointer, length: socklen_t(data.count)) else {
                    return nil
                }
                return HostCandidate(host: host, interfaceName: nil)
            }
        }

        return uniqueHosts(candidates.sorted().map(\.host))
    }

    static func prioritizedHosts(_ hosts: [String]) -> [String] {
        uniqueHosts(hosts.compactMap { HostCandidate(host: $0, interfaceName: nil) }.sorted().map(\.host))
    }

    static func urlHost(_ host: String) -> String {
        if host.contains(":") {
            let escapedHost = host.replacingOccurrences(of: "%", with: "%25")
            return "[\(escapedHost)]"
        }
        return host
    }

    private static func uniqueHosts(_ hosts: [String]) -> [String] {
        var seen = Set<String>()
        return hosts.filter { host in
            seen.insert(host).inserted
        }
    }

    private static func numericHost(from address: UnsafePointer<sockaddr>, length: socklen_t) -> String? {
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let result = getnameinfo(
            address,
            length,
            &host,
            socklen_t(host.count),
            nil,
            0,
            NI_NUMERICHOST
        )
        guard result == 0 else { return nil }
        return String(cString: host)
    }

    private struct HostCandidate: Comparable {
        let host: String
        let score: Int

        init?(host rawHost: String, interfaceName: String?) {
            let host = rawHost.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !host.isEmpty,
                  !host.contains(" "),
                  !Self.isLoopback(host),
                  !Self.isLinkLocal(host) else {
                return nil
            }
            self.host = host
            self.score = Self.scopeScore(host) + Self.interfaceScore(interfaceName)
        }

        static func < (lhs: HostCandidate, rhs: HostCandidate) -> Bool {
            if lhs.score == rhs.score {
                return lhs.host.localizedStandardCompare(rhs.host) == .orderedAscending
            }
            return lhs.score < rhs.score
        }

        static func == (lhs: HostCandidate, rhs: HostCandidate) -> Bool {
            lhs.host == rhs.host && lhs.score == rhs.score
        }

        private static func isLoopback(_ host: String) -> Bool {
            host == "localhost" || host == "::1" || host.hasPrefix("127.")
        }

        private static func isLinkLocal(_ host: String) -> Bool {
            host.hasPrefix("169.254.") || host.lowercased().hasPrefix("fe80:")
        }

        private static func scopeScore(_ host: String) -> Int {
            if isRFC1918IPv4(host) { return 0 }
            if isCarrierGradeNATIPv4(host) { return 10 }
            if host.contains(":") { return 40 }
            return 20
        }

        private static func interfaceScore(_ interfaceName: String?) -> Int {
            guard let interfaceName else { return 0 }
            if interfaceName.hasPrefix("en") || interfaceName.hasPrefix("eth") { return 0 }
            if interfaceName.hasPrefix("utun") { return 12 }
            if interfaceName.hasPrefix("awdl") || interfaceName.hasPrefix("llw") { return 30 }
            return 8
        }

        private static func isRFC1918IPv4(_ host: String) -> Bool {
            let parts = host.split(separator: ".").compactMap { Int($0) }
            guard parts.count == 4 else { return false }
            if parts[0] == 10 { return true }
            if parts[0] == 192 && parts[1] == 168 { return true }
            return parts[0] == 172 && (16...31).contains(parts[1])
        }

        private static func isCarrierGradeNATIPv4(_ host: String) -> Bool {
            let parts = host.split(separator: ".").compactMap { Int($0) }
            guard parts.count == 4 else { return false }
            return parts[0] == 100 && (64...127).contains(parts[1])
        }
    }
}

enum AgentBonjourTXTRecord {
    private static let baseURLKey = "baseURL"
    private static let apiVersionKey = "api"

    static func make(baseURL: String) -> Data {
        NetService.data(fromTXTRecord: [
            baseURLKey: Data(baseURL.utf8),
            apiVersionKey: Data("1".utf8),
        ])
    }

    static func baseURL(from data: Data?) -> URL? {
        guard let data, !data.isEmpty else { return nil }
        let values = NetService.dictionary(fromTXTRecord: data)
        guard let baseURLData = values[baseURLKey],
              let baseURLString = String(data: baseURLData, encoding: .utf8) else {
            return nil
        }
        return AgentNetworkAddressing.normalizedBaseURL(from: baseURLString)
    }
}

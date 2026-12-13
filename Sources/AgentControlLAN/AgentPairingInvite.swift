import AgentControlCore
import Foundation

public struct AgentPairingInvite: Equatable, Sendable {
    public static let scheme = "agentcontrol"
    public static let host = "pair"

    public let serverName: String
    public let baseURL: URL
    public let pairingCode: String
    public let transport: AgentBridgeTransport

    public init(
        serverName: String,
        baseURL: URL,
        pairingCode: String,
        transport: AgentBridgeTransport = .localNetwork
    ) {
        self.serverName = serverName
        self.baseURL = baseURL
        self.pairingCode = pairingCode
        self.transport = transport
    }

    public init?(string: String) {
        guard let url = URL(string: string) else { return nil }
        self.init(url: url)
    }

    public init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme,
              url.host?.lowercased() == Self.host,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }

        func queryValue(_ name: String) -> String? {
            components.queryItems?.first { $0.name == name }?.value?
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard let baseURLText = queryValue("baseURL"),
              let baseURL = AgentNetworkAddressing.normalizedBaseURL(from: baseURLText),
              let code = queryValue("code"),
              !code.isEmpty else {
            return nil
        }

        let name = queryValue("name")
        self.serverName = name?.isEmpty == false ? name! : (baseURL.host ?? "Mac")
        self.baseURL = baseURL
        self.pairingCode = code
        self.transport = queryValue("transport")
            .flatMap(AgentBridgeTransport.init(rawValue:))
            ?? .localNetwork
    }

    public var url: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        components.host = Self.host
        components.queryItems = [
            URLQueryItem(name: "v", value: "1"),
            URLQueryItem(name: "name", value: serverName),
            URLQueryItem(name: "baseURL", value: baseURL.absoluteString),
            URLQueryItem(name: "code", value: pairingCode),
            URLQueryItem(name: "transport", value: transport.rawValue)
        ]
        return components.url!
    }
}

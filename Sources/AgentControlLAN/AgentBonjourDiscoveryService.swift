import Combine
import Foundation

@MainActor
public final class AgentBonjourDiscoveryService: NSObject, ObservableObject {
    @Published public private(set) var endpoints: [AgentEndpoint] = []
    @Published public private(set) var isSearching = false
    @Published public private(set) var message: String?

    private let browser = NetServiceBrowser()
    private var services: [NetService] = []
    private let serviceType: String

    public init(serviceType: String = "\(AgentLocalNetworkGateway.bonjourType).") {
        self.serviceType = serviceType
        super.init()
        browser.includesPeerToPeer = true
        browser.delegate = self
    }

    public func start() {
        guard !isSearching else { return }
        message = nil
        isSearching = true
        browser.searchForServices(ofType: serviceType, inDomain: "local.")
    }

    public func restart() {
        stop()
        start()
    }

    public func stop() {
        browser.stop()
        services.forEach { $0.stopMonitoring() }
        services.removeAll()
        endpoints.removeAll()
        isSearching = false
    }

    private func upsert(service: NetService) {
        guard let url = resolvedBaseURL(for: service) else {
            return
        }

        let host = url.host ?? service.hostName ?? service.name
        let endpoint = AgentEndpoint(
            id: "\(service.name)-\(url.absoluteString)",
            name: service.name.isEmpty ? host : service.name,
            baseURL: url
        )

        endpoints.removeAll { $0.id == endpoint.id }
        endpoints.append(endpoint)
        endpoints.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func resolvedBaseURL(for service: NetService) -> URL? {
        if let advertisedBaseURL = AgentBonjourTXTRecord.baseURL(from: service.txtRecordData()) {
            return advertisedBaseURL
        }

        guard service.port > 0,
              let host = resolvedHost(for: service) else {
            return nil
        }
        return AgentNetworkAddressing.normalizedBaseURL(
            from: AgentNetworkAddressing.baseURLString(host: host, port: UInt16(service.port))
        )
    }

    private func resolvedHost(for service: NetService) -> String? {
        if let addressHost = AgentNetworkAddressing.socketHosts(from: service.addresses ?? []).first {
            return addressHost
        }

        let hostName = service.hostName?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingSuffix(".")
        if let hostName, !hostName.isEmpty {
            return hostName
        }
        return nil
    }
}

extension AgentBonjourDiscoveryService: @preconcurrency NetServiceBrowserDelegate, @preconcurrency NetServiceDelegate {
    public func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        services.append(service)
        service.delegate = self
        service.includesPeerToPeer = true
        service.startMonitoring()
        service.resolve(withTimeout: 5)
    }

    public func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        service.stopMonitoring()
        services.removeAll { $0 === service }
        endpoints.removeAll { endpoint in
            endpoint.name == service.name
        }
    }

    public func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        isSearching = false
        message = "Unable to browse the local network. Check Local Network permission."
    }

    public func netServiceDidResolveAddress(_ sender: NetService) {
        upsert(service: sender)
    }

    public func netService(_ sender: NetService, didUpdateTXTRecord data: Data) {
        upsert(service: sender)
    }

    public func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        message = "Found an agent gateway, but could not resolve its address."
    }
}

private extension String {
    func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) ? String(dropLast(suffix.count)) : self
    }
}

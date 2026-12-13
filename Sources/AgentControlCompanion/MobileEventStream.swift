#if os(iOS)
import AgentControlLAN
import Foundation

final class MobileEventStream {
    private let stream: AgentEventStream

    init(connection: CompanionConnection, session: URLSession = .shared) {
        self.stream = AgentEventStream(connection: connection, session: session)
    }

    func start(
        onEvent: @escaping @MainActor (CompanionGatewayEvent) -> Void,
        onDisconnect: @escaping @MainActor (String?) -> Void
    ) {
        stream.start(
            onEvent: { event in
                Task { @MainActor in
                    onEvent(event)
                }
            },
            onDisconnectWithReason: { reason in
                Task { @MainActor in
                    onDisconnect(reason)
                }
            }
        )
    }

    func cancel() {
        stream.cancel()
    }
}
#endif

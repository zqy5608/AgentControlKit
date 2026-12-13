import AgentControlCore
import Foundation

public final class AgentEventStream: @unchecked Sendable {
    private let connection: AgentConnection
    private let session: URLSession
    private let decoder: JSONDecoder
    private let heartbeatInterval: TimeInterval
    private var webSocketTask: URLSessionWebSocketTask?
    private var heartbeatTask: Task<Void, Never>?

    public init(
        connection: AgentConnection,
        session: URLSession = .shared,
        heartbeatInterval: TimeInterval = 20
    ) {
        self.connection = connection
        self.session = session
        self.heartbeatInterval = heartbeatInterval
        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .iso8601
    }

    public func start(
        onEvent: @escaping @Sendable (AgentGatewayEvent) -> Void,
        onDisconnect: @escaping @Sendable () -> Void
    ) {
        start(
            onEvent: onEvent,
            onDisconnectWithReason: { _ in onDisconnect() }
        )
    }

    public func start(
        onEvent: @escaping @Sendable (AgentGatewayEvent) -> Void,
        onDisconnectWithReason: @escaping @Sendable (String?) -> Void
    ) {
        cancel()

        var request = URLRequest(url: connection.baseURL.appending(path: "v1/events"))
        request.setValue("Bearer \(connection.token)", forHTTPHeaderField: "Authorization")

        let task = session.webSocketTask(with: request)
        webSocketTask = task
        task.resume()
        startHeartbeat(for: task, onDisconnect: onDisconnectWithReason)
        receive(from: task, onEvent: onEvent, onDisconnect: onDisconnectWithReason)
    }

    public func cancel() {
        heartbeatTask?.cancel()
        heartbeatTask = nil
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
    }

    private func receive(
        from task: URLSessionWebSocketTask,
        onEvent: @escaping @Sendable (AgentGatewayEvent) -> Void,
        onDisconnect: @escaping @Sendable (String?) -> Void
    ) {
        task.receive { [weak self] result in
            guard let self, self.webSocketTask === task else { return }

            switch result {
            case .success(let message):
                if let event = self.decodeEvent(message) {
                    onEvent(event)
                }
                self.receive(from: task, onEvent: onEvent, onDisconnect: onDisconnect)
            case .failure(let error):
                self.finish(task, disconnectReason: error.localizedDescription, onDisconnect: onDisconnect)
            }
        }
    }

    private func startHeartbeat(
        for task: URLSessionWebSocketTask,
        onDisconnect: @escaping @Sendable (String?) -> Void
    ) {
        guard heartbeatInterval > 0 else { return }
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self, weak task] in
            while !Task.isCancelled {
                guard let self else { return }
                let delay = UInt64(self.heartbeatInterval * 1_000_000_000)
                try? await Task.sleep(nanoseconds: delay)
                guard !Task.isCancelled, let task else { return }
                guard self.webSocketTask === task else { return }

                let pingError = await self.ping(task)
                if let pingError {
                    self.finish(task, disconnectReason: pingError, onDisconnect: onDisconnect)
                    return
                }
            }
        }
    }

    private func ping(_ task: URLSessionWebSocketTask) async -> String? {
        await withCheckedContinuation { continuation in
            task.sendPing { error in
                continuation.resume(returning: error?.localizedDescription)
            }
        }
    }

    private func finish(
        _ task: URLSessionWebSocketTask,
        disconnectReason: String?,
        onDisconnect: @escaping @Sendable (String?) -> Void
    ) {
        guard webSocketTask === task else { return }
        heartbeatTask?.cancel()
        heartbeatTask = nil
        webSocketTask = nil
        onDisconnect(disconnectReason)
    }

    private func decodeEvent(_ message: URLSessionWebSocketTask.Message) -> AgentGatewayEvent? {
        switch message {
        case .data(let data):
            return try? decoder.decode(AgentGatewayEvent.self, from: data)
        case .string(let text):
            return try? decoder.decode(AgentGatewayEvent.self, from: Data(text.utf8))
        @unknown default:
            return nil
        }
    }
}

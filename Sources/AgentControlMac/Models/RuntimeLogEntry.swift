import AgentControlCore
import Foundation

struct RuntimeLogEntry: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let timestamp: Date
    let level: RuntimeLogLevel
    let source: String
    let category: String
    let message: String
    let detail: String
    let metadata: [String: String]

    init(
        id: String = UUID().uuidString,
        timestamp: Date = Date(),
        level: RuntimeLogLevel,
        source: String,
        category: String,
        message: String,
        detail: String = "",
        metadata: [String: String] = [:]
    ) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.source = source
        self.category = category
        self.message = message
        self.detail = detail
        self.metadata = metadata
    }
}

enum RuntimeLogLevel: String, Codable, CaseIterable, Identifiable, Sendable {
    case debug
    case info
    case success
    case warning
    case error

    var id: String { rawValue }

    init(_ clientLevel: AgentClientLogLevel) {
        switch clientLevel {
        case .debug:
            self = .debug
        case .info:
            self = .info
        case .success:
            self = .success
        case .warning:
            self = .warning
        case .error:
            self = .error
        }
    }

    var displayName: String {
        AppText(language: .simplifiedChinese).runtimeLogLevelName(self)
    }

    func displayName(language: AppLanguage) -> String {
        AppText(language: language).runtimeLogLevelName(self)
    }

    var tone: AppStatusTone {
        switch self {
        case .debug, .info:
            return .inactive
        case .success:
            return .running
        case .warning:
            return .warning
        case .error:
            return .error
        }
    }
}

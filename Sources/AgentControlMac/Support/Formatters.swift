import AgentControlCore
import AgentControlLAN
import AgentControlTelegram
import Foundation

enum AppStatusTone: Equatable {
    case running
    case inactive
    case warning
    case error
}

enum AppFormatters {
    static let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter
    }()

    static let dateTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .medium
        return formatter
    }()

    static func shortID(_ id: String) -> String {
        String(id.prefix(12))
    }

    static func phaseText(_ phase: AgentSessionPhase) -> String {
        switch phase {
        case .idle:
            return "空闲"
        case .processing:
            return "运行中"
        case .waitingForInput:
            return "等待输入"
        case .waitingForApproval:
            return "等待确认"
        case .compacting:
            return "压缩上下文"
        case .ended:
            return "已结束"
        }
    }

    static func sessionTone(_ session: AgentSession) -> AppStatusTone {
        if session.failureMarker != nil || session.failureMessage != nil {
            return .error
        }

        switch session.phase {
        case .processing, .compacting:
            return .running
        case .waitingForInput, .waitingForApproval:
            return .warning
        case .idle, .ended:
            return .inactive
        }
    }

    static func gatewayStatusText(_ status: AgentLocalNetworkGatewayStatus) -> String {
        if status.isRunning { return "运行中" }
        return status.message == "Stopped" ? "未启动" : "错误"
    }

    static func gatewayTone(_ status: AgentLocalNetworkGatewayStatus) -> AppStatusTone {
        if status.isRunning { return .running }
        return status.message == "Stopped" ? .inactive : .error
    }

    static func telegramStatusText(_ status: TelegramControlStatus) -> String {
        switch status.state {
        case .running:
            return "运行中"
        case .stopped:
            return "未启动"
        case .starting:
            return "连接中"
        case .failed:
            return status.message.localizedCaseInsensitiveContains("retrying") ? "重试中" : "错误"
        }
    }

    static func telegramTone(_ status: TelegramControlStatus) -> AppStatusTone {
        switch status.state {
        case .running:
            return .running
        case .stopped:
            return .inactive
        case .starting:
            return .warning
        case .failed:
            return status.message.localizedCaseInsensitiveContains("retrying") ? .warning : .error
        }
    }
}

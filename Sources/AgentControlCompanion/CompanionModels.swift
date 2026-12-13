#if os(iOS)
import AgentControlCore
import AgentControlLAN
import Foundation

typealias CompanionConnection = AgentConnection
typealias CompanionEndpoint = AgentEndpoint
typealias CompanionWorkspace = AgentWorkspace
typealias CompanionSession = AgentSession
typealias CompanionConversationItem = AgentConversationItem
typealias CompanionSessionPhase = AgentSessionPhase
typealias CompanionPermission = AgentPermission
typealias CompanionIntervention = AgentIntervention
typealias CompanionInterventionQuestion = AgentInterventionQuestion
typealias CompanionInterventionOption = AgentInterventionOption
typealias CompanionGatewayEvent = AgentGatewayEvent
typealias CompanionConversationResponse = AgentConversationResponse
typealias MobileGatewayClientError = AgentLocalNetworkClientError

enum CompanionConnectionState: Equatable {
    case disconnected
    case connecting
    case connected
    case reconnecting
    case offline

    var title: String {
        switch self {
        case .disconnected:
            return "未连接"
        case .connecting:
            return "正在连接"
        case .connected:
            return "连接良好"
        case .reconnecting:
            return "正在重连"
        case .offline:
            return "连接中断"
        }
    }

    var detail: String {
        switch self {
        case .disconnected:
            return "选择 Mac 并完成配对"
        case .connecting:
            return "正在读取 Mac 上的会话状态"
        case .connected:
            return "实时状态同步已开启"
        case .reconnecting:
            return "会自动恢复会话和实时更新"
        case .offline:
            return "无法连接到 Mac，请检查 Agent Control 是否运行"
        }
    }

    var systemImage: String {
        switch self {
        case .disconnected:
            return "wifi.slash"
        case .connecting:
            return "antenna.radiowaves.left.and.right"
        case .connected:
            return "checkmark.circle.fill"
        case .reconnecting:
            return "arrow.triangle.2.circlepath"
        case .offline:
            return "exclamationmark.triangle.fill"
        }
    }
}

extension AgentSessionPhase {
    var value: String { rawValue }
}

extension AgentPermission {
    var toolUseId: String { toolUseID }
}

extension AgentBridgeDescriptor {
    var companionSummary: String {
        let transportText: String
        switch transport {
        case .localNetwork:
            transportText = "本地网络"
        case .relay:
            transportText = "自托管 Relay"
        }

        let trustText: String
        switch securityMode {
        case .pairingCodeBearerToken:
            trustText = "一次配对后可信重连"
        case .secureEnvelopeV1:
            trustText = "安全信封"
        }

        return "\(transportText) · \(trustText)"
    }

    var companionCapabilityTitles: [String] {
        capabilities.map { capability in
            switch capability {
            case .codexAppServer:
                return "Codex Runtime"
            case .sessionStreaming:
                return "实时流"
            case .trustedReconnect:
                return "可信重连"
            case .gitWorkspaceActions:
                return "Git 操作"
            case .localNotifications:
                return "本机通知"
            case .telegramSubscriptions:
                return "Telegram"
            }
        }
    }
}
#endif

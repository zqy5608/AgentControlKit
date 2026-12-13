#if os(iOS)
import SwiftUI

struct SessionChatHeader: View {
    let session: CompanionSession

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label(session.phase.description, systemImage: statusIcon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(session.needsAttention ? .orange : .secondary)

                Spacer()

                Text(session.lastActivity, style: .time)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(session.cwd)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.middle)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var statusIcon: String {
        session.phase.isActive ? "dot.radiowaves.left.and.right" : "circle.fill"
    }
}

struct LoadEarlierConversationRow: View {
    let isLoading: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView()
                } else {
                    Image(systemName: "arrow.up.circle")
                }
                Text(isLoading ? "加载中" : "更早记录")
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .disabled(isLoading)
    }
}

struct SessionChatEmptyState: View {
    let fallbackText: String?
    let reload: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            CompanionUnavailableView("暂无缓存的对话", systemImage: "text.bubble")

            if let fallbackText, !fallbackText.isEmpty {
                Text(fallbackText)
                    .font(.body)
                    .textSelection(.enabled)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            Button(action: reload) {
                Label("重新加载", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }
}

struct SessionChatBubble: View {
    let item: CompanionConversationItem

    @State private var isThinkingExpanded = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if isUser {
                Spacer(minLength: 24)
            }

            VStack(alignment: isUser ? .trailing : .leading, spacing: 5) {
                if isThinking {
                    thinkingHeader
                } else if !isUser {
                    Text(title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                if !isThinking || isThinkingExpanded {
                    Text(item.text)
                        .font(textFont)
                        .foregroundStyle(foreground)
                        .textSelection(.enabled)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                Text(item.timestamp, style: .time)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 4)
            }
            .frame(maxWidth: bubbleWidth, alignment: isUser ? .trailing : .leading)

            if !isUser {
                Spacer(minLength: 24)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var isUser: Bool {
        item.kind == .user
    }

    private var isThinking: Bool {
        item.kind == .thinking
    }

    private var thinkingHeader: some View {
        Button {
            withAnimation(.snappy(duration: 0.18)) {
                isThinkingExpanded.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isThinkingExpanded ? "chevron.down" : "chevron.right")
                    .font(.caption2.weight(.bold))

                Text(title)
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(.tertiarySystemGroupedBackground), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isThinkingExpanded ? "折叠思考" : "展开思考")
    }

    private var bubbleWidth: CGFloat {
        item.kind == .tool || item.kind == .thinking ? .infinity : 280
    }

    private var title: String {
        switch item.kind {
        case .assistant:
            return "Codex"
        case .thinking:
            return "思考"
        case .tool:
            if let status = item.toolStatus {
                return "\(item.toolName ?? "工具") · \(status.rawValue)"
            }
            return item.toolName ?? "工具"
        case .interrupted:
            return "已中断"
        case .user:
            return "你"
        }
    }

    private var textFont: Font {
        item.kind == .tool ? .footnote.monospaced() : .body
    }

    private var foreground: Color {
        isUser ? .white : .primary
    }

    private var background: Color {
        switch item.kind {
        case .user:
            return .accentColor
        case .tool, .thinking:
            return Color(.tertiarySystemGroupedBackground)
        case .assistant, .interrupted:
            return Color(.secondarySystemGroupedBackground)
        }
    }
}

struct SessionChatInterventionCard: View {
    let session: CompanionSession
    let isWorking: Bool
    let onApprove: (Bool) -> Void
    let onDeny: () -> Void
    let onAnswer: ([String: [String]]) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("需要处理", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)

            SessionInterventionView(
                session: session,
                isWorking: isWorking,
                onApprove: onApprove,
                onDeny: onDeny,
                onAnswer: onAnswer
            )
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct SessionChatErrorBanner: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote)
            .foregroundStyle(.orange)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct SessionQuickCommandStrip: View {
    let onSelect: (String) -> Void

    private let commands = [
        QuickCommand(title: "状态", systemImage: "waveform.path.ecg", text: "/status"),
        QuickCommand(title: "Review", systemImage: "magnifyingglass", text: "/review"),
        QuickCommand(title: "测试", systemImage: "checkmark.seal", text: "运行相关测试并修复失败。"),
        QuickCommand(title: "压缩", systemImage: "rectangle.compress.vertical", text: "/compact")
    ]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(commands) { command in
                    CompanionActionChip(title: command.title, systemImage: command.systemImage) {
                        onSelect(command.text)
                    }
                }
            }
            .padding(.horizontal, 14)
        }
        .padding(.vertical, 8)
        .background(.regularMaterial)
    }
}

struct SessionChatComposer: View {
    @Binding var text: String
    let isSending: Bool
    let sendHint: String?
    let onSend: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 10) {
                TextField("发送消息", text: $text, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...6)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                Button(action: onSend) {
                    Image(systemName: isSending ? "hourglass" : "arrow.up.circle.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                }
                .buttonStyle(.plain)
                .disabled(isSending)
            }

            if let sendHint {
                Text(sendHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.regularMaterial)
    }
}

private struct QuickCommand: Identifiable {
    let title: String
    let systemImage: String
    let text: String

    var id: String { text }
}
#endif

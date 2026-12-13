#if os(iOS)
import SwiftUI

struct CompanionScreen<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                content
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 18)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }
}

struct CompanionCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct CompanionSectionTitle: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.headline)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CompanionStatusBadge: View {
    let title: String
    let systemImage: String
    let tone: Tone

    enum Tone {
        case neutral
        case active
        case warning
        case offline

        var tint: Color {
            switch self {
            case .neutral:
                return .secondary
            case .active:
                return .green
            case .warning:
                return .orange
            case .offline:
                return .red
            }
        }
    }

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tone.tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(tone.tint.opacity(0.12), in: Capsule())
    }
}

struct CompanionMetricTile: View {
    let title: String
    let value: String
    let systemImage: String
    var tone: CompanionStatusBadge.Tone = .neutral

    var body: some View {
        CompanionCard {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: systemImage)
                    .font(.headline)
                    .foregroundStyle(tone.tint)

                Text(value)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)

                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct CompanionActionChip: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(.tertiarySystemGroupedBackground), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

extension CompanionConnectionState {
    var badgeTone: CompanionStatusBadge.Tone {
        switch self {
        case .connected:
            return .active
        case .connecting, .reconnecting:
            return .warning
        case .offline:
            return .offline
        case .disconnected:
            return .neutral
        }
    }
}
#endif

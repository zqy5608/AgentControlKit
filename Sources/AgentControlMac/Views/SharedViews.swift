import SwiftUI

struct HeaderView<Trailing: View>: View {
    let title: String
    let subtitle: String
    private let icon: AnyView
    let trailing: Trailing

    init(
        title: String,
        subtitle: String,
        systemImage: String,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.icon = AnyView(
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: 34, height: 34)
        )
        self.trailing = trailing()
    }

    init<Icon: View>(
        title: String,
        subtitle: String,
        @ViewBuilder icon: () -> Icon,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.icon = AnyView(icon())
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            icon
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.largeTitle.weight(.semibold))
                    .lineLimit(1)
                Text(subtitle)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            trailing
        }
    }
}

struct LocalBridgeIcon: View {
    enum Size {
        case header
        case sidebar
        case inline
        case menuBar
    }

    let size: Size
    let isRunning: Bool
    let isSelected: Bool
    let isProminent: Bool

    init(size: Size, isRunning: Bool, isSelected: Bool = false, isProminent: Bool = false) {
        self.size = size
        self.isRunning = isRunning
        self.isSelected = isSelected
        self.isProminent = isProminent
    }

    var body: some View {
        let iconMetrics = metrics
        let canvas = iconMetrics.canvas
        let activeColor = isRunning ? Color.green : Color.accentColor
        let baseColor = isProminent ? Color.white : (isSelected ? Color.accentColor : activeColor)

        ZStack {
            RoundedRectangle(cornerRadius: iconMetrics.cornerRadius, style: .continuous)
                .fill(baseColor.opacity(backgroundOpacity))
                .overlay {
                    RoundedRectangle(cornerRadius: iconMetrics.cornerRadius, style: .continuous)
                        .stroke(baseColor.opacity(isRunning || isSelected ? 0.28 : 0.18), lineWidth: 1)
                }

            Image(systemName: "desktopcomputer")
                .font(.system(size: iconMetrics.desktopFontSize, weight: .semibold))
                .foregroundStyle(primarySymbolColor)
                .offset(x: -canvas * 0.15, y: -canvas * 0.11)

            Image(systemName: "arrow.left.arrow.right")
                .font(.system(size: iconMetrics.arrowFontSize, weight: .bold))
                .foregroundStyle(baseColor)
                .offset(y: canvas * 0.06)

            Image(systemName: "iphone")
                .font(.system(size: iconMetrics.phoneFontSize, weight: .semibold))
                .foregroundStyle(primarySymbolColor)
                .offset(x: canvas * 0.20, y: canvas * 0.11)

            Circle()
                .fill(isRunning ? Color.green : Color.secondary)
                .frame(width: iconMetrics.badgeSize, height: iconMetrics.badgeSize)
                .overlay {
                    Image(systemName: isRunning ? "checkmark" : "lock.fill")
                        .font(.system(size: iconMetrics.badgeSize * 0.52, weight: .bold))
                        .foregroundStyle(.white)
                }
                .offset(x: canvas * 0.29, y: -canvas * 0.29)
        }
        .frame(width: canvas, height: canvas)
        .accessibilityHidden(true)
    }

    private var backgroundOpacity: Double {
        if isProminent {
            return 0.16
        }
        if isSelected {
            return 0.18
        }
        return isRunning ? 0.14 : 0.10
    }

    private var primarySymbolColor: Color {
        if isProminent {
            return .white
        }
        if isSelected {
            return .accentColor
        }
        return isRunning ? .primary : .secondary
    }

    private var metrics: Metrics {
        switch size {
        case .header:
            return Metrics(canvas: 38, desktopFontSize: 18, phoneFontSize: 17, arrowFontSize: 9, badgeSize: 12, cornerRadius: 8)
        case .sidebar:
            return Metrics(canvas: 24, desktopFontSize: 12, phoneFontSize: 11, arrowFontSize: 6, badgeSize: 8, cornerRadius: 6)
        case .inline:
            return Metrics(canvas: 18, desktopFontSize: 9, phoneFontSize: 8, arrowFontSize: 5, badgeSize: 6, cornerRadius: 4)
        case .menuBar:
            return Metrics(canvas: 16, desktopFontSize: 8, phoneFontSize: 7, arrowFontSize: 4, badgeSize: 5, cornerRadius: 4)
        }
    }

    private struct Metrics {
        let canvas: CGFloat
        let desktopFontSize: CGFloat
        let phoneFontSize: CGFloat
        let arrowFontSize: CGFloat
        let badgeSize: CGFloat
        let cornerRadius: CGFloat
    }
}

struct MetricTile: View {
    let title: String
    let value: String
    let systemImage: String

    var body: some View {
        GroupBox {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: systemImage)
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 4) {
                    Text(value)
                        .font(.title.weight(.semibold))
                        .lineLimit(1)
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(4)
        }
    }
}

struct StatusPill: View {
    let text: String
    let tone: AppStatusTone

    var body: some View {
        Label(text, systemImage: tone.systemImage)
            .font(.caption.weight(.medium))
            .foregroundStyle(tone.color)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(.thinMaterial, in: Capsule())
    }
}

extension AppStatusTone {
    var color: Color {
        switch self {
        case .running:
            return .green
        case .inactive:
            return .secondary
        case .warning:
            return .yellow
        case .error:
            return .red
        }
    }

    var systemImage: String {
        switch self {
        case .running:
            return "checkmark.circle.fill"
        case .inactive:
            return "circle.fill"
        case .warning:
            return "exclamationmark.triangle.fill"
        case .error:
            return "xmark.octagon.fill"
        }
    }
}

struct CodexModelPicker: View {
    @ObservedObject var model: AgentControlAppModel

    var body: some View {
        Picker(model.text.t("模型", "Model"), selection: $model.codexModel) {
            ForEach(model.codexModelOptions) { option in
                Text(option.displayName).tag(option.id)
            }
        }
    }
}

struct CodexReasoningEffortPicker: View {
    @ObservedObject var model: AgentControlAppModel

    var body: some View {
        Picker(model.text.t("思考级别", "Reasoning"), selection: $model.codexReasoningEffort) {
            ForEach(model.codexReasoningEffortOptions) { option in
                Text(option.displayName).tag(option.id)
            }
        }
    }
}

struct EmptyStateView: View {
    let title: String
    let message: String
    let systemImage: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

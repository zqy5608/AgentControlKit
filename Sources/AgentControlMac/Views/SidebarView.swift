import SwiftUI

struct SidebarView: View {
    @ObservedObject var model: AgentControlAppModel

    var body: some View {
        let text = model.text

        VStack(alignment: .leading, spacing: 18) {
            Text("Agent Control")
                .font(.headline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 18)
                .padding(.top, 18)

            VStack(spacing: 4) {
                ForEach(AppSection.allCases) { section in
                    SidebarSectionButton(
                        section: section,
                        text: text,
                        isBridgeRunning: model.isGatewayRunning,
                        isSelected: (model.selectedSection ?? .dashboard) == section
                    ) {
                        model.selectedSection = section
                    }
                }
            }

            Spacer(minLength: 16)

            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text("\(text.t("本地桥", "Bridge")) \(text.gatewayStatusText(model.gatewayStatus))")
                } icon: {
                    LocalBridgeIcon(size: .inline, isRunning: model.isGatewayRunning)
                }
                if let code = model.pairingCode {
                    Label(text.t("配对码 \(code)", "Pairing code \(code)"), systemImage: "key.fill")
                        .foregroundStyle(.primary)
                        .font(.system(.caption, design: .monospaced))
                }
                let telegramTone = AppFormatters.telegramTone(model.telegramStatus)
                Label(
                    "Telegram \(text.telegramStatusText(model.telegramStatus))",
                    systemImage: telegramTone.systemImage
                )
                .foregroundStyle(telegramTone.color)
            }
            .font(.caption)
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.bar)
    }
}

private struct SidebarSectionButton: View {
    let section: AppSection
    let text: AppText
    let isBridgeRunning: Bool
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                sectionIcon
                VStack(alignment: .leading, spacing: 2) {
                    Text(text.sectionTitle(section))
                        .font(.body.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(text.sectionDetail(section))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? Color.accentColor.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
    }

    @ViewBuilder
    private var sectionIcon: some View {
        if section == .localNetwork {
            LocalBridgeIcon(size: .sidebar, isRunning: isBridgeRunning, isSelected: isSelected)
                .frame(width: 24)
        } else {
            Image(systemName: section.systemImage)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                .frame(width: 24)
        }
    }
}

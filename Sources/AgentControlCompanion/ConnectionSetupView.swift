#if os(iOS)
import SwiftUI

struct ConnectionSetupView: View {
    @ObservedObject var viewModel: CompanionViewModel
    @ObservedObject var discovery: MacDiscoveryService
    var showsSavedConnections = true
    @State private var isShowingScanner = false

    var body: some View {
        CompanionScreen {
            setupHero

            if showsSavedConnections, !viewModel.savedConnections.isEmpty {
                SavedConnectionListSection(
                    viewModel: viewModel,
                    activeDeviceID: viewModel.connection?.deviceID
                )
            }

            pairingCodeCard
            discoveredMacs
            manualConnectionCard
            statusCard
        }
        .task {
            discovery.start()
        }
        .refreshable {
            discovery.restart()
            await viewModel.refresh()
        }
        .sheet(isPresented: $isShowingScanner) {
            PairingInviteScannerView { invite in
                Task { await viewModel.pair(invite: invite) }
            }
        }
    }

    private var setupHero: some View {
        CompanionCard {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: "iphone.and.arrow.forward")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                Text("连接你的 Mac")
                    .font(.largeTitle.weight(.semibold))

                Text("Mac 运行 Codex 和本地桥，本机保存项目、凭据和 Telegram 配置；iPhone 只作为可信控制端。先在 Mac 端启动桥并生成配对码。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                HStack {
                    CompanionStatusBadge(
                        title: discovery.isSearching ? "正在发现" : "等待扫描",
                        systemImage: discovery.isSearching ? "antenna.radiowaves.left.and.right" : "wifi",
                        tone: discovery.isSearching ? .warning : .neutral
                    )
                    Spacer()
                    Button {
                        discovery.restart()
                    } label: {
                        Label("扫描", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var pairingCodeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CompanionSectionTitle(title: "配对码", subtitle: "扫码或输入 Mac 端显示的 6 位数字，建立一次配对后的可信重连。")
            CompanionCard {
                VStack(alignment: .leading, spacing: 12) {
                    Button {
                        isShowingScanner = true
                    } label: {
                        Label("扫描 Mac 配对二维码", systemImage: "qrcode.viewfinder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    HStack {
                        Rectangle()
                            .fill(Color(.separator))
                            .frame(height: 1)
                        Text("或")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Rectangle()
                            .fill(Color(.separator))
                            .frame(height: 1)
                    }

                    TextField("6 位配对码", text: $viewModel.pairingCode)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 8)
                        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
    }

    @ViewBuilder
    private var discoveredMacs: some View {
        VStack(alignment: .leading, spacing: 10) {
            CompanionSectionTitle(title: "附近的 Mac", subtitle: "优先选择自动发现的本地桥；找不到时可使用手动地址。")

            if discovery.endpoints.isEmpty {
                CompanionCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(
                            discovery.isSearching ? "正在查找 Agent Control" : "未发现 Agent Control",
                            systemImage: "network"
                        )
                        .font(.headline)

                        Text(discovery.message ?? "请确认 Mac 与 iPhone 在同一网络、Mac 本地桥运行中，并且手机已允许本地网络访问。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        Button {
                            discovery.restart()
                        } label: {
                            Label("重新扫描", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                    }
                }
            } else {
                ForEach(discovery.endpoints) { endpoint in
                    EndpointPairingRow(endpoint: endpoint) {
                        Task { await viewModel.pair(endpoint: endpoint) }
                    }
                    .disabled(viewModel.isWorking || pairingCodeIsEmpty)
                }
            }
        }
    }

    private var manualConnectionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CompanionSectionTitle(title: "手动连接", subtitle: "适合 Bonjour 被路由器隔离、VPN、Tailscale 或访客网络阻断的情况。")
            CompanionCard {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Mac IP 或地址，例如 192.168.1.10:41731", text: $viewModel.manualAddress)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)

                    Button {
                        Task { await viewModel.pairManualAddress() }
                    } label: {
                        Label("连接此地址", systemImage: "link")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canConnectManualAddress)
                }
            }
        }
    }

    @ViewBuilder
    private var statusCard: some View {
        if viewModel.isWorking || viewModel.errorMessage != nil {
            CompanionCard {
                VStack(alignment: .leading, spacing: 10) {
                    if viewModel.isWorking {
                        HStack {
                            ProgressView()
                            Text("连接中")
                        }
                    }

                    if let errorMessage = viewModel.errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
    }

    private var pairingCodeIsEmpty: Bool {
        viewModel.pairingCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canConnectManualAddress: Bool {
        !viewModel.isWorking && !pairingCodeIsEmpty && viewModel.manualAddressIsValid
    }
}

struct SavedConnectionListSection: View {
    @ObservedObject var viewModel: CompanionViewModel
    let activeDeviceID: UUID?
    var onAddConnection: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CompanionSectionTitle(title: "已信任的 Mac")

            if viewModel.savedConnections.isEmpty {
                CompanionUnavailableView("没有保存的连接", systemImage: "desktopcomputer")
            } else {
                ForEach(viewModel.savedConnections) { connection in
                    SavedConnectionRow(
                        connection: connection,
                        isActive: connection.deviceID == activeDeviceID,
                        isWorking: viewModel.isWorking,
                        onSelect: {
                            Task { await viewModel.activateConnection(deviceID: connection.deviceID) }
                        },
                        onRemove: {
                            Task { await viewModel.removeConnection(deviceID: connection.deviceID) }
                        }
                    )
                }
            }

            if let onAddConnection {
                Button(action: onAddConnection) {
                    Label("添加 Mac 连接", systemImage: "plus.circle")
                }
                .buttonStyle(.bordered)
            }
        }
    }
}

private struct SavedConnectionRow: View {
    let connection: CompanionConnection
    let isActive: Bool
    let isWorking: Bool
    let onSelect: () -> Void
    let onRemove: () -> Void

    var body: some View {
        CompanionCard {
            HStack(spacing: 12) {
                Button(action: onSelect) {
                    HStack(spacing: 10) {
                        Image(systemName: isActive ? "checkmark.circle.fill" : "desktopcomputer")
                            .foregroundStyle(isActive ? .green : .secondary)
                            .font(.title3)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(connection.serverName)
                                .font(.headline)
                            Text(connection.baseURL.absoluteString)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if let bridge = connection.bridge {
                                Text(bridge.companionSummary)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(isActive || isWorking)

                Spacer()

                Button(role: .destructive, action: onRemove) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .disabled(isWorking)
            }
        }
    }
}

private struct EndpointPairingRow: View {
    let endpoint: CompanionEndpoint
    let action: () -> Void

    var body: some View {
        CompanionCard {
            HStack(spacing: 12) {
                Image(systemName: "desktopcomputer")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 38, height: 38)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(endpoint.name)
                        .font(.headline)

                    Text(endpoint.baseURL.absoluteString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                Button("配对", action: action)
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}
#endif

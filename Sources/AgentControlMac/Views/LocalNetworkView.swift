import AgentControlLAN
import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

struct LocalNetworkView: View {
    @ObservedObject var model: AgentControlAppModel
    @State private var devicePendingRemoval: AgentPairedDevice?

    var body: some View {
        let text = model.text

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HeaderView(
                    title: text.t("Mac 本地桥", "Mac Local Bridge"),
                    subtitle: text.gatewayStatusText(model.gatewayStatus),
                    icon: {
                        LocalBridgeIcon(size: .header, isRunning: model.isGatewayRunning, isSelected: true)
                    }
                ) {
                    Button {
                        Task { await model.startPairingWindow() }
                    } label: {
                        Label(text.t("生成配对码", "Generate Pairing Code"), systemImage: "key.fill")
                    }
                    .disabled(!model.isGatewayRunning)

                    Button {
                        Task { await model.toggleGateway() }
                    } label: {
                        Label(
                            model.isGatewayRunning ? text.t("停止", "Stop") : text.t("启动", "Start"),
                            systemImage: model.isGatewayRunning ? "stop.fill" : "play.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .top, spacing: 12) {
                            StatusPill(
                                text: text.gatewayStatusText(model.gatewayStatus),
                                tone: AppFormatters.gatewayTone(model.gatewayStatus)
                            )
                            Spacer()
                            Text(model.gatewayURL.isEmpty ? "http://localhost:41731" : model.gatewayURL)
                                .font(.system(.body, design: .monospaced))
                                .textSelection(.enabled)
                        }

                        PairingCodeCard(
                            code: model.pairingCode,
                            serverName: Self.currentServerName,
                            gatewayURL: model.gatewayURL,
                            isGatewayRunning: model.isGatewayRunning,
                            text: text
                        ) {
                            Task { await model.startPairingWindow() }
                        } cancel: {
                            Task { await model.cancelPairing() }
                        }
                    }
                    .padding(4)
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(text.t("iPhone 连接步骤", "iPhone Connection Steps"))
                            .font(.headline)
                        VStack(alignment: .leading, spacing: 8) {
                            Label(text.t("Mac 端保持 Codex runtime、本地桥和 Telegram 配置。", "The Mac keeps the Codex runtime, local bridge, and Telegram configuration."), systemImage: "1.circle")
                            Label(text.t("生成配对码后，用 iPhone 扫码建立可信连接。", "Generate a pairing code, then scan it from iPhone to establish trust."), systemImage: "2.circle")
                            Label(text.t("后续打开 iPhone 会复用已信任的 Mac 连接并自动重连。", "Later iPhone launches reuse the trusted Mac connection and reconnect automatically."), systemImage: "3.circle")
                            Label(text.t("如果本地网络隔离，使用可达地址或 Tailscale 地址手动连接。", "If local networking is isolated, connect manually with a reachable or Tailscale address."), systemImage: "4.circle")
                        }
                        .foregroundStyle(.secondary)
                    }
                    .padding(4)
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(text.t("已配对设备", "Paired Devices"))
                            .font(.headline)
                        if model.pairedDevices.isEmpty {
                            EmptyStateView(
                                title: text.t("还没有设备", "No Devices Yet"),
                                message: text.t("启动网关并生成配对码后，iPhone 或另一台 Mac 可以连接。", "Start the gateway and generate a pairing code so an iPhone or another Mac can connect."),
                                systemImage: "iphone"
                            )
                            .frame(minHeight: 180)
                        } else {
                            Table(model.pairedDevices) {
                                TableColumn(text.t("名称", "Name")) { device in
                                    Text(device.name)
                                }
                                TableColumn(text.t("设备 ID", "Device ID")) { device in
                                    Text(device.id.uuidString)
                                        .font(.system(.body, design: .monospaced))
                                }
                                TableColumn(text.t("最近访问", "Last Seen")) { device in
                                    Text(device.lastSeenAt.map(AppFormatters.dateTime.string(from:)) ?? text.t("尚未访问", "Never"))
                                }
                                TableColumn("") { device in
                                    Button(role: .destructive) {
                                        devicePendingRemoval = device
                                    } label: {
                                        Label(text.t("移除", "Remove"), systemImage: "trash")
                                    }
                                    .labelStyle(.iconOnly)
                                    .buttonStyle(.borderless)
                                    .help(text.t("移除已配对设备", "Remove paired device"))
                                }
                                .width(44)
                            }
                            .frame(minHeight: 220)
                        }
                    }
                    .padding(4)
                }
            }
            .padding(24)
        }
        .alert(
            text.t("移除已配对设备？", "Remove paired device?"),
            isPresented: removalConfirmationBinding,
            presenting: devicePendingRemoval
        ) { device in
            Button(text.t("移除", "Remove"), role: .destructive) {
                devicePendingRemoval = nil
                Task { await model.removePairedDevice(device) }
            }
            Button(text.t("取消", "Cancel"), role: .cancel) {
                devicePendingRemoval = nil
            }
        } message: { device in
            Text(text.t(
                "移除 “\(device.name)” 后，这台设备需要重新输入配对码才能连接。",
                "After removing \"\(device.name)\", this device must enter a new pairing code to connect again."
            ))
        }
    }

    private var removalConfirmationBinding: Binding<Bool> {
        Binding(
            get: { devicePendingRemoval != nil },
            set: { isPresented in
                if !isPresented {
                    devicePendingRemoval = nil
                }
            }
        )
    }

    private static var currentServerName: String {
        Host.current().localizedName
            ?? Host.current().name
            ?? ProcessInfo.processInfo.hostName
    }
}

struct PairingCodeCard: View {
    let code: String?
    let serverName: String
    let gatewayURL: String
    let isGatewayRunning: Bool
    let text: AppText
    let regenerate: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(text.t("配对码", "Pairing Code"), systemImage: "key.fill")
                    .font(.headline)
                Spacer()
                if code != nil {
                    Button {
                        cancel()
                    } label: {
                        Label(text.t("取消", "Cancel"), systemImage: "xmark.circle")
                    }
                    .controlSize(.small)
                }
            }

            if let code {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(code)
                            .font(.system(size: 48, weight: .semibold, design: .monospaced))
                            .textSelection(.enabled)
                            .minimumScaleFactor(0.65)
                            .lineLimit(1)

                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(code, forType: .string)
                        } label: {
                            Label(text.t("复制配对码", "Copy Pairing Code"), systemImage: "doc.on.doc")
                        }
                        .buttonStyle(.bordered)
                    }

                    Spacer(minLength: 12)

                    if let invite {
                        PairingQRCodeView(invite: invite, text: text)
                    }
                }
                Text(text.t(
                    "配对码和二维码会在有效期内允许一台新设备建立信任；连接协议和邀请格式均为 AgentControl 自有实现。",
                    "The pairing code and QR code let one new device establish trust before they expire. The connection protocol and invite format are AgentControl's own implementation."
                ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                HStack {
                    Text(isGatewayRunning ? text.t("当前没有配对码。", "No pairing code right now.") : text.t("先启动 Mac 本地桥。", "Start the Mac bridge first."))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        regenerate()
                    } label: {
                        Label(
                            isGatewayRunning ? text.t("生成配对码", "Generate Pairing Code") : text.t("启动后生成", "Generate After Start"),
                            systemImage: "key"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!isGatewayRunning)
                }
            }
        }
        .padding(16)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
    }

    private var invite: AgentPairingInvite? {
        guard let code,
              let baseURL = URL(string: gatewayURL),
              !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return AgentPairingInvite(serverName: serverName, baseURL: baseURL, pairingCode: code)
    }
}

private struct PairingQRCodeView: View {
    let invite: AgentPairingInvite
    let text: AppText

    var body: some View {
        VStack(spacing: 8) {
            if let image = qrImage {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 148, height: 148)
                    .padding(10)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 8))
            }

            Text(text.t("iPhone 扫码配对", "Scan with iPhone"))
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
    }

    private var qrImage: NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(invite.url.absoluteString.utf8)
        filter.correctionLevel = "M"

        guard let outputImage = filter.outputImage else {
            return nil
        }

        let scaledImage = outputImage.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let representation = NSCIImageRep(ciImage: scaledImage)
        let image = NSImage(size: representation.size)
        image.addRepresentation(representation)
        return image
    }
}

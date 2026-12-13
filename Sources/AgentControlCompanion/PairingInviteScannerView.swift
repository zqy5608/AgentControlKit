#if os(iOS)
import AgentControlLAN
import AVFoundation
import SwiftUI
import UIKit

struct PairingInviteScannerView: View {
    let onInvite: (AgentPairingInvite) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var message = "将 Mac 上的配对二维码放入取景框。"

    var body: some View {
        ZStack(alignment: .bottom) {
            PairingInviteScannerRepresentable { event in
                switch event {
                case .success(let invite):
                    onInvite(invite)
                    dismiss()
                case .message(let text):
                    message = text
                }
            }
            .ignoresSafeArea()

            VStack(spacing: 12) {
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 44, weight: .semibold))

                Text(message)
                    .font(.headline)
                    .multilineTextAlignment(.center)

                Button("取消") {
                    dismiss()
                }
                .buttonStyle(.bordered)
            }
            .foregroundStyle(.white)
            .padding(18)
            .frame(maxWidth: .infinity)
            .background(.black.opacity(0.64), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(16)
        }
    }
}

private enum PairingScannerEvent {
    case success(AgentPairingInvite)
    case message(String)
}

private struct PairingInviteScannerRepresentable: UIViewControllerRepresentable {
    let onEvent: (PairingScannerEvent) -> Void

    func makeUIViewController(context: Context) -> PairingInviteScannerController {
        PairingInviteScannerController(onEvent: onEvent)
    }

    func updateUIViewController(_ uiViewController: PairingInviteScannerController, context: Context) {}
}

private final class PairingInviteScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    private let onEvent: (PairingScannerEvent) -> Void
    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var didFinish = false

    init(onEvent: @escaping (PairingScannerEvent) -> Void) {
        self.onEvent = onEvent
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable, message: "Use init(onEvent:) instead.")
    required init?(coder: NSCoder) {
        self.onEvent = { _ in }
        super.init(coder: coder)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureAuthorization()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopSession()
    }

    private func configureAuthorization() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.configureSession()
                    } else {
                        self?.onEvent(.message("请在系统设置中允许 Agent Control 使用相机。"))
                    }
                }
            }
        default:
            onEvent(.message("请在系统设置中允许 Agent Control 使用相机。"))
        }
    }

    private func configureSession() {
        guard let camera = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: camera),
              session.canAddInput(input) else {
            onEvent(.message("这台设备无法打开相机。"))
            return
        }

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else {
            onEvent(.message("这台设备无法读取二维码。"))
            return
        }

        session.addInput(input)
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]

        let previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer.videoGravity = .resizeAspectFill
        previewLayer.frame = view.bounds
        view.layer.insertSublayer(previewLayer, at: 0)
        self.previewLayer = previewLayer

        DispatchQueue.global(qos: .userInitiated).async { [session] in
            session.startRunning()
        }
    }

    private func stopSession() {
        guard session.isRunning else { return }
        DispatchQueue.global(qos: .userInitiated).async { [session] in
            session.stopRunning()
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !didFinish,
              let metadata = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = metadata.stringValue else {
            return
        }

        guard let invite = AgentPairingInvite(string: value) else {
            onEvent(.message("这个二维码不是 Agent Control 配对邀请。"))
            return
        }

        didFinish = true
        stopSession()
        onEvent(.success(invite))
    }
}
#endif

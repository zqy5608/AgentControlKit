#if os(iOS)
import SwiftUI

struct ConnectionDiagnosticsView: View {
    @ObservedObject var viewModel: CompanionViewModel
    let connection: CompanionConnection

    var body: some View {
        List {
            Section("连接") {
                diagnosticRow("状态", viewModel.connectionState.title)
                diagnosticRow("状态说明", viewModel.connectionDetailText)
                diagnosticRow("Mac", connection.serverName)
                diagnosticRow("地址", connection.baseURL.absoluteString)
                diagnosticRow("设备", connection.deviceName)
            }

            Section("同步") {
                diagnosticRow("会话", "\(viewModel.sessions.count)")
                diagnosticRow("工作目录", "\(viewModel.workspaces.count)")
                diagnosticRow("实时更新", viewModel.connectionState == .connected ? "已开启" : "等待恢复")
                if let nextReconnectAt = viewModel.nextReconnectAt {
                    diagnosticRow("下次重连", nextReconnectAt.formatted(date: .omitted, time: .standard))
                }
            }

            if viewModel.errorMessage != nil || viewModel.lastDisconnectReason != nil {
                Section("最近问题") {
                    if let errorMessage = viewModel.errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    if let lastDisconnectReason = viewModel.lastDisconnectReason {
                        diagnosticRow("断开原因", lastDisconnectReason)
                    }
                }
            }

            Section {
                Button {
                    Task { await viewModel.refresh() }
                } label: {
                    Label("重新连接", systemImage: "arrow.clockwise")
                }
                .disabled(viewModel.isWorking)
            }
        }
        .navigationTitle("连接诊断")
    }

    private func diagnosticRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}
#endif

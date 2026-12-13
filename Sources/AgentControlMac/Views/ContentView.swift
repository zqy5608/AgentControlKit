import AppKit
import SwiftUI

struct ContentView: View {
    @ObservedObject var model: AgentControlAppModel

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(model: model)
                .frame(width: 272)

            Divider()

            detailView
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 960, minHeight: 640)
        .alert("Agent Control", isPresented: alertBinding) {
            Button(model.text.t("好", "OK")) {
                model.alertMessage = nil
            }
        } message: {
            Text(model.alertMessage ?? "")
        }
    }

    @ViewBuilder
    private var detailView: some View {
        switch model.selectedSection ?? .dashboard {
        case .dashboard:
            DashboardView(model: model)
        case .sessions:
            SessionsView(model: model)
        case .backups:
            BackupsView(model: model)
        case .localNetwork:
            LocalNetworkView(model: model)
        case .telegram:
            TelegramView(model: model)
        case .logs:
            LogsView(model: model)
        case .workspaces:
            WorkspacesView(model: model)
        }
    }

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { model.alertMessage != nil },
            set: { isPresented in
                if !isPresented {
                    model.alertMessage = nil
                }
            }
        )
    }
}

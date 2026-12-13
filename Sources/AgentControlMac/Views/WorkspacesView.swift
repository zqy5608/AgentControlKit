import SwiftUI

struct WorkspacesView: View {
    @ObservedObject var model: AgentControlAppModel

    var body: some View {
        let text = model.text

        VStack(spacing: 0) {
            HeaderView(
                title: text.t("工作区", "Workspaces"),
                subtitle: text.t("允许从这些路径启动会话", "Sessions may be started from these paths"),
                systemImage: "folder"
            ) {
                Button {
                    model.chooseWorkspace()
                } label: {
                    Label(text.t("添加", "Add"), systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    Task { await model.removeSelectedWorkspace() }
                } label: {
                    Label(text.t("移出列表", "Remove from List"), systemImage: "minus")
                }
                .disabled(model.selectedWorkspacePath.isEmpty)

                Button {
                    Task { await model.backupSelectedWorkspace() }
                } label: {
                    Label(text.t("备份项目", "Back Up Project"), systemImage: "square.and.arrow.down")
                }
                .disabled(!model.backupFeatureEnabled || model.selectedWorkspacePath.isEmpty || model.isBackupRunning)
            }
            .padding(24)

            Table(model.workspaces, selection: workspaceSelection) {
                TableColumn(text.t("名称", "Name")) { workspace in
                    Text(workspace.displayName)
                }
                TableColumn(text.t("路径", "Path")) { workspace in
                    Text(workspace.path)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
        }
    }

    private var workspaceSelection: Binding<String?> {
        Binding(
            get: {
                model.selectedWorkspacePath.isEmpty ? nil : model.selectedWorkspacePath
            },
            set: { value in
                model.selectedWorkspacePath = value ?? ""
            }
        )
    }
}

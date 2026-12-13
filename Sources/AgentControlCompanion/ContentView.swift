#if os(iOS)
import AgentControlGitSafety
import Foundation
import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var viewModel = CompanionViewModel()
    @StateObject private var discovery = MacDiscoveryService()
    @State private var selectedTab = CompanionAppTab.control
    @State private var isAddingConnection = false

    var body: some View {
        Group {
            if viewModel.connection == nil {
                NavigationStack {
                    ConnectionSetupView(viewModel: viewModel, discovery: discovery)
                        .navigationTitle("Agent Control")
                }
            } else {
                connectedShell
            }
        }
        .task {
            discovery.start()
            viewModel.setAppActive(scenePhase == .active)
            await viewModel.refresh()
        }
        .onChange(of: scenePhase) { phase in
            viewModel.setAppActive(phase == .active)
            guard phase == .active else { return }
            Task { await viewModel.resume() }
        }
        .sheet(isPresented: $isAddingConnection) {
            NavigationStack {
                ConnectionSetupView(
                    viewModel: viewModel,
                    discovery: discovery,
                    showsSavedConnections: false
                )
                .navigationTitle("添加 Mac")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("完成") {
                            isAddingConnection = false
                        }
                    }
                }
            }
        }
        .onChange(of: viewModel.connection?.deviceID) { _ in
            if isAddingConnection {
                isAddingConnection = false
            }
        }
    }

    private var connectedShell: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                ControlDashboardView(
                    viewModel: viewModel,
                    onAddConnection: { isAddingConnection = true }
                )
            }
            .tabItem {
                Label("控制", systemImage: "sparkles")
            }
            .tag(CompanionAppTab.control)

            NavigationStack {
                RunsView(viewModel: viewModel)
            }
            .tabItem {
                Label("会话", systemImage: "bubble.left")
            }
            .tag(CompanionAppTab.runs)

            NavigationStack {
                ConnectionsView(
                    viewModel: viewModel,
                    discovery: discovery,
                    onAddConnection: { isAddingConnection = true }
                )
            }
            .tabItem {
                Label("连接", systemImage: "antenna.radiowaves.left.and.right")
            }
            .tag(CompanionAppTab.connections)
        }
    }
}

private enum CompanionAppTab {
    case control
    case runs
    case connections
}

private struct ControlDashboardView: View {
    @ObservedObject var viewModel: CompanionViewModel
    let onAddConnection: () -> Void

    var body: some View {
        CompanionScreen {
            connectionHero
            metricsGrid
            quickActions
            activeRunsSection
            attentionSection
        }
        .navigationTitle("Agent Control")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    Task { await viewModel.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }

                Button(action: onAddConnection) {
                    Image(systemName: "plus")
                }
            }
        }
        .refreshable {
            await viewModel.refresh()
        }
    }

    private var connectionHero: some View {
        CompanionCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(viewModel.connection?.serverName ?? "Mac")
                            .font(.title2.weight(.semibold))
                        Text(viewModel.connection?.baseURL.absoluteString ?? viewModel.connectionDetailText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer()

                    CompanionStatusBadge(
                        title: viewModel.connectionState.title,
                        systemImage: viewModel.connectionState.systemImage,
                        tone: viewModel.connectionState.badgeTone
                    )
                }

                Text(viewModel.connectionDetailText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if let bridge = viewModel.connection?.bridge {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(bridge.companionSummary, systemImage: "lock.shield")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(bridge.companionCapabilityTitles, id: \.self) { title in
                                    Text(title)
                                        .font(.caption.weight(.medium))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(Color(.tertiarySystemGroupedBackground), in: Capsule())
                                }
                            }
                        }
                    }
                }

                if viewModel.connectionState != .connected {
                    Button {
                        Task { await viewModel.refresh() }
                    } label: {
                        Label("重新连接", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.isWorking)
                }
            }
        }
    }

    private var metricsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            CompanionMetricTile(title: "运行会话", value: "\(activeSessions.count)", systemImage: "dot.radiowaves.left.and.right", tone: .active)
            CompanionMetricTile(title: "需要处理", value: "\(attentionSessions.count)", systemImage: "exclamationmark.triangle.fill", tone: attentionSessions.isEmpty ? .neutral : .warning)
            CompanionMetricTile(title: "工作区", value: "\(viewModel.workspaces.count)", systemImage: "folder")
            CompanionMetricTile(title: "已信任 Mac", value: "\(viewModel.savedConnections.count)", systemImage: "desktopcomputer")
        }
    }

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            CompanionSectionTitle(title: "启动", subtitle: "从手机发起新 Codex 任务，运行仍留在 Mac。")
            NavigationLink {
                TaskComposerView(viewModel: viewModel)
            } label: {
                CompanionCard {
                    HStack(spacing: 12) {
                        Image(systemName: "paperplane.fill")
                            .font(.title3)
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                        VStack(alignment: .leading, spacing: 4) {
                            Text("新建运行")
                                .font(.headline)
                            Text("选择工作区、模式和模型，然后开始。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(.plain)

            NavigationLink {
                GitWorkspaceView(viewModel: viewModel)
            } label: {
                CompanionCard {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.triangle.branch")
                            .font(.title3)
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(Color.green, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Git 工作区")
                                .font(.headline)
                            Text("由 Mac 端执行状态、差异和推送。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var activeRunsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            CompanionSectionTitle(title: "实时运行", subtitle: "按最近活动排序。")

            if activeSessions.isEmpty {
                CompanionUnavailableView("暂无运行中会话", systemImage: "terminal", message: "启动一个任务后，可在这里跟进输出并继续发送指令。")
            } else {
                ForEach(activeSessions.prefix(4)) { session in
                    NavigationLink {
                        SessionDetailView(viewModel: viewModel, sessionID: session.id)
                    } label: {
                        SessionRow(session: session)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var attentionSection: some View {
        if !attentionSessions.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CompanionSectionTitle(title: "等待你处理")
                ForEach(attentionSessions.prefix(3)) { session in
                    NavigationLink {
                        SessionDetailView(viewModel: viewModel, sessionID: session.id)
                    } label: {
                        SessionRow(session: session)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var activeSessions: [CompanionSession] {
        viewModel.sessions.filter { $0.phase.isActive }.sorted { $0.lastActivity > $1.lastActivity }
    }

    private var attentionSessions: [CompanionSession] {
        viewModel.sessions.filter { $0.needsApprovalResponse || $0.needsQuestionResponse || $0.needsAttention }
            .sorted { $0.lastActivity > $1.lastActivity }
    }
}

private struct GitWorkspaceView: View {
    @ObservedObject var viewModel: CompanionViewModel
    @State private var selectedWorkspaceID: String?
    @State private var showingPushConfirmation = false

    var body: some View {
        CompanionScreen {
            workspaceCard
            actionGrid
            outputCard
        }
        .navigationTitle("Git 工作区")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: selectDefaultWorkspace)
        .onChange(of: viewModel.workspaces) { _ in
            selectDefaultWorkspace()
        }
        .confirmationDialog("确认推送远程？", isPresented: $showingPushConfirmation, titleVisibility: .visible) {
            Button("推送当前分支", role: .destructive) {
                Task { await run(.push, confirm: true) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("这会在 Mac 的真实工作区运行 git push。")
        }
    }

    @ViewBuilder
    private var workspaceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CompanionSectionTitle(title: "工作区")
            if viewModel.workspaces.isEmpty {
                CompanionUnavailableView("没有允许的工作目录", systemImage: "folder.badge.questionmark", message: "请先在 Mac 端添加工作区。")
            } else {
                CompanionCard {
                    Picker("目录", selection: selectedWorkspaceBinding) {
                        ForEach(viewModel.workspaces) { workspace in
                            Text(workspace.displayName).tag(workspace.id)
                        }
                    }

                    if let workspace = selectedWorkspace {
                        Text(workspace.path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                }
            }
        }
    }

    private var actionGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            Button {
                Task { await run(.status) }
            } label: {
                Label("状态", systemImage: "checklist")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Button {
                Task { await run(.diff) }
            } label: {
                Label("差异", systemImage: "doc.text.magnifyingglass")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Button {
                showingPushConfirmation = true
            } label: {
                Label("推送", systemImage: "arrow.up.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(selectedWorkspace == nil)
        }
        .disabled(viewModel.isWorking || selectedWorkspace == nil)
    }

    @ViewBuilder
    private var outputCard: some View {
        if let output = viewModel.gitResultText, !output.isEmpty {
            CompanionCard {
                Text(output)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var selectedWorkspaceBinding: Binding<String> {
        Binding(
            get: { selectedWorkspaceID ?? viewModel.workspaces.first?.id ?? "" },
            set: { selectedWorkspaceID = $0 }
        )
    }

    private var selectedWorkspace: CompanionWorkspace? {
        let id = selectedWorkspaceID ?? viewModel.workspaces.first?.id
        return viewModel.workspaces.first { $0.id == id }
    }

    private func selectDefaultWorkspace() {
        guard selectedWorkspace == nil else { return }
        selectedWorkspaceID = viewModel.workspaces.first?.id
    }

    private func run(_ action: AgentGitWorkspaceAction, confirm: Bool = false) async {
        guard let workspace = selectedWorkspace else { return }
        _ = await viewModel.runGitWorkspaceAction(cwd: workspace.path, action: action, confirm: confirm)
    }
}

private struct RunsView: View {
    @ObservedObject var viewModel: CompanionViewModel
    @State private var searchText = ""
    @AppStorage("companion.runs.collapsedProjectIDs") private var collapsedProjectIDsStorage = ""
    @AppStorage("companion.runs.expandedProjectIDs") private var expandedProjectIDsStorage = ""

    private let compactSessionLimit = 5

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if filteredGroups.isEmpty {
                    CompanionUnavailableView("没有匹配的会话", systemImage: "tray", message: "启动任务或调整搜索内容后再查看。")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 72)
                } else {
                    ForEach(filteredGroups) { group in
                        CompactSessionProjectBlock(
                            group: group,
                            isCollapsed: collapsedProjectIDs.contains(group.id),
                            showsAllSessions: expandedProjectIDs.contains(group.id),
                            sessionLimit: compactSessionLimit,
                            viewModel: viewModel
                        ) {
                            toggleCollapsed(group)
                        } onToggleSessionLimit: {
                            toggleSessionLimit(group)
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 96)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("会话")
        .toolbar {
            if !filteredGroups.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            collapsedProjectIDs = []
                        } label: {
                            Label("全部展开", systemImage: "rectangle.expand.vertical")
                        }

                        Button {
                            collapsedProjectIDs = Set(filteredGroups.map(\.id))
                        } label: {
                            Label("全部收起", systemImage: "rectangle.compress.vertical")
                        }
                    } label: {
                        Image(systemName: "sidebar.leading")
                    }
                    .accessibilityLabel("会话分组折叠")
                }
            }
        }
        .searchable(text: $searchText, prompt: "搜索标题、项目或最近消息")
        .refreshable {
            await viewModel.refresh()
        }
        .onChange(of: viewModel.sessions.map(\.id).joined(separator: "|")) { _ in
            pruneProjectState()
        }
    }

    private var collapsedProjectIDs: Set<String> {
        get { Self.decodeProjectIDs(collapsedProjectIDsStorage) }
        nonmutating set { collapsedProjectIDsStorage = Self.encodeProjectIDs(newValue) }
    }

    private var expandedProjectIDs: Set<String> {
        get { Self.decodeProjectIDs(expandedProjectIDsStorage) }
        nonmutating set { expandedProjectIDsStorage = Self.encodeProjectIDs(newValue) }
    }

    private var filteredGroups: [CompanionProjectGroup] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let sessions = query.isEmpty ? viewModel.sessions : viewModel.sessions.filter { session in
            [
                session.displayTitle,
                session.projectName,
                session.cwd,
                session.lastMessage,
                session.previewText,
            ]
            .compactMap { $0?.lowercased() }
            .contains { $0.contains(query) }
        }
        return CompanionProjectGroup.groups(from: sessions)
    }

    private func toggleCollapsed(_ group: CompanionProjectGroup) {
        var collapsedIDs = collapsedProjectIDs
        if collapsedIDs.contains(group.id) {
            collapsedIDs.remove(group.id)
        } else {
            collapsedIDs.insert(group.id)
        }
        collapsedProjectIDs = collapsedIDs
    }

    private func toggleSessionLimit(_ group: CompanionProjectGroup) {
        var expandedIDs = expandedProjectIDs
        if expandedIDs.contains(group.id) {
            expandedIDs.remove(group.id)
        } else {
            expandedIDs.insert(group.id)
        }
        expandedProjectIDs = expandedIDs
    }

    private func pruneProjectState() {
        let currentProjectIDs = Set(CompanionProjectGroup.groups(from: viewModel.sessions).map(\.id))
        collapsedProjectIDs = collapsedProjectIDs.intersection(currentProjectIDs)
        expandedProjectIDs = expandedProjectIDs.intersection(currentProjectIDs)
    }

    private static func decodeProjectIDs(_ value: String) -> Set<String> {
        guard let data = value.data(using: .utf8),
              let ids = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return Set(ids)
    }

    private static func encodeProjectIDs(_ ids: Set<String>) -> String {
        guard let data = try? JSONEncoder().encode(ids.sorted()),
              let value = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return value
    }
}

private struct CompactSessionProjectBlock: View {
    let group: CompanionProjectGroup
    let isCollapsed: Bool
    let showsAllSessions: Bool
    let sessionLimit: Int
    @ObservedObject var viewModel: CompanionViewModel
    let onToggleCollapsed: () -> Void
    let onToggleSessionLimit: () -> Void

    private var canShowMore: Bool {
        group.sessions.count > sessionLimit
    }

    private var visibleSessions: [CompanionSession] {
        guard !isCollapsed else { return [] }
        guard !showsAllSessions else { return group.sessions }
        return Array(group.sessions.prefix(sessionLimit))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CompactSessionProjectHeader(
                group: group,
                isCollapsed: isCollapsed,
                onToggle: onToggleCollapsed
            )

            ForEach(visibleSessions) { session in
                NavigationLink {
                    SessionDetailView(viewModel: viewModel, sessionID: session.id)
                } label: {
                    CompactSessionRow(session: session)
                }
                .buttonStyle(.plain)
            }

            if !isCollapsed && canShowMore {
                Button(action: onToggleSessionLimit) {
                    Text(showsAllSessions ? "收起显示" : "展开显示")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.leading, 66)
                        .frame(height: 34)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 8)
    }
}

private struct CompactSessionProjectHeader: View {
    let group: CompanionProjectGroup
    let isCollapsed: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 12) {
                Image(systemName: isCollapsed ? "folder" : "folder.fill")
                    .font(.body.weight(.regular))
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 22)

                Text(group.projectName)
                    .font(.headline.weight(.semibold))
                    .lineLimit(1)

                if group.needsAttention {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                }

                Spacer()

                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .foregroundStyle(.secondary)
            .frame(height: 38)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(group.projectName)，\(group.sessions.count) 个会话")
        .accessibilityHint(isCollapsed ? "展开会话分组" : "折叠会话分组")
    }
}

private struct CompactSessionRow: View {
    let session: CompanionSession

    var body: some View {
        HStack(spacing: 12) {
            Text(session.displayTitle)
                .font(.body)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 12)

            Text(relativeActivityText)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(minWidth: 56, alignment: .trailing)
        }
        .padding(.leading, 66)
        .padding(.trailing, 16)
        .frame(height: 36)
        .background(rowBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityLabel("\(session.displayTitle)，\(relativeActivityText)")
    }

    private var rowBackground: Color {
        if session.needsAttention {
            return Color.orange.opacity(0.14)
        }
        return .clear
    }

    private var relativeActivityText: String {
        let seconds = max(0, Int(Date().timeIntervalSince(session.lastActivity)))
        let minute = 60
        let hour = minute * 60
        let day = hour * 24
        let week = day * 7

        switch seconds {
        case 0..<minute:
            return "刚刚"
        case minute..<hour:
            return "\(max(1, seconds / minute)) 分钟"
        case hour..<day:
            return "\(max(1, seconds / hour)) 小时"
        case day..<week:
            return "\(max(1, seconds / day)) 天"
        default:
            return "\(max(1, seconds / week)) 周"
        }
    }
}

private struct ConnectionsView: View {
    @ObservedObject var viewModel: CompanionViewModel
    @ObservedObject var discovery: MacDiscoveryService
    let onAddConnection: () -> Void

    var body: some View {
        List {
            if let connection = viewModel.connection {
                Section("当前 Mac") {
                    ConnectionStatusRow(state: viewModel.connectionState, detail: viewModel.connectionDetailText)
                    LabeledContent("名称", value: connection.serverName)
                    LabeledContent("地址", value: connection.baseURL.absoluteString)
                    NavigationLink {
                        ConnectionDiagnosticsView(viewModel: viewModel, connection: connection)
                    } label: {
                        Label("连接诊断", systemImage: "waveform.path.ecg")
                    }
                }
            }

            SavedConnectionListSection(
                viewModel: viewModel,
                activeDeviceID: viewModel.connection?.deviceID,
                onAddConnection: onAddConnection
            )

            Section("发现") {
                Button {
                    discovery.restart()
                } label: {
                    Label(discovery.isSearching ? "重新扫描中" : "扫描附近 Mac", systemImage: "antenna.radiowaves.left.and.right")
                }

                if let message = discovery.message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button(role: .destructive) {
                    Task { await viewModel.removeCurrentConnection() }
                } label: {
                    Label("移除此 Mac", systemImage: "xmark.circle")
                }
                .disabled(viewModel.connection == nil || viewModel.isWorking)
            }
        }
        .navigationTitle("连接")
    }
}

private struct CompanionProjectGroup: Identifiable, Equatable {
    let id: String
    let projectName: String
    let cwd: String
    let sessions: [CompanionSession]

    var latestActivity: Date {
        sessions.map(\.lastActivity).max() ?? .distantPast
    }

    var needsAttention: Bool {
        sessions.contains { $0.needsAttention || $0.needsApprovalResponse || $0.needsQuestionResponse }
    }

    var latestPreview: String? {
        sessions
            .sorted { $0.lastActivity > $1.lastActivity }
            .lazy
            .compactMap { $0.lastMessage ?? $0.previewText }
            .first
    }

    static func groups(from sessions: [CompanionSession]) -> [CompanionProjectGroup] {
        Dictionary(grouping: sessions, by: \.cwd)
            .map { cwd, sessions in
                let pathName = URL(fileURLWithPath: cwd, isDirectory: true).lastPathComponent
                let fallbackName = pathName.isEmpty ? cwd : pathName
                let projectName = sessions.first?.projectName ?? fallbackName
                return CompanionProjectGroup(
                    id: cwd,
                    projectName: projectName,
                    cwd: cwd,
                    sessions: sessions.sorted { $0.lastActivity > $1.lastActivity }
                )
            }
            .sorted { lhs, rhs in
                if lhs.latestActivity == rhs.latestActivity {
                    return lhs.projectName.localizedStandardCompare(rhs.projectName) == .orderedAscending
                }
                return lhs.latestActivity > rhs.latestActivity
            }
    }
}

private struct ConnectionStatusRow: View {
    let state: CompanionConnectionState
    let detail: String

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(state.title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: state.systemImage)
                .foregroundStyle(state.badgeTone.tint)
        }
    }
}

private struct SessionRow: View {
    let session: CompanionSession

    var body: some View {
        CompanionCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(session.displayTitle)
                        .font(.headline)
                        .lineLimit(1)

                    Spacer()

                    CompanionStatusBadge(
                        title: session.phase.description,
                        systemImage: session.needsAttention ? "exclamationmark.triangle.fill" : (session.phase.isActive ? "dot.radiowaves.left.and.right" : "circle.fill"),
                        tone: session.needsAttention ? .warning : (session.phase.isActive ? .active : .neutral)
                    )
                }

                if let lastMessage = session.lastMessage ?? session.previewText {
                    Text(lastMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                HStack(spacing: 8) {
                    Label(session.projectName, systemImage: "folder")
                    Spacer()
                    Text(session.lastActivity, style: .time)
                }
                .font(.caption)
                .foregroundStyle(.tertiary)
            }
        }
    }
}
#endif

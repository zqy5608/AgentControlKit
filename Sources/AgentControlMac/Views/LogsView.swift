import SwiftUI

struct LogsView: View {
    @ObservedObject var model: AgentControlAppModel
    @State private var searchText = ""
    @State private var selectedLevel: RuntimeLogLevelFilter = .all
    @State private var selectedLogID: RuntimeLogEntry.ID?
    @State private var isClearConfirmationPresented = false

    var body: some View {
        let text = model.text

        VStack(spacing: 0) {
            HeaderView(
                title: text.t("日志", "Logs"),
                subtitle: text.t(
                    "\(filteredEntries.count) / \(model.logEntries.count) 条运行日志",
                    "\(filteredEntries.count) / \(model.logEntries.count) runtime logs"
                ),
                systemImage: "doc.text.magnifyingglass"
            ) {
                Button {
                    Task { await model.refreshLogs() }
                } label: {
                    Label(text.t("刷新", "Refresh"), systemImage: "arrow.clockwise")
                }

                Button(role: .destructive) {
                    isClearConfirmationPresented = true
                } label: {
                    Label(text.t("删除缓存", "Clear Cache"), systemImage: "trash")
                }
                .disabled(model.logEntries.isEmpty)
            }
            .padding(24)

            logContent(text: text)
        }
        .task {
            await model.refreshLogs()
            normalizeSelection()
        }
        .onChange(of: selectedLevel) { _ in
            normalizeSelection()
        }
        .onChange(of: searchText) { _ in
            normalizeSelection()
        }
        .onChange(of: model.logEntries.map(\.id)) { _ in
            normalizeSelection()
        }
        .alert(text.t("删除日志缓存？", "Clear log cache?"), isPresented: $isClearConfirmationPresented) {
            Button(text.t("删除缓存", "Clear Cache"), role: .destructive) {
                Task {
                    await model.clearLogCache()
                    selectedLogID = nil
                }
            }
            Button(text.t("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(text.t(
                "这只会清空 Agent Control 的运行日志缓存，不会删除系统日志、Codex 会话文件或已配对设备。",
                "This only clears Agent Control's runtime log cache. It does not delete system logs, Codex session files, or paired devices."
            ))
        }
    }

    @ViewBuilder
    private func logContent(text: AppText) -> some View {
        if model.logEntries.isEmpty {
            EmptyStateView(
                title: text.t("日志缓存已清空", "Log Cache Is Empty"),
                message: text.t("运行 Mac、iPhone 或 Telegram 功能后会重新显示日志。", "Logs will reappear after you use Mac, iPhone, or Telegram features."),
                systemImage: "doc.text"
            )
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        } else {
            VStack(spacing: 12) {
                filterControls

                if filteredEntries.isEmpty {
                    EmptyStateView(
                        title: text.t("没有匹配日志", "No Matching Logs"),
                        message: text.t("调整搜索内容或日志级别过滤后再查看。", "Adjust the search text or log level filter and try again."),
                        systemImage: "line.3.horizontal.decrease.circle"
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    logSplitView(text: text)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
    }

    private var filterControls: some View {
        HStack(spacing: 12) {
            TextField(model.text.t("搜索 source、category、message、detail", "Search source, category, message, detail"), text: $searchText)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 280)

            Picker(model.text.t("级别", "Level"), selection: $selectedLevel) {
                ForEach(RuntimeLogLevelFilter.allCases) { filter in
                    Text(filter.displayName(language: model.appLanguage)).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 460)
        }
    }

    private func logSplitView(text: AppText) -> some View {
        HSplitView {
            Table(filteredEntries, selection: logSelection) {
                TableColumn(text.t("时间", "Time")) { entry in
                    Text(AppFormatters.dateTime.string(from: entry.timestamp))
                        .lineLimit(1)
                }
                .width(min: 120, ideal: 150)

                TableColumn(text.t("级别", "Level")) { entry in
                    LogLevelBadge(level: entry.level, text: text)
                }
                .width(min: 72, ideal: 86)

                TableColumn(text.t("来源", "Source")) { entry in
                    Text(entry.source)
                        .lineLimit(1)
                }
                .width(min: 80, ideal: 100)

                TableColumn(text.t("分类", "Category")) { entry in
                    Text(entry.category)
                        .lineLimit(1)
                }
                .width(min: 86, ideal: 120)

                TableColumn(text.t("信息", "Message")) { entry in
                    Text(entry.message)
                        .lineLimit(2)
                }
            }
            .frame(minWidth: 560)

            LogDetailPane(entry: selectedEntry, text: text)
                .frame(minWidth: 320)
        }
    }

    private var filteredEntries: [RuntimeLogEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return model.logEntries.filter { entry in
            if let level = selectedLevel.level, entry.level != level {
                return false
            }
            guard !query.isEmpty else { return true }
            return entry.source.lowercased().contains(query)
                || entry.category.lowercased().contains(query)
                || entry.message.lowercased().contains(query)
                || entry.detail.lowercased().contains(query)
                || entry.metadata.values.contains { $0.lowercased().contains(query) }
        }
    }

    private var selectedEntry: RuntimeLogEntry? {
        guard let selectedLogID else { return filteredEntries.first }
        return filteredEntries.first { $0.id == selectedLogID } ?? filteredEntries.first
    }

    private var logSelection: Binding<RuntimeLogEntry.ID?> {
        Binding(
            get: { selectedLogID },
            set: { selectedLogID = $0 }
        )
    }

    private func normalizeSelection() {
        guard !filteredEntries.isEmpty else {
            selectedLogID = nil
            return
        }

        if let selectedLogID, filteredEntries.contains(where: { $0.id == selectedLogID }) {
            return
        }

        selectedLogID = filteredEntries.first?.id
    }
}

private enum RuntimeLogLevelFilter: String, CaseIterable, Identifiable {
    case all
    case debug
    case info
    case success
    case warning
    case error

    var id: String { rawValue }

    var level: RuntimeLogLevel? {
        switch self {
        case .all:
            return nil
        case .debug:
            return .debug
        case .info:
            return .info
        case .success:
            return .success
        case .warning:
            return .warning
        case .error:
            return .error
        }
    }

    func displayName(language: AppLanguage) -> String {
        let text = AppText(language: language)
        switch self {
        case .all:
            return text.t("全部", "All")
        case .debug:
            return text.runtimeLogLevelName(.debug)
        case .info:
            return text.runtimeLogLevelName(.info)
        case .success:
            return text.runtimeLogLevelName(.success)
        case .warning:
            return text.runtimeLogLevelName(.warning)
        case .error:
            return text.runtimeLogLevelName(.error)
        }
    }
}

private struct LogLevelBadge: View {
    let level: RuntimeLogLevel
    let text: AppText

    var body: some View {
        Label(text.runtimeLogLevelName(level), systemImage: level.tone.systemImage)
            .font(.caption.weight(.medium))
            .foregroundStyle(level.tone.color)
            .lineLimit(1)
    }
}

private struct LogDetailPane: View {
    let entry: RuntimeLogEntry?
    let text: AppText

    var body: some View {
        GroupBox {
            if let entry {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            LogLevelBadge(level: entry.level, text: text)
                            Text(entry.source)
                                .foregroundStyle(.secondary)
                            Text(entry.category)
                                .foregroundStyle(.secondary)
                            Spacer()
                        }

                        Text(entry.message)
                            .font(.headline)
                            .textSelection(.enabled)

                        if !entry.detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(entry.detail)
                                .font(.system(.body, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
                        }

                        if !entry.metadata.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Metadata")
                                    .font(.headline)
                                ForEach(entry.metadata.sorted(by: { $0.key < $1.key }), id: \.key) { key, value in
                                    HStack(alignment: .top) {
                                        Text(key)
                                            .foregroundStyle(.secondary)
                                            .frame(width: 110, alignment: .leading)
                                        Text(value)
                                            .font(.system(.body, design: .monospaced))
                                            .textSelection(.enabled)
                                    }
                                }
                            }
                        }

                        Text(AppFormatters.dateTime.string(from: entry.timestamp))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }
            } else {
                EmptyStateView(
                    title: text.t("没有日志", "No Logs"),
                    message: text.t("运行 Mac、iPhone 或 Telegram 功能后会在这里显示日志。", "Logs will appear here after you use Mac, iPhone, or Telegram features."),
                    systemImage: "doc.text"
                )
            }
        }
    }
}

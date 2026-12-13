import AgentControlCore
import SwiftUI

struct BackupsView: View {
    @ObservedObject var model: AgentControlAppModel
    @State private var backupTargetEditor: BackupTargetEditorState?
    @State private var isLoadingBackupTargetEditor = false
    @State private var backupScheduleHourText = ""
    @State private var backupScheduleMinuteText = ""
    @FocusState private var focusedBackupScheduleTimeField: BackupScheduleTimeField?

    @ViewBuilder
    var body: some View {
        if let _ = backupTargetEditor {
            backupTargetEditorView
        } else {
            mainBackupsView
        }
    }

    private var mainBackupsView: some View {
        let text = model.text

        return VStack(spacing: 0) {
            HeaderView(
                title: text.t("备份", "Backups"),
                subtitle: text.t("Codex 对话归档", "Codex conversation archive"),
                systemImage: "externaldrive"
            ) {
                HStack(spacing: 8) {
                    Button {
                        Task { await model.backupNowIgnoringAutomationPlan() }
                    } label: {
                        Label(
                            model.isBackupRunning
                                ? text.t("正在备份", "Backing Up")
                                : text.t("立即备份", "Back Up Now"),
                            systemImage: model.isBackupRunning ? "bolt.fill" : "bolt"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.backupFeatureEnabled || model.isBackupRunning)

                    Button {
                        Task { await model.backupAllCodexConversations() }
                    } label: {
                        Label(text.t("备份全部", "Back Up All"), systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.bordered)
                    .disabled(!model.backupFeatureEnabled || model.isBackupRunning)
                }
            }
            .padding(24)

            if model.isBackupRunning {
                backupRunningBanner
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)
            }

            Form {
                Section(text.t("状态", "Status")) {
                    HStack(spacing: 10) {
                        StatusPill(
                            text: model.isBackupRunning
                                ? text.t("备份中", "Backing up")
                                : model.isBackupRestoring
                                    ? text.t("恢复中", "Restoring")
                                : (
                                    model.backupFeatureEnabled
                                        ? text.backupAutomationModeName(model.backupAutomationMode)
                                        : text.t("已关闭", "Off")
                                ),
                            tone: model.isBackupRunning
                                || model.isBackupRestoring
                                ? .warning
                                : (!model.backupFeatureEnabled || model.backupAutomationMode == .off ? .inactive : .running)
                        )
                        Text(model.backupLastSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }

                    Text(model.backupStorageSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Section(text.t("备份功能", "Backup")) {
                    Toggle(isOn: backupFeatureEnabledBinding) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(text.t("启用备份", "Enable Backups"))
                            Text(text.t(
                                "关闭后，手动备份、定时备份和完成/失败条件备份都会停止。",
                                "When off, manual, timed, and completion/failure backups are stopped."
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }

                Section(text.t("保存位置", "Destination")) {
                    LabeledContent(text.t("路径", "Path")) {
                        HStack(spacing: 10) {
                            Text(model.backupDestinationPath)
                                .font(.system(.caption, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                            Button {
                                model.chooseBackupDestination()
                            } label: {
                                Label(text.t("选择", "Choose"), systemImage: "folder")
                            }
                        }
                    }

                    Toggle(text.t("包含原始 JSONL", "Include raw JSONL"), isOn: $model.backupIncludeRawJSONL)
                }
                .disabled(!model.backupFeatureEnabled)

                Section(text.t("自动备份", "Automatic Backup")) {
                    Picker(text.t("模式", "Mode"), selection: backupModeBinding) {
                        ForEach(model.backupAutomationModeOptions) { mode in
                            Text(text.backupAutomationModeName(mode)).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    if model.backupAutomationMode == .interval {
                        LabeledContent(text.t("范围", "Scope")) {
                            Picker(text.t("范围", "Scope"), selection: $model.backupScopeSelection) {
                                ForEach(model.backupScopeOptions) { scope in
                                    Text(text.backupScopeSelectionName(scope)).tag(scope)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 360, alignment: .leading)
                        }

                        switch model.backupScopeSelection {
                        case .all:
                            EmptyView()
                        case .session:
                            LabeledContent(text.t("对话", "Conversation")) {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 8) {
                                        Button {
                                            openBackupTargetEditor(.sessions)
                                        } label: {
                                            Label(
                                                backupSessionSelectionSummary,
                                                systemImage: "list.bullet.rectangle"
                                            )
                                        }
                                        .disabled(isLoadingBackupTargetEditor)

                                        if isLoadingBackupTargetEditor {
                                            ProgressView()
                                                .controlSize(.small)
                                        }
                                    }
                                    .frame(maxWidth: 360, alignment: .leading)

                                    if model.backupScopeSessionIDs.isEmpty {
                                        Text(text.t("未选择对话", "No conversations selected"))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text(backupSessionSelectionDetail)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                }
                            }
                        case .project:
                            LabeledContent(text.t("项目", "Project")) {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 8) {
                                        Button {
                                            openBackupTargetEditor(.projects)
                                        } label: {
                                            Label(
                                                backupProjectSelectionSummary,
                                                systemImage: "list.bullet.rectangle"
                                            )
                                        }
                                        .disabled(isLoadingBackupTargetEditor)

                                        if isLoadingBackupTargetEditor {
                                            ProgressView()
                                                .controlSize(.small)
                                        }
                                    }
                                    .frame(maxWidth: 360, alignment: .leading)

                                    if model.backupScopeProjectPaths.isEmpty {
                                        Text(text.t("未选择项目", "No projects selected"))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text(backupProjectSelectionDetail)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                }
                            }
                        }

                        LabeledContent(text.t("间隔", "Interval")) {
                            HStack(spacing: 10) {
                                Text(text.t("每隔", "Every"))
                                TextField(text.t("间隔", "Interval"), text: $model.backupScheduleIntervalText)
                                    .labelsHidden()
                                    .textFieldStyle(.roundedBorder)
                                    .multilineTextAlignment(.trailing)
                                    .font(.body.monospacedDigit())
                                    .frame(width: 84)
                                    .onSubmit {
                                        model.normalizeBackupScheduleIntervalText()
                                    }

                                Stepper(
                                    text.t("调整间隔", "Adjust interval"),
                                    value: $model.backupScheduleInterval,
                                    in: 1...BackupScheduleParser.maxInterval(for: model.backupScheduleUnit)
                                )
                                .labelsHidden()

                                Text(text.t("单位", "Unit"))
                                Picker(text.t("单位", "Unit"), selection: $model.backupScheduleUnit) {
                                    ForEach(BackupScheduleUnit.allCases) { unit in
                                        Text(unit.title(interval: model.backupScheduleInterval, text: text))
                                            .tag(unit)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .frame(width: 110)
                            }
                        }

                        LabeledContent(text.t("时间", "Time")) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    Picker(text.t("上下午", "Period"), selection: backupScheduleIsPMBinding) {
                                        Text(text.t("上午", "AM")).tag(false)
                                        Text(text.t("下午", "PM")).tag(true)
                                    }
                                    .labelsHidden()
                                    .pickerStyle(.menu)
                                    .frame(width: 84)

                                    TextField(text.t("小时", "Hour"), text: backupScheduleHourTextBinding)
                                        .labelsHidden()
                                        .textFieldStyle(.roundedBorder)
                                        .multilineTextAlignment(.trailing)
                                        .font(.body.monospacedDigit())
                                        .frame(width: 54)
                                        .focused($focusedBackupScheduleTimeField, equals: .hour)
                                        .onSubmit {
                                            commitBackupScheduleTimeText(.hour)
                                        }

                                    Text(":")
                                        .foregroundStyle(.secondary)

                                    TextField(text.t("分钟", "Minute"), text: backupScheduleMinuteTextBinding)
                                        .labelsHidden()
                                        .textFieldStyle(.roundedBorder)
                                        .multilineTextAlignment(.trailing)
                                        .font(.body.monospacedDigit())
                                        .frame(width: 58)
                                        .focused($focusedBackupScheduleTimeField, equals: .minute)
                                        .onSubmit {
                                            commitBackupScheduleTimeText(.minute)
                                        }
                                }
                                .onAppear {
                                    syncBackupScheduleTimeText()
                                }
                                .onChange(of: model.backupScheduleTime) { _ in
                                    syncBackupScheduleTimeTextIfNotEditing()
                                }
                                .onChange(of: focusedBackupScheduleTimeField) { field in
                                    if field == nil {
                                        syncBackupScheduleTimeText()
                                    }
                                }

                                Text(model.backupScheduleStatusText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        switch model.backupScheduleUnit {
                        case .week:
                            LabeledContent(text.t("星期", "Weekday")) {
                                Picker(text.t("星期", "Weekday"), selection: $model.backupScheduleWeekday) {
                                    ForEach(1...7, id: \.self) { weekday in
                                        Text(BackupScheduleParser.weekdayTitle(weekday, text: text))
                                            .tag(weekday)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .frame(maxWidth: 180, alignment: .leading)
                            }
                        case .month:
                            LabeledContent(text.t("日期", "Day")) {
                                Picker(text.t("日期", "Day"), selection: $model.backupScheduleMonthDay) {
                                    ForEach(1...31, id: \.self) { day in
                                        Text(text.t("\(day) 日", "Day \(day)"))
                                            .tag(day)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .frame(maxWidth: 180, alignment: .leading)
                            }
                        case .year:
                            LabeledContent(text.t("日期", "Date")) {
                                DatePicker(
                                    text.t("日期", "Date"),
                                    selection: $model.backupScheduleTime,
                                    displayedComponents: [.date]
                                )
                                .labelsHidden()
                                .frame(maxWidth: 220, alignment: .leading)
                            }
                        case .minute, .hour, .day:
                            EmptyView()
                        }
                    }
                }
                .disabled(!model.backupFeatureEnabled)

                Section(text.t("保留策略", "Retention")) {
                    Toggle(text.t("自动清理旧备份", "Automatically clean up old backups"), isOn: $model.backupRetentionEnabled)

                    LabeledContent(text.t("保留天数", "Keep Days")) {
                        HStack(spacing: 10) {
                            TextField(text.t("天数", "Days"), value: $model.backupRetentionDays, format: .number)
                                .labelsHidden()
                                .textFieldStyle(.roundedBorder)
                                .multilineTextAlignment(.trailing)
                                .font(.body.monospacedDigit())
                                .frame(width: 84)
                            Stepper(
                                text.t("调整保留天数", "Adjust retention days"),
                                value: $model.backupRetentionDays,
                                in: 1...3_650
                            )
                            .labelsHidden()
                            Text(text.t("天", "days"))
                        }
                    }

                    LabeledContent(text.t("每个对话", "Per Conversation")) {
                        HStack(spacing: 10) {
                            TextField(
                                text.t("份数", "Count"),
                                value: $model.backupRetentionMaxSessionSnapshots,
                                format: .number
                            )
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .font(.body.monospacedDigit())
                            .frame(width: 84)
                            Stepper(
                                text.t("调整对话备份点上限", "Adjust conversation snapshot limit"),
                                value: $model.backupRetentionMaxSessionSnapshots,
                                in: 1...1_000
                            )
                            .labelsHidden()
                            Text(text.t("个备份点", "snapshots"))
                        }
                    }

                    LabeledContent(text.t("每个项目", "Per Project")) {
                        HStack(spacing: 10) {
                            TextField(
                                text.t("份数", "Count"),
                                value: $model.backupRetentionMaxProjectSnapshots,
                                format: .number
                            )
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .font(.body.monospacedDigit())
                            .frame(width: 84)
                            Stepper(
                                text.t("调整项目备份点上限", "Adjust project snapshot limit"),
                                value: $model.backupRetentionMaxProjectSnapshots,
                                in: 1...1_000
                            )
                            .labelsHidden()
                            Text(text.t("个备份点", "snapshots"))
                        }
                    }

                    LabeledContent(text.t("全部备份", "All Backups")) {
                        HStack(spacing: 10) {
                            TextField(
                                text.t("份数", "Count"),
                                value: $model.backupRetentionMaxAllSnapshots,
                                format: .number
                            )
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .font(.body.monospacedDigit())
                            .frame(width: 84)
                            Stepper(
                                text.t("调整全部备份点上限", "Adjust all snapshot limit"),
                                value: $model.backupRetentionMaxAllSnapshots,
                                in: 1...1_000
                            )
                            .labelsHidden()
                            Text(text.t("个备份点", "snapshots"))
                        }
                    }

                    LabeledContent(text.t("容量上限", "Size Limit")) {
                        HStack(spacing: 10) {
                            TextField(
                                text.t("GB", "GB"),
                                value: $model.backupRetentionMaxSizeGB,
                                format: .number
                            )
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .font(.body.monospacedDigit())
                            .frame(width: 84)
                            Stepper(
                                text.t("调整容量上限", "Adjust size limit"),
                                value: $model.backupRetentionMaxSizeGB,
                                in: 0...10_240
                            )
                            .labelsHidden()
                            Text("GB")
                            Text(text.t("0 表示不限制", "0 means unlimited"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 10) {
                        Button {
                            Task { await model.pruneBackupStorage(dryRun: true) }
                        } label: {
                            Label(text.t("试算清理", "Dry Run"), systemImage: "doc.text.magnifyingglass")
                        }
                        .disabled(model.isBackupPruning)

                        Button(role: .destructive) {
                            Task { await model.pruneBackupStorage(dryRun: false) }
                        } label: {
                            Label(text.t("立即清理", "Clean Now"), systemImage: "trash")
                        }
                        .disabled(model.isBackupPruning)

                        if model.isBackupPruning {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                }

                Section(text.t("备份点", "Snapshots")) {
                    if model.backupSnapshotSummaries.isEmpty {
                        Text(text.t("暂无备份点。", "No snapshots yet."))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(model.backupSnapshotSummaries.prefix(5))) { snapshot in
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(snapshot.generatedAt.formatted(date: .numeric, time: .shortened))
                                    HStack(spacing: 6) {
                                        Text(snapshot.scope)
                                        Text("·")
                                        Text(text.t("\(snapshot.sessionCount) 个对话", "\(snapshot.sessionCount) sessions"))
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    Text(snapshot.snapshotPath)
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .textSelection(.enabled)
                                }
                                Spacer(minLength: 12)
                                Button {
                                    Task { await model.restoreBackupSnapshot(snapshot) }
                                } label: {
                                    Label(text.t("恢复", "Restore"), systemImage: "arrow.counterclockwise")
                                }
                                .disabled(model.isBackupRunning || model.isBackupPruning || model.isBackupRestoring)
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    Button {
                        Task { await model.refreshBackupStorageStats() }
                    } label: {
                        Label(text.t("刷新备份点", "Refresh Snapshots"), systemImage: "arrow.clockwise")
                    }
                }
            }
            .formStyle(.grouped)
            .padding(.horizontal, 18)
            .padding(.bottom, 18)
            .task {
                await model.refreshBackupStorageStats()
            }
        }
    }

    private var backupRunningBanner: some View {
        let text = model.text

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(text.t("正在备份", "Backing Up"))
                    .font(.headline)
            }

            ProgressView()
                .progressViewStyle(.linear)

            Text(text.t(
                "正在备份 Codex 对话，请稍候。首次备份或大对话较多时可能需要几分钟，完成后状态会自动更新。",
                "Backing up Codex conversations. First backups or large conversations can take a few minutes; the status updates automatically when finished."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private var backupTargetEditorView: some View {
        let text = model.text

        return VStack(spacing: 0) {
            HeaderView(
                title: backupTargetEditorTitle,
                subtitle: backupTargetEditorSubtitle,
                systemImage: backupTargetEditorIcon
            ) {
                HStack(spacing: 8) {
                    Button {
                        backupTargetEditor = nil
                    } label: {
                        Label(text.t("返回", "Back"), systemImage: "chevron.left")
                    }

                    Button {
                        saveBackupTargetEditor()
                    } label: {
                        Label(text.t("保存", "Save"), systemImage: "checkmark")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(24)

            Divider()

            backupTargetEditorContent
        }
    }

    @ViewBuilder
    private var backupTargetEditorContent: some View {
        let text = model.text

        if let editor = backupTargetEditor {
            switch editor.kind {
            case .sessions:
                if model.backupSessionScopeOptions.isEmpty {
                    EmptyStateView(
                        title: text.t("暂无可选对话", "No conversations available"),
                        message: text.t("当前没有可用于备份范围的 Codex 对话。", "There are no Codex conversations available for this backup scope."),
                        systemImage: "bubble.left.and.bubble.right"
                    )
                } else {
                    List {
                        ForEach(model.backupSessionScopeOptions) { session in
                            Toggle(isOn: backupTargetSelectionBinding(session.id)) {
                                BackupTargetSelectionRow(
                                    title: sessionBackupTitle(session),
                                    detail: session.cwd
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 18)
                }
            case .projects:
                if model.backupProjectScopeOptions.isEmpty {
                    EmptyStateView(
                        title: text.t("暂无可选项目", "No projects available"),
                        message: text.t("当前没有可用于备份范围的 Codex 项目。", "There are no Codex projects available for this backup scope."),
                        systemImage: "folder"
                    )
                } else {
                    List {
                        ForEach(model.backupProjectScopeOptions) { option in
                            Toggle(isOn: backupTargetSelectionBinding(option.path)) {
                                BackupTargetSelectionRow(
                                    title: option.displayName,
                                    detail: option.path
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 18)
                }
            }
        }
    }

    private var backupModeBinding: Binding<AgentControlBackupAutomationMode> {
        Binding {
            model.backupAutomationMode
        } set: { mode in
            Task { await model.setBackupAutomationMode(mode) }
        }
    }

    private var backupFeatureEnabledBinding: Binding<Bool> {
        Binding {
            model.backupFeatureEnabled
        } set: { isEnabled in
            Task { await model.setBackupFeatureEnabled(isEnabled) }
        }
    }

    private var backupSessionSelectionSummary: String {
        let count = model.backupScopeSessionIDs.count
        if count == 0 {
            return model.text.t("选择对话", "Choose conversations")
        }
        if count == 1,
           let id = model.backupScopeSessionIDs.first,
           let session = model.backupSessionScopeOptions.first(where: { $0.id == id }) {
            return sessionBackupTitle(session)
        }
        return model.text.t("已选 \(count) 个对话", "\(count) conversations selected")
    }

    private var backupSessionSelectionDetail: String {
        let selectedIDs = model.backupScopeSessionIDs.sorted()
        let knownTitles = selectedIDs.compactMap { id in
            model.backupSessionScopeOptions.first { $0.id == id }.map(sessionBackupTitle)
        }
        let knownIDs = Set(model.backupSessionScopeOptions.map(\.id))
        let missingIDs = selectedIDs.filter { !knownIDs.contains($0) }
        return (knownTitles + missingIDs).joined(separator: ", ")
    }

    private var backupProjectSelectionSummary: String {
        let count = model.backupScopeProjectPaths.count
        if count == 0 {
            return model.text.t("选择项目", "Choose projects")
        }
        if count == 1,
           let path = model.backupScopeProjectPaths.first,
           let project = model.backupProjectScopeOptions.first(where: { $0.path == path }) {
            return project.displayName
        }
        return model.text.t("已选 \(count) 个项目", "\(count) projects selected")
    }

    private var backupProjectSelectionDetail: String {
        model.backupScopeProjectPaths.sorted().joined(separator: ", ")
    }

    private var backupTargetEditorTitle: String {
        let text = model.text
        switch backupTargetEditor?.kind {
        case .sessions:
            return text.t("选择对话", "Choose Conversations")
        case .projects:
            return text.t("选择项目", "Choose Projects")
        case nil:
            return text.t("选择备份范围", "Choose Backup Scope")
        }
    }

    private var backupTargetEditorSubtitle: String {
        let text = model.text
        let count = backupTargetEditor?.selectedValues.count ?? 0
        switch backupTargetEditor?.kind {
        case .sessions:
            return text.t("已选 \(count) 个对话", "\(count) conversations selected")
        case .projects:
            return text.t("已选 \(count) 个项目", "\(count) projects selected")
        case nil:
            return text.t("多选备份目标", "Select backup targets")
        }
    }

    private var backupTargetEditorIcon: String {
        switch backupTargetEditor?.kind {
        case .sessions:
            return "bubble.left.and.bubble.right"
        case .projects:
            return "folder"
        case nil:
            return "checklist"
        }
    }

    private func openBackupTargetEditor(_ kind: BackupTargetEditorKind) {
        isLoadingBackupTargetEditor = true
        Task { @MainActor in
            await model.refresh()
            backupTargetEditor = BackupTargetEditorState(
                kind: kind,
                selectedValues: kind == .sessions
                    ? model.backupScopeSessionIDs
                    : model.backupScopeProjectPaths
            )
            isLoadingBackupTargetEditor = false
        }
    }

    private func saveBackupTargetEditor() {
        guard let editor = backupTargetEditor else { return }
        switch editor.kind {
        case .sessions:
            model.backupScopeSessionIDs = editor.selectedValues
        case .projects:
            model.backupScopeProjectPaths = editor.selectedValues
        }
        backupTargetEditor = nil
    }

    private func backupTargetSelectionBinding(_ value: String) -> Binding<Bool> {
        Binding {
            backupTargetEditor?.selectedValues.contains(value) == true
        } set: { isSelected in
            guard var editor = backupTargetEditor else { return }
            if isSelected {
                editor.selectedValues.insert(value)
            } else {
                editor.selectedValues.remove(value)
            }
            backupTargetEditor = editor
        }
    }

    private var backupScheduleIsPMBinding: Binding<Bool> {
        Binding {
            Calendar.current.component(.hour, from: model.backupScheduleTime) >= 12
        } set: { isPM in
            updateBackupScheduleTime(
                hour12: backupScheduleHour12,
                isPM: isPM,
                minute: backupScheduleMinute
            )
        }
    }

    private var backupScheduleHourTextBinding: Binding<String> {
        Binding {
            if focusedBackupScheduleTimeField == .hour {
                return backupScheduleHourText
            }
            return backupScheduleHourText.isEmpty ? "\(backupScheduleHour12)" : backupScheduleHourText
        } set: { value in
            updateBackupScheduleHourText(value)
        }
    }

    private var backupScheduleMinuteTextBinding: Binding<String> {
        Binding {
            if focusedBackupScheduleTimeField == .minute {
                return backupScheduleMinuteText
            }
            return backupScheduleMinuteText.isEmpty ? minuteTitle(backupScheduleMinute) : backupScheduleMinuteText
        } set: { value in
            updateBackupScheduleMinuteText(value)
        }
    }

    private var backupScheduleHour12: Int {
        let hour = Calendar.current.component(.hour, from: model.backupScheduleTime)
        let hour12 = hour % 12
        return hour12 == 0 ? 12 : hour12
    }

    private var backupScheduleMinute: Int {
        Calendar.current.component(.minute, from: model.backupScheduleTime)
    }

    private func updateBackupScheduleHourText(_ value: String) {
        let sanitized = sanitizedNumericText(value, maxLength: 2)
        backupScheduleHourText = sanitized
        guard let hour = Int(sanitized), (1...12).contains(hour) else { return }
        updateBackupScheduleTime(
            hour12: hour,
            isPM: Calendar.current.component(.hour, from: model.backupScheduleTime) >= 12,
            minute: backupScheduleMinute
        )
    }

    private func updateBackupScheduleMinuteText(_ value: String) {
        let sanitized = sanitizedNumericText(value, maxLength: 2)
        backupScheduleMinuteText = sanitized
        guard let minute = Int(sanitized), (0...59).contains(minute) else { return }
        updateBackupScheduleTime(
            hour12: backupScheduleHour12,
            isPM: Calendar.current.component(.hour, from: model.backupScheduleTime) >= 12,
            minute: minute
        )
    }

    private func commitBackupScheduleTimeText(_ field: BackupScheduleTimeField) {
        switch field {
        case .hour:
            guard let hour = Int(backupScheduleHourText), (1...12).contains(hour) else {
                syncBackupScheduleTimeText()
                return
            }
            updateBackupScheduleTime(
                hour12: hour,
                isPM: Calendar.current.component(.hour, from: model.backupScheduleTime) >= 12,
                minute: backupScheduleMinute
            )
        case .minute:
            guard let minute = Int(backupScheduleMinuteText), (0...59).contains(minute) else {
                syncBackupScheduleTimeText()
                return
            }
            updateBackupScheduleTime(
                hour12: backupScheduleHour12,
                isPM: Calendar.current.component(.hour, from: model.backupScheduleTime) >= 12,
                minute: minute
            )
        }
        syncBackupScheduleTimeText()
    }

    private func syncBackupScheduleTimeTextIfNotEditing() {
        guard focusedBackupScheduleTimeField == nil else { return }
        syncBackupScheduleTimeText()
    }

    private func syncBackupScheduleTimeText() {
        backupScheduleHourText = "\(backupScheduleHour12)"
        backupScheduleMinuteText = minuteTitle(backupScheduleMinute)
    }

    private func sanitizedNumericText(_ value: String, maxLength: Int) -> String {
        let digits = value.filter(\.isNumber)
        return String(digits.prefix(maxLength))
    }

    private func updateBackupScheduleTime(hour12: Int, isPM: Bool, minute: Int) {
        let calendar = Calendar.current
        let normalizedHour = min(max(hour12, 1), 12)
        let hour24: Int
        if normalizedHour == 12 {
            hour24 = isPM ? 12 : 0
        } else {
            hour24 = isPM ? normalizedHour + 12 : normalizedHour
        }

        var components = calendar.dateComponents([.year, .month, .day], from: model.backupScheduleTime)
        components.hour = hour24
        components.minute = min(max(minute, 0), 59)
        components.second = 0
        components.nanosecond = 0
        if let date = calendar.date(from: components) {
            model.backupScheduleTime = date
        }
    }

    private func minuteTitle(_ minute: Int) -> String {
        minute < 10 ? "0\(minute)" : "\(minute)"
    }

    private func sessionBackupTitle(_ session: AgentSession) -> String {
        let title = session.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = title.isEmpty ? model.text.t("未命名对话", "Untitled conversation") : title
        let idSuffix = session.id.suffix(8)
        return "\(resolvedTitle) · \(idSuffix)"
    }
}

private enum BackupTargetEditorKind {
    case sessions
    case projects
}

private enum BackupScheduleTimeField: Hashable {
    case hour
    case minute
}

private struct BackupTargetEditorState {
    let kind: BackupTargetEditorKind
    var selectedValues: Set<String>
}

private struct BackupTargetSelectionRow: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .lineLimit(1)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.vertical, 3)
    }
}

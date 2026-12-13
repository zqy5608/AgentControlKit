import AgentControlCore
import Foundation

public struct TelegramControlStatus: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case stopped
        case starting
        case running
        case failed
    }

    public let state: State
    public let botUsername: String?
    public let message: String

    public var isRunning: Bool {
        switch state {
        case .running, .starting:
            return true
        case .failed:
            return message.localizedCaseInsensitiveContains("retrying")
        case .stopped:
            return false
        }
    }

    public static let stopped = TelegramControlStatus(state: .stopped, botUsername: nil, message: "Stopped")

    public static func failed(message: String, botUsername: String? = nil) -> TelegramControlStatus {
        TelegramControlStatus(state: .failed, botUsername: botUsername, message: message)
    }
}

public struct TelegramNotificationDelivery: Equatable, Sendable {
    public let userID: String
    public let chatID: Int64
    public let didSend: Bool
    public let wasSkipped: Bool
    public let errorMessage: String?

    public init(
        userID: String,
        chatID: Int64,
        didSend: Bool,
        wasSkipped: Bool = false,
        errorMessage: String? = nil
    ) {
        self.userID = userID
        self.chatID = chatID
        self.didSend = didSend
        self.wasSkipped = wasSkipped
        self.errorMessage = errorMessage
    }
}

public final class TelegramControlService: @unchecked Sendable {
    public private(set) var status: TelegramControlStatus = .stopped

    private let token: String
    private let allowedUserIDsProvider: () -> [String]
    private let backend: AgentControlBackend
    private let apiBaseURL: URL
    private let transport: any TelegramHTTPTransport
    private let offsetStore: TelegramUpdateOffsetStore
    private let subscriptionStore: TelegramSubscriptionStore
    private let attachmentDownloader: TelegramAttachmentDownloader
    private let messageLanguageProvider: () -> TelegramMessageLanguage
    private let directReplyTracker = TelegramDirectReplyTracker()
    private var formatter: TelegramMessageFormatter {
        TelegramMessageFormatter(language: messageLanguageProvider())
    }
    private var router: TelegramCommandRouter {
        TelegramCommandRouter(
            backend: backend,
            formatter: formatter,
            subscriptionStore: subscriptionStore
        )
    }
    private var allowedUserIDs: [String] {
        allowedUserIDsProvider()
    }
    private var pollingTask: Task<Void, Never>?

    public convenience init(
        token: String,
        allowedUserIDs: [String],
        backend: AgentControlBackend,
        apiBaseURL: URL = URL(string: "https://api.telegram.org")!,
        transport: any TelegramHTTPTransport = URLSessionTelegramTransport(),
        offsetStore: TelegramUpdateOffsetStore = TelegramUpdateOffsetStore(),
        subscriptionStore: TelegramSubscriptionStore = TelegramSubscriptionStore(),
        attachmentDownloader: TelegramAttachmentDownloader = TelegramAttachmentDownloader(),
        messageLanguageProvider: @escaping () -> TelegramMessageLanguage = { .english }
    ) {
        self.init(
            token: token,
            allowedUserIDsProvider: { allowedUserIDs },
            backend: backend,
            apiBaseURL: apiBaseURL,
            transport: transport,
            offsetStore: offsetStore,
            subscriptionStore: subscriptionStore,
            attachmentDownloader: attachmentDownloader,
            messageLanguageProvider: messageLanguageProvider
        )
    }

    public init(
        token: String,
        allowedUserIDsProvider: @escaping () -> [String],
        backend: AgentControlBackend,
        apiBaseURL: URL = URL(string: "https://api.telegram.org")!,
        transport: any TelegramHTTPTransport = URLSessionTelegramTransport(),
        offsetStore: TelegramUpdateOffsetStore = TelegramUpdateOffsetStore(),
        subscriptionStore: TelegramSubscriptionStore = TelegramSubscriptionStore(),
        attachmentDownloader: TelegramAttachmentDownloader = TelegramAttachmentDownloader(),
        messageLanguageProvider: @escaping () -> TelegramMessageLanguage = { .english }
    ) {
        self.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        self.allowedUserIDsProvider = allowedUserIDsProvider
        self.backend = backend
        self.apiBaseURL = apiBaseURL
        self.transport = transport
        self.offsetStore = offsetStore
        self.subscriptionStore = subscriptionStore
        self.attachmentDownloader = attachmentDownloader
        self.messageLanguageProvider = messageLanguageProvider
    }

    public func start() {
        guard pollingTask == nil else { return }
        guard !token.isEmpty else {
            status = TelegramControlStatus(state: .failed, botUsername: nil, message: "Missing Telegram bot token")
            return
        }

        status = TelegramControlStatus(state: .starting, botUsername: nil, message: "Connecting to Telegram")
        pollingTask = Task { [weak self] in
            await self?.runPolling()
        }
    }

    public func stop() {
        pollingTask?.cancel()
        pollingTask = nil
        status = .stopped
    }

    @discardableResult
    public func notify(
        kind: TelegramNotificationKind,
        session: AgentSession,
        disableNotification: Bool = false
    ) async -> [TelegramNotificationDelivery] {
        let api = TelegramBotAPI(token: token, baseURL: apiBaseURL, transport: transport)
        let recipients = subscriptionStore.recipients(for: session, allowedUserIDs: allowedUserIDs)
        guard !recipients.isEmpty else { return [] }
        let text = formatter.notification(kind: kind, session: session)
        var deliveries: [TelegramNotificationDelivery] = []
        for recipient in recipients {
            deliveries.append(await deliverNotification(
                text: text,
                recipient: recipient,
                kind: kind,
                session: session,
                disableNotification: disableNotification,
                api: api
            ))
        }
        return deliveries
    }

    private func deliverNotification(
        text: String,
        recipient: TelegramSubscription,
        kind: TelegramNotificationKind,
        session: AgentSession,
        disableNotification: Bool,
        api: TelegramBotAPI
    ) async -> TelegramNotificationDelivery {
        if await directReplyTracker.shouldSuppress(kind: kind, session: session, chatID: recipient.chatID) {
            return TelegramNotificationDelivery(
                userID: recipient.userID,
                chatID: recipient.chatID,
                didSend: false,
                wasSkipped: true
            )
        }

        do {
            try await api.sendMessage(
                chatID: recipient.chatID,
                text: text,
                disableNotification: disableNotification
            )
            return TelegramNotificationDelivery(userID: recipient.userID, chatID: recipient.chatID, didSend: true)
        } catch {
            return TelegramNotificationDelivery(
                userID: recipient.userID,
                chatID: recipient.chatID,
                didSend: false,
                errorMessage: error.localizedDescription
            )
        }
    }

    private func runPolling() async {
        let api = TelegramBotAPI(token: token, baseURL: apiBaseURL, transport: transport)
        var currentBotUsername: String?

        do {
            let bot = try await api.getMe()
            currentBotUsername = bot.username
            status = TelegramControlStatus(
                state: .running,
                botUsername: bot.username,
                message: bot.username.map { "Connected @\($0)" } ?? "Connected Telegram Bot"
            )
            try? await api.setMyCommands(TelegramBotMenu.commands)
            try await api.deleteWebhook(dropPendingUpdates: false)
        } catch {
            status = TelegramControlStatus(
                state: .failed,
                botUsername: currentBotUsername,
                message: error.localizedDescription
            )
            pollingTask = nil
            return
        }

        var nextOffset = offsetStore.loadLastUpdateID().map { $0 + 1 }
        var retryDelay: UInt64 = 1

        while !Task.isCancelled {
            do {
                let updates = try await api.getUpdates(offset: nextOffset, timeout: 25)
                retryDelay = 1

                for update in updates {
                    guard !Task.isCancelled else { return }
                    await handle(update: update, api: api)
                    offsetStore.saveLastUpdateID(update.updateID)
                    nextOffset = update.updateID + 1
                }

                status = TelegramControlStatus(
                    state: .running,
                    botUsername: currentBotUsername,
                    message: currentBotUsername.map { "Connected @\($0)" } ?? "Connected Telegram Bot"
                )
            } catch {
                if shouldStopPolling(for: error) {
                    status = TelegramControlStatus(
                        state: .failed,
                        botUsername: currentBotUsername,
                        message: error.localizedDescription
                    )
                    pollingTask = nil
                    return
                }
                status = TelegramControlStatus(
                    state: .failed,
                    botUsername: currentBotUsername,
                    message: retryMessage(for: error, retryDelay: retryDelay)
                )
                try? await Task.sleep(nanoseconds: retryDelay * 1_000_000_000)
                retryDelay = min(retryDelay * 2, 60)
            }
        }
    }

    private func handle(update: TelegramUpdate, api: TelegramBotAPI) async {
        guard let message = update.message else {
            if let callbackQuery = update.callbackQuery {
                await handle(callbackQuery: callbackQuery, api: api)
            }
            return
        }

        guard message.chat.type == "private" else {
            return
        }

        let promptText = message.promptText
        let command = TelegramCommand(promptText)
        if command?.name == "id" {
            if let userID = message.from?.id {
                subscriptionStore.registerPrivateChat(userID: String(userID), chatID: message.chat.id)
                await sendText(formatter.userIDHelp(userID: userID), chatID: message.chat.id, api: api)
            }
            return
        }

        let policy = TelegramAccessPolicy(allowedUserIDs: allowedUserIDs)
        guard policy.isAllowed(message) else {
            await sendText(formatter.unauthorized(userID: message.from?.id), chatID: message.chat.id, api: api)
            return
        }

        guard let userID = message.from?.id else {
            await sendText(formatter.unauthorized(userID: nil), chatID: message.chat.id, api: api)
            return
        }

        let sender = TelegramCommandSender(userID: String(userID), chatID: message.chat.id)
        subscriptionStore.registerPrivateChat(userID: sender.userID, chatID: sender.chatID)

        if command?.name == "new" {
            await handleNewSession(command: command, message: message, sender: sender, api: api)
            return
        }

        if command?.name == "continue" {
            await handleContinue(command: command, message: message, sender: sender, api: api)
            return
        }

        if command == nil,
           let prompt = promptText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !prompt.isEmpty {
            await handleBoundPlainText(prompt: prompt, message: message, sender: sender, api: api)
            return
        }

        let response = await router.formattedResponse(for: command, sender: sender)
        let replyMarkup = await sessionSubscriptionMarkup(for: command, sender: sender)
        await sendText(
            response.text,
            chatID: message.chat.id,
            api: api,
            parseMode: response.parseMode,
            replyMarkup: replyMarkup
        )
    }

    private func handle(callbackQuery: TelegramCallbackQuery, api: TelegramBotAPI) async {
        guard let message = callbackQuery.message, message.chat.type == "private" else {
            try? await api.answerCallbackQuery(callbackQueryID: callbackQuery.id, text: formatter.usePrivateChat())
            return
        }

        let policy = TelegramAccessPolicy(allowedUserIDs: allowedUserIDs)
        guard policy.allowedUserIDs.contains(String(callbackQuery.from.id)) else {
            try? await api.answerCallbackQuery(
                callbackQueryID: callbackQuery.id,
                text: formatter.unauthorized(userID: callbackQuery.from.id),
                showAlert: true
            )
            return
        }

        let sender = TelegramCommandSender(userID: String(callbackQuery.from.id), chatID: message.chat.id)
        subscriptionStore.registerPrivateChat(userID: sender.userID, chatID: sender.chatID)

        guard let callback = TelegramSubscriptionCallback(callbackQuery.data) else {
            try? await api.answerCallbackQuery(callbackQueryID: callbackQuery.id, text: formatter.unknownSubscriptionAction())
            return
        }

        let confirmation = await applySubscriptionCallback(callback, sender: sender)
        try? await api.answerCallbackQuery(callbackQueryID: callbackQuery.id, text: confirmation)
    }

    private func applySubscriptionCallback(
        _ callback: TelegramSubscriptionCallback,
        sender: TelegramCommandSender
    ) async -> String {
        switch callback {
        case .watchSession(let sessionID):
            guard let session = await router.resolveSession(argument: sessionID) else { return formatter.sessionNotFound() }
            subscriptionStore.watchSession(userID: sender.userID, chatID: sender.chatID, sessionID: session.id)
            return formatter.subscribedToSession(session)
        case .unwatchSession(let sessionID):
            guard let session = await router.resolveSession(argument: sessionID) else { return formatter.sessionNotFound() }
            subscriptionStore.unwatchSession(userID: sender.userID, chatID: sender.chatID, sessionID: session.id)
            return formatter.sessionSubscriptionCancelled()
        case .watchProject(let sessionID):
            guard let session = await router.resolveSession(argument: sessionID) else { return formatter.sessionNotFound() }
            subscriptionStore.watchProject(
                userID: sender.userID,
                chatID: sender.chatID,
                projectID: TelegramSubscriptionStore.projectID(for: session)
            )
            return formatter.subscribedToProject(session.projectName)
        case .unwatchProject(let sessionID):
            guard let session = await router.resolveSession(argument: sessionID) else { return formatter.sessionNotFound() }
            subscriptionStore.unwatchProject(
                userID: sender.userID,
                chatID: sender.chatID,
                projectID: TelegramSubscriptionStore.projectID(for: session)
            )
            return formatter.projectSubscriptionCancelled()
        }
    }

    private func sessionSubscriptionMarkup(
        for command: TelegramCommand?,
        sender: TelegramCommandSender
    ) async -> TelegramInlineKeyboardMarkup? {
        guard command?.name == "session", let arguments = command?.arguments else { return nil }
        guard let session = await router.resolveSession(argument: arguments) else { return nil }
        return formatter.sessionSubscriptionKeyboard(
            session: session,
            subscription: subscriptionStore.subscription(for: sender.userID)
        )
    }

    private func handleNewSession(
        command: TelegramCommand?,
        message: TelegramMessage,
        sender: TelegramCommandSender,
        api: TelegramBotAPI
    ) async {
        let prompt = command?.arguments.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !prompt.isEmpty else {
            await sendText(formatter.newSessionUsage(), chatID: sender.chatID, api: api)
            return
        }

        do {
            try? await api.sendChatAction(chatID: sender.chatID)
            let attachments = try await attachmentDownloader.attachments(from: message, api: api)
            let cwd = await defaultWorkspacePath(for: sender)
            await startNewPrompt(
                prompt,
                attachments: attachments,
                cwd: cwd,
                sender: sender,
                api: api
            )
        } catch {
            await sendText(error.localizedDescription, chatID: sender.chatID, api: api)
        }
    }

    private func handleContinue(
        command: TelegramCommand?,
        message: TelegramMessage,
        sender: TelegramCommandSender,
        api: TelegramBotAPI
    ) async {
        let arguments = command?.arguments ?? ""
        let parsed = TelegramContinueCommand(arguments)
        let subscription = subscriptionStore.subscription(for: sender.userID)

        let sessionArgument: String?
        let prompt: String
        if let parsed {
            sessionArgument = parsed.sessionArgument
            prompt = parsed.prompt
        } else if let activeSessionID = subscription?.activeSessionID, !arguments.isEmpty {
            sessionArgument = activeSessionID
            prompt = arguments
        } else {
            await sendText(formatter.continueUsage(), chatID: sender.chatID, api: api)
            return
        }

        guard let sessionID = sessionArgument,
              let session = await router.resolveSession(argument: sessionID) else {
            await sendText(formatter.sessionNotFound(), chatID: sender.chatID, api: api)
            return
        }

        await submitPromptFromMessage(prompt, message: message, session: session, sender: sender, api: api)
    }

    private func handleBoundPlainText(
        prompt: String,
        message: TelegramMessage,
        sender: TelegramCommandSender,
        api: TelegramBotAPI
    ) async {
        guard let activeSessionID = subscriptionStore.subscription(for: sender.userID)?.activeSessionID,
              let session = await router.resolveSession(argument: activeSessionID) else {
            await sendText(
                formatter.bindFirstUsage(),
                chatID: sender.chatID,
                api: api
            )
            return
        }

        await submitPromptFromMessage(prompt, message: message, session: session, sender: sender, api: api)
    }

    private func submitPromptFromMessage(
        _ prompt: String,
        message: TelegramMessage,
        session: AgentSession,
        sender: TelegramCommandSender,
        api: TelegramBotAPI
    ) async {
        do {
            try? await api.sendChatAction(chatID: sender.chatID)
            let attachments = try await attachmentDownloader.attachments(from: message, api: api)
            await submitPrompt(
                prompt,
                attachments: attachments,
                session: session,
                sender: sender,
                api: api
            )
        } catch {
            await sendText(error.localizedDescription, chatID: sender.chatID, api: api)
        }
    }

    private func startNewPrompt(
        _ prompt: String,
        attachments: [AgentInputAttachment],
        cwd: String,
        sender: TelegramCommandSender,
        api: TelegramBotAPI
    ) async {
        let text = promptWithAttachments(prompt, attachments: attachments)

        do {
            let session = try await backend.startSession(AgentStartSessionRequest(
                cwd: cwd,
                prompt: text,
                provider: .codex
            ))
            subscriptionStore.bindActiveSession(userID: sender.userID, chatID: sender.chatID, sessionID: session.id)
            await directReplyTracker.begin(sessionID: session.id, chatID: sender.chatID)
            Task { [weak self] in
                await self?.deliverDirectReply(
                    sessionID: session.id,
                    submittedAt: session.lastActivity,
                    chatID: sender.chatID,
                    api: api
                )
            }
        } catch {
            await sendText(error.localizedDescription, chatID: sender.chatID, api: api)
        }
    }

    private func submitPrompt(
        _ prompt: String,
        attachments: [AgentInputAttachment],
        session: AgentSession,
        sender: TelegramCommandSender,
        api: TelegramBotAPI
    ) async {
        await directReplyTracker.begin(sessionID: session.id, chatID: sender.chatID)

        do {
            let updated = try await backend.sendMessage(
                sessionID: session.id,
                request: AgentSessionMessageRequest(
                    text: prompt,
                    attachments: attachments
                )
            )
            subscriptionStore.bindActiveSession(userID: sender.userID, chatID: sender.chatID, sessionID: updated.id)
            Task { [weak self] in
                await self?.deliverDirectReply(
                    sessionID: updated.id,
                    submittedAt: updated.lastActivity,
                    chatID: sender.chatID,
                    api: api
                )
            }
        } catch {
            await directReplyTracker.finish(sessionID: session.id, chatID: sender.chatID)
            await sendText(error.localizedDescription, chatID: sender.chatID, api: api)
        }
    }

    private func deliverDirectReply(
        sessionID: String,
        submittedAt: Date,
        chatID: Int64,
        api: TelegramBotAPI
    ) async {
        for attempt in 0..<180 {
            if Task.isCancelled {
                await directReplyTracker.finish(sessionID: sessionID, chatID: chatID)
                return
            }

            if attempt % 5 == 0 {
                try? await api.sendChatAction(chatID: chatID)
            }

            if let session = try? await backend.session(id: sessionID) {
                if session.lastActivity > submittedAt,
                   session.failureMarker != nil || session.failureMessage != nil {
                    await directReplyTracker.markDelivered(kind: .failed, session: session, chatID: chatID)
                    await directReplyTracker.finish(sessionID: sessionID, chatID: chatID)
                    await sendText(formatter.notification(kind: .failed, session: session), chatID: chatID, api: api)
                    return
                }

                if session.hasCompletedAssistantReply,
                   !session.phase.isActive,
                   session.lastActivity > submittedAt {
                    await directReplyTracker.markDelivered(kind: .completed, session: session, chatID: chatID)
                    await directReplyTracker.finish(sessionID: sessionID, chatID: chatID)
                    await sendText(formatter.notification(kind: .completed, session: session), chatID: chatID, api: api)
                    return
                }
            }

            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }

        await directReplyTracker.finish(sessionID: sessionID, chatID: chatID)
        await sendText(formatter.agentStillRunning(), chatID: chatID, api: api)
    }

    private func defaultWorkspacePath(for sender: TelegramCommandSender) async -> String {
        if let activeSessionID = subscriptionStore.subscription(for: sender.userID)?.activeSessionID,
           let session = await router.resolveSession(argument: activeSessionID) {
            return session.cwd
        }

        if let workspace = try? await backend.listWorkspaces().first {
            return workspace.path
        }

        return FileManager.default.homeDirectoryForCurrentUser.path
    }

    private func promptWithAttachments(_ prompt: String, attachments: [AgentInputAttachment]) -> String {
        guard !attachments.isEmpty else { return prompt }
        let attachmentText = attachments.map { attachment in
            "- \(attachment.displayName): \(attachment.path)"
        }.joined(separator: "\n")
        return """
        \(prompt)

        Attachments available on the local filesystem:
        \(attachmentText)
        """
    }

    private func sendText(
        _ text: String,
        chatID: Int64,
        api: TelegramBotAPI,
        parseMode: TelegramParseMode? = nil,
        replyMarkup: TelegramInlineKeyboardMarkup? = nil
    ) async {
        try? await api.sendMessage(chatID: chatID, text: text, parseMode: parseMode, replyMarkup: replyMarkup)
    }

    private func shouldStopPolling(for error: Error) -> Bool {
        if case TelegramAPIError.unauthorized = error {
            return true
        }
        return false
    }

    private func retryMessage(for error: Error, retryDelay: UInt64) -> String {
        if case TelegramAPIError.conflict = error {
            return "Another Telegram poller is active; retrying in \(retryDelay)s"
        }
        return "Telegram connection failed; retrying in \(retryDelay)s"
    }
}

public struct TelegramUpdateOffsetStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "agentControlTelegramLastUpdateID") {
        self.defaults = defaults
        self.key = key
    }

    public func loadLastUpdateID() -> Int64? {
        if let value = defaults.object(forKey: key) as? NSNumber {
            return value.int64Value
        }
        return nil
    }

    public func saveLastUpdateID(_ updateID: Int64) {
        defaults.set(NSNumber(value: updateID), forKey: key)
    }

    public func clear() {
        defaults.removeObject(forKey: key)
    }
}

private actor TelegramDirectReplyTracker {
    private var inFlightChatIDsBySession: [String: Set<Int64>] = [:]
    private var deliveredMarkers: Set<String> = []

    func begin(sessionID: String, chatID: Int64) {
        inFlightChatIDsBySession[sessionID, default: []].insert(chatID)
    }

    func finish(sessionID: String, chatID: Int64) {
        inFlightChatIDsBySession[sessionID]?.remove(chatID)
        if inFlightChatIDsBySession[sessionID]?.isEmpty == true {
            inFlightChatIDsBySession.removeValue(forKey: sessionID)
        }
    }

    func markDelivered(kind: TelegramNotificationKind, session: AgentSession, chatID: Int64) {
        deliveredMarkers.insert(marker(kind: kind, session: session, chatID: chatID))
        if deliveredMarkers.count > 200 {
            deliveredMarkers.remove(deliveredMarkers.first ?? "")
        }
    }

    func shouldSuppress(kind: TelegramNotificationKind, session: AgentSession, chatID: Int64) -> Bool {
        guard kind == .completed || kind == .failed else { return false }
        if inFlightChatIDsBySession[session.id]?.contains(chatID) == true {
            return true
        }
        return deliveredMarkers.contains(marker(kind: kind, session: session, chatID: chatID))
    }

    private func marker(kind: TelegramNotificationKind, session: AgentSession, chatID: Int64) -> String {
        switch kind {
        case .completed:
            return "completed:\(chatID):\(session.id):\(session.lastActivity.timeIntervalSince1970)"
        case .failed:
            let failureID = session.failureMarker ?? session.failureMessage ?? "\(session.lastActivity.timeIntervalSince1970)"
            return "failed:\(chatID):\(session.id):\(failureID)"
        case .attention:
            return "attention:\(chatID):\(session.id):\(session.lastActivity.timeIntervalSince1970)"
        }
    }
}

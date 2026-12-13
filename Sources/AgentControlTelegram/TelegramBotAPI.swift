import AgentControlCore
import Foundation

public protocol TelegramHTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public final class URLSessionTelegramTransport: TelegramHTTPTransport, @unchecked Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw TelegramAPIError.invalidResponse("Telegram returned a non-HTTP response")
        }
        return (data, httpResponse)
    }
}

public enum TelegramAPIError: LocalizedError, Equatable, Sendable {
    case unauthorized(String)
    case conflict(String)
    case rateLimited(retryAfter: Int?)
    case api(code: Int?, description: String)
    case invalidResponse(String)

    public var errorDescription: String? {
        switch self {
        case .unauthorized(let description):
            return description
        case .conflict(let description):
            return description
        case .rateLimited(let retryAfter):
            if let retryAfter {
                return "Telegram rate limit; retry after \(retryAfter)s"
            }
            return "Telegram rate limit"
        case .api(_, let description), .invalidResponse(let description):
            return description
        }
    }
}

public enum TelegramParseMode: String, Codable, Sendable {
    case html = "HTML"
}

public struct TelegramBotAPI: Sendable {
    private let token: String
    private let baseURL: URL
    private let transport: any TelegramHTTPTransport

    public init(
        token: String,
        baseURL: URL = URL(string: "https://api.telegram.org")!,
        transport: any TelegramHTTPTransport = URLSessionTelegramTransport()
    ) {
        self.token = token
        self.baseURL = baseURL
        self.transport = transport
    }

    public func getMe() async throws -> TelegramBotUser {
        try await request("getMe", body: TelegramEmptyRequest())
    }

    public func deleteWebhook(dropPendingUpdates: Bool = false) async throws {
        let _: Bool = try await request(
            "deleteWebhook",
            body: TelegramDeleteWebhookRequest(dropPendingUpdates: dropPendingUpdates)
        )
    }

    public func setMyCommands(_ commands: [TelegramBotMenuCommand]) async throws {
        let _: Bool = try await request("setMyCommands", body: TelegramSetMyCommandsRequest(commands: commands))
    }

    public func getUpdates(offset: Int64?, timeout: Int = 25) async throws -> [TelegramUpdate] {
        try await request(
            "getUpdates",
            body: TelegramGetUpdatesRequest(
                offset: offset,
                timeout: timeout,
                allowedUpdates: ["message", "callback_query"]
            )
        )
    }

    public func sendMessage(
        chatID: Int64,
        text: String,
        disableNotification: Bool = false,
        parseMode: TelegramParseMode? = nil,
        replyMarkup: TelegramInlineKeyboardMarkup? = nil
    ) async throws {
        let _: TelegramSentMessage = try await request(
            "sendMessage",
            body: TelegramSendMessageRequest(
                chatID: chatID,
                text: text,
                disableNotification: disableNotification,
                parseMode: parseMode,
                replyMarkup: replyMarkup
            )
        )
    }

    public func answerCallbackQuery(callbackQueryID: String, text: String? = nil, showAlert: Bool = false) async throws {
        let _: Bool = try await request(
            "answerCallbackQuery",
            body: TelegramAnswerCallbackQueryRequest(
                callbackQueryID: callbackQueryID,
                text: text,
                showAlert: showAlert
            )
        )
    }

    public func sendChatAction(chatID: Int64, action: String = "typing") async throws {
        let _: Bool = try await request("sendChatAction", body: TelegramSendChatActionRequest(chatID: chatID, action: action))
    }

    public func getFile(fileID: String) async throws -> TelegramFile {
        try await request("getFile", body: TelegramGetFileRequest(fileID: fileID))
    }

    public func downloadFile(filePath: String) async throws -> Data {
        var request = URLRequest(url: fileDownloadURL(filePath: filePath))
        request.httpMethod = "GET"
        request.timeoutInterval = 60

        let (data, httpResponse) = try await transport.data(for: request)
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw TelegramAPIError.api(
                code: httpResponse.statusCode,
                description: HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
            )
        }
        return data
    }

    private func request<Response: Decodable, Body: Encodable>(_ method: String, body: Body) async throws -> Response {
        var request = URLRequest(url: endpointURL(method: method))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 35
        request.httpBody = try JSONEncoder().encode(body)

        let (data, httpResponse) = try await transport.data(for: request)
        let apiResponse: TelegramAPIResponse<Response>

        do {
            apiResponse = try JSONDecoder().decode(TelegramAPIResponse<Response>.self, from: data)
        } catch {
            throw TelegramAPIError.invalidResponse("Telegram response could not be decoded")
        }

        if apiResponse.ok, let result = apiResponse.result {
            return result
        }

        let code = apiResponse.errorCode ?? httpResponse.statusCode
        let description = apiResponse.description ?? HTTPURLResponse.localizedString(forStatusCode: code)

        switch code {
        case 401:
            throw TelegramAPIError.unauthorized(description)
        case 409:
            throw TelegramAPIError.conflict(description)
        case 429:
            throw TelegramAPIError.rateLimited(retryAfter: apiResponse.parameters?.retryAfter)
        default:
            throw TelegramAPIError.api(code: code, description: description)
        }
    }

    private func endpointURL(method: String) -> URL {
        baseURL
            .appendingPathComponent("bot\(token)")
            .appendingPathComponent(method)
    }

    private func fileDownloadURL(filePath: String) -> URL {
        baseURL
            .appendingPathComponent("file")
            .appendingPathComponent("bot\(token)")
            .appendingPathComponent(filePath)
    }
}

public struct TelegramBotMenuCommand: Encodable, Equatable, Sendable {
    public let command: String
    public let description: String

    public init(command: String, description: String) {
        self.command = command
        self.description = description
    }
}

private struct TelegramAPIResponse<Result: Decodable>: Decodable {
    let ok: Bool
    let result: Result?
    let description: String?
    let errorCode: Int?
    let parameters: TelegramResponseParameters?

    private enum CodingKeys: String, CodingKey {
        case ok
        case result
        case description
        case errorCode = "error_code"
        case parameters
    }
}

private struct TelegramResponseParameters: Decodable {
    let retryAfter: Int?

    private enum CodingKeys: String, CodingKey {
        case retryAfter = "retry_after"
    }
}

private struct TelegramEmptyRequest: Encodable {}

private struct TelegramDeleteWebhookRequest: Encodable {
    let dropPendingUpdates: Bool

    private enum CodingKeys: String, CodingKey {
        case dropPendingUpdates = "drop_pending_updates"
    }
}

private struct TelegramSetMyCommandsRequest: Encodable {
    let commands: [TelegramBotMenuCommand]
}

private struct TelegramGetUpdatesRequest: Encodable {
    let offset: Int64?
    let timeout: Int
    let allowedUpdates: [String]

    private enum CodingKeys: String, CodingKey {
        case offset
        case timeout
        case allowedUpdates = "allowed_updates"
    }
}

private struct TelegramSendMessageRequest: Encodable {
    let chatID: Int64
    let text: String
    let disableNotification: Bool
    let parseMode: TelegramParseMode?
    let replyMarkup: TelegramInlineKeyboardMarkup?

    private enum CodingKeys: String, CodingKey {
        case chatID = "chat_id"
        case text
        case disableNotification = "disable_notification"
        case parseMode = "parse_mode"
        case replyMarkup = "reply_markup"
    }
}

private struct TelegramAnswerCallbackQueryRequest: Encodable {
    let callbackQueryID: String
    let text: String?
    let showAlert: Bool

    private enum CodingKeys: String, CodingKey {
        case callbackQueryID = "callback_query_id"
        case text
        case showAlert = "show_alert"
    }
}

private struct TelegramSendChatActionRequest: Encodable {
    let chatID: Int64
    let action: String

    private enum CodingKeys: String, CodingKey {
        case chatID = "chat_id"
        case action
    }
}

private struct TelegramGetFileRequest: Encodable {
    let fileID: String

    private enum CodingKeys: String, CodingKey {
        case fileID = "file_id"
    }
}

public struct TelegramBotUser: Decodable, Equatable, Sendable {
    public let id: Int64
    public let isBot: Bool
    public let firstName: String
    public let username: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case isBot = "is_bot"
        case firstName = "first_name"
        case username
    }
}

public struct TelegramUpdate: Decodable, Equatable, Sendable {
    public let updateID: Int64
    public let message: TelegramMessage?
    public let callbackQuery: TelegramCallbackQuery?

    private enum CodingKeys: String, CodingKey {
        case updateID = "update_id"
        case message
        case callbackQuery = "callback_query"
    }
}

public struct TelegramCallbackQuery: Decodable, Equatable, Sendable {
    public let id: String
    public let from: TelegramUser
    public let message: TelegramMessage?
    public let data: String?
}

public struct TelegramMessage: Decodable, Equatable, Sendable {
    public let messageID: Int64
    public let from: TelegramUser?
    public let chat: TelegramChat
    public let text: String?
    public let caption: String?
    public let photo: [TelegramPhotoSize]
    public let document: TelegramDocument?

    public init(
        messageID: Int64,
        from: TelegramUser?,
        chat: TelegramChat,
        text: String?,
        caption: String? = nil,
        photo: [TelegramPhotoSize] = [],
        document: TelegramDocument? = nil
    ) {
        self.messageID = messageID
        self.from = from
        self.chat = chat
        self.text = text
        self.caption = caption
        self.photo = photo
        self.document = document
    }

    private enum CodingKeys: String, CodingKey {
        case messageID = "message_id"
        case from
        case chat
        case text
        case caption
        case photo
        case document
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.messageID = try container.decode(Int64.self, forKey: .messageID)
        self.from = try container.decodeIfPresent(TelegramUser.self, forKey: .from)
        self.chat = try container.decode(TelegramChat.self, forKey: .chat)
        self.text = try container.decodeIfPresent(String.self, forKey: .text)
        self.caption = try container.decodeIfPresent(String.self, forKey: .caption)
        self.photo = try container.decodeIfPresent([TelegramPhotoSize].self, forKey: .photo) ?? []
        self.document = try container.decodeIfPresent(TelegramDocument.self, forKey: .document)
    }

    public var promptText: String? {
        text ?? caption
    }

    public var hasAttachments: Bool {
        bestPhoto != nil || document != nil
    }

    public var bestPhoto: TelegramPhotoSize? {
        photo.max { lhs, rhs in
            let lhsPixels = lhs.width * lhs.height
            let rhsPixels = rhs.width * rhs.height
            if lhsPixels != rhsPixels {
                return lhsPixels < rhsPixels
            }
            return (lhs.fileSize ?? 0) < (rhs.fileSize ?? 0)
        }
    }
}

public struct TelegramPhotoSize: Decodable, Equatable, Sendable {
    public let fileID: String
    public let fileUniqueID: String?
    public let width: Int
    public let height: Int
    public let fileSize: Int?

    private enum CodingKeys: String, CodingKey {
        case fileID = "file_id"
        case fileUniqueID = "file_unique_id"
        case width
        case height
        case fileSize = "file_size"
    }
}

public struct TelegramDocument: Decodable, Equatable, Sendable {
    public let fileID: String
    public let fileUniqueID: String?
    public let fileName: String?
    public let mimeType: String?
    public let fileSize: Int?

    private enum CodingKeys: String, CodingKey {
        case fileID = "file_id"
        case fileUniqueID = "file_unique_id"
        case fileName = "file_name"
        case mimeType = "mime_type"
        case fileSize = "file_size"
    }

    public var attachmentKind: AgentInputAttachment.Kind {
        if mimeType?.lowercased().hasPrefix("image/") == true {
            return .image
        }
        return .file
    }
}

public struct TelegramFile: Decodable, Equatable, Sendable {
    public let fileID: String
    public let fileUniqueID: String?
    public let fileSize: Int?
    public let filePath: String?

    private enum CodingKeys: String, CodingKey {
        case fileID = "file_id"
        case fileUniqueID = "file_unique_id"
        case fileSize = "file_size"
        case filePath = "file_path"
    }
}

public struct TelegramUser: Decodable, Equatable, Sendable {
    public let id: Int64
    public let isBot: Bool?
    public let firstName: String?
    public let username: String?

    public init(id: Int64, isBot: Bool? = nil, firstName: String? = nil, username: String? = nil) {
        self.id = id
        self.isBot = isBot
        self.firstName = firstName
        self.username = username
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case isBot = "is_bot"
        case firstName = "first_name"
        case username
    }
}

public struct TelegramChat: Decodable, Equatable, Sendable {
    public let id: Int64
    public let type: String
    public let title: String?
    public let username: String?

    public init(id: Int64, type: String, title: String? = nil, username: String? = nil) {
        self.id = id
        self.type = type
        self.title = title
        self.username = username
    }
}

public struct TelegramSentMessage: Decodable, Equatable, Sendable {
    public let messageID: Int64

    private enum CodingKeys: String, CodingKey {
        case messageID = "message_id"
    }
}

public struct TelegramInlineKeyboardMarkup: Codable, Equatable, Sendable {
    public let inlineKeyboard: [[TelegramInlineKeyboardButton]]

    public init(rows: [[TelegramInlineKeyboardButton]]) {
        self.inlineKeyboard = rows
    }

    private enum CodingKeys: String, CodingKey {
        case inlineKeyboard = "inline_keyboard"
    }
}

public struct TelegramInlineKeyboardButton: Codable, Equatable, Sendable {
    public let text: String
    public let callbackData: String

    public init(text: String, callbackData: String) {
        self.text = text
        self.callbackData = callbackData
    }

    private enum CodingKeys: String, CodingKey {
        case text
        case callbackData = "callback_data"
    }
}

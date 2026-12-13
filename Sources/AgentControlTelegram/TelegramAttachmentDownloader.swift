import AgentControlCore
import Foundation

public enum TelegramAttachmentDownloadError: LocalizedError, Equatable, Sendable {
    case filePathUnavailable(String)
    case fileTooLarge(name: String, sizeBytes: Int, maxBytes: Int)
    case writeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .filePathUnavailable(let name):
            return "Telegram did not return a download path for \(name)."
        case .fileTooLarge(let name, let sizeBytes, let maxBytes):
            return "Attachment is too large: \(name) (\(Self.sizeText(sizeBytes)); limit \(Self.sizeText(maxBytes)))."
        case .writeFailed(let message):
            return "Attachment save failed: \(message)"
        }
    }

    private static func sizeText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

public struct TelegramAttachmentDownloader {
    public let maxAttachmentSizeBytes: Int
    private let cacheRoot: URL
    private let fileManager: FileManager

    public init(
        maxAttachmentSizeBytes: Int = 20 * 1024 * 1024,
        cacheRoot: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.maxAttachmentSizeBytes = maxAttachmentSizeBytes
        self.fileManager = fileManager
        if let cacheRoot {
            self.cacheRoot = cacheRoot
        } else {
            let base = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            self.cacheRoot = base
                .appendingPathComponent("AgentControlKit", isDirectory: true)
                .appendingPathComponent("TelegramAttachments", isDirectory: true)
        }
    }

    public func attachments(from message: TelegramMessage, api: TelegramBotAPI) async throws -> [AgentInputAttachment] {
        var attachments: [AgentInputAttachment] = []

        if let photo = message.bestPhoto {
            attachments.append(
                try await downloadAttachment(
                    fileID: photo.fileID,
                    messageID: message.messageID,
                    kind: .image,
                    preferredName: "telegram-photo-\(message.messageID).jpg",
                    mimeType: "image/jpeg",
                    expectedSizeBytes: photo.fileSize,
                    api: api
                )
            )
        }

        if let document = message.document {
            attachments.append(
                try await downloadAttachment(
                    fileID: document.fileID,
                    messageID: message.messageID,
                    kind: document.attachmentKind,
                    preferredName: document.fileName ?? "telegram-file-\(message.messageID)",
                    mimeType: document.mimeType,
                    expectedSizeBytes: document.fileSize,
                    api: api
                )
            )
        }

        return attachments
    }

    private func downloadAttachment(
        fileID: String,
        messageID: Int64,
        kind: AgentInputAttachment.Kind,
        preferredName: String,
        mimeType: String?,
        expectedSizeBytes: Int?,
        api: TelegramBotAPI
    ) async throws -> AgentInputAttachment {
        try validateSize(expectedSizeBytes, name: preferredName)

        let file = try await api.getFile(fileID: fileID)
        try validateSize(file.fileSize, name: preferredName)
        guard let filePath = file.filePath, !filePath.isEmpty else {
            throw TelegramAttachmentDownloadError.filePathUnavailable(preferredName)
        }

        let data = try await api.downloadFile(filePath: filePath)
        try validateSize(data.count, name: preferredName)

        let directory = cacheRoot.appendingPathComponent("message-\(messageID)", isDirectory: true)
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw TelegramAttachmentDownloadError.writeFailed(error.localizedDescription)
        }

        let fileName = sanitizedFileName(
            preferredName.isEmpty ? URL(fileURLWithPath: filePath).lastPathComponent : preferredName,
            fallback: "telegram-attachment-\(messageID)"
        )
        let destination = uniqueDestination(in: directory, fileName: fileName)

        do {
            try data.write(to: destination, options: .atomic)
        } catch {
            throw TelegramAttachmentDownloadError.writeFailed(error.localizedDescription)
        }

        return AgentInputAttachment(
            kind: kind,
            path: destination.path,
            displayName: fileName,
            mimeType: mimeType,
            sizeBytes: data.count
        )
    }

    private func validateSize(_ sizeBytes: Int?, name: String) throws {
        guard let sizeBytes, sizeBytes > maxAttachmentSizeBytes else { return }
        throw TelegramAttachmentDownloadError.fileTooLarge(
            name: name,
            sizeBytes: sizeBytes,
            maxBytes: maxAttachmentSizeBytes
        )
    }

    private func sanitizedFileName(_ rawName: String, fallback: String) -> String {
        var name = URL(fileURLWithPath: rawName).lastPathComponent
        let disallowed = CharacterSet(charactersIn: "/\\:")
            .union(.newlines)
            .union(.controlCharacters)
        name = name
            .components(separatedBy: disallowed)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            name = fallback
        }
        if name.count > 160 {
            let url = URL(fileURLWithPath: name)
            let ext = url.pathExtension
            let base = url.deletingPathExtension().lastPathComponent
            let truncatedBase = String(base.prefix(ext.isEmpty ? 160 : 150))
            name = ext.isEmpty ? truncatedBase : "\(truncatedBase).\(ext)"
        }
        return name
    }

    private func uniqueDestination(in directory: URL, fileName: String) -> URL {
        let candidate = directory.appendingPathComponent(fileName, isDirectory: false)
        guard fileManager.fileExists(atPath: candidate.path) else {
            return candidate
        }

        let fileURL = URL(fileURLWithPath: fileName)
        let ext = fileURL.pathExtension
        let baseName = fileURL.deletingPathExtension().lastPathComponent
        for index in 2...999 {
            let nextName = ext.isEmpty ? "\(baseName)-\(index)" : "\(baseName)-\(index).\(ext)"
            let nextURL = directory.appendingPathComponent(nextName, isDirectory: false)
            if !fileManager.fileExists(atPath: nextURL.path) {
                return nextURL
            }
        }
        return directory.appendingPathComponent("\(UUID().uuidString)-\(fileName)", isDirectory: false)
    }
}

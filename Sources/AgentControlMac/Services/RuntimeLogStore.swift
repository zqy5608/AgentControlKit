import Foundation

struct RuntimeLogStore {
    private let cacheURL: URL
    private let fileManager: FileManager
    private let maximumEntryCount: Int

    init(
        cacheURL: URL = Self.defaultCacheURL(),
        fileManager: FileManager = .default,
        maximumEntryCount: Int = 2_000
    ) {
        self.cacheURL = cacheURL
        self.fileManager = fileManager
        self.maximumEntryCount = maximumEntryCount
    }

    static func defaultCacheURL() -> URL {
        applicationSupportURL()
            .appendingPathComponent("runtime-log-cache.json", isDirectory: false)
    }

    static func applicationSupportURL() -> URL {
        AgentControlMacStorage.applicationSupportURL()
    }

    func loadCachedEntries() throws -> [RuntimeLogEntry] {
        guard fileManager.fileExists(atPath: cacheURL.path) else {
            return []
        }
        let data = try Data(contentsOf: cacheURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([RuntimeLogEntry].self, from: data)
    }

    func append(_ entry: RuntimeLogEntry) throws -> [RuntimeLogEntry] {
        var entries = try loadCachedEntries()
        entries.insert(entry, at: 0)
        if entries.count > maximumEntryCount {
            entries = Array(entries.prefix(maximumEntryCount))
        }
        try writeCache(entries)
        return entries
    }

    func clearCache() throws -> [RuntimeLogEntry] {
        try writeCache([])
        return []
    }

    private func writeCache(_ entries: [RuntimeLogEntry]) throws {
        try fileManager.createDirectory(
            at: cacheURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(entries)
        try data.write(to: cacheURL, options: .atomic)
    }
}

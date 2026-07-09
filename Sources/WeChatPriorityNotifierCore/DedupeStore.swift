import Foundation

/// Tracks recently-seen WeChat notification ids to avoid replaying the same
/// record across polls or after restarts. The dedupe key is the notification
/// identifier extracted from `req.iden` when available, falling back to the
/// source record id.
public struct DedupeStore {
    public let directory: URL
    private let maxEntries: Int

    public init(
        directory: URL = ConfigDirectory.default(),
        maxEntries: Int = 512
    ) {
        self.directory = directory
        self.maxEntries = max(8, maxEntries)
    }

    /// Record `id` as seen. Returns `true` if it was NEW (and is now stored);
    /// `false` if it was already known and should be skipped.
    public func seen(_ id: String) throws -> Bool {
        var ids = try loadSeenIds()
        // O(1) membership via Set instead of an O(n) array scan on every poll.
        var seen = Set(ids)
        guard seen.insert(id).inserted else {
            return false
        }

        ids.append(id)
        // Keep the most recent entries; bounded so the file does not grow
        // without limit over long runs.
        if ids.count > maxEntries {
            ids = Array(ids.suffix(maxEntries))
        }

        try persist(ids)
        return true
    }

    /// Whether the id is recorded without adding it.
    public func contains(_ id: String) throws -> Bool {
        try Set(loadSeenIds()).contains(id)
    }

    /// Wipe the checkpoint. Intended for tests and a future "clear history" UI.
    public func reset() throws {
        try? FileManager.default.removeItem(at: fileURL)
    }

    public var fileURL: URL {
        directory.appendingPathComponent("dedupe.json")
    }

    private func loadSeenIds() throws -> [String] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return []
        }
        let data = try Data(contentsOf: fileURL)
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    private func persist(_ ids: [String]) throws {
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(ids)
        try data.write(to: fileURL, options: .atomic)
    }

    public static func defaultDirectory(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        ConfigDirectory.default(environment: environment, homeDirectory: homeDirectory)
    }

    /// Resolve the dedupe key for an event. Prefers `req.iden`-sourced value,
    /// falling back to the record id so every event has a stable key.
    public static func dedupeKey(for event: WeChatNotificationEvent) -> String {
        if let iden = event.rawFieldSummary["req.iden"], iden.isEmpty == false {
            return iden
        }
        return event.sourceRecordId
    }
}

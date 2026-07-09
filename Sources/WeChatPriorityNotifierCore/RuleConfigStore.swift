import Foundation

public enum RuleConfigStoreError: Error, CustomStringConvertible, Equatable {
    case writeFailed(String)

    public var description: String {
        switch self {
        case .writeFailed(let message):
            "failed to save rule config: \(message)"
        }
    }
}

/// Persists `RuleConfig` as JSON in the shared config directory
/// (`ConfigDirectory`, honoring `WECHAT_PRIORITY_NOTIFIER_CONFIG_DIR`).
public struct RuleConfigStore {
    public let directory: URL

    public init(directory: URL = ConfigDirectory.default()) {
        self.directory = directory
    }

    public func load() throws -> RuleConfig {
        let url = fileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .empty
        }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(RuleConfig.self, from: data)
    }

    public func save(_ config: RuleConfig) throws {
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            throw RuleConfigStoreError.writeFailed(error.localizedDescription)
        }
    }

    public var fileURL: URL {
        directory.appendingPathComponent("rules.json")
    }

    public static func defaultDirectory(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        ConfigDirectory.default(environment: environment, homeDirectory: homeDirectory)
    }
}

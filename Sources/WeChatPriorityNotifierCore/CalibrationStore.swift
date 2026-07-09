import Foundation

public struct CalibrationStore {
    public let directory: URL

    public init(directory: URL = ConfigDirectory.default()) {
        self.directory = directory
    }

    public func load() throws -> WeChatCalibrationMapping {
        let url = fileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .default
        }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(WeChatCalibrationMapping.self, from: data)
    }

    public func save(_ mapping: WeChatCalibrationMapping) throws {
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(mapping)
        try data.write(to: fileURL, options: .atomic)
    }

    public var fileURL: URL {
        directory.appendingPathComponent("calibration.json")
    }

    public static func defaultDirectory(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        ConfigDirectory.default(environment: environment, homeDirectory: homeDirectory)
    }
}

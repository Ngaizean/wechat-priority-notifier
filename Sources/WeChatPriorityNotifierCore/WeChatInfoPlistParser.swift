import Foundation

public struct AppBundleMetadata: Equatable {
    public let bundleIdentifier: String
    public let version: String?

    public init(bundleIdentifier: String, version: String?) {
        self.bundleIdentifier = bundleIdentifier
        self.version = version
    }
}

public enum InfoPlistParserError: Error, CustomStringConvertible, Equatable {
    case invalidRoot
    case missingBundleIdentifier

    public var description: String {
        switch self {
        case .invalidRoot:
            "Info.plist root is not a dictionary"
        case .missingBundleIdentifier:
            "Info.plist is missing CFBundleIdentifier"
        }
    }
}

public enum WeChatInfoPlistParser {
    public static func parse(_ data: Data) throws -> AppBundleMetadata {
        let plist = try PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
        )

        guard let dictionary = plist as? [String: Any] else {
            throw InfoPlistParserError.invalidRoot
        }

        guard
            let bundleIdentifier = dictionary["CFBundleIdentifier"] as? String,
            !bundleIdentifier.isEmpty
        else {
            throw InfoPlistParserError.missingBundleIdentifier
        }

        let version = dictionary["CFBundleShortVersionString"] as? String
        return AppBundleMetadata(bundleIdentifier: bundleIdentifier, version: version)
    }
}

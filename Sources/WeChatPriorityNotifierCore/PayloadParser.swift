import Foundation

public struct ParsedNotificationPayload: Equatable, Sendable {
    public let app: String?
    public let title: String?
    public let subtitle: String?
    public let body: String?
    public let rawStringFields: [String: String]
}

public enum PayloadParserError: Error, CustomStringConvertible, Equatable {
    case invalidPlist

    public var description: String {
        switch self {
        case .invalidPlist:
            "notification payload is not a supported property list dictionary"
        }
    }
}

public enum PayloadParser {
    public static func parse(_ data: Data) throws -> ParsedNotificationPayload {
        let plist: Any
        do {
            plist = try PropertyListSerialization.propertyList(
                from: data,
                options: [],
                format: nil
            )
        } catch {
            throw PayloadParserError.invalidPlist
        }

        guard let dictionary = plist as? [String: Any] else {
            throw PayloadParserError.invalidPlist
        }

        // Recursively flatten nested dicts so that fields living under a nested
        // container (e.g. WeChat 4.1.5 stores its fields under `req`) are
        // addressable via a dotted path such as `req.titl`. Top-level keys are
        // preserved verbatim for backward compatibility with flat fixtures.
        var rawStringFields: [String: String] = [:]
        collectStringFields(from: dictionary, prefix: "", into: &rawStringFields)

        return ParsedNotificationPayload(
            app: rawStringFields["app"],
            title: rawStringFields["titl"],
            subtitle: rawStringFields["subt"],
            body: rawStringFields["body"],
            rawStringFields: rawStringFields
        )
    }

    /// Walks a property-list dictionary depth-first and records every `String`
    /// value under a dotted path key (e.g. `req.titl`). Non-string leaves
    /// (numbers, booleans, data, arrays) are intentionally skipped to keep the
    /// field summary focused on human-readable text used for calibration.
    private static func collectStringFields(
        from dictionary: [String: Any],
        prefix: String,
        into result: inout [String: String]
    ) {
        for (key, value) in dictionary {
            let path = prefix.isEmpty ? key : "\(prefix)\(key)"
            if let nested = value as? [String: Any] {
                collectStringFields(from: nested, prefix: "\(path).", into: &result)
            } else if let stringValue = value as? String {
                result[path] = stringValue
            }
        }
    }
}

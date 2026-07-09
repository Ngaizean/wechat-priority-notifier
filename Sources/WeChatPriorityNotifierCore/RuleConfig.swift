import Foundation

/// Rule configuration deciding which WeChat events trigger a notification.
///
/// Properties are `var` so the UI (`ConfigStore`) can mutate a single field
/// via `inout` instead of rebuilding the whole struct on every edit. The JSON
/// format stays backward-compatible through the tolerant `init(from:)`.
public struct RuleConfig: Codable, Equatable, Sendable {
    public var version: Int
    public var notifyAll: Bool
    public var directContacts: [String]
    public var groups: [GroupRule]
    public var keywords: [String]
    public var blockKeywords: [String]
    public var bodyDisplayMode: BodyDisplayMode

    public init(
        version: Int = 1,
        notifyAll: Bool = false,
        directContacts: [String] = [],
        groups: [GroupRule] = [],
        keywords: [String] = [],
        blockKeywords: [String] = [],
        bodyDisplayMode: BodyDisplayMode = .redacted
    ) {
        self.version = version
        self.notifyAll = notifyAll
        self.directContacts = directContacts
        self.groups = groups
        self.keywords = keywords
        self.blockKeywords = blockKeywords
        self.bodyDisplayMode = bodyDisplayMode
    }

    enum CodingKeys: String, CodingKey {
        case version, notifyAll, directContacts, groups, keywords, blockKeywords, bodyDisplayMode
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        notifyAll = try c.decodeIfPresent(Bool.self, forKey: .notifyAll) ?? false
        directContacts = try c.decodeIfPresent([String].self, forKey: .directContacts) ?? []
        groups = try c.decodeIfPresent([GroupRule].self, forKey: .groups) ?? []
        keywords = try c.decodeIfPresent([String].self, forKey: .keywords) ?? []
        blockKeywords = try c.decodeIfPresent([String].self, forKey: .blockKeywords) ?? []
        bodyDisplayMode = try c.decodeIfPresent(BodyDisplayMode.self, forKey: .bodyDisplayMode) ?? .redacted
    }

    /// Empty config that suppresses everything except keyword overrides.
    public static let empty = RuleConfig()

    /// Sample config used by fixture tests and dry-run demos.
    public static let sample = RuleConfig(
        directContacts: ["导师", "产品负责人"],
        groups: [
            GroupRule(name: "项目群", importantMembers: ["产品负责人"], alwaysNotify: false)
        ],
        keywords: ["紧急", "asap"],
        blockKeywords: ["撤回了一条消息", "拍了拍"]
    )
}

public struct GroupRule: Codable, Equatable, Sendable {
    public var name: String
    public var importantMembers: [String]
    public var alwaysNotify: Bool

    public init(name: String, importantMembers: [String] = [], alwaysNotify: Bool = false) {
        self.name = name
        self.importantMembers = importantMembers
        self.alwaysNotify = alwaysNotify
    }

    enum CodingKeys: String, CodingKey { case name, importantMembers, alwaysNotify }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        importantMembers = try c.decodeIfPresent([String].self, forKey: .importantMembers) ?? []
        alwaysNotify = try c.decodeIfPresent(Bool.self, forKey: .alwaysNotify) ?? false
    }
}

public enum BodyDisplayMode: String, Codable, Equatable, Sendable {
    /// Show body text in the re-emitted notification.
    case visible
    /// Replace body with a placeholder in the re-emitted notification.
    case redacted
}

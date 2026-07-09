import Foundation

/// The action the rule engine recommends for a single WeChat event.
public enum RuleAction: String, Equatable, Sendable {
    case notify
    case suppress
}

/// A human-readable reason attached to each `RuleDecision`, for debugging
/// and dry-run output. Never contains body text.
public enum RuleReason: String, Equatable, Sendable {
    case notifyAll = "notify-all test mode"
    case directContactAllowlisted = "direct contact allowlisted"
    case groupAlwaysNotify = "group always-notify"
    case groupImportantMember = "group important member"
    case keywordOverride = "keyword override"
    case blockKeywordOverride = "blocked by keyword"
    case notAllowlisted = "not allowlisted"
}

public struct RuleDecision: Equatable, Sendable {
    public let action: RuleAction
    public let reason: RuleReason

    public init(action: RuleAction, reason: RuleReason) {
        self.action = action
        self.reason = reason
    }

    public static let suppressed = RuleDecision(action: .suppress, reason: .notAllowlisted)
}

/// Pure decision logic. Stateless on its own; callers layer dedupe on top.
public enum RuleEngine {
    public static func decide(event: WeChatNotificationEvent, config: RuleConfig) -> RuleDecision {
        // Block keywords have the absolute highest priority: a blocked keyword
        // suppresses the event regardless of any other rule (including
        // notifyAll and allow keywords). This is for noise like
        // "撤回了一条消息" / "拍了拍".
        if matchesBlockKeyword(event: event, config: config) {
            return RuleDecision(action: .suppress, reason: .blockKeywordOverride)
        }

        if config.notifyAll {
            return RuleDecision(action: .notify, reason: .notifyAll)
        }

        // Keyword override sits ABOVE contact/group rules (so an urgent message
        // in an otherwise-ignored group still fires), but BELOW block keywords
        // checked above. notifyAll is intentionally also below block keywords.
        if matchesKeyword(event: event, config: config) {
            return RuleDecision(action: .notify, reason: .keywordOverride)
        }

        if event.groupName != nil {
            return decideGroup(event: event, config: config)
        }

        return decideDirect(event: event, config: config)
    }

    private static func decideDirect(event: WeChatNotificationEvent, config: RuleConfig) -> RuleDecision {
        // For direct chats, chatTitle is the contact name (sender equals title).
        // Substring match: "余泓麟" matches a contact displayed as "余泓麟(导师)".
        if let title = event.chatTitle, matchesAny(title, in: config.directContacts) {
            return RuleDecision(action: .notify, reason: .directContactAllowlisted)
        }
        return .suppressed
    }

    private static func decideGroup(event: WeChatNotificationEvent, config: RuleConfig) -> RuleDecision {
        guard let groupName = event.groupName,
              let rule = config.groups.first(where: { $0.name == groupName }) else {
            return .suppressed
        }

        if rule.alwaysNotify {
            return RuleDecision(action: .notify, reason: .groupAlwaysNotify)
        }

        if let sender = event.sender, matchesAny(sender, in: rule.importantMembers) {
            return RuleDecision(action: .notify, reason: .groupImportantMember)
        }

        return .suppressed
    }

    /// True when `value` contains any of the configured `terms` as a substring
    /// (case-insensitive). Used for contact names and group member names so the
    /// user can enter just part of a display name (e.g. "余泓麟" matches
    /// "余泓麟(导师)") instead of the exact full nickname.
    private static func matchesAny(_ value: String, in terms: [String]) -> Bool {
        guard terms.isEmpty == false else { return false }
        return terms.contains(where: { value.localizedCaseInsensitiveContains($0) })
    }

    private static func matchesKeyword(event: WeChatNotificationEvent, config: RuleConfig) -> Bool {
        guard config.keywords.isEmpty == false else { return false }
        let body = event.bodyPreview ?? ""
        guard body.isEmpty == false else { return false }
        return config.keywords.contains(where: { body.localizedCaseInsensitiveContains($0) })
    }

    private static func matchesBlockKeyword(event: WeChatNotificationEvent, config: RuleConfig) -> Bool {
        guard config.blockKeywords.isEmpty == false else { return false }
        let body = event.bodyPreview ?? ""
        guard body.isEmpty == false else { return false }
        return config.blockKeywords.contains(where: { body.localizedCaseInsensitiveContains($0) })
    }
}

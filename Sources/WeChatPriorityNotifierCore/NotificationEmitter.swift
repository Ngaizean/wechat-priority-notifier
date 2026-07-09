import Foundation

/// The payload handed to a `NotificationEmitter`. Content is already
/// formatted according to the rule config (e.g. body redaction).
public struct EmittedNotification: Equatable, Sendable {
    public let title: String
    public let subtitle: String?
    public let body: String
    public let sourceRecordId: String
    public let soundName: String?

    public init(
        title: String,
        subtitle: String? = nil,
        body: String,
        sourceRecordId: String,
        soundName: String? = "Glass"
    ) {
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.sourceRecordId = sourceRecordId
        self.soundName = soundName
    }
}

/// Abstracts notification delivery so the coordinator can be tested with a
/// capturing fake instead of firing real macOS notifications.
public protocol NotificationEmitting {
    func emit(_ notification: EmittedNotification) throws
}

public enum NotificationEmitterError: Error, CustomStringConvertible, Equatable {
    case launchFailed(String)

    public var description: String {
        switch self {
        case .launchFailed(let message):
            "notification launch failed: \(message)"
        }
    }
}

/// Formats a `WeChatNotificationEvent` into an `EmittedNotification` based on
/// the rule config's body display mode.
public enum NotificationFormatter {
    public static func format(
        event: WeChatNotificationEvent,
        decision: RuleDecision,
        config: RuleConfig
    ) -> EmittedNotification {
        let isGroup = event.groupName != nil

        // Title: contact name for direct chats, group name for group chats.
        let title = isGroup ? (event.groupName ?? event.chatTitle ?? "群消息") : (event.chatTitle ?? "微信消息")

        // Subtitle: for group chats, show the in-group sender when available.
        let subtitle: String?
        if isGroup, let sender = event.sender, sender.isEmpty == false {
            subtitle = sender
        } else {
            subtitle = nil
        }

        // Body: respect the configured display mode.
        let body: String
        switch config.bodyDisplayMode {
        case .visible:
            body = event.bodyPreview ?? "收到一条消息"
        case .redacted:
            body = "收到一条消息"
        }

        return EmittedNotification(
            title: title,
            subtitle: subtitle,
            body: body,
            sourceRecordId: event.sourceRecordId
        )
    }
}

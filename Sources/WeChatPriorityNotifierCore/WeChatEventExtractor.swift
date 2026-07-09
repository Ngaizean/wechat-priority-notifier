import Foundation

public struct RawNotificationRecord: Equatable, Sendable {
    public let sourceRecordId: String
    public let deliveredAt: Date?
    public let bundleIdentifier: String?
    public let payload: ParsedNotificationPayload

    public init(
        sourceRecordId: String,
        deliveredAt: Date?,
        bundleIdentifier: String?,
        payload: ParsedNotificationPayload
    ) {
        self.sourceRecordId = sourceRecordId
        self.deliveredAt = deliveredAt
        self.bundleIdentifier = bundleIdentifier
        self.payload = payload
    }
}

public struct WeChatCalibrationMapping: Codable, Equatable, Sendable {
    public let directChatTitleKey: String
    public let directSenderKey: String
    public let groupNameKey: String
    public let groupSenderKey: String
    public let bodyKey: String

    public init(
        directChatTitleKey: String,
        directSenderKey: String,
        groupNameKey: String,
        groupSenderKey: String,
        bodyKey: String
    ) {
        self.directChatTitleKey = directChatTitleKey
        self.directSenderKey = directSenderKey
        self.groupNameKey = groupNameKey
        self.groupSenderKey = groupSenderKey
        self.bodyKey = bodyKey
    }

    public static let `default` = WeChatCalibrationMapping(
        directChatTitleKey: "req.titl",
        directSenderKey: "req.titl",
        groupNameKey: "req.titl",
        groupSenderKey: "req.subt",
        bodyKey: "req.body"
    )
}

public struct WeChatNotificationEvent: Equatable, Sendable {
    public let sourceRecordId: String
    public let deliveredAt: Date?
    public let chatTitle: String?
    public let sender: String?
    public let groupName: String?
    public let bodyPreview: String?
    public let rawFieldSummary: [String: String]

    public init(
        sourceRecordId: String,
        deliveredAt: Date?,
        chatTitle: String?,
        sender: String?,
        groupName: String?,
        bodyPreview: String?,
        rawFieldSummary: [String: String]
    ) {
        self.sourceRecordId = sourceRecordId
        self.deliveredAt = deliveredAt
        self.chatTitle = chatTitle
        self.sender = sender
        self.groupName = groupName
        self.bodyPreview = bodyPreview
        self.rawFieldSummary = rawFieldSummary
    }
}

public enum WeChatEventExtractor {
    public static func extract(
        _ record: RawNotificationRecord,
        mapping: WeChatCalibrationMapping = .default,
        targetBundleId: String = "com.tencent.xinWeChat"
    ) -> WeChatNotificationEvent? {
        guard isWeChatRecord(record, targetBundleId: targetBundleId) else {
            return nil
        }

        let fields = record.payload.rawStringFields
        let groupSender = value(for: mapping.groupSenderKey, in: fields)
        let isGroup = groupSender != nil

        let chatTitle: String?
        let sender: String?
        let groupName: String?

        if isGroup {
            groupName = value(for: mapping.groupNameKey, in: fields)
            chatTitle = groupName
            sender = groupSender
        } else {
            chatTitle = value(for: mapping.directChatTitleKey, in: fields)
            sender = value(for: mapping.directSenderKey, in: fields)
            groupName = nil
        }

        return WeChatNotificationEvent(
            sourceRecordId: record.sourceRecordId,
            deliveredAt: record.deliveredAt,
            chatTitle: chatTitle,
            sender: sender,
            groupName: groupName,
            bodyPreview: value(for: mapping.bodyKey, in: fields),
            rawFieldSummary: fields
        )
    }

    private static func isWeChatRecord(
        _ record: RawNotificationRecord,
        targetBundleId: String
    ) -> Bool {
        // `NotificationRecordReader` sets `bundleIdentifier = payload.app`, so
        // the two are the same source. Prefer whichever is present; any non-nil
        // value that isn't WeChat means this is a different app's notification.
        let bundleId = record.payload.app ?? record.bundleIdentifier
        return bundleId == targetBundleId
    }

    private static func value(for key: String, in fields: [String: String]) -> String? {
        guard let value = fields[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            return nil
        }
        return value
    }
}

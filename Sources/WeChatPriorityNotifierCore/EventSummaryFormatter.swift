import Foundation

public enum EventSummaryFormatter {
    public static func format(_ event: WeChatNotificationEvent, redacted: Bool) -> String {
        var lines: [String] = []
        lines.append("record: \(event.sourceRecordId)")
        lines.append("chat: \(event.chatTitle ?? "unknown")")
        lines.append("sender: \(event.sender ?? "unknown")")
        if let groupName = event.groupName {
            lines.append("group: \(groupName)")
        }
        lines.append("body: \(redacted ? redact(event.bodyPreview) : (event.bodyPreview ?? "missing"))")
        lines.append("raw fields:")

        for key in event.rawFieldSummary.keys.sorted() {
            let value = event.rawFieldSummary[key]
            lines.append("  \(key)=\(redacted ? redact(value) : (value ?? ""))")
        }

        return lines.joined(separator: "\n")
    }

    public static func redact(_ value: String?) -> String {
        guard let value else {
            return "missing"
        }
        return "[redacted, \(value.count) chars]"
    }
}

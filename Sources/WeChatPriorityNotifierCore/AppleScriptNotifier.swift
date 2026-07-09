import Foundation

/// Notification emitter backed by `osascript display notification`.
///
/// This avoids the `UNUserNotificationCenter` requirement (which needs an app
/// bundle id + entitlements) so the CLI can fire real macOS notifications
/// without a full app target. Click handling is best-effort: this backend
/// shows the notification; opening WeChat on click is handled at a higher
/// layer (e.g. a menu bar app in Step 7) since osascript notifications do
/// not carry a custom click URL.
public struct AppleScriptNotifier: NotificationEmitting {
    public init() {}

    public func emit(_ notification: EmittedNotification) throws {
        let script = Self.script(for: notification)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]

        let pipe = Pipe()
        process.standardError = pipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw NotificationEmitterError.launchFailed(error.localizedDescription)
        }

        guard process.terminationStatus == 0 else {
            let stderrData = pipe.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: stderrData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown osascript error"
            throw NotificationEmitterError.launchFailed(message)
        }
    }

    /// Builds the `display notification ...` osascript source for a payload.
    /// `display notification <body> with title <title> [subtitle <sub>] sound name <sound>`
    /// — the FIRST quoted argument is the body (message text), not the title.
    /// Separated out so it can be unit-tested without spawning osascript.
    public static func script(for notification: EmittedNotification) -> String {
        var parts: [String] = [
            appleScriptString(notification.body),
            "with title \(appleScriptString(notification.title))"
        ]
        if let subtitle = notification.subtitle {
            parts.append("subtitle \(appleScriptString(subtitle))")
        }
        parts.append("sound name \(appleScriptString(notification.soundName ?? "Glass"))")
        return "display notification \(parts.joined(separator: " "))"
    }

    /// Escapes a string for safe embedding in an AppleScript double-quoted
    /// string literal: backslash and double-quote are escaped, and control
    /// characters (newline/tab/etc.) are folded to spaces so osascript never
    /// chokes on an unterminated literal.
    public static func appleScriptString(_ value: String) -> String {
        var escaped = ""
        escaped.reserveCapacity(value.count + 2)
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\\": escaped.append("\\\\")
            case "\"": escaped.append("\\\"")
            default:
                if scalar.properties.isDefaultIgnorableCodePoint || scalar.value < 0x20 {
                    escaped.append(" ")
                } else {
                    escaped.unicodeScalars.append(scalar)
                }
            }
        }
        return "\"\(escaped)\""
    }
}

/// Test double that records every emitted notification without firing real
/// macOS notifications. Used in coordinator/rule integration tests.
public final class CapturingNotifier: NotificationEmitting {
    public private(set) var captured: [EmittedNotification] = []

    public init() {}

    public func emit(_ notification: EmittedNotification) throws {
        captured.append(notification)
    }
}

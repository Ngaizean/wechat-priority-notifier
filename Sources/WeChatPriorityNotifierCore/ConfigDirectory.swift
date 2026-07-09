import Foundation

/// Resolves the on-disk config directory shared by all stores
/// (`CalibrationStore`, `RuleConfigStore`, `DedupeStore`).
///
/// The env override `WECHAT_PRIORITY_NOTIFIER_CONFIG_DIR` lets tests and
/// experiments redirect every store to a throwaway directory; otherwise the
/// directory is the app's Application Support folder.
public enum ConfigDirectory {
    public static let environmentOverrideKey = "WECHAT_PRIORITY_NOTIFIER_CONFIG_DIR"
    public static let appNamePathComponent = "WeChatPriorityNotifier"

    public static func `default`(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        if let override = environment[environmentOverrideKey],
           !override.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }

        return homeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent(appNamePathComponent, isDirectory: true)
    }
}

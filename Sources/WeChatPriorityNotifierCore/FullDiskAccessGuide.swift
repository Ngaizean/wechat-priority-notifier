import Foundation

public struct FullDiskAccessGuide: Equatable, Sendable {
    public let currentExecutablePath: String
    public let stableInstallPath: String
    public let settingsURL: String
    public let rerunCommand: String

    public init(
        currentExecutablePath: String,
        stableInstallPath: String = Self.defaultStableInstallPath(),
        settingsURL: String = "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles",
        rerunCommand: String? = nil
    ) {
        self.currentExecutablePath = currentExecutablePath
        self.stableInstallPath = stableInstallPath
        self.settingsURL = settingsURL
        self.rerunCommand = rerunCommand
            ?? "\(stableInstallPath) probe latest-wechat --redacted"
    }

    public static func `default`(
        currentExecutablePath: String = CommandLine.arguments.first ?? "wechat-priority-notifier"
    ) -> FullDiskAccessGuide {
        FullDiskAccessGuide(currentExecutablePath: absolutePath(currentExecutablePath))
    }

    public static func defaultStableInstallPath(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> String {
        homeDirectory
            .appendingPathComponent("Applications", isDirectory: true)
            .appendingPathComponent("WeChatPriorityNotifier", isDirectory: true)
            .appendingPathComponent("wechat-priority-notifier")
            .path
    }

    private static func absolutePath(_ path: String) -> String {
        if path.hasPrefix("/") {
            return path
        }

        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(path)
            .standardizedFileURL
            .path
    }
}

public enum FullDiskAccessGuideFormatter {
    public static func format(_ guide: FullDiskAccessGuide) -> String {
        [
            "Full Disk Access Setup",
            "",
            "Current executable:",
            "  \(guide.currentExecutablePath)",
            "",
            "Recommended stable executable:",
            "  \(guide.stableInstallPath)",
            "",
            "Install stable CLI:",
            "  ./scripts/install-cli.sh",
            "",
            "Grant Full Disk Access:",
            "  1. Open System Settings -> Privacy & Security -> Full Disk Access.",
            "  2. Add or enable the stable executable above. If macOS only lets you choose apps, add the terminal/Codex app that launches this command.",
            "  3. Restart the terminal/Codex session after changing the permission.",
            "",
            "Settings URL:",
            "  \(guide.settingsURL)",
            "",
            "Verify after granting access:",
            "  \(guide.rerunCommand)"
        ].joined(separator: "\n")
    }
}

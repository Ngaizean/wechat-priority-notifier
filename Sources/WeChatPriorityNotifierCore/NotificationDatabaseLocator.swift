import Foundation

public enum NotificationDatabaseLocator {
    public static func candidatePaths(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        darwinUserDirectory: URL? = defaultDarwinUserDirectory()
    ) -> [URL] {
        var candidates: [URL] = []

        appendUnique(
            homeDirectory
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent("Group Containers", isDirectory: true)
                .appendingPathComponent("group.com.apple.usernoted", isDirectory: true)
                .appendingPathComponent("db2", isDirectory: true)
                .appendingPathComponent("db"),
            to: &candidates
        )

        if let darwinUserDirectory {
            appendUnique(
                darwinUserDirectory
                    .appendingPathComponent("com.apple.notificationcenter", isDirectory: true)
                    .appendingPathComponent("db2", isDirectory: true)
                    .appendingPathComponent("db"),
                to: &candidates
            )
        }

        return candidates
    }

    public static func defaultDarwinUserDirectory() -> URL? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/getconf")
        process.arguments = ["DARWIN_USER_DIR"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return nil
        }

        guard process.terminationStatus == 0 else {
            return nil
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard
            let rawPath = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            !rawPath.isEmpty
        else {
            return nil
        }

        return URL(fileURLWithPath: rawPath, isDirectory: true)
    }

    private static func appendUnique(_ url: URL, to candidates: inout [URL]) {
        let normalized = url.standardizedFileURL
        if !candidates.contains(where: { $0.standardizedFileURL.path == normalized.path }) {
            candidates.append(normalized)
        }
    }
}

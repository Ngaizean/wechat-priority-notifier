import Foundation
import Darwin

public struct MacOSMetadata: Equatable {
    public let productName: String
    public let productVersion: String
    public let buildVersion: String
}

public struct WeChatAppReport: Equatable {
    public let path: String?
    public let bundleIdentifier: String?
    public let version: String?
    public let status: WeChatAppStatus
}

public enum WeChatAppStatus: String, Equatable {
    case found
    case notFound
    case metadataUnreadable
}

public struct DatabaseCandidateReport: Equatable {
    public let path: String
    public let status: FileAccessStatus
    public let detail: String?
}

public enum FileAccessStatus: String, Equatable {
    case readable
    case notFound
    case permissionDenied
    case unreadable
}

public struct EnvironmentReport: Equatable {
    public let macOS: MacOSMetadata
    public let weChat: WeChatAppReport
    public let databaseCandidates: [DatabaseCandidateReport]
}

public final class EnvironmentProbe {
    private let fileManager: FileManager

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    public func run() -> EnvironmentReport {
        let homeDirectory = fileManager.homeDirectoryForCurrentUser
        let databaseCandidates = NotificationDatabaseLocator
            .candidatePaths(homeDirectory: homeDirectory)
            .map { accessStatus(for: $0) }

        return EnvironmentReport(
            macOS: readMacOSMetadata(),
            weChat: readWeChatReport(homeDirectory: homeDirectory),
            databaseCandidates: databaseCandidates
        )
    }

    private func readMacOSMetadata() -> MacOSMetadata {
        // `sw_vers` with no arguments prints all three labeled lines at once:
        // one process spawn instead of three.
        let lines = runAndCollect("/usr/bin/sw_vers", [])
        let lookup = parseLabeledLines(lines)
        return MacOSMetadata(
            productName: lookup["ProductName"] ?? "macOS",
            productVersion: lookup["ProductVersion"]
                ?? ProcessInfo.processInfo.operatingSystemVersionString,
            buildVersion: lookup["BuildVersion"] ?? "unknown"
        )
    }

    /// Runs a process and returns its stdout split into trimmed lines.
    private func runAndCollect(_ executable: String, _ arguments: [String]) -> [String] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return []
        }
        guard process.terminationStatus == 0 else {
            return []
        }

        let data = output.fileHandleForReading.readDataToEndOfFile()
        guard let text = String(data: data, encoding: .utf8) else {
            return []
        }
        return text.split(separator: "\n").map { String($0) }
    }

    /// Parses "ProductName: macOS" lines into a `[label: value]` map.
    private func parseLabeledLines(_ lines: [String]) -> [String: String] {
        var result: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let label = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...])
                .trimmingCharacters(in: .whitespaces)
            result[label] = value
        }
        return result
    }

    private func readWeChatReport(homeDirectory: URL) -> WeChatAppReport {
        let candidates = [
            URL(fileURLWithPath: "/Applications/WeChat.app", isDirectory: true),
            homeDirectory
                .appendingPathComponent("Applications", isDirectory: true)
                .appendingPathComponent("WeChat.app", isDirectory: true)
        ]

        guard let appURL = candidates.first(where: { fileManager.fileExists(atPath: $0.path) }) else {
            return WeChatAppReport(
                path: nil,
                bundleIdentifier: nil,
                version: nil,
                status: .notFound
            )
        }

        let infoURL = appURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Info.plist")

        do {
            let data = try Data(contentsOf: infoURL)
            let metadata = try WeChatInfoPlistParser.parse(data)
            return WeChatAppReport(
                path: appURL.path,
                bundleIdentifier: metadata.bundleIdentifier,
                version: metadata.version,
                status: .found
            )
        } catch {
            return WeChatAppReport(
                path: appURL.path,
                bundleIdentifier: nil,
                version: nil,
                status: .metadataUnreadable
            )
        }
    }

    private func accessStatus(for url: URL) -> DatabaseCandidateReport {
        guard fileManager.fileExists(atPath: url.path) else {
            return DatabaseCandidateReport(path: url.path, status: .notFound, detail: nil)
        }

        let descriptor = Darwin.open(url.path, O_RDONLY)
        if descriptor >= 0 {
            _ = Darwin.close(descriptor)
            return DatabaseCandidateReport(path: url.path, status: .readable, detail: nil)
        }

        let code = errno
        let detail = String(cString: strerror(code))
        if code == EACCES || code == EPERM {
            return DatabaseCandidateReport(
                path: url.path,
                status: .permissionDenied,
                detail: detail
            )
        }

        return DatabaseCandidateReport(path: url.path, status: .unreadable, detail: detail)
    }
}

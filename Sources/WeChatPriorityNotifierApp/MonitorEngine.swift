import Foundation
import SwiftUI
import Combine
import UserNotifications
import WeChatPriorityNotifierCore

/// One entry shown in the "recent notifications" section of the menu.
struct RecentEntry: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let subtitle: String?
    let timestamp: Date
    let reason: String
}

/// Drives the periodic poll: read Notification Center DB, dedupe, apply rules,
/// emit macOS notifications for important events. All heavy lifting is delegated
/// to Core (`NotificationCoordinator`); this layer only owns timing + UI state.
@MainActor
final class MonitorEngine: ObservableObject {
    @Published private(set) var isMonitoring = false
    @Published private(set) var lastPollDate: Date?
    @Published private(set) var recentNotifications: [RecentEntry] = []
    @Published private(set) var totalStats = CoordinatorSummary(evaluated: 0, notified: 0, suppressed: 0, deduped: 0)
    @Published private(set) var dbReadable = false
    @Published private(set) var lastError: String?

    /// How many records to scan per poll. Matches the CLI default.
    private let scanLimit = 50
    /// Bounded recent-notifications list length.
    private let maxRecent = 10
    /// Poll interval in seconds.
    let pollInterval: TimeInterval = 8

    private var timer: Timer?
    private let coordinator: NotificationCoordinator
    private weak var configStore: ConfigStore?
    /// The UN-backed emitter. Held strongly so its delegate stays alive.
    let unEmitter = UserNotificationEmitter()
    /// Whether UN notification authorization has been granted.
    @Published private(set) var notificationAuthorized = false
    /// Whether the system currently allows this app to deliver time-sensitive
    /// notifications. This is the key setting for Focus / Do Not Disturb.
    @Published private(set) var timeSensitiveNotificationsEnabled = false
    /// Whether the dedupe store has been primed with the current DB contents.
    /// On first launch we mark all existing records as seen so the app does
    /// not replay historical notifications in a burst.
    private var hasPrimed = false
    /// Record ids already counted in `totalStats`, so each distinct message is
    /// counted exactly once across polls (otherwise the stats re-add the same
    /// 50 historical records every poll). Bounded so it can't grow unbounded.
    private var countedRecordIds: Set<String> = []
    /// Cap on `countedRecordIds`; once exceeded the set is reset (stats stay
    /// cumulative, but dedup restarts — acceptable since this only matters for
    /// very long-running sessions).
    private let countedRecordIdsCap = 2000
    /// Append-only diagnostic log so the app's DB access and poll results can
    /// be inspected from the shell without GUI automation.
    private let logURL: URL = {
        let dir = RuleConfigStore.defaultDirectory()
        return dir.appendingPathComponent("monitor.log")
    }()

    init(configStore: ConfigStore) {
        self.configStore = configStore
        // UNUserNotificationCenter fires real macOS notifications that respect
        // the app's Focus-mode allow-list (so they can bypass Do Not Disturb).
        self.coordinator = NotificationCoordinator(
            dedupeStore: DedupeStore(),
            emitter: unEmitter
        )
        refreshDBStatus()
        log("init dbReadable=\(dbReadable)")
        Task { @MainActor in
            await requestNotificationAuthorization()
        }
    }

    private func requestNotificationAuthorization() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            do {
                let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
                log("notification auth requested: granted=\(granted)")
            } catch {
                log("notification auth request error: \(error)")
            }
        case .denied:
            log("notification auth denied — user must enable in System Settings -> Notifications")
        case .authorized, .provisional:
            log("notification auth already granted")
        @unknown default:
            log("notification auth unknown status")
        }
        await refreshNotificationSettings()
    }

    func refreshNotificationStatus() {
        Task { @MainActor in
            await refreshNotificationSettings()
        }
    }

    private func refreshNotificationSettings() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationAuthorized = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
        timeSensitiveNotificationsEnabled = settings.timeSensitiveSetting == .enabled
        log("notification settings: auth=\(settings.authorizationStatus.diagnosticDescription) timeSensitive=\(settings.timeSensitiveSetting.diagnosticDescription)")
    }

    private func log(_ message: String) {
        // Best-effort append; never let logging crash the app.
        let line = "\(Self.timestamp()) \(message)\n"
        do {
            try FileManager.default.createDirectory(
                at: logURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if let data = line.data(using: .utf8) {
                if FileManager.default.fileExists(atPath: logURL.path) {
                    if let handle = try? FileHandle(forWritingTo: logURL) {
                        handle.seekToEndOfFile()
                        handle.write(data)
                        try? handle.close()
                    }
                } else {
                    try data.write(to: logURL)
                }
            }
        } catch {
            // Swallow: logging must never break the monitor loop.
        }
    }

    func recordDiagnostic(_ message: String) {
        log(message)
    }

    private static func timestamp() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: Date())
    }

    func start() {
        guard isMonitoring == false else { return }
        isMonitoring = true
        log("monitoring started")
        // Run one pass immediately, then on the interval.
        poll()
        let timer = Timer(timeInterval: pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
        // Run on the common run-loop mode so it fires while menus are tracking.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        isMonitoring = false
    }

    /// One poll cycle. Reads the latest records, runs the coordinator, and
    /// updates published UI state. Safe to call when not monitoring.
    func poll() {
        Task { @MainActor in
            await self.runOneCycle()
        }
    }

    private func runOneCycle() async {
        let report = EnvironmentProbe().run()
        let readable = report.databaseCandidates.contains { $0.status == .readable }
        dbReadable = readable
        guard readable else {
            lastPollDate = Date()
            lastError = "Notification Center DB not readable — grant Full Disk Access."
            log("poll skip: db not readable")
            return
        }

        guard let candidate = report.databaseCandidates.first(where: { $0.status == .readable }) else {
            lastError = "No readable DB candidate."
            log("poll skip: no readable candidate")
            return
        }

        let config = configStore?.config ?? .empty

        do {
            let records = try NotificationRecordReader.fetchLatestRecords(
                from: URL(fileURLWithPath: candidate.path),
                limit: scanLimit
            )
            let events = records.compactMap { WeChatEventExtractor.extract($0) }

            // First-launch priming: mark all currently-visible records as seen
            // so we only notify on records that arrive AFTER the app starts.
            // This prevents a burst of historical notifications on first run.
            if hasPrimed == false {
                for event in events {
                    _ = try? coordinator.dedupeStore.seen(DedupeStore.dedupeKey(for: event))
                }
                hasPrimed = true
                lastPollDate = Date()
                log("primed: marked \(events.count) existing events as seen (no historical replay)")
                return
            }

            let result = try coordinator.process(events: events, config: config)

            // Stats: count each distinct record id only ONCE over the app
            // lifetime. Without this, the same 50 historical records get
            // re-counted every 8s poll and the "已处理" number balloons to
            // tens of thousands within hours. `countedRecordIds` is the
            // authoritative dedupe for statistics (independent of the rule
            // dedupe store, which only tracks notify-candidate keys).
            var newNotified = 0
            var newSuppressed = 0
            var newDeduped = 0
            for outcome in result.outcomes {
                guard countedRecordIds.insert(outcome.sourceRecordId).inserted else {
                    continue  // already counted in a previous poll
                }
                if countedRecordIds.count > countedRecordIdsCap {
                    countedRecordIds.removeAll(keepingCapacity: true)
                }
                if outcome.emitted {
                    newNotified += 1
                } else if outcome.deduped {
                    newDeduped += 1
                } else {
                    newSuppressed += 1
                }
            }

            totalStats = CoordinatorSummary(
                evaluated: totalStats.evaluated + newNotified + newSuppressed + newDeduped,
                notified: totalStats.notified + newNotified,
                suppressed: totalStats.suppressed + newSuppressed,
                deduped: totalStats.deduped + newDeduped
            )

            log("poll ok: events=\(events.count) new=\(newNotified + newSuppressed + newDeduped) notified=\(newNotified) suppressed=\(newSuppressed) deduped=\(newDeduped)")

            // Record newly-emitted notifications for the recent list.
            for outcome in result.outcomes where outcome.emitted {
                let event = events.first { $0.sourceRecordId == outcome.sourceRecordId }
                let entry = RecentEntry(
                    title: event?.groupName ?? event?.chatTitle ?? "消息",
                    subtitle: (event?.groupName != nil) ? event?.sender : nil,
                    timestamp: Date(),
                    reason: outcome.reason.rawValue
                )
                recentNotifications.insert(entry, at: 0)
                log("emitted: title=\(entry.title) reason=\(outcome.reason.rawValue)")
            }
            if recentNotifications.count > maxRecent {
                recentNotifications = Array(recentNotifications.prefix(maxRecent))
            }

            lastPollDate = Date()
            lastError = nil
        } catch {
            lastPollDate = Date()
            lastError = "Poll failed: \(error)"
            log("poll error: \(error)")
        }
    }

    func refreshDBStatus() {
        let report = EnvironmentProbe().run()
        dbReadable = report.databaseCandidates.contains { $0.status == .readable }
    }

    /// Clear the in-app "recent notifications" list. This only wipes the
    /// displayed history, not the dedupe store — so already-notified messages
    /// won't re-fire, the list is just reset to empty.
    func clearRecentNotifications() {
        recentNotifications.removeAll()
        log("recent notifications cleared by user")
    }

    /// Re-prime the dedupe store against the CURRENT contents of the DB.
    /// Called after the user edits rules (adds a contact / keyword / group):
    /// without this, a newly-added contact would immediately trigger a popup
    /// for a message that arrived before the contact was added. By marking all
    /// currently-visible records as seen now, only messages arriving AFTER the
    /// edit are eligible for the new rule.
    func reprimeDedupe() {
        guard let candidate = readableDatabaseCandidate() else {
            log("reprime skip: db not readable")
            return
        }
        do {
            let records = try NotificationRecordReader.fetchLatestRecords(
                from: candidate,
                limit: scanLimit
            )
            let events = records.compactMap { WeChatEventExtractor.extract($0) }
            for event in events {
                _ = try? coordinator.dedupeStore.seen(DedupeStore.dedupeKey(for: event))
            }
            log("reprime: marked \(events.count) current records as seen (rule edit will only apply to future messages)")
        } catch {
            log("reprime error: \(error)")
        }
    }

    /// Returns the first readable Notification Center DB candidate, or nil.
    private func readableDatabaseCandidate() -> URL? {
        let report = EnvironmentProbe().run()
        guard let readable = report.databaseCandidates.first(where: { $0.status == .readable }) else {
            return nil
        }
        return URL(fileURLWithPath: readable.path)
    }

    func openWeChat() {
        WeChatLauncher.open()
    }
}

private extension UNAuthorizationStatus {
    var diagnosticDescription: String {
        switch self {
        case .notDetermined: "notDetermined"
        case .denied: "denied"
        case .authorized: "authorized"
        case .provisional: "provisional"
        @unknown default: "unknown"
        }
    }
}

private extension UNNotificationSetting {
    var diagnosticDescription: String {
        switch self {
        case .notSupported: "notSupported"
        case .disabled: "disabled"
        case .enabled: "enabled"
        @unknown default: "unknown"
        }
    }
}

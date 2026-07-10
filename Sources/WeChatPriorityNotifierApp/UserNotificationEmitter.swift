import Foundation
import UserNotifications
import WeChatPriorityNotifierCore

/// Notification emitter backed by `UNUserNotificationCenter`.
///
/// This is the correct emitter for a bundled app (unlike `AppleScriptNotifier`
/// which is for the CLI). UN notifications respect the app's entry in
/// System Settings -> Notifications and Focus modes, so the user can allow
/// this app's notifications to bypass Do Not Disturb.
final class UserNotificationEmitter: NSObject, NotificationEmitting, UNUserNotificationCenterDelegate {

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    func emit(_ notification: EmittedNotification) throws {
        let center = UNUserNotificationCenter.current()

        let content = UNMutableNotificationContent()
        content.title = notification.title
        if let subtitle = notification.subtitle {
            content.subtitle = subtitle
        }
        content.body = notification.body
        content.sound = .default
        // Every notification that reaches this emitter has already passed the
        // priority rules, so ask the system to treat it as time-sensitive.
        content.interruptionLevel = .timeSensitive
        // Carry the source record id for potential click handling later.
        content.userInfo = ["sourceRecordId": notification.sourceRecordId]

        let request = UNNotificationRequest(
            identifier: notification.sourceRecordId,
            content: content,
            trigger: nil
        )

        // add is async; use completion to surface errors without blocking the
        // main actor run loop.
        center.add(request) { error in
            if let error {
                print("UNUserNotification emit failed: \(error.localizedDescription)")
            }
        }
    }

    // Show notifications even when the app is in the foreground (it always is,
    // as a menu bar accessory). Without this, UN suppresses the banner.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    // Handle a click on the notification: open WeChat.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        // Every notification we post is a WeChat priority alert, so any click
        // should bring WeChat to the front.
        MainActor.assumeIsolated {
            WeChatLauncher.open()
        }
        completionHandler()
    }
}

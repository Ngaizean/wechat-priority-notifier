import SwiftUI
import AppKit
import Combine
import WeChatPriorityNotifierCore

/// App entry point using an AppDelegate (not the SwiftUI `App` protocol).
///
/// We need AppKit because SwiftUI's `MenuBarExtra` does not expose the status
/// item frame, so we cannot center the popover under the icon. Using
/// `NSStatusItem` + `NSPopover` gives us precise positioning with an arrow.
@main
enum WeChatPriorityNotifierAppEntry {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)   // menu bar agent, no Dock icon
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppState.shared.bootstrap()
    }
}

/// Owns the shared observable objects (config + monitor) so both the menu and
/// the settings window reference the same instances.
@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var configStore: ConfigStore
    @Published var monitor: MonitorEngine
    private var iconCancellable: AnyCancellable?

    init(arguments: [String] = CommandLine.arguments) {
        let store = ConfigStore()
        self.configStore = store
        self.monitor = MonitorEngine(configStore: store)
        if arguments.contains("--send-test-notification") {
            sendTestNotificationAndQuit()
            return
        }
    }

    /// Called once on app launch: install the status bar item and start
    /// monitoring.
    func bootstrap() {
        StatusBarController.shared.install(monitor: monitor, configStore: configStore)
        // When the user edits rules, re-prime the dedupe store so a newly-added
        // contact/keyword only applies to messages arriving AFTER the edit, not
        // to messages that already exist in the DB.
        configStore.onConfigChanged = { [weak monitor] in
            monitor?.reprimeDedupe()
        }
        // Keep the status item icon in sync with monitoring state.
        iconCancellable = $monitor.sink { [weak self] _ in
            self?.refreshIconSoon()
        }
        refreshIconSoon()
        monitor.start()
    }

    private func refreshIconSoon() {
        StatusBarController.shared.refreshIcon(isMonitoring: monitor.isMonitoring)
    }

    /// Open the settings window hosted in a custom NSPanel (the `Settings`
    /// scene action is unreliable under our AppKit-based menu bar setup).
    func openSettings() {
        // Close the menu bar dropdown first so it doesn't linger on screen.
        StatusBarController.shared.closePanelFromOutside()
        if SettingsWindowController.shared.window?.isVisible == true {
            SettingsWindowController.shared.show()
            return
        }
        SettingsWindowController.shared.open(configStore: configStore, monitor: monitor)
    }

    private func sendTestNotificationAndQuit() {
        let sourceRecordId = "launch-test-\(Int(Date().timeIntervalSince1970))"
        let payload = EmittedNotification(
            title: "WeChat Priority Notifier 测试",
            subtitle: "通知链路验证",
            body: "如果免打扰开启时仍能看到这条，说明系统已放行本 App。",
            sourceRecordId: sourceRecordId
        )
        monitor.recordDiagnostic("test notification requested: sourceRecordId=\(sourceRecordId)")
        try? monitor.unEmitter.emit(payload)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            NSApp.terminate(nil)
        }
    }
}
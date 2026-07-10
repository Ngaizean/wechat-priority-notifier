import AppKit

/// Opens the WeChat app. Centralized so both the menu-bar "打开微信" action and
/// the click-on-notification handler share one reliable launch path.
///
/// `NSWorkspace.open(application:configuration:)` finds WeChat by bundle id and
/// launches it if needed, which works more reliably than shelling out to
/// `open -b` (that path silently fails on some setups).
enum WeChatLauncher {
    static let bundleIdentifier = "com.tencent.xinWeChat"

    static func open() {
        // The menu-bar panel is a non-activating panel; clicking it does NOT
        // activate our app. NSWorkspace.openApplication (and even `open -b`)
        // can be silently dropped when the frontmost app is the panel and our
        // process isn't active. Activate ourselves first so the launch call is
        // made from an active-process context, then open WeChat.
        NSApp.activate(ignoringOtherApps: true)

        // Prefer launching by bundle id: works whether or not WeChat is running.
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.openApplication(at: app, configuration: configuration) { _, error in
                if let error {
                    fallbackLaunch(error: error)
                }
            }
            return
        }
        // WeChat not registered in LaunchServices — try the standard path.
        fallbackLaunch(error: nil)
    }

    private static func fallbackLaunch(error: Error?) {
        if let error { print("open WeChat via NSWorkspace failed: \(error.localizedDescription)") }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-b", bundleIdentifier]
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            print("open WeChat fallback failed: \(error.localizedDescription)")
        }
    }
}

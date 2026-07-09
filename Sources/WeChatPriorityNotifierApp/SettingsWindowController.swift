import SwiftUI
import AppKit

/// Hosts the SwiftUI `SettingsWindow` in a custom `NSPanel`.
///
/// The standard `Settings` scene + `showSettingsWindow:` action is unreliable
/// under a `.window`-style `MenuBarExtra` with accessory activation policy
/// (the menu panel steals focus / closes before the action resolves). This
/// controller owns its own panel so the settings window opens reliably from
/// the menu.
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()

    private var panel: NSPanel?
    private var hostingController: NSHostingController<AnyView>?

    var window: NSPanel? { panel }

    func open(configStore: ConfigStore, monitor: MonitorEngine) {
        // If a panel already exists, just re-show it (and refresh its content
        // so it picks up the latest config/monitor references).
        if let panel {
            rebuildContent(configStore: configStore, monitor: monitor)
            show()
            return
        }

        let view = SettingsWindow(configStore: configStore, monitor: monitor)
            .erased()
        let controller = NSHostingController(rootView: view)
        self.hostingController = controller

        let contentRect = NSRect(x: 0, y: 0, width: 620, height: 460)
        let panel = NSPanel(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.contentViewController = controller
        // Make it look like a standard utility/settings window.
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false

        // Explicitly center on the main screen. `NSWindow.center()` centers
        // relative to the frontmost window, which is unreliable under our
        // accessory (no-Dock) activation policy — so compute the visible-frame
        // center ourselves.
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        let size = NSSize(width: 620, height: 460)
        panel.setFrame(
            NSRect(
                x: visible.midX - size.width / 2,
                y: visible.midY - size.height / 2,
                width: size.width,
                height: size.height
            ),
            display: true
        )

        self.panel = panel

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func show() {
        guard let panel else { return }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func rebuildContent(configStore: ConfigStore, monitor: MonitorEngine) {
        let view = SettingsWindow(configStore: configStore, monitor: monitor)
            .erased()
        hostingController?.rootView = view
    }
}

private extension View {
    /// Erase type so the hosting controller can be reused across rebuilds.
    func erased() -> AnyView { AnyView(self) }
}

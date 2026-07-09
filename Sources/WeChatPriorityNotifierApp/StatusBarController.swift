import SwiftUI
import AppKit
import QuartzCore   // CACurrentMediaTime

/// Owns the menu bar status item and a borderless panel that appears directly
/// under it when clicked — no popover arrow, top edge flush against the menu
/// bar.
///
/// We position a borderless `NSPanel` (`.borderless` style) so the panel's top
/// edge sits right below the status item, horizontally centered on the icon.
/// A custom subclass sets `flipped`/`accessibility` flags; the panel floats at
/// the status level and closes on outside click via a global event monitor.
@MainActor
final class StatusBarController: NSObject {
    static let shared = StatusBarController()

    private var statusItem: NSStatusItem!
    private var panel: MenuBarPanel?
    private var monitor: MonitorEngine?
    private var configStore: ConfigStore?
    private var eventMonitor: Any?

    func install(monitor: MonitorEngine, configStore: ConfigStore) {
        self.monitor = monitor
        self.configStore = configStore

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        configureButton()
    }

    func refreshIcon(isMonitoring: Bool) {
        configureButton(monitoring: isMonitoring)
    }

    private func configureButton(monitoring: Bool? = nil) {
        let on = monitoring ?? (monitor?.isMonitoring ?? false)
        if let button = statusItem?.button {
            button.image = NSImage(
                systemSymbolName: on ? "bell.badge.fill" : "bell.fill",
                accessibilityDescription: on ? "监控中" : "已暂停"
            )
            button.image?.isTemplate = true
            button.target = self
            button.action = #selector(togglePanel(_:))
        }
    }

    private func makeContentView() -> NSView {
        guard let monitor, let configStore else { return NSView() }
        let view = MenuContentView(
            monitor: monitor,
            configStore: configStore,
            openSettings: { AppState.shared.openSettings() },
            onHeightChange: { [weak self] in self?.relayoutKeepTopAnchored() }
        )
        let hosting = HeightReportingHostingView(rootView: view)
        hosting.translatesAutoresizingMaskIntoConstraints = false
        // Note: we do NOT wire hosting.onHeightChange here. Measuring every
        // layout frame during animation would fight the AppKit frame animation.
        // relayout is triggered once via MenuContentView.onChange instead.
        // Wrap in a layer-backed view that clips to a rounded rect, so the
        // borderless panel shows rounded corners.
        let container = RoundedClipView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.wantsLayer = true
        container.layer?.cornerRadius = 14
        container.layer?.masksToBounds = true
        container.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: container.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return container
    }

    @objc private func togglePanel(_ sender: AnyObject?) {
        if panel?.isVisible == true {
            closePanel()
            return
        }
        showPanel()
    }

    private func showPanel() {
        guard let button = statusItem?.button else { return }
        let screenRect = button.window?.convertToScreen(button.bounds) ?? .zero
        let screen = button.window?.screen ?? NSScreen.main ?? NSScreen.screens.first!
        // `visibleFrame.maxY` is the top edge of the usable area, i.e. the
        // BOTTOM edge of the menu bar — exactly where we want the panel's top
        // to sit.
        let menuBarBottom = screen.visibleFrame.maxY

        // Build the hosting view to measure desired size.
        let content = makeContentView()

        // Create a borderless panel at status level (above normal windows).
        let panel = MenuBarPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 520),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary]
        panel.contentView = content

        // Assign self.panel BEFORE applyAnchoredFrame: animateHeight reads
        // self.panel, so it must be set first or the very first positioning
        // pass is skipped and the panel shows at its initial (0,0) frame.
        self.panel = panel

        // Size to fit the SwiftUI content.
        applyAnchoredFrame(to: panel, content: content, screenRect: screenRect, menuBarBottom: menuBarBottom, screen: screen)

        panel.orderFrontRegardless()
        startEventMonitor()
    }

    /// Re-measure the content and resize the panel so its TOP edge stays
    /// pinned under the menu bar while only the bottom edge moves.
    private func relayoutKeepTopAnchored() {
        guard let panel, let content = panel.contentView else { return }
        guard let button = statusItem?.button,
              let screen = button.window?.screen ?? NSScreen.main else { return }
        let screenRect = button.window?.convertToScreen(button.bounds) ?? .zero
        let menuBarBottom = screen.visibleFrame.maxY
        applyAnchoredFrame(to: panel, content: content, screenRect: screenRect, menuBarBottom: menuBarBottom, screen: screen, animate: true)
    }

    /// Compute the fitting height and position the panel: top edge anchored at
    /// `menuBarBottom - gap`, horizontally centered on the icon. Only the
    /// bottom edge moves when height changes.
    private func applyAnchoredFrame(
        to panel: NSPanel,
        content: NSView,
        screenRect: NSRect,
        menuBarBottom: CGFloat,
        screen: NSScreen,
        animate: Bool = false
    ) {
        // Force layout so fittingSize reflects the current SwiftUI tree.
        content.layoutSubtreeIfNeeded()
        // The content is a RoundedClipView wrapping an NSHostingView; measure
        // the hosting view's fitting size for accurate SwiftUI sizing. We find
        // the first subview whose type name contains "HostingView" to avoid
        // generic-type erasure issues.
        let hosting = content.subviews.first { NSStringFromClass(type(of: $0)).contains("HostingView") }
        let fittingSize = hosting?.fittingSize ?? content.fittingSize
        let width: CGFloat = 320
        let height = min(max(fittingSize.height, 200), 600)
        // NOTE: do NOT call setContentSize separately — it resizes keeping the
        // bottom-left fixed, which would move the top edge. We set the final
        // frame in one shot via setFrame below, keeping the top pinned.

        let gap: CGFloat = 6
        let centerX = screenRect.midX
        var panelFrame = NSRect(
            x: centerX - width / 2,
            y: menuBarBottom - height - gap,
            width: width,
            height: height
        )
        if panelFrame.minX < screen.frame.minX + 8 {
            panelFrame.origin.x = screen.frame.minX + 8
        }
        if panelFrame.maxX > screen.frame.maxX - 8 {
            panelFrame.origin.x = screen.frame.maxX - 8 - panelFrame.width
        }

        // Drive the resize ourselves with a display link. We interpolate only
        // the height; origin.y is always recomputed as `top - height` so the
        // top edge is mathematically pinned at EVERY frame. A new request
        // simply retargets the in-flight animation (from its current height)
        // — no stacking, no stale animator proxy to cancel.
        let top = panelFrame.maxY   // = menuBarBottom - gap, constant
        animateHeight(to: panelFrame.height, topEdge: top, originX: panelFrame.origin.x, width: panelFrame.width)
    }

    // MARK: - Height animation (top edge pinned)

    private var heightTimer: Timer?
    private var animStartHeight: CGFloat = 0
    private var animTargetHeight: CGFloat = 0
    private var animStartTime: CFTimeInterval = 0
    private var animTopEdge: CGFloat = 0
    private var animOriginX: CGFloat = 0
    private var animWidth: CGFloat = 0
    private let animDuration: CFTimeInterval = 0.6

    /// Smoothly animate the panel's height from its current value to
    /// `targetHeight`, keeping the top edge at `topEdge` for every frame.
    /// Calling this again mid-flight just retargets from the current height
    /// (no stacking, no stale state).
    private func animateHeight(to targetHeight: CGFloat, topEdge: CGFloat, originX: CGFloat, width: CGFloat) {
        guard let panel else { return }
        animTopEdge = topEdge
        animOriginX = originX
        animWidth = width
        animTargetHeight = targetHeight

        // Always retarget from the panel's CURRENT live height so rapid
        // toggling restarts from wherever it actually is right now.
        let liveHeight = panel.frame.height
        // If the panel is not yet positioned under this top edge (e.g. a freshly
        // created panel still sitting at (0,0)), jump it to the anchored frame
        // immediately so the user never sees it slide in from the bottom-left.
        let liveTop = panel.frame.maxY
        if abs(liveTop - topEdge) > 1 {
            panel.setFrame(
                NSRect(x: originX, y: topEdge - targetHeight, width: width, height: targetHeight),
                display: true
            )
            animStartHeight = targetHeight
        } else {
            animStartHeight = liveHeight
        }
        animStartTime = CACurrentMediaTime()

        if heightTimer == nil {
            // target/action mode avoids Swift 6 sendability diagnostics that
            // closure-based Timer triggers.
            let timer = Timer(timeInterval: 1.0 / 120.0, target: self, selector: #selector(tickHeightAnimation(_:)), userInfo: nil, repeats: true)
            // Common mode so it keeps firing while the panel tracks the cursor.
            RunLoop.main.add(timer, forMode: .common)
            heightTimer = timer
        }
    }

    @objc private func tickHeightAnimation(_ timer: Timer) {
        guard let panel else { timer.invalidate(); heightTimer = nil; return }
        let elapsed = CACurrentMediaTime() - animStartTime
        var t = CGFloat(elapsed / animDuration)
        t = min(max(t, 0), 1)
        // ease-in-out (smoothstep): smooth start and end.
        let eased = t * t * (3 - 2 * t)
        let h = animStartHeight + (animTargetHeight - animStartHeight) * eased
        // Top edge pinned: origin.y = topEdge - height, every frame.
        let frame = NSRect(x: animOriginX, y: animTopEdge - h, width: animWidth, height: h)
        panel.setFrame(frame, display: true)

        if t >= 1 {
            timer.invalidate()
            heightTimer = nil
        }
    }

    private func closePanel() {
        heightTimer?.invalidate()
        heightTimer = nil
        panel?.orderOut(nil)
        panel = nil
        stopEventMonitor()
    }

    /// Public entry so other controllers (e.g. opening settings) can dismiss
    /// the menu bar dropdown.
    func closePanelFromOutside() {
        closePanel()
    }

    // MARK: Outside-click monitor

    private func startEventMonitor() {
        stopEventMonitor()
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.async {
                self?.closePanel()
            }
        }
    }

    private func stopEventMonitor() {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
    }
}

/// A borderless panel that appears above other windows at status bar level.
final class MenuBarPanel: NSPanel {
    // Allow it to become key so buttons inside receive clicks.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// A plain NSView whose only job is to clip its subviews to a rounded rect.
final class RoundedClipView: NSView {
    override var wantsUpdateLayer: Bool { true }
    override var isFlipped: Bool { false }
}

/// An `NSHostingView` that reports every change to its fitting height, so the
/// containing panel can follow SwiftUI's live layout (including in-flight
/// animations) frame-by-frame — this is what makes the panel expansion feel
/// perfectly in sync with the content instead of lagging behind.
final class HeightReportingHostingView<Content: View>: NSHostingView<Content> {
    var onHeightChange: (() -> Void)?
    private var heightObservation: NSKeyValueObservation?

    override func viewWillDraw() {
        super.viewWillDraw()
        onHeightChange?()
    }

    override func layout() {
        super.layout()
        onHeightChange?()
    }
}
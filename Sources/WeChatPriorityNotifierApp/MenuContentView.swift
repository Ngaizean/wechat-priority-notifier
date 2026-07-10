import SwiftUI
import AppKit

/// The dropdown content of the menu bar status item. Uses `.window` style in
/// the parent `MenuBarExtra`, so this is a fully custom SwiftUI view layered on
/// frosted glass.
struct MenuContentView: View {
    @ObservedObject var monitor: MonitorEngine
    @ObservedObject var configStore: ConfigStore
    let openSettings: () -> Void
    /// Called when the panel content changes height (e.g. toggling the stats
    /// help) so the hosting panel can grow downward, keeping its top edge
    /// anchored under the menu bar.
    var onHeightChange: (() -> Void)?
    @State private var showStatsHelp = false

    var body: some View {
        VStack(spacing: 0) {
            banner
            content
        }
        .frame(width: 320)
        .background(VisualEffectView(material: .popover, blendingMode: .behindWindow))
        // No SwiftUI layout animation — the panel frame is animated in AppKit
        // (StatusBarController) with the top edge mathematically pinned, so we
        // must not let SwiftUI animate the layout here (it would fight AppKit
        // and make the top edge move). The stats help content fades in via
        // opacity for a smooth feel without resizing the banner.
        .animation(nil, value: showStatsHelp)
        .onChange(of: showStatsHelp) { _ in
            DispatchQueue.main.async { onHeightChange?() }
        }
    }

    // MARK: Banner

    @ViewBuilder
    private var banner: some View {
        if monitor.dbReadable == false {
            warningBanner
        } else {
            normalBanner
        }
    }

    private var normalBanner: some View {
        HStack(spacing: 10) {
            GlowDot(color: monitor.isMonitoring ? Theme.wechatGreen : .gray)

            VStack(alignment: .leading, spacing: 1) {
                Text(monitor.isMonitoring ? "监控中" : "已暂停")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                if let last = monitor.lastPollDate {
                    Text("上次轮询 \(last, format: .dateTime.hour().minute().second())")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            Spacer()

            Button {
                if monitor.isMonitoring { monitor.stop() } else { monitor.start() }
            } label: {
                Image(systemName: monitor.isMonitoring ? "pause.fill" : "play.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.wechatGreen)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(.white))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .background(Theme.gradient)
    }

    private var warningBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.system(size: 20))
                .foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 2) {
                Text("需要完全磁盘访问权限")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                Text("App 无法读取微信通知记录")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.9))
                Button("打开系统设置") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(.white.opacity(0.25)))
                .padding(.top, 2)
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Theme.warningGradient)
    }

    // MARK: Content

    private var content: some View {
        VStack(spacing: 10) {
            statsRow

            if monitor.notificationAuthorized == false && monitor.dbReadable {
                permissionHint
            }

            recentSection

            Divider()

            footer
        }
        .padding(12)
    }

    private var statsRow: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                StatCard(title: "已处理", value: monitor.totalStats.evaluated, color: .secondary, icon: "envelope.fill")
                StatCard(title: "已通知", value: monitor.totalStats.notified, color: Theme.wechatGreen, icon: "bell.badge.fill")
                StatCard(title: "已屏蔽", value: monitor.totalStats.suppressed, color: Theme.blockRed, icon: "hand.raised.fill")
                StatCard(title: "已去重", value: monitor.totalStats.deduped, color: Theme.groupIndigo, icon: "arrow.2.squarepath")
            }
            HStack(spacing: 3) {
                Spacer()
                Button {
                    showStatsHelp.toggle()
                } label: {
                    Image(systemName: showStatsHelp ? "info.circle.fill" : "info.circle")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .frame(height: 12)

            if showStatsHelp {
                statsHelp
                    .opacity(showStatsHelp ? 1 : 0)
            }
        }
    }

    private var statsHelp: some View {
        VStack(alignment: .leading, spacing: 4) {
            helpRow(color: .secondary, icon: "envelope.fill", title: "已处理", desc: "App 从数据库读取到的微信消息总数")
            helpRow(color: Theme.wechatGreen, icon: "bell.badge.fill", title: "已通知", desc: "命中规则（重要联系人/接收词）并弹窗的消息")
            helpRow(color: Theme.blockRed, icon: "hand.raised.fill", title: "已屏蔽", desc: "未命中规则或命中屏蔽词，未弹窗的消息")
            helpRow(color: Theme.groupIndigo, icon: "arrow.2.squarepath", title: "已去重", desc: "之前已通知过的同一条消息，不重复弹窗")
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(.ultraThinMaterial))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator, lineWidth: 0.5))
    }

    private func helpRow(color: Color, icon: String, title: String, desc: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: icon).foregroundStyle(color).font(.system(size: 9)).frame(width: 12)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 10, weight: .semibold))
                Text(desc).font(.system(size: 9)).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var permissionHint: some View {
        HStack(spacing: 6) {
            Image(systemName: "bell.slash.fill").foregroundStyle(Theme.warnOrange).font(.system(size: 10))
            Text("通知未授权，免打扰下不会弹窗").font(.system(size: 10)).foregroundStyle(.secondary)
            Spacer()
            Button("修复") { openSettings() }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.wechatGreen)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.warnOrange.opacity(0.12)))
    }

    // MARK: Recent

    @ViewBuilder
    private var recentSection: some View {
        if monitor.recentNotifications.isEmpty {
            HStack {
                Image(systemName: "tray").foregroundStyle(.tertiary)
                Text("暂无已通知消息").foregroundStyle(.tertiary).font(.system(size: 11))
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 10)
        } else {
            HStack {
                Text("最近通知").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
                Spacer()
                Button {
                    monitor.clearRecentNotifications()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("清空最近通知列表")
            }

            VStack(spacing: 4) {
                ForEach(monitor.recentNotifications) { entry in
                    recentRow(entry)
                }
            }
        }
    }

    private func recentRow(_ entry: RecentEntry) -> some View {
        Button { monitor.openWeChat() } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(reasonColor(entry.reason))
                    .frame(width: 7, height: 7)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 3) {
                        Text(entry.title)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        if let subtitle = entry.subtitle {
                            Text("· \(subtitle)")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Text(reasonLabel(entry.reason))
                        .font(.system(size: 9))
                        .foregroundStyle(reasonColor(entry.reason).opacity(0.8))
                }

                Spacer()

                Text(entry.timestamp, format: .dateTime.hour().minute())
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.04)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 8) {
            // Quick links to the system notification + focus pages.
            HStack(spacing: 6) {
                quickLink(icon: "bell.badge", label: "通知设置") {
                    openSystemURL("x-apple.systempreferences:com.apple.preference.notifications")
                }
                quickLink(icon: "moon.fill", label: "免打扰") {
                    openSystemURL("x-apple.systempreferences:com.apple.preference.focus")
                }
            }

            HStack {
                Button {
                    openSettings()
                } label: {
                    Label("设置", systemImage: "slider.horizontal.3")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    if monitor.dbReadable { monitor.poll() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)
                .disabled(!monitor.dbReadable)

                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Label("退出", systemImage: "power")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.blockRed)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// A compact pill-styled button for jumping to a System Settings page.
    private func quickLink(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 9))
                Text(label).font(.system(size: 10, weight: .medium))
            }
            .padding(.horizontal, 9).padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .background(Capsule().fill(.ultraThinMaterial))
            .overlay(Capsule().stroke(.separator, lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }

    private func openSystemURL(_ scheme: String) {
        if let url = URL(string: scheme) {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Helpers

    private func reasonLabel(_ reason: String) -> String {
        switch reason {
        case "direct contact allowlisted": return "重要联系人"
        case "keyword override": return "接收关键词"
        case "blocked by keyword": return "屏蔽关键词"
        case "group always-notify": return "群全部通知"
        case "group important member": return "群重要成员"
        case "notify-all test mode": return "全量模式"
        default: return reason
        }
    }

    private func reasonColor(_ reason: String) -> Color {
        switch reason {
        case "direct contact allowlisted": return Theme.contactBlue
        case "keyword override": return Theme.allowGreen
        case "blocked by keyword": return Theme.blockRed
        case "group always-notify", "group important member": return Theme.groupIndigo
        case "notify-all test mode": return Theme.warnOrange
        default: return .gray
        }
    }
}

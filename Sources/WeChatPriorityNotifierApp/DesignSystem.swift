import SwiftUI
import AppKit

// MARK: - Theme

/// Centralized color palette and gradients ("WeChat Aurora" theme).
enum Theme {
    /// WeChat brand green.
    static let wechatGreen = Color(hex: 0x07C160)
    static let wechatGreenDark = Color(hex: 0x0FA968)
    /// Block keyword red.
    static let blockRed = Color(hex: 0xFA5151)
    /// Allow keyword green.
    static let allowGreen = Color(hex: 0x07C160)
    /// Warning / permission-missing orange.
    static let warnOrange = Color(hex: 0xFA9D3B)
    /// Direct-contact blue.
    static let contactBlue = Color(hex: 0x10AEFF)
    /// Group indigo.
    static let groupIndigo = Color(hex: 0x576B95)

    /// Primary brand gradient used on banners and prominent buttons.
    static let gradient = LinearGradient(
        colors: [wechatGreen, wechatGreenDark],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let warningGradient = LinearGradient(
        colors: [warnOrange, Color(hex: 0xE89318)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

extension Color {
    /// Initialize from a hex value like `0x07C160`.
    init(hex: UInt, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

// MARK: - Visual effect (frosted glass)

/// Wraps `NSVisualEffectView` so SwiftUI views can sit on a frosted-glass
/// background, the core of the Liquid Glass / glassmorphism look.
struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .active

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        view.isEmphasized = false
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

// MARK: - GlowDot

/// A small glowing status dot. Static glow (no animation) — repeating
/// animations cause continuous redraws in a MenuBarExtra window, which makes
/// the whole panel jitter.
struct GlowDot: View {
    let color: Color
    var size: CGFloat = 8

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .shadow(color: color.opacity(0.7), radius: 2.5)
    }
}

// MARK: - StatCard

/// A compact stat tile used in the menu banner row (processed / notified /
/// suppressed / deduped).
struct StatCard: View {
    let title: String
    let value: Int
    let color: Color
    let icon: String

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 10))
                .foregroundStyle(color)
            Text("\(value)")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(color)
                .monospacedDigit()
            Text(title)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(.ultraThinMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(color.opacity(0.25), lineWidth: 0.5)
        )
    }
}

// MARK: - GlassCard

/// A frosted card container used across the settings window.
struct GlassCard<Content: View>: View {
    var icon: String?
    var title: String?
    var accent: Color
    var content: Content

    init(icon: String? = nil, title: String? = nil, accent: Color = Theme.wechatGreen, @ViewBuilder content: () -> Content) {
        self.icon = icon
        self.title = title
        self.accent = accent
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                HStack(spacing: 7) {
                    if let icon {
                        Image(systemName: icon)
                            .foregroundStyle(accent)
                            .font(.system(size: 13, weight: .semibold))
                    }
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(accent.opacity(0.2), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
    }
}

// MARK: - GradientPill

/// A pill with a gradient fill, used for keywords / contacts.
struct GradientPill: View {
    let text: String
    var icon: String?
    var gradient: LinearGradient
    var onRemove: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon).font(.system(size: 8))
            }
            Text(text).font(.system(size: 11, weight: .medium))
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .foregroundStyle(.white)
        .background(Capsule().fill(gradient))
        .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 0.5))
    }
}

// MARK: - PillFlow (wrapping layout, themed)

struct PillFlow: View {
    let items: [String]
    var icon: String?
    var gradient: LinearGradient
    var onRemove: (String) -> Void

    var body: some View {
        FlowLayout(spacing: 6, lineSpacing: 6) {
            ForEach(items, id: \.self) { item in
                GradientPill(text: item, icon: icon, gradient: gradient, onRemove: { onRemove(item) })
            }
        }
    }
}

// MARK: - FlowLayout

/// Simple wrapping flow layout for pill tags.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            totalWidth = max(totalWidth, x)
        }
        return CGSize(width: min(totalWidth, maxWidth), height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x: CGFloat = bounds.minX
        var y: CGFloat = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.minX + bounds.width && x > bounds.minX {
                x = bounds.minX
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

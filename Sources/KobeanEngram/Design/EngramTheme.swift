import AppKit
import KobeanEngramCore
import SwiftUI

// MARK: - KobeanEngram Design Tokens

public enum EngramTheme {
    // Brand palette harmonized with the KobeanEngram app icon (Sapphire -> Indigo -> Violet + Synaptic Cyan)
    public static let brandSapphire = Color(red: 0.21, green: 0.46, blue: 0.96)
    public static let brandIndigo   = Color(red: 0.37, green: 0.32, blue: 0.95)
    public static let brandViolet   = Color(red: 0.54, green: 0.27, blue: 0.92)
    public static let synapticCyan  = Color(red: 0.22, green: 0.74, blue: 0.97)
    public static let warmAmber     = Color(red: 0.96, green: 0.62, blue: 0.14)
    public static let emerald       = Color(red: 0.16, green: 0.76, blue: 0.52)
    public static let coralRed      = Color(red: 0.94, green: 0.32, blue: 0.36)

    public static var brandGradient: LinearGradient {
        LinearGradient(
            colors: [brandSapphire, brandIndigo, brandViolet],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    public static var horizontalBrandGradient: LinearGradient {
        LinearGradient(
            colors: [brandSapphire, brandViolet],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    public static var subtleAccentGlow: LinearGradient {
        LinearGradient(
            colors: [brandSapphire.opacity(0.18), brandViolet.opacity(0.14)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    // Adaptive surface tokens for both Dark & Light macOS appearances
    public static func canvasBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.085, green: 0.092, blue: 0.118)
            : Color(red: 0.965, green: 0.970, blue: 0.985)
    }

    public static func sidebarBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.070, green: 0.076, blue: 0.100)
            : Color(red: 0.942, green: 0.949, blue: 0.972)
    }

    public static func elevatedSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.122, green: 0.132, blue: 0.168)
            : Color.white
    }

    public static func secondarySurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.102, green: 0.110, blue: 0.142)
            : Color(red: 0.948, green: 0.955, blue: 0.976)
    }

    public static func recessedSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.068, green: 0.074, blue: 0.098)
            : Color(red: 0.935, green: 0.944, blue: 0.968)
    }

    public static func codeSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.060, green: 0.067, blue: 0.090)
            : Color(red: 0.945, green: 0.952, blue: 0.974)
    }

    public static func subtleBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.085)
            : Color.black.opacity(0.08)
    }

    public static func strongBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.15)
            : Color.black.opacity(0.14)
    }

    public static func hoverFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.055)
            : Color.black.opacity(0.045)
    }

    public static func selectionFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? brandSapphire.opacity(0.20)
            : brandSapphire.opacity(0.12)
    }

    public static func cardShadow(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.black.opacity(0.32)
            : Color(red: 0.12, green: 0.16, blue: 0.30).opacity(0.06)
    }
}

// MARK: - Domain Color & Icon Semantics

public extension MemoryTier {
    var themeColor: Color {
        switch self {
        case .core:     return EngramTheme.warmAmber
        case .semantic: return EngramTheme.brandSapphire
        case .episodic: return EngramTheme.emerald
        case .session:  return EngramTheme.brandViolet
        }
    }

    var themeIcon: String {
        switch self {
        case .core:     return "pin.circle.fill"
        case .semantic: return "sparkles"
        case .episodic: return "calendar.badge.clock"
        case .session:  return "bubble.left.and.text.bubble.right.fill"
        }
    }
}

public extension MemoryItemKind {
    var themeColor: Color {
        switch self {
        case .rule:       return EngramTheme.warmAmber
        case .decision:   return EngramTheme.brandViolet
        case .preference: return EngramTheme.synapticCyan
        case .fact:       return EngramTheme.brandSapphire
        case .fix:        return EngramTheme.emerald
        case .todo:       return .pink
        case .note:       return .secondary
        }
    }

    var themeIcon: String {
        switch self {
        case .rule:       return "shield.checkered"
        case .decision:   return "arrow.triangle.branch"
        case .preference: return "slider.horizontal.3"
        case .fact:       return "lightbulb.fill"
        case .fix:        return "wrench.and.screwdriver.fill"
        case .todo:       return "checklist"
        case .note:       return "note.text"
        }
    }
}

public extension ProviderKind {
    var brandColor: Color {
        switch self {
        case .openAI:         return Color(red: 0.09, green: 0.68, blue: 0.54)
        case .anthropic:      return Color(red: 0.85, green: 0.46, blue: 0.28)
        case .geminiAPI:      return Color(red: 0.26, green: 0.52, blue: 0.96)
        case .ollama:         return Color(red: 0.35, green: 0.72, blue: 0.84)
        case .openRouter:     return Color(red: 0.70, green: 0.34, blue: 0.92)
        case .customOpenAI:   return Color(red: 0.46, green: 0.54, blue: 0.74)
        case .claudeCLI:      return Color(red: 0.86, green: 0.48, blue: 0.29)
        case .geminiCLI:      return Color(red: 0.24, green: 0.56, blue: 0.98)
        case .antigravityCLI: return EngramTheme.brandViolet
        case .codexCLI:       return Color(red: 0.14, green: 0.72, blue: 0.58)
        case .copilotCLI:     return Color(red: 0.52, green: 0.40, blue: 0.96)
        case .openCodeCLI:    return Color(red: 0.20, green: 0.68, blue: 0.88)
        case .customCLI:      return Color(red: 0.55, green: 0.60, blue: 0.72)
        }
    }
}

public extension ProviderAuthState {
    var themeColor: Color {
        switch self {
        case .ready:       return EngramTheme.emerald
        case .needsAuth:   return EngramTheme.warmAmber
        case .unavailable: return EngramTheme.coralRed
        case .checking:    return .secondary
        }
    }
}

public extension LegacyAISource {
    var brandColor: Color {
        switch self {
        case .geminiCLI:        return Color(red: 0.26, green: 0.54, blue: 0.98)
        case .antigravityCLI:   return EngramTheme.brandViolet
        case .copilotCLI:       return Color(red: 0.52, green: 0.40, blue: 0.96)
        case .openCodeCLI:      return Color(red: 0.20, green: 0.68, blue: 0.88)
        case .claudeCode:       return Color(red: 0.86, green: 0.48, blue: 0.29)
        case .codexCLI:         return Color(red: 0.14, green: 0.72, blue: 0.58)
        case .lmStudio:         return Color(red: 0.44, green: 0.48, blue: 0.96)
        case .ollamaDesktop:    return Color(red: 0.35, green: 0.72, blue: 0.84)
        case .aider:            return Color(red: 0.24, green: 0.76, blue: 0.48)
        case .workspaceContext: return EngramTheme.warmAmber
        case .chatGPTExport:    return Color(red: 0.09, green: 0.68, blue: 0.54)
        case .claudeExport:     return Color(red: 0.85, green: 0.46, blue: 0.28)
        case .customFile:       return .secondary
        }
    }
}

// MARK: - Brand Mark

public struct EngramBrandMark: View {
    var size: CGFloat = 34
    var showGlow: Bool = false

    public init(size: CGFloat = 34, showGlow: Bool = false) {
        self.size = size
        self.showGlow = showGlow
    }

    public var body: some View {
        ZStack {
            if showGlow {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                EngramTheme.synapticCyan.opacity(0.32),
                                EngramTheme.brandViolet.opacity(0.16),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: size * 0.1,
                            endRadius: size * 1.15
                        )
                    )
                    .frame(width: size * 2.1, height: size * 2.1)
                    .allowsHitTesting(false)
            }

            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.12, green: 0.20, blue: 0.48),
                            EngramTheme.brandSapphire,
                            EngramTheme.brandViolet
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size, height: size)
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                        .fill(
                            RadialGradient(
                                colors: [EngramTheme.synapticCyan.opacity(0.34), .clear],
                                center: UnitPoint(x: 0.55, y: 0.32),
                                startRadius: 1,
                                endRadius: size * 0.62
                            )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.24), lineWidth: max(0.8, size * 0.025))
                )
                .shadow(color: EngramTheme.brandIndigo.opacity(0.38), radius: size * 0.22, y: size * 0.08)

            Image(systemName: "brain.filled.head.profile")
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.white, Color(red: 0.84, green: 0.94, blue: 1.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Elevated Card Container

public struct EngramCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    let cornerRadius: CGFloat
    let padding: CGFloat
    let accentBorder: Color?
    @ViewBuilder let content: () -> Content

    public init(
        cornerRadius: CGFloat = 14,
        padding: CGFloat = 16,
        accentBorder: Color? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.padding = padding
        self.accentBorder = accentBorder
        self.content = content
    }

    public var body: some View {
        content()
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(EngramTheme.elevatedSurface(colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        accentBorder ?? EngramTheme.subtleBorder(colorScheme),
                        lineWidth: 1
                    )
            )
            .shadow(color: EngramTheme.cardShadow(colorScheme), radius: 8, y: 3)
    }
}

// MARK: - Section Header

public struct EngramSectionHeader<Trailing: View>: View {
    let icon: String
    let iconColor: Color
    let title: String
    let subtitle: String?
    @ViewBuilder let trailing: () -> Trailing

    public init(
        icon: String,
        iconColor: Color = EngramTheme.brandSapphire,
        title: String,
        subtitle: String? = nil,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.icon = icon
        self.iconColor = iconColor
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(iconColor.opacity(0.14))
                    .frame(width: 30, height: 30)
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(iconColor)
            }

            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 8)
            trailing()
        }
    }
}

// MARK: - Pill Badges & Status Dots

public struct EngramPill: View {
    let text: String
    var icon: String? = nil
    var dotColor: Color? = nil
    var tint: Color = EngramTheme.brandSapphire
    var fontSize: CGFloat = 10.5

    public init(
        _ text: String,
        icon: String? = nil,
        dotColor: Color? = nil,
        tint: Color = EngramTheme.brandSapphire,
        fontSize: CGFloat = 10.5
    ) {
        self.text = text
        self.icon = icon
        self.dotColor = dotColor
        self.tint = tint
        self.fontSize = fontSize
    }

    public var body: some View {
        HStack(spacing: 4.5) {
            if let dotColor {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
            }
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: fontSize - 0.5, weight: .semibold))
            }
            Text(text)
                .font(.system(size: fontSize, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(tint.opacity(0.13), in: Capsule())
        .overlay(Capsule().strokeBorder(tint.opacity(0.22), lineWidth: 0.75))
    }
}

public struct EngramFilterPill: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    let title: String
    var icon: String? = nil
    var count: Int? = nil
    var accent: Color = EngramTheme.brandSapphire
    let isSelected: Bool
    let action: () -> Void

    public init(
        title: String,
        icon: String? = nil,
        count: Int? = nil,
        accent: Color = EngramTheme.brandSapphire,
        isSelected: Bool,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.icon = icon
        self.count = count
        self.accent = accent
        self.isSelected = isSelected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 10.5, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                if let count {
                    Text("\(count)")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            (isSelected ? accent : Color.secondary).opacity(isSelected ? 0.22 : 0.13),
                            in: Capsule()
                        )
                }
            }
            .foregroundStyle(isSelected ? accent : .primary.opacity(0.85))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(
                        isSelected
                            ? accent.opacity(colorScheme == .dark ? 0.22 : 0.13)
                            : (isHovered ? EngramTheme.hoverFill(colorScheme) : EngramTheme.elevatedSurface(colorScheme))
                    )
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isSelected ? accent.opacity(0.45) : EngramTheme.subtleBorder(colorScheme),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .animation(.easeOut(duration: 0.14), value: isSelected)
    }
}

// MARK: - Unified Search Field

public struct EngramSearchField: View {
    @Environment(\.colorScheme) private var colorScheme
    let placeholder: String
    @Binding var text: String
    @FocusState private var isFocused: Bool

    public init(_ placeholder: String, text: Binding<String>) {
        self.placeholder = placeholder
        self._text = text
    }

    public var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isFocused ? EngramTheme.brandSapphire : .secondary)

            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .focused($isFocused)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(EngramTheme.recessedSurface(colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(
                    isFocused ? EngramTheme.brandSapphire.opacity(0.65) : EngramTheme.subtleBorder(colorScheme),
                    lineWidth: isFocused ? 1.25 : 1
                )
        )
        .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

// MARK: - Custom Button Styles

public struct EngramPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var compact: Bool = false

    public init(compact: Bool = false) {
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 12.5, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, compact ? 11 : 14)
            .padding(.vertical, compact ? 6 : 7.5)
            .background(
                RoundedRectangle(cornerRadius: compact ? 8 : 9, style: .continuous)
                    .fill(EngramTheme.horizontalBrandGradient)
                    .opacity(isEnabled ? (configuration.isPressed ? 0.86 : 1.0) : 0.42)
            )
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 8 : 9, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
            )
            .shadow(
                color: isEnabled ? EngramTheme.brandIndigo.opacity(configuration.isPressed ? 0.16 : 0.30) : .clear,
                radius: configuration.isPressed ? 3 : 6,
                y: configuration.isPressed ? 1 : 2
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

public struct EngramSecondaryButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    var compact: Bool = false

    public init(compact: Bool = false) {
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11.5 : 12.5, weight: .medium))
            .foregroundStyle(.primary.opacity(isEnabled ? 0.92 : 0.45))
            .padding(.horizontal, compact ? 10 : 12)
            .padding(.vertical, compact ? 5.5 : 7)
            .background(
                RoundedRectangle(cornerRadius: compact ? 8 : 9, style: .continuous)
                    .fill(
                        configuration.isPressed
                            ? EngramTheme.hoverFill(colorScheme)
                            : EngramTheme.elevatedSurface(colorScheme)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 8 : 9, style: .continuous)
                    .strokeBorder(EngramTheme.strongBorder(colorScheme), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

public struct EngramIconButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    let systemName: String
    var isActive: Bool = false
    var activeColor: Color = EngramTheme.brandSapphire
    var helpText: String = ""
    let action: () -> Void

    public init(
        _ systemName: String,
        isActive: Bool = false,
        activeColor: Color = EngramTheme.brandSapphire,
        help: String = "",
        action: @escaping () -> Void
    ) {
        self.systemName = systemName
        self.isActive = isActive
        self.activeColor = activeColor
        self.helpText = help
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isActive ? activeColor : (isHovered ? .primary : .secondary))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            isActive
                                ? activeColor.opacity(colorScheme == .dark ? 0.22 : 0.13)
                                : (isHovered ? EngramTheme.hoverFill(colorScheme) : Color.clear)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(isActive ? activeColor.opacity(0.35) : Color.clear, lineWidth: 0.8)
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(helpText)
        .animation(.easeOut(duration: 0.12), value: isHovered)
    }
}

// MARK: - Editorial Empty State

public struct EngramEmptyState: View {
    let icon: String
    let title: String
    let subtitle: String
    var accent: Color = EngramTheme.brandSapphire

    public init(icon: String, title: String, subtitle: String, accent: Color = EngramTheme.brandSapphire) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.accent = accent
    }

    public var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [accent.opacity(0.20), accent.opacity(0.02), .clear],
                            center: .center,
                            startRadius: 4,
                            endRadius: 44
                        )
                    )
                    .frame(width: 84, height: 84)

                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(accent.opacity(0.13))
                    .frame(width: 50, height: 50)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(accent.opacity(0.25), lineWidth: 1)
                    )

                Image(systemName: icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(accent)
            }

            VStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 14.5, weight: .semibold))
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Pulsing Activity Dot

public struct EngramPulsingDot: View {
    let color: Color
    var size: CGFloat = 8
    @State private var pulse = false

    public init(color: Color, size: CGFloat = 8) {
        self.color = color
        self.size = size
    }

    public var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.32))
                .frame(width: size * 2.0, height: size * 2.0)
                .scaleEffect(pulse ? 1.15 : 0.65)
                .opacity(pulse ? 0.0 : 0.75)
            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .frame(width: size * 2.0, height: size * 2.0)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: false)) {
                pulse = true
            }
        }
    }
}

// MARK: - Relative Time Formatter

public enum EngramFormatters {
    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()

    public static func shortRelative(_ date: Date) -> String {
        let seconds = abs(Date().timeIntervalSince(date))
        if seconds < 45 { return "now" }
        return relativeFormatter.localizedString(for: date, relativeTo: Date())
    }
}

// MARK: - Wikilink Navigation Helper

@MainActor
public extension AppState {
    func openWikilink(_ rawTarget: String) {
        let cleaned = rawTarget
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\", with: "/")
        guard !cleaned.isEmpty else { return }

        let lowered = cleaned.lowercased()
        let withMD = lowered.hasSuffix(".md") ? lowered : "\(lowered).md"

        if let match = vaultDocuments.first(where: { doc in
            let pathLower = doc.relativePath.lowercased()
            let baseLower = URL(fileURLWithPath: doc.relativePath).deletingPathExtension().lastPathComponent.lowercased()
            return pathLower == lowered
                || pathLower == withMD
                || pathLower == "topics/\(withMD)"
                || pathLower == "logbook/\(withMD)"
                || pathLower == "sessions/\(withMD)"
                || baseLower == lowered
                || doc.title.lowercased() == lowered
        }) {
            selectedDocumentPath = match.relativePath
            selectedDestination = .vault
            flashStatus("Opened \(match.relativePath)")
        } else {
            selectedDestination = .vault
            flashStatus("No note found for [[\(cleaned)]]")
        }
    }
}

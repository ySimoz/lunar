import AppKit
import SwiftUI

/// Adaptive Warm Paper (Light) & Lunar Slate (Dark) color tokens matching the approved Figma system.
public struct LunarPalette: Sendable {
    public let canvas: Color
    public let surface: Color
    public let raised: Color
    public let textPrimary: Color
    public let textSecondary: Color
    public let textMuted: Color
    public let hairline: Color
    public let accent: Color
    public let primaryButtonFill: Color
    public let primaryButtonInk: Color

    public init(for scheme: ColorScheme) {
        if scheme == .light {
            canvas = Color(red: 247 / 255, green: 245 / 255, blue: 240 / 255)        // #F7F5F0
            surface = Color(red: 252 / 255, green: 251 / 255, blue: 248 / 255)       // #FCFBF8
            raised = Color(red: 239 / 255, green: 236 / 255, blue: 228 / 255)        // #EFECE4
            textPrimary = Color(red: 28 / 255, green: 26 / 255, blue: 23 / 255)      // #1C1A17
            textSecondary = Color(red: 87 / 255, green: 81 / 255, blue: 72 / 255)    // #575148
            textMuted = Color(red: 122 / 255, green: 115 / 255, blue: 104 / 255)     // #7A7368
            hairline = Color(red: 28 / 255, green: 26 / 255, blue: 23 / 255).opacity(0.065)
            accent = Color(red: 46 / 255, green: 74 / 255, blue: 107 / 255)         // #2E4A6B
            primaryButtonFill = Color(red: 28 / 255, green: 26 / 255, blue: 23 / 255) // #1C1A17
            primaryButtonInk = Color(red: 252 / 255, green: 251 / 255, blue: 248 / 255)
        } else {
            canvas = Color(red: 17 / 255, green: 18 / 255, blue: 21 / 255)          // #111215
            surface = Color(red: 23 / 255, green: 25 / 255, blue: 30 / 255)         // #17191E
            raised = Color(red: 33 / 255, green: 36 / 255, blue: 43 / 255)          // #21242B
            textPrimary = Color(red: 241 / 255, green: 242 / 255, blue: 246 / 255)   // #F1F2F6
            textSecondary = Color(red: 157 / 255, green: 162 / 255, blue: 176 / 255) // #9DA2B0
            textMuted = Color(red: 115 / 255, green: 120 / 255, blue: 135 / 255)     // #737887
            hairline = Color(red: 241 / 255, green: 242 / 255, blue: 246 / 255).opacity(0.07)
            accent = Color(red: 155 / 255, green: 184 / 255, blue: 218 / 255)       // #9BB8DA
            primaryButtonFill = Color(red: 236 / 255, green: 238 / 255, blue: 242 / 255) // #ECEEF2
            primaryButtonInk = Color(red: 17 / 255, green: 18 / 255, blue: 21 / 255)
        }
    }
}

/// Design tokens, Swiss Mechanical pointer detents, and macOS Liquid Glass modifiers.
public enum LunarTokens {
    public static let space1: CGFloat = 4
    public static let space2: CGFloat = 8
    public static let space3: CGFloat = 12
    public static let space4: CGFloat = 16
    public static let space5: CGFloat = 20
    public static let space6: CGFloat = 24
    public static let space8: CGFloat = 32

    public static let controlRadius: CGFloat = 10
    public static let cardRadius: CGFloat = 16
    public static let panelRadius: CGFloat = 20
    public static let dockRadius: CGFloat = 18

    /// Swiss Mechanical crisp press down (75ms) & smooth release (160ms).
    public static let pressAnimation: Animation = .easeOut(duration: 0.08)
    public static let hoverAnimation: Animation = .easeOut(duration: 0.13)
    public static let unfoldAnimation: Animation = .timingCurve(0.23, 1.0, 0.32, 1.0, duration: 0.28)
    public static let crossfadeAnimation: Animation = .timingCurve(0.23, 1.0, 0.32, 1.0, duration: 0.18)

    public static let neutralHighlight = Color.primary.opacity(0.78)
    public static let neutralTrack = Color.primary.opacity(0.08)

    public static func hairlineBorder() -> Color {
        Color.primary.opacity(0.07)
    }

    public static func accent(_ scheme: ColorScheme) -> Color {
        LunarPalette(for: scheme).accent
    }

    public static func accent(for scheme: ColorScheme) -> Color {
        LunarPalette(for: scheme).accent
    }

    public static func hairline(_ scheme: ColorScheme) -> Color {
        LunarPalette(for: scheme).hairline
    }

    public static func cardFont(family: String, size: CGFloat) -> Font {
        switch family.lowercased() {
        case "sans":
            return .system(size: size, weight: .regular, design: .default)
        case "mono":
            return .system(size: size, weight: .regular, design: .monospaced)
        case "literata":
            return .custom("Literata", size: size)
        case "stix":
            return .custom("STIX Two Text", size: size)
        default:
            return .system(size: size, weight: .regular, design: .serif)
        }
    }
}

/// Native macOS Force Touch trackpad haptics for tactile commits.
@MainActor
public enum LunarHaptics {
    public static func performSelection(enabled: Bool = true) {
        guard enabled else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    public static func performCommit(enabled: Bool = true) {
        guard enabled else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }
}

/// Solid monochrome primary action pill (zero outline boxes, Swiss Mechanical press detent).
public struct LunarPrimaryButtonStyle: ButtonStyle {
    public var compact: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    public init(compact: Bool = false) {
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        let p = LunarPalette(for: colorScheme)
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .medium))
            .foregroundStyle(p.primaryButtonInk)
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 5 : 7)
            .background(
                p.primaryButtonFill.opacity(isHovered ? 0.90 : 1.0),
                in: Capsule(style: .continuous)
            )
            .opacity(isEnabled ? 1.0 : 0.42)
            .scaleEffect(configuration.isPressed && isEnabled ? 0.976 : 1.0)
            .offset(y: configuration.isPressed && isEnabled ? 1.0 : 0)
            .animation(LunarTokens.pressAnimation, value: configuration.isPressed)
            .animation(LunarTokens.hoverAnimation, value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// Borderless translucent raised surface pill (zero outline boxes, Swiss Mechanical press detent).
public struct LunarGlassButtonStyle: ButtonStyle {
    public var compact: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    public init(compact: Bool = false) {
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        let p = LunarPalette(for: colorScheme)
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .medium))
            .foregroundStyle(isEnabled ? p.textPrimary : p.textMuted)
            .padding(.horizontal, compact ? 12 : 15)
            .padding(.vertical, compact ? 5 : 7)
            .background(
                p.raised.opacity(isHovered ? 1.0 : 0.85),
                in: Capsule(style: .continuous)
            )
            .opacity(isEnabled ? 1.0 : 0.45)
            .scaleEffect(configuration.isPressed && isEnabled ? 0.976 : 1.0)
            .offset(y: configuration.isPressed && isEnabled ? 1.0 : 0)
            .animation(LunarTokens.pressAnimation, value: configuration.isPressed)
            .animation(LunarTokens.hoverAnimation, value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// Quiet borderless toolbar / inline ghost action.
public struct LunarGhostButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        let p = LunarPalette(for: colorScheme)
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(isEnabled ? (isHovered ? p.textPrimary : p.textSecondary) : p.textMuted)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                isHovered ? p.raised.opacity(0.65) : Color.clear,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .opacity(isEnabled ? 1.0 : 0.45)
            .scaleEffect(configuration.isPressed && isEnabled ? 0.978 : 1.0)
            .offset(y: configuration.isPressed && isEnabled ? 1.0 : 0)
            .animation(LunarTokens.pressAnimation, value: configuration.isPressed)
            .animation(LunarTokens.hoverAnimation, value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// Borderless elevated tonal surface card (no outline boxes; soft ambient lift in light mode).
public struct LunarSurfaceCardModifier: ViewModifier {
    public var cornerRadius: CGFloat
    public var isSelected: Bool
    public var isHovered: Bool
    @Environment(\.colorScheme) private var colorScheme

    public init(
        cornerRadius: CGFloat = LunarTokens.cardRadius,
        isSelected: Bool = false,
        isHovered: Bool = false
    ) {
        self.cornerRadius = cornerRadius
        self.isSelected = isSelected
        self.isHovered = isHovered
    }

    public func body(content: Content) -> some View {
        let p = LunarPalette(for: colorScheme)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(
                isHovered ? p.raised.opacity(colorScheme == .dark ? 0.72 : 0.65) : p.surface,
                in: shape
            )
            .overlay {
                if isSelected {
                    shape.strokeBorder(p.accent.opacity(0.55), lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .light ? (isHovered ? 0.08 : 0.04) : (isHovered ? 0.28 : 0.16)),
                radius: isHovered ? 12 : 8,
                y: isHovered ? 4 : 2
            )
            .animation(LunarTokens.hoverAnimation, value: isHovered)
    }
}

/// Native macOS 26+ Liquid Glass dock modifier with `.ultraThinMaterial` fallback on macOS 14–15.
public struct LunarLiquidGlassDockModifier: ViewModifier {
    public var cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    public init(cornerRadius: CGFloat = LunarTokens.dockRadius) {
        self.cornerRadius = cornerRadius
    }

    @ViewBuilder
    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let p = LunarPalette(for: colorScheme)
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content
                .background(p.surface.opacity(0.55), in: shape)
                .glassEffect(.regular.interactive(), in: shape)
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.32 : 0.10), radius: 18, y: 8)
        } else {
            fallbackDock(content: content, shape: shape, p: p)
        }
        #else
        fallbackDock(content: content, shape: shape, p: p)
        #endif
    }

    private func fallbackDock(content: Content, shape: RoundedRectangle, p: LunarPalette) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(p.surface.opacity(0.65))
                }
            }
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.32 : 0.10), radius: 18, y: 8)
    }
}

/// Adaptive window vibrancy using Warm Paper (Light) and Lunar Slate (Dark).
public struct LunarWindowVibrancyModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    public init() {}

    public func body(content: Content) -> some View {
        let p = LunarPalette(for: colorScheme)
        if #available(macOS 15.0, *) {
            content
                .background {
                    p.canvas.opacity(0.84)
                        .ignoresSafeArea(.all)
                }
                .containerBackground(.regularMaterial, for: .window)
        } else {
            content
                .background {
                    ZStack {
                        Rectangle().fill(.regularMaterial)
                        Rectangle().fill(p.canvas.opacity(0.84))
                    }
                    .ignoresSafeArea(.all)
                }
        }
    }
}

public extension View {
    func lunarSurfaceCard(
        cornerRadius: CGFloat = LunarTokens.cardRadius,
        isSelected: Bool = false,
        isHovered: Bool = false
    ) -> some View {
        modifier(LunarSurfaceCardModifier(cornerRadius: cornerRadius, isSelected: isSelected, isHovered: isHovered))
    }

    func lunarLiquidGlassDock(cornerRadius: CGFloat = LunarTokens.dockRadius) -> some View {
        modifier(LunarLiquidGlassDockModifier(cornerRadius: cornerRadius))
    }

    func lunarWindowVibrancy() -> some View {
        modifier(LunarWindowVibrancyModifier())
    }

    @ViewBuilder
    func lunarSuppressTopScrollEdge() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.scrollEdgeEffectHidden(true, for: .top)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

public extension SearchFieldPlacement {
    static var lunarToolbar: SearchFieldPlacement {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            return .toolbarPrincipal
        }
        #endif
        return .toolbar
    }
}

private struct HorizontalFillCapsule: Shape {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let clamped = min(max(progress, 0), 1)
        let width = max(0, rect.width * clamped)
        guard width > 0 else { return Path() }
        return Capsule(style: .continuous).path(in: CGRect(x: 0, y: 0, width: width, height: rect.height))
    }
}

/// Precision 2pt mastery hairline matching Figma (`DeckCard` track).
public struct MasteryBar: View {
    public let progress: Double
    @Environment(\.colorScheme) private var colorScheme

    public init(progress: Double) {
        self.progress = min(max(progress, 0), 1)
    }

    public var body: some View {
        let p = LunarPalette(for: colorScheme)
        ZStack(alignment: .leading) {
            Capsule(style: .continuous)
                .fill(p.raised)
            HorizontalFillCapsule(progress: progress)
                .fill(p.accent)
        }
        .frame(height: 2)
        .accessibilityValue("\(Int((progress * 100).rounded())) percent")
    }
}

/// Borderless translucent dropdown menu (no outline box).
public struct LunarMenuPicker<SelectionValue: Hashable>: View {
    public struct Option: Identifiable {
        public let id: Int
        public let value: SelectionValue
        public let label: String

        public init(index: Int, value: SelectionValue, label: String) {
            self.id = index
            self.value = value
            self.label = label
        }
    }

    @Binding var selection: SelectionValue
    public let options: [Option]
    public var compact: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    public init(
        selection: Binding<SelectionValue>,
        options: [(SelectionValue, String)],
        compact: Bool = true
    ) {
        self._selection = selection
        self.options = options.enumerated().map { Option(index: $0.offset, value: $0.element.0, label: $0.element.1) }
        self.compact = compact
    }

    private var selectedLabel: String {
        options.first(where: { $0.value == selection })?.label ?? ""
    }

    public var body: some View {
        let p = LunarPalette(for: colorScheme)
        let shape = RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous)

        Menu {
            ForEach(options) { option in
                Button {
                    selection = option.value
                } label: {
                    if option.value == selection {
                        Label(option.label, systemImage: "checkmark")
                    } else {
                        Text(option.label)
                    }
                }
            }
        } label: {
            HStack(spacing: LunarTokens.space2) {
                Text(selectedLabel)
                    .font(.system(size: compact ? 12 : 13, weight: .medium))
                    .foregroundStyle(isEnabled ? p.textPrimary : p.textMuted)
                    .lineLimit(1)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(p.textSecondary)
            }
            .padding(.horizontal, compact ? 10 : 12)
            .padding(.vertical, compact ? 5 : 6)
            .background(
                p.raised.opacity(isHovered ? 1.0 : 0.78),
                in: shape
            )
            .opacity(isEnabled ? 1.0 : 0.45)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { isHovered = $0 }
    }
}

/// Borderless sliding segmented control.
public struct LunarSegmentedControl<OptionValue: Hashable>: View {
    public struct Segment: Identifiable {
        public let id: Int
        public let value: OptionValue
        public let label: String

        public init(index: Int, value: OptionValue, label: String) {
            self.id = index
            self.value = value
            self.label = label
        }
    }

    @Binding var selection: OptionValue
    public let segments: [Segment]
    public var fullWidth: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    public init(
        selection: Binding<OptionValue>,
        options: [(OptionValue, String)],
        fullWidth: Bool = false
    ) {
        self._selection = selection
        self.segments = options.enumerated().map { Segment(index: $0.offset, value: $0.element.0, label: $0.element.1) }
        self.fullWidth = fullWidth
    }

    public var body: some View {
        let p = LunarPalette(for: colorScheme)
        let trackShape = RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous)
        let pillShape = RoundedRectangle(cornerRadius: LunarTokens.controlRadius - 2, style: .continuous)

        HStack(spacing: 2) {
            ForEach(segments) { segment in
                let isActive = segment.value == selection

                Button {
                    withAnimation(LunarTokens.hoverAnimation) {
                        selection = segment.value
                    }
                } label: {
                    Text(segment.label)
                        .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                        .foregroundStyle(isActive ? p.textPrimary : p.textSecondary)
                        .padding(.horizontal, LunarTokens.space3)
                        .padding(.vertical, 5)
                        .frame(maxWidth: fullWidth ? .infinity : nil)
                        .contentShape(Rectangle())
                        .background {
                            pillShape
                                .fill(isActive ? p.surface : Color.clear)
                                .shadow(
                                    color: isActive ? .black.opacity(colorScheme == .dark ? 0.25 : 0.08) : .clear,
                                    radius: 3,
                                    y: 1
                                )
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(p.raised, in: trackShape)
        .opacity(isEnabled ? 1.0 : 0.45)
    }
}

/// Clean borderless monochrome pill switch matching Figma (`36×20`).
public struct MonochromeGlassToggleStyle: ToggleStyle {
    public var compact: Bool
    public var expandRow: Bool

    public init(compact: Bool = false, expandRow: Bool = true) {
        self.compact = compact
        self.expandRow = expandRow
    }

    public func makeBody(configuration: Configuration) -> some View {
        LunarSwitchRow(configuration: configuration, compact: compact, expandRow: expandRow)
    }
}

private struct LunarSwitchRow: View {
    let configuration: ToggleStyleConfiguration
    let compact: Bool
    let expandRow: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let p = LunarPalette(for: colorScheme)
        let trackW: CGFloat = compact ? 34 : 38
        let trackH: CGFloat = compact ? 18 : 20
        let knobSize: CGFloat = trackH - 4

        HStack(spacing: LunarTokens.space2) {
            configuration.label
                .foregroundStyle(isEnabled ? p.textPrimary : p.textMuted)
                .contentShape(Rectangle())
                .onTapGesture {
                    guard isEnabled else { return }
                    withAnimation(.easeOut(duration: 0.16)) {
                        configuration.isOn.toggle()
                    }
                }

            if expandRow {
                Spacer(minLength: LunarTokens.space3)
            }

            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(configuration.isOn ? p.primaryButtonFill : p.raised)
                    .frame(width: trackW, height: trackH)

                Circle()
                    .fill(configuration.isOn ? p.primaryButtonInk : p.textMuted)
                    .frame(width: knobSize, height: knobSize)
                    .padding(2)
            }
            .contentShape(Rectangle().inset(by: -4))
            .onTapGesture {
                guard isEnabled else { return }
                withAnimation(.easeOut(duration: 0.16)) {
                    configuration.isOn.toggle()
                }
            }
        }
        .opacity(isEnabled ? 1.0 : 0.45)
        .accessibilityElement(children: .combine)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

public extension View {
    func reportWindowFrame(onChange: @escaping (CGRect) -> Void) -> some View {
        background {
            WindowFrameReporterView(onChange: onChange)
                .allowsHitTesting(false)
        }
    }
}

public enum LunarWindowCoordinates {
    @MainActor
    public static func currentPointerLocation() -> CGPoint? {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow,
              let root = window.contentView else { return nil }
        let winPt = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        return CGPoint(x: winPt.x, y: root.bounds.height - winPt.y)
    }
}

private struct WindowFrameReporterView: NSViewRepresentable {
    let onChange: (CGRect) -> Void

    func makeNSView(context: Context) -> FrameObserverNSView {
        let view = FrameObserverNSView()
        view.onFrame = onChange
        return view
    }

    func updateNSView(_ nsView: FrameObserverNSView, context: Context) {
        nsView.onFrame = onChange
        nsView.reportIfNeeded()
    }
}

private final class FrameObserverNSView: NSView {
    var onFrame: ((CGRect) -> Void)?
    private var lastReported: CGRect = .zero

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        reportIfNeeded()
    }

    override func layout() {
        super.layout()
        reportIfNeeded()
    }

    func reportIfNeeded() {
        guard let window, let root = window.contentView else { return }
        let rect = convert(bounds, to: root)
        let flippedY = root.bounds.height - rect.maxY
        let topLeftRect = CGRect(x: rect.minX, y: flippedY, width: rect.width, height: rect.height)
        if topLeftRect != lastReported {
            lastReported = topLeftRect
            let callback = onFrame
            DispatchQueue.main.async {
                callback?(topLeftRect)
            }
        }
    }
}

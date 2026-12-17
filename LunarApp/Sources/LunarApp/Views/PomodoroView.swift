import AppKit
import SwiftUI

/// Calm Ring Clock Focus Timer with borderless Liquid Glass controls and Italian/English localization.
public struct PomodoroView: View {
    @Bindable var pomodoroVM: PomodoroViewModel
    public let l10n: L10n

    @AppStorage("lunar.showPomodoroInMenuBar") private var showPomodoroInMenuBar: Bool = true
    @State private var showSettingsPanel = false
    @State private var hitTargets = PanelHitTargets()
    @Environment(\.colorScheme) private var colorScheme

    public init(pomodoroVM: PomodoroViewModel, l10n: L10n = L10n(.en)) {
        self.pomodoroVM = pomodoroVM
        self.l10n = l10n
    }

    private func phaseName(_ phase: PomodoroPhase) -> String {
        switch phase {
        case .focus: l10n.modeFocus
        case .shortBreak: l10n.modeShortBreak
        case .longBreak: l10n.modeLongBreak
        }
    }

    public var body: some View {
        let p = LunarPalette(for: colorScheme)

        VStack(spacing: 0) {
            HStack {
                LunarSegmentedControl(
                    selection: Binding(
                        get: { pomodoroVM.mode },
                        set: { pomodoroVM.switchMode($0) }
                    ),
                    options: PomodoroPhase.allCases.map { ($0, phaseName($0)) }
                )

                Spacer()

                Button {
                    showSettingsPanel.toggle()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 28, height: 24)
                }
                .buttonStyle(LunarGlassButtonStyle(compact: true))
                .background(AnchorView { hitTargets.buttonView = $0 })
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, LunarTokens.space6)
            .padding(.top, LunarTokens.space6)
            .padding(.bottom, LunarTokens.space4)

            ScrollView {
                VStack(spacing: LunarTokens.space6) {
                    VStack(spacing: LunarTokens.space6) {
                        ZStack {
                            Circle()
                                .stroke(p.hairline, lineWidth: 6)

                            Circle()
                                .trim(from: 0, to: pomodoroVM.progressFraction)
                                .stroke(
                                    p.accent,
                                    style: StrokeStyle(lineWidth: 6, lineCap: .round)
                                )
                                .rotationEffect(.degrees(-90))
                                .animation(LunarTokens.unfoldAnimation, value: pomodoroVM.progressFraction)

                            VStack(spacing: LunarTokens.space2) {
                                Text(phaseName(pomodoroVM.mode))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(p.textSecondary)

                                Text(pomodoroVM.formattedTime)
                                    .font(.system(size: 46, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(p.textPrimary)

                                Text("\(pomodoroVM.completedSessions)")
                                    .font(.system(size: 12, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(p.textMuted)
                            }
                        }
                        .frame(width: 236, height: 236)

                        HStack(spacing: LunarTokens.space3) {
                            Button {
                                pomodoroVM.reset()
                            } label: {
                                Label(l10n.resetTimer, systemImage: "arrow.counterclockwise")
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .buttonStyle(LunarGlassButtonStyle())

                            Button {
                                pomodoroVM.togglePlay()
                            } label: {
                                Label(
                                    pomodoroVM.isRunning ? l10n.pauseTimer : l10n.startTimer,
                                    systemImage: pomodoroVM.isRunning ? "pause.fill" : "play.fill"
                                )
                                .frame(minWidth: 96)
                            }
                            .buttonStyle(LunarPrimaryButtonStyle())

                            Button {
                                pomodoroVM.skip()
                            } label: {
                                Label(l10n.skipTimer, systemImage: "forward.end")
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .buttonStyle(LunarGlassButtonStyle())
                        }
                    }
                    .padding(LunarTokens.space8)
                    .frame(maxWidth: .infinity)
                    .lunarSurfaceCard(cornerRadius: LunarTokens.panelRadius)
                }
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, LunarTokens.space6)
                .padding(.bottom, LunarTokens.space6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(p.canvas)
        .navigationTitle(l10n.focusTimerTitle)
        .overlay(alignment: .top) {
            if showSettingsPanel {
                HStack {
                    Spacer()
                    timerSettingsPanel
                        .background(AnchorView { hitTargets.panelView = $0 })
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, LunarTokens.space6)
                .padding(.top, 60)
            }
        }
        .onChange(of: showSettingsPanel) { _, isOpen in
            if isOpen {
                installOutsideClickMonitor()
            } else {
                hitTargets.removeMonitor()
            }
        }
        .onDisappear {
            hitTargets.removeMonitor()
        }
        .onExitCommand {
            showSettingsPanel = false
        }
    }

    private var timerSettingsPanel: some View {
        let shape = RoundedRectangle(cornerRadius: LunarTokens.cardRadius, style: .continuous)
        let p = LunarPalette(for: colorScheme)

        return VStack(alignment: .leading, spacing: LunarTokens.space3) {
            Text(l10n.focusTimerTitle)
                .font(.system(size: 13, weight: .semibold))

            Stepper("\(l10n.modeFocus): \(pomodoroVM.focusMinutes)m", value: $pomodoroVM.focusMinutes, in: 5...90, step: 5)
                .font(.system(size: 12))
                .monospacedDigit()

            Stepper("\(l10n.modeShortBreak): \(pomodoroVM.shortBreakMinutes)m", value: $pomodoroVM.shortBreakMinutes, in: 1...30)
                .font(.system(size: 12))
                .monospacedDigit()

            Stepper("\(l10n.modeLongBreak): \(pomodoroVM.longBreakMinutes)m", value: $pomodoroVM.longBreakMinutes, in: 5...60, step: 5)
                .font(.system(size: 12))
                .monospacedDigit()

            Divider()

            Group {
                Toggle(l10n.menuBarTimerLabel, isOn: $showPomodoroInMenuBar)
                Toggle(l10n.soundEffectsLabel, isOn: $pomodoroVM.soundEnabled)
                Toggle(l10n.isItalian ? "Avvia pause automaticamente" : "Auto-start breaks", isOn: $pomodoroVM.autoStartBreaks)
            }
            .font(.system(size: 12))
            .toggleStyle(MonochromeGlassToggleStyle())
        }
        .padding(LunarTokens.space4)
        .frame(width: 260, alignment: .leading)
        .background(p.raised, in: shape)
        .overlay {
            shape.strokeBorder(p.hairline, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }

    private func installOutsideClickMonitor() {
        hitTargets.removeMonitor()
        hitTargets.monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            guard showSettingsPanel else { return event }
            let targetWindow = hitTargets.panelView?.window ?? hitTargets.buttonView?.window
            if let targetWindow, event.window !== targetWindow {
                showSettingsPanel = false
                return event
            }
            let inPanel = hitTargets.panelView.map { view in
                view.bounds.contains(view.convert(event.locationInWindow, from: nil))
            } ?? false
            let inButton = hitTargets.buttonView.map { view in
                view.bounds.contains(view.convert(event.locationInWindow, from: nil))
            } ?? false
            if !inPanel && !inButton {
                showSettingsPanel = false
            }
            return event
        }
    }
}

@MainActor
private final class PanelHitTargets {
    weak var buttonView: NSView?
    weak var panelView: NSView?
    nonisolated(unsafe) var monitor: Any?

    func removeMonitor() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}

private struct AnchorView: NSViewRepresentable {
    let onAttach: (NSView) -> Void

    func makeNSView(context: Context) -> NonHitNSView {
        let view = NonHitNSView()
        onAttach(view)
        return view
    }

    func updateNSView(_ nsView: NonHitNSView, context: Context) {
        onAttach(nsView)
    }

    final class NonHitNSView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

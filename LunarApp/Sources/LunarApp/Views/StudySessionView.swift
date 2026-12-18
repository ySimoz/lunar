import SwiftUI

public struct StudyLaunchRequest: Identifiable, Sendable {
    public let id = UUID()
    public let deck: Deck
    public let cards: [Flashcard]
    public let mode: StudyMode
    public let deckIds: [String]?
    public let deckTitles: [String]?
    public let restoredState: ActiveSessionState?

    public init(
        deck: Deck,
        cards: [Flashcard],
        mode: StudyMode = .standard,
        deckIds: [String]? = nil,
        deckTitles: [String]? = nil,
        restoredState: ActiveSessionState? = nil
    ) {
        self.deck = deck
        self.cards = cards
        self.mode = mode
        self.deckIds = deckIds
        self.deckTitles = deckTitles
        self.restoredState = restoredState
    }
}

/// Distraction-free study stage matching Figma Screen 4:
/// - Editorial Unfold reveal (hairline rule + smooth expand)
/// - Swift Glass Crossfade advance (180ms in-place dissolve)
/// - Borderless floating Liquid Glass RecallDock (no 1–4 numerals, no colored dots, no outline boxes)
public struct StudySessionView: View {
    @State private var vm: StudySessionViewModel
    @State private var showCardJump = false
    @State private var showOptions = false
    @State private var showExitPrompt = false
    @State private var isExplanationExpanded = false
    @State private var undoHandlerToken = UUID()

    public let onClose: (() -> Void)?
    public let onSessionFinished: @MainActor () async -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    public init(
        request: StudyLaunchRequest,
        preferences: UserPreferences,
        client: (any CoreClientProtocol)?,
        onClose: (() -> Void)? = nil,
        onSessionFinished: @escaping @MainActor () async -> Void
    ) {
        _vm = State(initialValue: StudySessionViewModel(
            deck: request.deck,
            cards: request.cards,
            mode: request.mode,
            deckIds: request.deckIds,
            deckTitles: request.deckTitles,
            preferences: preferences,
            client: client,
            restoredState: request.restoredState
        ))
        self.onClose = onClose
        self.onSessionFinished = onSessionFinished
    }

    private var l10n: L10n { vm.preferences.l10n }

    public var body: some View {
        let p = LunarPalette(for: colorScheme)

        VStack(spacing: 0) {
            topBar(palette: p)
            hairlineProgressStrip(palette: p)

            if vm.isCompleted {
                completionSummary(palette: p)
                    .transition(.opacity)
            } else if let card = vm.currentCard {
                ScrollView {
                    centeredStudyCard(card, palette: p)
                        .id(card.id)
                        .transition(.opacity.combined(with: .scale(scale: 0.975)))
                        .padding(.horizontal, LunarTokens.space6)
                        .padding(.vertical, LunarTokens.space8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(LunarTokens.crossfadeAnimation, value: card.id)

                bottomRecallDock(for: card, palette: p)
                    .padding(.horizontal, LunarTokens.space6)
                    .padding(.bottom, LunarTokens.space6)
            } else {
                ContentUnavailableView(
                    l10n.noCardsYet,
                    systemImage: "rectangle.stack"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(p.canvas.ignoresSafeArea(.all))
        .background { keyboardShortcutBindings }
        .task {
            await vm.startSession()
        }
        .task(id: vm.isCompleted) {
            guard !vm.isCompleted else { return }
            while !Task.isCancelled && !vm.isCompleted {
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled && !vm.isCompleted {
                    vm.tickSecond()
                }
            }
        }
        .onChange(of: vm.currentIndex) { _, _ in
            isExplanationExpanded = false
        }
        .onAppear {
            WorkspaceUndoController.shared.setStudyUndoHandler(
                id: undoHandlerToken,
                canUndo: {
                    vm.canUndo && !showExitPrompt && !showCardJump && !showOptions
                },
                performUndo: {
                    Task { await vm.undoLastRating() }
                }
            )
        }
        .onDisappear {
            WorkspaceUndoController.shared.clearStudyUndoHandler(id: undoHandlerToken)
        }
        .onChange(of: vm.canUndo) { _, _ in
            WorkspaceUndoController.shared.refreshMenuState()
        }
        .onChange(of: showExitPrompt) { _, _ in
            WorkspaceUndoController.shared.refreshMenuState()
        }
        .onChange(of: showCardJump) { _, _ in
            WorkspaceUndoController.shared.refreshMenuState()
        }
        .onChange(of: showOptions) { _, _ in
            WorkspaceUndoController.shared.refreshMenuState()
        }
        .confirmationDialog(
            l10n.leaveSessionTitle,
            isPresented: $showExitPrompt,
            titleVisibility: .visible
        ) {
            if vm.reviewedCount > 0 {
                Button(l10n.finishEarly) {
                    Task {
                        await vm.finishEarly()
                        await onSessionFinished()
                    }
                }
            }
            Button(l10n.pauseResumeLater) {
                Task {
                    await vm.pauseAndSaveForLater()
                    await onSessionFinished()
                    closeSession()
                }
            }
            Button(l10n.discardSession, role: .destructive) {
                Task {
                    await vm.discardSession()
                    await onSessionFinished()
                    closeSession()
                }
            }
            Button(l10n.cancel, role: .cancel) {}
        }
    }

    // MARK: - Top Bar & Hairline Progress

    private func topBar(palette p: LunarPalette) -> some View {
        HStack(spacing: LunarTokens.space3) {
            Button {
                handleBackAction()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                    Text(l10n.back)
                }
            }
            .buttonStyle(LunarGhostButtonStyle())

            Text(vm.deck.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(p.textPrimary)
                .lineLimit(1)

            Spacer()

            if !vm.isCompleted && vm.totalCards > 0 {
                Text("\(vm.currentIndex + 1) / \(vm.totalCards)")
                    .font(.system(size: 13, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(p.textMuted)
            }

            if vm.showTimer && !vm.isCompleted {
                Text(vm.formattedElapsedTime)
                    .font(.system(size: 12, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(p.textMuted)
            }

            Button(l10n.undo) {
                Task { await vm.undoLastRating() }
            }
            .buttonStyle(LunarGhostButtonStyle())
            .disabled(!vm.canUndo)

            Button {
                showCardJump.toggle()
            } label: {
                Image(systemName: "list.number")
                    .font(.system(size: 13, weight: .medium))
            }
            .buttonStyle(LunarGhostButtonStyle())
            .disabled(vm.isCompleted || vm.queue.isEmpty)
            .popover(isPresented: $showCardJump, arrowEdge: .bottom) {
                cardJumpPopover(palette: p)
            }

            Button {
                showOptions.toggle()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 13, weight: .medium))
            }
            .buttonStyle(LunarGhostButtonStyle())
            .popover(isPresented: $showOptions, arrowEdge: .bottom) {
                sessionOptionsPopover(palette: p)
            }
        }
        .padding(.horizontal, LunarTokens.space5)
        .padding(.vertical, LunarTokens.space3)
    }

    private func hairlineProgressStrip(palette p: LunarPalette) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(p.raised)
                Rectangle()
                    .fill(p.accent)
                    .frame(width: max(0, proxy.size.width * vm.progressFraction))
                    .animation(LunarTokens.unfoldAnimation, value: vm.progressFraction)
            }
        }
        .frame(height: 2)
    }

    // MARK: - Editorial Flashcard Sheet

    private func centeredStudyCard(_ card: Flashcard, palette p: LunarPalette) -> some View {
        VStack(alignment: .leading, spacing: LunarTokens.space4) {
            if !card.topic.isEmpty || !card.cardType.isEmpty {
                let contextLine = [card.topic, card.cardType]
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
                Text(contextLine)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(p.accent)
            }

            MathView(
                content: card.front,
                fontFamily: vm.preferences.fontFamily,
                fontSize: vm.preferences.fontSize
            )

            // Editorial Unfold: Progressive Hints
            if vm.revealedLayersCount > 0 {
                let visibleLayers = Array(card.layers.prefix(vm.revealedLayersCount))
                ForEach(Array(visibleLayers.enumerated()), id: \.element.id) { index, layer in
                    Rectangle()
                        .fill(p.hairline)
                        .frame(height: 1)

                    VStack(alignment: .leading, spacing: LunarTokens.space2) {
                        Text(layer.title.isEmpty ? "\(l10n.stepPrefix) \(index + 1)" : layer.title)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(p.textMuted)

                        MathView(
                            content: layer.content,
                            fontFamily: vm.preferences.fontFamily,
                            fontSize: vm.preferences.fontSize
                        )
                    }
                    .transition(.opacity.combined(with: .offset(y: 6)))
                }
            }

            // Editorial Unfold: Answer
            if vm.isAnswerRevealed {
                Rectangle()
                    .fill(p.hairline)
                    .frame(height: 1)

                VStack(alignment: .leading, spacing: LunarTokens.space2) {
                    Text(l10n.answerHeading)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(p.accent)

                    MathView(
                        content: card.back,
                        fontFamily: vm.preferences.fontFamily,
                        fontSize: vm.preferences.fontSize
                    )
                }
                .transition(.opacity.combined(with: .offset(y: 8)))

                if !card.explanation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Rectangle()
                        .fill(p.hairline)
                        .frame(height: 1)

                    DisclosureGroup(l10n.notesDisclosure, isExpanded: $isExplanationExpanded) {
                        MathView(
                            content: card.explanation,
                            fontFamily: vm.preferences.fontFamily,
                            fontSize: "sm"
                        )
                        .padding(.top, LunarTokens.space2)
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(p.textSecondary)
                }
            }
        }
        .padding(LunarTokens.space8)
        .frame(maxWidth: 680, alignment: .leading)
        .lunarSurfaceCard(cornerRadius: LunarTokens.panelRadius)
        .frame(maxWidth: .infinity)
        .animation(LunarTokens.unfoldAnimation, value: vm.revealedLayersCount)
        .animation(LunarTokens.unfoldAnimation, value: vm.isAnswerRevealed)
    }

    // MARK: - Unified Floating Liquid Glass Recall Dock

    @ViewBuilder
    private func bottomRecallDock(for card: Flashcard, palette p: LunarPalette) -> some View {
        if !vm.isAnswerRevealed {
            HStack(spacing: LunarTokens.space3) {
                if vm.hasMoreLayersToReveal {
                    Button {
                        vm.revealNextStepOrAnswer()
                    } label: {
                        Text(l10n.showNextStep(vm.revealedLayersCount + 1, of: card.layers.count))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LunarPrimaryButtonStyle())

                    Button(l10n.showAnswer) {
                        vm.revealAnswer()
                    }
                    .buttonStyle(LunarGlassButtonStyle())
                } else {
                    Button {
                        vm.revealAnswer()
                    } label: {
                        Text(l10n.showAnswer)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LunarPrimaryButtonStyle())
                }
            }
            .padding(10)
            .frame(maxWidth: 680)
            .lunarLiquidGlassDock()
        } else {
            HStack(spacing: 4) {
                RecallSegment(
                    title: l10n.rateAgain,
                    interval: l10n.formatIntervalDays(vm.predictions[1]?.days ?? 1),
                    isRecommended: false,
                    isDisabled: vm.isSubmitting
                ) {
                    Task { await vm.submitRating(1) }
                }

                verticalHairline(palette: p)

                RecallSegment(
                    title: l10n.rateHard,
                    interval: l10n.formatIntervalDays(vm.predictions[2]?.days ?? 2),
                    isRecommended: false,
                    isDisabled: vm.isSubmitting
                ) {
                    Task { await vm.submitRating(2) }
                }

                verticalHairline(palette: p)

                RecallSegment(
                    title: l10n.rateGood,
                    interval: l10n.formatIntervalDays(vm.predictions[3]?.days ?? 6),
                    isRecommended: true,
                    isDisabled: vm.isSubmitting
                ) {
                    Task { await vm.submitRating(3) }
                }

                verticalHairline(palette: p)

                RecallSegment(
                    title: l10n.rateEasy,
                    interval: l10n.formatIntervalDays(vm.predictions[4]?.days ?? 14),
                    isRecommended: false,
                    isDisabled: vm.isSubmitting
                ) {
                    Task { await vm.submitRating(4) }
                }
            }
            .padding(6)
            .frame(maxWidth: 680)
            .lunarLiquidGlassDock()
        }
    }

    private func verticalHairline(palette p: LunarPalette) -> some View {
        Rectangle()
            .fill(p.hairline)
            .frame(width: 1, height: 26)
    }

    // MARK: - Popovers

    private func cardJumpPopover(palette p: LunarPalette) -> some View {
        VStack(alignment: .leading, spacing: LunarTokens.space3) {
            Text(vm.deck.title)
                .font(.system(size: 13, weight: .semibold))

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(Array(vm.queue.enumerated()), id: \.element.id) { idx, card in
                        let isCurrent = idx == vm.currentIndex
                        let isReviewed = vm.reviewedCardIDs.contains(card.id)
                        Button {
                            showCardJump = false
                            Task { await vm.jumpToCard(at: idx) }
                        } label: {
                            HStack(spacing: LunarTokens.space2) {
                                Text("\(idx + 1)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(p.textMuted)
                                    .frame(width: 24, alignment: .trailing)

                                Text(MathPlainText.format(card.front).replacingOccurrences(of: "\n", with: " "))
                                    .font(.system(size: 12, weight: isCurrent ? .semibold : .regular))
                                    .foregroundStyle(p.textPrimary)
                                    .lineLimit(1)

                                Spacer()

                                if isReviewed {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(p.accent)
                                }
                            }
                            .padding(.horizontal, LunarTokens.space2)
                            .padding(.vertical, 6)
                            .background(
                                isCurrent ? p.raised : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 260)
        }
        .padding(LunarTokens.space4)
        .frame(width: 340)
    }

    private func sessionOptionsPopover(palette p: LunarPalette) -> some View {
        VStack(alignment: .leading, spacing: LunarTokens.space3) {
            Toggle(l10n.isItalian ? "Mescola rimanenti" : "Shuffle remaining", isOn: Binding(
                get: { vm.isShuffled },
                set: { _ in Task { await vm.toggleShuffle() } }
            ))
            Toggle(l10n.soundEffectsLabel, isOn: $vm.soundEnabled)
            Toggle(l10n.isItalian ? "Mostra cronometro" : "Show elapsed timer", isOn: $vm.showTimer)
        }
        .font(.system(size: 12))
        .toggleStyle(MonochromeGlassToggleStyle())
        .padding(LunarTokens.space4)
        .frame(width: 260)
    }

    // MARK: - Completion Summary

    private func completionSummary(palette p: LunarPalette) -> some View {
        VStack(spacing: LunarTokens.space6) {
            VStack(spacing: LunarTokens.space2) {
                Image(systemName: "checkmark.circle")
                    .font(.system(size: 28, weight: .regular))
                    .foregroundStyle(p.accent)

                Text(l10n.sessionComplete)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(p.textPrimary)

                Text(vm.deck.title)
                    .font(.system(size: 13))
                    .foregroundStyle(p.textSecondary)
            }

            HStack(spacing: LunarTokens.space6) {
                statCol(label: l10n.isItalian ? "Riviste" : "Reviewed", value: "\(vm.reviewedCount)", palette: p)
                verticalHairline(palette: p)
                statCol(label: l10n.statRetention, value: "\(vm.accuracyPercent)%", palette: p)
                verticalHairline(palette: p)
                statCol(label: l10n.isItalian ? "Tempo" : "Elapsed", value: vm.formattedElapsedTime, palette: p)
            }
            .padding(.horizontal, LunarTokens.space6)
            .padding(.vertical, LunarTokens.space4)
            .lunarSurfaceCard(cornerRadius: LunarTokens.cardRadius)

            HStack(spacing: LunarTokens.space3) {
                Button(l10n.studyAgain) {
                    Task { await vm.restart() }
                }
                .buttonStyle(LunarGlassButtonStyle())

                Button(l10n.done) {
                    Task {
                        await onSessionFinished()
                        closeSession()
                    }
                }
                .buttonStyle(LunarPrimaryButtonStyle())
            }
        }
        .padding(LunarTokens.space8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func statCol(label: String, value: String, palette p: LunarPalette) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 18, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(p.textPrimary)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(p.textMuted)
        }
    }

    // MARK: - Keyboard Shortcuts (silent, zero visual keycap clutter)

    private var keyboardShortcutBindings: some View {
        Group {
            Button("") {
                guard !vm.isCompleted, !showExitPrompt, !showCardJump, !showOptions else { return }
                vm.revealNextStepOrAnswer()
            }
            .keyboardShortcut(.space, modifiers: [])

            Button("") {
                guard !vm.isCompleted, !showExitPrompt, !showCardJump, !showOptions else { return }
                vm.revealNextStepOrAnswer()
            }
            .keyboardShortcut(.downArrow, modifiers: [])

            Button("") {
                guard !vm.isCompleted, vm.isAnswerRevealed, !showExitPrompt else { return }
                Task { await vm.submitRating(1) }
            }
            .keyboardShortcut("1", modifiers: [])

            Button("") {
                guard !vm.isCompleted, vm.isAnswerRevealed, !showExitPrompt else { return }
                Task { await vm.submitRating(2) }
            }
            .keyboardShortcut("2", modifiers: [])

            Button("") {
                guard !vm.isCompleted, vm.isAnswerRevealed, !showExitPrompt else { return }
                Task { await vm.submitRating(3) }
            }
            .keyboardShortcut("3", modifiers: [])

            Button("") {
                guard !vm.isCompleted, vm.isAnswerRevealed, !showExitPrompt else { return }
                Task { await vm.submitRating(4) }
            }
            .keyboardShortcut("4", modifiers: [])

            Button("") {
                guard !vm.isCompleted, !showExitPrompt else { return }
                Task { await vm.toggleShuffle() }
            }
            .keyboardShortcut("s", modifiers: [])

            Button("") {
                handleBackAction()
            }
            .keyboardShortcut(.escape, modifiers: [])
        }
        .hidden()
    }

    private func handleBackAction() {
        if vm.isCompleted || vm.reviewedCount == 0 {
            Task {
                await vm.discardSession()
                await onSessionFinished()
                closeSession()
            }
        } else {
            showExitPrompt = true
        }
    }

    private func closeSession() {
        if let onClose {
            onClose()
        } else {
            dismiss()
        }
    }
}

private struct RecallSegment: View {
    let title: String
    let interval: String
    let isRecommended: Bool
    let isDisabled: Bool
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = LunarPalette(for: colorScheme)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

        Button(action: action) {
            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: isRecommended ? .semibold : .medium))
                    .foregroundStyle(p.textPrimary)

                Text(interval)
                    .font(.system(size: 11, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(isRecommended ? p.accent : p.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                (isRecommended || isHovered) ? p.raised.opacity(isHovered && !isRecommended ? 0.65 : 1.0) : Color.clear,
                in: shape
            )
            .contentShape(shape)
        }
        .buttonStyle(SwissSegmentPressStyle())
        .disabled(isDisabled)
        .onHover { isHovered = $0 }
        .animation(LunarTokens.hoverAnimation, value: isHovered)
    }
}

private struct SwissSegmentPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.972 : 1.0)
            .offset(y: configuration.isPressed ? 1.0 : 0)
            .animation(LunarTokens.pressAnimation, value: configuration.isPressed)
    }
}

import SwiftUI

/// Clean Today review hub matching Figma Screens 1 & 2:
/// Borderless typographic stat strip, optional resume bar, and 2-column borderless DeckCards.
public struct DeckLibraryView: View {
    @Bindable var libraryVM: LibraryViewModel
    public let onNewDeck: () -> Void
    public let onStartStudy: (StudyLaunchRequest) -> Void

    @State private var showOnlyDue: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private let columns = [
        GridItem(.adaptive(minimum: 320, maximum: 520), spacing: LunarTokens.space4)
    ]

    public init(
        libraryVM: LibraryViewModel,
        onNewDeck: @escaping () -> Void = {},
        onStartStudy: @escaping (StudyLaunchRequest) -> Void = { _ in }
    ) {
        self.libraryVM = libraryVM
        self.onNewDeck = onNewDeck
        self.onStartStudy = onStartStudy
    }

    public var body: some View {
        let p = LunarPalette(for: colorScheme)
        let l10n = libraryVM.l10n
        let displayedDecks = showOnlyDue
            ? libraryVM.decks.filter { $0.dueCount > 0 }
            : libraryVM.decks

        ScrollView {
            VStack(alignment: .leading, spacing: LunarTokens.space6) {
                Text(l10n.navToday)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(p.textPrimary)

                if let resume = libraryVM.resolveActiveSessionLaunch() {
                    crashRecoveryBanner(
                        deck: resume.deck,
                        cards: resume.cards,
                        state: resume.state,
                        palette: p,
                        l10n: l10n
                    )
                }

                summaryStrip(palette: p, l10n: l10n)

                Rectangle()
                    .fill(p.hairline)
                    .frame(height: 1)

                if !libraryVM.decks.isEmpty {
                    HStack {
                        Text(l10n.dueDecksHeading)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(p.textPrimary)

                        Spacer()

                        LunarSegmentedControl(
                            selection: $showOnlyDue,
                            options: [
                                (false, l10n.allDecksFilter),
                                (true, l10n.dueOnly)
                            ]
                        )
                    }
                }

                if libraryVM.isLoading && libraryVM.decks.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 240)
                } else if displayedDecks.isEmpty {
                    ContentUnavailableView {
                        Label(l10n.noDecksYet, systemImage: "book.closed")
                    } actions: {
                        if libraryVM.decks.isEmpty {
                            Button(l10n.newDeck, action: onNewDeck)
                                .buttonStyle(LunarPrimaryButtonStyle())
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 220)
                } else {
                    let sections = libraryVM.subjectSections(from: displayedDecks)
                    VStack(alignment: .leading, spacing: LunarTokens.space6) {
                        ForEach(sections) { section in
                            VStack(alignment: .leading, spacing: LunarTokens.space3) {
                                HStack(spacing: LunarTokens.space2) {
                                    Image(systemName: "square.stack.3d.up")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(p.textMuted)

                                    Text(l10n.subjectDisplay(section.subject))
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(p.textPrimary)
                                        .lineLimit(1)

                                    Spacer()
                                }

                                LazyVGrid(columns: columns, spacing: LunarTokens.space4) {
                                    ForEach(section.decks) { deck in
                                        let cards = libraryVM.cards(for: deck.id)
                                        let dueCards = cards.filter { $0.isDue() }

                                        DeckCardView(
                                            deck: deck,
                                            l10n: l10n,
                                            masteryRatio: libraryVM.masteryRatio(for: deck.id),
                                            masteryPercent: libraryVM.masteryPercent(for: deck.id),
                                            onOpen: {
                                                LunarHaptics.performSelection(enabled: libraryVM.preferences.hapticsEnabled)
                                                libraryVM.selection = .deck(deck.id)
                                            },
                                            onStudyDue: dueCards.isEmpty ? nil : {
                                                onStartStudy(StudyLaunchRequest(deck: deck, cards: dueCards))
                                            },
                                            onStudyAll: cards.isEmpty ? nil : {
                                                onStartStudy(StudyLaunchRequest(deck: deck, cards: cards))
                                            }
                                        )
                                    }
                                }
                            }
                        }
                    }
                    .transaction { $0.animation = nil }
                }
            }
            .padding(LunarTokens.space8)
        }
        .navigationTitle("")
    }

    private func summaryStrip(palette p: LunarPalette, l10n: L10n) -> some View {
        let dueRequest = libraryVM.buildTodayDueStudyRequest()
        return HStack(spacing: LunarTokens.space6) {
            statCell(label: l10n.statDecks, value: "\(libraryVM.decks.count)", palette: p)
            verticalHairline(palette: p)
            statCell(label: l10n.statDueToday, value: "\(libraryVM.totalDue)", palette: p)
            verticalHairline(palette: p)
            statCell(label: l10n.statRetention, value: "\(libraryVM.overallMasteryPercent)%", palette: p)

            Spacer()

            Button(l10n.reviewDue(libraryVM.totalDue)) {
                if let dueRequest {
                    onStartStudy(dueRequest)
                }
            }
            .buttonStyle(LunarPrimaryButtonStyle())
            .disabled(dueRequest == nil)
        }
        .padding(.bottom, LunarTokens.space2)
    }

    private func statCell(label: String, value: String, palette p: LunarPalette) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(p.textMuted)
            Text(value)
                .font(.system(size: 24, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(p.textPrimary)
        }
    }

    private func verticalHairline(palette p: LunarPalette) -> some View {
        Rectangle()
            .fill(p.hairline)
            .frame(width: 1, height: 32)
    }

    private func crashRecoveryBanner(
        deck: Deck,
        cards: [Flashcard],
        state: ActiveSessionState,
        palette p: LunarPalette,
        l10n: L10n
    ) -> some View {
        HStack(spacing: LunarTokens.space4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(l10n.resumeSessionBanner)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(p.textPrimary)

                Text("\(deck.title) · \(state.reviewedCardIds.count) / \(state.cardIds.count)")
                    .font(.system(size: 12, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(p.textSecondary)
            }

            Spacer()

            Button(l10n.cancel) {
                Task { await libraryVM.discardActiveSession() }
            }
            .buttonStyle(LunarGlassButtonStyle(compact: true))

            Button(l10n.resumeAction) {
                let resolvedDeckTitles = state.deckIds.compactMap { id in
                    libraryVM.deck(for: id)?.title
                }
                onStartStudy(StudyLaunchRequest(
                    deck: deck,
                    cards: cards,
                    mode: state.mode,
                    deckIds: state.deckIds.isEmpty ? [deck.id] : state.deckIds,
                    deckTitles: resolvedDeckTitles.isEmpty ? [deck.title] : resolvedDeckTitles,
                    restoredState: state
                ))
            }
            .buttonStyle(LunarPrimaryButtonStyle(compact: true))
        }
        .padding(LunarTokens.space4)
        .lunarSurfaceCard(cornerRadius: LunarTokens.cardRadius)
    }
}

/// Borderless tonal DeckCard matching Figma (`03 · Components` & `Today`).
public struct DeckCardView: View {
    public let deck: Deck
    public let l10n: L10n
    public let masteryRatio: Double
    public let masteryPercent: Int
    public let onOpen: () -> Void
    public let onStudyDue: (() -> Void)?
    public let onStudyAll: (() -> Void)?

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    public init(
        deck: Deck,
        l10n: L10n = L10n(.system),
        masteryRatio: Double,
        masteryPercent: Int,
        onOpen: @escaping () -> Void,
        onStudyDue: (() -> Void)? = nil,
        onStudyAll: (() -> Void)? = nil
    ) {
        self.deck = deck
        self.l10n = l10n
        self.masteryRatio = masteryRatio
        self.masteryPercent = masteryPercent
        self.onOpen = onOpen
        self.onStudyDue = onStudyDue
        self.onStudyAll = onStudyAll
    }

    public var body: some View {
        let p = LunarPalette(for: colorScheme)

        VStack(alignment: .leading, spacing: LunarTokens.space3) {
            HStack(alignment: .firstTextBaseline) {
                Text(deck.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(p.textPrimary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Spacer()

                if deck.dueCount > 0 {
                    Text(l10n.dueCount(deck.dueCount))
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(p.accent)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                } else {
                    Text(l10n.caughtUp)
                        .font(.system(size: 12))
                        .foregroundStyle(p.textMuted)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }

            if !deck.description.isEmpty {
                Text(deck.description)
                    .font(.system(size: 13))
                    .foregroundStyle(p.textSecondary)
                    .lineLimit(2, reservesSpace: true)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }

            MasteryBar(progress: masteryRatio)

            HStack {
                Text(deck.chapters.isEmpty
                    ? l10n.cardsCount(deck.cardCount)
                    : "\(l10n.cardsCount(deck.cardCount)) · \(l10n.chaptersCount(deck.chapters.count))")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(p.textMuted)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Spacer()

                Text("\(masteryPercent)%")
                    .font(.system(size: 12, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(p.textSecondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(LunarTokens.space5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lunarSurfaceCard(cornerRadius: LunarTokens.cardRadius, isHovered: isHovered)
        .geometryGroup()
        .contentShape(RoundedRectangle(cornerRadius: LunarTokens.cardRadius, style: .continuous))
        .onTapGesture(perform: onOpen)
        .onHover { isHovered = $0 }
        .contextMenu {
            if let onStudyDue {
                Button(l10n.reviewDue(deck.dueCount), action: onStudyDue)
            }
            if let onStudyAll {
                Button(l10n.studyAll, action: onStudyAll)
            }
        }
    }
}

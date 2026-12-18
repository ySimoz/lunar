import SwiftUI
import UniformTypeIdentifiers

private enum CardDropTarget: Equatable, Sendable {
    case card(chapter: String, index: Int, insertAfter: Bool)
    case chapter(String)
}

/// Detailed view for a single deck: study header, filters, collapsible chapter groups,
/// drag reorder, multi-select floating bar, and optional right-hand card stats inspector (`⌘I`).
public struct DeckDetailView: View {
    public let deck: Deck
    @Bindable var libraryVM: LibraryViewModel
    @State private var detailVM: DeckDetailViewModel
    @State private var showInspector = false
    @FocusState private var isSearchFocused: Bool
    @State private var editingCard: Flashcard?
    @State private var isCreatingCard = false
    @State private var newCardInitialTopic: String?
    @State private var cardPendingDelete: Flashcard?
    @State private var isConfirmingBulkDelete = false
    @State private var isConfirmingDeckDelete = false
    @State private var transferSheetCards: [Flashcard]?
    @State private var showNewChapterPopover = false
    @State private var showEmptyStateNewChapterPopover = false
    @State private var newChapterTitle = ""
    @State private var chapterPendingRename: ChapterRenameItem?
    @State private var chapterPendingDelete: ChapterGroup?
    @State private var draggingCardIDs: [String] = []
    @State private var dropTarget: CardDropTarget?

    private var isDraggingCards: Bool { !draggingCardIDs.isEmpty }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public let onEditDeck: (Deck) -> Void
    public let onStartStudy: (StudyLaunchRequest) -> Void

    public init(
        deck: Deck,
        libraryVM: LibraryViewModel,
        client: (any CoreClientProtocol)?,
        onEditDeck: @escaping (Deck) -> Void,
        onStartStudy: @escaping (StudyLaunchRequest) -> Void
    ) {
        self.deck = deck
        self.libraryVM = libraryVM
        self.onEditDeck = onEditDeck
        self.onStartStudy = onStartStudy
        let initialCards = libraryVM.cards(for: deck.id)
        _detailVM = State(initialValue: DeckDetailViewModel(
            deck: deck,
            initialCards: initialCards,
            client: client
        ))
    }

    public var body: some View {
        withDialogs(withSheets(withLifecycleAndToolbar(splitContent)))
    }

    private var splitContent: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    deckHeader
                        .padding(.horizontal, LunarTokens.space6)
                        .padding(.top, LunarTokens.space5)
                        .padding(.bottom, LunarTokens.space4)

                    filterBar
                        .padding(.horizontal, LunarTokens.space6)
                        .padding(.bottom, LunarTokens.space3)

                    chapterList
                }

                if detailVM.isMultiSelectMode {
                    multiSelectFloatingBar
                        .padding(.horizontal, LunarTokens.space6)
                        .padding(.bottom, LunarTokens.space5)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .layoutPriority(1)
            .animation(reduceMotion ? nil : LunarTokens.unfoldAnimation, value: detailVM.isMultiSelectMode)

            if showInspector {
                Rectangle()
                    .fill(LunarTokens.hairline(colorScheme))
                    .frame(width: 1)

                CardStatsInspector(
                    card: detailVM.selectedCard,
                    fontFamily: libraryVM.preferences.fontFamily,
                    fontSize: libraryVM.preferences.fontSize,
                    isEditDisabled: detailVM.isMultiSelectMode,
                    l10n: libraryVM.l10n
                ) { card in
                    guard !detailVM.isMultiSelectMode else { return }
                    editingCard = card
                }
                .frame(width: 280)
                .frame(maxHeight: .infinity)
            }
        }
        .clipped()
        .background(LunarPalette(for: colorScheme).canvas)
    }

    private func withLifecycleAndToolbar<Content: View>(_ content: Content) -> some View {
        content
            .navigationTitle("")
            .lunarToolbarSearchable(
                text: $detailVM.searchQuery,
                isFocused: $isSearchFocused,
                prompt: libraryVM.l10n.searchPlaceholder
            )
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button {
                        LunarHaptics.performSelection(enabled: libraryVM.preferences.hapticsEnabled)
                        libraryVM.selection = .library
                    } label: {
                        BackChevronShape()
                            .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                            .frame(width: 6, height: 12)
                            .frame(width: 16, height: 16)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(libraryVM.l10n.back)
                    .help(libraryVM.l10n.back)
                }

                ToolbarItemGroup(placement: .primaryAction) {
                    let l10n = libraryVM.l10n
                    Menu {
                        Button(l10n.editDeckTitle) {
                            onEditDeck(detailVM.deck)
                        }
                        Divider()
                        Button(l10n.importAction) {
                            libraryVM.requestedImportExportDeckId = detailVM.deck.id
                            libraryVM.requestedImportExportTab = .import
                        }
                        Button(l10n.exportAction) {
                            libraryVM.requestedImportExportDeckId = detailVM.deck.id
                            libraryVM.requestedImportExportTab = .export
                        }
                        Divider()
                        Button(l10n.deleteDeck, role: .destructive) {
                            isConfirmingDeckDelete = true
                        }
                    } label: {
                        Label(l10n.deckActions, systemImage: "ellipsis.circle")
                    }
                    .menuIndicator(.hidden)
                    .disabled(detailVM.isMultiSelectMode)
                    .help(l10n.deckActions)

                    Button {
                        showInspector.toggle()
                    } label: {
                        Label(l10n.inspectorLabel, systemImage: "sidebar.right")
                    }
                    .keyboardShortcut("i", modifiers: .command)
                    .disabled(detailVM.isMultiSelectMode)
                    .help(l10n.toggleInspectorHelp)
                }
            }
            .onChange(of: deck.id) { _, _ in
                draggingCardIDs = []
                dropTarget = nil
                isSearchFocused = false
                SearchFocusController.shared.resignSearchFocus()
                detailVM.sync(deck: deck, cards: libraryVM.cards(for: deck.id))
            }
            .onDisappear {
                draggingCardIDs = []
                dropTarget = nil
            }
            .task(id: deck.id) {
                await detailVM.loadCards()
                if detailVM.deck.id == deck.id {
                    libraryVM.syncCards(detailVM.cards, for: deck.id)
                }
            }
            .onChange(of: libraryVM.decks) { _, updatedDecks in
                if let latest = updatedDecks.first(where: { $0.id == deck.id }) {
                    detailVM.reconcileExternalSync(deck: latest, cards: libraryVM.cards(for: deck.id))
                }
            }
            .onChange(of: libraryVM.cardsByDeck[deck.id]) { _, updatedCards in
                if detailVM.deck.id == deck.id {
                    let latestDeck = libraryVM.deck(for: deck.id) ?? detailVM.deck
                    detailVM.reconcileExternalSync(deck: latestDeck, cards: updatedCards ?? [])
                }
            }
            .onChange(of: libraryVM.libraryRevision) { _, _ in
                if detailVM.deck.id == deck.id {
                    let latestDeck = libraryVM.deck(for: deck.id) ?? detailVM.deck
                    detailVM.reconcileExternalSync(deck: latestDeck, cards: libraryVM.cards(for: deck.id))
                }
            }
    }

    private func withSheets<Content: View>(_ content: Content) -> some View {
        content
            .sheet(isPresented: $isCreatingCard) {
            CardEditorSheet(
                deck: detailVM.deck,
                initialTopic: newCardInitialTopic,
                fontFamily: libraryVM.preferences.fontFamily,
                fontSize: libraryVM.preferences.fontSize,
                l10n: libraryVM.l10n
            ) { draft in
                Task {
                    if await detailVM.saveCard(draft, isNew: true) != nil {
                        libraryVM.syncCards(detailVM.cards, for: detailVM.deck.id)
                        await libraryVM.refreshDecks()
                    }
                }
            }
        }
        .sheet(item: $editingCard) { card in
            CardEditorSheet(
                deck: detailVM.deck,
                existingCard: card,
                fontFamily: libraryVM.preferences.fontFamily,
                fontSize: libraryVM.preferences.fontSize,
                l10n: libraryVM.l10n
            ) { draft in
                Task {
                    if await detailVM.saveCard(draft, isNew: false) != nil {
                        libraryVM.syncCards(detailVM.cards, for: detailVM.deck.id)
                        await libraryVM.refreshDecks()
                    }
                }
            }
        }
        .sheet(
            isPresented: Binding(
                get: { transferSheetCards != nil },
                set: { if !$0 { transferSheetCards = nil } }
            )
        ) {
            if let cardsToMove = transferSheetCards {
                TransferCardsSheet(
                    cards: cardsToMove,
                    sourceDeckId: detailVM.deck.id,
                    decks: libraryVM.decks,
                    l10n: libraryVM.l10n
                ) { targetDeckId, targetTopic in
                    await detailVM.transferCards(
                        cardIds: cardsToMove.map(\.id),
                        targetDeckId: targetDeckId,
                        targetTopic: targetTopic
                    )
                    await libraryVM.loadAll()
                }
            }
        }
        .sheet(item: $chapterPendingRename) { item in
            RenameChapterSheet(
                currentTitle: item.title,
                existingChapters: detailVM.deck.chapters,
                l10n: libraryVM.l10n
            ) { updatedTitle in
                Task {
                    if await detailVM.renameChapter(old: item.title, new: updatedTitle) {
                        libraryVM.syncCards(detailVM.cards, for: detailVM.deck.id)
                        await libraryVM.refreshDecks()
                    }
                }
            }
        }
    }

    private func withDialogs<Content: View>(_ content: Content) -> some View {
        let l10n = libraryVM.l10n
        return content
            .confirmationDialog(
            l10n.deleteChapter,
            isPresented: Binding(
                get: { chapterPendingDelete != nil },
                set: { if !$0 { chapterPendingDelete = nil } }
            ),
            presenting: chapterPendingDelete
        ) { group in
            if group.cards.isEmpty {
                Button(l10n.deleteChapter, role: .destructive) {
                    Task {
                        if await detailVM.deleteChapter(group.title) {
                            await libraryVM.refreshDecks()
                        }
                    }
                }
            } else {
                Button(l10n.deleteChapterAndCards(group.cards.count), role: .destructive) {
                    Task {
                        if await detailVM.deleteChapter(group.title) {
                            libraryVM.syncCards(detailVM.cards, for: detailVM.deck.id)
                            await libraryVM.refreshDecks()
                        }
                    }
                }
            }
            Button(l10n.cancel, role: .cancel) {}
        } message: { group in
            Text(
                group.cards.isEmpty
                    ? l10n.deleteEmptyChapterMessage(group.title)
                    : l10n.deleteNonEmptyChapterMessage(title: group.title, count: group.cards.count)
            )
        }
        .confirmationDialog(
            l10n.deleteCardTitle,
            isPresented: Binding(
                get: { cardPendingDelete != nil },
                set: { if !$0 { cardPendingDelete = nil } }
            ),
            presenting: cardPendingDelete
        ) { card in
            Button(l10n.deleteCardTitle, role: .destructive) {
                Task {
                    await detailVM.deleteCard(id: card.id)
                    libraryVM.syncCards(detailVM.cards, for: detailVM.deck.id)
                    await libraryVM.refreshDecks()
                }
            }
            Button(l10n.cancel, role: .cancel) {}
        } message: { _ in
            Text(l10n.deleteCardMessage)
        }
        .confirmationDialog(
            l10n.deleteSelectedCardsTitle,
            isPresented: $isConfirmingBulkDelete
        ) {
            Button(l10n.deleteCardsButton(detailVM.selectedCardIDs.count), role: .destructive) {
                Task {
                    await detailVM.deleteSelectedCards()
                    libraryVM.syncCards(detailVM.cards, for: detailVM.deck.id)
                    await libraryVM.refreshDecks()
                }
            }
            Button(l10n.cancel, role: .cancel) {}
        } message: {
            Text(l10n.deleteSelectedCardsMessage)
        }
        .confirmationDialog(
            l10n.deleteDeck,
            isPresented: $isConfirmingDeckDelete
        ) {
            Button(l10n.deleteNamedDeckButton(detailVM.deck.title), role: .destructive) {
                Task {
                    await libraryVM.deleteDeck(id: detailVM.deck.id)
                }
            }
            Button(l10n.cancel, role: .cancel) {}
        } message: {
            Text(l10n.deleteDeckMessage(detailVM.deck.title))
        }
    }

    // MARK: - Deck Header

    private var deckHeader: some View {
        let l10n = libraryVM.l10n
        let p = LunarPalette(for: colorScheme)

        return VStack(alignment: .leading, spacing: LunarTokens.space3) {
            HStack(alignment: .top, spacing: LunarTokens.space4) {
                VStack(alignment: .leading, spacing: LunarTokens.space1) {
                    Text(detailVM.deck.title)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(p.textPrimary)

                    if !detailVM.deck.description.isEmpty {
                        Text(detailVM.deck.description)
                            .font(.system(size: 13))
                            .foregroundStyle(p.textSecondary)
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: LunarTokens.space4)

                HStack(spacing: LunarTokens.space2) {
                    Button(l10n.studyAll) {
                        onStartStudy(StudyLaunchRequest(
                            deck: detailVM.deck,
                            cards: detailVM.cards,
                            mode: .standard
                        ))
                    }
                    .buttonStyle(LunarGlassButtonStyle())
                    .disabled(detailVM.isMultiSelectMode || detailVM.cards.isEmpty)

                    Button {
                        let dueCards = detailVM.cards.filter { $0.isDue() }
                        onStartStudy(StudyLaunchRequest(
                            deck: detailVM.deck,
                            cards: dueCards,
                            mode: .standard
                        ))
                    } label: {
                        Text(l10n.reviewDue(detailVM.dueCardsCount))
                            .monospacedDigit()
                    }
                    .buttonStyle(LunarPrimaryButtonStyle())
                    .disabled(detailVM.isMultiSelectMode || detailVM.dueCardsCount == 0)
                }
            }

            HStack(spacing: LunarTokens.space4) {
                HStack(spacing: LunarTokens.space2) {
                    MasteryBar(progress: Double(detailVM.masteryPercent) / 100.0)
                        .frame(width: 120)
                    Text("\(detailVM.masteryPercent)%")
                        .font(.system(size: 12, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(p.textMuted)
                }

                Spacer()

                Text(l10n.cardsCount(detailVM.cards.count))
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(p.textSecondary)

                Text(l10n.dueCount(detailVM.dueCardsCount))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(detailVM.dueCardsCount > 0 ? p.accent : p.textMuted)
            }
        }
        .padding(.bottom, LunarTokens.space2)
    }

    // MARK: - Filter & Action Bar

    private var filterBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: LunarTokens.space3) {
                filterControls
                Spacer(minLength: LunarTokens.space2)
                actionControls
            }

            VStack(alignment: .leading, spacing: LunarTokens.space2) {
                HStack(spacing: LunarTokens.space3) {
                    filterControls
                    Spacer()
                }
                HStack(spacing: LunarTokens.space2) {
                    Spacer()
                    actionControls
                }
            }
        }
    }

    @ViewBuilder
    private var filterControls: some View {
        let l10n = libraryVM.l10n
        LunarMenuPicker(
            selection: $detailVM.filterChapter,
            options: [(String?.none, l10n.allChapters)]
                + detailVM.deck.chapters.map { (String?.some($0), $0) }
        )
        .disabled(detailVM.isMultiSelectMode)

        LunarMenuPicker(
            selection: $detailVM.filterDifficulty,
            options: [(Difficulty?.none, l10n.allLevels)]
                + Difficulty.allCases.map { (Difficulty?.some($0), l10n.difficultyName($0)) }
        )
        .disabled(detailVM.isMultiSelectMode)

        Toggle(l10n.dueOnly, isOn: $detailVM.dueOnly)
            .toggleStyle(MonochromeGlassToggleStyle(compact: true, expandRow: false))
            .font(.system(size: 12, weight: .medium))
            .disabled(detailVM.isMultiSelectMode)

        if detailVM.hasActiveFilters {
            Button(l10n.clearAction) {
                detailVM.clearFilters()
            }
            .buttonStyle(LunarGhostButtonStyle())
            .disabled(detailVM.isMultiSelectMode)
        }
    }

    @ViewBuilder
    private var actionControls: some View {
        let l10n = libraryVM.l10n
        Button(l10n.newCard) {
            newCardInitialTopic = nil
            isCreatingCard = true
        }
        .buttonStyle(LunarPrimaryButtonStyle(compact: true))
        .disabled(detailVM.isMultiSelectMode)

        Button(l10n.newChapter) {
            newChapterTitle = ""
            showNewChapterPopover = true
        }
        .buttonStyle(LunarGlassButtonStyle(compact: true))
        .disabled(detailVM.isMultiSelectMode)
        .popover(isPresented: $showNewChapterPopover, arrowEdge: .bottom) {
            newChapterPopoverContent(isPresented: $showNewChapterPopover)
        }

        Button(detailVM.isMultiSelectMode ? l10n.done : l10n.selectAction) {
            draggingCardIDs = []
            dropTarget = nil
            withAnimation(reduceMotion ? nil : LunarTokens.unfoldAnimation) {
                detailVM.toggleMultiSelect()
            }
        }
        .buttonStyle(LunarGlassButtonStyle(compact: true))
    }

    // MARK: - Chapter List (Native 120fps Drag & Drop)

    @ViewBuilder
    private var chapterList: some View {
        let groups = detailVM.chapterGroups
        let ungrouped = detailVM.ungroupedCards
        let l10n = libraryVM.l10n

        if detailVM.isLoading && detailVM.cards.isEmpty && libraryVM.cardsByDeck[deck.id] == nil {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if groups.isEmpty && ungrouped.isEmpty {
            ContentUnavailableView {
                Label(
                    detailVM.hasActiveFilters ? l10n.noCardsYet : l10n.noChaptersYet,
                    systemImage: detailVM.hasActiveFilters ? "line.3.horizontal.decrease.circle" : "folder"
                )
            } actions: {
                if detailVM.hasActiveFilters {
                    Button(l10n.clearAction) { detailVM.clearFilters() }
                        .buttonStyle(LunarGlassButtonStyle())
                } else {
                    Button(l10n.newChapter) {
                        newChapterTitle = ""
                        showEmptyStateNewChapterPopover = true
                    }
                    .buttonStyle(LunarPrimaryButtonStyle())
                    .popover(isPresented: $showEmptyStateNewChapterPopover, arrowEdge: .bottom) {
                        newChapterPopoverContent(isPresented: $showEmptyStateNewChapterPopover)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: LunarTokens.space4) {
                    ForEach(groups) { group in
                        let isExpanded = detailVM.isChapterExpanded(group.title)

                        VStack(alignment: .leading, spacing: LunarTokens.space2) {
                            chapterHeader(for: group, isExpanded: isExpanded)

                            if isExpanded {
                                if group.cards.isEmpty {
                                    emptyChapterDropRow(for: group)
                                } else {
                                    ForEach(Array(group.cards.enumerated()), id: \.element.id) { idx, card in
                                        cardRow(for: card, index: idx, in: group)
                                    }
                                }
                            }
                        }
                        .padding(LunarTokens.space2)
                    }

                    if !ungrouped.isEmpty {
                        let ungroupedGroup = ChapterGroup(title: "", cards: ungrouped)
                        VStack(alignment: .leading, spacing: LunarTokens.space2) {
                            ForEach(Array(ungrouped.enumerated()), id: \.element.id) { idx, card in
                                cardRow(for: card, index: idx, in: ungroupedGroup)
                            }
                        }
                        .padding(LunarTokens.space2)
                    }
                }
                .padding(.horizontal, LunarTokens.space6)
                .padding(.top, LunarTokens.space1)
                .padding(.bottom, detailVM.isMultiSelectMode ? 80 : 24)
            }
            .onDrop(of: [.text], isTargeted: nil) { _ in
                draggingCardIDs = []
                dropTarget = nil
                return false
            }
        }
    }

    private func emptyChapterDropRow(for group: ChapterGroup) -> some View {
        let p = LunarPalette(for: colorScheme)
        let l10n = libraryVM.l10n
        let isDropTarget = dropTarget == .chapter(group.title)

        return HStack(spacing: LunarTokens.space3) {
            Text(l10n.noCardsInChapter)
                .font(.system(size: 12))
                .foregroundStyle(isDropTarget ? p.accent : p.textSecondary)
            Spacer()
            Button(l10n.newCard) {
                newCardInitialTopic = group.title
                isCreatingCard = true
            }
            .buttonStyle(.borderless)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(detailVM.isMultiSelectMode ? p.textMuted : p.accent)
            .disabled(detailVM.isMultiSelectMode)
        }
        .padding(.vertical, LunarTokens.space2 + 2)
        .padding(.horizontal, LunarTokens.space3)
        .background(
            isDropTarget ? p.accent.opacity(0.10) : Color.clear,
            in: RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous)
        )
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous)
                    .strokeBorder(p.accent, lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(
            of: [.text],
            delegate: ChapterDropDelegate(
                chapterTitle: group.title,
                draggingCardIDs: $draggingCardIDs,
                dropTarget: $dropTarget,
                isNoOp: {
                    detailVM.isCardDropNoOp(
                        cardIDs: draggingCardIDs,
                        toChapter: group.title,
                        targetIndex: nil
                    )
                }
            ) { providers in
                handleDropProviders(providers, toChapter: group.title, targetIndex: nil)
            }
        )
    }

    private func chapterHeader(for group: ChapterGroup, isExpanded: Bool) -> some View {
        let p = LunarPalette(for: colorScheme)
        let isHeaderDropTarget = dropTarget == .chapter(group.title)

        return HStack(spacing: LunarTokens.space2) {
            Button {
                detailVM.setChapter(group.title, expanded: !isExpanded)
            } label: {
                HStack(spacing: LunarTokens.space2) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14)

                    Text(group.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isHeaderDropTarget ? p.accent : .primary)

                    Text("\(group.cards.count)")
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer()

            Button(libraryVM.l10n.studyAction) {
                onStartStudy(StudyLaunchRequest(
                    deck: detailVM.deck,
                    cards: group.cards,
                    mode: .standard
                ))
            }
            .buttonStyle(LunarGlassButtonStyle(compact: true))
            .disabled(detailVM.isMultiSelectMode || group.cards.isEmpty)

            Menu {
                chapterMenuItems(for: group)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 26)
                    .background(
                        Color.primary.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous)
                    )
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(detailVM.isMultiSelectMode)
            .opacity(detailVM.isMultiSelectMode ? 0.45 : 1.0)
            .help(libraryVM.l10n.chapterActionsHelp)
        }
        .padding(.horizontal, LunarTokens.space2)
        .padding(.vertical, LunarTokens.space1 + 2)
        .background(
            isHeaderDropTarget ? p.accent.opacity(0.10) : Color.clear,
            in: RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous)
        )
        .overlay {
            if isHeaderDropTarget {
                RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous)
                    .strokeBorder(p.accent, lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(
            of: [.text],
            delegate: ChapterDropDelegate(
                chapterTitle: group.title,
                draggingCardIDs: $draggingCardIDs,
                dropTarget: $dropTarget,
                isNoOp: {
                    detailVM.isCardDropNoOp(
                        cardIDs: draggingCardIDs,
                        toChapter: group.title,
                        targetIndex: nil
                    )
                }
            ) { providers in
                handleDropProviders(providers, toChapter: group.title, targetIndex: nil)
            }
        )
        .contextMenu {
            if !detailVM.isMultiSelectMode {
                chapterMenuItems(for: group)
            }
        }
    }

    @ViewBuilder
    private func cardRow(for card: Flashcard, index: Int, in group: ChapterGroup) -> some View {
        let isSelectedCard = detailVM.selectedCardID == card.id
        let isInsertingBefore = dropTarget == .card(chapter: group.title, index: index, insertAfter: false)
        let isInsertingAfter = dropTarget == .card(chapter: group.title, index: index, insertAfter: true)
        let accent = LunarTokens.accent(colorScheme)
        let plannedDragIDs = detailVM.dragCardIDs(startingFrom: card.id)

        let row = CardRowView(
            card: card,
            l10n: libraryVM.l10n,
            isSelected: isSelectedCard,
            isMultiSelectMode: detailVM.isMultiSelectMode,
            isChecked: detailVM.selectedCardIDs.contains(card.id),
            isBeingDragged: draggingCardIDs.contains(card.id),
            isAnyCardDragging: isDraggingCards,
            dragCount: plannedDragIDs.count,
            onSelect: {
                draggingCardIDs = []
                dropTarget = nil
                LunarHaptics.performSelection(enabled: libraryVM.preferences.hapticsEnabled)
                if detailVM.isMultiSelectMode {
                    detailVM.toggleCardSelection(card.id)
                } else {
                    detailVM.selectedCardID = card.id
                }
            },
            onLongPress: {
                guard !isDraggingCards else { return }
                LunarHaptics.performSelection(enabled: libraryVM.preferences.hapticsEnabled)
                dropTarget = nil
                withAnimation(reduceMotion ? nil : LunarTokens.unfoldAnimation) {
                    detailVM.beginMultiSelect(selecting: card.id)
                }
            },
            onEdit: {
                editingCard = card
            },
            onBeginDrag: {
                draggingCardIDs = plannedDragIDs
                let payload = DeckDetailViewModel.encodeDragPayload(plannedDragIDs)
                return NSItemProvider(object: payload as NSString)
            }
        )
        .overlay(alignment: .top) {
            if isInsertingBefore {
                CardDropIndicatorLine(color: accent)
                    .offset(y: -5)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if isInsertingAfter {
                CardDropIndicatorLine(color: accent)
                    .offset(y: 5)
                    .allowsHitTesting(false)
            }
        }
        .contextMenu {
            let l10n = libraryVM.l10n
            if detailVM.isMultiSelectMode {
                Button(detailVM.selectedCardIDs.contains(card.id) ? l10n.deselectCard : l10n.selectCard) {
                    detailVM.toggleCardSelection(card.id)
                }
                if !detailVM.selectedCardIDs.isEmpty {
                    Button(l10n.moveTo) {
                        if detailVM.selectedCardIDs.contains(card.id) {
                            transferSheetCards = detailVM.cards.filter { detailVM.selectedCardIDs.contains($0.id) }
                        } else {
                            transferSheetCards = [card]
                        }
                    }
                    Button(l10n.deselectAll) {
                        detailVM.selectedCardIDs.removeAll()
                    }
                }
                Divider()
                Button(l10n.doneSelecting) {
                    draggingCardIDs = []
                    dropTarget = nil
                    withAnimation(reduceMotion ? nil : LunarTokens.unfoldAnimation) {
                        detailVM.toggleMultiSelect()
                    }
                }
            } else {
                Button(l10n.inspectStats) {
                    detailVM.selectedCardID = card.id
                    showInspector = true
                }
                Button(l10n.editCard) {
                    editingCard = card
                }
                Button(l10n.moveTo) {
                    transferSheetCards = [card]
                }
                if detailVM.canReorderCards && group.cards.count > 1 {
                    Divider()
                    if index > 0 {
                        Button(l10n.moveUp) {
                            Task {
                                await detailVM.moveCards(
                                    inChapter: group.title,
                                    fromOffsets: IndexSet(integer: index),
                                    toOffset: index - 1
                                )
                                libraryVM.syncCards(detailVM.cards, for: detailVM.deck.id)
                                await libraryVM.refreshUndoState()
                            }
                        }
                    }
                    if index + 1 < group.cards.count {
                        Button(l10n.moveDown) {
                            Task {
                                await detailVM.moveCards(
                                    inChapter: group.title,
                                    fromOffsets: IndexSet(integer: index),
                                    toOffset: index + 2
                                )
                                libraryVM.syncCards(detailVM.cards, for: detailVM.deck.id)
                                await libraryVM.refreshUndoState()
                            }
                        }
                    }
                }
                Divider()
                Button(l10n.delete, role: .destructive) {
                    cardPendingDelete = card
                }
            }
        }

        row
            .onDrop(
                of: [.text],
                delegate: CardRowDropDelegate(
                    chapter: group.title,
                    index: index,
                    cardId: card.id,
                    draggingCardIDs: $draggingCardIDs,
                    dropTarget: $dropTarget,
                    isNoOp: { insertAfter in
                        detailVM.isCardDropNoOp(
                            cardIDs: draggingCardIDs,
                            toChapter: group.title,
                            targetIndex: insertAfter ? index + 1 : index
                        )
                    },
                    onPerformDrop: { providers, targetChapter, destIndex in
                        handleDropProviders(providers, toChapter: targetChapter, targetIndex: destIndex)
                    }
                )
            )
    }

    // MARK: - Multi-select Floating Bar

    private var multiSelectFloatingBar: some View {
        let hasSelection = !detailVM.selectedCardIDs.isEmpty
        let l10n = libraryVM.l10n

        return HStack(spacing: LunarTokens.space3) {
            Text(l10n.selectedCount(detailVM.selectedCardIDs.count))
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.primary)

            Divider().frame(height: 18)

            if hasSelection {
                Button(l10n.deselectAction) {
                    detailVM.selectedCardIDs.removeAll()
                }
                .buttonStyle(LunarGlassButtonStyle(compact: true))
            }

            Button(l10n.studyAction) {
                let selected = detailVM.cards.filter { detailVM.selectedCardIDs.contains($0.id) }
                guard !selected.isEmpty else { return }
                withAnimation(reduceMotion ? nil : LunarTokens.unfoldAnimation) {
                    detailVM.toggleMultiSelect()
                }
                onStartStudy(StudyLaunchRequest(
                    deck: detailVM.deck,
                    cards: selected,
                    mode: .standard
                ))
            }
            .buttonStyle(LunarGlassButtonStyle(compact: true))
            .disabled(!hasSelection)

            Button(l10n.moveAction) {
                let selected = detailVM.cards.filter { detailVM.selectedCardIDs.contains($0.id) }
                guard !selected.isEmpty else { return }
                transferSheetCards = selected
            }
            .buttonStyle(LunarGlassButtonStyle(compact: true))
            .disabled(!hasSelection)

            Button(l10n.delete, role: .destructive) {
                isConfirmingBulkDelete = true
            }
            .buttonStyle(LunarGhostButtonStyle())
            .disabled(!hasSelection)

            Button(l10n.done) {
                draggingCardIDs = []
                dropTarget = nil
                withAnimation(reduceMotion ? nil : LunarTokens.unfoldAnimation) {
                    detailVM.toggleMultiSelect()
                }
            }
            .keyboardShortcut(.cancelAction)
            .buttonStyle(LunarPrimaryButtonStyle(compact: true))
        }
        .padding(.horizontal, LunarTokens.space4)
        .padding(.vertical, LunarTokens.space3)
        .lunarLiquidGlassDock(cornerRadius: LunarTokens.cardRadius)
    }

    // MARK: - Chapter Helpers

    @ViewBuilder
    private func chapterMenuItems(for group: ChapterGroup) -> some View {
        let dueCards = group.cards.filter { $0.isDue() }
        let l10n = libraryVM.l10n

        Button(l10n.studyAll) {
            onStartStudy(StudyLaunchRequest(
                deck: detailVM.deck,
                cards: group.cards,
                mode: .standard
            ))
        }
        .disabled(group.cards.isEmpty)

        Button(l10n.reviewDue(dueCards.count)) {
            onStartStudy(StudyLaunchRequest(
                deck: detailVM.deck,
                cards: dueCards,
                mode: .standard
            ))
        }
        .disabled(dueCards.isEmpty)

        Button(l10n.newCardInChapter) {
            newCardInitialTopic = group.title
            isCreatingCard = true
        }

        Divider()

        Button(l10n.renameChapter) {
            chapterPendingRename = ChapterRenameItem(title: group.title)
        }

        Button(l10n.deleteChapter, role: .destructive) {
            chapterPendingDelete = group
        }
    }

    private func handleDropProviders(
        _ providers: [NSItemProvider],
        toChapter targetChapter: String,
        targetIndex: Int?
    ) -> Bool {
        guard let provider = providers.first else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { item, _ in
            guard let raw = item as? String else { return }
            let droppedCardIDs = DeckDetailViewModel.decodeDragPayload(raw)
            guard !droppedCardIDs.isEmpty else { return }
            DispatchQueue.main.async {
                performCardMove(cardIDs: droppedCardIDs, toChapter: targetChapter, targetIndex: targetIndex)
            }
        }
        return true
    }

    private func performCardMove(cardIDs: [String], toChapter targetChapter: String, targetIndex: Int?) {
        draggingCardIDs = []
        dropTarget = nil

        Task {
            let didMove = await detailVM.handleCardDrop(
                cardIDs: cardIDs,
                toChapter: targetChapter,
                targetIndex: targetIndex
            )
            if didMove {
                libraryVM.syncCards(detailVM.cards, for: detailVM.deck.id)
                await libraryVM.refreshDecks()
            }
        }
    }

    private func newChapterPopoverContent(isPresented: Binding<Bool>) -> some View {
        let l10n = libraryVM.l10n
        return VStack(alignment: .leading, spacing: LunarTokens.space3) {
            Text(l10n.newChapter)
                .font(.system(size: 13, weight: .semibold))
            TextField("", text: $newChapterTitle, prompt: Text(l10n.chapterField))
                .accessibilityLabel(l10n.chapterPlaceholder)
                .textFieldStyle(.roundedBorder)
                .frame(width: 240)
                .onSubmit { submitNewChapter(dismissing: isPresented) }
            HStack {
                Spacer()
                Button(l10n.cancel) {
                    isPresented.wrappedValue = false
                }
                .buttonStyle(LunarGlassButtonStyle(compact: true))
                Button(l10n.save) {
                    submitNewChapter(dismissing: isPresented)
                }
                .buttonStyle(LunarPrimaryButtonStyle(compact: true))
                .disabled(newChapterTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(LunarTokens.space4)
    }

    private func submitNewChapter(dismissing isPresented: Binding<Bool>) {
        let candidate = newChapterTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else { return }
        isPresented.wrappedValue = false
        newChapterTitle = ""
        Task {
            if await detailVM.addChapter(candidate) {
                await libraryVM.refreshDecks()
            }
        }
    }
}

private struct ChapterRenameItem: Identifiable {
    let id: String
    let title: String

    init(title: String) {
        self.id = title
        self.title = title
    }
}

private struct RenameChapterSheet: View {
    let currentTitle: String
    let existingChapters: [String]
    let l10n: L10n
    let onRename: (String) -> Void

    @State private var draftTitle: String
    @Environment(\.dismiss) private var dismiss

    init(currentTitle: String, existingChapters: [String], l10n: L10n, onRename: @escaping (String) -> Void) {
        self.currentTitle = currentTitle
        self.existingChapters = existingChapters
        self.l10n = l10n
        self.onRename = onRename
        _draftTitle = State(initialValue: currentTitle)
    }

    private var trimmedDraft: String {
        draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedDraft.isEmpty && trimmedDraft != currentTitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LunarTokens.space4) {
            Text(l10n.renameChapter)
                .font(.system(size: 16, weight: .semibold))

            TextField(l10n.chapterPlaceholder, text: $draftTitle)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    if canSave {
                        onRename(trimmedDraft)
                        dismiss()
                    }
                }

            if existingChapters.contains(trimmedDraft) && trimmedDraft != currentTitle {
                Text(l10n.mergeChapterNotice(trimmedDraft))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button(l10n.cancel) { dismiss() }
                    .buttonStyle(LunarGlassButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(l10n.renameAction) {
                    onRename(trimmedDraft)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(LunarPrimaryButtonStyle())
                .disabled(!canSave)
            }
        }
        .padding(LunarTokens.space5)
        .frame(width: 360)
    }
}

private struct CardRowDropDelegate: DropDelegate {
    let chapter: String
    let index: Int
    let cardId: String
    @Binding var draggingCardIDs: [String]
    @Binding var dropTarget: CardDropTarget?
    let isNoOp: (Bool) -> Bool
    let onPerformDrop: ([NSItemProvider], String, Int) -> Bool

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let insertAfter = info.location.y >= 26
        if draggingCardIDs.contains(cardId) || isNoOp(insertAfter) {
            if dropTarget != nil { dropTarget = nil }
            return DropProposal(operation: .move)
        }
        let candidate = CardDropTarget.card(
            chapter: chapter,
            index: index,
            insertAfter: insertAfter
        )
        if dropTarget != candidate {
            dropTarget = candidate
        }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if case .card(let targetChapter, let targetIndex, _) = dropTarget,
           targetChapter == chapter, targetIndex == index {
            dropTarget = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        let insertAfter = info.location.y >= 26
        let destIndex = insertAfter ? index + 1 : index
        dropTarget = nil
        draggingCardIDs = []
        return onPerformDrop(info.itemProviders(for: [.text]), chapter, destIndex)
    }
}

private struct ChapterDropDelegate: DropDelegate {
    let chapterTitle: String
    @Binding var draggingCardIDs: [String]
    @Binding var dropTarget: CardDropTarget?
    let isNoOp: () -> Bool
    let onPerformDrop: ([NSItemProvider]) -> Bool

    func dropEntered(info: DropInfo) {
        guard !isNoOp() else {
            if dropTarget == .chapter(chapterTitle) {
                dropTarget = nil
            }
            return
        }
        if dropTarget != .chapter(chapterTitle) {
            dropTarget = .chapter(chapterTitle)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        if isNoOp() {
            if dropTarget == .chapter(chapterTitle) {
                dropTarget = nil
            }
        } else if dropTarget != .chapter(chapterTitle) {
            dropTarget = .chapter(chapterTitle)
        }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if dropTarget == .chapter(chapterTitle) {
            dropTarget = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        dropTarget = nil
        draggingCardIDs = []
        return onPerformDrop(info.itemProviders(for: [.text]))
    }
}

private struct CardDropIndicatorLine: View {
    let color: Color

    var body: some View {
        HStack(spacing: 0) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Capsule()
                .fill(color)
                .frame(height: 2)
        }
    }
}

private struct CardDragChip: View {
    let title: String
    let fallbackTitle: String
    let count: Int
    let l10n: L10n
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = LunarPalette(for: colorScheme)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let labelText = count > 1
            ? l10n.cardsCount(count)
            : (title.isEmpty ? fallbackTitle : title)

        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(p.accent)

            Text(labelText)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(p.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(maxWidth: 240, alignment: .leading)
        .background(p.raised, in: shape)
        .overlay {
            shape.strokeBorder(p.accent.opacity(0.45), lineWidth: 1)
        }
    }
}

private struct CardRowView: View {
    let card: Flashcard
    let l10n: L10n
    let isSelected: Bool
    let isMultiSelectMode: Bool
    let isChecked: Bool
    let isBeingDragged: Bool
    let isAnyCardDragging: Bool
    let dragCount: Int
    let onSelect: () -> Void
    let onLongPress: () -> Void
    let onEdit: () -> Void
    let onBeginDrag: () -> NSItemProvider

    @State private var isHovered = false
    @GestureState private var isPressing = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let p = LunarPalette(for: colorScheme)
        let rowSelected = isMultiSelectMode ? isChecked : isSelected
        let activeHover = isHovered && !isAnyCardDragging
        let rowShape = RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous)

        HStack(spacing: LunarTokens.space2) {
            HStack(spacing: LunarTokens.space3) {
                if isMultiSelectMode {
                    Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15))
                        .foregroundStyle(isChecked ? p.accent : .secondary)
                        .frame(width: 18, height: 18)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(MathPlainText.format(card.front))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    HStack(spacing: LunarTokens.space2) {
                        if !card.cardType.isEmpty {
                            Text(card.cardType)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Text("·")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Text(l10n.difficultyName(card.difficulty))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)

                        if !card.layers.isEmpty {
                            Text("·")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Text("\(card.layers.count)")
                                .font(.system(size: 11))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer(minLength: LunarTokens.space3)

                VStack(alignment: .trailing, spacing: 3) {
                    Text(card.isDue() ? l10n.statusDue : l10n.formatIntervalDays(card.intervalDays))
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(card.isDue() ? p.accent : .secondary)

                    Text(card.masteryStage.label(in: l10n))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: onSelect)
            .animation(reduceMotion ? nil : LunarTokens.unfoldAnimation, value: isMultiSelectMode)
            .overlay {
                let dragPreview = CardDragChip(
                    title: MathPlainText.format(card.front),
                    fallbackTitle: l10n.cardFallbackTitle,
                    count: dragCount,
                    l10n: l10n
                )
                if isMultiSelectMode {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onSelect)
                        .onDrag(onBeginDrag) { dragPreview }
                } else {
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            LongPressGesture(minimumDuration: 0.4, maximumDistance: 8)
                                .updating($isPressing) { currentState, gestureState, _ in
                                    gestureState = currentState
                                }
                                .exclusively(before: TapGesture())
                                .onEnded { value in
                                    switch value {
                                    case .first:
                                        onLongPress()
                                    case .second:
                                        onSelect()
                                    }
                                }
                        )
                        .onDrag(onBeginDrag) { dragPreview }
                }
            }

            Button(action: onEdit) {
                Image(systemName: "pencil")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(
                        Color.primary.opacity(activeHover && !isMultiSelectMode ? 0.08 : 0.04),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .disabled(isMultiSelectMode)
            .opacity(isMultiSelectMode ? 0.22 : (activeHover || isSelected ? 1.0 : 0.55))
            .help(l10n.edit)
        }
        .padding(.horizontal, LunarTokens.space3)
        .padding(.vertical, LunarTokens.space2 + 2)
        .background(
            activeHover || rowSelected ? p.raised : p.surface,
            in: rowShape
        )
        .clipShape(rowShape)
        .overlay {
            rowShape.strokeBorder(
                rowSelected ? p.accent : p.hairline,
                lineWidth: rowSelected ? 1.5 : 1
            )
            .allowsHitTesting(false)
        }
        .onHover { hovering in
            guard !isAnyCardDragging else { return }
            isHovered = hovering
        }
        .scaleEffect(isPressing && !isAnyCardDragging ? 0.992 : 1.0)
        .animation(reduceMotion ? nil : LunarTokens.pressAnimation, value: isPressing)
        .opacity(isBeingDragged ? 0.32 : 1.0)
    }
}

struct BackChevronShape: Shape {
    func path(in rect: CGRect) -> Path {
        let d = min(rect.width, rect.height / 2)
        guard d > 0 else { return Path() }
        let leftX = rect.midX - d / 2
        let rightX = rect.midX + d / 2
        let topY = rect.midY - d
        let bottomY = rect.midY + d

        var path = Path()
        path.move(to: CGPoint(x: rightX, y: topY))
        path.addLine(to: CGPoint(x: leftX, y: rect.midY))
        path.addLine(to: CGPoint(x: rightX, y: bottomY))
        return path
    }
}

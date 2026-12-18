import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum LibrarySortOrder: String, CaseIterable, Identifiable {
    case custom
    case title
    case due
    case cards
    case mastery

    var id: String { rawValue }

    func label(in l10n: L10n) -> String {
        switch self {
        case .custom: l10n.isItalian ? "Ordine manuale" : "Custom order"
        case .title: l10n.isItalian ? "Titolo" : "Title"
        case .due: l10n.isItalian ? "Più da ripassare" : "Most due"
        case .cards: l10n.isItalian ? "Più schede" : "Most cards"
        case .mastery: l10n.isItalian ? "Padronanza" : "Mastery"
        }
    }
}

enum LibraryDragPayload: Equatable {
    case deck(id: String, sourceSubjectKey: String)
    case section(subjectKey: String)
}

enum SectionDropEdge: Equatable {
    case top
    case bottom
}

@Observable
@MainActor
final class LibraryDragController {
    var activeDrag: LibraryDragPayload?
    var preDragDecks: [Deck]?
    var hasLiveReordered: Bool = false
    var targetedDeckId: String?
    var targetedCrossSectionKey: String?
    var sectionDropIndicator: (subjectKey: String, edge: SectionDropEdge)?

    private var lastLiveSwapTargetId: String?
    private var pendingCooldownTargetId: String?
    private var lastLiveSwapAt: Date = .distantPast
    private var cleanupTimer: Timer?
    private var escMonitor: Any?

    var isAnyDragActive: Bool {
        activeDrag != nil
    }

    var draggingDeckId: String? {
        if case .deck(let id, _) = activeDrag { return id }
        return nil
    }

    var draggingSectionKey: String? {
        if case .section(let key) = activeDrag { return key }
        return nil
    }

    func beginDrag(
        _ payload: LibraryDragPayload,
        currentDecks: [Deck],
        libraryVM: LibraryViewModel
    ) {
        teardownMonitors()
        activeDrag = payload
        preDragDecks = currentDecks
        hasLiveReordered = false
        targetedDeckId = nil
        targetedCrossSectionKey = nil
        sectionDropIndicator = nil
        lastLiveSwapTargetId = nil
        pendingCooldownTargetId = nil
        lastLiveSwapAt = .distantPast

        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                Task { @MainActor in
                    self?.cancelDrag(libraryVM: libraryVM)
                }
            }
            return event
        }

        // AppKit's NSDraggingSession runs in .eventTracking mode, so a .default-mode
        // timer fires once the drag ends or cancels if performDrop was not invoked.
        let timer = Timer(timeInterval: 0.14, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.activeDrag != nil else { return }
                if (NSEvent.pressedMouseButtons & 1) == 0 {
                    self.cancelDrag(libraryVM: libraryVM)
                }
            }
        }
        RunLoop.main.add(timer, forMode: .default)
        cleanupTimer = timer
    }

    func finishDrop() {
        teardownMonitors()
        activeDrag = nil
        preDragDecks = nil
        hasLiveReordered = false
        targetedDeckId = nil
        targetedCrossSectionKey = nil
        sectionDropIndicator = nil
        lastLiveSwapTargetId = nil
        pendingCooldownTargetId = nil
    }

    func cancelDrag(libraryVM: LibraryViewModel) {
        guard activeDrag != nil else {
            teardownMonitors()
            return
        }
        let rollback = preDragDecks
        let didLiveReorder = hasLiveReordered
        finishDrop()

        if didLiveReorder, let rollback {
            withAnimation(LunarTokens.reorderAnimation) {
                _ = libraryVM.applyLocalDeckOrder(rollback.map(\.id))
            }
        }
    }

    func clearLiveSwapLock(for deckId: String? = nil) {
        if deckId == nil || lastLiveSwapTargetId == deckId {
            lastLiveSwapTargetId = nil
        }
        if deckId == nil || pendingCooldownTargetId == deckId {
            pendingCooldownTargetId = nil
        }
    }

    func updateSectionHover(targetKey: String, orderedSectionKeys: [String]) {
        guard case .section(let sourceKey) = activeDrag,
              let sourceIdx = orderedSectionKeys.firstIndex(of: sourceKey),
              let targetIdx = orderedSectionKeys.firstIndex(of: targetKey) else { return }

        if sourceIdx == targetIdx {
            sectionDropIndicator = nil
        } else if sourceIdx < targetIdx {
            sectionDropIndicator = (targetKey, .bottom)
        } else {
            sectionDropIndicator = (targetKey, .top)
        }
    }

    func performSectionDrop(targetKey: String, libraryVM: LibraryViewModel) -> Bool {
        guard case .section(let sourceKey) = activeDrag else { return false }
        finishDrop()
        guard sourceKey != targetKey else { return false }

        var previous: [Deck]?
        withAnimation(LunarTokens.reorderAnimation) {
            previous = libraryVM.applyLocalSectionMove(fromKey: sourceKey, toKey: targetKey)
        }
        guard let previous else { return false }
        let order = libraryVM.decks.map(\.id)
        Task {
            await libraryVM.persistDeckOrder(orderedIds: order, rollbackDecks: previous)
        }
        return true
    }

    func updateDeckHover(targetDeck: Deck, libraryVM: LibraryViewModel, now: Date = Date()) {
        guard case .deck(let draggedId, let sourceSubjectKey) = activeDrag else { return }
        let targetSubjectKey = LibraryViewModel.subjectKey(for: targetDeck.category)

        if targetSubjectKey == sourceSubjectKey {
            targetedCrossSectionKey = nil
            targetedDeckId = nil
            if draggedId == targetDeck.id {
                lastLiveSwapTargetId = nil
                pendingCooldownTargetId = nil
            } else if lastLiveSwapTargetId != targetDeck.id {
                if now.timeIntervalSince(lastLiveSwapAt) >= 0.12 {
                    pendingCooldownTargetId = nil
                    lastLiveSwapTargetId = targetDeck.id
                    lastLiveSwapAt = now
                    withAnimation(LunarTokens.reorderAnimation) {
                        if libraryVM.applyLocalDeckMoveWithinSubject(deckId: draggedId, toTargetDeckId: targetDeck.id) != nil {
                            hasLiveReordered = true
                        }
                    }
                } else {
                    pendingCooldownTargetId = targetDeck.id
                }
            }
        } else {
            lastLiveSwapTargetId = nil
            pendingCooldownTargetId = nil
            targetedDeckId = targetDeck.id
            targetedCrossSectionKey = targetSubjectKey
        }
    }

    func updateCrossSectionHover(targetSubjectKey: String) {
        guard case .deck(_, let sourceSubjectKey) = activeDrag else { return }
        lastLiveSwapTargetId = nil
        pendingCooldownTargetId = nil
        if targetSubjectKey != sourceSubjectKey {
            targetedCrossSectionKey = targetSubjectKey
            targetedDeckId = nil
        } else {
            targetedCrossSectionKey = nil
            targetedDeckId = nil
        }
    }

    func performDeckDrop(
        targetDeck: Deck?,
        targetSubject: String,
        libraryVM: LibraryViewModel
    ) -> Bool {
        guard case .deck(let draggedId, let sourceSubjectKey) = activeDrag else { return false }
        let rollback = preDragDecks ?? libraryVM.decks
        let didLiveReorder = hasLiveReordered
        let pendingCooldownId = pendingCooldownTargetId
        finishDrop()

        let targetSubjectKey = LibraryViewModel.subjectKey(for: targetSubject)
        if targetSubjectKey == sourceSubjectKey {
            if let targetDeck,
               targetDeck.id == pendingCooldownId,
               draggedId != targetDeck.id {
                withAnimation(LunarTokens.reorderAnimation) {
                    _ = libraryVM.applyLocalDeckMoveWithinSubject(deckId: draggedId, toTargetDeckId: targetDeck.id)
                }
            }
            let finalOrder = libraryVM.decks.map(\.id)
            if finalOrder != rollback.map(\.id) {
                Task {
                    await libraryVM.persistDeckOrder(orderedIds: finalOrder, rollbackDecks: rollback)
                }
            }
            return true
        } else {
            if didLiveReorder {
                _ = libraryVM.applyLocalDeckOrder(rollback.map(\.id))
            }
            var applied: LibraryViewModel.CrossSubjectDeckMove?
            withAnimation(LunarTokens.reorderAnimation) {
                applied = libraryVM.applyLocalCrossSubjectDeckMove(
                    deckId: draggedId,
                    toSubject: targetSubject,
                    targetDeckId: targetDeck?.id
                )
            }
            guard let applied else { return false }
            Task {
                await libraryVM.persistCrossSubjectDeckMove(applied)
            }
            return true
        }
    }

    private func teardownMonitors() {
        cleanupTimer?.invalidate()
        cleanupTimer = nil
        if let escMonitor {
            NSEvent.removeMonitor(escMonitor)
            self.escMonitor = nil
        }
    }
}

/// Full deck management library organized into reorderable subject sections with fluid card and section drag-and-drop.
public struct LibraryView: View {
    @Bindable var libraryVM: LibraryViewModel
    public let onNewDeck: () -> Void
    public let onEditDeck: (Deck) -> Void
    public let onStartStudy: (StudyLaunchRequest) -> Void

    @State private var selectedSubject: String?
    @State private var sortOrder: LibrarySortOrder = .custom
    @State private var dragController = LibraryDragController()
    @State private var deckPendingRename: Deck?
    @State private var deckPendingDelete: Deck?
    @FocusState private var isSearchFocused: Bool

    @Environment(\.colorScheme) private var colorScheme

    private let columns = [
        GridItem(.adaptive(minimum: 300), spacing: LunarTokens.space4)
    ]

    public init(
        libraryVM: LibraryViewModel,
        onNewDeck: @escaping () -> Void,
        onEditDeck: @escaping (Deck) -> Void,
        onStartStudy: @escaping (StudyLaunchRequest) -> Void
    ) {
        self.libraryVM = libraryVM
        self.onNewDeck = onNewDeck
        self.onEditDeck = onEditDeck
        self.onStartStudy = onStartStudy
    }

    private var availableSubjects: [String] {
        libraryVM.existingSubjects
    }

    private var canReorderDecks: Bool {
        sortOrder == .custom
            && libraryVM.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var displayedSections: [SubjectSection] {
        var filtered = libraryVM.filteredDecks(onlyDue: false)
        if let selectedSubject {
            let selectedKey = LibraryViewModel.subjectKey(for: selectedSubject)
            filtered = filtered.filter { LibraryViewModel.subjectKey(for: $0.category) == selectedKey }
        }
        let grouped = libraryVM.subjectSections(from: filtered)
        guard sortOrder != .custom else { return grouped }

        return grouped.map { section in
            var copy = section
            copy.decks = sortedDecks(section.decks)
            return copy
        }
    }

    private func sortedDecks(_ decks: [Deck]) -> [Deck] {
        switch sortOrder {
        case .custom:
            return decks
        case .title:
            return decks.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .due:
            return decks.sorted { lhs, rhs in
                if lhs.dueCount != rhs.dueCount { return lhs.dueCount > rhs.dueCount }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        case .cards:
            return decks.sorted { lhs, rhs in
                if lhs.cardCount != rhs.cardCount { return lhs.cardCount > rhs.cardCount }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        case .mastery:
            return decks.sorted { lhs, rhs in
                let lm = libraryVM.masteryPercent(for: lhs.id)
                let rm = libraryVM.masteryPercent(for: rhs.id)
                if lm != rm { return lm > rm }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        }
    }

    public var body: some View {
        let sections = displayedSections
        let orderedSectionKeys = sections.map(\.id)
        let canReorderSections = canReorderDecks && selectedSubject == nil && sections.count > 1
        let l10n = libraryVM.l10n
        let p = LunarPalette(for: colorScheme)

        ScrollView {
            VStack(alignment: .leading, spacing: LunarTokens.space5) {
                headerStrip(l10n: l10n, palette: p)
                    .geometryGroup()
                    .transaction { $0.animation = nil }

                if !libraryVM.decks.isEmpty {
                    filterBar(l10n: l10n)
                        .geometryGroup()
                        .transaction { $0.animation = nil }
                }

                if libraryVM.isLoading && libraryVM.decks.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 240)
                } else if sections.isEmpty {
                    emptyState(l10n: l10n)
                } else {
                    VStack(alignment: .leading, spacing: LunarTokens.space6) {
                        ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                            subjectSectionBlock(
                                section: section,
                                sectionIndex: index,
                                totalSections: sections.count,
                                orderedSectionKeys: orderedSectionKeys,
                                canReorderSections: canReorderSections,
                                l10n: l10n,
                                palette: p
                            )
                        }
                    }
                }
            }
            .padding(LunarTokens.space8)
        }
        .background(p.canvas)
        .onChange(of: availableSubjects) { _, updated in
            if let selectedSubject {
                let selectedKey = LibraryViewModel.subjectKey(for: selectedSubject)
                if !updated.contains(where: { LibraryViewModel.subjectKey(for: $0) == selectedKey }) {
                    self.selectedSubject = nil
                }
            }
        }
        .onDisappear {
            dragController.cancelDrag(libraryVM: libraryVM)
        }
        .navigationTitle("")
        .lunarToolbarSearchable(
            text: $libraryVM.searchQuery,
            isFocused: $isSearchFocused,
            prompt: l10n.searchPlaceholder
        )
        .sheet(item: $deckPendingRename) { deck in
            RenameDeckSheet(currentTitle: deck.title, l10n: l10n) { updatedTitle in
                Task { await libraryVM.renameDeck(id: deck.id, title: updatedTitle) }
            }
        }
        .confirmationDialog(
            l10n.delete,
            isPresented: Binding(
                get: { deckPendingDelete != nil },
                set: { if !$0 { deckPendingDelete = nil } }
            ),
            presenting: deckPendingDelete
        ) { deck in
            Button(l10n.delete, role: .destructive) {
                Task { await libraryVM.deleteDeck(id: deck.id) }
            }
            Button(l10n.cancel, role: .cancel) {}
        } message: { deck in
            Text("\(deck.title) (\(l10n.cardsCount(deck.cardCount)))")
        }
    }

    private func headerStrip(l10n: L10n, palette p: LunarPalette) -> some View {
        HStack(spacing: LunarTokens.space4) {
            Text(l10n.navAllDecks)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(p.textPrimary)
                .lineLimit(1)

            Spacer()

            ImportDeckMenuButton(title: l10n.importAction) { format in
                libraryVM.requestedDeckImportFormat = format
            }

            Button(l10n.newDeck, action: onNewDeck)
                .buttonStyle(LunarPrimaryButtonStyle())
        }
    }

    private func filterBar(l10n: L10n) -> some View {
        HStack(spacing: LunarTokens.space3) {
            LunarMenuPicker(
                selection: $selectedSubject,
                options: [(String?.none, l10n.allDisciplines)]
                    + availableSubjects.map { (String?.some($0), l10n.subjectDisplay($0)) }
            )

            LunarMenuPicker(
                selection: $sortOrder,
                options: LibrarySortOrder.allCases.map { ($0, $0.label(in: l10n)) }
            )

            if selectedSubject != nil || !libraryVM.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button(l10n.clearAction) {
                    selectedSubject = nil
                    libraryVM.searchQuery = ""
                }
                .buttonStyle(LunarGhostButtonStyle())
            }

            Spacer()
        }
    }

    @ViewBuilder
    private func subjectSectionBlock(
        section: SubjectSection,
        sectionIndex: Int,
        totalSections: Int,
        orderedSectionKeys: [String],
        canReorderSections: Bool,
        l10n: L10n,
        palette p: LunarPalette
    ) -> some View {
        let isDraggingSection = dragController.draggingSectionKey == section.id
        let isCrossSectionTarget = dragController.targetedCrossSectionKey == section.id
        let indicator = dragController.sectionDropIndicator?.subjectKey == section.id
            ? dragController.sectionDropIndicator?.edge
            : nil
        let sectionShape = RoundedRectangle(cornerRadius: LunarTokens.cardRadius, style: .continuous)

        let content = VStack(alignment: .leading, spacing: LunarTokens.space3) {
            sectionHeader(
                section: section,
                sectionIndex: sectionIndex,
                totalSections: totalSections,
                canReorderSections: canReorderSections,
                l10n: l10n,
                palette: p
            )

            LazyVGrid(columns: columns, spacing: LunarTokens.space4) {
                ForEach(section.decks) { deck in
                    deckTile(
                        for: deck,
                        in: section,
                        orderedSectionKeys: orderedSectionKeys,
                        l10n: l10n
                    )
                }
            }
        }
        .padding(isCrossSectionTarget ? LunarTokens.space2 : 0)
        .background(
            isCrossSectionTarget ? p.accent.opacity(0.05) : Color.clear,
            in: sectionShape
        )
        .overlay {
            if isCrossSectionTarget {
                sectionShape
                    .strokeBorder(p.accent.opacity(0.45), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: indicator == .top ? .top : .bottom) {
            if let indicator {
                Capsule(style: .continuous)
                    .fill(p.accent)
                    .frame(height: 2)
                    .padding(.horizontal, 4)
                    .offset(y: indicator == .top ? -LunarTokens.space3 : LunarTokens.space3)
                    .allowsHitTesting(false)
            }
        }
        .opacity(isDraggingSection ? 0.42 : 1.0)
        .animation(LunarTokens.hoverAnimation, value: isCrossSectionTarget)

        if canReorderDecks {
            content
                .contentShape(sectionShape)
                .onDrop(
                    of: [.text],
                    delegate: UnifiedLibraryDropDelegate(
                        targetDeck: nil,
                        section: section,
                        orderedSectionKeys: orderedSectionKeys,
                        dragController: dragController,
                        libraryVM: libraryVM
                    )
                )
        } else {
            content
        }
    }

    @ViewBuilder
    private func sectionHeader(
        section: SubjectSection,
        sectionIndex: Int,
        totalSections: Int,
        canReorderSections: Bool,
        l10n: L10n,
        palette p: LunarPalette
    ) -> some View {
        let displayTitle = l10n.subjectDisplay(section.subject)
        let headerRow = VStack(alignment: .leading, spacing: LunarTokens.space2) {
            HStack(spacing: LunarTokens.space2) {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(p.textMuted)

                Text(displayTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(p.textPrimary)
                    .lineLimit(1)

                Spacer()
            }
            .contentShape(Rectangle())

            Rectangle()
                .fill(p.hairline)
                .frame(height: 1)
        }

        if canReorderSections {
            headerRow
                .onDrag {
                    dragController.beginDrag(
                        .section(subjectKey: section.id),
                        currentDecks: libraryVM.decks,
                        libraryVM: libraryVM
                    )
                    return NSItemProvider(object: "section:\(section.id)" as NSString)
                } preview: {
                    SectionDragChip(title: displayTitle)
                }
                .contextMenu {
                    Button {
                        Task {
                            await libraryVM.moveSubjectSection(subjectKey: section.id, offset: -1)
                        }
                    } label: {
                        Label(l10n.moveSectionUp, systemImage: "arrow.up")
                    }
                    .disabled(sectionIndex == 0)

                    Button {
                        Task {
                            await libraryVM.moveSubjectSection(subjectKey: section.id, offset: 1)
                        }
                    } label: {
                        Label(l10n.moveSectionDown, systemImage: "arrow.down")
                    }
                    .disabled(sectionIndex >= totalSections - 1)
                }
        } else {
            headerRow
        }
    }

    @ViewBuilder
    private func deckTile(
        for deck: Deck,
        in section: SubjectSection,
        orderedSectionKeys: [String],
        l10n: L10n
    ) -> some View {
        let cards = libraryVM.cards(for: deck.id)
        let dueCards = cards.filter { $0.isDue() }

        let tile = LibraryManagementDeckTile(
            deck: deck,
            l10n: l10n,
            masteryRatio: libraryVM.masteryRatio(for: deck.id),
            masteryPercent: libraryVM.masteryPercent(for: deck.id),
            isDragging: dragController.draggingDeckId == deck.id,
            isDropTarget: dragController.targetedDeckId == deck.id && dragController.draggingDeckId != deck.id,
            isAnyDragActive: dragController.isAnyDragActive,
            onOpen: {
                LunarHaptics.performSelection(enabled: libraryVM.preferences.hapticsEnabled)
                libraryVM.selection = .deck(deck.id)
            },
            onStudyDue: dueCards.isEmpty ? nil : {
                onStartStudy(StudyLaunchRequest(deck: deck, cards: dueCards, mode: .standard))
            },
            onStudyAll: cards.isEmpty ? nil : {
                onStartStudy(StudyLaunchRequest(deck: deck, cards: cards, mode: .standard))
            },
            onEdit: { onEditDeck(deck) },
            onRename: { deckPendingRename = deck },
            onExport: {
                libraryVM.requestedImportExportDeckId = deck.id
                libraryVM.requestedImportExportTab = .export
            },
            onDelete: { deckPendingDelete = deck }
        )

        if canReorderDecks {
            tile
                .onDrag {
                    dragController.beginDrag(
                        .deck(id: deck.id, sourceSubjectKey: section.id),
                        currentDecks: libraryVM.decks,
                        libraryVM: libraryVM
                    )
                    return NSItemProvider(object: "deck:\(deck.id)" as NSString)
                } preview: {
                    DeckDragChip(title: deck.title)
                }
                .onDrop(
                    of: [.text],
                    delegate: UnifiedLibraryDropDelegate(
                        targetDeck: deck,
                        section: section,
                        orderedSectionKeys: orderedSectionKeys,
                        dragController: dragController,
                        libraryVM: libraryVM
                    )
                )
        } else {
            tile
        }
    }

    @ViewBuilder
    private func emptyState(l10n: L10n) -> some View {
        ContentUnavailableView {
            Label(l10n.noDecksYet, systemImage: "square.grid.2x2")
        } actions: {
            if selectedSubject != nil || !libraryVM.searchQuery.isEmpty {
                Button(l10n.clearAction) {
                    selectedSubject = nil
                    libraryVM.searchQuery = ""
                }
                .buttonStyle(LunarGlassButtonStyle())
            } else {
                Button(l10n.newDeck, action: onNewDeck)
                    .buttonStyle(LunarPrimaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, minHeight: 260)
    }
}

private struct UnifiedLibraryDropDelegate: DropDelegate {
    let targetDeck: Deck?
    let section: SubjectSection
    let orderedSectionKeys: [String]
    let dragController: LibraryDragController
    let libraryVM: LibraryViewModel

    func validateDrop(info: DropInfo) -> Bool {
        guard let activeDrag = dragController.activeDrag else { return false }
        if case .deck(let draggedId, _) = activeDrag, targetDeck?.id == draggedId {
            return false
        }
        return true
    }

    func dropEntered(info: DropInfo) {
        updateHoverState()
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        updateHoverState()
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if let targetDeck {
            if dragController.targetedDeckId == targetDeck.id {
                dragController.targetedDeckId = nil
            }
            dragController.clearLiveSwapLock(for: targetDeck.id)
        } else {
            if dragController.targetedCrossSectionKey == section.id {
                dragController.targetedCrossSectionKey = nil
            }
            if dragController.sectionDropIndicator?.subjectKey == section.id {
                dragController.sectionDropIndicator = nil
            }
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        switch dragController.activeDrag {
        case .section:
            return dragController.performSectionDrop(targetKey: section.id, libraryVM: libraryVM)
        case .deck:
            return dragController.performDeckDrop(
                targetDeck: targetDeck,
                targetSubject: section.subject,
                libraryVM: libraryVM
            )
        case nil:
            return false
        }
    }

    private func updateHoverState() {
        switch dragController.activeDrag {
        case .section:
            dragController.updateSectionHover(targetKey: section.id, orderedSectionKeys: orderedSectionKeys)
        case .deck:
            if let targetDeck {
                dragController.updateDeckHover(targetDeck: targetDeck, libraryVM: libraryVM)
            } else {
                dragController.updateCrossSectionHover(targetSubjectKey: section.id)
            }
        case nil:
            break
        }
    }
}

private struct DeckDragChip: View {
    let title: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = LunarPalette(for: colorScheme)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        HStack(spacing: 8) {
            Image(systemName: "book.closed")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(p.accent)

            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(p.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: 220, alignment: .leading)
        .background(p.raised, in: shape)
        .overlay {
            shape.strokeBorder(p.accent.opacity(0.45), lineWidth: 1)
        }
    }
}

private struct SectionDragChip: View {
    let title: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = LunarPalette(for: colorScheme)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        HStack(spacing: 8) {
            Image(systemName: "square.stack.3d.up")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(p.accent)

            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(p.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: 260, alignment: .leading)
        .background(p.raised, in: shape)
        .overlay {
            shape.strokeBorder(p.accent.opacity(0.45), lineWidth: 1)
        }
    }
}

private struct LibraryManagementDeckTile: View {
    let deck: Deck
    let l10n: L10n
    let masteryRatio: Double
    let masteryPercent: Int
    let isDragging: Bool
    let isDropTarget: Bool
    let isAnyDragActive: Bool
    let onOpen: () -> Void
    let onStudyDue: (() -> Void)?
    let onStudyAll: (() -> Void)?
    let onEdit: () -> Void
    let onRename: () -> Void
    let onExport: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    private var metadataLine: String {
        if deck.chapters.isEmpty {
            return l10n.cardsCount(deck.cardCount)
        }
        return "\(l10n.cardsCount(deck.cardCount)) · \(l10n.chaptersCount(deck.chapters.count))"
    }

    var body: some View {
        let p = LunarPalette(for: colorScheme)
        let shape = RoundedRectangle(cornerRadius: LunarTokens.cardRadius, style: .continuous)
        let activeHover = isHovered && !isAnyDragActive

        VStack(alignment: .leading, spacing: LunarTokens.space3) {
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

                HStack(spacing: LunarTokens.space2) {
                    Text(metadataLine)
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(p.textMuted)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Spacer()
                    Text("\(masteryPercent)%")
                        .font(.system(size: 12, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(p.textMuted)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                MasteryBar(progress: masteryRatio)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onOpen)

            HStack(spacing: LunarTokens.space2) {
                if let onStudyDue {
                    Button(l10n.reviewDue(deck.dueCount), action: onStudyDue)
                        .buttonStyle(LunarPrimaryButtonStyle(compact: true))
                } else if let onStudyAll {
                    Button(l10n.studyAll, action: onStudyAll)
                        .buttonStyle(LunarGlassButtonStyle(compact: true))
                }

                Spacer()

                Menu {
                    Button(l10n.editDeckTitle, action: onEdit)
                    Button(l10n.isItalian ? "Rinomina" : "Rename", action: onRename)
                    Button(l10n.exportAction, action: onExport)
                    Divider()
                    Button(l10n.delete, role: .destructive, action: onDelete)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(p.textSecondary)
                        .frame(width: 28, height: 24)
                        .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .padding(.top, 2)
        }
        .padding(LunarTokens.space5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lunarSurfaceCard(cornerRadius: LunarTokens.cardRadius, isSelected: isDropTarget, isHovered: activeHover)
        .contentShape(shape)
        .opacity(isDragging ? 0.38 : 1.0)
        .geometryGroup()
        .onChange(of: isAnyDragActive) { _, dragging in
            if dragging {
                isHovered = false
            }
        }
        .onHover { hovering in
            guard !isAnyDragActive else { return }
            isHovered = hovering
        }
        .contextMenu {
            Button(l10n.editDeckTitle, action: onEdit)
            Button(l10n.isItalian ? "Rinomina" : "Rename", action: onRename)
            Button(l10n.exportAction, action: onExport)
            Divider()
            Button(l10n.delete, role: .destructive, action: onDelete)
        }
    }
}

private struct RenameDeckSheet: View {
    let currentTitle: String
    let l10n: L10n
    let onRename: (String) -> Void

    @State private var draftTitle: String
    @Environment(\.dismiss) private var dismiss

    init(currentTitle: String, l10n: L10n, onRename: @escaping (String) -> Void) {
        self.currentTitle = currentTitle
        self.l10n = l10n
        self.onRename = onRename
        _draftTitle = State(initialValue: currentTitle)
    }

    private var trimmed: String {
        draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmed.isEmpty && trimmed != currentTitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LunarTokens.space4) {
            Text(l10n.isItalian ? "Rinomina mazzo" : "Rename Deck")
                .font(.system(size: 16, weight: .semibold))

            TextField(l10n.deckTitleField, text: $draftTitle)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    if canSave {
                        onRename(trimmed)
                        dismiss()
                    }
                }

            HStack {
                Spacer()
                Button(l10n.cancel) { dismiss() }
                    .buttonStyle(LunarGlassButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(l10n.save) {
                    onRename(trimmed)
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

private struct ImportDeckMenuButton: View {
    let title: String
    let onSelectFormat: (IOFormat) -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let p = LunarPalette(for: colorScheme)

        Menu {
            ForEach(IOFormat.importCases) { format in
                Button {
                    onSelectFormat(format)
                } label: {
                    Label(format.importMenuLabel, systemImage: format.menuIconName)
                }
            }
        } label: {
            HStack(spacing: LunarTokens.space2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isEnabled ? p.textPrimary : p.textMuted)
                    .lineLimit(1)

                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(p.textSecondary)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 7)
            .background(
                p.raised.opacity(isHovered ? 1.0 : 0.85),
                in: Capsule(style: .continuous)
            )
            .opacity(isEnabled ? 1.0 : 0.45)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .animation(LunarTokens.hoverAnimation, value: isHovered)
        .onHover { isHovered = $0 }
    }
}

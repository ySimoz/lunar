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

/// Full deck management grid with single header hierarchy, clean card selection
/// (no nested buttons), and smooth native AppKit `.onDrag`/`.onDrop` reordering.
public struct LibraryView: View {
    @Bindable var libraryVM: LibraryViewModel
    public let onNewDeck: () -> Void
    public let onEditDeck: (Deck) -> Void
    public let onStartStudy: (StudyLaunchRequest) -> Void

    @State private var selectedSubject: String?
    @State private var sortOrder: LibrarySortOrder = .custom
    @State private var draggingDeckId: String?
    @State private var targetedDeckId: String?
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
        Array(Set(libraryVM.decks.map { $0.category.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }))
            .sorted()
    }

    private var canReorder: Bool {
        sortOrder == .custom
            && selectedSubject == nil
            && libraryVM.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var displayedDecks: [Deck] {
        var filtered = libraryVM.filteredDecks(onlyDue: false)
        if let selectedSubject {
            filtered = filtered.filter { $0.category == selectedSubject }
        }
        switch sortOrder {
        case .custom:
            return filtered
        case .title:
            return filtered.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .due:
            return filtered.sorted { lhs, rhs in
                if lhs.dueCount != rhs.dueCount { return lhs.dueCount > rhs.dueCount }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        case .cards:
            return filtered.sorted { lhs, rhs in
                if lhs.cardCount != rhs.cardCount { return lhs.cardCount > rhs.cardCount }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        case .mastery:
            return filtered.sorted { lhs, rhs in
                let lm = libraryVM.masteryPercent(for: lhs.id)
                let rm = libraryVM.masteryPercent(for: rhs.id)
                if lm != rm { return lm > rm }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        }
    }

    private var totalChaptersCount: Int {
        libraryVM.decks.reduce(0) { $0 + libraryVM.chapterNames(for: $1).count }
    }

    public var body: some View {
        let decks = displayedDecks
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
                } else if decks.isEmpty {
                    emptyState(l10n: l10n)
                } else {
                    LazyVGrid(columns: columns, spacing: LunarTokens.space4) {
                        ForEach(decks) { deck in
                            deckTile(for: deck, l10n: l10n)
                        }
                    }
                    .animation(.easeOut(duration: 0.2), value: decks.map(\.id))
                    .transaction { $0.animation = nil }
                }
            }
            .padding(LunarTokens.space8)
        }
        .background(p.canvas)
        .onDrop(of: [.text], isTargeted: nil) { _ in
            draggingDeckId = nil
            targetedDeckId = nil
            return false
        }
        .onDisappear {
            draggingDeckId = nil
            targetedDeckId = nil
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
            VStack(alignment: .leading, spacing: LunarTokens.space1) {
                Text(l10n.navAllDecks)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(p.textPrimary)
                    .lineLimit(1)

                Text("\(libraryVM.decks.count) · \(l10n.chaptersCount(totalChaptersCount)) · \(l10n.cardsCount(libraryVM.totalCards))")
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(p.textSecondary)
                    .lineLimit(1)
            }

            Spacer()

            Button(l10n.importAction) {
                libraryVM.requestedImportExportDeckId = nil
                libraryVM.requestedImportExportTab = .import
            }
            .buttonStyle(LunarGlassButtonStyle())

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
    private func deckTile(for deck: Deck, l10n: L10n) -> some View {
        let cards = libraryVM.cards(for: deck.id)
        let dueCards = cards.filter { $0.isDue() }

        let tile = LibraryManagementDeckTile(
            deck: deck,
            l10n: l10n,
            masteryRatio: libraryVM.masteryRatio(for: deck.id),
            masteryPercent: libraryVM.masteryPercent(for: deck.id),
            isDragging: draggingDeckId == deck.id,
            isDropTarget: targetedDeckId == deck.id && draggingDeckId != deck.id,
            isAnyDeckDragging: draggingDeckId != nil,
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

        if canReorder {
            tile
                .onDrag {
                    draggingDeckId = deck.id
                    return NSItemProvider(object: "deck:\(deck.id)" as NSString)
                } preview: {
                    DeckDragChip(title: deck.title)
                }
                .onDrop(
                    of: [.text],
                    delegate: DeckReorderDropDelegate(
                        targetDeckId: deck.id,
                        draggingDeckId: $draggingDeckId,
                        targetedDeckId: $targetedDeckId,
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

private struct DeckReorderDropDelegate: DropDelegate {
    let targetDeckId: String
    @Binding var draggingDeckId: String?
    @Binding var targetedDeckId: String?
    let libraryVM: LibraryViewModel

    func dropEntered(info: DropInfo) {
        if let draggedId = draggingDeckId, draggedId != targetDeckId {
            targetedDeckId = targetDeckId
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        if let draggedId = draggingDeckId, draggedId != targetDeckId, targetedDeckId != targetDeckId {
            targetedDeckId = targetDeckId
        }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if targetedDeckId == targetDeckId {
            targetedDeckId = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        let draggedId = draggingDeckId
        draggingDeckId = nil
        targetedDeckId = nil

        guard let draggedId, draggedId != targetDeckId else { return false }
        var order = libraryVM.decks.map(\.id)
        guard let from = order.firstIndex(of: draggedId),
              let to = order.firstIndex(of: targetDeckId) else { return false }

        order.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        withAnimation(.easeOut(duration: 0.2)) {
            _ = libraryVM.applyLocalDeckOrder(order)
        }
        Task {
            await libraryVM.reorderDecks(orderedIds: order)
        }
        return true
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

private struct LibraryManagementDeckTile: View {
    let deck: Deck
    let l10n: L10n
    let masteryRatio: Double
    let masteryPercent: Int
    let isDragging: Bool
    let isDropTarget: Bool
    let isAnyDeckDragging: Bool
    let onOpen: () -> Void
    let onStudyDue: (() -> Void)?
    let onStudyAll: (() -> Void)?
    let onEdit: () -> Void
    let onRename: () -> Void
    let onExport: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = LunarPalette(for: colorScheme)
        let shape = RoundedRectangle(cornerRadius: LunarTokens.cardRadius, style: .continuous)
        let activeHover = isHovered && !isAnyDeckDragging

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
                    Text("\(l10n.subjectDisplay(deck.category)) · \(l10n.cardsCount(deck.cardCount)) · \(l10n.chaptersCount(deck.chapters.count))")
                        .font(.system(size: 12))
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
        .clipShape(shape)
        .opacity(isDragging ? 0.38 : 1.0)
        .geometryGroup()
        .onHover { hovering in
            guard !isAnyDeckDragging else { return }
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

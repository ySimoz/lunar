import Foundation
import Observation

/// A named chapter section of cards for collapsible `DisclosureGroup` rendering.
public struct ChapterGroup: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public var cards: [Flashcard]

    public init(title: String, cards: [Flashcard]) {
        self.id = title
        self.title = title
        self.cards = cards
    }
}

/// Manages card filtering, chapter grouping, reordering, multi-select, and card CRUD for one deck.
@Observable
@MainActor
public final class DeckDetailViewModel {
    public var deck: Deck
    public var cards: [Flashcard] = []
    public var filterChapter: String? = nil
    public var filterDifficulty: Difficulty? = nil
    public var dueOnly: Bool = false
    public var searchQuery: String = ""

    public var selectedCardID: String?
    public var isMultiSelectMode: Bool = false
    public var selectedCardIDs: Set<String> = []
    public var expandedChapters: Set<String> = []

    public var isLoading: Bool = false
    public var errorMessage: String?

    private let client: (any CoreClientProtocol)?

    public init(deck: Deck, initialCards: [Flashcard] = [], client: (any CoreClientProtocol)? = nil) {
        self.deck = deck
        self.cards = initialCards.sorted { $0.order < $1.order }
        self.client = client
        self.expandedChapters = Set(
            Self.chapterGroups(
                for: self.cards,
                deckChapters: deck.chapters,
                includeEmptyDeclaredChapters: true
            ).map(\.title)
        )
    }

    // MARK: - Computed Properties

    public var filteredCards: [Flashcard] {
        Self.filterCards(
            cards,
            chapter: filterChapter,
            difficulty: filterDifficulty,
            dueOnly: dueOnly,
            searchQuery: searchQuery
        )
    }

    public var chapterGroups: [ChapterGroup] {
        Self.chapterGroups(
            for: filteredCards,
            deckChapters: deck.chapters,
            includeEmptyDeclaredChapters: !hasActiveFilters
        )
    }

    /// Cards with no chapter topic (e.g. legacy data or flat imports), rendered without a placeholder chapter header.
    public var ungroupedCards: [Flashcard] {
        filteredCards.filter { $0.topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    public var selectedCard: Flashcard? {
        guard let selectedCardID else { return nil }
        return cards.first { $0.id == selectedCardID }
    }

    public var dueCardsCount: Int {
        cards.filter { $0.isDue() }.count
    }

    public var masteryPercent: Int {
        DeckMetrics.masteryPercent(for: cards)
    }

    public var hasActiveFilters: Bool {
        filterChapter != nil || filterDifficulty != nil || dueOnly || !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Reorder is safe when no filter narrows a chapter's cards.
    public var canReorderCards: Bool {
        !hasActiveFilters
    }

    // MARK: - Pure Filtering & Grouping

    public nonisolated static func filterCards(
        _ cards: [Flashcard],
        chapter: String? = nil,
        difficulty: Difficulty? = nil,
        dueOnly: Bool = false,
        searchQuery: String = "",
        now: Date = Date()
    ) -> [Flashcard] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return cards.filter { card in
            if let chapter, !chapter.isEmpty {
                let cardChapter = card.topic.trimmingCharacters(in: .whitespacesAndNewlines)
                if cardChapter != chapter {
                    return false
                }
            }
            if let difficulty, card.difficulty != difficulty {
                return false
            }
            if dueOnly, !card.isDue(relativeTo: now) {
                return false
            }
            if !trimmed.isEmpty {
                let matchesText = card.front.lowercased().contains(trimmed)
                    || card.back.lowercased().contains(trimmed)
                    || card.topic.lowercased().contains(trimmed)
                    || card.explanation.lowercased().contains(trimmed)
                    || card.tags.contains { $0.lowercased().contains(trimmed) }
                if !matchesText {
                    return false
                }
            }
            return true
        }
    }

    public nonisolated static func chapterGroups(
        for cards: [Flashcard],
        deckChapters: [String],
        includeEmptyDeclaredChapters: Bool = false
    ) -> [ChapterGroup] {
        let grouped = Dictionary(grouping: cards.compactMap { card -> (String, Flashcard)? in
            let topic = card.topic.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !topic.isEmpty else { return nil }
            return (topic, card)
        }, by: \.0).mapValues { $0.map(\.1) }

        var orderedTitles: [String] = []
        var seen = Set<String>()

        for chapter in deckChapters {
            let trimmed = chapter.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !seen.contains(trimmed) else { continue }
            guard includeEmptyDeclaredChapters || grouped[trimmed] != nil else { continue }
            orderedTitles.append(trimmed)
            seen.insert(trimmed)
        }

        let extraTitles = grouped.keys
            .filter { !seen.contains($0) }
            .sorted()
        orderedTitles.append(contentsOf: extraTitles)

        return orderedTitles.compactMap { title in
            let chapterCards = grouped[title] ?? []
            if !includeEmptyDeclaredChapters && chapterCards.isEmpty {
                return nil
            }
            return ChapterGroup(title: title, cards: chapterCards)
        }
    }

    // MARK: - Selection & Expansion Helpers

    /// Synchronously updates the view model when switching decks in-place without tearing down the SwiftUI view.
    public func sync(deck: Deck, cards cachedCards: [Flashcard]) {
        let isDifferentDeck = self.deck.id != deck.id
        self.deck = deck
        self.cards = cachedCards.sorted { $0.order < $1.order }

        if isDifferentDeck {
            selectedCardID = nil
            isMultiSelectMode = false
            selectedCardIDs.removeAll()
            filterChapter = nil
            filterDifficulty = nil
            dueOnly = false
            searchQuery = ""
            isLoading = false
            errorMessage = nil
            expandedChapters = Set(
                Self.chapterGroups(
                    for: self.cards,
                    deckChapters: deck.chapters,
                    includeEmptyDeclaredChapters: true
                ).map(\.title)
            )
        }
    }

    /// Reconciles local UI state when the deck or card list changes externally (e.g. Undo/Redo).
    public func reconcileExternalSync(deck: Deck, cards updatedCards: [Flashcard]) {
        guard self.deck.id == deck.id else {
            sync(deck: deck, cards: updatedCards)
            return
        }

        let previousChapters = Set(
            Self.chapterGroups(
                for: self.cards,
                deckChapters: self.deck.chapters,
                includeEmptyDeclaredChapters: true
            ).map(\.title)
        )

        self.deck = deck
        self.cards = updatedCards.sorted { $0.order < $1.order }

        let nextChapters = Set(
            Self.chapterGroups(
                for: self.cards,
                deckChapters: deck.chapters,
                includeEmptyDeclaredChapters: true
            ).map(\.title)
        )
        expandedChapters.formUnion(nextChapters.subtracting(previousChapters))

        let validIDs = Set(self.cards.map(\.id))
        if let selectedCardID, !validIDs.contains(selectedCardID) {
            self.selectedCardID = nil
        }
        selectedCardIDs.formIntersection(validIDs)

        if let activeFilter = filterChapter, !nextChapters.contains(activeFilter) {
            filterChapter = nil
        }
    }

    public func isChapterExpanded(_ title: String) -> Bool {
        expandedChapters.contains(title)
    }

    public func setChapter(_ title: String, expanded: Bool) {
        if expanded {
            expandedChapters.insert(title)
        } else {
            expandedChapters.remove(title)
        }
    }

    public func clearFilters() {
        filterChapter = nil
        filterDifficulty = nil
        dueOnly = false
        searchQuery = ""
    }

    public func toggleMultiSelect() {
        isMultiSelectMode.toggle()
        if !isMultiSelectMode {
            selectedCardIDs.removeAll()
        }
    }

    public func toggleCardSelection(_ id: String) {
        if selectedCardIDs.contains(id) {
            selectedCardIDs.remove(id)
        } else {
            selectedCardIDs.insert(id)
        }
    }

    public func beginMultiSelect(selecting id: String) {
        guard cards.contains(where: { $0.id == id }) else { return }
        isMultiSelectMode = true
        selectedCardIDs.insert(id)
    }

    // MARK: - API Operations

    public func loadCards() async {
        guard let client else { return }
        let targetDeckId = deck.id
        if cards.isEmpty {
            isLoading = true
        }
        errorMessage = nil
        defer { isLoading = false }

        do {
            let loaded = try await client.listDeckCards(deckId: targetDeckId)
            guard self.deck.id == targetDeckId else { return }
            self.cards = loaded
            let allChapterTitles = Set(
                Self.chapterGroups(
                    for: loaded,
                    deckChapters: deck.chapters,
                    includeEmptyDeclaredChapters: true
                ).map(\.title)
            )
            if expandedChapters.isEmpty {
                expandedChapters = allChapterTitles
            } else {
                expandedChapters.formUnion(allChapterTitles)
            }
            if let selectedCardID, !loaded.contains(where: { $0.id == selectedCardID }) {
                self.selectedCardID = nil
            }
        } catch {
            if self.deck.id == targetDeckId {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    @discardableResult
    public func saveCard(_ draft: Flashcard, isNew: Bool) async -> Flashcard? {
        guard let client else { return nil }
        do {
            let saved: Flashcard
            if isNew {
                var newCard = draft
                newCard.deckId = deck.id
                newCard.order = cards.count
                saved = try await client.createCard(newCard)
                cards.append(saved)
            } else {
                saved = try await client.updateCard(id: draft.id, draft)
                if let idx = cards.firstIndex(where: { $0.id == saved.id }) {
                    cards[idx] = saved
                }
            }
            let chapterTitle = saved.topic.trimmingCharacters(in: .whitespacesAndNewlines)
            if !chapterTitle.isEmpty {
                if !deck.chapters.contains(chapterTitle) {
                    deck.chapters.append(chapterTitle)
                }
                expandedChapters.insert(chapterTitle)
            }
            selectedCardID = saved.id
            errorMessage = nil
            return saved
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func deleteCard(id: String) async {
        guard let client else { return }
        do {
            try await client.deleteCard(id: id)
            cards.removeAll { $0.id == id }
            selectedCardIDs.remove(id)
            if selectedCardID == id {
                selectedCardID = nil
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func withUndoGroup<T>(action: String, _ body: () async -> T) async -> T {
        if let client {
            try? await client.beginUndoGroup(action: action)
        }
        let result = await body()
        if let client {
            _ = try? await client.endUndoGroup()
        }
        return result
    }

    public func deleteSelectedCards() async {
        let idsToDelete = Array(selectedCardIDs)
        guard !idsToDelete.isEmpty else { return }
        let actionName = idsToDelete.count == 1 ? "delete_card" : "delete_cards"
        await withUndoGroup(action: actionName) {
            for id in idsToDelete {
                await deleteCard(id: id)
            }
        }
        isMultiSelectMode = false
        selectedCardIDs.removeAll()
    }

    public func moveSelectedCards(toChapter chapter: String) async {
        guard let client else { return }
        let trimmedChapter = chapter.trimmingCharacters(in: .whitespacesAndNewlines)
        let idsToMove = selectedCardIDs
        guard !trimmedChapter.isEmpty, !idsToMove.isEmpty else { return }

        let didMove = await withUndoGroup(action: "move_cards") {
            for idx in cards.indices where idsToMove.contains(cards[idx].id) {
                var updated = cards[idx]
                updated.topic = trimmedChapter
                do {
                    let saved = try await client.updateCard(id: updated.id, updated)
                    cards[idx] = saved
                } catch {
                    errorMessage = error.localizedDescription
                    return false
                }
            }
            return true
        }
        guard didMove else { return }
        if !deck.chapters.contains(trimmedChapter) {
            deck.chapters.append(trimmedChapter)
        }
        expandedChapters.insert(trimmedChapter)
        isMultiSelectMode = false
        selectedCardIDs.removeAll()
    }

    /// Transfers one or more cards to `targetDeckId`, optional `targetTopic`, and optional `targetIndex` via `POST /api/cards/transfer`.
    @discardableResult
    public func transferCards(
        cardIds: [String],
        targetDeckId: String,
        targetTopic: String?,
        targetIndex: Int? = nil
    ) async -> Int? {
        let uniqueIds = Array(NSOrderedSet(array: cardIds).compactMap { $0 as? String })
            .filter { !$0.isEmpty }
        guard !uniqueIds.isEmpty, !targetDeckId.isEmpty else { return nil }

        let normalizedTopic = (targetTopic ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let movedCount: Int
        if let client {
            do {
                movedCount = try await client.transferCards(
                    cardIds: uniqueIds,
                    targetDeckId: targetDeckId,
                    targetTopic: normalizedTopic,
                    targetIndex: targetIndex
                )
            } catch {
                errorMessage = error.localizedDescription
                return nil
            }
        } else {
            movedCount = uniqueIds.count
        }

        let movedSet = Set(uniqueIds)
        if targetDeckId == deck.id {
            if let client {
                // Reload authoritative deck order after backend transfer/re-sequencing.
                if let refreshed = try? await client.listDeckCards(deckId: deck.id) {
                    cards = refreshed.sorted { $0.order < $1.order }
                } else {
                    for idx in cards.indices where movedSet.contains(cards[idx].id) {
                        cards[idx].topic = normalizedTopic
                    }
                }
            } else {
                var movedBefore = 0
                if let targetIndex {
                    let chapterCards = cards.filter {
                        $0.topic.trimmingCharacters(in: .whitespacesAndNewlines) == normalizedTopic
                    }
                    let clampedBefore = min(max(targetIndex, 0), chapterCards.count)
                    movedBefore = chapterCards.prefix(clampedBefore).filter { movedSet.contains($0.id) }.count
                }
                for idx in cards.indices where movedSet.contains(cards[idx].id) {
                    cards[idx].topic = normalizedTopic
                }
                if let targetIndex {
                    let cardsById = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })
                    let movedCards = uniqueIds.compactMap { cardsById[$0] }
                    var remaining = cards.filter { !movedSet.contains($0.id) }
                    let chapterIndices = remaining.indices.filter {
                        remaining[$0].topic.trimmingCharacters(in: .whitespacesAndNewlines) == normalizedTopic
                    }
                    let adjustedTarget = max(0, targetIndex - movedBefore)
                    let clamped = min(adjustedTarget, chapterIndices.count)
                    let insertOffset: Int = if chapterIndices.isEmpty {
                        remaining.count
                    } else if clamped >= chapterIndices.count {
                        (chapterIndices.last ?? remaining.count - 1) + 1
                    } else {
                        chapterIndices[clamped]
                    }
                    remaining.insert(contentsOf: movedCards, at: insertOffset)
                    for idx in remaining.indices {
                        remaining[idx].order = idx
                    }
                    cards = remaining
                }
            }
            if !normalizedTopic.isEmpty {
                if !deck.chapters.contains(normalizedTopic) {
                    deck.chapters.append(normalizedTopic)
                }
                expandedChapters.insert(normalizedTopic)
            }
        } else {
            cards.removeAll { movedSet.contains($0.id) }
            if let selectedCardID, movedSet.contains(selectedCardID) {
                self.selectedCardID = nil
            }
        }

        selectedCardIDs.subtract(movedSet)
        if selectedCardIDs.isEmpty {
            isMultiSelectMode = false
        }
        errorMessage = nil
        return movedCount
    }

    // MARK: - Inline Chapter CRUD

    @discardableResult
    public func addChapter(_ title: String) async -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !deck.chapters.contains(trimmed)
        else { return false }

        var updatedDeck = deck
        updatedDeck.chapters.append(trimmed)

        if let client {
            let ok = await withUndoGroup(action: "add_chapter") {
                do {
                    deck = try await client.updateDeck(id: deck.id, updatedDeck)
                    return true
                } catch {
                    errorMessage = error.localizedDescription
                    return false
                }
            }
            guard ok else { return false }
        } else {
            deck = updatedDeck
        }

        expandedChapters.insert(trimmed)
        errorMessage = nil
        return true
    }

    @discardableResult
    public func renameChapter(old: String, new: String) async -> Bool {
        let oldTrimmed = old.trimmingCharacters(in: .whitespacesAndNewlines)
        let newTrimmed = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !oldTrimmed.isEmpty,
              !newTrimmed.isEmpty,
              oldTrimmed != newTrimmed
        else { return false }

        var updatedChapters = deck.chapters
        if let idx = updatedChapters.firstIndex(of: oldTrimmed) {
            if updatedChapters.contains(newTrimmed) {
                updatedChapters.remove(at: idx)
            } else {
                updatedChapters[idx] = newTrimmed
            }
        } else if !updatedChapters.contains(newTrimmed) {
            updatedChapters.append(newTrimmed)
        }

        var updatedDeck = deck
        updatedDeck.chapters = updatedChapters

        let ok = await withUndoGroup(action: "rename_chapter") {
            if let client {
                do {
                    deck = try await client.updateDeck(id: deck.id, updatedDeck)
                } catch {
                    errorMessage = error.localizedDescription
                    return false
                }
            } else {
                deck = updatedDeck
            }

            for idx in cards.indices where cards[idx].topic.trimmingCharacters(in: .whitespacesAndNewlines) == oldTrimmed {
                var updatedCard = cards[idx]
                updatedCard.topic = newTrimmed
                if let client {
                    do {
                        cards[idx] = try await client.updateCard(id: updatedCard.id, updatedCard)
                    } catch {
                        errorMessage = error.localizedDescription
                        return false
                    }
                } else {
                    cards[idx] = updatedCard
                }
            }
            return true
        }
        guard ok else { return false }

        if expandedChapters.remove(oldTrimmed) != nil {
            expandedChapters.insert(newTrimmed)
        } else {
            expandedChapters.insert(newTrimmed)
        }
        errorMessage = nil
        return true
    }

    @discardableResult
    public func deleteChapter(_ chapter: String) async -> Bool {
        let trimmed = chapter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        var updatedDeck = deck
        updatedDeck.chapters.removeAll { $0 == trimmed }

        let ok = await withUndoGroup(action: "delete_chapter") {
            if let client {
                do {
                    deck = try await client.updateDeck(id: deck.id, updatedDeck)
                } catch {
                    errorMessage = error.localizedDescription
                    return false
                }
            } else {
                deck = updatedDeck
            }

            let matchingCards = cards.filter {
                $0.topic.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed
            }

            for card in matchingCards {
                if let client {
                    do {
                        try await client.deleteCard(id: card.id)
                    } catch {
                        errorMessage = error.localizedDescription
                        return false
                    }
                }
                cards.removeAll { $0.id == card.id }
                selectedCardIDs.remove(card.id)
                if selectedCardID == card.id {
                    selectedCardID = nil
                }
            }
            return true
        }
        guard ok else { return false }

        expandedChapters.remove(trimmed)
        errorMessage = nil
        return true
    }

    /// Reorders cards within a single chapter and persists the full deck card order.
    public func moveCards(inChapter chapterTitle: String, fromOffsets source: IndexSet, toOffset destination: Int) async {
        guard canReorderCards else { return }
        let trimmedTitle = chapterTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        var chapterCards: [Flashcard]
        if trimmedTitle.isEmpty {
            chapterCards = ungroupedCards
        } else if let group = chapterGroups.first(where: { $0.title == trimmedTitle }) {
            chapterCards = group.cards
        } else {
            return
        }
        guard !chapterCards.isEmpty else { return }
        chapterCards.move(fromOffsets: source, toOffset: destination)

        let reorderedChapterIDs = chapterCards.map(\.id)
        var chapterIterator = chapterCards.makeIterator()
        let chapterIDSet = Set(reorderedChapterIDs)

        var newAllCards: [Flashcard] = []
        newAllCards.reserveCapacity(cards.count)
        for card in cards {
            if chapterIDSet.contains(card.id), let next = chapterIterator.next() {
                newAllCards.append(next)
            } else {
                newAllCards.append(card)
            }
        }

        for idx in newAllCards.indices {
            newAllCards[idx].order = idx
        }

        let previousCards = cards
        cards = newAllCards

        guard let client else { return }
        do {
            try await client.reorderCards(deckId: deck.id, cardIds: newAllCards.map(\.id))
            errorMessage = nil
        } catch {
            cards = previousCards
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Drag & Drop Helpers

    public func dragCardIDs(startingFrom cardID: String) -> [String] {
        if isMultiSelectMode && selectedCardIDs.contains(cardID) {
            return cards.map(\.id).filter { selectedCardIDs.contains($0) }
        }
        return cards.contains(where: { $0.id == cardID }) ? [cardID] : []
    }

    public nonisolated static func encodeDragPayload(_ cardIDs: [String]) -> String {
        let unique = Array(NSOrderedSet(array: cardIDs).compactMap { $0 as? String })
            .filter { !$0.isEmpty }
        guard !unique.isEmpty else { return "" }
        if unique.count == 1 {
            return "card:\(unique[0])"
        }
        guard let data = try? JSONEncoder().encode(unique),
              let json = String(data: data, encoding: .utf8) else {
            return "card:\(unique[0])"
        }
        return "cards:\(json)"
    }

    public nonisolated static func decodeDragPayload(_ raw: String) -> [String] {
        if raw.hasPrefix("cards:") {
            let json = String(raw.dropFirst("cards:".count))
            guard let data = json.data(using: .utf8),
                  let ids = try? JSONDecoder().decode([String].self, from: data) else {
                return []
            }
            return Array(NSOrderedSet(array: ids).compactMap { $0 as? String })
                .filter { !$0.isEmpty }
        }
        if raw.hasPrefix("card:") {
            let id = String(raw.dropFirst("card:".count))
            return id.isEmpty ? [] : [id]
        }
        return []
    }

    public func isCardDropNoOp(cardIDs: [String], toChapter targetChapter: String, targetIndex: Int?) -> Bool {
        let idSet = Set(cardIDs)
        let draggedCards = cards.filter { idSet.contains($0.id) }
        guard !draggedCards.isEmpty else { return true }

        let normalizedTopic = targetChapter.trimmingCharacters(in: .whitespacesAndNewlines)
        let allInTargetChapter = draggedCards.allSatisfy {
            $0.topic.trimmingCharacters(in: .whitespacesAndNewlines) == normalizedTopic
        }
        if normalizedTopic.isEmpty {
            guard allInTargetChapter, targetIndex != nil else { return true }
        }

        guard let targetIndex else {
            return allInTargetChapter
        }
        guard allInTargetChapter else {
            return false
        }
        guard canReorderCards else {
            return true
        }

        let currentCards: [Flashcard]
        if normalizedTopic.isEmpty {
            currentCards = ungroupedCards
        } else if let group = chapterGroups.first(where: { $0.title == normalizedTopic }) {
            currentCards = group.cards
        } else {
            return false
        }

        let currentIDs = currentCards.map(\.id)
        let clampedDest = min(max(targetIndex, 0), currentIDs.count)
        let beforeCount = currentIDs.prefix(clampedDest).filter { idSet.contains($0) }.count
        let draggedInOrder = currentIDs.filter { idSet.contains($0) }
        var candidate = currentIDs.filter { !idSet.contains($0) }
        let insertOffset = min(max(0, clampedDest - beforeCount), candidate.count)
        candidate.insert(contentsOf: draggedInOrder, at: insertOffset)
        return candidate == currentIDs
    }

    @discardableResult
    public func handleCardDrop(cardIDs: [String], toChapter targetChapter: String, targetIndex: Int?) async -> Bool {
        let validSet = Set(cardIDs)
        let orderedIDs = cards.map(\.id).filter { validSet.contains($0) }
        guard !orderedIDs.isEmpty,
              !isCardDropNoOp(cardIDs: orderedIDs, toChapter: targetChapter, targetIndex: targetIndex)
        else { return false }

        let normalizedTopic = targetChapter.trimmingCharacters(in: .whitespacesAndNewlines)
        let orderedSet = Set(orderedIDs)
        let allInTargetChapter = cards
            .filter { orderedSet.contains($0.id) }
            .allSatisfy { $0.topic.trimmingCharacters(in: .whitespacesAndNewlines) == normalizedTopic }

        if allInTargetChapter, let targetIndex {
            guard canReorderCards else { return false }
            let currentCards: [Flashcard]
            if normalizedTopic.isEmpty {
                currentCards = ungroupedCards
            } else if let group = chapterGroups.first(where: { $0.title == normalizedTopic }) {
                currentCards = group.cards
            } else {
                return false
            }
            let sourceOffsets = IndexSet(currentCards.indices.filter { orderedSet.contains(currentCards[$0].id) })
            guard !sourceOffsets.isEmpty else { return false }

            let clampedDest = min(max(targetIndex, 0), currentCards.count)
            await moveCards(
                inChapter: normalizedTopic,
                fromOffsets: sourceOffsets,
                toOffset: clampedDest
            )
            guard errorMessage == nil else { return false }
            selectedCardIDs.subtract(orderedSet)
            if selectedCardIDs.isEmpty {
                isMultiSelectMode = false
            }
            return true
        } else {
            guard !normalizedTopic.isEmpty else { return false }
            let moved = await transferCards(
                cardIds: orderedIDs,
                targetDeckId: deck.id,
                targetTopic: normalizedTopic,
                targetIndex: targetIndex
            )
            return moved != nil
        }
    }
}

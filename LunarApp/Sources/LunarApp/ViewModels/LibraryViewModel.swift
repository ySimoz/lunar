import Foundation
import CoreGraphics
import Observation

/// Coordinates bounded drag-and-drop movement of a selected flashcard within chapters,
/// across chapters, and onto decks in the sidebar.
@Observable
@MainActor
public final class CardDragCoordinator {
    public var draggingCard: Flashcard?
    public var dragLocation: CGPoint = .zero
    public var workspaceBounds: CGRect = .zero

    public var sidebarDeckFrames: [String: CGRect] = [:]
    public var chapterFrames: [String: CGRect] = [:]
    public var cardFrames: [String: (chapter: String, index: Int, rect: CGRect)] = [:]

    public var hoveredDeckId: String?
    public var hoveredChapter: String?
    public var hoveredInsertIndex: Int?

    public init() {}

    public func updateDrag(card: Flashcard, rawLocation: CGPoint) {
        draggingCard = card
        dragLocation = clampedLocation(rawLocation)

        if let targetDeck = sidebarDeckFrames.first(where: { deckId, rect in
            deckId != card.deckId && rect.contains(dragLocation)
        })?.key {
            hoveredDeckId = targetDeck
            hoveredChapter = nil
            hoveredInsertIndex = nil
            return
        }
        hoveredDeckId = nil

        if let cardHit = cardFrames.values.first(where: { $0.rect.contains(dragLocation) }) {
            let insertBefore = dragLocation.y < cardHit.rect.midY
            hoveredChapter = cardHit.chapter
            hoveredInsertIndex = insertBefore ? cardHit.index : cardHit.index + 1
            return
        }

        if let chapterHit = chapterFrames.first(where: { _, rect in
            rect.contains(dragLocation)
        })?.key {
            hoveredChapter = chapterHit
            hoveredInsertIndex = nil
            return
        }

        hoveredChapter = nil
        hoveredInsertIndex = nil
    }

    public func resetDeckDetailFrames() {
        chapterFrames.removeAll()
        cardFrames.removeAll()
    }

    public func endDrag() {
        draggingCard = nil
        dragLocation = .zero
        hoveredDeckId = nil
        hoveredChapter = nil
        hoveredInsertIndex = nil
    }

    private func clampedLocation(_ point: CGPoint) -> CGPoint {
        guard workspaceBounds.width > 40, workspaceBounds.height > 40 else { return point }
        let safe = workspaceBounds.insetBy(dx: 16, dy: 16)
        return CGPoint(
            x: min(max(point.x, safe.minX), safe.maxX),
            y: min(max(point.y, safe.minY), safe.maxY)
        )
    }
}

/// Coordinates bounded drag-and-drop reordering of deck cards inside the `Library` grid.
@Observable
@MainActor
public final class DeckDragCoordinator {
    public var draggingDeck: Deck?
    public var dragLocation: CGPoint = .zero
    public var libraryBounds: CGRect = .zero
    public var deckFrames: [String: CGRect] = [:]
    public var orderedDeckIds: [String] = []
    private var lastSwappedTargetId: String?

    public init() {}

    public func updateDrag(deck: Deck, currentOrder: [String], rawLocation: CGPoint) {
        if draggingDeck == nil {
            draggingDeck = deck
            orderedDeckIds = currentOrder
            lastSwappedTargetId = nil
        }

        dragLocation = clampedLocation(rawLocation)

        if let lastId = lastSwappedTargetId,
           let lastRect = deckFrames[lastId],
           !lastRect.contains(dragLocation) {
            lastSwappedTargetId = nil
        }

        if let targetId = deckFrames.first(where: { id, rect in
            id != deck.id && rect.insetBy(dx: 8, dy: 8).contains(dragLocation)
        })?.key,
           targetId != lastSwappedTargetId,
           let fromIndex = orderedDeckIds.firstIndex(of: deck.id),
           let toIndex = orderedDeckIds.firstIndex(of: targetId) {
            var next = orderedDeckIds
            next.remove(at: fromIndex)
            next.insert(deck.id, at: toIndex)
            orderedDeckIds = next
            lastSwappedTargetId = targetId
        }
    }

    @discardableResult
    public func endDrag() -> [String]? {
        let finalOrder = draggingDeck != nil ? orderedDeckIds : nil
        draggingDeck = nil
        dragLocation = .zero
        lastSwappedTargetId = nil
        orderedDeckIds = []
        return finalOrder
    }

    public func resetFrames() {
        deckFrames.removeAll()
    }

    private func clampedLocation(_ point: CGPoint) -> CGPoint {
        guard libraryBounds.width > 40, libraryBounds.height > 40 else { return point }
        let safe = libraryBounds.insetBy(dx: 24, dy: 24)
        return CGPoint(
            x: min(max(point.x, safe.minX), safe.maxX),
            y: min(max(point.y, safe.minY), safe.maxY)
        )
    }
}

public struct SubjectSection: Identifiable, Hashable, Sendable {
    public let subject: String
    public var decks: [Deck]
    public var id: String { subject.lowercased() }

    public init(subject: String, decks: [Deck]) {
        self.subject = subject
        self.decks = decks
    }
}

/// Primary sidebar navigation destinations for Lunar.
public enum SidebarDestination: Hashable, Sendable {
    case today
    case library
    case deck(String)
    case analytics
    case focusTimer
    case plugins
    case plugin(String)
}

public enum DeckMetrics {
    public static func masteredCount(in cards: [Flashcard]) -> Int {
        cards.reduce(0) { $0 + ($1.masteryStage == .mastered ? 1 : 0) }
    }

    public static func masteryRatio(for cards: [Flashcard]) -> Double {
        guard !cards.isEmpty else { return 0 }
        return Double(masteredCount(in: cards)) / Double(cards.count)
    }

    public static func masteryPercent(for cards: [Flashcard]) -> Int {
        Int((masteryRatio(for: cards) * 100.0).rounded())
    }
}

@Observable
@MainActor
public final class LibraryViewModel {
    public var decks: [Deck] = []
    public var cardsByDeck: [String: [Flashcard]] = [:]
    public var preferences: UserPreferences = UserPreferences() {
        didSet { WorkspaceUndoController.shared.refreshMenuState() }
    }
    public var sessions: [StudySessionRecord] = []
    public var activeSession: ActiveSessionState?
    public var requestedImportExportTab: ImportExportTab?
    public var requestedImportExportDeckId: String?
    public var requestedDeckImportFormat: IOFormat?
    public var selection: SidebarDestination? = .today
    public var searchQuery: String = ""
    public var isLoading: Bool = false
    public var errorMessage: String?
    public private(set) var libraryRevision: Int = 0
    public private(set) var undoState: UndoState = UndoState() {
        didSet { WorkspaceUndoController.shared.refreshMenuState() }
    }
    public private(set) var isPerformingUndoRedo: Bool = false {
        didSet { WorkspaceUndoController.shared.refreshMenuState() }
    }
    public let dragCoordinator = CardDragCoordinator()
    public let deckDragCoordinator = DeckDragCoordinator()

    private var client: (any CoreClientProtocol)?
    private var deckOrderPersistRevision: Int = 0

    public init(client: (any CoreClientProtocol)? = nil) {
        self.client = client
    }

    public func configure(client: any CoreClientProtocol) {
        self.client = client
    }

    public var l10n: L10n {
        preferences.l10n
    }

    public var totalCards: Int {
        decks.reduce(0) { $0 + $1.cardCount }
    }

    public var totalDue: Int {
        decks.reduce(0) { $0 + $1.dueCount }
    }

    public var allLoadedCards: [Flashcard] {
        cardsByDeck.values.flatMap { $0 }
    }

    public var overallMasteryPercent: Int {
        DeckMetrics.masteryPercent(for: allLoadedCards)
    }

    public func cards(for deckId: String) -> [Flashcard] {
        cardsByDeck[deckId] ?? []
    }

    public func masteryRatio(for deckId: String) -> Double {
        DeckMetrics.masteryRatio(for: cards(for: deckId))
    }

    public func masteryPercent(for deckId: String) -> Int {
        DeckMetrics.masteryPercent(for: cards(for: deckId))
    }

    public func isPluginEnabled(_ pluginID: String) -> Bool {
        preferences.enabledPlugins.contains(pluginID)
    }

    public func setPlugin(_ pluginID: String, enabled: Bool) async {
        var next = preferences
        if enabled {
            if !next.enabledPlugins.contains(pluginID) {
                next.enabledPlugins.append(pluginID)
            }
        } else {
            next.enabledPlugins.removeAll { $0 == pluginID }
            if selection == .plugin(pluginID) {
                selection = .plugins
            }
        }
        await updatePreferences(next)
    }

    public func filteredDecks(onlyDue: Bool) -> [Deck] {
        let base = onlyDue ? decks.filter { $0.dueCount > 0 } : decks
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return base }

        let lowered = query.lowercased()
        return base.filter { deck in
            if deck.title.lowercased().contains(lowered)
                || deck.description.lowercased().contains(lowered)
                || deck.category.lowercased().contains(lowered)
                || l10n.subjectDisplay(deck.category).lowercased().contains(lowered)
            {
                return true
            }
            return cards(for: deck.id).contains { card in
                card.front.lowercased().contains(lowered)
                    || card.back.lowercased().contains(lowered)
                    || card.topic.lowercased().contains(lowered)
                    || card.tags.contains { $0.lowercased().contains(lowered) }
            }
        }
    }

    public func deck(for id: String) -> Deck? {
        decks.first { $0.id == id }
    }

    public static func subjectKey(for raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty
            || trimmed.caseInsensitiveCompare("General") == .orderedSame
            || trimmed.caseInsensitiveCompare("Generale") == .orderedSame
        {
            return "general"
        }
        return trimmed.lowercased()
    }

    public var existingSubjects: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for deck in decks {
            let trimmed = deck.category.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = Self.subjectKey(for: trimmed)
            let canonical = key == "general" ? "General" : trimmed
            if seen.insert(key).inserted {
                result.append(canonical)
            }
        }
        return result
    }

    public func canonicalSubject(for raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = Self.subjectKey(for: trimmed)
        if key == "general" {
            return "General"
        }
        if let existing = existingSubjects.first(where: { Self.subjectKey(for: $0) == key }) {
            return existing
        }
        return trimmed
    }

    public func subjectSections(from sourceDecks: [Deck]) -> [SubjectSection] {
        var grouped: [String: (subject: String, decks: [Deck])] = [:]
        var fallbackOrder: [String] = []

        for deck in sourceDecks {
            let trimmed = deck.category.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = Self.subjectKey(for: trimmed)
            let label = existingSubjects.first(where: { Self.subjectKey(for: $0) == key })
                ?? (key == "general" ? "General" : trimmed)
            if grouped[key] == nil {
                grouped[key] = (label, [deck])
                fallbackOrder.append(key)
            } else {
                grouped[key]?.decks.append(deck)
            }
        }

        var orderedKeys: [String] = []
        var seen = Set<String>()
        for subject in existingSubjects {
            let key = Self.subjectKey(for: subject)
            if grouped[key] != nil, seen.insert(key).inserted {
                orderedKeys.append(key)
            }
        }
        for key in fallbackOrder where seen.insert(key).inserted {
            orderedKeys.append(key)
        }

        return orderedKeys.compactMap { key in
            guard let entry = grouped[key] else { return nil }
            return SubjectSection(subject: entry.subject, decks: entry.decks)
        }
    }

    public func chapterNames(for deck: Deck) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for ch in deck.chapters {
            let trimmed = ch.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, seen.insert(trimmed).inserted {
                result.append(trimmed)
            }
        }
        for card in cards(for: deck.id) {
            let trimmed = card.topic.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, seen.insert(trimmed).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    // MARK: - Data Loading & Mutations

    public func loadAll() async {
        guard let client else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            async let decksTask = client.listDecks()
            async let cardsTask = client.listCards(deckId: nil)
            async let prefsTask = client.getPreferences()
            async let activeTask = client.getActiveSession()
            async let sessionsTask = client.listSessions()

            let (loadedDecks, loadedCards, loadedPrefs) = try await (decksTask, cardsTask, prefsTask)
            self.decks = loadedDecks
            self.cardsByDeck = Dictionary(grouping: loadedCards, by: \.deckId)
            self.preferences = loadedPrefs
            self.activeSession = try? await activeTask
            self.sessions = (try? await sessionsTask) ?? []
            self.libraryRevision += 1
            await refreshUndoState()
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    public func refreshUndoState() async {
        guard let client else { return }
        if let latest = try? await client.getUndoState() {
            undoState = latest
        }
        WorkspaceUndoController.shared.refreshMenuState()
    }

    private func withUndoGroup<T>(action: String, _ body: () async -> T) async -> T {
        if let client {
            try? await client.beginUndoGroup(action: action)
        }
        let result = await body()
        if let client, let latest = try? await client.endUndoGroup() {
            undoState = latest
        }
        return result
    }

    public func performUndo() async {
        await performHistoryStep(isRedo: false)
    }

    public func performRedo() async {
        await performHistoryStep(isRedo: true)
    }

    private func performHistoryStep(isRedo: Bool) async {
        guard let client, !isPerformingUndoRedo else { return }
        isPerformingUndoRedo = true
        defer { isPerformingUndoRedo = false }
        do {
            let result = isRedo ? try await client.redo() : try await client.undo()
            undoState = result.state
            await loadAll()
            if let restoredDeckId = result.restoredDeckId, deck(for: restoredDeckId) != nil {
                selection = .deck(restoredDeckId)
            } else if case .deck(let currentId) = selection, deck(for: currentId) == nil {
                selection = .library
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            await refreshUndoState()
        }
    }

    public func refreshActiveSession() async {
        guard let client else { return }
        self.activeSession = try? await client.getActiveSession()
    }

    public func resolveActiveSessionLaunch() -> (deck: Deck, cards: [Flashcard], state: ActiveSessionState)? {
        guard let state = activeSession else { return nil }
        let ids = !state.deckIds.isEmpty ? state.deckIds : (state.deckId.map { [$0] } ?? [])
        guard let firstId = ids.first else { return nil }

        let pooledCards = ids.flatMap { cards(for: $0) }
        guard !pooledCards.isEmpty else { return nil }

        if ids.count == 1, let singleDeck = deck(for: firstId) {
            return (singleDeck, pooledCards, state)
        }
        let syntheticDeck = Deck(
            id: firstId,
            title: l10n.isItalian ? "Ripasso di oggi" : "Due Today",
            cardCount: pooledCards.count
        )
        return (syntheticDeck, pooledCards, state)
    }

    public func discardActiveSession() async {
        guard let client else {
            activeSession = nil
            return
        }
        try? await client.clearActiveSession()
        activeSession = nil
    }

    public func refreshDecks() async {
        guard let client else { return }
        do {
            let loadedDecks = try await client.listDecks()
            self.decks = loadedDecks
            await refreshUndoState()
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    public func syncCards(_ cards: [Flashcard], for deckId: String) {
        cardsByDeck[deckId] = cards
    }

    @discardableResult
    public func createCard(_ card: Flashcard) async -> Flashcard? {
        guard let client else { return nil }
        do {
            let created = try await client.createCard(card)
            var existing = cardsByDeck[created.deckId] ?? []
            existing.append(created)
            existing.sort { $0.order < $1.order }
            cardsByDeck[created.deckId] = existing
            await refreshDecks()
            await refreshUndoState()
            errorMessage = nil
            return created
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    @discardableResult
    public func createDeck(
        title: String,
        description: String,
        category: String,
        chapters: [String]
    ) async -> Deck? {
        guard let client else { return nil }
        let resolvedCategory = canonicalSubject(for: category)
        let draft = Deck(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            category: resolvedCategory,
            color: "slate",
            chapters: chapters
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )
        return await withUndoGroup(action: "create_deck") {
            do {
                let created = try await client.createDeck(draft)
                decks.append(created)
                let grouped = subjectSections(from: decks).flatMap(\.decks)
                if grouped.map(\.id) != decks.map(\.id) {
                    decks = grouped
                    try? await client.reorderDecks(deckIds: decks.map(\.id))
                }
                cardsByDeck[created.id] = []
                errorMessage = nil
                return created
            } catch {
                errorMessage = error.localizedDescription
                return nil
            }
        }
    }

    @discardableResult
    public func updateDeck(_ deck: Deck) async -> Deck? {
        guard let client else { return nil }
        var normalized = deck
        normalized.category = canonicalSubject(for: deck.category)
        let oldKey = decks.first(where: { $0.id == normalized.id }).map { Self.subjectKey(for: $0.category) }

        return await withUndoGroup(action: "update_deck") {
            do {
                let updated = try await client.updateDeck(id: normalized.id, normalized)
                let newKey = Self.subjectKey(for: updated.category)
                if let oldKey, oldKey != newKey {
                    decks.removeAll { $0.id == updated.id }
                    if let lastIdx = decks.lastIndex(where: { Self.subjectKey(for: $0.category) == newKey }) {
                        decks.insert(updated, at: lastIdx + 1)
                    } else {
                        decks.append(updated)
                    }
                    try? await client.reorderDecks(deckIds: decks.map(\.id))
                } else if let idx = decks.firstIndex(where: { $0.id == updated.id }) {
                    decks[idx] = updated
                }
                errorMessage = nil
                return updated
            } catch {
                errorMessage = error.localizedDescription
                return nil
            }
        }
    }

    @discardableResult
    public func renameDeck(id: String, title: String) async -> Deck? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var existing = deck(for: id) else { return nil }
        existing.title = trimmed
        return await withUndoGroup(action: "rename_deck") {
            await updateDeck(existing)
        }
    }

    @discardableResult
    public func applyLocalDeckOrder(_ orderedIds: [String]) -> [Deck] {
        let deckMap = Dictionary(uniqueKeysWithValues: decks.map { ($0.id, $0) })
        var reordered: [Deck] = []
        var seen = Set<String>()
        for id in orderedIds where seen.insert(id).inserted {
            if let deck = deckMap[id] {
                reordered.append(deck)
            }
        }
        for deck in decks where seen.insert(deck.id).inserted {
            reordered.append(deck)
        }
        let previous = decks
        decks = reordered
        return previous
    }

    public func persistDeckOrder(orderedIds: [String], rollbackDecks: [Deck]) async {
        guard let client else { return }
        guard orderedIds != rollbackDecks.map(\.id) else { return }
        deckOrderPersistRevision += 1
        let rev = deckOrderPersistRevision
        do {
            try await client.reorderDecks(deckIds: orderedIds)
            await refreshUndoState()
            errorMessage = nil
        } catch {
            if deckOrderPersistRevision == rev {
                decks = rollbackDecks
            }
            errorMessage = error.localizedDescription
        }
    }

    public func reorderDecks(orderedIds: [String]) async {
        let previous = applyLocalDeckOrder(orderedIds)
        await persistDeckOrder(orderedIds: decks.map(\.id), rollbackDecks: previous)
    }

    @discardableResult
    public func applyLocalSectionMove(fromKey: String, toKey: String) -> [Deck]? {
        var sections = subjectSections(from: decks)
        let normalizedFrom = Self.subjectKey(for: fromKey)
        let normalizedTo = Self.subjectKey(for: toKey)
        guard let sourceIdx = sections.firstIndex(where: { $0.id == normalizedFrom }),
              let targetIdx = sections.firstIndex(where: { $0.id == normalizedTo }),
              sourceIdx != targetIdx else { return nil }
        let moved = sections.remove(at: sourceIdx)
        sections.insert(moved, at: targetIdx)
        let previous = decks
        decks = sections.flatMap(\.decks)
        return previous
    }

    public func moveSubjectSection(fromKey: String, toKey: String) async {
        guard let previous = applyLocalSectionMove(fromKey: fromKey, toKey: toKey) else { return }
        await persistDeckOrder(orderedIds: decks.map(\.id), rollbackDecks: previous)
    }

    public func moveSubjectSection(subjectKey: String, offset: Int) async {
        let sections = subjectSections(from: decks)
        let normalizedKey = Self.subjectKey(for: subjectKey)
        guard let idx = sections.firstIndex(where: { $0.id == normalizedKey }) else { return }
        let targetIdx = idx + offset
        guard sections.indices.contains(targetIdx) else { return }
        await moveSubjectSection(fromKey: normalizedKey, toKey: sections[targetIdx].id)
    }

    @discardableResult
    public func applyLocalDeckMoveWithinSubject(deckId: String, toTargetDeckId: String) -> [Deck]? {
        var sections = subjectSections(from: decks)
        guard let sectionIdx = sections.firstIndex(where: { section in
            section.decks.contains(where: { $0.id == deckId })
                && section.decks.contains(where: { $0.id == toTargetDeckId })
        }),
        let fromIdx = sections[sectionIdx].decks.firstIndex(where: { $0.id == deckId }),
        let toIdx = sections[sectionIdx].decks.firstIndex(where: { $0.id == toTargetDeckId }),
        fromIdx != toIdx else { return nil }

        let moved = sections[sectionIdx].decks.remove(at: fromIdx)
        sections[sectionIdx].decks.insert(moved, at: toIdx)
        let previous = decks
        decks = sections.flatMap(\.decks)
        return previous
    }

    public struct CrossSubjectDeckMove: Sendable {
        public let previous: [Deck]
        public let updatedDeck: Deck
        public let categoryChanged: Bool
    }

    @discardableResult
    public func applyLocalCrossSubjectDeckMove(
        deckId: String,
        toSubject targetSubject: String,
        targetDeckId: String? = nil
    ) -> CrossSubjectDeckMove? {
        guard let existing = deck(for: deckId) else { return nil }
        let canonical = canonicalSubject(for: targetSubject)
        let targetKey = Self.subjectKey(for: canonical)
        let categoryChanged = Self.subjectKey(for: existing.category) != targetKey

        var updated = existing
        updated.category = canonical

        var sections = subjectSections(from: decks)
        for idx in sections.indices {
            sections[idx].decks.removeAll { $0.id == deckId }
        }
        sections.removeAll { $0.decks.isEmpty }

        if let targetSectionIdx = sections.firstIndex(where: { $0.id == targetKey }) {
            if let targetDeckId,
               let insertIdx = sections[targetSectionIdx].decks.firstIndex(where: { $0.id == targetDeckId }) {
                sections[targetSectionIdx].decks.insert(updated, at: insertIdx)
            } else {
                sections[targetSectionIdx].decks.append(updated)
            }
        } else {
            sections.append(SubjectSection(subject: canonical, decks: [updated]))
        }

        let previous = decks
        decks = sections.flatMap(\.decks)
        return CrossSubjectDeckMove(previous: previous, updatedDeck: updated, categoryChanged: categoryChanged)
    }

    public func persistCrossSubjectDeckMove(_ move: CrossSubjectDeckMove) async {
        guard let client else { return }
        deckOrderPersistRevision += 1
        let rev = deckOrderPersistRevision
        let expectedOrder = decks.map(\.id)
        await withUndoGroup(action: "move_deck") {
            do {
                if move.categoryChanged {
                    let saved = try await client.updateDeck(id: move.updatedDeck.id, move.updatedDeck)
                    if deckOrderPersistRevision == rev,
                       let idx = decks.firstIndex(where: { $0.id == saved.id }) {
                        decks[idx] = saved
                    }
                }
                try await client.reorderDecks(deckIds: expectedOrder)
                errorMessage = nil
            } catch {
                if deckOrderPersistRevision == rev {
                    decks = move.previous
                }
                errorMessage = error.localizedDescription
            }
        }
    }

    public func moveDeck(deckId: String, toSubject targetSubject: String, targetDeckId: String? = nil) async {
        guard let applied = applyLocalCrossSubjectDeckMove(
            deckId: deckId,
            toSubject: targetSubject,
            targetDeckId: targetDeckId
        ) else { return }
        await persistCrossSubjectDeckMove(applied)
    }

    public func moveDeck(id: String, offset: Int) async {
        guard let currentIndex = decks.firstIndex(where: { $0.id == id }) else { return }
        let targetIndex = currentIndex + offset
        guard decks.indices.contains(targetIndex) else { return }
        var ids = decks.map(\.id)
        let movedId = ids.remove(at: currentIndex)
        ids.insert(movedId, at: targetIndex)
        await reorderDecks(orderedIds: ids)
    }

    public func deleteDeck(id: String) async {
        guard let client else { return }
        do {
            try await client.deleteDeck(id: id)
            decks.removeAll { $0.id == id }
            cardsByDeck.removeValue(forKey: id)
            if selection == .deck(id) {
                selection = .today
            }
            await refreshUndoState()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func buildTodayDueStudyRequest(now: Date = Date()) -> StudyLaunchRequest? {
        var dueCards: [Flashcard] = []
        var dueDecks: [Deck] = []
        for deck in decks {
            let deckDue = cards(for: deck.id).filter { $0.isDue(relativeTo: now) }
            if !deckDue.isEmpty {
                dueDecks.append(deck)
                dueCards.append(contentsOf: deckDue)
            }
        }
        guard !dueCards.isEmpty, let firstDeck = dueDecks.first else { return nil }
        if dueDecks.count == 1 {
            return StudyLaunchRequest(deck: firstDeck, cards: dueCards, mode: .standard)
        }
        let syntheticDeck = Deck(
            id: firstDeck.id,
            title: l10n.isItalian ? "Ripasso di oggi" : "Due Today",
            cardCount: dueCards.count,
            dueCount: dueCards.count
        )
        return StudyLaunchRequest(
            deck: syntheticDeck,
            cards: dueCards,
            mode: .standard,
            deckIds: dueDecks.map(\.id),
            deckTitles: dueDecks.map(\.title)
        )
    }

    public func transferCard(cardId: String, toDeckId: String) async {
        guard let client else { return }
        if let card = allLoadedCards.first(where: { $0.id == cardId }), card.deckId == toDeckId {
            return
        }
        do {
            _ = try await client.transferCards(
                cardIds: [cardId],
                targetDeckId: toDeckId,
                targetTopic: nil,
                targetIndex: nil
            )
            await loadAll()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func updatePreferences(_ updated: UserPreferences) async {
        preferences = updated
        guard let client else { return }
        do {
            self.preferences = try await client.updatePreferences(updated)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func exportBackup() async throws -> Data {
        guard let client else {
            throw CoreClientError.storeClosed
        }
        return try await client.backupDatabase()
    }

    @discardableResult
    public func restoreBackup(_ data: Data) async throws -> RestoreResult {
        guard let client else {
            throw CoreClientError.storeClosed
        }
        let result = try await client.restoreDatabase(data)
        await loadAll()
        if case .deck(let selectedId) = selection, deck(for: selectedId) == nil {
            selection = .today
        }
        return result
    }
}

import Foundation

/// Errors returned by the embedded Rust `lunar-core` backend.
public enum CoreClientError: LocalizedError, Sendable, Equatable {
    case storeClosed
    case invalidPayload
    case backendError(String)
    case decodingError(String)

    public var errorDescription: String? {
        switch self {
        case .storeClosed:
            return "Lunar database is closed."
        case .invalidPayload:
            return "Invalid request payload."
        case .backendError(let message):
            return message.isEmpty ? "Database operation failed." : message
        case .decodingError(let details):
            return "Failed to decode response: \(details)"
        }
    }
}

/// Core persistence and spaced-repetition API implemented by `RustCoreClient`.
public protocol CoreClientProtocol: Sendable {
    func health() async throws -> Bool
    func listDecks() async throws -> [Deck]
    func createDeck(_ deck: Deck) async throws -> Deck
    func updateDeck(id: String, _ deck: Deck) async throws -> Deck
    func deleteDeck(id: String) async throws
    func reorderDecks(deckIds: [String]) async throws
    func listDeckCards(deckId: String) async throws -> [Flashcard]
    func listCards(deckId: String?) async throws -> [Flashcard]
    func createCard(_ card: Flashcard) async throws -> Flashcard
    func updateCard(id: String, _ card: Flashcard) async throws -> Flashcard
    func deleteCard(id: String) async throws
    func reorderCards(deckId: String, cardIds: [String]) async throws
    func reviewCard(id: String, rating: Int, durationMs: Int64?) async throws -> Flashcard
    func undoReview(cardID: String) async throws -> Flashcard
    func predictCard(id: String) async throws -> [String: IntervalPrediction]
    func listSessions() async throws -> [StudySessionRecord]
    func createSession(_ session: StudySessionRecord) async throws -> StudySessionRecord
    func getActiveSession() async throws -> ActiveSessionState?
    func saveActiveSession(_ state: ActiveSessionState) async throws -> ActiveSessionState
    func clearActiveSession() async throws
    func getPreferences() async throws -> UserPreferences
    func updatePreferences(_ preferences: UserPreferences) async throws -> UserPreferences
    func exportDeck(deckId: String, format: IOFormat) async throws -> ExportResult
    func previewImport(_ request: ImportRequest) async throws -> ImportPreview
    func previewAPKG(_ data: Data) async throws -> ImportPreview
    func importCards(_ request: ImportRequest) async throws -> ImportResult
    func importAPKG(
        _ data: Data,
        deckId: String?,
        deckName: String?,
        skipDuplicates: Bool
    ) async throws -> ImportResult
    func importAPKG(
        _ data: Data,
        deckId: String?,
        deckName: String?,
        category: String?,
        skipDuplicates: Bool
    ) async throws -> ImportResult
    func backupDatabase() async throws -> Data
    func restoreDatabase(_ data: Data) async throws -> RestoreResult
    func getStats(days: Int) async throws -> StatsSummary
    @discardableResult
    func transferCards(
        cardIds: [String],
        targetDeckId: String,
        targetTopic: String?,
        targetIndex: Int?
    ) async throws -> Int
    func listConceptMaps() async throws -> [ConceptMap]
    func saveConceptMap(_ map: ConceptMap) async throws -> ConceptMap
    func deleteConceptMap(id: String) async throws
    func beginUndoGroup(action: String) async throws
    func endUndoGroup() async throws -> UndoState
    func getUndoState() async throws -> UndoState
    func undo() async throws -> UndoResult
    func redo() async throws -> UndoResult
}

public extension CoreClientProtocol {
    func previewImport(_ request: ImportRequest) async throws -> ImportPreview {
        throw CoreClientError.backendError("Preview unsupported")
    }

    func previewAPKG(_ data: Data) async throws -> ImportPreview {
        throw CoreClientError.backendError("APKG preview unsupported")
    }

    func importAPKG(
        _ data: Data,
        deckId: String?,
        deckName: String?,
        category: String?,
        skipDuplicates: Bool
    ) async throws -> ImportResult {
        try await importAPKG(data, deckId: deckId, deckName: deckName, skipDuplicates: skipDuplicates)
    }

    func undoReview(cardID: String) async throws -> Flashcard {
        throw CoreClientError.backendError("Undo unsupported")
    }

    func listConceptMaps() async throws -> [ConceptMap] {
        []
    }

    func saveConceptMap(_ map: ConceptMap) async throws -> ConceptMap {
        map
    }

    func deleteConceptMap(id: String) async throws {}

    func beginUndoGroup(action: String) async throws {}

    func endUndoGroup() async throws -> UndoState {
        UndoState()
    }

    func getUndoState() async throws -> UndoState {
        UndoState()
    }

    func undo() async throws -> UndoResult {
        throw CoreClientError.backendError("Undo unsupported")
    }

    func redo() async throws -> UndoResult {
        throw CoreClientError.backendError("Redo unsupported")
    }

    func withUndoGroup<T: Sendable>(action: String, _ body: @Sendable () async throws -> T) async throws -> T {
        try await beginUndoGroup(action: action)
        do {
            let value = try await body()
            _ = try await endUndoGroup()
            return value
        } catch {
            _ = try? await endUndoGroup()
            throw error
        }
    }
}

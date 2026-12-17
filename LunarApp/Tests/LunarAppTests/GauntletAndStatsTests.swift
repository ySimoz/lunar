import Foundation
import Testing
@testable import LunarApp

private actor GauntletStatsMockClient: CoreClientProtocol {
    var reviewCallCount = 0
    var predictCallCount = 0
    var createdSessions: [StudySessionRecord] = []
    var clearedActiveCount = 0
    var stubSummary: StatsSummary
    var requestedDays: [Int] = []

    init(stubSummary: StatsSummary = StatsSummary()) {
        self.stubSummary = stubSummary
    }

    func health() async throws -> Bool { true }
    func listDecks() async throws -> [Deck] { [] }
    func createDeck(_ deck: Deck) async throws -> Deck { deck }
    func updateDeck(id: String, _ deck: Deck) async throws -> Deck { deck }
    func deleteDeck(id: String) async throws {}
    func reorderDecks(deckIds: [String]) async throws {}
    func listDeckCards(deckId: String) async throws -> [Flashcard] { [] }
    func listCards(deckId: String?) async throws -> [Flashcard] { [] }
    func createCard(_ card: Flashcard) async throws -> Flashcard { card }
    func updateCard(id: String, _ card: Flashcard) async throws -> Flashcard { card }
    func deleteCard(id: String) async throws {}
    func reorderCards(deckId: String, cardIds: [String]) async throws {}

    func reviewCard(id: String, rating: Int, durationMs: Int64?) async throws -> Flashcard {
        reviewCallCount += 1
        return Flashcard(id: id, deckId: "d1", front: "F", back: "B")
    }

    func predictCard(id: String) async throws -> [String: IntervalPrediction] {
        predictCallCount += 1
        return [:]
    }

    func listSessions() async throws -> [StudySessionRecord] { createdSessions }

    func createSession(_ session: StudySessionRecord) async throws -> StudySessionRecord {
        createdSessions.append(session)
        return session
    }

    func getActiveSession() async throws -> ActiveSessionState? { nil }
    func saveActiveSession(_ state: ActiveSessionState) async throws -> ActiveSessionState { state }

    func clearActiveSession() async throws {
        clearedActiveCount += 1
    }

    func getPreferences() async throws -> UserPreferences { UserPreferences() }
    func updatePreferences(_ preferences: UserPreferences) async throws -> UserPreferences { preferences }

    func exportDeck(deckId: String, format: IOFormat) async throws -> ExportResult {
        ExportResult(filename: "d.json", content: "{}", mimeType: "application/json")
    }

    func importCards(_ request: ImportRequest) async throws -> ImportResult {
        ImportResult(deck: Deck(title: "D"), importedCount: 0, cards: [])
    }

    func importAPKG(
        _ data: Data,
        deckId: String?,
        deckName: String?,
        skipDuplicates: Bool
    ) async throws -> ImportResult {
        ImportResult(deck: Deck(title: deckName ?? "D"), importedCount: 0, cards: [])
    }

    func backupDatabase() async throws -> Data { Data() }
    func restoreDatabase(_ data: Data) async throws -> RestoreResult { RestoreResult(decks: 0, cards: 0) }

    func getStats(days: Int) async throws -> StatsSummary {
        requestedDays.append(days)
        return stubSummary
    }

    @discardableResult
    func transferCards(cardIds: [String], targetDeckId: String, targetTopic: String?, targetIndex: Int?) async throws -> Int {
        cardIds.count
    }

    func listConceptMaps() async throws -> [ConceptMap] { [] }
    func saveConceptMap(_ map: ConceptMap) async throws -> ConceptMap { map }
    func deleteConceptMap(id: String) async throws {}
}

@Suite("Analytics Stats")
@MainActor
struct GauntletAndStatsTests {
    @Test("StatsSummary decodes exact Go internal/stats JSON payload")
    func statsSummaryDecodesGoJSON() throws {
        let goJSON = """
        {
          "totalCards": 16,
          "dueCards": 5,
          "totalReviews": 42,
          "totalCorrect": 36,
          "retentionRate": 86,
          "totalStudySeconds": 940,
          "currentStreakDays": 4,
          "longestStreakDays": 9,
          "masteryPipeline": {
            "newCount": 3,
            "learningCount": 4,
            "reviewCount": 5,
            "masteredCount": 4,
            "masteredPercent": 25
          },
          "deckBreakdown": [
            {
              "deckId": "deck-ra",
              "title": "Real Analysis",
              "totalCards": 6,
              "dueCards": 2,
              "masteredCards": 2,
              "masteredPercent": 33,
              "averageEase": 2.48
            }
          ],
          "dailyActivity": [
            {
              "date": "2026-11-17",
              "reviews": 8,
              "correct": 7,
              "studySeconds": 240
            }
          ]
        }
        """.data(using: .utf8)!

        let summary = try JSONDecoder().decode(StatsSummary.self, from: goJSON)
        #expect(summary.totalCards == 16)
        #expect(summary.dueCards == 5)
        #expect(summary.retentionRate == 86)
        #expect(summary.currentStreakDays == 4)
        #expect(summary.longestStreakDays == 9)
        #expect(summary.masteryPipeline.masteredCount == 4)
        #expect(summary.masteryPipeline.masteredPercent == 25)
        #expect(summary.deckBreakdown.first?.deckId == "deck-ra")
        #expect(summary.deckBreakdown.first?.averageEase == 2.48)
        #expect(summary.dailyActivity.first?.date == "2026-11-17")
        #expect(summary.dailyActivity.first?.parsedDate != nil)
    }

    @Test("StatsViewModel loads stats and filters Card Inspector (All / Due / Low Ease)")
    func statsViewModelFilteringAndLoading() async {
        let expected = StatsSummary(totalCards: 3, dueCards: 1, retentionRate: 90, currentStreakDays: 2)
        let mock = GauntletStatsMockClient(stubSummary: expected)
        let vm = StatsViewModel(client: mock)
        vm.daysWindow = 14
        await vm.load()

        #expect(vm.summary == expected)
        #expect(await mock.requestedDays == [14])

        let cards = [
            Flashcard(
                id: "c-due",
                deckId: "d1",
                topic: "Limits",
                front: "Limit problem",
                back: "B1",
                easeFactor: 2.5,
                nextReviewDate: "2020-01-01T00:00:00Z",
                totalReviews: 0
            ),
            Flashcard(
                id: "c-low-ease",
                deckId: "d1",
                topic: "Topology",
                front: "Compactness",
                back: "B2",
                easeFactor: 1.5,
                nextReviewDate: "2099-01-01T00:00:00Z",
                totalReviews: 4
            ),
            Flashcard(
                id: "c-healthy",
                deckId: "d1",
                topic: "Algebra",
                front: "Group axiom",
                back: "B3",
                easeFactor: 2.7,
                nextReviewDate: "2099-01-01T00:00:00Z",
                totalReviews: 3
            )
        ]

        #expect(StatsViewModel.filterCards(cards, filter: .all, query: "").count == 3)
        #expect(StatsViewModel.filterCards(cards, filter: .due, query: "").map(\.id) == ["c-due"])
        #expect(StatsViewModel.filterCards(cards, filter: .lowEase, query: "").map(\.id) == ["c-low-ease"])
        #expect(StatsViewModel.filterCards(cards, filter: .all, query: "Compactness").map(\.id) == ["c-low-ease"])
    }
}

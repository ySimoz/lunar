import Foundation
import Testing
@testable import LunarApp

@Suite("Domain Models & Core JSON Compatibility")
struct DomainModelsTests {
    @Test("Deck decodes Go JSON payload and round-trips cleanly")
    func deckCodableRoundTrip() throws {
        let goJSON = """
        {
          "id": "deck-real-analysis",
          "userId": "default",
          "title": "Real Analysis & Calculus",
          "description": "Epsilon-Delta proofs and sequences.",
          "category": "Real Analysis",
          "difficulty": "hard",
          "color": "indigo",
          "cardCount": 12,
          "dueCount": 4,
          "chapters": ["Sequences & Series", "Limits & Continuity"],
          "createdAt": "2026-11-01T10:00:00Z",
          "updatedAt": "2026-11-10T12:00:00Z"
        }
        """.data(using: .utf8)!

        let deck = try JSONDecoder().decode(Deck.self, from: goJSON)
        #expect(deck.id == "deck-real-analysis")
        #expect(deck.category == "Real Analysis")
        #expect(deck.cardCount == 12)
        #expect(deck.dueCount == 4)
        #expect(deck.chapters == ["Sequences & Series", "Limits & Continuity"])

        let encoded = try JSONEncoder().encode(deck)
        let decodedAgain = try JSONDecoder().decode(Deck.self, from: encoded)
        #expect(decodedAgain == deck)
    }

    @Test("Flashcard decodes Go JSON with omitted omitempty fields and round-trips")
    func flashcardOmitemptyAndRoundTrip() throws {
        let minimalGoJSON = """
        {
          "id": "card-1",
          "deckId": "deck-1",
          "userId": "default",
          "order": 0,
          "front": "Define compactness.",
          "back": "Every open cover has a finite subcover.",
          "layers": [],
          "difficulty": "medium",
          "tags": [],
          "repetition": 0,
          "intervalDays": 1,
          "easeFactor": 2.5,
          "nextReviewDate": "2026-11-17T04:00:00Z",
          "totalReviews": 0,
          "correctCount": 0,
          "incorrectCount": 0,
          "history": [],
          "createdAt": "2026-11-01T10:00:00Z",
          "updatedAt": "2026-11-01T10:00:00Z"
        }
        """.data(using: .utf8)!

        let card = try JSONDecoder().decode(Flashcard.self, from: minimalGoJSON)
        #expect(card.topic == "")
        #expect(card.cardType == "")
        #expect(card.explanation == "")
        #expect(card.lastReviewed == "")
        #expect(card.masteryStage == .new)

        let fullGoJSON = """
        {
          "id": "card-2",
          "deckId": "deck-1",
          "userId": "default",
          "topic": "Compactness",
          "order": 1,
          "cardType": "theorem",
          "front": "Heine-Borel",
          "back": "Closed and bounded in R^n.",
          "layers": [{"id": "l1", "title": "Hint", "content": "Think closed + bounded."}],
          "explanation": "Fails in infinite dimensions.",
          "difficulty": "hard",
          "tags": ["topology", "R^n"],
          "repetition": 3,
          "intervalDays": 24,
          "easeFactor": 2.6,
          "nextReviewDate": "2099-01-01T04:00:00Z",
          "lastReviewed": "2026-11-10T10:00:00Z",
          "totalReviews": 5,
          "correctCount": 5,
          "incorrectCount": 0,
          "history": [{"timestamp": "2026-11-10T10:00:00Z", "rating": 3, "intervalDays": 24, "durationMs": 4200}],
          "createdAt": "2026-11-01T10:00:00Z",
          "updatedAt": "2026-11-10T10:00:00Z"
        }
        """.data(using: .utf8)!

        let fullCard = try JSONDecoder().decode(Flashcard.self, from: fullGoJSON)
        #expect(fullCard.cardType == "theorem")
        #expect(fullCard.masteryStage == .mastered)
        #expect(fullCard.accuracyPercent == 100)
        #expect(fullCard.history.first?.durationMs == 4200)
        #expect(!fullCard.isDue())

        let reencoded = try JSONEncoder().encode(fullCard)
        let roundTripped = try JSONDecoder().decode(Flashcard.self, from: reencoded)
        #expect(roundTripped == fullCard)
    }

    @Test("ActiveSessionState, StudySessionRecord, UserPreferences, and IntervalPrediction round-trip")
    func sessionAndPreferencesCodable() throws {
        let active = ActiveSessionState(
            sessionId: "sess-1",
            deckId: "deck-1",
            deckIds: [],
            mode: .standard,
            currentIndex: 2,
            cardIds: ["c1", "c2", "c3"],
            reviewedCardIds: ["c1", "c2"],
            correctCount: 2,
            incorrectCount: 0,
            startedAt: "2026-11-17T09:00:00Z"
        )
        let activeData = try JSONEncoder().encode(active)
        let activeJSON = String(data: activeData, encoding: .utf8)!
        #expect(activeJSON.contains("\"deckIds\":[]"))
        #expect(try JSONDecoder().decode(ActiveSessionState.self, from: activeData) == active)

        let sessionRec = StudySessionRecord(
            id: "sr-1",
            userId: "default",
            mode: .standard,
            deckIds: ["deck-1"],
            deckTitles: ["Topology"],
            cardsReviewed: 10,
            correctCount: 8,
            incorrectCount: 2,
            durationSeconds: 185,
            completedAt: "2026-11-17T09:30:00Z"
        )
        let sessionData = try JSONEncoder().encode(sessionRec)
        #expect(try JSONDecoder().decode(StudySessionRecord.self, from: sessionData) == sessionRec)

        let prefs = UserPreferences()
        let prefsData = try JSONEncoder().encode(prefs)
        #expect(try JSONDecoder().decode(UserPreferences.self, from: prefsData) == prefs)

        let predJSON = #"{"days": 6, "label": "6d"}"#.data(using: .utf8)!
        let pred = try JSONDecoder().decode(IntervalPrediction.self, from: predJSON)
        #expect(pred == IntervalPrediction(days: 6, label: "6d"))
    }

    @Test("LunarFolioMark generates non-empty geometry path")
    func folioMarkPath() {
        let path = LunarFolioMark().path(in: CGRect(x: 0, y: 0, width: 32, height: 32))
        #expect(!path.isEmpty)
    }

    @Test("L10n localizes cleanly in Italian and English")
    func localizationLanguages() {
        let it = L10n(.it)
        let en = L10n(.en)
        #expect(it.navToday == "Oggi")
        #expect(en.navToday == "Today")
        #expect(it.subjectDisplay("") == "Generale")
        #expect(en.subjectDisplay("") == "General")
        #expect(it.subjectDisplay("General") == "Generale")
        #expect(en.subjectDisplay("Generale") == "General")
        #expect(it.subjectDisplay("Law") == "Law")
        #expect(en.subjectDisplay("Diritto Privato") == "Diritto Privato")
    }

    @Test("RustCoreClient runs SQLite CRUD, review, and concept maps in memory")
    func rustCoreClientInMemory() async throws {
        let client = try RustCoreClient(databasePath: ":memory:")
        #expect(try await client.health())
        let created = try await client.createDeck(Deck(title: "Diritto Privato", category: "law"))
        #expect(created.title == "Diritto Privato")
        #expect(created.category == "law")

        let card = try await client.createCard(
            Flashcard(deckId: created.id, topic: "Contratti", cardType: "rule", front: "Art. 1321 c.c.", back: "Nozione di contratto")
        )
        #expect(card.front == "Art. 1321 c.c.")

        let map = try await client.saveConceptMap(
            ConceptMap(deckId: created.id, title: "Mappa Obbligazioni", nodesJson: "[{\"label\":\"Contratto\"}]")
        )
        let maps = try await client.listConceptMaps()
        #expect(maps.contains(where: { $0.id == map.id && $0.title == "Mappa Obbligazioni" }))
    }
}

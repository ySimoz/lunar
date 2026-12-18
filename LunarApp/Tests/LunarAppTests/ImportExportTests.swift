import Foundation
import Testing
import UniformTypeIdentifiers
@testable import LunarApp

private actor MockIOClient: CoreClientProtocol {
    var exportedRequests: [(deckId: String, format: IOFormat)] = []
    var previewRequests: [ImportRequest] = []
    var previewAPKGPayloads: [Data] = []
    var importedRequests: [ImportRequest] = []
    var apkgRequests: [(data: Data, deckId: String?, deckName: String?, category: String?, skipDuplicates: Bool)] = []
    var restoredPayloads: [Data] = []
    var stubExport: ExportResult
    var stubImport: ImportResult
    var stubPreview: ImportPreview = ImportPreview(cardCount: 1)
    var stubPreviewError: Error?
    var stubBackupData: Data = Data("SQLite format 3\0mock".utf8)
    var stubRestoreResult: RestoreResult = RestoreResult(decks: 1, cards: 2)
    var stubDecksAfterRestore: [Deck]?

    init(stubExport: ExportResult, stubImport: ImportResult) {
        self.stubExport = stubExport
        self.stubImport = stubImport
    }

    func health() async throws -> Bool { true }
    func listDecks() async throws -> [Deck] { stubDecksAfterRestore ?? [stubImport.deck] }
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
        Flashcard(deckId: "d1", front: "F", back: "B")
    }
    func predictCard(id: String) async throws -> [String: IntervalPrediction] { [:] }
    func listSessions() async throws -> [StudySessionRecord] { [] }
    func createSession(_ session: StudySessionRecord) async throws -> StudySessionRecord { session }
    func getActiveSession() async throws -> ActiveSessionState? { nil }
    func saveActiveSession(_ state: ActiveSessionState) async throws -> ActiveSessionState { state }
    func clearActiveSession() async throws {}
    func getPreferences() async throws -> UserPreferences { UserPreferences() }
    func updatePreferences(_ preferences: UserPreferences) async throws -> UserPreferences { preferences }

    func exportDeck(deckId: String, format: IOFormat) async throws -> ExportResult {
        exportedRequests.append((deckId: deckId, format: format))
        return stubExport
    }

    func previewImport(_ request: ImportRequest) async throws -> ImportPreview {
        previewRequests.append(request)
        if let stubPreviewError {
            throw stubPreviewError
        }
        return stubPreview
    }

    func previewAPKG(_ data: Data) async throws -> ImportPreview {
        previewAPKGPayloads.append(data)
        if let stubPreviewError {
            throw stubPreviewError
        }
        return stubPreview
    }

    func setPreview(_ preview: ImportPreview, error: Error? = nil) {
        stubPreview = preview
        stubPreviewError = error
    }

    func importCards(_ request: ImportRequest) async throws -> ImportResult {
        importedRequests.append(request)
        return stubImport
    }

    func importAPKG(
        _ data: Data,
        deckId: String?,
        deckName: String?,
        skipDuplicates: Bool
    ) async throws -> ImportResult {
        try await importAPKG(
            data,
            deckId: deckId,
            deckName: deckName,
            category: nil,
            skipDuplicates: skipDuplicates
        )
    }

    func importAPKG(
        _ data: Data,
        deckId: String?,
        deckName: String?,
        category: String?,
        skipDuplicates: Bool
    ) async throws -> ImportResult {
        apkgRequests.append((
            data: data,
            deckId: deckId,
            deckName: deckName,
            category: category,
            skipDuplicates: skipDuplicates
        ))
        return stubImport
    }

    func backupDatabase() async throws -> Data {
        stubBackupData
    }

    func restoreDatabase(_ data: Data) async throws -> RestoreResult {
        restoredPayloads.append(data)
        return stubRestoreResult
    }

    func setDecksAfterRestore(_ decks: [Deck]) {
        stubDecksAfterRestore = decks
    }

    func getStats(days: Int) async throws -> StatsSummary {
        StatsSummary()
    }

    @discardableResult
    func transferCards(cardIds: [String], targetDeckId: String, targetTopic: String?, targetIndex: Int?) async throws -> Int {
        cardIds.count
    }

    func listConceptMaps() async throws -> [ConceptMap] { [] }
    func saveConceptMap(_ map: ConceptMap) async throws -> ConceptMap { map }
    func deleteConceptMap(id: String) async throws {}
}

@Suite("Import / Export Models & ViewModel")
struct ImportExportTests {
    @Test("ExportResult, ImportRequest, and ImportResult match Go JSON fields")
    func importExportCodableCompatibility() throws {
        let exportJSON = """
        {
          "filename": "real_analysis.md",
          "content": "# Real Analysis\\n\\n## Card 1 (Definition): Limit\\n",
          "mimeType": "text/markdown"
        }
        """.data(using: .utf8)!

        let decodedExport = try JSONDecoder().decode(ExportResult.self, from: exportJSON)
        #expect(decodedExport.filename == "real_analysis.md")
        #expect(decodedExport.mimeType == "text/markdown")

        let req = ImportRequest(
            format: .csv,
            content: "Front,Back\nA,B",
            targetDeckId: nil,
            newDeckTitle: "Algebra",
            category: "Abstract Algebra",
            targetTopic: "Groups"
        )
        let reqData = try JSONEncoder().encode(req)
        let reqObj = try JSONSerialization.jsonObject(with: reqData) as! [String: Any]
        #expect(reqObj["format"] as? String == "csv")
        #expect(reqObj["newDeckTitle"] as? String == "Algebra")
        #expect(reqObj["category"] as? String == "Abstract Algebra")
        #expect(reqObj["targetTopic"] as? String == "Groups")

        let importResponseJSON = """
        {
          "deck": {
            "id": "deck-imported",
            "userId": "default",
            "title": "Algebra",
            "description": "",
            "category": "Abstract Algebra",
            "difficulty": "medium",
            "color": "emerald",
            "cardCount": 1,
            "dueCount": 1,
            "chapters": ["Groups"],
            "createdAt": "2026-11-17T10:00:00Z",
            "updatedAt": "2026-11-17T10:00:00Z"
          },
          "importedCount": 1,
          "cards": [
            {
              "id": "card-1",
              "deckId": "deck-imported",
              "userId": "default",
              "topic": "Groups",
              "order": 0,
              "front": "A",
              "back": "B",
              "layers": [],
              "difficulty": "medium",
              "tags": [],
              "repetition": 0,
              "intervalDays": 1,
              "easeFactor": 2.5,
              "nextReviewDate": "2026-11-17T10:00:00Z",
              "totalReviews": 0,
              "correctCount": 0,
              "incorrectCount": 0,
              "history": [],
              "createdAt": "2026-11-17T10:00:00Z",
              "updatedAt": "2026-11-17T10:00:00Z"
            }
          ]
        }
        """.data(using: .utf8)!

        let decodedImport = try JSONDecoder().decode(ImportResult.self, from: importResponseJSON)
        #expect(decodedImport.deck.id == "deck-imported")
        #expect(decodedImport.importedCount == 1)
        #expect(decodedImport.cards.count == 1)
    }

    @Test("IOFormat detects extensions cleanly")
    func ioFormatDetection() {
        #expect(IOFormat.detect(from: URL(fileURLWithPath: "/tmp/notes.md")) == .markdown)
        #expect(IOFormat.detect(from: URL(fileURLWithPath: "/tmp/cards.csv")) == .csv)
        #expect(IOFormat.detect(from: URL(fileURLWithPath: "/tmp/anki.txt")) == .anki)
        #expect(IOFormat.detect(from: URL(fileURLWithPath: "/tmp/anki.tsv")) == .anki)
        #expect(IOFormat.detect(from: URL(fileURLWithPath: "/tmp/bundle.json")) == .json)
        #expect(IOFormat.detect(from: URL(fileURLWithPath: "/tmp/calculus.apkg")) == .apkg)
        #expect(!IOFormat.exportCases.contains(.apkg))
        #expect(IOFormat.importCases.contains(.apkg))
    }

    @Test("ImportExportViewModel loads export preview and performs import")
    @MainActor
    func viewModelExportAndImportFlows() async {
        let existingDeck = Deck(id: "d1", title: "Topology", category: "Topology")
        let importedDeck = Deck(id: "d2", title: "New Calculus", category: "Calculus", cardCount: 2, dueCount: 2)
        let mock = MockIOClient(
            stubExport: ExportResult(filename: "topology.md", content: "# Topology", mimeType: "text/markdown"),
            stubImport: ImportResult(
                deck: importedDeck,
                importedCount: 2,
                cards: [
                    Flashcard(id: "c1", deckId: "d2", front: "F1", back: "B1"),
                    Flashcard(id: "c2", deckId: "d2", front: "F2", back: "B2")
                ]
            )
        )

        let vm = ImportExportViewModel(
            decks: [existingDeck],
            initialDeckId: "d1",
            initialTab: .export,
            client: mock
        )
        vm.exportFormat = .markdown
        await vm.loadExportPreview()

        #expect(vm.exportResult?.filename == "topology.md")
        #expect(vm.exportResult?.content == "# Topology")
        let exports = await mock.exportedRequests
        #expect(exports.count == 1)
        #expect(exports[0].deckId == "d1")
        #expect(exports[0].format == .markdown)

        // Import into new deck
        vm.activeTab = .import
        vm.importTarget = .newDeck
        vm.newDeckTitle = "New Calculus"
        vm.newDeckCategory = "Calculus"
        vm.importFormat = .csv
        vm.targetTopic = "Derivatives"
        vm.importContent = "Front,Back\nF1,B1\nF2,B2"
        #expect(vm.canImport)

        let result = await vm.performImport()
        #expect(result?.importedCount == 2)
        #expect(vm.lastImportResult?.deck.id == "d2")
        #expect(vm.decks.contains(where: { $0.id == "d2" }))

        let imports = await mock.importedRequests
        #expect(imports.count == 1)
        #expect(imports[0].format == "csv")
        #expect(imports[0].newDeckTitle == "New Calculus")
        #expect(imports[0].category == "Calculus")
        #expect(imports[0].targetTopic == "Derivatives")
    }

    @Test("ImportExportViewModel loads binary .apkg file and calls importAPKG")
    @MainActor
    func viewModelAPKGImportFlow() async throws {
        let importedDeck = Deck(id: "d-apkg", title: "Anki Calculus", category: "General Math", cardCount: 1, dueCount: 1)
        let mock = MockIOClient(
            stubExport: ExportResult(filename: "x.md", content: "", mimeType: "text/markdown"),
            stubImport: ImportResult(
                deck: importedDeck,
                importedCount: 1,
                cards: [Flashcard(id: "c-apkg", deckId: "d-apkg", front: "F", back: "B")]
            )
        )

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-\(UUID().uuidString).apkg")
        let binaryPayload = Data([0x50, 0x4b, 0x03, 0x04, 0x00, 0xff])
        try binaryPayload.write(to: tempURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let vm = ImportExportViewModel(decks: [], initialTab: .import, client: mock)
        vm.importTarget = .newDeck
        vm.skipDuplicates = true
        try vm.loadImportedFile(from: tempURL)

        #expect(vm.importFormat == .apkg)
        #expect(vm.importAPKGData == binaryPayload)
        #expect(vm.importFilename == tempURL.lastPathComponent)
        #expect(vm.canImport)

        let result = await vm.performImport()
        #expect(result?.deck.id == "d-apkg")
        #expect(result?.importedCount == 1)
        #expect(vm.decks.contains(where: { $0.id == "d-apkg" }))

        let apkgCalls = await mock.apkgRequests
        #expect(apkgCalls.count == 1)
        #expect(apkgCalls[0].data == binaryPayload)
        #expect(apkgCalls[0].deckId == nil)
        #expect(apkgCalls[0].skipDuplicates == true)
    }

    @Test("RestoreResult decodes Go JSON and LibraryViewModel reloads library after restore")
    @MainActor
    func libraryBackupAndRestoreFlow() async throws {
        let restoreJSON = Data(#"{"decks":4,"cards":16}"#.utf8)
        let decoded = try JSONDecoder().decode(RestoreResult.self, from: restoreJSON)
        #expect(decoded.decks == 4)
        #expect(decoded.cards == 16)

        let restoredDeck = Deck(id: "d-restored", title: "Restored Deck", category: "Topology", cardCount: 2, dueCount: 2)
        let mock = MockIOClient(
            stubExport: ExportResult(filename: "x.md", content: "", mimeType: "text/markdown"),
            stubImport: ImportResult(deck: restoredDeck, importedCount: 0, cards: [])
        )
        await mock.setDecksAfterRestore([restoredDeck])

        let libraryVM = LibraryViewModel(client: mock)
        libraryVM.decks = [Deck(id: "d-stale", title: "Stale Deck")]
        libraryVM.selection = .deck("d-stale")

        let exported = try await libraryVM.exportBackup()
        #expect(exported == Data("SQLite format 3\0mock".utf8))

        let counts = try await libraryVM.restoreBackup(exported)
        #expect(counts.decks == 1)
        #expect(counts.cards == 2)
        #expect(libraryVM.decks.map(\.id) == ["d-restored"])
        #expect(libraryVM.selection == .today)
        let payloads = await mock.restoredPayloads
        #expect(payloads == [exported])
    }

    @Test("ImportExportViewModel locks export and import to lockedDeckId when provided")
    @MainActor
    func lockedDeckScoping() async throws {
        let deck1 = Deck(id: "d1", title: "Topology", category: "Topology")
        let deck2 = Deck(id: "d2", title: "Algebra", category: "Algebra")
        let mock = MockIOClient(
            stubExport: ExportResult(filename: "topology.md", content: "# Topology", mimeType: "text/markdown"),
            stubImport: ImportResult(
                deck: deck1,
                importedCount: 1,
                cards: [Flashcard(id: "c1", deckId: "d1", front: "F", back: "B")]
            )
        )

        let vm = ImportExportViewModel(
            decks: [deck1, deck2],
            initialDeckId: "d2",
            lockedDeckId: "d1",
            initialTab: .export,
            client: mock
        )
        #expect(vm.isDeckLocked)
        #expect(vm.lockedDeck?.id == "d1")
        #expect(vm.exportDeckId == "d1")
        #expect(vm.importTarget == .existing("d1"))

        // Even if exportDeckId or importTarget is mutated, lockedDeckId remains authoritative.
        vm.exportDeckId = "d2"
        await vm.loadExportPreview()
        let exports = await mock.exportedRequests
        #expect(exports.count == 1)
        #expect(exports[0].deckId == "d1")

        vm.activeTab = .import
        vm.importTarget = .newDeck
        vm.newDeckTitle = "Ignored Title"
        vm.newDeckCategory = "Ignored Category"
        vm.importFormat = .csv
        vm.importContent = "Front,Back\nA,B"
        #expect(vm.canImport)

        let textResult = await vm.performImport()
        #expect(textResult?.deck.id == "d1")
        let imports = await mock.importedRequests
        #expect(imports.count == 1)
        #expect(imports[0].targetDeckId == "d1")
        #expect(imports[0].newDeckTitle == nil)
        #expect(imports[0].category == nil)

        // APKG import also stays scoped to lockedDeckId.
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("locked-\(UUID().uuidString).apkg")
        let binaryPayload = Data([0x50, 0x4b, 0x03, 0x04])
        try binaryPayload.write(to: tempURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        try vm.loadImportedFile(from: tempURL)
        _ = await vm.performImport()
        let apkgCalls = await mock.apkgRequests
        #expect(apkgCalls.count == 1)
        #expect(apkgCalls[0].deckId == "d1")
        #expect(apkgCalls[0].deckName == nil)

        // Unknown or nil lockedDeckId stays unlocked.
        let unlockedVM = ImportExportViewModel(decks: [deck1, deck2], lockedDeckId: nil, client: mock)
        #expect(!unlockedVM.isDeckLocked)
        #expect(unlockedVM.lockedDeck == nil)

        let unknownLockedVM = ImportExportViewModel(decks: [deck1, deck2], lockedDeckId: "missing", client: mock)
        #expect(!unknownLockedVM.isDeckLocked)
        #expect(unknownLockedVM.lockedDeck == nil)
    }

    @Test("IOFormat allowedImportContentTypes filters each format specifically")
    func allowedImportContentTypesFiltering() {
        #expect(IOFormat.csv.allowedImportContentTypes == [.commaSeparatedText])
        #expect(IOFormat.json.allowedImportContentTypes == [.json])
        #expect(IOFormat.anki.allowedImportContentTypes == [.tabSeparatedText, .plainText])
        #expect(!IOFormat.markdown.allowedImportContentTypes.contains(.plainText))
        #expect(!IOFormat.markdown.allowedImportContentTypes.isEmpty)
        #expect(!IOFormat.apkg.allowedImportContentTypes.contains(.plainText))
        #expect(!IOFormat.apkg.allowedImportContentTypes.isEmpty)
    }

    @Test("Export formats resolve matching UTType extensions and ExportDocument support")
    func exportContentTypesAndExtensions() {
        #expect(IOFormat.markdown.contentType != .plainText)
        #expect(IOFormat.markdown.contentType.preferredFilenameExtension == "md")

        for format in IOFormat.exportCases {
            #expect(format.contentType.preferredFilenameExtension == format.fileExtension)
            #expect(format.allowedExportContentTypes.first == format.contentType)
            #expect(ExportDocument.readableContentTypes.contains(format.contentType))
            #expect(ExportDocument.writableContentTypes.contains(format.contentType))
        }
    }

    @Test("DeckImportViewModel detects Markdown deck title, allows rename, and imports as new deck")
    @MainActor
    func deckImportViewModelMarkdownFlow() async throws {
        let importedDeck = Deck(id: "d-md", title: "Analisi I", category: "Mathematics", cardCount: 2, dueCount: 2)
        let mock = MockIOClient(
            stubExport: ExportResult(filename: "x.md", content: "", mimeType: "text/markdown"),
            stubImport: ImportResult(
                deck: importedDeck,
                importedCount: 2,
                cards: [
                    Flashcard(id: "c1", deckId: "d-md", front: "Limite", back: "Def"),
                    Flashcard(id: "c2", deckId: "d-md", front: "Serie", back: "Conv")
                ]
            )
        )
        await mock.setPreview(ImportPreview(
            detectedDeckTitle: "Analisi",
            detectedDescription: "",
            detectedCategory: nil,
            cardCount: 2,
            uniqueCardCount: 2,
            duplicateCount: 0,
            chapters: ["Limiti", "Serie"],
            layeredCardCount: 1,
            taggedCardCount: 0
        ))

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("raw-notes-\(UUID().uuidString).md")
        try "# Analisi\n\n## Limite\n\nDef\n".write(to: tempURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let vm = DeckImportViewModel(
            format: .markdown,
            fileURL: tempURL,
            existingSubjects: ["Mathematics", "Law"],
            client: mock
        )
        await vm.loadAndAnalyze(from: tempURL)

        #expect(vm.analysisError == nil)
        #expect(vm.isTitleDetectedFromFile == true)
        #expect(vm.deckTitle == "Analisi")
        #expect(vm.isUsingSuggestedTitle == true)
        #expect(vm.effectiveCardCount == 2)
        #expect(vm.preview?.chapters == ["Limiti", "Serie"])
        #expect(vm.canImport)

        vm.deckTitle = "Analisi I"
        vm.subject = "Mathematics"
        #expect(vm.isUsingSuggestedTitle == false)

        let result = await vm.performImport()
        #expect(result?.deck.id == "d-md")

        let requests = await mock.importedRequests
        #expect(requests.count == 1)
        #expect(requests[0].targetDeckId == nil)
        #expect(requests[0].newDeckTitle == "Analisi I")
        #expect(requests[0].category == "Mathematics")
        #expect(requests[0].format == "md")
    }

    @Test("DeckImportViewModel falls back to filename for CSV without deck title and recovers from errors")
    @MainActor
    func deckImportViewModelCSVFallbackAndErrorRecovery() async throws {
        let importedDeck = Deck(id: "d-csv", title: "physics-notes", category: "Physics", cardCount: 2, dueCount: 2)
        let mock = MockIOClient(
            stubExport: ExportResult(filename: "x.csv", content: "", mimeType: "text/csv"),
            stubImport: ImportResult(deck: importedDeck, importedCount: 2, cards: [])
        )

        let badURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("broken-\(UUID().uuidString).csv")
        try "bad".write(to: badURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: badURL) }

        await mock.setPreview(
            ImportPreview(cardCount: 0),
            error: CoreClientError.backendError("no valid cards found in CSV")
        )

        let vm = DeckImportViewModel(format: .csv, fileURL: badURL, client: mock)
        await vm.loadAndAnalyze(from: badURL)
        #expect(vm.analysisError != nil)
        #expect(vm.preview == nil)
        #expect(!vm.canImport)

        let goodURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("physics-notes.csv")
        try "Front,Back,Category,Topic\nF1,B1,Physics,Mechanics\n".write(to: goodURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: goodURL) }

        await mock.setPreview(ImportPreview(
            detectedDeckTitle: nil,
            detectedDescription: "",
            detectedCategory: "Physics",
            cardCount: 2,
            uniqueCardCount: 2,
            duplicateCount: 0,
            chapters: ["Mechanics"],
            layeredCardCount: 0,
            taggedCardCount: 0
        ))

        await vm.loadAndAnalyze(from: goodURL)
        #expect(vm.analysisError == nil)
        #expect(vm.isTitleDetectedFromFile == false)
        #expect(vm.deckTitle == "physics-notes")
        #expect(vm.subject == "Physics")
        #expect(vm.canImport)

        let result = await vm.performImport()
        #expect(result?.deck.id == "d-csv")
        let requests = await mock.importedRequests
        #expect(requests.count == 1)
        #expect(requests[0].targetDeckId == nil)
        #expect(requests[0].newDeckTitle == "physics-notes")
        #expect(requests[0].category == "Physics")
    }

    @Test("DeckImportViewModel previews .apkg, tracks duplicate counts, and imports with category")
    @MainActor
    func deckImportViewModelAPKGFlow() async throws {
        let importedDeck = Deck(id: "d-apkg", title: "Diritto Privato", category: "Law", cardCount: 2, dueCount: 2)
        let mock = MockIOClient(
            stubExport: ExportResult(filename: "x.md", content: "", mimeType: "text/markdown"),
            stubImport: ImportResult(deck: importedDeck, importedCount: 2, cards: [])
        )
        await mock.setPreview(ImportPreview(
            detectedDeckTitle: "Diritto Privato",
            detectedDescription: "",
            detectedCategory: nil,
            cardCount: 3,
            uniqueCardCount: 2,
            duplicateCount: 1,
            chapters: ["Obbligazioni", "Contratti"],
            layeredCardCount: 0,
            taggedCardCount: 1
        ))

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("privato-\(UUID().uuidString).apkg")
        let payload = Data([0x50, 0x4b, 0x03, 0x04, 0x01, 0x02])
        try payload.write(to: tempURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let vm = DeckImportViewModel(format: .apkg, fileURL: tempURL, client: mock)
        await vm.loadAndAnalyze(from: tempURL)

        #expect(vm.isTitleDetectedFromFile == true)
        #expect(vm.deckTitle == "Diritto Privato")
        #expect(vm.skipDuplicates == true)
        #expect(vm.effectiveCardCount == 2)

        vm.skipDuplicates = false
        #expect(vm.effectiveCardCount == 3)

        vm.subject = "Law"
        _ = await vm.performImport()
        let apkgCalls = await mock.apkgRequests
        #expect(apkgCalls.count == 1)
        #expect(apkgCalls[0].deckId == nil)
        #expect(apkgCalls[0].deckName == "Diritto Privato")
        #expect(apkgCalls[0].category == "Law")
        #expect(apkgCalls[0].skipDuplicates == false)
    }

    @Test("RustCoreClient previewImport and DeckImportViewModel end-to-end integration")
    @MainActor
    func rustCoreClientDeckImportEndToEnd() async throws {
        let client = try RustCoreClient(databasePath: ":memory:")

        let mdURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("e2e-\(UUID().uuidString).md")
        try "# Topology Notes\n\nOpen sets and continuity.\n\n## Open Set\n\nMember of topology.\n\n---\n\n## Compact Space\n\nEvery open cover has finite subcover.\n"
            .write(to: mdURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: mdURL) }

        let vm = DeckImportViewModel(format: .markdown, fileURL: mdURL, client: client)
        await vm.loadAndAnalyze(from: mdURL)
        #expect(vm.analysisError == nil)
        #expect(vm.isTitleDetectedFromFile == true)
        #expect(vm.deckTitle == "Topology Notes")
        #expect(vm.effectiveCardCount == 2)
        // Preview must not create any deck in SQLite.
        #expect(try await client.listDecks().isEmpty)

        vm.deckTitle = "General Topology"
        vm.subject = "Mathematics"
        let imported = await vm.performImport()
        #expect(imported?.deck.title == "General Topology")
        #expect(imported?.deck.category == "Mathematics")
        #expect(imported?.importedCount == 2)
        #expect(try await client.listDecks().count == 1)

        // Invalid APKG bytes surface a clean preview error.
        let badAPKG = Data("not-a-zip".utf8)
        do {
            _ = try await client.previewAPKG(badAPKG)
            Issue.record("Expected previewAPKG to throw for invalid zip")
        } catch {
            #expect(!error.localizedDescription.isEmpty)
        }
    }
}

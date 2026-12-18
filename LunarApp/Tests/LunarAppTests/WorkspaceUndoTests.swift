import AppKit
import Foundation
import Testing
@testable import LunarApp

@Suite("Workspace Universal Undo & Redo Tests", .serialized)
@MainActor
struct WorkspaceUndoTests {
    private func makeTestWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: -4000, y: -4000, width: 640, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        return window
    }

    @Test("End-to-end rename, delete card with layers & review, delete deck, and compound chapter/bulk undo & redo")
    func endToEndLibraryAndDetailUndoRedo() async throws {
        let client = try RustCoreClient(databasePath: ":memory:")
        let libraryVM = LibraryViewModel(client: client)
        await libraryVM.loadAll()

        let createdDeck = try #require(
            await libraryVM.createDeck(
                title: "Original Deck",
                description: "Desc",
                category: "Mathematics",
                chapters: ["Ch1", "Ch2"]
            )
        )
        #expect(libraryVM.undoState.canUndo)
        #expect(libraryVM.undoState.undoAction == "create_deck")

        // Rename deck -> undo -> redo.
        _ = await libraryVM.renameDeck(id: createdDeck.id, title: "Renamed Deck")
        #expect(libraryVM.deck(for: createdDeck.id)?.title == "Renamed Deck")
        #expect(libraryVM.undoState.undoAction == "rename_deck")

        await libraryVM.performUndo()
        #expect(libraryVM.deck(for: createdDeck.id)?.title == "Original Deck")
        #expect(libraryVM.undoState.canRedo)
        #expect(libraryVM.undoState.redoAction == "rename_deck")

        await libraryVM.performRedo()
        #expect(libraryVM.deck(for: createdDeck.id)?.title == "Renamed Deck")

        // Add cards via DeckDetailViewModel, review card 1, then delete card 1 & undo.
        let detailVM = DeckDetailViewModel(
            deck: try #require(libraryVM.deck(for: createdDeck.id)),
            initialCards: [],
            client: client
        )
        let card1 = try #require(
            await detailVM.saveCard(
                Flashcard(
                    deckId: createdDeck.id,
                    topic: "Ch1",
                    front: "Q1",
                    back: "A1",
                    layers: [CardLayer(id: "l1", title: "Hint", content: "Step 1")]
                ),
                isNew: true
            )
        )
        let card2 = try #require(
            await detailVM.saveCard(
                Flashcard(deckId: createdDeck.id, topic: "Ch1", front: "Q2", back: "A2"),
                isNew: true
            )
        )
        let card3 = try #require(
            await detailVM.saveCard(
                Flashcard(deckId: createdDeck.id, topic: "Ch2", front: "Q3", back: "A3"),
                isNew: true
            )
        )
        _ = try await client.reviewCard(id: card1.id, rating: 4, durationMs: 900)
        await libraryVM.loadAll()
        detailVM.sync(
            deck: try #require(libraryVM.deck(for: createdDeck.id)),
            cards: libraryVM.cards(for: createdDeck.id)
        )

        // Passive navigation / selection / search never create undo steps.
        let baselineUndo = libraryVM.undoState
        libraryVM.selection = .deck(createdDeck.id)
        libraryVM.searchQuery = "Q1"
        detailVM.selectedCardID = card2.id
        detailVM.searchQuery = "Q2"
        #expect(libraryVM.undoState == baselineUndo)

        // Delete reviewed card 1 -> undo restores card, layer, order, and review history -> redo deletes again.
        await detailVM.deleteCard(id: card1.id)
        await libraryVM.refreshUndoState()
        #expect(libraryVM.undoState.undoAction == "delete_card")

        await libraryVM.performUndo()
        let restoredCard1 = try #require(libraryVM.cards(for: createdDeck.id).first { $0.id == card1.id })
        #expect(restoredCard1.layers.count == 1)
        #expect(restoredCard1.layers[0].title == "Hint")
        #expect(restoredCard1.totalReviews == 1)
        #expect(restoredCard1.history.count == 1)
        #expect(restoredCard1.order == 0)

        await libraryVM.performRedo()
        #expect(libraryVM.cards(for: createdDeck.id).contains { $0.id == card1.id } == false)
        await libraryVM.performUndo()
        #expect(libraryVM.cards(for: createdDeck.id).contains { $0.id == card1.id })

        // Compound renameChapter undoes in a single performUndo().
        detailVM.sync(
            deck: try #require(libraryVM.deck(for: createdDeck.id)),
            cards: libraryVM.cards(for: createdDeck.id)
        )
        let renamedOk = await detailVM.renameChapter(old: "Ch1", new: "Chapter One")
        #expect(renamedOk)
        await libraryVM.refreshUndoState()
        #expect(libraryVM.undoState.undoAction == "rename_chapter")

        await libraryVM.performUndo()
        #expect(libraryVM.deck(for: createdDeck.id)?.chapters == ["Ch1", "Ch2"])
        let ch1CardsAfterUndo = libraryVM.cards(for: createdDeck.id).filter { $0.id == card1.id || $0.id == card2.id }
        #expect(ch1CardsAfterUndo.allSatisfy { $0.topic == "Ch1" })

        // Compound deleteSelectedCards undoes in a single performUndo().
        detailVM.sync(
            deck: try #require(libraryVM.deck(for: createdDeck.id)),
            cards: libraryVM.cards(for: createdDeck.id)
        )
        detailVM.selectedCardIDs = [card2.id, card3.id]
        await detailVM.deleteSelectedCards()
        await libraryVM.refreshUndoState()
        #expect(libraryVM.undoState.undoAction == "delete_cards")
        await libraryVM.performUndo()
        #expect(libraryVM.cards(for: createdDeck.id).count == 3)

        // Delete deck -> undo restores deck + cards + re-selects deck.
        libraryVM.selection = .deck(createdDeck.id)
        await libraryVM.deleteDeck(id: createdDeck.id)
        #expect(libraryVM.deck(for: createdDeck.id) == nil)
        #expect(libraryVM.undoState.undoAction == "delete_deck")

        await libraryVM.performUndo()
        #expect(libraryVM.deck(for: createdDeck.id) != nil)
        #expect(libraryVM.cards(for: createdDeck.id).count == 3)
        #expect(libraryVM.selection == .deck(createdDeck.id))
    }

    @Test("WorkspaceUndoController routes between editable NSTextView, workspace, modal windows, and study session")
    func menuRoutingAndLocalization() async throws {
        let client = try RustCoreClient(databasePath: ":memory:")
        let libraryVM = LibraryViewModel(client: client)
        await libraryVM.loadAll()

        let deck = try #require(
            await libraryVM.createDeck(
                title: "Physics",
                description: "",
                category: "Science",
                chapters: []
            )
        )
        let card = try #require(
            await libraryVM.createCard(
                Flashcard(deckId: deck.id, front: "F", back: "B")
            )
        )
        let detailVM = DeckDetailViewModel(deck: deck, initialCards: [card], client: client)
        await detailVM.deleteCard(id: card.id)
        libraryVM.syncCards(detailVM.cards, for: deck.id)
        await libraryVM.refreshUndoState()

        let controller = WorkspaceUndoController.shared
        let workspaceWindow = makeTestWindow()
        let otherWindow = makeTestWindow()
        defer {
            workspaceWindow.close()
            otherWindow.close()
            controller.clearStudyUndoHandler()
            controller.teardown()
        }

        controller.install(libraryVM: libraryVM)
        controller.registerWorkspaceWindow(workspaceWindow)

        // 1. Workspace window with no focused text editor -> localized Undo Delete Card (EN & IT).
        #expect(workspaceWindow.makeFirstResponder(nil))
        var prefs = libraryVM.preferences
        prefs.language = "en"
        await libraryVM.updatePreferences(prefs)
        controller.refreshMenuState(in: workspaceWindow)
        #expect(controller.canUndo == true)
        #expect(controller.undoTitle == "Undo Delete Card")
        #expect(controller.canRedo == false)

        prefs.language = "it"
        await libraryVM.updatePreferences(prefs)
        controller.refreshMenuState(in: workspaceWindow)
        #expect(controller.canUndo == true)
        #expect(controller.undoTitle == "Annulla Elimina scheda")

        // 2. Editable NSTextView as firstResponder -> delegates to NSTextView UndoManager, NOT workspace.
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        textView.isEditable = true
        textView.allowsUndo = true
        workspaceWindow.contentView = textView
        #expect(workspaceWindow.makeFirstResponder(textView))
        controller.refreshMenuState(in: workspaceWindow)
        #expect(controller.canUndo == false)

        textView.undoManager?.registerUndo(withTarget: textView) { tv in
            tv.string = ""
        }
        textView.undoManager?.setActionName("Typing")
        controller.refreshMenuState(in: workspaceWindow)
        #expect(controller.canUndo == true)
        controller.performUndoAction(in: workspaceWindow)
        // Workspace delete_card should still be untouched on stack.
        #expect(libraryVM.undoState.undoAction == "delete_card")

        // 3. Different window (e.g. sheet / Settings window) without editable text -> blocked.
        controller.refreshMenuState(in: otherWindow)
        #expect(controller.canUndo == false)
        #expect(controller.canRedo == false)

        // 4. Performing workspace undo restores the deleted card and enables Redo.
        workspaceWindow.makeKeyAndOrderFront(nil)
        #expect(workspaceWindow.makeFirstResponder(nil))
        prefs.language = "en"
        await libraryVM.updatePreferences(prefs)
        controller.refreshMenuState(in: workspaceWindow)
        #expect(controller.canUndo == true)
        controller.performUndoAction(in: workspaceWindow)
        for _ in 0..<40 where libraryVM.isPerformingUndoRedo || !libraryVM.undoState.canRedo {
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(libraryVM.cards(for: deck.id).contains { $0.id == card.id })
        #expect(libraryVM.isPerformingUndoRedo == false)
        #expect(libraryVM.undoState.canRedo == true)
        #expect(libraryVM.undoState.redoAction == "delete_card")
        #expect(controller.canRedo == true)
        #expect(controller.redoTitle == "Redo Delete Card")

        // 5. Study session handler -> Undo routes to study, Redo is disabled.
        var studyUndid = false
        controller.setStudyUndoHandler(
            canUndo: { true },
            performUndo: { studyUndid = true }
        )
        controller.refreshMenuState(in: workspaceWindow)
        #expect(controller.canUndo == true)
        #expect(controller.undoTitle == "Undo Rating")
        #expect(controller.canRedo == false)

        controller.performUndoAction(in: workspaceWindow)
        #expect(studyUndid == true)
    }

    @Test("Real NSTextView typing, NSTextField field editor, multi-window registration, and tokenized study handler")
    func textEditorsMultiWindowAndTokenizedStudyHandler() async throws {
        let client = try RustCoreClient(databasePath: ":memory:")
        let libraryVM = LibraryViewModel(client: client)
        await libraryVM.loadAll()

        _ = try #require(
            await libraryVM.createDeck(
                title: "Bio",
                description: "",
                category: "Science",
                chapters: []
            )
        )
        #expect(libraryVM.undoState.undoAction == "create_deck")

        let controller = WorkspaceUndoController.shared
        let workspaceWin1 = makeTestWindow()
        let workspaceWin2 = makeTestWindow()
        let externalWin = makeTestWindow()
        defer {
            workspaceWin1.close()
            workspaceWin2.close()
            externalWin.close()
            controller.clearStudyUndoHandler()
            controller.teardown()
        }

        controller.install(libraryVM: libraryVM)
        controller.registerWorkspaceWindow(workspaceWin1)
        controller.registerWorkspaceWindow(workspaceWin2)

        // 1. Real NSTextView typing with breakUndoCoalescing() -> undo & redo via controller, workspace intact.
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        textView.isEditable = true
        textView.allowsUndo = true
        workspaceWin1.contentView = textView
        #expect(workspaceWin1.makeFirstResponder(textView))
        textView.insertText("hello", replacementRange: NSRange(location: 0, length: 0))
        controller.refreshMenuState(in: workspaceWin1)
        #expect(controller.canUndo == true)

        controller.performUndoAction(in: workspaceWin1)
        #expect(textView.string == "")
        #expect(controller.canRedo == true)
        controller.performRedoAction(in: workspaceWin1)
        #expect(textView.string == "hello")
        #expect(libraryVM.undoState.undoAction == "create_deck")

        // 2. NSTextField field editor undo/redo via controller, workspace intact.
        let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        textField.isEditable = true
        workspaceWin2.contentView = textField
        #expect(workspaceWin2.makeFirstResponder(textField))
        let fieldEditor = try #require(workspaceWin2.firstResponder as? NSTextView)
        fieldEditor.insertText("world", replacementRange: NSRange(location: 0, length: 0))
        controller.refreshMenuState(in: workspaceWin2)
        #expect(controller.canUndo == true)

        controller.performUndoAction(in: workspaceWin2)
        #expect(fieldEditor.string == "")
        #expect(controller.canRedo == true)
        controller.performRedoAction(in: workspaceWin2)
        #expect(fieldEditor.string == "world")
        #expect(libraryVM.undoState.undoAction == "create_deck")

        // 3. Multi-window routing: both registered windows route to workspace; 3rd window blocked; closing win1 leaves win2 active.
        #expect(workspaceWin1.makeFirstResponder(nil))
        #expect(workspaceWin2.makeFirstResponder(nil))
        controller.refreshMenuState(in: workspaceWin1)
        #expect(controller.canUndo == true)
        controller.refreshMenuState(in: workspaceWin2)
        #expect(controller.canUndo == true)
        controller.refreshMenuState(in: externalWin)
        #expect(controller.canUndo == false)

        workspaceWin1.close()
        controller.refreshMenuState(in: workspaceWin2)
        #expect(controller.canUndo == true)
        controller.refreshMenuState(in: externalWin)
        #expect(controller.canUndo == false)

        // 4. Tokenized study handler: stale clear does not remove newer handler.
        let tokenA = UUID()
        let tokenB = UUID()
        var handlerBCalled = false
        controller.setStudyUndoHandler(id: tokenA, canUndo: { true }, performUndo: {})
        controller.setStudyUndoHandler(id: tokenB, canUndo: { true }, performUndo: { handlerBCalled = true })
        controller.clearStudyUndoHandler(id: tokenA)
        controller.refreshMenuState(in: workspaceWin2)
        #expect(controller.undoTitle == "Undo Rating")
        controller.performUndoAction(in: workspaceWin2)
        #expect(handlerBCalled == true)

        controller.clearStudyUndoHandler(id: tokenB)
        controller.refreshMenuState(in: workspaceWin2)
        #expect(controller.undoTitle == "Undo Create Deck")
    }

    @Test("Import undo/redo and DeckDetailViewModel external sync reconciliation")
    func importUndoRedoAndDetailReconciliation() async throws {
        let client = try RustCoreClient(databasePath: ":memory:")
        let libraryVM = LibraryViewModel(client: client)
        await libraryVM.loadAll()

        // Localized title for import_cards.
        #expect(L10n(.en).undoMenuTitle(for: "import_cards") == "Undo Import Cards")
        #expect(L10n(.it).undoMenuTitle(for: "import_cards") == "Annulla Importa schede")

        // 1. Import into a new deck -> undo -> redo via LibraryViewModel.
        let importedNew = try await client.importCards(
            ImportRequest(
                format: .csv,
                content: "Front,Back,Topic\nImpQ1,ImpA1,TopicA",
                newDeckTitle: "CSV Deck",
                category: "History"
            )
        )
        await libraryVM.loadAll()
        #expect(libraryVM.deck(for: importedNew.deck.id) != nil)
        #expect(libraryVM.undoState.undoAction == "import_cards")

        await libraryVM.performUndo()
        #expect(libraryVM.deck(for: importedNew.deck.id) == nil)
        await libraryVM.performRedo()
        #expect(libraryVM.deck(for: importedNew.deck.id) != nil)
        #expect(libraryVM.selection == .deck(importedNew.deck.id))

        // 2. Import into existing deck adding a chapter -> undo removes cards & chapter -> redo restores.
        let existingDeck = try #require(
            await libraryVM.createDeck(
                title: "Existing",
                description: "",
                category: "Science",
                chapters: ["Core"]
            )
        )
        let importedIntoExisting = try await client.importCards(
            ImportRequest(
                format: .csv,
                content: "Front,Back,Topic\nExtraQ,ExtraA,ImportedCh",
                targetDeckId: existingDeck.id
            )
        )
        #expect(importedIntoExisting.importedCount == 1)
        await libraryVM.loadAll()
        #expect(libraryVM.deck(for: existingDeck.id)?.chapters == ["Core", "ImportedCh"])

        await libraryVM.performUndo()
        #expect(libraryVM.deck(for: existingDeck.id)?.chapters == ["Core"])
        #expect(libraryVM.cards(for: existingDeck.id).isEmpty)

        await libraryVM.performRedo()
        #expect(libraryVM.deck(for: existingDeck.id)?.chapters == ["Core", "ImportedCh"])
        #expect(libraryVM.cards(for: existingDeck.id).count == 1)

        // 3. DeckDetailViewModel.reconcileExternalSync expands restored chapter, clears dangling filter, and prunes selection.
        let baseCard = try #require(
            await libraryVM.createCard(
                Flashcard(deckId: existingDeck.id, topic: "Core", front: "Q0", back: "A0")
            )
        )
        let deckAfterCard = try #require(libraryVM.deck(for: existingDeck.id))
        let cardsAfterCard = libraryVM.cards(for: existingDeck.id)
        let detailVM = DeckDetailViewModel(deck: deckAfterCard, initialCards: cardsAfterCard, client: client)

        let deletedCh = await detailVM.deleteChapter("ImportedCh")
        #expect(deletedCh == true)
        detailVM.filterChapter = "Core"
        detailVM.selectedCardID = baseCard.id
        detailVM.selectedCardIDs = [baseCard.id, "missing-card-id"]

        // Simulate external undo restoring ImportedCh + its card while Core was removed in a hypothetical sync.
        let restoredDeck = Deck(
            id: existingDeck.id,
            title: existingDeck.title,
            category: existingDeck.category,
            chapters: ["ImportedCh"]
        )
        let restoredCard = Flashcard(
            id: importedIntoExisting.cards[0].id,
            deckId: existingDeck.id,
            topic: "ImportedCh",
            front: "ExtraQ",
            back: "ExtraA"
        )
        detailVM.reconcileExternalSync(deck: restoredDeck, cards: [restoredCard])

        #expect(detailVM.isChapterExpanded("ImportedCh"))
        #expect(detailVM.filterChapter == nil)
        #expect(detailVM.selectedCardID == nil)
        #expect(detailVM.selectedCardIDs.isEmpty)
    }
}

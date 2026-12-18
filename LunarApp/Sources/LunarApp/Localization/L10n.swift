import Foundation

/// Supported interface languages for Lunar.
public enum AppLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case system
    case it
    case en

    public var id: String { rawValue }

    /// Resolves `.system` against the OS global `AppleLanguages` (falling back to `Locale.preferredLanguages`).
    public var resolved: AppLanguage {
        switch self {
        case .it, .en:
            return self
        case .system:
            let globalLanguages = UserDefaults.standard
                .persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String]
            let preferred = (globalLanguages?.first ?? Locale.preferredLanguages.first ?? "en").lowercased()
            return preferred.hasPrefix("it") ? .it : .en
        }
    }

    /// Mirrors Lunar's selected language into app-domain `AppleLanguages` so AppKit & SwiftUI system items follow on launch.
    public static func syncAppleLanguagesPreference(_ language: AppLanguage) {
        switch language {
        case .it:
            UserDefaults.standard.set(["it"], forKey: "AppleLanguages")
        case .en:
            UserDefaults.standard.set(["en"], forKey: "AppleLanguages")
        case .system:
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        }
    }

    public func label(in uiLang: AppLanguage) -> String {
        let isIt = uiLang.resolved == .it
        switch self {
        case .system: return isIt ? "Sistema" : "System"
        case .it: return "Italiano"
        case .en: return "English"
        }
    }
}

/// Centralized Italian / English strings for Lunar's native macOS UI.
public struct L10n: Sendable {
    public let lang: AppLanguage

    public init(_ language: AppLanguage = .system) {
        self.lang = language.resolved
    }

    public var isItalian: Bool { lang == .it }
    public var locale: Locale { Locale(identifier: lang == .it ? "it" : "en") }

    // MARK: - Sidebar
    public var sectionStudy: String { isItalian ? "Studio" : "Study" }
    public var sectionLibrary: String { isItalian ? "Libreria" : "Library" }
    public var sectionWorkspace: String { isItalian ? "Spazio" : "Workspace" }

    public var navToday: String { isItalian ? "Oggi" : "Today" }
    public var navAnalytics: String { isItalian ? "Statistiche" : "Analytics" }
    public var navAllDecks: String { isItalian ? "Mazzi" : "Decks" }
    public var navFocusTimer: String { isItalian ? "Timer Focus" : "Focus Timer" }
    public var navPlugins: String { isItalian ? "Moduli" : "Plugins" }
    public var noDecksYet: String { isItalian ? "Nessun mazzo" : "No decks yet" }

    // MARK: - Toolbar & Common Actions
    public var searchPlaceholder: String { isItalian ? "Cerca" : "Search" }
    public var newDeck: String { isItalian ? "Nuovo mazzo" : "New Deck" }
    public var newCard: String { isItalian ? "Nuova scheda" : "New Card" }
    public var newChapter: String { isItalian ? "Nuovo capitolo" : "New Chapter" }
    public var back: String { isItalian ? "Indietro" : "Back" }
    public var undo: String { isItalian ? "Annulla" : "Undo" }
    public var redo: String { isItalian ? "Ripristina" : "Redo" }
    public var cancel: String { isItalian ? "Annulla" : "Cancel" }
    public var save: String { isItalian ? "Salva" : "Save" }
    public var edit: String { isItalian ? "Modifica" : "Edit" }
    public var delete: String { isItalian ? "Elimina" : "Delete" }
    public var done: String { isItalian ? "Fine" : "Done" }
    public var retry: String { isItalian ? "Riprova" : "Retry" }
    public var importAction: String { isItalian ? "Importa" : "Import" }
    public var exportAction: String { isItalian ? "Esporta" : "Export" }
    public var createAction: String { isItalian ? "Crea" : "Create" }
    public var createDeckAction: String { isItalian ? "Crea mazzo" : "Create Deck" }
    public var editDeckTitle: String { isItalian ? "Modifica mazzo" : "Edit Deck" }
    public var addAction: String { isItalian ? "Aggiungi" : "Add" }
    public var studyAction: String { isItalian ? "Studia" : "Study" }
    public var selectAction: String { isItalian ? "Seleziona" : "Select" }
    public var deselectAction: String { isItalian ? "Deseleziona" : "Deselect" }
    public var moveAction: String { isItalian ? "Sposta" : "Move" }
    public var clearAction: String { isItalian ? "Pulisci" : "Clear" }
    public func selectedCount(_ count: Int) -> String {
        isItalian
            ? (count == 1 ? "1 selezionata" : "\(count) selezionate")
            : "\(count) selected"
    }

    // MARK: - Shared / Common
    public var deckField: String { isItalian ? "Mazzo" : "Deck" }
    public var cardFallbackTitle: String { isItalian ? "Scheda" : "Card" }
    public var previewLabel: String { isItalian ? "Anteprima" : "Preview" }
    public var renameAction: String { isItalian ? "Rinomina" : "Rename" }
    public var copyAction: String { isItalian ? "Copia" : "Copy" }
    public var copiedAction: String { isItalian ? "Copiato" : "Copied" }
    public var applyAction: String { isItalian ? "Applica" : "Apply" }
    public func daysShort(_ count: Int) -> String {
        isItalian ? "\(count)g" : "\(count)d"
    }
    public func shortDate(_ raw: String) -> String {
        ISO8601DateFormatter.lunarShortDate(raw, locale: locale)
    }
    public func ratingLabel(_ rating: Int) -> String {
        switch rating {
        case 1: rateAgain
        case 2: rateHard
        case 3: rateGood
        case 4: rateEasy
        default: isItalian ? "Voto \(rating)" : "Rate \(rating)"
        }
    }
    public func formatIntervalDays(_ days: Int) -> String {
        guard isItalian else { return Flashcard.formatIntervalDays(days) }
        if days <= 0 { return "< 1g" }
        if days == 1 { return "1g" }
        if days < 30 { return "\(days)g" }
        if days < 365 {
            let rounded = ((Double(days) / 30.0) * 10).rounded() / 10
            if rounded == 1 { return "1 mese" }
            if rounded.truncatingRemainder(dividingBy: 1) == 0 {
                return "\(Int(rounded)) mesi"
            }
            return String(format: "%.1f mesi", rounded)
        }
        let rounded = ((Double(days) / 365.0) * 10).rounded() / 10
        if rounded == 1 { return "1 anno" }
        if rounded.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(rounded)) anni"
        }
        return String(format: "%.1f anni", rounded)
    }

    // MARK: - Today & Library
    public var statDecks: String { isItalian ? "Mazzi" : "Decks" }
    public var statDueToday: String { isItalian ? "Da ripassare" : "Due today" }
    public var statRetention: String { isItalian ? "Ritenzione" : "Retention" }
    public var statStreak: String { isItalian ? "Serie" : "Streak" }
    public var dueDecksHeading: String { isItalian ? "Mazzi in scadenza" : "Due decks" }
    public var defaultSubjectName: String { isItalian ? "Generale" : "General" }
    public var allDisciplines: String { isItalian ? "Tutte le materie" : "All subjects" }
    public var allDecksFilter: String { isItalian ? "Tutti" : "All" }
    public var moveSectionUp: String { isItalian ? "Sposta sezione su" : "Move section up" }
    public var moveSectionDown: String { isItalian ? "Sposta sezione giù" : "Move section down" }
    public var caughtUp: String { isItalian ? "In pari" : "Caught up" }

    public func reviewDue(_ count: Int) -> String {
        isItalian ? "Ripassa (\(count))" : "Review Due (\(count))"
    }
    public func dueCount(_ count: Int) -> String {
        isItalian ? "\(count) da fare" : "\(count) due"
    }
    public func cardsCount(_ count: Int) -> String {
        isItalian ? (count == 1 ? "1 scheda" : "\(count) schede") : (count == 1 ? "1 card" : "\(count) cards")
    }
    public func chaptersCount(_ count: Int) -> String {
        isItalian ? (count == 1 ? "1 capitolo" : "\(count) capitoli") : (count == 1 ? "1 chapter" : "\(count) chapters")
    }

    // MARK: - Deck Detail
    public var studyAll: String { isItalian ? "Studia tutto" : "Study All" }
    public var allChapters: String { isItalian ? "Tutti i capitoli" : "All chapters" }
    public var allLevels: String { isItalian ? "Tutti i livelli" : "All levels" }
    public var dueOnly: String { isItalian ? "Solo in scadenza" : "Due only" }
    public var statusDue: String { isItalian ? "Oggi" : "Due" }
    public var noCardsYet: String { isItalian ? "Nessuna scheda" : "No cards yet" }
    public var noChaptersYet: String { isItalian ? "Nessun capitolo" : "No chapters yet" }
    public var noCardsInChapter: String { isItalian ? "Nessuna scheda in questo capitolo" : "No cards in this chapter" }

    public var deckActions: String { isItalian ? "Azioni mazzo" : "Deck Actions" }
    public var deleteDeck: String { isItalian ? "Elimina mazzo" : "Delete Deck" }
    public var inspectorLabel: String { isItalian ? "Ispettore" : "Inspector" }
    public var toggleInspectorHelp: String { isItalian ? "Mostra/nascondi ispettore scheda (⌘I)" : "Toggle Card Inspector (⌘I)" }
    public var selectCard: String { isItalian ? "Seleziona scheda" : "Select Card" }
    public var deselectCard: String { isItalian ? "Deseleziona scheda" : "Deselect Card" }
    public var deselectAll: String { isItalian ? "Deseleziona tutto" : "Deselect All" }
    public var doneSelecting: String { isItalian ? "Fine selezione" : "Done Selecting" }
    public var inspectStats: String { isItalian ? "Statistiche scheda" : "Inspect Stats" }
    public var editCard: String { isItalian ? "Modifica scheda" : "Edit Card" }
    public var moveTo: String { isItalian ? "Sposta in..." : "Move to..." }
    public var moveUp: String { isItalian ? "Sposta su" : "Move Up" }
    public var moveDown: String { isItalian ? "Sposta giù" : "Move Down" }
    public var newCardInChapter: String { isItalian ? "Nuova scheda nel capitolo" : "New Card in Chapter" }
    public var renameChapter: String { isItalian ? "Rinomina capitolo" : "Rename Chapter" }
    public var deleteChapter: String { isItalian ? "Elimina capitolo" : "Delete Chapter" }

    // MARK: - Study Session
    public var showAnswer: String { isItalian ? "Mostra risposta" : "Show Answer" }
    public func showNextStep(_ step: Int, of total: Int) -> String {
        isItalian ? "Mostra indizio (\(step)/\(total))" : "Show Step (\(step)/\(total))"
    }
    public var answerHeading: String { isItalian ? "Risposta" : "Answer" }
    public var notesDisclosure: String { isItalian ? "Note" : "Notes" }
    public var stepPrefix: String { isItalian ? "Indizio" : "Step" }

    public var rateAgain: String { isItalian ? "Ancora" : "Again" }
    public var rateHard: String { isItalian ? "Difficile" : "Hard" }
    public var rateGood: String { isItalian ? "Bene" : "Good" }
    public var rateEasy: String { isItalian ? "Facile" : "Easy" }

    public var sessionComplete: String { isItalian ? "Sessione completata" : "Session Complete" }
    public var studyAgain: String { isItalian ? "Studia di nuovo" : "Study Again" }
    public var leaveSessionTitle: String { isItalian ? "Uscire dalla sessione?" : "Leave Study Session?" }
    public var finishEarly: String { isItalian ? "Termina ora" : "Finish Early" }
    public var pauseResumeLater: String { isItalian ? "Metti in pausa" : "Pause & Resume Later" }
    public var discardSession: String { isItalian ? "Scarta sessione" : "Discard Session" }
    public var resumeSessionBanner: String { isItalian ? "Riprendi sessione interrotta" : "Resume interrupted session" }
    public var resumeAction: String { isItalian ? "Riprendi" : "Resume" }

    // MARK: - Editors
    public var deckTitleField: String { isItalian ? "Titolo" : "Title" }
    public var deckTitlePlaceholder: String { isItalian ? "es. Diritto Privato" : "e.g. Private Law" }
    public var deckDescField: String { isItalian ? "Descrizione" : "Description" }
    public var deckDescPlaceholder: String { isItalian ? "Descrizione opzionale" : "Optional description" }
    public var subjectField: String { isItalian ? "Materia" : "Subject" }
    public var subjectPlaceholder: String { isItalian ? "es. Matematica" : "e.g. Mathematics" }
    public var difficultyField: String { isItalian ? "Difficoltà" : "Difficulty" }
    public var chaptersHeading: String { isItalian ? "Capitoli" : "Chapters" }
    public var chapterPlaceholder: String { isItalian ? "Nome capitolo" : "Chapter name" }
    public var frontField: String { isItalian ? "Domanda / Fronte" : "Front" }
    public var backField: String { isItalian ? "Risposta / Retro" : "Back" }
    public var chapterField: String { isItalian ? "Capitolo" : "Chapter" }
    public var cardKindField: String { isItalian ? "Tipo (opzionale)" : "Kind (optional)" }
    public var addHintStep: String { isItalian ? "Aggiungi indizio" : "Add Hint Step" }

    public func difficultyName(_ diff: Difficulty) -> String {
        difficultyName(diff.rawValue)
    }

    public func difficultyName(_ raw: String) -> String {
        switch raw.lowercased() {
        case "easy": return isItalian ? "Facile" : "Easy"
        case "medium": return isItalian ? "Media" : "Medium"
        case "hard": return isItalian ? "Difficile" : "Hard"
        case "master": return isItalian ? "Avanzata" : "Master"
        default: return raw.capitalized
        }
    }

    public func subjectDisplay(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty
            || trimmed.caseInsensitiveCompare("General") == .orderedSame
            || trimmed.caseInsensitiveCompare("Generale") == .orderedSame
        {
            return defaultSubjectName
        }
        return trimmed
    }

    // MARK: - Analytics
    public var masteryPipeline: String { isItalian ? "Stato di apprendimento" : "Mastery Pipeline" }
    public var stageNew: String { isItalian ? "Nuove" : "New" }
    public var stageLearning: String { isItalian ? "In studio" : "Learning" }
    public var stageReviewing: String { isItalian ? "Ripasso" : "Reviewing" }
    public var stageMastered: String { isItalian ? "Padroneggiate" : "Mastered" }
    public var lowEaseTitle: String { isItalian ? "Schede difficili" : "Low Ease Cards" }

    // MARK: - Pomodoro & Plugins
    public var focusTimerTitle: String { isItalian ? "Timer Focus" : "Focus Timer" }
    public var modeFocus: String { isItalian ? "Studio" : "Focus" }
    public var modeShortBreak: String { isItalian ? "Pausa breve" : "Short Break" }
    public var modeLongBreak: String { isItalian ? "Pausa lunga" : "Long Break" }
    public var startTimer: String { isItalian ? "Avvia" : "Start" }
    public var pauseTimer: String { isItalian ? "Pausa" : "Pause" }
    public var resetTimer: String { isItalian ? "Azzera" : "Reset" }
    public var skipTimer: String { isItalian ? "Salta" : "Skip" }

    public var optionalModulesTitle: String { isItalian ? "Moduli opzionali" : "Optional Study Modules" }
    public var optionalModulesSubtitle: String {
        isItalian
            ? "Mantieni Lunar essenziale. Attiva gli strumenti specialistici solo quando servono."
            : "Core flashcards stay uncluttered. Enable specialized tools only when needed."
    }
    public var pluginGrapherTitle: String { isItalian ? "Grafico 2D e Calcolatore CAS" : "2D Grapher & CAS" }
    public var pluginGrapherDesc: String {
        isItalian ? "Grafico funzioni e calcolo simbolico opzionale" : "Optional curve plotter and symbolic solver"
    }
    public var pluginMapTitle: String { isItalian ? "Mappe Concettuali" : "Concept & Mind Map Maker" }
    public var pluginMapDesc: String {
        isItalian ? "In arrivo · Lavagna spaziale per collegare concetti giuridici e matematici" : "Planned · Spatial canvas for linking legal and math concepts"
    }
    public var pluginEnabledLabel: String { isItalian ? "Attivo" : "Enabled" }

    // MARK: - Settings
    public var settingsAppearance: String { isItalian ? "Aspetto" : "Appearance" }
    public var settingsTypography: String { isItalian ? "Tipografia" : "Typography" }
    public var settingsStudy: String { isItalian ? "Studio" : "Study" }
    public var settingsData: String { isItalian ? "Dati" : "Data" }

    public var colorModeLabel: String { isItalian ? "Tema" : "Appearance" }
    public var colorModeSystem: String { isItalian ? "Sistema" : "System" }
    public var colorModeLight: String { isItalian ? "Chiaro" : "Light" }
    public var colorModeDark: String { isItalian ? "Scuro" : "Dark" }
    public var languageLabel: String { isItalian ? "Lingua" : "Language" }

    public var cardFontLabel: String { isItalian ? "Carattere schede" : "Card font" }
    public var fontSizeLabel: String { isItalian ? "Dimensione" : "Font size" }
    public var soundEffectsLabel: String { isItalian ? "Effetti sonori" : "Sound effects" }
    public var soundPreviewLabel: String { isItalian ? "Anteprima audio" : "Sound preview" }
    public var cueFlipLabel: String { isItalian ? "Gira" : "Flip" }
    public var cueCorrectLabel: String { isItalian ? "Corretta" : "Correct" }
    public var cueWrongLabel: String { isItalian ? "Ripasso" : "Review" }
    public var cueChimeLabel: String { isItalian ? "Sessione" : "Chime" }
    public var hapticsLabel: String { isItalian ? "Feedback aptico trackpad" : "Trackpad haptics" }
    public var autoRevealStepsLabel: String { isItalian ? "Mostra indizi automaticamente" : "Auto-reveal hint steps" }
    public var menuBarTimerLabel: String { isItalian ? "Mostra timer nella barra menu" : "Show timer in menu bar" }

    public var coreEngineLabel: String { isItalian ? "Motore" : "Core engine" }
    public var coreEngineReady: String { isItalian ? "Rust + SQLite integrato" : "Embedded Rust + SQLite" }
    public var coreEngineUnavailable: String { isItalian ? "Non disponibile" : "Unavailable" }

    public var exportBackup: String { isItalian ? "Esporta backup" : "Export Backup" }
    public var restoreBackup: String { isItalian ? "Ripristina backup..." : "Restore Backup..." }
    public var restoreConfirmTitle: String { isItalian ? "Ripristinare il backup?" : "Restore library backup?" }

    // MARK: - Card Editor & Attachments
    public var fieldFrontShort: String { isItalian ? "Fronte" : "Front" }
    public var fieldBackShort: String { isItalian ? "Retro" : "Back" }
    public var fieldNotesShort: String { isItalian ? "Note" : "Notes" }
    public var fieldLayerShort: String { isItalian ? "Passaggio" : "Layer" }
    public var progressiveLayersHeading: String { isItalian ? "Passaggi progressivi" : "Progressive Layers" }
    public var emptyStepPlaceholder: String { isItalian ? "_Passaggio vuoto_" : "_Empty step_" }
    public var stepTitleField: String { isItalian ? "Titolo passaggio" : "Step title" }
    public var tagsField: String { isItalian ? "Etichette" : "Tags" }
    public func pasteImageHelp(_ fieldName: String) -> String {
        isItalian ? "Incolla immagine dagli appunti in \(fieldName)" : "Paste image from clipboard into \(fieldName)"
    }
    public var noImageOnClipboard: String { isItalian ? "Nessuna immagine negli appunti" : "No image on clipboard" }
    public func attachedImageNotice(label: String, fieldName: String) -> String {
        isItalian ? "\(label) allegata in \(fieldName)" : "Attached \(label) to \(fieldName)"
    }
    public var removeImageHelp: String { isItalian ? "Rimuovi immagine" : "Remove image" }

    // MARK: - Math Symbol Popover
    public var insertSymbolTitle: String { isItalian ? "Inserisci simbolo" : "Insert Symbol" }
    public func insertIntoField(_ fieldLabel: String) -> String {
        isItalian ? "In \(fieldLabel)" : "Into \(fieldLabel)"
    }
    public var searchSymbolsPlaceholder: String { isItalian ? "Cerca simboli" : "Search symbols" }
    public var noMatchingSymbolsTitle: String { isItalian ? "Nessun simbolo trovato" : "No Matching Symbols" }
    public var noMatchingSymbolsDescription: String {
        isItalian ? "Prova un’altra parola chiave o categoria." : "Try another keyword or category."
    }

    // MARK: - Deck Detail, Chapters & Dialogs
    public var chapterActionsHelp: String { isItalian ? "Azioni capitolo" : "Chapter Actions" }
    public func deleteChapterAndCards(_ count: Int) -> String {
        isItalian ? "Elimina capitolo e \(cardsCount(count))" : "Delete Chapter & \(cardsCount(count))"
    }
    public func deleteEmptyChapterMessage(_ title: String) -> String {
        isItalian ? "Rimuovi \"\(title)\" da questo mazzo." : "Remove \"\(title)\" from this deck."
    }
    public func deleteNonEmptyChapterMessage(title: String, count: Int) -> String {
        isItalian
            ? "Elimina \"\(title)\" e \(cardsCount(count))."
            : "This removes \"\(title)\" and \(cardsCount(count))."
    }
    public func undoActionName(for code: String) -> String {
        switch code {
        case "create_deck": isItalian ? "Nuovo mazzo" : "Create Deck"
        case "update_deck": isItalian ? "Modifica mazzo" : "Edit Deck"
        case "rename_deck": isItalian ? "Rinomina mazzo" : "Rename Deck"
        case "delete_deck": isItalian ? "Elimina mazzo" : "Delete Deck"
        case "reorder_decks": isItalian ? "Riordina mazzi" : "Reorder Decks"
        case "move_deck": isItalian ? "Sposta mazzo" : "Move Deck"
        case "create_card": isItalian ? "Nuova scheda" : "Create Card"
        case "update_card": isItalian ? "Modifica scheda" : "Edit Card"
        case "delete_card": isItalian ? "Elimina scheda" : "Delete Card"
        case "delete_cards": isItalian ? "Elimina schede" : "Delete Cards"
        case "reorder_cards": isItalian ? "Riordina schede" : "Reorder Cards"
        case "move_cards": isItalian ? "Sposta schede" : "Move Cards"
        case "add_chapter": isItalian ? "Nuovo capitolo" : "Add Chapter"
        case "rename_chapter": isItalian ? "Rinomina capitolo" : "Rename Chapter"
        case "delete_chapter": isItalian ? "Elimina capitolo" : "Delete Chapter"
        case "import_cards": isItalian ? "Importa schede" : "Import Cards"
        case "review_card": isItalian ? "Valutazione" : "Rating"
        default: isItalian ? "Modifica" : "Edit"
        }
    }

    public func undoMenuTitle(for code: String?) -> String {
        guard let code, !code.isEmpty else { return undo }
        let action = undoActionName(for: code)
        return isItalian ? "Annulla \(action)" : "Undo \(action)"
    }

    public func redoMenuTitle(for code: String?) -> String {
        guard let code, !code.isEmpty else { return redo }
        let action = undoActionName(for: code)
        return isItalian ? "Ripristina \(action)" : "Redo \(action)"
    }

    public var deleteCardTitle: String { isItalian ? "Elimina scheda" : "Delete Card" }
    public var deleteCardMessage: String {
        isItalian
            ? "Elimina la scheda e la sua cronologia di ripasso."
            : "This removes the card and its review history."
    }
    public var deleteSelectedCardsTitle: String { isItalian ? "Elimina schede selezionate" : "Delete Selected Cards" }
    public func deleteCardsButton(_ count: Int) -> String {
        isItalian ? "Elimina \(cardsCount(count))" : "Delete \(cardsCount(count))"
    }
    public var deleteSelectedCardsMessage: String {
        isItalian
            ? "Elimina le schede selezionate e la loro cronologia di ripasso."
            : "This removes the selected cards and their review history."
    }
    public func deleteNamedDeckButton(_ title: String) -> String {
        isItalian ? "Elimina \"\(title)\"" : "Delete \"\(title)\""
    }
    public func deleteDeckMessage(_ title: String) -> String {
        isItalian ? "Elimina \"\(title)\" e tutte le sue schede." : "This removes \"\(title)\" and all of its cards."
    }
    public func mergeChapterNotice(_ title: String) -> String {
        isItalian
            ? "Le schede verranno unite nel capitolo esistente \"\(title)\"."
            : "Cards will be merged into existing chapter \"\(title)\"."
    }

    // MARK: - Transfer Cards Sheet
    public func moveCardsTitle(_ count: Int) -> String {
        isItalian
            ? (count == 1 ? "Sposta scheda" : "Sposta \(count) schede")
            : (count == 1 ? "Move Card" : "Move \(count) Cards")
    }
    public var destinationHeading: String { isItalian ? "Destinazione" : "Destination" }
    public func currentDeckSuffix(_ title: String) -> String {
        isItalian ? "\(title) (Attuale)" : "\(title) (Current)"
    }
    public var movingAction: String { isItalian ? "Spostamento…" : "Moving" }

    // MARK: - Card Stats Inspector
    public var noCardSelectedTitle: String { isItalian ? "Nessuna scheda selezionata" : "No Card Selected" }
    public var noCardSelectedDescription: String {
        isItalian
            ? "Seleziona una scheda per vedere programmazione e cronologia."
            : "Select a card to inspect scheduling state and review history."
    }
    public var schedulingHeading: String { isItalian ? "Programmazione" : "Scheduling" }
    public var statStage: String { isItalian ? "Fase" : "Stage" }
    public var statInterval: String { isItalian ? "Intervallo" : "Interval" }
    public var statRepetitions: String { isItalian ? "Ripetizioni" : "Repetitions" }
    public var statEaseFactor: String { isItalian ? "Fattore facilità" : "Ease Factor" }
    public var statTotalReviews: String { isItalian ? "Ripassi totali" : "Total Reviews" }
    public var statAccuracy: String { isItalian ? "Precisione" : "Accuracy" }
    public var nextReviewLabel: String { isItalian ? "Prossimo ripasso" : "Next review" }
    public var dueNowLabel: String { isItalian ? "Da ripassare ora" : "Due now" }
    public var lastReviewedLabel: String { isItalian ? "Ultimo ripasso" : "Last reviewed" }
    public var neverLabel: String { isItalian ? "Mai" : "Never" }
    public var correctMissedLabel: String { isItalian ? "Corrette / Sbagliate" : "Correct / Missed" }
    public var reviewHistoryHeading: String { isItalian ? "Cronologia ripassi" : "Review History" }
    public var noReviewsRecorded: String { isItalian ? "Nessun ripasso registrato." : "No reviews recorded yet." }

    // MARK: - Analytics
    public var dailyActivityTitle: String { isItalian ? "Attività giornaliera" : "Daily Activity" }
    public func dailyActivitySubtitle(_ days: Int) -> String {
        isItalian
            ? "Ripassi completati negli ultimi \(days) giorni"
            : "Reviews completed over the last \(days) days"
    }
    public var noReviewsInWindowTitle: String { isItalian ? "Nessun ripasso nel periodo" : "No Reviews in Window" }
    public var noReviewsInWindowDescription: String {
        isItalian
            ? "Completa una sessione di studio per vedere l’andamento giornaliero."
            : "Complete study sessions to see your daily review cadence."
    }
    public var chartDateAxis: String { isItalian ? "Data" : "Date" }
    public var chartReviewsAxis: String { isItalian ? "Ripassi" : "Reviews" }
    public var deckMasteryTitle: String { isItalian ? "Padronanza mazzi" : "Deck Mastery" }
    public var noDecksAvailable: String { isItalian ? "Nessun mazzo disponibile." : "No decks available." }
    public func deckMasteryRowDetail(mastered: Int, total: Int, due: Int) -> String {
        isItalian
            ? "\(mastered) / \(total) padroneggiate · \(dueCount(due))"
            : "\(mastered) / \(total) mastered · \(dueCount(due))"
    }
    public func easeSummary(_ value: Double) -> String {
        isItalian
            ? "Facilità \(String(format: "%.2f", value))"
            : "Ease \(String(format: "%.2f", value))"
    }
    public var filterAll: String { isItalian ? "Tutte" : "All" }
    public var filterDue: String { isItalian ? "In scadenza" : "Due" }
    public var filterLowEase: String { isItalian ? "Bassa facilità" : "Low Ease" }
    public var filterCardsAccessibility: String { isItalian ? "Filtra schede" : "Filter cards" }
    public var noMatchingCardsTitle: String { isItalian ? "Nessuna scheda trovata" : "No Matching Cards" }

    // MARK: - Import / Export
    public var formatField: String { isItalian ? "Formato" : "Format" }
    public var noDecksToExportTitle: String { isItalian ? "Nessun mazzo disponibile" : "No Decks Available" }
    public var noDecksToExportDescription: String {
        isItalian ? "Crea o importa un mazzo prima di esportare." : "Create or import a deck before exporting."
    }
    public var preparingExport: String { isItalian ? "Preparazione esportazione" : "Preparing export" }
    public var previewUnavailableTitle: String { isItalian ? "Anteprima non disponibile" : "Preview Unavailable" }
    public var previewUnavailableDescription: String {
        isItalian
            ? "Seleziona un mazzo per visualizzare l’anteprima."
            : "Select a deck to preview exported content."
    }
    public var subjectPrompt: String { isItalian ? "es. Matematica" : "e.g. Mathematics" }
    public var targetChapterField: String { isItalian ? "Capitolo di destinazione" : "Target Chapter" }
    public var contentHeading: String { isItalian ? "Contenuto" : "Content" }
    public var chooseFileAction: String { isItalian ? "Scegli file" : "Choose File" }
    public var chooseApkgFileAction: String { isItalian ? "Scegli file .apkg" : "Choose .apkg File" }
    public var ankiPackageHeading: String { isItalian ? "Pacchetto Anki" : "Anki package" }
    public var noApkgSelected: String { isItalian ? "Nessun file .apkg selezionato" : "No .apkg file selected" }
    public var skipDuplicateCards: String { isItalian ? "Salta schede duplicate" : "Skip duplicate cards" }
    public func importedCardsSummary(count: Int, deckTitle: String) -> String {
        isItalian
            ? "Importate \(cardsCount(count)) in \(deckTitle)"
            : "Imported \(cardsCount(count)) into \(deckTitle)"
    }
    public var importDeckTitle: String { isItalian ? "Importa mazzo" : "Import Deck" }
    public var importDeckAction: String { isItalian ? "Importa mazzo" : "Import Deck" }
    public var chooseAction: String { isItalian ? "Scegli" : "Choose" }
    public var changeFileAction: String { isItalian ? "Cambia" : "Change" }
    public var analyzingFile: String { isItalian ? "Analisi del file" : "Analyzing file" }
    public var deckNameField: String { isItalian ? "Nome mazzo" : "Deck name" }
    public var detectedFromFile: String { isItalian ? "Rilevato dal file" : "Detected from file" }
    public var fromFilename: String { isItalian ? "Dal nome file" : "From filename" }
    public var statCards: String { isItalian ? "Schede" : "Cards" }
    public var statChapters: String { isItalian ? "Capitoli" : "Chapters" }
    public var statDuplicates: String { isItalian ? "Duplicati" : "Duplicates" }
    public var statHintSteps: String { isItalian ? "Indizi" : "Hint steps" }
    public func moreChaptersCount(_ count: Int) -> String {
        isItalian ? "+\(count) altri" : "+\(count) more"
    }
    public var invalidImportFileTitle: String { isItalian ? "Impossibile leggere il file" : "Unable to read file" }

    // MARK: - Core Startup
    public var coreUnavailableTitle: String {
        isItalian ? "Motore Lunar non disponibile" : "Lunar Core Unavailable"
    }

    // MARK: - 2D Grapher & CAS
    public var equationsHeading: String { isItalian ? "Equazioni" : "Equations" }
    public var parametersHeading: String { isItalian ? "Parametri" : "Parameters" }
    public var consoleHeading: String { isItalian ? "Console" : "Console" }
    public var collapseConsoleHelp: String { isItalian ? "Comprimi console" : "Collapse console" }
    public var casInputAccessibility: String { isItalian ? "Input CAS" : "CAS input" }
    public func historyCount(_ count: Int) -> String {
        isItalian ? "Cronologia (\(count))" : "History (\(count))"
    }
    public var runAction: String { isItalian ? "Esegui" : "Run" }
    public var plotAction: String { isItalian ? "Disegna" : "Plot" }
    public var zoomInHelp: String { isItalian ? "Ingrandisci" : "Zoom in" }
    public var zoomOutHelp: String { isItalian ? "Riduci" : "Zoom out" }
    public var cancelSelectionHelp: String {
        isItalian ? "Annulla selezione area (Esc)" : "Cancel region selection (Esc)"
    }
    public var selectRegionHelp: String {
        isItalian ? "Trascina sul grafico per selezionare un’area" : "Drag on canvas to select an export region"
    }
    public var copyRegionHelp: String {
        isItalian ? "Copia area selezionata come PNG" : "Copy selected region as PNG"
    }
    public var copyGraphHelp: String {
        isItalian ? "Copia grafico visibile come PNG" : "Copy visible graph as PNG"
    }
    public var saveAsPNG: String { isItalian ? "Salva come PNG…" : "Save as PNG…" }
    public var saveAsJPEG: String { isItalian ? "Salva come JPEG…" : "Save as JPEG…" }
    public var exportRegionHelp: String {
        isItalian ? "Salva area selezionata come PNG o JPEG" : "Save selected region as PNG or JPEG"
    }
    public var exportGraphHelp: String {
        isItalian ? "Salva grafico come PNG o JPEG" : "Save graph as PNG or JPEG"
    }
    public var insertFunctionsHelp: String {
        isItalian ? "Inserisci costanti, funzioni e disequazioni" : "Insert constants, functions & inequalities"
    }
    public var regionSelectedHint: String {
        isItalian
            ? "Area selezionata — Copia o Esporta (Esc per deselezionare)"
            : "Region selected — Copy or Export (Esc to deselect)"
    }
    public var dragToSelectHint: String {
        isItalian
            ? "Trascina per selezionare l’area · Esc per annullare"
            : "Drag to select region · Esc to cancel"
    }
    public var deselectRegionHelp: String { isItalian ? "Deseleziona area (Esc)" : "Deselect region (Esc)" }
    public var paramPresetNatural: String { isItalian ? "Naturali (0, 1, 2…)" : "Natural (0, 1, 2…)" }
    public var paramPresetIntegers: String { isItalian ? "Interi (…, -1, 0, 1, …)" : "Integers (…, -1, 0, 1, …)" }
    public var paramPresetStep2: String { isItalian ? "Passo 2 (0, 2, 4…)" : "Step 2 (0, 2, 4…)" }
    public var paramStepLabel: String { isItalian ? "Passo" : "Step" }
    public var paramRangeLabel: String { isItalian ? "Intervallo" : "Range" }
    public var editRangeAndStep: String { isItalian ? "Modifica intervallo e passo…" : "Edit range & step…" }
    public var hideCurveHelp: String { isItalian ? "Nascondi curva" : "Hide curve" }
    public var showCurveHelp: String { isItalian ? "Mostra curva" : "Show curve" }
    public var equationPlaceholder: String { isItalian ? "es. y <= x + 2" : "e.g. y <= x + 2" }
    public var paletteConstants: String { isItalian ? "Costanti" : "Constants" }
    public var paletteInequalities: String { isItalian ? "Disequazioni e dominio" : "Inequalities & Domain" }
    public var palettePowersRoots: String { isItalian ? "Potenze e radici" : "Powers & Roots" }
    public var paletteLogExp: String { isItalian ? "Logaritmi ed esponenziali" : "Logarithms & Exp" }
    public var paletteTrig: String { isItalian ? "Trigonometria e iperboliche" : "Trig & Hyperbolic" }
    public var paletteBoundsRounding: String { isItalian ? "Limiti e arrotondamento" : "Bounds & Rounding" }
    public var xInterceptLabel: String { isItalian ? "Intercetta x" : "x-intercept" }
    public var yInterceptLabel: String { isItalian ? "Intercetta y" : "y-intercept" }
    public var intersectionLabel: String { isItalian ? "Intersezione" : "Intersection" }
}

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
    public var navAllDecks: String { isItalian ? "Tutti i mazzi" : "All Decks" }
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
        isItalian ? "\(count) selezionate" : "\(count) selected"
    }

    // MARK: - Today & Library
    public var statDecks: String { isItalian ? "Mazzi" : "Decks" }
    public var statDueToday: String { isItalian ? "Da ripassare" : "Due today" }
    public var statRetention: String { isItalian ? "Ritenzione" : "Retention" }
    public var statStreak: String { isItalian ? "Serie" : "Streak" }
    public var dueDecksHeading: String { isItalian ? "Mazzi in scadenza" : "Due decks" }
    public var allDisciplines: String { isItalian ? "Tutte le materie" : "All disciplines" }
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
    public var customSubjectOption: String { isItalian ? "Altro..." : "Custom..." }
    public var customSubjectPlaceholder: String { isItalian ? "es. Diritto Penale" : "e.g. Constitutional Law" }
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

    /// Suggested discipline presets (users can also enter any custom subject).
    public var subjectPresets: [(key: String, label: String)] {
        [
            ("Law", isItalian ? "Giurisprudenza" : "Law"),
            ("Mathematics", isItalian ? "Matematica" : "Mathematics"),
            ("Economics", isItalian ? "Economia" : "Economics"),
            ("Medicine", isItalian ? "Medicina" : "Medicine"),
            ("History", isItalian ? "Storia" : "History"),
            ("Computer Science", isItalian ? "Informatica" : "Computer Science"),
            ("Languages", isItalian ? "Lingue" : "Languages"),
            ("General", isItalian ? "Generale" : "General"),
        ]
    }

    public func subjectDisplay(_ raw: String) -> String {
        if let preset = subjectPresets.first(where: { $0.key.caseInsensitiveCompare(raw) == .orderedSame }) {
            return preset.label
        }
        return raw.isEmpty ? (isItalian ? "Generale" : "General") : raw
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
}

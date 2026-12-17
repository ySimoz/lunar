import AppKit
import Foundation

/// Live bidirectional Italian / English localizer for AppKit system menus (`NSApp.mainMenu` & tracked `NSMenu`s).
@MainActor
public final class NativeMenuLocalizer {
    public static let shared = NativeMenuLocalizer()

    private var currentLanguage: AppLanguage = .en
    private var menuObserver: NSObjectProtocol?

    private init() {}

    public func apply(language: AppLanguage) {
        currentLanguage = language.resolved
        installMenuTrackingObserverIfNeeded()

        if let mainMenu = NSApp.mainMenu {
            localizeMenu(mainMenu, appName: resolvedAppName, language: currentLanguage)
        }

        // Re-run once on next main-loop pass to catch items SwiftUI inserts right after startup.
        DispatchQueue.main.async { [weak self] in
            guard let self, let mainMenu = NSApp.mainMenu else { return }
            self.localizeMenu(mainMenu, appName: self.resolvedAppName, language: self.currentLanguage)
        }
    }

    private var resolvedAppName: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? ProcessInfo.processInfo.processName
    }

    private func installMenuTrackingObserverIfNeeded() {
        guard menuObserver == nil else { return }
        menuObserver = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            nonisolated(unsafe) let trackedMenu = notification.object as? NSMenu
            MainActor.assumeIsolated {
                guard let self, let trackedMenu else { return }
                self.localizeMenu(trackedMenu, appName: self.resolvedAppName, language: self.currentLanguage)
            }
        }
    }

    private func localizeMenu(_ menu: NSMenu, appName: String, language: AppLanguage) {
        let newTitle = Self.localizedTitle(for: menu.title, appName: appName, to: language)
        if menu.title != newTitle {
            menu.title = newTitle
        }

        for item in menu.items {
            let localizedItemTitle = Self.localizedTitle(for: item.title, appName: appName, to: language)
            if item.title != localizedItemTitle {
                item.title = localizedItemTitle
            }
            if let submenu = item.submenu {
                localizeMenu(submenu, appName: appName, language: language)
            }
        }
    }

    // MARK: - Bidirectional Title Mapping

    /// Translates standard macOS menu & item titles cleanly between English and Italian.
    public nonisolated static func localizedTitle(
        for title: String,
        appName: String,
        to language: AppLanguage
    ) -> String {
        let target = language.resolved
        guard !title.isEmpty else { return title }

        if let dynamic = translateDynamicTitle(title, appName: appName, to: target) {
            return dynamic
        }

        let normalized = title.replacingOccurrences(of: "...", with: "…")
        if let mapped = lookupTable[normalized] {
            return target == .it ? mapped.it : mapped.en
        }

        return title
    }

    private nonisolated static func translateDynamicTitle(
        _ title: String,
        appName: String,
        to target: AppLanguage
    ) -> String? {
        if !appName.isEmpty {
            let aboutEn = "About \(appName)"
            let aboutIt = "Informazioni su \(appName)"
            if title == aboutEn || title == aboutIt {
                return target == .it ? aboutIt : aboutEn
            }

            let hideEn = "Hide \(appName)"
            let hideIt = "Nascondi \(appName)"
            if title == hideEn || title == hideIt {
                return target == .it ? hideIt : hideEn
            }

            let quitEn = "Quit \(appName)"
            let quitIt = "Esci da \(appName)"
            if title == quitEn || title == quitIt {
                return target == .it ? quitIt : quitEn
            }

            let helpEn = "\(appName) Help"
            let helpIt = "Aiuto \(appName)"
            if title == helpEn || title == helpIt {
                return target == .it ? helpIt : helpEn
            }
        }

        if title.hasPrefix("Undo ") || title.hasPrefix("Annulla ") {
            let suffix = title.hasPrefix("Undo ")
                ? String(title.dropFirst("Undo ".count))
                : String(title.dropFirst("Annulla ".count))
            return target == .it ? "Annulla \(suffix)" : "Undo \(suffix)"
        }

        if title.hasPrefix("Redo ") || title.hasPrefix("Ripristina ") {
            let suffix = title.hasPrefix("Redo ")
                ? String(title.dropFirst("Redo ".count))
                : String(title.dropFirst("Ripristina ".count))
            return target == .it ? "Ripristina \(suffix)" : "Redo \(suffix)"
        }

        return nil
    }

    private struct MenuPair: Sendable {
        let en: String
        let it: String
    }

    private nonisolated static let pairs: [MenuPair] = [
        // Top-level menus
        .init(en: "File", it: "Archivio"),
        .init(en: "Edit", it: "Modifica"),
        .init(en: "View", it: "Vista"),
        .init(en: "Window", it: "Finestra"),
        .init(en: "Help", it: "Aiuto"),
        .init(en: "Services", it: "Servizi"),

        // App menu
        .init(en: "Settings…", it: "Impostazioni…"),
        .init(en: "Preferences…", it: "Preferenze…"),
        .init(en: "Hide Others", it: "Nascondi altre"),
        .init(en: "Show All", it: "Mostra tutte"),

        // File menu
        .init(en: "New Window", it: "Nuova finestra"),
        .init(en: "New Tab", it: "Nuovo pannello"),
        .init(en: "Close", it: "Chiudi"),
        .init(en: "Close Window", it: "Chiudi finestra"),
        .init(en: "Close All", it: "Chiudi tutto"),

        // Edit menu
        .init(en: "Undo", it: "Annulla"),
        .init(en: "Redo", it: "Ripristina"),
        .init(en: "Cut", it: "Taglia"),
        .init(en: "Copy", it: "Copia"),
        .init(en: "Paste", it: "Incolla"),
        .init(en: "Paste and Match Style", it: "Incolla e mantieni lo stile"),
        .init(en: "Delete", it: "Elimina"),
        .init(en: "Select All", it: "Seleziona tutto"),
        .init(en: "Find", it: "Cerca"),
        .init(en: "Find…", it: "Cerca…"),
        .init(en: "Find and Replace…", it: "Cerca e sostituisci…"),
        .init(en: "Find Next", it: "Cerca successivo"),
        .init(en: "Find Previous", it: "Cerca precedente"),
        .init(en: "Use Selection for Find", it: "Usa selezione per cercare"),
        .init(en: "Jump to Selection", it: "Vai alla selezione"),
        .init(en: "Spelling and Grammar", it: "Ortografia e grammatica"),
        .init(en: "Show Spelling and Grammar", it: "Mostra ortografia e grammatica"),
        .init(en: "Check Document Now", it: "Controlla il documento ora"),
        .init(en: "Check Spelling While Typing", it: "Controlla ortografia mentre scrivi"),
        .init(en: "Check Grammar With Spelling", it: "Controlla grammatica insieme all’ortografia"),
        .init(en: "Correct Spelling Automatically", it: "Correggi ortografia automaticamente"),
        .init(en: "Substitutions", it: "Sostituzioni"),
        .init(en: "Show Substitutions", it: "Mostra sostituzioni"),
        .init(en: "Smart Copy/Paste", it: "Copia/Incolla smart"),
        .init(en: "Smart Quotes", it: "Virgolette smart"),
        .init(en: "Smart Dashes", it: "Trattini smart"),
        .init(en: "Smart Links", it: "Link smart"),
        .init(en: "Data Detectors", it: "Rilevatori di dati"),
        .init(en: "Text Replacement", it: "Sostituzione testo"),
        .init(en: "Transformations", it: "Trasformazioni"),
        .init(en: "Make Upper Case", it: "Tutto maiuscole"),
        .init(en: "Make Lower Case", it: "Tutto minuscole"),
        .init(en: "Capitalize", it: "Iniziali maiuscole"),
        .init(en: "Speech", it: "Voce"),
        .init(en: "Start Speaking", it: "Avvia riproduzione"),
        .init(en: "Stop Speaking", it: "Interrompi riproduzione"),
        .init(en: "Start Dictation…", it: "Avvia dettatura…"),
        .init(en: "Emoji & Symbols", it: "Emoji e simboli"),
        .init(en: "AutoFill", it: "Inserimento automatico"),

        // View menu
        .init(en: "Show Toolbar", it: "Mostra barra strumenti"),
        .init(en: "Hide Toolbar", it: "Nascondi barra strumenti"),
        .init(en: "Customize Toolbar…", it: "Personalizza barra strumenti…"),
        .init(en: "Show Sidebar", it: "Mostra barra laterale"),
        .init(en: "Hide Sidebar", it: "Nascondi barra laterale"),
        .init(en: "Show Tab Bar", it: "Mostra barra dei pannelli"),
        .init(en: "Hide Tab Bar", it: "Nascondi barra dei pannelli"),
        .init(en: "Show All Tabs", it: "Mostra tutti i pannelli"),
        .init(en: "Enter Full Screen", it: "Attiva modalità a tutto schermo"),
        .init(en: "Exit Full Screen", it: "Esci da modalità a tutto schermo"),

        // Window menu
        .init(en: "Minimize", it: "Contrai"),
        .init(en: "Zoom", it: "Ridimensiona"),
        .init(en: "Fill", it: "Riempi"),
        .init(en: "Center", it: "Centra"),
        .init(en: "Move & Resize", it: "Sposta e ridimensiona"),
        .init(en: "Full Screen Tile", it: "Affianca a tutto schermo"),
        .init(en: "Move Window to Left Side of Screen", it: "Sposta finestra nella parte sinistra dello schermo"),
        .init(en: "Move Window to Right Side of Screen", it: "Sposta finestra nella parte destra dello schermo"),
        .init(en: "Tile Window to Left Side of Screen", it: "Affianca finestra a sinistra dello schermo"),
        .init(en: "Tile Window to Right Side of Screen", it: "Affianca finestra a destra dello schermo"),
        .init(en: "Replace Tiled Window", it: "Sostituisci finestra affiancata"),
        .init(en: "Remove Window from Set", it: "Rimuovi finestra dal set"),
        .init(en: "Bring All to Front", it: "Porta tutto in primo piano"),

        // Help menu
        .init(en: "Search", it: "Cerca"),
    ]

    private nonisolated static let lookupTable: [String: MenuPair] = {
        var map: [String: MenuPair] = [:]
        map.reserveCapacity(pairs.count * 2)
        for pair in pairs {
            map[pair.en] = pair
            map[pair.it] = pair
        }
        return map
    }()
}

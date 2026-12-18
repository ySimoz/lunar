import Foundation
import Testing
@testable import LunarApp

@Suite("Audio Cues & Native Menu Localization Tests")
struct AudioAndMenuLocalizationTests {

    @Test("All stereo audio cues render finite, click-free samples within safe headroom")
    func stereoAudioCueSynthesis() {
        for cue in AudioCue.allCases {
            let (left, right) = AudioCueManager.renderStereoSamples(for: cue)
            #expect(!left.isEmpty, "Left buffer should not be empty for \(cue.rawValue)")
            #expect(left.count == right.count, "Stereo channels must match length for \(cue.rawValue)")

            var peak: Float = 0
            for (l, r) in zip(left, right) {
                #expect(l.isFinite && r.isFinite, "Samples must be finite for \(cue.rawValue)")
                peak = max(peak, abs(l), abs(r))
            }

            #expect(peak > 0.02, "Peak amplitude too quiet (\(peak)) for \(cue.rawValue)")
            #expect(peak <= 0.85, "Peak amplitude exceeds soft ceiling (\(peak)) for \(cue.rawValue)")

            let firstL = abs(left.first ?? 1)
            let firstR = abs(right.first ?? 1)
            let lastL = abs(left.last ?? 1)
            let lastR = abs(right.last ?? 1)
            #expect(firstL < 0.01 && firstR < 0.01, "Start edge not smooth for \(cue.rawValue)")
            #expect(lastL < 0.01 && lastR < 0.01, "End edge not smooth for \(cue.rawValue)")
        }
    }

    @Test("NativeMenuLocalizer translates standard macOS menus bidirectionally between EN and IT")
    func bidirectionalMenuLocalization() {
        let appName = "Lunar Debug"

        // Top-level menus
        #expect(NativeMenuLocalizer.localizedTitle(for: "File", appName: appName, to: .it) == "Archivio")
        #expect(NativeMenuLocalizer.localizedTitle(for: "Edit", appName: appName, to: .it) == "Modifica")
        #expect(NativeMenuLocalizer.localizedTitle(for: "View", appName: appName, to: .it) == "Vista")
        #expect(NativeMenuLocalizer.localizedTitle(for: "Window", appName: appName, to: .it) == "Finestra")
        #expect(NativeMenuLocalizer.localizedTitle(for: "Help", appName: appName, to: .it) == "Aiuto")

        // Round-trip back to English
        #expect(NativeMenuLocalizer.localizedTitle(for: "Archivio", appName: appName, to: .en) == "File")
        #expect(NativeMenuLocalizer.localizedTitle(for: "Modifica", appName: appName, to: .en) == "Edit")
        #expect(NativeMenuLocalizer.localizedTitle(for: "Vista", appName: appName, to: .en) == "View")
        #expect(NativeMenuLocalizer.localizedTitle(for: "Finestra", appName: appName, to: .en) == "Window")
        #expect(NativeMenuLocalizer.localizedTitle(for: "Aiuto", appName: appName, to: .en) == "Help")

        // App-name dynamic items
        #expect(NativeMenuLocalizer.localizedTitle(for: "About Lunar Debug", appName: appName, to: .it) == "Informazioni su Lunar Debug")
        #expect(NativeMenuLocalizer.localizedTitle(for: "Hide Lunar Debug", appName: appName, to: .it) == "Nascondi Lunar Debug")
        #expect(NativeMenuLocalizer.localizedTitle(for: "Quit Lunar Debug", appName: appName, to: .it) == "Esci da Lunar Debug")
        #expect(NativeMenuLocalizer.localizedTitle(for: "Lunar Debug Help", appName: appName, to: .it) == "Aiuto Lunar Debug")
        #expect(NativeMenuLocalizer.localizedTitle(for: "Informazioni su Lunar Debug", appName: appName, to: .en) == "About Lunar Debug")
        #expect(NativeMenuLocalizer.localizedTitle(for: "Esci da Lunar Debug", appName: appName, to: .en) == "Quit Lunar Debug")

        // Ellipsis variants & dynamic Undo/Redo prefixes
        #expect(NativeMenuLocalizer.localizedTitle(for: "Settings…", appName: appName, to: .it) == "Impostazioni…")
        #expect(NativeMenuLocalizer.localizedTitle(for: "Settings...", appName: appName, to: .it) == "Impostazioni…")
        #expect(NativeMenuLocalizer.localizedTitle(for: "Impostazioni…", appName: appName, to: .en) == "Settings…")
        #expect(NativeMenuLocalizer.localizedTitle(for: "Undo Typing", appName: appName, to: .it) == "Annulla Typing")
        #expect(NativeMenuLocalizer.localizedTitle(for: "Annulla Typing", appName: appName, to: .en) == "Undo Typing")
    }

    @Test("L10n resolves locale identifiers cleanly")
    func localeIdentifiers() {
        #expect(L10n(.it).locale.identifier == "it")
        #expect(L10n(.en).locale.identifier == "en")
    }

    @Test("L10n covers card creation, inspector, transfer, analytics, import/export, and grapher in Italian and English")
    func fullItalianAndEnglishCoverage() {
        let it = L10n(.it)
        let en = L10n(.en)

        // Card editor & preview
        #expect(it.previewLabel == "Anteprima")
        #expect(en.previewLabel == "Preview")
        #expect(it.tagsField == "Etichette")
        #expect(en.tagsField == "Tags")
        #expect(it.progressiveLayersHeading == "Passaggi progressivi")
        #expect(en.progressiveLayersHeading == "Progressive Layers")
        #expect(it.noChaptersYet == "Nessun capitolo")
        #expect(en.noChaptersYet == "No chapters yet")
        #expect(!en.deleteNonEmptyChapterMessage(title: "Algebra", count: 2).localizedCaseInsensitiveContains("General"))
        #expect(!it.deleteNonEmptyChapterMessage(title: "Algebra", count: 2).localizedCaseInsensitiveContains("Generale"))
        #expect(it.selectedCount(1) == "1 selezionata")
        #expect(it.selectedCount(3) == "3 selezionate")

        // Interval formatting
        #expect(it.formatIntervalDays(0) == "< 1g")
        #expect(it.formatIntervalDays(1) == "1g")
        #expect(it.formatIntervalDays(6) == "6g")
        #expect(it.formatIntervalDays(30) == "1 mese")
        #expect(it.formatIntervalDays(60) == "2 mesi")
        #expect(it.formatIntervalDays(365) == "1 anno")
        #expect(it.formatIntervalDays(730) == "2 anni")
        #expect(en.formatIntervalDays(1) == "1d")
        #expect(en.formatIntervalDays(30) == "1mo")
        #expect(en.formatIntervalDays(365) == "1y")

        // MathSymbolCatalog localization & bilingual search
        #expect(MathSymbolCategory.calculus.label(in: it) == "Analisi")
        #expect(MathSymbolCategory.calculus.label(in: en) == "Calculus")
        #expect(MathSymbolCategory.relations.label(in: it) == "Relazioni")
        #expect(MathSymbolCategory.relations.label(in: en) == "Relations")
        #expect(MathSymbolCategory.arrows.label(in: it) == "Frecce")
        #expect(MathSymbolCategory.arrows.label(in: en) == "Arrows")
        #expect(MathSymbolCategory.logic.label(in: it) == "Logica")
        #expect(MathSymbolCategory.logic.label(in: en) == "Logic")
        #expect(MathSymbolCategory.sets.label(in: it) == "Insiemi")
        #expect(MathSymbolCategory.sets.label(in: en) == "Sets")
        #expect(MathSymbolCategory.matrices.label(in: it) == "Matrici")
        #expect(MathSymbolCategory.matrices.label(in: en) == "Matrices")
        #expect(MathSymbolCategory.greek.label(in: it) == "Greco")
        #expect(MathSymbolCategory.greek.label(in: en) == "Greek")
        #expect(MathSymbolCategory.operators.label(in: it) == "Operatori")
        #expect(MathSymbolCategory.operators.label(in: en) == "Operators")
        let italianIntegral = MathSymbolCatalog.filter(category: .calculus, query: "integrale")
        #expect(italianIntegral.count == 5)
        #expect(italianIntegral.first?.localizedName(in: it).contains("Integrale") == true)
        #expect(MathSymbolCatalog.filter(category: .calculus, query: "integral").count == 5)
        #expect(MathSymbolCatalog.filter(category: .relations, query: "maggiore").count == 3)

        // Analytics & Grapher enums
        #expect(CardInspectorFilter.all.label(in: it) == "Tutte")
        #expect(CardInspectorFilter.due.label(in: it) == "In scadenza")
        #expect(CardInspectorFilter.lowEase.label(in: it) == "Bassa facilità")
        #expect(CardInspectorFilter.lowEase.label(in: en) == "Low Ease")

        #expect(GraphPointKind.xIntercept.label(in: it) == "Intercetta x")
        #expect(GraphPointKind.yIntercept.label(in: it) == "Intercetta y")
        #expect(GraphPointKind.intersection.label(in: it) == "Intersezione")
        #expect(GraphPointKind.intersection.label(in: en) == "Intersection")

        // Transfer, Inspector, Import/Export & Grapher UI
        #expect(it.moveCardsTitle(1) == "Sposta scheda")
        #expect(it.moveCardsTitle(4) == "Sposta 4 schede")
        #expect(it.schedulingHeading == "Programmazione")
        #expect(it.dailyActivityTitle == "Attività giornaliera")
        #expect(it.skipDuplicateCards == "Salta schede duplicate")
        #expect(it.equationsHeading == "Equazioni")
        #expect(it.paletteConstants == "Costanti")
    }
}

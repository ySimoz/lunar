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
}

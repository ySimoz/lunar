import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Standard 4-tab macOS `Settings` window (`⌘,`) backed by the embedded Rust SQLite core.
public struct SettingsView: View {
    @Bindable var libraryVM: LibraryViewModel
    public let isCoreReady: Bool

    @AppStorage("lunar.showPomodoroInMenuBar") private var showPomodoroInMenuBar: Bool = true
    @State private var draft: UserPreferences = UserPreferences()
    @State private var didLoadDraft = false
    @State private var isBackingUp = false
    @State private var isRestoring = false
    @State private var pendingRestoreData: Data?
    @State private var pendingRestoreFilename: String = ""
    @State private var isConfirmingRestore = false
    @State private var backupStatusMessage: String?
    @State private var backupErrorMessage: String?

    @Environment(\.colorScheme) private var colorScheme

    public init(libraryVM: LibraryViewModel, isCoreReady: Bool) {
        self.libraryVM = libraryVM
        self.isCoreReady = isCoreReady
    }

    public var body: some View {
        let l10n = libraryVM.l10n

        TabView {
            appearanceTab(l10n: l10n)
                .tabItem {
                    Label(l10n.settingsAppearance, systemImage: "circle.lefthalf.filled")
                }

            typographyTab(l10n: l10n)
                .tabItem {
                    Label(l10n.settingsTypography, systemImage: "textformat")
                }

            studyTab(l10n: l10n)
                .tabItem {
                    Label(l10n.settingsStudy, systemImage: "slider.horizontal.3")
                }

            dataTab(l10n: l10n)
                .tabItem {
                    Label(l10n.settingsData, systemImage: "internaldrive")
                }
        }
        .frame(width: 520, height: 410)
        .alert(l10n.restoreConfirmTitle, isPresented: $isConfirmingRestore) {
            Button(l10n.restoreBackup, role: .destructive) {
                confirmRestoreBackup()
            }
            Button(l10n.cancel, role: .cancel) {
                pendingRestoreData = nil
                pendingRestoreFilename = ""
            }
        } message: {
            Text(pendingRestoreFilename)
        }
        .onAppear {
            draft = libraryVM.preferences
            didLoadDraft = true
        }
        .onChange(of: libraryVM.preferences) { _, latest in
            if draft != latest {
                draft = latest
            }
        }
        .onChange(of: draft) { _, newValue in
            guard didLoadDraft else { return }
            NSApplication.shared.appearance = SettingsViewModel.resolvedAppearance(for: newValue.colorMode)
            Task {
                await libraryVM.updatePreferences(newValue)
            }
        }
    }

    // MARK: - Appearance Tab

    private func appearanceTab(l10n: L10n) -> some View {
        let currentLang = draft.appLanguage

        return Form {
            LabeledContent(l10n.colorModeLabel) {
                LunarSegmentedControl(
                    selection: $draft.colorMode,
                    options: [
                        ("", l10n.colorModeSystem),
                        ("light", l10n.colorModeLight),
                        ("dark", l10n.colorModeDark)
                    ]
                )
            }

            LabeledContent(l10n.languageLabel) {
                LunarSegmentedControl(
                    selection: Binding(
                        get: { draft.appLanguage },
                        set: { draft.language = $0.rawValue }
                    ),
                    options: AppLanguage.allCases.map { ($0, $0.label(in: currentLang)) }
                )
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Typography Tab

    private func typographyTab(l10n: L10n) -> some View {
        Form {
            LabeledContent(l10n.cardFontLabel) {
                LunarMenuPicker(
                    selection: $draft.fontFamily,
                    options: [
                        ("new-york", "New York (18px)"),
                        ("literata", "Literata"),
                        ("stix", "STIX Two Text"),
                        ("sans", "SF Pro"),
                        ("mono", "SF Mono")
                    ]
                )
            }

            LabeledContent(l10n.fontSizeLabel) {
                LunarSegmentedControl(
                    selection: $draft.fontSize,
                    options: [
                        ("sm", l10n.isItalian ? "Piccolo" : "Small"),
                        ("base", "Base (18px)"),
                        ("lg", l10n.isItalian ? "Grande" : "Large")
                    ]
                )
            }

            VStack(alignment: .leading, spacing: LunarTokens.space2) {
                Text(l10n.previewLabel)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                MathView(
                    content: l10n.isItalian
                        ? "Art. 1321 c.c. — Il contratto è l’accordo tra due o più parti, o $\\int_a^b f'(x)\\,dx = f(b) - f(a)$."
                        : "Offer + acceptance creates a binding bilateral contract, or $\\int_a^b f'(x)\\,dx = f(b) - f(a)$.",
                    fontFamily: draft.fontFamily,
                    fontSize: draft.fontSize,
                    compact: true,
                    minHeight: 74,
                    maxHeight: 110
                )
                .padding(LunarTokens.space3)
                .lunarSurfaceCard(cornerRadius: LunarTokens.controlRadius)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Study Tab

    private func studyTab(l10n: L10n) -> some View {
        Form {
            Toggle(l10n.soundEffectsLabel, isOn: $draft.soundEnabled)
                .toggleStyle(MonochromeGlassToggleStyle())

            LabeledContent(l10n.soundPreviewLabel) {
                HStack(spacing: LunarTokens.space2) {
                    soundPreviewButton(l10n.cueFlipLabel, cue: .flip)
                    soundPreviewButton(l10n.cueCorrectLabel, cue: .correct)
                    soundPreviewButton(l10n.cueWrongLabel, cue: .wrong)
                    soundPreviewButton(l10n.cueChimeLabel, cue: .chime)
                }
            }
            .disabled(!draft.soundEnabled)
            .opacity(draft.soundEnabled ? 1.0 : 0.45)

            Toggle(l10n.hapticsLabel, isOn: $draft.hapticsEnabled)
                .toggleStyle(MonochromeGlassToggleStyle())

            Toggle(l10n.autoRevealStepsLabel, isOn: $draft.autoRevealSteps)
                .toggleStyle(MonochromeGlassToggleStyle())

            Toggle(l10n.menuBarTimerLabel, isOn: $showPomodoroInMenuBar)
                .toggleStyle(MonochromeGlassToggleStyle())
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Data Tab

    private func dataTab(l10n: L10n) -> some View {
        Form {
            LabeledContent(l10n.coreEngineLabel) {
                HStack(spacing: LunarTokens.space2) {
                    Text(isCoreReady ? l10n.coreEngineReady : l10n.coreEngineUnavailable)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
            }

            LabeledContent(l10n.sectionLibrary) {
                Text("\(libraryVM.decks.count) · \(l10n.cardsCount(libraryVM.totalCards))")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            LabeledContent(l10n.exportAction) {
                Button(l10n.exportAction) {
                    libraryVM.requestedImportExportDeckId = nil
                    libraryVM.requestedImportExportTab = .export
                }
                .buttonStyle(LunarGlassButtonStyle(compact: true))
                .disabled(!isCoreReady || libraryVM.decks.isEmpty)
            }

            LabeledContent(l10n.settingsData) {
                HStack(spacing: LunarTokens.space2) {
                    Button {
                        exportDatabaseBackup()
                    } label: {
                        if isBackingUp {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text(l10n.exportBackup)
                        }
                    }
                    .buttonStyle(LunarGlassButtonStyle(compact: true))
                    .disabled(!isCoreReady || isBackingUp || isRestoring)

                    Button(l10n.restoreBackup) {
                        pickBackupForRestore()
                    }
                    .buttonStyle(LunarGlassButtonStyle(compact: true))
                    .disabled(!isCoreReady || isBackingUp || isRestoring)
                }
            }

            if let error = backupErrorMessage {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
            } else if let status = backupStatusMessage {
                Text(status)
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private func exportDatabaseBackup() {
        backupErrorMessage = nil
        backupStatusMessage = nil

        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "db") ?? .data]
        panel.canCreateDirectories = true
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        panel.nameFieldStringValue = "lunar-backup-\(dateFormatter.string(from: Date())).db"

        Task {
            let response = await panel.begin()
            guard response == .OK, let destinationURL = panel.url else { return }
            isBackingUp = true
            defer { isBackingUp = false }
            do {
                let data = try await libraryVM.exportBackup()
                try data.write(to: destinationURL, options: .atomic)
                backupStatusMessage = "\(destinationURL.lastPathComponent)"
            } catch {
                backupErrorMessage = error.localizedDescription
            }
        }
    }

    private func pickBackupForRestore() {
        backupErrorMessage = nil
        backupStatusMessage = nil

        let panel = NSOpenPanel()
        panel.allowedContentTypes = [
            UTType(filenameExtension: "db") ?? .data,
            UTType(filenameExtension: "sqlite") ?? .data,
            UTType(filenameExtension: "sqlite3") ?? .data
        ]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true

        Task {
            let response = await panel.begin()
            guard response == .OK, let sourceURL = panel.url else { return }
            do {
                let accessed = sourceURL.startAccessingSecurityScopedResource()
                defer {
                    if accessed { sourceURL.stopAccessingSecurityScopedResource() }
                }
                let data = try Data(contentsOf: sourceURL)
                pendingRestoreData = data
                pendingRestoreFilename = sourceURL.lastPathComponent
                isConfirmingRestore = true
            } catch {
                backupErrorMessage = error.localizedDescription
            }
        }
    }

    private func confirmRestoreBackup() {
        guard let data = pendingRestoreData else { return }
        pendingRestoreData = nil
        isRestoring = true
        backupErrorMessage = nil
        backupStatusMessage = nil

        Task {
            defer { isRestoring = false }
            do {
                let counts = try await libraryVM.restoreBackup(data)
                backupStatusMessage = "\(counts.decks) · \(counts.cards)"
            } catch {
                backupErrorMessage = error.localizedDescription
            }
        }
    }

    private func soundPreviewButton(_ title: String, cue: AudioCue) -> some View {
        Button(title) {
            AudioCueManager.shared.play(cue, enabled: true)
        }
        .buttonStyle(LunarGhostButtonStyle())
    }
}

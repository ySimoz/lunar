import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Native `FileDocument` wrapper used by `.fileExporter` to save exported decks.
public struct ExportDocument: FileDocument, Sendable {
    public static var readableContentTypes: [UTType] {
        [IOFormat.markdown.contentType, .plainText, .commaSeparatedText, .tabSeparatedText, .json]
    }

    public var text: String

    public init(text: String = "") {
        self.text = text
    }

    public init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let decoded = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.text = decoded
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

/// Modal sheet for either exporting a deck (`Markdown`, `Anki TSV`, `CSV`, `JSON`)
/// or importing cards into an existing or new deck, strictly scoped to the triggered mode.
public struct ImportExportSheet: View {
    @State private var vm: ImportExportViewModel
    @State private var isShowingFileImporter = false
    @State private var copyResetTask: Task<Void, Never>?

    public let l10n: L10n
    public let onImportComplete: @MainActor (ImportResult) async -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    public init(
        decks: [Deck],
        initialDeckId: String? = nil,
        lockedDeckId: String? = nil,
        initialTab: ImportExportTab = .export,
        client: (any CoreClientProtocol)?,
        l10n: L10n = L10n(.en),
        onImportComplete: @escaping @MainActor (ImportResult) async -> Void
    ) {
        _vm = State(initialValue: ImportExportViewModel(
            decks: decks,
            initialDeckId: initialDeckId,
            lockedDeckId: lockedDeckId,
            initialTab: initialTab,
            client: client
        ))
        self.l10n = l10n
        self.onImportComplete = onImportComplete
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            Group {
                switch vm.activeTab {
                case .export:
                    exportTab
                case .import:
                    importTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 640, height: 560)
        .task(id: "\(vm.lockedDeckId ?? vm.exportDeckId)-\(vm.exportFormat.rawValue)") {
            guard vm.activeTab == .export else { return }
            await vm.loadExportPreview()
        }
        .fileImporter(
            isPresented: $isShowingFileImporter,
            allowedContentTypes: vm.importFormat.allowedImportContentTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                do {
                    try vm.loadImportedFile(from: url)
                } catch {
                    vm.importError = error.localizedDescription
                }
            case .failure(let error):
                vm.importError = error.localizedDescription
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack {
            HStack(spacing: LunarTokens.space2) {
                Text(vm.activeTab == .export ? l10n.exportAction : l10n.importAction)
                    .font(.system(size: 16, weight: .semibold))

                if let lockedDeck = vm.lockedDeck {
                    Text("·")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(lockedDeck.title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button(l10n.done) { dismiss() }
                .buttonStyle(LunarGlassButtonStyle())
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, LunarTokens.space5)
        .padding(.vertical, LunarTokens.space4)
    }

    // MARK: - Export Tab

    private var exportTab: some View {
        VStack(alignment: .leading, spacing: LunarTokens.space4) {
            HStack(spacing: LunarTokens.space4) {
                if !vm.isDeckLocked {
                    HStack(spacing: LunarTokens.space2) {
                        Text(l10n.deckField)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        LunarMenuPicker(
                            selection: $vm.exportDeckId,
                            options: vm.decks.map { ($0.id, $0.title) }
                        )
                    }

                    Spacer()
                }

                HStack(spacing: LunarTokens.space2) {
                    Text(l10n.formatField)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    LunarMenuPicker(
                        selection: $vm.exportFormat,
                        options: IOFormat.exportCases.map { ($0, $0.displayName) }
                    )
                }

                if vm.isDeckLocked {
                    Spacer()
                }
            }

            if let error = vm.exportError {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
            }

            Group {
                if vm.decks.isEmpty {
                    ContentUnavailableView(
                        l10n.noDecksToExportTitle,
                        systemImage: "square.stack.3d.up",
                        description: Text(l10n.noDecksToExportDescription)
                    )
                } else if vm.isExporting {
                    ProgressView(l10n.preparingExport)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let result = vm.exportResult {
                    ScrollView {
                        Text(result.content)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(LunarTokens.space4)
                    }
                    .lunarSurfaceCard(cornerRadius: LunarTokens.cardRadius)
                } else {
                    ContentUnavailableView(
                        l10n.previewUnavailableTitle,
                        systemImage: "doc.text",
                        description: Text(l10n.previewUnavailableDescription)
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: LunarTokens.space3) {
                if let result = vm.exportResult {
                    Text(result.filename)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    copyExportToPasteboard()
                } label: {
                    Label(
                        vm.didCopyExport ? l10n.copiedAction : l10n.copyAction,
                        systemImage: vm.didCopyExport ? "checkmark" : "doc.on.doc"
                    )
                }
                .buttonStyle(LunarGlassButtonStyle())
                .disabled(vm.exportResult == nil)

                Button(l10n.save) {
                    saveExportToDisk()
                }
                .buttonStyle(LunarPrimaryButtonStyle())
                .disabled(vm.exportResult == nil)
            }
        }
        .padding(LunarTokens.space5)
    }

    // MARK: - Import Tab

    private var importTab: some View {
        VStack(alignment: .leading, spacing: LunarTokens.space4) {
            importHeaderControls

            if vm.importFormat == .apkg {
                apkgImportBody
            } else {
                importTextEditorBody
            }

            importStatusLine
            importFooterBar
        }
        .padding(LunarTokens.space5)
    }

    private var importHeaderControls: some View {
        VStack(spacing: LunarTokens.space3) {
            HStack(spacing: LunarTokens.space4) {
                if !vm.isDeckLocked {
                    HStack(spacing: LunarTokens.space2) {
                        Text(l10n.deckField)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        LunarMenuPicker(
                            selection: $vm.importTarget,
                            options: [(ImportTargetSelection.newDeck, l10n.newDeck)]
                                + vm.decks.map { (ImportTargetSelection.existing($0.id), $0.title) }
                        )
                    }

                    Spacer()
                }

                HStack(spacing: LunarTokens.space2) {
                    Text(l10n.formatField)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    LunarMenuPicker(
                        selection: $vm.importFormat,
                        options: IOFormat.importCases.map { ($0, $0.displayName) }
                    )
                }

                if vm.isDeckLocked {
                    Spacer()
                }
            }

            if !vm.isDeckLocked, case .newDeck = vm.importTarget {
                HStack(spacing: LunarTokens.space4) {
                    TextField(
                        "",
                        text: $vm.newDeckTitle,
                        prompt: Text(l10n.deckTitleField)
                    )
                    .accessibilityLabel(l10n.deckTitleField)
                    .textFieldStyle(.roundedBorder)

                    if vm.importFormat != .apkg {
                        let existingSubjects = existingImportSubjects
                        HStack(spacing: LunarTokens.space2) {
                            TextField(l10n.subjectField, text: $vm.newDeckCategory, prompt: Text(l10n.subjectPrompt))
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 140)
                            if !existingSubjects.isEmpty {
                                Menu {
                                    ForEach(existingSubjects, id: \.self) { subject in
                                        Button(l10n.subjectDisplay(subject)) {
                                            vm.newDeckCategory = subject
                                        }
                                    }
                                } label: {
                                    Text(l10n.subjectDisplay(vm.newDeckCategory))
                                        .font(.system(size: 12))
                                }
                                .buttonStyle(LunarGlassButtonStyle(compact: true))
                            }
                        }
                    }
                }
            }

            if vm.importFormat != .apkg {
                TextField("", text: $vm.targetTopic, prompt: Text(l10n.chapterField))
                    .accessibilityLabel(l10n.targetChapterField)
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    private var importTextEditorBody: some View {
        VStack(alignment: .leading, spacing: LunarTokens.space3) {
            HStack {
                Text(l10n.contentHeading)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(l10n.chooseFileAction) {
                    isShowingFileImporter = true
                }
                .buttonStyle(LunarGlassButtonStyle(compact: true))
            }

            TextEditor(text: $vm.importContent)
                .font(.system(size: 12, design: .monospaced))
                .padding(LunarTokens.space2)
                .lunarSurfaceCard(cornerRadius: LunarTokens.cardRadius)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var importStatusLine: some View {
        if let error = vm.importError {
            Text(error)
                .font(.system(size: 12))
                .foregroundStyle(.red)
        } else if let result = vm.lastImportResult {
            Text(l10n.importedCardsSummary(count: result.importedCount, deckTitle: result.deck.title))
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(LunarTokens.accent(colorScheme))
        }
    }

    private var importFooterBar: some View {
        HStack {
            Spacer()
            Button {
                Task {
                    if let result = await vm.performImport() {
                        await onImportComplete(result)
                    }
                }
            } label: {
                if vm.isImporting {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Text(l10n.importAction)
                }
            }
            .buttonStyle(LunarPrimaryButtonStyle())
            .disabled(!vm.canImport || vm.isImporting)
        }
    }

    private var apkgImportBody: some View {
        VStack(alignment: .leading, spacing: LunarTokens.space3) {
            HStack {
                Text(l10n.ankiPackageHeading)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(l10n.chooseApkgFileAction) {
                    isShowingFileImporter = true
                }
                .buttonStyle(LunarGlassButtonStyle(compact: true))
            }

            VStack(spacing: LunarTokens.space3) {
                Image(systemName: "archivebox")
                    .font(.system(size: 24, weight: .regular))
                    .foregroundStyle(.secondary)

                if let data = vm.importAPKGData, !data.isEmpty {
                    Text(vm.importFilename ?? "deck.apkg")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))
                        .font(.system(size: 12, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                } else {
                    Text(l10n.noApkgSelected)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(LunarTokens.space5)
            .lunarSurfaceCard(cornerRadius: LunarTokens.cardRadius)

            Toggle(l10n.skipDuplicateCards, isOn: $vm.skipDuplicates)
                .toggleStyle(MonochromeGlassToggleStyle())
        }
    }

    private var existingImportSubjects: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for deck in vm.decks {
            let trimmed = deck.category.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = LibraryViewModel.subjectKey(for: trimmed)
            let canonical = key == "general" ? "General" : trimmed
            if seen.insert(key).inserted {
                result.append(canonical)
            }
        }
        return result
    }

    private func saveExportToDisk() {
        guard let result = vm.exportResult else { return }
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.allowedContentTypes = vm.exportFormat.allowedExportContentTypes
        panel.nameFieldStringValue = result.filename
        panel.isExtensionHidden = false

        Task {
            let response = await panel.begin()
            guard response == .OK, let destinationURL = panel.url else { return }
            do {
                try Data(result.content.utf8).write(to: destinationURL, options: .atomic)
                vm.exportError = nil
            } catch {
                vm.exportError = error.localizedDescription
            }
        }
    }

    private func copyExportToPasteboard() {
        guard let content = vm.exportResult?.content else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(content, forType: .string)
        vm.didCopyExport = true
        copyResetTask?.cancel()
        copyResetTask = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled {
                vm.didCopyExport = false
            }
        }
    }
}

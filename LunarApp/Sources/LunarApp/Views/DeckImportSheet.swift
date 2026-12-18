import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Presents a native Finder file picker filtered to a single `IOFormat`.
@MainActor
public enum DeckImportFilePicker {
    public static func chooseFile(
        for format: IOFormat,
        l10n: L10n,
        completion: @escaping @MainActor (URL?) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = format.allowedImportContentTypes
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.prompt = l10n.chooseAction

        let handler: (NSApplication.ModalResponse) -> Void = { response in
            let url = response == .OK ? panel.url : nil
            Task { @MainActor in
                completion(url)
            }
        }

        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            panel.beginSheetModal(for: window, completionHandler: handler)
        } else {
            panel.begin(completionHandler: handler)
        }
    }
}

/// Focused sheet for inspecting an analyzed import file and creating a new deck.
public struct DeckImportSheet: View {
    @State private var vm: DeckImportViewModel
    @FocusState private var isTitleFocused: Bool

    public let initialFileURL: URL
    public let l10n: L10n
    public let onImportComplete: @MainActor (ImportResult) async -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    public init(
        format: IOFormat,
        fileURL: URL,
        existingSubjects: [String] = [],
        client: (any CoreClientProtocol)?,
        l10n: L10n = L10n(.en),
        onImportComplete: @escaping @MainActor (ImportResult) async -> Void
    ) {
        self.initialFileURL = fileURL
        self.l10n = l10n
        self.onImportComplete = onImportComplete
        _vm = State(initialValue: DeckImportViewModel(
            format: format,
            fileURL: fileURL,
            existingSubjects: existingSubjects,
            client: client
        ))
    }

    private var selectableSubjects: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in vm.existingSubjects {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = LibraryViewModel.subjectKey(for: trimmed)
            let canonical = key == "general" ? "General" : trimmed
            if seen.insert(key).inserted {
                result.append(canonical)
            }
        }
        return result
    }

    private func isSubjectSelected(_ item: String) -> Bool {
        let trimmed = vm.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return LibraryViewModel.subjectKey(for: trimmed) == LibraryViewModel.subjectKey(for: item)
    }

    public var body: some View {
        let p = LunarPalette(for: colorScheme)

        VStack(spacing: 0) {
            headerBar(palette: p)
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: LunarTokens.space4) {
                    selectedFileBar(palette: p)
                    analysisCard(palette: p)

                    if vm.preview != nil {
                        deckNameSection(palette: p)
                        subjectSection(palette: p)

                        if vm.format == .apkg {
                            Toggle(l10n.skipDuplicateCards, isOn: $vm.skipDuplicates)
                                .toggleStyle(MonochromeGlassToggleStyle(compact: true))
                        }
                    }

                    if let importError = vm.importError {
                        Text(importError)
                            .font(.system(size: 12))
                            .foregroundStyle(.red)
                    }
                }
                .padding(LunarTokens.space5)
            }

            Divider()
            footerBar
        }
        .frame(width: 480, height: 472)
        .task {
            await vm.loadAndAnalyze(from: initialFileURL)
            if vm.preview != nil {
                isTitleFocused = true
            }
        }
    }

    private func headerBar(palette p: LunarPalette) -> some View {
        HStack {
            Text(l10n.importDeckTitle)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(p.textPrimary)

            Spacer()

            Text(vm.format.displayName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(p.textMuted)
        }
        .padding(.horizontal, LunarTokens.space5)
        .padding(.vertical, LunarTokens.space4)
    }

    private func selectedFileBar(palette p: LunarPalette) -> some View {
        let shape = RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous)

        return HStack(spacing: LunarTokens.space3) {
            Image(systemName: vm.format.menuIconName)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(p.textSecondary)

            VStack(alignment: .leading, spacing: 2) {
                Text(vm.filename)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(p.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if vm.fileByteCount > 0 {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(vm.fileByteCount), countStyle: .file))
                        .font(.system(size: 11, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(p.textMuted)
                }
            }

            Spacer(minLength: LunarTokens.space2)

            Button(l10n.changeFileAction) {
                DeckImportFilePicker.chooseFile(for: vm.format, l10n: l10n) { url in
                    guard let url else { return }
                    Task {
                        await vm.loadAndAnalyze(from: url)
                    }
                }
            }
            .buttonStyle(LunarGlassButtonStyle(compact: true))
            .disabled(vm.isAnalyzing || vm.isImporting)
        }
        .padding(.horizontal, LunarTokens.space3)
        .padding(.vertical, LunarTokens.space2 + 2)
        .background(p.surface, in: shape)
        .overlay {
            shape.strokeBorder(p.hairline, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private func analysisCard(palette p: LunarPalette) -> some View {
        Group {
            if vm.isAnalyzing {
                HStack(spacing: LunarTokens.space3) {
                    ProgressView()
                        .controlSize(.small)
                    Text(l10n.analyzingFile)
                        .font(.system(size: 13))
                        .foregroundStyle(p.textSecondary)
                }
                .frame(maxWidth: .infinity, minHeight: 88)
            } else if let error = vm.analysisError {
                HStack(alignment: .top, spacing: LunarTokens.space3) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.red)
                        .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(l10n.invalidImportFileTitle)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(p.textPrimary)

                        Text(error)
                            .font(.system(size: 12))
                            .foregroundStyle(p.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(LunarTokens.space4)
            } else if let preview = vm.preview {
                VStack(alignment: .leading, spacing: LunarTokens.space3) {
                    HStack(spacing: LunarTokens.space5) {
                        statCell(label: l10n.statCards, value: "\(vm.effectiveCardCount)", palette: p)
                        verticalHairline(palette: p)
                        statCell(label: l10n.statChapters, value: "\(preview.chapters.count)", palette: p)

                        if vm.format == .apkg && preview.duplicateCount > 0 {
                            verticalHairline(palette: p)
                            statCell(label: l10n.statDuplicates, value: "\(preview.duplicateCount)", palette: p)
                        } else if preview.layeredCardCount > 0 {
                            verticalHairline(palette: p)
                            statCell(label: l10n.statHintSteps, value: "\(preview.layeredCardCount)", palette: p)
                        }

                        Spacer(minLength: 0)
                    }

                    if !preview.chapters.isEmpty {
                        Rectangle()
                            .fill(p.hairline)
                            .frame(height: 1)

                        let visibleChapters = Array(preview.chapters.prefix(12))
                        let remainingCount = preview.chapters.count - visibleChapters.count

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: LunarTokens.space2) {
                                ForEach(visibleChapters, id: \.self) { chapter in
                                    Text(chapter)
                                        .font(.system(size: 12))
                                        .foregroundStyle(p.textSecondary)
                                        .lineLimit(1)
                                        .padding(.horizontal, LunarTokens.space2)
                                        .padding(.vertical, 4)
                                        .background(
                                            p.raised,
                                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        )
                                }

                                if remainingCount > 0 {
                                    Text(l10n.moreChaptersCount(remainingCount))
                                        .font(.system(size: 12))
                                        .monospacedDigit()
                                        .foregroundStyle(p.textMuted)
                                        .padding(.horizontal, LunarTokens.space1)
                                }
                            }
                        }
                    }
                }
                .padding(LunarTokens.space4)
            }
        }
        .lunarSurfaceCard(cornerRadius: LunarTokens.cardRadius)
    }

    private func statCell(label: String, value: String, palette p: LunarPalette) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(p.textMuted)
            Text(value)
                .font(.system(size: 20, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(p.textPrimary)
        }
    }

    private func verticalHairline(palette p: LunarPalette) -> some View {
        Rectangle()
            .fill(p.hairline)
            .frame(width: 1, height: 28)
    }

    private func deckNameSection(palette p: LunarPalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(l10n.deckNameField)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(p.textSecondary)

                Spacer()

                if vm.isUsingSuggestedTitle {
                    Text(vm.isTitleDetectedFromFile ? l10n.detectedFromFile : l10n.fromFilename)
                        .font(.system(size: 11))
                        .foregroundStyle(p.textMuted)
                }
            }

            TextField("", text: $vm.deckTitle, prompt: Text(l10n.deckTitlePlaceholder))
                .textFieldStyle(.roundedBorder)
                .focused($isTitleFocused)
                .onSubmit {
                    submitImport()
                }
        }
    }

    private func subjectSection(palette p: LunarPalette) -> some View {
        VStack(alignment: .leading, spacing: LunarTokens.space2) {
            Text(l10n.subjectField)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(p.textSecondary)

            TextField("", text: $vm.subject, prompt: Text(l10n.subjectPlaceholder))
                .textFieldStyle(.roundedBorder)

            if !selectableSubjects.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: LunarTokens.space2) {
                        ForEach(selectableSubjects, id: \.self) { item in
                            let selected = isSubjectSelected(item)
                            let label = l10n.subjectDisplay(item)
                            Button {
                                vm.subject = LibraryViewModel.subjectKey(for: item) == "general"
                                    ? l10n.defaultSubjectName
                                    : item
                            } label: {
                                Text(label)
                                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? p.primaryButtonInk : p.textSecondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(
                                        selected ? p.primaryButtonFill : p.raised,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                                    .overlay {
                                        if !selected {
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .strokeBorder(p.hairline, lineWidth: 1)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var footerBar: some View {
        HStack(spacing: LunarTokens.space3) {
            Spacer()

            Button(l10n.cancel) {
                dismiss()
            }
            .buttonStyle(LunarGlassButtonStyle())
            .keyboardShortcut(.cancelAction)

            Button {
                submitImport()
            } label: {
                if vm.isImporting {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Text(l10n.importDeckAction)
                }
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(LunarPrimaryButtonStyle())
            .disabled(!vm.canImport)
        }
        .padding(.horizontal, LunarTokens.space5)
        .padding(.vertical, LunarTokens.space4)
    }

    private func submitImport() {
        guard vm.canImport else { return }
        Task {
            if let result = await vm.performImport() {
                await onImportComplete(result)
                dismiss()
            }
        }
    }
}

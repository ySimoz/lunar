import AppKit
import SwiftUI

/// Split-view modal sheet for creating or editing a multi-layer `Flashcard`.
/// Left pane: non-scrolling 2-tab flex editor (`Prompt & Answer` | `Layers & Notes`) with `⌘K` symbol popover.
/// Right pane: single live KaTeX `MathView` preview with zero per-section WebKit scrollbars.
public struct CardEditorSheet: View {
    public enum ActiveField: Hashable {
        case front
        case back
        case explanation
        case layerContent(String)

        func displayName(in l10n: L10n) -> String {
            switch self {
            case .front: l10n.fieldFrontShort
            case .back: l10n.fieldBackShort
            case .explanation: l10n.fieldNotesShort
            case .layerContent: l10n.fieldLayerShort
            }
        }

        var displayName: String {
            displayName(in: L10n(.en))
        }
    }

    private enum EditorTab: CaseIterable, Identifiable {
        case promptAndAnswer
        case layersAndNotes

        var id: Self { self }

        func title(in l10n: L10n) -> String {
            switch self {
            case .promptAndAnswer:
                l10n.isItalian ? "Domanda e risposta" : "Prompt & Answer"
            case .layersAndNotes:
                l10n.isItalian ? "Passaggi e note" : "Layers & Notes"
            }
        }
    }

    public let deck: Deck
    public let availableDecks: [Deck]
    public let existingCard: Flashcard?
    public let fontFamily: String
    public let fontSize: String
    public let l10n: L10n
    public let onSave: (Flashcard) -> Void

    @State private var selectedDeckId: String
    @State private var topic: String
    @State private var cardType: String
    @State private var difficulty: Difficulty
    @State private var front: String
    @State private var back: String
    @State private var layers: [CardLayer]
    @State private var explanation: String
    @State private var tagsText: String

    @State private var activeTab: EditorTab = .promptAndAnswer
    @FocusState private var focusedField: ActiveField?
    @State private var lastActiveField: ActiveField = .front
    @State private var showSymbolPopover = false
    @State private var clipboardNotice: String?
    @State private var clipboardNoticeTask: Task<Void, Never>?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    public init(
        deck: Deck,
        availableDecks: [Deck] = [],
        existingCard: Flashcard? = nil,
        initialTopic: String? = nil,
        initialCardType: String? = nil,
        initialFront: String = "",
        initialBack: String = "",
        initialExplanation: String = "",
        initialTags: [String] = [],
        fontFamily: String = "new-york",
        fontSize: String = "base",
        l10n: L10n = L10n(.en),
        onSave: @escaping (Flashcard) -> Void
    ) {
        self.deck = deck
        self.availableDecks = availableDecks.isEmpty ? [deck] : availableDecks
        self.existingCard = existingCard
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.l10n = l10n
        self.onSave = onSave

        _selectedDeckId = State(initialValue: existingCard?.deckId ?? deck.id)
        let resolvedInitialTopic: String = {
            if let existing = existingCard?.topic.trimmingCharacters(in: .whitespacesAndNewlines), !existing.isEmpty {
                return existing
            }
            if let initial = initialTopic?.trimmingCharacters(in: .whitespacesAndNewlines), !initial.isEmpty {
                return initial
            }
            return deck.chapters.first ?? ""
        }()
        _topic = State(initialValue: resolvedInitialTopic)
        _cardType = State(initialValue: existingCard?.cardType ?? initialCardType ?? "")
        _difficulty = State(initialValue: existingCard?.difficulty ?? .medium)
        _front = State(initialValue: existingCard?.front ?? initialFront)
        _back = State(initialValue: existingCard?.back ?? initialBack)
        _layers = State(initialValue: existingCard?.layers ?? [])
        _explanation = State(initialValue: existingCard?.explanation ?? initialExplanation)
        _tagsText = State(initialValue: (existingCard?.tags ?? initialTags).joined(separator: ", "))
    }

    private var activeDeck: Deck {
        availableDecks.first(where: { $0.id == selectedDeckId }) ?? deck
    }

    private var canSave: Bool {
        !front.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !back.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var parsedTags: [String] {
        tagsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var combinedPreviewContent: String {
        let trimmedFront = front.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBack = back.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNotes = explanation.trimmingCharacters(in: .whitespacesAndNewlines)

        var sections: [String] = []

        if !trimmedFront.isEmpty {
            sections.append(wrapRawLatexIfNeeded(trimmedFront))
        }

        if !layers.isEmpty {
            var layerBlocks: [String] = []
            for (index, layer) in layers.enumerated() {
                let rawTitle = layer.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let stepTitle = rawTitle.isEmpty ? "\(l10n.stepPrefix) \(index + 1)" : rawTitle
                let stepBody = layer.content.trimmingCharacters(in: .whitespacesAndNewlines)
                let formattedBody = stepBody.isEmpty ? l10n.emptyStepPlaceholder : wrapRawLatexIfNeeded(stepBody)
                layerBlocks.append("**\(stepTitle)**\n\(formattedBody)")
            }
            sections.append(layerBlocks.joined(separator: "\n\n"))
        }

        if !trimmedBack.isEmpty {
            sections.append(wrapRawLatexIfNeeded(trimmedBack))
        }

        if !trimmedNotes.isEmpty {
            sections.append(wrapRawLatexIfNeeded(trimmedNotes))
        }

        return sections.joined(separator: "\n\n---\n\n")
    }

    private func wrapRawLatexIfNeeded(_ text: String) -> String {
        let candidate = MathParser.shouldAttemptRawLatex(text)
        guard candidate.candidate else { return text }
        return candidate.displayMode ? "$$\n\(text)\n$$" : "$\(text)$"
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            HSplitView {
                formPane
                    .frame(minWidth: 390, idealWidth: 460, maxWidth: .infinity, maxHeight: .infinity)

                previewPane
                    .frame(minWidth: 360, idealWidth: 500, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 880, idealWidth: 980, maxWidth: .infinity, minHeight: 600, idealHeight: 680, maxHeight: .infinity)
        .onChange(of: focusedField) { _, newFocus in
            if let newFocus {
                lastActiveField = newFocus
            }
        }
        .onChange(of: activeTab) { _, newTab in
            switch newTab {
            case .promptAndAnswer:
                if case .explanation = lastActiveField {
                    lastActiveField = .front
                } else if case .layerContent = lastActiveField {
                    lastActiveField = .front
                }
            case .layersAndNotes:
                if lastActiveField == .front || lastActiveField == .back {
                    lastActiveField = layers.first.map { .layerContent($0.id) } ?? .explanation
                }
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: LunarTokens.space3) {
            Text(existingCard == nil ? l10n.newCard : l10n.editCard)
                .font(.system(size: 16, weight: .semibold))

            Spacer()

            if let clipboardNotice {
                Text(clipboardNotice)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Button {
                pasteClipboardImageIntoActiveField()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 12, weight: .medium))
                    Text(l10n.isItalian ? "Incolla immagine" : "Paste image")
                        .font(.system(size: 12, weight: .medium))
                }
            }
            .buttonStyle(LunarGlassButtonStyle(compact: true))
            .help(l10n.pasteImageHelp(lastActiveField.displayName(in: l10n)))

            Button {
                showSymbolPopover.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "sum")
                        .font(.system(size: 13, weight: .medium))
                    Text(l10n.isItalian ? "Simboli" : "Symbols")
                        .font(.system(size: 12, weight: .medium))
                }
            }
            .buttonStyle(LunarGlassButtonStyle(compact: true))
            .keyboardShortcut("k", modifiers: .command)
            .popover(isPresented: $showSymbolPopover, arrowEdge: .bottom) {
                MathSymbolPopover(activeFieldLabel: lastActiveField.displayName(in: l10n), l10n: l10n) { markup in
                    insertMarkup(markup, into: lastActiveField)
                }
            }

            Button(l10n.cancel) { dismiss() }
                .buttonStyle(LunarGlassButtonStyle())
                .keyboardShortcut(.cancelAction)

            Button(existingCard == nil ? l10n.newCard : l10n.save) {
                commit()
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(LunarPrimaryButtonStyle())
            .disabled(!canSave)
        }
        .padding(.horizontal, LunarTokens.space5)
        .padding(.vertical, LunarTokens.space4)
    }

    private var formPane: some View {
        VStack(alignment: .leading, spacing: LunarTokens.space4) {
            if availableDecks.count > 1 && existingCard == nil {
                VStack(alignment: .leading, spacing: LunarTokens.space1) {
                    Text(l10n.deckField)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    LunarMenuPicker(
                        selection: $selectedDeckId,
                        options: availableDecks.map { ($0.id, $0.title) }
                    )
                    .onChange(of: selectedDeckId) { _, _ in
                        if !activeDeck.chapters.contains(topic) {
                            topic = activeDeck.chapters.first ?? ""
                        }
                    }
                }
            }

            // Compact horizontal Classification row
            HStack(alignment: .bottom, spacing: LunarTokens.space3) {
                VStack(alignment: .leading, spacing: LunarTokens.space1) {
                    Text(l10n.chapterField)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 4) {
                        TextField("", text: $topic, prompt: Text(l10n.chapterPlaceholder))
                            .accessibilityLabel(l10n.chapterField)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))

                        if !activeDeck.chapters.isEmpty {
                            Menu {
                                ForEach(activeDeck.chapters, id: \.self) { chapter in
                                    Button(chapter) { topic = chapter }
                                }
                            } label: {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24, height: 22)
                                    .background(
                                        Color.primary.opacity(0.05),
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    )
                            }
                            .menuStyle(.button)
                            .buttonStyle(.plain)
                            .menuIndicator(.hidden)
                            .fixedSize()
                        }
                    }
                }

                VStack(alignment: .leading, spacing: LunarTokens.space1) {
                    Text(l10n.cardKindField)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("", text: $cardType, prompt: Text(l10n.isItalian ? "articolo, definizione..." : "rule, concept..."))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                        .frame(width: 140)
                }

                VStack(alignment: .leading, spacing: LunarTokens.space1) {
                    Text(l10n.difficultyField)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    LunarMenuPicker(
                        selection: $difficulty,
                        options: Difficulty.allCases.map { ($0, l10n.difficultyName($0)) }
                    )
                }
            }

            LunarSegmentedControl(
                selection: $activeTab,
                options: EditorTab.allCases.map { tab in
                    let label = tab.title(in: l10n)
                    let title = (tab == .layersAndNotes && !layers.isEmpty)
                        ? "\(label) (\(layers.count))"
                        : label
                    return (tab, title)
                },
                fullWidth: true
            )

            if activeTab == .promptAndAnswer {
                promptAndAnswerFields
            } else {
                layersAndNotesFields
            }
        }
        .padding(LunarTokens.space5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var promptAndAnswerFields: some View {
        VStack(alignment: .leading, spacing: LunarTokens.space3) {
            VStack(alignment: .leading, spacing: LunarTokens.space1) {
                Text(l10n.frontField)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                CleanTextEditor(text: $front)
                    .padding(LunarTokens.space2)
                    .frame(minHeight: 100, maxHeight: .infinity)
                    .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous)
                            .strokeBorder(LunarTokens.hairline(colorScheme), lineWidth: 1)
                    }
                    .focused($focusedField, equals: .front)

                CardAttachmentStrip(markdown: $front, l10n: l10n)
            }
            .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: LunarTokens.space1) {
                Text(l10n.backField)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                CleanTextEditor(text: $back)
                    .padding(LunarTokens.space2)
                    .frame(minHeight: 100, maxHeight: .infinity)
                    .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous)
                            .strokeBorder(LunarTokens.hairline(colorScheme), lineWidth: 1)
                    }
                    .focused($focusedField, equals: .back)

                CardAttachmentStrip(markdown: $back, l10n: l10n)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var layersAndNotesFields: some View {
        VStack(alignment: .leading, spacing: LunarTokens.space3) {
            VStack(alignment: .leading, spacing: LunarTokens.space2) {
                HStack {
                    Text(l10n.progressiveLayersHeading)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        let newLayer = CardLayer(
                            id: "layer-\(UUID().uuidString.prefix(8))",
                            title: "\(l10n.stepPrefix) \(layers.count + 1)",
                            content: ""
                        )
                        layers.append(newLayer)
                        lastActiveField = .layerContent(newLayer.id)
                    } label: {
                        Label(l10n.addHintStep, systemImage: "plus")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(LunarGlassButtonStyle(compact: true))
                }

                if layers.isEmpty {
                    Text(l10n.isItalian ? "Nessun passaggio aggiunto" : "No layers added")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, LunarTokens.space2)
                } else {
                    ScrollView {
                        VStack(spacing: LunarTokens.space2) {
                            ForEach($layers) { $layer in
                                VStack(alignment: .leading, spacing: LunarTokens.space2) {
                                    HStack {
                                        TextField("", text: $layer.title, prompt: Text(""))
                                            .accessibilityLabel(l10n.stepTitleField)
                                            .font(.system(size: 12, weight: .medium))
                                            .textFieldStyle(.roundedBorder)
                                        Button {
                                            layers.removeAll { $0.id == layer.id }
                                        } label: {
                                            Image(systemName: "minus.circle")
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                    CleanTextEditor(text: $layer.content)
                                        .padding(LunarTokens.space2)
                                        .frame(minHeight: 54, maxHeight: 84)
                                        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous)
                                                .strokeBorder(LunarTokens.hairline(colorScheme), lineWidth: 1)
                                        }
                                        .focused($focusedField, equals: .layerContent(layer.id))
                                }
                                .padding(LunarTokens.space3)
                                .lunarSurfaceCard(cornerRadius: LunarTokens.controlRadius)
                            }
                        }
                    }
                    .frame(maxHeight: 240)
                }
            }

            VStack(alignment: .leading, spacing: LunarTokens.space1) {
                Text(l10n.notesDisclosure)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                CleanTextEditor(text: $explanation)
                    .padding(LunarTokens.space2)
                    .frame(minHeight: 80, maxHeight: .infinity)
                    .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous)
                            .strokeBorder(LunarTokens.hairline(colorScheme), lineWidth: 1)
                    }
                    .focused($focusedField, equals: .explanation)

                CardAttachmentStrip(markdown: $explanation, l10n: l10n)
            }
            .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: LunarTokens.space1) {
                Text(l10n.tagsField)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("", text: $tagsText, prompt: Text(""))
                    .accessibilityLabel(l10n.tagsField)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var previewPane: some View {
        let previewBody = combinedPreviewContent

        return ScrollView {
            VStack(alignment: .leading, spacing: LunarTokens.space4) {
                Text(l10n.previewLabel)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: LunarTokens.space4) {
                    HStack(spacing: LunarTokens.space2) {
                        if !cardType.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(cardType)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                            Text("·")
                                .foregroundStyle(.secondary)
                        }
                        Text(l10n.difficultyName(difficulty))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if !topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(topic)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    ZStack(alignment: .topLeading) {
                        MathView(
                            content: previewBody,
                            fontFamily: fontFamily,
                            fontSize: fontSize,
                            minHeight: 160
                        )
                        .opacity(previewBody.isEmpty ? 0 : 1)

                        if previewBody.isEmpty {
                            Text(l10n.isItalian ? "Inserisci domanda e risposta per l’anteprima." : "Enter prompt and answer to see rendered preview.")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .padding(.top, LunarTokens.space2)
                        }
                    }

                    if !parsedTags.isEmpty {
                        HStack(spacing: LunarTokens.space2) {
                            ForEach(parsedTags, id: \.self) { tag in
                                Text(tag)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, LunarTokens.space2)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                        }
                    }
                }
                .padding(LunarTokens.space5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lunarSurfaceCard(cornerRadius: LunarTokens.cardRadius)
            }
            .padding(LunarTokens.space5)
        }
        .background(Color.primary.opacity(0.015))
    }

    private func activeFieldMarkdown() -> String {
        switch lastActiveField {
        case .front: return front
        case .back: return back
        case .explanation: return explanation
        case .layerContent(let id):
            return layers.first(where: { $0.id == id })?.content ?? ""
        }
    }

    private func pasteClipboardImageIntoActiveField() {
        guard let attachment = CardAttachmentCodec.readPasteboardImage(
            from: .general,
            existingMarkdown: activeFieldMarkdown(),
            ignoreIfPlainTextPresent: false
        ) else {
            showClipboardNotice(l10n.noImageOnClipboard)
            return
        }

        insertMarkup(attachment.markdownTag, into: lastActiveField, separator: "\n\n")
        showClipboardNotice(l10n.attachedImageNotice(label: attachment.label, fieldName: lastActiveField.displayName(in: l10n)))
    }

    private func insertMarkup(_ markup: String, into field: ActiveField, separator: String = " ") {
        func append(_ current: String) -> String {
            guard !current.isEmpty else { return markup }
            if current.hasSuffix(" ") || current.hasSuffix("\n") {
                return current + markup
            }
            return current + separator + markup
        }

        switch field {
        case .front:
            front = append(front)
            activeTab = .promptAndAnswer
            focusedField = .front
        case .back:
            back = append(back)
            activeTab = .promptAndAnswer
            focusedField = .back
        case .explanation:
            explanation = append(explanation)
            activeTab = .layersAndNotes
            focusedField = .explanation
        case .layerContent(let id):
            if let idx = layers.firstIndex(where: { $0.id == id }) {
                layers[idx].content = append(layers[idx].content)
                activeTab = .layersAndNotes
                focusedField = .layerContent(id)
            } else {
                front = append(front)
                activeTab = .promptAndAnswer
                focusedField = .front
            }
        }
    }

    private func showClipboardNotice(_ text: String) {
        clipboardNotice = text
        clipboardNoticeTask?.cancel()
        clipboardNoticeTask = Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            clipboardNotice = nil
        }
    }

    private func commit() {
        guard canSave else { return }
        let finalFront = front.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalBack = back.trimmingCharacters(in: .whitespacesAndNewlines)
        var draft = existingCard ?? Flashcard(
            deckId: activeDeck.id,
            front: finalFront,
            back: finalBack
        )
        if existingCard == nil {
            draft.deckId = activeDeck.id
        }
        draft.topic = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.cardType = cardType.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.difficulty = difficulty
        draft.front = finalFront
        draft.back = finalBack
        draft.layers = layers.map {
            CardLayer(
                id: $0.id.isEmpty ? "layer-\(UUID().uuidString.prefix(8))" : $0.id,
                title: $0.title.trimmingCharacters(in: .whitespacesAndNewlines),
                content: $0.content.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        draft.explanation = explanation.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.tags = parsedTags
        onSave(draft)
        dismiss()
    }
}

private struct CardAttachmentStrip: View {
    @Binding var markdown: String
    let l10n: L10n
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let attachments = CardAttachmentCodec.extract(from: markdown).attachments
        if !attachments.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: LunarTokens.space2) {
                    ForEach(Array(attachments.enumerated()), id: \.offset) { index, attachment in
                        HStack(spacing: LunarTokens.space2) {
                            if let nsImage = CardAttachmentCodec.thumbnailImage(for: attachment) {
                                Image(nsImage: nsImage)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: 44, height: 28)
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .strokeBorder(LunarTokens.hairline(colorScheme), lineWidth: 1)
                                    }
                            } else {
                                Image(systemName: "photo")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 28, height: 28)
                            }

                            VStack(alignment: .leading, spacing: 1) {
                                Text(attachment.label)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(attachment.formattedSize)
                                    .font(.system(size: 10, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }

                            Button {
                                markdown = CardAttachmentCodec.removingAttachment(at: index, from: markdown)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(4)
                            }
                            .buttonStyle(.borderless)
                            .help(l10n.removeImageHelp)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(
                            Color.primary.opacity(0.04),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(LunarTokens.hairline(colorScheme), lineWidth: 1)
                        }
                    }
                }
            }
        }
    }
}

/// Transparent monospace `NSTextView` supporting inline atomic image pills (`LunarImageAttachment`)
/// so images interleave cleanly between paragraphs/LaTeX without exposing raw base64 text.
private struct CleanTextEditor: NSViewRepresentable {
    @Binding var text: String

    private static let defaultFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay

        let textView = LunarPasteboardTextView()
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.isRichText = true
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.font = Self.defaultFont
        textView.textColor = .labelColor
        textView.insertionPointColor = .labelColor
        textView.typingAttributes = [
            .font: Self.defaultFont,
            .foregroundColor: NSColor.labelColor
        ]
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 2, height: 4)
        textView.textStorage?.setAttributedString(
            CardAttachmentCodec.attributedString(from: text, font: Self.defaultFont, textColor: .labelColor)
        )

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.text = $text
        guard let textView = scrollView.documentView as? LunarPasteboardTextView else { return }
        let currentMarkdown = CardAttachmentCodec.markdown(from: textView.attributedString())
        if currentMarkdown != text {
            let selected = textView.selectedRanges
            let updated = CardAttachmentCodec.attributedString(
                from: text,
                font: Self.defaultFont,
                textColor: .labelColor
            )
            textView.textStorage?.setAttributedString(updated)
            let clamped = selected.map { val -> NSValue in
                let r = val.rangeValue
                let loc = min(r.location, updated.length)
                let len = min(r.length, max(0, updated.length - loc))
                return NSValue(range: NSRange(location: loc, length: len))
            }
            textView.selectedRanges = clamped
            textView.typingAttributes = [
                .font: Self.defaultFont,
                .foregroundColor: NSColor.labelColor
            ]
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            let serialized = CardAttachmentCodec.markdown(from: textView.attributedString())
            if text.wrappedValue != serialized {
                text.wrappedValue = serialized
            }
        }
    }
}

private final class LunarPasteboardTextView: NSTextView {
    override func paste(_ sender: Any?) {
        let currentMarkdown = CardAttachmentCodec.markdown(from: attributedString())
        if let attachment = CardAttachmentCodec.readPasteboardImage(
            from: .general,
            existingMarkdown: currentMarkdown,
            ignoreIfPlainTextPresent: true
        ) {
            insertInlineAttachment(attachment)
            return
        }
        // Always paste external text unstyled so HTML/web formatting never leaks into LaTeX editors.
        pasteAsPlainText(sender)
    }

    private func insertInlineAttachment(_ attachment: CardAttachment) {
        let range = selectedRange()
        let pill = LunarImageAttachment(cardAttachment: attachment)
        let attr = NSMutableAttributedString(attachment: pill)
        let baseFont = font ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: baseFont,
            .foregroundColor: NSColor.labelColor
        ]
        attr.addAttributes(attrs, range: NSRange(location: 0, length: attr.length))

        if shouldChangeText(in: range, replacementString: "\u{FFFC}") {
            textStorage?.replaceCharacters(in: range, with: attr)
            setSelectedRange(NSRange(location: range.location + attr.length, length: 0))
            typingAttributes = attrs
            didChangeText()
        }
    }
}

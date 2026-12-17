import SwiftUI

/// Clean native macOS modal sheet for creating or editing a `Deck`.
public struct DeckEditorSheet: View {
    private static let customSubjectKey = "__custom__"

    public let existingDeck: Deck?
    public let l10n: L10n
    public let onSave: (String, String, String, Difficulty, [String]) -> Void

    @State private var title: String
    @State private var description: String
    @State private var selectedPresetKey: String
    @State private var customSubject: String
    @State private var difficulty: Difficulty
    @State private var chapters: [String]
    @State private var newChapterText: String = ""

    @FocusState private var isTitleFocused: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    public init(
        existingDeck: Deck? = nil,
        l10n: L10n = L10n(.en),
        onSave: @escaping (String, String, String, Difficulty, [String]) -> Void
    ) {
        self.existingDeck = existingDeck
        self.l10n = l10n
        self.onSave = onSave

        _title = State(initialValue: existingDeck?.title ?? "")
        _description = State(initialValue: existingDeck?.description ?? "")
        _difficulty = State(initialValue: existingDeck?.difficulty ?? .medium)
        _chapters = State(initialValue: existingDeck?.chapters ?? [])

        let initialCat = existingDeck?.category.trimmingCharacters(in: .whitespacesAndNewlines) ?? "General"
        if let matched = l10n.subjectPresets.first(where: {
            $0.key.caseInsensitiveCompare(initialCat) == .orderedSame
        }) {
            _selectedPresetKey = State(initialValue: matched.key)
            _customSubject = State(initialValue: "")
        } else if initialCat.isEmpty {
            _selectedPresetKey = State(initialValue: "General")
            _customSubject = State(initialValue: "")
        } else {
            _selectedPresetKey = State(initialValue: Self.customSubjectKey)
            _customSubject = State(initialValue: initialCat)
        }
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var subjectOptions: [(String, String)] {
        l10n.subjectPresets.map { ($0.key, $0.label) }
            + [(Self.customSubjectKey, l10n.customSubjectOption)]
    }

    private var resolvedCategory: String {
        if selectedPresetKey == Self.customSubjectKey {
            let trimmed = customSubject.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "General" : trimmed
        }
        return selectedPresetKey
    }

    public var body: some View {
        let p = LunarPalette(for: colorScheme)

        VStack(spacing: 0) {
            HStack {
                Text(existingDeck == nil ? l10n.newDeck : l10n.editDeckTitle)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(p.textPrimary)
                Spacer()
            }
            .padding(.horizontal, LunarTokens.space5)
            .padding(.vertical, LunarTokens.space4)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: LunarTokens.space4) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(l10n.deckTitleField)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(p.textSecondary)

                        TextField("", text: $title, prompt: Text(l10n.deckTitlePlaceholder))
                            .textFieldStyle(.roundedBorder)
                            .focused($isTitleFocused)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(l10n.deckDescField)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(p.textSecondary)

                        TextField("", text: $description, prompt: Text(l10n.deckDescPlaceholder), axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .lineLimit(2...3)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .center) {
                            Text(l10n.subjectField)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(p.textSecondary)
                            Spacer()
                            LunarMenuPicker(selection: $selectedPresetKey, options: subjectOptions, compact: false)
                        }

                        if selectedPresetKey == Self.customSubjectKey {
                            TextField("", text: $customSubject, prompt: Text(l10n.customSubjectPlaceholder))
                                .textFieldStyle(.roundedBorder)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(l10n.difficultyField)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(p.textSecondary)

                        LunarSegmentedControl(
                            selection: $difficulty,
                            options: Difficulty.allCases.map { ($0, l10n.difficultyName($0)) },
                            fullWidth: true
                        )
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(l10n.chaptersHeading)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(p.textSecondary)

                        HStack(spacing: LunarTokens.space2) {
                            TextField("", text: $newChapterText, prompt: Text(l10n.chapterPlaceholder))
                                .textFieldStyle(.roundedBorder)
                                .onSubmit(addChapter)

                            Button(l10n.addAction, action: addChapter)
                                .buttonStyle(LunarGlassButtonStyle(compact: true))
                                .disabled(newChapterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        if !chapters.isEmpty {
                            VStack(spacing: 0) {
                                ForEach(Array(chapters.enumerated()), id: \.offset) { idx, chapter in
                                    HStack {
                                        Text(chapter)
                                            .font(.system(size: 13))
                                            .foregroundStyle(p.textPrimary)
                                        Spacer()
                                        Button {
                                            chapters.remove(at: idx)
                                        } label: {
                                            Image(systemName: "minus.circle")
                                                .font(.system(size: 13))
                                                .foregroundStyle(p.textMuted)
                                        }
                                        .buttonStyle(.borderless)
                                        .help(l10n.delete)
                                    }
                                    .padding(.horizontal, LunarTokens.space3)
                                    .padding(.vertical, LunarTokens.space2)

                                    if idx < chapters.count - 1 {
                                        Rectangle()
                                            .fill(p.hairline)
                                            .frame(height: 1)
                                    }
                                }
                            }
                            .background(p.surface, in: RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous))
                        }
                    }
                }
                .padding(LunarTokens.space5)
            }

            Divider()

            HStack(spacing: LunarTokens.space3) {
                Spacer()

                Button(l10n.cancel) {
                    dismiss()
                }
                .buttonStyle(LunarGlassButtonStyle())
                .keyboardShortcut(.cancelAction)

                Button(existingDeck == nil ? l10n.createDeckAction : l10n.save) {
                    commit()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(LunarPrimaryButtonStyle())
                .disabled(!canSave)
            }
            .padding(.horizontal, LunarTokens.space5)
            .padding(.vertical, LunarTokens.space4)
        }
        .frame(width: 480, height: 520)
        .onAppear {
            isTitleFocused = true
        }
    }

    private func addChapter() {
        let trimmed = newChapterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !chapters.contains(trimmed) else { return }
        chapters.append(trimmed)
        newChapterText = ""
    }

    private func commit() {
        guard canSave else { return }
        onSave(
            title.trimmingCharacters(in: .whitespacesAndNewlines),
            description.trimmingCharacters(in: .whitespacesAndNewlines),
            resolvedCategory,
            difficulty,
            chapters
        )
        dismiss()
    }
}

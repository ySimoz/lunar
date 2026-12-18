import SwiftUI

/// Clean native macOS modal sheet for creating or editing a `Deck`.
public struct DeckEditorSheet: View {
    public let existingDeck: Deck?
    public let existingSubjects: [String]
    public let l10n: L10n
    public let onSave: (String, String, String, [String]) -> Void

    @State private var title: String
    @State private var description: String
    @State private var subject: String
    @State private var chapters: [String]
    @State private var newChapterText: String = ""

    @FocusState private var isTitleFocused: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    public init(
        existingDeck: Deck? = nil,
        existingSubjects: [String] = [],
        l10n: L10n = L10n(.en),
        onSave: @escaping (String, String, String, [String]) -> Void
    ) {
        self.existingDeck = existingDeck
        self.existingSubjects = existingSubjects
        self.l10n = l10n
        self.onSave = onSave

        _title = State(initialValue: existingDeck?.title ?? "")
        _description = State(initialValue: existingDeck?.description ?? "")
        _chapters = State(initialValue: existingDeck?.chapters ?? [])

        let initialCat = existingDeck?.category.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if LibraryViewModel.subjectKey(for: initialCat) == "general" {
            _subject = State(initialValue: "")
        } else {
            _subject = State(initialValue: initialCat)
        }
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var selectableSubjects: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in existingSubjects {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = LibraryViewModel.subjectKey(for: trimmed)
            let canonical = key == "general" ? "General" : trimmed
            if seen.insert(key).inserted {
                result.append(canonical)
            }
        }
        return result
    }

    private var resolvedCategory: String {
        let trimmed = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if LibraryViewModel.subjectKey(for: trimmed) == "general" {
            return "General"
        }
        return trimmed
    }

    private func isSubjectSelected(_ item: String) -> Bool {
        let trimmed = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return LibraryViewModel.subjectKey(for: trimmed) == LibraryViewModel.subjectKey(for: item)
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
                        Text(l10n.subjectField)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(p.textSecondary)

                        TextField("", text: $subject, prompt: Text(l10n.subjectPlaceholder))
                            .textFieldStyle(.roundedBorder)

                        if !selectableSubjects.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: LunarTokens.space2) {
                                    ForEach(selectableSubjects, id: \.self) { item in
                                        let selected = isSubjectSelected(item)
                                        let label = l10n.subjectDisplay(item)
                                        Button {
                                            subject = LibraryViewModel.subjectKey(for: item) == "general"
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
        .frame(width: 480, height: 460)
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
            chapters
        )
        dismiss()
    }
}

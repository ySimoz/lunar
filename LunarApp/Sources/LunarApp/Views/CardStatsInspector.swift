import SwiftUI

/// Right-hand card stats sidebar (`⌘I`) displaying SRS scheduling metrics and review history
/// for the currently selected flashcard.
public struct CardStatsInspector: View {
    public let card: Flashcard?
    public var fontFamily: String
    public var fontSize: String
    public var isEditDisabled: Bool = false
    public let l10n: L10n
    public let onEdit: ((Flashcard) -> Void)?
    @Environment(\.colorScheme) private var colorScheme

    public init(
        card: Flashcard?,
        fontFamily: String = "new-york",
        fontSize: String = "base",
        isEditDisabled: Bool = false,
        l10n: L10n = L10n(.en),
        onEdit: ((Flashcard) -> Void)? = nil
    ) {
        self.card = card
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.isEditDisabled = isEditDisabled
        self.l10n = l10n
        self.onEdit = onEdit
    }

    public var body: some View {
        Group {
            if let card {
                ScrollView {
                    VStack(alignment: .leading, spacing: LunarTokens.space5) {
                        header(for: card)
                        Divider()
                        schedulingSection(for: card)
                        Divider()
                        historySection(for: card)
                    }
                    .padding(LunarTokens.space4)
                }
            } else {
                ContentUnavailableView(
                    l10n.noCardSelectedTitle,
                    systemImage: "sidebar.right",
                    description: Text(l10n.noCardSelectedDescription)
                )
            }
        }
        .frame(minWidth: 260, idealWidth: 290, maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                Rectangle().fill(.regularMaterial)
                Rectangle().fill(Color(nsColor: .windowBackgroundColor).opacity(0.55))
            }
        }
    }

    private func header(for card: Flashcard) -> some View {
        VStack(alignment: .leading, spacing: LunarTokens.space2) {
            HStack(spacing: LunarTokens.space2) {
                Text(card.cardType.isEmpty ? l10n.cardFallbackTitle : card.cardType)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                if let onEdit {
                    Spacer()
                    Button(l10n.edit) {
                        onEdit(card)
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isEditDisabled ? Color.secondary.opacity(0.45) : LunarTokens.accent(colorScheme))
                    .disabled(isEditDisabled)
                }
            }

            MathView(
                content: card.front.trimmingCharacters(in: .whitespacesAndNewlines),
                fontFamily: fontFamily,
                fontSize: fontSize,
                compact: true,
                minHeight: 24,
                maxHeight: 110
            )

            if !card.topic.isEmpty {
                Text(card.topic)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func schedulingSection(for card: Flashcard) -> some View {
        VStack(alignment: .leading, spacing: LunarTokens.space3) {
            Text(l10n.schedulingHeading)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: LunarTokens.space3),
                    GridItem(.flexible(), spacing: LunarTokens.space3)
                ],
                spacing: LunarTokens.space3
            ) {
                InspectorStatTile(
                    label: l10n.statStage,
                    value: card.masteryStage.label(in: l10n)
                )
                InspectorStatTile(label: l10n.statInterval, value: l10n.formatIntervalDays(card.intervalDays))
                InspectorStatTile(label: l10n.statRepetitions, value: "\(card.repetition)")
                InspectorStatTile(label: l10n.statEaseFactor, value: String(format: "%.2f", card.easeFactor))
                InspectorStatTile(label: l10n.statTotalReviews, value: "\(card.totalReviews)")
                InspectorStatTile(
                    label: l10n.statAccuracy,
                    value: card.accuracyPercent.map { "\($0)%" } ?? "—"
                )
            }

            VStack(alignment: .leading, spacing: LunarTokens.space2) {
                InspectorKeyValueRow(
                    key: l10n.nextReviewLabel,
                    value: card.isDue()
                        ? l10n.dueNowLabel
                        : l10n.shortDate(card.nextReviewDate),
                    accentValue: card.isDue()
                )
                InspectorKeyValueRow(
                    key: l10n.lastReviewedLabel,
                    value: card.lastReviewed.isEmpty
                        ? l10n.neverLabel
                        : l10n.shortDate(card.lastReviewed),
                    accentValue: false
                )
                InspectorKeyValueRow(
                    key: l10n.correctMissedLabel,
                    value: "\(card.correctCount) / \(card.incorrectCount)",
                    accentValue: false
                )
            }
            .padding(.top, LunarTokens.space1)
        }
    }

    private func historySection(for card: Flashcard) -> some View {
        VStack(alignment: .leading, spacing: LunarTokens.space3) {
            HStack {
                Text(l10n.reviewHistoryHeading)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Text("\(card.history.count)")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            if card.history.isEmpty {
                Text(l10n.noReviewsRecorded)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: LunarTokens.space2) {
                    ForEach(Array(card.history.reversed().prefix(12))) { log in
                        HStack(spacing: LunarTokens.space2) {
                            Text(l10n.ratingLabel(log.rating))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(log.rating == 1 ? .secondary : .primary)
                                .frame(width: 60, alignment: .leading)

                            Text(l10n.formatIntervalDays(log.intervalDays))
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)

                            Spacer()

                            Text(l10n.shortDate(log.timestamp))
                                .font(.system(size: 11))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .padding(.vertical, LunarTokens.space1)
                    }
                }
            }
        }
    }
}

private struct InspectorStatTile: View {
    let label: String
    let value: String
    var dotColor: Color? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                if let dotColor {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 6, height: 6)
                }
                Text(value)
                    .font(.system(size: 14, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(LunarTokens.space2)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: LunarTokens.controlRadius, style: .continuous)
                .strokeBorder(LunarTokens.hairlineBorder(), lineWidth: 1)
        }
    }
}

private struct InspectorKeyValueRow: View {
    let key: String
    let value: String
    let accentValue: Bool

    var body: some View {
        HStack {
            Text(key)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(accentValue ? LunarTokens.neutralHighlight : .primary)
        }
    }
}

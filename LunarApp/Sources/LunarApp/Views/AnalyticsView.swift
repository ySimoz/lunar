import Charts
import SwiftUI

/// Analytics dashboard with segmented `Overview | Cards` sub-views:
/// zero-scroll 2-column desktop Overview and full-height Card Inspector.
public struct AnalyticsView: View {
    private enum AnalyticsTab: CaseIterable, Identifiable {
        case overview
        case cards
        var id: Self { self }

        func label(in l10n: L10n) -> String {
            switch self {
            case .overview: l10n.isItalian ? "Panoramica" : "Overview"
            case .cards: l10n.isItalian ? "Schede" : "Cards"
            }
        }
    }

    @Bindable var libraryVM: LibraryViewModel
    @State private var statsVM: StatsViewModel
    @State private var selectedTab: AnalyticsTab = .overview
    @State private var showInspector = false
    @FocusState private var isCardSearchFocused: Bool

    @Environment(\.colorScheme) private var colorScheme

    public init(libraryVM: LibraryViewModel, client: (any CoreClientProtocol)?) {
        self.libraryVM = libraryVM
        _statsVM = State(initialValue: StatsViewModel(client: client))
    }

    private var selectedCard: Flashcard? {
        guard let id = statsVM.selectedCardID else { return nil }
        return libraryVM.allLoadedCards.first { $0.id == id }
    }

    private var tabSelectionBinding: Binding<AnalyticsTab> {
        Binding(
            get: { selectedTab },
            set: { next in
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    if next != .cards {
                        showInspector = false
                    }
                    selectedTab = next
                }
            }
        )
    }

    public var body: some View {
        HStack(spacing: 0) {
            mainContent

            if selectedTab == .cards && showInspector {
                Rectangle()
                    .fill(LunarTokens.hairline(colorScheme))
                    .frame(width: 1)

                CardStatsInspector(
                    card: selectedCard,
                    fontFamily: libraryVM.preferences.fontFamily,
                    fontSize: libraryVM.preferences.fontSize,
                    l10n: libraryVM.l10n
                )
                .frame(width: 280)
                .frame(maxHeight: .infinity)
            }
        }
        .clipped()
        .background(LunarPalette(for: colorScheme).canvas)
        .navigationTitle(libraryVM.l10n.navAnalytics)
        .toolbar {
            if selectedTab == .cards {
                #if compiler(>=6.2)
                if #available(macOS 26.0, *) {
                    ToolbarSpacer(.flexible)
                } else {
                    ToolbarItem(placement: .principal) {
                        Spacer()
                    }
                }
                #else
                ToolbarItem(placement: .principal) {
                    Spacer()
                }
                #endif

                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showInspector.toggle()
                    } label: {
                        Label(libraryVM.l10n.inspectorLabel, systemImage: "sidebar.right")
                    }
                    .keyboardShortcut("i", modifiers: .command)
                    .help(libraryVM.l10n.toggleInspectorHelp)
                }
            }
        }
        .task(id: statsVM.daysWindow) {
            await statsVM.load()
        }
        .onChange(of: libraryVM.libraryRevision) { _, _ in
            Task { await statsVM.load() }
        }
        .onChange(of: selectedTab) { _, newTab in
            if newTab != .cards {
                showInspector = false
            }
            isCardSearchFocused = false
            SearchFocusController.shared.resignSearchFocus()
        }
        .background {
            Button("") {
                if selectedTab == .cards {
                    isCardSearchFocused = true
                }
            }
            .keyboardShortcut("f", modifiers: .command)
            .hidden()
        }
    }

    private var mainContent: some View {
        VStack(alignment: .leading, spacing: LunarTokens.space4) {
            HStack(spacing: LunarTokens.space4) {
                LunarSegmentedControl(
                    selection: tabSelectionBinding,
                    options: AnalyticsTab.allCases.map { ($0, $0.label(in: libraryVM.l10n)) }
                )

                if let error = statsVM.errorMessage {
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundStyle(.red)
                }

                Spacer()
            }

            let summary = statsVM.summary ?? StatsSummary()

            if selectedTab == .overview {
                overviewContent(summary)
            } else {
                cardInspectorSection
            }
        }
        .padding(LunarTokens.space6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .layoutPriority(1)
    }

    // MARK: - Overview Layout

    private func overviewContent(_ summary: StatsSummary) -> some View {
        VStack(alignment: .leading, spacing: LunarTokens.space4) {
            kpiStrip(summary)

            HStack(alignment: .top, spacing: LunarTokens.space4) {
                dailyTrendCard(summary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(spacing: LunarTokens.space4) {
                    memoryPipelineCard(summary.masteryPipeline, totalCards: summary.totalCards)
                    deckBreakdownCard(summary.deckBreakdown)
                        .frame(maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity)
        }
    }

    // MARK: - 4-Cell KPI Strip

    private func kpiStrip(_ summary: StatsSummary) -> some View {
        let l10n = libraryVM.l10n
        return HStack(spacing: 0) {
            KPIStripCell(
                label: l10n.statRetention,
                value: "\(summary.retentionRate)%",
                detail: "\(summary.totalCorrect) / \(summary.totalReviews)"
            )
            Divider().frame(height: 36)
            KPIStripCell(
                label: l10n.stageMastered,
                value: "\(summary.masteryPipeline.masteredCount)",
                detail: "\(summary.masteryPipeline.masteredPercent)% / \(summary.totalCards)"
            )
            Divider().frame(height: 36)
            KPIStripCell(
                label: l10n.isItalian ? "Ripassi" : "Reviews",
                value: "\(summary.totalReviews)",
                detail: l10n.dueCount(summary.dueCards)
            )
            Divider().frame(height: 36)
            KPIStripCell(
                label: l10n.statStreak,
                value: l10n.daysShort(summary.currentStreakDays),
                detail: "\(l10n.daysShort(summary.longestStreakDays)) max",
                accentValue: summary.currentStreakDays > 0
            )
        }
        .padding(.vertical, LunarTokens.space4)
        .lunarSurfaceCard(cornerRadius: LunarTokens.cardRadius)
    }

    // MARK: - Hero Swift Chart

    private func dailyTrendCard(_ summary: StatsSummary) -> some View {
        let l10n = libraryVM.l10n
        return VStack(alignment: .leading, spacing: LunarTokens.space4) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(l10n.dailyActivityTitle)
                        .font(.system(size: 14, weight: .semibold))
                    Text(l10n.dailyActivitySubtitle(statsVM.daysWindow))
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                Spacer()

                LunarSegmentedControl(
                    selection: $statsVM.daysWindow,
                    options: [(14, l10n.daysShort(14)), (30, l10n.daysShort(30))]
                )
            }

            if summary.dailyActivity.allSatisfy({ $0.reviews == 0 }) {
                ContentUnavailableView(
                    l10n.noReviewsInWindowTitle,
                    systemImage: "chart.bar",
                    description: Text(l10n.noReviewsInWindowDescription)
                )
                .frame(height: 200)
            } else {
                Chart(summary.dailyActivity) { day in
                    if let date = day.parsedDate {
                        BarMark(
                            x: .value(l10n.chartDateAxis, date, unit: .day),
                            y: .value(l10n.chartReviewsAxis, day.reviews)
                        )
                        .foregroundStyle(LunarTokens.accent(colorScheme))
                        .cornerRadius(3)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: statsVM.daysWindow == 14 ? 2 : 5)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                            .foregroundStyle(Color.primary.opacity(0.06))
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                            .foregroundStyle(Color.primary.opacity(0.08))
                        AxisValueLabel()
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .padding(LunarTokens.space5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .lunarSurfaceCard(cornerRadius: LunarTokens.panelRadius)
    }

    // MARK: - Memory Pipeline

    private func memoryPipelineCard(_ pipeline: MasteryPipeline, totalCards: Int) -> some View {
        let total = max(1, totalCards)
        let l10n = libraryVM.l10n
        let accent = LunarTokens.accent(colorScheme)

        return VStack(alignment: .leading, spacing: LunarTokens.space3) {
            HStack {
                Text(l10n.masteryPipeline)
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Text(l10n.cardsCount(totalCards))
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Canvas { context, size in
                let activeSegments: [(count: Int, color: Color)] = [
                    (pipeline.masteredCount, accent),
                    (pipeline.reviewCount, Color.primary.opacity(0.45)),
                    (pipeline.learningCount, Color.primary.opacity(0.22)),
                    (pipeline.newCount, Color.primary.opacity(0.09))
                ].filter { $0.count > 0 }

                let spacing: CGFloat = 2
                var cursorX: CGFloat = 0

                for (index, segment) in activeSegments.enumerated() {
                    let remainingWidth = size.width - cursorX
                    guard remainingWidth > 0 else { break }

                    let isLast = index == activeSegments.count - 1
                    let rawWidth = max(4, size.width * (Double(segment.count) / Double(total)))
                    let segWidth = isLast ? min(remainingWidth, rawWidth) : min(rawWidth, remainingWidth)
                    let rect = CGRect(x: cursorX, y: 0, width: segWidth, height: size.height)
                    let path = Path(roundedRect: rect, cornerRadius: 3, style: .continuous)
                    context.fill(path, with: .color(segment.color))
                    cursorX += segWidth + spacing
                }
            }
            .frame(height: 8)
            .background(LunarTokens.hairline(colorScheme), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

            HStack(spacing: LunarTokens.space5) {
                PipelineLegendItem(
                    label: l10n.stageMastered,
                    count: pipeline.masteredCount,
                    color: accent
                )
                PipelineLegendItem(
                    label: l10n.stageReviewing,
                    count: pipeline.reviewCount,
                    color: Color.primary.opacity(0.45)
                )
                PipelineLegendItem(
                    label: l10n.stageLearning,
                    count: pipeline.learningCount,
                    color: Color.primary.opacity(0.22)
                )
                PipelineLegendItem(
                    label: l10n.stageNew,
                    count: pipeline.newCount,
                    color: Color.primary.opacity(0.09)
                )
                Spacer()
            }
        }
        .padding(LunarTokens.space5)
        .lunarSurfaceCard(cornerRadius: LunarTokens.cardRadius)
    }

    // MARK: - Deck Breakdown

    private func deckBreakdownCard(_ rows: [DeckBreakdown]) -> some View {
        let l10n = libraryVM.l10n
        return VStack(alignment: .leading, spacing: LunarTokens.space3) {
            Text(l10n.deckMasteryTitle)
                .font(.system(size: 14, weight: .semibold))

            if rows.isEmpty {
                Text(l10n.noDecksAvailable)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                            HStack(spacing: LunarTokens.space3) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(row.title)
                                        .font(.system(size: 13, weight: .medium))
                                        .lineLimit(1)
                                    Text(l10n.deckMasteryRowDetail(
                                        mastered: row.masteredCards,
                                        total: row.totalCards,
                                        due: row.dueCards
                                    ))
                                    .font(.system(size: 11))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                }
                                .frame(minWidth: 140, alignment: .leading)

                                Spacer()

                                Text(l10n.easeSummary(row.averageEase))
                                    .font(.system(size: 11))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)

                                MasteryBar(progress: Double(row.masteredPercent) / 100.0)
                                    .frame(width: 90)

                                Text("\(row.masteredPercent)%")
                                    .font(.system(size: 12, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .frame(width: 36, alignment: .trailing)
                            }
                            .padding(.vertical, LunarTokens.space2 + 2)

                            if idx < rows.count - 1 {
                                Divider()
                            }
                        }
                    }
                }
            }
        }
        .padding(LunarTokens.space5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .lunarSurfaceCard(cornerRadius: LunarTokens.cardRadius)
    }

    // MARK: - Card Inspector Section

    private var cardInspectorSection: some View {
        let l10n = libraryVM.l10n
        let filtered = StatsViewModel.filterCards(
            libraryVM.allLoadedCards,
            filter: statsVM.inspectorFilter,
            query: statsVM.inspectorSearch
        )

        return VStack(alignment: .leading, spacing: LunarTokens.space3) {
            HStack(spacing: LunarTokens.space3) {
                Text(l10n.isItalian ? "Schede" : "Card Inspector")
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)

                Spacer(minLength: LunarTokens.space2)

                LunarSegmentedControl(
                    selection: $statsVM.inspectorFilter,
                    options: CardInspectorFilter.allCases.map { ($0, $0.label(in: l10n)) }
                )

                LunarGlassSearchField(
                    text: $statsVM.inspectorSearch,
                    prompt: l10n.searchPlaceholder,
                    externalFocus: $isCardSearchFocused,
                    width: nil,
                    accessibilityLabel: l10n.filterCardsAccessibility
                )
                .frame(minWidth: 140, idealWidth: 200, maxWidth: 220)
            }

            if filtered.isEmpty {
                ContentUnavailableView(
                    l10n.noMatchingCardsTitle,
                    systemImage: "magnifyingglass",
                    description: Text(l10n.searchPlaceholder)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, card in
                            let isSelected = statsVM.selectedCardID == card.id
                            Button {
                                statsVM.selectedCardID = card.id
                                showInspector = true
                            } label: {
                                HStack(spacing: LunarTokens.space3) {
                                    Text(MathPlainText.format(card.front))
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)

                                    Spacer()

                                    Text(card.masteryStage.label(in: l10n))
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 86, alignment: .trailing)

                                    Text(l10n.formatIntervalDays(card.intervalDays))
                                        .font(.system(size: 11))
                                        .monospacedDigit()
                                        .foregroundStyle(card.isDue() ? LunarTokens.accent(colorScheme) : .secondary)
                                        .frame(width: 68, alignment: .trailing)

                                    Text(String(format: "%.2f", card.easeFactor))
                                        .font(.system(size: 11))
                                        .monospacedDigit()
                                        .foregroundStyle(card.easeFactor < StatsViewModel.lowEaseThreshold ? .primary : .secondary)
                                        .frame(width: 60, alignment: .trailing)
                                }
                                .padding(.horizontal, LunarTokens.space3)
                                .padding(.vertical, LunarTokens.space2)
                                .background(
                                    isSelected ? Color.primary.opacity(0.06) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if idx < filtered.count - 1 {
                                Divider()
                            }
                        }
                    }
                }
            }
        }
        .padding(LunarTokens.space5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .lunarSurfaceCard(cornerRadius: LunarTokens.cardRadius)
    }
}

private struct KPIStripCell: View {
    let label: String
    let value: String
    let detail: String
    var accentValue: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 20, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(accentValue ? LunarTokens.accent(colorScheme) : .primary)
            Text(detail)
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, LunarTokens.space5)
    }
}

private struct PipelineLegendItem: View {
    let label: String
    let count: Int
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text("\(count)")
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
    }
}

import SwiftUI
import UniformTypeIdentifiers

/// Borderless native macOS translucent sidebar with native `.onDrop` card-to-deck transfer.
public struct SidebarView: View {
    @Bindable var libraryVM: LibraryViewModel
    @State private var isDecksExpanded = true
    @Environment(\.colorScheme) private var colorScheme

    public init(libraryVM: LibraryViewModel) {
        self.libraryVM = libraryVM
    }

    private var activeSelection: SidebarDestination {
        libraryVM.selection ?? .today
    }

    public var body: some View {
        let p = LunarPalette(for: colorScheme)
        let l10n = libraryVM.l10n

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: LunarTokens.space2) {
                LunarFolioIcon(size: 19, color: p.textPrimary)
                Text("Lunar")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(p.textPrimary)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, LunarTokens.space4)
            .padding(.top, LunarTokens.space2)
            .padding(.bottom, LunarTokens.space4)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    sectionHeader(l10n.sectionStudy, palette: p, topPadding: LunarTokens.space1)

                    SidebarNavRow(
                        title: l10n.navToday,
                        systemImage: "sun.max",
                        count: libraryVM.totalDue,
                        isSelected: activeSelection == .today
                    ) {
                        select(.today)
                    }

                    SidebarNavRow(
                        title: l10n.navAnalytics,
                        systemImage: "chart.bar",
                        count: 0,
                        isSelected: activeSelection == .analytics
                    ) {
                        select(.analytics)
                    }

                    decksSectionHeader(l10n: l10n, palette: p)

                    SidebarNavRow(
                        title: l10n.navAllDecks,
                        systemImage: "square.grid.2x2",
                        count: libraryVM.decks.count,
                        isSelected: activeSelection == .library
                    ) {
                        select(.library)
                    }

                    if isDecksExpanded {
                        if libraryVM.decks.isEmpty {
                            Text(l10n.noDecksYet)
                                .font(.system(size: 12))
                                .foregroundStyle(p.textMuted)
                                .padding(.horizontal, LunarTokens.space3)
                                .padding(.vertical, LunarTokens.space2)
                        } else {
                            ForEach(libraryVM.decks) { deck in
                                SidebarDeckDropRow(
                                    deck: deck,
                                    isSelected: activeSelection == .deck(deck.id),
                                    onSelect: { select(.deck(deck.id)) },
                                    onDropCardId: { cardId in
                                        Task {
                                            await libraryVM.transferCard(cardId: cardId, toDeckId: deck.id)
                                        }
                                    }
                                )
                            }
                        }
                    }

                    sectionHeader(l10n.sectionWorkspace, palette: p, topPadding: LunarTokens.space5)

                    SidebarNavRow(
                        title: l10n.navFocusTimer,
                        systemImage: "timer",
                        count: 0,
                        isSelected: activeSelection == .focusTimer
                    ) {
                        select(.focusTimer)
                    }

                    if libraryVM.isPluginEnabled(LunarPluginID.grapher.rawValue) {
                        SidebarNavRow(
                            title: l10n.pluginGrapherTitle,
                            systemImage: LunarPluginID.grapher.symbolName,
                            count: 0,
                            isSelected: activeSelection == .plugin(LunarPluginID.grapher.rawValue)
                        ) {
                            select(.plugin(LunarPluginID.grapher.rawValue))
                        }
                    }

                    SidebarNavRow(
                        title: l10n.navPlugins,
                        systemImage: "puzzlepiece.extension",
                        count: 0,
                        isSelected: activeSelection == .plugins
                    ) {
                        select(.plugins)
                    }
                }
                .padding(.horizontal, LunarTokens.space2)
                .padding(.bottom, LunarTokens.space4)
            }
            .clipped()
            .lunarSuppressTopScrollEdge()
        }
        .frame(minWidth: 224, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        .background {
            ZStack {
                Rectangle().fill(.regularMaterial)
                Rectangle().fill(p.surface.opacity(0.82))
            }
            .ignoresSafeArea(.all)
        }
    }

    private func select(_ dest: SidebarDestination) {
        LunarHaptics.performSelection(enabled: libraryVM.preferences.hapticsEnabled)
        libraryVM.selection = dest
    }

    private func sectionHeader(_ title: String, palette p: LunarPalette, topPadding: CGFloat) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(p.textMuted)
            .lineLimit(1)
            .padding(.horizontal, LunarTokens.space3)
            .padding(.top, topPadding)
            .padding(.bottom, LunarTokens.space1)
    }

    private func decksSectionHeader(l10n: L10n, palette p: LunarPalette) -> some View {
        Button {
            withAnimation(LunarTokens.hoverAnimation) {
                isDecksExpanded.toggle()
            }
        } label: {
            HStack(spacing: 4) {
                Text(l10n.sectionLibrary)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(p.textMuted)
                    .lineLimit(1)
                Image(systemName: isDecksExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(p.textMuted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, LunarTokens.space3)
        .padding(.top, LunarTokens.space5)
        .padding(.bottom, LunarTokens.space1)
    }
}

private struct SidebarDeckDropRow: View {
    let deck: Deck
    let isSelected: Bool
    let onSelect: () -> Void
    let onDropCardId: (String) -> Void

    @State private var isDropTargeted = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = LunarPalette(for: colorScheme)

        SidebarNavRow(
            title: deck.title,
            systemImage: "book.closed",
            count: deck.dueCount,
            isSelected: isSelected
        ) {
            onSelect()
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(p.accent, lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.text], isTargeted: $isDropTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: NSString.self) { item, _ in
                guard let raw = item as? String, raw.hasPrefix("card:") else { return }
                let cardId = String(raw.dropFirst("card:".count))
                guard !cardId.isEmpty else { return }
                DispatchQueue.main.async {
                    onDropCardId(cardId)
                }
            }
            return true
        }
    }
}

private struct SidebarNavRow: View {
    let title: String
    let systemImage: String
    let count: Int
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = LunarPalette(for: colorScheme)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        Button(action: action) {
            HStack(spacing: LunarTokens.space2 + 2) {
                Image(systemName: systemImage)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(isSelected ? p.textPrimary : p.textSecondary)
                    .frame(width: 18, alignment: .center)

                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? p.textPrimary : p.textSecondary)
                    .lineLimit(1)

                Spacer(minLength: LunarTokens.space2)

                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 12, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? p.textPrimary : p.textMuted)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .padding(.horizontal, LunarTokens.space3)
            .frame(height: 32)
            .background {
                Group {
                    if isSelected {
                        shape.fill(p.raised)
                    } else if isHovered {
                        shape.fill(p.raised.opacity(0.50))
                    } else {
                        Color.clear
                    }
                }
                .animation(LunarTokens.hoverAnimation, value: isHovered)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

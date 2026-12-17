import SwiftUI

/// Optional Study Modules shelf matching Figma Screen 5 (`Workspace & Plugins`).
public struct PluginsWorkspaceView: View {
    @Bindable var libraryVM: LibraryViewModel
    @Environment(\.colorScheme) private var colorScheme

    public init(libraryVM: LibraryViewModel) {
        self.libraryVM = libraryVM
    }

    public var body: some View {
        let p = LunarPalette(for: colorScheme)
        let l10n = libraryVM.l10n

        ScrollView {
            VStack(alignment: .leading, spacing: LunarTokens.space5) {
                VStack(alignment: .leading, spacing: LunarTokens.space1) {
                    Text(l10n.optionalModulesTitle)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(p.textPrimary)

                    Text(l10n.optionalModulesSubtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(p.textSecondary)
                }

                VStack(spacing: 0) {
                    ForEach(Array(LunarPluginID.allCases.enumerated()), id: \.element.id) { idx, plugin in
                        if idx > 0 {
                            Rectangle()
                                .fill(p.hairline)
                                .frame(height: 1)
                        }
                        pluginRow(plugin, palette: p, l10n: l10n)
                    }
                }
                .lunarSurfaceCard(cornerRadius: LunarTokens.cardRadius)
            }
            .padding(LunarTokens.space8)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(l10n.navPlugins)
    }

    private func pluginRow(_ plugin: LunarPluginID, palette p: LunarPalette, l10n: L10n) -> some View {
        let enabled = libraryVM.isPluginEnabled(plugin.rawValue)

        return HStack(spacing: LunarTokens.space4) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(p.raised)
                    .frame(width: 36, height: 36)

                Image(systemName: plugin.symbolName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(enabled ? p.textPrimary : p.textSecondary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(plugin.title(in: l10n))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(p.textPrimary)

                Text(plugin.subtitle(in: l10n))
                    .font(.system(size: 12))
                    .foregroundStyle(p.textSecondary)
                    .lineLimit(2)
            }

            Spacer(minLength: LunarTokens.space3)

            if enabled && plugin.isImplemented {
                Button(l10n.isItalian ? "Apri" : "Open") {
                    libraryVM.selection = .plugin(plugin.rawValue)
                }
                .buttonStyle(LunarGlassButtonStyle(compact: true))
            }

            Toggle("", isOn: Binding(
                get: { enabled },
                set: { newVal in
                    guard plugin.isImplemented else { return }
                    LunarHaptics.performSelection(enabled: libraryVM.preferences.hapticsEnabled)
                    Task { await libraryVM.setPlugin(plugin.rawValue, enabled: newVal) }
                }
            ))
            .labelsHidden()
            .toggleStyle(MonochromeGlassToggleStyle(compact: true, expandRow: false))
            .disabled(!plugin.isImplemented)
        }
        .padding(.horizontal, LunarTokens.space5)
        .padding(.vertical, LunarTokens.space4)
    }
}

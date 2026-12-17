import Foundation

/// Identifiers for optional study workspace plugins so Lunar stays minimal by default.
public enum LunarPluginID: String, CaseIterable, Identifiable, Sendable {
    case grapher = "grapher"
    case conceptMap = "concept-map"

    public var id: String { rawValue }

    public var isImplemented: Bool {
        switch self {
        case .grapher: true
        case .conceptMap: false
        }
    }

    public var symbolName: String {
        switch self {
        case .grapher: "function"
        case .conceptMap: "point.3.connected.trianglepath.dotted"
        }
    }

    public func title(in l10n: L10n) -> String {
        switch self {
        case .grapher: l10n.pluginGrapherTitle
        case .conceptMap: l10n.pluginMapTitle
        }
    }

    public func subtitle(in l10n: L10n) -> String {
        switch self {
        case .grapher: l10n.pluginGrapherDesc
        case .conceptMap: l10n.pluginMapDesc
        }
    }
}

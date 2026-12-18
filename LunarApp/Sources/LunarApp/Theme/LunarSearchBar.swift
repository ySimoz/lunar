import AppKit
import SwiftUI

/// Coordinates native AppKit click-away focus dismissal for toolbar and inline search fields.
@MainActor
public final class SearchFocusController {
    public static let shared = SearchFocusController()

    private final class WeakViewRef {
        weak var view: NSView?
        init(_ view: NSView) { self.view = view }
    }

    private var registeredContainers: [WeakViewRef] = []
    private var mouseDownMonitor: Any?

    private init() {}

    public func install() {
        guard mouseDownMonitor == nil else { return }
        mouseDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, let window = event.window else { return }
                _ = self.handleMouseDown(atWindowPoint: event.locationInWindow, in: window)
            }
            return event
        }
    }

    public func teardown() {
        if let monitor = mouseDownMonitor {
            NSEvent.removeMonitor(monitor)
            mouseDownMonitor = nil
        }
    }

    public func registerContainer(_ view: NSView) {
        pruneContainers()
        guard !registeredContainers.contains(where: { $0.view === view }) else { return }
        registeredContainers.append(WeakViewRef(view))
    }

    public func unregisterContainer(_ view: NSView) {
        registeredContainers.removeAll { $0.view == nil || $0.view === view }
    }

    /// Resigns keyboard focus when a mouse-down lands outside the active search control.
    @discardableResult
    public func handleMouseDown(atWindowPoint point: CGPoint, in window: NSWindow) -> Bool {
        guard let active = activeSearchResponder(in: window) else {
            return false
        }
        guard !active.hitRectInWindow.contains(point) else {
            return false
        }

        window.makeFirstResponder(nil)
        if let searchField = active.searchField, searchField.stringValue.isEmpty {
            endEmptyToolbarSearchInteraction(for: searchField, in: window)
        }
        WorkspaceUndoController.shared.refreshMenuState()
        return true
    }

    /// Explicitly resigns first responder if a search field currently owns focus in the window.
    public func resignSearchFocus(in window: NSWindow? = nil) {
        guard let target = window ?? NSApp.keyWindow ?? NSApp.mainWindow else { return }
        guard let active = activeSearchResponder(in: target) else { return }

        target.makeFirstResponder(nil)
        if let searchField = active.searchField, searchField.stringValue.isEmpty {
            endEmptyToolbarSearchInteraction(for: searchField, in: target)
        }
        WorkspaceUndoController.shared.refreshMenuState()
    }

    /// Fallback focus trigger for macOS 14 `⌘F` where `.searchFocused` is unavailable.
    public func focusToolbarSearch(in window: NSWindow? = nil) {
        guard let target = window ?? NSApp.keyWindow ?? NSApp.mainWindow else { return }
        guard let searchItem = target.toolbar?.items.compactMap({ $0 as? NSSearchToolbarItem }).first else {
            return
        }
        searchItem.beginSearchInteraction()
    }

    private func pruneContainers() {
        registeredContainers.removeAll { $0.view == nil }
    }

    private func endEmptyToolbarSearchInteraction(for searchField: NSSearchField, in window: NSWindow) {
        guard let items = window.toolbar?.items else { return }
        for case let searchItem as NSSearchToolbarItem in items where searchItem.searchField === searchField {
            searchItem.endSearchInteraction()
            break
        }
    }

    private func ancestorSearchField(of view: NSView) -> NSSearchField? {
        var current: NSView? = view
        while let node = current {
            if let searchField = node as? NSSearchField {
                return searchField
            }
            current = node.superview
        }
        return nil
    }

    private func activeSearchResponder(in window: NSWindow) -> (control: NSView, hitRectInWindow: CGRect, searchField: NSSearchField?)? {
        let controlView: NSView?
        if let textView = window.firstResponder as? NSTextView,
           let delegateView = textView.delegate as? NSView {
            controlView = delegateView
        } else if let view = window.firstResponder as? NSView {
            controlView = view
        } else {
            controlView = nil
        }

        guard let controlView else { return nil }

        if let searchField = ancestorSearchField(of: controlView) {
            let hitRect = searchField.convert(searchField.bounds, to: nil)
            return (searchField, hitRect, searchField)
        }

        if let textField = controlView as? NSTextField {
            pruneContainers()
            let fieldRect = textField.convert(textField.bounds, to: nil)
            let fieldCenter = CGPoint(x: fieldRect.midX, y: fieldRect.midY)

            for ref in registeredContainers {
                guard let container = ref.view, container.window === window else { continue }
                let containerRect = container.convert(container.bounds, to: nil)
                if textField.isDescendant(of: container) || containerRect.contains(fieldCenter) {
                    return (container, containerRect, nil)
                }
            }
        }

        return nil
    }
}

/// Native macOS Liquid Glass capsule search field with reliable click-away and Escape dismissal.
public struct LunarGlassSearchField: View {
    @Binding var text: String
    public let prompt: String
    private let externalFocus: FocusState<Bool>.Binding?
    public var width: CGFloat?
    public var compact: Bool
    public var accessibilityLabel: String

    @FocusState private var internalFocused: Bool
    @Environment(\.colorScheme) private var colorScheme

    public init(
        text: Binding<String>,
        prompt: String,
        externalFocus: FocusState<Bool>.Binding? = nil,
        width: CGFloat? = nil,
        compact: Bool = false,
        accessibilityLabel: String = "Search"
    ) {
        self._text = text
        self.prompt = prompt
        self.externalFocus = externalFocus
        self.width = width
        self.compact = compact
        self.accessibilityLabel = accessibilityLabel
    }

    private var focusBinding: FocusState<Bool>.Binding {
        externalFocus ?? $internalFocused
    }

    public var body: some View {
        let shape = Capsule(style: .continuous)

        let fieldRow = HStack(spacing: LunarTokens.space2) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

            TextField("", text: $text, prompt: Text(prompt))
                .textFieldStyle(.plain)
                .font(.system(size: compact ? 12 : 13))
                .focused(focusBinding)
                .focusEffectDisabled()
                .accessibilityLabel(accessibilityLabel)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, compact ? LunarTokens.space2 : LunarTokens.space3)
        .frame(height: compact ? 28 : 30)
        .frame(width: width)
        .background {
            SearchContainerRegistrationView()
                .allowsHitTesting(false)
        }

        styledContainer(fieldRow, shape: shape)
            .contentShape(shape)
            .onTapGesture {
                focusBinding.wrappedValue = true
            }
            .onExitCommand {
                if !text.isEmpty {
                    text = ""
                } else {
                    focusBinding.wrappedValue = false
                    SearchFocusController.shared.resignSearchFocus()
                }
            }
            .onDisappear {
                focusBinding.wrappedValue = false
                SearchFocusController.shared.resignSearchFocus()
            }
    }

    @ViewBuilder
    private func styledContainer<Content: View>(_ content: Content, shape: Capsule) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: shape)
        } else {
            fallbackContainer(content, shape: shape)
        }
        #else
        fallbackContainer(content, shape: shape)
        #endif
    }

    private func fallbackContainer<Content: View>(_ content: Content, shape: Capsule) -> some View {
        content
            .background(.ultraThinMaterial, in: shape)
            .overlay {
                shape
                    .strokeBorder(LunarTokens.hairline(colorScheme), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

private struct SearchContainerRegistrationView: NSViewRepresentable {
    func makeNSView(context: Context) -> SearchContainerHostView {
        SearchContainerHostView()
    }

    func updateNSView(_ nsView: SearchContainerHostView, context: Context) {
        SearchFocusController.shared.registerContainer(nsView)
    }

    static func dismantleNSView(_ nsView: SearchContainerHostView, coordinator: ()) {
        SearchFocusController.shared.unregisterContainer(nsView)
    }
}

private final class SearchContainerHostView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            SearchFocusController.shared.registerContainer(self)
        } else {
            SearchFocusController.shared.unregisterContainer(self)
        }
    }
}

public extension View {
    /// Native macOS toolbar search without sticky `isPresented` focus re-activation.
    @ViewBuilder
    func lunarToolbarSearchable(
        text: Binding<String>,
        isFocused: FocusState<Bool>.Binding,
        prompt: String
    ) -> some View {
        if #available(macOS 15.0, *) {
            self
                .searchable(text: text, placement: .lunarToolbar, prompt: prompt)
                .searchFocused(isFocused)
                .searchPresentationToolbarBehavior(.avoidHidingContent)
                .background {
                    Button("") {
                        isFocused.wrappedValue = true
                    }
                    .keyboardShortcut("f", modifiers: .command)
                    .hidden()
                }
                .onDisappear {
                    isFocused.wrappedValue = false
                    SearchFocusController.shared.resignSearchFocus()
                }
        } else {
            self
                .searchable(text: text, placement: .lunarToolbar, prompt: prompt)
                .background {
                    Button("") {
                        SearchFocusController.shared.focusToolbarSearch()
                    }
                    .keyboardShortcut("f", modifiers: .command)
                    .hidden()
                }
                .onDisappear {
                    isFocused.wrappedValue = false
                    SearchFocusController.shared.resignSearchFocus()
                }
        }
    }
}

import AppKit
import Foundation
import Observation

/// Observable state and router for macOS `Edit → Undo` (`⌘Z`) and `Edit → Redo` (`⇧⌘Z`).
/// Routes across active editable `NSTextView`s, modal sheets, active study sessions, and the Rust-backed workspace stack.
@Observable
@MainActor
public final class WorkspaceUndoController {
    public static let shared = WorkspaceUndoController()

    public private(set) var canUndo: Bool = false
    public private(set) var canRedo: Bool = false
    public private(set) var undoTitle: String = "Undo"
    public private(set) var redoTitle: String = "Redo"

    private struct StudyUndoHandler {
        let id: UUID
        let canUndo: @MainActor () -> Bool
        let performUndo: @MainActor () -> Void
    }

    @ObservationIgnored private weak var libraryVM: LibraryViewModel?
    @ObservationIgnored private let workspaceWindows = NSHashTable<NSWindow>.weakObjects()
    @ObservationIgnored private var studyUndoHandler: StudyUndoHandler?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var firstResponderObservation: NSKeyValueObservation?
    @ObservationIgnored private weak var observedWindow: NSWindow?

    private init() {}

    private var activeAppWindow: NSWindow? {
        let app: NSApplication? = NSApp
        return app?.keyWindow ?? app?.mainWindow ?? workspaceWindows.allObjects.first
    }

    public func install(libraryVM: LibraryViewModel) {
        self.libraryVM = libraryVM
        installObserversIfNeeded()
        attachFirstResponderObservation(to: activeAppWindow)
        refreshMenuState()
    }

    public func teardown() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        firstResponderObservation?.invalidate()
        firstResponderObservation = nil
        observedWindow = nil
        studyUndoHandler = nil
        workspaceWindows.removeAllObjects()
    }

    public func registerWorkspaceWindow(_ window: NSWindow) {
        if !workspaceWindows.contains(window) {
            workspaceWindows.add(window)
        }
        if firstResponderObservation == nil || observedWindow == nil {
            let app: NSApplication? = NSApp
            attachFirstResponderObservation(to: app?.keyWindow ?? window)
        }
        refreshMenuState()
    }

    public func setStudyUndoHandler(
        id: UUID = UUID(),
        canUndo: @escaping @MainActor () -> Bool,
        performUndo: @escaping @MainActor () -> Void
    ) {
        studyUndoHandler = StudyUndoHandler(id: id, canUndo: canUndo, performUndo: performUndo)
        refreshMenuState()
    }

    public func clearStudyUndoHandler(id: UUID? = nil) {
        if let id {
            guard studyUndoHandler?.id == id else { return }
        }
        studyUndoHandler = nil
        refreshMenuState()
    }

    private func attachFirstResponderObservation(to window: NSWindow?) {
        guard let window, observedWindow !== window else { return }
        firstResponderObservation?.invalidate()
        observedWindow = window
        firstResponderObservation = window.observe(\.firstResponder, options: [.new]) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.refreshMenuState()
            }
        }
    }

    private func installObserversIfNeeded() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default

        let keyObserver = center.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let window = notification.object as? NSWindow
            MainActor.assumeIsolated {
                guard let self else { return }
                self.attachFirstResponderObservation(to: window)
                self.refreshMenuState()
            }
        }
        observers.append(keyObserver)

        let closeObserver = center.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let closedWindow = notification.object as? NSWindow
            MainActor.assumeIsolated {
                guard let self else { return }
                if let closedWindow {
                    self.workspaceWindows.remove(closedWindow)
                    if self.observedWindow === closedWindow {
                        self.firstResponderObservation?.invalidate()
                        self.firstResponderObservation = nil
                        self.observedWindow = nil
                    }
                }
                self.refreshMenuState()
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.attachFirstResponderObservation(to: self.activeAppWindow)
                    self.refreshMenuState()
                }
            }
        }
        observers.append(closeObserver)

        let overlayWillBeginObserver = center.addObserver(
            forName: NSWindow.willBeginSheetNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshMenuState()
                DispatchQueue.main.async { [weak self] in
                    self?.refreshMenuState()
                }
            }
        }
        observers.append(overlayWillBeginObserver)

        for overlayEndName in [NSWindow.didEndSheetNotification, NSPopover.didCloseNotification] {
            let observer = center.addObserver(
                forName: overlayEndName,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshMenuState()
                    // Re-check on next runloop turn after AppKit clears `window.sheets` / popover focus.
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        self.attachFirstResponderObservation(to: self.activeAppWindow)
                        self.refreshMenuState()
                    }
                }
            }
            observers.append(observer)
        }

        let refreshNames: [Notification.Name] = [
            NSWindow.didResignKeyNotification,
            NSText.didBeginEditingNotification,
            NSText.didChangeNotification,
            NSText.didEndEditingNotification,
            NSControl.textDidChangeNotification,
            Notification.Name.NSUndoManagerDidOpenUndoGroup,
            Notification.Name.NSUndoManagerDidCloseUndoGroup,
            Notification.Name.NSUndoManagerCheckpoint,
            Notification.Name.NSUndoManagerDidUndoChange,
            Notification.Name.NSUndoManagerDidRedoChange,
            NSMenu.didBeginTrackingNotification,
        ]
        for name in refreshNames {
            let obs = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshMenuState()
                }
            }
            observers.append(obs)
        }
    }

    private var currentL10n: L10n {
        libraryVM?.l10n ?? L10n(.system)
    }

    // MARK: - Menu State & Dispatch

    public func refreshMenuState(in overrideWindow: NSWindow? = nil) {
        let targetWindow = overrideWindow ?? activeAppWindow
        let l10n = currentL10n

        let nextCanUndo: Bool
        let nextCanRedo: Bool
        let nextUndoTitle: String
        let nextRedoTitle: String

        switch resolveTarget(in: targetWindow) {
        case .textView(let textView):
            let um = textView.undoManager
            nextCanUndo = um?.canUndo ?? false
            nextCanRedo = um?.canRedo ?? false
            let rawUndo = um?.undoMenuItemTitle ?? ""
            let rawRedo = um?.redoMenuItemTitle ?? ""
            nextUndoTitle = rawUndo.isEmpty
                ? l10n.undo
                : NativeMenuLocalizer.localizedTitle(for: rawUndo, appName: "", to: l10n.lang)
            nextRedoTitle = rawRedo.isEmpty
                ? l10n.redo
                : NativeMenuLocalizer.localizedTitle(for: rawRedo, appName: "", to: l10n.lang)

        case .blocked:
            nextCanUndo = false
            nextCanRedo = false
            nextUndoTitle = l10n.undo
            nextRedoTitle = l10n.redo

        case .studySession(let handler):
            let enabled = handler.canUndo()
            nextCanUndo = enabled
            nextCanRedo = false
            nextUndoTitle = enabled ? l10n.undoMenuTitle(for: "review_card") : l10n.undo
            nextRedoTitle = l10n.redo

        case .workspace(let vm):
            nextCanUndo = vm.undoState.canUndo && !vm.isPerformingUndoRedo
            nextCanRedo = vm.undoState.canRedo && !vm.isPerformingUndoRedo
            nextUndoTitle = vm.undoState.canUndo
                ? l10n.undoMenuTitle(for: vm.undoState.undoAction)
                : l10n.undo
            nextRedoTitle = vm.undoState.canRedo
                ? l10n.redoMenuTitle(for: vm.undoState.redoAction)
                : l10n.redo
        }

        if canUndo != nextCanUndo { canUndo = nextCanUndo }
        if canRedo != nextCanRedo { canRedo = nextCanRedo }
        if undoTitle != nextUndoTitle { undoTitle = nextUndoTitle }
        if redoTitle != nextRedoTitle { redoTitle = nextRedoTitle }
    }

    public func handleUndo() {
        performUndoAction(in: activeAppWindow)
    }

    public func handleRedo() {
        performRedoAction(in: activeAppWindow)
    }

    public func performUndoAction(in targetWindow: NSWindow? = nil) {
        let resolvedWindow = targetWindow ?? activeAppWindow
        switch resolveTarget(in: resolvedWindow) {
        case .textView(let textView):
            if let um = textView.undoManager, um.canUndo {
                textView.breakUndoCoalescing()
                um.undo()
                refreshMenuState(in: resolvedWindow)
            }
        case .blocked:
            break
        case .studySession(let handler):
            if handler.canUndo() {
                handler.performUndo()
            }
        case .workspace(let vm):
            guard vm.undoState.canUndo, !vm.isPerformingUndoRedo else { return }
            Task { @MainActor in
                await vm.performUndo()
            }
        }
    }

    public func performRedoAction(in targetWindow: NSWindow? = nil) {
        let resolvedWindow = targetWindow ?? activeAppWindow
        switch resolveTarget(in: resolvedWindow) {
        case .textView(let textView):
            if let um = textView.undoManager, um.canRedo {
                textView.breakUndoCoalescing()
                um.redo()
                refreshMenuState(in: resolvedWindow)
            }
        case .blocked, .studySession:
            break
        case .workspace(let vm):
            guard vm.undoState.canRedo, !vm.isPerformingUndoRedo else { return }
            Task { @MainActor in
                await vm.performRedo()
            }
        }
    }

    private enum ResolvedTarget {
        case textView(NSTextView)
        case blocked
        case studySession(StudyUndoHandler)
        case workspace(LibraryViewModel)
    }

    private func resolveTarget(in targetWindow: NSWindow?) -> ResolvedTarget {
        if let textView = targetWindow?.firstResponder as? NSTextView, textView.isEditable {
            return .textView(textView)
        }
        guard let window = targetWindow,
              window.sheetParent == nil,
              window.sheets.isEmpty,
              !(window is NSPanel),
              (workspaceWindows.allObjects.isEmpty || workspaceWindows.contains(window)) else {
            return .blocked
        }
        if let studyUndoHandler {
            return .studySession(studyUndoHandler)
        }
        if let libraryVM {
            return .workspace(libraryVM)
        }
        return .blocked
    }
}

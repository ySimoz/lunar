import AppKit
import SwiftUI

@MainActor
final class LunarAppDelegate: NSObject, NSApplicationDelegate {
    let menuBarController = PomodoroMenuBarController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        SearchFocusController.shared.install()
    }

    func applicationWillTerminate(_ notification: Notification) {
        SearchFocusController.shared.teardown()
        WorkspaceUndoController.shared.teardown()
        menuBarController.teardown()
    }
}

@MainActor
final class PomodoroMenuBarController: NSObject {
    static let preferenceKey = "lunar.showPomodoroInMenuBar"

    private weak var pomodoroVM: PomodoroViewModel?
    private var statusItem: NSStatusItem?
    private var defaultsObserver: NSObjectProtocol?
    private var l10n: L10n = L10n(.system)

    private let statusHeaderItem = NSMenuItem(title: "Focus — 25:00", action: nil, keyEquivalent: "")
    private let toggleItem = NSMenuItem(title: "Start", action: #selector(togglePlay), keyEquivalent: "")
    private let resetItem = NSMenuItem(title: "Reset", action: #selector(resetTimer), keyEquivalent: "")
    private let skipItem = NSMenuItem(title: "Skip", action: #selector(skipTimer), keyEquivalent: "")

    func configure(with pomodoroVM: PomodoroViewModel, l10n: L10n) {
        self.l10n = l10n
        guard self.pomodoroVM !== pomodoroVM else {
            sync()
            return
        }
        self.pomodoroVM = pomodoroVM
        pomodoroVM.onStatusChange = { [weak self] in
            self?.sync()
        }

        if defaultsObserver == nil {
            defaultsObserver = NotificationCenter.default.addObserver(
                forName: UserDefaults.didChangeNotification,
                object: UserDefaults.standard,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.sync()
                }
            }
        }
        sync()
    }

    func updateLanguage(_ l10n: L10n) {
        self.l10n = l10n
        sync()
    }

    func teardown() {
        if let observer = defaultsObserver {
            NotificationCenter.default.removeObserver(observer)
            defaultsObserver = nil
        }
        removeStatusItem()
    }

    func sync() {
        let isEnabled = UserDefaults.standard.object(forKey: Self.preferenceKey) as? Bool ?? true
        guard isEnabled, let pomodoroVM else {
            removeStatusItem()
            return
        }

        let item = statusItem ?? createStatusItem()
        if let button = item.button {
            let nextTitle = pomodoroVM.isRunning ? " \(pomodoroVM.formattedTime)" : ""
            let nextPos: NSControl.ImagePosition = pomodoroVM.isRunning ? .imageLeading : .imageOnly
            if button.title != nextTitle { button.title = nextTitle }
            if button.imagePosition != nextPos { button.imagePosition = nextPos }
        }

        let phaseLabel: String = switch pomodoroVM.mode {
        case .focus: l10n.modeFocus
        case .shortBreak: l10n.modeShortBreak
        case .longBreak: l10n.modeLongBreak
        }
        statusHeaderItem.title = "\(phaseLabel) — \(pomodoroVM.formattedTime)"
        toggleItem.title = pomodoroVM.isRunning ? l10n.pauseTimer : l10n.startTimer
        resetItem.title = l10n.resetTimer
        skipItem.title = l10n.skipTimer
    }

    private func createStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "timer", accessibilityDescription: l10n.focusTimerTitle)
            image?.isTemplate = true
            button.image = image
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        }

        let menu = NSMenu()
        statusHeaderItem.isEnabled = false
        toggleItem.target = self
        resetItem.target = self
        skipItem.target = self

        menu.addItem(statusHeaderItem)
        menu.addItem(.separator())
        menu.addItem(toggleItem)
        menu.addItem(resetItem)
        menu.addItem(skipItem)
        item.menu = menu

        self.statusItem = item
        return item
    }

    private func removeStatusItem() {
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    @objc private func togglePlay() { pomodoroVM?.togglePlay() }
    @objc private func resetTimer() { pomodoroVM?.reset() }
    @objc private func skipTimer() { pomodoroVM?.skip() }
}

@main
struct LunarApp: App {
    @NSApplicationDelegateAdaptor(LunarAppDelegate.self) private var appDelegate
    @State private var coreClient: RustCoreClient?
    @State private var startupError: String?
    @State private var libraryVM = LibraryViewModel()
    @State private var pomodoroVM = PomodoroViewModel()
    @State private var grapherVM = GrapherViewModel()
    @State private var undoController = WorkspaceUndoController.shared
    @State private var didScheduleWebKitWarmup = false

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
    }

    @MainActor
    private func bootCoreAndDataIfNeeded() async {
        if coreClient == nil && startupError == nil {
            do {
                let client = try RustCoreClient()
                self.coreClient = client
                libraryVM.configure(client: client)
                await libraryVM.loadAll()
                NSApplication.shared.appearance = SettingsViewModel.resolvedAppearance(
                    for: libraryVM.preferences.colorMode
                )
                pomodoroVM.soundEnabled = libraryVM.preferences.soundEnabled
                AppLanguage.syncAppleLanguagesPreference(libraryVM.preferences.appLanguage)
            } catch {
                startupError = error.localizedDescription
            }
        }
        SearchFocusController.shared.install()
        WorkspaceUndoController.shared.install(libraryVM: libraryVM)
        NativeMenuLocalizer.shared.apply(language: libraryVM.l10n.lang)
        appDelegate.menuBarController.configure(with: pomodoroVM, l10n: libraryVM.l10n)

        if !didScheduleWebKitWarmup {
            didScheduleWebKitWarmup = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                WebKitPrewarmer.warmUp()
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView(
                coreClient: coreClient,
                startupError: startupError,
                libraryVM: libraryVM,
                pomodoroVM: pomodoroVM,
                grapherVM: grapherVM,
                onRetryOpenCore: {
                    startupError = nil
                    coreClient = nil
                    Task { await bootCoreAndDataIfNeeded() }
                }
            )
            .frame(minWidth: 960, minHeight: 620)
            .environment(\.locale, libraryVM.l10n.locale)
            .environment(\.lunarHapticsEnabled, libraryVM.preferences.hapticsEnabled)
            .task {
                await bootCoreAndDataIfNeeded()
            }
            .onChange(of: libraryVM.preferences.language) { _, _ in
                AppLanguage.syncAppleLanguagesPreference(libraryVM.preferences.appLanguage)
                NativeMenuLocalizer.shared.apply(language: libraryVM.l10n.lang)
                appDelegate.menuBarController.updateLanguage(libraryVM.l10n)
                undoController.refreshMenuState()
            }
        }
        .defaultSize(width: 1200, height: 780)
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .undoRedo) {
                Button(undoController.undoTitle) {
                    undoController.handleUndo()
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!undoController.canUndo)

                Button(undoController.redoTitle) {
                    undoController.handleRedo()
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!undoController.canRedo)
            }

            CommandGroup(after: .newItem) {
                Divider()
                Menu(libraryVM.l10n.importDeckTitle) {
                    ForEach(IOFormat.importCases) { format in
                        Button(format.importMenuLabel) {
                            libraryVM.requestedDeckImportFormat = format
                        }
                    }
                }
                .disabled(coreClient == nil)

                Button("\(libraryVM.l10n.exportAction)...") {
                    libraryVM.requestedImportExportDeckId = nil
                    libraryVM.requestedImportExportTab = .export
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(coreClient == nil || libraryVM.decks.isEmpty)
            }
        }

        Settings {
            SettingsView(libraryVM: libraryVM, isCoreReady: coreClient != nil)
                .environment(\.locale, libraryVM.l10n.locale)
                .environment(\.lunarHapticsEnabled, libraryVM.preferences.hapticsEnabled)
        }
    }
}

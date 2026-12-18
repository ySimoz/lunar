import SwiftUI

private struct PendingDeckImport: Identifiable {
    let id = UUID()
    let format: IOFormat
    let fileURL: URL
}

/// Root `NavigationSplitView` shell with embedded Rust backend, borderless Liquid Glass toolbar,
/// optional plugins routing, and distraction-free study focus stage.
public struct ContentView: View {
    public let coreClient: (any CoreClientProtocol)?
    public let startupError: String?
    @Bindable var libraryVM: LibraryViewModel
    @Bindable var pomodoroVM: PomodoroViewModel
    @Bindable var grapherVM: GrapherViewModel
    public let onRetryOpenCore: () -> Void

    @State private var isCreatingDeck = false
    @State private var editingDeck: Deck?
    @State private var activeStudyRequest: StudyLaunchRequest?
    @State private var pendingDeckImport: PendingDeckImport?
    @Environment(\.colorScheme) private var colorScheme

    public init(
        coreClient: (any CoreClientProtocol)?,
        startupError: String? = nil,
        libraryVM: LibraryViewModel,
        pomodoroVM: PomodoroViewModel,
        grapherVM: GrapherViewModel = GrapherViewModel(),
        onRetryOpenCore: @escaping () -> Void = {}
    ) {
        self.coreClient = coreClient
        self.startupError = startupError
        self.libraryVM = libraryVM
        self.pomodoroVM = pomodoroVM
        self.grapherVM = grapherVM
        self.onRetryOpenCore = onRetryOpenCore
    }

    public var body: some View {
        ZStack {
            if let request = activeStudyRequest {
                StudySessionView(
                    request: request,
                    preferences: libraryVM.preferences,
                    client: coreClient,
                    onClose: {
                        withAnimation(LunarTokens.crossfadeAnimation) {
                            activeStudyRequest = nil
                        }
                    },
                    onSessionFinished: {
                        await libraryVM.loadAll()
                    }
                )
                .id(request.id)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity.combined(with: .scale(scale: 0.985)))
                .zIndex(1)
            } else {
                mainWorkspaceShell
                    .transition(.opacity)
            }
        }
        .animation(LunarTokens.crossfadeAnimation, value: activeStudyRequest != nil)
        .lunarWindowVibrancy()
        .background {
            WorkspaceWindowRegistrationView()
                .allowsHitTesting(false)
        }
        .sheet(isPresented: $isCreatingDeck) {
            DeckEditorSheet(
                existingSubjects: libraryVM.existingSubjects,
                l10n: libraryVM.l10n
            ) { title, description, category, chapters in
                Task {
                    if let created = await libraryVM.createDeck(
                        title: title,
                        description: description,
                        category: category,
                        chapters: chapters
                    ) {
                        libraryVM.selection = .deck(created.id)
                    }
                }
            }
        }
        .sheet(item: $editingDeck) { deck in
            DeckEditorSheet(
                existingDeck: deck,
                existingSubjects: libraryVM.existingSubjects,
                l10n: libraryVM.l10n
            ) { title, description, category, chapters in
                var updated = deck
                updated.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
                updated.description = description.trimmingCharacters(in: .whitespacesAndNewlines)
                updated.category = category
                updated.chapters = chapters
                Task {
                    await libraryVM.updateDeck(updated)
                }
            }
        }
        .sheet(item: $libraryVM.requestedImportExportTab) { tab in
            ImportExportSheet(
                decks: libraryVM.decks,
                initialDeckId: libraryVM.requestedImportExportDeckId ?? activeDeckIdForImportExport,
                lockedDeckId: libraryVM.requestedImportExportDeckId,
                initialTab: tab,
                client: coreClient,
                l10n: libraryVM.l10n
            ) { result in
                await libraryVM.loadAll()
                libraryVM.selection = .deck(result.deck.id)
            }
        }
        .onChange(of: libraryVM.requestedImportExportTab) { _, newValue in
            if newValue == nil {
                libraryVM.requestedImportExportDeckId = nil
            }
        }
        .onChange(of: libraryVM.requestedDeckImportFormat) { _, format in
            guard let format else { return }
            libraryVM.requestedDeckImportFormat = nil
            DeckImportFilePicker.chooseFile(for: format, l10n: libraryVM.l10n) { url in
                guard let url else { return }
                pendingDeckImport = PendingDeckImport(format: format, fileURL: url)
            }
        }
        .sheet(item: $pendingDeckImport) { pending in
            DeckImportSheet(
                format: pending.format,
                fileURL: pending.fileURL,
                existingSubjects: libraryVM.existingSubjects,
                client: coreClient,
                l10n: libraryVM.l10n
            ) { result in
                await libraryVM.loadAll()
                libraryVM.selection = .deck(result.deck.id)
            }
        }
    }

    private var mainWorkspaceShell: some View {
        let p = LunarPalette(for: colorScheme)
        let l10n = libraryVM.l10n

        return NavigationSplitView {
            SidebarView(libraryVM: libraryVM)
                .navigationSplitViewColumnWidth(min: 224, ideal: 248, max: 288)
        } detail: {
            detailContent
        }
        .toolbarBackground(.hidden, for: .windowToolbar)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if pomodoroVM.isRunning && libraryVM.selection != .focusTimer {
                    Button {
                        libraryVM.selection = .focusTimer
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "timer")
                                .font(.system(size: 11.5, weight: .medium))
                            Text(pomodoroVM.formattedTime)
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .monospacedDigit()
                        }
                        .foregroundStyle(p.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(p.raised.opacity(0.85), in: Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help(l10n.navFocusTimer)
                }
            }
        }
        .tint(p.accent)
        .onChange(of: libraryVM.selection) { _, _ in
            SearchFocusController.shared.resignSearchFocus()
        }
        .background {
            Button("") {
                if coreClient != nil {
                    isCreatingDeck = true
                }
            }
            .keyboardShortcut("n", modifiers: .command)
            .hidden()
        }
    }

    private func startStudy(_ request: StudyLaunchRequest) {
        withAnimation(LunarTokens.crossfadeAnimation) {
            activeStudyRequest = request
        }
    }

    private var activeDeckIdForImportExport: String? {
        if case .deck(let id) = libraryVM.selection {
            return id
        }
        return nil
    }

    @ViewBuilder
    private var detailContent: some View {
        if let startupError {
            ContentUnavailableView {
                Label(libraryVM.l10n.coreUnavailableTitle, systemImage: "exclamationmark.triangle")
            } description: {
                Text(startupError)
            } actions: {
                Button(libraryVM.l10n.retry, action: onRetryOpenCore)
                    .buttonStyle(LunarPrimaryButtonStyle())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if coreClient == nil {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            activeDestinationView
                .lunarSuppressTopScrollEdge()
        }
    }

    @ViewBuilder
    private var activeDestinationView: some View {
        switch libraryVM.selection ?? .today {
        case .today:
            DeckLibraryView(
                libraryVM: libraryVM,
                onNewDeck: { isCreatingDeck = true },
                onStartStudy: { startStudy($0) }
            )

        case .library:
            LibraryView(
                libraryVM: libraryVM,
                onNewDeck: { isCreatingDeck = true },
                onEditDeck: { editingDeck = $0 },
                onStartStudy: { startStudy($0) }
            )

        case .deck(let deckId):
            if let deck = libraryVM.deck(for: deckId) {
                DeckDetailView(
                    deck: deck,
                    libraryVM: libraryVM,
                    client: coreClient,
                    onEditDeck: { editingDeck = $0 },
                    onStartStudy: { startStudy($0) }
                )
            } else {
                ContentUnavailableView(
                    libraryVM.l10n.noDecksYet,
                    systemImage: "book.closed"
                )
            }

        case .analytics:
            AnalyticsView(libraryVM: libraryVM, client: coreClient)

        case .focusTimer:
            PomodoroView(pomodoroVM: pomodoroVM, l10n: libraryVM.l10n)

        case .plugins:
            PluginsWorkspaceView(libraryVM: libraryVM)

        case .plugin(let pluginID):
            if pluginID == LunarPluginID.grapher.rawValue {
                GrapherView(grapherVM: grapherVM, l10n: libraryVM.l10n)
            } else {
                PluginsWorkspaceView(libraryVM: libraryVM)
            }
        }
    }
}

private struct WorkspaceWindowRegistrationView: NSViewRepresentable {
    func makeNSView(context: Context) -> WorkspaceWindowHostView {
        WorkspaceWindowHostView()
    }

    func updateNSView(_ nsView: WorkspaceWindowHostView, context: Context) {
        if let window = nsView.window {
            WorkspaceUndoController.shared.registerWorkspaceWindow(window)
        }
    }
}

private final class WorkspaceWindowHostView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            WorkspaceUndoController.shared.registerWorkspaceWindow(window)
        }
    }
}

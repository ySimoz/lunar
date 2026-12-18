import CLunarCore
import Foundation

/// Direct embedded FFI client wrapping the Rust `lunar_core` static library (no child process, no HTTP).
public actor RustCoreClient: CoreClientProtocol {
    private nonisolated(unsafe) let storePtr: OpaquePointer
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    public init(databasePath: String? = nil) throws {
        let resolvedPath = databasePath ?? Self.defaultDatabasePath()
        let raw = try Self.openStore(path: resolvedPath)
        self.storePtr = raw
    }

    private nonisolated static func openStore(path: String) throws -> OpaquePointer {
        var errPtr: UnsafeMutablePointer<CChar>?
        guard let raw = path.withCString({ cPath in
            lunar_store_open(cPath, &errPtr)
        }) else {
            let msg = Self.takeString(errPtr) ?? "Failed to open Lunar SQLite store."
            throw CoreClientError.backendError(msg)
        }
        return raw
    }

    deinit {
        lunar_store_close(storePtr)
    }

    public static func defaultDatabasePath() -> String {
        if let envDB = ProcessInfo.processInfo.environment["LUNAR_DB_PATH"], !envDB.isEmpty {
            return envDB
        }
        let isDebugBundle = Bundle.main.bundleIdentifier?.hasSuffix(".debug") == true
        #if DEBUG
        let folder = "Lunar-Debug"
        #else
        let folder = isDebugBundle ? "Lunar-Debug" : "Lunar"
        #endif
        if let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            return appSupport
                .appendingPathComponent(folder, isDirectory: true)
                .appendingPathComponent("lunar.db")
                .path
        }
        return "lunar.db"
    }

    // MARK: - CoreClientProtocol

    public func health() async throws -> Bool {
        struct HealthPayload: Decodable { let status: String }
        let res: HealthPayload = try callJSON("health")
        return res.status == "ok"
    }

    public func listDecks() async throws -> [Deck] {
        try callJSON("list_decks")
    }

    public func createDeck(_ deck: Deck) async throws -> Deck {
        try callJSON("create_deck", body: deck)
    }

    public func updateDeck(id: String, _ deck: Deck) async throws -> Deck {
        struct Payload: Encodable { let id: String; let deck: Deck }
        return try callJSON("update_deck", body: Payload(id: id, deck: deck))
    }

    public func deleteDeck(id: String) async throws {
        struct Payload: Encodable { let id: String }
        _ = try callRaw("delete_deck", body: Payload(id: id))
    }

    public func reorderDecks(deckIds: [String]) async throws {
        struct Payload: Encodable { let deckIds: [String] }
        _ = try callRaw("reorder_decks", body: Payload(deckIds: deckIds))
    }

    public func listDeckCards(deckId: String) async throws -> [Flashcard] {
        try await listCards(deckId: deckId)
    }

    public func listCards(deckId: String? = nil) async throws -> [Flashcard] {
        struct Payload: Encodable { let deckId: String? }
        return try callJSON("list_cards", body: Payload(deckId: deckId))
    }

    public func createCard(_ card: Flashcard) async throws -> Flashcard {
        try callJSON("create_card", body: card)
    }

    public func updateCard(id: String, _ card: Flashcard) async throws -> Flashcard {
        struct Payload: Encodable { let id: String; let card: Flashcard }
        return try callJSON("update_card", body: Payload(id: id, card: card))
    }

    public func deleteCard(id: String) async throws {
        struct Payload: Encodable { let id: String }
        _ = try callRaw("delete_card", body: Payload(id: id))
    }

    public func reorderCards(deckId: String, cardIds: [String]) async throws {
        struct Payload: Encodable { let deckId: String; let cardIds: [String] }
        _ = try callRaw("reorder_cards", body: Payload(deckId: deckId, cardIds: cardIds))
    }

    public func reviewCard(id: String, rating: Int, durationMs: Int64? = nil) async throws -> Flashcard {
        struct Payload: Encodable { let id: String; let rating: Int; let durationMs: Int64? }
        return try callJSON("review_card", body: Payload(id: id, rating: rating, durationMs: durationMs))
    }

    public func undoReview(cardID: String) async throws -> Flashcard {
        struct Payload: Encodable { let id: String }
        return try callJSON("undo_review", body: Payload(id: cardID))
    }

    public func predictCard(id: String) async throws -> [String: IntervalPrediction] {
        struct Payload: Encodable { let id: String }
        return try callJSON("predict_card", body: Payload(id: id))
    }

    public func listSessions() async throws -> [StudySessionRecord] {
        try callJSON("list_sessions")
    }

    public func createSession(_ session: StudySessionRecord) async throws -> StudySessionRecord {
        try callJSON("create_session", body: session)
    }

    public func getActiveSession() async throws -> ActiveSessionState? {
        let raw = try callRaw("get_active_session")
        if raw.trimmingCharacters(in: .whitespacesAndNewlines) == "null" {
            return nil
        }
        return try decode(ActiveSessionState.self, from: raw)
    }

    public func saveActiveSession(_ state: ActiveSessionState) async throws -> ActiveSessionState {
        try callJSON("save_active_session", body: state)
    }

    public func clearActiveSession() async throws {
        _ = try callRaw("clear_active_session")
    }

    public func getPreferences() async throws -> UserPreferences {
        try callJSON("get_preferences")
    }

    public func updatePreferences(_ preferences: UserPreferences) async throws -> UserPreferences {
        try callJSON("update_preferences", body: preferences)
    }

    public func exportDeck(deckId: String, format: IOFormat) async throws -> ExportResult {
        struct Payload: Encodable { let deckId: String; let format: String }
        return try callJSON("export_deck", body: Payload(deckId: deckId, format: format.rawValue))
    }

    public func previewImport(_ request: ImportRequest) async throws -> ImportPreview {
        try callJSON("preview_import", body: request)
    }

    public func previewAPKG(_ data: Data) async throws -> ImportPreview {
        let json = try Self.ffiPreviewAPKG(storePtr: storePtr, data: data)
        return try decode(ImportPreview.self, from: json)
    }

    public func importCards(_ request: ImportRequest) async throws -> ImportResult {
        try callJSON("import_cards", body: request)
    }

    public func importAPKG(
        _ data: Data,
        deckId: String? = nil,
        deckName: String? = nil,
        skipDuplicates: Bool = true
    ) async throws -> ImportResult {
        try await importAPKG(
            data,
            deckId: deckId,
            deckName: deckName,
            category: nil,
            skipDuplicates: skipDuplicates
        )
    }

    public func importAPKG(
        _ data: Data,
        deckId: String? = nil,
        deckName: String? = nil,
        category: String? = nil,
        skipDuplicates: Bool = true
    ) async throws -> ImportResult {
        struct Opts: Encodable {
            let deckId: String?
            let deckName: String?
            let category: String?
            let skipDuplicates: Bool
        }
        let optsData = try encoder.encode(Opts(
            deckId: deckId,
            deckName: deckName,
            category: category,
            skipDuplicates: skipDuplicates
        ))
        guard let optsJSON = String(data: optsData, encoding: .utf8) else {
            throw CoreClientError.invalidPayload
        }

        let json = try Self.ffiImportAPKG(storePtr: storePtr, data: data, optsJSON: optsJSON)
        return try decode(ImportResult.self, from: json)
    }

    public func backupDatabase() async throws -> Data {
        try Self.ffiBackup(storePtr: storePtr)
    }

    public func restoreDatabase(_ data: Data) async throws -> RestoreResult {
        let json = try Self.ffiRestore(storePtr: storePtr, data: data)
        return try decode(RestoreResult.self, from: json)
    }

    public func getStats(days: Int = 30) async throws -> StatsSummary {
        struct Payload: Encodable { let days: Int }
        return try callJSON("get_stats", body: Payload(days: days))
    }

    @discardableResult
    public func transferCards(
        cardIds: [String],
        targetDeckId: String,
        targetTopic: String? = nil,
        targetIndex: Int? = nil
    ) async throws -> Int {
        struct TransferResponse: Decodable { let moved: Int }
        let req = TransferCardsRequest(
            cardIds: cardIds,
            targetDeckId: targetDeckId,
            targetTopic: targetTopic,
            targetIndex: targetIndex
        )
        let res: TransferResponse = try callJSON("transfer_cards", body: req)
        return res.moved
    }

    public func listConceptMaps() async throws -> [ConceptMap] {
        try callJSON("list_maps")
    }

    public func saveConceptMap(_ map: ConceptMap) async throws -> ConceptMap {
        try callJSON("save_map", body: map)
    }

    public func deleteConceptMap(id: String) async throws {
        struct Payload: Encodable { let id: String }
        _ = try callRaw("delete_map", body: Payload(id: id))
    }

    public func beginUndoGroup(action: String) async throws {
        struct Payload: Encodable { let action: String }
        _ = try callRaw("begin_undo_group", body: Payload(action: action))
    }

    public func endUndoGroup() async throws -> UndoState {
        try callJSON("end_undo_group")
    }

    public func getUndoState() async throws -> UndoState {
        try callJSON("get_undo_state")
    }

    public func undo() async throws -> UndoResult {
        try callJSON("undo")
    }

    public func redo() async throws -> UndoResult {
        try callJSON("redo")
    }

    // MARK: - FFI Helpers

    private func callJSON<Response: Decodable>(_ op: String) throws -> Response {
        let raw = try callRaw(op)
        return try decode(Response.self, from: raw)
    }

    private func callJSON<Body: Encodable, Response: Decodable>(_ op: String, body: Body) throws -> Response {
        let raw = try callRaw(op, body: body)
        return try decode(Response.self, from: raw)
    }

    private func callRaw(_ op: String, payloadJSON: String = "{}") throws -> String {
        try Self.ffiCall(storePtr: storePtr, op: op, payloadJSON: payloadJSON)
    }

    private nonisolated static func ffiCall(
        storePtr: OpaquePointer,
        op: String,
        payloadJSON: String
    ) throws -> String {
        var errPtr: UnsafeMutablePointer<CChar>?
        let resPtr: UnsafeMutablePointer<CChar>? = op.withCString { cOp in
            payloadJSON.withCString { cPayload in
                lunar_store_call(storePtr, cOp, cPayload, &errPtr)
            }
        }
        if let err = takeString(errPtr) {
            throw CoreClientError.backendError(err)
        }
        guard let json = takeString(resPtr) else {
            throw CoreClientError.backendError("Empty response for \(op).")
        }
        return json
    }

    private nonisolated static func ffiImportAPKG(
        storePtr: OpaquePointer,
        data: Data,
        optsJSON: String
    ) throws -> String {
        var errPtr: UnsafeMutablePointer<CChar>?
        let resPtr: UnsafeMutablePointer<CChar>? = data.withUnsafeBytes { rawBuf in
            let base = rawBuf.bindMemory(to: UInt8.self).baseAddress
            return optsJSON.withCString { cOpts in
                lunar_store_import_apkg(storePtr, base, data.count, cOpts, &errPtr)
            }
        }
        if let err = takeString(errPtr) {
            throw CoreClientError.backendError(err)
        }
        guard let json = takeString(resPtr) else {
            throw CoreClientError.backendError("Empty response from import_apkg.")
        }
        return json
    }

    private nonisolated static func ffiPreviewAPKG(
        storePtr: OpaquePointer,
        data: Data
    ) throws -> String {
        var errPtr: UnsafeMutablePointer<CChar>?
        let resPtr: UnsafeMutablePointer<CChar>? = data.withUnsafeBytes { rawBuf in
            let base = rawBuf.bindMemory(to: UInt8.self).baseAddress
            return lunar_store_preview_apkg(storePtr, base, data.count, nil, &errPtr)
        }
        if let err = takeString(errPtr) {
            throw CoreClientError.backendError(err)
        }
        guard let json = takeString(resPtr) else {
            throw CoreClientError.backendError("Empty response from preview_apkg.")
        }
        return json
    }

    private nonisolated static func ffiBackup(storePtr: OpaquePointer) throws -> Data {
        var len: Int = 0
        var errPtr: UnsafeMutablePointer<CChar>?
        let bytesPtr = lunar_store_backup(storePtr, &len, &errPtr)
        if let err = takeString(errPtr) {
            throw CoreClientError.backendError(err)
        }
        guard let bytesPtr, len > 0 else {
            throw CoreClientError.backendError("Empty backup snapshot.")
        }
        defer { lunar_free_bytes(bytesPtr, len) }
        return Data(bytes: bytesPtr, count: len)
    }

    private nonisolated static func ffiRestore(storePtr: OpaquePointer, data: Data) throws -> String {
        var errPtr: UnsafeMutablePointer<CChar>?
        let resPtr: UnsafeMutablePointer<CChar>? = data.withUnsafeBytes { rawBuf in
            let base = rawBuf.bindMemory(to: UInt8.self).baseAddress
            return lunar_store_restore(storePtr, base, data.count, &errPtr)
        }
        if let err = takeString(errPtr) {
            throw CoreClientError.backendError(err)
        }
        guard let json = takeString(resPtr) else {
            throw CoreClientError.backendError("Empty response from restore.")
        }
        return json
    }

    private func callRaw<Body: Encodable>(_ op: String, body: Body) throws -> String {
        let data = try encoder.encode(body)
        guard let payload = String(data: data, encoding: .utf8) else {
            throw CoreClientError.invalidPayload
        }
        return try callRaw(op, payloadJSON: payload)
    }

    private func decode<T: Decodable>(_ type: T.Type, from json: String) throws -> T {
        guard let data = json.data(using: .utf8) else {
            throw CoreClientError.decodingError("Invalid UTF-8")
        }
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw CoreClientError.decodingError(error.localizedDescription)
        }
    }

    private nonisolated static func takeString(_ ptr: UnsafeMutablePointer<CChar>?) -> String? {
        guard let ptr else { return nil }
        defer { lunar_free_string(ptr) }
        return String(cString: ptr)
    }
}

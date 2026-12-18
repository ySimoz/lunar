import Foundation
import UniformTypeIdentifiers

/// Complexity tier of a deck or flashcard.
public enum Difficulty: String, Codable, CaseIterable, Sendable, Identifiable {
    case easy
    case medium
    case hard
    case master

    public var id: String { rawValue }

    public func displayName(in l10n: L10n = L10n(.system)) -> String {
        l10n.difficultyName(rawValue)
    }

    public var displayName: String {
        switch self {
        case .easy: "Easy"
        case .medium: "Medium"
        case .hard: "Hard"
        case .master: "Master"
        }
    }
}

/// Study session mode (standard SM-2 spaced repetition).
public enum StudyMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case standard

    public var id: String { rawValue }
}

/// Progressive-reveal hint step on a card.
public struct CardLayer: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var content: String

    public init(id: String = UUID().uuidString, title: String = "", content: String = "") {
        self.id = id
        self.title = title
        self.content = content
    }
}

/// Single spaced-repetition rating event.
public struct ReviewLog: Codable, Hashable, Sendable, Identifiable {
    public var timestamp: String
    public var rating: Int
    public var intervalDays: Int
    public var durationMs: Int64?

    public var id: String { "\(timestamp)-\(rating)-\(intervalDays)" }

    public init(timestamp: String, rating: Int, intervalDays: Int, durationMs: Int64? = nil) {
        self.timestamp = timestamp
        self.rating = rating
        self.intervalDays = intervalDays
        self.durationMs = durationMs
    }
}

/// Flashcard deck entity supporting any academic discipline (Law, Math, Sciences, Humanities, custom).
public struct Deck: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var userId: String
    public var title: String
    public var description: String
    public var category: String
    public var color: String
    public var cardCount: Int
    public var dueCount: Int
    public var chapters: [String]
    public var createdAt: String
    public var updatedAt: String

    public init(
        id: String = "",
        userId: String = "default",
        title: String,
        description: String = "",
        category: String = "General",
        color: String = "slate",
        cardCount: Int = 0,
        dueCount: Int = 0,
        chapters: [String] = [],
        createdAt: String = "",
        updatedAt: String = ""
    ) {
        self.id = id
        self.userId = userId
        self.title = title
        self.description = description
        self.category = category
        self.color = color
        self.cardCount = cardCount
        self.dueCount = dueCount
        self.chapters = chapters
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, userId, title, description, category, color
        case cardCount, dueCount, chapters, createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        userId = try c.decodeIfPresent(String.self, forKey: .userId) ?? "default"
        title = try c.decode(String.self, forKey: .title)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        let rawCat = try c.decodeIfPresent(String.self, forKey: .category) ?? "General"
        category = rawCat.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "General" : rawCat
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? "slate"
        cardCount = try c.decodeIfPresent(Int.self, forKey: .cardCount) ?? 0
        dueCount = try c.decodeIfPresent(Int.self, forKey: .dueCount) ?? 0
        chapters = try c.decodeIfPresent([String].self, forKey: .chapters) ?? []
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt) ?? ""
    }
}

/// Learning stage classification matching Rust `srs::get_card_mastery_status`.
public enum CardMasteryStage: String, Sendable, CaseIterable {
    case new
    case learning
    case reviewing
    case mastered

    public func label(in l10n: L10n = L10n(.system)) -> String {
        switch self {
        case .new: l10n.stageNew
        case .learning: l10n.stageLearning
        case .reviewing: l10n.stageReviewing
        case .mastered: l10n.stageMastered
        }
    }
}

/// Multi-layer flashcard and SM-2 scheduling state.
public struct Flashcard: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var deckId: String
    public var userId: String
    public var topic: String
    public var order: Int
    public var cardType: String
    public var front: String
    public var back: String
    public var layers: [CardLayer]
    public var explanation: String
    public var difficulty: Difficulty
    public var tags: [String]
    public var repetition: Int
    public var intervalDays: Int
    public var easeFactor: Double
    public var nextReviewDate: String
    public var lastReviewed: String
    public var totalReviews: Int
    public var correctCount: Int
    public var incorrectCount: Int
    public var history: [ReviewLog]
    public var createdAt: String
    public var updatedAt: String

    public init(
        id: String = "",
        deckId: String,
        userId: String = "default",
        topic: String = "",
        order: Int = 0,
        cardType: String = "",
        front: String,
        back: String,
        layers: [CardLayer] = [],
        explanation: String = "",
        difficulty: Difficulty = .medium,
        tags: [String] = [],
        repetition: Int = 0,
        intervalDays: Int = 1,
        easeFactor: Double = 2.5,
        nextReviewDate: String = "",
        lastReviewed: String = "",
        totalReviews: Int = 0,
        correctCount: Int = 0,
        incorrectCount: Int = 0,
        history: [ReviewLog] = [],
        createdAt: String = "",
        updatedAt: String = ""
    ) {
        self.id = id
        self.deckId = deckId
        self.userId = userId
        self.topic = topic
        self.order = order
        self.cardType = cardType
        self.front = front
        self.back = back
        self.layers = layers
        self.explanation = explanation
        self.difficulty = difficulty
        self.tags = tags
        self.repetition = repetition
        self.intervalDays = intervalDays
        self.easeFactor = easeFactor
        self.nextReviewDate = nextReviewDate
        self.lastReviewed = lastReviewed
        self.totalReviews = totalReviews
        self.correctCount = correctCount
        self.incorrectCount = incorrectCount
        self.history = history
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, deckId, userId, topic, order, cardType, front, back
        case layers, explanation, difficulty, tags
        case repetition, intervalDays, easeFactor, nextReviewDate, lastReviewed
        case totalReviews, correctCount, incorrectCount, history
        case createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        deckId = try c.decode(String.self, forKey: .deckId)
        userId = try c.decodeIfPresent(String.self, forKey: .userId) ?? "default"
        topic = try c.decodeIfPresent(String.self, forKey: .topic) ?? ""
        order = try c.decodeIfPresent(Int.self, forKey: .order) ?? 0
        cardType = try c.decodeIfPresent(String.self, forKey: .cardType) ?? ""
        front = try c.decode(String.self, forKey: .front)
        back = try c.decode(String.self, forKey: .back)
        layers = try c.decodeIfPresent([CardLayer].self, forKey: .layers) ?? []
        explanation = try c.decodeIfPresent(String.self, forKey: .explanation) ?? ""
        difficulty = try c.decodeIfPresent(Difficulty.self, forKey: .difficulty) ?? .medium
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        repetition = try c.decodeIfPresent(Int.self, forKey: .repetition) ?? 0
        intervalDays = try c.decodeIfPresent(Int.self, forKey: .intervalDays) ?? 1
        easeFactor = try c.decodeIfPresent(Double.self, forKey: .easeFactor) ?? 2.5
        nextReviewDate = try c.decodeIfPresent(String.self, forKey: .nextReviewDate) ?? ""
        lastReviewed = try c.decodeIfPresent(String.self, forKey: .lastReviewed) ?? ""
        totalReviews = try c.decodeIfPresent(Int.self, forKey: .totalReviews) ?? 0
        correctCount = try c.decodeIfPresent(Int.self, forKey: .correctCount) ?? 0
        incorrectCount = try c.decodeIfPresent(Int.self, forKey: .incorrectCount) ?? 0
        history = try c.decodeIfPresent([ReviewLog].self, forKey: .history) ?? []
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt) ?? ""
    }

    public func isDue(relativeTo now: Date = Date()) -> Bool {
        if nextReviewDate.isEmpty || totalReviews == 0 {
            return true
        }
        guard let dueAt = ISO8601DateFormatter.lunarParse(nextReviewDate) else {
            return true
        }
        return dueAt <= now
    }

    public var masteryStage: CardMasteryStage {
        if totalReviews == 0 {
            return .new
        }
        if repetition < 2 {
            return .learning
        }
        let accuracy = Double(correctCount) / Double(max(1, totalReviews))
        if intervalDays >= 21 && accuracy >= 0.8 {
            return .mastered
        }
        return .reviewing
    }

    public var accuracyPercent: Int? {
        guard totalReviews > 0 else { return nil }
        return Int((Double(correctCount) / Double(totalReviews) * 100.0).rounded())
    }

    public var formattedInterval: String {
        Self.formatIntervalDays(intervalDays)
    }

    public static func formatIntervalDays(_ days: Int) -> String {
        if days <= 0 { return "< 1d" }
        if days == 1 { return "1d" }
        if days < 30 { return "\(days)d" }
        if days < 365 {
            return formatScaled(Double(days) / 30.0, unit: "mo")
        }
        return formatScaled(Double(days) / 365.0, unit: "y")
    }

    private static func formatScaled(_ value: Double, unit: String) -> String {
        let rounded = (value * 10).rounded() / 10
        if rounded.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(rounded))\(unit)"
        }
        return String(format: "%.1f%@", rounded, unit)
    }
}

/// Completed study session record.
public struct StudySessionRecord: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var userId: String
    public var mode: StudyMode
    public var deckIds: [String]
    public var deckTitles: [String]
    public var cardsReviewed: Int
    public var correctCount: Int
    public var incorrectCount: Int
    public var durationSeconds: Int
    public var completedAt: String

    public init(
        id: String = "",
        userId: String = "default",
        mode: StudyMode = .standard,
        deckIds: [String] = [],
        deckTitles: [String] = [],
        cardsReviewed: Int = 0,
        correctCount: Int = 0,
        incorrectCount: Int = 0,
        durationSeconds: Int = 0,
        completedAt: String = ""
    ) {
        self.id = id
        self.userId = userId
        self.mode = mode
        self.deckIds = deckIds
        self.deckTitles = deckTitles
        self.cardsReviewed = cardsReviewed
        self.correctCount = correctCount
        self.incorrectCount = incorrectCount
        self.durationSeconds = durationSeconds
        self.completedAt = completedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, userId, mode, deckIds, deckTitles, cardsReviewed
        case correctCount, incorrectCount, durationSeconds, completedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        userId = try c.decodeIfPresent(String.self, forKey: .userId) ?? "default"
        mode = (try? c.decodeIfPresent(StudyMode.self, forKey: .mode)) ?? .standard
        deckIds = try c.decodeIfPresent([String].self, forKey: .deckIds) ?? []
        deckTitles = try c.decodeIfPresent([String].self, forKey: .deckTitles) ?? []
        cardsReviewed = try c.decodeIfPresent(Int.self, forKey: .cardsReviewed) ?? 0
        correctCount = try c.decodeIfPresent(Int.self, forKey: .correctCount) ?? 0
        incorrectCount = try c.decodeIfPresent(Int.self, forKey: .incorrectCount) ?? 0
        durationSeconds = try c.decodeIfPresent(Int.self, forKey: .durationSeconds) ?? 0
        completedAt = try c.decodeIfPresent(String.self, forKey: .completedAt) ?? ""
    }
}

/// Crash-recovery snapshot of an active study session.
public struct ActiveSessionState: Codable, Hashable, Sendable {
    public var sessionId: String
    public var deckId: String?
    public var deckIds: [String]
    public var mode: StudyMode
    public var currentIndex: Int
    public var cardIds: [String]
    public var reviewedCardIds: [String]
    public var correctCount: Int
    public var incorrectCount: Int
    public var startedAt: String

    public init(
        sessionId: String,
        deckId: String? = nil,
        deckIds: [String] = [],
        mode: StudyMode = .standard,
        currentIndex: Int = 0,
        cardIds: [String] = [],
        reviewedCardIds: [String] = [],
        correctCount: Int = 0,
        incorrectCount: Int = 0,
        startedAt: String = ""
    ) {
        self.sessionId = sessionId
        self.deckId = deckId
        self.deckIds = deckIds
        self.mode = mode
        self.currentIndex = currentIndex
        self.cardIds = cardIds
        self.reviewedCardIds = reviewedCardIds
        self.correctCount = correctCount
        self.incorrectCount = incorrectCount
        self.startedAt = startedAt
    }

    enum CodingKeys: String, CodingKey {
        case sessionId, deckId, deckIds, mode, currentIndex
        case cardIds, reviewedCardIds, correctCount, incorrectCount, startedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessionId = try c.decode(String.self, forKey: .sessionId)
        deckId = try c.decodeIfPresent(String.self, forKey: .deckId)
        deckIds = try c.decodeIfPresent([String].self, forKey: .deckIds) ?? []
        mode = (try? c.decodeIfPresent(StudyMode.self, forKey: .mode)) ?? .standard
        currentIndex = try c.decodeIfPresent(Int.self, forKey: .currentIndex) ?? 0
        cardIds = try c.decodeIfPresent([String].self, forKey: .cardIds) ?? []
        reviewedCardIds = try c.decodeIfPresent([String].self, forKey: .reviewedCardIds) ?? []
        correctCount = try c.decodeIfPresent(Int.self, forKey: .correctCount) ?? 0
        incorrectCount = try c.decodeIfPresent(Int.self, forKey: .incorrectCount) ?? 0
        startedAt = try c.decodeIfPresent(String.self, forKey: .startedAt) ?? ""
    }
}

/// Persisted display, localization, haptics, audio, and optional plugin preferences.
public struct UserPreferences: Codable, Hashable, Sendable {
    public var fontFamily: String
    public var fontSize: String
    public var colorMode: String
    public var language: String
    public var soundEnabled: Bool
    public var hapticsEnabled: Bool
    public var autoRevealSteps: Bool
    public var enabledPlugins: [String]
    public var clockStyle: String

    public init(
        fontFamily: String = "new-york",
        fontSize: String = "base",
        colorMode: String = "dark",
        language: String = "system",
        soundEnabled: Bool = true,
        hapticsEnabled: Bool = true,
        autoRevealSteps: Bool = false,
        enabledPlugins: [String] = [],
        clockStyle: String = "circular"
    ) {
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.colorMode = colorMode
        self.language = language
        self.soundEnabled = soundEnabled
        self.hapticsEnabled = hapticsEnabled
        self.autoRevealSteps = autoRevealSteps
        self.enabledPlugins = enabledPlugins
        self.clockStyle = clockStyle
    }

    enum CodingKeys: String, CodingKey {
        case fontFamily, fontSize, colorMode, language, soundEnabled
        case hapticsEnabled, autoRevealSteps, enabledPlugins, clockStyle
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fontFamily = try c.decodeIfPresent(String.self, forKey: .fontFamily) ?? "new-york"
        fontSize = try c.decodeIfPresent(String.self, forKey: .fontSize) ?? "base"
        colorMode = try c.decodeIfPresent(String.self, forKey: .colorMode) ?? "dark"
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? "system"
        soundEnabled = try c.decodeIfPresent(Bool.self, forKey: .soundEnabled) ?? true
        hapticsEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? true
        autoRevealSteps = try c.decodeIfPresent(Bool.self, forKey: .autoRevealSteps) ?? false
        enabledPlugins = try c.decodeIfPresent([String].self, forKey: .enabledPlugins) ?? []
        clockStyle = try c.decodeIfPresent(String.self, forKey: .clockStyle) ?? "circular"
    }

    public var appLanguage: AppLanguage {
        AppLanguage(rawValue: language) ?? .system
    }

    public var l10n: L10n {
        L10n(appLanguage)
    }
}

/// Spatial concept map record prepared for the upcoming Map Maker tool.
public struct ConceptMap: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var deckId: String?
    public var title: String
    public var nodesJson: String
    public var edgesJson: String
    public var createdAt: String
    public var updatedAt: String

    public init(
        id: String = "",
        deckId: String? = nil,
        title: String,
        nodesJson: String = "[]",
        edgesJson: String = "[]",
        createdAt: String = "",
        updatedAt: String = ""
    ) {
        self.id = id
        self.deckId = deckId
        self.title = title
        self.nodesJson = nodesJson
        self.edgesJson = edgesJson
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// Projected next interval for a rating button.
public struct IntervalPrediction: Codable, Hashable, Sendable {
    public var days: Int
    public var label: String

    public init(days: Int, label: String) {
        self.days = days
        self.label = label
    }
}

// MARK: - Import / Export Models

public enum IOFormat: String, Codable, CaseIterable, Sendable, Identifiable {
    case markdown = "md"
    case anki = "anki"
    case csv = "csv"
    case json = "json"
    case apkg = "apkg"

    public static let exportCases: [IOFormat] = [.markdown, .anki, .csv, .json]
    public static let importCases: [IOFormat] = [.markdown, .anki, .csv, .json, .apkg]

    public var id: String { rawValue }

    public var supportsExport: Bool {
        self != .apkg
    }

    public var displayName: String {
        switch self {
        case .markdown: "Markdown"
        case .anki: "Anki TSV"
        case .csv: "CSV"
        case .json: "JSON"
        case .apkg: "Anki (.apkg)"
        }
    }

    public var fileExtension: String {
        switch self {
        case .markdown: "md"
        case .anki: "txt"
        case .csv: "csv"
        case .json: "json"
        case .apkg: "apkg"
        }
    }

    public var contentType: UTType {
        switch self {
        case .markdown: UTType(filenameExtension: "md", conformingTo: .plainText) ?? .plainText
        case .anki: .plainText
        case .csv: .commaSeparatedText
        case .json: .json
        case .apkg: UTType(filenameExtension: "apkg") ?? .data
        }
    }

    public var allowedExportContentTypes: [UTType] {
        switch self {
        case .markdown: [contentType]
        case .anki: [.plainText, .tabSeparatedText]
        case .csv: [.commaSeparatedText]
        case .json: [.json]
        case .apkg: [contentType]
        }
    }

    public var allowedImportContentTypes: [UTType] {
        switch self {
        case .markdown:
            let types = ["md", "markdown"].compactMap { UTType(filenameExtension: $0) }
            return types.isEmpty ? [.plainText] : types
        case .anki:
            return [.tabSeparatedText, .plainText]
        case .csv:
            return [.commaSeparatedText]
        case .json:
            return [.json]
        case .apkg:
            if let apkg = UTType(filenameExtension: "apkg") {
                return [apkg]
            }
            return [.data]
        }
    }

    public var importMenuLabel: String {
        switch self {
        case .markdown: "Markdown (.md)"
        case .anki: "Anki TSV (.tsv, .txt)"
        case .csv: "CSV (.csv)"
        case .json: "JSON (.json)"
        case .apkg: "Anki Package (.apkg)"
        }
    }

    public var menuIconName: String {
        switch self {
        case .markdown: "doc.text"
        case .anki: "list.bullet.rectangle"
        case .csv: "tablecells"
        case .json: "curlybraces"
        case .apkg: "archivebox"
        }
    }

    public static func detect(from url: URL) -> IOFormat? {
        switch url.pathExtension.lowercased() {
        case "md", "markdown": return .markdown
        case "csv": return .csv
        case "tsv", "txt": return .anki
        case "json": return .json
        case "apkg": return .apkg
        default: return nil
        }
    }
}

public struct RestoreResult: Codable, Hashable, Sendable {
    public var decks: Int
    public var cards: Int

    public init(decks: Int, cards: Int) {
        self.decks = decks
        self.cards = cards
    }
}

public struct ExportResult: Codable, Hashable, Sendable {
    public var filename: String
    public var content: String
    public var mimeType: String

    public init(filename: String, content: String, mimeType: String) {
        self.filename = filename
        self.content = content
        self.mimeType = mimeType
    }
}

public struct ImportRequest: Codable, Hashable, Sendable {
    public var format: String
    public var content: String
    public var targetDeckId: String?
    public var newDeckTitle: String?
    public var category: String?
    public var targetTopic: String?

    public init(
        format: IOFormat,
        content: String,
        targetDeckId: String? = nil,
        newDeckTitle: String? = nil,
        category: String? = nil,
        targetTopic: String? = nil
    ) {
        self.format = format.rawValue
        self.content = content
        self.targetDeckId = targetDeckId
        self.newDeckTitle = newDeckTitle
        self.category = category
        self.targetTopic = targetTopic
    }
}

public struct ImportResult: Codable, Hashable, Sendable {
    public var deck: Deck
    public var importedCount: Int
    public var cards: [Flashcard]

    public init(deck: Deck, importedCount: Int, cards: [Flashcard]) {
        self.deck = deck
        self.importedCount = importedCount
        self.cards = cards
    }
}

public struct ImportPreview: Codable, Hashable, Sendable {
    public var detectedDeckTitle: String?
    public var detectedDescription: String
    public var detectedCategory: String?
    public var cardCount: Int
    public var uniqueCardCount: Int
    public var duplicateCount: Int
    public var chapters: [String]
    public var layeredCardCount: Int
    public var taggedCardCount: Int

    public init(
        detectedDeckTitle: String? = nil,
        detectedDescription: String = "",
        detectedCategory: String? = nil,
        cardCount: Int,
        uniqueCardCount: Int? = nil,
        duplicateCount: Int = 0,
        chapters: [String] = [],
        layeredCardCount: Int = 0,
        taggedCardCount: Int = 0
    ) {
        self.detectedDeckTitle = detectedDeckTitle
        self.detectedDescription = detectedDescription
        self.detectedCategory = detectedCategory
        self.cardCount = cardCount
        self.uniqueCardCount = uniqueCardCount ?? cardCount
        self.duplicateCount = duplicateCount
        self.chapters = chapters
        self.layeredCardCount = layeredCardCount
        self.taggedCardCount = taggedCardCount
    }
}

public struct TransferCardsRequest: Codable, Hashable, Sendable {
    public var cardIds: [String]
    public var targetDeckId: String
    public var targetTopic: String?
    public var targetIndex: Int?

    public init(
        cardIds: [String],
        targetDeckId: String,
        targetTopic: String? = nil,
        targetIndex: Int? = nil
    ) {
        self.cardIds = cardIds
        self.targetDeckId = targetDeckId
        self.targetTopic = targetTopic
        self.targetIndex = targetIndex
    }
}

// MARK: - Analytics & Streaks Models

public struct MasteryPipeline: Codable, Hashable, Sendable {
    public var newCount: Int
    public var learningCount: Int
    public var reviewCount: Int
    public var masteredCount: Int
    public var masteredPercent: Int

    public init(
        newCount: Int = 0,
        learningCount: Int = 0,
        reviewCount: Int = 0,
        masteredCount: Int = 0,
        masteredPercent: Int = 0
    ) {
        self.newCount = newCount
        self.learningCount = learningCount
        self.reviewCount = reviewCount
        self.masteredCount = masteredCount
        self.masteredPercent = masteredPercent
    }
}

public struct DeckBreakdown: Codable, Hashable, Sendable, Identifiable {
    public var deckId: String
    public var title: String
    public var totalCards: Int
    public var dueCards: Int
    public var masteredCards: Int
    public var masteredPercent: Int
    public var averageEase: Double

    public var id: String { deckId }

    public init(
        deckId: String,
        title: String,
        totalCards: Int = 0,
        dueCards: Int = 0,
        masteredCards: Int = 0,
        masteredPercent: Int = 0,
        averageEase: Double = 2.5
    ) {
        self.deckId = deckId
        self.title = title
        self.totalCards = totalCards
        self.dueCards = dueCards
        self.masteredCards = masteredCards
        self.masteredPercent = masteredPercent
        self.averageEase = averageEase
    }
}

public struct DailyActivity: Codable, Hashable, Sendable, Identifiable {
    public var date: String
    public var reviews: Int
    public var correct: Int
    public var studySeconds: Int

    public var id: String { date }

    public var parsedDate: Date? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: date)
    }

    public init(date: String, reviews: Int = 0, correct: Int = 0, studySeconds: Int = 0) {
        self.date = date
        self.reviews = reviews
        self.correct = correct
        self.studySeconds = studySeconds
    }
}

public struct StatsSummary: Codable, Hashable, Sendable {
    public var totalCards: Int
    public var dueCards: Int
    public var totalReviews: Int
    public var totalCorrect: Int
    public var retentionRate: Int
    public var totalStudySeconds: Int
    public var currentStreakDays: Int
    public var longestStreakDays: Int
    public var masteryPipeline: MasteryPipeline
    public var deckBreakdown: [DeckBreakdown]
    public var dailyActivity: [DailyActivity]

    public init(
        totalCards: Int = 0,
        dueCards: Int = 0,
        totalReviews: Int = 0,
        totalCorrect: Int = 0,
        retentionRate: Int = 0,
        totalStudySeconds: Int = 0,
        currentStreakDays: Int = 0,
        longestStreakDays: Int = 0,
        masteryPipeline: MasteryPipeline = MasteryPipeline(),
        deckBreakdown: [DeckBreakdown] = [],
        dailyActivity: [DailyActivity] = []
    ) {
        self.totalCards = totalCards
        self.dueCards = dueCards
        self.totalReviews = totalReviews
        self.totalCorrect = totalCorrect
        self.retentionRate = retentionRate
        self.totalStudySeconds = totalStudySeconds
        self.currentStreakDays = currentStreakDays
        self.longestStreakDays = longestStreakDays
        self.masteryPipeline = masteryPipeline
        self.deckBreakdown = deckBreakdown
        self.dailyActivity = dailyActivity
    }
}

public struct UndoState: Codable, Equatable, Sendable {
    public var canUndo: Bool
    public var canRedo: Bool
    public var undoAction: String?
    public var redoAction: String?

    public init(
        canUndo: Bool = false,
        canRedo: Bool = false,
        undoAction: String? = nil,
        redoAction: String? = nil
    ) {
        self.canUndo = canUndo
        self.canRedo = canRedo
        self.undoAction = undoAction
        self.redoAction = redoAction
    }
}

public struct UndoResult: Codable, Equatable, Sendable {
    public var action: String
    public var restoredDeckId: String?
    public var state: UndoState

    public init(action: String, restoredDeckId: String? = nil, state: UndoState) {
        self.action = action
        self.restoredDeckId = restoredDeckId
        self.state = state
    }
}

extension ISO8601DateFormatter {
    static func lunarParse(_ raw: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFractional.date(from: raw) {
            return d
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: raw)
    }

    static func lunarShortDate(_ raw: String, locale: Locale = .current) -> String {
        guard !raw.isEmpty, let date = lunarParse(raw) else { return "—" }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

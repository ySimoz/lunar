import Foundation
import Observation

/// Coordinates file loading, dry-run analysis via `CoreClientProtocol`, and new-deck import from a chosen file.
@Observable
@MainActor
public final class DeckImportViewModel {
    public let format: IOFormat
    public let existingSubjects: [String]

    public private(set) var fileURL: URL
    public private(set) var filename: String
    public private(set) var fileByteCount: Int = 0
    public private(set) var textContent: String?
    public private(set) var binaryData: Data?
    public private(set) var preview: ImportPreview?
    public private(set) var isAnalyzing: Bool = false
    public private(set) var analysisError: String?
    public private(set) var isTitleDetectedFromFile: Bool = false
    public private(set) var initialSuggestedTitle: String = ""

    public var deckTitle: String = ""
    public var subject: String = ""
    public var skipDuplicates: Bool = true

    public private(set) var isImporting: Bool = false
    public var importError: String?

    private let client: (any CoreClientProtocol)?

    public init(
        format: IOFormat,
        fileURL: URL,
        existingSubjects: [String] = [],
        client: (any CoreClientProtocol)? = nil
    ) {
        self.format = format
        self.fileURL = fileURL
        self.filename = fileURL.lastPathComponent
        self.existingSubjects = existingSubjects
        self.client = client
    }

    public var effectiveCardCount: Int {
        guard let preview else { return 0 }
        return format == .apkg && skipDuplicates ? preview.uniqueCardCount : preview.cardCount
    }

    public var isUsingSuggestedTitle: Bool {
        let trimmed = deckTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return !initialSuggestedTitle.isEmpty && trimmed == initialSuggestedTitle
    }

    public var resolvedCategory: String {
        let trimmed = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if LibraryViewModel.subjectKey(for: trimmed) == "general" {
            return "General"
        }
        return trimmed
    }

    public var canImport: Bool {
        preview != nil
            && effectiveCardCount > 0
            && !deckTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isAnalyzing
            && !isImporting
    }

    public func loadAndAnalyze(from url: URL) async {
        fileURL = url
        filename = url.lastPathComponent
        preview = nil
        analysisError = nil
        importError = nil
        isAnalyzing = true
        defer { isAnalyzing = false }

        do {
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }

            let analyzedPreview: ImportPreview
            if format == .apkg {
                let data = try Data(contentsOf: url)
                binaryData = data
                textContent = nil
                fileByteCount = data.count
                guard let client else {
                    throw CoreClientError.storeClosed
                }
                analyzedPreview = try await client.previewAPKG(data)
            } else {
                var text = try String(contentsOf: url, encoding: .utf8)
                if text.hasPrefix("\u{FEFF}") {
                    text.removeFirst()
                }
                textContent = text
                binaryData = nil
                fileByteCount = text.utf8.count
                guard let client else {
                    throw CoreClientError.storeClosed
                }
                analyzedPreview = try await client.previewImport(
                    ImportRequest(format: format, content: text)
                )
            }

            preview = analyzedPreview

            if let detected = analyzedPreview.detectedDeckTitle?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !detected.isEmpty
            {
                initialSuggestedTitle = detected
                isTitleDetectedFromFile = true
            } else {
                initialSuggestedTitle = url.deletingPathExtension().lastPathComponent
                isTitleDetectedFromFile = false
            }
            deckTitle = initialSuggestedTitle

            if let detectedCat = analyzedPreview.detectedCategory?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               LibraryViewModel.subjectKey(for: detectedCat) != "general"
            {
                subject = detectedCat
            } else {
                subject = ""
            }
        } catch {
            analysisError = error.localizedDescription
        }
    }

    @discardableResult
    public func performImport() async -> ImportResult? {
        guard let client, canImport else { return nil }
        isImporting = true
        importError = nil
        defer { isImporting = false }

        let trimmedTitle = deckTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let category = resolvedCategory

        do {
            if format == .apkg {
                guard let binaryData, !binaryData.isEmpty else { return nil }
                return try await client.importAPKG(
                    binaryData,
                    deckId: nil,
                    deckName: trimmedTitle,
                    category: category,
                    skipDuplicates: skipDuplicates
                )
            } else {
                guard let textContent else { return nil }
                let request = ImportRequest(
                    format: format,
                    content: textContent,
                    targetDeckId: nil,
                    newDeckTitle: trimmedTitle,
                    category: category,
                    targetTopic: nil
                )
                return try await client.importCards(request)
            }
        } catch {
            importError = error.localizedDescription
            return nil
        }
    }
}

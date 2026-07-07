import Foundation

public struct ReaderContentSearchDocument: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var chapterTitle: String
    public var chapterURL: String?
    public var chapterIndex: Int
    public var text: String

    public init(
        id: String,
        chapterTitle: String,
        chapterURL: String?,
        chapterIndex: Int,
        text: String
    ) {
        self.id = id
        self.chapterTitle = chapterTitle
        self.chapterURL = chapterURL
        self.chapterIndex = max(chapterIndex, 0)
        self.text = text
    }
}

public struct ReaderContentSearchResult: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var query: String
    public var chapterTitle: String
    public var chapterURL: String?
    public var chapterIndex: Int
    public var characterOffset: Int
    public var matchLength: Int
    public var preview: String
    public var queryOffsetInPreview: Int
    public var isRegex: Bool

    public init(
        id: String,
        query: String,
        chapterTitle: String,
        chapterURL: String?,
        chapterIndex: Int,
        characterOffset: Int,
        matchLength: Int? = nil,
        preview: String,
        queryOffsetInPreview: Int,
        isRegex: Bool = false
    ) {
        self.id = id
        self.query = query
        self.chapterTitle = chapterTitle
        self.chapterURL = chapterURL
        self.chapterIndex = max(chapterIndex, 0)
        self.characterOffset = max(characterOffset, 0)
        self.matchLength = max(matchLength ?? query.count, 0)
        self.preview = preview
        self.queryOffsetInPreview = max(queryOffsetInPreview, 0)
        self.isRegex = isRegex
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case query
        case chapterTitle
        case chapterURL
        case chapterIndex
        case characterOffset
        case matchLength
        case preview
        case queryOffsetInPreview
        case isRegex
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            query: try container.decode(String.self, forKey: .query),
            chapterTitle: try container.decode(String.self, forKey: .chapterTitle),
            chapterURL: try container.decodeIfPresent(String.self, forKey: .chapterURL),
            chapterIndex: try container.decode(Int.self, forKey: .chapterIndex),
            characterOffset: try container.decode(Int.self, forKey: .characterOffset),
            matchLength: try container.decodeIfPresent(Int.self, forKey: .matchLength),
            preview: try container.decode(String.self, forKey: .preview),
            queryOffsetInPreview: try container.decode(Int.self, forKey: .queryOffsetInPreview),
            isRegex: try container.decodeIfPresent(Bool.self, forKey: .isRegex) ?? false
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(query, forKey: .query)
        try container.encode(chapterTitle, forKey: .chapterTitle)
        try container.encodeIfPresent(chapterURL, forKey: .chapterURL)
        try container.encode(chapterIndex, forKey: .chapterIndex)
        try container.encode(characterOffset, forKey: .characterOffset)
        try container.encode(matchLength, forKey: .matchLength)
        try container.encode(preview, forKey: .preview)
        try container.encode(queryOffsetInPreview, forKey: .queryOffsetInPreview)
        try container.encode(isRegex, forKey: .isRegex)
    }
}

public struct ReaderContentSearchSessionGuard: Equatable, Sendable {
    public private(set) var generation: Int

    public init(generation: Int = 0) {
        self.generation = max(generation, 0)
    }

    @discardableResult
    public mutating func begin() -> Int {
        generation += 1
        return generation
    }

    public mutating func cancel() {
        generation += 1
    }

    public func accepts(_ generation: Int) -> Bool {
        self.generation == generation
    }
}

public enum ReaderContentSearchMode: String, Codable, Equatable, Sendable {
    case literal
    case regularExpression

    public var isRegex: Bool {
        self == .regularExpression
    }
}

public struct ReaderContentSearchMenuNavigationPolicy: Sendable {
    public init() {}

    public func selectedIndex(
        selectedID: String?,
        results: [ReaderContentSearchResult]
    ) -> Int? {
        guard !results.isEmpty else {
            return nil
        }
        guard let selectedID,
              let index = results.firstIndex(where: { $0.id == selectedID }) else {
            return 0
        }
        return index
    }

    public func navigationIndex(
        selectedID: String?,
        results: [ReaderContentSearchResult],
        offset: Int
    ) -> Int? {
        guard !results.isEmpty else {
            return nil
        }
        let current = selectedIndex(selectedID: selectedID, results: results) ?? 0
        return min(max(current + offset, 0), results.count - 1)
    }

    public func selectedID(
        previousID: String?,
        results: [ReaderContentSearchResult]
    ) -> String? {
        guard let index = selectedIndex(selectedID: previousID, results: results) else {
            return nil
        }
        return results[index].id
    }
}

public struct ReaderContentSearchEngine: Sendable {
    public var previewRadius: Int

    public init(previewRadius: Int = 20) {
        self.previewRadius = max(previewRadius, 0)
    }

    public func search(
        query rawQuery: String,
        documents: [ReaderContentSearchDocument],
        mode: ReaderContentSearchMode = .literal
    ) -> [ReaderContentSearchResult] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return []
        }

        if mode == .regularExpression {
            return searchRegularExpression(query: query, documents: documents)
        }
        return searchLiteral(query: query, documents: documents)
    }

    private func searchLiteral(
        query: String,
        documents: [ReaderContentSearchDocument]
    ) -> [ReaderContentSearchResult] {
        var results = [ReaderContentSearchResult]()
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        for document in documents {
            var searchStart = document.text.startIndex
            var resultIndex = 0
            while searchStart < document.text.endIndex,
                  let range = document.text.range(of: query, options: options, range: searchStart..<document.text.endIndex) {
                let characterOffset = document.text.distance(from: document.text.startIndex, to: range.lowerBound)
                let preview = preview(in: document.text, match: range)
                results.append(ReaderContentSearchResult(
                    id: [document.id, String(resultIndex), String(characterOffset)].joined(separator: "\u{1F}"),
                    query: query,
                    chapterTitle: document.chapterTitle,
                    chapterURL: document.chapterURL,
                    chapterIndex: document.chapterIndex,
                    characterOffset: characterOffset,
                    matchLength: document.text.distance(from: range.lowerBound, to: range.upperBound),
                    preview: preview.text,
                    queryOffsetInPreview: preview.queryOffset
                ))
                resultIndex += 1
                searchStart = range.upperBound
            }
        }
        return results
    }

    private func searchRegularExpression(
        query: String,
        documents: [ReaderContentSearchDocument]
    ) -> [ReaderContentSearchResult] {
        guard let expression = try? NSRegularExpression(pattern: query) else {
            return []
        }
        var results = [ReaderContentSearchResult]()
        for document in documents {
            let fullRange = NSRange(document.text.startIndex..<document.text.endIndex, in: document.text)
            var resultIndex = 0
            for match in expression.matches(in: document.text, options: [], range: fullRange) {
                guard match.range.location != NSNotFound,
                      match.range.length > 0,
                      let range = Range(match.range, in: document.text) else {
                    continue
                }
                let characterOffset = document.text.distance(from: document.text.startIndex, to: range.lowerBound)
                let preview = preview(in: document.text, match: range)
                results.append(ReaderContentSearchResult(
                    id: [document.id, String(resultIndex), String(characterOffset)].joined(separator: "\u{1F}"),
                    query: query,
                    chapterTitle: document.chapterTitle,
                    chapterURL: document.chapterURL,
                    chapterIndex: document.chapterIndex,
                    characterOffset: characterOffset,
                    matchLength: document.text.distance(from: range.lowerBound, to: range.upperBound),
                    preview: preview.text,
                    queryOffsetInPreview: preview.queryOffset,
                    isRegex: true
                ))
                resultIndex += 1
            }
        }
        return results
    }

    private func preview(
        in text: String,
        match: Range<String.Index>
    ) -> (text: String, queryOffset: Int) {
        let lower = text.index(match.lowerBound, offsetBy: -previewRadius, limitedBy: text.startIndex) ?? text.startIndex
        let upper = text.index(match.upperBound, offsetBy: previewRadius, limitedBy: text.endIndex) ?? text.endIndex
        let rawPreview = String(text[lower..<upper])
        let queryOffset = text.distance(from: lower, to: match.lowerBound)
        return (
            rawPreview
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines),
            queryOffset
        )
    }
}

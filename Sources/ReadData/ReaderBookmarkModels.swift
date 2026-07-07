import Foundation
import ReadCompatibility
import ReadSourceEngine

public struct ReaderBookmarkEnvelope: Codable, Equatable, RawJSONRoundTrippable, Sendable {
    public var raw: [String: JSONValue]

    public init(raw: [String: JSONValue]) {
        self.raw = raw
    }

    public init(
        snapshot: ReaderPositionSnapshot,
        bookURL: String? = nil,
        selectedText: String? = nil,
        note: String? = nil,
        createdAt: String? = nil
    ) {
        var raw: [String: JSONValue] = [
            "chapterIndex": .number(Double(snapshot.chapterIndex)),
            "chapterPos": .number(Double(snapshot.chapterPosition)),
            "chapterName": snapshot.chapterTitle.map(JSONValue.string) ?? .null
        ]
        if let bookURL {
            raw["bookUrl"] = .string(bookURL)
        }
        if let bookTitle = snapshot.bookTitle {
            raw["bookName"] = .string(bookTitle)
        }
        if let bookAuthor = snapshot.bookAuthor {
            raw["bookAuthor"] = .string(bookAuthor)
        }
        if let selectedText {
            raw["bookText"] = .string(selectedText)
        }
        if let note {
            raw["content"] = .string(note)
        }
        if let createdAt = createdAt ?? snapshot.readAt {
            raw["time"] = .string(createdAt)
        }
        self.raw = raw
    }

    public init(data: Data) throws {
        self.raw = try RoundTrip.decodeObject(data)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.raw = try container.decode([String: JSONValue].self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }

    public var id: String {
        firstText(["id", "time"]) ?? syntheticID
    }

    public var bookTitle: String? {
        firstText(["bookName", "title", "name"])
    }

    public var bookAuthor: String? {
        firstText(["bookAuthor", "author"])
    }

    public var chapterIndex: Int {
        firstInt(["chapterIndex", "chapter"]) ?? 0
    }

    public var chapterPosition: Int {
        firstInt(["chapterPos", "chapterPosition", "position"]) ?? 0
    }

    public var chapterName: String? {
        firstText(["chapterName", "chapterTitle"])
    }

    public var bookText: String? {
        firstText(["bookText", "text"])
    }

    public var content: String? {
        firstText(["content", "note"])
    }

    public var createdAt: String? {
        firstText(["createdAt", "time"])
    }

    public func exportedData() throws -> Data {
        try RoundTrip.encodeObject(raw)
    }

    private var syntheticID: String {
        [
            "bookmark",
            bookTitle,
            bookAuthor,
            String(chapterIndex),
            String(chapterPosition),
            chapterName ?? content
        ]
        .compactMap { value in
            let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed?.isEmpty == false ? trimmed : nil
        }
        .joined(separator: "::")
    }

    private func firstText(_ keys: [String]) -> String? {
        keys.lazy.compactMap { raw[$0]?.textValue }.first
    }

    private func firstInt(_ keys: [String]) -> Int? {
        keys.lazy.compactMap { key in
            if let number = raw[key]?.numberValue {
                return Int(number)
            }
            if let text = raw[key]?.textValue {
                return Int(text)
            }
            return nil
        }.first
    }
}

public enum ReaderBookmarkMergePolicy: String, Codable, Equatable, Sendable {
    case keepLatest
    case keepOldest
    case keepAll
}

public struct ReaderBookmarkDuplicateKey: Codable, Equatable, Hashable, Sendable {
    public var bookTitle: String
    public var bookAuthor: String
    public var chapterIndex: Int
    public var chapterPosition: Int
    public var chapterName: String
    public var selectedText: String

    public init(bookmark: ReaderBookmarkEnvelope) {
        self.bookTitle = Self.normalize(bookmark.bookTitle)
        self.bookAuthor = Self.normalize(bookmark.bookAuthor)
        self.chapterIndex = bookmark.chapterIndex
        self.chapterPosition = bookmark.chapterPosition
        self.chapterName = Self.normalize(bookmark.chapterName)
        self.selectedText = Self.normalize(bookmark.bookText)
    }

    private static func normalize(_ value: String?) -> String {
        value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased() ?? ""
    }
}

public struct ReaderBookmarkConflict: Codable, Equatable, Sendable {
    public var key: ReaderBookmarkDuplicateKey
    public var keptID: String
    public var duplicateIDs: [String]
    public var duplicateCount: Int

    public init(
        key: ReaderBookmarkDuplicateKey,
        keptID: String,
        duplicateIDs: [String],
        duplicateCount: Int
    ) {
        self.key = key
        self.keptID = keptID
        self.duplicateIDs = duplicateIDs
        self.duplicateCount = duplicateCount
    }
}

public struct ReaderBookmarkMergeResult: Codable, Equatable, Sendable {
    public var bookmarks: [ReaderBookmarkEnvelope]
    public var conflicts: [ReaderBookmarkConflict]

    public init(bookmarks: [ReaderBookmarkEnvelope], conflicts: [ReaderBookmarkConflict] = []) {
        self.bookmarks = bookmarks
        self.conflicts = conflicts
    }
}

public struct ReaderBookmarkMergeResolver: Sendable {
    public init() {}

    public func merge(
        _ bookmarks: [ReaderBookmarkEnvelope],
        policy: ReaderBookmarkMergePolicy = .keepLatest
    ) -> ReaderBookmarkMergeResult {
        guard policy != .keepAll else {
            return ReaderBookmarkMergeResult(bookmarks: ordered(bookmarks))
        }

        let grouped = Dictionary(grouping: bookmarks, by: ReaderBookmarkDuplicateKey.init(bookmark:))
        var resolved = [ReaderBookmarkEnvelope]()
        var conflicts = [ReaderBookmarkConflict]()

        for key in grouped.keys.sorted(by: compare(_:_:)) {
            let group = ordered(grouped[key] ?? [])
            guard group.count > 1 else {
                resolved.append(contentsOf: group)
                continue
            }

            let kept: ReaderBookmarkEnvelope
            switch policy {
            case .keepLatest:
                kept = group.max { lhs, rhs in sortKey(lhs) < sortKey(rhs) } ?? group[0]
            case .keepOldest:
                kept = group.min { lhs, rhs in sortKey(lhs) < sortKey(rhs) } ?? group[0]
            case .keepAll:
                kept = group[0]
            }
            resolved.append(kept)
            conflicts.append(ReaderBookmarkConflict(
                key: key,
                keptID: kept.id,
                duplicateIDs: group.map(\.id).filter { $0 != kept.id },
                duplicateCount: group.count
            ))
        }

        return ReaderBookmarkMergeResult(bookmarks: ordered(resolved), conflicts: conflicts)
    }

    private func ordered(_ bookmarks: [ReaderBookmarkEnvelope]) -> [ReaderBookmarkEnvelope] {
        bookmarks.sorted { lhs, rhs in
            if normalize(lhs.bookTitle) != normalize(rhs.bookTitle) {
                return normalize(lhs.bookTitle) < normalize(rhs.bookTitle)
            }
            if normalize(lhs.bookAuthor) != normalize(rhs.bookAuthor) {
                return normalize(lhs.bookAuthor) < normalize(rhs.bookAuthor)
            }
            if lhs.chapterIndex != rhs.chapterIndex {
                return lhs.chapterIndex < rhs.chapterIndex
            }
            if lhs.chapterPosition != rhs.chapterPosition {
                return lhs.chapterPosition < rhs.chapterPosition
            }
            if sortKey(lhs) != sortKey(rhs) {
                return sortKey(lhs) < sortKey(rhs)
            }
            return lhs.id < rhs.id
        }
    }

    private func compare(_ lhs: ReaderBookmarkDuplicateKey, _ rhs: ReaderBookmarkDuplicateKey) -> Bool {
        if lhs.bookTitle != rhs.bookTitle {
            return lhs.bookTitle < rhs.bookTitle
        }
        if lhs.bookAuthor != rhs.bookAuthor {
            return lhs.bookAuthor < rhs.bookAuthor
        }
        if lhs.chapterIndex != rhs.chapterIndex {
            return lhs.chapterIndex < rhs.chapterIndex
        }
        if lhs.chapterPosition != rhs.chapterPosition {
            return lhs.chapterPosition < rhs.chapterPosition
        }
        if lhs.chapterName != rhs.chapterName {
            return lhs.chapterName < rhs.chapterName
        }
        return lhs.selectedText < rhs.selectedText
    }

    private func sortKey(_ bookmark: ReaderBookmarkEnvelope) -> ReaderBookmarkSortKey {
        ReaderBookmarkSortKey(rawValue: bookmark.createdAt)
    }

    private func normalize(_ value: String?) -> String {
        value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased() ?? ""
    }
}

private struct ReaderBookmarkSortKey: Comparable, Equatable, Sendable {
    var numeric: Double?
    var text: String

    init(rawValue: String?) {
        let trimmed = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.numeric = Double(trimmed)
        self.text = trimmed
    }

    static func < (lhs: ReaderBookmarkSortKey, rhs: ReaderBookmarkSortKey) -> Bool {
        switch (lhs.numeric, rhs.numeric) {
        case (.some(let lhs), .some(let rhs)):
            return lhs < rhs
        case (.some, .none):
            return false
        case (.none, .some):
            return true
        case (.none, .none):
            return lhs.text < rhs.text
        }
    }
}

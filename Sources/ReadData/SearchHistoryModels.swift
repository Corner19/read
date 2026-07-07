import Foundation
import ReadCompatibility

public struct SearchHistoryEnvelope: Codable, Equatable, Sendable {
    public var raw: JSONValue

    public init(raw: JSONValue) {
        self.raw = raw
    }

    public init(data: Data) throws {
        self.raw = try RoundTrip.decodeValue(data)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.raw = try container.decode(JSONValue.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }

    public var id: String {
        if let explicitID = firstText(["id"]) {
            return explicitID
        }
        switch raw {
        case .string(let value):
            return value
        case .object:
            return [
                "search-history",
                keyword,
                sourceID,
                sourceName,
                searchedAt
            ]
            .compactMap { value in
                let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed?.isEmpty == false ? trimmed : nil
            }
            .joined(separator: "::")
        case .number, .bool, .null, .array:
            return raw.textValue ?? "search-history:\(stableDescription(raw))"
        }
    }

    public var keyword: String? {
        switch raw {
        case .string(let value):
            return value
        case .object:
            return firstText(["keyword", "key", "word", "query", "text"])
        case .number, .bool, .null, .array:
            return raw.textValue
        }
    }

    public var searchedAt: String? {
        firstText(["lastUseTime", "time", "createdAt", "updatedAt", "date"])
    }

    public var usage: Int {
        guard case .object(let object) = raw else {
            return 1
        }
        if let value = object["usage"]?.numberValue {
            return max(0, Int(value))
        }
        if let text = object["usage"]?.textValue,
           let value = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return max(0, value)
        }
        return 1
    }

    public var sourceID: String? {
        firstText(["sourceId", "sourceID", "sourceUrl", "origin"])
    }

    public var sourceName: String? {
        firstText(["sourceName", "originName", "bookSourceName"])
    }

    public func exportedData() throws -> Data {
        try RoundTrip.encodeValue(raw)
    }

    private func firstText(_ keys: [String]) -> String? {
        guard case .object(let object) = raw else {
            return nil
        }
        return keys.lazy.compactMap { object[$0]?.textValue }.first
    }

    private func stableDescription(_ value: JSONValue) -> String {
        switch value {
        case .object(let object):
            return object.keys.sorted().map { key in
                "\(key)=\(stableDescription(object[key] ?? .null))"
            }.joined(separator: "&")
        case .array(let values):
            return values.map(stableDescription).joined(separator: ",")
        case .string(let value):
            return value
        case .number(let value):
            return String(value)
        case .bool(let value):
            return String(value)
        case .null:
            return "null"
        }
    }
}

public struct SearchHistorySuggestion: Codable, Equatable, Sendable {
    public var keyword: String
    public var sourceID: String?
    public var sourceName: String?
    public var searchedAt: String?
    public var duplicateCount: Int

    public init(
        keyword: String,
        sourceID: String? = nil,
        sourceName: String? = nil,
        searchedAt: String? = nil,
        duplicateCount: Int = 1
    ) {
        self.keyword = keyword
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.searchedAt = searchedAt
        self.duplicateCount = duplicateCount
    }
}

public struct SearchHistorySuggestionProvider: Sendable {
    public init() {}

    public func suggestions(
        from histories: [SearchHistoryEnvelope],
        matching query: String = "",
        limit: Int? = nil
    ) -> [SearchHistorySuggestion] {
        let normalizedQuery = normalize(query)
        let candidates = histories.compactMap { history -> Candidate? in
            guard let keyword = history.keyword?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !keyword.isEmpty
            else {
                return nil
            }
            guard normalizedQuery.isEmpty || normalize(keyword).contains(normalizedQuery) else {
                return nil
            }
            return Candidate(history: history, keyword: keyword)
        }

        var grouped = [String: CandidateGroup]()
        for candidate in candidates {
            let key = normalize(candidate.keyword)
            var group = grouped[key] ?? CandidateGroup(best: candidate, duplicateCount: 0)
            group.duplicateCount += 1
            if candidate.sortKey > group.best.sortKey {
                group.best = candidate
            }
            grouped[key] = group
        }

        let sorted = grouped.values.sorted { lhs, rhs in
            if !normalizedQuery.isEmpty, lhs.best.history.usage != rhs.best.history.usage {
                return lhs.best.history.usage > rhs.best.history.usage
            }
            if lhs.best.sortKey != rhs.best.sortKey {
                return lhs.best.sortKey > rhs.best.sortKey
            }
            return lhs.best.keyword.localizedStandardCompare(rhs.best.keyword) == .orderedAscending
        }

        let mapped = sorted.map { group in
            SearchHistorySuggestion(
                keyword: group.best.keyword,
                sourceID: group.best.history.sourceID,
                sourceName: group.best.history.sourceName,
                searchedAt: group.best.history.searchedAt,
                duplicateCount: group.duplicateCount
            )
        }

        guard let limit, limit >= 0 else {
            return mapped
        }
        return Array(mapped.prefix(limit))
    }

    private func normalize(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
    }
}

private struct Candidate: Equatable, Sendable {
    var history: SearchHistoryEnvelope
    var keyword: String

    init(history: SearchHistoryEnvelope, keyword: String) {
        self.history = history
        self.keyword = keyword
    }

    var sortKey: SearchHistorySortKey {
        SearchHistorySortKey(rawValue: history.searchedAt)
    }
}

private struct CandidateGroup: Equatable, Sendable {
    var best: Candidate
    var duplicateCount: Int
}

private struct SearchHistorySortKey: Comparable, Equatable, Sendable {
    var numeric: Double?
    var text: String

    init(rawValue: String?) {
        let trimmed = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.numeric = Double(trimmed)
        self.text = trimmed
    }

    static func < (lhs: SearchHistorySortKey, rhs: SearchHistorySortKey) -> Bool {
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

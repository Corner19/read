import Foundation
import ReadCompatibility

public enum SourceCallbackEvent: String, Codable, CaseIterable, Equatable, Sendable {
    case clickAuthor
    case longClickAuthor
    case clickBookName
    case longClickBookName
    case clickCustomButton
    case longClickCustomButton
    case clickShareBook
    case clickClearCache
    case clickCopyBookUrl
    case clickCopyTocUrl
    case clickCopyPlayUrl
    case clickBookLabel
    case longClickBookLabel
    case addBookShelf
    case delBookShelf
    case saveRead
    case startRead
    case endRead
    case startShelfRefresh
    case endShelfRefresh
}

public struct SourceCallbackPlan: Codable, Equatable, Sendable {
    public var event: SourceCallbackEvent
    public var sourceID: String?
    public var sourceName: String?
    public var script: String
    public var result: String?
    public var book: JSONValue?
    public var chapter: JSONValue?

    public init(
        event: SourceCallbackEvent,
        sourceID: String? = nil,
        sourceName: String? = nil,
        script: String,
        result: String? = nil,
        book: JSONValue? = nil,
        chapter: JSONValue? = nil
    ) {
        self.event = event
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.script = script
        self.result = result
        self.book = book
        self.chapter = chapter
    }
}

public struct SourceCallbackPlanner: Sendable {
    public init() {}

    public func plan(
        event: SourceCallbackEvent,
        source: BookSourceEnvelope,
        sourceID: String? = nil,
        book: JSONValue? = nil,
        chapter: JSONValue? = nil,
        result: String? = nil
    ) -> SourceCallbackPlan? {
        guard Self.isEventListenerEnabled(source.raw["eventListener"]),
              let script = Self.callbackScript(in: source)?.trimmedNilIfEmpty else {
            return nil
        }
        return SourceCallbackPlan(
            event: event,
            sourceID: sourceID.trimmedNilIfEmpty ?? source.sourceURL?.trimmedNilIfEmpty ?? source.name?.trimmedNilIfEmpty,
            sourceName: source.name?.trimmedNilIfEmpty,
            script: script,
            result: result,
            book: book,
            chapter: chapter
        )
    }

    private static func isEventListenerEnabled(_ value: JSONValue?) -> Bool {
        switch value {
        case .bool(let enabled):
            return enabled
        case .number(let number):
            return number != 0
        case .string(let raw):
            switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "1", "true", "yes", "y", "on":
                return true
            default:
                return false
            }
        case .object, .array, .null, nil:
            return false
        }
    }

    private static func callbackScript(in source: BookSourceEnvelope) -> String? {
        if let script = source.raw["ruleContent"]?.objectValue?["callBackJs"]?.stringValue {
            return script
        }
        if case .string(let rawRuleContent)? = source.raw["ruleContent"],
           let data = rawRuleContent.data(using: .utf8),
           let object = try? RoundTrip.decodeObject(data) {
            return object["callBackJs"]?.stringValue
        }
        return source.raw["callBackJs"]?.stringValue
    }
}

private extension Optional where Wrapped == String {
    var trimmedNilIfEmpty: String? {
        guard let value = self?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }
}

private extension String {
    var trimmedNilIfEmpty: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

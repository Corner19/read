import Foundation
import ReadCompatibility

public enum SubscriptionSourceKind: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case rss
    case atom
    case json
}

public struct SubscriptionSourceEnvelope: Codable, Equatable, RawJSONRoundTrippable, Sendable {
    public var raw: [String: JSONValue]

    public init(raw: [String: JSONValue]) {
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
        raw["id"]?.textValue ?? url ?? name ?? "subscription"
    }

    public var name: String? {
        raw["name"]?.stringValue ?? raw["title"]?.stringValue ?? raw["sourceName"]?.stringValue
    }

    public var url: String? {
        raw["url"]?.stringValue ?? raw["sourceUrl"]?.stringValue ?? raw["feedUrl"]?.stringValue
    }

    public var group: String? {
        raw["sourceGroup"]?.stringValue ?? raw["group"]?.stringValue ?? raw["groupName"]?.stringValue
    }

    public var kind: SubscriptionSourceKind {
        let rawKind = raw["kind"]?.textValue
            ?? raw["type"]?.textValue
            ?? raw["sourceType"]?.textValue
            ?? ""
        return SubscriptionSourceKind(rawValue: rawKind.lowercased()) ?? .rss
    }

    public var isEnabled: Bool {
        raw["enabled"]?.boolValue ?? raw["isEnabled"]?.boolValue ?? raw["enable"]?.boolValue ?? true
    }

    public func exportedData() throws -> Data {
        try RoundTrip.encodeObject(raw)
    }
}

public struct SubscriptionItem: Codable, Equatable, Sendable {
    public var title: String
    public var url: String?
    public var summary: String?
    public var publishedAt: String?

    public init(title: String, url: String? = nil, summary: String? = nil, publishedAt: String? = nil) {
        self.title = title
        self.url = url
        self.summary = summary
        self.publishedAt = publishedAt
    }
}

public struct SubscriptionFeed: Codable, Equatable, Sendable {
    public var title: String?
    public var items: [SubscriptionItem]

    public init(title: String? = nil, items: [SubscriptionItem]) {
        self.title = title
        self.items = items
    }
}

public struct SubscriptionFeedParser: Sendable {
    public init() {}

    public func parse(data: Data, kind: SubscriptionSourceKind) throws -> SubscriptionFeed {
        guard let text = String(data: data, encoding: .utf8) else {
            return SubscriptionFeed(items: [])
        }
        switch kind {
        case .rss:
            return parseRSS(text)
        case .atom:
            return parseAtom(text)
        case .json:
            return parseJSON(data)
        }
    }

    private func parseRSS(_ xml: String) -> SubscriptionFeed {
        let channelTitle = firstTag("title", in: firstTag("channel", rawIn: xml) ?? xml)
        let items = blocks(named: "item", in: xml).compactMap { block in
            item(
                title: firstTag("title", in: block),
                url: firstTag("link", in: block),
                summary: firstTag("description", in: block),
                publishedAt: firstTag("pubDate", in: block)
            )
        }
        return SubscriptionFeed(title: channelTitle, items: items)
    }

    private func parseAtom(_ xml: String) -> SubscriptionFeed {
        let feedTitle = firstTag("title", in: xml)
        let items = blocks(named: "entry", in: xml).compactMap { block in
            item(
                title: firstTag("title", in: block),
                url: firstCapture(#"<link\b[^>]*href\s*=\s*"([^"]+)""#, in: block),
                summary: firstTag("summary", in: block) ?? firstTag("content", in: block),
                publishedAt: firstTag("updated", in: block) ?? firstTag("published", in: block)
            )
        }
        return SubscriptionFeed(title: feedTitle, items: items)
    }

    private func parseJSON(_ data: Data) -> SubscriptionFeed {
        guard let value = try? RoundTrip.decodeValue(data) else {
            return SubscriptionFeed(items: [])
        }
        let root = value.objectValue ?? [:]
        let title = root["title"]?.stringValue
        let itemValues = root["items"]?.arrayValue ?? root["entries"]?.arrayValue ?? []
        let items = itemValues.compactMap { value -> SubscriptionItem? in
            guard let object = value.objectValue else {
                return nil
            }
            return item(
                title: object["title"]?.stringValue,
                url: object["url"]?.stringValue ?? object["link"]?.stringValue,
                summary: object["summary"]?.stringValue ?? object["description"]?.stringValue,
                publishedAt: object["publishedAt"]?.stringValue ?? object["updated"]?.stringValue
            )
        }
        return SubscriptionFeed(title: title, items: items)
    }

    private func item(title: String?, url: String?, summary: String?, publishedAt: String?) -> SubscriptionItem? {
        guard let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
            return nil
        }
        return SubscriptionItem(
            title: title.strippingTags(),
            url: url?.trimmingCharacters(in: .whitespacesAndNewlines),
            summary: summary?.strippingTags().trimmingCharacters(in: .whitespacesAndNewlines),
            publishedAt: publishedAt?.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private func blocks(named name: String, in xml: String) -> [String] {
        let pattern = #"<\#(name)\b[^>]*>([\s\S]*?)</\#(name)>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        return regex.matches(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml)).compactMap { match in
            guard let range = Range(match.range(at: 1), in: xml) else {
                return nil
            }
            return String(xml[range])
        }
    }

    private func firstTag(_ tag: String, in xml: String) -> String? {
        firstCapture(#"<\#(tag)\b[^>]*>([\s\S]*?)</\#(tag)>"#, in: xml)?
            .strippingTags()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func firstTag(_ tag: String, rawIn xml: String) -> String? {
        firstCapture(#"<\#(tag)\b[^>]*>([\s\S]*?)</\#(tag)>"#, in: xml)
    }

    private func firstCapture(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        guard
            let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)),
            match.numberOfRanges > 1,
            let range = Range(match.range(at: 1), in: text)
        else {
            return nil
        }
        return String(text[range])
    }
}

private extension String {
    func strippingTags() -> String {
        replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}

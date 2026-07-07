import Foundation
import ReadCompatibility

public struct RssStarEnvelope: Codable, Equatable, RawJSONRoundTrippable, Sendable {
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
        if let origin, let link {
            return "\(origin)::\(link)"
        }
        return firstText(["id"]) ?? "rss-star:\(stableDescription(raw))"
    }

    public var origin: String? {
        firstText(["origin", "sourceUrl", "sourceID", "sourceId"])
    }

    public var sort: String? {
        firstText(["sort"])
    }

    public var title: String? {
        firstText(["title", "name"])
    }

    public var starTime: String? {
        firstText(["starTime", "createdAt", "time"])
    }

    public var link: String? {
        firstText(["link", "url"])
    }

    public var pubDate: String? {
        firstText(["pubDate", "publishedAt", "date"])
    }

    public var group: String? {
        firstText(["group", "groupName"])
    }

    public var type: Int {
        firstInt(["type"]) ?? 0
    }

    public var durPos: Int {
        firstInt(["durPos", "position"]) ?? 0
    }

    public func exportedData() throws -> Data {
        try RoundTrip.encodeObject(raw)
    }

    private func firstText(_ keys: [String]) -> String? {
        keys.lazy.compactMap { raw[$0]?.textValue }.first
    }

    private func firstInt(_ keys: [String]) -> Int? {
        keys.lazy.compactMap { raw[$0]?.numberValue.map(Int.init) }.first
    }

    private func stableDescription(_ value: [String: JSONValue]) -> String {
        value.keys.sorted().map { key in
            "\(key)=\(stableDescription(value[key] ?? .null))"
        }.joined(separator: "&")
    }

    private func stableDescription(_ value: JSONValue) -> String {
        switch value {
        case .object(let object):
            return stableDescription(object)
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

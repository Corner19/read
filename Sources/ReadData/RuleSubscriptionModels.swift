import Foundation
import ReadCompatibility

public struct RuleSubscriptionEnvelope: Codable, Equatable, RawJSONRoundTrippable, Sendable {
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
        firstText(["id"]) ?? url ?? name ?? "rule-subscription:\(stableDescription(raw))"
    }

    public var name: String? {
        firstText(["name", "title", "sourceName"])
    }

    public var url: String? {
        firstText(["url", "sourceUrl", "subUrl"])
    }

    public var ruleType: Int {
        firstInt(["type", "ruleType"]) ?? 0
    }

    public var customOrder: Int {
        firstInt(["customOrder", "order", "sortOrder"]) ?? 0
    }

    public var autoUpdate: Bool {
        firstBool(["autoUpdate", "auto_update"]) ?? false
    }

    public var updatedAtValue: String? {
        firstText(["update", "updatedAt", "updated_at"])
    }

    public var sourceURL: String? {
        firstText(["sourceUrl", "bookSourceUrl", "origin"])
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

    private func firstBool(_ keys: [String]) -> Bool? {
        keys.lazy.compactMap { raw[$0]?.boolValue }.first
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

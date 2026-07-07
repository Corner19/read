import Foundation
import ReadCompatibility

public struct TextTocRuleEnvelope: Codable, Equatable, RawJSONRoundTrippable, Sendable {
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
        firstText(["id"]) ?? name ?? rule ?? "txt-toc-rule"
    }

    public var name: String? {
        firstText(["name", "ruleName", "title"])
    }

    public var rule: String? {
        firstText(["rule", "pattern", "regex"])
    }

    public var example: String? {
        firstText(["example", "sample"])
    }

    public var serialNumber: Int {
        firstInt(["serialNumber", "order", "sortOrder"]) ?? 0
    }

    public var isEnabled: Bool {
        firstBool(["enable", "enabled", "isEnabled"]) ?? true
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
}

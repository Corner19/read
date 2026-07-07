import Foundation
import ReadCompatibility

public struct DictionaryRuleEnvelope: Codable, Equatable, RawJSONRoundTrippable, Sendable {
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
        firstText(["id"]) ?? name ?? urlRule ?? "dictionary-rule"
    }

    public var name: String? {
        firstText(["name", "ruleName", "title"])
    }

    public var urlRule: String? {
        firstText(["urlRule", "url", "requestUrl"])
    }

    public var showRule: String? {
        firstText(["showRule", "contentRule", "resultRule"])
    }

    public var requestMethod: String {
        firstText(["method", "requestMethod", "httpMethod"])?.uppercased() ?? "GET"
    }

    public var requestBody: String? {
        firstText(["body", "requestBody", "bodyTemplate"])
    }

    public var headerValue: JSONValue? {
        raw["headers"] ?? raw["header"]
    }

    public var charset: String {
        firstText(["charset", "encoding"]) ?? "utf-8"
    }

    public var sortNumber: Int {
        firstInt(["sortNumber", "serialNumber", "order", "sortOrder"]) ?? 0
    }

    public var isEnabled: Bool {
        firstBool(["enabled", "enable", "isEnabled"]) ?? true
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

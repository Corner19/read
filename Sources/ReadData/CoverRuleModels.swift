import Foundation
import ReadCompatibility

public struct CoverRuleEnvelope: Codable, Equatable, RawJSONRoundTrippable, Sendable {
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
        searchURL ?? coverRule ?? "cover-rule:\(stableDescription(raw))"
    }

    public var isEnabled: Bool {
        firstBool(["enable", "enabled", "isEnabled"]) ?? true
    }

    public var searchURL: String? {
        firstText(["searchUrl", "searchURL", "url"])
    }

    public var coverRule: String? {
        firstText(["coverRule", "rule"])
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

    public var header: String? {
        firstText(["header", "headers"])
    }

    public var charset: String {
        firstText(["charset", "encoding"]) ?? "utf-8"
    }

    public func exportedData() throws -> Data {
        try RoundTrip.encodeObject(raw)
    }

    private func firstText(_ keys: [String]) -> String? {
        keys.lazy.compactMap { raw[$0]?.textValue }.first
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

import Foundation
import ReadCompatibility

public struct DirectLinkUploadRuleEnvelope: Codable, Equatable, RawJSONRoundTrippable, Sendable {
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
        uploadURL ?? summary ?? "direct-link-upload:\(stableDescription(raw))"
    }

    public var uploadURL: String? {
        firstText(["uploadUrl", "uploadURL", "url"])
    }

    public var downloadURLRule: String? {
        firstText(["downloadUrlRule", "downloadURLRule", "downloadRule"])
    }

    public var summary: String? {
        firstText(["summary", "name", "title"])
    }

    public var compress: Bool {
        firstBool(["compress"]) ?? false
    }

    public var requestMethod: String {
        firstText(["method", "requestMethod", "httpMethod", "uploadMethod"])?.uppercased() ?? "POST"
    }

    public var requestBody: String? {
        firstText(["body", "requestBody", "bodyTemplate", "uploadBody"])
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

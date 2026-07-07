import Foundation
import ReadCompatibility

public struct ServerConfigEnvelope: Codable, Equatable, RawJSONRoundTrippable, Sendable {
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
        firstText(["id"]) ?? name ?? "server:\(stableDescription(raw))"
    }

    public var name: String? {
        firstText(["name"])
    }

    public var type: String {
        firstText(["type"]) ?? "WEBDAV"
    }

    public var sortNumber: Int {
        firstInt(["sortNumber", "sort", "order"]) ?? 0
    }

    public var config: String? {
        firstText(["config"])
    }

    public var webDAVURL: String? {
        configObject?["url"]?.textValue
            ?? configObject?["baseUrl"]?.textValue
            ?? configObject?["webDavUrl"]?.textValue
    }

    public func exportedData() throws -> Data {
        try RoundTrip.encodeObject(raw)
    }

    public func sanitizedForSecureStorage() -> ServerConfigEnvelope {
        var sanitized = raw
        if var object = raw["config"]?.objectValue {
            removeCredentialFields(from: &object)
            sanitized["config"] = .object(object)
        } else if let object = configObject,
                  let data = try? RoundTrip.encodeObject(sanitizedConfigObject(object)),
                  let text = String(data: data, encoding: .utf8) {
            sanitized["config"] = .string(text)
        }
        return ServerConfigEnvelope(raw: sanitized)
    }

    private var configObject: [String: JSONValue]? {
        guard let config,
              let data = config.data(using: .utf8),
              let object = try? RoundTrip.decodeObject(data)
        else {
            return nil
        }
        return object
    }

    private func sanitizedConfigObject(_ object: [String: JSONValue]) -> [String: JSONValue] {
        var object = object
        removeCredentialFields(from: &object)
        return object
    }

    private func removeCredentialFields(from object: inout [String: JSONValue]) {
        object.removeValue(forKey: "password")
        object.removeValue(forKey: "passwd")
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

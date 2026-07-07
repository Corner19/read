import Foundation
import ReadCompatibility
import ReadSourceEngine

public struct KeyboardAssistEnvelope: Codable, Equatable, RawJSONRoundTrippable, Sendable {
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
        if let key {
            return "\(type):\(key)"
        }
        return "keyboard-assist:\(stableDescription(raw))"
    }

    public var type: Int {
        firstInt(["type"]) ?? 0
    }

    public var key: String? {
        firstText(["key"])
    }

    public var value: String? {
        firstText(["value"])
    }

    public var serialNumber: Int {
        firstInt(["serialNo", "serialNumber", "order", "sortOrder"]) ?? 0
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
        keys.lazy.compactMap { key in
            if let number = raw[key]?.numberValue {
                return Int(number)
            }
            if let text = raw[key]?.textValue {
                return Int(text)
            }
            return nil
        }.first
    }

    private func firstBool(_ keys: [String]) -> Bool? {
        keys.lazy.compactMap { key in
            if let bool = raw[key]?.boolValue {
                return bool
            }
            switch raw[key]?.textValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "1", "yes", "enabled":
                return true
            case "false", "0", "no", "disabled":
                return false
            case .none, .some:
                return nil
            }
        }.first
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

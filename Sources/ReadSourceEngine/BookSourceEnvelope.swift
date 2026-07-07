import Foundation
import ReadCompatibility

public struct BookSourceEnvelope: Codable, Equatable, RawJSONRoundTrippable, Sendable {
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

    public var name: String? {
        raw["bookSourceName"]?.stringValue
    }

    public var sourceURL: String? {
        raw["bookSourceUrl"]?.stringValue
    }

    public var loginURL: String? {
        raw["loginUrl"]?.stringValue
    }

    public var loginUI: String? {
        raw["loginUi"]?.stringValue
    }

    public var loginCheckScript: String? {
        raw["loginCheckJs"]?.stringValue
    }

    public var exploreURL: String? {
        raw["exploreUrl"]?.stringValue
    }

    public var group: String? {
        raw["bookSourceGroup"]?.stringValue
    }

    public var customOrder: Int? {
        raw["customOrder"]?.numberValue.map(Int.init)
    }

    public var isEnabled: Bool {
        raw["enabled"]?.boolValue ?? true
    }

    public var isExploreEnabled: Bool {
        Self.truthyFlag(raw["enabledExplore"]) ?? true
    }

    public var hasExploreURL: Bool {
        exploreURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    public var hasCustomButton: Bool {
        Self.truthyFlag(raw["customButton"]) ?? false
    }

    public func exportedData() throws -> Data {
        try RoundTrip.encodeObject(raw)
    }

    private static func truthyFlag(_ value: JSONValue?) -> Bool? {
        switch value {
        case .bool(let enabled):
            return enabled
        case .number(let number):
            return number != 0
        case .string(let raw):
            switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "1", "true", "yes", "y", "on":
                return true
            case "0", "false", "no", "n", "off", "":
                return false
            default:
                return nil
            }
        case .object, .array, .null, nil:
            return nil
        }
    }
}

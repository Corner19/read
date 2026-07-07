import Foundation

public protocol RawJSONRoundTrippable {
    var raw: [String: JSONValue] { get }
    func exportedData() throws -> Data
}

public enum RoundTrip {
    public static func decodeValue(_ data: Data) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: data)
    }

    public static func decodeObject(_ data: Data) throws -> [String: JSONValue] {
        try JSONDecoder().decode([String: JSONValue].self, from: data)
    }

    public static func decodeArray(_ data: Data) throws -> [JSONValue] {
        try JSONDecoder().decode([JSONValue].self, from: data)
    }

    public static func encodeValue(_ value: JSONValue) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    public static func encodeObject(_ object: [String: JSONValue]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(object)
    }

    public static func encodeArray(_ array: [JSONValue]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(array)
    }
}

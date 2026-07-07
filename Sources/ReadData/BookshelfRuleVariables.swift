import Foundation
import ReadCompatibility

public enum BookshelfRuleVariables {
    public static func variables(bookVariable: JSONValue?, sourceVariable: String?) -> [String: String] {
        var values = variables(from: bookVariable)
        if let sourceVariable {
            values["sourceVariable"] = sourceVariable
        }
        return values
    }

    public static func variables(from value: JSONValue?) -> [String: String] {
        guard let value else {
            return [:]
        }
        switch value {
        case .object(let object):
            return variables(from: object)
        case .string(let string):
            return variables(fromString: string)
        case .number, .bool:
            return value.textValue.map { ["custom": $0] } ?? [:]
        case .array, .null:
            return [:]
        }
    }

    private static func variables(from object: [String: JSONValue]) -> [String: String] {
        object.reduce(into: [String: String]()) { result, item in
            if let value = item.value.textValue {
                result[item.key] = value
            } else if let data = try? RoundTrip.encodeValue(item.value),
                      let encoded = String(data: data, encoding: .utf8) {
                result[item.key] = encoded
            }
        }
    }

    private static func variables(fromString string: String) -> [String: String] {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return [:]
        }
        if let data = trimmed.data(using: .utf8),
           let value = try? RoundTrip.decodeValue(data),
           case .object(let object) = value {
            return variables(from: object)
        }
        return ["custom": trimmed]
    }
}

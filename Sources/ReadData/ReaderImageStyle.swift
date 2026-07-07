import Foundation
import ReadCompatibility

public enum ReaderImageStyle: String, CaseIterable, Codable, Equatable, Identifiable, Sendable {
    case `default` = "DEFAULT"
    case full = "FULL"
    case text = "TEXT"
    case single = "SINGLE"

    public var id: String { rawValue }

    public init(readConfig: JSONValue?) {
        let value = readConfig?.objectValue?["imageStyle"]?.textValue
        self = Self.normalized(value) ?? .default
    }

    public func applying(to readConfig: JSONValue?) -> JSONValue {
        var object = readConfig?.objectValue ?? [:]
        object["imageStyle"] = .string(rawValue)
        return .object(object)
    }

    public static func normalized(_ value: String?) -> ReaderImageStyle? {
        guard let value else {
            return nil
        }
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return allCases.first { $0.rawValue == normalized }
    }
}

import Foundation

public enum DiffKind: String, Codable, Equatable, Sendable {
    case field
    case request
    case body
    // Legacy name kept so older saved reports with `"text"` remain decodable.
    case text
    case migration
}

public struct DiffEntry: Codable, Equatable, Sendable {
    public var kind: DiffKind
    public var path: String
    public var expected: String
    public var actual: String

    public init(kind: DiffKind, path: String, expected: String, actual: String) {
        self.kind = kind
        self.path = path
        self.expected = expected
        self.actual = actual
    }
}

public struct DiffReport: Codable, Equatable, Sendable {
    public var entries: [DiffEntry]

    public init(entries: [DiffEntry] = []) {
        self.entries = entries
    }

    public var isEmpty: Bool {
        entries.isEmpty
    }

    public mutating func append(kind: DiffKind, path: String, expected: String, actual: String) {
        entries.append(DiffEntry(kind: kind, path: path, expected: expected, actual: actual))
    }
}

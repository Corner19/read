import Foundation
import ReadCompatibility

public struct SettingsGoldenRunner: Sendable {
    public init() {}

    public func run(fixture: GoldenFixture) -> DiffReport {
        guard fixture.kind == .settings,
              let input = fixture.input.objectValue
        else {
            return DiffReport(entries: [
                DiffEntry(kind: .field, path: "$", expected: "settings fixture", actual: "invalid fixture")
            ])
        }

        guard let actual = output(from: input) else {
            return DiffReport(entries: [
                DiffEntry(kind: .field, path: "$", expected: "valid settings fixture", actual: "invalid fixture")
            ])
        }
        return CompatibilityGoldenSuite().diff(expected: fixture.androidExpected, actual: actual, kind: .field)
    }

    public func output(from input: [String: JSONValue]) -> JSONValue? {
        guard let files = input["files"]?.arrayValue else {
            return nil
        }

        let preferenceFiles = files.compactMap { value -> JSONValue? in
            guard let object = value.objectValue,
                  let fileName = object["fileName"]?.stringValue,
                  let rawXML = object["rawXML"]?.stringValue,
                  let data = rawXML.data(using: .utf8)
            else {
                return nil
            }
            let file = AndroidPreferenceFileEnvelope(fileName: fileName, data: data)
            let sortedEntries = file.entries.sorted {
                if $0.key == $1.key {
                    return $0.type < $1.type
                }
                return $0.key < $1.key
            }
            return .object([
                "fileName": .string(file.fileName),
                "entryCount": .number(Double(file.entries.count)),
                "keys": .array(file.keys.map { .string($0) }),
                "entries": .array(sortedEntries.map { entry in
                    .object([
                        "key": .string(entry.key),
                        "type": .string(entry.type),
                        "value": entry.value
                    ])
                })
            ])
        }

        guard preferenceFiles.count == files.count else {
            return nil
        }

        let sortedFiles = preferenceFiles.sorted { left, right in
            (left.objectValue?["fileName"]?.stringValue ?? "") < (right.objectValue?["fileName"]?.stringValue ?? "")
        }
        return .object([
            "preferenceFiles": .array(sortedFiles)
        ])
    }
}

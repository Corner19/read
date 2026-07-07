import Foundation
import ReadCompatibility

public struct BackupFileSetGoldenRunner: Sendable {
    public init() {}

    public func run(fixture: GoldenFixture) -> DiffReport {
        guard fixture.kind == .backup,
              let input = fixture.input.objectValue
        else {
            return DiffReport(entries: [
                DiffEntry(kind: .migration, path: "$", expected: "backup fixture", actual: "invalid fixture")
            ])
        }

        do {
            let actual = try output(from: input)
            return CompatibilityGoldenSuite().diff(expected: fixture.androidExpected, actual: actual, kind: .migration)
        } catch {
            return DiffReport(entries: [
                DiffEntry(kind: .migration, path: "$", expected: "valid backup fixture", actual: String(describing: error))
            ])
        }
    }

    public func output(from input: [String: JSONValue]) throws -> JSONValue {
        guard let fileValues = input["files"]?.arrayValue else {
            throw BackupFileSetGoldenRunnerError.invalidFixture
        }

        var files = [String: Data]()
        for value in fileValues {
            guard let object = value.objectValue,
                  let fileName = object["fileName"]?.stringValue,
                  let content = object["content"]?.stringValue
            else {
                throw BackupFileSetGoldenRunnerError.invalidFixture
            }
            files[fileName] = Data(content.utf8)
        }

        guard files.count == fileValues.count else {
            throw BackupFileSetGoldenRunnerError.duplicateFileName
        }

        let fileSet = AndroidBackupFileSet(files: files)
        let restored = try AndroidBackupFileSet(zipData: fileSet.zipData())
        let classifications = restored.fileClassifications.map { classification in
            JSONValue.object([
                "fileName": .string(classification.fileName),
                "kind": .string(classification.kind.rawValue),
                "isParsedByCompatibilityCore": .bool(classification.isParsedByCompatibilityCore)
            ])
        }

        return .object([
            "fileNames": .array(restored.fileNames.map { .string($0) }),
            "fileCount": .number(Double(restored.fileNames.count)),
            "classifications": .array(classifications),
            "preservedObservedAndroidFileNames": .array(
                restored.preservedObservedAndroidFileNames.map { .string($0) }
            )
        ])
    }
}

public enum BackupFileSetGoldenRunnerError: Error, Equatable, Sendable {
    case invalidFixture
    case duplicateFileName
}

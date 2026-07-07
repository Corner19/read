import Foundation
import ReadCompatibility

public struct BackupEnvelopeGoldenRunner: Sendable {
    public init() {}

    public func run(fixture: GoldenFixture) -> DiffReport {
        guard fixture.kind == .backup,
              let input = fixture.input.objectValue
        else {
            return DiffReport(entries: [
                DiffEntry(kind: .migration, path: "$", expected: "backup envelope fixture", actual: "invalid fixture")
            ])
        }

        do {
            let actual = try output(from: input)
            return CompatibilityGoldenSuite().diff(expected: fixture.androidExpected, actual: actual, kind: .migration)
        } catch {
            return DiffReport(entries: [
                DiffEntry(kind: .migration, path: "$", expected: "valid backup envelope fixture", actual: String(describing: error))
            ])
        }
    }

    public func output(from input: [String: JSONValue]) throws -> JSONValue {
        let backup = AndroidBackupEnvelope(raw: input)
        let roundTripped = try AndroidBackupEnvelope(data: backup.exportedData())
        let report = roundTripped.migrationReport()
        return .object([
            "roundTrip": .object([
                "rawPreserved": .bool(roundTripped.raw == backup.raw),
                "unknownTopLevelPreserved": .bool(roundTripped.raw["unknownBackupField"] == backup.raw["unknownBackupField"])
            ]),
            "migrationReport": reportValue(report)
        ])
    }

    private func reportValue(_ report: MigrationReport) -> JSONValue {
        .object([
            "importedBookSourceCount": .number(Double(report.importedBookSourceCount)),
            "importedTtsEngineCount": .number(Double(report.importedTtsEngineCount)),
            "importedReplaceRuleCount": .number(Double(report.importedReplaceRuleCount)),
            "importedBookshelfGroupCount": .number(Double(report.importedBookshelfGroupCount)),
            "importedShelfBookCount": .number(Double(report.importedShelfBookCount)),
            "importedReaderAppearanceCount": .number(Double(report.importedReaderAppearanceCount)),
            "importedLocalBookCount": .number(Double(report.importedLocalBookCount)),
            "importedSubscriptionSourceCount": .number(Double(report.importedSubscriptionSourceCount)),
            "importedWebDAVConfigCount": .number(Double(report.importedWebDAVConfigCount)),
            "importedSettingsCount": .number(Double(report.importedSettingsCount)),
            "importedBookmarkCount": .number(Double(report.importedBookmarkCount)),
            "importedReadProgressCount": .number(Double(report.importedReadProgressCount)),
            "importedTextTocRuleCount": .number(Double(report.importedTextTocRuleCount)),
            "importedDictionaryRuleCount": .number(Double(report.importedDictionaryRuleCount)),
            "importedSearchHistoryCount": .number(Double(report.importedSearchHistoryCount)),
            "importedRuleSubscriptionCount": .number(Double(report.importedRuleSubscriptionCount)),
            "importedRssStarCount": .number(Double(report.importedRssStarCount)),
            "importedServerConfigCount": .number(Double(report.importedServerConfigCount)),
            "importedDirectLinkUploadRuleCount": .number(Double(report.importedDirectLinkUploadRuleCount)),
            "importedCoverRuleCount": .number(Double(report.importedCoverRuleCount)),
            "importedAndroidPreferenceFileCount": .number(Double(report.importedAndroidPreferenceFileCount)),
            "importedAndroidPreferenceEntryCount": .number(Double(report.importedAndroidPreferenceEntryCount)),
            "importedKeyboardAssistCount": .number(Double(report.importedKeyboardAssistCount)),
            "importedCachedImageCount": .number(Double(report.importedCachedImageCount)),
            "preservedTopLevelKeys": .array(report.preservedTopLevelKeys.map { .string($0) }),
            "preservedFileNames": .array(report.preservedFileNames.map { .string($0) }),
            "blockedReasons": .array(report.blockedReasons.map { .string($0) }),
            "diffEntryCount": .number(Double(report.diffReport.entries.count))
        ])
    }
}

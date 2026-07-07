import Foundation
import CoreFoundation
import ReadCompatibility
import ReadSourceEngine
import ReadSpeech
import ReadPurify
import ReadData
import ReadShareImport
import ReadUI
import ReadAppShell
import ZIPFoundation

func testCompatibilityImportRouterCoreAssets() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let router = CompatibilityImportRouter(repository: repository)

    let sourceResult = try router.importData(
        fixtureData("book-sources.seed"),
        fileName: AndroidBackupFileName.bookSource
    )
    try expect(sourceResult.kind == .bookSources, "Import router book source kind mismatch")
    try expect(sourceResult.report.importedBookSourceCount == 2, "Import router book source count mismatch")
    let importedSources = try repository.bookSources()
    try expect(importedSources.count == 2, "Import router book source persistence mismatch")

    let sourcePreview = try router.previewData(
        fixtureData("book-sources.seed"),
        fileName: AndroidBackupFileName.bookSource
    )
    let sourcePreviewRow = try expectValue(
        sourcePreview.assets.first { $0.label == "Book Sources" },
        "Import router source preview row missing"
    )
    try expect(sourcePreview.kind == .bookSources, "Import router source preview kind mismatch")
    try expect(sourcePreviewRow.incomingCount == 2, "Import router source preview incoming count mismatch")
    try expect(sourcePreviewRow.conflictCount == 2, "Import router source preview conflict count mismatch")
    try expect(sourcePreviewRow.createCount == 0, "Import router source preview create count mismatch")

    let sourceMergeResult = try router.importData(
        fixtureData("book-sources.seed"),
        fileName: AndroidBackupFileName.bookSource,
        strategy: .merge
    )
    try expect(sourceMergeResult.report.importedBookSourceCount == 0, "Import router merge should skip existing sources")
    try expect(
        sourceMergeResult.report.diffReport.entries.count == 2,
        "Import router merge should report skipped source conflicts"
    )
    let sourcesAfterMerge = try repository.bookSources()
    try expect(sourcesAfterMerge.count == 2, "Import router merge should preserve existing source count")

    let keepBothResult = try router.importData(
        fixtureData("book-sources.seed"),
        fileName: AndroidBackupFileName.bookSource,
        strategy: .keepBoth
    )
    try expect(keepBothResult.report.importedBookSourceCount == 2, "Import router keep-both source count mismatch")
    try expect(
        keepBothResult.report.diffReport.entries.count == 2,
        "Import router keep-both should report storage-only duplicate ids"
    )
    try expect(
        keepBothResult.report.diffReport.entries.allSatisfy { $0.actual.contains("kept both as") },
        "Import router keep-both diff entries should describe preserved duplicates"
    )
    let sourceRecordsAfterKeepBoth = try repository.bookSourceRecords()
    try expect(sourceRecordsAfterKeepBoth.count == 4, "Import router keep-both should preserve duplicate source rows")
    let sourceStorageIDs = Set(sourceRecordsAfterKeepBoth.map(\.storageID))
    try expect(
        sourceStorageIDs.contains("https://example.invalid/source#import-copy-2"),
        "Import router keep-both missing first duplicate storage id"
    )
    try expect(
        sourceStorageIDs.contains("https://two.example.invalid/source#import-copy-2"),
        "Import router keep-both missing second duplicate storage id"
    )
    let duplicatedSourceURLCount = sourceRecordsAfterKeepBoth.filter {
        $0.source.sourceURL == "https://example.invalid/source"
    }.count
    try expect(duplicatedSourceURLCount == 2, "Import router keep-both should preserve duplicate raw source URL")

    try MainActor.assumeIsolated {
        let viewModel = BookSourceManagementViewModel(repository: repository)
        try viewModel.load()
        try expect(viewModel.sources.count == 4, "Book source management should load keep-both duplicate rows")
        try expect(
            Set(viewModel.sources.map(\.id)).count == 4,
            "Book source management should expose unique storage ids for duplicate rows"
        )
        try viewModel.setEnabled(sourceID: "https://example.invalid/source#import-copy-2", enabled: false)
        let keptBothSource = try expectValue(
            try repository.bookSource(id: "https://example.invalid/source#import-copy-2"),
            "Book source management keep-both duplicate source missing after toggle"
        )
        try expect(!keptBothSource.isEnabled, "Book source management should update keep-both duplicate by storage id")
        let canonicalSource = try expectValue(
            try repository.bookSource(id: "https://example.invalid/source"),
            "Book source management canonical source missing after duplicate toggle"
        )
        try expect(canonicalSource.isEnabled, "Book source management should not toggle canonical source when duplicate changes")
    }

    let ttsResult = try router.importData(
        fixtureData("tts-engine.seed"),
        fileName: AndroidBackupFileName.httpTTS
    )
    try expect(ttsResult.kind == .ttsEngines, "Import router TTS kind mismatch")
    try expect(ttsResult.report.importedTtsEngineCount == 1, "Import router TTS count mismatch")

    let skipReplaceResult = try router.importData(
        fixtureData("replace-rules.seed"),
        fileName: AndroidBackupFileName.replaceRule,
        strategy: .skip
    )
    try expect(skipReplaceResult.report.importedReplaceRuleCount == 0, "Import router skip should not import replace rules")
    let rulesAfterSkip = try repository.replaceRules()
    try expect(rulesAfterSkip.isEmpty, "Import router skip should leave replace rules empty")

    let replaceResult = try router.importData(
        fixtureData("replace-rules.seed"),
        fileName: AndroidBackupFileName.replaceRule
    )
    try expect(replaceResult.kind == .replaceRules, "Import router replace kind mismatch")
    try expect(replaceResult.report.importedReplaceRuleCount == 2, "Import router replace count mismatch")

    let sniffedSource = try router.importData(fixtureData("book-source.seed"))
    try expect(sniffedSource.kind == .bookSources, "Import router content-sniffed source kind mismatch")

    let repairedControlCharacterSourceList = Data("""
    [
      {
        "bookSourceName": "Router Control Character Source",
        "bookSourceUrl": "https://router-control-character.example.invalid/source",
        "ruleContent": {
          "content": "@js:
    var value = 1;
    return value;"
        }
      }
    ]
    """.utf8)
    let repairedControlCharacterResult = try router.importData(
        repairedControlCharacterSourceList,
        fileName: "14119_737a886739d4319caaa3dae1177c285e.json"
    )
    try expect(
        repairedControlCharacterResult.kind == .bookSources,
        "Import router repaired control-character source kind mismatch"
    )
    try expect(
        repairedControlCharacterResult.report.importedBookSourceCount == 1,
        "Import router should import repaired control-character source"
    )

    let truncatedSourceList = Data("""
    [
      {
        "bookSourceName": "Router Prefix One",
        "bookSourceUrl": "https://router-prefix-one.example.invalid/source"
      },
      {
        "bookSourceName": "Router Prefix Two",
        "bookSourceUrl": "https://router-prefix-two.example.invalid/source"
      },
      {
        "bookSourceName": "Router Broken Tail",
        "bookSourceUrl": "https://router-prefix-broken.example.invalid/source",
        "ruleContent": {"content": "unterminated
    """.utf8)
    let truncatedSourceResult = try router.importData(truncatedSourceList, fileName: "random-source-list.json")
    try expect(truncatedSourceResult.kind == .bookSources, "Import router truncated source list kind mismatch")
    try expect(
        truncatedSourceResult.report.importedBookSourceCount == 2,
        "Import router should import complete sources before a truncated tail"
    )
    try expect(
        truncatedSourceResult.report.diffReport.entries.contains {
            $0.path == "bookSources" && $0.actual.contains("skipped damaged tail")
        },
        "Import router truncated source list should report recovery"
    )

    let largeTruncatedSourceList = syntheticTruncatedBookSourceArray(completeCount: 120)
    let largeTruncatedSourcePreview = try router.previewData(
        largeTruncatedSourceList,
        fileName: "14119_737a886739d4319caaa3dae1177c285e.json"
    )
    let largeTruncatedSourcePreviewRow = try expectValue(
        largeTruncatedSourcePreview.assets.first { $0.label == "Book Sources" },
        "Import router large recovered source preview row missing"
    )
    try expect(
        largeTruncatedSourcePreviewRow.incomingCount == 120,
        "Import router large recovered source preview incoming count mismatch"
    )
    try expect(
        largeTruncatedSourcePreview.report.diffReport.entries.contains {
            $0.path == "bookSources" && $0.actual.contains("skipped damaged tail")
        },
        "Import router large recovered source preview should report recovery"
    )
    let largeTruncatedSourceResult = try router.importData(
        largeTruncatedSourceList,
        fileName: "14119_737a886739d4319caaa3dae1177c285e.json"
    )
    try expect(
        largeTruncatedSourceResult.report.importedBookSourceCount == 120,
        "Import router large recovered source import count mismatch"
    )
    try expect(
        largeTruncatedSourceResult.report.diffReport.entries.contains {
            $0.path == "bookSources" && $0.actual.contains("skipped damaged tail")
        },
        "Import router large recovered source import should report recovery"
    )

    let sniffedTts = try router.importData(fixtureData("tts-engine-android-fields.seed"))
    try expect(sniffedTts.kind == .ttsEngines, "Import router content-sniffed TTS kind mismatch")

    let singleReplace = try RoundTrip.encodeObject([
        "replaceSummary": .string("Router Replace"),
        "replaceRule": .string("foo"),
        "replaceWith": .string("bar"),
        "regex": .bool(false),
        "isEnabled": .bool(true),
        "sortOrder": .number(90)
    ])
    let sniffedReplace = try router.importData(singleReplace)
    try expect(sniffedReplace.kind == .replaceRules, "Import router content-sniffed replace kind mismatch")
    let importedRules = try repository.replaceRules()
    try expect(importedRules.contains { $0.name == "Router Replace" }, "Import router replace persistence mismatch")

    let fileSet = AndroidBackupFileSet(files: [
        AndroidBackupFileName.bookSource: try fixtureData("book-sources.seed"),
        AndroidBackupFileName.httpTTS: try fixtureData("tts-engine.seed"),
        AndroidBackupFileName.replaceRule: try fixtureData("replace-rules.seed")
    ])
    let zipResult = try router.importData(try fileSet.zipData(), fileName: "router-backup.zip")
    try expect(zipResult.kind == .androidBackupFileSet, "Import router zip kind mismatch")
    try expect(zipResult.report.importedBookSourceCount == 2, "Import router zip source count mismatch")
    try expect(zipResult.report.importedTtsEngineCount == 1, "Import router zip TTS count mismatch")
    try expect(zipResult.report.importedReplaceRuleCount == 2, "Import router zip replace count mismatch")

    do {
        _ = try router.importData(Data(#"{"name":"ambiguous"}"#.utf8), fileName: "unknown.json")
        throw SmokeTestError.failed("Import router should reject ambiguous JSON")
    } catch let error as CompatibilityImportRouterError {
        try expect(
            error.localizedDescription == "unknown.json 不是可识别的书源、TTS、净化规则或 Android 备份。",
            "Import router ambiguous JSON error should be localized"
        )
    }

    do {
        _ = try router.importData(Data(#"[{"name":"broken"}"#.utf8), fileName: "broken.json")
        throw SmokeTestError.failed("Import router should reject invalid JSON")
    } catch let error as CompatibilityImportRouterError {
        try expect(
            error.localizedDescription == "broken.json 不是完整或有效的 JSON，可能下载、复制或分享过程中被截断。",
            "Import router invalid JSON error should be localized"
        )
    }
}

func testCompatibilityImportCenterViewModel() throws {
    try MainActor.assumeIsolated {
        let path = temporaryDatabasePath()
        defer { removeTemporaryDatabase(path: path) }

        let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
        let viewModel = CompatibilityImportCenterViewModel(repository: repository)

        do {
            _ = try viewModel.importData(fixtureData("book-sources.seed"), fileName: AndroidBackupFileName.bookSource)
            throw SmokeTestError.failed("Import center should require compliance confirmation")
        } catch CompatibilityImportCenterError.complianceConfirmationRequired {
            // Expected: importing user-controlled sources/backups requires an explicit authorization confirmation.
        }
        let sourcesBeforeConfirmation = try repository.bookSources()
        try expect(sourcesBeforeConfirmation.isEmpty, "Import center should not persist before compliance confirmation")

        do {
            _ = try viewModel.prepareIngressImport(.clipboard("[]", fileName: AndroidBackupFileName.bookSource))
            throw SmokeTestError.failed("Import center ingress should require compliance confirmation")
        } catch CompatibilityImportCenterError.complianceConfirmationRequired {
            // Expected: Share/URL/clipboard ingress follows the same compliance gate as file import.
        }

        viewModel.importReportingErrors(data: try fixtureData("book-sources.seed"), fileName: AndroidBackupFileName.bookSource)
        try expect(
            viewModel.errorMessage == CompatibilityImportCenterError.complianceConfirmationRequired.localizedDescription,
            "Import center should report missing compliance confirmation"
        )

        viewModel.acceptImportNotice()
        try expect(viewModel.hasAcceptedImportNotice, "Import center compliance confirmation not accepted")
        try expect(viewModel.errorMessage == nil, "Import center should clear compliance confirmation error")

        let preview = try viewModel.prepareImportData(
            fixtureData("book-sources.seed"),
            fileName: AndroidBackupFileName.bookSource
        )
        try expect(preview.kind == .bookSources, "Import center preview kind mismatch")
        try expect(preview.assets.first?.incomingCount == 2, "Import center preview source count mismatch")
        try expect(preview.details.count == 2, "Import center preview detail count mismatch")
        try expect(
            preview.details.allSatisfy { $0.resolution == .create },
            "Import center preview should mark new sources as create"
        )
        try expect(
            preview.details.contains { $0.assetID == "https://example.invalid/source" && $0.displayName == "Synthetic Source" },
            "Import center preview missing source detail"
        )
        try expect(viewModel.pendingImport?.preview == preview, "Import center pending preview mismatch")
        let sourcesAfterPreview = try repository.bookSources()
        try expect(sourcesAfterPreview.isEmpty, "Import center preview should not persist sources")

        let result = try viewModel.commitPendingImport(strategy: .overwrite)

        try expect(result.kind == .bookSources, "Import center result kind mismatch")
        try expect(result.rows.contains { $0.label == "书源" && $0.count == 2 }, "Import center source row mismatch")
        try expect(viewModel.lastResult == result, "Import center last result mismatch")
        try expect(viewModel.pendingImport == nil, "Import center should clear pending import after commit")

        let truncatedSourceList = Data("""
        [
          {
            "bookSourceName": "Center Prefix One",
            "bookSourceUrl": "https://center-prefix-one.example.invalid/source"
          },
          {
            "bookSourceName": "Center Prefix Two",
            "bookSourceUrl": "https://center-prefix-two.example.invalid/source"
          },
          {
            "bookSourceName": "Center Broken Tail",
            "bookSourceUrl": "https://center-prefix-broken.example.invalid/source",
            "ruleContent": {"content": "unterminated
        """.utf8)
        let truncatedPreview = try viewModel.prepareImportData(
            truncatedSourceList,
            fileName: "14119_737a886739d4319caaa3dae1177c285e.json"
        )
        try expect(truncatedPreview.kind == .bookSources, "Import center truncated source preview kind mismatch")
        try expect(
            truncatedPreview.assets.first?.incomingCount == 2,
            "Import center should preview complete sources before a truncated tail"
        )
        let truncatedResult = try viewModel.commitPendingImport(strategy: .overwrite)
        try expect(
            truncatedResult.rows.contains { $0.label == "书源" && $0.count == 2 },
            "Import center should import complete sources before a truncated tail"
        )

        let conflictPreview = try viewModel.prepareImportData(
            fixtureData("book-sources.seed"),
            fileName: AndroidBackupFileName.bookSource
        )
        try expect(conflictPreview.hasConflicts, "Import center conflict preview should detect existing sources")
        try expect(
            conflictPreview.details.allSatisfy { $0.resolution == .overwrite },
            "Import center conflict preview should mark existing sources as overwrite"
        )
        let keepBothResult = try viewModel.commitPendingImport(strategy: .keepBoth)
        try expect(keepBothResult.diffCount == 2, "Import center keep-both result should expose migration notes")

        var schemeComponents = URLComponents(string: "read://import")!
        schemeComponents.queryItems = [
            URLQueryItem(name: "kind", value: "bookSource"),
            URLQueryItem(name: "payload", value: try fixtureData("book-sources.seed").base64EncodedString())
        ]
        let schemePreview = try viewModel.prepareURLSchemeImport(
            try expectValue(schemeComponents.url, "Import center URL scheme should build")
        )
        try expect(schemePreview.kind == .bookSources, "Import center URL scheme preview kind mismatch")
        try expect(viewModel.lastIngress?.origin == .urlScheme, "Import center URL scheme ingress origin mismatch")
        try expect(viewModel.lastIngress?.fileName == AndroidBackupFileName.bookSource, "Import center URL scheme file name mismatch")
        let sourceFixtureByteCount = try fixtureData("book-sources.seed").count
        try expect(viewModel.lastIngress?.byteCount == sourceFixtureByteCount, "Import center URL scheme byte count mismatch")
        viewModel.cancelPendingImport()

        let clipboardText = try expectValue(
            String(data: fixtureData("replace-rules.seed"), encoding: .utf8),
            "Replace rule fixture should be UTF-8"
        )
        let clipboardPreview = try viewModel.prepareIngressImport(
            .clipboard(clipboardText, fileName: AndroidBackupFileName.replaceRule)
        )
        try expect(clipboardPreview.kind == .replaceRules, "Import center clipboard preview kind mismatch")
        try expect(viewModel.lastIngress?.origin == .clipboard, "Import center clipboard ingress origin mismatch")
        let clipboardResult = try viewModel.commitPendingImport(strategy: .overwrite)
        try expect(
            clipboardResult.rows.contains { $0.label == "净化规则" && $0.count == 2 },
            "Import center clipboard import row mismatch"
        )

        var remoteComponents = URLComponents(string: "read://import")!
        remoteComponents.queryItems = [
            URLQueryItem(name: "kind", value: "tts"),
            URLQueryItem(name: "url", value: "https://import.example.invalid/httpTTS.json")
        ]
        let remoteURL = try expectValue(remoteComponents.url, "Import center remote URL scheme should build")
        let remotePreview = try viewModel.prepareURLSchemeImport(remoteURL) { url in
            try expect(url.absoluteString == "https://import.example.invalid/httpTTS.json", "Import center remote fetch URL mismatch")
            return try fixtureData("tts-engine.seed")
        }
        try expect(remotePreview.kind == .ttsEngines, "Import center remote preview kind mismatch")
        try expect(viewModel.lastIngress?.origin == .urlScheme, "Import center remote ingress origin mismatch")
        try expect(viewModel.lastIngress?.remoteURL?.absoluteString == "https://import.example.invalid/httpTTS.json", "Import center remote URL mismatch")
        let remoteResult = try viewModel.commitPendingImport(strategy: .overwrite)
        try expect(
            remoteResult.rows.contains { $0.label == "TTS 引擎" && $0.count == 1 },
            "Import center remote import row mismatch"
        )

        var invalidRemoteComponents = URLComponents(string: "read://import")!
        invalidRemoteComponents.queryItems = [
            URLQueryItem(name: "kind", value: "tts"),
            URLQueryItem(name: "url", value: "httpx://import.example.invalid/httpTTS.json")
        ]
        do {
            _ = try CompatibilityImportURLSchemeParser().parse(
                try expectValue(invalidRemoteComponents.url, "Import center invalid remote URL should build")
            )
            throw SmokeTestError.failed("Import center should reject non-HTTP remote URL schemes")
        } catch let error as CompatibilityImportIngressError {
            try expect(
                error == .invalidRemoteURL("httpx://import.example.invalid/httpTTS.json"),
                "Import center invalid remote URL scheme error mismatch"
            )
        }

        let qrJSON = try expectValue(
            String(data: fixtureData("book-source.seed"), encoding: .utf8),
            "Book source fixture should be UTF-8"
        )
        let qrJSONPreview = try viewModel.prepareIngressImport(
            try CompatibilityImportIngressPayload.qrCode(qrJSON)
        )
        try expect(qrJSONPreview.kind == .bookSources, "Import center QR JSON preview kind mismatch")
        try expect(viewModel.lastIngress?.origin == .qrCode, "Import center QR JSON ingress origin mismatch")
        viewModel.cancelPendingImport()

        let legadoQR = "legado://import/bookSource?src=https%3A%2F%2Fimport.example.invalid%2FbookSource.json"
        let legadoQRPreview = try viewModel.prepareIngressImport(
            try CompatibilityImportIngressPayload.qrCode(legadoQR)
        ) { url in
            try expect(
                url.absoluteString == "https://import.example.invalid/bookSource.json",
                "Import center Legado QR remote URL mismatch"
            )
            return try fixtureData("book-sources.seed")
        }
        try expect(legadoQRPreview.kind == .bookSources, "Import center Legado QR preview kind mismatch")
        try expect(viewModel.lastIngress?.origin == .qrCode, "Import center Legado QR ingress origin mismatch")
        try expect(viewModel.lastIngress?.fileName == AndroidBackupFileName.bookSource, "Import center Legado QR file name mismatch")
        try expect(
            viewModel.lastIngress?.remoteURL?.absoluteString == "https://import.example.invalid/bookSource.json",
            "Import center Legado QR ingress remote URL mismatch"
        )
        viewModel.cancelPendingImport()

        let shareDirectory = FileManager.default
            .temporaryDirectory
            .appendingPathComponent("read-share-import-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: shareDirectory) }
        let shareStore = ShareImportPayloadStore(directory: shareDirectory)
        let shareMetadata = try shareStore.save(
            data: try fixtureData("replace-rules.seed"),
            fileName: "../replaceRule.json",
            suggestedKind: .replace,
            now: Date(timeIntervalSince1970: 1_789_000_000)
        )
        try expect(shareMetadata.fileName == AndroidBackupFileName.replaceRule, "Share import file name should be sanitized")
        let shareURL = try ShareImportURLBuilder().url(for: shareMetadata)
        let sharePreview = try viewModel.prepareURLSchemeImport(shareURL, sharedPayloadLoader: shareStore.load(id:))
        try expect(sharePreview.kind == .replaceRules, "Import center share extension preview kind mismatch")
        try expect(viewModel.lastIngress?.origin == .shareExtension, "Import center share extension ingress origin mismatch")
        try expect(viewModel.lastIngress?.sharedImportID == shareMetadata.id, "Import center share extension id mismatch")
        let shareFixtureByteCount = try fixtureData("replace-rules.seed").count
        try expect(viewModel.lastIngress?.byteCount == shareFixtureByteCount, "Import center share extension byte count mismatch")
        viewModel.cancelPendingImport()

        let fileSet = AndroidBackupFileSet(files: [
            AndroidBackupFileName.httpTTS: try fixtureData("tts-engine.seed"),
            AndroidBackupFileName.replaceRule: try fixtureData("replace-rules.seed")
        ])
        let zipResult = try viewModel.importData(try fileSet.zipData(), fileName: "center.zip")
        try expect(zipResult.kind == .androidBackupFileSet, "Import center zip result kind mismatch")
        try expect(zipResult.rows.contains { $0.label == "TTS 引擎" && $0.count == 1 }, "Import center zip TTS row mismatch")
        try expect(zipResult.rows.contains { $0.label == "净化规则" && $0.count == 2 }, "Import center zip replace row mismatch")

        viewModel.importReportingErrors(data: Data(#"{"name":"ambiguous"}"#.utf8), fileName: "unknown.json")
        try expect(viewModel.errorMessage != nil, "Import center should report ambiguous JSON")

        _ = CompatibilityImportCenterView(viewModel: viewModel)
    }
}

func testCompatibilityRepositoryRoundTrip() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())

    let source = try BookSourceEnvelope(data: fixtureData("book-source.seed"))
    let sourceID = try repository.saveBookSource(source)
    let loadedSource = try repository.bookSource(id: sourceID)
    try expect(loadedSource?.raw == source.raw, "Stored book source raw JSON changed")

    let tts = try TtsEngineConfig(data: fixtureData("tts-engine.seed"))
    _ = try repository.saveTtsEngine(tts)
    let storedTtsEngines = try repository.ttsEngines()
    try expect(storedTtsEngines.first?.raw == tts.raw, "Stored TTS raw JSON changed")

    let rules = try JSONDecoder().decode([ReplaceRule].self, from: fixtureData("replace-rules.seed"))
    _ = try repository.saveReplaceRules(rules)
    let storedRules = try repository.replaceRules()
    try expect(storedRules == rules, "Stored replace rules changed")

    let backup = try AndroidBackupEnvelope(data: fixtureData("android-backup.seed"))
    let report = try repository.importBackup(backup)
    let loadedBackup = try repository.androidBackup()

    try expect(loadedBackup?.raw.keys.sorted() == backup.raw.keys.sorted(), "Stored Android backup top-level keys changed")
    try expect(loadedBackup?.bookSources == backup.bookSources, "Stored Android backup book sources changed")
    try expect(loadedBackup?.ttsEngines == backup.ttsEngines, "Stored Android backup TTS engines changed")
    try expect(loadedBackup?.replaceRules == backup.replaceRules, "Stored Android backup replace rules changed")
    try expect(
        loadedBackup?.webDAVConfigs.allSatisfy { $0.password == nil } == true,
        "Stored Android backup should remove WebDAV passwords"
    )
    try expect(
        loadedBackup?.serverConfigs.allSatisfy { server in
            guard let config = server.config?.data(using: .utf8).flatMap({ try? RoundTrip.decodeObject($0) }) else {
                return true
            }
            return config["password"] == nil && config["passwd"] == nil
        } == true,
        "Stored Android backup should remove server config passwords"
    )
    try expect(report.importedBookSourceCount == 2, "Repository backup source import count mismatch")
    let importedSources = try repository.bookSources()
    let importedTtsEngines = try repository.ttsEngines()
    let importedRules = try repository.replaceRules()
    try expect(importedSources.count == 2, "Repository book source count mismatch")
    try expect(importedTtsEngines.count == 1, "Repository TTS count mismatch")
    try expect(importedRules.count == 2, "Repository replace rule count mismatch")

    let exportedBackup = try repository.exportBackup(createdAt: "2026-07-03T00:00:00Z")
    try expect(exportedBackup.bookSources.count == 2, "Exported backup source count mismatch")
    try expect(exportedBackup.ttsEngines.count == 1, "Exported backup TTS count mismatch")
    try expect(exportedBackup.replaceRules.count == 2, "Exported backup replace rule count mismatch")
    try expect(exportedBackup.searchHistories.count == 1, "Exported backup search history count mismatch")
    try expect(exportedBackup.ruleSubscriptions.count == 1, "Exported backup source subscription count mismatch")
    try expect(exportedBackup.rssStars.count == 1, "Exported backup RSS star count mismatch")
    try expect(exportedBackup.serverConfigs.count == 1, "Exported backup server config count mismatch")
    try expect(exportedBackup.directLinkUploadRules.count == 1, "Exported backup direct link upload rule count mismatch")
    try expect(exportedBackup.coverRules.count == 1, "Exported backup cover rule count mismatch")
    try expect(exportedBackup.keyboardAssists.count == 1, "Exported backup keyboard assist count mismatch")

    let secondPath = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: secondPath) }
    let secondRepository = try CompatibilityRepository(queue: CompatibilityDatabase(path: secondPath).openQueue())
    _ = try secondRepository.importBackup(exportedBackup)
    let reimportedSources = try secondRepository.bookSources()
    let reimportedTtsEngines = try secondRepository.ttsEngines()
    let reimportedRules = try secondRepository.replaceRules()
    let reimportedSearchHistories = try secondRepository.searchHistoryEntries()
    let reimportedRuleSubscriptions = try secondRepository.ruleSubscriptions()
    let reimportedRssStars = try secondRepository.rssStars()
    let reimportedServerConfigs = try secondRepository.serverConfigs()
    let reimportedDirectLinkUploadRules = try secondRepository.directLinkUploadRules()
    let reimportedCoverRules = try secondRepository.coverRules()
    let reimportedKeyboardAssists = try secondRepository.keyboardAssists()
    try expect(reimportedSources.count == 2, "Re-imported backup source count mismatch")
    try expect(reimportedTtsEngines.count == 1, "Re-imported backup TTS count mismatch")
    try expect(reimportedRules.count == 2, "Re-imported backup replace rule count mismatch")
    try expect(reimportedSearchHistories.count == 1, "Re-imported backup search history count mismatch")
    try expect(reimportedRuleSubscriptions.count == 1, "Re-imported backup source subscription count mismatch")
    try expect(reimportedRssStars.count == 1, "Re-imported backup RSS star count mismatch")
    try expect(reimportedServerConfigs.count == 1, "Re-imported backup server config count mismatch")
    try expect(reimportedDirectLinkUploadRules.count == 1, "Re-imported backup direct link upload rule count mismatch")
    try expect(reimportedCoverRules.count == 1, "Re-imported backup cover rule count mismatch")
    try expect(reimportedKeyboardAssists.count == 1, "Re-imported backup keyboard assist count mismatch")

    let repositoryConfigXMLData = """
    <?xml version='1.0' encoding='utf-8' standalone='yes' ?>
    <map>
      <string name="launcherIcon">repository</string>
      <int name="readStyleSelect" value="3" />
    </map>
    """.data(using: .utf8)!
    let repositoryVideoConfigXMLData = """
    <?xml version='1.0' encoding='utf-8' standalone='yes' ?>
    <map>
      <boolean name="hardwareDecode" value="true" />
    </map>
    """.data(using: .utf8)!
    let fileSet = AndroidBackupFileSet(files: [
        AndroidBackupFileName.bookSource: try RoundTrip.encodeArray([.object(source.raw)]),
        AndroidBackupFileName.httpTTS: try RoundTrip.encodeArray([.object(tts.raw)]),
        AndroidBackupFileName.replaceRule: try RoundTrip.encodeArray(rules.map { .object($0.raw) }),
        AndroidBackupFileName.rssSources: try RoundTrip.encodeArray([
            .object([
                "sourceUrl": .string("https://rss.example.invalid/repository-source"),
                "sourceName": .string("Repository Android RSS Source"),
                "enabled": .bool(true),
                "unknownCompatibilityField": .string("preserve-me")
            ])
        ]),
        AndroidBackupFileName.themeConfig: try RoundTrip.encodeArray([
            .object([
                "themeName": .string("Repository Android Theme"),
                "primaryColor": .string("#112233"),
                "backgroundColor": .string("#FAFAFA"),
                "unknownCompatibilityField": .string("preserve-theme")
            ])
        ]),
        AndroidBackupFileName.readConfig: try RoundTrip.encodeArray([
            .object([
                "name": .string("Repository Android Read Config"),
                "textSize": .number(22),
                "lineSpacingExtra": .number(9),
                "unknownCompatibilityField": .string("preserve-read-config")
            ])
        ]),
        AndroidBackupFileName.bookGroup: try RoundTrip.encodeArray([
            .object([
                "groupId": .number(8),
                "groupName": .string("Repository Android Group"),
                "order": .number(4),
                "unknownCompatibilityField": .string("preserve-group")
            ])
        ]),
        AndroidBackupFileName.bookshelf: try RoundTrip.encodeArray([
            .object([
                "bookUrl": .string("https://book.example.invalid/repository"),
                "name": .string("Repository Android Book"),
                "author": .string("Repository Author"),
                "origin": .string("https://source.example.invalid/repository"),
                "originName": .string("Repository Android Source"),
                "group": .number(8),
                "order": .number(6),
                "latestChapterTitle": .string("Chapter 10"),
                "durChapterTime": .number(1720002000000)
            ])
        ]),
        AndroidBackupFileName.bookmark: try RoundTrip.encodeArray([
            .object([
                "time": .number(1720003000000),
                "bookName": .string("Repository Android Book"),
                "bookAuthor": .string("Repository Author"),
                "chapterIndex": .number(3),
                "chapterPos": .number(42),
                "chapterName": .string("Chapter 3"),
                "bookText": .string("synthetic repository context"),
                "content": .string("synthetic repository note"),
                "unknownCompatibilityField": .string("preserve-bookmark")
            ])
        ]),
        AndroidBackupFileName.readRecord: try RoundTrip.encodeArray([
            .object([
                "name": .string("Repository Android Book"),
                "author": .string("Repository Author"),
                "durChapterIndex": .number(4),
                "durChapterPos": .number(128),
                "durChapterTime": .number(1720005000000),
                "durChapterTitle": .string("Chapter 4"),
                "unknownCompatibilityField": .string("preserve-read-record")
            ])
        ]),
        AndroidBackupFileName.searchHistory: try RoundTrip.encodeArray([
            .string("repository keyword"),
            .object([
                "keyword": .string("repository android keyword"),
                "time": .number(1720007000000),
                "sourceName": .string("Repository Android Source"),
                "unknownCompatibilityField": .string("preserve-search-history")
            ])
        ]),
        AndroidBackupFileName.sourceSub: try RoundTrip.encodeArray([
            .object([
                "id": .number(32),
                "name": .string("Repository Android Source Subscription"),
                "url": .string("https://subscription.example.invalid/repository-sources.json"),
                "type": .number(0),
                "customOrder": .number(5),
                "autoUpdate": .bool(true),
                "update": .number(1720008000000),
                "sourceUrl": .string("https://source.example.invalid/repository"),
                "unknownCompatibilityField": .string("preserve-source-sub")
            ])
        ]),
        AndroidBackupFileName.rssStar: try RoundTrip.encodeArray([
            .object([
                "origin": .string("https://rss.example.invalid/repository-source"),
                "sort": .string("repository"),
                "title": .string("Repository Android RSS Star"),
                "starTime": .number(1720008500000),
                "link": .string("https://rss.example.invalid/item/repository"),
                "pubDate": .string("2026-07-03T00:00:00Z"),
                "description": .string("synthetic repository RSS description"),
                "content": .string("synthetic repository RSS content"),
                "image": .string("https://rss.example.invalid/repository.jpg"),
                "group": .string("Repository RSS Group"),
                "variable": .string("{\"token\":\"repository\"}"),
                "type": .number(2),
                "durPos": .number(14),
                "unknownCompatibilityField": .string("preserve-rss-star")
            ])
        ]),
        AndroidBackupFileName.servers: try RoundTrip.encodeArray([
            .object([
                "id": .number(42),
                "name": .string("Repository Android Server"),
                "type": .string("WEBDAV"),
                "config": .string("{\"url\":\"https://webdav.example.invalid/repository\",\"username\":\"synthetic-user\",\"password\":\"\"}"),
                "sortNumber": .number(8),
                "unknownCompatibilityField": .string("preserve-server")
            ])
        ]),
        AndroidBackupFileName.directLinkUploadRule: try RoundTrip.encodeObject([
            "uploadUrl": .string("https://upload.example.invalid/repository"),
            "downloadUrlRule": .string("$.download"),
            "summary": .string("Repository Android direct link upload"),
            "compress": .bool(true),
            "unknownCompatibilityField": .string("preserve-direct-link")
        ]),
        AndroidBackupFileName.coverRule: try RoundTrip.encodeObject([
            "enable": .bool(true),
            "searchUrl": .string("https://cover.example.invalid/repository?name={{name}}"),
            "coverRule": .string("$.cover"),
            "header": .string("User-Agent: Synthetic"),
            "unknownCompatibilityField": .string("preserve-cover-rule")
        ]),
        AndroidBackupFileName.keyboardAssists: try RoundTrip.encodeArray([
            .object([
                "type": .number(1),
                "key": .string("Space"),
                "value": .string("repository assist"),
                "serialNo": .number(4),
                "unknownCompatibilityField": .string("preserve-keyboard-assist")
            ])
        ]),
        AndroidBackupFileName.txtTocRule: try RoundTrip.encodeArray([
            .object([
                "id": .number(18),
                "name": .string("Repository Android TXT TOC"),
                "rule": .string("^(Section\\s+\\d+)$"),
                "example": .string("Section 8"),
                "serialNumber": .number(3),
                "enable": .bool(true),
                "unknownCompatibilityField": .string("preserve-txt-toc")
            ])
        ]),
        AndroidBackupFileName.dictRule: try RoundTrip.encodeArray([
            .object([
                "name": .string("Repository Android Dictionary"),
                "urlRule": .string("https://dict.example.invalid/repository?word={{word}}"),
                "showRule": .string("$.definition"),
                "sortNumber": .number(6),
                "enabled": .bool(true),
                "unknownCompatibilityField": .string("preserve-dict-rule")
            ])
        ]),
        AndroidBackupFileName.configXML: repositoryConfigXMLData,
        AndroidBackupFileName.videoConfigXML: repositoryVideoConfigXMLData
    ])
    let fileSetReport = try repository.importBackupFileSet(fileSet, id: "zip")
    try expect(fileSetReport.importedBookSourceCount == 1, "Repository file set source import count mismatch")
    try expect(fileSetReport.importedBookshelfGroupCount == 1, "Repository file set Android group import count mismatch")
    try expect(fileSetReport.importedShelfBookCount == 1, "Repository file set Android shelf book import count mismatch")
    try expect(fileSetReport.importedBookmarkCount == 1, "Repository file set Android bookmark import count mismatch")
    try expect(fileSetReport.importedReadProgressCount == 1, "Repository file set Android readRecord import count mismatch")
    try expect(fileSetReport.importedSearchHistoryCount == 2, "Repository file set Android searchHistory import count mismatch")
    try expect(fileSetReport.importedRuleSubscriptionCount == 1, "Repository file set Android sourceSub import count mismatch")
    try expect(fileSetReport.importedRssStarCount == 1, "Repository file set Android rssStar import count mismatch")
    try expect(fileSetReport.importedServerConfigCount == 1, "Repository file set Android servers import count mismatch")
    try expect(fileSetReport.importedDirectLinkUploadRuleCount == 1, "Repository file set Android directLinkUploadRule import count mismatch")
    try expect(fileSetReport.importedCoverRuleCount == 1, "Repository file set Android coverRule import count mismatch")
    try expect(fileSetReport.importedAndroidPreferenceFileCount == 2, "Repository file set Android preference file import count mismatch")
    try expect(fileSetReport.importedAndroidPreferenceEntryCount == 3, "Repository file set Android preference entry import count mismatch")
    try expect(fileSetReport.importedKeyboardAssistCount == 1, "Repository file set Android keyboardAssists import count mismatch")
    try expect(fileSetReport.importedTextTocRuleCount == 1, "Repository file set Android txtTocRule import count mismatch")
    try expect(fileSetReport.importedDictionaryRuleCount == 1, "Repository file set Android dictRule import count mismatch")
    try expect(fileSetReport.importedReaderAppearanceCount == 2, "Repository file set Android appearance import count mismatch")
    try expect(fileSetReport.importedSubscriptionSourceCount == 1, "Repository file set Android RSS import count mismatch")
    let importedGroups = try repository.bookshelfGroups()
    let importedShelfBooks = try repository.shelfBooks()
    try expect(
        importedGroups.contains { $0.id == "8" && $0.name == "Repository Android Group" },
        "Repository Android bookGroup not imported"
    )
    try expect(
        importedShelfBooks.contains { $0.title == "Repository Android Book" && $0.groupID == "8" },
        "Repository Android bookshelf book not imported"
    )
    let importedBookmarks = try repository.readerBookmarks(bookTitle: "Repository Android Book", author: "Repository Author")
    try expect(importedBookmarks.count == 1, "Repository Android bookmark not imported")
    try expect(importedBookmarks.first?.chapterPosition == 42, "Repository Android bookmark position mismatch")
    try expect(
        importedBookmarks.first?.raw["unknownCompatibilityField"] == .string("preserve-bookmark"),
        "Repository Android bookmark raw field mismatch"
    )
    let importedProgress = try repository.readerProgressRecords(bookTitle: "Repository Android Book", author: "Repository Author")
    try expect(importedProgress.count == 1, "Repository Android readRecord not imported")
    try expect(importedProgress.first?.chapterPosition == 128, "Repository Android readRecord position mismatch")
    try expect(
        importedProgress.first?.raw["unknownCompatibilityField"] == .string("preserve-read-record"),
        "Repository Android readRecord raw field mismatch"
    )
    let importedSearchHistories = try repository.searchHistoryEntries(keyword: "repository android keyword")
    try expect(importedSearchHistories.count == 1, "Repository Android searchHistory not imported")
    try expect(importedSearchHistories.first?.sourceName == "Repository Android Source", "Repository Android searchHistory source mismatch")
    try expect(
        importedSearchHistories.first?.raw.objectValue?["unknownCompatibilityField"] == .string("preserve-search-history"),
        "Repository Android searchHistory raw field mismatch"
    )
    let importedRuleSubscriptions = try repository.ruleSubscriptions(type: 0)
    try expect(
        importedRuleSubscriptions.contains { $0.name == "Repository Android Source Subscription" && $0.customOrder == 5 },
        "Repository Android sourceSub not imported"
    )
    try expect(
        importedRuleSubscriptions.first { $0.name == "Repository Android Source Subscription" }?.raw["unknownCompatibilityField"] == .string("preserve-source-sub"),
        "Repository Android sourceSub raw field mismatch"
    )
    let importedRssStars = try repository.rssStars(origin: "https://rss.example.invalid/repository-source")
    try expect(
        importedRssStars.contains { $0.title == "Repository Android RSS Star" && $0.durPos == 14 },
        "Repository Android rssStar not imported"
    )
    try expect(
        importedRssStars.first?.raw["unknownCompatibilityField"] == .string("preserve-rss-star"),
        "Repository Android rssStar raw field mismatch"
    )
    let importedServerConfigs = try repository.serverConfigs(type: "WEBDAV")
    try expect(
        importedServerConfigs.contains { $0.name == "Repository Android Server" && $0.webDAVURL == "https://webdav.example.invalid/repository" },
        "Repository Android servers not imported"
    )
    try expect(
        importedServerConfigs.first { $0.name == "Repository Android Server" }?.raw["unknownCompatibilityField"] == .string("preserve-server"),
        "Repository Android servers raw field mismatch"
    )
    let importedDirectLinkUploadRules = try repository.directLinkUploadRules()
    try expect(
        importedDirectLinkUploadRules.contains { $0.summary == "Repository Android direct link upload" && $0.compress },
        "Repository Android directLinkUploadRule not imported"
    )
    try expect(
        importedDirectLinkUploadRules.first?.raw["unknownCompatibilityField"] == .string("preserve-direct-link"),
        "Repository Android directLinkUploadRule raw field mismatch"
    )
    let importedCoverRules = try repository.coverRules(enabledOnly: true)
    try expect(
        importedCoverRules.contains { $0.searchURL == "https://cover.example.invalid/repository?name={{name}}" },
        "Repository Android coverRule not imported"
    )
    try expect(
        importedCoverRules.first?.raw["unknownCompatibilityField"] == .string("preserve-cover-rule"),
        "Repository Android coverRule raw field mismatch"
    )
    let importedPreferenceFiles = try repository.androidPreferenceFiles()
    try expect(
        importedPreferenceFiles.contains { $0.fileName == AndroidBackupFileName.configXML && $0.keys == ["launcherIcon", "readStyleSelect"] },
        "Repository Android config XML not imported"
    )
    try expect(
        importedPreferenceFiles.contains { $0.fileName == AndroidBackupFileName.videoConfigXML && $0.keys == ["hardwareDecode"] },
        "Repository Android video config XML not imported"
    )
    let importedKeyboardAssists = try repository.keyboardAssists(type: 1)
    try expect(
        importedKeyboardAssists.contains { $0.key == "Space" && $0.serialNumber == 4 },
        "Repository Android keyboardAssists not imported"
    )
    try expect(
        importedKeyboardAssists.first { $0.key == "Space" }?.raw["unknownCompatibilityField"] == .string("preserve-keyboard-assist"),
        "Repository Android keyboardAssists raw field mismatch"
    )
    let importedTextTocRules = try repository.textTocRules(enabledOnly: true)
    try expect(
        importedTextTocRules.contains { $0.name == "Repository Android TXT TOC" && $0.serialNumber == 3 },
        "Repository Android txtTocRule not imported"
    )
    try expect(
        importedTextTocRules.first { $0.name == "Repository Android TXT TOC" }?.raw["unknownCompatibilityField"] == .string("preserve-txt-toc"),
        "Repository Android txtTocRule raw field mismatch"
    )
    let importedDictionaryRules = try repository.dictionaryRules(enabledOnly: true)
    try expect(
        importedDictionaryRules.contains { $0.name == "Repository Android Dictionary" && $0.sortNumber == 6 },
        "Repository Android dictRule not imported"
    )
    try expect(
        importedDictionaryRules.first { $0.name == "Repository Android Dictionary" }?.raw["unknownCompatibilityField"] == .string("preserve-dict-rule"),
        "Repository Android dictRule raw field mismatch"
    )
    let importedAppearances = try repository.readerAppearances()
    try expect(
        importedAppearances.contains { $0.kind == .theme && $0.name == "Repository Android Theme" },
        "Repository Android themeConfig not imported"
    )
    try expect(
        importedAppearances.contains { $0.kind == .layout && $0.name == "Repository Android Read Config" },
        "Repository Android readConfig not imported"
    )
    let importedSubscriptions = try repository.subscriptionSources()
    try expect(
        importedSubscriptions.contains { $0.name == "Repository Android RSS Source" },
        "Repository Android RSS source not imported"
    )
    let exportedFileSet = try repository.exportBackupFileSet(id: "zip")
    let exportedFileSetSources = try exportedFileSet.bookSources()
    try expect(exportedFileSet.files[AndroidBackupFileName.configXML] == repositoryConfigXMLData, "Repository file set config XML changed")
    try expect(exportedFileSet.files[AndroidBackupFileName.videoConfigXML] == repositoryVideoConfigXMLData, "Repository file set video config XML changed")
    try expect(exportedFileSet.files[AndroidBackupFileName.rssSources] != nil, "Repository file set Android rssSources file not preserved")
    try expect(exportedFileSet.files[AndroidBackupFileName.themeConfig] != nil, "Repository file set Android themeConfig file not preserved")
    try expect(exportedFileSet.files[AndroidBackupFileName.readConfig] != nil, "Repository file set Android readConfig file not preserved")
    try expect(exportedFileSet.files[AndroidBackupFileName.bookGroup] != nil, "Repository file set Android bookGroup file not preserved")
    try expect(exportedFileSet.files[AndroidBackupFileName.bookmark] != nil, "Repository file set Android bookmark file not preserved")
    try expect(exportedFileSet.files[AndroidBackupFileName.readRecord] != nil, "Repository file set Android readRecord file not preserved")
    try expect(exportedFileSet.files[AndroidBackupFileName.searchHistory] != nil, "Repository file set Android searchHistory file not preserved")
    try expect(exportedFileSet.files[AndroidBackupFileName.sourceSub] != nil, "Repository file set Android sourceSub file not preserved")
    try expect(exportedFileSet.files[AndroidBackupFileName.rssStar] != nil, "Repository file set Android rssStar file not preserved")
    try expect(exportedFileSet.files[AndroidBackupFileName.servers] != nil, "Repository file set Android servers file not preserved")
    try expect(exportedFileSet.files[AndroidBackupFileName.directLinkUploadRule] != nil, "Repository file set Android directLinkUploadRule file not preserved")
    try expect(exportedFileSet.files[AndroidBackupFileName.coverRule] != nil, "Repository file set Android coverRule file not preserved")
    try expect(exportedFileSet.files[AndroidBackupFileName.configXML] != nil, "Repository file set Android config XML file not preserved")
    try expect(exportedFileSet.files[AndroidBackupFileName.videoConfigXML] != nil, "Repository file set Android video config XML file not preserved")
    try expect(exportedFileSet.files[AndroidBackupFileName.keyboardAssists] != nil, "Repository file set Android keyboardAssists file not preserved")
    try expect(exportedFileSet.files[AndroidBackupFileName.txtTocRule] != nil, "Repository file set Android txtTocRule file not preserved")
    try expect(exportedFileSet.files[AndroidBackupFileName.dictRule] != nil, "Repository file set Android dictRule file not preserved")
    let exportedBookmarks = try exportedFileSet.bookmarks()
    try expect(exportedBookmarks.first?.raw["unknownCompatibilityField"] == .string("preserve-bookmark"), "Repository exported bookmark raw field changed")
    let exportedProgress = try exportedFileSet.readProgressRecords()
    try expect(exportedProgress.first?.raw["unknownCompatibilityField"] == .string("preserve-read-record"), "Repository exported readRecord raw field changed")
    let exportedSearchHistories = try exportedFileSet.searchHistories()
    try expect(
        exportedSearchHistories.contains { $0.raw.objectValue?["unknownCompatibilityField"] == .string("preserve-search-history") },
        "Repository exported searchHistory raw field changed"
    )
    let exportedRuleSubscriptions = try exportedFileSet.ruleSubscriptions()
    try expect(
        exportedRuleSubscriptions.first?.raw["unknownCompatibilityField"] == .string("preserve-source-sub"),
        "Repository exported sourceSub raw field changed"
    )
    let exportedRssStars = try exportedFileSet.rssStars()
    try expect(
        exportedRssStars.first?.raw["unknownCompatibilityField"] == .string("preserve-rss-star"),
        "Repository exported rssStar raw field changed"
    )
    let exportedServerConfigs = try exportedFileSet.serverConfigs()
    try expect(
        exportedServerConfigs.first?.raw["unknownCompatibilityField"] == .string("preserve-server"),
        "Repository exported servers raw field changed"
    )
    let exportedDirectLinkUploadRules = try exportedFileSet.directLinkUploadRules()
    try expect(
        exportedDirectLinkUploadRules.first?.raw["unknownCompatibilityField"] == .string("preserve-direct-link"),
        "Repository exported directLinkUploadRule raw field changed"
    )
    let exportedCoverRules = try exportedFileSet.coverRules()
    try expect(
        exportedCoverRules.first?.raw["unknownCompatibilityField"] == .string("preserve-cover-rule"),
        "Repository exported coverRule raw field changed"
    )
    let exportedPreferenceFiles = exportedFileSet.androidPreferenceFiles()
    try expect(exportedPreferenceFiles.count == 2, "Repository exported preference file count mismatch")
    let exportedKeyboardAssists = try exportedFileSet.keyboardAssists()
    try expect(
        exportedKeyboardAssists.first?.raw["unknownCompatibilityField"] == .string("preserve-keyboard-assist"),
        "Repository exported keyboardAssists raw field changed"
    )
    let exportedTextTocRules = try exportedFileSet.textTocRules()
    try expect(exportedTextTocRules.first?.raw["unknownCompatibilityField"] == .string("preserve-txt-toc"), "Repository exported txtTocRule raw field changed")
    let exportedDictionaryRules = try exportedFileSet.dictionaryRules()
    try expect(exportedDictionaryRules.first?.raw["unknownCompatibilityField"] == .string("preserve-dict-rule"), "Repository exported dictRule raw field changed")
    try expect(exportedFileSetSources.count == 2, "Repository exported file set source count mismatch")
    let exportedZip = try exportedFileSet.zipData()
    let unzippedExport = try AndroidBackupFileSet(zipData: exportedZip)
    try expect(unzippedExport.files[AndroidBackupFileName.configXML] == repositoryConfigXMLData, "Repository exported zip changed config XML")
    try expect(unzippedExport.files[AndroidBackupFileName.videoConfigXML] == repositoryVideoConfigXMLData, "Repository exported zip changed video config XML")
    try expect(unzippedExport.files[AndroidBackupFileName.rssSources] != nil, "Repository exported zip changed Android rssSources file")
    try expect(unzippedExport.files[AndroidBackupFileName.themeConfig] != nil, "Repository exported zip changed Android themeConfig file")
    try expect(unzippedExport.files[AndroidBackupFileName.readConfig] != nil, "Repository exported zip changed Android readConfig file")
    try expect(unzippedExport.files[AndroidBackupFileName.bookGroup] != nil, "Repository exported zip changed Android bookGroup file")
    try expect(unzippedExport.files[AndroidBackupFileName.bookmark] != nil, "Repository exported zip changed Android bookmark file")
    try expect(unzippedExport.files[AndroidBackupFileName.readRecord] != nil, "Repository exported zip changed Android readRecord file")
    try expect(unzippedExport.files[AndroidBackupFileName.searchHistory] != nil, "Repository exported zip changed Android searchHistory file")
    try expect(unzippedExport.files[AndroidBackupFileName.sourceSub] != nil, "Repository exported zip changed Android sourceSub file")
    try expect(unzippedExport.files[AndroidBackupFileName.rssStar] != nil, "Repository exported zip changed Android rssStar file")
    try expect(unzippedExport.files[AndroidBackupFileName.servers] != nil, "Repository exported zip changed Android servers file")
    try expect(unzippedExport.files[AndroidBackupFileName.directLinkUploadRule] != nil, "Repository exported zip changed Android directLinkUploadRule file")
    try expect(unzippedExport.files[AndroidBackupFileName.coverRule] != nil, "Repository exported zip changed Android coverRule file")
    try expect(unzippedExport.files[AndroidBackupFileName.configXML] != nil, "Repository exported zip changed Android config XML file")
    try expect(unzippedExport.files[AndroidBackupFileName.videoConfigXML] != nil, "Repository exported zip changed Android video config XML file")
    try expect(unzippedExport.files[AndroidBackupFileName.keyboardAssists] != nil, "Repository exported zip changed Android keyboardAssists file")
    try expect(unzippedExport.files[AndroidBackupFileName.txtTocRule] != nil, "Repository exported zip changed Android txtTocRule file")
    try expect(unzippedExport.files[AndroidBackupFileName.dictRule] != nil, "Repository exported zip changed Android dictRule file")
}

func testWebDAVClientAndRepository() throws {
    let config = WebDAVConfig(raw: [
        "id": .string("synthetic-webdav"),
        "name": .string("Synthetic WebDAV"),
        "url": .string("https://webdav.example.invalid/root"),
        "username": .string("synthetic-user"),
        "password": .string(""),
        "headers": .object(["X-Test": .string("webdav")]),
        "unknownCompatibilityField": .string("preserve-me")
    ])
    let propfindBody = Data("""
    <d:multistatus xmlns:d="DAV:">
      <d:response>
        <d:href>/root/backup.zip</d:href>
        <d:propstat><d:prop><d:getcontentlength>16</d:getcontentlength></d:prop></d:propstat>
      </d:response>
    </d:multistatus>
    """.utf8)
    let mock = WebDAVMockTransport(responses: [
        "PROPFIND": WebDAVResponse(statusCode: 207, body: propfindBody),
        "PUT": WebDAVResponse(statusCode: 201),
        "GET": WebDAVResponse(statusCode: 200, body: Data("backup-data".utf8)),
        "DELETE": WebDAVResponse(statusCode: 204)
    ])
    let client = WebDAVClient(config: config, transport: mock.send)

    let resources = try client.propfind(path: "backup")
    try client.upload(data: Data("backup-data".utf8), path: "backup/latest.zip")
    let downloaded = try client.download(path: "backup/latest.zip")
    try client.delete(path: "backup/latest.zip")

    try expect(resources.first?.href == "/root/backup.zip", "WebDAV PROPFIND href parse mismatch")
    try expect(resources.first?.contentLength == 16, "WebDAV PROPFIND length parse mismatch")
    try expect(downloaded == Data("backup-data".utf8), "WebDAV download body mismatch")
    try expect(mock.requests.map(\.method) == ["PROPFIND", "PUT", "GET", "DELETE"], "WebDAV request order mismatch")
    try expect(mock.requests.first?.headers["Depth"] == "1", "WebDAV PROPFIND depth header mismatch")
    try expect(mock.requests.first?.headers["X-Test"] == "webdav", "WebDAV custom header mismatch")
    try expect(mock.requests.first?.headers["Authorization"]?.hasPrefix("Basic ") == true, "WebDAV auth header mismatch")

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let id = try repository.saveWebDAVConfig(config)
    let stored = try repository.webDAVConfig(id: id)
    try expect(stored?.raw == config.raw, "WebDAV config raw JSON changed")

    let repositoryCredentialStore = WebDAVInMemoryCredentialStore()
    let secureConfig = WebDAVConfig(raw: [
        "id": .string("synthetic-webdav-secure"),
        "name": .string("Synthetic Secure WebDAV"),
        "url": .string("https://webdav.example.invalid/root"),
        "username": .string("secure-user"),
        "password": .string("secure-password"),
        "unknownCompatibilityField": .string("preserve-secure")
    ])
    let secureID = try repository.saveWebDAVConfig(secureConfig, credentialStore: repositoryCredentialStore)
    let secureStored = try repository.webDAVConfig(id: secureID)
    let secureCredential = try repositoryCredentialStore.credential(for: secureID)
    try expect(secureStored?.password == nil, "Repository secure WebDAV config should remove password")
    try expect(
        secureStored?.raw["unknownCompatibilityField"] == secureConfig.raw["unknownCompatibilityField"],
        "Repository secure WebDAV config should preserve unknown fields"
    )
    try expect(secureCredential?.username == "secure-user", "Repository secure WebDAV username mismatch")
    try expect(secureCredential?.password == "secure-password", "Repository secure WebDAV password mismatch")
    try repository.deleteWebDAVConfig(id: secureID, credentialStore: repositoryCredentialStore)
    let deletedSecureConfig = try repository.webDAVConfig(id: secureID)
    try expect(deletedSecureConfig == nil, "Repository secure WebDAV delete mismatch")
    let repositoryDeletedCredential = try repositoryCredentialStore.credential(for: secureID)
    try expect(repositoryDeletedCredential == nil, "Repository secure WebDAV credential delete mismatch")

    let importedBackup = AndroidBackupEnvelope(raw: [
        "webDAVConfigs": .array([
            .object([
                "id": .string("synthetic-webdav-import"),
                "name": .string("Synthetic Import WebDAV"),
                "url": .string("https://webdav.example.invalid/import"),
                "username": .string("import-user"),
                "password": .string("import-password"),
                "unknownCompatibilityField": .string("preserve-import")
            ])
        ]),
        "serverConfigs": .array([
            .object([
                "id": .string("synthetic-server-import"),
                "name": .string("Synthetic Import Server"),
                "type": .string("WEBDAV"),
                "config": .string(#"{"url":"https://webdav.example.invalid/server-import","username":"server-user","password":"server-password"}"#),
                "unknownCompatibilityField": .string("preserve-server-import")
            ])
        ])
    ])
    _ = try repository.importBackup(importedBackup, id: "webdav-import")
    let importedStored = try repository.webDAVConfig(id: "synthetic-webdav-import")
    let importedBackupCopy = try repository.androidBackup(id: "webdav-import")
    let importedServers = try repository.serverConfigs(type: "WEBDAV")
    let importedServerConfig = try expectValue(
        importedServers.first { $0.id == "synthetic-server-import" },
        "Imported server config missing"
    )
    let importedServerConfigObject = try expectValue(
        importedServerConfig.config?.data(using: .utf8).flatMap { try? RoundTrip.decodeObject($0) },
        "Imported server config JSON missing"
    )
    try expect(importedStored?.password == nil, "Imported WebDAV config should remove password")
    try expect(
        importedStored?.raw["unknownCompatibilityField"] == .string("preserve-import"),
        "Imported WebDAV config should preserve unknown fields"
    )
    try expect(
        importedBackupCopy?.webDAVConfigs.first?.password == nil,
        "Stored imported backup should remove WebDAV password"
    )
    try expect(importedServerConfigObject["password"] == nil, "Imported server config should remove password")
    try expect(
        importedServerConfig.raw["unknownCompatibilityField"] == .string("preserve-server-import"),
        "Imported server config should preserve unknown fields"
    )

    let importedFileSet = AndroidBackupFileSet(files: [
        AndroidBackupFileName.webDAV: try RoundTrip.encodeArray([
            .object([
                "id": .string("synthetic-webdav-file-import"),
                "name": .string("Synthetic File Import WebDAV"),
                "url": .string("https://webdav.example.invalid/file-import"),
                "username": .string("file-import-user"),
                "passwd": .string("file-import-password"),
                "unknownCompatibilityField": .string("preserve-file-import")
            ])
        ]),
        AndroidBackupFileName.servers: try RoundTrip.encodeArray([
            .object([
                "id": .string("synthetic-server-file-import"),
                "name": .string("Synthetic File Import Server"),
                "type": .string("WEBDAV"),
                "config": .string(#"{"url":"https://webdav.example.invalid/server-file-import","username":"server-file-user","passwd":"server-file-password"}"#),
                "unknownCompatibilityField": .string("preserve-server-file-import")
            ])
        ])
    ])
    _ = try repository.importBackupFileSet(importedFileSet, id: "webdav-file-import")
    let fileImportedStored = try repository.webDAVConfig(id: "synthetic-webdav-file-import")
    let fileImportedServers = try repository.serverConfigs(type: "WEBDAV")
    let fileImportedServerConfig = try expectValue(
        fileImportedServers.first { $0.id == "synthetic-server-file-import" },
        "Imported file server config missing"
    )
    let fileImportedServerConfigObject = try expectValue(
        fileImportedServerConfig.config?.data(using: .utf8).flatMap { try? RoundTrip.decodeObject($0) },
        "Imported file server config JSON missing"
    )
    let storedFileSet = try expectValue(
        repository.androidBackupFileSet(id: "webdav-file-import"),
        "Stored imported WebDAV file set missing"
    )
    let storedFileSetConfigs = try storedFileSet.webDAVConfigs()
    let storedFileSetServerConfigs = try storedFileSet.serverConfigs()
    let storedFileSetServerConfigObject = try expectValue(
        storedFileSetServerConfigs.first?.config?.data(using: .utf8).flatMap { try? RoundTrip.decodeObject($0) },
        "Stored imported server file config JSON missing"
    )
    try expect(fileImportedStored?.password == nil, "Imported WebDAV file config should remove password")
    try expect(
        fileImportedStored?.raw["unknownCompatibilityField"] == .string("preserve-file-import"),
        "Imported WebDAV file config should preserve unknown fields"
    )
    try expect(
        storedFileSetConfigs.first?.password == nil,
        "Stored imported WebDAV file set should remove password"
    )
    try expect(fileImportedServerConfigObject["passwd"] == nil, "Imported server file config should remove passwd")
    try expect(
        fileImportedServerConfig.raw["unknownCompatibilityField"] == .string("preserve-server-file-import"),
        "Imported server file config should preserve unknown fields"
    )
    try expect(
        storedFileSetServerConfigObject["passwd"] == nil,
        "Stored imported server file set should remove passwd"
    )

    let credentialStore = WebDAVInMemoryCredentialStore()
    try credentialStore.save(WebDAVCredential(username: "synthetic-user", password: "secret"), for: config.id)
    let sanitizedConfig = config.sanitizedForSecureStorage()
    let storedCredential = try credentialStore.credential(for: config.id)
    let credentialMock = WebDAVMockTransport(responses: [
        "GET": WebDAVResponse(statusCode: 200, body: Data("secure-backup".utf8))
    ])
    let credentialClient = WebDAVClient(
        config: sanitizedConfig,
        credential: storedCredential,
        transport: credentialMock.send
    )

    let secureDownload = try credentialClient.download(path: "backup/secure.zip")
    try expect(secureDownload == Data("secure-backup".utf8), "Credential WebDAV download mismatch")
    try expect(sanitizedConfig.password == nil, "WebDAV sanitized config should remove password")
    try expect(
        sanitizedConfig.raw["unknownCompatibilityField"] == config.raw["unknownCompatibilityField"],
        "WebDAV sanitized config should preserve unknown fields"
    )
    try expect(
        credentialMock.requests.first?.headers["Authorization"]?.hasPrefix("Basic ") == true,
        "Stored WebDAV credential did not build Authorization header"
    )
    try credentialStore.deleteCredential(for: config.id)
    let deletedCredential = try credentialStore.credential(for: config.id)
    try expect(deletedCredential == nil, "WebDAV credential delete failed")

    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [SmokeURLProtocol.self]
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }

    var capturedMethod: String?
    var capturedAuthorization: String?
    let urlSessionTransport = WebDAVURLSessionTransport(session: session, timeout: 5)
    let urlSessionClient = WebDAVClient(
        config: sanitizedConfig,
        credential: WebDAVCredential(username: "synthetic-user", password: "secret"),
        transport: urlSessionTransport.send
    )
    let urlSessionResources = try SmokeURLProtocol.withHandler({ request in
        capturedMethod = request.httpMethod
        capturedAuthorization = request.value(forHTTPHeaderField: "Authorization")
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://webdav.example.invalid")!,
            statusCode: 207,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/xml"]
        )!
        return (response, propfindBody)
    }) {
        try urlSessionClient.propfind(path: "backup")
    }

    try expect(capturedMethod == "PROPFIND", "URLSession WebDAV method mismatch")
    try expect(capturedAuthorization?.hasPrefix("Basic ") == true, "URLSession WebDAV auth header mismatch")
    try expect(urlSessionResources.first?.href == "/root/backup.zip", "URLSession WebDAV PROPFIND parse mismatch")
}

func testWebDAVBackupSyncPlanner() throws {
    let planner = WebDAVBackupSyncPlanner()
    let local = WebDAVBackupVersion(
        path: "backup/latest.zip",
        byteCount: 10,
        modifiedAt: "2026-07-03T10:00:00Z"
    )
    let remote = WebDAVBackupVersion(
        path: "backup/latest.zip",
        byteCount: 20,
        modifiedAt: "Fri, 03 Jul 2026 09:00:00 GMT"
    )

    let upload = planner.plan(local: local, remote: nil)
    try expect(upload.action == .upload, "WebDAV planner local-only action mismatch")
    try expect(upload.uploadPath == "backup/latest.zip", "WebDAV planner local-only path mismatch")

    let download = planner.plan(local: nil, remote: remote)
    try expect(download.action == .download, "WebDAV planner remote-only action mismatch")
    try expect(download.downloadPath == "backup/latest.zip", "WebDAV planner remote-only path mismatch")

    let matching = planner.plan(
        local: WebDAVBackupVersion(path: "backup/latest.zip", byteCount: 10, modifiedAt: "2026-07-03T10:00:00Z"),
        remote: WebDAVBackupVersion(path: "backup/latest.zip", byteCount: 10, modifiedAt: "2026-07-03T10:00:00Z")
    )
    try expect(matching.action == .skip, "WebDAV planner matching backup should skip")

    let anchor = WebDAVSyncAnchor(
        local: WebDAVBackupVersion(path: "backup/latest.zip", byteCount: 1, modifiedAt: "2026-07-03T08:00:00Z"),
        remote: WebDAVBackupVersion(path: "backup/latest.zip", byteCount: 1, modifiedAt: "Fri, 03 Jul 2026 08:00:00 GMT")
    )
    let conflict = planner.plan(local: local, remote: remote, anchor: anchor)
    try expect(conflict.action == .conflict, "WebDAV planner changed-both should conflict")

    let preferLocal = planner.plan(local: local, remote: remote, anchor: anchor, conflictPolicy: .preferLocal)
    try expect(preferLocal.action == .upload, "WebDAV planner prefer-local action mismatch")
    try expect(preferLocal.uploadPath == remote.path, "WebDAV planner prefer-local path mismatch")

    let keepBoth = planner.plan(
        local: local,
        remote: remote,
        anchor: anchor,
        conflictPolicy: .keepBoth,
        keepBothSuffix: "ios"
    )
    try expect(keepBoth.action == .upload, "WebDAV planner keep-both action mismatch")
    try expect(keepBoth.uploadPath == "backup/latest-ios.zip", "WebDAV planner keep-both path mismatch")

    let newerLocal = planner.plan(local: local, remote: remote)
    try expect(newerLocal.action == .upload, "WebDAV planner newer local should upload")

    let newerRemote = planner.plan(
        local: WebDAVBackupVersion(path: "backup/latest.zip", byteCount: 10, modifiedAt: "2026-07-03T07:00:00Z"),
        remoteResource: WebDAVResource(
            href: "backup/latest.zip",
            contentLength: 20,
            lastModified: "Fri, 03 Jul 2026 09:00:00 GMT"
        )
    )
    try expect(newerRemote.action == .download, "WebDAV planner newer remote should download")
}

func testWebDAVBackupSyncService() throws {
    let config = WebDAVConfig(raw: [
        "id": .string("sync-service"),
        "url": .string("https://webdav.example.invalid/root")
    ])
    let mock = WebDAVMockTransport(responses: [
        "PUT": WebDAVResponse(statusCode: 201),
        "GET": WebDAVResponse(statusCode: 200, body: Data("remote-backup".utf8))
    ])
    let client = WebDAVClient(config: config, transport: mock.send)
    let service = WebDAVBackupSyncService(client: client)
    let local = WebDAVBackupVersion(path: "backup/latest.zip", byteCount: 12, modifiedAt: "2026-07-03T10:00:00Z")
    let remote = WebDAVBackupVersion(path: "backup/latest.zip", byteCount: 24, modifiedAt: "Fri, 03 Jul 2026 09:00:00 GMT")

    let upload = try service.sync(localData: Data("local-backup".utf8), local: local, remote: nil)
    try expect(upload.plan.action == .upload, "WebDAV sync service upload plan mismatch")
    try expect(upload.uploadedPath == "backup/latest.zip", "WebDAV sync service upload path mismatch")

    let download = try service.sync(localData: nil, local: nil, remote: remote)
    try expect(download.plan.action == .download, "WebDAV sync service download plan mismatch")
    try expect(download.downloadedPath == "backup/latest.zip", "WebDAV sync service download path mismatch")
    try expect(download.downloadedData == Data("remote-backup".utf8), "WebDAV sync service download data mismatch")

    let matching = try service.sync(
        localData: Data("local-backup".utf8),
        local: WebDAVBackupVersion(path: "backup/latest.zip", byteCount: 12, modifiedAt: "2026-07-03T10:00:00Z"),
        remote: WebDAVBackupVersion(path: "backup/latest.zip", byteCount: 12, modifiedAt: "2026-07-03T10:00:00Z")
    )
    try expect(matching.plan.action == .skip, "WebDAV sync service skip plan mismatch")

    let anchor = WebDAVSyncAnchor(
        local: WebDAVBackupVersion(path: "backup/latest.zip", byteCount: 1, modifiedAt: "2026-07-03T08:00:00Z"),
        remote: WebDAVBackupVersion(path: "backup/latest.zip", byteCount: 1, modifiedAt: "Fri, 03 Jul 2026 08:00:00 GMT")
    )
    let conflict = try service.sync(
        localData: Data("local-backup".utf8),
        local: local,
        remote: remote,
        anchor: anchor
    )
    try expect(conflict.plan.action == .conflict, "WebDAV sync service conflict plan mismatch")

    let keepBoth = try service.sync(
        localData: Data("local-backup".utf8),
        local: local,
        remote: remote,
        anchor: anchor,
        conflictPolicy: .keepBoth,
        keepBothSuffix: "ios"
    )
    try expect(keepBoth.plan.action == .upload, "WebDAV sync service keep-both plan mismatch")
    try expect(keepBoth.uploadedPath == "backup/latest-ios.zip", "WebDAV sync service keep-both path mismatch")

    do {
        _ = try service.sync(localData: nil, local: local, remote: nil)
        throw SmokeTestError.failed("WebDAV sync service should require local data for upload")
    } catch let error as WebDAVBackupSyncError {
        try expect(error == .missingLocalData, "WebDAV sync service missing local data mismatch")
    }

    try expect(
        mock.requests.map(\.method) == ["PUT", "GET", "PUT"],
        "WebDAV sync service request methods mismatch"
    )
    try expect(
        mock.requests.last?.url.hasSuffix("/backup/latest-ios.zip") == true,
        "WebDAV sync service keep-both request path mismatch"
    )
}

func testWebDAVErrorClassifierAndRetryPolicy() throws {
    let classifier = WebDAVErrorClassifier()
    try expect(classifier.error(statusCode: 401) == .authenticationRequired(401), "WebDAV 401 classify mismatch")
    try expect(classifier.error(statusCode: 403) == .permissionDenied(403), "WebDAV 403 classify mismatch")
    try expect(classifier.error(statusCode: 404) == .resourceMissing(404), "WebDAV 404 classify mismatch")
    try expect(classifier.error(statusCode: 409) == .conflictStatus(409), "WebDAV 409 classify mismatch")
    try expect(classifier.error(statusCode: 429) == .rateLimited(429), "WebDAV 429 classify mismatch")
    try expect(classifier.error(statusCode: 503) == .serverFailure(503), "WebDAV 503 classify mismatch")
    try expect(classifier.isRetryable(error: .rateLimited(429)), "WebDAV 429 should be retryable")
    try expect(!classifier.isRetryable(error: .authenticationRequired(401)), "WebDAV 401 should not be retryable")

    let request = WebDAVRequest(method: "GET", url: "https://webdav.example.invalid/backup.zip")
    let retryingStatusAttempts = SmokeCounter()
    let retryingStatus = WebDAVRetryingTransport(
        base: { _ in
            let attempt = retryingStatusAttempts.increment()
            if attempt == 1 {
                return WebDAVResponse(statusCode: 503)
            }
            return WebDAVResponse(statusCode: 200, body: Data("ok".utf8))
        },
        policy: WebDAVRetryPolicy(maxAttempts: 3, retryDelay: 0)
    )
    let statusResponse = try retryingStatus.send(request)
    try expect(statusResponse.statusCode == 200, "WebDAV retry status response mismatch")
    try expect(retryingStatusAttempts.value == 2, "WebDAV retry status attempt count mismatch")

    let retryingNetworkAttempts = SmokeCounter()
    let retryingNetwork = WebDAVRetryingTransport(
        base: { _ in
            let attempt = retryingNetworkAttempts.increment()
            if attempt == 1 {
                throw WebDAVError.network("temporary network")
            }
            return WebDAVResponse(statusCode: 200, body: Data("network-ok".utf8))
        },
        policy: WebDAVRetryPolicy(maxAttempts: 2, retryDelay: 0)
    )
    let networkResponse = try retryingNetwork.send(request)
    try expect(networkResponse.body == Data("network-ok".utf8), "WebDAV retry network body mismatch")
    try expect(retryingNetworkAttempts.value == 2, "WebDAV retry network attempt count mismatch")

    let authAttempts = SmokeCounter()
    let noRetryAuth = WebDAVRetryingTransport(
        base: { _ in
            authAttempts.increment()
            return WebDAVResponse(statusCode: 401)
        },
        policy: WebDAVRetryPolicy(maxAttempts: 3, retryDelay: 0)
    )
    let authResponse = try noRetryAuth.send(request)
    try expect(authResponse.statusCode == 401, "WebDAV auth response mismatch")
    try expect(authAttempts.value == 1, "WebDAV auth should not retry")

    let tlsAttempts = SmokeCounter()
    let noRetryTLS = WebDAVRetryingTransport(
        base: { _ in
            tlsAttempts.increment()
            throw WebDAVError.tls("certificate")
        },
        policy: WebDAVRetryPolicy(maxAttempts: 3, retryDelay: 0)
    )
    do {
        _ = try noRetryTLS.send(request)
        throw SmokeTestError.failed("WebDAV TLS retry should fail")
    } catch let error as WebDAVError {
        try expect(error == .tls("certificate"), "WebDAV TLS error mismatch")
    }
    try expect(tlsAttempts.value == 1, "WebDAV TLS should not retry")
}

func testWebDAVSyncConflictViewModel() throws {
    try MainActor.assumeIsolated {
        let local = WebDAVBackupVersion(
            path: "backup/latest.zip",
            byteCount: 10,
            modifiedAt: "2026-07-03T10:00:00Z"
        )
        let remote = WebDAVBackupVersion(
            path: "backup/latest.zip",
            byteCount: 20,
            modifiedAt: "Fri, 03 Jul 2026 09:00:00 GMT"
        )
        let anchor = WebDAVSyncAnchor(
            local: WebDAVBackupVersion(path: "backup/latest.zip", byteCount: 1, modifiedAt: "2026-07-03T08:00:00Z"),
            remote: WebDAVBackupVersion(path: "backup/latest.zip", byteCount: 1, modifiedAt: "Fri, 03 Jul 2026 08:00:00 GMT")
        )
        let viewModel = WebDAVSyncConflictViewModel(local: local, remote: remote, anchor: anchor)

        try expect(viewModel.plan.action == .conflict, "WebDAV conflict ViewModel initial action mismatch")
        try expect(viewModel.hasConflict, "WebDAV conflict ViewModel should expose conflict")
        try expect(viewModel.primaryActionTitle == "解决", "WebDAV conflict ViewModel action title mismatch")
        try expect(viewModel.choices.count == 4, "WebDAV conflict ViewModel choices mismatch")
        try expect(viewModel.localSummary.contains("backup/latest.zip"), "WebDAV conflict ViewModel local summary mismatch")

        viewModel.selectedPolicy = .preferRemote
        try expect(viewModel.plan.action == .download, "WebDAV conflict ViewModel prefer-remote action mismatch")
        try expect(viewModel.plan.downloadPath == remote.path, "WebDAV conflict ViewModel prefer-remote path mismatch")

        viewModel.selectedPolicy = .keepBoth
        try expect(viewModel.plan.action == .upload, "WebDAV conflict ViewModel keep-both action mismatch")
        try expect(viewModel.plan.uploadPath == "backup/latest-ios.zip", "WebDAV conflict ViewModel keep-both path mismatch")
    }
}

func settingsAdvancedGoldenSummary(input: JSONValue) throws -> JSONValue {
    let object = input.objectValue ?? [:]
    let settingsID = object["settingsID"]?.stringValue ?? "default"
    let searchQueries = object["searchQueries"]?.arrayValue?.compactMap(\.stringValue) ?? []
    let supportContact = object["supportContact"]?.stringValue

    let settings = AppSettingsEnvelope.defaultEnvelope(id: settingsID)
    let roundTripped = try AppSettingsEnvelope(data: settings.exportedData())
    let catalog = roundTripped.catalog

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let storedID = try repository.saveAppSettings(settings)
    let stored = try repository.appSettings(id: storedID)
    let repositorySearch = try searchQueries.reduce(into: [String: JSONValue]()) { result, query in
        result[query] = .array(try repository.searchSettings(query, id: storedID).map(settingsItemGoldenSummary))
    }
    let exportedFileSet = try repository.exportBackupFileSet(id: "settings-advanced")
    let report = exportedFileSet.migrationReport()

    let restorePath = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: restorePath) }
    let restoredRepository = try CompatibilityRepository(queue: CompatibilityDatabase(path: restorePath).openQueue())
    let restoredReport = try restoredRepository.importBackupFileSet(exportedFileSet, id: "settings-advanced")
    let restored = try restoredRepository.appSettings(id: storedID)

    let compliance = ReadComplianceCatalog(
        resources: ReadComplianceCatalog.defaultResources(supportContact: supportContact)
    )

    return .object([
        "catalog": .object([
            "groupCount": .number(Double(AppSettingsGroup.allCases.count)),
            "itemCount": .number(Double(catalog.items.count)),
            "groups": .array(AppSettingsGroup.allCases.map { group in
                .object([
                    "id": .string(group.rawValue),
                    "itemIDs": .array(catalog.items(in: group).map { .string($0.id) })
                ])
            }),
            "migrationNotes": .array(catalog.migrationNotes.map { .string($0) })
        ]),
        "search": .object([
            "catalog": .object(searchQueries.reduce(into: [String: JSONValue]()) { result, query in
                result[query] = .array(catalog.search(query).map(settingsItemGoldenSummary))
            }),
            "repository": .object(repositorySearch)
        ]),
        "roundTrip": .object([
            "storedID": .string(storedID),
            "rawPreserved": .bool(roundTripped.raw == settings.raw && stored?.raw == settings.raw),
            "unknownCompatibilityField": stored?.raw["unknownCompatibilityField"] ?? .null,
            "settingsListCount": .number(Double(try repository.appSettingsList().count))
        ]),
        "backup": .object([
            "hasSettingsFile": .bool(exportedFileSet.fileNames.contains(AndroidBackupFileName.appSettings)),
            "migrationReportSettingsCount": .number(Double(report.importedSettingsCount)),
            "restoredReportSettingsCount": .number(Double(restoredReport.importedSettingsCount)),
            "restoredRawPreserved": .bool(restored?.raw == settings.raw)
        ]),
        "compliance": .object([
            "resourceKinds": .array(compliance.resources.map { .string($0.kind.rawValue) }),
            "resources": .array(compliance.resources.map(complianceResourceGoldenSummary)),
            "copyrightContact": compliance.resource(.copyrightComplaint)?.contact.map(JSONValue.string) ?? .null,
            "supportContact": compliance.resource(.supportContact)?.contact.map(JSONValue.string) ?? .null
        ])
    ])
}

func settingsItemGoldenSummary(_ item: AppSettingsItem) -> JSONValue {
    .object([
        "id": .string(item.id),
        "group": .string(item.group.rawValue),
        "androidKey": item.androidKey.map(JSONValue.string) ?? .null,
        "iosKey": .string(item.iosKey),
        "title": .string(item.title),
        "parityStatus": .string(item.parityStatus.rawValue),
        "migrationNote": item.migrationNote.map(JSONValue.string) ?? .null
    ])
}

func complianceResourceGoldenSummary(_ resource: ReadComplianceResource) -> JSONValue {
    .object([
        "kind": .string(resource.kind.rawValue),
        "title": .string(resource.title),
        "hasContact": .bool(resource.contact != nil)
    ])
}

func testSettingsAdvancedGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("settings-advanced.seed", subdirectory: "Fixtures/golden"))
    guard let input = fixture["input"], let expected = fixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid settings advanced golden fixture")
    }

    let actual = try settingsAdvancedGoldenSummary(input: input)
    let report = CompatibilityGoldenSuite().diff(expected: expected, actual: actual, kind: .field)
    try expect(
        report.isEmpty,
        "Settings advanced golden fixture should not report diff: \(report.entries)"
    )
}

func testAppSettingsCatalogRepositoryAndBackup() throws {
    let settings = AppSettingsEnvelope.defaultEnvelope()
    let roundTripped = try AppSettingsEnvelope(data: settings.exportedData())
    let catalog = roundTripped.catalog

    try expect(roundTripped.raw == settings.raw, "App settings raw JSON changed")
    try expect(roundTripped.groups.count == AppSettingsGroup.allCases.count, "App settings group count mismatch")
    try expect(catalog.items(in: .reading).contains { $0.id == "reading.pageMode" }, "Reading setting missing")
    try expect(catalog.items(in: .bookshelf).contains { $0.id == "sourceSwitch.loadToc" }, "Source switch setting missing")
    try expect(catalog.search("webdav").contains { $0.group == .backup }, "Settings search mismatch")
    try expect(catalog.search("changeSourceLoadWordCount").contains { $0.id == "sourceSwitch.loadWordCount" }, "Source switch Android setting search mismatch")
    try expect(catalog.search("autoChangeSource").contains { $0.id == "sourceSwitch.autoChangeSource" }, "Auto source switch Android setting search mismatch")
    try expect(catalog.search("batchChangeSourceDelay").contains { $0.id == "sourceSwitch.batchDelay" }, "Batch source switch delay Android setting search mismatch")
    try expect(catalog.search("searchGroup").contains { $0.id == "sourceSwitch.searchGroup" }, "Source switch search group Android setting mismatch")
    try expect(catalog.search("showAddToShelfAlert").contains { $0.id == "bookshelf.showAddToShelfAlert" }, "Add-to-shelf alert Android setting mismatch")
    try expect(catalog.search("screenOrientation").contains { $0.id == "reading.screenOrientation" }, "Reader screen orientation setting mismatch")
    try expect(catalog.search("keep_light").contains { $0.id == "reading.keepLight" }, "Reader keep-light setting mismatch")
    try expect(catalog.search("hideStatusBar").contains { $0.id == "reading.hideStatusBar" }, "Reader hide status bar setting mismatch")
    try expect(catalog.search("hideNavigationBar").contains { $0.id == "reading.hideNavigationBar" }, "Reader hide navigation bar setting mismatch")
    try expect(catalog.search("textAccentColor").contains { $0.id == "reading.textAccentColor" }, "Reader accent color setting mismatch")
    try expect(catalog.search("underlineMode").contains { $0.id == "reading.underlineMode" }, "Reader underline mode setting mismatch")
    try expect(catalog.search("readBodyToLh").contains { $0.id == "reading.readBodyToLh" }, "Reader read body to cutout setting mismatch")
    try expect(catalog.search("paddingDisplayCutouts").contains { $0.id == "reading.paddingDisplayCutouts" }, "Reader display cutout setting mismatch")
    try expect(catalog.search("readBarStyleFollowPage").contains { $0.id == "reading.readBarStyleFollowPage" }, "Reader bar style setting mismatch")
    try expect(catalog.search("showReadTitleAddition").contains { $0.id == "reading.showReadTitleAddition" }, "Reader title addition setting mismatch")
    try expect(catalog.search("readUrlInBrowser").contains { $0.id == "reading.readUrlInBrowser" }, "Reader chapter URL browser setting mismatch")
    try expect(catalog.search("titleSize").contains { $0.id == "reading.titleSize" }, "Reader title size setting mismatch")
    try expect(catalog.search("titleTopSpacing").contains { $0.id == "reading.titleTopSpacing" }, "Reader title top spacing setting mismatch")
    try expect(catalog.search("titleBottomSpacing").contains { $0.id == "reading.titleBottomSpacing" }, "Reader title bottom spacing setting mismatch")
    try expect(catalog.search("paddingTop").contains { $0.id == "reading.paddingTop" }, "Reader top padding setting mismatch")
    try expect(catalog.search("paddingBottom").contains { $0.id == "reading.paddingBottom" }, "Reader bottom padding setting mismatch")
    try expect(catalog.search("paddingLeft").contains { $0.id == "reading.paddingLeft" }, "Reader left padding setting mismatch")
    try expect(catalog.search("paddingRight").contains { $0.id == "reading.paddingRight" }, "Reader right padding setting mismatch")
    try expect(catalog.search("headerPaddingTop").contains { $0.id == "reading.headerPaddingTop" }, "Reader header top padding setting mismatch")
    try expect(catalog.search("headerPaddingBottom").contains { $0.id == "reading.headerPaddingBottom" }, "Reader header bottom padding setting mismatch")
    try expect(catalog.search("headerPaddingLeft").contains { $0.id == "reading.headerPaddingLeft" }, "Reader header left padding setting mismatch")
    try expect(catalog.search("headerPaddingRight").contains { $0.id == "reading.headerPaddingRight" }, "Reader header right padding setting mismatch")
    try expect(catalog.search("footerPaddingTop").contains { $0.id == "reading.footerPaddingTop" }, "Reader footer top padding setting mismatch")
    try expect(catalog.search("footerPaddingBottom").contains { $0.id == "reading.footerPaddingBottom" }, "Reader footer bottom padding setting mismatch")
    try expect(catalog.search("footerPaddingLeft").contains { $0.id == "reading.footerPaddingLeft" }, "Reader footer left padding setting mismatch")
    try expect(catalog.search("footerPaddingRight").contains { $0.id == "reading.footerPaddingRight" }, "Reader footer right padding setting mismatch")
    try expect(catalog.search("showHeaderLine").contains { $0.id == "reading.showHeaderLine" }, "Reader header line setting mismatch")
    try expect(catalog.search("showFooterLine").contains { $0.id == "reading.showFooterLine" }, "Reader footer line setting mismatch")
    try expect(catalog.search("tipColor").contains { $0.id == "reading.tipColor" }, "Reader tip color setting mismatch")
    try expect(catalog.search("tipDividerColor").contains { $0.id == "reading.tipDividerColor" }, "Reader tip divider color setting mismatch")
    try expect(catalog.search("progressBarBehavior").contains { $0.id == "reading.progressBarBehavior" }, "Reader progress bar behavior setting mismatch")
    try expect(catalog.search("useZhLayout").contains { $0.id == "reading.useZhLayout" }, "Reader Chinese layout setting mismatch")
    try expect(catalog.search("chineseConverterType").contains { $0.id == "reading.chineseConverterType" }, "Reader Chinese conversion setting mismatch")
    try expect(catalog.search("textFullJustify").contains { $0.id == "reading.textFullJustify" }, "Reader full justify setting mismatch")
    try expect(catalog.search("textBottomJustify").contains { $0.id == "reading.textBottomJustify" }, "Reader bottom justify setting mismatch")
    try expect(catalog.search("adaptSpecialStyle").contains { $0.id == "reading.adaptSpecialStyle" }, "Reader special style setting mismatch")
    try expect(catalog.search("pageTouchSlop").contains { $0.id == "reading.pageTouchSlop" }, "Reader touch slop setting mismatch")
    try expect(catalog.search("pageTouchClick").contains { $0.id == "reading.pageTouchClick" }, "Reader touch click setting mismatch")
    try expect(catalog.search("clickRegionalConfig").contains { $0.id == "reading.clickRegionalConfig" }, "Reader click region setting mismatch")
    try expect(catalog.search("showBrightnessView").contains { $0.id == "reading.showBrightnessView" }, "Reader brightness view setting mismatch")
    try expect(catalog.search("clickImgWay").contains { $0.id == "reading.clickImgWay" }, "Reader image click setting mismatch")
    try expect(catalog.search("optimizeRender").contains { $0.id == "reading.optimizeRender" }, "Reader optimize render setting mismatch")
    try expect(catalog.search("noAnimScrollPage").contains { $0.id == "reading.noAnimScrollPage" }, "Reader no-anim scroll setting mismatch")
    try expect(catalog.search("mouseWheelPage").contains { $0.id == "reading.mouseWheelPage" }, "Reader mouse wheel setting mismatch")
    try expect(catalog.search("volumeKeyPage").contains { $0.id == "reading.volumeKeyPage" }, "Reader volume key setting mismatch")
    try expect(catalog.search("volumeKeyPageOnPlay").contains { $0.id == "reading.volumeKeyPageOnPlay" }, "Reader volume key play setting mismatch")
    try expect(catalog.search("keyPageOnLongPress").contains { $0.id == "reading.keyPageOnLongPress" }, "Reader key long-press setting mismatch")
    try expect(catalog.search("selectText").contains { $0.id == "reading.selectText" }, "Reader text selection setting mismatch")
    try expect(catalog.search("disableReturnKey").contains { $0.id == "reading.disableReturnKey" }, "Reader disable return setting mismatch")
    try expect(catalog.search("expandTextMenu").contains { $0.id == "reading.expandTextMenu" }, "Reader expand text menu setting mismatch")
    try expect(catalog.search("contentReadAloudMod").contains { $0.id == "reading.contentSelectSpeakMod" }, "Reader content selection read-aloud mode setting mismatch")
    try expect(catalog.search("streamReadAloudAudio").contains { $0.id == "tts.streamReadAloudAudio" }, "TTS stream read-aloud audio setting mismatch")
    try expect(catalog.search("customPageKey").contains { $0.id == "reading.customPageKey" }, "Reader custom page key setting mismatch")
    try expect(catalog.search("doubleHorizontalPage").contains { $0.id == "reading.doubleHorizontalPage" }, "Reader double page setting mismatch")
    try expect(catalog.search("syncBookProgress").contains { $0.id == "backup.syncBookProgress" }, "Reader progress sync setting mismatch")
    try expect(
        catalog.search("syncBookProgressPlus").contains { $0.id == "backup.syncBookProgressPlus" },
        "Reader enhanced progress sync setting mismatch"
    )
    try expect(catalog.migrationNotes.contains { $0.contains("floatWindow") }, "Settings migration note missing")
    try expect(!catalog.migrationNotes.contains { $0.contains("optimizeRender") }, "Settings optimize render should be mapped on iOS")

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let id = try repository.saveAppSettings(settings)
    let stored = try repository.appSettings(id: id)
    let searchResults = try repository.searchSettings("trace")

    try expect(stored?.raw == settings.raw, "Stored app settings raw JSON changed")
    try expect(searchResults.contains { $0.group == .logs }, "Repository settings search mismatch")
    try expect(catalog.search("recordLog").contains { $0.id == "logs.trace" }, "Settings catalog should expose Android recordLog")
    let defaultTraceLoggingEnabled = try repository.traceLoggingEnabled()
    try expect(defaultTraceLoggingEnabled, "Trace logging should default enabled for iOS diagnostics")
    let defaultAddToShelfAlertEnabled = try repository.showAddToShelfAlert()
    try expect(defaultAddToShelfAlertEnabled, "Add-to-shelf alert should default enabled like Android")
    let defaultReaderProgressSyncSettings = try repository.readerProgressSyncSettings()
    try expect(
        defaultReaderProgressSyncSettings == .androidDefault,
        "Reader progress sync settings should default like Android"
    )
    let defaultSourceSwitchOptions = try repository.sourceSwitchOptions()
    try expect(
        defaultSourceSwitchOptions.searchOptions.groups.isEmpty,
        "Default settings catalog groups should not be treated as source switch search groups"
    )
    let autoSettingsPath = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: autoSettingsPath) }
    let autoSettingsRepository = try CompatibilityRepository(
        queue: CompatibilityDatabase(path: autoSettingsPath).openQueue()
    )
    let defaultAutoSourceSwitchEnabled = try autoSettingsRepository.autoSourceSwitchEnabled()
    try expect(defaultAutoSourceSwitchEnabled, "Auto source switch should default enabled like Android")
    try autoSettingsRepository.saveAutoSourceSwitchEnabled(false)
    let savedAutoSourceSwitchDisabled = try autoSettingsRepository.autoSourceSwitchEnabled()
    try expect(!savedAutoSourceSwitchDisabled, "Auto source switch save-off mismatch")
    let storedAutoOffSettings = try expectValue(
        try autoSettingsRepository.appSettings(),
        "Auto source switch settings should be created"
    )
    try expect(
        storedAutoOffSettings.raw["autoChangeSource"] == .bool(false),
        "Auto source switch should persist Android key"
    )
    try expect(
        storedAutoOffSettings.raw["sourceSwitch"]?.objectValue?["autoChangeSource"] == .bool(false),
        "Auto source switch should persist Android nested key"
    )
    try autoSettingsRepository.saveAutoSourceSwitchEnabled(true)
    let savedAutoSourceSwitchEnabled = try autoSettingsRepository.autoSourceSwitchEnabled()
    try expect(savedAutoSourceSwitchEnabled, "Auto source switch save-on mismatch")

    let checkSettingsPath = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: checkSettingsPath) }
    let checkSettingsRepository = try CompatibilityRepository(queue: CompatibilityDatabase(path: checkSettingsPath).openQueue())
    try checkSettingsRepository.saveBookSourceCheckOptions(BookSourceCheckOptions(
        keyword: "stored-key",
        timeoutMilliseconds: 45_000,
        checkDomain: true,
        checkSearch: true,
        checkDiscovery: false,
        checkInfo: true,
        checkToc: false,
        checkContent: false,
        writesSourceComment: false
    ))
    let storedCheckOptions = try checkSettingsRepository.bookSourceCheckOptions()
    try expect(storedCheckOptions.keyword == "stored-key", "Book source check settings keyword mismatch")
    try expect(storedCheckOptions.timeoutMilliseconds == 45_000, "Book source check settings timeout mismatch")
    try expect(storedCheckOptions.checkDomain == true, "Book source check settings domain mismatch")
    try expect(storedCheckOptions.checkDiscovery == false, "Book source check settings discovery mismatch")
    try expect(storedCheckOptions.writesSourceComment == false, "Book source check settings comment mismatch")
    let settingsWithCheckOptions = try expectValue(
        checkSettingsRepository.appSettings(),
        "Book source check settings should create app settings"
    )
    try expect(
        settingsWithCheckOptions.raw["bookSourceCheck"]?.objectValue?["wSourceComment"] == .bool(false),
        "Book source check settings should persist Android comment alias"
    )
    try expect(
        settingsWithCheckOptions.raw["unknownCompatibilityField"] == .string("preserve-me"),
        "Book source check settings should preserve default unknown field"
    )
    let aliasPath = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: aliasPath) }
    let aliasRepository = try CompatibilityRepository(queue: CompatibilityDatabase(path: aliasPath).openQueue())
    _ = try aliasRepository.saveAppSettings(AppSettingsEnvelope(raw: [
        "id": .string("android-sync"),
        "name": .string("Android Sync Settings"),
        "syncBookProgress": .bool(false),
        "syncBookProgressPlus": .bool(true)
    ]))
    let androidReaderProgressSyncSettings = try aliasRepository.readerProgressSyncSettings(settingsID: "android-sync")
    try expect(
        androidReaderProgressSyncSettings == ReaderProgressSyncSettings(syncBookProgress: false, syncBookProgressPlus: true),
        "Reader progress sync settings should read Android backup keys"
    )
    _ = try aliasRepository.saveAppSettings(AppSettingsEnvelope(raw: [
        "id": .string("ios-sync"),
        "name": .string("iOS Sync Settings"),
        "backup.syncBookProgress": .bool(true),
        "backup.syncBookProgressPlus": .bool(true)
    ]))
    let iosReaderProgressSyncSettings = try aliasRepository.readerProgressSyncSettings(settingsID: "ios-sync")
    try expect(
        iosReaderProgressSyncSettings == ReaderProgressSyncSettings(syncBookProgress: true, syncBookProgressPlus: true),
        "Reader progress sync settings should read iOS setting keys"
    )
    _ = try aliasRepository.saveAppSettings(AppSettingsEnvelope(raw: [
        "id": .string("android-check"),
        "name": .string("Android Check Settings"),
        "checkSourceTimeout": .number(90_000),
        "checkDomain": .bool(true),
        "checkSearch": .bool(false),
        "checkDiscovery": .bool(true),
        "checkInfo": .bool(true),
        "checkCategory": .bool(false),
        "checkContent": .bool(true),
        "wSourceComment": .string("true")
    ]))
    let androidCheckOptions = try aliasRepository.bookSourceCheckOptions(settingsID: "android-check")
    try expect(androidCheckOptions.timeoutMilliseconds == 90_000, "Android check source timeout alias mismatch")
    try expect(androidCheckOptions.checkDomain == true, "Android check source domain alias mismatch")
    try expect(androidCheckOptions.checkSearch == false, "Android check source search alias mismatch")
    try expect(androidCheckOptions.checkDiscovery == true, "Android check source discovery alias mismatch")
    try expect(androidCheckOptions.checkToc == false, "Android check source category alias mismatch")
    try expect(androidCheckOptions.checkContent == true, "Android check source content alias mismatch")
    try expect(androidCheckOptions.writesSourceComment == true, "Android check source comment alias mismatch")

    _ = try aliasRepository.saveAppSettings(AppSettingsEnvelope(raw: [
        "id": .string("ios-switch"),
        "name": .string("iOS Source Switch Settings"),
        "sourceSwitch": .object([
            "checkAuthor": .bool(true),
            "loadInfo": .bool(false),
            "loadToc": .bool(false),
            "loadWordCount": .bool(true),
            "maxTOCPages": .number(2)
        ])
    ]))
    let baseSwitchOptions = SourceSwitchCoordinatorOptions(
        searchOptions: SourceSearchOptions(page: 3, enabledOnly: true, deduplicatesResults: false, precisionSearch: true),
        maxSearchHits: 7,
        maxTOCPages: 3,
        loadsBookInfoWhenAvailable: true,
        loadsTOCWhenAvailable: true,
        loadsChapterWordCountWhenAvailable: false,
        checksAuthorInSearchResults: false
    )
    let iosSwitchOptions = try aliasRepository.sourceSwitchOptions(
        settingsID: "ios-switch",
        baseOptions: baseSwitchOptions
    )
    try expect(iosSwitchOptions.searchOptions == baseSwitchOptions.searchOptions, "Source switch settings should preserve base search options")
    try expect(iosSwitchOptions.maxSearchHits == 7, "Source switch settings should preserve base search hit limit")
    try expect(iosSwitchOptions.maxTOCPages == 2, "Source switch settings max TOC pages mismatch")
    try expect(iosSwitchOptions.loadsBookInfoWhenAvailable == false, "Source switch settings load info mismatch")
    try expect(iosSwitchOptions.loadsTOCWhenAvailable == false, "Source switch settings load TOC mismatch")
    try expect(iosSwitchOptions.loadsChapterWordCountWhenAvailable == true, "Source switch settings load word count mismatch")
    try expect(iosSwitchOptions.checksAuthorInSearchResults == true, "Source switch settings check author mismatch")

    _ = try aliasRepository.saveAppSettings(AppSettingsEnvelope(raw: [
        "id": .string("android-switch"),
        "name": .string("Android Source Switch Settings"),
        "changeSourceCheckAuthor": .string("true"),
        "changeSourceLoadInfo": .bool(false),
        "changeSourceLoadToc": .string("false"),
        "changeSourceLoadWordCount": .number(1),
        "batchChangeSourceDelay": .number(3),
        "searchGroup": .string("primary，secondary")
    ]))
    let androidSwitchOptions = try aliasRepository.sourceSwitchOptions(
        settingsID: "android-switch",
        baseOptions: baseSwitchOptions
    )
    try expect(androidSwitchOptions.loadsBookInfoWhenAvailable == false, "Android source switch load info alias mismatch")
    try expect(androidSwitchOptions.loadsTOCWhenAvailable == false, "Android source switch load TOC alias mismatch")
    try expect(androidSwitchOptions.loadsChapterWordCountWhenAvailable == true, "Android source switch word count alias mismatch")
    try expect(androidSwitchOptions.checksAuthorInSearchResults == true, "Android source switch author alias mismatch")
    try expect(
        androidSwitchOptions.searchOptions.groups == ["primary", "secondary"],
        "Android source switch search group alias mismatch"
    )
    let androidBatchDelay = try aliasRepository.sourceSwitchBatchDelaySeconds(settingsID: "android-switch")
    try expect(androidBatchDelay == 3, "Android batch source switch delay alias mismatch")
    let androidSwitchAutoEnabled = try aliasRepository.autoSourceSwitchEnabled(settingsID: "android-switch")
    try expect(androidSwitchAutoEnabled, "Android auto source switch should default enabled")

    _ = try aliasRepository.saveAppSettings(AppSettingsEnvelope(raw: [
        "id": .string("android-switch-delay-clamped"),
        "name": .string("Android Source Switch Delay Clamped"),
        "batchChangeSourceDelay": .number(10_000)
    ]))
    let clampedBatchDelay = try aliasRepository.sourceSwitchBatchDelaySeconds(settingsID: "android-switch-delay-clamped")
    try expect(clampedBatchDelay == 9_999, "Android batch source switch delay should clamp to picker max")

    _ = try aliasRepository.saveAppSettings(AppSettingsEnvelope(raw: [
        "id": .string("android-auto-off"),
        "name": .string("Android Auto Source Switch Off"),
        "autoChangeSource": .string("false")
    ]))
    let androidAutoOffEnabled = try aliasRepository.autoSourceSwitchEnabled(settingsID: "android-auto-off")
    try expect(androidAutoOffEnabled == false, "Android auto source switch alias mismatch")

    _ = try aliasRepository.saveAppSettings(AppSettingsEnvelope(raw: [
        "id": .string("android-trace-off"),
        "name": .string("Android Trace Off"),
        "recordLog": .string("false")
    ]))
    let androidTraceOffEnabled = try aliasRepository.traceLoggingEnabled(settingsID: "android-trace-off")
    try expect(androidTraceOffEnabled == false, "Android recordLog should disable trace logging")

    _ = try aliasRepository.saveAppSettings(AppSettingsEnvelope(raw: [
        "id": .string("legacy-trace-on"),
        "name": .string("Legacy Trace On"),
        "debugLog": .number(1)
    ]))
    let legacyTraceOnEnabled = try aliasRepository.traceLoggingEnabled(settingsID: "legacy-trace-on")
    try expect(legacyTraceOnEnabled, "Legacy debugLog should enable trace logging")

    _ = try aliasRepository.saveAppSettings(AppSettingsEnvelope(raw: [
        "id": .string("ios-trace-off"),
        "name": .string("iOS Trace Off"),
        "logs.traceEnabled": .bool(false)
    ]))
    let iosTraceOffEnabled = try aliasRepository.traceLoggingEnabled(settingsID: "ios-trace-off")
    try expect(iosTraceOffEnabled == false, "iOS logs.traceEnabled should disable trace logging")

    _ = try aliasRepository.saveAppSettings(AppSettingsEnvelope(raw: [
        "id": .string("nested-trace-off"),
        "name": .string("Nested Trace Off"),
        "logs": .object([
            "traceEnabled": .string("off")
        ])
    ]))
    let nestedTraceOffEnabled = try aliasRepository.traceLoggingEnabled(settingsID: "nested-trace-off")
    try expect(nestedTraceOffEnabled == false, "Nested traceEnabled should disable trace logging")

    _ = try aliasRepository.saveAppSettings(AppSettingsEnvelope(raw: [
        "id": .string("android-add-shelf-alert-off"),
        "name": .string("Android Add Shelf Alert Off"),
        "showAddToShelfAlert": .string("false")
    ]))
    let androidAddShelfAlertOff = try aliasRepository.showAddToShelfAlert(settingsID: "android-add-shelf-alert-off")
    try expect(androidAddShelfAlertOff == false, "Android showAddToShelfAlert alias should disable add prompt")

    _ = try aliasRepository.saveAppSettings(AppSettingsEnvelope(raw: [
        "id": .string("nested-add-shelf-alert-off"),
        "name": .string("Nested Add Shelf Alert Off"),
        "bookshelf": .object([
            "showAddToShelfAlert": .string("off")
        ])
    ]))
    let nestedAddShelfAlertOff = try aliasRepository.showAddToShelfAlert(settingsID: "nested-add-shelf-alert-off")
    try expect(nestedAddShelfAlertOff == false, "Nested showAddToShelfAlert alias should disable add prompt")

    let fileSet = try repository.exportBackupFileSet(id: "settings")
    let report = fileSet.migrationReport()
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.appSettings), "Settings backup file missing")
    try expect(report.importedSettingsCount == 1, "Settings migration count mismatch")

    let secondPath = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: secondPath) }
    let secondRepository = try CompatibilityRepository(queue: CompatibilityDatabase(path: secondPath).openQueue())
    _ = try secondRepository.importBackupFileSet(fileSet, id: "settings")
    let restored = try secondRepository.appSettings()
    try expect(restored?.raw == settings.raw, "Restored app settings raw JSON changed")

    let settingsGoldenFixtureObject = try RoundTrip.decodeObject(
        fixtureData("settings-xml.seed", subdirectory: "Fixtures/golden")
    )
    guard let settingsGoldenInput = settingsGoldenFixtureObject["input"],
          let settingsGoldenExpected = settingsGoldenFixtureObject["androidExpected"]
    else {
        throw SmokeTestError.failed("Invalid settings XML golden fixture")
    }
    try expect(
        SettingsGoldenRunner().run(
            fixture: GoldenFixture(kind: .settings, input: settingsGoldenInput, androidExpected: settingsGoldenExpected)
        ).isEmpty,
        "Settings XML golden runner should not report diff"
    )
}

func testBookshelfAddToShelfPromptResolver() throws {
    let resolver = BookshelfAddToShelfPromptResolver()

    let shelved = resolver.exitPlan(
        bookTitle: "已入架",
        isInBookshelf: true,
        showAddToShelfAlert: true
    )
    try expect(!shelved.shouldPrompt, "Shelved reader exit should not prompt")
    try expect(!shelved.shouldRemoveTemporaryBookOnDecline, "Shelved reader exit should not remove temp book")
    try expect(shelved.shouldCallEndReadCallbackOnClose, "Shelved text reader exit should call endRead")
    try expect(!shelved.shouldCallAddBookShelfCallbackOnConfirm, "Shelved reader exit should not plan add callback")

    let disabled = resolver.exitPlan(
        bookTitle: "未入架",
        isInBookshelf: false,
        showAddToShelfAlert: false
    )
    try expect(!disabled.shouldPrompt, "Disabled add-to-shelf alert should not prompt")
    try expect(disabled.shouldRemoveTemporaryBookOnDecline, "Disabled add-to-shelf alert should remove temp book")
    try expect(disabled.shouldCallEndReadCallbackOnClose, "Disabled add-to-shelf alert should still call endRead")

    let prompt = resolver.exitPlan(
        bookTitle: "未入架",
        isInBookshelf: false,
        showAddToShelfAlert: true
    )
    try expect(prompt.shouldPrompt, "Unshelved reader exit should prompt when setting is enabled")
    try expect(prompt.title == "放入书架", "Add-to-shelf prompt title mismatch")
    try expect(prompt.message == "是否将《未入架》放入书架？", "Add-to-shelf prompt message mismatch")
    try expect(prompt.shouldCallAddBookShelfCallbackOnConfirm, "Add-to-shelf confirm should trigger addBookShelf callback")
    try expect(prompt.shouldRemoveTemporaryBookOnDecline, "Add-to-shelf decline should remove temp book")

    let temporaryBook = ShelfBook(
        id: "temporary-reader-book",
        title: "临时阅读",
        rawAndroidJSON: .object([
            "type": .number(Double(BookshelfAddToShelfPromptResolver.androidNotShelfTypeMask + 8))
        ])
    )
    try expect(!resolver.isInBookshelf(temporaryBook), "Android notShelf flag should mark temporary reader book")
    let promptFromBook = resolver.exitPlan(
        book: temporaryBook,
        showAddToShelfAlert: true
    )
    try expect(promptFromBook.shouldPrompt, "Temporary Android notShelf book should prompt on close")
    let confirmedBook = resolver.bookByConfirmingAddToShelf(temporaryBook)
    try expect(resolver.isInBookshelf(confirmedBook), "Confirmed temporary book should become shelved")
    try expect(
        confirmedBook.rawAndroidJSON?.objectValue?["type"]?.numberValue == 8,
        "Confirmed temporary book should remove only the Android notShelf bit"
    )

    let stringTypedTemporaryBook = ShelfBook(
        id: "temporary-string-type-book",
        title: "字符串类型临时阅读",
        rawAndroidJSON: .object([
            "type": .string(String(BookshelfAddToShelfPromptResolver.androidNotShelfTypeMask))
        ])
    )
    try expect(
        resolver.hasNotShelfFlag(stringTypedTemporaryBook),
        "Android notShelf string type should be recognized"
    )

    let manga = resolver.exitPlan(
        bookTitle: "漫画",
        isInBookshelf: false,
        showAddToShelfAlert: true,
        surface: .mangaReader
    )
    try expect(!manga.shouldCallEndReadCallbackOnClose, "Manga exit should mirror Android and skip endRead callback")
}

func testAdaptiveAccessibilityAndPerformancePolicies() throws {
    let policy = ReadAdaptiveLayoutPolicy()
    let phone = policy.plan(deviceClass: .phone, width: 390)
    let pad = policy.plan(deviceClass: .pad, width: 820)
    let widePad = policy.plan(deviceClass: .pad, width: 1200)

    try expect(phone.navigationLayout == .stack, "Phone layout should use stack navigation")
    try expect(pad.navigationLayout == .sidebar, "iPad regular layout should use sidebar")
    try expect(widePad.navigationLayout == .threeColumn, "Wide iPad layout should use three columns")
    try expect(widePad.readerColumnCount == 2, "Wide iPad reader should use two content columns")
    try expect(widePad.supportsExternalKeyboard, "iPad should support external keyboard")

    let accessibility = ReadAccessibilityCatalog()
    try expect(accessibility.descriptor(id: "reader.tts")?.label == "朗读", "TTS accessibility label missing")
    try expect(accessibility.keyboardShortcuts.contains { $0.key == "ArrowRight" && $0.action == .nextPage }, "Keyboard shortcut missing")

    let checker = ReadPerformanceBudgetChecker(budget: ReadPerformanceBudget(
        maxChapterCharactersForSinglePass: 100,
        maxRenderedPagesInMemory: 2,
        imagePreloadWindow: 2,
        maxCacheBytes: 10
    ))
    let findings = checker.findings(chapterCharacters: 101, renderedPages: 3, cacheBytes: 11)
    try expect(findings.map(\.id) == ["chapter.characters", "reader.pages", "cache.bytes"], "Performance findings mismatch")
}

func testReadAppShellLaunch() throws {
    let store = try ReadAppStore.inMemory()
    try store.seedDemoDataIfNeeded()
    let snapshot = try store.snapshot()

    try expect(snapshot.bookSourceCount == 1, "App shell source seed mismatch")
    try expect(snapshot.shelfBookCount == 1, "App shell shelf seed mismatch")
    try expect(snapshot.ttsEngineCount == 1, "App shell TTS seed mismatch")
    try expect(snapshot.subscriptionCount == 1, "App shell subscription seed mismatch")
    try expect(snapshot.replaceRuleCount == 1, "App shell replace rule seed mismatch")
    try expect(snapshot.webDAVConfigCount == 1, "App shell WebDAV seed mismatch")
    try expect(snapshot.settingsCount == 1, "App shell settings seed mismatch")

    let legacyDemoStore = try ReadAppStore.inMemory()
    try legacyDemoStore.seedDemoDataIfNeeded()
    try MainActor.assumeIsolated {
        let legacyDemoViewModel = ReadAppRootViewModel(store: legacyDemoStore)
        legacyDemoViewModel.load()
        try expect(
            legacyDemoViewModel.launchReport.requiresComplianceAcceptance,
            "Legacy demo cleanup should wait for compliance acceptance"
        )
        legacyDemoViewModel.acceptComplianceNotice(ComplianceNotice(
            version: ComplianceNotice.currentVersion,
            acceptedAt: "2026-07-04T00:00:00Z",
            acceptedLocale: "en_US"
        ))
    }
    let cleanedSnapshot = try legacyDemoStore.snapshot()
    try expect(cleanedSnapshot.bookSourceCount == 0, "Legacy demo cleanup should remove built-in source")
    try expect(cleanedSnapshot.shelfBookCount == 0, "Legacy demo cleanup should remove built-in shelf book")
    try expect(cleanedSnapshot.ttsEngineCount == 0, "Legacy demo cleanup should remove built-in TTS engine")
    try expect(cleanedSnapshot.subscriptionCount == 0, "Legacy demo cleanup should remove built-in subscription")
    try expect(cleanedSnapshot.replaceRuleCount == 0, "Legacy demo cleanup should remove built-in replace rule")
    try expect(cleanedSnapshot.webDAVConfigCount == 0, "Legacy demo cleanup should remove built-in WebDAV config")
    try expect(cleanedSnapshot.settingsCount == 1, "Legacy demo cleanup should preserve app settings")
    try expect(ReadAppSection.allCases.map(\.id).contains("sources"), "App shell sources section missing")
    let complianceCatalog = ReadComplianceCatalog()
    try expect(
        complianceCatalog.resources.map(\.kind) == ReadComplianceResourceKind.allCases,
        "App shell compliance resources missing required entries"
    )
    try expect(
        complianceCatalog.resource(.copyrightComplaint)?.contact == nil,
        "App shell should not ship a fake copyright contact"
    )
    try expect(
        complianceCatalog.resource(.supportContact)?.contact == nil,
        "App shell should not ship a fake support contact"
    )
    let configuredComplianceCatalog = ReadComplianceCatalog(
        resources: ReadComplianceCatalog.defaultResources(supportContact: "release-support-contact-redacted")
    )
    try expect(
        configuredComplianceCatalog.resource(.supportContact)?.contact == "release-support-contact-redacted",
        "App shell should preserve explicitly configured support contact"
    )

    try MainActor.assumeIsolated {
        let traceStore = ReadSourceTraceStore()
        try expect(traceStore.isEmpty, "App shell trace store should start empty")
        var trace = SourceTrace()
        trace.recordDebug(sourceID: "trace-source", message: "校验成功", state: 1000, elapsedMilliseconds: 7)
        trace.recordRequest(
            SourceRequest(method: "GET", url: "https://trace.example.invalid/request"),
            sourceID: "trace-source"
        )
        trace.recordResponse(
            SourceResponse(bodyString: "<html>raw search page</html>"),
            sourceID: "trace-source",
            state: 10
        )
        traceStore.replace(with: trace)
        try expect(!traceStore.isEmpty, "App shell trace store should expose populated state")
        try expect(traceStore.rows.contains { $0.phase == .debug && $0.title == "校验成功" }, "App shell trace store missing debug row")
        try expect(traceStore.rows.contains { $0.phase == .request }, "App shell trace store missing request row")
        try expect(
            !traceStore.rows.contains { $0.state == 10 || $0.bodyPreview == "<html>raw search page</html>" },
            "App shell trace store should hide Android raw source page states from the main trace list"
        )
        try expect(
            traceStore.snapshots.contains { $0.state == 10 && $0.title == "搜索页原文" && $0.bodyPreview == "<html>raw search page</html>" },
            "App shell trace store should keep Android raw search page as a separate snapshot"
        )
        var nextTrace = SourceTrace()
        nextTrace.recordDebug(sourceID: "trace-source-2", message: "︾开始解析详情页")
        nextTrace.recordResponse(
            SourceResponse(bodyString: "<html>raw detail page</html>"),
            sourceID: "trace-source-2",
            state: 20
        )
        nextTrace.recordDebug(sourceID: "trace-source-2", message: "︽详情页解析完成", state: 1000)
        traceStore.append(nextTrace, title: "≡ 详情：Trace Book")
        try expect(
            traceStore.rows.contains { $0.sourceID == "app-shell" && $0.title == "≡ 详情：Trace Book" },
            "App shell trace store should insert a run separator when appending"
        )
        try expect(
            traceStore.rows.contains { $0.sourceID == "trace-source" && $0.title == "校验成功" },
            "App shell trace store append should keep previous rows"
        )
        try expect(
            traceStore.rows.contains { $0.sourceID == "trace-source-2" && $0.title == "︽详情页解析完成" },
            "App shell trace store append should add new rows"
        )
        try expect(
            !traceStore.rows.contains { $0.state == 20 || $0.bodyPreview == "<html>raw detail page</html>" },
            "App shell trace store appended rows should hide Android raw detail states"
        )
        try expect(
            traceStore.snapshots.contains { $0.state == 20 && $0.title == "详情页原文" && $0.bodyPreview == "<html>raw detail page</html>" },
            "App shell trace store append should keep Android raw detail page as a separate snapshot"
        )
        try expect(
            Set(traceStore.rows.map(\.id)).count == traceStore.rows.count,
            "App shell trace store appended rows should keep unique ids"
        )
        traceStore.replace(with: nextTrace)
        try expect(
            !traceStore.rows.contains { $0.sourceID == "trace-source" },
            "App shell trace store replace should reset previous runs"
        )
        try expect(
            !traceStore.snapshots.contains { $0.sourceID == "trace-source" },
            "App shell trace store replace should reset previous snapshots"
        )
        traceStore.clear()
        try expect(traceStore.isEmpty, "App shell trace store clear should empty rows")
        try expect(traceStore.snapshots.isEmpty, "App shell trace store clear should empty snapshots")
        traceStore.append(nextTrace, title: "≡ 首次轨迹")
        try expect(
            traceStore.rows.first?.sourceID == "app-shell" && traceStore.rows.first?.title == "≡ 首次轨迹",
            "App shell trace store should show title for the first appended run"
        )
        traceStore.clear()
        traceStore.append(trace)
        try expect(
            traceStore.rows.first?.id == "run-0-0-debug",
            "App shell trace store clear should reset run ids"
        )
        let emptyRunStore = ReadSourceTraceStore()
        emptyRunStore.append(SourceTrace(), title: "≡ 空轨迹")
        try expect(
            emptyRunStore.isEmpty,
            "App shell trace store should ignore empty trace runs even when titled"
        )
        emptyRunStore.replace(with: SourceTrace())
        try expect(emptyRunStore.isEmpty, "App shell trace store should replace empty traces with empty state")

        let defaultCappedStore = ReadSourceTraceStore()
        for index in 0..<105 {
            var runTrace = SourceTrace()
            runTrace.recordDebug(sourceID: "default-cap", message: "默认轨迹\(index)")
            defaultCappedStore.append(runTrace)
        }
        try expect(
            defaultCappedStore.rows.count == 100,
            "App shell trace store should mirror Android AppLog default 100-entry cap"
        )
        try expect(
            !defaultCappedStore.rows.contains { $0.title == "默认轨迹0" },
            "App shell trace store default cap should discard oldest rows"
        )
        try expect(
            defaultCappedStore.rows.contains { $0.title == "默认轨迹104" },
            "App shell trace store default cap should keep newest rows"
        )

        let cappedStore = ReadSourceTraceStore(maximumRowCount: 3)
        cappedStore.replace(with: trace)
        cappedStore.append(nextTrace, title: "≡ 最近轨迹")
        try expect(cappedStore.rows.count == 3, "App shell trace store should cap appended rows")
        try expect(
            !cappedStore.rows.contains { $0.sourceID == "trace-source" },
            "App shell trace store should discard oldest rows when capped"
        )
        try expect(
            cappedStore.rows.contains { $0.sourceID == "app-shell" && $0.title == "≡ 最近轨迹" },
            "App shell trace store should keep latest run separator when capped"
        )
        try expect(
            cappedStore.rows.contains { $0.sourceID == "trace-source-2" && $0.title == "︽详情页解析完成" },
            "App shell trace store should keep latest trace rows when capped"
        )
        try expect(
            !cappedStore.snapshots.contains { $0.sourceID == "trace-source" },
            "App shell trace store cap should discard snapshots whose run rows were dropped"
        )
        try expect(
            cappedStore.snapshots.contains { $0.sourceID == "trace-source-2" && $0.title == "详情页原文" },
            "App shell trace store cap should keep snapshots for visible recent runs"
        )

        let oneRowStore = ReadSourceTraceStore(maximumRowCount: 1)
        oneRowStore.replace(with: trace)
        try expect(oneRowStore.rows.count == 1, "App shell trace store one-row cap mismatch")
        try expect(oneRowStore.rows.first?.phase == .request, "App shell trace store replace should keep newest row under cap")

        let disabledTraceStore = ReadSourceTraceStore(isEnabled: false)
        disabledTraceStore.append(trace, title: "≡ 关闭轨迹")
        try expect(disabledTraceStore.isEmpty, "Disabled trace store should ignore appended runs")
        disabledTraceStore.replace(with: trace)
        try expect(disabledTraceStore.isEmpty, "Disabled trace store should ignore replaced traces")
        disabledTraceStore.isEnabled = true
        disabledTraceStore.append(trace)
        try expect(!disabledTraceStore.isEmpty, "Trace store should resume when re-enabled")

        let emptyStore = try ReadAppStore.inMemory()
        let productionViewModel = ReadAppRootViewModel(store: emptyStore)
        productionViewModel.load()
        productionViewModel.acceptComplianceNotice(ComplianceNotice(
            version: ComplianceNotice.currentVersion,
            acceptedAt: "2026-07-04T00:00:00Z",
            acceptedLocale: "en_US"
        ))
        let productionSnapshot = try emptyStore.snapshot()
        try expect(productionSnapshot.bookSourceCount == 0, "Production app launch should not seed built-in book sources")
        try expect(productionSnapshot.shelfBookCount == 0, "Production app launch should not seed shelf books")
        try expect(productionSnapshot.ttsEngineCount == 0, "Production app launch should not seed TTS engines")
        try expect(productionSnapshot.subscriptionCount == 0, "Production app launch should not seed subscriptions")
        let readerResolver = ReadAppReaderDocumentResolver()
        let emptyReaderState = try readerResolver.launchState(repository: emptyStore.repository)
        try expect(emptyReaderState.document == nil, "Production reader should not expose a built-in document")
        try expect(
            emptyReaderState.emptyMessage?.contains("添加书籍") == true,
            "Production reader empty state should ask the user to add or import a book"
        )
        let userBook = ShelfBook(
            id: "user-book",
            title: "User Imported Book",
            author: "Reader",
            bookURL: "https://user-book.example.invalid/book"
        )
        try emptyStore.repository.saveShelfBook(userBook)
        let noCacheReaderState = try readerResolver.launchState(repository: emptyStore.repository)
        try expect(noCacheReaderState.document == nil, "Reader should wait for user cached content")
        try expect(
            noCacheReaderState.emptyMessage?.contains("暂无可用的缓存章节") == true,
            "Reader should explain that no cached chapter is available"
        )
        try emptyStore.repository.saveCachedChapter(CachedChapter(
            id: "user-book:chapter-1",
            bookID: userBook.id,
            chapterURL: "chapter-1",
            chapterTitle: "Chapter 1",
            content: SourceChapterContent(text: "User supplied cached text."),
            cachedAt: "2026-07-04T00:00:00Z"
        ))
        let cachedReaderState = try readerResolver.launchState(repository: emptyStore.repository)
        try expect(cachedReaderState.document?.bookTitle == "User Imported Book", "Reader document should use the user book title")
        try expect(cachedReaderState.document?.chapterTitle == "Chapter 1", "Reader document should use the cached chapter title")
        try expect(
            cachedReaderState.document?.content.text == "User supplied cached text.",
            "Reader document should use user cached chapter text"
        )
        let progressBook = ShelfBook(
            id: "progress-book",
            title: "Progress Imported Book",
            author: "Reader",
            sourceID: "progress-source",
            bookURL: "https://progress-book.example.invalid/book",
            lastReadAt: "2026-07-05T00:00:00Z"
        )
        try emptyStore.repository.saveShelfBook(progressBook)
        _ = try emptyStore.repository.saveShelfBookChapters(
            [
                SourceChapter(
                    title: "Progress Chapter 1",
                    url: "https://progress-book.example.invalid/chapter/1",
                    order: 0
                ),
                SourceChapter(
                    title: "Progress Chapter 2",
                    url: "https://progress-book.example.invalid/chapter/2",
                    order: 1
                )
            ],
            bookID: progressBook.id,
            sourceID: progressBook.sourceID,
            cachedAt: "2026-07-04T00:00:00Z"
        )
        try emptyStore.repository.saveCachedChapter(CachedChapter(
            id: "progress-book:chapter-2",
            bookID: progressBook.id,
            sourceID: progressBook.sourceID,
            chapterURL: "https://progress-book.example.invalid/chapter/2",
            chapterTitle: "Progress Chapter 2",
            content: SourceChapterContent(text: "Older cache for chapter two."),
            cachedAt: "2026-07-04T00:00:00Z"
        ))
        try emptyStore.repository.saveCachedChapter(CachedChapter(
            id: "progress-book:chapter-1",
            bookID: progressBook.id,
            sourceID: progressBook.sourceID,
            chapterURL: "https://progress-book.example.invalid/chapter/1",
            chapterTitle: "Progress Chapter 1",
            content: SourceChapterContent(text: "Newer cache for chapter one."),
            cachedAt: "2026-07-05T00:00:00Z"
        ))
        _ = try emptyStore.repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
            "id": .string("https://progress-book.example.invalid/book"),
            "bookUrl": .string("https://progress-book.example.invalid/book"),
            "bookName": .string("Progress Imported Book"),
            "author": .string("Reader"),
            "durChapterIndex": .number(1),
            "durChapterTitle": .string("Progress Chapter 2"),
            "durChapterTime": .string("2026-07-05T00:00:00Z")
        ]))
        let progressReaderState = try readerResolver.launchState(repository: emptyStore.repository)
        try expect(
            progressReaderState.document?.chapterTitle == "Progress Chapter 2",
            "Reader launch should prefer cached chapter matching progress over latest cached chapter"
        )
        try expect(
            progressReaderState.document?.content.text == "Older cache for chapter two.",
            "Reader launch should load progress-matched cached chapter content"
        )
        let sourceSearchBookURL = "https://source-search.example.invalid/kuaishou/3775/index.html"
        let sourceSearchBookID = "source-search\u{1F}https://source-search.example.invalid\u{1F}\(sourceSearchBookURL)"
        let sourceSearchBook = ShelfBook(
            id: sourceSearchBookID,
            title: "Source Search Imported Book",
            author: "Reader",
            sourceID: "https://source-search.example.invalid",
            sourceName: "Source Search Source",
            bookURL: sourceSearchBookURL,
            latestChapterTitle: "024",
            lastReadAt: "2026-07-06T00:00:00Z"
        )
        try emptyStore.repository.saveShelfBook(sourceSearchBook)
        _ = try emptyStore.repository.saveShelfBookChapters(
            [
                SourceChapter(
                    title: "001",
                    url: "https://source-search.example.invalid/kuaishou/3775/487529.html",
                    order: 0
                ),
                SourceChapter(
                    title: "004",
                    url: "https://source-search.example.invalid/kuaishou/3775/487532.html",
                    order: 3
                )
            ],
            bookID: sourceSearchBookID,
            sourceID: sourceSearchBook.sourceID,
            cachedAt: "2026-07-06T00:00:00Z"
        )
        try emptyStore.repository.saveCachedChapter(CachedChapter(
            id: "\(sourceSearchBookID)\u{1F}https://source-search.example.invalid/kuaishou/3775/487532.html",
            bookID: sourceSearchBookID,
            sourceID: sourceSearchBook.sourceID,
            chapterURL: "https://source-search.example.invalid/kuaishou/3775/487532.html",
            chapterTitle: "004",
            content: SourceChapterContent(text: "Cached source-search chapter content."),
            cachedAt: "2026-07-06T00:00:00Z"
        ))
        _ = try emptyStore.repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
            "id": .string(sourceSearchBookURL),
            "bookUrl": .string(sourceSearchBookURL),
            "bookName": .string("Source Search Imported Book"),
            "author": .string("Reader"),
            "durChapterIndex": .number(3),
            "durChapterTitle": .string("004"),
            "durChapterTime": .string("2026-07-06T00:00:00Z")
        ]))
        let sourceSearchReaderState = try readerResolver.launchState(repository: emptyStore.repository)
        try expect(
            sourceSearchReaderState.document?.bookTitle == "Source Search Imported Book",
            "Reader launch should open source-search shelf books from cache"
        )
        try expect(
            sourceSearchReaderState.document?.chapterTitle == "004",
            "Reader launch should match bare-URL progress to source-search cached chapters"
        )
        try expect(
            sourceSearchReaderState.document?.content.text == "Cached source-search chapter content.",
            "Reader launch should avoid network when source-search cached content exists"
        )
        _ = ReadAppRootView(viewModel: productionViewModel)
        _ = ReadAppBootstrapView(bootstrap: .ready(emptyStore))

        let viewModel = ReadAppRootViewModel(store: store, selectedSection: .sources)
        viewModel.load(seedDemoData: false)
        let blockedReport = viewModel.launchReport
        try expect(blockedReport.requiresComplianceAcceptance, "App shell should require first-launch compliance acceptance")
        try expect(blockedReport.enabledSections == [.compliance], "App shell should only expose compliance before acceptance")
        try expect(blockedReport.blockedReasons.contains("compliance notice not accepted"), "App shell compliance block reason missing")

        var importComponents = URLComponents(string: "read://import")!
        importComponents.queryItems = [
            URLQueryItem(name: "kind", value: "bookSource"),
            URLQueryItem(name: "payload", value: try fixtureData("book-sources.seed").base64EncodedString())
        ]
        let importURL = try expectValue(importComponents.url, "App shell URL import should build")
        let blockedHandoff = viewModel.handleOpenURL(importURL)
        try expect(blockedHandoff.selectedSection == .backup, "App shell URL handoff should route to backup")
        try expect(blockedHandoff.preview == nil, "App shell should not preview URL import before compliance acceptance")
        try expect(
            blockedHandoff.errorMessage == CompatibilityImportCenterError.complianceConfirmationRequired.localizedDescription,
            "App shell URL handoff should report compliance block"
        )
        try expect(viewModel.importCenterViewModel.pendingImport == nil, "App shell should not set pending import while blocked")

        let shareDirectory = FileManager.default
            .temporaryDirectory
            .appendingPathComponent("read-app-share-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: shareDirectory) }
        let shareStore = ShareImportPayloadStore(directory: shareDirectory)
        let shareMetadata = try shareStore.save(
            data: try fixtureData("tts-engine.seed"),
            fileName: AndroidBackupFileName.httpTTS,
            suggestedKind: .tts,
            now: Date(timeIntervalSince1970: 1_789_000_001)
        )
        let shareURL = try ShareImportURLBuilder().url(for: shareMetadata)
        let blockedShareHandoff = viewModel.handleOpenURL(shareURL)
        try expect(blockedShareHandoff.preview == nil, "App shell should not preview shared import before compliance acceptance")

        let sharedBookURL = try ShareImportURLBuilder().addBookURL(
            for: try expectValue(URL(string: "https://shared-book.example.invalid/books/42"), "Shared book URL should build"),
            title: "Shared Synthetic Book"
        )
        let blockedBookHandoff = viewModel.handleAddBookURL(sharedBookURL)
        try expect(blockedBookHandoff.selectedSection == .bookshelf, "App shell shared book handoff should route to bookshelf")
        try expect(blockedBookHandoff.book == nil, "App shell shared book should not persist before compliance acceptance")
        try expect(
            blockedBookHandoff.errorMessage == CompatibilityImportCenterError.complianceConfirmationRequired.localizedDescription,
            "App shell shared book should report compliance block"
        )

        let notice = ComplianceNotice(
            version: ComplianceNotice.currentVersion,
            acceptedAt: "2026-07-04T00:00:00Z",
            acceptedLocale: "en_US"
        )
        viewModel.acceptComplianceNotice(notice, seedDemoData: false)
        let storedNotice = try store.repository.complianceNotice()
        let storedSettings = try expectValue(try store.repository.appSettings(), "App shell settings should persist compliance notice")
        let report = viewModel.launchReport

        try expect(!report.requiresComplianceAcceptance, "App shell should unlock after compliance acceptance")
        try expect(report.selectedSection == .bookshelf, "App shell should keep latest blocked add-book section after compliance acceptance")
        try expect(report.enabledSections.count == ReadAppSection.allCases.count, "App shell enabled section count mismatch")
        try expect(storedNotice == notice, "App shell persisted compliance notice mismatch")
        try expect(
            storedSettings.raw["privacy.disclaimerAccepted"] == .bool(true),
            "App shell disclaimer acceptance setting missing"
        )

        let handoff = viewModel.handleOpenURL(importURL)
        try expect(handoff.selectedSection == .backup, "App shell URL handoff selected section mismatch")
        try expect(handoff.preview?.kind == .bookSources, "App shell URL handoff preview kind mismatch")
        try expect(handoff.ingress?.origin == .urlScheme, "App shell URL handoff ingress origin mismatch")
        try expect(
            handoff.ingress?.fileName == AndroidBackupFileName.bookSource,
            "App shell URL handoff file name mismatch"
        )
        try expect(viewModel.importCenterViewModel.pendingImport?.preview == handoff.preview, "App shell URL handoff pending preview mismatch")
        try expect(viewModel.lastExternalImportHandoff == handoff, "App shell URL handoff report mismatch")

        let shareViewModel = ReadAppRootViewModel(store: store, sharedImportStore: shareStore)
        shareViewModel.load(seedDemoData: false)
        shareViewModel.acceptComplianceNotice(notice, seedDemoData: false)
        let shareHandoff = shareViewModel.handleOpenURL(shareURL)
        try expect(shareHandoff.preview?.kind == .ttsEngines, "App shell share extension handoff preview kind mismatch")
        try expect(shareHandoff.ingress?.origin == .shareExtension, "App shell share extension handoff origin mismatch")
        try expect(shareHandoff.ingress?.sharedImportID == shareMetadata.id, "App shell share extension handoff id mismatch")
        do {
            _ = try shareStore.load(id: shareMetadata.id)
            throw SmokeTestError.failed("App shell should remove shared import payload after successful preview")
        } catch ShareImportPayloadStoreError.missingPayload {
            // Expected: the pending import owns an in-memory copy after preview, so the extension handoff file can be removed.
        }

        let bookHandoff = shareViewModel.handleAddBookURL(sharedBookURL)
        let unmatchedSharedBookError = BookshelfLinkImportError
            .missingMatchingSource("https://shared-book.example.invalid/books/42")
            .localizedDescription
        try expect(bookHandoff.book == nil, "App shell unmatched shared book should not be stored")
        try expect(bookHandoff.selectedSection == .bookshelf, "App shell shared book selected section mismatch")
        try expect(
            bookHandoff.errorMessage == unmatchedSharedBookError,
            "App shell unmatched shared book error mismatch"
        )
        try expect(
            bookHandoff.trace.events.contains {
                $0.message == "⇒开始加入书架:https://shared-book.example.invalid/books/42"
            },
            "App shell unmatched shared book should expose add start trace"
        )
        try expect(
            bookHandoff.trace.events.contains {
                $0.message == "└加入书架失败:未找到匹配书源" && $0.state == -1
            },
            "App shell unmatched shared book should expose resolver failure trace"
        )
        let storedSharedBook = try store.repository.shelfBooks()
            .first { $0.bookURL == "https://shared-book.example.invalid/books/42" }
        try expect(storedSharedBook == nil, "App shell unmatched shared book should not persist")

        let sharedBookText = """
        https://shared-book.example.invalid/books/43
        not a url
        https://shared-book.example.invalid/books/44 和 https://shared-book.example.invalid/books/45
        复制自网页：https://shared-book.example.invalid/books/46。
        """
        let sharedBookTextMetadata = try shareStore.save(
            data: Data(sharedBookText.utf8),
            fileName: "shared-import.txt",
            suggestedKind: .unknown,
            now: Date(timeIntervalSince1970: 1_789_000_002)
        )
        let sharedBookTextURL = try ShareImportURLBuilder().url(for: sharedBookTextMetadata)
        let sharedBookTextHandoff = shareViewModel.handleOpenURL(sharedBookTextURL)
        try expect(
            sharedBookTextHandoff.selectedSection == .bookshelf,
            "App shell shared text book handoff should route to bookshelf"
        )
        let unmatchedSharedTextError = BookshelfLinkImportError
            .missingMatchingSource("https://shared-book.example.invalid/books/43")
            .localizedDescription
        try expect(sharedBookTextHandoff.book == nil, "App shell unmatched shared text should not store first book")
        try expect(sharedBookTextHandoff.books.isEmpty, "App shell unmatched shared text should not store books")
        try expect(
            sharedBookTextHandoff.errorMessage == unmatchedSharedTextError,
            "App shell unmatched shared text error mismatch"
        )
        let storedSharedTextBooks = try store.repository.shelfBooks()
            .filter {
                [
                    "https://shared-book.example.invalid/books/43",
                    "https://shared-book.example.invalid/books/44",
                    "https://shared-book.example.invalid/books/45",
                    "https://shared-book.example.invalid/books/46"
                ].contains($0.bookURL ?? "")
            }
        try expect(storedSharedTextBooks.isEmpty, "App shell unmatched shared text books should not be stored")
        try expect(
            shareViewModel.lastExternalBookHandoff?.errorMessage == unmatchedSharedTextError,
            "App shell unmatched shared text handoff should publish book error"
        )
        try expect(
            shareViewModel.lastExternalBookHandoff?.trace.events.filter {
                $0.message.hasPrefix("⇒开始加入书架:https://shared-book.example.invalid/books/")
            }.count == 4,
            "App shell unmatched shared text should expose per-link add start trace"
        )
        try expect(
            shareViewModel.lastExternalBookHandoff?.trace.events.filter {
                $0.message == "└加入书架失败:未找到匹配书源" && $0.state == -1
            }.count == 4,
            "App shell unmatched shared text should expose per-link resolver failure trace"
        )
        _ = try shareStore.load(id: sharedBookTextMetadata.id)

        let invalidSharedBookTextMetadata = try shareStore.save(
            data: Data("这段分享文本没有可加入书架的链接".utf8),
            fileName: "invalid-shared-book.txt",
            suggestedKind: .unknown,
            now: Date(timeIntervalSince1970: 1_789_000_003)
        )
        let invalidSharedBookTextURL = try ShareImportURLBuilder().url(for: invalidSharedBookTextMetadata)
        let invalidSharedBookTextHandoff = shareViewModel.handleOpenURL(invalidSharedBookTextURL)
        try expect(
            invalidSharedBookTextHandoff.selectedSection == .bookshelf,
            "App shell invalid shared text book handoff should still route to bookshelf"
        )
        try expect(
            invalidSharedBookTextHandoff.errorMessage != nil,
            "App shell invalid shared text book handoff should expose an error"
        )
        try expect(
            shareViewModel.lastExternalBookHandoff?.errorMessage == invalidSharedBookTextHandoff.errorMessage,
            "App shell invalid shared text book handoff should publish book error"
        )
        try expect(
            shareViewModel.lastExternalBookHandoff?.trace.events.contains {
                $0.message.hasPrefix("└加入书架失败:") && $0.state == -1
            } == true,
            "App shell invalid shared text book handoff should expose failure trace"
        )
        _ = try shareStore.load(id: invalidSharedBookTextMetadata.id)

        _ = ReadAppRootView(viewModel: viewModel)
        _ = ReadAppBootstrapView(bootstrap: .ready(store))
        let bootstrapError = NSError(
            domain: "ReadAppBootstrapSmoke",
            code: 1,
            userInfo: [
                NSLocalizedDescriptionKey: "\(NSHomeDirectory())/ReadCompatibility.sqlite could not be opened"
            ]
        )
        let bootstrapFailure = ReadAppBootstrapFailure.storage(error: bootstrapError)
        let failedBootstrap = ReadAppBootstrap.failed(bootstrapFailure)
        try expect(failedBootstrap.store == nil, "Failed app bootstrap should not expose a store")
        try expect(failedBootstrap.failure == bootstrapFailure, "Failed app bootstrap should expose the failure")
        try expect(
            bootstrapFailure.debugSummary.contains(NSHomeDirectory()) == false,
            "App bootstrap debug summary should redact the home directory"
        )
        _ = ReadAppBootstrapView(bootstrap: failedBootstrap)
        _ = TtsEngineManagementView(viewModel: TtsEngineManagementViewModel(repository: store.repository))
        _ = ReplaceRuleManagementView(viewModel: ReplaceRuleManagementViewModel(repository: store.repository))
        _ = TextTocRuleManagementView(viewModel: TextTocRuleManagementViewModel(repository: store.repository))
        _ = SubscriptionManagementView(viewModel: SubscriptionManagementViewModel(repository: store.repository))
        _ = SourceTraceViewer(rows: [])
    }
}

func testHomeBookSearchAddStateResolver() throws {
    let resolver = HomeBookSearchAddStateResolver()
    let sourceAOriginID = "source-a\u{1F}https://books.example.invalid/a"
    let sourceBOriginID = "source-b\u{1F}https://books.example.invalid/b"
    let sourceCSameURLOriginID = "source-c\u{1F}https://books.example.invalid/a"

    try expect(
        resolver.state(
            originID: sourceAOriginID,
            bookURL: "https://books.example.invalid/a",
            addingIDs: [sourceAOriginID],
            addedIDs: [],
            isOnShelf: false
        ) == .adding,
        "Home search add state should mark only the active origin as adding"
    )
    try expect(
        resolver.state(
            originID: sourceBOriginID,
            bookURL: "https://books.example.invalid/b",
            addingIDs: [sourceAOriginID],
            addedIDs: [],
            isOnShelf: false
        ) == .idle,
        "Home search add state should not mark sibling source options as adding"
    )
    try expect(
        resolver.state(
            originID: sourceCSameURLOriginID,
            bookURL: "https://books.example.invalid/a",
            addingIDs: [sourceAOriginID],
            addedIDs: [],
            isOnShelf: false
        ) == .idle,
        "Home search add state should not mark same-URL sibling source options as adding"
    )
    try expect(
        resolver.state(
            originID: sourceAOriginID,
            bookURL: "https://books.example.invalid/a",
            addingIDs: [],
            addedIDs: [sourceAOriginID],
            isOnShelf: false
        ) == .added,
        "Home search add state should mark the completed origin as added"
    )
    try expect(
        resolver.state(
            originID: sourceBOriginID,
            bookURL: "https://books.example.invalid/b",
            addingIDs: [],
            addedIDs: [sourceAOriginID],
            isOnShelf: false
        ) == .idle,
        "Home search add state should not mark sibling source options as added"
    )
    try expect(
        resolver.state(
            originID: sourceCSameURLOriginID,
            bookURL: "https://books.example.invalid/a",
            addingIDs: [],
            addedIDs: [sourceAOriginID],
            isOnShelf: false
        ) == .idle,
        "Home search add state should not mark same-URL sibling source options as added"
    )
    try expect(
        resolver.state(
            originID: sourceBOriginID,
            bookURL: "https://books.example.invalid/b",
            addingIDs: [],
            addedIDs: [],
            isOnShelf: true
        ) == .added,
        "Home search add state should reflect exact bookshelf containment"
    )
    try expect(
        resolver.state(
            originID: sourceAOriginID,
            bookURL: nil,
            addingIDs: [sourceAOriginID],
            addedIDs: [sourceAOriginID],
            isOnShelf: true
        ) == .unavailable,
        "Home search add state should keep missing-link results unavailable"
    )
    try expect(
        resolver.rowState(
            originIDs: [sourceAOriginID, sourceBOriginID],
            primaryBookURL: "https://books.example.invalid/a",
            addingIDs: [sourceBOriginID],
            addedIDs: [],
            isOnShelf: false
        ) == .adding,
        "Home search row add state should show progress when any origin is adding"
    )
    try expect(
        resolver.rowState(
            originIDs: [sourceAOriginID, sourceBOriginID],
            primaryBookURL: "https://books.example.invalid/a",
            addingIDs: [],
            addedIDs: [sourceBOriginID],
            isOnShelf: false
        ) == .added,
        "Home search row add state should show completion when any origin was added"
    )
    try expect(
        resolver.rowState(
            originIDs: [sourceAOriginID, sourceBOriginID],
            primaryBookURL: "https://books.example.invalid/a",
            addingIDs: [],
            addedIDs: [],
            isOnShelf: true
        ) == .added,
        "Home search row add state should reflect Android bookshelf key containment"
    )
    try expect(
        resolver.rowState(
            originIDs: [sourceAOriginID, sourceBOriginID],
            primaryBookURL: nil,
            addingIDs: [sourceBOriginID],
            addedIDs: [sourceBOriginID],
            isOnShelf: true
        ) == .unavailable,
        "Home search row add state should keep primary missing-link results unavailable"
    )

    let pagination = HomeBookSearchPaginationStateResolver()
    try expect(
        pagination.nextPage(
            loadedPage: 1,
            hasMoreResults: true,
            isSearching: false,
            searchedQuery: "  斗罗  "
        ) == 2,
        "Home search pagination should request the next Android-style search page"
    )
    try expect(
        pagination.nextPage(
            loadedPage: 1,
            hasMoreResults: true,
            isSearching: true,
            searchedQuery: "斗罗"
        ) == nil,
        "Home search pagination should not start another page while searching"
    )
    try expect(
        pagination.nextPage(
            loadedPage: 1,
            hasMoreResults: false,
            isSearching: false,
            searchedQuery: "斗罗"
        ) == nil,
        "Home search pagination should stop when the latest page has no results"
    )
    try expect(
        pagination.nextPage(
            loadedPage: 1,
            hasMoreResults: true,
            isSearching: false,
            searchedQuery: " "
        ) == nil,
        "Home search pagination should require a non-empty query"
    )

    let stopState = HomeBookSearchStopStateResolver()
    try expect(stopState.canStop(isSearching: true), "Home search should allow manual stop while searching")
    try expect(!stopState.canStop(isSearching: false), "Home search should not expose manual stop when idle")
    try expect(
        stopState.showsStoppedEmptyState(
            wasSearchStopped: true,
            isSearching: false,
            resultCount: 0
        ),
        "Home search should show a stopped empty state after manual stop without results"
    )
    try expect(
        !stopState.showsStoppedEmptyState(
            wasSearchStopped: true,
            isSearching: false,
            resultCount: 1
        ),
        "Home search should keep showing retained results after manual stop"
    )

    let historySelection = HomeBookSearchHistorySelectionResolver()
    try expect(
        historySelection.action(
            currentQuery: "剑来",
            historyKeyword: "剑来",
            hasShelfBookNamedKeyword: true
        ) == .search,
        "Home search history selection should search when the same keyword is tapped"
    )
    try expect(
        historySelection.action(
            currentQuery: " ",
            historyKeyword: "剑来",
            hasShelfBookNamedKeyword: false
        ) == .search,
        "Home search history selection should search when no same-name shelf book exists"
    )
    try expect(
        historySelection.action(
            currentQuery: "斗罗",
            historyKeyword: "剑来",
            hasShelfBookNamedKeyword: true
        ) == .fillOnly,
        "Home search history selection should only fill keyword when a same-name shelf book exists"
    )

    let groupScope = HomeBookSearchSourceScope(groups: ["primary，featured", "novel"])
    try expect(groupScope.kind == .groups, "Home search group scope kind mismatch")
    try expect(groupScope.groups == ["primary", "featured", "novel"], "Home search group scope parsing mismatch")
    try expect(groupScope.sourceName == "primary、featured、novel", "Home search group scope display mismatch")
    try expect(groupScope.searchesEnabledOnly, "Home search group scope should search enabled sources only")

    let matchingGroupRecord = CompatibilityRepository.StoredBookSource(
        storageID: "group-source",
        source: BookSourceEnvelope(raw: [
            "bookSourceName": .string("Group Source"),
            "bookSourceUrl": .string("https://group-source.example.invalid/source"),
            "bookSourceGroup": .string("archive,featured，audio")
        ])
    )
    let otherGroupRecord = CompatibilityRepository.StoredBookSource(
        storageID: "other-source",
        source: BookSourceEnvelope(raw: [
            "bookSourceName": .string("Other Source"),
            "bookSourceUrl": .string("https://other-source.example.invalid/source"),
            "bookSourceGroup": .string("other")
        ])
    )
    try expect(groupScope.matches(matchingGroupRecord), "Home search group scope should match Android comma-separated groups")
    try expect(!groupScope.matches(otherGroupRecord), "Home search group scope should skip sources outside selected groups")

    let sourceScope = HomeBookSearchSourceScope(
        sourceID: "https://disabled-source.example.invalid/source",
        sourceName: "Disabled Source"
    )
    let disabledSourceRecord = CompatibilityRepository.StoredBookSource(
        storageID: "disabled-source",
        source: BookSourceEnvelope(raw: [
            "bookSourceName": .string("Disabled Source"),
            "bookSourceUrl": .string("https://disabled-source.example.invalid/source"),
            "bookSourceGroup": .string("featured"),
            "enabled": .bool(false)
        ])
    )
    try expect(!sourceScope.searchesEnabledOnly, "Home search source scope should allow explicitly selected disabled sources")
    try expect(sourceScope.matches(disabledSourceRecord), "Home search source scope should match explicit source URL")
}

func testFullBackupFileSetRoundTrip() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())

    let source = try BookSourceEnvelope(data: fixtureData("book-source.seed"))
    let tts = try TtsEngineConfig(data: fixtureData("tts-engine.seed"))
    let rules = try JSONDecoder().decode([ReplaceRule].self, from: fixtureData("replace-rules.seed"))
    _ = try repository.saveBookSource(source)
    _ = try repository.saveTtsEngine(tts)
    _ = try repository.saveReplaceRules(rules)
    try repository.saveBookshelfGroup(BookshelfGroup(id: "default", name: "Default"))
    try repository.saveShelfBook(ShelfBook(
        id: "book-1",
        title: "Synthetic Shelf Book",
        author: "Fixture Author",
        sourceID: source.sourceURL,
        sourceName: source.name,
        bookURL: "https://book.example.invalid/1",
        groupID: "default",
        isPinned: true,
        customOrder: 0,
        latestChapterTitle: "Chapter 1",
        updatedAt: "2026-07-03T00:00:00Z",
        lastReadAt: "2026-07-03T00:10:00Z"
    ))
    _ = try repository.saveReaderAppearance(ReaderAppearanceEnvelope(raw: [
        "id": .string("theme-1"),
        "kind": .string("theme"),
        "name": .string("Synthetic Theme"),
        "backgroundColor": .string("#ffffff"),
        "unknownCompatibilityField": .bool(true)
    ], kind: .theme))
    _ = try repository.saveLocalBook(LocalBookDocument(
        title: "Synthetic Local Book",
        author: "Fixture Author",
        format: .txt,
        chapters: [
            LocalBookChapter(
                title: "第1章 开始",
                content: SourceChapterContent(text: "Synthetic local content."),
                order: 0
            )
        ]
    ))
    _ = try repository.saveSubscriptionSource(SubscriptionSourceEnvelope(raw: [
        "id": .string("subscription.synthetic"),
        "name": .string("Synthetic Feed"),
        "url": .string("https://subscription.example.invalid/feed"),
        "kind": .string("rss"),
        "enabled": .bool(true)
    ]))
    _ = try repository.saveWebDAVConfig(WebDAVConfig(raw: [
        "id": .string("synthetic-webdav"),
        "name": .string("Synthetic WebDAV"),
        "url": .string("https://webdav.example.invalid/root")
    ]))
    _ = try repository.saveAppSettings(AppSettingsEnvelope.defaultEnvelope())
    _ = try repository.saveReaderBookmark(ReaderBookmarkEnvelope(raw: [
        "time": .number(1720004000000),
        "bookName": .string("Synthetic Shelf Book"),
        "bookAuthor": .string("Fixture Author"),
        "chapterIndex": .number(1),
        "chapterPos": .number(12),
        "chapterName": .string("Chapter 1"),
        "content": .string("synthetic full backup note"),
        "unknownCompatibilityField": .string("preserve-full-bookmark")
    ]))
    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "name": .string("Synthetic Shelf Book"),
        "author": .string("Fixture Author"),
        "durChapterIndex": .number(2),
        "durChapterPos": .number(64),
        "durChapterTime": .number(1720006000000),
        "durChapterTitle": .string("Chapter 2"),
        "unknownCompatibilityField": .string("preserve-full-read-record")
    ]))
    _ = try repository.saveSearchHistory(SearchHistoryEnvelope(raw: .object([
        "keyword": .string("synthetic full keyword"),
        "time": .number(1720007000000),
        "sourceName": .string("Synthetic Source"),
        "unknownCompatibilityField": .string("preserve-full-search-history")
    ])))
    _ = try repository.saveRuleSubscription(RuleSubscriptionEnvelope(raw: [
        "id": .number(33),
        "name": .string("Synthetic Source Subscription"),
        "url": .string("https://subscription.example.invalid/full-sources.json"),
        "type": .number(0),
        "customOrder": .number(6),
        "autoUpdate": .bool(true),
        "update": .number(1720009000000),
        "sourceUrl": .string(source.sourceURL ?? ""),
        "unknownCompatibilityField": .string("preserve-full-source-sub")
    ]))
    _ = try repository.saveRssStar(RssStarEnvelope(raw: [
        "origin": .string("https://rss.example.invalid/full-source"),
        "sort": .string("full"),
        "title": .string("Synthetic Full RSS Star"),
        "starTime": .number(1720009500000),
        "link": .string("https://rss.example.invalid/item/full"),
        "pubDate": .string("2026-07-03T00:00:00Z"),
        "description": .string("synthetic full RSS description"),
        "content": .string("synthetic full RSS content"),
        "image": .string("https://rss.example.invalid/full.jpg"),
        "group": .string("Synthetic Full RSS Group"),
        "variable": .string("{\"token\":\"full\"}"),
        "type": .number(1),
        "durPos": .number(21),
        "unknownCompatibilityField": .string("preserve-full-rss-star")
    ]))
    _ = try repository.saveServerConfig(ServerConfigEnvelope(raw: [
        "id": .number(43),
        "name": .string("Synthetic Full Server"),
        "type": .string("WEBDAV"),
        "config": .string("{\"url\":\"https://webdav.example.invalid/full\",\"username\":\"synthetic-user\",\"password\":\"\"}"),
        "sortNumber": .number(9),
        "unknownCompatibilityField": .string("preserve-full-server")
    ]))
    _ = try repository.saveDirectLinkUploadRule(DirectLinkUploadRuleEnvelope(raw: [
        "uploadUrl": .string("https://upload.example.invalid/full"),
        "downloadUrlRule": .string("$.download"),
        "summary": .string("Synthetic Full direct link upload"),
        "compress": .bool(true),
        "unknownCompatibilityField": .string("preserve-full-direct-link")
    ]))
    _ = try repository.saveCoverRule(CoverRuleEnvelope(raw: [
        "enable": .bool(true),
        "searchUrl": .string("https://cover.example.invalid/full?name={{name}}"),
        "coverRule": .string("$.cover"),
        "header": .string("User-Agent: Synthetic"),
        "unknownCompatibilityField": .string("preserve-full-cover-rule")
    ]))
    let fullConfigXMLData = """
    <?xml version='1.0' encoding='utf-8' standalone='yes' ?>
    <map>
      <string name="launcherIcon">full</string>
      <boolean name="hideNavigationBar" value="false" />
    </map>
    """.data(using: .utf8)!
    let fullVideoConfigXMLData = """
    <?xml version='1.0' encoding='utf-8' standalone='yes' ?>
    <map>
      <float name="playbackRate" value="1.25" />
    </map>
    """.data(using: .utf8)!
    try repository.saveAndroidPreferenceFile(
        AndroidPreferenceFileEnvelope(fileName: AndroidBackupFileName.configXML, data: fullConfigXMLData)
    )
    try repository.saveAndroidPreferenceFile(
        AndroidPreferenceFileEnvelope(fileName: AndroidBackupFileName.videoConfigXML, data: fullVideoConfigXMLData)
    )
    _ = try repository.saveKeyboardAssist(KeyboardAssistEnvelope(raw: [
        "type": .number(2),
        "key": .string("ArrowRight"),
        "value": .string("synthetic full assist"),
        "serialNo": .number(5),
        "unknownCompatibilityField": .string("preserve-full-keyboard-assist")
    ]))
    _ = try repository.saveTextTocRule(TextTocRuleEnvelope(raw: [
        "id": .number(19),
        "name": .string("Synthetic TXT TOC"),
        "rule": .string("^(Part\\s+\\d+)$"),
        "example": .string("Part 1"),
        "serialNumber": .number(4),
        "enable": .bool(true),
        "unknownCompatibilityField": .string("preserve-full-txt-toc")
    ]))
    _ = try repository.saveDictionaryRule(DictionaryRuleEnvelope(raw: [
        "name": .string("Synthetic Dictionary"),
        "urlRule": .string("https://dict.example.invalid/full?word={{word}}"),
        "showRule": .string("$.definition"),
        "sortNumber": .number(7),
        "enabled": .bool(true),
        "unknownCompatibilityField": .string("preserve-full-dict-rule")
    ]))

    let fileSet = try repository.exportBackupFileSet(id: "full")
    let report = fileSet.migrationReport()
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.bookshelf), "Full backup missing bookshelf file")
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.bookmark), "Full backup missing bookmark file")
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.readRecord), "Full backup missing readRecord file")
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.searchHistory), "Full backup missing searchHistory file")
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.sourceSub), "Full backup missing sourceSub file")
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.rssStar), "Full backup missing rssStar file")
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.servers), "Full backup missing servers file")
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.directLinkUploadRule), "Full backup missing directLinkUploadRule file")
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.coverRule), "Full backup missing coverRule file")
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.configXML), "Full backup missing config XML file")
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.videoConfigXML), "Full backup missing video config XML file")
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.keyboardAssists), "Full backup missing keyboardAssists file")
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.txtTocRule), "Full backup missing txtTocRule file")
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.dictRule), "Full backup missing dictRule file")
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.readerAppearance), "Full backup missing appearance file")
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.localBook), "Full backup missing local book file")
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.subscriptionSource), "Full backup missing subscription file")
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.webDAV), "Full backup missing WebDAV file")
    try expect(fileSet.fileNames.contains(AndroidBackupFileName.appSettings), "Full backup missing settings file")
    try expect(report.importedBookshelfGroupCount == 1, "Full backup report group count mismatch")
    try expect(report.importedShelfBookCount == 1, "Full backup report shelf book count mismatch")
    try expect(report.importedBookmarkCount == 1, "Full backup report bookmark count mismatch")
    try expect(report.importedReadProgressCount == 1, "Full backup report readRecord count mismatch")
    try expect(report.importedSearchHistoryCount == 1, "Full backup report searchHistory count mismatch")
    try expect(report.importedRuleSubscriptionCount == 1, "Full backup report sourceSub count mismatch")
    try expect(report.importedRssStarCount == 1, "Full backup report rssStar count mismatch")
    try expect(report.importedServerConfigCount == 1, "Full backup report servers count mismatch")
    try expect(report.importedDirectLinkUploadRuleCount == 1, "Full backup report directLinkUploadRule count mismatch")
    try expect(report.importedCoverRuleCount == 1, "Full backup report coverRule count mismatch")
    try expect(report.importedAndroidPreferenceFileCount == 2, "Full backup report preference file count mismatch")
    try expect(report.importedAndroidPreferenceEntryCount == 3, "Full backup report preference entry count mismatch")
    try expect(report.importedKeyboardAssistCount == 1, "Full backup report keyboardAssists count mismatch")
    try expect(report.importedTextTocRuleCount == 1, "Full backup report txtTocRule count mismatch")
    try expect(report.importedDictionaryRuleCount == 1, "Full backup report dictRule count mismatch")
    try expect(report.importedReaderAppearanceCount == 1, "Full backup report appearance count mismatch")
    try expect(report.importedLocalBookCount == 1, "Full backup report local book count mismatch")
    try expect(report.importedSubscriptionSourceCount == 1, "Full backup report subscription count mismatch")
    try expect(report.importedWebDAVConfigCount == 1, "Full backup report WebDAV count mismatch")
    try expect(report.importedSettingsCount == 1, "Full backup report settings count mismatch")

    let zipData = try fileSet.zipData()
    let unzipped = try AndroidBackupFileSet(zipData: zipData)
    let secondPath = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: secondPath) }
    let secondRepository = try CompatibilityRepository(queue: CompatibilityDatabase(path: secondPath).openQueue())
    _ = try secondRepository.importBackupFileSet(unzipped, id: "full")

    let restoredShelfBooks = try secondRepository.shelfBooks()
    let restoredBookmarks = try secondRepository.readerBookmarks(bookTitle: "Synthetic Shelf Book")
    let restoredProgress = try secondRepository.readerProgressRecords(bookTitle: "Synthetic Shelf Book")
    let restoredSearchHistories = try secondRepository.searchHistoryEntries(keyword: "synthetic full keyword")
    let restoredRuleSubscriptions = try secondRepository.ruleSubscriptions(type: 0)
    let restoredRssStars = try secondRepository.rssStars(origin: "https://rss.example.invalid/full-source")
    let restoredServerConfigs = try secondRepository.serverConfigs(type: "WEBDAV")
    let restoredDirectLinkUploadRules = try secondRepository.directLinkUploadRules()
    let restoredCoverRules = try secondRepository.coverRules(enabledOnly: true)
    let restoredPreferenceFiles = try secondRepository.androidPreferenceFiles()
    let restoredKeyboardAssists = try secondRepository.keyboardAssists(type: 2)
    let restoredTextTocRules = try secondRepository.textTocRules(enabledOnly: true)
    let restoredDictionaryRules = try secondRepository.dictionaryRules(enabledOnly: true)
    let restoredAppearances = try secondRepository.readerAppearances()
    let restoredLocalBooks = try secondRepository.localBooks()
    let restoredSubscriptions = try secondRepository.subscriptionSources()
    let restoredWebDAVConfigs = try secondRepository.webDAVConfigs()
    let restoredSettings = try secondRepository.appSettings()

    try expect(restoredShelfBooks.count == 1, "Full backup shelf books did not restore")
    try expect(restoredBookmarks.count == 1, "Full backup bookmarks did not restore")
    try expect(
        restoredBookmarks.first?.raw["unknownCompatibilityField"] == .string("preserve-full-bookmark"),
        "Full backup bookmark raw JSON changed"
    )
    try expect(restoredProgress.count == 1, "Full backup readRecord did not restore")
    try expect(
        restoredProgress.first?.raw["unknownCompatibilityField"] == .string("preserve-full-read-record"),
        "Full backup readRecord raw JSON changed"
    )
    try expect(restoredSearchHistories.count == 1, "Full backup searchHistory did not restore")
    try expect(
        restoredSearchHistories.first?.raw.objectValue?["unknownCompatibilityField"] == .string("preserve-full-search-history"),
        "Full backup searchHistory raw JSON changed"
    )
    try expect(restoredRuleSubscriptions.count == 1, "Full backup sourceSub did not restore")
    try expect(
        restoredRuleSubscriptions.first?.raw["unknownCompatibilityField"] == .string("preserve-full-source-sub"),
        "Full backup sourceSub raw JSON changed"
    )
    try expect(restoredRssStars.count == 1, "Full backup rssStar did not restore")
    try expect(
        restoredRssStars.first?.raw["unknownCompatibilityField"] == .string("preserve-full-rss-star"),
        "Full backup rssStar raw JSON changed"
    )
    try expect(restoredServerConfigs.count == 1, "Full backup servers did not restore")
    try expect(
        restoredServerConfigs.first?.raw["unknownCompatibilityField"] == .string("preserve-full-server"),
        "Full backup servers raw JSON changed"
    )
    try expect(restoredDirectLinkUploadRules.count == 1, "Full backup directLinkUploadRule did not restore")
    try expect(
        restoredDirectLinkUploadRules.first?.raw["unknownCompatibilityField"] == .string("preserve-full-direct-link"),
        "Full backup directLinkUploadRule raw JSON changed"
    )
    try expect(restoredCoverRules.count == 1, "Full backup coverRule did not restore")
    try expect(
        restoredCoverRules.first?.raw["unknownCompatibilityField"] == .string("preserve-full-cover-rule"),
        "Full backup coverRule raw JSON changed"
    )
    try expect(restoredPreferenceFiles.count == 2, "Full backup preference files did not restore")
    try expect(
        restoredPreferenceFiles.first { $0.fileName == AndroidBackupFileName.configXML }?.exportedData() == fullConfigXMLData,
        "Full backup config XML changed"
    )
    try expect(
        restoredPreferenceFiles.first { $0.fileName == AndroidBackupFileName.videoConfigXML }?.exportedData() == fullVideoConfigXMLData,
        "Full backup video config XML changed"
    )
    try expect(restoredKeyboardAssists.count == 1, "Full backup keyboardAssists did not restore")
    try expect(
        restoredKeyboardAssists.first?.raw["unknownCompatibilityField"] == .string("preserve-full-keyboard-assist"),
        "Full backup keyboardAssists raw JSON changed"
    )
    try expect(restoredTextTocRules.count == 1, "Full backup txtTocRule did not restore")
    try expect(
        restoredTextTocRules.first?.raw["unknownCompatibilityField"] == .string("preserve-full-txt-toc"),
        "Full backup txtTocRule raw JSON changed"
    )
    try expect(restoredDictionaryRules.count == 1, "Full backup dictRule did not restore")
    try expect(
        restoredDictionaryRules.first?.raw["unknownCompatibilityField"] == .string("preserve-full-dict-rule"),
        "Full backup dictRule raw JSON changed"
    )
    try expect(restoredAppearances.count == 1, "Full backup appearance did not restore")
    try expect(restoredLocalBooks.count == 1, "Full backup local book did not restore")
    try expect(restoredSubscriptions.count == 1, "Full backup subscription did not restore")
    try expect(restoredWebDAVConfigs.count == 1, "Full backup WebDAV did not restore")
    try expect(restoredSettings?.catalog.items.count == AppSettingsCatalog.defaultItems.count, "Full backup settings did not restore")
}

func testComplianceAndReleaseArtifacts() throws {
    let catalog = ReadComplianceCatalog()
    try expect(
        Set(catalog.resources.map(\.kind)) == Set(ReadComplianceResourceKind.allCases),
        "Compliance catalog should include all resource kinds"
    )
    try expect(
        catalog.resource(.disclaimer)?.summary.localizedCaseInsensitiveContains("不提供内容源") == true,
        "Compliance disclaimer should state content-source boundary"
    )
    try expect(
        catalog.resource(.copyrightComplaint)?.title.localizedCaseInsensitiveContains("版权") == true,
        "Compliance catalog should include copyright complaint resource"
    )

    let requiredFiles = [
        "docs/compliance/disclaimer.md",
        "docs/compliance/copyright-contact.md",
        "docs/compliance/app-review-notes.md",
        "docs/compliance/privacy-policy.md",
        "docs/release/testflight-checklist.md",
        "docs/release/final-acceptance-audit.md"
    ]
    for file in requiredFiles {
        try expect(FileManager.default.fileExists(atPath: file), "Missing release/compliance artifact: \(file)")
    }
}

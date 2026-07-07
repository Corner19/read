import Foundation
import ReadCompatibility
import ReadPurify
import ReadSourceEngine
import ReadSpeech

public enum CompatibilityImportKind: String, Codable, Equatable, Sendable {
    case bookSources
    case ttsEngines
    case replaceRules
    case androidBackupEnvelope
    case androidBackupFileSet
}

public enum CompatibilityImportRouterError: LocalizedError, Equatable, Sendable {
    case unsupportedFile(String?)
    case invalidJSON(String?)
    case ambiguousJSON(String?)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFile(let fileName):
            if let fileName {
                return "暂不支持导入该文件：\(fileName)。"
            }
            return "暂不支持导入该文件。"
        case .invalidJSON(let fileName):
            let prefix = fileName.map { "\($0) " } ?? ""
            return "\(prefix)不是完整或有效的 JSON，可能下载、复制或分享过程中被截断。"
        case .ambiguousJSON(let fileName):
            let prefix = fileName.map { "\($0) " } ?? ""
            return "\(prefix)不是可识别的书源、TTS、净化规则或 Android 备份。"
        }
    }
}

public struct CompatibilityImportResult: Codable, Equatable, Sendable {
    public var kind: CompatibilityImportKind
    public var fileName: String?
    public var report: MigrationReport

    public init(kind: CompatibilityImportKind, fileName: String?, report: MigrationReport) {
        self.kind = kind
        self.fileName = fileName
        self.report = report
    }
}

public enum CompatibilityImportStrategy: String, CaseIterable, Codable, Equatable, Identifiable, Sendable {
    case overwrite
    case merge
    case skip
    case keepBoth

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .overwrite:
            return "覆盖"
        case .merge:
            return "合并"
        case .skip:
            return "跳过"
        case .keepBoth:
            return "保留两份"
        }
    }
}

public struct CompatibilityImportAssetPreview: Codable, Equatable, Identifiable, Sendable {
    public var id: String { label }
    public var label: String
    public var incomingCount: Int
    public var existingCount: Int
    public var createCount: Int
    public var conflictCount: Int

    public init(
        label: String,
        incomingCount: Int,
        existingCount: Int,
        createCount: Int,
        conflictCount: Int
    ) {
        self.label = label
        self.incomingCount = incomingCount
        self.existingCount = existingCount
        self.createCount = createCount
        self.conflictCount = conflictCount
    }
}

public struct CompatibilityImportAssetDetail: Codable, Equatable, Identifiable, Sendable {
    public enum Resolution: String, Codable, Equatable, Sendable {
        case create
        case overwrite
    }

    public var id: String { "\(assetLabel):\(assetID)" }
    public var assetLabel: String
    public var assetID: String
    public var displayName: String
    public var resolution: Resolution

    public init(
        assetLabel: String,
        assetID: String,
        displayName: String,
        resolution: Resolution
    ) {
        self.assetLabel = assetLabel
        self.assetID = assetID
        self.displayName = displayName
        self.resolution = resolution
    }
}

public struct CompatibilityImportPreview: Codable, Equatable, Sendable {
    public var kind: CompatibilityImportKind
    public var fileName: String?
    public var report: MigrationReport
    public var assets: [CompatibilityImportAssetPreview]
    public var details: [CompatibilityImportAssetDetail]

    public init(
        kind: CompatibilityImportKind,
        fileName: String?,
        report: MigrationReport,
        assets: [CompatibilityImportAssetPreview],
        details: [CompatibilityImportAssetDetail] = []
    ) {
        self.kind = kind
        self.fileName = fileName
        self.report = report
        self.assets = assets
        self.details = details
    }

    public var conflictCount: Int {
        assets.reduce(0) { $0 + $1.conflictCount }
    }

    public var incomingCount: Int {
        assets.reduce(0) { $0 + $1.incomingCount }
    }

    public var hasConflicts: Bool {
        conflictCount > 0
    }
}

private enum CompatibilityImportPayload {
    case bookSources([BookSourceEnvelope], recoveredFromTruncatedJSON: Bool)
    case ttsEngines([TtsEngineConfig])
    case replaceRules([ReplaceRule])
    case androidBackupEnvelope(AndroidBackupEnvelope)
    case androidBackupFileSet(AndroidBackupFileSet)
}

private struct CompatibilityCoreAssets {
    var bookSources: [BookSourceEnvelope]
    var ttsEngines: [TtsEngineConfig]
    var replaceRules: [ReplaceRule]
    var diffReport: DiffReport

    init(
        bookSources: [BookSourceEnvelope] = [],
        ttsEngines: [TtsEngineConfig] = [],
        replaceRules: [ReplaceRule] = [],
        diffReport: DiffReport = DiffReport()
    ) {
        self.bookSources = bookSources
        self.ttsEngines = ttsEngines
        self.replaceRules = replaceRules
        self.diffReport = diffReport
    }
}

private struct CompatibilityCoreAssetCounts: Equatable, Sendable {
    var bookSources: Int = 0
    var ttsEngines: Int = 0
    var replaceRules: Int = 0
}

public struct CompatibilityImportRouter: Sendable {
    private let repository: CompatibilityRepository

    public init(repository: CompatibilityRepository) {
        self.repository = repository
    }

    @discardableResult
    public func importData(
        _ data: Data,
        fileName: String? = nil,
        strategy: CompatibilityImportStrategy = .overwrite
    ) throws -> CompatibilityImportResult {
        try importPayload(try routedPayload(data, fileName: fileName), fileName: fileName, strategy: strategy)
    }

    public func previewData(_ data: Data, fileName: String? = nil) throws -> CompatibilityImportPreview {
        let payload = try routedPayload(data, fileName: fileName)
        let assets = try coreAssets(for: payload)
        return CompatibilityImportPreview(
            kind: kind(of: payload),
            fileName: fileName,
            report: try report(for: payload, fileName: fileName),
            assets: try previewRows(for: assets),
            details: try previewDetails(for: assets)
        )
    }

    private func routedPayload(_ data: Data, fileName: String?) throws -> CompatibilityImportPayload {
        if shouldTreatAsZip(fileName: fileName), let fileSet = try? AndroidBackupFileSet(zipData: data) {
            return .androidBackupFileSet(fileSet)
        }

        if let payload = try routeByFileName(data, fileName: fileName) {
            return payload
        }

        let root: JSONValue
        do {
            root = try decodeRoot(data, fileName: fileName)
        } catch CompatibilityImportRouterError.invalidJSON(_) {
            if let collection = try? BookSourceCollection(data: data), !collection.sources.isEmpty {
                return .bookSources(
                    collection.sources,
                    recoveredFromTruncatedJSON: collection.recoveredFromTruncatedJSON
                )
            }
            throw CompatibilityImportRouterError.invalidJSON(fileName)
        }

        if let payload = try routeByContent(root, data: data, fileName: fileName) {
            return payload
        }
        throw CompatibilityImportRouterError.ambiguousJSON(fileName)
    }

    private func routeByFileName(_ data: Data, fileName: String?) throws -> CompatibilityImportPayload? {
        switch normalizedFileName(fileName) {
        case AndroidBackupFileName.bookSource.lowercased():
            let collection = try BookSourceCollection(data: data)
            return .bookSources(
                collection.sources,
                recoveredFromTruncatedJSON: collection.recoveredFromTruncatedJSON
            )

        case AndroidBackupFileName.httpTTS.lowercased():
            let engines = try decodeObjects(data).map(TtsEngineConfig.init(raw:))
            return .ttsEngines(engines)

        case AndroidBackupFileName.replaceRule.lowercased():
            let rules = try decodeReplaceRules(data, fileName: fileName)
            return .replaceRules(rules)

        default:
            return nil
        }
    }

    private func routeByContent(
        _ root: JSONValue,
        data: Data,
        fileName: String?
    ) throws -> CompatibilityImportPayload? {
        if case .object(let object) = root, looksLikeBackupEnvelope(object) {
            let backup = try AndroidBackupEnvelope(data: data)
            return .androidBackupEnvelope(backup)
        }

        if let collection = try? BookSourceCollection(data: data), !collection.sources.isEmpty {
            return .bookSources(
                collection.sources,
                recoveredFromTruncatedJSON: collection.recoveredFromTruncatedJSON
            )
        }

        let objects = objectArray(from: root)
        guard !objects.isEmpty else {
            return nil
        }

        if objects.allSatisfy(looksLikeTtsEngine) {
            let engines = objects.map(TtsEngineConfig.init(raw:))
            return .ttsEngines(engines)
        }

        if objects.allSatisfy(looksLikeReplaceRule) {
            let rules = objects.map(ReplaceRule.init(raw:))
            return .replaceRules(rules)
        }

        return nil
    }

    private func importPayload(
        _ payload: CompatibilityImportPayload,
        fileName: String?,
        strategy: CompatibilityImportStrategy
    ) throws -> CompatibilityImportResult {
        if strategy == .skip {
            return CompatibilityImportResult(
                kind: kind(of: payload),
                fileName: fileName,
                report: try skippedReport(for: payload, fileName: fileName)
            )
        }

        let coreAssets = try coreAssets(for: payload)
        let preparedAssets = try prepare(coreAssets, strategy: strategy)

        switch payload {
        case .bookSources:
            var diffReport = preparedAssets.diffReport
            let counts = try saveCoreAssets(preparedAssets, strategy: strategy, diffReport: &diffReport)
            return result(
                kind: .bookSources,
                fileName: fileName,
                bookSources: counts.bookSources,
                diffReport: diffReport
            )

        case .ttsEngines:
            var diffReport = preparedAssets.diffReport
            let counts = try saveCoreAssets(preparedAssets, strategy: strategy, diffReport: &diffReport)
            return result(
                kind: .ttsEngines,
                fileName: fileName,
                ttsEngines: counts.ttsEngines,
                diffReport: diffReport
            )

        case .replaceRules:
            var diffReport = preparedAssets.diffReport
            let counts = try saveCoreAssets(preparedAssets, strategy: strategy, diffReport: &diffReport)
            return result(
                kind: .replaceRules,
                fileName: fileName,
                replaceRules: counts.replaceRules,
                diffReport: diffReport
            )

        case .androidBackupEnvelope(let backup):
            if strategy == .keepBoth {
                let strippedBackup = try backupByReplacingCoreAssets(backup, with: CompatibilityCoreAssets())
                var report = try repository.importBackup(
                    strippedBackup,
                    id: importID(fileName: fileName, fallback: "envelope")
                )
                _ = try repository.saveAndroidBackup(backup, id: importID(fileName: fileName, fallback: "envelope"))
                var diffReport = DiffReport()
                let counts = try saveCoreAssets(coreAssets, strategy: .keepBoth, diffReport: &diffReport)
                report.importedBookSourceCount = counts.bookSources
                report.importedTtsEngineCount = counts.ttsEngines
                report.importedReplaceRuleCount = counts.replaceRules
                report.diffReport = diffReport
                return CompatibilityImportResult(kind: .androidBackupEnvelope, fileName: fileName, report: report)
            }

            let preparedBackup = try backupByReplacingCoreAssets(backup, with: preparedAssets)
            var report = try repository.importBackup(
                preparedBackup,
                id: importID(fileName: fileName, fallback: "envelope")
            )
            report.diffReport = preparedAssets.diffReport
            return CompatibilityImportResult(kind: .androidBackupEnvelope, fileName: fileName, report: report)

        case .androidBackupFileSet(let fileSet):
            if strategy == .keepBoth {
                let strippedFileSet = try fileSetByReplacingCoreAssets(fileSet, with: CompatibilityCoreAssets())
                var report = try repository.importBackupFileSet(
                    strippedFileSet,
                    id: importID(fileName: fileName, fallback: "zip")
                )
                try repository.saveAndroidBackupFileSet(fileSet, id: importID(fileName: fileName, fallback: "zip"))
                _ = try repository.saveAndroidBackup(
                    try fileSet.envelope(),
                    id: importID(fileName: fileName, fallback: "zip")
                )
                var diffReport = DiffReport()
                let counts = try saveCoreAssets(coreAssets, strategy: .keepBoth, diffReport: &diffReport)
                report.importedBookSourceCount = counts.bookSources
                report.importedTtsEngineCount = counts.ttsEngines
                report.importedReplaceRuleCount = counts.replaceRules
                report.diffReport = diffReport
                return CompatibilityImportResult(kind: .androidBackupFileSet, fileName: fileName, report: report)
            }

            let preparedFileSet = try fileSetByReplacingCoreAssets(fileSet, with: preparedAssets)
            var report = try repository.importBackupFileSet(
                preparedFileSet,
                id: importID(fileName: fileName, fallback: "zip")
            )
            report.diffReport = preparedAssets.diffReport
            return CompatibilityImportResult(kind: .androidBackupFileSet, fileName: fileName, report: report)
        }
    }

    private func kind(of payload: CompatibilityImportPayload) -> CompatibilityImportKind {
        switch payload {
        case .bookSources:
            return .bookSources
        case .ttsEngines:
            return .ttsEngines
        case .replaceRules:
            return .replaceRules
        case .androidBackupEnvelope:
            return .androidBackupEnvelope
        case .androidBackupFileSet:
            return .androidBackupFileSet
        }
    }

    private func report(for payload: CompatibilityImportPayload, fileName: String?) throws -> MigrationReport {
        switch payload {
        case .bookSources(let sources, let recoveredFromTruncatedJSON):
            return migrationReport(
                fileName: fileName,
                bookSources: sources.count,
                diffReport: truncatedRecoveryDiffReport(
                    recoveredFromTruncatedJSON: recoveredFromTruncatedJSON
                )
            )
        case .ttsEngines(let engines):
            return migrationReport(fileName: fileName, ttsEngines: engines.count)
        case .replaceRules(let rules):
            return migrationReport(fileName: fileName, replaceRules: rules.count)
        case .androidBackupEnvelope(let backup):
            return backup.migrationReport()
        case .androidBackupFileSet(let fileSet):
            return fileSet.migrationReport()
        }
    }

    private func coreAssets(for payload: CompatibilityImportPayload) throws -> CompatibilityCoreAssets {
        switch payload {
        case .bookSources(let sources, let recoveredFromTruncatedJSON):
            return CompatibilityCoreAssets(
                bookSources: sources,
                diffReport: truncatedRecoveryDiffReport(
                    recoveredFromTruncatedJSON: recoveredFromTruncatedJSON
                )
            )
        case .ttsEngines(let engines):
            return CompatibilityCoreAssets(ttsEngines: engines)
        case .replaceRules(let rules):
            return CompatibilityCoreAssets(replaceRules: rules)
        case .androidBackupEnvelope(let backup):
            return CompatibilityCoreAssets(
                bookSources: backup.bookSources,
                ttsEngines: backup.ttsEngines,
                replaceRules: backup.replaceRules
            )
        case .androidBackupFileSet(let fileSet):
            return CompatibilityCoreAssets(
                bookSources: try fileSet.bookSources(),
                ttsEngines: try fileSet.ttsEngines(),
                replaceRules: try fileSet.replaceRules()
            )
        }
    }

    private func previewRows(for assets: CompatibilityCoreAssets) throws -> [CompatibilityImportAssetPreview] {
        [
            try previewRow(
                label: "Book Sources",
                ids: assets.bookSources.map(bookSourceID),
                exists: { try repository.bookSource(id: $0) != nil }
            ),
            try previewRow(
                label: "TTS Engines",
                ids: assets.ttsEngines.map(ttsEngineID),
                exists: { try repository.ttsEngine(id: $0) != nil }
            ),
            try previewRow(
                label: "Replace Rules",
                ids: assets.replaceRules.map(replaceRuleID),
                exists: { try repository.replaceRule(id: $0) != nil }
            )
        ].filter { $0.incomingCount > 0 }
    }

    private func previewDetails(for assets: CompatibilityCoreAssets) throws -> [CompatibilityImportAssetDetail] {
        try previewSourceDetails(assets.bookSources)
            + previewTtsDetails(assets.ttsEngines)
            + previewReplaceRuleDetails(assets.replaceRules)
    }

    private func previewSourceDetails(_ sources: [BookSourceEnvelope]) throws -> [CompatibilityImportAssetDetail] {
        try sources.map { source in
            let id = bookSourceID(source)
            let exists = try repository.bookSource(id: id) != nil
            return CompatibilityImportAssetDetail(
                assetLabel: "Book Sources",
                assetID: id,
                displayName: source.name ?? id,
                resolution: exists ? .overwrite : .create
            )
        }
    }

    private func previewTtsDetails(_ engines: [TtsEngineConfig]) throws -> [CompatibilityImportAssetDetail] {
        try engines.map { engine in
            let id = ttsEngineID(engine)
            let exists = try repository.ttsEngine(id: id) != nil
            return CompatibilityImportAssetDetail(
                assetLabel: "TTS Engines",
                assetID: id,
                displayName: engine.name ?? id,
                resolution: exists ? .overwrite : .create
            )
        }
    }

    private func previewReplaceRuleDetails(_ rules: [ReplaceRule]) throws -> [CompatibilityImportAssetDetail] {
        try rules.map { rule in
            let id = replaceRuleID(rule)
            let exists = try repository.replaceRule(id: id) != nil
            return CompatibilityImportAssetDetail(
                assetLabel: "Replace Rules",
                assetID: id,
                displayName: rule.name ?? id,
                resolution: exists ? .overwrite : .create
            )
        }
    }

    private func previewRow(
        label: String,
        ids: [String],
        exists: (String) throws -> Bool
    ) throws -> CompatibilityImportAssetPreview {
        let conflictCount = try ids.filter(exists).count
        return CompatibilityImportAssetPreview(
            label: label,
            incomingCount: ids.count,
            existingCount: conflictCount,
            createCount: ids.count - conflictCount,
            conflictCount: conflictCount
        )
    }

    private func prepare(
        _ assets: CompatibilityCoreAssets,
        strategy: CompatibilityImportStrategy
    ) throws -> CompatibilityCoreAssets {
        guard strategy == .merge else {
            return assets
        }

        var diffReport = assets.diffReport
        return CompatibilityCoreAssets(
            bookSources: try keepNew(
                assets.bookSources,
                id: bookSourceID,
                pathPrefix: "bookSources",
                exists: { try repository.bookSource(id: $0) != nil },
                diffReport: &diffReport
            ),
            ttsEngines: try keepNew(
                assets.ttsEngines,
                id: ttsEngineID,
                pathPrefix: "ttsEngines",
                exists: { try repository.ttsEngine(id: $0) != nil },
                diffReport: &diffReport
            ),
            replaceRules: try keepNew(
                assets.replaceRules,
                id: replaceRuleID,
                pathPrefix: "replaceRules",
                exists: { try repository.replaceRule(id: $0) != nil },
                diffReport: &diffReport
            ),
            diffReport: diffReport
        )
    }

    private func saveCoreAssets(
        _ assets: CompatibilityCoreAssets,
        strategy: CompatibilityImportStrategy,
        diffReport: inout DiffReport
    ) throws -> CompatibilityCoreAssetCounts {
        var counts = CompatibilityCoreAssetCounts()

        for source in assets.bookSources {
            let canonicalID = bookSourceID(source)
            let storageID = strategy == .keepBoth
                ? try repository.saveBookSourceKeepingBoth(source)
                : try repository.saveBookSource(source)
            if storageID != canonicalID {
                appendKeptBothDiff(pathPrefix: "bookSources", canonicalID: canonicalID, storageID: storageID, to: &diffReport)
            }
            counts.bookSources += 1
        }

        for engine in assets.ttsEngines {
            let canonicalID = ttsEngineID(engine)
            let storageID = strategy == .keepBoth
                ? try repository.saveTtsEngineKeepingBoth(engine)
                : try repository.saveTtsEngine(engine)
            if storageID != canonicalID {
                appendKeptBothDiff(pathPrefix: "ttsEngines", canonicalID: canonicalID, storageID: storageID, to: &diffReport)
            }
            counts.ttsEngines += 1
        }

        for rule in assets.replaceRules {
            let canonicalID = replaceRuleID(rule)
            let storageID = strategy == .keepBoth
                ? try repository.saveReplaceRuleKeepingBoth(rule)
                : try repository.saveReplaceRule(rule)
            if storageID != canonicalID {
                appendKeptBothDiff(pathPrefix: "replaceRules", canonicalID: canonicalID, storageID: storageID, to: &diffReport)
            }
            counts.replaceRules += 1
        }

        return counts
    }

    private func keepNew<T>(
        _ values: [T],
        id: (T) -> String,
        pathPrefix: String,
        exists: (String) throws -> Bool,
        diffReport: inout DiffReport
    ) throws -> [T] {
        try values.filter { value in
            let valueID = id(value)
            if try exists(valueID) {
                diffReport.append(
                    kind: .migration,
                    path: "\(pathPrefix)[\(valueID)]",
                    expected: "import",
                    actual: "skipped existing item during merge"
                )
                return false
            }
            return true
        }
    }

    private func appendKeptBothDiff(
        pathPrefix: String,
        canonicalID: String,
        storageID: String,
        to diffReport: inout DiffReport
    ) {
        diffReport.append(
            kind: .migration,
            path: "\(pathPrefix)[\(canonicalID)]",
            expected: "overwrite existing item",
            actual: "kept both as \(storageID)"
        )
    }

    private func truncatedRecoveryDiffReport(recoveredFromTruncatedJSON: Bool) -> DiffReport {
        guard recoveredFromTruncatedJSON else {
            return DiffReport()
        }
        return DiffReport(entries: [
            DiffEntry(
                kind: .migration,
                path: "bookSources",
                expected: "complete JSON",
                actual: "recovered complete source array prefix and skipped damaged tail"
            )
        ])
    }

    private func skippedReport(for payload: CompatibilityImportPayload, fileName: String?) throws -> MigrationReport {
        let assets = try coreAssets(for: payload)
        var diffReport = assets.diffReport
        appendSkippedDiffs(assets.bookSources.map(bookSourceID), pathPrefix: "bookSources", to: &diffReport)
        appendSkippedDiffs(assets.ttsEngines.map(ttsEngineID), pathPrefix: "ttsEngines", to: &diffReport)
        appendSkippedDiffs(assets.replaceRules.map(replaceRuleID), pathPrefix: "replaceRules", to: &diffReport)
        return MigrationReport(
            importedBookSourceCount: 0,
            importedTtsEngineCount: 0,
            importedReplaceRuleCount: 0,
            preservedTopLevelKeys: [],
            preservedFileNames: fileName.map { [$0] } ?? [],
            blockedReasons: ["import skipped by restore strategy"],
            diffReport: diffReport
        )
    }

    private func appendSkippedDiffs(_ ids: [String], pathPrefix: String, to diffReport: inout DiffReport) {
        for id in ids {
            diffReport.append(
                kind: .migration,
                path: "\(pathPrefix)[\(id)]",
                expected: "import",
                actual: "skipped by restore strategy"
            )
        }
    }

    private func backupByReplacingCoreAssets(
        _ backup: AndroidBackupEnvelope,
        with assets: CompatibilityCoreAssets
    ) throws -> AndroidBackupEnvelope {
        var raw = backup.raw
        raw["bookSources"] = .array(assets.bookSources.map { .object($0.raw) })
        raw["ttsEngines"] = .array(assets.ttsEngines.map { .object($0.raw) })
        raw["replaceRules"] = .array(assets.replaceRules.map { .object($0.raw) })
        return AndroidBackupEnvelope(raw: raw)
    }

    private func fileSetByReplacingCoreAssets(
        _ fileSet: AndroidBackupFileSet,
        with assets: CompatibilityCoreAssets
    ) throws -> AndroidBackupFileSet {
        var files = fileSet.files
        if files[AndroidBackupFileName.bookSource] != nil || !assets.bookSources.isEmpty {
            files[AndroidBackupFileName.bookSource] = try RoundTrip.encodeArray(assets.bookSources.map { .object($0.raw) })
        }
        if files[AndroidBackupFileName.httpTTS] != nil || !assets.ttsEngines.isEmpty {
            files[AndroidBackupFileName.httpTTS] = try RoundTrip.encodeArray(assets.ttsEngines.map { .object($0.raw) })
        }
        if files[AndroidBackupFileName.replaceRule] != nil || !assets.replaceRules.isEmpty {
            files[AndroidBackupFileName.replaceRule] = try RoundTrip.encodeArray(assets.replaceRules.map { .object($0.raw) })
        }
        return AndroidBackupFileSet(files: files)
    }

    private func bookSourceID(_ source: BookSourceEnvelope) -> String {
        source.sourceURL ?? source.name ?? "book-source"
    }

    private func ttsEngineID(_ engine: TtsEngineConfig) -> String {
        engine.id
    }

    private func replaceRuleID(_ rule: ReplaceRule) -> String {
        rule.id
    }

    private func decodeRoot(_ data: Data, fileName: String?) throws -> JSONValue {
        do {
            return try RoundTrip.decodeValue(data)
        } catch {
            throw CompatibilityImportRouterError.invalidJSON(fileName)
        }
    }

    private func decodeObjects(_ data: Data) throws -> [[String: JSONValue]] {
        if let array = try? RoundTrip.decodeArray(data) {
            return array.compactMap(\.objectValue)
        }
        return [try RoundTrip.decodeObject(data)]
    }

    private func decodeReplaceRules(_ data: Data, fileName: String?) throws -> [ReplaceRule] {
        if let rules = try? JSONDecoder().decode([ReplaceRule].self, from: data) {
            return rules
        }
        if let rule = try? JSONDecoder().decode(ReplaceRule.self, from: data) {
            return [rule]
        }
        throw CompatibilityImportRouterError.invalidJSON(fileName)
    }

    private func objectArray(from value: JSONValue) -> [[String: JSONValue]] {
        if let object = value.objectValue {
            return [object]
        }
        return value.arrayValue?.compactMap(\.objectValue) ?? []
    }

    private func shouldTreatAsZip(fileName: String?) -> Bool {
        guard let fileName else {
            return true
        }
        return normalizedFileName(fileName)?.hasSuffix(".zip") == true
    }

    private func normalizedFileName(_ fileName: String?) -> String? {
        fileName?
            .split(separator: "/")
            .last?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private func importID(fileName: String?, fallback: String) -> String {
        let base = normalizedFileName(fileName)?
            .replacingOccurrences(of: ".", with: "-")
            .replacingOccurrences(of: " ", with: "-")
        return base?.isEmpty == false ? base! : fallback
    }

    private func result(
        kind: CompatibilityImportKind,
        fileName: String?,
        bookSources: Int = 0,
        ttsEngines: Int = 0,
        replaceRules: Int = 0,
        diffReport: DiffReport = DiffReport()
    ) -> CompatibilityImportResult {
        CompatibilityImportResult(
            kind: kind,
            fileName: fileName,
            report: migrationReport(
                fileName: fileName,
                bookSources: bookSources,
                ttsEngines: ttsEngines,
                replaceRules: replaceRules,
                diffReport: diffReport
            )
        )
    }

    private func migrationReport(
        fileName: String?,
        bookSources: Int = 0,
        ttsEngines: Int = 0,
        replaceRules: Int = 0,
        diffReport: DiffReport = DiffReport()
    ) -> MigrationReport {
        MigrationReport(
            importedBookSourceCount: bookSources,
            importedTtsEngineCount: ttsEngines,
            importedReplaceRuleCount: replaceRules,
            preservedTopLevelKeys: [],
            preservedFileNames: fileName.map { [$0] } ?? [],
            diffReport: diffReport
        )
    }

    private func looksLikeBackupEnvelope(_ object: [String: JSONValue]) -> Bool {
        if object["backupVersion"] != nil {
            return true
        }
        return [
            "bookSources",
            "bookSource",
            "ttsEngines",
            "httpTTS",
            "replaceRules",
            "replaceRule"
        ].contains { key in
            guard let value = object[key] else {
                return false
            }
            return value.arrayValue != nil || value.objectValue != nil
        }
    }

    private func looksLikeTtsEngine(_ object: [String: JSONValue]) -> Bool {
        object["ttsUrl"] != nil
            || object["requestUrl"] != nil
            || object["requestMethod"] != nil
            || object["voiceName"] != nil
            || object["speechRate"] != nil
            || object["speechPitch"] != nil
            || object["speechVolume"] != nil
    }

    private func looksLikeReplaceRule(_ object: [String: JSONValue]) -> Bool {
        object["replaceSummary"] != nil
            || object["replaceRule"] != nil
            || object["replaceWith"] != nil
            || object["replaceTo"] != nil
            || object["regex"] != nil
            || object["scopeTitle"] != nil
            || object["scopeContent"] != nil
    }
}

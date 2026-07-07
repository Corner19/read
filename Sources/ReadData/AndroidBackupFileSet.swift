import Foundation
import ReadCompatibility
import ReadPurify
import ReadSourceEngine
import ReadSpeech
import ZIPFoundation

public enum AndroidBackupFileName {
    public static let bookSource = "bookSource.json"
    public static let httpTTS = "httpTTS.json"
    public static let replaceRule = "replaceRule.json"
    public static let bookshelf = "bookshelf.json"
    public static let bookmark = "bookmark.json"
    public static let bookGroup = "bookGroup.json"
    public static let rssSources = "rssSources.json"
    public static let rssStar = "rssStar.json"
    public static let readRecord = "readRecord.json"
    public static let searchHistory = "searchHistory.json"
    public static let sourceSub = "sourceSub.json"
    public static let txtTocRule = "txtTocRule.json"
    public static let keyboardAssists = "keyboardAssists.json"
    public static let dictRule = "dictRule.json"
    public static let servers = "servers.json"
    public static let directLinkUploadRule = "directLinkUploadRule.json"
    public static let readConfig = "readConfig.json"
    public static let shareReadConfig = "shareReadConfig.json"
    public static let themeConfig = "themeConfig.json"
    public static let coverRule = "coverRule.json"
    public static let configXML = "config.xml"
    public static let videoConfigXML = "videoConfig.xml"
    public static let readerAppearance = "readerAppearance.json"
    public static let localBook = "localBook.json"
    public static let subscriptionSource = "subscriptionSource.json"
    public static let webDAV = "webDAV.json"
    public static let appSettings = "settings.json"
    public static let imageCache = "imageCache.json"

    public static let coreCompatibility: Set<String> = [
        bookSource,
        httpTTS,
        replaceRule
    ]

    public static let observedAndroidBackupFiles: Set<String> = [
        bookshelf,
        bookmark,
        bookGroup,
        bookSource,
        rssSources,
        rssStar,
        replaceRule,
        readRecord,
        searchHistory,
        sourceSub,
        txtTocRule,
        httpTTS,
        keyboardAssists,
        dictRule,
        servers,
        directLinkUploadRule,
        readConfig,
        shareReadConfig,
        themeConfig,
        coverRule,
        configXML,
        videoConfigXML
    ]

    public static let syntheticCompatibility: Set<String> = [
        readerAppearance,
        localBook,
        subscriptionSource,
        webDAV,
        appSettings,
        imageCache
    ]
}

public enum AndroidBackupFileKind: String, Codable, Equatable, Sendable {
    case coreCompatibility
    case observedAndroid
    case syntheticCompatibility
    case unknown
}

public struct AndroidBackupFileClassification: Codable, Equatable, Sendable {
    public var fileName: String
    public var kind: AndroidBackupFileKind
    public var isParsedByCompatibilityCore: Bool

    public init(
        fileName: String,
        kind: AndroidBackupFileKind,
        isParsedByCompatibilityCore: Bool
    ) {
        self.fileName = fileName
        self.kind = kind
        self.isParsedByCompatibilityCore = isParsedByCompatibilityCore
    }
}

public enum AndroidBackupFileSetError: Error, Equatable, Sendable {
    case invalidZip
    case invalidJSONFile(String)
}

public struct AndroidBackupFileSet: Equatable, Sendable {
    public var files: [String: Data]

    public init(files: [String: Data]) {
        self.files = files
    }

    public init(zipData: Data) throws {
        let archive = try Archive(data: zipData, accessMode: .read)

        var files = [String: Data]()
        for entry in archive where entry.type == .file {
            var data = Data()
            _ = try archive.extract(entry) { chunk in
                data.append(chunk)
            }
            files[entry.path] = data
        }
        self.files = files
    }

    public var fileNames: [String] {
        files.keys.sorted()
    }

    public var fileClassifications: [AndroidBackupFileClassification] {
        fileNames.map { fileName in
            AndroidBackupFileClassification(
                fileName: fileName,
                kind: kind(of: fileName),
                isParsedByCompatibilityCore: Self.isParsedByCompatibilityCore(fileName)
            )
        }
    }

    public var preservedObservedAndroidFileNames: [String] {
        fileClassifications
            .filter { $0.kind == .observedAndroid && !$0.isParsedByCompatibilityCore }
            .map(\.fileName)
    }

    public func bookSources() throws -> [BookSourceEnvelope] {
        try objects(in: AndroidBackupFileName.bookSource).map(BookSourceEnvelope.init(raw:))
    }

    public func ttsEngines() throws -> [TtsEngineConfig] {
        try objects(in: AndroidBackupFileName.httpTTS).map(TtsEngineConfig.init(raw:))
    }

    public func replaceRules() throws -> [ReplaceRule] {
        try objects(in: AndroidBackupFileName.replaceRule).map(ReplaceRule.init(raw:))
    }

    public func bookshelfSnapshot() throws -> BookshelfBackupSnapshot? {
        if let data = files[AndroidBackupFileName.bookshelf],
           let snapshot = try? JSONDecoder().decode(BookshelfBackupSnapshot.self, from: data) {
            return snapshot
        }
        let groups = try androidBookshelfGroups()
        let books = try androidShelfBooks()
        guard !groups.isEmpty || !books.isEmpty else {
            return nil
        }
        return BookshelfBackupSnapshot(groups: groups, books: books)
    }

    public func readerAppearances() throws -> [ReaderAppearanceEnvelope] {
        let syntheticAppearances = try objects(in: AndroidBackupFileName.readerAppearance).map { raw in
            let kind = ReaderAppearanceKind(rawValue: raw["kind"]?.stringValue ?? "") ?? .theme
            return readerAppearance(raw: raw, kind: kind)
        }
        let androidThemes = try objects(in: AndroidBackupFileName.themeConfig).map { raw in
            readerAppearance(raw: raw, kind: .theme)
        }
        let androidReadConfigs = try objects(in: [
            AndroidBackupFileName.readConfig,
            AndroidBackupFileName.shareReadConfig
        ]).map { raw in
            readerAppearance(raw: raw, kind: .layout)
        }
        return syntheticAppearances + androidThemes + androidReadConfigs
    }

    public func localBooks() throws -> [LocalBookDocument] {
        try codableValues(in: AndroidBackupFileName.localBook, as: LocalBookDocument.self)
    }

    public func subscriptionSources() throws -> [SubscriptionSourceEnvelope] {
        try objects(in: [
            AndroidBackupFileName.subscriptionSource,
            AndroidBackupFileName.rssSources
        ]).map(SubscriptionSourceEnvelope.init(raw:))
    }

    public func webDAVConfigs() throws -> [WebDAVConfig] {
        try objects(in: AndroidBackupFileName.webDAV).map(WebDAVConfig.init(raw:))
    }

    public func appSettings() throws -> [AppSettingsEnvelope] {
        try objects(in: AndroidBackupFileName.appSettings).map(AppSettingsEnvelope.init(raw:))
    }

    public func bookmarks() throws -> [ReaderBookmarkEnvelope] {
        try objects(in: AndroidBackupFileName.bookmark).map(ReaderBookmarkEnvelope.init(raw:))
    }

    public func readProgressRecords() throws -> [ReaderProgressEnvelope] {
        try objects(in: AndroidBackupFileName.readRecord).map(ReaderProgressEnvelope.init(raw:))
    }

    public func textTocRules() throws -> [TextTocRuleEnvelope] {
        try objects(in: AndroidBackupFileName.txtTocRule).map(TextTocRuleEnvelope.init(raw:))
    }

    public func dictionaryRules() throws -> [DictionaryRuleEnvelope] {
        try objects(in: AndroidBackupFileName.dictRule).map(DictionaryRuleEnvelope.init(raw:))
    }

    public func searchHistories() throws -> [SearchHistoryEnvelope] {
        try values(in: AndroidBackupFileName.searchHistory).map(SearchHistoryEnvelope.init(raw:))
    }

    public func ruleSubscriptions() throws -> [RuleSubscriptionEnvelope] {
        try objects(in: AndroidBackupFileName.sourceSub).map(RuleSubscriptionEnvelope.init(raw:))
    }

    public func rssStars() throws -> [RssStarEnvelope] {
        try objects(in: AndroidBackupFileName.rssStar).map(RssStarEnvelope.init(raw:))
    }

    public func serverConfigs() throws -> [ServerConfigEnvelope] {
        do {
            return try objects(in: AndroidBackupFileName.servers).map(ServerConfigEnvelope.init(raw:))
        } catch AndroidBackupFileSetError.invalidJSONFile(AndroidBackupFileName.servers) {
            return []
        }
    }

    public func directLinkUploadRules() throws -> [DirectLinkUploadRuleEnvelope] {
        try objects(in: AndroidBackupFileName.directLinkUploadRule)
            .map(DirectLinkUploadRuleEnvelope.init(raw:))
    }

    public func coverRules() throws -> [CoverRuleEnvelope] {
        try objects(in: AndroidBackupFileName.coverRule).map(CoverRuleEnvelope.init(raw:))
    }

    public func androidPreferenceFiles() -> [AndroidPreferenceFileEnvelope] {
        [
            AndroidBackupFileName.configXML,
            AndroidBackupFileName.videoConfigXML
        ].compactMap { fileName in
            guard let data = files[fileName] else {
                return nil
            }
            return AndroidPreferenceFileEnvelope(fileName: fileName, data: data)
        }
    }

    public func keyboardAssists() throws -> [KeyboardAssistEnvelope] {
        try objects(in: AndroidBackupFileName.keyboardAssists).map(KeyboardAssistEnvelope.init(raw:))
    }

    public func cachedImages() throws -> [CachedImageAsset] {
        try codableValues(in: AndroidBackupFileName.imageCache, as: CachedImageAsset.self)
    }

    public func envelope(createdAt: String? = nil) throws -> AndroidBackupEnvelope {
        var raw: [String: JSONValue] = [
            "backupVersion": .number(1),
            "bookSources": .array(try bookSources().map { .object($0.raw) }),
            "ttsEngines": .array(try ttsEngines().map { .object($0.raw) }),
            "replaceRules": .array(try replaceRules().map { .object($0.raw) }),
            "readerAppearances": .array(try readerAppearances().map { .object($0.raw) }),
            "localBooks": try jsonValue(localBooks()),
            "subscriptionSources": .array(try subscriptionSources().map { .object($0.raw) }),
            "webDAVConfigs": .array(try webDAVConfigs().map { .object($0.raw) }),
            "settings": .array(try appSettings().map { .object($0.raw) }),
            "bookmarks": .array(try bookmarks().map { .object($0.raw) }),
            "readProgressRecords": .array(try readProgressRecords().map { .object($0.raw) }),
            "textTocRules": .array(try textTocRules().map { .object($0.raw) }),
            "dictionaryRules": .array(try dictionaryRules().map { .object($0.raw) }),
            "searchHistories": .array(try searchHistories().map(\.raw)),
            "ruleSubscriptions": .array(try ruleSubscriptions().map { .object($0.raw) }),
            "rssStars": .array(try rssStars().map { .object($0.raw) }),
            "serverConfigs": .array(try serverConfigs().map { .object($0.raw) }),
            "directLinkUploadRules": .array(try directLinkUploadRules().map { .object($0.raw) }),
            "coverRules": .array(try coverRules().map { .object($0.raw) }),
            "androidPreferenceFiles": try jsonValue(androidPreferenceFiles()),
            "keyboardAssists": .array(try keyboardAssists().map { .object($0.raw) }),
            "cachedImages": try jsonValue(cachedImages()),
            "backupFiles": .array(fileNames.map { .string($0) }),
            "backupFileClassifications": try jsonValue(fileClassifications)
        ]
        if let snapshot = try bookshelfSnapshot() {
            raw["bookshelf"] = try jsonValue(snapshot)
        }
        if let createdAt {
            raw["createdAt"] = .string(createdAt)
        }
        return AndroidBackupEnvelope(raw: raw)
    }

    public func migrationReport() -> MigrationReport {
        do {
            return MigrationReport(
                importedBookSourceCount: try bookSources().count,
                importedTtsEngineCount: try ttsEngines().count,
                importedReplaceRuleCount: try replaceRules().count,
                preservedTopLevelKeys: [],
                preservedFileNames: fileNames,
                importedBookshelfGroupCount: try bookshelfSnapshot()?.groups.count ?? 0,
                importedShelfBookCount: try bookshelfSnapshot()?.books.count ?? 0,
                importedReaderAppearanceCount: try readerAppearances().count,
                importedLocalBookCount: try localBooks().count,
                importedSubscriptionSourceCount: try subscriptionSources().count,
                importedWebDAVConfigCount: try webDAVConfigs().count,
                importedSettingsCount: try appSettings().count,
                importedBookmarkCount: try bookmarks().count,
                importedReadProgressCount: try readProgressRecords().count,
                importedTextTocRuleCount: try textTocRules().count,
                importedDictionaryRuleCount: try dictionaryRules().count,
                importedSearchHistoryCount: try searchHistories().count,
                importedRuleSubscriptionCount: try ruleSubscriptions().count,
                importedRssStarCount: try rssStars().count,
                importedServerConfigCount: try serverConfigs().count,
                importedDirectLinkUploadRuleCount: try directLinkUploadRules().count,
                importedCoverRuleCount: try coverRules().count,
                importedAndroidPreferenceFileCount: androidPreferenceFiles().count,
                importedAndroidPreferenceEntryCount: androidPreferenceFiles().reduce(0) { $0 + $1.entries.count },
                importedKeyboardAssistCount: try keyboardAssists().count,
                importedCachedImageCount: try cachedImages().count
            )
        } catch {
            return MigrationReport(
                importedBookSourceCount: 0,
                importedTtsEngineCount: 0,
                importedReplaceRuleCount: 0,
                preservedTopLevelKeys: [],
                preservedFileNames: fileNames,
                blockedReasons: ["invalid backup file set"]
            )
        }
    }

    public func zipData() throws -> Data {
        let archive = try Archive(accessMode: .create)

        for name in fileNames {
            guard let data = files[name] else {
                continue
            }
            try archive.addEntry(
                with: name,
                type: .file,
                uncompressedSize: Int64(data.count),
                provider: { position, size in
                    let start = Int(position)
                    let end = min(start + size, data.count)
                    return data.subdata(in: start..<end)
                }
            )
        }

        guard let data = archive.data else {
            throw AndroidBackupFileSetError.invalidZip
        }
        return data
    }

    private func objects(in fileName: String) throws -> [[String: JSONValue]] {
        guard let data = files[fileName] else {
            return []
        }

        do {
            let value = try RoundTrip.decodeValue(data)
            if let object = value.objectValue {
                return [object]
            }
            if let array = value.arrayValue {
                return array.compactMap(\.objectValue)
            }
            throw AndroidBackupFileSetError.invalidJSONFile(fileName)
        } catch let error as AndroidBackupFileSetError {
            throw error
        } catch {
            throw AndroidBackupFileSetError.invalidJSONFile(fileName)
        }
    }

    private func values(in fileName: String) throws -> [JSONValue] {
        guard let data = files[fileName] else {
            return []
        }

        do {
            let value = try RoundTrip.decodeValue(data)
            if let array = value.arrayValue {
                return array
            }
            return [value]
        } catch {
            throw AndroidBackupFileSetError.invalidJSONFile(fileName)
        }
    }

    private func objects(in fileNames: [String]) throws -> [[String: JSONValue]] {
        try fileNames.flatMap { try objects(in: $0) }
    }

    private func codableValue<T: Decodable>(in fileName: String, as type: T.Type) throws -> T? {
        guard let data = files[fileName] else {
            return nil
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw AndroidBackupFileSetError.invalidJSONFile(fileName)
        }
    }

    private func codableValues<T: Decodable>(in fileName: String, as type: T.Type) throws -> [T] {
        guard let data = files[fileName] else {
            return []
        }
        do {
            if let array = try? JSONDecoder().decode([T].self, from: data) {
                return array
            }
            return [try JSONDecoder().decode(T.self, from: data)]
        } catch {
            throw AndroidBackupFileSetError.invalidJSONFile(fileName)
        }
    }

    private func jsonValue<T: Encodable>(_ value: T) throws -> JSONValue {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try RoundTrip.decodeValue(encoder.encode(value))
    }

    private func androidBookshelfGroups() throws -> [BookshelfGroup] {
        try objects(in: AndroidBackupFileName.bookGroup).compactMap { raw in
            guard let id = firstText(raw, keys: ["groupId", "id"]) else {
                return nil
            }
            let name = firstText(raw, keys: ["groupName", "name"]) ?? id
            return BookshelfGroup(
                id: id,
                name: name,
                sortOrder: firstInt(raw, keys: ["order", "sortOrder"]) ?? 0
            )
        }
    }

    private func androidShelfBooks() throws -> [ShelfBook] {
        try objects(in: AndroidBackupFileName.bookshelf).compactMap { raw in
            let title = firstText(raw, keys: ["name", "title", "bookName"])
            let bookURL = firstText(raw, keys: ["bookUrl", "bookURL", "url"])
            guard title != nil || bookURL != nil else {
                return nil
            }
            let author = firstText(raw, keys: ["author", "bookAuthor"])
            let id = bookURL ?? [title, author]
                .compactMap { $0 }
                .joined(separator: "::")
            let rawAndroidJSON = raw["rawAndroidJSON"] ?? .object(raw)
            return ShelfBook(
                id: id,
                title: title ?? bookURL ?? id,
                author: author,
                sourceID: firstText(raw, keys: ["origin", "sourceID", "sourceUrl"]),
                sourceName: firstText(raw, keys: ["originName", "sourceName"]),
                bookURL: bookURL,
                groupID: firstText(raw, keys: ["group", "groupId", "groupID"]),
                kind: firstText(raw, keys: ["kind", "category", "type"]),
                coverURL: firstText(raw, keys: ["coverUrl", "coverURL", "cover"]),
                intro: firstText(raw, keys: ["intro", "description", "desc"]),
                wordCount: firstText(raw, keys: ["wordCount", "wordCountText", "words"]),
                customCoverURL: firstText(raw, keys: ["customCoverUrl", "customCoverURL"]),
                customIntro: firstText(raw, keys: ["customIntro"]),
                customTag: firstText(raw, keys: ["customTag"]),
                canUpdate: firstBool(raw, keys: ["canUpdate"]),
                readConfig: raw["readConfig"],
                variable: raw["variable"],
                rawAndroidJSON: rawAndroidJSON,
                isPinned: firstBool(raw, keys: ["isPinned", "pinned"]) ?? false,
                customOrder: firstInt(raw, keys: ["order", "customOrder"]) ?? 0,
                latestChapterTitle: firstText(raw, keys: ["latestChapterTitle", "latestChapter"]),
                updatedAt: firstText(raw, keys: ["latestChapterTime", "lastCheckTime", "updatedAt"]),
                lastReadAt: firstText(raw, keys: ["durChapterTime", "lastReadAt"])
            )
        }
    }

    private func firstText(_ raw: [String: JSONValue], keys: [String]) -> String? {
        keys.lazy.compactMap { raw[$0]?.textValue }.first
    }

    private func firstInt(_ raw: [String: JSONValue], keys: [String]) -> Int? {
        keys.lazy.compactMap { raw[$0]?.numberValue.map(Int.init) }.first
    }

    private func firstBool(_ raw: [String: JSONValue], keys: [String]) -> Bool? {
        keys.lazy.compactMap { raw[$0]?.boolValue }.first
    }

    private func firstNumber(_ raw: [String: JSONValue], keys: [String]) -> Double? {
        keys.lazy.compactMap { key in
            if let number = raw[key]?.numberValue {
                return number
            }
            if let text = raw[key]?.textValue {
                return Double(text)
            }
            return nil
        }.first
    }

    private func readerAppearance(raw: [String: JSONValue], kind: ReaderAppearanceKind) -> ReaderAppearanceEnvelope {
        var resolvedRaw = raw
        appendReaderBackgroundImageDataURL(
            to: &resolvedRaw,
            key: ReaderAppearanceEnvelope.iOSBackgroundImageDataURLKey,
            directKeys: ["backgroundImage", "bgImage", "backgroundPath", "bgPath"],
            bgStrKey: "bgStr",
            bgTypeKeys: ["backgroundType", "bgType"]
        )
        appendReaderBackgroundImageDataURL(
            to: &resolvedRaw,
            key: ReaderAppearanceEnvelope.iOSBackgroundImageDataURLNightKey,
            directKeys: ["backgroundImageNight", "bgImageNight", "nightBackgroundImage"],
            bgStrKey: "bgStrNight",
            bgTypeKeys: ["backgroundTypeNight", "bgTypeNight"]
        )
        appendReaderBackgroundImageDataURL(
            to: &resolvedRaw,
            key: ReaderAppearanceEnvelope.iOSBackgroundImageDataURLEInkKey,
            directKeys: ["backgroundImageEInk", "bgImageEInk", "eInkBackgroundImage", "backgroundImageEink"],
            bgStrKey: "bgStrEInk",
            bgTypeKeys: ["backgroundTypeEInk", "bgTypeEInk", "bgTypeEink"]
        )
        return ReaderAppearanceEnvelope(raw: resolvedRaw, kind: kind)
    }

    private func appendReaderBackgroundImageDataURL(
        to raw: inout [String: JSONValue],
        key: String,
        directKeys: [String],
        bgStrKey: String,
        bgTypeKeys: [String]
    ) {
        guard raw[key] == nil,
              let dataURL = readerBackgroundImageDataURL(
                raw: raw,
                directKeys: directKeys,
                bgStrKey: bgStrKey,
                bgTypeKeys: bgTypeKeys
              ) else {
            return
        }
        raw[key] = .string(dataURL)
    }

    private func readerBackgroundImageDataURL(
        raw: [String: JSONValue],
        directKeys: [String],
        bgStrKey: String,
        bgTypeKeys: [String]
    ) -> String? {
        let directReference = firstText(raw, keys: directKeys)
            .flatMap(Self.nonEmpty)
        let backgroundType = firstNumber(raw, keys: bgTypeKeys).map(Int.init)
        let androidReference = backgroundType == nil || backgroundType == 0
            ? nil
            : firstText(raw, keys: [bgStrKey]).flatMap(Self.nonEmpty)
        guard let reference = directReference ?? androidReference,
              let imageFile = readerBackgroundImageFile(reference: reference),
              let contentType = Self.imageContentType(fileName: imageFile.name, data: imageFile.data) else {
            return nil
        }
        return "data:\(contentType);filename=\(Self.dataURLParameterValue(imageFile.name));base64,\(imageFile.data.base64EncodedString())"
    }

    private func readerBackgroundImageFile(reference: String) -> (name: String, data: Data)? {
        let normalizedReference = Self.normalizedBackupImageReference(reference)
        guard !normalizedReference.isEmpty else {
            return nil
        }
        let exactFiles = files
        let lowercaseFileNames = Dictionary(fileNames.map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        for candidate in Self.backupImageCandidatePaths(reference: normalizedReference) {
            if let data = exactFiles[candidate] {
                return (candidate, data)
            }
            if let exactName = lowercaseFileNames[candidate.lowercased()],
               let data = exactFiles[exactName] {
                return (exactName, data)
            }
        }
        return nil
    }

    private static func nonEmpty(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func normalizedBackupImageReference(_ reference: String) -> String {
        var trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ""
        }
        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() {
            if scheme == "file" {
                trimmed = url.path
            } else {
                return ""
            }
        }
        return trimmed
            .replacingOccurrences(of: "\\", with: "/")
            .replacingOccurrences(of: "//", with: "/")
    }

    private static func backupImageCandidatePaths(reference: String) -> [String] {
        let withoutCurrentDirectory = reference.hasPrefix("./") ? String(reference.dropFirst(2)) : reference
        let withoutLeadingSlash = withoutCurrentDirectory.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let fileName = (withoutCurrentDirectory as NSString).lastPathComponent
        var candidates: [String] = []
        func append(_ value: String) {
            let normalized = value.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !normalized.isEmpty, !candidates.contains(normalized) else {
                return
            }
            candidates.append(normalized)
        }
        append(withoutCurrentDirectory)
        append(withoutLeadingSlash)
        append(fileName)
        append("bg/\(fileName)")
        append("assets/bg/\(fileName)")
        return candidates
    }

    private static func imageContentType(fileName: String, data: Data) -> String? {
        switch (fileName as NSString).pathExtension.lowercased() {
        case "png":
            return "image/png"
        case "jpg", "jpeg":
            return "image/jpeg"
        case "webp":
            return "image/webp"
        case "gif":
            return "image/gif"
        case "bmp":
            return "image/bmp"
        case "heic":
            return "image/heic"
        case "heif":
            return "image/heif"
        default:
            return detectedImageContentType(data: data)
        }
    }

    private static func detectedImageContentType(data: Data) -> String? {
        let bytes = [UInt8](data.prefix(12))
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
            return "image/png"
        }
        if bytes.starts(with: [0xFF, 0xD8, 0xFF]) {
            return "image/jpeg"
        }
        if bytes.starts(with: [0x47, 0x49, 0x46]) {
            return "image/gif"
        }
        if bytes.starts(with: [0x42, 0x4D]) {
            return "image/bmp"
        }
        if bytes.count >= 12,
           bytes[0...3] == [0x52, 0x49, 0x46, 0x46],
           bytes[8...11] == [0x57, 0x45, 0x42, 0x50] {
            return "image/webp"
        }
        return nil
    }

    private static func dataURLParameterValue(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~/"))
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private func kind(of fileName: String) -> AndroidBackupFileKind {
        if AndroidBackupFileName.coreCompatibility.contains(fileName) {
            return .coreCompatibility
        }
        if AndroidBackupFileName.syntheticCompatibility.contains(fileName) {
            return .syntheticCompatibility
        }
        if AndroidBackupFileName.observedAndroidBackupFiles.contains(fileName) {
            return .observedAndroid
        }
        return .unknown
    }

    private static func isParsedByCompatibilityCore(_ fileName: String) -> Bool {
        AndroidBackupFileName.coreCompatibility.contains(fileName)
            || AndroidBackupFileName.syntheticCompatibility.contains(fileName)
            || fileName == AndroidBackupFileName.bookshelf
            || fileName == AndroidBackupFileName.bookGroup
            || fileName == AndroidBackupFileName.rssSources
            || fileName == AndroidBackupFileName.themeConfig
            || fileName == AndroidBackupFileName.readConfig
            || fileName == AndroidBackupFileName.shareReadConfig
            || fileName == AndroidBackupFileName.bookmark
            || fileName == AndroidBackupFileName.readRecord
            || fileName == AndroidBackupFileName.txtTocRule
            || fileName == AndroidBackupFileName.dictRule
            || fileName == AndroidBackupFileName.searchHistory
            || fileName == AndroidBackupFileName.sourceSub
            || fileName == AndroidBackupFileName.rssStar
            || fileName == AndroidBackupFileName.servers
            || fileName == AndroidBackupFileName.directLinkUploadRule
            || fileName == AndroidBackupFileName.coverRule
            || fileName == AndroidBackupFileName.configXML
            || fileName == AndroidBackupFileName.videoConfigXML
            || fileName == AndroidBackupFileName.keyboardAssists
    }
}

public struct BookshelfBackupSnapshot: Codable, Equatable, Sendable {
    public var groups: [BookshelfGroup]
    public var books: [ShelfBook]

    public init(groups: [BookshelfGroup], books: [ShelfBook]) {
        self.groups = groups
        self.books = books
    }
}

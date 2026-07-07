import Foundation
import ReadCompatibility
import ReadPurify
import ReadSourceEngine
import ReadSpeech

public struct MigrationReport: Codable, Equatable, Sendable {
    public var importedBookSourceCount: Int
    public var importedTtsEngineCount: Int
    public var importedReplaceRuleCount: Int
    public var preservedTopLevelKeys: [String]
    public var preservedFileNames: [String]
    public var blockedReasons: [String]
    public var diffReport: DiffReport
    public var importedBookshelfGroupCount: Int
    public var importedShelfBookCount: Int
    public var importedReaderAppearanceCount: Int
    public var importedLocalBookCount: Int
    public var importedSubscriptionSourceCount: Int
    public var importedWebDAVConfigCount: Int
    public var importedSettingsCount: Int
    public var importedBookmarkCount: Int
    public var importedReadProgressCount: Int
    public var importedTextTocRuleCount: Int
    public var importedDictionaryRuleCount: Int
    public var importedSearchHistoryCount: Int
    public var importedRuleSubscriptionCount: Int
    public var importedRssStarCount: Int
    public var importedServerConfigCount: Int
    public var importedDirectLinkUploadRuleCount: Int
    public var importedCoverRuleCount: Int
    public var importedAndroidPreferenceFileCount: Int
    public var importedAndroidPreferenceEntryCount: Int
    public var importedKeyboardAssistCount: Int
    public var importedCachedImageCount: Int

    public init(
        importedBookSourceCount: Int,
        importedTtsEngineCount: Int,
        importedReplaceRuleCount: Int,
        preservedTopLevelKeys: [String],
        preservedFileNames: [String] = [],
        blockedReasons: [String] = [],
        diffReport: DiffReport = DiffReport(),
        importedBookshelfGroupCount: Int = 0,
        importedShelfBookCount: Int = 0,
        importedReaderAppearanceCount: Int = 0,
        importedLocalBookCount: Int = 0,
        importedSubscriptionSourceCount: Int = 0,
        importedWebDAVConfigCount: Int = 0,
        importedSettingsCount: Int = 0,
        importedBookmarkCount: Int = 0,
        importedReadProgressCount: Int = 0,
        importedTextTocRuleCount: Int = 0,
        importedDictionaryRuleCount: Int = 0,
        importedSearchHistoryCount: Int = 0,
        importedRuleSubscriptionCount: Int = 0,
        importedRssStarCount: Int = 0,
        importedServerConfigCount: Int = 0,
        importedDirectLinkUploadRuleCount: Int = 0,
        importedCoverRuleCount: Int = 0,
        importedAndroidPreferenceFileCount: Int = 0,
        importedAndroidPreferenceEntryCount: Int = 0,
        importedKeyboardAssistCount: Int = 0,
        importedCachedImageCount: Int = 0
    ) {
        self.importedBookSourceCount = importedBookSourceCount
        self.importedTtsEngineCount = importedTtsEngineCount
        self.importedReplaceRuleCount = importedReplaceRuleCount
        self.preservedTopLevelKeys = preservedTopLevelKeys
        self.preservedFileNames = preservedFileNames
        self.blockedReasons = blockedReasons
        self.diffReport = diffReport
        self.importedBookshelfGroupCount = importedBookshelfGroupCount
        self.importedShelfBookCount = importedShelfBookCount
        self.importedReaderAppearanceCount = importedReaderAppearanceCount
        self.importedLocalBookCount = importedLocalBookCount
        self.importedSubscriptionSourceCount = importedSubscriptionSourceCount
        self.importedWebDAVConfigCount = importedWebDAVConfigCount
        self.importedSettingsCount = importedSettingsCount
        self.importedBookmarkCount = importedBookmarkCount
        self.importedReadProgressCount = importedReadProgressCount
        self.importedTextTocRuleCount = importedTextTocRuleCount
        self.importedDictionaryRuleCount = importedDictionaryRuleCount
        self.importedSearchHistoryCount = importedSearchHistoryCount
        self.importedRuleSubscriptionCount = importedRuleSubscriptionCount
        self.importedRssStarCount = importedRssStarCount
        self.importedServerConfigCount = importedServerConfigCount
        self.importedDirectLinkUploadRuleCount = importedDirectLinkUploadRuleCount
        self.importedCoverRuleCount = importedCoverRuleCount
        self.importedAndroidPreferenceFileCount = importedAndroidPreferenceFileCount
        self.importedAndroidPreferenceEntryCount = importedAndroidPreferenceEntryCount
        self.importedKeyboardAssistCount = importedKeyboardAssistCount
        self.importedCachedImageCount = importedCachedImageCount
    }
}

public struct AndroidBackupEnvelope: Codable, Equatable, RawJSONRoundTrippable, Sendable {
    public var raw: [String: JSONValue]

    public init(raw: [String: JSONValue]) {
        self.raw = raw
    }

    public init(data: Data) throws {
        self.raw = try RoundTrip.decodeObject(data)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.raw = try container.decode([String: JSONValue].self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }

    public var bookSources: [BookSourceEnvelope] {
        objects(for: ["bookSources", "bookSource", "bookSourceList"])
            .map(BookSourceEnvelope.init(raw:))
    }

    public var ttsEngines: [TtsEngineConfig] {
        objects(for: ["ttsEngines", "httpTTS", "tts", "ttsEngineList"])
            .map(TtsEngineConfig.init(raw:))
    }

    public var replaceRules: [ReplaceRule] {
        objects(for: ["replaceRules", "replaceRule", "replaceRulesList"])
            .map(ReplaceRule.init(raw:))
    }

    public var bookshelfSnapshot: BookshelfBackupSnapshot? {
        decodedObject(for: ["bookshelf"], as: BookshelfBackupSnapshot.self)
    }

    public var readerAppearances: [ReaderAppearanceEnvelope] {
        objects(for: ["readerAppearances", "readerAppearance", "themeList", "readConfigs"])
            .map { raw in
                let kind = ReaderAppearanceKind(rawValue: raw["kind"]?.stringValue ?? "") ?? .theme
                return ReaderAppearanceEnvelope(raw: raw, kind: kind)
            }
    }

    public var localBooks: [LocalBookDocument] {
        decodedArray(for: ["localBooks", "localBook"], as: LocalBookDocument.self)
    }

    public var subscriptionSources: [SubscriptionSourceEnvelope] {
        objects(for: ["subscriptionSources", "subscriptionSource", "rssSources", "rssSource"])
            .map(SubscriptionSourceEnvelope.init(raw:))
    }

    public var webDAVConfigs: [WebDAVConfig] {
        objects(for: ["webDAVConfigs", "webDavConfigs", "webDAV", "webDav"])
            .map(WebDAVConfig.init(raw:))
    }

    public var appSettings: [AppSettingsEnvelope] {
        objects(for: ["settings", "appSettings", "readSettings"])
            .map(AppSettingsEnvelope.init(raw:))
    }

    public var readerBookmarks: [ReaderBookmarkEnvelope] {
        objects(for: ["bookmarks", "readerBookmarks", "bookmark"])
            .map(ReaderBookmarkEnvelope.init(raw:))
    }

    public var readerProgressRecords: [ReaderProgressEnvelope] {
        objects(for: ["readProgressRecords", "readerProgress", "bookProgress", "readRecord"])
            .map(ReaderProgressEnvelope.init(raw:))
    }

    public var textTocRules: [TextTocRuleEnvelope] {
        objects(for: ["textTocRules", "txtTocRules", "txtTocRule"])
            .map(TextTocRuleEnvelope.init(raw:))
    }

    public var dictionaryRules: [DictionaryRuleEnvelope] {
        objects(for: ["dictionaryRules", "dictRules", "dictRule"])
            .map(DictionaryRuleEnvelope.init(raw:))
    }

    public var searchHistories: [SearchHistoryEnvelope] {
        values(for: ["searchHistories", "searchHistory"])
            .map(SearchHistoryEnvelope.init(raw:))
    }

    public var ruleSubscriptions: [RuleSubscriptionEnvelope] {
        objects(for: ["ruleSubscriptions", "sourceSubscriptions", "sourceSub"])
            .map(RuleSubscriptionEnvelope.init(raw:))
    }

    public var rssStars: [RssStarEnvelope] {
        objects(for: ["rssStars", "rssStar"])
            .map(RssStarEnvelope.init(raw:))
    }

    public var serverConfigs: [ServerConfigEnvelope] {
        objects(for: ["serverConfigs", "servers"])
            .map(ServerConfigEnvelope.init(raw:))
    }

    public var directLinkUploadRules: [DirectLinkUploadRuleEnvelope] {
        objects(for: ["directLinkUploadRules", "directLinkUploadRule"])
            .map(DirectLinkUploadRuleEnvelope.init(raw:))
    }

    public var coverRules: [CoverRuleEnvelope] {
        objects(for: ["coverRules", "coverRule"])
            .map(CoverRuleEnvelope.init(raw:))
    }

    public var androidPreferenceFiles: [AndroidPreferenceFileEnvelope] {
        decodedArray(for: ["androidPreferenceFiles"], as: AndroidPreferenceFileEnvelope.self)
    }

    public var keyboardAssists: [KeyboardAssistEnvelope] {
        objects(for: ["keyboardAssists", "keyboardAssist"])
            .map(KeyboardAssistEnvelope.init(raw:))
    }

    public var cachedImages: [CachedImageAsset] {
        decodedArray(for: ["cachedImages", "imageCache"], as: CachedImageAsset.self)
    }

    public func exportedData() throws -> Data {
        try RoundTrip.encodeObject(raw)
    }

    public func migrationReport() -> MigrationReport {
        MigrationReport(
            importedBookSourceCount: bookSources.count,
            importedTtsEngineCount: ttsEngines.count,
            importedReplaceRuleCount: replaceRules.count,
            preservedTopLevelKeys: raw.keys.sorted(),
            importedBookshelfGroupCount: bookshelfSnapshot?.groups.count ?? 0,
            importedShelfBookCount: bookshelfSnapshot?.books.count ?? 0,
            importedReaderAppearanceCount: readerAppearances.count,
            importedLocalBookCount: localBooks.count,
            importedSubscriptionSourceCount: subscriptionSources.count,
            importedWebDAVConfigCount: webDAVConfigs.count,
            importedSettingsCount: appSettings.count,
            importedBookmarkCount: readerBookmarks.count,
            importedReadProgressCount: readerProgressRecords.count,
            importedTextTocRuleCount: textTocRules.count,
            importedDictionaryRuleCount: dictionaryRules.count,
            importedSearchHistoryCount: searchHistories.count,
            importedRuleSubscriptionCount: ruleSubscriptions.count,
            importedRssStarCount: rssStars.count,
            importedServerConfigCount: serverConfigs.count,
            importedDirectLinkUploadRuleCount: directLinkUploadRules.count,
            importedCoverRuleCount: coverRules.count,
            importedAndroidPreferenceFileCount: androidPreferenceFiles.count,
            importedAndroidPreferenceEntryCount: androidPreferenceFiles.reduce(0) { $0 + $1.entries.count },
            importedKeyboardAssistCount: keyboardAssists.count,
            importedCachedImageCount: cachedImages.count
        )
    }

    private func objects(for keys: [String]) -> [[String: JSONValue]] {
        for key in keys {
            guard let value = raw[key] else {
                continue
            }
            if let object = value.objectValue {
                return [object]
            }
            if let array = value.arrayValue {
                return array.compactMap(\.objectValue)
            }
        }
        return []
    }

    private func values(for keys: [String]) -> [JSONValue] {
        for key in keys {
            guard let value = raw[key] else {
                continue
            }
            if let array = value.arrayValue {
                return array
            }
            return [value]
        }
        return []
    }

    private func decodedArray<T: Decodable>(for keys: [String], as type: T.Type) -> [T] {
        for key in keys {
            guard let value = raw[key],
                  let data = try? RoundTrip.encodeValue(value)
            else {
                continue
            }
            if let array = try? JSONDecoder().decode([T].self, from: data) {
                return array
            }
            if let object = try? JSONDecoder().decode(T.self, from: data) {
                return [object]
            }
        }
        return []
    }

    private func decodedObject<T: Decodable>(for keys: [String], as type: T.Type) -> T? {
        for key in keys {
            guard let value = raw[key],
                  let data = try? RoundTrip.encodeValue(value),
                  let decoded = try? JSONDecoder().decode(T.self, from: data)
            else {
                continue
            }
            return decoded
        }
        return nil
    }
}

import Foundation
import ReadCompatibility
import ReadData
import ReadPurify
import ReadShareImport
import ReadSourceEngine
import ReadSpeech
import ReadUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public enum ReadAppSection: String, CaseIterable, Codable, Equatable, Hashable, Identifiable, Sendable {
    case bookshelf
    case reader
    case sources
    case subscriptions
    case tts
    case purify
    case backup
    case settings
    case diagnostics
    case compliance

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .bookshelf: return "书架"
        case .reader: return "阅读"
        case .sources: return "书源"
        case .subscriptions: return "订阅"
        case .tts: return "TTS"
        case .purify: return "净化"
        case .backup: return "备份"
        case .settings: return "设置"
        case .diagnostics: return "诊断"
        case .compliance: return "合规"
        }
    }

    public var systemImage: String {
        switch self {
        case .bookshelf: return "books.vertical"
        case .reader: return "text.book.closed"
        case .sources: return "tray.and.arrow.down"
        case .subscriptions: return "dot.radiowaves.left.and.right"
        case .tts: return "speaker.wave.2"
        case .purify: return "wand.and.stars"
        case .backup: return "externaldrive"
        case .settings: return "gearshape"
        case .diagnostics: return "waveform.path.ecg"
        case .compliance: return "checkmark.shield"
        }
    }
}

enum ReadAppSectionGroup: String, CaseIterable, Identifiable {
    case library
    case sources
    case sync
    case tools

    var id: String { rawValue }

    var title: String {
        switch self {
        case .library: return "书库"
        case .sources: return "来源"
        case .sync: return "同步"
        case .tools: return "工具"
        }
    }

    var systemImage: String {
        switch self {
        case .library: return "books.vertical"
        case .sources: return "tray.and.arrow.down"
        case .sync: return "arrow.triangle.2.circlepath"
        case .tools: return "wrench.and.screwdriver"
        }
    }

    var sections: [ReadAppSection] {
        switch self {
        case .library:
            return [.bookshelf, .reader]
        case .sources:
            return [.sources, .subscriptions, .tts, .purify]
        case .sync:
            return [.backup]
        case .tools:
            return [.settings, .diagnostics, .compliance]
        }
    }

    static func group(for section: ReadAppSection) -> ReadAppSectionGroup {
        allCases.first { $0.sections.contains(section) } ?? .library
    }
}

enum ReadAppTab: String, Hashable {
    case bookshelf
    case me

    var title: String {
        switch self {
        case .bookshelf:
            return "书架"
        case .me:
            return "我"
        }
    }

    var systemImage: String {
        switch self {
        case .bookshelf:
            return "books.vertical"
        case .me:
            return "person.crop.circle"
        }
    }

    static func tab(for section: ReadAppSection) -> ReadAppTab {
        section == .bookshelf ? .bookshelf : .me
    }
}

enum MeDashboardRoute: Hashable {
    case bookshelfManagement
    case section(ReadAppSection)
}

struct MeDashboardItem: Identifiable {
    var id: String
    var title: String
    var detail: String
    var systemImage: String
    var route: MeDashboardRoute
}

public enum ReadComplianceResourceKind: String, CaseIterable, Codable, Equatable, Identifiable, Sendable {
    case privacyPolicy
    case disclaimer
    case copyrightComplaint
    case supportContact

    public var id: String { rawValue }
}

public struct ReadComplianceResource: Codable, Equatable, Identifiable, Sendable {
    public var id: String { kind.rawValue }
    public var kind: ReadComplianceResourceKind
    public var title: String
    public var summary: String
    public var contact: String?

    public init(
        kind: ReadComplianceResourceKind,
        title: String,
        summary: String,
        contact: String? = nil
    ) {
        self.kind = kind
        self.title = title
        self.summary = summary
        self.contact = contact
    }
}

public struct ReadComplianceCatalog: Codable, Equatable, Sendable {
    public var resources: [ReadComplianceResource]

    public init(resources: [ReadComplianceResource] = ReadComplianceCatalog.defaultResources()) {
        self.resources = resources
    }

    public static func defaultResources(
        supportContact: String? = nil
    ) -> [ReadComplianceResource] {
        [
            ReadComplianceResource(
                kind: .privacyPolicy,
                title: "隐私政策",
                summary: "说明本地存储、用户配置同步和诊断脱敏边界。"
            ),
            ReadComplianceResource(
                kind: .disclaimer,
                title: "免责声明",
                summary: "本 App 是阅读与兼容工具，不提供内容源。"
            ),
            ReadComplianceResource(
                kind: .copyrightComplaint,
                title: "版权投诉",
                summary: "通过发布版本配置的支持入口反馈来源滥用或版权问题。",
                contact: supportContact
            ),
            ReadComplianceResource(
                kind: .supportContact,
                title: "联系方式",
                summary: "发布版本配置的 App 支持与审核跟进联系方式。",
                contact: supportContact
            )
        ]
    }

    public func resource(_ kind: ReadComplianceResourceKind) -> ReadComplianceResource? {
        resources.first { $0.kind == kind }
    }
}

public struct ReadAppSnapshot: Codable, Equatable, Sendable {
    public var bookSourceCount: Int
    public var shelfBookCount: Int
    public var subscriptionCount: Int
    public var ttsEngineCount: Int
    public var replaceRuleCount: Int
    public var settingsCount: Int
    public var webDAVConfigCount: Int

    public init(
        bookSourceCount: Int = 0,
        shelfBookCount: Int = 0,
        subscriptionCount: Int = 0,
        ttsEngineCount: Int = 0,
        replaceRuleCount: Int = 0,
        settingsCount: Int = 0,
        webDAVConfigCount: Int = 0
    ) {
        self.bookSourceCount = bookSourceCount
        self.shelfBookCount = shelfBookCount
        self.subscriptionCount = subscriptionCount
        self.ttsEngineCount = ttsEngineCount
        self.replaceRuleCount = replaceRuleCount
        self.settingsCount = settingsCount
        self.webDAVConfigCount = webDAVConfigCount
    }
}

public struct ReadAppLaunchReport: Codable, Equatable, Sendable {
    public var selectedSection: ReadAppSection
    public var snapshot: ReadAppSnapshot
    public var enabledSections: [ReadAppSection]
    public var blockedReasons: [String]
    public var requiresComplianceAcceptance: Bool

    public init(
        selectedSection: ReadAppSection,
        snapshot: ReadAppSnapshot,
        enabledSections: [ReadAppSection],
        blockedReasons: [String] = [],
        requiresComplianceAcceptance: Bool = false
    ) {
        self.selectedSection = selectedSection
        self.snapshot = snapshot
        self.enabledSections = enabledSections
        self.blockedReasons = blockedReasons
        self.requiresComplianceAcceptance = requiresComplianceAcceptance
    }
}

public struct ReadAppExternalImportHandoff: Equatable, Sendable {
    public var url: String
    public var selectedSection: ReadAppSection
    public var ingress: CompatibilityImportIngressRecord?
    public var preview: CompatibilityImportPreview?
    public var book: ShelfBook?
    public var books: [ShelfBook]
    public var trace: SourceTrace
    public var errorMessage: String?

    public init(
        url: String,
        selectedSection: ReadAppSection,
        ingress: CompatibilityImportIngressRecord? = nil,
        preview: CompatibilityImportPreview? = nil,
        book: ShelfBook? = nil,
        books: [ShelfBook] = [],
        trace: SourceTrace = SourceTrace(),
        errorMessage: String? = nil
    ) {
        self.url = url
        self.selectedSection = selectedSection
        self.ingress = ingress
        self.preview = preview
        self.book = book
        self.books = books.isEmpty ? book.map { [$0] } ?? [] : books
        self.trace = trace
        self.errorMessage = errorMessage
    }
}

public struct ReadAppExternalBookHandoff: Equatable, Sendable {
    public var url: String
    public var selectedSection: ReadAppSection
    public var book: ShelfBook?
    public var books: [ShelfBook]
    public var trace: SourceTrace
    public var errorMessage: String?

    public init(
        url: String,
        selectedSection: ReadAppSection,
        book: ShelfBook? = nil,
        books: [ShelfBook] = [],
        trace: SourceTrace = SourceTrace(),
        errorMessage: String? = nil
    ) {
        self.url = url
        self.selectedSection = selectedSection
        self.book = book
        self.books = books.isEmpty ? book.map { [$0] } ?? [] : books
        self.trace = trace
        self.errorMessage = errorMessage
    }
}

public struct ReadAppStore: Sendable {
    public var repository: CompatibilityRepository

    public init(repository: CompatibilityRepository) {
        self.repository = repository
    }

    public static func persistent(path: String) throws -> ReadAppStore {
        let queue = try CompatibilityDatabase(path: path).openQueue()
        return ReadAppStore(repository: CompatibilityRepository(queue: queue))
    }

    public static func appSupportStore(
        fileManager: FileManager = .default,
        directoryName: String = "ReadIOS"
    ) throws -> ReadAppStore {
        let directory = try ReadAppStoragePaths.applicationSupportDirectory(
            fileManager: fileManager,
            directoryName: directoryName
        )
        let databaseURL = directory.appendingPathComponent("ReadCompatibility.sqlite")
        return try persistent(path: databaseURL.path)
    }

    public static func inMemory() throws -> ReadAppStore {
        let path = FileManager.default
            .temporaryDirectory
            .appendingPathComponent("read-app-shell-\(UUID().uuidString).sqlite")
            .path
        return try persistent(path: path)
    }

    public func snapshot() throws -> ReadAppSnapshot {
        ReadAppSnapshot(
            bookSourceCount: try repository.bookSources().count,
            shelfBookCount: try repository.shelfBooks().count,
            subscriptionCount: try repository.subscriptionSources().count,
            ttsEngineCount: try repository.ttsEngines().count,
            replaceRuleCount: try repository.replaceRules().count,
            settingsCount: try repository.appSettingsList().count,
            webDAVConfigCount: try repository.webDAVConfigs().count
        )
    }

    public func seedDemoDataIfNeeded() throws {
        guard try repository.bookSources().isEmpty else {
            return
        }
        _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
            "bookSourceName": .string("Synthetic Demo Source"),
            "bookSourceUrl": .string("https://example.invalid/source"),
            "enabled": .bool(true),
            "searchUrl": .string("https://example.invalid/search?q={{key}}")
        ]))
        try repository.saveBookshelfGroup(BookshelfGroup(id: "default", name: "Default"))
        try repository.saveShelfBook(ShelfBook(
            id: "demo-book",
            title: "Synthetic Demo Book",
            author: "Fixture Author",
            sourceID: "https://example.invalid/source",
            sourceName: "Synthetic Demo Source",
            bookURL: "https://example.invalid/book/1",
            groupID: "default",
            latestChapterTitle: "Chapter 1",
            updatedAt: "2026-07-03T00:00:00Z"
        ))
        _ = try repository.saveTtsEngine(TtsEngineConfig(raw: [
            "name": .string("Synthetic TTS"),
            "url": .string("https://tts.example.invalid/speak"),
            "method": .string("POST"),
            "body": .string("{\"text\":\"{{text}}\"}"),
            "contentType": .string("application/json"),
            "charset": .string("utf-8"),
            "enabled": .bool(true)
        ]))
        _ = try repository.saveReplaceRule(ReplaceRule(raw: [
            "name": .string("Remove synthetic ads"),
            "pattern": .string("[AD]"),
            "replacement": .string(""),
            "isEnabled": .bool(true),
            "isRegex": .bool(false),
            "order": .number(1)
        ]))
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
    }

    public func cleanupLegacyDemoDataIfNeeded() throws {
        let demoSourceID = "https://example.invalid/source"
        let demoBookID = "demo-book"
        let demoTtsID = "Synthetic TTS"
        let demoSubscriptionID = "subscription.synthetic"
        let demoWebDAVID = "synthetic-webdav"

        let demoBooks = try repository.shelfBooks().filter { book in
            book.id == demoBookID
                && book.title == "Synthetic Demo Book"
                && book.sourceID == demoSourceID
                && book.bookURL == "https://example.invalid/book/1"
        }
        if !demoBooks.isEmpty {
            try repository.deleteShelfBooks(ids: demoBooks.map(\.id))
        }

        if let demoSource = try repository.bookSourceRecords().first(where: { record in
            record.storageID == demoSourceID
                && record.source.sourceURL == demoSourceID
                && record.source.name == "Synthetic Demo Source"
        }) {
            try repository.deleteBookSource(id: demoSource.storageID)
        }

        if let demoEngine = try repository.ttsEngineRecords().first(where: { record in
            record.storageID == demoTtsID
                && record.engine.name == demoTtsID
                && record.engine.urlTemplate == "https://tts.example.invalid/speak"
        }) {
            try repository.deleteTtsEngine(id: demoEngine.storageID)
        }

        if let demoSubscription = try repository.subscriptionSources().first(where: { source in
            source.id == demoSubscriptionID
                && source.name == "Synthetic Feed"
                && source.url == "https://subscription.example.invalid/feed"
        }) {
            try repository.deleteSubscriptionSource(id: demoSubscription.id)
        }

        if let demoWebDAV = try repository.webDAVConfigs().first(where: { config in
            config.id == demoWebDAVID
                && config.name == "Synthetic WebDAV"
                && config.baseURL == "https://webdav.example.invalid/root"
        }) {
            try repository.deleteWebDAVConfig(id: demoWebDAV.id)
        }

        if let demoReplaceRule = try repository.replaceRuleRecords().first(where: { record in
            record.rule.id == "1:Remove synthetic ads"
                && record.rule.name == "Remove synthetic ads"
                && record.rule.pattern == "[AD]"
                && record.rule.replacement.isEmpty
                && !record.rule.isRegex
                && record.rule.order == 1
        }) {
            try repository.deleteReplaceRule(id: demoReplaceRule.storageID)
        }
    }
}

public struct ReadAppBootstrapFailure: Error, Equatable, Sendable {
    public var message: String
    public var recoveryHint: String
    public var debugSummary: String

    public init(message: String, recoveryHint: String, debugSummary: String = "") {
        self.message = message
        self.recoveryHint = recoveryHint
        self.debugSummary = debugSummary
    }

    public static func storage(error: Error) -> ReadAppBootstrapFailure {
        ReadAppBootstrapFailure(
            message: "无法打开本地阅读数据库。",
            recoveryHint: "请重启 App。如果问题仍然存在，请检查设备存储空间和 App 数据权限。",
            debugSummary: Self.redacted(error.localizedDescription)
        )
    }

    private static func redacted(_ value: String) -> String {
        let home = NSHomeDirectory()
        guard !home.isEmpty else {
            return value
        }
        return value.replacingOccurrences(of: home, with: "~")
    }
}

public enum ReadAppBootstrap: Sendable {
    case ready(ReadAppStore)
    case failed(ReadAppBootstrapFailure)

    public static func appSupportStore(
        fileManager: FileManager = .default,
        directoryName: String = "ReadIOS"
    ) -> ReadAppBootstrap {
        do {
            return .ready(try ReadAppStore.appSupportStore(fileManager: fileManager, directoryName: directoryName))
        } catch {
            return .failed(.storage(error: error))
        }
    }

    public var store: ReadAppStore? {
        if case let .ready(store) = self {
            return store
        }
        return nil
    }

    public var failure: ReadAppBootstrapFailure? {
        if case let .failed(failure) = self {
            return failure
        }
        return nil
    }
}

public enum ReadAppStoragePaths {
    public static func applicationSupportDirectory(
        fileManager: FileManager = .default,
        directoryName: String = "ReadIOS"
    ) throws -> URL {
        let base = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = base.appendingPathComponent(directoryName, isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

public struct ReadAppReaderLaunchState: Equatable, Sendable {
    public var document: ReaderTextDocument?
    public var emptyMessage: String?

    public init(document: ReaderTextDocument? = nil, emptyMessage: String? = nil) {
        self.document = document
        self.emptyMessage = emptyMessage
    }
}

public struct ReadAppReaderDocumentResolver: Sendable {
    public init() {}

    public func launchState(repository: CompatibilityRepository) throws -> ReadAppReaderLaunchState {
        let books = try repository.shelfBooks(sortMode: .lastReadAt)
        guard let book = books.first else {
            return ReadAppReaderLaunchState(
                emptyMessage: "添加书籍或导入备份后即可开始阅读。"
            )
        }

        let progress = try CachedReaderProgressResolver().latestProgress(for: book, repository: repository)
        let selection = try CachedReaderChapterSelector().selection(
            for: book,
            repository: repository,
            progress: progress,
            sourceID: book.sourceID
        )
        guard let selection else {
            return ReadAppReaderLaunchState(
                emptyMessage: "\(book.title) 暂无可用的缓存章节。请先从书源打开书籍或缓存章节。"
            )
        }

        return ReadAppReaderLaunchState(
            document: ReaderTextDocument(
                bookTitle: book.title,
                chapterTitle: selection.chapter?.title ?? selection.cachedChapter.chapterTitle,
                content: selection.cachedChapter.content
            )
        )
    }
}

struct CachedReaderChapterSelection: Sendable {
    var cachedChapter: CachedChapter
    var chapter: SourceChapter?
}

struct CachedReaderProgressResolver: Sendable {
    func latestProgress(
        for book: ShelfBook,
        repository: CompatibilityRepository
    ) throws -> ReaderProgressEnvelope? {
        let records = try repository.readerProgressRecords()
        let bookURL = book.bookURL?.homeTrimmedNilIfEmpty
        let exactURLMatches = records.filter { record in
            guard let bookURL else {
                return false
            }
            return record.id.trimmingCharacters(in: .whitespacesAndNewlines) == bookURL
        }
        if let progress = ReaderProgressResumeResolver().latestProgress(from: exactURLMatches) {
            return progress
        }
        return ReaderProgressResumeResolver().latestProgress(
            from: records,
            bookTitle: book.title,
            author: book.author
        )
    }
}

struct CachedReaderChapterSelector: Sendable {
    func selection(
        for book: ShelfBook,
        repository: CompatibilityRepository,
        progress: ReaderProgressEnvelope?,
        sourceID: String?
    ) throws -> CachedReaderChapterSelection? {
        if let sourceID = sourceID?.homeTrimmedNilIfEmpty,
           let sourceSelection = try selection(for: book, repository: repository, progress: progress, sourceID: sourceID, fallsBackToAnySource: false) {
            return sourceSelection
        }
        return try selection(for: book, repository: repository, progress: progress, sourceID: nil, fallsBackToAnySource: true)
    }

    private func selection(
        for book: ShelfBook,
        repository: CompatibilityRepository,
        progress: ReaderProgressEnvelope?,
        sourceID: String?,
        fallsBackToAnySource: Bool
    ) throws -> CachedReaderChapterSelection? {
        let cachedChapters = try repository.cachedChapters(bookID: book.id, sourceID: sourceID)
            .filter { $0.content.kind != .empty }
        guard !cachedChapters.isEmpty else {
            return nil
        }
        let savedChapters = try repository.shelfBookChapters(bookID: book.id, sourceID: sourceID)
        if let targetChapter = ShelfBookChapterResolver().currentChapter(chapters: savedChapters, progress: progress),
           let cached = cachedChapter(matching: targetChapter, in: cachedChapters) {
            return CachedReaderChapterSelection(cachedChapter: cached, chapter: targetChapter)
        }
        let fallbackCached = cachedChapters.first
        guard let fallbackCached else {
            return nil
        }
        let fallbackChapter = fallsBackToAnySource ? chapter(matching: fallbackCached, in: savedChapters) : nil
        return CachedReaderChapterSelection(cachedChapter: fallbackCached, chapter: fallbackChapter)
    }

    private func cachedChapter(matching chapter: SourceChapter, in cachedChapters: [CachedChapter]) -> CachedChapter? {
        if let url = chapter.url?.homeTrimmedNilIfEmpty,
           let cached = cachedChapters.first(where: { $0.chapterURL.homeTrimmedNilIfEmpty == url }) {
            return cached
        }
        let titleKey = chapter.title.homeSearchKey
        guard !titleKey.isEmpty else {
            return nil
        }
        return cachedChapters.first { $0.chapterTitle?.homeSearchKey == titleKey }
    }

    private func chapter(matching cached: CachedChapter, in savedChapters: [ShelfBookChapter]) -> SourceChapter? {
        if let match = savedChapters.first(where: { $0.chapterURL?.homeTrimmedNilIfEmpty == cached.chapterURL.homeTrimmedNilIfEmpty }) {
            return match.sourceChapter
        }
        guard let titleKey = cached.chapterTitle?.homeSearchKey, !titleKey.isEmpty else {
            return nil
        }
        return savedChapters.first { $0.chapterTitle.homeSearchKey == titleKey }?.sourceChapter
    }
}


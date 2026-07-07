import Combine
import Foundation
import ReadCompatibility
import ReadData
import ReadSourceEngine
import SwiftUI

public struct BookshelfGroupRowState: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var sortOrder: Int
    public var bookCount: Int

    public init(group: BookshelfGroup, bookCount: Int) {
        self.id = group.id
        self.name = group.name
        self.sortOrder = group.sortOrder
        self.bookCount = bookCount
    }
}

public struct ShelfBookRowState: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var author: String?
    public var sourceID: String?
    public var sourceName: String?
    public var bookURL: String?
    public var groupID: String?
    public var kind: String?
    public var coverURL: String?
    public var intro: String?
    public var wordCount: String?
    public var customCoverURL: String?
    public var customIntro: String?
    public var customTag: String?
    public var canUpdate: Bool?
    public var readConfig: JSONValue?
    public var variable: JSONValue?
    public var rawAndroidJSON: JSONValue?
    public var isPinned: Bool
    public var latestChapterTitle: String?
    public var updatedAt: String?
    public var lastReadAt: String?

    public init(book: ShelfBook) {
        self.id = book.id
        self.title = book.title
        self.author = book.author
        self.sourceID = book.sourceID
        self.sourceName = book.sourceName
        self.bookURL = book.bookURL
        self.groupID = book.groupID
        self.kind = book.kind
        self.coverURL = book.coverURL
        self.intro = book.intro
        self.wordCount = book.wordCount
        self.customCoverURL = book.customCoverURL
        self.customIntro = book.customIntro
        self.customTag = book.customTag
        self.canUpdate = book.canUpdate
        self.readConfig = book.readConfig
        self.variable = book.variable
        self.rawAndroidJSON = book.rawAndroidJSON
        self.isPinned = book.isPinned
        self.latestChapterTitle = book.latestChapterTitle
        self.updatedAt = book.updatedAt
        self.lastReadAt = book.lastReadAt
    }

    public var splitLongChapterEnabled: Bool {
        if let value = Self.jsonObject(from: readConfig)["splitLongChapter"]?.boolValue {
            return value
        }
        if let rawReadConfig = rawAndroidJSON?.objectValue?["readConfig"],
           let value = Self.jsonObject(from: rawReadConfig)["splitLongChapter"]?.boolValue {
            return value
        }
        return true
    }

    public var isLocalBook: Bool {
        let normalizedSourceID = sourceID?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normalizedSourceID == "loc_book" || normalizedSourceID == "local" {
            return true
        }
        guard let bookURL = bookURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              let scheme = URL(string: bookURL)?.scheme?.lowercased() else {
            return false
        }
        return scheme == "file" || scheme == "local"
    }

    private static func jsonObject(from value: JSONValue?) -> [String: JSONValue] {
        if let object = value?.objectValue {
            return object
        }
        guard let string = value?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !string.isEmpty,
              let data = string.data(using: .utf8),
              let object = try? RoundTrip.decodeObject(data) else {
            return [:]
        }
        return object
    }
}

public struct BookshelfSourceRowState: Identifiable, Equatable, Sendable {
    public var id: String
    public var sourceID: String
    public var name: String
    public var group: String?
    public var isEnabled: Bool
    public var hasCustomButton: Bool
    public var hasWebLoginURL: Bool
    public var customOrder: Int

    public init(record: CompatibilityRepository.StoredBookSource, order: Int) {
        self.id = record.storageID
        self.sourceID = record.source.sourceURL?.trimmedNilIfEmpty ?? record.storageID
        self.name = record.source.name?.trimmedNilIfEmpty ?? record.source.sourceURL?.trimmedNilIfEmpty ?? record.storageID
        self.group = record.source.group?.trimmedNilIfEmpty
        self.isEnabled = record.source.isEnabled
        self.hasCustomButton = record.source.hasCustomButton
        self.hasWebLoginURL = record.source.loginURL?.trimmedNilIfEmpty != nil
        self.customOrder = record.source.customOrder ?? order
    }
}

public struct BookshelfBatchSourceSwitchSummary: Equatable, Sendable {
    public var targetSourceID: String
    public var targetSourceName: String
    public var switchedCount: Int
    public var skippedCount: Int
    public var failureCount: Int

    public init(
        targetSourceID: String,
        targetSourceName: String,
        switchedCount: Int,
        skippedCount: Int,
        failureCount: Int
    ) {
        self.targetSourceID = targetSourceID
        self.targetSourceName = targetSourceName
        self.switchedCount = switchedCount
        self.skippedCount = skippedCount
        self.failureCount = failureCount
    }
}

public struct BookshelfBatchSourceRestoreResult: Sendable {
    public var rollbackPlans: [SourceSwitchRollbackPlan]
    public var failures: [BookshelfBatchSourceSwitchFailure]
    public var skippedBookIDs: [String]
    public var trace: SourceTrace

    public init(
        rollbackPlans: [SourceSwitchRollbackPlan],
        failures: [BookshelfBatchSourceSwitchFailure],
        skippedBookIDs: [String],
        trace: SourceTrace
    ) {
        self.rollbackPlans = rollbackPlans
        self.failures = failures
        self.skippedBookIDs = skippedBookIDs
        self.trace = trace
    }
}

public struct BookshelfBatchSourceRestoreSummary: Equatable, Sendable {
    public var restoredCount: Int
    public var skippedCount: Int
    public var failureCount: Int

    public init(restoredCount: Int, skippedCount: Int, failureCount: Int) {
        self.restoredCount = restoredCount
        self.skippedCount = skippedCount
        self.failureCount = failureCount
    }
}

public struct BookshelfGroupEditorDraft: Equatable, Sendable {
    public var id: String
    public var name: String
    public var sortOrder: Int

    public init(group: BookshelfGroup? = nil) {
        self.id = group?.id ?? UUID().uuidString
        self.name = group?.name ?? ""
        self.sortOrder = group?.sortOrder ?? 0
    }

    public func makeGroup() -> BookshelfGroup {
        BookshelfGroup(
            id: id,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            sortOrder: sortOrder
        )
    }
}

public struct ShelfBookEditorDraft: Equatable, Sendable {
    public var id: String
    public var title: String
    public var author: String
    public var sourceID: String
    public var sourceName: String
    public var bookURL: String
    public var groupID: String
    public var kind: String
    public var coverURL: String
    public var intro: String
    public var wordCount: String
    public var customCoverURL: String
    public var customIntro: String
    public var customTag: String
    public var canUpdate: Bool?
    public var readConfig: JSONValue?
    public var variable: JSONValue?
    public var rawAndroidJSON: JSONValue?
    public var isPinned: Bool
    public var customOrder: Int
    public var latestChapterTitle: String
    public var updatedAt: String
    public var lastReadAt: String

    public init(book: ShelfBook? = nil) {
        self.id = book?.id ?? UUID().uuidString
        self.title = book?.title ?? ""
        self.author = book?.author ?? ""
        self.sourceID = book?.sourceID ?? ""
        self.sourceName = book?.sourceName ?? ""
        self.bookURL = book?.bookURL ?? ""
        self.groupID = book?.groupID ?? ""
        self.kind = book?.kind ?? ""
        self.coverURL = book?.coverURL ?? ""
        self.intro = book?.intro ?? ""
        self.wordCount = book?.wordCount ?? ""
        self.customCoverURL = book?.customCoverURL ?? ""
        self.customIntro = book?.customIntro ?? ""
        self.customTag = book?.customTag ?? ""
        self.canUpdate = book?.canUpdate
        self.readConfig = book?.readConfig
        self.variable = book?.variable
        self.rawAndroidJSON = book?.rawAndroidJSON
        self.isPinned = book?.isPinned ?? false
        self.customOrder = book?.customOrder ?? 0
        self.latestChapterTitle = book?.latestChapterTitle ?? ""
        self.updatedAt = book?.updatedAt ?? ""
        self.lastReadAt = book?.lastReadAt ?? ""
    }

    public func makeBook() -> ShelfBook {
        ShelfBook(
            id: id,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            author: author.trimmedNilIfEmpty,
            sourceID: sourceID.trimmedNilIfEmpty,
            sourceName: sourceName.trimmedNilIfEmpty,
            bookURL: bookURL.trimmedNilIfEmpty,
            groupID: groupID.trimmedNilIfEmpty,
            kind: kind.trimmedNilIfEmpty,
            coverURL: coverURL.trimmedNilIfEmpty,
            intro: intro.trimmedNilIfEmpty,
            wordCount: wordCount.trimmedNilIfEmpty,
            customCoverURL: customCoverURL.trimmedNilIfEmpty,
            customIntro: customIntro.trimmedNilIfEmpty,
            customTag: customTag.trimmedNilIfEmpty,
            canUpdate: canUpdate,
            readConfig: readConfig,
            variable: variable,
            rawAndroidJSON: rawAndroidJSON,
            isPinned: isPinned,
            customOrder: customOrder,
            latestChapterTitle: latestChapterTitle.trimmedNilIfEmpty,
            updatedAt: updatedAt.trimmedNilIfEmpty,
            lastReadAt: lastReadAt.trimmedNilIfEmpty
        )
    }
}

@MainActor
public final class BookshelfManagementViewModel: ObservableObject {
    @Published public private(set) var groups: [BookshelfGroupRowState] = []
    @Published public private(set) var books: [ShelfBookRowState] = []
    @Published public private(set) var sourceOptions: [BookshelfSourceRowState] = []
    @Published public private(set) var batchSourceSwitchDelaySeconds: Int = 0
    @Published public private(set) var lastBatchSourceSwitchSummary: BookshelfBatchSourceSwitchSummary?
    @Published public private(set) var lastBatchSourceRestoreSummary: BookshelfBatchSourceRestoreSummary?
    @Published public private(set) var lastSourceCallbackPlans = [SourceCallbackPlan]()
    @Published public private(set) var lastSourceCallbackExecutionResults = [SourceCallbackExecutionResult]()
    @Published public private(set) var lastSourceCallbackTrace = SourceTrace()
    @Published public private(set) var lastActionTrace: SourceTrace?
    @Published public private(set) var lastActionTraceTitle: String?
    @Published public var searchText: String = ""
    @Published public var selectedGroupID: String?
    @Published public var sortMode: BookshelfSortMode = .custom
    @Published public var errorMessage: String?

    private let repository: CompatibilityRepository

    public init(repository: CompatibilityRepository) {
        self.repository = repository
    }

    public var filteredBooks: [ShelfBookRowState] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return books.filter { book in
            let matchesGroup = selectedGroupID == nil
                || selectedGroupID.map { CompatibilityRepository.bookshelfGroupID(book.groupID, contains: $0) } == true
            guard matchesGroup else {
                return false
            }
            guard !keyword.isEmpty else {
                return true
            }
            return book.title.localizedCaseInsensitiveContains(keyword)
                || (book.author?.localizedCaseInsensitiveContains(keyword) ?? false)
                || (book.sourceName?.localizedCaseInsensitiveContains(keyword) ?? false)
                || (book.kind?.localizedCaseInsensitiveContains(keyword) ?? false)
                || (book.intro?.localizedCaseInsensitiveContains(keyword) ?? false)
                || (book.wordCount?.localizedCaseInsensitiveContains(keyword) ?? false)
                || (book.latestChapterTitle?.localizedCaseInsensitiveContains(keyword) ?? false)
        }
    }

    public var enabledSourceOptions: [BookshelfSourceRowState] {
        sourceOptions.filter(\.isEnabled)
    }

    public func containsSearchResult(title: String, author: String?, bookURL: String?, sourceID: String? = nil) -> Bool {
        _ = sourceID
        let candidateBookURL = bookURL?.trimmedNilIfEmpty
        let titleKey = title.bookshelfSearchKey
        let authorKey = author?.trimmedNilIfEmpty?.bookshelfSearchKey

        return books.contains { book in
            if let candidateBookURL,
               book.bookURL?.trimmedNilIfEmpty == candidateBookURL {
                return true
            }
            guard !titleKey.isEmpty, book.title.bookshelfSearchKey == titleKey else {
                return false
            }
            guard let authorKey, !authorKey.isEmpty else {
                return true
            }
            return book.author?.trimmedNilIfEmpty?.bookshelfSearchKey == authorKey
        }
    }

    public func containsSearchOrigin(title: String, author: String?, bookURL: String?, sourceID: String?) -> Bool {
        let candidateBookURL = bookURL?.trimmedNilIfEmpty
        let sourceKey = sourceID?.trimmedNilIfEmpty?.bookshelfSearchKey
        let titleKey = title.bookshelfSearchKey
        let authorKey = author?.trimmedNilIfEmpty?.bookshelfSearchKey

        if let candidateBookURL {
            return books.contains { book in
                guard book.bookURL?.trimmedNilIfEmpty == candidateBookURL else {
                    return false
                }
                guard let sourceKey, !sourceKey.isEmpty else {
                    return true
                }
                return book.sourceID?.trimmedNilIfEmpty?.bookshelfSearchKey == sourceKey
            }
        }

        guard let sourceKey, !sourceKey.isEmpty,
              !titleKey.isEmpty,
              let authorKey, !authorKey.isEmpty else {
            return false
        }

        return books.contains { book in
            book.sourceID?.trimmedNilIfEmpty?.bookshelfSearchKey == sourceKey
                && book.title.bookshelfSearchKey == titleKey
                && book.author?.trimmedNilIfEmpty?.bookshelfSearchKey == authorKey
        }
    }

    public func load() throws {
        let storedGroups = try repository.bookshelfGroups()
        let storedBooks = try repository.shelfBooks(sortMode: sortMode)
        let storedSourceOptions = try repository.bookSourceRecords()
            .enumerated()
            .map { item in
                BookshelfSourceRowState(record: item.element, order: item.offset)
            }
            .sorted { left, right in
                if left.customOrder != right.customOrder {
                    return left.customOrder < right.customOrder
                }
                if left.name != right.name {
                    return left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending
                }
                return left.id < right.id
            }
        groups = storedGroups.map { group in
            BookshelfGroupRowState(
                group: group,
                bookCount: storedBooks.filter {
                    CompatibilityRepository.bookshelfGroupID($0.groupID, contains: group.id)
                }.count
            )
        }
        books = storedBooks.map(ShelfBookRowState.init(book:))
        sourceOptions = storedSourceOptions
        batchSourceSwitchDelaySeconds = try repository.sourceSwitchBatchDelaySeconds()
    }

    public func loadReportingErrors() {
        do {
            try load()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func groupDraft(for groupID: String? = nil) throws -> BookshelfGroupEditorDraft {
        guard let groupID else {
            return BookshelfGroupEditorDraft()
        }
        guard let group = try repository.bookshelfGroups().first(where: { $0.id == groupID }) else {
            throw BookshelfManagementError.groupNotFound(groupID)
        }
        return BookshelfGroupEditorDraft(group: group)
    }

    public func bookDraft(for bookID: String? = nil) throws -> ShelfBookEditorDraft {
        guard let bookID else {
            return ShelfBookEditorDraft()
        }
        guard let book = try repository.shelfBooks().first(where: { $0.id == bookID }) else {
            throw BookshelfManagementError.bookNotFound(bookID)
        }
        return ShelfBookEditorDraft(book: book)
    }

    public func saveGroupDraft(_ draft: BookshelfGroupEditorDraft) throws {
        let isNew = try repository.bookshelfGroups().contains { $0.id == draft.id } == false
        let group = draft.makeGroup()
        try repository.saveBookshelfGroup(group)
        try load()
        recordGroupActionTrace(
            action: isNew ? "新建书架分组" : "保存书架分组",
            group: group,
            affectedBookCount: nil,
            title: isNew ? "≡ 新建分组：\(group.name)" : "≡ 保存分组：\(group.name)"
        )
    }

    public func saveBookDraft(_ draft: ShelfBookEditorDraft) throws {
        let isNew = try repository.shelfBooks().contains { $0.id == draft.id } == false
        let book = draft.makeBook()
        try repository.saveShelfBook(book)
        try load()
        recordBookActionTrace(
            action: isNew ? "新建书籍" : "保存书籍",
            books: [book],
            title: isNew ? "≡ 新建书籍：\(book.title)" : "≡ 保存书籍：\(book.title)"
        )
    }

    public func bookCustomVariable(bookID: String) throws -> String {
        guard let book = try repository.shelfBooks().first(where: { $0.id == bookID }) else {
            throw BookshelfManagementError.bookNotFound(bookID)
        }
        return BookshelfRuleVariables.variables(from: book.variable)["custom"] ?? ""
    }

    public func saveBookCustomVariable(bookID: String, variable: String?) throws {
        guard var book = try repository.shelfBooks().first(where: { $0.id == bookID }) else {
            throw BookshelfManagementError.bookNotFound(bookID)
        }
        var values = Self.variableObject(from: book.variable)
        if let variable = variable?.trimmingCharacters(in: .whitespacesAndNewlines),
           !variable.isEmpty {
            values["custom"] = .string(variable)
        } else {
            values.removeValue(forKey: "custom")
        }
        book.variable = values.isEmpty ? nil : .object(values)
        try repository.saveShelfBook(book)
        try load()
    }

    public func setBookCanUpdate(bookID: String, canUpdate: Bool) throws {
        guard var book = try repository.shelfBooks().first(where: { $0.id == bookID }) else {
            throw BookshelfManagementError.bookNotFound(bookID)
        }
        book.canUpdate = canUpdate
        if var raw = book.rawAndroidJSON?.objectValue {
            raw["canUpdate"] = .bool(canUpdate)
            book.rawAndroidJSON = .object(raw)
        }
        try repository.saveShelfBook(book)
        try load()
    }

    public func bookSplitLongChapter(bookID: String) throws -> Bool {
        guard let book = try repository.shelfBooks().first(where: { $0.id == bookID }) else {
            throw BookshelfManagementError.bookNotFound(bookID)
        }
        if let value = Self.readConfigObject(from: book.readConfig)["splitLongChapter"]?.boolValue {
            return value
        }
        if let rawReadConfig = book.rawAndroidJSON?.objectValue?["readConfig"],
           let value = Self.readConfigObject(from: rawReadConfig)["splitLongChapter"]?.boolValue {
            return value
        }
        return true
    }

    public func setBookSplitLongChapter(bookID: String, splitLongChapter: Bool) throws {
        guard var book = try repository.shelfBooks().first(where: { $0.id == bookID }) else {
            throw BookshelfManagementError.bookNotFound(bookID)
        }
        var readConfig = Self.readConfigObject(from: book.readConfig)
        readConfig["splitLongChapter"] = .bool(splitLongChapter)
        book.readConfig = .object(readConfig)
        if var raw = book.rawAndroidJSON?.objectValue {
            var rawReadConfig = Self.readConfigObject(from: raw["readConfig"])
            rawReadConfig["splitLongChapter"] = .bool(splitLongChapter)
            raw["readConfig"] = .object(rawReadConfig)
            book.rawAndroidJSON = .object(raw)
        }
        try repository.saveShelfBook(book)
        try load()
    }

    public func webLoginRequest(bookID: String) throws -> WebLoginRequest? {
        guard let book = try repository.shelfBooks().first(where: { $0.id == bookID }) else {
            throw BookshelfManagementError.bookNotFound(bookID)
        }
        let sourceRecords = try repository.bookSourceRecords()
        let planner = BookshelfSourceCallbackPlanner()
        guard let sourceRecord = planner.sourceRecord(for: book, in: sourceRecords),
              let loginURL = Self.resolvedLoginURL(for: sourceRecord) else {
            return nil
        }
        return WebLoginRequest(
            sourceID: sourceRecord.source.sourceURL?.trimmedNilIfEmpty ?? sourceRecord.storageID,
            loginURL: loginURL
        )
    }

    public func sourceVariable(sourceID: String, alternateSourceID: String? = nil) throws -> String {
        if let variable = try repository.bookSourceVariable(sourceID: sourceID) {
            return variable
        }
        guard let alternateSourceID,
              alternateSourceID.trimmingCharacters(in: .whitespacesAndNewlines) != sourceID.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return ""
        }
        return try repository.bookSourceVariable(sourceID: alternateSourceID) ?? ""
    }

    public func saveSourceVariable(
        sourceID: String,
        alternateSourceID: String? = nil,
        variable: String?
    ) throws {
        let normalized = variable?.trimmingCharacters(in: .whitespacesAndNewlines)
        try repository.saveBookSourceVariable(
            sourceID: sourceID,
            variable: normalized?.isEmpty == false ? normalized : nil
        )
        if let alternateSourceID,
           alternateSourceID.trimmingCharacters(in: .whitespacesAndNewlines) != sourceID.trimmingCharacters(in: .whitespacesAndNewlines) {
            try repository.saveBookSourceVariable(sourceID: alternateSourceID, variable: nil)
        }
    }

    @discardableResult
    public func addBookFromSharedURL(_ url: URL, groupID: String? = nil) throws -> ShelfBook {
        var resolver = BookshelfSourceLinkResolver(
            repository: repository,
            transport: URLSessionSourceTransport()
        )
        let result = try resolver.addBookResult(from: url, groupID: groupID)
        try load()
        captureSourceLinkAddResults([result])
        return result.book
    }

    @discardableResult
    public func addBookFromSharedText(_ text: String, groupID: String? = nil) throws -> ShelfBook {
        var resolver = BookshelfSourceLinkResolver(
            repository: repository,
            transport: URLSessionSourceTransport()
        )
        let result = try resolver.addBookResult(fromSharedText: text, groupID: groupID)
        try load()
        captureSourceLinkAddResults([result])
        return result.book
    }

    @discardableResult
    public func addBooksFromSharedText(_ text: String, groupID: String? = nil) throws -> [ShelfBook] {
        var resolver = BookshelfSourceLinkResolver(
            repository: repository,
            transport: URLSessionSourceTransport()
        )
        let results = try resolver.addBooksResults(fromSharedText: text, groupID: groupID)
        try load()
        captureSourceLinkAddResults(results)
        return results.map(\.book)
    }

    @discardableResult
    public func importBookshelfJSON(_ json: String, groupID: String? = nil) throws -> [ShelfBook] {
        try importBookshelfJSON(json, groupID: groupID, transport: URLSessionSourceTransport())
    }

    @discardableResult
    public func importBookshelf(_ text: String, groupID: String? = nil) throws -> [ShelfBook] {
        try importBookshelf(text, groupID: groupID, transport: URLSessionSourceTransport())
    }

    @discardableResult
    public func importBookshelf<Transport: SourceTransport>(
        _ text: String,
        groupID: String? = nil,
        transport: Transport
    ) throws -> [ShelfBook] {
        var importer = BookshelfJSONImporter(
            repository: repository,
            transport: transport
        )
        let books = try importer.importBookshelf(text, groupID: groupID)
        try load()
        recordBookActionTrace(
            action: "导入书架",
            books: books,
            title: "≡ 导入书架：\(books.count)本"
        )
        return books
    }

    @discardableResult
    public func importBookshelfJSON<Transport: SourceTransport>(
        _ json: String,
        groupID: String? = nil,
        transport: Transport
    ) throws -> [ShelfBook] {
        var importer = BookshelfJSONImporter(
            repository: repository,
            transport: transport
        )
        let books = try importer.importBookshelfJSON(json, groupID: groupID)
        try load()
        recordBookActionTrace(
            action: "导入书架",
            books: books,
            title: "≡ 导入书架：\(books.count)本"
        )
        return books
    }

    public func exportBookshelfJSON(bookIDs: Set<String>? = nil, groupID: String? = nil) throws -> String {
        let storedBooks = try repository.shelfBooks(groupID: groupID, sortMode: sortMode)
        let booksToExport: [ShelfBook]
        if let bookIDs {
            booksToExport = storedBooks.filter { bookIDs.contains($0.id) }
        } else {
            booksToExport = storedBooks
        }
        return try BookshelfJSONExporter().exportBookshelfJSON(booksToExport)
    }

    @discardableResult
    public func switchBooks<Transport: SourceTransport>(
        ids: Set<String>,
        to targetSourceID: String,
        transport: Transport
    ) throws -> BookshelfBatchSourceSwitchResult {
        let selectedBooks = try selectedShelfBooks(ids: ids)
        var resolver = BookshelfBatchSourceSwitchResolver(repository: repository, transport: transport)
        let result = try resolver.switchBooks(selectedBooks, to: targetSourceID)
        lastBatchSourceSwitchSummary = summary(for: result, targetSourceID: targetSourceID)
        try load()
        return result
    }

    @discardableResult
    public func switchBooks(
        ids: Set<String>,
        to targetSourceID: String
    ) async throws -> BookshelfBatchSourceSwitchResult {
        let repository = repository
        let selectedBooks = try selectedShelfBooks(ids: ids)
        let result = try await Task.detached(priority: .userInitiated) {
            var resolver = BookshelfBatchSourceSwitchResolver(
                repository: repository,
                transport: URLSessionSourceTransport(
                    configuration: URLSessionSourceTransportConfiguration(
                        timeoutIntervalForRequest: 8,
                        timeoutIntervalForResource: 12
                    )
                )
            )
            return try resolver.switchBooks(
                selectedBooks,
                to: targetSourceID,
                delayHandler: { seconds in
                    Thread.sleep(forTimeInterval: TimeInterval(seconds))
                }
            )
        }.value
        lastBatchSourceSwitchSummary = summary(for: result, targetSourceID: targetSourceID)
        try load()
        return result
    }

    public func saveGroupDraftReportingErrors(_ draft: BookshelfGroupEditorDraft) {
        runAction { try saveGroupDraft(draft) }
    }

    public func saveBookDraftReportingErrors(_ draft: ShelfBookEditorDraft) {
        runAction { try saveBookDraft(draft) }
    }

    public func addBookFromSharedURLReportingErrors(_ url: URL, groupID: String? = nil) {
        runAction { _ = try addBookFromSharedURL(url, groupID: groupID) }
    }

    public func importBookshelfJSONReportingErrors(_ json: String, groupID: String? = nil) {
        runAction { _ = try importBookshelfJSON(json, groupID: groupID) }
    }

    public func importBookshelfReportingErrors(_ text: String, groupID: String? = nil) {
        runAction { _ = try importBookshelf(text, groupID: groupID) }
    }

    private func captureSourceLinkAddResults(_ results: [BookshelfSourceLinkAddResult]) {
        lastSourceCallbackPlans = results.compactMap(\.callbackPlan)
        lastSourceCallbackExecutionResults = results.compactMap(\.callbackExecutionResult)
        lastSourceCallbackTrace = SourceTrace(events: results.flatMap(\.trace.events))
        let title: String
        if results.count == 1, let book = results.first?.book {
            title = "≡ 加入书架：\(book.title)"
        } else {
            title = "≡ 加入书架：\(results.count)本"
        }
        publishActionTrace(lastSourceCallbackTrace, title: title)
    }

    public func switchBooksReportingErrors(ids: Set<String>, to targetSourceID: String) async -> BookshelfBatchSourceSwitchResult? {
        do {
            let result = try await switchBooks(ids: ids, to: targetSourceID)
            errorMessage = nil
            return result
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func saveBatchSourceSwitchDelaySeconds(_ seconds: Int) throws {
        try repository.saveSourceSwitchBatchDelaySeconds(seconds)
        batchSourceSwitchDelaySeconds = try repository.sourceSwitchBatchDelaySeconds()
    }

    public func saveBatchSourceSwitchDelaySecondsReportingErrors(_ seconds: Int) {
        runAction {
            try saveBatchSourceSwitchDelaySeconds(seconds)
        }
    }

    @discardableResult
    public func restoreBooks(ids: Set<String>) throws -> BookshelfBatchSourceRestoreResult {
        let selectedBooks = try selectedShelfBooks(ids: ids)
        var trace = SourceTrace()
        var rollbackPlans = [SourceSwitchRollbackPlan]()
        var failures = [BookshelfBatchSourceSwitchFailure]()
        var skippedBookIDs = [String]()
        let resolver = BookshelfSourceRestoreResolver(repository: repository)

        trace.recordDebug(sourceID: "bookshelf-restore-source", message: "⇒开始批量还源")
        for (index, book) in selectedBooks.enumerated() {
            trace.recordDebug(
                sourceID: book.sourceID ?? book.id,
                message: "◇批量还源进度:\(index + 1)/\(selectedBooks.count) \(book.title)"
            )
            do {
                let result = try resolver.restoreLatest(book: book)
                rollbackPlans.append(result.rollbackPlan)
                trace = SourceTrace(events: trace.events + result.trace.events)
                trace.recordDebug(
                    sourceID: result.rollbackPlan.restored.sourceID ?? book.id,
                    message: "└批量还源完成:\(book.title)",
                    state: 1000
                )
            } catch let failure as BookshelfSourceRestoreFailure {
                trace = SourceTrace(events: trace.events + failure.trace.events)
                guard case .noHistory = failure.error else {
                    failures.append(BookshelfBatchSourceSwitchFailure(
                        bookID: book.id,
                        title: book.title,
                        message: failure.localizedDescription
                    ))
                    trace.recordDebug(
                        sourceID: book.sourceID ?? book.id,
                        message: "└批量还源失败:\(failure.localizedDescription)",
                        state: -1
                    )
                    continue
                }
                skippedBookIDs.append(book.id)
                trace.recordDebug(
                    sourceID: book.sourceID ?? book.id,
                    message: "◇批量还源跳过:\(book.title)"
                )
            } catch {
                failures.append(BookshelfBatchSourceSwitchFailure(
                    bookID: book.id,
                    title: book.title,
                    message: error.localizedDescription
                ))
                trace.recordDebug(
                    sourceID: book.sourceID ?? book.id,
                    message: "└批量还源失败:\(error.localizedDescription)",
                    state: -1
                )
            }
        }
        trace.recordDebug(
            sourceID: "bookshelf-restore-source",
            message: "◇批量还源完成:\(rollbackPlans.count)",
            state: failures.isEmpty ? 1000 : -1
        )
        let result = BookshelfBatchSourceRestoreResult(
            rollbackPlans: rollbackPlans,
            failures: failures,
            skippedBookIDs: skippedBookIDs,
            trace: trace
        )
        lastBatchSourceRestoreSummary = BookshelfBatchSourceRestoreSummary(
            restoredCount: rollbackPlans.count,
            skippedCount: skippedBookIDs.count,
            failureCount: failures.count
        )
        try load()
        return result
    }

    public func restoreBooksReportingErrors(ids: Set<String>) -> BookshelfBatchSourceRestoreResult? {
        do {
            let result = try restoreBooks(ids: ids)
            errorMessage = nil
            return result
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func selectGroup(_ groupID: String?) {
        selectedGroupID = groupID
    }

    public func changeSortMode(_ sortMode: BookshelfSortMode) {
        self.sortMode = sortMode
        loadReportingErrors()
    }

    public func moveBooks(ids: Set<String>, to groupID: String?) throws {
        let selected = try repository.shelfBooks().filter { ids.contains($0.id) }
        let targetGroupName = try bookshelfGroupName(id: groupID)
        try repository.updateShelfBooks(
            ids: Array(ids),
            update: BookshelfBatchUpdate(groupID: groupID)
        )
        try load()
        recordBookActionTrace(
            action: "移动书籍到分组",
            books: selected,
            title: "≡ 移动书籍：\(selected.count)本",
            detail: targetGroupName.map { "◇目标分组:\($0)" }
        )
    }

    public func addBooks(ids: Set<String>, to groupID: String) throws {
        let selected = try repository.shelfBooks().filter { ids.contains($0.id) }
        let targetGroupName = try bookshelfGroupName(id: groupID) ?? groupID
        try repository.addShelfBooks(ids: Array(ids), toGroupID: groupID)
        try load()
        recordBookActionTrace(
            action: "加入书架分组",
            books: selected,
            title: "≡ 加入分组：\(selected.count)本",
            detail: "◇目标分组:\(targetGroupName)"
        )
    }

    public func removeBooks(ids: Set<String>, from groupID: String) throws {
        let selected = try repository.shelfBooks().filter { ids.contains($0.id) }
        let targetGroupName = try bookshelfGroupName(id: groupID) ?? groupID
        try repository.removeShelfBooks(ids: Array(ids), fromGroupID: groupID)
        if selectedGroupID == groupID {
            selectedGroupID = nil
        }
        try load()
        recordBookActionTrace(
            action: "移出书架分组",
            books: selected,
            title: "≡ 移出分组：\(selected.count)本",
            detail: "◇目标分组:\(targetGroupName)"
        )
    }

    public func setPinned(ids: Set<String>, pinned: Bool) throws {
        let selected = try repository.shelfBooks().filter { ids.contains($0.id) }
        try repository.updateShelfBooks(
            ids: Array(ids),
            update: BookshelfBatchUpdate(isPinned: pinned)
        )
        try load()
        recordBookActionTrace(
            action: pinned ? "置顶书籍" : "取消置顶书籍",
            books: selected,
            title: pinned ? "≡ 置顶书籍：\(selected.count)本" : "≡ 取消置顶：\(selected.count)本"
        )
    }

    public func moveBookToTop(id: String, movedAt: String? = nil) throws {
        let timestamp = movedAt?.trimmedNilIfEmpty ?? Self.iso8601Now()
        guard let moved = try repository.moveShelfBookToTop(id: id, movedAt: timestamp) else {
            throw BookshelfManagementError.bookNotFound(id)
        }
        try load()
        recordBookActionTrace(
            action: "移到书架顶部",
            books: [moved],
            title: "≡ 移到顶部：\(moved.title)",
            detail: "◇排序:\(moved.customOrder)"
        )
    }

    @discardableResult
    public func deleteBooks(ids: Set<String>) throws -> [SourceCallbackPlan] {
        let selected = try repository.shelfBooks().filter { ids.contains($0.id) }
        let sourceRecords = try repository.bookSourceRecords()
        let planner = BookshelfSourceCallbackPlanner()
        let plans = selected.compactMap {
            planner.plan(event: .delBookShelf, sourceRecords: sourceRecords, book: $0)
        }
        var callbackTrace = SourceTrace()
        let executionResults = SourceCallbackExecutor().execute(plans, trace: &callbackTrace)
        try repository.deleteShelfBooks(ids: Array(ids))
        try load()
        lastSourceCallbackPlans = plans
        lastSourceCallbackExecutionResults = executionResults
        lastSourceCallbackTrace = callbackTrace
        recordDeleteBooksActionTrace(books: selected, callbackTrace: callbackTrace)
        return plans
    }

    @discardableResult
    public func handleSourceActionCallback(
        event: SourceCallbackEvent,
        bookID: String,
        chapter: SourceChapter? = nil,
        result: String? = nil
    ) throws -> BookshelfSourceActionCallbackResult {
        guard let book = try repository.shelfBooks().first(where: { $0.id == bookID }) else {
            throw BookshelfManagementError.bookNotFound(bookID)
        }
        var resolver = BookshelfSourceActionCallbackResolver(repository: repository)
        let callbackResult = try resolver.handle(
            event: event,
            book: book,
            chapter: chapter,
            result: result
        )
        lastSourceCallbackPlans = callbackResult.callbackPlan.map { [$0] } ?? []
        lastSourceCallbackExecutionResults = callbackResult.callbackExecutionResult.map { [$0] } ?? []
        lastSourceCallbackTrace = callbackResult.trace
        return callbackResult
    }

    public func deleteGroup(id: String, moveBooksToGroupID: String? = nil) throws {
        let group = try repository.bookshelfGroups().first { $0.id == id }
        let affectedCount = try repository.shelfBooks()
            .filter { CompatibilityRepository.bookshelfGroupID($0.groupID, contains: id) }
            .count
        let targetGroupName = try bookshelfGroupName(id: moveBooksToGroupID)
        try repository.deleteBookshelfGroup(id: id, moveBooksToGroupID: moveBooksToGroupID)
        if selectedGroupID == id {
            selectedGroupID = nil
        }
        try load()
        if let group {
            recordGroupActionTrace(
                action: "删除书架分组",
                group: group,
                affectedBookCount: affectedCount,
                title: "≡ 删除分组：\(group.name)",
                detail: targetGroupName.map { "◇移动到分组:\($0)" } ?? "◇分组内书籍已移出分组"
            )
        }
    }

    public func reorderVisibleBooks() throws {
        let visibleBooks = filteredBooks
        try repository.reorderShelfBooks(ids: visibleBooks.map(\.id))
        try load()
        recordBookActionTrace(
            action: "重排书架列表",
            books: visibleBooks.map { row in
                ShelfBook(
                    id: row.id,
                    title: row.title,
                    author: row.author,
                    sourceID: row.sourceID,
                    sourceName: row.sourceName,
                    bookURL: row.bookURL,
                    groupID: row.groupID
                )
            },
            title: "≡ 重排书架：\(visibleBooks.count)本"
        )
    }

    public func moveBooksReportingErrors(ids: Set<String>, to groupID: String?) {
        runAction { try moveBooks(ids: ids, to: groupID) }
    }

    public func addBooksReportingErrors(ids: Set<String>, to groupID: String) {
        runAction { try addBooks(ids: ids, to: groupID) }
    }

    public func removeBooksReportingErrors(ids: Set<String>, from groupID: String) {
        runAction { try removeBooks(ids: ids, from: groupID) }
    }

    public func setPinnedReportingErrors(ids: Set<String>, pinned: Bool) {
        runAction { try setPinned(ids: ids, pinned: pinned) }
    }

    public func moveBookToTopReportingErrors(id: String) {
        runAction { try moveBookToTop(id: id) }
    }

    public func deleteBooksReportingErrors(ids: Set<String>) {
        runAction { try deleteBooks(ids: ids) }
    }

    public func deleteGroupReportingErrors(id: String) {
        runAction { try deleteGroup(id: id) }
    }

    public func reorderVisibleBooksReportingErrors() {
        runAction { try reorderVisibleBooks() }
    }

    private func runAction(_ action: () throws -> Void) {
        do {
            try action()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private static func variableObject(from variable: JSONValue?) -> [String: JSONValue] {
        if let object = variable?.objectValue {
            return object
        }
        guard let string = variable?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !string.isEmpty,
              let data = string.data(using: .utf8),
              let object = try? RoundTrip.decodeObject(data) else {
            return [:]
        }
        return object
    }

    private static func readConfigObject(from readConfig: JSONValue?) -> [String: JSONValue] {
        variableObject(from: readConfig)
    }

    private static func resolvedLoginURL(for sourceRecord: CompatibilityRepository.StoredBookSource) -> URL? {
        guard let loginURL = sourceRecord.source.loginURL?.trimmedNilIfEmpty else {
            return nil
        }
        let resolved = SourceURLResolver.resolve(
            loginURL,
            bases: [sourceRecord.source.sourceURL, sourceRecord.storageID]
        )
        guard let resolved,
              let url = URL(string: resolved),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }

    private func selectedShelfBooks(ids: Set<String>) throws -> [ShelfBook] {
        guard !ids.isEmpty else {
            throw BookshelfManagementError.noBooksSelected
        }
        let selected = try repository.shelfBooks().filter { ids.contains($0.id) }
        guard !selected.isEmpty else {
            throw BookshelfManagementError.noBooksSelected
        }
        return selected
    }

    private func bookshelfGroupName(id: String?) throws -> String? {
        guard let id = id?.trimmedNilIfEmpty else {
            return "未分组"
        }
        return try repository.bookshelfGroups().first { $0.id == id }?.name ?? id
    }

    private func recordBookActionTrace(
        action: String,
        books: [ShelfBook],
        title: String,
        detail: String? = nil
    ) {
        var trace = SourceTrace()
        let summaryID = "bookshelf-management"
        trace.recordDebug(sourceID: summaryID, message: "⇒\(action):\(books.count)")
        if let detail {
            trace.recordDebug(sourceID: summaryID, message: detail)
        }
        if books.isEmpty {
            trace.recordDebug(sourceID: summaryID, message: "◇未找到匹配书籍", state: -1)
        }
        for book in books {
            trace.recordDebug(
                sourceID: bookTraceID(for: book),
                message: "◇\(action):\(book.title)"
            )
        }
        trace.recordDebug(sourceID: summaryID, message: "└\(action)完成:\(books.count)", state: 1000)
        publishActionTrace(trace, title: title)
    }

    private func recordDeleteBooksActionTrace(books: [ShelfBook], callbackTrace: SourceTrace) {
        var trace = SourceTrace()
        let summaryID = "bookshelf-management"
        trace.recordDebug(sourceID: summaryID, message: "⇒删除书籍:\(books.count)")
        if books.isEmpty {
            trace.recordDebug(sourceID: summaryID, message: "◇未找到匹配书籍", state: -1)
        }
        for book in books {
            trace.recordDebug(
                sourceID: bookTraceID(for: book),
                message: "◇删除书籍:\(book.title)"
            )
        }
        if !callbackTrace.events.isEmpty {
            trace.recordDebug(sourceID: summaryID, message: "◇书源删除回调:\(callbackTrace.events.count)条")
            trace = SourceTrace(events: trace.events + callbackTrace.events)
        }
        trace.recordDebug(sourceID: summaryID, message: "└删除书籍完成:\(books.count)", state: 1000)
        publishActionTrace(trace, title: "≡ 删除书籍：\(books.count)本")
    }

    private func recordGroupActionTrace(
        action: String,
        group: BookshelfGroup,
        affectedBookCount: Int?,
        title: String,
        detail: String? = nil
    ) {
        var trace = SourceTrace()
        let sourceID = "bookshelf-group-\(group.id)"
        trace.recordDebug(sourceID: sourceID, message: "⇒\(action):\(group.name)")
        if let affectedBookCount {
            trace.recordDebug(sourceID: sourceID, message: "◇影响书籍:\(affectedBookCount)本")
        }
        if let detail {
            trace.recordDebug(sourceID: sourceID, message: detail)
        }
        trace.recordDebug(sourceID: sourceID, message: "└\(action)完成:\(group.name)", state: 1000)
        publishActionTrace(trace, title: title)
    }

    private func publishActionTrace(_ trace: SourceTrace, title: String) {
        guard !trace.events.isEmpty else {
            return
        }
        lastActionTrace = trace
        lastActionTraceTitle = title
    }

    private func bookTraceID(for book: ShelfBook) -> String {
        book.sourceID?.trimmedNilIfEmpty ?? book.bookURL?.trimmedNilIfEmpty ?? book.id
    }

    private static func iso8601Now() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    private func summary(
        for result: BookshelfBatchSourceSwitchResult,
        targetSourceID: String
    ) -> BookshelfBatchSourceSwitchSummary {
        let targetName = sourceOptions.first { option in
            option.id == targetSourceID || option.sourceID == targetSourceID
        }?.name ?? targetSourceID
        return BookshelfBatchSourceSwitchSummary(
            targetSourceID: targetSourceID,
            targetSourceName: targetName,
            switchedCount: result.switchedBooks.count,
            skippedCount: result.skippedBookIDs.count,
            failureCount: result.failures.count
        )
    }
}

public enum BookshelfManagementError: Error, LocalizedError, Equatable {
    case groupNotFound(String)
    case bookNotFound(String)
    case noBooksSelected

    public var errorDescription: String? {
        switch self {
        case .groupNotFound(let id):
            return "未找到书架分组：\(id)"
        case .bookNotFound(let id):
            return "未找到书架书籍：\(id)"
        case .noBooksSelected:
            return "请先选择要操作的书籍。"
        }
    }
}

public struct BookshelfManagementView: View {
    @ObservedObject private var viewModel: BookshelfManagementViewModel
    private let onSourceTrace: ((SourceTrace, String) -> Void)?
    @State private var selectedBookIDs = Set<String>()
    @State private var isEditingGroup = false
    @State private var isEditingBook = false
    @State private var isChoosingSource = false
    @State private var isBatchSwitching = false
    @State private var isBatchRestoring = false
    @State private var batchSwitchSummary: BookshelfBatchSourceSwitchSummary?
    @State private var batchRestoreSummary: BookshelfBatchSourceRestoreSummary?
    @State private var groupDraft = BookshelfGroupEditorDraft()
    @State private var bookDraft = ShelfBookEditorDraft()
    @State private var showsError = false
    @State private var showsBatchSwitchSummary = false
    @State private var showsBatchRestoreSummary = false

    public init(
        viewModel: BookshelfManagementViewModel,
        onSourceTrace: ((SourceTrace, String) -> Void)? = nil
    ) {
        self.viewModel = viewModel
        self.onSourceTrace = onSourceTrace
    }

    public var body: some View {
        Group {
            content
                .navigationTitle("书架管理")
                .toolbar { toolbarContent }
                .sheet(isPresented: $isEditingGroup) {
                    BookshelfGroupEditorView(
                        draft: $groupDraft,
                        onCancel: { isEditingGroup = false },
                        onSave: { draft in
                            viewModel.saveGroupDraftReportingErrors(draft)
                            if viewModel.errorMessage == nil {
                                publishLastActionTrace()
                                isEditingGroup = false
                            }
                        }
                    )
                }
                .sheet(isPresented: $isEditingBook) {
                    ShelfBookEditorView(
                        draft: $bookDraft,
                        groups: viewModel.groups,
                        onCancel: { isEditingBook = false },
                        onSave: { draft in
                            viewModel.saveBookDraftReportingErrors(draft)
                            if viewModel.errorMessage == nil {
                                publishLastActionTrace()
                                isEditingBook = false
                            }
                        }
                    )
                }
                .sheet(isPresented: $isChoosingSource) {
                    BookshelfBatchSourceSwitchPickerView(
                        sources: viewModel.enabledSourceOptions,
                        selectedCount: selectedBookIDs.count,
                        delaySeconds: viewModel.batchSourceSwitchDelaySeconds,
                        isWorking: isBatchSwitching,
                        onCancel: { isChoosingSource = false },
                        onDelayChange: { seconds in
                            viewModel.saveBatchSourceSwitchDelaySecondsReportingErrors(seconds)
                        },
                        onSelect: { source in
                            batchSwitch(to: source)
                        }
                    )
                }
                .task {
                    viewModel.loadReportingErrors()
                }
                .onChange(of: viewModel.errorMessage) { message in
                    showsError = message != nil
                }
                .alert("错误", isPresented: $showsError) {
                    Button("确定") {
                        viewModel.errorMessage = nil
                    }
                } message: {
                    Text(viewModel.errorMessage ?? "")
                }
                .alert("批量换源", isPresented: $showsBatchSwitchSummary) {
                    Button("确定") {}
                } message: {
                    if let batchSwitchSummary {
                        Text("完成 \(batchSwitchSummary.switchedCount) 本，跳过 \(batchSwitchSummary.skippedCount) 本，失败 \(batchSwitchSummary.failureCount) 本。")
                    }
                }
                .alert("批量还源", isPresented: $showsBatchRestoreSummary) {
                    Button("确定") {}
                } message: {
                    if let batchRestoreSummary {
                        Text("还原 \(batchRestoreSummary.restoredCount) 本，跳过 \(batchRestoreSummary.skippedCount) 本，失败 \(batchRestoreSummary.failureCount) 本。")
                    }
                }
        }
    }

    private var content: some View {
        ReadManagementScaffold {
            searchBar
            sortPicker
        } content: {
            List(selection: $selectedBookIDs) {
                groupsSection
                booksSection
            }
        }
    }

    private var searchBar: some View {
        ReadManagementSearchBar(text: $viewModel.searchText)
    }

    private var sortPicker: some View {
        Picker("排序", selection: Binding(
            get: { viewModel.sortMode },
            set: { viewModel.changeSortMode($0) }
        )) {
            Text("自定义").tag(BookshelfSortMode.custom)
            Text("标题").tag(BookshelfSortMode.title)
            Text("更新").tag(BookshelfSortMode.updatedAt)
            Text("阅读").tag(BookshelfSortMode.lastReadAt)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var groupsSection: some View {
        Section("分组") {
            Button {
                viewModel.selectGroup(nil)
            } label: {
                groupLabel(name: "全部书籍", count: viewModel.books.count, selected: viewModel.selectedGroupID == nil)
            }
            ForEach(viewModel.groups) { group in
                Button {
                    viewModel.selectGroup(group.id)
                } label: {
                    groupLabel(
                        name: group.name,
                        count: group.bookCount,
                        selected: viewModel.selectedGroupID == group.id
                    )
                }
                .swipeActions(edge: .trailing) {
                    Button {
                        editGroup(id: group.id)
                    } label: {
                        Label("编辑", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        viewModel.deleteGroupReportingErrors(id: group.id)
                        publishLastActionTrace()
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                }
            }
        }
    }

    private var booksSection: some View {
        Section("书籍") {
            ForEach(viewModel.filteredBooks) { book in
                bookRow(book)
                    .tag(book.id)
            }
        }
    }

    private func groupLabel(name: String, count: Int, selected: Bool) -> some View {
        HStack {
            Label(name, systemImage: selected ? "folder.fill" : "folder")
            Spacer()
            Text("\(count)")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    private func bookRow(_ book: ShelfBookRowState) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: book.isPinned ? "pin.fill" : "book.closed")
                    .foregroundStyle(book.isPinned ? Color.accentColor : Color.secondary)
                Text(book.title)
                    .lineLimit(1)
                Spacer()
            }
            HStack(spacing: 8) {
                if let author = book.author {
                    Text(author)
                }
                if let sourceName = book.sourceName {
                    Text(sourceName)
                }
                if let latest = book.latestChapterTitle {
                    Text(latest)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .padding(.vertical, 3)
        .swipeActions(edge: .trailing) {
            Button {
                viewModel.setPinnedReportingErrors(ids: [book.id], pinned: !book.isPinned)
                publishLastActionTrace()
            } label: {
                Label(book.isPinned ? "取消置顶" : "置顶", systemImage: "pin")
            }
            Button {
                editBook(id: book.id)
            } label: {
                Label("编辑", systemImage: "pencil")
            }
            Button(role: .destructive) {
                deleteBooks(ids: [book.id], traceTitle: "≡ 删除书籍：\(book.title)")
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                groupDraft = BookshelfGroupEditorDraft()
                isEditingGroup = true
            } label: {
                Label("新建分组", systemImage: "folder.badge.plus")
            }
            Button {
                bookDraft = ShelfBookEditorDraft()
                isEditingBook = true
            } label: {
                Label("新建书籍", systemImage: "plus")
            }
            Menu {
                Button {
                    viewModel.setPinnedReportingErrors(ids: selectedBookIDs, pinned: true)
                    publishLastActionTrace()
                } label: {
                    Label("置顶", systemImage: "pin.fill")
                }
                Button {
                    viewModel.setPinnedReportingErrors(ids: selectedBookIDs, pinned: false)
                    publishLastActionTrace()
                } label: {
                    Label("取消置顶", systemImage: "pin.slash")
                }
                Button {
                    viewModel.moveBooksReportingErrors(ids: selectedBookIDs, to: viewModel.selectedGroupID)
                    publishLastActionTrace()
                } label: {
                    Label("移动到当前分组", systemImage: "folder")
                }
                if let selectedGroupID = viewModel.selectedGroupID {
                    Button {
                        viewModel.addBooksReportingErrors(ids: selectedBookIDs, to: selectedGroupID)
                        publishLastActionTrace()
                    } label: {
                        Label("加入当前分组", systemImage: "folder.badge.plus")
                    }
                    Button {
                        viewModel.removeBooksReportingErrors(ids: selectedBookIDs, from: selectedGroupID)
                        publishLastActionTrace()
                    } label: {
                        Label("移出当前分组", systemImage: "folder.badge.minus")
                    }
                }
                Button {
                    viewModel.reorderVisibleBooksReportingErrors()
                    publishLastActionTrace()
                } label: {
                    Label("重排当前列表", systemImage: "arrow.up.arrow.down")
                }
                Button {
                    isChoosingSource = true
                } label: {
                    Label("批量换源", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(viewModel.enabledSourceOptions.isEmpty || isBatchSwitching || isBatchRestoring)
                Button {
                    batchRestore()
                } label: {
                    Label("批量还源", systemImage: "arrow.uturn.backward")
                }
                .disabled(isBatchSwitching || isBatchRestoring)
                Button(role: .destructive) {
                    let deleteCount = selectedBookIDs.count
                    deleteBooks(ids: selectedBookIDs, traceTitle: "≡ 删除书籍：\(deleteCount) 本")
                    selectedBookIDs.removeAll()
                } label: {
                    Label("删除", systemImage: "trash")
                }
            } label: {
                Label("操作", systemImage: "ellipsis.circle")
            }
            .disabled(selectedBookIDs.isEmpty)
        }
    }

    private func editGroup(id: String) {
        do {
            groupDraft = try viewModel.groupDraft(for: id)
            isEditingGroup = true
            viewModel.errorMessage = nil
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func editBook(id: String) {
        do {
            bookDraft = try viewModel.bookDraft(for: id)
            isEditingBook = true
            viewModel.errorMessage = nil
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func deleteBooks(ids: Set<String>, traceTitle: String) {
        viewModel.deleteBooksReportingErrors(ids: ids)
        guard viewModel.errorMessage == nil,
              let trace = viewModel.lastActionTrace,
              !trace.events.isEmpty else {
            return
        }
        onSourceTrace?(trace, viewModel.lastActionTraceTitle ?? traceTitle)
    }

    private func publishLastActionTrace() {
        guard viewModel.errorMessage == nil,
              let trace = viewModel.lastActionTrace,
              !trace.events.isEmpty else {
            return
        }
        onSourceTrace?(trace, viewModel.lastActionTraceTitle ?? "≡ 书架操作")
    }

    private func batchSwitch(to source: BookshelfSourceRowState) {
        guard !isBatchSwitching else {
            return
        }
        let ids = selectedBookIDs
        isBatchSwitching = true
        Task {
            defer {
                isBatchSwitching = false
            }
            guard let result = await viewModel.switchBooksReportingErrors(ids: ids, to: source.id) else {
                return
            }
            onSourceTrace?(result.trace, "≡ 批量换源：\(source.name)")
            batchSwitchSummary = viewModel.lastBatchSourceSwitchSummary
            isChoosingSource = false
            showsBatchSwitchSummary = true
        }
    }

    private func batchRestore() {
        guard !isBatchRestoring else {
            return
        }
        let ids = selectedBookIDs
        isBatchRestoring = true
        defer {
            isBatchRestoring = false
        }
        guard let result = viewModel.restoreBooksReportingErrors(ids: ids) else {
            return
        }
        onSourceTrace?(result.trace, "≡ 批量还源")
        batchRestoreSummary = viewModel.lastBatchSourceRestoreSummary
        showsBatchRestoreSummary = true
    }
}

private struct BookshelfBatchSourceSwitchPickerView: View {
    var sources: [BookshelfSourceRowState]
    var selectedCount: Int
    var delaySeconds: Int
    var isWorking: Bool
    var onCancel: () -> Void
    var onDelayChange: (Int) -> Void
    var onSelect: (BookshelfSourceRowState) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section("设置") {
                    Stepper(
                        "换源间隔：\(delaySeconds) 秒",
                        value: Binding(
                            get: { delaySeconds },
                            set: { onDelayChange($0) }
                        ),
                        in: 0...9_999
                    )
                    .disabled(isWorking)
                }
                Section("目标书源") {
                    ForEach(sources) { source in
                        Button {
                            onSelect(source)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "tray.and.arrow.down")
                                    .foregroundStyle(.secondary)
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(source.name)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    HStack(spacing: 8) {
                                        if let group = source.group {
                                            Text(group)
                                        }
                                        Text(source.sourceID)
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                }
                                Spacer()
                                if isWorking {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .disabled(isWorking)
                    }
                }
            }
            .navigationTitle("选择书源")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: onCancel)
                        .disabled(isWorking)
                }
                ToolbarItem(placement: .primaryAction) {
                    Text("\(selectedCount)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct BookshelfGroupEditorView: View {
    @Binding var draft: BookshelfGroupEditorDraft
    var onCancel: () -> Void
    var onSave: (BookshelfGroupEditorDraft) -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField("名称", text: $draft.name)
                Stepper("排序：\(draft.sortOrder)", value: $draft.sortOrder, in: 0...100_000)
            }
            .navigationTitle("分组")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(draft)
                    }
                }
            }
        }
    }
}

private struct ShelfBookEditorView: View {
    @Binding var draft: ShelfBookEditorDraft
    var groups: [BookshelfGroupRowState]
    var onCancel: () -> Void
    var onSave: (ShelfBookEditorDraft) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("书籍") {
                    TextField("标题", text: $draft.title)
                    TextField("作者", text: $draft.author)
                    Toggle("置顶", isOn: $draft.isPinned)
                }
                Section("来源") {
                    TextField("来源 ID", text: $draft.sourceID)
                    TextField("来源名称", text: $draft.sourceName)
                    TextField("书籍 URL", text: $draft.bookURL)
                }
                Section("书架") {
                    Picker("分组", selection: $draft.groupID) {
                        Text("未分组").tag("")
                        ForEach(groups) { group in
                            Text(group.name).tag(group.id)
                        }
                    }
                    Stepper("自定义排序：\(draft.customOrder)", value: $draft.customOrder, in: 0...100_000)
                }
                Section("进度") {
                    TextField("最新章节", text: $draft.latestChapterTitle)
                    TextField("更新时间", text: $draft.updatedAt)
                    TextField("上次阅读时间", text: $draft.lastReadAt)
                }
            }
            .navigationTitle("书架书籍")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(draft)
                    }
                }
            }
        }
    }
}

private extension String {
    var trimmedNilIfEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var bookshelfSearchKey: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive], locale: .current)
    }
}

import Foundation
import ReadCompatibility
import ReadSourceEngine

public enum BookshelfSearchResultAddError: Error, Equatable, LocalizedError, Sendable {
    case missingBookURL

    public var errorDescription: String? {
        switch self {
        case .missingBookURL:
            return "搜索结果缺少书籍链接，无法加入书架。"
        }
    }
}

public struct BookshelfSearchResultAddResult: Sendable {
    public var book: ShelfBook
    public var savedChapterCount: Int
    public var trace: SourceTrace
    public var inheritedProgressID: String?
    public var callbackPlan: SourceCallbackPlan?
    public var callbackExecutionResult: SourceCallbackExecutionResult?

    public init(
        book: ShelfBook,
        savedChapterCount: Int,
        trace: SourceTrace,
        inheritedProgressID: String? = nil,
        callbackPlan: SourceCallbackPlan? = nil,
        callbackExecutionResult: SourceCallbackExecutionResult? = nil
    ) {
        self.book = book
        self.savedChapterCount = savedChapterCount
        self.trace = trace
        self.inheritedProgressID = inheritedProgressID
        self.callbackPlan = callbackPlan
        self.callbackExecutionResult = callbackExecutionResult
    }
}

public struct BookshelfSearchResultAddResolver<Transport: SourceTransport>: Sendable {
    public var repository: CompatibilityRepository
    public var pipeline: SourcePipeline<Transport>

    public init(repository: CompatibilityRepository, transport: Transport) {
        self.repository = repository
        self.pipeline = SourcePipeline(transport: transport)
    }

    public init(repository: CompatibilityRepository, pipeline: SourcePipeline<Transport>) {
        self.repository = repository
        self.pipeline = pipeline
    }

    private struct ResolvedBookInfo: Sendable {
        var book: ShelfBook
        var usedDetailPage: Bool
    }

    @discardableResult
    public mutating func addSearchResult(
        _ result: SourceSearchResult,
        sourceID: String,
        sourceName: String? = nil,
        shelfBookID: String? = nil,
        addedAt: String? = nil
    ) throws -> BookshelfSearchResultAddResult {
        guard let rawBookURL = result.bookURL.trimmedNilIfEmpty else {
            throw BookshelfSearchResultAddError.missingBookURL
        }
        let timestamp = addedAt?.trimmedNilIfEmpty ?? Self.iso8601Now()
        let sourceRecord = try bookSourceRecord(sourceID: sourceID, sourceName: sourceName)
        let bookURL = resolvedResultURL(
            rawBookURL,
            sourceRecord: sourceRecord,
            sourceID: sourceID,
            sourceName: sourceName
        )
        let traceSourceID = traceSourceID(
            sourceRecord: sourceRecord,
            requestedSourceID: sourceID,
            sourceName: sourceName
        )
        pipeline.trace.recordDebug(sourceID: traceSourceID, message: "⇒开始加入书架:\(result.name)")
        if bookURL != rawBookURL {
            pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇修正书籍链接:\(bookURL)")
        }
        if sourceRecord == nil {
            pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇未找到书源，使用搜索结果", state: -1)
        }
        let normalizedResult = resultByResolvingURLs(
            result,
            bookURL: bookURL,
            sourceRecord: sourceRecord,
            sourceID: sourceID,
            sourceName: sourceName
        )
        let resolved = resolvedBook(
            normalizedResult,
            bookURL: bookURL,
            sourceID: sourceID,
            sourceName: sourceName,
            sourceRecord: sourceRecord,
            shelfBookID: shelfBookID,
            timestamp: timestamp
        )
        var book = resolved.book
        if sourceRecord != nil, !resolved.usedDetailPage {
            pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇详情页不可用，使用搜索结果", state: -1)
        }
        let existingBookURLMatch = try repository.shelfBook(bookURL: bookURL) != nil
        var existingShelfHit = existingBookURLMatch
        if let existingBook = try existingSameSourceShelfBook(for: book) {
            pipeline.trace.recordDebug(
                sourceID: traceSourceID,
                message: "◇详情页命中书架:\(existingBook.title)"
            )
            book = bookByMergingExistingShelfState(book, existing: existingBook)
            existingShelfHit = true
        }
        let chapters = resolvedChapters(
            sourceRecord: sourceRecord,
            bookURL: bookURL,
            tocURL: BookshelfAndroidRawJSON.tocURL(from: book.rawAndroidJSON) ?? normalizedResult.tocURL,
            tocHTML: cachedTOCHTML(
                result: normalizedResult,
                bookURL: bookURL,
                tocURL: BookshelfAndroidRawJSON.tocURL(from: book.rawAndroidJSON) ?? normalizedResult.tocURL
            )
        )
        let inheritedProgress = try inheritedProgress(for: book, chapters: chapters)

        if existingBookURLMatch {
            book.lastReadAt = nil
        }
        try repository.addShelfBookByBookURL(book, inheritReaderProgress: false)
        if let storedBook = try repository.shelfBook(bookURL: bookURL) {
            book = storedBook
        }
        var savedChapterCount = 0
        if !chapters.isEmpty {
            savedChapterCount = try repository.replaceShelfBookChapters(
                chapters,
                bookID: book.id,
                sourceID: book.sourceID,
                cachedAt: timestamp
            )
        }
        if savedChapterCount > 0 {
            pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇已保存目录:\(savedChapterCount)章")
        } else {
            pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇目录为空，暂未保存章节", state: -1)
        }
        let savedProgressID: String?
        if let inheritedProgress {
            savedProgressID = try repository.saveReaderProgress(inheritedProgress)
            pipeline.trace.recordDebug(
                sourceID: traceSourceID,
                message: "◇继承阅读进度:\(Self.progressTraceTitle(inheritedProgress))"
            )
        } else {
            savedProgressID = nil
        }
        let callbackPlan = existingShelfHit ? nil : addBookShelfCallbackPlan(sourceRecord: sourceRecord, book: book)
        let callbackExecutionResult: SourceCallbackExecutionResult?
        if let callbackPlan {
            pipeline.trace.recordDebug(
                sourceID: callbackPlan.sourceID ?? sourceID,
                message: "书源回调计划:\(callbackPlan.event.rawValue)"
            )
            callbackExecutionResult = SourceCallbackExecutor().execute(callbackPlan, trace: &pipeline.trace)
        } else {
            callbackExecutionResult = nil
        }
        pipeline.trace.recordDebug(sourceID: traceSourceID, message: "└加入书架完成:\(book.title)", state: 1000)
        return BookshelfSearchResultAddResult(
            book: book,
            savedChapterCount: savedChapterCount,
            trace: pipeline.trace,
            inheritedProgressID: savedProgressID,
            callbackPlan: callbackPlan,
            callbackExecutionResult: callbackExecutionResult
        )
    }

    private mutating func resolvedBook(
        _ result: SourceSearchResult,
        bookURL: String,
        sourceID: String,
        sourceName: String?,
        sourceRecord: CompatibilityRepository.StoredBookSource?,
        shelfBookID: String?,
        timestamp: String
    ) -> ResolvedBookInfo {
        let fallback = fallbackBook(
            result,
            bookURL: bookURL,
            sourceID: sourceID,
            sourceName: sourceName,
            sourceRecord: sourceRecord,
            shelfBookID: shelfBookID,
            timestamp: timestamp
        )
        guard let sourceRecord,
              sourceRecord.source.raw["ruleBookInfo"]?.objectValue != nil
        else {
            return ResolvedBookInfo(book: fallback, usedDetailPage: false)
        }
        let info: SourceBookInfo?
        if let infoHTML = result.infoHTML.trimmedNilIfEmpty {
            info = try? pipeline.bookInfo(
                source: sourceRecord.source,
                bookURL: bookURL,
                body: infoHTML,
                responseURL: bookURL,
                storedVariables: sourceVariables(sourceRecord)
            )
        } else {
            info = nil
        }
        let resolvedInfo = info ?? (try? pipeline.bookInfo(
            source: sourceRecord.source,
            bookURL: bookURL,
            storedVariables: sourceVariables(sourceRecord)
        ))
        guard let info = resolvedInfo else {
            return ResolvedBookInfo(book: fallback, usedDetailPage: false)
        }
        return ResolvedBookInfo(book: ShelfBook(
            id: fallback.id,
            title: info.name.trimmedNilIfEmpty ?? fallback.title,
            author: info.author.trimmedNilIfEmpty ?? fallback.author,
            sourceID: shelfSourceID(sourceRecord: sourceRecord, requestedSourceID: sourceID),
            sourceName: info.sourceName.trimmedNilIfEmpty ?? sourceRecord.source.name.trimmedNilIfEmpty ?? fallback.sourceName,
            bookURL: bookURL,
            groupID: fallback.groupID,
            kind: info.kind.trimmedNilIfEmpty ?? fallback.kind,
            coverURL: info.coverURL.trimmedNilIfEmpty ?? fallback.coverURL,
            intro: info.intro.trimmedNilIfEmpty ?? fallback.intro,
            wordCount: info.wordCount.trimmedNilIfEmpty ?? fallback.wordCount,
            customCoverURL: fallback.customCoverURL,
            customIntro: fallback.customIntro,
            customTag: fallback.customTag,
            canUpdate: fallback.canUpdate,
            readConfig: fallback.readConfig,
            variable: Self.mergedVariableValue(fallback.variable, info.variable),
            rawAndroidJSON: BookshelfAndroidRawJSON.applyingIdentity(
                to: fallback.rawAndroidJSON,
                title: info.name.trimmedNilIfEmpty ?? fallback.title,
                bookURL: bookURL,
                sourceID: shelfSourceID(sourceRecord: sourceRecord, requestedSourceID: sourceID),
                sourceName: info.sourceName.trimmedNilIfEmpty ?? sourceRecord.source.name.trimmedNilIfEmpty ?? fallback.sourceName,
                tocURL: info.tocURL.trimmedNilIfEmpty ?? result.tocURL
            ),
            isPinned: fallback.isPinned,
            customOrder: fallback.customOrder,
            latestChapterTitle: info.latestChapterTitle.trimmedNilIfEmpty ?? fallback.latestChapterTitle,
            updatedAt: info.updateTime.trimmedNilIfEmpty ?? fallback.updatedAt,
            lastReadAt: fallback.lastReadAt
        ), usedDetailPage: true)
    }

    private func fallbackBook(
        _ result: SourceSearchResult,
        bookURL: String,
        sourceID: String,
        sourceName: String?,
        sourceRecord: CompatibilityRepository.StoredBookSource?,
        shelfBookID: String?,
        timestamp: String
    ) -> ShelfBook {
        let fallbackSourceID = sourceRecord.map {
            shelfSourceID(sourceRecord: $0, requestedSourceID: sourceID)
        } ?? sourceID.trimmedNilIfEmpty
        return ShelfBook(
            id: shelfBookID ?? Self.shelfBookID(bookURL: bookURL),
            title: result.name,
            author: result.author.trimmedNilIfEmpty,
            sourceID: fallbackSourceID,
            sourceName: sourceName.trimmedNilIfEmpty,
            bookURL: bookURL,
            kind: result.kind.trimmedNilIfEmpty,
            coverURL: result.coverURL.trimmedNilIfEmpty,
            intro: result.intro.trimmedNilIfEmpty,
            wordCount: result.wordCount.trimmedNilIfEmpty,
            variable: result.variable,
            rawAndroidJSON: BookshelfAndroidRawJSON.applyingIdentity(
                to: nil,
                title: result.name,
                bookURL: bookURL,
                sourceID: fallbackSourceID,
                sourceName: sourceName.trimmedNilIfEmpty,
                tocURL: result.tocURL
            ),
            latestChapterTitle: result.latestChapterTitle.trimmedNilIfEmpty,
            updatedAt: timestamp,
            lastReadAt: timestamp
        )
    }

    private static func mergedVariableValue(_ base: JSONValue?, _ override: JSONValue?) -> JSONValue? {
        guard let overrideObject = override?.objectValue else {
            return base
        }
        var merged = base?.objectValue ?? [:]
        for (key, value) in overrideObject {
            merged[key] = value
        }
        return merged.isEmpty ? nil : .object(merged)
    }

    private func shelfSourceID(
        sourceRecord: CompatibilityRepository.StoredBookSource,
        requestedSourceID: String
    ) -> String {
        let requested = requestedSourceID.trimmedNilIfEmpty
        let storageID = sourceRecord.storageID.trimmedNilIfEmpty
        let sourceURL = sourceRecord.source.sourceURL.trimmedNilIfEmpty
        if let requested,
           let storageID,
           requested == storageID,
           Self.isKeepBothStorageID(storageID, sourceURL: sourceURL) {
            return storageID
        }
        return sourceURL ?? storageID ?? requested ?? sourceRecord.source.name ?? "book-source"
    }

    private static func isKeepBothStorageID(_ storageID: String, sourceURL: String?) -> Bool {
        if let sourceURL {
            return storageID.hasPrefix("\(sourceURL)#import-copy-")
        }
        return storageID.contains("#import-copy-")
    }

    private mutating func resolvedChapters(
        sourceRecord: CompatibilityRepository.StoredBookSource?,
        bookURL: String,
        tocURL: String?,
        tocHTML: String?
    ) -> [SourceChapter] {
        guard let sourceRecord else {
            return []
        }
        if let tocHTML = tocHTML.trimmedNilIfEmpty,
           let chapters = try? pipeline.chapters(
            source: sourceRecord.source,
            bookURL: bookURL,
            tocURL: tocURL ?? bookURL,
            body: tocHTML,
            storedVariables: sourceVariables(sourceRecord)
           ) {
            return chapters
        }
        return (try? pipeline.chapterPages(
            source: sourceRecord.source,
            bookURL: bookURL,
            tocURL: tocURL,
            maxPages: 5,
            storedVariables: sourceVariables(sourceRecord)
        )) ?? []
    }

    private func cachedTOCHTML(
        result: SourceSearchResult,
        bookURL: String,
        tocURL: String?
    ) -> String? {
        if let tocHTML = result.tocHTML.trimmedNilIfEmpty {
            return tocHTML
        }
        guard let infoHTML = result.infoHTML.trimmedNilIfEmpty else {
            return nil
        }
        let resolvedTOCURL = SourceURLResolver.resolve(tocURL, bases: [bookURL])
        return resolvedTOCURL == bookURL ? infoHTML : nil
    }

    private func sourceVariables(_ sourceRecord: CompatibilityRepository.StoredBookSource) -> [String: String] {
        let variable = (try? repository.bookSourceVariable(sourceID: sourceRecord.storageID))
            ?? sourceRecord.source.sourceURL.flatMap { try? repository.bookSourceVariable(sourceID: $0) }
        return BookshelfRuleVariables.variables(bookVariable: nil, sourceVariable: variable)
    }

    private func resultByResolvingURLs(
        _ result: SourceSearchResult,
        bookURL: String,
        sourceRecord: CompatibilityRepository.StoredBookSource?,
        sourceID: String,
        sourceName: String?
    ) -> SourceSearchResult {
        var resolved = result
        resolved.bookURL = bookURL
        resolved.tocURL = SourceURLResolver.resolve(
            result.tocURL,
            bases: resultURLBases(bookURL: bookURL, sourceRecord: sourceRecord, sourceID: sourceID, sourceName: sourceName)
        )
        resolved.coverURL = SourceURLResolver.resolve(
            result.coverURL,
            bases: resultURLBases(bookURL: bookURL, sourceRecord: sourceRecord, sourceID: sourceID, sourceName: sourceName)
        )
        return resolved
    }

    private func resolvedResultURL(
        _ value: String,
        sourceRecord: CompatibilityRepository.StoredBookSource?,
        sourceID: String,
        sourceName: String?
    ) -> String {
        SourceURLResolver.resolveString(
            value,
            bases: resultURLBases(bookURL: nil, sourceRecord: sourceRecord, sourceID: sourceID, sourceName: sourceName)
        )
    }

    private func resultURLBases(
        bookURL: String?,
        sourceRecord: CompatibilityRepository.StoredBookSource?,
        sourceID: String,
        sourceName: String?
    ) -> [String?] {
        [
            bookURL,
            sourceRecord?.source.sourceURL,
            sourceRecord?.storageID,
            sourceID,
            sourceName
        ]
    }

    private func existingSameSourceShelfBook(for book: ShelfBook) throws -> ShelfBook? {
        guard let sourceID = book.sourceID.trimmedNilIfEmpty else {
            return nil
        }
        let titleKey = book.title.bookshelfSearchAddKey
        guard !titleKey.isEmpty else {
            return nil
        }
        let authorKey = book.author.trimmedNilIfEmpty?.bookshelfSearchAddKey
        let sourceKey = sourceID.bookshelfSearchAddKey
        return try repository.shelfBooks().first { stored in
            guard stored.sourceID.trimmedNilIfEmpty?.bookshelfSearchAddKey == sourceKey,
                  stored.title.bookshelfSearchAddKey == titleKey else {
                return false
            }
            guard let authorKey else {
                return stored.author.trimmedNilIfEmpty == nil
            }
            return stored.author.trimmedNilIfEmpty?.bookshelfSearchAddKey == authorKey
        }
    }

    private func bookByMergingExistingShelfState(_ book: ShelfBook, existing: ShelfBook) -> ShelfBook {
        var merged = book
        merged.id = existing.id
        if merged.customOrder == 0 {
            merged.customOrder = existing.customOrder
        }
        merged.lastReadAt = existing.lastReadAt ?? merged.lastReadAt
        let inheritedRawAndroidJSON = merged.rawAndroidJSON == nil && existing.rawAndroidJSON != nil
        merged.mergeAndroidCustomMetadata(from: existing)
        if inheritedRawAndroidJSON {
            merged.rawAndroidJSON = BookshelfAndroidRawJSON.applyingIdentity(
                to: merged.rawAndroidJSON,
                title: merged.title,
                bookURL: merged.bookURL,
                sourceID: merged.sourceID,
                sourceName: merged.sourceName,
                tocURL: nil
            )
        }
        return merged
    }

    private func addBookShelfCallbackPlan(
        sourceRecord: CompatibilityRepository.StoredBookSource?,
        book: ShelfBook
    ) -> SourceCallbackPlan? {
        guard let sourceRecord else {
            return nil
        }
        return SourceCallbackPlanner().plan(
            event: .addBookShelf,
            source: sourceRecord.source,
            sourceID: sourceRecord.source.sourceURL?.trimmedNilIfEmpty ?? sourceRecord.storageID,
            book: BookshelfSourceCallbackPlanner.bookPayload(book)
        )
    }

    private func inheritedProgress(for book: ShelfBook, chapters: [SourceChapter]) throws -> ReaderProgressEnvelope? {
        guard let bookURL = book.bookURL?.trimmedNilIfEmpty else {
            return nil
        }
        let resolver = ReaderProgressResumeResolver()
        guard let latestProgress = resolver.latestProgress(
            from: try repository.readerProgressRecords(bookTitle: book.title, author: book.author),
            bookTitle: book.title,
            author: book.author
        ) else {
            return nil
        }
        let migrated = latestProgress.copyingBookIdentity(title: book.title, author: book.author, bookURL: bookURL)
        guard !chapters.isEmpty else {
            return migrated
        }
        let plan = resolver.plan(progress: latestProgress, chapters: chapters)
        return migrated.copyingResumePlan(plan)
    }

    private func bookSourceRecord(
        sourceID: String,
        sourceName: String?
    ) throws -> CompatibilityRepository.StoredBookSource? {
        let trimmedSourceID = sourceID.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSourceName = sourceName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let records = try repository.bookSourceRecords()
        if let exact = records.first(where: { record in
            record.storageID.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedSourceID
                || record.source.sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedSourceID
        }) {
            return exact
        }
        return records.first { record in
            trimmedSourceName.map { record.source.name?.trimmingCharacters(in: .whitespacesAndNewlines) == $0 } == true
        }
    }

    private func traceSourceID(
        sourceRecord: CompatibilityRepository.StoredBookSource?,
        requestedSourceID: String,
        sourceName: String?
    ) -> String {
        sourceRecord?.source.sourceURL?.trimmedNilIfEmpty
            ?? sourceRecord?.storageID.trimmedNilIfEmpty
            ?? requestedSourceID.trimmedNilIfEmpty
            ?? sourceName.trimmedNilIfEmpty
            ?? "bookshelf-search-add"
    }

    private static func shelfBookID(bookURL: String) -> String {
        ["source-search", bookURL].joined(separator: "\u{1F}")
    }

    private static func iso8601Now() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    private static func progressTraceTitle(_ progress: ReaderProgressEnvelope) -> String {
        progress.chapterTitle?.trimmedNilIfEmpty ?? "第\(progress.chapterIndex)章"
    }
}

private extension Optional where Wrapped == String {
    var trimmedNilIfEmpty: String? {
        guard let value = self?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }
}

private extension String {
    var trimmedNilIfEmpty: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    var bookshelfSearchAddKey: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive], locale: .current)
    }
}

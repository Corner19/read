import Foundation
import ReadSourceEngine

public enum BookshelfBatchSourceSwitchError: Error, Equatable, LocalizedError, Sendable {
    case targetSourceNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .targetSourceNotFound(let sourceID):
            return "未找到目标书源：\(sourceID)"
        }
    }
}

public struct BookshelfBatchSourceSwitchFailure: Codable, Equatable, Sendable {
    public var bookID: String
    public var title: String
    public var message: String

    public init(bookID: String, title: String, message: String) {
        self.bookID = bookID
        self.title = title
        self.message = message
    }
}

public struct BookshelfBatchSourceSwitchDelayPlan: Codable, Equatable, Sendable {
    public var bookID: String
    public var title: String
    public var sequence: Int
    public var delaySeconds: Int

    public init(bookID: String, title: String, sequence: Int, delaySeconds: Int) {
        self.bookID = bookID
        self.title = title
        self.sequence = sequence
        self.delaySeconds = delaySeconds
    }
}

public struct BookshelfBatchSourceSwitchResult: Sendable {
    public var switchedBooks: [ShelfBook]
    public var histories: [SourceSwitchHistoryEntry]
    public var failures: [BookshelfBatchSourceSwitchFailure]
    public var skippedBookIDs: [String]
    public var delayPlans: [BookshelfBatchSourceSwitchDelayPlan]
    public var trace: SourceTrace

    public init(
        switchedBooks: [ShelfBook],
        histories: [SourceSwitchHistoryEntry],
        failures: [BookshelfBatchSourceSwitchFailure],
        skippedBookIDs: [String],
        delayPlans: [BookshelfBatchSourceSwitchDelayPlan] = [],
        trace: SourceTrace
    ) {
        self.switchedBooks = switchedBooks
        self.histories = histories
        self.failures = failures
        self.skippedBookIDs = skippedBookIDs
        self.delayPlans = delayPlans
        self.trace = trace
    }
}

public struct BookshelfBatchSourceSwitchResolver<Transport: SourceTransport>: Sendable {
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

    @discardableResult
    public mutating func switchBooks(
        _ books: [ShelfBook],
        to targetSourceID: String,
        settingsID: String = "default",
        switchedAt: String? = nil,
        delayHandler: (@Sendable (Int) -> Void)? = nil
    ) throws -> BookshelfBatchSourceSwitchResult {
        let sourceRecords = try repository.bookSourceRecords()
        guard let targetRecord = sourceRecord(matching: targetSourceID, in: sourceRecords) else {
            throw BookshelfBatchSourceSwitchError.targetSourceNotFound(targetSourceID)
        }

        let targetID = sourceID(for: targetRecord)
        let targetName = targetRecord.source.name.trimmedNilIfEmpty ?? targetID
        let timestamp = switchedAt ?? Self.iso8601Now()
        let matcher = SourceSwitchMatcher(rankingPreferences: try repository.sourceSwitchRankingPreferences(settingsID: settingsID))
        var switchedBooks = [ShelfBook]()
        var histories = [SourceSwitchHistoryEntry]()
        var failures = [BookshelfBatchSourceSwitchFailure]()
        var skippedBookIDs = [String]()
        var delayPlans = [BookshelfBatchSourceSwitchDelayPlan]()
        let batchDelaySeconds = try repository.sourceSwitchBatchDelaySeconds(settingsID: settingsID)
        var attemptedBookCount = 0

        pipeline.trace.recordDebug(sourceID: targetID, message: "⇒开始批量换源到:\(targetName)")
        for (index, book) in books.enumerated() {
            pipeline.trace.recordDebug(sourceID: targetID, message: "◇批量换源进度:\(index + 1)/\(books.count) \(book.title)")

            if let skipReason = switchSkipReason(book, targetSourceID: targetID, targetStorageID: targetRecord.storageID) {
                skippedBookIDs.append(book.id)
                pipeline.trace.recordDebug(
                    sourceID: book.sourceID.trimmedNilIfEmpty ?? book.id,
                    message: "◇批量换源跳过:\(book.title)，\(skipReason)"
                )
                continue
            }

            attemptedBookCount += 1
            if attemptedBookCount > 1, batchDelaySeconds > 0 {
                let plan = BookshelfBatchSourceSwitchDelayPlan(
                    bookID: book.id,
                    title: book.title,
                    sequence: attemptedBookCount,
                    delaySeconds: batchDelaySeconds
                )
                delayPlans.append(plan)
                pipeline.trace.recordDebug(
                    sourceID: targetID,
                    message: "◇批量换源延迟:\(batchDelaySeconds)秒 \(book.title)",
                    elapsedMilliseconds: batchDelaySeconds * 1_000
                )
                delayHandler?(batchDelaySeconds)
            }

            do {
                let currentChapter = try currentChapter(for: book)
                let storedVariables = BookshelfRuleVariables.variables(
                    bookVariable: book.variable,
                    sourceVariable: sourceVariable(for: targetRecord)
                )
                let searchResult: SourceSearchResult
                if let cachedResult = try cachedSearchResult(
                    for: book,
                    targetSourceID: targetID,
                    targetStorageID: targetRecord.storageID
                ) {
                    searchResult = cachedResult
                    pipeline.trace.recordDebug(sourceID: targetID, message: "◇批量换源缓存命中:\(book.title)")
                } else {
                    let searchResults = try pipeline.search(
                        source: targetRecord.source,
                        keyword: book.title,
                        storedVariables: storedVariables
                    )
                    guard let preciseSearchResult = preciseResult(for: book, results: searchResults) else {
                        throw SourceRuleError.missingRule("bookUrl")
                    }
                    searchResult = preciseSearchResult
                }
                guard let bookURL = searchResult.bookURL.trimmedNilIfEmpty else {
                    throw SourceRuleError.missingRule("bookUrl")
                }

                let searchTOCURL = SourceURLResolver.resolve(
                    searchResult.tocURL,
                    bases: [bookURL, targetRecord.source.sourceURL]
                )
                let bookInfo = try loadBookInfoIfNeededForBatchSwitch(
                    source: targetRecord.source,
                    bookURL: bookURL,
                    searchTOCURL: searchTOCURL,
                    storedVariables: storedVariables
                )
                let tocURL = SourceURLResolver.resolve(
                    bookInfo?.tocURL,
                    bases: [bookURL, targetRecord.source.sourceURL]
                ) ?? searchTOCURL
                let chapters = try pipeline.chapterPages(
                    source: targetRecord.source,
                    bookURL: bookURL,
                    tocURL: tocURL,
                    maxPages: 5,
                    storedVariables: storedVariables
                )
                guard !chapters.isEmpty else {
                    throw SourceRuleError.missingRule("ruleToc")
                }

                let candidate = SourceSwitchCandidate(
                    sourceID: targetID,
                    sourceName: bookInfo?.sourceName.trimmedNilIfEmpty ?? targetRecord.source.name.trimmedNilIfEmpty,
                    sourceGroup: targetRecord.source.group.trimmedNilIfEmpty,
                    sourceOrder: targetRecord.source.raw["customOrder"]?.numberValue.map(Int.init) ?? 0,
                    bookName: bookInfo?.name.trimmedNilIfEmpty ?? searchResult.name,
                    author: bookInfo?.author.trimmedNilIfEmpty ?? searchResult.author.trimmedNilIfEmpty,
                    bookURL: bookURL,
                    tocURL: tocURL,
                    kind: bookInfo?.kind.trimmedNilIfEmpty ?? searchResult.kind.trimmedNilIfEmpty,
                    coverURL: bookInfo?.coverURL.trimmedNilIfEmpty ?? searchResult.coverURL.trimmedNilIfEmpty,
                    intro: bookInfo?.intro.trimmedNilIfEmpty ?? searchResult.intro.trimmedNilIfEmpty,
                    wordCount: bookInfo?.wordCount.trimmedNilIfEmpty ?? searchResult.wordCount.trimmedNilIfEmpty,
                    latestChapterTitle: bookInfo?.latestChapterTitle.trimmedNilIfEmpty ?? searchResult.latestChapterTitle.trimmedNilIfEmpty,
                    updatedAt: bookInfo?.updateTime.trimmedNilIfEmpty,
                    chapters: chapters
                )
                let chapterMatch = matcher.matchChapter(
                    title: currentChapter?.title ?? book.latestChapterTitle,
                    in: chapters
                )
                let switchResult = SourceSwitchResult(
                    candidate: candidate,
                    bookTitleScore: 1,
                    authorScore: book.author.trimmedNilIfEmpty == nil || normalized(book.author) == normalized(candidate.author) ? 1 : 0,
                    chapterMatch: chapterMatch,
                    totalScore: 1
                )
                let history = try repository.recordSourceSwitch(
                    book: book,
                    result: switchResult,
                    currentChapter: currentChapter,
                    id: "\(book.id):batch-source-switch:\(timestamp)",
                    switchedAt: timestamp
                )
                histories.append(history)
                switchedBooks.append(switchedBook(from: book, history: history))
                pipeline.trace.recordDebug(sourceID: targetID, message: "└批量换源完成:\(book.title)", state: 1000)
            } catch {
                failures.append(BookshelfBatchSourceSwitchFailure(
                    bookID: book.id,
                    title: book.title,
                    message: debugMessage(for: error)
                ))
                pipeline.trace.recordDebug(
                    sourceID: book.sourceID.trimmedNilIfEmpty ?? book.id,
                    message: "└批量换源失败:\(debugMessage(for: error))",
                    state: -1
                )
            }
        }

        return BookshelfBatchSourceSwitchResult(
            switchedBooks: switchedBooks,
            histories: histories,
            failures: failures,
            skippedBookIDs: skippedBookIDs,
            delayPlans: delayPlans,
            trace: pipeline.trace
        )
    }

    private mutating func loadBookInfoIfNeededForBatchSwitch(
        source: BookSourceEnvelope,
        bookURL: String,
        searchTOCURL: String?,
        storedVariables: [String: String]
    ) throws -> SourceBookInfo? {
        guard searchTOCURL?.trimmedNilIfEmpty == nil else {
            return nil
        }
        return try pipeline.bookInfo(
            source: source,
            bookURL: bookURL,
            storedVariables: storedVariables
        )
    }

    private func sourceRecord(
        matching sourceID: String,
        in records: [CompatibilityRepository.StoredBookSource]
    ) -> CompatibilityRepository.StoredBookSource? {
        let trimmed = sourceID.trimmingCharacters(in: .whitespacesAndNewlines)
        return records.first { record in
            record.storageID == sourceID
                || record.storageID == trimmed
                || record.source.sourceURL == sourceID
                || record.source.sourceURL == trimmed
        }
    }

    private func sourceID(for record: CompatibilityRepository.StoredBookSource) -> String {
        record.source.sourceURL.trimmedNilIfEmpty ?? record.storageID
    }

    private func switchSkipReason(_ book: ShelfBook, targetSourceID: String, targetStorageID: String) -> String? {
        guard let sourceID = book.sourceID.trimmedNilIfEmpty else {
            return "缺少当前书源"
        }
        if isLocalSourceID(sourceID) || isLocalBookURL(book.bookURL) {
            return "本地书籍"
        }
        if sourceID == targetSourceID || sourceID == targetStorageID {
            return "目标书源相同"
        }
        return nil
    }

    private func preciseResult(for book: ShelfBook, results: [SourceSearchResult]) -> SourceSearchResult? {
        let title = normalized(book.title)
        let author = normalized(book.author)
        return results.first { result in
            guard normalized(result.name) == title else {
                return false
            }
            return author.isEmpty || normalized(result.author) == author
        }
    }

    private func cachedSearchResult(
        for book: ShelfBook,
        targetSourceID: String,
        targetStorageID: String
    ) throws -> SourceSearchResult? {
        try repository.sourceSearchHitsForSourceSwitch(
            bookTitle: book.title,
            author: book.author,
            checksAuthor: true,
            enabledOnly: false
        ).first { hit in
            (hit.sourceID == targetSourceID || hit.sourceID == targetStorageID)
                && hit.result.bookURL.trimmedNilIfEmpty != nil
        }?.result
    }

    private func currentChapter(for book: ShelfBook) throws -> SourceChapter? {
        let savedChapters = try repository.shelfBookChapters(bookID: book.id, sourceID: book.sourceID)
        if !savedChapters.isEmpty {
            let progress = ReaderProgressResumeResolver().latestProgress(
                from: try repository.readerProgressRecords(),
                bookTitle: book.title,
                author: book.author
            )
            return ShelfBookChapterResolver().currentChapter(chapters: savedChapters, progress: progress)
        }
        guard let latest = book.latestChapterTitle.trimmedNilIfEmpty else {
            return nil
        }
        return SourceChapter(title: latest, order: 0)
    }

    private func sourceVariable(for sourceRecord: CompatibilityRepository.StoredBookSource) -> String? {
        (try? repository.bookSourceVariable(sourceID: sourceRecord.storageID))
            ?? sourceRecord.source.sourceURL.flatMap { try? repository.bookSourceVariable(sourceID: $0) }
    }

    private func switchedBook(from book: ShelfBook, history: SourceSwitchHistoryEntry) -> ShelfBook {
        let target = history.to
        return ShelfBook(
            id: book.id,
            title: target.bookTitle ?? book.title,
            author: target.author,
            sourceID: target.sourceID,
            sourceName: target.sourceName,
            bookURL: target.bookURL,
            groupID: book.groupID,
            kind: target.kind,
            coverURL: target.coverURL,
            intro: target.intro,
            wordCount: target.wordCount,
            customCoverURL: book.customCoverURL,
            customIntro: book.customIntro,
            customTag: book.customTag,
            canUpdate: book.canUpdate,
            readConfig: book.readConfig,
            variable: target.variable ?? book.variable,
            rawAndroidJSON: BookshelfAndroidRawJSON.applyingIdentity(
                to: book.rawAndroidJSON,
                pointer: target,
                fallbackTitle: book.title,
                clearingUpdateError: true
            ),
            isPinned: book.isPinned,
            customOrder: book.customOrder,
            latestChapterTitle: target.latestChapterTitle,
            updatedAt: target.updatedAt,
            lastReadAt: book.lastReadAt
        )
    }

    private func debugMessage(for error: Error) -> String {
        if let localized = error as? LocalizedError,
           let description = localized.errorDescription,
           !description.isEmpty {
            return description
        }
        return String(describing: error)
    }

    private func normalized(_ value: String?) -> String {
        value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased() ?? ""
    }

    private func isLocalSourceID(_ sourceID: String) -> Bool {
        let normalized = sourceID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized == "loc_book" || normalized == "local"
    }

    private func isLocalBookURL(_ bookURL: String?) -> Bool {
        guard let trimmed = bookURL?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return false
        }
        let scheme = URLComponents(string: trimmed)?.scheme?.lowercased()
        return scheme == "file" || scheme == "local"
    }

    private static func iso8601Now() -> String {
        ISO8601DateFormatter().string(from: Date())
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
}

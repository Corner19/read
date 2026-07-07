import Foundation
import ReadSourceEngine

public struct BookshelfAutoSourceSwitchResult: Sendable {
    public var book: ShelfBook
    public var history: SourceSwitchHistoryEntry
    public var sourceSwitchResult: SourceSwitchResult
    public var chapter: SourceChapter
    public var content: SourceChapterContent
    public var cachedChapter: CachedChapter
    public var batch: SourceSwitchBatchResult
    public var trace: SourceTrace

    public init(
        book: ShelfBook,
        history: SourceSwitchHistoryEntry,
        sourceSwitchResult: SourceSwitchResult,
        chapter: SourceChapter,
        content: SourceChapterContent,
        cachedChapter: CachedChapter,
        batch: SourceSwitchBatchResult,
        trace: SourceTrace
    ) {
        self.book = book
        self.history = history
        self.sourceSwitchResult = sourceSwitchResult
        self.chapter = chapter
        self.content = content
        self.cachedChapter = cachedChapter
        self.batch = batch
        self.trace = trace
    }
}

public struct BookshelfAutoSourceSwitchResolver<Transport: SourceTransport>: Sendable {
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
    public mutating func switchSourceIfReadable(
        book: ShelfBook,
        currentChapter: SourceChapter? = nil,
        settingsID: String = "default",
        historyID: String = UUID().uuidString,
        switchedAt: String? = nil,
        maxContentPages: Int = 5
    ) throws -> BookshelfAutoSourceSwitchResult? {
        let traceSourceID = book.sourceID.trimmedNilIfEmpty ?? book.id
        guard try repository.autoSourceSwitchEnabled(settingsID: settingsID) else {
            pipeline.trace.recordDebug(sourceID: traceSourceID, message: "◇自动换源已关闭")
            return nil
        }

        let sourceRecords = try repository.bookSourceRecords()
        guard !sourceRecords.isEmpty else {
            pipeline.trace.recordDebug(sourceID: traceSourceID, message: "└自动换源失败:没有可用书源", state: -1)
            return nil
        }

        let resolvedCurrentChapter = try currentChapter ?? self.currentChapter(for: book)
        let sources = sourceRecords.map(\.source)
        let rankingPreferences = try repository.sourceSwitchRankingPreferences(settingsID: settingsID)
        var coordinator = SourceSwitchCoordinator(
            pipeline: pipeline,
            matcher: SourceSwitchMatcher(rankingPreferences: rankingPreferences)
        )
        let options = try repository.sourceSwitchOptions(
            settingsID: settingsID,
            baseOptions: SourceSwitchCoordinatorOptions(
                searchOptions: SourceSearchOptions(
                    page: 1,
                    enabledOnly: true,
                    deduplicatesResults: false,
                    precisionSearch: true
                ),
                maxSearchHits: 20,
                maxTOCPages: 3,
                loadsBookInfoWhenAvailable: true,
                loadsTOCWhenAvailable: true,
                loadsChapterWordCountWhenAvailable: false,
                filtersSearchResultsByBookIdentity: true,
                checksAuthorInSearchResults: true
            )
        )
        let storedVariablesBySourceID = try sourceVariablesBySourceID(sourceRecords: sourceRecords)
        let cachedSearchHits = try repository.sourceSearchHitsForSourceSwitch(
            bookTitle: book.title,
            author: book.author,
            groups: options.searchOptions.groups,
            checksAuthor: options.checksAuthorInSearchResults,
            enabledOnly: options.searchOptions.enabledOnly
        )
        let batch = coordinator.candidates(
            sources: sources,
            request: SourceSwitchRequest(
                currentSourceID: book.sourceID.trimmedNilIfEmpty,
                currentBookURL: book.bookURL.trimmedNilIfEmpty,
                bookTitle: book.title,
                author: book.author,
                currentChapterTitle: resolvedCurrentChapter?.title ?? book.latestChapterTitle,
                storedVariables: BookshelfRuleVariables.variables(from: book.variable)
            ),
            options: options,
            storedVariablesBySourceID: storedVariablesBySourceID,
            cachedSearchHits: cachedSearchHits
        )
        pipeline = coordinator.pipeline

        for result in batch.rankedResults {
            guard let chapter = result.chapterMatch.matchedChapter,
                  let chapterURL = chapter.url.trimmedNilIfEmpty,
                  let sourceRecord = sourceRecord(for: result.candidate, in: sourceRecords)
            else {
                pipeline.trace.recordDebug(
                    sourceID: result.candidate.sourceID,
                    message: "└自动换源候选失败:missingChapter",
                    state: -1
                )
                continue
            }

            let resolvedSourceID = sourceRecord.source.sourceURL.trimmedNilIfEmpty ?? sourceRecord.storageID
            do {
                pipeline.trace.recordDebug(
                    sourceID: resolvedSourceID,
                    message: "◇自动换源验证正文:\(chapter.title)"
                )
                let content = try pipeline.contentPages(
                    source: sourceRecord.source,
                    chapterURL: chapterURL,
                    maxPages: maxContentPages,
                    storedVariables: BookshelfRuleVariables.variables(
                        bookVariable: book.variable,
                        sourceVariable: try sourceVariable(for: sourceRecord)
                    ),
                    chapter: chapter
                )
                guard content.kind != SourceChapterContentKind.empty else {
                    pipeline.trace.recordError(sourceID: resolvedSourceID, message: "emptyContent")
                    throw SourcePipelineError.emptyContent
                }

                let timestamp = switchedAt ?? Self.iso8601Now()
                let history = try repository.recordSourceSwitch(
                    book: book,
                    result: result,
                    currentChapter: resolvedCurrentChapter,
                    id: historyID,
                    switchedAt: timestamp
                )
                let cachedChapter = CachedChapter(
                    id: Self.cachedChapterID(bookID: book.id, sourceID: resolvedSourceID, chapterURL: chapterURL),
                    bookID: book.id,
                    sourceID: resolvedSourceID,
                    chapterURL: chapterURL,
                    chapterTitle: chapter.title,
                    content: content,
                    cachedAt: timestamp
                )
                try repository.saveCachedChapter(cachedChapter)
                pipeline.trace.recordDebug(
                    sourceID: resolvedSourceID,
                    message: "└自动换源完成:\(result.candidate.bookName)",
                    state: 1000
                )

                return BookshelfAutoSourceSwitchResult(
                    book: switchedBook(from: book, history: history),
                    history: history,
                    sourceSwitchResult: result,
                    chapter: chapter,
                    content: content,
                    cachedChapter: cachedChapter,
                    batch: batch,
                    trace: pipeline.trace
                )
            } catch {
                pipeline.trace.recordDebug(
                    sourceID: resolvedSourceID,
                    message: "└自动换源候选失败:\(debugMessage(for: error))",
                    state: -1
                )
            }
        }

        pipeline.trace.recordDebug(sourceID: traceSourceID, message: "└自动换源失败:没有合适书源", state: -1)
        return nil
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
        if let cached = try repository.cachedChapters(bookID: book.id).first {
            let title = cached.chapterTitle.trimmedNilIfEmpty ?? book.latestChapterTitle ?? ""
            guard !title.isEmpty || !cached.chapterURL.isEmpty else {
                return nil
            }
            return SourceChapter(title: title, url: cached.chapterURL, order: 0)
        }
        guard let latest = book.latestChapterTitle.trimmedNilIfEmpty else {
            return nil
        }
        return SourceChapter(title: latest, order: 0)
    }

    private func sourceVariablesBySourceID(
        sourceRecords: [CompatibilityRepository.StoredBookSource]
    ) throws -> [String: [String: String]] {
        var variablesBySourceID = [String: [String: String]]()
        for record in sourceRecords {
            let variables = try repository.bookSourceRuleVariables(sourceID: record.storageID)
            guard !variables.isEmpty else {
                continue
            }
            variablesBySourceID[record.storageID] = variables
            if let sourceURL = record.source.sourceURL.trimmedNilIfEmpty {
                variablesBySourceID[sourceURL] = variables
            }
        }
        return variablesBySourceID
    }

    private func sourceRecord(
        for candidate: SourceSwitchCandidate,
        in sourceRecords: [CompatibilityRepository.StoredBookSource]
    ) -> CompatibilityRepository.StoredBookSource? {
        sourceRecords.first { record in
            record.storageID == candidate.sourceID
                || record.source.sourceURL.trimmedNilIfEmpty == candidate.sourceID
                || record.source.name.trimmedNilIfEmpty == candidate.sourceName.trimmedNilIfEmpty
        }
    }

    private func sourceVariable(for sourceRecord: CompatibilityRepository.StoredBookSource) throws -> String? {
        try repository.bookSourceVariable(sourceID: sourceRecord.storageID)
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
        switch error {
        case SourcePipelineError.emptyContent:
            return "emptyContent"
        case SourcePipelineError.httpStatus(let statusCode):
            return "httpStatus:\(statusCode)"
        case SourcePipelineError.transport(let message):
            return "transport:\(message)"
        case SourcePipelineError.decoding(let message):
            return "decoding:\(message)"
        case SourceRuleError.unsupportedRuleSyntax(let rule):
            return "unsupportedRuleSyntax:\(rule)"
        case SourceRuleError.missingRule(let rule):
            return "missingRule:\(rule)"
        default:
            return error.localizedDescription
        }
    }

    private static func cachedChapterID(bookID: String, sourceID: String?, chapterURL: String) -> String {
        ["auto-source-switch", bookID, sourceID ?? "", chapterURL].joined(separator: "\u{1F}")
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

import Foundation
import ReadCompatibility
import ReadSourceEngine

public enum BookshelfBookUpdateError: Error, Equatable, LocalizedError, Sendable {
    case updatesDisabled
    case missingSourceOrURL
    case sourceNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .updatesDisabled:
            return "这本书已关闭书架更新。"
        case .missingSourceOrURL:
            return "这本书缺少书源或书籍链接，无法更新目录。"
        case .sourceNotFound(let sourceID):
            return "未找到书源：\(sourceID)"
        }
    }
}

public struct BookshelfBookUpdateResult: Sendable {
    public var book: ShelfBook
    public var savedChapterCount: Int
    public var log: BookUpdateLog
    public var trace: SourceTrace
    public var callbackPlans: [SourceCallbackPlan]
    public var callbackExecutionResults: [SourceCallbackExecutionResult]

    public init(
        book: ShelfBook,
        savedChapterCount: Int,
        log: BookUpdateLog,
        trace: SourceTrace,
        callbackPlans: [SourceCallbackPlan] = [],
        callbackExecutionResults: [SourceCallbackExecutionResult] = []
    ) {
        self.book = book
        self.savedChapterCount = savedChapterCount
        self.log = log
        self.trace = trace
        self.callbackPlans = callbackPlans
        self.callbackExecutionResults = callbackExecutionResults
    }
}

public struct BookshelfBookUpdateFailure: Codable, Equatable, Sendable {
    public var bookID: String
    public var title: String
    public var message: String

    public init(bookID: String, title: String, message: String) {
        self.bookID = bookID
        self.title = title
        self.message = message
    }
}

public struct BookshelfBookUpdateFailureDetail: Error, LocalizedError, Sendable {
    public var bookID: String
    public var title: String
    public var message: String
    public var trace: SourceTrace
    public var callbackPlans: [SourceCallbackPlan]
    public var callbackExecutionResults: [SourceCallbackExecutionResult]

    public init(
        bookID: String,
        title: String,
        message: String,
        trace: SourceTrace,
        callbackPlans: [SourceCallbackPlan] = [],
        callbackExecutionResults: [SourceCallbackExecutionResult] = []
    ) {
        self.bookID = bookID
        self.title = title
        self.message = message
        self.trace = trace
        self.callbackPlans = callbackPlans
        self.callbackExecutionResults = callbackExecutionResults
    }

    public var errorDescription: String? {
        message
    }
}

public struct BookshelfBookUpdateBatchOptions: Codable, Equatable, Sendable {
    public var onlyUpdateRead: Bool
    public var maximumRemainingChapters: Int?
    public var minimumCheckIntervalSeconds: Int?
    public var onlyPersistWhenChapterCountIncreases: Bool

    public init(
        onlyUpdateRead: Bool = false,
        maximumRemainingChapters: Int? = nil,
        minimumCheckIntervalSeconds: Int? = nil,
        onlyPersistWhenChapterCountIncreases: Bool = false
    ) {
        self.onlyUpdateRead = onlyUpdateRead
        self.maximumRemainingChapters = maximumRemainingChapters.map { max($0, 0) }
        self.minimumCheckIntervalSeconds = minimumCheckIntervalSeconds.map { max($0, 0) }
        self.onlyPersistWhenChapterCountIncreases = onlyPersistWhenChapterCountIncreases
    }

    public static var androidReaderNearEnd: BookshelfBookUpdateBatchOptions {
        BookshelfBookUpdateBatchOptions(
            maximumRemainingChapters: 2,
            minimumCheckIntervalSeconds: 600,
            onlyPersistWhenChapterCountIncreases: true
        )
    }
}

public struct BookshelfBookUpdateBatchResult: Sendable {
    public var updatedBooks: [ShelfBook]
    public var failures: [BookshelfBookUpdateFailure]
    public var skippedBookIDs: [String]
    public var trace: SourceTrace
    public var callbackPlans: [SourceCallbackPlan]
    public var callbackExecutionResults: [SourceCallbackExecutionResult]

    public init(
        updatedBooks: [ShelfBook],
        failures: [BookshelfBookUpdateFailure],
        skippedBookIDs: [String],
        trace: SourceTrace,
        callbackPlans: [SourceCallbackPlan] = [],
        callbackExecutionResults: [SourceCallbackExecutionResult] = []
    ) {
        self.updatedBooks = updatedBooks
        self.failures = failures
        self.skippedBookIDs = skippedBookIDs
        self.trace = trace
        self.callbackPlans = callbackPlans
        self.callbackExecutionResults = callbackExecutionResults
    }
}

public struct BookshelfBookUpdateResolver<Transport: SourceTransport>: Sendable {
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
    public mutating func updateBook(
        _ book: ShelfBook,
        checkedAt: String = Self.iso8601Now()
    ) throws -> BookshelfBookUpdateResult {
        let sourceRecords = (try? repository.bookSourceRecords()) ?? []
        let callbackPlanner = BookshelfSourceCallbackPlanner()
        let callbackExecutor = SourceCallbackExecutor()
        let sourceRecord = callbackPlanner.sourceRecord(for: book, in: sourceRecords)
        var callbackPlans = [SourceCallbackPlan]()
        var callbackExecutionResults = [SourceCallbackExecutionResult]()

        if let sourceRecord,
           let startCallback = executeShelfRefreshCallback(
               event: .startShelfRefresh,
               sourceRecord: sourceRecord,
               planner: callbackPlanner,
               executor: callbackExecutor
           ) {
            callbackPlans.append(startCallback.plan)
            callbackExecutionResults.append(startCallback.executionResult)
        }

        do {
            guard var result = try updateBook(book, checkedAt: checkedAt, execution: .manual) else {
                throw BookshelfBookUpdateError.missingSourceOrURL
            }
            if let sourceRecord,
               let endCallback = executeShelfRefreshCallback(
                   event: .endShelfRefresh,
                   sourceRecord: sourceRecord,
                   planner: callbackPlanner,
                   executor: callbackExecutor
               ) {
                callbackPlans.append(endCallback.plan)
                callbackExecutionResults.append(endCallback.executionResult)
            }
            result.trace = pipeline.trace
            result.callbackPlans = callbackPlans
            result.callbackExecutionResults = callbackExecutionResults
            return result
        } catch {
            if let sourceRecord,
               let endCallback = executeShelfRefreshCallback(
                   event: .endShelfRefresh,
                   sourceRecord: sourceRecord,
                   planner: callbackPlanner,
                   executor: callbackExecutor
            ) {
                callbackPlans.append(endCallback.plan)
                callbackExecutionResults.append(endCallback.executionResult)
            }
            if !pipeline.trace.events.isEmpty || !callbackPlans.isEmpty {
                pipeline.trace.recordDebug(
                    sourceID: sourceRecord.map { $0.source.sourceURL.trimmedNilIfEmpty ?? $0.storageID } ?? book.sourceID ?? book.id,
                    message: "└书架更新失败:\(error.localizedDescription)",
                    state: -1
                )
                throw BookshelfBookUpdateFailureDetail(
                    bookID: book.id,
                    title: book.title,
                    message: error.localizedDescription,
                    trace: pipeline.trace,
                    callbackPlans: callbackPlans,
                    callbackExecutionResults: callbackExecutionResults
                )
            }
            throw error
        }
    }

    private mutating func updateBook(
        _ book: ShelfBook,
        checkedAt: String,
        execution: BookUpdateExecutionOptions
    ) throws -> BookshelfBookUpdateResult? {
        do {
            return try performUpdate(book, checkedAt: checkedAt, execution: execution)
        } catch {
            try? repository.saveBookUpdateLog(BookUpdateLog(
                id: Self.logID(bookID: book.id, checkedAt: checkedAt),
                bookID: book.id,
                status: .failed,
                oldLatestChapterTitle: book.latestChapterTitle,
                checkedAt: checkedAt,
                message: error.localizedDescription
            ))
            throw error
        }
    }

    public mutating func updateBooks(
        _ books: [ShelfBook],
        checkedAt: String = Self.iso8601Now(),
        options: BookshelfBookUpdateBatchOptions = BookshelfBookUpdateBatchOptions()
    ) -> BookshelfBookUpdateBatchResult {
        var updatedBooks = [ShelfBook]()
        var failures = [BookshelfBookUpdateFailure]()
        var skippedBookIDs = [String]()
        var callbackPlans = [SourceCallbackPlan]()
        var callbackExecutionResults = [SourceCallbackExecutionResult]()
        var refreshSourceRecords = [CompatibilityRepository.StoredBookSource]()
        var plannedRefreshSourceIDs = Set<String>()
        let sourceRecords = (try? repository.bookSourceRecords()) ?? []
        let callbackPlanner = BookshelfSourceCallbackPlanner()
        let callbackExecutor = SourceCallbackExecutor()

        for book in books {
            guard Self.canAttemptUpdate(book) else {
                skippedBookIDs.append(book.id)
                continue
            }
            do {
                let remainingChapters = try remainingChapterCount(book)
                if options.onlyUpdateRead, (remainingChapters ?? 0) > 0 {
                    skippedBookIDs.append(book.id)
                    continue
                }
                if let maximumRemainingChapters = options.maximumRemainingChapters,
                   let remainingChapters,
                   remainingChapters > maximumRemainingChapters {
                    skippedBookIDs.append(book.id)
                    continue
                }
                if shouldSkipRecentlyChecked(
                    book,
                    checkedAt: checkedAt,
                    minimumIntervalSeconds: options.minimumCheckIntervalSeconds
                ) {
                    skippedBookIDs.append(book.id)
                    continue
                }
                if let sourceRecord = callbackPlanner.sourceRecord(for: book, in: sourceRecords),
                   let sourceID = sourceRecord.source.sourceURL?.trimmedNilIfEmpty ?? sourceRecord.storageID.trimmedNilIfEmpty,
                   !plannedRefreshSourceIDs.contains(sourceID),
                   let callback = executeShelfRefreshCallback(
                    event: .startShelfRefresh,
                    sourceRecord: sourceRecord,
                    planner: callbackPlanner,
                    executor: callbackExecutor
                   ) {
                    plannedRefreshSourceIDs.insert(sourceID)
                    refreshSourceRecords.append(sourceRecord)
                    callbackPlans.append(callback.plan)
                    callbackExecutionResults.append(callback.executionResult)
                }
                let result = try updateBook(
                    book,
                    checkedAt: checkedAt,
                    execution: BookUpdateExecutionOptions(batchOptions: options)
                )
                if let result {
                    updatedBooks.append(result.book)
                } else {
                    skippedBookIDs.append(book.id)
                }
            } catch {
                failures.append(BookshelfBookUpdateFailure(
                    bookID: book.id,
                    title: book.title,
                    message: error.localizedDescription
                ))
            }
        }
        for sourceRecord in refreshSourceRecords {
            guard let callback = executeShelfRefreshCallback(
                event: .endShelfRefresh,
                sourceRecord: sourceRecord,
                planner: callbackPlanner,
                executor: callbackExecutor
            ) else {
                continue
            }
            callbackPlans.append(callback.plan)
            callbackExecutionResults.append(callback.executionResult)
        }

        return BookshelfBookUpdateBatchResult(
            updatedBooks: updatedBooks,
            failures: failures,
            skippedBookIDs: skippedBookIDs,
            trace: pipeline.trace,
            callbackPlans: callbackPlans,
            callbackExecutionResults: callbackExecutionResults
        )
    }

    public static func canAttemptUpdate(_ book: ShelfBook) -> Bool {
        guard book.canUpdate != false,
              let sourceID = book.sourceID.trimmedNilIfEmpty,
              let bookURL = book.bookURL.trimmedNilIfEmpty else {
            return false
        }
        return !isLocalSourceID(sourceID) && !isLocalBookURL(bookURL)
    }

    private mutating func performUpdate(
        _ book: ShelfBook,
        checkedAt: String,
        execution: BookUpdateExecutionOptions
    ) throws -> BookshelfBookUpdateResult? {
        guard book.canUpdate != false else {
            throw BookshelfBookUpdateError.updatesDisabled
        }
        guard let sourceID = book.sourceID.trimmedNilIfEmpty,
              let bookURL = book.bookURL.trimmedNilIfEmpty else {
            throw BookshelfBookUpdateError.missingSourceOrURL
        }
        guard let sourceRecord = try bookSourceRecord(sourceID: sourceID, sourceName: book.sourceName) else {
            throw BookshelfBookUpdateError.sourceNotFound(sourceID)
        }

        let previousChapterCount = execution.onlyPersistWhenChapterCountIncreases
            ? try repository.shelfBookChapters(bookID: book.id).count
            : 0
        let storedVariables = BookshelfRuleVariables.variables(
            bookVariable: book.variable,
            sourceVariable: try repository.bookSourceVariable(sourceID: sourceRecord.storageID)
                ?? sourceRecord.source.sourceURL.flatMap { try? repository.bookSourceVariable(sourceID: $0) }
        )
        let info = try pipeline.bookInfo(
            source: sourceRecord.source,
            bookURL: bookURL,
            storedVariables: storedVariables
        )
        let tocURL = SourceURLResolver.resolve(
            info.tocURL.trimmedNilIfEmpty ?? BookshelfAndroidRawJSON.tocURL(from: book.rawAndroidJSON),
            bases: [bookURL, sourceRecord.source.sourceURL]
        )
        let chapters = try pipeline.chapterPages(
            source: sourceRecord.source,
            bookURL: bookURL,
            tocURL: tocURL,
            maxPages: 5,
            storedVariables: storedVariables,
            runsPreUpdateJs: true
        )
        if execution.onlyPersistWhenChapterCountIncreases, chapters.count <= previousChapterCount {
            return nil
        }
        let updatedBook = mergedBook(
            book,
            info: info,
            sourceRecord: sourceRecord,
            bookURL: bookURL,
            tocURL: tocURL,
            checkedAt: checkedAt,
            recordsLastCheckTime: execution.recordsLastCheckTime
        )
        try repository.saveShelfBook(updatedBook)
        let savedChapterCount = try repository.replaceShelfBookChapters(
            chapters,
            bookID: updatedBook.id,
            sourceID: updatedBook.sourceID,
            cachedAt: checkedAt,
            deletesAllSourcesForBook: true
        )
        let log = BookUpdateLog(
            id: Self.logID(bookID: book.id, checkedAt: checkedAt),
            bookID: book.id,
            status: .succeeded,
            oldLatestChapterTitle: book.latestChapterTitle,
            newLatestChapterTitle: updatedBook.latestChapterTitle,
            checkedAt: checkedAt,
            message: updateMessage(old: book.latestChapterTitle, new: updatedBook.latestChapterTitle)
        )
        try repository.saveBookUpdateLog(log)
        return BookshelfBookUpdateResult(
            book: updatedBook,
            savedChapterCount: savedChapterCount,
            log: log,
            trace: pipeline.trace
        )
    }

    private mutating func executeShelfRefreshCallback(
        event: SourceCallbackEvent,
        sourceRecord: CompatibilityRepository.StoredBookSource,
        planner: BookshelfSourceCallbackPlanner,
        executor: SourceCallbackExecutor
    ) -> (plan: SourceCallbackPlan, executionResult: SourceCallbackExecutionResult)? {
        guard let plan = planner.sourcePlan(event: event, sourceRecord: sourceRecord) else {
            return nil
        }
        pipeline.trace.recordDebug(
            sourceID: plan.sourceID ?? sourceRecord.storageID,
            message: "书源回调计划:\(plan.event.rawValue)"
        )
        let executionResult = executor.execute(plan, trace: &pipeline.trace)
        return (plan, executionResult)
    }

    private func mergedBook(
        _ book: ShelfBook,
        info: SourceBookInfo,
        sourceRecord: CompatibilityRepository.StoredBookSource,
        bookURL: String,
        tocURL: String?,
        checkedAt: String,
        recordsLastCheckTime: Bool
    ) -> ShelfBook {
        let title = info.name.trimmedNilIfEmpty ?? book.title
        let sourceID = sourceRecord.source.sourceURL.trimmedNilIfEmpty ?? sourceRecord.storageID
        let sourceName = info.sourceName.trimmedNilIfEmpty ?? sourceRecord.source.name.trimmedNilIfEmpty ?? book.sourceName
        let rawAndroidJSON = BookshelfAndroidRawJSON.applyingIdentity(
            to: book.rawAndroidJSON,
            title: title,
            bookURL: bookURL,
            sourceID: sourceID,
            sourceName: sourceName,
            tocURL: tocURL,
            clearingUpdateError: true
        )
        return ShelfBook(
            id: book.id,
            title: title,
            author: info.author.trimmedNilIfEmpty ?? book.author,
            sourceID: sourceID,
            sourceName: sourceName,
            bookURL: bookURL,
            groupID: book.groupID,
            kind: info.kind.trimmedNilIfEmpty ?? book.kind,
            coverURL: info.coverURL.trimmedNilIfEmpty ?? book.coverURL,
            intro: info.intro.trimmedNilIfEmpty ?? book.intro,
            wordCount: info.wordCount.trimmedNilIfEmpty ?? book.wordCount,
            customCoverURL: book.customCoverURL,
            customIntro: book.customIntro,
            customTag: book.customTag,
            canUpdate: book.canUpdate,
            readConfig: book.readConfig,
            variable: book.variable,
            rawAndroidJSON: recordsLastCheckTime
                ? Self.rawAndroidJSON(rawAndroidJSON, updatingLastCheckTimeAt: checkedAt)
                : rawAndroidJSON,
            isPinned: book.isPinned,
            customOrder: book.customOrder,
            latestChapterTitle: info.latestChapterTitle.trimmedNilIfEmpty ?? book.latestChapterTitle,
            updatedAt: info.updateTime.trimmedNilIfEmpty ?? checkedAt,
            lastReadAt: book.lastReadAt
        )
    }

    private func bookSourceRecord(
        sourceID: String,
        sourceName: String?
    ) throws -> CompatibilityRepository.StoredBookSource? {
        let trimmedSourceID = sourceID.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSourceName = sourceName?.trimmingCharacters(in: .whitespacesAndNewlines)
        return try repository.bookSourceRecords().first { record in
            record.storageID.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedSourceID
                || record.source.sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedSourceID
                || trimmedSourceName.map { record.source.name?.trimmingCharacters(in: .whitespacesAndNewlines) == $0 } == true
        }
    }

    private func updateMessage(old: String?, new: String?) -> String {
        old?.trimmedNilIfEmpty == new?.trimmedNilIfEmpty
            ? "latest chapter unchanged"
            : "latest chapter updated"
    }

    private func remainingChapterCount(_ book: ShelfBook) throws -> Int? {
        guard let progress = try latestProgress(for: book) else {
            return nil
        }
        guard let totalChapterCount = try totalChapterCount(for: book, progress: progress),
              totalChapterCount > 0 else {
            return nil
        }
        return max(totalChapterCount - progress.chapterIndex - 1, 0)
    }

    private func latestProgress(for book: ShelfBook) throws -> ReaderProgressEnvelope? {
        let records = try repository.readerProgressRecords()
        let bookURL = book.bookURL?.trimmedNilIfEmpty
        let exactURLMatch = records.filter { record in
            guard let bookURL else {
                return false
            }
            return record.id.trimmingCharacters(in: .whitespacesAndNewlines) == bookURL
        }
        if let progress = ReaderProgressResumeResolver().latestProgress(from: exactURLMatch) {
            return progress
        }
        return ReaderProgressResumeResolver().latestProgress(
            from: records,
            bookTitle: book.title,
            author: book.author
        )
    }

    private func totalChapterCount(for book: ShelfBook, progress: ReaderProgressEnvelope) throws -> Int? {
        let storedChapterCount = try repository.shelfBookChapters(
            bookID: book.id,
            sourceID: book.sourceID?.trimmedNilIfEmpty
        ).count
        if storedChapterCount > 0 {
            return storedChapterCount
        }
        if let progressCount = progress.totalChapterCount, progressCount > 0 {
            return progressCount
        }
        if let raw = book.rawAndroidJSON?.objectValue {
            return Self.androidTotalChapterCount(raw)
        }
        return nil
    }

    private static func androidTotalChapterCount(_ raw: [String: JSONValue]) -> Int? {
        firstInt(raw, keys: ["totalChapterNum", "totalChapterCount", "chapterCount", "chapterSize"])
    }

    private func shouldSkipRecentlyChecked(
        _ book: ShelfBook,
        checkedAt: String,
        minimumIntervalSeconds: Int?
    ) -> Bool {
        guard let minimumIntervalSeconds,
              minimumIntervalSeconds > 0,
              let currentDate = Self.date(from: checkedAt),
              let lastCheckDate = Self.lastCheckDate(book) else {
            return false
        }
        return currentDate.timeIntervalSince(lastCheckDate) < TimeInterval(minimumIntervalSeconds)
    }

    private static func lastCheckDate(_ book: ShelfBook) -> Date? {
        guard let raw = book.rawAndroidJSON?.objectValue,
              let value = raw["lastCheckTime"] else {
            return nil
        }
        return date(fromAndroidTimestamp: value) ?? value.textValue.flatMap(date(from:))
    }

    private static func rawAndroidJSON(
        _ rawAndroidJSON: JSONValue?,
        updatingLastCheckTimeAt checkedAt: String
    ) -> JSONValue? {
        guard let milliseconds = date(from: checkedAt).map({ Int64($0.timeIntervalSince1970 * 1000) }) else {
            return rawAndroidJSON
        }
        var raw = rawAndroidJSON?.objectValue ?? [:]
        raw["lastCheckTime"] = .number(Double(milliseconds))
        return .object(raw)
    }

    private static func date(fromAndroidTimestamp value: JSONValue) -> Date? {
        if let number = value.numberValue {
            return date(fromTimestampNumber: number)
        }
        guard let text = value.textValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              let number = Double(text) else {
            return nil
        }
        return date(fromTimestampNumber: number)
    }

    private static func date(fromTimestampNumber number: Double) -> Date {
        let seconds = abs(number) >= 10_000_000_000 ? number / 1000 : number
        return Date(timeIntervalSince1970: seconds)
    }

    private static func date(from value: String) -> Date? {
        let internet = ISO8601DateFormatter()
        internet.formatOptions = [.withInternetDateTime]
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: value) ?? internet.date(from: value)
    }

    private static func firstInt(_ raw: [String: JSONValue], keys: [String]) -> Int? {
        keys.lazy.compactMap { key in
            if let number = raw[key]?.numberValue {
                return Int(number)
            }
            if let text = raw[key]?.textValue {
                return Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return nil
        }.first
    }

    private static func isLocalSourceID(_ sourceID: String) -> Bool {
        let normalized = sourceID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized == "loc_book" || normalized == "local"
    }

    private static func isLocalBookURL(_ bookURL: String) -> Bool {
        let trimmed = bookURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let scheme = URLComponents(string: trimmed)?.scheme?.lowercased() else {
            return false
        }
        return scheme == "file" || scheme == "local"
    }

    private static func logID(bookID: String, checkedAt: String) -> String {
        "\(bookID):\(checkedAt)"
    }

    @usableFromInline
    static func iso8601Now() -> String {
        ISO8601DateFormatter().string(from: Date())
    }
}

private struct BookUpdateExecutionOptions {
    var onlyPersistWhenChapterCountIncreases: Bool
    var recordsLastCheckTime: Bool

    static var manual: BookUpdateExecutionOptions {
        BookUpdateExecutionOptions(
            onlyPersistWhenChapterCountIncreases: false,
            recordsLastCheckTime: false
        )
    }

    init(batchOptions: BookshelfBookUpdateBatchOptions) {
        self.onlyPersistWhenChapterCountIncreases = batchOptions.onlyPersistWhenChapterCountIncreases
        self.recordsLastCheckTime = batchOptions.minimumCheckIntervalSeconds != nil
    }

    private init(
        onlyPersistWhenChapterCountIncreases: Bool,
        recordsLastCheckTime: Bool
    ) {
        self.onlyPersistWhenChapterCountIncreases = onlyPersistWhenChapterCountIncreases
        self.recordsLastCheckTime = recordsLastCheckTime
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

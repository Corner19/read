import Foundation
import ReadCompatibility
import ReadSourceEngine

public struct BookshelfReaderLifecycleSaveResult: Sendable {
    public var progressID: String
    public var progress: ReaderProgressEnvelope
    public var callbackPlan: SourceCallbackPlan?
    public var callbackExecutionResult: SourceCallbackExecutionResult?
    public var trace: SourceTrace

    public init(
        progressID: String,
        progress: ReaderProgressEnvelope,
        callbackPlan: SourceCallbackPlan?,
        callbackExecutionResult: SourceCallbackExecutionResult? = nil,
        trace: SourceTrace
    ) {
        self.progressID = progressID
        self.progress = progress
        self.callbackPlan = callbackPlan
        self.callbackExecutionResult = callbackExecutionResult
        self.trace = trace
    }
}

public enum BookshelfReaderLifecyclePhase: String, Codable, Equatable, Sendable {
    case active
    case inactive
    case background
}

public struct BookshelfReaderLifecycleSavePolicy: Sendable {
    public init() {}

    public func shouldForceSave(phase: BookshelfReaderLifecyclePhase) -> Bool {
        phase != .active
    }
}

public struct BookshelfReaderLifecycleResolver: Sendable {
    public var repository: CompatibilityRepository
    public var trace: SourceTrace
    public var currentMilliseconds: @Sendable () -> Int64
    public private(set) var lastCallbackExecutionResult: SourceCallbackExecutionResult?

    public init(
        repository: CompatibilityRepository,
        trace: SourceTrace = SourceTrace(),
        currentMilliseconds: @escaping @Sendable () -> Int64 = {
            Int64(Date().timeIntervalSince1970 * 1000)
        }
    ) {
        self.repository = repository
        self.trace = trace
        self.currentMilliseconds = currentMilliseconds
        self.lastCallbackExecutionResult = nil
    }

    public mutating func startRead(
        book: ShelfBook,
        chapter: SourceChapter? = nil
    ) throws -> SourceCallbackPlan? {
        try callbackPlan(event: .startRead, book: book, chapter: chapter)
    }

    public mutating func saveRead(
        book: ShelfBook,
        progress: ReaderProgressEnvelope,
        chapter: SourceChapter? = nil,
        result: String? = nil
    ) throws -> BookshelfReaderLifecycleSaveResult {
        let readTimestamp = result ?? Self.androidMillisecondsString(from: progress) ?? String(currentMilliseconds())
        let progress = normalizedProgress(progress, for: book, readTimestamp: readTimestamp)
        let progressID = try repository.saveReaderProgress(progress)
        let updatedBook = book.updatingLastReadAt(readTimestamp)
        try repository.saveShelfBook(updatedBook)
        let callback = try callbackPlan(
            event: .saveRead,
            book: updatedBook,
            chapter: chapter ?? Self.chapter(from: progress),
            result: readTimestamp
        )
        return BookshelfReaderLifecycleSaveResult(
            progressID: progressID,
            progress: progress,
            callbackPlan: callback,
            callbackExecutionResult: lastCallbackExecutionResult,
            trace: trace
        )
    }

    public mutating func endRead(
        book: ShelfBook,
        chapter: SourceChapter? = nil
    ) throws -> SourceCallbackPlan? {
        try callbackPlan(event: .endRead, book: book, chapter: chapter)
    }

    public mutating func addBookShelf(
        book: ShelfBook,
        chapter: SourceChapter? = nil,
        chapters: [SourceChapter] = []
    ) throws -> SourceCallbackPlan? {
        let promptResolver = BookshelfAddToShelfPromptResolver()
        let confirmedBook = promptResolver.bookByConfirmingAddToShelf(book)
        if promptResolver.hasNotShelfFlag(book) {
            trace.recordDebug(
                sourceID: confirmedBook.sourceID?.trimmedNilIfEmpty ?? confirmedBook.id,
                message: "◇清除未入架标记"
            )
        }
        if let inheritedProgressID = try repository.addShelfBookByBookURL(confirmedBook) {
            trace.recordDebug(
                sourceID: confirmedBook.sourceID?.trimmedNilIfEmpty ?? confirmedBook.id,
                message: "◇继承阅读进度:\(inheritedProgressID)"
            )
        }
        if !chapters.isEmpty {
            let savedCount = try repository.saveShelfBookChapters(
                chapters,
                bookID: confirmedBook.id,
                sourceID: confirmedBook.sourceID?.trimmedNilIfEmpty,
                cachedAt: Self.iso8601Now()
            )
            trace.recordDebug(
                sourceID: confirmedBook.sourceID?.trimmedNilIfEmpty ?? confirmedBook.id,
                message: "◇已保存目录:\(savedCount)章"
            )
        }
        return try callbackPlan(event: .addBookShelf, book: confirmedBook, chapter: chapter)
    }

    private mutating func callbackPlan(
        event: SourceCallbackEvent,
        book: ShelfBook,
        chapter: SourceChapter?,
        result: String? = nil
    ) throws -> SourceCallbackPlan? {
        lastCallbackExecutionResult = nil
        let sourceRecords = try repository.bookSourceRecords()
        let planner = BookshelfSourceCallbackPlanner()
        let plan = planner.plan(
            event: event,
            sourceRecords: sourceRecords,
            book: book,
            chapter: chapter.map { BookshelfSourceCallbackPlanner.chapterPayload($0, bookURL: book.bookURL) },
            result: result
        )
        if let plan {
            trace.recordDebug(
                sourceID: plan.sourceID ?? book.sourceID ?? book.id,
                message: "书源回调计划:\(plan.event.rawValue)"
            )
            lastCallbackExecutionResult = SourceCallbackExecutor().execute(plan, trace: &trace)
        }
        return plan
    }

    private func normalizedProgress(
        _ progress: ReaderProgressEnvelope,
        for book: ShelfBook,
        readTimestamp: String
    ) -> ReaderProgressEnvelope {
        var progress = progress
        progress.raw["durChapterTime"] = .string(readTimestamp)
        guard let bookURL = book.bookURL?.trimmedNilIfEmpty else {
            return progress
        }
        return progress.copyingBookIdentity(title: book.title, author: book.author, bookURL: bookURL)
    }

    private static func chapter(from progress: ReaderProgressEnvelope) -> SourceChapter? {
        guard let title = progress.chapterTitle?.trimmedNilIfEmpty else {
            return nil
        }
        return SourceChapter(title: title, order: progress.chapterIndex)
    }

    private static func androidMillisecondsString(from progress: ReaderProgressEnvelope) -> String? {
        for key in ["durChapterTime", "lastReadAt", "updatedAt", "readAt"] {
            guard let value = progress.raw[key]?.textValue else {
                continue
            }
            if let milliseconds = androidMillisecondsString(from: value) {
                return milliseconds
            }
        }
        return nil
    }

    private static func androidMillisecondsString(from value: String) -> String? {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            return nil
        }
        if Int64(value) != nil {
            return value
        }
        if let date = iso8601Date(from: value) {
            return String(Int64(date.timeIntervalSince1970 * 1000))
        }
        return nil
    }

    private static func iso8601Date(from value: String) -> Date? {
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: value) {
            return date
        }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: value)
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

private extension ShelfBook {
    func updatingLastReadAt(_ readTimestamp: String) -> ShelfBook {
        var updated = self
        updated.lastReadAt = readTimestamp
        if var raw = updated.rawAndroidJSON?.objectValue {
            raw["durChapterTime"] = .string(readTimestamp)
            updated.rawAndroidJSON = .object(raw)
        }
        return updated
    }
}

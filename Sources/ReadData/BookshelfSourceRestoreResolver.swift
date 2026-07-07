import Foundation
import ReadSourceEngine

public enum BookshelfSourceRestoreError: Error, Equatable, LocalizedError, Sendable {
    case noHistory(String)
    case historyMismatch(bookID: String, historyBookID: String)

    public var errorDescription: String? {
        switch self {
        case .noHistory:
            return "这本书暂无可还原的换源历史。"
        case .historyMismatch:
            return "换源历史不属于当前书籍。"
        }
    }
}

public struct BookshelfSourceRestoreFailure: Error, Equatable, LocalizedError, Sendable {
    public var error: BookshelfSourceRestoreError
    public var trace: SourceTrace

    public init(error: BookshelfSourceRestoreError, trace: SourceTrace) {
        self.error = error
        self.trace = trace
    }

    public var errorDescription: String? {
        error.localizedDescription
    }
}

public struct BookshelfSourceRestoreResult: Equatable, Sendable {
    public var rollbackPlan: SourceSwitchRollbackPlan
    public var trace: SourceTrace

    public init(rollbackPlan: SourceSwitchRollbackPlan, trace: SourceTrace) {
        self.rollbackPlan = rollbackPlan
        self.trace = trace
    }
}

public struct BookshelfSourceRestoreResolver: Sendable {
    public var repository: CompatibilityRepository

    public init(repository: CompatibilityRepository) {
        self.repository = repository
    }

    public func restoreLatest(book: ShelfBook) throws -> BookshelfSourceRestoreResult {
        var trace = SourceTrace()
        let sourceID = book.sourceID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? book.sourceID!
            : book.id
        trace.recordDebug(sourceID: sourceID, message: "⇒开始还源:\(book.title)")
        guard let history = try repository.latestSourceSwitchHistory(bookID: book.id) else {
            trace.recordDebug(sourceID: sourceID, message: "◇还源跳过:\(book.title)", state: -1)
            trace.recordDebug(sourceID: sourceID, message: "◇还源失败:\(BookshelfSourceRestoreError.noHistory(book.id).localizedDescription)", state: -1)
            throw BookshelfSourceRestoreFailure(error: .noHistory(book.id), trace: trace)
        }
        return try restore(book: book, history: history, trace: trace, fallbackSourceID: sourceID)
    }

    public func restore(book: ShelfBook, history: SourceSwitchHistoryEntry) throws -> BookshelfSourceRestoreResult {
        var trace = SourceTrace()
        let sourceID = book.sourceID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? book.sourceID!
            : book.id
        trace.recordDebug(sourceID: sourceID, message: "⇒开始还源:\(book.title)")
        return try restore(book: book, history: history, trace: trace, fallbackSourceID: sourceID)
    }

    private func restore(
        book: ShelfBook,
        history: SourceSwitchHistoryEntry,
        trace: SourceTrace,
        fallbackSourceID sourceID: String
    ) throws -> BookshelfSourceRestoreResult {
        var trace = trace
        guard history.bookID == book.id else {
            trace.recordDebug(sourceID: sourceID, message: "◇还源跳过:历史不属于当前书籍", state: -1)
            trace.recordDebug(sourceID: sourceID, message: "◇当前书籍:\(book.id)")
            trace.recordDebug(sourceID: sourceID, message: "◇历史书籍:\(history.bookID)")
            trace.recordDebug(
                sourceID: sourceID,
                message: "◇还源失败:\(BookshelfSourceRestoreError.historyMismatch(bookID: book.id, historyBookID: history.bookID).localizedDescription)",
                state: -1
            )
            throw BookshelfSourceRestoreFailure(
                error: .historyMismatch(bookID: book.id, historyBookID: history.bookID),
                trace: trace
            )
        }
        let expectedPlan = history.rollbackPlan()
        let restoredSourceID = expectedPlan.restored.sourceID ?? sourceID
        trace.recordDebug(sourceID: restoredSourceID, message: "◇还源历史:\(history.id)")
        trace.recordDebug(
            sourceID: restoredSourceID,
            message: "◇还原书源:\(restoreDisplayName(from: expectedPlan.restored, fallback: restoredSourceID))"
        )
        if let bookURL = trimmedNonEmpty(expectedPlan.restored.bookURL) {
            trace.recordDebug(sourceID: restoredSourceID, message: "◇还原地址:\(bookURL)")
        }
        let cachedChapterCount = try repository.shelfBookChapters(
            bookID: expectedPlan.bookID,
            sourceID: expectedPlan.restored.sourceID
        ).count
        let plan = try repository.rollbackSourceSwitch(history)
        let restoredChapterCount = try repository.shelfBookChapters(
            bookID: plan.bookID,
            sourceID: plan.restored.sourceID
        ).count
        trace.recordDebug(
            sourceID: plan.restored.sourceID ?? sourceID,
            message: restoreChapterTraceMessage(
                cachedChapterCount: cachedChapterCount,
                restoredChapterCount: restoredChapterCount,
                restoredPointer: plan.restored
            )
        )
        trace.recordDebug(
            sourceID: plan.restored.sourceID ?? sourceID,
            message: "└还源完成:\(book.title)",
            state: 1000
        )
        return BookshelfSourceRestoreResult(rollbackPlan: plan, trace: trace)
    }

    private func restoreDisplayName(from pointer: SourceSwitchPointer, fallback: String) -> String {
        trimmedNonEmpty(pointer.sourceName)
            ?? trimmedNonEmpty(pointer.sourceID)
            ?? fallback
    }

    private func restoreChapterTraceMessage(
        cachedChapterCount: Int,
        restoredChapterCount: Int,
        restoredPointer: SourceSwitchPointer
    ) -> String {
        if cachedChapterCount > 0 {
            return "◇还原目录:缓存\(cachedChapterCount)章"
        }
        if restoredChapterCount > 0,
           (
            trimmedNonEmpty(restoredPointer.chapterTitle) != nil
                || trimmedNonEmpty(restoredPointer.chapterURL) != nil
           ) {
            return "◇还原目录:历史章节\(restoredChapterCount)章"
        }
        return "◇还原目录:无目录缓存"
    }

    private func trimmedNonEmpty(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }
}

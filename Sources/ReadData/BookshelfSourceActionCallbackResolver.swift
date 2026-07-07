import Foundation
import ReadSourceEngine

public struct BookshelfSourceActionCallbackResult: Equatable, Sendable {
    public var callbackPlan: SourceCallbackPlan?
    public var callbackExecutionResult: SourceCallbackExecutionResult?
    public var shouldRunDefaultAction: Bool
    public var trace: SourceTrace

    public init(
        callbackPlan: SourceCallbackPlan?,
        callbackExecutionResult: SourceCallbackExecutionResult?,
        shouldRunDefaultAction: Bool,
        trace: SourceTrace
    ) {
        self.callbackPlan = callbackPlan
        self.callbackExecutionResult = callbackExecutionResult
        self.shouldRunDefaultAction = shouldRunDefaultAction
        self.trace = trace
    }
}

public struct BookshelfSourceActionCallbackResolver: Sendable {
    public var repository: CompatibilityRepository
    public var trace: SourceTrace

    public init(repository: CompatibilityRepository, trace: SourceTrace = SourceTrace()) {
        self.repository = repository
        self.trace = trace
    }

    public mutating func handle(
        event: SourceCallbackEvent,
        book: ShelfBook,
        chapter: SourceChapter? = nil,
        result: String? = nil
    ) throws -> BookshelfSourceActionCallbackResult {
        let sourceRecords = try repository.bookSourceRecords()
        let planner = BookshelfSourceCallbackPlanner()
        let plan = planner.plan(
            event: event,
            sourceRecords: sourceRecords,
            book: book,
            chapter: chapter.map { BookshelfSourceCallbackPlanner.chapterPayload($0, bookURL: book.bookURL) },
            result: result
        )

        guard let plan else {
            trace.recordDebug(
                sourceID: traceSourceID(for: book),
                message: "书源回调跳过:\(event.rawValue)，执行默认动作"
            )
            return BookshelfSourceActionCallbackResult(
                callbackPlan: nil,
                callbackExecutionResult: nil,
                shouldRunDefaultAction: true,
                trace: trace
            )
        }

        let sourceID = plan.sourceID ?? traceSourceID(for: book)
        trace.recordDebug(
            sourceID: sourceID,
            message: "书源回调计划:\(plan.event.rawValue)"
        )
        let executionResult = SourceCallbackExecutor().execute(plan, trace: &trace)
        let shouldRunDefaultAction = executionResult.succeeded ? !executionResult.androidResultIsTrue : false
        let actionMessage: String
        if !executionResult.succeeded {
            actionMessage = "书源回调失败:\(plan.event.rawValue)，不执行默认动作"
        } else if shouldRunDefaultAction {
            actionMessage = "书源回调未处理:\(plan.event.rawValue)，执行默认动作"
        } else {
            actionMessage = "书源回调已处理:\(plan.event.rawValue)"
        }
        trace.recordDebug(
            sourceID: sourceID,
            message: actionMessage,
            state: executionResult.succeeded ? 1000 : -1
        )
        return BookshelfSourceActionCallbackResult(
            callbackPlan: plan,
            callbackExecutionResult: executionResult,
            shouldRunDefaultAction: shouldRunDefaultAction,
            trace: trace
        )
    }

    public mutating func handleCopyPlayURL(
        book: ShelfBook,
        chapter: SourceChapter? = nil,
        playURL: String?
    ) throws -> BookshelfSourceActionCallbackResult {
        guard let playURL = playURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !playURL.isEmpty else {
            trace.recordDebug(
                sourceID: book.sourceID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? book.sourceID! : book.id,
                message: "暂无播放地址",
                state: -1
            )
            return BookshelfSourceActionCallbackResult(
                callbackPlan: nil,
                callbackExecutionResult: nil,
                shouldRunDefaultAction: false,
                trace: trace
            )
        }
        return try handle(
            event: .clickCopyPlayUrl,
            book: book,
            chapter: chapter,
            result: playURL
        )
    }

    private func traceSourceID(for book: ShelfBook) -> String {
        if let sourceID = book.sourceID?.trimmingCharacters(in: .whitespacesAndNewlines),
           !sourceID.isEmpty {
            return sourceID
        }
        return book.id
    }
}

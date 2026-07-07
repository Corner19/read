import Foundation
import ReadSourceEngine

public struct LocalTextTocRuleRebuildResult: Equatable, Sendable {
    public var localBookID: String
    public var book: ShelfBook
    public var document: LocalBookDocument
    public var chapters: [SourceChapter]
    public var selectedRuleID: String?
    public var selectedRuleName: String?
    public var attemptedRuleIDs: [String]
    public var attempts: [TextTocRuleAttempt]
    public var savedChapterCount: Int
    public var cachedChapterCount: Int
    public var deletedCachedChapterCount: Int
    public var trace: SourceTrace

    public init(
        localBookID: String,
        book: ShelfBook,
        document: LocalBookDocument,
        chapters: [SourceChapter],
        selectedRuleID: String?,
        selectedRuleName: String?,
        attemptedRuleIDs: [String],
        attempts: [TextTocRuleAttempt],
        savedChapterCount: Int,
        cachedChapterCount: Int,
        deletedCachedChapterCount: Int,
        trace: SourceTrace
    ) {
        self.localBookID = localBookID
        self.book = book
        self.document = document
        self.chapters = chapters
        self.selectedRuleID = selectedRuleID
        self.selectedRuleName = selectedRuleName
        self.attemptedRuleIDs = attemptedRuleIDs
        self.attempts = attempts
        self.savedChapterCount = savedChapterCount
        self.cachedChapterCount = cachedChapterCount
        self.deletedCachedChapterCount = deletedCachedChapterCount
        self.trace = trace
    }
}

public struct LocalTextTocRuleRebuildResolver: Sendable {
    private let localResolver = LocalTextBookResolver()

    public init() {}

    public func rebuild(
        book: ShelfBook,
        repository: CompatibilityRepository,
        cachedAt: String = ISO8601DateFormatter().string(from: Date())
    ) throws -> LocalTextTocRuleRebuildResult {
        let match = try localResolver.resolve(book: book, repository: repository)
        let sourceText = try LocalTextBookResolver.reconstructedText(from: match.document)
        let rules = try repository.textTocRules(enabledOnly: false)
        let imported = try TextTocRuleTXTImporter().importBook(
            text: sourceText,
            title: match.document.title,
            author: match.document.author,
            rules: rules
        )
        var rebuiltDocument = imported.document
        rebuiltDocument.originalData = match.document.originalData
        rebuiltDocument.charset = match.document.charset
        rebuiltDocument.cover = match.document.cover
        rebuiltDocument.resources = match.document.resources
        rebuiltDocument.navigationLinks = match.document.navigationLinks
        rebuiltDocument.remoteResources = match.document.remoteResources
        rebuiltDocument.protectionInfo = match.document.protectionInfo

        _ = try repository.saveLocalBook(rebuiltDocument, id: match.id)
        let deletedCachedChapterCount = try repository.deleteCachedChapters(bookID: book.id)
        let readingData = try localResolver.prepareReadingData(
            book: book,
            match: LocalTextBookMatch(id: match.id, document: rebuiltDocument),
            repository: repository,
            cachedAt: cachedAt
        )
        let trace = Self.trace(
            book: readingData.book,
            result: imported,
            savedChapterCount: readingData.chapters.count,
            cachedChapterCount: readingData.cachedChapterCount,
            deletedCachedChapterCount: deletedCachedChapterCount
        )

        return LocalTextTocRuleRebuildResult(
            localBookID: match.id,
            book: readingData.book,
            document: rebuiltDocument,
            chapters: readingData.chapters,
            selectedRuleID: imported.selectedRuleID,
            selectedRuleName: imported.selectedRuleName,
            attemptedRuleIDs: imported.attemptedRuleIDs,
            attempts: imported.attempts,
            savedChapterCount: readingData.chapters.count,
            cachedChapterCount: readingData.cachedChapterCount,
            deletedCachedChapterCount: deletedCachedChapterCount,
            trace: trace
        )
    }

    private static func trace(
        book: ShelfBook,
        result: TextTocRuleImportResult,
        savedChapterCount: Int,
        cachedChapterCount: Int,
        deletedCachedChapterCount: Int
    ) -> SourceTrace {
        let sourceID = book.sourceID ?? book.id
        var trace = SourceTrace()
        trace.recordDebug(sourceID: sourceID, message: "⇒重建TXT目录:\(book.title)")
        if let selectedRuleName = result.selectedRuleName ?? result.selectedRuleID {
            trace.recordDebug(sourceID: sourceID, message: "◇命中规则:\(selectedRuleName)")
        } else {
            trace.recordDebug(sourceID: sourceID, message: "◇未命中规则，使用默认目录")
        }
        for attempt in result.attempts {
            trace.recordDebug(
                sourceID: sourceID,
                message: "◇规则:\(attempt.ruleName ?? attempt.ruleID) \(attempt.status.rawValue) \(attempt.chapterCount)章"
            )
        }
        trace.recordDebug(sourceID: sourceID, message: "◇保存目录:\(savedChapterCount)章")
        trace.recordDebug(sourceID: sourceID, message: "◇写入缓存:\(cachedChapterCount)章")
        trace.recordDebug(sourceID: sourceID, message: "◇清理旧缓存:\(deletedCachedChapterCount)章")
        trace.recordDebug(sourceID: sourceID, message: "└重建TXT目录完成:\(book.title)", state: 1000)
        return trace
    }
}

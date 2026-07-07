import Foundation
import ReadSourceEngine

public enum ChapterSourceReplacementError: Error, Equatable, LocalizedError, Sendable {
    case missingBookURL
    case missingChapterURL
    case sourceNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .missingBookURL:
            return "单章换源缺少书籍链接。"
        case .missingChapterURL:
            return "单章换源缺少章节链接。"
        case .sourceNotFound(let sourceID):
            return "未找到书源：\(sourceID)"
        }
    }
}

public struct ChapterSourceReplacementResult: Sendable {
    public var bookID: String
    public var sourceID: String
    public var sourceName: String?
    public var bookURL: String
    public var chapter: SourceChapter
    public var content: SourceChapterContent
    public var cachedChapter: CachedChapter
    public var savedChapterCount: Int
    public var trace: SourceTrace

    public init(
        bookID: String,
        sourceID: String,
        sourceName: String? = nil,
        bookURL: String,
        chapter: SourceChapter,
        content: SourceChapterContent,
        cachedChapter: CachedChapter,
        savedChapterCount: Int,
        trace: SourceTrace
    ) {
        self.bookID = bookID
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.bookURL = bookURL
        self.chapter = chapter
        self.content = content
        self.cachedChapter = cachedChapter
        self.savedChapterCount = savedChapterCount
        self.trace = trace
    }
}

public struct ChapterSourceReplacementResolver<Transport: SourceTransport>: Sendable {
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
    public mutating func replaceChapter(
        book: ShelfBook,
        candidate: SourceSwitchCandidate,
        chapter: SourceChapter,
        maxContentPages: Int = 5,
        cachedAt: String? = nil
    ) throws -> ChapterSourceReplacementResult {
        guard let bookURL = candidate.bookURL.trimmedNilIfEmpty else {
            throw ChapterSourceReplacementError.missingBookURL
        }
        guard let chapterURL = chapter.url.trimmedNilIfEmpty else {
            throw ChapterSourceReplacementError.missingChapterURL
        }
        guard let sourceRecord = try bookSourceRecord(sourceID: candidate.sourceID, sourceName: candidate.sourceName) else {
            throw ChapterSourceReplacementError.sourceNotFound(candidate.sourceID)
        }

        let resolvedSourceID = sourceRecord.source.sourceURL.trimmedNilIfEmpty ?? sourceRecord.storageID
        let resolvedSourceName = sourceRecord.source.name.trimmedNilIfEmpty ?? candidate.sourceName.trimmedNilIfEmpty
        let timestamp = cachedAt ?? Self.iso8601Now()

        pipeline.trace.recordDebug(
            sourceID: resolvedSourceID,
            message: "⇒开始单章换源:\(book.title)#\(chapter.title)"
        )
        let content = try pipeline.contentPages(
            source: sourceRecord.source,
            chapterURL: chapterURL,
            maxPages: maxContentPages,
            storedVariables: BookshelfRuleVariables.variables(
                bookVariable: book.variable,
                sourceVariable: (try? repository.bookSourceVariable(sourceID: sourceRecord.storageID))
                    ?? sourceRecord.source.sourceURL.flatMap { try? repository.bookSourceVariable(sourceID: $0) }
            ),
            chapter: chapter
        )
        guard content.kind != .empty else {
            pipeline.trace.recordError(sourceID: resolvedSourceID, message: "emptyContent")
            throw SourcePipelineError.emptyContent
        }

        var savedChapterCount = 0
        if !candidate.chapters.isEmpty {
            savedChapterCount = try repository.saveShelfBookChapters(
                candidate.chapters,
                bookID: book.id,
                sourceID: resolvedSourceID,
                cachedAt: timestamp
            )
        }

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
            message: "◇单章换源缓存:\(chapter.title)",
            state: 1000
        )

        return ChapterSourceReplacementResult(
            bookID: book.id,
            sourceID: resolvedSourceID,
            sourceName: resolvedSourceName,
            bookURL: bookURL,
            chapter: chapter,
            content: content,
            cachedChapter: cachedChapter,
            savedChapterCount: savedChapterCount,
            trace: pipeline.trace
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

    private static func cachedChapterID(bookID: String, sourceID: String, chapterURL: String) -> String {
        ["chapter-source-replacement", bookID, sourceID, chapterURL].joined(separator: "\u{1F}")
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

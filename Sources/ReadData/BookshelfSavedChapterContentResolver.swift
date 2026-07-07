import Foundation
import ReadSourceEngine

public struct BookshelfSavedChapterContentResult: Sendable {
    public var chapter: SourceChapter
    public var content: SourceChapterContent
    public var cachedChapter: CachedChapter
    public var trace: SourceTrace

    public init(
        chapter: SourceChapter,
        content: SourceChapterContent,
        cachedChapter: CachedChapter,
        trace: SourceTrace
    ) {
        self.chapter = chapter
        self.content = content
        self.cachedChapter = cachedChapter
        self.trace = trace
    }
}

public struct BookshelfSavedChapterContentResolver<Transport: SourceTransport>: Sendable {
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

    public mutating func loadCurrentChapterContent(
        book: ShelfBook,
        source: BookSourceEnvelope,
        sourceID: String,
        storedVariables: [String: String] = [:],
        cachedAt: String? = nil
    ) throws -> BookshelfSavedChapterContentResult? {
        let savedChapters = try repository.shelfBookChapters(bookID: book.id, sourceID: sourceID)
        guard !savedChapters.isEmpty else {
            return nil
        }
        let progress = ReaderProgressResumeResolver().latestProgress(
            from: try repository.readerProgressRecords(),
            bookTitle: book.title,
            author: book.author
        )
        guard let chapter = ShelfBookChapterResolver().currentChapter(
            chapters: savedChapters,
            progress: progress
        ),
              let chapterURL = chapter.url?.trimmedNilIfEmpty
        else {
            return nil
        }
        let resolvedCachedAt = cachedAt ?? Self.iso8601Now()

        pipeline.trace.recordDebug(sourceID: sourceID, message: "◇使用已保存目录:\(chapter.title)")
        let requestChapterURL = Self.requestChapterURL(for: chapter, fallback: chapterURL)
        let content = try pipeline.contentPages(
            source: source,
            chapterURL: requestChapterURL,
            maxPages: 5,
            storedVariables: storedVariables,
            chapter: chapter
        )
        guard content.kind != .empty else {
            return nil
        }

        let cachedChapter = CachedChapter(
            id: [book.id, chapterURL].joined(separator: "\u{1F}"),
            bookID: book.id,
            sourceID: sourceID,
            chapterURL: chapterURL,
            chapterTitle: chapter.title,
            content: content,
            cachedAt: resolvedCachedAt
        )
        try repository.saveCachedChapter(cachedChapter)
        return BookshelfSavedChapterContentResult(
            chapter: chapter,
            content: content,
            cachedChapter: cachedChapter,
            trace: pipeline.trace
        )
    }

    private static func iso8601Now() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    private static func requestChapterURL(for chapter: SourceChapter, fallback: String) -> String {
        guard chapter.baseURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            return fallback
        }
        return SourceURLResolver.resolve(fallback, bases: [chapter.baseURL]) ?? fallback
    }
}

private extension String {
    var trimmedNilIfEmpty: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

import Foundation
import ReadSourceEngine

public struct ReaderChapterCachePlanEntry: Equatable, Sendable {
    public var bookID: String
    public var sourceID: String?
    public var chapterURL: String
    public var chapterTitle: String
    public var chapterIndex: Int
    public var priority: Int

    public init(
        bookID: String,
        sourceID: String? = nil,
        chapterURL: String,
        chapterTitle: String,
        chapterIndex: Int,
        priority: Int
    ) {
        self.bookID = bookID
        self.sourceID = sourceID
        self.chapterURL = chapterURL
        self.chapterTitle = chapterTitle
        self.chapterIndex = chapterIndex
        self.priority = priority
    }
}

public struct ReaderChapterCacheRangePlan: Equatable, Sendable {
    public var requestedStartIndex: Int
    public var requestedEndIndex: Int
    public var clampedStartIndex: Int?
    public var clampedEndIndex: Int?
    public var entries: [ReaderChapterCachePlanEntry]

    public init(
        requestedStartIndex: Int,
        requestedEndIndex: Int,
        clampedStartIndex: Int?,
        clampedEndIndex: Int?,
        entries: [ReaderChapterCachePlanEntry]
    ) {
        self.requestedStartIndex = requestedStartIndex
        self.requestedEndIndex = requestedEndIndex
        self.clampedStartIndex = clampedStartIndex
        self.clampedEndIndex = clampedEndIndex
        self.entries = entries
    }
}

public struct ReaderChapterCacheRangePlanner: Sendable {
    public init() {}

    public func plan(
        bookID: String,
        sourceID: String? = nil,
        chapters: [SourceChapter],
        startIndex: Int,
        endIndex: Int,
        basePriority: Int = 0
    ) -> ReaderChapterCacheRangePlan {
        guard !chapters.isEmpty else {
            return ReaderChapterCacheRangePlan(
                requestedStartIndex: startIndex,
                requestedEndIndex: endIndex,
                clampedStartIndex: nil,
                clampedEndIndex: nil,
                entries: []
            )
        }

        let lower = min(max(min(startIndex, endIndex), 0), chapters.count - 1)
        let upper = min(max(max(startIndex, endIndex), 0), chapters.count - 1)
        let candidates = Array(chapters.enumerated())[lower...upper]
        let readable = candidates.compactMap { index, chapter -> (Int, SourceChapter, String)? in
            guard !chapter.isVolume,
                  let url = chapter.url?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !url.isEmpty else {
                return nil
            }
            return (index, chapter, url)
        }

        let total = readable.count
        let entries = readable.enumerated().map { offset, item in
            ReaderChapterCachePlanEntry(
                bookID: bookID,
                sourceID: sourceID,
                chapterURL: item.2,
                chapterTitle: item.1.title,
                chapterIndex: item.0,
                priority: basePriority + total - offset
            )
        }

        return ReaderChapterCacheRangePlan(
            requestedStartIndex: startIndex,
            requestedEndIndex: endIndex,
            clampedStartIndex: lower,
            clampedEndIndex: upper,
            entries: entries
        )
    }
}

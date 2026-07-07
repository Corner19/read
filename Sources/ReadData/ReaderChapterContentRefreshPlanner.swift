import Foundation
import ReadSourceEngine

public enum ReaderChapterContentRefreshScope: String, Codable, Equatable, Sendable {
    case current
    case remaining
    case all
}

public struct ReaderChapterContentRefreshPlan: Equatable, Sendable {
    public var scope: ReaderChapterContentRefreshScope
    public var includesEntireBook: Bool
    public var chapterURLs: [String]

    public init(
        scope: ReaderChapterContentRefreshScope,
        includesEntireBook: Bool,
        chapterURLs: [String]
    ) {
        self.scope = scope
        self.includesEntireBook = includesEntireBook
        self.chapterURLs = chapterURLs
    }
}

public struct ReaderChapterContentRefreshPlanner: Sendable {
    public init() {}

    public func plan(
        chapters: [SourceChapter],
        currentChapter: SourceChapter?,
        fallbackURL: String? = nil,
        fallbackOrder: Int? = nil,
        scope: ReaderChapterContentRefreshScope
    ) -> ReaderChapterContentRefreshPlan {
        switch scope {
        case .all:
            return ReaderChapterContentRefreshPlan(
                scope: scope,
                includesEntireBook: true,
                chapterURLs: []
            )
        case .current:
            return ReaderChapterContentRefreshPlan(
                scope: scope,
                includesEntireBook: false,
                chapterURLs: currentURL(currentChapter: currentChapter, fallbackURL: fallbackURL).map { [$0] } ?? []
            )
        case .remaining:
            let urls = remainingURLs(
                chapters: chapters,
                currentChapter: currentChapter,
                fallbackURL: fallbackURL,
                fallbackOrder: fallbackOrder
            )
            return ReaderChapterContentRefreshPlan(
                scope: scope,
                includesEntireBook: false,
                chapterURLs: urls
            )
        }
    }

    private func remainingURLs(
        chapters: [SourceChapter],
        currentChapter: SourceChapter?,
        fallbackURL: String?,
        fallbackOrder: Int?
    ) -> [String] {
        guard !chapters.isEmpty else {
            return currentURL(currentChapter: currentChapter, fallbackURL: fallbackURL).map { [$0] } ?? []
        }
        let startIndex = currentIndex(
            chapters: chapters,
            currentChapter: currentChapter,
            fallbackURL: fallbackURL,
            fallbackOrder: fallbackOrder
        ) ?? 0
        return chapters[startIndex...]
            .compactMap(readableURL)
    }

    private func currentIndex(
        chapters: [SourceChapter],
        currentChapter: SourceChapter?,
        fallbackURL: String?,
        fallbackOrder: Int?
    ) -> Int? {
        if let url = currentURL(currentChapter: currentChapter, fallbackURL: fallbackURL),
           let index = chapters.firstIndex(where: { readableURL($0) == url }) {
            return index
        }
        if let order = currentChapter?.order ?? fallbackOrder,
           chapters.indices.contains(order) {
            return order
        }
        return nil
    }

    private func currentURL(currentChapter: SourceChapter?, fallbackURL: String?) -> String? {
        readableURL(currentChapter) ?? trimmedURL(fallbackURL)
    }

    private func readableURL(_ chapter: SourceChapter?) -> String? {
        guard let chapter, !chapter.isVolume else {
            return nil
        }
        return trimmedURL(chapter.url)
    }

    private func trimmedURL(_ url: String?) -> String? {
        guard let value = url?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }
}

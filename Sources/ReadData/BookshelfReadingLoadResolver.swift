import Foundation
import ReadSourceEngine

public struct BookshelfReadingLoadResolver<Transport: SourceTransport>: Sendable {
    public var pipeline: SourcePipeline<Transport>

    public init(transport: Transport) {
        self.pipeline = SourcePipeline(transport: transport)
    }

    public init(pipeline: SourcePipeline<Transport>) {
        self.pipeline = pipeline
    }

    public mutating func load(
        source: BookSourceEnvelope,
        bookURL: String,
        tocURL savedTOCURL: String? = nil,
        chapterURL: String? = nil,
        progress: ReaderProgressEnvelope? = nil,
        detailPage: Int = 1,
        tocPage: Int = 1,
        contentPage: Int = 1,
        storedVariables: [String: String] = [:]
    ) throws -> SourceReadingLoadResult {
        let sourceID = Self.sourceID(for: source)
        let info: SourceBookInfo
        let tocURL: String?
        if let savedTOCURL = SourceURLResolver.resolve(savedTOCURL, bases: [bookURL, source.sourceURL]) {
            info = SourceBookInfo(tocURL: savedTOCURL, sourceName: source.name)
            tocURL = savedTOCURL
            pipeline.trace.recordDebug(sourceID: sourceID, message: "≡已获取目录链接,跳过详情页")
        } else {
            info = (try? pipeline.bookInfo(
                source: source,
                bookURL: bookURL,
                page: detailPage,
                storedVariables: storedVariables
            )) ?? SourceBookInfo(sourceName: source.name)
            tocURL = SourceURLResolver.resolve(info.tocURL, bases: [bookURL, source.sourceURL])
        }
        let chapters = try pipeline.chapters(
            source: source,
            bookURL: bookURL,
            tocURL: tocURL,
            page: tocPage,
            storedVariables: storedVariables
        )
        let resolved = Self.selectedChapter(
            from: chapters,
            explicitChapterURL: chapterURL,
            progress: progress
        )
        if let plan = resolved.resumePlan {
            pipeline.trace.recordDebug(
                sourceID: sourceID,
                message: "◇恢复阅读进度:\(resolved.chapter?.title ?? plan.chapterTitle ?? "未知章节") @\(plan.chapterPosition)",
                state: plan.isChapterClamped ? -1 : nil
            )
        }
        if resolved.chapter == nil {
            pipeline.trace.recordDebug(sourceID: sourceID, message: "◇未找到可阅读章节", state: -1)
        }
        let nextChapterURL = Self.nextChapterURL(after: resolved.chapter, in: chapters)
        let chapterContent = try resolved.chapter?.url.map {
            try pipeline.content(
                source: source,
                chapterURL: $0,
                page: contentPage,
                storedVariables: storedVariables,
                chapterTitle: resolved.chapter?.title,
                chapter: resolved.chapter,
                nextChapterURL: nextChapterURL
            )
        }

        return SourceReadingLoadResult(
            bookInfo: info,
            chapters: chapters,
            selectedChapter: resolved.chapter,
            content: chapterContent
        )
    }

    private static func selectedChapter(
        from chapters: [SourceChapter],
        explicitChapterURL: String?,
        progress: ReaderProgressEnvelope?
    ) -> (chapter: SourceChapter?, resumePlan: ReaderResumePlan?) {
        if let explicitChapterURL {
            return (
                chapters.first { $0.url == explicitChapterURL && isReadableChapter($0) }
                    ?? SourceChapter(title: "", url: explicitChapterURL, order: -1),
                nil
            )
        }

        if let progress {
            let plan = ReaderProgressResumeResolver().plan(progress: progress, chapters: chapters)
            let chapter = chapter(at: plan.chapterIndex, in: chapters)
                ?? readableChapter(near: plan.chapterIndex, in: chapters)
            if let chapter {
                return (chapter, plan)
            }
        }

        return (chapters.first(where: isReadableChapter), nil)
    }

    private static func chapter(at index: Int, in chapters: [SourceChapter]) -> SourceChapter? {
        guard chapters.indices.contains(index), isReadableChapter(chapters[index]) else {
            return nil
        }
        return chapters[index]
    }

    private static func readableChapter(near index: Int, in chapters: [SourceChapter]) -> SourceChapter? {
        guard !chapters.isEmpty else {
            return nil
        }
        let clamped = min(max(index, 0), chapters.count - 1)
        for offset in 0..<chapters.count {
            let forward = clamped + offset
            if chapters.indices.contains(forward), isReadableChapter(chapters[forward]) {
                return chapters[forward]
            }
            let backward = clamped - offset
            if chapters.indices.contains(backward), isReadableChapter(chapters[backward]) {
                return chapters[backward]
            }
        }
        return nil
    }

    private static func nextChapterURL(after chapter: SourceChapter?, in chapters: [SourceChapter]) -> String? {
        guard let chapter, !chapters.isEmpty else {
            return nil
        }
        let startIndex: Int
        if let index = chapters.firstIndex(where: { sameChapter($0, as: chapter) }) {
            startIndex = index + 1
        } else {
            startIndex = max(chapter.order + 1, 0)
        }
        if startIndex < chapters.count {
            for index in max(startIndex, 0)..<chapters.count {
                if let url = readableChapterURL(chapters[index]) {
                    return url
                }
            }
        }
        return chapters.lazy.compactMap(readableChapterURL).first
    }

    private static func sameChapter(_ lhs: SourceChapter, as rhs: SourceChapter) -> Bool {
        if let leftURL = lhs.url?.trimmingCharacters(in: .whitespacesAndNewlines),
           let rightURL = rhs.url?.trimmingCharacters(in: .whitespacesAndNewlines),
           !leftURL.isEmpty,
           leftURL == rightURL {
            return true
        }
        return lhs.order == rhs.order && lhs.title == rhs.title
    }

    private static func readableChapterURL(_ chapter: SourceChapter) -> String? {
        guard isReadableChapter(chapter),
              let url = chapter.url?.trimmingCharacters(in: .whitespacesAndNewlines),
              !url.isEmpty else {
            return nil
        }
        return url
    }

    private static func isReadableChapter(_ chapter: SourceChapter) -> Bool {
        guard let url = chapter.url?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty else {
            return false
        }
        let title = chapter.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if chapter.isVolume, !title.isEmpty, url.hasPrefix(title) {
            return false
        }
        return true
    }

    private static func sourceID(for source: BookSourceEnvelope) -> String {
        source.sourceURL ?? source.name ?? "default"
    }
}

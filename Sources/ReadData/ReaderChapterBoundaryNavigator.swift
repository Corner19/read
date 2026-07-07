import Foundation
import ReadSourceEngine

public struct ReaderChapterBoundaryNavigator: Sendable {
    public init() {}

    public func currentChapter(
        chapters: [ShelfBookChapter],
        current: SourceChapter?,
        fallbackTitle: String? = nil,
        fallbackURL: String? = nil,
        fallbackOrder: Int? = nil,
        allowsURLLessChapters: Bool = false
    ) -> SourceChapter? {
        let ordered = orderedChapters(from: chapters, allowsURLLessChapters: allowsURLLessChapters)
        let candidates = currentCandidates(
            current: current,
            fallbackTitle: fallbackTitle,
            fallbackURL: fallbackURL,
            fallbackOrder: fallbackOrder
        )
        guard let index = currentIndex(candidates: candidates, in: ordered) else {
            return nil
        }
        return ordered[index]
    }

    public func adjacentChapter(
        chapters: [ShelfBookChapter],
        current: SourceChapter?,
        action: ReaderNavigationAction,
        fallbackTitle: String? = nil,
        fallbackURL: String? = nil,
        fallbackOrder: Int? = nil,
        allowsURLLessChapters: Bool = false
    ) -> SourceChapter? {
        guard action == .previousPage || action == .nextPage else {
            return nil
        }
        let ordered = orderedChapters(from: chapters, allowsURLLessChapters: allowsURLLessChapters)
        guard let currentIndex = currentIndex(candidates: currentCandidates(
            current: current,
            fallbackTitle: fallbackTitle,
            fallbackURL: fallbackURL,
            fallbackOrder: fallbackOrder
        ), in: ordered) else {
            return nil
        }

        switch action {
        case .previousPage:
            guard currentIndex > 0 else {
                return nil
            }
            return ordered[currentIndex - 1]
        case .nextPage:
            guard currentIndex + 1 < ordered.count else {
                return nil
            }
            return ordered[currentIndex + 1]
        case .toggleControls, .none:
            return nil
        }
    }

    private func orderedChapters(
        from chapters: [ShelfBookChapter],
        allowsURLLessChapters: Bool
    ) -> [SourceChapter] {
        chapters
            .map(\.sourceChapter)
            .filter { isReadableCandidate($0, allowsURLLessChapters: allowsURLLessChapters) }
            .sorted { left, right in
                if left.order != right.order {
                    return left.order < right.order
                }
                return left.title < right.title
            }
    }

    private func isReadableCandidate(
        _ chapter: SourceChapter,
        allowsURLLessChapters: Bool
    ) -> Bool {
        if chapter.url?.readerTrimmedNilIfEmpty != nil {
            return true
        }
        guard allowsURLLessChapters else {
            return false
        }
        return chapter.title.readerTrimmedNilIfEmpty != nil || chapter.order >= 0
    }

    private func currentCandidates(
        current: SourceChapter?,
        fallbackTitle: String?,
        fallbackURL: String?,
        fallbackOrder: Int?
    ) -> [SourceChapter] {
        var candidates = [SourceChapter]()
        if let current {
            candidates.append(current)
        }
        if fallbackTitle?.readerTrimmedNilIfEmpty != nil
            || fallbackURL?.readerTrimmedNilIfEmpty != nil
            || fallbackOrder != nil {
            candidates.append(SourceChapter(
                title: fallbackTitle?.readerTrimmedNilIfEmpty ?? "",
                url: fallbackURL?.readerTrimmedNilIfEmpty,
                order: fallbackOrder ?? -1
            ))
        }
        return candidates
    }

    private func currentIndex(candidates: [SourceChapter], in chapters: [SourceChapter]) -> Int? {
        candidates.lazy.compactMap { currentIndex($0, in: chapters) }.first
    }

    private func currentIndex(_ current: SourceChapter, in chapters: [SourceChapter]) -> Int? {
        if let currentURL = current.url?.readerTrimmedNilIfEmpty,
           let index = chapters.firstIndex(where: { $0.url?.readerTrimmedNilIfEmpty == currentURL }) {
            return index
        }
        let currentTitle = current.title.readerNormalizedChapterTitle
        if !currentTitle.isEmpty,
           let index = chapters.firstIndex(where: { $0.title.readerNormalizedChapterTitle == currentTitle }) {
            return index
        }
        if current.order >= 0,
           let index = chapters.firstIndex(where: { $0.order == current.order }) {
            return index
        }
        return nil
    }
}

private extension String {
    var readerTrimmedNilIfEmpty: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    var readerNormalizedChapterTitle: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
    }
}

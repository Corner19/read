import Foundation
import ReadSourceEngine

public struct ReaderChapterBoundaryPreviewResolver: Sendable {
    private let navigator: ReaderChapterBoundaryNavigator
    private let renderer: ReaderTextRenderer
    private let cachedChapterMatcher: ReaderCachedChapterMatcher

    public init(
        navigator: ReaderChapterBoundaryNavigator = ReaderChapterBoundaryNavigator(),
        renderer: ReaderTextRenderer = ReaderTextRenderer(),
        cachedChapterMatcher: ReaderCachedChapterMatcher = ReaderCachedChapterMatcher()
    ) {
        self.navigator = navigator
        self.renderer = renderer
        self.cachedChapterMatcher = cachedChapterMatcher
    }

    public func previewPage(
        action: ReaderNavigationAction,
        book: ShelfBook,
        currentChapter: SourceChapter?,
        fallbackTitle: String? = nil,
        fallbackURL: String? = nil,
        fallbackOrder: Int? = nil,
        chapters: [ShelfBookChapter],
        cachedChapters: [CachedChapter],
        renderOptions: ReaderRenderOptions
    ) -> ReaderPage? {
        guard let targetChapter = navigator.adjacentChapter(
            chapters: chapters,
            current: currentChapter,
            action: action,
            fallbackTitle: fallbackTitle,
            fallbackURL: fallbackURL,
            fallbackOrder: fallbackOrder,
            allowsURLLessChapters: true
        ),
              let cached = cachedChapterMatcher.cachedChapter(matching: targetChapter, in: cachedChapters)
        else {
            return nil
        }

        let rendered = renderer.render(
            document: ReaderTextDocument(
                bookTitle: book.title,
                chapterTitle: targetChapter.title,
                content: cached.content
            ),
            options: renderOptions
        )
        switch action {
        case .previousPage:
            return rendered.pages.last
        case .nextPage:
            return rendered.pages.first
        case .toggleControls, .none:
            return nil
        }
    }
}

public struct ReaderChapterBoundaryPrefetchEntry: Equatable, Sendable {
    public var action: ReaderNavigationAction
    public var chapter: SourceChapter

    public init(action: ReaderNavigationAction, chapter: SourceChapter) {
        self.action = action
        self.chapter = chapter
    }
}

public struct ReaderChapterBoundaryPrefetchPlanner: Sendable {
    private let navigator: ReaderChapterBoundaryNavigator
    private let cachedChapterMatcher: ReaderCachedChapterMatcher

    public init(
        navigator: ReaderChapterBoundaryNavigator = ReaderChapterBoundaryNavigator(),
        cachedChapterMatcher: ReaderCachedChapterMatcher = ReaderCachedChapterMatcher()
    ) {
        self.navigator = navigator
        self.cachedChapterMatcher = cachedChapterMatcher
    }

    public func missingPreviewChapters(
        currentChapter: SourceChapter?,
        fallbackTitle: String? = nil,
        fallbackURL: String? = nil,
        fallbackOrder: Int? = nil,
        chapters: [ShelfBookChapter],
        cachedChapters: [CachedChapter]
    ) -> [ReaderChapterBoundaryPrefetchEntry] {
        let actions: [ReaderNavigationAction] = [.previousPage, .nextPage]
        return actions.compactMap { action in
            guard let chapter = navigator.adjacentChapter(
                chapters: chapters,
                current: currentChapter,
                action: action,
                fallbackTitle: fallbackTitle,
                fallbackURL: fallbackURL,
                fallbackOrder: fallbackOrder
            ) else {
                return nil
            }
            if let cached = cachedChapterMatcher.cachedChapter(matching: chapter, in: cachedChapters),
               cached.content.kind != .empty {
                return nil
            }
            return ReaderChapterBoundaryPrefetchEntry(action: action, chapter: chapter)
        }
    }
}

public struct ReaderCachedChapterMatcher: Sendable {
    public init() {}

    public func cachedChapter(
        matching chapter: SourceChapter,
        in cachedChapters: [CachedChapter]
    ) -> CachedChapter? {
        if let url = chapter.url?.readerPreviewTrimmedNilIfEmpty,
           let cached = cachedChapters.first(where: { $0.chapterURL.readerPreviewTrimmedNilIfEmpty == url }) {
            return cached
        }
        let titleKey = chapter.title.readerPreviewSearchKey
        guard !titleKey.isEmpty else {
            return nil
        }
        return cachedChapters.first { $0.chapterTitle?.readerPreviewSearchKey == titleKey }
    }
}

private extension String {
    var readerPreviewTrimmedNilIfEmpty: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    var readerPreviewSearchKey: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
    }
}

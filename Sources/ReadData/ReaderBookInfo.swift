import Foundation
import ReadSourceEngine

public struct ReaderBookInfo: Codable, Equatable, Sendable {
    public var title: String
    public var author: String?
    public var sourceID: String?
    public var sourceName: String?
    public var bookURL: String?
    public var tocURL: String?
    public var coverURL: String?
    public var intro: String?
    public var kind: String?
    public var wordCount: String?
    public var latestChapterTitle: String?
    public var currentChapterTitle: String?
    public var currentChapterURL: String?
    public var updatedAt: String?
    public var lastReadAt: String?
    public var canUpdate: Bool?
    public var labels: [String]
    public var shareText: String?
    public var isLocalBook: Bool
    public var openBookURL: URL?
    public var openTOCURL: URL?
    public var openCoverURL: URL?
    public var openCurrentChapterURL: URL?

    public init(
        title: String,
        author: String? = nil,
        sourceID: String? = nil,
        sourceName: String? = nil,
        bookURL: String? = nil,
        tocURL: String? = nil,
        coverURL: String? = nil,
        intro: String? = nil,
        kind: String? = nil,
        wordCount: String? = nil,
        latestChapterTitle: String? = nil,
        currentChapterTitle: String? = nil,
        currentChapterURL: String? = nil,
        updatedAt: String? = nil,
        lastReadAt: String? = nil,
        canUpdate: Bool? = nil,
        labels: [String] = [],
        shareText: String? = nil,
        isLocalBook: Bool = false,
        openBookURL: URL? = nil,
        openTOCURL: URL? = nil,
        openCoverURL: URL? = nil,
        openCurrentChapterURL: URL? = nil
    ) {
        self.title = title
        self.author = author
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.bookURL = bookURL
        self.tocURL = tocURL
        self.coverURL = coverURL
        self.intro = intro
        self.kind = kind
        self.wordCount = wordCount
        self.latestChapterTitle = latestChapterTitle
        self.currentChapterTitle = currentChapterTitle
        self.currentChapterURL = currentChapterURL
        self.updatedAt = updatedAt
        self.lastReadAt = lastReadAt
        self.canUpdate = canUpdate
        self.labels = labels
        self.shareText = shareText
        self.isLocalBook = isLocalBook
        self.openBookURL = openBookURL
        self.openTOCURL = openTOCURL
        self.openCoverURL = openCoverURL
        self.openCurrentChapterURL = openCurrentChapterURL
    }

    public init(book: ShelfBook, currentChapter: SourceChapter? = nil) {
        let defaults = BookshelfBookInfoActionDefaults()
        let bookURL = Self.cleanText(book.bookURL)
        let tocURL = Self.cleanText(defaults.tocURL(for: book))
        let coverURL = Self.cleanText(book.customCoverURL) ?? Self.cleanText(book.coverURL)
        let currentChapterURL = Self.cleanText(currentChapter?.url)
        let bases = [bookURL, tocURL]
        self.init(
            title: Self.cleanText(book.title) ?? "阅读",
            author: Self.cleanText(book.author),
            sourceID: Self.cleanText(book.sourceID),
            sourceName: Self.cleanText(book.sourceName),
            bookURL: bookURL,
            tocURL: tocURL,
            coverURL: coverURL,
            intro: Self.cleanIntro(book.customIntro) ?? Self.cleanIntro(book.intro),
            kind: Self.cleanText(book.kind),
            wordCount: Self.cleanText(book.wordCount),
            latestChapterTitle: Self.cleanText(book.latestChapterTitle),
            currentChapterTitle: Self.cleanText(currentChapter?.title),
            currentChapterURL: currentChapterURL,
            updatedAt: Self.cleanText(book.updatedAt),
            lastReadAt: Self.cleanText(book.lastReadAt),
            canUpdate: book.canUpdate,
            labels: defaults.labels(for: book),
            shareText: defaults.shareText(for: book),
            isLocalBook: Self.isLocalBook(book),
            openBookURL: Self.webURL(from: bookURL, bases: []),
            openTOCURL: Self.webURL(from: tocURL, bases: [bookURL]),
            openCoverURL: Self.webURL(from: coverURL, bases: bases),
            openCurrentChapterURL: Self.webURL(from: currentChapterURL, bases: bases)
        )
    }

    public var sourceDisplayName: String? {
        sourceName ?? sourceID
    }

    public var statusText: String? {
        if isLocalBook {
            return "本地书籍"
        }
        if canUpdate == false {
            return "已关闭书架更新"
        }
        return nil
    }

    public static func webURL(from value: String?, bases: [String?] = []) -> URL? {
        guard let value else {
            return nil
        }
        let cleaned = cleanedWebURLString(value)
        guard let resolved = SourceURLResolver.resolve(cleaned, bases: bases),
              let url = URL(string: resolved),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }

    public static func cleanedWebURLString(_ value: String) -> String {
        var cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
        for marker in [",{", "##"] {
            if let range = cleaned.range(of: marker) {
                cleaned = String(cleaned[..<range.lowerBound])
            }
        }
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cleanText(_ value: String?) -> String? {
        let cleaned = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned?.isEmpty == false ? cleaned : nil
    }

    private static func cleanIntro(_ value: String?) -> String? {
        guard let value else {
            return nil
        }
        return SourceTextSanitizer().sanitizeBookIntro(value)
    }

    private static func isLocalBook(_ book: ShelfBook) -> Bool {
        let normalizedSourceID = book.sourceID?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normalizedSourceID == "loc_book" || normalizedSourceID == "local" {
            return true
        }
        guard let bookURL = book.bookURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              let scheme = URL(string: bookURL)?.scheme?.lowercased() else {
            return false
        }
        return scheme == "file" || scheme == "local"
    }
}

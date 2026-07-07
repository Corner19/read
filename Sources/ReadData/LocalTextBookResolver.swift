import Foundation
import ReadCompatibility
import ReadSourceEngine

public struct LocalTextBookMatch: Equatable, Sendable {
    public var id: String
    public var document: LocalBookDocument

    public init(id: String, document: LocalBookDocument) {
        self.id = id
        self.document = document
    }
}

public struct LocalTextBookReadingData: Equatable, Sendable {
    public var book: ShelfBook
    public var chapters: [SourceChapter]
    public var cachedChapterCount: Int

    public init(book: ShelfBook, chapters: [SourceChapter], cachedChapterCount: Int) {
        self.book = book
        self.chapters = chapters
        self.cachedChapterCount = cachedChapterCount
    }
}

public enum LocalTextBookResolverError: Error, Equatable, LocalizedError, Sendable {
    case unsupportedBook
    case localBookNotFound(String)
    case unsupportedFormat(LocalBookFormat)
    case emptyContent

    public var errorDescription: String? {
        switch self {
        case .unsupportedBook:
            return "当前书籍不是本地 TXT。"
        case .localBookNotFound(let identity):
            return "未找到本地 TXT：\(identity)"
        case .unsupportedFormat(let format):
            return "当前本地书格式不是 TXT：\(format.rawValue)"
        case .emptyContent:
            return "当前本地 TXT 没有可重建的正文。"
        }
    }
}

public struct LocalTextBookResolver: Sendable {
    public static let defaultSourceID = "loc_book"

    public init() {}

    public func resolve(book: ShelfBook, repository: CompatibilityRepository) throws -> LocalTextBookMatch {
        guard Self.isLocalTextBook(book) else {
            throw LocalTextBookResolverError.unsupportedBook
        }

        let candidates = Self.localBookIDCandidates(for: book)
        for candidate in candidates {
            if let document = try repository.localBook(id: candidate) {
                return try Self.validatedMatch(id: candidate, document: document)
            }
        }

        let normalizedTitle = book.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = try repository.localBooks().enumerated().first(where: { _, document in
            document.title.trimmingCharacters(in: .whitespacesAndNewlines) == normalizedTitle
        }) {
            let fallbackID = "\(match.element.format.rawValue):\(match.element.title)"
            return try Self.validatedMatch(id: fallbackID, document: match.element)
        }

        throw LocalTextBookResolverError.localBookNotFound(candidates.first ?? book.id)
    }

    public func prepareReadingData(
        book: ShelfBook,
        match: LocalTextBookMatch,
        repository: CompatibilityRepository,
        cachedAt: String = ISO8601DateFormatter().string(from: Date())
    ) throws -> LocalTextBookReadingData {
        let normalizedBook = Self.normalizedBook(book, localBookID: match.id, document: match.document, updatedAt: cachedAt)
        let chapters = Self.sourceChapters(for: match.document, localBookID: match.id)
        try repository.saveShelfBook(normalizedBook)
        _ = try repository.replaceShelfBookChapters(
            chapters,
            bookID: normalizedBook.id,
            sourceID: normalizedBook.sourceID,
            cachedAt: cachedAt,
            deletesAllSourcesForBook: true
        )

        var cachedChapterCount = 0
        for (index, chapter) in match.document.chapters.enumerated() {
            let sourceChapter = chapters[index]
            guard let chapterURL = sourceChapter.url else {
                continue
            }
            try repository.saveCachedChapter(CachedChapter(
                id: [normalizedBook.id, chapterURL].joined(separator: "\u{1F}"),
                bookID: normalizedBook.id,
                sourceID: normalizedBook.sourceID,
                chapterURL: chapterURL,
                chapterTitle: chapter.title,
                content: chapter.content,
                cachedAt: cachedAt
            ))
            cachedChapterCount += 1
        }

        return LocalTextBookReadingData(
            book: normalizedBook,
            chapters: chapters,
            cachedChapterCount: cachedChapterCount
        )
    }

    public static func isLocalTextBook(_ book: ShelfBook) -> Bool {
        if let sourceID = trimmed(book.sourceID)?.lowercased(),
           sourceID == defaultSourceID || sourceID == "local" {
            return true
        }
        guard let bookURL = trimmed(book.bookURL),
              let scheme = URLComponents(string: bookURL)?.scheme?.lowercased() else {
            return false
        }
        return scheme == "file" || scheme == "local"
    }

    public static func normalizedBook(
        _ book: ShelfBook,
        localBookID: String,
        document: LocalBookDocument,
        updatedAt: String
    ) -> ShelfBook {
        var normalized = book
        normalized.sourceID = trimmed(book.sourceID) ?? defaultSourceID
        normalized.sourceName = trimmed(book.sourceName) ?? "本地 TXT"
        normalized.bookURL = trimmed(book.bookURL) ?? localBookURL(for: localBookID)
        normalized.kind = trimmed(book.kind) ?? "本地TXT"
        normalized.latestChapterTitle = document.chapters.last?.title ?? book.latestChapterTitle
        normalized.updatedAt = updatedAt
        if let charset = trimmed(document.charset) {
            var raw = normalized.rawAndroidJSON?.objectValue ?? [:]
            raw["charset"] = .string(charset)
            normalized.rawAndroidJSON = .object(raw)
        }
        return normalized
    }

    public static func sourceChapters(for document: LocalBookDocument, localBookID: String) -> [SourceChapter] {
        document.chapters.map { chapter in
            SourceChapter(
                title: chapter.title,
                url: localChapterURL(localBookID: localBookID, chapter: chapter),
                order: chapter.order
            )
        }
    }

    public static func readerDocument(
        bookTitle: String,
        localDocument: LocalBookDocument,
        chapter: SourceChapter
    ) -> ReaderTextDocument? {
        let localChapter = localDocument.chapters.first { $0.order == chapter.order }
            ?? localDocument.chapters.first { $0.title.searchKey == chapter.title.searchKey }
        guard let localChapter else {
            return nil
        }
        return ReaderTextDocument(
            bookTitle: bookTitle,
            chapterTitle: localChapter.title,
            content: localChapter.content
        )
    }

    public static func reconstructedText(from document: LocalBookDocument) throws -> String {
        let chapters = document.chapters.sorted { left, right in
            if left.order == right.order {
                return left.title.localizedStandardCompare(right.title) == .orderedAscending
            }
            return left.order < right.order
        }
        let parts = chapters.map { chapter in
            let title = chapter.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let body = chapter.content.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if title == "正文" {
                return body
            }
            return [title, body].filter { !$0.isEmpty }.joined(separator: "\n")
        }
        let text = parts
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw LocalTextBookResolverError.emptyContent
        }
        return text
    }

    private static func validatedMatch(id: String, document: LocalBookDocument) throws -> LocalTextBookMatch {
        guard document.format == .txt else {
            throw LocalTextBookResolverError.unsupportedFormat(document.format)
        }
        return LocalTextBookMatch(id: id, document: document)
    }

    private static func localBookIDCandidates(for book: ShelfBook) -> [String] {
        var candidates = [String]()
        append(book.id, to: &candidates)
        append(trimmed(book.bookURL), to: &candidates)
        append(decodedLocalBookID(from: book.bookURL), to: &candidates)
        append("txt:\(book.title)", to: &candidates)
        append(book.title, to: &candidates)
        return candidates
    }

    private static func decodedLocalBookID(from bookURL: String?) -> String? {
        guard let trimmedURL = trimmed(bookURL),
              let components = URLComponents(string: trimmedURL),
              let scheme = components.scheme?.lowercased(),
              scheme == "local" || scheme == "file" else {
            return nil
        }

        let host = components.host?.removingPercentEncoding?.trimmingCharacters(in: .whitespacesAndNewlines)
        let path = components.percentEncodedPath.removingPercentEncoding?
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let host, !host.isEmpty, let path, !path.isEmpty {
            return "\(host):\(path.removingTXTPathExtension)"
        }
        if let path, !path.isEmpty {
            return path.removingTXTPathExtension
        }
        return host?.isEmpty == false ? host : nil
    }

    private static func localBookURL(for localBookID: String) -> String {
        "local://\(percentEncodedPath(localBookID.replacingOccurrences(of: ":", with: "/")))"
    }

    private static func localChapterURL(localBookID: String, chapter: LocalBookChapter) -> String {
        let chapterID = chapter.href?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? chapter.href!
            : "\(chapter.order)-\(chapter.title)"
        return "local://chapter/\(percentEncodedPath(localBookID))/\(percentEncodedPath(chapterID))"
    }

    private static func percentEncodedPath(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
    }

    private static func append(_ value: String?, to values: inout [String]) {
        guard let value = trimmed(value), !values.contains(value) else {
            return
        }
        values.append(value)
    }

    private static func trimmed(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}

private extension String {
    var removingTXTPathExtension: String {
        guard lowercased().hasSuffix(".txt") else {
            return self
        }
        return String(dropLast(4))
    }

    var searchKey: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
    }
}

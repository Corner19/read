import Foundation
import ReadCompatibility
import ReadSourceEngine

public enum ChapterCacheStatus: String, Codable, Equatable, Sendable {
    case pending
    case running
    case paused
    case succeeded
    case failed
    case cancelled
}

public struct ChapterCacheQueueItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var bookID: String
    public var sourceID: String?
    public var chapterURL: String
    public var chapterTitle: String?
    public var priority: Int
    public var status: ChapterCacheStatus
    public var retryCount: Int
    public var enqueuedAt: String
    public var startedAt: String?
    public var finishedAt: String?
    public var message: String?

    public init(
        id: String,
        bookID: String,
        sourceID: String? = nil,
        chapterURL: String,
        chapterTitle: String? = nil,
        priority: Int = 0,
        status: ChapterCacheStatus = .pending,
        retryCount: Int = 0,
        enqueuedAt: String,
        startedAt: String? = nil,
        finishedAt: String? = nil,
        message: String? = nil
    ) {
        self.id = id
        self.bookID = bookID
        self.sourceID = sourceID
        self.chapterURL = chapterURL
        self.chapterTitle = chapterTitle
        self.priority = priority
        self.status = status
        self.retryCount = retryCount
        self.enqueuedAt = enqueuedAt
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.message = message
    }
}

public struct CachedChapter: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var bookID: String
    public var sourceID: String?
    public var chapterURL: String
    public var chapterTitle: String?
    public var contentType: SourceChapterContentKind
    public var text: String
    public var imageURLs: [String]
    public var imageClickURLs: [String]
    public var cachedAt: String
    public var byteCount: Int

    public init(
        id: String,
        bookID: String,
        sourceID: String? = nil,
        chapterURL: String,
        chapterTitle: String? = nil,
        contentType: SourceChapterContentKind,
        text: String,
        imageURLs: [String] = [],
        imageClickURLs: [String] = [],
        cachedAt: String,
        byteCount: Int? = nil
    ) {
        self.id = id
        self.bookID = bookID
        self.sourceID = sourceID
        self.chapterURL = chapterURL
        self.chapterTitle = chapterTitle
        self.contentType = contentType
        self.text = text
        self.imageURLs = imageURLs
        self.imageClickURLs = imageClickURLs
        self.cachedAt = cachedAt
        self.byteCount = byteCount ?? Self.estimatedByteCount(
            text: text,
            imageURLs: imageURLs,
            imageClickURLs: imageClickURLs
        )
    }

    public init(
        id: String,
        bookID: String,
        sourceID: String? = nil,
        chapterURL: String,
        chapterTitle: String? = nil,
        content: SourceChapterContent,
        cachedAt: String,
        byteCount: Int? = nil
    ) {
        self.init(
            id: id,
            bookID: bookID,
            sourceID: sourceID,
            chapterURL: chapterURL,
            chapterTitle: chapterTitle,
            contentType: content.kind,
            text: content.text,
            imageURLs: content.imageURLs,
            imageClickURLs: content.imageClickURLs,
            cachedAt: cachedAt,
            byteCount: byteCount
        )
    }

    public var content: SourceChapterContent {
        SourceChapterContent(text: text, imageURLs: imageURLs, imageClickURLs: imageClickURLs)
    }

    private static func estimatedByteCount(text: String, imageURLs: [String], imageClickURLs: [String]) -> Int {
        text.utf8.count
            + imageURLs.joined(separator: "\n").utf8.count
            + imageClickURLs.joined(separator: "\n").utf8.count
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case bookID
        case sourceID
        case chapterURL
        case chapterTitle
        case contentType
        case text
        case imageURLs
        case imageClickURLs
        case cachedAt
        case byteCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            bookID: try container.decode(String.self, forKey: .bookID),
            sourceID: try container.decodeIfPresent(String.self, forKey: .sourceID),
            chapterURL: try container.decode(String.self, forKey: .chapterURL),
            chapterTitle: try container.decodeIfPresent(String.self, forKey: .chapterTitle),
            contentType: try container.decode(SourceChapterContentKind.self, forKey: .contentType),
            text: try container.decode(String.self, forKey: .text),
            imageURLs: try container.decodeIfPresent([String].self, forKey: .imageURLs) ?? [],
            imageClickURLs: try container.decodeIfPresent([String].self, forKey: .imageClickURLs) ?? [],
            cachedAt: try container.decode(String.self, forKey: .cachedAt),
            byteCount: try container.decodeIfPresent(Int.self, forKey: .byteCount)
        )
    }
}

public struct ShelfBookChapter: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var bookID: String
    public var sourceID: String?
    public var chapterURL: String?
    public var chapterTitle: String
    public var order: Int
    public var isVolume: Bool
    public var isVIP: Bool
    public var isPay: Bool
    public var tag: String?
    public var wordCount: String?
    public var variable: JSONValue?
    public var imageURL: String?
    public var baseURL: String?
    public var cachedAt: String

    public init(
        id: String,
        bookID: String,
        sourceID: String? = nil,
        chapterURL: String? = nil,
        chapterTitle: String,
        order: Int,
        isVolume: Bool = false,
        isVIP: Bool = false,
        isPay: Bool = false,
        tag: String? = nil,
        wordCount: String? = nil,
        variable: JSONValue? = nil,
        imageURL: String? = nil,
        baseURL: String? = nil,
        cachedAt: String
    ) {
        self.id = id
        self.bookID = bookID
        self.sourceID = sourceID
        self.chapterURL = chapterURL
        self.chapterTitle = chapterTitle
        self.order = order
        self.isVolume = isVolume
        self.isVIP = isVIP
        self.isPay = isPay
        self.tag = tag
        self.wordCount = wordCount
        self.variable = variable
        self.imageURL = imageURL
        self.baseURL = baseURL
        self.cachedAt = cachedAt
    }

    public init(bookID: String, sourceID: String? = nil, chapter: SourceChapter, cachedAt: String) {
        self.init(
            id: ["shelf-book-chapter", bookID, sourceID ?? "", String(chapter.order), chapter.url ?? chapter.title]
                .joined(separator: "\u{1F}"),
            bookID: bookID,
            sourceID: sourceID,
            chapterURL: chapter.url,
            chapterTitle: chapter.title,
            order: chapter.order,
            isVolume: chapter.isVolume,
            isVIP: chapter.isVIP,
            isPay: chapter.isPay,
            tag: chapter.tag,
            wordCount: chapter.wordCount,
            variable: chapter.variable,
            imageURL: chapter.imageURL,
            baseURL: chapter.baseURL,
            cachedAt: cachedAt
        )
    }

    public var sourceChapter: SourceChapter {
        SourceChapter(
            title: chapterTitle,
            url: chapterURL,
            order: order,
            isVolume: isVolume,
            isVIP: isVIP,
            isPay: isPay,
            tag: tag,
            wordCount: wordCount,
            variable: variable,
            imageURL: imageURL,
            baseURL: baseURL
        )
    }
}

public struct ShelfBookChapterResolver: Sendable {
    public init() {}

    public func currentChapter(
        chapters: [ShelfBookChapter],
        progress: ReaderProgressEnvelope? = nil
    ) -> SourceChapter? {
        guard !chapters.isEmpty else {
            return nil
        }
        let ordered = chapters.sorted { left, right in
            if left.order != right.order {
                return left.order < right.order
            }
            return left.id < right.id
        }
        if let index = progress?.chapterIndex, ordered.indices.contains(index) {
            return ordered[index].sourceChapter
        }
        if let chapterTitle = progress?.chapterTitle.map(Self.normalize),
           let chapter = ordered.first(where: { Self.normalize($0.chapterTitle) == chapterTitle }) {
            return chapter.sourceChapter
        }
        return ordered.first?.sourceChapter
    }

    private static func normalize(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
    }
}

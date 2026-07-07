import Foundation
import ReadCompatibility
import ReadSourceEngine

public enum LocalTextCharsetUpdateError: Error, Equatable, LocalizedError, Sendable {
    case missingOriginalData(String)
    case emptyCharset
    case invalidCharset(String)

    public var errorDescription: String? {
        switch self {
        case .missingOriginalData(let title):
            return "\(title) 缺少原始 TXT 数据，无法重新设置编码。"
        case .emptyCharset:
            return "编码不能为空。"
        case .invalidCharset(let charset):
            return "无法按 \(charset) 解码当前 TXT。"
        }
    }
}

public struct LocalTextCharsetUpdateResult: Equatable, Sendable {
    public var localBookID: String
    public var book: ShelfBook
    public var document: LocalBookDocument
    public var chapters: [SourceChapter]
    public var charset: String
    public var selectedRuleID: String?
    public var selectedRuleName: String?
    public var savedChapterCount: Int
    public var cachedChapterCount: Int
    public var deletedCachedChapterCount: Int
    public var trace: SourceTrace

    public init(
        localBookID: String,
        book: ShelfBook,
        document: LocalBookDocument,
        chapters: [SourceChapter],
        charset: String,
        selectedRuleID: String?,
        selectedRuleName: String?,
        savedChapterCount: Int,
        cachedChapterCount: Int,
        deletedCachedChapterCount: Int,
        trace: SourceTrace
    ) {
        self.localBookID = localBookID
        self.book = book
        self.document = document
        self.chapters = chapters
        self.charset = charset
        self.selectedRuleID = selectedRuleID
        self.selectedRuleName = selectedRuleName
        self.savedChapterCount = savedChapterCount
        self.cachedChapterCount = cachedChapterCount
        self.deletedCachedChapterCount = deletedCachedChapterCount
        self.trace = trace
    }
}

public struct LocalTextCharsetUpdateResolver: Sendable {
    public static let commonCharsets = [
        "utf-8",
        "gb18030",
        "gbk",
        "big5",
        "big5-hkscs",
        "utf-16",
        "iso-8859-1"
    ]

    private let localResolver = LocalTextBookResolver()

    public init() {}

    public func update(
        book: ShelfBook,
        charset rawCharset: String,
        repository: CompatibilityRepository,
        cachedAt: String = ISO8601DateFormatter().string(from: Date())
    ) throws -> LocalTextCharsetUpdateResult {
        let charset = rawCharset.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !charset.isEmpty else {
            throw LocalTextCharsetUpdateError.emptyCharset
        }

        let match = try localResolver.resolve(book: book, repository: repository)
        guard let originalData = match.document.originalData else {
            throw LocalTextCharsetUpdateError.missingOriginalData(match.document.title)
        }
        guard let text = SourceCharset.string(from: originalData, charset: charset)?.strippingUnicodeBOM else {
            throw LocalTextCharsetUpdateError.invalidCharset(charset)
        }

        let rules = try repository.textTocRules(enabledOnly: false)
        let imported = try TextTocRuleTXTImporter().importBook(
            text: text,
            title: match.document.title,
            author: match.document.author,
            rules: rules
        )
        var document = imported.document
        document.originalData = originalData
        document.charset = charset
        document.cover = match.document.cover
        document.resources = match.document.resources
        document.navigationLinks = match.document.navigationLinks
        document.remoteResources = match.document.remoteResources
        document.protectionInfo = match.document.protectionInfo

        _ = try repository.saveLocalBook(document, id: match.id)
        let deletedCachedChapterCount = try repository.deleteCachedChapters(bookID: book.id)
        let readingData = try localResolver.prepareReadingData(
            book: book.withLocalTextCharset(charset),
            match: LocalTextBookMatch(id: match.id, document: document),
            repository: repository,
            cachedAt: cachedAt
        )
        let trace = Self.trace(
            book: readingData.book,
            charset: charset,
            importResult: imported,
            savedChapterCount: readingData.chapters.count,
            cachedChapterCount: readingData.cachedChapterCount,
            deletedCachedChapterCount: deletedCachedChapterCount
        )

        return LocalTextCharsetUpdateResult(
            localBookID: match.id,
            book: readingData.book,
            document: document,
            chapters: readingData.chapters,
            charset: charset,
            selectedRuleID: imported.selectedRuleID,
            selectedRuleName: imported.selectedRuleName,
            savedChapterCount: readingData.chapters.count,
            cachedChapterCount: readingData.cachedChapterCount,
            deletedCachedChapterCount: deletedCachedChapterCount,
            trace: trace
        )
    }

    private static func trace(
        book: ShelfBook,
        charset: String,
        importResult: TextTocRuleImportResult,
        savedChapterCount: Int,
        cachedChapterCount: Int,
        deletedCachedChapterCount: Int
    ) -> SourceTrace {
        let sourceID = book.sourceID ?? book.id
        var trace = SourceTrace()
        trace.recordDebug(sourceID: sourceID, message: "⇒设置TXT编码:\(book.title)")
        trace.recordDebug(sourceID: sourceID, message: "◇编码:\(charset)")
        if let selectedRuleName = importResult.selectedRuleName ?? importResult.selectedRuleID {
            trace.recordDebug(sourceID: sourceID, message: "◇命中规则:\(selectedRuleName)")
        }
        trace.recordDebug(sourceID: sourceID, message: "◇保存目录:\(savedChapterCount)章")
        trace.recordDebug(sourceID: sourceID, message: "◇写入缓存:\(cachedChapterCount)章")
        trace.recordDebug(sourceID: sourceID, message: "◇清理旧缓存:\(deletedCachedChapterCount)章")
        trace.recordDebug(sourceID: sourceID, message: "└设置TXT编码完成:\(book.title)", state: 1000)
        return trace
    }
}

private extension ShelfBook {
    func withLocalTextCharset(_ charset: String) -> ShelfBook {
        var updated = self
        var raw = updated.rawAndroidJSON?.objectValue ?? [:]
        raw["charset"] = .string(charset)
        updated.rawAndroidJSON = raw.isEmpty ? updated.rawAndroidJSON : .object(raw)
        return updated
    }
}

private extension String {
    var strippingUnicodeBOM: String {
        first == "\u{feff}" ? String(dropFirst()) : self
    }
}

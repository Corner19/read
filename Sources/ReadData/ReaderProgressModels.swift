import Foundation
import ReadCompatibility
import ReadSourceEngine

public struct ReaderProgressEnvelope: Codable, Equatable, RawJSONRoundTrippable, Sendable {
    public var raw: [String: JSONValue]

    public init(raw: [String: JSONValue]) {
        self.raw = raw
    }

    public init(snapshot: ReaderPositionSnapshot, bookURL: String? = nil) {
        var raw: [String: JSONValue] = [
            "durChapterIndex": .number(Double(snapshot.chapterIndex)),
            "durChapterPos": .number(Double(snapshot.chapterPosition)),
            "durChapterTitle": snapshot.chapterTitle.map(JSONValue.string) ?? .null,
            "pageIndex": .number(Double(snapshot.pageIndex)),
            "pageCount": .number(Double(snapshot.pageCount)),
            "progress": .number(snapshot.progress)
        ]
        if let bookURL {
            raw["bookUrl"] = .string(bookURL)
        }
        if let bookTitle = snapshot.bookTitle {
            raw["bookName"] = .string(bookTitle)
        }
        if let bookAuthor = snapshot.bookAuthor {
            raw["author"] = .string(bookAuthor)
        }
        if let readAt = snapshot.readAt {
            raw["durChapterTime"] = .string(readAt)
        }
        self.raw = raw
    }

    public init(data: Data) throws {
        self.raw = try RoundTrip.decodeObject(data)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.raw = try container.decode([String: JSONValue].self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }

    public var id: String {
        firstText(["id", "bookUrl", "url"]) ?? syntheticID
    }

    public var bookTitle: String? {
        firstText(["name", "bookName", "title"])
    }

    public var bookAuthor: String? {
        firstText(["author", "bookAuthor"])
    }

    public var chapterIndex: Int {
        firstInt(["durChapterIndex", "chapterIndex"]) ?? 0
    }

    public var chapterPosition: Int {
        firstInt(["durChapterPos", "chapterPos", "chapterPosition", "position"]) ?? 0
    }

    public var chapterTitle: String? {
        firstText(["durChapterTitle", "chapterTitle", "chapterName"])
    }

    public var pageIndex: Int {
        firstInt(["pageIndex", "page", "pageNo"]) ?? 0
    }

    public var pageCount: Int {
        firstInt(["pageCount", "totalPage", "totalPages"]) ?? 1
    }

    public var progress: Double? {
        firstDouble(["progress", "durChapterProgress"])
    }

    public var readAt: String? {
        firstText(["durChapterTime", "updatedAt", "readAt"])
    }

    public var totalChapterCount: Int? {
        firstInt(["totalChapterNum", "totalChapterCount", "chapterCount", "chapterSize"])
    }

    public func exportedData() throws -> Data {
        try RoundTrip.encodeObject(raw)
    }

    public func copyingBookIdentity(title: String, author: String?, bookURL: String) -> ReaderProgressEnvelope {
        var updated = raw
        updated["id"] = .string(bookURL)
        updated["bookUrl"] = .string(bookURL)
        updated["name"] = .string(title)
        updated["bookName"] = .string(title)
        if let author, !author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            updated["author"] = .string(author)
            updated["bookAuthor"] = .string(author)
        } else {
            updated.removeValue(forKey: "author")
            updated.removeValue(forKey: "bookAuthor")
        }
        return ReaderProgressEnvelope(raw: updated)
    }

    public func copyingResumePlan(_ plan: ReaderResumePlan) -> ReaderProgressEnvelope {
        var updated = raw
        updated["durChapterIndex"] = .number(Double(plan.chapterIndex))
        updated["chapterIndex"] = .number(Double(plan.chapterIndex))
        updated["durChapterPos"] = .number(Double(plan.chapterPosition))
        updated["chapterPosition"] = .number(Double(plan.chapterPosition))
        updated["pageIndex"] = .number(Double(plan.pageIndex))
        updated["pageCount"] = .number(Double(plan.pageCount))
        updated["progress"] = .number(plan.progress)
        if let chapterTitle = plan.chapterTitle {
            updated["durChapterTitle"] = .string(chapterTitle)
            updated["chapterTitle"] = .string(chapterTitle)
        } else {
            updated["durChapterTitle"] = .null
            updated["chapterTitle"] = .null
        }
        return ReaderProgressEnvelope(raw: updated)
    }

    private var syntheticID: String {
        [
            "progress",
            bookTitle,
            bookAuthor,
            chapterTitle,
            String(chapterIndex),
            String(chapterPosition),
            readAt
        ]
        .compactMap { value in
            let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed?.isEmpty == false ? trimmed : nil
        }
        .joined(separator: "::")
    }

    private func firstText(_ keys: [String]) -> String? {
        keys.lazy.compactMap { raw[$0]?.textValue }.first
    }

    private func firstInt(_ keys: [String]) -> Int? {
        keys.lazy.compactMap { key in
            if let number = raw[key]?.numberValue {
                return Int(number)
            }
            if let text = raw[key]?.textValue {
                return Int(text)
            }
            return nil
        }.first
    }

    private func firstDouble(_ keys: [String]) -> Double? {
        keys.lazy.compactMap { key in
            if let number = raw[key]?.numberValue {
                return number
            }
            if let text = raw[key]?.textValue {
                return Double(text)
            }
            return nil
        }.first
    }
}

public struct ReaderResumePlan: Codable, Equatable, Sendable {
    public var bookTitle: String?
    public var bookAuthor: String?
    public var chapterIndex: Int
    public var chapterTitle: String?
    public var chapterURL: String?
    public var chapterPosition: Int
    public var pageIndex: Int
    public var pageCount: Int
    public var progress: Double
    public var readAt: String?
    public var isChapterClamped: Bool
    public var isPositionClamped: Bool

    public init(
        bookTitle: String?,
        bookAuthor: String?,
        chapterIndex: Int,
        chapterTitle: String?,
        chapterURL: String?,
        chapterPosition: Int,
        pageIndex: Int,
        pageCount: Int,
        progress: Double,
        readAt: String?,
        isChapterClamped: Bool,
        isPositionClamped: Bool
    ) {
        self.bookTitle = bookTitle
        self.bookAuthor = bookAuthor
        self.chapterIndex = chapterIndex
        self.chapterTitle = chapterTitle
        self.chapterURL = chapterURL
        self.chapterPosition = chapterPosition
        self.pageIndex = pageIndex
        self.pageCount = max(pageCount, 1)
        self.progress = min(max(progress, 0), 1)
        self.readAt = readAt
        self.isChapterClamped = isChapterClamped
        self.isPositionClamped = isPositionClamped
    }
}

public struct ReaderProgressResumeResolver: Sendable {
    public init() {}

    public func latestProgress(
        from records: [ReaderProgressEnvelope],
        bookTitle: String? = nil,
        author: String? = nil
    ) -> ReaderProgressEnvelope? {
        records
            .filter { record in
                bookTitle.map { normalize(record.bookTitle) == normalize($0) } ?? true
            }
            .filter { record in
                author.map { normalize(record.bookAuthor) == normalize($0) } ?? true
            }
            .max { lhs, rhs in
                sortKey(lhs) < sortKey(rhs)
            }
    }

    public func plan(
        progress: ReaderProgressEnvelope,
        chapters: [SourceChapter],
        renderedChapter: ReaderRenderResult? = nil
    ) -> ReaderResumePlan {
        let resolvedChapter = chapter(for: progress, chapters: chapters)
        let chapter = resolvedChapter.chapter
        let position = resolvedPosition(progress.chapterPosition, renderedChapter: renderedChapter)
        let resolvedPage = page(forPosition: position.value, fallbackPageIndex: progress.pageIndex, renderedChapter: renderedChapter)
        let pageCount = renderedChapter?.pages.count ?? progress.pageCount
        let progressValue = renderedChapter?.pages[safe: resolvedPage]?.progress
            ?? progress.progress
            ?? Double(resolvedPage + 1) / Double(max(pageCount, 1))

        return ReaderResumePlan(
            bookTitle: progress.bookTitle,
            bookAuthor: progress.bookAuthor,
            chapterIndex: resolvedChapter.index,
            chapterTitle: chapter?.title ?? progress.chapterTitle,
            chapterURL: chapter?.url,
            chapterPosition: position.value,
            pageIndex: resolvedPage,
            pageCount: max(pageCount, 1),
            progress: progressValue,
            readAt: progress.readAt,
            isChapterClamped: resolvedChapter.clamped,
            isPositionClamped: position.clamped
        )
    }

    public func plan(
        records: [ReaderProgressEnvelope],
        bookTitle: String? = nil,
        author: String? = nil,
        chapters: [SourceChapter],
        renderedChapter: ReaderRenderResult? = nil
    ) -> ReaderResumePlan? {
        latestProgress(from: records, bookTitle: bookTitle, author: author).map {
            plan(progress: $0, chapters: chapters, renderedChapter: renderedChapter)
        }
    }

    private func chapter(
        for progress: ReaderProgressEnvelope,
        chapters: [SourceChapter]
    ) -> (chapter: SourceChapter?, index: Int, clamped: Bool) {
        guard !chapters.isEmpty else {
            return (nil, max(progress.chapterIndex, 0), true)
        }

        let resolvedIndex = androidDurChapterIndex(for: progress, chapters: chapters)
        return (chapters[resolvedIndex], resolvedIndex, resolvedIndex != progress.chapterIndex)
    }

    private func androidDurChapterIndex(
        for progress: ReaderProgressEnvelope,
        chapters: [SourceChapter]
    ) -> Int {
        let oldIndex = progress.chapterIndex
        if oldIndex <= 0 {
            return 0
        }

        let oldChapterNumber = chapterNumber(in: progress.chapterTitle)
        let oldName = pureChapterName(progress.chapterTitle)
        let estimatedIndex: Int
        if let oldChapterCount = progress.totalChapterCount, oldChapterCount > 0 {
            estimatedIndex = oldIndex * oldChapterCount / chapters.count
        } else {
            estimatedIndex = oldIndex
        }
        let lowerBound = max(0, min(oldIndex, estimatedIndex) - 10)
        let upperBound = min(chapters.count - 1, max(oldIndex, estimatedIndex) + 10)

        var bestNameSimilarity = 0.0
        var bestIndex = 0
        var bestChapterNumber = 0

        if !oldName.isEmpty {
            for index in lowerBound...upperBound {
                let similarity = jaccardSimilarity(oldName, pureChapterName(chapters[index].title))
                if similarity > bestNameSimilarity {
                    bestNameSimilarity = similarity
                    bestIndex = index
                }
            }
        }

        if bestNameSimilarity < 0.96, oldChapterNumber > 0 {
            for index in lowerBound...upperBound {
                let number = chapterNumber(in: chapters[index].title)
                if number == oldChapterNumber {
                    bestChapterNumber = number
                    bestIndex = index
                    break
                } else if abs(number - oldChapterNumber) < abs(bestChapterNumber - oldChapterNumber) {
                    bestChapterNumber = number
                    bestIndex = index
                }
            }
        }

        if bestNameSimilarity > 0.96 || abs(bestChapterNumber - oldChapterNumber) < 1 {
            return bestIndex
        }

        return min(max(0, chapters.count - 1), oldIndex)
    }

    private func resolvedPosition(
        _ rawPosition: Int,
        renderedChapter: ReaderRenderResult?
    ) -> (value: Int, clamped: Bool) {
        guard let renderedChapter, let lastPage = renderedChapter.pages.last else {
            return (max(rawPosition, 0), rawPosition < 0)
        }
        let maxPosition = max(lastPage.endCharacterOffset, 0)
        let value = min(max(rawPosition, 0), maxPosition)
        return (value, value != rawPosition)
    }

    private func page(
        forPosition position: Int,
        fallbackPageIndex: Int,
        renderedChapter: ReaderRenderResult?
    ) -> Int {
        guard let pages = renderedChapter?.pages, !pages.isEmpty else {
            return max(fallbackPageIndex, 0)
        }
        if let page = pages.last(where: { $0.startCharacterOffset <= position }) {
            return page.index
        }
        return 0
    }

    private func sortKey(_ progress: ReaderProgressEnvelope) -> ReaderProgressSortKey {
        ReaderProgressSortKey(rawValue: progress.readAt)
    }

    private func normalize(_ value: String?) -> String {
        value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased() ?? ""
    }

    private func chapterNumber(in title: String?) -> Int {
        guard let title else {
            return -1
        }
        let normalized = fullWidthToHalfWidth(title)
            .replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
        let numberPattern = "[0-9零〇一二两三四五六七八九十百千万壹贰叁肆伍陆柒捌玖拾佰仟]+"
        let patterns = [
            ".*?第(\(numberPattern))[章节篇回集话]",
            "^(?:\(numberPattern)[,:、])*(\(numberPattern))(?:[,:、]|\\.[^0-9])"
        ]
        for pattern in patterns {
            if let captured = capturedGroup(in: normalized, pattern: pattern) {
                return integer(fromChapterNumber: captured)
            }
        }
        return -1
    }

    private func pureChapterName(_ title: String?) -> String {
        guard let title else {
            return ""
        }
        let numberPattern = "[0-9零〇一二两三四五六七八九十百千万壹贰叁肆伍陆柒捌玖拾佰仟]+"
        let stripped = fullWidthToHalfWidth(title)
            .replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
            .replacingOccurrences(
                of: "^.*?第\(numberPattern)[章节篇回集话](?!$)",
                with: "",
                options: .regularExpression
            )
            .replacingOccurrences(
                of: "^(?:\(numberPattern)[,:、])*\(numberPattern)(?:[,:、](?!$)|\\.(?=[^0-9]))",
                with: "",
                options: .regularExpression
            )
            .replacingOccurrences(
                of: #"(?!^)(?:[〖【《〔\[{(][^〖【《〔\[{()〕》】〗\]}]+)?[)〕》】〗\]}]$|^[〖【《〔\[{(](?:[^〖【《〔\[{()〕》】〗\]}]+[〕》】〗\]})])?(?!$)"#,
                with: "",
                options: .regularExpression
            )
        return String(stripped.unicodeScalars.filter(isChapterNameScalar))
    }

    private func capturedGroup(in value: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return nil
        }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        guard let match = regex.firstMatch(in: value, range: range),
              match.numberOfRanges > 1,
              let groupRange = Range(match.range(at: 1), in: value) else {
            return nil
        }
        return String(value[groupRange])
    }

    private func integer(fromChapterNumber value: String) -> Int {
        let normalized = fullWidthToHalfWidth(value)
        if let number = Int(normalized) {
            return number
        }
        let digitValues: [Character: Int] = [
            "零": 0, "〇": 0,
            "一": 1, "壹": 1,
            "二": 2, "两": 2, "贰": 2,
            "三": 3, "叁": 3,
            "四": 4, "肆": 4,
            "五": 5, "伍": 5,
            "六": 6, "陆": 6,
            "七": 7, "柒": 7,
            "八": 8, "捌": 8,
            "九": 9, "玖": 9
        ]
        let unitValues: [Character: Int] = [
            "十": 10, "拾": 10,
            "百": 100, "佰": 100,
            "千": 1_000, "仟": 1_000,
            "万": 10_000
        ]
        var total = 0
        var section = 0
        var number = 0
        var parsed = false

        for character in normalized {
            if let digit = digitValues[character] {
                number = digit
                parsed = true
            } else if let unit = unitValues[character] {
                parsed = true
                if unit == 10_000 {
                    section = (section + number) * unit
                    total += section
                    section = 0
                } else {
                    section += max(number, 1) * unit
                }
                number = 0
            }
        }

        guard parsed else {
            return -1
        }
        return total + section + number
    }

    private func fullWidthToHalfWidth(_ value: String) -> String {
        value.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? value
    }

    private func isChapterNameScalar(_ scalar: UnicodeScalar) -> Bool {
        if CharacterSet.alphanumerics.contains(scalar) || scalar.value == 0x5F {
            return true
        }
        if scalar.value == 0x3007 {
            return true
        }
        return (0x4E00...0x9FEF).contains(scalar.value)
            || (0x3400...0x4DBF).contains(scalar.value)
            || (0x20000...0x2A6DF).contains(scalar.value)
            || (0x2A700...0x2EBEF).contains(scalar.value)
    }

    private func jaccardSimilarity(_ left: String, _ right: String) -> Double {
        let leftSet = Set(left)
        let rightSet = Set(right)
        guard !leftSet.isEmpty || !rightSet.isEmpty else {
            return 1
        }
        guard !leftSet.isEmpty, !rightSet.isEmpty else {
            return 0
        }
        return Double(leftSet.intersection(rightSet).count) / Double(leftSet.union(rightSet).count)
    }
}

public struct ReaderProgressSyncResolver: Sendable {
    public init() {}

    public func restorePlan(
        from records: [ReaderProgressEnvelope],
        book: ShelfBook,
        chapters: [SourceChapter],
        renderedChapter: ReaderRenderResult? = nil
    ) -> ReaderResumePlan? {
        let resolver = ReaderProgressResumeResolver()
        guard let latest = resolver.latestProgress(from: matchingRecords(in: records, book: book)) else {
            return nil
        }
        return resolver.plan(progress: latest, chapters: chapters, renderedChapter: renderedChapter)
    }

    public func coverProgress(
        _ progress: ReaderProgressEnvelope,
        book: ShelfBook
    ) -> ReaderProgressEnvelope {
        guard let bookURL = book.bookURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !bookURL.isEmpty else {
            return progress
        }
        return progress.copyingBookIdentity(
            title: book.title,
            author: book.author,
            bookURL: bookURL
        )
    }

    private func matchingRecords(
        in records: [ReaderProgressEnvelope],
        book: ShelfBook
    ) -> [ReaderProgressEnvelope] {
        if let bookURL = book.bookURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !bookURL.isEmpty {
            let exact = records.filter { record in
                record.id.trimmingCharacters(in: .whitespacesAndNewlines) == bookURL
            }
            if !exact.isEmpty {
                return exact
            }
        }
        return records.filter { record in
            let titleMatches = normalize(record.bookTitle) == normalize(book.title)
            let authorMatches = book.author.map { normalize(record.bookAuthor) == normalize($0) } ?? true
            return titleMatches && authorMatches
        }
    }

    private func normalize(_ value: String?) -> String {
        value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased() ?? ""
    }
}

public struct ReaderProgressSyncSettings: Codable, Equatable, Sendable {
    public var syncBookProgress: Bool
    public var syncBookProgressPlus: Bool

    public init(syncBookProgress: Bool, syncBookProgressPlus: Bool) {
        self.syncBookProgress = syncBookProgress
        self.syncBookProgressPlus = syncBookProgressPlus
    }

    public static let androidDefault = ReaderProgressSyncSettings(
        syncBookProgress: true,
        syncBookProgressPlus: false
    )
}

public enum ReaderAutoProgressSyncAction: String, Codable, Equatable, Sendable {
    case none
    case uploadLocal
    case syncRemote
}

public struct ReaderAutoProgressSyncPolicy: Sendable {
    public init() {}

    public func action(
        phase: BookshelfReaderLifecyclePhase,
        isInBookshelf: Bool,
        settings: ReaderProgressSyncSettings
    ) -> ReaderAutoProgressSyncAction {
        guard phase != .active,
              isInBookshelf,
              settings.syncBookProgress else {
            return .none
        }
        return settings.syncBookProgressPlus ? .syncRemote : .uploadLocal
    }
}

private struct ReaderProgressSortKey: Comparable, Equatable, Sendable {
    var numeric: Double?
    var text: String

    init(rawValue: String?) {
        let trimmed = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.numeric = Double(trimmed)
        self.text = trimmed
    }

    static func < (lhs: ReaderProgressSortKey, rhs: ReaderProgressSortKey) -> Bool {
        switch (lhs.numeric, rhs.numeric) {
        case (.some(let lhs), .some(let rhs)):
            return lhs < rhs
        case (.some, .none):
            return false
        case (.none, .some):
            return true
        case (.none, .none):
            return lhs.text < rhs.text
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

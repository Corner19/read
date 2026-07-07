import Foundation
import ReadCompatibility
import ReadSourceEngine

public struct BookshelfJSONImportEntry: Codable, Equatable, Sendable {
    public var name: String
    public var author: String?
    public var intro: String?

    public init(name: String, author: String? = nil, intro: String? = nil) {
        self.name = name
        self.author = author
        self.intro = intro
    }
}

public enum BookshelfJSONImportError: Error, LocalizedError, Equatable, Sendable {
    case invalidFormat
    case httpStatus(Int)
    case decodingResponse(String)

    public var errorDescription: String? {
        switch self {
        case .invalidFormat:
            return "书架导入格式不正确。"
        case .httpStatus(let statusCode):
            return "下载书架 JSON 失败：HTTP \(statusCode)。"
        case .decodingResponse(let charset):
            return "无法按 \(charset) 解码书架 JSON。"
        }
    }
}

public struct BookshelfJSONExporter: Sendable {
    public init() {}

    public func exportBookshelfData(_ books: [ShelfBook]) throws -> Data {
        try RoundTrip.encodeArray(books.map(exportEntry))
    }

    public func exportBookshelfJSON(_ books: [ShelfBook]) throws -> String {
        String(decoding: try exportBookshelfData(books), as: UTF8.self)
    }

    private func exportEntry(_ book: ShelfBook) -> JSONValue {
        .object([
            "name": .string(book.title),
            "author": stringOrNull(book.author),
            "intro": stringOrNull(displayIntro(for: book))
        ])
    }

    private func displayIntro(for book: ShelfBook) -> String? {
        if let customIntro = book.customIntro, !customIntro.isEmpty {
            return customIntro
        }
        return book.intro
    }

    private func stringOrNull(_ value: String?) -> JSONValue {
        guard let value else {
            return .null
        }
        return .string(value)
    }
}

public struct BookshelfJSONImporter<Transport: SourceTransport>: Sendable {
    public var repository: CompatibilityRepository
    public var pipeline: SourcePipeline<Transport>

    public init(repository: CompatibilityRepository, transport: Transport) {
        self.repository = repository
        self.pipeline = SourcePipeline(transport: transport)
    }

    public init(repository: CompatibilityRepository, pipeline: SourcePipeline<Transport>) {
        self.repository = repository
        self.pipeline = pipeline
    }

    @discardableResult
    public mutating func importBookshelf(_ text: String, groupID: String? = nil) throws -> [ShelfBook] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if Self.isHTTPURL(trimmed) {
            return try importBookshelfJSON(downloadBookshelfJSON(from: trimmed), groupID: groupID)
        }
        guard Self.isJSONArrayText(trimmed) else {
            throw BookshelfJSONImportError.invalidFormat
        }
        return try importBookshelfJSON(trimmed, groupID: groupID)
    }

    @discardableResult
    public mutating func importBookshelfJSON(_ json: String, groupID: String? = nil) throws -> [ShelfBook] {
        let data = Data(json.utf8)
        if let rawArray = try? RoundTrip.decodeArray(data),
           Self.looksLikeLegacyAndroidBookshelf(rawArray)
        {
            return try importLegacyAndroidBookshelf(rawArray, groupID: groupID)
        }

        let entries: [BookshelfJSONImportEntry]
        do {
            entries = try JSONDecoder().decode([BookshelfJSONImportEntry].self, from: data)
        } catch {
            throw BookshelfJSONImportError.invalidFormat
        }
        let sources = try repository.bookSources()
            .filter(\.isEnabled)
            .sorted(by: sourceOrder)
        var imported = [ShelfBook]()
        for entry in entries {
            let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let author = entry.author?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty, try !hasShelfBook(title: name, author: author) else {
                continue
            }
            guard let book = preciseBook(name: name, author: author, sources: sources, groupID: groupID) else {
                continue
            }
            try repository.addShelfBook(book)
            imported.append(book)
        }
        return imported
    }

    private mutating func importLegacyAndroidBookshelf(
        _ rawArray: [JSONValue],
        groupID: String?
    ) throws -> [ShelfBook] {
        var imported = [ShelfBook]()
        for item in rawArray {
            guard let raw = item.objectValue else {
                throw BookshelfJSONImportError.invalidFormat
            }
            guard let legacy = Self.legacyAndroidShelfBook(from: raw, groupID: groupID) else {
                continue
            }
            if let bookURL = legacy.book.bookURL,
               try repository.shelfBook(bookURL: bookURL) != nil
            {
                continue
            }
            try repository.addShelfBookByBookURL(legacy.book, inheritReaderProgress: false)
            if let progress = legacy.progress {
                _ = try repository.saveReaderProgress(progress)
            }
            imported.append(legacy.book)
        }
        return imported
    }

    private func hasShelfBook(title: String, author: String) throws -> Bool {
        try repository.shelfBooks().contains { book in
            book.title == title && (book.author ?? "") == author
        }
    }

    private mutating func preciseBook(
        name: String,
        author: String,
        sources: [BookSourceEnvelope],
        groupID: String?
    ) -> ShelfBook? {
        for (sourceIndex, source) in sources.enumerated() {
            guard let result = preciseSearchResult(source: source, name: name, author: author),
                  let bookURL = result.bookURL?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !bookURL.isEmpty else {
                continue
            }
            let sourceID = source.sourceURL ?? source.name ?? "source-\(sourceIndex)"
            return ShelfBook(
                id: "bookshelf-json:\(Self.stableHex("\(sourceID)\u{1F}\(bookURL)"))",
                title: result.name,
                author: result.author?.trimmingCharacters(in: .whitespacesAndNewlines),
                sourceID: sourceID,
                sourceName: source.name,
                bookURL: bookURL,
                groupID: groupID,
                kind: result.kind?.trimmingCharacters(in: .whitespacesAndNewlines),
                coverURL: result.coverURL?.trimmingCharacters(in: .whitespacesAndNewlines),
                intro: result.intro?.trimmingCharacters(in: .whitespacesAndNewlines),
                wordCount: result.wordCount?.trimmingCharacters(in: .whitespacesAndNewlines),
                latestChapterTitle: result.latestChapterTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        return nil
    }

    private mutating func preciseSearchResult(
        source: BookSourceEnvelope,
        name: String,
        author: String
    ) -> SourceSearchResult? {
        guard let results = try? pipeline.search(source: source, keyword: name, page: 1) else {
            return nil
        }
        return results.first { result in
            result.name == name && (result.author ?? "") == author
        }
    }

    private mutating func downloadBookshelfJSON(from url: String) throws -> String {
        let response = try pipeline.transport.send(SourceRequest(method: "GET", url: url))
        guard (200..<300).contains(response.statusCode) else {
            throw BookshelfJSONImportError.httpStatus(response.statusCode)
        }
        guard let text = SourceCharset.string(from: response.body, charset: response.charset) else {
            throw BookshelfJSONImportError.decodingResponse(response.charset)
        }
        return text
    }

    private func sourceOrder(_ left: BookSourceEnvelope, _ right: BookSourceEnvelope) -> Bool {
        let leftOrder = left.customOrder ?? Int.max
        let rightOrder = right.customOrder ?? Int.max
        if leftOrder != rightOrder {
            return leftOrder < rightOrder
        }
        return (left.name ?? left.sourceURL ?? "") < (right.name ?? right.sourceURL ?? "")
    }

    private static func stableHex(_ value: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return String(format: "%016llx", hash)
    }

    private static func isHTTPURL(_ value: String) -> Bool {
        value.range(of: "http://", options: [.caseInsensitive, .anchored]) != nil
            || value.range(of: "https://", options: [.caseInsensitive, .anchored]) != nil
    }

    private static func isJSONArrayText(_ value: String) -> Bool {
        value.hasPrefix("[") && value.hasSuffix("]")
    }

    private static func looksLikeLegacyAndroidBookshelf(_ values: [JSONValue]) -> Bool {
        values.contains { value in
            guard let object = value.objectValue else {
                return false
            }
            return object["noteUrl"] != nil || object["bookInfoBean"] != nil
        }
    }

    private static func legacyAndroidShelfBook(
        from raw: [String: JSONValue],
        groupID: String?
    ) -> (book: ShelfBook, progress: ReaderProgressEnvelope?)? {
        guard let bookURL = firstText(raw, keys: ["noteUrl"]) else {
            return nil
        }
        let info = raw["bookInfoBean"]?.objectValue ?? [:]
        let title = firstText(info, keys: ["name", "title", "bookName"])
            ?? firstText(raw, keys: ["name", "title", "bookName"])
            ?? bookURL
        let author = firstText(info, keys: ["author", "bookAuthor"])
            ?? firstText(raw, keys: ["author", "bookAuthor"])
        let readConfig = legacyReadConfig(from: raw)
        let progress = legacyReaderProgress(
            from: raw,
            bookURL: bookURL,
            title: title,
            author: author
        )
        let book = ShelfBook(
            id: bookURL,
            title: title,
            author: author,
            sourceID: firstText(raw, keys: ["tag", "origin", "sourceID", "sourceUrl"]),
            sourceName: firstText(info, keys: ["origin", "originName", "sourceName"])
                ?? firstText(raw, keys: ["originName", "sourceName"]),
            bookURL: bookURL,
            groupID: groupID ?? firstText(raw, keys: ["group", "groupId", "groupID"]),
            kind: firstText(info, keys: ["kind", "category", "bookSourceType"])
                ?? firstText(raw, keys: ["kind", "category", "type"]),
            coverURL: firstText(info, keys: ["coverUrl", "coverURL", "cover"]),
            intro: firstText(info, keys: ["introduce", "intro", "description", "desc"])
                ?? firstText(raw, keys: ["intro", "description", "desc"]),
            wordCount: firstText(info, keys: ["wordCount", "wordCountText", "words"]),
            customCoverURL: firstText(raw, keys: ["customCoverPath", "customCoverUrl", "customCoverURL"]),
            canUpdate: firstBool(raw, keys: ["allowUpdate", "canUpdate"]),
            readConfig: readConfig,
            variable: raw["variable"],
            rawAndroidJSON: .object(raw),
            customOrder: firstInt(raw, keys: ["serialNumber", "order", "customOrder"]) ?? 0,
            latestChapterTitle: firstText(raw, keys: ["lastChapterName", "latestChapterTitle", "latestChapter"]),
            updatedAt: firstText(info, keys: ["finalRefreshData", "lastCheckTime", "updatedAt"])
                ?? firstText(raw, keys: ["lastCheckTime", "updatedAt"]),
            lastReadAt: firstText(raw, keys: ["finalDate", "durChapterTime", "lastReadAt"])
        )
        return (book, progress)
    }

    private static func legacyReadConfig(from raw: [String: JSONValue]) -> JSONValue? {
        if let readConfig = raw["readConfig"] {
            return readConfig
        }
        guard let useReplaceRule = firstBool(raw, keys: ["useReplaceRule"]) else {
            return nil
        }
        return .object(["useReplaceRule": .bool(useReplaceRule)])
    }

    private static func legacyReaderProgress(
        from raw: [String: JSONValue],
        bookURL: String,
        title: String,
        author: String?
    ) -> ReaderProgressEnvelope? {
        var progress: [String: JSONValue] = [
            "id": .string(bookURL),
            "bookUrl": .string(bookURL),
            "name": .string(title),
            "bookName": .string(title)
        ]
        if let author {
            progress["author"] = .string(author)
            progress["bookAuthor"] = .string(author)
        }

        var hasPosition = false
        if let value = firstValue(raw, keys: ["durChapter", "durChapterIndex", "chapterIndex"]) {
            progress["durChapterIndex"] = value
            hasPosition = true
        }
        if let value = firstValue(raw, keys: ["durChapterPage", "durChapterPos", "chapterPos", "chapterPosition"]) {
            progress["durChapterPos"] = value
            hasPosition = true
        }
        if let value = firstValue(raw, keys: ["durChapterName", "durChapterTitle", "chapterTitle", "chapterName"]) {
            progress["durChapterTitle"] = value
            hasPosition = true
        }
        if let value = firstValue(raw, keys: ["finalDate", "durChapterTime", "updatedAt", "readAt"]) {
            progress["durChapterTime"] = value
            hasPosition = true
        }
        if let value = firstValue(raw, keys: ["chapterListSize", "totalChapterNum", "totalChapterCount", "chapterCount"]) {
            progress["totalChapterNum"] = value
            hasPosition = true
        }
        return hasPosition ? ReaderProgressEnvelope(raw: progress) : nil
    }

    private static func firstValue(_ raw: [String: JSONValue], keys: [String]) -> JSONValue? {
        keys.lazy.compactMap { raw[$0] }.first
    }

    private static func firstText(_ raw: [String: JSONValue], keys: [String]) -> String? {
        keys.lazy.compactMap { key in
            let trimmed = raw[key]?.textValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        }.first
    }

    private static func firstInt(_ raw: [String: JSONValue], keys: [String]) -> Int? {
        keys.lazy.compactMap { key in
            if let number = raw[key]?.numberValue {
                return Int(number)
            }
            if let text = raw[key]?.textValue?.trimmingCharacters(in: .whitespacesAndNewlines) {
                return Int(text)
            }
            return nil
        }.first
    }

    private static func firstBool(_ raw: [String: JSONValue], keys: [String]) -> Bool? {
        keys.lazy.compactMap { key in
            guard let value = raw[key] else {
                return nil
            }
            if let bool = value.boolValue {
                return bool
            }
            if let number = value.numberValue {
                return number != 0
            }
            switch value.textValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "1", "yes", "y":
                return true
            case "false", "0", "no", "n":
                return false
            default:
                return nil
            }
        }.first
    }
}

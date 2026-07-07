import Foundation

public struct BookshelfLinkTarget: Equatable, Sendable {
    public var url: URL
    public var origin: String?

    public init(url: URL, origin: String? = nil) {
        self.url = url
        self.origin = origin
    }
}

public enum BookshelfLinkImportError: LocalizedError, Equatable, Sendable {
    case invalidURL(String)
    case unsupportedScheme(String?)
    case missingBookURL
    case missingMatchingSource(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let value):
            return "Shared book URL is invalid: \(value)"
        case .unsupportedScheme(let scheme):
            return "Shared book URL scheme is unsupported: \(scheme ?? "none")"
        case .missingBookURL:
            return "Shared book URL is missing."
        case .missingMatchingSource(let value):
            return "未找到匹配书源：\(value)"
        }
    }
}

public struct BookshelfLinkResolver: Sendable {
    public init() {}

    public func book(fromSharedText text: String, groupID: String? = nil) throws -> ShelfBook {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else {
            throw BookshelfLinkImportError.invalidURL(trimmed)
        }
        if isAddBookURL(url) {
            return try book(from: url, groupID: groupID)
        }
        return try bookFromPlainURL(rawValue: trimmed, groupID: groupID)
    }

    public func book(from url: URL, groupID: String? = nil) throws -> ShelfBook {
        if isAddBookURL(url) {
            return try bookFromAddBookURL(url, groupID: groupID)
        }
        return try bookFromPlainURL(url, groupID: groupID)
    }

    public func target(fromSharedText text: String) throws -> BookshelfLinkTarget {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else {
            throw BookshelfLinkImportError.invalidURL(trimmed)
        }
        return try target(from: url, rawValue: trimmed)
    }

    public func target(from url: URL) throws -> BookshelfLinkTarget {
        try target(from: url, rawValue: url.absoluteString.removingPercentEncoding ?? url.absoluteString)
    }

    public func isAddBookURL(_ url: URL) -> Bool {
        guard ["read", "readios", "legado-ios"].contains((url.scheme ?? "").lowercased()) else {
            return false
        }
        let host = url.host?.lowercased()
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        return host == "addbook" || host == "bookshelf" || path == "addbook" || path == "bookshelf"
    }

    private func bookFromAddBookURL(_ url: URL, groupID: String?) throws -> ShelfBook {
        let items = queryItems(url)
        guard let rawBookURL = first(items, keys: ["bookurl", "bookURL".lowercased(), "url", "link"]) else {
            throw BookshelfLinkImportError.missingBookURL
        }
        let bookURLParts = try parseBookURL(rawBookURL)
        return try makeBook(
            bookURL: bookURLParts.url,
            title: first(items, keys: ["title", "bookname", "name"]),
            author: first(items, keys: ["author", "writer"]),
            sourceID: first(items, keys: ["sourceid", "sourceurl", "booksourceurl", "origin"]) ?? bookURLParts.origin,
            sourceName: first(items, keys: ["sourcename", "booksourcename", "source"]) ?? bookURLParts.origin,
            groupID: groupID ?? first(items, keys: ["groupid", "group"]),
            kind: first(items, keys: ["kind", "category", "type"]),
            coverURL: first(items, keys: ["coverurl", "cover", "coverimage"]),
            intro: first(items, keys: ["intro", "description", "desc"]),
            wordCount: first(items, keys: ["wordcount", "wordcounttext", "words"]),
            latestChapterTitle: first(items, keys: ["latestchaptertitle", "latestchapter", "lastchapter"]),
            updatedAt: first(items, keys: ["updatedat", "updatetime", "lastupdatetime"])
        )
    }

    private func bookFromPlainURL(_ url: URL, groupID: String?) throws -> ShelfBook {
        try bookFromPlainURL(rawValue: url.absoluteString.removingPercentEncoding ?? url.absoluteString, groupID: groupID)
    }

    private func bookFromPlainURL(rawValue: String, groupID: String?) throws -> ShelfBook {
        let bookURLParts = try parseBookURL(rawValue)
        return try makeBook(
            bookURL: bookURLParts.url,
            title: nil,
            author: nil,
            sourceID: bookURLParts.origin,
            sourceName: bookURLParts.origin ?? bookURLParts.url.host,
            groupID: groupID,
            kind: nil,
            coverURL: nil,
            intro: nil,
            wordCount: nil,
            latestChapterTitle: nil,
            updatedAt: nil
        )
    }

    private func target(from url: URL, rawValue: String) throws -> BookshelfLinkTarget {
        if isAddBookURL(url) {
            let items = queryItems(url)
            guard let rawBookURL = first(items, keys: ["bookurl", "bookURL".lowercased(), "url", "link"]) else {
                throw BookshelfLinkImportError.missingBookURL
            }
            let bookURLParts = try parseBookURL(rawBookURL)
            return BookshelfLinkTarget(
                url: bookURLParts.url,
                origin: first(items, keys: ["sourceid", "sourceurl", "booksourceurl", "origin"]) ?? bookURLParts.origin
            )
        }
        return try parseBookURL(rawValue)
    }

    private func parseBookURL(_ rawValue: String) throws -> BookshelfLinkTarget {
        let (urlPart, optionPart) = splitAndroidURLOption(rawValue)
        let trimmedURL = urlPart.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmedURL) else {
            throw BookshelfLinkImportError.invalidURL(trimmedURL)
        }
        return BookshelfLinkTarget(url: url, origin: optionPart.flatMap(androidURLSourceOrigin))
    }

    private func splitAndroidURLOption(_ rawValue: String) -> (url: String, option: String?) {
        var index = rawValue.startIndex
        while index < rawValue.endIndex {
            defer {
                index = rawValue.index(after: index)
            }
            guard rawValue[index] == "," else {
                continue
            }
            var next = rawValue.index(after: index)
            while next < rawValue.endIndex, rawValue[next].isWhitespace {
                next = rawValue.index(after: next)
            }
            if next < rawValue.endIndex, rawValue[next] == "{" {
                return (String(rawValue[..<index]), String(rawValue[next...]))
            }
        }
        return (rawValue, nil)
    }

    private func androidURLSourceOrigin(_ option: String) -> String? {
        guard
            let data = option.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return nil
        }
        for key in ["origin", "bookSourceUrl", "sourceUrl", "sourceID"] {
            if let value = object[key] as? String, let trimmed = Optional(value).trimmedNilIfEmpty {
                return trimmed
            }
        }
        return nil
    }

    private func makeBook(
        bookURL: URL,
        title: String?,
        author: String?,
        sourceID: String?,
        sourceName: String?,
        groupID: String?,
        kind: String?,
        coverURL: String?,
        intro: String?,
        wordCount: String?,
        latestChapterTitle: String?,
        updatedAt: String?
    ) throws -> ShelfBook {
        let scheme = bookURL.scheme?.lowercased()
        guard scheme == "http" || scheme == "https" else {
            throw BookshelfLinkImportError.unsupportedScheme(bookURL.scheme)
        }
        let normalized = bookURL.absoluteString
        return ShelfBook(
            id: "shared-link:\(Self.stableHex(normalized))",
            title: title.trimmedNilIfEmpty ?? fallbackTitle(for: bookURL),
            author: author.trimmedNilIfEmpty,
            sourceID: sourceID.trimmedNilIfEmpty ?? bookURL.host,
            sourceName: sourceName.trimmedNilIfEmpty ?? bookURL.host,
            bookURL: normalized,
            groupID: groupID.trimmedNilIfEmpty,
            kind: kind.trimmedNilIfEmpty,
            coverURL: coverURL.trimmedNilIfEmpty,
            intro: intro.trimmedNilIfEmpty,
            wordCount: wordCount.trimmedNilIfEmpty,
            latestChapterTitle: latestChapterTitle.trimmedNilIfEmpty,
            updatedAt: updatedAt.trimmedNilIfEmpty
        )
    }

    private func fallbackTitle(for url: URL) -> String {
        let lastPath = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
        if !lastPath.isEmpty, lastPath != "/" {
            return lastPath
        }
        return url.host ?? url.absoluteString
    }

    private func queryItems(_ url: URL) -> [String: String] {
        Dictionary(
            uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
                .compactMap { item in
                    item.value.map { (item.name.lowercased(), $0) }
                }
        )
    }

    private func first(_ items: [String: String], keys: [String]) -> String? {
        for key in keys {
            if let value = items[key.lowercased()].trimmedNilIfEmpty {
                return value
            }
        }
        return nil
    }

    private static func stableHex(_ value: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return String(format: "%016llx", hash)
    }
}

private extension String? {
    var trimmedNilIfEmpty: String? {
        guard let value = self?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }
}

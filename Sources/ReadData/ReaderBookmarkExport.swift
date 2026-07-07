import Foundation
import ReadCompatibility

public enum ReaderBookmarkExportFormat: String, Codable, Equatable, Sendable {
    case json
    case markdown
}

public struct ReaderBookmarkExporter: Sendable {
    public init() {}

    public func export(
        bookmarks: [ReaderBookmarkEnvelope],
        bookTitle: String,
        author: String?,
        format: ReaderBookmarkExportFormat
    ) throws -> Data {
        switch format {
        case .json:
            return try RoundTrip.encodeArray(bookmarks.map { .object($0.raw) })
        case .markdown:
            return Data(markdown(bookmarks: bookmarks, bookTitle: bookTitle, author: author).utf8)
        }
    }

    public func markdown(
        bookmarks: [ReaderBookmarkEnvelope],
        bookTitle: String,
        author: String?
    ) -> String {
        var output = "## \(bookHeader(title: bookTitle, author: author))\n\n"
        for bookmark in bookmarks {
            output += "#### \(bookmark.chapterName ?? "")\n\n"
            output += "###### 原文\n \(bookmark.bookText ?? "")\n\n"
            output += "###### 摘要\n \(bookmark.content ?? "")\n\n"
        }
        return output
    }

    private func bookHeader(title: String, author: String?) -> String {
        [title, author]
            .compactMap { value in
                let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed?.isEmpty == false ? trimmed : nil
            }
            .joined(separator: " ")
    }
}

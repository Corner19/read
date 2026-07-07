import Foundation
import ReadSourceEngine

public struct ReaderTOCSearchFilter: Sendable {
    public init() {}

    public func chapters(_ chapters: [SourceChapter], query: String) -> [SourceChapter] {
        let query = normalizedQuery(query)
        guard !query.isEmpty else {
            return chapters
        }
        return chapters.filter { chapter in
            contains(
                query,
                in: [
                    chapter.title,
                    chapter.url,
                    chapter.tag,
                    chapter.wordCount,
                    String(chapter.order + 1)
                ]
            )
        }
    }

    public func bookmarks(_ bookmarks: [ReaderBookmarkEnvelope], query: String) -> [ReaderBookmarkEnvelope] {
        let query = normalizedQuery(query)
        guard !query.isEmpty else {
            return bookmarks
        }
        return bookmarks.filter { bookmark in
            contains(
                query,
                in: [
                    bookmark.bookTitle,
                    bookmark.bookAuthor,
                    bookmark.chapterName,
                    bookmark.bookText,
                    bookmark.content,
                    bookmark.createdAt,
                    String(bookmark.chapterIndex + 1),
                    String(bookmark.chapterPosition)
                ]
            )
        }
    }

    private func normalizedQuery(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func contains(_ query: String, in fields: [String?]) -> Bool {
        fields.contains { field in
            guard let field else {
                return false
            }
            return field.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }
}

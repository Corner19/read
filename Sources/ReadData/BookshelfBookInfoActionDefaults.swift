import Foundation
import ReadCompatibility

public struct BookshelfBookInfoActionDefaults: Sendable {
    public init() {}

    public func labels(for book: ShelfBook) -> [String] {
        var labels = [String]()
        if let wordCount = book.wordCount?.trimmingCharacters(in: .whitespacesAndNewlines),
           !wordCount.isEmpty {
            labels.append(wordCount)
        }
        if let kind = book.kind?.trimmingCharacters(in: .whitespacesAndNewlines),
           !kind.isEmpty {
            labels.append(contentsOf: kind
                .components(separatedBy: CharacterSet(charactersIn: ",\n"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty })
        }
        return labels
    }

    public func tocURL(for book: ShelfBook) -> String? {
        BookshelfAndroidRawJSON.tocURL(from: book.rawAndroidJSON)
    }

    public func shareText(for book: ShelfBook) -> String? {
        guard let bookURL = book.bookURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !bookURL.isEmpty else {
            return nil
        }
        let payload = BookshelfSourceCallbackPlanner.bookPayload(book)
        guard let data = try? RoundTrip.encodeValue(payload),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        return "\(bookURL)#\(json)"
    }
}

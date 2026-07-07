import Foundation

public struct ReaderDuplicateChapterTitleRemovalResult: Codable, Equatable, Sendable {
    public var text: String
    public var removed: Bool

    public init(text: String, removed: Bool) {
        self.text = text
        self.removed = removed
    }
}

public struct ReaderDuplicateChapterTitleRemover: Sendable {
    public init() {}

    public func removeDuplicateTitle(
        from text: String,
        chapterTitle: String?,
        bookTitle: String? = nil
    ) -> ReaderDuplicateChapterTitleRemovalResult {
        let title = chapterTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !title.isEmpty else {
            return ReaderDuplicateChapterTitleRemovalResult(text: text, removed: false)
        }

        let unified = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let titlePattern = flexibleEscapedPattern(for: title)
        let prefixPattern = leadingPrefixPattern(bookTitle: bookTitle)
        let pattern = #"(?s)^\#(prefixPattern)\#(titlePattern)(?:\s)*"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return ReaderDuplicateChapterTitleRemovalResult(text: unified, removed: false)
        }
        let range = NSRange(unified.startIndex..<unified.endIndex, in: unified)
        guard let match = regex.firstMatch(in: unified, range: range),
              match.range.location == 0,
              let matchRange = Range(match.range, in: unified) else {
            return ReaderDuplicateChapterTitleRemovalResult(text: unified, removed: false)
        }
        let removedText = unified[matchRange.upperBound...]
        return ReaderDuplicateChapterTitleRemovalResult(
            text: String(removedText),
            removed: true
        )
    }

    private func leadingPrefixPattern(bookTitle: String?) -> String {
        let book = bookTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !book.isEmpty else {
            return #"(?:\s|\p{P})*"#
        }
        return #"(?:(?:\s|\p{P})|\#(NSRegularExpression.escapedPattern(for: book)))*"#
    }

    private func flexibleEscapedPattern(for value: String) -> String {
        value
            .split(whereSeparator: { $0.isWhitespace })
            .map { NSRegularExpression.escapedPattern(for: String($0)) }
            .joined(separator: #"\s*"#)
    }
}

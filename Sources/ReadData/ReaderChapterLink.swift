import Foundation
import ReadSourceEngine

public struct ReaderChapterLink: Codable, Equatable, Sendable {
    public var title: String
    public var displayURL: String
    public var openURL: URL?

    public init(title: String, displayURL: String, openURL: URL?) {
        self.title = title
        self.displayURL = displayURL
        self.openURL = openURL
    }

    public init?(
        chapter: SourceChapter?,
        fallbackTitle: String?,
        bases: [String?] = []
    ) {
        let rawURL = chapter?.url?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let rawURL, !rawURL.isEmpty else {
            return nil
        }
        let title = chapter?.title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(
            title: title?.isEmpty == false ? title! : (fallbackTitle ?? "当前章节"),
            displayURL: rawURL,
            openURL: Self.webURL(from: rawURL, bases: bases)
        )
    }

    public static func webURL(from value: String, bases: [String?] = []) -> URL? {
        let cleaned = cleanedWebURLString(value)
        guard let resolved = SourceURLResolver.resolve(cleaned, bases: bases),
              let url = URL(string: resolved),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }

    public static func cleanedWebURLString(_ value: String) -> String {
        var cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
        for marker in [",{", "##"] {
            if let range = cleaned.range(of: marker) {
                cleaned = String(cleaned[..<range.lowerBound])
            }
        }
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

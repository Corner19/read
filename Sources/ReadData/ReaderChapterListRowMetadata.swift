import Foundation
import ReadSourceEngine

public struct ReaderChapterListRowMetadata: Codable, Equatable, Sendable {
    public var tag: String?
    public var wordCount: String?
    public var isLocked: Bool
    public var isVolume: Bool

    public init(tag: String? = nil, wordCount: String? = nil, isLocked: Bool = false, isVolume: Bool = false) {
        self.tag = tag
        self.wordCount = wordCount
        self.isLocked = isLocked
        self.isVolume = isVolume
    }
}

public struct ReaderChapterListRowMetadataResolver: Sendable {
    public init() {}

    public func metadata(for chapter: SourceChapter) -> ReaderChapterListRowMetadata {
        ReaderChapterListRowMetadata(
            tag: trimmed(chapter.tag),
            wordCount: chapter.isVolume ? nil : trimmed(chapter.wordCount),
            isLocked: chapter.isVIP && !chapter.isPay,
            isVolume: chapter.isVolume
        )
    }

    private func trimmed(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }
}

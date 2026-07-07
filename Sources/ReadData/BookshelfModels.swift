import Foundation
import ReadCompatibility

public struct BookshelfGroup: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var sortOrder: Int

    public init(id: String, name: String, sortOrder: Int = 0) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
    }
}

public struct ShelfBook: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var author: String?
    public var sourceID: String?
    public var sourceName: String?
    public var bookURL: String?
    public var groupID: String?
    public var kind: String?
    public var coverURL: String?
    public var intro: String?
    public var wordCount: String?
    public var customCoverURL: String?
    public var customIntro: String?
    public var customTag: String?
    public var canUpdate: Bool?
    public var readConfig: JSONValue?
    public var variable: JSONValue?
    public var rawAndroidJSON: JSONValue?
    public var isPinned: Bool
    public var customOrder: Int
    public var latestChapterTitle: String?
    public var updatedAt: String?
    public var lastReadAt: String?

    public init(
        id: String,
        title: String,
        author: String? = nil,
        sourceID: String? = nil,
        sourceName: String? = nil,
        bookURL: String? = nil,
        groupID: String? = nil,
        kind: String? = nil,
        coverURL: String? = nil,
        intro: String? = nil,
        wordCount: String? = nil,
        customCoverURL: String? = nil,
        customIntro: String? = nil,
        customTag: String? = nil,
        canUpdate: Bool? = nil,
        readConfig: JSONValue? = nil,
        variable: JSONValue? = nil,
        rawAndroidJSON: JSONValue? = nil,
        isPinned: Bool = false,
        customOrder: Int = 0,
        latestChapterTitle: String? = nil,
        updatedAt: String? = nil,
        lastReadAt: String? = nil
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.bookURL = bookURL
        self.groupID = groupID
        self.kind = kind
        self.coverURL = coverURL
        self.intro = intro
        self.wordCount = wordCount
        self.customCoverURL = customCoverURL
        self.customIntro = customIntro
        self.customTag = customTag
        self.canUpdate = canUpdate
        self.readConfig = readConfig
        self.variable = variable
        self.rawAndroidJSON = rawAndroidJSON
        self.isPinned = isPinned
        self.customOrder = customOrder
        self.latestChapterTitle = latestChapterTitle
        self.updatedAt = updatedAt
        self.lastReadAt = lastReadAt
    }
}

public enum BookshelfSortMode: String, Codable, Equatable, Sendable {
    case custom
    case title
    case updatedAt
    case lastReadAt
}

public struct BookshelfBatchUpdate: Codable, Equatable, Sendable {
    public var groupID: String?
    public var isPinned: Bool?

    public init(groupID: String? = nil, isPinned: Bool? = nil) {
        self.groupID = groupID
        self.isPinned = isPinned
    }
}

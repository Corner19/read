import Foundation
import CoreFoundation
import ReadCompatibility
import ReadSourceEngine
import ReadSpeech
import ReadPurify
import ReadData
import ReadShareImport
import ReadUI
import ReadAppShell
import ZIPFoundation

func bookshelfAdvancedGoldenSummary(input: JSONValue) throws -> JSONValue {
    guard let object = input.objectValue else {
        throw SmokeTestError.failed("Invalid bookshelf advanced golden fixture input")
    }

    return .object([
        "repository": try bookshelfRepositoryGoldenSummary(input: object),
        "androidBackup": try bookshelfAndroidBackupGoldenSummary(input: try requiredObject(
            object["androidBackup"],
            "Bookshelf advanced fixture missing androidBackup"
        )),
        "management": try bookshelfManagementGoldenSummary(input: object),
        "appShell": try bookshelfAppShellGoldenSummary(input: try requiredObject(
            object["appShell"],
            "Bookshelf advanced fixture missing appShell"
        ))
    ])
}

func bookshelfRepositoryGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    try seedBookshelf(repository: repository, input: input)

    let initialGroups = try bookshelfGroupRows(repository: repository)
    let initialCustomOrder = try shelfBookIDs(repository.shelfBooks(sortMode: .custom))
    let initialTitleOrder = try shelfBookIDs(repository.shelfBooks(sortMode: .title))
    let initialUpdatedOrder = try shelfBookIDs(repository.shelfBooks(sortMode: .updatedAt))
    let initialLastReadOrder = try shelfBookIDs(repository.shelfBooks(sortMode: .lastReadAt))

    let operations = try requiredObject(input["operations"], "Bookshelf advanced fixture missing operations")
    let move = try requiredObject(operations["move"], "Bookshelf advanced fixture missing move operation")
    let moveIDs = move["ids"]?.arrayValue?.compactMap(\.stringValue) ?? []
    let moveGroupID = move["groupID"]?.stringValue
    try repository.updateShelfBooks(ids: moveIDs, update: BookshelfBatchUpdate(groupID: moveGroupID))
    let archiveTitleOrder = try shelfBookIDs(repository.shelfBooks(groupID: moveGroupID, sortMode: .title))

    let pin = try requiredObject(operations["pin"], "Bookshelf advanced fixture missing pin operation")
    let pinIDs = pin["ids"]?.arrayValue?.compactMap(\.stringValue) ?? []
    try repository.updateShelfBooks(ids: pinIDs, update: BookshelfBatchUpdate(isPinned: pin["isPinned"]?.boolValue ?? true))
    let archivePinnedCustomOrder = try shelfBookIDs(repository.shelfBooks(groupID: moveGroupID, sortMode: .custom))

    let reorderIDs = operations["reorder"]?.arrayValue?.compactMap(\.stringValue) ?? []
    try repository.reorderShelfBooks(ids: reorderIDs)
    let reorderedCustomOrder = try shelfBookIDs(repository.shelfBooks(groupID: moveGroupID, sortMode: .custom))

    let deleteIDs = operations["delete"]?.arrayValue?.compactMap(\.stringValue) ?? []
    try repository.deleteShelfBooks(ids: deleteIDs)
    let remainingIDs = try shelfBookIDs(repository.shelfBooks(sortMode: .custom))

    return .object([
        "initialGroups": .array(initialGroups),
        "initialCustomOrder": .array(initialCustomOrder.map(JSONValue.string)),
        "initialTitleOrder": .array(initialTitleOrder.map(JSONValue.string)),
        "initialUpdatedOrder": .array(initialUpdatedOrder.map(JSONValue.string)),
        "initialLastReadOrder": .array(initialLastReadOrder.map(JSONValue.string)),
        "archiveTitleOrderAfterMove": .array(archiveTitleOrder.map(JSONValue.string)),
        "archivePinnedCustomOrder": .array(archivePinnedCustomOrder.map(JSONValue.string)),
        "reorderedCustomOrder": .array(reorderedCustomOrder.map(JSONValue.string)),
        "remainingAfterDelete": .array(remainingIDs.map(JSONValue.string))
    ])
}

func bookshelfAndroidBackupGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    let fileSet = AndroidBackupFileSet(files: [
        AndroidBackupFileName.bookGroup: try RoundTrip.encodeValue(input["bookGroup"] ?? .array([])),
        AndroidBackupFileName.bookshelf: try RoundTrip.encodeValue(input["bookshelf"] ?? .array([]))
    ])
    let snapshot = try fileSet.bookshelfSnapshot()

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let report = try repository.importBackupFileSet(fileSet, id: "bookshelf-advanced")
    let importedGroups = try repository.bookshelfGroups()
    let importedBooks = try repository.shelfBooks(sortMode: .custom)

    return .object([
        "snapshotGroupCount": .number(Double(snapshot?.groups.count ?? 0)),
        "snapshotBookCount": .number(Double(snapshot?.books.count ?? 0)),
        "reportGroupCount": .number(Double(report.importedBookshelfGroupCount)),
        "reportBookCount": .number(Double(report.importedShelfBookCount)),
        "importedGroups": .array(importedGroups.map { bookshelfGroupGoldenSummary($0) }),
        "importedBooks": .array(importedBooks.map(shelfBookGoldenSummary))
    ])
}

func bookshelfManagementGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    try MainActor.assumeIsolated { () throws -> JSONValue in
        let path = temporaryDatabasePath()
        defer { removeTemporaryDatabase(path: path) }

        let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
        try seedBookshelf(repository: repository, input: input)
        let viewModel = BookshelfManagementViewModel(repository: repository)
        try viewModel.load()

        let initialGroups = viewModel.groups.map(bookshelfGroupRowGoldenSummary)
        let initialBooks = viewModel.books.map(shelfBookRowGoldenSummary)

        let management = try requiredObject(input["management"], "Bookshelf advanced fixture missing management")
        viewModel.searchText = management["searchText"]?.stringValue ?? ""
        let filteredSearchIDs = viewModel.filteredBooks.map(\.id)
        viewModel.searchText = ""
        viewModel.selectGroup(management["selectedGroupID"]?.stringValue)
        let filteredGroupIDs = viewModel.filteredBooks.map(\.id)

        viewModel.changeSortMode(.title)
        viewModel.selectGroup(nil)
        let titleSortIDs = viewModel.books.map(\.id)

        var groupDraft = try viewModel.groupDraft(for: management["editGroupID"]?.stringValue)
        if let editedName = management["editGroupName"]?.stringValue {
            groupDraft.name = editedName
        }
        if let sortOrder = management["editGroupSortOrder"]?.numberValue {
            groupDraft.sortOrder = Int(sortOrder)
        }
        try viewModel.saveGroupDraft(groupDraft)
        let editedGroup = viewModel.groups.first { $0.id == groupDraft.id }

        var bookDraft = try viewModel.bookDraft(for: management["editBookID"]?.stringValue)
        if let title = management["editBookTitle"]?.stringValue {
            bookDraft.title = title
        }
        if let latestChapter = management["editBookLatestChapter"]?.stringValue {
            bookDraft.latestChapterTitle = latestChapter
        }
        if let pinned = management["editBookPinned"]?.boolValue {
            bookDraft.isPinned = pinned
        }
        try viewModel.saveBookDraft(bookDraft)
        let editedBook = try repository.shelfBooks().first { $0.id == bookDraft.id }

        let pinIDs = Set(management["pinIDs"]?.arrayValue?.compactMap(\.stringValue) ?? [])
        try viewModel.setPinned(ids: pinIDs, pinned: management["pinValue"]?.boolValue ?? true)
        let pinnedBookIDs = try repository.shelfBooks()
            .filter(\.isPinned)
            .map(\.id)
            .sorted()

        let moveIDs = Set(management["moveIDs"]?.arrayValue?.compactMap(\.stringValue) ?? [])
        let moveGroupID = management["moveGroupID"]?.stringValue
        try viewModel.moveBooks(ids: moveIDs, to: moveGroupID)
        let movedBookIDs = try shelfBookIDs(repository.shelfBooks(groupID: moveGroupID, sortMode: .title))

        if let deleteGroupID = management["deleteGroupID"]?.stringValue {
            try viewModel.deleteGroup(id: deleteGroupID)
        }
        let groupsAfterDelete = viewModel.groups.map(\.id)
        let ungroupedCount = try repository.shelfBooks().filter { $0.groupID == nil }.count

        let deleteBookIDs = Set(management["deleteBookIDs"]?.arrayValue?.compactMap(\.stringValue) ?? [])
        try viewModel.deleteBooks(ids: deleteBookIDs)
        let bookIDsAfterDelete = try shelfBookIDs(repository.shelfBooks(sortMode: .custom))

        viewModel.changeSortMode(.custom)
        try viewModel.reorderVisibleBooks()
        let reorderedVisibleIDs = viewModel.books.map(\.id)

        let sharedURL = try URLFromString(management["sharedAddBookURL"]?.stringValue, "Bookshelf shared add URL missing")
        let sharedBook = try viewModel.addBookFromSharedURL(sharedURL)
        let plainBook = try viewModel.addBookFromSharedText(
            try requiredString(management["plainSharedText"], "Bookshelf plain shared text missing")
        )

        return .object([
            "initialGroups": .array(initialGroups),
            "initialBooks": .array(initialBooks),
            "filteredSearchIDs": .array(filteredSearchIDs.map(JSONValue.string)),
            "filteredGroupIDs": .array(filteredGroupIDs.map(JSONValue.string)),
            "titleSortIDs": .array(titleSortIDs.map(JSONValue.string)),
            "editedGroup": editedGroup.map(bookshelfGroupRowGoldenSummary) ?? .null,
            "editedBook": editedBook.map(shelfBookGoldenSummary) ?? .null,
            "pinnedBookIDs": .array(pinnedBookIDs.map(JSONValue.string)),
            "movedBookIDs": .array(movedBookIDs.map(JSONValue.string)),
            "groupsAfterDelete": .array(groupsAfterDelete.map(JSONValue.string)),
            "ungroupedCount": .number(Double(ungroupedCount)),
            "bookIDsAfterDelete": .array(bookIDsAfterDelete.map(JSONValue.string)),
            "reorderedVisibleIDs": .array(reorderedVisibleIDs.map(JSONValue.string)),
            "sharedBook": shelfBookGoldenSummary(sharedBook),
            "plainSharedBook": shelfBookGoldenSummary(plainBook)
        ])
    }
}

func bookshelfAppShellGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    try MainActor.assumeIsolated { () throws -> JSONValue in
        let store = try ReadAppStore.inMemory()
        let viewModel = ReadAppRootViewModel(store: store)
        viewModel.load(seedDemoData: false)

        let sharedURL = try URLFromString(input["sharedAddBookURL"]?.stringValue, "Bookshelf app shell add URL missing")
        let blocked = viewModel.handleAddBookURL(sharedURL)
        let blockedShelfCount = try store.repository.shelfBooks().count

        let notice = ComplianceNotice(
            version: ComplianceNotice.currentVersion,
            acceptedAt: input["acceptedAt"]?.stringValue ?? "2026-07-04T00:00:00Z",
            acceptedLocale: input["acceptedLocale"]?.stringValue ?? "en_US"
        )
        viewModel.acceptComplianceNotice(notice, seedDemoData: false)
        let accepted = viewModel.handleAddBookURL(sharedURL)
        let acceptedShelfBooks = try store.repository.shelfBooks()

        return .object([
            "blocked": .object([
                "selectedSection": .string(blocked.selectedSection.rawValue),
                "hasBook": .bool(blocked.book != nil),
                "hasError": .bool(blocked.errorMessage != nil),
                "shelfBookCount": .number(Double(blockedShelfCount))
            ]),
            "accepted": .object([
                "selectedSection": .string(accepted.selectedSection.rawValue),
                "hasBook": .bool(accepted.book != nil),
                "book": accepted.book.map(shelfBookGoldenSummary) ?? .null,
                "shelfBookCount": .number(Double(acceptedShelfBooks.count)),
                "requiresComplianceAcceptance": .bool(viewModel.requiresComplianceAcceptance)
            ])
        ])
    }
}

func seedBookshelf(repository: CompatibilityRepository, input: [String: JSONValue]) throws {
    for group in try bookshelfGroups(from: input["groups"]) {
        try repository.saveBookshelfGroup(group)
    }
    try repository.saveShelfBooks(try shelfBooks(from: input["books"]))
}

func bookshelfGroups(from value: JSONValue?) throws -> [BookshelfGroup] {
    try JSONDecoder().decode([BookshelfGroup].self, from: RoundTrip.encodeValue(value ?? .array([])))
}

func shelfBooks(from value: JSONValue?) throws -> [ShelfBook] {
    try JSONDecoder().decode([ShelfBook].self, from: RoundTrip.encodeValue(value ?? .array([])))
}

func bookshelfGroupRows(repository: CompatibilityRepository) throws -> [JSONValue] {
    let groups = try repository.bookshelfGroups()
    let books = try repository.shelfBooks()
    let counts = Dictionary(grouping: books, by: { $0.groupID ?? "" }).mapValues(\.count)
    return groups.map { group in
        bookshelfGroupGoldenSummary(group, bookCount: counts[group.id, default: 0])
    }
}

func shelfBookIDs(_ books: [ShelfBook]) -> [String] {
    books.map(\.id)
}

func bookshelfGroupGoldenSummary(_ group: BookshelfGroup, bookCount: Int? = nil) -> JSONValue {
    var object: [String: JSONValue] = [
        "id": .string(group.id),
        "name": .string(group.name),
        "sortOrder": .number(Double(group.sortOrder))
    ]
    if let bookCount {
        object["bookCount"] = .number(Double(bookCount))
    }
    return .object(object)
}

func bookshelfGroupRowGoldenSummary(_ row: BookshelfGroupRowState) -> JSONValue {
    .object([
        "id": .string(row.id),
        "name": .string(row.name),
        "sortOrder": .number(Double(row.sortOrder)),
        "bookCount": .number(Double(row.bookCount))
    ])
}

func shelfBookGoldenSummary(_ book: ShelfBook) -> JSONValue {
    var object: [String: JSONValue] = [
        "id": .string(book.id),
        "title": .string(book.title),
        "author": book.author.map(JSONValue.string) ?? .null,
        "sourceID": book.sourceID.map(JSONValue.string) ?? .null,
        "sourceName": book.sourceName.map(JSONValue.string) ?? .null,
        "bookURL": book.bookURL.map(JSONValue.string) ?? .null,
        "groupID": book.groupID.map(JSONValue.string) ?? .null,
        "isPinned": .bool(book.isPinned),
        "customOrder": .number(Double(book.customOrder)),
        "latestChapterTitle": book.latestChapterTitle.map(JSONValue.string) ?? .null,
        "updatedAt": book.updatedAt.map(JSONValue.string) ?? .null,
        "lastReadAt": book.lastReadAt.map(JSONValue.string) ?? .null
    ]
    if let kind = book.kind {
        object["kind"] = .string(kind)
    }
    if let coverURL = book.coverURL {
        object["coverURL"] = .string(coverURL)
    }
    if let intro = book.intro {
        object["intro"] = .string(intro)
    }
    if let wordCount = book.wordCount {
        object["wordCount"] = .string(wordCount)
    }
    return .object(object)
}

func shelfBookRowGoldenSummary(_ row: ShelfBookRowState) -> JSONValue {
    var object: [String: JSONValue] = [
        "id": .string(row.id),
        "title": .string(row.title),
        "author": row.author.map(JSONValue.string) ?? .null,
        "sourceName": row.sourceName.map(JSONValue.string) ?? .null,
        "groupID": row.groupID.map(JSONValue.string) ?? .null,
        "isPinned": .bool(row.isPinned),
        "latestChapterTitle": row.latestChapterTitle.map(JSONValue.string) ?? .null,
        "updatedAt": row.updatedAt.map(JSONValue.string) ?? .null,
        "lastReadAt": row.lastReadAt.map(JSONValue.string) ?? .null
    ]
    if let kind = row.kind {
        object["kind"] = .string(kind)
    }
    if let coverURL = row.coverURL {
        object["coverURL"] = .string(coverURL)
    }
    if let intro = row.intro {
        object["intro"] = .string(intro)
    }
    if let wordCount = row.wordCount {
        object["wordCount"] = .string(wordCount)
    }
    return .object(object)
}

func URLFromString(_ value: String?, _ message: String) throws -> URL {
    guard let value, let url = URL(string: value) else {
        throw SmokeTestError.failed(message)
    }
    return url
}

func testBookshelfAdvancedGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("bookshelf-advanced.seed", subdirectory: "Fixtures/golden"))
    guard let input = fixture["input"], let expected = fixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid bookshelf advanced golden fixture")
    }

    let actual = try bookshelfAdvancedGoldenSummary(input: input)
    let report = CompatibilityGoldenSuite().diff(expected: expected, actual: actual, kind: .field)
    try expect(
        report.isEmpty,
        "Bookshelf advanced golden fixture should not report diff: \(report.entries)"
    )
}

func testBookshelfRepositoryOperations() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    try repository.saveBookshelfGroup(BookshelfGroup(id: "default", name: "Default", sortOrder: 0))
    try repository.saveBookshelfGroup(BookshelfGroup(id: "archive", name: "Archive", sortOrder: 1))
    try repository.saveShelfBooks([
        ShelfBook(
            id: "book-a",
            title: "Alpha",
            author: "Author A",
            sourceID: "source-a",
            sourceName: "Source A",
            bookURL: "https://bookshelf.example.invalid/a",
            groupID: "default",
            kind: "Novel",
            coverURL: "https://bookshelf.example.invalid/a-cover.jpg",
            intro: "Alpha intro",
            wordCount: "120K",
            customCoverURL: "https://bookshelf.example.invalid/a-custom-cover.jpg",
            customIntro: "Alpha custom intro",
            customTag: "Favorite",
            canUpdate: false,
            readConfig: .object(["reverseToc": .bool(true)]),
            variable: .string("{\"token\":\"alpha\"}"),
            rawAndroidJSON: .object(["unknownCompatibilityField": .string("preserve-alpha-book")]),
            isPinned: false,
            customOrder: 2,
            latestChapterTitle: "Chapter 2",
            updatedAt: "2026-07-02T00:00:00Z",
            lastReadAt: "2026-07-01T00:00:00Z"
        ),
        ShelfBook(
            id: "book-b",
            title: "Beta",
            author: "Author B",
            sourceID: "source-b",
            sourceName: "Source B",
            bookURL: "https://bookshelf.example.invalid/b",
            groupID: "default",
            isPinned: true,
            customOrder: 1,
            latestChapterTitle: "Chapter 1",
            updatedAt: "2026-07-03T00:00:00Z",
            lastReadAt: "2026-07-02T00:00:00Z"
        ),
        ShelfBook(
            id: "book-c",
            title: "Gamma",
            groupID: "archive",
            customOrder: 0,
            updatedAt: "2026-07-01T00:00:00Z"
        )
    ])

    let groups = try repository.bookshelfGroups()
    let customSorted = try repository.shelfBooks(sortMode: .custom)
    try expect(groups.map(\.id) == ["default", "archive"], "Bookshelf group order mismatch")
    try expect(customSorted.map(\.id).prefix(2) == ["book-b", "book-c"], "Bookshelf pinned/custom sort mismatch")
    let alphaBook = try expectValue(
        customSorted.first { $0.id == "book-a" },
        "Bookshelf metadata book missing"
    )
    try expect(alphaBook.kind == "Novel", "Bookshelf kind round-trip mismatch")
    try expect(alphaBook.coverURL == "https://bookshelf.example.invalid/a-cover.jpg", "Bookshelf cover round-trip mismatch")
    try expect(alphaBook.intro == "Alpha intro", "Bookshelf intro round-trip mismatch")
    try expect(alphaBook.wordCount == "120K", "Bookshelf word count round-trip mismatch")
    try expect(alphaBook.customCoverURL == "https://bookshelf.example.invalid/a-custom-cover.jpg", "Bookshelf custom cover round-trip mismatch")
    try expect(alphaBook.customIntro == "Alpha custom intro", "Bookshelf custom intro round-trip mismatch")
    try expect(alphaBook.customTag == "Favorite", "Bookshelf custom tag round-trip mismatch")
    try expect(alphaBook.canUpdate == false, "Bookshelf canUpdate round-trip mismatch")
    try expect(alphaBook.readConfig == .object(["reverseToc": .bool(true)]), "Bookshelf read config round-trip mismatch")
    try expect(alphaBook.variable == .string("{\"token\":\"alpha\"}"), "Bookshelf variable round-trip mismatch")
    try expect(
        alphaBook.rawAndroidJSON == .object(["unknownCompatibilityField": .string("preserve-alpha-book")]),
        "Bookshelf raw Android JSON round-trip mismatch"
    )

    _ = try repository.saveShelfBookChapters(
        [
            SourceChapter(
                title: "Alpha Relative Chapter",
                url: "chapter/1.html",
                order: 0,
                baseURL: "https://bookshelf.example.invalid/a/toc/"
            )
        ],
        bookID: "book-a",
        sourceID: "source-a",
        cachedAt: "2026-07-02T01:00:00Z"
    )
    let alphaChapters = try repository.shelfBookChapters(bookID: "book-a", sourceID: "source-a")
    let alphaChapter = try expectValue(alphaChapters.first, "Bookshelf chapter base URL round-trip missing")
    try expect(
        alphaChapter.baseURL == "https://bookshelf.example.invalid/a/toc/",
        "Bookshelf chapter base URL should persist"
    )
    try expect(
        alphaChapter.sourceChapter.baseURL == "https://bookshelf.example.invalid/a/toc/",
        "Bookshelf chapter SourceChapter should restore base URL"
    )

    try repository.updateShelfBooks(ids: ["book-a", "book-b"], update: BookshelfBatchUpdate(groupID: "archive"))
    let archiveBooks = try repository.shelfBooks(groupID: "archive", sortMode: .title)
    try expect(archiveBooks.map(\.id) == ["book-b", "book-a", "book-c"], "Bookshelf group move/title sort mismatch")

    try repository.updateShelfBooks(ids: ["book-a"], update: BookshelfBatchUpdate(isPinned: true))
    let pinnedArchiveBooks = try repository.shelfBooks(groupID: "archive", sortMode: .custom)
    try expect(pinnedArchiveBooks.map(\.id).prefix(2) == ["book-b", "book-a"], "Bookshelf pin batch update mismatch")

    try repository.reorderShelfBooks(ids: ["book-c", "book-a", "book-b"])
    let reordered = try repository.shelfBooks(groupID: "archive", sortMode: .custom)
    try expect(reordered.first?.id == "book-a", "Bookshelf reorder should keep pinned books first")

    try repository.deleteShelfBooks(ids: ["book-b", "book-c"])
    let remaining = try repository.shelfBooks(sortMode: .custom)
    try expect(remaining.map(\.id) == ["book-a"], "Bookshelf batch delete mismatch")
}

func testBookshelfGroupMembershipCompatibility() throws {
    try MainActor.assumeIsolated {
        let path = temporaryDatabasePath()
        defer { removeTemporaryDatabase(path: path) }

        let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
        try repository.saveBookshelfGroup(BookshelfGroup(id: "default", name: "Default", sortOrder: 0))
        try repository.saveBookshelfGroup(BookshelfGroup(id: "archive", name: "Archive", sortOrder: 1))
        try repository.saveBookshelfGroup(BookshelfGroup(id: "1", name: "Mask One", sortOrder: 2))
        try repository.saveBookshelfGroup(BookshelfGroup(id: "2", name: "Mask Two", sortOrder: 3))
        try repository.saveShelfBooks([
            ShelfBook(id: "book-a", title: "Alpha", groupID: "default"),
            ShelfBook(id: "book-b", title: "Beta", groupID: "3"),
            ShelfBook(id: "book-c", title: "Gamma", groupID: "default,archive")
        ])

        try expect(
            CompatibilityRepository.bookshelfGroupID("default,archive", contains: "archive"),
            "Bookshelf group membership should read comma-separated groups"
        )
        try expect(
            CompatibilityRepository.bookshelfGroupID("3", contains: "1")
                && CompatibilityRepository.bookshelfGroupID("3", contains: "2"),
            "Bookshelf group membership should read Android bitmask groups"
        )
        try expect(
            CompatibilityRepository.addingBookshelfGroup("archive", to: "default") == "default,archive",
            "Bookshelf group add should append string membership"
        )
        try expect(
            CompatibilityRepository.addingBookshelfGroup("2", to: "1") == "3",
            "Bookshelf numeric group add should preserve bitmask semantics"
        )
        try expect(
            CompatibilityRepository.removingBookshelfGroup("1", from: "3") == "2",
            "Bookshelf numeric group remove should preserve bitmask remainder"
        )

        let viewModel = BookshelfManagementViewModel(repository: repository)
        try viewModel.load()
        try expect(
            viewModel.groups.first { $0.id == "default" }?.bookCount == 2,
            "Bookshelf UI should count default multi-group members"
        )
        try expect(
            viewModel.groups.first { $0.id == "archive" }?.bookCount == 1,
            "Bookshelf UI should count archive multi-group members"
        )
        try expect(
            viewModel.groups.first { $0.id == "1" }?.bookCount == 1
                && viewModel.groups.first { $0.id == "2" }?.bookCount == 1,
            "Bookshelf UI should count numeric bitmask members"
        )
        viewModel.selectGroup("1")
        try expect(viewModel.filteredBooks.map(\.id) == ["book-b"], "Bookshelf UI should filter bitmask group members")

        try viewModel.addBooks(ids: ["book-a"], to: "archive")
        let archiveIDsAfterAdd = try repository.shelfBooks(groupID: "archive").map(\.id)
        try expect(
            Set(archiveIDsAfterAdd) == Set(["book-a", "book-c"]),
            "Bookshelf add-to-group should keep books in old and new groups"
        )
        let defaultIDsAfterAdd = try repository.shelfBooks(groupID: "default").map(\.id)
        try expect(
            Set(defaultIDsAfterAdd) == Set(["book-a", "book-c"]),
            "Bookshelf add-to-group should preserve original group membership"
        )
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "◇目标分组:Archive" } == true,
            "Bookshelf add-to-group trace target mismatch"
        )

        try viewModel.removeBooks(ids: ["book-a"], from: "default")
        let defaultIDsAfterRemove = try repository.shelfBooks(groupID: "default").map(\.id)
        try expect(defaultIDsAfterRemove == ["book-c"], "Bookshelf remove-from-group should remove only target membership")
        let bookAAfterRemove = try expectValue(
            try repository.shelfBooks().first { $0.id == "book-a" },
            "Bookshelf group membership book-a missing"
        )
        try expect(bookAAfterRemove.groupID == "archive", "Bookshelf remove-from-group should keep remaining membership")

        try repository.removeShelfBooks(ids: ["book-b"], fromGroupID: "1")
        let bookBAfterMaskRemove = try expectValue(
            try repository.shelfBooks().first { $0.id == "book-b" },
            "Bookshelf bitmask book missing"
        )
        try expect(bookBAfterMaskRemove.groupID == "2", "Bookshelf bitmask remove should persist remainder")
        try viewModel.load()

        try viewModel.deleteGroup(id: "archive", moveBooksToGroupID: "default")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "◇影响书籍:2本" } == true,
            "Bookshelf group delete should count all multi-group members"
        )
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "◇移动到分组:Default" } == true,
            "Bookshelf group delete should trace move target"
        )
        let bookAAfterDelete = try expectValue(
            try repository.shelfBooks().first { $0.id == "book-a" },
            "Bookshelf group delete book-a missing"
        )
        let bookCAfterDelete = try expectValue(
            try repository.shelfBooks().first { $0.id == "book-c" },
            "Bookshelf group delete book-c missing"
        )
        try expect(bookAAfterDelete.groupID == "default", "Bookshelf group delete should move single archive book")
        try expect(bookCAfterDelete.groupID == "default", "Bookshelf group delete should remove archive from multi-group book")
    }
}

func testBookshelfAddInheritsReaderProgress() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    try repository.saveShelfBook(ShelfBook(
        id: "book-alpha-old",
        title: "Alpha",
        author: "Author A",
        sourceID: "source-old",
        sourceName: "Source Old",
        bookURL: "https://bookshelf.example.invalid/old-alpha",
        groupID: "archive",
        customCoverURL: "https://bookshelf.example.invalid/old-alpha-custom-cover.jpg",
        customIntro: "Old Alpha custom intro",
        customTag: "Old Alpha Tag",
        canUpdate: false,
        readConfig: .object(["pageAnim": .number(2)]),
        variable: .string("{\"old\":\"alpha\"}"),
        rawAndroidJSON: .object(["unknownCompatibilityField": .string("preserve-old-alpha")]),
        isPinned: true,
        customOrder: 4,
        latestChapterTitle: "Chapter 5",
        updatedAt: "2026-07-03T00:00:00Z",
        lastReadAt: "2026-07-04T08:00:00Z"
    ))
    _ = try repository.saveShelfBookChapters(
        [
            SourceChapter(title: "Old Chapter 1", url: "https://bookshelf.example.invalid/old-alpha/chapter/1", order: 0)
        ],
        bookID: "book-alpha-old",
        sourceID: "source-old",
        cachedAt: "2026-07-04T08:01:00Z"
    )
    try repository.saveCachedChapter(CachedChapter(
        id: "old-alpha-cache",
        bookID: "book-alpha-old",
        sourceID: "source-old",
        chapterURL: "https://bookshelf.example.invalid/old-alpha/chapter/1",
        chapterTitle: "Old Chapter 1",
        content: SourceChapterContent(text: "old cached content"),
        cachedAt: "2026-07-04T08:02:00Z"
    ))
    _ = try repository.enqueueBookUpdate(
        bookID: "book-alpha-old",
        priority: 1,
        enqueuedAt: "2026-07-04T08:03:00Z"
    )
    _ = try repository.enqueueChapterCache(
        bookID: "book-alpha-old",
        sourceID: "source-old",
        chapterURL: "https://bookshelf.example.invalid/old-alpha/chapter/2",
        chapterTitle: "Old Chapter 2",
        enqueuedAt: "2026-07-04T08:04:00Z"
    )
    try repository.saveBookUpdateLog(BookUpdateLog(
        id: "old-alpha-log",
        bookID: "book-alpha-old",
        status: .succeeded,
        oldLatestChapterTitle: "Chapter 4",
        newLatestChapterTitle: "Chapter 5",
        checkedAt: "2026-07-04T08:05:00Z",
        message: "old synthetic update"
    ))
    _ = try repository.recordSourceSwitch(
        book: ShelfBook(
            id: "book-alpha-old",
            title: "Alpha",
            author: "Author A",
            sourceID: "source-old",
            sourceName: "Source Old",
            bookURL: "https://bookshelf.example.invalid/old-alpha"
        ),
        result: SourceSwitchResult(
            candidate: SourceSwitchCandidate(
                sourceID: "source-switched",
                sourceName: "Source Switched",
                bookName: "Alpha",
                author: "Author A",
                bookURL: "https://bookshelf.example.invalid/switched-alpha",
                chapters: [
                    SourceChapter(title: "Switched Chapter", url: "https://bookshelf.example.invalid/switched-alpha/chapter/1", order: 0)
                ]
            ),
            bookTitleScore: 1,
            authorScore: 1,
            chapterMatch: SourceChapterMatch(
                requestedTitle: "Old Chapter 1",
                matchedChapter: SourceChapter(title: "Switched Chapter", url: "https://bookshelf.example.invalid/switched-alpha/chapter/1", order: 0),
                score: 1,
                kind: .exact
            ),
            totalScore: 1
        ),
        currentChapter: SourceChapter(title: "Old Chapter 1", url: "https://bookshelf.example.invalid/old-alpha/chapter/1", order: 0),
        id: "old-alpha-switch",
        switchedAt: "2026-07-04T08:06:00Z"
    )
    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string("old-progress"),
        "bookUrl": .string("https://bookshelf.example.invalid/old-alpha"),
        "name": .string("Alpha"),
        "author": .string("Author A"),
        "durChapterIndex": .number(6),
        "durChapterPos": .number(128),
        "durChapterTitle": .string("Chapter 6"),
        "durChapterTime": .string("2026-07-04T08:00:00Z"),
        "unknownCompatibilityField": .string("preserve-progress")
    ]))

    let inheritedID = try repository.addShelfBook(ShelfBook(
        id: "book-alpha-new",
        title: "Alpha",
        author: "Author A",
        sourceID: "source-new",
        sourceName: "Source New",
        bookURL: "https://bookshelf.example.invalid/new-alpha"
    ))
    try expect(
        inheritedID == "https://bookshelf.example.invalid/new-alpha",
        "Bookshelf add should store inherited progress by new book URL"
    )

    let shelfBooks = try repository.shelfBooks()
    try expect(shelfBooks.map(\.id) == ["book-alpha-new"], "Bookshelf add should replace same title/author shelf entry")
    let storedShelfBook = try expectValue(shelfBooks.first, "Bookshelf add stored shelf book missing")
    try expect(storedShelfBook.sourceID == "source-new", "Bookshelf add should keep new source")
    try expect(storedShelfBook.bookURL == "https://bookshelf.example.invalid/new-alpha", "Bookshelf add should keep new URL")
    try expect(storedShelfBook.customOrder == 4, "Bookshelf add should preserve same-title migration order")
    try expect(storedShelfBook.lastReadAt == "2026-07-04T08:00:00Z", "Bookshelf add should preserve last read time")
    try expect(
        storedShelfBook.customCoverURL == "https://bookshelf.example.invalid/old-alpha-custom-cover.jpg",
        "Bookshelf add should preserve duplicate custom cover URL"
    )
    try expect(storedShelfBook.customIntro == "Old Alpha custom intro", "Bookshelf add should preserve duplicate custom intro")
    try expect(storedShelfBook.customTag == "Old Alpha Tag", "Bookshelf add should preserve duplicate custom tag")
    try expect(storedShelfBook.canUpdate == false, "Bookshelf add should preserve duplicate update flag")
    try expect(
        storedShelfBook.readConfig == .object(["pageAnim": .number(2)]),
        "Bookshelf add should preserve duplicate read config"
    )
    try expect(
        storedShelfBook.variable == .string("{\"old\":\"alpha\"}"),
        "Bookshelf add should preserve duplicate variable"
    )
    let storedShelfRaw = try expectValue(storedShelfBook.rawAndroidJSON?.objectValue, "Bookshelf add raw Android JSON missing")
    try expect(
        storedShelfRaw["unknownCompatibilityField"] == .string("preserve-old-alpha"),
        "Bookshelf add should preserve duplicate raw Android JSON fields"
    )
    try expect(storedShelfRaw["name"] == .string("Alpha"), "Bookshelf add should sync duplicate raw Android name")
    try expect(
        storedShelfRaw["bookUrl"] == .string("https://bookshelf.example.invalid/new-alpha"),
        "Bookshelf add should sync duplicate raw Android book URL"
    )
    try expect(storedShelfRaw["origin"] == .string("source-new"), "Bookshelf add should sync duplicate raw Android origin")
    try expect(
        storedShelfRaw["originName"] == .string("Source New"),
        "Bookshelf add should sync duplicate raw Android origin name"
    )
    try expect(
        storedShelfRaw["durChapterIndex"] == .number(6),
        "Bookshelf add should sync inherited Android chapter index to shelf book"
    )
    try expect(
        storedShelfRaw["durChapterPos"] == .number(128),
        "Bookshelf add should sync inherited Android chapter position to shelf book"
    )
    try expect(
        storedShelfRaw["durChapterTitle"] == .string("Chapter 6"),
        "Bookshelf add should sync inherited Android chapter title to shelf book"
    )
    let oldTOC = try repository.shelfBookChapters(bookID: "book-alpha-old")
    let oldCachedChapters = try repository.cachedChapters(bookID: "book-alpha-old")
    let oldChapterCacheQueue = try repository.chapterCacheQueue()
    let oldUpdateQueue = try repository.updateQueue()
    let oldUpdateLogs = try repository.bookUpdateLogs(bookID: "book-alpha-old")
    let oldSwitchHistory = try repository.sourceSwitchHistory(bookID: "book-alpha-old")
    try expect(oldTOC.isEmpty, "Bookshelf add should clear duplicate old TOC")
    try expect(oldCachedChapters.isEmpty, "Bookshelf add should clear duplicate old chapter cache")
    try expect(
        oldChapterCacheQueue.allSatisfy { $0.bookID != "book-alpha-old" },
        "Bookshelf add should clear duplicate old chapter cache queue"
    )
    try expect(
        oldUpdateQueue.allSatisfy { $0.bookID != "book-alpha-old" },
        "Bookshelf add should clear duplicate old update queue"
    )
    try expect(oldUpdateLogs.isEmpty, "Bookshelf add should clear duplicate old update logs")
    try expect(oldSwitchHistory.isEmpty, "Bookshelf add should clear duplicate old source switch history")

    let inherited = try expectValue(
        try repository.readerProgressRecords().first { $0.raw["bookUrl"]?.stringValue == "https://bookshelf.example.invalid/new-alpha" },
        "Bookshelf add inherited progress missing"
    )
    try expect(inherited.bookTitle == "Alpha", "Bookshelf inherited progress title mismatch")
    try expect(inherited.bookAuthor == "Author A", "Bookshelf inherited progress author mismatch")
    try expect(inherited.chapterIndex == 6, "Bookshelf inherited progress chapter index mismatch")
    try expect(inherited.chapterPosition == 128, "Bookshelf inherited progress position mismatch")
    try expect(inherited.chapterTitle == "Chapter 6", "Bookshelf inherited progress chapter title mismatch")
    try expect(
        inherited.raw["unknownCompatibilityField"] == .string("preserve-progress"),
        "Bookshelf inherited progress should preserve unknown fields"
    )

    try repository.saveShelfBook(ShelfBook(
        id: "book-url-old",
        title: "URL Old Title",
        author: "URL Old Author",
        sourceID: "source-url-old",
        sourceName: "Source URL Old",
        bookURL: "https://bookshelf.example.invalid/same-url",
        customCoverURL: "https://bookshelf.example.invalid/same-url-custom-cover.jpg",
        customIntro: "Same URL custom intro",
        customTag: "Same URL Tag",
        isPinned: true,
        customOrder: 2,
        lastReadAt: "2026-07-04T09:00:00Z"
    ))
    _ = try repository.saveShelfBookChapters(
        [
            SourceChapter(title: "Same URL Old Chapter", url: "https://bookshelf.example.invalid/same-url/chapter/1", order: 0)
        ],
        bookID: "book-url-old",
        sourceID: "source-url-old",
        cachedAt: "2026-07-04T09:01:00Z"
    )
    _ = try repository.addShelfBook(ShelfBook(
        id: "book-url-new",
        title: "URL New Title",
        author: "URL New Author",
        sourceID: "source-url-new",
        sourceName: "Source URL New",
        bookURL: "https://bookshelf.example.invalid/same-url"
    ))
    let sameURLBooks = try repository.shelfBooks().filter { $0.bookURL == "https://bookshelf.example.invalid/same-url" }
    try expect(sameURLBooks.map(\.id) == ["book-url-new"], "Bookshelf add should replace same URL shelf entry")
    let sameURLBook = try expectValue(sameURLBooks.first, "Bookshelf same URL replacement missing")
    try expect(sameURLBook.title == "URL New Title", "Bookshelf same URL replacement should keep new title")
    try expect(sameURLBook.author == "URL New Author", "Bookshelf same URL replacement should keep new author")
    try expect(sameURLBook.customCoverURL == "https://bookshelf.example.invalid/same-url-custom-cover.jpg", "Bookshelf same URL replacement should preserve custom cover")
    try expect(sameURLBook.customIntro == "Same URL custom intro", "Bookshelf same URL replacement should preserve custom intro")
    try expect(sameURLBook.customTag == "Same URL Tag", "Bookshelf same URL replacement should preserve custom tag")
    try expect(sameURLBook.lastReadAt == "2026-07-04T09:00:00Z", "Bookshelf same URL replacement should preserve last read time")
    let sameURLOldTOC = try repository.shelfBookChapters(bookID: "book-url-old")
    try expect(sameURLOldTOC.isEmpty, "Bookshelf same URL replacement should clear old TOC")
}

func testBookshelfBookInfoSaveInheritsReaderProgress() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    try repository.saveShelfBook(ShelfBook(
        id: "book-info-old",
        title: "BookInfo Save",
        author: "Author B",
        sourceID: "source-old",
        sourceName: "Source Old",
        bookURL: "https://bookshelf.example.invalid/book-info-old",
        rawAndroidJSON: .object([
            "name": .string("BookInfo Save"),
            "author": .string("Author B"),
            "bookUrl": .string("https://bookshelf.example.invalid/book-info-old"),
            "origin": .string("source-old"),
            "originName": .string("Source Old"),
            "durChapterIndex": .number(9),
            "durChapterPos": .number(321),
            "durChapterTitle": .string("Old Raw Chapter 9"),
            "durChapterTime": .string("2026-07-04T09:30:00Z"),
            "unknownRawProgressField": .string("preserve-raw-progress")
        ]),
        customOrder: 7,
        lastReadAt: "2026-07-04T09:30:00Z"
    ))

    let savedProgressID = try repository.saveBookInfoBook(ShelfBook(
        id: "book-info-new",
        title: "BookInfo Save",
        author: "Author B",
        sourceID: "source-new",
        sourceName: "Source New",
        bookURL: "https://bookshelf.example.invalid/book-info-new",
        rawAndroidJSON: .object(["freshRawField": .string("keep-new-raw")])
    ))
    try expect(
        savedProgressID == "https://bookshelf.example.invalid/book-info-new",
        "Bookshelf book info save should inherit progress to the saved book URL"
    )
    let savedBook = try expectValue(
        try repository.shelfBooks().first { $0.id == "book-info-new" },
        "Bookshelf book info saved book missing"
    )
    try expect(savedBook.customOrder == 6, "Bookshelf book info save should place zero-order books before current min order")
    let savedRaw = try expectValue(savedBook.rawAndroidJSON?.objectValue, "Bookshelf book info raw JSON missing")
    try expect(savedRaw["freshRawField"] == .string("keep-new-raw"), "Bookshelf book info save should preserve incoming raw JSON")
    try expect(savedRaw["name"] == .string("BookInfo Save"), "Bookshelf book info save should sync raw Android name")
    try expect(
        savedRaw["bookUrl"] == .string("https://bookshelf.example.invalid/book-info-new"),
        "Bookshelf book info save should sync raw Android book URL"
    )
    try expect(savedRaw["origin"] == .string("source-new"), "Bookshelf book info save should sync raw Android origin")
    try expect(savedRaw["originName"] == .string("Source New"), "Bookshelf book info save should sync raw Android origin name")
    try expect(savedRaw["durChapterIndex"] == .number(9), "Bookshelf book info save should inherit raw chapter index")
    try expect(savedRaw["durChapterPos"] == .number(321), "Bookshelf book info save should inherit raw chapter position")
    try expect(savedRaw["durChapterTitle"] == .string("Old Raw Chapter 9"), "Bookshelf book info save should inherit raw chapter title")

    let savedProgress = try expectValue(
        try repository.readerProgressRecords().first { $0.id == "https://bookshelf.example.invalid/book-info-new" },
        "Bookshelf book info inherited progress missing"
    )
    try expect(savedProgress.chapterIndex == 9, "Bookshelf book info progress chapter index mismatch")
    try expect(savedProgress.chapterPosition == 321, "Bookshelf book info progress position mismatch")
    try expect(savedProgress.chapterTitle == "Old Raw Chapter 9", "Bookshelf book info progress title mismatch")
    try expect(
        savedProgress.raw["unknownRawProgressField"] == .string("preserve-raw-progress"),
        "Bookshelf book info progress should preserve unknown raw progress fields"
    )

    let addPath = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: addPath) }
    let addRepository = try CompatibilityRepository(queue: CompatibilityDatabase(path: addPath).openQueue())
    try addRepository.saveShelfBook(ShelfBook(
        id: "raw-add-old",
        title: "Raw Add",
        author: "Author C",
        sourceID: "raw-old-source",
        sourceName: "Raw Old Source",
        bookURL: "https://bookshelf.example.invalid/raw-add-old",
        rawAndroidJSON: .object([
            "durChapterIndex": .number(3),
            "durChapterPos": .number(88),
            "durChapterTitle": .string("Raw Add Chapter 3")
        ])
    ))
    let rawAddProgressID = try addRepository.addShelfBook(ShelfBook(
        id: "raw-add-new",
        title: "Raw Add",
        author: "Author C",
        sourceID: "raw-new-source",
        sourceName: "Raw New Source",
        bookURL: "https://bookshelf.example.invalid/raw-add-new"
    ))
    try expect(
        rawAddProgressID == "https://bookshelf.example.invalid/raw-add-new",
        "Bookshelf add should inherit raw Android progress when no progress table record exists"
    )
    let rawAddBook = try expectValue(
        try addRepository.shelfBooks().first { $0.id == "raw-add-new" },
        "Bookshelf raw add saved book missing"
    )
    let rawAddRaw = try expectValue(rawAddBook.rawAndroidJSON?.objectValue, "Bookshelf raw add raw JSON missing")
    try expect(rawAddRaw["durChapterIndex"] == .number(3), "Bookshelf raw add should sync raw chapter index")
    try expect(rawAddRaw["durChapterPos"] == .number(88), "Bookshelf raw add should sync raw chapter position")
    try expect(rawAddRaw["durChapterTitle"] == .string("Raw Add Chapter 3"), "Bookshelf raw add should sync raw chapter title")
}

func testBookshelfManagementViewModel() throws {
    try MainActor.assumeIsolated {
        let path = temporaryDatabasePath()
        defer { removeTemporaryDatabase(path: path) }

        let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
        try repository.saveBookshelfGroup(BookshelfGroup(id: "default", name: "Default", sortOrder: 0))
        try repository.saveBookshelfGroup(BookshelfGroup(id: "archive", name: "Archive", sortOrder: 1))
        _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
            "bookSourceName": .string("Source B"),
            "bookSourceUrl": .string("source-b"),
            "enabled": .bool(true),
            "eventListener": .bool(true),
            "customButton": .bool(true),
            "loginUrl": .string("https://source-b.example.invalid/login"),
            "ruleContent": .object([
                "callBackJs": .string("event + ':' + book.name + ':' + result")
            ])
        ]), storageID: "source-b")
        try repository.saveShelfBooks([
            ShelfBook(
                id: "book-a",
                title: "Alpha",
                author: "Author A",
                sourceID: "source-a",
                sourceName: "Source A",
                bookURL: "https://bookshelf.example.invalid/a",
                groupID: "default",
                kind: "Novel",
                coverURL: "https://bookshelf.example.invalid/a-cover.jpg",
                intro: "Alpha intro",
                wordCount: "120K",
                variable: .object(["old": .string("alpha")]),
                rawAndroidJSON: .object(["unknownCompatibilityField": .string("preserve-alpha-ui")]),
                isPinned: false,
                customOrder: 2,
                latestChapterTitle: "Chapter 2",
                updatedAt: "2026-07-02T00:00:00Z",
                lastReadAt: "2026-07-01T00:00:00Z"
            ),
            ShelfBook(
                id: "book-b",
                title: "Beta",
                author: "Author B",
                sourceID: "source-b",
                sourceName: "Source B",
                bookURL: "https://bookshelf.example.invalid/b",
                groupID: "default",
                isPinned: true,
                customOrder: 1,
                latestChapterTitle: "Chapter 1",
                updatedAt: "2026-07-03T00:00:00Z",
                lastReadAt: "2026-07-02T00:00:00Z"
            ),
            ShelfBook(
                id: "book-c",
                title: "Gamma",
                author: "Author C",
                groupID: "archive",
                customOrder: 0,
                latestChapterTitle: "Chapter 3",
                updatedAt: "2026-07-01T00:00:00Z"
            )
        ])

        let viewModel = BookshelfManagementViewModel(repository: repository)
        try viewModel.load()
        try expect(viewModel.groups.map(\.id) == ["default", "archive"], "Bookshelf UI group order mismatch")
        try expect(
            viewModel.groups.first { $0.id == "default" }?.bookCount == 2,
            "Bookshelf UI group count mismatch"
        )
        try expect(viewModel.books.map(\.id).prefix(2) == ["book-b", "book-c"], "Bookshelf UI initial sort mismatch")
        try expect(
            viewModel.sourceOptions.first { $0.id == "source-b" }?.hasCustomButton == true,
            "Bookshelf UI source options should expose Android customButton flag"
        )
        try expect(
            viewModel.sourceOptions.first { $0.id == "source-b" }?.hasWebLoginURL == true,
            "Bookshelf UI source options should expose Android loginUrl flag"
        )
        let loginRequest = try expectValue(
            try viewModel.webLoginRequest(bookID: "book-b"),
            "Bookshelf UI web login request missing"
        )
        try expect(loginRequest.sourceID == "source-b", "Bookshelf UI web login source ID mismatch")
        try expect(
            loginRequest.loginURL.absoluteString == "https://source-b.example.invalid/login",
            "Bookshelf UI web login URL mismatch"
        )
        let missingLoginRequest = try viewModel.webLoginRequest(bookID: "book-a")
        try expect(missingLoginRequest == nil, "Bookshelf UI web login should ignore sources without loginUrl")
        try repository.saveBookSourceVariable(sourceID: "source-b-url", variable: "legacy-source-variable")
        let legacySourceVariable = try viewModel.sourceVariable(
            sourceID: "source-b",
            alternateSourceID: "source-b-url"
        )
        try expect(
            legacySourceVariable == "legacy-source-variable",
            "Bookshelf UI source variable should read alternate source key"
        )
        try viewModel.saveSourceVariable(
            sourceID: "source-b",
            alternateSourceID: "source-b-url",
            variable: "fresh-source-variable"
        )
        let primarySourceVariable = try repository.bookSourceVariable(sourceID: "source-b")
        try expect(
            primarySourceVariable == "fresh-source-variable",
            "Bookshelf UI source variable should persist primary source key"
        )
        let alternateSourceVariable = try repository.bookSourceVariable(sourceID: "source-b-url")
        try expect(alternateSourceVariable == nil, "Bookshelf UI source variable should clear alternate source key")
        try viewModel.saveBookCustomVariable(bookID: "book-a", variable: "1")
        var variableBook = try expectValue(
            try repository.shelfBooks().first { $0.id == "book-a" },
            "Bookshelf UI variable book missing"
        )
        try expect(
            variableBook.variable == .object(["old": .string("alpha"), "custom": .string("1")]),
            "Bookshelf UI book custom variable should preserve existing keys"
        )
        let customVariable = try viewModel.bookCustomVariable(bookID: "book-a")
        try expect(customVariable == "1", "Bookshelf UI book custom variable read mismatch")
        try viewModel.saveBookCustomVariable(bookID: "book-a", variable: " ")
        variableBook = try expectValue(
            try repository.shelfBooks().first { $0.id == "book-a" },
            "Bookshelf UI cleared variable book missing"
        )
        try expect(
            variableBook.variable == .object(["old": .string("alpha")]),
            "Bookshelf UI clearing custom variable should preserve non-custom keys"
        )
        try viewModel.setBookCanUpdate(bookID: "book-a", canUpdate: false)
        var updateFlagBook = try expectValue(
            try repository.shelfBooks().first { $0.id == "book-a" },
            "Bookshelf UI update flag book missing"
        )
        try expect(updateFlagBook.canUpdate == false, "Bookshelf UI should persist disabled update flag")
        try expect(
            updateFlagBook.rawAndroidJSON == .object([
                "unknownCompatibilityField": .string("preserve-alpha-ui"),
                "canUpdate": .bool(false)
            ]),
            "Bookshelf UI update flag should sync Android raw JSON and preserve unknown fields"
        )
        try expect(
            viewModel.books.first { $0.id == "book-a" }?.canUpdate == false,
            "Bookshelf UI update flag should reload row state"
        )
        try viewModel.setBookCanUpdate(bookID: "book-a", canUpdate: true)
        updateFlagBook = try expectValue(
            try repository.shelfBooks().first { $0.id == "book-a" },
            "Bookshelf UI re-enabled update flag book missing"
        )
        try expect(updateFlagBook.canUpdate == true, "Bookshelf UI should persist enabled update flag")
        try expect(
            updateFlagBook.rawAndroidJSON?.objectValue?["canUpdate"] == .bool(true),
            "Bookshelf UI re-enabled update flag should sync Android raw JSON"
        )
        let defaultSplitLongChapter = try viewModel.bookSplitLongChapter(bookID: "book-a")
        try expect(defaultSplitLongChapter, "Bookshelf UI split long chapter should default to Android true")
        try viewModel.setBookSplitLongChapter(bookID: "book-a", splitLongChapter: false)
        var splitLongBook = try expectValue(
            try repository.shelfBooks().first { $0.id == "book-a" },
            "Bookshelf UI split long chapter book missing"
        )
        try expect(
            splitLongBook.readConfig == .object(["splitLongChapter": .bool(false)]),
            "Bookshelf UI should persist splitLongChapter in readConfig"
        )
        try expect(
            splitLongBook.rawAndroidJSON == .object([
                "unknownCompatibilityField": .string("preserve-alpha-ui"),
                "canUpdate": .bool(true),
                "readConfig": .object(["splitLongChapter": .bool(false)])
            ]),
            "Bookshelf UI splitLongChapter should sync Android raw JSON and preserve unknown fields"
        )
        try expect(
            viewModel.books.first { $0.id == "book-a" }?.splitLongChapterEnabled == false,
            "Bookshelf UI splitLongChapter should reload row state"
        )
        let localRow = ShelfBookRowState(book: ShelfBook(
            id: "local-ui",
            title: "Local UI",
            sourceID: "loc_book",
            bookURL: "local://txt/Local%20UI",
            readConfig: .string(#"{"splitLongChapter":false}"#)
        ))
        try expect(localRow.isLocalBook, "Bookshelf UI should identify Android local TXT shelf rows")
        try expect(
            localRow.splitLongChapterEnabled == false,
            "Bookshelf UI row should read string readConfig splitLongChapter"
        )
        try viewModel.setBookSplitLongChapter(bookID: "book-a", splitLongChapter: true)
        splitLongBook = try expectValue(
            try repository.shelfBooks().first { $0.id == "book-a" },
            "Bookshelf UI re-enabled split long chapter book missing"
        )
        try expect(
            splitLongBook.readConfig == .object(["splitLongChapter": .bool(true)]),
            "Bookshelf UI should persist re-enabled splitLongChapter"
        )
        try viewModel.moveBookToTop(id: "book-a", movedAt: "2026-07-04T12:34:00Z")
        let movedTopBook = try expectValue(
            try repository.shelfBooks().first { $0.id == "book-a" },
            "Bookshelf UI moved-top book missing"
        )
        try expect(movedTopBook.customOrder == -1, "Bookshelf UI move-to-top should use Android minOrder - 1")
        try expect(
            movedTopBook.lastReadAt == "2026-07-04T12:34:00Z",
            "Bookshelf UI move-to-top should refresh last read time"
        )
        try expect(
            movedTopBook.rawAndroidJSON?.objectValue?["durChapterTime"] == .string("2026-07-04T12:34:00Z"),
            "Bookshelf UI move-to-top should sync Android durChapterTime"
        )
        try expect(
            viewModel.books.map(\.id).prefix(2) == ["book-b", "book-a"],
            "Bookshelf UI move-to-top should place moved book first after pinned rows"
        )
        try expect(viewModel.lastActionTraceTitle == "≡ 移到顶部：Alpha", "Bookshelf UI move-to-top trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "◇排序:-1" } == true,
            "Bookshelf UI move-to-top trace order mismatch"
        )
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "└移到书架顶部完成:1" && $0.state == 1000 } == true,
            "Bookshelf UI move-to-top trace completion mismatch"
        )
        try expect(
            viewModel.containsSearchResult(
                title: "Alpha",
                author: "Author A",
                bookURL: "https://alternate-source.example.invalid/alpha"
            ),
            "Bookshelf search containment should match Android name-author key across sources"
        )
        try expect(
            viewModel.containsSearchResult(
                title: "Alpha",
                author: nil,
                bookURL: "https://alternate-source.example.invalid/no-author-alpha"
            ),
            "Bookshelf search containment should match Android title key when result author is blank"
        )
        try expect(
            viewModel.containsSearchResult(
                title: "Alpha",
                author: "Author A",
                bookURL: nil
            ),
            "Bookshelf search containment should fall back to title and author when URL is missing"
        )
        try expect(
            viewModel.containsSearchResult(
                title: "Alpha",
                author: "Author A",
                bookURL: nil,
                sourceID: "source-other"
            ),
            "Bookshelf search containment should not scope Android title-author fallback by source"
        )
        try expect(
            viewModel.containsSearchResult(
                title: "Alternate Alpha",
                author: "Different Author",
                bookURL: "https://bookshelf.example.invalid/a"
            ),
            "Bookshelf search containment should match same book URL"
        )
        try expect(
            viewModel.containsSearchResult(
                title: "Different Title",
                author: nil,
                bookURL: " https://bookshelf.example.invalid/a "
            ),
            "Bookshelf search containment should trim and match book URL"
        )
        try expect(
            viewModel.containsSearchResult(
                title: "Different Title",
                author: nil,
                bookURL: "https://bookshelf.example.invalid/a",
                sourceID: "source-a"
            ),
            "Bookshelf search containment should match same book URL and source"
        )
        try expect(
            viewModel.containsSearchResult(
                title: "Different Title",
                author: nil,
                bookURL: "https://bookshelf.example.invalid/a",
                sourceID: "source-other"
            ),
            "Bookshelf search containment should match Android book URL regardless of source"
        )
        try expect(
            viewModel.containsSearchResult(title: "Alpha", author: nil, bookURL: nil),
            "Bookshelf search containment should match Android title key when result author is blank"
        )
        try expect(
            !viewModel.containsSearchResult(
                title: "Alpha",
                author: "Different Author",
                bookURL: "https://alternate-source.example.invalid/other-alpha"
            ),
            "Bookshelf search containment should not match different author and URL"
        )

        let actionCallback = try viewModel.handleSourceActionCallback(
            event: .clickBookName,
            bookID: "book-b",
            result: "Beta"
        )
        try expect(!actionCallback.shouldRunDefaultAction, "Bookshelf UI action callback should suppress handled default action")
        try expect(actionCallback.callbackPlan?.event == .clickBookName, "Bookshelf UI action callback event mismatch")
        try expect(
            viewModel.lastSourceCallbackExecutionResults.first?.value == .string("clickBookName:Beta:Beta"),
            "Bookshelf UI action callback should expose execution value"
        )
        try expect(
            viewModel.lastSourceCallbackTrace.events.contains { $0.message == "书源回调执行完成:clickBookName" && $0.state == 1000 },
            "Bookshelf UI action callback should expose trace"
        )

        viewModel.searchText = "Alpha"
        try expect(viewModel.filteredBooks.map(\.id) == ["book-a"], "Bookshelf UI search mismatch")
        viewModel.searchText = ""
        viewModel.selectGroup("archive")
        try expect(viewModel.filteredBooks.map(\.id) == ["book-c"], "Bookshelf UI group filter mismatch")

        viewModel.changeSortMode(.title)
        viewModel.selectGroup(nil)
        try expect(viewModel.books.map(\.id) == ["book-b", "book-a", "book-c"], "Bookshelf UI title sort should keep pinned first")

        var groupDraft = try viewModel.groupDraft(for: "archive")
        groupDraft.name = "Finished"
        groupDraft.sortOrder = 3
        try viewModel.saveGroupDraft(groupDraft)
        try expect(
            viewModel.groups.first { $0.id == "archive" }?.name == "Finished",
            "Bookshelf UI group draft save mismatch"
        )
        try expect(viewModel.lastActionTraceTitle == "≡ 保存分组：Finished", "Bookshelf UI group save trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "└保存书架分组完成:Finished" && $0.state == 1000 } == true,
            "Bookshelf UI group save trace completion mismatch"
        )

        var bookDraft = try viewModel.bookDraft(for: "book-a")
        bookDraft.title = "Alpha Edited"
        bookDraft.latestChapterTitle = "Chapter 9"
        bookDraft.isPinned = true
        let stableID = bookDraft.id
        try viewModel.saveBookDraft(bookDraft)
        let editedBook = try expectValue(
            try repository.shelfBooks().first { $0.id == stableID },
            "Bookshelf UI edited book missing"
        )
        try expect(editedBook.title == "Alpha Edited", "Bookshelf UI book draft title mismatch")
        try expect(editedBook.latestChapterTitle == "Chapter 9", "Bookshelf UI book draft latest chapter mismatch")
        try expect(editedBook.isPinned, "Bookshelf UI book draft pinned mismatch")
        try expect(editedBook.kind == "Novel", "Bookshelf UI book draft kind preservation mismatch")
        try expect(
            editedBook.coverURL == "https://bookshelf.example.invalid/a-cover.jpg",
            "Bookshelf UI book draft cover preservation mismatch"
        )
        try expect(editedBook.intro == "Alpha intro", "Bookshelf UI book draft intro preservation mismatch")
        try expect(editedBook.wordCount == "120K", "Bookshelf UI book draft word count preservation mismatch")
        try expect(viewModel.lastActionTraceTitle == "≡ 保存书籍：Alpha Edited", "Bookshelf UI book save trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "└保存书籍完成:1" && $0.state == 1000 } == true,
            "Bookshelf UI book save trace completion mismatch"
        )

        try viewModel.setPinned(ids: ["book-c"], pinned: true)
        let pinnedBook = try repository.shelfBooks().first { $0.id == "book-c" }
        try expect(pinnedBook?.isPinned == true, "Bookshelf UI pin action mismatch")
        try expect(viewModel.lastActionTraceTitle == "≡ 置顶书籍：1本", "Bookshelf UI pin trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "└置顶书籍完成:1" && $0.state == 1000 } == true,
            "Bookshelf UI pin trace completion mismatch"
        )

        try viewModel.moveBooks(ids: ["book-a", "book-b"], to: "archive")
        let archiveBooks = try repository.shelfBooks(groupID: "archive", sortMode: .title)
        try expect(Set(archiveBooks.map(\.id)) == Set(["book-a", "book-b", "book-c"]), "Bookshelf UI move action mismatch")
        try expect(viewModel.lastActionTraceTitle == "≡ 移动书籍：2本", "Bookshelf UI move trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "◇目标分组:Finished" } == true,
            "Bookshelf UI move trace target group mismatch"
        )

        try viewModel.deleteGroup(id: "archive")
        try expect(!viewModel.groups.contains { $0.id == "archive" }, "Bookshelf UI group delete mismatch")
        let ungroupedBooks = try repository.shelfBooks().filter { $0.groupID == nil }
        try expect(ungroupedBooks.count == 3, "Bookshelf UI group delete should ungroup books")
        try expect(viewModel.lastActionTraceTitle == "≡ 删除分组：Finished", "Bookshelf UI group delete trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "◇影响书籍:3本" } == true,
            "Bookshelf UI group delete trace affected count mismatch"
        )

        let deleteCallbackPlans = try viewModel.deleteBooks(ids: ["book-b"])
        try expect(deleteCallbackPlans.count == 1, "Bookshelf UI delete should create one callback plan")
        try expect(deleteCallbackPlans.first?.event == .delBookShelf, "Bookshelf UI delete callback event mismatch")
        try expect(deleteCallbackPlans.first?.sourceID == "source-b", "Bookshelf UI delete callback source mismatch")
        try expect(
            deleteCallbackPlans.first?.book?.objectValue?["name"] == .string("Beta"),
            "Bookshelf UI delete callback book payload mismatch"
        )
        try expect(
            viewModel.lastSourceCallbackPlans == deleteCallbackPlans,
            "Bookshelf UI delete should expose last callback plans"
        )
        try expect(
            viewModel.lastSourceCallbackExecutionResults.map(\.plan.event) == [.delBookShelf],
            "Bookshelf UI delete should execute callback plans"
        )
        try expect(
            viewModel.lastSourceCallbackExecutionResults.allSatisfy(\.succeeded),
            "Bookshelf UI delete callback execution should succeed"
        )
        try expect(
            viewModel.lastSourceCallbackTrace.events.contains { $0.message == "书源回调执行完成:delBookShelf" && $0.state == 1000 },
            "Bookshelf UI delete should expose callback execution trace"
        )
        try expect(viewModel.lastActionTraceTitle == "≡ 删除书籍：1本", "Bookshelf UI delete trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "◇删除书籍:Beta" } == true,
            "Bookshelf UI delete trace book mismatch"
        )
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "书源回调执行完成:delBookShelf" && $0.state == 1000 } == true,
            "Bookshelf UI delete trace should include callback trace"
        )
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "└删除书籍完成:1" && $0.state == 1000 } == true,
            "Bookshelf UI delete trace completion mismatch"
        )
        let bookIDsAfterDelete = try repository.shelfBooks().map(\.id)
        try expect(!bookIDsAfterDelete.contains("book-b"), "Bookshelf UI delete book mismatch")

        try repository.saveShelfBook(ShelfBook(
            id: "book-no-callback",
            title: "No Callback",
            author: "Author N",
            sourceID: "source-missing",
            sourceName: "Missing Source",
            bookURL: "https://bookshelf.example.invalid/no-callback"
        ))
        try viewModel.load()
        let noCallbackDeletePlans = try viewModel.deleteBooks(ids: ["book-no-callback"])
        try expect(noCallbackDeletePlans.isEmpty, "Bookshelf UI no-callback delete should not create callback plans")
        try expect(
            viewModel.lastSourceCallbackTrace.events.isEmpty,
            "Bookshelf UI no-callback delete should expose empty callback trace"
        )
        try expect(
            viewModel.lastActionTraceTitle == "≡ 删除书籍：1本",
            "Bookshelf UI no-callback delete trace title mismatch"
        )
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "◇删除书籍:No Callback" } == true,
            "Bookshelf UI no-callback delete trace book mismatch"
        )
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "└删除书籍完成:1" && $0.state == 1000 } == true,
            "Bookshelf UI no-callback delete trace completion mismatch"
        )

        viewModel.changeSortMode(.custom)
        try viewModel.reorderVisibleBooks()
        let reordered = try repository.shelfBooks(sortMode: .custom)
        try expect(!reordered.isEmpty, "Bookshelf UI reorder should keep books")
        try expect(viewModel.lastActionTraceTitle == "≡ 重排书架：2本", "Bookshelf UI reorder trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "└重排书架列表完成:2" && $0.state == 1000 } == true,
            "Bookshelf UI reorder trace completion mismatch"
        )

        var addBookComponents = URLComponents(string: "read://addBook")!
        addBookComponents.queryItems = [
            URLQueryItem(name: "url", value: "https://bookshelf.example.invalid/shared/1"),
            URLQueryItem(name: "title", value: "Shared Book"),
            URLQueryItem(name: "author", value: "Shared Author"),
            URLQueryItem(name: "sourceName", value: "Shared Source"),
            URLQueryItem(name: "kind", value: "Shared Kind"),
            URLQueryItem(name: "coverUrl", value: "https://bookshelf.example.invalid/shared/cover.jpg"),
            URLQueryItem(name: "intro", value: "Shared intro"),
            URLQueryItem(name: "wordCount", value: "99K"),
            URLQueryItem(name: "latestChapter", value: "Shared Chapter")
        ]
        _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
            "id": .string("shared-old-progress"),
            "name": .string("Shared Book"),
            "author": .string("Shared Author"),
            "durChapterIndex": .number(3),
            "durChapterPos": .number(42),
            "durChapterTitle": .string("Shared Chapter 3"),
            "durChapterTime": .string("2026-07-04T09:00:00Z")
        ]))
        let addBookURL = try expectValue(addBookComponents.url, "Bookshelf addBook URL should build")
        let sharedBook = try viewModel.addBookFromSharedURL(addBookURL)
        try expect(sharedBook.title == "Shared Book", "Bookshelf shared URL title mismatch")
        try expect(sharedBook.author == "Shared Author", "Bookshelf shared URL author mismatch")
        try expect(sharedBook.sourceName == "Shared Source", "Bookshelf shared URL source mismatch")
        try expect(sharedBook.kind == "Shared Kind", "Bookshelf shared URL kind mismatch")
        try expect(
            sharedBook.coverURL == "https://bookshelf.example.invalid/shared/cover.jpg",
            "Bookshelf shared URL cover mismatch"
        )
        try expect(sharedBook.intro == "Shared intro", "Bookshelf shared URL intro mismatch")
        try expect(sharedBook.wordCount == "99K", "Bookshelf shared URL word count mismatch")
        try expect(sharedBook.latestChapterTitle == "Shared Chapter", "Bookshelf shared URL latest chapter mismatch")
        let hasSharedBook = try repository.shelfBooks().contains { $0.id == sharedBook.id }
        try expect(hasSharedBook, "Bookshelf shared URL book should persist")
        try expect(viewModel.lastActionTraceTitle == "≡ 加入书架：Shared Book", "Bookshelf shared URL trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "└加入书架完成:Shared Book" && $0.state == 1000 } == true,
            "Bookshelf shared URL trace completion mismatch"
        )
        var addBookOptionComponents = URLComponents(string: "read://addBook")!
        addBookOptionComponents.queryItems = [
            URLQueryItem(
                name: "url",
                value: #"https://bookshelf.example.invalid/shared-option/1, {"origin":"https://option-source.example.invalid/source"}"#
            ),
            URLQueryItem(name: "title", value: "Shared Option Book")
        ]
        let addBookOptionURL = try expectValue(addBookOptionComponents.url, "Bookshelf addBook option URL should build")
        let sharedOptionBook = try viewModel.addBookFromSharedURL(addBookOptionURL)
        try expect(
            sharedOptionBook.bookURL == "https://bookshelf.example.invalid/shared-option/1",
            "Bookshelf Android URL option should strip option payload from addBook URL"
        )
        try expect(
            sharedOptionBook.sourceID == "https://option-source.example.invalid/source",
            "Bookshelf Android URL option should preserve origin as source ID"
        )
        try expect(
            viewModel.lastActionTraceTitle == "≡ 加入书架：Shared Option Book",
            "Bookshelf shared URL option trace title mismatch"
        )
        let sharedProgress = try expectValue(
            try repository.readerProgressRecords().first { $0.raw["bookUrl"]?.stringValue == "https://bookshelf.example.invalid/shared/1" },
            "Bookshelf shared URL inherited progress missing"
        )
        try expect(sharedProgress.chapterIndex == 3, "Bookshelf shared URL inherited progress chapter mismatch")
        try expect(sharedProgress.chapterPosition == 42, "Bookshelf shared URL inherited progress position mismatch")

        let plainSharedBook = try viewModel.addBookFromSharedText("https://plain-book.example.invalid/novel/Plain%20Title")
        try expect(plainSharedBook.title == "Plain Title", "Bookshelf plain URL fallback title mismatch")
        try expect(plainSharedBook.sourceName == "plain-book.example.invalid", "Bookshelf plain URL source fallback mismatch")
        try expect(viewModel.lastActionTraceTitle == "≡ 加入书架：Plain Title", "Bookshelf plain URL trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "└加入书架完成:Plain Title" && $0.state == 1000 } == true,
            "Bookshelf plain URL trace completion mismatch"
        )
        let decoratedSharedBook = try viewModel.addBookFromSharedText(
            "复制链接：《Decorated》 https://plain-book.example.invalid/novel/Decorated%20Title。"
        )
        try expect(
            decoratedSharedBook.bookURL == "https://plain-book.example.invalid/novel/Decorated%20Title",
            "Bookshelf decorated shared text should extract the first supported URL"
        )
        try expect(
            decoratedSharedBook.title == "Decorated Title",
            "Bookshelf decorated shared text fallback title mismatch"
        )
        try expect(
            viewModel.lastActionTrace?.events.contains {
                $0.message == "⇒开始加入书架:https://plain-book.example.invalid/novel/Decorated%20Title"
            } == true,
            "Bookshelf decorated shared text should trace extracted URL"
        )
        let androidOptionBook = try viewModel.addBookFromSharedText(
            #"https://plain-book.example.invalid/novel/Option%20Title, {"origin":"https://plain-source.example.invalid/source"}"#
        )
        try expect(
            androidOptionBook.bookURL == "https://plain-book.example.invalid/novel/Option%20Title",
            "Bookshelf plain Android URL option should strip option payload"
        )
        try expect(
            androidOptionBook.sourceID == "https://plain-source.example.invalid/source",
            "Bookshelf plain Android URL option should preserve origin as source ID"
        )
        try expect(androidOptionBook.title == "Option Title", "Bookshelf Android URL option fallback title mismatch")

        let detailRules: [String: JSONValue] = [
            "name": .string("$.title"),
            "author": .string("$.author"),
            "kind": .string("$.kind"),
            "coverUrl": .string("$.cover"),
            "intro": .string("$.intro"),
            "wordCount": .string("$.words"),
            "latestChapter": .string("$.latest"),
            "updateTime": .string("$.updatedAt")
        ]
        _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
            "bookSourceName": .string("Parsed Base Source"),
            "bookSourceUrl": .string("https://plain-book.example.invalid"),
            "enabled": .bool(true),
            "bookInfoUrl": .string("{bookUrl}?detail=1"),
            "ruleBookInfo": .object(detailRules),
            "eventListener": .bool(true),
            "ruleContent": .object([
                "callBackJs": .string("event + ':' + book.name + ':' + book.origin")
            ])
        ]))
        _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
            "bookSourceName": .string("Parsed Query Origin Source"),
            "bookSourceUrl": .string("https://query-origin.example.invalid/source"),
            "enabled": .bool(false),
            "bookInfoUrl": .string("{bookUrl}?queryOrigin=1"),
            "ruleBookInfo": .object(detailRules)
        ]))
        _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
            "bookSourceName": .string("Parsed Origin Source"),
            "bookSourceUrl": .string("https://origin-source.example.invalid/source"),
            "enabled": .bool(false),
            "bookUrlPattern": .string("https:" + #"//unknown-host\.example\.invalid/(origin-book|inline-origin)"#),
            "bookInfoUrl": .string("{bookUrl}?detail=1"),
            "ruleBookInfo": .object(detailRules)
        ]))
        _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
            "bookSourceName": .string("Parsed Origin No Pattern Source"),
            "bookSourceUrl": .string("https://origin-no-pattern.example.invalid/source"),
            "enabled": .bool(false),
            "bookInfoUrl": .string("{bookUrl}?detail=1"),
            "ruleBookInfo": .object(detailRules)
        ]))
        _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
            "bookSourceName": .string("Parsed Failing Origin Source"),
            "bookSourceUrl": .string("https://origin-fail.example.invalid/source"),
            "enabled": .bool(false),
            "bookInfoUrl": .string("https://origin-fail.example.invalid/detail"),
            "ruleBookInfo": .object(detailRules)
        ]))
        _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
            "bookSourceName": .string("Parsed Pattern Source"),
            "bookSourceUrl": .string("https://pattern-source.example.invalid/source"),
            "enabled": .bool(true),
            "customOrder": .number(1),
            "bookUrlPattern": .string("https:" + #"//pattern-book\.example\.invalid/book/\d+"#),
            "bookInfoUrl": .string("{bookUrl}?detail=1"),
            "ruleBookInfo": .object(detailRules)
        ]))
        var sourceLinkResolver = BookshelfSourceLinkResolver(
            repository: repository,
            transport: MockSourceTransport(responses: [
                "https://plain-book.example.invalid/novel/Parsed%20Title?detail=1": SourceResponse(bodyString: """
                {"title":"Parsed Base Book","author":"Parsed Author","kind":"Parsed Kind","cover":"https://plain-book.example.invalid/cover.jpg","intro":"Parsed intro","words":"321K","latest":"Parsed Chapter","updatedAt":"2026-07-04"}
                """),
                "https://plain-book.example.invalid/novel/Query%20Origin?queryOrigin=1": SourceResponse(bodyString: """
                {"title":"Parsed Query Origin Book","author":"Query Origin Author","kind":"Query Origin Kind","cover":"https://query-origin.example.invalid/cover.jpg","intro":"Query origin intro","words":"322K","latest":"Query Origin Chapter","updatedAt":"2026-07-04T12:00:00Z"}
                """),
                "https://unknown-host.example.invalid/origin-book?detail=1": SourceResponse(bodyString: """
                {"title":"Parsed Origin Book","author":"Origin Author","kind":"Origin Kind","cover":"https://origin.example.invalid/cover.jpg","intro":"Origin intro","words":"654K","latest":"Origin Chapter","updatedAt":"2026-07-05"}
                """),
                "https://no-pattern-host.example.invalid/book/7?detail=1": SourceResponse(bodyString: """
                {"title":"Parsed Origin No Pattern","author":"No Pattern Author","kind":"Origin Kind","cover":"https://origin.example.invalid/no-pattern.jpg","intro":"No pattern intro","words":"777K","latest":"No Pattern Chapter","updatedAt":"2026-07-05T12:00:00Z"}
                """),
                "https://pattern-book.example.invalid/book/42?detail=1": SourceResponse(bodyString: """
                {"title":"Parsed Pattern Book","author":"Pattern Author","kind":"Pattern Kind","cover":"https://pattern.example.invalid/cover.jpg","intro":"Pattern intro","words":"987K","latest":"Pattern Chapter","updatedAt":"2026-07-06"}
                """),
                "https://pattern-book.example.invalid/book/99?detail=1": SourceResponse(bodyString: """
                {"title":"Parsed Pattern Fallback","author":"Pattern Fallback Author","kind":"Pattern Fallback Kind","cover":"https://pattern.example.invalid/fallback.jpg","intro":"Pattern fallback intro","words":"999K","latest":"Pattern Fallback Chapter","updatedAt":"2026-07-06T12:00:00Z"}
                """),
                "https://pattern-book.example.invalid/book/100?detail=1": SourceResponse(bodyString: """
                {"title":"Parsed Origin Failure Fallback","author":"Pattern Fallback Author","kind":"Pattern Fallback Kind","cover":"https://pattern.example.invalid/fallback-100.jpg","intro":"Origin failure fallback intro","words":"100K","latest":"Pattern Fallback Chapter 100","updatedAt":"2026-07-06T13:00:00Z"}
                """),
                "https://plain-book.example.invalid/novel/Batch%20One?detail=1": SourceResponse(bodyString: """
                {"title":"Parsed Batch One","author":"Batch Author","kind":"Batch Kind","cover":"https://plain-book.example.invalid/batch.jpg","intro":"Batch intro","words":"111K","latest":"Batch Chapter","updatedAt":"2026-07-07"}
                """),
                "https://plain-book.example.invalid/novel/Inline%20One?detail=1": SourceResponse(bodyString: """
                {"title":"Parsed Inline One","author":"Inline Author","kind":"Inline Kind","cover":"https://plain-book.example.invalid/inline.jpg","intro":"Inline intro","words":"333K","latest":"Inline Chapter","updatedAt":"2026-07-07T12:00:00Z"}
                """),
                "https://pattern-book.example.invalid/book/44?detail=1": SourceResponse(bodyString: """
                {"title":"Parsed Inline Pattern","author":"Inline Pattern Author","kind":"Inline Pattern Kind","cover":"https://pattern.example.invalid/inline.jpg","intro":"Inline pattern intro","words":"444K","latest":"Inline Pattern Chapter","updatedAt":"2026-07-08T12:00:00Z"}
                """),
                "https://pattern-book.example.invalid/book/45?detail=1": SourceResponse(bodyString: """
                {"title":"Parsed Wrapped Pattern","author":"Wrapped Pattern Author","kind":"Wrapped Pattern Kind","cover":"https://pattern.example.invalid/wrapped.jpg","intro":"Wrapped pattern intro","words":"445K","latest":"Wrapped Pattern Chapter","updatedAt":"2026-07-08T13:00:00Z"}
                """),
                "https://pattern-book.example.invalid/book/46?detail=1": SourceResponse(bodyString: """
                {"title":"Parsed Batch Origin Fallback","author":"Batch Origin Fallback Author","kind":"Batch Origin Fallback Kind","cover":"https://pattern.example.invalid/origin-fallback.jpg","intro":"Batch origin fallback intro","words":"446K","latest":"Batch Origin Fallback Chapter","updatedAt":"2026-07-08T14:00:00Z"}
                """),
                "https://unknown-host.example.invalid/inline-origin?detail=1": SourceResponse(bodyString: """
                {"title":"Parsed Inline Origin","author":"Inline Origin Author","kind":"Inline Origin Kind","cover":"https://origin.example.invalid/inline.jpg","intro":"Inline origin intro","words":"555K","latest":"Inline Origin Chapter","updatedAt":"2026-07-09"}
                """),
                "https://pattern-book.example.invalid/book/43?detail=1": SourceResponse(bodyString: """
                {"title":"Parsed Batch Pattern","author":"Pattern Batch Author","kind":"Pattern Batch Kind","cover":"https://pattern.example.invalid/batch.jpg","intro":"Pattern batch intro","words":"222K","latest":"Pattern Batch Chapter","updatedAt":"2026-07-08"}
                """)
            ])
        )
        let parsedBaseResult = try sourceLinkResolver.addBookResult(
            fromSharedText: "https://plain-book.example.invalid/novel/Parsed%20Title"
        )
        let parsedBaseBook = parsedBaseResult.book
        try expect(parsedBaseBook.title == "Parsed Base Book", "Bookshelf source add should parse base-url book title")
        try expect(parsedBaseBook.author == "Parsed Author", "Bookshelf source add should parse base-url author")
        try expect(parsedBaseBook.sourceName == "Parsed Base Source", "Bookshelf source add should keep base source name")
        try expect(parsedBaseBook.latestChapterTitle == "Parsed Chapter", "Bookshelf source add should parse latest chapter")
        try expect(parsedBaseResult.callbackPlan?.event == .addBookShelf, "Bookshelf source add should prepare addBookShelf callback")
        try expect(
            parsedBaseResult.callbackPlan?.sourceID == "https://plain-book.example.invalid",
            "Bookshelf source add callback source mismatch"
        )
        try expect(
            parsedBaseResult.callbackPlan?.book?.objectValue?["name"] == .string("Parsed Base Book"),
            "Bookshelf source add callback book payload mismatch"
        )
        try expect(
            parsedBaseResult.callbackExecutionResult?.value == .string("addBookShelf:Parsed Base Book:https://plain-book.example.invalid"),
            "Bookshelf source add callback execution value mismatch"
        )
        try expect(
            parsedBaseResult.trace.events.contains { $0.message == "书源回调计划:addBookShelf" }
                && parsedBaseResult.trace.events.contains { $0.message == "书源回调执行完成:addBookShelf" && $0.state == 1000 },
            "Bookshelf source add should expose addBookShelf callback trace"
        )
        try expect(
            parsedBaseResult.trace.events.contains {
                $0.message == "⇒开始加入书架:https://plain-book.example.invalid/novel/Parsed%20Title"
            },
            "Bookshelf source add should expose URL add start trace"
        )
        try expect(
            parsedBaseResult.trace.events.contains { $0.message.hasPrefix("◇匹配书源:域名") },
            "Bookshelf source add should trace base URL source match"
        )
        try expect(
            parsedBaseResult.trace.events.contains { $0.message == "└加入书架完成:Parsed Base Book" && $0.state == 1000 },
            "Bookshelf source add should expose URL add completion trace"
        )
        var queryOriginComponents = URLComponents(string: "read://addBook")!
        queryOriginComponents.queryItems = [
            URLQueryItem(name: "url", value: "https://plain-book.example.invalid/novel/Query%20Origin"),
            URLQueryItem(name: "sourceID", value: "https://query-origin.example.invalid/source")
        ]
        let queryOriginURL = try expectValue(queryOriginComponents.url, "Bookshelf query-origin addBook URL should build")
        let queryOriginResult = try sourceLinkResolver.addBookResult(from: queryOriginURL)
        try expect(
            queryOriginResult.book.title == "Parsed Query Origin Book",
            "Bookshelf addBook query sourceID should drive source-detail parsing"
        )
        try expect(
            queryOriginResult.book.sourceID == "https://query-origin.example.invalid/source",
            "Bookshelf addBook query sourceID should be used as explicit origin"
        )
        try expect(
            queryOriginResult.trace.events.contains { $0.message.hasPrefix("◇匹配书源:内联origin") },
            "Bookshelf addBook query sourceID should trace explicit-origin matching"
        )
        let requestCountAfterBaseAdd = sourceLinkResolver.pipeline.transport.capturedRequests.count
        let duplicateBaseResult = try sourceLinkResolver.addBookResult(
            fromSharedText: "https://plain-book.example.invalid/novel/Parsed%20Title"
        )
        let duplicateBaseBook = duplicateBaseResult.book
        try expect(duplicateBaseBook.id == parsedBaseBook.id, "Bookshelf source add should return existing same-URL book")
        try expect(duplicateBaseBook.title == "Parsed Base Book", "Bookshelf source add should keep existing same-URL title")
        try expect(duplicateBaseResult.isExisting, "Bookshelf source add duplicate result should mark existing book")
        try expect(duplicateBaseResult.callbackPlan == nil, "Bookshelf source add duplicate should not prepare addBookShelf callback")
        try expect(
            duplicateBaseResult.trace.events.contains { $0.message == "◇已在书架:Parsed Base Book" && $0.state == 1000 },
            "Bookshelf source add duplicate should expose existing-book trace"
        )
        try expect(
            sourceLinkResolver.pipeline.transport.capturedRequests.count == requestCountAfterBaseAdd,
            "Bookshelf source add should not request details for existing same-URL book"
        )
        let duplicateBaseBooks = try repository.shelfBooks().filter { $0.bookURL == "https://plain-book.example.invalid/novel/Parsed%20Title" }
        try expect(duplicateBaseBooks.count == 1, "Bookshelf source add should not duplicate same-URL book")
        let parsedOriginBook = try sourceLinkResolver.addBook(
            fromSharedText: #"https://unknown-host.example.invalid/origin-book, {"origin":"https://origin-source.example.invalid/source"}"#
        )
        try expect(parsedOriginBook.title == "Parsed Origin Book", "Bookshelf source add should parse origin-selected book")
        try expect(
            parsedOriginBook.sourceID == "https://origin-source.example.invalid/source",
            "Bookshelf source add should prefer URL option origin"
        )
        let parsedOriginNoPatternBook = try sourceLinkResolver.addBook(
            fromSharedText: #"https://no-pattern-host.example.invalid/book/7, {"origin":"https://origin-no-pattern.example.invalid/source"}"#
        )
        try expect(
            parsedOriginNoPatternBook.title == "Parsed Origin No Pattern",
            "Bookshelf source add should parse explicit origin without bookUrlPattern"
        )
        try expect(
            parsedOriginNoPatternBook.sourceID == "https://origin-no-pattern.example.invalid/source",
            "Bookshelf source add should prefer explicit origin without requiring pattern"
        )
        let parsedPatternBook = try sourceLinkResolver.addBook(
            fromSharedText: "https://pattern-book.example.invalid/book/42"
        )
        try expect(parsedPatternBook.title == "Parsed Pattern Book", "Bookshelf source add should parse pattern-matched book")
        try expect(parsedPatternBook.sourceName == "Parsed Pattern Source", "Bookshelf source add should keep pattern source name")
        let parsedPatternFallbackBook = try sourceLinkResolver.addBook(
            fromSharedText: #"https://pattern-book.example.invalid/book/99, {"origin":"https://origin-source.example.invalid/source"}"#
        )
        try expect(
            parsedPatternFallbackBook.title == "Parsed Pattern Fallback",
            "Bookshelf source add should parse origin-selected book even when URL pattern does not match"
        )
        try expect(
            parsedPatternFallbackBook.sourceID == "https://origin-source.example.invalid/source",
            "Bookshelf source add should prefer explicit origin before pattern matching"
        )
        let parsedOriginFailureFallbackBook = try sourceLinkResolver.addBook(
            fromSharedText: #"https://pattern-book.example.invalid/book/100, {"origin":"https://origin-fail.example.invalid/source"}"#
        )
        try expect(
            parsedOriginFailureFallbackBook.title == "Parsed Origin Failure Fallback",
            "Bookshelf source add should fall back after explicit origin load fails"
        )
        try expect(
            parsedOriginFailureFallbackBook.sourceID == "https://pattern-source.example.invalid/source",
            "Bookshelf source add should continue to enabled pattern source after origin failure"
        )
        let parsedSourceBooks = try repository.shelfBooks()
        try expect(parsedSourceBooks.contains { $0.title == "Parsed Pattern Book" }, "Bookshelf source add should persist parsed source book")
        let batchBooks = try sourceLinkResolver.addBooks(fromSharedText: """
        https://plain-book.example.invalid/novel/Batch%20One
        not a url
        同一行多个链接：https://plain-book.example.invalid/novel/Inline%20One 和 https://pattern-book.example.invalid/book/44。
        括号包裹链接：（https://pattern-book.example.invalid/book/45）
        带书源选项：https://unknown-host.example.invalid/inline-origin, {"origin":"https://origin-source.example.invalid/source"} 已复制
        批量origin无pattern回退：https://pattern-book.example.invalid/book/46, {"origin":"https://origin-no-pattern.example.invalid/source"}
        无匹配链接：https://unmatched-source.example.invalid/book/skip
        https://pattern-book.example.invalid/book/43
        https://plain-book.example.invalid/novel/Parsed%20Title
        """, requiresMatchingSource: true)
        let batchTitles = batchBooks.map(\.title)
        try expect(
            batchTitles == [
                "Parsed Batch One",
                "Parsed Inline One",
                "Parsed Inline Pattern",
                "Parsed Wrapped Pattern",
                "Parsed Inline Origin",
                "Parsed Batch Origin Fallback",
                "Parsed Batch Pattern",
                "Parsed Base Book"
            ],
            "Bookshelf source batch add should extract multiple shared text URLs in order: \(batchTitles)"
        )
        try expect(
            batchBooks.first { $0.title == "Parsed Batch Origin Fallback" }?.sourceID == "https://pattern-source.example.invalid/source",
            "Bookshelf source batch add should ignore inline origin without matching bookUrlPattern"
        )
        let batchDuplicateCount = try repository.shelfBooks()
            .filter { $0.bookURL == "https://plain-book.example.invalid/novel/Parsed%20Title" }
            .count
        try expect(
            batchDuplicateCount == 1,
            "Bookshelf source batch add should not duplicate existing URL"
        )
        let skippedBatchBook = try repository.shelfBooks()
            .first { $0.bookURL == "https://unmatched-source.example.invalid/book/skip" }
        try expect(skippedBatchBook == nil, "Bookshelf source batch add should skip unmatched links")
        let looseFallbackResult = try sourceLinkResolver.addBookResult(
            fromSharedText: "https://unmatched-source.example.invalid/book/loose"
        )
        try expect(
            looseFallbackResult.book.bookURL == "https://unmatched-source.example.invalid/book/loose",
            "Bookshelf source single add should keep loose fallback compatibility by default"
        )
        try expect(
            looseFallbackResult.trace.events.contains {
                $0.message == "◇未找到匹配书源，使用链接信息" && $0.state == -1
            },
            "Bookshelf source loose fallback should trace missing source fallback"
        )
        let strictTraceStartIndex = sourceLinkResolver.pipeline.trace.events.count
        do {
            _ = try sourceLinkResolver.addBookResult(
                fromSharedText: "https://unmatched-source.example.invalid/book/strict",
                requiresMatchingSource: true
            )
            throw SmokeTestError.failed("Bookshelf source strict single add should reject unmatched links")
        } catch BookshelfLinkImportError.missingMatchingSource(let value) {
            try expect(
                value == "https://unmatched-source.example.invalid/book/strict",
                "Bookshelf source strict single add missing-source URL mismatch"
            )
        }
        let strictTraceEvents = Array(sourceLinkResolver.pipeline.trace.events.dropFirst(strictTraceStartIndex))
        try expect(
            strictTraceEvents.contains { $0.message == "└加入书架失败:未找到匹配书源" && $0.state == -1 },
            "Bookshelf source strict single add should trace missing matching source"
        )
        let strictRejectedBook = try repository.shelfBooks()
            .first { $0.bookURL == "https://unmatched-source.example.invalid/book/strict" }
        try expect(strictRejectedBook == nil, "Bookshelf source strict single add should not persist unmatched links")
        try expect(
            sourceLinkResolver.pipeline.transport.capturedRequests.map(\.url) == [
                "https://plain-book.example.invalid/novel/Parsed%20Title?detail=1",
                "https://plain-book.example.invalid/novel/Query%20Origin?queryOrigin=1",
                "https://unknown-host.example.invalid/origin-book?detail=1",
                "https://no-pattern-host.example.invalid/book/7?detail=1",
                "https://pattern-book.example.invalid/book/42?detail=1",
                "https://pattern-book.example.invalid/book/99?detail=1",
                "https://origin-fail.example.invalid/detail",
                "https://pattern-book.example.invalid/book/100?detail=1",
                "https://plain-book.example.invalid/novel/Batch%20One?detail=1",
                "https://plain-book.example.invalid/novel/Inline%20One?detail=1",
                "https://pattern-book.example.invalid/book/44?detail=1",
                "https://pattern-book.example.invalid/book/45?detail=1",
                "https://unknown-host.example.invalid/inline-origin?detail=1",
                "https://pattern-book.example.invalid/book/46?detail=1",
                "https://pattern-book.example.invalid/book/43?detail=1"
            ],
            "Bookshelf source add request order mismatch"
        )

        _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
            "bookSourceName": .string("Existing Link Source"),
            "bookSourceUrl": .string("https://existing-link.example.invalid"),
            "enabled": .bool(true),
            "bookInfoUrl": .string("{bookUrl}?detail=1"),
            "tocUrl": .string("{bookUrl}/toc"),
            "ruleBookInfo": .object(detailRules),
            "ruleToc": .object([
                "chapterList": .string("$.chapters[*]"),
                "chapterName": .string("$.title"),
                "chapterUrl": .string("$.url")
            ]),
            "eventListener": .bool(true),
            "ruleContent": .object([
                "callBackJs": .string("event + ':' + book.name")
            ])
        ]))
        try repository.saveShelfBook(ShelfBook(
            id: "existing-link-book",
            title: "Existing Link Book",
            author: "Existing Link Author",
            sourceID: "https://existing-link.example.invalid",
            sourceName: "Existing Link Source",
            bookURL: "https://existing-link.example.invalid/old"
        ))
        var existingLinkResolver = BookshelfSourceLinkResolver(
            repository: repository,
            transport: MockSourceTransport(responses: [
                "https://existing-link.example.invalid/new?detail=1": SourceResponse(bodyString: """
                {"title":"Existing Link Book","author":"Existing Link Author","kind":"Existing Kind","latest":"Existing Link Chapter"}
                """),
                "https://existing-link.example.invalid/new/toc": SourceResponse(bodyString: """
                {"chapters":[{"title":"Existing Link Chapter","url":"https://existing-link.example.invalid/chapter/1"}]}
                """)
            ])
        )
        let existingLinkResult = try existingLinkResolver.addBookResult(
            fromSharedText: "https://existing-link.example.invalid/new"
        )
        try expect(existingLinkResult.isExisting, "Bookshelf source add should mark detail-corrected same-source book as existing")
        try expect(existingLinkResult.callbackPlan == nil, "Bookshelf source add should not fire addBookShelf for existing same-source book")
        try expect(
            !existingLinkResult.trace.events.contains { $0.message == "书源回调计划:addBookShelf" },
            "Bookshelf source add existing same-source book should not trace addBookShelf"
        )
        try expect(
            existingLinkResult.trace.events.contains { $0.message == "◇详情页命中书架:Existing Link Book" },
            "Bookshelf source add should trace existing same-source detail hit"
        )
        let existingLinkBooks = try repository.shelfBooks().filter { $0.title == "Existing Link Book" }
        try expect(existingLinkBooks.count == 1, "Bookshelf source add should not duplicate detail-corrected same-source book")
        try expect(existingLinkBooks.first?.bookURL == "https://existing-link.example.invalid/new", "Bookshelf source add should update existing same-source book URL")

        try repository.saveShelfBook(ShelfBook(
            id: "source-specific-search-book",
            title: "Shared Search Book",
            author: "Shared Author",
            sourceID: "https://source-a.example.invalid/source",
            sourceName: "Source A",
            bookURL: "https://source-a.example.invalid/book/shared"
        ))
        try viewModel.load()
        try expect(
            viewModel.containsSearchOrigin(
                title: "Shared Search Book",
                author: "Shared Author",
                bookURL: "https://source-a.example.invalid/book/shared",
                sourceID: "https://source-a.example.invalid/source"
            ),
            "Bookshelf search containment should match the exact source result already on shelf"
        )
        try expect(
            !viewModel.containsSearchOrigin(
                title: "Shared Search Book",
                author: "Shared Author",
                bookURL: "https://source-b.example.invalid/book/shared",
                sourceID: "https://source-b.example.invalid/source"
            ),
            "Bookshelf search containment should not mark a different source option as added"
        )
        try expect(
            !viewModel.containsSearchOrigin(
                title: "Shared Search Book",
                author: "Shared Author",
                bookURL: "https://source-a.example.invalid/book/shared",
                sourceID: "https://source-b.example.invalid/source"
            ),
            "Bookshelf source-scoped search containment should not mark same-URL sibling source options as added"
        )
        try expect(
            viewModel.containsSearchResult(
                title: "Shared Search Book",
                author: "Shared Author",
                bookURL: "https://source-a.example.invalid/book/shared",
                sourceID: "https://source-b.example.invalid/source"
            ),
            "Bookshelf generic search containment should still match Android book URL regardless of source"
        )
        let siblingSearchButtonState = HomeBookSearchAddStateResolver().rowState(
            originIDs: ["https://source-b.example.invalid/source\u{1F}https://source-b.example.invalid/book/shared"],
            primaryBookURL: "https://source-b.example.invalid/book/shared",
            addingIDs: [],
            addedIDs: [],
            isOnShelf: viewModel.containsSearchOrigin(
                title: "Shared Search Book",
                author: "Shared Author",
                bookURL: "https://source-b.example.invalid/book/shared",
                sourceID: "https://source-b.example.invalid/source"
            )
        )
        try expect(
            siblingSearchButtonState == .idle,
            "Home search result button should not mark sibling source rows as added from generic title/URL containment"
        )
        try expect(
            viewModel.containsSearchOrigin(
                title: "Shared Search Book",
                author: "Shared Author",
                bookURL: nil,
                sourceID: "https://source-a.example.invalid/source"
            ),
            "Bookshelf source-scoped search containment should fall back to title and author when URL is missing"
        )
        try expect(
            viewModel.containsSearchResult(
                title: "Shared Search Book",
                author: "Shared Author",
                bookURL: nil
            ),
            "Bookshelf generic search containment should still match title and author without source scope"
        )

        try repository.saveShelfBook(ShelfBook(
            id: "source-specific-title-only",
            title: "Same Source Title Only",
            sourceID: "https://source-a.example.invalid/source",
            sourceName: "Source A",
            bookURL: "https://source-a.example.invalid/book/title-only-one"
        ))
        try viewModel.load()
        try expect(
            viewModel.containsSearchOrigin(
                title: "Same Source Title Only",
                author: nil,
                bookURL: "https://source-a.example.invalid/book/title-only-one",
                sourceID: "https://source-a.example.invalid/source"
            ),
            "Bookshelf source-scoped search containment should match exact URL for blank-author results"
        )
        try expect(
            !viewModel.containsSearchOrigin(
                title: "Same Source Title Only",
                author: nil,
                bookURL: "https://source-a.example.invalid/book/title-only-two",
                sourceID: "https://source-a.example.invalid/source"
            ),
            "Bookshelf source-scoped search containment should not mark same-source blank-author duplicate URLs as added"
        )
        try expect(
            !viewModel.containsSearchOrigin(
                title: "Same Source Title Only",
                author: nil,
                bookURL: nil,
                sourceID: "https://source-a.example.invalid/source"
            ),
            "Bookshelf source-scoped search containment should avoid blank-author title-only fallback"
        )

        try repository.saveShelfBook(ShelfBook(
            id: "book-title-only",
            title: "Title Only",
            bookURL: "https://bookshelf.example.invalid/title-only"
        ))
        try viewModel.load()
        try expect(
            viewModel.containsSearchResult(
                title: " Title Only ",
                author: " ",
                bookURL: nil
            ),
            "Bookshelf search containment should match blank-author shelf title"
        )
    }
}

func testBookshelfJSONImportExport() throws {
    try MainActor.assumeIsolated {
        func jsonImportSource(
            name: String,
            url: String,
            enabled: Bool = true,
            customOrder: Double
        ) -> BookSourceEnvelope {
            BookSourceEnvelope(raw: [
                "bookSourceName": .string(name),
                "bookSourceUrl": .string(url),
                "enabled": .bool(enabled),
                "customOrder": .number(customOrder),
                "searchUrl": .string("\(url.replacingOccurrences(of: "/source", with: ""))/search?q={key}"),
                "ruleSearch": .object([
                    "bookList": .string("$.items[*]"),
                    "name": .string("$.title"),
                    "author": .string("$.author"),
                    "kind": .string("$.kind"),
                    "coverUrl": .string("$.cover"),
                    "intro": .string("$.intro"),
                    "wordCount": .string("$.words"),
                    "latestChapter": .string("$.latest"),
                    "bookUrl": .string("$.url")
                ])
            ])
        }

        let path = temporaryDatabasePath()
        defer { removeTemporaryDatabase(path: path) }

        let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
        try repository.saveBookshelfGroup(BookshelfGroup(id: "json-group", name: "JSON", sortOrder: 0))
        try repository.saveShelfBook(ShelfBook(
            id: "existing-json-book",
            title: "Existing",
            author: "Author",
            bookURL: "https://json-existing.example.invalid/book",
            intro: "Base intro",
            customIntro: "Custom intro"
        ))
        _ = try repository.saveBookSource(jsonImportSource(
            name: "AA Later JSON Source",
            url: "https://later-json.example.invalid/source",
            customOrder: 9
        ))
        _ = try repository.saveBookSource(jsonImportSource(
            name: "ZZ Priority JSON Source",
            url: "https://priority-json.example.invalid/source",
            customOrder: 1
        ))
        _ = try repository.saveBookSource(jsonImportSource(
            name: "Disabled JSON Source",
            url: "https://disabled-json.example.invalid/source",
            enabled: false,
            customOrder: 0
        ))

        var importer = BookshelfJSONImporter(
            repository: repository,
            transport: MockSourceTransport(responses: [
                "https://priority-json.example.invalid/search?q=ImportedBook": SourceResponse(bodyString: """
                {
                  "items": [
                    {"title":"ImportedBook","author":"WrongAuthor","url":"https://priority-json.example.invalid/book/wrong"},
                    {"title":"ImportedBook","author":"ExactAuthor","kind":"Novel","cover":"https://priority-json.example.invalid/cover.jpg","intro":"Search intro","words":"123K","latest":"Chapter 9","url":"https://priority-json.example.invalid/book/imported"}
                  ]
                }
                """),
                "https://priority-json.example.invalid/search?q=MissingBook": SourceResponse(bodyString: """
                {"items":[{"title":"MissingBook","author":"Other","url":"https://priority-json.example.invalid/book/missing"}]}
                """),
                "https://later-json.example.invalid/search?q=MissingBook": SourceResponse(bodyString: """
                {"items":[]}
                """),
                "https://disabled-json.example.invalid/search?q=ImportedBook": SourceResponse(bodyString: """
                {"items":[{"title":"ImportedBook","author":"ExactAuthor","url":"https://disabled-json.example.invalid/book/imported"}]}
                """)
            ])
        )

        let imported = try importer.importBookshelfJSON("""
        [
          {"name":"ImportedBook","author":"ExactAuthor","intro":"Exported intro"},
          {"name":"Existing","author":"Author","intro":"skip existing"},
          {"name":"","author":"Nobody","intro":"skip empty"},
          {"name":"MissingBook","author":"NoMatch","intro":"skip missing"}
        ]
        """, groupID: "json-group")

        try expect(imported.count == 1, "Bookshelf JSON import should import only exact unmatched book")
        let importedBook = try expectValue(imported.first, "Bookshelf JSON imported book missing")
        try expect(importedBook.title == "ImportedBook", "Bookshelf JSON import title mismatch")
        try expect(importedBook.author == "ExactAuthor", "Bookshelf JSON import author mismatch")
        try expect(importedBook.bookURL == "https://priority-json.example.invalid/book/imported", "Bookshelf JSON import URL mismatch")
        try expect(importedBook.sourceID == "https://priority-json.example.invalid/source", "Bookshelf JSON import source ID mismatch")
        try expect(importedBook.sourceName == "ZZ Priority JSON Source", "Bookshelf JSON import should follow customOrder")
        try expect(importedBook.groupID == "json-group", "Bookshelf JSON import group mismatch")
        try expect(importedBook.kind == "Novel", "Bookshelf JSON import kind mismatch")
        try expect(importedBook.coverURL == "https://priority-json.example.invalid/cover.jpg", "Bookshelf JSON import cover mismatch")
        try expect(importedBook.intro == "Search intro", "Bookshelf JSON import should use search result intro")
        try expect(importedBook.wordCount == "123K", "Bookshelf JSON import word count mismatch")
        try expect(importedBook.latestChapterTitle == "Chapter 9", "Bookshelf JSON import latest chapter mismatch")
        try expect(
            importer.pipeline.transport.capturedRequests.map(\.url) == [
                "https://priority-json.example.invalid/search?q=ImportedBook",
                "https://priority-json.example.invalid/search?q=MissingBook",
                "https://later-json.example.invalid/search?q=MissingBook"
            ],
            "Bookshelf JSON import request order mismatch"
        )
        let storedBooks = try repository.shelfBooks()
        try expect(storedBooks.filter { $0.title == "Existing" }.count == 1, "Bookshelf JSON import should not duplicate existing title-author")
        try expect(storedBooks.contains { $0.title == "ImportedBook" }, "Bookshelf JSON import should persist imported book")
        try expect(!storedBooks.contains { $0.title == "MissingBook" }, "Bookshelf JSON import should skip missing precise matches")

        let viewModel = BookshelfManagementViewModel(repository: repository)
        let viewModelImported = try viewModel.importBookshelf("""
        [{"name":"ViewModelBook","author":"ViewAuthor"}]
        """, groupID: "json-group", transport: MockSourceTransport(responses: [
            "https://priority-json.example.invalid/search?q=ViewModelBook": SourceResponse(bodyString: """
            {"items":[{"title":"ViewModelBook","author":"ViewAuthor","url":"https://priority-json.example.invalid/book/view-model"}]}
            """)
        ]))
        try expect(viewModelImported.count == 1, "Bookshelf JSON ViewModel import count mismatch")
        try expect(
            viewModel.books.contains { $0.title == "ViewModelBook" && $0.groupID == "json-group" },
            "Bookshelf JSON ViewModel import should reload visible books"
        )

        var remoteImporter = BookshelfJSONImporter(
            repository: repository,
            transport: MockSourceTransport(responses: [
                "https://bookshelf-json.example.invalid/books.json": SourceResponse(bodyString: """
                [{"name":"RemoteBook","author":"RemoteAuthor"}]
                """),
                "https://priority-json.example.invalid/search?q=RemoteBook": SourceResponse(bodyString: """
                {"items":[{"title":"RemoteBook","author":"RemoteAuthor","url":"https://priority-json.example.invalid/book/remote"}]}
                """)
            ])
        )
        let remoteImported = try remoteImporter.importBookshelf(
            " https://bookshelf-json.example.invalid/books.json ",
            groupID: "json-group"
        )
        try expect(remoteImported.map(\.title) == ["RemoteBook"], "Bookshelf remote JSON import title mismatch")
        try expect(
            remoteImporter.pipeline.transport.capturedRequests.map(\.url) == [
                "https://bookshelf-json.example.invalid/books.json",
                "https://priority-json.example.invalid/search?q=RemoteBook"
            ],
            "Bookshelf remote JSON import request order mismatch"
        )

        var legacyImporter = BookshelfJSONImporter(
            repository: repository,
            transport: MockSourceTransport(responses: [:])
        )
        let legacyJSON = """
        [
          {
            "noteUrl": "https://old-bookshelf.example.invalid/book/1",
            "tag": "https://old-source.example.invalid/source",
            "bookInfoBean": {
              "name": "Old Shelf Book",
              "origin": "Old Source",
              "author": "Old Author",
              "chapterUrl": "https://old-bookshelf.example.invalid/book/1/toc",
              "coverUrl": "https://old-bookshelf.example.invalid/cover.jpg",
              "finalRefreshData": 1720001000000,
              "introduce": "Old intro",
              "bookSourceType": "AUDIO"
            },
            "allowUpdate": true,
            "chapterListSize": 12,
            "durChapter": 3,
            "durChapterName": "Old Chapter 4",
            "durChapterPage": 128,
            "finalDate": 1720002000000,
            "lastChapterName": "Old Latest",
            "newChapters": 2,
            "serialNumber": 7,
            "variable": "{\\"custom\\":\\"1\\"}",
            "useReplaceRule": true,
            "customCoverPath": "file:///custom-cover.jpg"
          },
          {
            "noteUrl": "",
            "bookInfoBean": {"name": "Skip Blank"}
          }
        ]
        """
        let legacyImported = try legacyImporter.importBookshelfJSON(legacyJSON, groupID: "json-group")
        try expect(legacyImported.count == 1, "Legacy Android bookshelf import count mismatch")
        try expect(legacyImporter.pipeline.transport.capturedRequests.isEmpty, "Legacy Android bookshelf import should not search sources")
        let legacyBook = try expectValue(
            try repository.shelfBook(bookURL: "https://old-bookshelf.example.invalid/book/1"),
            "Legacy Android bookshelf stored book missing"
        )
        try expect(legacyBook.id == "https://old-bookshelf.example.invalid/book/1", "Legacy Android bookshelf ID mismatch")
        try expect(legacyBook.title == "Old Shelf Book", "Legacy Android bookshelf title mismatch")
        try expect(legacyBook.author == "Old Author", "Legacy Android bookshelf author mismatch")
        try expect(legacyBook.sourceID == "https://old-source.example.invalid/source", "Legacy Android bookshelf source ID mismatch")
        try expect(legacyBook.sourceName == "Old Source", "Legacy Android bookshelf source name mismatch")
        try expect(legacyBook.bookURL == "https://old-bookshelf.example.invalid/book/1", "Legacy Android bookshelf URL mismatch")
        try expect(legacyBook.groupID == "json-group", "Legacy Android bookshelf group mismatch")
        try expect(legacyBook.kind == "AUDIO", "Legacy Android bookshelf kind mismatch")
        try expect(legacyBook.coverURL == "https://old-bookshelf.example.invalid/cover.jpg", "Legacy Android bookshelf cover mismatch")
        try expect(legacyBook.customCoverURL == "file:///custom-cover.jpg", "Legacy Android bookshelf custom cover mismatch")
        try expect(legacyBook.intro == "Old intro", "Legacy Android bookshelf intro mismatch")
        try expect(legacyBook.canUpdate == true, "Legacy Android bookshelf allowUpdate mismatch")
        try expect(legacyBook.customOrder == 7, "Legacy Android bookshelf custom order mismatch")
        try expect(legacyBook.latestChapterTitle == "Old Latest", "Legacy Android bookshelf latest chapter mismatch")
        try expect(legacyBook.updatedAt == "1720001000000", "Legacy Android bookshelf last check time mismatch")
        try expect(legacyBook.lastReadAt == "1720002000000", "Legacy Android bookshelf final date mismatch")
        try expect(legacyBook.variable == .string(#"{"custom":"1"}"#), "Legacy Android bookshelf variable mismatch")
        try expect(
            legacyBook.readConfig == .object(["useReplaceRule": .bool(true)]),
            "Legacy Android bookshelf read config mismatch"
        )
        let legacyRaw = try expectValue(
            legacyBook.rawAndroidJSON?.objectValue,
            "Legacy Android bookshelf raw JSON missing"
        )
        try expect(
            legacyRaw["noteUrl"] == .string("https://old-bookshelf.example.invalid/book/1"),
            "Legacy Android bookshelf raw noteUrl mismatch"
        )
        let legacyProgress = try expectValue(
            try repository.readerProgressRecords(bookTitle: "Old Shelf Book", author: "Old Author").first,
            "Legacy Android bookshelf reader progress missing"
        )
        try expect(legacyProgress.id == "https://old-bookshelf.example.invalid/book/1", "Legacy Android bookshelf progress ID mismatch")
        try expect(legacyProgress.chapterIndex == 3, "Legacy Android bookshelf progress chapter index mismatch")
        try expect(legacyProgress.chapterPosition == 128, "Legacy Android bookshelf progress chapter position mismatch")
        try expect(legacyProgress.chapterTitle == "Old Chapter 4", "Legacy Android bookshelf progress chapter title mismatch")
        try expect(legacyProgress.readAt == "1720002000000", "Legacy Android bookshelf progress read time mismatch")
        try expect(legacyProgress.totalChapterCount == 12, "Legacy Android bookshelf progress total chapter mismatch")
        let duplicateLegacyImported = try legacyImporter.importBookshelfJSON(legacyJSON, groupID: "json-group")
        try expect(duplicateLegacyImported.isEmpty, "Legacy Android bookshelf duplicate URL should be skipped")

        do {
            _ = try remoteImporter.importBookshelf("not json and not url")
            throw SmokeTestError.failed("Bookshelf import should reject invalid text")
        } catch BookshelfJSONImportError.invalidFormat {
        }

        let exported = try BookshelfJSONExporter().exportBookshelfJSON([
            ShelfBook(id: "export-a", title: "Export A", author: "Author A", intro: "Base A", customIntro: "Custom A"),
            ShelfBook(id: "export-b", title: "Export B", intro: "Base B"),
            ShelfBook(id: "export-c", title: "Export C")
        ])
        let exportedArray = try RoundTrip.decodeArray(Data(exported.utf8))
        try expect(
            exportedArray == [
                .object([
                    "name": .string("Export A"),
                    "author": .string("Author A"),
                    "intro": .string("Custom A")
                ]),
                .object([
                    "name": .string("Export B"),
                    "author": .null,
                    "intro": .string("Base B")
                ]),
                .object([
                    "name": .string("Export C"),
                    "author": .null,
                    "intro": .null
                ])
            ],
            "Bookshelf JSON export payload mismatch"
        )

        let selectedExport = try viewModel.exportBookshelfJSON(bookIDs: ["existing-json-book"])
        let selectedExportArray = try RoundTrip.decodeArray(Data(selectedExport.utf8))
        try expect(
            selectedExportArray == [
                .object([
                    "name": .string("Existing"),
                    "author": .string("Author"),
                    "intro": .string("Custom intro")
                ])
            ],
            "Bookshelf JSON ViewModel selected export mismatch"
        )
    }
}

func testBookshelfSourceLinkResolverMigratesExistingBookTOC() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let oldBook = ShelfBook(
        id: "old-migrated-book",
        title: "Migrated Book",
        author: "Same Author",
        sourceID: "old-source",
        sourceName: "Old Source",
        bookURL: "https://old-migrate.example.invalid/book/1",
        groupID: "archive",
        customIntro: "Keep custom intro",
        isPinned: true,
        customOrder: 7,
        lastReadAt: "2026-07-04T10:00:00Z"
    )
    try repository.saveShelfBook(oldBook)
    _ = try repository.saveShelfBookChapters(
        [SourceChapter(title: "Old Chapter", url: "https://old-migrate.example.invalid/chapter/1", order: 0)],
        bookID: oldBook.id,
        sourceID: oldBook.sourceID,
        cachedAt: "2026-07-04T10:00:00Z"
    )
    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string("old-migration-progress"),
        "bookUrl": .string("https://old-migrate.example.invalid/book/1"),
        "name": .string("Migrated Book"),
        "author": .string("Same Author"),
        "durChapterIndex": .number(9),
        "durChapterPos": .number(88),
        "durChapterTitle": .string("New Chapter 2"),
        "durChapterTime": .string("2026-07-04T10:02:00Z")
    ]))

    _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
        "bookSourceName": .string("Migrating Source"),
        "bookSourceUrl": .string("https://migrate-book.example.invalid"),
        "enabled": .bool(true),
        "bookInfoUrl": .string("{bookUrl}?detail=1"),
        "tocUrl": .string("{bookUrl}/toc"),
        "ruleBookInfo": .object([
            "name": .string("$.title"),
            "author": .string("$.author"),
            "kind": .string("$.kind"),
            "latestChapter": .string("$.latest")
        ]),
        "ruleToc": .object([
            "chapterList": .string("$.chapters[*]"),
            "chapterName": .string("$.title"),
            "chapterUrl": .string("$.url")
        ])
    ]))

    let newBookURL = "https://migrate-book.example.invalid/book/new"
    var resolver = BookshelfSourceLinkResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            "\(newBookURL)?detail=1": SourceResponse(bodyString: """
            {"title":"Migrated Book","author":"Same Author","kind":"Novel","latest":"New Chapter 2"}
            """),
            "\(newBookURL)/toc": SourceResponse(bodyString: """
            {"chapters":[
              {"title":"New Chapter 1","url":"https://migrate-book.example.invalid/chapter/1"},
              {"title":"New Chapter 2","url":"https://migrate-book.example.invalid/chapter/2"}
            ]}
            """)
        ])
    )

    let migratedResult = try resolver.addBookResult(fromSharedText: newBookURL)
    let migratedBook = migratedResult.book
    try expect(migratedBook.title == "Migrated Book", "Bookshelf URL migration title mismatch")
    try expect(migratedBook.author == "Same Author", "Bookshelf URL migration author mismatch")
    try expect(migratedBook.bookURL == newBookURL, "Bookshelf URL migration book URL mismatch")
    try expect(migratedBook.sourceName == "Migrating Source", "Bookshelf URL migration source mismatch")
    try expect(
        migratedResult.trace.events.contains { $0.message.hasPrefix("◇匹配书源:域名") },
        "Bookshelf URL migration should trace matched source"
    )
    try expect(
        migratedResult.trace.events.contains { $0.message == "◇同名书籍迁移目录:2章" },
        "Bookshelf URL migration should trace TOC migration"
    )
    try expect(
        migratedResult.trace.events.contains { $0.message == "◇已保存目录:2章" },
        "Bookshelf URL migration should trace saved migrated TOC"
    )
    try expect(
        migratedResult.trace.events.contains { $0.message == "◇已迁移阅读进度" },
        "Bookshelf URL migration should trace migrated progress"
    )
    try expect(
        migratedResult.trace.events.contains { $0.message == "└加入书架完成:Migrated Book" && $0.state == 1000 },
        "Bookshelf URL migration should trace add completion"
    )

    let storedBooks = try repository.shelfBooks()
    try expect(!storedBooks.contains { $0.id == oldBook.id }, "Bookshelf URL migration should remove old shelf book")
    let storedMigrated = try expectValue(
        storedBooks.first { $0.id == migratedBook.id },
        "Bookshelf URL migrated book missing"
    )
    try expect(storedMigrated.groupID == "archive", "Bookshelf URL migration should preserve group")
    try expect(storedMigrated.isPinned, "Bookshelf URL migration should preserve pinned state")
    try expect(storedMigrated.customIntro == "Keep custom intro", "Bookshelf URL migration should preserve custom intro")
    try expect(storedMigrated.customOrder == 7, "Bookshelf URL migration should preserve order")
    try expect(storedMigrated.lastReadAt == "2026-07-04T10:00:00Z", "Bookshelf URL migration should preserve last read time")

    let migratedChapters = try repository.shelfBookChapters(bookID: migratedBook.id)
    try expect(
        migratedChapters.map(\.chapterTitle) == ["New Chapter 1", "New Chapter 2"],
        "Bookshelf URL migration should save new TOC"
    )
    let oldChaptersAfterMigration = try repository.shelfBookChapters(bookID: oldBook.id)
    try expect(
        oldChaptersAfterMigration.isEmpty,
        "Bookshelf URL migration should clear old TOC"
    )
    let migratedProgress = try expectValue(
        try repository.readerProgressRecords().first { $0.id == newBookURL },
        "Bookshelf URL migration should write progress for new URL"
    )
    try expect(migratedProgress.chapterIndex == 1, "Bookshelf URL migration should remap progress chapter index")
    try expect(migratedProgress.chapterTitle == "New Chapter 2", "Bookshelf URL migration should remap progress chapter title")
    try expect(migratedProgress.chapterPosition == 88, "Bookshelf URL migration should preserve progress position")
    try expect(
        resolver.pipeline.transport.capturedRequests.map(\.url) == [
            "\(newBookURL)?detail=1",
            "\(newBookURL)/toc"
        ],
        "Bookshelf URL migration request order mismatch"
    )
}

func testBookshelfSearchResultAddResolver() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
        "bookSourceName": .string("Search Add Source"),
        "bookSourceUrl": .string("https://search-add.example.invalid/source"),
        "enabled": .bool(true),
        "eventListener": .bool(true),
        "bookInfoUrl": .string("{bookUrl}?detail=1"),
        "tocUrl": .string("{bookUrl}/toc"),
        "ruleBookInfo": .object([
            "name": .string("$.title"),
            "author": .string("$.author"),
            "kind": .string("$.kind"),
            "coverUrl": .string("$.cover"),
            "intro": .string("$.intro"),
            "wordCount": .string("$.words"),
            "latestChapter": .string("$.latest"),
            "tocUrl": .string("$.toc"),
            "updateTime": .string("$.updatedAt")
        ]),
        "ruleToc": .object([
            "chapterList": .string("$.chapters[*]"),
            "chapterName": .string("$.title"),
            "chapterUrl": .string("$.url")
        ]),
        "ruleContent": .object([
            "callBackJs": .string("java.log(event + ':' + book.name)")
        ])
    ]), storageID: "search-add-source")

    let bookURL = "https://search-add.example.invalid/book/1"
    try repository.saveShelfBook(ShelfBook(
        id: "existing-search-detail-book",
        title: "Detail Search Book",
        author: "Detail Author",
        sourceID: "old-search-source",
        sourceName: "Old Search Source",
        bookURL: "https://search-add.example.invalid/old-book"
    ))
    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string("old-search-detail-book-progress"),
        "bookUrl": .string("https://search-add.example.invalid/old-book"),
        "name": .string("Detail Search Book"),
        "author": .string("Detail Author"),
        "durChapterIndex": .number(9),
        "durChapterPos": .number(77),
        "durChapterTitle": .string("Detail Chapter 2"),
        "durChapterTime": .string("2026-07-05T08:00:00Z")
    ]))
    var resolver = BookshelfSearchResultAddResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            "\(bookURL)?detail=1": SourceResponse(bodyString: """
            {"title":"Detail Search Book","author":"Detail Author","kind":"Detail Kind","cover":"https://search-add.example.invalid/cover.jpg","intro":"Detail intro","words":"456K","latest":"Detail Chapter 2","updatedAt":"2026-07-05"}
            """),
            "\(bookURL)/toc": SourceResponse(bodyString: """
            {"chapters":[
              {"title":"Detail Chapter 1","url":"https://search-add.example.invalid/chapter/1"},
              {"title":"Detail Chapter 2","url":"https://search-add.example.invalid/chapter/2"}
            ]}
            """)
        ])
    )
    let addResult = try resolver.addSearchResult(
        SourceSearchResult(
            name: "Search Row Book",
            author: "Row Author",
            kind: "Row Kind",
            coverURL: "https://search-add.example.invalid/row-cover.jpg",
            intro: "Row intro",
            wordCount: "123K",
            latestChapterTitle: "Row Chapter",
            bookURL: bookURL
        ),
        sourceID: "search-add-source",
        sourceName: "Search Add Source",
        shelfBookID: "search-result-book",
        addedAt: "2026-07-05T08:10:00Z"
    )

    try expect(addResult.book.title == "Detail Search Book", "Search result add should enrich title from detail")
    try expect(addResult.book.author == "Detail Author", "Search result add should enrich author from detail")
    try expect(addResult.book.kind == "Detail Kind", "Search result add should enrich kind from detail")
    try expect(addResult.book.coverURL == "https://search-add.example.invalid/cover.jpg", "Search result add should enrich cover")
    try expect(addResult.book.intro == "Detail intro", "Search result add should enrich intro")
    try expect(addResult.book.wordCount == "456K", "Search result add should enrich word count")
    try expect(addResult.book.latestChapterTitle == "Detail Chapter 2", "Search result add should enrich latest chapter")
    try expect(addResult.book.updatedAt == "2026-07-05", "Search result add should enrich update time")
    try expect(addResult.book.lastReadAt == "2026-07-05T08:10:00Z", "Search result add should store Android-style add time")
    try expect(addResult.savedChapterCount == 2, "Search result add should save resolved TOC")
    try expect(addResult.inheritedProgressID == bookURL, "Search result add should expose inherited progress ID")
    let callbackPlan = try expectValue(
        addResult.callbackPlan,
        "Search result add should prepare Android addBookShelf callback"
    )
    try expect(callbackPlan.event == .addBookShelf, "Search result add callback event mismatch")
    try expect(
        callbackPlan.sourceID == "https://search-add.example.invalid/source",
        "Search result add callback source ID mismatch"
    )
    try expect(callbackPlan.sourceName == "Search Add Source", "Search result add callback source name mismatch")
    try expect(
        callbackPlan.script == "java.log(event + ':' + book.name)",
        "Search result add callback script mismatch"
    )
    try expect(
        callbackPlan.book?.objectValue?["name"] == .string("Detail Search Book"),
        "Search result add callback book name mismatch"
    )
    try expect(
        callbackPlan.book?.objectValue?["author"] == .string("Detail Author"),
        "Search result add callback book author mismatch"
    )
    try expect(
        callbackPlan.book?.objectValue?["bookUrl"] == .string(bookURL),
        "Search result add callback book URL mismatch"
    )
    try expect(
        callbackPlan.book?.objectValue?["origin"] == .string("https://search-add.example.invalid/source"),
        "Search result add callback book origin mismatch"
    )
    try expect(
        addResult.trace.events.contains { $0.message == "书源回调计划:addBookShelf" },
        "Search result add should expose callback plan in trace"
    )
    try expect(
        addResult.callbackExecutionResult?.succeeded == true,
        "Search result add should execute addBookShelf callback"
    )
    try expect(
        addResult.trace.events.contains { $0.message == "书源回调执行完成:addBookShelf" && $0.state == 1000 },
        "Search result add should expose callback execution in trace"
    )

    let storedBook = try expectValue(
        try repository.shelfBooks().first { $0.id == "search-result-book" },
        "Search result added book missing"
    )
    try expect(storedBook.title == "Detail Search Book", "Search result add stored title mismatch")
    try expect(storedBook.lastReadAt == "2026-07-05T08:10:00Z", "Search result add stored last read time mismatch")
    let differentSourceExisting = try expectValue(
        try repository.shelfBooks().first { $0.id == "existing-search-detail-book" },
        "Search result add should keep same-title book from a different source"
    )
    try expect(
        differentSourceExisting.sourceID == "old-search-source",
        "Search result add should not treat different-source same-title book as the same shelf entry"
    )
    let storedChapters = try repository.shelfBookChapters(bookID: "search-result-book", sourceID: "https://search-add.example.invalid/source")
    try expect(
        storedChapters.map(\.chapterTitle) == ["Detail Chapter 1", "Detail Chapter 2"],
        "Search result add stored chapter titles mismatch"
    )

    let keepBothSourceURL = "https://keep-both-search.example.invalid/source"
    let keepBothDuplicateID = "\(keepBothSourceURL)#import-copy-2"
    let keepBothSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Keep Both Search Source"),
        "bookSourceUrl": .string(keepBothSourceURL),
        "enabled": .bool(true)
    ])
    _ = try repository.saveBookSource(keepBothSource)
    _ = try repository.saveBookSource(keepBothSource, storageID: keepBothDuplicateID)
    var keepBothResolver = BookshelfSearchResultAddResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [:])
    )
    let keepBothBookURL = "https://keep-both-search.example.invalid/book/1"
    let keepBothResult = try keepBothResolver.addSearchResult(
        SourceSearchResult(
            name: "Keep Both Search Book",
            author: "Keep Both Author",
            bookURL: keepBothBookURL
        ),
        sourceID: keepBothDuplicateID,
        sourceName: "Keep Both Search Source",
        shelfBookID: "keep-both-search-book",
        addedAt: "2026-07-05T08:11:00Z"
    )
    try expect(
        keepBothResult.book.sourceID == keepBothDuplicateID,
        "Search result add should preserve keep-both duplicate storage source ID"
    )
    let keepBothStoredBook = try expectValue(
        try repository.shelfBooks().first { $0.id == "keep-both-search-book" },
        "Search result keep-both duplicate book missing"
    )
    try expect(
        keepBothStoredBook.sourceID == keepBothDuplicateID,
        "Search result keep-both duplicate source ID should persist"
    )
    try MainActor.assumeIsolated {
        let viewModel = BookshelfManagementViewModel(repository: repository)
        try viewModel.load()
        try expect(
            viewModel.containsSearchOrigin(
                title: "Keep Both Search Book",
                author: "Keep Both Author",
                bookURL: keepBothBookURL,
                sourceID: keepBothDuplicateID
            ),
            "Bookshelf search containment should match keep-both duplicate origin"
        )
        try expect(
            !viewModel.containsSearchOrigin(
                title: "Keep Both Search Book",
                author: "Keep Both Author",
                bookURL: keepBothBookURL,
                sourceID: keepBothSourceURL
            ),
            "Bookshelf search containment should not mark canonical keep-both sibling as added"
        )
    }

    let migratedSearchProgress = try expectValue(
        try repository.readerProgressRecords().first { $0.id == bookURL },
        "Search result add migrated progress missing"
    )
    try expect(migratedSearchProgress.chapterIndex == 1, "Search result add should remap inherited progress chapter")
    try expect(migratedSearchProgress.chapterTitle == "Detail Chapter 2", "Search result add should remap inherited progress title")
    try expect(migratedSearchProgress.chapterPosition == 77, "Search result add should preserve inherited progress position")
    try expect(
        addResult.trace.events.contains { $0.message == "◇继承阅读进度:Detail Chapter 2" },
        "Search result add should trace inherited progress remap"
    )
    try expect(
        resolver.pipeline.transport.capturedRequests.map(\.url) == [
            "\(bookURL)?detail=1",
            "\(bookURL)/toc"
        ],
        "Search result add should request detail before TOC"
    )
    try expect(
        addResult.trace.events.contains { $0.message == "︽详情页解析完成" },
        "Search result add should expose detail trace"
    )
    try expect(
        addResult.trace.events.contains { $0.message == "︽目录页解析完成" },
        "Search result add should expose TOC trace"
    )
    try expect(
        addResult.trace.events.contains { $0.message == "⇒开始加入书架:Search Row Book" },
        "Search result add should expose add-to-shelf start trace"
    )
    try expect(
        addResult.trace.events.contains { $0.message == "◇已保存目录:2章" },
        "Search result add should expose saved TOC count trace"
    )
    try expect(
        addResult.trace.events.contains { $0.message == "└加入书架完成:Detail Search Book" && $0.state == 1000 },
        "Search result add should expose add-to-shelf completion trace"
    )

    let cachedBookURL = "https://search-add.example.invalid/book/cached"
    var cachedResolver = BookshelfSearchResultAddResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [:])
    )
    let cachedAddResult = try cachedResolver.addSearchResult(
        SourceSearchResult(
            name: "Cached Row Book",
            author: "Cached Row Author",
            bookURL: cachedBookURL,
            tocURL: cachedBookURL,
            infoHTML: """
            {"title":"Cached Detail Book","author":"Cached Detail Author","kind":"Cached Kind","toc":"\(cachedBookURL)"}
            """,
            tocHTML: """
            {"chapters":[{"title":"Cached Chapter","url":"https://search-add.example.invalid/chapter/cached"}]}
            """
        ),
        sourceID: "search-add-source",
        sourceName: "Search Add Source",
        shelfBookID: "search-result-cached-book",
        addedAt: "2026-07-05T08:15:00Z"
    )
    try expect(cachedAddResult.book.title == "Cached Detail Book", "Search result add should parse cached infoHtml")
    try expect(cachedAddResult.book.author == "Cached Detail Author", "Search result add should parse cached infoHtml author")
    try expect(cachedAddResult.savedChapterCount == 1, "Search result add should parse cached tocHtml")
    try expect(
        cachedResolver.pipeline.transport.capturedRequests.isEmpty,
        "Search result add should not request network when infoHtml and tocHtml are cached"
    )
    try expect(
        cachedAddResult.trace.events.contains { $0.message == "≡使用缓存原文:\(cachedBookURL)" && $0.state == nil },
        "Search result add should trace cached source HTML usage"
    )
    let cachedChapters = try repository.shelfBookChapters(
        bookID: "search-result-cached-book",
        sourceID: "https://search-add.example.invalid/source"
    )
    try expect(
        cachedChapters.map(\.chapterTitle) == ["Cached Chapter"],
        "Search result add should persist cached tocHtml chapters"
    )

    _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
        "bookSourceName": .string("Search Add Toc Source"),
        "bookSourceUrl": .string("https://search-add-toc.example.invalid/source"),
        "enabled": .bool(true),
        "tocUrl": .string("{{tocUrl}}"),
        "ruleToc": .object([
            "chapterList": .string("$.chapters[*]"),
            "chapterName": .string("$.title"),
            "chapterUrl": .string("$.url")
        ])
    ]), storageID: "search-add-toc-source")
    let tocOnlyBookURL = "https://search-add-toc.example.invalid/book/1"
    let tocOnlyTOCURL = "https://search-add-toc.example.invalid/book/1/toc-from-search"
    var tocOnlyResolver = BookshelfSearchResultAddResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            tocOnlyTOCURL: SourceResponse(bodyString: """
            {"chapters":[{"title":"TOC Only Chapter","url":"https://search-add-toc.example.invalid/chapter/1"}]}
            """)
        ])
    )
    let tocOnlyAddResult = try tocOnlyResolver.addSearchResult(
        SourceSearchResult(
            name: "TOC Only Search Book",
            author: "TOC Author",
            bookURL: tocOnlyBookURL,
            tocURL: tocOnlyTOCURL
        ),
        sourceID: "search-add-toc-source",
        sourceName: "Search Add Toc Source",
        shelfBookID: "search-result-toc-book",
        addedAt: "2026-07-05T08:20:00Z"
    )
    try expect(tocOnlyAddResult.savedChapterCount == 1, "Search result add should save TOC from search tocUrl")
    try expect(
        tocOnlyResolver.pipeline.transport.capturedRequests.map(\.url) == [tocOnlyTOCURL],
        "Search result add should use search tocUrl without requesting detail: \(tocOnlyResolver.pipeline.transport.capturedRequests.map(\.url))"
    )
    let tocOnlyStoredBook = try expectValue(
        try repository.shelfBooks().first { $0.id == "search-result-toc-book" },
        "Search result tocUrl added book missing"
    )
    let tocOnlyRaw = try expectValue(tocOnlyStoredBook.rawAndroidJSON?.objectValue, "Search result tocUrl raw Android JSON missing")
    try expect(tocOnlyRaw["tocUrl"] == .string(tocOnlyTOCURL), "Search result add should preserve search tocUrl in raw Android JSON")
    try expect(
        tocOnlyAddResult.trace.events.contains { $0.message == "◇详情页不可用，使用搜索结果" && $0.state == -1 },
        "Search result add should trace detail fallback when using search tocUrl"
    )

    let relativeBookURL = "https://search-add-toc.example.invalid/book/relative"
    let relativeTOCURL = "https://search-add-toc.example.invalid/book/relative/toc"
    var relativeURLResolver = BookshelfSearchResultAddResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            relativeTOCURL: SourceResponse(bodyString: """
            {"chapters":[{"title":"Relative Chapter","url":"/chapter/relative-1"}]}
            """)
        ])
    )
    let relativeURLResult = try relativeURLResolver.addSearchResult(
        SourceSearchResult(
            name: "Relative URL Search Book",
            author: "Relative Author",
            coverURL: "/cover/relative.jpg",
            bookURL: "/book/relative",
            tocURL: "/book/relative/toc"
        ),
        sourceID: "search-add-toc-source",
        sourceName: "Search Add Toc Source",
        shelfBookID: "search-result-relative-url-book",
        addedAt: "2026-07-05T08:25:00Z"
    )
    try expect(relativeURLResult.book.bookURL == relativeBookURL, "Search result add should resolve relative book URL")
    try expect(relativeURLResult.book.coverURL == "https://search-add-toc.example.invalid/cover/relative.jpg", "Search result add should resolve relative cover URL")
    let relativeURLStored = try expectValue(
        try repository.shelfBooks().first { $0.id == "search-result-relative-url-book" },
        "Search result relative URL added book missing"
    )
    try expect(relativeURLStored.bookURL == relativeBookURL, "Search result add should store resolved relative book URL")
    let relativeURLRaw = try expectValue(relativeURLStored.rawAndroidJSON?.objectValue, "Search result relative URL raw Android JSON missing")
    try expect(relativeURLRaw["bookUrl"] == .string(relativeBookURL), "Search result add should sync resolved book URL to raw Android JSON")
    try expect(relativeURLRaw["tocUrl"] == .string(relativeTOCURL), "Search result add should sync resolved toc URL to raw Android JSON")
    try expect(
        relativeURLResolver.pipeline.transport.capturedRequests.map(\.url) == [relativeTOCURL],
        "Search result add should request resolved relative tocUrl"
    )
    let relativeURLChapters = try repository.shelfBookChapters(
        bookID: "search-result-relative-url-book",
        sourceID: "https://search-add-toc.example.invalid/source"
    )
    try expect(
        relativeURLChapters.map(\.sourceChapter.url) == ["https://search-add-toc.example.invalid/chapter/relative-1"],
        "Search result add should save chapters resolved from relative TOC"
    )
    try expect(
        relativeURLResult.trace.events.contains { $0.message == "◇修正书籍链接:\(relativeBookURL)" },
        "Search result add should trace relative book URL repair"
    )

    var refreshResolver = BookshelfSearchResultAddResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            "\(bookURL)?detail=1": SourceResponse(bodyString: """
            {"title":"Detail Search Book","author":"Detail Author","kind":"Detail Kind","cover":"https://search-add.example.invalid/cover.jpg","intro":"Detail intro refreshed","words":"789K","latest":"Detail Chapter 3","updatedAt":"2026-07-06"}
            """),
            "\(bookURL)/toc": SourceResponse(bodyString: """
            {"chapters":[
              {"title":"Detail Chapter 3","url":"https://search-add.example.invalid/chapter/3"}
            ]}
            """)
        ])
    )
    let refreshedAddResult = try refreshResolver.addSearchResult(
        SourceSearchResult(
            name: "Search Row Book",
            author: "Row Author",
            bookURL: bookURL
        ),
        sourceID: "search-add-source",
        sourceName: "Search Add Source",
        shelfBookID: "search-result-book"
    )
    try expect(refreshedAddResult.savedChapterCount == 1, "Search result repeated add should save refreshed TOC")
    try expect(refreshedAddResult.callbackPlan == nil, "Search result repeated add should not fire addBookShelf callback")
    try expect(
        !refreshedAddResult.trace.events.contains { $0.message == "书源回调计划:addBookShelf" },
        "Search result repeated add should not trace addBookShelf callback"
    )
    let refreshedStoredBook = try expectValue(
        try repository.shelfBooks().first { $0.id == "search-result-book" },
        "Search result refreshed book missing"
    )
    try expect(refreshedStoredBook.latestChapterTitle == "Detail Chapter 3", "Search result repeated add should update latest chapter")
    let refreshedChapters = try repository.shelfBookChapters(
        bookID: "search-result-book",
        sourceID: "https://search-add.example.invalid/source"
    )
    try expect(
        refreshedChapters.map(\.chapterTitle) == ["Detail Chapter 3"],
        "Search result repeated add should replace stale TOC for the same source"
    )

    try repository.saveShelfBook(ShelfBook(
        id: "same-source-existing-book",
        title: "Corrected Existing Book",
        author: "Correct Author",
        sourceID: "https://search-add.example.invalid/source",
        sourceName: "Search Add Source",
        bookURL: "https://search-add.example.invalid/book/corrected-old",
        customCoverURL: "https://search-add.example.invalid/custom-cover.jpg",
        customTag: "Keep Corrected Tag",
        customOrder: 7,
        lastReadAt: "2026-07-05T07:55:00Z"
    ))
    let correctedURL = "https://search-add.example.invalid/book/corrected-new"
    var correctedResolver = BookshelfSearchResultAddResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            "\(correctedURL)?detail=1": SourceResponse(bodyString: """
            {"title":"Corrected Existing Book","author":"Correct Author","kind":"Corrected Kind","latest":"Corrected Chapter"}
            """),
            "\(correctedURL)/toc": SourceResponse(bodyString: """
            {"chapters":[{"title":"Corrected Chapter","url":"https://search-add.example.invalid/chapter/corrected"}]}
            """)
        ])
    )
    let correctedResult = try correctedResolver.addSearchResult(
        SourceSearchResult(
            name: "Uncorrected Row Book",
            author: "Row Author",
            bookURL: correctedURL
        ),
        sourceID: "search-add-source",
        sourceName: "Search Add Source",
        shelfBookID: "corrected-search-result-book",
        addedAt: "2026-07-05T08:30:00Z"
    )
    try expect(
        correctedResult.book.id == "same-source-existing-book",
        "Search result add should update existing same-source book after detail correction"
    )
    try expect(
        correctedResult.callbackPlan == nil,
        "Search result add should not fire addBookShelf when detail correction hits an existing shelf book"
    )
    let correctedStored = try expectValue(
        try repository.shelfBooks().first { $0.id == "same-source-existing-book" },
        "Search result add corrected existing book missing"
    )
    try expect(correctedStored.bookURL == correctedURL, "Search result add should update existing same-source book URL")
    try expect(correctedStored.customTag == "Keep Corrected Tag", "Search result add should preserve same-source custom tag")
    try expect(
        correctedStored.customCoverURL == "https://search-add.example.invalid/custom-cover.jpg",
        "Search result add should preserve same-source custom cover"
    )
    try expect(correctedStored.customOrder == 7, "Search result add should preserve same-source custom order")
    try expect(
        correctedStored.lastReadAt == "2026-07-05T07:55:00Z",
        "Search result add should preserve same-source last read time"
    )
    let correctedDuplicate = try repository.shelfBooks().first { $0.id == "corrected-search-result-book" }
    try expect(
        correctedDuplicate == nil,
        "Search result add should not create a duplicate when detail correction hits same-source shelf book"
    )
    let correctedChapters = try repository.shelfBookChapters(
        bookID: "same-source-existing-book",
        sourceID: "https://search-add.example.invalid/source"
    )
    try expect(
        correctedChapters.map(\.chapterTitle) == ["Corrected Chapter"],
        "Search result add should refresh TOC for detail-corrected same-source book"
    )
    try expect(
        correctedResult.trace.events.contains { $0.message == "◇详情页命中书架:Corrected Existing Book" },
        "Search result add should trace same-source shelf hit after detail correction"
    )

    let fallbackURL = "https://search-add.example.invalid/book/fallback"
    var fallbackResolver = BookshelfSearchResultAddResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [:])
    )
    let fallbackResult = try fallbackResolver.addSearchResult(
        SourceSearchResult(
            name: "Fallback Search Book",
            author: "Fallback Author",
            kind: "Fallback Kind",
            coverURL: "https://search-add.example.invalid/fallback-row-cover.jpg",
            intro: "Fallback row intro",
            wordCount: "99K",
            latestChapterTitle: "Fallback Row Chapter",
            bookURL: fallbackURL
        ),
        sourceID: "search-add-source",
        sourceName: "Search Add Source",
        shelfBookID: "fallback-search-result-book"
    )
    try expect(fallbackResult.book.title == "Fallback Search Book", "Search result add fallback title mismatch")
    try expect(fallbackResult.savedChapterCount == 0, "Search result add fallback should not save failed TOC")
    let fallbackStored = try expectValue(
        try repository.shelfBooks().first { $0.id == "fallback-search-result-book" },
        "Search result fallback book missing"
    )
    try expect(fallbackStored.intro == "Fallback row intro", "Search result add fallback intro mismatch")
    try expect(
        fallbackResolver.pipeline.transport.capturedRequests.map(\.url) == [
            "\(fallbackURL)?detail=1",
            "\(fallbackURL)/toc"
        ],
        "Search result add fallback should still try detail and TOC"
    )
    try expect(
        fallbackResult.trace.events.contains { $0.message == "◇详情页不可用，使用搜索结果" && $0.state == -1 },
        "Search result add fallback should expose detail fallback trace"
    )
    try expect(
        fallbackResult.trace.events.contains { $0.message == "◇目录为空，暂未保存章节" && $0.state == -1 },
        "Search result add fallback should expose empty TOC trace"
    )
    try expect(
        fallbackResult.trace.events.contains { $0.message == "└加入书架完成:Fallback Search Book" && $0.state == 1000 },
        "Search result add fallback should still expose completion trace"
    )

    let noTOCProgressURL = "https://search-add.example.invalid/book/no-toc-progress"
    try repository.saveShelfBook(ShelfBook(
        id: "no-toc-progress-old-book",
        title: "No TOC Progress Book",
        author: "No TOC Author",
        sourceID: "old-no-toc-source",
        sourceName: "Old No TOC Source",
        bookURL: "https://search-add.example.invalid/book/no-toc-progress-old"
    ))
    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string("no-toc-progress-old-progress"),
        "bookUrl": .string("https://search-add.example.invalid/book/no-toc-progress-old"),
        "name": .string("No TOC Progress Book"),
        "author": .string("No TOC Author"),
        "durChapterIndex": .number(4),
        "durChapterPos": .number(55),
        "durChapterTitle": .string("No TOC Chapter 5"),
        "durChapterTime": .string("2026-07-05T08:40:00Z")
    ]))
    var noTOCProgressResolver = BookshelfSearchResultAddResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [:])
    )
    let noTOCProgressResult = try noTOCProgressResolver.addSearchResult(
        SourceSearchResult(
            name: "No TOC Progress Book",
            author: "No TOC Author",
            bookURL: noTOCProgressURL
        ),
        sourceID: "search-add-source",
        sourceName: "Search Add Source",
        shelfBookID: "no-toc-progress-new-book"
    )
    try expect(noTOCProgressResult.savedChapterCount == 0, "Search result add should allow progress inheritance without TOC")
    try expect(
        noTOCProgressResult.inheritedProgressID == noTOCProgressURL,
        "Search result add should expose direct inherited progress ID when TOC is unavailable"
    )
    let noTOCProgress = try expectValue(
        try repository.readerProgressRecords().first { $0.id == noTOCProgressURL },
        "Search result add direct inherited progress missing"
    )
    try expect(noTOCProgress.chapterIndex == 4, "Search result add direct inherited progress chapter mismatch")
    try expect(noTOCProgress.chapterPosition == 55, "Search result add direct inherited progress position mismatch")
    try expect(noTOCProgress.chapterTitle == "No TOC Chapter 5", "Search result add direct inherited progress title mismatch")
    let noTOCOldBookStillExists = try repository.shelfBooks().contains { $0.id == "no-toc-progress-old-book" }
    try expect(
        noTOCOldBookStillExists,
        "Search result add should keep different-source same-title book while inheriting progress"
    )
    try expect(
        noTOCProgressResult.trace.events.contains { $0.message == "◇继承阅读进度:No TOC Chapter 5" },
        "Search result add should trace direct inherited progress"
    )

    let sharedDefaultIDURL = "https://search-add.example.invalid/book/shared-default-id"
    var defaultIDResolver = BookshelfSearchResultAddResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [:])
    )
    let firstDefaultIDResult = try defaultIDResolver.addSearchResult(
        SourceSearchResult(
            name: "Shared Default ID Book",
            author: "Shared Default Author",
            bookURL: sharedDefaultIDURL
        ),
        sourceID: "default-id-source-a",
        sourceName: "Default ID Source A",
        addedAt: "2026-07-05T08:20:00Z"
    )
    let secondDefaultIDResult = try defaultIDResolver.addSearchResult(
        SourceSearchResult(
            name: "Shared Default ID Book",
            author: "Shared Default Author",
            bookURL: sharedDefaultIDURL
        ),
        sourceID: "default-id-source-b",
        sourceName: "Default ID Source B",
        addedAt: "2026-07-05T08:21:00Z"
    )
    try expect(
        firstDefaultIDResult.book.id == secondDefaultIDResult.book.id,
        "Search result default shelf ID should be stable across sources for the same book URL"
    )
    try expect(
        firstDefaultIDResult.book.id == ["source-search", sharedDefaultIDURL].joined(separator: "\u{1F}"),
        "Search result default shelf ID should match Android bookUrl primary identity"
    )
    let sharedDefaultIDBooks = try repository.shelfBooks()
        .filter { $0.bookURL == sharedDefaultIDURL }
    try expect(
        sharedDefaultIDBooks.count == 1,
        "Search result repeated default ID add should keep one shelf book for the same book URL"
    )
    try expect(
        firstDefaultIDResult.trace.events.contains { $0.message == "◇未找到书源，使用搜索结果" && $0.state == -1 },
        "Search result add without a source record should expose source fallback trace"
    )

    let sameURLReturnURL = "https://search-add.example.invalid/book/same-url-return"
    try repository.saveShelfBook(ShelfBook(
        id: "same-url-return-old-book",
        title: "Same URL Old Book",
        author: "Same URL Old Author",
        sourceID: "same-url-old-source",
        sourceName: "Same URL Old Source",
        bookURL: sameURLReturnURL,
        customIntro: "Keep same URL custom intro",
        customTag: "Keep same URL tag",
        isPinned: true,
        lastReadAt: "2026-07-05T08:22:00Z"
    ))
    var sameURLReturnResolver = BookshelfSearchResultAddResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [:])
    )
    let sameURLReturnResult = try sameURLReturnResolver.addSearchResult(
        SourceSearchResult(
            name: "Same URL New Book",
            author: "Same URL New Author",
            bookURL: sameURLReturnURL
        ),
        sourceID: "search-add-source",
        sourceName: "Search Add Source",
        shelfBookID: "same-url-return-new-book",
        addedAt: "2026-07-05T08:23:00Z"
    )
    try expect(
        sameURLReturnResult.book.id == "same-url-return-new-book",
        "Search result add should return final same-URL replacement id"
    )
    try expect(
        sameURLReturnResult.book.customIntro == "Keep same URL custom intro",
        "Search result add should return stored same-URL custom intro"
    )
    try expect(
        sameURLReturnResult.book.customTag == "Keep same URL tag",
        "Search result add should return stored same-URL custom tag"
    )
    try expect(sameURLReturnResult.book.isPinned, "Search result add should return stored same-URL pinned state")
    try expect(
        sameURLReturnResult.book.lastReadAt == "2026-07-05T08:22:00Z",
        "Search result add should return stored same-URL last read time"
    )
    let sameURLReturnStored = try expectValue(
        try repository.shelfBooks().first { $0.id == "same-url-return-new-book" },
        "Search result same-URL returned book missing from storage"
    )
    try expect(
        sameURLReturnStored.customIntro == sameURLReturnResult.book.customIntro
            && sameURLReturnStored.customTag == sameURLReturnResult.book.customTag
            && sameURLReturnStored.isPinned == sameURLReturnResult.book.isPinned
            && sameURLReturnStored.lastReadAt == sameURLReturnResult.book.lastReadAt,
        "Search result add return value should match persisted same-URL replacement state"
    )

    var missingURLResolver = BookshelfSearchResultAddResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [:])
    )
    do {
        _ = try missingURLResolver.addSearchResult(
            SourceSearchResult(name: "Missing URL Book"),
            sourceID: "search-add-source",
            shelfBookID: "missing-url-search-result-book"
        )
        throw SmokeTestError.failed("Search result add missing URL should fail")
    } catch BookshelfSearchResultAddError.missingBookURL {
    }
}

func testBookshelfSavedChapterContentResolver() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let sourceURL = "https://saved-chapter.example.invalid/source"
    let bookID = "saved-chapter-book"
    let chapterOneURL = "https://saved-chapter.example.invalid/chapter/1"
    let chapterTwoURL = "https://saved-chapter.example.invalid/chapter/2"
    let relativeChapterURL = "chapter/relative-3"
    let relativeChapterBaseURL = "https://saved-chapter.example.invalid/book/1/toc/"
    let resolvedRelativeChapterURL = "https://saved-chapter.example.invalid/book/1/toc/chapter/relative-3"
    let source = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Saved Chapter Source"),
        "bookSourceUrl": .string(sourceURL),
        "enabled": .bool(true),
        "contentUrl": .string("{chapterUrl}"),
        "ruleContent": .object([
            "content": .string("$.text")
        ])
    ])
    _ = try repository.saveBookSource(source)
    let book = ShelfBook(
        id: bookID,
        title: "Saved Chapter Book",
        author: "Saved Author",
        sourceID: sourceURL,
        sourceName: "Saved Chapter Source",
        bookURL: "https://saved-chapter.example.invalid/book/1"
    )
    try repository.saveShelfBook(book)
    _ = try repository.saveShelfBookChapters(
        [
            SourceChapter(title: "Saved Chapter 1", url: chapterOneURL, order: 0),
            SourceChapter(title: "Saved Chapter 2", url: chapterTwoURL, order: 1),
            SourceChapter(
                title: "Saved Relative Chapter",
                url: relativeChapterURL,
                order: 2,
                baseURL: relativeChapterBaseURL
            )
        ],
        bookID: bookID,
        sourceID: sourceURL,
        cachedAt: "2026-07-05T00:00:00Z"
    )
    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string("saved-chapter-progress"),
        "name": .string("Saved Chapter Book"),
        "author": .string("Saved Author"),
        "durChapterIndex": .number(1),
        "durChapterTitle": .string("Saved Chapter 2"),
        "durChapterPos": .number(12),
        "durChapterTime": .string("2026-07-05T01:00:00Z")
    ]))

    var resolver = BookshelfSavedChapterContentResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            chapterTwoURL: SourceResponse(bodyString: #"{"text":"Saved chapter two content"}"#)
        ])
    )
    let result = try expectValue(
        try resolver.loadCurrentChapterContent(
            book: book,
            source: source,
            sourceID: sourceURL,
            cachedAt: "2026-07-05T02:00:00Z"
        ),
        "Saved chapter content resolver should load content from stored TOC"
    )

    try expect(result.chapter.title == "Saved Chapter 2", "Saved chapter resolver should select progress chapter")
    try expect(result.content.text == "Saved chapter two content", "Saved chapter resolver content mismatch")
    try expect(
        resolver.pipeline.transport.capturedRequests.map(\.url) == [chapterTwoURL],
        "Saved chapter resolver should request only saved chapter content"
    )
    try expect(
        result.trace.events.contains { $0.message == "◇使用已保存目录:Saved Chapter 2" },
        "Saved chapter resolver should trace saved TOC usage"
    )
    let cached = try expectValue(
        try repository.cachedChapter(bookID: bookID, chapterURL: chapterTwoURL),
        "Saved chapter resolver should persist cached content"
    )
    try expect(cached.text == "Saved chapter two content", "Saved chapter resolver cached text mismatch")
    try expect(cached.cachedAt == "2026-07-05T02:00:00Z", "Saved chapter resolver cached timestamp mismatch")

    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string("saved-relative-chapter-progress"),
        "name": .string("Saved Chapter Book"),
        "author": .string("Saved Author"),
        "durChapterIndex": .number(2),
        "durChapterTitle": .string("Saved Relative Chapter"),
        "durChapterPos": .number(20),
        "durChapterTime": .string("2026-07-05T03:00:00Z")
    ]))
    var relativeResolver = BookshelfSavedChapterContentResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            resolvedRelativeChapterURL: SourceResponse(bodyString: #"{"text":"Saved relative chapter content"}"#)
        ])
    )
    let relativeResult = try expectValue(
        try relativeResolver.loadCurrentChapterContent(
            book: book,
            source: source,
            sourceID: sourceURL,
            cachedAt: "2026-07-05T04:00:00Z"
        ),
        "Saved chapter content resolver should load relative chapters through baseURL"
    )
    try expect(
        relativeResult.chapter.url == relativeChapterURL
            && relativeResult.chapter.baseURL == relativeChapterBaseURL,
        "Saved chapter resolver should preserve stored relative chapter and base URL"
    )
    try expect(
        relativeResolver.pipeline.transport.capturedRequests.map(\.url) == [resolvedRelativeChapterURL],
        "Saved chapter resolver should resolve relative chapter URL against stored baseURL"
    )
    try expect(
        relativeResult.content.text == "Saved relative chapter content",
        "Saved chapter resolver relative content mismatch"
    )
}

func testBookshelfBookURLRepairResolver() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
        "bookSourceName": .string("Repair Search Source"),
        "bookSourceUrl": .string("http://repair.example.invalid##@tag"),
        "enabled": .bool(true),
        "searchUrl": .string("/search?keyword={{key}}"),
        "ruleSearch": .object([
            "bookList": .string("$.data[*]"),
            "name": .string("$.novelName"),
            "author": .string("$.authorName"),
            "bookUrl": .string("/novel/{{$.novelId}}?isSearch=1"),
            "lastChapter": .string("$.lastChapter")
        ])
    ]), storageID: "repair-source")

    let brokenBook = ShelfBook(
        id: "broken-url-book",
        title: "剑来",
        author: "烽火戏诸侯",
        sourceID: "http://repair.example.invalid##@tag",
        sourceName: "Repair Search Source",
        bookURL: "/novel/{{$.novelId}}?isSearch=1",
        customIntro: "Keep custom intro",
        isPinned: true,
        customOrder: 9,
        latestChapterTitle: "旧章节"
    )
    try repository.saveShelfBook(brokenBook)

    var resolver = BookshelfBookURLRepairResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            "http://repair.example.invalid/search?keyword=%E5%89%91%E6%9D%A5": SourceResponse(bodyString: """
            {"data":[{"novelName":"剑来","authorName":"烽火戏诸侯","novelId":42,"lastChapter":"新章节"}]}
            """)
        ])
    )
    let repair = try expectValue(
        try resolver.repairIfNeeded(brokenBook),
        "Bookshelf URL repair should resolve broken template URL"
    )

    try expect(
        repair.book.bookURL == "http://repair.example.invalid/novel/42?isSearch=1",
        "Bookshelf URL repair resolved URL mismatch"
    )
    try expect(repair.book.customIntro == "Keep custom intro", "Bookshelf URL repair should preserve custom intro")
    try expect(repair.book.isPinned, "Bookshelf URL repair should preserve pinned state")
    try expect(repair.book.customOrder == 9, "Bookshelf URL repair should preserve order")
    try expect(repair.book.latestChapterTitle == "新章节", "Bookshelf URL repair should refresh latest chapter from search")
    let stored = try expectValue(
        try repository.shelfBooks().first { $0.id == "broken-url-book" },
        "Bookshelf URL repair should persist repaired book"
    )
    try expect(stored.bookURL == repair.book.bookURL, "Bookshelf URL repair stored URL mismatch")
    try expect(
        resolver.pipeline.transport.capturedRequests.map(\.url) == [
            "http://repair.example.invalid/search?keyword=%E5%89%91%E6%9D%A5"
        ],
        "Bookshelf URL repair should re-search the original source once"
    )
    try expect(
        repair.trace.events.contains { $0.message == "︽搜索页解析完成" },
        "Bookshelf URL repair should expose search trace"
    )
    try expect(
        BookshelfBookURLRepairResolver<MockSourceTransport>.needsRepair("javascript:void(0)"),
        "Bookshelf URL repair should flag JavaScript placeholder URLs"
    )
    try expect(
        BookshelfBookURLRepairResolver<MockSourceTransport>.needsRepair("ftp://repair.example.invalid/book"),
        "Bookshelf URL repair should flag unsupported network schemes"
    )
    try expect(
        !BookshelfBookURLRepairResolver<MockSourceTransport>.needsRepair("file:///tmp/local.txt"),
        "Bookshelf URL repair should not intercept local file books"
    )
    try expect(
        !BookshelfBookURLRepairResolver<MockSourceTransport>.needsRepair("local://txt/1"),
        "Bookshelf URL repair should not intercept local scheme books"
    )

    let unsupportedURLBook = ShelfBook(
        id: "unsupported-url-book",
        title: "占位链接书籍",
        author: "占位作者",
        sourceID: "http://repair.example.invalid##@tag",
        sourceName: "Repair Search Source",
        bookURL: "javascript:void(0)",
        customIntro: "Keep unsupported custom intro",
        isPinned: true,
        customOrder: 8,
        latestChapterTitle: "占位旧章节"
    )
    try repository.saveShelfBook(unsupportedURLBook)
    var unsupportedResolver = BookshelfBookURLRepairResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            "http://repair.example.invalid/search?keyword=%E5%8D%A0%E4%BD%8D%E9%93%BE%E6%8E%A5%E4%B9%A6%E7%B1%8D": SourceResponse(bodyString: """
            {"data":[{"novelName":"占位链接书籍","authorName":"占位作者","novelId":43,"lastChapter":"占位新章节"}]}
            """)
        ])
    )
    let unsupportedRepair = try expectValue(
        try unsupportedResolver.repairIfNeeded(unsupportedURLBook),
        "Bookshelf URL repair should search-recover unsupported placeholder URLs"
    )
    try expect(
        unsupportedRepair.book.bookURL == "http://repair.example.invalid/novel/43?isSearch=1",
        "Bookshelf URL repair unsupported URL result mismatch"
    )
    try expect(
        unsupportedRepair.book.latestChapterTitle == "占位新章节",
        "Bookshelf URL repair unsupported URL latest chapter mismatch"
    )
    try expect(
        unsupportedResolver.pipeline.transport.capturedRequests.map(\.url) == [
            "http://repair.example.invalid/search?keyword=%E5%8D%A0%E4%BD%8D%E9%93%BE%E6%8E%A5%E4%B9%A6%E7%B1%8D"
        ],
        "Bookshelf URL repair unsupported URL should re-search source once"
    )

    let failingRepairBook = ShelfBook(
        id: "failing-repair-book",
        title: "修复失败书籍",
        sourceID: "http://repair.example.invalid##@tag",
        sourceName: "Repair Search Source",
        bookURL: "about:blank"
    )
    var failingRepairResolver = BookshelfBookURLRepairResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [:])
    )
    let failingRepair = try expectValue(
        try failingRepairResolver.repairIfNeeded(failingRepairBook),
        "Bookshelf URL repair should return trace instead of throwing when search repair fails"
    )
    try expect(
        failingRepair.book.bookURL == "about:blank",
        "Bookshelf URL repair failed search should preserve original book URL for later fallbacks"
    )
    try expect(
        failingRepair.trace.events.contains { $0.message.hasPrefix("◇书籍链接修复失败:") && $0.state == -1 },
        "Bookshelf URL repair failed search should trace repair failure"
    )

    let relativeBook = ShelfBook(
        id: "relative-url-book",
        title: "相对链接书籍",
        sourceID: "http://repair.example.invalid##@tag",
        sourceName: "Repair Search Source",
        bookURL: "/book/relative",
        customIntro: "Keep relative custom intro",
        isPinned: true,
        customOrder: 7
    )
    try repository.saveShelfBook(relativeBook)
    var relativeResolver = BookshelfBookURLRepairResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [:])
    )
    let relativeRepair = try expectValue(
        try relativeResolver.repairIfNeeded(relativeBook),
        "Bookshelf URL repair should normalize relative book URL"
    )
    try expect(
        relativeRepair.book.bookURL == "http://repair.example.invalid/book/relative",
        "Bookshelf URL repair relative URL mismatch"
    )
    try expect(relativeRepair.book.customIntro == "Keep relative custom intro", "Bookshelf URL repair should preserve relative custom intro")
    try expect(relativeRepair.book.isPinned, "Bookshelf URL repair should preserve relative pinned state")
    try expect(relativeRepair.book.customOrder == 7, "Bookshelf URL repair should preserve relative order")
    try expect(
        relativeResolver.pipeline.transport.capturedRequests.isEmpty,
        "Bookshelf URL repair should not search when normalizing relative URL"
    )
    try expect(
        relativeRepair.trace.events.contains { $0.message == "◇修复书籍相对链接" },
        "Bookshelf URL repair should trace relative URL repair"
    )

    _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
        "bookSourceName": .string("Repair Inline Option Source"),
        "bookSourceUrl": .string("https://repair-option.example.invalid/source"),
        "enabled": .bool(false)
    ]), storageID: "repair-option-source")
    let inlineOptionBook = ShelfBook(
        id: "inline-option-book",
        title: "内联选项书籍",
        sourceID: "wrong-inline-source",
        sourceName: "Wrong Inline Source",
        bookURL: #"https://inline-option.example.invalid/book/1, {"origin":"https://repair-option.example.invalid/source"}"#,
        customIntro: "Keep inline custom intro",
        isPinned: true,
        customOrder: 5
    )
    try repository.saveShelfBook(inlineOptionBook)
    var inlineOptionResolver = BookshelfBookURLRepairResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [:])
    )
    let inlineOptionRepair = try expectValue(
        try inlineOptionResolver.repairIfNeeded(inlineOptionBook),
        "Bookshelf URL repair should strip Android inline URL option"
    )
    try expect(
        inlineOptionRepair.book.bookURL == "https://inline-option.example.invalid/book/1",
        "Bookshelf URL repair should store URL without Android inline option"
    )
    try expect(
        inlineOptionRepair.book.sourceID == "https://repair-option.example.invalid/source",
        "Bookshelf URL repair should prefer Android inline option origin"
    )
    try expect(
        inlineOptionRepair.book.sourceName == "Repair Inline Option Source",
        "Bookshelf URL repair should refresh source name from option origin"
    )
    try expect(inlineOptionRepair.book.customIntro == "Keep inline custom intro", "Bookshelf URL repair should preserve inline custom intro")
    try expect(inlineOptionRepair.book.isPinned, "Bookshelf URL repair should preserve inline pinned state")
    try expect(inlineOptionRepair.book.customOrder == 5, "Bookshelf URL repair should preserve inline order")
    try expect(
        inlineOptionResolver.pipeline.transport.capturedRequests.isEmpty,
        "Bookshelf URL repair should not search when stripping inline option is enough"
    )
    try expect(
        inlineOptionRepair.trace.events.contains { $0.message == "◇修复书籍链接内联选项" },
        "Bookshelf URL repair should trace inline option repair"
    )
    let storedInlineOptionBook = try expectValue(
        try repository.shelfBooks().first { $0.id == "inline-option-book" },
        "Bookshelf URL repair should persist inline option book"
    )
    try expect(
        storedInlineOptionBook.bookURL == "https://inline-option.example.invalid/book/1",
        "Bookshelf URL repair should persist stripped inline option URL"
    )
}

func testBookUpdateQueueAndLogs() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    try repository.saveShelfBooks([
        ShelfBook(id: "book-low", title: "Low Priority", latestChapterTitle: "Chapter 1"),
        ShelfBook(id: "book-high-old", title: "High Priority Old", latestChapterTitle: "Chapter 9"),
        ShelfBook(id: "book-high-new", title: "High Priority New", latestChapterTitle: "Chapter 3")
    ])

    let lowID = try repository.enqueueBookUpdate(
        bookID: "book-low",
        priority: 1,
        enqueuedAt: "2026-07-03T10:00:00Z"
    )
    let highOldID = try repository.enqueueBookUpdate(
        bookID: "book-high-old",
        priority: 10,
        enqueuedAt: "2026-07-03T09:00:00Z"
    )
    let highNewID = try repository.enqueueBookUpdate(
        bookID: "book-high-new",
        priority: 10,
        enqueuedAt: "2026-07-03T11:00:00Z"
    )

    let pending = try repository.updateQueue(status: .pending)
    try expect(
        pending.map(\.id) == [highOldID, highNewID, lowID],
        "Book update queue priority/enqueue ordering mismatch"
    )

    let claimed = try repository.claimNextBookUpdate(startedAt: "2026-07-03T12:00:00Z")
    try expect(claimed?.id == highOldID, "Book update queue claim should pick oldest high priority item")
    try expect(claimed?.status == .running, "Book update queue claim should mark item running")
    try expect(claimed?.startedAt == "2026-07-03T12:00:00Z", "Book update queue startedAt mismatch")

    try repository.finishBookUpdate(
        id: highOldID,
        status: .succeeded,
        finishedAt: "2026-07-03T12:01:00Z",
        message: "latest chapter unchanged"
    )
    try repository.finishBookUpdate(
        id: lowID,
        status: .failed,
        finishedAt: "2026-07-03T12:02:00Z",
        message: "synthetic network failure"
    )

    let succeeded = try repository.updateQueue(status: .succeeded)
    let failed = try repository.updateQueue(status: .failed)
    try expect(succeeded.map(\.id) == [highOldID], "Book update queue succeeded status mismatch")
    try expect(succeeded.first?.finishedAt == "2026-07-03T12:01:00Z", "Book update queue finish time mismatch")
    try expect(failed.map(\.id) == [lowID], "Book update queue failed status mismatch")
    try expect(failed.first?.message == "synthetic network failure", "Book update queue failure message mismatch")
    try repository.cancelBookUpdate(id: highNewID, message: "scheduler stale cancellation")
    let cancelled = try repository.updateQueue(status: .cancelled)
    try expect(cancelled.map(\.id) == [highNewID], "Book update queue cancelled status mismatch")

    try repository.saveBookUpdateLog(
        BookUpdateLog(
            id: "log-1",
            bookID: "book-high-old",
            status: .succeeded,
            oldLatestChapterTitle: "Chapter 9",
            newLatestChapterTitle: "Chapter 10",
            checkedAt: "2026-07-03T12:01:00Z",
            message: "new synthetic chapter"
        )
    )
    try repository.saveBookUpdateLog(
        BookUpdateLog(
            id: "log-2",
            bookID: "book-low",
            status: .failed,
            checkedAt: "2026-07-03T12:02:00Z",
            message: "synthetic network failure"
        )
    )

    let highLogs = try repository.bookUpdateLogs(bookID: "book-high-old")
    let allLogs = try repository.bookUpdateLogs()
    try expect(highLogs.count == 1, "Book update log book filter mismatch")
    try expect(highLogs.first?.newLatestChapterTitle == "Chapter 10", "Book update log latest chapter mismatch")
    try expect(allLogs.map(\.id) == ["log-2", "log-1"], "Book update log ordering mismatch")
}

func testBookshelfBookUpdateResolver() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
        "bookSourceName": .string("Update Source"),
        "bookSourceUrl": .string("https://book-update.example.invalid/source"),
        "enabled": .bool(true),
        "eventListener": .bool(true),
        "bookInfoUrl": .string("{bookUrl}?detail=1"),
        "tocUrl": .string("{bookUrl}/toc"),
        "ruleBookInfo": .object([
            "name": .string("$.title"),
            "author": .string("$.author"),
            "kind": .string("$.kind"),
            "coverUrl": .string("$.cover"),
            "intro": .string("$.intro"),
            "wordCount": .string("$.words"),
            "latestChapter": .string("$.latest"),
            "tocUrl": .string("$.toc"),
            "updateTime": .string("$.updatedAt")
        ]),
        "ruleToc": .object([
            "chapterList": .string("$.chapters[*]"),
            "chapterName": .string("$.title"),
            "chapterUrl": .string("$.url")
        ]),
        "ruleContent": .object([
            "callBackJs": .string("java.log(event)")
        ])
    ]), storageID: "book-update-source")

    let bookURL = "https://book-update.example.invalid/book/1"
    let sourceURL = "https://book-update.example.invalid/source"
    try repository.saveShelfBook(ShelfBook(
        id: "book-update",
        title: "Old Update Book",
        author: "Old Author",
        sourceID: sourceURL,
        sourceName: "Update Source",
        bookURL: bookURL,
        kind: "Old Kind",
        coverURL: "https://book-update.example.invalid/old-cover.jpg",
        intro: "Old intro",
        wordCount: "100K",
        customCoverURL: "https://book-update.example.invalid/custom-cover.jpg",
        customIntro: "Custom intro",
        customTag: "Pinned Tag",
        canUpdate: true,
        readConfig: .object(["pageAnim": .number(1), "theme": .string("sepia")]),
        variable: .object(["custom": .string("1"), "keep": .string("book")]),
        rawAndroidJSON: .object([
            "bookUrl": .string(bookURL),
            "origin": .string(sourceURL),
            "originName": .string("Update Source"),
            "tocUrl": .string("https://book-update.example.invalid/book/1/old-toc"),
            "type": .string("24"),
            "unknownCompatibilityField": .string("keep-update")
        ]),
        isPinned: true,
        customOrder: 9,
        latestChapterTitle: "Old Chapter",
        updatedAt: "2026-07-03T00:00:00Z",
        lastReadAt: "2026-07-04T23:59:00Z"
    ))
    _ = try repository.saveShelfBookChapters(
        [
            SourceChapter(
                title: "Fresh Chapter 1",
                url: "https://book-update.example.invalid/chapter/old-1",
                order: 0,
                wordCount: "1.2万字",
                variable: .object(["chapterToken": .string("old-token")]),
                imageURL: "https://book-update.example.invalid/title-old.jpg"
            ),
            SourceChapter(
                title: "Stale Chapter",
                url: "https://book-update.example.invalid/chapter/stale",
                order: 1
            )
        ],
        bookID: "book-update",
        sourceID: "book-update-source",
        cachedAt: "2026-07-03T00:00:00Z"
    )

    var resolver = BookshelfBookUpdateResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            "\(bookURL)?detail=1": SourceResponse(bodyString: """
            {"title":"Fresh Update Book","author":"Fresh Author","kind":"Fresh Kind","cover":"https://book-update.example.invalid/cover.jpg","intro":"Fresh intro","words":"200K","latest":"Fresh Chapter 2","toc":"/book/1/fresh-toc","updatedAt":"2026-07-05T09:00:00Z"}
            """),
            "https://book-update.example.invalid/book/1/fresh-toc": SourceResponse(bodyString: """
            {"chapters":[
              {"title":"Fresh Chapter 1","url":"https://book-update.example.invalid/chapter/1"},
              {"title":"Fresh Chapter 2","url":"https://book-update.example.invalid/chapter/2"}
            ]}
            """)
        ])
    )
    let result = try resolver.updateBook(
        try expectValue(try repository.shelfBooks().first { $0.id == "book-update" }, "Book update seed missing"),
        checkedAt: "2026-07-05T10:00:00Z"
    )

    try expect(result.book.title == "Fresh Update Book", "Book update should refresh title")
    try expect(result.book.author == "Fresh Author", "Book update should refresh author")
    try expect(result.book.kind == "Fresh Kind", "Book update should refresh kind")
    try expect(result.book.coverURL == "https://book-update.example.invalid/cover.jpg", "Book update should refresh cover")
    try expect(result.book.intro == "Fresh intro", "Book update should refresh intro")
    try expect(result.book.wordCount == "200K", "Book update should refresh word count")
    try expect(result.book.customCoverURL == "https://book-update.example.invalid/custom-cover.jpg", "Book update should preserve custom cover")
    try expect(result.book.customIntro == "Custom intro", "Book update should preserve custom intro")
    try expect(result.book.customTag == "Pinned Tag", "Book update should preserve custom tag")
    try expect(result.book.canUpdate == true, "Book update should preserve update flag")
    try expect(
        result.book.readConfig == .object(["pageAnim": .number(1), "theme": .string("sepia")]),
        "Book update should preserve read config"
    )
    try expect(
        result.book.variable == .object(["custom": .string("1"), "keep": .string("book")]),
        "Book update should preserve book variables"
    )
    try expect(result.book.isPinned, "Book update should preserve pinned state")
    try expect(result.book.customOrder == 9, "Book update should preserve custom order")
    try expect(result.book.lastReadAt == "2026-07-04T23:59:00Z", "Book update should preserve last read time")
    try expect(result.book.latestChapterTitle == "Fresh Chapter 2", "Book update should refresh latest chapter")
    try expect(result.book.updatedAt == "2026-07-05T09:00:00Z", "Book update should use source update time")
    try expect(result.savedChapterCount == 2, "Book update should save fresh TOC")
    try expect(result.log.status == .succeeded, "Book update should create success log")
    try expect(result.log.oldLatestChapterTitle == "Old Chapter", "Book update log old latest mismatch")
    try expect(result.log.newLatestChapterTitle == "Fresh Chapter 2", "Book update log new latest mismatch")

    let storedBook = try expectValue(
        try repository.shelfBooks().first { $0.id == "book-update" },
        "Updated shelf book missing"
    )
    try expect(storedBook.title == "Fresh Update Book", "Stored updated book title mismatch")
    try expect(
        storedBook.rawAndroidJSON?.objectValue?["tocUrl"]?.stringValue == "https://book-update.example.invalid/book/1/fresh-toc",
        "Book update should persist refreshed Android tocUrl"
    )
    try expect(
        storedBook.rawAndroidJSON?.objectValue?["type"] == .number(8),
        "Book update should clear Android updateError type bit on success"
    )
    try expect(
        storedBook.rawAndroidJSON?.objectValue?["unknownCompatibilityField"] == .string("keep-update"),
        "Book update should preserve unknown Android bookshelf fields"
    )
    let storedChapters = try repository.shelfBookChapters(bookID: "book-update", sourceID: sourceURL)
    try expect(
        storedChapters.map(\.chapterTitle) == ["Fresh Chapter 1", "Fresh Chapter 2"],
        "Book update should replace stale TOC"
    )
    try expect(
        storedChapters.first?.wordCount == "1.2万字",
        "Book update should preserve stored chapter word count by order and title"
    )
    try expect(
        storedChapters.first?.variable == .object(["chapterToken": .string("old-token")]),
        "Book update should preserve stored chapter variable by order and title"
    )
    try expect(
        storedChapters.first?.imageURL == "https://book-update.example.invalid/title-old.jpg",
        "Book update should preserve stored chapter image URL by order and title"
    )
    let staleChapters = try repository.shelfBookChapters(bookID: "book-update", sourceID: "book-update-source")
    try expect(staleChapters.isEmpty, "Book update should delete stale TOC stored under previous source id")
    let logs = try repository.bookUpdateLogs(bookID: "book-update")
    try expect(logs.count == 1, "Book update should persist one log")
    try expect(
        resolver.pipeline.transport.capturedRequests.map(\.url) == [
            "\(bookURL)?detail=1",
            "https://book-update.example.invalid/book/1/fresh-toc"
        ],
        "Book update should request detail before refreshed TOC"
    )
    try expect(
        result.trace.events.contains { $0.message == "︽详情页解析完成" },
        "Book update should expose detail trace"
    )
    try expect(
        result.trace.events.contains { $0.message == "︽目录页解析完成" },
        "Book update should expose TOC trace"
    )
    try expect(
        result.callbackPlans.map(\.event) == [.startShelfRefresh, .endShelfRefresh],
        "Book update should create Android shelf refresh callback pair"
    )
    try expect(
        result.callbackPlans.allSatisfy { $0.sourceID == sourceURL && $0.script == "java.log(event)" },
        "Book update callback source/script mismatch"
    )
    try expect(
        result.callbackExecutionResults.map(\.plan.event) == [.startShelfRefresh, .endShelfRefresh],
        "Book update should execute Android shelf refresh callback pair"
    )
    try expect(
        result.callbackExecutionResults.allSatisfy(\.succeeded),
        "Book update callback execution should succeed"
    )
    try expect(
        result.trace.events.contains { $0.message == "书源回调计划:startShelfRefresh" }
            && result.trace.events.contains { $0.message == "书源回调计划:endShelfRefresh" },
        "Book update should expose callback plans in trace"
    )
    try expect(
        result.trace.events.contains { $0.message == "书源回调执行完成:startShelfRefresh" }
            && result.trace.events.contains { $0.message == "书源回调执行完成:endShelfRefresh" },
        "Book update should expose callback execution in trace"
    )

    let failingURL = "https://book-update.example.invalid/book/failing"
    let failingBook = ShelfBook(
        id: "book-update-failing",
        title: "Failing Update Book",
        sourceID: sourceURL,
        sourceName: "Update Source",
        bookURL: failingURL,
        canUpdate: true,
        latestChapterTitle: "Old Failing Chapter"
    )
    try repository.saveShelfBook(failingBook)
    var failingResolver = BookshelfBookUpdateResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            "\(failingURL)?detail=1": SourceResponse(statusCode: 503, bodyString: "{}")
        ])
    )
    do {
        _ = try failingResolver.updateBook(failingBook, checkedAt: "2026-07-05T10:30:00Z")
        throw SmokeTestError.failed("Book update should throw detailed failure on request error")
    } catch let failure as BookshelfBookUpdateFailureDetail {
        try expect(failure.bookID == "book-update-failing", "Book update detailed failure book id mismatch")
        try expect(
            failure.message.contains("HTTP 状态码：503"),
            "Book update detailed failure should keep original localized error"
        )
        try expect(
            failure.callbackPlans.map(\.event) == [.startShelfRefresh, .endShelfRefresh],
            "Book update failure should keep Android shelf refresh callback pair"
        )
        try expect(
            failure.callbackExecutionResults.map(\.plan.event) == [.startShelfRefresh, .endShelfRefresh],
            "Book update failure should execute Android shelf refresh callback pair"
        )
        try expect(
            failure.trace.events.contains { $0.message == "httpStatus" && $0.statusCode == 503 },
            "Book update failure trace should include HTTP error"
        )
        try expect(
            failure.trace.events.contains { $0.message == "书源回调计划:endShelfRefresh" },
            "Book update failure trace should include end shelf refresh callback"
        )
        try expect(
            failure.trace.events.contains { $0.message.contains("└书架更新失败") && $0.state == -1 },
            "Book update failure trace should include final failure marker"
        )
    }
}

func testBookshelfBookUpdateUsesBookVariables() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let sourceURL = "https://book-variable.example.invalid/source"
    let bookURL = "https://book-variable.example.invalid/book/1"
    _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
        "bookSourceName": .string("Book Variable Source"),
        "bookSourceUrl": .string(sourceURL),
        "enabled": .bool(true),
        "bookInfoUrl": .string("{bookUrl}?detail=1"),
        "tocUrl": .string("{bookUrl}/toc"),
        "ruleBookInfo": .object([
            "name": .string("$.title"),
            "latestChapter": .string("$.latest")
        ]),
        "ruleToc": .object([
            "preUpdateJs": .string("book.putVariable('custom', '1')"),
            "chapterList": .string(#"""
            @js:
            var gridId = book.getVariable('custom') === '1' ? 'grid-1' : 'grid-0';
            var start = src.indexOf('<div id="' + gridId + '"');
            var end = src.indexOf('<script', start + 10);
            if (end < 0) end = src.length;
            var block = src.substring(start, end);
            var list = [];
            var re = new RegExp('<a href="([^"]+)"[^>]*class="episode-item"[^>]*>\\s*([^<]+)\\s*</a>', 'gi');
            var m;
            while ((m = re.exec(block)) !== null) {
              list.push({ text: m[2].trim(), href: m[1] });
            }
            list
            """#),
            "chapterName": .string("$.text"),
            "chapterUrl": .string("$.href")
        ])
    ]), storageID: "book-variable-source")
    try repository.saveShelfBook(ShelfBook(
        id: "book-variable",
        title: "Variable Old",
        sourceID: sourceURL,
        sourceName: "Book Variable Source",
        bookURL: bookURL,
        canUpdate: true,
        variable: .string(#"{"custom":"0"}"#),
        latestChapterTitle: "Old Variable Chapter"
    ))

    var resolver = BookshelfBookUpdateResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            "\(bookURL)?detail=1": SourceResponse(bodyString: """
            {"title":"Variable Fresh","latest":"Variable Chapter 2"}
            """),
            "\(bookURL)/toc": SourceResponse(bodyString: """
            <html><body>
              <div id="grid-0">
                <a href="/chapter/default" class="episode-item">默认章节</a>
              </div>
              <div id="grid-1">
                <a href="/chapter/custom-1" class="episode-item">自定义第一章</a>
                <a href="/chapter/custom-2" class="episode-item">自定义第二章</a>
              </div>
              <script></script>
            </body></html>
            """)
        ])
    )
    let result = try resolver.updateBook(
        try expectValue(try repository.shelfBooks().first { $0.id == "book-variable" }, "Variable book seed missing"),
        checkedAt: "2026-07-05T12:40:00Z"
    )

    try expect(result.savedChapterCount == 2, "Book variable update should save custom TOC branch")
    let storedChapters = try repository.shelfBookChapters(bookID: "book-variable", sourceID: sourceURL)
    try expect(
        storedChapters.map(\.chapterTitle) == ["自定义第一章", "自定义第二章"],
        "Book variable update should run preUpdateJs before book.getVariable"
    )
    try expect(
        storedChapters.map(\.chapterURL) == [
            "https://book-variable.example.invalid/chapter/custom-1",
            "https://book-variable.example.invalid/chapter/custom-2"
        ],
        "Book variable update should resolve custom branch chapter URLs"
    )
    try expect(
        result.trace.events.contains { $0.message == "⇒执行preUpdateJs" }
            && result.trace.events.contains { $0.message == "◇preUpdateJs变量:1" },
        "Book variable update should expose preUpdateJs variable trace"
    )
    try expect(
        BookshelfRuleVariables.variables(from: .object(["custom": .number(1)]))["custom"] == "1",
        "Bookshelf rule variable bridge should convert scalar object values"
    )
}

func testBookshelfBatchBookUpdateResolver() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
        "bookSourceName": .string("Batch Update Source"),
        "bookSourceUrl": .string("https://batch-update.example.invalid/source"),
        "enabled": .bool(true),
        "eventListener": .bool(true),
        "bookInfoUrl": .string("{bookUrl}?detail=1"),
        "tocUrl": .string("{bookUrl}/toc"),
        "ruleBookInfo": .object([
            "name": .string("$.title"),
            "latestChapter": .string("$.latest"),
            "updateTime": .string("$.updatedAt")
        ]),
        "ruleToc": .object([
            "chapterList": .string("$.chapters[*]"),
            "chapterName": .string("$.title"),
            "chapterUrl": .string("$.url")
        ]),
        "ruleContent": .object([
            "callBackJs": .string("java.log(event)")
        ])
    ]), storageID: "batch-update-source")

    let sourceURL = "https://batch-update.example.invalid/source"
    let okURL = "https://batch-update.example.invalid/book/ok"
    let disabledURL = "https://batch-update.example.invalid/book/disabled"
    let localURL = "file:///tmp/local.txt"
    let missingSourceURL = "https://batch-update.example.invalid/book/missing-source"
    let books = [
        ShelfBook(
            id: "batch-ok",
            title: "Batch Old",
            sourceID: sourceURL,
            sourceName: "Batch Update Source",
            bookURL: okURL,
            canUpdate: true,
            latestChapterTitle: "Old Batch Chapter"
        ),
        ShelfBook(
            id: "batch-disabled",
            title: "Batch Disabled",
            sourceID: sourceURL,
            sourceName: "Batch Update Source",
            bookURL: disabledURL,
            canUpdate: false,
            latestChapterTitle: "Disabled Chapter"
        ),
        ShelfBook(
            id: "batch-local",
            title: "Batch Local",
            bookURL: localURL,
            canUpdate: true
        ),
        ShelfBook(
            id: "batch-missing-source",
            title: "Batch Missing Source",
            sourceID: "https://batch-update.example.invalid/missing-source",
            bookURL: missingSourceURL,
            canUpdate: true
        )
    ]
    try repository.saveShelfBooks(books)

    var resolver = BookshelfBookUpdateResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            "\(okURL)?detail=1": SourceResponse(bodyString: """
            {"title":"Batch Fresh","latest":"Batch Chapter 2","updatedAt":"2026-07-05T12:00:00Z"}
            """),
            "\(okURL)/toc": SourceResponse(bodyString: """
            {"chapters":[
              {"title":"Batch Chapter 1","url":"https://batch-update.example.invalid/chapter/1"},
              {"title":"Batch Chapter 2","url":"https://batch-update.example.invalid/chapter/2"}
            ]}
            """)
        ])
    )
    let result = resolver.updateBooks(books, checkedAt: "2026-07-05T12:10:00Z")

    try expect(result.updatedBooks.map(\.id) == ["batch-ok"], "Batch update success ids mismatch")
    try expect(
        result.skippedBookIDs == ["batch-disabled", "batch-local"],
        "Batch update skipped ids mismatch"
    )
    try expect(
        result.failures.map(\.bookID) == ["batch-missing-source"],
        "Batch update failure ids mismatch"
    )
    let updatedBook = try expectValue(
        try repository.shelfBooks().first { $0.id == "batch-ok" },
        "Batch updated book missing"
    )
    try expect(updatedBook.title == "Batch Fresh", "Batch update should persist refreshed title")
    try expect(updatedBook.latestChapterTitle == "Batch Chapter 2", "Batch update should persist latest chapter")
    let disabledBook = try expectValue(
        try repository.shelfBooks().first { $0.id == "batch-disabled" },
        "Batch disabled book missing"
    )
    try expect(disabledBook.latestChapterTitle == "Disabled Chapter", "Batch update should skip disabled books")
    let chapters = try repository.shelfBookChapters(bookID: "batch-ok", sourceID: sourceURL)
    try expect(
        chapters.map(\.chapterTitle) == ["Batch Chapter 1", "Batch Chapter 2"],
        "Batch update should persist refreshed TOC"
    )
    let logs = try repository.bookUpdateLogs()
    try expect(logs.map(\.bookID).sorted() == ["batch-missing-source", "batch-ok"], "Batch update logs mismatch")
    try expect(
        resolver.pipeline.transport.capturedRequests.map(\.url) == [
            "\(okURL)?detail=1",
            "\(okURL)/toc"
        ],
        "Batch update should only request eligible books with a matching source"
    )
    try expect(
        result.trace.events.contains { $0.message == "︽目录页解析完成" },
        "Batch update should expose source trace"
    )
    try expect(
        result.callbackPlans.map(\.event) == [.startShelfRefresh, .endShelfRefresh],
        "Batch update should create Android shelf refresh callback pair"
    )
    try expect(
        result.callbackPlans.allSatisfy { $0.sourceID == sourceURL && $0.script == "java.log(event)" },
        "Batch update callback source/script mismatch"
    )
    try expect(
        result.trace.events.contains { $0.message == "书源回调计划:startShelfRefresh" }
            && result.trace.events.contains { $0.message == "书源回调计划:endShelfRefresh" },
        "Batch update should expose callback plans in trace"
    )
    try expect(
        result.callbackExecutionResults.map(\.plan.event) == [.startShelfRefresh, .endShelfRefresh],
        "Batch update should execute Android shelf refresh callback pair"
    )
    try expect(
        result.callbackExecutionResults.allSatisfy(\.succeeded),
        "Batch update callback execution should succeed"
    )
    try expect(
        result.trace.events.contains { $0.message == "书源回调执行完成:startShelfRefresh" }
            && result.trace.events.contains { $0.message == "书源回调执行完成:endShelfRefresh" },
        "Batch update should expose callback execution in trace"
    )

    let readSensitiveURL = "https://batch-update.example.invalid/book/read-sensitive"
    let readSensitiveBook = ShelfBook(
        id: "batch-read-sensitive",
        title: "Batch Read Sensitive",
        sourceID: sourceURL,
        sourceName: "Batch Update Source",
        bookURL: readSensitiveURL,
        canUpdate: true,
        latestChapterTitle: "Read Sensitive Old"
    )
    try repository.saveShelfBook(readSensitiveBook)
    _ = try repository.saveShelfBookChapters(
        [
            SourceChapter(title: "Read Chapter 1", url: "\(readSensitiveURL)/chapter/1", order: 0),
            SourceChapter(title: "Read Chapter 2", url: "\(readSensitiveURL)/chapter/2", order: 1),
            SourceChapter(title: "Read Chapter 3", url: "\(readSensitiveURL)/chapter/3", order: 2)
        ],
        bookID: readSensitiveBook.id,
        sourceID: sourceURL,
        cachedAt: "2026-07-05T12:20:00Z"
    )
    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string(readSensitiveURL),
        "bookUrl": .string(readSensitiveURL),
        "name": .string("Batch Read Sensitive"),
        "durChapterIndex": .number(0),
        "durChapterTitle": .string("Read Chapter 1"),
        "totalChapterNum": .number(3),
        "durChapterTime": .string("2026-07-05T12:21:00Z")
    ]))
    var unreadSkipResolver = BookshelfBookUpdateResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [:])
    )
    let unreadSkip = unreadSkipResolver.updateBooks(
        [readSensitiveBook],
        checkedAt: "2026-07-05T12:22:00Z",
        options: BookshelfBookUpdateBatchOptions(onlyUpdateRead: true)
    )
    try expect(unreadSkip.updatedBooks.isEmpty, "Only-update-read should skip books with unread chapters")
    try expect(
        unreadSkip.skippedBookIDs == ["batch-read-sensitive"],
        "Only-update-read skipped ids mismatch"
    )
    try expect(
        unreadSkipResolver.pipeline.transport.capturedRequests.isEmpty,
        "Only-update-read should not request skipped unread books"
    )

    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string(readSensitiveURL),
        "bookUrl": .string(readSensitiveURL),
        "name": .string("Batch Read Sensitive"),
        "durChapterIndex": .number(2),
        "durChapterTitle": .string("Read Chapter 3"),
        "totalChapterNum": .number(3),
        "durChapterTime": .string("2026-07-05T12:23:00Z")
    ]))
    var readCompleteResolver = BookshelfBookUpdateResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            "\(readSensitiveURL)?detail=1": SourceResponse(bodyString: """
            {"title":"Batch Read Sensitive","latest":"Read Sensitive Fresh","updatedAt":"2026-07-05T12:24:00Z"}
            """),
            "\(readSensitiveURL)/toc": SourceResponse(bodyString: """
            {"chapters":[
              {"title":"Read Chapter 1","url":"https://batch-update.example.invalid/read/chapter/1"},
              {"title":"Read Chapter 2","url":"https://batch-update.example.invalid/read/chapter/2"},
              {"title":"Read Chapter 3","url":"https://batch-update.example.invalid/read/chapter/3"}
            ]}
            """)
        ])
    )
    let readComplete = readCompleteResolver.updateBooks(
        [readSensitiveBook],
        checkedAt: "2026-07-05T12:25:00Z",
        options: BookshelfBookUpdateBatchOptions(onlyUpdateRead: true)
    )
    try expect(
        readComplete.updatedBooks.map(\.id) == ["batch-read-sensitive"],
        "Only-update-read should update books without unread chapters"
    )
    try expect(
        readCompleteResolver.pipeline.transport.capturedRequests.map(\.url) == [
            "\(readSensitiveURL)?detail=1",
            "\(readSensitiveURL)/toc"
        ],
        "Only-update-read completed-book request order mismatch"
    )

    let recentCheckURL = "https://batch-update.example.invalid/book/recent-check"
    let recentCheckBook = ShelfBook(
        id: "batch-recent-check",
        title: "Batch Recent Check",
        sourceID: sourceURL,
        sourceName: "Batch Update Source",
        bookURL: recentCheckURL,
        canUpdate: true,
        rawAndroidJSON: .object([
            "lastCheckTime": .number(1_783_255_440_000),
            "unknownCompatibilityField": .string("preserve-recent")
        ]),
        latestChapterTitle: "Recent Old"
    )
    try repository.saveShelfBook(recentCheckBook)
    _ = try repository.saveShelfBookChapters(
        [
            SourceChapter(title: "Recent Chapter 1", url: "\(recentCheckURL)/chapter/1", order: 0),
            SourceChapter(title: "Recent Chapter 2", url: "\(recentCheckURL)/chapter/2", order: 1),
            SourceChapter(title: "Recent Chapter 3", url: "\(recentCheckURL)/chapter/3", order: 2)
        ],
        bookID: recentCheckBook.id,
        sourceID: sourceURL,
        cachedAt: "2026-07-05T12:44:00Z"
    )
    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string(recentCheckURL),
        "bookUrl": .string(recentCheckURL),
        "name": .string("Batch Recent Check"),
        "durChapterIndex": .number(2),
        "durChapterTitle": .string("Recent Chapter 3"),
        "totalChapterNum": .number(3),
        "durChapterTime": .string("2026-07-05T12:45:00Z")
    ]))
    var recentCheckResolver = BookshelfBookUpdateResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [:])
    )
    let recentCheck = recentCheckResolver.updateBooks(
        [recentCheckBook],
        checkedAt: "2026-07-05T12:50:00Z",
        options: .androidReaderNearEnd
    )
    try expect(recentCheck.updatedBooks.isEmpty, "Android near-end update should skip recently checked books")
    try expect(
        recentCheck.skippedBookIDs == ["batch-recent-check"],
        "Android near-end recent-check skipped ids mismatch"
    )
    try expect(
        recentCheckResolver.pipeline.transport.capturedRequests.isEmpty,
        "Android near-end recent-check skip should not request source"
    )

    let farFromEndURL = "https://batch-update.example.invalid/book/far-from-end"
    let farFromEndBook = ShelfBook(
        id: "batch-far-from-end",
        title: "Batch Far From End",
        sourceID: sourceURL,
        sourceName: "Batch Update Source",
        bookURL: farFromEndURL,
        canUpdate: true,
        rawAndroidJSON: .object(["lastCheckTime": .number(1_783_254_600_000)]),
        latestChapterTitle: "Far Old"
    )
    try repository.saveShelfBook(farFromEndBook)
    _ = try repository.saveShelfBookChapters(
        [
            SourceChapter(title: "Far Chapter 1", url: "\(farFromEndURL)/chapter/1", order: 0),
            SourceChapter(title: "Far Chapter 2", url: "\(farFromEndURL)/chapter/2", order: 1),
            SourceChapter(title: "Far Chapter 3", url: "\(farFromEndURL)/chapter/3", order: 2),
            SourceChapter(title: "Far Chapter 4", url: "\(farFromEndURL)/chapter/4", order: 3),
            SourceChapter(title: "Far Chapter 5", url: "\(farFromEndURL)/chapter/5", order: 4)
        ],
        bookID: farFromEndBook.id,
        sourceID: sourceURL,
        cachedAt: "2026-07-05T12:30:00Z"
    )
    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string(farFromEndURL),
        "bookUrl": .string(farFromEndURL),
        "name": .string("Batch Far From End"),
        "durChapterIndex": .number(1),
        "durChapterTitle": .string("Far Chapter 2"),
        "totalChapterNum": .number(5),
        "durChapterTime": .string("2026-07-05T12:52:00Z")
    ]))
    var farFromEndResolver = BookshelfBookUpdateResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [:])
    )
    let farFromEnd = farFromEndResolver.updateBooks(
        [farFromEndBook],
        checkedAt: "2026-07-05T12:55:00Z",
        options: .androidReaderNearEnd
    )
    try expect(farFromEnd.updatedBooks.isEmpty, "Android near-end update should skip books with 3 remaining chapters")
    try expect(
        farFromEnd.skippedBookIDs == ["batch-far-from-end"],
        "Android near-end far-from-end skipped ids mismatch"
    )
    try expect(
        farFromEndResolver.pipeline.transport.capturedRequests.isEmpty,
        "Android near-end far-from-end skip should not request source"
    )

    let noGrowthURL = "https://batch-update.example.invalid/book/no-growth"
    let noGrowthBook = ShelfBook(
        id: "batch-no-growth",
        title: "Batch No Growth Old",
        sourceID: sourceURL,
        sourceName: "Batch Update Source",
        bookURL: noGrowthURL,
        canUpdate: true,
        rawAndroidJSON: .object(["lastCheckTime": .number(1_783_254_600_000)]),
        latestChapterTitle: "No Growth Old"
    )
    try repository.saveShelfBook(noGrowthBook)
    _ = try repository.saveShelfBookChapters(
        [
            SourceChapter(title: "No Growth Chapter 1", url: "\(noGrowthURL)/chapter/1", order: 0),
            SourceChapter(title: "No Growth Chapter 2", url: "\(noGrowthURL)/chapter/2", order: 1),
            SourceChapter(title: "No Growth Chapter 3", url: "\(noGrowthURL)/chapter/3", order: 2)
        ],
        bookID: noGrowthBook.id,
        sourceID: sourceURL,
        cachedAt: "2026-07-05T12:30:00Z"
    )
    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string(noGrowthURL),
        "bookUrl": .string(noGrowthURL),
        "name": .string("Batch No Growth Old"),
        "durChapterIndex": .number(2),
        "durChapterTitle": .string("No Growth Chapter 3"),
        "totalChapterNum": .number(3),
        "durChapterTime": .string("2026-07-05T12:54:00Z")
    ]))
    var noGrowthResolver = BookshelfBookUpdateResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            "\(noGrowthURL)?detail=1": SourceResponse(bodyString: """
            {"title":"Batch No Growth Fresh","latest":"No Growth Fresh","updatedAt":"2026-07-05T13:00:00Z"}
            """),
            "\(noGrowthURL)/toc": SourceResponse(bodyString: """
            {"chapters":[
              {"title":"No Growth Fresh 1","url":"https://batch-update.example.invalid/no-growth/chapter/1"},
              {"title":"No Growth Fresh 2","url":"https://batch-update.example.invalid/no-growth/chapter/2"},
              {"title":"No Growth Fresh 3","url":"https://batch-update.example.invalid/no-growth/chapter/3"}
            ]}
            """)
        ])
    )
    let noGrowth = noGrowthResolver.updateBooks(
        [noGrowthBook],
        checkedAt: "2026-07-05T13:00:00Z",
        options: .androidReaderNearEnd
    )
    try expect(noGrowth.updatedBooks.isEmpty, "Android near-end update should not mark unchanged TOC as updated")
    try expect(
        noGrowth.skippedBookIDs == ["batch-no-growth"],
        "Android near-end no-growth skipped ids mismatch"
    )
    let noGrowthStoredBook = try expectValue(
        try repository.shelfBooks().first { $0.id == "batch-no-growth" },
        "No-growth book missing"
    )
    try expect(noGrowthStoredBook.title == "Batch No Growth Old", "Android near-end no-growth should not update book metadata")
    let noGrowthStoredChapters = try repository.shelfBookChapters(bookID: "batch-no-growth", sourceID: sourceURL)
    try expect(
        noGrowthStoredChapters.map(\.chapterTitle) == [
            "No Growth Chapter 1",
            "No Growth Chapter 2",
            "No Growth Chapter 3"
        ],
        "Android near-end no-growth should preserve old TOC"
    )
    let noGrowthLogs = try repository.bookUpdateLogs(bookID: "batch-no-growth")
    try expect(
        noGrowthLogs.isEmpty,
        "Android near-end no-growth should not persist success/failure log"
    )
    try expect(
        noGrowthResolver.pipeline.transport.capturedRequests.map(\.url) == [
            "\(noGrowthURL)?detail=1",
            "\(noGrowthURL)/toc"
        ],
        "Android near-end no-growth should still request stale near-end books"
    )

    let growthURL = "https://batch-update.example.invalid/book/growth"
    let growthBook = ShelfBook(
        id: "batch-growth",
        title: "Batch Growth Old",
        sourceID: sourceURL,
        sourceName: "Batch Update Source",
        bookURL: growthURL,
        canUpdate: true,
        rawAndroidJSON: .object([
            "lastCheckTime": .number(1_783_254_600_000),
            "unknownCompatibilityField": .string("preserve-growth")
        ]),
        latestChapterTitle: "Growth Old"
    )
    try repository.saveShelfBook(growthBook)
    _ = try repository.saveShelfBookChapters(
        [
            SourceChapter(title: "Growth Chapter 1", url: "\(growthURL)/chapter/1", order: 0),
            SourceChapter(title: "Growth Chapter 2", url: "\(growthURL)/chapter/2", order: 1),
            SourceChapter(title: "Growth Chapter 3", url: "\(growthURL)/chapter/3", order: 2)
        ],
        bookID: growthBook.id,
        sourceID: sourceURL,
        cachedAt: "2026-07-05T12:30:00Z"
    )
    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string(growthURL),
        "bookUrl": .string(growthURL),
        "name": .string("Batch Growth Old"),
        "durChapterIndex": .number(2),
        "durChapterTitle": .string("Growth Chapter 3"),
        "totalChapterNum": .number(3),
        "durChapterTime": .string("2026-07-05T13:04:00Z")
    ]))
    var growthResolver = BookshelfBookUpdateResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            "\(growthURL)?detail=1": SourceResponse(bodyString: """
            {"title":"Batch Growth Fresh","latest":"Growth Chapter 4","updatedAt":"2026-07-05T13:05:00Z"}
            """),
            "\(growthURL)/toc": SourceResponse(bodyString: """
            {"chapters":[
              {"title":"Growth Chapter 1","url":"https://batch-update.example.invalid/growth/chapter/1"},
              {"title":"Growth Chapter 2","url":"https://batch-update.example.invalid/growth/chapter/2"},
              {"title":"Growth Chapter 3","url":"https://batch-update.example.invalid/growth/chapter/3"},
              {"title":"Growth Chapter 4","url":"https://batch-update.example.invalid/growth/chapter/4"}
            ]}
            """)
        ])
    )
    let growth = growthResolver.updateBooks(
        [growthBook],
        checkedAt: "2026-07-05T13:05:00Z",
        options: .androidReaderNearEnd
    )
    try expect(
        growth.updatedBooks.map(\.id) == ["batch-growth"],
        "Android near-end growth update ids mismatch"
    )
    let growthStoredBook = try expectValue(
        try repository.shelfBooks().first { $0.id == "batch-growth" },
        "Growth book missing"
    )
    try expect(growthStoredBook.title == "Batch Growth Fresh", "Android near-end growth should update book metadata")
    let growthRaw = try expectValue(growthStoredBook.rawAndroidJSON?.objectValue, "Growth raw Android JSON missing")
    try expect(
        growthRaw["lastCheckTime"]?.numberValue == 1_783_256_700_000,
        "Android near-end growth should record checked timestamp as Android milliseconds"
    )
    try expect(
        growthRaw["unknownCompatibilityField"] == .string("preserve-growth"),
        "Android near-end growth should preserve unknown raw Android fields"
    )
    let growthStoredChapters = try repository.shelfBookChapters(bookID: "batch-growth", sourceID: sourceURL)
    try expect(
        growthStoredChapters.map(\.chapterTitle) == [
            "Growth Chapter 1",
            "Growth Chapter 2",
            "Growth Chapter 3",
            "Growth Chapter 4"
        ],
        "Android near-end growth should replace TOC only when chapter count increases"
    )
    let growthLogs = try repository.bookUpdateLogs(bookID: "batch-growth")
    try expect(
        growthLogs.count == 1,
        "Android near-end growth should persist success log"
    )
}

func testReaderChapterCacheRangePlanner() throws {
    let chapters = [
        SourceChapter(title: "Volume", url: "https://cache.example.invalid/range/volume", order: 0, isVolume: true),
        SourceChapter(title: "Range Chapter 1", url: " https://cache.example.invalid/range/1 ", order: 1),
        SourceChapter(title: "Missing URL", url: " ", order: 2),
        SourceChapter(title: "Range Chapter 2", url: "https://cache.example.invalid/range/2", order: 3),
        SourceChapter(title: "Range Chapter 3", url: "https://cache.example.invalid/range/3", order: 4)
    ]

    let plan = ReaderChapterCacheRangePlanner().plan(
        bookID: "book-cache-range",
        sourceID: "source-cache",
        chapters: chapters,
        startIndex: 0,
        endIndex: 4
    )
    try expect(plan.clampedStartIndex == 0, "Reader cache range start clamp mismatch")
    try expect(plan.clampedEndIndex == 4, "Reader cache range end clamp mismatch")
    try expect(
        plan.entries.map(\.chapterURL) == [
            "https://cache.example.invalid/range/1",
            "https://cache.example.invalid/range/2",
            "https://cache.example.invalid/range/3"
        ],
        "Reader cache range should skip volumes and empty URLs"
    )
    try expect(plan.entries.map(\.chapterIndex) == [1, 3, 4], "Reader cache range index mismatch")
    try expect(plan.entries.map(\.priority) == [3, 2, 1], "Reader cache range priority mismatch")

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    for entry in plan.entries {
        _ = try repository.enqueueChapterCache(
            bookID: entry.bookID,
            sourceID: entry.sourceID,
            chapterURL: entry.chapterURL,
            chapterTitle: entry.chapterTitle,
            priority: entry.priority,
            enqueuedAt: "2026-07-05T09:00:00Z"
        )
    }
    let queued = try repository.chapterCacheQueue(status: .pending)
    try expect(
        queued.map(\.chapterURL) == plan.entries.map(\.chapterURL),
        "Reader cache range queue order mismatch"
    )
    let claimed = try repository.claimNextChapterCache(startedAt: "2026-07-05T09:01:00Z")
    try expect(
        claimed?.chapterURL == "https://cache.example.invalid/range/1",
        "Reader cache range should claim first readable chapter"
    )
}

func testReaderChapterContentRefreshPlanner() throws {
    let chapters = [
        SourceChapter(title: "Volume", url: "https://refresh.example.invalid/volume", order: 0, isVolume: true),
        SourceChapter(title: "Refresh Chapter 1", url: "https://refresh.example.invalid/1", order: 1),
        SourceChapter(title: "Refresh Chapter 2", url: " https://refresh.example.invalid/2 ", order: 2),
        SourceChapter(title: "Missing URL", url: " ", order: 3),
        SourceChapter(title: "Refresh Chapter 3", url: "https://refresh.example.invalid/3", order: 4)
    ]
    let planner = ReaderChapterContentRefreshPlanner()
    let current = SourceChapter(
        title: "Refresh Chapter 2",
        url: "https://refresh.example.invalid/2",
        order: 2
    )

    let currentPlan = planner.plan(
        chapters: chapters,
        currentChapter: current,
        scope: .current
    )
    try expect(currentPlan.chapterURLs == ["https://refresh.example.invalid/2"], "Reader current refresh URL mismatch")
    try expect(!currentPlan.includesEntireBook, "Reader current refresh should not clear whole book")

    let remainingPlan = planner.plan(
        chapters: chapters,
        currentChapter: current,
        scope: .remaining
    )
    try expect(
        remainingPlan.chapterURLs == [
            "https://refresh.example.invalid/2",
            "https://refresh.example.invalid/3"
        ],
        "Reader remaining refresh should include current readable chapter through end"
    )

    let fallbackPlan = planner.plan(
        chapters: [],
        currentChapter: nil,
        fallbackURL: " https://refresh.example.invalid/fallback ",
        scope: .remaining
    )
    try expect(
        fallbackPlan.chapterURLs == ["https://refresh.example.invalid/fallback"],
        "Reader remaining refresh fallback URL mismatch"
    )

    let allPlan = planner.plan(
        chapters: chapters,
        currentChapter: current,
        scope: .all
    )
    try expect(allPlan.includesEntireBook, "Reader all refresh should clear whole book")
    try expect(allPlan.chapterURLs.isEmpty, "Reader all refresh should not enumerate chapter URLs")
}

func testReaderSimulatedReadingSettings() throws {
    let today = try expectValue(
        ReaderSimulatedReadingSettings.date(from: "2026-07-03"),
        "Reader simulated reading invalid synthetic date"
    )
    let settings = ReaderSimulatedReadingSettings(
        isEnabled: true,
        startDate: "2026-07-01",
        startChapter: 2,
        dailyChapters: 3
    )
    try expect(
        settings.availableChapterCount(totalChapterCount: 20, today: today) == 11,
        "Reader simulated reading available chapter count mismatch"
    )
    let disabled = ReaderSimulatedReadingSettings(
        isEnabled: false,
        startDate: "2026-07-01",
        startChapter: 2,
        dailyChapters: 3
    )
    try expect(
        disabled.availableChapterCount(totalChapterCount: 20, today: today) == 20,
        "Reader disabled simulated reading should expose all chapters"
    )

    let mergedReadConfig = settings.applying(to: .object(["reSegment": .bool(true)]))
    let parsed = ReaderSimulatedReadingSettings(readConfig: mergedReadConfig)
    try expect(parsed == settings, "Reader simulated reading readConfig round-trip mismatch")
    try expect(
        mergedReadConfig.objectValue?["reSegment"] == .bool(true),
        "Reader simulated reading should preserve existing readConfig"
    )

    let chapters = (0..<20).map {
        SourceChapter(
            title: "Simulated Chapter \($0)",
            url: "https://simulated.example.invalid/\($0)",
            order: $0
        )
    }
    let limited = settings.limitedChapters(chapters, today: today)
    try expect(limited.count == 11, "Reader simulated reading limited chapter count mismatch")
    try expect(limited.last?.title == "Simulated Chapter 10", "Reader simulated reading limited last chapter mismatch")
}

func testChapterCacheQueueAndOfflineReading() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let chapterOneID = try repository.enqueueChapterCache(
        bookID: "book-cache",
        sourceID: "source-cache",
        chapterURL: "https://cache.example.invalid/chapter/1",
        chapterTitle: "Chapter 1",
        priority: 1,
        enqueuedAt: "2026-07-03T09:00:00Z"
    )
    let chapterTwoID = try repository.enqueueChapterCache(
        bookID: "book-cache",
        sourceID: "source-cache",
        chapterURL: "https://cache.example.invalid/chapter/2",
        chapterTitle: "Chapter 2",
        priority: 10,
        enqueuedAt: "2026-07-03T10:00:00Z"
    )

    try repository.pauseChapterCache(id: chapterTwoID, message: "manual pause")
    let pendingAfterPause = try repository.chapterCacheQueue(status: .pending)
    try expect(pendingAfterPause.map(\.id) == [chapterOneID], "Chapter cache queue pause mismatch")

    try repository.resumeChapterCache(id: chapterTwoID, enqueuedAt: "2026-07-03T10:01:00Z")
    let claimed = try repository.claimNextChapterCache(startedAt: "2026-07-03T10:02:00Z")
    try expect(claimed?.id == chapterTwoID, "Chapter cache queue should claim resumed high-priority item")
    try expect(claimed?.status == .running, "Chapter cache claim status mismatch")

    try repository.finishChapterCache(
        id: chapterTwoID,
        status: .failed,
        finishedAt: "2026-07-03T10:03:00Z",
        message: "synthetic cache failure"
    )
    try repository.retryChapterCache(id: chapterTwoID, enqueuedAt: "2026-07-03T10:04:00Z")
    let retried = try repository.chapterCacheQueue(status: .pending).first { $0.id == chapterTwoID }
    try expect(retried?.retryCount == 1, "Chapter cache retry count mismatch")

    try repository.cancelChapterCache(id: chapterOneID, message: "scheduler cancellation")
    let cancelled = try repository.chapterCacheQueue(status: .cancelled)
    try expect(cancelled.map(\.id) == [chapterOneID], "Chapter cache cancelled status mismatch")

    let savedTocCount = try repository.saveShelfBookChapters(
        [
            SourceChapter(
                title: "Chapter 1",
                url: "https://cache.example.invalid/chapter/1",
                order: 0,
                isVolume: true,
                isVIP: true,
                isPay: false,
                tag: "2026-07-03",
                wordCount: "1.2万字",
                variable: .object(["lyric": .string("chapter lyric")]),
                imageURL: "https://cache.example.invalid/title.jpg"
            ),
            SourceChapter(title: "Chapter 2", url: "https://cache.example.invalid/chapter/2", order: 1),
            SourceChapter(title: "Chapter 3", url: "https://cache.example.invalid/chapter/3", order: 2)
        ],
        bookID: "book-cache",
        sourceID: "source-cache",
        cachedAt: "2026-07-03T10:05:00Z"
    )
    try expect(savedTocCount == 3, "Shelf book chapter TOC save count mismatch")
    let shelfChapters = try repository.shelfBookChapters(bookID: "book-cache")
    try expect(
        shelfChapters.map(\.chapterTitle) == ["Chapter 1", "Chapter 2", "Chapter 3"],
        "Shelf book chapter TOC ordering mismatch"
    )
    try expect(shelfChapters.first?.isVolume == true, "Shelf book chapter volume flag mismatch")
    try expect(shelfChapters.first?.isVIP == true, "Shelf book chapter VIP flag mismatch")
    try expect(shelfChapters.first?.isPay == false, "Shelf book chapter pay flag mismatch")
    try expect(shelfChapters.first?.tag == "2026-07-03", "Shelf book chapter tag mismatch")
    try expect(shelfChapters.first?.wordCount == "1.2万字", "Shelf book chapter word count mismatch")
    try expect(
        shelfChapters.first?.variable == .object(["lyric": .string("chapter lyric")]),
        "Shelf book chapter variable mismatch"
    )
    try expect(
        shelfChapters.first?.imageURL == "https://cache.example.invalid/title.jpg",
        "Shelf book chapter image URL mismatch"
    )
    try expect(shelfChapters.first?.sourceChapter.wordCount == "1.2万字", "Shelf book sourceChapter metadata mismatch")
    try expect(
        shelfChapters.first?.sourceChapter.variable == .object(["lyric": .string("chapter lyric")]),
        "Shelf book sourceChapter variable mismatch"
    )
    try expect(
        shelfChapters.first?.sourceChapter.imageURL == "https://cache.example.invalid/title.jpg",
        "Shelf book sourceChapter image URL mismatch"
    )
    let indexedChapter = ShelfBookChapterResolver().currentChapter(
        chapters: shelfChapters,
        progress: ReaderProgressEnvelope(raw: [
            "durChapterIndex": .number(1),
            "durChapterTitle": .string("ignored title")
        ])
    )
    try expect(indexedChapter?.title == "Chapter 2", "Shelf book chapter resolver index mismatch")
    let titleMatchedChapter = ShelfBookChapterResolver().currentChapter(
        chapters: shelfChapters,
        progress: ReaderProgressEnvelope(raw: [
            "durChapterIndex": .number(99),
            "durChapterTitle": .string(" chapter 3 ")
        ])
    )
    try expect(titleMatchedChapter?.title == "Chapter 3", "Shelf book chapter resolver title fallback mismatch")

    let cachedMixed = CachedChapter(
        id: "cache-1",
        bookID: "book-cache",
        sourceID: "source-cache",
        chapterURL: "https://cache.example.invalid/chapter/1",
        chapterTitle: "Chapter 1",
        content: SourceChapterContent(
            text: "Offline line one\nOffline line two",
            imageURLs: ["https://cache.example.invalid/image-1.jpg"],
            imageClickURLs: ["https://cache.example.invalid/open-image-1"]
        ),
        cachedAt: "2026-07-03T11:00:00Z",
        byteCount: 120
    )
    let cachedText = CachedChapter(
        id: "cache-2",
        bookID: "book-cache",
        sourceID: "source-cache",
        chapterURL: "https://cache.example.invalid/chapter/2",
        chapterTitle: "Chapter 2",
        contentType: .text,
        text: "Offline chapter two",
        cachedAt: "2026-07-03T12:00:00Z",
        byteCount: 80
    )
    let oldOtherSource = CachedChapter(
        id: "cache-3",
        bookID: "book-other",
        sourceID: "source-other",
        chapterURL: "https://cache-other.example.invalid/chapter/1",
        chapterTitle: "Other Chapter",
        contentType: .text,
        text: "Old offline chapter",
        cachedAt: "2026-07-02T12:00:00Z",
        byteCount: 60
    )
    try repository.saveCachedChapter(cachedMixed)
    try repository.saveCachedChapter(cachedText)
    try repository.saveCachedChapter(oldOtherSource)

    let offline = try repository.cachedChapter(
        bookID: "book-cache",
        chapterURL: "https://cache.example.invalid/chapter/1"
    )
    try expect(offline?.contentType == .mixed, "Cached chapter content kind mismatch")
    try expect(offline?.content.text == "Offline line one\nOffline line two", "Cached chapter offline text mismatch")
    try expect(offline?.content.imageURLs == ["https://cache.example.invalid/image-1.jpg"], "Cached chapter image URL mismatch")
    try expect(
        offline?.content.imageClickURLs == ["https://cache.example.invalid/open-image-1"],
        "Cached chapter image click URL mismatch"
    )
    let cachedForBook = try repository.cachedChapters(bookID: "book-cache")
    let totalCacheBytes = try repository.cacheByteCount()
    try expect(cachedForBook.map(\.id) == ["cache-2", "cache-1"], "Cached chapter book query mismatch")
    try expect(totalCacheBytes == 260, "Cached chapter byte count mismatch")

    let deletedOld = try repository.deleteCachedChapters(
        sourceID: "source-other",
        cachedBefore: "2026-07-03T00:00:00Z"
    )
    try expect(deletedOld == 1, "Cached chapter source/time cleanup mismatch")

    let pruned = try repository.pruneCachedChapters(maxTotalBytes: 100)
    let remaining = try repository.cachedChapters()
    try expect(pruned == 1, "Cached chapter byte pruning count mismatch")
    try expect(remaining.map(\.id) == ["cache-2"], "Cached chapter byte pruning should keep newest chapter")
}

func testBackgroundSchedulerPlanning() throws {
    let now = ISO8601DateFormatter().date(from: "2026-07-03T12:30:00Z")!
    let scheduler = BackgroundScheduler(policy: BackgroundSchedulerPolicy(
        maxConcurrentBookUpdates: 2,
        maxConcurrentChapterCaches: 2,
        maxConcurrentSubscriptionRefreshes: 2,
        maxChapterCacheRetries: 3,
        chapterCacheRetryBaseDelaySeconds: 60,
        staleRunningSeconds: 600
    ))

    let plan = scheduler.plan(
        bookUpdates: [
            BookUpdateQueueItem(
                id: "book-low",
                bookID: "book-low",
                priority: 1,
                enqueuedAt: "2026-07-03T12:10:00Z"
            ),
            BookUpdateQueueItem(
                id: "book-high",
                bookID: "book-high",
                priority: 10,
                enqueuedAt: "2026-07-03T12:20:00Z"
            ),
            BookUpdateQueueItem(
                id: "book-running",
                bookID: "book-running",
                status: .running,
                enqueuedAt: "2026-07-03T12:00:00Z",
                startedAt: "2026-07-03T12:25:00Z"
            ),
            BookUpdateQueueItem(
                id: "book-stale",
                bookID: "book-stale",
                status: .running,
                enqueuedAt: "2026-07-03T11:00:00Z",
                startedAt: "2026-07-03T12:00:00Z"
            )
        ],
        chapterCaches: [
            ChapterCacheQueueItem(
                id: "chapter-low",
                bookID: "book-cache",
                chapterURL: "https://cache.example.invalid/low",
                priority: 1,
                enqueuedAt: "2026-07-03T12:10:00Z"
            ),
            ChapterCacheQueueItem(
                id: "chapter-high",
                bookID: "book-cache",
                chapterURL: "https://cache.example.invalid/high",
                priority: 10,
                enqueuedAt: "2026-07-03T12:20:00Z"
            ),
            ChapterCacheQueueItem(
                id: "chapter-running",
                bookID: "book-cache",
                chapterURL: "https://cache.example.invalid/running",
                status: .running,
                enqueuedAt: "2026-07-03T12:00:00Z",
                startedAt: "2026-07-03T12:25:00Z"
            ),
            ChapterCacheQueueItem(
                id: "chapter-stale",
                bookID: "book-cache",
                chapterURL: "https://cache.example.invalid/stale",
                status: .running,
                enqueuedAt: "2026-07-03T11:00:00Z",
                startedAt: "2026-07-03T12:00:00Z"
            ),
            ChapterCacheQueueItem(
                id: "chapter-retry",
                bookID: "book-cache",
                chapterURL: "https://cache.example.invalid/retry",
                priority: 8,
                status: .failed,
                retryCount: 1,
                enqueuedAt: "2026-07-03T12:00:00Z",
                finishedAt: "2026-07-03T12:27:00Z"
            ),
            ChapterCacheQueueItem(
                id: "chapter-max-retry",
                bookID: "book-cache",
                chapterURL: "https://cache.example.invalid/max-retry",
                priority: 9,
                status: .failed,
                retryCount: 3,
                enqueuedAt: "2026-07-03T12:00:00Z",
                finishedAt: "2026-07-03T12:20:00Z"
            )
        ],
        subscriptionRefreshes: [
            SubscriptionRefreshQueueItem(
                id: "subscription-low",
                sourceID: "subscription-low",
                priority: 1,
                enqueuedAt: "2026-07-03T12:10:00Z"
            ),
            SubscriptionRefreshQueueItem(
                id: "subscription-high",
                sourceID: "subscription-high",
                priority: 10,
                enqueuedAt: "2026-07-03T12:20:00Z"
            ),
            SubscriptionRefreshQueueItem(
                id: "subscription-running",
                sourceID: "subscription-running",
                status: .running,
                enqueuedAt: "2026-07-03T12:00:00Z",
                startedAt: "2026-07-03T12:25:00Z"
            ),
            SubscriptionRefreshQueueItem(
                id: "subscription-stale",
                sourceID: "subscription-stale",
                status: .running,
                enqueuedAt: "2026-07-03T11:00:00Z",
                startedAt: "2026-07-03T12:00:00Z"
            )
        ],
        now: now
    )

    try expect(plan.bookUpdateClaims == ["book-high"], "Background scheduler book claim mismatch")
    try expect(plan.cancelledBookUpdates == ["book-stale"], "Background scheduler stale book cancellation mismatch")
    try expect(plan.chapterCacheClaims == ["chapter-high"], "Background scheduler chapter claim mismatch")
    try expect(plan.cancelledChapterCaches == ["chapter-stale"], "Background scheduler stale chapter cancellation mismatch")
    try expect(plan.subscriptionRefreshClaims == ["subscription-high"], "Background scheduler subscription claim mismatch")
    try expect(
        plan.cancelledSubscriptionRefreshes == ["subscription-stale"],
        "Background scheduler stale subscription cancellation mismatch"
    )
    try expect(plan.chapterCacheRetries.map(\.id) == ["chapter-retry"], "Background scheduler retry selection mismatch")
    try expect(
        plan.chapterCacheRetries.first?.enqueuedAt == "2026-07-03T12:30:00Z",
        "Background scheduler retry enqueue time mismatch"
    )
    try expect(plan.chapterCacheRetries.first?.delaySeconds == 120, "Background scheduler retry delay mismatch")
}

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
import UniformTypeIdentifiers
import ZIPFoundation

func testChapterCacheManagementViewModel() throws {
    try MainActor.assumeIsolated {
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
        try repository.saveCachedChapter(CachedChapter(
            id: "cache-old",
            bookID: "book-cache",
            sourceID: "source-cache",
            chapterURL: "https://cache.example.invalid/chapter/1",
            chapterTitle: "Chapter 1",
            contentType: .text,
            text: "Old offline text",
            cachedAt: "2026-07-03T11:00:00Z",
            byteCount: 120
        ))
        try repository.saveCachedChapter(CachedChapter(
            id: "cache-new",
            bookID: "book-cache",
            sourceID: "source-cache",
            chapterURL: "https://cache.example.invalid/chapter/2",
            chapterTitle: "Chapter 2",
            contentType: .text,
            text: "New offline text",
            cachedAt: "2026-07-03T12:00:00Z",
            byteCount: 80
        ))
        try repository.saveCachedChapter(CachedChapter(
            id: "cache-other",
            bookID: "other-book",
            sourceID: "source-other",
            chapterURL: "https://cache-other.example.invalid/chapter/1",
            chapterTitle: "Other Chapter",
            contentType: .text,
            text: "Other offline text",
            cachedAt: "2026-07-02T12:00:00Z",
            byteCount: 60
        ))

        let viewModel = ChapterCacheManagementViewModel(repository: repository)
        try viewModel.load()
        try expect(viewModel.queueItems.count == 2, "Cache UI queue load count mismatch")
        try expect(viewModel.cachedChapters.count == 3, "Cache UI cached chapter load count mismatch")
        try expect(viewModel.cacheByteCount == 260, "Cache UI byte count mismatch")
        try expect(
            viewModel.queueSummaries.first { $0.status == .pending }?.count == 2,
            "Cache UI pending summary mismatch"
        )

        viewModel.searchText = "Chapter 2"
        try expect(viewModel.filteredQueueItems.map(\.id) == [chapterTwoID], "Cache UI queue search mismatch")
        try expect(viewModel.filteredCachedChapters.map(\.id) == ["cache-new"], "Cache UI cached search mismatch")
        viewModel.searchText = ""

        try viewModel.pauseQueueItem(id: chapterTwoID, message: "manual pause")
        try expect(
            viewModel.queueItems.first { $0.id == chapterTwoID }?.status == .paused,
            "Cache UI pause did not reload state"
        )
        try viewModel.resumeQueueItem(id: chapterTwoID, enqueuedAt: "2026-07-03T10:01:00Z")
        try expect(
            viewModel.queueItems.first { $0.id == chapterTwoID }?.status == .pending,
            "Cache UI resume did not reload state"
        )
        try viewModel.retryQueueItem(id: chapterTwoID, enqueuedAt: "2026-07-03T10:02:00Z")
        try expect(
            viewModel.queueItems.first { $0.id == chapterTwoID }?.retryCount == 1,
            "Cache UI retry count mismatch"
        )
        try viewModel.cancelQueueItem(id: chapterOneID, message: "manual cancel")
        try expect(
            viewModel.queueItems.first { $0.id == chapterOneID }?.status == .cancelled,
            "Cache UI cancel did not reload state"
        )

        var draft = try viewModel.draft(for: "cache-old")
        draft.text = "Edited offline text"
        draft.contentType = .mixed
        draft.imageURLsText = "https://cache.example.invalid/image-a.jpg"
        try viewModel.saveDraft(draft)
        let edited = try expectValue(
            try repository.cachedChapter(
                bookID: "book-cache",
                chapterURL: "https://cache.example.invalid/chapter/1"
            ),
            "Cache UI edited chapter missing"
        )
        try expect(edited.text == "Edited offline text", "Cache UI cached chapter text edit mismatch")
        try expect(edited.contentType == .mixed, "Cache UI cached chapter content type edit mismatch")
        try expect(
            edited.imageURLs == ["https://cache.example.invalid/image-a.jpg"],
            "Cache UI cached chapter image URLs edit mismatch"
        )

        let deleted = try viewModel.deleteCachedChapters(ids: ["cache-other"])
        try expect(deleted == 1, "Cache UI selected delete count mismatch")
        try expect(viewModel.lastDeletedCount == 1, "Cache UI last deleted count mismatch")
        try expect(viewModel.cachedChapters.count == 2, "Cache UI selected delete reload mismatch")

        let pruned = try viewModel.pruneCachedChapters(maxTotalBytes: 90)
        try expect(pruned == 1, "Cache UI prune count mismatch")
        try expect(viewModel.lastPrunedCount == 1, "Cache UI last pruned count mismatch")
        try expect(viewModel.cachedChapters.map(\.id) == ["cache-new"], "Cache UI prune should keep newest chapter")
    }
}

struct SchedulerCacheBookUpdateEnqueueSpec: Decodable {
    var bookID: String
    var priority: Int
    var enqueuedAt: String
}

struct SchedulerCacheBookUpdateFinishSpec: Decodable {
    var bookID: String
    var status: BookUpdateStatus
    var finishedAt: String
    var message: String?
}

struct SchedulerCacheBookUpdateCancelSpec: Decodable {
    var bookID: String
    var message: String?
}

struct SchedulerCacheChapterEnqueueSpec: Decodable {
    var bookID: String
    var sourceID: String?
    var chapterURL: String
    var chapterTitle: String?
    var priority: Int
    var enqueuedAt: String
}

struct SchedulerCacheChapterFinishSpec: Decodable {
    var chapterURL: String
    var status: ChapterCacheStatus
    var finishedAt: String
    var message: String?
}

struct SchedulerCacheLookupSpec: Decodable {
    var bookID: String
    var chapterURL: String
}

struct SchedulerCacheCleanupSpec: Decodable {
    var sourceID: String?
    var cachedBefore: String?
}

func schedulerCacheAdvancedGoldenSummary(input: JSONValue) throws -> JSONValue {
    let object = try requiredObject(input, "Invalid scheduler/cache advanced golden fixture input")
    return .object([
        "bookUpdates": try schedulerCacheBookUpdateGoldenSummary(input: try requiredObject(
            object["bookUpdates"],
            "Scheduler/cache fixture missing bookUpdates"
        )),
        "chapterCache": try schedulerCacheChapterCacheGoldenSummary(input: try requiredObject(
            object["chapterCache"],
            "Scheduler/cache fixture missing chapterCache"
        )),
        "scheduler": try schedulerCacheSchedulerGoldenSummary(input: try requiredObject(
            object["scheduler"],
            "Scheduler/cache fixture missing scheduler"
        )),
        "management": try schedulerCacheManagementGoldenSummary(input: try requiredObject(
            object["management"],
            "Scheduler/cache fixture missing management"
        ))
    ])
}

func schedulerCacheBookUpdateGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let idByBookID = try seedSchedulerCacheBookUpdates(repository: repository, input: input)
    let pendingOrder = try repository.updateQueue(status: .pending).map(\.bookID)
    let claimed = try repository.claimNextBookUpdate(
        startedAt: try requiredString(input["claimStartedAt"], "Book update fixture missing claimStartedAt")
    )

    let finishes: [SchedulerCacheBookUpdateFinishSpec] = try decodeSmokeValue(
        input["finish"] ?? .array([]),
        "Book update fixture invalid finish list"
    )
    for finish in finishes {
        guard let id = idByBookID[finish.bookID] else {
            throw SmokeTestError.failed("Book update fixture finish references unknown bookID \(finish.bookID)")
        }
        try repository.finishBookUpdate(
            id: id,
            status: finish.status,
            finishedAt: finish.finishedAt,
            message: finish.message
        )
    }

    if let cancelValue = input["cancel"], cancelValue != .null {
        let cancel: SchedulerCacheBookUpdateCancelSpec = try decodeSmokeValue(
            cancelValue,
            "Book update fixture invalid cancel object"
        )
        guard let id = idByBookID[cancel.bookID] else {
            throw SmokeTestError.failed("Book update fixture cancel references unknown bookID \(cancel.bookID)")
        }
        try repository.cancelBookUpdate(id: id, message: cancel.message)
    }

    let logs: [BookUpdateLog] = try decodeSmokeValue(input["logs"] ?? .array([]), "Book update fixture invalid logs")
    for log in logs {
        try repository.saveBookUpdateLog(log)
    }
    let logFilterBookID = input["logFilterBookID"]?.stringValue

    return .object([
        "pendingBookIDs": .array(pendingOrder.map(JSONValue.string)),
        "claimed": claimed.map(bookUpdateQueueItemGoldenSummary) ?? .null,
        "succeededBookIDs": .array(try repository.updateQueue(status: .succeeded).map(\.bookID).map(JSONValue.string)),
        "failedBookIDs": .array(try repository.updateQueue(status: .failed).map(\.bookID).map(JSONValue.string)),
        "cancelledBookIDs": .array(try repository.updateQueue(status: .cancelled).map(\.bookID).map(JSONValue.string)),
        "failedMessages": .array(try repository.updateQueue(status: .failed).compactMap(\.message).map(JSONValue.string)),
        "allLogs": .array(try repository.bookUpdateLogs().map(bookUpdateLogGoldenSummary)),
        "filteredLogs": .array(try repository.bookUpdateLogs(bookID: logFilterBookID).map(bookUpdateLogGoldenSummary))
    ])
}

func schedulerCacheChapterCacheGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let idByChapterURL = try seedSchedulerCacheChapterQueue(repository: repository, input: input)

    if let pauseURL = input["pauseChapterURL"]?.stringValue, let id = idByChapterURL[pauseURL] {
        try repository.pauseChapterCache(id: id, message: input["pauseMessage"]?.stringValue)
    }
    let pendingAfterPause = try repository.chapterCacheQueue(status: .pending).map(\.chapterURL)

    if let resumeURL = input["resumeChapterURL"]?.stringValue, let id = idByChapterURL[resumeURL] {
        try repository.resumeChapterCache(
            id: id,
            enqueuedAt: try requiredString(input["resumeEnqueuedAt"], "Chapter cache fixture missing resumeEnqueuedAt")
        )
    }
    let claimed = try repository.claimNextChapterCache(
        startedAt: try requiredString(input["claimStartedAt"], "Chapter cache fixture missing claimStartedAt")
    )

    let finishes: [SchedulerCacheChapterFinishSpec] = try decodeSmokeValue(
        input["finish"] ?? .array([]),
        "Chapter cache fixture invalid finish list"
    )
    for finish in finishes {
        guard let id = idByChapterURL[finish.chapterURL] else {
            throw SmokeTestError.failed("Chapter cache fixture finish references unknown chapterURL \(finish.chapterURL)")
        }
        try repository.finishChapterCache(
            id: id,
            status: finish.status,
            finishedAt: finish.finishedAt,
            message: finish.message
        )
    }

    if let retryURL = input["retryChapterURL"]?.stringValue, let id = idByChapterURL[retryURL] {
        try repository.retryChapterCache(
            id: id,
            enqueuedAt: try requiredString(input["retryEnqueuedAt"], "Chapter cache fixture missing retryEnqueuedAt")
        )
    }
    if let cancelURL = input["cancelChapterURL"]?.stringValue, let id = idByChapterURL[cancelURL] {
        try repository.cancelChapterCache(id: id, message: input["cancelMessage"]?.stringValue)
    }

    try seedSchedulerCacheCachedChapters(repository: repository, value: input["cachedChapters"])
    let lookup: SchedulerCacheLookupSpec = try decodeSmokeValue(
        input["lookup"],
        "Chapter cache fixture missing lookup"
    )
    let offline = try repository.cachedChapter(bookID: lookup.bookID, chapterURL: lookup.chapterURL)
    let cachedBookID = try requiredString(input["cachedBookID"], "Chapter cache fixture missing cachedBookID")
    let cachedForBook = try repository.cachedChapters(bookID: cachedBookID)
    let totalBeforeCleanup = try repository.cacheByteCount()

    let cleanup: SchedulerCacheCleanupSpec = try decodeSmokeValue(
        input["cleanup"],
        "Chapter cache fixture missing cleanup"
    )
    let deletedOld = try repository.deleteCachedChapters(
        sourceID: cleanup.sourceID,
        cachedBefore: cleanup.cachedBefore
    )
    let pruned = try repository.pruneCachedChapters(
        maxTotalBytes: Int(input["pruneMaxBytes"]?.numberValue ?? 0)
    )

    return .object([
        "pendingAfterPauseURLs": .array(pendingAfterPause.map(JSONValue.string)),
        "claimed": claimed.map(chapterCacheQueueItemGoldenSummary) ?? .null,
        "retried": try retriedChapterCacheSummary(repository: repository, idByChapterURL: idByChapterURL, input: input),
        "cancelledURLs": .array(try repository.chapterCacheQueue(status: .cancelled).map(\.chapterURL).map(JSONValue.string)),
        "offlineLookup": offline.map(cachedChapterGoldenSummary) ?? .null,
        "cachedForBookURLs": .array(cachedForBook.map(\.chapterURL).map(JSONValue.string)),
        "totalByteCountBeforeCleanup": .number(Double(totalBeforeCleanup)),
        "deletedOldCount": .number(Double(deletedOld)),
        "prunedCount": .number(Double(pruned)),
        "remainingCachedIDs": .array(try repository.cachedChapters().map(\.id).map(JSONValue.string))
    ])
}

func schedulerCacheSchedulerGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    let policy: BackgroundSchedulerPolicy = try decodeSmokeValue(input["policy"], "Scheduler fixture missing policy")
    let bookUpdates: [BookUpdateQueueItem] = try decodeSmokeValue(
        input["bookUpdates"] ?? .array([]),
        "Scheduler fixture invalid bookUpdates"
    )
    let chapterCaches: [ChapterCacheQueueItem] = try decodeSmokeValue(
        input["chapterCaches"] ?? .array([]),
        "Scheduler fixture invalid chapterCaches"
    )
    let subscriptions: [SubscriptionRefreshQueueItem] = try decodeSmokeValue(
        input["subscriptionRefreshes"] ?? .array([]),
        "Scheduler fixture invalid subscriptionRefreshes"
    )
    let now = try expectValue(
        ISO8601DateFormatter().date(from: try requiredString(input["now"], "Scheduler fixture missing now")),
        "Scheduler fixture invalid now"
    )

    let plan = BackgroundScheduler(policy: policy).plan(
        bookUpdates: bookUpdates,
        chapterCaches: chapterCaches,
        subscriptionRefreshes: subscriptions,
        now: now
    )
    return try encodeSmokeValue(plan)
}

func schedulerCacheManagementGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    try MainActor.assumeIsolated { () throws -> JSONValue in
        let path = temporaryDatabasePath()
        defer { removeTemporaryDatabase(path: path) }

        let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
        let idByChapterURL = try seedSchedulerCacheChapterQueue(repository: repository, input: input)
        try seedSchedulerCacheCachedChapters(repository: repository, value: input["cachedChapters"])

        let viewModel = ChapterCacheManagementViewModel(repository: repository)
        try viewModel.load()
        let initialQueueURLs = viewModel.queueItems.map(\.chapterURL)
        let initialCachedIDs = viewModel.cachedChapters.map(\.id)
        let pendingSummaryCount = viewModel.queueSummaries.first { $0.status == .pending }?.count ?? 0

        viewModel.searchText = input["searchText"]?.stringValue ?? ""
        let filteredQueueURLs = viewModel.filteredQueueItems.map(\.chapterURL)
        let filteredCachedIDs = viewModel.filteredCachedChapters.map(\.id)
        viewModel.searchText = ""

        let pauseURL = try requiredString(input["pauseChapterURL"], "Cache management fixture missing pauseChapterURL")
        let pauseID = try expectValue(idByChapterURL[pauseURL], "Cache management pause URL missing")
        try viewModel.pauseQueueItem(id: pauseID, message: input["pauseMessage"]?.stringValue ?? "manual pause")
        let statusAfterPause = viewModel.queueItems.first { $0.id == pauseID }?.status.rawValue

        try viewModel.resumeQueueItem(
            id: pauseID,
            enqueuedAt: try requiredString(input["resumeEnqueuedAt"], "Cache management fixture missing resumeEnqueuedAt")
        )
        let statusAfterResume = viewModel.queueItems.first { $0.id == pauseID }?.status.rawValue

        try viewModel.retryQueueItem(
            id: pauseID,
            enqueuedAt: try requiredString(input["retryEnqueuedAt"], "Cache management fixture missing retryEnqueuedAt")
        )
        let retryCountAfterRetry = viewModel.queueItems.first { $0.id == pauseID }?.retryCount ?? 0

        let cancelURL = try requiredString(input["cancelChapterURL"], "Cache management fixture missing cancelChapterURL")
        let cancelID = try expectValue(idByChapterURL[cancelURL], "Cache management cancel URL missing")
        try viewModel.cancelQueueItem(id: cancelID, message: input["cancelMessage"]?.stringValue ?? "manual cancellation")
        let statusAfterCancel = viewModel.queueItems.first { $0.id == cancelID }?.status.rawValue

        let edit = try requiredObject(input["editCachedChapter"], "Cache management fixture missing editCachedChapter")
        var draft = try viewModel.draft(for: try requiredString(edit["id"], "Cache management edit missing id"))
        if let text = edit["text"]?.stringValue {
            draft.text = text
        }
        if let contentType = edit["contentType"]?.stringValue.flatMap(SourceChapterContentKind.init(rawValue:)) {
            draft.contentType = contentType
        }
        if let urls = edit["imageURLs"]?.arrayValue?.compactMap(\.stringValue) {
            draft.imageURLsText = urls.joined(separator: "\n")
        }
        try viewModel.saveDraft(draft)
        let editedChapter = try expectValue(
            try repository.cachedChapters().first { $0.id == draft.id },
            "Cache management edited chapter missing"
        )

        let deleteIDs = Set(input["deleteCachedIDs"]?.arrayValue?.compactMap(\.stringValue) ?? [])
        let deletedCount = try viewModel.deleteCachedChapters(ids: deleteIDs)
        let prunedCount = try viewModel.pruneCachedChapters(
            maxTotalBytes: Int(input["pruneMaxBytes"]?.numberValue ?? 0)
        )

        return .object([
            "initialQueueURLs": .array(initialQueueURLs.map(JSONValue.string)),
            "initialCachedIDs": .array(initialCachedIDs.map(JSONValue.string)),
            "pendingSummaryCount": .number(Double(pendingSummaryCount)),
            "filteredQueueURLs": .array(filteredQueueURLs.map(JSONValue.string)),
            "filteredCachedIDs": .array(filteredCachedIDs.map(JSONValue.string)),
            "statusAfterPause": statusAfterPause.map(JSONValue.string) ?? .null,
            "statusAfterResume": statusAfterResume.map(JSONValue.string) ?? .null,
            "retryCountAfterRetry": .number(Double(retryCountAfterRetry)),
            "statusAfterCancel": statusAfterCancel.map(JSONValue.string) ?? .null,
            "editedChapter": cachedChapterGoldenSummary(editedChapter),
            "deletedCount": .number(Double(deletedCount)),
            "prunedCount": .number(Double(prunedCount)),
            "remainingCachedIDs": .array(viewModel.cachedChapters.map(\.id).map(JSONValue.string))
        ])
    }
}

func seedSchedulerCacheBookUpdates(
    repository: CompatibilityRepository,
    input: [String: JSONValue]
) throws -> [String: String] {
    let enqueues: [SchedulerCacheBookUpdateEnqueueSpec] = try decodeSmokeValue(
        input["enqueue"] ?? .array([]),
        "Book update fixture invalid enqueue list"
    )
    var ids = [String: String]()
    for enqueue in enqueues {
        ids[enqueue.bookID] = try repository.enqueueBookUpdate(
            bookID: enqueue.bookID,
            priority: enqueue.priority,
            enqueuedAt: enqueue.enqueuedAt
        )
    }
    return ids
}

func seedSchedulerCacheChapterQueue(
    repository: CompatibilityRepository,
    input: [String: JSONValue]
) throws -> [String: String] {
    let enqueues: [SchedulerCacheChapterEnqueueSpec] = try decodeSmokeValue(
        input["enqueue"] ?? .array([]),
        "Chapter cache fixture invalid enqueue list"
    )
    var ids = [String: String]()
    for enqueue in enqueues {
        ids[enqueue.chapterURL] = try repository.enqueueChapterCache(
            bookID: enqueue.bookID,
            sourceID: enqueue.sourceID,
            chapterURL: enqueue.chapterURL,
            chapterTitle: enqueue.chapterTitle,
            priority: enqueue.priority,
            enqueuedAt: enqueue.enqueuedAt
        )
    }
    return ids
}

func seedSchedulerCacheCachedChapters(repository: CompatibilityRepository, value: JSONValue?) throws {
    let chapters: [CachedChapter] = try decodeSmokeValue(
        value ?? .array([]),
        "Chapter cache fixture invalid cachedChapters"
    )
    for chapter in chapters {
        try repository.saveCachedChapter(chapter)
    }
}

func retriedChapterCacheSummary(
    repository: CompatibilityRepository,
    idByChapterURL: [String: String],
    input: [String: JSONValue]
) throws -> JSONValue {
    guard let retryURL = input["retryChapterURL"]?.stringValue,
          let retryID = idByChapterURL[retryURL],
          let item = try repository.chapterCacheQueue().first(where: { $0.id == retryID }) else {
        return .null
    }
    return chapterCacheQueueItemGoldenSummary(item)
}

func bookUpdateQueueItemGoldenSummary(_ item: BookUpdateQueueItem) -> JSONValue {
    .object([
        "id": .string(item.id),
        "bookID": .string(item.bookID),
        "priority": .number(Double(item.priority)),
        "status": .string(item.status.rawValue),
        "enqueuedAt": .string(item.enqueuedAt),
        "startedAt": item.startedAt.map(JSONValue.string) ?? .null,
        "finishedAt": item.finishedAt.map(JSONValue.string) ?? .null,
        "message": item.message.map(JSONValue.string) ?? .null
    ])
}

func bookUpdateLogGoldenSummary(_ log: BookUpdateLog) -> JSONValue {
    .object([
        "id": .string(log.id),
        "bookID": .string(log.bookID),
        "status": .string(log.status.rawValue),
        "oldLatestChapterTitle": log.oldLatestChapterTitle.map(JSONValue.string) ?? .null,
        "newLatestChapterTitle": log.newLatestChapterTitle.map(JSONValue.string) ?? .null,
        "checkedAt": .string(log.checkedAt),
        "message": log.message.map(JSONValue.string) ?? .null
    ])
}

func chapterCacheQueueItemGoldenSummary(_ item: ChapterCacheQueueItem) -> JSONValue {
    .object([
        "id": .string(item.id),
        "bookID": .string(item.bookID),
        "sourceID": item.sourceID.map(JSONValue.string) ?? .null,
        "chapterURL": .string(item.chapterURL),
        "chapterTitle": item.chapterTitle.map(JSONValue.string) ?? .null,
        "priority": .number(Double(item.priority)),
        "status": .string(item.status.rawValue),
        "retryCount": .number(Double(item.retryCount)),
        "enqueuedAt": .string(item.enqueuedAt),
        "startedAt": item.startedAt.map(JSONValue.string) ?? .null,
        "finishedAt": item.finishedAt.map(JSONValue.string) ?? .null,
        "message": item.message.map(JSONValue.string) ?? .null
    ])
}

func cachedChapterGoldenSummary(_ chapter: CachedChapter) -> JSONValue {
    .object([
        "id": .string(chapter.id),
        "bookID": .string(chapter.bookID),
        "sourceID": chapter.sourceID.map(JSONValue.string) ?? .null,
        "chapterURL": .string(chapter.chapterURL),
        "chapterTitle": chapter.chapterTitle.map(JSONValue.string) ?? .null,
        "contentType": .string(chapter.contentType.rawValue),
        "text": .string(chapter.text),
        "imageURLs": .array(chapter.imageURLs.map(JSONValue.string)),
        "cachedAt": .string(chapter.cachedAt),
        "byteCount": .number(Double(chapter.byteCount))
    ])
}

func testSchedulerCacheAdvancedGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("scheduler-cache-advanced.seed", subdirectory: "Fixtures/golden"))
    guard let input = fixture["input"], let expected = fixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid scheduler/cache advanced golden fixture")
    }

    let actual = try schedulerCacheAdvancedGoldenSummary(input: input)
    let report = CompatibilityGoldenSuite().diff(expected: expected, actual: actual, kind: .field)
    try expect(
        report.isEmpty,
        "Scheduler/cache advanced golden fixture should not report diff: \(report.entries)"
    )
}

func testBookSourceManagementViewModel() throws {
    try MainActor.assumeIsolated {
        let path = temporaryDatabasePath()
        defer { removeTemporaryDatabase(path: path) }

        let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
        let viewModel = BookSourceManagementViewModel(repository: repository)
        try expect(
            BookSourceJSONDocument.readableContentTypes.contains(.data),
            "Book source UI should allow raw data file imports"
        )
        let summary = try viewModel.importBookSources(data: fixtureData("book-sources.seed"))

        try expect(summary.importedCount == 2, "Book source UI import count mismatch")
        try expect(summary.root == .array, "Book source UI import root mismatch")
        try expect(!summary.recoveredFromTruncatedJSON, "Book source UI complete import should not be recovered")
        try expect(summary.displayText == "已导入 2 个书源", "Book source UI import summary text mismatch")
        try expect(viewModel.lastImportSummary == summary, "Book source UI last import summary mismatch")
        try expect(viewModel.sources.count == 2, "Book source UI source count mismatch")
        try expect(viewModel.lastActionTraceTitle == "≡ 导入书源：2个", "Book source UI import trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "└导入书源完成:2" && $0.state == 1000 } == true,
            "Book source UI import trace completion mismatch"
        )

        viewModel.searchText = "Two"
        try expect(viewModel.filteredSources.count == 1, "Book source UI filter mismatch")
        try expect(viewModel.filteredSources.first?.name == "Synthetic Source Two", "Book source UI filter result mismatch")

        try viewModel.setEnabled(sourceID: "https://example.invalid/source", enabled: false)
        let disabledSource = try repository.bookSource(id: "https://example.invalid/source")
        try expect(disabledSource?.isEnabled == false, "Book source UI toggle did not persist")

        var draft = try viewModel.draft(for: "https://example.invalid/source")
        draft.name = "Synthetic Source Edited"
        draft.group = "edited group"
        draft.searchURL = "https://example.invalid/edited?q={{key}}"
        draft.exploreURL = "https://example.invalid/explore"
        draft.isEnabled = true
        draft.isExploreEnabled = false
        let editedID = try viewModel.saveDraft(draft)
        let editedSource = try expectValue(repository.bookSource(id: editedID), "Book source UI edited source missing")
        try expect(editedSource.name == "Synthetic Source Edited", "Book source UI draft name mismatch")
        try expect(editedSource.group == "edited group", "Book source UI draft group mismatch")
        try expect(editedSource.raw["searchUrl"] == .string("https://example.invalid/edited?q={{key}}"), "Book source UI draft searchUrl mismatch")
        try expect(editedSource.raw["exploreUrl"] == .string("https://example.invalid/explore"), "Book source UI draft exploreUrl mismatch")
        try expect(editedSource.raw["enabledExplore"] == .bool(false), "Book source UI draft enabledExplore mismatch")
        try expect(
            editedSource.raw["unknownCompatibilityField"] == .object(["mustPreserve": .bool(true)]),
            "Book source UI draft lost unknown field"
        )
        try expect(
            viewModel.lastActionTraceTitle == "≡ 保存书源：Synthetic Source Edited",
            "Book source UI save draft trace title mismatch"
        )
        try expect(
            viewModel.lastActionTrace?.events.contains {
                $0.message == "└保存书源完成:1" && $0.state == 1000
            } == true,
            "Book source UI save draft trace completion mismatch"
        )
        try expect(viewModel.groupSummaries.contains {
            $0.name == "edited group" && $0.totalCount == 1 && $0.enabledCount == 1
        }, "Book source UI group summary mismatch")
        let editedRow = try expectValue(
            viewModel.sources.first { $0.id == editedID },
            "Book source UI edited row missing"
        )
        try expect(editedRow.hasExploreURL, "Book source UI row should expose explore action")
        try expect(!editedRow.isExploreEnabled, "Book source UI row explore status mismatch")
        viewModel.searchText = "禁用发现"
        try expect(
            viewModel.filteredSources.map(\.id) == [editedID],
            "Book source UI disabled explore filter mismatch"
        )
        try viewModel.setExploreEnabled(sourceID: editedID, enabled: true)
        let exploreEnabledSource = try expectValue(repository.bookSource(id: editedID), "Book source UI explore source missing")
        try expect(
            exploreEnabledSource.raw["enabledExplore"] == .bool(true),
            "Book source UI explore toggle did not persist"
        )
        try expect(
            viewModel.sources.first { $0.id == editedID }?.isExploreEnabled == true,
            "Book source UI row explore toggle did not reload"
        )
        viewModel.searchText = "启用发现"
        try expect(
            viewModel.filteredSources.map(\.id) == [editedID],
            "Book source UI enabled explore filter mismatch"
        )
        viewModel.searchText = ""
        let searchRequest = try viewModel.searchRequest(sourceID: editedID)
        try expect(
            searchRequest.sourceID == "https://example.invalid/source",
            "Book source UI search request source id mismatch"
        )
        try expect(
            searchRequest.sourceName == "Synthetic Source Edited",
            "Book source UI search request source name mismatch"
        )
        try viewModel.setSourcesEnabled(
            sourceIDs: [editedID, "https://two.example.invalid/source"],
            enabled: false
        )
        try expect(viewModel.lastActionTraceTitle == "≡ 禁用书源：2个", "Book source UI batch disable trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "⇒批量禁用书源:2" } == true,
            "Book source UI batch disable trace start mismatch"
        )
        let batchDisabledSources = try repository.bookSourceRecords()
        try expect(
            batchDisabledSources.allSatisfy { !$0.source.isEnabled },
            "Book source UI batch disable did not persist"
        )
        try expect(
            viewModel.sources.allSatisfy { !$0.isEnabled },
            "Book source UI batch disable did not reload rows"
        )
        try viewModel.setSourcesEnabled(
            sourceIDs: [editedID, "https://two.example.invalid/source"],
            enabled: true
        )
        try expect(viewModel.lastActionTraceTitle == "≡ 启用书源：2个", "Book source UI batch enable trace title mismatch")
        let batchEnabledSources = try repository.bookSourceRecords()
        try expect(
            batchEnabledSources.allSatisfy(\.source.isEnabled),
            "Book source UI batch enable did not persist"
        )
        try viewModel.setSourcesExploreEnabled(
            sourceIDs: [editedID, "https://two.example.invalid/source"],
            enabled: false
        )
        try expect(viewModel.lastActionTraceTitle == "≡ 禁用发现：2个", "Book source UI batch disable explore trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "└批量禁用发现完成:2" && $0.state == 1000 } == true,
            "Book source UI batch disable explore trace completion mismatch"
        )
        let batchExploreDisabledSources = try repository.bookSourceRecords()
        try expect(
            batchExploreDisabledSources.allSatisfy { !$0.source.isExploreEnabled },
            "Book source UI batch disable explore did not persist"
        )
        try expect(
            viewModel.sources.allSatisfy { !$0.isExploreEnabled },
            "Book source UI batch disable explore did not reload rows"
        )
        try viewModel.setSourcesExploreEnabled(
            sourceIDs: [editedID, "https://two.example.invalid/source"],
            enabled: true
        )
        let batchExploreEnabledSources = try repository.bookSourceRecords()
        try expect(
            batchExploreEnabledSources.allSatisfy(\.source.isExploreEnabled),
            "Book source UI batch enable explore did not persist"
        )
        try viewModel.addSourcesToGroups(
            sourceIDs: [editedID, "https://two.example.invalid/source"],
            groups: "batch;Novel，batch"
        )
        try expect(viewModel.lastActionTraceTitle == "≡ 加入分组：2个", "Book source UI add group trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "⇒加入书源分组:batch,Novel,batch" } == true,
            "Book source UI add group trace start mismatch"
        )
        let batchGroupedEditedSource = try expectValue(
            repository.bookSource(id: editedID),
            "Book source UI grouped edited source missing"
        )
        let batchGroupedSecondSource = try expectValue(
            repository.bookSource(id: "https://two.example.invalid/source"),
            "Book source UI grouped second source missing"
        )
        try expect(
            batchGroupedEditedSource.group == "edited group,batch,Novel",
            "Book source UI batch add group edited mismatch"
        )
        try expect(
            batchGroupedSecondSource.group == "compatibility,batch,Novel",
            "Book source UI batch add group second mismatch"
        )
        try expect(
            viewModel.sources.first { $0.id == editedID }?.group == "edited group,batch,Novel",
            "Book source UI batch add group did not reload rows"
        )
        try expect(
            viewModel.groupSummaries.contains {
                $0.name == "batch" && $0.totalCount == 2 && $0.enabledCount == 2
            },
            "Book source UI split group summary batch mismatch"
        )
        try expect(
            viewModel.groupSummaries.contains {
                $0.name == "Novel" && $0.totalCount == 2 && $0.enabledCount == 2
            },
            "Book source UI split group summary Novel mismatch"
        )
        try expect(
            !viewModel.groupSummaries.contains { $0.name == "edited group,batch,Novel" },
            "Book source UI should not summarize joined multi-group strings as a single group"
        )
        try viewModel.removeSourcesFromGroups(
            sourceIDs: [editedID, "https://two.example.invalid/source"],
            groups: "batch；Novel"
        )
        try expect(viewModel.lastActionTraceTitle == "≡ 移出分组：2个", "Book source UI remove group trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "└移出书源分组完成:2" && $0.state == 1000 } == true,
            "Book source UI remove group trace completion mismatch"
        )
        let batchUngroupedEditedSource = try expectValue(
            repository.bookSource(id: editedID),
            "Book source UI ungrouped edited source missing"
        )
        let batchUngroupedSecondSource = try expectValue(
            repository.bookSource(id: "https://two.example.invalid/source"),
            "Book source UI ungrouped second source missing"
        )
        try expect(
            batchUngroupedEditedSource.group == "edited group",
            "Book source UI batch remove group edited mismatch"
        )
        try expect(
            batchUngroupedSecondSource.group == "compatibility",
            "Book source UI batch remove group second mismatch"
        )
        try expect(
            !viewModel.groupSummaries.contains { $0.name == "batch" || $0.name == "Novel" },
            "Book source UI batch remove group should update split summaries"
        )

        let movedTopOrder = try viewModel.moveSource(
            id: "https://two.example.invalid/source",
            placement: .top
        )
        try expect(viewModel.lastActionTraceTitle == "≡ 置顶书源：Synthetic Source Two", "Book source UI move-to-top trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "◇customOrder:\(movedTopOrder)" } == true,
            "Book source UI move-to-top trace order mismatch"
        )
        try expect(movedTopOrder < 0, "Book source UI move-to-top order mismatch")
        try expect(
            Array(viewModel.sources.map(\.id).prefix(2)) == [
                "https://two.example.invalid/source",
                editedID
            ],
            "Book source UI should move source row to top"
        )
        let movedTopSource = try repository.bookSource(id: "https://two.example.invalid/source")
        try expect(
            movedTopSource?.customOrder == movedTopOrder,
            "Book source UI move-to-top should persist customOrder"
        )

        let movedBottomOrder = try viewModel.moveSource(
            id: "https://two.example.invalid/source",
            placement: .bottom
        )
        try expect(viewModel.lastActionTraceTitle == "≡ 置底书源：Synthetic Source Two", "Book source UI move-to-bottom trace title mismatch")
        try expect(movedBottomOrder > movedTopOrder, "Book source UI move-to-bottom order mismatch")
        try expect(
            Array(viewModel.sources.map(\.id).suffix(2)) == [
                editedID,
                "https://two.example.invalid/source"
            ],
            "Book source UI should move source row to bottom"
        )
        let movedBottomSource = try repository.bookSource(id: "https://two.example.invalid/source")
        try expect(
            movedBottomSource?.customOrder == movedBottomOrder,
            "Book source UI move-to-bottom should persist customOrder"
        )

        let batchTopOrders = try viewModel.moveSources(
            sourceIDs: [editedID, "https://two.example.invalid/source"],
            placement: .top
        )
        try expect(viewModel.lastActionTraceTitle == "≡ 置顶书源：2个", "Book source UI batch move-to-top trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "└批量置顶书源完成:2" && $0.state == 1000 } == true,
            "Book source UI batch move-to-top trace completion mismatch"
        )
        let batchTopEditedSource = try expectValue(
            repository.bookSource(id: editedID),
            "Book source UI batch moved edited source missing"
        )
        let batchTopSecondSource = try expectValue(
            repository.bookSource(id: "https://two.example.invalid/source"),
            "Book source UI batch moved second source missing"
        )
        try expect(
            batchTopOrders[editedID] == batchTopEditedSource.customOrder,
            "Book source UI batch move-to-top edited customOrder mismatch"
        )
        try expect(
            batchTopOrders["https://two.example.invalid/source"] == batchTopSecondSource.customOrder,
            "Book source UI batch move-to-top second customOrder mismatch"
        )
        try expect(
            Array(viewModel.sources.map(\.id).prefix(2)) == [
                "https://two.example.invalid/source",
                editedID
            ],
            "Book source UI should batch move source rows to top using Android order"
        )

        let batchBottomOrders = try viewModel.moveSources(
            sourceIDs: [editedID, "https://two.example.invalid/source"],
            placement: .bottom
        )
        try expect(viewModel.lastActionTraceTitle == "≡ 置底书源：2个", "Book source UI batch move-to-bottom trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "└批量置底书源完成:2" && $0.state == 1000 } == true,
            "Book source UI batch move-to-bottom trace completion mismatch"
        )
        let batchBottomEditedSource = try expectValue(
            repository.bookSource(id: editedID),
            "Book source UI batch bottom edited source missing"
        )
        let batchBottomSecondSource = try expectValue(
            repository.bookSource(id: "https://two.example.invalid/source"),
            "Book source UI batch bottom second source missing"
        )
        try expect(
            batchBottomOrders[editedID] == batchBottomEditedSource.customOrder,
            "Book source UI batch move-to-bottom edited customOrder mismatch"
        )
        try expect(
            batchBottomOrders["https://two.example.invalid/source"] == batchBottomSecondSource.customOrder,
            "Book source UI batch move-to-bottom second customOrder mismatch"
        )
        try expect(
            Array(viewModel.sources.map(\.id).suffix(2)) == [
                "https://two.example.invalid/source",
                editedID
            ],
            "Book source UI should batch move source rows to bottom using Android order"
        )

        let loginSourceID = try repository.saveBookSource(BookSourceEnvelope(raw: [
            "bookSourceName": .string("Login UI Source"),
            "bookSourceUrl": .string("https://login-ui.example.invalid/source"),
            "loginUrl": .string("/account/login"),
            "enabled": .bool(true)
        ]), storageID: "login-ui-source")
        try viewModel.load()
        try expect(
            viewModel.sources.first { $0.id == loginSourceID }?.hasWebLoginURL == true,
            "Book source UI should expose login action for sources with loginUrl"
        )
        let loginRequest = try expectValue(
            try viewModel.webLoginRequest(sourceID: loginSourceID),
            "Book source UI login request missing"
        )
        try expect(
            loginRequest.sourceID == "https://login-ui.example.invalid/source",
            "Book source UI login request source id mismatch"
        )
        try expect(
            loginRequest.loginURL.absoluteString == "https://login-ui.example.invalid/account/login",
            "Book source UI should resolve relative loginUrl"
        )
        var loginCookieStore = SourceCookieStore()
        loginCookieStore.setCookie(name: "session", value: "abc", sourceID: loginRequest.sourceID)
        loginCookieStore.setCookie(name: "storage", value: "id", sourceID: loginSourceID)
        try viewModel.saveCookieStore(loginCookieStore)
        let storedLoginCookies = try viewModel.cookieStore().cookies(for: loginRequest.sourceID)
        try expect(
            storedLoginCookies["session"] == "abc",
            "Book source UI should persist web login cookies"
        )
        let storedStorageIDCookies = try viewModel.cookieStore().cookies(for: loginSourceID)
        try expect(
            storedStorageIDCookies["storage"] == "id",
            "Book source UI should persist storage-id login cookies"
        )
        try viewModel.clearCookies(sourceID: loginSourceID)
        let clearedLoginCookieStore = try viewModel.cookieStore()
        try expect(
            clearedLoginCookieStore.cookies(for: loginRequest.sourceID).isEmpty,
            "Book source UI should clear URL-keyed login cookies"
        )
        try expect(
            clearedLoginCookieStore.cookies(for: loginSourceID).isEmpty,
            "Book source UI should clear storage-id login cookies"
        )
        var loginTrace = SourceTrace()
        loginTrace.recordParse(sourceID: loginRequest.sourceID, message: "webLoginManualCompletion")
        viewModel.recordManualTrace(loginTrace)
        try expect(
            viewModel.lastDebugTraceRows.contains { $0.detail.contains("webLoginManualCompletion") },
            "Book source UI should expose web login trace rows"
        )
        try viewModel.createGroupFromUngrouped("fresh group")
        let newlyGroupedLoginSource = try expectValue(
            repository.bookSource(id: loginSourceID),
            "Book source UI newly grouped login source missing"
        )
        try expect(
            newlyGroupedLoginSource.group == "fresh group",
            "Book source UI group manager should assign no-group sources"
        )
        try expect(
            viewModel.groupSummaries.contains { $0.name == "fresh group" && $0.totalCount == 1 },
            "Book source UI group manager add summary mismatch"
        )
        try viewModel.renameGroup("fresh group", to: "renamed group")
        let renamedLoginSource = try expectValue(
            repository.bookSource(id: loginSourceID),
            "Book source UI renamed login source missing"
        )
        try expect(
            renamedLoginSource.group == "renamed group",
            "Book source UI group manager should rename source groups"
        )
        try expect(
            !viewModel.groupSummaries.contains { $0.name == "fresh group" }
                && viewModel.groupSummaries.contains { $0.name == "renamed group" && $0.totalCount == 1 },
            "Book source UI group manager rename summary mismatch"
        )
        try viewModel.deleteGroup("renamed group")
        let deletedGroupLoginSource = try expectValue(
            repository.bookSource(id: loginSourceID),
            "Book source UI deleted group login source missing"
        )
        try expect(
            deletedGroupLoginSource.group == "",
            "Book source UI group manager should delete source groups"
        )
        viewModel.searchText = "未分组"
        try expect(
            viewModel.filteredSources.contains { $0.id == loginSourceID },
            "Book source UI Android no-group filter should include group-manager deleted groups"
        )
        viewModel.searchText = ""

        _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
            "bookSourceName": .string("Alpha Fast Source"),
            "bookSourceUrl": .string("https://alpha.sort.example.com/source"),
            "bookSourceGroup": .string("sort-test"),
            "enabled": .bool(true),
            "weight": .number(20),
            "lastUpdateTime": .number(200),
            "respondTime": .number(30)
        ]), storageID: "alpha-sort-source")
        _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
            "bookSourceName": .string("Beta Slow Source"),
            "bookSourceUrl": .string("https://beta.sort.example.com/source"),
            "bookSourceGroup": .string("sort-test"),
            "enabled": .bool(false),
            "weight": .number(10),
            "lastUpdateTime": .number(100),
            "respondTime": .number(90)
        ]), storageID: "beta-sort-source")
        _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
            "bookSourceName": .string("Broken URL Source"),
            "bookSourceUrl": .string("unsupported-url"),
            "bookSourceGroup": .string("sort-test"),
            "enabled": .bool(true),
            "lastUpdateTime": .number(300)
        ]), storageID: "broken-url-source")
        try viewModel.load()
        try expect(
            viewModel.sources.first { $0.id == "alpha-sort-source" }?.sourceHost == "example.com",
            "Book source UI should group subdomains by effective host"
        )
        viewModel.searchText = "group:sort-test"
        viewModel.sortMode = .weight
        viewModel.sortsAscending = true
        try expect(
            viewModel.filteredSources.map(\.id) == [
                "broken-url-source",
                "beta-sort-source",
                "alpha-sort-source"
            ],
            "Book source UI Android weight ascending sort mismatch"
        )
        viewModel.sortMode = .update
        try expect(
            viewModel.filteredSources.first?.id == "broken-url-source",
            "Book source UI Android update ascending should put newest source first"
        )
        viewModel.sortMode = .respond
        try expect(
            viewModel.filteredSources.map(\.id) == [
                "alpha-sort-source",
                "beta-sort-source",
                "broken-url-source"
            ],
            "Book source UI Android respond ascending sort mismatch"
        )
        viewModel.sortMode = .enabled
        try expect(
            Array(viewModel.filteredSources.map(\.id).prefix(2)) == [
                "alpha-sort-source",
                "broken-url-source"
            ],
            "Book source UI Android enabled ascending should put enabled sources first"
        )
        viewModel.sortsAscending = false
        try expect(
            viewModel.filteredSources.first?.id == "beta-sort-source",
            "Book source UI Android enabled descending should put disabled sources first"
        )
        viewModel.sortMode = .default
        viewModel.sortsAscending = true
        viewModel.searchText = "需要登录"
        try expect(
            viewModel.filteredSources.map(\.id) == ["login-ui-source"],
            "Book source UI Android login filter mismatch"
        )
        viewModel.searchText = "group:edited group"
        try expect(
            viewModel.filteredSources.map(\.id) == [editedID],
            "Book source UI Android group filter mismatch"
        )
        viewModel.searchText = "group:sort-test"
        viewModel.groupsByDomain = true
        try expect(
            viewModel.filteredSources.last?.id == "broken-url-source",
            "Book source UI Android domain grouping should place invalid hosts last"
        )
        viewModel.groupsByDomain = false
        viewModel.sortMode = .default
        viewModel.sortsAscending = true
        viewModel.searchText = ""
        try repository.deleteBookSource(id: "alpha-sort-source")
        try repository.deleteBookSource(id: "beta-sort-source")
        try repository.deleteBookSource(id: "broken-url-source")
        try viewModel.load()

        try viewModel.saveSourceVariable(sourceID: editedID, variable: "source-secret")
        let storedSourceVariable = try viewModel.sourceVariable(sourceID: editedID)
        try expect(
            storedSourceVariable == "source-secret",
            "Book source UI source variable did not persist"
        )
        let ruleVariables = try repository.bookSourceRuleVariables(sourceID: editedID)
        try expect(
            ruleVariables["sourceVariable"] == "source-secret",
            "Book source repository rule variable mismatch"
        )
        let debugResult = try viewModel.debugSource(sourceID: editedID, keyword: "needle")
        try expect(debugResult.request?.url == "https://example.invalid/edited?q=needle", "Book source UI debug URL mismatch")
        try expect(debugResult.trace.contains("method=GET"), "Book source UI debug trace method mismatch")
        try expect(debugResult.trace.contains("sourceVariableBytes=13"), "Book source UI debug source variable byte count mismatch")
        try expect(debugResult.trace.contains("status=[00:00.001] 校验成功"), "Book source UI debug status mismatch")
        try expect(debugResult.statusSummary?.displayText == "[00:00.001] 校验成功", "Book source UI status summary mismatch")
        try expect(debugResult.statusSummary?.state == 1000, "Book source UI status summary state mismatch")
        try expect(debugResult.checkResult?.status == .success, "Book source UI check result status mismatch")
        try expect(debugResult.checkResult?.issues.isEmpty == true, "Book source UI check result issue mismatch")
        try expect(
            debugResult.sourceTrace.events.contains { $0.phase == .request && $0.headers.isEmpty },
            "Book source UI source trace request mismatch"
        )
        try expect(viewModel.lastDebugResult == debugResult, "Book source UI last debug result mismatch")
        try expect(
            viewModel.lastDebugTraceRows.contains { $0.phase == .debug && $0.title == "校验成功" },
            "Book source UI debug trace rows should include success debug row"
        )
        try expect(
            viewModel.lastDebugTraceRows.contains { $0.phase == .request },
            "Book source UI debug trace rows should include request row"
        )
        try expect(
            viewModel.lastDebugTraceTitle == "≡ 校验书源：Synthetic Source Edited",
            "Book source UI debug trace publish title mismatch"
        )
        try expect(
            viewModel.lastDebugTrace?.events.contains { $0.phase == .debug && $0.message == "校验成功" && $0.state == 1000 } == true,
            "Book source UI debug trace publish event mismatch"
        )
        let firstDebugTraceRunID = viewModel.lastDebugTraceRunID

        let missingDebugResult = try viewModel.debugSource(sourceID: "https://two.example.invalid/source", keyword: "needle")
        try expect(missingDebugResult.request == nil, "Book source UI missing URL debug request mismatch")
        try expect(
            missingDebugResult.statusSummary?.displayText == "[00:00.001] 搜索URL为空",
            "Book source UI missing URL status mismatch"
        )
        try expect(
            missingDebugResult.checkResult?.issues.first?.group == "搜索链接规则为空",
            "Book source UI missing URL check group mismatch"
        )
        try expect(missingDebugResult.statusSummary?.isError == true, "Book source UI missing URL error flag mismatch")

        let runDebugBookURL = "https://ui-run-debug.example.invalid/book/1"
        let runDebugTocURL = "\(runDebugBookURL)/toc"
        let runDebugChapterURL = "\(runDebugBookURL)/chapter/1"
        let runDebugNextChapterURL = "\(runDebugBookURL)/chapter/2"
        let runDebugSourceID = try repository.saveBookSource(BookSourceEnvelope(raw: [
            "bookSourceName": .string("UI Run Debug Source"),
            "bookSourceUrl": .string("https://ui-run-debug.example.invalid/source"),
            "enabled": .bool(true),
            "searchUrl": .string("https://ui-run-debug.example.invalid/search?q={keyword}"),
            "exploreUrl": .string("https://ui-run-debug.example.invalid/explore/{explore}?page={pageNo}"),
            "bookUrl": .string("{{bookUrl}}?detail=1"),
            "tocUrl": .string("{{tocUrl}}"),
            "contentUrl": .string("{{chapterUrl}}"),
            "ruleSearch": .object([
                "bookList": .string("$.items[*]"),
                "name": .string("$.title"),
                "author": .string("$.author"),
                "bookUrl": .string("$.bookUrl")
            ]),
            "ruleExplore": .object([
                "bookList": .string("$.items[*]"),
                "name": .string("$.title"),
                "author": .string("$.author"),
                "bookUrl": .string("$.bookUrl")
            ]),
            "ruleBookInfo": .object([
                "name": .string("$.title"),
                "author": .string("$.author"),
                "tocUrl": .string("$.toc")
            ]),
            "ruleToc": .object([
                "chapterList": .string("$.chapters[*]"),
                "chapterName": .string("$.title"),
                "chapterUrl": .string("$.url"),
                "isVolume": .string("$.volume")
            ]),
            "ruleContent": .object([
                "content": .string("js:nextChapterUrl")
            ])
        ]))
        let runDebugResponses = [
            "https://ui-run-debug.example.invalid/search?q=needle": SourceResponse(bodyString: """
            {
              "items": [
                {
                  "title": "UI Run Debug Book",
                  "author": "Debug Author",
                  "bookUrl": "\(runDebugBookURL)"
                }
              ]
            }
            """),
            "https://ui-run-debug.example.invalid/explore/rank?page=1": SourceResponse(bodyString: """
            {
              "items": [
                {
                  "title": "UI Run Debug Book",
                  "author": "Debug Author",
                  "bookUrl": "\(runDebugBookURL)"
                }
              ]
            }
            """),
            "\(runDebugBookURL)?detail=1": SourceResponse(bodyString: """
            {
              "title": "UI Run Debug Book",
              "author": "Debug Author",
              "toc": "\(runDebugTocURL)"
            }
            """),
            runDebugTocURL: SourceResponse(bodyString: """
            {
              "chapters": [
                {"title": "Debug Volume", "url": "", "volume": true},
                {"title": "Debug Chapter 1", "url": "\(runDebugChapterURL)"},
                {"title": "Debug Chapter 2", "url": "\(runDebugNextChapterURL)"}
              ]
            }
            """),
            runDebugChapterURL: SourceResponse(bodyString: """
            {
              "paragraphs": ["debug content"]
            }
            """)
        ]
        let searchRunDebug = try viewModel.runSourceDebug(
            sourceID: runDebugSourceID,
            key: "needle",
            transport: MockSourceTransport(responses: runDebugResponses)
        )
        try expect(searchRunDebug.request == nil, "Book source UI run debug should store requests in source trace")
        try expect(searchRunDebug.trace.contains("debugMode=search"), "Book source UI run debug search mode mismatch")
        try expect(searchRunDebug.trace.contains("requestCount=4"), "Book source UI run debug search request count mismatch")
        try expect(
            searchRunDebug.sourceTrace.events.filter { $0.phase == .request }.compactMap(\.url) == [
                "https://ui-run-debug.example.invalid/search?q=needle",
                "\(runDebugBookURL)?detail=1",
                runDebugTocURL,
                runDebugChapterURL
            ],
            "Book source UI run debug search request order mismatch"
        )
        try expect(
            searchRunDebug.sourceTrace.events.last { $0.phase == .debug }?.message == "︽正文页解析完成",
            "Book source UI run debug search final message mismatch"
        )
        try expect(
            searchRunDebug.sourceTrace.events.contains { $0.phase == .debug && $0.message == "┌获取章节名称" }
                && searchRunDebug.sourceTrace.events.contains { $0.phase == .debug && $0.message == "└Debug Chapter 1" },
            "Book source UI run debug search chapter title trace mismatch"
        )
        try expect(
            viewModel.lastDebugResult == searchRunDebug,
            "Book source UI run debug should update last debug result"
        )
        try expect(
            viewModel.lastDebugTraceTitle == "≡ 调试书源：UI Run Debug Source",
            "Book source UI run debug publish title mismatch"
        )
        try expect(
            viewModel.lastDebugTraceRunID > firstDebugTraceRunID,
            "Book source UI run debug should advance published trace run id"
        )

        let searchTocBookURL = "https://ui-run-debug-search-toc.example.invalid/book/1"
        let searchTocURL = "\(searchTocBookURL)/toc-from-search"
        let searchTocChapterURL = "\(searchTocBookURL)/chapter/1"
        let searchTocSourceID = try repository.saveBookSource(BookSourceEnvelope(raw: [
            "bookSourceName": .string("UI Run Debug Search TOC Source"),
            "bookSourceUrl": .string("https://ui-run-debug-search-toc.example.invalid/source"),
            "enabled": .bool(true),
            "searchUrl": .string("https://ui-run-debug-search-toc.example.invalid/search?q={keyword}"),
            "tocUrl": .string("{{tocUrl}}"),
            "contentUrl": .string("{{chapterUrl}}"),
            "ruleSearch": .object([
                "bookList": .string("$.items[*]"),
                "name": .string("$.title"),
                "author": .string("$.author"),
                "bookUrl": .string("$.bookUrl"),
                "tocUrl": .string("$.tocUrl")
            ]),
            "ruleToc": .object([
                "chapterList": .string("$.chapters[*]"),
                "chapterName": .string("$.title"),
                "chapterUrl": .string("$.url")
            ]),
            "ruleContent": .object([
                "content": .string("$.paragraphs[*]")
            ])
        ]))
        let searchTocRunDebug = try viewModel.runSourceDebug(
            sourceID: searchTocSourceID,
            key: "needle",
            transport: MockSourceTransport(responses: [
                "https://ui-run-debug-search-toc.example.invalid/search?q=needle": SourceResponse(bodyString: """
                {"items":[{"title":"TOC Search Debug Book","author":"Debug Author","bookUrl":"\(searchTocBookURL)","tocUrl":"\(searchTocURL)"}]}
                """),
                searchTocURL: SourceResponse(bodyString: """
                {"chapters":[{"title":"TOC Search Chapter","url":"\(searchTocChapterURL)"}]}
                """),
                searchTocChapterURL: SourceResponse(bodyString: """
                {"paragraphs":["toc search debug content"]}
                """)
            ])
        )
        try expect(searchTocRunDebug.trace.contains("debugMode=search"), "Book source UI search tocUrl debug mode mismatch")
        try expect(
            searchTocRunDebug.sourceTrace.events.filter { $0.phase == .request }.compactMap(\.url) == [
                "https://ui-run-debug-search-toc.example.invalid/search?q=needle",
                searchTocURL,
                searchTocChapterURL
            ],
            "Book source UI search tocUrl debug request order mismatch"
        )
        try expect(
            searchTocRunDebug.sourceTrace.events.contains { $0.phase == .debug && $0.message == "≡已获取目录链接,跳过详情页" },
            "Book source UI search tocUrl debug should skip detail trace"
        )
        try expect(
            !searchTocRunDebug.sourceTrace.events.contains { $0.phase == .debug && $0.message == "︾开始解析详情页" },
            "Book source UI search tocUrl debug should not parse detail"
        )

        let exploreRunDebug = try viewModel.runSourceDebug(
            sourceID: runDebugSourceID,
            key: "分类::rank",
            transport: MockSourceTransport(responses: runDebugResponses)
        )
        try expect(exploreRunDebug.trace.contains("debugMode=explore"), "Book source UI run debug explore mode mismatch")
        try expect(
            exploreRunDebug.sourceTrace.events.filter { $0.phase == .request }.compactMap(\.url) == [
                "https://ui-run-debug.example.invalid/explore/rank?page=1",
                "\(runDebugBookURL)?detail=1",
                runDebugTocURL,
                runDebugChapterURL
            ],
            "Book source UI run debug explore request order mismatch"
        )
        try expect(
            exploreRunDebug.sourceTrace.events.contains { $0.phase == .debug && $0.message == "⇒开始访问发现页:rank" },
            "Book source UI run debug explore start trace mismatch"
        )
        try expect(
            exploreRunDebug.sourceTrace.events.contains { $0.phase == .debug && $0.message == "︾开始解析发现页" }
                && exploreRunDebug.sourceTrace.events.contains { $0.phase == .debug && $0.message == "︽发现页解析完成" },
            "Book source UI run debug explore parse trace mismatch"
        )
        try expect(
            exploreRunDebug.sourceTrace.events.last { $0.phase == .debug }?.message == "︽正文页解析完成",
            "Book source UI run debug explore final trace mismatch"
        )

        let detailRunDebug = try viewModel.runSourceDebug(
            sourceID: runDebugSourceID,
            key: runDebugBookURL,
            transport: MockSourceTransport(responses: runDebugResponses)
        )
        try expect(detailRunDebug.trace.contains("debugMode=detail"), "Book source UI run debug detail mode mismatch")
        try expect(
            detailRunDebug.sourceTrace.events.filter { $0.phase == .request }.compactMap(\.url) == [
                "\(runDebugBookURL)?detail=1",
                runDebugTocURL,
                runDebugChapterURL
            ],
            "Book source UI run debug detail request order mismatch"
        )

        let tocRunDebug = try viewModel.runSourceDebug(
            sourceID: runDebugSourceID,
            key: "++\(runDebugTocURL)",
            transport: MockSourceTransport(responses: runDebugResponses)
        )
        try expect(tocRunDebug.trace.contains("debugMode=toc"), "Book source UI run debug toc mode mismatch")
        try expect(
            tocRunDebug.sourceTrace.events.filter { $0.phase == .request }.compactMap(\.url) == [
                runDebugTocURL,
                runDebugChapterURL
            ],
            "Book source UI run debug toc request order mismatch"
        )
        try expect(
            tocRunDebug.sourceTrace.events.contains { $0.phase == .debug && $0.message == "⇒开始访问目录页:\(runDebugTocURL)" },
            "Book source UI run debug toc start trace mismatch"
        )
        try expect(
            tocRunDebug.sourceTrace.events.contains { $0.phase == .debug && $0.message == "└Debug Chapter 1" },
            "Book source UI run debug toc content chapter title trace mismatch"
        )
        try expect(
            tocRunDebug.sourceTrace.events.contains {
                $0.phase == .debug && $0.message == "└正文长度:\(runDebugNextChapterURL.count)"
            },
            "Book source UI run debug toc should expose Android nextChapterUrl to content rules"
        )

        let contentRunDebug = try viewModel.runSourceDebug(
            sourceID: runDebugSourceID,
            key: "--\(runDebugChapterURL)",
            transport: MockSourceTransport(responses: runDebugResponses)
        )
        try expect(contentRunDebug.trace.contains("debugMode=content"), "Book source UI run debug content mode mismatch")
        try expect(
            contentRunDebug.sourceTrace.events.filter { $0.phase == .request }.compactMap(\.url) == [
                runDebugChapterURL
            ],
            "Book source UI run debug content request order mismatch"
        )
        try expect(
            contentRunDebug.sourceTrace.events.contains { $0.phase == .debug && $0.message == "⇒开始访问正文页:\(runDebugChapterURL)" },
            "Book source UI run debug content start trace mismatch"
        )
        try expect(
            contentRunDebug.sourceTrace.events.contains { $0.phase == .debug && $0.message == "└调试" },
            "Book source UI run debug content chapter title trace mismatch"
        )

        let failingRunDebugSourceID = try repository.saveBookSource(BookSourceEnvelope(raw: [
            "bookSourceName": .string("UI Run Debug Missing URL Source"),
            "bookSourceUrl": .string("https://ui-run-debug-missing-url.example.invalid/source"),
            "enabled": .bool(true)
        ]))
        let failingRunDebug = try viewModel.runSourceDebug(
            sourceID: failingRunDebugSourceID,
            key: "https://ui-run-debug-missing-url.example.invalid/book/1",
            transport: MockSourceTransport(responses: [:])
        )
        try expect(
            failingRunDebug.trace.contains("debugMode=failed"),
            "Book source UI failing run debug mode mismatch"
        )
        try expect(
            failingRunDebug.sourceTrace.events.contains {
                $0.phase == .debug
                    && $0.message.hasPrefix("└调试失败:")
                    && $0.state == -1
            },
            "Book source UI failing run debug should publish readable failure trace"
        )
        try expect(
            failingRunDebug.statusSummary?.isError == true,
            "Book source UI failing run debug status should be error"
        )

        let checkBookURL = "https://ui-check.example.invalid/book/1"
        let checkChapterURL = "\(checkBookURL)/chapter/1"
        let checkSourceID = try repository.saveBookSource(BookSourceEnvelope(raw: [
            "bookSourceName": .string("UI Check Source"),
            "bookSourceUrl": .string("https://ui-check.example.invalid/source"),
            "bookSourceGroup": .string("compatibility,搜索失效,搜索链接规则为空"),
            "enabled": .bool(true),
            "searchUrl": .string("https://ui-check.example.invalid/search?q={keyword}"),
            "bookUrl": .string("{{bookUrl}}?detail=1"),
            "tocUrl": .string("{{bookUrl}}/toc"),
            "contentUrl": .string("{{chapterUrl}}"),
            "unknownCompatibilityField": .string("preserve-ui-check"),
            "ruleSearch": .object([
                "bookList": .string("$.items[*]"),
                "name": .string("$.title"),
                "author": .string("$.author"),
                "bookUrl": .string("$.bookUrl")
            ]),
            "ruleBookInfo": .object([
                "name": .string("$.title"),
                "author": .string("$.author")
            ]),
            "ruleToc": .object([
                "chapterList": .string("$.chapters[*]"),
                "chapterName": .string("$.title"),
                "chapterUrl": .string("$.url")
            ]),
            "ruleContent": .object([
                "content": .string("$.paragraphs[*]")
            ])
        ]))
        viewModel.updateCheckOptions(BookSourceCheckOptions(
            keyword: "needle",
            timeoutMilliseconds: 0,
            checkSearch: false,
            checkDiscovery: false,
            checkInfo: false,
            checkToc: true,
            checkContent: true,
            writesSourceComment: false
        ))
        try expect(viewModel.checkOptions.keyword == "needle", "Book source UI check option keyword mismatch")
        try expect(viewModel.checkOptions.timeoutMilliseconds == 1_000, "Book source UI check option timeout normalization mismatch")
        try expect(viewModel.checkOptions.checkSearch == true, "Book source UI check option should keep one entry check enabled")
        try expect(viewModel.checkOptions.checkDiscovery == false, "Book source UI check option discovery normalization mismatch")
        try expect(viewModel.checkOptions.checkInfo == false, "Book source UI check option info mismatch")
        try expect(viewModel.checkOptions.checkToc == false, "Book source UI check option toc should require info")
        try expect(viewModel.checkOptions.checkContent == false, "Book source UI check option content should require toc")
        try expect(viewModel.checkOptions.writesSourceComment == false, "Book source UI check option comment mismatch")
        let persistedCheckSettings = try expectValue(repository.appSettings(), "Book source UI check options should persist app settings")
        try expect(
            persistedCheckSettings.raw["bookSourceCheck"]?.objectValue?["keyword"] == .string("needle"),
            "Book source UI persisted check option keyword mismatch"
        )
        try expect(
            persistedCheckSettings.raw["bookSourceCheck"]?.objectValue?["checkDomain"] == .bool(false),
            "Book source UI persisted check option domain mismatch"
        )
        try expect(
            persistedCheckSettings.raw["bookSourceCheck"]?.objectValue?["wSourceComment"] == .bool(false),
            "Book source UI persisted check option comment alias mismatch"
        )
        let reloadedCheckViewModel = BookSourceManagementViewModel(repository: repository)
        try reloadedCheckViewModel.load()
        try expect(
            reloadedCheckViewModel.checkOptions == viewModel.checkOptions,
            "Book source UI check options should reload from repository"
        )
        let domainOnlyPath = temporaryDatabasePath()
        defer { removeTemporaryDatabase(path: domainOnlyPath) }
        let domainOnlyRepository = try CompatibilityRepository(queue: CompatibilityDatabase(path: domainOnlyPath).openQueue())
        let domainOnlyViewModel = BookSourceManagementViewModel(repository: domainOnlyRepository)
        domainOnlyViewModel.updateCheckOptions(BookSourceCheckOptions(
            keyword: "domain-only",
            timeoutMilliseconds: 2_000,
            checkDomain: true,
            checkSearch: false,
            checkDiscovery: false,
            checkInfo: true,
            checkToc: true,
            checkContent: true
        ))
        try expect(domainOnlyViewModel.checkOptions.checkDomain == true, "Book source UI domain-only option domain mismatch")
        try expect(domainOnlyViewModel.checkOptions.checkSearch == false, "Book source UI domain-only option search mismatch")
        try expect(domainOnlyViewModel.checkOptions.checkDiscovery == false, "Book source UI domain-only option discovery mismatch")
        try expect(domainOnlyViewModel.checkOptions.checkInfo == false, "Book source UI domain-only option should disable info")
        try expect(domainOnlyViewModel.checkOptions.checkToc == false, "Book source UI domain-only option should disable toc")
        try expect(domainOnlyViewModel.checkOptions.checkContent == false, "Book source UI domain-only option should disable content")
        let configuredCheckResult = try viewModel.checkSource(
            sourceID: checkSourceID,
            transport: MockSourceTransport(responses: [
                "https://ui-check.example.invalid/search?q=needle": SourceResponse(bodyString: """
                {
                  "items": [
                    {
                      "title": "UI Check Book",
                      "author": "UI Author",
                      "bookUrl": "\(checkBookURL)"
                    }
                  ]
                }
                """)
            ])
        )
        try expect(configuredCheckResult.checkResult?.status == .success, "Book source UI configured check status mismatch")
        try expect(configuredCheckResult.trace.contains("requestCount=1"), "Book source UI configured check request count mismatch")
        let checkResult = try viewModel.checkSource(
            sourceID: checkSourceID,
            transport: MockSourceTransport(responses: [
                "https://ui-check.example.invalid/search?q=needle": SourceResponse(bodyString: """
                {
                  "items": [
                    {
                      "title": "UI Check Book",
                      "author": "UI Author",
                      "bookUrl": "\(checkBookURL)"
                    }
                  ]
                }
                """),
                "\(checkBookURL)?detail=1": SourceResponse(bodyString: """
                {
                  "title": "UI Check Book",
                  "author": "UI Author"
                }
                """),
                "\(checkBookURL)/toc": SourceResponse(bodyString: """
                {
                  "chapters": [
                    {"title": "Chapter 1", "url": "\(checkChapterURL)"}
                  ]
                }
                """),
                checkChapterURL: SourceResponse(bodyString: """
                {
                  "paragraphs": ["checked content"]
                }
                """)
            ]),
            options: BookSourceCheckOptions(keyword: "needle")
        )
        try expect(checkResult.request == nil, "Book source UI full check should use source trace requests")
        try expect(checkResult.checkResult?.status == .success, "Book source UI full check status mismatch")
        try expect(checkResult.checkResult?.issues.isEmpty == true, "Book source UI full check issues mismatch")
        try expect(checkResult.statusSummary?.displayText.contains("校验成功") == true, "Book source UI full check status summary mismatch")
        try expect(checkResult.trace.contains("checkStatus=success"), "Book source UI full check trace status mismatch")
        try expect(checkResult.trace.contains("requestCount=4"), "Book source UI full check request count mismatch")
        try expect(viewModel.lastDebugResult == checkResult, "Book source UI full check last result mismatch")
        try expect(
            viewModel.lastDebugTraceRows.filter { $0.phase == .request }.count == 4,
            "Book source UI full check trace row request count mismatch"
        )
        let checkedSource = try expectValue(repository.bookSource(id: checkSourceID), "Book source UI checked source missing")
        try expect(checkedSource.raw["bookSourceGroup"] == .string("compatibility"), "Book source UI full check should clear managed groups")
        try expect(checkedSource.raw["respondTime"] != nil, "Book source UI full check should write respondTime")
        try expect(
            checkedSource.raw["unknownCompatibilityField"] == .string("preserve-ui-check"),
            "Book source UI full check lost unknown field"
        )
        try expect(
            checkResult.sourceTrace.events.contains { $0.phase == .debug && $0.message == "校验成功" && $0.state == 1000 },
            "Book source UI full check source trace success mismatch"
        )
        try expect(
            viewModel.lastDebugTraceTitle == "≡ 校验书源：UI Check Source",
            "Book source UI full check publish title mismatch"
        )
        try expect(
            viewModel.lastDebugTrace?.events.filter { $0.phase == .request }.count == 4,
            "Book source UI full check published trace request count mismatch"
        )
        let batchWarningID = try repository.saveBookSource(BookSourceEnvelope(raw: [
            "bookSourceName": .string("UI Batch Warning Source"),
            "bookSourceUrl": .string("https://ui-batch-warning.example.invalid/source"),
            "bookSourceGroup": .string("compatibility,搜索失效"),
            "enabled": .bool(true),
            "unknownCompatibilityField": .string("preserve-batch-warning")
        ]))
        let batchSummary = try viewModel.checkSources(
            sourceIDs: [checkSourceID, batchWarningID, checkSourceID],
            transport: MockSourceTransport(responses: [
                "https://ui-check.example.invalid/search?q=needle": SourceResponse(bodyString: """
                {
                  "items": [
                    {
                      "title": "UI Check Book",
                      "author": "UI Author",
                      "bookUrl": "\(checkBookURL)"
                    }
                  ]
                }
                """),
                "\(checkBookURL)?detail=1": SourceResponse(bodyString: """
                {
                  "title": "UI Check Book",
                  "author": "UI Author"
                }
                """),
                "\(checkBookURL)/toc": SourceResponse(bodyString: """
                {
                  "chapters": [
                    {"title": "Chapter 1", "url": "\(checkChapterURL)"}
                  ]
                }
                """),
                checkChapterURL: SourceResponse(bodyString: """
                {
                  "paragraphs": ["checked content"]
                }
                """)
            ]),
            options: BookSourceCheckOptions(keyword: "needle", checkDiscovery: false)
        )
        try expect(batchSummary.requestedCount == 2, "Book source UI batch check should de-duplicate IDs")
        try expect(batchSummary.checkedCount == 2, "Book source UI batch checked count mismatch")
        try expect(batchSummary.successCount == 2, "Book source UI batch success count mismatch")
        try expect(batchSummary.failedCount == 0, "Book source UI batch failed count mismatch")
        try expect(batchSummary.warningCount == 1, "Book source UI batch warning count mismatch")
        try expect(viewModel.lastCheckSummary == batchSummary, "Book source UI batch last summary mismatch")
        try expect(
            viewModel.lastDebugResult?.sourceID == batchWarningID,
            "Book source UI batch last debug result should use final checked source"
        )
        try expect(
            viewModel.lastDebugTraceTitle == "≡ 批量校验书源：2个",
            "Book source UI batch check publish title mismatch"
        )
        try expect(
            viewModel.lastDebugTrace?.events.contains { $0.message == "校验成功" && $0.state == 1000 } == true,
            "Book source UI batch check published trace success mismatch"
        )
        let batchWarningSource = try expectValue(repository.bookSource(id: batchWarningID), "Book source UI batch warning source missing")
        try expect(
            batchWarningSource.raw["bookSourceGroup"] == .string("compatibility,搜索链接规则为空"),
            "Book source UI batch warning group mismatch"
        )
        try expect(
            batchWarningSource.raw["unknownCompatibilityField"] == .string("preserve-batch-warning"),
            "Book source UI batch warning lost unknown field"
        )
        try viewModel.deleteSources(ids: [
            runDebugSourceID,
            failingRunDebugSourceID,
            searchTocSourceID,
            checkSourceID,
            batchWarningID,
            loginSourceID
        ])
        try expect(viewModel.sources.count == 2, "Book source UI full check cleanup mismatch")

        let conflictData = try RoundTrip.encodeArray([
            .object([
                "bookSourceName": .string("Synthetic Source Edited"),
                "bookSourceUrl": .string("https://example.invalid/source"),
                "bookSourceGroup": .string("edited group"),
                "enabled": .bool(true)
            ]),
            .object([
                "bookSourceName": .string("Brand New Source"),
                "bookSourceUrl": .string("https://new.example.invalid/source"),
                "bookSourceGroup": .string("new group"),
                "enabled": .bool(true)
            ])
        ])
        let conflicts = try viewModel.previewImportConflicts(data: conflictData)
        try expect(conflicts.count == 2, "Book source UI conflict preview count mismatch")
        try expect(
            conflicts.first { $0.id == "https://example.invalid/source" }?.resolution == .overwrite,
            "Book source UI conflict overwrite mismatch"
        )
        try expect(
            conflicts.first { $0.id == "https://new.example.invalid/source" }?.resolution == .create,
            "Book source UI conflict create mismatch"
        )

        let exported = try viewModel.exportBookSources()
        let exportedCollection = try BookSourceCollection(data: exported)
        try expect(exportedCollection.sources.count == 2, "Book source UI export count mismatch")

        let selectedExport = try viewModel.exportBookSources(sourceIDs: ["https://two.example.invalid/source"])
        let selectedExportCollection = try BookSourceCollection(data: selectedExport)
        try expect(selectedExportCollection.sources.count == 1, "Book source UI selected export count mismatch")
        try expect(
            selectedExportCollection.sources.first?.sourceURL == "https://two.example.invalid/source",
            "Book source UI selected export source mismatch"
        )
        let selectedDocument = try viewModel.exportBookSourcesDocument(sourceIDs: ["https://two.example.invalid/source"])
        let selectedDocumentCollection = try BookSourceCollection(data: selectedDocument.data)
        try expect(
            selectedDocumentCollection.sources.map(\.sourceURL) == ["https://two.example.invalid/source"],
            "Book source UI selected document export mismatch"
        )

        let document = try viewModel.exportBookSourcesDocument()
        let documentCollection = try BookSourceCollection(data: document.data)
        try expect(documentCollection.sources.count == 2, "Book source UI document export mismatch")

        try viewModel.deleteSources(ids: ["https://two.example.invalid/source"])
        try expect(viewModel.sources.count == 1, "Book source UI delete count mismatch")
        try expect(viewModel.lastActionTraceTitle == "≡ 删除书源：1个", "Book source UI delete trace title mismatch")
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "└删除书源完成:1" && $0.state == 1000 } == true,
            "Book source UI delete trace completion mismatch"
        )
        let deletedSource = try repository.bookSource(id: "https://two.example.invalid/source")
        try expect(deletedSource == nil, "Book source UI delete did not persist")

        let wrappedImportData = try RoundTrip.encodeValue(.object([
            "bookSources": .array([
                .object([
                    "bookSourceName": .string("Wrapped UI Source"),
                    "bookSourceUrl": .string("https://wrapped-ui.example.invalid/source"),
                    "enabled": .bool(true)
                ])
            ])
        ]))
        viewModel.importBookSources(document: BookSourceJSONDocument(data: wrappedImportData))
        try expect(viewModel.sources.count == 2, "Book source UI wrapped document import mismatch")

        let truncatedImportData = Data("""
        [
          {
            "bookSourceName": "Recovered UI Source One",
            "bookSourceUrl": "https://recovered-ui-one.example.invalid/source",
            "enabled": true
          },
          {
            "bookSourceName": "Recovered UI Source Two",
            "bookSourceUrl": "https://recovered-ui-two.example.invalid/source",
            "enabled": true
          },
          {
            "bookSourceName": "Broken UI Tail",
            "bookSourceUrl": "https://broken-ui-tail.example.invalid/source",
            "ruleContent": {"content": "unterminated
        """.utf8)
        let recoveredConflicts = try viewModel.previewImportConflicts(data: truncatedImportData)
        try expect(recoveredConflicts.count == 2, "Book source UI recovered conflict preview count mismatch")
        try expect(
            recoveredConflicts.map(\.id) == [
                "https://recovered-ui-one.example.invalid/source",
                "https://recovered-ui-two.example.invalid/source"
            ],
            "Book source UI recovered conflict preview IDs mismatch"
        )
        let recoveredSummary = try viewModel.importBookSources(data: truncatedImportData)
        try expect(recoveredSummary.importedCount == 2, "Book source UI recovered import count mismatch")
        try expect(
            recoveredSummary.recoveredFromTruncatedJSON,
            "Book source UI recovered import should mark truncated JSON"
        )
        try expect(
            recoveredSummary.displayText == "已导入 2 个书源，文件尾部不完整，已跳过损坏尾部。",
            "Book source UI recovered import summary text mismatch"
        )
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "◇文件尾部不完整，已跳过损坏尾部" && $0.state == -1 } == true,
            "Book source UI recovered import trace warning mismatch"
        )
        try expect(viewModel.lastImportSummary == recoveredSummary, "Book source UI recovered last summary mismatch")
        try expect(viewModel.sources.count == 4, "Book source UI recovered document import mismatch")
        let brokenTailSource = try repository.bookSource(id: "https://broken-ui-tail.example.invalid/source")
        try expect(
            brokenTailSource == nil,
            "Book source UI should not import broken truncated tail"
        )

        viewModel.importBookSources(document: BookSourceJSONDocument(data: Data("{}".utf8)))
        try expect(viewModel.sources.count == 4, "Book source UI invalid document should not import")
        try expect(
            viewModel.errorMessage == "不是书源：缺少 bookSourceUrl。",
            "Book source UI invalid document error mismatch"
        )

        viewModel.importBookSources(document: BookSourceJSONDocument(data: Data("not-json".utf8)))
        try expect(viewModel.errorMessage != nil, "Book source UI should report import errors")
    }
}

func testTtsEngineManagementViewModel() throws {
    try MainActor.assumeIsolated {
        let path = temporaryDatabasePath()
        defer { removeTemporaryDatabase(path: path) }

        let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
        let viewModel = TtsEngineManagementViewModel(repository: repository)
        let seed = try TtsEngineConfig(data: fixtureData("tts-engine.seed"))
        let androidAlias = try TtsEngineConfig(data: fixtureData("tts-engine-android-fields.seed"))
        let data = try RoundTrip.encodeArray([.object(seed.raw), .object(androidAlias.raw)])
        let summary = try viewModel.importEngines(data: data)

        try expect(summary.importedCount == 2, "TTS UI import count mismatch")
        try expect(viewModel.lastImportSummary == summary, "TTS UI last import summary mismatch")
        try expect(viewModel.engines.count == 2, "TTS UI engine count mismatch")

        viewModel.searchText = "Alias"
        try expect(viewModel.filteredEngines.count == 1, "TTS UI filter mismatch")
        try expect(viewModel.filteredEngines.first?.name == "Android Alias TTS", "TTS UI filter result mismatch")

        try viewModel.setEnabled(engineID: "Synthetic TTS", enabled: false)
        let disabledEngine = try repository.ttsEngine(id: "Synthetic TTS")
        try expect(disabledEngine?.isEnabled == false, "TTS UI toggle did not persist")

        let testResult = try viewModel.testEngine(engineID: "Android Alias TTS", text: "hello synthetic")
        try expect(
            testResult?.request.url == "https://tts.example.invalid/alias?voice=aliasVoice&q=hello%20synthetic",
            "TTS UI test request URL mismatch"
        )
        try expect(testResult?.request.headers["X-Speed"] == "1.25", "TTS UI test request header mismatch")
        try expect(viewModel.lastTestResult == testResult, "TTS UI last test result mismatch")

        var draft = try viewModel.draft(for: "Android Alias TTS")
        draft.name = "Android Alias TTS Edited"
        draft.url = "https://tts.example.invalid/edited?q={encodedText}&voice={voiceName}"
        draft.method = "GET"
        draft.body = "{\"edited\":\"{{speakText}}\"}"
        draft.voice = "editedVoice"
        draft.speed = 1.5
        draft.pitch = 0.75
        draft.volume = 0.9
        let editedID = try viewModel.saveDraft(draft)
        let editedEngine = try expectValue(repository.ttsEngine(id: editedID), "TTS UI edited engine missing")
        try expect(editedEngine.name == "Android Alias TTS Edited", "TTS UI draft name mismatch")
        try expect(
            editedEngine.raw["requestUrl"] == .string("https://tts.example.invalid/edited?q={encodedText}&voice={voiceName}"),
            "TTS UI draft should preserve requestUrl alias"
        )
        try expect(editedEngine.raw["requestMethod"] == .string("GET"), "TTS UI draft should preserve requestMethod alias")
        try expect(editedEngine.raw["requestBody"] == .string("{\"edited\":\"{{speakText}}\"}"), "TTS UI draft should preserve requestBody alias")
        try expect(editedEngine.raw["voiceName"] == .string("editedVoice"), "TTS UI draft should preserve voiceName alias")
        try expect(editedEngine.raw["speechRate"] == .number(1.5), "TTS UI draft should preserve speechRate alias")
        try expect(editedEngine.raw["unknownCompatibilityField"] == .string("preserve-me"), "TTS UI draft lost unknown field")

        let debugResult = try viewModel.debugEngine(engineID: editedID, text: "hello synthetic")
        try expect(
            debugResult.request.url == "https://tts.example.invalid/edited?q=hello%20synthetic&voice=editedVoice",
            "TTS UI debug URL mismatch"
        )
        try expect(debugResult.trace.contains("method=GET"), "TTS UI debug trace method mismatch")
        try expect(viewModel.lastDebugResult == debugResult, "TTS UI last debug result mismatch")

        let conflictData = try RoundTrip.encodeArray([
            .object([
                "name": .string("Android Alias TTS"),
                "requestUrl": .string("https://tts.example.invalid/conflict"),
                "requestMethod": .string("GET"),
                "enable": .bool(true)
            ]),
            .object([
                "name": .string("New Synthetic TTS"),
                "url": .string("https://tts.example.invalid/new"),
                "method": .string("POST"),
                "enabled": .bool(true)
            ])
        ])
        let conflicts = try viewModel.previewImportConflicts(data: conflictData)
        try expect(conflicts.count == 2, "TTS UI conflict preview count mismatch")
        try expect(conflicts.first { $0.id == "Android Alias TTS" }?.resolution == .overwrite, "TTS UI conflict overwrite mismatch")
        try expect(conflicts.first { $0.id == "New Synthetic TTS" }?.resolution == .create, "TTS UI conflict create mismatch")

        let exported = try viewModel.exportEngines()
        let exportedEngines = try RoundTrip.decodeArray(exported)
        try expect(exportedEngines.count == 2, "TTS UI export count mismatch")

        let document = try viewModel.exportEnginesDocument()
        let documentEngines = try RoundTrip.decodeArray(document.data)
        try expect(documentEngines.count == 2, "TTS UI document export mismatch")

        try viewModel.deleteEngines(ids: ["Android Alias TTS"])
        try expect(viewModel.engines.count == 1, "TTS UI delete count mismatch")
        let deletedEngine = try repository.ttsEngine(id: "Android Alias TTS")
        try expect(deletedEngine == nil, "TTS UI delete did not persist")

        viewModel.importEngines(document: TtsEngineJSONDocument(data: try fixtureData("tts-engine-android-fields.seed")))
        try expect(viewModel.engines.count == 2, "TTS UI single-object document import mismatch")

        viewModel.importEngines(document: TtsEngineJSONDocument(data: Data("not-json".utf8)))
        try expect(viewModel.errorMessage != nil, "TTS UI should report import errors")
    }
}

func testReplaceRuleManagementViewModel() throws {
    try MainActor.assumeIsolated {
        let path = temporaryDatabasePath()
        defer { removeTemporaryDatabase(path: path) }

        let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
        let viewModel = ReplaceRuleManagementViewModel(repository: repository)
        let summary = try viewModel.importRules(data: fixtureData("replace-rules.seed"))

        try expect(summary.importedCount == 2, "Replace rule UI import count mismatch")
        try expect(viewModel.lastImportSummary == summary, "Replace rule UI last import summary mismatch")
        try expect(viewModel.rules.count == 2, "Replace rule UI rule count mismatch")

        viewModel.searchText = "ad marker"
        try expect(viewModel.filteredRules.count == 1, "Replace rule UI filter mismatch")
        try expect(
            viewModel.filteredRules.first?.name == "Remove synthetic ad marker",
            "Replace rule UI filter result mismatch"
        )

        try viewModel.setEnabled(ruleID: "10:Remove synthetic ad marker", enabled: false)
        let disabledRule = try repository.replaceRule(id: "10:Remove synthetic ad marker")
        try expect(disabledRule?.isEnabled == false, "Replace rule UI toggle did not persist")

        try viewModel.setEnabled(ruleID: "10:Remove synthetic ad marker", enabled: true)
        let result = try viewModel.testRules(text: "hello [AD] synthetic SHOULD_NOT_CHANGE")
        try expect(result.output == "hello  synthetic SHOULD_NOT_CHANGE", "Replace rule UI test output mismatch")
        try expect(viewModel.lastTestResult == result, "Replace rule UI last test result mismatch")

        var draft = try viewModel.draft(for: "10:Remove synthetic ad marker")
        draft.name = "Remove synthetic ad marker edited"
        draft.pattern = "[SPONSORED]"
        draft.replacement = ""
        draft.order = 11
        draft.group = "content cleanup"
        draft.scopes = ["content", "title"]
        let editedID = try viewModel.saveDraft(draft)
        let editedRule = try expectValue(repository.replaceRule(id: editedID), "Replace rule UI edited rule missing")
        try expect(editedRule.name == "Remove synthetic ad marker edited", "Replace rule UI draft name mismatch")
        try expect(editedRule.pattern == "[SPONSORED]", "Replace rule UI draft pattern mismatch")
        try expect(editedRule.raw["unknownCompatibilityField"] == .string("preserve-me"), "Replace rule UI draft lost unknown field")
        try expect(editedRule.raw["group"] == .string("content cleanup"), "Replace rule UI draft group mismatch")
        try expect(viewModel.groupSummaries.contains {
            $0.name == "content cleanup" && $0.totalCount == 1 && $0.enabledCount == 1
        }, "Replace rule UI group summary mismatch")

        let debugResult = try viewModel.debugRule(ruleID: editedID, text: "hello [SPONSORED] synthetic", scope: "content")
        try expect(debugResult.output == "hello  synthetic", "Replace rule UI debug output mismatch")
        try expect(debugResult.applied, "Replace rule UI debug should mark changed rule as applied")
        try expect(viewModel.lastDebugResult == debugResult, "Replace rule UI last debug result mismatch")

        let conflictData = try RoundTrip.encodeArray([
            .object([
                "id": .string(editedID),
                "name": .string("Remove synthetic ad marker edited"),
                "pattern": .string("x"),
                "replacement": .string("y"),
                "order": .number(11),
                "enabled": .bool(true)
            ]),
            .object([
                "name": .string("New grouped rule"),
                "pattern": .string("old"),
                "replacement": .string("new"),
                "order": .number(99),
                "enabled": .bool(true),
                "group": .string("content cleanup")
            ])
        ])
        let conflicts = try viewModel.previewImportConflicts(data: conflictData)
        try expect(conflicts.count == 2, "Replace rule UI conflict preview count mismatch")
        try expect(conflicts.first { $0.id == editedID }?.resolution == .overwrite, "Replace rule UI conflict overwrite mismatch")
        try expect(conflicts.first { $0.incomingName == "New grouped rule" }?.resolution == .create, "Replace rule UI conflict create mismatch")

        let exported = try viewModel.exportRules()
        let exportedRules = try JSONDecoder().decode([ReplaceRule].self, from: exported)
        try expect(exportedRules.count == 2, "Replace rule UI export count mismatch")

        let document = try viewModel.exportRulesDocument()
        let documentRules = try JSONDecoder().decode([ReplaceRule].self, from: document.data)
        try expect(documentRules.count == 2, "Replace rule UI document export mismatch")

        try viewModel.deleteRules(ids: ["20:Disabled sample"])
        try expect(viewModel.rules.count == 1, "Replace rule UI delete count mismatch")
        let deletedRule = try repository.replaceRule(id: "20:Disabled sample")
        try expect(deletedRule == nil, "Replace rule UI delete did not persist")

        let singleRuleData = try RoundTrip.encodeObject([
            "replaceSummary": .string("Single Android Replace"),
            "replaceRule": .string("foo"),
            "replaceWith": .string("bar"),
            "regex": .bool(false),
            "isEnabled": .bool(true),
            "scope": .string("content"),
            "sortOrder": .number(30)
        ])
        viewModel.importRules(document: ReplaceRuleJSONDocument(data: singleRuleData))
        try expect(viewModel.rules.count == 2, "Replace rule UI single-object document import mismatch")

        viewModel.importRules(document: ReplaceRuleJSONDocument(data: Data("not-json".utf8)))
        try expect(viewModel.errorMessage != nil, "Replace rule UI should report import errors")
    }
}

func testTextTocRuleManagementViewModel() throws {
    try MainActor.assumeIsolated {
        let path = temporaryDatabasePath()
        defer { removeTemporaryDatabase(path: path) }

        let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
        let viewModel = TextTocRuleManagementViewModel(repository: repository)
        let importData = try RoundTrip.encodeArray([
            .object([
                "id": .string("miss-rule"),
                "name": .string("Miss Rule"),
                "rule": .string(#"^(Volume\s+\d+)$"#),
                "example": .string("Volume 1"),
                "serialNumber": .number(1),
                "enable": .bool(false)
            ]),
            .object([
                "id": .string("part-rule"),
                "name": .string("Part Rule"),
                "rule": .string(#"(?m)^(Part\s+\d+:\s+.*)$"#),
                "example": .string("Part 1: Start"),
                "serialNumber": .number(2),
                "enable": .bool(true),
                "unknownCompatibilityField": .string("preserve-text-toc-ui")
            ])
        ])
        let summary = try viewModel.importRules(data: importData)

        try expect(summary.importedCount == 2, "TXT TOC UI import count mismatch")
        try expect(viewModel.lastImportSummary == summary, "TXT TOC UI last import summary mismatch")
        try expect(viewModel.rules.map(\.id) == ["miss-rule", "part-rule"], "TXT TOC UI rule order mismatch")

        viewModel.searchText = "Part"
        try expect(viewModel.filteredRules.count == 1, "TXT TOC UI filter mismatch")
        try expect(viewModel.filteredRules.first?.id == "part-rule", "TXT TOC UI filter result mismatch")

        try viewModel.setEnabled(ruleID: "miss-rule", enabled: true)
        let enabledMissRule = try expectValue(repository.textTocRule(id: "miss-rule"), "TXT TOC UI enabled rule missing")
        try expect(enabledMissRule.isEnabled, "TXT TOC UI toggle did not persist")

        var draft = try viewModel.draft(for: "part-rule")
        draft.name = "Section Rule"
        draft.rule = #"(?m)^(Section\s+\d+:\s+.*)$"#
        draft.example = "Section 1: Start"
        draft.serialNumber = 3
        let editedID = try viewModel.saveDraft(draft)
        let editedRule = try expectValue(repository.textTocRule(id: editedID), "TXT TOC UI edited rule missing")
        try expect(editedRule.name == "Section Rule", "TXT TOC UI draft name mismatch")
        try expect(editedRule.rule == #"(?m)^(Section\s+\d+:\s+.*)$"#, "TXT TOC UI draft regex mismatch")
        try expect(editedRule.example == "Section 1: Start", "TXT TOC UI draft example mismatch")
        try expect(editedRule.serialNumber == 3, "TXT TOC UI draft order mismatch")
        try expect(
            editedRule.raw["unknownCompatibilityField"] == .string("preserve-text-toc-ui"),
            "TXT TOC UI draft lost unknown field"
        )

        let testResult = try viewModel.testRules(text: """
        Synthetic preface
        Section 1: Start
        First body
        Section 2: Continue
        Second body
        """)
        try expect(testResult.selectedRuleID == "part-rule", "TXT TOC UI selected rule mismatch")
        try expect(testResult.attemptedRuleIDs == ["miss-rule", "part-rule"], "TXT TOC UI attempted order mismatch")
        try expect(testResult.attempts.map(\.status) == [.notMatched, .matched], "TXT TOC UI diagnostic status mismatch")
        try expect(
            testResult.chapterTitles == ["序章", "Section 1: Start", "Section 2: Continue"],
            "TXT TOC UI chapter preview mismatch"
        )
        try expect(viewModel.lastTestResult == testResult, "TXT TOC UI last test result mismatch")

        let exported = try viewModel.exportRules()
        let exportedRules = try RoundTrip.decodeArray(exported)
        try expect(exportedRules.count == 2, "TXT TOC UI export count mismatch")

        let document = try viewModel.exportRulesDocument()
        let documentRules = try RoundTrip.decodeArray(document.data)
        try expect(documentRules.count == 2, "TXT TOC UI document export mismatch")

        let singleRuleData = try RoundTrip.encodeObject([
            "id": .string("single-rule"),
            "name": .string("Single TXT TOC"),
            "rule": .string(#"(?m)^(Single\s+\d+)$"#),
            "serialNumber": .number(4),
            "enable": .bool(true)
        ])
        viewModel.importRules(document: TextTocRuleJSONDocument(data: singleRuleData))
        try expect(viewModel.rules.count == 3, "TXT TOC UI single-object document import mismatch")

        try viewModel.deleteRules(ids: ["miss-rule"])
        try expect(viewModel.rules.count == 2, "TXT TOC UI delete count mismatch")
        let deletedRule = try repository.textTocRule(id: "miss-rule")
        try expect(deletedRule == nil, "TXT TOC UI delete did not persist")

        viewModel.importRules(document: TextTocRuleJSONDocument(data: Data("not-json".utf8)))
        try expect(viewModel.errorMessage != nil, "TXT TOC UI should report import errors")
    }
}

func testReaderBookmarkManagementViewModel() throws {
    try MainActor.assumeIsolated {
        let path = temporaryDatabasePath()
        defer { removeTemporaryDatabase(path: path) }

        let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
        _ = try repository.saveReaderBookmark(ReaderBookmarkEnvelope(raw: [
            "id": .string("bookmark-old"),
            "bookName": .string("Synthetic Bookmark Book"),
            "bookAuthor": .string("Author A"),
            "chapterIndex": .number(1),
            "chapterPos": .number(42),
            "chapterName": .string("Chapter One"),
            "bookText": .string("same selection"),
            "content": .string("older note"),
            "time": .string("2026-07-03T10:00:00Z"),
            "unknownCompatibilityField": .string("preserve-older-bookmark")
        ]))
        _ = try repository.saveReaderBookmark(ReaderBookmarkEnvelope(raw: [
            "id": .string("bookmark-new"),
            "bookName": .string("Synthetic Bookmark Book"),
            "bookAuthor": .string("Author A"),
            "chapterIndex": .number(1),
            "chapterPos": .number(42),
            "chapterName": .string("Chapter One"),
            "bookText": .string("same selection"),
            "content": .string("newer note"),
            "time": .string("2026-07-03T11:00:00Z"),
            "unknownCompatibilityField": .string("preserve-newer-bookmark")
        ]))
        _ = try repository.saveReaderBookmark(ReaderBookmarkEnvelope(raw: [
            "id": .string("bookmark-independent"),
            "bookName": .string("Another Synthetic Book"),
            "bookAuthor": .string("Author B"),
            "chapterIndex": .number(2),
            "chapterPos": .number(80),
            "chapterName": .string("Chapter Two"),
            "content": .string("independent note"),
            "time": .string("2026-07-03T12:00:00Z"),
            "unknownCompatibilityField": .string("preserve-reader-panel-bookmark")
        ]))

        let viewModel = ReaderBookmarkManagementViewModel(repository: repository)
        try viewModel.load()
        try expect(viewModel.bookmarks.count == 3, "Bookmark UI load count mismatch")
        try expect(viewModel.bookSummaries.count == 2, "Bookmark UI book summary count mismatch")

        viewModel.searchText = "independent"
        try expect(viewModel.filteredBookmarks.map(\.id) == ["bookmark-independent"], "Bookmark UI search mismatch")

        var draft = try viewModel.draft(for: "bookmark-independent")
        draft.note = "edited independent note"
        draft.selectedText = "edited text"
        let editedID = try viewModel.saveDraft(draft)
        let editedBookmark = try expectValue(
            try repository.readerBookmarks().first { $0.id == editedID },
            "Bookmark UI edited bookmark missing"
        )
        try expect(editedBookmark.content == "edited independent note", "Bookmark UI draft note mismatch")
        try expect(editedBookmark.bookText == "edited text", "Bookmark UI draft selected text mismatch")
        try expect(
            editedBookmark.raw["unknownCompatibilityField"] == .string("preserve-reader-panel-bookmark"),
            "Bookmark UI draft should preserve raw Android bookmark fields"
        )
        let editedBookmarkCount = try repository.readerBookmarks().count
        try expect(editedBookmarkCount == 3, "Bookmark UI edit should not duplicate stable id")
        try expect(
            viewModel.lastActionTraceTitle == "≡ 保存书签：Another Synthetic Book",
            "Bookmark UI save trace title mismatch"
        )
        try expect(
            viewModel.lastActionTrace?.events.contains {
                $0.message == "└保存书签完成:1" && $0.state == 1000
            } == true,
            "Bookmark UI save trace completion mismatch"
        )

        let preview = try viewModel.previewMerge(policy: .keepLatest)
        try expect(preview.originalCount == 3, "Bookmark UI merge preview original count mismatch")
        try expect(preview.resolvedCount == 2, "Bookmark UI merge preview resolved count mismatch")
        try expect(preview.conflictCount == 1, "Bookmark UI merge preview conflict count mismatch")
        try expect(preview.duplicateCount == 1, "Bookmark UI merge preview duplicate count mismatch")
        try expect(viewModel.lastMergePreview == preview, "Bookmark UI last merge preview mismatch")

        try viewModel.applyMerge(policy: .keepLatest)
        let mergedBookmarks = try repository.readerBookmarks()
        try expect(mergedBookmarks.count == 2, "Bookmark UI merge apply count mismatch")
        let keptBookmark = try expectValue(
            mergedBookmarks.first { $0.chapterPosition == 42 },
            "Bookmark UI merge should keep duplicate group"
        )
        try expect(keptBookmark.id == "bookmark-new", "Bookmark UI merge should keep latest bookmark")
        try expect(
            keptBookmark.raw["unknownCompatibilityField"] == .string("preserve-newer-bookmark"),
            "Bookmark UI merge lost raw field"
        )
        try expect(
            viewModel.lastActionTraceTitle == "≡ 合并书签：2个",
            "Bookmark UI merge trace title mismatch"
        )
        try expect(
            viewModel.lastActionTrace?.events.contains { $0.message == "◇重复分组:1" } == true,
            "Bookmark UI merge trace conflict count mismatch"
        )

        try viewModel.deleteBookmarks(ids: ["bookmark-new"])
        try expect(viewModel.bookmarks.count == 1, "Bookmark UI delete count mismatch")
        let remainingBookmarkIDs = try repository.readerBookmarks().map(\.id)
        try expect(remainingBookmarkIDs == ["bookmark-independent"], "Bookmark UI delete did not persist")
        try expect(
            viewModel.lastActionTraceTitle == "≡ 删除书签：1个",
            "Bookmark UI delete trace title mismatch"
        )
        try expect(
            viewModel.lastActionTrace?.events.contains {
                $0.message == "└删除书签完成:1" && $0.state == 1000
            } == true,
            "Bookmark UI delete trace completion mismatch"
        )

        let newDraft = ReaderBookmarkEditorDraft()
        try expect(newDraft.id == nil, "Bookmark UI new draft should not look like an edit")
    }
}

func testGoldenSuiteDiffsBody() throws {
    let suite = CompatibilityGoldenSuite()

    try expect(suite.diff(expected: "same", actual: "same", kind: .body).isEmpty, "Empty diff failed")

    let report = suite.diff(expected: "android", actual: "ios", kind: .body)
    try expect(report.entries.count == 1, "Diff entry count mismatch")
    try expect(report.entries.first?.kind == .body, "Diff kind mismatch")
    try expect(DiffKind.body.rawValue == "body", "Body diff raw value mismatch")

    let legacy = try JSONDecoder().decode(
        DiffEntry.self,
        from: Data(#"{"kind":"text","path":"$","expected":"a","actual":"b"}"#.utf8)
    )
    try expect(legacy.kind == .text, "Legacy text diff kind should remain decodable")
}

func testGoldenSuiteRunsCoreFixtureKinds() throws {
    let suite = CompatibilityGoldenSuite()
    let sourceFixture = GoldenFixture(
        kind: .source,
        input: .object(["name": .string("Synthetic Book")]),
        androidExpected: .object(["name": .string("Synthetic Book")])
    )
    let ttsFixture = GoldenFixture(
        kind: .tts,
        input: .object(["method": .string("POST")]),
        androidExpected: .object(["method": .string("POST")])
    )
    let replaceFixture = GoldenFixture(
        kind: .replace,
        input: .string("original"),
        androidExpected: .string("normalized")
    )
    let backupFixture = GoldenFixture(
        kind: .backup,
        input: .object(["version": .number(1)]),
        androidExpected: .object(["version": .number(1)])
    )
    let settingsFixture = GoldenFixture(
        kind: .settings,
        input: .object(["version": .number(1)]),
        androidExpected: .object(["version": .number(1)])
    )

    let summary = suite.run([
        CompatibilityGoldenCase(id: "source.seed", fixture: sourceFixture) { fixture in
            suite.diff(
                expected: fixture.androidExpected,
                actual: fixture.input,
                kind: suite.diffKind(for: fixture.kind)
            )
        },
        CompatibilityGoldenCase(id: "tts.seed", fixture: ttsFixture) { fixture in
            suite.diff(
                expected: fixture.androidExpected,
                actual: fixture.input,
                kind: suite.diffKind(for: fixture.kind)
            )
        },
        CompatibilityGoldenCase(id: "replace.seed", fixture: replaceFixture) { fixture in
            suite.diff(
                expected: fixture.androidExpected,
                actual: .string("normalized"),
                kind: suite.diffKind(for: fixture.kind)
            )
        },
        CompatibilityGoldenCase(id: "backup.seed", fixture: backupFixture) { fixture in
            suite.diff(
                expected: fixture.androidExpected,
                actual: fixture.input,
                kind: suite.diffKind(for: fixture.kind)
            )
        },
        CompatibilityGoldenCase(id: "settings.seed", fixture: settingsFixture) { fixture in
            suite.diff(
                expected: fixture.androidExpected,
                actual: fixture.input,
                kind: suite.diffKind(for: fixture.kind)
            )
        }
    ])

    try expect(summary.passed, "Core golden suite should pass")
    try expect(summary.results.count == 5, "Core golden suite result count mismatch")
    try expect(summary.report.isEmpty, "Core golden suite report should be empty")

    let mismatch = suite.diff(
        expected: .object(["request": .object(["method": .string("POST")])]),
        actual: .object(["request": .object(["method": .string("GET")])]),
        kind: .request
    )
    try expect(mismatch.entries.first?.path == "$.request.method", "JSON diff path mismatch")
    try expect(mismatch.entries.first?.kind == .request, "JSON diff kind mismatch")
}

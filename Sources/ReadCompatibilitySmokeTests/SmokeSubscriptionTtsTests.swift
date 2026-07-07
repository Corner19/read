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

actor SmokeTtsAudioFetcher: TtsAudioPlaybackFetching {
    private let failedURLs: Set<String>
    private var capturedURLs: [String] = []

    init(failedURLs: Set<String> = []) {
        self.failedURLs = failedURLs
    }

    func requestedURLs() -> [String] {
        capturedURLs
    }

    func fetch(_ request: TtsRequest) async throws -> TtsAudioPlaybackFetchResponse {
        capturedURLs.append(request.url)
        let shouldFail = failedURLs.contains(request.url)
        if shouldFail {
            throw TtsAudioPlaybackFetchError.httpStatus(503)
        }
        return TtsAudioPlaybackFetchResponse(
            data: Data("audio:\(request.url)".utf8),
            statusCode: 200,
            contentType: "audio/mpeg"
        )
    }
}

func testSubscriptionSourceParsingAndRepository() throws {
    let raw: [String: JSONValue] = [
        "id": .string("subscription.synthetic"),
        "name": .string("Synthetic Feed"),
        "url": .string("https://subscription.example.invalid/feed.xml"),
        "kind": .string("rss"),
        "enabled": .bool(true),
        "unknownCompatibilityField": .object(["mustPreserve": .bool(true)])
    ]
    let source = SubscriptionSourceEnvelope(raw: raw)
    let rss = Data("""
    <rss>
      <channel>
        <title>Synthetic Channel</title>
        <item>
          <title>First Item</title>
          <link>https://subscription.example.invalid/1</link>
          <description>First summary</description>
          <pubDate>2026-07-03</pubDate>
        </item>
      </channel>
    </rss>
    """.utf8)
    let feed = try SubscriptionFeedParser().parse(data: rss, kind: .rss)

    try expect(feed.title == "Synthetic Channel", "RSS feed title mismatch")
    try expect(feed.items.first?.title == "First Item", "RSS item title mismatch")
    try expect(feed.items.first?.url == "https://subscription.example.invalid/1", "RSS item URL mismatch")

    let atom = Data("""
    <feed>
      <title>Atom Channel</title>
      <entry><title>Atom Item</title><link href="https://subscription.example.invalid/a"/></entry>
    </feed>
    """.utf8)
    let atomFeed = try SubscriptionFeedParser().parse(data: atom, kind: .atom)
    try expect(atomFeed.items.first?.url == "https://subscription.example.invalid/a", "Atom link href mismatch")

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let id = try repository.saveSubscriptionSource(source)
    let stored = try repository.subscriptionSource(id: id)
    let enabledSources = try repository.subscriptionSources(enabledOnly: true)

    try expect(stored?.raw == source.raw, "Subscription source raw JSON changed")
    try expect(enabledSources.map(\.id) == ["subscription.synthetic"], "Subscription enabled query mismatch")
}

func testSubscriptionOPMLImportExport() throws {
    let opml = Data("""
    <?xml version="1.0" encoding="UTF-8"?>
    <opml version="2.0">
      <head><title>Synthetic OPML</title></head>
      <body>
        <outline text="News">
          <outline text="RSS &amp; One" title="RSS &amp; One" type="rss" xmlUrl="https://subscription.example.invalid/rss.xml" htmlUrl="https://subscription.example.invalid/rss" />
          <outline text="Atom Two" type="atom" xmlUrl="https://subscription.example.invalid/atom.xml" />
        </outline>
        <outline text="JSON Three" type="json" xmlUrl="https://subscription.example.invalid/feed.json" category="JSON" />
      </body>
    </opml>
    """.utf8)
    let codec = SubscriptionOPMLCodec()
    let sources = try codec.importSources(data: opml)

    try expect(sources.count == 3, "OPML import source count mismatch")
    try expect(sources[0].name == "RSS & One", "OPML RSS name entity mismatch")
    try expect(sources[0].url == "https://subscription.example.invalid/rss.xml", "OPML RSS URL mismatch")
    try expect(sources[0].group == "News", "OPML nested group mismatch")
    try expect(sources[0].kind == .rss, "OPML RSS kind mismatch")
    try expect(sources[0].raw["opmlAttributes"]?.objectValue?["htmlUrl"] == .string("https://subscription.example.invalid/rss"), "OPML attributes should preserve htmlUrl")
    try expect(sources[1].kind == .atom, "OPML Atom kind mismatch")
    try expect(sources[2].kind == .json, "OPML JSON kind mismatch")
    try expect(sources[2].group == "JSON", "OPML category group mismatch")

    let exported = try codec.exportSources(sources, title: "Synthetic Export")
    let reimported = try codec.importSources(data: exported)
    try expect(reimported.count == 3, "OPML export reimport count mismatch")
    try expect(reimported.map(\.url) == sources.map(\.url), "OPML export URL mismatch")

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    try MainActor.assumeIsolated {
        let viewModel = SubscriptionManagementViewModel(repository: repository)
        let summary = try viewModel.importSources(data: opml)
        try expect(summary.importedCount == 3, "OPML ViewModel import count mismatch")
        try expect(viewModel.sources.count == 3, "OPML ViewModel source load mismatch")
        let document = try viewModel.exportSourcesOPMLDocument(title: "ViewModel Export")
        let documentSources = try codec.importSources(data: document.data)
        try expect(documentSources.count == 3, "OPML ViewModel document export mismatch")
    }
}

func testSubscriptionManagementViewModel() throws {
    try MainActor.assumeIsolated {
        let path = temporaryDatabasePath()
        defer { removeTemporaryDatabase(path: path) }

        let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
        let viewModel = SubscriptionManagementViewModel(repository: repository)
        let rssRaw: [String: JSONValue] = [
            "id": .string("rss.feed"),
            "name": .string("Synthetic RSS Feed"),
            "url": .string("https://subscription.example.invalid/rss.xml"),
            "sourceGroup": .string("News"),
            "kind": .string("rss"),
            "enabled": .bool(true),
            "unknownCompatibilityField": .string("preserve-rss")
        ]
        let atomRaw: [String: JSONValue] = [
            "id": .string("atom.feed"),
            "title": .string("Synthetic Atom Feed"),
            "feedUrl": .string("https://subscription.example.invalid/atom.xml"),
            "group": .string("News"),
            "kind": .string("atom"),
            "isEnabled": .bool(true),
            "unknownCompatibilityField": .string("preserve-atom")
        ]
        let jsonRaw: [String: JSONValue] = [
            "id": .string("json.feed"),
            "sourceName": .string("Synthetic JSON Feed"),
            "sourceUrl": .string("https://subscription.example.invalid/feed.json"),
            "groupName": .string("JSON"),
            "sourceType": .string("json"),
            "enable": .bool(false),
            "unknownCompatibilityField": .string("preserve-json")
        ]
        let summary = try viewModel.importSources(data: try RoundTrip.encodeArray([
            .object(rssRaw),
            .object(atomRaw),
            .object(jsonRaw)
        ]))

        try expect(summary.importedCount == 3, "Subscription UI import count mismatch")
        try expect(viewModel.lastImportSummary == summary, "Subscription UI last import summary mismatch")
        try expect(viewModel.sources.count == 3, "Subscription UI source count mismatch")
        try expect(
            viewModel.groupSummaries.contains { $0.name == "News" && $0.totalCount == 2 && $0.enabledCount == 2 },
            "Subscription UI group summary mismatch"
        )

        _ = try repository.saveSubscriptionFeedItems(
            [
                SubscriptionItem(
                    title: "RSS Item One",
                    url: "https://subscription.example.invalid/rss/item-1",
                    summary: "First synthetic item",
                    publishedAt: "2026-07-03"
                ),
                SubscriptionItem(
                    title: "RSS Item Two",
                    url: "https://subscription.example.invalid/rss/item-2",
                    summary: "Second synthetic item",
                    publishedAt: "2026-07-04"
                )
            ],
            sourceID: "rss.feed",
            fetchedAt: "2026-07-03T10:00:00Z"
        )
        try viewModel.load()
        try expect(viewModel.items.count == 2, "Subscription UI item load count mismatch")
        try expect(viewModel.unreadItemCount == 2, "Subscription UI unread item count mismatch")

        viewModel.searchText = "Item Two"
        try expect(viewModel.filteredItems.map(\.id) == ["rss.feed::https://subscription.example.invalid/rss/item-2"], "Subscription UI item search mismatch")

        viewModel.searchText = ""
        viewModel.showsUnreadOnly = true
        try expect(viewModel.filteredItems.count == 2, "Subscription UI unread filter initial mismatch")
        try viewModel.markItemRead(
            id: "rss.feed::https://subscription.example.invalid/rss/item-1",
            isRead: true,
            readAt: "2026-07-03T10:01:00Z"
        )
        try expect(viewModel.unreadItemCount == 1, "Subscription UI mark read count mismatch")
        try expect(viewModel.filteredItems.map(\.id) == ["rss.feed::https://subscription.example.invalid/rss/item-2"], "Subscription UI unread filter after read mismatch")

        try viewModel.markItemRead(
            id: "rss.feed::https://subscription.example.invalid/rss/item-1",
            isRead: false,
            readAt: "2026-07-03T10:02:00Z"
        )
        try expect(viewModel.unreadItemCount == 2, "Subscription UI mark unread count mismatch")
        let deletedItemCount = try viewModel.deleteItems(ids: ["rss.feed::https://subscription.example.invalid/rss/item-2"])
        try expect(deletedItemCount == 1, "Subscription UI delete item count mismatch")
        try expect(viewModel.lastDeletedItemCount == 1, "Subscription UI last deleted item count mismatch")
        try expect(viewModel.items.map(\.id) == ["rss.feed::https://subscription.example.invalid/rss/item-1"], "Subscription UI delete item reload mismatch")
        viewModel.showsUnreadOnly = false

        viewModel.searchText = "Atom"
        try expect(viewModel.filteredSources.map(\.id) == ["atom.feed"], "Subscription UI search mismatch")
        viewModel.searchText = ""

        try viewModel.setEnabled(sourceID: "json.feed", enabled: true)
        let enabledIDs = try repository.subscriptionSources(enabledOnly: true).map(\.id).sorted()
        try expect(enabledIDs == ["atom.feed", "json.feed", "rss.feed"], "Subscription UI enabled query mismatch")
        let enabledJSON = try expectValue(try repository.subscriptionSource(id: "json.feed"), "Subscription UI json source missing")
        try expect(enabledJSON.raw["enable"] == .bool(true), "Subscription UI should preserve enable alias")

        try viewModel.setEnabled(sourceID: "atom.feed", enabled: false)
        let disabledAtom = try expectValue(try repository.subscriptionSource(id: "atom.feed"), "Subscription UI atom source missing")
        try expect(disabledAtom.raw["isEnabled"] == .bool(false), "Subscription UI should preserve isEnabled alias")
        let enabledAfterDisable = try repository.subscriptionSources(enabledOnly: true).map(\.id)
        try expect(!enabledAfterDisable.contains("atom.feed"), "Subscription UI disabled source query mismatch")

        var draft = try viewModel.draft(for: "rss.feed")
        draft.name = "Synthetic RSS Feed Edited"
        draft.url = "https://subscription.example.invalid/rss-edited.xml"
        draft.group = "Edited"
        draft.kind = .atom
        draft.isEnabled = true
        let editedID = try viewModel.saveDraft(draft)
        let editedSource = try expectValue(try repository.subscriptionSource(id: editedID), "Subscription UI edited source missing")
        try expect(editedID == "rss.feed", "Subscription UI edit should keep explicit id")
        try expect(editedSource.name == "Synthetic RSS Feed Edited", "Subscription UI draft name mismatch")
        try expect(editedSource.url == "https://subscription.example.invalid/rss-edited.xml", "Subscription UI draft URL mismatch")
        try expect(editedSource.group == "Edited", "Subscription UI draft group mismatch")
        try expect(editedSource.kind == .atom, "Subscription UI draft kind mismatch")
        try expect(editedSource.raw["unknownCompatibilityField"] == .string("preserve-rss"), "Subscription UI draft lost unknown field")

        let rssPreview = try viewModel.previewFeed(text: """
        <rss>
          <channel>
            <title>RSS Preview</title>
            <item>
              <title>RSS Preview Item</title>
              <link>https://subscription.example.invalid/rss/preview</link>
            </item>
          </channel>
        </rss>
        """, kind: .rss)
        try expect(rssPreview.title == "RSS Preview", "Subscription UI RSS preview title mismatch")
        try expect(rssPreview.items.first?.url == "https://subscription.example.invalid/rss/preview", "Subscription UI RSS preview URL mismatch")

        let atomPreview = try viewModel.previewFeedForSource(sourceID: "rss.feed", data: Data("""
        <feed>
          <title>Atom Preview</title>
          <entry>
            <title>Atom Preview Item</title>
            <link href="https://subscription.example.invalid/atom/preview"/>
          </entry>
        </feed>
        """.utf8))
        try expect(atomPreview.sourceID == "rss.feed", "Subscription UI source preview id mismatch")
        try expect(atomPreview.kind == .atom, "Subscription UI source preview kind mismatch")
        try expect(atomPreview.items.first?.title == "Atom Preview Item", "Subscription UI atom preview title mismatch")

        let jsonPreview = try viewModel.previewFeed(text: """
        {
          "title": "JSON Preview",
          "items": [
            {
              "title": "JSON Preview Item",
              "url": "https://subscription.example.invalid/json/preview"
            }
          ]
        }
        """, kind: .json)
        try expect(jsonPreview.title == "JSON Preview", "Subscription UI JSON preview title mismatch")
        try expect(jsonPreview.items.first?.title == "JSON Preview Item", "Subscription UI JSON preview item mismatch")
        try expect(viewModel.lastPreview == jsonPreview, "Subscription UI last preview mismatch")

        let conflictData = try RoundTrip.encodeArray([
            .object([
                "id": .string("rss.feed"),
                "name": .string("Synthetic RSS Feed Edited"),
                "url": .string("https://subscription.example.invalid/conflict.xml"),
                "kind": .string("rss"),
                "enabled": .bool(true)
            ]),
            .object([
                "id": .string("new.feed"),
                "name": .string("New Synthetic Feed"),
                "url": .string("https://subscription.example.invalid/new.xml"),
                "kind": .string("rss"),
                "enabled": .bool(true)
            ])
        ])
        let conflicts = try viewModel.previewImportConflicts(data: conflictData)
        try expect(conflicts.count == 2, "Subscription UI conflict preview count mismatch")
        try expect(conflicts.first { $0.id == "rss.feed" }?.resolution == .overwrite, "Subscription UI conflict overwrite mismatch")
        try expect(conflicts.first { $0.id == "new.feed" }?.resolution == .create, "Subscription UI conflict create mismatch")

        let exported = try viewModel.exportSources()
        let exportedSources = try RoundTrip.decodeArray(exported)
        try expect(exportedSources.count == 3, "Subscription UI export count mismatch")

        let document = try viewModel.exportSourcesDocument()
        let documentSources = try RoundTrip.decodeArray(document.data)
        try expect(documentSources.count == 3, "Subscription UI document export mismatch")

        try viewModel.deleteSources(ids: ["atom.feed"])
        try expect(viewModel.sources.count == 2, "Subscription UI delete count mismatch")
        let deletedSource = try repository.subscriptionSource(id: "atom.feed")
        try expect(deletedSource == nil, "Subscription UI delete did not persist")

        viewModel.importSources(document: SubscriptionSourceJSONDocument(data: try RoundTrip.encodeObject([
            "id": .string("single.feed"),
            "name": .string("Single Synthetic Feed"),
            "url": .string("https://subscription.example.invalid/single.xml"),
            "kind": .string("rss"),
            "enabled": .bool(true)
        ])))
        try expect(viewModel.sources.count == 3, "Subscription UI single-object document import mismatch")

        viewModel.importSources(document: SubscriptionSourceJSONDocument(data: Data("not-json".utf8)))
        try expect(viewModel.errorMessage != nil, "Subscription UI should report import errors")
    }
}

func testSubscriptionRefreshQueueUnreadAndService() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    _ = try repository.saveSubscriptionSource(SubscriptionSourceEnvelope(raw: [
        "id": .string("rss.feed"),
        "name": .string("Synthetic RSS Feed"),
        "url": .string("https://subscription.example.invalid/rss.xml"),
        "kind": .string("rss"),
        "enabled": .bool(true)
    ]))
    _ = try repository.saveSubscriptionSource(SubscriptionSourceEnvelope(raw: [
        "id": .string("json.feed"),
        "name": .string("Synthetic JSON Feed"),
        "url": .string("https://subscription.example.invalid/feed.json"),
        "kind": .string("json"),
        "enabled": .bool(true)
    ]))
    _ = try repository.saveSubscriptionSource(SubscriptionSourceEnvelope(raw: [
        "id": .string("disabled.feed"),
        "name": .string("Disabled Synthetic Feed"),
        "url": .string("https://subscription.example.invalid/disabled.xml"),
        "kind": .string("rss"),
        "enabled": .bool(false)
    ]))

    let lowID = try repository.enqueueSubscriptionRefresh(
        sourceID: "rss.feed",
        priority: 1,
        enqueuedAt: "2026-07-03T09:00:00Z"
    )
    let highID = try repository.enqueueSubscriptionRefresh(
        sourceID: "json.feed",
        priority: 10,
        enqueuedAt: "2026-07-03T09:05:00Z"
    )
    let pending = try repository.subscriptionRefreshQueue(status: .pending)
    try expect(pending.map(\.id) == [highID, lowID], "Subscription refresh queue priority ordering mismatch")

    let jsonFeed = Data("""
    {
      "title": "Synthetic JSON Feed",
      "items": [
        {
          "title": "JSON Item",
          "url": "https://subscription.example.invalid/json/1",
          "summary": "Synthetic JSON summary"
        }
      ]
    }
    """.utf8)
    let jsonService = SubscriptionRefreshService(repository: repository) { source in
        try expect(source.id == "json.feed", "Subscription refresh should claim high-priority JSON source first")
        return jsonFeed
    }
    let queuedResult = try expectValue(
        try jsonService.runNext(startedAt: "2026-07-03T10:00:00Z", finishedAt: "2026-07-03T10:00:05Z"),
        "Subscription refresh service should run queued item"
    )
    try expect(queuedResult.sourceID == "json.feed", "Subscription refresh queued source mismatch")
    try expect(queuedResult.insertedCount == 1, "Subscription refresh queued insert count mismatch")
    let succeededRefreshIDs = try repository.subscriptionRefreshQueue(status: .succeeded).map(\.id)
    try expect(succeededRefreshIDs == [highID], "Subscription refresh queue success state mismatch")

    let rssV1 = Data("""
    <rss>
      <channel>
        <title>Synthetic RSS Feed</title>
        <item>
          <title>RSS One</title>
          <link>https://subscription.example.invalid/rss/1</link>
          <description>First summary</description>
          <pubDate>2026-07-03</pubDate>
        </item>
        <item>
          <title>RSS Two</title>
          <link>https://subscription.example.invalid/rss/2</link>
          <description>Second summary</description>
          <pubDate>2026-07-04</pubDate>
        </item>
      </channel>
    </rss>
    """.utf8)
    let rssServiceV1 = SubscriptionRefreshService(repository: repository) { source in
        try expect(source.id == "rss.feed", "Subscription refresh source mismatch")
        return rssV1
    }
    let firstRSSResult = try rssServiceV1.refresh(sourceID: "rss.feed", fetchedAt: "2026-07-03T10:01:00Z")
    try expect(firstRSSResult.insertedCount == 2, "Subscription refresh RSS insert count mismatch")
    try expect(firstRSSResult.updatedCount == 0, "Subscription refresh RSS updated count mismatch")
    let unreadTotal = try repository.subscriptionUnreadCount()
    let unreadRSSCount = try repository.subscriptionUnreadCount(sourceID: "rss.feed")
    try expect(unreadTotal == 3, "Subscription unread total mismatch")
    try expect(unreadRSSCount == 2, "Subscription source unread count mismatch")

    let firstRSSItemID = "rss.feed::https://subscription.example.invalid/rss/1"
    try repository.markSubscriptionFeedItemRead(
        id: firstRSSItemID,
        isRead: true,
        readAt: "2026-07-03T10:02:00Z"
    )
    let readItem = try expectValue(
        try repository.subscriptionFeedItems(sourceID: "rss.feed").first { $0.id == firstRSSItemID },
        "Subscription read item missing"
    )
    try expect(readItem.isRead, "Subscription item should be marked read")
    try expect(readItem.readAt == "2026-07-03T10:02:00Z", "Subscription read timestamp mismatch")
    let unreadAfterRead = try repository.subscriptionUnreadCount(sourceID: "rss.feed")
    try expect(unreadAfterRead == 1, "Subscription unread count after read mismatch")

    let rssV2 = Data("""
    <rss>
      <channel>
        <title>Synthetic RSS Feed Updated</title>
        <item>
          <title>RSS One Updated</title>
          <link>https://subscription.example.invalid/rss/1</link>
          <description>First summary updated</description>
          <pubDate>2026-07-05</pubDate>
        </item>
        <item>
          <title>RSS Three</title>
          <link>https://subscription.example.invalid/rss/3</link>
          <description>Third summary</description>
          <pubDate>2026-07-05</pubDate>
        </item>
      </channel>
    </rss>
    """.utf8)
    let rssServiceV2 = SubscriptionRefreshService(repository: repository) { _ in rssV2 }
    let secondRSSResult = try rssServiceV2.refresh(sourceID: "rss.feed", fetchedAt: "2026-07-03T10:03:00Z")
    try expect(secondRSSResult.insertedCount == 1, "Subscription refresh RSS second insert count mismatch")
    try expect(secondRSSResult.updatedCount == 1, "Subscription refresh RSS second update count mismatch")

    let refreshedReadItem = try expectValue(
        try repository.subscriptionFeedItems(sourceID: "rss.feed").first { $0.id == firstRSSItemID },
        "Subscription refreshed read item missing"
    )
    try expect(refreshedReadItem.title == "RSS One Updated", "Subscription refresh should update item title")
    try expect(refreshedReadItem.isRead, "Subscription refresh should preserve read state")
    try expect(refreshedReadItem.readAt == "2026-07-03T10:02:00Z", "Subscription refresh should preserve read timestamp")

    let unreadRSS = try repository.subscriptionFeedItems(sourceID: "rss.feed", unreadOnly: true)
    try expect(
        unreadRSS.map(\.id) == [
            "rss.feed::https://subscription.example.invalid/rss/3",
            "rss.feed::https://subscription.example.invalid/rss/2"
        ],
        "Subscription unread item ordering mismatch"
    )

    let logs = try repository.subscriptionRefreshLogs(sourceID: "rss.feed")
    try expect(logs.count == 2, "Subscription refresh log count mismatch")
    try expect(logs.first?.newItemCount == 1, "Subscription refresh newest log new count mismatch")
    try expect(logs.last?.itemCount == 2, "Subscription refresh oldest log item count mismatch")

    let disabledService = SubscriptionRefreshService(repository: repository) { _ in Data() }
    do {
        _ = try disabledService.refresh(sourceID: "disabled.feed", fetchedAt: "2026-07-03T10:04:00Z")
        throw SmokeTestError.failed("Disabled subscription refresh should fail")
    } catch let error as SubscriptionRefreshError {
        try expect(error == .disabledSource("disabled.feed"), "Disabled subscription refresh error mismatch")
    }
}

struct SubscriptionSeedItemsSpec: Decodable {
    var sourceID: String
    var fetchedAt: String
    var items: [SubscriptionItem]
}

struct SubscriptionRefreshEnqueueSpec: Decodable {
    var sourceID: String
    var priority: Int
    var enqueuedAt: String
}

func subscriptionAdvancedGoldenSummary(input: JSONValue) throws -> JSONValue {
    let object = try requiredObject(input, "Invalid subscription advanced golden fixture input")
    return .object([
        "sourceFeed": try subscriptionSourceFeedGoldenSummary(input: try requiredObject(
            object["sourceFeed"],
            "Subscription advanced fixture missing sourceFeed"
        )),
        "androidBackup": try subscriptionBackupGoldenSummary(input: try requiredObject(
            object["androidBackup"],
            "Subscription advanced fixture missing androidBackup"
        )),
        "opml": try subscriptionOPMLGoldenSummary(input: try requiredObject(
            object["opml"],
            "Subscription advanced fixture missing opml"
        )),
        "management": try subscriptionManagementGoldenSummary(input: try requiredObject(
            object["management"],
            "Subscription advanced fixture missing management"
        )),
        "refresh": try subscriptionRefreshGoldenSummary(input: try requiredObject(
            object["refresh"],
            "Subscription advanced fixture missing refresh"
        ))
    ])
}

func subscriptionSourceFeedGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    for source in try subscriptionSources(from: input["sources"]) {
        _ = try repository.saveSubscriptionSource(source)
    }

    let feeds = try requiredObject(input["feeds"], "Subscription source/feed fixture missing feeds")
    let parser = SubscriptionFeedParser()
    let rss = try parser.parse(
        data: Data(try requiredString(feeds["rss"], "Subscription source/feed fixture missing rss").utf8),
        kind: .rss
    )
    let atom = try parser.parse(
        data: Data(try requiredString(feeds["atom"], "Subscription source/feed fixture missing atom").utf8),
        kind: .atom
    )
    let json = try parser.parse(
        data: Data(try requiredString(feeds["json"], "Subscription source/feed fixture missing json").utf8),
        kind: .json
    )

    return .object([
        "storedSources": .array(try repository.subscriptionSources().map(subscriptionSourceGoldenSummary)),
        "enabledIDs": .array(try repository.subscriptionSources(enabledOnly: true).map(\.id).map(JSONValue.string)),
        "rss": subscriptionFeedGoldenSummary(rss),
        "atom": subscriptionFeedGoldenSummary(atom),
        "json": subscriptionFeedGoldenSummary(json)
    ])
}

func subscriptionBackupGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    let fileSet = AndroidBackupFileSet(files: [
        AndroidBackupFileName.rssSources: try RoundTrip.encodeValue(input["rssSources"] ?? .array([])),
        AndroidBackupFileName.sourceSub: try RoundTrip.encodeValue(input["sourceSub"] ?? .array([])),
        AndroidBackupFileName.rssStar: try RoundTrip.encodeValue(input["rssStar"] ?? .array([]))
    ])

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let report = try repository.importBackupFileSet(fileSet, id: "subscription-advanced")

    return .object([
        "snapshot": .object([
            "subscriptionSourceCount": .number(Double(try fileSet.subscriptionSources().count)),
            "ruleSubscriptionCount": .number(Double(try fileSet.ruleSubscriptions().count)),
            "rssStarCount": .number(Double(try fileSet.rssStars().count))
        ]),
        "report": .object([
            "importedSubscriptionSourceCount": .number(Double(report.importedSubscriptionSourceCount)),
            "importedRuleSubscriptionCount": .number(Double(report.importedRuleSubscriptionCount)),
            "importedRssStarCount": .number(Double(report.importedRssStarCount))
        ]),
        "importedSources": .array(try repository.subscriptionSources().map(subscriptionSourceGoldenSummary)),
        "ruleSubscriptions": .array(try repository.ruleSubscriptions().map(ruleSubscriptionGoldenSummary)),
        "rssStars": .array(try repository.rssStars().map(rssStarGoldenSummary))
    ])
}

func subscriptionOPMLGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    let opml = try requiredString(input["document"], "Subscription OPML fixture missing document")
    let codec = SubscriptionOPMLCodec()
    let sources = try codec.importSources(data: Data(opml.utf8))
    let exported = try codec.exportSources(sources, title: input["exportTitle"]?.stringValue ?? "Synthetic Export")
    let reimported = try codec.importSources(data: exported)

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let viewModelResult = try MainActor.assumeIsolated { () throws -> JSONValue in
        let viewModel = SubscriptionManagementViewModel(repository: repository)
        let summary = try viewModel.importSources(data: Data(opml.utf8))
        let document = try viewModel.exportSourcesOPMLDocument(title: "ViewModel Export")
        let documentSources = try codec.importSources(data: document.data)
        return .object([
            "importedCount": .number(Double(summary.importedCount)),
            "sourceIDs": .array(viewModel.sources.map(\.id).map(JSONValue.string)),
            "documentSourceCount": .number(Double(documentSources.count))
        ])
    }

    return .object([
        "importedSources": .array(sources.map(subscriptionSourceGoldenSummary)),
        "reimportedURLs": .array(reimported.compactMap(\.url).map(JSONValue.string)),
        "viewModel": viewModelResult
    ])
}

func subscriptionManagementGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    try MainActor.assumeIsolated { () throws -> JSONValue in
        let path = temporaryDatabasePath()
        defer { removeTemporaryDatabase(path: path) }

        let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
        let viewModel = SubscriptionManagementViewModel(repository: repository)
        let importSummary = try viewModel.importSources(data: try RoundTrip.encodeValue(input["sources"] ?? .array([])))

        let seed: SubscriptionSeedItemsSpec = try decodeSmokeValue(
            input["seedItems"],
            "Subscription management fixture missing seedItems"
        )
        _ = try repository.saveSubscriptionFeedItems(seed.items, sourceID: seed.sourceID, fetchedAt: seed.fetchedAt)
        try viewModel.load()

        let initialSources = viewModel.sources.map(subscriptionSourceRowGoldenSummary)
        let initialItems = viewModel.items.map(subscriptionFeedItemRowGoldenSummary)
        let initialUnreadCount = viewModel.unreadItemCount
        let initialGroupSummaries = viewModel.groupSummaries.map(subscriptionGroupSummaryGoldenSummary)

        viewModel.searchText = input["itemSearchText"]?.stringValue ?? ""
        let filteredItemIDs = viewModel.filteredItems.map(\.id)
        viewModel.searchText = ""
        viewModel.showsUnreadOnly = true
        let unreadBeforeReadIDs = viewModel.filteredItems.map(\.id)
        try viewModel.markItemRead(
            id: try requiredString(input["markReadItemID"], "Subscription management fixture missing markReadItemID"),
            isRead: true,
            readAt: input["readAt"]?.stringValue
        )
        let unreadAfterReadIDs = viewModel.filteredItems.map(\.id)
        try viewModel.markItemRead(
            id: try requiredString(input["markReadItemID"], "Subscription management fixture missing markReadItemID"),
            isRead: false,
            readAt: input["unreadAt"]?.stringValue
        )
        let unreadAfterUnreadCount = viewModel.unreadItemCount
        let deletedItemCount = try viewModel.deleteItems(ids: Set(input["deleteItemIDs"]?.arrayValue?.compactMap(\.stringValue) ?? []))
        viewModel.showsUnreadOnly = false

        viewModel.searchText = input["sourceSearchText"]?.stringValue ?? ""
        let filteredSourceIDs = viewModel.filteredSources.map(\.id)
        viewModel.searchText = ""
        try viewModel.setEnabled(
            sourceID: try requiredString(input["enableSourceID"], "Subscription management fixture missing enableSourceID"),
            enabled: true
        )
        let enabledIDs = try repository.subscriptionSources(enabledOnly: true).map(\.id).sorted()
        try viewModel.setEnabled(
            sourceID: try requiredString(input["disableSourceID"], "Subscription management fixture missing disableSourceID"),
            enabled: false
        )
        let enabledAfterDisableIDs = try repository.subscriptionSources(enabledOnly: true).map(\.id).sorted()

        let edit = try requiredObject(input["edit"], "Subscription management fixture missing edit")
        var draft = try viewModel.draft(for: try requiredString(edit["id"], "Subscription management edit missing id"))
        draft.name = try requiredString(edit["name"], "Subscription management edit missing name")
        draft.url = try requiredString(edit["url"], "Subscription management edit missing url")
        draft.group = try requiredString(edit["group"], "Subscription management edit missing group")
        if let kind = edit["kind"]?.stringValue.flatMap(SubscriptionSourceKind.init(rawValue:)) {
            draft.kind = kind
        }
        draft.isEnabled = edit["enabled"]?.boolValue ?? draft.isEnabled
        let editedID = try viewModel.saveDraft(draft)
        let editedSource = try expectValue(
            try repository.subscriptionSource(id: editedID),
            "Subscription management edited source missing"
        )

        let previews = try requiredObject(input["previews"], "Subscription management fixture missing previews")
        let rssPreview = try viewModel.previewFeed(
            text: try requiredString(previews["rss"], "Subscription management fixture missing RSS preview"),
            kind: .rss
        )
        let atomPreview = try viewModel.previewFeedForSource(
            sourceID: editedID,
            data: Data(try requiredString(previews["atom"], "Subscription management fixture missing Atom preview").utf8)
        )
        let jsonPreview = try viewModel.previewFeed(
            text: try requiredString(previews["json"], "Subscription management fixture missing JSON preview"),
            kind: .json
        )

        let conflicts = try viewModel.previewImportConflicts(data: try RoundTrip.encodeValue(input["conflicts"] ?? .array([])))
        let exportedCount = try RoundTrip.decodeArray(try viewModel.exportSources()).count
        let documentCount = try RoundTrip.decodeArray(try viewModel.exportSourcesDocument().data).count
        try viewModel.deleteSources(ids: Set(input["deleteSourceIDs"]?.arrayValue?.compactMap(\.stringValue) ?? []))
        let sourceCountAfterDelete = viewModel.sources.count
        viewModel.importSources(document: SubscriptionSourceJSONDocument(data: try RoundTrip.encodeValue(input["singleDocument"] ?? .object([:]))))
        let sourceCountAfterSingleImport = viewModel.sources.count
        viewModel.importSources(document: SubscriptionSourceJSONDocument(data: Data("not-json".utf8)))

        return .object([
            "importedCount": .number(Double(importSummary.importedCount)),
            "initialSources": .array(initialSources),
            "groupSummaries": .array(initialGroupSummaries),
            "initialItems": .array(initialItems),
            "initialUnreadCount": .number(Double(initialUnreadCount)),
            "filteredItemIDs": .array(filteredItemIDs.map(JSONValue.string)),
            "unreadBeforeReadIDs": .array(unreadBeforeReadIDs.map(JSONValue.string)),
            "unreadAfterReadIDs": .array(unreadAfterReadIDs.map(JSONValue.string)),
            "unreadAfterUnreadCount": .number(Double(unreadAfterUnreadCount)),
            "deletedItemCount": .number(Double(deletedItemCount)),
            "remainingItemIDs": .array(viewModel.items.map(\.id).map(JSONValue.string)),
            "filteredSourceIDs": .array(filteredSourceIDs.map(JSONValue.string)),
            "enabledIDs": .array(enabledIDs.map(JSONValue.string)),
            "enabledAfterDisableIDs": .array(enabledAfterDisableIDs.map(JSONValue.string)),
            "editedSource": subscriptionSourceGoldenSummary(editedSource),
            "previews": .object([
                "rss": subscriptionPreviewGoldenSummary(rssPreview),
                "atom": subscriptionPreviewGoldenSummary(atomPreview),
                "json": subscriptionPreviewGoldenSummary(jsonPreview)
            ]),
            "conflicts": .array(conflicts.map(subscriptionConflictGoldenSummary)),
            "exportedCount": .number(Double(exportedCount)),
            "documentCount": .number(Double(documentCount)),
            "sourceCountAfterDelete": .number(Double(sourceCountAfterDelete)),
            "sourceCountAfterSingleImport": .number(Double(sourceCountAfterSingleImport)),
            "hasErrorAfterInvalidDocument": .bool(viewModel.errorMessage != nil)
        ])
    }
}

func subscriptionRefreshGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    for source in try subscriptionSources(from: input["sources"]) {
        _ = try repository.saveSubscriptionSource(source)
    }

    let enqueues: [SubscriptionRefreshEnqueueSpec] = try decodeSmokeValue(
        input["enqueue"] ?? .array([]),
        "Subscription refresh fixture invalid enqueue list"
    )
    for enqueue in enqueues {
        _ = try repository.enqueueSubscriptionRefresh(
            sourceID: enqueue.sourceID,
            priority: enqueue.priority,
            enqueuedAt: enqueue.enqueuedAt
        )
    }
    let pendingSourceIDs = try repository.subscriptionRefreshQueue(status: .pending).map(\.sourceID)

    let responses = try requiredObject(input["responses"], "Subscription refresh fixture missing responses")
    let service = SubscriptionRefreshService(repository: repository) { source in
        Data(try requiredString(responses[source.id], "Subscription refresh missing response for \(source.id)").utf8)
    }
    let queuedResult = try expectValue(
        try service.runNext(
            startedAt: try requiredString(input["queueStartedAt"], "Subscription refresh fixture missing queueStartedAt"),
            finishedAt: try requiredString(input["queueFinishedAt"], "Subscription refresh fixture missing queueFinishedAt")
        ),
        "Subscription refresh runNext should return a result"
    )

    let rssSourceID = try requiredString(input["rssSourceID"], "Subscription refresh fixture missing rssSourceID")
    let rssV1 = try SubscriptionRefreshService(repository: repository) { _ in
        Data(try requiredString(responses["rssV1"], "Subscription refresh fixture missing rssV1").utf8)
    }.refresh(
        sourceID: rssSourceID,
        fetchedAt: try requiredString(input["rssV1FetchedAt"], "Subscription refresh fixture missing rssV1FetchedAt")
    )

    let readItemID = try requiredString(input["markReadItemID"], "Subscription refresh fixture missing markReadItemID")
    try repository.markSubscriptionFeedItemRead(
        id: readItemID,
        isRead: true,
        readAt: input["readAt"]?.stringValue
    )

    let rssV2 = try SubscriptionRefreshService(repository: repository) { _ in
        Data(try requiredString(responses["rssV2"], "Subscription refresh fixture missing rssV2").utf8)
    }.refresh(
        sourceID: rssSourceID,
        fetchedAt: try requiredString(input["rssV2FetchedAt"], "Subscription refresh fixture missing rssV2FetchedAt")
    )

    let readRecord = try repository.subscriptionFeedItems(sourceID: rssSourceID)
        .first { $0.id == readItemID }
    let disabledSourceID = try requiredString(input["disabledSourceID"], "Subscription refresh fixture missing disabledSourceID")
    let disabledError: JSONValue
    do {
        _ = try service.refresh(
            sourceID: disabledSourceID,
            fetchedAt: input["disabledFetchedAt"]?.stringValue ?? "2026-07-04T00:00:00Z"
        )
        disabledError = .null
    } catch let error as SubscriptionRefreshError {
        disabledError = .string(String(describing: error))
    }

    return .object([
        "pendingSourceIDs": .array(pendingSourceIDs.map(JSONValue.string)),
        "queuedResult": subscriptionSaveResultGoldenSummary(queuedResult),
        "succeededRefreshSourceIDs": .array(try repository.subscriptionRefreshQueue(status: .succeeded).map(\.sourceID).map(JSONValue.string)),
        "rssV1": subscriptionSaveResultGoldenSummary(rssV1),
        "rssV2": subscriptionSaveResultGoldenSummary(rssV2),
        "unreadTotal": .number(Double(try repository.subscriptionUnreadCount())),
        "unreadRSSCount": .number(Double(try repository.subscriptionUnreadCount(sourceID: rssSourceID))),
        "readRecord": readRecord.map(subscriptionFeedRecordGoldenSummary) ?? .null,
        "unreadRSSIDs": .array(try repository.subscriptionFeedItems(sourceID: rssSourceID, unreadOnly: true).map(\.id).map(JSONValue.string)),
        "logs": .array(try repository.subscriptionRefreshLogs(sourceID: rssSourceID).map(subscriptionRefreshLogGoldenSummary)),
        "disabledError": disabledError
    ])
}

func subscriptionSources(from value: JSONValue?) throws -> [SubscriptionSourceEnvelope] {
    (value?.arrayValue ?? []).compactMap { element in
        guard let object = element.objectValue else {
            return nil
        }
        return SubscriptionSourceEnvelope(raw: object)
    }
}

func subscriptionSourceGoldenSummary(_ source: SubscriptionSourceEnvelope) -> JSONValue {
    .object([
        "id": .string(source.id),
        "name": source.name.map(JSONValue.string) ?? .null,
        "url": source.url.map(JSONValue.string) ?? .null,
        "group": source.group.map(JSONValue.string) ?? .null,
        "kind": .string(source.kind.rawValue),
        "isEnabled": .bool(source.isEnabled),
        "unknownCompatibilityField": source.raw["unknownCompatibilityField"] ?? .null,
        "opmlHtmlURL": source.raw["opmlAttributes"]?.objectValue?["htmlUrl"] ?? .null
    ])
}

func subscriptionFeedGoldenSummary(_ feed: SubscriptionFeed) -> JSONValue {
    .object([
        "title": feed.title.map(JSONValue.string) ?? .null,
        "items": .array(feed.items.map(subscriptionItemGoldenSummary))
    ])
}

func subscriptionItemGoldenSummary(_ item: SubscriptionItem) -> JSONValue {
    .object([
        "title": .string(item.title),
        "url": item.url.map(JSONValue.string) ?? .null,
        "summary": item.summary.map(JSONValue.string) ?? .null,
        "publishedAt": item.publishedAt.map(JSONValue.string) ?? .null
    ])
}

func subscriptionFeedRecordGoldenSummary(_ record: SubscriptionFeedItemRecord) -> JSONValue {
    .object([
        "id": .string(record.id),
        "sourceID": .string(record.sourceID),
        "title": .string(record.title),
        "url": record.url.map(JSONValue.string) ?? .null,
        "summary": record.summary.map(JSONValue.string) ?? .null,
        "publishedAt": record.publishedAt.map(JSONValue.string) ?? .null,
        "fetchedAt": .string(record.fetchedAt),
        "isRead": .bool(record.isRead),
        "readAt": record.readAt.map(JSONValue.string) ?? .null
    ])
}

func subscriptionSaveResultGoldenSummary(_ result: SubscriptionFeedSaveResult) -> JSONValue {
    .object([
        "sourceID": .string(result.sourceID),
        "fetchedCount": .number(Double(result.fetchedCount)),
        "insertedCount": .number(Double(result.insertedCount)),
        "updatedCount": .number(Double(result.updatedCount)),
        "itemIDs": .array(result.itemIDs.map(JSONValue.string))
    ])
}

func ruleSubscriptionGoldenSummary(_ subscription: RuleSubscriptionEnvelope) -> JSONValue {
    .object([
        "id": .string(subscription.id),
        "name": subscription.name.map(JSONValue.string) ?? .null,
        "url": subscription.url.map(JSONValue.string) ?? .null,
        "ruleType": .number(Double(subscription.ruleType)),
        "customOrder": .number(Double(subscription.customOrder)),
        "autoUpdate": .bool(subscription.autoUpdate),
        "sourceURL": subscription.sourceURL.map(JSONValue.string) ?? .null,
        "unknownCompatibilityField": subscription.raw["unknownCompatibilityField"] ?? .null
    ])
}

func rssStarGoldenSummary(_ star: RssStarEnvelope) -> JSONValue {
    .object([
        "id": .string(star.id),
        "origin": star.origin.map(JSONValue.string) ?? .null,
        "title": star.title.map(JSONValue.string) ?? .null,
        "link": star.link.map(JSONValue.string) ?? .null,
        "group": star.group.map(JSONValue.string) ?? .null,
        "starTime": star.starTime.map(JSONValue.string) ?? .null,
        "pubDate": star.pubDate.map(JSONValue.string) ?? .null,
        "type": .number(Double(star.type)),
        "durPos": .number(Double(star.durPos)),
        "unknownCompatibilityField": star.raw["unknownCompatibilityField"] ?? .null
    ])
}

func subscriptionSourceRowGoldenSummary(_ row: SubscriptionSourceRowState) -> JSONValue {
    .object([
        "id": .string(row.id),
        "name": .string(row.name),
        "url": row.url.map(JSONValue.string) ?? .null,
        "group": row.group.map(JSONValue.string) ?? .null,
        "kind": .string(row.kind.rawValue),
        "isEnabled": .bool(row.isEnabled)
    ])
}

func subscriptionFeedItemRowGoldenSummary(_ row: SubscriptionFeedItemRowState) -> JSONValue {
    .object([
        "id": .string(row.id),
        "sourceID": .string(row.sourceID),
        "title": .string(row.title),
        "url": row.url.map(JSONValue.string) ?? .null,
        "summary": row.summary.map(JSONValue.string) ?? .null,
        "publishedAt": row.publishedAt.map(JSONValue.string) ?? .null,
        "fetchedAt": .string(row.fetchedAt),
        "isRead": .bool(row.isRead)
    ])
}

func subscriptionGroupSummaryGoldenSummary(_ summary: SubscriptionSourceGroupSummary) -> JSONValue {
    .object([
        "name": .string(summary.name),
        "totalCount": .number(Double(summary.totalCount)),
        "enabledCount": .number(Double(summary.enabledCount))
    ])
}

func subscriptionPreviewGoldenSummary(_ preview: SubscriptionFeedPreview) -> JSONValue {
    .object([
        "sourceID": preview.sourceID.map(JSONValue.string) ?? .null,
        "kind": .string(preview.kind.rawValue),
        "title": preview.title.map(JSONValue.string) ?? .null,
        "items": .array(preview.items.map(subscriptionItemGoldenSummary))
    ])
}

func subscriptionConflictGoldenSummary(_ conflict: SubscriptionSourceImportConflict) -> JSONValue {
    .object([
        "id": .string(conflict.id),
        "incomingName": .string(conflict.incomingName),
        "existingName": conflict.existingName.map(JSONValue.string) ?? .null,
        "resolution": .string(conflict.resolution.rawValue)
    ])
}

func subscriptionRefreshLogGoldenSummary(_ log: SubscriptionRefreshLog) -> JSONValue {
    .object([
        "id": .string(log.id),
        "sourceID": .string(log.sourceID),
        "status": .string(log.status.rawValue),
        "itemCount": .number(Double(log.itemCount)),
        "newItemCount": .number(Double(log.newItemCount)),
        "checkedAt": .string(log.checkedAt),
        "message": log.message.map(JSONValue.string) ?? .null
    ])
}

func testSubscriptionAdvancedGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("subscription-advanced.seed", subdirectory: "Fixtures/golden"))
    guard let input = fixture["input"], let expected = fixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid subscription advanced golden fixture")
    }

    let actual = try subscriptionAdvancedGoldenSummary(input: input)
    let report = CompatibilityGoldenSuite().diff(expected: expected, actual: actual, kind: .field)
    try expect(
        report.isEmpty,
        "Subscription advanced golden fixture should not report diff: \(report.entries)"
    )
}

func testTtsEngineRoundTripAndRequestRendering() throws {
    let config = try TtsEngineConfig(data: fixtureData("tts-engine.seed"))
    let roundTripped = try TtsEngineConfig(data: config.exportedData())
    let request = roundTripped.renderRequest(text: "hello synthetic", voice: "seed")

    try expect(roundTripped.raw == config.raw, "TTS config raw fields changed")
    try expect(roundTripped.isEnabled, "TTS enabled flag mismatch")
    try expect(roundTripped.voiceParameters.voice == "seed", "TTS voice parameter mismatch")
    try expect(roundTripped.voiceParameters.speed == 1.0, "TTS speed parameter mismatch")
    try expect(request.method == "POST", "TTS method mismatch")
    try expect(request.url == "https://tts.example.invalid/speak", "TTS URL mismatch")
    try expect(request.charset == "utf-8", "TTS charset mismatch")
    try expect(request.headers["X-Test"] == "compat", "TTS custom header mismatch")
    try expect(request.headers["X-Voice-Alias"] == "seed", "TTS header array object mismatch")
    try expect(request.headers["Content-Type"] == "application/json; charset=utf-8", "TTS content type mismatch")
    try expect(request.body == "{\"text\":\"hello synthetic\",\"voice\":\"seed\"}", "TTS body mismatch")

    let androidStyle = TtsEngineConfig(raw: [
        "name": .string("Android Style TTS"),
        "url": .string("https://tts.example.invalid/read?text={{text}}"),
        "header": .string("User-Agent: ReadCompatibility\nX-TTS: synthetic"),
        "contentType": .string("audio/mpeg"),
        "charset": .string("utf-8")
    ])
    let androidRequest = androidStyle.renderRequest(text: "hello")
    try expect(
        androidRequest.headers["User-Agent"] == "ReadCompatibility",
        "Android-style TTS header string mismatch"
    )
    try expect(androidRequest.headers["X-TTS"] == "synthetic", "Android-style TTS custom header mismatch")

    let encodedAliasConfig = TtsEngineConfig(raw: [
        "name": .string("Encoded Alias TTS"),
        "url": .string("https://tts.example.invalid/safe?q={encodedText}&s={speakTextEncoded}&c={urlEncodedContent}"),
        "method": .string("POST"),
        "body": .string("encoded={{urlEncodedSpeakText}}&raw={{text}}")
    ])
    let encodedRequest = encodedAliasConfig.renderRequest(text: "A&B=1 + 中")
    let encodedValue = "A%26B%3D1%20%2B%20%E4%B8%AD"
    try expect(
        encodedRequest.url == "https://tts.example.invalid/safe?q=\(encodedValue)&s=\(encodedValue)&c=\(encodedValue)",
        "TTS encoded text alias URL mismatch"
    )
    try expect(
        encodedRequest.body == "encoded=\(encodedValue)&raw=A&B=1 + 中",
        "TTS encoded text alias body mismatch"
    )
}

func testTtsEngineAndroidFieldAliases() throws {
    let config = try TtsEngineConfig(data: fixtureData("tts-engine-android-fields.seed"))
    let roundTripped = try TtsEngineConfig(data: config.exportedData())
    let request = roundTripped.renderRequest(text: "hello synthetic")

    try expect(roundTripped.raw == config.raw, "TTS Android alias raw fields changed")
    try expect(roundTripped.raw["unknownCompatibilityField"] == .string("preserve-me"), "TTS unknown alias field not preserved")
    try expect(roundTripped.isEnabled, "TTS enable alias mismatch")
    try expect(roundTripped.voiceParameters.voice == "aliasVoice", "TTS voiceName alias mismatch")
    try expect(roundTripped.voiceParameters.speed == 1.25, "TTS speechRate alias mismatch")
    try expect(roundTripped.voiceParameters.pitch == 0.9, "TTS speechPitch alias mismatch")
    try expect(roundTripped.voiceParameters.volume == 0.8, "TTS speechVolume alias mismatch")
    try expect(request.method == "POST", "TTS requestMethod alias mismatch")
    try expect(
        request.url == "https://tts.example.invalid/alias?voice=aliasVoice&q=hello%20synthetic",
        "TTS requestUrl or variable alias rendering mismatch"
    )
    try expect(request.charset == "utf-8", "TTS encoding alias mismatch")
    try expect(request.headers["X-Voice"] == "aliasVoice", "TTS voiceName header alias mismatch")
    try expect(request.headers["X-Speed"] == "1.25", "TTS speechRate header alias mismatch")
    try expect(request.headers["X-Array-Voice"] == "aliasVoice", "TTS headers array object mismatch")
    try expect(request.headers["X-Array-Rate"] == "1.25", "TTS headers array string mismatch")
    try expect(request.headers["Content-Type"] == "application/json; charset=utf-8", "TTS content_type alias mismatch")
    try expect(
        request.body == "{\"text\":\"hello synthetic\",\"rate\":\"1.25\",\"pitch\":\"0.9\",\"volume\":\"0.8\"}",
        "TTS requestBody alias mismatch"
    )
}

func ttsAdvancedGoldenSummary(input: JSONValue) throws -> JSONValue {
    guard let object = input.objectValue else {
        throw SmokeTestError.failed("Invalid TTS advanced golden input")
    }

    return .object([
        "playbackQueue": try ttsPlaybackQueueGoldenSummary(input: object["playbackQueue"]?.objectValue ?? [:]),
        "systemSpeech": try ttsSystemSpeechGoldenSummary(input: object["systemSpeech"]?.objectValue ?? [:]),
        "nowPlaying": try ttsNowPlayingGoldenSummary(input: object["nowPlaying"]?.objectValue ?? [:]),
        "management": try ttsManagementGoldenSummary(input: object["management"]?.objectValue ?? [:])
    ])
}

func ttsPlaybackQueueGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    var queue = SpeechPlaybackQueue(
        utterances: try speechUtterances(from: input["utterances"]?.arrayValue ?? []),
        backgroundPolicy: speechBackgroundPolicy(from: input["backgroundPolicy"]?.objectValue ?? [:])
    )
    queue.start()
    let started = speechQueueGoldenSummary(queue)
    queue.updateProgress(characterOffset: Int(input["progressOffset"]?.numberValue ?? 0))
    let progressed = speechQueueGoldenSummary(queue)
    queue.pause()
    let paused = speechQueueGoldenSummary(queue)
    queue.resume()
    let resumed = speechQueueGoldenSummary(queue)
    queue.next()
    let next = speechQueueGoldenSummary(queue)
    queue.previous()
    let previous = speechQueueGoldenSummary(queue)
    queue.stop()
    let stopped = speechQueueGoldenSummary(queue)

    return .object([
        "started": started,
        "progressed": progressed,
        "paused": paused,
        "resumed": resumed,
        "next": next,
        "previous": previous,
        "stopped": stopped
    ])
}

func ttsSystemSpeechGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    let config = systemSpeechConfig(from: input["config"]?.objectValue ?? [:])
    guard
        let utteranceObject = input["utterance"]?.objectValue,
        let utteranceID = utteranceObject["id"]?.stringValue,
        let text = utteranceObject["text"]?.stringValue
    else {
        throw SmokeTestError.failed("Invalid system speech utterance input")
    }

    let utterance = config.utterance(
        id: utteranceID,
        title: utteranceObject["title"]?.stringValue,
        text: text,
        voiceIdentifier: utteranceObject["voiceIdentifier"]?.stringValue,
        rate: utteranceObject["rate"]?.numberValue,
        pitch: utteranceObject["pitch"]?.numberValue,
        volume: utteranceObject["volume"]?.numberValue
    )
    let overrideObject = input["overrideUtterance"]?.objectValue ?? [:]
    let overrideUtterance = config.utterance(
        id: overrideObject["id"]?.stringValue ?? "override",
        text: overrideObject["text"]?.stringValue ?? "",
        voiceIdentifier: overrideObject["voiceIdentifier"]?.stringValue,
        rate: overrideObject["rate"]?.numberValue
    )

    var queue = SpeechPlaybackQueue(utterances: [utterance, overrideUtterance])
    queue.start()
    let disabledAction = queue.advanceActionAfterCurrentUtterance(sleepTimer: .disabled)
    let beforeDeadline = queue.advanceActionAfterCurrentUtterance(
        elapsedSeconds: input["beforeDeadlineSeconds"]?.numberValue ?? 0,
        sleepTimer: .afterSeconds(input["deadlineSeconds"]?.numberValue ?? 0)
    )
    let atDeadline = queue.advanceActionAfterCurrentUtterance(
        elapsedSeconds: input["deadlineSeconds"]?.numberValue ?? 0,
        sleepTimer: .afterSeconds(input["deadlineSeconds"]?.numberValue ?? 0)
    )
    let utteranceStop = queue.completeCurrentUtterance(sleepTimer: .afterUtterances(1))
    let afterUtteranceStop = speechQueueGoldenSummary(queue)
    queue.start(index: 1)
    let overrideState = speechQueueGoldenSummary(queue)
    let finishAction = queue.completeCurrentUtterance()
    let finishedState = speechQueueGoldenSummary(queue)

    return .object([
        "utterance": speechUtteranceGoldenSummary(utterance),
        "overrideUtterance": speechUtteranceGoldenSummary(overrideUtterance),
        "actions": .object([
            "disabled": speechAdvanceActionGoldenSummary(disabledAction),
            "beforeDeadline": speechAdvanceActionGoldenSummary(beforeDeadline),
            "atDeadline": speechAdvanceActionGoldenSummary(atDeadline),
            "afterUtterances": speechAdvanceActionGoldenSummary(utteranceStop),
            "finish": speechAdvanceActionGoldenSummary(finishAction)
        ]),
        "afterUtteranceStop": afterUtteranceStop,
        "overrideState": overrideState,
        "finishedState": finishedState
    ])
}

func ttsNowPlayingGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    var queue = SpeechPlaybackQueue(
        utterances: try speechUtterances(from: input["utterances"]?.arrayValue ?? []),
        backgroundPolicy: speechBackgroundPolicy(from: input["backgroundPolicy"]?.objectValue ?? [:])
    )
    queue.start()
    queue.updateProgress(characterOffset: Int(input["progressOffset"]?.numberValue ?? 0))
    let playing = queue.nowPlayingPlan(bookTitle: input["bookTitle"]?.stringValue)
    queue.pause()
    let paused = queue.nowPlayingPlan(bookTitle: input["bookTitle"]?.stringValue)

    var foregroundOnly = SpeechPlaybackQueue(
        utterances: try speechUtterances(from: input["foregroundOnlyUtterances"]?.arrayValue ?? []),
        backgroundPolicy: SpeechBackgroundAudioPolicy(allowsBackgroundPlayback: false)
    )
    foregroundOnly.start()
    let foreground = foregroundOnly.nowPlayingPlan()

    return .object([
        "playing": nowPlayingPlanGoldenSummary(playing),
        "paused": nowPlayingPlanGoldenSummary(paused),
        "foregroundOnly": nowPlayingPlanGoldenSummary(foreground)
    ])
}

func ttsManagementGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    try MainActor.assumeIsolated {
        let path = temporaryDatabasePath()
        defer { removeTemporaryDatabase(path: path) }

        let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
        let viewModel = TtsEngineManagementViewModel(repository: repository)
        let importData = try RoundTrip.encodeArray(input["engines"]?.arrayValue ?? [])
        let summary = try viewModel.importEngines(data: importData)

        viewModel.searchText = input["searchText"]?.stringValue ?? ""
        let filtered = viewModel.filteredEngines.map(ttsEngineRowGoldenSummary)

        if let toggle = input["toggle"]?.objectValue,
           let id = toggle["id"]?.stringValue,
           let enabled = toggle["enabled"]?.boolValue {
            try viewModel.setEnabled(engineID: id, enabled: enabled)
        }
        let toggledEngine = try repository.ttsEngine(id: input["toggle"]?.objectValue?["id"]?.stringValue ?? "")

        let testEngineID = input["test"]?.objectValue?["id"]?.stringValue ?? ""
        let testText = input["test"]?.objectValue?["text"]?.stringValue ?? ""
        let testResult = try viewModel.testEngine(engineID: testEngineID, text: testText)

        let editInput = input["edit"]?.objectValue ?? [:]
        var draft = try viewModel.draft(for: editInput["id"]?.stringValue)
        if let name = editInput["name"]?.stringValue { draft.name = name }
        if let url = editInput["url"]?.stringValue { draft.url = url }
        if let method = editInput["method"]?.stringValue { draft.method = method }
        if let body = editInput["body"]?.stringValue { draft.body = body }
        if let voice = editInput["voice"]?.stringValue { draft.voice = voice }
        if let speed = editInput["speed"]?.numberValue { draft.speed = speed }
        if let pitch = editInput["pitch"]?.numberValue { draft.pitch = pitch }
        if let volume = editInput["volume"]?.numberValue { draft.volume = volume }
        let editedID = try viewModel.saveDraft(draft)
        let editedEngine = try repository.ttsEngine(id: editedID)
        let debugResult = try viewModel.debugEngine(engineID: editedID, text: input["debugText"]?.stringValue ?? "")

        let conflictData = try RoundTrip.encodeArray(input["conflicts"]?.arrayValue ?? [])
        let conflicts = try viewModel.previewImportConflicts(data: conflictData)
        let exportedCount = try RoundTrip.decodeArray(viewModel.exportEngines()).count

        try viewModel.deleteEngines(ids: [input["deleteID"]?.stringValue ?? ""])
        let countAfterDelete = viewModel.engines.count

        viewModel.importEngines(document: TtsEngineJSONDocument(data: try RoundTrip.encodeValue(input["singleDocumentEngine"] ?? .object([:]))))
        let countAfterDocumentImport = viewModel.engines.count
        viewModel.importEngines(document: TtsEngineJSONDocument(data: Data("not-json".utf8)))

        return .object([
            "importedCount": .number(Double(summary.importedCount)),
            "engineRows": .array(viewModel.engines.map(ttsEngineRowGoldenSummary)),
            "filteredRows": .array(filtered),
            "toggledEnabled": .bool(toggledEngine?.isEnabled ?? false),
            "testRequest": testResult.map { ttsRequestGoldenSummary($0.request) } ?? .null,
            "edited": ttsEngineConfigGoldenSummary(editedEngine),
            "debug": .object([
                "request": ttsRequestGoldenSummary(debugResult.request),
                "trace": .array(debugResult.trace.map(JSONValue.string))
            ]),
            "conflicts": .array(conflicts.map(ttsConflictGoldenSummary)),
            "exportedCount": .number(Double(exportedCount)),
            "countAfterDelete": .number(Double(countAfterDelete)),
            "countAfterDocumentImport": .number(Double(countAfterDocumentImport)),
            "invalidImportHasError": .bool(viewModel.errorMessage != nil)
        ])
    }
}

func speechUtterances(from values: [JSONValue]) throws -> [SpeechUtterance] {
    try values.map { value in
        guard let object = value.objectValue, let id = object["id"]?.stringValue, let text = object["text"]?.stringValue else {
            throw SmokeTestError.failed("Invalid speech utterance input")
        }
        return SpeechUtterance(
            id: id,
            title: object["title"]?.stringValue,
            text: text,
            voice: object["voice"]?.stringValue,
            speed: object["speed"]?.numberValue ?? 1,
            pitch: object["pitch"]?.numberValue ?? 1,
            volume: object["volume"]?.numberValue ?? 1
        )
    }
}

func speechBackgroundPolicy(from object: [String: JSONValue]) -> SpeechBackgroundAudioPolicy {
    SpeechBackgroundAudioPolicy(
        allowsBackgroundPlayback: object["allowsBackgroundPlayback"]?.boolValue ?? true,
        pausesOnInterruption: object["pausesOnInterruption"]?.boolValue ?? true
    )
}

func systemSpeechConfig(from object: [String: JSONValue]) -> SystemSpeechConfig {
    SystemSpeechConfig(
        voiceIdentifier: object["voiceIdentifier"]?.stringValue,
        languageCode: object["languageCode"]?.stringValue,
        rate: object["rate"]?.numberValue ?? 1,
        pitch: object["pitch"]?.numberValue ?? 1,
        volume: object["volume"]?.numberValue ?? 1
    )
}

func speechQueueGoldenSummary(_ queue: SpeechPlaybackQueue) -> JSONValue {
    .object([
        "status": .string(queue.status.rawValue),
        "currentIndex": queue.currentIndex.map { .number(Double($0)) } ?? .null,
        "currentUtterance": queue.currentUtterance.map(speechUtteranceGoldenSummary) ?? .null,
        "characterOffset": .number(Double(queue.characterOffset)),
        "progress": .number(queue.progress),
        "allowsBackgroundPlayback": .bool(queue.backgroundPolicy.allowsBackgroundPlayback)
    ])
}

func speechUtteranceGoldenSummary(_ utterance: SpeechUtterance) -> JSONValue {
    .object([
        "id": .string(utterance.id),
        "title": utterance.title.map(JSONValue.string) ?? .null,
        "text": .string(utterance.text),
        "voice": utterance.voice.map(JSONValue.string) ?? .null,
        "speed": .number(utterance.speed),
        "pitch": .number(utterance.pitch),
        "volume": .number(utterance.volume)
    ])
}

func speechAdvanceActionGoldenSummary(_ action: SpeechPlaybackAdvanceAction) -> JSONValue {
    switch action {
    case .advance(let index):
        return .object(["type": .string("advance"), "toIndex": .number(Double(index))])
    case .stop:
        return .object(["type": .string("stop")])
    case .finishQueue:
        return .object(["type": .string("finishQueue")])
    }
}

func nowPlayingPlanGoldenSummary(_ plan: SpeechNowPlayingPlan) -> JSONValue {
    .object([
        "metadata": plan.metadata.map(nowPlayingMetadataGoldenSummary) ?? .null,
        "enabledCommands": .array(plan.remoteCommands.enabledCommands.map { .string($0.rawValue) }),
        "disabledCommands": .array(plan.remoteCommands.disabledCommands.map { .string($0.rawValue) }),
        "shouldActivateBackgroundAudio": .bool(plan.shouldActivateBackgroundAudio)
    ])
}

func nowPlayingMetadataGoldenSummary(_ metadata: SpeechNowPlayingMetadata) -> JSONValue {
    .object([
        "title": .string(metadata.title),
        "chapterTitle": metadata.chapterTitle.map(JSONValue.string) ?? .null,
        "utteranceID": .string(metadata.utteranceID),
        "queueIndex": .number(Double(metadata.queueIndex)),
        "queueCount": .number(Double(metadata.queueCount)),
        "elapsedCharacterOffset": .number(Double(metadata.elapsedCharacterOffset)),
        "totalCharacterCount": .number(Double(metadata.totalCharacterCount)),
        "progress": .number(metadata.progress),
        "playbackRate": .number(metadata.playbackRate),
        "voice": metadata.voice.map(JSONValue.string) ?? .null
    ])
}

func ttsRequestGoldenSummary(_ request: TtsRequest) -> JSONValue {
    .object([
        "method": .string(request.method),
        "url": .string(request.url),
        "headers": .object(request.headers.reduce(into: [String: JSONValue]()) { result, item in
            result[item.key] = .string(item.value)
        }),
        "body": request.body.map(JSONValue.string) ?? .null,
        "charset": .string(request.charset)
    ])
}

func ttsEngineRowGoldenSummary(_ row: TtsEngineRowState) -> JSONValue {
    .object([
        "id": .string(row.id),
        "name": .string(row.name),
        "url": .string(row.url),
        "method": .string(row.method),
        "voice": row.voice.map(JSONValue.string) ?? .null,
        "isEnabled": .bool(row.isEnabled)
    ])
}

func ttsEngineConfigGoldenSummary(_ engine: TtsEngineConfig?) -> JSONValue {
    guard let engine else {
        return .null
    }
    return .object([
        "name": engine.name.map(JSONValue.string) ?? .null,
        "url": .string(engine.urlTemplate),
        "method": .string(engine.method),
        "voice": engine.voiceParameters.voice.map(JSONValue.string) ?? .null,
        "speed": engine.voiceParameters.speed.map { .number($0) } ?? .null,
        "pitch": engine.voiceParameters.pitch.map { .number($0) } ?? .null,
        "volume": engine.voiceParameters.volume.map { .number($0) } ?? .null,
        "unknownCompatibilityField": engine.raw["unknownCompatibilityField"] ?? .null
    ])
}

func ttsConflictGoldenSummary(_ conflict: TtsEngineImportConflict) -> JSONValue {
    .object([
        "id": .string(conflict.id),
        "incomingName": .string(conflict.incomingName),
        "existingName": conflict.existingName.map(JSONValue.string) ?? .null,
        "resolution": .string(conflict.resolution.rawValue)
    ])
}

func testTtsAdvancedGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("tts-advanced.seed", subdirectory: "Fixtures/golden"))
    guard let input = fixture["input"], let expected = fixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid TTS advanced golden fixture")
    }

    let actual = try ttsAdvancedGoldenSummary(input: input)
    let report = CompatibilityGoldenSuite().diff(expected: expected, actual: actual, kind: .field)
    if !report.isEmpty {
        let details = report.entries.prefix(8)
            .map { "\($0.path): expected=\($0.expected) actual=\($0.actual)" }
            .joined(separator: "; ")
        throw SmokeTestError.failed("TTS advanced golden fixture diff: \(details)")
    }
}

func testSpeechPlaybackQueue() throws {
    var queue = SpeechPlaybackQueue(utterances: [
        SpeechUtterance(id: "c1", title: "Chapter 1", text: "hello synthetic", voice: "seed"),
        SpeechUtterance(id: "c2", title: "Chapter 2", text: "next synthetic", speed: 1.2)
    ])

    try expect(queue.backgroundPolicy.allowsBackgroundPlayback, "Speech background policy default mismatch")
    queue.start()
    try expect(queue.status == .playing, "Speech queue did not start")
    try expect(queue.currentUtterance?.id == "c1", "Speech queue current utterance mismatch")
    queue.updateProgress(characterOffset: 5)
    try expect(queue.progress > 0, "Speech progress did not update")
    queue.pause()
    try expect(queue.status == .paused, "Speech queue did not pause")
    queue.resume()
    try expect(queue.status == .playing, "Speech queue did not resume")
    queue.next()
    try expect(queue.currentUtterance?.id == "c2", "Speech queue did not advance")
    queue.previous()
    try expect(queue.currentUtterance?.id == "c1", "Speech queue did not go back")
    queue.stop()
    try expect(queue.status == .idle, "Speech queue did not stop")
}

func testSystemSpeechConfigAndSleepTimer() throws {
    let config = SystemSpeechConfig(
        voiceIdentifier: "com.apple.synthetic.voice",
        languageCode: "zh-Hans",
        rate: 4,
        pitch: 0.1,
        volume: 2
    )
    let utterance = config.utterance(id: "u1", title: "Chapter 1", text: "synthetic text")

    try expect(utterance.voice == "com.apple.synthetic.voice", "System speech voice mismatch")
    try expect(utterance.speed == 3, "System speech rate clamp mismatch")
    try expect(utterance.pitch == 0.5, "System speech pitch clamp mismatch")
    try expect(utterance.volume == 1, "System speech volume clamp mismatch")

    var queue = SpeechPlaybackQueue(utterances: [
        utterance,
        config.utterance(id: "u2", text: "next text", voiceIdentifier: "override.voice", rate: 0.05)
    ])
    queue.start()

    try expect(
        queue.advanceActionAfterCurrentUtterance(sleepTimer: .disabled) == .advance(toIndex: 1),
        "Disabled sleep timer should advance"
    )
    try expect(
        queue.advanceActionAfterCurrentUtterance(elapsedSeconds: 29, sleepTimer: .afterSeconds(30)) == .advance(toIndex: 1),
        "Sleep timer seconds should not stop before deadline"
    )
    try expect(
        queue.advanceActionAfterCurrentUtterance(elapsedSeconds: 30, sleepTimer: .afterSeconds(30)) == .stop,
        "Sleep timer seconds should stop at deadline"
    )
    try expect(
        queue.completeCurrentUtterance(sleepTimer: .afterUtterances(1)) == .stop,
        "Sleep timer utterance count should stop"
    )
    try expect(queue.status == .idle, "Sleep timer stop should idle queue")

    queue.start(index: 1)
    try expect(queue.currentUtterance?.voice == "override.voice", "System speech override voice mismatch")
    try expect(queue.currentUtterance?.speed == 0.1, "System speech override rate clamp mismatch")
    try expect(queue.completeCurrentUtterance() == .finishQueue, "Last utterance should finish queue")
    try expect(queue.status == .finished, "Queue should finish after last utterance")
}

func testSpeechNowPlayingPlan() throws {
    var queue = SpeechPlaybackQueue(utterances: [
        SpeechUtterance(id: "u1", title: "Chapter 1", text: "hello synthetic", voice: "voice.one", speed: 1.2),
        SpeechUtterance(id: "u2", title: "Chapter 2", text: "next synthetic", voice: "voice.two")
    ])
    queue.start()
    queue.updateProgress(characterOffset: 5)

    let playingPlan = queue.nowPlayingPlan(bookTitle: "Synthetic Book")
    try expect(playingPlan.metadata?.title == "Synthetic Book", "Now playing metadata title mismatch")
    try expect(playingPlan.metadata?.chapterTitle == "Chapter 1", "Now playing metadata chapter mismatch")
    try expect(playingPlan.metadata?.utteranceID == "u1", "Now playing metadata utterance mismatch")
    try expect(playingPlan.metadata?.elapsedCharacterOffset == 5, "Now playing offset mismatch")
    try expect(playingPlan.metadata?.playbackRate == 1.2, "Now playing rate mismatch")
    try expect(playingPlan.remoteCommands.isEnabled(.pause), "Now playing should enable pause")
    try expect(playingPlan.remoteCommands.isEnabled(.stop), "Now playing should enable stop")
    try expect(playingPlan.remoteCommands.isEnabled(.next), "Now playing should enable next")
    try expect(playingPlan.remoteCommands.isEnabled(.seekForward), "Now playing should enable seek")
    try expect(!playingPlan.remoteCommands.isEnabled(.play), "Now playing should not enable play while playing")
    try expect(playingPlan.shouldActivateBackgroundAudio, "Now playing should request background audio while playing")

    let roundTripped = try JSONDecoder().decode(
        SpeechNowPlayingPlan.self,
        from: JSONEncoder().encode(playingPlan)
    )
    try expect(roundTripped == playingPlan, "Now playing plan did not round-trip")

    queue.pause()
    let pausedPlan = queue.nowPlayingPlan(bookTitle: "Synthetic Book")
    try expect(pausedPlan.metadata?.playbackRate == 0, "Paused now playing rate mismatch")
    try expect(pausedPlan.remoteCommands.isEnabled(.play), "Paused now playing should enable play")
    try expect(!pausedPlan.remoteCommands.isEnabled(.pause), "Paused now playing should not enable pause")

    let idleQueue = SpeechPlaybackQueue(utterances: [
        SpeechUtterance(id: "u-idle", title: "Idle", text: "idle synthetic")
    ])
    let idleBlockedPlan = idleQueue.nowPlayingPlan(allowsRemoteStartWhenIdle: false)
    try expect(!idleBlockedPlan.remoteCommands.isEnabled(.play), "Disabled media-button start should not enable idle play")
    let idleAllowedPlan = idleQueue.nowPlayingPlan(allowsRemoteStartWhenIdle: true)
    try expect(idleAllowedPlan.remoteCommands.isEnabled(.play), "Enabled media-button start should allow idle play")

    var foregroundOnlyQueue = SpeechPlaybackQueue(
        utterances: [SpeechUtterance(id: "u3", title: "Foreground", text: "foreground")],
        backgroundPolicy: SpeechBackgroundAudioPolicy(allowsBackgroundPlayback: false)
    )
    foregroundOnlyQueue.start()
    try expect(
        !foregroundOnlyQueue.nowPlayingPlan().shouldActivateBackgroundAudio,
        "Foreground-only speech should not request background audio"
    )
}

func testTtsAudioPlaybackPlanner() throws {
    let config = try TtsEngineConfig(data: fixtureData("tts-engine.seed"))
    let utterances = [
        SpeechUtterance(
            id: "u1",
            title: "Chapter 1",
            text: "hello synthetic",
            voice: "seed",
            speed: 1.2,
            pitch: 0.9,
            volume: 0.8
        ),
        SpeechUtterance(id: "u2", title: "Chapter 1", text: "")
    ]
    let planner = TtsAudioPlaybackPlanner()

    let cachedPlan = planner.plan(
        config: config,
        utterances: utterances,
        streamReadAloudAudio: false
    )
    try expect(cachedPlan.mode == .downloadCache, "TTS cached playback mode mismatch")
    try expect(cachedPlan.usesStandaloneAudioFiles, "TTS cached playback should use standalone files")
    try expect(!cachedPlan.usesStreamingMediaSource, "TTS cached playback should not use streaming media source")
    try expect(cachedPlan.preloadsNextChapterAudio, "TTS cached playback should preload next chapter")
    try expect(
        cachedPlan.deletesCurrentCacheFileOnPlaybackError,
        "TTS cached playback should delete current cache file on playback error"
    )
    try expect(cachedPlan.items.count == 2, "TTS cached playback item count mismatch")
    try expect(
        cachedPlan.items.first?.request.body == "{\"text\":\"hello synthetic\",\"voice\":\"seed\"}",
        "TTS cached playback request body mismatch"
    )
    try expect(
        cachedPlan.items.first?.cacheKey != cachedPlan.items.last?.cacheKey,
        "TTS playback cache key should include utterance text"
    )

    let streamPlan = planner.plan(
        config: config,
        utterances: utterances,
        streamReadAloudAudio: true
    )
    try expect(streamPlan.mode == .stream, "TTS stream playback mode mismatch")
    try expect(!streamPlan.usesStandaloneAudioFiles, "TTS stream playback should not require standalone files")
    try expect(streamPlan.usesStreamingMediaSource, "TTS stream playback should use streaming media source")
    try expect(streamPlan.preloadsNextChapterAudio, "TTS stream playback should keep Android preloading behavior")
    try expect(
        !streamPlan.deletesCurrentCacheFileOnPlaybackError,
        "TTS stream playback should not delete current cache file on playback error"
    )
    try expect(streamPlan.items.map(\.request) == cachedPlan.items.map(\.request), "TTS playback mode should not change rendered requests")
    let normalizedTextPlan = planner.plan(
        config: config,
        utterances: [
            SpeechUtterance(id: "punctuation", title: "Chapter 1", text: "？！…", voice: "seed"),
            SpeechUtterance(id: "mixed", title: "Chapter 1", text: "你好？！", voice: "seed")
        ],
        streamReadAloudAudio: true,
        preloadOnlyUtterances: [
            SpeechUtterance(id: "preload-punctuation", title: "Next", text: "——", voice: "seed")
        ]
    )
    try expect(normalizedTextPlan.items[0].spokenText.isEmpty, "TTS punctuation-only text should become silent speakText")
    try expect(normalizedTextPlan.items[0].usesSilentAudio, "TTS punctuation-only item should use silent audio")
    try expect(
        normalizedTextPlan.items[0].request.body == "{\"text\":\"\",\"voice\":\"seed\"}",
        "TTS punctuation-only request body should match Android speakText cleanup"
    )
    try expect(
        normalizedTextPlan.items[0].cacheFileExtension == TtsAudioPlaybackSilentAudio.fileExtension,
        "TTS silent item should use WAV cache extension"
    )
    try expect(
        normalizedTextPlan.items[1].spokenText == "你好？！"
            && normalizedTextPlan.items[1].request.body == "{\"text\":\"你好？！\",\"voice\":\"seed\"}",
        "TTS mixed text should keep punctuation inside readable content"
    )
    try expect(
        normalizedTextPlan.preloadOnlyItems.first?.spokenText == ""
            && normalizedTextPlan.preloadOnlyItems.first?.usesSilentAudio == true,
        "TTS preload-only punctuation should use Android silent speakText cleanup"
    )

    let temporaryTtsAudioDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("read-smoke-http-tts-\(UUID().uuidString)", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: temporaryTtsAudioDirectory)
    }
    let mediaStore = TtsAudioPlaybackMediaStore(directoryURL: temporaryTtsAudioDirectory)
    let mediaSource = try mediaStore.store(Data([1, 2, 3]), for: cachedPlan.items[0])
    try expect(mediaSource.kind == .cachedFile, "TTS audio media store should return cached-file source")
    try expect(
        FileManager.default.fileExists(atPath: mediaSource.url.path),
        "TTS audio media store should create cached audio file"
    )
    try expect(
        mediaStore.cachedMediaSource(for: cachedPlan.items[0]) == mediaSource,
        "TTS audio media store should reuse cached audio file"
    )
    mediaStore.removeCachedMedia(for: cachedPlan.items[0])
    try expect(
        mediaStore.cachedMediaSource(for: cachedPlan.items[0]) == nil,
        "TTS audio media store should remove cached audio file"
    )
    let silentFetcher = SmokeTtsAudioFetcher()
    let silentResolver = TtsAudioPlaybackMediaResolver(fetcher: silentFetcher, store: mediaStore)
    let silentSource = try waitForSmokeAsync {
        try await silentResolver.resolve(item: normalizedTextPlan.items[0], mode: .stream)
    }
    try expect(silentSource.kind == .cachedFile, "TTS silent audio should resolve to cached local media")
    try expect(silentSource.url.pathExtension == "wav", "TTS silent audio should use WAV extension")
    let silentData = try Data(contentsOf: silentSource.url)
    try expect(
        silentData.prefix(4) == Data("RIFF".utf8) && silentData.dropFirst(8).prefix(4) == Data("WAVE".utf8),
        "TTS silent audio should write WAV data"
    )
    let silentRequestedURLs = try waitForSmokeAsync {
        await silentFetcher.requestedURLs()
    }
    try expect(silentRequestedURLs.isEmpty, "TTS silent audio should not fetch remote media")
    let silentPrefetchFetcher = SmokeTtsAudioFetcher()
    let silentPrefetchResolver = TtsAudioPlaybackMediaResolver(fetcher: silentPrefetchFetcher, store: mediaStore)
    let silentPrefetchResult = try waitForSmokeAsync {
        await silentPrefetchResolver.prefetch(items: normalizedTextPlan.preloadOnlyItems, mode: .stream, limit: 1)
    }
    try expect(
        silentPrefetchResult == TtsAudioPlaybackPrefetchResult(requestedCount: 1, storedCount: 1),
        "TTS silent prefetch should store local silent audio without failure: \(silentPrefetchResult)"
    )
    let silentPrefetchRequestedURLs = try waitForSmokeAsync {
        await silentPrefetchFetcher.requestedURLs()
    }
    try expect(silentPrefetchRequestedURLs.isEmpty, "TTS silent prefetch should not fetch remote media")

    let mediaResolver = TtsAudioPlaybackMediaResolver(store: mediaStore)
    try expect(
        mediaResolver.streamableRemoteURL(for: TtsRequest(
            method: "GET",
            url: "https://tts.example.invalid/audio.mp3",
            headers: [:],
            body: nil
        ))?.absoluteString == "https://tts.example.invalid/audio.mp3",
        "TTS stream resolver should allow direct GET audio URLs"
    )
    try expect(
        mediaResolver.streamableRemoteURL(for: TtsRequest(
            method: "GET",
            url: "https://tts.example.invalid/audio.mp3",
            headers: ["Authorization": "Bearer token"],
            body: nil
        )) == nil,
        "TTS stream resolver should not direct-stream custom-header requests"
    )
    try expect(
        mediaResolver.streamableRemoteURL(for: TtsRequest(
            method: "POST",
            url: "https://tts.example.invalid/audio",
            headers: [:],
            body: "{}"
        )) == nil,
        "TTS stream resolver should not direct-stream POST requests"
    )

    let prefetchItems = (0..<12).map { index in
        TtsAudioPlaybackItem(
            utteranceID: "prefetch-\(index)",
            title: "Prefetch",
            text: "line \(index)",
            request: TtsRequest(
                method: "GET",
                url: "https://tts.example.invalid/prefetch-\(index).mp3",
                headers: [:],
                body: nil
            ),
            cacheKey: "prefetch-\(index)"
        )
    }
    _ = try mediaStore.store(Data("already-cached".utf8), for: prefetchItems[0])
    let prefetchFetcher = SmokeTtsAudioFetcher(failedURLs: [prefetchItems[3].request.url])
    let prefetchResolver = TtsAudioPlaybackMediaResolver(fetcher: prefetchFetcher, store: mediaStore)
    let prefetchResult = try waitForSmokeAsync {
        await prefetchResolver.prefetch(items: prefetchItems, mode: .stream, limit: 10)
    }
    try expect(
        prefetchResult == TtsAudioPlaybackPrefetchResult(
            requestedCount: 10,
            storedCount: 8,
            skippedCachedCount: 1,
            failedCount: 1
        ),
        "TTS audio prefetch result mismatch: \(prefetchResult)"
    )
    let prefetchRequestedURLs = try waitForSmokeAsync {
        await prefetchFetcher.requestedURLs()
    }
    try expect(
        prefetchRequestedURLs == (1..<10).map { "https://tts.example.invalid/prefetch-\($0).mp3" },
        "TTS audio prefetch request order mismatch: \(prefetchRequestedURLs)"
    )
    try expect(
        mediaStore.cachedMediaSource(for: prefetchItems[1])?.kind == .cachedFile,
        "TTS audio prefetch should store fetched stream media"
    )
    try expect(
        mediaStore.cachedMediaSource(for: prefetchItems[3]) == nil,
        "TTS audio prefetch should not cache failed media"
    )
    try expect(
        mediaStore.cachedMediaSource(for: prefetchItems[10]) == nil,
        "TTS audio prefetch should respect Android ten-item preload window"
    )
    let resolvedPrefetchedStream = try waitForSmokeAsync {
        try await prefetchResolver.resolve(item: prefetchItems[1], mode: .stream)
    }
    try expect(
        resolvedPrefetchedStream.kind == .cachedFile,
        "TTS stream resolve should reuse prefetched cache before direct streaming"
    )

    let urlRequest = try TtsAudioPlaybackURLRequestBuilder().urlRequest(for: TtsRequest(
        method: "POST",
        url: "https://tts.example.invalid/audio",
        headers: ["X-Test": "reader"],
        body: "café",
        charset: "iso-8859-1"
    ))
    try expect(urlRequest.httpMethod == "POST", "TTS URLRequest method mismatch")
    try expect(urlRequest.value(forHTTPHeaderField: "X-Test") == "reader", "TTS URLRequest header mismatch")
    try expect(urlRequest.httpBody == Data([0x63, 0x61, 0x66, 0xE9]), "TTS URLRequest charset body mismatch")

    let roundTripped = try JSONDecoder().decode(
        TtsAudioPlaybackPlan.self,
        from: JSONEncoder().encode(streamPlan)
    )
    try expect(roundTripped == streamPlan, "TTS stream playback plan should round-trip")
}

func testTtsGoldenRunnerAndMockServer() throws {
    let config = try TtsEngineConfig(data: fixtureData("tts-engine.seed"))
    let rawFixture = try RoundTrip.decodeObject(fixtureData("tts-request.seed", subdirectory: "Fixtures/golden"))
    guard let input = rawFixture["input"], let expected = rawFixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid TTS golden fixture")
    }
    let fixture = GoldenFixture(kind: .tts, input: input, androidExpected: expected)
    let runner = TtsGoldenRunner()
    let report = runner.run(config: config, fixture: fixture)
    try expect(report.isEmpty, "TTS golden runner should not report diff")

    let aliasRawFixture = try RoundTrip.decodeObject(fixtureData("tts-android-fields.seed", subdirectory: "Fixtures/golden"))
    guard let aliasInput = aliasRawFixture["input"], let aliasExpected = aliasRawFixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid Android-style TTS golden fixture")
    }
    let aliasFixture = GoldenFixture(kind: .tts, input: aliasInput, androidExpected: aliasExpected)
    try expect(
        runner.run(config: config, fixture: aliasFixture).isEmpty,
        "Android-style TTS golden runner should not report diff"
    )

    var server = TtsMockServer(responseBody: Data("synthetic-audio".utf8))
    let request = runner.normalizedRequest(config: config, text: "hello synthetic", voice: "seed")
    let response = server.send(request)
    try expect(response == Data("synthetic-audio".utf8), "TTS mock response mismatch")
    try expect(server.capturedRequests.first == request, "TTS mock did not capture request")

    var expectedObject = expected.objectValue ?? [:]
    expectedObject["method"] = .string("GET")
    let diff = runner.diff(expected: expectedObject, actual: request)
    try expect(diff.entries.contains { $0.path == "$.method" }, "TTS golden runner missing method diff")
}

func testReplaceRulesRoundTripAndPurifyOrdering() throws {
    let rules = try JSONDecoder().decode([ReplaceRule].self, from: fixtureData("replace-rules.seed"))
    let encoded = try JSONEncoder().encode(rules)
    let decoded = try JSONDecoder().decode([ReplaceRule].self, from: encoded)
    let output = PurifyEngine().apply(decoded, to: "hello [AD] synthetic SHOULD_NOT_CHANGE")

    try expect(decoded == rules, "ReplaceRule list did not round-trip")
    try expect(output == "hello  synthetic SHOULD_NOT_CHANGE", "Purify output mismatch")
    try expect(decoded.first?.isEnabled == true, "Enabled replace rule mismatch")
    try expect(decoded.last?.isEnabled == false, "Disabled replace rule mismatch")
}

func testReplaceRuleScopes() throws {
    let rules = try JSONDecoder().decode([ReplaceRule].self, from: fixtureData("replace-rules-scope.seed"))
    let engine = PurifyEngine()

    let content = engine.apply(rules, to: "Hello [CONTENT] [TITLE] [ALL]", scope: "content")
    let title = engine.apply(rules, to: "Hello [CONTENT] [TITLE] [ALL]", scope: "title")

    try expect(content == "Hello  [TITLE] ", "Content scope purify mismatch")
    try expect(title == "Hello [CONTENT]  ", "Title scope purify mismatch")
    try expect(rules[2].scopes == ["all"], "Array scope preservation mismatch")

    let androidRule = ReplaceRule(raw: [
        "name": .string("Android scope rule"),
        "pattern": .string("[TITLE]"),
        "replacement": .string(""),
        "isEnabled": .bool(true),
        "isRegex": .bool(false),
        "scopeTitle": .bool(true),
        "scopeContent": .bool(false),
        "order": .number(1)
    ])
    try expect(androidRule.isEnabled, "Android isEnabled field mismatch")
    try expect(androidRule.applies(to: "title"), "Android scopeTitle should apply to title")
    try expect(!androidRule.applies(to: "content"), "Android scopeContent=false should not apply to content")

    let androidBookScopedRule = ReplaceRule(raw: [
        "name": .string("Android book scoped rule"),
        "pattern": .string("[CONTENT]"),
        "replacement": .string(""),
        "enabled": .bool(true),
        "scope": .string("Scoped Book;https://source.example.invalid"),
        "scopeContent": .bool(true),
        "scopeTitle": .bool(false),
        "order": .number(1)
    ])
    try expect(
        androidBookScopedRule.scopes == ["Scoped Book", "https://source.example.invalid"],
        "Android semicolon scope should split into separate values"
    )
    try expect(androidBookScopedRule.applies(to: "content"), "Android scopeContent should apply to content")
    try expect(!androidBookScopedRule.applies(to: "title"), "Android scopeTitle=false should block title")
    try expect(
        androidBookScopedRule.applies(to: "content", bookName: "Scoped Book", origin: nil),
        "Android book scoped rule should match current book name"
    )
    try expect(
        androidBookScopedRule.applies(to: "content", bookName: "Other", origin: "https://source.example.invalid"),
        "Android book scoped rule should match current source origin"
    )
    try expect(
        !androidBookScopedRule.applies(to: "content", bookName: "Other", origin: "https://other.example.invalid"),
        "Android book scoped rule should not match unrelated book/source"
    )

    let androidExcludedBookRule = ReplaceRule(raw: [
        "name": .string("Android excluded book rule"),
        "pattern": .string("[CONTENT]"),
        "replacement": .string(""),
        "enabled": .bool(true),
        "scopeContent": .bool(true),
        "excludeScope": .string("Scoped Book;https://blocked.example.invalid"),
        "order": .number(1)
    ])
    try expect(
        !androidExcludedBookRule.applies(to: "content", bookName: "Scoped Book", origin: nil),
        "Android excludeScope should block matching book name"
    )
    try expect(
        androidExcludedBookRule.applies(to: "content", bookName: "Other", origin: "https://source.example.invalid"),
        "Android excludeScope should allow unrelated book/source"
    )

    let excludedArrayRule = ReplaceRule(raw: [
        "name": .string("Array exclude scope rule"),
        "pattern": .string("[CONTENT]"),
        "replacement": .string(""),
        "enabled": .bool(true),
        "scope": .array([.string("all")]),
        "excludeScope": .array([.string("content")]),
        "order": .number(1)
    ])
    try expect(!excludedArrayRule.applies(to: "content"), "Array excludeScope should block content")
    try expect(excludedArrayRule.applies(to: "title"), "Array excludeScope should allow title")

    let scopesAliasRule = ReplaceRule(raw: [
        "name": .string("Scopes alias rule"),
        "pattern": .string("[TITLE]"),
        "replacement": .string(""),
        "enabled": .bool(true),
        "scopes": .array([.string("title")]),
        "order": .number(1)
    ])
    try expect(scopesAliasRule.scopes == ["title"], "scopes alias preservation mismatch")
    try expect(scopesAliasRule.applies(to: " title "), "scopes alias should trim and match title")
    try expect(!scopesAliasRule.applies(to: "content"), "scopes alias should not match content")

    let mergedExcludeRule = ReplaceRule(raw: [
        "name": .string("Merged exclude scope rule"),
        "pattern": .string("[ANY]"),
        "replacement": .string(""),
        "enabled": .bool(true),
        "scope": .string("all"),
        "excludeScope": .array([.string("content")]),
        "excludeScopes": .array([.string("title")]),
        "order": .number(1)
    ])
    try expect(!mergedExcludeRule.applies(to: "content"), "excludeScope should block content")
    try expect(!mergedExcludeRule.applies(to: "title"), "excludeScopes should also block title")
    try expect(mergedExcludeRule.applies(to: "book"), "merged exclude scopes should allow unrelated scope")
}

func testReplaceRuleAndroidFieldAliases() throws {
    let rules = try JSONDecoder().decode([ReplaceRule].self, from: fixtureData("replace-rules-android-fields.seed"))
    let encoded = try JSONEncoder().encode(rules)
    let decoded = try JSONDecoder().decode([ReplaceRule].self, from: encoded)
    let output = PurifyEngine().apply(decoded, to: "A1")
    let stableTieRules = [
        ReplaceRule(raw: [
            "replaceSummary": .string("Tie order first"),
            "replaceRule": .string("A"),
            "replaceWith": .string("B"),
            "isEnabled": .bool(true),
            "sortOrder": .number(10)
        ]),
        ReplaceRule(raw: [
            "replaceSummary": .string("Tie order second"),
            "replaceRule": .string("B"),
            "replaceWith": .string("C"),
            "isEnabled": .bool(true),
            "sortOrder": .number(10)
        ])
    ]
    let stableTieOutput = PurifyEngine().apply(stableTieRules, to: "A")

    try expect(decoded == rules, "Android-style ReplaceRule aliases did not round-trip")
    try expect(decoded[0].name == "Android sort order first", "replaceSummary alias mismatch")
    try expect(decoded[0].pattern == "A", "replaceRule pattern alias mismatch")
    try expect(decoded[0].order == 20, "sortOrder alias mismatch")
    try expect(decoded[1].isRegex == true, "regex alias mismatch")
    try expect(decoded[1].replacement == "C$1", "replaceWith alias mismatch")
    try expect(decoded[2].isEnabled == false, "Android disabled alias mismatch")
    try expect(output == "C1", "Android-style replace aliases output mismatch")
    try expect(stableTieOutput == "C", "Equal sortOrder rules should preserve import order")
    try expect(
        decoded[0].raw["unknownCompatibilityField"] == .string("preserve-me"),
        "Android-style replace alias fixture lost unknown field"
    )
}

func testAndroidBackupFileSetZipRoundTrip() throws {
    let sourceData = """
    [
      {
        "bookSourceName": "Zip Synthetic Source",
        "bookSourceUrl": "https://zip.example.invalid/source",
        "enabled": true,
        "unknownCompatibilityField": {"mustPreserve": true}
      }
    ]
    """.data(using: .utf8)!
    let ttsData = """
    [
      {
        "id": 101,
        "name": "Zip Synthetic TTS",
        "url": "https://tts.example.invalid/read?text={{text}}",
        "header": "X-TTS: zip",
        "contentType": "audio/mpeg",
        "unknownCompatibilityField": "preserve-me"
      }
    ]
    """.data(using: .utf8)!
    let replaceData = """
    [
      {
        "id": 201,
        "name": "Zip title cleanup",
        "pattern": "[ZIP]",
        "replacement": "",
        "isEnabled": true,
        "isRegex": false,
        "scopeTitle": true,
        "scopeContent": false,
        "order": 1
      }
    ]
    """.data(using: .utf8)!
    let configXMLData = """
    <?xml version='1.0' encoding='utf-8' standalone='yes' ?>
    <map>
      <string name="launcherIcon">default</string>
      <int name="readStyleSelect" value="2" />
      <boolean name="hideStatusBar" value="true" />
    </map>
    """.data(using: .utf8)!
    let videoConfigXMLData = """
    <?xml version='1.0' encoding='utf-8' standalone='yes' ?>
    <map>
      <string name="decoder">system</string>
      <long name="lastPosition" value="128" />
    </map>
    """.data(using: .utf8)!
    let syntheticData = """
    [
      {
        "id": "appearance.zip",
        "kind": "theme",
        "themeName": "Zip Theme"
      }
    ]
    """.data(using: .utf8)!
    let themeConfigData = """
    [
      {
        "themeName": "Android Theme",
        "primaryColor": "#112233",
        "backgroundColor": "#FAFAFA",
        "unknownCompatibilityField": "preserve-theme"
      }
    ]
    """.data(using: .utf8)!
    let readerBackgroundData = try expectValue(
        Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAIAAAAFCAYAAABvsz2cAAAADklEQVR4nGP4DwUMRDAAgNYn2a2f1rMAAAAASUVORK5CYII="),
        "Synthetic reader background PNG data should decode from base64"
    )
    let readConfigData = """
    [
      {
        "name": "Android Read Config",
        "textFont": "Serif",
        "textSize": 21,
        "lineSpacingExtra": 8,
        "bgStr": "paper.9.png",
        "bgType": 2,
        "textColorNight": "#B0B0B0",
        "textAccentColorNight": "#F04455",
        "bgStrNight": "night-paper.9.png",
        "bgTypeNight": 2,
        "textColorEInk": "#000000",
        "bgStrEInk": "#FFFFFF",
        "bgTypeEInk": 0,
        "unknownCompatibilityField": "preserve-read-config"
      }
    ]
    """.data(using: .utf8)!
    let bookGroupData = """
    [
      {
        "groupId": 7,
        "groupName": "Android Group",
        "order": 3,
        "unknownCompatibilityField": "preserve-group"
      }
    ]
    """.data(using: .utf8)!
    let androidBookshelfData = """
    [
      {
        "bookUrl": "https://book.example.invalid/1",
        "name": "Android Book",
        "author": "Android Author",
        "origin": "https://source.example.invalid",
        "originName": "Android Source",
        "group": 7,
        "order": 5,
        "latestChapterTitle": "Chapter 9",
        "latestChapterTime": 1720000000000,
        "durChapterTime": 1720001000000,
        "unknownCompatibilityField": "preserve-book"
      }
    ]
    """.data(using: .utf8)!
    let bookmarkData = """
    [
      {
        "time": 1720003000000,
        "bookName": "Android Book",
        "bookAuthor": "Android Author",
        "chapterIndex": 3,
        "chapterPos": 42,
        "chapterName": "Chapter 3",
        "bookText": "synthetic context",
        "content": "synthetic note",
        "unknownCompatibilityField": "preserve-bookmark"
      }
    ]
    """.data(using: .utf8)!
    let readRecordData = """
    [
      {
        "name": "Android Book",
        "author": "Android Author",
        "durChapterIndex": 4,
        "durChapterPos": 128,
        "durChapterTime": 1720005000000,
        "durChapterTitle": "Chapter 4",
        "unknownCompatibilityField": "preserve-read-record"
      }
    ]
    """.data(using: .utf8)!
    let searchHistoryData = """
    [
      "zip keyword",
      {
        "keyword": "android keyword",
        "time": 1720007000000,
        "sourceName": "Android Source",
        "unknownCompatibilityField": "preserve-search-history"
      }
    ]
    """.data(using: .utf8)!
    let sourceSubData = """
    [
      {
        "id": 31,
        "name": "Android Source Subscription",
        "url": "https://subscription.example.invalid/book-sources.json",
        "type": 0,
        "customOrder": 4,
        "autoUpdate": true,
        "update": 1720008000000,
        "sourceUrl": "https://source.example.invalid",
        "unknownCompatibilityField": "preserve-source-sub"
      }
    ]
    """.data(using: .utf8)!
    let rssStarData = """
    [
      {
        "origin": "https://rss.example.invalid/source",
        "sort": "synthetic",
        "title": "Android RSS Star",
        "starTime": 1720008500000,
        "link": "https://rss.example.invalid/item/zip",
        "pubDate": "2026-07-03T00:00:00Z",
        "description": "synthetic star description",
        "content": "synthetic star content",
        "image": "https://rss.example.invalid/star.jpg",
        "group": "Android RSS Group",
        "variable": "{\\"token\\":\\"zip\\"}",
        "type": 1,
        "durPos": 9,
        "unknownCompatibilityField": "preserve-rss-star"
      }
    ]
    """.data(using: .utf8)!
    let serversData = """
    [
      {
        "id": 41,
        "name": "Android Server",
        "type": "WEBDAV",
        "config": "{\\"url\\":\\"https://webdav.example.invalid/root\\",\\"username\\":\\"synthetic-user\\",\\"password\\":\\"\\"}",
        "sortNumber": 7,
        "unknownCompatibilityField": "preserve-server"
      }
    ]
    """.data(using: .utf8)!
    let directLinkUploadRuleData = """
    {
      "uploadUrl": "https://upload.example.invalid/file",
      "downloadUrlRule": "$.download",
      "summary": "Android direct link upload",
      "compress": true,
      "unknownCompatibilityField": "preserve-direct-link"
    }
    """.data(using: .utf8)!
    let coverRuleData = """
    {
      "enable": true,
      "searchUrl": "https://cover.example.invalid/search?name={{name}}",
      "coverRule": "$.cover",
      "header": "User-Agent: Synthetic",
      "unknownCompatibilityField": "preserve-cover-rule"
    }
    """.data(using: .utf8)!
    let keyboardAssistsData = """
    [
      {
        "type": 1,
        "key": "Tab",
        "value": "synthetic assist",
        "serialNo": 3,
        "unknownCompatibilityField": "preserve-keyboard-assist"
      }
    ]
    """.data(using: .utf8)!
    let txtTocRuleData = """
    [
      {
        "id": 17,
        "name": "Android TXT TOC",
        "rule": "^(Chapter\\\\s+\\\\d+)$",
        "example": "Chapter 12",
        "serialNumber": 2,
        "enable": true,
        "unknownCompatibilityField": "preserve-txt-toc"
      }
    ]
    """.data(using: .utf8)!
    let dictRuleData = """
    [
      {
        "name": "Android Dictionary",
        "urlRule": "https://dict.example.invalid/search?word={{word}}",
        "showRule": "$.definition",
        "sortNumber": 5,
        "enabled": true,
        "unknownCompatibilityField": "preserve-dict-rule"
      }
    ]
    """.data(using: .utf8)!
    let rssSourcesData = """
    [
      {
        "sourceUrl": "https://rss.example.invalid/source",
        "sourceName": "Android RSS Source",
        "sourceGroup": "rss",
        "enabled": true,
        "unknownCompatibilityField": "preserve-me"
      }
    ]
    """.data(using: .utf8)!

    let fileSet = AndroidBackupFileSet(files: [
        AndroidBackupFileName.bookSource: sourceData,
        AndroidBackupFileName.httpTTS: ttsData,
        AndroidBackupFileName.replaceRule: replaceData,
        AndroidBackupFileName.rssSources: rssSourcesData,
        AndroidBackupFileName.bookGroup: bookGroupData,
        AndroidBackupFileName.bookshelf: androidBookshelfData,
        AndroidBackupFileName.bookmark: bookmarkData,
        AndroidBackupFileName.readRecord: readRecordData,
        AndroidBackupFileName.searchHistory: searchHistoryData,
        AndroidBackupFileName.sourceSub: sourceSubData,
        AndroidBackupFileName.rssStar: rssStarData,
        AndroidBackupFileName.servers: serversData,
        AndroidBackupFileName.directLinkUploadRule: directLinkUploadRuleData,
        AndroidBackupFileName.coverRule: coverRuleData,
        AndroidBackupFileName.keyboardAssists: keyboardAssistsData,
        AndroidBackupFileName.txtTocRule: txtTocRuleData,
        AndroidBackupFileName.dictRule: dictRuleData,
        AndroidBackupFileName.themeConfig: themeConfigData,
        AndroidBackupFileName.readConfig: readConfigData,
        AndroidBackupFileName.configXML: configXMLData,
        AndroidBackupFileName.videoConfigXML: videoConfigXMLData,
        AndroidBackupFileName.readerAppearance: syntheticData,
        "bg/paper.9.png": readerBackgroundData,
        "bg/night-paper.9.png": readerBackgroundData,
        "unknown-extra.bin": Data([0x01, 0x02, 0x03])
    ])
    let zipData = try fileSet.zipData()
    let unzipped = try AndroidBackupFileSet(zipData: zipData)
    let report = unzipped.migrationReport()
    let unzippedSources = try unzipped.bookSources()
    let unzippedTtsEngines = try unzipped.ttsEngines()
    let unzippedReplaceRules = try unzipped.replaceRules()

    let classifications = Dictionary(uniqueKeysWithValues: unzipped.fileClassifications.map { ($0.fileName, $0) })

    try expect(unzipped.fileNames.contains(AndroidBackupFileName.configXML), "Backup file set did not preserve Android config file name")
    try expect(unzipped.files[AndroidBackupFileName.configXML] == configXMLData, "Backup file set Android config file changed")
    try expect(unzipped.files[AndroidBackupFileName.videoConfigXML] == videoConfigXMLData, "Backup file set Android video config file changed")
    try expect(
        classifications[AndroidBackupFileName.bookSource]?.kind == .coreCompatibility,
        "Backup file set core classification mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.configXML]?.kind == .observedAndroid,
        "Backup file set observed Android classification mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.configXML]?.isParsedByCompatibilityCore == true,
        "Backup file set Android config XML parse flag mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.videoConfigXML]?.isParsedByCompatibilityCore == true,
        "Backup file set Android video config XML parse flag mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.readerAppearance]?.kind == .syntheticCompatibility,
        "Backup file set synthetic compatibility classification mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.rssSources]?.isParsedByCompatibilityCore == true,
        "Backup file set Android RSS parse flag mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.themeConfig]?.isParsedByCompatibilityCore == true,
        "Backup file set Android themeConfig parse flag mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.readConfig]?.isParsedByCompatibilityCore == true,
        "Backup file set Android readConfig parse flag mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.bookGroup]?.isParsedByCompatibilityCore == true,
        "Backup file set Android bookGroup parse flag mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.bookshelf]?.isParsedByCompatibilityCore == true,
        "Backup file set Android bookshelf parse flag mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.bookmark]?.isParsedByCompatibilityCore == true,
        "Backup file set Android bookmark parse flag mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.readRecord]?.isParsedByCompatibilityCore == true,
        "Backup file set Android readRecord parse flag mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.searchHistory]?.isParsedByCompatibilityCore == true,
        "Backup file set Android searchHistory parse flag mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.sourceSub]?.isParsedByCompatibilityCore == true,
        "Backup file set Android sourceSub parse flag mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.rssStar]?.isParsedByCompatibilityCore == true,
        "Backup file set Android rssStar parse flag mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.servers]?.isParsedByCompatibilityCore == true,
        "Backup file set Android servers parse flag mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.directLinkUploadRule]?.isParsedByCompatibilityCore == true,
        "Backup file set Android directLinkUploadRule parse flag mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.coverRule]?.isParsedByCompatibilityCore == true,
        "Backup file set Android coverRule parse flag mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.keyboardAssists]?.isParsedByCompatibilityCore == true,
        "Backup file set Android keyboardAssists parse flag mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.txtTocRule]?.isParsedByCompatibilityCore == true,
        "Backup file set Android txtTocRule parse flag mismatch"
    )
    try expect(
        classifications[AndroidBackupFileName.dictRule]?.isParsedByCompatibilityCore == true,
        "Backup file set Android dictRule parse flag mismatch"
    )
    try expect(
        classifications["unknown-extra.bin"]?.kind == .unknown,
        "Backup file set unknown classification mismatch"
    )
    try expect(
        unzipped.preservedObservedAndroidFileNames.isEmpty,
        "Backup file set preserved observed Android files mismatch"
    )
    let backupGoldenFixtureObject = try RoundTrip.decodeObject(
        fixtureData("backup-file-inventory.seed", subdirectory: "Fixtures/golden")
    )
    guard let backupGoldenInput = backupGoldenFixtureObject["input"],
          let backupGoldenExpected = backupGoldenFixtureObject["androidExpected"]
    else {
        throw SmokeTestError.failed("Invalid backup file inventory golden fixture")
    }
    try expect(
        BackupFileSetGoldenRunner().run(
            fixture: GoldenFixture(kind: .backup, input: backupGoldenInput, androidExpected: backupGoldenExpected)
        ).isEmpty,
        "Backup file inventory golden runner should not report diff"
    )
    try expect(unzippedSources.first?.name == "Zip Synthetic Source", "Zip bookSource parse mismatch")
    try expect(unzippedTtsEngines.first?.name == "Zip Synthetic TTS", "Zip httpTTS parse mismatch")
    try expect(unzippedReplaceRules.first?.applies(to: "title") == true, "Zip replaceRule parse mismatch")
    let shelfSnapshot = try unzipped.bookshelfSnapshot()
    try expect(shelfSnapshot?.groups.first?.id == "7", "Zip Android bookGroup id mismatch")
    try expect(shelfSnapshot?.groups.first?.name == "Android Group", "Zip Android bookGroup name mismatch")
    try expect(shelfSnapshot?.books.first?.title == "Android Book", "Zip Android bookshelf title mismatch")
    try expect(shelfSnapshot?.books.first?.groupID == "7", "Zip Android bookshelf group mismatch")
    try expect(shelfSnapshot?.books.first?.sourceName == "Android Source", "Zip Android bookshelf source name mismatch")
    let importedBookmarks = try unzipped.bookmarks()
    try expect(importedBookmarks.first?.bookTitle == "Android Book", "Zip Android bookmark title mismatch")
    try expect(importedBookmarks.first?.chapterIndex == 3, "Zip Android bookmark chapter index mismatch")
    try expect(importedBookmarks.first?.chapterPosition == 42, "Zip Android bookmark chapter position mismatch")
    try expect(
        importedBookmarks.first?.raw["unknownCompatibilityField"] == .string("preserve-bookmark"),
        "Zip Android bookmark raw field mismatch"
    )
    let importedProgress = try unzipped.readProgressRecords()
    try expect(importedProgress.first?.bookTitle == "Android Book", "Zip Android readRecord title mismatch")
    try expect(importedProgress.first?.chapterIndex == 4, "Zip Android readRecord chapter index mismatch")
    try expect(importedProgress.first?.chapterPosition == 128, "Zip Android readRecord chapter position mismatch")
    try expect(importedProgress.first?.readAt == "1720005000000", "Zip Android readRecord time mismatch")
    try expect(
        importedProgress.first?.raw["unknownCompatibilityField"] == .string("preserve-read-record"),
        "Zip Android readRecord raw field mismatch"
    )
    let importedSearchHistories = try unzipped.searchHistories()
    try expect(importedSearchHistories.count == 2, "Zip Android searchHistory count mismatch")
    try expect(importedSearchHistories.first?.keyword == "zip keyword", "Zip Android searchHistory string keyword mismatch")
    try expect(importedSearchHistories.last?.keyword == "android keyword", "Zip Android searchHistory object keyword mismatch")
    try expect(importedSearchHistories.last?.sourceName == "Android Source", "Zip Android searchHistory source name mismatch")
    try expect(
        importedSearchHistories.last?.raw.objectValue?["unknownCompatibilityField"] == .string("preserve-search-history"),
        "Zip Android searchHistory raw field mismatch"
    )
    let importedRuleSubscriptions = try unzipped.ruleSubscriptions()
    try expect(importedRuleSubscriptions.first?.name == "Android Source Subscription", "Zip Android sourceSub name mismatch")
    try expect(importedRuleSubscriptions.first?.url == "https://subscription.example.invalid/book-sources.json", "Zip Android sourceSub URL mismatch")
    try expect(importedRuleSubscriptions.first?.ruleType == 0, "Zip Android sourceSub type mismatch")
    try expect(importedRuleSubscriptions.first?.customOrder == 4, "Zip Android sourceSub order mismatch")
    try expect(importedRuleSubscriptions.first?.autoUpdate == true, "Zip Android sourceSub auto update mismatch")
    try expect(
        importedRuleSubscriptions.first?.raw["unknownCompatibilityField"] == .string("preserve-source-sub"),
        "Zip Android sourceSub raw field mismatch"
    )
    let importedRssStars = try unzipped.rssStars()
    try expect(importedRssStars.first?.origin == "https://rss.example.invalid/source", "Zip Android rssStar origin mismatch")
    try expect(importedRssStars.first?.title == "Android RSS Star", "Zip Android rssStar title mismatch")
    try expect(importedRssStars.first?.link == "https://rss.example.invalid/item/zip", "Zip Android rssStar link mismatch")
    try expect(importedRssStars.first?.group == "Android RSS Group", "Zip Android rssStar group mismatch")
    try expect(importedRssStars.first?.type == 1, "Zip Android rssStar type mismatch")
    try expect(importedRssStars.first?.durPos == 9, "Zip Android rssStar progress mismatch")
    try expect(
        importedRssStars.first?.raw["unknownCompatibilityField"] == .string("preserve-rss-star"),
        "Zip Android rssStar raw field mismatch"
    )
    let importedServerConfigs = try unzipped.serverConfigs()
    try expect(importedServerConfigs.first?.name == "Android Server", "Zip Android servers name mismatch")
    try expect(importedServerConfigs.first?.type == "WEBDAV", "Zip Android servers type mismatch")
    try expect(importedServerConfigs.first?.sortNumber == 7, "Zip Android servers sort mismatch")
    try expect(importedServerConfigs.first?.webDAVURL == "https://webdav.example.invalid/root", "Zip Android servers config URL mismatch")
    try expect(
        importedServerConfigs.first?.raw["unknownCompatibilityField"] == .string("preserve-server"),
        "Zip Android servers raw field mismatch"
    )
    let importedDirectLinkUploadRules = try unzipped.directLinkUploadRules()
    try expect(importedDirectLinkUploadRules.first?.uploadURL == "https://upload.example.invalid/file", "Zip Android directLink upload URL mismatch")
    try expect(importedDirectLinkUploadRules.first?.downloadURLRule == "$.download", "Zip Android directLink download rule mismatch")
    try expect(importedDirectLinkUploadRules.first?.summary == "Android direct link upload", "Zip Android directLink summary mismatch")
    try expect(importedDirectLinkUploadRules.first?.compress == true, "Zip Android directLink compress mismatch")
    try expect(
        importedDirectLinkUploadRules.first?.raw["unknownCompatibilityField"] == .string("preserve-direct-link"),
        "Zip Android directLink raw field mismatch"
    )
    let importedCoverRules = try unzipped.coverRules()
    try expect(importedCoverRules.first?.isEnabled == true, "Zip Android coverRule enable mismatch")
    try expect(importedCoverRules.first?.searchURL == "https://cover.example.invalid/search?name={{name}}", "Zip Android coverRule search URL mismatch")
    try expect(importedCoverRules.first?.coverRule == "$.cover", "Zip Android coverRule rule mismatch")
    try expect(
        importedCoverRules.first?.raw["unknownCompatibilityField"] == .string("preserve-cover-rule"),
        "Zip Android coverRule raw field mismatch"
    )
    let importedPreferenceFiles = unzipped.androidPreferenceFiles()
    try expect(importedPreferenceFiles.count == 2, "Zip Android preference file count mismatch")
    try expect(
        importedPreferenceFiles.first { $0.fileName == AndroidBackupFileName.configXML }?.keys == [
            "hideStatusBar",
            "launcherIcon",
            "readStyleSelect"
        ],
        "Zip Android config XML keys mismatch"
    )
    try expect(
        importedPreferenceFiles.first { $0.fileName == AndroidBackupFileName.videoConfigXML }?.keys == [
            "decoder",
            "lastPosition"
        ],
        "Zip Android video config XML keys mismatch"
    )
    let importedKeyboardAssists = try unzipped.keyboardAssists()
    try expect(importedKeyboardAssists.first?.type == 1, "Zip Android keyboardAssists type mismatch")
    try expect(importedKeyboardAssists.first?.key == "Tab", "Zip Android keyboardAssists key mismatch")
    try expect(importedKeyboardAssists.first?.value == "synthetic assist", "Zip Android keyboardAssists value mismatch")
    try expect(importedKeyboardAssists.first?.serialNumber == 3, "Zip Android keyboardAssists serial mismatch")
    try expect(
        importedKeyboardAssists.first?.raw["unknownCompatibilityField"] == .string("preserve-keyboard-assist"),
        "Zip Android keyboardAssists raw field mismatch"
    )
    let importedTextTocRules = try unzipped.textTocRules()
    try expect(importedTextTocRules.first?.name == "Android TXT TOC", "Zip Android txtTocRule name mismatch")
    try expect(importedTextTocRules.first?.rule == "^(Chapter\\s+\\d+)$", "Zip Android txtTocRule pattern mismatch")
    try expect(importedTextTocRules.first?.serialNumber == 2, "Zip Android txtTocRule order mismatch")
    try expect(importedTextTocRules.first?.isEnabled == true, "Zip Android txtTocRule enable mismatch")
    try expect(
        importedTextTocRules.first?.raw["unknownCompatibilityField"] == .string("preserve-txt-toc"),
        "Zip Android txtTocRule raw field mismatch"
    )
    let importedDictionaryRules = try unzipped.dictionaryRules()
    try expect(importedDictionaryRules.first?.name == "Android Dictionary", "Zip Android dictRule name mismatch")
    try expect(importedDictionaryRules.first?.urlRule == "https://dict.example.invalid/search?word={{word}}", "Zip Android dictRule URL mismatch")
    try expect(importedDictionaryRules.first?.showRule == "$.definition", "Zip Android dictRule show rule mismatch")
    try expect(importedDictionaryRules.first?.sortNumber == 5, "Zip Android dictRule order mismatch")
    try expect(importedDictionaryRules.first?.isEnabled == true, "Zip Android dictRule enabled mismatch")
    try expect(
        importedDictionaryRules.first?.raw["unknownCompatibilityField"] == .string("preserve-dict-rule"),
        "Zip Android dictRule raw field mismatch"
    )
    let importedAppearances = try unzipped.readerAppearances()
    try expect(importedAppearances.count == 3, "Zip Android appearance config count mismatch")
    try expect(
        importedAppearances.contains { $0.kind == .theme && $0.name == "Android Theme" },
        "Zip Android themeConfig parse mismatch"
    )
    try expect(
        importedAppearances.contains { $0.kind == .layout && $0.name == "Android Read Config" },
        "Zip Android readConfig parse mismatch"
    )
    let importedReadConfig = try expectValue(
        importedAppearances.first { $0.kind == .layout && $0.name == "Android Read Config" },
        "Zip Android readConfig should import"
    )
    let expectedReaderBackgroundDataURL = "data:image/png;filename=bg/paper.9.png;base64,\(readerBackgroundData.base64EncodedString())"
    let expectedReaderNightBackgroundDataURL = "data:image/png;filename=bg/night-paper.9.png;base64,\(readerBackgroundData.base64EncodedString())"
    try expect(
        unzipped.files["bg/paper.9.png"] == readerBackgroundData,
        "Zip Android reader background file should be preserved"
    )
    try expect(
        importedReadConfig.raw[ReaderAppearanceEnvelope.iOSBackgroundImageDataURLKey]?.stringValue == expectedReaderBackgroundDataURL,
        "Zip Android reader background file should resolve to iOS data URL"
    )
    try expect(
        importedReadConfig.raw[ReaderAppearanceEnvelope.iOSBackgroundImageDataURLNightKey]?.stringValue == expectedReaderNightBackgroundDataURL,
        "Zip Android reader night background file should resolve to iOS data URL"
    )
    try expect(
        importedReadConfig.raw["bgStr"]?.stringValue == "paper.9.png",
        "Zip Android reader background should preserve bgStr"
    )
    try expect(
        importedReadConfig.displaySettings.backgroundImage == expectedReaderBackgroundDataURL,
        "Zip Android reader background display image mismatch"
    )
    try expect(
        importedReadConfig.displaySettings.backgroundType == .image,
        "Zip Android reader background display type mismatch"
    )
    try expect(
        importedReadConfig.displaySettings.nightTheme?.textColorHex == "#B0B0B0",
        "Zip Android reader night text color mismatch"
    )
    try expect(
        importedReadConfig.displaySettings.nightTheme?.backgroundImage == expectedReaderNightBackgroundDataURL,
        "Zip Android reader night background display image mismatch"
    )
    try expect(
        importedReadConfig.displaySettings.nightTheme?.backgroundType == .image,
        "Zip Android reader night background display type mismatch"
    )
    try expect(
        importedReadConfig.displaySettings.eInkTheme?.backgroundColorHex == "#FFFFFF",
        "Zip Android reader EInk background color mismatch"
    )
    let importedSubscriptions = try unzipped.subscriptionSources()
    try expect(importedSubscriptions.first?.name == "Android RSS Source", "Zip Android rssSources name alias mismatch")
    try expect(importedSubscriptions.first?.url == "https://rss.example.invalid/source", "Zip Android rssSources parse mismatch")
    try expect(importedSubscriptions.first?.raw["unknownCompatibilityField"] == .string("preserve-me"), "Zip Android rssSources raw field mismatch")
    try expect(report.importedBookSourceCount == 1, "Zip migration report book source count mismatch")
    try expect(report.importedTtsEngineCount == 1, "Zip migration report TTS count mismatch")
    try expect(report.importedReplaceRuleCount == 1, "Zip migration report replace rule count mismatch")
    try expect(report.importedBookshelfGroupCount == 1, "Zip migration report Android group count mismatch")
    try expect(report.importedShelfBookCount == 1, "Zip migration report Android shelf book count mismatch")
    try expect(report.importedBookmarkCount == 1, "Zip migration report Android bookmark count mismatch")
    try expect(report.importedReadProgressCount == 1, "Zip migration report Android readRecord count mismatch")
    try expect(report.importedSearchHistoryCount == 2, "Zip migration report Android searchHistory count mismatch")
    try expect(report.importedRuleSubscriptionCount == 1, "Zip migration report Android sourceSub count mismatch")
    try expect(report.importedRssStarCount == 1, "Zip migration report Android rssStar count mismatch")
    try expect(report.importedServerConfigCount == 1, "Zip migration report Android servers count mismatch")
    try expect(report.importedDirectLinkUploadRuleCount == 1, "Zip migration report Android directLinkUploadRule count mismatch")
    try expect(report.importedCoverRuleCount == 1, "Zip migration report Android coverRule count mismatch")
    try expect(report.importedAndroidPreferenceFileCount == 2, "Zip migration report Android preference file count mismatch")
    try expect(report.importedAndroidPreferenceEntryCount == 5, "Zip migration report Android preference entry count mismatch")
    try expect(report.importedKeyboardAssistCount == 1, "Zip migration report Android keyboardAssists count mismatch")
    try expect(report.importedTextTocRuleCount == 1, "Zip migration report Android txtTocRule count mismatch")
    try expect(report.importedDictionaryRuleCount == 1, "Zip migration report Android dictRule count mismatch")
    try expect(report.importedReaderAppearanceCount == 3, "Zip migration report appearance count mismatch")
    try expect(report.importedSubscriptionSourceCount == 1, "Zip migration report Android RSS source count mismatch")
    try expect(report.preservedFileNames.contains(AndroidBackupFileName.configXML), "Zip migration report file preservation mismatch")
    try expect(report.preservedFileNames.contains(AndroidBackupFileName.videoConfigXML), "Zip migration report video file preservation mismatch")
}

func testAndroidBackupRoundTripAndMigrationReport() throws {
    let backup = try AndroidBackupEnvelope(data: fixtureData("android-backup.seed"))
    let decoded = try AndroidBackupEnvelope(data: backup.exportedData())
    let report = decoded.migrationReport()

    try expect(decoded.raw == backup.raw, "AndroidBackupEnvelope raw fields changed")
    try expect(decoded.raw["unknownBackupField"] == backup.raw["unknownBackupField"], "Android backup unknown field was not preserved")
    try expect(report.importedBookSourceCount == 2, "Migration report book source count mismatch")
    try expect(report.importedTtsEngineCount == 1, "Migration report TTS count mismatch")
    try expect(report.importedReplaceRuleCount == 2, "Migration report replace rule count mismatch")
    try expect(report.importedSearchHistoryCount == 1, "Migration report search history count mismatch")
    try expect(report.importedRuleSubscriptionCount == 1, "Migration report source subscription count mismatch")
    try expect(report.importedRssStarCount == 1, "Migration report RSS star count mismatch")
    try expect(report.importedServerConfigCount == 1, "Migration report server config count mismatch")
    try expect(report.importedDirectLinkUploadRuleCount == 1, "Migration report direct link upload rule count mismatch")
    try expect(report.importedCoverRuleCount == 1, "Migration report cover rule count mismatch")
    try expect(report.importedKeyboardAssistCount == 1, "Migration report keyboard assist count mismatch")
    try expect(report.preservedFileNames.isEmpty, "JSON backup report should not include file names")
    try expect(report.preservedTopLevelKeys.contains("unknownBackupField"), "Migration report did not include preserved unknown key")
    try expect(report.diffReport.isEmpty, "Migration report should start without diffs")

    let backupGoldenFixtureObject = try RoundTrip.decodeObject(
        fixtureData("backup-migration.seed", subdirectory: "Fixtures/golden")
    )
    guard let backupGoldenInput = backupGoldenFixtureObject["input"],
          let backupGoldenExpected = backupGoldenFixtureObject["androidExpected"]
    else {
        throw SmokeTestError.failed("Invalid backup migration golden fixture")
    }
    try expect(
        BackupEnvelopeGoldenRunner().run(
            fixture: GoldenFixture(kind: .backup, input: backupGoldenInput, androidExpected: backupGoldenExpected)
        ).isEmpty,
        "Backup migration golden runner should not report diff"
    )
}

func testSearchHistorySuggestions() throws {
    let fixture = try RoundTrip.decodeObject(
        fixtureData("search-history-suggestions.seed", subdirectory: "Fixtures/golden")
    )
    guard
        let input = fixture["input"]?.objectValue,
        let historyValues = input["histories"]?.arrayValue,
        let query = input["query"]?.stringValue,
        let limit = input["limit"]?.numberValue.map(Int.init),
        let expected = fixture["androidExpected"]?.objectValue,
        let expectedSuggestions = expected["suggestions"]?.arrayValue?.compactMap(\.objectValue)
    else {
        throw SmokeTestError.failed("Invalid search history suggestion golden fixture")
    }

    let histories = historyValues.map(SearchHistoryEnvelope.init(raw:))
    let provider = SearchHistorySuggestionProvider()
    let suggestions = provider.suggestions(from: histories, matching: query, limit: limit)

    try expect(histories[0].id != histories[1].id, "Search history synthetic ids should preserve duplicate keywords")
    try expect(suggestions.count == expectedSuggestions.count, "Search suggestion count mismatch")

    for (index, suggestion) in suggestions.enumerated() {
        let expected = expectedSuggestions[index]
        try expect(suggestion.keyword == expected["keyword"]?.stringValue, "Search suggestion keyword mismatch")
        try expect(suggestion.sourceName == expected["sourceName"]?.stringValue, "Search suggestion source mismatch")
        try expect(suggestion.searchedAt == expected["searchedAt"]?.stringValue, "Search suggestion time mismatch")
        try expect(
            suggestion.duplicateCount == expected["duplicateCount"]?.numberValue.map(Int.init),
            "Search suggestion duplicate count mismatch"
        )
    }

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    for history in histories {
        _ = try repository.saveSearchHistory(history)
    }
    let storedHistories = try repository.searchHistoryEntries()
    let storedSuggestions = provider.suggestions(from: storedHistories, matching: query, limit: limit)

    try expect(storedHistories.count == histories.count, "Search history repository should preserve duplicate keywords")
    try expect(storedSuggestions == suggestions, "Stored search history suggestions mismatch")

    let recordedID = try repository.recordSearchKeyword(" Android Keyword ", lastUseTime: 1000)
    let updatedID = try repository.recordSearchKeyword("Android Keyword", lastUseTime: 2000)
    try expect(recordedID == updatedID, "Android search keyword recording should update the same row")
    let recordedHistories = try repository.searchHistoryEntries(keyword: "Android Keyword")
    try expect(recordedHistories.count == 1, "Android search keyword recording should not duplicate the same word")
    try expect(recordedHistories.first?.keyword == "Android Keyword", "Android search keyword word mismatch")
    try expect(recordedHistories.first?.usage == 2, "Android search keyword usage should increment")
    try expect(recordedHistories.first?.searchedAt == "2000", "Android search keyword lastUseTime should update")
    let recordedRaw = recordedHistories.first?.raw.objectValue
    try expect(recordedRaw?["word"] == .string("Android Keyword"), "Android search keyword raw word mismatch")
    try expect(recordedRaw?["usage"] == .number(2), "Android search keyword raw usage mismatch")
    try expect(recordedRaw?["lastUseTime"] == .number(2000), "Android search keyword raw lastUseTime mismatch")

    _ = try repository.saveSearchHistory(SearchHistoryEnvelope(raw: .object([
        "word": .string("Reader Delete"),
        "lastUseTime": .number(3000)
    ])))
    _ = try repository.saveSearchHistory(SearchHistoryEnvelope(raw: .object([
        "word": .string("ｒｅａｄｅｒ delete"),
        "lastUseTime": .number(4000)
    ])))
    let deletedCount = try repository.deleteSearchHistory(keyword: " reader delete ")
    try expect(deletedCount == 2, "Android search history delete should remove matching suggestion group")
    let remainingDeleteKeywords = try repository.searchHistoryEntries().compactMap(\.keyword).filter { keyword in
        keyword.localizedCaseInsensitiveContains("delete")
    }
    try expect(remainingDeleteKeywords.isEmpty, "Android search history delete should remove all normalized matches")

    let countBeforeClear = try repository.searchHistoryEntries().count
    let clearedCount = try repository.clearSearchHistory()
    try expect(clearedCount == countBeforeClear, "Android search history clear should report removed row count")
    let remainingHistoryAfterClear = try repository.searchHistoryEntries()
    try expect(remainingHistoryAfterClear.isEmpty, "Android search history clear should remove all rows")

    let usageSuggestions = provider.suggestions(
        from: [
            SearchHistoryEnvelope(raw: .object([
                "word": .string("Reader Low"),
                "usage": .number(1),
                "lastUseTime": .number(9000)
            ])),
            SearchHistoryEnvelope(raw: .object([
                "word": .string("Reader High"),
                "usage": .number(8),
                "lastUseTime": .number(1000)
            ]))
        ],
        matching: "reader",
        limit: nil
    )
    try expect(
        usageSuggestions.map(\.keyword) == ["Reader High", "Reader Low"],
        "Search history suggestions should follow Android usage order when filtering"
    )
}

func migrationAssetsAdvancedGoldenSummary(input: JSONValue) throws -> JSONValue {
    guard
        let object = input.objectValue,
        let backupObject = object["backup"]?.objectValue,
        let coverInput = object["coverSearch"]?.objectValue,
        let uploadInput = object["directLinkUpload"]?.objectValue,
        let keyboardInput = object["keyboard"]?.objectValue,
        let bookmarkInput = object["bookmarkCreation"]?.objectValue,
        let progressInput = object["progressPlan"]?.objectValue,
        let cookieInput = object["sourceCookieStore"]?.objectValue,
        let fontInput = object["fontAsset"]?.objectValue
    else {
        throw SmokeTestError.failed("Invalid migration assets advanced golden fixture input")
    }

    let backup = AndroidBackupEnvelope(raw: backupObject)
    let roundTrippedBackup = try AndroidBackupEnvelope(data: backup.exportedData())
    let backupReport = roundTrippedBackup.migrationReport()
    let backupData = try roundTrippedBackup.exportedData()

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let router = CompatibilityImportRouter(repository: repository)
    let initialPreview = try router.previewData(backupData, fileName: "migration-assets.json")
    let importResult = try router.importData(backupData, fileName: "migration-assets.json", strategy: .overwrite)
    let repositoryCounts = try migrationAssetsRepositoryCounts(repository)
    let conflictPreview = try router.previewData(backupData, fileName: "migration-assets.json")
    let mergeResult = try router.importData(backupData, fileName: "migration-assets.json", strategy: .merge)

    let coverSummary = try migrationAssetsCoverSearchSummary(input: coverInput)
    let uploadSummary = try migrationAssetsDirectLinkUploadSummary(input: uploadInput)
    let keyboardSummary = try migrationAssetsKeyboardSummary(input: keyboardInput, repository: repository)
    let bookmarkSummary = try migrationAssetsBookmarkCreationSummary(input: bookmarkInput, repository: repository)
    let progressSummary = try migrationAssetsProgressSummary(input: progressInput, repository: repository)
    let cookieSummary = try migrationAssetsSourceCookieSummary(input: cookieInput, repository: repository)
    let fontSummary = try migrationAssetsFontSummary(input: fontInput, repository: repository)
    let exportedFileSet = try repository.exportBackupFileSet(id: "migration-assets")

    return .object([
        "backup": .object([
            "rawPreserved": .bool(roundTrippedBackup.raw == backup.raw),
            "counts": migrationAssetCountsGoldenSummary(backupReport),
            "preservedTopLevelKeys": .array(backupReport.preservedTopLevelKeys.map { .string($0) })
        ]),
        "router": .object([
            "initialPreview": importPreviewGoldenSummary(initialPreview),
            "import": .object([
                "kind": .string(importResult.kind.rawValue),
                "counts": migrationAssetCountsGoldenSummary(importResult.report)
            ]),
            "conflictPreview": importPreviewGoldenSummary(conflictPreview),
            "mergeCore": .object([
                "bookSources": .number(Double(mergeResult.report.importedBookSourceCount)),
                "ttsEngines": .number(Double(mergeResult.report.importedTtsEngineCount)),
                "replaceRules": .number(Double(mergeResult.report.importedReplaceRuleCount)),
                "diffEntries": .number(Double(mergeResult.report.diffReport.entries.count))
            ])
        ]),
        "repository": repositoryCounts,
        "coverSearch": coverSummary,
        "directLinkUpload": uploadSummary,
        "keyboard": keyboardSummary,
        "bookmarkCreation": bookmarkSummary,
        "progressPlan": progressSummary,
        "sourceCookies": cookieSummary,
        "fontAsset": fontSummary,
        "exportedFiles": .array(migrationAssetsSelectedFileNames(exportedFileSet).map { .string($0) })
    ])
}

func migrationAssetCountsGoldenSummary(_ report: MigrationReport) -> JSONValue {
    .object([
        "bookSources": .number(Double(report.importedBookSourceCount)),
        "ttsEngines": .number(Double(report.importedTtsEngineCount)),
        "replaceRules": .number(Double(report.importedReplaceRuleCount)),
        "readerAppearances": .number(Double(report.importedReaderAppearanceCount)),
        "bookmarks": .number(Double(report.importedBookmarkCount)),
        "readProgressRecords": .number(Double(report.importedReadProgressCount)),
        "searchHistories": .number(Double(report.importedSearchHistoryCount)),
        "directLinkUploadRules": .number(Double(report.importedDirectLinkUploadRuleCount)),
        "coverRules": .number(Double(report.importedCoverRuleCount)),
        "androidPreferenceFiles": .number(Double(report.importedAndroidPreferenceFileCount)),
        "androidPreferenceEntries": .number(Double(report.importedAndroidPreferenceEntryCount)),
        "keyboardAssists": .number(Double(report.importedKeyboardAssistCount)),
        "diffEntries": .number(Double(report.diffReport.entries.count))
    ])
}

func importPreviewGoldenSummary(_ preview: CompatibilityImportPreview) -> JSONValue {
    .object([
        "kind": .string(preview.kind.rawValue),
        "incomingCount": .number(Double(preview.incomingCount)),
        "conflictCount": .number(Double(preview.conflictCount)),
        "assets": .array(preview.assets.map { asset in
            .object([
                "label": .string(asset.label),
                "incomingCount": .number(Double(asset.incomingCount)),
                "existingCount": .number(Double(asset.existingCount)),
                "createCount": .number(Double(asset.createCount)),
                "conflictCount": .number(Double(asset.conflictCount))
            ])
        })
    ])
}

func migrationAssetsRepositoryCounts(_ repository: CompatibilityRepository) throws -> JSONValue {
    .object([
        "bookSources": .number(Double(try repository.bookSources().count)),
        "ttsEngines": .number(Double(try repository.ttsEngines().count)),
        "replaceRules": .number(Double(try repository.replaceRules().count)),
        "readerAppearances": .number(Double(try repository.readerAppearances().count)),
        "bookmarks": .number(Double(try repository.readerBookmarks().count)),
        "readProgressRecords": .number(Double(try repository.readerProgressRecords().count)),
        "searchHistories": .number(Double(try repository.searchHistoryEntries().count)),
        "directLinkUploadRules": .number(Double(try repository.directLinkUploadRules().count)),
        "coverRules": .number(Double(try repository.coverRules().count)),
        "androidPreferenceFiles": .number(Double(try repository.androidPreferenceFiles().count)),
        "keyboardAssists": .number(Double(try repository.keyboardAssists().count))
    ])
}

func migrationAssetsCoverSearchSummary(input: [String: JSONValue]) throws -> JSONValue {
    guard
        let ruleRaw = input["rule"]?.objectValue,
        let bookName = input["bookName"]?.stringValue,
        let response = input["response"]
    else {
        throw SmokeTestError.failed("Invalid migration assets cover search input")
    }

    let rule = CoverRuleEnvelope(raw: ruleRaw)
    let author = input["author"]?.stringValue
    let page = input["page"]?.numberValue.map(Int.init) ?? 1
    let request = try CoverSearchRequestBuilder().request(rule: rule, bookName: bookName, author: author, page: page)
    let result = try CoverSearchResultRenderer().result(rule: rule, bookName: bookName, author: author, response: response)

    return .object([
        "request": sourceRequestGoldenSummary(request),
        "result": .object([
            "ruleID": .string(result.ruleID),
            "bookName": .string(result.bookName),
            "author": result.author.map(JSONValue.string) ?? .null,
            "coverURLs": .array(result.coverURLs.map { .string($0) })
        ])
    ])
}

func migrationAssetsDirectLinkUploadSummary(input: [String: JSONValue]) throws -> JSONValue {
    guard
        let ruleRaw = input["rule"]?.objectValue,
        let upload = input["upload"]?.objectValue,
        let fileName = upload["fileName"]?.stringValue,
        let response = input["mockResponse"]
    else {
        throw SmokeTestError.failed("Invalid migration assets direct link upload input")
    }

    let rule = DirectLinkUploadRuleEnvelope(raw: ruleRaw)
    let request = try DirectLinkUploadRequestBuilder().request(
        rule: rule,
        fileName: fileName,
        mimeType: upload["mimeType"]?.stringValue ?? "application/octet-stream",
        payloadByteCount: upload["payloadByteCount"]?.numberValue.map(Int.init) ?? 0,
        fileContent: upload["content"]?.stringValue ?? "",
        page: upload["page"]?.numberValue.map(Int.init) ?? 1
    )
    let result = try DirectLinkUploadResultRenderer().result(rule: rule, fileName: fileName, response: response)

    return .object([
        "request": sourceRequestGoldenSummary(request),
        "result": .object([
            "ruleID": .string(result.ruleID),
            "summary": result.summary.map(JSONValue.string) ?? .null,
            "fileName": .string(result.fileName),
            "compress": .bool(result.compress),
            "downloadURLs": .array(result.downloadURLs.map { .string($0) })
        ])
    ])
}

func migrationAssetsKeyboardSummary(
    input: [String: JSONValue],
    repository: CompatibilityRepository
) throws -> JSONValue {
    guard
        let query = input["query"]?.objectValue,
        let key = query["key"]?.stringValue
    else {
        throw SmokeTestError.failed("Invalid migration assets keyboard input")
    }

    let assists = try repository.keyboardAssists(type: query["type"]?.numberValue.map(Int.init))
    let resolver = KeyboardAssistResolver()
    let resolution = resolver.resolution(
        forKey: key,
        type: query["type"]?.numberValue.map(Int.init),
        assists: assists
    )

    return .object([
        "storedCount": .number(Double(assists.count)),
        "key": .string(key),
        "action": .string((resolution?.action ?? .none).rawValue),
        "serialNumber": resolution.map { .number(Double($0.serialNumber)) } ?? .null
    ])
}

func migrationAssetsBookmarkCreationSummary(
    input: [String: JSONValue],
    repository: CompatibilityRepository
) throws -> JSONValue {
    let snapshot = try migrationAssetsReaderSnapshot(input)
    let bookmark = ReaderBookmarkEnvelope(
        snapshot: snapshot,
        bookURL: input["bookURL"]?.stringValue,
        selectedText: input["selectedText"]?.stringValue,
        note: input["note"]?.stringValue,
        createdAt: input["createdAt"]?.stringValue
    )
    _ = try repository.saveReaderBookmark(bookmark)
    let stored = try repository.readerBookmarks(bookTitle: snapshot.bookTitle, author: snapshot.bookAuthor)

    return .object([
        "storedCount": .number(Double(stored.count)),
        "created": .object([
            "bookName": bookmark.bookTitle.map(JSONValue.string) ?? .null,
            "bookAuthor": bookmark.bookAuthor.map(JSONValue.string) ?? .null,
            "chapterIndex": .number(Double(bookmark.chapterIndex)),
            "chapterPosition": .number(Double(bookmark.chapterPosition)),
            "selectedText": bookmark.bookText.map(JSONValue.string) ?? .null,
            "content": bookmark.content.map(JSONValue.string) ?? .null,
            "time": bookmark.createdAt.map(JSONValue.string) ?? .null
        ])
    ])
}

func migrationAssetsProgressSummary(
    input: [String: JSONValue],
    repository: CompatibilityRepository
) throws -> JSONValue {
    guard
        let chapterValues = input["chapters"]?.arrayValue,
        let render = input["render"]?.objectValue
    else {
        throw SmokeTestError.failed("Invalid migration assets progress input")
    }

    let chapters = chapterValues.enumerated().map { index, value in
        let object = value.objectValue ?? [:]
        return SourceChapter(
            title: object["title"]?.stringValue ?? "",
            url: object["url"]?.stringValue,
            order: object["order"]?.numberValue.map(Int.init) ?? index
        )
    }
    let document = ReaderTextDocument(
        bookTitle: render["bookTitle"]?.stringValue,
        chapterTitle: render["chapterTitle"]?.stringValue,
        content: SourceChapterContent(text: render["content"]?.stringValue ?? "")
    )
    let rendered = ReaderTextRenderer().render(
        document: document,
        options: ReaderRenderOptions(
            charactersPerLine: render["charactersPerLine"]?.numberValue.map(Int.init) ?? 24,
            linesPerPage: render["linesPerPage"]?.numberValue.map(Int.init) ?? 18
        )
    )
    let resolver = ReaderProgressResumeResolver()
    let records = try repository.readerProgressRecords(
        bookTitle: input["bookTitle"]?.stringValue,
        author: input["author"]?.stringValue
    )
    let plan = try expectValue(
        resolver.plan(
            records: records,
            bookTitle: input["bookTitle"]?.stringValue,
            author: input["author"]?.stringValue,
            chapters: chapters,
            renderedChapter: rendered
        ),
        "Migration assets progress plan missing"
    )

    return .object([
        "storedCount": .number(Double(records.count)),
        "plan": readerResumePlanGoldenSummary(plan)
    ])
}

func migrationAssetsSourceCookieSummary(
    input: [String: JSONValue],
    repository: CompatibilityRepository
) throws -> JSONValue {
    guard
        let sourceID = input["sourceID"]?.stringValue,
        let values = input["values"]?.arrayValue?.compactMap(\.objectValue)
    else {
        throw SmokeTestError.failed("Invalid migration assets source cookie input")
    }

    var store = SourceCookieStore()
    for value in values {
        guard
            let name = value["name"]?.stringValue,
            let cookieValue = value["value"]?.stringValue
        else {
            throw SmokeTestError.failed("Invalid migration assets source cookie value")
        }
        store.setCookie(name: name, value: cookieValue, sourceID: sourceID)
    }

    try repository.saveCookieStore(store)
    let stored = try repository.cookieStore()
    let storedNames = stored.cookies(for: sourceID).keys.sorted()

    return .object([
        "sourceID": .string(sourceID),
        "sourceCount": .number(Double(stored.cookiesBySourceID.count)),
        "names": .array(storedNames.map { .string($0) }),
        "valueCount": .number(Double(storedNames.count))
    ])
}

func migrationAssetsReaderSnapshot(_ input: [String: JSONValue]) throws -> ReaderPositionSnapshot {
    guard
        let chapterIndex = input["chapterIndex"]?.numberValue,
        let pageIndex = input["pageIndex"]?.numberValue,
        let pageCount = input["pageCount"]?.numberValue,
        let chapterPosition = input["chapterPosition"]?.numberValue,
        let progress = input["progress"]?.numberValue
    else {
        throw SmokeTestError.failed("Invalid migration assets reader snapshot input")
    }

    return ReaderPositionSnapshot(
        bookTitle: input["bookTitle"]?.stringValue,
        bookAuthor: input["bookAuthor"]?.stringValue,
        chapterTitle: input["chapterTitle"]?.stringValue,
        chapterIndex: Int(chapterIndex),
        pageIndex: Int(pageIndex),
        pageCount: Int(pageCount),
        chapterPosition: Int(chapterPosition),
        progress: progress,
        readAt: input["readAt"]?.stringValue
    )
}

func readerResumePlanGoldenSummary(_ plan: ReaderResumePlan) -> JSONValue {
    .object([
        "bookTitle": plan.bookTitle.map(JSONValue.string) ?? .null,
        "bookAuthor": plan.bookAuthor.map(JSONValue.string) ?? .null,
        "chapterIndex": .number(Double(plan.chapterIndex)),
        "chapterTitle": plan.chapterTitle.map(JSONValue.string) ?? .null,
        "chapterURL": plan.chapterURL.map(JSONValue.string) ?? .null,
        "chapterPosition": .number(Double(plan.chapterPosition)),
        "pageIndex": .number(Double(plan.pageIndex)),
        "pageCount": .number(Double(plan.pageCount)),
        "progress": .number(plan.progress),
        "readAt": plan.readAt.map(JSONValue.string) ?? .null,
        "isChapterClamped": .bool(plan.isChapterClamped),
        "isPositionClamped": .bool(plan.isPositionClamped)
    ])
}

func migrationAssetsFontSummary(
    input: [String: JSONValue],
    repository: CompatibilityRepository
) throws -> JSONValue {
    guard
        let path = input["path"]?.stringValue,
        let bytes = input["bytes"]?.arrayValue?.compactMap({ value -> UInt8? in
            guard let number = value.numberValue else {
                return nil
            }
            return UInt8(number)
        }),
        bytes.count == input["bytes"]?.arrayValue?.count
    else {
        throw SmokeTestError.failed("Invalid migration assets font input")
    }

    let asset = try expectValue(
        ReaderFontAsset(
            path: path,
            data: Data(bytes),
            displayName: input["displayName"]?.stringValue,
            contentType: input["contentType"]?.stringValue,
            raw: input["raw"]?.objectValue ?? [:]
        ),
        "Migration assets font should import"
    )
    let id = try repository.saveReaderFontAsset(asset)
    let stored = try expectValue(repository.readerFontAsset(id: id), "Migration assets font missing after save")

    return .object([
        "storedFontCount": .number(Double(try repository.readerFontAssets().count)),
        "id": .string(stored.id),
        "displayName": .string(stored.displayName),
        "fileName": .string(stored.fileName),
        "format": .string(stored.format.rawValue),
        "byteCount": .number(Double(stored.byteCount)),
        "appearanceKind": .string(stored.appearanceEnvelope.kind.rawValue),
        "unknownCompatibilityField": stored.appearanceEnvelope.raw["unknownCompatibilityField"] ?? .null
    ])
}

func migrationAssetsSelectedFileNames(_ fileSet: AndroidBackupFileSet) -> [String] {
    [
        AndroidBackupFileName.bookSource,
        AndroidBackupFileName.httpTTS,
        AndroidBackupFileName.replaceRule,
        AndroidBackupFileName.bookmark,
        AndroidBackupFileName.readRecord,
        AndroidBackupFileName.searchHistory,
        AndroidBackupFileName.directLinkUploadRule,
        AndroidBackupFileName.coverRule,
        AndroidBackupFileName.configXML,
        AndroidBackupFileName.keyboardAssists,
        AndroidBackupFileName.readerAppearance
    ].filter { fileSet.files[$0] != nil }
}

func testMigrationAssetsAdvancedGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("migration-assets-advanced.seed", subdirectory: "Fixtures/golden"))
    guard let input = fixture["input"], let expected = fixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid migration assets advanced golden fixture")
    }

    let actual = try migrationAssetsAdvancedGoldenSummary(input: input)
    let report = CompatibilityGoldenSuite().diff(expected: expected, actual: actual, kind: .field)
    if !report.isEmpty {
        let details = report.entries.prefix(8)
            .map { "\($0.path): expected=\($0.expected) actual=\($0.actual)" }
            .joined(separator: "; ")
        throw SmokeTestError.failed("Migration assets advanced golden fixture diff: \(details)")
    }
}

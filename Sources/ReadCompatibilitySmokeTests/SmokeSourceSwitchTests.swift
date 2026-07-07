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

func testSourceSwitchGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("source-switch.seed", subdirectory: "Fixtures/golden"))
    guard let input = fixture["input"], let expected = fixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid source switch golden fixture")
    }

    let actual = try sourceSwitchGoldenSummary(input: input)
    let report = CompatibilityGoldenSuite().diff(expected: expected, actual: actual, kind: .field)
    if !report.isEmpty {
        let details = report.entries.prefix(8)
            .map { "\($0.path): expected=\($0.expected) actual=\($0.actual)" }
            .joined(separator: "; ")
        throw SmokeTestError.failed("Source switch golden fixture diff: \(details)")
    }
}

func testSourceSwitchMatcher() throws {
    let matcher = SourceSwitchMatcher()
    let chapters = [
        SourceChapter(title: "序章", url: "https://switch.example.invalid/chapter/0", order: 0),
        SourceChapter(title: "第1章 开始", url: "https://switch.example.invalid/chapter/1", order: 1),
        SourceChapter(title: "第2章 继续", url: "https://switch.example.invalid/chapter/2", order: 2)
    ]

    let numericMatch = matcher.matchChapter(title: "第001章 开始", in: chapters)
    let containsMatch = matcher.matchChapter(title: "开始", in: chapters)
    let fallbackMatch = matcher.matchChapter(title: "不存在的章节", in: chapters)
    let missingMatch = matcher.matchChapter(title: "不存在的章节", in: [])
    let chineseNumberChapters = [
        SourceChapter(title: "第12章 风起", url: "https://switch.example.invalid/chapter/12", order: 12),
        SourceChapter(title: "第20回 暗涌", url: "https://switch.example.invalid/chapter/20", order: 20),
        SourceChapter(title: "第102章 归途", url: "https://switch.example.invalid/chapter/102", order: 102),
        SourceChapter(title: "第200节 尾声", url: "https://switch.example.invalid/chapter/200", order: 200)
    ]
    let chineseTwelveMatch = matcher.matchChapter(title: "第十二章 风起", in: chineseNumberChapters)
    let chineseTwentyMatch = matcher.matchChapter(title: "第二十回 暗涌", in: chineseNumberChapters)
    let chineseHundredMatch = matcher.matchChapter(title: "第一百零二章 归途", in: chineseNumberChapters)
    let traditionalChineseMatch = matcher.matchChapter(title: "第兩百節 尾声", in: chineseNumberChapters)
    let financialChineseMatch = matcher.matchChapter(title: "第壹佰零贰章 归途", in: chineseNumberChapters)
    let digitStyleChineseMatch = matcher.matchChapter(title: "第一〇二章 归途", in: chineseNumberChapters)
    let fullWidthDigitMatch = matcher.matchChapter(title: "第０１２章 风起", in: chineseNumberChapters)
    let nonChapterOrdinalMatch = matcher.matchChapter(title: "第一次相遇", in: chapters)
    let volumeChapters = [
        SourceChapter(title: "第一卷 第12章 风起", url: "https://switch.example.invalid/chapter/v1-12", order: 1),
        SourceChapter(title: "第二卷 第12章 风起", url: "https://switch.example.invalid/chapter/v2-12", order: 2),
        SourceChapter(title: "第二卷 第13章 余波", url: "https://switch.example.invalid/chapter/v2-13", order: 3),
        SourceChapter(title: "第12章 无卷候选", url: "https://switch.example.invalid/chapter/12", order: 4)
    ]
    let sameVolumeMatch = matcher.matchChapter(title: "第二卷 第十二章 风起", in: volumeChapters)
    let noVolumeRequestMatch = matcher.matchChapter(title: "第十二章 风起", in: volumeChapters)
    let noVolumeFallbackMatch = matcher.matchChapter(title: "第三卷 第十二章 风起", in: volumeChapters)

    try expect(numericMatch.kind == .numeric, "Source switch numeric chapter match kind mismatch")
    try expect(numericMatch.matchedChapter?.title == "第1章 开始", "Source switch numeric chapter mismatch")
    try expect(chineseTwelveMatch.kind == .numeric, "Source switch Chinese twelve match kind mismatch")
    try expect(chineseTwelveMatch.matchedChapter?.title == "第12章 风起", "Source switch Chinese twelve chapter mismatch")
    try expect(chineseTwentyMatch.matchedChapter?.title == "第20回 暗涌", "Source switch Chinese twenty chapter mismatch")
    try expect(chineseHundredMatch.matchedChapter?.title == "第102章 归途", "Source switch Chinese hundred chapter mismatch")
    try expect(traditionalChineseMatch.matchedChapter?.title == "第200节 尾声", "Source switch traditional Chinese chapter mismatch")
    try expect(financialChineseMatch.matchedChapter?.title == "第102章 归途", "Source switch financial Chinese chapter mismatch")
    try expect(digitStyleChineseMatch.matchedChapter?.title == "第102章 归途", "Source switch digit-style Chinese chapter mismatch")
    try expect(fullWidthDigitMatch.matchedChapter?.title == "第12章 风起", "Source switch full-width digit chapter mismatch")
    try expect(nonChapterOrdinalMatch.kind == .fallbackFirst, "Source switch should not treat non-chapter ordinal as numeric")
    try expect(sameVolumeMatch.matchedChapter?.title == "第二卷 第12章 风起", "Source switch should prefer matching volume and chapter")
    try expect(noVolumeRequestMatch.matchedChapter?.title == "第一卷 第12章 风起", "Source switch no-volume request should preserve numeric order behavior")
    try expect(noVolumeFallbackMatch.matchedChapter?.title == "第12章 无卷候选", "Source switch should use no-volume chapter when requested volume is unavailable")
    try expect(containsMatch.kind == .contains, "Source switch contains chapter match kind mismatch")
    try expect(containsMatch.matchedChapter?.title == "第1章 开始", "Source switch contains chapter mismatch")
    try expect(fallbackMatch.kind == .fallbackFirst, "Source switch missing chapter should fall back to first")
    try expect(fallbackMatch.matchedChapter?.title == "序章", "Source switch fallback chapter mismatch")
    try expect(missingMatch.kind == .missing, "Source switch empty chapter list mismatch")

    let request = SourceSwitchRequest(
        currentSourceID: "source-a",
        bookTitle: "Synthetic Book",
        author: "Fixture Author",
        currentChapterTitle: "第001章 开始"
    )
    let currentSource = SourceSwitchCandidate(
        sourceID: "source-a",
        sourceName: "Current Source",
        sourceOrder: 0,
        bookName: "Synthetic Book",
        author: "Fixture Author",
        chapters: chapters
    )
    let lowerPriority = SourceSwitchCandidate(
        sourceID: "source-b",
        sourceName: "Lower Priority Source",
        sourceOrder: 5,
        bookName: "Synthetic Book",
        author: "Fixture Author",
        chapters: chapters
    )
    let hit = SourceSearchHit(
        sourceID: "source-c",
        sourceName: "Higher Priority Source",
        sourceGroup: "primary",
        sourceOrder: 1,
        result: SourceSearchResult(
            name: "Synthetic Book",
            author: "Fixture Author",
            variable: .object([
                "readerToken": .string("new-source-variable"),
                "targetToken": .string("target-variable")
            ])
        )
    )
    let higherPriority = SourceSwitchCandidate(
        hit: hit,
        bookURL: "https://switch.example.invalid/book",
        tocURL: "https://switch.example.invalid/toc",
        chapters: chapters
    )
    let fallbackOnly = SourceSwitchCandidate(
        sourceID: "source-d",
        sourceName: "Fallback Source",
        sourceOrder: 0,
        bookName: "Synthetic Book",
        author: "Fixture Author",
        chapters: [SourceChapter(title: "番外", url: nil, order: 0)]
    )
    let wrongBook = SourceSwitchCandidate(
        sourceID: "source-e",
        sourceName: "Wrong Book",
        sourceOrder: 0,
        bookName: "Different Book",
        author: "Fixture Author",
        chapters: chapters
    )

    let ranked = matcher.rank(
        request: request,
        candidates: [currentSource, lowerPriority, higherPriority, fallbackOnly, wrongBook]
    )

    try expect(ranked.map(\.candidate.sourceID) == ["source-d", "source-c", "source-b"], "Source switch Android-order ranking mismatch")
    try expect(ranked[1].candidate.bookURL == "https://switch.example.invalid/book", "Source switch candidate URL mismatch")
    try expect(ranked[1].candidate.sourceGroup == "primary", "Source switch candidate group mismatch")
    try expect(ranked[1].chapterMatch.kind == .numeric, "Source switch numeric chapter match ranking row mismatch")
    try expect(ranked.first?.chapterMatch.kind == .fallbackFirst, "Source switch should keep Android source order before automatic chapter score")
    try expect(matcher.bestCandidate(request: request, candidates: ranked.map(\.candidate))?.candidate.sourceID == "source-d", "Source switch best candidate should follow Android source order")

    let wordCountRanked = matcher.rank(
        request: request,
        candidates: [
            SourceSwitchCandidate(
                sourceID: "word-early-heavy",
                sourceName: "Early Heavy Word Count",
                sourceOrder: 0,
                bookName: "Synthetic Book",
                author: "Fixture Author",
                chapters: chapters,
                chapterWordCountText: "[10] 第10章\n字数：5000",
                chapterWordCount: 5_000
            ),
            SourceSwitchCandidate(
                sourceID: "word-late-light",
                sourceName: "Late Light Word Count",
                sourceOrder: 9,
                bookName: "Synthetic Book",
                author: "Fixture Author",
                chapters: chapters,
                chapterWordCountText: "[20] 第20章\n字数：1200",
                chapterWordCount: 1_200
            ),
            SourceSwitchCandidate(
                sourceID: "word-missing-index",
                sourceName: "Missing Word Count Index",
                sourceOrder: 1,
                bookName: "Synthetic Book",
                author: "Fixture Author",
                chapters: chapters,
                chapterWordCountText: "字数：9000",
                chapterWordCount: 9_000
            )
        ]
    )
    try expect(
        wordCountRanked.map(\.candidate.sourceID) == ["word-late-light", "word-early-heavy", "word-missing-index"],
        "Source switch word-count ranking should prefer Android chapter index before raw word count"
    )

    let preferredMatcher = SourceSwitchMatcher(
        rankingPreferences: SourceSwitchRankingPreferences(
            bookScores: [
                SourceSwitchRankingPreferences.bookScoreKey(
                    sourceID: "source-b",
                    bookName: "Synthetic Book",
                    author: "Fixture Author"
                ): 1
            ],
            sourceScores: [
                SourceSwitchRankingPreferences.scoreKeyPart("source-d"): 2
            ]
        )
    )
    let preferredRanked = preferredMatcher.rank(
        request: request,
        candidates: [lowerPriority, higherPriority, fallbackOnly]
    )
    try expect(
        preferredRanked.map(\.candidate.sourceID) == ["source-b", "source-d", "source-c"],
        "Source switch ranking should follow Android book/source score before automatic order"
    )

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let shelfBook = ShelfBook(
        id: "switch-book",
        title: "Synthetic Book",
        author: "Fixture Author",
        sourceID: "source-a",
        sourceName: "Current Source",
        bookURL: "https://switch-a.example.invalid/book",
        groupID: "switch-group",
        kind: "Old Kind",
        coverURL: "https://switch-a.example.invalid/cover.jpg",
        intro: "Old intro",
        wordCount: "80K",
        customCoverURL: "https://switch-a.example.invalid/custom-cover.jpg",
        customIntro: "Reader custom intro",
        customTag: "ReaderTag",
        canUpdate: false,
        readConfig: .object([
            "useReplaceRule": .bool(false),
            "ttsEngine": .string("reader-tts")
        ]),
        variable: .object([
            "readerToken": .string("keep-local-variable")
        ]),
        rawAndroidJSON: .object([
            "name": .string("Synthetic Book"),
            "bookUrl": .string("https://switch-a.example.invalid/book"),
            "origin": .string("source-a"),
            "originName": .string("Current Source"),
            "tocUrl": .string("https://switch-a.example.invalid/toc"),
            "type": .number(24),
            "customAndroidField": .string("keep-raw")
        ]),
        isPinned: true,
        customOrder: 12,
        latestChapterTitle: "Old Latest",
        updatedAt: "2026-07-03T00:00:00Z",
        lastReadAt: "2026-07-04T11:59:00Z"
    )
    try repository.saveShelfBook(shelfBook)
    _ = try repository.saveShelfBookChapters(
        chapters,
        bookID: shelfBook.id,
        sourceID: shelfBook.sourceID,
        cachedAt: "2026-07-04T12:30:00Z"
    )
    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string("https://switch-a.example.invalid/book"),
        "bookUrl": .string("https://switch-a.example.invalid/book"),
        "name": .string("Synthetic Book"),
        "author": .string("Fixture Author"),
        "durChapterIndex": .number(1),
        "durChapterPos": .number(42),
        "durChapterTitle": .string("第1章 开始"),
        "durChapterTime": .string("2026-07-04T12:00:00Z"),
        "totalChapterNum": .number(3)
    ]))

    guard let best = ranked.first(where: { $0.candidate.sourceID == "source-c" }) else {
        throw SmokeTestError.failed("Source switch history missing source-c result")
    }
    _ = try repository.saveShelfBookChapters(
        [
            SourceChapter(
                title: "目标书源旧目录",
                url: "https://switch.example.invalid/chapter/stale",
                order: 99
            )
        ],
        bookID: shelfBook.id,
        sourceID: best.candidate.sourceID,
        cachedAt: "2026-07-04T12:45:00Z"
    )
    let history = try repository.recordSourceSwitch(
        book: shelfBook,
        result: best,
        currentChapter: chapters[1],
        id: "switch-history-1",
        switchedAt: "2026-07-04T13:00:00Z"
    )
    let switchedBook = try repository.shelfBooks().first { $0.id == "switch-book" }
    try expect(switchedBook?.sourceID == "source-c", "Source switch should update shelf source")
    try expect(switchedBook?.bookURL == "https://switch.example.invalid/book", "Source switch should update shelf book URL")
    try expect(switchedBook?.customCoverURL == shelfBook.customCoverURL, "Source switch should preserve custom cover")
    try expect(switchedBook?.customIntro == shelfBook.customIntro, "Source switch should preserve custom intro")
    try expect(switchedBook?.customTag == shelfBook.customTag, "Source switch should preserve custom tag")
    try expect(switchedBook?.canUpdate == false, "Source switch should preserve update flag")
    try expect(switchedBook?.readConfig == shelfBook.readConfig, "Source switch should preserve read config")
    try expect(
        switchedBook?.variable == .object([
            "readerToken": .string("new-source-variable"),
            "targetToken": .string("target-variable")
        ]),
        "Source switch should migrate Android book variable from target source"
    )
    let switchedRaw = try expectValue(switchedBook?.rawAndroidJSON?.objectValue, "Source switch raw Android JSON missing")
    try expect(switchedRaw["customAndroidField"] == .string("keep-raw"), "Source switch should preserve unknown raw Android fields")
    try expect(switchedRaw["name"] == .string("Synthetic Book"), "Source switch should sync raw Android book name")
    try expect(switchedRaw["bookUrl"] == .string("https://switch.example.invalid/book"), "Source switch should sync raw Android book URL")
    try expect(switchedRaw["origin"] == .string("source-c"), "Source switch should sync raw Android origin")
    try expect(switchedRaw["originName"] == .string("Higher Priority Source"), "Source switch should sync raw Android origin name")
    try expect(switchedRaw["tocUrl"] == .string("https://switch.example.invalid/toc"), "Source switch should sync raw Android toc URL")
    try expect(switchedRaw["type"] == .number(8), "Source switch should clear Android updateError type bit")
    try expect(switchedBook?.isPinned == true, "Source switch should preserve pinned state")
    try expect(switchedBook?.customOrder == 12, "Source switch should preserve custom order")
    try expect(switchedBook?.groupID == shelfBook.groupID, "Source switch should preserve bookshelf group")
    try expect(switchedBook?.lastReadAt == shelfBook.lastReadAt, "Source switch should preserve last read time")
    try expect(history.from.sourceID == "source-a", "Source switch history from source mismatch")
    try expect(history.from.tocURL == "https://switch-a.example.invalid/toc", "Source switch history from toc URL mismatch")
    try expect(history.from.variable == shelfBook.variable, "Source switch history should preserve old variable for rollback")
    try expect(history.to.sourceID == "source-c", "Source switch history to source mismatch")
    try expect(history.to.tocURL == "https://switch.example.invalid/toc", "Source switch history to toc URL mismatch")
    try expect(
        history.to.variable == switchedBook?.variable,
        "Source switch history should preserve target variable for restore display"
    )
    try expect(history.from.chapterTitle == "第1章 开始", "Source switch history current chapter mismatch")
    try expect(history.to.chapterURL == "https://switch.example.invalid/chapter/1", "Source switch history target chapter URL mismatch")
    let switchedChapters = try repository.shelfBookChapters(bookID: "switch-book", sourceID: "source-c")
    try expect(switchedChapters.map(\.chapterTitle) == ["序章", "第1章 开始", "第2章 继续"], "Source switch should persist target TOC")
    try expect(
        !switchedChapters.contains { $0.chapterTitle == "目标书源旧目录" },
        "Source switch should replace stale target-source TOC"
    )
    let currentSourceChapters = try repository.shelfBookChapters(bookID: "switch-book", sourceID: "source-a")
    try expect(
        currentSourceChapters.map(\.chapterTitle) == ["序章", "第1章 开始", "第2章 继续"],
        "Source switch TOC should keep existing same-URL chapters scoped by source"
    )
    let switchedProgress = try expectValue(
        try repository.readerProgressRecords().first { $0.id == "https://switch.example.invalid/book" },
        "Source switch migrated progress missing"
    )
    try expect(switchedProgress.chapterIndex == 1, "Source switch migrated progress chapter mismatch")
    try expect(switchedProgress.chapterPosition == 42, "Source switch migrated progress position mismatch")
    try expect(
        switchedProgress.chapterTitle == "第1章 开始",
        "Source switch migrated progress title mismatch"
    )
    let staleCurrentProgressAfterSwitch = try repository.readerProgressRecords()
        .first { $0.id == "https://switch-a.example.invalid/book" }
    try expect(
        staleCurrentProgressAfterSwitch == nil,
        "Source switch should remove stale progress for the previous book URL"
    )

    let storedHistory = try repository.sourceSwitchHistory(bookID: "switch-book")
    try expect(storedHistory == [history], "Source switch persisted history mismatch")
    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string("https://switch.example.invalid/book"),
        "bookUrl": .string("https://switch.example.invalid/book"),
        "name": .string("Synthetic Book"),
        "author": .string("Fixture Author"),
        "durChapterIndex": .number(2),
        "durChapterPos": .number(99),
        "durChapterTitle": .string("第2章 继续"),
        "durChapterTime": .string("2026-07-04T13:30:00Z"),
        "totalChapterNum": .number(3)
    ]))
    let rollbackPlan = try repository.rollbackSourceSwitch(history)
    let rolledBackBook = try repository.shelfBooks().first { $0.id == "switch-book" }
    try expect(rollbackPlan.restored.sourceID == "source-a", "Source switch rollback plan source mismatch")
    try expect(rolledBackBook?.sourceID == "source-a", "Source switch rollback source mismatch")
    try expect(rolledBackBook?.sourceName == "Current Source", "Source switch rollback source name mismatch")
    try expect(rolledBackBook?.bookURL == "https://switch-a.example.invalid/book", "Source switch rollback book URL mismatch")
    try expect(rolledBackBook?.customCoverURL == shelfBook.customCoverURL, "Source switch rollback should preserve custom cover")
    try expect(rolledBackBook?.customIntro == shelfBook.customIntro, "Source switch rollback should preserve custom intro")
    try expect(rolledBackBook?.customTag == shelfBook.customTag, "Source switch rollback should preserve custom tag")
    try expect(rolledBackBook?.canUpdate == false, "Source switch rollback should preserve update flag")
    try expect(rolledBackBook?.readConfig == shelfBook.readConfig, "Source switch rollback should preserve read config")
    try expect(rolledBackBook?.variable == shelfBook.variable, "Source switch rollback should preserve variable JSON")
    let rolledBackRaw = try expectValue(rolledBackBook?.rawAndroidJSON?.objectValue, "Source switch rollback raw Android JSON missing")
    try expect(rolledBackRaw["customAndroidField"] == .string("keep-raw"), "Source switch rollback should preserve unknown raw Android fields")
    try expect(rolledBackRaw["name"] == .string("Synthetic Book"), "Source switch rollback should restore raw Android book name")
    try expect(rolledBackRaw["bookUrl"] == .string("https://switch-a.example.invalid/book"), "Source switch rollback should restore raw Android book URL")
    try expect(rolledBackRaw["origin"] == .string("source-a"), "Source switch rollback should restore raw Android origin")
    try expect(rolledBackRaw["originName"] == .string("Current Source"), "Source switch rollback should restore raw Android origin name")
    try expect(rolledBackRaw["tocUrl"] == .string("https://switch-a.example.invalid/toc"), "Source switch rollback should restore raw Android toc URL")
    try expect(rolledBackRaw["type"] == .number(8), "Source switch rollback should clear Android updateError type bit")
    try expect(rolledBackBook?.isPinned == true, "Source switch rollback should preserve pinned state")
    try expect(rolledBackBook?.customOrder == 12, "Source switch rollback should preserve custom order")
    try expect(rolledBackBook?.groupID == shelfBook.groupID, "Source switch rollback should preserve bookshelf group")
    try expect(rolledBackBook?.lastReadAt == shelfBook.lastReadAt, "Source switch rollback should preserve last read time")
    let rolledBackProgress = try expectValue(
        try repository.readerProgressRecords().first { $0.id == "https://switch-a.example.invalid/book" },
        "Source switch rollback migrated progress missing"
    )
    try expect(rolledBackProgress.chapterIndex == 2, "Source switch rollback progress chapter mismatch")
    try expect(rolledBackProgress.chapterPosition == 99, "Source switch rollback progress position mismatch")
    try expect(
        rolledBackProgress.chapterTitle == "第2章 继续",
        "Source switch rollback progress title mismatch"
    )
    let staleTargetProgressAfterRollback = try repository.readerProgressRecords()
        .first { $0.id == "https://switch.example.invalid/book" }
    try expect(
        staleTargetProgressAfterRollback == nil,
        "Source switch rollback should remove stale progress for the replaced book URL"
    )
    let historyAfterRollback = try repository.sourceSwitchHistory(bookID: "switch-book")
    try expect(
        historyAfterRollback.isEmpty,
        "Source switch rollback should consume restored history"
    )

    let stackStartBook = try expectValue(rolledBackBook, "Source switch rollback stack start book missing")
    let stackFirstHistory = try repository.recordSourceSwitch(
        book: stackStartBook,
        result: best,
        currentChapter: chapters[1],
        id: "switch-history-stack-1",
        switchedAt: "2026-07-04T13:10:00Z"
    )
    let stackMiddleBook = try expectValue(
        try repository.shelfBooks().first { $0.id == "switch-book" },
        "Source switch first stack book missing"
    )
    let stackSecondResult = try expectValue(
        ranked.first { $0.candidate.sourceID == "source-b" },
        "Source switch second stack candidate missing"
    )
    let stackSecondHistory = try repository.recordSourceSwitch(
        book: stackMiddleBook,
        result: stackSecondResult,
        currentChapter: chapters[1],
        id: "switch-history-stack-2",
        switchedAt: "2026-07-04T13:20:00Z"
    )
    let stackCurrentBook = try repository.shelfBooks().first { $0.id == "switch-book" }
    try expect(stackCurrentBook?.sourceID == "source-b", "Source switch stack current source mismatch")
    let latestStackHistory = try repository.latestSourceSwitchHistory(bookID: "switch-book")
    try expect(
        latestStackHistory?.id == stackSecondHistory.id,
        "Source switch latest history should point at the newest switch"
    )
    try MainActor.assumeIsolated {
        let stackViewModel = SourceSwitchConfirmationViewModel(
            repository: repository,
            book: try expectValue(stackCurrentBook, "Source switch confirmation stack book missing"),
            batch: SourceSwitchBatchResult(rankedResults: ranked),
            currentChapter: chapters[1]
        )
        try expect(
            stackViewModel.lastHistory?.id == stackSecondHistory.id,
            "Source switch confirmation should preload latest rollback history"
        )
        let firstStackRollback = try stackViewModel.rollbackLastSwitch()
        try expect(
            firstStackRollback.historyID == stackSecondHistory.id,
            "Source switch confirmation first rollback should consume latest history"
        )
        let firstStackTraceRows = SourceTraceFormatter().rows(from: stackViewModel.lastTrace)
        try expect(
            stackViewModel.lastTraceTitle == "≡ 还源：Synthetic Book",
            "Source switch confirmation rollback should publish restore trace title"
        )
        try expect(
            firstStackTraceRows.contains { $0.title == "⇒开始还源:Synthetic Book" },
            "Source switch confirmation rollback should trace restore start"
        )
        try expect(
            firstStackTraceRows.contains { $0.title == "└还源完成:Synthetic Book" && $0.state == 1000 },
            "Source switch confirmation rollback should trace restore success"
        )
        let stackAfterFirstRollback = try repository.shelfBooks().first { $0.id == "switch-book" }
        try expect(
            stackAfterFirstRollback?.sourceID == stackFirstHistory.to.sourceID,
            "Source switch first stack rollback should restore previous source"
        )
        try expect(
            stackViewModel.lastHistory?.id == stackFirstHistory.id,
            "Source switch confirmation should expose next rollback history"
        )
        let secondStackRollback = try stackViewModel.rollbackLastSwitch()
        try expect(
            secondStackRollback.historyID == stackFirstHistory.id,
            "Source switch confirmation second rollback should consume previous history"
        )
    }
    let stackAfterSecondRollback = try repository.shelfBooks().first { $0.id == "switch-book" }
    try expect(stackAfterSecondRollback?.sourceID == "source-a", "Source switch second stack rollback should restore original source")
    let historyAfterSecondStackRollback = try repository.sourceSwitchHistory(bookID: "switch-book")
    try expect(
        historyAfterSecondStackRollback.isEmpty,
        "Source switch stack rollback should consume all restored histories"
    )

    let sameTimeStartBook = try expectValue(
        try repository.shelfBooks().first { $0.id == "switch-book" },
        "Source switch same-timestamp start book missing"
    )
    _ = try repository.recordSourceSwitch(
        book: sameTimeStartBook,
        result: best,
        currentChapter: chapters[1],
        id: "switch-history-same-time-a",
        switchedAt: "2026-07-04T13:30:00Z"
    )
    let sameTimeMiddleBook = try expectValue(
        try repository.shelfBooks().first { $0.id == "switch-book" },
        "Source switch same-timestamp middle book missing"
    )
    let sameTimeSecondHistory = try repository.recordSourceSwitch(
        book: sameTimeMiddleBook,
        result: stackSecondResult,
        currentChapter: chapters[1],
        id: "switch-history-same-time-z",
        switchedAt: "2026-07-04T13:30:00Z"
    )
    let latestSameTimeHistory = try repository.latestSourceSwitchHistory(bookID: "switch-book")
    try expect(
        latestSameTimeHistory?.id == sameTimeSecondHistory.id,
        "Source switch latest history should follow insertion order when timestamps match"
    )
    _ = try repository.rollbackSourceSwitch(try expectValue(latestSameTimeHistory, "Source switch same-timestamp history missing"))
    let sameTimeAfterFirstRollback = try repository.shelfBooks().first { $0.id == "switch-book" }
    try expect(
        sameTimeAfterFirstRollback?.sourceID == best.candidate.sourceID,
        "Source switch same-timestamp rollback should restore the immediately previous source"
    )
    let sameTimeNextHistory = try repository.latestSourceSwitchHistory(bookID: "switch-book")
    try expect(
        sameTimeNextHistory?.id == "switch-history-same-time-a",
        "Source switch same-timestamp rollback should expose the remaining older history"
    )
    _ = try repository.rollbackSourceSwitch(try expectValue(sameTimeNextHistory, "Source switch same-timestamp next history missing"))
    let sameTimeAfterSecondRollback = try repository.shelfBooks().first { $0.id == "switch-book" }
    try expect(
        sameTimeAfterSecondRollback?.sourceID == "source-a",
        "Source switch same-timestamp second rollback should restore original source"
    )

    let noCacheBook = ShelfBook(
        id: "switch-no-cache",
        title: "No Cache Book",
        author: "No Cache Author",
        sourceID: "source-a",
        sourceName: "Current Source",
        bookURL: "https://switch-a.example.invalid/no-cache",
        latestChapterTitle: "No Cache Old Latest"
    )
    try repository.saveShelfBook(noCacheBook)
    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string("https://switch-a.example.invalid/no-cache"),
        "bookUrl": .string("https://switch-a.example.invalid/no-cache"),
        "name": .string("No Cache Book"),
        "author": .string("No Cache Author"),
        "durChapterIndex": .number(4),
        "durChapterPos": .number(11),
        "durChapterTitle": .string("No Cache Current Chapter"),
        "durChapterTime": .string("2026-07-04T14:00:00Z")
    ]))
    let noCacheTargetChapters = [
        SourceChapter(
            title: "No Cache Target Chapter",
            url: "https://switch-c.example.invalid/no-cache/chapter/4",
            order: 4,
            baseURL: "https://switch-c.example.invalid/no-cache/toc"
        )
    ]
    let noCacheResult = SourceSwitchResult(
        candidate: SourceSwitchCandidate(
            sourceID: "source-c",
            sourceName: "No Cache Target Source",
            sourceOrder: 0,
            bookName: "No Cache Book",
            author: "No Cache Author",
            bookURL: "https://switch-c.example.invalid/no-cache",
            chapters: noCacheTargetChapters
        ),
        bookTitleScore: 1,
        authorScore: 1,
        chapterMatch: SourceChapterMatch(
            requestedTitle: "No Cache Current Chapter",
            matchedChapter: noCacheTargetChapters[0],
            score: 1,
            kind: .numeric
        ),
        totalScore: 1
    )
    let noCacheHistory = try repository.recordSourceSwitch(
        book: noCacheBook,
        result: noCacheResult,
        currentChapter: SourceChapter(
            title: "No Cache Current Chapter",
            url: "https://switch-a.example.invalid/no-cache/chapter/4",
            order: 4,
            baseURL: "https://switch-a.example.invalid/no-cache/toc"
        ),
        id: "switch-history-no-cache",
        switchedAt: "2026-07-04T14:05:00Z"
    )
    try expect(
        noCacheHistory.from.chapterBaseURL == "https://switch-a.example.invalid/no-cache/toc",
        "Source switch history should preserve old chapter base URL"
    )
    try expect(
        noCacheHistory.to.chapterBaseURL == "https://switch-c.example.invalid/no-cache/toc",
        "Source switch history should preserve target chapter base URL"
    )
    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string("https://switch-c.example.invalid/no-cache"),
        "bookUrl": .string("https://switch-c.example.invalid/no-cache"),
        "name": .string("No Cache Book"),
        "author": .string("No Cache Author"),
        "durChapterIndex": .number(4),
        "durChapterPos": .number(22),
        "durChapterTitle": .string("No Cache Target Chapter"),
        "durChapterTime": .string("2026-07-04T14:10:00Z")
    ]))
    _ = try repository.rollbackSourceSwitch(noCacheHistory)
    let noCacheRestoredChapters = try repository.shelfBookChapters(bookID: "switch-no-cache", sourceID: "source-a")
    try expect(
        noCacheRestoredChapters.map(\.sourceChapter) == [
            SourceChapter(
                title: "No Cache Current Chapter",
                url: "https://switch-a.example.invalid/no-cache/chapter/4",
                order: 4,
                baseURL: "https://switch-a.example.invalid/no-cache/toc"
            )
        ],
        "Source switch rollback should restore a readable chapter and base URL from history when old TOC cache is missing"
    )
    let noCacheRolledBackProgress = try expectValue(
        try repository.readerProgressRecords().first { $0.id == "https://switch-a.example.invalid/no-cache" },
        "Source switch no-cache rollback migrated progress missing"
    )
    try expect(noCacheRolledBackProgress.chapterIndex == 0, "Source switch no-cache rollback progress should target fallback chapter")
    try expect(noCacheRolledBackProgress.chapterPosition == 22, "Source switch no-cache rollback progress position mismatch")
    let staleNoCacheTargetProgress = try repository.readerProgressRecords()
        .first { $0.id == "https://switch-c.example.invalid/no-cache" }
    try expect(
        staleNoCacheTargetProgress == nil,
        "Source switch no-cache rollback should remove stale target progress"
    )

    func automaticSwitchSource(
        id: String,
        name: String,
        order: Int,
        host: String,
        group: String? = nil,
        includesBookURL: Bool = true,
        searchTOCRule: String? = nil,
        contentRule: String = "$.content"
    ) -> BookSourceEnvelope {
        var ruleSearch: [String: JSONValue] = [
            "bookList": .string("$.items[*]"),
            "name": .string("$.title"),
            "author": .string("$.author")
        ]
        if includesBookURL {
            ruleSearch["bookUrl"] = .string("$.url")
        }
        if let searchTOCRule {
            ruleSearch["tocUrl"] = .string(searchTOCRule)
        }
        var raw: [String: JSONValue] = [
            "bookSourceName": .string(name),
            "bookSourceUrl": .string(id),
            "customOrder": .number(Double(order)),
            "enabled": .bool(true),
            "searchUrl": .string("https://\(host).example.invalid/search?q={keyword}"),
            "bookInfoUrl": .string("https://\(host).example.invalid/detail/{bookUrl}"),
            "tocUrl": .string("https://\(host).example.invalid/toc/{bookUrl}?page={pageNo}"),
            "contentUrl": .string("https://\(host).example.invalid/content/{chapterUrl}"),
            "ruleSearch": .object(ruleSearch),
            "ruleBookInfo": .object([
                "name": .string("$.title"),
                "author": .string("$.author"),
                "kind": .string("$.kind"),
                "coverUrl": .string("$.cover"),
                "intro": .string("$.intro"),
                "wordCount": .string("$.words"),
                "lastChapter": .string("$.latest"),
                "updateTime": .string("$.updated")
            ]),
            "ruleToc": .object([
                "chapterList": .string("$.chapters[*]"),
                "chapterName": .string("$.title"),
                "chapterUrl": .string("$.url")
            ]),
            "ruleContent": .object([
                "content": .string(contentRule)
            ])
        ]
        if let group {
            raw["bookSourceGroup"] = .string(group)
        }
        return BookSourceEnvelope(raw: raw)
    }

    let automaticCurrent = automaticSwitchSource(
        id: "source-a",
        name: "Current Source",
        order: 0,
        host: "auto-current",
        group: "primary"
    )
    let automaticTarget = automaticSwitchSource(
        id: "source-f",
        name: "Automatic Target Source",
        order: 1,
        host: "auto-target",
        group: "primary,featured"
    )
    let automaticMissingURL = automaticSwitchSource(
        id: "source-g",
        name: "Automatic Missing URL Source",
        order: 2,
        host: "auto-missing-url",
        group: "secondary",
        includesBookURL: false
    )
    let automaticTransport = MockSourceTransport(responses: [
        "https://auto-target.example.invalid/search?q=Synthetic Book": SourceResponse(bodyString: """
        {
          "items": [
            {"title": "Synthetic Book", "author": "Fixture Author", "url": "book-1"},
            {"title": "Synthetic Book Extra", "author": "Fixture Author", "url": "noise-title"},
            {"title": "Synthetic Book", "author": "Other Author", "url": "noise-author"}
          ]
        }
        """),
        "https://auto-target.example.invalid/detail/book-1": SourceResponse(bodyString: """
        {
          "title": "Synthetic Book",
          "author": "Fixture Author",
          "kind": "Target Kind",
          "cover": "https://auto-target.example.invalid/cover.jpg",
          "intro": "Target intro",
          "words": "120000",
          "latest": "Target Latest",
          "updated": "2026-07-04T14:00:00Z"
        }
        """),
        "https://auto-target.example.invalid/toc/book-1?page=1": SourceResponse(bodyString: """
        {
          "chapters": [
            {"title": "第1章 开始", "url": "chapter-1"},
            {"title": "第2章 继续", "url": "chapter-2"}
          ]
        }
        """),
        "https://auto-missing-url.example.invalid/search?q=Synthetic Book": SourceResponse(bodyString: """
        {
          "items": [
            {"title": "Synthetic Book", "author": "Fixture Author"}
          ]
        }
        """)
    ])
    var automaticCoordinator = SourceSwitchCoordinator(pipeline: SourcePipeline(transport: automaticTransport))
    let automaticBatch = automaticCoordinator.candidates(
        sources: [automaticCurrent, automaticTarget, automaticMissingURL],
        request: request,
        options: SourceSwitchCoordinatorOptions(
            searchOptions: SourceSearchOptions(page: 1, deduplicatesResults: false),
            maxSearchHits: 10,
            maxTOCPages: 1,
            checksAuthorInSearchResults: true
        )
    )
    try expect(automaticBatch.search.skippedSourceIDs.contains("source-a"), "Automatic source switch should skip current source")
    try expect(
        automaticBatch.search.hits.map { $0.result.bookURL ?? "" } == ["book-1", ""],
        "Automatic source switch should keep matching hits and filter title/author noise before loading details"
    )
    try expect(automaticBatch.rankedResults.map(\.candidate.sourceID) == ["source-f"], "Automatic source switch ranking mismatch")
    try expect(automaticBatch.rankedResults.first?.candidate.chapters.count == 2, "Automatic source switch TOC load mismatch")
    try expect(automaticBatch.rankedResults.first?.candidate.kind == "Target Kind", "Automatic source switch detail kind mismatch")
    try expect(automaticBatch.rankedResults.first?.candidate.wordCount == "12万字", "Automatic source switch detail word count mismatch")
    try expect(automaticBatch.rankedResults.first?.chapterMatch.kind == .numeric, "Automatic source switch chapter match mismatch")
    try expect(automaticBatch.candidateFailures.map(\.message) == ["missingBookURL"], "Automatic source switch candidate failure mismatch")
    try expect(
        automaticBatch.candidateFailures.map(\.displayMessage) == ["缺少书籍链接"],
        "Automatic source switch candidate failure display mismatch"
    )
    try expect(
        automaticCoordinator.pipeline.transport.capturedRequests.map(\.url) == [
            "https://auto-target.example.invalid/search?q=Synthetic Book",
            "https://auto-missing-url.example.invalid/search?q=Synthetic Book",
            "https://auto-target.example.invalid/detail/book-1",
            "https://auto-target.example.invalid/toc/book-1?page=1"
        ],
        "Automatic source switch request order mismatch"
    )
    var groupedAutomaticCoordinator = SourceSwitchCoordinator(pipeline: SourcePipeline(transport: automaticTransport))
    let groupedAutomaticBatch = groupedAutomaticCoordinator.candidates(
        sources: [automaticCurrent, automaticTarget, automaticMissingURL],
        request: request,
        options: SourceSwitchCoordinatorOptions(
            searchOptions: SourceSearchOptions(page: 1, groups: ["featured"], deduplicatesResults: false),
            maxSearchHits: 10,
            maxTOCPages: 1,
            checksAuthorInSearchResults: true
        )
    )
    try expect(
        groupedAutomaticBatch.rankedResults.map(\.candidate.sourceID) == ["source-f"],
        "Automatic source switch group filter should keep matching multi-group source"
    )
    try expect(
        groupedAutomaticBatch.search.skippedSourceIDs.contains("source-g"),
        "Automatic source switch group filter should skip sources outside selected group"
    )
    try expect(
        groupedAutomaticCoordinator.pipeline.transport.capturedRequests.map(\.url) == [
            "https://auto-target.example.invalid/search?q=Synthetic Book",
            "https://auto-target.example.invalid/detail/book-1",
            "https://auto-target.example.invalid/toc/book-1?page=1"
        ],
        "Automatic source switch group filter request order mismatch"
    )
    let automaticTraceRows = SourceTraceFormatter().rows(from: automaticCoordinator.pipeline.trace)
    try expect(
        automaticTraceRows.contains { $0.title == "⇒开始换源搜索:Synthetic Book" },
        "Automatic source switch trace should record switch start"
    )
    try expect(
        automaticTraceRows.contains { $0.sourceID == "source-a" && $0.title == "◇跳过当前书源" },
        "Automatic source switch trace should record current source skip"
    )
    try expect(
        automaticTraceRows.contains { $0.title == "◇换源搜索进度:1/2 Automatic Target Source" },
        "Automatic source switch trace should record first searched source progress"
    )
    try expect(
        automaticTraceRows.contains { $0.title == "◇换源搜索进度:2/2 Automatic Missing URL Source" },
        "Automatic source switch trace should record final searched source progress"
    )
    try expect(
        automaticTraceRows.contains { $0.title == "◇过滤不匹配搜索结果:2" },
        "Automatic source switch trace should record filtered search noise"
    )
    try expect(
        automaticTraceRows.contains {
            $0.sourceID == "source-g" && $0.title == "└换源候选失败:缺少书籍链接" && $0.isError
        },
        "Automatic source switch trace should record candidate failure"
    )
    try expect(
        automaticTraceRows.contains { $0.title == "◇换源候选排序:1" && $0.state == 1000 },
        "Automatic source switch trace should record ranked candidate count"
    )

    let searchTOCTarget = automaticSwitchSource(
        id: "source-search-toc",
        name: "Search TOC Target Source",
        order: 3,
        host: "auto-search-toc",
        searchTOCRule: "$.toc"
    )
    let searchTOCURL = "https://auto-search-toc.example.invalid/direct-toc?page=1"
    let searchTOCTransport = MockSourceTransport(responses: [
        "https://auto-search-toc.example.invalid/search?q=Synthetic Book": SourceResponse(bodyString: """
        {
          "items": [
            {"title": "Synthetic Book", "author": "Fixture Author", "url": "book-1", "toc": "\(searchTOCURL)"}
          ]
        }
        """),
        searchTOCURL: SourceResponse(bodyString: """
        {
          "chapters": [
            {"title": "第1章 开始", "url": "chapter-1"},
            {"title": "第2章 继续", "url": "chapter-2"}
          ]
        }
        """)
    ])
    var searchTOCCoordinator = SourceSwitchCoordinator(pipeline: SourcePipeline(transport: searchTOCTransport))
    let searchTOCBatch = searchTOCCoordinator.candidates(
        sources: [searchTOCTarget],
        request: request,
        options: SourceSwitchCoordinatorOptions(
            searchOptions: SourceSearchOptions(page: 1, deduplicatesResults: false),
            maxSearchHits: 10,
            maxTOCPages: 1,
            loadsBookInfoWhenAvailable: true,
            loadsTOCWhenAvailable: true,
            checksAuthorInSearchResults: true
        )
    )
    try expect(
        searchTOCBatch.rankedResults.map(\.candidate.sourceID) == ["source-search-toc"],
        "Source switch should keep candidate when search result provides tocUrl"
    )
    try expect(
        searchTOCBatch.rankedResults.first?.candidate.tocURL == searchTOCURL,
        "Source switch should preserve search result tocUrl on candidate"
    )
    try expect(
        searchTOCBatch.rankedResults.first?.candidate.chapters.map(\.title) == ["第1章 开始", "第2章 继续"],
        "Source switch should load TOC directly from search result tocUrl"
    )
    try expect(
        searchTOCCoordinator.pipeline.transport.capturedRequests.map(\.url) == [
            "https://auto-search-toc.example.invalid/search?q=Synthetic Book",
            searchTOCURL
        ],
        "Source switch should skip detail and source toc template when search result has tocUrl"
    )
    let searchTOCTraceRows = SourceTraceFormatter().rows(from: searchTOCCoordinator.pipeline.trace)
    try expect(
        searchTOCTraceRows.contains { $0.sourceID == "source-search-toc" && $0.title == "≡已获取目录链接,跳过详情页" },
        "Source switch should trace detail skip when search result has tocUrl"
    )

    var tocOnlyTarget = automaticSwitchSource(
        id: "source-toc-only",
        name: "TOC Only Target Source",
        order: 4,
        host: "auto-toc-only"
    )
    tocOnlyTarget.raw["ruleBookInfo"] = .object([
        "name": .string("$.title"),
        "author": .string("$.author"),
        "tocUrl": .string("$.toc")
    ])
    let tocOnlyURL = "https://auto-toc-only.example.invalid/from-detail-toc?page=1"
    let tocOnlyTransport = MockSourceTransport(responses: [
        "https://auto-toc-only.example.invalid/search?q=Synthetic Book": SourceResponse(bodyString: """
        {
          "items": [
            {"title": "Synthetic Book", "author": "Fixture Author", "url": "book-2"}
          ]
        }
        """),
        "https://auto-toc-only.example.invalid/detail/book-2": SourceResponse(bodyString: """
        {
          "title": "Synthetic Book",
          "author": "Fixture Author",
          "toc": "\(tocOnlyURL)"
        }
        """),
        tocOnlyURL: SourceResponse(bodyString: """
        {
          "chapters": [
            {"title": "第1章 开始", "url": "chapter-1"},
            {"title": "第2章 继续", "url": "chapter-2"}
          ]
        }
        """)
    ])
    var tocOnlyCoordinator = SourceSwitchCoordinator(pipeline: SourcePipeline(transport: tocOnlyTransport))
    let tocOnlyBatch = tocOnlyCoordinator.candidates(
        sources: [tocOnlyTarget],
        request: request,
        options: SourceSwitchCoordinatorOptions(
            searchOptions: SourceSearchOptions(page: 1, deduplicatesResults: false),
            maxSearchHits: 10,
            maxTOCPages: 1,
            loadsBookInfoWhenAvailable: false,
            loadsTOCWhenAvailable: true,
            checksAuthorInSearchResults: true
        )
    )
    try expect(
        tocOnlyBatch.rankedResults.map(\.candidate.sourceID) == ["source-toc-only"],
        "Source switch should keep TOC-only candidate"
    )
    try expect(
        tocOnlyBatch.rankedResults.first?.candidate.tocURL == tocOnlyURL,
        "Source switch should use detail tocUrl when only TOC loading is enabled"
    )
    try expect(
        tocOnlyBatch.rankedResults.first?.candidate.chapters.map(\.title) == ["第1章 开始", "第2章 继续"],
        "Source switch should load TOC after detail supplied tocUrl"
    )
    try expect(
        tocOnlyCoordinator.pipeline.transport.capturedRequests.map(\.url) == [
            "https://auto-toc-only.example.invalid/search?q=Synthetic Book",
            "https://auto-toc-only.example.invalid/detail/book-2",
            tocOnlyURL
        ],
        "Source switch should match Android by loading detail before TOC when search result lacks tocUrl"
    )

    let lightweightTransport = MockSourceTransport(responses: [
        "https://auto-target.example.invalid/search?q=Synthetic Book": SourceResponse(bodyString: """
        {
          "items": [
            {"title": "Synthetic Book", "author": "Fixture Author", "url": "book-1"}
          ]
        }
        """)
    ])
    var lightweightCoordinator = SourceSwitchCoordinator(pipeline: SourcePipeline(transport: lightweightTransport))
    let lightweightBatch = lightweightCoordinator.candidates(
        sources: [automaticTarget],
        request: request,
        options: SourceSwitchCoordinatorOptions(
            searchOptions: SourceSearchOptions(page: 1, deduplicatesResults: false),
            loadsBookInfoWhenAvailable: false,
            loadsTOCWhenAvailable: false,
            checksAuthorInSearchResults: true
        )
    )
    try expect(lightweightBatch.rankedResults.map(\.candidate.sourceID) == ["source-f"], "Lightweight source switch ranking mismatch")
    try expect(lightweightBatch.rankedResults.first?.candidate.chapters.isEmpty == true, "Lightweight source switch should not load TOC")
    try expect(lightweightBatch.rankedResults.first?.candidate.kind == nil, "Lightweight source switch should not load detail")
    try expect(
        lightweightCoordinator.pipeline.transport.capturedRequests.map(\.url) == [
            "https://auto-target.example.invalid/search?q=Synthetic Book"
        ],
        "Lightweight source switch should only request search"
    )
    let lightweightTraceRows = SourceTraceFormatter().rows(from: lightweightCoordinator.pipeline.trace)
    try expect(
        lightweightTraceRows.contains { $0.sourceID == "source-f" && $0.title == "◇换源详情跳过:设置关闭" },
        "Lightweight source switch trace should explain skipped detail load"
    )
    try expect(
        lightweightTraceRows.contains { $0.sourceID == "source-f" && $0.title == "◇换源目录跳过:设置关闭" },
        "Lightweight source switch trace should explain skipped TOC load"
    )
    try expect(
        lightweightTraceRows.contains { $0.sourceID == "source-f" && $0.title == "◇换源字数跳过:设置关闭" },
        "Lightweight source switch trace should explain skipped word count load"
    )

    let sameSourceTransport = MockSourceTransport(responses: [
        "https://auto-current.example.invalid/search?q=Synthetic Book": SourceResponse(bodyString: """
        {
          "items": [
            {"title": "Synthetic Book", "author": "Fixture Author", "url": "old-book"},
            {"title": "Synthetic Book", "author": "Fixture Author", "url": "new-book"}
          ]
        }
        """)
    ])
    var sameSourceCoordinator = SourceSwitchCoordinator(pipeline: SourcePipeline(transport: sameSourceTransport))
    let sameSourceBatch = sameSourceCoordinator.candidates(
        sources: [automaticCurrent],
        request: SourceSwitchRequest(
            currentSourceID: "source-a",
            currentBookURL: "old-book",
            bookTitle: "Synthetic Book",
            author: "Fixture Author",
            currentChapterTitle: "第001章 开始"
        ),
        options: SourceSwitchCoordinatorOptions(
            searchOptions: SourceSearchOptions(page: 1, deduplicatesResults: false),
            loadsBookInfoWhenAvailable: false,
            loadsTOCWhenAvailable: false,
            checksAuthorInSearchResults: true
        )
    )
    try expect(
        sameSourceBatch.search.skippedSourceIDs.isEmpty,
        "Source switch should not skip the whole current source when current book URL is known"
    )
    try expect(
        sameSourceBatch.rankedResults.map(\.candidate.bookURL) == ["new-book"],
        "Source switch should keep same-source alternate URLs and skip only the current book URL"
    )
    try expect(
        sameSourceCoordinator.pipeline.transport.capturedRequests.map(\.url) == [
            "https://auto-current.example.invalid/search?q=Synthetic Book"
        ],
        "Source switch should still search current source for alternate book URLs"
    )

    let sameSourceVisibleTransport = MockSourceTransport(responses: [
        "https://auto-current.example.invalid/search?q=Synthetic Book": SourceResponse(bodyString: """
        {
          "items": [
            {"title": "Synthetic Book", "author": "Fixture Author", "url": "old-book"},
            {"title": "Synthetic Book", "author": "Fixture Author", "url": "new-book"}
          ]
        }
        """)
    ])
    var sameSourceVisibleCoordinator = SourceSwitchCoordinator(pipeline: SourcePipeline(transport: sameSourceVisibleTransport))
    let sameSourceVisibleBatch = sameSourceVisibleCoordinator.candidates(
        sources: [automaticCurrent],
        request: SourceSwitchRequest(
            currentSourceID: "source-a",
            currentBookURL: "old-book",
            bookTitle: "Synthetic Book",
            author: "Fixture Author",
            currentChapterTitle: "第001章 开始",
            allowsCurrentSource: true
        ),
        options: SourceSwitchCoordinatorOptions(
            searchOptions: SourceSearchOptions(page: 1, deduplicatesResults: false),
            loadsBookInfoWhenAvailable: false,
            loadsTOCWhenAvailable: false,
            checksAuthorInSearchResults: true
        )
    )
    let sameSourceVisibleURLs = sameSourceVisibleBatch.rankedResults.compactMap { $0.candidate.bookURL }
    try expect(
        Set(sameSourceVisibleURLs) == Set(["old-book", "new-book"]),
        "Source switch should keep current URL visible when current source is allowed"
    )
    let currentVisiblePath = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: currentVisiblePath) }
    let currentVisibleRepository = try CompatibilityRepository(queue: CompatibilityDatabase(path: currentVisiblePath).openQueue())
    let currentVisibleBook = ShelfBook(
        id: "current-visible-book",
        title: "Synthetic Book",
        author: "Fixture Author",
        sourceID: "source-a",
        sourceName: "Current Source",
        bookURL: "old-book"
    )
    try MainActor.assumeIsolated {
        let currentVisibleViewModel = SourceSwitchConfirmationViewModel(
            repository: currentVisibleRepository,
            book: currentVisibleBook,
            batch: sameSourceVisibleBatch,
            currentChapter: chapters[1]
        )
        let currentRow = try expectValue(
            currentVisibleViewModel.candidates.first { $0.bookURL == "old-book" },
            "Source switch current URL row missing"
        )
        let alternateRow = try expectValue(
            currentVisibleViewModel.candidates.first { $0.bookURL == "new-book" },
            "Source switch alternate URL row missing"
        )
        try expect(currentRow.isCurrentBook, "Source switch confirmation should mark current URL row")
        try expect(!alternateRow.isCurrentBook, "Source switch confirmation should not mark alternate URL row")
        try expect(
            currentVisibleViewModel.selectedCandidateID == alternateRow.id,
            "Source switch confirmation should default-select first non-current candidate"
        )
        currentVisibleViewModel.selectCandidate(id: currentRow.id)
        try expect(
            currentVisibleViewModel.selectedCandidateID == alternateRow.id,
            "Source switch confirmation should ignore current-row selection"
        )
        do {
            _ = try currentVisibleViewModel.confirmSelected(
                id: currentRow.id,
                historyID: "switch-history-current-row",
                switchedAt: "2026-07-04T15:30:00Z"
            )
            throw SmokeTestError.failed("Source switch confirmation should reject current-row confirmation")
        } catch SourceSwitchConfirmationError.currentCandidate {
        }
    }

    let deleteCurrentPath = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: deleteCurrentPath) }
    let deleteCurrentRepository = try CompatibilityRepository(queue: CompatibilityDatabase(path: deleteCurrentPath).openQueue())
    let deleteCurrentBook = ShelfBook(
        id: "delete-current-book",
        title: "Synthetic Book",
        author: "Fixture Author",
        sourceID: "source-delete-current",
        sourceName: "Delete Current Source",
        bookURL: "delete-current-old"
    )
    try deleteCurrentRepository.saveShelfBook(deleteCurrentBook)
    _ = try deleteCurrentRepository.saveBookSource(
        BookSourceEnvelope(raw: [
            "bookSourceName": .string("Delete Current Source"),
            "bookSourceUrl": .string("source-delete-current"),
            "enabled": .bool(true)
        ]),
        storageID: "source-delete-current"
    )
    _ = try deleteCurrentRepository.saveBookSource(
        BookSourceEnvelope(raw: [
            "bookSourceName": .string("Delete Next Source"),
            "bookSourceUrl": .string("source-delete-next"),
            "enabled": .bool(true)
        ]),
        storageID: "source-delete-next"
    )
    let deleteCurrentMatch = SourceChapterMatch(
        requestedTitle: "第1章 开始",
        matchedChapter: chapters[1],
        score: 1,
        kind: .exact
    )
    let deleteCurrentBatch = SourceSwitchBatchResult(rankedResults: [
        SourceSwitchResult(
            candidate: SourceSwitchCandidate(
                sourceID: "source-delete-current",
                sourceName: "Delete Current Source",
                sourceOrder: 0,
                bookName: "Synthetic Book",
                author: "Fixture Author",
                bookURL: "delete-current-old",
                chapters: chapters
            ),
            bookTitleScore: 1,
            authorScore: 1,
            chapterMatch: deleteCurrentMatch,
            totalScore: 1
        ),
        SourceSwitchResult(
            candidate: SourceSwitchCandidate(
                sourceID: "source-delete-next",
                sourceName: "Delete Next Source",
                sourceOrder: 1,
                bookName: "Synthetic Book",
                author: "Fixture Author",
                bookURL: "delete-current-next",
                chapters: chapters
            ),
            bookTitleScore: 1,
            authorScore: 1,
            chapterMatch: deleteCurrentMatch,
            totalScore: 0.95
        )
    ])
    try MainActor.assumeIsolated {
        let deleteCurrentViewModel = SourceSwitchConfirmationViewModel(
            repository: deleteCurrentRepository,
            book: deleteCurrentBook,
            batch: deleteCurrentBatch,
            currentChapter: chapters[1]
        )
        let currentCandidateID = try expectValue(
            deleteCurrentViewModel.candidates.first { $0.isCurrentBook }?.id,
            "Source switch delete-current candidate missing"
        )
        let autoHistory = try expectValue(
            try deleteCurrentViewModel.deleteCandidateSource(
                id: currentCandidateID,
                historyID: "delete-current-auto-switch",
                switchedAt: "2026-07-04T15:45:00Z"
            ),
            "Deleting current source should auto switch to next candidate"
        )
        try expect(autoHistory.to.sourceID == "source-delete-next", "Deleting current source auto-switch target mismatch")
        try expect(
            deleteCurrentViewModel.candidates.map(\.sourceID) == ["source-delete-next"],
            "Deleting current source should remove current source rows"
        )
        let deleteCurrentStoredBook = try deleteCurrentRepository.shelfBooks().first { $0.id == "delete-current-book" }
        try expect(
            deleteCurrentStoredBook?.sourceID == "source-delete-next",
            "Deleting current source should update shelf book source"
        )
        try expect(
            deleteCurrentStoredBook?.bookURL == "delete-current-next",
            "Deleting current source should update shelf book URL"
        )
        let deleteCurrentSources = try deleteCurrentRepository.bookSourceRecords()
        try expect(
            !deleteCurrentSources.contains { $0.source.sourceURL == "source-delete-current" },
            "Deleting current source should remove current source record"
        )
        try expect(
            deleteCurrentViewModel.lastHistory?.id == "delete-current-auto-switch",
            "Deleting current source should expose auto-switch history"
        )
        try expect(
            deleteCurrentViewModel.lastTrace.events.contains {
                $0.message == "⇒删除换源候选书源:Delete Current Source"
            },
            "Deleting current source should trace delete start"
        )
        try expect(
            deleteCurrentViewModel.lastTrace.events.contains {
                $0.message == "◇删除当前书源后自动换源:Delete Next Source"
            },
            "Deleting current source should trace auto switch"
        )
        try expect(
            deleteCurrentViewModel.lastTrace.events.contains {
                $0.message == "└删除换源候选完成:Delete Current Source" && $0.state == 1000
            },
            "Deleting current source should trace delete completion"
        )
        try expect(
            deleteCurrentViewModel.lastTraceTitle == "≡ 删除换源书源：Delete Current Source",
            "Deleting current source should expose trace title"
        )
    }

    let automaticWordy = automaticSwitchSource(
        id: "source-h",
        name: "Automatic Wordy Source",
        order: 2,
        host: "auto-wordy",
        contentRule: "js:chapter.getVariable('sample')"
    )
    let shortChapterText = "short chapter text"
    let longChapterText = String(repeating: "w", count: 1501)
    let wordCountTransport = MockSourceTransport(responses: [
        "https://auto-target.example.invalid/search?q=Synthetic Book": SourceResponse(bodyString: """
        {
          "items": [
            {"title": "Synthetic Book", "author": "Fixture Author", "url": "book-1"}
          ]
        }
        """),
        "https://auto-wordy.example.invalid/search?q=Synthetic Book": SourceResponse(bodyString: """
        {
          "items": [
            {"title": "Synthetic Book", "author": "Fixture Author", "url": "book-2"}
          ]
        }
        """),
        "https://auto-target.example.invalid/detail/book-1": SourceResponse(bodyString: """
        {"title": "Synthetic Book", "author": "Fixture Author", "kind": "Target Kind"}
        """),
        "https://auto-wordy.example.invalid/detail/book-2": SourceResponse(bodyString: """
        {"title": "Synthetic Book", "author": "Fixture Author", "kind": "Wordy Kind"}
        """),
        "https://auto-target.example.invalid/toc/book-1?page=1": SourceResponse(bodyString: """
        {"chapters": [{"title": "第1章 开始", "url": "chapter-1"}]}
        """),
        "https://auto-wordy.example.invalid/toc/book-2?page=1": SourceResponse(bodyString: """
        {"chapters": [{"title": "第1章 开始", "url": "chapter-2", "variable": {"sample": "\(longChapterText)"}}]}
        """),
        "https://auto-target.example.invalid/content/chapter-1": SourceResponse(bodyString: """
        {"content": "\(shortChapterText)"}
        """),
        "https://auto-wordy.example.invalid/content/chapter-2": SourceResponse(bodyString: """
        {}
        """)
    ])
    var wordCountCoordinator = SourceSwitchCoordinator(pipeline: SourcePipeline(transport: wordCountTransport))
    let wordCountBatch = wordCountCoordinator.candidates(
        sources: [automaticTarget, automaticWordy],
        request: request,
        options: SourceSwitchCoordinatorOptions(
            searchOptions: SourceSearchOptions(page: 1, deduplicatesResults: false),
            loadsBookInfoWhenAvailable: false,
            loadsTOCWhenAvailable: false,
            loadsChapterWordCountWhenAvailable: true,
            checksAuthorInSearchResults: true
        )
    )
    try expect(
        wordCountBatch.rankedResults.map(\.candidate.sourceID) == ["source-h", "source-f"],
        "Source switch word-count option should prefer candidates with useful chapter text"
    )
    try expect(
        wordCountBatch.rankedResults.first?.candidate.chapterWordCount == longChapterText.count,
        "Source switch word-count option should store sampled chapter length"
    )
    try expect(
        wordCountBatch.rankedResults.first?.candidate.chapterWordCountText == "[1] 第1章 开始\n字数：\(longChapterText.count)",
        "Source switch word-count option should format Android-style chapter word count text"
    )
    try expect(
        wordCountBatch.rankedResults.first?.candidate.kind == "Wordy Kind",
        "Source switch word-count option should still load detail when detail toggle is false"
    )
    try expect(
        wordCountBatch.rankedResults.first?.candidate.chapters.count == 1,
        "Source switch word-count option should load TOC when TOC toggle is false"
    )
    try expect(
        wordCountCoordinator.pipeline.transport.capturedRequests.map(\.url) == [
            "https://auto-target.example.invalid/search?q=Synthetic Book",
            "https://auto-wordy.example.invalid/search?q=Synthetic Book",
            "https://auto-target.example.invalid/detail/book-1",
            "https://auto-target.example.invalid/toc/book-1?page=1",
            "https://auto-target.example.invalid/content/chapter-1",
            "https://auto-wordy.example.invalid/detail/book-2",
            "https://auto-wordy.example.invalid/toc/book-2?page=1",
            "https://auto-wordy.example.invalid/content/chapter-2"
        ],
        "Source switch word-count option request order mismatch"
    )

    try MainActor.assumeIsolated {
        let wordCountConfirmationViewModel = SourceSwitchConfirmationViewModel(
            repository: repository,
            book: shelfBook,
            batch: wordCountBatch,
            currentChapter: chapters[0]
        )
        let wordCountRow = try expectValue(
            wordCountConfirmationViewModel.candidates.first,
            "Source switch word-count confirmation row missing"
        )
        try expect(
            wordCountRow.chapterWordCountText == "[1] 第1章 开始\n字数：\(longChapterText.count)",
            "Source switch confirmation row should expose chapter word count text"
        )
        try expect(
            wordCountRow.chapterWordCount == longChapterText.count,
            "Source switch confirmation row should expose chapter word count"
        )
        try expect(
            (wordCountRow.wordCountElapsedMilliseconds ?? -1) >= 0,
            "Source switch confirmation row should expose response time"
        )

        let reversedWordCountViewModel = SourceSwitchConfirmationViewModel(
            repository: repository,
            book: shelfBook,
            batch: SourceSwitchBatchResult(rankedResults: Array(wordCountBatch.rankedResults.reversed())),
            currentChapter: chapters[0]
        )
        try expect(
            reversedWordCountViewModel.candidates.map(\.sourceID).prefix(2) == ["source-h", "source-f"],
            "Source switch confirmation should preserve Android word-count sorting"
        )
    }

    let lastChapterTitle = "第2章 这是一个非常非常长的章节标题用于截断"
    let lastChapterText = "last chapter sample"
    let lastChapterSource = automaticSwitchSource(
        id: "source-last-word",
        name: "Last Chapter Word Count Source",
        order: 3,
        host: "auto-last-word",
        contentRule: "js:chapter.getVariable('sample')"
    )
    let lastChapterWordTransport = MockSourceTransport(responses: [
        "https://auto-last-word.example.invalid/search?q=Synthetic Book": SourceResponse(bodyString: """
        {"items": [{"title": "Synthetic Book", "author": "Fixture Author", "url": "book-last"}]}
        """),
        "https://auto-last-word.example.invalid/detail/book-last": SourceResponse(bodyString: """
        {"title": "Synthetic Book", "author": "Fixture Author", "kind": "Last Chapter Kind"}
        """),
        "https://auto-last-word.example.invalid/toc/book-last?page=1": SourceResponse(bodyString: """
        {
          "chapters": [
            {"title": "第1章 开始", "url": "chapter-first", "variable": {"sample": "first"}},
            {"title": "\(lastChapterTitle)", "url": "chapter-last", "variable": {"sample": "\(lastChapterText)"}}
          ]
        }
        """),
        "https://auto-last-word.example.invalid/content/chapter-last": SourceResponse(bodyString: "{}")
    ])
    var lastChapterWordCoordinator = SourceSwitchCoordinator(pipeline: SourcePipeline(transport: lastChapterWordTransport))
    let lastChapterWordBatch = lastChapterWordCoordinator.candidates(
        sources: [lastChapterSource],
        request: SourceSwitchRequest(
            bookTitle: "Synthetic Book",
            author: "Fixture Author"
        ),
        options: SourceSwitchCoordinatorOptions(
            searchOptions: SourceSearchOptions(page: 1, deduplicatesResults: false),
            loadsBookInfoWhenAvailable: false,
            loadsTOCWhenAvailable: false,
            loadsChapterWordCountWhenAvailable: true,
            checksAuthorInSearchResults: true
        )
    )
    let lastChapterCandidate = try expectValue(
        lastChapterWordBatch.rankedResults.first?.candidate,
        "Source switch last-chapter word count candidate missing"
    )
    try expect(
        lastChapterCandidate.chapterWordCount == lastChapterText.count,
        "Source switch should sample the last chapter when current chapter is unavailable"
    )
    try expect(
        lastChapterCandidate.chapterWordCountText?.hasPrefix("[2] \(String(lastChapterTitle.prefix(20)))…\n字数：") == true,
        "Source switch should format Android-style truncated last-chapter word count text"
    )
    try expect(
        lastChapterWordCoordinator.pipeline.transport.capturedRequests.contains {
            $0.url == "https://auto-last-word.example.invalid/content/chapter-last"
        },
        "Source switch should request last chapter content when current chapter is unavailable"
    )

    let nextChapterWordSource = automaticSwitchSource(
        id: "source-next-word",
        name: "Next Chapter Word Count Source",
        order: 4,
        host: "auto-next-word",
        contentRule: "js:nextChapterUrl"
    )
    let nextChapterFirstURL = "chapter-first"
    let nextChapterSecondURL = "chapter-second"
    let nextChapterWordTransport = MockSourceTransport(responses: [
        "https://auto-next-word.example.invalid/search?q=Synthetic Book": SourceResponse(bodyString: """
        {"items": [{"title": "Synthetic Book", "author": "Fixture Author", "url": "book-next"}]}
        """),
        "https://auto-next-word.example.invalid/detail/book-next": SourceResponse(bodyString: """
        {"title": "Synthetic Book", "author": "Fixture Author", "kind": "Next Chapter Kind"}
        """),
        "https://auto-next-word.example.invalid/toc/book-next?page=1": SourceResponse(bodyString: """
        {
          "chapters": [
            {"title": "第1章 开始", "url": "chapter-first"},
            {"title": "第2章 继续", "url": "chapter-second"}
          ]
        }
        """),
        "https://auto-next-word.example.invalid/content/\(nextChapterFirstURL)": SourceResponse(bodyString: "{}")
    ])
    var nextChapterWordCoordinator = SourceSwitchCoordinator(pipeline: SourcePipeline(transport: nextChapterWordTransport))
    let nextChapterWordBatch = nextChapterWordCoordinator.candidates(
        sources: [nextChapterWordSource],
        request: SourceSwitchRequest(
            bookTitle: "Synthetic Book",
            author: "Fixture Author",
            currentChapterTitle: "第1章 开始"
        ),
        options: SourceSwitchCoordinatorOptions(
            searchOptions: SourceSearchOptions(page: 1, deduplicatesResults: false),
            loadsBookInfoWhenAvailable: false,
            loadsTOCWhenAvailable: false,
            loadsChapterWordCountWhenAvailable: true,
            checksAuthorInSearchResults: true
        )
    )
    let nextChapterWordCandidate = try expectValue(
        nextChapterWordBatch.rankedResults.first?.candidate,
        "Source switch nextChapterUrl word count candidate missing"
    )
    try expect(
        nextChapterWordCandidate.chapterWordCount == nextChapterSecondURL.count,
        "Source switch word-count content JS should expose Android nextChapterUrl"
    )
    try expect(
        nextChapterWordCandidate.chapterWordCountText == "[1] 第1章 开始\n字数：\(nextChapterSecondURL.count)",
        "Source switch nextChapterUrl word-count text mismatch"
    )
    try expect(
        nextChapterWordCoordinator.pipeline.transport.capturedRequests.map(\.url) == [
            "https://auto-next-word.example.invalid/search?q=Synthetic Book",
            "https://auto-next-word.example.invalid/detail/book-next",
            "https://auto-next-word.example.invalid/toc/book-next?page=1",
            "https://auto-next-word.example.invalid/content/\(nextChapterFirstURL)"
        ],
        "Source switch nextChapterUrl word-count request order mismatch"
    )

    let duplicatePath = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: duplicatePath) }
    let duplicateRepository = try CompatibilityRepository(queue: CompatibilityDatabase(path: duplicatePath).openQueue())
    try duplicateRepository.saveShelfBook(shelfBook)
    let duplicateChapterMatch = SourceChapterMatch(
        requestedTitle: request.currentChapterTitle,
        matchedChapter: chapters[1],
        score: 0.85,
        kind: .numeric
    )
    let sameSourceFirst = SourceSwitchResult(
        candidate: SourceSwitchCandidate(
            sourceID: "source-same",
            sourceName: "Same Source",
            sourceOrder: 3,
            bookName: "Synthetic Book",
            author: "Fixture Author",
            bookURL: "book-a",
            chapters: chapters
        ),
        bookTitleScore: 1,
        authorScore: 1,
        chapterMatch: duplicateChapterMatch,
        totalScore: 0.95
    )
    let sameSourceSecond = SourceSwitchResult(
        candidate: SourceSwitchCandidate(
            sourceID: "source-same",
            sourceName: "Same Source",
            sourceOrder: 3,
            bookName: "Synthetic Book",
            author: "Fixture Author",
            bookURL: "book-b",
            chapters: chapters
        ),
        bookTitleScore: 1,
        authorScore: 1,
        chapterMatch: duplicateChapterMatch,
        totalScore: 0.94
    )
    try MainActor.assumeIsolated {
        let duplicateViewModel = SourceSwitchConfirmationViewModel(
            repository: duplicateRepository,
            book: shelfBook,
            batch: SourceSwitchBatchResult(rankedResults: [sameSourceFirst, sameSourceSecond]),
            currentChapter: chapters[1]
        )
        try expect(duplicateViewModel.candidates.count == 2, "Source switch confirmation should keep same-source candidates")
        try expect(
            Set(duplicateViewModel.candidates.map(\.id)).count == 2,
            "Source switch confirmation same-source candidate IDs should be unique"
        )
        let secondID = try expectValue(
            duplicateViewModel.candidates.last?.id,
            "Source switch confirmation duplicate candidate ID missing"
        )
        duplicateViewModel.selectCandidate(id: secondID)
        let duplicateHistory = try duplicateViewModel.confirmSelected(
            historyID: "switch-history-same-source",
            switchedAt: "2026-07-04T15:00:00Z"
        )
        let duplicateStoredBook = try duplicateRepository.shelfBooks().first { $0.id == "switch-book" }
        try expect(duplicateHistory.to.bookURL == "book-b", "Source switch confirmation should select same-source candidate by URL")
        try expect(duplicateStoredBook?.bookURL == "book-b", "Source switch confirmation should persist selected same-source URL")
    }

    func filterResult(
        sourceID: String,
        sourceName: String,
        bookURL: String,
        latestChapterTitle: String?
    ) -> SourceSwitchResult {
        SourceSwitchResult(
            candidate: SourceSwitchCandidate(
                sourceID: sourceID,
                sourceName: sourceName,
                sourceOrder: 3,
                bookName: "Synthetic Book",
                author: "Fixture Author",
                bookURL: bookURL,
                latestChapterTitle: latestChapterTitle,
                chapters: chapters
            ),
            bookTitleScore: 1,
            authorScore: 1,
            chapterMatch: duplicateChapterMatch,
            totalScore: 0.95
        )
    }
    try MainActor.assumeIsolated {
        let filterViewModel = SourceSwitchConfirmationViewModel(
            repository: duplicateRepository,
            book: shelfBook,
            batch: SourceSwitchBatchResult(rankedResults: [
                filterResult(
                    sourceID: "source-alpha-filter",
                    sourceName: "Alpha Source",
                    bookURL: "filter-alpha-book",
                    latestChapterTitle: "第10章 风起"
                ),
                filterResult(
                    sourceID: "source-beta-filter",
                    sourceName: "Beta Source",
                    bookURL: "filter-beta-book",
                    latestChapterTitle: "第20章 雨停"
                )
            ]),
            currentChapter: chapters[1]
        )
        try expect(
            filterViewModel.filteredCandidates.map(\.sourceID) == ["source-alpha-filter", "source-beta-filter"],
            "Source switch confirmation should show all candidates before filtering"
        )
        filterViewModel.candidateFilterText = "beta"
        try expect(
            filterViewModel.filteredCandidates.map(\.sourceID) == ["source-beta-filter"],
            "Source switch confirmation should filter candidates by Android originName semantics"
        )
        try expect(
            filterViewModel.selectedCandidateID == filterViewModel.filteredCandidates.first?.id,
            "Source switch confirmation should select the visible candidate after filtering"
        )
        filterViewModel.candidateFilterText = "风起"
        try expect(
            filterViewModel.filteredCandidates.map(\.sourceID) == ["source-alpha-filter"],
            "Source switch confirmation should filter candidates by Android latestChapterTitle semantics"
        )
        filterViewModel.candidateFilterText = "Synthetic Book"
        try expect(
            filterViewModel.filteredCandidates.isEmpty,
            "Source switch confirmation filter should not match book title, matching Android change-source screen"
        )
        try expect(
            filterViewModel.selectedCandidateID == nil,
            "Source switch confirmation should clear selection when the filter hides every candidate"
        )
    }

    let scorePath = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: scorePath) }
    let scoreRepository = try CompatibilityRepository(queue: CompatibilityDatabase(path: scorePath).openQueue())
    try scoreRepository.saveShelfBook(shelfBook)
    let preferredLowScoreResult = SourceSwitchResult(
        candidate: SourceSwitchCandidate(
            sourceID: "source-preferred",
            sourceName: "Preferred Source",
            sourceOrder: 3,
            bookName: "Synthetic Book",
            author: "Fixture Author",
            bookURL: "preferred-book",
            chapters: chapters
        ),
        bookTitleScore: 1,
        authorScore: 1,
        chapterMatch: duplicateChapterMatch,
        totalScore: 0.80
    )
    let neutralHighScoreResult = SourceSwitchResult(
        candidate: SourceSwitchCandidate(
            sourceID: "source-neutral",
            sourceName: "Neutral Source",
            sourceOrder: 1,
            bookName: "Synthetic Book",
            author: "Fixture Author",
            bookURL: "neutral-book",
            chapters: chapters
        ),
        bookTitleScore: 1,
        authorScore: 1,
        chapterMatch: duplicateChapterMatch,
        totalScore: 0.99
    )
    try scoreRepository.saveSourceSwitchBookScore(
        sourceID: "source-preferred",
        bookName: "Synthetic Book",
        author: "Fixture Author",
        score: 1
    )
    try MainActor.assumeIsolated {
        let scoreViewModel = SourceSwitchConfirmationViewModel(
            repository: scoreRepository,
            book: shelfBook,
            batch: SourceSwitchBatchResult(rankedResults: [neutralHighScoreResult, preferredLowScoreResult]),
            currentChapter: chapters[1]
        )
        try expect(
            scoreViewModel.candidates.map(\.sourceID) == ["source-preferred", "source-neutral"],
            "Source switch confirmation should sort user-preferred candidates before automatic score"
        )
        try expect(scoreViewModel.candidates.first?.userScore == 1, "Source switch confirmation should expose stored score")
        try expect(scoreViewModel.candidates.first?.sourceScore == 1, "Source switch confirmation should expose stored source score")
        try scoreViewModel.setCandidateScore(id: scoreViewModel.candidates[1].id, score: -1)
        let downgradedScore = try scoreRepository.sourceSwitchBookScore(
            sourceID: "source-neutral",
            bookName: "Synthetic Book",
            author: "Fixture Author"
        )
        try expect(downgradedScore == -1, "Source switch confirmation should persist downgraded candidate score")
        let downgradedSourceScore = try scoreRepository.sourceSwitchSourceScore(sourceID: "source-neutral")
        try expect(downgradedSourceScore == -1, "Source switch confirmation should persist downgraded source score")
        try expect(
            scoreViewModel.lastTraceTitle == "≡ 换源评分：Neutral Source",
            "Source switch candidate score should publish trace title"
        )
        try expect(
            scoreViewModel.lastTrace.events.contains {
                $0.message == "◇评分:降权"
            },
            "Source switch candidate score should trace downgrade action"
        )
        try expect(
            scoreViewModel.lastTrace.events.contains {
                $0.message == "◇来源累计评分:-1"
            },
            "Source switch candidate score should trace cumulative source score"
        )
        try scoreViewModel.setCandidateScore(id: scoreViewModel.candidates[0].id, score: 0)
        let clearedScore = try scoreRepository.sourceSwitchBookScore(
            sourceID: "source-preferred",
            bookName: "Synthetic Book",
            author: "Fixture Author"
        )
        try expect(clearedScore == 0, "Source switch confirmation should clear neutral candidate score")
        let clearedSourceScore = try scoreRepository.sourceSwitchSourceScore(sourceID: "source-preferred")
        try expect(clearedSourceScore == 0, "Source switch confirmation should adjust source score when clearing candidate score")
        try expect(
            scoreViewModel.lastTrace.events.contains {
                $0.message == "└调整换源评分完成:Synthetic Book" && $0.state == 1000
            },
            "Source switch candidate score should trace completion"
        )
    }
    let sourceScorePath = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: sourceScorePath) }
    let sourceScoreRepository = try CompatibilityRepository(queue: CompatibilityDatabase(path: sourceScorePath).openQueue())
    try sourceScoreRepository.saveShelfBook(shelfBook)
    try sourceScoreRepository.saveSourceSwitchBookScore(
        sourceID: "source-cumulative",
        bookName: "Another Book",
        author: "Fixture Author",
        score: 1
    )
    try sourceScoreRepository.saveSourceSwitchBookScore(
        sourceID: "source-cumulative",
        bookName: "Third Book",
        author: "Other Author",
        score: 1
    )
    let cumulativeScore = try sourceScoreRepository.sourceSwitchSourceScore(sourceID: "source-cumulative")
    try expect(cumulativeScore == 2, "Source switch source score should preserve Android-style cumulative values")
    let cumulativePreferences = try sourceScoreRepository.sourceSwitchRankingPreferences()
    try expect(
        cumulativePreferences.sourceScore(for: "source-cumulative") == 2,
        "Source switch ranking preferences should expose cumulative source score"
    )
    let cumulativeSourceResult = SourceSwitchResult(
        candidate: SourceSwitchCandidate(
            sourceID: "source-cumulative",
            sourceName: "Cumulative Source",
            sourceOrder: 3,
            bookName: "Synthetic Book",
            author: "Fixture Author",
            bookURL: "cumulative-book",
            chapters: chapters
        ),
        bookTitleScore: 1,
        authorScore: 1,
        chapterMatch: duplicateChapterMatch,
        totalScore: 0.80
    )
    try MainActor.assumeIsolated {
        let sourceScoreViewModel = SourceSwitchConfirmationViewModel(
            repository: sourceScoreRepository,
            book: shelfBook,
            batch: SourceSwitchBatchResult(rankedResults: [neutralHighScoreResult, cumulativeSourceResult]),
            currentChapter: chapters[1]
        )
        try expect(
            sourceScoreViewModel.candidates.map(\.sourceID) == ["source-cumulative", "source-neutral"],
            "Source switch confirmation should sort cumulative source score after per-book score"
        )
        try expect(sourceScoreViewModel.candidates.first?.userScore == 0, "Source score sorting should not require current book score")
        try expect(sourceScoreViewModel.candidates.first?.sourceScore == 2, "Source score sorting should expose cumulative source score")
    }
    _ = try sourceScoreRepository.saveBookSource(
        BookSourceEnvelope(raw: [
            "bookSourceName": .string("Cumulative Source"),
            "bookSourceUrl": .string("source-cumulative"),
            "enabled": .bool(true)
        ]),
        storageID: "stored-cumulative-source"
    )
    try sourceScoreRepository.deleteBookSource(id: "stored-cumulative-source")
    let deletedSourceScore = try sourceScoreRepository.sourceSwitchSourceScore(sourceID: "source-cumulative")
    try expect(deletedSourceScore == 0, "Deleting a book source should clear cumulative source switch score")
    let deletedBookScore = try sourceScoreRepository.sourceSwitchBookScore(
        sourceID: "source-cumulative",
        bookName: "Another Book",
        author: "Fixture Author"
    )
    try expect(deletedBookScore == 0, "Deleting a book source should clear per-book source switch score")
    let deletedSecondBookScore = try sourceScoreRepository.sourceSwitchBookScore(
        sourceID: "source-cumulative",
        bookName: "Third Book",
        author: "Other Author"
    )
    try expect(deletedSecondBookScore == 0, "Deleting a book source should clear all per-book source switch scores")

    let orderPath = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: orderPath) }
    let orderRepository = try CompatibilityRepository(queue: CompatibilityDatabase(path: orderPath).openQueue())
    try orderRepository.saveShelfBook(shelfBook)
    for item in [
        ("stored-source-top", "source-top", "Top Source", 10),
        ("stored-source-mid", "source-mid", "Middle Source", 20),
        ("stored-source-bottom", "source-bottom", "Bottom Source", 30)
    ] {
        _ = try orderRepository.saveBookSource(
            BookSourceEnvelope(raw: [
                "bookSourceName": .string(item.2),
                "bookSourceUrl": .string(item.1),
                "customOrder": .number(Double(item.3)),
                "enabled": .bool(true)
            ]),
            storageID: item.0
        )
    }
    func orderResult(sourceID: String, name: String, order: Int, bookURL: String) -> SourceSwitchResult {
        SourceSwitchResult(
            candidate: SourceSwitchCandidate(
                sourceID: sourceID,
                sourceName: name,
                sourceOrder: order,
                bookName: "Synthetic Book",
                author: "Fixture Author",
                bookURL: bookURL,
                chapters: chapters
            ),
            bookTitleScore: 1,
            authorScore: 1,
            chapterMatch: duplicateChapterMatch,
            totalScore: 0.90
        )
    }
    try MainActor.assumeIsolated {
        let orderViewModel = SourceSwitchConfirmationViewModel(
            repository: orderRepository,
            book: shelfBook,
            batch: SourceSwitchBatchResult(rankedResults: [
                orderResult(sourceID: "source-top", name: "Top Source", order: 10, bookURL: "top-book"),
                orderResult(sourceID: "source-mid", name: "Middle Source", order: 20, bookURL: "mid-book"),
                orderResult(sourceID: "source-bottom", name: "Bottom Source", order: 30, bookURL: "bottom-book")
            ]),
            currentChapter: chapters[1]
        )
        try expect(
            orderViewModel.candidates.map(\.sourceID) == ["source-top", "source-mid", "source-bottom"],
            "Source switch source-order test initial order mismatch"
        )
        let middleID = try expectValue(
            orderViewModel.candidates.first { $0.sourceID == "source-mid" }?.id,
            "Source switch source-order middle candidate missing"
        )
        try orderViewModel.moveCandidateSource(id: middleID, placement: .top)
        try expect(
            orderViewModel.candidates.map(\.sourceID) == ["source-mid", "source-top", "source-bottom"],
            "Source switch should move candidate source to top"
        )
        let movedTopOrder = try expectValue(
            orderRepository.bookSourceRecords().first { $0.source.sourceURL == "source-mid" }?.source.customOrder,
            "Moved top book source custom order missing"
        )
        try expect(movedTopOrder == 9, "Source switch top source customOrder mismatch")
        try expect(orderViewModel.candidates.first?.sourceOrder == 9, "Source switch top row order mismatch")
        try expect(
            orderViewModel.lastTraceTitle == "≡ 调整换源书源：Middle Source",
            "Source switch top-source action should publish trace title"
        )
        try expect(
            orderViewModel.lastTrace.events.contains {
                $0.message == "◇位置:置顶"
            },
            "Source switch top-source action should trace placement"
        )

        var middleDraft = try orderViewModel.candidateSourceDraft(id: middleID)
        try expect(
            middleDraft.id == "stored-source-mid",
            "Source switch candidate source draft storage id mismatch: \(middleDraft.id ?? "nil")"
        )
        try expect(middleDraft.name == "Middle Source", "Source switch candidate source draft name mismatch")
        middleDraft.name = "Middle Source Edited"
        middleDraft.group = "Edited Group"
        middleDraft.searchURL = "https://source-mid.example.invalid/search?q={{key}}"
        let savedCandidateSourceID = try orderViewModel.saveCandidateSourceDraft(middleDraft)
        try expect(savedCandidateSourceID == "stored-source-mid", "Source switch candidate source edit storage id mismatch")
        let editedCandidateSource = try expectValue(
            orderRepository.bookSourceRecords().first { $0.storageID == "stored-source-mid" }?.source,
            "Edited source switch candidate source missing"
        )
        try expect(
            editedCandidateSource.name == "Middle Source Edited",
            "Source switch candidate source edit name mismatch"
        )
        try expect(
            editedCandidateSource.group == "Edited Group",
            "Source switch candidate source edit group mismatch"
        )
        try expect(
            orderViewModel.candidates.first { $0.sourceID == "source-mid" }?.sourceName == "Middle Source Edited",
            "Source switch candidate source edit should refresh row name"
        )
        try expect(
            orderViewModel.lastTrace.events.contains { $0.message == "保存书源:Middle Source Edited" && $0.state == 1000 },
            "Source switch candidate source edit should publish trace"
        )

        try orderViewModel.moveCandidateSource(id: middleID, placement: .bottom)
        try expect(
            orderViewModel.candidates.map(\.sourceID) == ["source-top", "source-bottom", "source-mid"],
            "Source switch should move candidate source to bottom"
        )
        let movedBottomOrder = try expectValue(
            orderRepository.bookSourceRecords().first { $0.source.sourceURL == "source-mid" }?.source.customOrder,
            "Moved bottom book source custom order missing"
        )
        try expect(movedBottomOrder == 31, "Source switch bottom source customOrder mismatch")
        try expect(orderViewModel.candidates.last?.sourceOrder == 31, "Source switch bottom row order mismatch")
        try expect(
            orderViewModel.lastTrace.events.contains {
                $0.message == "└调整换源书源顺序完成:Middle Source Edited" && $0.state == 1000
            },
            "Source switch bottom-source action should trace completion"
        )

        try orderViewModel.disableCandidateSource(id: middleID)
        try expect(
            orderViewModel.candidates.map(\.sourceID) == ["source-top", "source-bottom"],
            "Source switch should remove disabled candidate source rows"
        )
        let disabledMiddle = try expectValue(
            orderRepository.bookSourceRecords().first { $0.source.sourceURL == "source-mid" }?.source,
            "Disabled source switch book source missing"
        )
        try expect(!disabledMiddle.isEnabled, "Source switch should persist disabled candidate source")
        try expect(
            orderViewModel.lastTraceTitle == "≡ 禁用换源书源：Middle Source Edited",
            "Source switch disabled candidate trace title mismatch"
        )
        try expect(
            orderViewModel.lastTrace.events.contains {
                $0.message == "└禁用换源候选完成:Middle Source Edited" && $0.state == 1000
            },
            "Source switch disabled candidate should publish trace"
        )
        try expect(
            orderViewModel.selectedCandidateID == orderViewModel.candidates.first?.id,
            "Source switch should move selection after disabling selected source"
        )

        let bottomID = try expectValue(
            orderViewModel.candidates.first { $0.sourceID == "source-bottom" }?.id,
            "Source switch source-order bottom candidate missing"
        )
        try orderViewModel.deleteCandidateSource(id: bottomID)
        try expect(
            orderViewModel.candidates.map(\.sourceID) == ["source-top"],
            "Source switch should remove deleted candidate source rows"
        )
        let recordsAfterDelete = try orderRepository.bookSourceRecords()
        try expect(
            !recordsAfterDelete.contains { $0.source.sourceURL == "source-bottom" },
            "Source switch should delete candidate source by source URL"
        )
    }

    try MainActor.assumeIsolated {
        let confirmationViewModel = SourceSwitchConfirmationViewModel(
            repository: repository,
            book: shelfBook,
            batch: automaticBatch,
            currentChapter: chapters[1]
        )
        _ = SourceSwitchConfirmationView(viewModel: confirmationViewModel)
        try expect(
            confirmationViewModel.selectedCandidateID == "source-f\u{1F}book-1",
            "Source switch confirmation default selection mismatch"
        )
        try expect(confirmationViewModel.candidates.first?.matchedChapterKind == .numeric, "Source switch confirmation row chapter kind mismatch")
        try expect(confirmationViewModel.candidateFailures.first?.message == "missingBookURL", "Source switch confirmation failure row mismatch")
        try expect(
            confirmationViewModel.candidateFailures.first?.displayMessage == "缺少书籍链接",
            "Source switch confirmation failure display row mismatch"
        )

        let confirmedHistory = try confirmationViewModel.confirmSelected(
            historyID: "switch-history-2",
            switchedAt: "2026-07-04T14:00:00Z"
        )
        let confirmedBook = try repository.shelfBooks().first { $0.id == "switch-book" }
        try expect(confirmedHistory.to.sourceID == "source-f", "Source switch confirmation history mismatch")
        try expect(confirmedBook?.sourceID == "source-f", "Source switch confirmation should update shelf source")
        try expect(confirmedBook?.bookURL == "book-1", "Source switch confirmation should update shelf book URL")
        let confirmationTraceRows = SourceTraceFormatter().rows(from: confirmationViewModel.lastTrace)
        try expect(
            confirmationViewModel.lastTraceTitle == "≡ 换源：Synthetic Book",
            "Source switch confirmation trace title mismatch"
        )
        try expect(
            confirmationTraceRows.contains { $0.sourceID == "source-f" && $0.title == "⇒开始换源:Synthetic Book" },
            "Source switch confirmation trace should include start"
        )
        try expect(
            confirmationTraceRows.contains { $0.sourceID == "source-f" && $0.title == "◇目标书源:Automatic Target Source" },
            "Source switch confirmation trace should include target source"
        )
        try expect(
            confirmationTraceRows.contains { $0.sourceID == "source-f" && $0.title == "└换源完成:Synthetic Book" && $0.state == 1000 },
            "Source switch confirmation trace should include success"
        )
        try expect(confirmedBook?.kind == "Target Kind", "Source switch confirmation should update kind")
        try expect(
            confirmedBook?.coverURL == "https://auto-target.example.invalid/cover.jpg",
            "Source switch confirmation should update cover"
        )
        try expect(confirmedBook?.intro == "Target intro", "Source switch confirmation should update intro")
        try expect(confirmedBook?.wordCount == "12万字", "Source switch confirmation should update word count")
        try expect(confirmedBook?.latestChapterTitle == "Target Latest", "Source switch confirmation should update latest chapter")
        try expect(confirmedBook?.updatedAt == "2026-07-04T14:00:00Z", "Source switch confirmation should update book timestamp")
        let confirmedChapters = try repository.shelfBookChapters(bookID: "switch-book", sourceID: "source-f")
        try expect(
            confirmedChapters.map(\.chapterURL) == ["chapter-1", "chapter-2"],
            "Source switch confirmation should persist loaded TOC"
        )
        let confirmedCurrent = ShelfBookChapterResolver().currentChapter(
            chapters: confirmedChapters,
            progress: ReaderProgressEnvelope(raw: [
                "durChapterIndex": .number(1),
                "durChapterTitle": .string("第2章 继续")
            ])
        )
        try expect(confirmedCurrent?.url == "chapter-2", "Source switch persisted TOC current chapter mismatch")

        let confirmationRollback = try confirmationViewModel.rollbackLastSwitch()
        let confirmationRollbackTraceRows = SourceTraceFormatter().rows(from: confirmationViewModel.lastTrace)
        try expect(
            confirmationViewModel.lastTraceTitle == "≡ 还源：Synthetic Book",
            "Source switch confirmation restore trace title mismatch"
        )
        try expect(
            confirmationRollbackTraceRows.contains { $0.title == "⇒开始还源:Synthetic Book" },
            "Source switch confirmation restore trace should include start"
        )
        try expect(
            confirmationRollbackTraceRows.contains { $0.title == "└还源完成:Synthetic Book" && $0.state == 1000 },
            "Source switch confirmation restore trace should include success"
        )
        let confirmationRolledBackBook = try repository.shelfBooks().first { $0.id == "switch-book" }
        try expect(confirmationRollback.restored.sourceID == "source-a", "Source switch confirmation rollback plan mismatch")
        try expect(confirmationRolledBackBook?.sourceID == "source-a", "Source switch confirmation rollback source mismatch")
        try expect(confirmationRolledBackBook?.bookURL == "https://switch-a.example.invalid/book", "Source switch confirmation rollback URL mismatch")
        try expect(confirmationRolledBackBook?.kind == "Old Kind", "Source switch confirmation rollback kind mismatch")
        try expect(
            confirmationRolledBackBook?.coverURL == "https://switch-a.example.invalid/cover.jpg",
            "Source switch confirmation rollback cover mismatch"
        )
        try expect(confirmationRolledBackBook?.intro == "Old intro", "Source switch confirmation rollback intro mismatch")
        try expect(confirmationRolledBackBook?.wordCount == "80K", "Source switch confirmation rollback word count mismatch")
        try expect(confirmationRolledBackBook?.latestChapterTitle == "Old Latest", "Source switch confirmation rollback latest chapter mismatch")
        try expect(confirmationRolledBackBook?.updatedAt == "2026-07-03T00:00:00Z", "Source switch confirmation rollback timestamp mismatch")
    }
}

func testBookshelfSourceRestoreResolver() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let book = ShelfBook(
        id: "restore-book",
        title: "Restore Book",
        author: "Restore Author",
        sourceID: "restore-old-source",
        sourceName: "Restore Old Source",
        bookURL: "restore-old-book"
    )
    try repository.saveShelfBook(book)
    let targetChapters = [
        SourceChapter(title: "Restore Chapter", url: "restore-target-chapter", order: 0)
    ]
    let switchResult = SourceSwitchResult(
        candidate: SourceSwitchCandidate(
            sourceID: "restore-target-source",
            sourceName: "Restore Target Source",
            bookName: "Restore Book",
            author: "Restore Author",
            bookURL: "restore-target-book",
            chapters: targetChapters
        ),
        bookTitleScore: 1,
        authorScore: 1,
        chapterMatch: SourceChapterMatch(
            requestedTitle: "Restore Chapter",
            matchedChapter: targetChapters[0],
            score: 1,
            kind: .exact
        ),
        totalScore: 1
    )
    _ = try repository.recordSourceSwitch(
        book: book,
        result: switchResult,
        currentChapter: SourceChapter(
            title: "Restore Chapter",
            url: "restore-old-chapter",
            order: 0,
            baseURL: "restore-old-toc"
        ),
        id: "restore-history",
        switchedAt: "2026-07-05T08:00:00Z"
    )

    let switchedBook = try expectValue(
        try repository.shelfBooks().first { $0.id == "restore-book" },
        "Bookshelf source restore switched book missing"
    )
    try expect(switchedBook.sourceID == "restore-target-source", "Bookshelf source restore setup mismatch")

    let result = try BookshelfSourceRestoreResolver(repository: repository).restoreLatest(book: switchedBook)
    try expect(result.rollbackPlan.bookID == "restore-book", "Bookshelf source restore rollback book mismatch")
    try expect(result.rollbackPlan.restored.sourceID == "restore-old-source", "Bookshelf source restore rollback source mismatch")
    let restoredBook = try expectValue(
        try repository.shelfBooks().first { $0.id == "restore-book" },
        "Bookshelf source restore restored book missing"
    )
    try expect(restoredBook.sourceID == "restore-old-source", "Bookshelf source restore should restore source")
    try expect(restoredBook.bookURL == "restore-old-book", "Bookshelf source restore should restore URL")
    let restoredChapters = try repository.shelfBookChapters(bookID: "restore-book", sourceID: "restore-old-source")
    try expect(
        restoredChapters.map(\.sourceChapter) == [
            SourceChapter(title: "Restore Chapter", url: "restore-old-chapter", order: 0, baseURL: "restore-old-toc")
        ],
        "Bookshelf source restore should keep fallback chapter readable with base URL"
    )
    let latestHistory = try repository.latestSourceSwitchHistory(bookID: "restore-book")
    try expect(latestHistory == nil, "Bookshelf source restore should consume latest history")
    let traceRows = SourceTraceFormatter().rows(from: result.trace)
    try expect(
        traceRows.contains { $0.title == "⇒开始还源:Restore Book" },
        "Bookshelf source restore should trace start"
    )
    try expect(
        traceRows.contains { $0.title == "◇还源历史:restore-history" },
        "Bookshelf source restore should trace consumed history id"
    )
    try expect(
        traceRows.contains { $0.title == "◇还原书源:Restore Old Source" },
        "Bookshelf source restore should trace restored source"
    )
    try expect(
        traceRows.contains { $0.title == "◇还原地址:restore-old-book" },
        "Bookshelf source restore should trace restored book URL"
    )
    try expect(
        traceRows.contains { $0.title == "◇还原目录:历史章节1章" },
        "Bookshelf source restore should trace fallback chapter source"
    )
    try expect(
        traceRows.contains { $0.title == "└还源完成:Restore Book" && $0.state == 1000 },
        "Bookshelf source restore should trace success"
    )

    do {
        _ = try BookshelfSourceRestoreResolver(repository: repository).restoreLatest(book: restoredBook)
        throw SmokeTestError.failed("Bookshelf source restore without history should fail")
    } catch let failure as BookshelfSourceRestoreFailure {
        try expect(failure.error == .noHistory("restore-book"), "Bookshelf source restore failure should expose no-history error")
        let failureRows = SourceTraceFormatter().rows(from: failure.trace)
        try expect(
            failureRows.contains { $0.title == "⇒开始还源:Restore Book" },
            "Bookshelf source restore failure should preserve start trace"
        )
        try expect(
            failureRows.contains { $0.title == "◇还源跳过:Restore Book" && $0.state == -1 },
            "Bookshelf source restore failure should preserve skipped trace"
        )
        try expect(
            failureRows.contains {
                $0.title == "◇还源失败:这本书暂无可还原的换源历史。" && $0.state == -1
            },
            "Bookshelf source restore failure should trace no-history reason"
        )
    }

    let otherBook = ShelfBook(
        id: "restore-other-book",
        title: "Other Restore Book",
        author: "Other Author",
        sourceID: "restore-other-source",
        sourceName: "Restore Other Source",
        bookURL: "restore-other-book-url"
    )
    try repository.saveShelfBook(otherBook)
    let otherTargetChapters = [
        SourceChapter(title: "Other Restore Chapter", url: "restore-other-target-chapter", order: 0)
    ]
    let otherSwitchResult = SourceSwitchResult(
        candidate: SourceSwitchCandidate(
            sourceID: "restore-other-target-source",
            sourceName: "Restore Other Target Source",
            bookName: "Other Restore Book",
            author: "Other Author",
            bookURL: "restore-other-target-book",
            chapters: otherTargetChapters
        ),
        bookTitleScore: 1,
        authorScore: 1,
        chapterMatch: SourceChapterMatch(
            requestedTitle: "Other Restore Chapter",
            matchedChapter: otherTargetChapters[0],
            score: 1,
            kind: .exact
        ),
        totalScore: 1
    )
    let otherHistory = try repository.recordSourceSwitch(
        book: otherBook,
        result: otherSwitchResult,
        currentChapter: SourceChapter(title: "Other Restore Chapter", url: "restore-other-old-chapter", order: 0),
        id: "restore-other-history",
        switchedAt: "2026-07-05T09:00:00Z"
    )
    do {
        _ = try BookshelfSourceRestoreResolver(repository: repository).restore(book: restoredBook, history: otherHistory)
        throw SmokeTestError.failed("Bookshelf source restore should reject history for a different book")
    } catch let failure as BookshelfSourceRestoreFailure {
        try expect(
            failure.error == .historyMismatch(bookID: "restore-book", historyBookID: "restore-other-book"),
            "Bookshelf source restore mismatch failure should expose book ids"
        )
        let mismatchRows = SourceTraceFormatter().rows(from: failure.trace)
        try expect(
            mismatchRows.contains { $0.title == "⇒开始还源:Restore Book" },
            "Bookshelf source restore mismatch should preserve start trace"
        )
        try expect(
            mismatchRows.contains { $0.title == "◇还源跳过:历史不属于当前书籍" && $0.state == -1 },
            "Bookshelf source restore mismatch should trace skipped mismatch"
        )
        try expect(
            mismatchRows.contains { $0.title == "◇当前书籍:restore-book" },
            "Bookshelf source restore mismatch should trace current book id"
        )
        try expect(
            mismatchRows.contains { $0.title == "◇历史书籍:restore-other-book" },
            "Bookshelf source restore mismatch should trace history owner id"
        )
        try expect(
            mismatchRows.contains {
                $0.title == "◇还源失败:换源历史不属于当前书籍。" && $0.state == -1
            },
            "Bookshelf source restore mismatch should trace mismatch reason"
        )
    }
    let restoredBookAfterMismatch = try expectValue(
        try repository.shelfBooks().first { $0.id == "restore-book" },
        "Bookshelf source restore mismatch original book missing"
    )
    try expect(
        restoredBookAfterMismatch.sourceID == "restore-old-source",
        "Bookshelf source restore mismatch should not modify current book"
    )
    let otherBookAfterMismatch = try expectValue(
        try repository.shelfBooks().first { $0.id == "restore-other-book" },
        "Bookshelf source restore mismatch other book missing"
    )
    try expect(
        otherBookAfterMismatch.sourceID == "restore-other-target-source",
        "Bookshelf source restore mismatch should not rollback the history owner"
    )
    let otherHistoryAfterMismatch = try repository.latestSourceSwitchHistory(bookID: "restore-other-book")
    try expect(
        otherHistoryAfterMismatch?.id == "restore-other-history",
        "Bookshelf source restore mismatch should keep the owner's history"
    )
}

func testBookshelfAutoSourceSwitchResolver() throws {
    func autoSwitchSource(id: String, name: String, order: Int, host: String) -> BookSourceEnvelope {
        BookSourceEnvelope(raw: [
            "bookSourceName": .string(name),
            "bookSourceUrl": .string(id),
            "customOrder": .number(Double(order)),
            "enabled": .bool(true),
            "searchUrl": .string("https://\(host).example.invalid/search?q={keyword}"),
            "bookInfoUrl": .string("https://\(host).example.invalid/detail/{bookUrl}"),
            "tocUrl": .string("https://\(host).example.invalid/toc/{bookUrl}?page={pageNo}"),
            "contentUrl": .string("https://\(host).example.invalid/content/{chapterUrl}"),
            "ruleSearch": .object([
                "bookList": .string("$.items[*]"),
                "name": .string("$.title"),
                "author": .string("$.author"),
                "bookUrl": .string("$.url")
            ]),
            "ruleBookInfo": .object([
                "name": .string("$.title"),
                "author": .string("$.author"),
                "kind": .string("$.kind"),
                "lastChapter": .string("$.latest")
            ]),
            "ruleToc": .object([
                "chapterList": .string("$.chapters[*]"),
                "chapterName": .string("$.title"),
                "chapterUrl": .string("$.url")
            ]),
            "ruleContent": .object([
                "content": .string("$.content")
            ])
        ])
    }

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let currentSource = autoSwitchSource(id: "auto-current", name: "Auto Current", order: 0, host: "auto-current")
    let emptySource = autoSwitchSource(id: "auto-empty", name: "Auto Empty", order: 1, host: "auto-empty")
    let goodSource = autoSwitchSource(id: "auto-good", name: "Auto Good", order: 2, host: "auto-good")
    _ = try repository.saveBookSource(currentSource)
    _ = try repository.saveBookSource(emptySource)
    _ = try repository.saveBookSource(goodSource)
    let book = ShelfBook(
        id: "auto-switch-book",
        title: "Auto Book",
        author: "Auto Author",
        sourceID: "auto-current",
        sourceName: "Auto Current",
        bookURL: "old-book",
        kind: "Old Kind",
        latestChapterTitle: "第2章 继续"
    )
    try repository.saveShelfBook(book)
    _ = try repository.saveShelfBookChapters(
        [
            SourceChapter(title: "第1章 开始", url: "old-chapter-1", order: 0),
            SourceChapter(title: "第2章 继续", url: "old-chapter-2", order: 1)
        ],
        bookID: book.id,
        sourceID: "auto-current",
        cachedAt: "2026-07-05T10:00:00Z"
    )
    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string("old-book"),
        "bookUrl": .string("old-book"),
        "name": .string("Auto Book"),
        "author": .string("Auto Author"),
        "durChapterIndex": .number(1),
        "durChapterPos": .number(18),
        "durChapterTitle": .string("第2章 继续"),
        "durChapterTime": .string("2026-07-05T10:05:00Z"),
        "totalChapterNum": .number(2)
    ]))

    var resolver = BookshelfAutoSourceSwitchResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            "https://auto-current.example.invalid/search?q=Auto Book": SourceResponse(bodyString: #"{"items":[]}"#),
            "https://auto-empty.example.invalid/search?q=Auto Book": SourceResponse(bodyString: """
            {"items":[{"title":"Auto Book","author":"Auto Author","url":"empty-book"}]}
            """),
            "https://auto-good.example.invalid/search?q=Auto Book": SourceResponse(bodyString: """
            {"items":[{"title":"Auto Book","author":"Auto Author","url":"good-book"}]}
            """),
            "https://auto-empty.example.invalid/detail/empty-book": SourceResponse(bodyString: """
            {"title":"Auto Book","author":"Auto Author","kind":"Empty Kind","latest":"第2章 继续"}
            """),
            "https://auto-good.example.invalid/detail/good-book": SourceResponse(bodyString: """
            {"title":"Auto Book","author":"Auto Author","kind":"Good Kind","latest":"第2章 继续"}
            """),
            "https://auto-empty.example.invalid/toc/empty-book?page=1": SourceResponse(bodyString: """
            {"chapters":[{"title":"第1章 开始","url":"chapter-1"},{"title":"第2章 继续","url":"chapter-2"}]}
            """),
            "https://auto-good.example.invalid/toc/good-book?page=1": SourceResponse(bodyString: """
            {"chapters":[{"title":"第1章 开始","url":"chapter-1"},{"title":"第2章 继续","url":"chapter-2"}]}
            """),
            "https://auto-empty.example.invalid/content/chapter-2": SourceResponse(bodyString: #"{"content":""}"#),
            "https://auto-good.example.invalid/content/chapter-2": SourceResponse(bodyString: #"{"content":"Readable chapter from good source."}"#)
        ])
    )
    let result = try expectValue(
        try resolver.switchSourceIfReadable(
            book: book,
            historyID: "auto-switch-history",
            switchedAt: "2026-07-05T10:10:00Z"
        ),
        "Bookshelf auto source switch should find a readable source; requests=\(resolver.pipeline.transport.capturedRequests.map(\.url))"
    )

    try expect(result.book.sourceID == "auto-good", "Bookshelf auto source switch book source mismatch")
    try expect(result.history.from.sourceID == "auto-current", "Bookshelf auto source switch history from mismatch")
    try expect(result.history.to.sourceID == "auto-good", "Bookshelf auto source switch history to mismatch")
    try expect(result.chapter.title == "第2章 继续", "Bookshelf auto source switch chapter mismatch")
    try expect(result.content.text == "Readable chapter from good source.", "Bookshelf auto source switch content mismatch")
    try expect(result.cachedChapter.sourceID == "auto-good", "Bookshelf auto source switch cached source mismatch")
    let storedBook = try repository.shelfBooks().first { $0.id == book.id }
    try expect(storedBook?.sourceID == "auto-good", "Bookshelf auto source switch should persist shelf source")
    try expect(storedBook?.bookURL == "good-book", "Bookshelf auto source switch should persist shelf book URL")
    let cached = try repository.cachedChapters(bookID: book.id)
    try expect(cached.contains { $0.sourceID == "auto-good" && $0.text == "Readable chapter from good source." }, "Bookshelf auto source switch should cache readable chapter")
    let migratedProgress = try repository.readerProgressRecords().first { $0.id == "good-book" }
    try expect(migratedProgress?.chapterIndex == 1, "Bookshelf auto source switch should migrate progress")
    let autoRequests = resolver.pipeline.transport.capturedRequests.map(\.url)
    try expect(
        autoRequests.contains("https://auto-empty.example.invalid/content/chapter-2")
            && autoRequests.contains("https://auto-good.example.invalid/content/chapter-2"),
        "Bookshelf auto source switch should validate content before switching"
    )
    let autoTraceRows = SourceTraceFormatter().rows(from: result.trace)
    try expect(
        autoTraceRows.contains { $0.sourceID == "auto-empty" && $0.title.contains("emptyContent") && $0.isError },
        "Bookshelf auto source switch should trace unreadable candidate failure"
    )
    try expect(
        autoTraceRows.contains { $0.sourceID == "auto-good" && $0.title == "└自动换源完成:Auto Book" && $0.state == 1000 },
        "Bookshelf auto source switch should trace successful switch"
    )

    let rollbackPlan = try repository.rollbackSourceSwitch(result.history)
    let rolledBackBook = try repository.shelfBooks().first { $0.id == book.id }
    try expect(rollbackPlan.restored.sourceID == "auto-current", "Bookshelf auto source switch rollback plan mismatch")
    try expect(rolledBackBook?.sourceID == "auto-current", "Bookshelf auto source switch rollback source mismatch")
    try expect(rolledBackBook?.bookURL == "old-book", "Bookshelf auto source switch rollback URL mismatch")

    let disabledPath = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: disabledPath) }
    let disabledRepository = try CompatibilityRepository(queue: CompatibilityDatabase(path: disabledPath).openQueue())
    _ = try disabledRepository.saveBookSource(goodSource)
    try disabledRepository.saveShelfBook(book)
    _ = try disabledRepository.saveAppSettings(AppSettingsEnvelope(raw: [
        "id": .string("default"),
        "name": .string("Disable Auto Source Switch"),
        "autoChangeSource": .bool(false)
    ]))
    var disabledResolver = BookshelfAutoSourceSwitchResolver(
        repository: disabledRepository,
        transport: MockSourceTransport(responses: [
            "https://auto-good.example.invalid/search?q=Auto Book": SourceResponse(bodyString: """
            {"items":[{"title":"Auto Book","author":"Auto Author","url":"good-book"}]}
            """)
        ])
    )
    let disabledResult = try disabledResolver.switchSourceIfReadable(book: book)
    try expect(disabledResult == nil, "Bookshelf auto source switch should obey disabled setting")
    try expect(disabledResolver.pipeline.transport.capturedRequests.isEmpty, "Disabled auto source switch should not send requests")
    let disabledStoredBook = try disabledRepository.shelfBooks().first { $0.id == book.id }
    try expect(
        disabledStoredBook?.sourceID == "auto-current",
        "Disabled auto source switch should leave shelf book unchanged"
    )
}

func testBookshelfBatchSourceSwitchResolver() throws {
    func batchSource(id: String, name: String, host: String, searchTOCRule: String? = nil) -> BookSourceEnvelope {
        var ruleSearch: [String: JSONValue] = [
            "bookList": .string("$.items[*]"),
            "name": .string("$.title"),
            "author": .string("$.author"),
            "bookUrl": .string("$.url")
        ]
        if let searchTOCRule {
            ruleSearch["tocUrl"] = .string(searchTOCRule)
        }
        return BookSourceEnvelope(raw: [
            "bookSourceName": .string(name),
            "bookSourceUrl": .string(id),
            "enabled": .bool(true),
            "searchUrl": .string("https://\(host).example.invalid/search?q={keyword}"),
            "bookInfoUrl": .string("https://\(host).example.invalid/detail/{bookUrl}"),
            "tocUrl": .string("https://\(host).example.invalid/toc/{bookUrl}"),
            "ruleSearch": .object(ruleSearch),
            "ruleBookInfo": .object([
                "name": .string("$.title"),
                "author": .string("$.author"),
                "kind": .string("$.kind"),
                "lastChapter": .string("$.latest")
            ]),
            "ruleToc": .object([
                "chapterList": .string("$.chapters[*]"),
                "chapterName": .string("$.title"),
                "chapterUrl": .string("$.url")
            ])
        ])
    }

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    _ = try repository.saveBookSource(batchSource(id: "old-source", name: "Old Source", host: "batch-old"))
    _ = try repository.saveBookSource(batchSource(id: "batch-target", name: "Batch Target", host: "batch-target"))
    _ = try repository.saveBookSource(batchSource(id: "batch-bad-detail", name: "Batch Bad Detail", host: "batch-bad-detail"))
    _ = try repository.saveBookSource(batchSource(
        id: "batch-direct-toc",
        name: "Batch Direct TOC",
        host: "batch-direct-toc",
        searchTOCRule: "$.toc"
    ))
    _ = try repository.saveAppSettings(AppSettingsEnvelope(raw: [
        "id": .string("default"),
        "name": .string("Default"),
        "batchChangeSourceDelay": .number(2)
    ]))

    let switchBook = ShelfBook(
        id: "batch-switch-book",
        title: "Batch Book",
        author: "Batch Author",
        sourceID: "old-source",
        sourceName: "Old Source",
        bookURL: "old-book",
        groupID: "batch-group",
        customTag: "KeepTag",
        isPinned: true,
        customOrder: 9,
        latestChapterTitle: "第2章 继续"
    )
    let sameSourceBook = ShelfBook(
        id: "batch-same-source-book",
        title: "Already Target",
        author: "Batch Author",
        sourceID: "batch-target",
        sourceName: "Batch Target",
        bookURL: "already-target"
    )
    let localBook = ShelfBook(
        id: "batch-local-book",
        title: "Local Book",
        sourceID: "loc_book",
        bookURL: "local://book"
    )
    let missingBook = ShelfBook(
        id: "batch-missing-book",
        title: "Missing Batch Book",
        author: "Batch Author",
        sourceID: "old-source",
        sourceName: "Old Source",
        bookURL: "missing-old-book"
    )
    let badDetailBook = ShelfBook(
        id: "batch-bad-detail-book",
        title: "Bad Detail Batch Book",
        author: "Batch Author",
        sourceID: "old-source",
        sourceName: "Old Source",
        bookURL: "bad-detail-old-book"
    )
    let directTOCBook = ShelfBook(
        id: "batch-direct-toc-book",
        title: "Direct TOC Batch Book",
        author: "Batch Author",
        sourceID: "old-source",
        sourceName: "Old Source",
        bookURL: "direct-toc-old-book"
    )
    try repository.saveShelfBooks([switchBook, sameSourceBook, localBook, missingBook, badDetailBook, directTOCBook])
    _ = try repository.saveShelfBookChapters(
        [
            SourceChapter(title: "第1章 开始", url: "old-chapter-1", order: 0),
            SourceChapter(title: "第2章 继续", url: "old-chapter-2", order: 1)
        ],
        bookID: switchBook.id,
        sourceID: "old-source",
        cachedAt: "2026-07-05T11:00:00Z"
    )
    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string("old-book"),
        "bookUrl": .string("old-book"),
        "name": .string("Batch Book"),
        "author": .string("Batch Author"),
        "durChapterIndex": .number(1),
        "durChapterPos": .number(21),
        "durChapterTitle": .string("第2章 继续"),
        "durChapterTime": .string("2026-07-05T11:05:00Z"),
        "totalChapterNum": .number(2)
    ]))

    var resolver = BookshelfBatchSourceSwitchResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            "https://batch-target.example.invalid/search?q=Batch Book": SourceResponse(bodyString: """
            {"items":[
              {"title":"Batch Book","author":"Wrong Author","url":"wrong-book"},
              {"title":"Batch Book","author":"Batch Author","url":"target-book"}
            ]}
            """),
            "https://batch-target.example.invalid/detail/target-book": SourceResponse(bodyString: """
            {"title":"Batch Book","author":"Batch Author","kind":"Target Kind","latest":"第2章 继续"}
            """),
            "https://batch-target.example.invalid/toc/target-book": SourceResponse(bodyString: """
            {"chapters":[
              {"title":"第1章 开始","url":"target-chapter-1"},
              {"title":"第2章 继续","url":"target-chapter-2"}
            ]}
            """),
            "https://batch-target.example.invalid/search?q=Missing Batch Book": SourceResponse(bodyString: #"{"items":[]}"#)
        ])
    )
    let result = try resolver.switchBooks(
        [switchBook, sameSourceBook, localBook, missingBook],
        to: "batch-target",
        switchedAt: "2026-07-05T11:10:00Z"
    )

    try expect(result.switchedBooks.map(\.id) == ["batch-switch-book"], "Batch source switch should switch only matching books")
    try expect(
        Set(result.skippedBookIDs) == Set(["batch-same-source-book", "batch-local-book"]),
        "Batch source switch skipped book ids mismatch"
    )
    try expect(
        result.delayPlans == [
            BookshelfBatchSourceSwitchDelayPlan(
                bookID: "batch-missing-book",
                title: "Missing Batch Book",
                sequence: 2,
                delaySeconds: 2
            )
        ],
        "Batch source switch delay plan mismatch"
    )
    try expect(result.failures.map(\.bookID) == ["batch-missing-book"], "Batch source switch failure ids mismatch")
    try expect(result.histories.count == 1, "Batch source switch should record one history")
    let switchedBook = try expectValue(
        try repository.shelfBooks().first { $0.id == switchBook.id },
        "Batch source switch stored book missing"
    )
    try expect(switchedBook.sourceID == "batch-target", "Batch source switch should update source")
    try expect(switchedBook.bookURL == "target-book", "Batch source switch should update book URL")
    try expect(switchedBook.kind == "Target Kind", "Batch source switch should merge detail info")
    try expect(switchedBook.customTag == "KeepTag", "Batch source switch should preserve custom metadata")
    try expect(switchedBook.isPinned, "Batch source switch should preserve pinned state")
    try expect(switchedBook.customOrder == 9, "Batch source switch should preserve custom order")
    try expect(switchedBook.groupID == switchBook.groupID, "Batch source switch should preserve bookshelf group")
    let targetChapters = try repository.shelfBookChapters(bookID: switchBook.id, sourceID: "batch-target")
    try expect(
        targetChapters.map(\.chapterURL) == ["target-chapter-1", "target-chapter-2"],
        "Batch source switch should persist target TOC"
    )
    let migratedProgress = try expectValue(
        try repository.readerProgressRecords().first { $0.id == "target-book" },
        "Batch source switch migrated progress missing"
    )
    try expect(migratedProgress.chapterIndex == 1, "Batch source switch should migrate chapter index")
    try expect(migratedProgress.chapterPosition == 21, "Batch source switch should migrate chapter position")
    let traceRows = SourceTraceFormatter().rows(from: result.trace)
    try expect(
        traceRows.contains { $0.title == "└批量换源完成:Batch Book" && $0.state == 1000 },
        "Batch source switch should trace success"
    )
    try expect(
        traceRows.contains { $0.title == "◇批量换源跳过:Already Target，目标书源相同" },
        "Batch source switch should trace same-source skip reason"
    )
    try expect(
        traceRows.contains { $0.title == "◇批量换源跳过:Local Book，本地书籍" },
        "Batch source switch should trace local-book skip reason"
    )
    try expect(
        traceRows.contains { $0.title == "◇批量换源延迟:2秒 Missing Batch Book" && $0.elapsedText == "[00:02.000]" },
        "Batch source switch should trace configured delay"
    )
    try expect(
        traceRows.contains { $0.title.contains("批量换源失败") && $0.isError },
        "Batch source switch should trace failures"
    )

    var badDetailResolver = BookshelfBatchSourceSwitchResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            "https://batch-bad-detail.example.invalid/search?q=Bad Detail Batch Book": SourceResponse(bodyString: """
            {"items":[
              {"title":"Bad Detail Batch Book","author":"Batch Author","url":"bad-detail-target"}
            ]}
            """),
            "https://batch-bad-detail.example.invalid/toc/bad-detail-target": SourceResponse(bodyString: """
            {"chapters":[{"title":"第1章 旧逻辑会误用目录","url":"bad-detail-chapter"}]}
            """)
        ])
    )
    let badDetailResult = try badDetailResolver.switchBooks(
        [badDetailBook],
        to: "batch-bad-detail",
        switchedAt: "2026-07-05T11:20:00Z"
    )
    try expect(badDetailResult.switchedBooks.isEmpty, "Batch source switch should fail when required detail page fails")
    try expect(badDetailResult.failures.map(\.bookID) == ["batch-bad-detail-book"], "Batch source switch bad detail failure mismatch")
    try expect(
        badDetailResolver.pipeline.transport.capturedRequests.map(\.url) == [
            "https://batch-bad-detail.example.invalid/search?q=Bad Detail Batch Book",
            "https://batch-bad-detail.example.invalid/detail/bad-detail-target"
        ],
        "Batch source switch should not continue to TOC after required detail failure"
    )

    var directTOCResolver = BookshelfBatchSourceSwitchResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            "https://batch-direct-toc.example.invalid/search?q=Direct TOC Batch Book": SourceResponse(bodyString: """
            {"items":[
              {
                "title":"Direct TOC Batch Book",
                "author":"Batch Author",
                "url":"direct-toc-target",
                "toc":"https://batch-direct-toc.example.invalid/toc/direct-toc-target"
              }
            ]}
            """),
            "https://batch-direct-toc.example.invalid/toc/direct-toc-target": SourceResponse(bodyString: """
            {"chapters":[{"title":"第1章 直接目录","url":"direct-toc-chapter"}]}
            """)
        ])
    )
    let directTOCResult = try directTOCResolver.switchBooks(
        [directTOCBook],
        to: "batch-direct-toc",
        switchedAt: "2026-07-05T11:25:00Z"
    )
    try expect(directTOCResult.switchedBooks.map(\.id) == ["batch-direct-toc-book"], "Batch source switch should use search toc URL")
    try expect(
        directTOCResolver.pipeline.transport.capturedRequests.map(\.url) == [
            "https://batch-direct-toc.example.invalid/search?q=Direct TOC Batch Book",
            "https://batch-direct-toc.example.invalid/toc/direct-toc-target"
        ],
        "Batch source switch should skip detail when search result already has toc URL"
    )

    let rollbackPlan = try repository.rollbackSourceSwitch(result.histories[0])
    let rolledBackBook = try repository.shelfBooks().first { $0.id == switchBook.id }
    try expect(rollbackPlan.restored.sourceID == "old-source", "Batch source switch rollback plan mismatch")
    try expect(rolledBackBook?.sourceID == "old-source", "Batch source switch rollback source mismatch")
    try expect(rolledBackBook?.bookURL == "old-book", "Batch source switch rollback URL mismatch")
    try expect(rolledBackBook?.groupID == switchBook.groupID, "Batch source switch rollback should preserve bookshelf group")
}

func testBookshelfManagementBatchSourceSwitchViewModel() throws {
    try MainActor.assumeIsolated {
        func batchSource(
            id: String,
            name: String,
            host: String,
            enabled: Bool = true,
            customOrder: Double
        ) -> BookSourceEnvelope {
            BookSourceEnvelope(raw: [
                "bookSourceName": .string(name),
                "bookSourceUrl": .string(id),
                "enabled": .bool(enabled),
                "customOrder": .number(customOrder),
                "searchUrl": .string("https://\(host).example.invalid/search?q={keyword}"),
                "bookInfoUrl": .string("https://\(host).example.invalid/detail/{bookUrl}"),
                "tocUrl": .string("https://\(host).example.invalid/toc/{bookUrl}"),
                "ruleSearch": .object([
                    "bookList": .string("$.items[*]"),
                    "name": .string("$.title"),
                    "author": .string("$.author"),
                    "bookUrl": .string("$.url")
                ]),
                "ruleBookInfo": .object([
                    "name": .string("$.title"),
                    "author": .string("$.author"),
                    "kind": .string("$.kind"),
                    "lastChapter": .string("$.latest")
                ]),
                "ruleToc": .object([
                    "chapterList": .string("$.chapters[*]"),
                    "chapterName": .string("$.title"),
                    "chapterUrl": .string("$.url")
                ])
            ])
        }

        let path = temporaryDatabasePath()
        defer { removeTemporaryDatabase(path: path) }
        let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
        _ = try repository.saveBookSource(batchSource(
            id: "management-old-source",
            name: "Management Old Source",
            host: "management-old",
            customOrder: 5
        ))
        _ = try repository.saveBookSource(batchSource(
            id: "management-target-source",
            name: "Management Target Source",
            host: "management-target",
            customOrder: 1
        ))
        _ = try repository.saveBookSource(batchSource(
            id: "management-disabled-source",
            name: "Management Disabled Source",
            host: "management-disabled",
            enabled: false,
            customOrder: 0
        ))

        let switchBook = ShelfBook(
            id: "management-switch-book",
            title: "Management Switch Book",
            author: "Management Author",
            sourceID: "management-old-source",
            sourceName: "Management Old Source",
            bookURL: "management-old-book",
            customTag: "Keep UI Tag",
            latestChapterTitle: "第2章 继续"
        )
        let sameSourceBook = ShelfBook(
            id: "management-same-source-book",
            title: "Management Same Source",
            author: "Management Author",
            sourceID: "management-target-source",
            sourceName: "Management Target Source",
            bookURL: "management-same-book"
        )
        let localBook = ShelfBook(
            id: "management-local-book",
            title: "Management Local Book",
            sourceID: "loc_book",
            bookURL: "local://management"
        )
        try repository.saveShelfBooks([switchBook, sameSourceBook, localBook])
        _ = try repository.saveShelfBookChapters(
            [
                SourceChapter(title: "第1章 开始", url: "management-old-chapter-1", order: 0),
                SourceChapter(title: "第2章 继续", url: "management-old-chapter-2", order: 1)
            ],
            bookID: switchBook.id,
            sourceID: "management-old-source",
            cachedAt: "2026-07-05T12:00:00Z"
        )
        _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
            "id": .string("management-old-book"),
            "bookUrl": .string("management-old-book"),
            "name": .string("Management Switch Book"),
            "author": .string("Management Author"),
            "durChapterIndex": .number(1),
            "durChapterPos": .number(18),
            "durChapterTitle": .string("第2章 继续")
        ]))

        let viewModel = BookshelfManagementViewModel(repository: repository)
        try viewModel.load()
        try expect(
            viewModel.batchSourceSwitchDelaySeconds == 0,
            "Bookshelf management batch source switch delay should default to zero"
        )
        try viewModel.saveBatchSourceSwitchDelaySeconds(2)
        try expect(
            viewModel.batchSourceSwitchDelaySeconds == 2,
            "Bookshelf management batch source switch delay should update view model state"
        )
        let storedBatchDelay = try repository.sourceSwitchBatchDelaySeconds()
        try expect(
            storedBatchDelay == 2,
            "Bookshelf management batch source switch delay should persist"
        )
        let storedDelaySettings = try expectValue(
            try repository.appSettings(),
            "Bookshelf management batch source switch delay settings missing"
        )
        try expect(
            storedDelaySettings.raw["batchChangeSourceDelay"] == .number(2),
            "Bookshelf management batch source switch delay should persist Android key"
        )
        try expect(
            storedDelaySettings.raw["sourceSwitch"]?.objectValue?["batchChangeSourceDelay"] == .number(2),
            "Bookshelf management batch source switch delay should persist Android nested key"
        )
        try viewModel.saveBatchSourceSwitchDelaySeconds(10_000)
        try expect(
            viewModel.batchSourceSwitchDelaySeconds == 9_999,
            "Bookshelf management batch source switch delay should clamp to picker max"
        )
        try expect(
            viewModel.enabledSourceOptions.map(\.id) == [
                "management-target-source",
                "management-old-source"
            ],
            "Bookshelf management source picker should list enabled sources by custom order"
        )
        try expect(
            viewModel.sourceOptions.first { $0.id == "management-disabled-source" }?.isEnabled == false,
            "Bookshelf management source picker should preserve disabled source state"
        )

        do {
            _ = try viewModel.switchBooks(
                ids: [],
                to: "management-target-source",
                transport: MockSourceTransport(responses: [:])
            )
            throw SmokeTestError.failed("Bookshelf management batch source switch should require selected books")
        } catch BookshelfManagementError.noBooksSelected {
        }

        let result = try viewModel.switchBooks(
            ids: [switchBook.id, sameSourceBook.id, localBook.id],
            to: "management-target-source",
            transport: MockSourceTransport(responses: [
                "https://management-target.example.invalid/search?q=Management Switch Book": SourceResponse(bodyString: """
                {"items":[
                  {"title":"Management Switch Book","author":"Wrong Author","url":"wrong-management-book"},
                  {"title":"Management Switch Book","author":"Management Author","url":"management-target-book"}
                ]}
                """),
                "https://management-target.example.invalid/detail/management-target-book": SourceResponse(bodyString: """
                {"title":"Management Switch Book","author":"Management Author","kind":"Management Kind","latest":"第2章 继续"}
                """),
                "https://management-target.example.invalid/toc/management-target-book": SourceResponse(bodyString: """
                {"chapters":[
                  {"title":"第1章 开始","url":"management-target-chapter-1"},
                  {"title":"第2章 继续","url":"management-target-chapter-2"}
                ]}
                """)
            ])
        )

        try expect(
            result.switchedBooks.map(\.id) == ["management-switch-book"],
            "Bookshelf management batch source switch should switch matching books"
        )
        try expect(
            Set(result.skippedBookIDs) == Set(["management-same-source-book", "management-local-book"]),
            "Bookshelf management batch source switch skipped ids mismatch"
        )
        try expect(result.failures.isEmpty, "Bookshelf management batch source switch should not report failures")
        try expect(
            viewModel.lastBatchSourceSwitchSummary == BookshelfBatchSourceSwitchSummary(
                targetSourceID: "management-target-source",
                targetSourceName: "Management Target Source",
                switchedCount: 1,
                skippedCount: 2,
                failureCount: 0
            ),
            "Bookshelf management batch source switch summary mismatch"
        )
        try expect(
            viewModel.books.first { $0.id == switchBook.id }?.sourceID == "management-target-source",
            "Bookshelf management batch source switch should reload visible books"
        )
        let storedBook = try expectValue(
            try repository.shelfBooks().first { $0.id == switchBook.id },
            "Bookshelf management switched book missing"
        )
        try expect(storedBook.bookURL == "management-target-book", "Bookshelf management batch source switch URL mismatch")
        try expect(storedBook.kind == "Management Kind", "Bookshelf management batch source switch detail mismatch")
        try expect(storedBook.customTag == "Keep UI Tag", "Bookshelf management batch source switch should preserve custom tag")
        let migratedProgress = try expectValue(
            try repository.readerProgressRecords().first { $0.id == "management-target-book" },
            "Bookshelf management batch source switch migrated progress missing"
        )
        try expect(migratedProgress.chapterIndex == 1, "Bookshelf management batch source switch progress chapter mismatch")
        let traceRows = SourceTraceFormatter().rows(from: result.trace)
        try expect(
            traceRows.contains { $0.title == "└批量换源完成:Management Switch Book" && $0.state == 1000 },
            "Bookshelf management batch source switch should expose trace rows"
        )
        let restoreResult = try viewModel.restoreBooks(ids: [switchBook.id, sameSourceBook.id, localBook.id])
        try expect(
            restoreResult.rollbackPlans.map(\.bookID) == ["management-switch-book"],
            "Bookshelf management batch restore should restore matching books"
        )
        try expect(
            Set(restoreResult.skippedBookIDs) == Set(["management-same-source-book", "management-local-book"]),
            "Bookshelf management batch restore skipped ids mismatch"
        )
        try expect(restoreResult.failures.isEmpty, "Bookshelf management batch restore should not report failures")
        try expect(
            viewModel.lastBatchSourceRestoreSummary == BookshelfBatchSourceRestoreSummary(
                restoredCount: 1,
                skippedCount: 2,
                failureCount: 0
            ),
            "Bookshelf management batch restore summary mismatch"
        )
        let restoredBook = try expectValue(
            try repository.shelfBooks().first { $0.id == switchBook.id },
            "Bookshelf management restored book missing"
        )
        try expect(restoredBook.sourceID == "management-old-source", "Bookshelf management batch restore source mismatch")
        try expect(restoredBook.bookURL == "management-old-book", "Bookshelf management batch restore URL mismatch")
        let restoredHistory = try repository.latestSourceSwitchHistory(bookID: switchBook.id)
        try expect(
            restoredHistory == nil,
            "Bookshelf management batch restore should consume latest switch history"
        )
        let restoreTraceRows = SourceTraceFormatter().rows(from: restoreResult.trace)
        try expect(
            restoreTraceRows.contains { $0.title == "└批量还源完成:Management Switch Book" && $0.state == 1000 },
            "Bookshelf management batch restore should expose trace rows"
        )
        try expect(
            restoreTraceRows.contains { $0.title == "◇还原书源:Management Old Source" },
            "Bookshelf management batch restore should include per-book restored source trace"
        )
        try expect(
            restoreTraceRows.contains { $0.title == "◇还原地址:management-old-book" },
            "Bookshelf management batch restore should include per-book restored URL trace"
        )
        try expect(
            restoreTraceRows.contains { $0.title == "◇还原目录:缓存2章" },
            "Bookshelf management batch restore should trace cached TOC reuse"
        )
        _ = BookshelfManagementView(
            viewModel: viewModel,
            onSourceTrace: { _, _ in }
        )
    }
}

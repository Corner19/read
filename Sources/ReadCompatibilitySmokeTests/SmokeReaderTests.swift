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

func readerAdvancedGoldenSummary(input: JSONValue) throws -> JSONValue {
    guard
        let object = input.objectValue,
        let render = object["render"]?.objectValue,
        let interactions = object["interactions"]?.objectValue,
        let dictionary = object["dictionary"]?.objectValue
    else {
        throw SmokeTestError.failed("Invalid reader advanced golden fixture input")
    }

    let document = ReaderTextDocument(
        bookTitle: render["bookTitle"]?.stringValue,
        chapterTitle: render["chapterTitle"]?.stringValue,
        content: SourceChapterContent(
            text: render["text"]?.stringValue ?? "",
            imageURLs: render["imageURLs"]?.arrayValue?.compactMap(\.stringValue) ?? []
        )
    )
    let options = ReaderRenderOptions(
        charactersPerLine: Int(render["charactersPerLine"]?.numberValue ?? 24),
        linesPerPage: Int(render["linesPerPage"]?.numberValue ?? 18)
    )
    let rendered = ReaderTextRenderer().render(document: document, options: options)
    let snapshot = rendered.positionSnapshot(
        chapterIndex: Int(render["chapterIndex"]?.numberValue ?? 0),
        pageIndex: Int(render["snapshotPageIndex"]?.numberValue ?? 0),
        bookAuthor: render["bookAuthor"]?.stringValue,
        readAt: render["readAt"]?.stringValue
    )
    let progress = ReaderProgressEnvelope(snapshot: snapshot, bookURL: render["bookURL"]?.stringValue)

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    _ = try repository.saveReaderProgress(progress)
    let storedProgress = try repository.readerProgressRecords(
        bookTitle: snapshot.bookTitle,
        author: snapshot.bookAuthor
    )

    let viewModelSummary = try readerViewModelGoldenSummary(document: document, options: options)
    let dictionarySummary = try dictionaryLookupGoldenSummary(dictionary, repository: repository)

    return .object([
        "render": .object([
            "bookTitle": rendered.bookTitle.map(JSONValue.string) ?? .null,
            "chapterTitle": rendered.chapterTitle.map(JSONValue.string) ?? .null,
            "contentKind": .string(rendered.contentKind.rawValue),
            "imageURLs": .array(rendered.imageURLs.map { .string($0) }),
            "pageCount": .number(Double(rendered.pages.count)),
            "pages": .array(rendered.pages.map(readerPageGoldenSummary)),
            "snapshot": readerPositionSnapshotGoldenSummary(snapshot),
            "progressEnvelope": readerProgressGoldenSummary(progress),
            "storedProgressCount": .number(Double(storedProgress.count)),
            "storedProgressPositions": .array(storedProgress.map { .number(Double($0.chapterPosition)) })
        ]),
        "interactions": readerInteractionsGoldenSummary(interactions),
        "viewModel": viewModelSummary,
        "dictionary": dictionarySummary
    ])
}

func readerPageGoldenSummary(_ page: ReaderPage) -> JSONValue {
    .object([
        "index": .number(Double(page.index)),
        "chapterTitle": page.chapterTitle.map(JSONValue.string) ?? .null,
        "text": .string(page.text),
        "lines": .array(page.lines.map { .string($0.text) }),
        "progress": .number(page.progress),
        "startCharacterOffset": .number(Double(page.startCharacterOffset)),
        "endCharacterOffset": .number(Double(page.endCharacterOffset))
    ])
}

func readerPositionSnapshotGoldenSummary(_ snapshot: ReaderPositionSnapshot) -> JSONValue {
    .object([
        "bookTitle": snapshot.bookTitle.map(JSONValue.string) ?? .null,
        "bookAuthor": snapshot.bookAuthor.map(JSONValue.string) ?? .null,
        "chapterTitle": snapshot.chapterTitle.map(JSONValue.string) ?? .null,
        "chapterIndex": .number(Double(snapshot.chapterIndex)),
        "pageIndex": .number(Double(snapshot.pageIndex)),
        "pageCount": .number(Double(snapshot.pageCount)),
        "chapterPosition": .number(Double(snapshot.chapterPosition)),
        "progress": .number(snapshot.progress),
        "readAt": snapshot.readAt.map(JSONValue.string) ?? .null
    ])
}

func readerProgressGoldenSummary(_ progress: ReaderProgressEnvelope) -> JSONValue {
    .object([
        "id": .string(progress.id),
        "bookTitle": progress.bookTitle.map(JSONValue.string) ?? .null,
        "bookAuthor": progress.bookAuthor.map(JSONValue.string) ?? .null,
        "chapterTitle": progress.chapterTitle.map(JSONValue.string) ?? .null,
        "chapterIndex": .number(Double(progress.chapterIndex)),
        "chapterPosition": .number(Double(progress.chapterPosition)),
        "pageIndex": .number(Double(progress.pageIndex)),
        "pageCount": .number(Double(progress.pageCount)),
        "progress": progress.progress.map { .number($0) } ?? .null,
        "readAt": progress.readAt.map(JSONValue.string) ?? .null
    ])
}

func readerInteractionsGoldenSummary(_ input: [String: JSONValue]) -> JSONValue {
    let mapper = ReaderInteractionMapper()
    let tapResults = (input["taps"]?.arrayValue ?? []).map { value -> JSONValue in
        let tap = value.objectValue ?? [:]
        let mode = ReaderPresentationMode(rawValue: tap["mode"]?.stringValue ?? "") ?? .paged
        let action = mapper.action(
            for: ReaderTapPoint(
                x: tap["x"]?.numberValue ?? 0,
                y: tap["y"]?.numberValue ?? 0,
                width: tap["width"]?.numberValue ?? 1,
                height: tap["height"]?.numberValue ?? 1
            ),
            mode: mode
        )
        return .object([
            "label": tap["label"] ?? .null,
            "action": .string(action.rawValue)
        ])
    }
    let swipeResults = (input["swipes"]?.arrayValue ?? []).map { value -> JSONValue in
        let swipe = value.objectValue ?? [:]
        let mode = ReaderPresentationMode(rawValue: swipe["mode"]?.stringValue ?? "") ?? .paged
        let action = mapper.actionForSwipe(
            deltaX: swipe["deltaX"]?.numberValue ?? 0,
            deltaY: swipe["deltaY"]?.numberValue ?? 0,
            mode: mode
        )
        return .object([
            "label": swipe["label"] ?? .null,
            "action": .string(action.rawValue)
        ])
    }

    var state = ReaderPagingState(pageIndex: 0, pageCount: Int(input["pageCount"]?.numberValue ?? 1))
    for value in input["stateActions"]?.arrayValue ?? [] {
        if let actionName = value.stringValue, let action = ReaderNavigationAction(rawValue: actionName) {
            state.apply(action)
        }
    }

    return .object([
        "taps": .array(tapResults),
        "swipes": .array(swipeResults),
        "state": .object([
            "pageIndex": .number(Double(state.pageIndex)),
            "pageCount": .number(Double(state.pageCount)),
            "isControlsVisible": .bool(state.isControlsVisible)
        ])
    ])
}

func readerViewModelGoldenSummary(document: ReaderTextDocument, options: ReaderRenderOptions) throws -> JSONValue {
    try MainActor.assumeIsolated { () throws -> JSONValue in
        let viewModel = TextReaderViewModel(document: document, options: options)
        let initialText = viewModel.currentPage.text
        viewModel.handleTap(x: 90, y: 50, width: 100, height: 100)
        let afterTapNext = viewModel.pagingState.pageIndex
        viewModel.handleTap(x: 50, y: 50, width: 100, height: 100)
        let controlsVisible = viewModel.pagingState.isControlsVisible
        viewModel.handleSwipe(deltaX: 40, deltaY: 0)
        let afterSwipePrevious = viewModel.pagingState.pageIndex
        _ = TextReaderView(viewModel: viewModel)

        return .object([
            "initialPageText": .string(initialText),
            "afterTapNextPageIndex": .number(Double(afterTapNext)),
            "controlsVisibleAfterCenterTap": .bool(controlsVisible),
            "afterSwipePreviousPageIndex": .number(Double(afterSwipePrevious)),
            "pageCount": .number(Double(viewModel.pagingState.pageCount))
        ])
    }
}

func dictionaryLookupGoldenSummary(
    _ input: [String: JSONValue],
    repository: CompatibilityRepository
) throws -> JSONValue {
    let rule = DictionaryRuleEnvelope(raw: try requiredObject(input["rule"], "Reader advanced fixture missing dictionary rule"))
    _ = try repository.saveDictionaryRule(rule)
    let storedRules = try repository.dictionaryRules()
    let enabledRules = try repository.dictionaryRules(enabledOnly: true)
    let word = input["word"]?.stringValue ?? ""
    let page = Int(input["page"]?.numberValue ?? 1)
    let request = try DictionaryLookupRequestBuilder().request(rule: rule, word: word, page: page)
    let response = try expectValue(input["response"], "Reader advanced fixture missing dictionary response")
    let result = try DictionaryLookupResultRenderer().result(rule: rule, word: word, response: response)
    let dataResult = try DictionaryLookupResultRenderer().result(
        rule: rule,
        word: word,
        responseData: try RoundTrip.encodeValue(response)
    )

    return .object([
        "storedRuleCount": .number(Double(storedRules.count)),
        "enabledRuleCount": .number(Double(enabledRules.count)),
        "storedRule": storedRules.first.map(dictionaryRuleGoldenSummary) ?? .null,
        "request": sourceRequestGoldenSummary(request),
        "result": dictionaryLookupResultGoldenSummary(result),
        "dataResultFirstValue": dataResult.firstValue.map(JSONValue.string) ?? .null
    ])
}

func dictionaryRuleGoldenSummary(_ rule: DictionaryRuleEnvelope) -> JSONValue {
    .object([
        "id": .string(rule.id),
        "name": rule.name.map(JSONValue.string) ?? .null,
        "urlRule": rule.urlRule.map(JSONValue.string) ?? .null,
        "showRule": rule.showRule.map(JSONValue.string) ?? .null,
        "method": .string(rule.requestMethod),
        "body": rule.requestBody.map(JSONValue.string) ?? .null,
        "charset": .string(rule.charset),
        "sortNumber": .number(Double(rule.sortNumber)),
        "enabled": .bool(rule.isEnabled),
        "unknownCompatibilityField": rule.raw["unknownCompatibilityField"] ?? .null
    ])
}

func dictionaryLookupResultGoldenSummary(_ result: DictionaryLookupResult) -> JSONValue {
    .object([
        "ruleID": .string(result.ruleID),
        "ruleName": result.ruleName.map(JSONValue.string) ?? .null,
        "word": .string(result.word),
        "values": .array(result.values.map { .string($0) }),
        "firstValue": result.firstValue.map(JSONValue.string) ?? .null
    ])
}

func testChapterSourceReplacementResolver() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let currentBook = ShelfBook(
        id: "chapter-switch-book",
        title: "Chapter Switch Book",
        author: "Switch Author",
        sourceID: "source-current",
        sourceName: "Current Source",
        bookURL: "https://chapter-current.example.invalid/book"
    )
    try repository.saveShelfBook(currentBook)
    _ = try repository.saveBookSource(
        BookSourceEnvelope(raw: [
            "bookSourceName": .string("Chapter Target Source"),
            "bookSourceUrl": .string("source-chapter-target"),
            "enabled": .bool(true),
            "contentUrl": .string("{chapterUrl}"),
            "ruleContent": .object([
                "content": .string("$.content"),
                "nextContentUrl": .string("$.next")
            ])
        ]),
        storageID: "stored-chapter-target"
    )

    let targetChapters = [
        SourceChapter(
            title: "目标第1章",
            url: "https://chapter-target.example.invalid/content/1",
            order: 0
        ),
        SourceChapter(
            title: "目标第2章",
            url: "https://chapter-target.example.invalid/content/2",
            order: 1
        )
    ]
    let candidate = SourceSwitchCandidate(
        sourceID: "source-chapter-target",
        sourceName: "Chapter Target Source",
        sourceOrder: 1,
        bookName: "Chapter Switch Book",
        author: "Switch Author",
        bookURL: "https://chapter-target.example.invalid/book",
        chapters: targetChapters
    )
    var resolver = ChapterSourceReplacementResolver(
        repository: repository,
        transport: MockSourceTransport(responses: [
            "https://chapter-target.example.invalid/content/1": SourceResponse(bodyString: """
            {"content":"替换正文第一页","next":"https://chapter-target.example.invalid/content/1?page=2"}
            """),
            "https://chapter-target.example.invalid/content/1?page=2": SourceResponse(bodyString: """
            {"content":"替换正文第二页"}
            """)
        ])
    )
    let result = try resolver.replaceChapter(
        book: currentBook,
        candidate: candidate,
        chapter: targetChapters[0],
        maxContentPages: 2,
        cachedAt: "2026-07-05T12:00:00Z"
    )

    try expect(result.sourceID == "source-chapter-target", "Chapter source replacement source mismatch")
    try expect(result.bookURL == "https://chapter-target.example.invalid/book", "Chapter source replacement book URL mismatch")
    try expect(result.content.text == "替换正文第一页\n替换正文第二页", "Chapter source replacement content merge mismatch")
    try expect(result.cachedChapter.bookID == currentBook.id, "Chapter source replacement cached book ID mismatch")
    try expect(result.cachedChapter.sourceID == "source-chapter-target", "Chapter source replacement cached source mismatch")
    try expect(result.cachedChapter.chapterURL == targetChapters[0].url, "Chapter source replacement cached chapter URL mismatch")
    try expect(result.cachedChapter.chapterTitle == "目标第1章", "Chapter source replacement cached title mismatch")
    try expect(result.cachedChapter.text == "替换正文第一页\n替换正文第二页", "Chapter source replacement cached text mismatch")
    try expect(result.savedChapterCount == 2, "Chapter source replacement should persist target TOC")
    let cached = try expectValue(
        try repository.cachedChapter(bookID: currentBook.id, chapterURL: targetChapters[0].url ?? ""),
        "Chapter source replacement cached chapter missing"
    )
    try expect(cached.text == result.content.text, "Chapter source replacement stored cache mismatch")
    let targetShelfChapters = try repository.shelfBookChapters(bookID: currentBook.id, sourceID: "source-chapter-target")
    try expect(targetShelfChapters.map(\.chapterTitle) == ["目标第1章", "目标第2章"], "Chapter source replacement target TOC mismatch")
    let unchangedBook = try repository.shelfBooks().first { $0.id == currentBook.id }
    try expect(unchangedBook?.sourceID == "source-current", "Chapter source replacement should not change shelf source")
    try expect(
        unchangedBook?.bookURL == "https://chapter-current.example.invalid/book",
        "Chapter source replacement should not change shelf book URL"
    )
    let sourceSwitchHistory = try repository.sourceSwitchHistory(bookID: currentBook.id)
    try expect(
        sourceSwitchHistory.isEmpty,
        "Chapter source replacement should not write whole-book switch history"
    )
    try expect(
        resolver.pipeline.transport.capturedRequests.map(\.url) == [
            "https://chapter-target.example.invalid/content/1",
            "https://chapter-target.example.invalid/content/1?page=2"
        ],
        "Chapter source replacement request order mismatch"
    )
    let traceRows = SourceTraceFormatter().rows(from: result.trace)
    try expect(
        traceRows.contains { $0.title == "⇒开始单章换源:Chapter Switch Book#目标第1章" },
        "Chapter source replacement trace start missing"
    )
    try expect(
        traceRows.contains { $0.title == "◇单章换源缓存:目标第1章" && $0.state == 1000 },
        "Chapter source replacement cache trace missing"
    )

    do {
        _ = try resolver.replaceChapter(
            book: currentBook,
            candidate: SourceSwitchCandidate(
                sourceID: "source-chapter-target",
                bookName: "Chapter Switch Book"
            ),
            chapter: targetChapters[0]
        )
        throw SmokeTestError.failed("Chapter source replacement should reject missing book URL")
    } catch ChapterSourceReplacementError.missingBookURL {
    }

    do {
        _ = try resolver.replaceChapter(
            book: currentBook,
            candidate: candidate,
            chapter: SourceChapter(title: "缺链接", order: 0)
        )
        throw SmokeTestError.failed("Chapter source replacement should reject missing chapter URL")
    } catch ChapterSourceReplacementError.missingChapterURL {
    }

    do {
        _ = try resolver.replaceChapter(
            book: currentBook,
            candidate: SourceSwitchCandidate(
                sourceID: "missing-source",
                bookName: "Chapter Switch Book",
                bookURL: "https://missing-source.example.invalid/book"
            ),
            chapter: targetChapters[0]
        )
        throw SmokeTestError.failed("Chapter source replacement should reject unknown source")
    } catch ChapterSourceReplacementError.sourceNotFound("missing-source") {
    }
}

func testReaderRenderingAndViewModel() throws {
    let document = ReaderTextDocument(
        bookTitle: "Reader Synthetic Book",
        chapterTitle: "Chapter 1",
        content: SourceChapterContent(text: "ABCDEFGHIJ\nKLMNO")
    )
    let options = ReaderRenderOptions(charactersPerLine: 5, linesPerPage: 2)
    let result = ReaderTextRenderer().render(document: document, options: options)

    try expect(result.pages.count == 2, "Reader render page count mismatch")
    try expect(result.pages[0].lines.map(\.text) == ["ABCDE", "FGHIJ"], "Reader render first page lines mismatch")
    try expect(result.pages[1].text == "KLMNO", "Reader render second page text mismatch")
    try expect(result.pages[0].progress == 0.5, "Reader render progress mismatch")
    try expect(result.pages[0].startCharacterOffset == 0, "Reader first page start offset mismatch")
    try expect(result.pages[0].endCharacterOffset == 11, "Reader first page end offset mismatch")
    try expect(result.pages[1].startCharacterOffset == 12, "Reader second page start offset mismatch")
    try expect(result.contentKind == .text, "Reader render content kind mismatch")
    try expect(result.pages[0].lines.first?.isParagraphStart == true, "Reader render paragraph start mismatch")
    try expect(result.pages[0].lines.first?.isParagraphEnd == false, "Reader render non-final paragraph line mismatch")
    try expect(result.pages[0].lines.last?.isParagraphEnd == true, "Reader render paragraph end mismatch")
    try expect(result.pages[1].lines.first?.isParagraphStart == true, "Reader render second paragraph start mismatch")
    try expect(result.pages[1].lines.first?.isParagraphEnd == true, "Reader render second paragraph end mismatch")
    let bottomJustifyPolicy = ReaderBottomJustifyLayoutPolicy()
    try expect(
        bottomJustifyPolicy.extraLineSpacing(
            enabled: true,
            lineCount: 4,
            hasImages: false,
            contentHeight: 92,
            visibleHeight: 100,
            lineHeight: 20
        ) == 8.0 / 3.0,
        "Reader bottom justify should distribute near-bottom surplus"
    )
    try expect(
        bottomJustifyPolicy.extraLineSpacing(
            enabled: true,
            lineCount: 4,
            hasImages: false,
            contentHeight: 70,
            visibleHeight: 100,
            lineHeight: 20
        ) == 0,
        "Reader bottom justify should not stretch short pages"
    )
    try expect(
        bottomJustifyPolicy.extraLineSpacing(
            enabled: true,
            lineCount: 4,
            hasImages: true,
            contentHeight: 92,
            visibleHeight: 100,
            lineHeight: 20
        ) == 0,
        "Reader bottom justify should skip image pages"
    )
    let lineLayoutPolicy = ReaderLineLayoutPolicy()
    try expect(
        lineLayoutPolicy.textLineHeight(fontSize: 18) == 26,
        "Reader line layout should keep text height independent from line spacing"
    )
    try expect(
        lineLayoutPolicy.lineSpacing(baseLineSpacing: 6, bottomJustifyExtraSpacing: 2.5) == 8.5,
        "Reader line layout should add bottom justify spacing once"
    )
    try expect(
        lineLayoutPolicy.paragraphTopSpacing(isParagraphStart: true, lineIndex: 0, paragraphSpacing: 4) == 0,
        "Reader line layout should not add paragraph spacing before the first line"
    )
    try expect(
        lineLayoutPolicy.paragraphTopSpacing(isParagraphStart: true, lineIndex: 1, paragraphSpacing: 4) == 4,
        "Reader line layout should add paragraph spacing before later paragraph starts"
    )
    try expect(
        lineLayoutPolicy.estimatedTextHeight(
            lineCount: 3,
            textLineHeight: 20,
            lineSpacing: 6,
            paragraphTopSpacings: [0, 4, 0]
        ) == 76,
        "Reader line layout should estimate page text height without double counting spacing"
    )
    let wideJustifiedLayouts = lineLayoutPolicy.justifiedCharacterLayouts(
        text: "ABCD",
        availableWidth: 100,
        fontSize: 10,
        letterSpacing: 0
    )
    try expect(
        wideJustifiedLayouts.last.map { ($0.x + $0.width).rounded() } == 100,
        "Reader justified layout should distribute positive residual width"
    )
    let crampedJustifiedLayouts = lineLayoutPolicy.justifiedCharacterLayouts(
        text: "一二三四",
        availableWidth: 10,
        fontSize: 18,
        letterSpacing: 0
    )
    let crampedLayoutHasNoOverlap = zip(crampedJustifiedLayouts, crampedJustifiedLayouts.dropFirst()).allSatisfy { left, right in
        right.x >= left.x + left.width
    }
    try expect(crampedLayoutHasNoOverlap, "Reader justified layout should never create negative gaps")
    let plainChineseLayout = ReaderTextRenderer().render(
        document: ReaderTextDocument(content: SourceChapterContent(text: "一二三四五，六七")),
        options: ReaderRenderOptions(charactersPerLine: 5, linesPerPage: 5)
    )
    try expect(
        plainChineseLayout.pages[0].lines.map(\.text) == ["一二三四五", "，六七"],
        "Reader default layout should keep fixed-width wrapping"
    )
    let zhLayout = ReaderTextRenderer().render(
        document: ReaderTextDocument(content: SourceChapterContent(text: "一二三四五，六七")),
        options: ReaderRenderOptions(charactersPerLine: 5, linesPerPage: 5, useZhLayout: true)
    )
    try expect(
        zhLayout.pages[0].lines.map(\.text) == ["一二三四", "五，六七"],
        "Reader Chinese layout should avoid forbidden line-start punctuation"
    )
    let zhOpeningPunctuationLayout = ReaderTextRenderer().render(
        document: ReaderTextDocument(content: SourceChapterContent(text: "一二三四（五六")),
        options: ReaderRenderOptions(charactersPerLine: 5, linesPerPage: 5, useZhLayout: true)
    )
    try expect(
        zhOpeningPunctuationLayout.pages[0].lines.map(\.text) == ["一二三四", "（五六"],
        "Reader Chinese layout should avoid forbidden line-end punctuation"
    )
    try MainActor.assumeIsolated {
        let convertedReader = TextReaderViewModel(
            document: ReaderTextDocument(
                chapterTitle: "繁體標題",
                content: SourceChapterContent(text: "繁體後臺發佈")
            ),
            options: ReaderRenderOptions(charactersPerLine: 20, linesPerPage: 5),
            displaySettings: ReaderDisplaySettings(chineseConversionMode: .simplified)
        )
        try expect(convertedReader.currentPage.chapterTitle == "繁体标题", "Reader Chinese conversion should convert chapter title")
        try expect(convertedReader.currentPage.text == "繁体后台发布", "Reader Chinese conversion should convert chapter content")
        convertedReader.updateDisplaySettings(ReaderDisplaySettings(chineseConversionMode: .traditional))
        try expect(convertedReader.currentPage.chapterTitle == "繁體標題", "Reader Chinese conversion setting update should rebuild title")
        try expect(convertedReader.currentPage.text == "繁體後臺發佈", "Reader Chinese conversion setting update should rebuild content")
    }
    let imageDocument = ReaderTextDocument(
        bookTitle: "Reader Image Book",
        chapterTitle: "Image Chapter",
        content: SourceChapterContent(
            text: "",
            imageURLs: [
                "https://image.example.invalid/1.jpg",
                "https://image.example.invalid/2.jpg",
                "https://image.example.invalid/3.jpg"
            ],
            imageClickURLs: [
                "https://image.example.invalid/open/1",
                "https://image.example.invalid/open/2",
                "https://image.example.invalid/open/3"
            ]
        )
    )
    let imageResult = ReaderTextRenderer().render(document: imageDocument, options: options)
    try expect(imageResult.contentKind == .image, "Reader image chapter kind mismatch")
    try expect(imageResult.pages.count == 3, "Reader image chapter should page by image count")
    try expect(imageResult.pages.map(\.index) == [0, 1, 2], "Reader image chapter page indexes mismatch")
    try expect(imageResult.imageURLs == imageDocument.content.imageURLs, "Reader image chapter URLs mismatch")
    try expect(
        imageResult.imageClickURLs == imageDocument.content.imageClickURLs,
        "Reader image chapter click URLs mismatch"
    )
    let androidImageStyle = ReaderImageStyle(readConfig: .object(["imageStyle": .string("single")]))
    try expect(androidImageStyle == .single, "Reader image style Android value mismatch")
    let appliedImageStyle = ReaderImageStyle.full.applying(to: .object(["keep": .bool(true)]))
    try expect(appliedImageStyle.objectValue?["imageStyle"] == .string("FULL"), "Reader image style write mismatch")
    try expect(appliedImageStyle.objectValue?["keep"] == .bool(true), "Reader image style should preserve readConfig fields")
    let richHTMLDocument = ReaderTextDocument(
        bookTitle: "Reader HTML Book",
        chapterTitle: "HTML Chapter",
        content: SourceChapterContent(text: """
        <html><head><title>不应显示的标题</title><style>.hide{display:none}</style></head><body>
        <h1>正文标题</h1><p>第一&nbsp;行&hellip;</p>
        <p><ruby>汉<rp>(</rp><rt>han</rt><rp>)</rp></ruby>字<br/>第二行</p>
        <p>插图<img src="https://image.example.invalid/html.jpg" click="/html-click"></p>
        <script>bad()</script>
        </body></html>
        """)
    )
    let richHTMLResult = ReaderTextRenderer().render(
        document: richHTMLDocument,
        options: ReaderRenderOptions(charactersPerLine: 20, linesPerPage: 10)
    )
    let richHTMLText = richHTMLResult.pages.first?.text ?? ""
    try expect(richHTMLText.contains("正文标题"), "Reader HTML heading text should be preserved")
    try expect(richHTMLText.contains("第一 行…"), "Reader HTML entities should decode")
    try expect(richHTMLText.contains("汉字"), "Reader HTML ruby base text should be preserved")
    try expect(richHTMLText.contains("插图"), "Reader HTML text around inline images should be preserved")
    try expect(!richHTMLText.contains("han"), "Reader HTML ruby annotation should be removed")
    try expect(!richHTMLText.contains("不应显示的标题"), "Reader HTML title tag should be removed")
    try expect(!richHTMLText.contains("<"), "Reader HTML tags should not render as text")
    try expect(
        richHTMLResult.imageURLs == ["https://image.example.invalid/html.jpg"],
        "Reader HTML inline image URL mismatch: \(richHTMLResult.imageURLs)"
    )
    try expect(
        richHTMLResult.imageClickURLs == ["/html-click"],
        "Reader HTML inline image click URL mismatch: \(richHTMLResult.imageClickURLs)"
    )
    let rawHTMLResult = ReaderTextRenderer().render(
        document: richHTMLDocument,
        options: ReaderRenderOptions(
            charactersPerLine: 200,
            linesPerPage: 10,
            adaptsSpecialStyle: false
        )
    )
    let rawHTMLText = rawHTMLResult.pages.first?.text ?? ""
    try expect(rawHTMLText.contains("第一 行…"), "Reader HTML text should remain readable when special style adaptation is disabled")
    try expect(!rawHTMLText.contains("<"), "Reader HTML tags should be stripped when special style adaptation is disabled")
    try expect(!rawHTMLText.contains("bad()"), "Reader HTML script text should be stripped when special style adaptation is disabled")
    let linkedHTMLDocument = ReaderTextDocument(
        bookTitle: "Reader HTML Link Book",
        chapterTitle: "HTML Link Chapter",
        content: SourceChapterContent(text: #"<p>正文 <a href="/jump?from=reader&amp;id=1">链接文字</a> 后续</p>"#)
    )
    let linkedHTMLResult = ReaderTextRenderer().render(
        document: linkedHTMLDocument,
        options: ReaderRenderOptions(charactersPerLine: 5, linesPerPage: 10)
    )
    try expect(
        linkedHTMLResult.pages[0].lines.map(\.text) == ["正文 链接", "文字 后续"],
        "Reader HTML link text should render as readable text: \(linkedHTMLResult.pages[0].lines.map(\.text))"
    )
    try expect(
        linkedHTMLResult.pages[0].lines[0].links == [
            ReaderLineTextLink(
                id: "0:0:3:/jump?from=reader&id=1",
                text: "链接",
                url: "/jump?from=reader&id=1",
                localOffset: 3,
                length: 2
            )
        ],
        "Reader HTML link first wrapped line metadata mismatch: \(linkedHTMLResult.pages[0].lines[0].links)"
    )
    try expect(
        linkedHTMLResult.pages[0].lines[1].links == [
            ReaderLineTextLink(
                id: "0:1:0:/jump?from=reader&id=1",
                text: "文字",
                url: "/jump?from=reader&id=1",
                localOffset: 0,
                length: 2
            )
        ],
        "Reader HTML link second wrapped line metadata mismatch: \(linkedHTMLResult.pages[0].lines[1].links)"
    )
    let duplicateTitleRemoval = ReaderDuplicateChapterTitleRemover().removeDuplicateTitle(
        from: "《Reader Synthetic Book》Chapter 1\n正文第一行",
        chapterTitle: "Chapter 1",
        bookTitle: "Reader Synthetic Book"
    )
    try expect(duplicateTitleRemoval.removed, "Reader duplicate chapter title should be removed")
    try expect(duplicateTitleRemoval.text == "正文第一行", "Reader duplicate chapter title removal output mismatch")
    let reSegmentation = ReaderContentResegmenter().reSegment(
        """
        第一章
        他说：“你好。”
        她点头。
        下一句断
        还没完。
        """,
        chapterTitle: "第一章"
    )
    try expect(reSegmentation.changed, "Reader content re-segmentation should report changes")
    try expect(
        reSegmentation.text == "他说：“你好。”\n她点头。\n下一句断还没完。",
        "Reader content re-segmentation output mismatch: \(reSegmentation.text)"
    )
    let rubyPreservedResult = ReaderTextRenderer().render(
        document: richHTMLDocument,
        options: ReaderRenderOptions(
            charactersPerLine: 20,
            linesPerPage: 10,
            removesRubyAnnotations: false
        )
    )
    let rubyPreservedText = rubyPreservedResult.pages.first?.text ?? ""
    try expect(rubyPreservedText.contains("han"), "Reader HTML ruby annotation should be configurable")
    let headingRemovedResult = ReaderTextRenderer().render(
        document: richHTMLDocument,
        options: ReaderRenderOptions(
            charactersPerLine: 20,
            linesPerPage: 10,
            removesHeadingTags: true
        )
    )
    let headingRemovedText = headingRemovedResult.pages.first?.text ?? ""
    try expect(!headingRemovedText.contains("正文标题"), "Reader HTML heading tags should be removable")
    try expect(headingRemovedText.contains("第一 行…"), "Reader HTML heading removal should keep body text")
    try MainActor.assumeIsolated {
        let offsetViewModel = TextReaderViewModel(document: document, options: options)
        try expect(offsetViewModel.pageIndex(containingCharacterOffset: 0) == 0, "TextReaderViewModel offset first page mismatch")
        try expect(offsetViewModel.pageIndex(containingCharacterOffset: -10) == 0, "TextReaderViewModel negative offset should clamp to first page")
        try expect(offsetViewModel.pageIndex(containingCharacterOffset: 12) == 1, "TextReaderViewModel offset second page mismatch")
        try expect(offsetViewModel.characterOffset(for: offsetViewModel.result.pages[0].lines[1]) == 6, "TextReaderViewModel line offset mismatch")
        offsetViewModel.setPageIndex(99)
        try expect(offsetViewModel.pagingState.pageIndex == 1, "TextReaderViewModel set page should clamp upper bound")
        offsetViewModel.setPageIndex(-4)
        try expect(offsetViewModel.pagingState.pageIndex == 0, "TextReaderViewModel set page should clamp lower bound")
        offsetViewModel.setPageIndex(1)
        let selectionStartSnapshot = offsetViewModel.positionSnapshot(
            chapterIndex: 3,
            characterOffset: 7,
            bookAuthor: "Reader Author",
            readAt: "2026-07-04T12:00:00Z"
        )
        try expect(selectionStartSnapshot.pageIndex == 0, "TextReaderViewModel selection snapshot page mismatch")
        try expect(selectionStartSnapshot.chapterPosition == 7, "TextReaderViewModel selection snapshot position mismatch")
        try expect(
            selectionStartSnapshot.progress == offsetViewModel.result.pages[0].progress,
            "TextReaderViewModel selection snapshot should use selection page progress"
        )
        offsetViewModel.setPageIndex(0)
        let selectionHitResolver = ReaderLineSelectionHitResolver()
        try expect(
            selectionHitResolver.selectionRange(
                in: "ABCDE",
                x: 25,
                width: 50,
                granularity: .character
            ) == ReaderLineTextSelectionRange(localOffset: 2, length: 1),
            "Reader line selection hit should resolve touched character"
        )
        try expect(
            selectionHitResolver.selectionRange(
                in: "foo bar!",
                x: 45,
                width: 80,
                granularity: .word
            ) == ReaderLineTextSelectionRange(localOffset: 4, length: 3),
            "Reader line selection hit should expand touched word"
        )
        try expect(
            selectionHitResolver.selectionRange(
                in: "alpha beta gamma",
                x: 76,
                width: 160,
                granularity: .word
            ) == ReaderLineTextSelectionRange(localOffset: 6, length: 4),
            "Reader long press selection should expand touched word like Android BreakIterator"
        )
        let crossLineDragTarget = ReaderSelectionDragHitResolver().target(
            in: offsetViewModel.result.pages[0],
            currentLine: offsetViewModel.result.pages[0].lines[0],
            initialX: 30,
            translationX: 0,
            translationY: 29,
            lineHeight: 20,
            lineSpacing: 8,
            layouts: [
                ReaderSelectionDragLineLayout(pageIndex: 0, lineIndex: 0, leadingPadding: 10, textWidth: 50),
                ReaderSelectionDragLineLayout(pageIndex: 0, lineIndex: 1, leadingPadding: 10, textWidth: 50)
            ]
        )
        try expect(
            crossLineDragTarget == ReaderSelectionDragTarget(pageIndex: 0, lineIndex: 1, localOffset: 2),
            "Reader selection handle drag should resolve target line and character offset"
        )
        let nextPageDragTarget = ReaderSelectionDragHitResolver().target(
            in: offsetViewModel.result.pages[0],
            currentLine: offsetViewModel.result.pages[0].lines[1],
            initialX: 30,
            translationX: 0,
            translationY: 40,
            lineHeight: 20,
            lineSpacing: 8,
            layouts: [
                ReaderSelectionDragLineLayout(pageIndex: 0, lineIndex: 0, leadingPadding: 10, textWidth: 50),
                ReaderSelectionDragLineLayout(pageIndex: 0, lineIndex: 1, leadingPadding: 10, textWidth: 50),
                ReaderSelectionDragLineLayout(pageIndex: 1, lineIndex: 0, leadingPadding: 10, textWidth: 50)
            ],
            nextPage: offsetViewModel.result.pages[1]
        )
        try expect(
            nextPageDragTarget == ReaderSelectionDragTarget(pageIndex: 1, lineIndex: 0, localOffset: 2),
            "Reader selection handle drag should resolve next-page target"
        )
        let previousPageDragTarget = ReaderSelectionDragHitResolver().target(
            in: offsetViewModel.result.pages[1],
            currentLine: offsetViewModel.result.pages[1].lines[0],
            initialX: 30,
            translationX: 0,
            translationY: -40,
            lineHeight: 20,
            lineSpacing: 8,
            layouts: [
                ReaderSelectionDragLineLayout(pageIndex: 0, lineIndex: 0, leadingPadding: 10, textWidth: 50),
                ReaderSelectionDragLineLayout(pageIndex: 0, lineIndex: 1, leadingPadding: 10, textWidth: 50),
                ReaderSelectionDragLineLayout(pageIndex: 1, lineIndex: 0, leadingPadding: 10, textWidth: 50)
            ],
            previousPage: offsetViewModel.result.pages[0]
        )
        try expect(
            previousPageDragTarget == ReaderSelectionDragTarget(pageIndex: 0, lineIndex: 1, localOffset: 2),
            "Reader selection handle drag should resolve previous-page target"
        )
        let touchedCharacterRange = try expectValue(
            selectionHitResolver.selectionRange(
                in: offsetViewModel.result.pages[0].lines[1].text,
                x: 25,
                width: 50,
                granularity: .character
            ),
            "Reader line selection hit missing"
        )
        let touchedCharacterSelection = offsetViewModel.selectText(
            in: offsetViewModel.result.pages[0].lines[1],
            localOffset: touchedCharacterRange.localOffset,
            length: touchedCharacterRange.length
        )
        try expect(touchedCharacterSelection?.text == "H", "TextReaderViewModel touched character selection mismatch")
        try expect(touchedCharacterSelection?.characterOffset == 8, "TextReaderViewModel touched character offset mismatch")
        let selectedLine = offsetViewModel.selectLine(offsetViewModel.result.pages[0].lines[1])
        try expect(selectedLine?.text == "FGHIJ", "TextReaderViewModel selected line text mismatch")
        try expect(selectedLine?.characterOffset == 6, "TextReaderViewModel selected line offset mismatch")
        try expect(selectedLine?.localOffset == 0, "TextReaderViewModel selected line local offset mismatch")
        try expect(selectedLine?.length == 5, "TextReaderViewModel selected line length mismatch")
        try expect(offsetViewModel.isSelectedTextLine(offsetViewModel.result.pages[0].lines[1]), "TextReaderViewModel selected line flag mismatch")
        let partialSelection = offsetViewModel.selectText(
            in: offsetViewModel.result.pages[0].lines[1],
            localOffset: 1,
            length: 3
        )
        try expect(partialSelection?.text == "GHI", "TextReaderViewModel partial selection text mismatch")
        try expect(partialSelection?.characterOffset == 7, "TextReaderViewModel partial selection offset mismatch")
        try expect(partialSelection?.localOffset == 1, "TextReaderViewModel partial selection local offset mismatch")
        try expect(partialSelection?.length == 3, "TextReaderViewModel partial selection length mismatch")
        try expect(partialSelection?.endPageIndex == 0, "TextReaderViewModel partial selection end page mismatch")
        try expect(partialSelection?.endLineIndex == 1, "TextReaderViewModel partial selection end line mismatch")
        try expect(partialSelection?.endCharacterOffset == 10, "TextReaderViewModel partial selection end offset mismatch")
        try expect(partialSelection?.endLocalOffset == 4, "TextReaderViewModel partial selection end local offset mismatch")
        try expect(
            offsetViewModel.selectionHighlights(for: offsetViewModel.result.pages[0].lines[1]) == [
                ReaderLineSearchHighlight(localOffset: 1, length: 3, isSelected: true)
            ],
            "TextReaderViewModel partial selection highlight mismatch"
        )
        let crossLineSelection = offsetViewModel.selectText(
            from: offsetViewModel.result.pages[0].lines[1],
            localOffset: 1,
            to: offsetViewModel.result.pages[1].lines[0],
            endLocalOffset: 3
        )
        try expect(crossLineSelection?.text == "GHIJ\nKLM", "TextReaderViewModel cross-line selection text mismatch")
        try expect(crossLineSelection?.characterOffset == 7, "TextReaderViewModel cross-line selection start offset mismatch")
        try expect(crossLineSelection?.endCharacterOffset == 15, "TextReaderViewModel cross-line selection end offset mismatch")
        try expect(crossLineSelection?.endPageIndex == 1, "TextReaderViewModel cross-line selection end page mismatch")
        try expect(crossLineSelection?.endLineIndex == 0, "TextReaderViewModel cross-line selection end line mismatch")
        try expect(crossLineSelection?.endLocalOffset == 3, "TextReaderViewModel cross-line selection end local offset mismatch")
        try expect(
            offsetViewModel.selectionHandleLocalOffset(
                for: offsetViewModel.result.pages[0].lines[1],
                handle: .start
            ) == 1,
            "TextReaderViewModel selection start handle offset mismatch"
        )
        try expect(
            offsetViewModel.selectionHandleLocalOffset(
                for: offsetViewModel.result.pages[1].lines[0],
                handle: .end
            ) == 3,
            "TextReaderViewModel selection end handle offset mismatch"
        )
        try expect(
            offsetViewModel.selectionHighlights(for: offsetViewModel.result.pages[0].lines[1]) == [
                ReaderLineSearchHighlight(localOffset: 1, length: 4, isSelected: true)
            ],
            "TextReaderViewModel cross-line start highlight mismatch"
        )
        try expect(
            offsetViewModel.selectionHighlights(for: offsetViewModel.result.pages[1].lines[0]) == [
                ReaderLineSearchHighlight(localOffset: 0, length: 3, isSelected: true)
            ],
            "TextReaderViewModel cross-line end highlight mismatch"
        )
        let absoluteOffsetSelection = offsetViewModel.selectText(characterOffset: 7, length: 8)
        try expect(
            absoluteOffsetSelection?.text == "GHIJ\nKLM",
            "TextReaderViewModel absolute offset selection should match Android search result highlighting"
        )
        try expect(
            absoluteOffsetSelection?.endCharacterOffset == 15,
            "TextReaderViewModel absolute offset selection end mismatch"
        )
        try expect(offsetViewModel.isSelectedTextLine(offsetViewModel.result.pages[1].lines[0]), "TextReaderViewModel cross-line selected line flag mismatch")
        let expandedEndSelection = offsetViewModel.moveTextSelectionHandle(
            .end,
            to: offsetViewModel.result.pages[1].lines[0],
            localOffset: 5
        )
        try expect(expandedEndSelection?.text == "GHIJ\nKLMNO", "TextReaderViewModel end handle expansion text mismatch")
        try expect(expandedEndSelection?.endLocalOffset == 5, "TextReaderViewModel end handle expansion offset mismatch")
        _ = offsetViewModel.selectText(
            from: offsetViewModel.result.pages[0].lines[1],
            localOffset: 1,
            to: offsetViewModel.result.pages[1].lines[0],
            endLocalOffset: 3
        )
        let movedStartSelection = offsetViewModel.moveTextSelectionHandle(
            .start,
            to: offsetViewModel.result.pages[0].lines[1],
            localOffset: 2
        )
        try expect(movedStartSelection?.text == "HIJ\nKLM", "TextReaderViewModel start handle movement text mismatch")
        try expect(movedStartSelection?.localOffset == 2, "TextReaderViewModel start handle movement offset mismatch")
        let crossedStartSelection = offsetViewModel.moveTextSelectionHandle(
            .start,
            to: offsetViewModel.result.pages[1].lines[0],
            localOffset: 4
        )
        try expect(crossedStartSelection?.text == "N", "TextReaderViewModel crossed start handle text mismatch")
        try expect(crossedStartSelection?.localOffset == 3, "TextReaderViewModel crossed start handle normalized start mismatch")
        try expect(crossedStartSelection?.endLocalOffset == 4, "TextReaderViewModel crossed start handle normalized end mismatch")
        let reversedSelection = offsetViewModel.selectText(
            from: offsetViewModel.result.pages[1].lines[0],
            localOffset: 3,
            to: offsetViewModel.result.pages[0].lines[1],
            endLocalOffset: 1
        )
        try expect(reversedSelection?.text == "GHIJ\nKLM", "TextReaderViewModel reversed selection text mismatch")
        try expect(reversedSelection?.characterOffset == 7, "TextReaderViewModel reversed selection start offset mismatch")
        try expect(
            ReaderSelectionExternalAction.targetURL(for: "https://reader.example.invalid/path")?.absoluteString == "https://reader.example.invalid/path",
            "Reader selected text URL action mismatch"
        )
        try expect(
            ReaderSelectionExternalAction.targetURL(for: "reader query")?.absoluteString.contains("q=reader%20query") == true,
            "Reader selected text search action mismatch"
        )
        let selectedSearch = offsetViewModel.updateSearch(query: selectedLine?.text ?? "")
        try expect(selectedSearch.first?.characterOffset == 6, "TextReaderViewModel selected text search offset mismatch")
        try expect(
            offsetViewModel.searchHighlights(for: offsetViewModel.result.pages[0].lines[1]) == [
                ReaderLineSearchHighlight(localOffset: 0, length: 5, isSelected: true)
            ],
            "TextReaderViewModel selected text search highlight mismatch"
        )
        _ = offsetViewModel.updateSearch(query: "HI")
        try expect(
            offsetViewModel.searchHighlights(for: offsetViewModel.result.pages[0].lines[1]) == [
                ReaderLineSearchHighlight(localOffset: 2, length: 2, isSelected: true)
            ],
            "TextReaderViewModel partial search highlight mismatch"
        )
        offsetViewModel.clearTextSelection()
        try expect(offsetViewModel.selectedTextSelection == nil, "TextReaderViewModel clear text selection mismatch")
        offsetViewModel.setCharacterOffset(12)
        try expect(offsetViewModel.pagingState.pageIndex == 1, "TextReaderViewModel set offset page mismatch")
    }
    let contentSearchResults = ReaderContentSearchEngine(previewRadius: 4).search(
        query: "needle",
        documents: [
            ReaderContentSearchDocument(
                id: "chapter-1",
                chapterTitle: "第一章",
                chapterURL: "https://reader.example.invalid/1",
                chapterIndex: 0,
                text: "前文 needle 后文 needle"
            ),
            ReaderContentSearchDocument(
                id: "chapter-2",
                chapterTitle: "第二章",
                chapterURL: "https://reader.example.invalid/2",
                chapterIndex: 1,
                text: "第二章也有 NEEDLE"
            )
        ]
    )
    try expect(contentSearchResults.count == 3, "Reader book search result count mismatch")
    try expect(contentSearchResults.map(\.chapterTitle) == ["第一章", "第一章", "第二章"], "Reader book search order mismatch")
    try expect(contentSearchResults[0].characterOffset == 3, "Reader book search first offset mismatch")
    try expect(contentSearchResults[1].characterOffset == 13, "Reader book search second offset mismatch")
    try expect(contentSearchResults.map(\.matchLength) == [6, 6, 6], "Reader book search should keep literal match length for reader highlighting")
    try expect(contentSearchResults[2].query == "needle", "Reader book search query normalization mismatch")
    try expect(contentSearchResults[0].preview.contains("needle"), "Reader book search preview mismatch")
    let regexContentSearchResults = ReaderContentSearchEngine(previewRadius: 4).search(
        query: #"needle\d+"#,
        documents: [
            ReaderContentSearchDocument(
                id: "regex-chapter",
                chapterTitle: "正则章",
                chapterURL: nil,
                chapterIndex: 2,
                text: "needle1 NEEDLE2 needle33"
            )
        ],
        mode: .regularExpression
    )
    try expect(regexContentSearchResults.count == 2, "Reader regex book search result count mismatch")
    try expect(regexContentSearchResults.map(\.characterOffset) == [0, 16], "Reader regex book search offsets mismatch")
    try expect(regexContentSearchResults.map(\.matchLength) == [7, 8], "Reader regex book search should keep exact match length")
    try expect(regexContentSearchResults.allSatisfy(\.isRegex), "Reader regex book search should tag regex results")
    try expect(
        ReaderContentSearchEngine().search(
            query: #"[invalid"#,
            documents: [
                ReaderContentSearchDocument(
                    id: "invalid-regex",
                    chapterTitle: "无效正则",
                    chapterURL: nil,
                    chapterIndex: 0,
                    text: "invalid"
                )
            ],
            mode: .regularExpression
        ).isEmpty,
        "Reader regex book search should ignore invalid regex like Android"
    )
    let legacySearchResultJSON = """
    {"id":"legacy","query":"needle","chapterTitle":"旧结果","chapterIndex":0,"characterOffset":0,"preview":"needle","queryOffsetInPreview":0}
    """
    let legacySearchResult = try JSONDecoder().decode(
        ReaderContentSearchResult.self,
        from: Data(legacySearchResultJSON.utf8)
    )
    try expect(!legacySearchResult.isRegex, "Reader book search should decode legacy non-regex results")
    try expect(legacySearchResult.matchLength == 6, "Reader book search should derive legacy result match length from query")
    var contentSearchSession = ReaderContentSearchSessionGuard()
    let staleSearchGeneration = contentSearchSession.begin()
    let activeSearchGeneration = contentSearchSession.begin()
    try expect(
        !contentSearchSession.accepts(staleSearchGeneration) && contentSearchSession.accepts(activeSearchGeneration),
        "Reader book search should reject stale progressive results from an older query"
    )
    contentSearchSession.cancel()
    try expect(
        !contentSearchSession.accepts(activeSearchGeneration),
        "Reader book search cancel should reject in-flight results"
    )
    let contentSearchMenuPolicy = ReaderContentSearchMenuNavigationPolicy()
    try expect(
        contentSearchMenuPolicy.selectedIndex(selectedID: nil, results: contentSearchResults) == 0,
        "Reader book search menu should default to first result"
    )
    try expect(
        contentSearchMenuPolicy.navigationIndex(
            selectedID: contentSearchResults[0].id,
            results: contentSearchResults,
            offset: -1
        ) == 0,
        "Reader book search menu previous navigation should clamp at first result"
    )
    try expect(
        contentSearchMenuPolicy.navigationIndex(
            selectedID: contentSearchResults[0].id,
            results: contentSearchResults,
            offset: 1
        ) == 1,
        "Reader book search menu next navigation should advance one result"
    )
    try expect(
        contentSearchMenuPolicy.navigationIndex(
            selectedID: contentSearchResults.last?.id,
            results: contentSearchResults,
            offset: 1
        ) == contentSearchResults.count - 1,
        "Reader book search menu next navigation should clamp at last result"
    )
    try expect(
        contentSearchMenuPolicy.selectedID(
            previousID: contentSearchResults[1].id,
            results: contentSearchResults
        ) == contentSearchResults[1].id,
        "Reader book search menu should preserve the selected result after progressive updates"
    )
    try expect(
        contentSearchMenuPolicy.selectedID(
            previousID: "missing-result",
            results: contentSearchResults
        ) == contentSearchResults[0].id,
        "Reader book search menu should fall back to first result when previous selection disappears"
    )
    try expect(
        contentSearchMenuPolicy.selectedIndex(selectedID: nil, results: []) == nil,
        "Reader book search menu should clear selection when there are no results"
    )
    let tocSearchFilter = ReaderTOCSearchFilter()
    let tocSearchChapters = [
        SourceChapter(title: "第一章 初遇", url: "https://reader.example.invalid/chapter/first", order: 0),
        SourceChapter(title: "第二章 回响", url: "https://reader.example.invalid/chapter/echo", order: 1),
        SourceChapter(title: "外篇", url: "https://reader.example.invalid/chapter/extra", order: 2, wordCount: "1234字")
    ]
    try expect(
        tocSearchFilter.chapters(tocSearchChapters, query: "echo").map(\.title) == ["第二章 回响"],
        "Reader TOC panel search should match chapter URL"
    )
    try expect(
        tocSearchFilter.chapters(tocSearchChapters, query: "外篇").map(\.title) == ["外篇"],
        "Reader TOC panel search should match chapter title"
    )
    try expect(
        tocSearchFilter.chapters(tocSearchChapters, query: "  ").map(\.title) == tocSearchChapters.map(\.title),
        "Reader TOC panel empty search should preserve chapter order"
    )
    let chapterRowMetadataResolver = ReaderChapterListRowMetadataResolver()
    let normalChapterMetadata = chapterRowMetadataResolver.metadata(for: SourceChapter(
        title: "第三章",
        order: 3,
        tag: "更新时间：2026-07-06",
        wordCount: "2345字"
    ))
    try expect(
        normalChapterMetadata == ReaderChapterListRowMetadata(
            tag: "更新时间：2026-07-06",
            wordCount: "2345字",
            isLocked: false,
            isVolume: false
        ),
        "Reader TOC row metadata should expose tag and word count"
    )
    let lockedChapterMetadata = chapterRowMetadataResolver.metadata(for: SourceChapter(
        title: "VIP章",
        order: 4,
        isVIP: true,
        isPay: false,
        wordCount: "3000字"
    ))
    try expect(lockedChapterMetadata.isLocked, "Reader TOC row metadata should mark unpaid VIP chapters")
    let volumeMetadata = chapterRowMetadataResolver.metadata(for: SourceChapter(
        title: "第一卷",
        order: 5,
        isVolume: true,
        tag: "卷标",
        wordCount: "9999字"
    ))
    try expect(
        volumeMetadata == ReaderChapterListRowMetadata(tag: "卷标", wordCount: nil, isLocked: false, isVolume: true),
        "Reader TOC row metadata should distinguish volume rows and hide volume word count"
    )
    let tocSearchBookmarks = [
        ReaderBookmarkEnvelope(raw: [
            "id": .string("bookmark-note"),
            "bookName": .string("Bookmark Search Book"),
            "chapterName": .string("第一章 初遇"),
            "chapterPos": .number(12),
            "bookText": .string("摘录内容"),
            "content": .string("重要备注")
        ]),
        ReaderBookmarkEnvelope(raw: [
            "id": .string("bookmark-text"),
            "bookName": .string("Bookmark Search Book"),
            "chapterName": .string("第二章 回响"),
            "chapterPos": .number(24),
            "bookText": .string("另一段命中内容")
        ])
    ]
    try expect(
        tocSearchFilter.bookmarks(tocSearchBookmarks, query: "重要").map(\.id) == ["bookmark-note"],
        "Reader bookmark panel search should match notes"
    )
    try expect(
        tocSearchFilter.bookmarks(tocSearchBookmarks, query: "命中").map(\.id) == ["bookmark-text"],
        "Reader bookmark panel search should match selected text"
    )
    let exportedBookmarkJSON = try ReaderBookmarkExporter().export(
        bookmarks: tocSearchBookmarks,
        bookTitle: "Bookmark Search Book",
        author: "Author",
        format: .json
    )
    let exportedBookmarkArray = try RoundTrip.decodeArray(exportedBookmarkJSON)
    try expect(
        exportedBookmarkArray.first?.objectValue?["content"] == .string("重要备注"),
        "Reader bookmark JSON export should preserve Android raw fields"
    )
    let exportedBookmarkMarkdown = try String(
        data: ReaderBookmarkExporter().export(
            bookmarks: tocSearchBookmarks,
            bookTitle: "Bookmark Search Book",
            author: "Author",
            format: .markdown
        ),
        encoding: .utf8
    )
    try expect(
        exportedBookmarkMarkdown?.contains("## Bookmark Search Book Author\n\n") == true
            && exportedBookmarkMarkdown?.contains("#### 第一章 初遇\n\n") == true
            && exportedBookmarkMarkdown?.contains("###### 原文\n 摘录内容\n\n") == true
            && exportedBookmarkMarkdown?.contains("###### 摘要\n 重要备注\n\n") == true,
        "Reader bookmark Markdown export should follow Android TOC export layout"
    )
    let htmlDocument = ReaderTextDocument(
        bookTitle: "HTML Reader Book",
        chapterTitle: "HTML Chapter",
        content: SourceChapterContent(
            text: "&lt;p&gt;第一段&nbsp;&lt;/p&gt;<div>第二<br>行</div><script>bad()</script>"
        )
    )
    let htmlResult = ReaderTextRenderer().render(
        document: htmlDocument,
        options: ReaderRenderOptions(charactersPerLine: 20, linesPerPage: 8)
    )
    try expect(
        htmlResult.pages[0].lines.map(\.text) == ["第一段", "第二", "行"],
        "Reader render should normalize HTML content before paging: \(htmlResult.pages[0].lines.map(\.text))"
    )
    let purifyRules = [
        ReplaceRule(raw: [
            "id": .string("reader-purify-hit"),
            "name": .string("Reader Purify Hit"),
            "replaceRule": .string("BAD"),
            "replacement": .string("GOOD"),
            "scope": .string("content"),
            "enabled": .bool(true),
            "order": .number(1)
        ]),
        ReplaceRule(raw: [
            "id": .string("reader-purify-miss"),
            "name": .string("Reader Purify Miss"),
            "replaceRule": .string("MISSING"),
            "replacement": .string("IGNORED"),
            "scope": .string("content"),
            "enabled": .bool(true),
            "order": .number(2)
        ])
    ]
    let purifyApplication = PurifyEngine().applyWithEffectiveRules(
        purifyRules,
        to: "BAD text",
        options: PurifyOptions(scope: "content")
    )
    try expect(purifyApplication.output == "GOOD text", "Purify effective output mismatch")
    try expect(purifyApplication.effectiveRules.map(\.id) == ["reader-purify-hit"], "Purify effective rules mismatch")
    let effectiveReaderReplaceStates = ReaderEffectiveReplaceRuleResolver.effectiveContentRules(
        states: [
            ReaderReplaceRuleState(id: "reader-purify-hit", rule: purifyRules[0]),
            ReaderReplaceRuleState(id: "reader-title-only", rule: ReplaceRule(raw: [
                "id": .string("reader-purify-hit"),
                "name": .string("Reader Title Only"),
                "replaceRule": .string("BAD"),
                "replacement": .string("GOOD"),
                "scope": .string("title"),
                "enabled": .bool(true)
            ])),
            ReaderReplaceRuleState(id: "reader-purify-miss", rule: purifyRules[1])
        ],
        effectiveRules: purifyApplication.effectiveRules
    )
    try expect(
        effectiveReaderReplaceStates.map(\.id) == ["reader-purify-hit"],
        "Reader effective replace resolver should keep only effective content rules"
    )
    try expect(
        ReaderEffectiveReplaceRuleResolver.canDisable(effectiveReaderReplaceStates[0], handlerAvailable: true),
        "Reader effective replace resolver should allow disabling enabled rules when handler exists"
    )
    try expect(
        !ReaderEffectiveReplaceRuleResolver.canDisable(effectiveReaderReplaceStates[0], handlerAvailable: false),
        "Reader effective replace resolver should require a disable handler"
    )
    try expect(
        !ReaderEffectiveReplaceRuleResolver.canDisable(
            ReaderReplaceRuleState(id: "reader-disabled", rule: ReplaceRule(raw: [
                "id": .string("reader-disabled"),
                "replaceRule": .string("BAD"),
                "scope": .string("content"),
                "enabled": .bool(false)
            ])),
            handlerAvailable: true
        ),
        "Reader effective replace resolver should not disable already disabled rules"
    )
    try expect(
        ReaderContentEditClipboardFormatter.text(
            chapterTitle: "  章节标题  ",
            content: "第一行\n第二行"
        ) == "章节标题\n第一行\n第二行",
        "Reader content edit copy should include normalized chapter title"
    )
    try expect(
        ReaderContentEditClipboardFormatter.text(chapterTitle: nil, content: "正文") == "正文",
        "Reader content edit copy should fall back to content only"
    )
    try expect(
        ReaderQuickReplaceRuleScopeResolver.scopes(
            bookTitle: " Scoped Book ",
            sourceID: "Scoped Book"
        ) == ["Scoped Book"],
        "Reader quick replace scope resolver should trim and deduplicate scopes"
    )
    try expect(
        ReaderQuickReplaceRuleScopeResolver.androidScopeString(
            bookTitle: "Scoped Book",
            sourceID: "https://source.example.invalid"
        ) == "Scoped Book;https://source.example.invalid",
        "Reader quick replace scope resolver should emit Android semicolon scope"
    )
    try MainActor.assumeIsolated {
        let viewModel = TextReaderViewModel(document: document, options: options)
        try expect(viewModel.turnStyle == .simulation, "TextReaderViewModel should default to simulation page turn")
        viewModel.turnStyle = .slide
        try expect(viewModel.turnStyle == .slide, "TextReaderViewModel turn style update mismatch")
        viewModel.apply(.nextPage)
        try expect(viewModel.lastNavigationAction == .nextPage, "TextReaderViewModel should track last navigation action")
        try expect(!viewModel.apply(.nextPage), "TextReaderViewModel should report next boundary")
        viewModel.replaceDocument(ReaderTextDocument(
            bookTitle: "Reader Synthetic Book",
            chapterTitle: "替换章节",
            content: SourceChapterContent(text: "12345")
        ))
        try expect(viewModel.result.chapterTitle == "替换章节", "Reader view model replacement title mismatch")
        try expect(viewModel.currentPage.text == "12345", "Reader view model replacement content mismatch")
        try expect(viewModel.pagingState.pageIndex == 0, "Reader view model replacement should clamp page index")
        viewModel.replaceDocument(ReaderTextDocument(
            bookTitle: "Reader Synthetic Book",
            chapterTitle: "上一章",
            content: SourceChapterContent(text: "ABCDE\nFGHIJ\nKLMNO")
        ), pageIndex: Int.max, navigationAction: .previousPage)
        try expect(viewModel.pagingState.pageIndex == 1, "Reader view model replacement should support requested start page")
        try expect(viewModel.lastNavigationAction == .previousPage, "Reader view model replacement should retain navigation action")
        viewModel.renameChapterTitle("  重命名章节  ")
        try expect(viewModel.result.chapterTitle == "重命名章节", "Reader view model title rename mismatch")
        try expect(viewModel.currentPage.text == "KLMNO", "Reader view model title rename should preserve current page content")
        try expect(viewModel.pagingState.pageIndex == 1, "Reader view model title rename should preserve page position")
        viewModel.setPageIndex(0)
        viewModel.updateDisplaySettings(ReaderDisplaySettings(
            fontSize: 22,
            lineSpacing: 9,
            letterSpacing: 0.7,
            paragraphSpacing: 30,
            paragraphIndent: 9,
            textWeight: .bold,
            pagePadding: 28,
            textColorHex: "#222222",
            backgroundColorHex: "#FFFFFF",
            showsTitle: false,
            titleAlignment: .center,
            charactersPerLine: 3,
            linesPerPage: 1
        ))
        try expect(viewModel.displaySettings.fontSize == 22, "Reader view model display settings font mismatch")
        try expect(viewModel.displaySettings.letterSpacing == 0.5, "Reader display settings should clamp letter spacing")
        try expect(viewModel.displaySettings.paragraphSpacing == 24, "Reader display settings should clamp paragraph spacing")
        try expect(viewModel.displaySettings.paragraphIndent == 4, "Reader display settings should clamp paragraph indent")
        try expect(viewModel.displaySettings.textWeight == .bold, "Reader display settings text weight mismatch")
        try expect(viewModel.displaySettings.titleAlignment == .center, "Reader display settings title alignment mismatch")
        try expect(viewModel.displaySettings.charactersPerLine == 10, "Reader display settings should clamp characters per line")
        try expect(viewModel.displaySettings.linesPerPage == 6, "Reader display settings should clamp lines per page")
        try expect(viewModel.pagingState.pageCount == 1, "Reader view model display settings should reflow pages")
        try expect(viewModel.currentPage.text == "ABCDE\nFGHIJ\nKLMNO", "Reader view model display settings page text mismatch")
        try expect(viewModel.result.pages[0].lines.first?.isParagraphStart == true, "Reader renderer paragraph start mismatch")
    }
    try MainActor.assumeIsolated {
        let duplicateDocument = ReaderTextDocument(
            bookTitle: "重复书名",
            chapterTitle: "第1章 开始",
            content: SourceChapterContent(text: "《重复书名》第1章 开始\n正文第一行")
        )
        let viewModel = TextReaderViewModel(
            document: duplicateDocument,
            options: ReaderRenderOptions(charactersPerLine: 100, linesPerPage: 8)
        )
        try expect(viewModel.duplicateChapterTitleRemoved, "Reader view model should remove duplicate chapter title by default")
        try expect(viewModel.currentPage.text == "正文第一行", "Reader view model duplicate title removal text mismatch")
        try expect(
            viewModel.sourceContentText.contains("第1章 开始"),
            "Reader duplicate title removal should preserve source text"
        )
        viewModel.updateDuplicateChapterTitleRemoval(enabled: false)
        try expect(!viewModel.duplicateChapterTitleRemoved, "Reader view model should clear duplicate title state when disabled")
        try expect(
            viewModel.currentPage.text.contains("第1章 开始"),
            "Reader view model should restore duplicate title display when disabled"
        )
    }
    try MainActor.assumeIsolated {
        let segmentedDocument = ReaderTextDocument(
            bookTitle: "分段书名",
            chapterTitle: "第一章",
            content: SourceChapterContent(text: "第一章\n他说：“你好。”\n她点头。\n下一句断\n还没完。")
        )
        let viewModel = TextReaderViewModel(
            document: segmentedDocument,
            options: ReaderRenderOptions(charactersPerLine: 100, linesPerPage: 8),
            reSegmentsContent: true
        )
        try expect(viewModel.contentResegmented, "Reader view model should re-segment content when enabled")
        try expect(
            viewModel.currentPage.text == "他说：“你好。”\n她点头。\n下一句断还没完。",
            "Reader view model re-segmented text mismatch: \(viewModel.currentPage.text)"
        )
        try expect(
            viewModel.sourceContentText.contains("下一句断\n还没完"),
            "Reader re-segmentation should preserve source text"
        )
        viewModel.updateContentResegmentation(enabled: false)
        try expect(!viewModel.contentResegmented, "Reader view model should clear re-segment state when disabled")
        try expect(
            viewModel.currentPage.text.contains("下一句断\n还没完"),
            "Reader view model should restore original segmentation when disabled"
        )
    }
    try MainActor.assumeIsolated {
        let purifyDocument = ReaderTextDocument(
            bookTitle: "Reader Purify Book",
            chapterTitle: "Purify Chapter",
            content: SourceChapterContent(text: "BAD12345\nBAD67890")
        )
        let viewModel = TextReaderViewModel(document: purifyDocument, options: options)
        viewModel.updateSearch(query: "GOOD")
        try expect(viewModel.searchMatches.isEmpty, "Reader purify search should not match before enabling")
        viewModel.updatePurifyRules(purifyRules, enabled: true)
        try expect(viewModel.currentPage.text.contains("GOOD"), "Reader purify should update rendered content")
        try expect(viewModel.effectivePurifyRules.map(\.id) == ["reader-purify-hit"], "Reader purify effective rule mismatch")
        try expect(!viewModel.searchMatches.isEmpty, "Reader purify should rebuild search results")
        let editedContent = viewModel.replaceContentText("BAD99999")
        try expect(editedContent.text == "BAD99999", "Reader content edit should return source content")
        try expect(viewModel.sourceContentText == "BAD99999", "Reader content edit should update source text")
        try expect(
            viewModel.currentPage.text.replacingOccurrences(of: "\n", with: "").contains("GOOD99999"),
            "Reader content edit should reapply purify rules"
        )
        let contentEditClosePolicy = ReaderContentEditClosePolicy()
        try expect(
            contentEditClosePolicy.plan(
                draftTitle: "Purify Chapter",
                currentTitle: "Purify Chapter",
                draftContent: "BAD99999 edited",
                currentContent: "BAD99999",
                canSaveTitle: true,
                canSaveContent: true
            ) == ReaderContentEditClosePlan(savesTitle: false, savesContent: true),
            "Reader content edit should auto-save changed content when closing like Android"
        )
        try expect(
            contentEditClosePolicy.plan(
                draftTitle: "  Renamed Chapter  ",
                currentTitle: "Purify Chapter",
                draftContent: "BAD99999",
                currentContent: "BAD99999",
                canSaveTitle: true,
                canSaveContent: true
            ) == ReaderContentEditClosePlan(savesTitle: true, savesContent: false),
            "Reader content edit should auto-save changed title when closing"
        )
        try expect(
            !contentEditClosePolicy.plan(
                draftTitle: "Purify Chapter",
                currentTitle: "Purify Chapter",
                draftContent: "BAD99999",
                currentContent: "BAD99999",
                canSaveTitle: true,
                canSaveContent: true
            ).savesAnything,
            "Reader content edit should not auto-save unchanged drafts"
        )
        try expect(
            !contentEditClosePolicy.plan(
                draftTitle: "Reset Draft Chapter",
                currentTitle: "Purify Chapter",
                draftContent: "discard this draft",
                currentContent: "BAD99999",
                canSaveTitle: true,
                canSaveContent: true,
                isResetting: true
            ).savesAnything,
            "Reader content edit reset should skip close autosave like Android reset"
        )
        let reversedContent = viewModel.replaceContentText("第一行\n第二行\n第三行")
        try expect(reversedContent.text == "第一行\n第二行\n第三行", "Reader content edit should return multiline source")
        let reversedSavedContent = viewModel.reverseContentLines()
        try expect(reversedSavedContent.text == "第三行\n第二行\n第一行", "Reader reverse content should return reversed source")
        try expect(viewModel.sourceContentText == "第三行\n第二行\n第一行", "Reader reverse content should update source text")
        viewModel.updatePurifyRules(purifyRules, enabled: false)
        let allRenderedText = viewModel.result.pages.map(\.text).joined(separator: "\n")
        try expect(
            allRenderedText.replacingOccurrences(of: "\n", with: "").contains("第三行第二行第一行"),
            "Reader purify disabled should restore edited source content"
        )
        try expect(viewModel.effectivePurifyRules.isEmpty, "Reader purify disabled should clear effective rules")
    }
    let shelfChapters = [
        ShelfBookChapter(bookID: "reader-book", sourceID: "reader-source", chapter: SourceChapter(title: "第一章", url: "https://reader.example.invalid/1", order: 0), cachedAt: "2026-07-05T00:00:00Z"),
        ShelfBookChapter(bookID: "reader-book", sourceID: "reader-source", chapter: SourceChapter(title: "第二章", url: "https://reader.example.invalid/2", order: 1), cachedAt: "2026-07-05T00:00:00Z"),
        ShelfBookChapter(bookID: "reader-book", sourceID: "reader-source", chapter: SourceChapter(title: "第三章", url: "https://reader.example.invalid/3", order: 2), cachedAt: "2026-07-05T00:00:00Z")
    ]
    let boundaryNavigator = ReaderChapterBoundaryNavigator()
    try expect(
        boundaryNavigator.currentChapter(
            chapters: shelfChapters,
            current: nil,
            fallbackTitle: "第二章"
        )?.url == "https://reader.example.invalid/2",
        "Reader chapter boundary navigator should recover current chapter by fallback title"
    )
    try expect(
        boundaryNavigator.currentChapter(
            chapters: shelfChapters,
            current: nil,
            fallbackOrder: 2
        )?.url == "https://reader.example.invalid/3",
        "Reader chapter boundary navigator should recover current chapter by fallback order"
    )
    try expect(
        boundaryNavigator.adjacentChapter(
            chapters: shelfChapters,
            current: SourceChapter(title: "缓存标题", url: "https://reader.example.invalid/2", order: 0),
            action: .nextPage
        )?.url == "https://reader.example.invalid/3",
        "Reader chapter boundary navigator should match cached chapter by URL"
    )
    try expect(
        boundaryNavigator.adjacentChapter(
            chapters: shelfChapters,
            current: SourceChapter(title: "第二章", url: nil, order: 0),
            action: .previousPage
        )?.url == "https://reader.example.invalid/1",
        "Reader chapter boundary navigator should match current chapter by title"
    )
    try expect(
        boundaryNavigator.adjacentChapter(
            chapters: shelfChapters,
            current: SourceChapter(title: "", url: nil, order: 0),
            action: .nextPage
        )?.url == "https://reader.example.invalid/2",
        "Reader chapter boundary navigator should match first chapter by zero order"
    )
    try expect(
        boundaryNavigator.adjacentChapter(
            chapters: shelfChapters,
            current: nil,
            action: .nextPage,
            fallbackTitle: "第二章"
        )?.url == "https://reader.example.invalid/3",
        "Reader chapter boundary navigator should use fallback title when current chapter is missing"
    )
    try expect(
        boundaryNavigator.adjacentChapter(
            chapters: shelfChapters,
            current: nil,
            action: .previousPage,
            fallbackOrder: 1
        )?.url == "https://reader.example.invalid/1",
        "Reader chapter boundary navigator should use fallback order when current chapter is missing"
    )
    try expect(
        boundaryNavigator.adjacentChapter(
            chapters: shelfChapters,
            current: SourceChapter(title: "第三章", url: "https://reader.example.invalid/3", order: 2),
            action: .nextPage
        ) == nil,
        "Reader chapter boundary navigator should stop at last chapter"
    )
    let shelfChaptersWithVolume = [
        ShelfBookChapter(bookID: "reader-book", sourceID: "reader-source", chapter: SourceChapter(title: "第一章", url: "https://reader.example.invalid/1", order: 0), cachedAt: "2026-07-05T00:00:00Z"),
        ShelfBookChapter(bookID: "reader-book", sourceID: "reader-source", chapter: SourceChapter(title: "第一卷", url: "https://reader.example.invalid/volume-1", order: 1, isVolume: true), cachedAt: "2026-07-05T00:00:00Z"),
        ShelfBookChapter(bookID: "reader-book", sourceID: "reader-source", chapter: SourceChapter(title: "第二章", url: "https://reader.example.invalid/2", order: 2), cachedAt: "2026-07-05T00:00:00Z")
    ]
    try expect(
        boundaryNavigator.adjacentChapter(
            chapters: shelfChaptersWithVolume,
            current: SourceChapter(title: "第一章", url: "https://reader.example.invalid/1", order: 0),
            action: .nextPage
        )?.url == "https://reader.example.invalid/volume-1",
        "Reader chapter boundary navigator should keep readable volume chapters like Android"
    )
    try expect(
        boundaryNavigator.adjacentChapter(
            chapters: shelfChaptersWithVolume,
            current: SourceChapter(title: "第一卷", url: "https://reader.example.invalid/volume-1", order: 1, isVolume: true),
            action: .nextPage
        )?.url == "https://reader.example.invalid/2",
        "Reader chapter boundary navigator should continue from readable volume chapters"
    )
    let shelfChaptersWithInvalidMarker = [
        ShelfBookChapter(bookID: "reader-book", sourceID: "reader-source", chapter: SourceChapter(title: "第一章", url: "https://reader.example.invalid/1", order: 0), cachedAt: "2026-07-05T00:00:00Z"),
        ShelfBookChapter(bookID: "reader-book", sourceID: "reader-source", chapter: SourceChapter(title: "空节点", url: nil, order: 1), cachedAt: "2026-07-05T00:00:00Z"),
        ShelfBookChapter(bookID: "reader-book", sourceID: "reader-source", chapter: SourceChapter(title: "第二章", url: "https://reader.example.invalid/2", order: 2), cachedAt: "2026-07-05T00:00:00Z")
    ]
    try expect(
        boundaryNavigator.adjacentChapter(
            chapters: shelfChaptersWithInvalidMarker,
            current: SourceChapter(title: "第一章", url: "https://reader.example.invalid/1", order: 0),
            action: .nextPage
        )?.url == "https://reader.example.invalid/2",
        "Reader chapter boundary navigator should skip chapter nodes without readable URLs"
    )
    try expect(
        boundaryNavigator.adjacentChapter(
            chapters: shelfChaptersWithInvalidMarker,
            current: SourceChapter(title: "第一章", url: "https://reader.example.invalid/1", order: 0),
            action: .nextPage,
            allowsURLLessChapters: true
        )?.title == "空节点",
        "Reader chapter boundary navigator should allow URL-less chapters when cached content can prove readability"
    )
    let boundaryPreviewResolver = ReaderChapterBoundaryPreviewResolver()
    let boundaryPreviewOptions = ReaderRenderOptions(charactersPerLine: 20, linesPerPage: 1)
    let boundaryPreviewCache = [
        CachedChapter(
            id: "reader-boundary-preview-1",
            bookID: "reader-book",
            sourceID: "reader-source",
            chapterURL: "https://reader.example.invalid/1",
            chapterTitle: "第一章",
            content: SourceChapterContent(text: "上一章第一页\n上一章末页"),
            cachedAt: "2026-07-05T00:00:00Z"
        ),
        CachedChapter(
            id: "reader-boundary-preview-3",
            bookID: "reader-book",
            sourceID: "reader-source",
            chapterURL: "https://reader.example.invalid/3",
            chapterTitle: "第三章",
            content: SourceChapterContent(text: "下一章首页\n下一章第二页"),
            cachedAt: "2026-07-05T00:00:00Z"
        )
    ]
    let cachedMatcher = ReaderCachedChapterMatcher()
    try expect(
        cachedMatcher.cachedChapter(
            matching: SourceChapter(title: "旧标题", url: "https://reader.example.invalid/3", order: 2),
            in: boundaryPreviewCache
        )?.chapterTitle == "第三章",
        "Reader cached chapter matcher should prefer Android chapter URL"
    )
    try expect(
        cachedMatcher.cachedChapter(
            matching: SourceChapter(title: "第三章", url: nil, order: 2),
            in: boundaryPreviewCache
        )?.chapterURL == "https://reader.example.invalid/3",
        "Reader cached chapter matcher should fall back to title for cached adjacent chapters"
    )
    let previousPreviewPage = boundaryPreviewResolver.previewPage(
        action: .previousPage,
        book: ShelfBook(id: "reader-book", title: "Reader Synthetic Book"),
        currentChapter: SourceChapter(title: "第二章", url: "https://reader.example.invalid/2", order: 1),
        chapters: shelfChapters,
        cachedChapters: boundaryPreviewCache,
        renderOptions: boundaryPreviewOptions
    )
    try expect(previousPreviewPage?.chapterTitle == "第一章", "Reader boundary preview previous chapter title mismatch")
    try expect(previousPreviewPage?.text == "上一章末页", "Reader boundary preview should use previous cached last page")
    let nextPreviewPage = boundaryPreviewResolver.previewPage(
        action: .nextPage,
        book: ShelfBook(id: "reader-book", title: "Reader Synthetic Book"),
        currentChapter: SourceChapter(title: "第二章", url: "https://reader.example.invalid/2", order: 1),
        chapters: shelfChapters,
        cachedChapters: boundaryPreviewCache,
        renderOptions: boundaryPreviewOptions
    )
    try expect(nextPreviewPage?.chapterTitle == "第三章", "Reader boundary preview next chapter title mismatch")
    try expect(nextPreviewPage?.text == "下一章首页", "Reader boundary preview should use next cached first page")
    let urlLessPreviewPage = boundaryPreviewResolver.previewPage(
        action: .nextPage,
        book: ShelfBook(id: "reader-book", title: "Reader Synthetic Book"),
        currentChapter: SourceChapter(title: "第一章", url: "https://reader.example.invalid/1", order: 0),
        chapters: shelfChaptersWithInvalidMarker,
        cachedChapters: [
            CachedChapter(
                id: "reader-boundary-preview-url-less",
                bookID: "reader-book",
                sourceID: "reader-source",
                chapterURL: "cached-title-only://empty-marker",
                chapterTitle: "空节点",
                content: SourceChapterContent(text: "无链接缓存章节正文"),
                cachedAt: "2026-07-05T00:00:00Z"
            )
        ],
        renderOptions: boundaryPreviewOptions
    )
    try expect(
        urlLessPreviewPage?.chapterTitle == "空节点" && urlLessPreviewPage?.text == "无链接缓存章节正文",
        "Reader boundary preview should render URL-less cached chapters like Android pageFactory"
    )
    try expect(
        boundaryPreviewResolver.previewPage(
            action: .nextPage,
            book: ShelfBook(id: "reader-book", title: "Reader Synthetic Book"),
            currentChapter: SourceChapter(title: "第二章", url: "https://reader.example.invalid/2", order: 1),
            chapters: shelfChapters,
            cachedChapters: [],
            renderOptions: boundaryPreviewOptions
        ) == nil,
        "Reader boundary preview should fall back when adjacent chapter cache is missing"
    )
    let boundaryPrefetchPlanner = ReaderChapterBoundaryPrefetchPlanner()
    try expect(
        boundaryPrefetchPlanner.missingPreviewChapters(
            currentChapter: SourceChapter(title: "第二章", url: "https://reader.example.invalid/2", order: 1),
            chapters: shelfChapters,
            cachedChapters: boundaryPreviewCache
        ).isEmpty,
        "Reader boundary prefetch planner should skip cached adjacent previews"
    )
    let missingNextPreviewEntries = boundaryPrefetchPlanner.missingPreviewChapters(
        currentChapter: SourceChapter(title: "第二章", url: "https://reader.example.invalid/2", order: 1),
        chapters: shelfChapters,
        cachedChapters: [boundaryPreviewCache[0]]
    )
    try expect(
        missingNextPreviewEntries == [
            ReaderChapterBoundaryPrefetchEntry(
                action: .nextPage,
                chapter: SourceChapter(title: "第三章", url: "https://reader.example.invalid/3", order: 2)
            )
        ],
        "Reader boundary prefetch planner should request only the missing next preview: \(missingNextPreviewEntries)"
    )
    let emptyCachedPreviewEntries = boundaryPrefetchPlanner.missingPreviewChapters(
        currentChapter: SourceChapter(title: "第二章", url: "https://reader.example.invalid/2", order: 1),
        chapters: shelfChapters,
        cachedChapters: [
            CachedChapter(
                id: "reader-boundary-preview-empty-1",
                bookID: "reader-book",
                sourceID: "reader-source",
                chapterURL: "https://reader.example.invalid/1",
                chapterTitle: "第一章",
                content: SourceChapterContent(text: ""),
                cachedAt: "2026-07-05T00:00:00Z"
            ),
            boundaryPreviewCache[1]
        ]
    )
    try expect(
        emptyCachedPreviewEntries == [
            ReaderChapterBoundaryPrefetchEntry(
                action: .previousPage,
                chapter: SourceChapter(title: "第一章", url: "https://reader.example.invalid/1", order: 0)
            )
        ],
        "Reader boundary prefetch planner should refresh empty cached previews: \(emptyCachedPreviewEntries)"
    )
    let snapshot = result.positionSnapshot(
        chapterIndex: 3,
        pageIndex: 1,
        bookAuthor: "Reader Author",
        readAt: "2026-07-04T12:00:00Z"
    )
    try expect(snapshot.chapterPosition == 12, "Reader position snapshot offset mismatch")
    try expect(snapshot.progress == 1, "Reader position snapshot progress mismatch")
    var searchRestoreCoordinator = ReaderSearchRestoreCoordinator()
    try expect(!searchRestoreCoordinator.canRestore, "Reader jump restore should start empty")
    searchRestoreCoordinator.saveStartPositionIfNeeded(snapshot)
    let encodedSearchRestore = try JSONEncoder().encode(searchRestoreCoordinator)
    let decodedSearchRestore = try JSONDecoder().decode(
        ReaderSearchRestoreCoordinator.self,
        from: encodedSearchRestore
    )
    try expect(
        decodedSearchRestore == searchRestoreCoordinator,
        "Reader jump restore should round-trip through Codable"
    )
    let laterSearchSnapshot = ReaderPositionSnapshot(
        bookTitle: snapshot.bookTitle,
        bookAuthor: snapshot.bookAuthor,
        chapterTitle: "Later Chapter",
        chapterIndex: 4,
        pageIndex: 0,
        pageCount: snapshot.pageCount,
        chapterPosition: 33,
        progress: snapshot.progress,
        readAt: "2026-07-04T12:10:00Z"
    )
    searchRestoreCoordinator.saveStartPositionIfNeeded(laterSearchSnapshot)
    try expect(
        searchRestoreCoordinator.snapshot == snapshot,
        "Reader jump restore should keep the first start position"
    )
    try expect(
        searchRestoreCoordinator.restore() == snapshot,
        "Reader jump restore should return the saved start position"
    )
    try expect(!searchRestoreCoordinator.canRestore, "Reader jump restore should clear after restore")
    searchRestoreCoordinator.saveStartPositionIfNeeded(laterSearchSnapshot)
    searchRestoreCoordinator.discard()
    try expect(!searchRestoreCoordinator.canRestore, "Reader jump restore discard should clear snapshot")
    var progressJumpRestoreCoordinator = ReaderSearchRestoreCoordinator()
    progressJumpRestoreCoordinator.saveStartPositionIfNeeded(snapshot)
    progressJumpRestoreCoordinator.saveStartPositionIfNeeded(laterSearchSnapshot)
    try expect(
        progressJumpRestoreCoordinator.restore() == snapshot,
        "Reader progress jump restore should preserve the position before the first jump"
    )
    let progress = ReaderProgressEnvelope(
        snapshot: snapshot,
        bookURL: "https://reader.example.invalid/book/1"
    )
    try expect(progress.bookTitle == "Reader Synthetic Book", "Reader progress snapshot title mismatch")
    try expect(progress.bookAuthor == "Reader Author", "Reader progress snapshot author mismatch")
    try expect(progress.chapterIndex == 3, "Reader progress snapshot chapter index mismatch")
    try expect(progress.chapterPosition == 12, "Reader progress snapshot position mismatch")
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    _ = try repository.saveReaderProgress(progress)
    let storedProgress = try repository.readerProgressRecords(bookTitle: "Reader Synthetic Book", author: "Reader Author")
    try expect(storedProgress.first?.chapterPosition == 12, "Reader progress repository snapshot mismatch")
    let bookmark = ReaderBookmarkEnvelope(
        snapshot: snapshot,
        bookURL: "https://reader.example.invalid/book/1",
        selectedText: "KLMNO",
        note: "Synthetic bookmark note"
    )
    try expect(bookmark.bookTitle == "Reader Synthetic Book", "Reader bookmark snapshot title mismatch")
    try expect(bookmark.bookAuthor == "Reader Author", "Reader bookmark snapshot author mismatch")
    try expect(bookmark.raw["bookAuthor"]?.textValue == "Reader Author", "Reader bookmark raw author field mismatch")
    try expect(bookmark.chapterIndex == 3, "Reader bookmark snapshot chapter index mismatch")
    try expect(bookmark.chapterPosition == 12, "Reader bookmark snapshot position mismatch")
    try expect(bookmark.bookText == "KLMNO", "Reader bookmark selected text mismatch")
    try expect(bookmark.content == "Synthetic bookmark note", "Reader bookmark note mismatch")
    _ = try repository.saveReaderBookmark(bookmark)
    let storedBookmarks = try repository.readerBookmarks(bookTitle: "Reader Synthetic Book", author: "Reader Author")
    try expect(storedBookmarks.first?.chapterPosition == 12, "Reader bookmark repository snapshot mismatch")
    let currentPageBookmark = ReaderBookmarkEnvelope(
        snapshot: snapshot,
        bookURL: "https://reader.example.invalid/book/1",
        selectedText: "ABCDE\nFGHIJ",
        note: ""
    )
    let currentPageBookmarkDraft = ReaderBookmarkEditorDraft(newBookmark: currentPageBookmark)
    try expect(currentPageBookmarkDraft.id == nil, "Reader current page bookmark should open as a new editable draft")
    try expect(currentPageBookmarkDraft.selectedText == "ABCDE\nFGHIJ", "Reader current page bookmark draft text mismatch")
    try expect(currentPageBookmarkDraft.note == "", "Reader current page bookmark draft note should match Android default")
    let readerCreatedRule = ReplaceRule(raw: [
        "id": .string("reader-created-rule"),
        "name": .string("Reader Created Rule"),
        "replaceRule": .string("needle"),
        "replacement": .string(""),
        "scope": .string("content"),
        "enabled": .bool(true)
    ])
    _ = try repository.saveReplaceRule(readerCreatedRule)
    let storedReaderCreatedRule = try repository.replaceRule(id: "reader-created-rule")
    try expect(storedReaderCreatedRule?.pattern == "needle", "Reader-created replace rule repository mismatch")
    let selectionSnapshot = ReaderPositionSnapshot(
        bookTitle: snapshot.bookTitle,
        bookAuthor: snapshot.bookAuthor,
        chapterTitle: snapshot.chapterTitle,
        chapterIndex: snapshot.chapterIndex,
        pageIndex: 0,
        pageCount: snapshot.pageCount,
        chapterPosition: 6,
        progress: snapshot.progress,
        readAt: snapshot.readAt
    )
    let selectionBookmark = ReaderBookmarkEnvelope(
        snapshot: selectionSnapshot,
        bookURL: "https://reader.example.invalid/book/1",
        selectedText: "FGHIJ",
        note: "Selected line note"
    )
    try expect(selectionBookmark.chapterPosition == 6, "Reader selected text bookmark position mismatch")
    try expect(selectionBookmark.bookText == "FGHIJ", "Reader selected text bookmark text mismatch")
    let selectionBookmarkDraft = ReaderBookmarkEditorDraft(newBookmark: selectionBookmark)
    try expect(selectionBookmarkDraft.id == nil, "Reader selected text bookmark should open as a new editable draft")
    try expect(selectionBookmarkDraft.chapterPosition == 6, "Reader selected text bookmark draft position mismatch")
    try expect(selectionBookmarkDraft.selectedText == "FGHIJ", "Reader selected text bookmark draft text mismatch")
    try expect(selectionBookmarkDraft.note == "Selected line note", "Reader selected text bookmark draft should preserve explicit note")
    let androidDefaultSelectionDraft = ReaderBookmarkEditorDraft(newBookmark: ReaderBookmarkEnvelope(
        snapshot: selectionSnapshot,
        bookURL: "https://reader.example.invalid/book/1",
        selectedText: "FGHIJ",
        note: ""
    ))
    try expect(androidDefaultSelectionDraft.note == "", "Reader selected text bookmark draft note should match Android default")
    var editedSelectionBookmarkDraft = selectionBookmarkDraft
    editedSelectionBookmarkDraft.selectedText = "FGHIJ edited"
    editedSelectionBookmarkDraft.note = "Edited selected line note"
    let editedSelectionBookmark = editedSelectionBookmarkDraft.makeBookmark()
    try expect(editedSelectionBookmark.chapterPosition == 6, "Reader selected text bookmark draft save position mismatch")
    try expect(editedSelectionBookmark.bookText == "FGHIJ edited", "Reader selected text bookmark draft save text mismatch")
    try expect(editedSelectionBookmark.content == "Edited selected line note", "Reader selected text bookmark draft save note mismatch")

    try MainActor.assumeIsolated { () throws -> Void in
        let viewModel = TextReaderViewModel(document: document, options: options)
        try expect(viewModel.currentPage.text == "ABCDE\nFGHIJ", "TextReaderViewModel initial page mismatch")
        let searchMatches = viewModel.updateSearch(query: "klm")
        try expect(searchMatches.count == 1, "TextReaderViewModel search result count mismatch")
        try expect(viewModel.selectedSearchMatch?.preview == "KLMNO", "TextReaderViewModel selected search preview mismatch")
        try expect(viewModel.pagingState.pageIndex == 1, "TextReaderViewModel search should jump to match page")
        try expect(
            viewModel.isSelectedSearchMatch(on: viewModel.result.pages[1].lines[0]),
            "TextReaderViewModel search should highlight selected line"
        )
        try expect(viewModel.selectPreviousSearchMatch(), "TextReaderViewModel search previous should keep first match")
        try expect(viewModel.selectedTextSelection?.text == "KLM", "TextReaderViewModel selected search should create text selection like Android")
        try expect(viewModel.selectedTextSelection?.characterOffset == searchMatches[0].characterOffset, "TextReaderViewModel selected search selection offset mismatch")
        viewModel.clearSearch()
        try expect(viewModel.searchMatches.isEmpty, "TextReaderViewModel search clear mismatch")
        try expect(viewModel.selectedTextSelection == nil, "TextReaderViewModel clear search should cancel selected search text like Android")
        viewModel.setPageIndex(0)
        let speechConfig = SystemSpeechConfig(languageCode: "zh-CN", rate: 1.3)
        let currentPageUtterances = viewModel.readAloudUtterances(scope: .currentPage, config: speechConfig)
        try expect(currentPageUtterances.map(\.text) == ["ABCDE", "FGHIJ"], "TextReaderViewModel read aloud current page mismatch")
        try expect(currentPageUtterances.first?.speed == 1.3, "TextReaderViewModel read aloud speed mismatch")
        try expect(
            currentPageUtterances.first?.id == viewModel.readAloudUtteranceID(for: viewModel.result.pages[0].lines[0]),
            "TextReaderViewModel read aloud line ID mismatch"
        )
        try expect(
            viewModel.pageIndex(forReadAloudUtteranceID: currentPageUtterances.first?.id) == 0,
            "TextReaderViewModel read aloud line page lookup mismatch"
        )
        let selectedLine = viewModel.selectLine(viewModel.result.pages[0].lines[1])
        let selectedForwardUtterances = viewModel.readAloudUtterances(
            from: try expectValue(selectedLine, "Reader read aloud selection missing"),
            config: speechConfig
        )
        try expect(
            selectedForwardUtterances.map(\.text) == ["FGHIJ", "KLMNO"],
            "TextReaderViewModel read aloud from selection should start at selected line"
        )
        try expect(
            selectedForwardUtterances.map(\.id) == ["reader-line:0:1", "reader-line:1:0"],
            "TextReaderViewModel read aloud from selection IDs mismatch"
        )
        try expect(
            viewModel.pageIndex(forReadAloudUtteranceID: selectedForwardUtterances.last?.id) == 1,
            "TextReaderViewModel read aloud from selection page lookup mismatch"
        )
        let partialReadAloudSelection = try expectValue(
            viewModel.selectText(
                in: viewModel.result.pages[0].lines[1],
                localOffset: 2,
                length: 2
            ),
            "Reader partial read aloud selection missing"
        )
        let partialForwardUtterances = viewModel.readAloudUtterances(
            from: partialReadAloudSelection,
            config: speechConfig
        )
        try expect(
            partialForwardUtterances.map(\.text) == ["HIJ", "KLMNO"],
            "TextReaderViewModel read aloud from selection should start at selected character"
        )
        viewModel.setPageIndex(1)
        let remainingUtterances = viewModel.readAloudUtterances(scope: .chapterFromCurrentPage, config: speechConfig)
        try expect(remainingUtterances.map(\.text) == ["KLMNO"], "TextReaderViewModel read aloud remaining chapter mismatch")
        viewModel.setPageIndex(0)
        try expect(
            viewModel.followReadAloudUtteranceID(remainingUtterances.first?.id),
            "TextReaderViewModel read aloud follow should accept current chapter utterance"
        )
        try expect(viewModel.pagingState.pageIndex == 1, "TextReaderViewModel read aloud follow page mismatch")
        try expect(
            !viewModel.followReadAloudUtteranceID("reader-selection:1:0:6"),
            "TextReaderViewModel read aloud follow should ignore selection utterances"
        )
        try expect(
            ReaderReadAloudContinuation.shouldContinueAfterQueueFinished(
                scope: .chapterFromCurrentPage,
                lastUtteranceID: selectedForwardUtterances.last?.id,
                canMoveNextChapter: true
            ),
            "Reader read aloud from selection should continue after chapter queue finishes"
        )
        try expect(
            ReaderReadAloudContinuation.shouldContinueAfterQueueFinished(
                scope: .chapterFromCurrentPage,
                lastUtteranceID: remainingUtterances.last?.id,
                canMoveNextChapter: true
            ),
            "Reader read aloud should continue after full-chapter queue finishes"
        )
        try expect(
            !ReaderReadAloudContinuation.shouldContinueAfterQueueFinished(
                scope: .currentPage,
                lastUtteranceID: currentPageUtterances.last?.id,
                canMoveNextChapter: true
            ),
            "Reader read aloud current-page scope should not continue to next chapter"
        )
        try expect(
            !ReaderReadAloudContinuation.shouldContinueAfterQueueFinished(
                scope: .chapterFromCurrentPage,
                lastUtteranceID: "reader-selection:1:0:6",
                canMoveNextChapter: true
            ),
            "Reader read aloud selection utterance should not continue to next chapter"
        )
        try expect(
            !ReaderReadAloudContinuation.shouldContinueAfterQueueFinished(
                scope: .chapterFromCurrentPage,
                lastUtteranceID: remainingUtterances.last?.id,
                canMoveNextChapter: false
            ),
            "Reader read aloud should stop when there is no next chapter"
        )
        try expect(
            ReaderReadAloudContinuation.shouldResumeAfterChapterNavigation(
                status: .playing,
                scope: .chapterFromCurrentPage
            ),
            "Reader read aloud should resume after manual chapter navigation while playing"
        )
        try expect(
            ReaderReadAloudContinuation.shouldResumeAfterChapterNavigation(
                status: .paused,
                scope: .chapterFromCurrentPage
            ),
            "Reader read aloud should resume after manual chapter navigation while paused"
        )
        try expect(
            !ReaderReadAloudContinuation.shouldResumeAfterChapterNavigation(
                status: .idle,
                scope: .chapterFromCurrentPage
            ),
            "Reader read aloud idle state should not resume after manual chapter navigation"
        )
        try expect(
            !ReaderReadAloudContinuation.shouldResumeAfterChapterNavigation(
                status: .playing,
                scope: .currentPage
            ),
            "Reader read aloud current-page scope should not resume after manual chapter navigation"
        )
        try expect(
            !ReaderReadAloudContinuation.shouldResumeAfterChapterNavigation(
                status: .playing,
                scope: nil
            ),
            "Reader read aloud unknown scope should not resume after manual chapter navigation"
        )
        let readAloudController = ReaderReadAloudController(config: speechConfig)
        readAloudController.setRate(1.8)
        try expect(readAloudController.config.rate == 1.8, "ReaderReadAloudController rate mismatch")
        readAloudController.setSleepTimerMinutes(185)
        try expect(readAloudController.sleepTimerMinutes == 180, "ReaderReadAloudController timer clamp mismatch")
        try expect(
            ReaderReadAloudTimerPreset.androidOptions == [0, 5, 10, 15, 30, 60, 90, 180],
            "Reader read aloud timer presets should match Android dialog"
        )
        try expect(
            ReaderReadAloudTimerPreset.title(for: 0) == "关闭定时"
                && ReaderReadAloudTimerPreset.title(for: 30) == "30 分钟",
            "Reader read aloud timer preset titles mismatch"
        )
        try expect(
            ReaderReadAloudScope.defaultScope(readAloudByPage: true) == .currentPage
                && ReaderReadAloudScope.defaultScope(readAloudByPage: false) == .chapterFromCurrentPage,
            "Reader read aloud by-page default scope mismatch"
        )
        let readAloudTapTogglePolicy = ReaderReadAloudTapTogglePolicy()
        try expect(
            readAloudTapTogglePolicy.decision(for: .playing) == .pause,
            "Reader tap read-aloud action should pause active Android read aloud"
        )
        try expect(
            readAloudTapTogglePolicy.decision(for: .paused) == .resume,
            "Reader tap read-aloud action should resume paused Android read aloud"
        )
        try expect(
            readAloudTapTogglePolicy.decision(for: .idle) == .none
                && readAloudTapTogglePolicy.decision(for: .finished) == .none,
            "Reader tap read-aloud action should not start read aloud when Android service is not running"
        )
        let readAloudParagraphNavigationPolicy = ReaderReadAloudParagraphNavigationPolicy()
        try expect(
            readAloudParagraphNavigationPolicy.canNavigate(status: .playing)
                && readAloudParagraphNavigationPolicy.canNavigate(status: .paused),
            "Reader paragraph actions should navigate while Android read aloud service is running"
        )
        try expect(
            !readAloudParagraphNavigationPolicy.canNavigate(status: .idle)
                && !readAloudParagraphNavigationPolicy.canNavigate(status: .finished),
            "Reader paragraph actions should not start read aloud when Android service is not running"
        )
        let readAloudStopDismissalPolicy = ReaderReadAloudStopDismissalPolicy()
        try expect(
            readAloudStopDismissalPolicy.shouldDismissPanel(trigger: .panel),
            "Reader read-aloud panel stop should dismiss the panel like Android"
        )
        try expect(
            !readAloudStopDismissalPolicy.shouldDismissPanel(trigger: .background),
            "Reader background read-aloud stop should not dismiss unrelated panels"
        )
        let readAloudConfigurationReloadPolicy = ReaderReadAloudConfigurationReloadPolicy()
        try expect(
            readAloudConfigurationReloadPolicy.shouldReload(status: .playing)
                && readAloudConfigurationReloadPolicy.shouldReload(status: .paused),
            "Reader read-aloud config changes should reload while Android service is running"
        )
        try expect(
            !readAloudConfigurationReloadPolicy.shouldReload(status: .idle)
                && !readAloudConfigurationReloadPolicy.shouldReload(status: .finished),
            "Reader read-aloud config changes should not start idle Android service"
        )
        try expect(
            !readAloudConfigurationReloadPolicy.startsPaused(afterReloading: .playing)
                && readAloudConfigurationReloadPolicy.startsPaused(afterReloading: .paused),
            "Reader read-aloud config reload should preserve Android pause state"
        )
        let disabledHTTPReadAloudEngine = TtsEngineConfig(raw: [
            "name": .string("Disabled Reader HTTP TTS"),
            "url": .string("https://tts.example.invalid/disabled?text={encodedText}"),
            "enabled": .bool(false)
        ])
        let emptyURLHTTPReadAloudEngine = TtsEngineConfig(raw: [
            "name": .string("Empty URL Reader HTTP TTS"),
            "url": .string(""),
            "enabled": .bool(true)
        ])
        let activeHTTPReadAloudEngine = TtsEngineConfig(raw: [
            "name": .string("Reader HTTP TTS"),
            "url": .string("https://tts.example.invalid/read?text={encodedText}&speed={speed}"),
            "method": .string("GET"),
            "enabled": .bool(true)
        ])
        let readAloudTtsPlanner = ReaderReadAloudTtsAudioPlanner()
        let httpTtsUtterances = [
            SpeechUtterance(id: "blank", title: "HTTP TTS", text: "   "),
            SpeechUtterance(id: "punctuation", title: "HTTP TTS", text: "？！…"),
            SpeechUtterance(id: "line", title: "HTTP TTS", text: "hello reader tts", speed: 1.4)
        ]
        let httpTtsPreloadUtterances = [
            SpeechUtterance(id: "next-blank", title: "Next HTTP TTS", text: "   "),
            SpeechUtterance(id: "next-punctuation", title: "Next HTTP TTS", text: "——"),
            SpeechUtterance(id: "next-0", title: "Next HTTP TTS", text: "next chapter first", speed: 1.4),
            SpeechUtterance(id: "next-1", title: "Next HTTP TTS", text: "next chapter second", speed: 1.4)
        ]
        let streamHTTPPlan = try expectValue(
            readAloudTtsPlanner.plan(
                engines: [disabledHTTPReadAloudEngine, emptyURLHTTPReadAloudEngine, activeHTTPReadAloudEngine],
                utterances: httpTtsUtterances,
                streamReadAloudAudio: true,
                preloadOnlyUtterances: httpTtsPreloadUtterances
            ),
            "Reader read aloud should create HTTP TTS stream plan"
        )
        try expect(streamHTTPPlan.mode == .stream, "Reader read aloud HTTP TTS stream mode mismatch")
        try expect(streamHTTPPlan.items.map(\.utteranceID) == ["punctuation", "line"], "Reader read aloud HTTP TTS should skip blank text but keep silent punctuation")
        try expect(
            streamHTTPPlan.preloadOnlyItems.map(\.utteranceID) == ["next-punctuation", "next-0", "next-1"],
            "Reader read aloud HTTP TTS should keep next-chapter items preload-only"
        )
        try expect(
            streamHTTPPlan.items.first?.usesSilentAudio == true
                && streamHTTPPlan.items.first?.request.url == "https://tts.example.invalid/read?text=&speed=1",
            "Reader read aloud HTTP TTS punctuation request should become silent"
        )
        try expect(
            streamHTTPPlan.items.last?.request.url == "https://tts.example.invalid/read?text=hello%20reader%20tts&speed=1.4",
            "Reader read aloud HTTP TTS request URL mismatch"
        )
        try expect(
            streamHTTPPlan.preloadOnlyItems.first?.usesSilentAudio == true
                && streamHTTPPlan.preloadOnlyItems.first?.request.url == "https://tts.example.invalid/read?text=&speed=1",
            "Reader read aloud HTTP TTS preload punctuation request should become silent"
        )
        try expect(
            streamHTTPPlan.preloadOnlyItems.dropFirst().first?.request.url == "https://tts.example.invalid/read?text=next%20chapter%20first&speed=1.4",
            "Reader read aloud HTTP TTS preload request URL mismatch"
        )
        let cachedHTTPPlan = try expectValue(
            readAloudTtsPlanner.plan(
                engines: [activeHTTPReadAloudEngine],
                utterances: httpTtsUtterances,
                streamReadAloudAudio: false,
                preloadOnlyUtterances: httpTtsPreloadUtterances
            ),
            "Reader read aloud should create HTTP TTS cached plan"
        )
        try expect(cachedHTTPPlan.mode == .downloadCache, "Reader read aloud HTTP TTS cached mode mismatch")
        try expect(cachedHTTPPlan.items.map(\.request) == streamHTTPPlan.items.map(\.request), "Reader read aloud HTTP TTS requests should not depend on playback mode")
        try expect(
            cachedHTTPPlan.preloadOnlyItems.map(\.request) == streamHTTPPlan.preloadOnlyItems.map(\.request),
            "Reader read aloud HTTP TTS preload requests should not depend on playback mode"
        )
        try expect(
            readAloudTtsPlanner.plan(
                engines: [disabledHTTPReadAloudEngine, emptyURLHTTPReadAloudEngine],
                utterances: httpTtsUtterances,
                streamReadAloudAudio: true
            ) == nil,
            "Reader read aloud should not create HTTP TTS plan without an enabled URL"
        )
        try expect(
            ReaderReadAloudRatePolicy.effectiveRate(customRate: 1.6, followsSystem: true) == 1.0
                && ReaderReadAloudRatePolicy.effectiveRate(customRate: 1.6, followsSystem: false) == 1.6,
            "Reader read aloud follow-system rate mismatch"
        )
        let idleReadAloudController = ReaderReadAloudController(queue: SpeechPlaybackQueue(utterances: currentPageUtterances))
        idleReadAloudController.setRate(1.6)
        try expect(idleReadAloudController.status == .idle, "ReaderReadAloudController idle rate update should not start playback")
        let pausedReloadReadAloudController = ReaderReadAloudController(config: speechConfig)
        pausedReloadReadAloudController.play(currentPageUtterances, startsPaused: true)
        try expect(
            pausedReloadReadAloudController.status == .paused,
            "ReaderReadAloudController config reload should be able to replace queue without starting playback"
        )
        try expect(
            pausedReloadReadAloudController.queue.currentIndex == 0,
            "ReaderReadAloudController paused config reload should keep a current utterance"
        )
        try expect(
            pausedReloadReadAloudController.lastErrorMessage == nil,
            "ReaderReadAloudController paused config reload should not invoke unsupported platform speech"
        )
        viewModel.setPageIndex(0)
        viewModel.handleTap(x: 90, y: 50, width: 100, height: 100)
        try expect(viewModel.pagingState.pageIndex == 1, "TextReaderViewModel tap next mismatch")
        let liveSnapshot = viewModel.positionSnapshot(
            chapterIndex: 3,
            bookAuthor: "Reader Author",
            readAt: "1234567890"
        )
        try expect(liveSnapshot.pageIndex == 1, "TextReaderViewModel position snapshot page mismatch")
        try expect(liveSnapshot.pageCount == viewModel.pagingState.pageCount, "TextReaderViewModel position snapshot page count mismatch")
        try expect(liveSnapshot.bookTitle == "Reader Synthetic Book", "TextReaderViewModel position snapshot book title mismatch")
        try expect(liveSnapshot.readAt == "1234567890", "TextReaderViewModel position snapshot read time mismatch")
        viewModel.handleTap(x: 50, y: 50, width: 100, height: 100)
        try expect(viewModel.pagingState.isControlsVisible, "TextReaderViewModel center tap controls mismatch")
        viewModel.handleSwipe(deltaX: 40, deltaY: 0)
        try expect(viewModel.pagingState.pageIndex == 0, "TextReaderViewModel swipe previous mismatch")
        _ = TextReaderView(
            viewModel: viewModel,
            isChangingBookSource: true,
            onChangeBookSource: {},
            isRestoringBookSource: true,
            onRestoreBookSource: {},
            showsCustomButton: true,
            onCustomButton: {},
            onLongCustomButton: {},
            onShowReaderLog: {}
        )
    }
}

func testBookshelfReaderLifecycleResolver() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
        "bookSourceName": .string("Reader Callback Source"),
        "bookSourceUrl": .string("https://reader-callback.example.invalid/source"),
        "enabled": .bool(true),
        "eventListener": .bool(true),
        "ruleContent": .object([
            "callBackJs": .string("java.log(event + ':' + chapter.title)")
        ])
    ]), storageID: "reader-callback-source")
    let book = ShelfBook(
        id: "reader-callback-book",
        title: "Reader Callback Book",
        author: "Reader Author",
        sourceID: "https://reader-callback.example.invalid/source",
        sourceName: "Reader Callback Source",
        bookURL: "https://reader-callback.example.invalid/book/1",
        kind: "Reader Kind",
        customTag: "Reader Custom Tag",
        variable: .object(["custom": .string("1")]),
        rawAndroidJSON: .object([
            "tocURL": .string("https://reader-callback.example.invalid/toc"),
            "type": .number(0),
            "unknownBookCallbackField": .string("preserved")
        ]),
        latestChapterTitle: "Chapter 4"
    )
    try repository.saveShelfBook(book)
    _ = try repository.saveReaderProgress(ReaderProgressEnvelope(raw: [
        "id": .string("https://reader-callback.example.invalid/book/old"),
        "bookUrl": .string("https://reader-callback.example.invalid/book/old"),
        "name": .string("Reader Callback Book"),
        "author": .string("Reader Author"),
        "durChapterIndex": .number(2),
        "durChapterPos": .number(64),
        "durChapterTitle": .string("Chapter 3"),
        "durChapterTime": .string("2026-07-05T09:00:00Z")
    ]))

    let chapter = SourceChapter(
        title: "Chapter 4",
        url: "https://reader-callback.example.invalid/chapter/4",
        order: 3,
        isVIP: true,
        tag: "updated today",
        wordCount: "2000",
        variable: .object(["chapterCustom": .string("yes")]),
        imageURL: "https://reader-callback.example.invalid/chapter/4.jpg",
        baseURL: "https://reader-callback.example.invalid/toc"
    )
    let readerChapters = [
        SourceChapter(
            title: "Chapter 3",
            url: "https://reader-callback.example.invalid/chapter/3",
            order: 2
        ),
        chapter
    ]
    var resolver = BookshelfReaderLifecycleResolver(repository: repository)
    let startPlan = try expectValue(
        resolver.startRead(book: book, chapter: chapter),
        "Reader lifecycle start should create callback plan"
    )
    try expect(startPlan.event == .startRead, "Reader lifecycle start event mismatch")
    try expect(
        startPlan.chapter?.objectValue?["title"] == .string("Chapter 4"),
        "Reader lifecycle start chapter payload mismatch"
    )
    try expect(
        startPlan.chapter?.objectValue?["isVip"] == .bool(true),
        "Reader lifecycle start should preserve Android chapter VIP flag"
    )
    try expect(
        startPlan.chapter?.objectValue?["wordCount"] == .string("2000"),
        "Reader lifecycle start should preserve Android chapter word count"
    )
    try expect(
        startPlan.chapter?.objectValue?["baseUrl"] == .string("https://reader-callback.example.invalid/toc"),
        "Reader lifecycle start should expose Android chapter baseUrl"
    )
    try expect(
        resolver.lastCallbackExecutionResult?.succeeded == true,
        "Reader lifecycle start should execute callback"
    )

    let addBookShelfPlan = try expectValue(
        resolver.addBookShelf(book: book, chapter: chapter, chapters: readerChapters),
        "Reader lifecycle add-to-shelf should create callback plan"
    )
    try expect(addBookShelfPlan.event == .addBookShelf, "Reader lifecycle add-to-shelf event mismatch")
    try expect(
        resolver.lastCallbackExecutionResult?.succeeded == true,
        "Reader lifecycle add-to-shelf should execute callback"
    )
    let inheritedAddProgress = try expectValue(
        try repository.readerProgressRecords().first { $0.id == "https://reader-callback.example.invalid/book/1" },
        "Reader lifecycle add-to-shelf should inherit existing progress"
    )
    try expect(inheritedAddProgress.chapterIndex == 2, "Reader lifecycle add-to-shelf inherited chapter mismatch")
    try expect(inheritedAddProgress.chapterPosition == 64, "Reader lifecycle add-to-shelf inherited position mismatch")
    try expect(
        resolver.trace.events.contains {
            $0.message == "◇继承阅读进度:https://reader-callback.example.invalid/book/1"
        },
        "Reader lifecycle add-to-shelf should trace inherited progress"
    )
    let storedReaderBookAfterAdd = try expectValue(
        try repository.shelfBook(bookURL: "https://reader-callback.example.invalid/book/1"),
        "Reader lifecycle add-to-shelf stored book missing"
    )
    let storedReaderRawAfterAdd = try expectValue(
        storedReaderBookAfterAdd.rawAndroidJSON?.objectValue,
        "Reader lifecycle add-to-shelf raw Android JSON missing"
    )
    try expect(
        storedReaderRawAfterAdd["durChapterIndex"] == .number(2),
        "Reader lifecycle add-to-shelf should sync inherited Android chapter index to shelf book"
    )
    try expect(
        storedReaderRawAfterAdd["durChapterPos"] == .number(64),
        "Reader lifecycle add-to-shelf should sync inherited Android chapter position to shelf book"
    )
    try expect(
        storedReaderRawAfterAdd["durChapterTitle"] == .string("Chapter 3"),
        "Reader lifecycle add-to-shelf should sync inherited Android chapter title to shelf book"
    )
    let storedReaderChapters = try repository.shelfBookChapters(
        bookID: book.id,
        sourceID: "https://reader-callback.example.invalid/source"
    )
    try expect(
        storedReaderChapters.map(\.chapterTitle) == ["Chapter 3", "Chapter 4"],
        "Reader lifecycle add-to-shelf should persist current chapter list like Android"
    )
    try expect(
        resolver.trace.events.contains { $0.message == "◇已保存目录:2章" },
        "Reader lifecycle add-to-shelf should trace saved chapter list"
    )

    let temporaryBook = ShelfBook(
        id: "reader-temporary-book",
        title: "Temporary Reader Book",
        author: "Reader Author",
        sourceID: "https://reader-callback.example.invalid/source",
        sourceName: "Reader Callback Source",
        bookURL: "https://reader-callback.example.invalid/book/temp",
        rawAndroidJSON: .object([
            "type": .number(Double(BookshelfAddToShelfPromptResolver.androidNotShelfTypeMask + 8)),
            "unknownBookCallbackField": .string("temporary-preserved")
        ])
    )
    var temporaryResolver = BookshelfReaderLifecycleResolver(repository: repository)
    let temporaryAddPlan = try expectValue(
        temporaryResolver.addBookShelf(book: temporaryBook, chapter: chapter),
        "Reader lifecycle temporary add-to-shelf should create callback plan"
    )
    try expect(temporaryAddPlan.event == .addBookShelf, "Reader lifecycle temporary add event mismatch")
    let storedTemporaryBook = try expectValue(
        try repository.shelfBook(bookURL: "https://reader-callback.example.invalid/book/temp"),
        "Reader lifecycle temporary add-to-shelf book missing"
    )
    try expect(
        storedTemporaryBook.rawAndroidJSON?.objectValue?["type"] == .number(8),
        "Reader lifecycle add-to-shelf should clear only Android notShelf bit"
    )
    try expect(
        temporaryAddPlan.book?.objectValue?["type"] == .number(8),
        "Reader lifecycle add-to-shelf callback should receive shelved Android type"
    )
    try expect(
        storedTemporaryBook.rawAndroidJSON?.objectValue?["unknownBookCallbackField"] == .string("temporary-preserved"),
        "Reader lifecycle add-to-shelf should preserve unknown raw Android fields"
    )
    try expect(
        temporaryResolver.trace.events.contains { $0.message == "◇清除未入架标记" },
        "Reader lifecycle add-to-shelf should trace clearing Android notShelf bit"
    )

    let saveResult = try resolver.saveRead(
        book: book,
        progress: ReaderProgressEnvelope(raw: [
            "durChapterIndex": .number(3),
            "durChapterPos": .number(128),
            "durChapterTitle": .string("Chapter 4"),
            "durChapterTime": .string("1234567890")
        ])
    )
    try expect(
        saveResult.progressID == "https://reader-callback.example.invalid/book/1",
        "Reader lifecycle save should store progress by book URL"
    )
    try expect(saveResult.callbackPlan?.event == .saveRead, "Reader lifecycle save event mismatch")
    try expect(saveResult.callbackPlan?.result == "1234567890", "Reader lifecycle save result mismatch")
    try expect(
        saveResult.callbackPlan?.book?.objectValue?["name"] == .string("Reader Callback Book"),
        "Reader lifecycle save book payload mismatch"
    )
    try expect(
        saveResult.callbackPlan?.book?.objectValue?["originName"] == .string("Reader Callback Source"),
        "Reader lifecycle save should expose Android originName"
    )
    try expect(
        saveResult.callbackPlan?.book?.objectValue?["tocUrl"] == .string("https://reader-callback.example.invalid/toc"),
        "Reader lifecycle save should expose Android tocUrl alias"
    )
    try expect(
        saveResult.callbackPlan?.book?.objectValue?["unknownBookCallbackField"] == .string("preserved"),
        "Reader lifecycle save should preserve unknown Android book fields"
    )
    try expect(
        saveResult.callbackPlan?.book?.objectValue?["variable"]?.objectValue?["custom"] == .string("1"),
        "Reader lifecycle save should expose Android book variable"
    )
    try expect(
        saveResult.callbackPlan?.chapter?.objectValue?["index"] == .number(3),
        "Reader lifecycle save chapter payload mismatch"
    )
    try expect(
        saveResult.callbackExecutionResult?.succeeded == true,
        "Reader lifecycle save should execute callback"
    )
    let storedProgress = try expectValue(
        try repository.readerProgressRecords(bookTitle: "Reader Callback Book", author: "Reader Author")
            .first { $0.id == saveResult.progressID },
        "Reader lifecycle saved progress missing"
    )
    try expect(storedProgress.chapterPosition == 128, "Reader lifecycle saved position mismatch")
    try expect(storedProgress.readAt == "1234567890", "Reader lifecycle should store Android milliseconds read time")
    let readBook = try expectValue(
        try repository.shelfBook(bookURL: "https://reader-callback.example.invalid/book/1"),
        "Reader lifecycle shelf book missing after save"
    )
    try expect(readBook.lastReadAt == "1234567890", "Reader lifecycle should update shelf last read time")

    let isoSaveResult = try resolver.saveRead(
        book: readBook,
        progress: ReaderProgressEnvelope(raw: [
            "durChapterIndex": .number(3),
            "durChapterPos": .number(256),
            "durChapterTitle": .string("Chapter 4"),
            "durChapterTime": .string("2026-07-05T08:10:00Z")
        ]),
        chapter: chapter
    )
    try expect(
        isoSaveResult.callbackPlan?.result == "1783239000000",
        "Reader lifecycle should convert ISO read time to Android milliseconds"
    )
    try expect(
        isoSaveResult.progress.readAt == "1783239000000",
        "Reader lifecycle should normalize saved ISO read time to Android milliseconds"
    )
    let lifecycleSavePolicy = BookshelfReaderLifecycleSavePolicy()
    try expect(
        !lifecycleSavePolicy.shouldForceSave(phase: .active),
        "Reader lifecycle should not force save while active"
    )
    try expect(
        lifecycleSavePolicy.shouldForceSave(phase: .inactive),
        "Reader lifecycle should force save when app becomes inactive like Android onPause"
    )
    try expect(
        lifecycleSavePolicy.shouldForceSave(phase: .background),
        "Reader lifecycle should force save when app enters background"
    )

    let endPlan = try expectValue(
        resolver.endRead(book: book, chapter: chapter),
        "Reader lifecycle end should create callback plan"
    )
    try expect(endPlan.event == .endRead, "Reader lifecycle end event mismatch")
    try expect(
        resolver.lastCallbackExecutionResult?.succeeded == true,
        "Reader lifecycle end should execute callback"
    )
    try expect(
        resolver.trace.events.map(\.message).filter { $0.hasPrefix("书源回调计划:") } == [
            "书源回调计划:startRead",
            "书源回调计划:addBookShelf",
            "书源回调计划:saveRead",
            "书源回调计划:saveRead",
            "书源回调计划:endRead"
        ],
        "Reader lifecycle should expose callback plans in trace"
    )
    try expect(
        resolver.trace.events.map(\.message).filter { $0.hasPrefix("书源回调执行完成:") } == [
            "书源回调执行完成:startRead",
            "书源回调执行完成:addBookShelf",
            "书源回调执行完成:saveRead",
            "书源回调执行完成:saveRead",
            "书源回调执行完成:endRead"
        ],
        "Reader lifecycle should expose callback execution in trace"
    )
}

func testReaderAdvancedGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("reader-advanced.seed", subdirectory: "Fixtures/golden"))
    guard let input = fixture["input"], let expected = fixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid reader advanced golden fixture")
    }

    let actual = try readerAdvancedGoldenSummary(input: input)
    try expect(
        CompatibilityGoldenSuite().diff(expected: expected, actual: actual, kind: .field).isEmpty,
        "Reader advanced golden fixture should not report diff"
    )
}

func testReaderProgressResumePlan() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("reader-resume.seed", subdirectory: "Fixtures/golden"))
    guard
        let input = fixture["input"]?.objectValue,
        let progressObjects = input["progressRecords"]?.arrayValue?.compactMap(\.objectValue),
        let chapterObjects = input["chapters"]?.arrayValue?.compactMap(\.objectValue),
        let render = input["render"]?.objectValue,
        let expectedPlan = fixture["androidExpected"]?.objectValue?["plan"]?.objectValue
    else {
        throw SmokeTestError.failed("Invalid reader resume golden fixture")
    }

    let records = progressObjects.map(ReaderProgressEnvelope.init(raw:))
    let chapters = chapterObjects.enumerated().map { index, object in
        SourceChapter(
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
    let options = ReaderRenderOptions(
        charactersPerLine: render["charactersPerLine"]?.numberValue.map(Int.init) ?? 24,
        linesPerPage: render["linesPerPage"]?.numberValue.map(Int.init) ?? 18
    )
    let rendered = ReaderTextRenderer().render(document: document, options: options)
    let resolver = ReaderProgressResumeResolver()
    let plan = try expectValue(
        resolver.plan(records: records, bookTitle: "Resume Synthetic Book", author: "Resume Author", chapters: chapters, renderedChapter: rendered),
        "Reader resume plan missing"
    )

    try expect(plan.bookTitle == expectedPlan["bookTitle"]?.stringValue, "Reader resume title mismatch")
    try expect(plan.bookAuthor == expectedPlan["bookAuthor"]?.stringValue, "Reader resume author mismatch")
    try expect(plan.chapterIndex == expectedPlan["chapterIndex"]?.numberValue.map(Int.init), "Reader resume chapter index mismatch")
    try expect(plan.chapterTitle == expectedPlan["chapterTitle"]?.stringValue, "Reader resume chapter title mismatch")
    try expect(plan.chapterURL == expectedPlan["chapterURL"]?.stringValue, "Reader resume chapter URL mismatch")
    try expect(plan.chapterPosition == expectedPlan["chapterPosition"]?.numberValue.map(Int.init), "Reader resume position mismatch")
    try expect(plan.pageIndex == expectedPlan["pageIndex"]?.numberValue.map(Int.init), "Reader resume page index mismatch")
    try expect(plan.pageCount == expectedPlan["pageCount"]?.numberValue.map(Int.init), "Reader resume page count mismatch")
    try expect(plan.progress == expectedPlan["progress"]?.numberValue, "Reader resume progress mismatch")
    try expect(plan.readAt == expectedPlan["readAt"]?.stringValue, "Reader resume read time mismatch")
    try expect(plan.isChapterClamped == expectedPlan["isChapterClamped"]?.boolValue, "Reader resume chapter clamp mismatch")
    try expect(plan.isPositionClamped == expectedPlan["isPositionClamped"]?.boolValue, "Reader resume position clamp mismatch")

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    for record in records {
        _ = try repository.saveReaderProgress(record)
    }
    let storedRecords = try repository.readerProgressRecords(bookTitle: "Resume Synthetic Book", author: "Resume Author")
    let storedPlan = resolver.plan(records: storedRecords, bookTitle: "Resume Synthetic Book", author: "Resume Author", chapters: chapters, renderedChapter: rendered)

    try expect(storedRecords.count == 2, "Reader resume repository should preserve records")
    try expect(storedPlan == plan, "Stored reader resume plan mismatch")
    let syncBook = ShelfBook(
        id: "resume-sync-book",
        title: "Resume Synthetic Book",
        author: "Resume Author",
        sourceID: "resume-source",
        sourceName: "Resume Source",
        bookURL: "https://resume.example.invalid/book"
    )
    let syncResolver = ReaderProgressSyncResolver()
    let syncRestorePlan = try expectValue(
        syncResolver.restorePlan(
            from: storedRecords,
            book: syncBook,
            chapters: chapters,
            renderedChapter: rendered
        ),
        "Reader progress sync restore plan missing"
    )
    try expect(syncRestorePlan == plan, "Reader progress sync restore plan mismatch")
    let coveredProgress = syncResolver.coverProgress(
        ReaderProgressEnvelope(snapshot: ReaderPositionSnapshot(
            bookTitle: "Old Title",
            bookAuthor: "Old Author",
            chapterTitle: "Covered Chapter",
            chapterIndex: 1,
            pageIndex: 0,
            pageCount: 2,
            chapterPosition: 8,
            progress: 0.5,
            readAt: "999"
        )),
        book: syncBook
    )
    try expect(coveredProgress.raw["bookUrl"] == .string("https://resume.example.invalid/book"), "Reader progress cover bookUrl mismatch")
    try expect(coveredProgress.raw["bookName"] == .string("Resume Synthetic Book"), "Reader progress cover bookName mismatch")
    try expect(coveredProgress.raw["author"] == .string("Resume Author"), "Reader progress cover author mismatch")
    let autoSyncPolicy = ReaderAutoProgressSyncPolicy()
    try expect(
        autoSyncPolicy.action(
            phase: .active,
            isInBookshelf: true,
            settings: .androidDefault
        ) == .none,
        "Reader auto progress sync should not run while active"
    )
    try expect(
        autoSyncPolicy.action(
            phase: .inactive,
            isInBookshelf: true,
            settings: .androidDefault
        ) == .uploadLocal,
        "Reader auto progress sync should upload local progress with Android default settings"
    )
    try expect(
        autoSyncPolicy.action(
            phase: .background,
            isInBookshelf: true,
            settings: ReaderProgressSyncSettings(syncBookProgress: true, syncBookProgressPlus: true)
        ) == .syncRemote,
        "Reader auto progress sync should use enhanced sync when syncBookProgressPlus is enabled"
    )
    try expect(
        autoSyncPolicy.action(
            phase: .inactive,
            isInBookshelf: true,
            settings: ReaderProgressSyncSettings(syncBookProgress: false, syncBookProgressPlus: true)
        ) == .none,
        "Reader auto progress sync should respect disabled syncBookProgress"
    )
    try expect(
        autoSyncPolicy.action(
            phase: .inactive,
            isInBookshelf: false,
            settings: .androidDefault
        ) == .none,
        "Reader auto progress sync should skip books outside bookshelf like Android ReadBook.inBookshelf"
    )

    let numberShiftChapters = (0..<12).map { index in
        let title: String
        switch index {
        case 9:
            title = "第九章 插入章节"
        case 10:
            title = "第10章 新标题"
        default:
            title = "第\(index + 1)章 占位\(index + 1)"
        }
        return SourceChapter(title: title, url: "https://reader.example.invalid/shift/\(index)", order: index)
    }
    let numberShiftPlan = resolver.plan(
        progress: ReaderProgressEnvelope(raw: [
            "bookName": .string("Resume Synthetic Book"),
            "author": .string("Resume Author"),
            "durChapterIndex": .number(9),
            "durChapterPos": .number(3),
            "durChapterTitle": .string("第十章 旧标题")
        ]),
        chapters: numberShiftChapters
    )
    try expect(numberShiftPlan.chapterIndex == 10, "Reader resume should match Android chapter number remap")
    try expect(numberShiftPlan.chapterTitle == "第10章 新标题", "Reader resume number remap title mismatch")
    try expect(numberShiftPlan.isChapterClamped, "Reader resume number remap should mark chapter as adjusted")

    let titleShiftChapters = [
        SourceChapter(title: "楔子", url: "https://reader.example.invalid/name/0", order: 0),
        SourceChapter(title: "雨夜", url: "https://reader.example.invalid/name/1", order: 1),
        SourceChapter(title: "旧城", url: "https://reader.example.invalid/name/2", order: 2),
        SourceChapter(title: "入局", url: "https://reader.example.invalid/name/3", order: 3),
        SourceChapter(title: "过渡", url: "https://reader.example.invalid/name/4", order: 4),
        SourceChapter(title: "风起青萍", url: "https://reader.example.invalid/name/5", order: 50)
    ]
    let titleShiftPlan = resolver.plan(
        progress: ReaderProgressEnvelope(raw: [
            "bookName": .string("Resume Synthetic Book"),
            "author": .string("Resume Author"),
            "durChapterIndex": .number(4),
            "durChapterPos": .number(7),
            "durChapterTitle": .string("风起青萍")
        ]),
        chapters: titleShiftChapters
    )
    try expect(titleShiftPlan.chapterIndex == 5, "Reader resume should match Android pure title remap")
    try expect(titleShiftPlan.chapterTitle == "风起青萍", "Reader resume pure title remap mismatch")

    let bracketAffixChapters = [
        SourceChapter(title: "楔子", url: "https://reader.example.invalid/affix/0", order: 0),
        SourceChapter(title: "青萍", url: "https://reader.example.invalid/affix/1", order: 1),
        SourceChapter(title: "旧城", url: "https://reader.example.invalid/affix/2", order: 2),
        SourceChapter(title: "入局", url: "https://reader.example.invalid/affix/3", order: 3),
        SourceChapter(title: "过渡", url: "https://reader.example.invalid/affix/4", order: 4)
    ]
    let bracketAffixPlan = resolver.plan(
        progress: ReaderProgressEnvelope(raw: [
            "bookName": .string("Resume Synthetic Book"),
            "author": .string("Resume Author"),
            "durChapterIndex": .number(4),
            "durChapterPos": .number(11),
            "durChapterTitle": .string("青萍【加更】")
        ]),
        chapters: bracketAffixChapters
    )
    try expect(bracketAffixPlan.chapterIndex == 1, "Reader resume should ignore Android-style bracket suffixes")
    try expect(bracketAffixPlan.chapterTitle == "青萍", "Reader resume bracket suffix remap title mismatch")

    let resumeOpenBookURL = "https://reader-resume-open.example.invalid/book"
    let resumeOpenFirstChapterURL = "https://reader-resume-open.example.invalid/chapter/1"
    let resumeOpenSecondChapterURL = "https://reader-resume-open.example.invalid/chapter/2"
    let resumeOpenSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Resume Open Source"),
        "bookSourceUrl": .string("https://reader-resume-open.example.invalid/source"),
        "enabled": .bool(true),
        "tocUrl": .string("{bookUrl}/toc"),
        "contentUrl": .string("{chapterUrl}"),
        "ruleBookInfo": .object([
            "name": .string("$.title")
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
    var resumeOpenResolver = BookshelfReadingLoadResolver(
        pipeline: SourcePipeline(transport: MockSourceTransport(responses: [
            resumeOpenBookURL: SourceResponse(bodyString: #"{"title":"Resume Synthetic Book"}"#),
            "\(resumeOpenBookURL)/toc": SourceResponse(bodyString: """
            {"chapters":[
              {"title":"第一章","url":"\(resumeOpenFirstChapterURL)"},
              {"title":"第二章","url":"\(resumeOpenSecondChapterURL)"}
            ]}
            """),
            resumeOpenSecondChapterURL: SourceResponse(bodyString: #"{"content":"第二章正文"}"#)
        ]))
    )
    let resumeOpenResult = try resumeOpenResolver.load(
        source: resumeOpenSource,
        bookURL: resumeOpenBookURL,
        progress: ReaderProgressEnvelope(raw: [
            "bookName": .string("Resume Synthetic Book"),
            "author": .string("Resume Author"),
            "durChapterIndex": .number(1),
            "durChapterPos": .number(12),
            "durChapterTitle": .string("第二章")
        ])
    )
    let resumeOpenRequests = resumeOpenResolver.pipeline.transport.capturedRequests.map(\.url)
    try expect(
        resumeOpenResult.selectedChapter?.url == resumeOpenSecondChapterURL,
        "Bookshelf reading load should open Android saved progress chapter"
    )
    try expect(
        resumeOpenResult.content?.text == "第二章正文",
        "Bookshelf reading load should load saved progress chapter content"
    )
    try expect(
        resumeOpenRequests == [resumeOpenBookURL, "\(resumeOpenBookURL)/toc", resumeOpenSecondChapterURL],
        "Bookshelf reading load should not request first chapter when saved progress points elsewhere"
    )
    try expect(
        resumeOpenResolver.pipeline.trace.events.contains { $0.message == "◇恢复阅读进度:第二章 @12" },
        "Bookshelf reading load progress trace missing"
    )

    let nextFallbackBookURL = "https://reader-next-fallback.example.invalid/book"
    let nextFallbackFirstChapterURL = "https://reader-next-fallback.example.invalid/chapter/1"
    let nextFallbackSecondChapterURL = "https://reader-next-fallback.example.invalid/chapter/2"
    let nextFallbackSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Next Fallback Source"),
        "bookSourceUrl": .string("https://reader-next-fallback.example.invalid/source"),
        "enabled": .bool(true),
        "tocUrl": .string("{bookUrl}/toc"),
        "contentUrl": .string("{chapterUrl}"),
        "ruleBookInfo": .object([
            "name": .string("$.title")
        ]),
        "ruleToc": .object([
            "chapterList": .string("$.chapters[*]"),
            "chapterName": .string("$.title"),
            "chapterUrl": .string("$.url")
        ]),
        "ruleContent": .object([
            "content": .string("js:nextChapterUrl")
        ])
    ])
    var nextFallbackResolver = BookshelfReadingLoadResolver(
        pipeline: SourcePipeline(transport: MockSourceTransport(responses: [
            nextFallbackBookURL: SourceResponse(bodyString: #"{"title":"Next Fallback Book"}"#),
            "\(nextFallbackBookURL)/toc": SourceResponse(bodyString: """
            {"chapters":[
              {"title":"第一章","url":"\(nextFallbackFirstChapterURL)"},
              {"title":"第二章","url":"\(nextFallbackSecondChapterURL)"}
            ]}
            """),
            nextFallbackSecondChapterURL: SourceResponse(bodyString: #"{"content":"ignored"}"#)
        ]))
    )
    let nextFallbackResult = try nextFallbackResolver.load(
        source: nextFallbackSource,
        bookURL: nextFallbackBookURL,
        progress: ReaderProgressEnvelope(raw: [
            "bookName": .string("Next Fallback Book"),
            "durChapterIndex": .number(1),
            "durChapterPos": .number(0),
            "durChapterTitle": .string("第二章")
        ])
    )
    try expect(
        nextFallbackResult.selectedChapter?.url == nextFallbackSecondChapterURL,
        "Bookshelf reading load nextChapterUrl fallback fixture should resume last chapter"
    )
    try expect(
        nextFallbackResult.content?.text == nextFallbackFirstChapterURL,
        "Bookshelf reading load should mirror Android nextChapterUrl fallback to first chapter"
    )
    try expect(
        nextFallbackResolver.pipeline.transport.capturedRequests.map(\.url) == [
            nextFallbackBookURL,
            "\(nextFallbackBookURL)/toc",
            nextFallbackSecondChapterURL
        ],
        "Bookshelf reading load nextChapterUrl fallback request order mismatch"
    )

    let savedTOCBookURL = "https://reader-resume-open.example.invalid/saved-toc-book"
    let savedTOCURL = "https://reader-resume-open.example.invalid/saved-toc"
    let savedTOCChapterURL = "https://reader-resume-open.example.invalid/saved-chapter/1"
    let savedTOCSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Saved TOC Open Source"),
        "bookSourceUrl": .string("https://reader-resume-open.example.invalid/source"),
        "enabled": .bool(true),
        "bookInfoUrl": .string("https://reader-resume-open.example.invalid/missing-detail"),
        "tocUrl": .string("{{tocUrl}}"),
        "contentUrl": .string("{chapterUrl}"),
        "ruleBookInfo": .object([
            "name": .string("$.title")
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
    let savedTOCBook = ShelfBook(
        id: "saved-toc-open-book",
        title: "Saved TOC Open Book",
        sourceID: "https://reader-resume-open.example.invalid/source",
        bookURL: savedTOCBookURL,
        rawAndroidJSON: .object(["tocUrl": .string(" \(savedTOCURL) ")])
    )
    var savedTOCResolver = BookshelfReadingLoadResolver(
        pipeline: SourcePipeline(transport: MockSourceTransport(responses: [
            savedTOCURL: SourceResponse(bodyString: """
            {"chapters":[{"title":"已存目录第一章","url":"\(savedTOCChapterURL)"}]}
            """),
            savedTOCChapterURL: SourceResponse(bodyString: #"{"content":"已存目录正文"}"#)
        ]))
    )
    let savedTOCResult = try savedTOCResolver.load(
        source: savedTOCSource,
        bookURL: savedTOCBookURL,
        tocURL: BookshelfBookInfoActionDefaults().tocURL(for: savedTOCBook)
    )
    try expect(
        savedTOCResult.bookInfo.tocURL == savedTOCURL,
        "Bookshelf reading load should expose Android saved tocUrl"
    )
    try expect(
        savedTOCResult.selectedChapter?.url == savedTOCChapterURL,
        "Bookshelf reading load should select first chapter from Android saved tocUrl"
    )
    try expect(
        savedTOCResult.content?.text == "已存目录正文",
        "Bookshelf reading load should load content from Android saved tocUrl"
    )
    try expect(
        savedTOCResolver.pipeline.transport.capturedRequests.map(\.url) == [
            savedTOCURL,
            savedTOCChapterURL
        ],
        "Bookshelf reading load should skip detail when Android tocUrl is already saved"
    )
    try expect(
        savedTOCResolver.pipeline.trace.events.contains { $0.message == "≡已获取目录链接,跳过详情页" },
        "Bookshelf reading load should trace Android saved tocUrl detail skip"
    )

    let volumeOnlyTOCURL = "https://reader-resume-open.example.invalid/volume-only-toc"
    let volumeOnlySource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Volume Only Open Source"),
        "bookSourceUrl": .string("https://reader-resume-open.example.invalid/source"),
        "enabled": .bool(true),
        "tocUrl": .string("{{tocUrl}}"),
        "ruleToc": .object([
            "chapterList": .string("$.chapters[*]"),
            "chapterName": .string("$.title"),
            "chapterUrl": .string("$.url"),
            "isVolume": .string("$.volume")
        ]),
        "ruleContent": .object([
            "content": .string("$.content")
        ])
    ])
    var volumeOnlyResolver = BookshelfReadingLoadResolver(
        pipeline: SourcePipeline(transport: MockSourceTransport(responses: [
            volumeOnlyTOCURL: SourceResponse(bodyString: """
            {"chapters":[
              {"title":"第一卷","url":"","volume":"true"},
              {"title":"第二卷","url":"","volume":"true"}
            ]}
            """)
        ]))
    )
    let volumeOnlyResult = try volumeOnlyResolver.load(
        source: volumeOnlySource,
        bookURL: "https://reader-resume-open.example.invalid/volume-only-book",
        tocURL: volumeOnlyTOCURL
    )
    try expect(volumeOnlyResult.selectedChapter == nil, "Bookshelf reading load should not select volume-only TOC rows")
    try expect(volumeOnlyResult.content == nil, "Bookshelf reading load should not request content for volume-only TOC rows")
    try expect(
        volumeOnlyResolver.pipeline.trace.events.contains {
            $0.message == "◇未找到可阅读章节" && $0.state == -1
        },
        "Bookshelf reading load should trace missing readable chapters"
    )
}

func testReaderBookmarkMergeResolver() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("bookmark-merge.seed", subdirectory: "Fixtures/golden"))
    guard
        let input = fixture["input"]?.objectValue,
        let bookmarkObjects = input["bookmarks"]?.arrayValue?.compactMap(\.objectValue),
        let expected = fixture["androidExpected"]?.objectValue,
        let expectedKeepLatest = expected["keepLatest"]?.objectValue,
        let expectedBookmarks = expectedKeepLatest["bookmarks"]?.arrayValue?.compactMap(\.objectValue),
        let expectedConflicts = expectedKeepLatest["conflicts"]?.arrayValue?.compactMap(\.objectValue),
        let expectedKeepAllCount = expected["keepAllCount"]?.numberValue.map(Int.init)
    else {
        throw SmokeTestError.failed("Invalid bookmark merge golden fixture")
    }

    let bookmarks = bookmarkObjects.map(ReaderBookmarkEnvelope.init(raw:))
    let resolver = ReaderBookmarkMergeResolver()
    let keepLatest = resolver.merge(bookmarks, policy: .keepLatest)
    let keepAll = resolver.merge(bookmarks, policy: .keepAll)

    try expect(keepLatest.bookmarks.count == expectedBookmarks.count, "Bookmark merge result count mismatch")
    try expect(keepLatest.conflicts.count == expectedConflicts.count, "Bookmark merge conflict count mismatch")
    try expect(keepAll.bookmarks.count == expectedKeepAllCount, "Bookmark merge keep-all count mismatch")

    let firstMerged = try expectValue(
        keepLatest.bookmarks.first { $0.chapterPosition == 42 },
        "Bookmark merge missing duplicate group result"
    )
    let secondMerged = try expectValue(
        keepLatest.bookmarks.first { $0.chapterPosition == 80 },
        "Bookmark merge missing independent bookmark"
    )
    let expectedFirst = expectedBookmarks[0]
    let expectedSecond = expectedBookmarks[1]
    let expectedConflict = expectedConflicts[0]

    try expect(firstMerged.bookTitle == expectedFirst["bookName"]?.stringValue, "Bookmark merge kept title mismatch")
    try expect(firstMerged.content == expectedFirst["content"]?.stringValue, "Bookmark merge kept note mismatch")
    try expect(firstMerged.createdAt == expectedFirst["time"]?.stringValue, "Bookmark merge kept time mismatch")
    try expect(
        firstMerged.raw["unknownCompatibilityField"] == .string("preserve-newer-bookmark"),
        "Bookmark merge should preserve kept raw fields"
    )
    try expect(secondMerged.content == expectedSecond["content"]?.stringValue, "Bookmark merge independent note mismatch")
    try expect(
        keepLatest.conflicts.first?.duplicateCount == expectedConflict["duplicateCount"]?.numberValue.map(Int.init),
        "Bookmark merge conflict duplicate count mismatch"
    )
    try expect(keepLatest.conflicts.first?.keptID == firstMerged.id, "Bookmark merge conflict kept id mismatch")

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    for bookmark in bookmarks {
        _ = try repository.saveReaderBookmark(bookmark)
    }
    let storedBookmarks = try repository.readerBookmarks()
    let storedMerge = resolver.merge(storedBookmarks, policy: .keepLatest)

    try expect(storedBookmarks.count == bookmarks.count, "Bookmark repository should preserve duplicate candidates")
    try expect(storedMerge == keepLatest, "Stored bookmark merge result mismatch")
}

func testReaderInteractionMapper() throws {
    let mapper = ReaderInteractionMapper()

    try expect(
        mapper.action(for: ReaderTapPoint(x: 10, y: 50, width: 100, height: 100), mode: .paged) == .previousPage,
        "Reader paged leading tap mismatch"
    )
    try expect(
        mapper.action(for: ReaderTapPoint(x: 90, y: 50, width: 100, height: 100), mode: .paged) == .nextPage,
        "Reader paged trailing tap mismatch"
    )
    try expect(
        mapper.action(for: ReaderTapPoint(x: 30, y: 50, width: 100, height: 100), mode: .paged) == .previousPage,
        "Reader Android 9-zone leading third tap mismatch"
    )
    try expect(
        mapper.action(for: ReaderTapPoint(x: 70, y: 50, width: 100, height: 100), mode: .paged) == .nextPage,
        "Reader Android 9-zone trailing third tap mismatch"
    )
    try expect(
        mapper.action(for: ReaderTapPoint(x: 50, y: 50, width: 100, height: 100), mode: .paged) == .toggleControls,
        "Reader paged center tap mismatch"
    )
    try expect(
        mapper.tapZone(for: ReaderTapPoint(x: 10, y: 10, width: 100, height: 100), mode: .paged) == .topLeft,
        "Reader paged tap zone top-left mismatch"
    )
    let customTapActions = ReaderTapActionMap(
        topLeft: .chapterList,
        topCenter: .previousPage,
        topRight: .nextPage,
        middleLeft: .previousPage,
        middleCenter: .search,
        middleRight: .nextPage,
        bottomLeft: .addBookmark,
        bottomCenter: .nextPage,
        bottomRight: .none
    )
    try expect(
        mapper.tapAction(
            for: ReaderTapPoint(x: 50, y: 50, width: 100, height: 100),
            mode: .paged,
            tapActions: customTapActions
        ) == .search,
        "Reader custom middle tap action mismatch"
    )
    try expect(
        mapper.tapAction(
            for: ReaderTapPoint(x: 10, y: 90, width: 100, height: 100),
            mode: .paged,
            tapActions: customTapActions
        ) == .addBookmark,
        "Reader custom bottom-left tap action mismatch"
    )
    try expect(
        ReaderTapAction.syncProgress.navigationAction == .none,
        "Reader sync-progress tap should not fall back to toggling controls"
    )
    try expect(
        ReaderActionMenuRouter.destination(
            isReadAloudActive: false,
            isAutoPageEnabled: false,
            isControlsVisible: false
        ) == .toggleControls,
        "Reader action menu should show normal controls by default"
    )
    try expect(
        ReaderActionMenuRouter.destination(
            isReadAloudActive: true,
            isAutoPageEnabled: true,
            isControlsVisible: false
        ) == .readAloudPanel,
        "Reader action menu should prioritize read-aloud panel"
    )
    try expect(
        ReaderActionMenuRouter.destination(
            isReadAloudActive: false,
            isAutoPageEnabled: true,
            isControlsVisible: false
        ) == .autoPagePanel,
        "Reader action menu should show auto-page panel while auto paging"
    )
    try expect(
        ReaderActionMenuRouter.destination(
            isReadAloudActive: true,
            isAutoPageEnabled: true,
            isControlsVisible: true
        ) == .toggleControls,
        "Reader action menu should keep visible controls dismissible"
    )
    let closeActionPolicy = ReaderCloseActionPolicy()
    try expect(
        closeActionPolicy.action(
            hasJumpRestorePoint: true,
            isReadAloudPlaying: true,
            isAutoPageEnabled: true
        ) == .promptRestore,
        "Reader close action should prompt restore before handling read aloud or auto page"
    )
    try expect(
        closeActionPolicy.action(
            hasJumpRestorePoint: false,
            isReadAloudPlaying: true,
            isAutoPageEnabled: true
        ) == .pauseReadAloud,
        "Reader close action should pause read aloud before stopping auto page"
    )
    try expect(
        closeActionPolicy.action(
            hasJumpRestorePoint: false,
            isReadAloudPlaying: false,
            isAutoPageEnabled: true
        ) == .stopAutoPage,
        "Reader close action should stop auto page before closing"
    )
    try expect(
        closeActionPolicy.action(
            hasJumpRestorePoint: false,
            isReadAloudPlaying: false,
            isAutoPageEnabled: false
        ) == .close,
        "Reader close action should close only after transient reader states are handled"
    )
    let chapterJumpPolicy = ReaderChapterProgressJumpPolicy()
    try expect(
        chapterJumpPolicy.decision(
            rawTargetIndex: 3,
            currentIndex: 1,
            chapterCount: 8,
            canUseChapterProgress: true,
            hasConfirmedChapterJump: false
        ) == .confirm(targetIndex: 3),
        "Reader chapter progress drag should ask for Android-style first jump confirmation"
    )
    try expect(
        chapterJumpPolicy.decision(
            rawTargetIndex: 3,
            currentIndex: 1,
            chapterCount: 8,
            canUseChapterProgress: true,
            hasConfirmedChapterJump: true
        ) == .jump(targetIndex: 3),
        "Reader chapter progress drag should jump after confirmation"
    )
    try expect(
        chapterJumpPolicy.decision(
            rawTargetIndex: 30,
            currentIndex: 1,
            chapterCount: 8,
            canUseChapterProgress: true,
            hasConfirmedChapterJump: false
        ) == .confirm(targetIndex: 7),
        "Reader chapter progress drag should clamp target chapter before confirmation"
    )
    try expect(
        chapterJumpPolicy.decision(
            rawTargetIndex: 1,
            currentIndex: 1,
            chapterCount: 8,
            canUseChapterProgress: true,
            hasConfirmedChapterJump: false
        ) == .ignore,
        "Reader chapter progress drag should ignore current chapter"
    )
    let pageProgressCommitPolicy = ReaderPageProgressCommitPolicy()
    try expect(
        pageProgressCommitPolicy.targetIndex(rawTargetIndex: 4, currentIndex: 1, pageCount: 10) == 4,
        "Reader page progress drag should commit target page on release"
    )
    try expect(
        pageProgressCommitPolicy.targetIndex(rawTargetIndex: 40, currentIndex: 1, pageCount: 10) == 9,
        "Reader page progress drag should clamp target page"
    )
    try expect(
        pageProgressCommitPolicy.targetIndex(rawTargetIndex: 1, currentIndex: 1, pageCount: 10) == nil,
        "Reader page progress drag should ignore current page"
    )
    try expect(
        pageProgressCommitPolicy.targetIndex(rawTargetIndex: 0, currentIndex: 0, pageCount: 0) == nil,
        "Reader page progress drag should ignore empty page ranges"
    )
    let lifecyclePolicy = ReaderLifecyclePolicy()
    try expect(
        lifecyclePolicy.shouldStopAutoPage(phase: .inactive, isAutoPageEnabled: true),
        "Reader lifecycle should stop auto page when app becomes inactive like Android onPause"
    )
    try expect(
        lifecyclePolicy.shouldStopAutoPage(phase: .background, isAutoPageEnabled: true),
        "Reader lifecycle should stop auto page when app enters background"
    )
    try expect(
        !lifecyclePolicy.shouldStopAutoPage(phase: .active, isAutoPageEnabled: true),
        "Reader lifecycle should keep auto page while active"
    )
    try expect(
        !lifecyclePolicy.shouldStopAutoPage(phase: .inactive, isAutoPageEnabled: false),
        "Reader lifecycle should not stop auto page when it is already disabled"
    )
    let screenIdlePolicy = ReaderScreenIdlePolicy()
    let screenIdleNow = Date(timeIntervalSinceReferenceDate: 1_000)
    try expect(
        screenIdlePolicy.decision(
            isAutoPageEnabled: true,
            readAloudWakeLock: false,
            isReadAloudPlaying: false,
            keepLightSeconds: 0,
            now: screenIdleNow
        ) == ReaderScreenIdleDecision(disablesIdleTimer: true),
        "Reader auto page should keep the screen awake indefinitely like Android screenTimeOut=-1"
    )
    let finiteKeepLightDecision = screenIdlePolicy.decision(
        isAutoPageEnabled: false,
        readAloudWakeLock: false,
        isReadAloudPlaying: false,
        keepLightSeconds: 60,
        now: screenIdleNow
    )
    try expect(
        finiteKeepLightDecision.disablesIdleTimer
            && finiteKeepLightDecision.deadline?.timeIntervalSinceReferenceDate == 1_060,
        "Reader keep-light preference should restore a finite screen timeout after auto page stops"
    )
    try expect(
        screenIdlePolicy.decision(
            isAutoPageEnabled: false,
            readAloudWakeLock: false,
            isReadAloudPlaying: false,
            keepLightSeconds: 0,
            now: screenIdleNow
        ) == ReaderScreenIdleDecision(disablesIdleTimer: false),
        "Reader keep-light zero should restore the system idle timer"
    )
    try expect(
        screenIdlePolicy.decision(
            isAutoPageEnabled: false,
            readAloudWakeLock: true,
            isReadAloudPlaying: true,
            keepLightSeconds: 0,
            now: screenIdleNow
        ) == ReaderScreenIdleDecision(disablesIdleTimer: true),
        "Reader read-aloud wake lock should still keep the screen awake while playing"
    )
    try expect(
        screenIdlePolicy.decision(
            isAutoPageEnabled: false,
            readAloudWakeLock: true,
            isReadAloudPlaying: false,
            keepLightSeconds: 0,
            now: screenIdleNow
        ) == ReaderScreenIdleDecision(disablesIdleTimer: false),
        "Reader paused read-aloud should not keep the screen awake without auto page or keep-light"
    )
    let autoPageVisualPolicy = ReaderAutoPageVisualPolicy()
    try expect(
        autoPageVisualPolicy.style(
            mode: .paged,
            isAutoPageEnabled: true,
            controlsVisible: false,
            hasActivePanel: false,
            progress: 0.5
        ) == .nextPageReveal,
        "Reader auto page should reveal next page in paged single-page mode"
    )
    try expect(
        autoPageVisualPolicy.style(
            mode: .verticalScroll,
            isAutoPageEnabled: true,
            controlsVisible: false,
            hasActivePanel: false,
            progress: 0.5
        ) == .progressOverlay,
        "Reader auto page should keep a progress overlay in vertical scroll mode"
    )
    try expect(
        autoPageVisualPolicy.style(
            mode: .paged,
            isDoublePage: true,
            isAutoPageEnabled: true,
            controlsVisible: false,
            hasActivePanel: false,
            progress: 0.5
        ) == .progressOverlay,
        "Reader auto page should avoid single-page reveal in double-page mode"
    )
    try expect(
        autoPageVisualPolicy.style(
            mode: .paged,
            usesEInkTheme: true,
            isAutoPageEnabled: true,
            controlsVisible: false,
            hasActivePanel: false,
            progress: 0.5
        ) == .none,
        "Reader auto page should match Android EInk mode by hiding sweep visuals"
    )
    try expect(
        autoPageVisualPolicy.style(
            mode: .paged,
            isAutoPageEnabled: true,
            controlsVisible: true,
            hasActivePanel: false,
            progress: 0.5
        ) == .none,
        "Reader auto page visual should hide while controls are visible"
    )
    let autoPageTickPolicy = ReaderAutoPageTickPolicy()
    let pagedTick = autoPageTickPolicy.decision(
        mode: .paged,
        isAutoPageEnabled: true,
        controlsVisible: false,
        hasActivePanel: false,
        elapsedSinceSchedule: 7.9,
        elapsedSinceLastTick: 0.5,
        interval: 8,
        viewportHeight: 640
    )
    try expect(!pagedTick.shouldAdvancePage, "Reader paged auto tick should wait for the configured interval")
    try expect(pagedTick.scrollOffset == 0, "Reader paged auto tick should not compute scroll offset")
    let pagedAdvanceTick = autoPageTickPolicy.decision(
        mode: .paged,
        isAutoPageEnabled: true,
        controlsVisible: false,
        hasActivePanel: false,
        elapsedSinceSchedule: 8,
        elapsedSinceLastTick: 0.5,
        interval: 8,
        viewportHeight: 640
    )
    try expect(pagedAdvanceTick.shouldAdvancePage, "Reader paged auto tick should advance at the configured interval")
    let scrollTick = autoPageTickPolicy.decision(
        mode: .verticalScroll,
        isAutoPageEnabled: true,
        controlsVisible: false,
        hasActivePanel: false,
        elapsedSinceSchedule: 1,
        elapsedSinceLastTick: 0.5,
        interval: 8,
        viewportHeight: 640
    )
    try expect(scrollTick.scrollOffset == 40, "Reader vertical auto tick should match Android scroll offset formula")
    try expect(scrollTick.progress == 0.125, "Reader vertical auto tick progress mismatch")
    let pausedTick = autoPageTickPolicy.decision(
        mode: .verticalScroll,
        isAutoPageEnabled: true,
        controlsVisible: true,
        hasActivePanel: false,
        elapsedSinceSchedule: 1,
        elapsedSinceLastTick: 0.5,
        interval: 8,
        viewportHeight: 640,
        currentProgress: 0.42
    )
    try expect(pausedTick.isPaused && pausedTick.scrollOffset == 0, "Reader auto tick should pause while reader chrome is visible")
    try expect(pausedTick.progress == 0.42, "Reader auto tick should preserve progress while paused like Android AutoPager")
    let interactingTick = autoPageTickPolicy.decision(
        mode: .verticalScroll,
        isAutoPageEnabled: true,
        controlsVisible: false,
        hasActivePanel: false,
        isUserInteracting: true,
        elapsedSinceSchedule: 6,
        elapsedSinceLastTick: 0.5,
        interval: 8,
        viewportHeight: 640,
        currentProgress: 0.35
    )
    try expect(
        interactingTick.isPaused && !interactingTick.shouldAdvancePage && interactingTick.scrollOffset == 0,
        "Reader auto tick should pause while the user is interacting like Android AutoPager.pause"
    )
    try expect(
        interactingTick.progress == 0.35,
        "Reader auto tick should preserve progress during user interaction"
    )
    let autoPagePauseSchedulePolicy = ReaderAutoPagePauseSchedulePolicy()
    let nextAutoPageDate = Date(timeIntervalSinceReferenceDate: 100)
    try expect(
        autoPagePauseSchedulePolicy.nextDateAfterPauseTick(
            currentNextDate: nextAutoPageDate,
            elapsedSinceLastTick: 0.5
        ).timeIntervalSinceReferenceDate == 100.5,
        "Reader auto page pause should defer next tick instead of resetting progress"
    )
    try expect(
        autoPagePauseSchedulePolicy.nextDateAfterPauseTick(
            currentNextDate: nextAutoPageDate,
            elapsedSinceLastTick: -1
        ).timeIntervalSinceReferenceDate == 100,
        "Reader auto page pause should ignore negative elapsed time"
    )
    let autoPageIntervalUpdatePolicy = ReaderAutoPageIntervalUpdatePolicy()
    let intervalUpdateNow = Date(timeIntervalSinceReferenceDate: 200)
    try expect(
        autoPageIntervalUpdatePolicy.clampedInterval(0) == 1,
        "Reader auto page speed should clamp to Android minimum"
    )
    try expect(
        autoPageIntervalUpdatePolicy.clampedInterval(46) == 30,
        "Reader auto page speed should clamp to the iOS slider maximum"
    )
    try expect(
        autoPageIntervalUpdatePolicy.nextDateAfterIntervalChange(
            progress: 0.25,
            newInterval: 20,
            now: intervalUpdateNow
        ).timeIntervalSinceReferenceDate == 215,
        "Reader auto page speed changes should preserve current progress like Android AutoPager"
    )
    try expect(
        autoPageIntervalUpdatePolicy.nextDateAfterIntervalChange(
            progress: 1.5,
            newInterval: 20,
            now: intervalUpdateNow
        ).timeIntervalSinceReferenceDate == 200,
        "Reader auto page speed update should clamp completed progress"
    )
    let displayCutoutPolicy = ReaderDisplayCutoutPaddingPolicy()
    let safeAreaInsets = ReaderSafeAreaInsets(top: 10, leading: 3, bottom: 4, trailing: 5)
    try expect(
        displayCutoutPolicy.additionalInsets(
            safeAreaInsets: safeAreaInsets,
            settings: ReaderInteractionSettings()
        ) == .zero,
        "Reader display cutout padding should be disabled by default"
    )
    try expect(
        displayCutoutPolicy.additionalInsets(
            safeAreaInsets: safeAreaInsets,
            settings: ReaderInteractionSettings(readBodyToDisplayCutout: false)
        ) == safeAreaInsets,
        "Reader display cutout layout should avoid cutout when read body extension is disabled"
    )
    try expect(
        displayCutoutPolicy.additionalInsets(
            safeAreaInsets: safeAreaInsets,
            settings: ReaderInteractionSettings(paddingDisplayCutouts: true)
        ) == ReaderSafeAreaInsets(top: 0, leading: 3, bottom: 4, trailing: 5),
        "Reader display cutout padding should keep top inset off while status bar is visible"
    )
    try expect(
        displayCutoutPolicy.additionalInsets(
            safeAreaInsets: safeAreaInsets,
            settings: ReaderInteractionSettings(hideStatusBar: true, paddingDisplayCutouts: true)
        ) == safeAreaInsets,
        "Reader display cutout padding should include top inset when status bar is hidden"
    )
    let barStylePolicy = ReaderBarStylePolicy()
    let pageStyle = ReaderDisplaySettings(textColorHex: "#123456", backgroundColorHex: "#ABCDEF")
    try expect(
        !barStylePolicy.style(
            displaySettings: pageStyle,
            interactionSettings: ReaderInteractionSettings()
        ).followsPage,
        "Reader bar style should not follow page by default"
    )
    try expect(
        barStylePolicy.style(
            displaySettings: pageStyle,
            interactionSettings: ReaderInteractionSettings(readBarStyleFollowPage: true)
        ) == ReaderBarStyle(followsPage: true, textColorHex: "#123456", backgroundColorHex: "#ABCDEF"),
        "Reader bar style should follow page colors when enabled"
    )
    try expect(
        barStylePolicy.style(
            displaySettings: ReaderDisplaySettings(
                textColorHex: "#EEEEEE",
                backgroundColorHex: "#00000000",
                darkStatusIcon: false
            ),
            interactionSettings: ReaderInteractionSettings(readBarStyleFollowPage: true)
        ) == ReaderBarStyle(followsPage: true, textColorHex: "#EEEEEE", backgroundColorHex: "#000000"),
        "Reader bar style should use the same opaque dark page backing as simulation curl"
    )
    try expect(
        !barStylePolicy.style(
            displaySettings: ReaderDisplaySettings(
                textColorHex: "#123456",
                backgroundColorHex: "#ABCDEF",
                backgroundImage: "reader-bg.png",
                backgroundType: .image
            ),
            interactionSettings: ReaderInteractionSettings(readBarStyleFollowPage: true)
        ).followsPage,
        "Reader bar style should not follow Android image backgrounds"
    )
    let chapterLinkOpenPolicy = ReaderChapterLinkOpenPolicy()
    try expect(
        chapterLinkOpenPolicy.action(readUrlInBrowser: false, hasWebURL: true) == .inAppWebView,
        "Reader chapter links should open in-app by default like Android"
    )
    try expect(
        chapterLinkOpenPolicy.action(readUrlInBrowser: true, hasWebURL: true) == .externalBrowser,
        "Reader Android readUrlInBrowser should open chapter links in browser"
    )
    try expect(
        chapterLinkOpenPolicy.action(readUrlInBrowser: true, hasWebURL: false) == .inspectOnly,
        "Reader chapter links without web URL should fall back to inspect-only"
    )
    let touchThresholdPolicy = ReaderTouchThresholdPolicy()
    try expect(
        touchThresholdPolicy.dragSlop(settings: ReaderInteractionSettings()) == ReaderTouchThresholdPolicy.defaultDragSlop,
        "Reader touch drag slop should use default when Android setting is zero"
    )
    try expect(
        touchThresholdPolicy.swipeSlop(settings: ReaderInteractionSettings(pageTouchSlop: 31)) == 31,
        "Reader touch swipe slop should use Android setting"
    )
    try expect(
        touchThresholdPolicy.clickEdgeInset(settings: ReaderInteractionSettings(pageTouchClick: 42)) == 42,
        "Reader touch click edge inset should use Android setting"
    )
    let tipVisibilityPolicy = ReaderTipVisibilityPolicy()
    try expect(
        tipVisibilityPolicy.isHeaderVisible(
            settings: ReaderTipSettings(headerMode: .hideWhenControlsVisible),
            hasHeaderTip: true,
            isStatusBarHidden: true
        ),
        "Reader Android default header tip mode should show when status bar is hidden"
    )
    try expect(
        !tipVisibilityPolicy.isHeaderVisible(
            settings: ReaderTipSettings(headerMode: .hideWhenControlsVisible),
            hasHeaderTip: true,
            isStatusBarHidden: false
        ),
        "Reader Android default header tip mode should hide when status bar is visible"
    )
    try expect(
        tipVisibilityPolicy.isHeaderVisible(
            settings: ReaderTipSettings(headerMode: .show),
            hasHeaderTip: true,
            isStatusBarHidden: false
        ),
        "Reader header tip show mode should ignore status bar visibility"
    )
    try expect(
        !tipVisibilityPolicy.isFooterVisible(
            settings: ReaderTipSettings(footerMode: .hide),
            hasFooterTip: true
        ),
        "Reader footer tip hide mode should hide footer"
    )
    let tipProgressFormatter = ReaderTipProgressFormatter()
    try expect(
        tipProgressFormatter.pageText(pageIndex: 0, pageCount: 12, isChapterCompleted: true) == "1/12",
        "Reader Android completed page tip format mismatch"
    )
    try expect(
        tipProgressFormatter.pageText(pageIndex: 0, pageCount: 12, isChapterCompleted: false) == "1/~12",
        "Reader Android incomplete page tip should mark estimated page count"
    )
    try expect(
        tipProgressFormatter.pageText(pageIndex: 0, pageCount: 0, isChapterCompleted: false) == "1/-",
        "Reader Android incomplete page tip should mark unknown page count"
    )
    try expect(
        tipProgressFormatter.progressText(
            chapterIndex: 0,
            chapterCount: 10,
            pageIndex: 0,
            pageCount: 10,
            fallbackProgress: 0
        ) == "1.0%",
        "Reader Android total progress tip should use chapter/page weighting"
    )
    try expect(
        tipProgressFormatter.progressText(
            chapterIndex: 999,
            chapterCount: 1000,
            pageIndex: 998,
            pageCount: 1000,
            fallbackProgress: 0
        ) == "99.9%",
        "Reader Android total progress tip should avoid premature 100 percent"
    )
    try expect(
        tipProgressFormatter.pageAndTotalText(
            pageIndex: 1,
            pageCount: 10,
            isChapterCompleted: false,
            progressText: "12.3%"
        ) == "2/~10  12.3%",
        "Reader Android page and total tip format mismatch"
    )
    let tipBatteryFormatter = ReaderTipBatteryFormatter()
    try expect(
        tipBatteryFormatter.batteryIconText(85) == "85",
        "Reader Android battery icon text should omit percent sign"
    )
    try expect(
        tipBatteryFormatter.batteryPercentageText(85) == "85%",
        "Reader Android battery percentage text mismatch"
    )
    try expect(
        tipBatteryFormatter.timeBatteryIconText(time: "09:30", batteryPercentage: 85) == "09:30  85",
        "Reader Android time+battery icon text should use double-space separator"
    )
    try expect(
        tipBatteryFormatter.timeBatteryPercentageText(time: "09:30", batteryPercentage: 85) == "09:30 85%",
        "Reader Android time+battery percentage text mismatch"
    )
    try expect(
        tipBatteryFormatter.batteryPercentageText(140) == "100%",
        "Reader battery percentage should clamp high values"
    )
    try expect(
        tipBatteryFormatter.batteryIconText(-8) == "0",
        "Reader battery percentage should clamp low values"
    )
    let edgeInsetMapper = ReaderInteractionMapper(configuration: ReaderTapZoneConfiguration(edgeInset: 12))
    try expect(
        edgeInsetMapper.tapZone(
            for: ReaderTapPoint(x: 6, y: 50, width: 100, height: 100),
            mode: .paged
        ) == .middleCenter,
        "Reader touch click inset should keep edge taps out of side zones"
    )
    try expect(
        edgeInsetMapper.tapZone(
            for: ReaderTapPoint(x: 14, y: 50, width: 100, height: 100),
            mode: .paged
        ) == .middleLeft,
        "Reader touch click inset should preserve side zones after inset"
    )
    let imageClickPolicy = ReaderImageClickPolicy()
    try expect(
        imageClickPolicy.singleTapAction(mode: .preview) == .preview,
        "Reader image preview click mode should preview on single tap"
    )
    try expect(
        imageClickPolicy.singleTapAction(mode: .default, hasClickURL: true) == .openURL,
        "Reader Android default image click mode should open image click target"
    )
    try expect(
        imageClickPolicy.singleTapAction(mode: .default, hasClickURL: false) == .passThrough,
        "Reader Android default image click mode should pass through images without click targets"
    )
    try expect(
        imageClickPolicy.singleTapAction(
            mode: .compatibleLegacy,
            hasClickURL: false,
            canOpenLegacyImageURL: true
        ) == .openURL,
        "Reader image compatible click mode should open a usable legacy image URL"
    )
    try expect(
        imageClickPolicy.singleTapAction(
            mode: .compatibleLegacy,
            hasClickURL: false,
            canOpenLegacyImageURL: false
        ) == .passThrough,
        "Reader image compatible click mode should pass through without a usable URL"
    )
    try expect(
        imageClickPolicy.singleTapAction(mode: .disabled) == .passThrough,
        "Reader image disabled click mode should pass taps through"
    )
    try expect(
        imageClickPolicy.singleTapAction(mode: .doubleTap) == .consumeOnly
            && imageClickPolicy.doubleTapAction(mode: .doubleTap, hasClickURL: true) == .openURL
            && imageClickPolicy.doubleTapAction(mode: .doubleTap, hasClickURL: false) == .passThrough,
        "Reader image double-tap mode should consume single taps and open click targets on double tap"
    )
    let scrollPageAnimationPolicy = ReaderScrollPageAnimationPolicy()
    try expect(
        !scrollPageAnimationPolicy.shouldAnimate(
            action: .nextPage,
            settings: ReaderInteractionSettings(mode: .verticalScroll, noAnimScrollPage: true)
        ),
        "Reader Android no-anim scroll page should disable scroll page animation"
    )
    try expect(
        scrollPageAnimationPolicy.shouldAnimate(
            action: .nextPage,
            settings: ReaderInteractionSettings(mode: .paged, noAnimScrollPage: true)
        ),
        "Reader Android no-anim scroll page should not disable paged animation"
    )
    try expect(
        scrollPageAnimationPolicy.shouldAnimate(
            action: .toggleControls,
            settings: ReaderInteractionSettings(mode: .verticalScroll, noAnimScrollPage: true)
        ),
        "Reader Android no-anim scroll page should not disable non-page actions"
    )
    let textSelectionMenuPolicy = ReaderTextSelectionMenuPolicy()
    try expect(
        !textSelectionMenuPolicy.showsAllActions(settings: ReaderInteractionSettings()),
        "Reader text selection menu should collapse by default like Android"
    )
    try expect(
        textSelectionMenuPolicy.showsMoreToggle(settings: ReaderInteractionSettings()),
        "Reader text selection menu should show more toggle when collapsed"
    )
    try expect(
        textSelectionMenuPolicy.showsAllActions(settings: ReaderInteractionSettings(expandTextMenu: true)),
        "Reader Android expandTextMenu should show all selection actions"
    )
    try expect(
        textSelectionMenuPolicy.showsAllActions(settings: ReaderInteractionSettings(), transientExpanded: true),
        "Reader text selection menu transient more state should show all actions"
    )
    try expect(
        textSelectionMenuPolicy.clearsSelectionAfterAction(),
        "Reader text selection menu actions should cancel selection after action like Android"
    )
    let textSelectionAvailabilityPolicy = ReaderTextSelectionAvailabilityPolicy()
    try expect(
        textSelectionAvailabilityPolicy.isSelectionEnabled(userEnabled: true, isAutoPageEnabled: false),
        "Reader text selection should follow the user setting when auto page is stopped"
    )
    try expect(
        !textSelectionAvailabilityPolicy.isSelectionEnabled(userEnabled: true, isAutoPageEnabled: true),
        "Reader auto page should temporarily disable text selection like Android AutoPager.start"
    )
    try expect(
        !textSelectionAvailabilityPolicy.isSelectionEnabled(userEnabled: false, isAutoPageEnabled: false),
        "Reader text selection should stay disabled when the user setting is off"
    )
    let textSelectionDismissalPolicy = ReaderTextSelectionDismissalPolicy()
    try expect(
        textSelectionDismissalPolicy.shouldConsumePageTap(
            startedWithSelection: true,
            deltaX: 2,
            deltaY: 3,
            swipeSlop: 16
        ),
        "Reader selected-text page tap should only clear selection like Android ReadView"
    )
    try expect(
        !textSelectionDismissalPolicy.shouldConsumePageTap(
            startedWithSelection: true,
            deltaX: 24,
            deltaY: 0,
            swipeSlop: 16
        ),
        "Reader selected-text swipe should still allow page movement after clearing selection"
    )
    try expect(
        !textSelectionDismissalPolicy.shouldConsumePageTap(
            startedWithSelection: false,
            deltaX: 2,
            deltaY: 3,
            swipeSlop: 16
        ),
        "Reader normal page tap should not be consumed by selection dismissal"
    )
    try expect(
        ReaderContentSelectSpeakMode(androidValue: 1) == .fromSelection
            && ReaderContentSelectSpeakMode(androidValue: 0).toggled == .fromSelection
            && ReaderContentSelectSpeakMode(androidValue: 99) == .selection,
        "Reader content selection read-aloud mode should match Android contentReadAloudMod"
    )
    let readAloudRemoteCommandPolicy = ReaderReadAloudRemoteCommandPolicy()
    try expect(
        readAloudRemoteCommandPolicy.navigationTarget(for: .next, mediaButtonPerNext: false) == .paragraph
            && readAloudRemoteCommandPolicy.navigationTarget(for: .previous, mediaButtonPerNext: true) == .chapter
            && readAloudRemoteCommandPolicy.navigationTarget(for: .play, mediaButtonPerNext: true) == nil,
        "Reader mediaButtonPerNext should switch media previous/next between paragraph and chapter"
    )
    try expect(
        readAloudRemoteCommandPolicy.canStartReadAloud(
            command: .play,
            status: .idle,
            readAloudByMediaButton: true
        ),
        "Reader media play should start read aloud when Android media-button read aloud is enabled"
    )
    try expect(
        !readAloudRemoteCommandPolicy.canStartReadAloud(
            command: .play,
            status: .idle,
            readAloudByMediaButton: false
        ),
        "Reader media play should not start read aloud when Android media-button read aloud is disabled"
    )
    try expect(
        !readAloudRemoteCommandPolicy.canStartReadAloud(
            command: .pause,
            status: .idle,
            readAloudByMediaButton: true
        ),
        "Reader non-play media commands should not start read aloud"
    )
    let readAloudInterruptionPolicy = ReaderReadAloudInterruptionPolicy()
    var readAloudInterruptionState = ReaderReadAloudInterruptionState()
    try expect(
        readAloudInterruptionPolicy.decision(
            for: .audioFocusTransientLoss,
            status: .playing,
            ignoreAudioFocus: false,
            pauseReadAloudWhilePhoneCalls: false,
            state: &readAloudInterruptionState
        ) == .pause,
        "Reader audio focus transient loss should pause read aloud like Android"
    )
    try expect(
        readAloudInterruptionPolicy.decision(
            for: .audioFocusGain,
            status: .paused,
            ignoreAudioFocus: false,
            pauseReadAloudWhilePhoneCalls: false,
            state: &readAloudInterruptionState
        ) == .resume,
        "Reader audio focus gain should resume read aloud after transient pause"
    )
    readAloudInterruptionState = ReaderReadAloudInterruptionState()
    try expect(
        readAloudInterruptionPolicy.decision(
            for: .audioFocusTransientLoss,
            status: .playing,
            ignoreAudioFocus: true,
            pauseReadAloudWhilePhoneCalls: false,
            state: &readAloudInterruptionState
        ) == .none,
        "Reader ignoreAudioFocus should ignore audio focus changes like Android"
    )
    try expect(
        readAloudInterruptionPolicy.observesPhoneCalls(
            ignoreAudioFocus: true,
            pauseReadAloudWhilePhoneCalls: true
        ),
        "Reader phone-call listener should only activate when Android ignoreAudioFocus call-pause mode is enabled"
    )
    try expect(
        readAloudInterruptionPolicy.decision(
            for: .phoneRinging,
            status: .playing,
            ignoreAudioFocus: true,
            pauseReadAloudWhilePhoneCalls: true,
            state: &readAloudInterruptionState
        ) == .pause,
        "Reader phone ringing should pause read aloud when Android call-pause mode is enabled"
    )
    try expect(
        readAloudInterruptionPolicy.decision(
            for: .phoneIdle,
            status: .paused,
            ignoreAudioFocus: true,
            pauseReadAloudWhilePhoneCalls: true,
            state: &readAloudInterruptionState
        ) == .resume,
        "Reader phone idle should resume read aloud after call-pause mode paused it"
    )
    let doublePagePolicy = ReaderDoublePageLayoutPolicy()
    try expect(
        !doublePagePolicy.isDoublePage(
            settings: ReaderInteractionSettings(doublePageMode: .single),
            viewportWidth: 1_024,
            viewportHeight: 768
        ),
        "Reader Android double page single mode mismatch"
    )
    try expect(
        doublePagePolicy.isDoublePage(
            settings: ReaderInteractionSettings(doublePageMode: .double),
            viewportWidth: 390,
            viewportHeight: 844
        ),
        "Reader Android double page forced mode mismatch"
    )
    try expect(
        doublePagePolicy.isDoublePage(
            settings: ReaderInteractionSettings(doublePageMode: .landscape),
            viewportWidth: 1_024,
            viewportHeight: 768
        ),
        "Reader Android double page landscape mode mismatch"
    )
    try expect(
        !doublePagePolicy.isDoublePage(
            settings: ReaderInteractionSettings(mode: .verticalScroll, doublePageMode: .double),
            viewportWidth: 1_024,
            viewportHeight: 768
        ),
        "Reader Android double page should be disabled in scroll mode"
    )
    try expect(
        doublePagePolicy.isDoublePage(
            settings: ReaderInteractionSettings(doublePageMode: .tabletOrLandscape),
            viewportWidth: 768,
            viewportHeight: 1_024,
            isTablet: true
        ),
        "Reader Android double page tablet mode mismatch"
    )
    var spreadPaging = ReaderPagingState(pageCount: 5)
    spreadPaging.apply(.nextPage, step: 2)
    try expect(spreadPaging.pageIndex == 2, "Reader double page next step mismatch")
    spreadPaging.apply(.previousPage, step: 2)
    try expect(spreadPaging.pageIndex == 0, "Reader double page previous step mismatch")
    let adjacencyResolver = ReaderPageAdjacencyResolver()
    let chapterPages = [
        ReaderPage(
            index: 0,
            chapterTitle: "第一章",
            lines: [ReaderTextLine(pageIndex: 0, lineIndex: 0, text: "第一页")],
            progress: 0.5
        ),
        ReaderPage(
            index: 1,
            chapterTitle: "第一章",
            lines: [ReaderTextLine(pageIndex: 1, lineIndex: 0, text: "第二页")],
            progress: 1
        )
    ]
    let previousBoundaryPage = ReaderPage(
        index: -1,
        chapterTitle: "上一章",
        lines: [ReaderTextLine(pageIndex: -1, lineIndex: 0, text: "上一章末页")],
        progress: 1
    )
    let nextBoundaryPage = ReaderPage(
        index: 2,
        chapterTitle: "下一章",
        lines: [ReaderTextLine(pageIndex: 2, lineIndex: 0, text: "下一章首页")],
        progress: 0
    )
    try expect(
        adjacencyResolver.nextPage(after: 0, in: chapterPages, boundaryPage: nextBoundaryPage)?.text == "第二页",
        "Reader page adjacency should prefer current chapter next page"
    )
    try expect(
        adjacencyResolver.nextPage(after: 1, in: chapterPages, boundaryPage: nextBoundaryPage)?.text == "下一章首页",
        "Reader page adjacency should expose next chapter preview at boundary like Android"
    )
    try expect(
        adjacencyResolver.previousPage(before: 0, in: chapterPages, boundaryPage: previousBoundaryPage)?.text == "上一章末页",
        "Reader page adjacency should expose previous chapter preview at boundary like Android"
    )
    try expect(
        ReaderInteractionMapper().actionForSwipe(
            deltaX: -20,
            deltaY: 0,
            mode: .paged,
            minimumDistance: 31
        ) == .none,
        "Reader swipe should respect Android touch slop"
    )
    try expect(
        ReaderSelectedTextNormalizer.normalized("  第一行  \n\n  第二行  ") == "第一行\n\n第二行",
        "Reader selected text normalization should trim each line and preserve internal blank lines"
    )
    try expect(
        ReaderSelectedTextNormalizer.normalized(" \n  ") == "",
        "Reader selected text normalization should collapse whitespace-only selections"
    )
    try expect(
        mapper.action(for: ReaderTapPoint(x: 50, y: 10, width: 100, height: 100), mode: .verticalScroll) == .previousPage,
        "Reader vertical top tap mismatch"
    )
    try expect(
        mapper.action(for: ReaderTapPoint(x: 50, y: 90, width: 100, height: 100), mode: .verticalScroll) == .nextPage,
        "Reader vertical bottom tap mismatch"
    )
    try expect(
        mapper.action(for: ReaderTapPoint(x: 50, y: 30, width: 100, height: 100), mode: .verticalScroll) == .previousPage,
        "Reader Android vertical top third tap mismatch"
    )
    try expect(
        mapper.action(for: ReaderTapPoint(x: 50, y: 70, width: 100, height: 100), mode: .verticalScroll) == .nextPage,
        "Reader Android vertical bottom third tap mismatch"
    )
    try expect(mapper.actionForSwipe(deltaX: -40, deltaY: 2, mode: .paged) == .nextPage, "Reader paged swipe mismatch")
    try expect(mapper.actionForSwipe(deltaX: 0, deltaY: -40, mode: .verticalScroll) == .nextPage, "Reader vertical swipe mismatch")

    let verticalPositionResolver = ReaderVerticalScrollPositionResolver()
    try expect(
        verticalPositionResolver.visiblePageIndex(
            offsets: [
                ReaderVerticalScrollPageOffset(pageIndex: 0, minY: 0),
                ReaderVerticalScrollPageOffset(pageIndex: 1, minY: 720)
            ],
            currentPageIndex: 1
        ) == 0,
        "Reader vertical scroll should select page at viewport top"
    )
    try expect(
        verticalPositionResolver.visiblePageIndex(
            offsets: [
                ReaderVerticalScrollPageOffset(pageIndex: 0, minY: -721),
                ReaderVerticalScrollPageOffset(pageIndex: 1, minY: -1),
                ReaderVerticalScrollPageOffset(pageIndex: 2, minY: 719)
            ],
            currentPageIndex: 0
        ) == 1,
        "Reader vertical scroll should advance when next page crosses top"
    )
    try expect(
        verticalPositionResolver.visiblePageIndex(
            offsets: [
                ReaderVerticalScrollPageOffset(pageIndex: 0, minY: 24),
                ReaderVerticalScrollPageOffset(pageIndex: 1, minY: 744)
            ],
            currentPageIndex: 1
        ) == 0,
        "Reader vertical scroll should keep first page during top bounce"
    )
    try expect(
        verticalPositionResolver.visiblePageIndex(offsets: [], currentPageIndex: 2) == 2,
        "Reader vertical scroll should preserve current page without geometry"
    )

    let dragResolver = ReaderPageDragTurnResolver(minimumDistance: 18, completionFraction: 0.22)
    let simulationCurlPolicy = ReaderSimulationPageCurlPolicy()
    try expect(
        simulationCurlPolicy.curlEdge(for: .nextPage) == .trailing,
        "Reader simulation next turn should use Android right-edge page curl"
    )
    try expect(
        simulationCurlPolicy.curlEdge(for: .previousPage) == .leading,
        "Reader simulation previous turn should use Android opposite-edge page curl"
    )
    try expect(
        dragResolver.preview(deltaX: -12, deltaY: 0, width: 100, canMovePrevious: true, canMoveNext: true) == nil,
        "Reader page drag should ignore short movement"
    )
    let nextPreview = dragResolver.preview(
        deltaX: -30,
        deltaY: 2,
        width: 100,
        canMovePrevious: true,
        canMoveNext: true
    )
    try expect(nextPreview?.action == .nextPage, "Reader page drag next action mismatch")
    try expect(nextPreview?.progress == 0.3, "Reader page drag progress mismatch")
    try expect(dragResolver.completedAction(for: nextPreview) == .nextPage, "Reader page drag completion mismatch")
    try expect(
        dragResolver.completedAction(for: nextPreview, previousDeltaX: -35, currentDeltaX: -45) == .nextPage,
        "Reader page drag should complete while continuing next-page direction"
    )
    try expect(
        dragResolver.completedAction(for: nextPreview, previousDeltaX: -45, currentDeltaX: -35) == .none,
        "Reader page drag should cancel next-page turn when pulled back like Android"
    )
    let diagonalNextPreview = dragResolver.preview(
        deltaX: -30,
        deltaY: 80,
        width: 100,
        canMovePrevious: true,
        canMoveNext: true,
        startX: 90,
        startY: 20,
        height: 100
    )
    try expect(diagonalNextPreview?.action == .nextPage, "Reader page drag should allow Android-style diagonal simulation turns")
    let topCornerPreview = dragResolver.preview(
        deltaX: -30,
        deltaY: 2,
        width: 100,
        canMovePrevious: true,
        canMoveNext: true,
        startY: 10,
        height: 100
    )
    try expect(topCornerPreview?.verticalAnchor == 0, "Reader page drag top-corner simulation mismatch")
    try expect(
        topCornerPreview?.touchYRatio.map { abs($0 - 0.12) < 0.0001 } == true,
        "Reader page drag should keep top touch point for simulation"
    )
    let androidMiddleTopPreview = dragResolver.preview(
        deltaX: -30,
        deltaY: 8,
        width: 100,
        canMovePrevious: true,
        canMoveNext: true,
        startX: 90,
        startY: 45,
        height: 100
    )
    try expect(
        androidMiddleTopPreview?.touchXRatio.map { abs($0 - 0.6) < 0.0001 } == true,
        "Reader page drag should track horizontal touch point"
    )
    try expect(
        androidMiddleTopPreview?.touchYRatio.map { abs($0 - 0.01) < 0.0001 } == true,
        "Reader page drag should mirror Android upper-middle top corner"
    )
    let bottomCornerPreview = dragResolver.preview(
        deltaX: -30,
        deltaY: 2,
        width: 100,
        canMovePrevious: true,
        canMoveNext: true,
        startY: 90,
        height: 100
    )
    try expect(bottomCornerPreview?.verticalAnchor == 1, "Reader page drag bottom-corner simulation mismatch")
    let androidMiddleBottomPreview = dragResolver.preview(
        deltaX: -30,
        deltaY: -8,
        width: 100,
        canMovePrevious: true,
        canMoveNext: true,
        startX: 90,
        startY: 55,
        height: 100
    )
    try expect(
        androidMiddleBottomPreview?.touchYRatio.map { abs($0 - 0.999) < 0.0001 } == true,
        "Reader page drag should mirror Android lower-middle bottom corner"
    )
    let canceledPreview = dragResolver.preview(
        deltaX: 19,
        deltaY: 0,
        width: 100,
        canMovePrevious: true,
        canMoveNext: true
    )
    try expect(canceledPreview?.action == .previousPage, "Reader page drag previous action mismatch")
    let previousCompletedPreview = dragResolver.preview(
        deltaX: 30,
        deltaY: 0,
        width: 100,
        canMovePrevious: true,
        canMoveNext: true
    )
    try expect(
        dragResolver.completedAction(for: previousCompletedPreview, previousDeltaX: 25, currentDeltaX: 35) == .previousPage,
        "Reader page drag should complete while continuing previous-page direction"
    )
    try expect(
        dragResolver.completedAction(for: previousCompletedPreview, previousDeltaX: 35, currentDeltaX: 25) == .none,
        "Reader page drag should cancel previous-page turn when pulled back like Android"
    )
    let previousSimulationPreview = dragResolver.preview(
        deltaX: 30,
        deltaY: -20,
        width: 100,
        canMovePrevious: true,
        canMoveNext: true,
        startX: 10,
        startY: 20,
        height: 100
    )
    try expect(
        previousSimulationPreview?.touchYRatio.map { abs($0 - 0.999) < 0.0001 } == true,
        "Reader page drag previous simulation should use bottom corner"
    )
    try expect(dragResolver.completedAction(for: canceledPreview) == .none, "Reader page drag should cancel under threshold")
    try expect(
        dragResolver.preview(deltaX: -30, deltaY: 0, width: 100, canMovePrevious: true, canMoveNext: false) == nil,
        "Reader page drag should respect next boundary"
    )
    let nightPageBackground = ReaderPageBackgroundResolver.resolve(
        settings: ReaderDisplaySettings.default.togglingNightTheme()
    )
    try expect(
        nightPageBackground.baseColorHex == ReaderDisplaySettings.nightThemeBackgroundColorHex,
        "Reader simulation page curl should use night page background"
    )
    try expect(nightPageBackground.isDark, "Reader simulation night page background should be marked dark")
    let invalidDarkPageBackground = ReaderPageBackgroundResolver.resolve(settings: ReaderDisplaySettings(
        textColorHex: "#EEEEEE",
        backgroundColorHex: "invalid-dark-background",
        darkStatusIcon: true
    ))
    try expect(
        invalidDarkPageBackground.baseColorHex == ReaderDisplaySettings.nightThemeBackgroundColorHex,
        "Reader simulation page curl should not fall back to day yellow on dark pages"
    )
    try expect(invalidDarkPageBackground.isDark, "Reader simulation invalid dark page fallback should be dark")
    let customBlackPageBackground = ReaderPageBackgroundResolver.resolve(settings: ReaderDisplaySettings(
        textColorHex: "#CCCCCC",
        backgroundColorHex: "#000000",
        darkStatusIcon: false
    ))
    try expect(
        customBlackPageBackground.baseColorHex == "#000000",
        "Reader simulation page curl should preserve custom black page background"
    )
    try expect(customBlackPageBackground.isDark, "Reader simulation custom black page background should be dark")
    let customBlackDefaultChromePageBackground = ReaderPageBackgroundResolver.resolve(settings: ReaderDisplaySettings(
        textColorHex: ReaderDisplaySettings.dayThemeTextColorHex,
        backgroundColorHex: "#000000",
        darkStatusIcon: true
    ))
    try expect(
        customBlackDefaultChromePageBackground.baseColorHex == "#000000",
        "Reader simulation page curl should preserve black page background without using day yellow fallback"
    )
    let staleDayPaperDarkTextBackground = ReaderPageBackgroundResolver.resolve(settings: ReaderDisplaySettings(
        textColorHex: "#EEEEEE",
        backgroundColorHex: ReaderDisplaySettings.dayThemeBackgroundColorHex,
        darkStatusIcon: true
    ))
    try expect(
        staleDayPaperDarkTextBackground.baseColorHex == ReaderDisplaySettings.nightThemeBackgroundColorHex,
        "Reader simulation dark page curl should not expose stale day paper background"
    )
    let staleDayPaperMediumGrayTextBackground = ReaderPageBackgroundResolver.resolve(settings: ReaderDisplaySettings(
        textColorHex: "#777777",
        backgroundColorHex: ReaderDisplaySettings.dayThemeBackgroundColorHex,
        darkStatusIcon: true
    ))
    try expect(
        staleDayPaperMediumGrayTextBackground.baseColorHex == ReaderDisplaySettings.nightThemeBackgroundColorHex,
        "Reader simulation black page curl should not expose day paper behind medium gray night text"
    )
    let staleDayPaperDarkChromeBackground = ReaderPageBackgroundResolver.resolve(settings: ReaderDisplaySettings(
        textColorHex: ReaderDisplaySettings.dayThemeTextColorHex,
        backgroundColorHex: ReaderDisplaySettings.dayThemeBackgroundColorHex,
        darkStatusIcon: false
    ))
    try expect(
        staleDayPaperDarkChromeBackground.baseColorHex == ReaderDisplaySettings.nightThemeBackgroundColorHex,
        "Reader simulation dark chrome page curl should not expose stale day paper background"
    )
    let nightImagePageBackground = ReaderPageBackgroundResolver.resolve(settings: ReaderDisplaySettings(
        textColorHex: "#EEEEEE",
        backgroundColorHex: ReaderDisplaySettings.dayThemeBackgroundColorHex,
        backgroundImage: "night-paper.png",
        backgroundType: .image,
        darkStatusIcon: false
    ))
    try expect(
        nightImagePageBackground.baseColorHex == ReaderDisplaySettings.nightThemeBackgroundColorHex,
        "Reader simulation image page curl should not expose day yellow under dark pages"
    )
    try expect(nightImagePageBackground.isDark, "Reader simulation dark image page backing should be dark")
    try expect(
        nightImagePageBackground.imageSource == "night-paper.png",
        "Reader simulation dark image page curl should keep the background image"
    )
    let mediumGrayNightImagePageBackground = ReaderPageBackgroundResolver.resolve(settings: ReaderDisplaySettings(
        textColorHex: "#777777",
        backgroundColorHex: ReaderDisplaySettings.dayThemeBackgroundColorHex,
        backgroundImage: "black-paper.png",
        backgroundType: .image,
        darkStatusIcon: true
    ))
    try expect(
        mediumGrayNightImagePageBackground.baseColorHex == ReaderDisplaySettings.nightThemeBackgroundColorHex,
        "Reader simulation black image page curl should use dark backing under medium gray text"
    )
    try expect(
        mediumGrayNightImagePageBackground.imageSource == "black-paper.png",
        "Reader simulation black image page curl should keep the selected background image"
    )
    let mutedBlackImagePageBackground = ReaderPageBackgroundResolver.resolve(settings: ReaderDisplaySettings(
        textColorHex: "#666666",
        backgroundColorHex: ReaderDisplaySettings.dayThemeBackgroundColorHex,
        backgroundAlpha: 0.55,
        backgroundImage: "/reader/backgrounds/black-paper.png",
        backgroundType: .image,
        darkStatusIcon: true
    ))
    try expect(
        mutedBlackImagePageBackground.baseColorHex == ReaderDisplaySettings.nightThemeBackgroundColorHex,
        "Reader simulation black image page curl should not expose yellow backing under translucent dark backgrounds"
    )
    try expect(
        mutedBlackImagePageBackground.isDark,
        "Reader simulation black image page backing should stay dark for bottom curl gaps"
    )
    let chineseNightImagePageBackground = ReaderPageBackgroundResolver.resolve(settings: ReaderDisplaySettings(
        textColorHex: "#666666",
        backgroundColorHex: ReaderDisplaySettings.dayThemeBackgroundColorHex,
        backgroundAlpha: 0.6,
        backgroundImage: "/reader/backgrounds/%E9%BB%91%E8%89%B2%E5%A4%9C%E9%97%B4.png",
        backgroundType: .image,
        darkStatusIcon: true
    ))
    try expect(
        chineseNightImagePageBackground.baseColorHex == ReaderDisplaySettings.nightThemeBackgroundColorHex,
        "Reader simulation encoded Chinese black/night image should use dark page backing"
    )
    let anonymousBottomDarkImage = "data:image/png;filename=plain-background.png;base64,iVBORw0KGgoAAAANSUhEUgAAAAoAAAAKCAYAAACNMs+9AAAAGklEQVR4nGP49O72f2Iww8hUCAT/icRUVggAnyYizoDzlhMAAAAASUVORK5CYII="
    let anonymousBottomDarkPageBackground = ReaderPageBackgroundResolver.resolve(settings: ReaderDisplaySettings(
        textColorHex: "#666666",
        backgroundColorHex: ReaderDisplaySettings.dayThemeBackgroundColorHex,
        backgroundAlpha: 0.55,
        backgroundImage: anonymousBottomDarkImage,
        backgroundType: .image,
        darkStatusIcon: true
    ))
    try expect(
        anonymousBottomDarkPageBackground.baseColorHex == ReaderDisplaySettings.dayThemeBackgroundColorHex,
        "Reader core resolver should expose the previous anonymous image day backing gap"
    )
    try expect(
        ReaderBackgroundMeanColorSampler.bottomMeanColorHex(from: anonymousBottomDarkImage) == "#030303",
        "Reader Android-compatible background sampler should use the bottom image mean color"
    )
    try expect(
        ReaderBackgroundMeanColorSampler.pageBackingColorHex(for: anonymousBottomDarkPageBackground) == "#030303",
        "Reader simulation curl backing should use sampled black image bottom color instead of day yellow"
    )
    try expect(
        ReaderBackgroundMeanColorSampler.pageBackingIsDark(for: anonymousBottomDarkPageBackground),
        "Reader simulation sampled image backing should be marked dark"
    )
    try expect(
        ReaderBackgroundMeanColorSampler.pageBackingCacheKey(for: anonymousBottomDarkPageBackground).contains("mean:#030303"),
        "Reader simulation sampled image backing should invalidate cached page surfaces"
    )
    let dayImagePageBackground = ReaderPageBackgroundResolver.resolve(settings: ReaderDisplaySettings(
        textColorHex: ReaderDisplaySettings.dayThemeTextColorHex,
        backgroundColorHex: ReaderDisplaySettings.dayThemeBackgroundColorHex,
        backgroundImage: "day-paper.png",
        backgroundType: .image,
        backgroundBlur: 13,
        darkStatusIcon: true
    ))
    try expect(
        dayImagePageBackground.baseColorHex == ReaderDisplaySettings.dayThemeBackgroundColorHex,
        "Reader simulation day image page curl should keep the day backing color"
    )
    try expect(!dayImagePageBackground.isDark, "Reader simulation day image page backing should stay light")
    try expect(
        dayImagePageBackground.imageBlur == 13,
        "Reader simulation day image page curl should keep background image blur"
    )

    var state = ReaderPagingState(pageIndex: 0, pageCount: 2)
    state.apply(.previousPage)
    try expect(state.pageIndex == 0, "Reader paging should clamp previous")
    state.apply(.nextPage)
    state.apply(.nextPage)
    try expect(state.pageIndex == 1, "Reader paging should clamp next")
    state.apply(.toggleControls)
    try expect(state.isControlsVisible, "Reader paging controls toggle mismatch")
}

func testKeyboardAssistExecution() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("keyboard-assist.seed", subdirectory: "Fixtures/golden"))
    guard
        let input = fixture["input"]?.objectValue,
        let assistObjects = input["assists"]?.arrayValue?.compactMap(\.objectValue),
        let queryObjects = input["queries"]?.arrayValue?.compactMap(\.objectValue),
        let expected = fixture["androidExpected"]?.objectValue,
        let expectedObjects = expected["resolutions"]?.arrayValue?.compactMap(\.objectValue)
    else {
        throw SmokeTestError.failed("Invalid keyboard assist golden fixture")
    }

    let assists = assistObjects.map(KeyboardAssistEnvelope.init(raw:))
    let resolver = KeyboardAssistResolver()
    let ordered = resolver.orderedAssists(assists)

    try expect(ordered.first?.key == "Space", "Keyboard assist serial ordering mismatch")
    try expect(ordered.first?.isEnabled == false, "Keyboard assist enabled alias mismatch")
    try expect(
        ordered.first?.raw["unknownCompatibilityField"] == .string("preserve-disabled-keyboard-assist"),
        "Keyboard assist unknown field mismatch"
    )

    for (index, query) in queryObjects.enumerated() {
        let expected = expectedObjects[index]
        let key = try expectValue(query["key"]?.stringValue, "Keyboard assist query key missing")
        let type = query["type"]?.numberValue.map(Int.init)
        let resolution = resolver.resolution(forKey: key, type: type, assists: assists)
        let expectedAction = try expectValue(
            expected["action"]?.stringValue,
            "Keyboard assist expected action missing"
        )

        try expect(
            (resolution?.action ?? .none).rawValue == expectedAction,
            "Keyboard assist action mismatch for \(key)"
        )
        try expect(
            resolution?.serialNumber == expected["serialNumber"]?.numberValue.map(Int.init),
            "Keyboard assist serial mismatch for \(key)"
        )
    }

    try expect(
        resolver.action(forKey: "Arrow-Left", type: 1, assists: assists) == .previousPage,
        "Keyboard assist key normalization mismatch"
    )

    let inputPolicy = ReaderInputNavigationPolicy()
    try expect(
        inputPolicy.keyboardAction(forKey: "ArrowLeft") == .previousPage,
        "Reader input keyboard previous mismatch"
    )
    try expect(
        inputPolicy.keyboardAction(forKey: "Space") == .nextPage,
        "Reader input keyboard next mismatch"
    )
    try expect(
        inputPolicy.keyboardAction(forKey: "PageDown", isRepeat: true) == .none,
        "Reader input keyboard repeat should debounce by default"
    )
    try expect(
        inputPolicy.keyboardAction(
            forKey: "PageDown",
            isRepeat: true,
            settings: ReaderInteractionSettings(keyPageOnLongPress: true)
        ) == .nextPage,
        "Reader input keyboard long-press setting mismatch"
    )
    try expect(
        inputPolicy.keyboardAction(
            forKey: "Space",
            settings: ReaderInteractionSettings(customPreviousPageKeys: "Space")
        ) == .previousPage,
        "Reader input custom previous key should override default next key"
    )
    try expect(
        inputPolicy.keyboardAction(
            forKey: "PageUp",
            settings: ReaderInteractionSettings(customNextPageKeys: "92")
        ) == .nextPage,
        "Reader input custom next key should understand Android PageUp keyCode"
    )
    try expect(
        inputPolicy.keyboardAction(
            forKey: "PageUp",
            isRepeat: true,
            settings: ReaderInteractionSettings(customNextPageKeys: "92")
        ) == .none,
        "Reader input custom key repeat should respect long-press setting"
    )
    try expect(
        inputPolicy.keyboardAction(
            forKey: "Escape",
            settings: ReaderInteractionSettings(disableReturnKey: true)
        ) == .none,
        "Reader input keyboard disable return mismatch"
    )
    try expect(
        inputPolicy.keyboardAction(
            forKey: "Escape",
            settings: ReaderInteractionSettings(disableReturnKey: true),
            hasVisibleReaderMenu: true
        ) == .toggleControls,
        "Reader disabled return key should still handle Escape while a reader menu is visible like Android"
    )
    try expect(
        inputPolicy.keyboardAction(
            forKey: "Escape",
            settings: ReaderInteractionSettings(disableReturnKey: true),
            controlsVisible: true,
            hasVisibleReaderMenu: true
        ) == .toggleControls,
        "Reader disabled return key should allow Escape to close visible controls like Android menuLayoutIsVisible"
    )
    try expect(
        inputPolicy.keyboardAction(
            forKey: "Escape",
            settings: ReaderInteractionSettings(disableReturnKey: true),
            hasPendingReaderCloseAction: true
        ) == .toggleControls,
        "Reader disabled return key should still handle restore/read-aloud/auto-page before final close like Android"
    )
    try expect(
        inputPolicy.keyboardAction(
            forKey: "Escape",
            settings: ReaderInteractionSettings(customPreviousPageKeys: "Escape"),
            hasVisibleReaderMenu: true
        ) == .toggleControls,
        "Reader Escape key should keep close semantics before custom page-key mappings"
    )
    try expect(
        inputPolicy.keyboardAction(
            forKey: "Return",
            controlsVisible: true,
            hasVisibleReaderMenu: true
        ) == .none,
        "Reader Return key should not bypass visible controls as a close key"
    )
    let hardwareCloseKeyPolicy = ReaderHardwareCloseKeyPolicy()
    try expect(
        hardwareCloseKeyPolicy.shouldUseReaderCloseAction(
            key: "Escape",
            action: inputPolicy.keyboardAction(forKey: "Escape")
        ),
        "Reader Escape key should use Android-style reader close action"
    )
    try expect(
        hardwareCloseKeyPolicy.shouldUseReaderCloseAction(
            key: "Back",
            action: inputPolicy.keyboardAction(forKey: "Back")
        ),
        "Reader Back key should use Android-style reader close action"
    )
    try expect(
        !hardwareCloseKeyPolicy.shouldUseReaderCloseAction(
            key: "Return",
            action: inputPolicy.keyboardAction(forKey: "Return")
        ),
        "Reader Return key should keep toggling controls instead of closing"
    )
    try expect(
        inputPolicy.mouseWheelAction(deltaY: -1) == .nextPage
            && inputPolicy.mouseWheelAction(deltaY: 1) == .previousPage,
        "Reader input mouse wheel direction mismatch"
    )
    try expect(
        inputPolicy.mouseWheelAction(
            deltaY: -1,
            settings: ReaderInteractionSettings(mouseWheelPageEnabled: false)
        ) == .none,
        "Reader input mouse wheel setting mismatch"
    )
    let mouseWheelPagePolicy = ReaderMouseWheelPagePolicy()
    try expect(
        mouseWheelPagePolicy.shouldTurnPage(mode: .paged),
        "Reader mouse wheel should turn pages in paged mode like Android non-scroll ReadView"
    )
    try expect(
        !mouseWheelPagePolicy.shouldTurnPage(mode: .verticalScroll),
        "Reader mouse wheel should leave vertical scroll mode to scroll like Android isScroll branch"
    )
    try expect(
        inputPolicy.volumeKeyAction(
            direction: .down,
            isReadAloudPlaying: true,
            settings: ReaderInteractionSettings(volumeKeyPageDuringReadAloud: false)
        ) == .none,
        "Reader input volume key read-aloud setting mismatch"
    )
    try expect(
        inputPolicy.volumeKeyAction(
            direction: .up,
            isReadAloudPlaying: false,
            settings: ReaderInteractionSettings(volumeKeyPageEnabled: true)
        ) == .previousPage,
        "Reader input volume key previous mismatch"
    )
    let hardwareDebouncePolicy = ReaderHardwareInputDebouncePolicy()
    let hardwareNow = Date(timeIntervalSinceReferenceDate: 1_000)
    try expect(
        hardwareDebouncePolicy.debounceInterval(for: .key) == 0.6
            && hardwareDebouncePolicy.debounceInterval(for: .mouseWheel) == 0.2,
        "Reader hardware input debounce intervals should match Android keyPageDebounce"
    )
    try expect(
        hardwareDebouncePolicy.accepts(
            action: .nextPage,
            kind: .key,
            settings: ReaderInteractionSettings(),
            lastAcceptedAt: nil,
            now: hardwareNow
        ),
        "Reader hardware key should accept the first page action"
    )
    try expect(
        !hardwareDebouncePolicy.accepts(
            action: .nextPage,
            kind: .key,
            settings: ReaderInteractionSettings(),
            lastAcceptedAt: hardwareNow,
            now: hardwareNow.addingTimeInterval(0.5)
        ),
        "Reader hardware key should debounce repeated page actions like Android"
    )
    try expect(
        hardwareDebouncePolicy.accepts(
            action: .nextPage,
            kind: .key,
            settings: ReaderInteractionSettings(),
            lastAcceptedAt: hardwareNow,
            now: hardwareNow.addingTimeInterval(0.6)
        ),
        "Reader hardware key should allow page action after Android debounce window"
    )
    try expect(
        hardwareDebouncePolicy.accepts(
            action: .nextPage,
            kind: .key,
            settings: ReaderInteractionSettings(keyPageOnLongPress: true),
            lastAcceptedAt: hardwareNow,
            now: hardwareNow.addingTimeInterval(0.1)
        ),
        "Reader hardware key should skip debounce when Android keyPageOnLongPress is enabled"
    )
    try expect(
        !hardwareDebouncePolicy.accepts(
            action: .nextPage,
            kind: .mouseWheel,
            settings: ReaderInteractionSettings(),
            lastAcceptedAt: hardwareNow,
            now: hardwareNow.addingTimeInterval(0.1)
        ),
        "Reader mouse wheel should use Android shorter debounce window"
    )
    try expect(
        hardwareDebouncePolicy.accepts(
            action: .toggleControls,
            kind: .key,
            settings: ReaderInteractionSettings(),
            lastAcceptedAt: hardwareNow,
            now: hardwareNow
        ),
        "Reader non-page hardware actions should not be debounced"
    )
    let selectionCancellationPolicy = ReaderHardwareSelectionCancellationPolicy()
    try expect(
        selectionCancellationPolicy.allowsAction(
            .nextPage,
            hasActivePanel: true,
            activePanelIsTextSelection: true
        ),
        "Reader hardware page action should pass through text selection like Android keyPage"
    )
    try expect(
        selectionCancellationPolicy.allowsAction(
            .previousPage,
            hasActivePanel: true,
            activePanelIsTextSelection: true
        ),
        "Reader hardware previous page should pass through text selection like Android keyPage"
    )
    try expect(
        selectionCancellationPolicy.shouldClearSelectionBeforeAction(.nextPage),
        "Reader hardware page action should clear selected text like Android keyPage"
    )
    try expect(
        !selectionCancellationPolicy.shouldClearSelectionBeforeAction(.toggleControls),
        "Reader hardware non-page action should not clear selected text"
    )
    try expect(
        !selectionCancellationPolicy.allowsAction(
            .toggleControls,
            hasActivePanel: true,
            activePanelIsTextSelection: true
        ),
        "Reader hardware non-page action should stay blocked while text selection menu is active"
    )
    try expect(
        !selectionCancellationPolicy.allowsAction(
            .nextPage,
            hasActivePanel: true,
            activePanelIsTextSelection: false
        ),
        "Reader hardware page action should not bypass non-selection reader panels"
    )
}

func testReaderAppearanceRoundTripAndRepository() throws {
    let raw: [String: JSONValue] = [
        "id": .string("theme.synthetic"),
        "themeName": .string("Synthetic Theme"),
        "fontName": .string("System"),
        "fontSize": .number(18),
        "lineSpacing": .number(6),
        "letterSpacing": .number(0.15),
        "paragraphSpacing": .number(4),
        "paragraphIndent": .string("　　"),
        "textBold": .number(1),
        "underlineMode": .number(2),
        "titleMode": .number(1),
        "titleSize": .number(6),
        "titleTopSpacing": .number(7),
        "titleBottomSpacing": .number(8),
        "paddingTop": .number(12),
        "paddingBottom": .number(15),
        "paddingLeft": .number(13),
        "paddingRight": .number(14),
        "charactersPerLine": .number(12),
        "linesPerPage": .number(3),
        "delTag": .number(2),
        "adaptSpecialStyle": .bool(false),
        "textFullJustify": .bool(false),
        "textBottomJustify": .bool(false),
        "useZhLayout": .bool(true),
        "chineseConverterType": .number(2),
        "textColor": .string("#111111"),
        "textAccentColor": .string("#E53935"),
        "backgroundColor": .string("#FAFAFA"),
        "bgAlpha": .number(65),
        "bgStr": .string("#FAFAFA"),
        "bgType": .number(0),
        "darkStatusIcon": .bool(true),
        "textFont": .string("Serif"),
        "unknownCompatibilityField": .object(["mustPreserve": .bool(true)])
    ]
    let androidConfigRaw: [String: JSONValue] = [
        "id": .string("android.config.synthetic"),
        "name": .string("Android Config"),
        "underlineMode": .number(1),
        "titleSize": .number(9),
        "titleTopSpacing": .number(10),
        "titleBottomSpacing": .number(11),
        "paddingTop": .number(21),
        "paddingBottom": .number(24),
        "paddingLeft": .number(22),
        "paddingRight": .number(23),
        "pageAnim": .number(3),
        "pageAnimEInk": .number(4),
        "autoReadSpeed": .number(12),
        "progressBarBehavior": .string("chapter"),
        "brightnessAuto": .bool(false),
        "readBrightness": .number(128),
        "screenOrientation": .string("2"),
        "hideStatusBar": .bool(true),
        "hideNavigationBar": .bool(true),
        "keep_light": .string("-1"),
        "readBodyToLh": .bool(false),
        "paddingDisplayCutouts": .bool(true),
        "readBarStyleFollowPage": .bool(true),
        "showReadTitleAddition": .bool(false),
        "readUrlInBrowser": .bool(true),
        "pageTouchSlop": .number(31),
        "pageTouchClick": .number(42),
        "showBrightnessView": .bool(false),
        "brightnessVwPos": .bool(true),
        "clickImgWay": .string("2"),
        "doubleHorizontalPage": .string("3"),
        "noAnimScrollPage": .bool(true),
        "optimizeRender": .bool(true),
        "ttsSpeechRate": .number(7),
        "ttsTimer": .number(15),
        "readAloudByPage": .bool(true),
        "streamReadAloudAudio": .bool(true),
        "ttsFollowSys": .bool(false),
        "readAloudByMediaButton": .bool(true),
        "mediaButtonPerNext": .bool(true),
        "readAloudWakeLock": .bool(true),
        "ignoreAudioFocus": .bool(true),
        "pauseReadAloudWhilePhoneCalls": .bool(true),
        "contentReadAloudMod": .number(1),
        "selectText": .bool(false),
        "expandTextMenu": .bool(true),
        "adaptSpecialStyle": .bool(false),
        "textFullJustify": .bool(false),
        "textBottomJustify": .bool(false),
        "textColor": .string("#102030"),
        "bgStr": .string("/reader/backgrounds/paper.png"),
        "bgType": .number(2),
        "backgroundImgBlur": .number(12),
        "darkStatusIcon": .bool(false),
        "shareLayout": .bool(true),
        "textColorNight": .string("#C0C0C0"),
        "textAccentColorNight": .string("#DD4455"),
        "bgStrNight": .string("#020304"),
        "bgTypeNight": .number(0),
        "darkStatusIconNight": .bool(true),
        "textColorEInk": .string("#000001"),
        "textAccentColorEInk": .string("#000002"),
        "bgStrEInk": .string("eink-paper.png"),
        "bgTypeEInk": .number(2),
        "backgroundImgBlurEInk": .number(7),
        "darkStatusIconEInk": .bool(true),
        "bgAlpha": .number(55),
        "textAccentColor": .string("#AA1122"),
        "useZhLayout": .bool(true),
        "chineseConverterType": .number(1),
        "mouseWheelPage": .bool(false),
        "volumeKeyPage": .bool(false),
        "volumeKeyPageOnPlay": .bool(false),
        "keyPageOnLongPress": .bool(true),
        "prevKeyCodes": .string("92"),
        "nextKeyCodes": .string("62"),
        "disableReturnKey": .bool(true),
        "clickActionTopLeft": .number(10),
        "clickActionMiddleCenter": .number(11),
        "clickActionBottomRight": .number(-1),
        "tipHeaderLeft": .number(1),
        "tipHeaderRight": .number(2),
        "tipFooterLeft": .number(7),
        "tipFooterRight": .number(6),
        "headerPaddingTop": .number(2),
        "headerPaddingBottom": .number(3),
        "headerPaddingLeft": .number(4),
        "headerPaddingRight": .number(5),
        "footerPaddingTop": .number(6),
        "footerPaddingBottom": .number(7),
        "footerPaddingLeft": .number(8),
        "footerPaddingRight": .number(9),
        "showHeaderLine": .bool(true),
        "showFooterLine": .bool(false),
        "tipColor": .number(-16711936),
        "tipDividerColor": .number(0),
        "headerMode": .number(1),
        "footerMode": .number(0)
    ]
    let appearance = ReaderAppearanceEnvelope(raw: raw, kind: .theme)
    let roundTripped = try ReaderAppearanceEnvelope(data: appearance.exportedData(), kind: .theme)
    let androidConfig = ReaderAppearanceEnvelope(raw: androidConfigRaw, kind: .layout)
    let partialTheme = ReaderAppearanceEnvelope(raw: [
        "themeName": .string("Partial Theme"),
        "primaryColor": .string("#445566"),
        "backgroundColor": .string("#010203")
    ], kind: .theme)
    let baseDisplaySettings = ReaderDisplaySettings(
        fontSize: 25,
        lineSpacing: 12,
        letterSpacing: 0.25,
        paragraphSpacing: 7,
        paragraphIndent: 3,
        textColorHex: "#AAAAAA",
        textAccentColorHex: "#BBBBBB",
        backgroundColorHex: "#CCCCCC",
        backgroundAlpha: 0.72,
        backgroundImage: "/base/background.png",
        backgroundType: .image,
        fontName: "BaseFont",
        charactersPerLine: 29,
        linesPerPage: 15
    )
    let mergedPartialTheme = partialTheme.displaySettings(merging: baseDisplaySettings)
    let sharedLayoutBaseSettings = ReaderDisplaySettings(
        fontSize: 24,
        lineSpacing: 11,
        letterSpacing: 0.3,
        paragraphSpacing: 9,
        paragraphIndent: 4,
        textWeight: .thin,
        underlineMode: .dashed,
        pagePadding: 28,
        pagePaddingTop: 16,
        pagePaddingBottom: 17,
        pagePaddingLeading: 18,
        pagePaddingTrailing: 19,
        textColorHex: "#101010",
        textAccentColorHex: "#202020",
        backgroundColorHex: "#303030",
        backgroundAlpha: 0.37,
        fontName: "SharedLayoutFont",
        showsTitle: false,
        titleAlignment: .center,
        titleSize: 8,
        titleTopSpacing: 13,
        titleBottomSpacing: 14,
        charactersPerLine: 31,
        linesPerPage: 16,
        adaptsSpecialStyle: false,
        textFullJustify: false,
        textBottomJustify: false,
        useZhLayout: true,
        chineseConversionMode: .traditional,
        shareLayout: true
    )
    let sharedLayoutStyle = ReaderAppearanceEnvelope(raw: [
        "name": .string("Shared Layout Style"),
        "textSize": .number(31),
        "lineSpacingExtra": .number(15),
        "letterSpacing": .number(0.45),
        "paragraphSpacing": .number(3),
        "paddingLeft": .number(5),
        "paddingRight": .number(6),
        "titleMode": .number(0),
        "titleSize": .number(12),
        "charactersPerLine": .number(50),
        "linesPerPage": .number(30),
        "textFont": .string("StyleFont"),
        "textColor": .string("#121212"),
        "textAccentColor": .string("#343434"),
        "bgStr": .string("style-paper.png"),
        "bgType": .number(2),
        "bgAlpha": .number(20),
        "darkStatusIcon": .bool(false),
        "textColorNight": .string("#BBBBBB"),
        "bgStrNight": .string("#000000"),
        "bgTypeNight": .number(0)
    ], kind: .layout)
    let mergedSharedLayoutStyle = sharedLayoutStyle.displaySettings(
        merging: sharedLayoutBaseSettings,
        preservingSharedLayout: true
    )
    let mergedFullLayoutStyle = sharedLayoutStyle.displaySettings(
        merging: sharedLayoutBaseSettings,
        preservingSharedLayout: false
    )
    let sharedLayoutFontPreset = ReaderAppearanceEnvelope(raw: [
        "fontName": .string("PresetFont")
    ], kind: .font).displaySettings(
        merging: sharedLayoutBaseSettings,
        preservingSharedLayout: true
    )
    let partialReadConfig = ReaderAppearanceEnvelope(raw: [
        "name": .string("Partial Read Config"),
        "textSize": .number(22),
        "lineSpacingExtra": .number(9)
    ], kind: .layout)
    let mergedPartialReadConfig = partialReadConfig.displaySettings(merging: baseDisplaySettings)

    try expect(roundTripped.raw == appearance.raw, "Reader appearance raw JSON changed")
    try expect(roundTripped.name == "Synthetic Theme", "Reader appearance name mismatch")
    try expect(roundTripped.fontSize == 18, "Reader appearance font size mismatch")
    try expect(roundTripped.renderOptions.charactersPerLine == 12, "Reader appearance render option mismatch")
    try expect(roundTripped.renderOptions.removesHeadingTags, "Reader appearance render heading cleanup mismatch")
    try expect(!roundTripped.renderOptions.removesRubyAnnotations, "Reader appearance render ruby cleanup mismatch")
    try expect(!roundTripped.renderOptions.adaptsSpecialStyle, "Reader appearance render special style mismatch")
    try expect(!roundTripped.renderOptions.textFullJustify, "Reader appearance render text justify mismatch")
    try expect(!roundTripped.renderOptions.textBottomJustify, "Reader appearance render bottom justify mismatch")
    try expect(roundTripped.renderOptions.useZhLayout, "Reader appearance render Chinese layout mismatch")
    try expect(roundTripped.displaySettings.backgroundColorHex == "#FAFAFA", "Reader appearance display background mismatch")
    try expect(roundTripped.displaySettings.backgroundAlpha == 0.65, "Reader appearance display background alpha mismatch")
    try expect(roundTripped.displaySettings.backgroundImage == nil, "Reader color background should not become image background")
    try expect(roundTripped.displaySettings.backgroundType == .color, "Reader color background type mismatch")
    try expect(roundTripped.displaySettings.fontName == "Serif", "Reader appearance display font mismatch")
    try expect(roundTripped.displaySettings.textAccentColorHex == "#E53935", "Reader appearance display accent color mismatch")
    try expect(partialTheme.displaySettings.textAccentColorHex == "#445566", "Reader appearance primaryColor accent alias mismatch")
    try expect(mergedPartialTheme.fontSize == baseDisplaySettings.fontSize, "Reader partial theme should preserve font size")
    try expect(mergedPartialTheme.lineSpacing == baseDisplaySettings.lineSpacing, "Reader partial theme should preserve line spacing")
    try expect(mergedPartialTheme.textColorHex == baseDisplaySettings.textColorHex, "Reader partial theme should preserve text color")
    try expect(mergedPartialTheme.textAccentColorHex == "#445566", "Reader partial theme should merge primaryColor accent")
    try expect(mergedPartialTheme.backgroundColorHex == "#010203", "Reader partial theme should merge background color")
    try expect(mergedPartialTheme.backgroundAlpha == baseDisplaySettings.backgroundAlpha, "Reader partial theme should preserve background alpha")
    try expect(mergedPartialTheme.backgroundImage == nil, "Reader partial theme background color should clear base image")
    try expect(mergedPartialTheme.fontName == baseDisplaySettings.fontName, "Reader partial theme should preserve font")
    try expect(mergedSharedLayoutStyle.shareLayout, "Reader shared layout flag should stay enabled")
    try expect(mergedSharedLayoutStyle.fontSize == sharedLayoutBaseSettings.fontSize, "Reader shared layout should preserve font size")
    try expect(mergedSharedLayoutStyle.lineSpacing == sharedLayoutBaseSettings.lineSpacing, "Reader shared layout should preserve line spacing")
    try expect(mergedSharedLayoutStyle.letterSpacing == sharedLayoutBaseSettings.letterSpacing, "Reader shared layout should preserve letter spacing")
    try expect(mergedSharedLayoutStyle.paragraphSpacing == sharedLayoutBaseSettings.paragraphSpacing, "Reader shared layout should preserve paragraph spacing")
    try expect(mergedSharedLayoutStyle.pagePaddingLeading == sharedLayoutBaseSettings.pagePaddingLeading, "Reader shared layout should preserve left padding")
    try expect(mergedSharedLayoutStyle.titleSize == sharedLayoutBaseSettings.titleSize, "Reader shared layout should preserve title size")
    try expect(mergedSharedLayoutStyle.charactersPerLine == sharedLayoutBaseSettings.charactersPerLine, "Reader shared layout should preserve render width")
    try expect(mergedSharedLayoutStyle.fontName == sharedLayoutBaseSettings.fontName, "Reader shared layout should preserve font")
    try expect(mergedSharedLayoutStyle.backgroundAlpha == sharedLayoutBaseSettings.backgroundAlpha, "Reader shared layout should preserve background alpha")
    try expect(mergedSharedLayoutStyle.textColorHex == "#121212", "Reader shared layout should apply style text color")
    try expect(mergedSharedLayoutStyle.textAccentColorHex == "#343434", "Reader shared layout should apply style accent color")
    try expect(mergedSharedLayoutStyle.backgroundImage == "style-paper.png", "Reader shared layout should apply style background image")
    try expect(!mergedSharedLayoutStyle.darkStatusIcon, "Reader shared layout should apply style status icon setting")
    try expect(mergedSharedLayoutStyle.nightTheme?.textColorHex == "#BBBBBB", "Reader shared layout should apply night theme variant")
    try expect(mergedFullLayoutStyle.fontSize == 31, "Reader full layout style should apply font size when not preserving shared layout")
    try expect(mergedFullLayoutStyle.lineSpacing == 15, "Reader full layout style should apply line spacing when not preserving shared layout")
    try expect(mergedFullLayoutStyle.backgroundAlpha == 0.2, "Reader full layout style should apply background alpha when not preserving shared layout")
    try expect(sharedLayoutFontPreset.fontName == "PresetFont", "Reader font preset should still apply with shared layout")
    try expect(mergedPartialReadConfig.fontSize == 22, "Reader partial readConfig should merge text size")
    try expect(mergedPartialReadConfig.lineSpacing == 9, "Reader partial readConfig should merge line spacing")
    try expect(
        mergedPartialReadConfig.backgroundColorHex == baseDisplaySettings.backgroundColorHex,
        "Reader partial readConfig should preserve background color"
    )
    try expect(
        mergedPartialReadConfig.backgroundImage == baseDisplaySettings.backgroundImage,
        "Reader partial readConfig should preserve background image"
    )
    try expect(roundTripped.displaySettings.charactersPerLine == 12, "Reader appearance display render option mismatch")
    try expect(roundTripped.displaySettings.letterSpacing == 0.15, "Reader appearance display letter spacing mismatch")
    try expect(roundTripped.displaySettings.paragraphSpacing == 4, "Reader appearance display paragraph spacing mismatch")
    try expect(roundTripped.displaySettings.paragraphIndent == 2, "Reader appearance display paragraph indent mismatch")
    try expect(roundTripped.displaySettings.textWeight == .bold, "Reader appearance display text weight mismatch")
    try expect(roundTripped.displaySettings.underlineMode == .dashed, "Reader appearance display underline mode mismatch")
    try expect(roundTripped.displaySettings.titleAlignment == .center, "Reader appearance display title alignment mismatch")
    try expect(roundTripped.displaySettings.titleSize == 6, "Reader appearance display title size mismatch")
    try expect(roundTripped.displaySettings.titleTopSpacing == 7, "Reader appearance display title top spacing mismatch")
    try expect(roundTripped.displaySettings.titleBottomSpacing == 8, "Reader appearance display title bottom spacing mismatch")
    try expect(roundTripped.displaySettings.pagePaddingTop == 12, "Reader appearance display top padding mismatch")
    try expect(roundTripped.displaySettings.pagePaddingBottom == 15, "Reader appearance display bottom padding mismatch")
    try expect(roundTripped.displaySettings.pagePaddingLeading == 13, "Reader appearance display left padding mismatch")
    try expect(roundTripped.displaySettings.pagePaddingTrailing == 14, "Reader appearance display right padding mismatch")
    try expect(roundTripped.displaySettings.removesHeadingTags, "Reader appearance display heading cleanup mismatch")
    try expect(!roundTripped.displaySettings.removesRubyAnnotations, "Reader appearance display ruby cleanup mismatch")
    try expect(!roundTripped.displaySettings.adaptsSpecialStyle, "Reader appearance display special style mismatch")
    try expect(!roundTripped.displaySettings.textFullJustify, "Reader appearance display text justify mismatch")
    try expect(!roundTripped.displaySettings.textBottomJustify, "Reader appearance display bottom justify mismatch")
    try expect(roundTripped.displaySettings.useZhLayout, "Reader appearance display Chinese layout mismatch")
    try expect(roundTripped.displaySettings.chineseConversionMode == .traditional, "Reader appearance display Chinese conversion mismatch")
    var ninePatchPixels = [UInt8](repeating: 0, count: 8 * 7 * 4)
    func markNinePatchPixel(x: Int, y: Int) {
        let offset = ((y * 8) + x) * 4
        ninePatchPixels[offset] = 0
        ninePatchPixels[offset + 1] = 0
        ninePatchPixels[offset + 2] = 0
        ninePatchPixels[offset + 3] = 255
    }
    for x in 3...5 {
        markNinePatchPixel(x: x, y: 0)
    }
    for y in 2...4 {
        markNinePatchPixel(x: 0, y: y)
    }
    try expect(
        ReaderNinePatchParser.stretchInsets(width: 8, height: 7, rgba: ninePatchPixels)
            == ReaderNinePatchInsets(top: 1, leading: 2, bottom: 0, trailing: 0),
        "Reader nine-patch stretch inset parse mismatch"
    )
    let imageBackgroundDisplay = ReaderDisplaySettings(
        backgroundColorHex: "#D0D0D0",
        backgroundAlpha: 0.42,
        backgroundImage: "reader-bg.jpg",
        backgroundType: .image,
        backgroundBlur: 9,
        nightTheme: ReaderDisplayThemeVariant(
            textColorHex: "#BBBBBB",
            textAccentColorHex: "#FE4455",
            backgroundColorHex: "#010101",
            backgroundImage: "reader-night-bg.jpg",
            backgroundType: .image,
            backgroundBlur: 6,
            darkStatusIcon: false
        ),
        eInkTheme: ReaderDisplayThemeVariant(
            textColorHex: "#000000",
            textAccentColorHex: "#000000",
            backgroundColorHex: "#FFFFFF",
            darkStatusIcon: true
        )
    )
    let imageBackgroundEnvelope = ReaderAppearanceEnvelope(displaySettings: imageBackgroundDisplay)
    try expect(imageBackgroundEnvelope.raw["bgStr"]?.stringValue == "reader-bg.jpg", "Reader appearance should export Android bgStr")
    try expect(imageBackgroundEnvelope.raw["bgType"]?.numberValue == 2, "Reader appearance should export Android bgType")
    try expect(imageBackgroundEnvelope.raw["backgroundImgBlur"]?.numberValue == 9, "Reader appearance should export Android background blur")
    try expect(imageBackgroundEnvelope.raw["backgroundImage"]?.stringValue == "reader-bg.jpg", "Reader appearance should export iOS background image")
    try expect(imageBackgroundEnvelope.raw["textColorNight"]?.stringValue == "#BBBBBB", "Reader appearance should export Android night text color")
    try expect(imageBackgroundEnvelope.raw["bgStrNight"]?.stringValue == "reader-night-bg.jpg", "Reader appearance should export Android night bgStr")
    try expect(imageBackgroundEnvelope.raw["bgTypeNight"]?.numberValue == 2, "Reader appearance should export Android night bgType")
    try expect(imageBackgroundEnvelope.raw["backgroundImgBlurNight"]?.numberValue == 6, "Reader appearance should export Android night background blur")
    try expect(imageBackgroundEnvelope.raw["darkStatusIconNight"] == .bool(false), "Reader appearance should export Android night status icon style")
    try expect(imageBackgroundEnvelope.raw["bgStrEInk"]?.stringValue == "#FFFFFF", "Reader appearance should export Android EInk bgStr")
    try expect(imageBackgroundEnvelope.raw["darkStatusIconEInk"] == .bool(true), "Reader appearance should export Android EInk status icon style")
    try expect(imageBackgroundEnvelope.displaySettings.backgroundImage == "reader-bg.jpg", "Reader image background import mismatch")
    try expect(imageBackgroundEnvelope.displaySettings.backgroundType == .image, "Reader image background type import mismatch")
    try expect(imageBackgroundEnvelope.displaySettings.backgroundBlur == 9, "Reader image background blur import mismatch")
    try expect(imageBackgroundEnvelope.displaySettings.nightTheme?.backgroundImage == "reader-night-bg.jpg", "Reader image night background import mismatch")
    try expect(imageBackgroundEnvelope.displaySettings.nightTheme?.backgroundBlur == 6, "Reader image night background blur import mismatch")
    try expect(imageBackgroundEnvelope.displaySettings.eInkTheme?.backgroundColorHex == "#FFFFFF", "Reader EInk background import mismatch")
    let derivedBackgroundDataURL = "data:image/png;base64,AAAA"
    let derivedNightBackgroundDataURL = "data:image/png;base64,BBBB"
    let derivedEInkBackgroundDataURL = "data:image/png;base64,CCCC"
    let derivedBackgroundEnvelope = ReaderAppearanceEnvelope(raw: [
        "id": .string("layout.derived-bg"),
        "kind": .string("layout"),
        "name": .string("Derived Background"),
        "bgStr": .string("paper.png"),
        "bgType": .number(2),
        "bgStrNight": .string("night-paper.png"),
        "bgTypeNight": .number(2),
        "bgStrEInk": .string("eink-paper.png"),
        "bgTypeEInk": .number(2),
        ReaderAppearanceEnvelope.iOSBackgroundImageDataURLKey: .string(derivedBackgroundDataURL),
        ReaderAppearanceEnvelope.iOSBackgroundImageDataURLNightKey: .string(derivedNightBackgroundDataURL),
        ReaderAppearanceEnvelope.iOSBackgroundImageDataURLEInkKey: .string(derivedEInkBackgroundDataURL)
    ], kind: .layout)
    try expect(
        derivedBackgroundEnvelope.displaySettings.backgroundImage == derivedBackgroundDataURL,
        "Reader derived background data URL should override Android file reference"
    )
    try expect(
        derivedBackgroundEnvelope.raw["bgStr"]?.stringValue == "paper.png",
        "Reader derived background should preserve Android bgStr"
    )
    try expect(
        derivedBackgroundEnvelope.displaySettings.nightTheme?.backgroundImage == derivedNightBackgroundDataURL,
        "Reader derived night background data URL should override Android file reference"
    )
    try expect(
        derivedBackgroundEnvelope.displaySettings.eInkTheme?.backgroundImage == derivedEInkBackgroundDataURL,
        "Reader derived EInk background data URL should override Android file reference"
    )
    let customDisplayBeforeNightToggle = ReaderDisplaySettings(
        fontSize: 23,
        lineSpacing: 7,
        textColorHex: "#222222",
        backgroundColorHex: "#FFFFFF",
        backgroundAlpha: 0.33,
        backgroundImage: "old-paper.png",
        backgroundType: .image,
        charactersPerLine: 19,
        linesPerPage: 11
    )
    let nightDisplay = customDisplayBeforeNightToggle.togglingNightTheme()
    try expect(nightDisplay.usesNightTheme, "Reader night theme quick toggle should apply night colors")
    try expect(nightDisplay.fontSize == 23, "Reader night theme quick toggle should preserve font size")
    try expect(nightDisplay.lineSpacing == 7, "Reader night theme quick toggle should preserve line spacing")
    try expect(nightDisplay.charactersPerLine == 19, "Reader night theme quick toggle should preserve characters per line")
    try expect(nightDisplay.linesPerPage == 11, "Reader night theme quick toggle should preserve lines per page")
    try expect(nightDisplay.backgroundAlpha == 0.33, "Reader night theme quick toggle should preserve background alpha")
    try expect(nightDisplay.backgroundImage == nil, "Reader night theme quick toggle should clear background image")
    try expect(nightDisplay.textAccentColorHex == ReaderDisplaySettings.nightThemeTextAccentColorHex, "Reader night theme accent color mismatch")
    try expect(!nightDisplay.darkStatusIcon, "Reader night theme should use light status icons")
    let dayDisplay = nightDisplay.togglingNightTheme()
    try expect(!dayDisplay.usesNightTheme, "Reader night theme quick toggle should return to day colors")
    try expect(
        dayDisplay.textColorHex == ReaderDisplaySettings.dayThemeTextColorHex,
        "Reader day theme text color mismatch: \(dayDisplay.textColorHex)"
    )
    try expect(dayDisplay.backgroundColorHex == ReaderDisplaySettings.dayThemeBackgroundColorHex, "Reader day theme background mismatch")
    try expect(dayDisplay.backgroundAlpha == 0.33, "Reader day theme quick toggle should preserve background alpha")
    try expect(dayDisplay.backgroundImage == nil, "Reader day theme background image mismatch")
    try expect(dayDisplay.textAccentColorHex == ReaderDisplaySettings.dayThemeTextAccentColorHex, "Reader day theme accent color mismatch")
    let defaultEInkDisplay = customDisplayBeforeNightToggle.togglingEInkTheme()
    try expect(defaultEInkDisplay.usesEInkTheme, "Reader EInk quick toggle should apply default EInk theme")
    try expect(defaultEInkDisplay.textColorHex == "#000000", "Reader default EInk text color mismatch")
    try expect(defaultEInkDisplay.textAccentColorHex == "#000000", "Reader default EInk accent color mismatch")
    try expect(defaultEInkDisplay.backgroundColorHex == "#FFFFFF", "Reader default EInk background mismatch")
    try expect(defaultEInkDisplay.backgroundAlpha == 0.33, "Reader default EInk should preserve background alpha")
    try expect(defaultEInkDisplay.backgroundImage == nil, "Reader default EInk should clear image background")
    try expect(defaultEInkDisplay.darkStatusIcon, "Reader default EInk should use dark status icons")
    let defaultEInkDayDisplay = defaultEInkDisplay.togglingEInkTheme()
    try expect(defaultEInkDayDisplay.textColorHex == ReaderDisplaySettings.dayThemeTextColorHex, "Reader EInk toggle should return to default day text")
    try expect(defaultEInkDayDisplay.backgroundColorHex == ReaderDisplaySettings.dayThemeBackgroundColorHex, "Reader EInk toggle should return to default day background")
    try expect(defaultEInkDayDisplay.backgroundAlpha == 0.33, "Reader EInk day toggle should preserve background alpha")
    try expect(
        roundTripped.raw["unknownCompatibilityField"] == appearance.raw["unknownCompatibilityField"],
        "Reader appearance unknown field mismatch"
    )
    try expect(androidConfig.interactionSettings.mode == .verticalScroll, "Reader Android pageAnim mode mismatch")
    try expect(androidConfig.interactionSettings.turnStyle == .simulation, "Reader Android pageAnim style mismatch")
    try expect(androidConfig.interactionSettings.eInkMode == .paged, "Reader Android pageAnimEInk mode mismatch")
    try expect(
        androidConfig.interactionSettings.eInkTurnStyle == ReaderPageTurnStyle.none,
        "Reader Android pageAnimEInk style mismatch"
    )
    let androidEInkInteractionSettings = androidConfig.interactionSettings.effectivePageTurnSettings(usesEInkTheme: true)
    try expect(androidEInkInteractionSettings.mode == .paged, "Reader Android EInk effective mode mismatch")
    try expect(androidEInkInteractionSettings.turnStyle == .none, "Reader Android EInk effective style mismatch")
    try expect(androidConfig.interactionSettings.autoPageInterval == 12, "Reader Android auto read speed mismatch")
    try expect(androidConfig.interactionSettings.progressBarBehavior == .chapter, "Reader Android progress bar behavior mismatch")
    try expect(androidConfig.interactionSettings.brightnessFollowsSystem == false, "Reader Android brightness auto mismatch")
    try expect(
        abs(androidConfig.interactionSettings.readBrightness - (128.0 / 255.0)) < 0.000_001,
        "Reader Android brightness value mismatch"
    )
    try expect(androidConfig.interactionSettings.screenOrientation == .landscape, "Reader Android screen orientation mismatch")
    try expect(androidConfig.interactionSettings.hideStatusBar, "Reader Android hide status bar mismatch")
    try expect(androidConfig.interactionSettings.hideNavigationBar, "Reader Android hide navigation bar mismatch")
    try expect(androidConfig.interactionSettings.keepLightSeconds == -1, "Reader Android keep light mismatch")
    try expect(!androidConfig.interactionSettings.readBodyToDisplayCutout, "Reader Android read body to cutout setting mismatch")
    try expect(androidConfig.interactionSettings.paddingDisplayCutouts, "Reader Android display cutout padding mismatch")
    try expect(androidConfig.interactionSettings.readBarStyleFollowPage, "Reader Android bar style follow-page mismatch")
    try expect(!androidConfig.interactionSettings.showReadTitleAddition, "Reader Android title addition setting mismatch")
    try expect(androidConfig.interactionSettings.readUrlInBrowser, "Reader Android chapter URL browser setting mismatch")
    try expect(androidConfig.interactionSettings.pageTouchSlop == 31, "Reader Android touch slop setting mismatch")
    try expect(androidConfig.interactionSettings.pageTouchClick == 42, "Reader Android touch click setting mismatch")
    try expect(!androidConfig.interactionSettings.showBrightnessView, "Reader Android brightness view setting mismatch")
    try expect(androidConfig.interactionSettings.brightnessViewOnTrailing, "Reader Android brightness view position mismatch")
    try expect(androidConfig.interactionSettings.imageClickMode == .compatibleLegacy, "Reader Android image click mode mismatch")
    try expect(androidConfig.interactionSettings.doublePageMode == .tabletOrLandscape, "Reader Android double page mode mismatch")
    try expect(androidConfig.interactionSettings.noAnimScrollPage, "Reader Android no-anim scroll page setting mismatch")
    try expect(androidConfig.interactionSettings.optimizeRender, "Reader Android optimize render setting mismatch")
    try expect(androidConfig.interactionSettings.readAloudRate == 1.2, "Reader Android TTS rate mismatch")
    try expect(androidConfig.interactionSettings.readAloudSleepTimerMinutes == 15, "Reader Android TTS timer mismatch")
    try expect(androidConfig.interactionSettings.readAloudByPage, "Reader Android read aloud by page mismatch")
    try expect(androidConfig.interactionSettings.streamReadAloudAudio, "Reader Android stream read aloud audio mismatch")
    try expect(!androidConfig.interactionSettings.readAloudFollowsSystemRate, "Reader Android TTS follow-system mismatch")
    try expect(androidConfig.interactionSettings.readAloudByMediaButton, "Reader Android media-button read aloud mismatch")
    try expect(androidConfig.interactionSettings.mediaButtonPerNext, "Reader Android media-button next target mismatch")
    try expect(androidConfig.interactionSettings.readAloudWakeLock, "Reader Android read aloud wake lock mismatch")
    try expect(androidConfig.interactionSettings.ignoreAudioFocus, "Reader Android ignore audio focus setting mismatch")
    try expect(
        androidConfig.interactionSettings.pauseReadAloudWhilePhoneCalls,
        "Reader Android phone-call pause setting mismatch"
    )
    try expect(androidConfig.interactionSettings.contentSelectSpeakMode == .fromSelection, "Reader Android content selection read-aloud mode mismatch")
    try expect(!androidConfig.interactionSettings.textSelectionEnabled, "Reader Android text selection setting mismatch")
    try expect(androidConfig.interactionSettings.expandTextMenu, "Reader Android expand text menu setting mismatch")
    try expect(androidConfig.displaySettings.underlineMode == .solid, "Reader Android underline mode setting mismatch")
    try expect(androidConfig.displaySettings.titleSize == 9, "Reader Android title size setting mismatch")
    try expect(androidConfig.displaySettings.titleTopSpacing == 10, "Reader Android title top spacing setting mismatch")
    try expect(androidConfig.displaySettings.titleBottomSpacing == 11, "Reader Android title bottom spacing setting mismatch")
    try expect(androidConfig.displaySettings.pagePaddingTop == 21, "Reader Android top padding setting mismatch")
    try expect(androidConfig.displaySettings.pagePaddingBottom == 24, "Reader Android bottom padding setting mismatch")
    try expect(androidConfig.displaySettings.pagePaddingLeading == 22, "Reader Android left padding setting mismatch")
    try expect(androidConfig.displaySettings.pagePaddingTrailing == 23, "Reader Android right padding setting mismatch")
    try expect(!androidConfig.displaySettings.adaptsSpecialStyle, "Reader Android special style setting mismatch")
    try expect(!androidConfig.displaySettings.textFullJustify, "Reader Android text justify setting mismatch")
    try expect(!androidConfig.displaySettings.textBottomJustify, "Reader Android bottom justify setting mismatch")
    try expect(androidConfig.displaySettings.backgroundImage == "/reader/backgrounds/paper.png", "Reader Android background image setting mismatch")
    try expect(androidConfig.displaySettings.backgroundType == .image, "Reader Android background type setting mismatch")
    try expect(androidConfig.displaySettings.backgroundAlpha == 0.55, "Reader Android background alpha setting mismatch")
    try expect(androidConfig.displaySettings.backgroundBlur == 12, "Reader Android background blur setting mismatch")
    try expect(!androidConfig.displaySettings.darkStatusIcon, "Reader Android dark status icon setting mismatch")
    try expect(androidConfig.displaySettings.shareLayout, "Reader Android share layout setting mismatch")
    try expect(androidConfig.displaySettings.textColorHex == "#102030", "Reader Android text color setting mismatch")
    try expect(androidConfig.displaySettings.textAccentColorHex == "#AA1122", "Reader Android accent color setting mismatch")
    try expect(androidConfig.displaySettings.nightTheme?.textColorHex == "#C0C0C0", "Reader Android night text color setting mismatch")
    try expect(androidConfig.displaySettings.nightTheme?.textAccentColorHex == "#DD4455", "Reader Android night accent color setting mismatch")
    try expect(androidConfig.displaySettings.nightTheme?.backgroundColorHex == "#020304", "Reader Android night background color setting mismatch")
    try expect(androidConfig.displaySettings.nightTheme?.backgroundType == .color, "Reader Android night background type setting mismatch")
    try expect(androidConfig.displaySettings.nightTheme?.darkStatusIcon == true, "Reader Android night status icon setting mismatch")
    try expect(androidConfig.displaySettings.eInkTheme?.textColorHex == "#000001", "Reader Android EInk text color setting mismatch")
    try expect(androidConfig.displaySettings.eInkTheme?.backgroundImage == "eink-paper.png", "Reader Android EInk background image setting mismatch")
    try expect(androidConfig.displaySettings.eInkTheme?.backgroundType == .image, "Reader Android EInk background type setting mismatch")
    try expect(androidConfig.displaySettings.eInkTheme?.backgroundBlur == 7, "Reader Android EInk background blur setting mismatch")
    try expect(androidConfig.displaySettings.eInkTheme?.darkStatusIcon == true, "Reader Android EInk status icon setting mismatch")
    let androidEInkDisplay = androidConfig.displaySettings.togglingEInkTheme()
    try expect(androidEInkDisplay.usesEInkTheme, "Reader Android EInk toggle should use imported EInk theme")
    try expect(androidEInkDisplay.textColorHex == "#000001", "Reader Android EInk toggle text color mismatch")
    try expect(androidEInkDisplay.textAccentColorHex == "#000002", "Reader Android EInk toggle accent color mismatch")
    try expect(androidEInkDisplay.backgroundImage == "eink-paper.png", "Reader Android EInk toggle background image mismatch")
    try expect(androidEInkDisplay.backgroundAlpha == 0.55, "Reader Android EInk toggle should preserve bgAlpha")
    try expect(androidEInkDisplay.backgroundBlur == 7, "Reader Android EInk toggle background blur mismatch")
    try expect(androidEInkDisplay.darkStatusIcon, "Reader Android EInk toggle status icon mismatch")
    let androidEInkDayDisplay = androidEInkDisplay.togglingEInkTheme()
    try expect(androidEInkDayDisplay.textColorHex == "#102030", "Reader Android EInk toggle should restore day text color")
    try expect(androidEInkDayDisplay.backgroundImage == "/reader/backgrounds/paper.png", "Reader Android EInk toggle should restore day background image")
    try expect(androidEInkDayDisplay.backgroundAlpha == 0.55, "Reader Android EInk day toggle should preserve bgAlpha")
    try expect(androidEInkDayDisplay.backgroundBlur == 12, "Reader Android EInk day toggle should restore day background blur")
    let androidNightDisplay = androidConfig.displaySettings.togglingNightTheme()
    try expect(androidNightDisplay.usesNightTheme, "Reader Android night toggle should use imported night theme")
    try expect(androidNightDisplay.textColorHex == "#C0C0C0", "Reader Android night toggle text color mismatch")
    try expect(androidNightDisplay.textAccentColorHex == "#DD4455", "Reader Android night toggle accent color mismatch")
    try expect(androidNightDisplay.backgroundColorHex == "#020304", "Reader Android night toggle background mismatch")
    try expect(androidNightDisplay.backgroundAlpha == 0.55, "Reader Android night toggle should preserve bgAlpha")
    try expect(androidNightDisplay.backgroundImage == nil, "Reader Android night toggle color background should clear image")
    try expect(androidNightDisplay.backgroundBlur == 0, "Reader Android night color background should clear blur")
    try expect(androidNightDisplay.darkStatusIcon, "Reader Android night toggle status icon mismatch")
    let androidDayDisplay = androidNightDisplay.togglingNightTheme()
    try expect(androidDayDisplay.textColorHex == "#102030", "Reader Android night toggle should restore day text color")
    try expect(androidDayDisplay.backgroundImage == "/reader/backgrounds/paper.png", "Reader Android night toggle should restore day background image")
    try expect(androidDayDisplay.backgroundAlpha == 0.55, "Reader Android night day toggle should preserve bgAlpha")
    try expect(androidDayDisplay.backgroundBlur == 12, "Reader Android night day toggle should restore day background blur")
    try expect(androidConfig.displaySettings.useZhLayout, "Reader Android Chinese layout setting mismatch")
    try expect(androidConfig.displaySettings.chineseConversionMode == .simplified, "Reader Android Chinese conversion setting mismatch")
    try expect(!androidConfig.interactionSettings.mouseWheelPageEnabled, "Reader Android mouse wheel page setting mismatch")
    try expect(!androidConfig.interactionSettings.volumeKeyPageEnabled, "Reader Android volume key page setting mismatch")
    try expect(!androidConfig.interactionSettings.volumeKeyPageDuringReadAloud, "Reader Android volume key play setting mismatch")
    try expect(androidConfig.interactionSettings.keyPageOnLongPress, "Reader Android key long-press setting mismatch")
    try expect(androidConfig.interactionSettings.customPreviousPageKeys == "92", "Reader Android custom previous key mismatch")
    try expect(androidConfig.interactionSettings.customNextPageKeys == "62", "Reader Android custom next key mismatch")
    try expect(androidConfig.interactionSettings.disableReturnKey, "Reader Android disable return setting mismatch")
    try expect(androidConfig.interactionSettings.tapActions.topLeft == .chapterList, "Reader Android top-left tap action mismatch")
    try expect(androidConfig.interactionSettings.tapActions.middleCenter == .search, "Reader Android middle tap action mismatch")
    try expect(androidConfig.interactionSettings.tapActions.bottomRight == .none, "Reader Android bottom-right tap action mismatch")
    try expect(androidConfig.interactionSettings.tipSettings.headerLeft == .chapterTitle, "Reader Android tip header-left mismatch")
    try expect(androidConfig.interactionSettings.tipSettings.headerRight == .time, "Reader Android tip header-right mismatch")
    try expect(androidConfig.interactionSettings.tipSettings.footerLeft == .bookName, "Reader Android tip footer-left mismatch")
    try expect(androidConfig.interactionSettings.tipSettings.footerRight == .pageAndTotal, "Reader Android tip footer-right mismatch")
    try expect(androidConfig.interactionSettings.tipSettings.headerPaddingTop == 2, "Reader Android tip header top padding mismatch")
    try expect(androidConfig.interactionSettings.tipSettings.headerPaddingBottom == 3, "Reader Android tip header bottom padding mismatch")
    try expect(androidConfig.interactionSettings.tipSettings.headerPaddingLeading == 4, "Reader Android tip header left padding mismatch")
    try expect(androidConfig.interactionSettings.tipSettings.headerPaddingTrailing == 5, "Reader Android tip header right padding mismatch")
    try expect(androidConfig.interactionSettings.tipSettings.footerPaddingTop == 6, "Reader Android tip footer top padding mismatch")
    try expect(androidConfig.interactionSettings.tipSettings.footerPaddingBottom == 7, "Reader Android tip footer bottom padding mismatch")
    try expect(androidConfig.interactionSettings.tipSettings.footerPaddingLeading == 8, "Reader Android tip footer left padding mismatch")
    try expect(androidConfig.interactionSettings.tipSettings.footerPaddingTrailing == 9, "Reader Android tip footer right padding mismatch")
    try expect(androidConfig.interactionSettings.tipSettings.showHeaderLine, "Reader Android tip header line mismatch")
    try expect(!androidConfig.interactionSettings.tipSettings.showFooterLine, "Reader Android tip footer line mismatch")
    try expect(androidConfig.interactionSettings.tipSettings.tipColor == -16711936, "Reader Android tip color mismatch")
    try expect(androidConfig.interactionSettings.tipSettings.tipDividerColor == 0, "Reader Android tip divider color mismatch")
    try expect(androidConfig.interactionSettings.tipSettings.headerMode == .show, "Reader Android tip header mode mismatch")
    try expect(androidConfig.interactionSettings.tipSettings.footerMode == .show, "Reader Android tip footer mode mismatch")
    try expect(
        ReaderAppearanceEnvelope(raw: ["autoReadSpeed": .number(0)], kind: .layout).interactionSettings.autoPageInterval == 1,
        "Reader Android auto read speed should clamp to one second"
    )

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let id = try repository.saveReaderAppearance(appearance)
    let stored = try repository.readerAppearance(id: id)
    let storedThemes = try repository.readerAppearances(kind: .theme)

    try expect(stored?.raw == appearance.raw, "Stored reader appearance raw JSON changed")
    try expect(storedThemes.map(\.id) == ["theme.synthetic"], "Stored reader appearance query mismatch")
    _ = try repository.saveReaderAppearance(derivedBackgroundEnvelope)
    let exportedFileSet = try repository.exportBackupFileSet()
    let exportedAppearanceData = try expectValue(
        exportedFileSet.files[AndroidBackupFileName.readerAppearance],
        "Exported reader appearance file missing"
    )
    let exportedAppearanceObjects = try expectValue(
        try RoundTrip.decodeValue(exportedAppearanceData).arrayValue?.compactMap(\.objectValue),
        "Exported reader appearance should be an array"
    )
    let exportedDerivedBackground = try expectValue(
        exportedAppearanceObjects.first { $0["id"]?.stringValue == "layout.derived-bg" },
        "Exported derived background appearance missing"
    )
    try expect(
        exportedDerivedBackground[ReaderAppearanceEnvelope.iOSBackgroundImageDataURLKey] == nil,
        "Reader appearance export should strip iOS derived background data URL"
    )
    try expect(
        exportedDerivedBackground[ReaderAppearanceEnvelope.iOSBackgroundImageDataURLNightKey] == nil,
        "Reader appearance export should strip iOS derived night background data URL"
    )
    try expect(
        exportedDerivedBackground[ReaderAppearanceEnvelope.iOSBackgroundImageDataURLEInkKey] == nil,
        "Reader appearance export should strip iOS derived EInk background data URL"
    )
    try expect(
        exportedDerivedBackground["bgStr"]?.stringValue == "paper.png",
        "Reader appearance export should preserve Android background reference"
    )
    try expect(
        exportedDerivedBackground["bgStrNight"]?.stringValue == "night-paper.png",
        "Reader appearance export should preserve Android night background reference"
    )
    let activeSettings = ReaderDisplaySettings(
        fontSize: 21,
        lineSpacing: 8,
        letterSpacing: 0.2,
        paragraphSpacing: 6,
        paragraphIndent: 3,
        textWeight: .thin,
        underlineMode: .dashed,
        pagePadding: 24,
        pagePaddingTop: 4,
        pagePaddingBottom: 5,
        pagePaddingLeading: 26,
        pagePaddingTrailing: 27,
        textColorHex: "#222222",
        textAccentColorHex: "#CC3333",
        backgroundColorHex: "#FFFFFF",
        backgroundAlpha: 0.4,
        darkStatusIcon: false,
        fontName: "font:reader:synthetic",
        showsTitle: false,
        titleAlignment: .center,
        titleSize: 5,
        titleTopSpacing: 9,
        titleBottomSpacing: 10,
        charactersPerLine: 18,
        linesPerPage: 10,
        adaptsSpecialStyle: false,
        textFullJustify: false,
        textBottomJustify: false,
        useZhLayout: true,
        chineseConversionMode: .traditional,
        shareLayout: true,
        dayTheme: ReaderDisplayThemeVariant(
            textColorHex: "#222222",
            textAccentColorHex: "#CC3333",
            backgroundColorHex: "#FFFFFF",
            darkStatusIcon: false
        )
    )
    let activeInteractionSettings = ReaderInteractionSettings(
        mode: .paged,
        turnStyle: .cover,
        eInkMode: .paged,
        eInkTurnStyle: ReaderPageTurnStyle.none,
        autoPageEnabled: true,
        autoPageInterval: 11,
        readAloudRate: 1.5,
        readAloudSleepTimerMinutes: 30,
        readAloudByPage: true,
        streamReadAloudAudio: true,
        readAloudFollowsSystemRate: false,
        readAloudByMediaButton: true,
        mediaButtonPerNext: true,
        readAloudWakeLock: true,
        ignoreAudioFocus: true,
        pauseReadAloudWhilePhoneCalls: true,
        contentSelectSpeakMode: .fromSelection,
        textSelectionEnabled: false,
        expandTextMenu: true,
        mouseWheelPageEnabled: false,
        volumeKeyPageEnabled: true,
        volumeKeyPageDuringReadAloud: false,
        keyPageOnLongPress: true,
        customPreviousPageKeys: "92",
        customNextPageKeys: "62",
        disableReturnKey: true,
        tapActions: ReaderTapActionMap(
            topLeft: .chapterList,
            topCenter: .previousPage,
            topRight: .nextPage,
            middleLeft: .previousPage,
            middleCenter: .search,
            middleRight: .nextPage,
            bottomLeft: .addBookmark,
            bottomCenter: .nextPage,
            bottomRight: .none
        ),
        tipSettings: ReaderTipSettings(
            headerLeft: .chapterTitle,
            headerMiddle: .none,
            headerRight: .time,
            footerLeft: .bookName,
            footerMiddle: .chapterProgress,
            footerRight: .pageAndTotal,
            headerMode: .show,
            footerMode: .show,
            headerPaddingTop: 3,
            headerPaddingBottom: 4,
            headerPaddingLeading: 5,
            headerPaddingTrailing: 6,
            footerPaddingTop: 7,
            footerPaddingBottom: 8,
            footerPaddingLeading: 9,
            footerPaddingTrailing: 10,
            showHeaderLine: true,
            showFooterLine: false,
            tipColor: -65536,
            tipDividerColor: -16776961
        ),
        progressBarBehavior: .chapter,
        brightnessFollowsSystem: false,
        readBrightness: 128.0 / 255.0,
        screenOrientation: .sensor,
        hideStatusBar: true,
        hideNavigationBar: true,
        keepLightSeconds: 300,
        readBodyToDisplayCutout: false,
        paddingDisplayCutouts: true,
        readBarStyleFollowPage: true,
        showReadTitleAddition: false,
        readUrlInBrowser: true,
        pageTouchSlop: 31,
        pageTouchClick: 42,
        showBrightnessView: false,
        brightnessViewOnTrailing: true,
        imageClickMode: .preview,
        doublePageMode: .landscape,
        noAnimScrollPage: true,
        optimizeRender: true
    )
    let activeAppearance = ReaderAppearanceEnvelope(
        displaySettings: activeSettings,
        interactionSettings: activeInteractionSettings
    )
    let activeID = try repository.saveReaderAppearance(activeAppearance)
    let storedActive = try expectValue(repository.readerAppearance(id: activeID), "Stored active reader appearance missing")
    try expect(activeID == ReaderAppearanceEnvelope.activeReaderAppearanceID, "Active reader appearance id mismatch")
    try expect(storedActive.displaySettings == activeSettings, "Stored active reader appearance settings mismatch")
    try expect(storedActive.interactionSettings == activeInteractionSettings, "Stored active reader interaction settings mismatch")
    try expect(storedActive.raw["lineSpacingExtra"] == .number(8), "Stored active reader Android line spacing mismatch")
    try expect(storedActive.raw["letterSpacing"] == .number(0.2), "Stored active reader Android letter spacing mismatch")
    try expect(storedActive.raw["paragraphSpacing"] == .number(6), "Stored active reader Android paragraph spacing mismatch")
    try expect(storedActive.raw["paragraphIndent"] == .string("　　　"), "Stored active reader Android paragraph indent mismatch")
    try expect(storedActive.raw["textBold"] == .number(2), "Stored active reader Android text weight mismatch")
    try expect(storedActive.raw["textAccentColor"] == .string("#CC3333"), "Stored active reader Android accent color mismatch")
    try expect(storedActive.raw["backgroundAlpha"] == .number(0.4), "Stored active reader background alpha mismatch")
    try expect(storedActive.raw["bgAlpha"] == .number(40), "Stored active reader Android background alpha mismatch")
    try expect(storedActive.raw["darkStatusIcon"] == .bool(false), "Stored active reader Android status icon style mismatch")
    try expect(storedActive.raw["fontName"] == .string("font:reader:synthetic"), "Stored active reader font name mismatch")
    try expect(storedActive.raw["textFont"] == .string("font:reader:synthetic"), "Stored active reader Android text font mismatch")
    try expect(storedActive.raw["underlineMode"] == .number(2), "Stored active reader Android underline mode mismatch")
    try expect(storedActive.raw["titleMode"] == .number(2), "Stored active reader Android title mode mismatch")
    try expect(storedActive.raw["titleSize"] == .number(5), "Stored active reader Android title size mismatch")
    try expect(storedActive.raw["titleTopSpacing"] == .number(9), "Stored active reader Android title top spacing mismatch")
    try expect(storedActive.raw["titleBottomSpacing"] == .number(10), "Stored active reader Android title bottom spacing mismatch")
    try expect(storedActive.raw["paddingTop"] == .number(4), "Stored active reader Android top padding mismatch")
    try expect(storedActive.raw["paddingBottom"] == .number(5), "Stored active reader Android bottom padding mismatch")
    try expect(storedActive.raw["paddingLeft"] == .number(26), "Stored active reader Android left padding mismatch")
    try expect(storedActive.raw["paddingRight"] == .number(27), "Stored active reader Android right padding mismatch")
    try expect(storedActive.raw["delTag"] == .number(4), "Stored active reader Android tag cleanup mismatch")
    try expect(storedActive.raw["delRubyTag"] == .bool(true), "Stored active reader Android ruby cleanup mismatch")
    try expect(storedActive.raw["delHTag"] == .bool(false), "Stored active reader Android heading cleanup mismatch")
    try expect(storedActive.raw["adaptSpecialStyle"] == .bool(false), "Stored active reader Android special style mismatch")
    try expect(storedActive.raw["textFullJustify"] == .bool(false), "Stored active reader Android text justify mismatch")
    try expect(storedActive.raw["textBottomJustify"] == .bool(false), "Stored active reader Android bottom justify mismatch")
    try expect(storedActive.raw["useZhLayout"] == .bool(true), "Stored active reader Android Chinese layout mismatch")
    try expect(storedActive.raw["chineseConverterType"] == .number(2), "Stored active reader Android Chinese conversion mismatch")
    try expect(storedActive.raw["shareLayout"] == .bool(true), "Stored active reader Android share layout mismatch")
    try expect(storedActive.raw["pageAnim"] == .number(0), "Stored active reader Android pageAnim mismatch")
    try expect(storedActive.raw["pageAnimEInk"] == .number(4), "Stored active reader Android pageAnimEInk mismatch")
    try expect(storedActive.raw["progressBarBehavior"] == .string("chapter"), "Stored active reader Android progress bar behavior mismatch")
    try expect(storedActive.raw["brightnessAuto"] == .bool(false), "Stored active reader Android brightness auto mismatch")
    try expect(storedActive.raw["readBrightness"] == .number(128), "Stored active reader Android brightness value mismatch")
    try expect(storedActive.raw["screenOrientation"] == .string("3"), "Stored active reader Android screen orientation mismatch")
    try expect(storedActive.raw["hideStatusBar"] == .bool(true), "Stored active reader Android hide status bar mismatch")
    try expect(storedActive.raw["hideNavigationBar"] == .bool(true), "Stored active reader Android hide navigation bar mismatch")
    try expect(storedActive.raw["keep_light"] == .string("300"), "Stored active reader Android keep light mismatch")
    try expect(storedActive.raw["readBodyToLh"] == .bool(false), "Stored active reader Android read body to cutout mismatch")
    try expect(storedActive.raw["paddingDisplayCutouts"] == .bool(true), "Stored active reader Android display cutout padding mismatch")
    try expect(storedActive.raw["readBarStyleFollowPage"] == .bool(true), "Stored active reader Android bar style follow-page mismatch")
    try expect(storedActive.raw["showReadTitleAddition"] == .bool(false), "Stored active reader Android title addition mismatch")
    try expect(storedActive.raw["readUrlInBrowser"] == .bool(true), "Stored active reader Android chapter URL browser mismatch")
    try expect(storedActive.raw["pageTouchSlop"] == .number(31), "Stored active reader Android touch slop mismatch")
    try expect(storedActive.raw["pageTouchClick"] == .number(42), "Stored active reader Android touch click mismatch")
    try expect(storedActive.raw["showBrightnessView"] == .bool(false), "Stored active reader Android brightness view mismatch")
    try expect(storedActive.raw["brightnessVwPos"] == .bool(true), "Stored active reader Android brightness view position mismatch")
    try expect(storedActive.raw["clickImgWay"] == .string("1"), "Stored active reader Android image click mode mismatch")
    try expect(storedActive.raw["doubleHorizontalPage"] == .string("2"), "Stored active reader Android double page mode mismatch")
    try expect(storedActive.raw["noAnimScrollPage"] == .bool(true), "Stored active reader Android no-anim scroll page mismatch")
    try expect(storedActive.raw["optimizeRender"] == .bool(true), "Stored active reader Android optimize render mismatch")
    try expect(storedActive.raw["ttsSpeechRate"] == .number(10), "Stored active reader Android TTS rate mismatch")
    try expect(storedActive.raw["readAloudByPage"] == .bool(true), "Stored active reader Android read aloud by page mismatch")
    try expect(storedActive.raw["streamReadAloudAudio"] == .bool(true), "Stored active reader Android stream read aloud audio mismatch")
    try expect(storedActive.raw["ttsFollowSys"] == .bool(false), "Stored active reader Android TTS follow-system mismatch")
    try expect(storedActive.raw["readAloudByMediaButton"] == .bool(true), "Stored active reader Android media-button read aloud mismatch")
    try expect(storedActive.raw["mediaButtonPerNext"] == .bool(true), "Stored active reader Android media-button next target mismatch")
    try expect(storedActive.raw["readAloudWakeLock"] == .bool(true), "Stored active reader Android read aloud wake lock mismatch")
    try expect(storedActive.raw["ignoreAudioFocus"] == .bool(true), "Stored active reader Android ignore audio focus mismatch")
    try expect(
        storedActive.raw["pauseReadAloudWhilePhoneCalls"] == .bool(true),
        "Stored active reader Android phone-call pause mismatch"
    )
    try expect(storedActive.raw["contentReadAloudMod"] == .number(1), "Stored active reader Android content selection read-aloud mode mismatch")
    try expect(storedActive.raw["selectText"] == .bool(false), "Stored active reader Android selectText setting mismatch")
    try expect(storedActive.raw["textSelectAble"] == .bool(false), "Stored active reader Android text selection setting mismatch")
    try expect(storedActive.raw["expandTextMenu"] == .bool(true), "Stored active reader Android expand text menu mismatch")
    try expect(storedActive.raw["mouseWheelPage"] == .bool(false), "Stored active reader Android mouse wheel setting mismatch")
    try expect(storedActive.raw["volumeKeyPage"] == .bool(true), "Stored active reader Android volume key setting mismatch")
    try expect(storedActive.raw["volumeKeyPageOnPlay"] == .bool(false), "Stored active reader Android volume key play setting mismatch")
    try expect(storedActive.raw["keyPageOnLongPress"] == .bool(true), "Stored active reader Android key long-press setting mismatch")
    try expect(storedActive.raw["prevKeyCodes"] == .string("92"), "Stored active reader Android previous key codes mismatch")
    try expect(storedActive.raw["nextKeyCodes"] == .string("62"), "Stored active reader Android next key codes mismatch")
    try expect(storedActive.raw["disableReturnKey"] == .bool(true), "Stored active reader Android disable return setting mismatch")
    try expect(storedActive.raw["clickActionTopLeft"] == .number(10), "Stored active reader Android tap top-left mismatch")
    try expect(storedActive.raw["clickActionMiddleCenter"] == .number(11), "Stored active reader Android tap middle mismatch")
    try expect(storedActive.raw["clickActionBottomRight"] == .number(-1), "Stored active reader Android tap bottom-right mismatch")
    try expect(storedActive.raw["tipHeaderLeft"] == .number(1), "Stored active reader Android tip header-left mismatch")
    try expect(storedActive.raw["tipHeaderRight"] == .number(2), "Stored active reader Android tip header-right mismatch")
    try expect(storedActive.raw["tipFooterLeft"] == .number(7), "Stored active reader Android tip footer-left mismatch")
    try expect(storedActive.raw["tipFooterMiddle"] == .number(11), "Stored active reader Android tip footer-middle mismatch")
    try expect(storedActive.raw["tipFooterRight"] == .number(6), "Stored active reader Android tip footer-right mismatch")
    try expect(storedActive.raw["headerPaddingTop"] == .number(3), "Stored active reader Android header top padding mismatch")
    try expect(storedActive.raw["headerPaddingBottom"] == .number(4), "Stored active reader Android header bottom padding mismatch")
    try expect(storedActive.raw["headerPaddingLeft"] == .number(5), "Stored active reader Android header left padding mismatch")
    try expect(storedActive.raw["headerPaddingRight"] == .number(6), "Stored active reader Android header right padding mismatch")
    try expect(storedActive.raw["footerPaddingTop"] == .number(7), "Stored active reader Android footer top padding mismatch")
    try expect(storedActive.raw["footerPaddingBottom"] == .number(8), "Stored active reader Android footer bottom padding mismatch")
    try expect(storedActive.raw["footerPaddingLeft"] == .number(9), "Stored active reader Android footer left padding mismatch")
    try expect(storedActive.raw["footerPaddingRight"] == .number(10), "Stored active reader Android footer right padding mismatch")
    try expect(storedActive.raw["showHeaderLine"] == .bool(true), "Stored active reader Android header line mismatch")
    try expect(storedActive.raw["showFooterLine"] == .bool(false), "Stored active reader Android footer line mismatch")
    try expect(storedActive.raw["tipColor"] == .number(-65536), "Stored active reader Android tip color mismatch")
    try expect(storedActive.raw["tipDividerColor"] == .number(-16776961), "Stored active reader Android tip divider color mismatch")
    try expect(storedActive.raw["headerMode"] == .number(1), "Stored active reader Android tip header mode mismatch")
    try expect(storedActive.raw["footerMode"] == .number(0), "Stored active reader Android tip footer mode mismatch")
    try repository.deleteReaderAppearance(id: id)
    let deleted = try repository.readerAppearance(id: id)
    try expect(deleted == nil, "Reader appearance delete mismatch")

    let fontResource = LocalFolderResource(
        path: "ReadFolder/Fonts/SyntheticFont.ttf",
        contentType: "font/ttf",
        byteCount: 5,
        data: Data([0x00, 0x01, 0x00, 0x00, 0x01])
    )
    let fontAsset = try expectValue(
        ReaderFontAsset(
            resource: fontResource,
            raw: ["unknownCompatibilityField": .string("preserve-font-metadata")]
        ),
        "Reader font asset should import from local folder resource"
    )
    try expect(fontAsset.fileName == "SyntheticFont.ttf", "Reader font file name mismatch")
    try expect(fontAsset.displayName == "SyntheticFont", "Reader font display name mismatch")
    try expect(fontAsset.format == .ttf, "Reader font format mismatch")
    try expect(fontAsset.byteCount == 5, "Reader font byte count mismatch")
    try expect(fontAsset.appearanceEnvelope.kind == .font, "Reader font appearance kind mismatch")
    try expect(
        fontAsset.appearanceEnvelope.raw["unknownCompatibilityField"] == .string("preserve-font-metadata"),
        "Reader font appearance metadata mismatch"
    )

    let fontID = try repository.saveReaderFontAsset(fontAsset)
    let storedFont = try expectValue(
        repository.readerFontAsset(id: fontID),
        "Stored reader font asset missing"
    )
    try expect(storedFont == fontAsset, "Stored reader font asset changed")
    let storedFontIDs = try repository.readerFontAssets().map(\.id)
    try expect(storedFontIDs == [fontID], "Reader font asset list mismatch")
    try repository.deleteReaderFontAsset(id: fontID)
    let remainingFonts = try repository.readerFontAssets()
    try expect(remainingFonts.isEmpty, "Reader font asset delete mismatch")
}

func testReaderBookPageAnimationSettings() throws {
    let defaultSettings = ReaderInteractionSettings(
        mode: .paged,
        turnStyle: .slide,
        eInkMode: .paged,
        eInkTurnStyle: ReaderPageTurnStyle.none
    )
    let followSettings = ReaderBookPageAnimation.followDefault.effectiveSettings(default: defaultSettings)
    try expect(followSettings.mode == .paged, "Reader book page animation default mode mismatch")
    try expect(followSettings.turnStyle == .slide, "Reader book page animation default style mismatch")
    let eInkFollowSettings = followSettings.effectivePageTurnSettings(usesEInkTheme: true)
    try expect(eInkFollowSettings.mode == .paged, "Reader EInk page animation default mode mismatch")
    try expect(eInkFollowSettings.turnStyle == .none, "Reader EInk page animation default style mismatch")

    let scroll = ReaderBookPageAnimation(readConfig: .object(["pageAnim": .number(3)]))
    let scrollSettings = scroll.effectiveSettings(default: defaultSettings)
    try expect(scroll == .scroll, "Reader book page animation Android scroll parse mismatch")
    try expect(scrollSettings.mode == .verticalScroll, "Reader book page animation scroll mode mismatch")
    try expect(scrollSettings.turnStyle == .simulation, "Reader book page animation scroll style mismatch")

    let savedConfig = ReaderBookPageAnimation.cover.applying(to: .object(["unknown": .string("keep")]))
    try expect(savedConfig.objectValue?["pageAnim"] == .number(0), "Reader book page animation readConfig pageAnim mismatch")
    try expect(savedConfig.objectValue?["unknown"] == .string("keep"), "Reader book page animation readConfig preservation mismatch")

    let rawAndroidJSON = ReaderBookPageAnimation.followDefault.applying(toRawAndroidJSON: .object([
        "readConfig": .object(["unknown": .string("keep-raw")]),
        "unknownBookField": .bool(true)
    ]))
    let rawObject = try expectValue(rawAndroidJSON?.objectValue, "Reader book page animation raw Android JSON missing")
    let rawReadConfig = try expectValue(rawObject["readConfig"]?.objectValue, "Reader book page animation raw readConfig missing")
    try expect(rawReadConfig["pageAnim"] == .number(-1), "Reader book page animation raw pageAnim mismatch")
    try expect(rawReadConfig["unknown"] == .string("keep-raw"), "Reader book page animation raw readConfig preservation mismatch")
    try expect(rawObject["unknownBookField"] == .bool(true), "Reader book page animation raw book preservation mismatch")

    let book = ShelfBook(
        id: "reader-page-animation-book",
        title: "Reader Page Animation Book",
        readConfig: nil,
        rawAndroidJSON: .object(["readConfig": .object(["pageAnim": .string("4")])])
    )
    try expect(ReaderBookPageAnimation(book: book) == .none, "Reader book page animation raw fallback mismatch")
    try expect(
        ReaderBookPageAnimation(interactionSettings: ReaderInteractionSettings(mode: .verticalScroll, turnStyle: .cover)) == .scroll,
        "Reader book page animation interaction mapping mismatch"
    )
}

func testReaderReadMenuHelpDocument() throws {
    let document = ReaderReadMenuHelp.document
    try expect(document.androidAssetName == "readMenuHelp", "Reader help Android asset mapping mismatch")
    try expect(document.title == "阅读界面帮助", "Reader help title mismatch")
    let sectionIDs = Set(document.sections.map(\.id))
    try expect(sectionIDs.isSuperset(of: ["main-menu", "search", "read-aloud", "appearance", "settings"]), "Reader help sections mismatch")
    let allItems = document.sections.flatMap(\.items)
    try expect(allItems.contains { $0.id == "page-animation" && $0.detail.contains("本书翻页动画") }, "Reader help page animation item mismatch")
    try expect(allItems.contains { $0.id == "search-scope" && $0.detail.contains("缓存") }, "Reader help search scope item mismatch")
    try expect(allItems.contains { $0.id == "tap-actions" && $0.detail.contains("点击区域") }, "Reader help tap actions item mismatch")
}

func testReaderChapterLink() throws {
    let chapter = SourceChapter(
        title: "第一章",
        url: "/chapter/1,{\"headers\":{\"User-Agent\":\"Read\"}}",
        order: 0
    )
    let link = try expectValue(
        ReaderChapterLink(chapter: chapter, fallbackTitle: nil, bases: ["https://reader.example.invalid/book/index.html"]),
        "Reader chapter link should be available"
    )
    try expect(link.title == "第一章", "Reader chapter link title mismatch")
    try expect(
        link.displayURL == "/chapter/1,{\"headers\":{\"User-Agent\":\"Read\"}}",
        "Reader chapter link display URL should preserve raw chapter URL"
    )
    try expect(
        link.openURL?.absoluteString == "https://reader.example.invalid/chapter/1",
        "Reader chapter link open URL should clean Android request options"
    )
    try expect(
        ReaderChapterLink.cleanedWebURLString("https://reader.example.invalid/chapter##tag") == "https://reader.example.invalid/chapter",
        "Reader chapter link should clean fragment rule marker"
    )
    try expect(
        ReaderChapterLink.webURL(from: "javascript:alert(1)") == nil,
        "Reader chapter link should reject JavaScript URLs"
    )
    try expect(
        ReaderChapterLink(chapter: SourceChapter(title: "缺链接", order: 0), fallbackTitle: "缺链接") == nil,
        "Reader chapter link should be nil without URL"
    )
}

func testReaderBookInfo() throws {
    let book = ShelfBook(
        id: "reader-book-info",
        title: "阅读信息书籍",
        author: "信息作者",
        sourceID: "https://reader-info.example.invalid/source",
        sourceName: "信息书源",
        bookURL: "https://reader-info.example.invalid/books/1/index.html",
        kind: "都市, 完结",
        coverURL: "/cover.jpg",
        intro: "旧简介",
        wordCount: "12万字",
        customCoverURL: "/custom-cover.jpg##cover-rule",
        customIntro: "自定义简介",
        canUpdate: false,
        rawAndroidJSON: .object([
            "tocUrl": .string("/books/1/toc,{\"headers\":{\"User-Agent\":\"Read\"}}")
        ]),
        latestChapterTitle: "第十章",
        updatedAt: "2026-07-06T08:00:00Z",
        lastReadAt: "2026-07-06T09:00:00Z"
    )
    let chapter = SourceChapter(
        title: "第九章",
        url: "chapter/9,{\"headers\":{\"User-Agent\":\"Read\"}}",
        order: 8
    )
    let info = ReaderBookInfo(book: book, currentChapter: chapter)

    try expect(info.title == "阅读信息书籍", "Reader book info title mismatch")
    try expect(info.author == "信息作者", "Reader book info author mismatch")
    try expect(info.sourceDisplayName == "信息书源", "Reader book info source display mismatch")
    try expect(info.statusText == "已关闭书架更新", "Reader book info canUpdate status mismatch")
    try expect(info.intro == "自定义简介", "Reader book info custom intro priority mismatch")
    try expect(info.coverURL == "/custom-cover.jpg##cover-rule", "Reader book info custom cover priority mismatch")
    try expect(info.tocURL == "/books/1/toc,{\"headers\":{\"User-Agent\":\"Read\"}}", "Reader book info tocURL mismatch")
    try expect(info.currentChapterTitle == "第九章", "Reader book info current chapter title mismatch")
    try expect(info.labels == ["12万字", "都市", "完结"], "Reader book info labels mismatch")
    try expect(info.shareText?.contains("阅读信息书籍") == true, "Reader book info share text mismatch")
    try expect(
        info.openTOCURL?.absoluteString == "https://reader-info.example.invalid/books/1/toc",
        "Reader book info should clean Android request options from toc URL"
    )
    try expect(
        info.openCoverURL?.absoluteString == "https://reader-info.example.invalid/custom-cover.jpg",
        "Reader book info should clean cover rule marker"
    )
    try expect(
        info.openCurrentChapterURL?.absoluteString == "https://reader-info.example.invalid/books/1/chapter/9",
        "Reader book info should resolve relative chapter URL"
    )
    try expect(
        ReaderBookInfo.webURL(from: "javascript:alert(1)") == nil,
        "Reader book info should reject JavaScript URLs"
    )

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
        "bookSourceName": .string("Reader Info Callback Source"),
        "bookSourceUrl": .string("https://reader-info.example.invalid/source"),
        "enabled": .bool(true),
        "eventListener": .bool(true),
        "ruleContent": .object([
            "callBackJs": .string("event + ':' + result + ':' + book.name + ':' + (chapter ? chapter.title : '')")
        ])
    ]))
    var resolver = BookshelfSourceActionCallbackResolver(repository: repository)
    let titleCallback = try resolver.handle(
        event: .clickBookName,
        book: book,
        chapter: chapter,
        result: info.title
    )
    try expect(
        titleCallback.callbackExecutionResult?.value == .string("clickBookName:阅读信息书籍:阅读信息书籍:第九章"),
        "Reader book info title callback should inject title result"
    )
    try expect(!titleCallback.shouldRunDefaultAction, "Reader book info handled title callback should suppress default copy")

    let longAuthorCallback = try resolver.handle(
        event: .longClickAuthor,
        book: book,
        chapter: chapter,
        result: info.author
    )
    try expect(
        longAuthorCallback.callbackExecutionResult?.value == .string("longClickAuthor:信息作者:阅读信息书籍:第九章"),
        "Reader book info long author callback should inject author result"
    )

    let labelCallback = try resolver.handle(
        event: .clickBookLabel,
        book: book,
        chapter: chapter,
        result: info.labels.last
    )
    try expect(
        labelCallback.callbackExecutionResult?.value == .string("clickBookLabel:完结:阅读信息书籍:第九章"),
        "Reader book info label callback should inject label result"
    )

    let noisyIntroInfo = ReaderBookInfo(book: ShelfBook(
        id: "reader-book-info-noisy-intro",
        title: "简介间距书籍",
        intro: "旧简介",
        customIntro: "\n<p>第一段&nbsp;&nbsp;简介</p>\n\n<br><div>第二段</div>\n"
    ))
    try expect(
        noisyIntroInfo.intro == "第一段 简介\n第二段",
        "Reader book info panel should normalize stored intro spacing"
    )
}

func testReaderSourceActionInfo() throws {
    let source = BookSourceEnvelope(raw: [
        "bookSourceName": .string("阅读来源"),
        "bookSourceUrl": .string("https://reader-source-action.example.invalid/source"),
        "enabled": .bool(true),
        "loginUrl": .string("/login"),
        "ruleContent": .string(#"{"payAction":"java.put('paid', chapter.title); true"}"#)
    ])
    let book = ShelfBook(
        id: "reader-source-action-book",
        title: "来源操作书籍",
        sourceID: "https://reader-source-action.example.invalid/source",
        sourceName: "阅读来源",
        bookURL: "https://reader-source-action.example.invalid/book/1"
    )
    let vipChapter = SourceChapter(
        title: "VIP章节",
        url: "https://reader-source-action.example.invalid/book/1/chapter/1",
        order: 0,
        isVIP: true,
        isPay: false
    )
    let info = try expectValue(
        ReaderSourceActionInfo(
            book: book,
            sourceRecord: CompatibilityRepository.StoredBookSource(storageID: "source-storage", source: source),
            currentChapter: vipChapter
        ),
        "Reader source action info should be available"
    )
    try expect(info.sourceName == "阅读来源", "Reader source action source name mismatch")
    try expect(info.sourceID == "https://reader-source-action.example.invalid/source", "Reader source action source ID mismatch")
    try expect(info.canLogin, "Reader source action login visibility mismatch")
    try expect(info.shouldShowChapterPay, "Reader source action pay visibility mismatch")
    try expect(info.hasExecutablePayAction, "Reader source action payAction parse mismatch")
    try expect(info.canEditSource, "Reader source action edit source mismatch")
    try expect(info.canDisableSource, "Reader source action disable source mismatch")

    var disabledSource = source
    disabledSource.raw["enabled"] = .bool(false)
    let disabledInfo = try expectValue(
        ReaderSourceActionInfo(
            book: book,
            sourceRecord: CompatibilityRepository.StoredBookSource(storageID: "source-storage", source: disabledSource),
            currentChapter: vipChapter
        ),
        "Reader disabled source action info should be available"
    )
    try expect(disabledInfo.statusText == "已禁用", "Reader source action disabled status mismatch")
    try expect(!disabledInfo.canDisableSource, "Reader source action should not disable disabled source again")

    let paidChapter = SourceChapter(title: "已购章节", order: 1, isVIP: true, isPay: true)
    let paidInfo = try expectValue(
        ReaderSourceActionInfo(
            book: book,
            sourceRecord: CompatibilityRepository.StoredBookSource(storageID: "source-storage", source: source),
            currentChapter: paidChapter
        ),
        "Reader paid source action info should be available"
    )
    try expect(!paidInfo.shouldShowChapterPay, "Reader source action should hide paid chapter pay item")

    let localBook = ShelfBook(
        id: "reader-source-action-local",
        title: "本地书",
        sourceID: "loc_book",
        bookURL: "file:///tmp/book.txt"
    )
    try expect(
        ReaderSourceActionInfo(
            book: localBook,
            sourceRecord: CompatibilityRepository.StoredBookSource(storageID: "source-storage", source: source),
            currentChapter: vipChapter
        ) == nil,
        "Reader source action should be hidden for local books"
    )
}

func testDictionaryLookupRequestAndResult() throws {
    let rule = DictionaryRuleEnvelope(raw: [
        "id": .string("dict.synthetic"),
        "name": .string("Synthetic Dictionary"),
        "urlRule": .string("https://dict.example.invalid/lookup?word={{word}}&page={{page}}"),
        "method": .string("POST"),
        "body": .string("word={{word}}&page={{pageNo}}"),
        "headers": .object([
            "X-Word": .string("{{word}}"),
            "X-Page": .string("{{pageIndex}}")
        ]),
        "charset": .string("gbk"),
        "showRule": .string("$.items[0].definition"),
        "sortNumber": .number(7),
        "enabled": .bool(true),
        "unknownCompatibilityField": .string("preserve-dict-lookup")
    ])

    try expect(rule.requestMethod == "POST", "Dictionary request method alias mismatch")
    try expect(rule.requestBody == "word={{word}}&page={{pageNo}}", "Dictionary request body alias mismatch")
    try expect(rule.charset == "gbk", "Dictionary charset alias mismatch")

    let request = try DictionaryLookupRequestBuilder().request(rule: rule, word: "synthetic", page: 2)
    try expect(request.method == "POST", "Dictionary lookup request method mismatch")
    try expect(request.url == "https://dict.example.invalid/lookup?word=synthetic&page=2", "Dictionary lookup URL render mismatch")
    try expect(request.body == "word=synthetic&page=2", "Dictionary lookup body render mismatch")
    try expect(request.headers["X-Word"] == "synthetic", "Dictionary lookup header word render mismatch")
    try expect(request.headers["X-Page"] == "1", "Dictionary lookup page index render mismatch")
    try expect(request.charset == "gbk", "Dictionary lookup charset mismatch")

    let response: JSONValue = .object([
        "items": .array([
            .object([
                "definition": .string("Synthetic definition")
            ])
        ])
    ])
    let result = try DictionaryLookupResultRenderer().result(
        rule: rule,
        word: "synthetic",
        response: response
    )
    try expect(result.ruleID == "dict.synthetic", "Dictionary lookup result rule id mismatch")
    try expect(result.ruleName == "Synthetic Dictionary", "Dictionary lookup result rule name mismatch")
    try expect(result.word == "synthetic", "Dictionary lookup result word mismatch")
    try expect(result.values == ["Synthetic definition"], "Dictionary lookup result render mismatch")

    let dataResult = try DictionaryLookupResultRenderer().result(
        rule: rule,
        word: "synthetic",
        responseData: Data(#"{"items":[{"definition":"Synthetic definition"}]}"#.utf8)
    )
    try expect(dataResult.firstValue == "Synthetic definition", "Dictionary lookup JSON data render mismatch")

    let failingRule = DictionaryRuleEnvelope(raw: [
        "id": .string("dict.missing"),
        "name": .string("Missing Dictionary"),
        "urlRule": .string("https://dict.example.invalid/missing?word={{word}}"),
        "showRule": .string("$.definition"),
        "enabled": .bool(true)
    ])
    var runner = DictionaryLookupRunner(transport: MockSourceTransport(responses: [
        "https://dict.example.invalid/lookup?word=synthetic&page=1": SourceResponse(
            bodyString: #"{"items":[{"definition":"Runner definition"}]}"#
        )
    ]))
    let batch = runner.lookup(word: "synthetic", rules: [rule, failingRule])
    try expect(batch.results.map(\.firstValue) == ["Runner definition"], "Dictionary lookup runner result mismatch")
    try expect(batch.failures.first?.ruleID == "dict.missing", "Dictionary lookup runner failure rule mismatch")
    try expect(batch.failures.first?.statusCode == 404, "Dictionary lookup runner failure status mismatch")
}

func testCoverSearchRequestAndResult() throws {
    let rule = CoverRuleEnvelope(raw: [
        "enable": .bool(true),
        "searchUrl": .string("https://cover.example.invalid/search?name={{name}}&author={{author}}&page={{page}}"),
        "method": .string("POST"),
        "body": .string("name={{name}}&author={{author}}&page={{pageNo}}"),
        "headers": .object([
            "X-Book": .string("{{bookName}}"),
            "X-Author": .string("{{bookAuthor}}"),
            "X-Page": .string("{{pageIndex}}")
        ]),
        "charset": .string("gbk"),
        "coverRule": .string("$.items[*].cover"),
        "unknownCompatibilityField": .string("preserve-cover-search")
    ])

    try expect(rule.requestMethod == "POST", "Cover search request method alias mismatch")
    try expect(rule.requestBody == "name={{name}}&author={{author}}&page={{pageNo}}", "Cover search request body alias mismatch")
    try expect(rule.charset == "gbk", "Cover search charset alias mismatch")

    let request = try CoverSearchRequestBuilder().request(
        rule: rule,
        bookName: "Synthetic Book",
        author: "Fixture Author",
        page: 3
    )
    try expect(
        request.url == "https://cover.example.invalid/search?name=Synthetic Book&author=Fixture Author&page=3",
        "Cover search URL render mismatch"
    )
    try expect(request.method == "POST", "Cover search method mismatch")
    try expect(request.body == "name=Synthetic Book&author=Fixture Author&page=3", "Cover search body render mismatch")
    try expect(request.headers["X-Book"] == "Synthetic Book", "Cover search book header mismatch")
    try expect(request.headers["X-Author"] == "Fixture Author", "Cover search author header mismatch")
    try expect(request.headers["X-Page"] == "2", "Cover search page header mismatch")
    try expect(request.charset == "gbk", "Cover search charset mismatch")

    let response: JSONValue = .object([
        "items": .array([
            .object(["cover": .string("https://cover.example.invalid/a.jpg")]),
            .object(["cover": .string("https://cover.example.invalid/b.jpg")])
        ])
    ])
    let result = try CoverSearchResultRenderer().result(
        rule: rule,
        bookName: "Synthetic Book",
        author: "Fixture Author",
        response: response
    )
    try expect(result.ruleID == "https://cover.example.invalid/search?name={{name}}&author={{author}}&page={{page}}", "Cover search result rule id mismatch")
    try expect(result.bookName == "Synthetic Book", "Cover search result book mismatch")
    try expect(result.author == "Fixture Author", "Cover search result author mismatch")
    try expect(
        result.coverURLs == [
            "https://cover.example.invalid/a.jpg",
            "https://cover.example.invalid/b.jpg"
        ],
        "Cover search result URL extraction mismatch"
    )

    let dataResult = try CoverSearchResultRenderer().result(
        rule: rule,
        bookName: "Synthetic Book",
        responseData: Data(#"{"items":[{"cover":"https://cover.example.invalid/a.jpg"}]}"#.utf8)
    )
    try expect(dataResult.firstCoverURL == "https://cover.example.invalid/a.jpg", "Cover search JSON data render mismatch")
}

func testDirectLinkUploadRequestAndResult() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("direct-link-upload.seed", subdirectory: "Fixtures/golden"))
    guard
        let input = fixture["input"]?.objectValue,
        let ruleRaw = input["rule"]?.objectValue,
        let upload = input["upload"]?.objectValue,
        let fileName = upload["fileName"]?.stringValue,
        let mimeType = upload["mimeType"]?.stringValue,
        let payloadByteCount = upload["payloadByteCount"]?.numberValue,
        let content = upload["content"]?.stringValue,
        let page = upload["page"]?.numberValue,
        let mockResponse = input["mockResponse"],
        let expected = fixture["androidExpected"]?.objectValue,
        let expectedRequest = expected["request"]?.objectValue,
        let expectedHeaders = expectedRequest["headers"]?.objectValue,
        let expectedResult = expected["result"]?.objectValue,
        let expectedDownloadURLs = expectedResult["downloadURLs"]?.arrayValue?.compactMap(\.stringValue)
    else {
        throw SmokeTestError.failed("Invalid direct link upload golden fixture")
    }

    let rule = DirectLinkUploadRuleEnvelope(raw: ruleRaw)
    try expect(rule.requestMethod == "POST", "Direct link upload request method alias mismatch")
    try expect(
        rule.requestBody == "name={{fileName}}&size={{size}}&type={{mimeType}}&content={{content}}",
        "Direct link upload request body alias mismatch"
    )
    try expect(rule.charset == "utf-8", "Direct link upload charset alias mismatch")

    let request = try DirectLinkUploadRequestBuilder().request(
        rule: rule,
        fileName: fileName,
        mimeType: mimeType,
        payloadByteCount: Int(payloadByteCount),
        fileContent: content,
        page: Int(page)
    )
    try expect(request.method == expectedRequest["method"]?.stringValue, "Direct link upload method mismatch")
    try expect(request.url == expectedRequest["url"]?.stringValue, "Direct link upload URL render mismatch")
    try expect(request.body == expectedRequest["body"]?.stringValue, "Direct link upload body render mismatch")
    try expect(request.charset == expectedRequest["charset"]?.stringValue, "Direct link upload charset mismatch")
    try expect(
        request.headers == expectedHeaders.compactMapValues(\.stringValue),
        "Direct link upload header render mismatch"
    )

    let androidDefaultRule = DirectLinkUploadRuleEnvelope(raw: [
        "uploadUrl": .string(#"https://upload.example.invalid/file,{"method":"POST","body":{"file":"fileRequest","token":"abc"},"type":"multipart/form-data"}"#),
        "downloadUrlRule": .string("$.download"),
        "summary": .string("Android direct-link upload"),
        "compress": .bool(true)
    ])
    let androidDefaultPlan = try DirectLinkUploadRequestBuilder().uploadPlan(
        rule: androidDefaultRule,
        fileName: "synthetic.txt",
        mimeType: "text/plain",
        payloadByteCount: 13
    )
    try expect(androidDefaultPlan.request.method == "POST", "Direct link upload default rule method mismatch")
    try expect(
        androidDefaultPlan.request.url == "https://upload.example.invalid/file",
        "Direct link upload default rule URL should strip inline options"
    )
    try expect(
        androidDefaultPlan.multipartContentType == "multipart/form-data",
        "Direct link upload multipart type mismatch"
    )
    try expect(androidDefaultPlan.isCompressed, "Direct link upload should plan Android compression")
    try expect(
        androidDefaultPlan.effectiveFileName == "synthetic.txt.zip",
        "Direct link upload compressed file name mismatch"
    )
    try expect(
        androidDefaultPlan.effectiveContentType == "application/zip",
        "Direct link upload compressed content type mismatch"
    )
    try expect(
        androidDefaultPlan.fileParts == [
            DirectLinkUploadMultipartPart.file(
                name: "file",
                fileName: "synthetic.txt.zip",
                contentType: "application/zip",
                payloadByteCount: 13
            )
        ],
        "Direct link upload fileRequest multipart replacement mismatch"
    )
    try expect(
        androidDefaultPlan.textParts == [
            DirectLinkUploadMultipartPart.text(name: "token", value: "abc")
        ],
        "Direct link upload text multipart fields mismatch"
    )

    let zipPlan = try DirectLinkUploadRequestBuilder().uploadPlan(
        rule: androidDefaultRule,
        fileName: "archive.zip",
        mimeType: "application/zip",
        payloadByteCount: 21
    )
    try expect(!zipPlan.isCompressed, "Direct link upload should not recompress application/zip payloads")
    try expect(zipPlan.effectiveFileName == "archive.zip", "Direct link upload zip file name mismatch")
    try expect(zipPlan.effectiveContentType == "application/zip", "Direct link upload zip content type mismatch")

    let result = try DirectLinkUploadResultRenderer().result(
        rule: rule,
        fileName: fileName,
        response: mockResponse
    )
    try expect(result.ruleID == expectedResult["ruleID"]?.stringValue, "Direct link upload result rule id mismatch")
    try expect(result.summary == expectedResult["summary"]?.stringValue, "Direct link upload result summary mismatch")
    try expect(result.fileName == expectedResult["fileName"]?.stringValue, "Direct link upload result file name mismatch")
    try expect(result.compress == expectedResult["compress"]?.boolValue, "Direct link upload result compress mismatch")
    try expect(result.downloadURLs == expectedDownloadURLs, "Direct link upload result URL extraction mismatch")

    let dataResult = try DirectLinkUploadResultRenderer().result(
        rule: rule,
        fileName: fileName,
        responseData: Data(#"{"download":"https://download.example.invalid/file/synthetic.txt"}"#.utf8)
    )
    try expect(
        dataResult.firstDownloadURL == "https://download.example.invalid/file/synthetic.txt",
        "Direct link upload JSON data render mismatch"
    )
}

func testPurifyGoldenAndChineseConversion() throws {
    let rules = try JSONDecoder().decode([ReplaceRule].self, from: fixtureData("replace-rules.seed"))
    let fixture = try RoundTrip.decodeObject(fixtureData("replace.seed", subdirectory: "Fixtures/golden"))
    let report = ReplaceGoldenRunner().run(rules: rules, fixture: fixture)
    let aliasFixture = try RoundTrip.decodeObject(fixtureData("replace-android-fields.seed", subdirectory: "Fixtures/golden"))
    let aliasReport = ReplaceGoldenRunner().run(rules: [], fixture: aliasFixture)
    let scopeFixture = try RoundTrip.decodeObject(fixtureData("replace-scope.seed", subdirectory: "Fixtures/golden"))
    let scopeReport = ReplaceGoldenRunner().run(rules: [], fixture: scopeFixture)
    let conversionFixture = try RoundTrip.decodeObject(fixtureData("replace-conversion.seed", subdirectory: "Fixtures/golden"))
    let conversionReport = ReplaceGoldenRunner().run(rules: [], fixture: conversionFixture)

    try expect(report.isEmpty, "Replace golden runner should not report diff")
    try expect(aliasReport.isEmpty, "Android-style replace golden runner should not report diff")
    try expect(scopeReport.isEmpty, "Replace scope golden runner should not report diff")
    try expect(conversionReport.isEmpty, "Replace conversion golden runner should not report diff")

    let converter = ChineseTextConverter()
    try expect(converter.convert("繁體後臺發佈", mode: .simplified) == "繁体后台发布", "Simplified Chinese conversion mismatch")
    try expect(converter.convert("繁体后台发布", mode: .traditional) == "繁體後台發佈", "Traditional Chinese conversion mismatch")

    let conversionRule = ReplaceRule(raw: [
        "name": .string("cleanup"),
        "pattern": .string("[AD]"),
        "replacement": .string(""),
        "isEnabled": .bool(true),
        "scope": .string("content"),
        "order": .number(1)
    ])
    let output = PurifyEngine().apply(
        [conversionRule],
        to: "繁體[AD]",
        options: PurifyOptions(scope: "content", conversionMode: .simplified)
    )
    try expect(output == "繁体", "Purify conversion option mismatch")
}

func testReplaceAdvancedGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("replace-advanced.seed", subdirectory: "Fixtures/golden"))
    guard let input = fixture["input"], let expected = fixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid replace advanced golden fixture")
    }

    let actual = try replaceAdvancedGoldenSummary(input: input)
    let report = CompatibilityGoldenSuite().diff(expected: expected, actual: actual, kind: .field)
    if !report.isEmpty {
        let details = report.entries.prefix(8)
            .map { "\($0.path): expected=\($0.expected) actual=\($0.actual)" }
            .joined(separator: "; ")
        throw SmokeTestError.failed("Replace advanced golden fixture diff: \(details)")
    }
}

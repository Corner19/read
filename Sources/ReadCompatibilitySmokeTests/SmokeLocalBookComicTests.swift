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

func syntheticEpubData() throws -> Data {
    let entries: [String: Data] = [
        "META-INF/container.xml": Data("""
        <?xml version="1.0"?>
        <container>
          <rootfiles>
            <rootfile full-path="OPS/package.opf" media-type="application/oebps-package+xml"/>
          </rootfiles>
        </container>
        """.utf8),
        "META-INF/encryption.xml": Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <encryption>
          <EncryptedData>
            <EncryptionMethod Algorithm="urn:read-ios:synthetic-epub-encryption"/>
            <CipherData>
              <CipherReference URI="OPS/fonts/obfuscated.otf"/>
            </CipherData>
          </EncryptedData>
        </encryption>
        """.utf8),
        "OPS/package.opf": Data("""
        <?xml version="1.0"?>
        <package>
          <metadata>
            <dc:title>Synthetic EPUB</dc:title>
            <dc:creator>Fixture Author</dc:creator>
            <meta name="cover" content="cover-image"/>
          </metadata>
          <manifest>
            <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
            <item id="cover-image" href="images/cover.png" media-type="image/png" properties="cover-image"/>
            <item id="style" href="style/book.css" media-type="text/css"/>
            <item id="remote-style" href="https://epub.example.invalid/remote.css" media-type="text/css"/>
            <item id="c1" href="chapter1.xhtml" media-type="application/xhtml+xml"/>
            <item id="c2" href="chapter2.xhtml" media-type="application/xhtml+xml"/>
          </manifest>
          <spine>
            <itemref idref="c1"/>
            <itemref idref="c2"/>
          </spine>
        </package>
        """.utf8),
        "OPS/chapter1.xhtml": Data("""
        <html><head><title>Chapter One</title></head><body>
          <p>Line one &amp; line two.</p>
          <section id="section-1"><h2>Nested Section</h2><br/><p>Nested body.</p></section>
        </body></html>
        """.utf8),
        "OPS/chapter2.xhtml": Data("""
        <html><head><title>Chapter Two</title></head><body>
          <p>Second chapter.</p>
          <img src="https://epub.example.invalid/remote-image.jpg" alt="Synthetic remote"/>
        </body></html>
        """.utf8),
        "OPS/nav.xhtml": Data("""
        <html><body>
          <nav epub:type="toc"><ol>
            <li><a href="chapter1.xhtml">Navigation One</a>
              <ol>
                <li><a href="chapter1.xhtml#section-1">Nested Jump</a></li>
              </ol>
            </li>
            <li><a href="chapter2.xhtml">Navigation Two</a></li>
          </ol></nav>
          <nav epub:type="landmarks"><ol>
            <li><a href="chapter1.xhtml#start">Start Reading</a></li>
          </ol></nav>
          <nav epub:type="page-list"><ol>
            <li><a href="chapter1.xhtml#page-1">1</a></li>
            <li><a href="chapter2.xhtml#page-2">2</a></li>
          </ol></nav>
          <nav epub:type="footnotes"><ol>
            <li><a href="chapter2.xhtml#note-1">Synthetic Note</a></li>
          </ol></nav>
        </body></html>
        """.utf8),
        "OPS/images/cover.png": Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A]),
        "OPS/style/book.css": Data("body { line-height: 1.6; }".utf8),
        "OPS/fonts/obfuscated.otf": Data("synthetic encrypted font payload".utf8)
    ]
    let archive = try Archive(data: Data(), accessMode: .create)
    for (path, data) in entries {
        try archive.addEntry(
            with: path,
            type: .file,
            uncompressedSize: Int64(data.count),
            provider: { position, size in
                data.subdata(in: Int(position)..<min(Int(position) + size, data.count))
            }
        )
    }
    guard let data = archive.data else {
        throw SmokeTestError.failed("Missing synthetic EPUB data")
    }
    return data
}

func testTXTImportAndLocalBookRepository() throws {
    let text = """
    序言内容
    第1章 开始
    第一章正文
    第2章 继续
    第二章正文
    """
    let book = try TXTBookImporter().importBook(
        text: text,
        options: TXTImportOptions(title: "Synthetic TXT", author: "TXT Author")
    )

    try expect(book.format == .txt, "TXT import format mismatch")
    try expect(book.chapters.map(\.title) == ["序章", "第1章 开始", "第2章 继续"], "TXT chapter split mismatch")
    try expect(book.chapters[1].content.text == "第一章正文", "TXT chapter content mismatch")

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let id = try repository.saveLocalBook(book)
    let stored = try repository.localBook(id: id)

    try expect(stored == book, "Local TXT book repository round-trip mismatch")
}

func testTXTImportDetectsCommonChineseEncodings() throws {
    let importer = TXTBookImporter()
    let gb18030Text = """
    第1章 开始
    简体正文
    第2章 继续
    更多正文
    """
    let gb18030Book = try importer.importBook(
        data: encodedTextData(gb18030Text, encoding: .GB_18030_2000),
        options: TXTImportOptions(title: "Synthetic GB18030 TXT")
    )
    let forcedGB18030Data = try encodedTextData(gb18030Text, encoding: .GB_18030_2000)
    let forcedGB18030Book = try importer.importBook(
        data: forcedGB18030Data,
        options: TXTImportOptions(title: "Forced GB18030 TXT", charset: "gb18030")
    )

    try expect(
        gb18030Book.chapters.map(\.title) == ["第1章 开始", "第2章 继续"],
        "GB18030 TXT chapter split mismatch"
    )
    try expect(gb18030Book.chapters[0].content.text == "简体正文", "GB18030 TXT body mismatch")
    try expect(forcedGB18030Book.originalData == forcedGB18030Data, "Forced GB18030 TXT original data mismatch")
    try expect(forcedGB18030Book.charset == "gb18030", "Forced GB18030 TXT charset mismatch")
    try expect(forcedGB18030Book.chapters[0].content.text == "简体正文", "Forced GB18030 TXT body mismatch")

    let big5Text = """
    第1章 開始
    繁體正文
    第2章 繼續
    更多正文
    """
    let big5Book = try importer.importBook(
        data: encodedTextData(big5Text, encoding: .big5),
        options: TXTImportOptions(title: "Synthetic Big5 TXT")
    )

    try expect(
        big5Book.chapters.map(\.title) == ["第1章 開始", "第2章 繼續"],
        "Big5 TXT chapter split mismatch"
    )
    try expect(big5Book.chapters[0].content.text == "繁體正文", "Big5 TXT body mismatch")
}

func testTXTImportSplitsLongChapters() throws {
    let longBody = String(repeating: "甲乙丙丁戊", count: 3)
    let text = """
    第1章 长正文
    \(longBody)
    第2章 短正文
    短正文
    """
    let book = try TXTBookImporter().importBook(
        text: text,
        options: TXTImportOptions(title: "Synthetic Long TXT", maxChapterCharacters: 5)
    )

    try expect(
        book.chapters.map(\.title) == [
            "第1章 长正文 (1/3)",
            "第1章 长正文 (2/3)",
            "第1章 长正文 (3/3)",
            "第2章 短正文"
        ],
        "TXT long chapter title split mismatch"
    )
    try expect(book.chapters.map(\.order) == [0, 1, 2, 3], "TXT long chapter order mismatch")
    try expect(
        book.chapters.prefix(3).allSatisfy { $0.content.text.count <= 5 },
        "TXT long chapter chunk exceeded configured limit"
    )
    try expect(
        book.chapters.prefix(3).map(\.content.text).joined() == longBody,
        "TXT long chapter body was not preserved across chunks"
    )
    try expect(book.chapters[3].content.text == "短正文", "TXT short chapter should not split")
}

func testLocalFolderImportResourceMapping() throws {
    let result = LocalFolderBookImporter().importFolder(files: [
        LocalFolderFile(
            path: "/ReadFolder/02-GB18030.txt",
            data: try encodedTextData(
                """
                第1章 开始
                文件夹简体正文
                """,
                encoding: .GB_18030_2000
            )
        ),
        LocalFolderFile(
            path: "ReadFolder/01-UTF8.txt",
            data: Data("""
            第1章 开始
            文件夹 UTF-8 正文
            """.utf8)
        ),
        LocalFolderFile(path: "ReadFolder/Synthetic.epub", data: try syntheticEpubData()),
        LocalFolderFile(path: "ReadFolder/cover.PNG", data: Data([0x89, 0x50, 0x4E, 0x47])),
        LocalFolderFile(path: "ReadFolder/notes.md", data: Data("skip me".utf8)),
        LocalFolderFile(path: "ReadFolder/broken.epub", data: Data("not an epub".utf8)),
        LocalFolderFile(path: "ReadFolder/.DS_Store", data: Data())
    ])

    try expect(result.books.count == 3, "Local folder import book count mismatch")
    try expect(
        result.books.map(\.title).contains("01-UTF8")
            && result.books.map(\.title).contains("02-GB18030")
            && result.books.map(\.title).contains("Synthetic EPUB"),
        "Local folder imported titles mismatch"
    )
    try expect(
        result.books.first { $0.title == "02-GB18030" }?.chapters.first?.content.text == "文件夹简体正文",
        "Local folder GB18030 TXT body mismatch"
    )
    try expect(result.resources.map(\.path) == ["ReadFolder/cover.PNG"], "Local folder resource path mismatch")
    try expect(result.resources.first?.contentType == "image/png", "Local folder resource content type mismatch")
    try expect(result.resources.first?.byteCount == 4, "Local folder resource byte count mismatch")
    try expect(result.skippedPaths == ["ReadFolder/notes.md"], "Local folder skipped path mismatch")
    try expect(result.failures.map(\.path) == ["ReadFolder/broken.epub"], "Local folder failure path mismatch")

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    for book in result.books {
        _ = try repository.saveLocalBook(book)
    }
    let storedBooks = try repository.localBooks()
    try expect(storedBooks.count == 3, "Local folder imported books persistence mismatch")
}

func encodedTextData(_ text: String, encoding: CFStringEncodings) throws -> Data {
    let stringEncoding = String.Encoding(
        rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue))
    )
    guard let data = text.data(using: stringEncoding) else {
        throw SmokeTestError.failed("Cannot encode synthetic TXT fixture")
    }
    return data
}

func testTextTocRuleTXTImport() throws {
    let text = """
    Synthetic preface
    Part 1: Start
    First custom chapter body
    Part 2: Continue
    Second custom chapter body
    """
    let rules = [
        TextTocRuleEnvelope(raw: [
            "id": .string("disabled-rule"),
            "name": .string("Disabled Rule"),
            "rule": .string(#"^(Never Match)$"#),
            "serialNumber": .number(0),
            "enable": .bool(false)
        ]),
        TextTocRuleEnvelope(raw: [
            "id": .string("miss-rule"),
            "name": .string("Miss Rule"),
            "rule": .string(#"^(Volume\s+\d+)$"#),
            "serialNumber": .number(3),
            "enable": .bool(true)
        ]),
        TextTocRuleEnvelope(raw: [
            "id": .string("empty-rule"),
            "name": .string("Empty Rule"),
            "rule": .string("  "),
            "serialNumber": .number(1),
            "enable": .bool(true)
        ]),
        TextTocRuleEnvelope(raw: [
            "id": .string("invalid-rule"),
            "name": .string("Invalid Rule"),
            "rule": .string("("),
            "serialNumber": .number(2),
            "enable": .bool(true)
        ]),
        TextTocRuleEnvelope(raw: [
            "id": .string("part-rule"),
            "name": .string("Part Rule"),
            "rule": .string(#"(?m)^(Part\s+\d+:\s+.*)$"#),
            "example": .string("Part 1: Start"),
            "serialNumber": .number(4),
            "enable": .bool(true),
            "unknownCompatibilityField": .string("preserve-txt-toc-exec")
        ])
    ]

    let result = try TextTocRuleTXTImporter().importBook(
        text: text,
        title: "Synthetic TXT TOC",
        author: "TXT Author",
        rules: rules
    )

    try expect(result.selectedRuleID == "part-rule", "Text TOC rule selection mismatch")
    try expect(result.selectedRuleName == "Part Rule", "Text TOC rule selected name mismatch")
    try expect(result.attemptedRuleIDs == ["invalid-rule", "miss-rule", "part-rule"], "Text TOC rule attempted order mismatch")
    try expect(
        result.attempts.map(\.ruleID) == ["disabled-rule", "empty-rule", "invalid-rule", "miss-rule", "part-rule"],
        "Text TOC rule diagnostic order mismatch"
    )
    try expect(
        result.attempts.map(\.status) == [
            .skippedDisabled,
            .skippedEmptyRule,
            .invalidPattern,
            .notMatched,
            .matched
        ],
        "Text TOC rule diagnostic status mismatch"
    )
    try expect(
        result.attempts.first { $0.ruleID == "miss-rule" }?.chapterCount == 1,
        "Text TOC rule no-match chapter count mismatch"
    )
    try expect(
        result.attempts.first { $0.ruleID == "part-rule" }?.chapterCount == 3,
        "Text TOC rule matched chapter count mismatch"
    )
    try expect(
        result.document.chapters.map(\.title) == ["序章", "Part 1: Start", "Part 2: Continue"],
        "Text TOC rule chapter split mismatch"
    )
    try expect(result.document.chapters[0].content.text == "Synthetic preface", "Text TOC rule preface mismatch")
    try expect(result.document.chapters[1].content.text == "First custom chapter body", "Text TOC rule first body mismatch")
    try expect(result.document.chapters[2].content.text == "Second custom chapter body", "Text TOC rule second body mismatch")
}

func testLocalTextTocRuleRebuildResolver() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let text = """
    Part 1: Start
    First local chapter body
    Part 2: Continue
    Second local chapter body
    """
    let localBook = LocalBookDocument(
        title: "Local Rule TXT",
        author: "TXT Author",
        format: .txt,
        chapters: [
            LocalBookChapter(
                title: "正文",
                content: SourceChapterContent(text: text),
                order: 0
            )
        ]
    )
    let localBookID = try repository.saveLocalBook(localBook)
    let shelfBook = ShelfBook(
        id: "local-rule-book",
        title: "Local Rule TXT",
        author: "TXT Author",
        sourceID: "loc_book",
        bookURL: "local://txt/Local%20Rule%20TXT",
        latestChapterTitle: "旧章"
    )
    try repository.saveShelfBook(shelfBook)
    _ = try repository.saveTextTocRule(TextTocRuleEnvelope(raw: [
        "id": .string("part-rule"),
        "name": .string("Part Rule"),
        "rule": .string(#"(?m)^(Part\s+\d+:\s+.*)$"#),
        "serialNumber": .number(0),
        "enable": .bool(true)
    ]))
    _ = try repository.replaceShelfBookChapters(
        [SourceChapter(title: "旧章", url: "local://old/chapter", order: 0)],
        bookID: shelfBook.id,
        sourceID: shelfBook.sourceID,
        cachedAt: "2026-07-01T00:00:00Z",
        deletesAllSourcesForBook: true
    )
    try repository.saveCachedChapter(CachedChapter(
        id: "old-local-cache",
        bookID: shelfBook.id,
        sourceID: shelfBook.sourceID,
        chapterURL: "local://old/chapter",
        chapterTitle: "旧章",
        content: SourceChapterContent(text: "old"),
        cachedAt: "2026-07-01T00:00:00Z"
    ))

    let result = try LocalTextTocRuleRebuildResolver().rebuild(
        book: shelfBook,
        repository: repository,
        cachedAt: "2026-07-06T00:00:00Z"
    )

    try expect(result.localBookID == localBookID, "Local TXT TOC rebuild should resolve saved local book ID")
    try expect(result.selectedRuleID == "part-rule", "Local TXT TOC rebuild selected rule mismatch")
    try expect(result.savedChapterCount == 2, "Local TXT TOC rebuild saved chapter count mismatch")
    try expect(result.cachedChapterCount == 2, "Local TXT TOC rebuild cached chapter count mismatch")
    try expect(result.deletedCachedChapterCount == 1, "Local TXT TOC rebuild should delete stale cache")
    try expect(
        result.chapters.map(\.title) == ["Part 1: Start", "Part 2: Continue"],
        "Local TXT TOC rebuild shelf chapters mismatch"
    )
    let storedLocalBook = try expectValue(
        try repository.localBook(id: localBookID),
        "Local TXT TOC rebuild stored local book missing"
    )
    try expect(
        storedLocalBook.chapters.map(\.content.text) == ["First local chapter body", "Second local chapter body"],
        "Local TXT TOC rebuild local book content mismatch"
    )
    let shelfChapters = try repository.shelfBookChapters(bookID: shelfBook.id, sourceID: "loc_book")
    try expect(
        shelfChapters.map(\.chapterTitle) == ["Part 1: Start", "Part 2: Continue"],
        "Local TXT TOC rebuild repository shelf chapters mismatch"
    )
    let cachedChapters = try repository.cachedChapters(bookID: shelfBook.id, sourceID: "loc_book")
    try expect(cachedChapters.count == 2, "Local TXT TOC rebuild repository cache count mismatch")
    try expect(
        !cachedChapters.contains { $0.chapterURL == "local://old/chapter" },
        "Local TXT TOC rebuild should remove stale cached chapter"
    )
    let readerDocument = try expectValue(
        LocalTextBookResolver.readerDocument(
            bookTitle: result.book.title,
            localDocument: result.document,
            chapter: result.chapters[1]
        ),
        "Local TXT TOC rebuild reader document missing"
    )
    try expect(readerDocument.chapterTitle == "Part 2: Continue", "Local TXT TOC rebuild reader chapter mismatch")
    try expect(
        result.trace.events.contains { $0.message.contains("重建TXT目录") },
        "Local TXT TOC rebuild trace missing"
    )
}

func testLocalTextCharsetUpdateResolver() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let text = """
    Part 1: Start
    简体正文
    Part 2: Continue
    更多正文
    """
    let originalData = try encodedTextData(text, encoding: .GB_18030_2000)
    let localBook = LocalBookDocument(
        title: "Charset TXT",
        author: "TXT Author",
        format: .txt,
        chapters: [
            LocalBookChapter(
                title: "正文",
                content: SourceChapterContent(text: "old"),
                order: 0
            )
        ],
        originalData: originalData,
        charset: "utf-8"
    )
    let localBookID = try repository.saveLocalBook(localBook)
    let shelfBook = ShelfBook(
        id: "charset-book",
        title: "Charset TXT",
        author: "TXT Author",
        sourceID: "loc_book",
        bookURL: "local://txt/Charset%20TXT"
    )
    try repository.saveShelfBook(shelfBook)
    _ = try repository.saveTextTocRule(TextTocRuleEnvelope(raw: [
        "id": .string("part-rule"),
        "name": .string("Part Rule"),
        "rule": .string(#"(?m)^(Part\s+\d+:\s+.*)$"#),
        "serialNumber": .number(0),
        "enable": .bool(true)
    ]))
    try repository.saveCachedChapter(CachedChapter(
        id: "old-charset-cache",
        bookID: shelfBook.id,
        sourceID: shelfBook.sourceID,
        chapterURL: "local://old/charset",
        chapterTitle: "旧章",
        content: SourceChapterContent(text: "old"),
        cachedAt: "2026-07-01T00:00:00Z"
    ))

    let result = try LocalTextCharsetUpdateResolver().update(
        book: shelfBook,
        charset: "gb18030",
        repository: repository,
        cachedAt: "2026-07-06T00:00:00Z"
    )

    try expect(result.localBookID == localBookID, "Local TXT charset update local book ID mismatch")
    try expect(result.charset == "gb18030", "Local TXT charset update charset mismatch")
    try expect(result.selectedRuleID == "part-rule", "Local TXT charset update rule mismatch")
    try expect(result.savedChapterCount == 2, "Local TXT charset update chapter count mismatch")
    try expect(result.deletedCachedChapterCount == 1, "Local TXT charset update should delete stale cache")
    try expect(
        result.document.chapters.map(\.content.text) == ["简体正文", "更多正文"],
        "Local TXT charset update decoded content mismatch"
    )
    let storedLocalBook = try expectValue(
        try repository.localBook(id: localBookID),
        "Local TXT charset update stored local book missing"
    )
    try expect(storedLocalBook.originalData == originalData, "Local TXT charset update original data mismatch")
    try expect(storedLocalBook.charset == "gb18030", "Local TXT charset update stored charset mismatch")
    let storedShelfBook = try expectValue(
        try repository.shelfBooks().first { $0.id == shelfBook.id },
        "Local TXT charset update shelf book missing"
    )
    try expect(
        storedShelfBook.rawAndroidJSON?.objectValue?["charset"] == .string("gb18030"),
        "Local TXT charset update shelf raw charset mismatch"
    )
    let updatedCachedChapters = try repository.cachedChapters(bookID: shelfBook.id, sourceID: "loc_book")
    try expect(updatedCachedChapters.count == 2, "Local TXT charset update cache count mismatch")
    try expect(
        result.trace.events.contains { $0.message == "◇编码:gb18030" },
        "Local TXT charset update trace missing charset"
    )
}

func testEPUBImportAndRepository() throws {
    let book = try EPUBBookImporter().importBook(data: syntheticEpubData())

    try expect(book.format == .epub, "EPUB import format mismatch")
    try expect(book.title == "Synthetic EPUB", "EPUB title mismatch")
    try expect(book.author == "Fixture Author", "EPUB author mismatch")
    try expect(book.chapters.map(\.title) == ["Navigation One", "Navigation Two"], "EPUB nav chapter title mismatch")
    try expect(
        book.chapters.first?.content.text == "Line one & line two.\nNested Section\nNested body.",
        "EPUB HTML text cleanup mismatch"
    )
    try expect(
        book.chapters.first?.anchors?.map(\.identifier) == ["section-1"],
        "EPUB chapter anchor identifier mismatch"
    )
    try expect(
        book.chapters.first?.anchors?.map(\.sourceAttribute) == ["id"],
        "EPUB chapter anchor source attribute mismatch"
    )
    try expect(
        book.chapters.first?.anchors?.map(\.characterOffset) == [21],
        "EPUB chapter anchor offset mismatch"
    )
    try expect(
        book.chapters.first?.anchors?.map(\.order) == [0],
        "EPUB chapter anchor order mismatch"
    )
    try expect(book.cover?.path == "OPS/images/cover.png", "EPUB cover path mismatch")
    try expect(book.cover?.contentType == "image/png", "EPUB cover content type mismatch")
    try expect(book.cover?.byteCount == 6, "EPUB cover byte count mismatch")
    try expect(
        book.resources?.map(\.role) == [.cover, .navigation, .stylesheet],
        "EPUB resource role mapping mismatch"
    )
    try expect(
        book.navigationLinks?.map(\.navigationType) == ["toc", "toc", "toc", "landmarks", "page-list", "page-list", "footnotes"],
        "EPUB navigation link type mismatch"
    )
    try expect(
        book.navigationLinks?.map(\.href) == [
            "OPS/chapter1.xhtml",
            "OPS/chapter1.xhtml#section-1",
            "OPS/chapter2.xhtml",
            "OPS/chapter1.xhtml#start",
            "OPS/chapter1.xhtml#page-1",
            "OPS/chapter2.xhtml#page-2",
            "OPS/chapter2.xhtml#note-1"
        ],
        "EPUB navigation link href mismatch"
    )
    try expect(
        book.navigationLinks?.map(\.order) == [0, 1, 2, 3, 4, 5, 6],
        "EPUB navigation link order mismatch"
    )
    try expect(
        book.navigationLinks?.map(\.level) == [0, 1, 0, 0, 0, 0, 0],
        "EPUB nested navigation level mismatch"
    )
    try expect(
        book.navigationLinks?.map(\.parentTitle) == [nil, "Navigation One", nil, nil, nil, nil, nil],
        "EPUB nested navigation parent title mismatch"
    )
    try expect(
        book.navigationLinks?.map(\.parentHref) == [nil, "OPS/chapter1.xhtml", nil, nil, nil, nil, nil],
        "EPUB nested navigation parent href mismatch"
    )
    let tocDestinations = LocalBookReaderDestinationResolver()
        .destinations(
            for: book,
            options: ReaderRenderOptions(charactersPerLine: 100, linesPerPage: 1)
        )
        .filter { $0.navigationType == "toc" }
    try expect(tocDestinations.map(\.title) == ["Navigation One", "Nested Jump", "Navigation Two"], "EPUB TOC destination titles mismatch")
    try expect(tocDestinations.map(\.chapterIndex) == [0, 0, 1], "EPUB TOC destination chapter indexes mismatch")
    try expect(tocDestinations.map(\.pageIndex) == [0, 1, 0], "EPUB TOC destination page indexes mismatch")
    try expect(tocDestinations.map(\.characterOffset) == [0, 21, 0], "EPUB TOC destination offsets mismatch")
    try expect(tocDestinations.map(\.isFragmentTarget) == [false, true, false], "EPUB TOC destination fragment flag mismatch")
    try expect(tocDestinations[1].level == 1, "EPUB nested TOC destination level mismatch")
    try expect(tocDestinations[1].parentTitle == "Navigation One", "EPUB nested TOC destination parent title mismatch")
    try expect(tocDestinations[1].parentHref == "OPS/chapter1.xhtml", "EPUB nested TOC destination parent href mismatch")
    try expect(
        book.remoteResources?.map(\.url) == [
            "https://epub.example.invalid/remote.css",
            "https://epub.example.invalid/remote-image.jpg"
        ],
        "EPUB remote resource URL mismatch"
    )
    try expect(
        book.remoteResources?.map(\.role) == [.stylesheet, .image],
        "EPUB remote resource role mismatch"
    )
    try expect(
        book.remoteResources?.map(\.referencedBy) == ["manifest:remote-style", "OPS/chapter2.xhtml"],
        "EPUB remote resource reference mismatch"
    )
    let remoteCachePlan = LocalBookRemoteResourceCachePlanner().plan(
        for: book,
        cachedURLs: ["https://epub.example.invalid/remote.css"],
        options: LocalBookRemoteResourceCacheOptions(maxPendingCount: 1)
    )
    try expect(
        remoteCachePlan.entries.map(\.status) == [.cached, .pending],
        "EPUB remote resource cache state mismatch"
    )
    try expect(
        remoteCachePlan.cachedURLs == ["https://epub.example.invalid/remote.css"],
        "EPUB remote resource cached URL mismatch"
    )
    try expect(
        remoteCachePlan.URLsToFetch == ["https://epub.example.invalid/remote-image.jpg"],
        "EPUB remote resource pending URL mismatch"
    )
    let blockedRemotePlan = LocalBookRemoteResourceCachePlanner().plan(
        resources: [
            LocalBookRemoteResource(
                url: "https://epub.example.invalid/allowed-image.jpg",
                contentType: "image/jpeg",
                role: .image,
                order: 0
            ),
            LocalBookRemoteResource(
                url: "https://epub.example.invalid/limit-font.woff2",
                contentType: "font/woff2",
                role: .font,
                order: 1
            ),
            LocalBookRemoteResource(
                url: "http://epub.example.invalid/insecure.jpg",
                contentType: "image/jpeg",
                role: .image,
                order: 2
            ),
            LocalBookRemoteResource(
                url: "ftp://epub.example.invalid/unsupported.jpg",
                contentType: "image/jpeg",
                role: .image,
                order: 3
            ),
            LocalBookRemoteResource(
                url: "https://epub.example.invalid/other.bin",
                contentType: "application/octet-stream",
                role: .other,
                order: 4
            )
        ],
        options: LocalBookRemoteResourceCacheOptions(maxPendingCount: 1)
    )
    try expect(
        blockedRemotePlan.entries.map(\.status) == [.pending, .blocked, .blocked, .blocked, .blocked],
        "EPUB remote resource blocked status mismatch"
    )
    try expect(
        blockedRemotePlan.entries.map(\.blockReason) == [
            nil,
            .pendingLimitReached,
            .insecureHTTP,
            .unsupportedScheme,
            .unsupportedRole
        ],
        "EPUB remote resource blocked reason mismatch"
    )
    try expect(
        blockedRemotePlan.URLsToFetch == ["https://epub.example.invalid/allowed-image.jpg"],
        "EPUB remote resource limited fetch URL mismatch"
    )
    try expect(book.protectionInfo?.hasEncryptionXML == true, "EPUB encryption metadata was not detected")
    try expect(
        book.protectionInfo?.status == .detectedUnsupported,
        "EPUB encryption status mismatch"
    )
    try expect(
        book.protectionInfo?.sourcePath == "META-INF/encryption.xml",
        "EPUB encryption source path mismatch"
    )
    try expect(
        book.protectionInfo?.encryptedResources.map(\.path) == ["OPS/fonts/obfuscated.otf"],
        "EPUB encrypted resource path mismatch"
    )
    try expect(
        book.protectionInfo?.encryptedResources.map(\.algorithm) == ["urn:read-ios:synthetic-epub-encryption"],
        "EPUB encrypted resource algorithm mismatch"
    )
    try expect(
        book.protectionInfo?.encryptedResources.map(\.order) == [0],
        "EPUB encrypted resource order mismatch"
    )

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let id = try repository.saveLocalBook(book)
    let stored = try repository.localBook(id: id)
    let executionReport = try LocalBookRemoteResourceCacheExecutor().execute(
        plan: remoteCachePlan,
        repository: repository,
        fetcher: SmokeRemoteResourceFetcher(responses: [
            "https://epub.example.invalid/remote-image.jpg": LocalBookRemoteResourceFetchResult(
                contentType: "image/jpeg",
                data: Data([9, 8, 7])
            )
        ]),
        sourceID: "epub:Synthetic EPUB",
        cachedAt: "2026-07-04T00:00:00Z"
    )
    let cachedRemoteImage = try repository.cachedImage(url: "https://epub.example.invalid/remote-image.jpg")

    try expect(stored?.chapters.count == 2, "Stored EPUB chapter count mismatch")
    try expect(stored?.chapters.first?.href == "OPS/chapter1.xhtml", "Stored EPUB chapter href mismatch")
    try expect(stored?.chapters.first?.anchors == book.chapters.first?.anchors, "Stored EPUB chapter anchors mismatch")
    try expect(stored?.cover == book.cover, "Stored EPUB cover metadata mismatch")
    try expect(stored?.resources == book.resources, "Stored EPUB resource metadata mismatch")
    try expect(stored?.navigationLinks == book.navigationLinks, "Stored EPUB navigation links mismatch")
    try expect(stored?.remoteResources == book.remoteResources, "Stored EPUB remote resources mismatch")
    try expect(stored?.protectionInfo == book.protectionInfo, "Stored EPUB protection metadata mismatch")
    try expect(
        executionReport.entries.map(\.status) == [.skippedCached, .saved],
        "EPUB remote resource execution status mismatch"
    )
    try expect(
        executionReport.savedURLs == ["https://epub.example.invalid/remote-image.jpg"],
        "EPUB remote resource execution saved URL mismatch"
    )
    try expect(
        executionReport.skippedURLs == ["https://epub.example.invalid/remote.css"],
        "EPUB remote resource execution skipped URL mismatch"
    )
    try expect(executionReport.failedURLs.isEmpty, "EPUB remote resource execution should not fail")
    try expect(cachedRemoteImage?.data == Data([9, 8, 7]), "EPUB remote resource cached data mismatch")
    try expect(cachedRemoteImage?.contentType == "image/jpeg", "EPUB remote resource cached content type mismatch")
    try expect(cachedRemoteImage?.sourceID == "epub:Synthetic EPUB", "EPUB remote resource cached source id mismatch")
}

func testEPUBRemoteResourceURLSessionFetcher() throws {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [SmokeURLProtocol.self]
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }

    let resource = LocalBookRemoteResource(
        url: "https://epub.example.invalid/remote-image.jpg",
        contentType: "image/jpeg",
        role: .image,
        referencedBy: "OPS/chapter2.xhtml",
        order: 0
    )
    let fetcher = LocalBookRemoteResourceURLSessionFetcher(
        session: session,
        options: LocalBookRemoteResourceURLSessionFetchOptions(timeout: 5, maximumByteCount: 8)
    )

    var capturedMethod: String?
    var capturedURL: String?
    var capturedAccept: String?
    let fetched = try SmokeURLProtocol.withHandler({ request in
        capturedMethod = request.httpMethod
        capturedURL = request.url?.absoluteString
        capturedAccept = request.value(forHTTPHeaderField: "Accept")
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: resource.url)!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "image/jpeg"]
        )!
        return (response, Data([1, 2, 3]))
    }) {
        try fetcher.fetch(resource)
    }

    try expect(capturedMethod == "GET", "EPUB remote URLSession fetch method mismatch")
    try expect(capturedURL == resource.url, "EPUB remote URLSession fetch URL mismatch")
    try expect(capturedAccept?.hasPrefix("image/") == true, "EPUB remote URLSession accept header mismatch")
    try expect(fetched.contentType == "image/jpeg", "EPUB remote URLSession content type mismatch")
    try expect(fetched.data == Data([1, 2, 3]), "EPUB remote URLSession data mismatch")

    do {
        _ = try SmokeURLProtocol.withHandler({ request in
            let response = HTTPURLResponse(
                url: request.url ?? URL(string: resource.url)!,
                statusCode: 503,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "image/jpeg"]
            )!
            return (response, Data())
        }) {
            try fetcher.fetch(resource)
        }
        throw SmokeTestError.failed("EPUB remote URLSession fetch should reject HTTP 503")
    } catch let error as LocalBookRemoteResourceURLSessionFetchError {
        try expect(error == .httpStatus(503), "EPUB remote URLSession HTTP error mismatch")
    }

    let tinyFetcher = LocalBookRemoteResourceURLSessionFetcher(
        session: session,
        options: LocalBookRemoteResourceURLSessionFetchOptions(timeout: 5, maximumByteCount: 2)
    )
    do {
        _ = try SmokeURLProtocol.withHandler({ request in
            let response = HTTPURLResponse(
                url: request.url ?? URL(string: resource.url)!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "image/jpeg"]
            )!
            return (response, Data([1, 2, 3]))
        }) {
            try tinyFetcher.fetch(resource)
        }
        throw SmokeTestError.failed("EPUB remote URLSession fetch should enforce byte limit")
    } catch let error as LocalBookRemoteResourceURLSessionFetchError {
        try expect(
            error == .responseTooLarge(byteCount: 3, limit: 2),
            "EPUB remote URLSession byte-limit error mismatch"
        )
    }

    do {
        _ = try SmokeURLProtocol.withHandler({ request in
            let response = HTTPURLResponse(
                url: request.url ?? URL(string: resource.url)!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/html"]
            )!
            return (response, Data("html".utf8))
        }) {
            try fetcher.fetch(resource)
        }
        throw SmokeTestError.failed("EPUB remote URLSession fetch should validate Content-Type")
    } catch let error as LocalBookRemoteResourceURLSessionFetchError {
        try expect(
            error == .unsupportedContentType("text/html", role: .image),
            "EPUB remote URLSession content-type error mismatch"
        )
    }

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let plan = LocalBookRemoteResourceCachePlanner().plan(resources: [resource])
    let execution = try SmokeURLProtocol.withHandler({ request in
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: resource.url)!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "image/jpeg"]
        )!
        return (response, Data([5, 6, 7]))
    }) {
        try LocalBookRemoteResourceCacheExecutor().execute(
            plan: plan,
            repository: repository,
            fetcher: fetcher,
            sourceID: "epub:urlsession",
            cachedAt: "2026-07-04T00:00:00Z"
        )
    }
    let cachedImage = try repository.cachedImage(url: resource.url)

    try expect(execution.entries.map(\.status) == [.saved], "EPUB remote URLSession execution status mismatch")
    try expect(execution.savedURLs == [resource.url], "EPUB remote URLSession execution saved URL mismatch")
    try expect(cachedImage?.data == Data([5, 6, 7]), "EPUB remote URLSession cached data mismatch")
    try expect(cachedImage?.contentType == "image/jpeg", "EPUB remote URLSession cached content type mismatch")
    try expect(cachedImage?.sourceID == "epub:urlsession", "EPUB remote URLSession cached source id mismatch")
}

func testEPUBRemoteResourceRetryingFetcher() throws {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [SmokeURLProtocol.self]
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }

    let resource = LocalBookRemoteResource(
        url: "https://epub.example.invalid/retry-image.jpg",
        contentType: "image/jpeg",
        role: .image,
        referencedBy: "OPS/chapter2.xhtml",
        order: 0
    )
    let baseFetcher = LocalBookRemoteResourceURLSessionFetcher(
        session: session,
        options: LocalBookRemoteResourceURLSessionFetchOptions(timeout: 5, maximumByteCount: 8)
    )
    let retryingFetcher = LocalBookRemoteResourceRetryingFetcher(
        base: baseFetcher,
        policy: LocalBookRemoteResourceRetryPolicy(maxAttempts: 2, retryDelay: 0),
        sleeper: { _ in }
    )

    let statusAttempts = SmokeCounter()
    let statusResult = try SmokeURLProtocol.withHandler({ request in
        let attempt = statusAttempts.increment()
        let statusCode = attempt == 1 ? 503 : 200
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: resource.url)!,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "image/jpeg"]
        )!
        return (response, attempt == 1 ? Data() : Data([4, 5, 6]))
    }) {
        try retryingFetcher.fetch(resource)
    }
    try expect(statusAttempts.value == 2, "EPUB remote retryable HTTP status attempt count mismatch")
    try expect(statusResult.data == Data([4, 5, 6]), "EPUB remote retryable HTTP status result mismatch")

    let transportAttempts = SmokeCounter()
    let transportResult = try SmokeURLProtocol.withHandler({ request in
        let attempt = transportAttempts.increment()
        if attempt == 1 {
            throw SmokeTestError.failed("temporary remote resource transport failure")
        }
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: resource.url)!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "image/jpeg"]
        )!
        return (response, Data([7, 8]))
    }) {
        try retryingFetcher.fetch(resource)
    }
    try expect(transportAttempts.value == 2, "EPUB remote retryable transport attempt count mismatch")
    try expect(transportResult.data == Data([7, 8]), "EPUB remote retryable transport result mismatch")

    let disabledAttempts = SmokeCounter()
    let disabledFetcher = LocalBookRemoteResourceRetryingFetcher(
        base: baseFetcher,
        policy: .disabled,
        sleeper: { _ in }
    )
    do {
        _ = try SmokeURLProtocol.withHandler({ request in
            let attempt = disabledAttempts.increment()
            let response = HTTPURLResponse(
                url: request.url ?? URL(string: resource.url)!,
                statusCode: attempt == 1 ? 503 : 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "image/jpeg"]
            )!
            return (response, Data([1]))
        }) {
            try disabledFetcher.fetch(resource)
        }
        throw SmokeTestError.failed("EPUB remote disabled retry policy should not retry")
    } catch let error as LocalBookRemoteResourceURLSessionFetchError {
        try expect(error == .httpStatus(503), "EPUB remote disabled retry error mismatch")
    }
    try expect(disabledAttempts.value == 1, "EPUB remote disabled retry attempt count mismatch")

    let contentTypeAttempts = SmokeCounter()
    do {
        _ = try SmokeURLProtocol.withHandler({ request in
            contentTypeAttempts.increment()
            let response = HTTPURLResponse(
                url: request.url ?? URL(string: resource.url)!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/plain"]
            )!
            return (response, Data("text".utf8))
        }) {
            try retryingFetcher.fetch(resource)
        }
        throw SmokeTestError.failed("EPUB remote content-type validation should not retry")
    } catch let error as LocalBookRemoteResourceURLSessionFetchError {
        try expect(
            error == .unsupportedContentType("text/plain", role: .image),
            "EPUB remote non-retryable content-type error mismatch"
        )
    }
    try expect(contentTypeAttempts.value == 1, "EPUB remote content-type error should not retry")
}

func localBooksAdvancedGoldenSummary(input: JSONValue) throws -> JSONValue {
    let object = try requiredObject(input, "Invalid local books advanced golden fixture input")
    return .object([
        "txt": try localBooksTXTGoldenSummary(input: object["txt"]?.objectValue ?? [:]),
        "textToc": try localBooksTextTocGoldenSummary(input: object["textToc"]?.objectValue ?? [:]),
        "epub": try localBooksEPUBGoldenSummary(),
        "remoteURLSession": try localBooksRemoteURLSessionGoldenSummary(),
        "textTocManagement": try localBooksTextTocManagementGoldenSummary(input: object["textTocManagement"]?.objectValue ?? [:])
    ])
}

func localBooksTXTGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    let text = input["text"]?.stringValue ?? """
    序言内容
    第1章 开始
    第一章正文
    第2章 继续
    第二章正文
    """
    let book = try TXTBookImporter().importBook(
        text: text,
        options: TXTImportOptions(title: "Synthetic TXT", author: "TXT Author")
    )

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let id = try repository.saveLocalBook(book)
    let stored = try repository.localBook(id: id)

    let importer = TXTBookImporter()
    let gb18030Text = input["gb18030Text"]?.stringValue ?? """
    第1章 开始
    简体正文
    第2章 继续
    更多正文
    """
    let gb18030Book = try importer.importBook(
        data: encodedTextData(gb18030Text, encoding: .GB_18030_2000),
        options: TXTImportOptions(title: "Synthetic GB18030 TXT")
    )
    let big5Text = input["big5Text"]?.stringValue ?? """
    第1章 開始
    繁體正文
    第2章 繼續
    更多正文
    """
    let big5Book = try importer.importBook(
        data: encodedTextData(big5Text, encoding: .big5),
        options: TXTImportOptions(title: "Synthetic Big5 TXT")
    )

    let longBodyUnit = input["longBodyUnit"]?.stringValue ?? "甲乙丙丁戊"
    let longBodyRepeat = Int(input["longBodyRepeat"]?.numberValue ?? 3)
    let maxChapterCharacters = Int(input["maxChapterCharacters"]?.numberValue ?? 5)
    let longBody = String(repeating: longBodyUnit, count: longBodyRepeat)
    let longBook = try importer.importBook(
        text: """
        第1章 长正文
        \(longBody)
        第2章 短正文
        短正文
        """,
        options: TXTImportOptions(title: "Synthetic Long TXT", maxChapterCharacters: maxChapterCharacters)
    )

    let folder = LocalFolderBookImporter().importFolder(files: [
        LocalFolderFile(
            path: "/ReadFolder/02-GB18030.txt",
            data: try encodedTextData(
                """
                第1章 开始
                文件夹简体正文
                """,
                encoding: .GB_18030_2000
            )
        ),
        LocalFolderFile(path: "ReadFolder/01-UTF8.txt", data: Data("""
        第1章 开始
        文件夹 UTF-8 正文
        """.utf8)),
        LocalFolderFile(path: "ReadFolder/Synthetic.epub", data: try syntheticEpubData()),
        LocalFolderFile(path: "ReadFolder/cover.PNG", data: Data([0x89, 0x50, 0x4E, 0x47])),
        LocalFolderFile(path: "ReadFolder/notes.md", data: Data("skip me".utf8)),
        LocalFolderFile(path: "ReadFolder/broken.epub", data: Data("not an epub".utf8)),
        LocalFolderFile(path: "ReadFolder/.DS_Store", data: Data())
    ])
    for book in folder.books {
        _ = try repository.saveLocalBook(book)
    }

    return .object([
        "txtTitles": .array(book.chapters.map(\.title).map(JSONValue.string)),
        "txtPersisted": .bool(stored == book),
        "gb18030Titles": .array(gb18030Book.chapters.map(\.title).map(JSONValue.string)),
        "big5Titles": .array(big5Book.chapters.map(\.title).map(JSONValue.string)),
        "longTitles": .array(longBook.chapters.map(\.title).map(JSONValue.string)),
        "longPartLengths": .array(longBook.chapters.map { .number(Double($0.content.text.count)) }),
        "folderBookTitles": .array(folder.books.map(\.title).map(JSONValue.string)),
        "folderResourcePaths": .array(folder.resources.map(\.path).map(JSONValue.string)),
        "folderSkippedPaths": .array(folder.skippedPaths.map(JSONValue.string)),
        "folderFailurePaths": .array(folder.failures.map(\.path).map(JSONValue.string)),
        "storedBookCount": .number(Double(try repository.localBooks().count))
    ])
}

func localBooksTextTocGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    let text = input["text"]?.stringValue ?? """
    Synthetic preface
    Part 1: Start
    First custom chapter body
    Part 2: Continue
    Second custom chapter body
    """
    let rules = localBooksTextTocRules()
    let result = try TextTocRuleTXTImporter().importBook(
        text: text,
        title: "Synthetic TXT TOC",
        author: "TXT Author",
        rules: rules
    )

    let fileSet = AndroidBackupFileSet(files: [
        AndroidBackupFileName.txtTocRule: try RoundTrip.encodeArray(rules.map { .object($0.raw) })
    ])
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let report = try repository.importBackupFileSet(fileSet, id: "local-txt-toc")
    let importedRule = try repository.textTocRule(id: "part-rule")

    return .object([
        "selectedRuleID": result.selectedRuleID.map(JSONValue.string) ?? .null,
        "attemptedRuleIDs": .array(result.attemptedRuleIDs.map(JSONValue.string)),
        "attemptStatuses": .array(result.attempts.map { .string($0.status.rawValue) }),
        "attemptChapterCounts": .array(result.attempts.map { .number(Double($0.chapterCount)) }),
        "chapterTitles": .array(result.document.chapters.map(\.title).map(JSONValue.string)),
        "backupImportedCount": .number(Double(report.importedTextTocRuleCount)),
        "importedRuleRawPreserved": .bool(importedRule?.raw["unknownCompatibilityField"] == .string("preserve-txt-toc-exec"))
    ])
}

func localBooksEPUBGoldenSummary() throws -> JSONValue {
    let book = try EPUBBookImporter().importBook(data: syntheticEpubData())
    let destinations = LocalBookReaderDestinationResolver()
        .destinations(
            for: book,
            options: ReaderRenderOptions(charactersPerLine: 100, linesPerPage: 1)
        )
        .filter { $0.navigationType == "toc" }

    let remoteCachePlan = LocalBookRemoteResourceCachePlanner().plan(
        for: book,
        cachedURLs: ["https://epub.example.invalid/remote.css"],
        options: LocalBookRemoteResourceCacheOptions(maxPendingCount: 1)
    )
    let blockedRemotePlan = LocalBookRemoteResourceCachePlanner().plan(
        resources: [
            LocalBookRemoteResource(
                url: "https://epub.example.invalid/allowed-image.jpg",
                contentType: "image/jpeg",
                role: .image,
                order: 0
            ),
            LocalBookRemoteResource(
                url: "https://epub.example.invalid/limit-font.woff2",
                contentType: "font/woff2",
                role: .font,
                order: 1
            ),
            LocalBookRemoteResource(
                url: "http://epub.example.invalid/insecure.jpg",
                contentType: "image/jpeg",
                role: .image,
                order: 2
            ),
            LocalBookRemoteResource(
                url: "ftp://epub.example.invalid/unsupported.jpg",
                contentType: "image/jpeg",
                role: .image,
                order: 3
            ),
            LocalBookRemoteResource(
                url: "https://epub.example.invalid/other.bin",
                contentType: "application/octet-stream",
                role: .other,
                order: 4
            )
        ],
        options: LocalBookRemoteResourceCacheOptions(maxPendingCount: 1)
    )

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let id = try repository.saveLocalBook(book)
    let stored = try repository.localBook(id: id)
    let execution = try LocalBookRemoteResourceCacheExecutor().execute(
        plan: remoteCachePlan,
        repository: repository,
        fetcher: SmokeRemoteResourceFetcher(responses: [
            "https://epub.example.invalid/remote-image.jpg": LocalBookRemoteResourceFetchResult(
                contentType: "image/jpeg",
                data: Data([9, 8, 7])
            )
        ]),
        sourceID: "epub:Synthetic EPUB",
        cachedAt: "2026-07-04T00:00:00Z"
    )
    let cachedRemoteImage = try repository.cachedImage(url: "https://epub.example.invalid/remote-image.jpg")

    let coverPathValue: JSONValue = {
        guard let path = book.cover?.path else {
            return .null
        }
        return .string(path)
    }()
    let coverSummary: JSONValue = .object([
        "path": coverPathValue,
        "byteCount": .number(Double(book.cover?.byteCount ?? 0))
    ])
    let protectionSummary: JSONValue = .object([
        "hasEncryptionXML": .bool(book.protectionInfo?.hasEncryptionXML == true),
        "status": book.protectionInfo.map { .string($0.status.rawValue) } ?? .null,
        "encryptedPaths": .array((book.protectionInfo?.encryptedResources ?? []).map(\.path).map(JSONValue.string))
    ])
    var summary = [String: JSONValue]()
    summary["title"] = .string(book.title)
    summary["author"] = book.author.map(JSONValue.string) ?? .null
    summary["chapterTitles"] = .array(book.chapters.map(\.title).map(JSONValue.string))
    summary["firstChapterTextLength"] = .number(Double(book.chapters.first?.content.text.count ?? 0))
    summary["cover"] = coverSummary
    summary["resourceRoles"] = .array((book.resources ?? []).map { .string($0.role.rawValue) })
    summary["navigationTypes"] = .array((book.navigationLinks ?? []).map(\.navigationType).map(JSONValue.string))
    summary["navigationLevels"] = .array((book.navigationLinks ?? []).map { .number(Double($0.level ?? 0)) })
    summary["destinationOffsets"] = .array(destinations.map { .number(Double($0.characterOffset)) })
    summary["destinationPageIndexes"] = .array(destinations.map { .number(Double($0.pageIndex)) })
    summary["remoteURLs"] = .array((book.remoteResources ?? []).map(\.url).map(JSONValue.string))
    summary["remoteCacheStatuses"] = .array(remoteCachePlan.entries.map { .string($0.status.rawValue) })
    summary["blockedReasons"] = .array(blockedRemotePlan.entries.map { entry in
        entry.blockReason.map { .string($0.rawValue) } ?? .null
    })
    summary["protection"] = protectionSummary
    summary["storedRoundTrip"] = .bool(stored == book)
    summary["executionStatuses"] = .array(execution.entries.map { .string($0.status.rawValue) })
    summary["executionSavedURLs"] = .array(execution.savedURLs.map(JSONValue.string))
    summary["executionSkippedURLs"] = .array(execution.skippedURLs.map(JSONValue.string))
    summary["cachedRemoteByteCount"] = .number(Double(cachedRemoteImage?.byteCount ?? 0))
    return .object(summary)
}

func localBooksRemoteURLSessionGoldenSummary() throws -> JSONValue {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [SmokeURLProtocol.self]
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }

    let resource = LocalBookRemoteResource(
        url: "https://epub.example.invalid/remote-image.jpg",
        contentType: "image/jpeg",
        role: .image,
        referencedBy: "OPS/chapter2.xhtml",
        order: 0
    )
    let fetcher = LocalBookRemoteResourceURLSessionFetcher(
        session: session,
        options: LocalBookRemoteResourceURLSessionFetchOptions(timeout: 5, maximumByteCount: 8)
    )

    var capturedMethod: String?
    var capturedAccept: String?
    let fetched = try SmokeURLProtocol.withHandler({ request in
        capturedMethod = request.httpMethod
        capturedAccept = request.value(forHTTPHeaderField: "Accept")
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: resource.url)!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "image/jpeg"]
        )!
        return (response, Data([1, 2, 3]))
    }) {
        try fetcher.fetch(resource)
    }

    let httpError = try localBooksRemoteFetchErrorSummary(fetcher: fetcher, resource: resource) { request in
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: resource.url)!,
            statusCode: 503,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "image/jpeg"]
        )!
        return (response, Data())
    }
    let byteLimitError = try localBooksRemoteFetchErrorSummary(
        fetcher: LocalBookRemoteResourceURLSessionFetcher(
            session: session,
            options: LocalBookRemoteResourceURLSessionFetchOptions(timeout: 5, maximumByteCount: 2)
        ),
        resource: resource
    ) { request in
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: resource.url)!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "image/jpeg"]
        )!
        return (response, Data([1, 2, 3]))
    }
    let contentTypeError = try localBooksRemoteFetchErrorSummary(fetcher: fetcher, resource: resource) { request in
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: resource.url)!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "text/plain"]
        )!
        return (response, Data("text".utf8))
    }

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let execution = try SmokeURLProtocol.withHandler({ request in
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: resource.url)!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "image/jpeg"]
        )!
        return (response, Data([5, 6, 7]))
    }) {
        try LocalBookRemoteResourceCacheExecutor().execute(
            plan: LocalBookRemoteResourceCachePlanner().plan(resources: [resource]),
            repository: repository,
            fetcher: fetcher,
            sourceID: "epub:urlsession",
            cachedAt: "2026-07-04T00:00:00Z"
        )
    }
    let cachedImage = try repository.cachedImage(url: resource.url)

    let retryStatusAttempts = SmokeCounter()
    let retryStatusResult = try SmokeURLProtocol.withHandler({ request in
        let attempt = retryStatusAttempts.increment()
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: resource.url)!,
            statusCode: attempt == 1 ? 503 : 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "image/jpeg"]
        )!
        return (response, attempt == 1 ? Data() : Data([4, 5, 6]))
    }) {
        try LocalBookRemoteResourceRetryingFetcher(
            base: fetcher,
            policy: LocalBookRemoteResourceRetryPolicy(maxAttempts: 2, retryDelay: 0),
            sleeper: { _ in }
        ).fetch(resource)
    }

    let disabledAttempts = SmokeCounter()
    let disabledError = try localBooksRemoteRetryErrorSummary(
        fetcher: LocalBookRemoteResourceRetryingFetcher(
            base: fetcher,
            policy: .disabled,
            sleeper: { _ in }
        ),
        resource: resource
    ) { request in
        disabledAttempts.increment()
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: resource.url)!,
            statusCode: 503,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "image/jpeg"]
        )!
        return (response, Data([1]))
    }

    return .object([
        "success": .object([
            "method": capturedMethod.map(JSONValue.string) ?? .null,
            "acceptPrefix": .bool(capturedAccept?.hasPrefix("image/") == true),
            "contentType": fetched.contentType.map(JSONValue.string) ?? .null,
            "byteCount": .number(Double(fetched.data.count))
        ]),
        "errors": .object([
            "http": .string(httpError),
            "byteLimit": .string(byteLimitError),
            "contentType": .string(contentTypeError)
        ]),
        "execution": .object([
            "statuses": .array(execution.entries.map { .string($0.status.rawValue) }),
            "savedURLs": .array(execution.savedURLs.map(JSONValue.string)),
            "cachedByteCount": .number(Double(cachedImage?.byteCount ?? 0))
        ]),
        "retry": .object([
            "statusAttempts": .number(Double(retryStatusAttempts.value)),
            "statusByteCount": .number(Double(retryStatusResult.data.count)),
            "disabledAttempts": .number(Double(disabledAttempts.value)),
            "disabledError": .string(disabledError)
        ])
    ])
}

func localBooksTextTocManagementGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    try MainActor.assumeIsolated { () throws -> JSONValue in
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
        viewModel.searchText = input["searchText"]?.stringValue ?? "Part"
        let filteredIDs = viewModel.filteredRules.map(\.id)
        viewModel.searchText = ""

        try viewModel.setEnabled(ruleID: "miss-rule", enabled: true)
        var draft = try viewModel.draft(for: "part-rule")
        draft.name = "Section Rule"
        draft.rule = #"(?m)^(Section\s+\d+:\s+.*)$"#
        draft.example = "Section 1: Start"
        draft.serialNumber = 3
        let editedID = try viewModel.saveDraft(draft)

        let testText = input["testText"]?.stringValue ?? """
        Synthetic preface
        Section 1: Start
        First body
        Section 2: Continue
        Second body
        """
        let testResult = try viewModel.testRules(text: testText)
        let exported = try viewModel.exportRules()
        let exportedRules = try RoundTrip.decodeArray(exported)
        let documentRules = try RoundTrip.decodeArray(viewModel.exportRulesDocument().data)
        let singleRuleData = try RoundTrip.encodeObject([
            "id": .string("single-rule"),
            "name": .string("Single TXT TOC"),
            "rule": .string(#"(?m)^(Single\s+\d+)$"#),
            "serialNumber": .number(4),
            "enable": .bool(true)
        ])
        viewModel.importRules(document: TextTocRuleJSONDocument(data: singleRuleData))
        let countAfterSingleImport = viewModel.rules.count
        try viewModel.deleteRules(ids: ["miss-rule"])
        let countAfterDelete = viewModel.rules.count
        let editedRule = try repository.textTocRule(id: editedID)

        return .object([
            "importedCount": .number(Double(summary.importedCount)),
            "filteredIDs": .array(filteredIDs.map(JSONValue.string)),
            "editedID": .string(editedID),
            "rawPreserved": .bool(editedRule?.raw["unknownCompatibilityField"] == .string("preserve-text-toc-ui")),
            "testSelectedRuleID": testResult.selectedRuleID.map(JSONValue.string) ?? .null,
            "testAttemptStatuses": .array(testResult.attempts.map { .string($0.status.rawValue) }),
            "testChapterTitles": .array(testResult.chapterTitles.map(JSONValue.string)),
            "exportedCount": .number(Double(exportedRules.count)),
            "documentCount": .number(Double(documentRules.count)),
            "countAfterSingleImport": .number(Double(countAfterSingleImport)),
            "countAfterDelete": .number(Double(countAfterDelete))
        ])
    }
}

func localBooksRemoteFetchErrorSummary(
    fetcher: LocalBookRemoteResourceURLSessionFetcher,
    resource: LocalBookRemoteResource,
    handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)
) throws -> String {
    do {
        _ = try SmokeURLProtocol.withHandler(handler) {
            try fetcher.fetch(resource)
        }
        return "unexpected-success"
    } catch let error as LocalBookRemoteResourceURLSessionFetchError {
        return localBooksRemoteErrorName(error)
    }
}

func localBooksRemoteRetryErrorSummary<Fetcher: LocalBookRemoteResourceFetching>(
    fetcher: Fetcher,
    resource: LocalBookRemoteResource,
    handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)
) throws -> String {
    do {
        _ = try SmokeURLProtocol.withHandler(handler) {
            try fetcher.fetch(resource)
        }
        return "unexpected-success"
    } catch let error as LocalBookRemoteResourceURLSessionFetchError {
        return localBooksRemoteErrorName(error)
    }
}

func localBooksRemoteErrorName(_ error: LocalBookRemoteResourceURLSessionFetchError) -> String {
    switch error {
    case .invalidURL:
        return "invalidURL"
    case .nonHTTPResponse:
        return "nonHTTPResponse"
    case .httpStatus(let status):
        return "httpStatus:\(status)"
    case .responseTooLarge(let byteCount, let limit):
        return "responseTooLarge:\(byteCount)/\(limit)"
    case .unsupportedContentType(let contentType, let role):
        return "unsupportedContentType:\(contentType):\(role.rawValue)"
    case .transport:
        return "transport"
    case .timeout:
        return "timeout"
    case .missingCompletion:
        return "missingCompletion"
    }
}

func localBooksTextTocRules() -> [TextTocRuleEnvelope] {
    [
        TextTocRuleEnvelope(raw: [
            "id": .string("disabled-rule"),
            "name": .string("Disabled Rule"),
            "rule": .string(#"^(Never Match)$"#),
            "serialNumber": .number(0),
            "enable": .bool(false)
        ]),
        TextTocRuleEnvelope(raw: [
            "id": .string("miss-rule"),
            "name": .string("Miss Rule"),
            "rule": .string(#"^(Volume\s+\d+)$"#),
            "serialNumber": .number(3),
            "enable": .bool(true)
        ]),
        TextTocRuleEnvelope(raw: [
            "id": .string("empty-rule"),
            "name": .string("Empty Rule"),
            "rule": .string("  "),
            "serialNumber": .number(1),
            "enable": .bool(true)
        ]),
        TextTocRuleEnvelope(raw: [
            "id": .string("invalid-rule"),
            "name": .string("Invalid Rule"),
            "rule": .string("("),
            "serialNumber": .number(2),
            "enable": .bool(true)
        ]),
        TextTocRuleEnvelope(raw: [
            "id": .string("part-rule"),
            "name": .string("Part Rule"),
            "rule": .string(#"(?m)^(Part\s+\d+:\s+.*)$"#),
            "example": .string("Part 1: Start"),
            "serialNumber": .number(4),
            "enable": .bool(true),
            "unknownCompatibilityField": .string("preserve-txt-toc-exec")
        ])
    ]
}

func testLocalBooksAdvancedGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("local-books-advanced.seed", subdirectory: "Fixtures/golden"))
    guard let input = fixture["input"], let expected = fixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid local books advanced golden fixture")
    }

    let actual = try localBooksAdvancedGoldenSummary(input: input)
    let report = CompatibilityGoldenSuite().diff(expected: expected, actual: actual, kind: .field)
    try expect(
        report.isEmpty,
        "Local books advanced golden fixture should not report diff: \(report.entries)"
    )
}

func testComicReaderAndImageCache() throws {
    let imageChapter = SourceImageChapter(
        pages: [
            SourceImagePage(index: 0, url: "https://comic.example.invalid/1.jpg"),
            SourceImagePage(index: 1, url: "https://comic.example.invalid/2.jpg"),
            SourceImagePage(index: 2, url: "https://comic.example.invalid/3.jpg")
        ],
        contentKind: .image
    )
    let document = ComicReaderDocument(imageChapter: imageChapter, chapterTitle: "Comic Chapter")
    let reader = ComicReader(preloadRadius: 1)
    var state = reader.state(for: document, startIndex: 1)
    let window = reader.preloadWindow(for: document, currentIndex: state.currentIndex)
    let prefetchPlan = reader.prefetchPlan(
        for: document,
        currentIndex: state.currentIndex,
        cachedURLs: ["https://comic.example.invalid/2.jpg"]
    )

    try expect(state.currentIndex == 1, "Comic reader start index mismatch")
    try expect(window.pageURLs == [
        "https://comic.example.invalid/1.jpg",
        "https://comic.example.invalid/2.jpg",
        "https://comic.example.invalid/3.jpg"
    ], "Comic preload window mismatch")
    try expect(
        prefetchPlan.cacheStates.map(\.status) == [.pending, .cached, .pending],
        "Comic image cache state mismatch"
    )
    try expect(
        prefetchPlan.URLsToFetch == [
            "https://comic.example.invalid/1.jpg",
            "https://comic.example.invalid/3.jpg"
        ],
        "Comic image prefetch URL mismatch"
    )
    let slicePlans = ComicLongImageSlicer(maxSliceHeight: 1_000).plans(
        for: document,
        imageSizesByURL: [
            "https://comic.example.invalid/1.jpg": ComicImageSize(width: 800, height: 2_500),
            "https://comic.example.invalid/2.jpg": ComicImageSize(width: 800, height: 900)
        ]
    )
    try expect(slicePlans.count == 2, "Comic long image plans should only include known image sizes")
    try expect(slicePlans[0].isSliced, "Comic long image should be sliced")
    try expect(slicePlans[0].slices.map(\.sliceIndex) == [0, 1, 2], "Comic long image slice index mismatch")
    try expect(slicePlans[0].slices.map(\.y) == [0, 1_000, 2_000], "Comic long image slice offset mismatch")
    try expect(slicePlans[0].slices.map(\.height) == [1_000, 1_000, 500], "Comic long image slice height mismatch")
    try expect(slicePlans[0].slices.map(\.totalSlices) == [3, 3, 3], "Comic long image total slice mismatch")
    try expect(!slicePlans[1].isSliced, "Comic short image should remain a single slice")
    try expect(slicePlans[1].slices.first?.height == 900, "Comic short image slice height mismatch")
    state.moveNext()
    state.setZoomScale(9)
    try expect(state.currentIndex == 2, "Comic reader next mismatch")
    try expect(state.zoomScale == 5, "Comic reader zoom clamp mismatch")

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    try repository.saveCachedImage(CachedImageAsset(
        id: "image-1",
        sourceID: "comic-source",
        url: "https://comic.example.invalid/1.jpg",
        contentType: "image/jpeg",
        data: Data([1, 2, 3]),
        cachedAt: "2026-07-03T10:00:00Z"
    ))
    try repository.saveCachedImage(CachedImageAsset(
        id: "image-2",
        sourceID: "comic-source",
        url: "https://comic.example.invalid/2.jpg",
        contentType: "image/jpeg",
        data: Data([4, 5]),
        cachedAt: "2026-07-03T11:00:00Z"
    ))

    let cached = try repository.cachedImage(url: "https://comic.example.invalid/1.jpg")
    try expect(cached?.data == Data([1, 2, 3]), "Cached image data mismatch")
    let imageCacheBytes = try repository.imageCacheByteCount()
    try expect(imageCacheBytes == 5, "Image cache byte count mismatch")
    let pruned = try repository.pruneCachedImages(maxTotalBytes: 2)
    try expect(pruned == 1, "Image cache prune mismatch")
    let remainingImages = try repository.cachedImages()
    try expect(remainingImages.map(\.id) == ["image-2"], "Image cache should keep newest image")
}

func testImageCacheDiskPressurePruner() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    try repository.saveCachedImage(CachedImageAsset(
        id: "pressure-old",
        sourceID: "pressure-source",
        url: "https://comic.example.invalid/old.jpg",
        contentType: "image/jpeg",
        data: Data(repeating: 1, count: 6),
        cachedAt: "2026-07-03T09:00:00Z"
    ))
    try repository.saveCachedImage(CachedImageAsset(
        id: "pressure-mid",
        sourceID: "pressure-source",
        url: "https://comic.example.invalid/mid.jpg",
        contentType: "image/jpeg",
        data: Data(repeating: 2, count: 4),
        cachedAt: "2026-07-03T10:00:00Z"
    ))
    try repository.saveCachedImage(CachedImageAsset(
        id: "pressure-new",
        sourceID: "pressure-source",
        url: "https://comic.example.invalid/new.jpg",
        contentType: "image/jpeg",
        data: Data(repeating: 3, count: 3),
        cachedAt: "2026-07-03T11:00:00Z"
    ))

    let policy = ImageCacheDiskPressurePolicy(normalMaxBytes: 12, warningMaxBytes: 7, criticalMaxBytes: 3)
    let pruner = ImageCacheDiskPressurePruner()
    let warningPlan = try pruner.plan(
        currentByteCount: repository.imageCacheByteCount(),
        level: .warning,
        policy: policy
    )
    let warningReport = try pruner.prune(
        repository: repository,
        level: .warning,
        policy: policy
    )
    var remainingImages = try repository.cachedImages()

    try expect(warningPlan.currentByteCount == 13, "Image cache pressure current byte count mismatch")
    try expect(warningPlan.targetByteCount == 7, "Image cache pressure warning target mismatch")
    try expect(warningPlan.bytesToFree == 6, "Image cache pressure bytes-to-free mismatch")
    try expect(warningReport.prunedCount == 1, "Image cache pressure warning prune count mismatch")
    try expect(warningReport.remainingByteCount == 7, "Image cache pressure warning remaining bytes mismatch")
    try expect(
        remainingImages.map(\.id) == ["pressure-new", "pressure-mid"],
        "Image cache pressure should keep newest images first"
    )

    let normalReport = try pruner.prune(
        repository: repository,
        level: .normal,
        policy: policy
    )
    try expect(normalReport.prunedCount == 0, "Image cache normal pressure should not prune")
    try expect(normalReport.remainingByteCount == 7, "Image cache normal pressure byte count mismatch")

    let criticalReport = try pruner.prune(
        repository: repository,
        level: .critical,
        policy: policy
    )
    remainingImages = try repository.cachedImages()
    try expect(criticalReport.prunedCount == 1, "Image cache critical pressure prune count mismatch")
    try expect(criticalReport.remainingByteCount == 3, "Image cache critical pressure byte count mismatch")
    try expect(
        remainingImages.map(\.id) == ["pressure-new"],
        "Image cache critical pressure should keep newest image"
    )
}

func testImageProgressiveLoaderAndMemoryCache() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    try repository.saveCachedImage(CachedImageAsset(
        id: "disk-image",
        sourceID: "progressive-source",
        url: "https://comic.example.invalid/disk.jpg",
        contentType: "image/jpeg",
        data: Data([3, 3, 3]),
        cachedAt: "2026-07-04T08:00:00Z"
    ))

    let memoryCache = ImageMemoryCache(maxTotalBytes: 5)
    let loader = ImageProgressiveLoader(memoryCache: memoryCache)
    let memoryImage = CachedImageAsset(
        id: "memory-image",
        sourceID: "progressive-source",
        url: "https://comic.example.invalid/memory.jpg",
        contentType: "image/jpeg",
        data: Data([1, 1]),
        cachedAt: "2026-07-04T09:00:00Z"
    )
    memoryCache.store(memoryImage)

    let memoryResult = try loader.load(
        url: "https://comic.example.invalid/memory.jpg",
        repository: repository
    )
    try expect(memoryResult.source == .memory, "Image progressive loader memory source mismatch")
    try expect(memoryResult.image?.data == Data([1, 1]), "Image progressive loader memory data mismatch")
    try expect(memoryResult.memoryByteCount == 2, "Image progressive loader memory byte count mismatch")

    let diskResult = try loader.load(
        url: "https://comic.example.invalid/disk.jpg",
        repository: repository
    )
    try expect(diskResult.source == .disk, "Image progressive loader disk source mismatch")
    try expect(diskResult.image?.data == Data([3, 3, 3]), "Image progressive loader disk data mismatch")
    try expect(memoryCache.byteCount == 5, "Image progressive loader disk fill byte count mismatch")
    try expect(
        memoryCache.URLsByMostRecentAccess() == [
            "https://comic.example.invalid/disk.jpg",
            "https://comic.example.invalid/memory.jpg"
        ],
        "Image memory cache recency mismatch"
    )

    _ = memoryCache.image(url: "https://comic.example.invalid/memory.jpg")
    let fetchedResult = loader.storeFetchedImage(CachedImageAsset(
        id: "fetched-image",
        sourceID: "progressive-source",
        url: "https://comic.example.invalid/fetched.jpg",
        contentType: "image/jpeg",
        data: Data([4, 4]),
        cachedAt: "2026-07-04T10:00:00Z"
    ))
    try expect(fetchedResult.source == .memory, "Image progressive loader fetched source mismatch")
    try expect(memoryCache.byteCount == 4, "Image memory cache LRU byte count mismatch")
    try expect(
        memoryCache.URLsByMostRecentAccess() == [
            "https://comic.example.invalid/fetched.jpg",
            "https://comic.example.invalid/memory.jpg"
        ],
        "Image memory cache should evict least recently used disk image"
    )

    let missingResult = try loader.load(
        url: "https://comic.example.invalid/missing.jpg",
        repository: repository
    )
    try expect(missingResult.source == .networkRequired, "Image progressive loader missing source mismatch")
    try expect(missingResult.image == nil, "Image progressive loader missing image mismatch")
    try expect(memoryCache.image(url: "https://comic.example.invalid/oversized.jpg") == nil, "Image memory cache unexpected oversized image")
    memoryCache.store(CachedImageAsset(
        id: "oversized-image",
        sourceID: "progressive-source",
        url: "https://comic.example.invalid/oversized.jpg",
        contentType: "image/jpeg",
        data: Data(repeating: 9, count: 6),
        cachedAt: "2026-07-04T11:00:00Z"
    ))
    try expect(memoryCache.image(url: "https://comic.example.invalid/oversized.jpg") == nil, "Image memory cache should reject oversized image")
}

func testCachedImageSizeDecoderAndSlicePlanner() throws {
    let pngData = try expectValue(
        Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAIAAAAFCAYAAABvsz2cAAAADklEQVR4nGP4DwUMRDAAgNYn2a2f1rMAAAAASUVORK5CYII="),
        "Synthetic PNG data should decode from base64"
    )
    let decoder = CachedImageSizeDecoder()
    let decodedSize = try decoder.decode(data: pngData, contentType: "image/png")
    try expect(decodedSize == ComicImageSize(width: 2, height: 5), "Cached PNG size decode mismatch")

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    try repository.saveCachedImage(CachedImageAsset(
        id: "long-png",
        sourceID: "slice-source",
        url: "https://comic.example.invalid/long.png",
        contentType: "image/png",
        data: pngData,
        cachedAt: "2026-07-04T12:00:00Z"
    ))
    try repository.saveCachedImage(CachedImageAsset(
        id: "invalid-png",
        sourceID: "slice-source",
        url: "https://comic.example.invalid/invalid.png",
        contentType: "image/png",
        data: Data([0, 1, 2]),
        cachedAt: "2026-07-04T12:01:00Z"
    ))

    let document = ComicReaderDocument(
        chapterTitle: "Cached Slice Chapter",
        pages: [
            ComicReaderPage(index: 0, url: "https://comic.example.invalid/long.png"),
            ComicReaderPage(index: 1, url: "https://comic.example.invalid/invalid.png"),
            ComicReaderPage(index: 2, url: "https://comic.example.invalid/missing.png")
        ]
    )
    let report = try ComicCachedImageSlicePlanner(
        slicer: ComicLongImageSlicer(maxSliceHeight: 2)
    ).plan(for: document, repository: repository)

    try expect(
        report.decodedSizesByURL["https://comic.example.invalid/long.png"] == ComicImageSize(width: 2, height: 5),
        "Cached image slice planner decoded size mismatch"
    )
    try expect(report.slicePlans.count == 1, "Cached image slice planner should include decodable cached image only")
    try expect(report.slicePlans[0].isSliced, "Cached long image should be sliced")
    try expect(report.slicePlans[0].slices.map(\.y) == [0, 2, 4], "Cached image slice y offsets mismatch")
    try expect(report.slicePlans[0].slices.map(\.height) == [2, 2, 1], "Cached image slice heights mismatch")
    try expect(
        report.issues.map(\.reason) == [.undecodableImage, .missingCache],
        "Cached image slice planner issue reasons mismatch"
    )
    try expect(
        report.issues.map(\.url) == [
            "https://comic.example.invalid/invalid.png",
            "https://comic.example.invalid/missing.png"
        ],
        "Cached image slice planner issue URLs mismatch"
    )
    try expect(
        report.issues.first?.detail?.contains("not decodable") == true,
        "Cached image slice planner should report invalid data without including image bytes"
    )
}

func testImageCacheBackupOptIn() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let cachedImage = CachedImageAsset(
        id: "backup-image-1",
        sourceID: "backup-comic-source",
        url: "https://comic.example.invalid/backup-image.png",
        contentType: "image/png",
        data: Data([9, 8, 7, 6]),
        cachedAt: "2026-07-04T14:00:00Z"
    )
    try repository.saveCachedImage(cachedImage)

    let defaultFileSet = try repository.exportBackupFileSet(id: "image-cache-default")
    let defaultEnvelope = try repository.exportBackup(createdAt: "2026-07-04T14:01:00Z")
    try expect(!defaultFileSet.fileNames.contains(AndroidBackupFileName.imageCache), "Image cache backup should be opt-in for file sets")
    try expect(defaultEnvelope.cachedImages.isEmpty, "Image cache backup should be opt-in for envelopes")

    let fileSet = try repository.exportBackupFileSet(id: "image-cache-opt-in", includeImageCache: true)
    let envelope = try repository.exportBackup(
        createdAt: "2026-07-04T14:02:00Z",
        includeImageCache: true
    )
    let fileSetImages = try fileSet.cachedImages()
    let report = fileSet.migrationReport()
    let classifications = Dictionary(uniqueKeysWithValues: fileSet.fileClassifications.map { ($0.fileName, $0) })

    try expect(fileSet.fileNames.contains(AndroidBackupFileName.imageCache), "Image cache opt-in file missing")
    try expect(classifications[AndroidBackupFileName.imageCache]?.kind == .syntheticCompatibility, "Image cache backup should be synthetic compatibility")
    try expect(classifications[AndroidBackupFileName.imageCache]?.isParsedByCompatibilityCore == true, "Image cache backup should be parsed by compatibility core")
    try expect(fileSetImages == [cachedImage], "Image cache file-set payload mismatch")
    try expect(envelope.cachedImages == [cachedImage], "Image cache envelope payload mismatch")
    try expect(report.importedCachedImageCount == 1, "Image cache file-set migration report mismatch")
    try expect(envelope.migrationReport().importedCachedImageCount == 1, "Image cache envelope migration report mismatch")

    let zipData = try fileSet.zipData()
    let unzipped = try AndroidBackupFileSet(zipData: zipData)
    let secondPath = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: secondPath) }
    let secondRepository = try CompatibilityRepository(queue: CompatibilityDatabase(path: secondPath).openQueue())
    _ = try secondRepository.importBackupFileSet(unzipped, id: "image-cache-opt-in")
    let restoredFileSetImage = try secondRepository.cachedImage(url: cachedImage.url)
    try expect(restoredFileSetImage == cachedImage, "Image cache file-set restore mismatch")

    let thirdPath = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: thirdPath) }
    let thirdRepository = try CompatibilityRepository(queue: CompatibilityDatabase(path: thirdPath).openQueue())
    _ = try thirdRepository.importBackup(envelope, id: "image-cache-envelope")
    let restoredEnvelopeImage = try thirdRepository.cachedImage(url: cachedImage.url)
    try expect(restoredEnvelopeImage == cachedImage, "Image cache envelope restore mismatch")
}

func testComicImageCacheExecutor() throws {
    let imageChapter = SourceImageChapter(
        pages: [
            SourceImagePage(index: 0, url: "https://comic.example.invalid/page-1.jpg"),
            SourceImagePage(index: 1, url: "https://comic.example.invalid/page-2.jpg"),
            SourceImagePage(index: 2, url: "https://comic.example.invalid/page-3.jpg")
        ],
        contentKind: .image
    )
    let document = ComicReaderDocument(imageChapter: imageChapter, chapterTitle: "Downloadable Comic")
    let prefetchPlan = ComicReader(preloadRadius: 1).prefetchPlan(
        for: document,
        currentIndex: 1,
        cachedURLs: ["https://comic.example.invalid/page-2.jpg"]
    )

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    try repository.saveCachedImage(CachedImageAsset(
        id: "cached-page-2",
        sourceID: "comic-download",
        url: "https://comic.example.invalid/page-2.jpg",
        contentType: "image/jpeg",
        data: Data([2]),
        cachedAt: "2026-07-04T09:00:00Z"
    ))

    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [SmokeURLProtocol.self]
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }

    let baseFetcher = LocalBookRemoteResourceURLSessionFetcher(
        session: session,
        options: LocalBookRemoteResourceURLSessionFetchOptions(timeout: 5, maximumByteCount: 8)
    )
    let retryingFetcher = LocalBookRemoteResourceRetryingFetcher(
        base: baseFetcher,
        policy: LocalBookRemoteResourceRetryPolicy(maxAttempts: 2, retryDelay: 0),
        sleeper: { _ in }
    )
    var requestCounts = [String: Int]()
    let report = try SmokeURLProtocol.withHandler({ request in
        let url = request.url?.absoluteString ?? ""
        requestCounts[url, default: 0] += 1
        if url.hasSuffix("page-1.jpg"), requestCounts[url] == 1 {
            let response = HTTPURLResponse(
                url: request.url ?? URL(string: url)!,
                statusCode: 503,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "image/jpeg"]
            )!
            return (response, Data())
        }
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: url)!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "image/jpeg"]
        )!
        if url.hasSuffix("page-1.jpg") {
            return (response, Data([1, 1]))
        }
        if url.hasSuffix("page-3.jpg") {
            return (response, Data([3, 3, 3]))
        }
        throw SmokeTestError.failed("Comic image executor should not fetch cached URL")
    }) {
        try ComicImageCacheExecutor().execute(
            plan: prefetchPlan,
            repository: repository,
            fetcher: retryingFetcher,
            sourceID: "comic-download",
            cachedAt: "2026-07-04T10:00:00Z"
        )
    }

    let cachedPageOne = try repository.cachedImage(url: "https://comic.example.invalid/page-1.jpg")
    let cachedPageTwo = try repository.cachedImage(url: "https://comic.example.invalid/page-2.jpg")
    let cachedPageThree = try repository.cachedImage(url: "https://comic.example.invalid/page-3.jpg")

    try expect(
        report.entries.map(\.status) == [.saved, .skippedCached, .saved],
        "Comic image cache execution status mismatch"
    )
    try expect(
        report.savedURLs == [
            "https://comic.example.invalid/page-1.jpg",
            "https://comic.example.invalid/page-3.jpg"
        ],
        "Comic image cache execution saved URL mismatch"
    )
    try expect(
        report.skippedURLs == ["https://comic.example.invalid/page-2.jpg"],
        "Comic image cache execution skipped URL mismatch"
    )
    try expect(
        requestCounts == [
            "https://comic.example.invalid/page-1.jpg": 2,
            "https://comic.example.invalid/page-3.jpg": 1
        ],
        "Comic image cache execution request count mismatch"
    )
    try expect(cachedPageOne?.data == Data([1, 1]), "Comic image cache page one data mismatch")
    try expect(cachedPageTwo?.data == Data([2]), "Comic image cache page two should remain cached")
    try expect(cachedPageThree?.data == Data([3, 3, 3]), "Comic image cache page three data mismatch")
    try expect(cachedPageOne?.contentType == "image/jpeg", "Comic image cache page one content type mismatch")
    try expect(cachedPageThree?.sourceID == "comic-download", "Comic image cache source id mismatch")
}

func testComicReaderViewModel() throws {
    let pngData = try expectValue(
        Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAIAAAAFCAYAAABvsz2cAAAADklEQVR4nGP4DwUMRDAAgNYn2a2f1rMAAAAASUVORK5CYII="),
        "Synthetic comic UI PNG data should decode from base64"
    )
    let cachedUIImage = CachedImageAsset(
        id: "ui-image-2",
        sourceID: "comic-ui",
        url: "https://comic.example.invalid/ui-2.jpg",
        contentType: "image/png",
        data: pngData,
        cachedAt: "2026-07-04T13:00:00Z"
    )
    let document = ComicReaderDocument(
        chapterTitle: "Comic UI Chapter",
        pages: [
            ComicReaderPage(index: 0, url: "https://comic.example.invalid/ui-1.jpg"),
            ComicReaderPage(index: 1, url: "https://comic.example.invalid/ui-2.jpg"),
            ComicReaderPage(index: 2, url: "https://comic.example.invalid/ui-3.jpg")
        ],
        direction: .vertical
    )

    try MainActor.assumeIsolated {
        let viewModel = ComicReaderViewModel(
            document: document,
            startIndex: 1,
            cachedImages: [cachedUIImage],
            scrollConfiguration: ComicReaderScrollConfiguration(
                maximumZoomScale: 4,
                doubleTapZoomScale: 2.5
            ),
            reader: ComicReader(preloadRadius: 1)
        )

        try expect(viewModel.currentPage?.url == "https://comic.example.invalid/ui-2.jpg", "ComicReaderViewModel initial page mismatch")
        try expect(viewModel.pageIndicator == "2/3", "ComicReaderViewModel page indicator mismatch")
        try expect(viewModel.currentCacheStatus == .cached, "ComicReaderViewModel cached status mismatch")
        try expect(viewModel.currentImageAsset?.data == pngData, "ComicReaderViewModel current cached image mismatch")
        try expect(
            viewModel.prefetchPlan.URLsToFetch == [
                "https://comic.example.invalid/ui-1.jpg",
                "https://comic.example.invalid/ui-3.jpg"
            ],
            "ComicReaderViewModel prefetch URLs mismatch"
        )

        viewModel.handleTap(x: 50, width: 150)
        try expect(viewModel.areControlsVisible, "ComicReaderViewModel center tap controls mismatch")
        viewModel.handleTap(x: 140, width: 150)
        try expect(viewModel.state.currentIndex == 2, "ComicReaderViewModel right tap next mismatch")
        try expect(viewModel.currentImageAsset == nil, "ComicReaderViewModel should not reuse image on another page")
        viewModel.updateCachedImages([
            CachedImageAsset(
                id: "ui-image-3",
                sourceID: "comic-ui",
                url: "https://comic.example.invalid/ui-3.jpg",
                contentType: "image/png",
                data: pngData,
                cachedAt: "2026-07-04T13:01:00Z"
            )
        ])
        try expect(viewModel.currentImageAsset?.url == "https://comic.example.invalid/ui-3.jpg", "ComicReaderViewModel updated cached image mismatch")
        try expect(viewModel.currentCacheStatus == .cached, "ComicReaderViewModel updated cached image status mismatch")
        viewModel.handleSwipe(deltaX: 0, deltaY: 50)
        try expect(viewModel.state.currentIndex == 1, "ComicReaderViewModel vertical swipe previous mismatch")
        try expect(viewModel.currentImageAsset == nil, "ComicReaderViewModel cached image replacement should be exact by URL")
        viewModel.setZoomScale(9)
        try expect(viewModel.state.zoomScale == 4, "ComicReaderViewModel scroll zoom clamp mismatch")
        viewModel.handleDoubleTapZoom()
        try expect(viewModel.state.zoomScale == 1, "ComicReaderViewModel double tap zoom reset mismatch")
        viewModel.handleDoubleTapZoom()
        try expect(viewModel.state.zoomScale == 2.5, "ComicReaderViewModel double tap zoom in mismatch")
        try expect(
            viewModel.scrollConfiguration.doubleTapTargetZoomScale(currentZoomScale: 2.5) == 1,
            "ComicReaderViewModel double tap target mismatch"
        )
        viewModel.updateCachedURLs([
            "https://comic.example.invalid/ui-1.jpg",
            "https://comic.example.invalid/ui-2.jpg",
            "https://comic.example.invalid/ui-3.jpg"
        ])
        try expect(viewModel.prefetchPlan.URLsToFetch.isEmpty, "ComicReaderViewModel cached URL refresh mismatch")
        _ = ComicReaderView(viewModel: viewModel)
        _ = ComicCachedImageView(
            asset: cachedUIImage,
            isCached: true,
            fallbackText: "https://comic.example.invalid/ui-2.jpg"
        )

        let rtlDocument = ComicReaderDocument(
            chapterTitle: "RTL Comic UI Chapter",
            pages: document.pages,
            direction: .rightToLeft
        )
        let rtlViewModel = ComicReaderViewModel(document: rtlDocument, startIndex: 1)
        rtlViewModel.handleTap(x: 10, width: 150)
        try expect(rtlViewModel.state.currentIndex == 2, "ComicReaderViewModel RTL left tap next mismatch")
        rtlViewModel.handleSwipe(deltaX: -40, deltaY: 0)
        try expect(rtlViewModel.state.currentIndex == 1, "ComicReaderViewModel RTL swipe previous mismatch")
    }
}

struct ComicCachedImageSpec: Decodable {
    var id: String
    var sourceID: String?
    var url: String
    var contentType: String?
    var bytes: [UInt8]
    var cachedAt: String

    var asset: CachedImageAsset {
        CachedImageAsset(
            id: id,
            sourceID: sourceID,
            url: url,
            contentType: contentType,
            data: Data(bytes),
            cachedAt: cachedAt
        )
    }
}

struct ComicReaderGoldenInput: Decodable {
    var title: String
    var pages: [ComicReaderPage]
    var direction: ComicReadingDirection
    var startIndex: Int
    var preloadRadius: Int
    var cachedURLs: [String]
    var imageSizesByURL: [String: ComicImageSize]
    var maxSliceHeight: Int
    var zoomAttempt: Double
}

struct ComicRepositoryGoldenInput: Decodable {
    var images: [ComicCachedImageSpec]
    var cachedLookupURL: String
    var pruneMaxBytes: Int
}

struct ComicDiskPressureGoldenInput: Decodable {
    var images: [ComicCachedImageSpec]
    var policy: ImageCacheDiskPressurePolicy
    var levels: [ImageCacheDiskPressureLevel]
}

struct ComicProgressiveGoldenInput: Decodable {
    var diskImage: ComicCachedImageSpec
    var memoryImage: ComicCachedImageSpec
    var fetchedImage: ComicCachedImageSpec
    var oversizedImage: ComicCachedImageSpec
    var memoryMaxBytes: Int
    var memoryURL: String
    var diskURL: String
    var missingURL: String
}

struct ComicSlicePlannerGoldenInput: Decodable {
    var title: String
    var pages: [ComicReaderPage]
    var validImageBase64: String
    var invalidImageBytes: [UInt8]
    var maxSliceHeight: Int
}

struct ComicBackupGoldenInput: Decodable {
    var image: ComicCachedImageSpec
}

struct ComicExecutorResponseSpec: Decodable {
    var url: String
    var contentType: String
    var bytes: [UInt8]
    var failFirstStatus: Int?
}

struct ComicExecutorGoldenInput: Decodable {
    var title: String
    var pages: [ComicReaderPage]
    var currentIndex: Int
    var preloadRadius: Int
    var cachedURLs: [String]
    var existingImage: ComicCachedImageSpec
    var sourceID: String
    var cachedAt: String
    var responses: [ComicExecutorResponseSpec]
}

struct ComicViewModelGoldenInput: Decodable {
    var title: String
    var pages: [ComicReaderPage]
    var direction: ComicReadingDirection
    var rtlDirection: ComicReadingDirection
    var startIndex: Int
    var preloadRadius: Int
    var cachedImage: ComicCachedImageSpec
    var updatedCachedImage: ComicCachedImageSpec
    var maximumZoomScale: Double
    var doubleTapZoomScale: Double
}

func comicAdvancedGoldenSummary(input: JSONValue) throws -> JSONValue {
    let object = try requiredObject(input, "Invalid comic advanced golden fixture input")
    return .object([
        "reader": try comicReaderGoldenSummary(input: try decodeSmokeValue(
            object["reader"],
            "Comic advanced fixture missing reader"
        )),
        "repository": try comicRepositoryGoldenSummary(input: try decodeSmokeValue(
            object["repository"],
            "Comic advanced fixture missing repository"
        )),
        "diskPressure": try comicDiskPressureGoldenSummary(input: try decodeSmokeValue(
            object["diskPressure"],
            "Comic advanced fixture missing diskPressure"
        )),
        "progressiveLoading": try comicProgressiveGoldenSummary(input: try decodeSmokeValue(
            object["progressiveLoading"],
            "Comic advanced fixture missing progressiveLoading"
        )),
        "slicePlanner": try comicSlicePlannerGoldenSummary(input: try decodeSmokeValue(
            object["slicePlanner"],
            "Comic advanced fixture missing slicePlanner"
        )),
        "backup": try comicBackupGoldenSummary(input: try decodeSmokeValue(
            object["backup"],
            "Comic advanced fixture missing backup"
        )),
        "executor": try comicExecutorGoldenSummary(input: try decodeSmokeValue(
            object["executor"],
            "Comic advanced fixture missing executor"
        )),
        "viewModel": try comicViewModelGoldenSummary(input: try decodeSmokeValue(
            object["viewModel"],
            "Comic advanced fixture missing viewModel"
        ))
    ])
}

func comicReaderGoldenSummary(input: ComicReaderGoldenInput) throws -> JSONValue {
    let document = ComicReaderDocument(
        chapterTitle: input.title,
        pages: input.pages,
        direction: input.direction
    )
    let reader = ComicReader(preloadRadius: input.preloadRadius)
    var state = reader.state(for: document, startIndex: input.startIndex)
    let window = reader.preloadWindow(for: document, currentIndex: state.currentIndex)
    let prefetchPlan = reader.prefetchPlan(
        for: document,
        currentIndex: state.currentIndex,
        cachedURLs: Set(input.cachedURLs)
    )
    let slicePlans = ComicLongImageSlicer(maxSliceHeight: input.maxSliceHeight).plans(
        for: document,
        imageSizesByURL: input.imageSizesByURL
    )
    state.moveNext()
    state.setZoomScale(input.zoomAttempt)

    return .object([
        "pageCount": .number(Double(document.pages.count)),
        "initialIndex": .number(Double(input.startIndex)),
        "preloadWindowURLs": .array(window.pageURLs.map(JSONValue.string)),
        "cacheStatuses": .array(prefetchPlan.cacheStates.map { .string($0.status.rawValue) }),
        "URLsToFetch": .array(prefetchPlan.URLsToFetch.map(JSONValue.string)),
        "sliceHeightsByURL": .object(slicePlans.reduce(into: [String: JSONValue]()) { result, plan in
            result[plan.page.url] = .array(plan.slices.map { .number(Double($0.height)) })
        }),
        "afterMoveAndZoom": .object([
            "currentIndex": .number(Double(state.currentIndex)),
            "zoomScale": .number(state.zoomScale)
        ])
    ])
}

func comicRepositoryGoldenSummary(input: ComicRepositoryGoldenInput) throws -> JSONValue {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    for image in input.images {
        try repository.saveCachedImage(image.asset)
    }

    let lookup = try repository.cachedImage(url: input.cachedLookupURL)
    let byteCountBeforePrune = try repository.imageCacheByteCount()
    let prunedCount = try repository.pruneCachedImages(maxTotalBytes: input.pruneMaxBytes)
    let remaining = try repository.cachedImages()

    return .object([
        "lookupByteCount": .number(Double(lookup?.byteCount ?? 0)),
        "byteCountBeforePrune": .number(Double(byteCountBeforePrune)),
        "prunedCount": .number(Double(prunedCount)),
        "remainingImageIDs": .array(remaining.map(\.id).map(JSONValue.string))
    ])
}

func comicDiskPressureGoldenSummary(input: ComicDiskPressureGoldenInput) throws -> JSONValue {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    for image in input.images {
        try repository.saveCachedImage(image.asset)
    }

    let pruner = ImageCacheDiskPressurePruner()
    let reports: [JSONValue] = try input.levels.map { level in
        let plan = try pruner.plan(
            currentByteCount: repository.imageCacheByteCount(),
            level: level,
            policy: input.policy
        )
        let report = try pruner.prune(repository: repository, level: level, policy: input.policy)
        return .object([
            "level": .string(level.rawValue),
            "targetByteCount": .number(Double(plan.targetByteCount)),
            "bytesToFree": .number(Double(plan.bytesToFree)),
            "prunedCount": .number(Double(report.prunedCount)),
            "remainingByteCount": .number(Double(report.remainingByteCount)),
            "remainingImageIDs": .array(try repository.cachedImages().map(\.id).map(JSONValue.string))
        ])
    }

    return .object([
        "policy": .object([
            "normalMaxBytes": .number(Double(input.policy.normalMaxBytes)),
            "warningMaxBytes": .number(Double(input.policy.warningMaxBytes)),
            "criticalMaxBytes": .number(Double(input.policy.criticalMaxBytes))
        ]),
        "reports": .array(reports)
    ])
}

func comicProgressiveGoldenSummary(input: ComicProgressiveGoldenInput) throws -> JSONValue {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    try repository.saveCachedImage(input.diskImage.asset)
    let memoryCache = ImageMemoryCache(maxTotalBytes: input.memoryMaxBytes)
    memoryCache.store(input.memoryImage.asset)
    let loader = ImageProgressiveLoader(memoryCache: memoryCache)

    let memoryResult = try loader.load(url: input.memoryURL, repository: repository)
    let diskResult = try loader.load(url: input.diskURL, repository: repository)
    _ = memoryCache.image(url: input.memoryURL)
    let fetchedResult = loader.storeFetchedImage(input.fetchedImage.asset)
    let missingResult = try loader.load(url: input.missingURL, repository: repository)
    memoryCache.store(input.oversizedImage.asset)

    return .object([
        "loadSources": .array([
            .string(memoryResult.source.rawValue),
            .string(diskResult.source.rawValue),
            .string(fetchedResult.source.rawValue),
            .string(missingResult.source.rawValue)
        ]),
        "loadByteCounts": .array([
            .number(Double(memoryResult.image?.byteCount ?? 0)),
            .number(Double(diskResult.image?.byteCount ?? 0)),
            .number(Double(fetchedResult.image?.byteCount ?? 0)),
            .number(Double(missingResult.image?.byteCount ?? 0))
        ]),
        "memoryURLsByMostRecentAccess": .array(memoryCache.URLsByMostRecentAccess().map(JSONValue.string)),
        "memoryByteCount": .number(Double(memoryCache.byteCount)),
        "oversizedStored": .bool(memoryCache.image(url: input.oversizedImage.url) != nil)
    ])
}

func comicSlicePlannerGoldenSummary(input: ComicSlicePlannerGoldenInput) throws -> JSONValue {
    let validImageData = try expectValue(
        Data(base64Encoded: input.validImageBase64),
        "Comic slice planner fixture has invalid validImageBase64"
    )
    let decoder = CachedImageSizeDecoder()
    let decodedSize = try decoder.decode(data: validImageData, contentType: "image/png")
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    if let first = input.pages.first {
        try repository.saveCachedImage(CachedImageAsset(
            id: "slice-valid",
            sourceID: "slice-source",
            url: first.url,
            contentType: "image/png",
            data: validImageData,
            cachedAt: "2026-07-04T12:00:00Z"
        ))
    }
    if input.pages.count > 1 {
        try repository.saveCachedImage(CachedImageAsset(
            id: "slice-invalid",
            sourceID: "slice-source",
            url: input.pages[1].url,
            contentType: "image/png",
            data: Data(input.invalidImageBytes),
            cachedAt: "2026-07-04T12:01:00Z"
        ))
    }

    let report = try ComicCachedImageSlicePlanner(
        slicer: ComicLongImageSlicer(maxSliceHeight: input.maxSliceHeight)
    ).plan(
        for: ComicReaderDocument(chapterTitle: input.title, pages: input.pages),
        repository: repository
    )

    return .object([
        "decodedSize": comicImageSizeGoldenSummary(decodedSize),
        "sliceHeights": .array((report.slicePlans.first?.slices ?? []).map { .number(Double($0.height)) }),
        "issueReasons": .array(report.issues.map { .string($0.reason.rawValue) }),
        "issueURLs": .array(report.issues.map(\.url).map(JSONValue.string)),
        "issuesHaveDetails": .array(report.issues.map { .bool($0.detail != nil) })
    ])
}

func comicBackupGoldenSummary(input: ComicBackupGoldenInput) throws -> JSONValue {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    try repository.saveCachedImage(input.image.asset)
    let defaultFileSet = try repository.exportBackupFileSet(id: "comic-image-default")
    let defaultEnvelope = try repository.exportBackup(createdAt: "2026-07-04T14:01:00Z")
    let optInFileSet = try repository.exportBackupFileSet(id: "comic-image-opt-in", includeImageCache: true)
    let optInEnvelope = try repository.exportBackup(createdAt: "2026-07-04T14:02:00Z", includeImageCache: true)
    let classifications = Dictionary(uniqueKeysWithValues: optInFileSet.fileClassifications.map { ($0.fileName, $0) })

    let restorePath = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: restorePath) }
    let restoredRepository = try CompatibilityRepository(queue: CompatibilityDatabase(path: restorePath).openQueue())
    let restoredReport = try restoredRepository.importBackupFileSet(
        try AndroidBackupFileSet(zipData: optInFileSet.zipData()),
        id: "comic-image-opt-in"
    )
    let restored = try restoredRepository.cachedImage(url: input.image.url)

    return .object([
        "defaultIncludesImageCache": .bool(defaultFileSet.fileNames.contains(AndroidBackupFileName.imageCache)),
        "defaultEnvelopeImageCount": .number(Double(defaultEnvelope.cachedImages.count)),
        "optInIncludesImageCache": .bool(optInFileSet.fileNames.contains(AndroidBackupFileName.imageCache)),
        "classificationKind": classifications[AndroidBackupFileName.imageCache].map { .string($0.kind.rawValue) } ?? .null,
        "isParsedByCompatibilityCore": .bool(
            classifications[AndroidBackupFileName.imageCache]?.isParsedByCompatibilityCore == true
        ),
        "fileSetImageCount": .number(Double(try optInFileSet.cachedImages().count)),
        "envelopeImageCount": .number(Double(optInEnvelope.cachedImages.count)),
        "migrationReportImageCount": .number(Double(optInFileSet.migrationReport().importedCachedImageCount)),
        "restoredReportImageCount": .number(Double(restoredReport.importedCachedImageCount)),
        "restoredImageByteCount": .number(Double(restored?.byteCount ?? 0))
    ])
}

func comicExecutorGoldenSummary(input: ComicExecutorGoldenInput) throws -> JSONValue {
    let document = ComicReaderDocument(
        chapterTitle: input.title,
        pages: input.pages
    )
    let prefetchPlan = ComicReader(preloadRadius: input.preloadRadius).prefetchPlan(
        for: document,
        currentIndex: input.currentIndex,
        cachedURLs: Set(input.cachedURLs)
    )

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    try repository.saveCachedImage(input.existingImage.asset)

    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [SmokeURLProtocol.self]
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }

    let baseFetcher = LocalBookRemoteResourceURLSessionFetcher(
        session: session,
        options: LocalBookRemoteResourceURLSessionFetchOptions(timeout: 5, maximumByteCount: 8)
    )
    let retryingFetcher = LocalBookRemoteResourceRetryingFetcher(
        base: baseFetcher,
        policy: LocalBookRemoteResourceRetryPolicy(maxAttempts: 2, retryDelay: 0),
        sleeper: { _ in }
    )
    let responsesByURL = Dictionary(uniqueKeysWithValues: input.responses.map { ($0.url, $0) })
    var requestCounts = [String: Int]()
    let report = try SmokeURLProtocol.withHandler({ request in
        let url = request.url?.absoluteString ?? ""
        requestCounts[url, default: 0] += 1
        guard let responseSpec = responsesByURL[url] else {
            throw SmokeTestError.failed("Comic executor fixture missing mock response for \(url)")
        }
        if let failFirstStatus = responseSpec.failFirstStatus, requestCounts[url] == 1 {
            let response = HTTPURLResponse(
                url: request.url ?? URL(string: url)!,
                statusCode: failFirstStatus,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": responseSpec.contentType]
            )!
            return (response, Data())
        }
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: url)!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": responseSpec.contentType]
        )!
        return (response, Data(responseSpec.bytes))
    }) {
        try ComicImageCacheExecutor().execute(
            plan: prefetchPlan,
            repository: repository,
            fetcher: retryingFetcher,
            sourceID: input.sourceID,
            cachedAt: input.cachedAt
        )
    }

    let cachedImagesByURL = try input.pages.reduce(into: [String: JSONValue]()) { result, page in
        result[page.url] = .number(Double(try repository.cachedImage(url: page.url)?.byteCount ?? 0))
    }

    return .object([
        "prefetchStatuses": .array(prefetchPlan.cacheStates.map { .string($0.status.rawValue) }),
        "entryStatuses": .array(report.entries.map { .string($0.status.rawValue) }),
        "savedURLs": .array(report.savedURLs.map(JSONValue.string)),
        "skippedURLs": .array(report.skippedURLs.map(JSONValue.string)),
        "requestCounts": .object(requestCounts.reduce(into: [String: JSONValue]()) { result, item in
            result[item.key] = .number(Double(item.value))
        }),
        "cachedByteCountsByURL": .object(cachedImagesByURL)
    ])
}

func comicViewModelGoldenSummary(input: ComicViewModelGoldenInput) throws -> JSONValue {
    try MainActor.assumeIsolated { () throws -> JSONValue in
        let document = ComicReaderDocument(
            chapterTitle: input.title,
            pages: input.pages,
            direction: input.direction
        )
        let viewModel = ComicReaderViewModel(
            document: document,
            startIndex: input.startIndex,
            cachedImages: [input.cachedImage.asset],
            scrollConfiguration: ComicReaderScrollConfiguration(
                maximumZoomScale: input.maximumZoomScale,
                doubleTapZoomScale: input.doubleTapZoomScale
            ),
            reader: ComicReader(preloadRadius: input.preloadRadius)
        )
        let initial = comicViewModelStateGoldenSummary(viewModel)
        viewModel.handleTap(x: 50, width: 150)
        let afterCenterTap = comicViewModelStateGoldenSummary(viewModel)
        viewModel.handleTap(x: 140, width: 150)
        let afterRightTap = comicViewModelStateGoldenSummary(viewModel)
        viewModel.updateCachedImages([input.updatedCachedImage.asset])
        let afterImageUpdate = comicViewModelStateGoldenSummary(viewModel)
        viewModel.handleSwipe(deltaX: 0, deltaY: 50)
        let afterVerticalSwipe = comicViewModelStateGoldenSummary(viewModel)
        viewModel.setZoomScale(9)
        let afterZoomClamp = comicViewModelStateGoldenSummary(viewModel)
        viewModel.handleDoubleTapZoom()
        let afterDoubleTapReset = comicViewModelStateGoldenSummary(viewModel)
        viewModel.handleDoubleTapZoom()
        let afterDoubleTapZoom = comicViewModelStateGoldenSummary(viewModel)
        viewModel.updateCachedURLs(Set(input.pages.map(\.url)))
        let afterCachedURLRefresh = comicViewModelStateGoldenSummary(viewModel)

        let rtlDocument = ComicReaderDocument(
            chapterTitle: "RTL \(input.title)",
            pages: input.pages,
            direction: input.rtlDirection
        )
        let rtlViewModel = ComicReaderViewModel(document: rtlDocument, startIndex: input.startIndex)
        rtlViewModel.handleTap(x: 10, width: 150)
        let rtlAfterLeftTap = comicViewModelStateGoldenSummary(rtlViewModel)
        rtlViewModel.handleSwipe(deltaX: -40, deltaY: 0)
        let rtlAfterSwipe = comicViewModelStateGoldenSummary(rtlViewModel)

        _ = ComicReaderView(viewModel: viewModel)
        _ = ComicCachedImageView(
            asset: input.cachedImage.asset,
            isCached: true,
            fallbackText: input.cachedImage.url
        )

        return .object([
            "initial": initial,
            "afterCenterTap": afterCenterTap,
            "afterRightTap": afterRightTap,
            "afterImageUpdate": afterImageUpdate,
            "afterVerticalSwipe": afterVerticalSwipe,
            "afterZoomClamp": afterZoomClamp,
            "afterDoubleTapReset": afterDoubleTapReset,
            "afterDoubleTapZoom": afterDoubleTapZoom,
            "afterCachedURLRefresh": afterCachedURLRefresh,
            "rtlAfterLeftTap": rtlAfterLeftTap,
            "rtlAfterSwipe": rtlAfterSwipe
        ])
    }
}

func comicDocumentGoldenSummary(_ document: ComicReaderDocument) -> JSONValue {
    .object([
        "chapterTitle": document.chapterTitle.map(JSONValue.string) ?? .null,
        "direction": .string(document.direction.rawValue),
        "pages": .array(document.pages.map(comicPageGoldenSummary))
    ])
}

func comicPageGoldenSummary(_ page: ComicReaderPage) -> JSONValue {
    .object([
        "index": .number(Double(page.index)),
        "url": .string(page.url)
    ])
}

func comicReaderStateGoldenSummary(_ state: ComicReaderState) -> JSONValue {
    .object([
        "currentIndex": .number(Double(state.currentIndex)),
        "pageCount": .number(Double(state.pageCount)),
        "zoomScale": .number(state.zoomScale)
    ])
}

func comicPreloadWindowGoldenSummary(_ window: ComicPreloadWindow) -> JSONValue {
    .object([
        "currentIndex": .number(Double(window.currentIndex)),
        "pageURLs": .array(window.pageURLs.map(JSONValue.string))
    ])
}

func comicPrefetchPlanGoldenSummary(_ plan: ComicImagePrefetchPlan) -> JSONValue {
    .object([
        "currentIndex": .number(Double(plan.currentIndex)),
        "cacheStates": .array(plan.cacheStates.map(comicCacheStateGoldenSummary)),
        "URLsToFetch": .array(plan.URLsToFetch.map(JSONValue.string))
    ])
}

func comicCacheStateGoldenSummary(_ state: ComicPageCacheState) -> JSONValue {
    .object([
        "index": .number(Double(state.index)),
        "url": .string(state.url),
        "status": .string(state.status.rawValue)
    ])
}

func comicImageSizeGoldenSummary(_ size: ComicImageSize) -> JSONValue {
    .object([
        "width": .number(Double(size.width)),
        "height": .number(Double(size.height))
    ])
}

func comicSlicePlanGoldenSummary(_ plan: ComicLongImageSlicePlan) -> JSONValue {
    .object([
        "page": comicPageGoldenSummary(plan.page),
        "imageSize": comicImageSizeGoldenSummary(plan.imageSize),
        "isSliced": .bool(plan.isSliced),
        "slices": .array(plan.slices.map(comicSliceGoldenSummary))
    ])
}

func comicSliceGoldenSummary(_ slice: ComicImageSlice) -> JSONValue {
    .object([
        "pageIndex": .number(Double(slice.pageIndex)),
        "url": .string(slice.url),
        "sliceIndex": .number(Double(slice.sliceIndex)),
        "totalSlices": .number(Double(slice.totalSlices)),
        "width": .number(Double(slice.width)),
        "y": .number(Double(slice.y)),
        "height": .number(Double(slice.height))
    ])
}

func comicCachedImageGoldenSummary(_ image: CachedImageAsset) -> JSONValue {
    .object([
        "id": .string(image.id),
        "sourceID": image.sourceID.map(JSONValue.string) ?? .null,
        "url": .string(image.url),
        "contentType": image.contentType.map(JSONValue.string) ?? .null,
        "byteCount": .number(Double(image.byteCount)),
        "cachedAt": .string(image.cachedAt)
    ])
}

func imageCacheDiskPressurePlanGoldenSummary(_ plan: ImageCacheDiskPressurePlan) -> JSONValue {
    .object([
        "level": .string(plan.level.rawValue),
        "currentByteCount": .number(Double(plan.currentByteCount)),
        "targetByteCount": .number(Double(plan.targetByteCount)),
        "bytesToFree": .number(Double(plan.bytesToFree)),
        "shouldPrune": .bool(plan.shouldPrune)
    ])
}

func imageCacheDiskPressureReportGoldenSummary(_ report: ImageCacheDiskPressureReport) -> JSONValue {
    .object([
        "plan": imageCacheDiskPressurePlanGoldenSummary(report.plan),
        "prunedCount": .number(Double(report.prunedCount)),
        "remainingByteCount": .number(Double(report.remainingByteCount))
    ])
}

func imageProgressiveLoadGoldenSummary(_ result: ImageProgressiveLoadResult) -> JSONValue {
    .object([
        "url": .string(result.url),
        "source": .string(result.source.rawValue),
        "image": result.image.map(comicCachedImageGoldenSummary) ?? .null,
        "memoryByteCount": .number(Double(result.memoryByteCount))
    ])
}

func comicSlicePlanningIssueGoldenSummary(_ issue: ComicCachedImageSlicePlanningIssue) -> JSONValue {
    .object([
        "pageIndex": .number(Double(issue.pageIndex)),
        "url": .string(issue.url),
        "reason": .string(issue.reason.rawValue),
        "hasDetail": .bool(issue.detail != nil)
    ])
}

func backupFileClassificationGoldenSummary(_ classification: AndroidBackupFileClassification) -> JSONValue {
    .object([
        "fileName": .string(classification.fileName),
        "kind": .string(classification.kind.rawValue),
        "isParsedByCompatibilityCore": .bool(classification.isParsedByCompatibilityCore)
    ])
}

func comicImageExecutionReportGoldenSummary(_ report: ComicImageCacheExecutionReport) -> JSONValue {
    .object([
        "entries": .array(report.entries.map(comicImageExecutionEntryGoldenSummary)),
        "savedURLs": .array(report.savedURLs.map(JSONValue.string)),
        "skippedURLs": .array(report.skippedURLs.map(JSONValue.string)),
        "failedURLs": .array(report.failedURLs.map(JSONValue.string))
    ])
}

func comicImageExecutionEntryGoldenSummary(_ entry: ComicImageCacheExecutionEntry) -> JSONValue {
    .object([
        "pageIndex": .number(Double(entry.pageIndex)),
        "url": .string(entry.url),
        "status": .string(entry.status.rawValue),
        "byteCount": .number(Double(entry.byteCount)),
        "hasMessage": .bool(entry.message != nil)
    ])
}

@MainActor
func comicViewModelStateGoldenSummary(_ viewModel: ComicReaderViewModel) -> JSONValue {
    .object([
        "currentIndex": .number(Double(viewModel.state.currentIndex)),
        "pageIndicator": .string(viewModel.pageIndicator),
        "currentCacheStatus": viewModel.currentCacheStatus.map { .string($0.rawValue) } ?? .null,
        "currentImageByteCount": .number(Double(viewModel.currentImageAsset?.byteCount ?? 0)),
        "prefetchURLs": .array(viewModel.prefetchPlan.URLsToFetch.map(JSONValue.string)),
        "zoomScale": .number(viewModel.state.zoomScale),
        "controlsVisible": .bool(viewModel.areControlsVisible)
    ])
}

func testComicAdvancedGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("comic-advanced.seed", subdirectory: "Fixtures/golden"))
    guard let input = fixture["input"], let expected = fixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid comic advanced golden fixture")
    }

    let actual = try comicAdvancedGoldenSummary(input: input)
    let report = CompatibilityGoldenSuite().diff(expected: expected, actual: actual, kind: .field)
    if !report.isEmpty {
        let details = report.entries.prefix(8)
            .map { "\($0.path): expected=\($0.expected) actual=\($0.actual)" }
            .joined(separator: "; ")
        throw SmokeTestError.failed("Comic advanced golden fixture diff: \(details)")
    }
}

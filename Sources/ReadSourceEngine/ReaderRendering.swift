import Foundation

public struct ReaderTextDocument: Codable, Equatable, Sendable {
    public var bookTitle: String?
    public var chapterTitle: String?
    public var content: SourceChapterContent

    public init(
        bookTitle: String? = nil,
        chapterTitle: String? = nil,
        content: SourceChapterContent
    ) {
        self.bookTitle = bookTitle
        self.chapterTitle = chapterTitle
        self.content = content
    }
}

public struct ReaderRenderOptions: Codable, Equatable, Sendable {
    public var charactersPerLine: Int
    public var linesPerPage: Int
    public var trimsTrailingWhitespace: Bool
    public var preservesBlankLines: Bool
    public var removesRubyAnnotations: Bool
    public var removesHeadingTags: Bool
    public var adaptsSpecialStyle: Bool
    public var textFullJustify: Bool
    public var textBottomJustify: Bool
    public var useZhLayout: Bool
    public var chineseConversionMode: ReaderChineseConversionMode

    public init(
        charactersPerLine: Int = 24,
        linesPerPage: Int = 18,
        trimsTrailingWhitespace: Bool = true,
        preservesBlankLines: Bool = true,
        removesRubyAnnotations: Bool = true,
        removesHeadingTags: Bool = false,
        adaptsSpecialStyle: Bool = true,
        textFullJustify: Bool = true,
        textBottomJustify: Bool = true,
        useZhLayout: Bool = false,
        chineseConversionMode: ReaderChineseConversionMode = .none
    ) {
        self.charactersPerLine = max(1, charactersPerLine)
        self.linesPerPage = max(1, linesPerPage)
        self.trimsTrailingWhitespace = trimsTrailingWhitespace
        self.preservesBlankLines = preservesBlankLines
        self.removesRubyAnnotations = removesRubyAnnotations
        self.removesHeadingTags = removesHeadingTags
        self.adaptsSpecialStyle = adaptsSpecialStyle
        self.textFullJustify = textFullJustify
        self.textBottomJustify = textBottomJustify
        self.useZhLayout = useZhLayout
        self.chineseConversionMode = chineseConversionMode
    }

    private enum CodingKeys: String, CodingKey {
        case charactersPerLine
        case linesPerPage
        case trimsTrailingWhitespace
        case preservesBlankLines
        case removesRubyAnnotations
        case removesHeadingTags
        case adaptsSpecialStyle
        case textFullJustify
        case textBottomJustify
        case useZhLayout
        case chineseConversionMode
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            charactersPerLine: try container.decodeIfPresent(Int.self, forKey: .charactersPerLine) ?? 24,
            linesPerPage: try container.decodeIfPresent(Int.self, forKey: .linesPerPage) ?? 18,
            trimsTrailingWhitespace: try container.decodeIfPresent(Bool.self, forKey: .trimsTrailingWhitespace) ?? true,
            preservesBlankLines: try container.decodeIfPresent(Bool.self, forKey: .preservesBlankLines) ?? true,
            removesRubyAnnotations: try container.decodeIfPresent(Bool.self, forKey: .removesRubyAnnotations) ?? true,
            removesHeadingTags: try container.decodeIfPresent(Bool.self, forKey: .removesHeadingTags) ?? false,
            adaptsSpecialStyle: try container.decodeIfPresent(Bool.self, forKey: .adaptsSpecialStyle) ?? true,
            textFullJustify: try container.decodeIfPresent(Bool.self, forKey: .textFullJustify) ?? true,
            textBottomJustify: try container.decodeIfPresent(Bool.self, forKey: .textBottomJustify) ?? true,
            useZhLayout: try container.decodeIfPresent(Bool.self, forKey: .useZhLayout) ?? false,
            chineseConversionMode: try container.decodeIfPresent(
                ReaderChineseConversionMode.self,
                forKey: .chineseConversionMode
            ) ?? .none
        )
    }
}

public struct ReaderBottomJustifyLayoutPolicy: Sendable {
    public init() {}

    public func extraLineSpacing(
        enabled: Bool,
        lineCount: Int,
        hasImages: Bool,
        contentHeight: Double,
        visibleHeight: Double,
        lineHeight: Double
    ) -> Double {
        guard enabled,
              !hasImages,
              lineCount > 1,
              contentHeight > 0,
              visibleHeight > contentHeight,
              lineHeight > 0 else {
            return 0
        }
        let surplus = visibleHeight - contentHeight
        guard surplus < lineHeight else {
            return 0
        }
        return surplus / Double(lineCount - 1)
    }
}

public struct ReaderLineLayoutPolicy: Sendable {
    public init() {}

    public func textLineHeight(fontSize: Double) -> Double {
        let resolvedFontSize = fontSize.isFinite ? max(fontSize, 1) : ReaderDisplaySettings.default.fontSize
        return max((resolvedFontSize * 1.4).rounded(.up), resolvedFontSize + 4)
    }

    public func lineSpacing(baseLineSpacing: Double, bottomJustifyExtraSpacing: Double = 0) -> Double {
        let base = baseLineSpacing.isFinite ? max(baseLineSpacing, 0) : 0
        let extra = bottomJustifyExtraSpacing.isFinite ? max(bottomJustifyExtraSpacing, 0) : 0
        return base + extra
    }

    public func paragraphTopSpacing(
        isParagraphStart: Bool,
        lineIndex: Int,
        paragraphSpacing: Double
    ) -> Double {
        guard isParagraphStart, lineIndex > 0 else {
            return 0
        }
        return paragraphSpacing.isFinite ? max(paragraphSpacing, 0) : 0
    }

    public func estimatedTextHeight(
        lineCount: Int,
        textLineHeight: Double,
        lineSpacing: Double,
        paragraphTopSpacings: [Double]
    ) -> Double {
        let resolvedLineCount = max(lineCount, 0)
        guard resolvedLineCount > 0 else {
            return 0
        }
        let safeLineHeight = textLineHeight.isFinite ? max(textLineHeight, 0) : 0
        let safeLineSpacing = lineSpacing.isFinite ? max(lineSpacing, 0) : 0
        let paragraphSpacing = paragraphTopSpacings
            .prefix(resolvedLineCount)
            .reduce(0.0) { total, value in
                total + (value.isFinite ? max(value, 0) : 0)
            }
        return Double(resolvedLineCount) * safeLineHeight
            + Double(max(resolvedLineCount - 1, 0)) * safeLineSpacing
            + paragraphSpacing
    }

    public func justifiedCharacterLayouts(
        text: String,
        availableWidth: Double,
        fontSize: Double,
        letterSpacing: Double
    ) -> [ReaderJustifiedLineCharacterLayout] {
        let characters = text.map(String.init)
        guard !characters.isEmpty else {
            return []
        }
        let resolvedWidth = availableWidth.isFinite ? max(availableWidth, 0) : 0
        let widths = characters.map { character in
            estimatedCharacterWidth(
                character,
                fontSize: fontSize,
                letterSpacing: letterSpacing
            )
        }
        let naturalWidth = widths.reduce(0, +)
        let residualWidth = max(resolvedWidth - naturalWidth, 0)
        let spaceCount = characters.filter(isWhitespace).count
        let gapCount = max(characters.count - 1, 0)
        let perSpaceExtra = spaceCount > 1 ? residualWidth / Double(spaceCount) : 0
        let perCharacterGap = spaceCount > 1 || gapCount == 0 ? 0 : residualWidth / Double(gapCount)
        let lastIndex = characters.indices.last ?? 0

        var x = 0.0
        return characters.indices.map { index in
            let character = characters[index]
            let width = widths[index]
            let extra: Double
            if spaceCount > 1 {
                extra = isWhitespace(character) && index != lastIndex ? perSpaceExtra : 0
            } else {
                extra = index != lastIndex ? perCharacterGap : 0
            }
            let layout = ReaderJustifiedLineCharacterLayout(
                index: index,
                text: character,
                x: x,
                width: width + extra,
                textWidth: width
            )
            x += width + extra
            return layout
        }
    }

    private func estimatedCharacterWidth(
        _ character: String,
        fontSize: Double,
        letterSpacing: Double
    ) -> Double {
        let resolvedFontSize = fontSize.isFinite ? max(fontSize, 1) : ReaderDisplaySettings.default.fontSize
        let tracking = letterSpacing.isFinite ? max(resolvedFontSize * letterSpacing, 0) : 0
        let baseWidth: Double
        if isWhitespace(character) {
            baseWidth = resolvedFontSize * 0.5
        } else if isCJKCharacter(character) {
            baseWidth = resolvedFontSize
        } else if isNarrowPunctuation(character) {
            baseWidth = resolvedFontSize * 0.55
        } else {
            baseWidth = resolvedFontSize * 0.62
        }
        return max(baseWidth + tracking, 1)
    }

    private func isWhitespace(_ character: String) -> Bool {
        character.unicodeScalars.allSatisfy { scalar in
            CharacterSet.whitespacesAndNewlines.contains(scalar)
        }
    }

    private func isCJKCharacter(_ character: String) -> Bool {
        character.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x2E80...0x2EFF,
                 0x3000...0x303F,
                 0x3400...0x4DBF,
                 0x4E00...0x9FFF,
                 0xF900...0xFAFF,
                 0xFF00...0xFFEF:
                return true
            default:
                return false
            }
        }
    }

    private func isNarrowPunctuation(_ character: String) -> Bool {
        character.unicodeScalars.allSatisfy { scalar in
            CharacterSet.punctuationCharacters.contains(scalar)
                || CharacterSet.symbols.contains(scalar)
        }
    }
}

public struct ReaderJustifiedLineCharacterLayout: Equatable, Identifiable, Sendable {
    public var id: Int { index }
    public var index: Int
    public var text: String
    public var x: Double
    public var width: Double
    public var textWidth: Double

    public init(index: Int, text: String, x: Double, width: Double, textWidth: Double) {
        self.index = max(index, 0)
        self.text = text
        self.x = x.isFinite ? max(x, 0) : 0
        self.width = width.isFinite ? max(width, 1) : 1
        self.textWidth = textWidth.isFinite ? max(textWidth, 1) : 1
    }
}

public struct ReaderLineTextLink: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var text: String
    public var url: String
    public var localOffset: Int
    public var length: Int

    public init(
        id: String,
        text: String,
        url: String,
        localOffset: Int,
        length: Int
    ) {
        self.id = id
        self.text = text
        self.url = url
        self.localOffset = max(localOffset, 0)
        self.length = max(length, 0)
    }
}

public struct ReaderTextLine: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var pageIndex: Int
    public var lineIndex: Int
    public var text: String
    public var isParagraphStart: Bool
    public var isParagraphEnd: Bool
    public var links: [ReaderLineTextLink]

    public init(
        pageIndex: Int,
        lineIndex: Int,
        text: String,
        isParagraphStart: Bool = false,
        isParagraphEnd: Bool = false,
        links: [ReaderLineTextLink] = []
    ) {
        self.id = "\(pageIndex):\(lineIndex)"
        self.pageIndex = pageIndex
        self.lineIndex = lineIndex
        self.text = text
        self.isParagraphStart = isParagraphStart
        self.isParagraphEnd = isParagraphEnd
        self.links = links
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case pageIndex
        case lineIndex
        case text
        case isParagraphStart
        case isParagraphEnd
        case links
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        self.pageIndex = try container.decodeIfPresent(Int.self, forKey: .pageIndex) ?? 0
        self.lineIndex = try container.decodeIfPresent(Int.self, forKey: .lineIndex) ?? 0
        self.text = try container.decodeIfPresent(String.self, forKey: .text) ?? ""
        self.isParagraphStart = try container.decodeIfPresent(Bool.self, forKey: .isParagraphStart) ?? false
        self.isParagraphEnd = try container.decodeIfPresent(Bool.self, forKey: .isParagraphEnd) ?? false
        self.links = try container.decodeIfPresent([ReaderLineTextLink].self, forKey: .links) ?? []
        if id.isEmpty {
            self.id = "\(pageIndex):\(lineIndex)"
        }
    }
}

public struct ReaderPage: Codable, Equatable, Identifiable, Sendable {
    public var id: Int { index }
    public var index: Int
    public var chapterTitle: String?
    public var lines: [ReaderTextLine]
    public var progress: Double
    public var startCharacterOffset: Int
    public var endCharacterOffset: Int

    public init(
        index: Int,
        chapterTitle: String?,
        lines: [ReaderTextLine],
        progress: Double,
        startCharacterOffset: Int = 0,
        endCharacterOffset: Int = 0
    ) {
        self.index = index
        self.chapterTitle = chapterTitle
        self.lines = lines
        self.progress = progress
        self.startCharacterOffset = startCharacterOffset
        self.endCharacterOffset = endCharacterOffset
    }

    public var text: String {
        lines.map(\.text).joined(separator: "\n")
    }
}

public struct ReaderPageAdjacencyResolver: Sendable {
    public init() {}

    public func previousPage(
        before pageIndex: Int,
        in pages: [ReaderPage],
        boundaryPage: ReaderPage? = nil
    ) -> ReaderPage? {
        let index = pageIndex - 1
        if pages.indices.contains(index) {
            return pages[index]
        }
        return boundaryPage
    }

    public func nextPage(
        after pageIndex: Int,
        in pages: [ReaderPage],
        boundaryPage: ReaderPage? = nil
    ) -> ReaderPage? {
        let index = pageIndex + 1
        if pages.indices.contains(index) {
            return pages[index]
        }
        return boundaryPage
    }
}

public struct ReaderPositionSnapshot: Codable, Equatable, Sendable {
    public var bookTitle: String?
    public var bookAuthor: String?
    public var chapterTitle: String?
    public var chapterIndex: Int
    public var pageIndex: Int
    public var pageCount: Int
    public var chapterPosition: Int
    public var progress: Double
    public var readAt: String?

    public init(
        bookTitle: String? = nil,
        bookAuthor: String? = nil,
        chapterTitle: String? = nil,
        chapterIndex: Int,
        pageIndex: Int,
        pageCount: Int,
        chapterPosition: Int,
        progress: Double,
        readAt: String? = nil
    ) {
        self.bookTitle = bookTitle
        self.bookAuthor = bookAuthor
        self.chapterTitle = chapterTitle
        self.chapterIndex = max(chapterIndex, 0)
        self.pageIndex = max(pageIndex, 0)
        self.pageCount = max(pageCount, 1)
        self.chapterPosition = max(chapterPosition, 0)
        self.progress = min(max(progress, 0), 1)
        self.readAt = readAt
    }
}

public struct ReaderRenderResult: Codable, Equatable, Sendable {
    public var bookTitle: String?
    public var chapterTitle: String?
    public var pages: [ReaderPage]
    public var contentKind: SourceChapterContentKind
    public var imageURLs: [String]
    public var imageClickURLs: [String]

    public init(
        bookTitle: String?,
        chapterTitle: String?,
        pages: [ReaderPage],
        contentKind: SourceChapterContentKind,
        imageURLs: [String],
        imageClickURLs: [String] = []
    ) {
        self.bookTitle = bookTitle
        self.chapterTitle = chapterTitle
        self.pages = pages
        self.contentKind = contentKind
        self.imageURLs = imageURLs
        self.imageClickURLs = imageClickURLs
    }

    private enum CodingKeys: String, CodingKey {
        case bookTitle
        case chapterTitle
        case pages
        case contentKind
        case imageURLs
        case imageClickURLs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            bookTitle: try container.decodeIfPresent(String.self, forKey: .bookTitle),
            chapterTitle: try container.decodeIfPresent(String.self, forKey: .chapterTitle),
            pages: try container.decodeIfPresent([ReaderPage].self, forKey: .pages) ?? [],
            contentKind: try container.decodeIfPresent(SourceChapterContentKind.self, forKey: .contentKind) ?? .empty,
            imageURLs: try container.decodeIfPresent([String].self, forKey: .imageURLs) ?? [],
            imageClickURLs: try container.decodeIfPresent([String].self, forKey: .imageClickURLs) ?? []
        )
    }

    public func positionSnapshot(
        chapterIndex: Int,
        pageIndex rawPageIndex: Int,
        bookAuthor: String? = nil,
        readAt: String? = nil
    ) -> ReaderPositionSnapshot {
        let clampedPageIndex = min(max(rawPageIndex, 0), max(pages.count - 1, 0))
        let page = pages.indices.contains(clampedPageIndex) ? pages[clampedPageIndex] : nil
        return ReaderPositionSnapshot(
            bookTitle: bookTitle,
            bookAuthor: bookAuthor,
            chapterTitle: page?.chapterTitle ?? chapterTitle,
            chapterIndex: chapterIndex,
            pageIndex: clampedPageIndex,
            pageCount: max(pages.count, 1),
            chapterPosition: page?.startCharacterOffset ?? 0,
            progress: page?.progress ?? 1,
            readAt: readAt
        )
    }
}

public struct LocalBookReaderDestination: Codable, Equatable, Identifiable, Sendable {
    public var id: String {
        "\(navigationType):\(chapterIndex):\(href):\(pageIndex):\(characterOffset)"
    }

    public var navigationType: String
    public var title: String
    public var href: String
    public var chapterIndex: Int
    public var chapterTitle: String
    public var chapterHref: String?
    public var pageIndex: Int
    public var characterOffset: Int
    public var level: Int?
    public var parentTitle: String?
    public var parentHref: String?
    public var isFragmentTarget: Bool

    public init(
        navigationType: String,
        title: String,
        href: String,
        chapterIndex: Int,
        chapterTitle: String,
        chapterHref: String? = nil,
        pageIndex: Int,
        characterOffset: Int,
        level: Int? = nil,
        parentTitle: String? = nil,
        parentHref: String? = nil,
        isFragmentTarget: Bool
    ) {
        self.navigationType = navigationType
        self.title = title
        self.href = href
        self.chapterIndex = max(chapterIndex, 0)
        self.chapterTitle = chapterTitle
        self.chapterHref = chapterHref
        self.pageIndex = max(pageIndex, 0)
        self.characterOffset = max(characterOffset, 0)
        self.level = level
        self.parentTitle = parentTitle
        self.parentHref = parentHref
        self.isFragmentTarget = isFragmentTarget
    }
}

public struct LocalBookReaderDestinationResolver: Sendable {
    public init() {}

    public func destinations(
        for book: LocalBookDocument,
        options: ReaderRenderOptions = ReaderRenderOptions(),
        renderer: ReaderTextRenderer = ReaderTextRenderer()
    ) -> [LocalBookReaderDestination] {
        (book.navigationLinks ?? []).compactMap { link in
            destination(for: link, in: book, options: options, renderer: renderer)
        }
    }

    public func destination(
        for link: LocalBookNavigationLink,
        in book: LocalBookDocument,
        options: ReaderRenderOptions = ReaderRenderOptions(),
        renderer: ReaderTextRenderer = ReaderTextRenderer()
    ) -> LocalBookReaderDestination? {
        let targetPath = Self.stripFragment(link.href)
        guard let chapterIndex = book.chapters.firstIndex(where: { chapter in
            chapter.href.map(Self.stripFragment) == targetPath
        }) else {
            return nil
        }

        let chapter = book.chapters[chapterIndex]
        let characterOffset = Self.characterOffset(for: link, in: chapter)
        let rendered = renderer.render(
            document: ReaderTextDocument(
                bookTitle: book.title,
                chapterTitle: chapter.title,
                content: chapter.content
            ),
            options: options
        )
        let pageIndex = Self.pageIndex(containing: characterOffset, in: rendered.pages)

        return LocalBookReaderDestination(
            navigationType: link.navigationType,
            title: link.title,
            href: link.href,
            chapterIndex: chapterIndex,
            chapterTitle: chapter.title,
            chapterHref: chapter.href,
            pageIndex: pageIndex,
            characterOffset: characterOffset,
            level: link.level,
            parentTitle: link.parentTitle,
            parentHref: link.parentHref,
            isFragmentTarget: Self.fragment(in: link.href) != nil
        )
    }

    private static func characterOffset(for link: LocalBookNavigationLink, in chapter: LocalBookChapter) -> Int {
        guard let fragment = fragment(in: link.href) else {
            return 0
        }
        if let anchor = chapter.anchors?.first(where: { $0.identifier == fragment }) {
            return anchor.characterOffset
        }
        guard let range = chapter.content.text.range(of: link.title) else {
            return 0
        }
        return chapter.content.text.distance(from: chapter.content.text.startIndex, to: range.lowerBound)
    }

    private static func pageIndex(containing offset: Int, in pages: [ReaderPage]) -> Int {
        guard let page = pages.first(where: { page in
            offset >= page.startCharacterOffset && offset <= page.endCharacterOffset
        }) else {
            return pages.last?.index ?? 0
        }
        return page.index
    }

    private static func stripFragment(_ href: String) -> String {
        href.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? href
    }

    private static func fragment(in href: String) -> String? {
        href.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).dropFirst().first.map(String.init)
    }
}

private struct ReaderTextLink: Equatable, Sendable {
    var text: String
    var url: String
    var characterOffset: Int
    var length: Int
}

private struct ReaderNormalizedText: Equatable, Sendable {
    var text: String
    var links: [ReaderTextLink]
}

public struct ReaderTextRenderer: Sendable {
    private let textNormalizer = ReaderReadableTextNormalizer()

    public init() {}

    public func render(
        document: ReaderTextDocument,
        options: ReaderRenderOptions = ReaderRenderOptions()
    ) -> ReaderRenderResult {
        let normalized = textNormalizer.normalizedText(from: document.content.text, options: options)
        let wrappedLines = wrap(text: normalized.text, options: options)
        let rawPages = normalized.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !document.content.imageURLs.isEmpty
            ? Array(repeating: [WrappedTextLine](), count: document.content.imageURLs.count)
            : wrappedLines.chunked(size: options.linesPerPage)
        let totalPages = max(rawPages.count, 1)
        var nextCharacterOffset = 0
        let pages = rawPages.isEmpty
            ? [ReaderPage(index: 0, chapterTitle: document.chapterTitle, lines: [], progress: 1)]
            : rawPages.enumerated().map { pageIndex, pageLines in
                let lines = pageLines.enumerated().map { lineIndex, line in
                    ReaderTextLine(
                        pageIndex: pageIndex,
                        lineIndex: lineIndex,
                        text: line.text,
                        isParagraphStart: line.isParagraphStart,
                        isParagraphEnd: line.isParagraphEnd,
                        links: lineLinks(
                            for: line,
                            pageIndex: pageIndex,
                            lineIndex: lineIndex,
                            links: normalized.links
                        )
                    )
                }
                let startOffset = nextCharacterOffset
                let pageTextLength = pageLines.map(\.text).joined(separator: "\n").count
                let endOffset = startOffset + pageTextLength
                nextCharacterOffset = endOffset + (pageIndex < rawPages.count - 1 ? 1 : 0)
                return ReaderPage(
                    index: pageIndex,
                    chapterTitle: document.chapterTitle,
                    lines: lines,
                    progress: Double(pageIndex + 1) / Double(totalPages),
                    startCharacterOffset: startOffset,
                    endCharacterOffset: endOffset
                )
            }

        return ReaderRenderResult(
            bookTitle: document.bookTitle,
            chapterTitle: document.chapterTitle,
            pages: pages,
            contentKind: document.content.kind,
            imageURLs: document.content.imageURLs,
            imageClickURLs: document.content.alignedImageClickURLs
        )
    }

    private func wrap(text: String, options: ReaderRenderOptions) -> [WrappedTextLine] {
        let paragraphs = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)

        var offset = 0
        var lines = [WrappedTextLine]()
        for (index, paragraph) in paragraphs.enumerated() {
            let paragraphText = String(paragraph)
            lines.append(contentsOf: wrap(paragraph: paragraphText, startOffset: offset, options: options))
            offset += paragraphText.count
            if index < paragraphs.count - 1 {
                offset += 1
            }
        }
        return lines
    }

    private func wrap(paragraph: String, startOffset: Int, options: ReaderRenderOptions) -> [WrappedTextLine] {
        let normalized = options.trimsTrailingWhitespace
            ? paragraph.trimmingCharacters(in: .whitespaces)
            : paragraph
        guard !normalized.isEmpty else {
            return options.preservesBlankLines
                ? [
                    WrappedTextLine(
                        text: "",
                        isParagraphStart: false,
                        isParagraphEnd: true,
                        sourceStartOffset: startOffset,
                        sourceEndOffset: startOffset
                    )
                ]
                : []
        }

        let chunks = options.useZhLayout
            ? zhLayoutChunks(from: normalized, limit: options.charactersPerLine)
            : fixedWidthChunks(from: normalized, limit: options.charactersPerLine)
        var chunkOffset = startOffset
        return chunks.enumerated().map { index, text in
            let line = WrappedTextLine(
                text: text,
                isParagraphStart: index == 0,
                isParagraphEnd: index == chunks.count - 1,
                sourceStartOffset: chunkOffset,
                sourceEndOffset: chunkOffset + text.count
            )
            chunkOffset += text.count
            return line
        }
    }

    private func lineLinks(
        for line: WrappedTextLine,
        pageIndex: Int,
        lineIndex: Int,
        links: [ReaderTextLink]
    ) -> [ReaderLineTextLink] {
        let lineStart = line.sourceStartOffset
        let lineEnd = line.sourceEndOffset
        guard lineEnd >= lineStart else {
            return []
        }

        return links.compactMap { link in
            let linkStart = max(link.characterOffset, lineStart)
            let linkEnd = min(link.characterOffset + link.length, lineEnd)
            guard linkEnd > linkStart else {
                return nil
            }
            let localOffset = linkStart - lineStart
            let length = linkEnd - linkStart
            return ReaderLineTextLink(
                id: "\(pageIndex):\(lineIndex):\(localOffset):\(link.url)",
                text: substring(line.text, from: localOffset, to: localOffset + length),
                url: link.url,
                localOffset: localOffset,
                length: length
            )
        }
    }

    private func fixedWidthChunks(from text: String, limit: Int) -> [String] {
        let limit = max(limit, 1)
        var chunks = [String]()
        var current = ""
        for character in text {
            current.append(character)
            if current.count >= limit {
                chunks.append(current)
                current = ""
            }
        }
        if !current.isEmpty {
            chunks.append(current)
        }
        return chunks
    }

    private func zhLayoutChunks(from text: String, limit: Int) -> [String] {
        let characters = Array(text)
        let limit = max(limit, 1)
        var chunks = [String]()
        var start = 0
        while start < characters.count {
            var end = min(start + limit, characters.count)
            if end < characters.count {
                if isForbiddenLineStart(characters[end]), end - start > 1 {
                    end -= 1
                }
                while end > start + 1, isForbiddenLineEnd(characters[end - 1]) {
                    end -= 1
                }
            }
            if end <= start {
                end = min(start + limit, characters.count)
            }
            chunks.append(String(characters[start..<end]))
            start = end
        }
        return chunks
    }

    private func isForbiddenLineStart(_ character: Character) -> Bool {
        Self.forbiddenLineStartCharacters.contains(character)
    }

    private func isForbiddenLineEnd(_ character: Character) -> Bool {
        Self.forbiddenLineEndCharacters.contains(character)
    }

    private func substring(_ text: String, from start: Int, to end: Int) -> String {
        let lowerBound = text.index(text.startIndex, offsetBy: min(max(start, 0), text.count))
        let upperBound = text.index(text.startIndex, offsetBy: min(max(end, start), text.count))
        return String(text[lowerBound..<upperBound])
    }

    private static let forbiddenLineStartCharacters: Set<Character> = [
        "，", "。", "：", "？", "！", "、", "”", "’", "）", "》", "}",
        "】", ")", ">", "]", ",", ".", "?", "!", ":", "」", "；", ";"
    ]

    private static let forbiddenLineEndCharacters: Set<Character> = [
        "“", "（", "《", "【", "‘", "(", "<", "[", "{", "「"
    ]
}

private struct WrappedTextLine: Sendable {
    var text: String
    var isParagraphStart: Bool
    var isParagraphEnd: Bool
    var sourceStartOffset: Int
    var sourceEndOffset: Int
}

private struct ReaderReadableTextNormalizer: Sendable {
    func normalizedText(from text: String, options: ReaderRenderOptions) -> ReaderNormalizedText {
        let unified = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let decoded = decodeEntities(unified)
        guard containsHTML(decoded) else {
            return ReaderNormalizedText(text: collapseHorizontalWhitespace(in: decoded), links: [])
        }

        var withoutNoise = decoded
            .replacingOccurrences(
                of: #"(?is)<script\b[^>]*>.*?</script>"#,
                with: "\n",
                options: .regularExpression
            )
            .replacingOccurrences(
                of: #"(?is)<style\b[^>]*>.*?</style>"#,
                with: "\n",
                options: .regularExpression
            )
            .replacingOccurrences(
                of: #"(?is)<title\b[^>]*>.*?</title>"#,
                with: "\n",
                options: .regularExpression
            )

        if options.removesRubyAnnotations {
            withoutNoise = withoutNoise.replacingOccurrences(
                of: #"(?is)<(?:rt|rp)\b[^>]*>.*?</(?:rt|rp)>"#,
                with: "",
                options: .regularExpression
            )
        }

        if options.removesHeadingTags {
            withoutNoise = withoutNoise.replacingOccurrences(
                of: #"(?is)<h([1-6])\b[^>]*>.*?</h\1>"#,
                with: "\n",
                options: .regularExpression
            )
        }

        let markedLinks = markedHTMLLinks(in: withoutNoise)
        let blockTagPattern = options.removesHeadingTags
            ? #"(?i)</?(?:p|div|section|article|header|footer|blockquote|ul|ol|li|tr|table)\b[^>]*>"#
            : #"(?i)</?(?:p|div|section|article|header|footer|blockquote|ul|ol|li|h[1-6]|tr|table)\b[^>]*>"#
        let blockReplacement = options.adaptsSpecialStyle ? "\n" : " "

        let withLineBreaks = markedLinks.html
            .replacingOccurrences(
                of: #"(?i)<br\s*/?>"#,
                with: "\n",
                options: .regularExpression
            )
            .replacingOccurrences(
                of: blockTagPattern,
                with: blockReplacement,
                options: .regularExpression
            )
        let stripped = withLineBreaks.replacingOccurrences(
            of: #"(?is)<[^>]+>"#,
            with: "",
            options: .regularExpression
        )
        let normalized = removeEmptyLines(in: collapseHorizontalWhitespace(in: decodeEntities(stripped)))
        return unmarkedHTMLLinks(in: normalized, hrefs: markedLinks.hrefs)
    }

    private func containsHTML(_ text: String) -> Bool {
        text.range(
            of: #"(?is)</?[a-z][a-z0-9:-]*(?:\s[^>]*)?/?>"#,
            options: .regularExpression
        ) != nil
    }

    private func decodeEntities(_ text: String) -> String {
        var decoded = text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&ensp;", with: " ")
            .replacingOccurrences(of: "&emsp;", with: " ")
            .replacingOccurrences(of: "&thinsp;", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&ldquo;", with: "“")
            .replacingOccurrences(of: "&rdquo;", with: "”")
            .replacingOccurrences(of: "&lsquo;", with: "‘")
            .replacingOccurrences(of: "&rsquo;", with: "’")
            .replacingOccurrences(of: "&mdash;", with: "—")
            .replacingOccurrences(of: "&hellip;", with: "…")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")

        decoded = replaceNumericEntities(in: decoded, pattern: #"&#(\d+);"#, radix: 10)
        decoded = replaceNumericEntities(in: decoded, pattern: #"&#x([0-9a-fA-F]+);"#, radix: 16)
        return decoded
    }

    private func markedHTMLLinks(in html: String) -> (html: String, hrefs: [String]) {
        guard let regex = try? NSRegularExpression(pattern: #"(?is)<a\b([^>]*)>(.*?)</a>"#) else {
            return (html, [])
        }
        let matches = regex.matches(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html))
        guard !matches.isEmpty else {
            return (html, [])
        }

        var hrefs = [String]()
        var replacements: [(range: Range<String.Index>, replacement: String)] = []
        for match in matches {
            guard
                let fullRange = Range(match.range(at: 0), in: html),
                let attributesRange = Range(match.range(at: 1), in: html),
                let innerRange = Range(match.range(at: 2), in: html)
            else {
                continue
            }
            let attributes = String(html[attributesRange])
            guard let href = hrefAttribute(in: attributes), !href.isEmpty else {
                continue
            }
            let id = hrefs.count
            hrefs.append(href)
            let innerHTML = String(html[innerRange])
            replacements.append((
                range: fullRange,
                replacement: "\(Self.linkStartMarkerPrefix)\(id)\(Self.linkStartMarkerSuffix)\(innerHTML)\(Self.linkEndMarkerPrefix)\(id)\(Self.linkEndMarkerSuffix)"
            ))
        }

        guard !replacements.isEmpty else {
            return (html, [])
        }

        var output = html
        for replacement in replacements.reversed() {
            output.replaceSubrange(replacement.range, with: replacement.replacement)
        }
        return (output, hrefs)
    }

    private func hrefAttribute(in attributes: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: #"(?is)\bhref\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'<>`]+))"#
        ) else {
            return nil
        }
        guard let match = regex.firstMatch(
            in: attributes,
            range: NSRange(attributes.startIndex..<attributes.endIndex, in: attributes)
        ) else {
            return nil
        }
        for group in 1...3 {
            if let range = Range(match.range(at: group), in: attributes) {
                return String(attributes[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    private func unmarkedHTMLLinks(in markedText: String, hrefs: [String]) -> ReaderNormalizedText {
        guard !hrefs.isEmpty else {
            return ReaderNormalizedText(text: markedText, links: [])
        }

        var output = ""
        var outputCount = 0
        var index = markedText.startIndex
        var openOffsets = [Int: Int]()
        var links = [ReaderTextLink]()

        while index < markedText.endIndex {
            if let marker = linkMarker(at: index, in: markedText, prefix: Self.linkStartMarkerPrefix, suffix: Self.linkStartMarkerSuffix) {
                openOffsets[marker.id] = outputCount
                index = marker.endIndex
                continue
            }
            if let marker = linkMarker(at: index, in: markedText, prefix: Self.linkEndMarkerPrefix, suffix: Self.linkEndMarkerSuffix) {
                if
                    let startOffset = openOffsets[marker.id],
                    hrefs.indices.contains(marker.id)
                {
                    let length = outputCount - startOffset
                    if length > 0 {
                        links.append(ReaderTextLink(
                            text: substring(output, from: startOffset, to: outputCount),
                            url: hrefs[marker.id],
                            characterOffset: startOffset,
                            length: length
                        ))
                    }
                }
                openOffsets[marker.id] = nil
                index = marker.endIndex
                continue
            }

            output.append(markedText[index])
            outputCount += 1
            index = markedText.index(after: index)
        }

        return ReaderNormalizedText(text: output, links: links.sorted { $0.characterOffset < $1.characterOffset })
    }

    private func linkMarker(
        at index: String.Index,
        in text: String,
        prefix: String,
        suffix: String
    ) -> (id: Int, endIndex: String.Index)? {
        guard text[index...].hasPrefix(prefix) else {
            return nil
        }
        let idStart = text.index(index, offsetBy: prefix.count)
        guard let suffixRange = text[idStart...].range(of: suffix) else {
            return nil
        }
        let idText = String(text[idStart..<suffixRange.lowerBound])
        guard let id = Int(idText) else {
            return nil
        }
        return (id, suffixRange.upperBound)
    }

    private func replaceNumericEntities(in text: String, pattern: String, radix: Int) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return text
        }
        var output = text
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text))
        for match in matches.reversed() {
            guard
                let fullRange = Range(match.range(at: 0), in: output),
                let codeRange = Range(match.range(at: 1), in: output),
                let scalarValue = UInt32(output[codeRange], radix: radix),
                let scalar = UnicodeScalar(scalarValue)
            else {
                continue
            }
            output.replaceSubrange(fullRange, with: String(Character(scalar)))
        }
        return output
    }

    private func collapseHorizontalWhitespace(in text: String) -> String {
        text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in
                String(line)
                    .replacingOccurrences(of: #"[ \t\f\u{00A0}]+"#, with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespaces)
            }
            .joined(separator: "\n")
    }

    private func removeEmptyLines(in text: String) -> String {
        text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n")
    }

    private func substring(_ text: String, from start: Int, to end: Int) -> String {
        let lowerBound = text.index(text.startIndex, offsetBy: min(max(start, 0), text.count))
        let upperBound = text.index(text.startIndex, offsetBy: min(max(end, start), text.count))
        return String(text[lowerBound..<upperBound])
    }

    private static let linkStartMarkerPrefix = "\u{E000}"
    private static let linkStartMarkerSuffix = "\u{E001}"
    private static let linkEndMarkerPrefix = "\u{E002}"
    private static let linkEndMarkerSuffix = "\u{E003}"
}

private extension Array {
    func chunked(size: Int) -> [[Element]] {
        guard size > 0 else {
            return [self]
        }
        var result = [[Element]]()
        var index = 0
        while index < count {
            let end = Swift.min(index + size, count)
            result.append(Array(self[index..<end]))
            index = end
        }
        return result
    }
}

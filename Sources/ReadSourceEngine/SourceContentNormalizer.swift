import Foundation
import ReadCompatibility

public struct SourceBookInfo: Codable, Equatable, Sendable {
    public var name: String?
    public var author: String?
    public var kind: String?
    public var coverURL: String?
    public var intro: String?
    public var wordCount: String?
    public var latestChapterTitle: String?
    public var tocURL: String?
    public var updateTime: String?
    public var sourceName: String?
    public var variable: JSONValue?

    public init(
        name: String? = nil,
        author: String? = nil,
        kind: String? = nil,
        coverURL: String? = nil,
        intro: String? = nil,
        wordCount: String? = nil,
        latestChapterTitle: String? = nil,
        tocURL: String? = nil,
        updateTime: String? = nil,
        sourceName: String? = nil,
        variable: JSONValue? = nil
    ) {
        self.name = name
        self.author = author
        self.kind = kind
        self.coverURL = coverURL
        self.intro = intro
        self.wordCount = wordCount
        self.latestChapterTitle = latestChapterTitle
        self.tocURL = tocURL
        self.updateTime = updateTime
        self.sourceName = sourceName
        self.variable = variable
    }
}

public struct SourceChapter: Codable, Equatable, Sendable {
    public var title: String
    public var url: String?
    public var order: Int
    public var isVolume: Bool
    public var isVIP: Bool
    public var isPay: Bool
    public var tag: String?
    public var wordCount: String?
    public var variable: JSONValue?
    public var imageURL: String?
    public var baseURL: String?

    private enum CodingKeys: String, CodingKey {
        case title
        case url
        case baseURL
        case baseUrl
        case order
        case isVolume
        case isVIP
        case isVip
        case isPay
        case tag
        case wordCount
        case variable
        case imageURL
        case imageUrl
        case imgUrl
    }

    public init(
        title: String,
        url: String? = nil,
        order: Int,
        isVolume: Bool = false,
        isVIP: Bool = false,
        isPay: Bool = false,
        tag: String? = nil,
        wordCount: String? = nil,
        variable: JSONValue? = nil,
        imageURL: String? = nil,
        baseURL: String? = nil
    ) {
        self.title = title
        self.url = url
        self.order = order
        self.isVolume = isVolume
        self.isVIP = isVIP
        self.isPay = isPay
        self.tag = tag
        self.wordCount = wordCount
        self.variable = variable
        self.imageURL = imageURL
        self.baseURL = baseURL
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.title = try container.decode(String.self, forKey: .title)
        self.url = try container.decodeIfPresent(String.self, forKey: .url)
        self.baseURL = try container.decodeIfPresent(String.self, forKey: .baseURL)
            ?? container.decodeIfPresent(String.self, forKey: .baseUrl)
        self.order = try container.decode(Int.self, forKey: .order)
        self.isVolume = try container.decodeIfPresent(Bool.self, forKey: .isVolume) ?? false
        self.isVIP = try container.decodeIfPresent(Bool.self, forKey: .isVIP)
            ?? (try container.decodeIfPresent(Bool.self, forKey: .isVip) ?? false)
        self.isPay = try container.decodeIfPresent(Bool.self, forKey: .isPay) ?? false
        self.tag = try container.decodeIfPresent(String.self, forKey: .tag)
        self.wordCount = try container.decodeIfPresent(String.self, forKey: .wordCount)
        self.variable = try container.decodeIfPresent(JSONValue.self, forKey: .variable)
        if let imageURL = try container.decodeIfPresent(String.self, forKey: .imageURL) {
            self.imageURL = imageURL
        } else if let imageURL = try container.decodeIfPresent(String.self, forKey: .imageUrl) {
            self.imageURL = imageURL
        } else {
            self.imageURL = try container.decodeIfPresent(String.self, forKey: .imgUrl)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(url, forKey: .url)
        try container.encodeIfPresent(baseURL, forKey: .baseUrl)
        try container.encode(order, forKey: .order)
        try container.encode(isVolume, forKey: .isVolume)
        try container.encode(isVIP, forKey: .isVIP)
        try container.encode(isPay, forKey: .isPay)
        try container.encodeIfPresent(tag, forKey: .tag)
        try container.encodeIfPresent(wordCount, forKey: .wordCount)
        try container.encodeIfPresent(variable, forKey: .variable)
        try container.encodeIfPresent(imageURL, forKey: .imgUrl)
    }
}

public struct SourceChapterListPage: Codable, Equatable, Sendable {
    public var chapters: [SourceChapter]
    public var nextPageURL: String?

    public init(chapters: [SourceChapter], nextPageURL: String? = nil) {
        self.chapters = chapters
        self.nextPageURL = nextPageURL
    }

    public static func merged(_ pages: [SourceChapterListPage], reverse: Bool = false) -> [SourceChapter] {
        let chapters = pages.flatMap(\.chapters)
        let ordered = reverse ? Array(chapters.reversed()) : chapters
        return ordered.enumerated().map { index, chapter in
            SourceChapter(
                title: chapter.title,
                url: chapter.url,
                order: index,
                isVolume: chapter.isVolume,
                isVIP: chapter.isVIP,
                isPay: chapter.isPay,
                tag: chapter.tag,
                wordCount: chapter.wordCount,
                variable: chapter.variable,
                imageURL: chapter.imageURL,
                baseURL: chapter.baseURL
            )
        }
    }
}

public struct SourceChapterContent: Codable, Equatable, Sendable {
    public var text: String
    public var nextPageURL: String?
    public var imageURLs: [String]
    public var imageClickURLs: [String]

    public init(
        text: String,
        nextPageURL: String? = nil,
        imageURLs: [String] = [],
        imageClickURLs: [String] = []
    ) {
        let extracted = SourceHTMLImageExtractor().extract(from: text)
        self.text = extracted.text
        self.nextPageURL = nextPageURL
        let combined = Self.combinedImages(
            extractedImages: extracted.images,
            imageURLs: imageURLs,
            imageClickURLs: imageClickURLs
        )
        self.imageURLs = combined.urls
        self.imageClickURLs = combined.clickURLs
    }

    private enum CodingKeys: String, CodingKey {
        case text
        case nextPageURL
        case imageURLs
        case imageClickURLs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            text: try container.decodeIfPresent(String.self, forKey: .text) ?? "",
            nextPageURL: try container.decodeIfPresent(String.self, forKey: .nextPageURL),
            imageURLs: try container.decodeIfPresent([String].self, forKey: .imageURLs) ?? [],
            imageClickURLs: try container.decodeIfPresent([String].self, forKey: .imageClickURLs) ?? []
        )
    }

    public var kind: SourceChapterContentKind {
        let hasText = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasImages = !imageURLs.isEmpty
        switch (hasText, hasImages) {
        case (true, true):
            return .mixed
        case (true, false):
            return .text
        case (false, true):
            return .image
        case (false, false):
            return .empty
        }
    }

    public var alignedImageClickURLs: [String] {
        guard !imageURLs.isEmpty else {
            return []
        }
        return imageURLs.indices.map { index in
            imageClickURLs.indices.contains(index) ? imageClickURLs[index] : ""
        }
    }

    public var imageChapter: SourceImageChapter? {
        guard !imageURLs.isEmpty else {
            return nil
        }
        let alignedClickURLs = alignedImageClickURLs
        return SourceImageChapter(
            pages: imageURLs.enumerated().map { index, url in
                let clickURL = alignedClickURLs[index].trimmingCharacters(in: .whitespacesAndNewlines)
                return SourceImagePage(
                    index: index,
                    url: url,
                    clickURL: clickURL.isEmpty ? nil : clickURL
                )
            },
            nextPageURL: nextPageURL,
            contentKind: kind
        )
    }

    public static func merged(
        _ pages: [SourceChapterContent],
        unresolvedNextPageURL: String? = nil,
        separator: String = "\n"
    ) -> SourceChapterContent {
        SourceChapterContent(
            text: pages
                .map(\.text)
                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .joined(separator: separator),
            nextPageURL: unresolvedNextPageURL,
            imageURLs: pages.flatMap(\.imageURLs),
            imageClickURLs: pages.flatMap(\.alignedImageClickURLs)
        )
    }

    private static func combinedImages(
        extractedImages: [SourceHTMLImage],
        imageURLs: [String],
        imageClickURLs: [String]
    ) -> (urls: [String], clickURLs: [String]) {
        var urls = [String]()
        var clickURLs = [String]()
        var seen = Set<String>()

        func append(url rawURL: String, clickURL rawClickURL: String?) {
            let url = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !url.isEmpty, !seen.contains(url) else {
                return
            }
            seen.insert(url)
            urls.append(url)
            clickURLs.append(rawClickURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
        }

        for image in extractedImages {
            append(url: image.url, clickURL: image.clickURL)
        }
        for index in imageURLs.indices {
            append(
                url: imageURLs[index],
                clickURL: imageClickURLs.indices.contains(index) ? imageClickURLs[index] : nil
            )
        }
        return (urls, clickURLs)
    }
}

public struct SourceHTMLImage: Equatable, Sendable {
    public var url: String
    public var clickURL: String?

    public init(url: String, clickURL: String? = nil) {
        self.url = url
        self.clickURL = clickURL
    }
}

public struct SourceHTMLImageExtraction: Equatable, Sendable {
    public var text: String
    public var images: [SourceHTMLImage]

    public init(text: String, images: [SourceHTMLImage]) {
        self.text = text
        self.images = images
    }
}

public struct SourceHTMLImageExtractor: Sendable {
    public init() {}

    public func extract(from text: String) -> SourceHTMLImageExtraction {
        guard let regex = try? NSRegularExpression(pattern: #"(?is)<img\b[^>]*>"#) else {
            return SourceHTMLImageExtraction(text: text, images: [])
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = regex.matches(in: text, range: range)
        guard !matches.isEmpty else {
            return SourceHTMLImageExtraction(text: text, images: [])
        }

        var images = [SourceHTMLImage]()
        var output = text
        for match in matches.reversed() {
            guard let tagRange = Range(match.range, in: output) else {
                continue
            }
            let tag = String(output[tagRange])
            if let image = image(from: tag) {
                images.insert(image, at: 0)
            }
            output.replaceSubrange(tagRange, with: "\n")
        }
        return SourceHTMLImageExtraction(text: output, images: images)
    }

    private func image(from tag: String) -> SourceHTMLImage? {
        let attributes = attributes(from: tag)
        guard let rawURL = firstAttribute(["src", "data-src", "data-original", "data-url"], in: attributes) else {
            return nil
        }
        let url = decodeEntities(rawURL).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else {
            return nil
        }
        let clickURL = firstAttribute(["click", "data-click", "href", "data-href"], in: attributes)
            .map(decodeEntities)
            ?? androidURLParameter(named: "click", in: url)
        return SourceHTMLImage(url: url, clickURL: clickURL)
    }

    private func attributes(from tag: String) -> [String: String] {
        guard let regex = try? NSRegularExpression(
            pattern: #"([A-Za-z_:][-A-Za-z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#
        ) else {
            return [:]
        }
        let range = NSRange(tag.startIndex..<tag.endIndex, in: tag)
        let matches = regex.matches(in: tag, range: range)
        var attributes = [String: String]()
        for match in matches {
            guard let keyRange = Range(match.range(at: 1), in: tag) else {
                continue
            }
            let valueRange = (2...4)
                .compactMap { Range(match.range(at: $0), in: tag) }
                .first
            guard let valueRange else {
                continue
            }
            attributes[String(tag[keyRange]).lowercased()] = String(tag[valueRange])
        }
        return attributes
    }

    private func firstAttribute(_ keys: [String], in attributes: [String: String]) -> String? {
        for key in keys {
            if let value = attributes[key.lowercased()]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty {
                return value
            }
        }
        return nil
    }

    private func androidURLParameter(named name: String, in value: String) -> String? {
        guard let json = androidURLParameterJSON(in: value),
              let object = try? RoundTrip.decodeObject(Data(json.utf8)),
              let text = object[name]?.textValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            return nil
        }
        return text
    }

    private func androidURLParameterJSON(in value: String) -> String? {
        var index = value.startIndex
        while index < value.endIndex {
            defer {
                index = value.index(after: index)
            }
            guard value[index] == "," else {
                continue
            }
            var next = value.index(after: index)
            while next < value.endIndex, value[next].isWhitespace {
                next = value.index(after: next)
            }
            if next < value.endIndex, value[next] == "{" {
                return String(value[next...])
            }
        }
        return nil
    }

    private func decodeEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}

public enum SourceChapterContentKind: String, Codable, Equatable, Sendable {
    case text
    case image
    case mixed
    case empty
}

public struct SourceImagePage: Codable, Equatable, Sendable {
    public var index: Int
    public var url: String
    public var clickURL: String?

    public init(index: Int, url: String, clickURL: String? = nil) {
        self.index = index
        self.url = url
        self.clickURL = clickURL
    }
}

public struct SourceImageChapter: Codable, Equatable, Sendable {
    public var pages: [SourceImagePage]
    public var nextPageURL: String?
    public var contentKind: SourceChapterContentKind

    public init(
        pages: [SourceImagePage],
        nextPageURL: String? = nil,
        contentKind: SourceChapterContentKind
    ) {
        self.pages = pages
        self.nextPageURL = nextPageURL
        self.contentKind = contentKind
    }
}

public struct SourceReadingLoadResult: Codable, Equatable, Sendable {
    public var bookInfo: SourceBookInfo
    public var chapters: [SourceChapter]
    public var selectedChapter: SourceChapter?
    public var content: SourceChapterContent?

    public init(
        bookInfo: SourceBookInfo,
        chapters: [SourceChapter],
        selectedChapter: SourceChapter? = nil,
        content: SourceChapterContent? = nil
    ) {
        self.bookInfo = bookInfo
        self.chapters = chapters
        self.selectedChapter = selectedChapter
        self.content = content
    }
}

public struct SourceTextSanitizer: Sendable {
    public init() {}

    public func sanitizeChapterText(_ text: String) -> String {
        let unified = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let decoded = decodeEntities(unified)
        guard containsHTML(decoded) else {
            return decoded
        }

        let withoutNoise = decoded
            .replacingOccurrences(of: #"(?is)<!--.*?-->"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?is)<script\b[^>]*>.*?</script>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?is)<style\b[^>]*>.*?</style>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?is)<head\b[^>]*>.*?</head>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?is)<title\b[^>]*>.*?</title>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?is)<(?:iframe|noscript)\b[^>]*>.*?</(?:iframe|noscript)>"#, with: "\n", options: .regularExpression)

        let withParagraphBreaks = withoutNoise
            .replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(
                of: #"(?i)</?(?:address|article|aside|blockquote|dd|div|dl|dt|figcaption|figure|footer|form|h[1-6]|header|hr|li|main|nav|ol|p|pre|section|table|tbody|td|tfoot|th|thead|tr|ul)\b[^>]*>"#,
                with: "\n",
                options: .regularExpression
            )

        let stripped = withParagraphBreaks
            .replacingOccurrences(of: #"(?is)<[^>]+>"#, with: "", options: .regularExpression)
        return removeEmptyLines(in: collapseHorizontalWhitespace(in: decodeEntities(stripped)))
    }

    public func sanitizeBookIntro(_ text: String) -> String? {
        let unified = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let decoded = decodeEntities(unified)
        let stripped: String
        if containsHTML(decoded) {
            let withoutNoise = decoded
                .replacingOccurrences(of: #"(?is)<!--.*?-->"#, with: "\n", options: .regularExpression)
                .replacingOccurrences(of: #"(?is)<script\b[^>]*>.*?</script>"#, with: "\n", options: .regularExpression)
                .replacingOccurrences(of: #"(?is)<style\b[^>]*>.*?</style>"#, with: "\n", options: .regularExpression)
                .replacingOccurrences(of: #"(?is)<head\b[^>]*>.*?</head>"#, with: "\n", options: .regularExpression)
                .replacingOccurrences(of: #"(?is)<title\b[^>]*>.*?</title>"#, with: "\n", options: .regularExpression)
                .replacingOccurrences(of: #"(?is)<(?:iframe|noscript)\b[^>]*>.*?</(?:iframe|noscript)>"#, with: "\n", options: .regularExpression)
                .replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
                .replacingOccurrences(
                    of: #"(?i)</?(?:address|article|aside|blockquote|dd|div|dl|dt|figcaption|figure|footer|form|h[1-6]|header|hr|li|main|nav|ol|p|pre|section|table|tbody|td|tfoot|th|thead|tr|ul)\b[^>]*>"#,
                    with: "\n",
                    options: .regularExpression
                )
            stripped = withoutNoise.replacingOccurrences(of: #"(?is)<[^>]+>"#, with: "", options: .regularExpression)
        } else {
            stripped = decoded
        }
        let cleaned = removeEmptyLines(in: collapseHorizontalWhitespace(in: decodeEntities(stripped)))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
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
            .replacingOccurrences(of: "&thinsp;", with: "")
            .replacingOccurrences(of: "&zwnj;", with: "")
            .replacingOccurrences(of: "&zwj;", with: "")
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
                    .replacingOccurrences(of: #"[\p{Zs}\t\f]+"#, with: " ", options: .regularExpression)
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
}

public struct SourceContentNormalizer: Sendable {
    private let listEvaluator: SourceListRuleEvaluator
    private let evaluator: RuleEvaluator
    private let textSanitizer: SourceTextSanitizer

    public init(ajaxHandler: JavaScriptAjaxHandler? = nil) {
        self.listEvaluator = SourceListRuleEvaluator(ajaxHandler: ajaxHandler)
        self.evaluator = RuleEvaluator(ajaxHandler: ajaxHandler)
        self.textSanitizer = SourceTextSanitizer()
    }

    public func bookInfo(
        source: BookSourceEnvelope,
        response: JSONValue,
        context: RuleContext = RuleContext()
    ) throws -> SourceBookInfo {
        guard let rules = source.raw["ruleBookInfo"]?.objectValue else {
            throw SourceRuleError.missingRule("ruleBookInfo")
        }

        let initialVariables = context.storedVariables
        let coverURL = try readFirst(fields: ["coverUrl", "coverURL", "cover"], from: response, rules: rules, context: context)
        let tocURL = try readFirst(fields: ["tocUrl", "tocURL", "chapterListUrl"], from: response, rules: rules, context: context)
        let baseURL = context.get("url")
        return SourceBookInfo(
            name: try readFirst(
                fields: ["name", "bookName", "title"],
                from: response,
                rules: rules,
                context: context
            ),
            author: try readFirst(fields: ["author"], from: response, rules: rules, context: context),
            kind: try readFirst(fields: ["kind", "category"], from: response, rules: rules, context: context),
            coverURL: SourceURLResolver.resolve(coverURL, bases: [baseURL, source.sourceURL]),
            intro: try readFirst(fields: ["intro", "description"], from: response, rules: rules, context: context)
                .flatMap { textSanitizer.sanitizeBookIntro($0) },
            wordCount: SourceWordCountFormatter.androidFormatted(try readFirst(
                fields: ["wordCount", "wordCountText", "words"],
                from: response,
                rules: rules,
                context: context
            )),
            latestChapterTitle: try readFirst(
                fields: ["latestChapterTitle", "latestChapter", "lastChapter"],
                from: response,
                rules: rules,
                context: context
            ),
            tocURL: SourceURLResolver.resolve(tocURL, bases: [baseURL, source.sourceURL]),
            updateTime: try readFirst(fields: ["updateTime", "lastUpdateTime"], from: response, rules: rules, context: context),
            sourceName: source.name,
            variable: Self.newVariableValue(initial: initialVariables, current: context.storedVariables)
        )
    }

    private static func newVariableValue(initial: [String: String], current: [String: String]) -> JSONValue? {
        let delta = current.filter { key, value in
            initial[key] != value
        }
        guard !delta.isEmpty else {
            return nil
        }
        return .object(delta.mapValues(JSONValue.string))
    }

    public func chapters(
        source: BookSourceEnvelope,
        response: JSONValue,
        context: RuleContext = RuleContext()
    ) throws -> [SourceChapter] {
        try chapterPage(source: source, response: response, context: context).chapters
    }

    public func chapterPage(
        source: BookSourceEnvelope,
        response: JSONValue,
        context: RuleContext = RuleContext()
    ) throws -> SourceChapterListPage {
        guard let rules = source.raw["ruleToc"]?.objectValue else {
            throw SourceRuleError.missingRule("ruleToc")
        }
        guard let listRule = rules["chapterList"]?.stringValue else {
            throw SourceRuleError.missingRule("ruleToc.chapterList")
        }
        let items = try listEvaluator.values(in: response, rule: listRule, context: context)
        let chapters: [SourceChapter] = try items.enumerated().compactMap { index, item in
            let title = try readFirst(
                fields: ["chapterName", "name", "title", "text"],
                from: item,
                rules: rules,
                context: context
            ) ?? directFirst(fields: ["chapterName", "chapterTitle", "name", "title", "text"], from: item)
            guard let title else {
                return nil
            }
            let rawURL = try readFirst(
                fields: ["chapterUrl", "chapterURL", "url", "href"],
                from: item,
                rules: rules,
                context: context
            ) ?? directFirst(fields: ["chapterUrl", "chapterURL", "url", "href"], from: item)
            let isVolume = try readBool(fields: ["isVolume", "volume"], from: item, rules: rules, context: context)
            let info = try readFirst(
                fields: ["updateTime", "chapterInfo", "info", "tag"],
                from: item,
                rules: rules,
                context: context
            ) ?? directFirst(fields: ["updateTime", "chapterInfo", "info", "tag"], from: item)
            let parsedInfo = chapterInfo(from: info, parsesWordCount: !isVolume)
            return SourceChapter(
                title: title,
                url: resolvedChapterURL(rawURL, source: source, context: context, title: title, order: index, isVolume: isVolume),
                order: index,
                isVolume: isVolume,
                isVIP: try readBool(fields: ["isVip", "isVIP", "vip"], from: item, rules: rules, context: context),
                isPay: try readBool(fields: ["isPay", "pay"], from: item, rules: rules, context: context),
                tag: parsedInfo.tag,
                wordCount: parsedInfo.wordCount,
                variable: try readJSONValue(
                    fields: ["variable", "chapterVariable", "variables"],
                    from: item,
                    rules: rules,
                    context: context
                ),
                imageURL: try readFirst(
                    fields: ["imgUrl", "imageUrl", "imageURL", "coverUrl"],
                    from: item,
                    rules: rules,
                    context: context
                ) ?? directFirst(fields: ["imgUrl", "imageUrl", "imageURL", "coverUrl"], from: item),
                baseURL: chapterBaseURL(source: source, context: context)
            )
        }
        let nextPageURL = try readFirst(
            fields: ["nextTocUrl", "nextTocURL", "nextChapterListUrl", "nextUrl", "nextPage"],
            from: response,
            rules: rules,
            context: context
        )
        return SourceChapterListPage(
            chapters: chapters,
            nextPageURL: SourceURLResolver.resolve(nextPageURL, bases: [context.get("tocUrl"), context.get("bookUrl"), source.sourceURL])
        )
    }

    private func resolvedChapterURL(
        _ rawURL: String?,
        source: BookSourceEnvelope,
        context: RuleContext,
        title: String,
        order: Int,
        isVolume: Bool
    ) -> String? {
        let bases = chapterURLBases(source: source, context: context, rawURL: rawURL)
        if let resolved = SourceURLResolver.resolve(rawURL, bases: bases),
           !resolved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return resolved
        }
        if isVolume {
            return "\(title)\(order)"
        }
        return bases.compactMap { SourceURLResolver.resolve($0, bases: []) }.first
    }

    private func chapterURLBases(
        source: BookSourceEnvelope,
        context: RuleContext,
        rawURL: String? = nil
    ) -> [String?] {
        let responseBases: [String?] = usesResponseURLBase(for: rawURL) ? [
            context.get("chapterBaseUrl"),
            context.get("chapterBaseURL"),
            context.get("redirectUrl"),
            context.get("redirectURL")
        ] : []
        return responseBases + [
            context.get("baseUrl"),
            context.get("tocUrl"),
            context.get("bookUrl"),
            source.sourceURL
        ]
    }

    private func usesResponseURLBase(for rawURL: String?) -> Bool {
        guard let rawURL = trimmedNonEmpty(rawURL) else {
            return false
        }
        if rawURL.hasPrefix("/") || rawURL.hasPrefix("./") || rawURL.hasPrefix("../")
            || rawURL.hasPrefix("?") || rawURL.hasPrefix("#") {
            return true
        }
        if rawURL.contains("/") {
            return true
        }
        let path = rawURL.split(whereSeparator: { "?#".contains($0) }).first.map(String.init) ?? rawURL
        return path.range(of: #"\.[A-Za-z0-9]{1,8}$"#, options: .regularExpression) != nil
    }

    private func chapterBaseURL(source: BookSourceEnvelope, context: RuleContext) -> String? {
        [
            context.get("chapterBaseUrl"),
            context.get("chapterBaseURL"),
            context.get("redirectUrl"),
            context.get("redirectURL")
        ]
        .compactMap { trimmedNonEmpty($0) }
        .first
            ?? chapterURLBases(source: source, context: context)
            .compactMap { trimmedNonEmpty(SourceURLResolver.resolve($0, bases: [])) }
            .first
    }

    private func trimmedNonEmpty(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }

    private func readBool(
        fields: [String],
        from root: JSONValue,
        rules: [String: JSONValue],
        context: RuleContext
    ) throws -> Bool {
        let value = try readFirst(fields: fields, from: root, rules: rules, context: context)
            ?? directFirst(fields: fields, from: root)
        return androidTruthy(value)
    }

    private func readJSONValue(
        fields: [String],
        from root: JSONValue,
        rules: [String: JSONValue],
        context: RuleContext
    ) throws -> JSONValue? {
        for field in fields {
            if rules[field]?.stringValue != nil,
               let value = try readFirst(fields: [field], from: root, rules: rules, context: context) {
                return .string(value)
            }
            if let value = directValue(field: field, from: root) {
                return value
            }
        }
        return nil
    }

    private func androidTruthy(_ value: String?) -> Bool {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              trimmed.lowercased() != "null" else {
            return false
        }
        return trimmed.range(of: #"^(?:false|no|not|0|0\.0)$"#, options: [.regularExpression, .caseInsensitive]) == nil
    }

    private func chapterInfo(from info: String?, parsesWordCount: Bool) -> (tag: String?, wordCount: String?) {
        guard let info = info?.trimmingCharacters(in: .whitespacesAndNewlines), !info.isEmpty else {
            return (nil, nil)
        }
        guard parsesWordCount else {
            return (info, nil)
        }
        guard let regex = try? NSRegularExpression(pattern: #"(?:\A|(?:章节)?字数[：:、]?|\s+)([0-9万千百\.]{1,8}字)"#),
              let match = regex.firstMatch(in: info, range: NSRange(info.startIndex..<info.endIndex, in: info)),
              let wordRange = Range(match.range(at: 1), in: info),
              let fullRange = Range(match.range(at: 0), in: info) else {
            return (info, nil)
        }
        var tag = info
        tag.removeSubrange(fullRange)
        let trimmedTag = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        return (
            trimmedTag.isEmpty ? nil : trimmedTag,
            String(info[wordRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    public func content(
        source: BookSourceEnvelope,
        response: JSONValue,
        context: RuleContext = RuleContext()
    ) throws -> SourceChapterContent {
        guard let rules = source.raw["ruleContent"]?.objectValue else {
            throw SourceRuleError.missingRule("ruleContent")
        }

        let textParts = try readStrings(
            fields: ["content", "text"],
            from: response,
            rules: rules,
            context: context
        )
        let imageURLs = try readStrings(
            fields: ["image", "imageUrl", "imageUrls", "images"],
            from: response,
            rules: rules,
            context: context
        )
        let imageClickURLs = try readStrings(
            fields: ["imageClick", "imageClickUrl", "imageClickUrls", "click", "clickUrl", "clickUrls"],
            from: response,
            rules: rules,
            context: context
        )

        let nextPageURL = try readFirst(fields: ["nextContentUrl", "nextUrl", "nextPage"], from: response, rules: rules, context: context)
        let chapterURL = context.get("chapterUrl")
        let rawText = textParts.joined(separator: "\n")
        let extractedHTMLImages = SourceHTMLImageExtractor().extract(from: rawText)
        let extractedImageURLs = extractedHTMLImages.images.map(\.url)
        let extractedImageClickURLs = extractedHTMLImages.images.map { $0.clickURL ?? "" }
        return SourceChapterContent(
            text: textSanitizer.sanitizeChapterText(extractedHTMLImages.text),
            nextPageURL: SourceURLResolver.resolve(nextPageURL, bases: [chapterURL, source.sourceURL]),
            imageURLs: (extractedImageURLs + imageURLs)
                .map { SourceURLResolver.resolveString($0, bases: [chapterURL, source.sourceURL]) },
            imageClickURLs: (extractedImageClickURLs + imageClickURLs)
                .map { SourceURLResolver.resolveString($0, bases: [chapterURL, source.sourceURL]) }
        )
    }

    private func readFirst(
        fields: [String],
        from root: JSONValue,
        rules: [String: JSONValue],
        context: RuleContext
    ) throws -> String? {
        try readStrings(fields: fields, from: root, rules: rules, context: context).first
    }

    private func readStrings(
        fields: [String],
        from root: JSONValue,
        rules: [String: JSONValue],
        context: RuleContext
    ) throws -> [String] {
        for field in fields {
            guard let rule = rules[field]?.stringValue else {
                continue
            }
            if let values = DirectRuleFieldReader.strings(rule: rule, acceptedFields: fields, root: root) {
                if !values.isEmpty {
                    return values
                }
                continue
            }
            if let values = directSelectorOutputStrings(rule: rule, acceptedFields: fields, root: root),
               !values.isEmpty {
                return values
            }
            let values = try evaluator.strings(in: root, rule: rule, context: context)
            if !values.isEmpty {
                return values
            }
        }
        return []
    }

    private func directSelectorOutputStrings(rule: String, acceptedFields: [String], root: JSONValue) -> [String]? {
        guard let object = root.objectValue,
              let key = selectorOutputField(in: rule),
              acceptedFields.contains(key) || object[key] != nil,
              let value = object[key]
        else {
            return nil
        }
        return directStringValues(from: value)
    }

    private func selectorOutputField(in rule: String) -> String? {
        let trimmed = rule.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let atIndex = trimmed.lastIndex(of: "@") else {
            return nil
        }
        let key = trimmed[trimmed.index(after: atIndex)...]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.range(of: #"^[A-Za-z_][A-Za-z0-9_:-]*$"#, options: .regularExpression) != nil else {
            return nil
        }
        return key
    }

    private func directStringValues(from value: JSONValue) -> [String] {
        switch value {
        case .array(let values):
            return values.flatMap(directStringValues(from:))
        case .object:
            guard let data = try? RoundTrip.encodeValue(value),
                  let encoded = String(data: data, encoding: .utf8) else {
                return []
            }
            return [encoded]
        case .null:
            return []
        case .string, .number, .bool:
            guard let text = value.textValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else {
                return []
            }
            return [text]
        }
    }

    private func directFirst(fields: [String], from root: JSONValue) -> String? {
        guard let object = root.objectValue else {
            return nil
        }
        for field in fields {
            guard let value = object[field]?.textValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty
            else {
                continue
            }
            return value
        }
        return nil
    }

    private func directValue(field: String, from root: JSONValue) -> JSONValue? {
        guard let object = root.objectValue else {
            return nil
        }
        guard let value = object[field], value != .null else {
            return nil
        }
        if let text = value.textValue?.trimmingCharacters(in: .whitespacesAndNewlines), text.isEmpty {
            return nil
        }
        return value
    }
}

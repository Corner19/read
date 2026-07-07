import Foundation
import ReadCompatibility

public struct SourceRequest: Codable, Equatable, Sendable {
    public var method: String
    public var url: String
    public var headers: [String: String]
    public var body: String?
    public var charset: String
    public var bodyJavaScript: String?

    public init(
        method: String,
        url: String,
        headers: [String: String] = [:],
        body: String? = nil,
        charset: String = "utf-8",
        bodyJavaScript: String? = nil
    ) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
        self.charset = charset
        self.bodyJavaScript = bodyJavaScript
    }
}

public enum SourceRequestError: Error, Equatable, Sendable {
    case missingURL(String)
}

public enum SourceRequestPurpose: String, Codable, Equatable, Sendable {
    case search
    case explore
    case bookInfo
    case toc
    case content
    case ajax

    var urlKeys: [String] {
        switch self {
        case .search:
            return ["searchUrl"]
        case .explore:
            return ["exploreUrl"]
        case .bookInfo:
            return ["bookInfoUrl", "bookUrl", "detailUrl"]
        case .toc:
            return ["tocUrl", "chapterListUrl"]
        case .content:
            return ["contentUrl", "chapterUrl"]
        case .ajax:
            return []
        }
    }

    var methodKeys: [String] {
        switch self {
        case .search:
            return ["searchMethod", "method"]
        case .explore:
            return ["exploreMethod", "method"]
        case .bookInfo:
            return ["bookInfoMethod", "bookMethod", "detailMethod", "method"]
        case .toc:
            return ["tocMethod", "chapterListMethod", "method"]
        case .content:
            return ["contentMethod", "chapterMethod", "method"]
        case .ajax:
            return ["method"]
        }
    }

    var bodyKeys: [String] {
        switch self {
        case .search:
            return ["searchBody", "body"]
        case .explore:
            return ["exploreBody", "body"]
        case .bookInfo:
            return ["bookInfoBody", "bookBody", "detailBody", "body"]
        case .toc:
            return ["tocBody", "chapterListBody", "body"]
        case .content:
            return ["contentBody", "chapterBody", "body"]
        case .ajax:
            return ["body"]
        }
    }

    var headerKeys: [String] {
        switch self {
        case .search:
            return ["searchHeader", "searchHeaders"]
        case .explore:
            return ["exploreHeader", "exploreHeaders"]
        case .bookInfo:
            return ["bookInfoHeader", "bookInfoHeaders", "bookHeader", "bookHeaders", "detailHeader", "detailHeaders"]
        case .toc:
            return ["tocHeader", "tocHeaders", "chapterListHeader", "chapterListHeaders"]
        case .content:
            return ["contentHeader", "contentHeaders", "chapterHeader", "chapterHeaders"]
        case .ajax:
            return []
        }
    }

    var charsetKeys: [String] {
        switch self {
        case .search:
            return ["searchCharset", "searchEncoding", "charset", "encoding"]
        case .explore:
            return ["exploreCharset", "exploreEncoding", "charset", "encoding"]
        case .bookInfo:
            return ["bookInfoCharset", "bookInfoEncoding", "bookCharset", "bookEncoding", "detailCharset", "detailEncoding", "charset", "encoding"]
        case .toc:
            return ["tocCharset", "tocEncoding", "chapterListCharset", "chapterListEncoding", "charset", "encoding"]
        case .content:
            return ["contentCharset", "contentEncoding", "chapterCharset", "chapterEncoding", "charset", "encoding"]
        case .ajax:
            return ["charset", "encoding"]
        }
    }

    var contentTypeKeys: [String] {
        switch self {
        case .search:
            return ["searchContentType", "searchContent-type", "search_content_type", "contentType", "content-type", "content_type"]
        case .explore:
            return ["exploreContentType", "exploreContent-type", "explore_content_type", "contentType", "content-type", "content_type"]
        case .bookInfo:
            return [
                "bookInfoContentType", "bookInfoContent-type", "book_info_content_type",
                "bookContentType", "bookContent-type", "book_content_type",
                "detailContentType", "detailContent-type", "detail_content_type",
                "contentType", "content-type", "content_type"
            ]
        case .toc:
            return [
                "tocContentType", "tocContent-type", "toc_content_type",
                "chapterListContentType", "chapterListContent-type", "chapter_list_content_type",
                "contentType", "content-type", "content_type"
            ]
        case .content:
            return [
                "contentContentType", "contentContent-type", "content_content_type",
                "chapterContentType", "chapterContent-type", "chapter_content_type",
                "contentType", "content-type", "content_type"
            ]
        case .ajax:
            return ["contentType", "content-type", "content_type"]
        }
    }

    var bodyJavaScriptKeys: [String] {
        switch self {
        case .search:
            return ["searchBodyJs", "searchBodyJS", "searchBodyJavaScript", "bodyJs", "bodyJS", "bodyJavaScript"]
        case .explore:
            return ["exploreBodyJs", "exploreBodyJS", "exploreBodyJavaScript", "bodyJs", "bodyJS", "bodyJavaScript"]
        case .bookInfo:
            return [
                "bookInfoBodyJs", "bookInfoBodyJS", "bookInfoBodyJavaScript",
                "bookBodyJs", "bookBodyJS", "bookBodyJavaScript",
                "detailBodyJs", "detailBodyJS", "detailBodyJavaScript",
                "bodyJs", "bodyJS", "bodyJavaScript"
            ]
        case .toc:
            return [
                "tocBodyJs", "tocBodyJS", "tocBodyJavaScript",
                "chapterListBodyJs", "chapterListBodyJS", "chapterListBodyJavaScript",
                "bodyJs", "bodyJS", "bodyJavaScript"
            ]
        case .content:
            return [
                "contentBodyJs", "contentBodyJS", "contentBodyJavaScript",
                "chapterBodyJs", "chapterBodyJS", "chapterBodyJavaScript",
                "bodyJs", "bodyJS", "bodyJavaScript"
            ]
        case .ajax:
            return ["bodyJs", "bodyJS", "bodyJavaScript"]
        }
    }
}

public struct SourceRequestBuilder: Sendable {
    private let javaScriptSandbox = JavaScriptRuleSandbox()

    public init() {}

    public func searchRequest(
        source: BookSourceEnvelope,
        keyword: String,
        page: Int = 1
    ) throws -> SourceRequest {
        guard let template = source.raw["searchUrl"]?.stringValue else {
            throw SourceRequestError.missingURL("searchUrl")
        }
        let context = RuleContext(
            variables: encodedVariableAliases(
                value: keyword,
                rawKeys: ["key", "keyword", "query", "text", "word"],
                encodedKeys: [
                    "encodedKey",
                    "keyEncoded",
                    "encodedKeyword",
                    "keywordEncoded",
                    "encodedQuery",
                    "queryEncoded",
                    "encodedText",
                    "textEncoded",
                    "encodedWord",
                    "wordEncoded",
                    "urlEncodedKey",
                    "urlEncodedKeyword",
                    "urlEncodedQuery",
                    "urlEncodedText",
                    "urlEncodedWord"
                ]
            ),
            page: page
        )
        return try request(
            source: source,
            purpose: .search,
            rawURLTemplate: template,
            context: context
        )
    }

    public func exploreRequest(
        source: BookSourceEnvelope,
        explore: String = "",
        page: Int = 1
    ) throws -> SourceRequest {
        let context = RuleContext(
            variables: encodedVariableAliases(
                value: explore,
                rawKeys: ["explore"],
                encodedKeys: ["encodedExplore", "exploreEncoded", "urlEncodedExplore"]
            ),
            page: page
        )
        return try request(
            source: source,
            purpose: .explore,
            fallbackURLTemplate: nil,
            context: context
        )
    }

    public func bookInfoRequest(
        source: BookSourceEnvelope,
        bookURL: String,
        page: Int = 1
    ) throws -> SourceRequest {
        let context = RuleContext(
            variables: encodedVariableAliases(
                value: bookURL,
                rawKeys: ["bookUrl", "bookURL", "url"],
                encodedKeys: ["encodedBookUrl", "bookUrlEncoded", "urlEncodedBookUrl", "encodedURL", "urlEncoded"]
            ),
            page: page
        )
        return try request(
            source: source,
            purpose: .bookInfo,
            fallbackURLTemplate: bookURL,
            context: context
        )
    }

    public func tocRequest(
        source: BookSourceEnvelope,
        bookURL: String,
        tocURL: String? = nil,
        page: Int = 1
    ) throws -> SourceRequest {
        let trimmedTOCURL = tocURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let explicitTOCURL = trimmedTOCURL.isEmpty ? nil : trimmedTOCURL
        let fallbackURL = explicitTOCURL ?? bookURL
        var variables = encodedVariableAliases(
            value: bookURL,
            rawKeys: ["bookUrl", "bookURL"],
            encodedKeys: ["encodedBookUrl", "bookUrlEncoded", "urlEncodedBookUrl"]
        )
        variables.merge(
            encodedVariableAliases(
                value: fallbackURL,
                rawKeys: ["tocUrl", "tocURL", "url"],
                encodedKeys: ["encodedTocUrl", "tocUrlEncoded", "urlEncodedTocUrl", "encodedURL", "urlEncoded"]
            )
        ) { _, override in override }
        let context = RuleContext(variables: variables, page: page)
        if let explicitTOCURL {
            return try request(
                source: source,
                purpose: .toc,
                rawURLTemplate: explicitTOCURL,
                context: context
            )
        }
        return try request(
            source: source,
            purpose: .toc,
            fallbackURLTemplate: fallbackURL,
            context: context
        )
    }

    public func contentRequest(
        source: BookSourceEnvelope,
        chapterURL: String,
        page: Int = 1
    ) throws -> SourceRequest {
        let context = RuleContext(
            variables: encodedVariableAliases(
                value: chapterURL,
                rawKeys: ["chapterUrl", "chapterURL", "contentUrl", "contentURL", "url"],
                encodedKeys: [
                    "encodedChapterUrl",
                    "chapterUrlEncoded",
                    "urlEncodedChapterUrl",
                    "encodedContentUrl",
                    "contentUrlEncoded",
                    "urlEncodedContentUrl",
                    "encodedURL",
                    "urlEncoded"
                ]
            ),
            page: page
        )
        return try request(
            source: source,
            purpose: .content,
            fallbackURLTemplate: chapterURL,
            context: context
        )
    }

    public func templateRequest(
        rawURLTemplate: String,
        method: String? = nil,
        body: String? = nil,
        header: JSONValue? = nil,
        charset: String? = nil,
        variables: [String: String] = [:],
        page: Int = 1
    ) -> SourceRequest {
        var raw: [String: JSONValue] = [
            "searchUrl": .string(rawURLTemplate)
        ]
        if let method {
            raw["searchMethod"] = .string(method)
        }
        if let body {
            raw["searchBody"] = .string(body)
        }
        if let header {
            raw["header"] = header
        }
        if let charset {
            raw["charset"] = .string(charset)
        }
        return (try? request(
            source: BookSourceEnvelope(raw: raw),
            purpose: .search,
            rawURLTemplate: rawURLTemplate,
            context: RuleContext(variables: variables, page: page)
        )) ?? SourceRequest(
            method: method?.uppercased() ?? "GET",
            url: SourceURLResolver.resolveString(
                RuleTemplate.render(rawURLTemplate, context: RuleContext(variables: variables, page: page)),
                bases: []
            ),
            body: body,
            charset: charset ?? "utf-8"
        )
    }

    public func ajaxRequest(
        source: BookSourceEnvelope,
        rawURLTemplate: String,
        context: RuleContext = RuleContext()
    ) throws -> SourceRequest {
        try request(source: source, purpose: .ajax, rawURLTemplate: rawURLTemplate, context: context)
    }

    private func encodedVariableAliases(
        value: String,
        rawKeys: [String],
        encodedKeys: [String]
    ) -> [String: String] {
        let encoded = percentEncoded(value)
        var variables = [String: String]()
        for key in rawKeys {
            variables[key] = value
        }
        for key in encodedKeys {
            variables[key] = encoded
        }
        return variables
    }

    private func percentEncoded(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: ":#[]@!$&'()*+,;=/% ?")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private func request(
        source: BookSourceEnvelope,
        purpose: SourceRequestPurpose,
        fallbackURLTemplate: String?,
        context: RuleContext
    ) throws -> SourceRequest {
        guard let rawURLTemplate = firstString(source.raw, keys: purpose.urlKeys) ?? fallbackURLTemplate else {
            throw SourceRequestError.missingURL(purpose.urlKeys.joined(separator: "|"))
        }
        return try request(source: source, purpose: purpose, rawURLTemplate: rawURLTemplate, context: context)
    }

    private func request(
        source: BookSourceEnvelope,
        purpose: SourceRequestPurpose,
        rawURLTemplate: String,
        context: RuleContext
    ) throws -> SourceRequest {
        let preparedTemplate = try prepareURLTemplate(rawURLTemplate, source: source, context: context)
        let inlineTemplate = InlineRequestTemplate(rawValue: preparedTemplate)
        let method = firstString(source.raw, keys: purpose.phaseMethodKeys)?.uppercased()
            ?? inlineTemplate.method?.uppercased()
            ?? firstString(source.raw, keys: ["method"])?.uppercased()
            ?? "GET"
        let bodyTemplate = firstBodyTemplate(source.raw, keys: purpose.phaseBodyKeys)
            ?? inlineTemplate.body
            ?? firstBodyTemplate(source.raw, keys: ["body"])
        let body = bodyTemplate.map {
            RuleTemplate.render($0, context: context)
        }
        let charset = firstString(source.raw, keys: purpose.phaseCharsetKeys)
            ?? inlineTemplate.charset
            ?? firstString(source.raw, keys: ["charset", "encoding"])
            ?? "utf-8"
        var headers = parseHeaders(source.raw, purpose: purpose, inlineTemplate: inlineTemplate, context: context)
        let contentType = firstString(source.raw, keys: purpose.phaseContentTypeKeys)
            ?? inlineTemplate.contentType
            ?? firstString(source.raw, keys: ["contentType", "content-type", "content_type"])
        if let contentType {
            headers["Content-Type"] = contentTypeHeader(contentType, charset: charset)
        }
        let bodyJavaScript = firstString(source.raw, keys: purpose.phaseBodyJavaScriptKeys)
            ?? inlineTemplate.bodyJavaScript
            ?? firstString(source.raw, keys: ["bodyJs", "bodyJS", "bodyJavaScript"])

        let renderedURL = SourceURLResolver.resolveString(
            RuleTemplate.render(inlineTemplate.urlTemplate, context: context),
            bases: [source.sourceURL]
        )
        let requestURL = try inlineTemplate.urlJavaScript.map {
            try applyInlineURLJavaScript($0, url: renderedURL, source: source, context: context)
        } ?? renderedURL

        return SourceRequest(
            method: method,
            url: requestURL,
            headers: headers,
            body: body,
            charset: charset,
            bodyJavaScript: bodyJavaScript
        )
    }

    private func prepareURLTemplate(
        _ rawURLTemplate: String,
        source: BookSourceEnvelope,
        context: RuleContext
    ) throws -> String {
        let javaScriptContext = urlJavaScriptContext(source: source, context: context)
        let evaluated: String
        if RuleExpression.detectKind(rawURLTemplate) == .javascript {
            evaluated = try javaScriptSandbox
                .strings(script: rawURLTemplate, input: .string(rawURLTemplate), context: javaScriptContext)
                .first ?? ""
        } else {
            evaluated = rawURLTemplate
        }
        return renderURLTemplateExpressions(evaluated, context: javaScriptContext)
    }

    private func urlJavaScriptContext(source: BookSourceEnvelope, context: RuleContext) -> RuleContext {
        var variables = context.variables
        variables.merge(context.storedVariables) { _, stored in stored }
        if let sourceKey = source.sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !sourceKey.isEmpty {
            for key in ["sourceKey", "sourceUrl", "sourceURL", "baseUrl"] where variables[key] == nil {
                variables[key] = sourceKey
            }
        }
        return RuleContext(variables: variables, storedVariables: context.storedVariables)
    }

    private func applyInlineURLJavaScript(
        _ script: String,
        url: String,
        source: BookSourceEnvelope,
        context: RuleContext
    ) throws -> String {
        let scriptContext = urlJavaScriptContext(source: source, context: context)
            .withRawResult(url)
        let value = try javaScriptSandbox.evaluate(
            script: script,
            input: .string(url),
            context: scriptContext
        )
        return javaScriptStringValue(value)
    }

    private func javaScriptStringValue(_ value: JSONValue) -> String {
        switch value {
        case .string(let text):
            return text
        case .number, .bool:
            return value.textValue ?? ""
        case .object, .array:
            guard let data = try? RoundTrip.encodeValue(value),
                  let text = String(data: data, encoding: .utf8) else {
                return value.textValue ?? ""
            }
            return text
        case .null:
            return ""
        }
    }

    private func renderURLTemplateExpressions(_ value: String, context: RuleContext) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"\{\{\s*([^{}]+?)\s*\}\}"#) else {
            return RuleTemplate.render(value, context: context)
        }
        var rendered = value
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        for match in regex.matches(in: value, options: [], range: range).reversed() {
            guard
                let fullRange = Range(match.range(at: 0), in: rendered),
                let expressionRange = Range(match.range(at: 1), in: value)
            else {
                continue
            }
            let expression = String(value[expressionRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !expression.hasPrefix("$") else {
                continue
            }
            let replacement = urlTemplateExpressionValue(expression, context: context)
            rendered.replaceSubrange(fullRange, with: replacement)
        }
        return RuleTemplate.render(rendered, context: context)
    }

    private func urlTemplateExpressionValue(_ expression: String, context: RuleContext) -> String {
        if let value = try? javaScriptSandbox
            .strings(script: "js:\(expression)", input: .null, context: context)
            .first {
            return value
        }
        return context.get(expression)
    }

    private func firstString(_ raw: [String: JSONValue], keys: [String]) -> String? {
        for key in keys {
            if let value = raw[key]?.stringValue {
                return value
            }
        }
        return nil
    }

    private func firstBodyTemplate(_ raw: [String: JSONValue], keys: [String]) -> String? {
        for key in keys {
            guard let value = raw[key] else {
                continue
            }
            if let string = value.stringValue {
                return string
            }
            guard let data = try? RoundTrip.encodeValue(value) else {
                continue
            }
            if let encoded = String(data: data, encoding: .utf8) {
                return encoded
            }
        }
        return nil
    }

    private func contentTypeHeader(_ contentType: String, charset: String) -> String {
        if contentType.lowercased().contains("charset=") {
            return contentType
        }
        return "\(contentType); charset=\(charset)"
    }

    private func parseHeaders(
        _ raw: [String: JSONValue],
        purpose: SourceRequestPurpose,
        inlineTemplate: InlineRequestTemplate,
        context: RuleContext
    ) -> [String: String] {
        var headers = parseHeaders(raw["header"], context: context)
        headers.merge(parseHeaders(raw["headers"], context: context)) { _, override in
            override
        }
        headers.merge(inlineTemplate.headers(context: context)) { _, inline in
            inline
        }
        for key in purpose.headerKeys {
            headers.merge(parseHeaders(raw[key], context: context)) { _, phaseSpecific in
                phaseSpecific
            }
        }
        return headers
    }

    private func parseHeaders(_ value: JSONValue?, context: RuleContext) -> [String: String] {
        guard let value else {
            return [:]
        }
        if let object = value.objectValue {
            return object.reduce(into: [String: String]()) { result, item in
                if let headerValue = item.value.textValue {
                    result[item.key] = RuleTemplate.render(headerValue, context: context)
                }
            }
        }
        if let string = value.stringValue {
            return parseHeaderString(RuleTemplate.render(string, context: context))
        }
        if let array = value.arrayValue {
            return parseHeaderArray(array, context: context)
        }
        return [:]
    }

    private func parseHeaderString(_ value: String) -> [String: String] {
        value
            .split(whereSeparator: \.isNewline)
            .reduce(into: [String: String]()) { result, line in
                let parts = line.split(separator: ":", maxSplits: 1)
                guard parts.count == 2 else {
                    return
                }
                let key = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                let value = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                if !key.isEmpty {
                    result[key] = value
                }
            }
    }

    private func parseHeaderArray(_ value: [JSONValue], context: RuleContext) -> [String: String] {
        value.reduce(into: [String: String]()) { result, item in
            if let string = item.stringValue {
                result.merge(parseHeaderString(RuleTemplate.render(string, context: context))) { _, override in
                    override
                }
                return
            }
            guard let object = item.objectValue else {
                return
            }
            let key = ["name", "key", "header", "field"]
                .lazy
                .compactMap { object[$0]?.textValue }
                .first?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let value = ["value", "val"]
                .lazy
                .compactMap { object[$0]?.textValue }
                .first
            guard let key, !key.isEmpty, let value else {
                return
            }
            result[key] = RuleTemplate.render(value, context: context)
        }
    }
}

private extension SourceRequestPurpose {
    var phaseMethodKeys: [String] {
        methodKeys.filter { $0 != "method" }
    }

    var phaseBodyKeys: [String] {
        bodyKeys.filter { $0 != "body" }
    }

    var phaseCharsetKeys: [String] {
        charsetKeys.filter { $0 != "charset" && $0 != "encoding" }
    }

    var phaseContentTypeKeys: [String] {
        contentTypeKeys.filter { $0 != "contentType" && $0 != "content-type" && $0 != "content_type" }
    }

    var phaseBodyJavaScriptKeys: [String] {
        bodyJavaScriptKeys.filter { $0 != "bodyJs" && $0 != "bodyJS" && $0 != "bodyJavaScript" }
    }
}

private struct InlineRequestTemplate: Sendable {
    var urlTemplate: String
    var options: [String: JSONValue]

    init(rawValue: String) {
        guard let parsed = Self.parse(rawValue) else {
            self.urlTemplate = rawValue
            self.options = [:]
            return
        }
        self.urlTemplate = parsed.urlTemplate
        self.options = parsed.options
    }

    var method: String? {
        options["method"]?.stringValue
    }

    var body: String? {
        guard let value = options["body"] else {
            return nil
        }
        if let string = value.stringValue {
            return string
        }
        guard let data = try? RoundTrip.encodeValue(value) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    var charset: String? {
        options["charset"]?.stringValue ?? options["encoding"]?.stringValue
    }

    var contentType: String? {
        options["contentType"]?.stringValue
            ?? options["content-type"]?.stringValue
            ?? options["content_type"]?.stringValue
    }

    var bodyJavaScript: String? {
        options["bodyJs"]?.stringValue
            ?? options["bodyJS"]?.stringValue
            ?? options["bodyJavaScript"]?.stringValue
    }

    var urlJavaScript: String? {
        options["js"]?.stringValue
            ?? options["urlJs"]?.stringValue
            ?? options["urlJS"]?.stringValue
            ?? options["urlJavaScript"]?.stringValue
    }

    func headers(context: RuleContext) -> [String: String] {
        var rendered = [String: String]()
        for value in [options["header"], options["headers"]] {
            rendered.merge(Self.parseHeaders(value, context: context)) { _, override in
                override
            }
        }
        return rendered
    }

    private static func parse(_ rawValue: String) -> (urlTemplate: String, options: [String: JSONValue])? {
        for commaIndex in rawValue.indices.reversed() where rawValue[commaIndex] == "," {
            let suffixStart = rawValue.index(after: commaIndex)
            let suffix = rawValue[suffixStart...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard suffix.first == "{" else {
                continue
            }
            guard let options = decodeOptions(String(suffix)) else {
                continue
            }
            let urlTemplate = rawValue[..<commaIndex].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !urlTemplate.isEmpty else {
                continue
            }
            return (urlTemplate, options)
        }
        return nil
    }

    private static func decodeOptions(_ value: String) -> [String: JSONValue]? {
        if let object = try? RoundTrip.decodeObject(Data(value.utf8)) {
            return object
        }
        let normalized = normalizeSingleQuotedObject(value)
        guard normalized != value else {
            return nil
        }
        return try? RoundTrip.decodeObject(Data(normalized.utf8))
    }

    private static func normalizeSingleQuotedObject(_ value: String) -> String {
        var output = ""
        var inSingleQuotedString = false
        var inDoubleQuotedString = false
        var isEscaping = false

        for character in value {
            if isEscaping {
                output.append(character)
                isEscaping = false
                continue
            }

            if character == "\\" {
                output.append(character)
                isEscaping = true
                continue
            }

            if character == "\"" && !inSingleQuotedString {
                inDoubleQuotedString.toggle()
                output.append(character)
                continue
            }

            if character == "'" && !inDoubleQuotedString {
                inSingleQuotedString.toggle()
                output.append("\"")
                continue
            }

            if character == "\"" && inSingleQuotedString {
                output.append("\\\"")
                continue
            }

            output.append(character)
        }

        return output
    }

    private static func parseHeaders(_ value: JSONValue?, context: RuleContext) -> [String: String] {
        guard let value else {
            return [:]
        }
        if let object = value.objectValue {
            return object.reduce(into: [String: String]()) { result, item in
                if let headerValue = item.value.textValue {
                    result[item.key] = RuleTemplate.render(headerValue, context: context)
                }
            }
        }
        if let string = value.stringValue {
            return parseHeaderString(RuleTemplate.render(string, context: context))
        }
        if let array = value.arrayValue {
            return array.reduce(into: [String: String]()) { result, item in
                if let string = item.stringValue {
                    result.merge(parseHeaderString(RuleTemplate.render(string, context: context))) { _, override in
                        override
                    }
                    return
                }
                guard let object = item.objectValue else {
                    return
                }
                let key = ["name", "key", "header", "field"]
                    .lazy
                    .compactMap { object[$0]?.textValue }
                    .first?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let value = ["value", "val"]
                    .lazy
                    .compactMap { object[$0]?.textValue }
                    .first
                guard let key, !key.isEmpty, let value else {
                    return
                }
                result[key] = RuleTemplate.render(value, context: context)
            }
        }
        return [:]
    }

    private static func parseHeaderString(_ value: String) -> [String: String] {
        value
            .split(whereSeparator: \.isNewline)
            .reduce(into: [String: String]()) { result, line in
                let parts = line.split(separator: ":", maxSplits: 1)
                guard parts.count == 2 else {
                    return
                }
                let key = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                let value = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                if !key.isEmpty {
                    result[key] = value
                }
            }
    }
}

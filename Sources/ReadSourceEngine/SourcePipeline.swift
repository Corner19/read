import Foundation
import ReadCompatibility

public struct SourceResponse: Equatable, Sendable {
    public var statusCode: Int
    public var headers: [String: String]
    public var body: Data
    public var charset: String

    public init(
        statusCode: Int = 200,
        headers: [String: String] = [:],
        body: Data,
        charset: String = "utf-8"
    ) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
        self.charset = charset
    }

    public init(
        statusCode: Int = 200,
        headers: [String: String] = [:],
        bodyString: String,
        charset: String = "utf-8"
    ) {
        self.init(statusCode: statusCode, headers: headers, body: Data(bodyString.utf8), charset: charset)
    }
}

private struct SourceResponsePayload: Sendable {
    var value: JSONValue
    var rawBody: String?
}

public protocol SourceTransport: Sendable {
    mutating func send(_ request: SourceRequest) throws -> SourceResponse
}

public enum SourcePipelineError: Error, Equatable, LocalizedError, Sendable {
    case httpStatus(Int)
    case decoding(String)
    case emptyContent
    case transport(String)

    public var errorDescription: String? {
        switch self {
        case .httpStatus(let statusCode):
            return "书源请求失败，HTTP 状态码：\(statusCode)"
        case .decoding(let message):
            return "书源响应解析失败：\(message)"
        case .emptyContent:
            return "书源没有返回可阅读内容。"
        case .transport(let message):
            return "书源网络请求失败：\(Self.displayTransportMessage(message))"
        }
    }

    private static func displayTransportMessage(_ message: String) -> String {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("transport:") {
            return displayTransportMessage(String(trimmed.dropFirst("transport:".count)))
        }
        if trimmed.hasPrefix("unsupportedURL:") {
            return "请求地址不受支持：\(String(trimmed.dropFirst("unsupportedURL:".count)))"
        }
        if trimmed.hasPrefix("invalidURL:") {
            return "请求地址无效：\(String(trimmed.dropFirst("invalidURL:".count)))"
        }
        if trimmed == "unsupported URL" {
            return "请求地址不受支持。"
        }
        if trimmed == "missingHTTPResponse" {
            return "没有收到 HTTP 响应。"
        }
        return trimmed
    }
}

public enum SourceFailureKind: String, Codable, Equatable, Sendable {
    case httpStatus
    case decoding
    case transport
    case unsupportedRuleSyntax
    case missingRule
    case emptyContent
    case unknown
}

public struct SourceRetryPolicy: Codable, Equatable, Sendable {
    public var maxAttempts: Int
    public var retryStatusCodes: Set<Int>
    public var retryTransportErrors: Bool

    public init(
        maxAttempts: Int = 1,
        retryStatusCodes: Set<Int> = SourceRetryPolicy.defaultRetryStatusCodes,
        retryTransportErrors: Bool = true
    ) {
        self.maxAttempts = max(1, maxAttempts)
        self.retryStatusCodes = retryStatusCodes
        self.retryTransportErrors = retryTransportErrors
    }

    public static var disabled: SourceRetryPolicy {
        SourceRetryPolicy(maxAttempts: 1)
    }

    public static var networkDefault: SourceRetryPolicy {
        SourceRetryPolicy(maxAttempts: 3)
    }

    public static var defaultRetryStatusCodes: Set<Int> {
        Set([408, 425, 429] + Array(500...599))
    }

    public func shouldRetry(statusCode: Int, attempt: Int) -> Bool {
        attempt < maxAttempts && retryStatusCodes.contains(statusCode)
    }

    public func shouldRetryTransportError(_ error: Error, attempt: Int) -> Bool {
        guard retryTransportErrors, attempt < maxAttempts else {
            return false
        }
        if case URLSessionSourceTransportError.invalidURL = error {
            return false
        }
        return true
    }
}

public enum SourceTracePhase: String, Codable, Equatable, Sendable {
    case debug
    case request
    case response
    case parse
    case error
}

public struct SourceTraceEvent: Codable, Equatable, Sendable {
    public var phase: SourceTracePhase
    public var sourceID: String
    public var message: String
    public var method: String?
    public var url: String?
    public var statusCode: Int?
    public var state: Int?
    public var elapsedMilliseconds: Int?
    public var headers: [String: String]
    public var bodyByteCount: Int?
    public var bodyPreview: String?

    public init(
        phase: SourceTracePhase,
        sourceID: String,
        message: String,
        method: String? = nil,
        url: String? = nil,
        statusCode: Int? = nil,
        state: Int? = nil,
        elapsedMilliseconds: Int? = nil,
        headers: [String: String] = [:],
        bodyByteCount: Int? = nil,
        bodyPreview: String? = nil
    ) {
        self.phase = phase
        self.sourceID = sourceID
        self.message = message
        self.method = method
        self.url = url
        self.statusCode = statusCode
        self.state = state
        self.elapsedMilliseconds = elapsedMilliseconds
        self.headers = headers
        self.bodyByteCount = bodyByteCount
        self.bodyPreview = bodyPreview
    }
}

public struct SourceTrace: Codable, Equatable, Sendable {
    public static let responseBodyPreviewCharacterLimit = 4_096

    public private(set) var events: [SourceTraceEvent]

    public init(events: [SourceTraceEvent] = []) {
        self.events = events
    }

    public mutating func recordDebug(
        sourceID: String,
        message: String,
        state: Int? = nil,
        elapsedMilliseconds: Int? = nil
    ) {
        events.append(SourceTraceEvent(
            phase: .debug,
            sourceID: sourceID,
            message: message,
            state: state,
            elapsedMilliseconds: elapsedMilliseconds
        ))
    }

    public mutating func recordRequest(_ request: SourceRequest, sourceID: String) {
        events.append(SourceTraceEvent(
            phase: .request,
            sourceID: sourceID,
            message: "request",
            method: request.method,
            url: request.url,
            headers: Self.redactedHeaders(request.headers),
            bodyByteCount: request.body.map { SourceCharset.data(from: $0, charset: request.charset).count },
            bodyPreview: Self.requestBodyPreview(from: request.body)
        ))
    }

    public mutating func recordResponse(_ response: SourceResponse, sourceID: String, state: Int? = nil) {
        events.append(SourceTraceEvent(
            phase: .response,
            sourceID: sourceID,
            message: "response",
            statusCode: response.statusCode,
            state: state,
            headers: Self.redactedHeaders(response.headers),
            bodyByteCount: response.body.count,
            bodyPreview: Self.responseBodyPreview(from: response)
        ))
    }

    public mutating func recordParse(sourceID: String, message: String) {
        events.append(SourceTraceEvent(
            phase: .parse,
            sourceID: sourceID,
            message: message
        ))
    }

    public mutating func recordError(
        sourceID: String,
        message: String,
        statusCode: Int? = nil,
        method: String? = nil,
        url: String? = nil
    ) {
        events.append(SourceTraceEvent(
            phase: .error,
            sourceID: sourceID,
            message: message,
            method: method,
            url: url,
            statusCode: statusCode
        ))
    }

    public static func redactedHeaders(_ headers: [String: String]) -> [String: String] {
        headers.reduce(into: [String: String]()) { result, item in
            result[item.key] = shouldRedactHeader(item.key) ? "<redacted>" : item.value
        }
    }

    private static func shouldRedactHeader(_ key: String) -> Bool {
        let normalized = key.lowercased()
        return normalized == "cookie"
            || normalized == "set-cookie"
            || normalized == "authorization"
            || normalized == "proxy-authorization"
            || normalized.contains("token")
            || normalized.contains("api-key")
            || normalized.contains("apikey")
    }

    private static func responseBodyPreview(from response: SourceResponse) -> String? {
        guard !response.body.isEmpty,
              let body = SourceCharset.string(from: response.body, charset: response.charset)
        else {
            return nil
        }
        return cappedBodyPreview(redactedBodyPreview(body))
    }

    private static func requestBodyPreview(from body: String?) -> String? {
        guard let body, !body.isEmpty else {
            return nil
        }
        return cappedBodyPreview(redactedBodyPreview(body))
    }

    private static func cappedBodyPreview(_ body: String) -> String {
        guard body.count > responseBodyPreviewCharacterLimit else {
            return body
        }
        return String(body.prefix(responseBodyPreviewCharacterLimit)) + "\n...<truncated>"
    }

    private static func redactedBodyPreview(_ body: String) -> String {
        if let jsonPreview = redactedJSONBodyPreview(body) {
            return jsonPreview
        }

        let sensitiveKeyPattern = #"(?i)(password|passwd|pwd|token|access_token|refresh_token|cookie|authorization|auth|session|sid)"#
        var redacted = replaceRegex(
            pattern: #""\#(sensitiveKeyPattern)"\s*:\s*"[^"]*""#,
            in: body
        ) { match in
            guard let keyRange = Range(match.range(at: 1), in: body) else {
                return "\"<redacted>\":\"<redacted>\""
            }
            return "\"\(body[keyRange])\":\"<redacted>\""
        }
        redacted = replaceRegex(
            pattern: #"(?i)(^|[&?])(\#(sensitiveKeyPattern))=([^&\s]*)"#,
            in: redacted
        ) { match in
            let separator = Range(match.range(at: 1), in: redacted).map { String(redacted[$0]) } ?? ""
            let key = Range(match.range(at: 2), in: redacted).map { String(redacted[$0]) } ?? "<redacted>"
            return "\(separator)\(key)=<redacted>"
        }
        return redacted
    }

    private static func redactedJSONBodyPreview(_ body: String) -> String? {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{") || trimmed.hasPrefix("["),
              let data = trimmed.data(using: .utf8),
              let value = try? RoundTrip.decodeValue(data),
              let encoded = try? RoundTrip.encodeValue(redactedJSONValue(value)),
              let preview = String(data: encoded, encoding: .utf8)
        else {
            return nil
        }
        return preview
    }

    private static func redactedJSONValue(_ value: JSONValue) -> JSONValue {
        switch value {
        case .object(let object):
            return .object(object.reduce(into: [String: JSONValue]()) { result, item in
                if shouldRedactBodyKey(item.key) {
                    result[item.key] = .string("<redacted>")
                } else {
                    result[item.key] = redactedJSONValue(item.value)
                }
            })
        case .array(let values):
            return .array(values.map(redactedJSONValue))
        case .null, .string, .number, .bool:
            return value
        }
    }

    private static func shouldRedactBodyKey(_ key: String) -> Bool {
        let normalized = key.lowercased()
        return normalized == "password"
            || normalized == "passwd"
            || normalized == "pwd"
            || normalized == "auth"
            || normalized == "sid"
            || normalized.contains("token")
            || normalized.contains("cookie")
            || normalized.contains("authorization")
            || normalized.contains("session")
    }

    private static func replaceRegex(
        pattern: String,
        in value: String,
        replacement: (NSTextCheckingResult) -> String
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return value
        }
        var result = value
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        for match in regex.matches(in: value, options: [], range: range).reversed() {
            guard let matchRange = Range(match.range(at: 0), in: result) else {
                continue
            }
            result.replaceSubrange(matchRange, with: replacement(match))
        }
        return result
    }
}

public struct SourceCookieStore: Equatable, Sendable {
    public private(set) var cookiesBySourceID: [String: [String: String]]

    public init(cookiesBySourceID: [String: [String: String]] = [:]) {
        self.cookiesBySourceID = cookiesBySourceID
    }

    public func cookies(for sourceID: String) -> [String: String] {
        cookiesBySourceID[sourceID] ?? [:]
    }

    public mutating func setCookie(name: String, value: String, sourceID: String) {
        guard !name.isEmpty else {
            return
        }
        cookiesBySourceID[sourceID, default: [:]][name] = value
    }

    public mutating func mergeCookies(_ cookies: [String: String], sourceID: String) {
        for (name, value) in cookies {
            setCookie(name: name, value: value, sourceID: sourceID)
        }
    }

    public mutating func removeCookies(for sourceID: String) {
        cookiesBySourceID.removeValue(forKey: sourceID)
    }

    public mutating func attachCookies(to request: SourceRequest, sourceID: String) -> SourceRequest {
        let cookies = cookies(for: sourceID)
        guard !cookies.isEmpty else {
            return request
        }

        var request = request
        request.headers["Cookie"] = cookies
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: "; ")
        return request
    }

    public mutating func storeCookies(from response: SourceResponse, sourceID: String) {
        for (header, value) in response.headers where header.lowercased() == "set-cookie" {
            guard let cookie = parseSetCookie(value) else {
                continue
            }
            cookiesBySourceID[sourceID, default: [:]][cookie.name] = cookie.value
        }
    }

    private func parseSetCookie(_ value: String) -> (name: String, value: String)? {
        guard let pair = value.split(separator: ";", maxSplits: 1).first else {
            return nil
        }
        let parts = pair.split(separator: "=", maxSplits: 1)
        guard parts.count == 2 else {
            return nil
        }
        let name = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let value = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            return nil
        }
        return (name, value)
    }
}

private final class SourceRuleAjaxRuntime<Transport: SourceTransport>: @unchecked Sendable {
    var transport: Transport
    var cookieStore: SourceCookieStore
    var trace: SourceTrace

    private let requestBuilder: SourceRequestBuilder
    private let retryPolicy: SourceRetryPolicy

    init(
        transport: Transport,
        cookieStore: SourceCookieStore,
        trace: SourceTrace,
        requestBuilder: SourceRequestBuilder,
        retryPolicy: SourceRetryPolicy
    ) {
        self.transport = transport
        self.cookieStore = cookieStore
        self.trace = trace
        self.requestBuilder = requestBuilder
        self.retryPolicy = retryPolicy
    }

    func ajaxHandler(
        source: BookSourceEnvelope,
        context: RuleContext,
        sourceID: String
    ) -> JavaScriptAjaxHandler {
        { [self] rawURL in
            ajax(rawURL: rawURL, source: source, context: context, sourceID: sourceID)
        }
    }

    private func ajax(
        rawURL: String,
        source: BookSourceEnvelope,
        context: RuleContext,
        sourceID: String
    ) -> String {
        do {
            let request = try requestBuilder.ajaxRequest(source: source, rawURLTemplate: rawURL, context: context)
            return try sendString(request, sourceID: sourceID)
        } catch {
            let message = "ajax(\(rawURL)) error\n\(error.localizedDescription)"
            trace.recordDebug(sourceID: sourceID, message: message, state: -1)
            return message
        }
    }

    private func sendString(_ request: SourceRequest, sourceID: String) throws -> String {
        let requestWithCookies = cookieStore.attachCookies(to: request, sourceID: sourceID)
        var attempt = 1

        while true {
            trace.recordRequest(requestWithCookies, sourceID: sourceID)
            let response: SourceResponse
            do {
                response = try transport.send(requestWithCookies)
            } catch {
                if retryPolicy.shouldRetryTransportError(error, attempt: attempt) {
                    trace.recordError(
                        sourceID: sourceID,
                        message: "retryTransport",
                        method: requestWithCookies.method,
                        url: requestWithCookies.url
                    )
                    attempt += 1
                    continue
                }
                let message = sourceTransportMessage(error)
                trace.recordError(
                    sourceID: sourceID,
                    message: sourceTransportTraceMessage(error),
                    method: requestWithCookies.method,
                    url: requestWithCookies.url
                )
                throw SourcePipelineError.transport(message)
            }

            trace.recordResponse(response, sourceID: sourceID)
            guard (200..<300).contains(response.statusCode) else {
                if retryPolicy.shouldRetry(statusCode: response.statusCode, attempt: attempt) {
                    trace.recordError(sourceID: sourceID, message: "retryHTTPStatus", statusCode: response.statusCode)
                    attempt += 1
                    continue
                }
                trace.recordError(sourceID: sourceID, message: "httpStatus", statusCode: response.statusCode)
                throw SourcePipelineError.httpStatus(response.statusCode)
            }
            trace.recordDebug(sourceID: sourceID, message: "≡获取成功:\(requestWithCookies.url)")
            cookieStore.storeCookies(from: response, sourceID: sourceID)
            guard let body = SourceCharset.string(from: response.body, charset: response.charset) else {
                trace.recordError(sourceID: sourceID, message: "decoding")
                throw SourcePipelineError.decoding("text")
            }
            trace.recordParse(sourceID: sourceID, message: "text")
            return body
        }
    }

}

private func sourceTransportMessage(_ error: Error) -> String {
    switch error {
    case URLSessionSourceTransportError.invalidURL(let url):
        return "invalidURL:\(url)"
    case URLSessionSourceTransportError.missingHTTPResponse:
        return "missingHTTPResponse"
    case URLSessionSourceTransportError.transport(let message):
        return message
    default:
        return String(describing: error)
    }
}

private func sourceTransportTraceMessage(_ error: Error) -> String {
    switch error {
    case URLSessionSourceTransportError.invalidURL(let url):
        return "invalidURL:\(url)"
    case URLSessionSourceTransportError.missingHTTPResponse:
        return "missingHTTPResponse"
    case URLSessionSourceTransportError.transport(let message):
        return message.hasPrefix("unsupportedURL:") ? message : "transport"
    default:
        return "transport"
    }
}

public struct SourcePipeline<Transport: SourceTransport>: Sendable {
    public var transport: Transport
    public var cookieStore: SourceCookieStore
    public var requestBuilder: SourceRequestBuilder
    public var searchNormalizer: SourceSearchNormalizer
    public var exploreNormalizer: SourceExploreNormalizer
    public var contentNormalizer: SourceContentNormalizer
    public var trace: SourceTrace
    public var retryPolicy: SourceRetryPolicy

    public init(
        transport: Transport,
        cookieStore: SourceCookieStore = SourceCookieStore(),
        requestBuilder: SourceRequestBuilder = SourceRequestBuilder(),
        searchNormalizer: SourceSearchNormalizer = SourceSearchNormalizer(),
        exploreNormalizer: SourceExploreNormalizer = SourceExploreNormalizer(),
        contentNormalizer: SourceContentNormalizer = SourceContentNormalizer(),
        trace: SourceTrace = SourceTrace(),
        retryPolicy: SourceRetryPolicy = .disabled
    ) {
        self.transport = transport
        self.cookieStore = cookieStore
        self.requestBuilder = requestBuilder
        self.searchNormalizer = searchNormalizer
        self.exploreNormalizer = exploreNormalizer
        self.contentNormalizer = contentNormalizer
        self.trace = trace
        self.retryPolicy = retryPolicy
    }

    public mutating func search(
        source: BookSourceEnvelope,
        keyword: String,
        page: Int = 1,
        storedVariables: [String: String] = [:]
    ) throws -> [SourceSearchResult] {
        let sourceID = sourceID(for: source)
        trace.recordDebug(sourceID: sourceID, message: "⇒开始搜索关键字:\(keyword)")
        trace.recordDebug(sourceID: sourceID, message: "︾开始解析搜索页")
        let context = RuleContext(variables: [
            "key": keyword,
            "keyword": keyword
        ], page: page, storedVariables: storedVariables)
        do {
            let request = try requestBuilder.searchRequest(source: source, keyword: keyword, page: page)
            let payload = try responsePayload(source: source, request: request, traceState: 10)
            trace.recordDebug(sourceID: sourceID, message: "┌获取书籍列表")
            let results = try withRuleAjax(
                source: source,
                context: context.withRawResult(payload.rawBody),
                requestURL: request.url
            ) { context, ajaxHandler in
                try SourceSearchNormalizer(ajaxHandler: ajaxHandler)
                    .results(source: source, response: payload.value, context: context)
            }
            recordSearchDebugSummary(results, sourceID: sourceID)
            trace.recordDebug(sourceID: sourceID, message: "︽搜索页解析完成")
            return results
        } catch {
            trace.recordDebug(sourceID: sourceID, message: debugErrorMessage(error), state: -1)
            throw error
        }
    }

    public mutating func bookInfo(
        source: BookSourceEnvelope,
        request: SourceRequest,
        context: RuleContext = RuleContext()
    ) throws -> SourceBookInfo {
        let sourceID = sourceID(for: source)
        trace.recordDebug(sourceID: sourceID, message: "︾开始解析详情页")
        do {
            let payload = try responsePayload(source: source, request: request, traceState: 20)
            let info = try withRuleAjax(
                source: source,
                context: context.withRawResult(payload.rawBody),
                requestURL: request.url
            ) { context, ajaxHandler in
                try SourceContentNormalizer(ajaxHandler: ajaxHandler)
                    .bookInfo(source: source, response: payload.value, context: context)
            }
            recordBookInfoDebugSummary(info, sourceID: sourceID)
            trace.recordDebug(sourceID: sourceID, message: "︽详情页解析完成")
            return info
        } catch {
            trace.recordDebug(sourceID: sourceID, message: debugErrorMessage(error), state: -1)
            throw error
        }
    }

    public mutating func bookInfo(
        source: BookSourceEnvelope,
        bookURL: String,
        page: Int = 1,
        storedVariables: [String: String] = [:]
    ) throws -> SourceBookInfo {
        trace.recordDebug(sourceID: sourceID(for: source), message: "⇒开始访问详情页:\(bookURL)")
        let request = try requestBuilder.bookInfoRequest(source: source, bookURL: bookURL, page: page)
        return try bookInfo(
            source: source,
            request: request,
            context: detailContext(bookURL: bookURL, page: page, storedVariables: storedVariables)
        )
    }

    public mutating func bookInfo(
        source: BookSourceEnvelope,
        bookURL: String,
        body: String,
        responseURL: String? = nil,
        page: Int = 1,
        storedVariables: [String: String] = [:]
    ) throws -> SourceBookInfo {
        let sourceID = sourceID(for: source)
        let requestURL = responseURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? responseURL!
            : bookURL
        trace.recordDebug(sourceID: sourceID, message: "︾开始解析详情页")
        do {
            let payload = try cachedResponsePayload(
                body: body,
                sourceID: sourceID,
                url: requestURL,
                traceState: 20
            )
            let info = try withRuleAjax(
                source: source,
                context: detailContext(bookURL: bookURL, page: page, storedVariables: storedVariables)
                    .withRawResult(payload.rawBody),
                requestURL: requestURL
            ) { context, ajaxHandler in
                try SourceContentNormalizer(ajaxHandler: ajaxHandler)
                    .bookInfo(source: source, response: payload.value, context: context)
            }
            recordBookInfoDebugSummary(info, sourceID: sourceID)
            trace.recordDebug(sourceID: sourceID, message: "︽详情页解析完成")
            return info
        } catch {
            trace.recordDebug(sourceID: sourceID, message: debugErrorMessage(error), state: -1)
            throw error
        }
    }

    public mutating func chapters(
        source: BookSourceEnvelope,
        request: SourceRequest,
        context: RuleContext = RuleContext()
    ) throws -> [SourceChapter] {
        try chapterPage(source: source, request: request, context: context).chapters
    }

    public mutating func chapterPage(
        source: BookSourceEnvelope,
        request: SourceRequest,
        context: RuleContext = RuleContext()
    ) throws -> SourceChapterListPage {
        let sourceID = sourceID(for: source)
        trace.recordDebug(sourceID: sourceID, message: "︾开始解析目录页")
        do {
            let payload = try responsePayload(source: source, request: request, traceState: 30)
            let responseContext = chapterResponseContext(
                context.withRawResult(payload.rawBody),
                responseURL: request.url
            )
            let page = try withRuleAjax(
                source: source,
                context: responseContext,
                requestURL: request.url
            ) { context, ajaxHandler in
                try SourceContentNormalizer(ajaxHandler: ajaxHandler)
                    .chapterPage(source: source, response: payload.value, context: context)
            }
            recordChapterDebugSummary(page, sourceID: sourceID)
            trace.recordDebug(sourceID: sourceID, message: "︽目录页解析完成")
            return page
        } catch {
            trace.recordDebug(sourceID: sourceID, message: debugErrorMessage(error), state: -1)
            throw error
        }
    }

    public mutating func chapters(
        source: BookSourceEnvelope,
        bookURL: String,
        tocURL: String? = nil,
        page: Int = 1,
        storedVariables: [String: String] = [:]
    ) throws -> [SourceChapter] {
        let request = try requestBuilder.tocRequest(source: source, bookURL: bookURL, tocURL: tocURL, page: page)
        return try chapters(
            source: source,
            request: request,
            context: tocContext(bookURL: bookURL, tocURL: tocURL ?? bookURL, page: page, storedVariables: storedVariables)
        )
    }

    public mutating func chapters(
        source: BookSourceEnvelope,
        bookURL: String,
        tocURL: String? = nil,
        body: String,
        page: Int = 1,
        storedVariables: [String: String] = [:]
    ) throws -> [SourceChapter] {
        try chapterPage(
            source: source,
            bookURL: bookURL,
            tocURL: tocURL,
            body: body,
            page: page,
            storedVariables: storedVariables
        ).chapters
    }

    public mutating func chapterPage(
        source: BookSourceEnvelope,
        bookURL: String,
        tocURL: String? = nil,
        body: String,
        page: Int = 1,
        storedVariables: [String: String] = [:]
    ) throws -> SourceChapterListPage {
        let sourceID = sourceID(for: source)
        let requestURL = tocURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? tocURL!
            : bookURL
        trace.recordDebug(sourceID: sourceID, message: "︾开始解析目录页")
        do {
            let payload = try cachedResponsePayload(
                body: body,
                sourceID: sourceID,
                url: requestURL,
                traceState: 30
            )
            let responseContext = chapterResponseContext(
                tocContext(bookURL: bookURL, tocURL: requestURL, page: page, storedVariables: storedVariables)
                    .withRawResult(payload.rawBody),
                responseURL: requestURL
            )
            let page = try withRuleAjax(
                source: source,
                context: responseContext,
                requestURL: requestURL
            ) { context, ajaxHandler in
                try SourceContentNormalizer(ajaxHandler: ajaxHandler)
                    .chapterPage(source: source, response: payload.value, context: context)
            }
            recordChapterDebugSummary(page, sourceID: sourceID)
            trace.recordDebug(sourceID: sourceID, message: "︽目录页解析完成")
            return page
        } catch {
            trace.recordDebug(sourceID: sourceID, message: debugErrorMessage(error), state: -1)
            throw error
        }
    }

    public mutating func chapterPages(
        source: BookSourceEnvelope,
        bookURL: String,
        tocURL: String? = nil,
        maxPages: Int = 5,
        reverse: Bool = false,
        storedVariables: [String: String] = [:],
        runsPreUpdateJs: Bool = false
    ) throws -> [SourceChapter] {
        guard maxPages > 0 else {
            return []
        }

        let effectiveStoredVariables = try runsPreUpdateJs
            ? storedVariablesAfterPreUpdateJs(
                source: source,
                bookURL: bookURL,
                tocURL: tocURL,
                storedVariables: storedVariables
            )
            : storedVariables
        var pages = [SourceChapterListPage]()
        var visited = Set<String>()
        var currentURL = tocURL ?? bookURL

        for page in 1...maxPages {
            guard !visited.contains(currentURL) else {
                break
            }
            visited.insert(currentURL)

            let pageResult: SourceChapterListPage
            if page == 1 {
                let request = try requestBuilder.tocRequest(
                    source: source,
                    bookURL: bookURL,
                    tocURL: tocURL,
                    page: page
                )
                pageResult = try chapterPage(
                    source: source,
                    request: request,
                    context: tocContext(bookURL: bookURL, tocURL: currentURL, page: page, storedVariables: effectiveStoredVariables)
                )
            } else {
                pageResult = try chapterPage(
                    source: source,
                    request: SourceRequest(method: "GET", url: currentURL),
                    context: tocContext(bookURL: bookURL, tocURL: currentURL, page: page, storedVariables: effectiveStoredVariables)
                )
            }

            pages.append(pageResult)
            guard let nextURL = pageResult.nextPageURL, !visited.contains(nextURL) else {
                break
            }
            currentURL = nextURL
        }

        return SourceChapterListPage.merged(pages, reverse: reverse)
    }

    private mutating func storedVariablesAfterPreUpdateJs(
        source: BookSourceEnvelope,
        bookURL: String,
        tocURL: String?,
        storedVariables: [String: String]
    ) throws -> [String: String] {
        guard let script = source.raw["ruleToc"]?.objectValue?["preUpdateJs"]?.stringValue?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !script.isEmpty else {
            return storedVariables
        }
        let sourceID = sourceID(for: source)
        let requestURL = tocURL ?? bookURL
        let context = tocContext(bookURL: bookURL, tocURL: requestURL, page: 1, storedVariables: storedVariables)
        trace.recordDebug(sourceID: sourceID, message: "⇒执行preUpdateJs")
        do {
            let updatedStoredVariables = try withRuleAjax(
                source: source,
                context: context,
                requestURL: requestURL
            ) { context, ajaxHandler -> [String: String] in
                _ = try JavaScriptRuleSandbox().evaluate(
                    script: script,
                    input: .null,
                    context: context,
                    ajaxHandler: ajaxHandler
                )
                return context.storedVariables
            }
            let changedCount = updatedStoredVariables.filter { key, value in
                storedVariables[key] != value
            }.count
            trace.recordDebug(sourceID: sourceID, message: "◇preUpdateJs变量:\(changedCount)")
            return updatedStoredVariables
        } catch {
            trace.recordDebug(sourceID: sourceID, message: debugErrorMessage(error), state: -1)
            throw error
        }
    }

    public mutating func content(
        source: BookSourceEnvelope,
        request: SourceRequest,
        context: RuleContext = RuleContext(),
        chapterTitle: String? = nil
    ) throws -> SourceChapterContent {
        let sourceID = sourceID(for: source)
        trace.recordDebug(sourceID: sourceID, message: "︾开始解析正文页")
        do {
            let payload = try responsePayload(source: source, request: request, traceState: 40)
            let content = try withRuleAjax(
                source: source,
                context: context.withRawResult(payload.rawBody),
                requestURL: request.url
            ) { context, ajaxHandler in
                try SourceContentNormalizer(ajaxHandler: ajaxHandler)
                    .content(source: source, response: payload.value, context: context)
            }
            recordContentDebugSummary(content, sourceID: sourceID, chapterTitle: chapterTitle)
            trace.recordDebug(sourceID: sourceID, message: "︽正文页解析完成", state: 1000)
            return content
        } catch {
            trace.recordDebug(sourceID: sourceID, message: debugErrorMessage(error), state: -1)
            throw error
        }
    }

    public mutating func content(
        source: BookSourceEnvelope,
        chapterURL: String,
        page: Int = 1,
        storedVariables: [String: String] = [:],
        chapterTitle: String? = nil,
        chapter: SourceChapter? = nil,
        nextChapterURL: String? = nil
    ) throws -> SourceChapterContent {
        if Self.usesChapterURLAsContentFallback(source) {
            let sourceID = sourceID(for: source)
            trace.recordDebug(sourceID: sourceID, message: "⇒正文规则为空,使用章节链接:\(chapterURL)")
            let content = SourceChapterContent(text: chapterURL)
            recordContentDebugSummary(content, sourceID: sourceID, chapterTitle: chapter?.title ?? chapterTitle)
            trace.recordDebug(sourceID: sourceID, message: "︽正文页解析完成", state: 1000)
            return content
        }
        let request = try requestBuilder.contentRequest(source: source, chapterURL: chapterURL, page: page)
        return try content(
            source: source,
            request: request,
            context: contentContext(
                chapterURL: chapterURL,
                page: page,
                storedVariables: storedVariables,
                chapterTitle: chapter?.title ?? chapterTitle,
                chapterVariable: chapter?.variable,
                chapter: chapter,
                nextChapterURL: nextChapterURL
            ),
            chapterTitle: chapter?.title ?? chapterTitle
        )
    }

    public mutating func validatedContent(
        source: BookSourceEnvelope,
        chapterURL: String,
        page: Int = 1,
        storedVariables: [String: String] = [:],
        chapterTitle: String? = nil,
        chapter: SourceChapter? = nil
    ) throws -> SourceChapterContent {
        let content = try self.content(
            source: source,
            chapterURL: chapterURL,
            page: page,
            storedVariables: storedVariables,
            chapterTitle: chapterTitle,
            chapter: chapter
        )
        guard content.kind != .empty else {
            trace.recordError(sourceID: sourceID(for: source), message: "emptyContent")
            throw SourcePipelineError.emptyContent
        }
        return content
    }

    public mutating func contentPages(
        source: BookSourceEnvelope,
        chapterURL: String,
        maxPages: Int = 5,
        storedVariables: [String: String] = [:],
        chapterTitle: String? = nil,
        chapter: SourceChapter? = nil
    ) throws -> SourceChapterContent {
        guard maxPages > 0 else {
            return SourceChapterContent(text: "")
        }

        var pages = [SourceChapterContent]()
        var visited = Set<String>()
        var currentURL: String? = chapterURL
        var unresolvedNextPageURL: String?

        for page in 1...maxPages {
            guard let url = currentURL, !visited.contains(url) else {
                unresolvedNextPageURL = nil
                break
            }
            visited.insert(url)

            let content: SourceChapterContent
            if page == 1 {
                content = try self.content(
                    source: source,
                    chapterURL: url,
                    page: page,
                    storedVariables: storedVariables,
                    chapterTitle: chapterTitle,
                    chapter: chapter
                )
            } else {
                content = try self.content(
                    source: source,
                    request: SourceRequest(method: "GET", url: url),
                    context: contentContext(
                        chapterURL: url,
                        page: page,
                        storedVariables: storedVariables,
                        chapterTitle: chapter?.title ?? chapterTitle,
                        chapterVariable: chapter?.variable,
                        chapter: chapter
                    ),
                    chapterTitle: chapter?.title ?? chapterTitle
                )
            }

            pages.append(content)
            unresolvedNextPageURL = content.nextPageURL
            guard let nextURL = content.nextPageURL, !visited.contains(nextURL) else {
                unresolvedNextPageURL = nil
                break
            }
            currentURL = nextURL
        }

        return SourceChapterContent.merged(pages, unresolvedNextPageURL: unresolvedNextPageURL)
    }

    public mutating func readingLoad(
        source: BookSourceEnvelope,
        bookURL: String,
        chapterURL: String? = nil,
        detailPage: Int = 1,
        tocPage: Int = 1,
        contentPage: Int = 1,
        storedVariables: [String: String] = [:]
    ) throws -> SourceReadingLoadResult {
        let info = (try? bookInfo(source: source, bookURL: bookURL, page: detailPage, storedVariables: storedVariables))
            ?? SourceBookInfo(sourceName: source.name)
        let tocURL = SourceURLResolver.resolve(info.tocURL, bases: [bookURL, source.sourceURL])
        let chapters = try chapters(source: source, bookURL: bookURL, tocURL: tocURL, page: tocPage, storedVariables: storedVariables)
        let selectedChapter = selectedChapter(from: chapters, chapterURL: chapterURL)
        let nextChapterURL = nextChapterURL(after: selectedChapter, in: chapters)
        let chapterContent = try selectedChapter?.url.map {
            try content(
                source: source,
                chapterURL: $0,
                page: contentPage,
                storedVariables: storedVariables,
                chapterTitle: selectedChapter?.title,
                chapter: selectedChapter,
                nextChapterURL: nextChapterURL
            )
        }

        return SourceReadingLoadResult(
            bookInfo: info,
            chapters: chapters,
            selectedChapter: selectedChapter,
            content: chapterContent
        )
    }

    public mutating func exploreValue(
        source: BookSourceEnvelope,
        explore: String = "",
        page: Int = 1
    ) throws -> JSONValue {
        let sourceID = sourceID(for: source)
        trace.recordDebug(sourceID: sourceID, message: "︾开始解析发现页")
        do {
            let request = try requestBuilder.exploreRequest(source: source, explore: explore, page: page)
            let value = try responseValue(source: source, request: request, traceState: 10)
            trace.recordDebug(sourceID: sourceID, message: "︽发现页解析完成")
            return value
        } catch {
            trace.recordDebug(sourceID: sourceID, message: debugErrorMessage(error), state: -1)
            throw error
        }
    }

    public mutating func exploreItems(
        source: BookSourceEnvelope,
        explore: String = "",
        page: Int = 1,
        storedVariables: [String: String] = [:]
    ) throws -> [SourceExploreItem] {
        try explorePage(source: source, explore: explore, page: page, storedVariables: storedVariables).items
    }

    public mutating func explorePage(
        source: BookSourceEnvelope,
        explore: String = "",
        page: Int = 1,
        storedVariables: [String: String] = [:]
    ) throws -> SourceExplorePage {
        let sourceID = sourceID(for: source)
        trace.recordDebug(sourceID: sourceID, message: "︾开始解析发现页")
        do {
            let request = try requestBuilder.exploreRequest(source: source, explore: explore, page: page)
            let payload = try responsePayload(source: source, request: request, traceState: 10)
            let context = exploreContext(explore: explore, page: page, storedVariables: storedVariables)
                .withRawResult(payload.rawBody)
            let page = try withRuleAjax(source: source, context: context, requestURL: request.url) { context, ajaxHandler in
                try SourceExploreNormalizer(ajaxHandler: ajaxHandler).page(
                    source: source,
                    response: payload.value,
                    context: context
                )
            }
            recordExploreDebugSummary(page, sourceID: sourceID)
            trace.recordDebug(
                sourceID: sourceID,
                message: page.items.isEmpty ? "︽未获取到书籍" : "︽发现页解析完成",
                state: page.items.isEmpty ? -1 : nil
            )
            return page
        } catch {
            trace.recordDebug(sourceID: sourceID, message: debugErrorMessage(error), state: -1)
            throw error
        }
    }

    public mutating func explorePages(
        source: BookSourceEnvelope,
        explore: String = "",
        maxPages: Int = 5,
        storedVariables: [String: String] = [:]
    ) throws -> SourceExplorePage {
        let sourceID = sourceID(for: source)
        trace.recordDebug(sourceID: sourceID, message: "︾开始解析发现页")
        guard maxPages > 0 else {
            trace.recordDebug(sourceID: sourceID, message: "︽未获取到书籍", state: -1)
            return SourceExplorePage(items: [])
        }

        var pages = [SourceExplorePage]()
        var visited = Set<String>()
        var currentURL: String?
        var unresolvedNextPageURL: String?

        for page in 1...maxPages {
            let pageResult: SourceExplorePage
            if page == 1 {
                let request = try requestBuilder.exploreRequest(source: source, explore: explore, page: page)
                currentURL = request.url
                guard let url = currentURL, !visited.contains(url) else {
                    break
                }
                visited.insert(url)
                let payload = try responsePayload(source: source, request: request, traceState: 10)
                let context = exploreContext(explore: explore, page: page, storedVariables: storedVariables)
                    .withRawResult(payload.rawBody)
                pageResult = try withRuleAjax(source: source, context: context, requestURL: request.url) { context, ajaxHandler in
                    try SourceExploreNormalizer(ajaxHandler: ajaxHandler).page(
                        source: source,
                        response: payload.value,
                        context: context
                    )
                }
            } else {
                guard let url = currentURL, !visited.contains(url) else {
                    unresolvedNextPageURL = nil
                    break
                }
                visited.insert(url)
                let request = SourceRequest(method: "GET", url: url)
                let payload = try responsePayload(
                    source: source,
                    request: request,
                    traceState: 10
                )
                let context = exploreContext(explore: explore, page: page, storedVariables: storedVariables)
                    .withRawResult(payload.rawBody)
                pageResult = try withRuleAjax(source: source, context: context, requestURL: url) { context, ajaxHandler in
                    try SourceExploreNormalizer(ajaxHandler: ajaxHandler).page(
                        source: source,
                        response: payload.value,
                        context: context
                    )
                }
            }

            pages.append(pageResult)
            recordExploreDebugSummary(pageResult, sourceID: sourceID)
            unresolvedNextPageURL = pageResult.nextPageURL
            guard let nextURL = pageResult.nextPageURL, !visited.contains(nextURL) else {
                unresolvedNextPageURL = nil
                break
            }
            currentURL = nextURL
        }

        let merged = SourceExplorePage.merged(pages, unresolvedNextPageURL: unresolvedNextPageURL)
        trace.recordDebug(
            sourceID: sourceID,
            message: merged.items.isEmpty ? "︽未获取到书籍" : "︽发现页解析完成",
            state: merged.items.isEmpty ? -1 : nil
        )
        return merged
    }

    public mutating func responseValue(
        source: BookSourceEnvelope,
        request: SourceRequest,
        traceState: Int? = nil
    ) throws -> JSONValue {
        try responsePayload(source: source, request: request, traceState: traceState).value
    }

    private mutating func responsePayload(
        source: BookSourceEnvelope,
        request: SourceRequest,
        traceState: Int? = nil
    ) throws -> SourceResponsePayload {
        try sendJSON(request, source: source, traceState: traceState)
    }

    private mutating func cachedResponsePayload(
        body: String,
        sourceID: String,
        url: String,
        traceState: Int
    ) throws -> SourceResponsePayload {
        let response = SourceResponse(
            headers: ["X-Read-Cache": "search-result"],
            bodyString: body
        )
        trace.recordResponse(response, sourceID: sourceID, state: traceState)
        trace.recordDebug(sourceID: sourceID, message: "≡使用缓存原文:\(url)")
        let normalizedData = Data(body.utf8)
        let rawBody = String(data: normalizedData, encoding: .utf8)
        do {
            let value = try RoundTrip.decodeValue(normalizedData)
            trace.recordParse(sourceID: sourceID, message: "json")
            return SourceResponsePayload(value: value, rawBody: rawBody)
        } catch {
            if let textValue = textResponseValue(from: response, normalizedData: normalizedData) {
                trace.recordParse(sourceID: sourceID, message: "text")
                return SourceResponsePayload(value: .string(textValue), rawBody: rawBody)
            }
            trace.recordError(sourceID: sourceID, message: "decoding")
            throw SourcePipelineError.decoding("json")
        }
    }

    private mutating func withRuleAjax<T>(
        source: BookSourceEnvelope,
        context: RuleContext,
        requestURL: String? = nil,
        _ body: (RuleContext, @escaping JavaScriptAjaxHandler) throws -> T
    ) throws -> T {
        let sourceID = sourceID(for: source)
        let ruleContext = sourceRuleContext(source: source, context: context, requestURL: requestURL)
        let runtime = SourceRuleAjaxRuntime(
            transport: transport,
            cookieStore: cookieStore,
            trace: trace,
            requestBuilder: requestBuilder,
            retryPolicy: retryPolicy
        )
        defer {
            transport = runtime.transport
            cookieStore = runtime.cookieStore
            trace = runtime.trace
        }
        return try body(
            ruleContext,
            runtime.ajaxHandler(source: source, context: ruleContext, sourceID: sourceID)
        )
    }

    private func sourceRuleContext(
        source: BookSourceEnvelope,
        context: RuleContext,
        requestURL: String?
    ) -> RuleContext {
        var variables = context.variables
        if let requestURL = requestURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !requestURL.isEmpty {
            for key in ["requestUrl", "requestURL"] where variables[key] == nil {
                variables[key] = requestURL
            }
        }
        if let sourceURL = source.sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !sourceURL.isEmpty {
            for key in ["sourceKey", "sourceUrl", "sourceURL"] where variables[key] == nil {
                variables[key] = sourceURL
            }
        }
        return RuleContext(variables: variables, storedVariables: context.storedVariables, rawResult: context.rawResult)
    }

    private func detailContext(
        bookURL: String,
        page: Int,
        storedVariables: [String: String] = [:]
    ) -> RuleContext {
        RuleContext(variables: [
            "baseUrl": bookURL,
            "baseURL": bookURL,
            "bookUrl": bookURL,
            "bookURL": bookURL,
            "url": bookURL
        ], page: page, storedVariables: storedVariables)
    }

    private func tocContext(
        bookURL: String,
        tocURL: String,
        page: Int,
        storedVariables: [String: String] = [:]
    ) -> RuleContext {
        RuleContext(variables: [
            "baseUrl": tocURL,
            "baseURL": tocURL,
            "bookUrl": bookURL,
            "bookURL": bookURL,
            "tocUrl": tocURL,
            "tocURL": tocURL,
            "url": tocURL
        ], page: page, storedVariables: storedVariables)
    }

    private func chapterResponseContext(_ context: RuleContext, responseURL: String) -> RuleContext {
        let trimmedURL = responseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty else {
            return context
        }
        var variables = context.variables
        for key in ["chapterBaseUrl", "chapterBaseURL", "redirectUrl", "redirectURL"] {
            variables[key] = trimmedURL
        }
        return RuleContext(variables: variables, storedVariables: context.storedVariables, rawResult: context.rawResult)
    }

    private func contentContext(
        chapterURL: String,
        page: Int,
        storedVariables: [String: String] = [:],
        chapterTitle: String? = nil,
        chapterVariable: JSONValue? = nil,
        chapter: SourceChapter? = nil,
        nextChapterURL: String? = nil
    ) -> RuleContext {
        var variables = [
            "baseUrl": chapterURL,
            "baseURL": chapterURL,
            "chapterUrl": chapterURL,
            "chapterURL": chapterURL,
            "contentUrl": chapterURL,
            "contentURL": chapterURL,
            "url": chapterURL
        ]
        if let title = chapterTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            variables["title"] = title
            variables["chapterTitle"] = title
            variables["chapter.title"] = title
        }
        if let chapter {
            variables["chapter.index"] = String(chapter.order)
            variables["chapter.order"] = String(chapter.order)
            variables["chapter.isVolume"] = chapter.isVolume ? "true" : "false"
            variables["chapter.isVip"] = chapter.isVIP ? "true" : "false"
            variables["chapter.isVIP"] = chapter.isVIP ? "true" : "false"
            variables["chapter.isPay"] = chapter.isPay ? "true" : "false"
            if let url = chapter.url?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty {
                variables["chapter.url"] = url
            }
            if let tag = chapter.tag?.trimmingCharacters(in: .whitespacesAndNewlines), !tag.isEmpty {
                variables["chapter.tag"] = tag
            }
            if let wordCount = chapter.wordCount?.trimmingCharacters(in: .whitespacesAndNewlines), !wordCount.isEmpty {
                variables["chapter.wordCount"] = wordCount
            }
            if let baseURL = chapter.baseURL?.trimmingCharacters(in: .whitespacesAndNewlines), !baseURL.isEmpty {
                variables["chapter.baseUrl"] = baseURL
                variables["chapter.baseURL"] = baseURL
            }
            if let imageURL = chapter.imageURL?.trimmingCharacters(in: .whitespacesAndNewlines), !imageURL.isEmpty {
                variables["chapter.imgUrl"] = imageURL
                variables["chapter.imageUrl"] = imageURL
                variables["chapter.imageURL"] = imageURL
            }
        }
        if let nextChapterURL = nextChapterURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !nextChapterURL.isEmpty {
            variables["nextChapterUrl"] = nextChapterURL
            variables["nextChapterURL"] = nextChapterURL
        }
        let mergedStoredVariables = storedVariables.merging(
            Self.chapterStoredVariables(chapterVariable)
        ) { _, chapterValue in chapterValue }
        return RuleContext(variables: variables, page: page, storedVariables: mergedStoredVariables)
    }

    private static func chapterStoredVariables(_ variable: JSONValue?) -> [String: String] {
        guard let object = chapterVariableObject(variable) else {
            return [:]
        }
        return object.reduce(into: [String: String]()) { result, item in
            guard let value = item.value.textValue else {
                return
            }
            result["chapterVariable.\(item.key)"] = value
        }
    }

    private static func chapterVariableObject(_ variable: JSONValue?) -> [String: JSONValue]? {
        if let object = variable?.objectValue {
            return object
        }
        guard let string = variable?.stringValue,
              let data = string.data(using: .utf8),
              let object = try? RoundTrip.decodeObject(data)
        else {
            return nil
        }
        return object
    }

    private static func usesChapterURLAsContentFallback(_ source: BookSourceEnvelope) -> Bool {
        guard let rules = source.raw["ruleContent"]?.objectValue else {
            return true
        }
        for field in ["content", "text", "image", "imageUrl", "imageUrls", "images"] {
            guard let rule = rules[field]?.textValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rule.isEmpty
            else {
                continue
            }
            return false
        }
        return true
    }

    private func exploreContext(
        explore: String,
        page: Int,
        storedVariables: [String: String] = [:]
    ) -> RuleContext {
        RuleContext(variables: ["explore": explore], page: page, storedVariables: storedVariables)
    }

    private func selectedChapter(from chapters: [SourceChapter], chapterURL: String?) -> SourceChapter? {
        guard let chapterURL else {
            return chapters.first(where: isReadableChapter)
        }
        return chapters.first { $0.url == chapterURL && isReadableChapter($0) }
            ?? SourceChapter(title: "", url: chapterURL, order: -1)
    }

    private func nextChapterURL(after chapter: SourceChapter?, in chapters: [SourceChapter]) -> String? {
        guard let chapter, !chapters.isEmpty else {
            return nil
        }
        let startIndex: Int
        if let index = chapters.firstIndex(where: { sameChapter($0, as: chapter) }) {
            startIndex = index + 1
        } else {
            startIndex = max(chapter.order + 1, 0)
        }
        if startIndex < chapters.count {
            for index in max(startIndex, 0)..<chapters.count {
                if let url = readableChapterURL(chapters[index]) {
                    return url
                }
            }
        }
        return chapters.lazy.compactMap(readableChapterURL).first
    }

    private func sameChapter(_ lhs: SourceChapter, as rhs: SourceChapter) -> Bool {
        if let leftURL = lhs.url?.trimmingCharacters(in: .whitespacesAndNewlines),
           let rightURL = rhs.url?.trimmingCharacters(in: .whitespacesAndNewlines),
           !leftURL.isEmpty,
           leftURL == rightURL {
            return true
        }
        return lhs.order == rhs.order && lhs.title == rhs.title
    }

    private func readableChapterURL(_ chapter: SourceChapter) -> String? {
        guard isReadableChapter(chapter),
              let url = chapter.url?.trimmingCharacters(in: .whitespacesAndNewlines),
              !url.isEmpty else {
            return nil
        }
        return url
    }

    private func isReadableChapter(_ chapter: SourceChapter) -> Bool {
        guard let url = chapter.url?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty else {
            return false
        }
        let title = chapter.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if chapter.isVolume, !title.isEmpty, url.hasPrefix(title) {
            return false
        }
        return true
    }

    private mutating func recordSearchDebugSummary(_ results: [SourceSearchResult], sourceID: String) {
        trace.recordDebug(sourceID: sourceID, message: "└列表大小:\(results.count)")
        if let first = results.first {
            trace.recordDebug(sourceID: sourceID, message: "┌获取书名")
            trace.recordDebug(sourceID: sourceID, message: "└\(first.name)")
            if let author = first.author, !author.isEmpty {
                trace.recordDebug(sourceID: sourceID, message: "┌获取作者")
                trace.recordDebug(sourceID: sourceID, message: "└\(author)")
            }
            if let bookURL = first.bookURL, !bookURL.isEmpty {
                trace.recordDebug(sourceID: sourceID, message: "┌获取详情页链接")
                trace.recordDebug(sourceID: sourceID, message: "└\(bookURL)")
            }
        }
        trace.recordDebug(sourceID: sourceID, message: "◇书籍总数:\(results.count)")
    }

    private mutating func recordBookInfoDebugSummary(_ info: SourceBookInfo, sourceID: String) {
        recordDebugField(sourceID: sourceID, label: "书名", value: info.name)
        recordDebugField(sourceID: sourceID, label: "作者", value: info.author)
        recordDebugField(sourceID: sourceID, label: "分类", value: info.kind)
        recordDebugField(sourceID: sourceID, label: "字数", value: info.wordCount)
        recordDebugField(sourceID: sourceID, label: "最新章节", value: info.latestChapterTitle)
        if info.intro?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            trace.recordDebug(sourceID: sourceID, message: "┌获取简介")
            trace.recordDebug(sourceID: sourceID, message: "└已获取")
        }
        recordDebugField(sourceID: sourceID, label: "封面链接", value: info.coverURL)
    }

    private mutating func recordChapterDebugSummary(_ page: SourceChapterListPage, sourceID: String) {
        trace.recordDebug(sourceID: sourceID, message: "┌获取目录列表")
        trace.recordDebug(sourceID: sourceID, message: "└列表大小:\(page.chapters.count)")
        if let nextPageURL = page.nextPageURL, !nextPageURL.isEmpty {
            trace.recordDebug(sourceID: sourceID, message: "┌获取目录下一页列表")
            trace.recordDebug(sourceID: sourceID, message: "└\(nextPageURL)")
        }
        trace.recordDebug(sourceID: sourceID, message: "┌解析目录列表")
        if let first = page.chapters.first(where: isReadableChapter) {
            trace.recordDebug(sourceID: sourceID, message: "≡首章信息")
            trace.recordDebug(sourceID: sourceID, message: "◇章节名称:\(first.title)")
            if let url = first.url, !url.isEmpty {
                trace.recordDebug(sourceID: sourceID, message: "◇章节链接:\(url)")
            }
            if let wordCount = first.wordCount, !wordCount.isEmpty {
                if let tag = first.tag, !tag.isEmpty {
                    trace.recordDebug(sourceID: sourceID, message: "◇章节信息:\(tag) \(wordCount)")
                } else {
                    trace.recordDebug(sourceID: sourceID, message: "◇章节信息:\(wordCount)")
                }
                trace.recordDebug(sourceID: sourceID, message: "⇒已识别到章节信息中的字数")
            } else if let tag = first.tag, !tag.isEmpty {
                trace.recordDebug(sourceID: sourceID, message: "◇章节信息:\(tag)")
            }
            trace.recordDebug(sourceID: sourceID, message: "◇是否VIP:\(first.isVIP)")
            trace.recordDebug(sourceID: sourceID, message: "◇是否购买:\(first.isPay)")
        } else {
            trace.recordDebug(sourceID: sourceID, message: "◇章节列表为空")
            trace.recordDebug(sourceID: sourceID, message: "≡没有正文章节")
        }
        trace.recordDebug(sourceID: sourceID, message: "└目录列表解析完成")
        trace.recordDebug(sourceID: sourceID, message: "◇目录总数:\(page.chapters.count)")
    }

    private mutating func recordContentDebugSummary(
        _ content: SourceChapterContent,
        sourceID: String,
        chapterTitle: String?
    ) {
        if let title = chapterTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            trace.recordDebug(sourceID: sourceID, message: "┌获取章节名称")
            trace.recordDebug(sourceID: sourceID, message: "└\(title)")
        }
        trace.recordDebug(sourceID: sourceID, message: "┌获取正文内容")
        trace.recordDebug(sourceID: sourceID, message: "└正文长度:\(content.text.count)")
        if !content.imageURLs.isEmpty {
            trace.recordDebug(sourceID: sourceID, message: "◇图片页数:\(content.imageURLs.count)")
        }
        if let nextPageURL = content.nextPageURL, !nextPageURL.isEmpty {
            trace.recordDebug(sourceID: sourceID, message: "┌获取正文下一页链接")
            trace.recordDebug(sourceID: sourceID, message: "└\(nextPageURL)")
        }
    }

    private mutating func recordExploreDebugSummary(_ page: SourceExplorePage, sourceID: String) {
        trace.recordDebug(sourceID: sourceID, message: "┌获取书籍列表")
        trace.recordDebug(sourceID: sourceID, message: "└列表大小:\(page.items.count)")
        if let first = page.items.first {
            trace.recordDebug(sourceID: sourceID, message: "┌获取书名")
            trace.recordDebug(sourceID: sourceID, message: "└\(first.title)")
            if let url = first.url, !url.isEmpty {
                trace.recordDebug(sourceID: sourceID, message: "┌获取详情页链接")
                trace.recordDebug(sourceID: sourceID, message: "└\(url)")
            }
        }
        trace.recordDebug(sourceID: sourceID, message: "◇书籍总数:\(page.items.count)")
    }

    private mutating func recordDebugField(sourceID: String, label: String, value: String?) {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else {
            return
        }
        trace.recordDebug(sourceID: sourceID, message: "┌获取\(label)")
        trace.recordDebug(sourceID: sourceID, message: "└\(trimmed)")
    }

    private mutating func sendJSON(
        _ request: SourceRequest,
        source: BookSourceEnvelope,
        traceState: Int? = nil
    ) throws -> SourceResponsePayload {
        let sourceID = sourceID(for: source)
        let requestWithCookies = cookieStore.attachCookies(to: request, sourceID: sourceID)
        var attempt = 1

        while true {
            trace.recordRequest(requestWithCookies, sourceID: sourceID)
            let response: SourceResponse
            do {
                response = try transport.send(requestWithCookies)
            } catch {
                if retryPolicy.shouldRetryTransportError(error, attempt: attempt) {
                    trace.recordError(
                        sourceID: sourceID,
                        message: "retryTransport",
                        method: requestWithCookies.method,
                        url: requestWithCookies.url
                    )
                    attempt += 1
                    continue
                }
                let message = sourceTransportMessage(error)
                trace.recordError(
                    sourceID: sourceID,
                    message: sourceTransportTraceMessage(error),
                    method: requestWithCookies.method,
                    url: requestWithCookies.url
                )
                throw SourcePipelineError.transport(message)
            }

            trace.recordResponse(response, sourceID: sourceID, state: traceState)
            guard (200..<300).contains(response.statusCode) else {
                if retryPolicy.shouldRetry(statusCode: response.statusCode, attempt: attempt) {
                    trace.recordError(sourceID: sourceID, message: "retryHTTPStatus", statusCode: response.statusCode)
                    attempt += 1
                    continue
                }
                trace.recordError(sourceID: sourceID, message: "httpStatus", statusCode: response.statusCode)
                throw SourcePipelineError.httpStatus(response.statusCode)
            }
            trace.recordDebug(sourceID: sourceID, message: "≡获取成功:\(requestWithCookies.url)")
            cookieStore.storeCookies(from: response, sourceID: sourceID)
            let normalizedData = SourceCharset.utf8Data(from: response.body, charset: response.charset)
            let normalizedBody = androidXMLNormalizedBody(from: response, data: normalizedData)
            let responseBody = normalizedBody.body ?? String(data: normalizedData, encoding: .utf8)
            let bodyJavaScriptResult = try applyBodyJavaScript(
                request: requestWithCookies,
                source: source,
                sourceID: sourceID,
                responseBody: normalizedBody.addedXMLDeclaration ? nil : responseBody
            )
            let effectiveData = bodyJavaScriptResult
                .map { Data($0.utf8) }
                ?? normalizedBody.data
            let rawBody = bodyJavaScriptResult ?? responseBody
            do {
                let value = try RoundTrip.decodeValue(effectiveData)
                trace.recordParse(sourceID: sourceID, message: "json")
                return SourceResponsePayload(value: value, rawBody: rawBody)
            } catch {
                if let textValue = textResponseValue(from: response, normalizedData: effectiveData) {
                    trace.recordParse(sourceID: sourceID, message: "text")
                    return SourceResponsePayload(value: .string(textValue), rawBody: rawBody)
                }
                trace.recordError(sourceID: sourceID, message: "decoding")
                throw SourcePipelineError.decoding("json")
            }
        }
    }

    private mutating func applyBodyJavaScript(
        request: SourceRequest,
        source: BookSourceEnvelope,
        sourceID: String,
        responseBody: String?
    ) throws -> String? {
        guard let script = request.bodyJavaScript?.trimmingCharacters(in: .whitespacesAndNewlines),
              !script.isEmpty,
              let responseBody
        else {
            return nil
        }
        let context = sourceRuleContext(
            source: source,
            context: RuleContext(rawResult: responseBody),
            requestURL: request.url
        )
        let result = try JavaScriptRuleSandbox().evaluateResult(
            script: script,
            input: .string(responseBody),
            context: context
        )
        for log in result.logs {
            trace.recordDebug(sourceID: sourceID, message: "bodyJs:\(log)")
        }
        trace.recordParse(sourceID: sourceID, message: "bodyJs")
        return bodyJavaScriptString(result.value)
    }

    private func bodyJavaScriptString(_ value: JSONValue) -> String {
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

    private func textResponseValue(from response: SourceResponse, normalizedData: Data) -> String? {
        guard let body = String(data: normalizedData, encoding: .utf8) else {
            return nil
        }
        let contentType = response.headers.first { key, _ in
            key.caseInsensitiveCompare("Content-Type") == .orderedSame
        }?.value.lowercased() ?? ""
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if contentType.contains("text/html")
            || contentType.contains("application/xhtml")
            || contentType.contains("application/xml")
            || contentType.contains("text/xml")
            || contentType.contains("text/plain") {
            return body
        }
        if trimmed.hasPrefix("<") {
            return body
        }
        return nil
    }

    private func androidXMLNormalizedBody(from response: SourceResponse, data: Data) -> (data: Data, body: String?, addedXMLDeclaration: Bool) {
        guard isAndroidXMLResponse(response),
              let body = String(data: data, encoding: .utf8)
        else {
            return (data, String(data: data, encoding: .utf8), false)
        }
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("<?xml") else {
            return (data, body, false)
        }
        let normalized = "<?xml version=\"1.0\"?>" + body
        return (Data(normalized.utf8), normalized, true)
    }

    private func isAndroidXMLResponse(_ response: SourceResponse) -> Bool {
        let contentType = response.headers.first { key, _ in
            key.caseInsensitiveCompare("Content-Type") == .orderedSame
        }?.value.lowercased() ?? ""
        guard contentType.hasPrefix("application/") || contentType.hasPrefix("text/") else {
            return false
        }
        guard let slashIndex = contentType.firstIndex(of: "/") else {
            return false
        }
        let subtype = contentType[contentType.index(after: slashIndex)...]
            .split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return subtype == "xml" || subtype.hasSuffix("+xml")
    }

    public func classifyFailure(_ error: Error, source: BookSourceEnvelope? = nil) -> SourceFailure {
        let sourceID = source.map(sourceID(for:)) ?? "default"
        let sourceName = source?.name
        switch error {
        case SourcePipelineError.httpStatus(let statusCode):
            return SourceFailure(
                sourceID: sourceID,
                sourceName: sourceName,
                message: "httpStatus",
                statusCode: statusCode,
                kind: .httpStatus
            )
        case SourcePipelineError.decoding(let message):
            return SourceFailure(sourceID: sourceID, sourceName: sourceName, message: message, kind: .decoding)
        case SourcePipelineError.emptyContent:
            return SourceFailure(sourceID: sourceID, sourceName: sourceName, message: "emptyContent", kind: .emptyContent)
        case SourcePipelineError.transport(let message):
            return SourceFailure(sourceID: sourceID, sourceName: sourceName, message: message, kind: .transport)
        case SourceRuleError.unsupportedRuleSyntax(let rule):
            return SourceFailure(sourceID: sourceID, sourceName: sourceName, message: rule, kind: .unsupportedRuleSyntax)
        case SourceRuleError.missingRule(let rule):
            return SourceFailure(sourceID: sourceID, sourceName: sourceName, message: rule, kind: .missingRule)
        case SourceRuleError.nonObjectRule(let rule):
            return SourceFailure(sourceID: sourceID, sourceName: sourceName, message: rule, kind: .unsupportedRuleSyntax)
        default:
            return SourceFailure(sourceID: sourceID, sourceName: sourceName, message: String(describing: error), kind: .unknown)
        }
    }

    private func sourceID(for source: BookSourceEnvelope) -> String {
        source.sourceURL ?? source.name ?? "default"
    }

    private func debugErrorMessage(_ error: Error) -> String {
        if let localized = error as? LocalizedError,
           let description = localized.errorDescription,
           !description.isEmpty {
            return description
        }
        return String(describing: error)
    }

}

public struct MockSourceTransport: SourceTransport {
    public var responses: [String: SourceResponse]
    public private(set) var capturedRequests: [SourceRequest]

    public init(responses: [String: SourceResponse], capturedRequests: [SourceRequest] = []) {
        self.responses = responses
        self.capturedRequests = capturedRequests
    }

    public mutating func send(_ request: SourceRequest) throws -> SourceResponse {
        capturedRequests.append(request)
        return responses[request.url] ?? SourceResponse(statusCode: 404, bodyString: "{}")
    }
}

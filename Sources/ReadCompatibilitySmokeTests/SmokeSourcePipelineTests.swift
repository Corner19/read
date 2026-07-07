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

func testSourceRequestBuilder() throws {
    let source = try BookSourceEnvelope(data: fixtureData("book-source-request.seed"))
    let builder = SourceRequestBuilder()
    let request = try builder.searchRequest(source: source, keyword: "synthetic", page: 3)

    try expect(request.method == "POST", "Source request method mismatch")
    try expect(
        request.url == "https://request.example.invalid/search?q=synthetic&page=3",
        "Source request URL mismatch"
    )
    try expect(request.headers["User-Agent"] == "ReadCompatibility/synthetic", "Source request header template mismatch")
    try expect(request.headers["X-Page"] == "3", "Source request page header mismatch")
    try expect(request.headers["X-Global-Alias"] == "global-3", "Source request global headers alias mismatch")
    try expect(
        request.headers["Content-Type"] == "application/json; charset=utf-8",
        "Source request search content type mismatch"
    )
    try expect(request.body == "{\"q\":\"synthetic\",\"page\":3}", "Source request body mismatch")
    try expect(request.charset == "utf-8", "Source request charset mismatch")

    let explore = try builder.exploreRequest(source: source, explore: "rank", page: 2)
    try expect(
        explore.url == "https://request.example.invalid/explore/rank?page=2",
        "Explore request URL mismatch"
    )

    let bookURL = "https://request.example.invalid/book/1"
    let detail = try builder.bookInfoRequest(source: source, bookURL: bookURL)
    try expect(detail.url == "\(bookURL)?detail=1", "Book detail request URL mismatch")

    let toc = try builder.tocRequest(source: source, bookURL: bookURL, page: 4)
    try expect(toc.method == "POST", "TOC request method mismatch")
    try expect(toc.url == "\(bookURL)/toc?page=4", "TOC request URL mismatch")
    try expect(toc.body == "{\"book\":\"\(bookURL)\",\"page\":4}", "TOC request body mismatch")
    try expect(toc.charset == "gbk", "TOC phase charset mismatch")
    try expect(toc.headers["X-Global-Alias"] == "global-4", "TOC global headers alias mismatch")
    try expect(toc.headers["X-Phase-Array"] == bookURL, "TOC phase header array object mismatch")
    try expect(toc.headers["X-Phase-Line"] == "4", "TOC phase header array string mismatch")
    try expect(
        toc.headers["Content-Type"] == "application/json; charset=gbk",
        "TOC phase content type mismatch"
    )

    let explicitTOC = try builder.tocRequest(
        source: source,
        bookURL: bookURL,
        tocURL: "\(bookURL)/fresh-toc?page={page}",
        page: 4
    )
    try expect(explicitTOC.method == "POST", "Explicit TOC request should preserve phase method")
    try expect(
        explicitTOC.url == "\(bookURL)/fresh-toc?page=4",
        "Explicit TOC request should prefer detail tocURL over source template"
    )
    try expect(explicitTOC.body == "{\"book\":\"\(bookURL)\",\"page\":4}", "Explicit TOC request body mismatch")
    try expect(explicitTOC.headers["X-Phase-Array"] == bookURL, "Explicit TOC request header mismatch")

    let chapterURL = "https://request.example.invalid/chapter/1"
    let content = try builder.contentRequest(source: source, chapterURL: chapterURL, page: 5)
    try expect(content.url == "\(chapterURL)?page=5", "Content request URL mismatch")
    try expect(content.headers["X-Chapter"] == chapterURL, "Content phase header mismatch")

    let encodedSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Encoded Request Source"),
        "bookSourceUrl": .string("https://request.example.invalid/encoded-source"),
        "searchUrl": .string("https://request.example.invalid/search?q={encodedKeyword}&raw={{keyword}}"),
        "searchMethod": .string("POST"),
        "searchBody": .string("encoded={urlEncodedKey}&raw={{key}}"),
        "searchHeader": .string("X-Encoded: {queryEncoded}\nX-Raw: {{query}}"),
        "charset": .string("utf-8")
    ])
    let encodedKeyword = "A&B=1 + 中"
    let encodedValue = "A%26B%3D1%20%2B%20%E4%B8%AD"
    let encodedRequest = try builder.searchRequest(source: encodedSource, keyword: encodedKeyword)
    try expect(
        encodedRequest.url == "https://request.example.invalid/search?q=\(encodedValue)&raw=\(encodedKeyword)",
        "Source request encoded keyword URL mismatch"
    )
    try expect(
        encodedRequest.body == "encoded=\(encodedValue)&raw=\(encodedKeyword)",
        "Source request encoded keyword body mismatch"
    )
    try expect(encodedRequest.headers["X-Encoded"] == encodedValue, "Source request encoded keyword header mismatch")
    try expect(encodedRequest.headers["X-Raw"] == encodedKeyword, "Source request raw keyword header mismatch")

    let structuredBodySource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Structured Body Source"),
        "bookSourceUrl": .string("https://request.example.invalid/structured-source"),
        "searchUrl": .string("https://request.example.invalid/structured-search"),
        "searchMethod": .string("POST"),
        "searchBody": .object([
            "query": .string("{encodedKeyword}"),
            "raw": .string("{{keyword}}"),
            "page": .string("{page}")
        ]),
        "charset": .string("utf-8")
    ])
    let structuredBodyRequest = try builder.searchRequest(
        source: structuredBodySource,
        keyword: encodedKeyword,
        page: 7
    )
    try expect(
        structuredBodyRequest.body == "{\"page\":\"7\",\"query\":\"\(encodedValue)\",\"raw\":\"\(encodedKeyword)\"}",
        "Source request structured body template mismatch"
    )

    let javaScriptURLSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("JavaScript URL Source"),
        "bookSourceUrl": .string("https://javascript-url.example.invalid/#@遇知"),
        "searchUrl": .string(#"""
        @js:
        time=1;
        t="keywords="+key+"&page="+(page-1)+"&key=tfbook_free";
        sign=java.md5Encode(t).toUpperCase();
        r=String(t).replace(/key=tfbook_free/,'sign=')+sign;
        "https://javascript-url.example.invalid/authopt/ty/search_books?"+r;
        """#)
    ])
    let javaScriptURLRequest = try builder.searchRequest(source: javaScriptURLSource, keyword: "剑来", page: 2)
    try expect(
        javaScriptURLRequest.url.hasPrefix("https://javascript-url.example.invalid/authopt/ty/search_books?"),
        "JavaScript searchUrl should evaluate to an HTTP URL"
    )
    try expect(
        javaScriptURLRequest.url.contains("keywords=剑来") && javaScriptURLRequest.url.contains("page=1"),
        "JavaScript searchUrl should expose Android key/page globals"
    )
    try expect(
        javaScriptURLRequest.url.contains("sign=8ED113D2E7BE861D131F053BCE13071C"),
        "JavaScript searchUrl should support java.md5Encode"
    )

    let javaScriptInlineSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("JavaScript Inline URL Source"),
        "bookSourceUrl": .string("https://javascript-inline.example.invalid"),
        "searchUrl": .string(#"""
        @js:
        var option = {
          "method": "POST",
          "body": "app=midu&keyword={{key}}&page={{page-1}}"
        };
        "https://javascript-inline.example.invalid/fiction/search/search," + JSON.stringify(option)
        """#)
    ])
    let javaScriptInlineRequest = try builder.searchRequest(source: javaScriptInlineSource, keyword: "剑来", page: 3)
    try expect(
        javaScriptInlineRequest.url == "https://javascript-inline.example.invalid/fiction/search/search",
        "JavaScript inline searchUrl URL mismatch"
    )
    try expect(javaScriptInlineRequest.method == "POST", "JavaScript inline searchUrl method mismatch")
    try expect(
        javaScriptInlineRequest.body == "app=midu&keyword=剑来&page=2",
        "JavaScript inline searchUrl body should render Android {{}} expressions"
    )

    let inlineURLJavaScriptSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Inline URL JavaScript Source"),
        "bookSourceUrl": .string("https://inline-url-js.example.invalid/source"),
        "searchUrl": .string(#"https://inline-url-js.example.invalid/search?q={{key}},{"js":"result + '&signed=' + page"}"#)
    ])
    let inlineURLJavaScriptRequest = try builder.searchRequest(
        source: inlineURLJavaScriptSource,
        keyword: "synthetic",
        page: 4
    )
    try expect(
        inlineURLJavaScriptRequest.url == "https://inline-url-js.example.invalid/search?q=synthetic&signed=4",
        "Inline UrlOption js should rewrite final request URL"
    )
}

func testSourceRequestInlineOptions() throws {
    let source = try BookSourceEnvelope(data: fixtureData("book-source-request-shorthand.seed"))
    let roundTripped = try BookSourceEnvelope(data: source.exportedData())
    let request = try SourceRequestBuilder().searchRequest(source: roundTripped, keyword: "synthetic", page: 2)

    try expect(roundTripped.raw == source.raw, "Source inline request raw fields changed")
    try expect(request.method == "POST", "Source inline request method mismatch")
    try expect(request.url == "https://request.example.invalid/inline-search", "Source inline request URL mismatch")
    try expect(request.body == "q=synthetic&page=2", "Source inline request body mismatch")
    try expect(request.charset == "gbk", "Source inline request charset mismatch")
    try expect(
        request.bodyJavaScript == "JSON.stringify({items:JSON.parse(result).data})",
        "Source inline request bodyJs mismatch"
    )
    try expect(
        request.headers["User-Agent"] == "ReadCompatibility/synthetic",
        "Source inline request global header mismatch"
    )
    try expect(request.headers["X-Inline"] == "2", "Source inline request header mismatch")
    try expect(request.headers["X-Inline-Array"] == "synthetic", "Source inline request array header mismatch")
    try expect(
        request.headers["Content-Type"] == "application/x-www-form-urlencoded; charset=gbk",
        "Source inline request content type mismatch"
    )

    let runner = SourceRequestGoldenRunner()
    let inlineFixtureObject = try RoundTrip.decodeObject(
        fixtureData("source-request-inline.seed", subdirectory: "Fixtures/golden")
    )
    guard let inlineInput = inlineFixtureObject["input"], let inlineExpected = inlineFixtureObject["androidExpected"] else {
        throw SmokeTestError.failed("Invalid source inline request golden fixture")
    }
    try expect(
        runner.run(fixture: GoldenFixture(kind: .source, input: inlineInput, androidExpected: inlineExpected)).isEmpty,
        "Source inline request golden runner should not report diff"
    )

    let phaseFixtureObject = try RoundTrip.decodeObject(
        fixtureData("source-request-phase.seed", subdirectory: "Fixtures/golden")
    )
    guard let phaseInput = phaseFixtureObject["input"], let phaseExpected = phaseFixtureObject["androidExpected"] else {
        throw SmokeTestError.failed("Invalid source phase request golden fixture")
    }
    try expect(
        runner.run(fixture: GoldenFixture(kind: .source, input: phaseInput, androidExpected: phaseExpected)).isEmpty,
        "Source phase request golden runner should not report diff"
    )
}

func testURLSessionSourceTransportRequestAndCharset() throws {
    let transport = URLSessionSourceTransport()
    let request = SourceRequest(
        method: "POST",
        url: "https://network.example.invalid/post",
        headers: ["X-Test": "compat", "Content-Type": "text/plain; charset=iso-8859-1"],
        body: "café",
        charset: "iso-8859-1"
    )
    let urlRequest = try transport.urlRequest(for: request)

    try expect(urlRequest.httpMethod == "POST", "URLSession request method mismatch")
    try expect(urlRequest.value(forHTTPHeaderField: "X-Test") == "compat", "URLSession request header mismatch")
    try expect(
        urlRequest.value(forHTTPHeaderField: "Content-Type") == "text/plain; charset=iso-8859-1",
        "URLSession request content type mismatch"
    )
    try expect(urlRequest.httpBody == Data([0x63, 0x61, 0x66, 0xE9]), "URLSession request body charset mismatch")

    let utf8FormRequest = try transport.urlRequest(for: SourceRequest(
        method: "POST",
        url: "https://network.example.invalid/search",
        body: "q=剑 来&filter=[a|b]&plain=café&already=%B2%E2&empty="
    ))
    try expect(
        utf8FormRequest.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded",
        "URLSession request should set Android form content type for POST form bodies"
    )
    try expect(
        String(data: utf8FormRequest.httpBody ?? Data(), encoding: .utf8) == "q=%E5%89%91+%E6%9D%A5&filter=%5Ba%7Cb%5D&plain=caf%C3%A9&already=%B2%E2&empty=",
        "URLSession request should encode POST form bodies like Android"
    )
    let gbkFormRequest = try transport.urlRequest(for: SourceRequest(
        method: "POST",
        url: "https://network.example.invalid/search",
        body: "keyword=剑 来&already=%B2%E2&plus=a+b",
        charset: "GB2312"
    ))
    try expect(
        String(data: gbkFormRequest.httpBody ?? Data(), encoding: .utf8) == "keyword=%BD%A3+%C0%B4&already=%B2%E2&plus=a%2Bb",
        "URLSession request should encode POST form bodies with source charset"
    )
    let emptyPostRequest = try transport.urlRequest(for: SourceRequest(
        method: "POST",
        url: "https://network.example.invalid/empty"
    ))
    try expect(
        emptyPostRequest.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded",
        "URLSession request should send nil POST bodies as Android empty forms"
    )
    try expect(emptyPostRequest.httpBody == Data(), "URLSession nil POST form body should be empty data")
    let blankContentTypeRequest = try transport.urlRequest(for: SourceRequest(
        method: "POST",
        url: "https://network.example.invalid/blank",
        headers: ["Content-Type": "application/custom"],
        body: "   "
    ))
    try expect(
        blankContentTypeRequest.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded",
        "URLSession blank POST body should follow Android postForm even with Content-Type"
    )
    try expect(blankContentTypeRequest.httpBody == Data(), "URLSession blank Content-Type POST body should be empty form data")
    let whitespaceFormRequest = try transport.urlRequest(for: SourceRequest(
        method: "POST",
        url: "https://network.example.invalid/blank",
        body: "   "
    ))
    try expect(
        String(data: whitespaceFormRequest.httpBody ?? Data(), encoding: .utf8) == "+++",
        "URLSession whitespace POST body without Content-Type should encode like Android form fields"
    )
    let jsonBody = #"{"keyword":"剑 来"}"#
    let jsonRequest = try transport.urlRequest(for: SourceRequest(
        method: "POST",
        url: "https://network.example.invalid/search",
        body: jsonBody,
        charset: "GB2312"
    ))
    try expect(
        jsonRequest.httpBody == Data(jsonBody.utf8),
        "URLSession request should post JSON bodies as Android UTF-8"
    )
    try expect(
        jsonRequest.value(forHTTPHeaderField: "Content-Type") == "application/json; charset=UTF-8",
        "URLSession request should add Android JSON content type for JSON bodies"
    )
    let xmlBody = "<root>剑 来</root>"
    let xmlRequest = try transport.urlRequest(for: SourceRequest(
        method: "POST",
        url: "https://network.example.invalid/xml",
        body: xmlBody,
        charset: "GB2312"
    ))
    try expect(
        xmlRequest.httpBody == Data(xmlBody.utf8),
        "URLSession request should post XML fallback bodies as Android postJson UTF-8"
    )
    try expect(
        xmlRequest.value(forHTTPHeaderField: "Content-Type") == "application/json; charset=UTF-8",
        "URLSession request should use Android postJson content type for XML fallback bodies"
    )
    let rawContentTypeRequest = try transport.urlRequest(for: SourceRequest(
        method: "POST",
        url: "https://network.example.invalid/search",
        headers: ["content-type": "application/custom"],
        body: "keyword=剑 来",
        charset: "GB2312"
    ))
    try expect(
        rawContentTypeRequest.httpBody == Data("keyword=剑 来".utf8),
        "URLSession request should default raw Content-Type body to UTF-8 like Android"
    )
    try expect(
        rawContentTypeRequest.value(forHTTPHeaderField: "Content-Type") == "application/custom; charset=utf-8",
        "URLSession request should add default charset to raw Content-Type body like Android"
    )
    let gbkContentTypeRequest = try transport.urlRequest(for: SourceRequest(
        method: "POST",
        url: "https://network.example.invalid/search",
        headers: ["Content-Type": "text/plain; charset=GB2312"],
        body: "keyword=剑 来",
        charset: "utf-8"
    ))
    try expect(
        gbkContentTypeRequest.httpBody == SourceCharset.data(from: "keyword=剑 来", charset: "GB2312"),
        "URLSession request should honor explicit Content-Type charset for raw body"
    )

    let unsafeQueryRequest = try transport.urlRequest(for: SourceRequest(
        method: "GET",
        url: "https://network.example.invalid/search?q=剑 来&filter={raw value}"
    ))
    try expect(
        unsafeQueryRequest.url?.absoluteString == "https://network.example.invalid/search?q=%E5%89%91%20%E6%9D%A5&filter=%7Braw%20value%7D",
        "URLSession request should percent-encode unsafe HTTP URL characters"
    )
    let gbkQueryRequest = try transport.urlRequest(for: SourceRequest(
        method: "GET",
        url: "https://network.example.invalid/search?keyword=剑 来&already=%B2%E2",
        charset: "GB2312"
    ))
    try expect(
        gbkQueryRequest.url?.absoluteString == "https://network.example.invalid/search?keyword=%BD%A3%20%C0%B4&already=%B2%E2",
        "URLSession request should encode query using source charset and preserve existing escapes"
    )
    let unsafeSymbolRequest = try transport.urlRequest(for: SourceRequest(
        method: "GET",
        url: "https://network.example.invalid/search?keyword=剑&filter=[a|b]"
    ))
    try expect(
        unsafeSymbolRequest.url?.absoluteString == "https://network.example.invalid/search?keyword=%E5%89%91&filter=%5Ba%7Cb%5D",
        "URLSession request should encode query symbols that would double-escape existing percentages"
    )

    for invalidURL in ["book-1", "/relative/path", "data:text/plain,hello", "ftp://network.example.invalid/book"] {
        do {
            _ = try transport.urlRequest(for: SourceRequest(method: "GET", url: invalidURL))
            throw SmokeTestError.failed("URLSession transport should reject unsupported URL: \(invalidURL)")
        } catch URLSessionSourceTransportError.invalidURL(let url) {
            try expect(url == invalidURL, "URLSession invalid URL should preserve original URL")
        }
    }

    let url = URL(string: "https://network.example.invalid/post")!
    let httpResponse = HTTPURLResponse(
        url: url,
        statusCode: 201,
        httpVersion: nil,
        headerFields: ["Content-Type": "application/json; charset=iso-8859-1"]
    )!
    let responseBody = SourceCharset.data(from: #"{"ok":"café"}"#, charset: "iso-8859-1")
    let response = transport.sourceResponse(data: responseBody, response: httpResponse)
    let normalizedBody = SourceCharset.utf8Data(from: response.body, charset: response.charset)
    let normalizedString = String(data: normalizedBody, encoding: .utf8)

    try expect(response.statusCode == 201, "URLSession response status mismatch")
    try expect(response.charset == "iso-8859-1", "URLSession response charset mismatch")
    try expect(normalizedString == #"{"ok":"café"}"#, "URLSession response charset normalization mismatch")
}

func testSourcePipelineSearchAndCookieIsolation() throws {
    let source = try BookSourceEnvelope(data: fixtureData("book-source.seed"))
    let fixture = try RoundTrip.decodeObject(fixtureData("source-search.seed", subdirectory: "Fixtures/golden"))
    guard
        let input = fixture["input"]?.objectValue,
        let mockResponse = input["mockResponse"]
    else {
        throw SmokeTestError.failed("Invalid source search golden fixture")
    }

    let responseBody = try RoundTrip.encodeValue(mockResponse)
    let transport = MockSourceTransport(responses: [
        "https://example.invalid/search?q=synthetic": SourceResponse(
            headers: ["Set-Cookie": "sid=synthetic; Path=/"],
            body: responseBody
        )
    ])
    var pipeline = SourcePipeline(transport: transport)

    let firstResults = try pipeline.search(source: source, keyword: "synthetic")
    let secondResults = try pipeline.search(source: source, keyword: "synthetic")
    let captured = pipeline.transport.capturedRequests

    try expect(firstResults.first?.name == "Synthetic Book", "Pipeline search result mismatch")
    try expect(secondResults.first?.author == "Fixture Author", "Pipeline second search result mismatch")
    try expect(captured.count == 2, "Pipeline captured request count mismatch")
    try expect(captured.first?.headers["Cookie"] == nil, "First pipeline request should not have Cookie")
    try expect(captured.last?.headers["Cookie"] == "sid=synthetic", "Second pipeline request Cookie mismatch")
    try expect(
        pipeline.cookieStore.cookies(for: "https://example.invalid/source")["sid"] == "synthetic",
        "Pipeline cookie store mismatch"
    )

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    try repository.saveCookieStore(pipeline.cookieStore)
    let storedCookieStore = try repository.cookieStore()
    try expect(
        storedCookieStore.cookies(for: "https://example.invalid/source")["sid"] == "synthetic",
        "Persistent cookie store mismatch"
    )

    let events = pipeline.trace.events
    let debugMessages = events.filter { $0.phase == .debug }.map(\.message)
    let firstSearchStart = try expectValue(
        debugMessages.firstIndex(of: "⇒开始搜索关键字:synthetic"),
        "Pipeline search trace start missing"
    )
    let firstSearchParseStart = try expectValue(
        debugMessages.firstIndex(of: "︾开始解析搜索页"),
        "Pipeline search trace parse start missing"
    )
    let firstFetchSuccess = try expectValue(
        debugMessages.firstIndex { $0.hasPrefix("≡获取成功:") },
        "Pipeline search trace fetch success missing"
    )
    let firstListStart = try expectValue(
        debugMessages.firstIndex(of: "┌获取书籍列表"),
        "Pipeline search trace book list start missing"
    )
    let firstTotal = try expectValue(
        debugMessages.firstIndex(of: "◇书籍总数:1"),
        "Pipeline search trace book total missing"
    )
    let firstSearchParseEnd = try expectValue(
        debugMessages.firstIndex(of: "︽搜索页解析完成"),
        "Pipeline search trace parse completion missing"
    )
    try expect(
        firstSearchStart < firstSearchParseStart
            && firstSearchParseStart < firstFetchSuccess
            && firstFetchSuccess < firstListStart
            && firstListStart < firstTotal
            && firstTotal < firstSearchParseEnd,
        "Pipeline Android-style search debug trace order mismatch"
    )
    try expect(debugMessages.contains("┌获取书名"), "Pipeline search trace should record first result title step")
    try expect(debugMessages.contains("└Synthetic Book"), "Pipeline search trace should record first result title")
    try expect(debugMessages.contains("┌获取作者"), "Pipeline search trace should record first result author step")
    try expect(debugMessages.contains("└Fixture Author"), "Pipeline search trace should record first result author")
    try expect(
        debugMessages.filter { $0 == "︽搜索页解析完成" }.count == 2,
        "Pipeline search debug trace should record each search completion"
    )
    try expect(events.contains { $0.phase == .request }, "Pipeline trace missing request event")
    try expect(events.contains { $0.phase == .response }, "Pipeline trace missing response event")
    try expect(events.contains { $0.phase == .parse }, "Pipeline trace missing parse event")
    try expect(
        events.contains { $0.phase == .request && $0.headers["Cookie"] == "<redacted>" },
        "Pipeline trace did not redact Cookie header"
    )
    try expect(
        events.contains { $0.phase == .response && $0.headers["Set-Cookie"] == "<redacted>" },
        "Pipeline trace did not redact Set-Cookie header"
    )
    try expect(
        events.contains { $0.phase == .response && ($0.bodyByteCount ?? 0) > 0 },
        "Pipeline trace missing response body byte count"
    )
    try expect(
        events.contains { $0.phase == .response && $0.state == 10 },
        "Pipeline search response should carry Android trace state 10"
    )

    let variableSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Source Variable Search"),
        "bookSourceUrl": .string("https://source-variable-search.example.invalid/source"),
        "enabled": .bool(true),
        "searchUrl": .string("https://source-variable-search.example.invalid/search?q={keyword}"),
        "ruleSearch": .object([
            "bookList": .string("$.items[*]"),
            "name": .string("@put:{\"searchToken\":\"$.token\"}js:source.getVariable() + ':' + input.title"),
            "author": .string("$.author"),
            "bookUrl": .string("$.url"),
            "tocUrl": .string("$.toc")
        ])
    ])
    var variablePipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "https://source-variable-search.example.invalid/search?q=synthetic": SourceResponse(bodyString: """
        {"items":[{"title":"Variable Book","author":"Variable Author","url":"https://source-variable-search.example.invalid/book","toc":"https://source-variable-search.example.invalid/toc","token":"book-token"}]}
        """)
    ]))
    let variableResults = try variablePipeline.search(
        source: variableSource,
        keyword: "synthetic",
        storedVariables: ["sourceVariable": "north"]
    )
    try expect(
        variableResults.first?.name == "north:Variable Book",
        "Pipeline search should expose source.getVariable to search rules"
    )
    try expect(
        variableResults.first?.tocURL == "https://source-variable-search.example.invalid/toc",
        "Pipeline search should preserve Android ruleSearch tocUrl"
    )
    try expect(
        variableResults.first?.variable == .object(["searchToken": .string("book-token")]),
        "Pipeline search should expose Android SearchBook variable without saving source variables"
    )
}

func testSourcePipelineBodyJavaScriptResponseRewrite() throws {
    let source = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Body JS Source"),
        "bookSourceUrl": .string("https://bodyjs.example.invalid/source"),
        "enabled": .bool(true),
        "searchUrl": .string(#"https://bodyjs.example.invalid/search?q={{key}},{"bodyJs":"var data=JSON.parse(result).data; java.log('rewrote'); JSON.stringify({items:data});"}"#),
        "ruleSearch": .object([
            "bookList": .string("$.items[*]"),
            "name": .string("$.title"),
            "author": .string("$.author")
        ])
    ])
    var pipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "https://bodyjs.example.invalid/search?q=synthetic": SourceResponse(
            bodyString: #"{"data":[{"title":"Body JS Book","author":"Body JS Author"}]}"#
        )
    ]))

    let results = try pipeline.search(source: source, keyword: "synthetic")

    try expect(results.count == 1, "Source bodyJs search result count mismatch")
    try expect(results.first?.name == "Body JS Book", "Source bodyJs search result name mismatch")
    try expect(results.first?.author == "Body JS Author", "Source bodyJs search result author mismatch")
    try expect(
        pipeline.trace.events.contains { $0.phase == .parse && $0.message == "bodyJs" },
        "Source bodyJs should be recorded in parse trace"
    )
    try expect(
        pipeline.trace.events.contains { $0.phase == .debug && $0.message == "bodyJs:rewrote" },
        "Source bodyJs java.log output should be recorded in trace"
    )

    let xmlSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("XML Body Source"),
        "bookSourceUrl": .string("https://xml-body.example.invalid/source")
    ])
    let xmlRequest = SourceRequest(
        method: "GET",
        url: "https://xml-body.example.invalid/feed",
        bodyJavaScript: "java.log('should-not-run'); JSON.stringify({items:[{title:'Wrong'}]});"
    )
    var xmlPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "https://xml-body.example.invalid/feed": SourceResponse(
            headers: ["Content-Type": "application/rss+xml; charset=utf-8"],
            bodyString: "<rss><channel><title>XML Book</title></channel></rss>"
        )
    ]))
    let xmlValue = try xmlPipeline.responseValue(source: xmlSource, request: xmlRequest)
    try expect(
        xmlValue.stringValue == "<?xml version=\"1.0\"?><rss><channel><title>XML Book</title></channel></rss>",
        "Source XML response should be prefixed like Android before parsing"
    )
    try expect(
        !xmlPipeline.trace.events.contains { $0.phase == .parse && $0.message == "bodyJs" },
        "Source XML prefix path should skip bodyJs like Android"
    )

    let declaredXMLRequest = SourceRequest(
        method: "GET",
        url: "https://xml-body.example.invalid/declared",
        bodyJavaScript: "java.log('declared'); JSON.stringify({ok:true});"
    )
    var declaredXMLPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "https://xml-body.example.invalid/declared": SourceResponse(
            headers: ["Content-Type": "text/xml"],
            bodyString: "<?xml version=\"1.0\"?><rss/>"
        )
    ]))
    let declaredXMLValue = try declaredXMLPipeline.responseValue(source: xmlSource, request: declaredXMLRequest)
    try expect(
        declaredXMLValue.objectValue?["ok"] == .bool(true),
        "Source declared XML response should still run bodyJs like Android"
    )
    try expect(
        declaredXMLPipeline.trace.events.contains { $0.phase == .parse && $0.message == "bodyJs" },
        "Source declared XML bodyJs should be recorded in trace"
    )
}

func testSourceURLTemplateAndReadingLoadTOCURL() throws {
    let searchSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Relative Search Source"),
        "bookSourceUrl": .string("http://api.template.example.invalid##@tag"),
        "enabled": .bool(true),
        "searchUrl": .string("/search?keyword={{key}}"),
        "ruleSearch": .object([
            "bookList": .string("$.data[*]"),
            "name": .string("$.novelName"),
            "author": .string("$.authorName"),
            "bookUrl": .string("/novel/{{$.novelId}}?isSearch=1"),
            "coverUrl": .string("/covers/{{$.novelId}}.jpg")
        ])
    ])
    var searchPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "http://api.template.example.invalid/search?keyword=%E5%89%91%E6%9D%A5": SourceResponse(bodyString: """
        {"data":[{"novelName":"剑来","authorName":"烽火戏诸侯","novelId":42}]}
        """)
    ]))
    let searchResults = try searchPipeline.search(source: searchSource, keyword: "剑来")
    try expect(
        searchPipeline.transport.capturedRequests.map(\.url) == [
            "http://api.template.example.invalid/search?keyword=%E5%89%91%E6%9D%A5"
        ],
        "Relative search request should resolve against source URL"
    )
    try expect(
        searchResults.first?.bookURL == "http://api.template.example.invalid/novel/42?isSearch=1",
        "Search result URL template should expand JSON fields and resolve relative URL"
    )
    try expect(
        searchResults.first?.coverURL == "http://api.template.example.invalid/covers/42.jpg",
        "Search result cover URL should expand JSON fields and resolve relative URL"
    )
    try expect(
        SourceURLResolver.resolveString("//cdn.template.example.invalid/cover.jpg", bases: [searchSource.sourceURL])
            == "http://cdn.template.example.invalid/cover.jpg",
        "Scheme-relative URL should inherit source scheme"
    )
    try expect(
        SourceURLResolver.resolveString("//cdn.template.example.invalid/cover.jpg", bases: [nil])
            == "https://cdn.template.example.invalid/cover.jpg",
        "Scheme-relative URL should default to https without a base scheme"
    )
    try expect(
        SourceURLResolver.resolveString("javascript:void(0)", bases: [searchSource.sourceURL]).isEmpty,
        "JavaScript pseudo URLs should be dropped like Android getAbsoluteURL"
    )
    try expect(
        SourceURLResolver.resolveString("data:image/png;base64,AAAA", bases: [searchSource.sourceURL])
            == "data:image/png;base64,AAAA",
        "Data URLs should be preserved"
    )
    try expect(
        SourceURLResolver.resolveString(
            #"https://inline-options.example.invalid/chapter/1, {"headers":{"User-Agent":"Read"}}"#,
            bases: [searchSource.sourceURL]
        ) == "https://inline-options.example.invalid/chapter/1",
        "Absolute URL should strip Android inline URL options"
    )
    try expect(
        SourceURLResolver.resolveString(
            #"/chapter/1, {"headers":{"User-Agent":"Read"}}"#,
            bases: ["https://inline-options.example.invalid/root"]
        ) == "https://inline-options.example.invalid/chapter/1",
        "Relative URL should strip Android inline URL options before resolving"
    )
    try expect(
        SourceURLResolver.resolveString("/chapter/1", bases: ["https://inline-options.example.invalid/root,{\"charset\":\"utf-8\"}"])
            == "https://inline-options.example.invalid/chapter/1",
        "Base URL should ignore Android inline URL options"
    )

    let bareHostSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Bare Host Relative Search Source"),
        "bookSourceUrl": .string("www.bare-host.example.invalid/source"),
        "enabled": .bool(true),
        "searchUrl": .string("/search?keyword={{key}}"),
        "ruleSearch": .object([
            "bookList": .string("$.data[*]"),
            "name": .string("$.name"),
            "bookUrl": .string("/book/{{$.id}}")
        ])
    ])
    var bareHostPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "http://www.bare-host.example.invalid/search?keyword=%E5%89%91%E6%9D%A5": SourceResponse(bodyString: """
        {"data":[{"name":"剑来","id":42}]}
        """)
    ]))
    let bareHostResults = try bareHostPipeline.search(source: bareHostSource, keyword: "剑来")
    try expect(
        bareHostPipeline.transport.capturedRequests.map(\.url) == [
            "http://www.bare-host.example.invalid/search?keyword=%E5%89%91%E6%9D%A5"
        ],
        "Bare host source URL should resolve relative search URL to an HTTP request"
    )
    try expect(
        bareHostResults.first?.bookURL == "http://www.bare-host.example.invalid/book/42",
        "Bare host source URL should resolve relative search result book URL"
    )

    let bookURL = "https://reading-toc.example.invalid/book/1"
    let tocURL = "https://reading-toc.example.invalid/toc/1"
    let chapterURL = "https://reading-toc.example.invalid/chapter/1"
    let readingSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Detail TOC Source"),
        "bookSourceUrl": .string("https://reading-toc.example.invalid/source"),
        "enabled": .bool(true),
        "bookInfoUrl": .string("{bookUrl}?detail=1"),
        "contentUrl": .string("{chapterUrl}"),
        "ruleBookInfo": .object([
            "name": .string("$.title"),
            "tocUrl": .string("$.toc")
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
    var readingPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "\(bookURL)?detail=1": SourceResponse(bodyString: """
        {"title":"Readable With Detail TOC","toc":"/toc/1"}
        """),
        tocURL: SourceResponse(bodyString: """
        {"chapters":[{"title":"第一章","url":"/chapter/1, {\\"headers\\":{\\"User-Agent\\":\\"Read\\"}}"}]}
        """),
        chapterURL: SourceResponse(bodyString: """
        {"content":"正文内容"}
        """)
    ]))
    let reading = try readingPipeline.readingLoad(source: readingSource, bookURL: bookURL)
    try expect(reading.bookInfo.tocURL == tocURL, "Book info should expose resolved tocURL")
    try expect(reading.selectedChapter?.url == chapterURL, "Reading load should resolve relative chapter URL")
    try expect(reading.content?.text == "正文内容", "Reading load should use tocURL from detail before content")
    try expect(
        readingPipeline.transport.capturedRequests.map(\.url) == [
            "\(bookURL)?detail=1",
            tocURL,
            chapterURL
        ],
        "Reading load request order with detail tocURL mismatch"
    )

    let chapterVariableBookURL = "https://reading-toc.example.invalid/book/chapter-variable"
    let chapterVariableURL = "https://reading-toc.example.invalid/chapter/variable-1"
    let chapterVariableSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Chapter Variable Content Source"),
        "bookSourceUrl": .string("https://reading-toc.example.invalid/source"),
        "enabled": .bool(true),
        "bookInfoUrl": .string("{bookUrl}?detail=1"),
        "tocUrl": .string("{bookUrl}/toc"),
        "contentUrl": .string("{chapterUrl}?content=1"),
        "ruleBookInfo": .object([
            "name": .string("$.title")
        ]),
        "ruleToc": .object([
            "chapterList": .string("$.chapters[*]"),
            "chapterName": .string("$.title"),
            "chapterUrl": .string("$.url"),
            "variable": .string("$.variable")
        ]),
        "ruleContent": .object([
            "content": .string("""
                js:chapter.getVariable('token')
                + ':' + java.get('token')
                + ':' + title
                + ':' + book.getVariable('custom')
                + ':' + chapter.url
                + ':' + chapter.index
                + ':' + chapter.order
                + ':' + chapter.isVip
                + ':' + chapter.isVIP
                + ':' + chapter.isPay
                + ':' + chapter.tag
                + ':' + chapter.wordCount
                + ':' + chapter.imgUrl
                """)
        ])
    ])
    var chapterVariablePipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "\(chapterVariableBookURL)?detail=1": SourceResponse(bodyString: #"{"title":"Chapter Variable Book"}"#),
        "\(chapterVariableBookURL)/toc": SourceResponse(bodyString: """
        {"chapters":[{"title":"变量章","url":"\(chapterVariableURL)","variable":{"token":"chapter-token"},"vip":true,"pay":true,"chapterInfo":"今日更新 123字","imgUrl":"https://reading-toc.example.invalid/chapter/variable-cover.jpg"}]}
        """),
        "\(chapterVariableURL)?content=1": SourceResponse(bodyString: #"{"ignored":true}"#)
    ]))
    let chapterVariableReading = try chapterVariablePipeline.readingLoad(
        source: chapterVariableSource,
        bookURL: chapterVariableBookURL,
        storedVariables: ["custom": "book-custom", "token": "book-token"]
    )
    try expect(
        chapterVariableReading.content?.text == "chapter-token:chapter-token:变量章:book-custom:\(chapterVariableURL):0:0:true:true:true:今日更新:123字:https://reading-toc.example.invalid/chapter/variable-cover.jpg",
        "Reading load content JS should expose Android chapter object fields"
    )

    let baseMatchBookURL = "https://reading-toc.example.invalid/kuaishouv12345/"
    let baseMatchTocURL = "https://reading-toc.example.invalid/api/toc?book=12345"
    let baseMatchSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Base URL Match TOC Source"),
        "bookSourceUrl": .string("https://reading-toc.example.invalid/source"),
        "enabled": .bool(true),
        "ruleToc": .object([
            "chapterList": .string("$.chapters[*]"),
            "chapterName": .string("$.title"),
            "chapterUrl": .string(#"@js:'https://cdn.example.invalid/chapter?book=' + baseUrl.match(/kuaishouv(\d+)/)[1]"#)
        ])
    ])
    var baseMatchPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        baseMatchTocURL: SourceResponse(bodyString: """
        {"chapters":[{"title":"匹配章节","chapterId":"9"}]}
        """)
    ]))
    let baseMatchChapters = try baseMatchPipeline.chapters(
        source: baseMatchSource,
        bookURL: baseMatchBookURL,
        tocURL: baseMatchTocURL
    )
    try expect(
        baseMatchChapters.first?.url == "https://cdn.example.invalid/chapter?book=12345",
        "TOC chapter URL JavaScript should match IDs from baseUrl/bookUrl aliases"
    )

    let responseBaseSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Response Base TOC Source"),
        "bookSourceUrl": .string("https://response-base.example.invalid/source"),
        "enabled": .bool(true),
        "tocUrl": .string("{{tocUrl}}"),
        "ruleToc": .object([
            "chapterList": .string("$.chapters[*]"),
            "chapterName": .string("$.title"),
            "chapterUrl": .string("$.url")
        ])
    ])
    var responseBasePipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "https://response-base.example.invalid/book/relative/toc": SourceResponse(bodyString: """
        {"chapters":[{"title":"响应地址章节","url":"chapter/relative-1"}]}
        """)
    ]))
    let responseBaseChapters = try responseBasePipeline.chapters(
        source: responseBaseSource,
        bookURL: "/book/relative",
        tocURL: "/book/relative/toc"
    )
    try expect(
        responseBasePipeline.transport.capturedRequests.map(\.url) == [
            "https://response-base.example.invalid/book/relative/toc"
        ],
        "TOC request should resolve relative tocURL against source URL"
    )
    try expect(
        responseBaseChapters.first?.url == "https://response-base.example.invalid/book/relative/chapter/relative-1",
        "TOC chapter URL should resolve against actual response URL before source root"
    )
}

func testSourceJavaScriptChapterListRule() throws {
    let bookURL = "https://chapter-js.example.invalid/book/1"
    let source = BookSourceEnvelope(raw: [
        "bookSourceName": .string("JavaScript Chapter List Source"),
        "bookSourceUrl": .string("https://chapter-js.example.invalid/source"),
        "enabled": .bool(true),
        "ruleToc": .object([
            "chapterList": .string(#"""
            @js:
            var xu = (book.getVariable('custom') == null || book.getVariable('custom') == '') ? '0' : book.getVariable('custom');
            var gridId = (xu === '1') ? 'grid-1' : 'grid-0';
            var start = src.indexOf('<div id="' + gridId + '"');
            var end = src.indexOf('<div id="grid-', start + 10);
            if (end < 0) end = src.indexOf('<script', start + 10);
            if (end < 0) end = src.length;
            var block = src.substring(start, end);
            var list = [];
            var re = new RegExp('<a href="(/video\\d+/\\d+)"[^>]*class="episode-item"[^>]*>\\s*([^<]+)\\s*</a>', 'gi');
            var m;
            while ((m = re.exec(block)) !== null) {
              list.push({ text: m[2].trim(), href: m[1] });
            }
            list
            """#),
            "chapterName": .string("$.text"),
            "chapterUrl": .string("$.href")
        ])
    ])
    let html = """
    <html>
      <body>
        <div id="grid-0">
          <a href="/video1/101" class="episode-item"> 第一章 </a>
          <a href="/video1/102" class="episode-item"> 第二章 </a>
        </div>
        <div id="grid-1">
          <a href="/video1/201" class="episode-item"> 备用第一章 </a>
        </div>
        <script>window.done = true;</script>
      </body>
    </html>
    """
    var pipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        bookURL: SourceResponse(bodyString: html)
    ]))

    let chapters = try pipeline.chapters(source: source, bookURL: bookURL)
    try expect(
        chapters.map(\.title) == ["第一章", "第二章"],
        "JavaScript chapterList should return final expression array and read title fields"
    )
    try expect(
        chapters.map(\.url) == [
            "https://chapter-js.example.invalid/video1/101",
            "https://chapter-js.example.invalid/video1/102"
        ],
        "JavaScript chapterList should resolve relative chapter hrefs"
    )

    var customPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        bookURL: SourceResponse(bodyString: html)
    ]))
    let customChapters = try customPipeline.chapters(
        source: source,
        bookURL: bookURL,
        storedVariables: ["custom": "1"]
    )
    try expect(
        customChapters.map(\.title) == ["备用第一章"],
        "JavaScript chapterList should read book.getVariable from stored variables"
    )

    let directFieldBookURL = "https://chapter-js.example.invalid/book/direct"
    let directFieldSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("JavaScript Direct Chapter List Source"),
        "bookSourceUrl": .string("https://chapter-js.example.invalid/source"),
        "enabled": .bool(true),
        "ruleToc": .object([
            "chapterList": .string(#"""
            @js:
            var xu = (book.getVariable('custom') == null || book.getVariable('custom') == '') ? '0' : book.getVariable('custom');
            var gridId = (xu === '1') ? 'grid-1' : 'grid-0';
            var start = src.indexOf('<div id="' + gridId + '"');
            var end = src.indexOf('<div id="grid-', start + 10);
            if (end < 0) end = src.indexOf('<script', start + 10);
            if (end < 0) { end = src.length; }
            var block = src.substring(start, end);
            var list = [];
            var re = new RegExp('<a href="(/video/\\d+?/\\d+)"[^>]*class="episode-item"[^>]*>\\s*([^<]+)\\s*</a>', 'gi');
            var m;
            while ((m = re.exec(block)) !== null) {
              list.push({ text: m[2].trim(), href: m[1] });
            }
            list
            """#)
        ])
    ])
    let directFieldHTML = """
    <html>
      <body>
        <div id="grid-0">
          <a href="/video/9/101" class="episode-item"> 直接第一章 </a>
          <a href="/video/9/102" class="episode-item"> 直接第二章 </a>
        </div>
        <div id="grid-1">
          <a href="/video/9/201" class="episode-item"> 直接备用章 </a>
        </div>
      </body>
    </html>
    """
    var directFieldPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        directFieldBookURL: SourceResponse(bodyString: directFieldHTML)
    ]))
    let directFieldChapters = try directFieldPipeline.chapters(source: directFieldSource, bookURL: directFieldBookURL)
    try expect(
        directFieldChapters.map(\.title) == ["直接第一章", "直接第二章"],
        "JavaScript chapterList should read direct text fields when TOC item rules are omitted"
    )
    try expect(
        directFieldChapters.map(\.url) == [
            "https://chapter-js.example.invalid/video/9/101",
            "https://chapter-js.example.invalid/video/9/102"
        ],
        "JavaScript chapterList should read direct href fields when TOC item rules are omitted"
    )

    let androidTagFieldBookURL = "https://chapter-js.example.invalid/book/android-tag-fields"
    let androidTagFieldSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("JavaScript Android Tag Field Chapter Source"),
        "bookSourceUrl": .string("https://chapter-js.example.invalid/source"),
        "enabled": .bool(true),
        "ruleToc": .object([
            "chapterList": .string(#"""
            @js:
            var gridId = 'grid-0';
            var start = src.indexOf('<div id="' + gridId + '"');
            var end = src.indexOf('<div id="grid-', start + 10);
            if (end < 0) { end = src.indexOf('<script', start + 10); }
            if (end < 0) { end = src.length; }
            var block = src.substring(start, end);
            var list = [];
            var re = new RegExp('<a href="(/video/\\d+?/\\d+)"[^>]*class="episode-item"[^>]*>\\s*([^<]+)\\s*</a>', 'gi');
            var m;
            while ((m = re.exec(block)) !== null) {
              list.push({ text: m[2].trim(), href: m[1] });
            }
            list
            """#),
            "chapterName": .string("tag.a@text"),
            "chapterUrl": .string("tag.a@href")
        ])
    ])
    var androidTagFieldPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        androidTagFieldBookURL: SourceResponse(bodyString: directFieldHTML)
    ]))
    let androidTagFieldChapters = try androidTagFieldPipeline.chapters(
        source: androidTagFieldSource,
        bookURL: androidTagFieldBookURL
    )
    try expect(
        androidTagFieldChapters.map(\.title) == ["直接第一章", "直接第二章"],
        "JavaScript chapterList should fall back from Android tag.a text rule to generated text field"
    )
    try expect(
        androidTagFieldChapters.map(\.url) == [
            "https://chapter-js.example.invalid/video/9/101",
            "https://chapter-js.example.invalid/video/9/102"
        ],
        "JavaScript chapterList should fall back from Android tag.a href rule to generated href field"
    )

    let blockScriptBookURL = "https://chapter-js.example.invalid/book/block-script"
    let blockScriptSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("JavaScript Block Chapter List Source"),
        "bookSourceUrl": .string("https://chapter-js.example.invalid/source"),
        "enabled": .bool(true),
        "ruleToc": .object([
            "chapterList": .string(#"""
            <js>
            JSON.stringify({
              chapters: [
                { title: '块脚本第一章', url: '/block/1' },
                { title: '块脚本第二章', url: '/block/2' }
              ]
            })
            </js>
            $.chapters[*]
            """#),
            "chapterName": .string("$.title"),
            "chapterUrl": .string("$.url")
        ])
    ])
    var blockScriptPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        blockScriptBookURL: SourceResponse(bodyString: "<html></html>")
    ]))
    let blockScriptChapters = try blockScriptPipeline.chapters(source: blockScriptSource, bookURL: blockScriptBookURL)
    try expect(
        blockScriptChapters.map(\.title) == ["块脚本第一章", "块脚本第二章"],
        "JavaScript <js> chapterList should pipe JSON output into JSONPath"
    )
    try expect(
        blockScriptChapters.map(\.url) == [
            "https://chapter-js.example.invalid/block/1",
            "https://chapter-js.example.invalid/block/2"
        ],
        "JavaScript <js> chapterList should resolve piped JSONPath chapter URLs"
    )

    let emptyHrefBookURL = "https://chapter-js.example.invalid/book/empty-href"
    let emptyHrefSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("JavaScript Empty Href Chapter Source"),
        "bookSourceUrl": .string("https://chapter-js.example.invalid/source"),
        "enabled": .bool(true),
        "ruleToc": .object([
            "chapterList": .string(#"""
            @js:[
              { text: '第一卷', href: '', volume: 'true' },
              { text: '空链接第一章', href: '' },
              { text: '相对链接第二章', href: '/chapter/2' }
            ]
            """#),
            "chapterName": .string("$.text"),
            "chapterUrl": .string("$.href"),
            "isVolume": .string("$.volume")
        ])
    ])
    var emptyHrefPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        emptyHrefBookURL: SourceResponse(bodyString: "<html></html>")
    ]))
    let emptyHrefChapters = try emptyHrefPipeline.chapters(source: emptyHrefSource, bookURL: emptyHrefBookURL)
    try expect(
        emptyHrefChapters.map(\.url) == [
            "第一卷0",
            emptyHrefBookURL,
            "https://chapter-js.example.invalid/chapter/2"
        ],
        "Chapter URL should fall back to base URL when Android-style TOC item href is empty"
    )
    try expect(emptyHrefChapters.first?.isVolume == true, "Chapter list should preserve Android volume flag")

    let wanweiBookURL = "https://multi-volume.example.invalid/cx/itf/chapterList?bookId=b1"
    let wanweiSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Synthetic Multi Volume Source"),
        "bookSourceUrl": .string("https://multi-volume.example.invalid/source"),
        "enabled": .bool(true),
        "ruleToc": .object([
            "chapterList": .string(#"""
            @js:
            let v = [],
                list = [];
            JSON.parse(result).list.map($=>{
                V = $.name;
                if(v[v.length-1]!=V&&!/^\s*$/.test(V)){
                    v.push(V)
                    list.push({
                        name: '📖['+V+']📖',
                        volume: true
                    })
                }

                $.bookChapters.map($=>{
                    return list.push({
                        name: $.name,
                        url: `https://multi-volume.example.invalid/cx/itf/chapterRead?bookId=${$.bookid}&chapterId=${$.id}`,
                        info: `章节字数：${$.wordCount}　更新时间：${$.updateDate}`
                    });
                });
            });
            v.length<2?list.filter($=>!$.volume):list
            """#),
            "chapterName": .string("name"),
            "chapterUrl": .string("url"),
            "isVolume": .string("volume"),
            "updateTime": .string("info")
        ])
    ])
    var wanweiPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        wanweiBookURL: SourceResponse(bodyString: """
        {"list":[
          {"name":"第一卷","bookChapters":[{"name":"第一章","bookid":"b1","id":"c1","wordCount":"1234字","updateDate":"2026-07-06"}]},
          {"name":"第二卷","bookChapters":[{"name":"第二章","bookid":"b1","id":"c2","wordCount":"2345字","updateDate":"2026-07-07"}]}
        ]}
        """)
    ]))
    let wanweiChapters = try wanweiPipeline.chapters(source: wanweiSource, bookURL: wanweiBookURL)
    try expect(
        wanweiChapters.map(\.title) == ["📖[第一卷]📖", "第一章", "📖[第二卷]📖", "第二章"],
        "JavaScript chapterList should support Android map-key field rules: \(wanweiChapters.map(\.title))"
    )
    try expect(
        wanweiChapters.map(\.isVolume) == [true, false, true, false],
        "JavaScript chapterList should preserve generated volume items: \(wanweiChapters.map(\.isVolume)) titles=\(wanweiChapters.map(\.title))"
    )
    try expect(
        wanweiChapters.map(\.url) == [
            "📖[第一卷]📖0",
            "https://multi-volume.example.invalid/cx/itf/chapterRead?bookId=b1&chapterId=c1",
            "📖[第二卷]📖2",
            "https://multi-volume.example.invalid/cx/itf/chapterRead?bookId=b1&chapterId=c2"
        ],
        "JavaScript chapterList should resolve generated chapter URLs and volume placeholders"
    )
    try expect(
        wanweiChapters[1].wordCount == "1234字" && wanweiChapters[1].tag == "更新时间：2026-07-06",
        "JavaScript chapterList should parse generated info field"
    )

    let ajaxSearchSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("JavaScript Ajax Search Source"),
        "bookSourceUrl": .string("https://chapter-js.example.invalid/source"),
        "enabled": .bool(true),
        "searchUrl": .string("https://chapter-js.example.invalid/search-entry?q={key}"),
        "ruleSearch": .object([
            "bookList": .string(#"""
            <js>
            var payload = java.ajax('/api/search?q=' + key + ',{"headers":{"X-Ajax":"1"}}');
            JSON.parse(payload).items;
            </js>
            """#),
            "name": .string("$.title"),
            "author": .string("$.author"),
            "bookUrl": .string("$.url")
        ])
    ])
    var ajaxSearchPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "https://chapter-js.example.invalid/search-entry?q=ajax": SourceResponse(
            headers: ["Content-Type": "text/html; charset=utf-8"],
            bodyString: "<html>entry</html>"
        ),
        "https://chapter-js.example.invalid/api/search?q=ajax": SourceResponse(bodyString: """
        {"items":[{"title":"Ajax Book","author":"Ajax Author","url":"/book/ajax"}]}
        """)
    ]))
    let ajaxSearchResults = try ajaxSearchPipeline.search(source: ajaxSearchSource, keyword: "ajax")
    try expect(ajaxSearchResults.first?.name == "Ajax Book", "JavaScript java.ajax search list name mismatch")
    try expect(ajaxSearchResults.first?.author == "Ajax Author", "JavaScript java.ajax search list author mismatch")
    try expect(
        ajaxSearchResults.first?.bookURL == "https://chapter-js.example.invalid/book/ajax",
        "JavaScript java.ajax search result URL should resolve relative book URL"
    )
    try expect(
        ajaxSearchPipeline.transport.capturedRequests.map(\.url) == [
            "https://chapter-js.example.invalid/search-entry?q=ajax",
            "https://chapter-js.example.invalid/api/search?q=ajax"
        ],
        "JavaScript java.ajax should issue a traced secondary source request"
    )
    try expect(
        ajaxSearchPipeline.transport.capturedRequests.last?.headers["X-Ajax"] == "1",
        "JavaScript java.ajax should honor inline request headers"
    )
    try expect(
        ajaxSearchPipeline.trace.events.contains {
            $0.phase == .request && $0.url == "https://chapter-js.example.invalid/api/search?q=ajax"
        },
        "JavaScript java.ajax secondary request should be visible in source trace"
    )
}

func testSourceCallbackPlanner() throws {
    let planner = SourceCallbackPlanner()
    let source = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Callback Source"),
        "bookSourceUrl": .string("https://callback.example.invalid/source"),
        "eventListener": .string("true"),
        "ruleContent": .string(#"{"callBackJs":"java.log(event + ':' + book.name)"}"#)
    ])
    let plan = try expectValue(
        planner.plan(
            event: .addBookShelf,
            source: source,
            book: .object([
                "name": .string("Callback Book"),
                "bookUrl": .string("https://callback.example.invalid/book/1")
            ]),
            result: "ok"
        ),
        "Source callback planner should create plan for Android event listener source"
    )
    try expect(plan.event == .addBookShelf, "Source callback planner event mismatch")
    try expect(plan.sourceID == "https://callback.example.invalid/source", "Source callback planner source ID mismatch")
    try expect(plan.sourceName == "Callback Source", "Source callback planner source name mismatch")
    try expect(plan.script == "java.log(event + ':' + book.name)", "Source callback planner script mismatch")
    try expect(plan.result == "ok", "Source callback planner result mismatch")
    try expect(
        plan.book?.objectValue?["name"] == .string("Callback Book"),
        "Source callback planner book payload mismatch"
    )

    let disabledSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Callback Disabled Source"),
        "bookSourceUrl": .string("https://callback.example.invalid/disabled"),
        "eventListener": .bool(false),
        "ruleContent": .object([
            "callBackJs": .string("java.log(event)")
        ])
    ])
    try expect(
        planner.plan(event: .addBookShelf, source: disabledSource) == nil,
        "Source callback planner should ignore disabled event listener"
    )

    let missingScriptSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Callback Missing Script Source"),
        "bookSourceUrl": .string("https://callback.example.invalid/missing"),
        "eventListener": .number(1),
        "ruleContent": .object([
            "content": .string("$.content")
        ])
    ])
    try expect(
        planner.plan(event: .startShelfRefresh, source: missingScriptSource) == nil,
        "Source callback planner should ignore sources without callBackJs"
    )

    try expect(
        SourceCallbackEvent.allCases.map(\.rawValue) == [
            "clickAuthor",
            "longClickAuthor",
            "clickBookName",
            "longClickBookName",
            "clickCustomButton",
            "longClickCustomButton",
            "clickShareBook",
            "clickClearCache",
            "clickCopyBookUrl",
            "clickCopyTocUrl",
            "clickCopyPlayUrl",
            "clickBookLabel",
            "longClickBookLabel",
            "addBookShelf",
            "delBookShelf",
            "saveRead",
            "startRead",
            "endRead",
            "startShelfRefresh",
            "endShelfRefresh"
        ],
        "Source callback event raw values should match Android SourceCallBack constants"
    )
}

func testSourceCallbackExecutor() throws {
    let executor = SourceCallbackExecutor()
    var trace = SourceTrace()
    let plan = SourceCallbackPlan(
        event: .saveRead,
        sourceID: "https://callback-executor.example.invalid/source",
        sourceName: "Callback Executor Source",
        script: "event + ':' + book.name + ':' + chapter.title + ':' + result",
        result: "1234567890",
        book: .object([
            "name": .string("Executor Book"),
            "bookUrl": .string("https://callback-executor.example.invalid/book/1")
        ]),
        chapter: .object([
            "title": .string("Executor Chapter"),
            "url": .string("https://callback-executor.example.invalid/chapter/1"),
            "index": .number(0)
        ])
    )
    let result = executor.execute(plan, trace: &trace)
    try expect(result.succeeded, "Source callback executor should succeed for pure callback script")
    try expect(
        result.value == .string("saveRead:Executor Book:Executor Chapter:1234567890"),
        "Source callback executor injected callback globals mismatch"
    )
    try expect(
        trace.events.contains {
            $0.sourceID == "https://callback-executor.example.invalid/source"
                && $0.message == "书源回调执行完成:saveRead"
                && $0.state == 1000
        },
        "Source callback executor should record successful trace"
    )

    var statementTrace = SourceTrace()
    let statementPlan = SourceCallbackPlan(
        event: .startRead,
        sourceID: "https://callback-executor.example.invalid/source",
        script: "java.log(event); true"
    )
    let statementResult = executor.execute(statementPlan, trace: &statementTrace)
    try expect(statementResult.value == .bool(true), "Source callback executor should run statement callback scripts")
    try expect(
        statementTrace.events.contains {
            $0.sourceID == "https://callback-executor.example.invalid/source"
                && $0.message == "startRead"
        },
        "Source callback executor should append java.log output to trace"
    )
    try expect(
        statementTrace.events.contains { $0.message == "书源回调执行完成:startRead" && $0.state == 1000 },
        "Source callback executor should trace statement callback success"
    )

    var failureTrace = SourceTrace()
    let failurePlan = SourceCallbackPlan(
        event: .addBookShelf,
        sourceID: "https://callback-executor.example.invalid/source",
        script: "java.ajax('https://callback-executor.example.invalid/network')"
    )
    let failure = executor.execute(failurePlan, trace: &failureTrace)
    try expect(!failure.succeeded, "Source callback executor should fail disabled APIs")
    try expect(
        failure.errorMessage?.contains("java.ajax is disabled in the compatibility sandbox") == true,
        "Source callback executor disabled API error mismatch"
    )
    try expect(
        failureTrace.events.contains {
            $0.message.contains("书源回调执行失败:addBookShelf")
                && $0.message.contains("java.ajax is disabled in the compatibility sandbox")
                && $0.state == -1
        },
        "Source callback executor should record failed trace"
    )

    try expect(SourceCallbackExecutionResult.androidIsTrue(.string("handled")), "Source callback Android truthy string mismatch")
    try expect(SourceCallbackExecutionResult.androidIsTrue(.object(["ok": .bool(true)])), "Source callback Android object truthy mismatch")
    try expect(!SourceCallbackExecutionResult.androidIsTrue(.string("")), "Source callback Android blank falsey mismatch")
    try expect(!SourceCallbackExecutionResult.androidIsTrue(.string("null")), "Source callback Android null string falsey mismatch")
    try expect(!SourceCallbackExecutionResult.androidIsTrue(.string("no")), "Source callback Android no falsey mismatch")
    try expect(!SourceCallbackExecutionResult.androidIsTrue(.number(0)), "Source callback Android zero falsey mismatch")
    try expect(!SourceCallbackExecutionResult.androidIsTrue(.bool(false)), "Source callback Android false bool mismatch")
}

func testBookshelfSourceActionCallbackResolver() throws {
    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }

    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
        "bookSourceName": .string("Action Callback Source"),
        "bookSourceUrl": .string("https://action-callback.example.invalid/source"),
        "enabled": .bool(true),
        "eventListener": .bool(true),
        "customButton": .bool(true),
        "ruleContent": .object([
            "callBackJs": .string(
                "event === 'clickAuthor' ? '0' : event + ':' + result + ':' + book.name + ':' + (chapter ? chapter.title : '')"
            )
        ])
    ]), storageID: "action-source")
    let book = ShelfBook(
        id: "action-book",
        title: "Action Book",
        author: "Action Author",
        sourceID: "action-source",
        sourceName: "Action Callback Source",
        bookURL: "https://action-callback.example.invalid/book/1",
        kind: "玄幻, 连载\nVIP",
        wordCount: "120K",
        rawAndroidJSON: .object([
            "tocUrl": .string(" https://action-callback.example.invalid/book/1/toc ")
        ])
    )
    try repository.saveShelfBook(book)

    let actionDefaults = BookshelfBookInfoActionDefaults()
    try expect(
        actionDefaults.tocURL(for: book) == "https://action-callback.example.invalid/book/1/toc",
        "Bookshelf book info defaults should trim Android tocUrl"
    )
    try expect(
        actionDefaults.labels(for: book) == ["120K", "玄幻", "连载", "VIP"],
        "Bookshelf book info defaults should mirror Android getKindList order"
    )
    let shareText = try expectValue(
        actionDefaults.shareText(for: book),
        "Bookshelf book info defaults should build Android share text"
    )
    let shareParts = shareText.split(separator: "#", maxSplits: 1).map(String.init)
    try expect(shareParts.count == 2, "Bookshelf book info share text should contain URL and JSON payload")
    try expect(
        shareParts.first == "https://action-callback.example.invalid/book/1",
        "Bookshelf book info share text URL mismatch"
    )
    let sharePayload = try expectValue(
        try RoundTrip.decodeValue(Data(shareParts[1].utf8)).objectValue,
        "Bookshelf book info share text payload should be JSON object"
    )
    try expect(sharePayload["name"] == .string("Action Book"), "Bookshelf book info share payload name mismatch")
    try expect(sharePayload["origin"] == .string("action-source"), "Bookshelf book info share payload origin mismatch")

    var resolver = BookshelfSourceActionCallbackResolver(repository: repository)
    let handled = try resolver.handle(
        event: .clickCopyBookUrl,
        book: book,
        chapter: SourceChapter(
            title: "Action Chapter",
            url: "https://action-callback.example.invalid/chapter/1",
            order: 0
        ),
        result: "https://action-callback.example.invalid/book/1"
    )
    try expect(handled.callbackPlan?.event == .clickCopyBookUrl, "Bookshelf action callback event mismatch")
    try expect(
        handled.callbackExecutionResult?.value == .string(
            "clickCopyBookUrl:https://action-callback.example.invalid/book/1:Action Book:Action Chapter"
        ),
        "Bookshelf action callback should inject event/result/book/chapter"
    )
    try expect(!handled.shouldRunDefaultAction, "Bookshelf action callback truthy result should suppress default action")
    try expect(
        handled.trace.events.contains { $0.message == "书源回调计划:clickCopyBookUrl" }
            && handled.trace.events.contains { $0.message == "书源回调执行完成:clickCopyBookUrl" && $0.state == 1000 },
        "Bookshelf action callback should expose trace"
    )
    try expect(
        handled.trace.events.contains { $0.message == "书源回调已处理:clickCopyBookUrl" && $0.state == 1000 },
        "Bookshelf action callback handled trace mismatch"
    )

    let copyTocURL = try resolver.handle(
        event: .clickCopyTocUrl,
        book: book,
        chapter: SourceChapter(title: "Action Chapter", order: 0),
        result: "https://action-callback.example.invalid/book/1/toc"
    )
    try expect(
        copyTocURL.callbackExecutionResult?.value == .string(
            "clickCopyTocUrl:https://action-callback.example.invalid/book/1/toc:Action Book:Action Chapter"
        ),
        "Bookshelf copy TOC URL callback should inject TOC result"
    )
    try expect(!copyTocURL.shouldRunDefaultAction, "Bookshelf copy TOC URL truthy callback should suppress default copy")

    let shareBook = try resolver.handle(
        event: .clickShareBook,
        book: book,
        chapter: SourceChapter(title: "Action Chapter", order: 0),
        result: shareText
    )
    try expect(shareBook.callbackPlan?.event == .clickShareBook, "Bookshelf share callback event mismatch")
    try expect(
        shareBook.callbackExecutionResult?.value == .string("clickShareBook:\(shareText):Action Book:Action Chapter"),
        "Bookshelf share callback should inject share text result"
    )
    try expect(!shareBook.shouldRunDefaultAction, "Bookshelf share callback truthy result should suppress default share")

    let customButton = try resolver.handle(
        event: .clickCustomButton,
        book: book,
        chapter: SourceChapter(title: "Action Chapter", order: 0)
    )
    try expect(
        customButton.callbackExecutionResult?.value == .string("clickCustomButton:null:Action Book:Action Chapter"),
        "Bookshelf reader custom button callback should inject current chapter"
    )

    let longCustomButton = try resolver.handle(
        event: .longClickCustomButton,
        book: book,
        chapter: SourceChapter(title: "Action Chapter", order: 0)
    )
    try expect(
        longCustomButton.callbackExecutionResult?.value == .string("longClickCustomButton:null:Action Book:Action Chapter"),
        "Bookshelf reader long custom button callback should inject current chapter"
    )

    let labelClick = try resolver.handle(
        event: .clickBookLabel,
        book: book,
        result: "玄幻"
    )
    try expect(
        labelClick.callbackExecutionResult?.value == .string("clickBookLabel:玄幻:Action Book:"),
        "Bookshelf label click callback should inject label result"
    )

    let labelLongClick = try resolver.handle(
        event: .longClickBookLabel,
        book: book,
        result: "连载"
    )
    try expect(
        labelLongClick.callbackExecutionResult?.value == .string("longClickBookLabel:连载:Action Book:"),
        "Bookshelf label long-click callback should inject label result"
    )

    let longAuthor = try resolver.handle(
        event: .longClickAuthor,
        book: book,
        result: "Action Author"
    )
    try expect(
        longAuthor.callbackExecutionResult?.value == .string("longClickAuthor:Action Author:Action Book:"),
        "Bookshelf author long-click callback should inject author result"
    )

    let longBookName = try resolver.handle(
        event: .longClickBookName,
        book: book,
        result: "Action Book"
    )
    try expect(
        longBookName.callbackExecutionResult?.value == .string("longClickBookName:Action Book:Action Book:"),
        "Bookshelf book-name long-click callback should inject name result"
    )

    let copyPlayURL = try resolver.handleCopyPlayURL(
        book: book,
        chapter: SourceChapter(title: "Action Chapter", url: "https://action-callback.example.invalid/play-chapter", order: 0),
        playURL: " https://media.example.invalid/video.m3u8 "
    )
    try expect(copyPlayURL.callbackPlan?.event == .clickCopyPlayUrl, "Bookshelf copy play URL callback event mismatch")
    try expect(
        copyPlayURL.callbackExecutionResult?.value == .string(
            "clickCopyPlayUrl:https://media.example.invalid/video.m3u8:Action Book:Action Chapter"
        ),
        "Bookshelf copy play URL callback should inject play URL result"
    )
    try expect(!copyPlayURL.shouldRunDefaultAction, "Bookshelf copy play URL truthy callback should suppress default copy")

    let missingPlayURL = try resolver.handleCopyPlayURL(
        book: book,
        chapter: SourceChapter(title: "Action Chapter", order: 0),
        playURL: "  "
    )
    try expect(missingPlayURL.callbackPlan == nil, "Bookshelf missing play URL should not create callback plan")
    try expect(!missingPlayURL.shouldRunDefaultAction, "Bookshelf missing play URL should not run default copy")
    try expect(
        missingPlayURL.trace.events.contains { $0.message == "暂无播放地址" && $0.state == -1 },
        "Bookshelf missing play URL should expose trace"
    )

    let fallback = try resolver.handle(event: .clickAuthor, book: book, result: "Action Author")
    try expect(
        fallback.callbackExecutionResult?.value == .string("0"),
        "Bookshelf action callback falsey script result mismatch"
    )
    try expect(fallback.shouldRunDefaultAction, "Bookshelf action callback falsey result should run default action")
    try expect(
        fallback.trace.events.contains { $0.message == "书源回调未处理:clickAuthor，执行默认动作" && $0.state == 1000 },
        "Bookshelf action callback falsey result should trace default action"
    )

    let noSource = try resolver.handle(
        event: .clickBookName,
        book: ShelfBook(id: "local-book", title: "Local Book")
    )
    try expect(noSource.callbackPlan == nil, "Bookshelf action callback without source should not create plan")
    try expect(noSource.shouldRunDefaultAction, "Bookshelf action callback without source should run default action")
    try expect(
        noSource.trace.events.contains { $0.message == "书源回调跳过:clickBookName，执行默认动作" },
        "Bookshelf action callback without source should trace default action"
    )

    _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
        "bookSourceName": .string("Throwing Callback Source"),
        "bookSourceUrl": .string("throw-source"),
        "eventListener": .bool(true),
        "ruleContent": .object([
            "callBackJs": .string("throw new Error('boom')")
        ])
    ]), storageID: "throw-source")
    let throwingBook = ShelfBook(
        id: "throw-book",
        title: "Throw Book",
        sourceID: "throw-source",
        sourceName: "Throwing Callback Source"
    )
    let failed = try resolver.handle(event: .clickCustomButton, book: throwingBook)
    try expect(failed.callbackExecutionResult?.succeeded == false, "Bookshelf action callback failure should be reported")
    try expect(!failed.shouldRunDefaultAction, "Bookshelf action callback failure should mirror Android and not run fallback")
    try expect(
        failed.trace.events.contains { $0.message == "书源回调失败:clickCustomButton，不执行默认动作" && $0.state == -1 },
        "Bookshelf action callback failure should trace suppressed default action"
    )
}

func testBookSourceCheckRunner() throws {
    let bookURL = "https://check.example.invalid/book/1"
    let chapterURL = "\(bookURL)/chapter/1"
    let source = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Check Synthetic Source"),
        "bookSourceUrl": .string("https://check.example.invalid/source"),
        "enabled": .bool(true),
        "searchUrl": .string("https://check.example.invalid/search?q={keyword}"),
        "bookUrl": .string("{{bookUrl}}?detail=1"),
        "tocUrl": .string("{{bookUrl}}/toc"),
        "contentUrl": .string("{{chapterUrl}}"),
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
    ])
    let transport = MockSourceTransport(responses: [
        "https://check.example.invalid/search?q=synthetic": SourceResponse(bodyString: """
        {
          "items": [
            {
              "title": "Check Book",
              "author": "Check Author",
              "bookUrl": "\(bookURL)"
            }
          ]
        }
        """),
        "\(bookURL)?detail=1": SourceResponse(bodyString: """
        {
          "title": "Check Book",
          "author": "Check Author"
        }
        """),
        "\(bookURL)/toc": SourceResponse(bodyString: """
        {
          "chapters": [
            {"title": "Chapter 1", "url": "\(chapterURL)"}
          ]
        }
        """),
        chapterURL: SourceResponse(bodyString: """
        {
          "paragraphs": ["checked content"]
        }
        """)
    ])
    var runner = BookSourceCheckRunner(
        pipeline: SourcePipeline(transport: transport),
        options: BookSourceCheckOptions(keyword: "synthetic")
    )

    let result = runner.check(source: source)

    try expect(result.status == .success, "Book source check runner status mismatch")
    try expect(result.issues.isEmpty, "Book source check runner should not report issues")
    try expect(
        result.clearedGroups == ["搜索链接规则为空", "搜索详情链接为空"],
        "Book source check runner cleared search prompt groups mismatch"
    )
    try expect(result.statusSummary?.state == 1000, "Book source check runner success state mismatch")
    try expect(result.statusSummary?.displayText.contains("校验成功") == true, "Book source check runner success summary mismatch")
    try expect(
        runner.pipeline.transport.capturedRequests.map(\.url) == [
            "https://check.example.invalid/search?q=synthetic",
            "\(bookURL)?detail=1",
            "\(bookURL)/toc",
            chapterURL
        ],
        "Book source check runner request order mismatch"
    )
    try expect(
        SourceTraceFormatter().rows(from: result.trace).contains { $0.phase == .debug && $0.title == "校验成功" },
        "Book source check runner trace summary missing"
    )
    let legacyDecodedResult = try JSONDecoder().decode(
        BookSourceCheckResult.self,
        from: Data(#"{"sourceID":"legacy-source","status":"success"}"#.utf8)
    )
    try expect(
        legacyDecodedResult.clearedGroups.isEmpty,
        "Book source check legacy result should decode missing clearedGroups as empty"
    )
    var sourceKeywordSource = source
    sourceKeywordSource.raw["ruleSearch"] = .object([
        "checkKeyWord": .string("source-key"),
        "bookList": .string("$.items[*]"),
        "name": .string("$.title"),
        "author": .string("$.author"),
        "bookUrl": .string("$.bookUrl")
    ])
    var sourceKeywordRunner = BookSourceCheckRunner(
        pipeline: SourcePipeline(transport: MockSourceTransport(responses: [
            "https://check.example.invalid/search?q=source-key": SourceResponse(bodyString: """
            {"items":[{"title":"Check Book","author":"Check Author","bookUrl":"\(bookURL)"}]}
            """)
        ])),
        options: BookSourceCheckOptions(keyword: "global-key", checkInfo: false)
    )
    let sourceKeywordResult = sourceKeywordRunner.check(source: sourceKeywordSource)
    try expect(sourceKeywordResult.status == .success, "Book source check source keyword status mismatch")
    try expect(
        sourceKeywordResult.clearedGroups == ["搜索链接规则为空"],
        "Book source check source keyword cleared group mismatch"
    )
    try expect(
        sourceKeywordRunner.pipeline.transport.capturedRequests.map(\.url) == [
            "https://check.example.invalid/search?q=source-key"
        ],
        "Book source check should prefer Android ruleSearch.checkKeyWord"
    )

    var invalidKeywordSource = sourceKeywordSource
    invalidKeywordSource.raw["ruleSearch"] = .object([
        "checkKeyWord": .string("http://invalid-keyword.example.invalid"),
        "bookList": .string("$.items[*]"),
        "name": .string("$.title"),
        "author": .string("$.author"),
        "bookUrl": .string("$.bookUrl")
    ])
    var invalidKeywordRunner = BookSourceCheckRunner(
        pipeline: SourcePipeline(transport: MockSourceTransport(responses: [
            "https://check.example.invalid/search?q=global-key": SourceResponse(bodyString: """
            {"items":[{"title":"Check Book","author":"Check Author","bookUrl":"\(bookURL)"}]}
            """)
        ])),
        options: BookSourceCheckOptions(keyword: "global-key", checkInfo: false)
    )
    let invalidKeywordResult = invalidKeywordRunner.check(source: invalidKeywordSource)
    try expect(invalidKeywordResult.status == .success, "Book source check invalid source keyword status mismatch")
    try expect(
        invalidKeywordRunner.pipeline.transport.capturedRequests.map(\.url) == [
            "https://check.example.invalid/search?q=global-key"
        ],
        "Book source check should ignore Android checkKeyWord containing http"
    )

    var badRuleSource = source
    badRuleSource.raw["ruleSearch"] = .object([
        "bookList": .string("$."),
        "name": .string("$.title"),
        "bookUrl": .string("$.bookUrl")
    ])
    var badRuleRunner = BookSourceCheckRunner(
        pipeline: SourcePipeline(transport: MockSourceTransport(responses: [
            "https://check.example.invalid/search?q=synthetic": SourceResponse(bodyString: #"{"items":[]}"#)
        ])),
        options: BookSourceCheckOptions(keyword: "synthetic")
    )
    let badRuleResult = badRuleRunner.check(source: badRuleSource)
    try expect(badRuleResult.status == .failed, "Book source check bad rule status mismatch")
    try expect(
        badRuleResult.issues.first?.group == "js失效",
        "Book source check bad rule should use Android js failure group"
    )
    try expect(
        badRuleResult.statusSummary?.displayText.contains("校验失败:") == true,
        "Book source check bad rule summary mismatch"
    )
    var domainRunner = BookSourceCheckRunner(
        pipeline: SourcePipeline(transport: MockSourceTransport(responses: [
            "https://check.example.invalid/search?q=synthetic": SourceResponse(bodyString: """
            {
              "items": [
                {
                  "title": "Check Book",
                  "author": "Check Author",
                  "bookUrl": "\(bookURL)"
                }
              ]
            }
            """)
        ])),
        options: BookSourceCheckOptions(
            keyword: "synthetic",
            checkDomain: true,
            checkInfo: false,
            checkToc: false,
            checkContent: false
        ),
        domainProbe: SmokeBookSourceDomainProbe(reachableURLs: ["https://check.example.invalid/source"])
    )
    let domainResult = domainRunner.check(source: source)
    try expect(domainResult.status == .success, "Book source check reachable domain status mismatch")
    try expect(domainResult.issues.isEmpty, "Book source check reachable domain should not report issues")
    try expect(
        domainRunner.pipeline.transport.capturedRequests.map(\.url) == [
            "https://check.example.invalid/search?q=synthetic"
        ],
        "Book source check reachable domain should continue search"
    )
    try expect(
        SourceTraceFormatter().rows(from: domainResult.trace).contains { $0.phase == .debug && $0.title == "检测域名" },
        "Book source check reachable domain trace missing"
    )

    var unreachableDomainRunner = BookSourceCheckRunner(
        pipeline: SourcePipeline(transport: MockSourceTransport(responses: [
            "https://check.example.invalid/search?q=synthetic": SourceResponse(bodyString: #"{"items":[]}"#)
        ])),
        options: BookSourceCheckOptions(keyword: "synthetic", checkDomain: true),
        domainProbe: SmokeBookSourceDomainProbe(reachableURLs: [])
    )
    let unreachableDomainResult = unreachableDomainRunner.check(source: source)
    try expect(unreachableDomainResult.status == .failed, "Book source check unreachable domain status mismatch")
    try expect(unreachableDomainResult.issues.first?.group == "域名失效", "Book source check unreachable domain group mismatch")
    try expect(unreachableDomainResult.issues.first?.message == "源地址不可访问", "Book source check unreachable domain message mismatch")
    try expect(
        unreachableDomainResult.statusSummary?.displayText.contains("校验失败:源地址不可访问") == true,
        "Book source check unreachable domain summary should use Android final failure message"
    )
    try expect(
        unreachableDomainRunner.pipeline.transport.capturedRequests.isEmpty,
        "Book source check unreachable domain should stop before search"
    )
    try expect(
        unreachableDomainResult.responseTimeMilliseconds >= 180_000,
        "Book source check unreachable domain should include timeout penalty"
    )

    var invalidDomainRunner = BookSourceCheckRunner(
        pipeline: SourcePipeline(transport: MockSourceTransport(responses: [:])),
        options: BookSourceCheckOptions(keyword: "synthetic", checkDomain: true),
        domainProbe: SmokeBookSourceDomainProbe(reachableURLs: [])
    )
    let invalidDomainResult = invalidDomainRunner.check(source: BookSourceEnvelope(raw: [
        "bookSourceName": .string("Invalid Domain Source"),
        "bookSourceUrl": .string("ftp://invalid-domain.example.invalid/source"),
        "enabled": .bool(true),
        "searchUrl": .string("https://invalid-domain.example.invalid/search?q={keyword}")
    ]))
    try expect(invalidDomainResult.status == .failed, "Book source check invalid domain status mismatch")
    try expect(invalidDomainResult.issues.first?.group == "域名失效", "Book source check invalid domain group mismatch")
    try expect(invalidDomainResult.issues.first?.message == "源地址不是http链接", "Book source check invalid domain message mismatch")

    var infoDisabledRunner = BookSourceCheckRunner(
        pipeline: SourcePipeline(transport: MockSourceTransport(responses: [
            "https://check.example.invalid/search?q=synthetic": SourceResponse(bodyString: """
            {
              "items": [
                {
                  "title": "Check Book",
                  "author": "Check Author",
                  "bookUrl": "\(bookURL)"
                }
              ]
            }
            """)
        ])),
        options: BookSourceCheckOptions(
            keyword: "synthetic",
            checkInfo: false,
            checkToc: true,
            checkContent: true
        )
    )
    let infoDisabledResult = infoDisabledRunner.check(source: source)
    try expect(infoDisabledResult.status == .success, "Book source check disabled info status mismatch")
    try expect(
        infoDisabledResult.clearedGroups == ["搜索链接规则为空"],
        "Book source check disabled info cleared group mismatch"
    )
    try expect(
        infoDisabledRunner.pipeline.transport.capturedRequests.map(\.url) == [
            "https://check.example.invalid/search?q=synthetic"
        ],
        "Book source check should skip detail/toc/content when Android checkInfo is disabled"
    )

    let successPlan = BookSourceCheckResultApplier().applicationPlan(
        source: BookSourceEnvelope(raw: [
            "bookSourceName": .string("Checked Source"),
            "bookSourceUrl": .string("https://check.example.invalid/source"),
            "bookSourceGroup": .string("compatibility,搜索失效,搜索链接规则为空"),
            "bookSourceComment": .string("// Error: 旧错误\n\n保留普通评论"),
            "unknownCompatibilityField": .string("preserve")
        ]),
        result: result,
        writesSourceComment: true
    )
    try expect(successPlan.updatedGroups == ["compatibility"], "Book source check success should clear managed groups")
    try expect(successPlan.removedGroups == ["搜索失效", "搜索链接规则为空"], "Book source check success removed group mismatch")
    let promptPreservingPlan = BookSourceCheckResultApplier().applicationPlan(
        source: BookSourceEnvelope(raw: [
            "bookSourceName": .string("Prompt Preserving Source"),
            "bookSourceUrl": .string("https://prompt-preserve.example.invalid/source"),
            "bookSourceGroup": .string("compatibility,搜索失效,搜索链接规则为空,发现规则为空,搜索详情链接为空")
        ]),
        result: BookSourceCheckResult(
            sourceID: "https://prompt-preserve.example.invalid/source",
            status: .success
        )
    )
    try expect(
        promptPreservingPlan.updatedGroups == ["compatibility", "搜索链接规则为空", "发现规则为空", "搜索详情链接为空"],
        "Book source check should preserve prompt groups that this check did not explicitly clear"
    )
    try expect(
        promptPreservingPlan.removedGroups == ["搜索失效"],
        "Book source check should still clear Android invalid groups before each check"
    )
    try expect(successPlan.updatedSource.raw["respondTime"] != nil, "Book source check success should write respondTime")
    try expect(
        successPlan.updatedSource.raw["bookSourceComment"] == .string("保留普通评论"),
        "Book source check success should clear Android error comment"
    )
    try expect(
        successPlan.updatedSource.raw["unknownCompatibilityField"] == .string("preserve"),
        "Book source check apply should preserve unknown fields"
    )

    let discoveryBookURL = "https://discovery-check.example.invalid/book/1"
    let discoveryChapterURL = "\(discoveryBookURL)/chapter/1"
    let discoverySource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Discovery Check Source"),
        "bookSourceUrl": .string("https://discovery-check.example.invalid/source"),
        "enabled": .bool(true),
        "exploreUrl": .string("https://discovery-check.example.invalid/explore"),
        "bookUrl": .string("{{bookUrl}}?detail=1"),
        "tocUrl": .string("{{bookUrl}}/toc"),
        "contentUrl": .string("{{chapterUrl}}"),
        "ruleExplore": .object([
            "exploreList": .string("$.items[*]"),
            "title": .string("$.title"),
            "url": .string("$.url")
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
    ])
    var discoveryRunner = BookSourceCheckRunner(
        pipeline: SourcePipeline(transport: MockSourceTransport(responses: [
            "https://discovery-check.example.invalid/explore": SourceResponse(bodyString: """
            {
              "items": [
                {
                  "title": "Discovery Book",
                  "url": "\(discoveryBookURL)"
                }
              ]
            }
            """),
            "\(discoveryBookURL)?detail=1": SourceResponse(bodyString: """
            {
              "title": "Discovery Book",
              "author": "Discovery Author"
            }
            """),
            "\(discoveryBookURL)/toc": SourceResponse(bodyString: """
            {
              "chapters": [
                {"title": "Chapter 1", "url": "\(discoveryChapterURL)"}
              ]
            }
            """),
            discoveryChapterURL: SourceResponse(bodyString: """
            {
              "paragraphs": ["discovery checked content"]
            }
            """)
        ])),
        options: BookSourceCheckOptions(keyword: "synthetic", checkSearch: false, checkDiscovery: true)
    )
    let discoveryResult = discoveryRunner.check(source: discoverySource)
    try expect(discoveryResult.status == .success, "Book source discovery check status mismatch")
    try expect(discoveryResult.issues.isEmpty, "Book source discovery check should not report issues")
    try expect(
        discoveryResult.clearedGroups == ["发现规则为空", "发现详情链接为空"],
        "Book source discovery check cleared prompt groups mismatch"
    )
    try expect(
        discoveryRunner.pipeline.transport.capturedRequests.map(\.url) == [
            "https://discovery-check.example.invalid/explore",
            "\(discoveryBookURL)?detail=1",
            "\(discoveryBookURL)/toc",
            discoveryChapterURL
        ],
        "Book source discovery check request order mismatch"
    )
    let discoveryPlan = BookSourceCheckResultApplier().applicationPlan(
        source: BookSourceEnvelope(raw: [
            "bookSourceName": .string("Discovery Checked Source"),
            "bookSourceUrl": .string("https://discovery-check.example.invalid/source"),
            "bookSourceGroup": .string("compatibility,发现失效,发现规则为空,发现详情链接为空")
        ]),
        result: discoveryResult
    )
    try expect(discoveryPlan.updatedGroups == ["compatibility"], "Book source discovery check success should clear managed groups")

    var emptyDiscoveryRunner = BookSourceCheckRunner(
        pipeline: SourcePipeline(transport: MockSourceTransport(responses: [
            "https://empty-discovery-check.example.invalid/explore": SourceResponse(bodyString: #"{"items":[]}"#)
        ])),
        options: BookSourceCheckOptions(
            keyword: "synthetic",
            checkSearch: false,
            checkDiscovery: true,
            checkInfo: false,
            checkToc: false,
            checkContent: false
        )
    )
    let emptyDiscoveryResult = emptyDiscoveryRunner.check(source: BookSourceEnvelope(raw: [
        "bookSourceName": .string("Empty Discovery"),
        "bookSourceUrl": .string("https://empty-discovery-check.example.invalid/source"),
        "enabled": .bool(true),
        "exploreUrl": .string("https://empty-discovery-check.example.invalid/explore"),
        "ruleExplore": .object([
            "exploreList": .string("$.items[*]"),
            "title": .string("$.title")
        ])
    ]))
    try expect(emptyDiscoveryResult.status == .failed, "Book source empty discovery status mismatch")
    try expect(emptyDiscoveryResult.issues.first?.group == "发现失效", "Book source empty discovery group mismatch")

    var missingDiscoveryRuleRunner = BookSourceCheckRunner(
        pipeline: SourcePipeline(transport: MockSourceTransport(responses: [:])),
        options: BookSourceCheckOptions(keyword: "synthetic", checkSearch: false, checkDiscovery: true)
    )
    let missingDiscoveryRuleResult = missingDiscoveryRuleRunner.check(source: BookSourceEnvelope(raw: [
        "bookSourceName": .string("Missing Discovery Rule"),
        "bookSourceUrl": .string("https://missing-discovery-rule.example.invalid/source"),
        "enabled": .bool(true),
        "exploreUrl": .string("https://missing-discovery-rule.example.invalid/explore")
    ]))
    try expect(missingDiscoveryRuleResult.status == .success, "Book source missing discovery rule should be a warning")
    try expect(missingDiscoveryRuleResult.issues.first?.group == "发现规则为空", "Book source missing discovery rule group mismatch")
    try expect(
        missingDiscoveryRuleResult.issues.first?.isFailure == false,
        "Book source missing discovery rule severity mismatch"
    )
    try expect(
        missingDiscoveryRuleResult.clearedGroups.isEmpty,
        "Book source missing discovery rule should not clear discovery prompt group"
    )
    try expect(
        missingDiscoveryRuleResult.statusSummary?.isError == false,
        "Book source missing discovery rule summary should not be error"
    )
    try expect(
        missingDiscoveryRuleRunner.pipeline.transport.capturedRequests.isEmpty,
        "Book source missing discovery rule should not send request"
    )
    let missingDiscoveryRulePlan = BookSourceCheckResultApplier().applicationPlan(
        source: BookSourceEnvelope(raw: [
            "bookSourceName": .string("Missing Discovery Rule"),
            "bookSourceUrl": .string("https://missing-discovery-rule.example.invalid/source"),
            "bookSourceGroup": .string("compatibility")
        ]),
        result: missingDiscoveryRuleResult
    )
    try expect(
        missingDiscoveryRulePlan.updatedGroups == ["compatibility", "发现规则为空"],
        "Book source missing discovery rule apply group mismatch"
    )

    var multiFailureRunner = BookSourceCheckRunner(
        pipeline: SourcePipeline(transport: MockSourceTransport(responses: [
            "https://multi-failure-check.example.invalid/search?q=synthetic": SourceResponse(bodyString: #"{"items":[]}"#),
            "https://multi-failure-check.example.invalid/explore": SourceResponse(bodyString: #"{"items":[]}"#)
        ])),
        options: BookSourceCheckOptions(
            keyword: "synthetic",
            checkSearch: true,
            checkDiscovery: true,
            checkInfo: false,
            checkToc: false,
            checkContent: false
        )
    )
    let multiFailureResult = multiFailureRunner.check(source: BookSourceEnvelope(raw: [
        "bookSourceName": .string("Multi Failure Source"),
        "bookSourceUrl": .string("https://multi-failure-check.example.invalid/source"),
        "enabled": .bool(true),
        "searchUrl": .string("https://multi-failure-check.example.invalid/search?q={keyword}"),
        "exploreUrl": .string("https://multi-failure-check.example.invalid/explore"),
        "ruleSearch": .object([
            "bookList": .string("$.items[*]"),
            "name": .string("$.title")
        ]),
        "ruleExplore": .object([
            "exploreList": .string("$.items[*]"),
            "title": .string("$.title")
        ])
    ]))
    try expect(multiFailureResult.status == .failed, "Book source multi failure status mismatch")
    try expect(
        multiFailureResult.issues.map(\.group) == ["搜索失效", "发现失效"],
        "Book source multi failure groups mismatch"
    )
    try expect(
        multiFailureResult.failureMessage == "搜索失效,发现失效",
        "Book source multi failure message should aggregate Android invalid groups"
    )
    try expect(
        multiFailureResult.statusSummary?.displayText.contains("校验失败:搜索失效,发现失效") == true,
        "Book source multi failure summary should aggregate failures"
    )
    let multiFailurePlan = BookSourceCheckResultApplier().applicationPlan(
        source: BookSourceEnvelope(raw: [
            "bookSourceName": .string("Stored Multi Failure"),
            "bookSourceUrl": .string("https://multi-failure-check.example.invalid/source"),
            "bookSourceGroup": .string("compatibility,搜索链接规则为空"),
            "bookSourceComment": .string("// Error: 旧错误\n\n保留多失败评论")
        ]),
        result: multiFailureResult,
        writesSourceComment: true
    )
    try expect(
        multiFailurePlan.updatedGroups == ["compatibility", "搜索失效", "发现失效"],
        "Book source multi failure apply group mismatch"
    )
    try expect(
        multiFailurePlan.updatedSource.raw["bookSourceComment"] == .string("// Error: 搜索失效,发现失效\n\n保留多失败评论"),
        "Book source multi failure comment should aggregate failures"
    )

    var missingURLRunner = BookSourceCheckRunner(
        pipeline: SourcePipeline(transport: MockSourceTransport(responses: [:])),
        options: BookSourceCheckOptions(keyword: "synthetic")
    )
    let missingURLResult = missingURLRunner.check(source: BookSourceEnvelope(raw: [
        "bookSourceName": .string("Missing Search URL"),
        "bookSourceUrl": .string("https://missing-check.example.invalid/source"),
        "enabled": .bool(true)
    ]))
    try expect(missingURLResult.status == .success, "Book source check missing URL should be a warning")
    try expect(missingURLResult.issues.first?.group == "搜索链接规则为空", "Book source check missing URL group mismatch")
    try expect(missingURLResult.issues.first?.isFailure == false, "Book source check missing URL issue severity mismatch")
    try expect(missingURLResult.clearedGroups.isEmpty, "Book source check missing URL should not clear search prompt group")
    try expect(missingURLResult.statusSummary?.isError == false, "Book source check missing URL summary should not be error")
    let missingURLPlan = BookSourceCheckResultApplier().applicationPlan(
        source: BookSourceEnvelope(raw: [
            "bookSourceName": .string("Missing Search URL"),
            "bookSourceUrl": .string("https://missing-check.example.invalid/source"),
            "bookSourceGroup": .string("compatibility")
        ]),
        result: missingURLResult
    )
    try expect(missingURLPlan.updatedGroups == ["compatibility", "搜索链接规则为空"], "Book source check missing URL apply group mismatch")

    var emptyRunner = BookSourceCheckRunner(
        pipeline: SourcePipeline(transport: MockSourceTransport(responses: [
            "https://empty-check.example.invalid/search?q=synthetic": SourceResponse(bodyString: #"{"items":[]}"#)
        ])),
        options: BookSourceCheckOptions(keyword: "synthetic", checkInfo: false, checkToc: false, checkContent: false)
    )
    let emptyResult = emptyRunner.check(source: BookSourceEnvelope(raw: [
        "bookSourceName": .string("Empty Search"),
        "bookSourceUrl": .string("https://empty-check.example.invalid/source"),
        "enabled": .bool(true),
        "searchUrl": .string("https://empty-check.example.invalid/search?q={keyword}"),
        "ruleSearch": .object([
            "bookList": .string("$.items[*]"),
            "name": .string("$.title")
        ])
    ]))
    try expect(emptyResult.status == .failed, "Book source check empty search status mismatch")
    try expect(emptyResult.issues.first?.group == "搜索失效", "Book source check empty search group mismatch")
    try expect(
        emptyResult.clearedGroups == ["搜索链接规则为空"],
        "Book source check empty search cleared group mismatch"
    )
    try expect(emptyResult.responseTimeMilliseconds >= 180_000, "Book source check failure should include timeout penalty")
    try expect(emptyResult.statusSummary?.displayText.contains("校验失败:搜索失效") == true, "Book source check empty search summary mismatch")

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    _ = try repository.saveBookSource(BookSourceEnvelope(raw: [
        "bookSourceName": .string("Stored Empty Search"),
        "bookSourceUrl": .string("https://empty-check.example.invalid/source"),
        "bookSourceGroup": .string("compatibility,搜索链接规则为空"),
        "bookSourceComment": .string("// Error: 旧错误\n\n保留仓库评论"),
        "unknownCompatibilityField": .string("preserve-check")
    ]))
    let storedPlan = try expectValue(
        repository.applyBookSourceCheckResult(emptyResult, writesSourceComment: true),
        "Book source check repository apply returned nil"
    )
    let storedSource = try expectValue(
        repository.bookSource(id: "https://empty-check.example.invalid/source"),
        "Book source check repository source missing"
    )
    try expect(storedPlan.updatedGroups == ["compatibility", "搜索失效"], "Book source check repository plan groups mismatch")
    try expect(storedSource.raw["bookSourceGroup"] == .string("compatibility,搜索失效"), "Book source check repository group mismatch")
    try expect(storedSource.raw["respondTime"] == .number(Double(emptyResult.responseTimeMilliseconds)), "Book source check repository respondTime mismatch")
    try expect(
        storedSource.raw["bookSourceComment"] == .string("// Error: 搜索失效\n\n保留仓库评论"),
        "Book source check repository should write Android error comment"
    )
    try expect(storedSource.raw["unknownCompatibilityField"] == .string("preserve-check"), "Book source check repository lost unknown field")
}

func testSourceCookieIsolationAcrossSources() throws {
    func makeSource(name: String, sourceURL: String, searchURL: String) -> BookSourceEnvelope {
        return BookSourceEnvelope(raw: [
            "bookSourceName": .string(name),
            "bookSourceUrl": .string(sourceURL),
            "enabled": .bool(true),
            "searchUrl": .string(searchURL),
            "ruleSearch": .object([
                "bookList": .string("$.items[*]"),
                "name": .string("$.title")
            ])
        ])
    }

    let sourceA = makeSource(
        name: "Cookie Source A",
        sourceURL: "https://cookie-a.example.invalid/source",
        searchURL: "https://cookie-a.example.invalid/search?q={keyword}"
    )
    let sourceB = makeSource(
        name: "Cookie Source B",
        sourceURL: "https://cookie-b.example.invalid/source",
        searchURL: "https://cookie-b.example.invalid/search?q={keyword}"
    )
    let responseBody = Data(#"{"items":[{"title":"Cookie Book"}]}"#.utf8)
    let transport = MockSourceTransport(responses: [
        "https://cookie-a.example.invalid/search?q=synthetic": SourceResponse(
            headers: ["Set-Cookie": "sid=source-a; Path=/"],
            body: responseBody
        ),
        "https://cookie-b.example.invalid/search?q=synthetic": SourceResponse(
            headers: ["Set-Cookie": "sid=source-b; Path=/"],
            body: responseBody
        )
    ])
    var pipeline = SourcePipeline(transport: transport)

    _ = try pipeline.search(source: sourceA, keyword: "synthetic")
    _ = try pipeline.search(source: sourceB, keyword: "synthetic")
    _ = try pipeline.search(source: sourceA, keyword: "synthetic")
    _ = try pipeline.search(source: sourceB, keyword: "synthetic")

    let captured = pipeline.transport.capturedRequests
    try expect(captured.count == 4, "Cookie isolation captured request count mismatch")
    try expect(captured[0].headers["Cookie"] == nil, "Source A first request should not carry Cookie")
    try expect(captured[1].headers["Cookie"] == nil, "Source B first request should not carry Cookie")
    try expect(captured[2].headers["Cookie"] == "sid=source-a", "Source A cookie isolation mismatch")
    try expect(captured[3].headers["Cookie"] == "sid=source-b", "Source B cookie isolation mismatch")

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    try repository.saveCookieStore(pipeline.cookieStore)
    let storedCookieStore = try repository.cookieStore()

    try expect(
        storedCookieStore.cookies(for: "https://cookie-a.example.invalid/source")["sid"] == "source-a",
        "Stored source A cookie mismatch"
    )
    try expect(
        storedCookieStore.cookies(for: "https://cookie-b.example.invalid/source")["sid"] == "source-b",
        "Stored source B cookie mismatch"
    )

    var refreshedStore = SourceCookieStore()
    refreshedStore.setCookie(
        name: "sid",
        value: "source-a-refreshed",
        sourceID: "https://cookie-a.example.invalid/source"
    )
    try repository.saveCookieStore(refreshedStore)
    let refreshedStoredCookieStore = try repository.cookieStore()
    try expect(
        refreshedStoredCookieStore.cookies(for: "https://cookie-a.example.invalid/source")["sid"] == "source-a-refreshed",
        "Refreshed source A cookie mismatch"
    )
    try expect(
        refreshedStoredCookieStore.cookies(for: "https://cookie-b.example.invalid/source").isEmpty,
        "Stale source B cookies should be removed when saving a full cookie store"
    )
}

func testWebLoginCookieBridge() throws {
    #if canImport(WebKit)
    let sourceID = "https://login.example.invalid/source"
    let loginURL = URL(string: "https://login.example.invalid/account")!
    var store = SourceCookieStore()
    store.setCookie(name: "sid", value: "stored", sourceID: sourceID)

    let bridge = WebLoginCookieBridge()
    let cookies = bridge.httpCookies(from: store, sourceID: sourceID, loginURL: loginURL)

    try expect(cookies.count == 1, "Web login initial cookie count mismatch")
    try expect(cookies.first?.name == "sid", "Web login initial cookie name mismatch")
    try expect(cookies.first?.value == "stored", "Web login initial cookie value mismatch")
    try expect(cookies.first?.domain == "login.example.invalid", "Web login initial cookie domain mismatch")

    let webCookie = HTTPCookie(properties: [
        .name: "session",
        .value: "web",
        .domain: "login.example.invalid",
        .path: "/"
    ])!
    let mergedStore = bridge.cookieStore(merging: [webCookie], into: store, sourceID: sourceID)
    try expect(mergedStore.cookies(for: sourceID)["sid"] == "stored", "Web login bridge should preserve existing cookie")
    try expect(mergedStore.cookies(for: sourceID)["session"] == "web", "Web login bridge merge mismatch")
    try expect(
        bridge.cookieHeader(from: [webCookie, cookies[0]]) == "session=web; sid=stored",
        "Web login bridge cookie header mismatch"
    )

    let completionPolicy = WebLoginCompletionPolicy(
        successURLContains: ["/home"],
        failureURLContains: ["/captcha"],
        requiredCookieNames: ["session"]
    )
    try expect(
        completionPolicy.evaluate(
            currentURL: URL(string: "https://login.example.invalid/home")!,
            cookies: [webCookie]
        ).status == .completed,
        "Web login completion policy should complete on success URL and required cookie"
    )
    try expect(
        completionPolicy.evaluate(
            currentURL: URL(string: "https://login.example.invalid/captcha")!,
            cookies: [webCookie]
        ).status == .failed,
        "Web login completion policy should fail on blocked URL"
    )

    try MainActor.assumeIsolated { () throws -> Void in
        let viewModel = WebLoginViewModel(
            request: WebLoginRequest(
                sourceID: sourceID,
                loginURL: loginURL,
                completionPolicy: completionPolicy
            ),
            cookieStore: store
        )
        try expect(viewModel.initialCookies.count == 1, "Web login view model initial cookie mismatch")
        let initialTraceRows = SourceTraceFormatter().rows(from: viewModel.trace)
        try expect(initialTraceRows.first?.phase == .request, "Web login trace initial request missing")
        try expect(initialTraceRows.first?.headers["Cookie"] == "<redacted>", "Web login trace should redact initial cookies")

        viewModel.mergeWebCookies([webCookie])
        try expect(
            viewModel.cookieStore.cookies(for: sourceID)["session"] == "web",
            "Web login view model cookie merge mismatch"
        )
        viewModel.navigationFinished(url: URL(string: "https://login.example.invalid/home")!, cookies: [webCookie])
        try expect(viewModel.completionState.status == .completed, "Web login view model completion mismatch")
        let completedTraceRows = SourceTraceFormatter().rows(from: viewModel.trace)
        try expect(
            completedTraceRows.contains { $0.phase == .response && $0.headers["Web-Cookie-Count"] == "1" },
            "Web login trace response cookie count mismatch"
        )
        try expect(
            completedTraceRows.contains { $0.phase == .parse && $0.detail.contains("webLogin:completed:url+cookies") },
            "Web login trace completion parse mismatch"
        )

        viewModel.completeManually()
        try expect(
            viewModel.completionState.status == .manuallyCompleted,
            "Web login view model manual completion mismatch"
        )
        try expect(
            SourceTraceFormatter().rows(from: viewModel.trace).contains { $0.phase == .parse && $0.detail.contains("webLoginManualCompletion") },
            "Web login trace manual completion mismatch"
        )

        let failedViewModel = WebLoginViewModel(
            request: WebLoginRequest(sourceID: sourceID, loginURL: loginURL),
            cookieStore: store
        )
        failedViewModel.navigationFailed(
            url: URL(string: "https://login.example.invalid/error")!,
            error: NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        )
        try expect(failedViewModel.completionState.status == .failed, "Web login navigation failure status mismatch")
        try expect(
            SourceTraceFormatter().rows(from: failedViewModel.trace).contains {
                $0.phase == .error && $0.detail.contains("webLoginNavigationFailed")
            },
            "Web login trace navigation failure mismatch"
        )
    }
    #endif

    let webLoginFixtureObject = try RoundTrip.decodeObject(
        fixtureData("web-login.seed", subdirectory: "Fixtures/golden")
    )
    guard let webLoginInput = webLoginFixtureObject["input"], let webLoginExpected = webLoginFixtureObject["androidExpected"] else {
        throw SmokeTestError.failed("Invalid web login golden fixture")
    }
    try expect(
        WebLoginGoldenRunner().run(
            fixture: GoldenFixture(kind: .web, input: webLoginInput, androidExpected: webLoginExpected)
        ).isEmpty,
        "Web login golden runner should not report diff"
    )
}

func testSourcePipelineResponseCharset() throws {
    let source = try BookSourceEnvelope(data: fixtureData("book-source.seed"))
    let responseBody = SourceCharset.data(
        from: #"{"items":[{"title":"Café Synthetic","author":"Latin Fixture"}]}"#,
        charset: "iso-8859-1"
    )
    let transport = MockSourceTransport(responses: [
        "https://example.invalid/search?q=synthetic": SourceResponse(
            headers: ["Content-Type": "application/json; charset=iso-8859-1"],
            body: responseBody,
            charset: "iso-8859-1"
        )
    ])
    var pipeline = SourcePipeline(transport: transport)

    let results = try pipeline.search(source: source, keyword: "synthetic")

    try expect(results.first?.name == "Café Synthetic", "Pipeline response charset name mismatch")
    try expect(results.first?.author == "Latin Fixture", "Pipeline response charset author mismatch")
}

func testSourcePipelineRetryPolicy() throws {
    let source = try BookSourceEnvelope(data: fixtureData("book-source.seed"))
    let successResponse = SourceResponse(bodyString: """
    {"items":[{"title":"Retry Synthetic","author":"Retry Author"}]}
    """)

    var httpRetryPipeline = SourcePipeline(
        transport: SequencedSourceTransport(steps: [
            .response(SourceResponse(statusCode: 503, bodyString: "{}")),
            .response(successResponse)
        ]),
        retryPolicy: SourceRetryPolicy(maxAttempts: 2)
    )
    let httpRetryResults = try httpRetryPipeline.search(source: source, keyword: "synthetic")
    try expect(httpRetryResults.first?.name == "Retry Synthetic", "Pipeline HTTP retry result mismatch")
    try expect(httpRetryPipeline.transport.capturedRequests.count == 2, "Pipeline HTTP retry attempt count mismatch")
    try expect(
        httpRetryPipeline.trace.events.contains { $0.phase == .error && $0.message == "retryHTTPStatus" && $0.statusCode == 503 },
        "Pipeline HTTP retry trace missing"
    )

    var transportRetryPipeline = SourcePipeline(
        transport: SequencedSourceTransport(steps: [
            .error(.network),
            .response(successResponse)
        ]),
        retryPolicy: SourceRetryPolicy(maxAttempts: 2)
    )
    let transportRetryResults = try transportRetryPipeline.search(source: source, keyword: "synthetic")
    try expect(transportRetryResults.first?.author == "Retry Author", "Pipeline transport retry result mismatch")
    try expect(transportRetryPipeline.transport.capturedRequests.count == 2, "Pipeline transport retry attempt count mismatch")
    try expect(
        transportRetryPipeline.trace.events.contains { $0.phase == .error && $0.message == "retryTransport" },
        "Pipeline transport retry trace missing"
    )

    var authPipeline = SourcePipeline(
        transport: SequencedSourceTransport(steps: [
            .response(SourceResponse(statusCode: 401, bodyString: "{}")),
            .response(successResponse)
        ]),
        retryPolicy: SourceRetryPolicy(maxAttempts: 3)
    )
    do {
        _ = try authPipeline.search(source: source, keyword: "synthetic")
        throw SmokeTestError.failed("Pipeline should not retry non-retryable HTTP status")
    } catch SourcePipelineError.httpStatus(let statusCode) {
        try expect(statusCode == 401, "Pipeline non-retryable status mismatch")
    }
    try expect(authPipeline.transport.capturedRequests.count == 1, "Pipeline 401 should not retry")

    var disabledRetryPipeline = SourcePipeline(
        transport: SequencedSourceTransport(steps: [
            .response(SourceResponse(statusCode: 503, bodyString: "{}")),
            .response(successResponse)
        ])
    )
    do {
        _ = try disabledRetryPipeline.search(source: source, keyword: "synthetic")
        throw SmokeTestError.failed("Pipeline default retry policy should not retry")
    } catch SourcePipelineError.httpStatus(let statusCode) {
        try expect(statusCode == 503, "Pipeline default retry status mismatch")
    }
    try expect(disabledRetryPipeline.transport.capturedRequests.count == 1, "Pipeline default policy should attempt once")
}

func sourceRetryTraceGoldenSummary(input: JSONValue) throws -> JSONValue {
    guard
        let object = input.objectValue,
        let sourceObject = object["source"]?.objectValue,
        let keyword = object["keyword"]?.stringValue,
        let responseValues = object["responses"]?.arrayValue
    else {
        throw SmokeTestError.failed("Invalid source retry trace golden input")
    }

    let responses = try responseValues.map { value -> SourceResponse in
        guard let responseObject = value.objectValue else {
            throw SmokeTestError.failed("Invalid retry trace response")
        }
        let statusCode = Int(responseObject["statusCode"]?.numberValue ?? 200)
        let headers = responseObject["headers"]?.objectValue?.compactMapValues(\.textValue) ?? [:]
        let body = try RoundTrip.encodeValue(responseObject["body"] ?? .object([:]))
        return SourceResponse(statusCode: statusCode, headers: headers, body: body)
    }
    let retryPolicy = sourceRetryPolicy(from: object["retryPolicy"]?.objectValue ?? [:])
    var sourceRaw = sourceObject
    var searchHeader = sourceRaw["searchHeader"]?.objectValue ?? [:]
    searchHeader["X-Trace-Token"] = .string("runtime-redacted")
    sourceRaw["searchHeader"] = .object(searchHeader)
    let source = BookSourceEnvelope(raw: sourceRaw)

    var pipeline = SourcePipeline(
        transport: SequencedSourceTransport(steps: responses.enumerated().map { index, response in
            var response = response
            response.headers["X-Trace-Token"] = index == 0 ? "runtime-retry-redacted" : "runtime-response-redacted"
            return .response(response)
        }),
        retryPolicy: retryPolicy
    )
    let results = try pipeline.search(source: source, keyword: keyword)
    let rows = SourceTraceFormatter().rows(from: pipeline.trace)

    return .object([
        "results": .array(results.map(sourceSearchResultGoldenSummary)),
        "capturedRequestCount": .number(Double(pipeline.transport.capturedRequests.count)),
        "capturedRequestURLs": .array(pipeline.transport.capturedRequests.map { .string($0.url) }),
        "traceRows": .array(rows.map(sourceTraceRowGoldenSummary))
    ])
}

func sourceRetryPolicy(from object: [String: JSONValue]) -> SourceRetryPolicy {
    let retryStatusCodes: Set<Int> = Set(
        object["retryStatusCodes"]?.arrayValue?.compactMap { value in
            value.numberValue.map(Int.init)
        } ?? Array(SourceRetryPolicy.defaultRetryStatusCodes)
    )
    return SourceRetryPolicy(
        maxAttempts: Int(object["maxAttempts"]?.numberValue ?? 1),
        retryStatusCodes: retryStatusCodes,
        retryTransportErrors: object["retryTransportErrors"]?.boolValue ?? true
    )
}

func sourceSearchResultGoldenSummary(_ result: SourceSearchResult) -> JSONValue {
    .object([
        "name": .string(result.name),
        "author": result.author.map(JSONValue.string) ?? .null,
        "kind": result.kind.map(JSONValue.string) ?? .null,
        "bookURL": result.bookURL.map(JSONValue.string) ?? .null
    ])
}

func sourceTraceRowGoldenSummary(_ row: SourceTraceRow) -> JSONValue {
    .object([
        "id": .string(row.id),
        "phase": .string(row.phase.rawValue),
        "sourceID": .string(row.sourceID),
        "title": .string(row.title),
        "detail": .string(row.detail),
        "headers": .object(row.headers.reduce(into: [String: JSONValue]()) { result, item in
            result[item.key] = .string(item.value)
        }),
        "bodyByteCount": row.bodyByteCount.map { .number(Double($0)) } ?? .null,
        "isError": .bool(row.isError)
    ])
}

func testSourceRetryTraceGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("source-retry-trace.seed", subdirectory: "Fixtures/golden"))
    guard let input = fixture["input"], let expected = fixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid source retry trace golden fixture")
    }

    let actual = try sourceRetryTraceGoldenSummary(input: input)
    let report = CompatibilityGoldenSuite().diff(expected: expected, actual: actual, kind: .field)
    if !report.isEmpty {
        let details = report.entries.prefix(6)
            .map { "\($0.path): expected=\($0.expected) actual=\($0.actual)" }
            .joined(separator: "; ")
        throw SmokeTestError.failed("Source retry trace golden fixture diff: \(details)")
    }
}

func testSourcePipelineErrorTrace() throws {
    let source = try BookSourceEnvelope(data: fixtureData("book-source.seed"))
    let transport = MockSourceTransport(responses: [
        "https://example.invalid/search?q=synthetic": SourceResponse(statusCode: 503, bodyString: "{}")
    ])
    var pipeline = SourcePipeline(transport: transport)

    do {
        _ = try pipeline.search(source: source, keyword: "synthetic")
        throw SmokeTestError.failed("Pipeline should fail on HTTP status")
    } catch SourcePipelineError.httpStatus(let statusCode) {
        try expect(statusCode == 503, "Pipeline HTTP status mismatch")
        let failure = pipeline.classifyFailure(SourcePipelineError.httpStatus(statusCode))
        try expect(failure.kind == .httpStatus, "Pipeline HTTP failure kind mismatch")
        try expect(failure.statusCode == 503, "Pipeline HTTP failure status mismatch")
        try expect(failure.displayMessage == "HTTP 状态码：503", "Pipeline HTTP display failure mismatch")
    }

    try expect(
        pipeline.trace.events.contains { $0.phase == .error && $0.statusCode == 503 },
        "Pipeline trace missing HTTP error event"
    )

    var decodingPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "https://example.invalid/search?q=synthetic": SourceResponse(bodyString: "{")
    ]))
    do {
        _ = try decodingPipeline.search(source: source, keyword: "synthetic")
        throw SmokeTestError.failed("Pipeline should fail on JSON decoding")
    } catch {
        let failure = decodingPipeline.classifyFailure(error)
        try expect(failure.kind == .decoding, "Pipeline decoding failure kind mismatch")
    }

    var transportPipeline = SourcePipeline(transport: SequencedSourceTransport(steps: [.error(.network)]))
    do {
        _ = try transportPipeline.search(source: source, keyword: "synthetic")
        throw SmokeTestError.failed("Pipeline should fail on transport error")
    } catch {
        let failure = transportPipeline.classifyFailure(error)
        try expect(failure.kind == .transport, "Pipeline transport failure kind mismatch")
        try expect(failure.message.contains("network"), "Pipeline transport failure message mismatch")
        try expect(failure.displayMessage.contains("network"), "Pipeline transport display failure mismatch")
    }
    try expect(
        transportPipeline.trace.events.contains { $0.phase == .error && $0.message == "transport" },
        "Pipeline transport trace should include a stable transport marker"
    )
    try expect(
        SourcePipelineError.transport("transport:unsupported URL").localizedDescription == "书源网络请求失败：请求地址不受支持。",
        "Pipeline should simplify legacy transport error display"
    )
    try expect(
        SourcePipelineError.transport("unsupportedURL:https://bad-url.example.invalid/book").localizedDescription == "书源网络请求失败：请求地址不受支持：https://bad-url.example.invalid/book",
        "Pipeline should explain unsupported URL transport errors"
    )

    struct InvalidURLTransport: SourceTransport {
        mutating func send(_ request: SourceRequest) throws -> SourceResponse {
            throw URLSessionSourceTransportError.invalidURL(request.url)
        }
    }
    let invalidURLSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Invalid URL Trace Source"),
        "bookSourceUrl": .string("invalid-url-trace-source"),
        "searchUrl": .string("book-1"),
        "ruleSearch": .object([
            "bookList": .string("$.items[*]"),
            "name": .string("$.title")
        ])
    ])
    var invalidURLPipeline = SourcePipeline(transport: InvalidURLTransport())
    do {
        _ = try invalidURLPipeline.search(source: invalidURLSource, keyword: "synthetic")
        throw SmokeTestError.failed("Pipeline should fail on invalid URL")
    } catch {
        let failure = invalidURLPipeline.classifyFailure(error, source: invalidURLSource)
        try expect(failure.kind == .transport, "Pipeline invalid URL failure kind mismatch")
        try expect(failure.message.hasPrefix("invalidURL:"), "Pipeline invalid URL failure message mismatch")
        try expect(
            failure.displayMessage == "请求地址无效：book-1",
            "Pipeline invalid URL display failure mismatch"
        )
        try expect(
            invalidURLPipeline.trace.events.contains { $0.phase == .error && $0.message == failure.message },
            "Pipeline invalid URL trace should include the failing URL"
        )
        let summary = try expectValue(
            SourceTraceFormatter().statusSummary(from: invalidURLPipeline.trace, sourceID: "invalid-url-trace-source"),
            "Pipeline invalid URL status summary missing"
        )
        try expect(
            summary.displayText.contains("请求地址无效"),
            "Pipeline invalid URL status summary mismatch"
        )
        let invalidRows = SourceTraceFormatter().rows(from: invalidURLPipeline.trace)
        try expect(
            invalidRows.contains { $0.phase == .error && $0.detail.contains("GET ") && $0.detail.contains("book-1") },
            "Pipeline invalid URL trace should include the attempted request URL"
        )
    }

    var emptyContentPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "https://empty-content.example.invalid/chapter/1": SourceResponse(bodyString: #"{"content":""}"#)
    ]))
    do {
        _ = try emptyContentPipeline.validatedContent(
            source: source,
            chapterURL: "https://empty-content.example.invalid/chapter/1"
        )
        throw SmokeTestError.failed("Pipeline should fail on empty content")
    } catch {
        let failure = emptyContentPipeline.classifyFailure(error)
        try expect(failure.kind == .emptyContent, "Pipeline empty content failure kind mismatch")
        try expect(
            failure.displayMessage == "未能加载可阅读章节。",
            "Pipeline empty content display failure mismatch"
        )
        try expect(
            emptyContentPipeline.trace.events.contains { $0.phase == .error && $0.message == "emptyContent" },
            "Pipeline trace missing empty content event"
        )
    }

    let missingRuleSource = try BookSourceEnvelope(data: Data("""
    {
      "bookSourceName": "Missing Rule Source",
      "bookSourceUrl": "https://missing-rule.example.invalid/source"
    }
    """.utf8))
    var missingRulePipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "https://missing-rule.example.invalid/book/1": SourceResponse(bodyString: #"{"chapters":[]}"#)
    ]))
    do {
        _ = try missingRulePipeline.chapters(
            source: missingRuleSource,
            bookURL: "https://missing-rule.example.invalid/book/1"
        )
        throw SmokeTestError.failed("Pipeline should fail on missing rule")
    } catch {
        let failure = missingRulePipeline.classifyFailure(error)
        try expect(failure.kind == .missingRule, "Pipeline missing rule failure kind mismatch")
        try expect(failure.message == "ruleToc", "Pipeline missing rule message mismatch")
    }

    let badRuleSource = try BookSourceEnvelope(data: Data("""
    {
      "bookSourceName": "Bad Rule Source",
      "bookSourceUrl": "https://bad-rule.example.invalid/source",
      "contentUrl": "{{chapterUrl}}",
      "ruleContent": {
        "content": "$."
      }
    }
    """.utf8))
    var badRulePipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "https://bad-rule.example.invalid/chapter/1": SourceResponse(bodyString: #"{"content":"Synthetic"}"#)
    ]))
    do {
        _ = try badRulePipeline.content(
            source: badRuleSource,
            chapterURL: "https://bad-rule.example.invalid/chapter/1"
        )
        throw SmokeTestError.failed("Pipeline should fail on unsupported rule syntax")
    } catch {
        let failure = badRulePipeline.classifyFailure(error)
        try expect(failure.kind == .unsupportedRuleSyntax, "Pipeline unsupported syntax failure kind mismatch")
    }
}

func testSourceSearchCoordinatorFailureIsolation() throws {
    let successSource = try BookSourceEnvelope(data: fixtureData("book-source.seed"))
    let failingSource = try BookSourceEnvelope(data: fixtureData("book-source-failing.seed"))
    let disabledSource = try BookSourceEnvelope(data: fixtureData("book-source-disabled.seed"))
    let fixture = try RoundTrip.decodeObject(fixtureData("source-search.seed", subdirectory: "Fixtures/golden"))
    guard
        let input = fixture["input"]?.objectValue,
        let mockResponse = input["mockResponse"]
    else {
        throw SmokeTestError.failed("Invalid source search golden fixture")
    }

    let transport = MockSourceTransport(responses: [
        "https://example.invalid/search?q=synthetic": SourceResponse(body: try RoundTrip.encodeValue(mockResponse)),
        "https://failing.example.invalid/search?q=synthetic": SourceResponse(statusCode: 503, bodyString: "{}"),
        "https://disabled.example.invalid/search?q=synthetic": SourceResponse(bodyString: "{\"items\":[]}")
    ])
    var coordinator = SourceSearchCoordinator(pipeline: SourcePipeline(transport: transport))
    let batch = coordinator.search(
        sources: [successSource, failingSource, disabledSource],
        keyword: "synthetic"
    )

    try expect(batch.hits.count == 1, "Coordinator hit count mismatch")
    try expect(batch.hits.first?.sourceName == "Synthetic Source", "Coordinator hit source mismatch")
    try expect(batch.hits.first?.result.name == "Synthetic Book", "Coordinator hit result mismatch")
    try expect(batch.failures.count == 1, "Coordinator failure count mismatch")
    try expect(batch.failures.first?.sourceName == "Synthetic Failing Source", "Coordinator failure source mismatch")
    try expect(batch.failures.first?.statusCode == 503, "Coordinator failure status mismatch")
    try expect(coordinator.pipeline.transport.capturedRequests.count == 2, "Coordinator should skip disabled source")

    var progressSnapshots = [SourceSearchProgress]()
    var progressCoordinator = SourceSearchCoordinator(pipeline: SourcePipeline(transport: MockSourceTransport(responses: [
        "https://example.invalid/search?q=synthetic": SourceResponse(body: try RoundTrip.encodeValue(mockResponse)),
        "https://failing.example.invalid/search?q=synthetic": SourceResponse(statusCode: 503, bodyString: "{}"),
        "https://disabled.example.invalid/search?q=synthetic": SourceResponse(bodyString: "{\"items\":[]}")
    ])))
    let progressBatch = progressCoordinator.search(
        sources: [successSource, failingSource, disabledSource],
        keyword: "synthetic",
        options: SourceSearchOptions()
    ) { progress in
        progressSnapshots.append(progress)
    }
    try expect(progressSnapshots.count == 4, "Coordinator progress snapshot count mismatch")
    try expect(progressSnapshots.first?.searchedSourceCount == 0, "Coordinator progress should start at zero searched sources")
    try expect(progressSnapshots.first?.searchableSourceCount == 2, "Coordinator progress searchable source count mismatch")
    try expect(progressSnapshots[1].batch.hits.count == 1, "Coordinator progress should publish first hit immediately")
    try expect(progressSnapshots[1].searchedSourceCount == 1, "Coordinator progress first searched count mismatch")
    try expect(progressSnapshots[2].batch.failures.count == 1, "Coordinator progress should publish failure immediately")
    try expect(progressSnapshots[2].searchedSourceCount == 2, "Coordinator progress failure searched count mismatch")
    try expect(progressSnapshots.last?.batch.skippedSourceIDs.count == 1, "Coordinator progress skipped count mismatch")
    try expect(progressSnapshots.last?.batch == progressBatch, "Coordinator final progress should match final batch")

    let transportFailingSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Synthetic Transport Failing Source"),
        "bookSourceUrl": .string("https://transport-failing.example.invalid/source"),
        "searchUrl": .string("https://transport-failing.example.invalid/search?q={keyword}"),
        "ruleSearch": .object([
            "bookList": .string("$.items[*]"),
            "name": .string("$.title")
        ])
    ])
    var transportCoordinator = SourceSearchCoordinator(pipeline: SourcePipeline(
        transport: SequencedSourceTransport(steps: [
            .response(SourceResponse(body: try RoundTrip.encodeValue(mockResponse))),
            .error(.network)
        ])
    ))
    let transportBatch = transportCoordinator.search(
        sources: [successSource, transportFailingSource],
        keyword: "synthetic"
    )
    try expect(transportBatch.hits.count == 1, "Coordinator transport batch hit count mismatch")
    try expect(transportBatch.failures.count == 1, "Coordinator transport failure count mismatch")
    try expect(transportBatch.failures.first?.kind == .transport, "Coordinator transport failure kind mismatch")
}

func testSourceSearchCoordinatorOptions() throws {
    func makeSource(
        name: String,
        url: String,
        group: String,
        customOrder: Double,
        enabled: Bool = true
    ) -> BookSourceEnvelope {
        return BookSourceEnvelope(raw: [
            "bookSourceName": .string(name),
            "bookSourceUrl": .string(url),
            "bookSourceGroup": .string(group),
            "customOrder": .number(customOrder),
            "enabled": .bool(enabled),
            "searchUrl": .string(url.replacingOccurrences(of: "/source", with: "/search?q={keyword}&page={pageNo}")),
            "ruleSearch": .object([
                "bookList": .string("$.items[*]"),
                "name": .string("$.title"),
                "author": .string("$.author"),
                "kind": .string("$.kind")
            ])
        ])
    }

    let lowerPriority = makeSource(
        name: "Lower Priority",
        url: "https://priority-low.example.invalid/source",
        group: "primary",
        customOrder: 20
    )
    let higherPriority = makeSource(
        name: "Higher Priority",
        url: "https://priority-high.example.invalid/source",
        group: "primary",
        customOrder: 10
    )
    let otherGroup = makeSource(
        name: "Other Group",
        url: "https://other-group.example.invalid/source",
        group: "secondary",
        customOrder: 1
    )
    let disabled = makeSource(
        name: "Disabled Search",
        url: "https://disabled-search.example.invalid/source",
        group: "primary",
        customOrder: 0,
        enabled: false
    )

    let transport = MockSourceTransport(responses: [
        "https://priority-low.example.invalid/search?q=synthetic&page=2": SourceResponse(bodyString: """
        {
          "items": [
            {"title": "Shared Book", "author": "Same Author", "kind": "Novel"},
            {"title": "Zeta Book", "author": "Author Z", "kind": "Novel"}
          ]
        }
        """),
        "https://priority-high.example.invalid/search?q=synthetic&page=2": SourceResponse(bodyString: """
        {
          "items": [
            {"title": "Shared Book", "author": "Same Author", "kind": "Novel"},
            {"title": "Alpha Book", "author": "Author A", "kind": "Novel"}
          ]
        }
        """),
        "https://other-group.example.invalid/search?q=synthetic&page=2": SourceResponse(bodyString: """
        {"items": [{"title": "Other Group Book", "author": "Other", "kind": "Novel"}]}
        """),
        "https://disabled-search.example.invalid/search?q=synthetic&page=2": SourceResponse(bodyString: """
        {"items": [{"title": "Disabled Book", "author": "Disabled", "kind": "Novel"}]}
        """)
    ])
    var coordinator = SourceSearchCoordinator(pipeline: SourcePipeline(transport: transport))
    let batch = coordinator.search(
        sources: [lowerPriority, higherPriority, otherGroup, disabled],
        keyword: "synthetic",
        options: SourceSearchOptions(
            page: 2,
            groups: ["primary"],
            deduplicatesResults: true,
            sortMode: .sourceOrder
        )
    )

    try expect(batch.failures.isEmpty, "Coordinator options should not fail")
    try expect(batch.hits.map(\.result.name) == ["Shared Book", "Alpha Book", "Zeta Book"], "Coordinator sort/dedup mismatch")
    try expect(batch.hits.first?.sourceName == "Higher Priority", "Coordinator dedup should keep higher priority source")
    try expect(batch.hits.first?.sourceGroup == "primary", "Coordinator hit group mismatch")
    try expect(batch.skippedSourceIDs.contains("https://other-group.example.invalid/source"), "Coordinator should skip other group")
    try expect(batch.skippedSourceIDs.contains("https://disabled-search.example.invalid/source"), "Coordinator should skip disabled source")
    try expect(coordinator.pipeline.transport.capturedRequests.count == 2, "Coordinator options request count mismatch")

    let multiGroupSource = makeSource(
        name: "Multi Group",
        url: "https://multi-group.example.invalid/source",
        group: "primary,featured，novel",
        customOrder: 3
    )
    var multiGroupCoordinator = SourceSearchCoordinator(pipeline: SourcePipeline(transport: MockSourceTransport(responses: [
        "https://multi-group.example.invalid/search?q=synthetic&page=2": SourceResponse(bodyString: """
        {"items": [{"title": "Multi Group Book", "author": "Group Author", "kind": "Novel"}]}
        """),
        "https://other-group.example.invalid/search?q=synthetic&page=2": SourceResponse(bodyString: """
        {"items": [{"title": "Other Group Book", "author": "Other", "kind": "Novel"}]}
        """)
    ])))
    let multiGroupBatch = multiGroupCoordinator.search(
        sources: [multiGroupSource, otherGroup],
        keyword: "synthetic",
        options: SourceSearchOptions(page: 2, groups: ["featured"])
    )
    try expect(
        multiGroupBatch.hits.map(\.sourceID) == ["https://multi-group.example.invalid/source"],
        "Coordinator group filter should match Android comma-separated source groups"
    )
    try expect(
        multiGroupBatch.skippedSourceIDs.contains("https://other-group.example.invalid/source"),
        "Coordinator group filter should skip sources outside selected group"
    )

    let titleSorted = coordinator.search(
        sources: [lowerPriority, higherPriority],
        keyword: "synthetic",
        options: SourceSearchOptions(page: 2, deduplicatesResults: false, sortMode: .title)
    )
    try expect(titleSorted.hits.first?.result.name == "Alpha Book", "Coordinator title sort mismatch")

    let precisionSource = makeSource(
        name: "Precision Search",
        url: "https://precision-search.example.invalid/source",
        group: "primary",
        customOrder: 0
    )
    let precisionTransport = MockSourceTransport(responses: [
        "https://precision-search.example.invalid/search?q=synthetic&page=1": SourceResponse(bodyString: """
        {
          "items": [
            {"title": "Synthetic Book", "author": "Author A", "kind": "Novel"},
            {"title": "Other Book", "author": "Synthetic Author", "kind": "Novel"},
            {"title": "Tagged Book", "author": "Author B", "kind": "Synthetic Kind"},
            {"title": "Noise Book", "author": "Author C", "kind": "Novel"}
          ]
        }
        """)
    ])
    var precisionCoordinator = SourceSearchCoordinator(pipeline: SourcePipeline(transport: precisionTransport))
    let precisionBatch = precisionCoordinator.search(
        sources: [precisionSource],
        keyword: "synthetic",
        options: SourceSearchOptions(precisionSearch: true)
    )
    try expect(
        precisionBatch.hits.map { $0.result.name } == ["Synthetic Book", "Other Book", "Tagged Book"],
        "Coordinator precision search should keep title, author, or kind matches only"
    )
}

func testSourceSearchHitAggregator() throws {
    let hits = [
        SourceSearchHit(
            sourceID: "source-low",
            sourceName: "Low Priority",
            sourceOrder: 2,
            resultOrder: 0,
            result: SourceSearchResult(
                name: "Synthetic Book",
                author: "Fixture Author",
                kind: "Novel",
                bookURL: "https://same.example.invalid/book"
            )
        ),
        SourceSearchHit(
            sourceID: "source-high",
            sourceName: "High Priority",
            sourceOrder: 1,
            resultOrder: 0,
            result: SourceSearchResult(
                name: "Synthetic Book",
                author: "Fixture Author",
                kind: "Novel",
                bookURL: "https://same.example.invalid/book"
            )
        ),
        SourceSearchHit(
            sourceID: "source-url-backed",
            sourceName: "URL Backed Source",
            sourceOrder: 3,
            resultOrder: 0,
            result: SourceSearchResult(
                name: "Synthetic Book",
                author: "Fixture Author",
                kind: "Novel",
                bookURL: "https://url-backed.example.invalid/book"
            )
        ),
        SourceSearchHit(
            sourceID: "source-other",
            sourceName: "Other Source",
            sourceOrder: 0,
            resultOrder: 0,
            result: SourceSearchResult(
                name: "Synthetic Archive",
                author: "Fixture Author",
                kind: "Novel",
                bookURL: "https://other.example.invalid/book"
            )
        )
    ]

    let merged = SourceSearchHitAggregator().mergedHits(hits, keyword: "Synthetic Book")
    try expect(
        merged.map { "\($0.primary.result.name)|\($0.primary.result.bookURL ?? "")" } == [
            "Synthetic Book|https://same.example.invalid/book",
            "Synthetic Archive|https://other.example.invalid/book"
        ],
        "Search hit aggregator should merge Android-style by name and author"
    )
    try expect(merged.first?.sourceCount == 3, "Search hit aggregator should merge same name/author origins across book URLs")
    try expect(merged.first?.primary.sourceID == "source-high", "Search hit aggregator should keep highest priority primary")
    try expect(
        merged.first?.sourceNames == ["High Priority", "Low Priority", "URL Backed Source"],
        "Search hit aggregator source names mismatch"
    )
    try expect(merged[1].sourceCount == 1, "Search hit aggregator should not merge different names")
}

func testSourceSearchHitCacheForSourceSwitch() throws {
    func cacheSource(
        id: String,
        name: String,
        group: String,
        enabled: Bool,
        order: Int,
        host: String
    ) -> BookSourceEnvelope {
        BookSourceEnvelope(raw: [
            "bookSourceName": .string(name),
            "bookSourceUrl": .string(id),
            "bookSourceGroup": .string(group),
            "enabled": .bool(enabled),
            "customOrder": .number(Double(order)),
            "searchUrl": .string("https://\(host).example.invalid/search?q={keyword}"),
            "bookInfoUrl": .string("https://\(host).example.invalid/detail/{bookUrl}"),
            "tocUrl": .string("https://\(host).example.invalid/toc/{bookUrl}?page={pageNo}"),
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
    let targetSource = cacheSource(
        id: "cache-target",
        name: "Cache Target",
        group: "primary,featured",
        enabled: true,
        order: 1,
        host: "cache-target"
    )
    _ = try repository.saveBookSource(targetSource)
    _ = try repository.saveBookSource(cacheSource(
        id: "cache-secondary",
        name: "Cache Secondary",
        group: "secondary",
        enabled: true,
        order: 2,
        host: "cache-secondary"
    ))
    _ = try repository.saveBookSource(cacheSource(
        id: "cache-disabled",
        name: "Cache Disabled",
        group: "featured",
        enabled: false,
        order: 0,
        host: "cache-disabled"
    ))

    try repository.saveSourceSearchHits([
        SourceSearchHit(
            sourceID: "cache-target",
            sourceName: "Stale Target Name",
            sourceGroup: "old-group",
            sourceOrder: 99,
            resultOrder: 3,
            result: SourceSearchResult(
                name: "Cached Book",
                author: "Cache Author",
                kind: "Cached Kind",
                latestChapterTitle: "第2章 继续",
                bookURL: "cached-book"
            )
        ),
        SourceSearchHit(
            sourceID: "cache-secondary",
            sourceName: "Cache Secondary",
            sourceGroup: "secondary",
            sourceOrder: 2,
            resultOrder: 0,
            result: SourceSearchResult(
                name: "Cached Book",
                author: "Other Author",
                bookURL: "secondary-book"
            )
        ),
        SourceSearchHit(
            sourceID: "cache-disabled",
            sourceName: "Cache Disabled",
            sourceGroup: "featured",
            sourceOrder: 0,
            resultOrder: 0,
            result: SourceSearchResult(
                name: "Cached Book",
                author: "Cache Author",
                bookURL: "disabled-book"
            )
        )
    ], searchedAt: "2026-07-06T09:00:00Z")

    let featuredHits = try repository.sourceSearchHitsForSourceSwitch(
        bookTitle: "Cached Book",
        author: "Cache Author",
        groups: ["featured"],
        checksAuthor: true
    )
    try expect(featuredHits.map(\.sourceID) == ["cache-target"], "Source search cache should filter by group, enabled source, and author")
    try expect(featuredHits.first?.sourceName == "Cache Target", "Source search cache should refresh source name from current source")
    try expect(featuredHits.first?.sourceGroup == "primary,featured", "Source search cache should refresh source group from current source")
    try expect(featuredHits.first?.sourceOrder == 1, "Source search cache should refresh source order from current source")

    let disabledHits = try repository.sourceSearchHitsForSourceSwitch(
        bookTitle: "Cached Book",
        groups: ["featured"],
        enabledOnly: false
    )
    try expect(
        Set(disabledHits.map(\.sourceID)) == Set(["cache-target", "cache-disabled"]),
        "Source search cache should include disabled sources only when requested"
    )

    let prunedSource = cacheSource(
        id: "cache-pruned-url",
        name: "Cache Pruned",
        group: "featured",
        enabled: true,
        order: 4,
        host: "cache-pruned"
    )
    _ = try repository.saveBookSource(prunedSource, storageID: "cache-pruned-storage")
    try repository.saveSourceSearchHits([
        SourceSearchHit(
            sourceID: "cache-pruned-storage",
            sourceName: "Cache Pruned",
            sourceGroup: "featured",
            sourceOrder: 4,
            resultOrder: 0,
            result: SourceSearchResult(
                name: "Pruned Book",
                author: "Cache Author",
                bookURL: "pruned-book"
            )
        )
    ], searchedAt: "2026-07-06T10:00:00Z")
    let prunedSetupHits = try repository.sourceSearchHitsForSourceSwitch(
        bookTitle: "Pruned Book",
        groups: ["featured"]
    )
    try expect(
        prunedSetupHits.map(\.sourceID) == ["cache-pruned-storage"],
        "Source search cache pruning setup mismatch"
    )
    try repository.deleteBookSource(id: "cache-pruned-url")
    _ = try repository.saveBookSource(prunedSource, storageID: "cache-pruned-storage")
    let prunedAfterReimportHits = try repository.sourceSearchHitsForSourceSwitch(
        bookTitle: "Pruned Book",
        groups: ["featured"]
    )
    try expect(
        prunedAfterReimportHits.isEmpty,
        "Deleting a book source should clear cached source-switch search hits like Android cascade delete"
    )

    var coordinator = SourceSwitchCoordinator(pipeline: SourcePipeline(transport: MockSourceTransport(responses: [
        "https://cache-target.example.invalid/detail/cached-book": SourceResponse(bodyString: """
        {"title":"Cached Book","author":"Cache Author","kind":"Detail Kind","latest":"第2章 继续"}
        """),
        "https://cache-target.example.invalid/toc/cached-book?page=1": SourceResponse(bodyString: """
        {"chapters":[
          {"title":"第1章 开始","url":"chapter-1"},
          {"title":"第2章 继续","url":"chapter-2"}
        ]}
        """)
    ])))
    let batch = coordinator.candidates(
        sources: [targetSource],
        request: SourceSwitchRequest(
            currentSourceID: "cache-current",
            bookTitle: "Cached Book",
            author: "Cache Author",
            currentChapterTitle: "第2章 继续"
        ),
        options: SourceSwitchCoordinatorOptions(
            searchOptions: SourceSearchOptions(page: 1, groups: ["featured"], deduplicatesResults: false),
            maxSearchHits: 10,
            maxTOCPages: 1,
            checksAuthorInSearchResults: true
        ),
        cachedSearchHits: featuredHits
    )
    try expect(batch.rankedResults.map(\.candidate.sourceID) == ["cache-target"], "Source switch should rank cached source hit")
    try expect(batch.rankedResults.first?.candidate.kind == "Detail Kind", "Source switch should enrich cached hit from detail page")
    try expect(batch.rankedResults.first?.candidate.chapters.map(\.title) == ["第1章 开始", "第2章 继续"], "Source switch should load cached hit TOC")
    try expect(
        coordinator.pipeline.transport.capturedRequests.map(\.url) == [
            "https://cache-target.example.invalid/detail/cached-book",
            "https://cache-target.example.invalid/toc/cached-book?page=1"
        ],
        "Source switch cached hit should skip search request"
    )
    let traceRows = SourceTraceFormatter().rows(from: coordinator.pipeline.trace)
    try expect(
        traceRows.contains { $0.title == "◇换源缓存命中:1" },
        "Source switch should trace cached search hit reuse"
    )
}

func testSourceExplorePipeline() throws {
    let source = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Explore Synthetic Source"),
        "bookSourceUrl": .string("https://explore.example.invalid/source"),
        "enabled": .bool(true),
        "exploreUrl": .string("https://explore.example.invalid/{explore}?page={pageNo}"),
        "ruleExplore": .object([
            "exploreList": .string("$.items[*]"),
            "title": .string("$.title"),
            "url": .string("$.url"),
            "kind": .string("$.kind"),
            "coverUrl": .string("$.cover"),
            "intro": .string("$.intro##\\s+## "),
            "sectionTitle": .string("$.section"),
            "nextExploreUrl": .string("$.next")
        ])
    ])
    let transport = MockSourceTransport(responses: [
        "https://explore.example.invalid/rank?page=1": SourceResponse(bodyString: """
        {
          "section": "Rank Page 3",
          "next": "https://explore.example.invalid/rank?page=4",
          "items": [
            {
              "title": "Explore Book",
              "url": "https://explore.example.invalid/book/1",
              "kind": "Rank",
              "cover": "https://explore.example.invalid/cover.jpg",
              "intro": "Explore   intro"
            }
          ]
        }
        """),
        "https://explore.example.invalid/rank?page=3": SourceResponse(bodyString: """
        {
          "section": "Rank Page 3",
          "next": "https://explore.example.invalid/rank?page=4",
          "items": [
            {
              "title": "Explore Book",
              "url": "https://explore.example.invalid/book/1",
              "kind": "Rank",
              "cover": "https://explore.example.invalid/cover.jpg",
              "intro": "Explore   intro"
            }
          ]
        }
        """),
        "https://explore.example.invalid/rank?page=4": SourceResponse(bodyString: """
        {
          "section": "Rank Page 4",
          "items": [
            {
              "title": "Explore Book Two",
              "url": "https://explore.example.invalid/book/2",
              "kind": "Rank",
              "cover": "https://explore.example.invalid/cover-2.jpg",
              "intro": "Explore   intro   two"
            }
          ]
        }
        """)
    ])
    var pipeline = SourcePipeline(transport: transport)

    let items = try pipeline.exploreItems(source: source, explore: "rank", page: 3)

    try expect(pipeline.transport.capturedRequests.first?.url == "https://explore.example.invalid/rank?page=3", "Explore request URL mismatch")
    try expect(items.count == 1, "Explore item count mismatch")
    try expect(items.first?.title == "Explore Book", "Explore title mismatch")
    try expect(items.first?.url == "https://explore.example.invalid/book/1", "Explore URL mismatch")
    try expect(items.first?.kind == "Rank", "Explore kind mismatch")
    try expect(items.first?.coverURL == "https://explore.example.invalid/cover.jpg", "Explore cover mismatch")
    try expect(items.first?.intro == "Explore intro", "Explore intro cleanup mismatch")
    try expect(items.first?.sectionTitle == "Rank Page 3", "Explore item section title mismatch")

    let page = try pipeline.explorePage(source: source, explore: "rank", page: 3)
    try expect(page.sectionTitle == "Rank Page 3", "Explore page section title mismatch")
    try expect(page.nextPageURL == "https://explore.example.invalid/rank?page=4", "Explore page next URL mismatch")
    let exploreDebugMessages = pipeline.trace.events.filter { $0.phase == .debug }.map(\.message)
    try expect(
        pipeline.trace.events.filter { $0.phase == .response }.map(\.state) == [10, 10],
        "Explore response trace states should match Android list state"
    )
    try expect(
        exploreDebugMessages.contains("︾开始解析发现页"),
        "Explore trace should record Android-style parse start"
    )
    try expect(
        exploreDebugMessages.contains("┌获取书籍列表"),
        "Explore trace should record Android-style list step"
    )
    try expect(
        exploreDebugMessages.contains("└列表大小:1"),
        "Explore trace should record list size"
    )
    try expect(
        exploreDebugMessages.contains("└Explore Book"),
        "Explore trace should record first item title"
    )
    try expect(
        exploreDebugMessages.contains("◇书籍总数:1"),
        "Explore trace should record item total"
    )
    try expect(
        exploreDebugMessages.contains("︽发现页解析完成"),
        "Explore trace should record Android-style parse completion"
    )

    var mergedPipeline = SourcePipeline(transport: transport)
    let merged = try mergedPipeline.explorePages(source: source, explore: "rank", maxPages: 2)
    try expect(merged.items.map(\.title) == ["Explore Book", "Explore Book Two"], "Explore merged page titles mismatch")
    try expect(merged.items.map(\.sectionTitle) == ["Rank Page 3", "Rank Page 4"], "Explore merged section titles mismatch")
    try expect(merged.nextPageURL == nil, "Explore merged pages should clear consumed next URL")
    try expect(
        mergedPipeline.transport.capturedRequests.map(\.url) == [
            "https://explore.example.invalid/rank?page=1",
            "https://explore.example.invalid/rank?page=4"
        ],
        "Explore merged request order mismatch"
    )
    let mergedExploreDebugMessages = mergedPipeline.trace.events.filter { $0.phase == .debug }.map(\.message)
    try expect(
        mergedPipeline.trace.events.filter { $0.phase == .response }.map(\.state) == [10, 10],
        "Explore multi-page response trace states should match Android list state"
    )
    try expect(
        mergedExploreDebugMessages.filter { $0 == "┌获取书籍列表" }.count == 2,
        "Explore multi-page trace should record each page list step"
    )
    try expect(
        mergedExploreDebugMessages.last == "︽发现页解析完成",
        "Explore multi-page trace should record final parse completion"
    )

    var limitedPipeline = SourcePipeline(transport: transport)
    let limited = try limitedPipeline.explorePages(source: source, explore: "rank", maxPages: 1)
    try expect(limited.items.map(\.title) == ["Explore Book"], "Explore limited page title mismatch")
    try expect(limited.nextPageURL == "https://explore.example.invalid/rank?page=4", "Explore limited next URL mismatch")

    let catalogSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Explore Catalog Source"),
        "bookSourceUrl": .string("https://explore-catalog.example.invalid/source"),
        "enabled": .bool(true),
        "exploreUrl": .string("https://explore-catalog.example.invalid/catalog"),
        "ruleExplore": .object([
            "exploreList": .string("$.books[*]"),
            "title": .string("$.title"),
            "tabList": .string("$.tabs[*]"),
            "tabTitle": .string("$.title"),
            "tabUrl": .string("$.url"),
            "tabStyle": .string("$.style"),
            "categoryList": .string("$.categories[*]"),
            "categoryTitle": .string("$.title"),
            "categoryUrl": .string("$.url"),
            "categoryStyle": .string("$.style"),
            "categoryChildren": .string("$.children[*]"),
            "pageStyle": .string("$.style")
        ])
    ])
    var catalogPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "https://explore-catalog.example.invalid/catalog": SourceResponse(bodyString: """
        {
          "style": "grid",
          "books": [],
          "tabs": [
            {
              "title": "Hot",
              "url": "hot",
              "style": "chips",
              "categories": [
                {
                  "title": "Male",
                  "url": "hot-male",
                  "style": "pill",
                  "children": [
                    {"title": "Fantasy", "url": "hot-male-fantasy", "style": "text"}
                  ]
                }
              ]
            },
            {
              "title": "New",
              "url": "new",
              "style": "list",
              "categories": []
            }
          ],
          "categories": [
            {
              "title": "All",
              "url": "all",
              "style": "segmented",
              "children": [
                {"title": "Finished", "url": "all-finished"}
              ]
            }
          ]
        }
        """)
    ]))
    let catalog = try catalogPipeline.explorePage(source: catalogSource)
    try expect(catalog.items.isEmpty, "Explore catalog page should allow tab-only responses")
    try expect(catalog.style == "grid", "Explore catalog page style mismatch")
    try expect(catalog.tabs.map(\.title) == ["Hot", "New"], "Explore catalog tab titles mismatch")
    try expect(catalog.tabs.first?.url == "hot", "Explore catalog tab URL mismatch")
    try expect(catalog.tabs.first?.style == "chips", "Explore catalog tab style mismatch")
    try expect(catalog.tabs.first?.categories.first?.title == "Male", "Explore tab category title mismatch")
    try expect(catalog.tabs.first?.categories.first?.children.first?.title == "Fantasy", "Explore nested category title mismatch")
    try expect(catalog.tabs.first?.categories.first?.children.first?.url == "hot-male-fantasy", "Explore nested category URL mismatch")
    try expect(catalog.categories.first?.title == "All", "Explore root category title mismatch")
    try expect(catalog.categories.first?.children.first?.title == "Finished", "Explore root child category mismatch")
}

func testSourceDetailTocContentGoldenFixtures() throws {
    let source = try BookSourceEnvelope(data: fixtureData("book-source-pipeline.seed"))
    let normalizer = SourceContentNormalizer()

    let detailFixture = try RoundTrip.decodeObject(fixtureData("source-detail.seed", subdirectory: "Fixtures/golden"))
    guard
        let detailInput = detailFixture["input"]?.objectValue,
        let detailResponse = detailInput["mockResponse"],
        let detailExpected = detailFixture["androidExpected"]?.objectValue
    else {
        throw SmokeTestError.failed("Invalid source detail golden fixture")
    }
    let info = try normalizer.bookInfo(source: source, response: detailResponse)
    try expect(info.name == detailExpected["name"]?.stringValue, "Book info name mismatch")
    try expect(info.author == detailExpected["author"]?.stringValue, "Book info author mismatch")
    try expect(info.kind == detailExpected["kind"]?.stringValue, "Book info kind mismatch")
    try expect(info.coverURL == detailExpected["coverURL"]?.stringValue, "Book info cover mismatch")
    try expect(info.intro == detailExpected["intro"]?.stringValue, "Book info intro mismatch")
    try expect(info.latestChapterTitle == detailExpected["latestChapterTitle"]?.stringValue, "Book info latest chapter mismatch")
    try expect(info.updateTime == detailExpected["updateTime"]?.stringValue, "Book info update time mismatch")
    try expect(info.sourceName == detailExpected["sourceName"]?.stringValue, "Book info source name mismatch")

    let tocFixture = try RoundTrip.decodeObject(fixtureData("source-toc.seed", subdirectory: "Fixtures/golden"))
    guard
        let tocInput = tocFixture["input"]?.objectValue,
        let tocResponse = tocInput["mockResponse"],
        let tocExpected = tocFixture["androidExpected"]?.objectValue,
        let expectedChapters = tocExpected["chapters"]?.arrayValue
    else {
        throw SmokeTestError.failed("Invalid source toc golden fixture")
    }
    let chapters = try normalizer.chapters(source: source, response: tocResponse)
    try expect(chapters.count == expectedChapters.count, "TOC chapter count mismatch")
    try expect(chapters.first?.title == expectedChapters.first?.objectValue?["title"]?.stringValue, "TOC first title mismatch")
    try expect(chapters.first?.url == expectedChapters.first?.objectValue?["url"]?.stringValue, "TOC first URL mismatch")
    try expect(chapters.last?.order == Int(expectedChapters.last?.objectValue?["order"]?.numberValue ?? -1), "TOC order mismatch")

    let contentFixture = try RoundTrip.decodeObject(fixtureData("source-content.seed", subdirectory: "Fixtures/golden"))
    guard
        let contentInput = contentFixture["input"]?.objectValue,
        let contentResponse = contentInput["mockResponse"],
        let contentExpected = contentFixture["androidExpected"]?.objectValue,
        let expectedImages = contentExpected["imageURLs"]?.arrayValue
    else {
        throw SmokeTestError.failed("Invalid source content golden fixture")
    }
    let content = try normalizer.content(source: source, response: contentResponse)
    try expect(content.text == contentExpected["text"]?.stringValue, "Content text mismatch")
    try expect(content.nextPageURL == contentExpected["nextPageURL"]?.stringValue, "Content next URL mismatch")
    try expect(content.imageURLs.count == expectedImages.count, "Content image count mismatch")
    try expect(content.imageURLs.first == expectedImages.first?.stringValue, "Content image URL mismatch")

    let htmlContent = try normalizer.content(
        source: source,
        response: .object([
            "paragraphs": .array([
                .string("&lt;p&gt;第一段&nbsp;&lt;/p&gt;"),
                .string("<div>第二<br>行</div><script>bad()</script><style>.hidden{}</style>")
            ])
        ])
    )
    try expect(
        htmlContent.text == "第一段\n第二\n行",
        "Content normalizer should store readable text instead of HTML: \(htmlContent.text)"
    )
    try expect(!htmlContent.text.contains("<"), "Content normalizer should strip HTML tags before caching")
    try expect(!htmlContent.text.contains("bad()"), "Content normalizer should strip script body before caching")
    let htmlImageContent = try normalizer.content(
        source: source,
        response: .object([
            "paragraphs": .array([
                .string(#"<p>图前<img src="/img/1.jpg" click="/jump/1">图后</p>"#),
                .string(#"<img data-src="/img/2.jpg,{&quot;click&quot;:&quot;/jump/2&quot;}">"#)
            ])
        ]),
        context: RuleContext(variables: ["chapterUrl": "https://content.example.invalid/book/1/chapter/1"])
    )
    try expect(
        htmlImageContent.text == "图前\n图后",
        "Content normalizer should strip inline image tags from text: \(htmlImageContent.text)"
    )
    try expect(
        htmlImageContent.imageURLs == [
            "https://content.example.invalid/img/1.jpg",
            "https://content.example.invalid/img/2.jpg"
        ],
        "Content normalizer should preserve inline HTML image URLs: \(htmlImageContent.imageURLs)"
    )
    try expect(
        htmlImageContent.imageClickURLs == [
            "https://content.example.invalid/jump/1",
            "https://content.example.invalid/jump/2"
        ],
        "Content normalizer should preserve inline HTML image click URLs: \(htmlImageContent.imageClickURLs)"
    )

    let plainComparisonContent = try normalizer.content(
        source: source,
        response: .object([
            "paragraphs": .array([.string("1 < 2 && 3 > 2")])
        ])
    )
    try expect(
        plainComparisonContent.text == "1 < 2 && 3 > 2",
        "Content normalizer should not treat comparison operators as HTML"
    )
}

func testSourceGoldenOutputRunner() throws {
    let searchSource = try BookSourceEnvelope(data: fixtureData("book-source.seed"))
    let pipelineSource = try BookSourceEnvelope(data: fixtureData("book-source-pipeline.seed"))
    let runner = SourceGoldenOutputRunner()

    let searchFixture = try RoundTrip.decodeObject(fixtureData("source-search.seed", subdirectory: "Fixtures/golden"))
    let exploreFixture = try RoundTrip.decodeObject(fixtureData("source-explore.seed", subdirectory: "Fixtures/golden"))
    let detailFixture = try RoundTrip.decodeObject(fixtureData("source-detail.seed", subdirectory: "Fixtures/golden"))
    let tocFixture = try RoundTrip.decodeObject(fixtureData("source-toc.seed", subdirectory: "Fixtures/golden"))
    let contentFixture = try RoundTrip.decodeObject(fixtureData("source-content.seed", subdirectory: "Fixtures/golden"))

    let searchReport = try runner.run(kind: .search, source: searchSource, fixture: searchFixture)
    let exploreReport = try runner.run(kind: .explore, source: searchSource, fixture: exploreFixture)
    let detailReport = try runner.run(kind: .detail, source: pipelineSource, fixture: detailFixture)
    let tocReport = try runner.run(kind: .toc, source: pipelineSource, fixture: tocFixture)
    let contentReport = try runner.run(kind: .content, source: pipelineSource, fixture: contentFixture)

    try expect(searchReport.isEmpty, "Source golden runner search diff should be empty")
    try expect(exploreReport.isEmpty, "Source golden runner explore diff should be empty")
    try expect(detailReport.isEmpty, "Source golden runner detail diff should be empty")
    try expect(tocReport.isEmpty, "Source golden runner toc diff should be empty")
    try expect(contentReport.isEmpty, "Source golden runner content diff should be empty")

    guard
        let detailInput = detailFixture["input"]?.objectValue,
        let detailResponse = detailInput["mockResponse"]
    else {
        throw SmokeTestError.failed("Invalid source detail golden fixture")
    }
    let actualDetail = try runner.normalizedOutput(kind: .detail, source: pipelineSource, response: detailResponse)
    let diff = runner.diff(
        expected: .object(["name": .string("Different Synthetic Detail Book")]),
        actual: actualDetail
    )
    try expect(diff.entries.contains { $0.path == "$.name" }, "Source golden runner missing field diff")
}

func testSourcePipelineDetailTocContentRequests() throws {
    let source = try BookSourceEnvelope(data: fixtureData("book-source-pipeline.seed"))
    let bookURL = "https://pipeline.example.invalid/book/1"
    let chapterURL = "\(bookURL)/chapter/1"
    let transport = MockSourceTransport(responses: [
        "\(bookURL)?detail=1": SourceResponse(
            bodyString: """
            {
              "title": "Pipeline Detail Book",
              "author": "Pipeline Author",
              "category": "Synthetic",
              "cover": "https://pipeline.example.invalid/cover.jpg",
              "intro": "Pipeline intro",
              "latest": "Chapter 2",
              "updated": "2026-07-03"
            }
            """
        ),
        "\(bookURL)/toc?page=2": SourceResponse(
            bodyString: """
            {
              "chapters": [
                {"title": "Chapter 1", "url": "\(chapterURL)"},
                {"title": "Chapter 2", "url": "\(bookURL)/chapter/2"}
              ]
            }
            """
        ),
        "\(chapterURL)?page=1": SourceResponse(
            bodyString: """
            {
              "paragraphs": ["Line one", "Line two"],
              "next": "\(chapterURL)?page=2",
              "images": ["https://pipeline.example.invalid/image-1.jpg"]
            }
            """
        )
    ])
    var pipeline = SourcePipeline(transport: transport)

    let info = try pipeline.bookInfo(source: source, bookURL: bookURL)
    let chapters = try pipeline.chapters(source: source, bookURL: bookURL, page: 2)
    let content = try pipeline.content(source: source, chapterURL: chapterURL)
    let capturedURLs = pipeline.transport.capturedRequests.map(\.url)

    try expect(info.name == "Pipeline Detail Book", "Pipeline detail name mismatch")
    try expect(chapters.count == 2, "Pipeline TOC chapter count mismatch")
    try expect(chapters.first?.url == chapterURL, "Pipeline TOC chapter URL mismatch")
    try expect(content.text == "Line one\nLine two", "Pipeline content text mismatch")
    try expect(content.nextPageURL == "\(chapterURL)?page=2", "Pipeline content next URL mismatch")
    try expect(capturedURLs == [
        "\(bookURL)?detail=1",
        "\(bookURL)/toc?page=2",
        "\(chapterURL)?page=1"
    ], "Pipeline generated request URL order mismatch")
}

func testSourcePipelineMultiPageTocMerge() throws {
    let source = try BookSourceEnvelope(data: fixtureData("book-source-pipeline.seed"))
    let bookURL = "https://toc-pages.example.invalid/book/1"
    let transport = MockSourceTransport(responses: [
        "\(bookURL)/toc?page=1": SourceResponse(bodyString: """
        {
          "chapters": [
            {"title": "Chapter 1", "url": "\(bookURL)/chapter/1"}
          ],
          "next": "\(bookURL)/toc?page=2"
        }
        """),
        "\(bookURL)/toc?page=2": SourceResponse(bodyString: """
        {
          "chapters": [
            {"title": "Chapter 2", "url": "\(bookURL)/chapter/2"},
            {"title": "Chapter 3", "url": "\(bookURL)/chapter/3"}
          ],
          "next": "\(bookURL)/toc?page=3"
        }
        """),
        "\(bookURL)/toc?page=3": SourceResponse(bodyString: """
        {
          "chapters": [
            {"title": "Chapter 4", "url": "\(bookURL)/chapter/4"}
          ]
        }
        """)
    ])
    var pipeline = SourcePipeline(transport: transport)

    let chapters = try pipeline.chapterPages(source: source, bookURL: bookURL, maxPages: 5)
    try expect(chapters.map(\.title) == ["Chapter 1", "Chapter 2", "Chapter 3", "Chapter 4"], "Multi-page TOC merge mismatch")
    try expect(chapters.map(\.order) == [0, 1, 2, 3], "Multi-page TOC order mismatch")
    try expect(
        chapters.map(\.baseURL) == [
            "\(bookURL)/toc?page=1",
            "\(bookURL)/toc?page=2",
            "\(bookURL)/toc?page=2",
            "\(bookURL)/toc?page=3"
        ],
        "Multi-page TOC chapter baseUrl mismatch"
    )
    try expect(
        pipeline.transport.capturedRequests.map(\.url) == [
            "\(bookURL)/toc?page=1",
            "\(bookURL)/toc?page=2",
            "\(bookURL)/toc?page=3"
        ],
        "Multi-page TOC request order mismatch"
    )

    var reversePipeline = SourcePipeline(transport: transport)
    let reversed = try reversePipeline.chapterPages(source: source, bookURL: bookURL, maxPages: 2, reverse: true)
    try expect(reversed.map(\.title) == ["Chapter 3", "Chapter 2", "Chapter 1"], "Multi-page TOC reverse mismatch")
    try expect(reversed.map(\.order) == [0, 1, 2], "Multi-page TOC reverse order mismatch")
    try expect(
        reversed.map(\.baseURL) == [
            "\(bookURL)/toc?page=2",
            "\(bookURL)/toc?page=2",
            "\(bookURL)/toc?page=1"
        ],
        "Multi-page TOC reverse chapter baseUrl mismatch"
    )
}

func testSourcePipelineMultiPageContentMerge() throws {
    let source = try BookSourceEnvelope(data: fixtureData("book-source-pipeline.seed"))
    let chapterURL = "https://multipage.example.invalid/book/1/chapter/1"
    let transport = MockSourceTransport(responses: [
        "\(chapterURL)?page=1": SourceResponse(bodyString: """
        {
          "paragraphs": ["Page one"],
          "next": "\(chapterURL)?page=2",
          "images": ["https://multipage.example.invalid/image-1.jpg"]
        }
        """),
        "\(chapterURL)?page=2": SourceResponse(bodyString: """
        {
          "paragraphs": ["Page two"],
          "next": "\(chapterURL)?page=3",
          "images": ["https://multipage.example.invalid/image-2.jpg"]
        }
        """),
        "\(chapterURL)?page=3": SourceResponse(bodyString: """
        {
          "paragraphs": ["Page three"],
          "images": []
        }
        """)
    ])
    var pipeline = SourcePipeline(transport: transport)

    let content = try pipeline.contentPages(source: source, chapterURL: chapterURL, maxPages: 5)

    try expect(content.text == "Page one\nPage two\nPage three", "Multi-page content text merge mismatch")
    try expect(content.nextPageURL == nil, "Multi-page content should clear consumed next URL")
    try expect(
        content.imageURLs == [
            "https://multipage.example.invalid/image-1.jpg",
            "https://multipage.example.invalid/image-2.jpg"
        ],
        "Multi-page content image merge mismatch"
    )
    try expect(
        pipeline.transport.capturedRequests.map(\.url) == [
            "\(chapterURL)?page=1",
            "\(chapterURL)?page=2",
            "\(chapterURL)?page=3"
        ],
        "Multi-page content request order mismatch"
    )

    var limitedPipeline = SourcePipeline(transport: transport)
    let limited = try limitedPipeline.contentPages(source: source, chapterURL: chapterURL, maxPages: 1)
    try expect(limited.text == "Page one", "Limited multi-page content text mismatch")
    try expect(limited.nextPageURL == "\(chapterURL)?page=2", "Limited multi-page content next URL mismatch")
}

func testSourceReadingLoadPipeline() throws {
    let source = try BookSourceEnvelope(data: fixtureData("book-source-pipeline.seed"))
    let bookURL = "https://reading.example.invalid/book/1"
    let firstChapterURL = "\(bookURL)/chapter/1"
    let secondChapterURL = "\(bookURL)/chapter/2"
    let transport = MockSourceTransport(responses: [
        "\(bookURL)?detail=1": SourceResponse(bodyString: """
        {
          "title": "Reading Load Book",
          "author": "Reading Author",
          "category": "Synthetic",
          "cover": "https://reading.example.invalid/cover.jpg",
          "intro": "Reading intro",
          "latest": "Chapter 2",
          "updated": "2026-07-03"
        }
        """),
        "\(bookURL)/toc?page=1": SourceResponse(bodyString: """
        {
          "chapters": [
            {"title": "Chapter 1", "url": "\(firstChapterURL)", "info": "2026-07-03 字数1.2万字", "vip": "yes", "pay": "0", "variable": {"token": "chapter-token"}, "imgUrl": "https://reading.example.invalid/title.jpg"},
            {"title": "Chapter 2", "url": "\(secondChapterURL)"}
          ]
        }
        """),
        "\(firstChapterURL)?page=1": SourceResponse(bodyString: """
        {
          "paragraphs": ["Reading line one", "Reading line two"],
          "next": "\(firstChapterURL)?page=2",
          "images": []
        }
        """)
    ])
    var pipeline = SourcePipeline(transport: transport)

    let result = try pipeline.readingLoad(source: source, bookURL: bookURL)
    let capturedURLs = pipeline.transport.capturedRequests.map(\.url)
    let debugEvents = pipeline.trace.events.filter { $0.phase == .debug }
    let debugMessages = debugEvents.map(\.message)
    let traceRows = SourceTraceFormatter().rows(from: pipeline.trace)
    let responseStates = pipeline.trace.events.filter { $0.phase == .response }.map(\.state)

    try expect(result.bookInfo.name == "Reading Load Book", "Reading load book info mismatch")
    try expect(result.chapters.count == 2, "Reading load chapter count mismatch")
    try expect(result.selectedChapter?.url == firstChapterURL, "Reading load selected chapter mismatch")
    try expect(result.selectedChapter?.tag == "2026-07-03", "Reading load chapter tag mismatch")
    try expect(result.selectedChapter?.wordCount == "1.2万字", "Reading load chapter word count mismatch")
    try expect(result.selectedChapter?.isVIP == true, "Reading load chapter VIP flag mismatch")
    try expect(result.selectedChapter?.isPay == false, "Reading load chapter pay flag mismatch")
    try expect(
        result.selectedChapter?.variable == .object(["token": .string("chapter-token")]),
        "Reading load chapter variable mismatch"
    )
    try expect(
        result.selectedChapter?.imageURL == "https://reading.example.invalid/title.jpg",
        "Reading load chapter image URL mismatch"
    )
    try expect(result.content?.text == "Reading line one\nReading line two", "Reading load content mismatch")
    try expect(capturedURLs == [
        "\(bookURL)?detail=1",
        "\(bookURL)/toc?page=1",
        "\(firstChapterURL)?page=1"
    ], "Reading load request order mismatch")
    let detailStart = try expectValue(
        debugMessages.firstIndex(of: "⇒开始访问详情页:\(bookURL)"),
        "Reading load detail trace start missing"
    )
    let detailParseStart = try expectValue(
        debugMessages.firstIndex(of: "︾开始解析详情页"),
        "Reading load detail parse start missing"
    )
    let detailFetch = try expectValue(
        debugMessages.firstIndex { $0 == "≡获取成功:\(bookURL)?detail=1" },
        "Reading load detail fetch trace missing"
    )
    let detailName = try expectValue(
        debugMessages.firstIndex(of: "└Reading Load Book"),
        "Reading load detail title trace missing"
    )
    let detailParseEnd = try expectValue(
        debugMessages.firstIndex(of: "︽详情页解析完成"),
        "Reading load detail parse completion missing"
    )
    let tocParseStart = try expectValue(
        debugMessages.firstIndex(of: "︾开始解析目录页"),
        "Reading load TOC parse start missing"
    )
    let tocListParseStart = try expectValue(
        debugMessages.firstIndex(of: "┌解析目录列表"),
        "Reading load TOC list parse trace start missing"
    )
    let tocTotal = try expectValue(
        debugMessages.firstIndex(of: "◇目录总数:2"),
        "Reading load TOC total trace missing"
    )
    let tocChapterInfo = try expectValue(
        debugMessages.firstIndex(of: "◇章节信息:2026-07-03 1.2万字"),
        "Reading load TOC chapter info trace missing"
    )
    let tocChapterWordCountDetected = try expectValue(
        debugMessages.firstIndex(of: "⇒已识别到章节信息中的字数"),
        "Reading load TOC chapter word count detection trace missing"
    )
    let tocVIP = try expectValue(
        debugMessages.firstIndex(of: "◇是否VIP:true"),
        "Reading load TOC VIP trace missing"
    )
    let tocPay = try expectValue(
        debugMessages.firstIndex(of: "◇是否购买:false"),
        "Reading load TOC pay trace missing"
    )
    let tocParseEnd = try expectValue(
        debugMessages.firstIndex(of: "︽目录页解析完成"),
        "Reading load TOC parse completion missing"
    )
    let tocListParseEnd = try expectValue(
        debugMessages.firstIndex(of: "└目录列表解析完成"),
        "Reading load TOC list parse trace end missing"
    )
    let contentParseStart = try expectValue(
        debugMessages.firstIndex(of: "︾开始解析正文页"),
        "Reading load content parse start missing"
    )
    let contentTitleStart = try expectValue(
        debugMessages.firstIndex(of: "┌获取章节名称"),
        "Reading load content chapter title trace start missing"
    )
    let contentTitle = try expectValue(
        debugMessages.firstIndex(of: "└Chapter 1"),
        "Reading load content chapter title trace missing"
    )
    let contentLength = try expectValue(
        debugMessages.firstIndex(of: "└正文长度:33"),
        "Reading load content length trace missing"
    )
    let contentParseEnd = try expectValue(
        debugMessages.firstIndex(of: "︽正文页解析完成"),
        "Reading load content parse completion missing"
    )
    try expect(
        detailStart < detailParseStart
            && detailParseStart < detailFetch
            && detailFetch < detailName
            && detailName < detailParseEnd
            && detailParseEnd < tocParseStart
            && tocParseStart < tocListParseStart
            && tocListParseStart < tocChapterInfo
            && tocChapterInfo < tocChapterWordCountDetected
            && tocChapterWordCountDetected < tocVIP
            && tocVIP < tocPay
            && tocPay < tocListParseEnd
            && tocListParseEnd < tocTotal
            && tocTotal < tocParseEnd
            && tocParseEnd < contentParseStart
            && contentParseStart < contentTitleStart
            && contentTitleStart < contentTitle
            && contentTitle < contentLength
            && contentLength < contentParseEnd,
        "Reading load Android-style debug trace sequence mismatch"
    )
    try expect(debugMessages.contains("┌获取目录列表"), "Reading load trace should record TOC list step")
    try expect(debugMessages.contains("┌解析目录列表"), "Reading load trace should record TOC item parsing step")
    try expect(debugMessages.contains("└目录列表解析完成"), "Reading load trace should record TOC item parsing completion")
    try expect(debugMessages.contains("┌获取章节名称"), "Reading load trace should record chapter title step")
    try expect(debugMessages.contains("┌获取正文内容"), "Reading load trace should record content step")
    try expect(debugEvents.last?.state == 1000, "Reading load content completion state mismatch")
    try expect(responseStates == [20, 30, 40], "Reading load response trace states should match Android detail/toc/content states")
    try expect(traceRows.last?.title == "︽正文页解析完成", "Reading load trace viewer final row mismatch")
    try expect(traceRows.last?.state == 1000, "Reading load trace viewer final state mismatch")

    let nextChapterJSBookURL = "https://reading-next-js.example.invalid/book/1"
    let nextChapterJSFirstURL = "\(nextChapterJSBookURL)/chapter/1"
    let nextChapterJSSecondURL = "\(nextChapterJSBookURL)/chapter/2"
    let nextChapterJSSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Reading Next Chapter JS Source"),
        "bookSourceUrl": .string("https://reading-next-js.example.invalid/source"),
        "enabled": .bool(true),
        "bookInfoUrl": .string("{bookUrl}?detail=1"),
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
    var nextChapterJSPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "\(nextChapterJSBookURL)?detail=1": SourceResponse(bodyString: #"{"title":"Next Chapter JS Book"}"#),
        "\(nextChapterJSBookURL)/toc": SourceResponse(bodyString: """
        {"chapters":[
          {"title":"第一章","url":"\(nextChapterJSFirstURL)"},
          {"title":"第二章","url":"\(nextChapterJSSecondURL)"}
        ]}
        """),
        nextChapterJSFirstURL: SourceResponse(bodyString: #"{"content":"ignored"}"#)
    ]))
    let nextChapterJSResult = try nextChapterJSPipeline.readingLoad(
        source: nextChapterJSSource,
        bookURL: nextChapterJSBookURL
    )
    try expect(
        nextChapterJSResult.content?.text == nextChapterJSSecondURL,
        "Reading load content JS should expose Android nextChapterUrl fallback from TOC"
    )
    try expect(
        nextChapterJSPipeline.transport.capturedRequests.map(\.url) == [
            "\(nextChapterJSBookURL)?detail=1",
            "\(nextChapterJSBookURL)/toc",
            nextChapterJSFirstURL
        ],
        "Reading load nextChapterUrl JS request order mismatch"
    )

    let emptyTOCSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Empty TOC Trace Source"),
        "bookSourceUrl": .string("https://empty-toc-trace.example.invalid/source"),
        "enabled": .bool(true),
        "ruleToc": .object([
            "chapterList": .string("$.chapters[*]"),
            "chapterName": .string("$.title"),
            "chapterUrl": .string("$.url")
        ])
    ])
    var emptyTOCPipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "https://empty-toc-trace.example.invalid/book/1": SourceResponse(bodyString: #"{"chapters":[]}"#)
    ]))
    let emptyTOCChapters = try emptyTOCPipeline.chapters(
        source: emptyTOCSource,
        bookURL: "https://empty-toc-trace.example.invalid/book/1"
    )
    let emptyTOCMessages = emptyTOCPipeline.trace.events
        .filter { $0.phase == .debug }
        .map(\.message)
    try expect(emptyTOCChapters.isEmpty, "Empty TOC trace fixture should produce no chapters")
    try expect(
        emptyTOCMessages.contains("◇章节列表为空"),
        "Empty TOC trace should mirror Android empty chapter-list message"
    )
    try expect(
        emptyTOCMessages.contains("└目录列表解析完成"),
        "Empty TOC trace should still record TOC parse completion"
    )

    let emptyContentRuleSource = BookSourceEnvelope(raw: [
        "bookSourceName": .string("Empty Content Rule Source"),
        "bookSourceUrl": .string("https://empty-content-rule.example.invalid/source"),
        "enabled": .bool(true),
        "bookInfoUrl": .string("{bookUrl}?detail=1"),
        "tocUrl": .string("{bookUrl}/toc"),
        "ruleBookInfo": .object([
            "name": .string("$.title"),
            "author": .string("$.author")
        ]),
        "ruleToc": .object([
            "chapterList": .string("$.chapters[*]"),
            "chapterName": .string("$.title"),
            "chapterUrl": .string("$.url")
        ]),
        "ruleContent": .object([:])
    ])
    let emptyContentRuleBookURL = "https://empty-content-rule.example.invalid/book/1"
    let emptyContentRuleChapterURL = "\(emptyContentRuleBookURL)/chapter/1"
    var emptyContentRulePipeline = SourcePipeline(transport: MockSourceTransport(responses: [
        "\(emptyContentRuleBookURL)?detail=1": SourceResponse(bodyString: #"{"title":"Empty Rule Book","author":"Reading Author"}"#),
        "\(emptyContentRuleBookURL)/toc": SourceResponse(bodyString: """
        {
          "chapters": [
            {"title": "Direct Link Chapter", "url": "\(emptyContentRuleChapterURL)"}
          ]
        }
        """)
    ]))
    let emptyContentRuleResult = try emptyContentRulePipeline.readingLoad(
        source: emptyContentRuleSource,
        bookURL: emptyContentRuleBookURL
    )
    let emptyContentRuleDebugMessages = emptyContentRulePipeline.trace.events
        .filter { $0.phase == .debug }
        .map(\.message)
    try expect(
        emptyContentRuleResult.content?.text == emptyContentRuleChapterURL,
        "Reading load should use chapter URL as content when Android content rule is empty"
    )
    try expect(
        emptyContentRulePipeline.transport.capturedRequests.map(\.url) == [
            "\(emptyContentRuleBookURL)?detail=1",
            "\(emptyContentRuleBookURL)/toc"
        ],
        "Reading load empty content rule should not request chapter URL"
    )
    try expect(
        emptyContentRuleDebugMessages.contains("⇒正文规则为空,使用章节链接:\(emptyContentRuleChapterURL)"),
        "Reading load empty content rule should trace Android direct-link fallback"
    )
    try expect(
        emptyContentRuleDebugMessages.last == "︽正文页解析完成",
        "Reading load empty content rule should trace content completion"
    )

    let volumeOnlyBookURL = "https://reading.example.invalid/book/volume-only"
    let volumeOnlyTransport = MockSourceTransport(responses: [
        "\(volumeOnlyBookURL)?detail=1": SourceResponse(bodyString: """
        {
          "title": "Volume Only Book",
          "author": "Reading Author"
        }
        """),
        "\(volumeOnlyBookURL)/toc?page=1": SourceResponse(bodyString: """
        {
          "chapters": [
            {"title": "第一卷", "url": "", "volume": true},
            {"title": "第二卷", "url": "", "volume": true}
          ]
        }
        """)
    ])
    var volumeOnlyPipeline = SourcePipeline(transport: volumeOnlyTransport)
    let volumeOnlyResult = try volumeOnlyPipeline.readingLoad(source: source, bookURL: volumeOnlyBookURL)
    let volumeOnlyDebugMessages = volumeOnlyPipeline.trace.events
        .filter { $0.phase == .debug }
        .map(\.message)

    try expect(volumeOnlyResult.chapters.count == 2, "Reading load should preserve volume-only TOC rows")
    try expect(volumeOnlyResult.selectedChapter == nil, "Reading load should not select Android volume placeholders")
    try expect(volumeOnlyResult.content == nil, "Reading load should not request content for volume placeholders")
    try expect(
        volumeOnlyPipeline.transport.capturedRequests.map(\.url) == [
            "\(volumeOnlyBookURL)?detail=1",
            "\(volumeOnlyBookURL)/toc?page=1"
        ],
        "Reading load volume-only request order mismatch"
    )
    try expect(
        volumeOnlyDebugMessages.contains("≡没有正文章节"),
        "Reading load volume-only trace should explain missing readable chapters"
    )
    try expect(
        !volumeOnlyDebugMessages.contains("︾开始解析正文页"),
        "Reading load volume-only trace should not start content parsing"
    )
}

func testSourceImageChapterOutput() throws {
    let imageOnly = SourceChapterContent(
        text: "   ",
        nextPageURL: "https://image.example.invalid/chapter/1?page=2",
        imageURLs: [
            "https://image.example.invalid/page-1.jpg",
            "https://image.example.invalid/page-2.jpg"
        ],
        imageClickURLs: [
            "https://image.example.invalid/detail/1",
            "https://image.example.invalid/detail/2"
        ]
    )
    let mixed = SourceChapterContent(
        text: "Caption",
        imageURLs: ["https://image.example.invalid/page-3.jpg"]
    )
    let empty = SourceChapterContent(text: "")

    try expect(imageOnly.kind == .image, "Image-only chapter kind mismatch")
    try expect(imageOnly.imageChapter?.pages.count == 2, "Image chapter page count mismatch")
    try expect(imageOnly.imageChapter?.pages.first?.index == 0, "Image chapter first index mismatch")
    try expect(
        imageOnly.imageChapter?.pages.last?.url == "https://image.example.invalid/page-2.jpg",
        "Image chapter URL mismatch"
    )
    try expect(
        imageOnly.imageChapter?.pages.last?.clickURL == "https://image.example.invalid/detail/2",
        "Image chapter click URL mismatch"
    )
    try expect(
        imageOnly.imageChapter?.nextPageURL == "https://image.example.invalid/chapter/1?page=2",
        "Image chapter next URL mismatch"
    )
    let mergedImages = SourceChapterContent.merged([
        SourceChapterContent(
            text: "",
            imageURLs: ["https://image.example.invalid/a.jpg", "https://image.example.invalid/b.jpg"],
            imageClickURLs: ["https://image.example.invalid/a-open"]
        ),
        SourceChapterContent(
            text: "",
            imageURLs: ["https://image.example.invalid/c.jpg"],
            imageClickURLs: ["https://image.example.invalid/c-open"]
        )
    ])
    try expect(
        mergedImages.imageClickURLs == [
            "https://image.example.invalid/a-open",
            "",
            "https://image.example.invalid/c-open"
        ],
        "Merged image chapter click URLs should remain aligned"
    )
    try expect(mixed.kind == .mixed, "Mixed chapter kind mismatch")
    try expect(mixed.imageChapter?.contentKind == .mixed, "Mixed image chapter kind mismatch")
    try expect(empty.kind == .empty, "Empty chapter kind mismatch")
    try expect(empty.imageChapter == nil, "Empty chapter should not produce image chapter")
}

func sourcePipelineAdvancedGoldenSummary(input: JSONValue) throws -> JSONValue {
    guard let object = input.objectValue, let sourceObject = object["source"]?.objectValue else {
        throw SmokeTestError.failed("Invalid source pipeline advanced golden input")
    }
    let source = BookSourceEnvelope(raw: sourceObject)

    return .object([
        "requestPipeline": try sourcePipelineRequestGoldenSummary(source: source, input: object["requestPipeline"]?.objectValue ?? [:]),
        "readingLoad": try sourcePipelineReadingLoadGoldenSummary(source: source, input: object["readingLoad"]?.objectValue ?? [:]),
        "tocMerge": try sourcePipelineTocMergeGoldenSummary(source: source, input: object["tocMerge"]?.objectValue ?? [:]),
        "contentMerge": try sourcePipelineContentMergeGoldenSummary(source: source, input: object["contentMerge"]?.objectValue ?? [:]),
        "imageChapter": try sourcePipelineImageChapterGoldenSummary(input: object["imageChapter"]?.arrayValue ?? []),
        "failures": try sourcePipelineFailureGoldenSummary(source: source, input: object["failures"]?.arrayValue ?? []),
        "keepBothImport": try sourcePipelineKeepBothImportGoldenSummary(input: object["keepBothImport"]?.objectValue ?? [:])
    ])
}

func sourcePipelineRequestGoldenSummary(source: BookSourceEnvelope, input: [String: JSONValue]) throws -> JSONValue {
    guard let bookURL = input["bookURL"]?.stringValue, let chapterURL = input["chapterURL"]?.stringValue else {
        throw SmokeTestError.failed("Invalid source pipeline request input")
    }
    let responses = try sourceResponses(from: input["mockResponses"]?.objectValue ?? [:], context: "source pipeline request")
    var pipeline = SourcePipeline(transport: MockSourceTransport(responses: responses))

    let info = try pipeline.bookInfo(source: source, bookURL: bookURL)
    let chapters = try pipeline.chapters(source: source, bookURL: bookURL, page: Int(input["tocPage"]?.numberValue ?? 1))
    let content = try pipeline.content(source: source, chapterURL: chapterURL)

    return .object([
        "bookInfo": sourceBookInfoGoldenSummary(info),
        "chapters": .array(chapters.map(sourceChapterGoldenSummary)),
        "content": sourceChapterContentGoldenSummary(content),
        "capturedRequests": .array(pipeline.transport.capturedRequests.map(sourceRequestGoldenSummary))
    ])
}

func sourcePipelineReadingLoadGoldenSummary(source: BookSourceEnvelope, input: [String: JSONValue]) throws -> JSONValue {
    guard let bookURL = input["bookURL"]?.stringValue else {
        throw SmokeTestError.failed("Invalid source pipeline reading load input")
    }
    let responses = try sourceResponses(from: input["mockResponses"]?.objectValue ?? [:], context: "source pipeline reading load")
    var pipeline = SourcePipeline(transport: MockSourceTransport(responses: responses))
    let result = try pipeline.readingLoad(
        source: source,
        bookURL: bookURL,
        chapterURL: input["chapterURL"]?.stringValue,
        detailPage: Int(input["detailPage"]?.numberValue ?? 1),
        tocPage: Int(input["tocPage"]?.numberValue ?? 1),
        contentPage: Int(input["contentPage"]?.numberValue ?? 1)
    )

    return .object([
        "bookInfo": sourceBookInfoGoldenSummary(result.bookInfo),
        "chapters": .array(result.chapters.map(sourceChapterGoldenSummary)),
        "selectedChapter": result.selectedChapter.map(sourceChapterGoldenSummary) ?? .null,
        "content": result.content.map(sourceChapterContentGoldenSummary) ?? .null,
        "capturedRequests": .array(pipeline.transport.capturedRequests.map(sourceRequestGoldenSummary))
    ])
}

func sourcePipelineTocMergeGoldenSummary(source: BookSourceEnvelope, input: [String: JSONValue]) throws -> JSONValue {
    guard let bookURL = input["bookURL"]?.stringValue else {
        throw SmokeTestError.failed("Invalid source pipeline TOC merge input")
    }
    let responses = try sourceResponses(from: input["mockResponses"]?.objectValue ?? [:], context: "source pipeline TOC merge")

    var pipeline = SourcePipeline(transport: MockSourceTransport(responses: responses))
    let chapters = try pipeline.chapterPages(source: source, bookURL: bookURL, maxPages: Int(input["maxPages"]?.numberValue ?? 5))

    var reversePipeline = SourcePipeline(transport: MockSourceTransport(responses: responses))
    let reversed = try reversePipeline.chapterPages(
        source: source,
        bookURL: bookURL,
        maxPages: Int(input["reverseMaxPages"]?.numberValue ?? input["maxPages"]?.numberValue ?? 5),
        reverse: true
    )

    return .object([
        "chapters": .array(chapters.map(sourceChapterGoldenSummary)),
        "capturedRequests": .array(pipeline.transport.capturedRequests.map(sourceRequestGoldenSummary)),
        "reversedChapters": .array(reversed.map(sourceChapterGoldenSummary)),
        "reverseCapturedRequests": .array(reversePipeline.transport.capturedRequests.map(sourceRequestGoldenSummary))
    ])
}

func sourcePipelineContentMergeGoldenSummary(source: BookSourceEnvelope, input: [String: JSONValue]) throws -> JSONValue {
    guard let chapterURL = input["chapterURL"]?.stringValue else {
        throw SmokeTestError.failed("Invalid source pipeline content merge input")
    }
    let responses = try sourceResponses(from: input["mockResponses"]?.objectValue ?? [:], context: "source pipeline content merge")

    var pipeline = SourcePipeline(transport: MockSourceTransport(responses: responses))
    let content = try pipeline.contentPages(source: source, chapterURL: chapterURL, maxPages: Int(input["maxPages"]?.numberValue ?? 5))

    var limitedPipeline = SourcePipeline(transport: MockSourceTransport(responses: responses))
    let limited = try limitedPipeline.contentPages(
        source: source,
        chapterURL: chapterURL,
        maxPages: Int(input["limitedMaxPages"]?.numberValue ?? 1)
    )

    return .object([
        "content": sourceChapterContentGoldenSummary(content),
        "capturedRequests": .array(pipeline.transport.capturedRequests.map(sourceRequestGoldenSummary)),
        "limitedContent": sourceChapterContentGoldenSummary(limited),
        "limitedCapturedRequests": .array(limitedPipeline.transport.capturedRequests.map(sourceRequestGoldenSummary))
    ])
}

func sourcePipelineImageChapterGoldenSummary(input: [JSONValue]) throws -> JSONValue {
    .array(try input.map { value in
        guard let object = value.objectValue, let id = object["id"]?.stringValue else {
            throw SmokeTestError.failed("Invalid source pipeline image chapter input")
        }
        let content = SourceChapterContent(
            text: object["text"]?.stringValue ?? "",
            nextPageURL: object["nextPageURL"]?.stringValue,
            imageURLs: object["imageURLs"]?.arrayValue?.compactMap(\.stringValue) ?? []
        )
        return .object([
            "id": .string(id),
            "content": sourceChapterContentGoldenSummary(content)
        ])
    })
}

func sourcePipelineFailureGoldenSummary(source: BookSourceEnvelope, input: [JSONValue]) throws -> JSONValue {
    .array(try input.map { value in
        guard let object = value.objectValue, let id = object["id"]?.stringValue else {
            throw SmokeTestError.failed("Invalid source pipeline failure input")
        }
        return try sourcePipelineFailureCaseGoldenSummary(id: id, source: source, input: object)
    })
}

func sourcePipelineFailureCaseGoldenSummary(id: String, source: BookSourceEnvelope, input: [String: JSONValue]) throws -> JSONValue {
    let operation = input["operation"]?.stringValue ?? "bookInfo"
    let sourceOverride = input["source"]?.objectValue.map(BookSourceEnvelope.init(raw:)) ?? source

    if operation == "transportBookInfo" {
        var pipeline = SourcePipeline(transport: SequencedSourceTransport(steps: [.error(.network)]))
        do {
            _ = try pipeline.bookInfo(
                source: sourceOverride,
                bookURL: input["bookURL"]?.stringValue ?? "https://advanced-errors.example.invalid/book/1"
            )
            throw SmokeTestError.failed("Source pipeline failure case should fail: \(id)")
        } catch let error as SmokeTestError {
            throw error
        } catch {
            let failure = pipeline.classifyFailure(error)
            return .object([
                "id": .string(id),
                "kind": .string(failure.kind.rawValue),
                "message": .string(failure.message),
                "statusCode": failure.statusCode.map { .number(Double($0)) } ?? .null,
                "traceErrorMessages": .array(pipeline.trace.events.filter { $0.phase == .error }.map { .string($0.message) })
            ])
        }
    }

    let responses = try sourceResponses(from: input["mockResponses"]?.objectValue ?? [:], context: "source pipeline failure")
    var pipeline = SourcePipeline(transport: MockSourceTransport(responses: responses))

    do {
        try sourcePipelineRunFailureOperation(operation, source: sourceOverride, input: input, pipeline: &pipeline)
        throw SmokeTestError.failed("Source pipeline failure case should fail: \(id)")
    } catch let error as SmokeTestError {
        throw error
    } catch {
        let failure = pipeline.classifyFailure(error)
        return .object([
            "id": .string(id),
            "kind": .string(failure.kind.rawValue),
            "message": .string(failure.message),
            "statusCode": failure.statusCode.map { .number(Double($0)) } ?? .null,
            "traceErrorMessages": .array(pipeline.trace.events.filter { $0.phase == .error }.map { .string($0.message) })
        ])
    }
}

func sourcePipelineRunFailureOperation(
    _ operation: String,
    source: BookSourceEnvelope,
    input: [String: JSONValue],
    pipeline: inout SourcePipeline<MockSourceTransport>
) throws {
    switch operation {
    case "bookInfo":
        _ = try pipeline.bookInfo(source: source, bookURL: input["bookURL"]?.stringValue ?? "https://advanced-errors.example.invalid/book/1")
    case "chapters":
        _ = try pipeline.chapters(source: source, bookURL: input["bookURL"]?.stringValue ?? "https://advanced-errors.example.invalid/book/1")
    case "content":
        _ = try pipeline.content(source: source, chapterURL: input["chapterURL"]?.stringValue ?? "https://advanced-errors.example.invalid/chapter/1")
    case "validatedContent":
        _ = try pipeline.validatedContent(source: source, chapterURL: input["chapterURL"]?.stringValue ?? "https://advanced-errors.example.invalid/chapter/1")
    default:
        throw SmokeTestError.failed("Unsupported source pipeline failure operation: \(operation)")
    }
}

func sourcePipelineKeepBothImportGoldenSummary(input: [String: JSONValue]) throws -> JSONValue {
    guard let sourceValues = input["sources"]?.arrayValue else {
        throw SmokeTestError.failed("Invalid source pipeline keep-both input")
    }

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let router = CompatibilityImportRouter(repository: repository)
    let data = try RoundTrip.encodeArray(sourceValues)

    let initial = try router.importData(data, fileName: AndroidBackupFileName.bookSource)
    let preview = try router.previewData(data, fileName: AndroidBackupFileName.bookSource)
    let keepBoth = try router.importData(data, fileName: AndroidBackupFileName.bookSource, strategy: .keepBoth)
    let records = try repository.bookSourceRecords()

    return .object([
        "initialImportedBookSourceCount": .number(Double(initial.report.importedBookSourceCount)),
        "previewConflictCount": .number(Double(preview.conflictCount)),
        "keepBothImportedBookSourceCount": .number(Double(keepBoth.report.importedBookSourceCount)),
        "diffEntries": .array(keepBoth.report.diffReport.entries.map(diffEntryGoldenSummary)),
        "storageIDs": .array(records.map(\.storageID).sorted().map(JSONValue.string)),
        "exportedSourceURLs": .array(records.compactMap(\.source.sourceURL).sorted().map(JSONValue.string))
    ])
}

func sourceBookInfoGoldenSummary(_ info: SourceBookInfo) -> JSONValue {
    .object([
        "name": info.name.map(JSONValue.string) ?? .null,
        "author": info.author.map(JSONValue.string) ?? .null,
        "kind": info.kind.map(JSONValue.string) ?? .null,
        "coverURL": info.coverURL.map(JSONValue.string) ?? .null,
        "intro": info.intro.map(JSONValue.string) ?? .null,
        "latestChapterTitle": info.latestChapterTitle.map(JSONValue.string) ?? .null,
        "updateTime": info.updateTime.map(JSONValue.string) ?? .null,
        "sourceName": info.sourceName.map(JSONValue.string) ?? .null
    ])
}

func sourceChapterGoldenSummary(_ chapter: SourceChapter) -> JSONValue {
    .object([
        "title": .string(chapter.title),
        "url": chapter.url.map(JSONValue.string) ?? .null,
        "order": .number(Double(chapter.order))
    ])
}

func sourceChapterContentGoldenSummary(_ content: SourceChapterContent) -> JSONValue {
    .object([
        "text": .string(content.text),
        "nextPageURL": content.nextPageURL.map(JSONValue.string) ?? .null,
        "imageURLs": .array(content.imageURLs.map(JSONValue.string)),
        "kind": .string(content.kind.rawValue),
        "imageChapter": content.imageChapter.map(sourceImageChapterGoldenSummary) ?? .null
    ])
}

func sourceImageChapterGoldenSummary(_ chapter: SourceImageChapter) -> JSONValue {
    .object([
        "pages": .array(chapter.pages.map { page in
            .object([
                "index": .number(Double(page.index)),
                "url": .string(page.url)
            ])
        }),
        "nextPageURL": chapter.nextPageURL.map(JSONValue.string) ?? .null,
        "contentKind": .string(chapter.contentKind.rawValue)
    ])
}

func diffEntryGoldenSummary(_ entry: DiffEntry) -> JSONValue {
    .object([
        "kind": .string(entry.kind.rawValue),
        "path": .string(entry.path),
        "expected": .string(entry.expected),
        "actual": .string(entry.actual)
    ])
}

func testSourcePipelineAdvancedGoldenFixture() throws {
    let fixture = try RoundTrip.decodeObject(fixtureData("source-pipeline-advanced.seed", subdirectory: "Fixtures/golden"))
    guard let input = fixture["input"], let expected = fixture["androidExpected"] else {
        throw SmokeTestError.failed("Invalid source pipeline advanced golden fixture")
    }

    let actual = try sourcePipelineAdvancedGoldenSummary(input: input)
    let report = CompatibilityGoldenSuite().diff(expected: expected, actual: actual, kind: .field)
    if !report.isEmpty {
        let details = report.entries.prefix(8)
            .map { "\($0.path): expected=\($0.expected) actual=\($0.actual)" }
            .joined(separator: "; ")
        throw SmokeTestError.failed("Source pipeline advanced golden fixture diff: \(details)")
    }
}

func sourceSwitchGoldenSummary(input: JSONValue) throws -> JSONValue {
    guard let object = input.objectValue else {
        throw SmokeTestError.failed("Invalid source switch golden input")
    }

    let matcher = SourceSwitchMatcher()
    let chapterSets = try sourceSwitchChapterSets(from: object["chapterSets"]?.objectValue ?? [:])
    let request = try sourceSwitchRequest(from: object["request"]?.objectValue)
    let candidates = try sourceSwitchCandidates(
        from: object["candidates"]?.arrayValue ?? [],
        chapterSets: chapterSets
    )
    let ranked = matcher.rank(request: request, candidates: candidates)

    let path = temporaryDatabasePath()
    defer { removeTemporaryDatabase(path: path) }
    let repository = try CompatibilityRepository(queue: CompatibilityDatabase(path: path).openQueue())
    let shelfBook = try sourceSwitchShelfBook(from: object["repositoryBook"]?.objectValue)
    try repository.saveShelfBook(shelfBook)

    let chapterMatches = try (object["chapterCases"]?.arrayValue ?? []).map { value -> JSONValue in
        guard
            let matchObject = value.objectValue,
            let id = matchObject["id"]?.stringValue,
            let title = matchObject["title"]?.stringValue,
            let chaptersRef = matchObject["chaptersRef"]?.stringValue,
            let chapters = chapterSets[chaptersRef]
        else {
            throw SmokeTestError.failed("Invalid source switch chapter case")
        }
        return .object([
            "id": .string(id),
            "match": sourceSwitchChapterMatchGoldenSummary(
                matcher.matchChapter(title: title, in: chapters)
            )
        ])
    }

    let history = try sourceSwitchHistoryGoldenSummary(
        input: object["history"]?.objectValue ?? [:],
        repository: repository,
        book: shelfBook,
        ranked: ranked,
        chapterSets: chapterSets
    )
    let automatic = try sourceSwitchAutomaticGoldenSummary(
        input: object["automatic"]?.objectValue ?? [:],
        repository: repository,
        book: shelfBook,
        currentChapter: sourceSwitchChapter(
            from: object["automatic"]?.objectValue?["currentChapter"]?.objectValue,
            chapterSets: chapterSets
        )
    )

    return .object([
        "chapterMatches": .array(chapterMatches),
        "rankedCandidates": .array(ranked.map(sourceSwitchResultGoldenSummary)),
        "bestCandidateID": ranked.first.map { .string($0.candidate.sourceID) } ?? .null,
        "manualHistory": history,
        "automatic": automatic
    ])
}

func sourceSwitchRequest(from object: [String: JSONValue]?) throws -> SourceSwitchRequest {
    guard let object, let bookTitle = object["bookTitle"]?.stringValue else {
        throw SmokeTestError.failed("Invalid source switch request")
    }
    return SourceSwitchRequest(
        currentSourceID: object["currentSourceID"]?.stringValue,
        currentBookURL: object["currentBookURL"]?.stringValue,
        bookTitle: bookTitle,
        author: object["author"]?.stringValue,
        currentChapterTitle: object["currentChapterTitle"]?.stringValue,
        allowsCurrentSource: object["allowsCurrentSource"]?.boolValue ?? false
    )
}

func sourceSwitchChapterSets(from object: [String: JSONValue]) throws -> [String: [SourceChapter]] {
    try object.reduce(into: [String: [SourceChapter]]()) { result, item in
        guard let values = item.value.arrayValue else {
            throw SmokeTestError.failed("Invalid source switch chapter set")
        }
        result[item.key] = try sourceSwitchChapters(from: values)
    }
}

func sourceSwitchChapters(from values: [JSONValue]) throws -> [SourceChapter] {
    try values.enumerated().map { index, value in
        guard let object = value.objectValue, let title = object["title"]?.stringValue else {
            throw SmokeTestError.failed("Invalid source switch chapter")
        }
        return SourceChapter(
            title: title,
            url: object["url"]?.stringValue,
            order: object["order"]?.numberValue.map(Int.init) ?? index
        )
    }
}

func sourceSwitchChapter(
    from object: [String: JSONValue]?,
    chapterSets: [String: [SourceChapter]]
) throws -> SourceChapter? {
    guard let object else {
        return nil
    }
    if let chapters = object["chapters"]?.arrayValue {
        return try sourceSwitchChapters(from: chapters).first
    }
    guard
        let chaptersRef = object["chaptersRef"]?.stringValue,
        let chapters = chapterSets[chaptersRef]
    else {
        throw SmokeTestError.failed("Invalid source switch current chapter")
    }
    let index = Int(object["index"]?.numberValue ?? 0)
    guard chapters.indices.contains(index) else {
        throw SmokeTestError.failed("Source switch current chapter index is out of range")
    }
    return chapters[index]
}

func sourceSwitchCandidates(
    from values: [JSONValue],
    chapterSets: [String: [SourceChapter]]
) throws -> [SourceSwitchCandidate] {
    try values.map { value in
        guard
            let object = value.objectValue,
            let sourceID = object["sourceID"]?.stringValue,
            let bookName = object["bookName"]?.stringValue
        else {
            throw SmokeTestError.failed("Invalid source switch candidate")
        }
        let chapters: [SourceChapter]
        if let chaptersRef = object["chaptersRef"]?.stringValue {
            chapters = chapterSets[chaptersRef] ?? []
        } else {
            chapters = try sourceSwitchChapters(from: object["chapters"]?.arrayValue ?? [])
        }
        return SourceSwitchCandidate(
            sourceID: sourceID,
            sourceName: object["sourceName"]?.stringValue,
            sourceGroup: object["sourceGroup"]?.stringValue,
            sourceOrder: object["sourceOrder"]?.numberValue.map(Int.init) ?? 0,
            bookName: bookName,
            author: object["author"]?.stringValue,
            bookURL: object["bookURL"]?.stringValue,
            tocURL: object["tocURL"]?.stringValue ?? object["tocUrl"]?.stringValue,
            chapters: chapters
        )
    }
}

func sourceSwitchShelfBook(from object: [String: JSONValue]?) throws -> ShelfBook {
    guard let object, let id = object["id"]?.stringValue, let title = object["title"]?.stringValue else {
        throw SmokeTestError.failed("Invalid source switch shelf book")
    }
    return ShelfBook(
        id: id,
        title: title,
        author: object["author"]?.stringValue,
        sourceID: object["sourceID"]?.stringValue,
        sourceName: object["sourceName"]?.stringValue,
        bookURL: object["bookURL"]?.stringValue
    )
}

func sourceSwitchHistoryGoldenSummary(
    input: [String: JSONValue],
    repository: CompatibilityRepository,
    book: ShelfBook,
    ranked: [SourceSwitchResult],
    chapterSets: [String: [SourceChapter]]
) throws -> JSONValue {
    guard let targetSourceID = input["targetSourceID"]?.stringValue else {
        throw SmokeTestError.failed("Invalid source switch history input")
    }
    guard let result = ranked.first(where: { $0.candidate.sourceID == targetSourceID }) else {
        throw SmokeTestError.failed("Source switch history target is not ranked")
    }
    let currentChapter = try sourceSwitchChapter(
        from: input["currentChapter"]?.objectValue,
        chapterSets: chapterSets
    )
    let history = try repository.recordSourceSwitch(
        book: book,
        result: result,
        currentChapter: currentChapter,
        id: input["historyID"]?.stringValue ?? "source-switch-history",
        switchedAt: input["switchedAt"]?.stringValue ?? "2026-07-04T00:00:00Z"
    )
    let switchedBook = try repository.shelfBooks().first { $0.id == book.id }
    let storedHistory = try repository.sourceSwitchHistory(bookID: book.id)
    let rollbackPlan = try repository.rollbackSourceSwitch(history)
    let rolledBackBook = try repository.shelfBooks().first { $0.id == book.id }

    return .object([
        "history": sourceSwitchHistoryEntryGoldenSummary(history),
        "storedHistoryCount": .number(Double(storedHistory.count)),
        "bookAfterSwitch": sourceSwitchShelfBookGoldenSummary(switchedBook),
        "rollbackPlan": sourceSwitchRollbackGoldenSummary(rollbackPlan),
        "bookAfterRollback": sourceSwitchShelfBookGoldenSummary(rolledBackBook)
    ])
}

func sourceSwitchAutomaticGoldenSummary(
    input: [String: JSONValue],
    repository: CompatibilityRepository,
    book: ShelfBook,
    currentChapter: SourceChapter?
) throws -> JSONValue {
    let sources = try bookSourceEnvelopes(
        from: input["sources"]?.arrayValue ?? [],
        context: "source switch automatic"
    )
    let responses = try sourceResponses(
        from: input["mockResponses"]?.objectValue ?? [:],
        context: "source switch automatic"
    )
    let request = try sourceSwitchRequest(from: input["request"]?.objectValue)
    var coordinator = SourceSwitchCoordinator(pipeline: SourcePipeline(transport: MockSourceTransport(responses: responses)))
    let batch = coordinator.candidates(
        sources: sources,
        request: request,
        options: sourceSwitchCoordinatorOptions(from: input["options"]?.objectValue ?? [:])
    )
    let confirmation = try sourceSwitchConfirmationGoldenSummary(
        input: input["confirmation"]?.objectValue ?? [:],
        repository: repository,
        book: book,
        batch: batch,
        currentChapter: currentChapter
    )

    return .object([
        "searchSkippedSourceIDs": .array(batch.search.skippedSourceIDs.map(JSONValue.string)),
        "rankedResults": .array(batch.rankedResults.map(sourceSwitchResultGoldenSummary)),
        "candidateFailures": .array(batch.candidateFailures.map(sourceFailureGoldenSummary)),
        "capturedRequests": .array(coordinator.pipeline.transport.capturedRequests.map(sourceRequestGoldenSummary)),
        "confirmation": confirmation
    ])
}

func sourceSwitchCoordinatorOptions(from object: [String: JSONValue]) -> SourceSwitchCoordinatorOptions {
    SourceSwitchCoordinatorOptions(
        searchOptions: sourceSearchOptions(from: object["searchOptions"]?.objectValue ?? [:]),
        maxSearchHits: Int(object["maxSearchHits"]?.numberValue ?? 20),
        maxTOCPages: Int(object["maxTOCPages"]?.numberValue ?? 5),
        loadsBookInfoWhenAvailable: object["loadsBookInfoWhenAvailable"]?.boolValue ?? true,
        loadsTOCWhenAvailable: object["loadsTOCWhenAvailable"]?.boolValue ?? true,
        loadsChapterWordCountWhenAvailable: object["loadsChapterWordCountWhenAvailable"]?.boolValue ?? false,
        filtersSearchResultsByBookIdentity: object["filtersSearchResultsByBookIdentity"]?.boolValue ?? true,
        checksAuthorInSearchResults: object["checksAuthorInSearchResults"]?.boolValue ?? false
    )
}

func sourceSwitchConfirmationGoldenSummary(
    input: [String: JSONValue],
    repository: CompatibilityRepository,
    book: ShelfBook,
    batch: SourceSwitchBatchResult,
    currentChapter: SourceChapter?
) throws -> JSONValue {
    try MainActor.assumeIsolated { () throws -> JSONValue in
        let viewModel = SourceSwitchConfirmationViewModel(
            repository: repository,
            book: book,
            batch: batch,
            currentChapter: currentChapter
        )
        _ = SourceSwitchConfirmationView(viewModel: viewModel)
        let selectedBeforeConfirm = viewModel.selectedCandidateID
        let history = try viewModel.confirmSelected(
            historyID: input["historyID"]?.stringValue ?? "source-switch-confirmation",
            switchedAt: input["switchedAt"]?.stringValue ?? "2026-07-04T00:00:00Z"
        )
        let bookAfterConfirm = try repository.shelfBooks().first { $0.id == book.id }
        let rollback = try viewModel.rollbackLastSwitch()
        let bookAfterRollback = try repository.shelfBooks().first { $0.id == book.id }
        return .object([
            "selectedCandidateID": selectedBeforeConfirm.map(JSONValue.string) ?? .null,
            "candidates": .array(viewModel.candidates.map(sourceSwitchCandidateRowGoldenSummary)),
            "candidateFailures": .array(viewModel.candidateFailures.map(sourceFailureGoldenSummary)),
            "confirmedHistory": sourceSwitchHistoryEntryGoldenSummary(history),
            "bookAfterConfirm": sourceSwitchShelfBookGoldenSummary(bookAfterConfirm),
            "rollbackPlan": sourceSwitchRollbackGoldenSummary(rollback),
            "bookAfterRollback": sourceSwitchShelfBookGoldenSummary(bookAfterRollback)
        ])
    }
}

func sourceSwitchResultGoldenSummary(_ result: SourceSwitchResult) -> JSONValue {
    .object([
        "sourceID": .string(result.candidate.sourceID),
        "sourceName": result.candidate.sourceName.map(JSONValue.string) ?? .null,
        "sourceGroup": result.candidate.sourceGroup.map(JSONValue.string) ?? .null,
        "sourceOrder": .number(Double(result.candidate.sourceOrder)),
        "bookName": .string(result.candidate.bookName),
        "author": result.candidate.author.map(JSONValue.string) ?? .null,
        "bookURL": result.candidate.bookURL.map(JSONValue.string) ?? .null,
        "chapterCount": .number(Double(result.candidate.chapters.count)),
        "matchedChapter": sourceSwitchChapterMatchGoldenSummary(result.chapterMatch),
        "bookTitleScore": .number(result.bookTitleScore),
        "authorScore": .number(result.authorScore),
        "totalScore": .number(result.totalScore)
    ])
}

func sourceSwitchChapterMatchGoldenSummary(_ match: SourceChapterMatch) -> JSONValue {
    .object([
        "requestedTitle": match.requestedTitle.map(JSONValue.string) ?? .null,
        "matchedTitle": match.matchedChapter.map { .string($0.title) } ?? .null,
        "matchedURL": match.matchedChapter?.url.map(JSONValue.string) ?? .null,
        "score": .number(match.score),
        "kind": .string(match.kind.rawValue)
    ])
}

func sourceSwitchHistoryEntryGoldenSummary(_ history: SourceSwitchHistoryEntry) -> JSONValue {
    .object([
        "id": .string(history.id),
        "bookID": .string(history.bookID),
        "bookTitle": .string(history.bookTitle),
        "author": history.author.map(JSONValue.string) ?? .null,
        "from": sourceSwitchPointerGoldenSummary(history.from),
        "to": sourceSwitchPointerGoldenSummary(history.to),
        "matchedChapterKind": .string(history.matchedChapterKind.rawValue),
        "score": .number(history.score),
        "switchedAt": .string(history.switchedAt)
    ])
}

func sourceSwitchPointerGoldenSummary(_ pointer: SourceSwitchPointer) -> JSONValue {
    .object([
        "sourceID": pointer.sourceID.map(JSONValue.string) ?? .null,
        "sourceName": pointer.sourceName.map(JSONValue.string) ?? .null,
        "bookURL": pointer.bookURL.map(JSONValue.string) ?? .null,
        "chapterTitle": pointer.chapterTitle.map(JSONValue.string) ?? .null,
        "chapterURL": pointer.chapterURL.map(JSONValue.string) ?? .null,
        "chapterIndex": pointer.chapterIndex.map { .number(Double($0)) } ?? .null
    ])
}

func sourceSwitchRollbackGoldenSummary(_ plan: SourceSwitchRollbackPlan) -> JSONValue {
    .object([
        "historyID": .string(plan.historyID),
        "bookID": .string(plan.bookID),
        "restored": sourceSwitchPointerGoldenSummary(plan.restored)
    ])
}

func sourceSwitchShelfBookGoldenSummary(_ book: ShelfBook?) -> JSONValue {
    guard let book else {
        return .null
    }
    return .object([
        "id": .string(book.id),
        "title": .string(book.title),
        "author": book.author.map(JSONValue.string) ?? .null,
        "sourceID": book.sourceID.map(JSONValue.string) ?? .null,
        "sourceName": book.sourceName.map(JSONValue.string) ?? .null,
        "bookURL": book.bookURL.map(JSONValue.string) ?? .null
    ])
}

func sourceSwitchCandidateRowGoldenSummary(_ row: SourceSwitchCandidateRowState) -> JSONValue {
    .object([
        "id": .string(row.id),
        "sourceID": .string(row.sourceID),
        "sourceName": .string(row.sourceName),
        "sourceGroup": row.sourceGroup.map(JSONValue.string) ?? .null,
        "sourceOrder": .number(Double(row.sourceOrder)),
        "bookName": .string(row.bookName),
        "author": row.author.map(JSONValue.string) ?? .null,
        "bookURL": row.bookURL.map(JSONValue.string) ?? .null,
        "latestChapterTitle": row.latestChapterTitle.map(JSONValue.string) ?? .null,
        "matchedChapterTitle": row.matchedChapterTitle.map(JSONValue.string) ?? .null,
        "matchedChapterKind": .string(row.matchedChapterKind.rawValue),
        "chapterWordCountText": row.chapterWordCountText.map(JSONValue.string) ?? .null,
        "chapterWordCount": row.chapterWordCount.map { .number(Double($0)) } ?? .null,
        "wordCountElapsedMilliseconds": row.wordCountElapsedMilliseconds.map { .number(Double($0)) } ?? .null,
        "userScore": .number(Double(row.userScore)),
        "sourceScore": .number(Double(row.sourceScore)),
        "score": .number(row.score)
    ])
}

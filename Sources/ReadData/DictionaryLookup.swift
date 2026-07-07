import Foundation
import ReadCompatibility
import ReadSourceEngine

public enum DictionaryLookupError: Error, Equatable, Sendable {
    case missingURLRule
}

public struct DictionaryLookupResult: Codable, Equatable, Sendable {
    public var ruleID: String
    public var ruleName: String?
    public var word: String
    public var values: [String]

    public init(
        ruleID: String,
        ruleName: String?,
        word: String,
        values: [String]
    ) {
        self.ruleID = ruleID
        self.ruleName = ruleName
        self.word = word
        self.values = values
    }

    public var firstValue: String? {
        values.first
    }
}

public struct DictionaryLookupFailure: Codable, Equatable, Identifiable, Sendable {
    public var id: String { ruleID }
    public var ruleID: String
    public var ruleName: String?
    public var message: String
    public var statusCode: Int?

    public init(
        ruleID: String,
        ruleName: String?,
        message: String,
        statusCode: Int? = nil
    ) {
        self.ruleID = ruleID
        self.ruleName = ruleName
        self.message = message
        self.statusCode = statusCode
    }
}

public struct DictionaryLookupBatchResult: Codable, Equatable, Sendable {
    public var word: String
    public var results: [DictionaryLookupResult]
    public var failures: [DictionaryLookupFailure]

    public init(
        word: String,
        results: [DictionaryLookupResult] = [],
        failures: [DictionaryLookupFailure] = []
    ) {
        self.word = word
        self.results = results
        self.failures = failures
    }
}

public struct DictionaryLookupRequestBuilder: Sendable {
    private let sourceRequestBuilder = SourceRequestBuilder()

    public init() {}

    public func request(
        rule: DictionaryRuleEnvelope,
        word: String,
        page: Int = 1
    ) throws -> SourceRequest {
        guard let urlRule = rule.urlRule else {
            throw DictionaryLookupError.missingURLRule
        }

        var raw: [String: JSONValue] = [
            "bookSourceName": .string(rule.name ?? rule.id),
            "bookSourceUrl": .string(rule.id),
            "searchUrl": .string(urlRule),
            "searchMethod": .string(rule.requestMethod),
            "charset": .string(rule.charset)
        ]
        if let requestBody = rule.requestBody {
            raw["searchBody"] = .string(requestBody)
        }
        if let headerValue = rule.headerValue {
            raw["header"] = headerValue
        }

        return try sourceRequestBuilder.searchRequest(
            source: BookSourceEnvelope(raw: raw),
            keyword: word,
            page: page
        )
    }
}

public struct DictionaryLookupRunner<Transport: SourceTransport>: Sendable {
    public var transport: Transport
    public var requestBuilder: DictionaryLookupRequestBuilder
    public var renderer: DictionaryLookupResultRenderer

    public init(
        transport: Transport,
        requestBuilder: DictionaryLookupRequestBuilder = DictionaryLookupRequestBuilder(),
        renderer: DictionaryLookupResultRenderer = DictionaryLookupResultRenderer()
    ) {
        self.transport = transport
        self.requestBuilder = requestBuilder
        self.renderer = renderer
    }

    public mutating func lookup(
        word: String,
        rules: [DictionaryRuleEnvelope]
    ) -> DictionaryLookupBatchResult {
        var results = [DictionaryLookupResult]()
        var failures = [DictionaryLookupFailure]()

        for rule in rules {
            if Task.isCancelled {
                break
            }
            do {
                let request = try requestBuilder.request(rule: rule, word: word)
                let response = try transport.send(request)
                guard (200..<300).contains(response.statusCode) else {
                    failures.append(DictionaryLookupFailure(
                        ruleID: rule.id,
                        ruleName: rule.name,
                        message: "HTTP \(response.statusCode)",
                        statusCode: response.statusCode
                    ))
                    continue
                }
                let data = SourceCharset.utf8Data(from: response.body, charset: response.charset)
                let result = try renderer.result(rule: rule, word: word, responseData: data)
                if !result.values.isEmpty {
                    results.append(result)
                }
            } catch {
                failures.append(DictionaryLookupFailure(
                    ruleID: rule.id,
                    ruleName: rule.name,
                    message: error.localizedDescription
                ))
            }
        }

        return DictionaryLookupBatchResult(
            word: word,
            results: results,
            failures: failures
        )
    }
}

public struct DictionaryLookupResultRenderer: Sendable {
    private let evaluator = RuleEvaluator()

    public init() {}

    public func result(
        rule: DictionaryRuleEnvelope,
        word: String,
        response: JSONValue
    ) throws -> DictionaryLookupResult {
        let context = RuleContext(variables: [
            "key": word,
            "keyword": word,
            "query": word,
            "text": word,
            "word": word
        ])
        let values: [String]
        if let showRule = rule.showRule, !showRule.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            values = try evaluator.strings(in: response, rule: showRule, context: context)
        } else if let text = response.textValue, !text.isEmpty {
            values = [text]
        } else {
            values = []
        }

        return DictionaryLookupResult(
            ruleID: rule.id,
            ruleName: rule.name,
            word: word,
            values: values
        )
    }

    public func result(
        rule: DictionaryRuleEnvelope,
        word: String,
        responseData: Data
    ) throws -> DictionaryLookupResult {
        let response = (try? RoundTrip.decodeValue(responseData))
            ?? .string(String(data: responseData, encoding: .utf8) ?? "")
        return try result(rule: rule, word: word, response: response)
    }
}

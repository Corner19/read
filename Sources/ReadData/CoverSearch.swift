import Foundation
import ReadCompatibility
import ReadSourceEngine

public enum CoverSearchError: Error, Equatable, Sendable {
    case missingSearchURL
}

public struct CoverSearchResult: Codable, Equatable, Sendable {
    public var ruleID: String
    public var bookName: String
    public var author: String?
    public var coverURLs: [String]

    public init(
        ruleID: String,
        bookName: String,
        author: String?,
        coverURLs: [String]
    ) {
        self.ruleID = ruleID
        self.bookName = bookName
        self.author = author
        self.coverURLs = coverURLs
    }

    public var firstCoverURL: String? {
        coverURLs.first
    }
}

public struct CoverSearchRequestBuilder: Sendable {
    private let sourceRequestBuilder = SourceRequestBuilder()

    public init() {}

    public func request(
        rule: CoverRuleEnvelope,
        bookName: String,
        author: String? = nil,
        page: Int = 1
    ) throws -> SourceRequest {
        guard let searchURL = rule.searchURL else {
            throw CoverSearchError.missingSearchURL
        }
        return sourceRequestBuilder.templateRequest(
            rawURLTemplate: searchURL,
            method: rule.requestMethod,
            body: rule.requestBody,
            header: rule.headerValue,
            charset: rule.charset,
            variables: variables(bookName: bookName, author: author),
            page: page
        )
    }

    private func variables(bookName: String, author: String?) -> [String: String] {
        var variables = [
            "book": bookName,
            "bookName": bookName,
            "key": bookName,
            "keyword": bookName,
            "name": bookName,
            "query": bookName,
            "text": bookName,
            "title": bookName
        ]
        if let author {
            variables["author"] = author
            variables["bookAuthor"] = author
        }
        return variables
    }
}

public struct CoverSearchResultRenderer: Sendable {
    private let evaluator = RuleEvaluator()

    public init() {}

    public func result(
        rule: CoverRuleEnvelope,
        bookName: String,
        author: String? = nil,
        response: JSONValue
    ) throws -> CoverSearchResult {
        let values: [String]
        if let coverRule = rule.coverRule, !coverRule.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            values = try evaluator.strings(
                in: response,
                rule: coverRule,
                context: RuleContext(variables: [
                    "author": author ?? "",
                    "book": bookName,
                    "bookAuthor": author ?? "",
                    "bookName": bookName,
                    "key": bookName,
                    "keyword": bookName,
                    "name": bookName,
                    "query": bookName,
                    "text": bookName,
                    "title": bookName
                ])
            )
        } else if let text = response.textValue, !text.isEmpty {
            values = [text]
        } else {
            values = []
        }

        return CoverSearchResult(
            ruleID: rule.id,
            bookName: bookName,
            author: author,
            coverURLs: values
        )
    }

    public func result(
        rule: CoverRuleEnvelope,
        bookName: String,
        author: String? = nil,
        responseData: Data
    ) throws -> CoverSearchResult {
        let response = (try? RoundTrip.decodeValue(responseData))
            ?? .string(String(data: responseData, encoding: .utf8) ?? "")
        return try result(rule: rule, bookName: bookName, author: author, response: response)
    }
}

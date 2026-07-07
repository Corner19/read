import Foundation
import ReadCompatibility

public struct SourceRequestGoldenRunner: Sendable {
    private let builder = SourceRequestBuilder()

    public init() {}

    public func run(fixture: GoldenFixture) -> DiffReport {
        guard
            fixture.kind == .source,
            let input = fixture.input.objectValue,
            let expected = fixture.androidExpected.objectValue
        else {
            return DiffReport(entries: [
                DiffEntry(kind: .request, path: "$", expected: "source request fixture", actual: "invalid fixture")
            ])
        }

        do {
            let request = try renderedRequest(input: input)
            return diff(expected: expected, actual: request)
        } catch {
            return DiffReport(entries: [
                DiffEntry(kind: .request, path: "$.error", expected: "no error", actual: String(describing: error))
            ])
        }
    }

    public func diff(expected: [String: JSONValue], actual: SourceRequest) -> DiffReport {
        var report = DiffReport()
        compare(expected["method"]?.textValue, actual.method, path: "$.method", report: &report)
        compare(expected["url"]?.textValue, actual.url, path: "$.url", report: &report)
        compare(expected["body"]?.textValue, actual.body ?? "", path: "$.body", report: &report)
        if expected["charset"] != nil {
            compare(expected["charset"]?.textValue, actual.charset, path: "$.charset", report: &report)
        }
        if expected["bodyJs"] != nil || expected["bodyJavaScript"] != nil {
            compare(
                expected["bodyJs"]?.textValue ?? expected["bodyJavaScript"]?.textValue,
                actual.bodyJavaScript ?? "",
                path: "$.bodyJs",
                report: &report
            )
        }

        let expectedHeaders = expected["headers"]?.objectValue ?? [:]
        for key in expectedHeaders.keys.sorted() {
            compare(expectedHeaders[key]?.textValue, actual.headers[key] ?? "", path: "$.headers.\(key)", report: &report)
        }
        for key in actual.headers.keys.sorted() where expectedHeaders[key] == nil {
            report.append(kind: .request, path: "$.headers.\(key)", expected: "", actual: actual.headers[key] ?? "")
        }
        return report
    }

    private func renderedRequest(input: [String: JSONValue]) throws -> SourceRequest {
        guard let sourceObject = input["source"]?.objectValue else {
            throw SourceRuleError.missingRule("source request fixture source")
        }
        let source = BookSourceEnvelope(raw: sourceObject)
        let purpose = SourceRequestPurpose(rawValue: input["purpose"]?.stringValue ?? "") ?? .search
        let page = Int(input["page"]?.numberValue ?? 1)

        switch purpose {
        case .search:
            return try builder.searchRequest(
                source: source,
                keyword: input["keyword"]?.textValue ?? "",
                page: page
            )
        case .explore:
            return try builder.exploreRequest(
                source: source,
                explore: input["explore"]?.textValue ?? "",
                page: page
            )
        case .bookInfo:
            return try builder.bookInfoRequest(
                source: source,
                bookURL: input["bookURL"]?.textValue ?? input["bookUrl"]?.textValue ?? "",
                page: page
            )
        case .toc:
            return try builder.tocRequest(
                source: source,
                bookURL: input["bookURL"]?.textValue ?? input["bookUrl"]?.textValue ?? "",
                tocURL: input["tocURL"]?.textValue ?? input["tocUrl"]?.textValue,
                page: page
            )
        case .content:
            return try builder.contentRequest(
                source: source,
                chapterURL: input["chapterURL"]?.textValue ?? input["chapterUrl"]?.textValue ?? "",
                page: page
            )
        case .ajax:
            return try builder.ajaxRequest(
                source: source,
                rawURLTemplate: input["url"]?.textValue ?? input["rawURLTemplate"]?.textValue ?? "",
                context: RuleContext(page: page)
            )
        }
    }

    private func compare(_ expected: String?, _ actual: String, path: String, report: inout DiffReport) {
        guard let expected, expected != actual else {
            return
        }
        report.append(kind: .request, path: path, expected: expected, actual: actual)
    }
}

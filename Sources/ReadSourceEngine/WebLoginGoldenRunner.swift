import Foundation
import ReadCompatibility

public struct WebLoginGoldenRunner: Sendable {
    public init() {}

    public func run(fixture: GoldenFixture) -> DiffReport {
        guard
            fixture.kind == .web,
            let input = fixture.input.objectValue
        else {
            return DiffReport(entries: [
                DiffEntry(kind: .field, path: "$", expected: "web login fixture", actual: "invalid fixture")
            ])
        }

        guard let actual = output(from: input) else {
            return DiffReport(entries: [
                DiffEntry(kind: .field, path: "$", expected: "valid web login fixture", actual: "invalid fixture")
            ])
        }
        return CompatibilityGoldenSuite().diff(expected: fixture.androidExpected, actual: actual, kind: .field)
    }

    public func output(from input: [String: JSONValue]) -> JSONValue? {
        guard
            let sourceID = input["sourceID"]?.stringValue,
            let loginURLText = input["loginURL"]?.stringValue,
            let loginURL = URL(string: loginURLText)
        else {
            return nil
        }

        let policy = completionPolicy(from: input["completionPolicy"]?.objectValue ?? [:])
        let initialCookieNames = input["initialCookieNames"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let webCookieNames = input["webCookieNames"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let currentURL = input["currentURL"]?.stringValue.flatMap(URL.init(string:))
        let bridge = WebLoginCookieBridge()
        var store = SourceCookieStore()
        for name in initialCookieNames {
            store.setCookie(name: name, value: "synthetic-\(name)", sourceID: sourceID)
        }

        let initialCookies = bridge.httpCookies(from: store, sourceID: sourceID, loginURL: loginURL)
        var trace = SourceTrace()
        trace.recordRequest(
            SourceRequest(
                method: "GET",
                url: loginURL.absoluteString,
                headers: initialCookies.isEmpty ? [:] : ["Cookie": bridge.cookieHeader(from: initialCookies)]
            ),
            sourceID: sourceID
        )

        let webCookies = webCookieNames.compactMap { name in
            HTTPCookie(properties: [
                .name: name,
                .value: "synthetic-\(name)",
                .domain: loginURL.host ?? "example.invalid",
                .path: "/",
                .secure: loginURL.scheme == "https" ? "TRUE" : "FALSE"
            ])
        }
        let completion = policy.evaluate(currentURL: currentURL, cookies: webCookies)
        let mergedStore = bridge.cookieStore(merging: webCookies, into: store, sourceID: sourceID)
        trace.recordResponse(SourceResponse(
            statusCode: 0,
            headers: ["Web-Cookie-Count": String(webCookies.count)],
            body: Data(),
            charset: "utf-8"
        ), sourceID: sourceID)
        trace.recordParse(sourceID: sourceID, message: "webLogin:\(completion.status.rawValue):\(completion.reason)")

        return .object([
            "completion": .object([
                "status": .string(completion.status.rawValue),
                "reason": .string(completion.reason)
            ]),
            "initialCookieCount": .number(Double(initialCookies.count)),
            "mergedCookieNames": .array(mergedStore.cookies(for: sourceID).keys.sorted().map { .string($0) }),
            "trace": traceValue(trace)
        ])
    }

    private func completionPolicy(from object: [String: JSONValue]) -> WebLoginCompletionPolicy {
        WebLoginCompletionPolicy(
            successURLContains: stringArray(object["successURLContains"]),
            failureURLContains: stringArray(object["failureURLContains"]),
            requiredCookieNames: stringArray(object["requiredCookieNames"])
        )
    }

    private func stringArray(_ value: JSONValue?) -> [String] {
        value?.arrayValue?.compactMap(\.stringValue) ?? []
    }

    private func traceValue(_ trace: SourceTrace) -> JSONValue {
        .array(SourceTraceFormatter().rows(from: trace).map { row in
            var object: [String: JSONValue] = [
                "phase": .string(row.phase.rawValue),
                "title": .string(row.title),
                "detail": .string(row.detail),
                "isError": .bool(row.isError)
            ]
            if !row.headers.isEmpty {
                object["headers"] = .object(row.headers.mapValues { .string($0) })
            }
            if let bodyByteCount = row.bodyByteCount {
                object["bodyByteCount"] = .number(Double(bodyByteCount))
            }
            return .object(object)
        })
    }
}

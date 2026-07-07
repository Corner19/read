import Foundation

#if canImport(WebKit)
import WebKit
#endif

public struct WebLoginRequest: Equatable, Sendable {
    public var sourceID: String
    public var loginURL: URL
    public var completionPolicy: WebLoginCompletionPolicy

    public init(
        sourceID: String,
        loginURL: URL,
        completionPolicy: WebLoginCompletionPolicy = WebLoginCompletionPolicy()
    ) {
        self.sourceID = sourceID
        self.loginURL = loginURL
        self.completionPolicy = completionPolicy
    }
}

public enum WebLoginCompletionStatus: String, Codable, Equatable, Sendable {
    case pending
    case completed
    case failed
    case manuallyCompleted
}

public struct WebLoginCompletionState: Codable, Equatable, Sendable {
    public var status: WebLoginCompletionStatus
    public var reason: String

    public init(status: WebLoginCompletionStatus = .pending, reason: String = "waiting") {
        self.status = status
        self.reason = reason
    }
}

public struct WebLoginCompletionPolicy: Codable, Equatable, Sendable {
    public var successURLContains: [String]
    public var failureURLContains: [String]
    public var requiredCookieNames: [String]

    public init(
        successURLContains: [String] = [],
        failureURLContains: [String] = [],
        requiredCookieNames: [String] = []
    ) {
        self.successURLContains = successURLContains
        self.failureURLContains = failureURLContains
        self.requiredCookieNames = requiredCookieNames
    }

    public func evaluate(currentURL: URL?, cookies: [HTTPCookie]) -> WebLoginCompletionState {
        let urlText = currentURL?.absoluteString ?? ""
        if let matchedFailure = failureURLContains.first(where: { !urlText.isEmpty && urlText.contains($0) }) {
            return WebLoginCompletionState(status: .failed, reason: "url:\(matchedFailure)")
        }

        let hasURLRule = !successURLContains.isEmpty
        let urlMatched = successURLContains.contains { !urlText.isEmpty && urlText.contains($0) }
        let cookieNames = Set(cookies.map(\.name))
        let hasCookieRule = !requiredCookieNames.isEmpty
        let cookiesMatched = requiredCookieNames.allSatisfy { cookieNames.contains($0) }

        guard hasURLRule || hasCookieRule else {
            return WebLoginCompletionState()
        }
        guard (!hasURLRule || urlMatched), (!hasCookieRule || cookiesMatched) else {
            return WebLoginCompletionState()
        }

        if hasURLRule && hasCookieRule {
            return WebLoginCompletionState(status: .completed, reason: "url+cookies")
        }
        if hasURLRule {
            return WebLoginCompletionState(status: .completed, reason: "url")
        }
        return WebLoginCompletionState(status: .completed, reason: "cookies")
    }
}

public struct WebLoginCookieBridge: Sendable {
    public init() {}

    public func httpCookies(
        from store: SourceCookieStore,
        sourceID: String,
        loginURL: URL
    ) -> [HTTPCookie] {
        let host = loginURL.host ?? ""
        guard !host.isEmpty else {
            return []
        }

        return store.cookies(for: sourceID).compactMap { name, value in
            HTTPCookie(properties: [
                .name: name,
                .value: value,
                .domain: host,
                .path: "/",
                .secure: loginURL.scheme == "https" ? "TRUE" : "FALSE"
            ])
        }
    }

    public func cookieStore(
        merging cookies: [HTTPCookie],
        into store: SourceCookieStore,
        sourceID: String
    ) -> SourceCookieStore {
        var store = store
        for cookie in cookies where !cookie.name.isEmpty {
            store.setCookie(name: cookie.name, value: cookie.value, sourceID: sourceID)
        }
        return store
    }

    public func cookieHeader(from cookies: [HTTPCookie]) -> String {
        cookies
            .sorted { $0.name < $1.name }
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")
    }
}

#if canImport(WebKit)
@MainActor
public enum WKCookieBridge {
    public static func setCookies(
        _ cookies: [HTTPCookie],
        in dataStore: WKWebsiteDataStore
    ) async {
        for cookie in cookies {
            await withCheckedContinuation { continuation in
                dataStore.httpCookieStore.setCookie(cookie) {
                    continuation.resume()
                }
            }
        }
    }

    public static func allCookies(in dataStore: WKWebsiteDataStore) async -> [HTTPCookie] {
        await withCheckedContinuation { continuation in
            dataStore.httpCookieStore.getAllCookies { cookies in
                continuation.resume(returning: cookies)
            }
        }
    }
}
#endif

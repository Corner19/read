#if canImport(WebKit)
import Foundation
import ReadSourceEngine
import SwiftUI
import WebKit

@MainActor
public final class WebLoginViewModel: ObservableObject {
    @Published public private(set) var cookieStore: SourceCookieStore
    @Published public private(set) var completionState: WebLoginCompletionState
    @Published public private(set) var trace: SourceTrace

    public let request: WebLoginRequest
    private let bridge: WebLoginCookieBridge

    public init(
        request: WebLoginRequest,
        cookieStore: SourceCookieStore = SourceCookieStore(),
        bridge: WebLoginCookieBridge = WebLoginCookieBridge()
    ) {
        self.request = request
        self.cookieStore = cookieStore
        self.completionState = request.completionPolicy.evaluate(currentURL: nil, cookies: [])
        self.trace = SourceTrace()
        self.bridge = bridge
        recordInitialRequest()
    }

    public var initialCookies: [HTTPCookie] {
        bridge.httpCookies(
            from: cookieStore,
            sourceID: request.sourceID,
            loginURL: request.loginURL
        )
    }

    public func mergeWebCookies(_ cookies: [HTTPCookie]) {
        cookieStore = bridge.cookieStore(
            merging: cookies,
            into: cookieStore,
            sourceID: request.sourceID
        )
    }

    public func navigationFinished(url: URL?, cookies: [HTTPCookie]) {
        mergeWebCookies(cookies)
        completionState = request.completionPolicy.evaluate(currentURL: url, cookies: cookies)
        recordNavigationFinished(url: url, cookies: cookies)
    }

    public func navigationFailed(url: URL?, error: Error) {
        let nsError = error as NSError
        completionState = WebLoginCompletionState(
            status: .failed,
            reason: "navigation:\(nsError.domain)#\(nsError.code)"
        )
        trace.recordError(
            sourceID: request.sourceID,
            message: "webLoginNavigationFailed:\(nsError.domain)#\(nsError.code)",
            statusCode: nil
        )
    }

    public func completeManually() {
        completionState = WebLoginCompletionState(status: .manuallyCompleted, reason: "manual")
        trace.recordParse(sourceID: request.sourceID, message: "webLoginManualCompletion")
    }

    private func recordInitialRequest() {
        trace.recordRequest(
            SourceRequest(
                method: "GET",
                url: request.loginURL.absoluteString,
                headers: initialCookies.isEmpty
                    ? [:]
                    : ["Cookie": bridge.cookieHeader(from: initialCookies)]
            ),
            sourceID: request.sourceID
        )
    }

    private func recordNavigationFinished(url: URL?, cookies: [HTTPCookie]) {
        trace.recordResponse(SourceResponse(
            statusCode: 0,
            headers: ["Web-Cookie-Count": String(cookies.count)],
            body: Data(),
            charset: "utf-8"
        ), sourceID: request.sourceID)
        trace.recordParse(
            sourceID: request.sourceID,
            message: "webLogin:\(completionState.status.rawValue):\(completionState.reason)"
        )
        if completionState.status == .failed {
            trace.recordError(
                sourceID: request.sourceID,
                message: "webLoginFailed:\(completionState.reason)"
            )
        }
    }
}

public struct WebLoginView: View {
    @ObservedObject private var viewModel: WebLoginViewModel

    public init(viewModel: WebLoginViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        WebLoginWebView(
            request: viewModel.request,
            initialCookies: viewModel.initialCookies,
            onNavigationFinished: viewModel.navigationFinished(url:cookies:),
            onNavigationFailed: viewModel.navigationFailed(url:error:)
        )
        .navigationTitle("登录")
        .toolbar {
            Button(action: viewModel.completeManually) {
                Image(systemName: "checkmark.circle")
            }
            .accessibilityLabel("完成登录")
        }
    }
}

#if os(iOS)
private struct WebLoginWebView: UIViewRepresentable {
    var request: WebLoginRequest
    var initialCookies: [HTTPCookie]
    var onNavigationFinished: (URL?, [HTTPCookie]) -> Void
    var onNavigationFailed: (URL?, Error) -> Void

    func makeCoordinator() -> WebLoginCoordinator {
        WebLoginCoordinator(
            onNavigationFinished: onNavigationFinished,
            onNavigationFailed: onNavigationFailed
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        makeWebView(coordinator: context.coordinator)
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    private func makeWebView(coordinator: WebLoginCoordinator) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        webView.navigationDelegate = coordinator
        Task { @MainActor in
            await WKCookieBridge.setCookies(initialCookies, in: webView.configuration.websiteDataStore)
            webView.load(URLRequest(url: request.loginURL))
        }
        return webView
    }
}
#elseif os(macOS)
private struct WebLoginWebView: NSViewRepresentable {
    var request: WebLoginRequest
    var initialCookies: [HTTPCookie]
    var onNavigationFinished: (URL?, [HTTPCookie]) -> Void
    var onNavigationFailed: (URL?, Error) -> Void

    func makeCoordinator() -> WebLoginCoordinator {
        WebLoginCoordinator(
            onNavigationFinished: onNavigationFinished,
            onNavigationFailed: onNavigationFailed
        )
    }

    func makeNSView(context: Context) -> WKWebView {
        makeWebView(coordinator: context.coordinator)
    }

    func updateNSView(_ webView: WKWebView, context: Context) {}

    private func makeWebView(coordinator: WebLoginCoordinator) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        webView.navigationDelegate = coordinator
        Task { @MainActor in
            await WKCookieBridge.setCookies(initialCookies, in: webView.configuration.websiteDataStore)
            webView.load(URLRequest(url: request.loginURL))
        }
        return webView
    }
}
#endif

private final class WebLoginCoordinator: NSObject, WKNavigationDelegate {
    private let onNavigationFinished: (URL?, [HTTPCookie]) -> Void
    private let onNavigationFailed: (URL?, Error) -> Void

    init(
        onNavigationFinished: @escaping (URL?, [HTTPCookie]) -> Void,
        onNavigationFailed: @escaping (URL?, Error) -> Void
    ) {
        self.onNavigationFinished = onNavigationFinished
        self.onNavigationFailed = onNavigationFailed
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
            let url = webView.url
            DispatchQueue.main.async {
                self.onNavigationFinished(url, cookies)
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        DispatchQueue.main.async {
            self.onNavigationFailed(webView.url, error)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        DispatchQueue.main.async {
            self.onNavigationFailed(webView.url, error)
        }
    }
}

#endif

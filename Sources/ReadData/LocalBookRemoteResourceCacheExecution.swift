import Foundation
import ReadSourceEngine

public struct LocalBookRemoteResourceFetchResult: Codable, Equatable, Sendable {
    public var contentType: String?
    public var data: Data

    public init(contentType: String? = nil, data: Data) {
        self.contentType = contentType
        self.data = data
    }
}

public protocol LocalBookRemoteResourceFetching: Sendable {
    func fetch(_ resource: LocalBookRemoteResource) throws -> LocalBookRemoteResourceFetchResult
}

public struct LocalBookRemoteResourceRetryPolicy: Codable, Equatable, Sendable {
    public var maxAttempts: Int
    public var retryDelay: TimeInterval
    public var retryStatusCodes: Set<Int>
    public var retryTransportErrors: Bool

    public init(
        maxAttempts: Int = 1,
        retryDelay: TimeInterval = 0.25,
        retryStatusCodes: Set<Int> = LocalBookRemoteResourceRetryPolicy.defaultRetryStatusCodes,
        retryTransportErrors: Bool = true
    ) {
        self.maxAttempts = max(1, maxAttempts)
        self.retryDelay = max(0, retryDelay)
        self.retryStatusCodes = retryStatusCodes
        self.retryTransportErrors = retryTransportErrors
    }

    public static var disabled: LocalBookRemoteResourceRetryPolicy {
        LocalBookRemoteResourceRetryPolicy(maxAttempts: 1)
    }

    public static var networkDefault: LocalBookRemoteResourceRetryPolicy {
        LocalBookRemoteResourceRetryPolicy(maxAttempts: 3)
    }

    public static var defaultRetryStatusCodes: Set<Int> {
        Set([408, 425, 429] + Array(500...599))
    }

    public func shouldRetry(_ error: Error, attempt: Int) -> Bool {
        guard attempt < maxAttempts else {
            return false
        }

        if let urlSessionError = error as? LocalBookRemoteResourceURLSessionFetchError {
            return shouldRetry(urlSessionError)
        }
        return retryTransportErrors
    }

    private func shouldRetry(_ error: LocalBookRemoteResourceURLSessionFetchError) -> Bool {
        switch error {
        case .httpStatus(let statusCode):
            return retryStatusCodes.contains(statusCode)
        case .nonHTTPResponse, .transport, .timeout, .missingCompletion:
            return retryTransportErrors
        case .invalidURL, .responseTooLarge, .unsupportedContentType:
            return false
        }
    }
}

public typealias LocalBookRemoteResourceRetrySleeper = @Sendable (TimeInterval) -> Void

public struct LocalBookRemoteResourceRetryingFetcher<Base: LocalBookRemoteResourceFetching>: LocalBookRemoteResourceFetching {
    public var base: Base
    public var policy: LocalBookRemoteResourceRetryPolicy
    public var sleeper: LocalBookRemoteResourceRetrySleeper

    public init(
        base: Base,
        policy: LocalBookRemoteResourceRetryPolicy = .networkDefault,
        sleeper: @escaping LocalBookRemoteResourceRetrySleeper = { Thread.sleep(forTimeInterval: $0) }
    ) {
        self.base = base
        self.policy = policy
        self.sleeper = sleeper
    }

    public func fetch(_ resource: LocalBookRemoteResource) throws -> LocalBookRemoteResourceFetchResult {
        var attempt = 1
        while true {
            do {
                return try base.fetch(resource)
            } catch {
                guard policy.shouldRetry(error, attempt: attempt) else {
                    throw error
                }
                sleepBeforeRetry()
                attempt += 1
            }
        }
    }

    private func sleepBeforeRetry() {
        guard policy.retryDelay > 0 else {
            return
        }
        sleeper(policy.retryDelay)
    }
}

public struct LocalBookRemoteResourceURLSessionFetchOptions: Equatable, Sendable {
    public var timeout: TimeInterval
    public var maximumByteCount: Int
    public var acceptedStatusCodes: Set<Int>

    public init(
        timeout: TimeInterval = 30,
        maximumByteCount: Int = 10 * 1024 * 1024,
        acceptedStatusCodes: Set<Int> = Set(200..<300)
    ) {
        self.timeout = max(timeout, 1)
        self.maximumByteCount = max(maximumByteCount, 0)
        self.acceptedStatusCodes = acceptedStatusCodes
    }
}

public enum LocalBookRemoteResourceURLSessionFetchError: Error, Equatable, CustomStringConvertible, Sendable {
    case invalidURL(String)
    case nonHTTPResponse
    case httpStatus(Int)
    case responseTooLarge(byteCount: Int, limit: Int)
    case unsupportedContentType(String, role: LocalBookResourceRole)
    case transport(String)
    case timeout
    case missingCompletion

    public var description: String {
        switch self {
        case .invalidURL(let url):
            return "invalid remote resource URL: \(url)"
        case .nonHTTPResponse:
            return "remote resource response was not HTTP"
        case .httpStatus(let statusCode):
            return "remote resource HTTP status was not accepted: \(statusCode)"
        case .responseTooLarge(let byteCount, let limit):
            return "remote resource response exceeded byte limit: \(byteCount)/\(limit)"
        case .unsupportedContentType(let contentType, let role):
            return "remote resource content type \(contentType) is not compatible with \(role.rawValue)"
        case .transport(let message):
            return "remote resource transport failed: \(message)"
        case .timeout:
            return "remote resource request timed out"
        case .missingCompletion:
            return "remote resource request did not complete"
        }
    }
}

public final class LocalBookRemoteResourceURLSessionFetcher: @unchecked Sendable {
    public let session: URLSession
    public let options: LocalBookRemoteResourceURLSessionFetchOptions
    private let ownsSession: Bool

    public init(
        session: URLSession? = nil,
        options: LocalBookRemoteResourceURLSessionFetchOptions = LocalBookRemoteResourceURLSessionFetchOptions()
    ) {
        self.options = options
        if let session {
            self.session = session
            self.ownsSession = false
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = options.timeout
            configuration.timeoutIntervalForResource = options.timeout
            configuration.httpCookieStorage = nil
            configuration.httpShouldSetCookies = false
            self.session = URLSession(configuration: configuration)
            self.ownsSession = true
        }
    }

    deinit {
        if ownsSession {
            session.finishTasksAndInvalidate()
        }
    }
}

extension LocalBookRemoteResourceURLSessionFetcher: LocalBookRemoteResourceFetching {
    public func fetch(_ resource: LocalBookRemoteResource) throws -> LocalBookRemoteResourceFetchResult {
        guard let url = URL(string: resource.url) else {
            throw LocalBookRemoteResourceURLSessionFetchError.invalidURL(resource.url)
        }

        var request = URLRequest(url: url, timeoutInterval: options.timeout)
        request.httpMethod = "GET"
        request.setValue(acceptHeader(for: resource.role), forHTTPHeaderField: "Accept")

        let fetchOptions = options
        let resultBox = LocalBookRemoteResourceURLSessionResultBox()
        let semaphore = DispatchSemaphore(value: 0)
        let timeout = fetchOptions.timeout
        let task = session.dataTask(with: request) { data, response, error in
            let result: Result<LocalBookRemoteResourceFetchResult, Error>
            if let error {
                result = .failure(LocalBookRemoteResourceURLSessionFetchError.transport(error.localizedDescription))
            } else if let httpResponse = response as? HTTPURLResponse {
                result = Self.result(
                    data: data ?? Data(),
                    response: httpResponse,
                    resource: resource,
                    options: fetchOptions
                )
            } else {
                result = .failure(LocalBookRemoteResourceURLSessionFetchError.nonHTTPResponse)
            }

            resultBox.set(result)
            semaphore.signal()
        }
        task.resume()

        if semaphore.wait(timeout: .now() + timeout + 1) == .timedOut {
            task.cancel()
            throw LocalBookRemoteResourceURLSessionFetchError.timeout
        }

        switch resultBox.value {
        case .success(let result):
            return result
        case .failure(let error):
            throw error
        case .none:
            throw LocalBookRemoteResourceURLSessionFetchError.missingCompletion
        }
    }

    private static func result(
        data: Data,
        response: HTTPURLResponse,
        resource: LocalBookRemoteResource,
        options: LocalBookRemoteResourceURLSessionFetchOptions
    ) -> Result<LocalBookRemoteResourceFetchResult, Error> {
        guard options.acceptedStatusCodes.contains(response.statusCode) else {
            return .failure(LocalBookRemoteResourceURLSessionFetchError.httpStatus(response.statusCode))
        }
        guard data.count <= options.maximumByteCount else {
            return .failure(LocalBookRemoteResourceURLSessionFetchError.responseTooLarge(
                byteCount: data.count,
                limit: options.maximumByteCount
            ))
        }

        let contentType = headerValue(named: "Content-Type", in: response)
        if let contentType, !isContentType(contentType, compatibleWith: resource.role) {
            return .failure(LocalBookRemoteResourceURLSessionFetchError.unsupportedContentType(
                contentType,
                role: resource.role
            ))
        }

        return .success(LocalBookRemoteResourceFetchResult(
            contentType: contentType ?? resource.contentType,
            data: data
        ))
    }

    private func acceptHeader(for role: LocalBookResourceRole) -> String {
        switch role {
        case .cover, .image:
            return "image/*,*/*;q=0.5"
        case .stylesheet:
            return "text/css,*/*;q=0.5"
        case .font:
            return "font/*,application/font-woff,application/font-woff2,application/octet-stream;q=0.5"
        case .navigation:
            return "application/xhtml+xml,text/html,application/xml;q=0.9,*/*;q=0.5"
        case .other:
            return "*/*"
        }
    }

    private static func headerValue(named name: String, in response: HTTPURLResponse) -> String? {
        response.allHeaderFields.first { key, _ in
            String(describing: key).caseInsensitiveCompare(name) == .orderedSame
        }.map { String(describing: $0.value) }
    }

    private static func isContentType(_ contentType: String, compatibleWith role: LocalBookResourceRole) -> Bool {
        let mediaType = contentType
            .split(separator: ";", maxSplits: 1)
            .first
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            ?? ""

        switch role {
        case .cover, .image:
            return mediaType.hasPrefix("image/")
        case .stylesheet:
            return mediaType == "text/css"
        case .font:
            return mediaType.hasPrefix("font/")
                || mediaType == "application/font-woff"
                || mediaType == "application/font-woff2"
                || mediaType == "application/vnd.ms-fontobject"
                || mediaType == "application/x-font-ttf"
                || mediaType == "application/x-font-opentype"
                || mediaType == "application/octet-stream"
        case .navigation:
            return mediaType == "application/xhtml+xml"
                || mediaType == "text/html"
                || mediaType == "application/xml"
                || mediaType == "text/xml"
        case .other:
            return true
        }
    }
}

private final class LocalBookRemoteResourceURLSessionResultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Result<LocalBookRemoteResourceFetchResult, Error>?

    var value: Result<LocalBookRemoteResourceFetchResult, Error>? {
        lock.lock()
        let value = stored
        lock.unlock()
        return value
    }

    func set(_ result: Result<LocalBookRemoteResourceFetchResult, Error>) {
        lock.lock()
        stored = result
        lock.unlock()
    }
}

public enum LocalBookRemoteResourceCacheExecutionStatus: String, Codable, Equatable, Sendable {
    case skippedCached
    case skippedBlocked
    case saved
    case failed
}

public struct LocalBookRemoteResourceCacheExecutionEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: String { url }
    public var url: String
    public var status: LocalBookRemoteResourceCacheExecutionStatus
    public var blockReason: LocalBookRemoteResourceCacheBlockReason?
    public var byteCount: Int
    public var message: String?

    public init(
        url: String,
        status: LocalBookRemoteResourceCacheExecutionStatus,
        blockReason: LocalBookRemoteResourceCacheBlockReason? = nil,
        byteCount: Int = 0,
        message: String? = nil
    ) {
        self.url = url
        self.status = status
        self.blockReason = blockReason
        self.byteCount = max(byteCount, 0)
        self.message = message
    }
}

public struct LocalBookRemoteResourceCacheExecutionReport: Codable, Equatable, Sendable {
    public var entries: [LocalBookRemoteResourceCacheExecutionEntry]

    public init(entries: [LocalBookRemoteResourceCacheExecutionEntry]) {
        self.entries = entries
    }

    public var savedURLs: [String] {
        entries.filter { $0.status == .saved }.map(\.url)
    }

    public var failedURLs: [String] {
        entries.filter { $0.status == .failed }.map(\.url)
    }

    public var skippedURLs: [String] {
        entries
            .filter { $0.status == .skippedCached || $0.status == .skippedBlocked }
            .map(\.url)
    }
}

public struct LocalBookRemoteResourceCacheExecutor: Sendable {
    public init() {}

    public func execute<Fetcher: LocalBookRemoteResourceFetching>(
        plan: LocalBookRemoteResourceCachePlan,
        repository: CompatibilityRepository,
        fetcher: Fetcher,
        sourceID: String = "local-epub-remote-resource",
        cachedAt: String
    ) throws -> LocalBookRemoteResourceCacheExecutionReport {
        var entries = [LocalBookRemoteResourceCacheExecutionEntry]()

        for entry in plan.entries.sorted(by: { $0.order < $1.order }) {
            switch entry.status {
            case .cached:
                entries.append(LocalBookRemoteResourceCacheExecutionEntry(
                    url: entry.resource.url,
                    status: .skippedCached
                ))
            case .blocked:
                entries.append(LocalBookRemoteResourceCacheExecutionEntry(
                    url: entry.resource.url,
                    status: .skippedBlocked,
                    blockReason: entry.blockReason
                ))
            case .pending:
                do {
                    let result = try fetcher.fetch(entry.resource)
                    try repository.saveCachedImage(CachedImageAsset(
                        id: "local-resource:\(entry.resource.url)",
                        sourceID: sourceID,
                        url: entry.resource.url,
                        contentType: result.contentType ?? entry.resource.contentType,
                        data: result.data,
                        cachedAt: cachedAt
                    ))
                    entries.append(LocalBookRemoteResourceCacheExecutionEntry(
                        url: entry.resource.url,
                        status: .saved,
                        byteCount: result.data.count
                    ))
                } catch {
                    entries.append(LocalBookRemoteResourceCacheExecutionEntry(
                        url: entry.resource.url,
                        status: .failed,
                        message: String(describing: error)
                    ))
                }
            }
        }

        return LocalBookRemoteResourceCacheExecutionReport(entries: entries)
    }
}

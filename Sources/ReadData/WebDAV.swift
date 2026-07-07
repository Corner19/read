import Foundation
import ReadCompatibility
#if canImport(Security)
import Security
#endif

public struct WebDAVConfig: Codable, Equatable, RawJSONRoundTrippable, Sendable {
    public var raw: [String: JSONValue]

    public init(raw: [String: JSONValue]) {
        self.raw = raw
    }

    public init(data: Data) throws {
        self.raw = try RoundTrip.decodeObject(data)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.raw = try container.decode([String: JSONValue].self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }

    public var id: String {
        raw["id"]?.textValue ?? name ?? baseURL ?? "webdav"
    }

    public var name: String? {
        raw["name"]?.stringValue
    }

    public var baseURL: String? {
        raw["url"]?.stringValue ?? raw["baseUrl"]?.stringValue ?? raw["webDavUrl"]?.stringValue
    }

    public var username: String? {
        raw["username"]?.stringValue ?? raw["user"]?.stringValue
    }

    public var password: String? {
        raw["password"]?.stringValue ?? raw["passwd"]?.stringValue
    }

    public var credential: WebDAVCredential? {
        guard let username, let password else {
            return nil
        }
        return WebDAVCredential(username: username, password: password)
    }

    public var headers: [String: String] {
        guard let object = raw["headers"]?.objectValue ?? raw["header"]?.objectValue else {
            return [:]
        }
        return object.compactMapValues(\.textValue)
    }

    public func exportedData() throws -> Data {
        try RoundTrip.encodeObject(raw)
    }

    public func sanitizedForSecureStorage() -> WebDAVConfig {
        var sanitized = raw
        sanitized.removeValue(forKey: "password")
        sanitized.removeValue(forKey: "passwd")
        return WebDAVConfig(raw: sanitized)
    }
}

public struct WebDAVCredential: Codable, Equatable, Sendable {
    public var username: String
    public var password: String

    public init(username: String, password: String) {
        self.username = username
        self.password = password
    }
}

public protocol WebDAVCredentialStore: Sendable {
    func save(_ credential: WebDAVCredential, for id: String) throws
    func credential(for id: String) throws -> WebDAVCredential?
    func deleteCredential(for id: String) throws
}

public final class WebDAVInMemoryCredentialStore: WebDAVCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var credentials: [String: WebDAVCredential] = [:]

    public init() {}

    public func save(_ credential: WebDAVCredential, for id: String) throws {
        lock.lock()
        credentials[id] = credential
        lock.unlock()
    }

    public func credential(for id: String) throws -> WebDAVCredential? {
        lock.lock()
        defer { lock.unlock() }
        return credentials[id]
    }

    public func deleteCredential(for id: String) throws {
        lock.lock()
        credentials.removeValue(forKey: id)
        lock.unlock()
    }
}

public struct WebDAVRequest: Codable, Equatable, Sendable {
    public var method: String
    public var url: String
    public var headers: [String: String]
    public var body: Data?

    public init(method: String, url: String, headers: [String: String] = [:], body: Data? = nil) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
    }
}

public struct WebDAVResponse: Codable, Equatable, Sendable {
    public var statusCode: Int
    public var headers: [String: String]
    public var body: Data

    public init(statusCode: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
    }
}

public struct WebDAVResource: Codable, Equatable, Sendable {
    public var href: String
    public var contentLength: Int?
    public var lastModified: String?

    public init(href: String, contentLength: Int? = nil, lastModified: String? = nil) {
        self.href = href
        self.contentLength = contentLength
        self.lastModified = lastModified
    }
}

public struct WebDAVBackupVersion: Codable, Equatable, Sendable {
    public var path: String
    public var byteCount: Int?
    public var modifiedAt: String?

    public init(path: String, byteCount: Int? = nil, modifiedAt: String? = nil) {
        self.path = path
        self.byteCount = byteCount
        self.modifiedAt = modifiedAt
    }

    public init(localPath: String, data: Data, modifiedAt: String? = nil) {
        self.init(path: localPath, byteCount: data.count, modifiedAt: modifiedAt)
    }

    public init(resource: WebDAVResource) {
        self.init(path: resource.href, byteCount: resource.contentLength, modifiedAt: resource.lastModified)
    }

    public func sameContent(as other: WebDAVBackupVersion?) -> Bool {
        guard let other else {
            return false
        }
        return byteCount == other.byteCount && normalizedModifiedAt == other.normalizedModifiedAt
    }

    private var normalizedModifiedAt: String? {
        modifiedAt?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct WebDAVSyncAnchor: Codable, Equatable, Sendable {
    public var local: WebDAVBackupVersion?
    public var remote: WebDAVBackupVersion?

    public init(local: WebDAVBackupVersion? = nil, remote: WebDAVBackupVersion? = nil) {
        self.local = local
        self.remote = remote
    }
}

public enum WebDAVConflictPolicy: String, Codable, Equatable, Sendable {
    case manual
    case preferLocal
    case preferRemote
    case keepBoth
}

public enum WebDAVSyncAction: String, Codable, Equatable, Sendable {
    case upload
    case download
    case skip
    case conflict
}

public struct WebDAVSyncPlan: Codable, Equatable, Sendable {
    public var action: WebDAVSyncAction
    public var local: WebDAVBackupVersion?
    public var remote: WebDAVBackupVersion?
    public var uploadPath: String?
    public var downloadPath: String?
    public var conflictPolicy: WebDAVConflictPolicy
    public var reason: String

    public init(
        action: WebDAVSyncAction,
        local: WebDAVBackupVersion?,
        remote: WebDAVBackupVersion?,
        uploadPath: String? = nil,
        downloadPath: String? = nil,
        conflictPolicy: WebDAVConflictPolicy = .manual,
        reason: String
    ) {
        self.action = action
        self.local = local
        self.remote = remote
        self.uploadPath = uploadPath
        self.downloadPath = downloadPath
        self.conflictPolicy = conflictPolicy
        self.reason = reason
    }
}

public struct WebDAVBackupSyncPlanner: Sendable {
    public init() {}

    public func plan(
        local: WebDAVBackupVersion?,
        remote: WebDAVBackupVersion?,
        anchor: WebDAVSyncAnchor? = nil,
        conflictPolicy: WebDAVConflictPolicy = .manual,
        keepBothSuffix: String = "local"
    ) -> WebDAVSyncPlan {
        switch (local, remote) {
        case (.none, .none):
            return WebDAVSyncPlan(
                action: .skip,
                local: nil,
                remote: nil,
                conflictPolicy: conflictPolicy,
                reason: "no local or remote backup"
            )
        case (.some(let local), .none):
            return WebDAVSyncPlan(
                action: .upload,
                local: local,
                remote: nil,
                uploadPath: local.path,
                conflictPolicy: conflictPolicy,
                reason: "remote backup missing"
            )
        case (.none, .some(let remote)):
            return WebDAVSyncPlan(
                action: .download,
                local: nil,
                remote: remote,
                downloadPath: remote.path,
                conflictPolicy: conflictPolicy,
                reason: "local backup missing"
            )
        case (.some(let local), .some(let remote)):
            return planExisting(
                local: local,
                remote: remote,
                anchor: anchor,
                conflictPolicy: conflictPolicy,
                keepBothSuffix: keepBothSuffix
            )
        }
    }

    public func plan(
        local: WebDAVBackupVersion?,
        remoteResource: WebDAVResource?,
        anchor: WebDAVSyncAnchor? = nil,
        conflictPolicy: WebDAVConflictPolicy = .manual,
        keepBothSuffix: String = "local"
    ) -> WebDAVSyncPlan {
        plan(
            local: local,
            remote: remoteResource.map(WebDAVBackupVersion.init(resource:)),
            anchor: anchor,
            conflictPolicy: conflictPolicy,
            keepBothSuffix: keepBothSuffix
        )
    }

    private func planExisting(
        local: WebDAVBackupVersion,
        remote: WebDAVBackupVersion,
        anchor: WebDAVSyncAnchor?,
        conflictPolicy: WebDAVConflictPolicy,
        keepBothSuffix: String
    ) -> WebDAVSyncPlan {
        if local.sameContent(as: remote) {
            return WebDAVSyncPlan(
                action: .skip,
                local: local,
                remote: remote,
                conflictPolicy: conflictPolicy,
                reason: "local and remote backups match"
            )
        }

        if let anchor {
            let localChanged = !local.sameContent(as: anchor.local)
            let remoteChanged = !remote.sameContent(as: anchor.remote)

            switch (localChanged, remoteChanged) {
            case (false, false):
                return WebDAVSyncPlan(
                    action: .skip,
                    local: local,
                    remote: remote,
                    conflictPolicy: conflictPolicy,
                    reason: "no changes since last sync"
                )
            case (true, false):
                return WebDAVSyncPlan(
                    action: .upload,
                    local: local,
                    remote: remote,
                    uploadPath: remote.path,
                    conflictPolicy: conflictPolicy,
                    reason: "local backup changed since last sync"
                )
            case (false, true):
                return WebDAVSyncPlan(
                    action: .download,
                    local: local,
                    remote: remote,
                    downloadPath: remote.path,
                    conflictPolicy: conflictPolicy,
                    reason: "remote backup changed since last sync"
                )
            case (true, true):
                return resolveConflict(
                    local: local,
                    remote: remote,
                    conflictPolicy: conflictPolicy,
                    keepBothSuffix: keepBothSuffix,
                    reason: "local and remote backups both changed since last sync"
                )
            }
        }

        if let comparison = compareModifiedAt(local.modifiedAt, remote.modifiedAt) {
            if comparison == .orderedDescending {
                return WebDAVSyncPlan(
                    action: .upload,
                    local: local,
                    remote: remote,
                    uploadPath: remote.path,
                    conflictPolicy: conflictPolicy,
                    reason: "local backup is newer"
                )
            }
            if comparison == .orderedAscending {
                return WebDAVSyncPlan(
                    action: .download,
                    local: local,
                    remote: remote,
                    downloadPath: remote.path,
                    conflictPolicy: conflictPolicy,
                    reason: "remote backup is newer"
                )
            }
        }

        return resolveConflict(
            local: local,
            remote: remote,
            conflictPolicy: conflictPolicy,
            keepBothSuffix: keepBothSuffix,
            reason: "backup versions differ and no sync anchor is available"
        )
    }

    private func resolveConflict(
        local: WebDAVBackupVersion,
        remote: WebDAVBackupVersion,
        conflictPolicy: WebDAVConflictPolicy,
        keepBothSuffix: String,
        reason: String
    ) -> WebDAVSyncPlan {
        switch conflictPolicy {
        case .manual:
            return WebDAVSyncPlan(
                action: .conflict,
                local: local,
                remote: remote,
                conflictPolicy: conflictPolicy,
                reason: reason
            )
        case .preferLocal:
            return WebDAVSyncPlan(
                action: .upload,
                local: local,
                remote: remote,
                uploadPath: remote.path,
                conflictPolicy: conflictPolicy,
                reason: "\(reason); prefer local"
            )
        case .preferRemote:
            return WebDAVSyncPlan(
                action: .download,
                local: local,
                remote: remote,
                downloadPath: remote.path,
                conflictPolicy: conflictPolicy,
                reason: "\(reason); prefer remote"
            )
        case .keepBoth:
            return WebDAVSyncPlan(
                action: .upload,
                local: local,
                remote: remote,
                uploadPath: keepBothPath(from: remote.path, suffix: keepBothSuffix),
                conflictPolicy: conflictPolicy,
                reason: "\(reason); keep both"
            )
        }
    }

    private func keepBothPath(from path: String, suffix: String) -> String {
        guard let dotIndex = path.lastIndex(of: ".") else {
            return "\(path)-\(suffix)"
        }
        let name = path[..<dotIndex]
        let extensionPart = path[dotIndex...]
        return "\(name)-\(suffix)\(extensionPart)"
    }

    private func compareModifiedAt(_ lhs: String?, _ rhs: String?) -> ComparisonResult? {
        guard let lhsDate = parseDate(lhs), let rhsDate = parseDate(rhs) else {
            return nil
        }
        return lhsDate.compare(rhsDate)
    }

    private func parseDate(_ value: String?) -> Date? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        let fractionalISO8601 = ISO8601DateFormatter()
        fractionalISO8601.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let iso8601 = ISO8601DateFormatter()

        let http = DateFormatter()
        http.locale = Locale(identifier: "en_US_POSIX")
        http.timeZone = TimeZone(secondsFromGMT: 0)
        http.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"

        return fractionalISO8601.date(from: value)
            ?? iso8601.date(from: value)
            ?? http.date(from: value)
    }
}

public enum WebDAVBackupSyncError: Error, Equatable, Sendable {
    case missingLocalData
    case missingUploadPath
    case missingDownloadPath
}

public struct WebDAVBackupSyncResult: Codable, Equatable, Sendable {
    public var plan: WebDAVSyncPlan
    public var uploadedPath: String?
    public var downloadedPath: String?
    public var downloadedData: Data?

    public init(
        plan: WebDAVSyncPlan,
        uploadedPath: String? = nil,
        downloadedPath: String? = nil,
        downloadedData: Data? = nil
    ) {
        self.plan = plan
        self.uploadedPath = uploadedPath
        self.downloadedPath = downloadedPath
        self.downloadedData = downloadedData
    }
}

public struct WebDAVBackupSyncService: Sendable {
    public var client: WebDAVClient
    public var planner: WebDAVBackupSyncPlanner

    public init(client: WebDAVClient, planner: WebDAVBackupSyncPlanner = WebDAVBackupSyncPlanner()) {
        self.client = client
        self.planner = planner
    }

    public func sync(
        localData: Data?,
        local: WebDAVBackupVersion?,
        remote: WebDAVBackupVersion?,
        anchor: WebDAVSyncAnchor? = nil,
        conflictPolicy: WebDAVConflictPolicy = .manual,
        keepBothSuffix: String = "ios"
    ) throws -> WebDAVBackupSyncResult {
        let plan = planner.plan(
            local: local,
            remote: remote,
            anchor: anchor,
            conflictPolicy: conflictPolicy,
            keepBothSuffix: keepBothSuffix
        )
        return try execute(plan: plan, localData: localData)
    }

    public func sync(
        localData: Data?,
        local: WebDAVBackupVersion?,
        remoteResource: WebDAVResource?,
        anchor: WebDAVSyncAnchor? = nil,
        conflictPolicy: WebDAVConflictPolicy = .manual,
        keepBothSuffix: String = "ios"
    ) throws -> WebDAVBackupSyncResult {
        let plan = planner.plan(
            local: local,
            remoteResource: remoteResource,
            anchor: anchor,
            conflictPolicy: conflictPolicy,
            keepBothSuffix: keepBothSuffix
        )
        return try execute(plan: plan, localData: localData)
    }

    public func execute(plan: WebDAVSyncPlan, localData: Data?) throws -> WebDAVBackupSyncResult {
        switch plan.action {
        case .skip, .conflict:
            return WebDAVBackupSyncResult(plan: plan)
        case .upload:
            guard let data = localData else {
                throw WebDAVBackupSyncError.missingLocalData
            }
            guard let path = plan.uploadPath else {
                throw WebDAVBackupSyncError.missingUploadPath
            }
            try client.upload(data: data, path: path)
            return WebDAVBackupSyncResult(plan: plan, uploadedPath: path)
        case .download:
            guard let path = plan.downloadPath else {
                throw WebDAVBackupSyncError.missingDownloadPath
            }
            let data = try client.download(path: path)
            return WebDAVBackupSyncResult(plan: plan, downloadedPath: path, downloadedData: data)
        }
    }
}

public enum WebDAVError: Error, Equatable, Sendable {
    case missingBaseURL
    case invalidURL(String)
    case nonHTTPResponse
    case unexpectedStatus(Int)
    case transport(String)
    case authenticationRequired(Int)
    case permissionDenied(Int)
    case resourceMissing(Int)
    case conflictStatus(Int)
    case rateLimited(Int)
    case serverFailure(Int)
    case network(String)
    case tls(String)
    case keychain(Int32)
}

public typealias WebDAVTransport = @Sendable (WebDAVRequest) throws -> WebDAVResponse

public struct WebDAVErrorClassifier: Sendable {
    public init() {}

    public func error(statusCode: Int) -> WebDAVError {
        switch statusCode {
        case 401:
            return .authenticationRequired(statusCode)
        case 403:
            return .permissionDenied(statusCode)
        case 404:
            return .resourceMissing(statusCode)
        case 409, 412, 423:
            return .conflictStatus(statusCode)
        case 429:
            return .rateLimited(statusCode)
        case 500...599:
            return .serverFailure(statusCode)
        default:
            return .unexpectedStatus(statusCode)
        }
    }

    public func error(_ error: Error) -> WebDAVError {
        if let webDAVError = error as? WebDAVError {
            return webDAVError
        }

        let nsError = error as NSError
        guard nsError.domain == NSURLErrorDomain else {
            return .transport(error.localizedDescription)
        }

        if tlsErrorCodes.contains(nsError.code) {
            return .tls(error.localizedDescription)
        }
        return .network(error.localizedDescription)
    }

    public func isRetryable(statusCode: Int) -> Bool {
        statusCode == 408 || statusCode == 429 || (500...599).contains(statusCode)
    }

    public func isRetryable(error: WebDAVError) -> Bool {
        switch error {
        case .network, .transport, .rateLimited, .serverFailure:
            return true
        case .missingBaseURL,
             .invalidURL,
             .nonHTTPResponse,
             .unexpectedStatus,
             .authenticationRequired,
             .permissionDenied,
             .resourceMissing,
             .conflictStatus,
             .tls,
             .keychain:
            return false
        }
    }

    private var tlsErrorCodes: Set<Int> {
        [
            NSURLErrorSecureConnectionFailed,
            NSURLErrorServerCertificateHasBadDate,
            NSURLErrorServerCertificateUntrusted,
            NSURLErrorServerCertificateHasUnknownRoot,
            NSURLErrorServerCertificateNotYetValid,
            NSURLErrorClientCertificateRejected,
            NSURLErrorClientCertificateRequired
        ]
    }
}

public struct WebDAVRetryPolicy: Codable, Equatable, Sendable {
    public var maxAttempts: Int
    public var retryDelay: TimeInterval

    public init(maxAttempts: Int = 3, retryDelay: TimeInterval = 0.25) {
        self.maxAttempts = max(1, maxAttempts)
        self.retryDelay = max(0, retryDelay)
    }
}

public typealias WebDAVRetrySleeper = @Sendable (TimeInterval) -> Void

public struct WebDAVRetryingTransport: Sendable {
    public var base: WebDAVTransport
    public var policy: WebDAVRetryPolicy
    public var classifier: WebDAVErrorClassifier
    public var sleeper: WebDAVRetrySleeper

    public init(
        base: @escaping WebDAVTransport,
        policy: WebDAVRetryPolicy = WebDAVRetryPolicy(),
        classifier: WebDAVErrorClassifier = WebDAVErrorClassifier(),
        sleeper: @escaping WebDAVRetrySleeper = { Thread.sleep(forTimeInterval: $0) }
    ) {
        self.base = base
        self.policy = policy
        self.classifier = classifier
        self.sleeper = sleeper
    }

    public func send(_ request: WebDAVRequest) throws -> WebDAVResponse {
        var attempt = 1
        while true {
            do {
                let response = try base(request)
                guard
                    attempt < policy.maxAttempts,
                    classifier.isRetryable(statusCode: response.statusCode)
                else {
                    return response
                }
                sleepBeforeRetry()
                attempt += 1
            } catch {
                let classified = classifier.error(error)
                guard attempt < policy.maxAttempts, classifier.isRetryable(error: classified) else {
                    throw classified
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

public struct WebDAVRequestBuilder: Sendable {
    public init() {}

    public func request(config: WebDAVConfig, method: String, path: String, body: Data? = nil) throws -> WebDAVRequest {
        try request(config: config, credential: nil, method: method, path: path, body: body)
    }

    public func request(
        config: WebDAVConfig,
        credential: WebDAVCredential?,
        method: String,
        path: String,
        body: Data? = nil
    ) throws -> WebDAVRequest {
        guard let baseURL = config.baseURL else {
            throw WebDAVError.missingBaseURL
        }

        var headers = config.headers
        if method == "PROPFIND" {
            headers["Depth"] = headers["Depth"] ?? "1"
            headers["Content-Type"] = headers["Content-Type"] ?? "application/xml; charset=utf-8"
        }
        let requestCredential = credential ?? config.credential
        if let authorization = basicAuthorization(credential: requestCredential) {
            headers["Authorization"] = authorization
        }

        return WebDAVRequest(
            method: method,
            url: joinedURL(baseURL: baseURL, path: path),
            headers: headers,
            body: body
        )
    }

    private func joinedURL(baseURL: String, path: String) -> String {
        let trimmedBase = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let trimmedPath = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmedPath.isEmpty else {
            return trimmedBase
        }
        return "\(trimmedBase)/\(trimmedPath)"
    }

    private func basicAuthorization(credential: WebDAVCredential?) -> String? {
        guard let credential else {
            return nil
        }
        let raw = Data("\(credential.username):\(credential.password)".utf8).base64EncodedString()
        return "Basic \(raw)"
    }
}

public struct WebDAVClient: Sendable {
    public var config: WebDAVConfig
    public var credential: WebDAVCredential?
    public var builder: WebDAVRequestBuilder
    public var transport: WebDAVTransport
    public var classifier: WebDAVErrorClassifier

    public init(
        config: WebDAVConfig,
        credential: WebDAVCredential? = nil,
        builder: WebDAVRequestBuilder = WebDAVRequestBuilder(),
        transport: @escaping WebDAVTransport,
        classifier: WebDAVErrorClassifier = WebDAVErrorClassifier()
    ) {
        self.config = config
        self.credential = credential
        self.builder = builder
        self.transport = transport
        self.classifier = classifier
    }

    public func propfind(path: String = "") throws -> [WebDAVResource] {
        let body = Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <d:propfind xmlns:d="DAV:"><d:prop><d:getcontentlength/><d:getlastmodified/></d:prop></d:propfind>
        """.utf8)
        let response = try send(method: "PROPFIND", path: path, body: body, acceptedStatuses: [200, 207])
        return WebDAVPropfindParser().resources(data: response.body)
    }

    public func upload(data: Data, path: String) throws {
        _ = try send(method: "PUT", path: path, body: data, acceptedStatuses: [200, 201, 204])
    }

    public func download(path: String) throws -> Data {
        try send(method: "GET", path: path, acceptedStatuses: [200]).body
    }

    public func delete(path: String) throws {
        _ = try send(method: "DELETE", path: path, acceptedStatuses: [200, 202, 204, 404])
    }

    private func send(
        method: String,
        path: String,
        body: Data? = nil,
        acceptedStatuses: Set<Int>
    ) throws -> WebDAVResponse {
        let request = try builder.request(
            config: config,
            credential: credential,
            method: method,
            path: path,
            body: body
        )
        let response = try transport(request)
        guard acceptedStatuses.contains(response.statusCode) else {
            throw classifier.error(statusCode: response.statusCode)
        }
        return response
    }
}

public final class WebDAVURLSessionTransport: @unchecked Sendable {
    public let session: URLSession
    public let timeout: TimeInterval

    public init(session: URLSession = .shared, timeout: TimeInterval = 60) {
        self.session = session
        self.timeout = timeout
    }

    public func send(_ request: WebDAVRequest) throws -> WebDAVResponse {
        guard let url = URL(string: request.url) else {
            throw WebDAVError.invalidURL(request.url)
        }

        var urlRequest = URLRequest(url: url, timeoutInterval: timeout)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        for (name, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }

        let semaphore = DispatchSemaphore(value: 0)
        let resultBox = WebDAVTransportResultBox()
        let task = session.dataTask(with: urlRequest) { data, response, error in
            let completed: Result<WebDAVResponse, Error>
            if let error {
                completed = .failure(WebDAVErrorClassifier().error(error))
            } else if let httpResponse = response as? HTTPURLResponse {
                completed = .success(WebDAVResponse(
                    statusCode: httpResponse.statusCode,
                    headers: Self.headers(from: httpResponse),
                    body: data ?? Data()
                ))
            } else {
                completed = .failure(WebDAVError.nonHTTPResponse)
            }

            resultBox.set(completed)
            semaphore.signal()
        }
        task.resume()

        if semaphore.wait(timeout: .now() + timeout + 1) == .timedOut {
            task.cancel()
            throw WebDAVError.network("request timed out")
        }

        switch resultBox.value {
        case .success(let response):
            return response
        case .failure(let error):
            throw error
        case .none:
            throw WebDAVError.transport("missing URLSession completion")
        }
    }

    private static func headers(from response: HTTPURLResponse) -> [String: String] {
        response.allHeaderFields.reduce(into: [:]) { result, item in
            result[String(describing: item.key)] = String(describing: item.value)
        }
    }
}

private final class WebDAVTransportResultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Result<WebDAVResponse, Error>?

    var value: Result<WebDAVResponse, Error>? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func set(_ result: Result<WebDAVResponse, Error>) {
        lock.lock()
        stored = result
        lock.unlock()
    }
}

#if canImport(Security)
public struct WebDAVKeychainCredentialStore: WebDAVCredentialStore {
    public var service: String

    public init(service: String = "ReadCompatibilityKit.WebDAV") {
        self.service = service
    }

    public func save(_ credential: WebDAVCredential, for id: String) throws {
        try deleteIgnoringMissing(id: id)
        var query = baseQuery(id: id)
        query[kSecValueData as String] = Data(credential.password.utf8)
        query[kSecAttrLabel as String] = credential.username
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw WebDAVError.keychain(status)
        }
    }

    public func credential(for id: String) throws -> WebDAVCredential? {
        var query = baseQuery(id: id)
        query[kSecReturnAttributes as String] = true
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw WebDAVError.keychain(status)
        }
        guard
            let record = item as? [String: Any],
            let data = record[kSecValueData as String] as? Data,
            let password = String(data: data, encoding: .utf8)
        else {
            throw WebDAVError.transport("invalid keychain credential payload")
        }

        let username = record[kSecAttrLabel as String] as? String ?? id
        return WebDAVCredential(username: username, password: password)
    }

    public func deleteCredential(for id: String) throws {
        let status = SecItemDelete(baseQuery(id: id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw WebDAVError.keychain(status)
        }
    }

    private func deleteIgnoringMissing(id: String) throws {
        let status = SecItemDelete(baseQuery(id: id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw WebDAVError.keychain(status)
        }
    }

    private func baseQuery(id: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id
        ]
    }
}
#endif

public struct WebDAVPropfindParser: Sendable {
    public init() {}

    public func resources(data: Data) -> [WebDAVResource] {
        guard let xml = String(data: data, encoding: .utf8) else {
            return []
        }
        return blocks(named: "response", in: xml).compactMap { block in
            guard let href = firstTag("href", in: block) else {
                return nil
            }
            return WebDAVResource(
                href: href,
                contentLength: firstTag("getcontentlength", in: block).flatMap(Int.init),
                lastModified: firstTag("getlastmodified", in: block)
            )
        }
    }

    private func blocks(named name: String, in xml: String) -> [String] {
        let pattern = #"<(?:\w+:)?\#(name)\b[^>]*>([\s\S]*?)</(?:\w+:)?\#(name)>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        return regex.matches(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml)).compactMap { match in
            guard let range = Range(match.range(at: 1), in: xml) else {
                return nil
            }
            return String(xml[range])
        }
    }

    private func firstTag(_ tag: String, in xml: String) -> String? {
        let pattern = #"<(?:\w+:)?\#(tag)\b[^>]*>([\s\S]*?)</(?:\w+:)?\#(tag)>"#
        guard
            let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
            let match = regex.firstMatch(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml)),
            let range = Range(match.range(at: 1), in: xml)
        else {
            return nil
        }
        return String(xml[range]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public final class WebDAVMockTransport: @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [String: WebDAVResponse]
    private var captured: [WebDAVRequest] = []

    public init(responses: [String: WebDAVResponse] = [:]) {
        self.responses = responses
    }

    public var requests: [WebDAVRequest] {
        lock.lock()
        defer { lock.unlock() }
        return captured
    }

    public func send(_ request: WebDAVRequest) throws -> WebDAVResponse {
        lock.lock()
        captured.append(request)
        let response = responses[request.method] ?? responses["\(request.method) \(request.url)"]
        lock.unlock()
        return response ?? WebDAVResponse(statusCode: request.method == "PROPFIND" ? 207 : 200)
    }
}
